package input

import "core:testing"

@(private = "file")
SUPER_PAD_7 :: "Super+Num 7" when ODIN_OS == .Linux else "Win+Num 7"

@(test)
key_labels :: proc(t: ^testing.T) {
	cases := [?]struct {
		combo: Key_Combo,
		want:  string,
	} {
		{{.K, {.Ctrl, .Alt}}, "Ctrl+Alt+K"},
		{{.N5, {.Shift}}, "Shift+5"},
		{{.F12, {}}, "F12"},
		{{.Comma, {.Ctrl}}, "Ctrl+,"},
		{{.Pad_7, {.Win}}, SUPER_PAD_7},
		{{.Escape, {}}, "Esc"},
		{{Key(0xE5), {}}, "Key E5"},
	}
	for c in cases {
		got := key_label(c.combo, context.temp_allocator)
		testing.expectf(t, got == c.want, "%v: got %q, want %q", c.combo, got, c.want)
	}
}

@(test)
modifier_keys :: proc(t: ^testing.T) {
	testing.expect(t, key_is_modifier(.Shift))
	testing.expect(t, key_is_modifier(.Right_Win))
	testing.expect(t, !key_is_modifier(.A))
	testing.expect(t, u16(Key.A) == 0x41 && u16(Key.Quote) == 0xDE && u16(Key.F24) == 0x87)
}
