#+build linux
package platform

import "../input"

// The axis events of one wl_pointer.frame, with Wayland's signs: positive is right and down.
@(private)
Scroll_Frame :: struct {
	pixels:   [2]f32,
	discrete: [2]i32, // notches, from a seat older than v8
	value120: [2]i32, // 120ths of a notch
	stop:     bool,
}

// A wheel sends its notches along with the pixels they stand for. A touchpad sends pixels only.
@(private)
scroll_wheel :: proc(s: Scroll_Frame, scale: f32) -> (e: input.Wheel_Event, ok: bool) {
	switch {
	case s.value120 != {}:
		e.delta = {f32(s.value120.x), f32(s.value120.y)} / 120
		e.precise = s.value120.x % 120 != 0 || s.value120.y % 120 != 0
	case s.discrete != {}:
		e.delta = {f32(s.discrete.x), f32(s.discrete.y)}
	case:
		e.delta = s.pixels * scale
		e.unit = .Pixels
		e.precise = true
	}
	e.delta.y = -e.delta.y
	e.stop = s.stop
	return e, e.delta != {} || e.stop
}
