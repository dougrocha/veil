#+build linux
package platform

import wl "shared:odin-wayland"
import "shared:odin-wayland/wp"

import "../input"

// The newest version of each that the listeners handle.
@(private)
VIEWPORTER_VERSION :: 1
@(private)
FRACTIONAL_SCALE_VERSION :: 1

// wp_fractional_scale counts in 120ths, and so does everything here.
@(private = "file")
SCALE_ONE :: 120

// With viewporter and fractional-scale the buffer has exactly the pixels the window covers, and a
// viewport maps it back to the window's logical size. Without them the scale is a whole number: the
// one the compositor prefers, or before wl_compositor 6 the largest of the outputs the window is on.
@(private)
window_scale_init :: proc(w: ^Window) {
	w.scale = 1
	w.buffer_scale = 1
	wl.surface_add_listener(w.surface, &surface_listener, w)
	p := w.platform
	if p.viewporter == nil || p.fractional_scales == nil do return
	w.viewport = wp.viewporter_get_viewport(p.viewporter, w.surface)
	w.fractional = wp.fractional_scale_manager_v1_get_fractional_scale(p.fractional_scales, w.surface)
	wp.fractional_scale_v1_add_listener(w.fractional, &fractional_scale_listener, w)
}

@(private)
window_scale_destroy :: proc(w: ^Window) {
	if w.fractional != nil do wp.fractional_scale_v1_destroy(w.fractional)
	if w.viewport != nil do wp.viewport_destroy(w.viewport)
	delete(w.entered)
}

// Derives client and scale from the logical size and what the compositor said about scale, and reports
// what changed. A new scale is reported before the size that follows from it, as on Windows.
@(private)
window_update :: proc(w: ^Window, maximized: bool) {
	scale120: i32 = SCALE_ONE
	switch {
	// A compositor also sends the whole number it rounds its fraction up to, which is not for us.
	case w.viewport != nil:
		if w.preferred_fraction != 0 do scale120 = w.preferred_fraction
	case w.preferred_scale != 0:
		scale120 = w.preferred_scale * SCALE_ONE
	case:
		for o in w.entered do scale120 = max(scale120, o.scale * SCALE_ONE)
	}

	scale := f32(scale120) / SCALE_ONE
	rescaled := scale != w.scale
	if rescaled {
		w.pointer *= scale / w.scale // where it was, in the new pixels, for a click before it moves
		w.scale = scale
		dpi := u32((96 * scale120 + SCALE_ONE / 2) / SCALE_ONE)
		event_push(w, input.Scale_Event{dpi = dpi, scale = scale})
	}
	// Halfway rounds up, as wp_fractional_scale asks.
	client := (w.logical * scale120 + SCALE_ONE / 2) / SCALE_ONE
	if client != w.client || maximized != w.maximized {
		w.client = client
		w.maximized = maximized
		event_push(w, input.Resize_Event{size = client, maximized = maximized})
	}
	// A resting pointer gets no motion from the compositor, and it is at other pixels now.
	if rescaled && w.platform.hovered == w {
		event_push(w, input.Mouse_Move{pos = w.pointer, mods = w.platform.keyboard.mods})
	}
}

// Sent just before a present, so that it takes effect with a buffer of the matching size: a buffer
// that its whole-number scale doesn't divide is a protocol error.
@(private)
window_send_scale :: proc(w: ^Window) {
	if w.viewport != nil {
		if w.destination != w.logical {
			w.destination = w.logical
			wp.viewport_set_destination(w.viewport, w.logical.x, w.logical.y)
		}
	} else if whole := i32(w.scale); whole != w.buffer_scale {
		w.buffer_scale = whole
		wl.surface_set_buffer_scale(w.surface, whole)
	}
}

@(private)
surface_listener := wl.surface_listener {
	enter = proc "c" (data: rawptr, surface: ^wl.surface, output: ^wl.output) {
		w := (^Window)(data)
		context = w.platform.ctx
		window_entered(w, output)
	},
	leave = proc "c" (data: rawptr, surface: ^wl.surface, output: ^wl.output) {
		w := (^Window)(data)
		context = w.platform.ctx
		for o in w.entered {
			if o.handle != output do continue
			window_left(w, o)
			return
		}
	},
	preferred_buffer_scale = proc "c" (data: rawptr, surface: ^wl.surface, factor: i32) {
		w := (^Window)(data)
		context = w.platform.ctx
		w.preferred_scale = factor
		window_update(w, w.maximized)
	},
	preferred_buffer_transform = proc "c" (data: rawptr, surface: ^wl.surface, transform: wl.output_transform) {},
}

@(private)
fractional_scale_listener := wp.fractional_scale_v1_listener {
	preferred_scale = proc "c" (data: rawptr, fractional: ^wp.fractional_scale_v1, scale: u32) {
		w := (^Window)(data)
		context = w.platform.ctx
		w.preferred_fraction = i32(scale)
		window_update(w, w.maximized)
	},
}
