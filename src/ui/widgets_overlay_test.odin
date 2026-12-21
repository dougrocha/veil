package ui

import "core:fmt"
import "core:strings"
import "core:testing"

import "../draw"
import txt "../text"

@(private = "file")
OPENER := id_root("opener")

@(private = "file")
MENU_ID := id_root("actions")

@(private = "file")
Bench :: struct {
	using rig: Rig,
	picks:     [dynamic]string,
	anchor:    Anchor,
	query:     txt.Edit,
	answer:    Confirm_Answer,
	spec:      Confirm,
	rows:      int,
}

@(private = "file")
bench_init :: proc(b: ^Bench, view: proc(r: ^Rig), size := Vec2{640, 480}, scale: f32 = 1) {
	txt.edit_init(&b.query)
	rig_init(&b.rig, view, size, scale)
}

@(private = "file")
bench_destroy :: proc(b: ^Bench) {
	rig_destroy(&b.rig)
	txt.edit_destroy(&b.query)
	delete(b.picks)
}

@(private = "file")
picked :: proc(b: ^Bench, name: string, hit: bool) {
	if hit do append(&b.picks, name)
}

@(private = "file")
expect_picks :: proc(t: ^testing.T, b: ^Bench, want: ..string, loc := #caller_location) {
	got := strings.join(b.picks[:], ",", context.temp_allocator)
	testing.expect_value(t, got, strings.join(want, ",", context.temp_allocator), loc)
	clear(&b.picks)
}

@(private = "file")
spot :: proc(b: ^Bench, role: Role, name: string) -> Vec2 {
	node, found := tree_find(b.out.tree, role, name)
	if !found do return {-100, -100}
	return {node.visible.x + node.visible.w / 2, node.visible.y + node.visible.h / 2}
}

@(private = "file")
shown :: proc(b: ^Bench, role: Role, name: string) -> bool {
	_, found := tree_find(b.out.tree, role, name)
	return found
}

@(private = "file")
marked :: proc(b: ^Bench, name: string, mark: Mark) -> bool {
	node, found := tree_find(b.out.tree, .Menu_Item, name)
	return found && mark in node.marks
}

@(private = "file")
lit :: proc(b: ^Bench) -> string {
	names := make([dynamic]string, context.temp_allocator)
	for node in b.out.tree.nodes do if node.role == .Menu_Item && .Selected in node.marks do append(&names, node.name)
	return strings.join(names[:], ",", context.temp_allocator)
}

@(private = "file")
click_at :: proc(b: ^Bench, pos: Vec2) {
	frame(b, move_to(pos), press_at(pos))
	frame(b, release_at(pos))
}

@(private = "file")
inside :: proc(b: ^Bench, id: Id, margin: f32) -> bool {
	r, found := rect_of(&b.c, id)
	size := b.size
	return found && r.x >= margin && r.y >= margin && r.x + r.w <= size.x - margin && r.y + r.h <= size.y - margin
}

@(private = "file")
menu_view :: proc(r: ^Rig) {
	b := (^Bench)(r)
	c := &r.c
	{
		page := column(c, id_root("page"), {flags = {.Context_Menu}, gap = 10, width = fill(), height = fill()})
		s := signal(c, page)
		note(r, "page", s)
		if tile(r, "opener", 80, 30).clicked do menu_open(c, MENU_ID, anchor_box(OPENER))
		tile(r, "beside", 80, 30)
		if spot, asked := s.context_at.?; asked do menu_open(c, MENU_ID, anchor_point(spot))
	}
	if menu_begin(c, MENU_ID, "Actions") {
		picked(b, "copy", menu_item(c, "Copy", {combo = {.C, {.Ctrl}}}))
		picked(b, "paste", menu_item(c, "Paste", {disabled = true, combo = {.V, {.Ctrl}}}))
		menu_separator(c)
		menu_group(c, "Image")
		picked(b, "rename", menu_item(c, "Rename", {hint = "F2"}))
		if submenu_begin(c, "Share", {glyph = "s"}) {
			picked(b, "mail", menu_item(c, "Mail"))
			picked(b, "device", menu_item(c, "Device", {checked = true}))
			if submenu_begin(c, "Other") {
				picked(b, "file", menu_item(c, "File"))
				submenu_end(c)
			}
			submenu_end(c)
		}
		picked(b, "reveal", menu_item(c, "Reveal"))
		picked(b, "delete", menu_item(c, "Delete", {destructive = true}))
		menu_end(c)
	}
	reason := overlay_dismissed(c, MENU_ID)
	if reason != .None do r.count = int(reason)
}

@(private = "file")
open_by_key :: proc(b: ^Bench) {
	focus(&b.c, OPENER, true)
	frame(b, key(.Enter))
	settle(b)
}

@(test)
menu_opened_by_key_starts_on_its_first_item :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	open_by_key(&b)
	testing.expect_value(t, lit(&b), "Copy")
	frame(&b, key(.Down))
	testing.expect_value(t, lit(&b), "Rename")
	frame(&b, key(.Up))
	frame(&b, key(.Up))
	testing.expect_value(t, lit(&b), "Delete")
	frame(&b, key(.Home))
	testing.expect_value(t, lit(&b), "Copy")
	frame(&b, key(.End))
	testing.expect_value(t, lit(&b), "Delete")
	frame(&b, key(.Up), key(.Up))
	testing.expect_value(t, lit(&b), "Share")
	frame(&b, key(.Up))
	frame(&b, key(.Enter))
	expect_picks(t, &b, "rename")
	testing.expect(t, !overlay_is_open(&b.c, MENU_ID))
	testing.expect_value(t, b.c.focus, OPENER)
	testing.expect_value(t, b.sig["opener"].focus_visible, true)
	testing.expect_value(t, b.out.duplicate_ids, 0)
}

@(test)
menu_opened_by_mouse_waits_for_a_choice :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	click(&b, "opener")
	settle(&b)
	testing.expect_value(t, lit(&b), "")
	testing.expect_value(t, b.c.focus, MENU_ID)
	frame(&b, key(.End))
	testing.expect_value(t, lit(&b), "Delete")
	frame(&b, key(.Escape))
	click(&b, "opener")
	settle(&b)
	frame(&b, key(.Home))
	testing.expect_value(t, lit(&b), "Copy")
	frame(&b, move_to(spot(&b, .Menu_Item, "Rename")))
	testing.expect_value(t, lit(&b), "Rename")
	frame(&b, key(.Down), key(.Down))
	testing.expect_value(t, lit(&b), "Reveal")
	frame(&b)
	testing.expect_value(t, lit(&b), "Reveal")
	frame(&b, move_to(spot(&b, .Menu_Item, "Copy")))
	testing.expect_value(t, lit(&b), "Copy")
	frame(&b, move_to(spot(&b, .Menu_Item, "Paste")))
	testing.expect_value(t, lit(&b), "")
	click_at(&b, spot(&b, .Menu_Item, "Paste"))
	expect_picks(t, &b)
	testing.expect(t, overlay_is_open(&b.c, MENU_ID), "a disabled item keeps the menu open")
	click_at(&b, spot(&b, .Menu_Item, "Delete"))
	expect_picks(t, &b, "delete")
	testing.expect_value(t, b.c.focus, OPENER)
}

@(test)
menu_dismissals_return_focus :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	open_by_key(&b)
	frame(&b, key(.Escape))
	testing.expect_value(t, b.count, int(Dismiss.Escape))
	testing.expect(t, !overlay_is_open(&b.c, MENU_ID))
	testing.expect_value(t, b.c.focus, OPENER)

	open_by_key(&b)
	beside := Vec2{600, 440}
	click_at(&b, beside)
	testing.expect_value(t, b.count, int(Dismiss.Outside))
	testing.expect_value(t, b.c.focus, OPENER)
	testing.expect_value(t, b.sig["page"].clicked, false)
	expect_picks(t, &b)

	click(&b, "opener")
	testing.expect(t, overlay_is_open(&b.c, MENU_ID))
	click(&b, "opener")
	testing.expect(t, !overlay_is_open(&b.c, MENU_ID), "the opener toggles its menu")
	settle(&b)
	testing.expect_value(t, len(b.list.prims[.Popup]), 0)
}

@(test)
menu_type_ahead :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	click(&b, "opener")
	settle(&b)
	frame(&b, key(.R), typed("r"))
	testing.expect_value(t, lit(&b), "Rename")
	frame(&b, key(.R), typed("r"))
	testing.expect_value(t, lit(&b), "Reveal")
	frame(&b, key(.R), typed("r"))
	testing.expect_value(t, lit(&b), "Rename")
	frame_at(&b, 1)
	frame(&b, key(.R), typed("R"))
	frame(&b, key(.E), typed("e"))
	frame(&b, key(.V), typed("v"))
	testing.expect_value(t, lit(&b), "Reveal")
	frame_at(&b, 1)
	frame(&b, key(.P), typed("p"))
	testing.expect_value(t, lit(&b), "Reveal")
	frame_at(&b, 1)
	frame(&b, key(.D), typed("d"))
	frame(&b, key(.Enter))
	expect_picks(t, &b, "delete")
}

@(test)
menu_shortcuts_work_while_open :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	open_by_key(&b)
	frame(&b, key(.V, {.Ctrl}))
	expect_picks(t, &b)
	frame(&b, key(.C, {.Ctrl}))
	expect_picks(t, &b, "copy")
	testing.expect(t, !overlay_is_open(&b.c, MENU_ID))
	node, _ := tree_find(b.out.tree, .Menu_Item, "Copy")
	testing.expect(t, node == nil)
}

@(test)
submenus_by_keyboard :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	open_by_key(&b)
	frame(&b, key(.S), typed("s"))
	testing.expect_value(t, lit(&b), "Share")
	testing.expect(t, !marked(&b, "Share", .Expanded))
	frame(&b, key(.Right))
	settle(&b)
	testing.expect(t, marked(&b, "Share", .Expanded))
	testing.expect_value(t, lit(&b), "Share,Mail")
	frame(&b, key(.Down), key(.Down))
	frame(&b, key(.Right))
	settle(&b)
	testing.expect_value(t, lit(&b), "Share,Other,File")
	frame(&b, key(.Left))
	settle(&b)
	testing.expect_value(t, lit(&b), "Share,Other")
	frame(&b, key(.Left))
	settle(&b)
	testing.expect_value(t, lit(&b), "Share")
	testing.expect(t, overlay_is_open(&b.c, MENU_ID))
	frame(&b, key(.Left))
	testing.expect(t, overlay_is_open(&b.c, MENU_ID), "Left only closes submenus")
	frame(&b, key(.Enter))
	settle(&b)
	testing.expect_value(t, lit(&b), "Share,Mail")
	frame(&b, key(.Escape))
	settle(&b)
	testing.expect_value(t, lit(&b), "Share")
	frame(&b, key(.Right))
	frame(&b)
	frame(&b, key(.Down))
	frame(&b, key(.Enter))
	expect_picks(t, &b, "device")
	testing.expect(t, !overlay_is_open(&b.c, MENU_ID), "a pick closes every level")
	testing.expect_value(t, b.c.focus, OPENER)
	testing.expect_value(t, b.out.duplicate_ids, 0)
}

@(test)
submenus_by_mouse :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	click(&b, "opener")
	settle(&b)
	share := spot(&b, .Menu_Item, "Share")
	frame(&b, move_to(share))
	testing.expect_value(t, lit(&b), "Share")
	testing.expect(t, !shown(&b, .Menu, "Share"), "a submenu waits for the pointer to rest")
	testing.expect(t, b.out.wake_at > b.now && b.out.wake_at <= b.now + 0.2)
	frame_at(&b, b.out.wake_at - b.now)
	settle(&b)
	testing.expect(t, shown(&b, .Menu, "Share"))

	mail := spot(&b, .Menu_Item, "Mail")
	reveal := spot(&b, .Menu_Item, "Reveal")
	drift := Vec2{share.x + 40, reveal.y - 10}
	device := spot(&b, .Menu_Item, "Device")
	testing.expect(t, device.x > share.x)
	frame(&b, move_to(drift))
	testing.expect(t, shown(&b, .Menu, "Share"), "crossing a sibling on the way in keeps the submenu")
	frame(&b, move_to(mail))
	testing.expect_value(t, lit(&b), "Share,Mail")

	frame(&b, move_to(reveal))
	testing.expect(t, !shown(&b, .Menu, "Share"), "moving back to a sibling closes the submenu")
	testing.expect_value(t, lit(&b), "Reveal")

	click_at(&b, share)
	settle(&b)
	testing.expect(t, shown(&b, .Menu, "Share"))
	click_at(&b, share)
	settle(&b)
	testing.expect(t, shown(&b, .Menu, "Share"), "clicking the open item keeps its submenu")
	frame(&b, move_to(drift))
	frame_at(&b, 0.3)
	testing.expect(t, !shown(&b, .Menu, "Share"), "resting on a sibling closes the submenu")
	testing.expect_value(t, lit(&b), "Reveal")

	click_at(&b, share)
	settle(&b)
	click_at(&b, spot(&b, .Menu_Item, "Mail"))
	expect_picks(t, &b, "mail")
	testing.expect_value(t, b.c.focus, OPENER)

	click(&b, "opener")
	settle(&b)
	click_at(&b, share)
	settle(&b)
	click_at(&b, {600, 440})
	testing.expect(t, !shown(&b, .Menu, "Share") && !overlay_is_open(&b.c, MENU_ID))
	testing.expect_value(t, b.c.focus, OPENER)
}

@(test)
context_menus_open_at_the_pointer_and_stay_inside :: proc(t: ^testing.T) {
	for scale in ([]f32{1, 1.5, 2}) {
		b: Bench
		defer bench_destroy(&b)
		size := Vec2{640, 480} * scale
		bench_init(&b, menu_view, size, scale)
		margin := 8 * scale
		for x in ([]f32{0, 0.02, 0.5, 0.98, 1}) {
			for y in ([]f32{0.2, 0.5, 0.98, 1}) {
				point := Vec2{min(x * size.x, size.x - 1), min(y * size.y, size.y - 1)}
				frame(&b, move_to(point), press_at(point, 1, .Right))
				frame(&b, release_at(point, .Right))
				settle(&b)
				testing.expectf(t, inside(&b, MENU_ID, margin), "menu at %v leaves the window", point)
				testing.expect_value(t, lit(&b), "")
				frame(&b, key(.S), typed("s"))
				frame(&b, key(.Right))
				settle(&b)
				node, found := tree_find(b.out.tree, .Menu, "Share")
				testing.expect(t, found)
				testing.expectf(t, inside(&b, node.id, margin), "submenu at %v leaves the window", point)
				menu, _ := rect_of(&b.c, MENU_ID)
				testing.expect(t, rect_intersect(menu, node.rect).w <= 2 * scale, "a submenu sits beside its menu")
				frame(&b, key(.Escape))
				frame(&b, key(.Escape))
				testing.expect(t, !overlay_is_open(&b.c, MENU_ID))
			}
		}
	}
}

@(test)
context_menu_moves_with_a_second_right_click :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	for point in ([]Vec2{{120, 160}, {380, 180}}) {
		frame(&b, move_to(point), press_at(point, 1, .Right))
		frame(&b, release_at(point, .Right))
		settle(&b)
		rect, _ := rect_of(&b.c, MENU_ID)
		testing.expect_value(t, Vec2{rect.x, rect.y}, point)
	}
	corner := Vec2{600, 160}
	frame(&b, move_to(corner), press_at(corner, 1, .Right))
	frame(&b, release_at(corner, .Right))
	settle(&b)
	rect, _ := rect_of(&b.c, MENU_ID)
	testing.expect_value(t, rect.x + rect.w, corner.x)
}

@(test)
long_menus_scroll :: proc(t: ^testing.T) {
	view :: proc(r: ^Rig) {
		c := &r.c
		if tile(r, "opener", 80, 30).clicked do menu_open(c, MENU_ID, anchor_box(OPENER))
		if menu_begin(c, MENU_ID) {
			for i in 0 ..< 40 do menu_item(c, fmt.tprintf("Item %02d", i), {id = id(c, "item", i)})
			menu_end(c)
		}
	}
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, view)
	open_by_key(&b)
	testing.expect(t, inside(&b, MENU_ID, 8))
	frame(&b, key(.End))
	settle(&b)
	node, _ := tree_find(b.out.tree, .Menu_Item, "Item 39")
	testing.expect(t, .Selected in node.marks)
	testing.expect_value(t, node.visible, node.rect)
	menu, _ := rect_of(&b.c, MENU_ID)
	testing.expect(t, node.rect.y + node.rect.h <= menu.y + menu.h)
	frame(&b, key(.Page_Up))
	testing.expect_value(t, lit(&b), "Item 31")
}

@(private = "file")
PICKER := id_root("picker")

@(private = "file")
picker_view :: proc(r: ^Rig) {
	b := (^Bench)(r)
	c := &r.c
	{
		column(c, 0, {width = fill(), height = fill()})
		if tile(r, "opener", 80, 30).clicked do overlay_open(c, PICKER)
	}
	if picker_begin(c, PICKER, b.anchor, &b.query, "Filter or create...") {
		picker_group(c, "This PC")
		picked(b, "pictures", picker_row(c, "Pictures", {combo = {.N1, {.Ctrl}}}))
		picked(b, "work", picker_row(c, "Work screenshots", {checked = true, combo = {.N2, {.Ctrl}}}))
		picker_group(c, "Studio Mac")
		picked(b, "reactions", picker_row(c, "Reactions"))
		picked(b, "archive", picker_row(c, "Archive"))
		for i in 0 ..< b.rows do picker_row(c, fmt.tprintf("Extra %d", i))
		if name := txt.edit_text(&b.query); name != "" && b.flags["create"] {
			if picker_row(c, fmt.tprintf("Create %q", name), {always = true}) do picked(b, "create", true)
		}
		picker_footer(c)
		picked(b, "new", picker_row(c, "New Library"))
		menu_separator(c)
		picked(b, "settings", picker_row(c, "Settings"))
		picker_end(c)
	}
	reason := overlay_dismissed(c, PICKER)
	if reason != .None do r.count = int(reason)
}

@(private = "file")
type_text :: proc(b: ^Bench, str: string) {
	for i in 0 ..< len(str) do frame(b, typed(str[i:i + 1]))
}

@(test)
picker_filters_and_picks_by_keyboard :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.anchor = anchor_box(OPENER)
	bench_init(&b, picker_view)
	sys: txt.System
	_, _, ok := txt.dwrite_system_init(&sys, .Grayscale, {}, "en-us")
	if !testing.expect(t, ok, "DirectWrite text system") do return
	defer txt.system_destroy(&sys)
	b.c.text = &sys
	open_by_key(&b)
	field, _ := tree_find(b.out.tree, .Text_Field)
	testing.expect(t, .Focused in field.marks, "the filter has the keyboard from the start")
	testing.expect_value(t, lit(&b), "Work screenshots")
	frame(&b, key(.Down))
	testing.expect_value(t, lit(&b), "Reactions")
	frame(&b, key(.Up), key(.Up), key(.Up))
	testing.expect_value(t, lit(&b), "Settings")

	type_text(&b, "AR")
	testing.expect_value(t, lit(&b), "Archive")
	testing.expect(t, !shown(&b, .Group, "This PC") && shown(&b, .Group, "Studio Mac"))
	testing.expect(t, !shown(&b, .Menu_Item, "Reactions") && shown(&b, .Menu_Item, "New Library"))
	frame(&b, key(.Backspace), key(.Backspace))
	testing.expect_value(t, lit(&b), "Work screenshots")
	type_text(&b, "scr wor")
	testing.expect_value(t, lit(&b), "Work screenshots")
	frame(&b, key(.Backspace, {.Ctrl}))
	testing.expect_value(t, txt.edit_text(&b.query), "scr ")
	frame(&b, key(.Enter))
	expect_picks(t, &b, "work")
	testing.expect(t, !overlay_is_open(&b.c, PICKER))
	testing.expect_value(t, b.c.focus, OPENER)

	open_by_key(&b)
	testing.expect_value(t, txt.edit_text(&b.query), "")
	frame(&b, typed("arc"), key(.Enter))
	expect_picks(t, &b, "archive")
	testing.expect_value(t, b.out.duplicate_ids, 0)
}

@(test)
picker_without_a_match :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.anchor = anchor_box(OPENER)
	bench_init(&b, picker_view)
	open_by_key(&b)
	type_text(&b, "zzz")
	testing.expect_value(t, lit(&b), "")
	frame(&b, key(.Enter))
	expect_picks(t, &b)
	testing.expect(t, overlay_is_open(&b.c, PICKER))
	frame(&b, key(.Down))
	testing.expect_value(t, lit(&b), "New Library")
	b.flags["create"] = true
	frame(&b, typed("y"))
	frame(&b)
	testing.expect_value(t, lit(&b), `Create "zzzy"`)
	frame(&b, key(.Enter))
	expect_picks(t, &b, "create")
}

@(test)
picker_by_mouse_keeps_the_filter_focused :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.anchor = anchor_box(OPENER)
	bench_init(&b, picker_view)
	click(&b, "opener")
	settle(&b)
	field := b.c.focus
	click_at(&b, spot(&b, .Group, "Studio Mac"))
	testing.expect_value(t, b.c.focus, field)
	focus(&b.c, PICKER)
	frame(&b)
	testing.expect_value(t, b.c.focus, field)
	frame(&b, move_to(spot(&b, .Menu_Item, "Archive")))
	testing.expect_value(t, lit(&b), "Archive")
	frame(&b, key(.Up))
	testing.expect_value(t, lit(&b), "Reactions")
	click_at(&b, spot(&b, .Menu_Item, "New Library"))
	expect_picks(t, &b, "new")
	testing.expect_value(t, b.c.focus, OPENER)

	click(&b, "opener")
	frame(&b, key(.N1, {.Ctrl}))
	expect_picks(t, &b, "pictures")
	click(&b, "opener")
	click_at(&b, {620, 400})
	testing.expect_value(t, b.count, int(Dismiss.Outside))
	testing.expect_value(t, b.c.focus, OPENER)
	click(&b, "opener")
	frame(&b, key(.Escape))
	testing.expect_value(t, b.count, int(Dismiss.Escape))
	testing.expect_value(t, b.c.focus, OPENER)
}

@(test)
long_picker_keeps_its_filter_and_footer :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.anchor = anchor_box(OPENER)
	b.rows = 40
	bench_init(&b, picker_view)
	open_by_key(&b)
	testing.expect(t, inside(&b, PICKER, 8))
	settings, _ := tree_find(b.out.tree, .Menu_Item, "Settings")
	field, _ := tree_find(b.out.tree, .Text_Field)
	testing.expect_value(t, settings.visible, settings.rect)
	testing.expect_value(t, field.visible, field.rect)
	for _ in 0 ..< 5 do frame(&b, key(.Page_Down))
	settle(&b)
	node, _ := tree_find(b.out.tree, .Menu_Item, lit(&b))
	testing.expect_value(t, node.name, "Extra 37")
	testing.expect_value(t, node.visible, node.rect)
}

@(private = "file")
DIALOG := id_root("dialog")

@(private = "file")
popup_view :: proc(r: ^Rig) {
	b := (^Bench)(r)
	c := &r.c
	{
		column(c, 0, {width = fill(), height = fill(), gap = 8})
		if tile(r, "opener", 80, 30).clicked do overlay_open(c, id_root("popover"))
		if tile(r, "settings", 80, 30).clicked do overlay_open(c, id_root("modal"))
		if tile(r, "remove", 80, 30).clicked do overlay_open(c, DIALOG)
	}
	if popover_begin(c, id_root("popover"), b.anchor, "Text", {sticky = b.flags["sticky"]}) {
		tile(r, "inner", 200, 40)
		if tile(r, "tall", 200, f32(b.rows)).clicked do overlay_close(c, id_root("popover"))
		popover_end(c)
	}
	if modal_begin(c, id_root("modal"), "Settings", {sticky = b.flags["sticky"]}) {
		tile(r, "toggle", 60, 20)
		if tile(r, "erase", 60, 20).clicked do overlay_open(c, DIALOG)
		modal_footer(c)
		tile(r, "done", 60, 28)
		modal_end(c)
	}
	if answer := confirm(c, DIALOG, b.spec); answer != .None do b.answer = answer
}

@(test)
popovers_hang_from_their_control :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.anchor = anchor_box(OPENER, gap = 6)
	b.rows = 30
	bench_init(&b, popup_view)
	open_by_key(&b)
	rect, _ := rect_of(&b.c, id_root("popover"))
	testing.expect_value(t, rect, Rect{8, 36, 224, 94})
	frame(&b, key(.Tab))
	testing.expect_value(t, b.c.focus, id_root("inner"))
	frame(&b, key(.Tab), key(.Tab))
	testing.expect_value(t, b.c.focus, id_root("inner"))
	click_at(&b, middle(&b, "inner"))
	testing.expect(t, overlay_is_open(&b.c, id_root("popover")))
	click_at(&b, {600, 440})
	testing.expect(t, !overlay_is_open(&b.c, id_root("popover")))
	testing.expect_value(t, b.c.focus, OPENER)

	open_by_key(&b)
	frame(&b, key(.Escape))
	testing.expect_value(t, b.c.focus, OPENER)
	b.flags["sticky"] = true
	open_by_key(&b)
	click_at(&b, {600, 440})
	testing.expect(t, overlay_is_open(&b.c, id_root("popover")))
	frame(&b, key(.Escape))
	testing.expect(t, !overlay_is_open(&b.c, id_root("popover")))
}

@(test)
popups_near_every_edge_stay_inside :: proc(t: ^testing.T) {
	SIDES := [Side]Align{.Below = .Start, .Above = .End, .Right = .Center, .Left = .Start}
	for view, which in ([]proc(r: ^Rig){popup_view, picker_view}) {
		b: Bench
		defer bench_destroy(&b)
		b.anchor = anchor_box(OPENER)
		b.rows = 120
		bench_init(&b, view)
		popup := id_root("popover") if which == 0 else PICKER
		open_by_key(&b)
		for align, side in SIDES {
			for x in ([]f32{-20, 0, 300, 600, 650}) {
				for y in ([]f32{-20, 0, 220, 450, 490}) {
					b.anchor = anchor_rect({x, y, 40, 28}, side, align, 4)
					frame(&b)
					testing.expectf(t, inside(&b, popup, 8), "%v %v at %v,%v leaves the window", side, align, x, y)
				}
			}
		}
		b.size = {200, 160}
		frame(&b)
		testing.expect(t, inside(&b, popup, 8), "a popup shrinks with its window")
	}
}

@(private = "file")
covers_window :: proc(b: ^Bench, p: draw.Prim) -> bool {
	return p.rect == {0, 0, b.size.x, b.size.y} && p.fill[3] > 0
}

@(private = "file")
window_scrim :: proc(b: ^Bench) -> (index: int, only: bool) {
	index = -1
	for p, i in b.list.prims[.Popup] {
		if !covers_window(b, p) do continue
		if index >= 0 do return i, false
		index = i
	}
	return index, index >= 0 && b.list.prims[.Popup][index].fill == b.theme.colors.scrim
}

@(private = "file")
window_dim :: proc(b: ^Bench) -> f32 {
	left := f32(1)
	for p in b.list.prims[.Popup] do if covers_window(b, p) do left *= 1 - f32(p.fill[3]) / 255
	return 1 - left
}

@(private = "file")
prim_at :: proc(b: ^Bench, r: Rect) -> int {
	for p, i in b.list.prims[.Popup] do if p.rect == {r.x, r.y, r.w, r.h} && p.fill == b.theme.colors.popup do return i
	return -1
}

@(test)
a_long_popup_scrolls_by_its_bar :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view, {240, 160})
	open_by_key(&b)
	settle(&b)
	items := id_child(MENU_ID, "items")
	menu, _ := rect_of(&b.c, MENU_ID)
	bar, _ := rect_of(&b.c, id_child(items, "scrollbar", 1))
	testing.expect_value(t, bar.x + bar.w, menu.x + menu.w)
	limit := scroll_state(&b.c, items).limit.y
	if !testing.expect(t, limit > 0) do return
	grab := Vec2{bar.x + bar.w - 4, bar.y + 10}
	frame(&b, move_to(grab), press_at(grab))
	frame(&b, move_to(grab + {-60, 300}))
	testing.expect_value(t, scroll_offset(&b.c, items).y, limit)
	frame(&b, release_at(grab + {-60, 300}))
	settle(&b)
	testing.expect(t, overlay_is_open(&b.c, MENU_ID), "letting go outside keeps the menu")
	testing.expect_value(t, scroll_offset(&b.c, items).y, limit)
	expect_picks(t, &b)
	click_at(&b, spot(&b, .Menu_Item, "Delete"))
	expect_picks(t, &b, "delete")
}

@(test)
modals_block_and_stack :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.spec = {title = "Delete?", message = "It is gone for good.", confirm = "Delete", cancel = "Cancel", destructive = true}
	bench_init(&b, popup_view)
	click(&b, "settings")
	settle(&b)
	rect, _ := rect_of(&b.c, id_root("modal"))
	testing.expect_value(t, rect.x + rect.w / 2, 320)
	testing.expect_value(t, rect.w, 440)
	testing.expect(t, abs(rect.y + rect.h / 2 - 240) <= 1)
	scrim := b.list.prims[.Popup][0]
	testing.expect_value(t, scrim.rect, [4]f32{0, 0, 640, 480})
	testing.expect_value(t, scrim.fill, b.theme.colors.scrim)
	frame(&b, move_to(middle(&b, "remove")))
	testing.expect_value(t, b.sig["remove"].hovered, false)

	click(&b, "erase")
	settle(&b)
	testing.expect(t, shown(&b, .Dialog, "Delete?") && shown(&b, .Dialog, "Settings"))
	card := prim_at(&b, at(&b, "modal"))
	dimmed, only := window_scrim(&b)
	testing.expect(t, only, "one scrim for the whole stack")
	testing.expect(t, dimmed > card, "the scrim lies between the two cards")
	frame(&b, key(.Escape))
	testing.expect_value(t, b.answer, Confirm_Answer.Cancel)
	testing.expect(t, !shown(&b, .Dialog, "Delete?") && shown(&b, .Dialog, "Settings"))
	testing.expect_value(t, b.c.focus, id_root("erase"))
	for b.out.animating {
		dim := window_dim(&b)
		testing.expectf(t, dim > 0.4 && dim < 0.5, "the window stays as dark while the top card leaves: %v", dim)
		frame(&b)
	}
	dimmed, only = window_scrim(&b)
	testing.expect(t, only && dimmed == 0, "the lower card has its scrim back")
	click_at(&b, {10, 470})
	testing.expect(t, !overlay_is_open(&b.c, id_root("modal")))
	testing.expect_value(t, b.c.focus, id_root("settings"))

	click(&b, "settings")
	click_at(&b, spot(&b, .Button, "Close"))
	testing.expect(t, !overlay_is_open(&b.c, id_root("modal")))
	testing.expect_value(t, b.c.focus, id_root("settings"))
	b.flags["sticky"] = true
	click(&b, "settings")
	click_at(&b, {10, 470})
	testing.expect(t, overlay_is_open(&b.c, id_root("modal")))
	b.size = {240, 160}
	frame(&b)
	testing.expect(t, inside(&b, id_root("modal"), 24))
}

@(private = "file")
ask :: proc(b: ^Bench) {
	b.answer = .None
	focus(&b.c, id_root("remove"), true)
	frame(b, key(.Enter))
	settle(b)
}

@(test)
confirm_answers :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	b.spec = {title = "Replace it?", confirm = "Replace", cancel = "Cancel", extra = "Open"}
	bench_init(&b, popup_view)
	ask(&b)
	replace, _ := tree_find(b.out.tree, .Button, "Replace")
	testing.expect(t, .Focused in replace.marks)
	frame(&b, key(.Enter))
	testing.expect_value(t, b.answer, Confirm_Answer.Confirm)
	testing.expect_value(t, b.c.focus, id_root("remove"))
	testing.expect(t, !overlay_is_open(&b.c, DIALOG))

	ask(&b)
	frame(&b, key(.Left))
	frame(&b, key(.Enter))
	testing.expect_value(t, b.answer, Confirm_Answer.Cancel)
	ask(&b)
	click_at(&b, spot(&b, .Button, "Open"))
	testing.expect_value(t, b.answer, Confirm_Answer.Extra)
	ask(&b)
	click_at(&b, {5, 470})
	testing.expect_value(t, b.answer, Confirm_Answer.Cancel)
	testing.expect_value(t, b.c.focus, id_root("remove"))

	ask(&b)
	click_at(&b, spot(&b, .Dialog, "Replace it?") - {0, 40})
	testing.expect_value(t, b.answer, Confirm_Answer.None)
	frame(&b, key(.Enter))
	testing.expect_value(t, b.answer, Confirm_Answer.Confirm)

	b.spec.destructive = true
	ask(&b)
	frame(&b, key(.Enter))
	testing.expect_value(t, b.answer, Confirm_Answer.Cancel)
	b.spec.default_answer = .Confirm
	ask(&b)
	frame(&b, key(.Enter))
	testing.expect_value(t, b.answer, Confirm_Answer.Confirm)

	b.spec = {title = "Reserved", confirm = "OK"}
	ask(&b)
	testing.expect(t, !shown(&b, .Button, "Cancel"))
	frame(&b, key(.Escape))
	testing.expect_value(t, b.answer, Confirm_Answer.Cancel)
}

@(test)
popups_come_to_rest :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	focus(&b.c, OPENER, true)
	frame(&b, key(.Enter))
	testing.expect(t, b.out.animating)
	testing.expect(t, settle(&b) <= 9)
	builds := b.builds
	hash := draw.list_hash(&b.list)
	frame(&b)
	testing.expect_value(t, b.builds, builds + 1)
	testing.expect_value(t, draw.list_hash(&b.list), hash)
	testing.expect_value(t, b.out.wake_at, WAKE_NEVER)
	b.theme.motion.disabled = true
	frame(&b, key(.Escape))
	testing.expect_value(t, len(b.list.prims[.Popup]), 0)
}

@(test)
popup_colors_say_what_items_do :: proc(t: ^testing.T) {
	b: Bench
	defer bench_destroy(&b)
	bench_init(&b, menu_view)
	open_by_key(&b)
	fills :: proc(b: ^Bench, color: Color) -> int {
		count := 0
		for p in b.list.prims[draw.Layer.Popup] do if p.fill == color do count += 1
		return count
	}
	testing.expect_value(t, fills(&b, b.theme.colors.accent), 1)
	frame(&b, key(.End))
	settle(&b)
	testing.expect_value(t, fills(&b, b.theme.colors.accent), 0)
	testing.expect_value(t, fills(&b, b.theme.colors.danger), 1)
	testing.expect(t, marked(&b, "Paste", .Disabled))
}
