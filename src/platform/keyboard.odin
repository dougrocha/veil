package platform

import "core:time"

import "../input"

Key_Syms :: struct {
	unshifted, latin, shifted, current: u32,
}

Repeating_Key :: struct {
	code: u32,
	due:  time.Duration,
}

Key_Repeat :: struct {
	per_second: i32,
	delay:      time.Duration,
	held:       Maybe(Repeating_Key),
}

@(private)
key_map :: proc(evdev_code: u32, syms: Key_Syms) -> input.Key {
	KEYPAD_FIRST, KEYPAD_LAST :: 0xff80, 0xffbd
	KEYPAD_DELETE :: 0xff9f
	DIGIT_ROW_FIRST, DIGIT_ROW_LAST :: 2, 11

	if syms.current >= KEYPAD_FIRST && syms.current <= KEYPAD_LAST {
		if key := key_from_sym(syms.current); key != .None do return key
	}
	// Some layouts type a symbol of their own on the keypad's decimal key: a plain point in fr(oss).
	if syms.unshifted == KEYPAD_DELETE && syms.current != KEYPAD_DELETE && syms.current != 0 do return .Pad_Decimal
	if evdev_code >= DIGIT_ROW_FIRST && evdev_code <= DIGIT_ROW_LAST {
		for sym in ([2]u32{syms.unshifted, syms.shifted}) {
			if sym >= '0' && sym <= '9' do return input.Key(sym)
		}
	}
	if key := key_from_sym(syms.unshifted); key != .None do return key
	if key := key_from_sym(syms.latin); key != .None do return key
	return key_from_position(evdev_code)
}

@(private = "file")
key_from_position :: proc(code: u32) -> input.Key {
	ROWS := [?]struct {
		first: u32,
		syms:  string,
	}{{2, "1234567890-="}, {16, "qwertyuiop[]"}, {30, "asdfghjkl;'`"}, {43, "\\zxcvbnm,./"}}

	for row in ROWS {
		if code >= row.first && int(code - row.first) < len(row.syms) {
			return key_from_sym(u32(row.syms[code - row.first]))
		}
	}
	return .None
}

@(private = "file", rodata)
NAMED_SYMS := [?]struct {
	sym: u32,
	key: input.Key,
} {
	{';', .Semicolon},
	{'=', .Equals},
	{',', .Comma},
	{'-', .Minus},
	{'.', .Period},
	{'/', .Slash},
	{'`', .Grave},
	{'[', .Left_Bracket},
	{'\\', .Backslash},
	{']', .Right_Bracket},
	{'\'', .Quote},
	{0xff08, .Backspace},
	{0xff09, .Tab},
	{0xff0b, .Clear},
	{0xff0d, .Enter},
	{0xff13, .Pause},
	{0xff14, .Scroll_Lock},
	{0xff1b, .Escape},
	{0xff50, .Home},
	{0xff51, .Left},
	{0xff52, .Up},
	{0xff53, .Right},
	{0xff54, .Down},
	{0xff55, .Page_Up},
	{0xff56, .Page_Down},
	{0xff57, .End},
	{0xff61, .Print_Screen},
	{0xff63, .Insert},
	{0xff67, .Menu},
	{0xff7f, .Num_Lock},
	{0xff8d, .Enter},
	{0xff9d, .Clear},
	{0xff9e, .Insert},
	{0xff9f, .Delete},
	{0xffaa, .Pad_Multiply},
	{0xffab, .Pad_Add},
	{0xffac, .Pad_Decimal},
	{0xffad, .Pad_Subtract},
	{0xffae, .Pad_Decimal},
	{0xffaf, .Pad_Divide},
	{0xffbd, .Equals},
	{0xffe5, .Caps_Lock},
	{0xffeb, .Left_Win},
	{0xffec, .Right_Win},
	{0xffff, .Delete},
}

@(private = "file")
key_from_sym :: proc(sym: u32) -> input.Key {
	switch sym {
	case 'a' ..= 'z':
		return input.Key(sym - 'a' + u32(input.Key.A))
	case '0' ..= '9', ' ':
		return input.Key(sym)
	case 0xffb0 ..= 0xffb9:
		return input.Key(sym - 0xffb0 + u32(input.Key.Pad_0))
	case 0xffbe ..= 0xffd5:
		return input.Key(sym - 0xffbe + u32(input.Key.F1))
	case 0xff95 ..= 0xff9c:
		return key_from_sym(sym - 0xff95 + 0xff50)
	case 0xffe1, 0xffe2:
		return .Shift
	case 0xffe3, 0xffe4:
		return .Ctrl
	case 0xffe7 ..= 0xffea, 0xfe03:
		return .Alt
	}
	for named in NAMED_SYMS do if named.sym == sym do return named.key
	return .None
}

@(private)
repeat_configure :: proc(r: ^Key_Repeat, per_second, delay_ms: i32) {
	r.per_second = per_second
	r.delay = time.Duration(delay_ms) * time.Millisecond
	if per_second <= 0 do r.held = nil
}

@(private)
repeat_press :: proc(r: ^Key_Repeat, code: u32, key_repeats: bool, now: time.Duration) {
	if key_repeats && r.per_second > 0 do r.held = Repeating_Key{code, now + r.delay}
}

@(private)
repeat_release :: proc(r: ^Key_Repeat, code: u32) {
	if held, ok := r.held.?; ok && held.code == code do r.held = nil
}

@(private)
repeat_focus_lost :: proc(r: ^Key_Repeat) {
	r.held = nil
}

@(private)
repeat_take :: proc(r: ^Key_Repeat, now: time.Duration) -> (code: u32, ok: bool) {
	held := (&r.held.?) or_return
	if now < held.due do return
	step := max(time.Second / time.Duration(r.per_second), time.Millisecond)
	held.due += step
	if held.due <= now do held.due = now + step
	return held.code, true
}

@(private)
repeat_poll_ms :: proc(r: Key_Repeat, now: time.Duration) -> i32 {
	held, ok := r.held.?
	if !ok do return -1
	return i32((max(held.due - now, 0) + time.Millisecond - 1) / time.Millisecond)
}
