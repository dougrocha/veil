#+build linux
package platform

import "core:os"
import "core:path/filepath"
import "core:strings"

import wl "shared:odin-wayland"
import "shared:odin-wayland/ext"
import "shared:odin-wayland/wlr"
import "shared:odin-wayland/wp"
import "shared:odin-wayland/xdg"

import "../input"

Window :: struct {
	surface:            ^wl.surface,
	client:             [2]i32, // in pixels
	scale:              f32,
	visible:            bool,
	minimized:          bool, // Wayland never says
	maximized:          bool,
	suspended:          bool, // the compositor isn't showing the window; it doesn't say so under a fullscreen window
	damaged:            bool,
	using queue:        Event_Queue,
	taken:              Event_Queue, // what the current frame holds
	platform:           ^Platform,
	xdg_surface:        ^xdg.surface, // nil, as is toplevel, on a layer surface
	toplevel:           ^xdg.toplevel,
	layer:              ^wlr.layer_surface_v1, // nil on a normal window
	lock_surface:       ^ext.session_lock_surface_v1,
	lock_output:        u32,
	unacked_serial:     Maybe(u32),
	closed:             bool, // the compositor is done with the surface: presenting to it can block for good
	frame:              ^wl.callback, // asked for and not answered
	waiting:            bool, // a present has committed the request
	configured:         bool,
	logical:            [2]i32, // the size the compositor knows; client is this times scale
	floating:           [2]i32, // the logical size to use when the compositor leaves it to us
	next:               Toplevel_State, // collected until xdg_surface.configure
	viewport:           ^wp.viewport, // nil when the scale can only be a whole number
	fractional:         ^wp.fractional_scale_v1,
	preferred_fraction: i32, // in 120ths, 0 until the compositor says
	preferred_scale:    i32, // a whole number, 0 until the compositor says
	destination:        [2]i32, // the viewport size the surface was last told
	buffer_scale:       i32, // the buffer scale the surface was last told
	entered:            [dynamic]^Output, // the ones the surface is on
	pointer:            [2]f32,
	cursor:             input.Cursor,
	clicks:             Click_Tracker,
}

@(private)
Toplevel_State :: struct {
	size:       [2]i32,
	maximized:  bool,
	fullscreen: bool,
	suspended:  bool,
}

window_create :: proc(p: ^Platform, desc: Window_Desc) -> ^Window {
	w := window_new(p)
	if w == nil do return nil
	w.floating = desc.size
	w.xdg_surface = xdg.wm_base_get_xdg_surface(p.wm_base, w.surface)
	xdg.surface_add_listener(w.xdg_surface, &xdg_surface_listener, w)
	w.toplevel = xdg.surface_get_toplevel(w.xdg_surface)
	xdg.toplevel_add_listener(w.toplevel, &toplevel_listener, w)
	xdg.toplevel_set_title(w.toplevel, strings.clone_to_cstring(desc.title, context.temp_allocator))
	app_id := strings.clone_to_cstring(filepath.base(os.args[0]), context.temp_allocator)
	xdg.toplevel_set_app_id(w.toplevel, app_id)
	xdg.toplevel_set_min_size(w.toplevel, desc.min_size.x, desc.min_size.y)
	if !window_await_configure(w) {
		window_destroy(w)
		return nil
	}
	return w
}

// What every window has before its surface gets a role.
@(private)
window_new :: proc(p: ^Platform) -> ^Window {
	w := new(Window)
	w.platform = p
	if !event_queue_init(&w.queue) || !event_queue_init(&w.taken) {
		window_free(w)
		return nil
	}
	w.surface = wl.compositor_create_surface(p.compositor)
	window_scale_init(w)
	return w
}

// Commits the role and waits for the compositor's first answer to it. False when the connection is gone.
@(private)
window_await_configure :: proc(w: ^Window) -> bool {
	wl.surface_commit(w.surface)
	append(&w.platform.windows, w)
	for !w.configured && !w.closed {
		if wl.display_dispatch(w.platform.display) < 0 do return false
	}
	return true
}

window_destroy :: proc(w: ^Window) {
	p := w.platform
	for other, i in p.windows {
		if other == w {
			ordered_remove(&p.windows, i)
			break
		}
	}
	if p.hovered == w do p.hovered = nil
	if p.keyboard.window == w do keyboard_focus(&p.keyboard, nil)
	if w.frame != nil do wl.callback_destroy(w.frame)
	if w.toplevel != nil do xdg.toplevel_destroy(w.toplevel)
	if w.xdg_surface != nil do xdg.surface_destroy(w.xdg_surface)
	if w.layer != nil do wlr.layer_surface_v1_destroy(w.layer)
	if w.lock_surface != nil do ext.session_lock_surface_v1_destroy(w.lock_surface)
	window_scale_destroy(w)
	wl.surface_destroy(w.surface)
	// Hyprland leaves the keyboard with the lock window that went until another one commits, and that has to be
	// after its wl_surface is gone.
	if w.lock_surface != nil {
		for other in p.windows {
			if other.lock_surface != nil do other.damaged = true
		}
	}
	wl.display_flush(p.display)
	window_free(w)
}

@(private = "file")
window_free :: proc(w: ^Window) {
	event_queue_destroy(&w.queue)
	event_queue_destroy(&w.taken)
	free(w)
}

// The surface appears with its first buffer, and Wayland has no way to ask for focus.
window_show :: proc(w: ^Window, activate: bool) {
	w.visible = true
	w.damaged = true
}

// False from a present until the compositor asks for the next frame. A second frame before that
// blocks in vkAcquireNextImageKHR for as long as the window is hidden.
window_can_draw :: proc(w: ^Window) -> bool {
	return w.configured && w.visible && !w.waiting && !w.closed
}

// A present that failed leaves its request on the surface for the next one.
@(private)
frame_request :: proc(w: ^Window) {
	if w.frame != nil do return
	w.frame = wl.surface_frame(w.surface)
	wl.callback_add_listener(w.frame, &frame_listener, w)
}

@(private)
window_presented :: proc(w: ^Window) {
	w.waiting = true
}

@(private)
window_configure :: proc(w: ^Window, next: Toplevel_State) {
	size := next.size
	if size.x <= 0 do size.x = w.floating.x
	if size.y <= 0 do size.y = w.floating.y
	if !next.maximized && !next.fullscreen do w.floating = size
	w.logical = size
	window_update(w, next.maximized)
	w.suspended = next.suspended
	// The next frame also commits the ack. A window that stopped being shown needs no frame.
	if !next.suspended do w.damaged = true
	w.configured = true
}

@(private)
frame_listener := wl.callback_listener {
	done = proc "c" (data: rawptr, callback: ^wl.callback, time_ms: u32) {
		w := (^Window)(data)
		context = w.platform.ctx
		wl.callback_destroy(callback)
		w.frame = nil
		w.waiting = false
	},
}

@(private)
xdg_surface_listener := xdg.surface_listener {
	configure = proc "c" (data: rawptr, surface: ^xdg.surface, serial: u32) {
		w := (^Window)(data)
		context = w.platform.ctx
		xdg.surface_ack_configure(surface, serial)
		window_configure(w, w.next)
	},
}

@(private)
toplevel_listener := xdg.toplevel_listener {
	configure = proc "c" (data: rawptr, toplevel: ^xdg.toplevel, width, height: i32, states: ^wl.array) {
		w := (^Window)(data)
		context = w.platform.ctx
		w.next = {
			size = {width, height},
		}
		for state in ([^]xdg.toplevel_state)(states.data)[:states.size / size_of(xdg.toplevel_state)] {
			#partial switch state {
			case .maximized:
				w.next.maximized = true
			case .fullscreen:
				w.next.fullscreen = true
			case .suspended:
				w.next.suspended = true
			}
		}
	},
	close = proc "c" (data: rawptr, toplevel: ^xdg.toplevel) {
		w := (^Window)(data)
		context = w.platform.ctx
		event_push(w, input.Close_Event{})
	},
	configure_bounds = proc "c" (data: rawptr, toplevel: ^xdg.toplevel, width, height: i32) {},
	wm_capabilities = proc "c" (data: rawptr, toplevel: ^xdg.toplevel, capabilities: ^wl.array) {},
}
