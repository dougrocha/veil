#+build linux
package platform

import "base:runtime"
import "core:sys/linux"
import "core:sys/posix"

import wl "shared:odin-wayland"
import "shared:odin-wayland/ext"
import "shared:odin-wayland/wlr"
import "shared:odin-wayland/wp"
import "shared:odin-wayland/xdg"

Platform :: struct {
	display:           ^wl.display,
	registry:          ^wl.registry,
	compositor:        ^wl.compositor,
	wm_base:           ^xdg.wm_base,
	viewporter:        ^wp.viewporter, // optional, as is fractional_scales
	fractional_scales: ^wp.fractional_scale_manager_v1,
	layer_shell:       ^wlr.layer_shell_v1, // optional, only window_create_overlay needs it
	lock_manager:      ^ext.session_lock_manager_v1, // optional, only session_lock needs it
	lock:              ^ext.session_lock_v1, // nil unless lock_state is Pending or Locked
	lock_state:        Lock_State,
	seat:              ^wl.seat,
	pointer:           ^wl.pointer,
	cursor_shapes:     ^wp.cursor_shape_manager_v1, // optional
	cursor_device:     ^wp.cursor_shape_device_v1, // of the pointer, made when first needed
	enter_serial:      u32, // of the pointer's last enter, which setting the cursor has to name
	wake_fd:           linux.Fd,
	ctx:               runtime.Context,
	windows:           [dynamic]^Window,
	outputs:           [dynamic]^Output, // the monitors plugged in now
	hovered:           ^Window, // the window under the pointer
	keyboard:          Keyboard,
	scroll:            Scroll_Frame,
	look:              System_Look,
}

init :: proc(p: ^Platform) -> bool {
	p.ctx = context
	p.look = {
		accent          = DEFAULT_ACCENT,
		caret_blink_ms  = 530,
		double_click_ms = 400,
	}
	p.display = wl.display_connect(nil)
	if p.display == nil do return false
	wake_fd, err := linux.eventfd(0, {.CLOEXEC, .NONBLOCK})
	if err != .NONE {
		wl.display_disconnect(p.display)
		return false
	}
	p.wake_fd = wake_fd
	// Before the roundtrips, which bring the keymap.
	if !keyboard_init(&p.keyboard, locale_name()) {
		wl.display_disconnect(p.display)
		linux.close(wake_fd)
		return false
	}
	p.registry = wl.display_get_registry(p.display)
	wl.registry_add_listener(p.registry, &registry_listener, p)
	// The first roundtrip brings the globals, the second what the seat can do.
	answered := wl.display_roundtrip(p.display) >= 0 && wl.display_roundtrip(p.display) >= 0
	if !answered || p.compositor == nil || p.wm_base == nil {
		shutdown(p)
		return false
	}
	return true
}

shutdown :: proc(p: ^Platform) {
	if p.display == nil do return
	session_lock_abandon(p)
	for len(p.windows) > 0 do window_destroy(p.windows[len(p.windows) - 1])
	delete(p.windows)
	for o in p.outputs do output_destroy(o)
	delete(p.outputs)
	keyboard_destroy(&p.keyboard)
	pointer_destroy(p)
	if p.cursor_shapes != nil do wp.cursor_shape_manager_v1_destroy(p.cursor_shapes)
	if p.seat != nil do wl.seat_release(p.seat)
	if p.fractional_scales != nil do wp.fractional_scale_manager_v1_destroy(p.fractional_scales)
	if p.viewporter != nil do wp.viewporter_destroy(p.viewporter)
	// Its destroy request is newer than the oldest version bound, and disconnecting ends it anyway.
	if p.layer_shell != nil do wl.proxy_destroy((^wl.proxy)(p.layer_shell))
	if p.lock_manager != nil do ext.session_lock_manager_v1_destroy(p.lock_manager)
	if p.wm_base != nil do xdg.wm_base_destroy(p.wm_base)
	if p.compositor != nil do wl.compositor_destroy(p.compositor)
	wl.registry_destroy(p.registry)
	wl.display_disconnect(p.display)
	linux.close(p.wake_fd)
	p^ = {}
}

// quit means the connection to the compositor is gone.
pump :: proc(p: ^Platform) -> (quit: bool) {
	for wl.display_prepare_read(p.display) != 0 {
		if wl.display_dispatch_pending(p.display) < 0 do return true
	}
	socket := [1]linux.Poll_Fd{{fd = linux.Fd(wl.display_get_fd(p.display))}}
	poll_display(p, socket[:], 0)
	if wl.display_dispatch_pending(p.display) < 0 do return true
	// Last: that one read took all the socket held, so a release that had arrived has cancelled its repeat.
	keyboard_repeat(&p.keyboard)
	return false
}

// Only reads: pump is what turns what arrived into events.
wait :: proc(p: ^Platform, ms: u32) -> (woke: bool) {
	// The Vulkan driver reads the same connection, so the intent to read comes before the poll.
	if wl.display_prepare_read(p.display) != 0 do return true
	fds := [2]linux.Poll_Fd{{fd = linux.Fd(wl.display_get_fd(p.display))}, {fd = p.wake_fd, events = {.IN}}}
	timeout: i32 = -1 if ms == max(u32) else i32(min(ms, u32(max(i32))))
	repeat_in := repeat_poll_ms(p.keyboard.repeat, key_clock())
	if repeat_in >= 0 && (timeout < 0 || repeat_in < timeout) do timeout = repeat_in
	ready := poll_display(p, fds[:], timeout)
	if fds[1].revents != {} {
		count: [8]u8
		linux.read(p.wake_fd, count[:])
	}
	return ready > 0 || repeat_poll_ms(p.keyboard.repeat, key_clock()) == 0
}

wake :: proc "contextless" (p: ^Platform) {
	one := transmute([8]u8)u64(1)
	linux.write(p.wake_fd, one[:])
}

look :: proc(p: ^Platform) -> System_Look {
	return p.look
}

// What follows prepare_read: flush, sleep up to ms on the socket (fds[0]) and the rest, then read or
// cancel. A flush that stopped at a full socket also waits for room, or what is left could sleep as
// long as the poll does.
@(private = "file")
poll_display :: proc(p: ^Platform, fds: []linux.Poll_Fd, ms: i32) -> (ready: i32) {
	socket := &fds[0]
	socket.events = {.IN}
	if wl.display_flush(p.display) < 0 && posix.errno() == .EAGAIN do socket.events += {.OUT}
	ready, _ = linux.poll(fds, ms)
	if .OUT in socket.revents do wl.display_flush(p.display)
	// An error or hangup is read too, so that libwayland records it.
	if socket.revents - {.OUT} != {} do wl.display_read_events(p.display)
	else do wl.display_cancel_read(p.display)
	return
}

// The newest versions the listeners handle. The bindings come from the system and can be newer: a
// higher version here needs a proc for each event it adds, and `just wayland` to require its package.
@(private)
COMPOSITOR_VERSION :: 6
@(private)
WM_BASE_VERSION :: 6
@(private)
SEAT_VERSION :: 9

// libwayland aborts on an event whose listener proc is nil, so every listener sets all that its version can send.
@(private)
registry_listener := wl.registry_listener {
	global = proc "c" (data: rawptr, registry: ^wl.registry, name: u32, interface: cstring, version: u32) {
		p := (^Platform)(data)
		context = p.ctx
		switch string(interface) {
		case "wl_compositor":
			p.compositor = (^wl.compositor)(
				wl.registry_bind(registry, name, &wl.compositor_interface, min(version, COMPOSITOR_VERSION)),
			)
		case "wl_output":
			output_add(p, registry, name, version)
		case "xdg_wm_base":
			p.wm_base = (^xdg.wm_base)(
				wl.registry_bind(registry, name, &xdg.wm_base_interface, min(version, WM_BASE_VERSION)),
			)
			xdg.wm_base_add_listener(p.wm_base, &wm_base_listener, p)
		case "zwlr_layer_shell_v1":
			p.layer_shell = (^wlr.layer_shell_v1)(
				wl.registry_bind(registry, name, &wlr.layer_shell_v1_interface, min(version, LAYER_SHELL_VERSION)),
			)
		case "ext_session_lock_manager_v1":
			p.lock_manager = (^ext.session_lock_manager_v1)(
				wl.registry_bind(
					registry,
					name,
					&ext.session_lock_manager_v1_interface,
					min(version, SESSION_LOCK_VERSION),
				),
			)
		case "wp_viewporter":
			p.viewporter = (^wp.viewporter)(
				wl.registry_bind(registry, name, &wp.viewporter_interface, min(version, VIEWPORTER_VERSION)),
			)
		case "wp_fractional_scale_manager_v1":
			p.fractional_scales = (^wp.fractional_scale_manager_v1)(
				wl.registry_bind(
					registry,
					name,
					&wp.fractional_scale_manager_v1_interface,
					min(version, FRACTIONAL_SCALE_VERSION),
				),
			)
		case "wp_cursor_shape_manager_v1":
			p.cursor_shapes = (^wp.cursor_shape_manager_v1)(
				wl.registry_bind(
					registry,
					name,
					&wp.cursor_shape_manager_v1_interface,
					min(version, CURSOR_SHAPE_VERSION),
				),
			)
		case "wl_seat":
			// Scrolling needs wl_pointer.frame, which is new in version 5.
			if p.seat == nil && version >= 5 {
				p.seat = (^wl.seat)(wl.registry_bind(registry, name, &wl.seat_interface, min(version, SEAT_VERSION)))
				wl.seat_add_listener(p.seat, &seat_listener, p)
			}
		}
	},
	global_remove = proc "c" (data: rawptr, registry: ^wl.registry, name: u32) {
		p := (^Platform)(data)
		context = p.ctx
		output_remove(p, name)
	},
}

@(private)
wm_base_listener := xdg.wm_base_listener {
	ping = proc "c" (data: rawptr, wm_base: ^xdg.wm_base, serial: u32) {
		xdg.wm_base_pong(wm_base, serial)
	},
}
