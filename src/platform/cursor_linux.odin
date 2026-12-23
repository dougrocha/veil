#+build linux
package platform

import wl "shared:odin-wayland"
import "shared:odin-wayland/wp"

import "../input"

@(private)
CURSOR_SHAPE_VERSION :: 1

// Hidden has no shape: it is set with no surface instead.
@(private = "file", rodata)
CURSOR_SHAPES := [input.Cursor]wp.cursor_shape_device_v1_shape {
	.Arrow       = .default,
	.IBeam       = .text,
	.Hand        = .pointer,
	.Resize_EW   = .ew_resize,
	.Resize_NS   = .ns_resize,
	.Resize_NWSE = .nwse_resize,
	.Resize_NESW = .nesw_resize,
	.Move        = .move,
	.Wait        = .wait,
	.Progress    = .progress,
	.Not_Allowed = .not_allowed,
	.Crosshair   = .crosshair,
	.Hidden      = {},
}

// The cursor while the pointer is over the window.
window_set_cursor :: proc(w: ^Window, cursor: input.Cursor) {
	if w.cursor == cursor do return
	w.cursor = cursor
	if w.platform.hovered == w do cursor_apply(w.platform)
}

// The compositor forgets the cursor when the pointer leaves, so this runs on every enter too. Without
// wp_cursor_shape the cursor is left alone, Hidden too: a hidden one couldn't be brought back.
@(private)
cursor_apply :: proc(p: ^Platform) {
	w := p.hovered
	if w == nil || p.pointer == nil || p.cursor_shapes == nil do return
	if w.cursor == .Hidden {
		wl.pointer_set_cursor(p.pointer, p.enter_serial, nil, 0, 0)
		return
	}
	if p.cursor_device == nil {
		p.cursor_device = wp.cursor_shape_manager_v1_get_pointer(p.cursor_shapes, p.pointer)
	}
	wp.cursor_shape_device_v1_set_shape(p.cursor_device, p.enter_serial, CURSOR_SHAPES[w.cursor])
}

@(private)
pointer_destroy :: proc(p: ^Platform) {
	if p.cursor_device != nil do wp.cursor_shape_device_v1_destroy(p.cursor_device)
	if p.pointer != nil do wl.pointer_release(p.pointer)
	p.cursor_device = nil
	p.pointer = nil
}
