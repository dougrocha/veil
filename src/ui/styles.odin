package ui

import "../draw"

Button_Style :: struct {
	fill, fill_hover, fill_down: Color,
	border:                      Color,
	ink:                         Color,
	text:                        Text_Style,
	height:                      f32,
	pad:                         f32,
	radius:                      f32,
	raised:                      bool,
}

Toggle_Style :: struct {
	off, off_hover:        Color,
	on, on_hover, on_down: Color,
	thumb_off, thumb_on:   Color,
	width, height, radius: f32,
	thumb_inset:           f32,
	thumb_radius:          f32,
	thumb_stretch:         f32,
	raised:                bool,
	draw:                  Toggle_Draw,
}

Toggle_Look :: struct {
	style:           Toggle_Style,
	on, hover, down: f32,
}

Toggle_Draw :: proc(c: ^Context, b: ^Box, l: ^draw.List, look: Toggle_Look)

button_style :: proc(theme: ^Theme, kind := Button_Kind.Secondary) -> Button_Style {
	return theme.buttons[kind].? or_else button_style_derived(theme, kind)
}

toggle_style :: proc(theme: ^Theme) -> Toggle_Style {
	if style, set := theme.toggle.?; set do return style
	colors := &theme.colors
	rest: f32 = 0.2 if theme.dark else 0.28
	return {
		off = color_alpha(colors.text, rest),
		off_hover = color_alpha(colors.text, rest + 0.08),
		on = colors.accent,
		on_hover = colors.accent_hover,
		on_down = colors.accent_down,
		thumb_off = draw.WHITE,
		thumb_on = colors.on_accent,
		width = 34,
		height = 20,
		radius = 10,
		thumb_inset = 3,
		thumb_radius = 10,
		thumb_stretch = 3,
		raised = true,
	}
}

@(private)
button_style_derived :: proc(theme: ^Theme, kind: Button_Kind) -> Button_Style {
	colors := &theme.colors
	style := Button_Style {
		fill       = colors.control,
		fill_hover = colors.control_hover,
		fill_down  = colors.control_down,
		border     = colors.control_border,
		ink        = colors.text,
		text       = theme.text[.Body],
		height     = theme.metrics.control_height,
		pad        = 12,
		radius     = theme.metrics.control_radius,
	}
	switch kind {
	case .Secondary:
		style.raised = !theme.dark
	case .Secondary_Destructive:
		style.raised = !theme.dark
		style.ink = colors.danger_text
	case .Primary:
		style.fill, style.fill_hover, style.fill_down = colors.accent, colors.accent_hover, colors.accent_down
		style.border, style.ink = {}, colors.on_accent
	case .Destructive:
		style.fill = colors.danger
		style.fill_hover = color_mix(colors.danger, draw.WHITE, 0.1)
		style.fill_down = color_mix(colors.danger, {0, 0, 0, 255}, 0.12)
		style.border, style.ink = {}, colors.on_danger
	case .Ghost:
		style.fill, style.fill_hover, style.fill_down = {}, colors.hover, colors.down
		style.border = {}
	}
	return style
}

@(private)
toggle_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	look := (^Toggle_Look)(b.draw_data)
	style := &look.style
	if style.draw != nil {
		style.draw(c, b, l, look^)
		return
	}
	off := color_mix(style.off, style.off_hover, look.hover)
	on := color_mix(color_mix(style.on, style.on_hover, look.hover), style.on_down, look.down)
	draw.rect(l, b.rect, color_mix(off, on, look.on), box_radii(c, b))

	inset := px(c, style.thumb_inset)
	side := b.rect.h - 2 * inset
	width := side + px(c, style.thumb_stretch) * look.down
	travel := b.rect.w - 2 * inset - width
	r := Rect{b.rect.x + inset + travel * look.on, b.rect.y + inset, width, side}
	radius := min(style.thumb_radius * c.scale, side / 2)
	if style.raised do draw.shadow(l, r, radius, 2 * c.scale, {0, c.scale}, {0, 0, 0, 0x33})
	draw.rect(l, r, color_mix(style.thumb_off, style.thumb_on, look.on), radius)
}
