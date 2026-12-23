package platform

import "core:testing"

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
