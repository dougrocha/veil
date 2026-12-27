package gallery

import "veil:draw"
import "veil:input"
import "veil:ui"

BASIC_IMAGE_WIDTH :: 256

BASIC_IMAGE_HEIGHT :: 160

basic_image: draw.Texture

basic_image_ready: bool

@(private = "file")
SAVE_SECONDS :: 1.2

@(private = "file")
PLAY_OPTIONS := [?]string{"Always", "When Selected", "Never"}

@(private = "file")
Basic :: struct {
	tab:        int,
	play:       int,
	hide, tray: bool,
	animate:    bool,
	square:     bool,
	box:        bool,
	upload:     f32,
	cats, dogs: bool,
}

@(private = "file")
state := Basic {
	hide   = true,
	square = true,
	box    = true,
	upload = 0.62,
	cats   = true,
	dogs   = true,
}

@(init, private = "file")
basic_register :: proc "contextless" () {
	page_add("Basic", basic_page)
	page_prepare(basic_prepare)
}

@(private = "file")
basic_prepare :: proc(r: ^draw.Renderer) {
	texture, ok := draw.texture_create(r, {BASIC_IMAGE_WIDTH, BASIC_IMAGE_HEIGHT, 1})
	if !ok do return
	draw.texture_write(
		r,
		texture,
		{
		data = basic_image_pixels(),
		width = BASIC_IMAGE_WIDTH,
		height = BASIC_IMAGE_HEIGHT,
		release = proc(data: []u8) {delete(data)},
	},
)
	basic_image, basic_image_ready = texture, true
}

basic_image_pixels :: proc(allocator := context.allocator) -> []u8 {
	pixels := make([]u8, BASIC_IMAGE_WIDTH * BASIC_IMAGE_HEIGHT * 4, allocator)
	for y in 0 ..< BASIC_IMAGE_HEIGHT {
		for x in 0 ..< BASIC_IMAGE_WIDTH {
			u, v := f32(x) / BASIC_IMAGE_WIDTH, f32(y) / BASIC_IMAGE_HEIGHT
			sky := ui.color_mix({0xFF, 0x9A, 0x3D, 255}, {0x7E, 0x3A, 0xF2, 255}, v)
			dx, dy := f32(x) - 176, f32(y) - 62
			if dx * dx + dy * dy < 26 * 26 do sky = {0xFF, 0xE9, 0xB8, 255}
			ridge := 0.62 + 0.22 * abs(u * 3 - 1.2 - f32(int(u * 3 - 0.2)))
			if v > ridge do sky = ui.color_mix({0x2B, 0x1B, 0x55, 255}, {0x12, 0x0C, 0x2B, 255}, v)
			copy(pixels[(y * BASIC_IMAGE_WIDTH + x) * 4:], sky[:])
		}
	}
	return pixels
}

@(private = "file")
basic_page :: proc(c: ^ui.Context) {
	gap := c.theme.metrics.pane_gap
	if ui.column(
		c,
		{flags = {.Scroll_Y}, width = ui.fill(), height = ui.fill(), gap = gap, pad = ui.pad_all(gap)},
		id = ui.id(c, "basic"),
	) {
		scroll := ui.parent_box(c)
		scroll.paint.fill = c.theme.colors.window
		title_strip(c)
		if ui.row(c, {width = ui.fill(), gap = gap, align = .Start}) {
			if ui.column(c, {width = ui.fill(), gap = gap}) {
				buttons_pane(c)
				pills_pane(c)
				settings_pane(c)
				styles_pane(c)
			}
			if ui.column(c, {width = ui.fill(), gap = gap}) {
				text_pane(c)
				progress_pane(c)
				images_pane(c)
				icons_pane(c)
			}
		}
	}
}

@(private = "file")
title_strip :: proc(c: ^ui.Context) {
	if ui.row(c, {width = ui.fill(), height = ui.dip(34), gap = 4, pad = ui.pad_xy(6, 0)}, id = ui.id(c, "tabs")) {
		ui.icon_button(c, ui.id(c, "menu"), ui.ICON_MENU, "Menu")
		ui.separator(c)
		ui.icon_button(
			c,
			ui.id(c, "eye"),
			"\uE890",
			"Quick Pick",
			combo = input.Key_Combo{.K, {.Ctrl, .Alt}},
			dim = true,
		)
		Tab :: struct {
			title, glyph: string,
			tile:         draw.Color,
			action:       ui.Tab_Action,
			unread:       bool,
		}
		tabs := [?]Tab {
			{"All images", ui.ICON_PICTURE, {0xF0, 0x6A, 0x2C, 255}, .Menu, false},
			{"cats", ui.ICON_TAG, {0x3B, 0x82, 0xF6, 255}, .Close, true},
			{"Screenshots from a very long week", ui.ICON_DEVICE, {}, .Close, false},
		}
		for tab, i in tabs {
			if i > 1 && state.tab != i && state.tab != i - 1 do ui.separator(c)
			s := ui.tab_pill(
				c,
				ui.id(c, "tab", i),
				tab.title,
				tab.glyph,
				tab.tile,
				state.tab == i,
				tab.action,
				tab.unread,
				ui.dip(180),
			)
			if s.clicked do state.tab = i
		}
		ui.icon_button(c, ui.id(c, "add"), ui.ICON_ADD, "New Tab", combo = input.Key_Combo{.T, {.Ctrl}})
	}
}

@(private = "file", deferred_in = pane_end, require_results)
pane :: proc(c: ^ui.Context, title: string, glyph: string) -> bool {
	m := &c.theme.metrics
	style := ui.Stack_Style {
		width = ui.fill(),
		gap = 12,
		pad = {12, 0, 12, 12},
		paint = {
			fill = c.theme.colors.pane,
			stroke = c.theme.colors.pane_border,
			stroke_width = 1,
			radii = m.pane_radius,
		},
	}
	b := ui.stack_box(c, ui.id(c, title), .Column, style)
	ui.push(c, b)
	if ui.row(c, {width = ui.fill(), height = ui.dip(m.pane_header), gap = 6}) {
		ui.icon(c, glyph, 12)
		ui.label(c, title, width = ui.fill())
		ui.icon_button(c, ui.id(c, "more"), ui.ICON_MORE, "More", size = 22, dim = true)
	}
	return true
}

@(private = "file")
pane_end :: proc(c: ^ui.Context, _: string, _: string) {
	ui.pop(ui.parent_box(c))
}

@(private = "file", deferred_in = line_end, require_results)
line :: proc(c: ^ui.Context, key: string, gap: f32 = 8) -> bool {
	b := ui.stack_box(c, ui.id(c, key), .Row, {flags = {.Flow}, width = ui.fill(), gap = gap, line_gap = 8})
	ui.push(c, b)
	return true
}

@(private = "file")
line_end :: proc(c: ^ui.Context, _: string, _: f32) {
	ui.pop(ui.parent_box(c))
}

@(private = "file")
buttons_pane :: proc(c: ^ui.Context) {
	if pane(c, "Buttons", ui.ICON_EXPAND) {
		if line(c, "enabled") {
			save := ui.id(c, "save")
			_, saving := ui.timeline(c, save)
			if ui.button(c, save, "Save", .Primary, busy = saving).clicked do ui.timeline_start(c, save, SAVE_SECONDS)
			ui.button(c, ui.id(c, "change"), "Change…", glyph = ui.ICON_FOLDER)
			ui.button(c, ui.id(c, "cancel"), "Cancel", .Ghost)
			ui.button(c, ui.id(c, "delete"), "Delete", .Destructive, ui.ICON_DELETE)
		}
		if line(c, "disabled") {
			ui.button(c, ui.id(c, "save"), "Save", .Primary, disabled = true)
			ui.button(c, ui.id(c, "change"), "Change…", glyph = ui.ICON_FOLDER, disabled = true)
			ui.button(c, ui.id(c, "cancel"), "Cancel", .Ghost, disabled = true)
			ui.button(c, ui.id(c, "delete"), "Delete", .Destructive, ui.ICON_DELETE, disabled = true)
		}
		if line(c, "busy") {
			still(c)
			ui.button(c, ui.id(c, "pair"), "Pair", .Primary, busy = true)
			ui.button(c, ui.id(c, "check"), "Check Now", glyph = ui.ICON_REFRESH, busy = true)
			ui.icon_button(c, ui.id(c, "copy"), ui.ICON_COPY, "Copy", combo = input.Key_Combo{.C, {.Ctrl}})
			ui.icon_button(c, ui.id(c, "dim"), ui.ICON_EXPAND, "Expand", dim = true)
			ui.icon_button(c, ui.id(c, "on"), ui.ICON_FILTER, "Filter", selected = true)
			ui.icon_button(c, ui.id(c, "off"), ui.ICON_CLOSE, "Unavailable", disabled = true)
		}
	}
}

@(private = "file")
pills_pane :: proc(c: ^ui.Context) {
	if pane(c, "Pills", ui.ICON_TAG) {
		if line(c, "pills") {
			ui.pill(c, ui.id(c, "copy"), "Copy", ui.ICON_COPY, .Primary, icon_only = true)
			if state.cats && ui.pill(c, ui.id(c, "cats"), "cats", kind = .Tag, removable = true).remove do state.cats = false
			if state.dogs && ui.pill(c, ui.id(c, "dogs"), "dogs", kind = .Tag, removable = true).remove do state.dogs = false
			if ui.pill(c, ui.id(c, "add"), "Add Tag", ui.ICON_ADD).clicked do state.cats, state.dogs = true, true
			ui.pill(c, ui.id(c, "text"), "Edit Caption", ui.ICON_EDIT)
			ui.pill(c, ui.id(c, "primary"), "Install", ui.ICON_DONE, .Primary)
			ui.pill(c, ui.id(c, "off"), "Scan", ui.ICON_PICTURE, disabled = true)
			ui.pill(c, ui.id(c, "off tag"), "archived", kind = .Tag, removable = true, disabled = true)
		}
	}
}

@(private = "file")
settings_pane :: proc(c: ^ui.Context) {
	if pane(c, "Settings", ui.ICON_SETTINGS) {
		if ui.column(c, {width = ui.fill()}) {
			if ui.settings_row(c, ui.id(c, "hide"), "Hide after copying", "Kura hides when you copy an image.") {
				ui.toggle(c, ui.id(c, "toggle"), &state.hide)
			}
			ui.separator(c)
			if ui.settings_row(c, ui.id(c, "tray"), "Show Tray Icon") {
				ui.toggle(c, ui.id(c, "toggle"), &state.tray)
			}
			ui.separator(c)
			if ui.settings_row(c, ui.id(c, "play"), "Play GIFs", "Plays the selected image.") {
				s := ui.combo(c, ui.id(c, "combo"), PLAY_OPTIONS[state.play])
				if s.open do state.play = (state.play + 1) % len(PLAY_OPTIONS)
			}
			ui.separator(c)
			if ui.settings_row(
				c,
				ui.id(c, "device"),
				"Device",
				"A long explanation wraps under its title and leaves the control where it is, however narrow the pane gets.",
				ui.ICON_DEVICE,
			) {
				ui.combo(
					c,
					ui.id(c, "combo"),
					"",
					placeholder = "Choose…",
					glyph = ui.ICON_GLOBE,
					width = ui.dip(150),
				)
			}
			ui.separator(c)
			{
				on := true
				if ui.settings_row(
					c,
					ui.id(c, "off"),
					"Restore Window Position",
					"Not available yet.",
					disabled = true,
				) {
					ui.combo(c, ui.id(c, "combo"), "Last", width = ui.dip(90))
					ui.toggle(c, ui.id(c, "toggle"), &on)
				}
			}
		}
	}
}

@(private = "file")
styles_pane :: proc(c: ^ui.Context) {
	if pane(c, "Styles", ui.ICON_EDIT) {
		colors := &c.theme.colors
		ui.text(c, "3:23 PM", {size = 40, weight = 300, line_height = 44, tabular = true}, colors.text_strong)
		if line(c, "styled") {

			outline := ui.button_style(c.theme, .Ghost)
			outline.border, outline.ink, outline.radius = colors.accent, colors.accent_text, 2
			ui.button(c, ui.id(c, "outline"), "Outline", style = outline)

			tall := ui.button_style(c.theme, .Primary)
			tall.height, tall.pad, tall.radius, tall.text = 36, 20, 12, c.theme.text[.Title]
			ui.button(c, ui.id(c, "tall"), "Tall", style = tall)

			square := ui.toggle_style(c.theme)
			square.radius, square.thumb_radius, square.thumb_stretch, square.raised = 4, 2, 0, false
			ui.toggle(c, ui.id(c, "square"), &state.square, "Square", style = square)

			check := ui.toggle_style(c.theme)
			check.width, check.height, check.radius, check.draw = 18, 18, 4, check_draw
			ui.toggle(c, ui.id(c, "check"), &state.box, "Check box", style = check)
		}
	}
}

@(private = "file")
check_draw :: proc(c: ^ui.Context, b: ^ui.Box, l: ^draw.List, look: ui.Toggle_Look) {
	radius := look.style.radius * c.scale
	draw.rect(l, b.rect, ui.color_mix(look.style.off, look.style.off_hover, look.hover), radius)
	draw.rect(l, draw.rect_inset(b.rect, ui.px(c, 4)), ui.color_alpha(look.style.on, look.on), radius / 2)
}

@(private = "file")
text_pane :: proc(c: ^ui.Context) {
	if pane(c, "Text, keys and badges", ui.ICON_KEYBOARD) {
		if ui.column(c, {width = ui.fill(), gap = 2}) {
			ui.label(c, "Heading", .Heading, .Strong)
			ui.label(c, "Title", .Title, .Strong)
			ui.label(c, "Strong body text", .Strong)
			ui.label(
				c,
				"Body text that is too long for the pane it sits in ends in an ellipsis, and never in a hard cut at the edge",
				options = {trim = .Ellipsis},
			)
			ui.label(c, "Caption text", .Caption, .Muted)
		}
		if line(c, "tones", 12) {
			for tone in ([?]ui.Tone{.Text, .Muted, .Faint, .Accent, .Danger, .Warning, .Success}) {
				ui.label(c, TONE_NAMES[tone], tone = tone)
			}
		}
		if line(c, "keys", 14) {
			ui.keycap(c, {.K, {.Ctrl, .Alt}})
			ui.keycap(c, {.N, {.Ctrl, .Shift}})
			ui.keycap(c, {.Enter, {}})
			ui.keycap(c, {.Slash, {}})
			ui.keycap(c, {.Down, {}})
		}
		if line(c, "badges") {
			ui.badge(c, "12")
			ui.badge(c, "3", .Accent)
			ui.badge(c, "1", .Danger)
			ui.badge(c, "Offline", .Warning)
			ui.badge(c, "Synced", .Success)
			ui.badge(c, "This PC")
		}
	}
}

@(private = "file")
TONE_NAMES := [ui.Tone]string {
	.Text      = "Text",
	.Strong    = "Strong",
	.Muted     = "Muted",
	.Faint     = "Faint",
	.Accent    = "Accent",
	.Danger    = "Danger",
	.Warning   = "Warning",
	.Success   = "Success",
	.On_Accent = "On accent",
}

@(private = "file")
progress_pane :: proc(c: ^ui.Context) {
	if pane(c, "Progress", ui.ICON_REFRESH) {
		still(c)
		if ui.row(c, {width = ui.fill(), gap = 12}, id = ui.id(c, "spinners")) {
			ui.spinner(c, 12)
			ui.spinner(c)
			ui.spinner(c, 24, .Accent)
			ui.label(c, "Opening library…", tone = .Muted, width = ui.fill())
			ui.label(c, "Animate", tone = .Muted)
			ui.toggle(c, ui.id(c, "animate"), &state.animate, "Animate")
		}
		if ui.row(c, {width = ui.fill(), gap = 10}, id = ui.id(c, "bar")) {
			ui.progress(c, ui.id(c, "upload"), state.upload, "Uploading")
			if ui.button(c, ui.id(c, "more"), "Add 10%").clicked {
				state.upload = 0 if state.upload >= 1 else state.upload + 0.1
			}
		}
		ui.progress(c, ui.id(c, "indeterminate"), nil, "Scanning")
	}
}

@(private = "file")
images_pane :: proc(c: ^ui.Context) {
	if pane(c, "Images", ui.ICON_PICTURE) {
		if ui.row(c, {width = ui.fill(), gap = 10}, id = ui.id(c, "images")) {
			size := ui.Vec2{BASIC_IMAGE_WIDTH, BASIC_IMAGE_HEIGHT}
			Sample :: struct {
				name:  string,
				fit:   ui.Image_Fit,
				width: f32,
			}
			for sample in ([?]Sample{{"cover", .Cover, 72}, {"contain", .Contain, 90}, {"stretch", .Stretch, 48}}) {
				style := ui.Image_Style {
					size   = size,
					fit    = sample.fit,
					radius = 8,
					border = true,
					glyph  = ui.ICON_PICTURE,
				}
				ui.image(
					c,
					ui.id(c, sample.name),
					basic_image,
					basic_image_ready,
					ui.dip(sample.width),
					ui.dip(72),
					style,
					sample.name,
				)
			}
			style := ui.Image_Style {
				radius = 8,
				glyph  = ui.ICON_PICTURE,
			}
			ui.image(c, ui.id(c, "loading"), {}, false, ui.dip(72), ui.dip(72), style, "loading")
		}
	}
}

@(private = "file")
icons_pane :: proc(c: ^ui.Context) {
	if pane(c, "Icons", ui.ICON_SEARCH) {
		if line(c, "icons", 14) {
			ICONS := [?]string {
				ui.ICON_ADD,
				ui.ICON_CHECK,
				ui.ICON_CHEVRON_DOWN,
				ui.ICON_CHEVRON_RIGHT,
				ui.ICON_CLOSE,
				ui.ICON_COPY,
				ui.ICON_DELETE,
				ui.ICON_DEVICE,
				ui.ICON_DONE,
				ui.ICON_EDIT,
				ui.ICON_EXPAND,
				ui.ICON_FILTER,
				ui.ICON_FOLDER,
				ui.ICON_GLOBE,
				ui.ICON_INFO,
				ui.ICON_KEYBOARD,
				ui.ICON_LINK,
				ui.ICON_MENU,
				ui.ICON_MORE,
				ui.ICON_PAUSE,
				ui.ICON_PICTURE,
				ui.ICON_PLAY,
				ui.ICON_REFRESH,
				ui.ICON_SEARCH,
				ui.ICON_SETTINGS,
				ui.ICON_TAG,
				ui.ICON_WARNING,
			}
			for glyph in ICONS do ui.icon(c, glyph)
		}
	}
}

@(private = "file", deferred_out = still_end)
still :: proc(c: ^ui.Context) -> (^ui.Context, bool) {
	before := c.frame.reduce_motion
	if !state.animate do c.frame.reduce_motion = true
	return c, before
}

@(private = "file")
still_end :: proc(c: ^ui.Context, before: bool) {
	c.frame.reduce_motion = before
}
