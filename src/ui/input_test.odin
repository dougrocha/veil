package ui

import "core:slice"
import "core:strings"
import "core:testing"

import "../draw"
import "../input"

@(private = "file")
buttons_view :: proc(r: ^Rig) {
	if row(&r.c, {gap = 10, pad = pad_all(10), align = .Start}, id = id_root("row")) {
		tile(r, "a", 60, 30)
		{
			c := &r.c
			off := box(c, id_root("off"), {.Clickable, .Focusable})
			off.width, off.height = dip(60), dip(30)
			off.disabled = true
			note(r, "off", signal(c, off))
		}
		tile(r, "b", 60, 30)
		tile(r, "skip", 60, 30, {.Clickable, .Focusable, .No_Tab})
		tile(r, "keep", 60, 30, {.Clickable, .Focusable, .Keep_Focus})
	}
}

@(test)
hover_and_click :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, buttons_view)
	a := middle(&r, "a")
	testing.expect_value(t, r.sig["a"].hovered, false)
	frame(&r, move_to(a))
	testing.expect_value(t, r.sig["a"].hovered, true)
	testing.expect(t, r.out.animating)
	testing.expect(t, settle(&r) <= 5)
	testing.expect_value(t, r.sig["a"].hot_t, 1)

	frame(&r, press_at(a))
	testing.expect_value(t, r.sig["a"].pressed, true)
	testing.expect_value(t, r.sig["a"].down, true)
	testing.expect_value(t, r.sig["a"].clicked, false)
	frame(&r, release_at(a))
	testing.expect_value(t, r.sig["a"].clicked, true)
	testing.expect_value(t, r.sig["a"].down, false)
	testing.expect_value(t, r.clicks["a"], 1)
	frame(&r)
	testing.expect_value(t, r.sig["a"].clicked, false)

	frame(&r, press_at(a), move_to({390, 290}))
	testing.expect_value(t, r.sig["a"].down, false)
	testing.expect_value(t, r.sig["b"].hovered, false)
	frame(&r, move_to(middle(&r, "b")))
	testing.expect(t, !r.sig["b"].hovered, "a pressed box keeps the mouse to itself")
	frame(&r, release_at(middle(&r, "b")))
	testing.expect_value(t, r.clicks["a"], 1)
	testing.expect_value(t, r.clicks["b"], 0)
	testing.expect_value(t, r.sig["b"].hovered, true)

	b := middle(&r, "b")
	frame(&r, press_at(b), release_at(b), press_at(b, 2), release_at(b))
	testing.expect(t, r.sig["b"].double_clicked && r.sig["b"].clicked, "a whole click fits in one frame")

	frame(&r, press_at(a), input.Mouse_Leave{})
	testing.expect_value(t, r.sig["a"].hovered, false)
	frame(&r, release_at(a))
	testing.expect_value(t, r.clicks["a"], 1)

	settle(&r)
	testing.expect_value(t, frame(&r).animating, false)
}

@(test)
double_click_needs_one_target :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, buttons_view)
	a, b := middle(&r, "a"), middle(&r, "b")
	frame(&r, press_at(a, 1), release_at(a))
	frame(&r, press_at(b, 2), release_at(b))
	testing.expect_value(t, r.sig["b"].double_clicked, false)
	testing.expect_value(t, r.sig["b"].clicks, 1)
	frame(&r, press_at(b, 3), release_at(b))
	testing.expect_value(t, r.sig["b"].double_clicked, true)
}

@(test)
nested_boxes_share_hover_not_clicks :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		if row(c, {flags = {.Clickable, .Context_Menu}, justify = .End}, id = id_root("outer")) {
			outer := parent_box(c)
			outer.width, outer.height = dip(200), dip(40)
			s := signal(c, outer)
			note(r, "outer", s)
			tile(r, "inner", 30, 30)
		}
	})
	inner := middle(&r, "inner")
	frame(&r, move_to(inner))
	testing.expect(t, r.sig["outer"].hovered && !r.sig["outer"].hot)
	testing.expect(t, r.sig["inner"].hovered && r.sig["inner"].hot)
	click(&r, "inner")
	testing.expect_value(t, r.clicks["inner"], 1)
	testing.expect_value(t, r.clicks["outer"], 0)
	frame(&r, press_at(inner, 1, .Right))
	frame(&r, release_at(inner, .Right))
	testing.expect_value(t, r.sig["outer"].context_at, Maybe(Vec2)(inner))
	testing.expect_value(t, r.sig["inner"].context_at, nil)
}

@(test)
tab_order_and_focus :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, buttons_view)
	a, b, skip, keep := id_root("a"), id_root("b"), id_root("skip"), id_root("keep")
	frame(&r, key(.Tab))
	testing.expect_value(t, r.c.focus, a)
	testing.expect(t, r.sig["a"].focus_visible && r.sig["a"].focus_gained)
	for want in ([?]Id{b, keep, a}) {
		frame(&r, key(.Tab))
		testing.expect_value(t, r.c.focus, want)
	}
	frame(&r, key(.Tab, {.Shift}))
	testing.expect_value(t, r.c.focus, keep)

	click(&r, "skip")
	testing.expect_value(t, r.c.focus, skip)
	testing.expect_value(t, r.sig["skip"].focus_visible, false)
	frame(&r, key(.Tab))
	testing.expect_value(t, r.c.focus, keep)
	click(&r, "skip")
	frame(&r, key(.Tab, {.Shift}))
	testing.expect_value(t, r.c.focus, b)

	click(&r, "keep")
	testing.expect_value(t, r.c.focus, b)
	testing.expect_value(t, r.clicks["keep"], 1)
	frame(&r, press_at({390, 290}))
	testing.expect_value(t, r.c.focus, Id(0))
	testing.expect_value(t, r.sig["b"].focus_lost, true)
}

@(test)
keyboard_activation :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, buttons_view)
	frame(&r, key(.Tab))
	frame(&r, key(.Enter))
	testing.expect(t, r.sig["a"].clicked && r.sig["a"].activated)
	frame(&r, key(.Space), typed(" "))
	testing.expect(t, r.sig["a"].down && !r.sig["a"].clicked)
	frame(&r, key_up(.Space))
	testing.expect_value(t, r.clicks["a"], 2)
	frame(&r, key(.Space))
	frame(&r, key(.Escape))
	frame(&r, key_up(.Space))
	testing.expect_value(t, r.clicks["a"], 2)
	frame(&r, key(.Enter, {.Ctrl}))
	testing.expect_value(t, r.clicks["a"], 2)
}

@(private = "file")
fields_view :: proc(r: ^Rig) {
	c := &r.c
	if column(c, {gap = 10}, id = id_root("page")) {
		tile(r, "button", 60, 30)
		for name in ([?]string{"search", "rename"}) {
			b := box(c, id_root(name), {.Focusable, .Text_Input})
			b.width, b.height = dip(200), dip(28)
			b.cursor = .IBeam
			s := signal(c, b)
			note(r, name, s)
			it := inputs(c, b)
			for item in input_next(&it) {
				#partial switch e in item.event {
				case input.Text_Event:
					if name == "search" do strings.write_string(&r.texts, e.text)
					else do strings.write_string(&r.texts, strings.to_upper(e.text, context.temp_allocator))
					item.used = true
					caret_reset(c)
				}
			}
			if s.focused {
				text_input(c, b, {f32(6 * strings.builder_len(r.texts)), 4, 1, 20})
				r.flags["caret"] = caret_visible(c)
			}
		}
		if shortcut(c, {key = .Slash}) {
			focus(c, id_root("search"))
			r.flags["slash"] = true
		}
		if shortcut(c, {.K, {.Ctrl}}) do r.flags["ctrl_k"] = true
		if shortcut(c, {key = .Delete}) do r.flags["delete"] = true
	}
}

@(test)
text_focus_and_shortcuts :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, fields_view)
	testing.expect_value(t, r.out.ime_rect, nil)
	frame(&r, key(.Slash), typed("/"))
	testing.expect_value(t, r.c.focus, id_root("search"))
	testing.expect_value(t, r.flags["slash"], true)
	testing.expect_value(t, strings.to_string(r.texts), "")
	frame(&r, key(.C), typed("c"), key(.Tab), key(.A), typed("a"))
	testing.expect_value(t, strings.to_string(r.texts), "cA")
	testing.expect_value(t, r.c.focus, id_root("rename"))
	search := at(&r, "rename")
	testing.expect_value(t, r.out.ime_rect, Maybe(Rect)(Rect{search.x + 12, search.y + 4, 1, 20}))

	r.flags["slash"] = false
	frame(&r, key(.Slash), typed("/"), key(.K, {.Ctrl}), key(.Delete))
	testing.expect_value(t, r.flags["slash"], false)
	testing.expect_value(t, r.flags["ctrl_k"], true)
	testing.expect_value(t, r.flags["delete"], false)
	testing.expect_value(t, strings.to_string(r.texts), "cA/")

	click(&r, "button")
	testing.expect_value(t, r.out.ime_rect, nil)
	frame(&r, key(.Slash))
	frame(&r, typed("/"), key(.X), typed("x"))
	testing.expect_value(t, strings.to_string(r.texts), "cA/x")

	frame(&r, move_to(middle(&r, "rename")))
	testing.expect_value(t, r.out.cursor, input.Cursor.IBeam)
	frame(&r, move_to(middle(&r, "button")))
	testing.expect_value(t, r.out.cursor, input.Cursor.Arrow)
}

@(test)
caret_blinks_by_waking :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, fields_view)
	click(&r, "search")
	settle(&r)
	epoch := r.c.caret_epoch
	testing.expect_value(t, r.flags["caret"], true)
	testing.expect_value(t, r.out.animating, false)
	testing.expect(t, abs(r.out.wake_at - (epoch + 0.5)) < 1e-9)
	frame_at(&r, r.out.wake_at - r.now)
	testing.expect_value(t, r.flags["caret"], false)
	testing.expect(t, abs(r.out.wake_at - (epoch + 1)) < 1e-9)
	frame(&r, typed("x"))
	testing.expect_value(t, r.flags["caret"], true)
	r.active = false
	frame(&r, input.Focus_Event{})
	testing.expect_value(t, r.flags["caret"], false)
	testing.expect_value(t, r.out.wake_at, WAKE_NEVER)
	testing.expect_value(t, r.out.ime_rect, nil)
}

@(private = "file")
splitter_view :: proc(r: ^Rig) {
	c := &r.c
	if r.width == 0 do r.width = 100
	if row(c, {width = fill(), height = fill()}, id = id_root("split")) {
		left := box(c, id_root("left"))
		left.width, left.height = dip(r.width), fill()
		bar := box(c, id_root("bar"), {.Clickable})
		bar.width, bar.height = dip(6), fill()
		bar.cursor = .Resize_EW
		s := signal(c, bar)
		note(r, "bar", s)
		if s.dragging {
			r.width += to_dip(c, s.drag_delta.x)
			left.width = dip(r.width)
		}
		tile(r, "file", 80, 40, {.Clickable, .Drag_Source})
		tile(r, "well", 80, 40, {.Drop_Target})
	}
}

@(private = "file")
press_kind :: proc(press: Press) -> string {
	if press == nil do return "idle"
	switch state in press {
	case Press_Held:
		return "pressed"
	case Press_Dragging:
		return "dragging"
	}
	return "unknown"
}

@(private = "file")
expect_press_idle :: proc(t: ^testing.T, r: ^Rig) {
	testing.expect_value(t, r.c.press, Press{})
	testing.expect_value(t, press_kind(r.c.press), "idle")
	testing.expect_value(t, press_id(&r.c), Id(0))
	testing.expect_value(t, press_dragging(&r.c), false)
}

@(private = "file")
start_bar_drag :: proc(r: ^Rig) -> Vec2 {
	grab := middle(r, "bar")
	frame(r, press_at(grab), move_to(grab + {10, 0}))
	return grab
}

@(test)
press_state_follows_idle_pressed_and_dragging :: proc(t: ^testing.T) {
	idle: Press
	testing.expect_value(t, press_kind(idle), "idle")
	testing.expect_value(t, idle, Press{})
	data, held := press_data(idle)
	testing.expect(t, !held && data.id == 0)

	held_press := press_start(7, .Left, {10, 20}, 4)
	testing.expect_value(t, press_kind(held_press), "pressed")
	data, held = press_data(held_press)
	testing.expect(t, held && data.id == 7 && data.at == Vec2{10, 20})

	still, started := press_moved(held_press, {13, 20})
	testing.expect_value(t, started, false)
	testing.expect_value(t, press_kind(still), "pressed")

	dragging, began := press_moved(held_press, {14, 20})
	testing.expect_value(t, began, true)
	testing.expect_value(t, press_kind(dragging), "dragging")
	data, held = press_data(dragging)
	testing.expect(t, held && data.id == 7 && data.at == Vec2{10, 20})

	moved, again := press_moved(dragging, {40, 20})
	testing.expect_value(t, again, false)
	testing.expect_value(t, press_kind(moved), "dragging")

	released: Press
	testing.expect_value(t, press_kind(released), "idle")
	testing.expect_value(t, released, Press{})
	_, still_dragging := released.(Press_Dragging)
	testing.expect(t, !still_dragging, "a released press cannot stay dragging")

	after_idle, from_idle := press_moved(released, {40, 20})
	testing.expect_value(t, from_idle, false)
	testing.expect_value(t, press_kind(after_idle), "idle")
}

@(test)
releasing_a_drag_leaves_the_press_idle :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, splitter_view)
	grab := middle(&r, "bar")
	frame(&r, press_at(grab))
	testing.expect_value(t, press_kind(r.c.press), "pressed")
	testing.expect_value(t, press_id(&r.c), id_root("bar"))
	frame(&r, move_to(grab + {10, 0}))
	testing.expect_value(t, press_kind(r.c.press), "dragging")
	testing.expect_value(t, press_dragging(&r.c), true)
	frame(&r, release_at(grab + {10, 0}))
	expect_press_idle(t, &r)
	testing.expect_value(t, r.sig["bar"].drag_ended, true)
	testing.expect_value(t, r.sig["bar"].press_at, grab)
	frame(&r, key(.Escape))
	expect_press_idle(t, &r)
}

@(test)
escape_during_a_drag_leaves_the_press_idle :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, splitter_view)
	start_bar_drag(&r)
	testing.expect_value(t, press_kind(r.c.press), "dragging")
	frame(&r, key(.Escape))
	expect_press_idle(t, &r)
	testing.expect_value(t, r.sig["bar"].drag_ended, true)
	testing.expect_value(t, r.sig["bar"].dragging, false)
}

@(test)
mouse_leave_during_a_drag_leaves_the_press_idle :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, splitter_view)
	start_bar_drag(&r)
	testing.expect_value(t, press_kind(r.c.press), "dragging")
	frame(&r, input.Mouse_Leave{})
	expect_press_idle(t, &r)
	testing.expect_value(t, r.sig["bar"].drag_ended, true)
	testing.expect_value(t, r.sig["bar"].dragging, false)
}

@(test)
window_blur_during_a_drag_leaves_the_press_idle :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, splitter_view)
	start_bar_drag(&r)
	testing.expect_value(t, press_kind(r.c.press), "dragging")
	r.active = false
	frame(&r, input.Focus_Event{focused = false})
	expect_press_idle(t, &r)
	testing.expect_value(t, r.sig["bar"].drag_ended, true)
	testing.expect_value(t, r.sig["bar"].dragging, false)
}

@(test)
release_outside_the_window_leaves_the_press_idle :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, splitter_view)
	grab := start_bar_drag(&r)
	testing.expect_value(t, press_kind(r.c.press), "dragging")
	frame(&r, release_at({-20, grab.y}))
	expect_press_idle(t, &r)
	testing.expect_value(t, r.sig["bar"].drag_ended, true)
	testing.expect_value(t, r.sig["bar"].dragging, false)
	testing.expect_value(t, r.sig["bar"].press_at, grab)
}

@(test)
a_second_button_during_a_drag_leaves_the_press_idle :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, splitter_view)
	grab := start_bar_drag(&r)
	testing.expect_value(t, press_kind(r.c.press), "dragging")
	frame(&r, press_at(grab + {10, 0}, 1, .Right))
	expect_press_idle(t, &r)
	testing.expect_value(t, r.sig["bar"].dragging, false)
}

@(test)
drag_moves_a_splitter :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, splitter_view)
	grab := middle(&r, "bar")
	frame(&r, move_to(grab))
	testing.expect_value(t, r.out.cursor, input.Cursor.Resize_EW)
	frame(&r, press_at(grab), move_to(grab + {2, 0}))
	testing.expect_value(t, r.sig["bar"].dragging, false)
	frame(&r, move_to(grab + {10, 0}))
	testing.expect(t, r.sig["bar"].drag_started && r.sig["bar"].dragging)
	testing.expect_value(t, r.sig["bar"].drag_total, Vec2{10, 0})
	frame(&r, move_to(grab + {60, 5}))
	testing.expect_value(t, r.width, 100 + 8 + 50)
	testing.expect_value(t, at(&r, "left").w, 158)
	testing.expect_value(t, r.out.cursor, input.Cursor.Resize_EW)
	testing.expect_value(t, r.sig["file"].hovered, false)
	testing.expect_value(t, r.out.drag_begin, nil)
	frame(&r, release_at(grab + {60, 5}))
	testing.expect_value(t, r.sig["bar"].drag_ended, true)

	grab = middle(&r, "bar")
	frame(&r, press_at(grab), move_to(grab + {30, 0}))
	frame(&r, key(.Escape))
	testing.expect_value(t, r.sig["bar"].drag_ended, true)
	width := r.width
	frame(&r, move_to(grab + {90, 0}))
	testing.expect_value(t, r.width, width)
}

@(test)
drag_source_and_drop_target :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, splitter_view)
	file := middle(&r, "file")
	frame(&r, press_at(file))
	frame(&r, move_to(file + {6, 0}))
	testing.expect_value(t, r.out.drag_begin, Maybe(Id)(id_root("file")))
	frame(&r, move_to(file + {8, 0}))
	testing.expect_value(t, r.out.drag_begin, nil)
	press_cancel(&r.c)
	frame(&r)
	testing.expect_value(t, r.sig["file"].drag_ended, true)
	frame(&r, press_at(file), move_to(file + {6, 0}), release_at(file + {6, 0}))
	testing.expect_value(t, r.clicks["file"], 0)

	well := middle(&r, "well")
	frame(&r, input.Drop_Event{phase = .Enter, pos = well, formats = {.Files}})
	testing.expect(t, r.sig["well"].drop_over && r.sig["well"].drop_formats == {.Files})
	frame(&r, input.Drop_Event{phase = .Over, pos = file, formats = {.Files}})
	testing.expect_value(t, r.sig["well"].drop_over, false)
	frame(&r, input.Drop_Event{phase = .Drop, pos = well, formats = {.Files}})
	testing.expect_value(t, r.sig["well"].dropped, true)
	frame(&r)
	testing.expect(t, !r.sig["well"].dropped && !r.sig["well"].drop_over)
}

@(private = "file")
scrolls_view :: proc(r: ^Rig) {
	c := &r.c
	if column(c, {flags = {.Scroll_Y}, width = dip(200), height = dip(200)}, id = id_root("outer")) {
		if column(c, {flags = {.Scroll_Y}, width = fill(), height = dip(100)}, id = id_root("inner")) {
			for i in 0 ..< 10 {
				b := box(c, id_root("line", i), {.Clickable, .Focusable})
				b.width, b.height = fill(), dip(40)
				b.ring = .Inside
				signal(c, b)
			}
		}
		zoom := box(c, id_root("zoom"), {.Wheel})
		zoom.width, zoom.height = fill(), dip(50)
		note(r, "zoom", signal(c, zoom))
		filler := box(c, id_root("filler"))
		filler.width, filler.height = fill(), dip(500)
	}
}

@(private = "file")
wheel :: proc(pos: Vec2, notches: f32, precise := false) -> input.Event {
	return input.Wheel_Event{pos = pos, delta = {0, notches}, precise = precise}
}

@(test)
wheel_goes_to_one_owner :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, scrolls_view)
	inner, outer := id_root("inner"), id_root("outer")
	frame(&r, wheel({50, 50}, -2))
	testing.expect(t, r.out.animating)
	frames := settle(&r)
	testing.expect(t, frames > 5 && frames <= 25)
	testing.expect_value(t, scroll_offset(&r.c, inner).y, 200)
	frame(&r, wheel({50, 50}, -3))
	frame(&r, wheel({50, 50}, -1))
	settle(&r)
	testing.expect_value(t, scroll_offset(&r.c, inner).y, 300)
	testing.expect_value(t, scroll_offset(&r.c, outer).y, 0)
	frame_at(&r, 1, wheel({50, 50}, -0.5, true))
	testing.expect_value(t, scroll_offset(&r.c, outer).y, 50)

	zoom := middle(&r, "zoom")
	frame_at(&r, 1, wheel(zoom, 1))
	testing.expect_value(t, r.sig["zoom"].wheel, Vec2{0, 1})
	testing.expect_value(t, scroll_offset(&r.c, outer).y, 50)
}

@(test)
wheel_pixels_are_not_scaled_by_the_step :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, scrolls_view)
	frame_at(&r, 1, input.Wheel_Event{pos = {50, 50}, delta = {0, -7}, unit = .Pixels, precise = true})
	testing.expect_value(t, scroll_offset(&r.c, id_root("inner")).y, 7)

	zoom := middle(&r, "zoom")
	frame_at(&r, 1, input.Wheel_Event{pos = zoom, delta = {0, 25}, unit = .Pixels, precise = true})
	testing.expect_value(t, r.sig["zoom"].wheel, Vec2{0, 0.25})
}

@(test)
tab_scrolls_into_view :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, scrolls_view)
	for _ in 0 ..< 6 do frame(&r, key(.Tab))
	settle(&r)
	testing.expect_value(t, r.c.focus, id_root("line", 5))
	line, _ := rect_of(&r.c, id_root("line", 5))
	testing.expect_value(t, line.y + line.h, 100 - 4)
}

@(test)
tooltips_wait_then_stay_warm :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		if row(c, {gap = 10}, id = id_root("row")) {
			for name in ([?]string{"a", "b"}) {
				s := tile(r, name, 40, 30)
				r.flags[name] = tooltip_due(c, s.box)
				if r.flags[name] {
					if float(c, id_child(s.box.id, "tip"), {layer = .Tooltip, inert = true, anchor = anchor_box(s.box.id)}) {
						tip := box(c)
						tip.width, tip.height = dip(60), dip(20)
					}
				}
			}
		}
	})
	frame(&r, move_to(middle(&r, "a")))
	settle(&r)
	testing.expect_value(t, r.flags["a"], false)
	testing.expect(t, r.out.wake_at < r.now + 0.5 && r.out.wake_at > r.now)
	frame_at(&r, r.out.wake_at - r.now)
	testing.expect_value(t, r.flags["a"], true)
	frame_at(&r, 3)
	testing.expect_value(t, r.flags["a"], true)
	testing.expect_value(t, r.out.wake_at, WAKE_NEVER)
	frame_at(&r, 3, move_to(middle(&r, "b")))
	testing.expect(t, r.flags["b"] && !r.flags["a"])
	frame_at(&r, 1)
	testing.expect_value(t, r.flags["b"], true)
	frame(&r, press_at(middle(&r, "b")))
	testing.expect_value(t, r.flags["b"], false)
	frame(&r, release_at(middle(&r, "b")))
	frame_at(&r, 2)
	testing.expect_value(t, r.flags["b"], false)
	frame(&r, move_to({390, 290}))
	frame_at(&r, 2, move_to(middle(&r, "a")))
	testing.expect_value(t, r.flags["a"], false)
}

@(test)
context_menu_key_and_tree :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		if column(c, {flags = {.Focusable, .Context_Menu}}, id = id_root("list")) {
			list := parent_box(c)
			list.width, list.height = dip(100), dip(40)
			box_describe(list, .List, "Images")
			note(r, "list", signal(c, list))
			s := tile(r, "cat.gif", 100, 30, {.Clickable})
			s.box.role = .List_Row
			s.box.marks = {.Selected}
			s.box.value = "2 tags"
			if box_key(c, list, {key = .Down}) do r.count += 1
			if column(c, {flags = {.Clip}, height = dip(0)}) {
				tile(r, "far", 10, 10)
			}
		}
		if row(c, {width = fill(), height = dip(20)}, id = id_root("bar")) {
			bar := parent_box(c)
			bar.region = .Caption
			tile(r, "menu", 20, 20)
			s := tile(r, "close", 40, 20)
			s.box.region = .Close
		}
	})
	click(&r, "cat.gif")
	testing.expect_value(t, r.c.focus, id_root("list"))
	frame(&r, key(.Down), key(.F10, {.Shift}))
	testing.expect_value(t, r.count, 1)
	testing.expect_value(t, r.sig["list"].context_at, Maybe(Vec2)(Vec2{8, 32}))

	dump := tree_dump(r.out.tree, context.temp_allocator)
	want := `List "Images" [Focused]
  List_Row "cat.gif" = "2 tags" [Selected]
  Button "far" (offscreen)
Button "menu"
Button "close"
`
	testing.expect_value(t, dump, want)
	node, found := tree_find(r.out.tree, .List_Row, "cat.gif")
	testing.expect(t, found && node.parent == 0 && node.rect == Rect{0, 0, 100, 30})

	bar := at(&r, "bar")
	testing.expect_value(t, len(r.out.caption), 3)
	testing.expect_value(t, r.out.caption[0], Region_Rect{.Caption, bar})
	testing.expect_value(t, r.out.caption[1], Region_Rect{.Client, {0, 40, 20, 20}})
	testing.expect_value(t, r.out.caption[2], Region_Rect{.Close, {20, 40, 40, 20}})
}

@(private = "file")
place :: proc(r: ^Rig, key: string, at: Rect, layer: draw.Layer, inert := false) -> ^Box {
	b := float_begin(
		&r.c,
		id_root(key),
		{
			anchor = anchor_point({at.x, at.y}, margin = 0),
			layer = layer,
			inert = inert,
			stack = {flags = {.Clickable}, width = dip(at.w), height = dip(at.h)},
		},
	)
	pop(b)
	return b
}

@(test)
only_boxes_that_overlap_a_caption_are_cut_out_of_it :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		if column(&r.c, {flags = {.Clip}, width = dip(100), height = dip(40)}) {
			bar := box(&r.c, id_root("clipped bar"))
			bar.width, bar.height, bar.region = dip(300), dip(40), .Caption
			if within(&r.c, bar) {
				title := box(&r.c, id_root("title"))
				title.width, title.height = dip(20), dip(20)
			}
		}
		place(r, "over the first", {10, 10, 20, 20}, .Base)
		place(r, "touches the edge", {0, 40, 20, 20}, .Base)
		place(r, "over the clipped part", {150, 10, 20, 20}, .Base)
		place(r, "under the second", {210, 210, 20, 20}, .Base)
		place(r, "second bar", {200, 200, 100, 40}, .Float).region = .Caption
		place(r, "half over the second", {290, 230, 40, 40}, .Popup)
		place(r, "close", {380, 280, 10, 10}, .Popup).region = .Close
		place(r, "inert", {240, 210, 10, 10}, .Tooltip, inert = true)
	})
	want := []Region_Rect {
		{.Caption, {0, 0, 100, 40}},
		{.Client, {10, 10, 20, 20}},
		{.Client, {210, 210, 20, 20}},
		{.Caption, {200, 200, 100, 40}},
		{.Client, {290, 230, 40, 40}},
		{.Close, {380, 280, 10, 10}},
	}
	testing.expectf(t, slice.equal(r.out.caption, want), "got %v", r.out.caption)
}

@(test)
state_lives_with_its_box :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		if column(c, id = id_root("page")) {
			if r.flags["hide"] do return
			for _ in 0 ..< 3 do tile(r, "a", 10, 10)
			n := data(c, id_root("a"), int)
			n^ += 1
			r.count = n^
			r.width = anim(c, id_root("a"), 1 if r.flags["on"] else 0)
		}
	})
	testing.expect_value(t, r.out.duplicate_ids, 2)
	frame(&r)
	testing.expect_value(t, r.count, 2)
	testing.expect_value(t, r.width, 0)
	r.flags["on"] = true
	frame(&r)
	testing.expect(t, r.out.animating && r.width == 0)
	frame(&r)
	testing.expect(t, r.width > 0 && r.width < 1)
	r.flags["hide"] = true
	for _ in 0 ..< 4 do frame(&r)
	r.flags["hide"] = false
	frame(&r)
	testing.expect_value(t, r.count, 1)
	testing.expect_value(t, r.width, 1)
	testing.expect_value(t, draw.list_count(&r.list), 0)
}
