package ui

import "core:math"

import "../draw"
import "../input"
import txt "../text"

Color :: draw.Color

Colors :: struct {
	window:            Color,
	pane:              Color,
	pane_border:       Color,
	popup:             Color,
	popup_border:      Color,
	divider:           Color,
	icon:              Color,
	icon_dim:          Color,
	icon_off:          Color,
	field:             Color,
	field_border:      Color,
	control:           Color,
	control_hover:     Color,
	control_down:      Color,
	control_border:    Color,
	hover:             Color,
	down:              Color,
	selected:          Color,
	selected_border:   Color,
	text:              Color,
	text_strong:       Color,
	text_muted:        Color,
	text_faint:        Color,
	accent:            Color,
	accent_hover:      Color,
	accent_down:       Color,
	on_accent:         Color,
	accent_text:       Color,
	focus_ring:        Color,
	text_selection:    Color,
	caret:             Color,
	danger:            Color,
	on_danger:         Color,
	danger_text:       Color,
	warning:           Color,
	success:           Color,
	close_hover:       Color,
	close_down:        Color,
	on_close:          Color,
	scrim:             Color,
	shadow_near:       Color,
	shadow_far:        Color,
	scrollbar:         Color,
	scrollbar_hover:   Color,
	tooltip:           Color,
	tooltip_border:    Color,
}

Text_Style :: struct {
	family:      txt.Family,
	size:        f32,
	weight:      u16,
	line_height: f32,
	italic:      bool,
	tabular:     bool,
}

Text_Role :: enum u8 {
	Body,
	Strong,
	Caption,
	Title,
	Heading,
	Icon,
	Icon_Small,
}

Metrics :: struct {
	title_bar_height:    f32,
	caption_button:      f32,
	pane_radius:         f32,
	pane_gap:            f32,
	pane_pad_x:          f32,
	pane_pad_y:          f32,
	pane_header:         f32,
	popup_radius:        f32,
	popup_pad:           f32,
	control_height:      f32,
	control_radius:      f32,
	icon_button:         f32,
	icon_size:           f32,
	row_height:          f32,
	row_radius:          f32,
	pill_radius:         f32,
	scrollbar_gutter:    f32,
	scrollbar_pad:       f32,
	scrollbar_radius:    f32,
	focus_ring_width:    f32,
	focus_ring_offset:   f32,
	drag_threshold:      f32,
	wheel_step:          f32,
}

Motion :: struct {
	speed:    f32,
	disabled: bool,
}

Theme :: struct {
	dark:    bool,
	colors:  Colors,
	text:    [Text_Role]Text_Style,
	metrics: Metrics,
	motion:  Motion,
	buttons: [Button_Kind]Maybe(Button_Style),
	toggle:  Maybe(Toggle_Style),
}

DEFAULT_ACCENT :: Color{0x00, 0x78, 0xD4, 0xFF}

DEFAULT_MOTION :: Motion {
	speed = 1,
}

DEFAULT_METRICS :: Metrics {
	title_bar_height  = 40,
	caption_button    = 46,
	pane_radius       = 6,
	pane_gap          = 6,
	pane_pad_x        = 10,
	pane_pad_y        = 6,
	pane_header       = 28,
	popup_radius      = 10,
	popup_pad         = 6,
	control_height    = 28,
	control_radius    = 6,
	icon_button       = 28,
	icon_size         = 16,
	row_height        = 32,
	row_radius        = 6,
	pill_radius       = 8,
	scrollbar_gutter  = 14,
	scrollbar_pad     = 4,
	scrollbar_radius  = 2,
	focus_ring_width  = 2,
	focus_ring_offset = 2,
	drag_threshold    = 4,
	wheel_step        = 100,
}

@(private = "file")
DEFAULT_TEXT := [Text_Role]Text_Style {
	.Body = {size = 12, weight = 400, line_height = 16},
	.Strong = {size = 12, weight = 600, line_height = 16},
	.Caption = {size = 10, weight = 400, line_height = 14},
	.Title = {size = 14, weight = 600, line_height = 20},
	.Heading = {size = 20, weight = 600, line_height = 28},
	.Icon = {family = .Icon, size = 16, weight = 400, line_height = 16},
	.Icon_Small = {family = .Icon, size = 12, weight = 400, line_height = 12},
}

theme_make :: proc(dark: bool, accent := DEFAULT_ACCENT, motion := DEFAULT_MOTION) -> Theme {
	accent := accent
	accent[3] = 255
	return {
		dark = dark,
		colors = colors_dark(accent) if dark else colors_light(accent),
		text = DEFAULT_TEXT,
		metrics = DEFAULT_METRICS,
		motion = motion,
	}
}

theme_from_look :: proc(look: input.Look, motion := DEFAULT_MOTION) -> Theme {
	return theme_make(look.dark, Color(look.accent), motion)
}

color_mix :: proc(a, b: Color, t: f32) -> Color {
	k := clamp(t, 0, 1)
	if k == 0 do return a
	if k == 1 do return b
	aa, ba := f32(a[3]) / 255, f32(b[3]) / 255
	alpha := aa + (ba - aa) * k
	if alpha <= 0 do return {}
	out: Color
	for i in 0 ..< 3 {
		pa, pb := f32(a[i]) * aa, f32(b[i]) * ba
		out[i] = u8(math.round(clamp((pa + (pb - pa) * k) / alpha, 0, 255)))
	}
	out[3] = u8(math.round(alpha * 255))
	return out
}

color_alpha :: proc(c: Color, alpha: f32) -> Color {
	return {c[0], c[1], c[2], u8(math.round(f32(c[3]) * clamp(alpha, 0, 1)))}
}

color_over :: proc(below, above: Color) -> Color {
	return color_mix(below, {above[0], above[1], above[2], 255}, f32(above[3]) / 255)
}

color_luminance :: proc(c: Color) -> f32 {
	linear :: proc(v: u8) -> f32 {
		x := f32(v) / 255
		return x / 12.92 if x <= 0.04045 else math.pow((x + 0.055) / 1.055, 2.4)
	}
	return 0.2126 * linear(c[0]) + 0.7152 * linear(c[1]) + 0.0722 * linear(c[2])
}

color_contrast :: proc(a, b: Color) -> f32 {
	la, lb := color_luminance(a), color_luminance(b)
	return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

@(private = "file")
WHITE_TEXT_CONTRAST :: 2.6

@(private = "file")
INK_ON_LIGHT :: Color{0x12, 0x14, 0x13, 0xFF}

@(private = "file")
READABLE_CONTRAST :: 4.5

@(private = "file")
readable_on :: proc(fill: Color) -> Color {
	return draw.WHITE if color_contrast(fill, draw.WHITE) >= WHITE_TEXT_CONTRAST else INK_ON_LIGHT
}

@(private = "file")
readable_accent :: proc(accent, background, toward: Color) -> Color {
	c := accent
	for step := f32(0); step <= 1; step += 0.05 {
		c = color_mix(accent, toward, step)
		if color_contrast(c, background) >= READABLE_CONTRAST do break
	}
	return c
}

@(private = "file")
colors_dark :: proc(accent: Color) -> Colors {
	pane := Color{0x13, 0x1A, 0x16, 0xFF}
	return {
		window = {0x18, 0x1B, 0x19, 0xFF},
		pane = pane,
		pane_border = {0x40, 0x4A, 0x43, 0xFF},
		popup = {0x1F, 0x24, 0x21, 0xFF},
		popup_border = {0x40, 0x4A, 0x43, 0xFF},
		divider = {0x40, 0x4A, 0x43, 0x8C},
		icon = {0x7E, 0x8A, 0x80, 0xFF},
		icon_dim = {0x6C, 0x76, 0x6E, 0xFF},
		icon_off = {0x3A, 0x43, 0x3D, 0xFF},
		field = {0xFF, 0xFF, 0xFF, 0x0A},
		field_border = {0xFF, 0xFF, 0xFF, 0x1C},
		control = {0xFF, 0xFF, 0xFF, 0x10},
		control_hover = {0xFF, 0xFF, 0xFF, 0x1B},
		control_down = {0xFF, 0xFF, 0xFF, 0x0B},
		control_border = {0xFF, 0xFF, 0xFF, 0x16},
		hover = {0xFF, 0xFF, 0xFF, 0x12},
		down = {0xFF, 0xFF, 0xFF, 0x1C},
		selected = {0x31, 0x3C, 0x36, 0xFF},
		selected_border = {0xFF, 0xFF, 0xFF, 0x0A},
		text = {0xC4, 0xD2, 0xC5, 0xFF},
		text_strong = {0xEE, 0xF4, 0xEF, 0xFF},
		text_muted = {0x7E, 0x8A, 0x80, 0xFF},
		text_faint = {0x59, 0x63, 0x5B, 0xFF},
		accent = accent,
		accent_hover = color_mix(accent, draw.WHITE, 0.1),
		accent_down = color_mix(accent, {0, 0, 0, 255}, 0.12),
		on_accent = readable_on(accent),
		accent_text = readable_accent(accent, pane, draw.WHITE),
		focus_ring = readable_accent(accent, pane, draw.WHITE),
		text_selection = color_alpha(accent, 0.55),
		caret = {0xF0, 0xF5, 0xF1, 0xFF},
		danger = {0xD1, 0x34, 0x38, 0xFF},
		on_danger = draw.WHITE,
		danger_text = {0xFF, 0x7B, 0x7E, 0xFF},
		warning = {0xF2, 0xB8, 0x4B, 0xFF},
		success = {0x4C, 0xC3, 0x7A, 0xFF},
		close_hover = {0xC4, 0x2B, 0x1C, 0xFF},
		close_down = {0xC4, 0x2B, 0x1C, 0xE0},
		on_close = draw.WHITE,
		scrim = {0x00, 0x00, 0x00, 0x73},
		shadow_near = {0x00, 0x00, 0x00, 0x59},
		shadow_far = {0x00, 0x00, 0x00, 0x73},
		scrollbar = {0xFF, 0xFF, 0xFF, 0x3D},
		scrollbar_hover = {0xFF, 0xFF, 0xFF, 0x73},
		tooltip = {0x2A, 0x2F, 0x2C, 0xFF},
		tooltip_border = {0xFF, 0xFF, 0xFF, 0x1F},
	}
}

@(private = "file")
colors_light :: proc(accent: Color) -> Colors {
	ink := Color{0x1C, 0x1C, 0x1F, 0xFF}
	return {
		window = {0xF4, 0xF3, 0xF5, 0xFF},
		pane = {0xFF, 0xFF, 0xFF, 0xFF},
		pane_border = {0xDF, 0xDD, 0xE1, 0xFF},
		popup = {0xFD, 0xFD, 0xFE, 0xFF},
		popup_border = {0x00, 0x00, 0x00, 0x1F},
		divider = {0x00, 0x00, 0x00, 0x14},
		icon = {0x4C, 0x4B, 0x50, 0xFF},
		icon_dim = {0x86, 0x85, 0x8B, 0xFF},
		icon_off = {0xD3, 0xD2, 0xD6, 0xFF},
		field = {0xFF, 0xFF, 0xFF, 0xFF},
		field_border = {0x00, 0x00, 0x00, 0x24},
		control = {0xFF, 0xFF, 0xFF, 0xFF},
		control_hover = {0xF6, 0xF6, 0xF7, 0xFF},
		control_down = {0xEC, 0xEC, 0xEE, 0xFF},
		control_border = {0x00, 0x00, 0x00, 0x21},
		hover = {0x00, 0x00, 0x00, 0x0C},
		down = {0x00, 0x00, 0x00, 0x16},
		selected = {0xFF, 0xFF, 0xFF, 0xFF},
		selected_border = {0x00, 0x00, 0x00, 0x14},
		text = ink,
		text_strong = {0x0A, 0x0A, 0x0C, 0xFF},
		text_muted = {0x70, 0x70, 0x74, 0xFF},
		text_faint = {0xA3, 0xA2, 0xA7, 0xFF},
		accent = accent,
		accent_hover = color_mix(accent, draw.WHITE, 0.12),
		accent_down = color_mix(accent, {0, 0, 0, 255}, 0.14),
		on_accent = readable_on(accent),
		accent_text = readable_accent(accent, draw.WHITE, {0, 0, 0, 255}),
		focus_ring = accent,
		text_selection = color_alpha(accent, 0.3),
		caret = ink,
		danger = {0xC4, 0x2B, 0x1C, 0xFF},
		on_danger = draw.WHITE,
		danger_text = {0xB4, 0x23, 0x18, 0xFF},
		warning = {0x9A, 0x62, 0x00, 0xFF},
		success = {0x1E, 0x7E, 0x45, 0xFF},
		close_hover = {0xC4, 0x2B, 0x1C, 0xFF},
		close_down = {0xC4, 0x2B, 0x1C, 0xE0},
		on_close = draw.WHITE,
		scrim = {0x00, 0x00, 0x00, 0x33},
		shadow_near = {0x00, 0x00, 0x00, 0x1A},
		shadow_far = {0x00, 0x00, 0x00, 0x29},
		scrollbar = {0x00, 0x00, 0x00, 0x42},
		scrollbar_hover = {0x00, 0x00, 0x00, 0x80},
		tooltip = {0xFC, 0xFC, 0xFD, 0xFF},
		tooltip_border = {0x00, 0x00, 0x00, 0x24},
	}
}
