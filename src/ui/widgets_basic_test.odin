package ui

import "base:intrinsics"
import "core:testing"

import "../draw"
import "../input"

@(private = "file")
SAVE := id_root("save")

@(private = "file")
OFF := id_root("off")

@(private = "file")
LAST := id_root("last")

@(private = "file")
center :: proc(r: ^Rig, id: Id) -> Vec2 {
	rect, _ := rect_of(&r.c, id)
	return {rect.x + rect.w / 2, rect.y + rect.h / 2}
}

@(private = "file")
click_id :: proc(r: ^Rig, id: Id) {
	pos := center(r, id)
	frame(r, move_to(pos), press_at(pos))
	frame(r, release_at(pos))
}

@(private = "file")
marks_of :: proc(r: ^Rig, id: Id) -> Marks {
	for n in r.out.tree.nodes do if n.id == id do return n.marks
	return {}
}

@(private = "file")
prims_of :: proc(r: ^Rig, kind: draw.Prim_Kind) -> int {
	count := 0
	for layer in r.list.prims do for p in layer do if p.kind == kind do count += 1
	return count
}

@(private = "file")
wants_frames :: proc(out: Frame_Out) -> bool {
	when intrinsics.type_has_field(Frame_Out, "ambient") {
		return out.animating || out.ambient
	} else {
		return out.animating
	}
}

@(private = "file")
buttons_view :: proc(r: ^Rig) {
	c := &r.c
	row(c, 0, {gap = 10, pad = pad_all(10), align = .Start})
	note(r, "save", button(c, SAVE, "Save", .Primary, busy = r.flags["busy"], disabled = r.flags["gone"]))
	note(r, "off", button(c, OFF, "Off", disabled = true))
	note(r, "last", icon_button(c, LAST, ICON_COPY, "Copy", combo = input.Key_Combo{.C, {.Ctrl}}))
}

@(test)
button_click_and_keys :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, buttons_view)
	click_id(&r, SAVE)
	testing.expect_value(t, r.clicks["save"], 1)
	testing.expect_value(t, r.c.focus, SAVE)
	testing.expect_value(t, r.sig["save"].focus_visible, false)

	frame(&r, key(.Enter))
	testing.expect_value(t, r.clicks["save"], 2)
	frame(&r, key(.Space))
	testing.expect_value(t, r.clicks["save"], 2)
	testing.expect_value(t, r.sig["save"].down, true)
	frame(&r, key_up(.Space))
	testing.expect_value(t, r.clicks["save"], 3)

	frame(&r, key(.Tab))
	testing.expect_value(t, r.c.focus, LAST)
	testing.expect_value(t, r.sig["last"].focus_visible, true)
	settle(&r)
	frame(&r, key(.Enter))
	testing.expect_value(t, r.clicks["last"], 1)
}

@(test)
disabled_button_is_inert :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, buttons_view)
	click_id(&r, OFF)
	testing.expect_value(t, r.clicks["off"], 0)
	testing.expect_value(t, r.sig["off"].hovered, false)
	testing.expect(t, r.c.focus != OFF)
	testing.expect(t, .Disabled in marks_of(&r, OFF))
	testing.expect_value(t, r.c.live[OFF].opacity < 1, true)

	click_id(&r, SAVE)
	r.flags["gone"] = true
	frame(&r)
	testing.expect(t, r.c.focus != SAVE, "a button that turns off lets go of the focus")
	frame(&r, key(.Enter))
	testing.expect_value(t, r.clicks["save"], 1)
}

@(test)
busy_button_keeps_size_and_focus :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, buttons_view)
	click_id(&r, SAVE)
	before, _ := rect_of(&r.c, SAVE)
	r.flags["busy"] = true
	frame(&r)
	after, _ := rect_of(&r.c, SAVE)
	expect_rect(t, after, before)
	testing.expect_value(t, r.c.focus, SAVE)
	testing.expect(t, .Busy in marks_of(&r, SAVE))
	testing.expect_value(t, wants_frames(r.out), true)
	frame(&r, key(.Enter))
	click_id(&r, SAVE)
	testing.expect_value(t, r.clicks["save"], 1)
	r.flags["busy"] = false
	frame(&r)
	testing.expect(t, settle(&r) < 30)
}

@(test)
focus_ring_only_from_keys :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, buttons_view)
	settle(&r)
	quiet := draw.list_count(&r.list)
	click_id(&r, SAVE)
	frame(&r, move_to({390, 290}))
	settle(&r)
	testing.expect_value(t, draw.list_count(&r.list), quiet)
	frame(&r, key(.Tab, {.Shift}))
	settle(&r)
	testing.expect_value(t, r.c.focus, LAST)
	testing.expect_value(t, draw.list_count(&r.list), quiet + 1)
}

@(test)
icon_button_shows_its_tip :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, buttons_view)
	frame(&r, move_to(center(&r, LAST)))
	settle(&r)
	_, early := tree_find(r.out.tree, .Tooltip)
	testing.expect_value(t, early, false)
	frame_at(&r, r.out.wake_at - r.now)
	tip, shown := tree_find(r.out.tree, .Tooltip, "Copy")
	testing.expect_value(t, shown, true)
	owner, _ := rect_of(&r.c, LAST)
	if shown do testing.expect(t, tip.rect.y >= owner.y + owner.h, "the tip sits under its button")
	settle(&r)
	frame(&r, press_at(center(&r, LAST)))
	_, still := tree_find(r.out.tree, .Tooltip)
	testing.expect_value(t, still, false)
}

@(private = "file")
settings_view :: proc(r: ^Rig) {
	c := &r.c
	column(c, 0, {width = fill()})
	{
		settings_row(c, id_root("hide"), "Hide after copying")
		on := r.flags["on"]
		if toggle(c, SAVE, &on) {
			r.flags["on"] = on
			r.count += 1
		}
	}
	separator(c)
	{
		long := "A long explanation that has to wrap because the row is only so wide"
		settings_row(c, id_root("play"), "Play GIFs", long)
		s := combo(c, LAST, "Always", width = dip(120))
		r.flags["expanded"] = s.expanded
		if s.open {
			r.clicks["open"] += 1
			overlay_open(c, combo_menu(LAST))
		}
	}
	{
		settings_row(c, id_root("none"), "Not yet", disabled = true)
		on := true
		if toggle(c, OFF, &on) do r.count += 100
	}
	style := Overlay_Style {
		width   = dip(100),
		height  = dip(60),
		anchor  = anchor_box(LAST),
		dismiss = {.Escape, .Outside},
	}
	if overlay_begin(c, combo_menu(LAST), style) != nil do overlay_end(c)
}

@(test)
toggle_flips_by_mouse_and_key :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, settings_view)
	testing.expect(t, .Checked not_in marks_of(&r, SAVE))
	click_id(&r, SAVE)
	testing.expect_value(t, r.flags["on"], true)
	testing.expect_value(t, r.count, 1)
	testing.expect(t, .Checked in marks_of(&r, SAVE))
	testing.expect(t, settle(&r) < 15)
	frame(&r, key(.Space), key_up(.Space))
	testing.expect_value(t, r.flags["on"], false)
	testing.expect_value(t, r.count, 2)
	node, found := tree_find(r.out.tree, .Toggle, "Hide after copying")
	testing.expect(t, found && node.id == SAVE, "a control takes its name from its row")

	click_id(&r, OFF)
	testing.expect_value(t, r.count, 2)
	testing.expect(t, .Disabled in marks_of(&r, OFF))
}

@(test)
combo_asks_for_its_menu :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, settings_view)
	click_id(&r, LAST)
	testing.expect_value(t, r.clicks["open"], 1)
	testing.expect_value(t, r.flags["expanded"], true)
	testing.expect(t, .Expanded in marks_of(&r, LAST))
	frame(&r, key(.Escape))
	testing.expect_value(t, r.flags["expanded"], false)
	testing.expect_value(t, r.c.focus, LAST)
	for press, i in ([?]input.Event{key(.Down), key(.Down, {.Alt}), key(.F4), key(.Enter)}) {
		frame(&r, press)
		testing.expect_value(t, r.clicks["open"], i + 2)
		testing.expect_value(t, r.flags["expanded"], true)
		frame(&r, key(.Escape))
		testing.expect_value(t, r.flags["expanded"], false)
	}
	click_id(&r, LAST)
	click_id(&r, LAST)
	testing.expect_value(t, r.flags["expanded"], false)
	testing.expect_value(t, r.clicks["open"], 6)
}

@(test)
settings_row_wraps_and_keeps_its_control :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, settings_view)
	short, long := at(&r, "hide"), at(&r, "play")
	testing.expect_value(t, short.h, 44)
	testing.expect(t, long.h > 44, "a long detail makes the row taller")
	control, _ := rect_of(&r.c, LAST)
	testing.expect_value(t, control.w, 120)
	testing.expect_value(t, control.x + control.w, long.x + long.w - 12)
}

@(private = "file")
pills_view :: proc(r: ^Rig) {
	c := &r.c
	row(c, 0, {gap = 10, pad = pad_all(10), align = .Start})
	tag := pill(c, SAVE, "cats", kind = .Tag, removable = true)
	note(r, "tag", tag)
	if tag.remove do r.clicks["remove"] += 1
	tab := tab_pill(c, LAST, "Images", ICON_PICTURE, selected = true, action = Tab_Action(r.count))
	note(r, "tab", tab)
	if tab.close do r.clicks["close"] += 1
	if tab.menu do r.clicks["menu"] += 1
	note(r, "off", pill(c, OFF, "Off", removable = true, disabled = true))
}

@(test)
pill_click_and_remove :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, pills_view)
	remove := id_child(SAVE, "remove")
	pos := at(&r, "save")
	frame(&r, move_to({pos.x + 6, pos.y + 6}), press_at({pos.x + 6, pos.y + 6}))
	frame(&r, release_at({pos.x + 6, pos.y + 6}))
	testing.expect_value(t, r.clicks["tag"], 1)
	testing.expect_value(t, r.clicks["remove"], 0)
	click_id(&r, remove)
	testing.expect_value(t, r.clicks["tag"], 1)
	testing.expect_value(t, r.clicks["remove"], 1)
	testing.expect_value(t, r.c.focus, SAVE)
	frame(&r, key(.Delete))
	frame(&r, key(.Backspace))
	testing.expect_value(t, r.clicks["remove"], 3)
	click_id(&r, id_child(OFF, "remove"))
	testing.expect_value(t, r.clicks["off"], 0)
}

@(test)
tab_pill_close_and_menu :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, pills_view)
	r.count = int(Tab_Action.Close)
	frame(&r)
	click_id(&r, tab_action(LAST))
	testing.expect_value(t, r.clicks["close"], 1)
	testing.expect_value(t, r.clicks["tab"], 0)
	pos := center(&r, LAST)
	frame(&r, press_at(pos, button = .Middle))
	frame(&r, release_at(pos, .Middle))
	testing.expect_value(t, r.clicks["close"], 2)
	r.count = int(Tab_Action.Menu)
	frame(&r)
	click_id(&r, tab_action(LAST))
	testing.expect_value(t, r.clicks["menu"], 1)
	click_id(&r, LAST)
	testing.expect_value(t, r.clicks["tab"], 1)
	testing.expect_value(t, r.clicks["close"], 2)
	testing.expect(t, .Selected in marks_of(&r, LAST))
}

@(private = "file")
progress_view :: proc(r: ^Rig) {
	c := &r.c
	column(c, 0, {width = fill(), height = fill()})
	spacer(c, dip(r.width))
	if r.flags["spin"] do spinner(c)
	if r.flags["slide"] do progress(c, SAVE, nil, "Scanning")
	progress(c, LAST, f32(r.count) / 100, "Uploading")
}

@(test)
progress_and_spinner_rest_when_they_can :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, progress_view)
	testing.expect_value(t, r.out.animating, false)
	r.count = 40
	frame(&r)
	testing.expect_value(t, r.out.animating, true)
	testing.expect(t, settle(&r) < 15)
	node, _ := tree_find(r.out.tree, .Progress, "Uploading")
	testing.expect_value(t, node.value, "40%")

	for which in ([?]string{"spin", "slide"}) {
		r.flags[which] = true
		frame(&r)
		testing.expect_value(t, wants_frames(r.out), true)
		r.width = 500
		frame(&r)
		testing.expect(t, !wants_frames(frame(&r)), "an indicator out of view does not draw frames")
		r.width = 0
		r.theme.motion.disabled = true
		testing.expect(t, !wants_frames(frame(&r)), "motion off holds it still")
		r.theme.motion.disabled = false
		r.flags[which] = false
		frame(&r)
	}
}

@(private = "file")
image_view :: proc(r: ^Rig) {
	style := Image_Style {
		size   = {200, 100},
		radius = 8,
	}
	if r.flags["shown"] do image(&r.c, SAVE, {1, 1}, r.flags["ready"], dip(100), dip(100), style, "cat")
}

@(test)
image_fades_in_once :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, image_view)
	r.flags["shown"] = true
	frame(&r)
	testing.expect_value(t, prims_of(&r, .Image), 0)
	testing.expect(t, .Busy in marks_of(&r, SAVE))
	r.flags["ready"] = true
	frame(&r)
	testing.expect_value(t, r.out.animating, true)
	testing.expect(t, settle(&r) < 15)
	testing.expect_value(t, prims_of(&r, .Image), 1)
	testing.expect_value(t, prims_of(&r, .Rect), 0)

	r.flags["shown"] = false
	for _ in 0 ..< 5 do frame(&r)
	r.flags["shown"] = true
	frame(&r)
	testing.expect_value(t, r.out.animating, false)
	testing.expect_value(t, prims_of(&r, .Image), 1)
}

@(test)
image_fits :: proc(t: ^testing.T) {
	box := Rect{10, 10, 100, 100}
	r, uv := image_place(box, {200, 100}, {}, .Cover)
	testing.expect_value(t, r, box)
	testing.expect_value(t, uv, [4]f32{0.25, 0, 0.75, 1})
	r, uv = image_place(box, {200, 100}, {}, .Contain)
	testing.expect_value(t, r, Rect{10, 35, 100, 50})
	testing.expect_value(t, uv, [4]f32{0, 0, 1, 1})
	r, uv = image_place(box, {200, 100}, {0.5, 0, 1, 1}, .Cover)
	testing.expect_value(t, uv, [4]f32{0.625, 0, 0.875, 1})
	r, _ = image_place(box, {}, {}, .Contain)
	testing.expect_value(t, r, box)
}

@(test)
separator_and_keycap_shape :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		column(c, 0, {width = fill()})
		separator(c)
		row(c, 0, {gap = 4})
		separator(c)
		keycap(c, {.N, {.Ctrl, .Shift}})
	}, scale = 1.5)
	across, _ := tree_find(r.out.tree, .Separator)
	upright, _ := tree_find(r.out.tree, .Separator, nth = 1)
	testing.expect_value(t, across.rect.w, 400)
	testing.expect_value(t, across.rect.h, 1)
	testing.expect_value(t, upright.rect.w, 1)
	testing.expect_value(t, upright.rect.h, 24)
	keys, found := tree_find(r.out.tree, .Text, "Ctrl+Shift+N")
	testing.expect_value(t, found, true)
	if found do expect_whole(t, keys.rect)
}
