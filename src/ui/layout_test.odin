package ui

import "core:testing"

@(private = "file")
block :: proc(r: ^Rig, name: string, width, height: Size) -> ^Box {
	b := box(&r.c, id_root(name))
	b.width, b.height = width, height
	return b
}

@(private = "file")
words :: proc(r: ^Rig, name, str: string, options := Text_Options{}) -> ^Box {
	b := box(&r.c, id_root(name))
	box_text(&r.c, b, str, r.theme.text[.Body], r.theme.colors.text, options)
	return b
}

@(test)
row_shares_space :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if row(&r.c, {width = fill(), height = dip(40), pad = {10, 4, 10, 4}, gap = 8}, id = id_root("row")) {
			block(r, "fixed", dip(50), dip(20))
			block(r, "one", fill(), fill())
			block(r, "two", fill(2), dip(10))
			words(r, "label", "hello")
			block(r, "part", percent(0.1), dip(10))
		}
	})
	expect_rect(t, at(&r, "row"), {0, 0, 400, 40})
	expect_rect(t, at(&r, "fixed"), {10, 10, 50, 20})
	expect_rect(t, at(&r, "one"), {68, 4, 76, 32})
	expect_rect(t, at(&r, "two"), {152, 15, 154, 10})
	expect_rect(t, at(&r, "label"), {314, 12, 30, 16})
	expect_rect(t, at(&r, "part"), {352, 15, 38, 10})
}

@(test)
column_fits_content :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if column(&r.c, {pad = pad_all(12), gap = 4, width = fit(100)}, id = id_root("card")) {
			words(r, "title", "Settings")
			words(r, "body", "a wider line of text")
			b := block(r, "button", dip(30), dip(28))
			b.self = .End
		}
	})
	expect_rect(t, at(&r, "card"), {0, 0, 144, 92})
	expect_rect(t, at(&r, "title"), {12, 12, 48, 16})
	expect_rect(t, at(&r, "body"), {12, 32, 120, 16})
	expect_rect(t, at(&r, "button"), {102, 52, 30, 28})
}

@(private = "file")
Fill_Case :: struct {
	width:   f32,
	flags:   Flags,
	sizes:   [3]Size,
	content: [3]f32,
	expect:  [3]f32,
}

@(private = "file")
fill_cases :: proc() -> [5]Fill_Case {
	return {
		{width = 300, sizes = {0 = fill(1, 0, 120), 1 = fill(1, 200)}, expect = {100, 200, 0}},
		{width = 300, sizes = {0 = fill(1, 160), 1 = fill(1, 0, 20)}, expect = {280, 20, 0}},
		{width = 600, sizes = {fill(3, 0, 240), fill(1, 250), fill(2, 150)}, expect = {200, 250, 150}},
		{width = 400, sizes = {fill(1, 0, 50), fill(1, 250), fill()}, expect = {50, 250, 100}},
		{300, {.Scroll_X}, {0 = fill(1, 0, 120), 1 = fill()}, {0, 200, 0}, {100, 200, 0}},
	}
}

@(test)
a_fill_minimum_takes_its_room_from_what_can_shrink :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if row(&r.c, {width = dip(300), height = dip(20)}, id = id_root("row")) {
			name := box(&r.c, id_root("name"))
			label := "a very long image name that does not fit.png"
			box_text(&r.c, name, label, r.theme.text[.Body], r.theme.colors.text, {trim = .Ellipsis})
			block(r, "rest", fill(1, 250), fill())
		}
	})
	testing.expect_value(t, at(&r, "name").w, 50)
	testing.expect_value(t, at(&r, "rest").w, 250)
}

@(test)
fill_bounds_ignore_order :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		cases := fill_cases()
		each := cases[r.count]
		if row(&r.c, {flags = each.flags, width = dip(each.width), height = dip(10)}, id = id_root("row")) {
			for n in 0 ..< 3 {
				k := 2 - n if r.flags["reversed"] else n
				if row(&r.c, {width = each.sizes[k]}, id = id_root("cell", k)) {
					inside := box(&r.c, id_root("inside", k))
					inside.width = dip(each.content[k])
				}
			}
		}
	})
	for each, i in fill_cases() {
		for reversed in ([?]bool{false, true}) {
			r.count, r.flags["reversed"] = i, reversed
			frame(&r)
			for want, k in each.expect {
				got, _ := rect_of(&r.c, id_root("cell", k))
				testing.expectf(
					t,
					got.w == want,
					"case %v, reversed %v, child %v: %v, want %v",
					i,
					reversed,
					k,
					got.w,
					want,
				)
			}
		}
	}
}

@(test)
text_gives_way_before_controls :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if row(&r.c, {width = dip(200), gap = 10}, id = id_root("row")) {
			words(r, "name", "a very long image name that does not fit.png", {trim = .Ellipsis})
			block(r, "button", dip(40), dip(28))
			words(r, "rigid", "Copy")
		}
	})
	expect_rect(t, at(&r, "name"), {0, 6, 116, 16})
	testing.expect_value(t, at(&r, "button").w, 40)
	testing.expect_value(t, at(&r, "rigid").w, 24)
}

@(test)
wrapped_text_sets_height :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if column(&r.c, {width = dip(100), pad = pad_all(5)}, id = id_root("card")) {
			words(r, "text", "one two three four five six", {wrap = .Word})
			block(r, "below", fill(), dip(10))
		}
	})
	expect_rect(t, at(&r, "text"), {5, 5, 90, 32})
	expect_rect(t, at(&r, "below"), {5, 37, 90, 10})
	testing.expect_value(t, at(&r, "card").h, 52)
}

@(test)
flow_wraps_children :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if column(&r.c, {width = dip(100)}, id = id_root("outer")) {
			if row(&r.c, {flags = {.Flow}, width = fill(), gap = 4, line_gap = 6}, id = id_root("pills")) {
				block(r, "a", dip(40), dip(20))
				block(r, "b", dip(40), dip(24))
				block(r, "c", dip(50), dip(20))
				block(r, "d", dip(200), dip(20))
			}
			block(r, "after", fill(), dip(5))
		}
	})
	expect_rect(t, at(&r, "a"), {0, 2, 40, 20})
	expect_rect(t, at(&r, "b"), {44, 0, 40, 24})
	expect_rect(t, at(&r, "c"), {0, 30, 50, 20})
	expect_rect(t, at(&r, "d"), {0, 56, 200, 20})
	expect_rect(t, at(&r, "after"), {0, 76, 100, 5})
}

@(test)
justify_and_place :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if row(&r.c, {width = dip(100), height = dip(20), justify = .Between, align = .End}, id = id_root("between")) {
			block(r, "l", dip(10), dip(10))
			block(r, "m", dip(10), dip(10))
			block(r, "r", dip(10), dip(10))
		}
		if column(
			&r.c,
			{width = dip(100), height = dip(50), justify = .Center, align = .Center},
			id = id_root("center"),
		) {
			block(r, "x", dip(20), dip(10))
			badge := box(&r.c, id_root("badge"), {.Floating})
			badge.width, badge.height = dip(16), dip(16)
			badge.place = {{1, 0}, {1, 0}, {-4, 4}}
			cover := box(&r.c, id_root("cover"), {.Floating})
			cover.width, cover.height = fill(), percent(0.5)
		}
	})
	expect_rect(t, at(&r, "l"), {0, 10, 10, 10})
	expect_rect(t, at(&r, "m"), {45, 10, 10, 10})
	expect_rect(t, at(&r, "r"), {90, 10, 10, 10})
	expect_rect(t, at(&r, "x"), {40, 40, 20, 10})
	expect_rect(t, at(&r, "badge"), {80, 24, 16, 16})
	expect_rect(t, at(&r, "cover"), {0, 20, 100, 25})
}

@(test)
scales_stay_on_pixels :: proc(t: ^testing.T) {
	for scale in ([?]f32{1, 1.25, 1.5, 1.75, 2}) {
		r: Rig
		defer rig_destroy(&r)
		rig_init(&r, proc(r: ^Rig) {
				if row(&r.c, {width = fill(), height = dip(33), pad = pad_all(5), gap = 3}, id = id_root("row")) {
					block(r, "a", fill(), dip(13))
					block(r, "b", fill(2), fill())
					words(r, "c", "label")
					block(r, "d", percent(0.33), fill())
				}
			}, {777, 300}, scale)
		for name in ([?]string{"a", "b", "c", "d"}) do expect_whole(t, at(&r, name))
		last := at(&r, "d")
		testing.expect_value(t, last.x + last.w, 777 - px(&r.c, 5))
	}
}

@(test)
scroll_clips_and_clamps :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if column(
			&r.c,
			{flags = {.Scroll_Y}, width = dip(100), height = dip(100), pad = {0, 10, 0, 10}},
			id = id_root("list"),
		) {
			for i in 0 ..< max(r.count, 3) {
				b := box(&r.c, id_root("row", i))
				b.width, b.height = fill(), dip(40)
			}
		}
	})
	r.count = 10
	frame(&r)
	s := scroll_state(&r.c, id_root("list"))
	testing.expect_value(t, s.limit, Vec2{0, 320})
	scroll_to(&r.c, id_root("list"), {0, 1000}, false)
	frame(&r)
	first, _ := rect_of(&r.c, id_root("row", 0))
	last, _ := rect_of(&r.c, id_root("row", 9))
	testing.expect_value(t, first.y, 10 - 320)
	testing.expect_value(t, last.y + last.h, 90)
	r.count = 3
	frame(&r)
	testing.expect_value(t, scroll_offset(&r.c, id_root("list")), Vec2{0, 40})
	scroll_reveal(&r.c, id_root("list"), 0, 40)
	frame(&r)
	settle(&r)
	testing.expect_value(t, scroll_offset(&r.c, id_root("list")), Vec2{0, 0})
}

@(test)
popups_flip_and_shrink :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if column(&r.c, {width = fill(), height = fill(), pad = {10, 200, 10, 0}}, id = id_root("page")) {
			block(r, "opener", dip(120), dip(30))
			{
				float(
					&r.c,
					id_root("menu"),
					{anchor = anchor_box(id_root("opener"), match_width = true), layer = .Popup},
				)
				block(r, "items", dip(80), dip(90))
			}
			{
				float(&r.c, id_root("long"), {anchor = anchor_box(id_root("opener"), .Below, .End), layer = .Popup})
				if column(&r.c, {flags = {.Scroll_Y}}, id = id_root("scroller")) {
					block(r, "tall", dip(60), dip(900))
				}
			}
			{
				float(&r.c, id_root("corner"), {anchor = anchor_point({395, 40}), layer = .Popup})
				block(r, "wide", dip(100), dip(20))
			}
			{
				float(&r.c, id_root("dialog"), {anchor = anchor_window(), layer = .Popup})
				block(r, "body", dip(200), dip(100))
			}
		}
	})
	expect_rect(t, at(&r, "menu"), {10, 106, 120, 90})
	expect_rect(t, at(&r, "long"), {70, 8, 60, 188})
	expect_rect(t, at(&r, "scroller"), {70, 8, 60, 188})
	testing.expect_value(t, scroll_state(&r.c, id_root("scroller")).limit.y, 712)
	expect_rect(t, at(&r, "corner"), {292, 40, 100, 20})
	expect_rect(t, at(&r, "dialog"), {100, 100, 200, 100})
}
