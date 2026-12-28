package text

import "base:runtime"
import "core:hash"
import "core:slice"

LAYOUT_KEEP_FRAMES :: 2
LAYOUT_CACHE_BYTES :: 4 << 20

System :: struct {
	raster:       Rasterizer,
	shaper:       Shaper,
	mode:         Raster_Mode,
	atlas:        Atlas,
	layouts:      map[u64]^Cached_Layout,
	layout_bytes: int,
	frame:        u64,
	allocator:    runtime.Allocator,
	empty:        Layout,

	// Keys in layouts, which may be gone.
	splice_sources: [SPLICE_SOURCES]u64,
	splice_next:    int,
}

Cached_Layout :: struct {
	layout: Layout,
	text:   string,
	params: Params,
	spans:  []Span,
	used:   u64,
	bytes:  int,
}

@(private = "file")
Idle_Layout :: struct {
	key:  u64,
	used: u64,
}

system_init :: proc(
	s: ^System,
	raster: Rasterizer,
	shaper: Shaper,
	mode: Raster_Mode,
	atlas: Atlas_Desc = {},
	allocator := context.allocator,
) -> bool {
	if raster.raster == nil || shaper.shape == nil {
		return false
	}
	s^ = {}
	s.raster = raster
	s.shaper = shaper
	s.mode = mode
	s.allocator = allocator
	s.layouts.allocator = allocator
	atlas_init(&s.atlas, atlas)
	return true
}

system_destroy :: proc(s: ^System) {
	for _, entry in s.layouts {
		cached_free(s, entry)
	}
	delete(s.layouts)
	atlas_destroy(&s.atlas)
	if s.shaper.destroy != nil {
		s.shaper.destroy(s.shaper.data)
	}
	if s.raster.destroy != nil {
		s.raster.destroy(s.raster.data)
	}
	s^ = {}
}

frame_end :: proc(s: ^System) {
	if s.layout_bytes > LAYOUT_CACHE_BYTES {
		layouts_trim(s, LAYOUT_CACHE_BYTES / 2)
	}
	s.frame += 1
}

layout_make :: proc(
	s: ^System,
	str: string,
	p: Params,
	spans: []Span = nil,
	allocator := context.allocator,
) -> (
	Layout,
	bool,
) {
	out: Layout
	if !s.shaper.shape(s.shaper.data, str, p, spans, &out, allocator) {
		layout_destroy(&out, allocator)
		return {}, false
	}
	return out, true
}

layout :: proc(s: ^System, str: string, p: Params, spans: []Span = nil) -> ^Layout {
	key := layout_hash(str, p, spans)
	if entry, found := s.layouts[key]; found {
		if entry.text == str && entry.params == p && spans_equal(entry.spans, spans) {
			entry.used = s.frame
			return &entry.layout
		}
		cached_free(s, entry)
		delete_key(&s.layouts, key)
	}
	built, ok := layout_splice(s, str, p, spans, s.allocator)
	if !ok {
		built, ok = layout_make(s, str, p, spans, s.allocator)
	}
	if !ok {
		return &s.empty
	}
	entry := new(Cached_Layout, s.allocator)
	entry.layout = built
	entry.text = clone_string(str, s.allocator)
	entry.params = p
	entry.spans = clone_spans(spans, s.allocator)
	entry.used = s.frame
	entry.bytes = cached_bytes(entry)
	s.layouts[key] = entry
	s.layout_bytes += entry.bytes
	splice_remember(s, key, str, p, spans)
	return &entry.layout
}

measure :: proc(s: ^System, str: string, p: Params) -> Vec2 {
	return layout(s, str, p).size
}

@(private = "file")
layouts_trim :: proc(s: ^System, target: int) {
	idle := make([dynamic]Idle_Layout, context.temp_allocator)
	for key, entry in s.layouts {
		if s.frame - entry.used >= LAYOUT_KEEP_FRAMES {
			append(&idle, Idle_Layout{key, entry.used})
		}
	}
	slice.sort_by(idle[:], proc(a, b: Idle_Layout) -> bool {return a.used < b.used})
	for old in idle {
		if s.layout_bytes <= target {
			return
		}
		cached_free(s, s.layouts[old.key])
		delete_key(&s.layouts, old.key)
	}
}

@(private = "file")
cached_bytes :: proc(entry: ^Cached_Layout) -> int {
	l := &entry.layout
	shaped := slice.size(l.lines) + slice.size(l.glyphs) + slice.size(l.clusters) + slice.size(l.visual)
	return size_of(Cached_Layout) + len(entry.text) + slice.size(entry.spans) + shaped
}

@(private = "file")
cached_free :: proc(s: ^System, entry: ^Cached_Layout) {
	s.layout_bytes -= entry.bytes
	layout_destroy(&entry.layout, s.allocator)
	delete(entry.text, s.allocator)
	delete(entry.spans, s.allocator)
	free(entry, s.allocator)
}

@(private = "file")
clone_string :: proc(str: string, allocator: runtime.Allocator) -> string {
	bytes := make([]u8, len(str), allocator)
	copy(bytes, str)
	return string(bytes)
}

@(private = "file")
clone_spans :: proc(spans: []Span, allocator: runtime.Allocator) -> []Span {
	if len(spans) == 0 {
		return nil
	}
	out := make([]Span, len(spans), allocator)
	copy(out, spans)
	return out
}

@(private = "file")
spans_equal :: proc(a, b: []Span) -> bool {
	if len(a) != len(b) {
		return false
	}
	for x, i in a {
		if x != b[i] {
			return false
		}
	}
	return true
}

@(private = "file")
layout_hash :: proc(str: string, p: Params, spans: []Span) -> u64 {
	h := hash.fnv64a(transmute([]u8)str)
	mix :: proc(h: u64, v: u64) -> u64 {
		x := h ~ v
		x *= 0x100000001b3
		return x ~ (x >> 29)
	}
	st := p.style
	h = mix(h, u64(st.family) | u64(st.weight) << 8 | u64(st.italic) << 24 | u64(st.tabular) << 25)
	h = mix(h, u64(transmute(u32)st.size_dip) | u64(transmute(u32)p.scale) << 32)
	h = mix(h, u64(transmute(u32)p.max_width) | u64(transmute(u32)p.line_height) << 32)
	h = mix(h, u64(p.max_lines) ~ (u64(p.wrap) << 56 | u64(p.trim) << 48 | u64(p.align) << 40))
	for sp in spans {
		h = mix(h, u64(sp.start) | u64(sp.end) << 32)
		h = mix(h, u64(sp.weight) | u64(sp.color) << 16)
	}
	return h
}
