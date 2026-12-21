package gallery

import "base:runtime"

import "veil:draw"
import "veil:text"
import "veil:ui"

@(private = "file")
GLYPH_DEVICE :: "\uE7F4"

@(private = "file")
GLYPH_PHONE :: "\uE8EA"

@(private = "file")
GLYPH_ADD :: "\uE710"

@(private = "file")
GLYPH_SETTINGS :: "\uE713"

@(private = "file")
GLYPH_COPY :: "\uE8C8"

@(private = "file")
GLYPH_EDIT :: "\uE70F"

@(private = "file")
GLYPH_TAG :: "\uE8EC"

@(private = "file")
GLYPH_SCAN :: "\uE8FE"

@(private = "file")
GLYPH_SEND :: "\uE72D"

@(private = "file")
GLYPH_DELETE :: "\uE74D"

@(private = "file")
Page_State :: struct {
	seen:     bool,
	library:  int,
	captions: bool,
	last:     string,
}

@(private = "file")
filter: text.Edit

@(private = "file")
PICKER := ui.id_root("overlays picker")

@(private = "file")
ACTIONS := ui.id_root("overlays actions")

@(private = "file")
SEND := ui.id_root("overlays send")

@(private = "file")
TEXT := ui.id_root("overlays text")

@(private = "file")
MODAL := ui.id_root("overlays modal")

@(private = "file")
REMOVE := ui.id_root("overlays remove")

@(private = "file")
REPLACE := ui.id_root("overlays replace")

@(private = "file", init)
register :: proc "contextless" () {
	page_add("Overlays", overlays_page)
	page_add("Overlays: modal", modal_page)
	page_add("Overlays: confirm", confirm_page)
}

@(private = "file")
overlays_page :: proc(c: ^ui.Context) {
	state := ui.data(c, ui.id_root("overlays page"), Page_State)
	area := page_surface(c, "overlays area", state)
	first := !state.seen
	state.seen = true
	if first {
		if filter.buf.allocator.procedure == nil do text.edit_init(&filter, allocator = runtime.heap_allocator())
		ui.overlay_open(c, TEXT)
		ui.overlay_open(c, PICKER)
		ui.menu_open(c, ACTIONS, ui.anchor_box(ui.id_root("overlays menu opener"), gap = 6))
	}
	if point, asked := area.context_at.?; asked do ui.menu_open(c, ACTIONS, ui.anchor_point(point))
	library_picker(c, state)
	actions_menu(c, state, first)
	text_popover(c)
	remove_dialog(c, state)
}

@(private = "file")
modal_page :: proc(c: ^ui.Context) {
	state := ui.data(c, ui.id_root("overlays modal page"), Page_State)
	page_surface(c, "overlays modal area", state)
	if !state.seen do ui.overlay_open(c, MODAL)
	state.seen = true
	settings_modal(c, state)
	remove_dialog(c, state)
}

@(private = "file")
confirm_page :: proc(c: ^ui.Context) {
	state := ui.data(c, ui.id_root("overlays confirm page"), Page_State)
	page_surface(c, "overlays confirm area", state)
	if !state.seen do ui.overlay_open(c, REMOVE)
	state.seen = true
	remove_dialog(c, state)
	question := ui.Confirm {
		title   = "Replace your text?",
		message = "Scanning again replaces the text you typed for this image.",
		confirm = "Replace",
		cancel  = "Cancel",
	}
	if answer := ui.confirm(c, REPLACE, question); answer != .None do state.last = "Answered"
}

@(private = "file")
page_surface :: proc(c: ^ui.Context, key: string, state: ^Page_State) -> ui.Signal {
	area := ui.column(
		c,
		ui.id_root(key),
		{flags = {.Context_Menu}, width = ui.fill(), height = ui.fill(), pad = ui.pad_all(16), gap = 12},
	)
	s := ui.signal(c, area)
	{
		ui.row(c, 0, {width = ui.fill(), gap = 8})
		if opener(c, "overlays picker opener", "Library", PICKER) do ui.overlay_open(c, PICKER)
		ui.spacer(c, ui.dip(196))
		if opener(c, "overlays menu opener", "Actions", ACTIONS) {
			ui.menu_open(c, ACTIONS, ui.anchor_box(ui.id_root("overlays menu opener"), gap = 6))
		}
		ui.spacer(c, ui.dip(100))
		if opener(c, "overlays modal opener", "Settings", MODAL) do ui.overlay_open(c, MODAL)
		if opener(c, "overlays remove opener", "Delete", REMOVE) do ui.overlay_open(c, REMOVE)
		if opener(c, "overlays replace opener", "Scan again", REPLACE) do ui.overlay_open(c, REPLACE)
		ui.spacer(c, ui.fill())
		if opener(c, "overlays text opener", "Text", TEXT) do ui.overlay_open(c, TEXT)
	}
	line(c, "Right-click anywhere for the same menu.", .Body, c.theme.colors.text_muted)
	if state.last != "" do line(c, state.last, .Body, c.theme.colors.text)
	return s
}

@(private = "file")
line :: proc(
	c: ^ui.Context,
	str: string,
	role: ui.Text_Role,
	color: draw.Color,
	options := ui.Text_Options{},
	width := ui.Size{},
) {
	b := ui.box(c)
	b.width = width
	ui.box_text(c, b, str, c.theme.text[role], color, options)
}

@(private = "file")
opener :: proc(c: ^ui.Context, key, title: string, popup: ui.Id) -> bool {
	colors := &c.theme.colors
	b := ui.box(c, ui.id_root(key), {.Clickable, .Focusable})
	s := ui.signal(c, b)
	open := ui.overlay_is_open(c, popup)
	b.height = ui.dip(c.theme.metrics.control_height)
	b.pad = ui.pad_xy(12, 0)
	b.ring = .Outside
	b.paint = {
		fill         = ui.color_mix(colors.control, colors.control_hover, 1 if open else s.hot_t),
		stroke       = colors.control_border,
		stroke_width = 1,
		radii        = c.theme.metrics.control_radius,
	}
	ui.box_text(c, b, title, c.theme.text[.Body], colors.text)
	ui.box_describe(b, .Button, title, "", {.Expanded} if open else {})
	return s.clicked
}

@(private = "file")
library_picker :: proc(c: ^ui.Context, state: ^Page_State) {
	Library :: struct {
		name:  string,
		combo: ui.Menu_Item,
	}
	LOCAL := [?]Library {
		{"Pictures", {combo = {.N1, {.Ctrl}}}},
		{"Work screenshots", {combo = {.N2, {.Ctrl}}}},
		{"Wallpapers", {combo = {.N3, {.Ctrl}}}},
	}
	STUDIO := [?]Library{{"Reactions", {combo = {.N4, {.Ctrl}}}}, {"Archive", {combo = {.N5, {.Ctrl}}}}}
	PHONE := [?]Library{{"Camera roll", {combo = {.N6, {.Ctrl}}}}, {"A library with a name too long for its row", {}}}

	anchor := ui.anchor_box(ui.id_root("overlays picker opener"), gap = 6)
	if !ui.picker_begin(c, PICKER, anchor, &filter, "Filter or create...") do return
	index := 0
	list :: proc(c: ^ui.Context, state: ^Page_State, index: ^int, libraries: []Library) {
		for library in libraries {
			item := library.combo
			item.checked = state.library == index^
			if ui.picker_row(c, library.name, item) do state.library = index^
			index^ += 1
		}
	}
	ui.picker_group(c, "This PC", GLYPH_DEVICE)
	list(c, state, &index, LOCAL[:])
	ui.picker_group(c, "Studio Mac", GLYPH_DEVICE)
	list(c, state, &index, STUDIO[:])
	ui.picker_group(c, "Phone", GLYPH_PHONE)
	list(c, state, &index, PHONE[:])
	ui.picker_footer(c)
	if ui.picker_row(c, "New Library", {glyph = GLYPH_ADD, combo = {.N, {.Ctrl, .Shift}}}) do state.last = "New Library"
	ui.menu_separator(c)
	if ui.picker_row(c, "Settings...", {glyph = GLYPH_SETTINGS, combo = {.Comma, {.Ctrl}}}) do ui.overlay_open(c, MODAL)
	ui.picker_end(c)
}

@(private = "file")
actions_menu :: proc(c: ^ui.Context, state: ^Page_State, first: bool) {
	if !ui.menu_begin(c, ACTIONS, "Image actions") do return
	if ui.menu_item(c, "Copy", {glyph = GLYPH_COPY, combo = {.C, {.Ctrl}}}) do state.last = "Copy"
	ui.menu_separator(c)
	if ui.menu_item(c, "Rename", {glyph = GLYPH_EDIT, combo = {.F2, {}}}) do state.last = "Rename"
	if ui.menu_item(c, "Add Tag", {glyph = GLYPH_TAG, combo = {.T, {.Ctrl}}}) do state.last = "Add Tag"
	if ui.menu_item(c, "Scan for Text", {glyph = GLYPH_SCAN, disabled = true}) do state.last = "Scan for Text"
	if first do ui.overlay_open(c, ui.submenu_id(SEND))
	if ui.submenu_begin(c, "Send to Device", {id = SEND, glyph = GLYPH_SEND}) {
		ui.menu_group(c, "Online", GLYPH_DEVICE)
		if ui.menu_item(c, "Studio Mac") do state.last = "Sent to Studio Mac"
		if ui.menu_item(c, "Phone") do state.last = "Sent to Phone"
		ui.menu_group(c, "Offline")
		ui.menu_item(c, "Laptop", {disabled = true})
		ui.submenu_end(c)
	}
	ui.menu_separator(c)
	ui.menu_group(c, "View")
	if ui.menu_item(c, "Show Captions", {checked = state.captions}) do state.captions = !state.captions
	ui.menu_separator(c)
	if ui.menu_item(c, "Delete...", {glyph = GLYPH_DELETE, combo = {.Delete, {}}, destructive = true}) {
		ui.overlay_open(c, REMOVE)
	}
	ui.menu_end(c)
}

@(private = "file")
text_popover :: proc(c: ^ui.Context) {
	anchor := ui.anchor_box(ui.id_root("overlays text opener"), .Below, .End, gap = 6)
	if !ui.popover_begin(c, TEXT, anchor, "Text in this image", {width = ui.fill(max = 260), gap = 6}) do return
	colors := &c.theme.colors
	line(c, "Text in this image", .Strong, colors.text_strong)
	line(
		c,
		"SHIP IT\nfriday 16:55, what could go wrong. The deploy went out and nobody looked at the graphs.",
		.Body,
		colors.text,
		{wrap = .Word},
		ui.fill(),
	)
	line(c, "Scanned on Studio Mac", .Caption, colors.text_muted)
	ui.popover_end(c)
}

@(private = "file")
settings_modal :: proc(c: ^ui.Context, state: ^Page_State) {
	if !ui.modal_begin(c, MODAL, "Settings", {width = ui.fill(max = 560)}) do return
	colors := &c.theme.colors
	ROWS := [?][2]string {
		{"Library folder", "C:\\Users\\kura\\Pictures"},
		{"Theme", "Auto"},
		{"Show tray icon", "On"},
		{"Restore window position", "On"},
	}
	for entry, i in ROWS {
		if i > 0 {
			rule := ui.box(c)
			rule.width, rule.height = ui.fill(), ui.hairline(c)
			rule.paint.fill = colors.divider
		}
		ui.row(c, 0, {width = ui.fill(), height = ui.dip(40)})
		line(c, entry[0], .Body, colors.text, {trim = .Ellipsis}, ui.fill())
		line(c, entry[1], .Body, colors.text_muted)
	}
	ui.modal_footer(c)
	if opener(c, "overlays erase", "Delete library", REMOVE) do ui.overlay_open(c, REMOVE)
	if opener(c, "overlays done", "Done", 0) do ui.overlay_close(c, MODAL)
	ui.modal_end(c)
}

@(private = "file")
remove_dialog :: proc(c: ^ui.Context, state: ^Page_State) {
	question := ui.Confirm {
		title       = "Delete \u201Ccat-loaf.gif\u201D?",
		message     = "This removes the image and its tags from your library. This can't be undone.",
		confirm     = "Delete",
		cancel      = "Cancel",
		destructive = true,
	}
	#partial switch ui.confirm(c, REMOVE, question) {
	case .Confirm:
		state.last = "Deleted"
	case .Cancel:
		state.last = "Kept"
	}
}
