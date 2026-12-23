package text

import "base:intrinsics"
import "base:runtime"
import "core:c"
import "core:math"
import "core:os"
import kb "shared:kb_text_shape"

// kb slows down badly past 65536 codepoints in one go, and its breaker loses where a script starts
// past 32768, so a longer line is broken and shaped in pieces.
LINUX_PIECE :: 16 << 10

// DirectWrite's default: a tab stop every four ems.
LINUX_TAB_EMS :: 4

// Shapes left to right only. Right-to-left text is laid out in logical order.
Linux_Shaper :: struct {
	raster:    ^Freetype_Rasterizer,
	contexts:  map[Face_Id]^kb.shape_context, // one font each, nil for a font kb can't load
	allocator: runtime.Allocator, // kb keeps a pointer to this
}

@(private = "file")
Shaped_Glyph :: struct {
	id:        u16,
	codepoint: int, // index into the run
	advance:   i32,
	offset:    [2]i32,
}

@(private = "file")
Builder :: struct {
	shaper: ^Linux_Shaper,
	p:      Params,
	spans:  []Span,
	em:     f32,
	base:   Face,
	lines:  Lines,
}

linux_shaper_create :: proc(r: ^Freetype_Rasterizer) -> (s: ^Linux_Shaper, ok: bool) {
	if r == nil do return nil, false
	s = new(Linux_Shaper)
	s.raster = r
	s.allocator = context.allocator
	s.contexts = make(map[Face_Id]^kb.shape_context)
	return s, true
}

linux_shaper_destroy :: proc(s: ^Linux_Shaper) {
	if s == nil do return
	for _, ctx in s.contexts {
		if ctx != nil do kb.DestroyShapeContext(ctx)
	}
	delete(s.contexts)
	free(s, s.allocator)
}

linux_shaper :: proc(s: ^Linux_Shaper) -> Shaper {
	return Shaper{data = s, shape = linux_shape_proc, destroy = linux_shaper_destroy_proc}
}

// ui_font names the family an app wants for Family.UI, ahead of the defaults.
linux_system_init :: proc(
	sys: ^System,
	mode: Raster_Mode,
	atlas: Atlas_Desc = {},
	ui_font := "",
) -> (
	r: ^Freetype_Rasterizer,
	s: ^Linux_Shaper,
	ok: bool,
) {
	r = freetype_create(ui_font) or_return
	s, ok = linux_shaper_create(r)
	if ok && system_init(sys, freetype_rasterizer(r), linux_shaper(s), mode, atlas) do return r, s, true
	linux_shaper_destroy(s)
	freetype_destroy(r)
	return nil, nil, false
}

@(private = "file")
linux_shaper_destroy_proc :: proc(data: rawptr) {
	linux_shaper_destroy((^Linux_Shaper)(data))
}

@(private = "file")
linux_face :: proc(b: ^Builder, weight: u16) -> (Face, bool) {
	raster := freetype_rasterizer(b.shaper.raster)
	return raster.face(raster.data, b.p.style.family, weight, b.p.style.italic, b.p.style.size_dip)
}

@(private = "file")
linux_context :: proc(s: ^Linux_Shaper, id: Face_Id) -> (^kb.shape_context, bool) {
	if ctx, found := s.contexts[id]; found do return ctx, ctx != nil
	face := s.raster.faces[id - 1]
	data, err := os.read_entire_file(face.path, s.allocator)
	if err != nil do return nil, false
	// kb builds its own copy of what it needs.
	defer delete(data, s.allocator)

	// Where FreeType put the face on its axes, whether by a named instance or by coordinates.
	variations: []kb.variation
	mm: ^FT_MM_Var
	if FT_Get_MM_Var(face.ft, &mm) == 0 {
		defer FT_Done_MM_Var(s.raster.library, mm)
		coords := make([]FT_Fixed, mm.num_axis, context.temp_allocator)
		if FT_Get_Var_Design_Coordinates(face.ft, mm.num_axis, raw_data(coords)) == 0 {
			variations = make([]kb.variation, mm.num_axis, context.temp_allocator)
			for &v, i in variations {
				// kb packs a tag from its last letter down.
				v = {intrinsics.byte_swap(u32(mm.axis[i].tag)), f32(coords[i]) / 65536}
			}
		}
	}

	ctx := kb.CreateShapeContext(kb.AllocatorFromOdinAllocator(&s.allocator))
	if ctx == nil do return nil, false
	// The high half of the index is FreeType's named instance.
	if kb.ShapePushFontFromMemory2(ctx, data, c.int(face.index & 0xFFFF), variations) == nil {
		// Remember a font kb can't load, but try again after running out of memory.
		if kb.ShapeError(ctx) != .OUT_OF_MEMORY do s.contexts[id] = nil
		kb.DestroyShapeContext(ctx)
		return nil, false
	}
	s.contexts[id] = ctx
	return ctx, true
}

// DirectWrite's whitespace, without the newlines.
@(private = "file")
linux_space :: proc(r: rune) -> bool {
	switch r {
	case '\t', ' ', 0xA0, 0x1680, 0x2000 ..= 0x200A, 0x202F, 0x205F, 0x3000:
		return true
	}
	return false
}

@(private = "file")
linux_weight :: proc(b: ^Builder, byte: int) -> u16 {
	weight := b.p.style.weight if b.p.style.weight > 0 else 400
	for span in b.spans {
		if span.weight != 0 && span.start <= byte && byte < span.end do weight = span.weight
	}
	return weight
}

// What may start at each codepoint, and the script in force there.
@(private = "file")
linux_breaks :: proc(text: []rune) -> (flags: []kb.break_flags, scripts: []kb.script) {
	flags = make([]kb.break_flags, len(text) + 1, context.temp_allocator)
	scripts = make([]kb.script, len(text) + 1, context.temp_allocator)
	// One codepoint at a time: kb's whole-string call slows down badly on long text.
	state: kb.break_state
	kb.BreakBegin(&state, .KBTS_DIRECTION_LTR, .NORMAL, {})
	for r, i in text {
		kb.BreakAddCodepoint(&state, r, 1, b32(i == len(text) - 1))
		for {
			found := kb.Break(&state) or_break
			at := clamp(int(found.Position), 0, len(text))
			flags[at] += found.Flags
			if .SCRIPT in found.Flags do scripts[at] = found.Script
		}
	}
	for i in 1 ..< len(scripts) {
		if .SCRIPT not_in flags[i] do scripts[i] = scripts[i - 1]
	}
	return
}

// Where a piece of a longer line ends: after its last space, or failing that at its last grapheme.
@(private = "file")
linux_piece_end :: proc(piece: []rune, flags: []kb.break_flags) -> int {
	last := len(piece)
	for i := len(piece) - 1; i > 0; i -= 1 {
		if .GRAPHEME not_in flags[i] do continue
		if piece[i - 1] == ' ' do return i
		if last == len(piece) do last = i
	}
	return last
}

// Shapes one run of a line, in one face and one script, starting at pen. at has the byte of each
// codepoint and one past the last, and flags likewise. Returns where the run ends.
@(private = "file")
linux_shape_run :: proc(
	b: ^Builder,
	text: []rune,
	at: []int,
	flags: []kb.break_flags,
	script: kb.script,
	pen: f32,
) -> (
	end: f32,
	ok: bool,
) {
	face := linux_face(b, linux_weight(b, at[0])) or_else b.base
	lines_face(&b.lines, face)
	ctx := linux_context(b.shaper, face.id) or_return
	count := len(text)

	kb.ShapeBegin(ctx, .KBTS_DIRECTION_LTR, .DONT_KNOW)
	if b.p.style.tabular do kb.ShapePushFeature(ctx, .tnum, 1)
	kb.ShapeBeginManualRuns(ctx)
	kb.ShapeNextManualRun(ctx, .KBTS_DIRECTION_LTR, script)
	for r in text do kb.ShapeCodepoint(ctx, r)
	kb.ShapeEndManualRuns(ctx)
	if b.p.style.tabular do _ = kb.ShapePopFeature(ctx, .tnum)
	kb.ShapeEnd(ctx)

	shaped := make([dynamic]Shaped_Glyph, 0, count, context.temp_allocator)
	for {
		run := kb.ShapeRun(ctx) or_break
		for {
			g := kb.GlyphIteratorNext(&run.Glyphs) or_break
			codepoint := clamp(int(g.UserIdOrCodepointIndex), 0, count - 1)
			append(&shaped, Shaped_Glyph{g.Id, codepoint, g.AdvanceX, {g.OffsetX, g.OffsetY}})
		}
	}
	if kb.ShapeError(ctx) != .NONE {
		// The error sticks to the context.
		kb.DestroyShapeContext(ctx)
		delete_key(&b.shaper.contexts, face.id)
		return pen, false
	}

	// later[i] is the first codepoint drawn by glyph i or any after it.
	later := make([]int, len(shaped) + 1, context.temp_allocator)
	later[len(shaped)] = count
	#reverse for g, i in shaped {
		later[i] = min(g.codepoint, later[i + 1])
	}
	// The pen where a codepoint starts glyphs of its own. A ligature or a reordered syllable has one.
	starts := make([]Maybe(f32), count, context.temp_allocator)
	starts[0] = pen
	scale := b.em / f32(face.units_per_em)
	x := pen
	seen := -1
	for g, i in shaped {
		if seen >= 0 && seen < later[i] do starts[later[i]] = x
		seen = max(seen, g.codepoint)
		append(
			&b.lines.glyphs,
			Placed_Glyph {
				pos = {x + f32(g.offset.x) * scale, -f32(g.offset.y) * scale},
				size = b.em,
				face = face.id,
				id = g.id,
				color = span_color(b.spans, at[g.codepoint]),
			},
		)
		x += f32(g.advance) * scale
	}

	// A cluster is a grapheme. Graphemes that share glyphs share their width evenly.
	first, graphemes := 0, 1
	for i in 1 ..= count {
		if i < count {
			if .GRAPHEME not_in flags[i] do continue
			if starts[i] == nil {
				graphemes += 1
				continue
			}
		}
		x0 := starts[first].?
		x1 := max(x0, starts[i].? if i < count else x)
		step := (x1 - x0) / f32(graphemes)
		for n in 0 ..< graphemes {
			next := first + 1
			for next < i && (.GRAPHEME not_in flags[next]) do next += 1
			cluster := Cluster {
				bytes = {at[first], at[next]},
				x0    = x0 + step * f32(n),
				x1    = x0 + step * f32(n + 1),
			}
			if linux_space(text[first]) do cluster.flags += {.Whitespace}
			if text[first] == 0xAD do cluster.flags += {.Soft_Hyphen}
			if .LINE_SOFT in flags[next] do cluster.flags += {.Wrap_After}
			append(&b.lines.clusters, cluster)
			first = next
		}
		graphemes = 1
	}
	return x, true
}

// Appends the glyphs and clusters of one hard line, which starts at byte start of the text.
@(private = "file")
linux_shape_line :: proc(b: ^Builder, str: string, start: int) -> bool {
	line := make([dynamic]rune, 0, len(str), context.temp_allocator)
	at := make([dynamic]int, 0, len(str) + 1, context.temp_allocator)
	for r, i in str {
		append(&line, r)
		append(&at, start + i)
	}
	append(&at, start + len(str))

	tab := b.em * LINUX_TAB_EMS
	pen: f32
	for from := 0; from < len(line); {
		piece := line[from:min(len(line), from + LINUX_PIECE)]
		flags, scripts := linux_breaks(piece)
		count := len(piece)
		if from + count < len(line) do count = linux_piece_end(piece, flags)

		for i := 0; i < count; {
			weight := linux_weight(b, at[from + i])
			if piece[i] == '\t' {
				lines_face(&b.lines, linux_face(b, weight) or_else b.base)
				next := (math.floor(pen / tab) + 1) * tab
				cluster := Cluster {
					bytes = {at[from + i], at[from + i + 1]},
					x0    = pen,
					x1    = next,
					flags = {.Whitespace},
				}
				if .LINE_SOFT in flags[i + 1] do cluster.flags += {.Wrap_After}
				append(&b.lines.clusters, cluster)
				pen = next
				i += 1
				continue
			}
			end := i + 1
			for ; end < count; end += 1 {
				// A style can't cut a grapheme.
				if .GRAPHEME not_in flags[end] do continue
				if piece[end] == '\t' || scripts[end] != scripts[i] || linux_weight(b, at[from + end]) != weight do break
			}
			run_at := at[from + i:from + end + 1]
			pen = linux_shape_run(b, piece[i:end], run_at, flags[i:end + 1], scripts[i], pen) or_return
			i = end
		}
		from += count
	}
	return true
}

@(private = "file")
linux_shape_proc :: proc(
	data: rawptr,
	str: string,
	p: Params,
	spans: []Span,
	out: ^Layout,
	allocator: runtime.Allocator,
) -> bool {
	b := Builder {
		shaper = (^Linux_Shaper)(data),
		p      = p,
		spans  = spans,
		em     = params_em(p),
		lines  = lines_make(str),
	}
	if !(b.em > 0) do return false
	b.base = linux_face(&b, linux_weight(&b, -1)) or_return
	for line, start in lines_next(&b.lines) {
		linux_shape_line(&b, line, start) or_return
	}
	lines_finish(&b.lines, p, b.base, out, allocator)
	return true
}
