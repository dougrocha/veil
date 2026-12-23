#+build linux
package platform

import wl "shared:odin-wayland"

import "../input"

// The width of the box a second click has to land in, in logical pixels, as Windows' SM_CXDOUBLECLK.
@(private = "file")
CLICK_SLOP :: [2]i32{4, 4}

@(private)
seat_listener := wl.seat_listener {
	capabilities = proc "c" (data: rawptr, seat: ^wl.seat, capabilities: wl.seat_capability) {
		p := (^Platform)(data)
		context = p.ctx
		// A plain enum in the bindings, but the value is a bitfield.
		has_pointer := u32(capabilities) & u32(wl.seat_capability.pointer) != 0
		if has_pointer && p.pointer == nil {
			p.pointer = wl.seat_get_pointer(seat)
			wl.pointer_add_listener(p.pointer, &pointer_listener, p)
		} else if !has_pointer && p.pointer != nil {
			pointer_destroy(p)
			pointer_left(p)
		}
		has_keyboard := u32(capabilities) & u32(wl.seat_capability.keyboard) != 0
		if has_keyboard && p.keyboard.device == nil {
			p.keyboard.device = wl.seat_get_keyboard(seat)
			wl.keyboard_add_listener(p.keyboard.device, &keyboard_listener, p)
		} else if !has_keyboard && p.keyboard.device != nil {
			keyboard_release(&p.keyboard)
		}
	},
	name = proc "c" (data: rawptr, seat: ^wl.seat, name: cstring) {},
}

@(private)
pointer_listener := wl.pointer_listener {
	enter = proc "c" (data: rawptr, pointer: ^wl.pointer, serial: u32, surface: ^wl.surface, x, y: wl.fixed_t) {
		p := (^Platform)(data)
		context = p.ctx
		p.enter_serial = serial
		for w in p.windows {
			if w.surface == surface do p.hovered = w
		}
		cursor_apply(p)
		pointer_moved(p, x, y)
	},
	leave = proc "c" (data: rawptr, pointer: ^wl.pointer, serial: u32, surface: ^wl.surface) {
		p := (^Platform)(data)
		context = p.ctx
		pointer_left(p)
	},
	motion = proc "c" (data: rawptr, pointer: ^wl.pointer, time_ms: u32, x, y: wl.fixed_t) {
		p := (^Platform)(data)
		context = p.ctx
		pointer_moved(p, x, y)
	},
	button = proc "c" (
		data: rawptr,
		pointer: ^wl.pointer,
		serial, time_ms, code: u32,
		state: wl.pointer_button_state,
	) {
		p := (^Platform)(data)
		context = p.ctx
		w := p.hovered
		button, known := mouse_button(code)
		if w == nil || !known do return
		down := state == .pressed
		if down {
			at := [2]i32{i32(w.pointer.x), i32(w.pointer.y)}
			slop := [2]i32{i32(f32(CLICK_SLOP.x) * w.scale), i32(f32(CLICK_SLOP.y) * w.scale)}
			click_track(&w.clicks, button, at, time_ms, p.look.double_click_ms, slop)
		}
		event_push(
			w,
			input.Mouse_Event {
				pos = w.pointer,
				button = button,
				down = down,
				clicks = w.clicks.count,
				mods = p.keyboard.mods,
			},
		)
	},
	axis = proc "c" (data: rawptr, pointer: ^wl.pointer, time_ms: u32, axis: wl.pointer_axis, value: wl.fixed_t) {
		(^Platform)(data).scroll.pixels[axis_index(axis)] += from_fixed(value)
	},
	axis_discrete = proc "c" (data: rawptr, pointer: ^wl.pointer, axis: wl.pointer_axis, discrete: i32) {
		(^Platform)(data).scroll.discrete[axis_index(axis)] += discrete
	},
	axis_value120 = proc "c" (data: rawptr, pointer: ^wl.pointer, axis: wl.pointer_axis, value120: i32) {
		(^Platform)(data).scroll.value120[axis_index(axis)] += value120
	},
	axis_stop = proc "c" (data: rawptr, pointer: ^wl.pointer, time_ms: u32, axis: wl.pointer_axis) {
		(^Platform)(data).scroll.stop = true
	},
	frame = proc "c" (data: rawptr, pointer: ^wl.pointer) {
		p := (^Platform)(data)
		context = p.ctx
		w := p.hovered
		scale: f32 = w.scale if w != nil else 1
		wheel, scrolled := scroll_wheel(p.scroll, scale)
		p.scroll = {}
		if w == nil || !scrolled do return
		wheel.pos = w.pointer
		wheel.mods = p.keyboard.mods
		event_push(w, wheel)
	},
	axis_source = proc "c" (data: rawptr, pointer: ^wl.pointer, source: wl.pointer_axis_source) {},
	axis_relative_direction = proc "c" (
		data: rawptr,
		pointer: ^wl.pointer,
		axis: wl.pointer_axis,
		direction: wl.pointer_axis_relative_direction,
	) {},
}

@(private = "file")
pointer_moved :: proc(p: ^Platform, x, y: wl.fixed_t) {
	w := p.hovered
	if w == nil do return
	w.pointer = [2]f32{from_fixed(x), from_fixed(y)} * w.scale
	event_push(w, input.Mouse_Move{pos = w.pointer, mods = p.keyboard.mods})
}

@(private = "file")
pointer_left :: proc(p: ^Platform) {
	if p.hovered != nil do event_push(p.hovered, input.Mouse_Leave{})
	p.hovered = nil
}

@(private = "file")
from_fixed :: proc "contextless" (value: wl.fixed_t) -> f32 {
	return f32(value) / 256
}

@(private = "file")
axis_index :: proc "contextless" (axis: wl.pointer_axis) -> int {
	return 0 if axis == .horizontal_scroll else 1
}

// The codes are linux/input-event-codes.h's. X1 is back and X2 forward, as on Windows.
@(private = "file")
mouse_button :: proc(code: u32) -> (input.Mouse_Button, bool) {
	switch code {
	case 0x110:
		return .Left, true
	case 0x111:
		return .Right, true
	case 0x112:
		return .Middle, true
	case 0x113:
		return .X1, true
	case 0x114:
		return .X2, true
	}
	return {}, false
}
