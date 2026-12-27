package ui

import "core:math"
import "core:strings"

import "../draw"
import "../input"
import txt "../text"

Field_Look :: enum u8 {
	Boxed,
	Quiet,
	Bare,
}

Field_Style :: struct {
	name:               string,
	placeholder:        string,
	icon:               string,
	hint:               string,
	note:               string,
	error:              string,
	width:              Size,
	height:             Size,
	text:               Text_Role,
	weight:             u16,
	align:              txt.Align,
	radius:             Maybe(f32),
	look:               Field_Look,
	invalid:            bool,
	disabled:           bool,
	read_only:          bool,
	keep_message_space: bool,
}

Field_Signal :: struct {
	using signal: Signal,
	changed:      bool,
	submitted:    bool,
	cancelled:    bool,
	cleared:      bool,
}

Field_Action :: enum u8 {
	Undo,
	Redo,
	Cut,
	Copy,
	Paste,
	Delete,
	Select_All,
}

Field_Action_Info :: struct {
	title: string,
	combo: input.Key_Combo,
}

@(rodata)
FIELD_ACTIONS := [Field_Action]Field_Action_Info {
	.Undo       = {"Undo", {.Z, {.Ctrl}}},
	.Redo       = {"Redo", {.Y, {.Ctrl}}},
	.Cut        = {"Cut", {.X, {.Ctrl}}},
	.Copy       = {"Copy", {.C, {.Ctrl}}},
	.Paste      = {"Paste", {.V, {.Ctrl}}},
	.Delete     = {"Delete", {.Delete, {}}},
	.Select_All = {"Select All", {.A, {.Ctrl}}},
}

Rename_Signal :: struct {
	using field: Field_Signal,
	started:     bool,
	name:        string,
}

Recorder_Answer :: enum u8 {
	Record,
	Cancel,
	Clear,
	Reject,
}

Recorder_Reject :: enum u8 {
	None,
	Modifiers_Only,
	Unknown_Key,
	Refused,
}

Recorder_Style :: struct {
	name:        string,
	placeholder: string,
	prompt:      string,
	width:       Size,
	judge:       proc(combo: input.Key_Combo) -> Recorder_Answer,
	can_reset:   bool,
	warning:     bool,
	disabled:    bool,
}

Recorder_Signal :: struct {
	using signal: Signal,
	recording:    bool,
	started:      bool,
	recorded:     Maybe(input.Key_Combo),
	cleared:      bool,
	cancelled:    bool,
	reset:        bool,
	rejected:     Recorder_Reject,
	attempt:      input.Key_Combo,
}

@(private = "file")
GLYPH_SEARCH :: "\uE721"
@(private = "file")
GLYPH_CLEAR :: "\uE711"
@(private = "file")
GLYPH_ERROR :: "\uE783"
@(private = "file")
GLYPH_RENAME :: "\uE70F"
@(private = "file")
GLYPH_RESET :: "\uE7A7"

@(private = "file")
EDITOR_HEIGHT :: 120
@(private = "file")
EDITOR_INSET :: 6
@(private = "file")
BARE_BAR_OUTSIDE :: 8
@(private = "file")
RECORDER_WIDTH :: 148
@(private = "file")
RENAME_MIN_WIDTH :: 160
@(private = "file")
RENAME_MAX_WIDTH :: 320
@(private = "file")
STEM_EXTENSION_LIMIT :: 5
@(private = "file")
REVEAL_TRIES :: 2
@(private = "file")
AUTOSCROLL_STEP_LIMIT :: 0.05
@(private = "file")
SHAKE_SECONDS :: 0.32
@(private = "file")
DISABLED_FADE :: 0.4

@(private = "file")
Field_Channel :: enum u32 {
	Focus = 0x7E01,
	Shown,
	Message,
	Shake,
}

@(private = "file")
Field_Kind :: enum u8 {
	Line,
	Search,
	Rename,
	Editor,
}

@(private = "file")
Field_View :: struct {
	scroll:  f32,
	limit:   f32,
	shift:   f32,
	caret:   Rect,
	reveal:  int,
	ticked:  f64,
	pending: bit_set[Field_Action],
	editing: bool,
}

@(private = "file")
Recorder_View :: struct {
	recording: bool,
	held:      input.Mods,
	bare:      bool,
}

@(private = "file")
Field :: struct {
	kind:    Field_Kind,
	style:   Field_Style,
	box:     ^Box,
	edit:    ^txt.Edit,
	view:    ^Field_View,
	params:  txt.Params,
	area:    Id,
	content: Id,
}

@(private = "file")
Shape :: struct {
	display: txt.Edit_Display,
	layout:  ^txt.Layout,
	caret:   Rect,
}

text_field :: proc(c: ^Context, e: ^txt.Edit, style := Field_Style{}, id: Id_Key = nil) -> Field_Signal {
	id := key_id(c, id, pointer_id(c, e))
	return field_build(c, id, e, style, .Line)
}

text_editor :: proc(c: ^Context, e: ^txt.Edit, style := Field_Style{}, id: Id_Key = nil) -> Field_Signal {
	id := key_id(c, id, pointer_id(c, e))
	return field_build(c, id, e, style, .Editor)
}

search_field :: proc(
	c: ^Context,
	e: ^txt.Edit,
	placeholder := "Search",
	style := Field_Style{},
	id: Id_Key = nil,
) -> Field_Signal {
	id := key_id(c, id, pointer_id(c, e))
	style := style
	style.placeholder = placeholder
	if style.icon == "" do style.icon = GLYPH_SEARCH
	return field_build(c, id, e, style, .Search)
}

rename_field :: proc(
	c: ^Context,
	id: Id,
	e: ^txt.Edit,
	name: string,
	editing: ^bool,
	style := Field_Style{},
) -> (
	out: Rename_Signal,
) {
	style := style
	if style.name == "" do style.name = "Name"
	if style.width == {} do style.width = fit(RENAME_MIN_WIDTH, RENAME_MAX_WIDTH)
	view := data(c, id, Field_View)
	if !editing^ {
		view.editing = false
		idle := style
		idle.error = ""
		stack := message_stack(c, idle, style.width, style.height)
		s := rename_label(c, id, name, style)
		if stack != nil {
			field_message(c, id, idle)
			pop(stack)
		}
		out.signal = s
		if !s.clicked do return
		editing^ = true
		c.rebuild = true
		return
	}
	if !view.editing {
		view.editing = true
		view.reveal = REVEAL_TRIES
		txt.edit_set_text(e, name)
		e.anchor = 0
		e.cursor = stem_length(txt.edit_text(e))
		focus(c, id)
		out.started = true
	}
	out.field = field_build(c, id, e, style, .Rename)
	if out.focus_lost && !out.cancelled do out.submitted = true
	if out.submitted {
		out.name = frame_string(c, strings.trim_space(txt.edit_text(e)))
		if out.name == "" || out.name == name {
			out.submitted = false
			out.cancelled = true
		}
	}
	if out.cancelled {
		editing^ = false
		c.rebuild = true
	}
	return
}

field_perform :: proc(c: ^Context, id: Id, action: Field_Action) {
	data(c, id, Field_View).pending += {action}
	c.rebuild = true
}

field_can :: proc(e: ^txt.Edit, action: Field_Action, read_only := false) -> bool {
	selected := e.cursor != e.anchor
	switch action {
	case .Undo:
		return !read_only && txt.edit_can_undo(e)
	case .Redo:
		return !read_only && txt.edit_can_redo(e)
	case .Cut, .Delete:
		return !read_only && selected
	case .Copy:
		return selected
	case .Paste:
		return !read_only
	case .Select_All:
		return len(e.buf) > 0
	}
	return false
}

key_recorder :: proc(
	c: ^Context,
	id: Id,
	current: Maybe(input.Key_Combo),
	style := Recorder_Style{},
) -> (
	out: Recorder_Signal,
) {
	colors := &c.theme.colors
	m := &c.theme.metrics
	view := data(c, id, Recorder_View)
	line := row_begin(c, {flags = {.Block}, gap = 4, height = dip(m.control_height)}, id = id_child(id, "line"))
	defer pop(line)
	line.disabled ||= style.disabled
	{
		slot := row_begin(c, {width = dip(22), height = dip(22)})
		defer pop(slot)
		slot.disabled = line.disabled
		shown := style.can_reset && !view.recording && (mouse_over(c, line.id) || c.focus == id && c.focus_ring)
		if style.can_reset && field_button(c, "reset", "Use Default", GLYPH_RESET, 22, shown) {
			out.reset = true
		}
	}

	b := row_begin(
		c,
		{
			flags = {.Clickable, .Focusable, .Context_Menu},
			width = style.width if style.width != {} else dip(RECORDER_WIDTH),
			height = fill(),
			pad = pad_xy(10, 0),
			justify = .Center,
		},
		id = id,
	)
	defer pop(b)
	if b.disabled do b.opacity = DISABLED_FADE
	s := signal(c, b)
	out.signal = s
	if s.clicked {
		view.held = {}
		view.bare = false
		if view.recording {
			view.recording = false
			out.cancelled = true
		} else {
			view.recording = true
			out.started = true
			focus(c, b.id, c.focus_ring)
		}
	}
	if view.recording && (c.focus != b.id || !c.frame.window_active || b.disabled || out.reset) {
		view.recording = false
		out.cancelled = !out.reset
	}
	if view.recording do recorder_keys(c, b, view, style, &out)
	if view.recording do b.flags += {.Raw_Keys}
	out.recording = view.recording

	label := style.placeholder if style.placeholder != "" else "Record Shortcut"
	ink := colors.text
	combo, has_combo := current.?
	if recorded, fresh := out.recorded.?; fresh {
		combo, has_combo = recorded, true
	} else if out.cleared {
		has_combo = false
	}
	switch {
	case view.recording:
		label = mods_label(c, view.held) if view.held != {} else (style.prompt if style.prompt != "" else "Press keys…")
		ink = colors.accent_text
	case has_combo:
		label = input.key_label(combo, c.allocator)
	}

	lit := anim(c, b.id, 1 if view.recording else 0, ANIM_FAST, u32(Field_Channel.Focus))
	rest := colors.control if has_combo else color_alpha(colors.control, 0)
	fill_color := color_mix(color_mix(rest, colors.control_hover, s.hot_t), colors.control_down, s.down_t)
	border := colors.warning if style.warning else color_mix(colors.control_border, colors.field_border, s.hot_t)
	b.ring = .None if view.recording else .Inside
	b.paint = {
		fill         = color_mix(fill_color, color_alpha(colors.accent, 0.14), lit),
		stroke       = color_mix(border, colors.focus_ring, lit),
		stroke_width = 1.5 if view.recording else 1,
		radii        = m.control_radius,
	}
	if t, running := timeline(c, b.id, u32(Field_Channel.Shake)); running {
		sway := math.sin(t * math.PI * 5) * (1 - t) * 4
		b.pad[0] += sway
		b.pad[2] -= sway
		b.paint.stroke = color_mix(colors.danger, b.paint.stroke, t)
	}
	text := box(c)
	box_text(c, text, label, c.theme.text[.Body], ink, {trim = .Ellipsis})
	box_describe(
		b,
		.Key_Recorder,
		style.name if style.name != "" else "Shortcut",
		label if view.recording || has_combo else "",
		{.Busy} if view.recording else {},
	)
	return
}

@(private = "file")
recorder_keys :: proc(c: ^Context, b: ^Box, view: ^Recorder_View, style: Recorder_Style, out: ^Recorder_Signal) {
	it := inputs(c, b)
	for q in input_next(&it) {
		e, is_key := q.event.(input.Key_Event)
		if !is_key {
			q.used = true
			continue
		}
		if input.key_is_modifier(e.key) {
			q.used = true
			view.held = e.mods + mod_of(e.key) if e.down else e.mods - mod_of(e.key)
			if e.down do view.bare = true
			if !e.down && view.held == {} && view.bare {
				view.bare = false
				out.rejected = .Modifiers_Only
				out.attempt = {}
			}
			continue
		}
		if !e.down {
			q.used = true
			continue
		}
		key_use(c, it.index - 1)
		if e.repeat do continue
		combo := input.Key_Combo{e.key, e.mods}
		view.held = e.mods
		view.bare = false
		out.attempt = combo
		answer := Recorder_Answer.Reject
		reason := Recorder_Reject.Refused
		switch {
		case input.key_name(e.key) == "":
			reason = .Unknown_Key
		case style.judge != nil:
			answer = style.judge(combo)
		case:
			answer = .Cancel if combo == {key = .Escape} else .Record
		}
		switch answer {
		case .Record:
			out.recorded = combo
		case .Cancel:
			out.cancelled = true
		case .Clear:
			out.cleared = true
		case .Reject:
			out.rejected = reason
			timeline_start(c, b.id, SHAKE_SECONDS, u32(Field_Channel.Shake))
			continue
		}
		view.recording = false
		view.held = {}
		return
	}
}

@(private = "file")
mod_of :: proc(key: input.Key) -> input.Mods {
	#partial switch key {
	case .Ctrl:
		return {.Ctrl}
	case .Shift:
		return {.Shift}
	case .Alt:
		return {.Alt}
	case .Left_Win, .Right_Win:
		return {.Win}
	}
	return {}
}

@(private = "file")
mods_label :: proc(c: ^Context, mods: input.Mods) -> string {
	b := strings.builder_make(c.allocator)
	if .Ctrl in mods do strings.write_string(&b, "Ctrl+")
	if .Alt in mods do strings.write_string(&b, "Alt+")
	if .Shift in mods do strings.write_string(&b, "Shift+")
	if .Win in mods do strings.write_string(&b, input.WIN_NAME + "+")
	strings.write_string(&b, "…")
	return strings.to_string(b)
}

@(private = "file")
field_button :: proc(c: ^Context, key, name, glyph: string, side: f32, shown: bool) -> bool {
	colors := &c.theme.colors
	b := box(c, id(c, key), {.Clickable, .Keep_Focus, .No_Tab})
	b.disabled ||= !shown
	b.opacity = anim(c, b.id, 1 if shown else 0, ANIM_NORMAL, u32(Field_Channel.Shown))
	b.width, b.height = dip(side), dip(side)
	b.cursor = .Arrow
	s := signal(c, b)
	b.paint.radii = 4
	b.paint.fill = color_mix(color_alpha(colors.hover, s.hot_t), colors.down, s.down_t)
	style := c.theme.text[.Icon_Small]
	style.size = 10
	box_text(c, b, glyph, style, color_mix(colors.icon, colors.text, s.hot_t), {align = .Center})
	if shown do box_describe(b, .Button, name)
	return s.clicked
}

@(private = "file")
rename_label :: proc(c: ^Context, id: Id, name: string, style: Field_Style) -> Signal {
	colors := &c.theme.colors
	m := &c.theme.metrics
	b := row_begin(
		c,
		{
			flags = {.Clickable, .Focusable, .Context_Menu},
			width = fit(0, style.width.max) if style.width.kind == .Fit else style.width,
			height = style.height if style.height != {} else dip(m.control_height),
			gap = 6,
			pad = pad_xy(9, 0),
			paint = {radii = style.radius.? or_else m.control_radius},
		},
		id = id,
	)
	defer pop(b)
	if style.align == .Center do b.justify = .Center
	b.disabled ||= style.disabled
	b.ring = .Inside
	s := signal(c, b)
	b.paint.fill = color_mix(color_alpha(colors.hover, s.hot_t), colors.down, s.down_t)
	pencil := c.theme.text[.Icon_Small]
	pencil.size = 11
	if style.align == .Center do spacer(c, dip(pencil.size))
	text := box(c)
	if style.width.kind != .Fit && style.align != .Center do text.width = fill()
	box_text(c, text, name, field_text_style(c, style), colors.text_strong, {trim = .Ellipsis})
	mark := box(c)
	mark.opacity = max(s.hot_t, 1 if s.focus_visible else 0)
	box_text(c, mark, GLYPH_RENAME, pencil, colors.icon)
	box_describe(b, .Button, style.name, name)
	return s
}

@(private = "file")
stem_length :: proc(name: string) -> int {
	dot := strings.last_index_byte(name, '.')
	extension := len(name) - dot - 1
	if dot <= 0 || extension < 1 || extension > STEM_EXTENSION_LIMIT do return len(name)
	return dot
}

@(private = "file")
field_build :: proc(
	c: ^Context,
	id: Id,
	e: ^txt.Edit,
	style: Field_Style,
	kind: Field_Kind,
) -> (
	out: Field_Signal,
) {
	m := &c.theme.metrics
	width := style.width if style.width != {} else fill()
	height := style.height
	if height == {} do height = dip(EDITOR_HEIGHT if kind == .Editor else m.control_height)

	stack := message_stack(c, style, width, height)
	defer if stack != nil do pop(stack)
	if stack != nil && width.kind != .Fit do width = fill()

	f := frame_new(c, Field)
	f.kind = kind
	f.style = style
	f.edit = e
	f.params = field_params(c, f)
	b := stack_box(c, id, .Column if kind == .Editor else .Row, {width = width, height = height, gap = 7})
	b.flags = {.Focusable, .Text_Input, .Context_Menu}
	b.disabled ||= style.disabled
	b.cursor = .IBeam
	f.box = b
	f.view = data(c, b.id, Field_View)
	f.area = id_child(b.id, "area")
	f.content = id_child(b.id, "content") if kind == .Editor else f.area

	out.signal = signal(c, b)
	field_focus(c, f, &out)
	field_mouse(c, f, &out)
	field_actions(c, f, &out)
	field_keys(c, f, &out)
	field_paint(c, f, out)

	push(c, b)
	if kind == .Editor do editor_body(c, f)
	else do line_body(c, f, &out)
	pop(b)
	if kind == .Editor && f.view.reveal > 0 do editor_reveal(c, f)

	name := style.name if style.name != "" else style.placeholder
	box_describe(b, .Text_Field, name, txt.edit_text(e))
	if stack != nil do field_message(c, b.id, style)
	return
}

@(private = "file")
message_stack :: proc(c: ^Context, style: Field_Style, width, height: Size) -> ^Box {
	if style.error == "" && style.note == "" && !style.keep_message_space do return nil
	stack := stack_box(c, 0, .Column, {width = width, gap = 4})
	if height.kind == .Fill do stack.height = height
	if style.align == .Center do stack.align = .Center
	push(c, stack)
	return stack
}

@(private = "file")
field_text_style :: proc(c: ^Context, style: Field_Style) -> Text_Style {
	out := c.theme.text[style.text]
	if style.weight != 0 do out.weight = style.weight
	return out
}

@(private = "file")
field_params :: proc(c: ^Context, f: ^Field) -> txt.Params {
	style := field_text_style(c, f.style)
	return {
		style = {
			family = style.family,
			weight = style.weight,
			size_dip = style.size,
			italic = style.italic,
			tabular = style.tabular,
		},
		scale = c.scale,
		wrap = .Word if f.kind == .Editor else .None,
		line_height = px(c, style.line_height),
	}
}

@(private = "file")
field_paint :: proc(c: ^Context, f: ^Field, s: Field_Signal) {
	b := f.box
	colors := &c.theme.colors
	if b.disabled do b.opacity = DISABLED_FADE
	if f.kind != .Editor do b.pad = pad_xy(0 if f.style.look == .Bare else 9, 0)
	active := focus_held(c, b.id) && c.frame.window_active && !b.disabled
	lit := anim(c, b.id, 1 if active else 0, ANIM_FAST, u32(Field_Channel.Focus))
	if f.style.look == .Bare do return
	hover := color_over(colors.field_border, color_alpha(colors.text, 0.14 * s.hot_t))
	hover[3] = u8(min(int(colors.field_border[3]) + int(28 * s.hot_t), 255))
	focused := colors.focus_ring
	if f.style.look == .Quiet {
		focused = color_mix(colors.field_border, color_alpha(colors.text, 0.35), 0.5)
	}
	border := color_mix(hover, focused, lit)
	if f.style.invalid || f.style.error != "" do border = colors.danger
	b.paint = {
		fill         = colors.field,
		stroke       = border,
		stroke_width = 1.5 if lit > 0.5 && f.style.look == .Boxed else 1,
		radii        = f.style.radius.? or_else c.theme.metrics.control_radius,
	}
}

@(private = "file")
field_message :: proc(c: ^Context, id: Id, style: Field_Style) {
	colors := &c.theme.colors
	failed := style.error != ""
	str := style.error if failed else style.note
	caption := c.theme.text[.Caption]
	line := row_begin(c, {gap = 5, pad = {2, 0, 2, 0}, height = fit(caption.line_height)})
	defer pop(line)
	if style.width.kind != .Fit do line.width = fill()
	if style.align == .Center do line.justify = .Center
	shown := anim(c, id, 1 if failed else 0, ANIM_NORMAL, u32(Field_Channel.Message), 0)
	if str == "" do return
	ink := color_mix(colors.text_muted, colors.danger_text, shown) if failed else colors.text_muted
	if failed {
		line.align = .Start
		icon := c.theme.text[.Icon_Small]
		icon.size = 10
		icon.line_height = caption.line_height
		mark := box(c)
		box_text(c, mark, GLYPH_ERROR, icon, ink)
	}
	text := box(c)
	if style.align != .Center do text.width = fill()
	box_text(c, text, str, caption, ink, {wrap = .Word})
	box_describe(text, .Text, str)
}

@(private = "file")
field_focus :: proc(c: ^Context, f: ^Field, out: ^Field_Signal) {
	e := f.edit
	if out.focus_gained && (f.kind == .Line || f.kind == .Search) && !mouse_pressed(c) {
		txt.edit_op(e, nil, .Select_All)
	}
	if !out.focus_lost do return
	if txt.edit_composing(e) {
		out.changed |= txt.edit_insert(e, frame_string(c, e.preedit.text))
		c.ime_cancel = true
	}
	f.view.scroll = 0
}

@(private = "file")
mouse_pressed :: proc(c: ^Context) -> bool {
	for event in c.frame.events {
		if e, is_mouse := event.(input.Mouse_Event); is_mouse && e.down do return true
	}
	return false
}

@(private = "file")
field_mouse :: proc(c: ^Context, f: ^Field, out: ^Field_Signal) {
	e := f.edit
	s := out.signal
	if s.pressed {
		clicks := max(int(s.clicks), 1)
		if txt.edit_click(e, field_layout(c, f), field_point(c, f, s.press_at), clicks, .Shift in s.mods) {
			f.view.reveal = REVEAL_TRIES
		}
		caret_reset(c)
	}
	if s.dragging do field_autoscroll(c, f, s.mouse)
	if s.dragging || s.drag_ended {
		if txt.edit_drag(e, field_layout(c, f), field_point(c, f, s.mouse, true)) {
			f.view.reveal = 0
			caret_reset(c)
		}
	}
	at, asked := s.context_at.?
	if !asked do return
	if c.focus_ring {
		out.context_at = Vec2{f.view.caret.x, f.view.caret.y + f.view.caret.h}
		return
	}
	l := field_layout(c, f)
	if l == nil || txt.edit_composing(e) do return
	point := field_point(c, f, at)
	lo, hi := txt.edit_selection(e)
	over := txt.hit(l, point)
	if lo == hi || over < lo || over > hi do txt.edit_click(e, l, point, 1, false)
}

@(private = "file")
field_point :: proc(c: ^Context, f: ^Field, at: Vec2, inside := false) -> txt.Vec2 {
	at := at
	area, _ := rect_of(c, f.area)
	if inside {
		at.x = clamp(at.x, area.x, area.x + area.w)
		at.y = clamp(at.y, area.y, area.y + max(area.h - 1, 0))
	}
	if f.kind == .Editor {
		content, _ := rect_of(c, f.content)
		return {at.x - content.x, at.y - content.y}
	}
	return {at.x - area.x - f.view.shift, area.h / 2}
}

@(private = "file")
field_autoscroll :: proc(c: ^Context, f: ^Field, mouse: Vec2) {
	view := f.view
	area, found := rect_of(c, f.area)
	i := 1 if f.kind == .Editor else 0
	low := area.y if i == 1 else area.x
	high := low + (area.h if i == 1 else area.w)
	over := min(mouse[i] - low, 0) + max(mouse[i] - high, 0)
	at, limit := view.scroll, view.limit
	if i == 1 {
		scroll := scroll_state(c, f.area)
		at, limit = scroll.tracks[1].target, scroll.limit.y
	}
	if !found || over == 0 || (over < 0 && at <= 0) || (over > 0 && at >= limit) {
		view.ticked = 0
		return
	}
	elapsed := clamp(c.now - view.ticked, 0, AUTOSCROLL_STEP_LIMIT) if view.ticked > 0 else 0
	view.ticked = c.now
	c.animating = true
	speed := min(abs(over) * 10 + px(c, 80), px(c, 2400))
	step := math.sign(over) * speed * f32(elapsed)
	if i == 1 {
		scroll_by(c, f.area, {0, step}, false)
	} else {
		view.scroll = clamp(view.scroll + step, 0, view.limit)
	}
}

@(private = "file")
field_actions :: proc(c: ^Context, f: ^Field, out: ^Field_Signal) {
	OPS := [Field_Action]txt.Edit_Op {
		.Undo       = .Undo,
		.Redo       = .Redo,
		.Cut        = .Cut,
		.Copy       = .Copy,
		.Paste      = .Paste,
		.Delete     = .Delete,
		.Select_All = .Select_All,
	}
	for action in f.view.pending {
		if field_can(f.edit, action, f.style.read_only) do field_op(c, f, out, OPS[action], false)
	}
	f.view.pending = {}
}

@(private = "file")
field_keys :: proc(c: ^Context, f: ^Field, out: ^Field_Signal) {
	e := f.edit
	it := inputs(c, f.box)
	for q in input_next(&it) {
		switch event in q.event {
		case input.Text_Event:
			q.used = true
			if f.style.read_only do continue
			if txt.edit_insert(e, event.text) do out.changed = true
			field_moved(c, f)
		case input.Ime_Event:
			q.used = true
			if f.style.read_only do continue
			held := e.cursor != e.anchor
			if event.phase == .Update {
				txt.edit_preedit(e, {event.text, event.cursor, event.target})
				if held && e.cursor == e.anchor do out.changed = true
			} else {
				txt.edit_preedit(e, {})
			}
			field_moved(c, f)
		case input.Key_Event:
			if event.down && field_key(c, f, out, event) {
				key_use(c, it.index - 1)
				q.submitted = event.key == .Enter && out.submitted
			}
		case input.Mouse_Event,
		     input.Mouse_Move,
		     input.Mouse_Leave,
		     input.Wheel_Event,
		     input.Focus_Event,
		     input.Drop_Event,
		     input.Resize_Event,
		     input.Scale_Event,
		     input.Theme_Event,
		     input.Close_Event:
		}
	}
}

@(private = "file")
field_moved :: proc(c: ^Context, f: ^Field) {
	f.view.reveal = REVEAL_TRIES
	caret_reset(c)
}

@(private = "file")
field_key :: proc(c: ^Context, f: ^Field, out: ^Field_Signal, event: input.Key_Event) -> (used: bool) {
	e := f.edit
	if txt.edit_composing(e) do return true
	editor := f.kind == .Editor
	#partial switch event.key {
	case .Enter:
		if f.style.read_only do return false
		if editor && event.mods - {.Shift} == {} {
			field_op(c, f, out, .Newline, false)
			return true
		}
		if event.mods != ({.Ctrl} if editor else {}) do return false
		if !event.repeat do out.submitted = true
		return true
	case .Escape:
		if event.mods != {} do return false
		if f.kind == .Rename {
			out.cancelled = true
			return true
		}
		if f.kind != .Search || len(e.buf) == 0 do return false
		field_clear(c, f, out)
		return true
	case .Page_Up, .Page_Down:
		if !editor || event.mods - {.Shift} != {} do return false
		area, _ := rect_of(c, f.area)
		lines := max(int(area.h / f.params.line_height) - 1, 1)
		op := txt.Edit_Op.Down if event.key == .Page_Down else txt.Edit_Op.Up
		for _ in 0 ..< lines do field_op(c, f, out, op, .Shift in event.mods)
		return true
	}
	op := field_op_of(event, editor) or_return
	if f.style.read_only && op_edits(op) do return false
	return field_op(c, f, out, op, .Shift in event.mods && op_moves(op))
}

@(private = "file")
field_op_of :: proc(event: input.Key_Event, editor: bool) -> (op: txt.Edit_Op, ok: bool) {
	if event.mods & {.Alt, .Win} != {} do return
	ctrl, shift := .Ctrl in event.mods, .Shift in event.mods
	#partial switch event.key {
	case .Left:
		return .Word_Left if ctrl else .Left, true
	case .Right:
		return .Word_Right if ctrl else .Right, true
	case .Up:
		return .Up, editor && !ctrl
	case .Down:
		return .Down, editor && !ctrl
	case .Home:
		return .Doc_Start if ctrl else .Line_Start, true
	case .End:
		return .Doc_End if ctrl else .Line_End, true
	case .Backspace:
		return .Delete_Word_Back if ctrl else .Backspace, true
	case .Delete:
		if shift do return .Cut, !ctrl
		return .Delete_Word_Forward if ctrl else .Delete, true
	case .Insert:
		if ctrl do return .Copy, !shift
		return .Paste, shift
	case .A:
		return .Select_All, ctrl && !shift
	case .C:
		return .Copy, ctrl && !shift
	case .X:
		return .Cut, ctrl && !shift
	case .V:
		return .Paste, ctrl
	case .Z:
		return .Redo if shift else .Undo, ctrl
	case .Y:
		return .Redo, ctrl && !shift
	}
	return
}

@(private = "file")
op_moves :: proc(op: txt.Edit_Op) -> bool {
	#partial switch op {
	case .Left, .Right, .Up, .Down, .Word_Left, .Word_Right, .Line_Start, .Line_End, .Doc_Start, .Doc_End:
		return true
	}
	return false
}

@(private = "file")
op_edits :: proc(op: txt.Edit_Op) -> bool {
	return !op_moves(op) && op != .Copy && op != .Select_All
}

@(private = "file")
field_op :: proc(c: ^Context, f: ^Field, out: ^Field_Signal, op: txt.Edit_Op, extend: bool) -> (used: bool) {
	pasted := ""
	#partial switch op {
	case .Copy, .Cut:
		if f.edit.cursor == f.edit.anchor do return false
		copied := c.clipboard.write != nil && c.clipboard.write(c.clipboard.data, txt.edit_selected_text(f.edit))
		if op == .Cut && !copied do return true
	case .Paste:
		if c.clipboard.read != nil do pasted = c.clipboard.read(c.clipboard.data, context.temp_allocator)
		if pasted == "" do return false
	}
	r := txt.edit_op(f.edit, field_layout(c, f), op, extend, pasted)
	out.changed |= r.edited
	if op != .Copy do caret_reset(c)
	if op != .Copy && op != .Select_All do f.view.reveal = REVEAL_TRIES
	return true
}

@(private = "file")
field_clear :: proc(c: ^Context, f: ^Field, out: ^Field_Signal) {
	if txt.edit_composing(f.edit) do txt.edit_preedit(f.edit, {})
	txt.edit_op(f.edit, nil, .Select_All)
	txt.edit_op(f.edit, nil, .Backspace)
	out.changed = true
	out.cleared = true
	field_moved(c, f)
}

@(private = "file")
field_layout :: proc(c: ^Context, f: ^Field) -> ^txt.Layout {
	if c.text == nil do return nil
	width: f32
	if f.kind == .Editor {
		content, found := rect_of(c, f.content)
		if !found do return nil
		width = content.w
	}
	return shape_text(c, f, txt.edit_text(f.edit), width)
}

@(private = "file")
shape_text :: proc(c: ^Context, f: ^Field, str: string, width: f32) -> ^txt.Layout {
	p := f.params
	if p.wrap != .None && width > 0 && width < math.ceil(txt.layout(c.text, str, p).size.x) do p.max_width = width
	return txt.layout(c.text, str, p)
}

@(private = "file")
field_shape :: proc(c: ^Context, f: ^Field, width: f32) -> (s: Shape) {
	s.display = txt.edit_display(f.edit, c.allocator)
	s.layout = shape_text(c, f, s.display.text, width)
	r := txt.edit_caret(f.edit, s.layout) if !txt.edit_composing(f.edit) else txt.caret(s.layout, s.display.caret)
	s.caret = {r.x, r.y, r.w, r.h}
	return
}

@(private = "file")
line_extent :: proc(l: ^txt.Layout) -> f32 {
	extent := l.size.x
	for cluster in l.clusters do if .Hidden not_in cluster.flags do extent = max(extent, cluster.x1)
	return math.ceil(extent)
}

@(private = "file")
caret_width :: proc(c: ^Context) -> f32 {
	return px(c, 1)
}

@(private = "file")
line_body :: proc(c: ^Context, f: ^Field, out: ^Field_Signal) {
	style := &f.style
	colors := &c.theme.colors
	e := f.edit
	face := field_text_style(c, style^)
	if style.icon != "" {
		mark := box(c)
		role := Text_Role.Icon if face.size > c.theme.text[.Body].size else .Icon_Small
		box_text(c, mark, style.icon, c.theme.text[role], colors.icon)
	}
	area := stack_box(c, f.area, .Row, {width = fill()})
	area.height = dip(face.line_height)
	area.draw = line_draw
	area.draw_data = f
	if f.box.width.kind == .Fit {
		push(c, area)
		spacer(c, dip(to_dip(c, line_natural(c, f))))
		pop(area)
	}
	empty := len(e.buf) == 0 && !txt.edit_composing(e)
	if f.kind != .Search do return
	if empty && style.hint != "" && !out.focused {
		hint := box(c)
		box_text(c, hint, style.hint, c.theme.text[.Caption], colors.text_faint)
		return
	}
	if !field_button(c, "clear", "Clear", GLYPH_CLEAR, 20, !empty && !style.read_only) do return
	field_clear(c, f, out)
	focus(c, f.box.id)
	c.rebuild = true
}

@(private = "file")
line_natural :: proc(c: ^Context, f: ^Field) -> f32 {
	str := txt.edit_display(f.edit, c.allocator).text
	if str == "" do str = f.style.placeholder
	if c.text == nil do return c.measure.measure(c.measure.data, str, f.params, nil).x + caret_width(c)
	return line_extent(txt.layout(c.text, str, f.params)) + caret_width(c)
}

@(private = "file")
line_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	if c.text == nil do return
	f := (^Field)(b.draw_data)
	view := f.view
	colors := &c.theme.colors
	s := field_shape(c, f, 0)
	held := focus_held(c, f.box.id)
	room := b.rect.w
	extent := line_extent(s.layout) + caret_width(c)
	view.limit = max(extent - room, 0)
	if view.reveal > 0 {
		margin := min(px(c, 24), math.floor(room / 4))
		view.scroll = min(view.scroll, s.caret.x - margin)
		view.scroll = max(view.scroll, s.caret.x + caret_width(c) + margin - room)
		view.reveal = 0
	}
	view.scroll = clamp(view.scroll, 0, view.limit)

	if s.display.text == "" {
		p := f.params
		p.max_width = room
		p.trim = .Ellipsis
		ghost := txt.layout(c.text, f.style.placeholder, p)
		view.shift = align_shift(f.style.align, room - math.ceil(ghost.size.x))
		ink := [1]Color{colors.text_muted}
		draw_text(c, l, ghost, {b.rect.x + view.shift, b.rect.y}, ink[:])
	} else {
		view.shift = align_shift(f.style.align, room - extent) - math.round(view.scroll)
	}
	origin := Vec2{b.rect.x + view.shift, b.rect.y}

	reach := px(c, 2)
	draw.push_clip(l, {b.rect.x - reach, f.box.rect.y, room + 2 * reach, f.box.rect.h})
	defer draw.pop_clip(l)
	if held do selection_draw(c, f, s, l, origin, room)
	ink := [1]Color{colors.text_strong if f.kind == .Rename else colors.text}
	shown := s.layout
	if !held && view.limit > 0 {
		p := f.params
		p.max_width = room
		p.trim = .Ellipsis
		shown = txt.layout(c.text, s.display.text, p)
	}
	draw_text(c, l, shown, origin, ink[:])
	compose_draw(c, f, s, l, origin)
	caret_draw(c, f, s, l, origin, {b.rect.x, b.rect.y, room, b.rect.h})
}

@(private = "file")
align_shift :: proc(align: txt.Align, free: f32) -> f32 {
	if free <= 0 do return 0
	#partial switch align {
	case .Center:
		return math.floor(free / 2)
	case .End:
		return free
	}
	return 0
}

@(private = "file")
selection_draw :: proc(c: ^Context, f: ^Field, s: Shape, l: ^draw.List, origin: Vec2, width: f32) {
	lo := min(s.display.selection[0], s.display.selection[1])
	hi := max(s.display.selection[0], s.display.selection[1])
	if lo == hi do return
	color := c.theme.colors.text_selection
	if c.focus != f.box.id || !c.frame.window_active do color = color_alpha(c.theme.colors.text, 0.16)
	rects := make([dynamic]txt.Rect, c.allocator)
	txt.selection(s.layout, lo, hi, &rects)
	for line in s.layout.lines {
		end := line.bytes[1] - line.newline
		if line.newline == 0 || end < lo || end >= hi do continue
		at := txt.caret(s.layout, end)
		append(&rects, txt.Rect{at.x, line.top, px(c, 4), line.height})
	}
	radii: draw.Radii = px(c, 2) if f.kind != .Editor && len(rects) == 1 else 0
	for r in rects {
		left := clamp(r.x, -px(c, 2), max(width, r.x) if f.kind != .Editor else width)
		right := r.x + r.w if f.kind != .Editor else min(r.x + r.w, width + px(c, 4))
		draw.rect(l, draw.rect_snap({origin.x + left, origin.y + r.y, right - left, r.h}), color, radii)
	}
}

@(private = "file")
compose_draw :: proc(c: ^Context, f: ^Field, s: Shape, l: ^draw.List, origin: Vec2) {
	if !txt.edit_composing(f.edit) do return
	thin, thick := stroke_px(c, 1), px(c, 2)
	runs := [2][2]int{s.display.composing, s.display.target}
	for run, i in runs {
		rects := make([dynamic]txt.Rect, c.allocator)
		txt.selection(s.layout, run[0], run[1], &rects)
		weight := thin if i == 0 else thick
		color := c.theme.colors.text_muted if i == 0 else c.theme.colors.accent_text
		for r in rects {
			line := draw.rect_snap({origin.x + r.x, origin.y + r.y + r.h - weight, max(r.w - px(c, 1), 1), weight})
			draw.rect(l, line, color)
		}
	}
}

@(private = "file")
caret_draw :: proc(c: ^Context, f: ^Field, s: Shape, l: ^draw.List, origin: Vec2, area: Rect) {
	width := caret_width(c)
	place :: proc(origin: Vec2, area: Rect, r: Rect, width: f32) -> Rect {
		x := clamp(math.round(origin.x + r.x), area.x, max(area.x + area.w - width, area.x))
		return {x, math.round(origin.y + r.y), width, r.h}
	}
	caret := place(origin, area, s.caret, width)
	f.view.caret = caret
	if c.focus != f.box.id || f.style.read_only || f.box.disabled do return
	anchor := caret
	if target := s.display.target; target[1] > target[0] {
		r := txt.caret(s.layout, target[0])
		anchor = place(origin, area, {r.x, r.y, r.w, r.h}, width)
	}
	text_input(c, f.box, {anchor.x - f.box.rect.x, anchor.y - f.box.rect.y, anchor.w, anchor.h})
	if caret_visible(c) do draw.rect(l, caret, c.theme.colors.caret)
}

@(private = "file")
editor_body :: proc(c: ^Context, f: ^Field) {
	m := &c.theme.metrics
	style := &f.style
	area := stack_box(c, f.area, .Column, {flags = {.Scroll_Y}, width = fill(), height = fill()})
	if f.box.height.kind == .Fit do area.height = fit()
	if style.look != .Bare {
		f.box.pad = pad_xy(0, EDITOR_INSET)
		area.pad = {9, 1, m.scrollbar_gutter, 1}
	}
	push(c, area)
	content := box(c, f.content)
	content.width = fill()
	str := txt.edit_display(f.edit, c.allocator).text
	ink := c.theme.colors.text
	if str == "" {
		str = style.placeholder
		ink = c.theme.colors.text_muted
	}
	box_text(c, content, str, field_text_style(c, style^), ink, {wrap = .Word})
	content.draw = editor_draw
	content.draw_over = editor_caret_draw
	content.draw_data = f
	pop(area)
	scrollbar(c, f.area, outside = BARE_BAR_OUTSIDE if style.look == .Bare else 0)
}

@(private = "file")
editor_reveal :: proc(c: ^Context, f: ^Field) {
	content, found := rect_of(c, f.content)
	if !found || c.text == nil do return
	s := field_shape(c, f, content.w)
	scroll := scroll_state(c, f.area)
	if s.display.text != "" && scroll.content.y != math.ceil(s.layout.size.y) && f.view.reveal > 1 {
		f.view.reveal -= 1
		c.rebuild = true
		return
	}
	f.view.reveal = 0
	scroll_reveal(c, f.area, s.caret.y, s.caret.y + s.caret.h, smooth = false)
}

@(private = "file")
editor_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	f := (^Field)(b.draw_data)
	if c.text == nil do return
	s := field_shape(c, f, b.rect.w)
	origin := Vec2{b.rect.x, b.rect.y}
	if focus_held(c, f.box.id) do selection_draw(c, f, s, l, origin, b.rect.w)
	compose_draw(c, f, s, l, origin)
}

@(private = "file")
editor_caret_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	f := (^Field)(b.draw_data)
	if c.text == nil do return
	s := field_shape(c, f, b.rect.w)
	caret_draw(c, f, s, l, {b.rect.x, b.rect.y}, b.rect)
}
