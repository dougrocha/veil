package gallery

import "core:fmt"

import "veil:draw"
import "veil:ui"

@(private = "file")
GLYPH_PICTURE :: "\uE8B9"

@(private = "file")
GLYPH_GRID :: "\uE80A"

@(private = "file")
GLYPH_LIST :: "\uE8FD"

@(private = "file")
GLYPH_TEXT :: "\uE8A4"

@(private = "file")
GLYPH_CHECK :: "\uE73E"

@(private = "file")
LIBRARY_COUNT :: 10_000

@(private = "file")
GRID_COUNT :: 240

@(private = "file")
Containers :: struct {
	sidebar:  f32,
	upper:    f32,
	row:      int,
	cell:     int,
	choice:   int,
	last:     string,
	last_buf: [96]u8,
}

@(private = "file")
state := Containers {
	sidebar = 280,
	upper   = 330,
	row     = 2,
	cell    = 6,
	choice  = 1,
}

@(private = "file")
NAMES := [?]string {
	"cat-loaf.gif",
	"deploy-friday.png",
	"Screenshot 2026-12-18 at 14.02.png",
	"mind-blown.webp",
	"this-is-fine.gif",
	"whiteboard-plan.jpg",
	"shipit-squirrel.png",
}

@(private = "file")
DETAILS := [?]string {
	"cats, reaction",
	"work",
	"no tags",
	"reaction, wow",
	"fire, dog, meme",
	"work, plans",
	"work, reaction",
}

@(private = "file")
TINTS := [?][2]draw.Color {
	{{0xF9, 0x73, 0x16, 255}, {0xEA, 0x58, 0x0C, 255}},
	{{0x3B, 0x82, 0xF6, 255}, {0x1D, 0x4E, 0xD8, 255}},
	{{0x22, 0xC5, 0x5E, 255}, {0x15, 0x80, 0x3D, 255}},
	{{0xA8, 0x55, 0xF7, 255}, {0x7E, 0x22, 0xCE, 255}},
	{{0xEF, 0x44, 0x44, 255}, {0xB9, 0x1C, 0x1C, 255}},
	{{0x14, 0xB8, 0xA6, 255}, {0x0F, 0x76, 0x6E, 255}},
	{{0xEA, 0xB3, 0x08, 255}, {0xA1, 0x62, 0x07, 255}},
}

@(private = "file")
LIBRARIES := [?]string {
	"Pictures",
	"Work screenshots",
	"Reactions",
	"Archive",
	"Design references",
	"Receipts",
	"Travel 2026",
	"Wallpapers",
	"Whiteboards",
	"Old phone",
}

@(init, private = "file")
register :: proc "contextless" () {
	page_add("Containers", containers_page)
}

@(private = "file")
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

@(private = "file")
pane_dress :: proc(c: ^ui.Context, pane: ^ui.Box, glyph, title, detail: string) {
	pane.paint = {
		fill         = c.theme.colors.pane,
		stroke       = c.theme.colors.pane_border,
		stroke_width = 1,
		radii        = c.theme.metrics.pane_radius,
	}
	colors := &c.theme.colors
	if ui.row(c, {width = ui.fill(), height = ui.dip(c.theme.metrics.pane_header), gap = 6, pad = {10, 0, 10, 0}}) {
		say(c, glyph, .Icon_Small, colors.text)
		say(c, title, .Body, colors.text, {trim = .Ellipsis}, ui.fill())
		say(c, detail, .Caption, colors.text_muted)
	}
}

@(private = "file")
picture :: proc(c: ^ui.Context, index: int, width, height: ui.Size, radius: f32) -> ^ui.Box {
	b := ui.box(c)
	b.width, b.height = width, height
	tint := TINTS[index % len(TINTS)]
	b.paint = {
		fill  = tint[0],
		fill2 = tint[1],
		radii = radius,
	}
	return b
}

@(private = "file")
note :: proc(what: string, index: int) {
	state.last = fmt.bprintf(state.last_buf[:], "%s %d", what, index + 1)
}

@(private = "file")
note_result :: proc(result: ui.List_Result, chosen: ^int) {
	if i, ok := result.select.?; ok do chosen^ = i
	if i, ok := result.activate.?; ok do note("Opened", i)
	if i, ok := result.drag.?; ok do note("Dragging", i)
	if menu, ok := result.context_menu.?; ok do note("Menu for", menu.index.? or_else -1)
}

@(private = "file")
library_list :: proc(c: ^ui.Context) {
	l := ui.list_begin(
		c,
		ui.id_root("containers list"),
		"Library",
		{count = LIBRARY_COUNT, selected = state.row},
		{
			width = ui.fill(),
			height = ui.fill(),
			row_height = 52,
			gap = 2,
			pad = {6, 0, 6, 6},
			draggable = true,
			paint = {radii = c.theme.metrics.pane_radius},
		},
	)
	for i in l.first ..= l.last {
		if ui.list_row(&l, i) {
			item := l.item
			item.box.gap = 10
			item.box.pad = ui.pad_xy(6, 0)
			name := NAMES[i % len(NAMES)]
			item.box.name = name
			picture(c, i, ui.dip(40), ui.dip(40), 8)
			if ui.column(c, {width = ui.fill(), gap = 1}) {
				say(c, name, .Body, item.ink, {trim = .Ellipsis})
				say(c, DETAILS[i % len(DETAILS)], .Caption, item.soft, {trim = .Ellipsis})
			}
		}
	}
	note_result(ui.list_end(&l), &state.row)
}

@(private = "file")
picture_grid :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	g := ui.grid_begin(
		c,
		ui.id_root("containers grid"),
		"Pictures",
		{count = GRID_COUNT, selected = state.cell},
		{
			width = ui.fill(),
			height = ui.fill(),
			cell_width = 104,
			cell_aspect = 1,
			cell_height = 24,
			gap = {10, 10},
			pad = {12, 4, 14, 12},
			look = .None,
			bar = .Always,
			paint = {radii = c.theme.metrics.pane_radius},
		},
	)
	for i in g.first ..= g.last {
		if ui.grid_cell(&g, i) {
			cell := g.item
			cell.box.gap = 8
			cell.box.name = NAMES[i % len(NAMES)]
			art := picture(c, i, ui.fill(), ui.fill(), 10)
			art.paint.stroke = colors.accent if cell.selected else ui.color_alpha(colors.text, 0.08 + 0.3 * cell.hot_t)
			art.paint.stroke_width = 2 if cell.selected else 1
			label := say(
				c,
				NAMES[i % len(NAMES)],
				.Caption,
				colors.accent_text if cell.selected else ui.color_mix(colors.text_muted, colors.text, cell.hot_t),
				{trim = .Ellipsis, align = .Center},
				ui.fill(),
			)
			label.height = ui.dip(16)
		}
	}
	note_result(ui.grid_end(&g), &state.cell)
}

@(private = "file")
library_picker :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	if ui.column(
		c,
		{
			width = ui.dip(250),
			height = ui.fill(),
			paint = {
				fill = colors.popup,
				stroke = colors.popup_border,
				stroke_width = 1,
				radii = c.theme.metrics.popup_radius,
				shadows = {{colors.shadow_near, 8, {0, 2}, 0}, {colors.shadow_far, 24, {0, 8}, -4}},
			},
		},
	) {
		l := ui.list_begin(
			c,
			ui.id_root("containers picker"),
			"Libraries",
			{count = len(LIBRARIES), selected = state.choice},
			{
				width = ui.fill(),
				height = ui.fill(),
				pad = ui.pad_all(c.theme.metrics.popup_pad),
				look = .Accent,
				paint = {radii = c.theme.metrics.popup_radius},
			},
		)
		for i in l.first ..= l.last {
			if ui.list_row(&l, i) {
				item := l.item
				item.box.gap = 10
				item.box.pad = ui.pad_xy(10, 0)
				item.box.name = LIBRARIES[i]
				mark := say(c, GLYPH_CHECK if i == 0 else "", .Icon_Small, item.ink)
				mark.width = ui.dip(16)
				say(c, LIBRARIES[i], .Body, item.ink, {trim = .Ellipsis}, ui.fill())
				if i < 9 do say(c, fmt.tprintf("Ctrl+%d", i + 1), .Caption, item.soft)
			}
		}
		note_result(ui.list_end(&l), &state.choice)
	}
}

@(private = "file")
wide_table :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	if ui.column(c, {width = ui.fill(), height = ui.fill()}, id = "table pane") {
		pane := ui.parent_box(c)
		pane_dress(c, pane, GLYPH_TEXT, "Both directions", state.last if state.last != "" else "Nothing yet")
		if ui.scroll_area(
			c,
			ui.id_root("containers table"),
			{
				axes = .Both,
				bar = .Always,
				gutter = true,
				flags = {.Focusable},
				width = ui.fill(),
				height = ui.fill(),
				pad = {10, 4, 0, 0},
				paint = {radii = c.theme.metrics.pane_radius},
			},
		) {
			for i in 0 ..< 24 {
				if ui.row(c, {height = ui.dip(24), gap = 24}) {
					say(c, fmt.tprintf("%02d", i + 1), .Caption, colors.text_faint, width = ui.dip(16))
					say(c, NAMES[i % len(NAMES)], .Body, colors.text, width = ui.dip(210))
					say(c, DETAILS[i % len(DETAILS)], .Body, colors.text_muted, width = ui.dip(130))
					say(c, "Added on 18 December 2026 from this PC", .Body, colors.text_muted)
				}
			}
		}
	}
}

@(private = "file")
containers_page :: proc(c: ^ui.Context) {
	gap := c.theme.metrics.pane_gap
	if ui.column(c, {width = ui.fill(), height = ui.fill(), pad = ui.pad_all(gap)}, id = "containers") {
		sides := ui.split_begin(
			c,
			ui.id_root("containers sides"),
			&state.sidebar,
			{width = ui.fill(), height = ui.fill(), min_first = 220, max_first = 420, min_second = 440, reset = 280},
		)
		if ui.split_first(&sides) {
			pane := ui.parent_box(c)
			first, last := ui.list_visible(c, ui.id_root("containers list"))
			shown := fmt.tprintf("%d to %d of %d", first + 1, last + 1, LIBRARY_COUNT)
			pane_dress(c, pane, GLYPH_LIST, "Library", shown)
			library_list(c)
		}
		if ui.split_second(&sides) {
			halves := ui.split_begin(
				c,
				ui.id_root("containers halves"),
				&state.upper,
				{width = ui.fill(), height = ui.fill(), stacked = true, min_first = 180, min_second = 160, reset = 330},
			)
			if ui.split_first(&halves) {
				pane := ui.parent_box(c)
				pane_dress(c, pane, GLYPH_GRID, "Pictures", fmt.tprintf("%d pictures", GRID_COUNT))
				picture_grid(c)
			}
			if ui.split_second(&halves) {
				if ui.row(c, {width = ui.fill(), height = ui.fill(), gap = gap}) {
					library_picker(c)
					wide_table(c)
				}
			}
			ui.split_end(&halves)
		}
		ui.split_end(&sides)
	}
}
