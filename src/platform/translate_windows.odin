#+build windows
package platform

import "core:mem/virtual"
import "core:unicode/utf16"
import "core:unicode/utf8"
import win "core:sys/windows"

import "../input"

Click_Tracker :: struct {
	button: input.Mouse_Button,
	pos:    [2]i32,
	time:   u32,
	count:  u8,
}

click_track :: proc(
	t: ^Click_Tracker,
	button: input.Mouse_Button,
	pos: [2]i32,
	time_ms: u32,
	max_ms: u32,
	slop: [2]i32,
) -> u8 {
	near := abs(pos.x - t.pos.x) <= slop.x / 2 && abs(pos.y - t.pos.y) <= slop.y / 2
	soon := time_ms - t.time <= max_ms
	if t.count > 0 && t.button == button && near && soon && t.count < 3 {
		t.count += 1
	} else {
		t.count = 1
	}
	t.button = button
	t.pos = pos
	t.time = time_ms
	return t.count
}

Surrogate_Result :: enum u8 {
	Pending,
	Rune,
	Ignore,
}

surrogate_join :: proc(high: ^u16, unit: u16) -> (r: rune, result: Surrogate_Result) {
	switch {
	case unit >= 0xD800 && unit <= 0xDBFF:
		high^ = unit
		return 0, .Pending
	case unit >= 0xDC00 && unit <= 0xDFFF:
		if high^ == 0 do return 0, .Ignore
		r = utf16.decode_surrogate_pair(rune(high^), rune(unit))
		high^ = 0
		return r, .Rune
	}
	high^ = 0
	return rune(unit), .Rune
}

char_is_text :: proc(r: rune) -> bool {
	return r >= 0x20 && r != 0x7F && !(r >= 0x80 && r < 0xA0)
}

utf16_cursor_to_utf8 :: proc(units: []u16, cursor: int) -> int {
	offset := 0
	i := 0
	for i < len(units) && i < cursor {
		unit := units[i]
		r := rune(unit)
		step := 1
		if unit >= 0xD800 && unit <= 0xDBFF && i + 1 < len(units) {
			r = utf16.decode_surrogate_pair(rune(unit), rune(units[i + 1]))
			step = 2
		}
		offset += utf8.rune_size(r)
		i += step
	}
	return offset
}

@(private)
mods_now :: proc() -> (mods: input.Mods) {
	if win.GetKeyState(win.VK_CONTROL) < 0 do mods += {.Ctrl}
	if win.GetKeyState(win.VK_SHIFT) < 0 do mods += {.Shift}
	if win.GetKeyState(win.VK_MENU) < 0 do mods += {.Alt}
	if win.GetKeyState(win.VK_LWIN) < 0 || win.GetKeyState(win.VK_RWIN) < 0 do mods += {.Win}
	return
}

@(private)
mods_from_wparam :: proc(wparam: win.WPARAM) -> (mods: input.Mods) {
	keys := win.LOWORD(u32(wparam))
	if keys & win.MK_CONTROL != 0 do mods += {.Ctrl}
	if keys & win.MK_SHIFT != 0 do mods += {.Shift}
	if win.GetKeyState(win.VK_MENU) < 0 do mods += {.Alt}
	if win.GetKeyState(win.VK_LWIN) < 0 || win.GetKeyState(win.VK_RWIN) < 0 do mods += {.Win}
	return
}

@(private)
double_click_slop :: proc(w: ^Window) -> [2]i32 {
	return {
		win.GetSystemMetricsForDpi(win.SM_CXDOUBLECLK, w.dpi),
		win.GetSystemMetricsForDpi(win.SM_CYDOUBLECLK, w.dpi),
	}
}

@(private)
track_leave :: proc(w: ^Window, hwnd: win.HWND, tracking: Tracking) {
	if w.tracking == tracking do return
	flags: u32 = win.TME_LEAVE
	if tracking == .Nonclient do flags |= win.TME_NONCLIENT
	tme := win.TRACKMOUSEEVENT {
		cbSize    = size_of(win.TRACKMOUSEEVENT),
		dwFlags   = flags,
		hwndTrack = hwnd,
	}
	win.TrackMouseEvent(&tme)
	w.tracking = tracking
}

@(private)
mouse_button :: proc(
	w: ^Window,
	hwnd: win.HWND,
	button: input.Mouse_Button,
	down: bool,
	wparam: win.WPARAM,
	lparam: win.LPARAM,
) {
	pt := [2]i32{win.GET_X_LPARAM(lparam), win.GET_Y_LPARAM(lparam)}
	pos := [2]f32{f32(pt.x), f32(pt.y)}
	mods := mods_from_wparam(wparam)
	clicks := w.clicks.count
	if down {
		clicks = click_track(
			&w.clicks,
			button,
			pt,
			u32(GetMessageTime()),
			w.platform.look.double_click_ms,
			double_click_slop(w),
		)
		if w.buttons_down == {} && !w.background do win.SetCapture(hwnd)
		w.buttons_down += {button}
	} else {
		w.buttons_down -= {button}
		if w.buttons_down == {} && win.GetCapture() == hwnd do win.ReleaseCapture()
	}
	event_push(w, input.Mouse_Event{pos = pos, button = button, down = down, clicks = clicks, mods = mods})
}

@(private)
mouse_wheel :: proc(w: ^Window, hwnd: win.HWND, horizontal: bool, wparam: win.WPARAM, lparam: win.LPARAM) {
	pt := win.POINT{win.GET_X_LPARAM(lparam), win.GET_Y_LPARAM(lparam)}
	win.ScreenToClient(hwnd, &pt)
	raw := i32(win.GET_WHEEL_DELTA_WPARAM(wparam))
	notches := f32(raw) / win.WHEEL_DELTA
	delta := [2]f32{notches, 0} if horizontal else [2]f32{0, notches}
	event_push(
		w,
		input.Wheel_Event {
			pos = {f32(pt.x), f32(pt.y)},
			delta = delta,
			precise = raw % win.WHEEL_DELTA != 0,
			mods = mods_from_wparam(wparam),
		},
	)
}

@(private)
key_message :: proc(w: ^Window, down: bool, wparam: win.WPARAM, lparam: win.LPARAM) {
	vk := u16(wparam)
	if vk == VK_PROCESSKEY do return
	flags := u32(lparam >> 16)
	scan := u16(flags & 0xFF)
	if flags & 0x100 != 0 do scan |= 0xE000
	event_push(
		w,
		input.Key_Event {
			key = input.Key(vk),
			scan = scan,
			mods = mods_now(),
			down = down,
			repeat = down && flags & 0x4000 != 0,
		},
	)
}

@(private)
char_message :: proc(w: ^Window, unit: u16) {
	r, result := surrogate_join(&w.high_surrogate, unit)
	if result != .Rune || !char_is_text(r) do return
	bytes, n := utf8.encode_rune(r)
	text_push(w, string(bytes[:n]))
}

@(private)
text_push :: proc(w: ^Window, text: string) {
	if len(text) == 0 do return
	if n := len(w.events); n > 0 {
		if last, is_text := w.events[n - 1].(input.Text_Event); is_text {
			joined := make([]u8, len(last.text) + len(text), virtual.arena_allocator(&w.text_arena))
			copy(joined, last.text)
			copy(joined[len(last.text):], text)
			w.events[n - 1] = input.Text_Event{text = string(joined)}
			return
		}
	}
	event_push(w, input.Text_Event{text = event_text(w, text)})
}
