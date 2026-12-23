package ui

import "core:fmt"
import "core:math"

import "../draw"
import "../input"

ICON_ADD :: "\uE710"
ICON_CHECK :: "\uE73E"
ICON_CHEVRON_DOWN :: "\uE70D"
ICON_CHEVRON_RIGHT :: "\uE76C"
ICON_CLOSE :: "\uE8BB"
ICON_COPY :: "\uE8C8"
ICON_DELETE :: "\uE74D"
ICON_DEVICE :: "\uE7F4"
ICON_DONE :: "\uEC61"
ICON_EDIT :: "\uE70F"
ICON_EXPAND :: "\uE740"
ICON_FILTER :: "\uE71C"
ICON_FOLDER :: "\uE8B7"
ICON_GLOBE :: "\uE774"
ICON_INFO :: "\uE946"
ICON_KEYBOARD :: "\uE765"
ICON_LINK :: "\uE71B"
ICON_MENU :: "\uE700"
ICON_MORE :: "\uE712"
ICON_PAUSE :: "\uE769"
ICON_PICTURE :: "\uE8B9"
ICON_PLAY :: "\uE768"
ICON_REFRESH :: "\uE72C"
ICON_SEARCH :: "\uE721"
ICON_SETTINGS :: "\uE713"
ICON_TAG :: "\uE8EC"
ICON_WARNING :: "\uE7BA"

Tone :: enum u8 {
	Text,
	Strong,
	Muted,
	Faint,
	Accent,
	Danger,
	Warning,
	Success,
	On_Accent,
}

Button_Kind :: enum u8 {
	Secondary,
	Primary,
	Ghost,
	Destructive,
	Secondary_Destructive,
}

Pill_Kind :: enum u8 {
	Standard,
	Primary,
	Tag,
}

Tab_Action :: enum u8 {
	None,
	Close,
	Menu,
}

Image_Fit :: enum u8 {
	Cover,
	Contain,
	Stretch,
}

Combo_Signal :: struct {
	using signal: Signal,
	open:         bool,
	expanded:     bool,
}

Pill_Signal :: struct {
	using signal: Signal,
	remove:       bool,
}

Tab_Signal :: struct {
	using signal: Signal,
	close:        bool,
	menu:         bool,
}

Image_Style :: struct {
	size:   Vec2,
	uv:     [4]f32,
	fit:    Image_Fit,
	radius: f32,
	border: bool,
	glyph:  string,
}

@(private = "file")
DISABLED_OPACITY :: 0.4

@(private = "file")
CLOSE_GLYPH_SCALE :: 0.72

@(private = "file")
BUTTON_GLYPH :: 12

@(private = "file")
TOGGLE_WIDTH :: 34

@(private = "file")
TOGGLE_HEIGHT :: 20

@(private = "file")
PROGRESS_HEIGHT :: 4

@(private = "file")
SPIN_SECONDS :: 0.9

@(private = "file")
SLIDE_SECONDS :: 1.4

@(private = "file")
SLIDE_SHARE :: 0.35

@(private = "file")
TOOLTIP_WIDTH :: 320

@(private = "file")
DOT_SIDE :: 7

@(private = "file")
RINGED_DOT_SIDE :: 8

@(private = "file")
DOT_RING :: 1.5

@(private = "file")
Face :: struct {
	rest, hover, down: Color,
	stroke:            Color,
	ink:               Color,
	raised:            bool,
}

tone_color :: proc(c: ^Context, tone: Tone) -> Color {
	colors := &c.theme.colors
	switch tone {
	case .Text:
		return colors.text
	case .Strong:
		return colors.text_strong
	case .Muted:
		return colors.text_muted
	case .Faint:
		return colors.text_faint
	case .Accent:
		return colors.accent_text
	case .Danger:
		return colors.danger_text
	case .Warning:
		return colors.warning
	case .Success:
		return colors.success
	case .On_Accent:
		return colors.on_accent
	}
	return colors.text
}

label :: proc(
	c: ^Context,
	str: string,
	role := Text_Role.Body,
	tone := Tone.Text,
	options := Text_Options{},
	width := Size{},
) -> ^Box {
	b := words(c, str, role, tone_color(c, tone), options, width)
	if b.disabled do b.opacity = DISABLED_OPACITY
	box_describe(b, .Text, str)
	return b
}

icon :: proc(c: ^Context, glyph: string, size: f32 = 16, tone := Tone.Text) -> ^Box {
	b := glyph_box(c, glyph, size, tone_color(c, tone))
	if b.disabled do b.opacity = DISABLED_OPACITY
	return b
}

button :: proc(
	c: ^Context,
	id: Id,
	title: string,
	kind := Button_Kind.Secondary,
	glyph := "",
	disabled := false,
	busy := false,
	width := Size{},
) -> Signal {
	m := &c.theme.metrics
	style := Stack_Style {
		flags   = {.Clickable, .Focusable},
		width   = width,
		height  = dip(m.control_height),
		gap     = 7,
		pad     = pad_xy(12, 0),
		justify = .Center,
	}
	b := stack_box(c, id, .Row, style)
	b.disabled ||= disabled
	b.paint.radii = m.control_radius
	b.ring = .Outside
	s := signal(c, b)
	ink := face_apply(c, b, button_face(c, kind), s)
	box_describe(b, .Button, title, "", {.Busy} if busy else {})
	within(c, b)
	if busy {
		s.clicked, s.activated, s.double_clicked = false, false, false
	}
	switch {
	case busy && glyph != "":
		spin(c, 12, ink)
	case busy:
		wait := spin(c, 14, ink)
		wait.flags += {.Floating}
		wait.place = {
			at    = {0.5, 0.5},
			pivot = {0.5, 0.5},
		}
	case glyph != "":
		glyph_box(c, glyph, BUTTON_GLYPH, ink)
	}
	if title != "" {
		text := words(c, title, .Body, ink, {trim = .Ellipsis})
		if busy && glyph == "" do text.opacity = 0
	}
	return s
}

icon_button :: proc(
	c: ^Context,
	id: Id,
	glyph: string,
	tip: string,
	size: f32 = 0,
	combo: Maybe(input.Key_Combo) = nil,
	selected := false,
	dim := false,
	disabled := false,
	glyph_size: f32 = BUTTON_GLYPH,
) -> Signal {
	colors := &c.theme.colors
	side := size if size > 0 else c.theme.metrics.icon_button
	b := box(c, id, {.Clickable, .Focusable})
	b.disabled ||= disabled
	rest := colors.icon_dim if dim else colors.icon
	s := ghost_square(c, b, glyph, side, glyph_size, colors.text if selected else rest)
	if selected do b.paint.fill = colors.down
	if b.disabled do b.opacity = DISABLED_OPACITY
	b.ring = .Inside
	box_describe(b, .Button, tip, "", {.Selected} if selected else {})
	tooltip(c, s, tip, combo)
	return s
}

toggle :: proc(c: ^Context, id: Id, on: ^bool, name := "", disabled := false) -> (changed: bool) {
	b := box(c, id, {.Clickable, .Focusable})
	b.disabled ||= disabled
	b.width, b.height = dip(TOGGLE_WIDTH), dip(TOGGLE_HEIGHT)
	b.ring = .Outside
	s := signal(c, b)
	if s.clicked {
		on^ = !on^
		changed = true
	}
	colors := &c.theme.colors
	t := anim(c, b.id, 1 if on^ else 0, ANIM_NORMAL)
	track_off := color_alpha(colors.text, (0.2 if c.theme.dark else 0.28) + 0.08 * s.hot_t)
	track_on := color_mix(color_mix(colors.accent, colors.accent_hover, s.hot_t), colors.accent_down, s.down_t)
	b.paint.fill = color_mix(track_off, track_on, t)
	b.paint.radii = TOGGLE_HEIGHT / 2
	if b.disabled do b.opacity = DISABLED_OPACITY
	thumb := frame_new(c, Thumb)
	thumb^ = {t, s.down_t, color_mix(draw.WHITE, colors.on_accent, t)}
	b.draw_data = thumb
	b.draw = thumb_draw
	box_describe(b, .Toggle, name_or_parent(c, name), "On" if on^ else "Off", {.Checked} if on^ else {})
	return
}

combo_menu :: proc(id: Id) -> Id {
	return id_child(id, "menu")
}

combo :: proc(
	c: ^Context,
	id: Id,
	value: string,
	name := "",
	glyph := "",
	placeholder := "",
	width := Size{kind = .Fit, min = 132, max = 280},
	disabled := false,
) -> (
	out: Combo_Signal,
) {
	m := &c.theme.metrics
	colors := &c.theme.colors
	style := Stack_Style {
		flags  = {.Clickable, .Focusable},
		width  = width,
		height = dip(m.control_height),
		gap    = 8,
		pad    = {10, 0, 9, 0},
	}
	b := stack_box(c, id, .Row, style)
	b.disabled ||= disabled
	b.paint.radii = m.control_radius
	b.ring = .Outside
	out.signal = signal(c, b)
	out.expanded = overlay_is_open(c, combo_menu(b.id))
	face := button_face(c, .Secondary)
	if out.expanded do face.rest = face.hover
	ink := face_apply(c, b, face, out.signal)
	if !b.disabled && !out.expanded {
		out.open = out.clicked
		for want in ([?]input.Key_Combo{{key = .Down}, {.Down, {.Alt}}, {key = .F4}}) {
			if box_key(c, b, want, false) do out.open = true
		}
	}
	box_describe(b, .Combo, name_or_parent(c, name), value, {.Expanded} if out.expanded else {})
	within(c, b)
	if glyph != "" do glyph_box(c, glyph, 12, ink)
	empty := value == ""
	words(c, placeholder if empty else value, .Body, colors.text_muted if empty else ink, {trim = .Ellipsis}, fill())
	glyph_box(c, ICON_CHEVRON_DOWN, 9, color_mix(colors.icon, colors.text, out.hot_t))
	return
}

pill :: proc(
	c: ^Context,
	id: Id,
	title: string,
	glyph := "",
	kind := Pill_Kind.Standard,
	icon_only := false,
	removable := false,
	disabled := false,
) -> (
	out: Pill_Signal,
) {
	colors := &c.theme.colors
	height := c.theme.metrics.control_height
	side := height if icon_only else 0
	style := Stack_Style {
		flags   = {.Clickable, .Focusable},
		width   = dip(side) if icon_only else {},
		height  = dip(height),
		gap     = 7,
		pad     = {} if icon_only else {12, 0, 6 if removable else 12, 0},
		justify = .Center,
	}
	b := stack_box(c, id, .Row, style)
	b.disabled ||= disabled
	b.paint.radii = height / 2
	b.ring = .Outside
	out.signal = signal(c, b)
	face: Face
	switch kind {
	case .Standard:
		face = button_face(c, .Secondary)
	case .Primary:
		face = button_face(c, .Primary)
	case .Tag:
		tint := color_alpha(colors.accent, 0.2 if c.theme.dark else 0.12)
		face = {
			rest  = tint,
			hover = color_alpha(colors.accent, 0.3 if c.theme.dark else 0.18),
			down  = tint,
			ink   = colors.text,
		}
	}
	ink := face_apply(c, b, face, out.signal)
	box_describe(b, .Pill, title)
	if removable && !b.disabled {
		out.remove = box_key(c, b, {key = .Delete}, false) || box_key(c, b, {key = .Backspace}, false)
	}
	within(c, b)
	if glyph != "" do glyph_box(c, glyph, 12, ink)
	if !icon_only do words(c, title, .Body, ink, {trim = .Ellipsis})
	if removable {
		x := box(c, id_child(b.id, "remove"), {.Clickable, .Keep_Focus})
		quiet := color_mix(colors.text_muted, ink, out.hot_t)
		sx := ghost_square(c, x, ICON_CLOSE, 18, 12, quiet)
		x.paint.radii = 9
		remove := fmt.aprintf("Remove “%s”", title, allocator = c.allocator)
		box_describe(x, .Button, remove)
		tooltip(c, sx, remove)
		if sx.clicked do out.remove = true
	}
	return
}

tab_action :: proc(id: Id) -> Id {
	return id_child(id, "action")
}

tab_pill :: proc(
	c: ^Context,
	id: Id,
	title: string,
	glyph := "",
	tile := Color{},
	selected := false,
	action := Tab_Action.None,
	unread := false,
	width := Size{kind = .Fit, min = 96, max = 240},
) -> (
	out: Tab_Signal,
) {
	colors := &c.theme.colors
	style := Stack_Style {
		flags  = {.Clickable, .Focusable, .Context_Menu},
		width  = width,
		height = dip(30),
		gap    = 8,
		pad    = {10, 0, 12 if action == .None else 5, 0},
	}
	b := stack_box(c, id, .Row, style)
	b.ring = .Inside
	b.paint.radii = c.theme.metrics.pill_radius
	out.signal = signal(c, b)
	lit := anim(c, b.id, 1 if selected else 0, ANIM_FAST)
	hover := color_mix(color_alpha(colors.hover, out.hot_t), colors.down, out.down_t)
	b.paint.fill = color_mix(hover, colors.selected, lit)
	b.paint.stroke = color_alpha(colors.selected_border, lit)
	b.paint.stroke_width = 1
	if !c.theme.dark do b.paint.shadows[0] = {color_alpha(colors.shadow_near, lit), 4, {0, 1}, 0}
	box_describe(b, .Tab, title, "", {.Selected} if selected else {})
	ink := color_mix(color_mix(colors.text_muted, colors.text, 0.5), colors.text, max(lit, out.hot_t))
	within(c, b)
	if glyph != "" {
		square := box(c)
		square.width, square.height = dip(20), dip(20)
		square.paint = {
			fill  = tile,
			radii = 5,
		}
		on_tile := draw.WHITE
		if tile[3] == 0 {
			square.paint.fill = colors.control
			square.paint.stroke = colors.control_border
			square.paint.stroke_width = 1
			on_tile = ink
		}
		box_text(c, square, glyph, c.theme.text[.Icon_Small], on_tile, {align = .Center})
		if unread {
			within(c, square)
			dot := badge_dot(c)
			dot.flags += {.Floating}
			dot.place = {
				at    = {1, 0},
				pivot = {0.5, 0.5},
			}
		}
	}
	words(c, title, .Body, ink, {trim = .Ellipsis}, fill())
	if action != .None {
		x := box(c, tab_action(b.id), {.Clickable, .Keep_Focus})
		quiet := color_mix(colors.icon_dim, colors.icon, max(lit, out.hot_t))
		sx := ghost_square(c, x, ICON_CLOSE if action == .Close else ICON_MORE, 22, 12, quiet)
		tip := "Close" if action == .Close else "More"
		box_describe(x, .Button, tip)
		tooltip(c, sx, tip)
		out.close = action == .Close && sx.clicked
		out.menu = action == .Menu && sx.clicked
	}
	if action == .Close && out.middle_clicked do out.close = true
	return
}

keycap :: proc(c: ^Context, combo: input.Key_Combo) -> ^Box {
	b := stack_box(c, 0, .Row, {gap = 3})
	box_describe(b, .Text, input.key_label(combo, c.allocator))
	within(c, b)
	MOD_NAMES := [input.Mod]string {
		.Ctrl  = "Ctrl",
		.Shift = "Shift",
		.Alt   = "Alt",
		.Win   = input.WIN_NAME,
	}
	for mod in ([?]input.Mod{.Ctrl, .Alt, .Shift, .Win}) {
		if mod in combo.mods do keycap_text(c, MOD_NAMES[mod])
	}
	keycap_text(c, input.key_label({key = combo.key}, c.allocator))
	return b
}

keycap_text :: proc(c: ^Context, str: string) -> ^Box {
	colors := &c.theme.colors
	b := words(c, str, .Caption, colors.text, {align = .Center}, fit(min = 20))
	if b.disabled do b.opacity = DISABLED_OPACITY
	b.height = dip(18)
	b.pad = pad_xy(5, 0)
	b.paint = {
		fill         = color_alpha(colors.text, 0.08),
		stroke       = color_alpha(colors.text, 0.14),
		stroke_width = 1,
		radii        = 4,
	}
	return b
}

spinner :: proc(c: ^Context, size: f32 = 16, tone := Tone.Muted) -> ^Box {
	b := spin(c, size, tone_color(c, tone))
	box_describe(b, .Progress, name_or_parent(c, ""), "", {.Busy})
	return b
}

progress :: proc(c: ^Context, id: Id, value: Maybe(f32), name := "", width := Size{kind = .Fill}) -> ^Box {
	colors := &c.theme.colors
	b := box(c, id)
	b.width, b.height = width, dip(PROGRESS_HEIGHT)
	b.paint.fill = color_alpha(colors.text, 0.12)
	b.paint.radii = PROGRESS_HEIGHT / 2
	if b.disabled do b.opacity = DISABLED_OPACITY
	bar := frame_new(c, Bar)
	bar.color = colors.accent
	b.draw_data = bar
	share, known := value.?
	share = clamp(share, 0, 1)
	if known {
		bar.share = anim(c, b.id, share, ANIM_NORMAL)
		percentage := fmt.aprintf("%d%%", int(math.round(share * 100)), allocator = c.allocator)
		box_describe(b, .Progress, name_or_parent(c, name), percentage)
	} else {
		bar.sliding = true
		bar.moving = !anim_off(c)
		box_describe(b, .Progress, name_or_parent(c, name), "", {.Busy})
	}
	b.draw = bar_draw
	return b
}

image :: proc(
	c: ^Context,
	id: Id,
	texture: draw.Texture,
	ready: bool,
	width, height: Size,
	style := Image_Style{},
	name := "",
) -> ^Box {
	colors := &c.theme.colors
	b := box(c, id)
	b.width, b.height = width, height
	b.paint.radii = style.radius
	shown := anim(c, b.id, 1 if ready else 0, ANIM_NORMAL)
	b.paint.fill = color_alpha(colors.text, 0.07 * (1 - shown))
	if style.glyph != "" && shown < 1 {
		box_text(c, b, style.glyph, glyph_style(style.glyph, 16), color_alpha(colors.text_faint, 1 - shown), {align = .Center})
	}
	picture := frame_new(c, Picture)
	picture^ = {
		texture = texture,
		style   = style,
		shown   = shown if ready else 0,
	}
	if style.border do picture.border = color_alpha(colors.text, 0.12)
	b.draw_data = picture
	b.draw = picture_draw
	box_describe(b, .Image, name, "", {} if ready else {.Busy})
	return b
}

image_place :: proc(box: Rect, size: Vec2, uv: [4]f32, mode: Image_Fit) -> (Rect, [4]f32) {
	uv := uv
	if uv == {} do uv = {0, 0, 1, 1}
	if mode == .Stretch || size.x <= 0 || size.y <= 0 || rect_empty(box) do return box, uv
	if mode == .Contain {
		k := min(box.w / size.x, box.h / size.y)
		w, h := max(math.round(size.x * k), 1), max(math.round(size.y * k), 1)
		return {box.x + math.floor((box.w - w) / 2), box.y + math.floor((box.h - h) / 2), w, h}, uv
	}
	k := max(box.w / size.x, box.h / size.y)
	seen := Vec2{box.w / (size.x * k), box.h / (size.y * k)}
	whole := Vec2{uv[2] - uv[0], uv[3] - uv[1]}
	cut := whole * (1 - seen) / 2
	return box, {uv[0] + cut.x, uv[1] + cut.y, uv[2] - cut.x, uv[3] - cut.y}
}

tooltip :: proc(
	c: ^Context,
	s: Signal,
	str: string,
	combo: Maybe(input.Key_Combo) = nil,
	side := Side.Below,
) -> (
	shown: bool,
) {
	if s.box == nil || str == "" || !tooltip_due(c, s.box) do return false
	colors := &c.theme.colors
	style := Float_Style {
		axis = .Row,
		gap = 8,
		pad = {9, 5, 9, 6},
		width = fit(max = TOOLTIP_WIDTH),
		layer = .Tooltip,
		anchor = anchor_box(s.box.id, side, .Center, 6),
		enter = ANIM_ENTER,
		exit = ANIM_EXIT,
		inert = true,
		paint = {
			fill = colors.tooltip,
			stroke = colors.tooltip_border,
			stroke_width = 1,
			radii = c.theme.metrics.control_radius,
			shadows = {{colors.shadow_near, 10, {0, 3}, 0}, {}},
		},
	}
	tip := float(c, id_child(s.box.id, "tooltip"), style)
	box_describe(tip, .Tooltip, str)
	words(c, str, .Body, colors.text, {wrap = .Word})
	if keys, set := combo.?; set {
		words(c, input.key_label(keys, c.allocator), .Body, colors.text_muted, {})
	}
	return true
}

separator :: proc(c: ^Context, length := Size{}) -> ^Box {
	upright := parent_box(c).axis == .Row
	length := length
	if length == {} do length = dip(16) if upright else fill()
	b := box(c)
	b.width, b.height = hairline(c), length
	if !upright do b.width, b.height = b.height, b.width
	b.paint.fill = c.theme.colors.divider
	box_describe(b, .Separator, "")
	return b
}

badge :: proc(c: ^Context, str: string, tone := Tone.Muted) -> ^Box {
	colors := &c.theme.colors
	fill := color_alpha(colors.text, 0.1)
	ink := colors.text
	#partial switch tone {
	case .Accent:
		fill, ink = colors.accent, colors.on_accent
	case .Danger:
		fill, ink = colors.danger, colors.on_danger
	case .Warning, .Success:
		ink = tone_color(c, tone)
		fill = color_alpha(ink, 0.16)
	}
	b := box(c)
	b.width = fit(min = 16)
	style := c.theme.text[.Caption]
	style.weight = 600
	style.tabular = true
	box_text(c, b, str, style, ink, {align = .Center})
	b.height = dip(16)
	b.pad = pad_xy(5, 0)
	b.paint.fill = fill
	b.paint.radii = 8
	if b.disabled do b.opacity = DISABLED_OPACITY
	box_describe(b, .Text, str)
	return b
}

badge_dot :: proc(c: ^Context, tone := Tone.Accent, ring := Color{}) -> ^Box {
	b := box(c)
	side := f32(DOT_SIDE)
	b.paint.fill = tone_color(c, tone)
	if ring[3] > 0 {
		side = RINGED_DOT_SIDE + 2 * DOT_RING
		b.paint.stroke = ring
		b.paint.stroke_width = DOT_RING
	}
	b.width, b.height = dip(side), dip(side)
	b.paint.radii = side / 2
	return b
}

@(deferred_out = pop)
settings_row :: proc(c: ^Context, id: Id, title: string, detail := "", glyph := "", disabled := false) -> ^Box {
	colors := &c.theme.colors
	b := stack_box(c, id, .Row, {width = fill(), height = fit(min = 44), gap = 14, pad = pad_xy(12, 7)})
	b.disabled ||= disabled
	box_describe(b, .Group, title, detail)
	push(c, b)
	dim := f32(DISABLED_OPACITY) if b.disabled else 1
	if glyph != "" do glyph_box(c, glyph, 16, colors.text).opacity = dim
	column(c, 0, {width = fill(), gap = 1})
	words(c, title, .Body, colors.text, {trim = .Ellipsis}).opacity = dim
	if detail != "" do words(c, detail, .Caption, colors.text_muted, {wrap = .Word}).opacity = dim
	return b
}

@(private = "file")
Thumb :: struct {
	t, down: f32,
	color:   Color,
}

@(private = "file")
Arc :: struct {
	color:  Color,
	moving: bool,
}

@(private = "file")
Bar :: struct {
	color:   Color,
	share:   f32,
	sliding: bool,
	moving:  bool,
}

@(private = "file")
Picture :: struct {
	texture: draw.Texture,
	style:   Image_Style,
	border:  Color,
	shown:   f32,
}

@(private = "file")
name_or_parent :: proc(c: ^Context, name: string) -> string {
	return name if name != "" else parent_box(c).name
}

@(private = "file")
words :: proc(
	c: ^Context,
	str: string,
	role: Text_Role,
	color: Color,
	options := Text_Options{},
	width := Size{},
) -> ^Box {
	b := box(c)
	b.width = width
	box_text(c, b, str, c.theme.text[role], color, options)
	return b
}

@(private = "file")
glyph_box :: proc(c: ^Context, glyph: string, size: f32, color: Color) -> ^Box {
	b := box(c)
	b.width, b.height = dip(size), dip(size)
	box_text(c, b, glyph, glyph_style(glyph, size), color, {align = .Center})
	return b
}

@(private = "file")
glyph_style :: proc(glyph: string, size: f32) -> Text_Style {
	size := size * CLOSE_GLYPH_SCALE if glyph == ICON_CLOSE else size
	return {family = .Icon, size = size, weight = 400, line_height = size}
}

@(private = "file")
ghost_square :: proc(c: ^Context, b: ^Box, glyph: string, side, size: f32, ink: Color) -> Signal {
	colors := &c.theme.colors
	s := signal(c, b)
	b.width, b.height = dip(side), dip(side)
	b.paint.radii = c.theme.metrics.control_radius
	b.paint.fill = color_mix(color_alpha(colors.hover, s.hot_t), colors.down, s.down_t)
	box_text(c, b, glyph, glyph_style(glyph, size), color_mix(ink, colors.text, s.hot_t), {align = .Center})
	return s
}

@(private = "file")
button_face :: proc(c: ^Context, kind: Button_Kind) -> Face {
	colors := &c.theme.colors
	switch kind {
	case .Primary:
		return {colors.accent, colors.accent_hover, colors.accent_down, {}, colors.on_accent, false}
	case .Destructive:
		return {
			rest = colors.danger,
			hover = color_mix(colors.danger, draw.WHITE, 0.1),
			down = color_mix(colors.danger, {0, 0, 0, 255}, 0.12),
			ink = colors.on_danger,
		}
	case .Ghost:
		return {{}, colors.hover, colors.down, {}, colors.text, false}
	case .Secondary, .Secondary_Destructive:
	}
	return {
		colors.control,
		colors.control_hover,
		colors.control_down,
		colors.control_border,
		colors.danger_text if kind == .Secondary_Destructive else colors.text,
		!c.theme.dark,
	}
}

@(private = "file")
face_apply :: proc(c: ^Context, b: ^Box, face: Face, s: Signal) -> Color {
	b.paint.fill = color_mix(color_mix(face.rest, face.hover, s.hot_t), face.down, s.down_t)
	b.paint.stroke = face.stroke
	b.paint.stroke_width = 1
	if face.raised do b.paint.shadows[0] = {color_alpha({0, 0, 0, 0x14}, 1 - s.down_t), 2, {0, 1}, 0}
	if b.disabled do b.opacity = DISABLED_OPACITY
	return face.ink
}

@(private = "file")
spin :: proc(c: ^Context, size: f32, color: Color) -> ^Box {
	b := box(c)
	b.width, b.height = dip(size), dip(size)
	arc := frame_new(c, Arc)
	arc^ = {color, !anim_off(c)}
	b.draw_data = arc
	b.draw = arc_draw
	return b
}

@(private = "file")
in_view :: proc(b: ^Box, l: ^draw.List) -> bool {
	e := l.clip.edges
	return !rect_empty(rect_intersect(b.rect, {e[0], e[1], e[2] - e[0], e[3] - e[1]}))
}

@(private = "file")
turn :: proc(c: ^Context, seconds: f64) -> f32 {
	return f32(math.mod(c.now, seconds) / seconds)
}

@(private = "file")
thumb_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	thumb := (^Thumb)(b.draw_data)
	inset := px(c, 3)
	side := b.rect.h - 2 * inset
	width := side + px(c, 3) * thumb.down
	travel := b.rect.w - 2 * inset - width
	r := Rect{b.rect.x + inset + travel * thumb.t, b.rect.y + inset, width, side}
	draw.shadow(l, r, side / 2, 2 * c.scale, {0, c.scale}, {0, 0, 0, 0x33})
	draw.rect(l, r, thumb.color, side / 2)
}

@(private = "file")
arc_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	arc := (^Arc)(b.draw_data)
	t: f32
	if arc.moving && in_view(b, l) {
		t = turn(c, SPIN_SECONDS)
		keep_animating(c)
	}
	center := Vec2{b.rect.x + b.rect.w / 2, b.rect.y + b.rect.h / 2}
	radius := b.rect.w / 2
	width := max(b.rect.w / 8, 1.5 * c.scale)
	draw.arc(l, center, radius, width, 0, math.TAU, color_alpha(arc.color, 0.22))
	draw.arc(l, center, radius, width, math.TAU * (t - 0.25), math.TAU * 0.3, arc.color)
}

@(private = "file")
bar_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	bar := (^Bar)(b.draw_data)
	r := b.rect
	radius := r.h / 2
	if bar.sliding {
		t := f32(0.5)
		if bar.moving && in_view(b, l) {
			t = turn(c, SLIDE_SECONDS)
			keep_animating(c)
		}
		t = t * t * (3 - 2 * t)
		width := r.w * SLIDE_SHARE
		draw.push_clip(l, r, radius)
		draw.rect(l, {r.x - width + (r.w + width) * t, r.y, width, r.h}, bar.color, radius)
		draw.pop_clip(l)
		return
	}
	if bar.share <= 0 do return
	r.w = max(r.w * bar.share, r.h)
	draw.rect(l, r, bar.color, radius)
}

@(private = "file")
picture_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	picture := (^Picture)(b.draw_data)
	if picture.shown <= 0 do return
	style := &picture.style
	r, uv := image_place(b.rect, style.size, style.uv, style.fit)
	draw.push_opacity(l, picture.shown)
	draw.image(
		l,
		r,
		picture.texture,
		uv,
		style.radius * c.scale,
		stroke = picture.border,
		stroke_width = stroke_px(c, 1) if style.border else 0,
	)
	draw.pop_opacity(l)
}
