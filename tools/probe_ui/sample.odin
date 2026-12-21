package probe_ui

import "veil:draw"
import "veil:input"
import "veil:text"
import "veil:ui"

GLYPH_MENU :: "\uE700"
GLYPH_EYE :: "\uE890"
GLYPH_COMMAND :: "\uE756"
GLYPH_DEVICE :: "\uE7F4"
GLYPH_PICTURE :: "\uE8B9"
GLYPH_MORE :: "\uE712"
GLYPH_ADD :: "\uE710"
GLYPH_SEARCH :: "\uE721"
GLYPH_FILTER :: "\uE71C"
GLYPH_CHECK :: "\uE73E"
GLYPH_COPY :: "\uE8C8"
GLYPH_TAG :: "\uE8EC"
GLYPH_EDIT :: "\uE70F"
GLYPH_SETTINGS :: "\uE713"
GLYPH_EXPAND :: "\uE740"
GLYPH_MINIMIZE :: "\uE921"
GLYPH_MAXIMIZE :: "\uE922"
GLYPH_CLOSE :: "\uE8BB"

Sample :: struct {
	selected:   int,
	row_clicks: int,
	close_over: bool,
}

Picture :: struct {
	name, detail: string,
	top, bottom:  draw.Color,
}

PICTURES := [?]Picture {
	{"cat-loaf.gif", "cats, reaction", {0xF9, 0x73, 0x16, 255}, {0xEA, 0x58, 0x0C, 255}},
	{"deploy-friday.png", "work", {0x3B, 0x82, 0xF6, 255}, {0x1D, 0x4E, 0xD8, 255}},
	{"Screenshot 2026-12-18 at 14.02.png", "no tags", {0x22, 0xC5, 0x5E, 255}, {0x15, 0x80, 0x3D, 255}},
	{"mind-blown.webp", "reaction, wow", {0xA8, 0x55, 0xF7, 255}, {0x7E, 0x22, 0xCE, 255}},
	{"this-is-fine.gif", "fire, dog, meme", {0xEF, 0x44, 0x44, 255}, {0xB9, 0x1C, 0x1C, 255}},
	{"whiteboard-plan.jpg", "work, plans", {0x14, 0xB8, 0xA6, 255}, {0x0F, 0x76, 0x6E, 255}},
	{"shipit-squirrel.png", "work, reaction", {0xEA, 0xB3, 0x08, 255}, {0xA1, 0x62, 0x07, 255}},
}

LIBRARY := ui.id_root("library chip")
LIBRARY_MENU := ui.id_root("library menu")

say :: proc(
	c: ^ui.Context,
	str: string,
	role: ui.Text_Role,
	color: draw.Color,
	options := ui.Text_Options{},
	width := ui.Size{},
) -> ^ui.Box {
	b := ui.box(c)
	b.width = width
	ui.box_text(c, b, str, c.theme.text[role], color, options)
	return b
}

ghost :: proc(c: ^ui.Context, key, glyph: string, color: draw.Color, side: f32 = 28) -> ui.Signal {
	b := ui.box(c, ui.id(c, key), {.Clickable, .Focusable})
	s := ui.signal(c, b)
	b.width, b.height = ui.dip(side), ui.dip(side)
	b.ring = .Inside
	b.paint.radii = c.theme.metrics.control_radius
	b.paint.fill = ui.color_mix(ui.color_alpha(c.theme.colors.hover, s.hot_t), c.theme.colors.down, s.down_t)
	ink := ui.color_mix(color, c.theme.colors.text, s.hot_t)
	ui.box_text(c, b, glyph, c.theme.text[.Icon_Small], ink, {align = .Center})
	ui.box_describe(b, .Button, key)
	return s
}

caption_button :: proc(c: ^ui.Context, key, glyph: string, region: ui.Region) -> ui.Signal {
	b := ui.box(c, ui.id(c, key), {.Clickable})
	s := ui.signal(c, b)
	colors := &c.theme.colors
	over := colors.close_hover if region == .Close else colors.hover
	ink := colors.on_close if region == .Close else colors.text
	b.width, b.height = ui.dip(c.theme.metrics.caption_button), ui.fill()
	b.region = region
	b.paint.fill = ui.color_alpha(over, s.hot_t)
	style := c.theme.text[.Icon_Small]
	style.size = 10
	ui.box_text(c, b, glyph, style, ui.color_mix(colors.icon, ink, s.hot_t), {align = .Center})
	ui.box_describe(b, .Button, key)
	return s
}

vertical_rule :: proc(c: ^ui.Context, height: f32) {
	b := ui.box(c)
	b.width, b.height = ui.hairline(c), ui.dip(height)
	b.paint.fill = c.theme.colors.pane_border
}

rule :: proc(c: ^ui.Context) {
	ui.column(c, 0, {width = ui.fill(), pad = ui.pad_xy(4, 5)})
	b := ui.box(c)
	b.width, b.height = ui.fill(), ui.hairline(c)
	b.paint.fill = c.theme.colors.divider
}

icon_square :: proc(c: ^ui.Context, side: f32, picture: Picture, glyph := "") {
	b := ui.box(c)
	b.width, b.height = ui.dip(side), ui.dip(side)
	b.paint = {
		fill  = picture.top,
		fill2 = picture.bottom,
		radii = max(side / 5, 4),
	}
	if glyph != "" do ui.box_text(c, b, glyph, c.theme.text[.Icon_Small], draw.WHITE, {align = .Center})
}

title_bar :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	bar := ui.row(
		c,
		ui.id(c, "title bar"),
		{width = ui.fill(), height = ui.dip(c.theme.metrics.title_bar_height), gap = 2, pad = {10, 0, 0, 0}},
	)
	bar.region = .Caption
	icon_square(c, 16, {top = {0xFF, 0x9A, 0x3D, 255}, bottom = {0xD9, 0x46, 0xEF, 255}})
	ui.spacer(c, ui.dip(4))
	ghost(c, "Menu", GLYPH_MENU, colors.icon)
	ui.spacer(c, ui.dip(2))
	vertical_rule(c, 16)
	ui.spacer(c, ui.dip(2))
	ghost(c, "Quick Pick", GLYPH_EYE, colors.icon_dim)
	ghost(c, "Shortcuts", GLYPH_COMMAND, colors.icon_dim)
	{
		chip := ui.row(c, LIBRARY, {flags = {.Clickable, .Focusable}, gap = 8, pad = ui.pad_xy(8, 0)})
		chip.height = ui.dip(32)
		s := ui.signal(c, chip)
		open := ui.overlay_is_open(c, LIBRARY_MENU)
		chip.ring = .Inside
		chip.paint.radii = c.theme.metrics.pill_radius
		chip.paint.fill = ui.color_alpha(colors.hover, 1 if open else s.hot_t)
		ui.box_describe(chip, .Combo, "Library", "Pictures", {.Expanded} if open else {})
		say(c, GLYPH_DEVICE, .Icon, colors.text)
		{
			ui.column(c)
			say(c, "Pictures", .Strong, colors.text_strong).height = ui.dip(15)
			say(c, "This PC", .Caption, colors.text_muted).height = ui.dip(12)
		}
		if s.clicked do ui.overlay_open(c, LIBRARY_MENU)
	}
	ui.spacer(c, ui.dip(4))
	{
		tab := ui.row(
			c,
			ui.id(c, "tab"),
			{
				flags = {.Clickable},
				width = ui.dip(220),
				height = ui.dip(30),
				gap = 8,
				pad = {10, 0, 6, 0},
				paint = {
					fill = colors.selected,
					stroke = colors.selected_border,
					stroke_width = 1,
					radii = c.theme.metrics.pill_radius,
				},
			},
		)
		if !c.theme.dark do tab.paint.shadows[0] = {{0, 0, 0, 0x18}, 4, {0, 1}, 0}
		ui.box_describe(tab, .Tab, "All images", "", {.Selected})
		icon_square(c, 20, PICTURES[0], GLYPH_PICTURE)
		say(c, "All images", .Body, colors.text, {trim = .Ellipsis}, ui.fill())
		ghost(c, "Tab menu", GLYPH_MORE, colors.icon, 22)
	}
	ghost(c, "Add", GLYPH_ADD, colors.icon)
	ui.spacer(c, ui.fill())
	caption := ui.row(c, 0, {height = ui.fill()})
	caption.align = .Start
	caption_button(c, "Minimize", GLYPH_MINIMIZE, .Minimize)
	caption_button(c, "Maximize", GLYPH_MAXIMIZE, .Maximize)
	caption_button(c, "Close", GLYPH_CLOSE, .Close)
}

pane_paint :: proc(c: ^ui.Context) -> ui.Paint {
	return {
		fill = c.theme.colors.pane,
		stroke = c.theme.colors.pane_border,
		stroke_width = 1,
		radii = c.theme.metrics.pane_radius,
	}
}

pane_header :: proc(c: ^ui.Context, glyph, title: string, actions: []string) {
	colors := &c.theme.colors
	ui.row(c, 0, {width = ui.fill(), height = ui.dip(c.theme.metrics.pane_header), gap = 6, pad = {10, 0, 4, 0}})
	say(c, glyph, .Icon_Small, colors.text)
	say(c, title, .Body, colors.text, {trim = .Ellipsis}, ui.fill())
	for action, i in actions do ghost(c, action, action, colors.icon_dim if i == 0 else colors.icon_off, 24)
}

search_box :: proc(c: ^ui.Context, key, glyph, placeholder: string) {
	colors := &c.theme.colors
	field := ui.row(
		c,
		ui.id(c, key),
		{
			flags = {.Focusable, .Text_Input},
			width = ui.fill(),
			height = ui.dip(28),
			gap = 8,
			pad = ui.pad_xy(8, 0),
			paint = {
				fill = colors.field,
				stroke = colors.field_border,
				stroke_width = 1,
				radii = c.theme.metrics.control_radius,
			},
		},
	)
	field.cursor = .IBeam
	field.ring = .Inside
	ui.signal(c, field)
	ui.box_describe(field, .Text_Field, placeholder)
	say(c, glyph, .Icon_Small, colors.icon)
	say(c, placeholder, .Body, colors.text_muted, {trim = .Ellipsis}, ui.fill())
}

library_pane :: proc(c: ^ui.Context, app: ^Sample) {
	colors := &c.theme.colors
	ui.column(c, ui.id(c, "library"), {width = ui.dip(300), height = ui.fill(), paint = pane_paint(c)})
	pane_header(c, GLYPH_PICTURE, "Library", {GLYPH_ADD, GLYPH_MORE})
	{
		ui.column(c, 0, {width = ui.fill(), pad = {8, 2, 8, 6}})
		search_box(c, "search", GLYPH_SEARCH, "Search images")
	}
	list := ui.column(
		c,
		ui.id(c, "images"),
		{flags = {.Scroll_Y, .Focusable}, width = ui.fill(), height = ui.fill(), gap = 2, pad = {6, 0, 6, 6}},
	)
	list.ring = .Inside
	ui.box_describe(list, .List, "Images")
	for picture, i in PICTURES {
		item := ui.row(
			c,
			ui.id(c, "image", i),
			{
				flags = {.Clickable},
				width = ui.fill(),
				height = ui.dip(52),
				gap = 10,
				pad = ui.pad_xy(6, 0),
				paint = {radii = c.theme.metrics.row_radius},
			},
		)
		s := ui.signal(c, item)
		if s.clicked {
			app.selected = i
			app.row_clicks += 1
		}
		chosen := app.selected == i
		item.paint.fill = ui.color_mix(ui.color_alpha(colors.hover, s.hot_t), colors.down, s.down_t)
		if chosen do item.paint.fill = colors.selected if c.theme.dark else ui.color_alpha(colors.accent, 0.12)
		ui.box_describe(item, .List_Row, picture.name, picture.detail, {.Selected} if chosen else {})
		icon_square(c, 40, picture)
		ui.column(c, 0, {width = ui.fill(), gap = 1})
		say(c, picture.name, .Body, colors.text, {trim = .Ellipsis})
		say(c, picture.detail, .Caption, colors.text_muted, {trim = .Ellipsis})
	}
}

pill :: proc(c: ^ui.Context, title, glyph: string, primary := false) {
	colors := &c.theme.colors
	b := ui.row(
		c,
		ui.id(c, title),
		{
			flags = {.Clickable, .Focusable},
			height = ui.dip(28),
			gap = 7,
			pad = ui.pad_xy(11, 0),
			paint = {stroke_width = 1, radii = 14},
		},
	)
	s := ui.signal(c, b)
	b.ring = .Outside
	ink := colors.text
	rest, hover, down := colors.control, colors.control_hover, colors.control_down
	b.paint.stroke = colors.control_border
	if primary {
		rest, hover, down = colors.accent, colors.accent_hover, colors.accent_down
		ink = colors.on_accent
		b.paint.stroke = {}
	}
	b.paint.fill = ui.color_mix(ui.color_mix(rest, hover, s.hot_t), down, s.down_t)
	ui.box_describe(b, .Button, title)
	say(c, glyph, .Icon_Small, ink)
	say(c, title, .Body, ink)
}

detail_pane :: proc(c: ^ui.Context, app: ^Sample) {
	colors := &c.theme.colors
	picture := PICTURES[app.selected]
	ui.column(c, ui.id(c, "detail"), {width = ui.fill(), height = ui.fill(), paint = pane_paint(c)})
	pane_header(c, GLYPH_PICTURE, picture.name, {GLYPH_EXPAND, GLYPH_CLOSE})
	ui.column(c, 0, {width = ui.fill(), height = ui.fill(), pad = {16, 6, 16, 16}, gap = 14})
	{
		stage := ui.column(c, 0, {width = ui.fill(), height = ui.fill(), align = .Center, justify = .Center})
		stage.paint = {
			fill  = ui.color_alpha(colors.text, 0.04),
			radii = 8,
		}
		art := ui.box(c)
		art.width, art.height = ui.dip(320), ui.dip(200)
		art.paint = {
			fill    = picture.top,
			fill2   = picture.bottom,
			radii   = 10,
			shadows = {{colors.shadow_near, 6, {0, 2}, 0}, {colors.shadow_far, 28, {0, 12}, -4}},
		}
	}
	{
		ui.row(c, ui.id(c, "pills"), {flags = {.Flow}, width = ui.fill(), gap = 8, line_gap = 8})
		pill(c, "Copy", GLYPH_COPY, true)
		pill(c, "cats", GLYPH_TAG)
		pill(c, "reaction", GLYPH_TAG)
		pill(c, "Add Tag", GLYPH_ADD)
		pill(c, "Edit Caption", GLYPH_EDIT)
	}
	note :=
		"A loaf of cat on a warm laptop, seen from above. " +
		"The caption wraps inside its pane and keeps the row under it in place."
	spans := [?]text.Span{{start = 2, end = 13, weight = 600, color = 1}}
	inks := [?]draw.Color{colors.text_muted, colors.text}
	say(c, note, .Body, colors.text_muted, {wrap = .Word, spans = spans[:], colors = inks[:]}, ui.fill())
}

menu_row :: proc(c: ^ui.Context, title: string, glyph := "", hint := "", checked := false) -> bool {
	colors := &c.theme.colors
	item := ui.row(
		c,
		ui.id(c, title),
		{
			flags = {.Clickable, .Focusable, .No_Tab},
			width = ui.fill(),
			height = ui.dip(c.theme.metrics.row_height),
			gap = 10,
			pad = ui.pad_xy(10, 0),
			paint = {radii = c.theme.metrics.row_radius},
		},
	)
	s := ui.signal(c, item)
	if s.hovered && c.mouse_moved do ui.focus(c, item.id)
	lit := s.focused
	item.paint.fill = colors.accent if lit else draw.Color{}
	ink := colors.on_accent if lit else colors.text
	soft := ui.color_alpha(colors.on_accent, 0.75) if lit else colors.text_muted
	mark := say(c, GLYPH_CHECK if checked else glyph, .Icon_Small, ink)
	mark.width = ui.dip(16)
	say(c, title, .Body, ink, {trim = .Ellipsis}, ui.fill())
	if hint != "" do say(c, hint, .Caption, soft)
	ui.box_describe(item, .Menu_Item, title, hint, {.Checked} if checked else {})
	return s.clicked
}

menu_group :: proc(c: ^ui.Context, title, glyph: string) {
	ui.row(c, 0, {height = ui.dip(26), gap = 10, pad = ui.pad_xy(10, 0)})
	mark := say(c, glyph, .Icon_Small, c.theme.colors.text_muted)
	mark.width = ui.dip(16)
	say(c, title, .Body, c.theme.colors.text_muted)
}

library_menu :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	style := ui.Overlay_Style {
		width = ui.dip(272),
		pad = ui.pad_all(c.theme.metrics.popup_pad),
		anchor = ui.anchor_box(LIBRARY, gap = 6),
		enter = ui.ANIM_ENTER,
		exit = ui.ANIM_EXIT,
		enter_scale = 0.98,
		dismiss = {.Escape, .Outside, .Blur},
		paint = {
			fill = colors.popup,
			stroke = colors.popup_border,
			stroke_width = 1,
			radii = c.theme.metrics.popup_radius,
			shadows = {{colors.shadow_near, 8, {0, 2}, 0}, {colors.shadow_far, 32, {0, 12}, 0}},
		},
	}
	menu := ui.overlay_begin(c, LIBRARY_MENU, style)
	if menu == nil do return
	defer ui.overlay_end(c)
	ui.box_describe(menu, .Menu, "Libraries")
	if ui.box_key(c, menu, {key = .Down}) do ui.focus_move(c, menu.id, 1)
	if ui.box_key(c, menu, {key = .Up}) do ui.focus_move(c, menu.id, -1)
	picked := false
	search_box(c, "filter", GLYPH_FILTER, "Filter or create...")
	ui.spacer(c, ui.dip(4))
	menu_group(c, "This PC", GLYPH_DEVICE)
	picked |= menu_row(c, "Pictures", hint = "Ctrl+1", checked = true)
	picked |= menu_row(c, "Work screenshots", hint = "Ctrl+2")
	menu_group(c, "Studio Mac", GLYPH_DEVICE)
	picked |= menu_row(c, "Reactions", hint = "Ctrl+3")
	picked |= menu_row(c, "Archive", hint = "Ctrl+4")
	rule(c)
	picked |= menu_row(c, "New Library", GLYPH_ADD, "Ctrl+Shift+N")
	picked |= menu_row(c, "Settings...", GLYPH_SETTINGS, "Ctrl+,")
	if picked do ui.overlay_close(c, LIBRARY_MENU)
}

sample_view :: proc(c: ^ui.Context, app: ^Sample) {
	ui.column(c, 0, {width = ui.fill(), height = ui.fill()})
	title_bar(c)
	gap := c.theme.metrics.pane_gap
	{
		ui.row(c, 0, {width = ui.fill(), height = ui.fill(), gap = gap, pad = {gap, 2, gap, gap}})
		library_pane(c, app)
		detail_pane(c, app)
	}
	library_menu(c)
	if ui.shortcut(c, input.Key_Combo{key = .Slash}) do ui.focus(c, ui.id_root("search"))
}
