package platform

import "core:testing"
import "core:time"

import "../input"

@(test)
keys_map_by_symbol_then_position :: proc(t: ^testing.T) {
	cases := [?]struct {
		name: string,
		code: u32,
		syms: Key_Syms,
		want: input.Key,
	} {
		{"US letter", 30, {unshifted = 'a', current = 'a'}, .A},
		{"AZERTY letter beats the position", 16, {unshifted = 'a'}, .A},
		{"AZERTY 1", 2, {unshifted = '&', shifted = '1'}, .N1},
		{"AZERTY 6, on the minus sign", 7, {unshifted = '-', shifted = '6'}, .N6},
		{"AZERTY 0", 11, {unshifted = 0xe0, shifted = '0'}, .N0},
		{"shifted digit off the digit row", 12, {unshifted = '-', shifted = '5'}, .Minus},
		{"AltGr symbol off the keypad", 9, {unshifted = '8', current = '['}, .N8},
		{"Cyrillic, Latin layout is Dvorak", 31, {unshifted = 0x6d9, latin = 'o'}, .O},
		{"Russian full stop", 53, {unshifted = '.', latin = '/'}, .Period},
		{"Cyrillic alone, top row", 16, {unshifted = 0x6ca}, .Q},
		{"Cyrillic alone, home row", 41, {unshifted = 0x6a3}, .Grave},
		{"Cyrillic alone, bottom row", 51, {unshifted = 0x6c2}, .Comma},
		{"German dead acute", 13, {unshifted = 0xfe51}, .Equals},
		{"Num Lock on", 71, {unshifted = 0xff95, current = 0xffb7}, .Pad_7},
		{"Num Lock off", 71, {unshifted = 0xff95, current = 0xff95}, .Home},
		{"Num Lock off, keypad 5", 76, {unshifted = 0xff9d, current = 0xff9d}, .Clear},
		{"Num Lock on, keypad point", 83, {unshifted = 0xff9f, current = 0xffae}, .Pad_Decimal},
		{"French keypad that types a plain point", 83, {unshifted = 0xff9f, current = '.'}, .Pad_Decimal},
		{"Persian keypad point", 83, {unshifted = 0xff9f, current = 0x100066b}, .Pad_Decimal},
		{"Num Lock off, keypad Delete", 83, {unshifted = 0xff9f, current = 0xff9f}, .Delete},
		{"keypad equals", 117, {unshifted = 0xffbd, current = 0xffbd}, .Equals},
		{"function key", 194, {unshifted = 0xffd5}, .F24},
		{"AltGr", 100, {unshifted = 0xfe03}, .Alt},
		{"right Super", 126, {unshifted = 0xffec}, .Right_Win},
		{"no symbol and no US position", 86, {unshifted = '<'}, .None},
	}
	for c in cases {
		got := key_map(c.code, c.syms)
		testing.expectf(t, got == c.want, "%s: got %v, want %v", c.name, got, c.want)
	}
}

@(test)
keys_repeat_only_while_held_and_focused :: proc(t: ^testing.T) {
	Press :: struct {
		code:    u32,
		repeats: bool,
	}
	Release :: distinct u32
	Focus_Lost :: struct {}
	Configure :: struct {
		per_second, delay_ms: i32,
	}
	Take :: struct {
		code:    u32,
		poll_ms: i32,
	}
	Step :: struct {
		ms:  time.Duration,
		act: union {
			Press,
			Release,
			Focus_Lost,
			Configure,
			Take,
		},
	}
	A, S, SHIFT :: Press{30, true}, Press{31, true}, Press{42, false}
	cases := [?]struct {
		name:  string,
		steps: []Step,
	} {
		{
			"after the delay, then at the rate",
			{{0, A}, {599, Take{0, 1}}, {600, Take{30, 40}}, {620, Take{0, 20}}, {650, Take{30, 30}}},
		},
		{"a stall drops what it missed", {{0, A}, {640, Take{30, 40}}, {2000, Take{30, 40}}, {2000, Take{0, 40}}}},
		{"a release read after a stall", {{0, A}, {2000, Release(30)}, {2000, Take{0, -1}}}},
		{"focus lost", {{0, A}, {100, Focus_Lost{}}, {2000, Take{0, -1}}}},
		{
			"the newest repeating key wins",
			{
				{0, A},
				{100, S},
				{200, Release(30)},
				{300, SHIFT},
				{400, Release(42)},
				{700, Take{31, 40}},
				{710, Release(31)},
				{2000, Take{0, -1}},
			},
		},
		{"a new rate and delay", {{0, Configure{30, 200}}, {0, A}, {199, Take{0, 1}}, {200, Take{30, 34}}}},
		{"a new rate while held", {{0, A}, {100, Configure{10, 600}}, {600, Take{30, 100}}}},
		{"an absurd rate still waits", {{0, Configure{max(i32), 600}}, {0, A}, {600, Take{30, 1}}}},
		{"rate zero", {{0, A}, {100, Configure{0, 600}}, {700, Take{0, -1}}, {800, A}, {2000, Take{0, -1}}}},
	}
	for c in cases {
		r: Key_Repeat
		repeat_configure(&r, 25, 600)
		for step in c.steps {
			now := step.ms * time.Millisecond
			switch v in step.act {
			case Press:
				repeat_press(&r, v.code, v.repeats, now)
			case Release:
				repeat_release(&r, u32(v))
			case Focus_Lost:
				repeat_focus_lost(&r)
			case Configure:
				repeat_configure(&r, v.per_second, v.delay_ms)
			case Take:
				code, _ := repeat_take(&r, now)
				got := Take{code, repeat_poll_ms(r, now)}
				testing.expectf(t, got == v, "%s at %v: got %v, want %v", c.name, now, got, v)
			}
		}
	}
}
