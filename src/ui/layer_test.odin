package ui

import "core:testing"

import "../draw"
import "../input"

@(private = "file")
MENU :: Overlay_Style {
	float = {
		anchor = {kind = .Box, gap = 4, margin = 8},
		pad = {6, 6, 6, 6},
		enter = ANIM_ENTER,
		exit = ANIM_EXIT,
		enter_scale = 0.98,
		paint = {fill = {30, 30, 30, 255}, radii = 10},
	},
	dismiss = {.Escape, .Outside, .Blur},
}

@(private = "file")
menu_style :: proc(anchor: Id) -> Overlay_Style {
	s := MENU
	s.anchor.id = anchor
	return s
}

@(private = "file")
menu_view :: proc(r: ^Rig) {
	c := &r.c
	{
		page := column(c, id_root("page"), {flags = {.Context_Menu}, gap = 10, width = fill(), height = fill()})
		note(r, "page", signal(c, page))
		tile(r, "first", 80, 30)
		if tile(r, "opener", 80, 30).clicked do overlay_open(c, id_root("menu"))
		if !r.flags["no field"] {
			field := box(c, id_root("field"), {.Focusable, .Text_Input})
			field.width, field.height = dip(80), dip(30)
			note(r, "field", signal(c, field))
		}
		if shortcut(c, {.S, {.Ctrl}}) do r.clicks["base shortcut"] += 1
	}
	if menu := overlay_begin(c, id_root("menu"), menu_style(id_root("opener"))); menu != nil {
		box_describe(menu, .Menu, "Actions")
		r.flags["menu built"] = true
		if box_key(c, menu, {key = .Down}) do focus_move(c, menu.id, 1)
		if box_key(c, menu, {key = .Up}) do focus_move(c, menu.id, -1)
		if tile(r, "copy", 90, 32, {.Clickable, .Focusable, .No_Tab}).clicked do overlay_close(c, id_root("menu"))
		if tile(r, "more", 90, 32, {.Clickable, .Focusable, .No_Tab}).clicked do overlay_open(c, id_root("nested"))
		if shortcut(c, {.S, {.Ctrl}}) do r.clicks["menu shortcut"] += 1
		if nested := overlay_begin(c, id_root("nested"), menu_style(id_root("more"))); nested != nil {
			tile(r, "deep", 40, 20)
			overlay_end(c)
		}
		overlay_end(c)
	}
	reason := overlay_dismissed(c, id_root("menu"))
	if reason != .None do r.count = int(reason)
}

@(test)
menu_takes_and_returns_focus :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, menu_view)
	menu, opener := id_root("menu"), id_root("opener")
	frame(&r, key(.Tab), key(.Tab))
	testing.expect_value(t, r.c.focus, opener)
	frame(&r, key(.Enter))
	testing.expect(t, overlay_is_open(&r.c, menu))
	testing.expect_value(t, r.c.focus, menu)
	testing.expect(t, r.out.animating)
	testing.expect(t, settle(&r) <= 9)
	rect := at(&r, "menu")
	testing.expect_value(t, rect, Rect{8, 74, 102, 76})

	frame(&r, key(.Down))
	testing.expect_value(t, r.c.focus, id_root("copy"))
	frame(&r, key(.Up))
	testing.expect_value(t, r.c.focus, id_root("more"))
	testing.expect_value(t, r.sig["more"].focus_visible, true)
	frame(&r, key(.S, {.Ctrl}))
	testing.expect_value(t, r.clicks["base shortcut"], 0)
	testing.expect_value(t, r.clicks["menu shortcut"], 1)

	r.flags["menu built"] = false
	frame(&r, key(.Escape))
	testing.expect_value(t, r.c.focus, opener)
	testing.expect_value(t, r.sig["opener"].focus_visible, true)
	testing.expect_value(t, r.count, int(Dismiss.Escape))
	r.flags["menu built"] = false
	frame(&r)
	testing.expect_value(t, r.flags["menu built"], false)
	testing.expect(t, len(r.list.prims[.Popup]) == 1, "the closed menu fades out by itself")
	alpha := r.list.prims[.Popup][0].fill[3]
	testing.expect(t, alpha > 0 && alpha < 255)
	testing.expect(t, settle(&r) <= 8)
	testing.expect_value(t, len(r.list.prims[.Popup]), 0)
	frame(&r, key(.S, {.Ctrl}))
	testing.expect_value(t, r.clicks["base shortcut"], 1)
}

@(test)
item_click_closes_and_returns_focus :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, menu_view)
	click(&r, "opener")
	settle(&r)
	testing.expect_value(t, r.c.focus_ring, false)
	click(&r, "copy")
	testing.expect_value(t, r.clicks["copy"], 1)
	testing.expect(t, !overlay_is_open(&r.c, id_root("menu")))
	testing.expect_value(t, r.c.focus, id_root("opener"))
	testing.expect_value(t, r.sig["opener"].focus_visible, false)
	testing.expect_value(t, r.count, 0)
}

@(test)
outside_click_only_dismisses :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, menu_view)
	click(&r, "opener")
	settle(&r)
	first := middle(&r, "first")
	frame(&r, move_to(first))
	testing.expect_value(t, r.sig["first"].hovered, false)
	frame(&r, press_at(first))
	testing.expect_value(t, r.count, int(Dismiss.Outside))
	frame(&r, release_at(first))
	testing.expect_value(t, r.clicks["first"], 0)
	testing.expect_value(t, r.c.focus, id_root("opener"))
	testing.expect_value(t, r.sig["first"].hovered, true)

	click(&r, "opener")
	settle(&r)
	click(&r, "opener")
	testing.expect(t, !overlay_is_open(&r.c, id_root("menu")), "the opener toggles its menu")

	click(&r, "opener")
	settle(&r)
	spot := Vec2{300, 250}
	frame(&r, press_at(spot, 1, .Right))
	frame(&r, release_at(spot, .Right))
	testing.expect(t, !overlay_is_open(&r.c, id_root("menu")))
	testing.expect_value(t, r.sig["page"].context_at, Maybe(Vec2)(spot))

	click(&r, "opener")
	r.active = false
	frame(&r, input.Focus_Event{})
	testing.expect_value(t, r.count, int(Dismiss.Blur))
	testing.expect(t, !overlay_is_open(&r.c, id_root("menu")))
}

@(test)
nested_overlays_close_in_order :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, menu_view)
	click(&r, "opener")
	click(&r, "more")
	settle(&r)
	testing.expect_value(t, r.c.focus, id_root("nested"))
	frame(&r, key(.Tab))
	testing.expect_value(t, r.c.focus, id_root("deep"))
	frame(&r, key(.Tab))
	testing.expect_value(t, r.c.focus, id_root("deep"))
	frame(&r, press_at(middle(&r, "copy")), release_at(middle(&r, "copy")))
	testing.expect(t, !overlay_is_open(&r.c, id_root("nested")) && overlay_is_open(&r.c, id_root("menu")))
	testing.expect_value(t, r.clicks["copy"], 0)
	testing.expect_value(t, r.c.focus, id_root("more"))

	click(&r, "more")
	settle(&r)
	overlay_close(&r.c, id_root("menu"))
	frame(&r)
	testing.expect_value(t, len(r.c.overlays), 0)
	testing.expect_value(t, r.c.focus, id_root("opener"))
}

@(test)
field_keeps_its_focus_through_a_menu :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, menu_view)
	click(&r, "field")
	overlay_open(&r.c, id_root("menu"))
	frame(&r)
	testing.expect_value(t, r.c.focus, id_root("menu"))
	testing.expect_value(t, r.sig["field"].focused, false)
	testing.expect_value(t, r.sig["field"].focus_lost, false)
	frame(&r, key(.Escape))
	testing.expect_value(t, r.sig["field"].focused, true)
	testing.expect_value(t, r.sig["field"].focus_gained, false)

	overlay_open(&r.c, id_root("menu"))
	frame(&r)
	r.flags["no field"] = true
	frame(&r)
	frame(&r, key(.Escape))
	testing.expect_value(t, r.c.focus, Id(0))
	click(&r, "opener")
	testing.expect_value(t, r.c.focus, id_root("menu"))
}

@(private = "file")
modal_view :: proc(r: ^Rig) {
	c := &r.c
	{
		column(c, id_root("page"), {width = fill(), height = fill()})
		tile(r, "under", 400, 300)
	}
	id := id_root("settings")
	if overlay_dismissed(c, id) != .None do r.flags["open"] = false
	if r.flags["open"] do overlay_open(c, id)
	else do overlay_close(c, id)
	style := Overlay_Style {
		float = {anchor = anchor_window(), exit = ANIM_EXIT, enter = ANIM_ENTER, pad = pad_all(20), gap = 10},
		dismiss = {.Escape},
		focus = .First,
		scrim = r.theme.colors.scrim,
	}
	if dialog := overlay_begin(c, id, style); dialog != nil {
		tile(r, "ok", 60, 28)
		tile(r, "cancel", 60, 28)
		overlay_end(c)
	}
}

@(test)
modal_blocks_the_page :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, modal_view)
	r.flags["open"] = true
	frame(&r)
	testing.expect_value(t, r.c.focus, id_root("ok"))
	testing.expect_value(t, r.sig["ok"].focus_visible, false)
	settle(&r)
	frame(&r, key(.Tab), key(.Tab), key(.Tab))
	testing.expect_value(t, r.c.focus, id_root("cancel"))
	corner := Vec2{5, 5}
	frame(&r, move_to(corner), press_at(corner), release_at(corner))
	testing.expect_value(t, r.clicks["under"], 0)
	testing.expect_value(t, r.sig["under"].hovered, false)
	testing.expect_value(t, r.c.focus, id_root("cancel"))
	card := at(&r, "settings")
	frame(&r, press_at({card.x + 2, card.y + 2}))
	testing.expect_value(t, r.c.focus, id_root("settings"))
	frame(&r, release_at({card.x + 2, card.y + 2}), key(.Escape))
	testing.expect_value(t, r.flags["open"], false)
	testing.expect_value(t, r.c.focus, Id(0))
	settle(&r)
	frame(&r, press_at(corner), release_at(corner))
	testing.expect_value(t, r.clicks["under"], 1)
}

@(test)
disabling_animations_snaps :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, menu_view)
	r.theme.motion.disabled = true
	click(&r, "opener")
	testing.expect_value(t, r.out.animating, false)
	testing.expect_value(t, len(r.list.prims[.Popup]), 1)
	testing.expect_value(t, r.list.prims[.Popup][0].fill[3], 255)
	testing.expect_value(t, r.list.prims[.Popup][0].rect[2], 102)
	frame(&r, key(.Escape))
	testing.expect_value(t, r.out.animating, false)
	testing.expect_value(t, len(r.list.prims[.Popup]), 0)

	r.theme.motion = {speed = 0.5}
	click(&r, "opener")
	slow := settle(&r)
	frame(&r, key(.Escape))
	settle(&r)
	r.theme.motion = {speed = 4}
	click(&r, "opener")
	testing.expect(t, settle(&r) < slow / 4)
}

@(test)
tracks_end_on_time :: proc(t: ^testing.T) {
	for spec in ([?]Anim_Spec{ANIM_FAST, ANIM_NORMAL, ANIM_SLOW, ANIM_SPRING}) {
		track := track_at(0)
		track_aim(&track, 1, 100, spec)
		half := 1 + f64(spec.seconds) / 2
		before := track_value(track, half)
		testing.expect(t, before > 0 && before < 100)
		track_aim(&track, half, 20, spec)
		testing.expect(t, abs(track_value(track, half) - before) < 0.01, "retargeting does not jump")
		testing.expect(t, track_moving(track, half + f64(spec.seconds) * 0.9))
		testing.expect(t, abs(track_value(track, half + f64(spec.seconds) * 0.999) - 20) < 0.5)
		testing.expect(t, !track_moving(track, half + f64(spec.seconds) + 1e-4))
		testing.expect_value(t, track_value(track, half + f64(spec.seconds) + 1e-4), 20)
	}
}

@(test)
themes_keep_text_readable :: proc(t: ^testing.T) {
	accents := [?]Color{DEFAULT_ACCENT, {0xFF, 0xD7, 0x00, 0xFF}, {0x10, 0x10, 0x40, 0xFF}, {0xF8, 0xF8, 0xF8, 0xFF}}
	for dark in ([?]bool{true, false}) {
		for accent in accents {
			theme := theme_make(dark, accent)
			colors := &theme.colors
			testing.expect(t, color_contrast(colors.text, colors.pane) >= 10)
			testing.expect(t, color_contrast(color_over(colors.pane, colors.text_muted), colors.pane) >= 4.5)
			testing.expect(t, color_contrast(colors.accent_text, colors.pane) >= 4.5)
			testing.expect(t, color_contrast(colors.on_accent, colors.accent) >= 2.6)
			lighter := color_luminance(colors.window) > color_luminance(colors.pane)
			testing.expect_value(t, lighter, dark)
		}
	}
	testing.expect_value(t, color_mix({0, 0, 0, 0}, {200, 100, 50, 255}, 0.5), Color{200, 100, 50, 128})
	testing.expect_value(t, color_over({0, 0, 0, 255}, {255, 255, 255, 128}), Color{128, 128, 128, 255})
	testing.expect_value(t, draw.WHITE, color_mix(draw.WHITE, {0, 0, 0, 255}, 0))
}

@(private = "file")
submenu_view :: proc(r: ^Rig) {
	c := &r.c
	if r.flags["rename"] {
		b := box(c, id_root("rename field"), {.Focusable, .Text_Input})
		b.width, b.height = dip(80), dip(20)
		note(r, "rename field", signal(c, b))
	}
	if root := overlay_begin(c, id_root("root"), menu_style(id_root("opener"))); root != nil {
		tile(r, "plain", 90, 32)
		if tile(r, "sub", 90, 32).hovered do overlay_open(c, id_root("sub menu"))
		if tile(r, "rename", 90, 32).clicked {
			r.flags["rename"] = true
			focus(c, id_root("rename field"))
			overlay_close(c, id_root("root"))
		}
		style := menu_style(id_root("sub"))
		style.anchor.side = .Right
		style.mouse = .Reach_Parent
		if sub := overlay_begin(c, id_root("sub menu"), style); sub != nil {
			tile(r, "leaf", 90, 32)
			overlay_end(c)
		}
		overlay_end(c)
	}
	if tile(r, "opener", 80, 30).clicked do overlay_open(c, id_root("root"))
	if tile(r, "page button", 80, 30).clicked do r.count += 1
	{
		style := Float_Style {
			anchor = anchor_window({1, 1}, {}, 12),
			layer  = .Float,
			exit   = ANIM_EXIT,
			paint  = {fill = {255, 255, 255, 255}},
		}
		if !r.flags["quiet"] {
			float(c, id_root("toast"), style)
			tile(r, "undo", 50, 20)
		}
	}
	recorder := box(c, id_root("recorder"), {.Focusable, .Raw_Keys})
	recorder.width, recorder.height = dip(80), dip(20)
	it := inputs(c, recorder)
	for item in input_next(&it) {
		if e, is_key := item.event.(input.Key_Event); is_key && e.down {
			item.used = true
			r.clicks["recorded"] += 1
		}
	}
	if shortcut(c, {.S, {.Ctrl}}, everywhere = true) do r.clicks["everywhere"] += 1
}

@(test)
submenus_let_the_parent_menu_react :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, submenu_view)
	click(&r, "opener")
	testing.expect_value(t, r.c.focus, id_root("root"))
	settle(&r)
	frame(&r, move_to(middle(&r, "sub")))
	settle(&r)
	testing.expect(t, overlay_is_open(&r.c, id_root("sub menu")))
	leaf, parent := at(&r, "sub menu"), at(&r, "sub")
	testing.expect_value(t, leaf.x, parent.x + parent.w + 4)
	frame(&r, move_to(middle(&r, "plain")))
	testing.expect_value(t, r.sig["plain"].hovered, true)
	frame(&r, move_to(middle(&r, "page button")))
	testing.expect_value(t, r.sig["page button"].hovered, false)
	frame(&r, press_at(middle(&r, "plain")), release_at(middle(&r, "plain")))
	testing.expect_value(t, r.clicks["plain"], 1)
	testing.expect(t, !overlay_is_open(&r.c, id_root("sub menu")) && overlay_is_open(&r.c, id_root("root")))
}

@(test)
menu_action_can_move_focus :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, submenu_view)
	click(&r, "opener")
	settle(&r)
	click(&r, "rename")
	testing.expect_value(t, r.c.focus, id_root("rename field"))
	testing.expect_value(t, r.sig["rename field"].focus_gained, true)
	frame(&r)
	testing.expect_value(t, r.sig["rename field"].focus_lost, false)
	r.flags["rename"] = false
	frame(&r)
	testing.expect_value(t, r.c.focus, Id(0))
}

@(test)
floats_react_and_fade :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, submenu_view)
	expect_rect(t, at(&r, "toast"), {338, 268, 50, 20})
	click(&r, "undo")
	testing.expect_value(t, r.clicks["undo"], 1)
	r.flags["quiet"] = true
	frame(&r)
	frame(&r)
	testing.expect_value(t, len(r.list.prims[.Float]), 1)
	settle(&r)
	testing.expect_value(t, len(r.list.prims[.Float]), 0)
}

@(test)
recorder_sees_every_key :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, submenu_view)
	frame(&r, key(.S, {.Ctrl}))
	testing.expect_value(t, r.clicks["everywhere"], 1)
	frame(&r, press_at(middle(&r, "recorder")), release_at(middle(&r, "recorder")))
	frame(&r, key(.S, {.Ctrl}), key(.Tab), key(.Escape), key(.Space))
	testing.expect_value(t, r.clicks["recorded"], 4)
	testing.expect_value(t, r.clicks["everywhere"], 1)
	testing.expect_value(t, r.c.focus, id_root("recorder"))
}

@(test)
popups_scale_in_around_their_center :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, submenu_view)
	r.theme.motion.speed = 0.1
	pos := middle(&r, "opener")
	frame(&r, move_to(pos), press_at(pos), release_at(pos))
	frame(&r)
	final := at(&r, "root")
	drawn := r.list.prims[.Popup][0].rect
	testing.expect(t, drawn[2] < final.w && drawn[2] >= final.w * 0.98)
	testing.expect(t, abs((drawn[0] + drawn[2] / 2) - (final.x + final.w / 2)) < 0.01)
	testing.expect(t, abs((drawn[1] + drawn[3] / 2) - (final.y + final.h / 2)) < 0.01)
	testing.expect_value(t, r.list.prims[.Popup][0].clip, [4]f32{0, 0, 400, 300})
}
