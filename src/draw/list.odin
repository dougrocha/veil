package draw

import "core:math"

import txt "../text"

Color :: [4]u8

Rect :: struct {
	x, y, w, h: f32,
}

Radii :: [4]f32

WHITE :: Color{255, 255, 255, 255}

Layer :: enum u8 {
	Base,
	Float,
	Popup,
	Tooltip,
	Drag,
}

Clip :: struct {
	edges:  Vec4,
	radius: f32,
}

Gradient :: struct {
	from, to:   f32,
	horizontal: bool,
}

Rect_Style :: struct {
	fill:         Color,
	fill2:        Maybe(Color),
	stroke:       Color,
	stroke2:      Maybe(Color),
	stroke_width: f32,
	radii:        Radii,
	gradient:     Gradient,
}

List :: struct {
	prims:     [Layer][dynamic]Prim,
	layer:     Layer,
	layers:    [dynamic]Layer,
	clip:      Clip,
	clips:     [dynamic]Clip,
	opacity:   f32,
	opacities: [dynamic]f32,
	bounds:    Rect,
}

@(private)
ATLAS_REF :: u32(0x8000_0000)

@(private)
REF_INDEX_MASK :: u32(0xFFFF)

@(private)
REF_GENERATION_MASK :: u32(0x7FFF)

list_destroy :: proc(l: ^List) {
	for &layer in l.prims do delete(layer)
	delete(l.layers)
	delete(l.clips)
	delete(l.opacities)
	l^ = {}
}

list_reset :: proc(l: ^List, bounds: Rect) {
	for &layer in l.prims do clear(&layer)
	clear(&l.layers)
	clear(&l.clips)
	clear(&l.opacities)
	l.layer = .Base
	l.bounds = bounds
	l.clip = {
		edges = edges_of(bounds),
	}
	l.opacity = 1
}

list_count :: proc(l: ^List) -> int {
	count := 0
	for layer in l.prims do count += len(layer)
	return count
}

list_hash :: proc(l: ^List) -> u64 {
	Words :: [7][2]u64
	#assert(size_of(Prim) == size_of(Words))
	fold :: #force_inline proc "contextless" (h: u64, w: [2]u64) -> u64 {
		wide := u128(w.x ~ h) * u128(w.y ~ 0xe7037ed1a0b428db)
		return u64(wide) ~ u64(wide >> 64) ~ 0x589965cc75374cc3
	}
	h := u64(0x9e3779b97f4a7c15)
	for layer in l.prims {
		h = fold(h, {u64(len(layer)), 0x8ebc6af09c88c6e3})
		a, b := h, h ~ 0x1d8e4e27c47d124f
		for &w in (cast([^]Words)raw_data(layer))[:len(layer)] {
			a = fold(fold(fold(fold(a, w[0]), w[1]), w[2]), w[3])
			b = fold(fold(fold(b, w[4]), w[5]), w[6])
		}
		h = fold(a, {b, h})
	}
	return h
}

push_clip :: proc(l: ^List, r: Rect, radius: f32 = 0) {
	append(&l.clips, l.clip)
	outer := l.clip.edges
	inner := edges_of(r)
	edges := Vec4{max(outer[0], inner[0]), max(outer[1], inner[1]), min(outer[2], inner[2]), min(outer[3], inner[3])}
	edges[2] = max(edges[2], edges[0])
	edges[3] = max(edges[3], edges[1])
	shares_x := edges[0] == outer[0] || edges[2] == outer[2]
	shares_y := edges[1] == outer[1] || edges[3] == outer[3]
	l.clip = {
		edges  = edges,
		radius = max(radius, l.clip.radius) if shares_x && shares_y else radius,
	}
}

pop_clip :: proc(l: ^List) {
	l.clip = pop(&l.clips)
}

push_layer :: proc(l: ^List, layer: Layer) {
	append(&l.layers, l.layer)
	l.layer = layer
}

pop_layer :: proc(l: ^List) {
	l.layer = pop(&l.layers)
}

push_opacity :: proc(l: ^List, a: f32) {
	append(&l.opacities, l.opacity)
	l.opacity *= clamp(a, 0, 1)
}

pop_opacity :: proc(l: ^List) {
	l.opacity = pop(&l.opacities)
}

rect_snap :: proc(r: Rect) -> Rect {
	x0, y0 := math.round(r.x), math.round(r.y)
	x1, y1 := math.round(r.x + r.w), math.round(r.y + r.h)
	return {x0, y0, x1 - x0, y1 - y0}
}

rect_inset :: proc(r: Rect, d: f32) -> Rect {
	return {r.x + d, r.y + d, max(r.w - 2 * d, 0), max(r.h - 2 * d, 0)}
}

rect :: proc(l: ^List, r: Rect, fill: Color, radii: Radii = {}) {
	emit(l, Prim{rect = vec_of(r), radii = radii, fill = fill, fill2 = fill, kind = .Rect})
}

box :: proc(l: ^List, r: Rect, style: Rect_Style) {
	p := Prim {
		rect         = vec_of(r),
		radii        = style.radii,
		fill         = style.fill,
		fill2        = style.fill2.? or_else style.fill,
		stroke       = style.stroke,
		stroke2      = style.stroke2.? or_else style.stroke,
		stroke_width = style.stroke_width,
		kind         = .Rect,
	}
	set_gradient(&p, r, style.gradient)
	emit(l, p)
}

shadow :: proc(l: ^List, r: Rect, radii: Radii, blur: f32, offset: Vec2, color: Color, spread: f32 = 0) {
	s := Rect{r.x + offset.x - spread, r.y + offset.y - spread, r.w + 2 * spread, r.h + 2 * spread}
	grown := radii
	for &corner in grown do corner = max(corner + spread, 0)
	emit(l, Prim{rect = vec_of(s), radii = grown, fill = color, fill2 = color, blur = max(blur, 0), kind = .Shadow})
}

image :: proc(
	l: ^List,
	r: Rect,
	t: Texture,
	uv: [4]f32 = {0, 0, 1, 1},
	radii: Radii = {},
	tint: Color = WHITE,
	stroke: Color = {},
	stroke_width: f32 = 0,
) {
	emit(
		l,
		Prim {
			rect = vec_of(r),
			uv = uv,
			radii = radii,
			fill = tint,
			fill2 = tint,
			stroke = stroke,
			stroke2 = stroke,
			stroke_width = stroke_width,
			texture = texture_ref(t),
			kind = .Image,
		},
	)
}

arc :: proc(l: ^List, center: Vec2, outer_radius, width, start, sweep: f32, color: Color) {
	r := Rect{center.x - outer_radius, center.y - outer_radius, 2 * outer_radius, 2 * outer_radius}
	emit(
		l,
		Prim {
			rect = vec_of(r),
			uv = {start, sweep, 0, 0},
			fill = color,
			fill2 = color,
			stroke_width = width,
			kind = .Arc,
		},
	)
}

glyph :: proc(l: ^List, q: txt.Glyph_Quad, color: Color) {
	if q.page < 0 || q.width <= 0 || q.height <= 0 do return
	kind := glyph_kind(q.kind)
	emit(
		l,
		Prim {
			rect = {q.pos.x, q.pos.y, f32(q.width), f32(q.height)},
			uv = {f32(q.x), f32(q.y), f32(q.x + q.width), f32(q.y + q.height)},
			fill = glyph_fill(kind, color),
			texture = TextureIndex(ATLAS_REF | u32(q.page)),
			kind = kind,
			flags = PRIM_FLAG_ICON if q.kind == .Icon else 0,
		},
	)
}

// Marks a saved glyph's page as in use, so drawing it again can't show another glyph's pixels.
glyph_keep :: proc(p: Prim, s: ^txt.System) {
	if u32(p.texture) & ATLAS_REF == 0 do return
	txt.atlas_page_use(s, int(u32(p.texture) & ~ATLAS_REF))
}

text :: proc(l: ^List, s: ^txt.System, layout: ^txt.Layout, origin: Vec2, colors: []Color) {
	edges := l.clip.edges
	for g in layout.glyphs {
		x, y := origin.x + g.pos.x, origin.y + g.pos.y
		reach := g.size * 2
		if x - reach > edges[2] || x + reach < edges[0] || y - reach > edges[3] || y + reach < edges[1] do continue
		q, ok := txt.glyph_quad(s, g, origin)
		if !ok do continue
		color := colors[int(g.color) % len(colors)] if len(colors) > 0 else WHITE
		glyph(l, q, color)
	}
}

@(private)
texture_ref :: proc(t: Texture) -> TextureIndex {
	return TextureIndex((t.index & REF_INDEX_MASK) | (t.generation & REF_GENERATION_MASK) << 16)
}

@(private = "file")
glyph_kind :: proc(kind: txt.Glyph_Kind) -> Prim_Kind {
	switch kind {
	case .Mask, .Icon:
		return .Glyph_Mask
	case .Lcd:
		return .Glyph_Lcd
	case .Color:
		return .Glyph_Color
	}
	return .Glyph_Mask
}

@(private = "file")
glyph_fill :: proc(kind: Prim_Kind, color: Color) -> Color {
	return {255, 255, 255, color[3]} if kind == .Glyph_Color else color
}

@(private = "file")
set_gradient :: proc(p: ^Prim, r: Rect, g: Gradient) {
	extent := r.w if g.horizontal else r.h
	p.gradient = {g.from, g.to} if g.to > g.from else {0, extent}
	if g.horizontal do p.flags |= PRIM_FLAG_HORIZONTAL
}

@(private = "file")
edges_of :: proc(r: Rect) -> Vec4 {
	return {r.x, r.y, r.x + r.w, r.y + r.h}
}

@(private = "file")
vec_of :: proc(r: Rect) -> Vec4 {
	return {r.x, r.y, r.w, r.h}
}

@(private = "file")
fade :: proc(c: Color, opacity: f32) -> Color {
	return {c[0], c[1], c[2], u8(math.round(f32(c[3]) * opacity))}
}

@(private = "file")
reach :: proc(p: Prim) -> f32 {
	#partial switch p.kind {
	case .Shadow:
		return p.blur * 1.5 + 1
	case .Glyph_Mask, .Glyph_Lcd, .Glyph_Color:
		return 0
	}
	return 1
}

@(private = "file")
emit :: proc(l: ^List, p: Prim) {
	p := p
	edges := l.clip.edges
	margin := reach(p)
	if p.rect[0] - margin >= edges[2] || p.rect[1] - margin >= edges[3] do return
	if p.rect[0] + p.rect[2] + margin <= edges[0] || p.rect[1] + p.rect[3] + margin <= edges[1] do return
	if edges[2] <= edges[0] || edges[3] <= edges[1] do return
	if p.rect[2] <= 0 || p.rect[3] <= 0 do return
	p.clip = edges
	p.clip_radius = l.clip.radius
	if l.opacity < 1 {
		p.fill = fade(p.fill, l.opacity)
		p.fill2 = fade(p.fill2, l.opacity)
		p.stroke = fade(p.stroke, l.opacity)
		p.stroke2 = fade(p.stroke2, l.opacity)
	}
	append(&l.prims[l.layer], p)
}
