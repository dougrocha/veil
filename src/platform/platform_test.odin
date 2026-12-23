package platform

import "core:testing"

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
caption_hits :: proc(t: ^testing.T) {
	rects := []Hit_Rect {
		{{0, 0, 40, 40}, .Client},
		{{800 - 138, 0, 46, 40}, .Minimize},
		{{800 - 92, 0, 46, 40}, .Maximize},
		{{800 - 46, 0, 46, 40}, .Close},
		{{100, 4, 200, 32}, .Client},
	}
	Case :: struct {
		pt:   [2]i32,
		want: Hit,
	}
	cases := []Case {
		{{400, 20}, .Caption},
		{{20, 20}, .Client},
		{{150, 20}, .Client},
		{{800 - 120, 20}, .Minimize},
		{{800 - 60, 20}, .Maximize},
		{{800 - 10, 20}, .Close},
		{{400, 40}, .Client},
		{{400, 300}, .Client},
	}
	for c in cases {
		got := caption_hit(40, rects, c.pt)
		testing.expectf(t, got == c.want, "%v: got %v, want %v", c.pt, got, c.want)
	}
	testing.expect_value(t, caption_hit(0, rects[:0], {5, 5}), Hit.Client)

	// Where rects overlap, the last one wins, and a rect ends before its far edge.
	overlapping := []Hit_Rect{{{0, 0, 40, 40}, .Close}, {{20, 0, 40, 40}, .Minimize}}
	testing.expect_value(t, caption_hit(0, overlapping, {30, 10}), Hit.Minimize)
	testing.expect_value(t, caption_hit(0, overlapping, {10, 10}), Hit.Close)
	testing.expect_value(t, caption_hit(0, overlapping, {60, 10}), Hit.Client)
}

@(test)
dp_scales_with_dpi :: proc(t: ^testing.T) {
	testing.expect_value(t, dp_to_px({480, 320}, 144), [2]i32{720, 480})
	testing.expect_value(t, dp_to_px({481, 321}, 120), [2]i32{601, 401})
}
