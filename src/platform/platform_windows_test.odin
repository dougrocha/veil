#+build windows
package platform

import "core:testing"
import win "core:sys/windows"

import "../input"

@(test)
click_counting :: proc(t: ^testing.T) {
	tracker: Click_Tracker
	slop := [2]i32{4, 4}
	testing.expect_value(t, click_track(&tracker, .Left, {10, 10}, 1000, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Left, {11, 9}, 1200, 500, slop), 2)
	testing.expect_value(t, click_track(&tracker, .Left, {11, 9}, 1400, 500, slop), 3)
	testing.expect_value(t, click_track(&tracker, .Left, {11, 9}, 1500, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Left, {11, 9}, 2100, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Right, {11, 9}, 2200, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Right, {20, 9}, 2300, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Right, {20, 9}, max(u32) - 10, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Right, {20, 9}, 100, 500, slop), 2)
}

@(test)
surrogates_join :: proc(t: ^testing.T) {
	high: u16
	r, result := surrogate_join(&high, 0xD83D)
	testing.expect_value(t, result, Surrogate_Result.Pending)
	r, result = surrogate_join(&high, 0xDE00)
	testing.expect_value(t, result, Surrogate_Result.Rune)
	testing.expect_value(t, r, rune(0x1F600))
	r, result = surrogate_join(&high, 0xDE00)
	testing.expect_value(t, result, Surrogate_Result.Ignore)
	r, result = surrogate_join(&high, 'a')
	testing.expect_value(t, r, 'a')
	testing.expect(t, !char_is_text(0x08) && !char_is_text(0x7F) && !char_is_text(0x1B) && !char_is_text(0x85))
	testing.expect(t, char_is_text('a') && char_is_text(0x1F600) && char_is_text(0xA0))
}

@(test)
composition_cursor :: proc(t: ^testing.T) {
	units := []u16{'a', 0x3042, 0xD83D, 0xDE00, 'b'}
	testing.expect_value(t, utf16_cursor_to_utf8(units, 0), 0)
	testing.expect_value(t, utf16_cursor_to_utf8(units, 1), 1)
	testing.expect_value(t, utf16_cursor_to_utf8(units, 2), 4)
	testing.expect_value(t, utf16_cursor_to_utf8(units, 4), 8)
	testing.expect_value(t, utf16_cursor_to_utf8(units, 5), 9)
	testing.expect_value(t, utf16_cursor_to_utf8(units, 99), 9)
	testing.expect_value(t, ime_target({2, 1, 1, 1, 2}, units), [2]int{1, 8})
	testing.expect_value(t, ime_target({0, 0, 0, 0, 3}, units), [2]int{8, 9})
	testing.expect_value(t, ime_target({0, 0, 0, 0, 0}, units), [2]int{})
	testing.expect_value(t, ime_target(nil, units), [2]int{})
}

@(test)
caption_hits :: proc(t: ^testing.T) {
	rects := []Hit_Rect {
		{{0, 0, 40, 40}, .Client},
		{{800 - 138, 0, 46, 40}, .Minimize},
		{{800 - 92, 0, 46, 40}, .Maximize},
		{{800 - 46, 0, 46, 40}, .Close},
		{{100, 4, 200, 32}, .Client},
	}
	Case :: struct {
		pt:        [2]i32,
		maximized: bool,
		want:      win.LRESULT,
	}
	cases := []Case {
		{{400, 20}, false, win.HTCAPTION},
		{{400, 3}, false, win.HTTOP},
		{{400, 3}, true, win.HTCAPTION},
		{{20, 20}, false, win.HTCLIENT},
		{{150, 20}, false, win.HTCLIENT},
		{{800 - 120, 20}, false, win.HTMINBUTTON},
		{{800 - 60, 20}, false, win.HTMAXBUTTON},
		{{800 - 10, 20}, false, win.HTCLOSE},
		{{800 - 10, 2}, false, win.HTTOP},
		{{800 - 10, 2}, true, win.HTCLOSE},
		{{400, 40}, false, win.HTCLIENT},
		{{400, 300}, false, win.HTCLIENT},
	}
	for c in cases {
		got := caption_hit_code(40, rects, c.pt, 8, c.maximized)
		testing.expectf(t, got == c.want, "%v maximized=%v: got %d, want %d", c.pt, c.maximized, got, c.want)
	}
	testing.expect_value(t, caption_hit(0, rects[:0], {5, 5}), Hit.Client)
}

@(test)
caption_frame_math :: proc(t: ^testing.T) {
	testing.expect_value(t, caption_client_top(-8, true, 8), 0)
	testing.expect_value(t, caption_client_top(100, false, 8), 100)
	testing.expect_value(t, autohide_reveal({0, 0, 1920, 1080}, {.Bottom}), win.RECT{0, 0, 1920, 1078})
	testing.expect_value(t, autohide_reveal({0, 0, 1920, 1080}, {.Left, .Top, .Right}), win.RECT{2, 2, 1918, 1080})
	testing.expect_value(t, autohide_reveal({0, 0, 1920, 1080}, {}), win.RECT{0, 0, 1920, 1080})
	testing.expect_value(t, scaled_outer_size({800, 600}, 96, 144, {8, 8, 8}), [2]i32{1216, 908})
	testing.expect_value(t, scaled_outer_size({801, 601}, 96, 120, {7, 7, 7}), [2]i32{1015, 758})
	testing.expect_value(t, dp_to_px({480, 320}, 144), [2]i32{720, 480})
	testing.expect_value(t, dp_to_px({481, 321}, 120), [2]i32{601, 401})
}

@(test)
clipboard_text_conversion :: proc(t: ^testing.T) {
	units := text_to_clipboard("one\ntwo\r\nthree é😀", context.temp_allocator)
	want := win.utf8_to_utf16("one\r\ntwo\r\nthree é😀", context.temp_allocator)
	testing.expect_value(t, len(units), len(want) + 1)
	testing.expect_value(t, units[len(units) - 1], 0)
	back := text_from_clipboard(units, context.temp_allocator)
	testing.expect_value(t, back, "one\ntwo\nthree é😀")
	testing.expect_value(t, text_from_clipboard([]u16{'a', 0, 'b'}, context.temp_allocator), "a")
}

@(test)
accent_order :: proc(t: ^testing.T) {
	testing.expect_value(t, accent_from_abgr(0xFFD47800), [4]u8{0x00, 0x78, 0xD4, 0xFF})
	testing.expect_value(t, input.Key(0x41), input.Key.A)
}
