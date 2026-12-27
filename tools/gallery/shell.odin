#+build windows
package gallery

import "core:slice"
import "core:strings"

import "veil:draw"
import "veil:ui"

SHELL_SIZE :: [2]i32{1100, 740}
SHELL_MIN_SIZE :: [2]i32{640, 420}
SIDEBAR_WIDTH :: 224

Shell :: struct {
	page: int,
	bare: bool,
}

shell: Shell

MAX_PREPARATIONS :: 8

preparations: [MAX_PREPARATIONS]proc(r: ^draw.Renderer)

preparation_count: int

page_prepare :: proc "contextless" (prepare: proc(r: ^draw.Renderer)) {
	assert_contextless(preparation_count < MAX_PREPARATIONS, "too many gallery preparations")
	preparations[preparation_count] = prepare
	preparation_count += 1
}

shell_prepare :: proc(h: ^Host) {
	for prepare in preparations[:preparation_count] do prepare(&h.renderer)
}

@(private = "file")
GLYPH_PAGES :: "\uE8A4"
@(private = "file")
GLYPH_MINIMIZE :: "\uE921"
@(private = "file")
GLYPH_MAXIMIZE :: "\uE922"
@(private = "file")
GLYPH_RESTORE :: "\uE923"
@(private = "file")
GLYPH_CLOSE :: "\uE8BB"

@(private = "file")
APPEARANCES := [Appearance]string {
	.Auto  = "Auto",
	.Light = "Light",
	.Dark  = "Dark",
}

@(private = "file")
Zoom :: struct {
	name:  string,
	scale: f32,
}

@(private = "file")
ZOOMS := [?]Zoom{{"Auto", 0}, {"100", 1}, {"150", 1.5}, {"200", 2}}

shell_sort_pages :: proc() {
	slice.sort_by(pages[:page_count], proc(a, b: Page) -> bool {return a.name < b.name})
}

shell_open_page :: proc(name: string) -> bool {
	for page, i in pages[:page_count] {
		if !strings.equal_fold(page.name, name) do continue
		shell.page = i
		return true
	}
	return false
}

shell_view :: proc(h: ^Host) {
	c := &h.c
	if shell.bare {
		pages[shell.page].build(c)
		return
	}
	if ui.column(c, {width = ui.fill(), height = ui.fill()}) {
		title_bar(h)
		gap := c.theme.metrics.pane_gap
		if ui.row(c, {width = ui.fill(), height = ui.fill(), gap = gap, pad = {gap, 2, gap, gap}}) {
			sidebar(h)
			stage := ui.id(c, pages[shell.page].name)
			if ui.column(c, {flags = {.Scroll_X, .Scroll_Y}, width = ui.fill(), height = ui.fill()}, id = stage) {
				pages[shell.page].build(c)
			}
		}
	}
}

@(private = "file")
title_bar :: proc(h: ^Host) {
	c := &h.c
	colors := &c.theme.colors
	height := ui.dip(c.theme.metrics.title_bar_height)
	if ui.row(c, {width = ui.fill(), height = height, gap = 8, pad = {12, 0, 0, 0}}, id = ui.id(c, "title bar")) {
		bar := ui.parent_box(c)
		bar.region = .Caption
		icon := ui.box(c)
		icon.width, icon.height = ui.dip(16), ui.dip(16)
		icon.paint = {
			fill  = {0xFF, 0x9A, 0x3D, 255},
			fill2 = draw.Color{0xD9, 0x46, 0xEF, 255},
			radii = 4,
		}
		shell_text(c, "Gallery", .Strong, colors.text_strong)
		shell_text(c, pages[shell.page].name, .Body, colors.text_muted, ui.fill())
		if ui.row(c, {height = ui.fill()}) {
			maximized := h.window != nil && h.window.maximized
			if caption_button(c, "Minimize", GLYPH_MINIMIZE, .Minimize) do h.action = .Minimize
			if caption_button(c, "Maximize", GLYPH_RESTORE if maximized else GLYPH_MAXIMIZE, .Maximize) do h.action = .Maximize
			if caption_button(c, "Close", GLYPH_CLOSE, .Close) do h.action = .Close
		}
	}
}

@(private = "file")
caption_button :: proc(c: ^ui.Context, name, glyph: string, region: ui.Region) -> bool {
	colors := &c.theme.colors
	b := ui.box(c, ui.id(c, name), {.Clickable})
	s := ui.signal(c, b)
	hover, down, ink := colors.hover, colors.down, colors.text
	if region == .Close do hover, down, ink = colors.close_hover, colors.close_down, colors.on_close
	b.width, b.height = ui.dip(c.theme.metrics.caption_button), ui.fill()
	b.region = region
	b.paint.fill = ui.color_mix(ui.color_alpha(hover, s.hot_t), down, s.down_t)
	style := c.theme.text[.Icon_Small]
	style.size = 10
	ui.box_text(c, b, glyph, style, ui.color_mix(colors.icon, ink, s.hot_t), {align = .Center})
	ui.box_describe(b, .Button, name)
	return s.clicked
}

@(private = "file")
sidebar :: proc(h: ^Host) {
	c := &h.c
	colors := &c.theme.colors
	pane := ui.Paint {
		fill         = colors.pane,
		stroke       = colors.pane_border,
		stroke_width = 1,
		radii        = c.theme.metrics.pane_radius,
	}
	if ui.column(c, {width = ui.dip(SIDEBAR_WIDTH), height = ui.fill(), paint = pane}, id = ui.id(c, "sidebar")) {
		if ui.row(
			c,
			{width = ui.fill(), height = ui.dip(c.theme.metrics.pane_header), gap = 8, pad = {10, 0, 10, 0}},
		) {
			shell_text(c, GLYPH_PAGES, .Icon_Small, colors.icon)
			shell_text(c, "Pages", .Body, colors.text)
		}
		page_list(h)
		rule := ui.box(c)
		rule.width, rule.height = ui.fill(), ui.hairline(c)
		rule.paint.fill = colors.divider
		if ui.column(c, {width = ui.fill(), pad = ui.pad_all(10), gap = 6}) {
			if setting(c, "Theme") {
				for name, appearance in APPEARANCES {
					if !segment(c, "Theme", name, h.appearance == appearance) do continue
					h.appearance = appearance
					h.dirty = true
				}
			}
			if setting(c, "Scale") {
				for zoom in ZOOMS {
					if !segment(c, "Scale", zoom.name, h.zoom == zoom.scale) do continue
					h.zoom = zoom.scale
					h.dirty = true
				}
			}
		}
	}
}

@(private = "file")
page_list :: proc(h: ^Host) {
	c := &h.c
	colors := &c.theme.colors
	style := ui.Stack_Style {
		flags  = {.Scroll_Y},
		width  = ui.fill(),
		height = ui.fill(),
		pad    = {6, 2, 6, 6},
		gap    = 2,
	}
	if ui.column(c, style, id = ui.id(c, "pages")) {
		list := ui.parent_box(c)
		ui.box_describe(list, .List, "Pages")
		if ui.box_key(c, list, {key = .Down}) do ui.focus_move(c, list.id, 1)
		if ui.box_key(c, list, {key = .Up}) do ui.focus_move(c, list.id, -1)
		for page, i in pages[:page_count] {
			row := ui.box(c, ui.id(c, page.name), {.Clickable, .Focusable})
			s := ui.signal(c, row)
			chosen := shell.page == i
			if !chosen && (s.clicked || (s.focus_gained && s.focus_visible)) {
				shell.page = i
				h.dirty = true
			}
			row.width, row.height = ui.fill(), ui.dip(c.theme.metrics.row_height)
			row.pad = ui.pad_xy(10, 0)
			row.ring = .Inside
			row.paint.radii = c.theme.metrics.row_radius
			row.paint.fill = ui.color_mix(ui.color_alpha(colors.hover, s.hot_t), colors.down, s.down_t)
			if chosen do row.paint.fill = colors.selected if c.theme.dark else ui.color_alpha(colors.accent, 0.12)
			ui.box_text(c, row, page.name, c.theme.text[.Body], colors.text, {trim = .Ellipsis})
			ui.box_describe(row, .List_Row, page.name, "", {.Selected} if chosen else {})
		}
	}
}

@(private = "file", deferred_in = setting_end, require_results)
setting :: proc(c: ^ui.Context, name: string) -> bool {
	b := ui.stack_box(c, ui.id(c, name), .Row, {width = ui.fill(), height = ui.dip(26), gap = 2})
	ui.push(c, b)
	ui.box_describe(b, .Group, name)
	shell_text(c, name, .Body, c.theme.colors.text_muted, ui.fill())
	return true
}

@(private = "file")
setting_end :: proc(c: ^ui.Context, _: string) {
	ui.pop(ui.parent_box(c))
}

@(private = "file")
segment :: proc(c: ^ui.Context, group, name: string, chosen: bool) -> bool {
	colors := &c.theme.colors
	b := ui.box(c, ui.id(c, name), {.Clickable, .Focusable})
	s := ui.signal(c, b)
	b.width, b.height = ui.dip(38), ui.dip(24)
	b.ring = .Inside
	b.paint.radii = c.theme.metrics.control_radius
	b.paint.fill = ui.color_mix(ui.color_alpha(colors.hover, s.hot_t), colors.down, s.down_t)
	if chosen do b.paint.fill = colors.accent
	ink := colors.on_accent if chosen else colors.text
	ui.box_text(c, b, name, c.theme.text[.Body], ink, {align = .Center})
	ui.box_describe(b, .Tab, strings.concatenate({group, " ", name}, c.allocator), "", {.Selected} if chosen else {})
	return s.clicked
}

@(private)
shell_text :: proc(c: ^ui.Context, str: string, role: ui.Text_Role, color: draw.Color, width := ui.Size{}) -> ^ui.Box {
	b := ui.box(c)
	b.width = width
	ui.box_text(c, b, str, c.theme.text[role], color, {trim = .Ellipsis if width.kind == .Fill else .None})
	return b
}
