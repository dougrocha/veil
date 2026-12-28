package ui

import "core:hash"
import "core:math"
import "core:strings"

import "../draw"
import "../input"
import txt "../text"

Vec2 :: [2]f32
Rect :: draw.Rect

Id :: distinct u64

Id_Key :: union {
	Id,
	string,
}

Flag :: enum u32 {
	Clickable,
	Focusable,
	Block,
	Clip,
	Scroll_X,
	Scroll_Y,
	Wheel,
	Floating,
	Flow,
	Drag_Source,
	Drop_Target,
	Context_Menu,
	Text_Input,
	Raw_Keys,
	Keep_Focus,
	No_Tab,
}

Flags :: bit_set[Flag;u32]

Axis :: enum u8 {
	Column,
	Row,
}

Align :: enum u8 {
	Auto,
	Start,
	Center,
	End,
}

Justify :: enum u8 {
	Start,
	Center,
	End,
	Between,
}

Size_Kind :: enum u8 {
	Fit,
	Dip,
	Fill,
	Percent,
}

Size :: struct {
	kind:     Size_Kind,
	value:    f32,
	min, max: f32,
}

Edges :: [4]f32

Shadow :: struct {
	color:  Color,
	blur:   f32,
	offset: Vec2,
	spread: f32,
}

Paint :: struct {
	fill:         Color,
	fill2:        Maybe(Color),
	stroke:       Color,
	stroke2:      Maybe(Color),
	stroke_width: f32,
	radii:        draw.Radii,
	shadows:      [2]Shadow,
}

Ring :: enum u8 {
	None,
	Outside,
	Inside,
}

Region :: enum u8 {
	None,
	Client,
	Caption,
	Minimize,
	Maximize,
	Close,
}

Place :: struct {
	at:     Vec2,
	pivot:  Vec2,
	offset: Vec2,
}

Text_Options :: struct {
	wrap:      txt.Wrap,
	trim:      txt.Trim,
	align:     txt.Align,
	max_lines: int,
	spans:     []txt.Span,
	colors:    []Color,
}

Box_Text :: struct {
	str:     string,
	params:  txt.Params,
	spans:   []txt.Span,
	colors:  []Color,
	natural: Vec2,
	size:    Vec2,
	bounded: bool,
}

Draw_Proc :: proc(c: ^Context, b: ^Box, l: ^draw.List)

Box :: struct {
	ctx:       ^Context,
	id:        Id,
	seed:      Id,
	owner:     Id,
	flags:     Flags,
	parent:    ^Box,
	first:     ^Box,
	last:      ^Box,
	next:      ^Box,
	state:     ^State,
	axis:      Axis,
	width:     Size,
	height:    Size,
	pad:       Edges,
	gap:       f32,
	line_gap:  f32,
	align:     Align,
	justify:   Justify,
	self:      Align,
	place:     Place,
	paint:     Paint,
	ring:      Ring,
	opacity:   f32,
	scale:     f32,
	disabled:  bool,
	block:     bool,
	cursor:    Maybe(input.Cursor),
	region:    Region,
	text:      ^Box_Text,
	draw:      Draw_Proc,
	draw_over: Draw_Proc,
	draw_data: rawptr,
	role:      Role,
	name:      string,
	value:     string,
	marks:     Marks,
	rect:      Rect,
	natural:   Vec2,
	minimum:   Vec2,
	extent:    Vec2,
}

Stack_Style :: struct {
	flags:    Flags,
	width:    Size,
	height:   Size,
	pad:      Edges,
	gap:      f32,
	line_gap: f32,
	align:    Align,
	justify:  Justify,
	paint:    Paint,
}

dip :: proc(v: f32) -> Size {
	return {kind = .Dip, value = v}
}

fit :: proc(min: f32 = 0, max: f32 = 0) -> Size {
	return {kind = .Fit, min = min, max = max}
}

fill :: proc(weight: f32 = 1, min: f32 = 0, max: f32 = 0) -> Size {
	return {kind = .Fill, value = weight, min = min, max = max}
}

percent :: proc(fraction: f32, min: f32 = 0, max: f32 = 0) -> Size {
	return {kind = .Percent, value = fraction, min = min, max = max}
}

pad_all :: proc(v: f32) -> Edges {
	return {v, v, v, v}
}

pad_xy :: proc(x, y: f32) -> Edges {
	return {x, y, x, y}
}

px :: proc(c: ^Context, v: f32) -> f32 {
	return math.round(v * c.scale)
}

to_dip :: proc(c: ^Context, v: f32) -> f32 {
	return v / c.scale
}

hairline :: proc(c: ^Context) -> Size {
	return dip(to_dip(c, stroke_px(c, 1)))
}

stroke_px :: proc(c: ^Context, v: f32) -> f32 {
	return max(1, math.floor(v * c.scale)) if v > 0 else 0
}

rect_contains :: proc(r: Rect, p: Vec2) -> bool {
	return p.x >= r.x && p.y >= r.y && p.x < r.x + r.w && p.y < r.y + r.h
}

rect_intersect :: proc(a, b: Rect) -> Rect {
	x0, y0 := max(a.x, b.x), max(a.y, b.y)
	x1, y1 := min(a.x + a.w, b.x + b.w), min(a.y + a.h, b.y + b.h)
	return {x0, y0, max(x1 - x0, 0), max(y1 - y0, 0)}
}

rect_empty :: proc(r: Rect) -> bool {
	return r.w <= 0 || r.h <= 0
}

id_child :: proc "contextless" (parent: Id, key: string, index: int = 0) -> Id {
	seed := transmute([16]u8)[2]u64{u64(parent), u64(index)}
	h := hash.fnv64a(seed[:])
	h = hash.fnv64a(transmute([]u8)key, h)
	h ~= h >> 32
	h *= 0xd6e8feb86659fd93
	h ~= h >> 32
	return Id(max(h, 1))
}

id_root :: proc "contextless" (key: string, index: int = 0) -> Id {
	return id_child(0, key, index)
}

id :: proc(c: ^Context, key: string, index: int = 0) -> Id {
	return id_child(parent_box(c).seed, key, index)
}

@(private)
key_id :: proc(c: ^Context, key: Id_Key, own: Id_Key = nil) -> Id {
	switch k in key {
	case Id:
		if k != 0 do return k
	case string:
		return id(c, k)
	}
	return key_id(c, own) if own != nil else 0
}

@(private)
pointer_id :: proc(c: ^Context, pointer: rawptr) -> Id {
	return id(c, "", int(uintptr(pointer)))
}

parent_box :: proc(c: ^Context) -> ^Box {
	return c.stack[len(c.stack) - 1]
}

box :: proc(c: ^Context, id: Id = 0, flags: Flags = {}) -> ^Box {
	parent := parent_box(c)
	b := box_new(c, id, flags, parent)
	b.owner = parent.owner
	b.disabled = parent.disabled
	b.parent = parent
	if parent.last == nil {
		parent.first = b
	} else {
		parent.last.next = b
	}
	parent.last = b
	return b
}

push :: proc(c: ^Context, b: ^Box) {
	append(&c.stack, b)
}

pop :: proc(b: ^Box) {
	top := builtin_pop(&b.ctx.stack)
	assert(top == b, "ui: boxes popped out of order")
}

@(private)
UNPOPPED :: "ui: a box pushed inside a block was never popped"

block_push :: proc(c: ^Context, b: ^Box) {
	b.block = true
	push(c, b)
}

block_end :: proc(c: ^Context) {
	b := parent_box(c)
	assert(b.block, UNPOPPED)
	pop(b)
}

@(deferred_in = within_end, require_results)
within :: proc(c: ^Context, b: ^Box) -> bool {
	push(c, b)
	return true
}

@(private = "file")
within_end :: proc(c: ^Context, b: ^Box) {
	assert(parent_box(c) == b, UNPOPPED)
	pop(b)
}

@(deferred_in = stack_end, require_results)
row :: proc(c: ^Context, s: Stack_Style = {}, id: Id_Key = nil) -> bool {
	block_push(c, stack_box(c, key_id(c, id), .Row, s))
	return true
}

row_begin :: proc(c: ^Context, s: Stack_Style = {}, id: Id_Key = nil) -> ^Box {
	b := stack_box(c, key_id(c, id), .Row, s)
	push(c, b)
	return b
}

@(deferred_in = stack_end, require_results)
column :: proc(c: ^Context, s: Stack_Style = {}, id: Id_Key = nil) -> bool {
	block_push(c, stack_box(c, key_id(c, id), .Column, s))
	return true
}

column_begin :: proc(c: ^Context, s: Stack_Style = {}, id: Id_Key = nil) -> ^Box {
	b := stack_box(c, key_id(c, id), .Column, s)
	push(c, b)
	return b
}

@(private = "file")
stack_end :: proc(c: ^Context, _: Stack_Style, _: Id_Key) {
	block_end(c)
}

stack_box :: proc(c: ^Context, id: Id, axis: Axis, s: Stack_Style) -> ^Box {
	b := box(c, id, s.flags)
	b.axis = axis
	stack_style(b, s)
	return b
}

stack_style :: proc(b: ^Box, s: Stack_Style) {
	b.width = s.width
	b.height = s.height
	b.pad = s.pad
	b.gap = s.gap
	b.line_gap = s.line_gap
	b.align = s.align
	b.justify = s.justify
	b.paint = s.paint
}

spacer :: proc(c: ^Context, size: Size) -> ^Box {
	b := box(c)
	if parent_box(c).axis == .Row {
		b.width = size
	} else {
		b.height = size
	}
	return b
}

box_text :: proc(c: ^Context, b: ^Box, str: string, style: Text_Style, color: Color, options := Text_Options{}) {
	t := frame_new(c, Box_Text)
	t.str = frame_string(c, str)
	t.params = {
		style = {
			family = style.family,
			weight = style.weight,
			size_dip = style.size,
			italic = style.italic,
			tabular = style.tabular,
		},
		scale = c.scale,
		max_lines = options.max_lines,
		wrap = options.wrap,
		trim = options.trim,
		align = options.align,
		line_height = px(c, style.line_height),
	}
	if len(options.spans) > 0 {
		t.spans = make([]txt.Span, len(options.spans), c.allocator)
		copy(t.spans, options.spans)
	}
	t.colors = make([]Color, max(len(options.colors), 1), c.allocator)
	t.colors[0] = color
	copy(t.colors, options.colors)
	b.text = t
}

box_describe :: proc(b: ^Box, role: Role, name: string, value := "", marks: Marks = {}) {
	b.role = role
	b.name = frame_string(b.ctx, name)
	b.value = frame_string(b.ctx, value)
	b.marks = marks
}

frame_new :: proc(c: ^Context, $T: typeid) -> ^T {
	return new(T, c.allocator)
}

frame_string :: proc(c: ^Context, str: string) -> string {
	return strings.clone(str, c.allocator) if len(str) > 0 else ""
}

box_radii :: proc(c: ^Context, b: ^Box, grow: f32 = 0) -> draw.Radii {
	radii := b.paint.radii * c.scale
	if grow != 0 {
		for &r in radii do r = max(r + grow, 0) if r > 0 else 0
	}
	return radii
}

box_inner :: proc(c: ^Context, b: ^Box) -> Rect {
	l, t, r, d := px(c, b.pad[0]), px(c, b.pad[1]), px(c, b.pad[2]), px(c, b.pad[3])
	return {b.rect.x + l, b.rect.y + t, max(b.rect.w - l - r, 0), max(b.rect.h - t - d, 0)}
}

draw_text :: proc(c: ^Context, l: ^draw.List, layout: ^txt.Layout, origin: Vec2, colors: []Color) {
	if c.discarded do return
	first := len(l.prims[l.layer])
	draw.text(l, c.text, layout, origin, colors)
	count := len(l.prims[l.layer]) - first
	if c.scaling > 0 && count > 0 do append(&c.text_runs, Text_Run{l.layer, first, count})
}

@(private)
Text_Run :: struct {
	layer: draw.Layer,
	first: int,
	count: int,
}

@(private)
box_new :: proc(c: ^Context, id: Id, flags: Flags, parent: ^Box) -> ^Box {
	b := frame_new(c, Box)
	b.ctx = c
	b.id = id
	b.flags = flags
	b.opacity = 1
	b.scale = 1
	b.seed = parent.seed if parent != nil else 0
	c.box_count += 1
	if id == 0 do return b
	if b.id in c.live do c.duplicate_ids += 1
	for (b.id in c.live) {
		b.id = id_child(b.id, "duplicate")
	}
	b.seed = b.id
	b.state = state_touch(c, b.id)
	c.live[b.id] = b
	return b
}

@(private)
box_measure_text :: proc(c: ^Context, t: ^Box_Text, max_width: f32) -> Vec2 {
	p := t.params
	p.max_width = max_width
	size := c.measure.measure(c.measure.data, t.str, p, t.spans)
	return {math.ceil(size.x), math.ceil(size.y)}
}

@(private)
Walk :: struct {
	list:     ^draw.List,
	hits:     int,
	semantic: int,
	depth:    int,
	inert:    bool,
}

@(private)
box_emit :: proc(c: ^Context, b: ^Box, w: Walk) {
	w := w
	l := w.list
	layer := l.layer
	first := len(l.prims[layer])
	outer := l.clip.edges
	if b.scale != 1 do c.scaling += 1
	if b.opacity < 1 do draw.push_opacity(l, b.opacity)

	box_record(c, b, &w)
	box_paint(c, b, l)
	if b.draw != nil do b.draw(c, b, l)
	if b.text != nil do box_draw_text(c, b, l)

	clips := b.flags & {.Clip, .Scroll_X, .Scroll_Y} != {}
	if clips do draw.push_clip(l, b.rect, box_radii(c, b)[0])
	for child := b.first; child != nil; child = child.next do box_emit(c, child, w)
	if clips do draw.pop_clip(l)

	if b.draw_over != nil do b.draw_over(c, b, l)
	box_ring(c, b, l)
	if b.opacity < 1 do draw.pop_opacity(l)
	if b.scale != 1 {
		prims_scale(c, l, layer, first, b.rect, outer, b.scale)
		c.scaling -= 1
	}
}

@(private = "file")
box_paint :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	p := &b.paint
	radii := box_radii(c, b)
	for s in p.shadows {
		if s.color[3] == 0 do continue
		draw.shadow(l, b.rect, radii, s.blur * c.scale, s.offset * c.scale, s.color, s.spread * c.scale)
	}
	fill2 := p.fill2.? or_else p.fill
	stroke2 := p.stroke2.? or_else p.stroke
	stroked := p.stroke_width > 0 && (p.stroke[3] > 0 || stroke2[3] > 0)
	if p.fill[3] == 0 && fill2[3] == 0 && !stroked do return
	draw.box(
		l,
		b.rect,
		{
			fill = p.fill,
			fill2 = p.fill2,
			stroke = p.stroke,
			stroke2 = p.stroke2,
			stroke_width = stroke_px(c, p.stroke_width) if stroked else 0,
			radii = radii,
		},
	)
}

@(private = "file")
box_draw_text :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	if c.text == nil || len(b.text.str) == 0 do return
	t := b.text
	inner := box_inner(c, b)
	p := t.params
	if t.bounded do p.max_width = inner.w
	layout := txt.layout(c.text, t.str, p, t.spans)
	at := Vec2{inner.x, inner.y + math.floor(max(inner.h - t.size.y, 0) / 2)}
	if !t.bounded {
		free := max(inner.w - t.natural.x, 0)
		switch t.params.align {
		case .Start:
		case .Center:
			at.x += math.floor(free / 2)
		case .End:
			at.x += free
		}
	}
	draw_text(c, l, layout, at, t.colors)
}

@(private = "file")
box_ring :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	if b.ring == .None || b.state == nil do return
	shown := c.focus == b.id && c.focus_ring && c.frame.window_active && !b.disabled
	t := track_step(c, &b.state.ring, 1 if shown else 0, ANIM_FAST)
	if t <= 0 do return
	width := stroke_px(c, c.theme.metrics.focus_ring_width)
	grow := width + px(c, c.theme.metrics.focus_ring_offset - 1) if b.ring == .Outside else 0
	draw.box(
		l,
		draw.rect_inset(b.rect, -grow),
		{
			stroke = color_alpha(c.theme.colors.focus_ring, t),
			stroke_width = width,
			radii = box_radii(c, b, grow),
		},
	)
}

@(private = "file")
prims_scale :: proc(c: ^Context, l: ^draw.List, layer: draw.Layer, first: int, r: Rect, outer: [4]f32, s: f32) {
	center := Vec2{r.x + r.w / 2, r.y + r.h / 2}
	prims := l.prims[layer][:]
	run := 0
	for i := first; i < len(prims); {
		for run < len(c.text_runs) && (c.text_runs[run].layer != layer || c.text_runs[run].first < i) do run += 1
		if run < len(c.text_runs) && c.text_runs[run].first == i {
			glyphs := prims[i:][:c.text_runs[run].count]
			last := glyphs[len(glyphs) - 1].rect
			middle := Vec2{(glyphs[0].rect[0] + last[0] + last[2]) / 2, glyphs[0].rect[1]}
			shift := (middle - center) * (s - 1)
			shift = {math.round(shift.x), math.round(shift.y)}
			for &p in glyphs {
				p.rect[0] += shift.x
				p.rect[1] += shift.y
				clip_scale(&p, center, outer, s)
			}
			i += len(glyphs)
			continue
		}
		p := &prims[i]
		p.rect = {
			center.x + (p.rect[0] - center.x) * s,
			center.y + (p.rect[1] - center.y) * s,
			p.rect[2] * s,
			p.rect[3] * s,
		}
		p.radii *= s
		p.blur *= s
		clip_scale(p, center, outer, s)
		i += 1
	}
}

@(private = "file")
clip_scale :: proc(p: ^draw.Prim, center: Vec2, outer: [4]f32, s: f32) {
	for &edge, i in p.clip {
		if edge == outer[i] do continue
		middle := center[i % 2]
		edge = middle + (edge - middle) * s
	}
}

@(private = "file")
builtin_pop :: proc(stack: ^[dynamic]^Box) -> ^Box {
	top := stack[len(stack) - 1]
	resize(stack, len(stack) - 1)
	return top
}
