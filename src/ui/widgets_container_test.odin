package ui

import "core:testing"

import "../draw"
import "../input"
import txt "../text"

@(private = "file")
LIST := id_root("list")

@(private = "file")
SPLIT := id_root("split")

@(private = "file")
OUTER := id_root("outer")

@(private = "file")
Bench :: struct {
	using rig:  Rig,
	keys:       [dynamic]u64,
	selected:   u64,
	columns:    int,
	keys_from:  Id,
	query:      txt.Edit,
	submitted:  int,
	refuses:    bool, // the app ignores what the list asks it to select
	result:     List_Result,
	selects:    int,
	activated:  u64,
	dragged:    u64,
	menu:       Maybe(List_Context),
	hovered:    u64,
	clicked:    u64,
	side:       f32,
	split:      Split_Result,
	commits:    int,
	list_style: List_Style,
}

@(private = "file")
bench_init :: proc(b: ^Bench, count: int, view: proc(r: ^Rig), size := Vec2{400, 480}, scale: f32 = 1) {
	b.side = 200
	for i in 0 ..< count do append(&b.keys, u64(i + 1))
	rig_init(&b.rig, view, size, scale)
}

@(private = "file")
bench_destroy :: proc(b: ^Bench) {
	delete(b.keys)
	txt.edit_destroy(&b.query)
	rig_destroy(&b.rig)
}

@(private = "file")
bench_items :: proc(b: ^Bench) -> Items {
	items := Items {
		count = len(b.keys),
		data  = b,
		key   = proc(data: rawptr, index: int) -> u64 {return (^Bench)(data).keys[index]},
	}
	for k, i in b.keys do if k == b.selected do items.selected = i
	return items
}

@(private = "file")
bench_apply :: proc(b: ^Bench, result: List_Result) {
	b.result = result
	if i, ok := result.select.?; ok && !b.refuses {
		b.selected = b.keys[i]
		b.selects += 1
	}
	if i, ok := result.activate.?; ok do b.activated = b.keys[i]
	if i, ok := result.drag.?; ok do b.dragged = b.keys[i]
	if result.context_menu != nil do b.menu = result.context_menu
}

@(private = "file")
list_view :: proc(r: ^Rig) {
	b := (^Bench)(r)
	c := &r.c
	style := b.list_style
	style.width, style.height = fill(), fill()
	style.draggable = true
	b.hovered = 0
	l := list_begin(c, LIST, "Images", bench_items(b), style)
	for i in l.first ..= l.last {
		if list_row(&l, i) {
			item := l.item
			box_text(c, box(c), "row", c.theme.text[.Body], item.ink)
			if item.hovered do b.hovered = b.keys[i]
			if item.clicked do b.clicked = b.keys[i]
		}
	}
	bench_apply(b, list_end(&l))
}

@(private = "file")
grid_view :: proc(r: ^Rig) {
	b := (^Bench)(r)
	c := &r.c
	if b.keys_from != 0 {
		s := search_field(c, &b.query, "Search", {width = fill(), height = dip(30)}, id = b.keys_from)
		b.submitted += int(s.submitted)
	}
	l := grid_begin(
		c,
		LIST,
		"Pictures",
		bench_items(b),
		{
			width = fill(),
			height = fill(),
			columns = b.columns,
			cell_width = 90,
			cell_aspect = 1,
			cell_height = 20,
			gap = {10, 8},
			pad = pad_all(12),
			keys_from = b.keys_from,
		},
	)
	for i in l.first ..= l.last do if grid_cell(&l, i) {}
	bench_apply(b, grid_end(&l))
}

@(private = "file")
split_view :: proc(r: ^Rig) {
	b := (^Bench)(r)
	c := &r.c
	s := split_begin(
		c,
		SPLIT,
		&b.side,
		{width = fill(), height = fill(), min_first = 120, max_first = 320, min_second = 240, reset = 180},
	)
	if split_first(&s) {
		first := box(c, id_root("first"))
		first.width, first.height = fill(), fill()
	}
	if split_second(&s) {
		second := box(c, id_root("second"))
		second.width, second.height = fill(), fill()
	}
	b.split = split_end(&s)
	if b.split.changed do b.commits += 1
}

@(private = "file")
item_rect :: proc(b: ^Bench, key: u64) -> (Rect, bool) {
	for h in b.c.hits do if h.id == id_child(LIST, "item", int(key)) do return h.rect, true
	return {}, false
}

@(private = "file")
item_middle :: proc(b: ^Bench, key: u64) -> Vec2 {
	r, _ := item_rect(b, key)
	return {r.x + r.w / 2, r.y + r.h / 2}
}

@(private = "file")
expect_in_view :: proc(t: ^testing.T, b: ^Bench, key: u64, loc := #caller_location) {
	r, found := item_rect(b, key)
	region, _ := rect_of(&b.c, LIST)
	testing.expect(t, found, "the row is built", loc = loc)
	testing.expect(t, r.y >= region.y && r.y + r.h <= region.y + region.h, "the whole row is in view", loc = loc)
}

@(test)
ten_thousand_rows_build_few_boxes :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 10_000, list_view)
	testing.expect_value(t, b.builds, 2)
	testing.expect_value(t, b.result.first, 0)
	testing.expect_value(t, b.result.last, 14)
	worst := b.out.boxes
	for step in ([?]f32{1, 31, 32, 33, 100_000, 100_016, 319_519, 1e9}) {
		scroll_to(&b.c, LIST, {0, step}, false)
		frame(&b)
		worst = max(worst, b.out.boxes)
		testing.expect_value(t, b.out.duplicate_ids, 0)
		offset := int(scroll_offset(&b.c, LIST).y)
		testing.expect_value(t, b.result.first, offset / 32)
		testing.expect_value(t, b.result.last, min((offset + 480 + 31) / 32 - 1, 9_999))
		first, last := list_visible(&b.c, LIST)
		testing.expect_value(t, [2]int{first, last}, [2]int{b.result.first, b.result.last})
	}
	testing.expect_value(t, b.result.last, 9_999)
	testing.expectf(t, worst < 50, "%d boxes", worst)
}

@(test)
keys_move_and_reveal :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 10_000, list_view)
	frame(&b, key(.Tab))
	testing.expect_value(t, b.c.focus, LIST)
	frame(&b, key(.Down))
	testing.expect_value(t, b.selected, 1)
	frame(&b, key(.Down), key(.Down))
	testing.expect_value(t, b.selected, 3)
	testing.expect_value(t, b.selects, 2)
	frame(&b, key(.Up))
	testing.expect_value(t, b.selected, 2)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 0)

	frame(&b, key(.Page_Down))
	testing.expect_value(t, b.selected, 16)
	testing.expect(t, b.out.animating, "the view glides to the row")
	testing.expect(t, settle(&b) < 40)
	expect_in_view(t, &b, 16)
	for _ in 0 ..< 30 do frame(&b, key(.Down))
	settle(&b)
	testing.expect_value(t, b.selected, 46)
	expect_in_view(t, &b, 46)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 46 * 32 - 480)

	frame(&b, key(.End))
	frame(&b)
	testing.expect(t, b.out.boxes < 50 && b.result.first > 9_900, "a far jump skips the rows between")
	settle(&b)
	testing.expect_value(t, b.selected, 10_000)
	expect_in_view(t, &b, 10_000)
	frame(&b, key(.Down))
	testing.expect_value(t, b.selected, 10_000)
	frame(&b, key(.Home), key(.Enter))
	testing.expect_value(t, b.activated, 1)
	settle(&b)
	testing.expect_value(t, b.selected, 1)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 0)
	frame(&b, key(.Down, {.Ctrl}))
	testing.expect_value(t, b.selected, 1)
}

@(test)
outside_selection_scrolls_clicks_do_not :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.selected = 500
	bench_init(&b, 1_000, list_view)
	expect_in_view(t, &b, 500)
	testing.expect(t, !b.out.animating, "the first view opens on the selection")

	b.selected = 520
	frame(&b)
	settle(&b)
	expect_in_view(t, &b, 520)
	scroll_to(&b.c, LIST, {0, 0}, false)
	frame(&b)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 0)

	scroll_to(&b.c, LIST, {0, 16}, false)
	frame(&b)
	region, _ := rect_of(&b.c, LIST)
	frame(&b, press_at({50, region.y + 4}))
	testing.expect_value(t, b.selected, 1)
	frame(&b, release_at({50, region.y + 4}))
	settle(&b)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 16)
	testing.expect_value(t, b.c.focus, LIST)
}

@(test)
rows_keep_their_place_and_identity :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 1_000, list_view)
	scroll_to(&b.c, LIST, {0, 3_210}, false)
	frame(&b)
	spot := item_middle(&b, 105)
	frame(&b, move_to(spot))
	settle(&b)
	testing.expect_value(t, b.hovered, 105)
	before, _ := item_rect(&b, 105)
	state := b.c.states[id_child(LIST, "item", 105)]

	frame(&b, press_at(spot))
	for i in 0 ..< 7 do inject_at(&b.keys, i * 3, u64(5_000 + i))
	builds := b.builds
	frame(&b)
	testing.expect(t, b.builds - builds == 1, "an insert needs no second build")
	after, found := item_rect(&b, 105)
	testing.expect(t, found && after == before, "the row stays where it was")
	testing.expect_value(t, b.c.states[id_child(LIST, "item", 105)], state)
	testing.expect_value(t, b.hovered, 105)
	testing.expect_value(t, b.selected, 105)
	frame(&b, release_at(spot))
	testing.expect_value(t, b.clicked, 105)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 3_210 + 7 * 32)

	remove_range(&b.keys, 10, 60)
	frame(&b)
	after, _ = item_rect(&b, 105)
	testing.expect_value(t, after, before)

	top := b.result.first
	ordered_remove(&b.keys, top)
	frame(&b)
	after, _ = item_rect(&b, 105)
	testing.expect_value(t, after, before)

	inject_at(&b.keys, len(b.keys) - 2, 9_000)
	frame(&b)
	after, _ = item_rect(&b, 105)
	testing.expect_value(t, after, before)

	resize(&b.keys, 5)
	frame(&b)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 0)
	testing.expect_value(t, b.result.last, 4)
	clear(&b.keys)
	frame(&b)
	testing.expect_value(t, b.result.last, -1)
}

@(test)
inserts_show_when_the_list_is_at_the_top :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 1_000, list_view)
	inject_at(&b.keys, 0, 7_777)
	frame(&b)
	expect_in_view(t, &b, 7_777)

	scroll_to(&b.c, LIST, {0, 640})
	for _ in 0 ..< 3 do frame(&b)
	offset := scroll_offset(&b.c, LIST).y
	testing.expect(t, b.out.animating && offset > 0 && offset < 640)
	inject_at(&b.keys, 0, 8_888)
	frame_at(&b, 0)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, offset + 32)
	settle(&b)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 672)
}

@(test)
row_signals :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 40, list_view)
	three := item_middle(&b, 3)
	frame(&b, press_at(three))
	testing.expect_value(t, b.selected, 3)
	frame(&b, release_at(three))
	frame(&b, press_at(three, 2), release_at(three))
	testing.expect_value(t, b.activated, 3)

	five := item_middle(&b, 5)
	frame(&b, press_at(five, 1, .Right))
	frame(&b, release_at(five, .Right))
	testing.expect_value(t, b.menu, Maybe(List_Context)(List_Context{4, five}))
	testing.expect_value(t, b.selected, 3)

	frame(&b, press_at(five))
	frame(&b, move_to(five + {0, 9}))
	testing.expect_value(t, b.dragged, 5)
	testing.expect_value(t, b.out.drag_begin, Maybe(Id)(id_child(LIST, "item", 5)))
	press_cancel(&b.c)

	b.menu = nil
	scroll_to(&b.c, LIST, {0, 600}, false)
	frame(&b)
	frame(&b, key(.Menu))
	menu, asked := b.menu.?
	testing.expect(t, asked && menu.index == 4, "the menu key acts on the selected row")
	settle(&b)
	row, _ := item_rect(&b, 5)
	testing.expect(t, rect_contains(row, menu.at - {0, 1}), "and opens at it")

	resize(&b.keys, 3)
	frame(&b)
	frame(&b, press_at({100, 300}))
	testing.expect(t, b.result.empty_pressed)
	frame(&b, release_at({100, 300}))
	frame(&b, press_at({100, 300}, 1, .Right))
	frame(&b, release_at({100, 300}, .Right))
	testing.expect_value(t, b.menu, Maybe(List_Context)(List_Context{nil, {100, 300}}))
}

@(test)
grid_moves_in_two_directions :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.columns = 4
	bench_init(&b, 1_002, grid_view, {444, 400})
	first, _ := item_rect(&b, 1)
	fourth, _ := item_rect(&b, 4)
	fifth, _ := item_rect(&b, 5)
	expect_rect(t, first, {12, 12, 97, 117})
	expect_rect(t, fourth, {335, 12, 97, 117})
	expect_rect(t, fifth, {12, 137, 97, 117})
	testing.expect(t, b.out.boxes < 50)

	focus(&b.c, LIST)
	for step in ([?]struct {
			key:  input.Key,
			want: u64,
		} {
			{.Right, 1},
			{.Right, 2},
			{.Down, 6},
			{.Left, 5},
			{.Left, 4},
			{.Up, 4},
			{.End, 1_002},
			{.Up, 998},
			{.Right, 999},
			{.Down, 1_002},
			{.Down, 1_002},
			{.Page_Up, 994},
			{.Home, 1},
			{.Page_Down, 9},
		}) {
		frame(&b, key(step.key))
		testing.expectf(t, b.selected == step.want, "%v went to %d, not %d", step.key, b.selected, step.want)
		settle(&b)
		expect_in_view(t, &b, step.want)
	}
}

@(test)
grid_reflows_around_what_is_on_screen :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 2_000, grid_view, {444, 400})
	scroll_to(&b.c, LIST, {0, 5_000}, false)
	frame(&b)
	kept := b.keys[b.result.first]
	b.size.x = 900
	frame(&b)
	testing.expect(t, b.result.last - b.result.first > 20, "a wider grid has more columns")
	at := int(kept) - 1
	testing.expectf(t, at >= b.result.first && at <= b.result.last, "%d left %d..%d", at, b.result.first, b.result.last)
	testing.expect_value(t, b.out.rebuild, false)
}

@(test)
a_search_field_drives_the_grid :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.columns = 4
	b.keys_from = id_root("field")
	bench_init(&b, 60, grid_view, {444, 430})
	focus(&b.c, b.keys_from)
	frame(&b, key(.Down))
	frame(&b, key(.Down), key(.Enter))
	testing.expect_value(t, b.selected, 5)
	testing.expect_value(t, b.activated, 5)
	testing.expect_value(t, b.submitted, 1)
	spot := item_middle(&b, 7)
	frame(&b, press_at(spot), release_at(spot))
	testing.expect_value(t, b.selected, 7)
	testing.expect_value(t, b.c.focus, b.keys_from)
}

@(test)
a_row_the_app_selects_after_ignoring_its_click_scrolls_into_view :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 1_000, list_view)
	b.refuses = true
	spot := item_middle(&b, 2)
	frame(&b, press_at(spot), release_at(spot))
	settle(&b)
	scroll_to(&b.c, LIST, {0, 5_000}, false)
	frame(&b)
	b.selected = 2
	frame(&b)
	settle(&b)
	expect_in_view(t, &b, 2)
}

@(test)
scrollbar_fades_drags_and_pages :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 1_000, list_view)
	limit := f32(32_000 - 480)
	bar := id_child(LIST, "scrollbar", 1)
	shown :: proc(b: ^Bench, bar: Id) -> f32 {
		return track_value(b.c.channels[{bar, 0}].track, b.c.now)
	}
	testing.expect_value(t, shown(&b, bar), 0)
	frame(&b, move_to({100, 100}))
	settle(&b)
	testing.expect_value(t, shown(&b, bar), 1)
	thumb :: proc(b: ^Bench) -> Vec2 {
		p := b.list.prims[draw.Layer.Base][len(b.list.prims[draw.Layer.Base]) - 1]
		return {p.rect[0], p.rect[0] + p.rect[2]}
	}
	testing.expect_value(t, thumb(&b), Vec2{395, 398})
	frame(&b, move_to({393, 100}))
	settle(&b)
	testing.expect_value(t, thumb(&b), Vec2{392, 398})
	frame(&b, input.Mouse_Leave{})
	settle(&b)
	testing.expect_value(t, shown(&b, bar), 0)

	scroll_by(&b.c, LIST, {0, 64})
	frame(&b)
	settle(&b)
	testing.expect_value(t, shown(&b, bar), 1)
	testing.expect(t, b.out.wake_at < b.now + 1, "it asks to be woken to fade")
	frame_at(&b, b.out.wake_at - b.now)
	testing.expect(t, b.out.animating)
	settle(&b)
	testing.expect_value(t, shown(&b, bar), 0)
	testing.expect_value(t, b.out.wake_at, WAKE_NEVER)

	scroll_to(&b.c, LIST, {}, false)
	frame(&b)
	frame(&b, press_at({393, 10}))
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 0)
	frame(&b, move_to({300, 12}))
	per_pixel := limit / (472 - 28)
	testing.expectf(t, abs(scroll_offset(&b.c, LIST).y - 2 * per_pixel) <= 1, "the thumb follows at once")
	frame(&b, move_to({300, 900}))
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, limit)
	testing.expect_value(t, b.result.last, 999)
	frame(&b, move_to({393, 10}))
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 0)
	frame(&b, release_at({393, 10}))
	testing.expect_value(t, b.selected, 0)

	frame(&b, press_at({393, 400}))
	settle(&b)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 432)
	frame_at(&b, 0.36)
	settle(&b)
	testing.expect(t, scroll_offset(&b.c, LIST).y >= 864, "holding repeats the page")
	frame(&b, release_at({393, 400}))
	settle(&b)
	rest := scroll_offset(&b.c, LIST).y
	frame_at(&b, 0.5)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, rest)

	frame(&b, input.Wheel_Event{pos = {393, 200}, delta = {0, -1}})
	settle(&b)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, rest + 100)

	resize(&b.keys, 3)
	frame(&b)
	_, live := b.c.live[bar]
	testing.expect(t, !live, "no bar without overflow")
}

@(test)
touchpad_moves_ride_on_a_running_glide :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 1_000, list_view)
	wheel :: proc(delta: f32, precise := false) -> input.Event {
		return input.Wheel_Event{pos = {100, 100}, delta = {0, delta}, precise = precise}
	}
	frame(&b, wheel(-1))
	early := scroll_offset(&b.c, LIST).y
	testing.expect(t, early > 0 && early < 100, "a notch moves in its own frame")
	frame_at(&b, 0, wheel(-0.25, true))
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, early + 25)
	settle(&b)
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 125)
	frame(&b, wheel(-0.1, true))
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 135)
	testing.expect_value(t, b.result.first, 4)
	frame(&b, wheel(5, true))
	testing.expect_value(t, scroll_offset(&b.c, LIST).y, 0)
}

@(test)
scroll_area_keys_and_nesting :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		style := Scroll_Style{axes = .Both, width = fill(), height = fill(), flags = {.Focusable}, gap = 10}
		style.gutter = r.flags["gutter"]
		if scroll_area(c, OUTER, style) {
			for _ in 0 ..< 20 {
				b := box(c)
				b.width, b.height = dip(700), dip(40)
			}
			tile(r, "last", 60, 30)
		}
	})
	testing.expect_value(t, scroll_state(&r.c, OUTER).limit, Vec2{300, 20 * 50 + 30 - 300})
	focus(&r.c, OUTER)
	frame(&r, key(.Down))
	settle(&r)
	testing.expect_value(t, scroll_offset(&r.c, OUTER).y, 40)
	frame(&r, key(.Page_Down))
	settle(&r)
	testing.expect_value(t, scroll_offset(&r.c, OUTER).y, 310)
	frame(&r, key(.End))
	settle(&r)
	testing.expect_value(t, scroll_offset(&r.c, OUTER).y, 730)
	pos := Vec2{150, 293}
	frame(&r, press_at(pos), move_to(pos + {40, 0}))
	testing.expect(t, scroll_offset(&r.c, OUTER).x > 0, "the lower bar drags sideways")
	testing.expect_value(t, scroll_offset(&r.c, OUTER).y, 730)

	r.flags["gutter"] = true
	frame(&r)
	testing.expect_value(t, scroll_state(&r.c, OUTER).limit, Vec2{314, 744})
}

@(test)
split_drags_within_bounds :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 0, split_view, {600, 300})
	expect_rect(t, at(&b, "first"), {0, 0, 200, 300})
	expect_rect(t, at(&b, "second"), {206, 0, 394, 300})
	grip := Vec2{203, 150}
	frame(&b, move_to(grip))
	testing.expect_value(t, b.out.cursor, input.Cursor.Resize_EW)
	frame(&b, press_at(grip))
	frame(&b, move_to(grip + {30, 0}))
	testing.expect_value(t, at(&b, "first").w, 230)
	testing.expect_value(t, at(&b, "second").w, 364)
	testing.expect(t, b.split.dragging && !b.split.changed)
	frame(&b, move_to({590, 150}))
	testing.expect_value(t, at(&b, "first").w, 320)
	frame(&b, move_to({20, 150}))
	testing.expect_value(t, at(&b, "first").w, 120)
	frame(&b, move_to(grip + {-10, 0}))
	testing.expect_value(t, at(&b, "first").w, 190)
	frame(&b, release_at(grip + {-10, 0}))
	testing.expect_value(t, b.commits, 1)
	testing.expect_value(t, b.side, 190)

	b.side = 300
	b.size.x = 500
	frame(&b)
	testing.expect_value(t, at(&b, "first").w, 254)
	testing.expect_value(t, at(&b, "second").w, 240)
	testing.expect_value(t, b.side, 300)
	b.size.x = 600
	frame(&b)
	testing.expect_value(t, at(&b, "first").w, 300)

	grip = {303, 150}
	frame(&b, press_at(grip))
	frame(&b, move_to(grip - {60, 0}))
	testing.expect_value(t, at(&b, "first").w, 240)
	frame(&b, key(.Escape))
	testing.expect_value(t, at(&b, "first").w, 300)
	testing.expect_value(t, b.commits, 1)
	frame(&b, release_at(grip))

	frame(&b, move_to(grip), press_at(grip), release_at(grip), press_at(grip, 2), release_at(grip))
	testing.expect_value(t, at(&b, "first").w, 180)
	testing.expect_value(t, b.commits, 2)
}

@(test)
containers_stay_on_pixels :: proc(t: ^testing.T) {
	for scale in ([?]f32{1, 1.25, 1.5, 1.75, 2}) {
		b: Bench
		defer bench_destroy(&b)
		b.list_style = {
			row_height = 41,
			gap        = 3,
			pad        = {6, 4, 6, 4},
		}
		bench_init(&b, 10_000, list_view, {401, 479}, scale)
		scroll_to(&b.c, LIST, {0, 123_457}, false)
		frame(&b)
		previous: Rect
		for i in b.result.first ..= b.result.last {
			r, found := item_rect(&b, b.keys[i])
			testing.expect(t, found)
			expect_whole(t, r)
			if previous.h > 0 do testing.expect_value(t, r.y, previous.y + previous.h + px(&b.c, 3))
			previous = r
		}
		region, _ := rect_of(&b.c, LIST)
		first, _ := item_rect(&b, b.keys[b.result.first])
		testing.expect(t, first.y + first.h > region.y && first.y <= region.y + px(&b.c, 3))
		testing.expect(t, previous.y < region.y + region.h && previous.y + previous.h + px(&b.c, 3) >= region.y + region.h)
	}
}

@(test)
lists_fit_their_rows_up_to_a_limit :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 3, proc(r: ^Rig) {
		b := (^Bench)(r)
		c := &r.c
		if column(c, {width = dip(200)}) {
			l := list_begin(c, LIST, "Short", bench_items(b), {width = fill(), height = fit(max = 200), pad = pad_all(6)})
			for i in l.first ..= l.last do if list_row(&l, i) {}
			bench_apply(b, list_end(&l))
		}
	})
	region, _ := rect_of(&b.c, LIST)
	expect_rect(t, region, {0, 0, 200, 3 * 32 + 12})
	testing.expect_value(t, b.result.last, 2)
	for i in 0 ..< 40 do append(&b.keys, u64(100 + i))
	frame(&b)
	region, _ = rect_of(&b.c, LIST)
	expect_rect(t, region, {0, 0, 200, 200})
	testing.expect_value(t, b.result.last, 6)
	testing.expect_value(t, b.out.rebuild, false)
	resize(&b.keys, 1)
	frame(&b)
	region, _ = rect_of(&b.c, LIST)
	expect_rect(t, region, {0, 0, 200, 44})
	expect_in_view(t, &b, 1)
}

@(test)
disabled_motion_scrolls_at_once :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, 1_000, list_view)
	b.theme.motion.disabled = true
	focus(&b.c, LIST)
	frame(&b, key(.End))
	testing.expect_value(t, b.out.animating, false)
	expect_in_view(t, &b, 1_000)
}
