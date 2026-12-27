package gallery

import "core:fmt"
import "core:math"
import "core:strings"

import "veil:draw"
import "veil:ui"

@(private = "file")
SLIDE_WIDTH :: 180

@(private = "file")
KNOB :: 20

@(private = "file")
KNOB_INSET :: 4

@(private = "file")
ROWS :: 24

@(private = "file")
MENU := ui.id_root("core menu")

@(private = "file")
MENU_BUTTON := ui.id_root("core menu button")

@(private = "file")
Core :: struct {
	count:  int,
	slid:   bool,
	spins:  bool,
	pasted: string,
	picked: string,
}

@(private = "file")
core: Core

@(private = "file", rodata)
SAMPLES := #partial [ui.Text_Role]string {
	.Heading = "Heading 20 semibold",
	.Title   = "Title 14 semibold",
	.Strong  = "Strong 12 semibold",
	.Body    = "Body 12 regular, with Ünïcode, 漢字 and 0123456789",
	.Caption = "Caption 10 regular",
}

@(private = "file")
Command :: struct {
	title, hint: string,
	disabled:    bool,
}

@(private = "file", rodata)
COMMANDS := [?]Command{{"Rename", "F2", false}, {"Move", "Ctrl+M", true}, {"Delete", "Del", false}}

@(init)
core_register :: proc "contextless" () {
	page_add("Core", core_page)
}

core_page :: proc(c: ^ui.Context) {
	if ui.column(c, {width = ui.fill(), pad = {18, 14, 18, 18}, gap = 18}, id = ui.id(c, "core")) {
		core_type(c)
		core_colors(c)
		if ui.row(c, {width = ui.fill(), gap = 18, align = .Start}) {
			if ui.column(c, {width = ui.fill(), gap = 18}) {
				core_input(c)
				core_motion(c)
			}
			core_scroll(c)
		}
		core_menu(c)
	}
}

@(private = "file", deferred_in = section_end, require_results)
section :: proc(c: ^ui.Context, title: string, width := ui.Size{kind = .Fill}) -> bool {
	b := ui.stack_box(c, 0, .Column, {width = width, gap = 8})
	ui.push(c, b)
	words(c, title, .Strong, c.theme.colors.text_muted)
	return true
}

@(private = "file")
section_end :: proc(c: ^ui.Context, _: string, _: ui.Size) {
	ui.pop(ui.parent_box(c))
}

@(private = "file")
words :: proc(c: ^ui.Context, str: string, role: ui.Text_Role, color: draw.Color) -> ^ui.Box {
	b := ui.box(c)
	ui.box_text(c, b, str, c.theme.text[role], color)
	return b
}

@(private = "file")
core_type :: proc(c: ^ui.Context) {
	if section(c, "Type") {
		for role in ([?]ui.Text_Role{.Heading, .Title, .Strong, .Body, .Caption}) {
			line := words(c, SAMPLES[role], role, c.theme.colors.text)
			ui.box_describe(line, .Text, SAMPLES[role])
		}
	}
}

@(private = "file")
core_colors :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	if section(c, "Color") {
		if ui.row(c, {flags = {.Flow}, width = ui.fill(), gap = 10, line_gap = 8}) {
			swatch(c, "window", colors.window)
			swatch(c, "pane", colors.pane)
			swatch(c, "popup", colors.popup)
			swatch(c, "control", colors.control)
			swatch(c, "hover", colors.hover)
			swatch(c, "selected", colors.selected)
			swatch(c, "accent", colors.accent)
			swatch(c, "text", colors.text)
			swatch(c, "muted", colors.text_muted)
			swatch(c, "danger", colors.danger)
			swatch(c, "warning", colors.warning)
			swatch(c, "success", colors.success)
		}
	}
}

@(private = "file")
swatch :: proc(c: ^ui.Context, name: string, color: draw.Color) {
	if ui.column(c, {width = ui.dip(56), gap = 4, align = .Center}) {
		chip := ui.box(c)
		chip.width, chip.height = ui.fill(), ui.dip(28)
		chip.paint = {
			fill         = color,
			stroke       = c.theme.colors.pane_border,
			stroke_width = 1,
			radii        = c.theme.metrics.control_radius,
		}
		words(c, name, .Caption, c.theme.colors.text_muted)
	}
}

@(private = "file")
core_input :: proc(c: ^ui.Context) {
	if section(c, "Input") {
		if ui.row(c, {flags = {.Flow}, width = ui.fill(), gap = 8, line_gap = 8}) {
			if button(c, ui.id(c, "count"), "Count", primary = true) do core.count += 1
			button(c, ui.id(c, "off"), "Disabled", disabled = true)
			if button(c, MENU_BUTTON, "Menu") do ui.overlay_open(c, MENU)
			if button(c, ui.id(c, "copy"), "Copy") && c.clipboard.write != nil {
				c.clipboard.write(c.clipboard.data, fmt.tprintf("count %d", core.count))
			}
			if button(c, ui.id(c, "paste"), "Paste") && c.clipboard.read != nil {
				delete(core.pasted)
				core.pasted = strings.clone(c.clipboard.read(c.clipboard.data))
			}
			caret_box(c)
		}
		if ui.row(c, {flags = {.Flow}, width = ui.fill(), gap = 14}) {
			fact(c, "Total", fmt.tprint(core.count))
			fact(c, "Pasted", core.pasted if core.pasted != "" else "nothing")
			fact(c, "Picked", core.picked if core.picked != "" else "nothing")
		}
	}
}

@(private = "file")
fact :: proc(c: ^ui.Context, name, value: string) {
	if ui.row(c, {gap = 5}) {
		line := ui.parent_box(c)
		ui.box_describe(line, .Text, name, value)
		words(c, name, .Body, c.theme.colors.text_muted)
		words(c, value, .Body, c.theme.colors.text)
	}
}

@(private = "file")
button :: proc(c: ^ui.Context, id: ui.Id, title: string, primary := false, disabled := false) -> bool {
	colors := &c.theme.colors
	b := ui.box(c, id, {.Clickable, .Focusable})
	b.disabled = disabled
	s := ui.signal(c, b)
	rest, hover, down, ink := colors.control, colors.control_hover, colors.control_down, colors.text
	if primary do rest, hover, down, ink = colors.accent, colors.accent_hover, colors.accent_down, colors.on_accent
	b.height = ui.dip(c.theme.metrics.control_height)
	b.pad = ui.pad_xy(12, 0)
	b.ring = .Outside
	b.opacity = 0.45 if disabled else 1
	b.paint = {
		fill         = ui.color_mix(ui.color_mix(rest, hover, s.hot_t), down, s.down_t),
		stroke       = colors.control_border,
		stroke_width = 0 if primary else 1,
		radii        = c.theme.metrics.control_radius,
	}
	ui.box_text(c, b, title, c.theme.text[.Body], ink)
	ui.box_describe(b, .Button, title)
	return s.clicked
}

@(private = "file")
caret_box :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	b := ui.box(c, ui.id(c, "caret"), {.Focusable, .Text_Input})
	s := ui.signal(c, b)
	b.width, b.height = ui.dip(90), ui.dip(c.theme.metrics.control_height)
	b.cursor = .IBeam
	b.paint = {
		fill         = colors.field,
		stroke       = colors.accent if s.focused else colors.field_border,
		stroke_width = 1,
		radii        = c.theme.metrics.control_radius,
	}
	b.draw = proc(c: ^ui.Context, b: ^ui.Box, l: ^draw.List) {
		if c.focus != b.id || !ui.caret_visible(c) do return
		inset := ui.px(c, 7)
		draw.rect(l, {b.rect.x + inset, b.rect.y + inset, ui.px(c, 1), b.rect.h - 2 * inset}, c.theme.colors.caret)
	}
	ui.text_input(c, b, {ui.px(c, 7), ui.px(c, 7), ui.px(c, 1), ui.px(c, 14)})
	ui.box_describe(b, .Text_Field, "Caret")
}

@(private = "file")
core_motion :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	if section(c, "Motion") {
		if ui.row(c, {gap = 8}) {
			if button(c, ui.id(c, "slide"), "Slide") do core.slid = !core.slid
			if button(c, ui.id(c, "spin"), "Spin") do core.spins = !core.spins
			if core.spins do spinner(c)
		}
		if ui.row(
			c,
			{width = ui.dip(SLIDE_WIDTH), pad = ui.pad_all(KNOB_INSET), paint = {fill = colors.control, radii = 14}},
			id = ui.id(c, "track"),
		) {
			track := ui.parent_box(c)
			t := ui.anim(c, track.id, 1 if core.slid else 0, ui.ANIM_SPRING)
			ui.box_describe(track, .Progress, "Knob", fmt.tprintf("%.0f%%", t * 100))
			ui.spacer(c, ui.dip(t * (SLIDE_WIDTH - KNOB - 2 * KNOB_INSET)))
			knob := ui.box(c)
			knob.width, knob.height = ui.dip(KNOB), ui.dip(KNOB)
			knob.paint = {
				fill  = colors.accent,
				radii = KNOB / 2,
			}
		}
	}
}

@(private = "file")
spinner :: proc(c: ^ui.Context) {
	b := ui.box(c)
	b.width, b.height = ui.dip(18), ui.dip(18)
	b.draw = proc(c: ^ui.Context, b: ^ui.Box, l: ^draw.List) {
		ui.keep_animating(c)
		radius := b.rect.w / 2
		start := f32(math.mod(c.now, 1) * math.TAU)
		center := ui.Vec2{b.rect.x + radius, b.rect.y + radius}
		draw.arc(l, center, radius, ui.px(c, 2), start, math.PI, c.theme.colors.accent)
	}
	ui.box_describe(b, .Progress, "Spinner", "", {.Busy})
}

@(private = "file")
core_scroll :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	if section(c, "Scroll", ui.dip(220)) {
		if ui.column(
			c,
			{
				flags = {.Scroll_Y, .Focusable},
				width = ui.fill(),
				height = ui.dip(190),
				gap = 2,
				pad = ui.pad_all(6),
				paint = {
					fill = colors.pane,
					stroke = colors.pane_border,
					stroke_width = 1,
					radii = c.theme.metrics.pane_radius,
				},
			},
			id = ui.id(c, "rows"),
		) {
			list := ui.parent_box(c)
			ui.signal(c, list)
			list.ring = .Inside
			ui.box_describe(list, .List, "Rows", fmt.tprintf("%.0f", ui.to_dip(c, ui.scroll_offset(c, list.id).y)))
			for i in 0 ..< ROWS {
				row := ui.box(c, ui.id(c, "row", i), {.Clickable})
				s := ui.signal(c, row)
				row.width, row.height = ui.fill(), ui.dip(26)
				row.pad = ui.pad_xy(8, 0)
				row.paint.radii = c.theme.metrics.row_radius
				row.paint.fill = ui.color_alpha(colors.hover, s.hot_t)
				title := fmt.tprintf("Row %d", i + 1)
				ui.box_text(c, row, title, c.theme.text[.Body], colors.text)
				ui.box_describe(row, .List_Row, title)
			}
		}
	}
}

@(private = "file")
core_menu :: proc(c: ^ui.Context) {
	colors := &c.theme.colors
	metrics := &c.theme.metrics
	style := ui.Overlay_Style {
		width = ui.dip(190),
		pad = ui.pad_all(metrics.popup_pad),
		anchor = ui.anchor_box(MENU_BUTTON, gap = 6),
		enter = ui.ANIM_ENTER,
		exit = ui.ANIM_EXIT,
		enter_scale = 0.98,
		dismiss = {.Escape, .Outside, .Blur},
		paint = {
			fill = colors.popup,
			stroke = colors.popup_border,
			stroke_width = 1,
			radii = metrics.popup_radius,
			shadows = {{colors.shadow_near, 8, {0, 2}, 0}, {colors.shadow_far, 32, {0, 12}, 0}},
		},
	}
	menu := ui.overlay_begin(c, MENU, style)
	if menu == nil do return
	defer ui.overlay_end(c)
	ui.box_describe(menu, .Menu, "Commands")
	if ui.box_key(c, menu, {key = .Down}) do ui.focus_move(c, menu.id, 1)
	if ui.box_key(c, menu, {key = .Up}) do ui.focus_move(c, menu.id, -1)
	for command in COMMANDS {
		if !menu_item(c, command) do continue
		core.picked = command.title
		ui.overlay_close(c, MENU)
	}
}

@(private = "file")
menu_item :: proc(c: ^ui.Context, command: Command) -> bool {
	colors := &c.theme.colors
	style := ui.Stack_Style {
		flags  = {.Clickable, .Focusable, .No_Tab},
		width  = ui.fill(),
		height = ui.dip(c.theme.metrics.row_height),
		pad    = ui.pad_xy(10, 0),
		paint  = {radii = c.theme.metrics.row_radius},
	}
	item := ui.stack_box(c, ui.id(c, command.title), .Row, style)
	item.disabled = command.disabled
	ui.within(c, item)
	s := ui.signal(c, item)
	if s.hovered && c.mouse_moved do ui.focus(c, item.id)
	if s.focused do item.paint.fill = colors.accent
	ink := colors.on_accent if s.focused else colors.text_faint if command.disabled else colors.text
	words(c, command.title, .Body, ink).width = ui.fill()
	words(c, command.hint, .Caption, ink if s.focused || command.disabled else colors.text_muted)
	ui.box_describe(item, .Menu_Item, command.title, command.hint)
	return s.clicked
}
