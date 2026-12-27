package ui

import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

import "../input"
import txt "../text"

@(private = "file")
GLYPH_CHECK :: "\uE73E"

@(private = "file")
GLYPH_CHEVRON :: "\uE76C"

@(private = "file")
GLYPH_CLOSE :: "\uE8BB"

@(private = "file")
GLYPH_FILTER :: "\uE71C"

@(private = "file")
MENU_MIN_WIDTH :: 184

@(private = "file")
MENU_MAX_WIDTH :: 360

@(private = "file")
PICKER_WIDTH :: 272

@(private = "file")
PICKER_HEIGHT :: 460

@(private = "file")
POPOVER_WIDTH :: 360

@(private = "file")
MODAL_WIDTH :: 440

@(private = "file")
CONFIRM_WIDTH :: 380

@(private = "file")
CONFIRM_BUTTON :: Size{kind = .Fit, min = 76}

@(private = "file")
GROUP_HEIGHT :: 26

@(private = "file")
MARK_WIDTH :: 16

@(private = "file")
PAGE_ROWS :: 8

@(private = "file")
SUBMENU_DELAY :: 0.15

@(private = "file")
AIM_GRACE :: 0.25

@(private = "file")
TYPE_AHEAD_PAUSE :: 0.8

@(private = "file")
TIME_SLACK :: 1e-6

Menu_Item :: struct {
	id:          Id,
	glyph:       string,
	hint:        string,
	combo:       input.Key_Combo,
	checked:     bool,
	disabled:    bool,
	destructive: bool,
	always:      bool,
}

Popup_Style :: struct {
	width:    Size,
	height:   Size,
	pad:      Maybe(Edges),
	gap:      f32,
	focus:    Overlay_Focus,
	focus_id: Id,
	sticky:   bool,
}

Confirm_Answer :: enum u8 {
	None,
	Cancel,
	Confirm,
	Extra,
}

Confirm :: struct {
	title:          string,
	message:        string,
	confirm:        string,
	cancel:         string,
	extra:          string,
	destructive:    bool,
	default_answer: Confirm_Answer,
}

@(private = "file")
Entry :: struct {
	id:      Id,
	title:   string,
	checked: bool,
	fixed:   bool,
	always:  bool,
}

@(private = "file")
Menu :: struct {
	anchor:      Anchor,
	seq:         u64,
	root:        Id,
	parent:      Id,
	sub:         Id,
	sub_item:    Id,
	pointer:     Id,
	pointer_at:  f64,
	over:        bool,
	take:        bool,
	mouse:       Vec2,
	aim_until:   f64,
	focus_first: bool,
	typed:       [64]u8,
	typed_len:   int,
	typed_at:    f64,
	entries:     [dynamic]Entry,
}

@(private = "file")
Picker :: struct {
	seq:         u64,
	query:       ^txt.Edit,
	active:      Id,
	chosen:      Id,
	footer:      bool,
	group:       string,
	group_glyph: string,
	entries:     [dynamic]Entry,
	keys:        [dynamic]input.Key,
}

popup_paint :: proc(c: ^Context) -> Paint {
	colors := &c.theme.colors
	return {
		fill = colors.popup,
		stroke = colors.popup_border,
		stroke_width = 1,
		radii = c.theme.metrics.popup_radius,
		shadows = {{colors.shadow_near, 8, {0, 2}, 0}, {colors.shadow_far, 32, {0, 12}, 0}},
	}
}

menu_open :: proc(c: ^Context, id: Id, anchor: Anchor) {
	data(c, id, Menu).anchor = anchor
	overlay_open(c, id)
}

@(deferred_in_out = menu_done, require_results)
menu :: proc(c: ^Context, id: Id, name := "Menu", width := Size{}) -> bool {
	return menu_begin(c, id, name, width)
}

@(private = "file")
menu_done :: proc(c: ^Context, _: Id, _: string, _: Size, open: bool) {
	if open do menu_end(c)
}

menu_begin :: proc(c: ^Context, id: Id, name := "Menu", width := Size{}) -> bool {
	return menu_layer(c, id, 0, data(c, id, Menu).anchor, name, width)
}

menu_end :: proc(c: ^Context) {
	id := parent_box(c).owner
	m := data(c, id, Menu)
	for &q in c.queue {
		e, is_text := q.event.(input.Text_Event)
		if !is_text || q.used || !is_within(c, q.focus, id) do continue
		q.used = true
		menu_type(c, m, e.text)
	}
	if c.mouse_moved && !m.over && m.pointer != 0 {
		if c.focus == m.pointer && m.sub == 0 do focus(c, id)
		m.pointer = 0
	}
	if m.focus_first && len(m.entries) > 0 {
		focus(c, m.entries[0].id, true)
		m.focus_first = false
	}
	block_end(c)
	overlay_end(c)
}

menu_item :: proc(c: ^Context, title: string, item := Menu_Item{}) -> bool {
	m := data(c, parent_box(c).owner, Menu)
	b := item_box(c, title, item, {.Clickable, .Focusable, .No_Tab})
	s := signal(c, b)
	menu_track(c, m, b, s, title)
	picked := s.clicked || item_shortcut(c, item)
	item_fill(c, b, s, title, item, c.focus == b.id)
	if picked do overlay_close(c, m.root)
	return picked
}

@(deferred_in_out = submenu_done, require_results)
submenu :: proc(c: ^Context, title: string, item := Menu_Item{}, width := Size{}) -> bool {
	return submenu_begin(c, title, item, width)
}

@(private = "file")
submenu_done :: proc(c: ^Context, _: string, _: Menu_Item, _: Size, open: bool) {
	if open do submenu_end(c)
}

submenu_begin :: proc(c: ^Context, title: string, item := Menu_Item{}, width := Size{}) -> bool {
	menu := parent_box(c).owner
	m := data(c, menu, Menu)
	b := item_box(c, title, item, {.Clickable, .Focusable, .No_Tab})
	s := signal(c, b)
	sub := submenu_id(b.id)
	menu_track(c, m, b, s, title)
	open := overlay_is_open(c, sub)
	if !open && !b.disabled {
		wanted := s.clicked
		if c.focus == b.id && box_key(c, b, {key = .Right}) {
			c.focus_ring = true
			wanted = true
		}
		if m.pointer == b.id {
			since := c.now - m.pointer_at
			if since + TIME_SLACK >= SUBMENU_DELAY do wanted = true
			else do wake(c, m.pointer_at + SUBMENU_DELAY)
		}
		if wanted {
			overlay_open(c, sub)
			open = true
		}
	}
	item_fill(c, b, s, title, item, open || c.focus == b.id, true, open)
	if !open do return false
	m.sub = sub
	m.sub_item = b.id
	pad := c.theme.metrics.popup_pad
	anchor := anchor_box(b.id, .Right, gap = pad + 2)
	anchor.offset.y = -pad
	return menu_layer(c, sub, menu, anchor, title, width)
}

submenu_end :: proc(c: ^Context) {
	menu_end(c)
}

submenu_id :: proc(item: Id) -> Id {
	return id_child(item, "submenu")
}

menu_group :: proc(c: ^Context, title: string, glyph := "") {
	head := row_begin(c, {width = fill(), height = dip(GROUP_HEIGHT), gap = 10, pad = pad_xy(10, 0)})
	defer pop(head)
	box_describe(head, .Group, title)
	muted := c.theme.colors.text_muted
	put_text(c, glyph, .Icon_Small, muted, {}, dip(MARK_WIDTH))
	put_text(c, title, .Body, muted, {trim = .Ellipsis}, fill())
}

menu_separator :: proc(c: ^Context) {
	line := column_begin(c, {width = fill(), pad = pad_xy(4, 5)})
	defer pop(line)
	box_describe(line, .Separator, "")
	b := box(c)
	b.width, b.height = fill(), hairline(c)
	b.paint.fill = c.theme.colors.divider
}

@(deferred_in_out = picker_done, require_results)
picker :: proc(
	c: ^Context,
	id: Id,
	anchor: Anchor,
	query: ^txt.Edit,
	placeholder := "Filter...",
	width := Size{},
) -> bool {
	return picker_begin(c, id, anchor, query, placeholder, width)
}

@(private = "file")
picker_done :: proc(c: ^Context, _: Id, _: Anchor, _: ^txt.Edit, _: string, _: Size, open: bool) {
	if open do picker_end(c)
}

picker_begin :: proc(
	c: ^Context,
	id: Id,
	anchor: Anchor,
	query: ^txt.Edit,
	placeholder := "Filter...",
	width := Size{},
) -> bool {
	field := id_child(id, "filter")
	style := Overlay_Style {
		float    = popup_float(c, anchor),
		dismiss  = {.Escape, .Outside, .Blur},
		focus_id = field,
	}
	style.flags = {.Keep_Focus}
	style.width = width if width != {} else fill(max = PICKER_WIDTH)
	style.height = fit(max = PICKER_HEIGHT)
	style.pad = pad_all(c.theme.metrics.popup_pad)
	card := overlay_begin(c, id, style)
	if card == nil do return false
	box_describe(card, .Menu, placeholder)

	p := data(c, id, Picker)
	if seq := overlay_seq(c, id); p.seq != seq {
		p^ = {
			seq = seq,
		}
		txt.edit_set_text(query, "")
	}
	if c.focus == id do focus(c, field)
	p.query = query
	p.footer = false
	p.group = ""
	p.entries = make([dynamic]Entry, c.allocator)
	p.keys = make([dynamic]input.Key, c.allocator)
	if !txt.edit_composing(query) do picker_take_keys(c, id, p)

	filter := search_field(
		c,
		query,
		placeholder,
		{icon = GLYPH_FILTER, width = fill(), height = dip(30), radius = 15, look = .Quiet},
		id = field,
	)
	if filter.changed || filter.cleared do p.active = 0
	spacer(c, dip(4))
	block_push(c, scroll_column(c, id_child(id, "rows"), outside = c.theme.metrics.popup_pad))
	return true
}

picker_group :: proc(c: ^Context, title: string, glyph := "") {
	p := data(c, parent_box(c).owner, Picker)
	p.group = frame_string(c, title)
	p.group_glyph = frame_string(c, glyph)
}

picker_row :: proc(c: ^Context, title: string, item := Menu_Item{}) -> bool {
	picker := parent_box(c).owner
	p := data(c, picker, Picker)
	fixed := p.footer || item.always
	if !fixed && !filter_matches(title, txt.edit_text(p.query)) do return false
	if p.group != "" && !fixed {
		menu_group(c, p.group, p.group_glyph)
		p.group = ""
	}
	b := item_box(c, title, item, {.Clickable, .Keep_Focus})
	s := signal(c, b)
	if !b.disabled do append(&p.entries, Entry{b.id, frame_string(c, title), item.checked, fixed, item.always})
	if s.hovered && c.mouse_moved && p.active != b.id {
		p.active = b.id
		c.rebuild = true
	}
	picked := s.clicked || item_shortcut(c, item) || (p.chosen == b.id && !b.disabled)
	item_fill(c, b, s, title, item, p.active == b.id)
	if picked {
		p.chosen = 0
		overlay_close(c, picker)
	}
	return picked
}

picker_footer :: proc(c: ^Context) {
	p := data(c, parent_box(c).owner, Picker)
	picker_note_empty(c, p)
	block_end(c)
	p.footer = true
	block_push(c, stack_box(c, 0, .Column, {width = fill()}))
	menu_separator(c)
}

picker_end :: proc(c: ^Context) {
	p := data(c, parent_box(c).owner, Picker)
	if !p.footer do picker_note_empty(c, p)
	if entry_index(p.entries[:], p.active) < 0 {
		first := picker_default(p)
		if first != p.active {
			p.active = first
			c.reveal = first
			c.rebuild = true
		}
	}
	for key in p.keys do picker_key(c, p, key)
	block_end(c)
	overlay_end(c)
}

@(deferred_in_out = popover_done, require_results)
popover :: proc(c: ^Context, id: Id, anchor: Anchor, name := "", style := Popup_Style{}) -> bool {
	return popover_begin(c, id, anchor, name, style)
}

@(private = "file")
popover_done :: proc(c: ^Context, _: Id, _: Anchor, _: string, _: Popup_Style, open: bool) {
	if open do popover_end(c)
}

popover_begin :: proc(c: ^Context, id: Id, anchor: Anchor, name := "", style := Popup_Style{}) -> bool {
	o := Overlay_Style {
		float    = popup_float(c, anchor),
		dismiss  = {.Escape} if style.sticky else {.Escape, .Outside},
		focus    = style.focus,
		focus_id = style.focus_id,
	}
	o.width = style.width if style.width != {} else fit(max = POPOVER_WIDTH)
	o.height = style.height
	card := overlay_begin(c, id, o)
	if card == nil do return false
	box_describe(card, .Popover, name)
	popup_body(c, id, style, pad_all(12))
	return true
}

popover_end :: proc(c: ^Context) {
	block_end(c)
	overlay_end(c)
}

@(deferred_in_out = modal_done, require_results)
modal :: proc(c: ^Context, id: Id, title: string, style := Popup_Style{}) -> bool {
	return modal_begin(c, id, title, style)
}

@(private = "file")
modal_done :: proc(c: ^Context, _: Id, _: string, _: Popup_Style, open: bool) {
	if open do modal_end(c)
}

modal_begin :: proc(c: ^Context, id: Id, title: string, style := Popup_Style{}) -> bool {
	card := modal_card(c, id, style)
	if card == nil do return false
	box_describe(card, .Dialog, title)
	pad := pad_all(16)
	if title != "" {
		pad[1] = 4
		if row(c, {width = fill(), height = dip(44), gap = 8, pad = {16, 0, 8, 0}}) {
			put_text(c, title, .Title, c.theme.colors.text_strong, {trim = .Ellipsis}, fill())
			if close_button(c, id_child(id, "close")) do overlay_close(c, id)
		}
	}
	popup_body(c, id, style, pad)
	return true
}

modal_footer :: proc(c: ^Context) {
	block_end(c)
	block_push(c, stack_box(c, 0, .Row, {width = fill(), gap = 8, pad = {16, 0, 16, 16}, justify = .End}))
}

modal_end :: proc(c: ^Context) {
	block_end(c)
	overlay_end(c)
}

confirm :: proc(c: ^Context, id: Id, spec: Confirm) -> (answer: Confirm_Answer) {
	if overlay_dismissed(c, id) != .None do return .Cancel
	default_answer := spec.default_answer
	if default_answer == .None do default_answer = .Cancel if spec.destructive && spec.cancel != "" else .Confirm
	cancel_id, confirm_id, extra_id := id_child(id, "cancel"), id_child(id, "confirm"), id_child(id, "extra")
	style := Popup_Style {
		width = fill(max = CONFIRM_WIDTH),
	}
	switch default_answer {
	case .None, .Confirm:
		style.focus_id = confirm_id
	case .Cancel:
		style.focus_id = cancel_id
	case .Extra:
		style.focus_id = extra_id
	}
	card := modal_card(c, id, style)
	if card == nil do return .None
	defer overlay_end(c)
	box_describe(card, .Dialog, spec.title, spec.message)
	if box_key(c, card, {key = .Left}) do focus_move(c, id, -1)
	if box_key(c, card, {key = .Right}) do focus_move(c, id, 1)
	if within(c, scroll_column(c, id_child(id, "body"), {pad = {20, 18, 20, 0}, gap = 6})) {
		put_text(c, spec.title, .Title, c.theme.colors.text_strong, {wrap = .Word}, fill())
		if spec.message != "" do put_text(c, spec.message, .Body, c.theme.colors.text_muted, {wrap = .Word}, fill())
	}
	if row(c, {width = fill(), gap = 8, pad = {20, 20, 20, 20}}) {
		if spec.extra != "" && button(c, spec.extra, width = CONFIRM_BUTTON, id = extra_id).clicked do answer = .Extra
		spacer(c, fill())
		if spec.cancel != "" && button(c, spec.cancel, width = CONFIRM_BUTTON, id = cancel_id).clicked do answer = .Cancel
		kind: Button_Kind = .Destructive if spec.destructive else .Primary
		if button(c, spec.confirm, kind, width = CONFIRM_BUTTON, id = confirm_id).clicked do answer = .Confirm
	}
	if answer == .None && shortcut(c, {key = .Enter}) do answer = default_answer
	if answer != .None do overlay_close(c, id)
	return
}

@(private = "file")
popup_float :: proc(c: ^Context, anchor: Anchor) -> Float_Style {
	return {
		anchor = anchor,
		enter = ANIM_ENTER,
		exit = ANIM_EXIT,
		enter_scale = 0.98,
		stack = {paint = popup_paint(c)},
	}
}

@(private = "file")
overlay_seq :: proc(c: ^Context, id: Id) -> u64 {
	for o in c.overlays do if o.id == id do return o.seq
	return 0
}

@(private = "file")
put_text :: proc(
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
scroll_column :: proc(c: ^Context, id: Id, s := Stack_Style{}, outside: f32 = 0) -> ^Box {
	frame := stack_box(c, id_child(id, "scroll frame"), .Column, {width = fill()})
	s := s
	s.flags += {.Scroll_Y}
	s.width = fill()
	push(c, frame)
	b := stack_box(c, id, .Column, s)
	scrollbar(c, id, show = .Always, outside = outside)
	pop(frame)
	return b
}

@(private = "file")
item_box :: proc(c: ^Context, title: string, item: Menu_Item, flags: Flags) -> ^Box {
	b := stack_box(
		c,
		item.id if item.id != 0 else id(c, title),
		.Row,
		{
			flags = flags,
			width = fill(),
			height = dip(c.theme.metrics.row_height),
			gap = 10,
			pad = pad_xy(10, 0),
			paint = {radii = c.theme.metrics.row_radius},
		},
	)
	b.disabled ||= item.disabled
	return b
}

@(private = "file")
item_shortcut :: proc(c: ^Context, item: Menu_Item) -> bool {
	return item.combo.key != .None && !item.disabled && shortcut(c, item.combo)
}

@(private = "file")
item_fill :: proc(
	c: ^Context,
	b: ^Box,
	s: Signal,
	title: string,
	item: Menu_Item,
	lit: bool,
	opens := false,
	expanded := false,
) {
	colors := &c.theme.colors
	ink := colors.danger_text if item.destructive else colors.text
	soft := colors.text_muted
	switch {
	case b.disabled:
		ink, soft = colors.text_faint, colors.text_faint
	case lit && item.destructive:
		b.paint.fill = color_mix(colors.danger, color_mix(colors.danger, {0, 0, 0, 255}, 0.14), s.down_t)
		ink, soft = colors.on_danger, color_alpha(colors.on_danger, 0.75)
	case lit:
		b.paint.fill = color_mix(colors.accent, colors.accent_down, s.down_t)
		ink, soft = colors.on_accent, color_alpha(colors.on_accent, 0.75)
	}
	hint := item.hint
	if hint == "" && item.combo.key != .None do hint = input.key_label(item.combo, c.allocator)
	marks := Marks{}
	if item.checked do marks += {.Checked}
	if lit && !b.disabled do marks += {.Selected}
	if expanded do marks += {.Expanded}
	box_describe(b, .Menu_Item, title, hint, marks)

	if within(c, b) {
		put_text(c, GLYPH_CHECK if item.checked else item.glyph, .Icon_Small, ink, {}, dip(MARK_WIDTH))
		put_text(c, title, .Body, ink, {trim = .Ellipsis}, fill())
		if hint != "" do put_text(c, hint, .Caption, soft).pad[0] = 18
		if opens {
			arrow := put_text(c, GLYPH_CHEVRON, .Icon_Small, soft)
			arrow.text.params.style.size_dip = 9
		}
	}
}

@(private = "file")
menu_layer :: proc(c: ^Context, id, parent: Id, anchor: Anchor, name: string, width: Size) -> bool {
	style := Overlay_Style {
		float   = popup_float(c, anchor),
		dismiss = {.Escape, .Outside, .Blur},
	}
	if parent != 0 {
		style.dismiss = {.Escape, .Blur}
		style.mouse = .Reach_Parent
	}
	style.width = width if width != {} else fit(MENU_MIN_WIDTH, MENU_MAX_WIDTH)
	style.pad = pad_all(c.theme.metrics.popup_pad)
	card := overlay_begin(c, id, style)
	if card == nil do return false
	box_describe(card, .Menu, name)

	m := data(c, id, Menu)
	if seq := overlay_seq(c, id); m.seq != seq {
		m^ = {
			anchor      = m.anchor,
			seq         = seq,
			mouse       = c.mouse,
			focus_first = c.focus_ring,
		}
	}
	m.parent = parent
	m.root = data(c, parent, Menu).root if parent != 0 else id
	m.over = false
	m.entries = make([dynamic]Entry, c.allocator)
	if m.sub != 0 && !overlay_is_open(c, m.sub) {
		if c.focus == id do focus(c, m.sub_item, c.focus_ring)
		m.sub, m.sub_item = 0, 0
		m.pointer = 0
	}
	menu_aim(c, m)

	for box_key(c, card, {key = .Down}) do focus_move(c, id, 1)
	for box_key(c, card, {key = .Up}) do focus_move(c, id, -1)
	for box_key(c, card, {key = .Page_Down}) do focus_move(c, id, PAGE_ROWS, false)
	for box_key(c, card, {key = .Page_Up}) do focus_move(c, id, -PAGE_ROWS, false)
	if box_key(c, card, {key = .Home}) {
		focus(c, id)
		focus_move(c, id, 1)
	}
	if box_key(c, card, {key = .End}) {
		focus(c, id)
		focus_move(c, id, -1)
	}
	if parent != 0 && box_key(c, card, {key = .Left}) {
		c.focus_ring = true
		overlay_close(c, id)
	}
	block_push(c, scroll_column(c, id_child(id, "items"), outside = c.theme.metrics.popup_pad))
	return true
}

@(private = "file")
menu_aim :: proc(c: ^Context, m: ^Menu) {
	expired := m.aim_until != 0 && c.now + TIME_SLACK >= m.aim_until
	if expired do m.aim_until = 0
	if m.sub == 0 {
		m.aim_until = 0
	} else if c.mouse_moved {
		m.aim_until = 0
		if target, found := rect_of(c, m.sub); found && m.mouse != c.mouse && heads_for(m.mouse, c.mouse, target) {
			m.aim_until = c.now + AIM_GRACE
		}
	}
	if m.aim_until != 0 do wake(c, m.aim_until)
	m.take = (c.mouse_moved || expired) && m.aim_until == 0
	m.mouse = c.mouse
}

@(private = "file")
heads_for :: proc(from, to: Vec2, target: Rect) -> bool {
	side :: proc(a, b, p: Vec2) -> f32 {
		return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
	}
	edge := target.x if from.x < target.x else target.x + target.w
	if abs(edge - to.x) >= abs(edge - from.x) do return false
	top, bottom := Vec2{edge, target.y}, Vec2{edge, target.y + target.h}
	a, b := side(from, top, to), side(from, bottom, to)
	return (a >= 0) != (b >= 0) || a == 0 || b == 0
}

@(private = "file")
menu_track :: proc(c: ^Context, m: ^Menu, b: ^Box, s: Signal, title: string) {
	if b.disabled do return
	append(&m.entries, Entry{id = b.id, title = frame_string(c, title)})
	if s.hovered {
		m.over = true
		if m.take && m.pointer != b.id {
			m.pointer = b.id
			m.pointer_at = c.now
		}
		if m.take && c.focus != b.id && m.sub_item != b.id {
			if m.sub != 0 {
				overlay_close(c, m.sub)
				m.sub, m.sub_item = 0, 0
			}
			focus(c, b.id)
		}
	}
	if c.focus == b.id && m.sub != 0 && m.sub_item != b.id {
		overlay_close(c, m.sub)
		m.sub, m.sub_item = 0, 0
	}
}

@(private = "file")
menu_type :: proc(c: ^Context, m: ^Menu, text: string) {
	if c.now - m.typed_at > TYPE_AHEAD_PAUSE do m.typed_len = 0
	for r in text {
		if r < ' ' || (r == ' ' && m.typed_len == 0) do continue
		bytes, n := utf8.encode_rune(r)
		if m.typed_len + n > len(m.typed) do break
		copy(m.typed[m.typed_len:], bytes[:n])
		m.typed_len += n
	}
	if m.typed_len == 0 do return
	m.typed_at = c.now
	typed := string(m.typed[:m.typed_len])
	_, first := utf8.decode_rune_in_string(typed)
	cycling := strings.count(typed, typed[:first]) * first == len(typed)
	want := typed[:first] if cycling else typed
	n := len(m.entries)
	at := entry_index(m.entries[:], c.focus)
	start := at + 1 if cycling || at < 0 else at
	for i in 0 ..< n {
		entry := m.entries[(start + i) % n]
		if !fold_prefix(entry.title, want) do continue
		focus(c, entry.id, true)
		c.reveal = entry.id
		return
	}
}

@(private = "file")
entry_index :: proc(entries: []Entry, id: Id) -> int {
	for entry, i in entries do if entry.id == id do return i
	return -1
}

@(private = "file")
fold_prefix :: proc(str, prefix: string) -> bool {
	rest := str
	for want in prefix {
		got, n := utf8.decode_rune_in_string(rest)
		if n == 0 || unicode.to_lower(got) != unicode.to_lower(want) do return false
		rest = rest[n:]
	}
	return true
}

@(private = "file")
filter_matches :: proc(title, query: string) -> bool {
	words := query
	next_word: for word in strings.split_iterator(&words, " ") {
		for _, i in title do if fold_prefix(title[i:], word) do continue next_word
		if word != "" do return false
	}
	return true
}

@(private = "file")
picker_take_keys :: proc(c: ^Context, id: Id, p: ^Picker) {
	for q, i in c.queue {
		e, is_key := q.event.(input.Key_Event)
		if !is_key || q.used || !e.down || e.mods != {} || !is_within(c, q.focus, id) do continue
		#partial switch e.key {
		case .Enter:
			if !e.repeat do append(&p.keys, e.key)
		case .Up, .Down, .Page_Up, .Page_Down:
			append(&p.keys, e.key)
		case:
			continue
		}
		key_use(c, i)
	}
}

@(private = "file")
picker_key :: proc(c: ^Context, p: ^Picker, key: input.Key) {
	n := len(p.entries)
	if n == 0 do return
	at := entry_index(p.entries[:], p.active)
	#partial switch key {
	case .Enter:
		p.chosen = p.active
	case .Down:
		at = (at + 1) % n
	case .Up:
		at = (max(at, 0) + n - 1) % n
	case .Page_Down:
		at = min(at + PAGE_ROWS, n - 1)
	case .Page_Up:
		at = max(at - PAGE_ROWS, 0)
	}
	if at >= 0 do p.active = p.entries[at].id
	c.reveal = p.active
	c.rebuild = true
}

@(private = "file")
picker_default :: proc(p: ^Picker) -> Id {
	filtering := strings.trim_space(txt.edit_text(p.query)) != ""
	if !filtering {
		for entry in p.entries do if entry.checked do return entry.id
	}
	for entry in p.entries do if !entry.fixed do return entry.id
	for entry in p.entries do if entry.always || !filtering do return entry.id
	return 0
}

@(private = "file")
picker_note_empty :: proc(c: ^Context, p: ^Picker) {
	if len(p.entries) > 0 do return
	note := put_text(c, "No matches", .Body, c.theme.colors.text_muted, {align = .Center}, fill())
	note.height = dip(c.theme.metrics.row_height)
}

@(private = "file")
popup_body :: proc(c: ^Context, id: Id, style: Popup_Style, pad: Edges) {
	s := Stack_Style {
		pad = style.pad.? or_else pad,
		gap = style.gap,
	}
	body := id_child(id, "body")
	if style.height.kind == .Fit {
		block_push(c, scroll_column(c, body, s))
		return
	}
	s.flags = {.Clip}
	s.width, s.height = fill(), fill()
	block_push(c, stack_box(c, body, .Column, s))
}

@(private = "file")
modal_card :: proc(c: ^Context, id: Id, style: Popup_Style) -> ^Box {
	o := Overlay_Style {
		float    = popup_float(c, anchor_window(margin = 24)),
		dismiss  = {.Escape} if style.sticky else {.Escape, .Outside},
		scrim    = c.theme.colors.scrim,
		focus    = style.focus,
		focus_id = style.focus_id,
	}
	o.width = style.width if style.width != {} else fill(max = MODAL_WIDTH)
	o.height = style.height
	return overlay_begin(c, id, o)
}

@(private = "file")
close_button :: proc(c: ^Context, id: Id) -> bool {
	colors := &c.theme.colors
	b := box(c, id, {.Clickable, .Focusable, .No_Tab, .Keep_Focus})
	s := signal(c, b)
	b.width, b.height = dip(c.theme.metrics.icon_button), dip(c.theme.metrics.icon_button)
	b.paint.radii = c.theme.metrics.control_radius
	b.paint.fill = color_mix(color_alpha(colors.hover, s.hot_t), colors.down, s.down_t)
	style := c.theme.text[.Icon_Small]
	style.size = 10
	box_text(c, b, GLYPH_CLOSE, style, color_mix(colors.icon, colors.text, s.hot_t), {align = .Center})
	box_describe(b, .Button, "Close")
	return s.clicked
}
