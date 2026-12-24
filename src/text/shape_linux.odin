package text

import "base:runtime"
import "core:c"
import "core:math"
import "core:unicode"
import "core:unicode/utf8"

import "freetype"
import "harfbuzz"

LINUX_TAB_EMS :: 4

Linux_Shaper :: struct {
	raster: ^Freetype_Rasterizer,
	fonts:  map[Face_Id]^harfbuzz.font,
	buffer: ^harfbuzz.buffer,
}

linux_shaper_create :: proc(r: ^Freetype_Rasterizer) -> ^Linux_Shaper {
	s := new(Linux_Shaper)
	s^ = {
		raster = r,
		fonts  = make(map[Face_Id]^harfbuzz.font),
		buffer = harfbuzz.buffer_create(),
	}
	return s
}

linux_shaper_destroy :: proc(s: ^Linux_Shaper) {
	for _, font in s.fonts do harfbuzz.font_destroy(font)
	harfbuzz.buffer_destroy(s.buffer)
	allocator := s.fonts.allocator
	delete(s.fonts)
	free(s, allocator)
}

linux_shaper :: proc(s: ^Linux_Shaper) -> Shaper {
	return Shaper {
		data = s,
		shape = linux_shape_proc,
		destroy = proc(data: rawptr) {linux_shaper_destroy((^Linux_Shaper)(data))},
	}
}

// ui_font names the family an app wants for Family.UI, ahead of the defaults.
linux_system_init :: proc(sys: ^System, mode: Raster_Mode, atlas: Atlas_Desc = {}, ui_font := "") -> bool {
	r := freetype_create(ui_font) or_return
	s := linux_shaper_create(r)
	if system_init(sys, freetype_rasterizer(r), linux_shaper(s), mode, atlas) do return true
	linux_shaper_destroy(s)
	freetype_destroy(r)
	return false
}

@(private = "file")
linux_font :: proc(s: ^Linux_Shaper, id: Face_Id) -> ^harfbuzz.font {
	if font, found := s.fonts[id]; found do return font
	ft := s.raster.faces[id - 1].ft
	face := harfbuzz.ft_face_create_referenced(ft)
	defer harfbuzz.face_destroy(face)
	font := harfbuzz.font_create(face)

	mm: ^freetype.MM_Var
	if freetype.Get_MM_Var(ft, &mm) == 0 {
		defer freetype.Done_MM_Var(s.raster.library, mm)
		fixed := make([]freetype.Fixed, mm.num_axis, context.temp_allocator)
		if freetype.Get_Var_Design_Coordinates(ft, mm.num_axis, raw_data(fixed)) == 0 {
			coords := make([]f32, mm.num_axis, context.temp_allocator)
			for &coord, i in coords do coord = f32(fixed[i]) / 65536
			harfbuzz.font_set_var_coords_design(font, raw_data(coords), c.uint(len(coords)))
		}
	}
	s.fonts[id] = font
	return font
}

@(private = "file")
Builder :: struct {
	shaper: ^Linux_Shaper,
	p:      Params,
	spans:  []Span,
	em:     f32,
	lines:  Lines,
}

@(private = "file")
linux_face :: proc(b: ^Builder, weight: u16) -> (Face, bool) {
	r := freetype_rasterizer(b.shaper.raster)
	return r.face(r.data, b.p.style.family, weight, b.p.style.italic, b.p.style.size_dip)
}

@(private = "file")
linux_weight :: proc(b: ^Builder, byte: int) -> u16 {
	weight := b.p.style.weight if b.p.style.weight > 0 else 400
	for span in b.spans {
		if span.weight != 0 && span.start <= byte && byte < span.end do weight = span.weight
	}
	return weight
}

@(private = "file")
linux_shape_run :: proc(b: ^Builder, face: Face, graphemes: []utf8.Grapheme, line_start: int, pen: f32) -> (end: f32) {
	last := graphemes[len(graphemes) - 1]
	from, to := line_start + graphemes[0].byte_index, line_start + last.byte_index + len(last.text)

	buffer := b.shaper.buffer
	harfbuzz.buffer_clear_contents(buffer)
	str := b.lines.str[:to]
	harfbuzz.buffer_add_utf8(buffer, raw_data(str), c.int(len(str)), c.uint(from), c.int(to - from))
	harfbuzz.buffer_set_direction(buffer, harfbuzz.DIRECTION_LTR)
	harfbuzz.buffer_guess_segment_properties(buffer)
	tabular := harfbuzz.feature{'t' << 24 | 'n' << 16 | 'u' << 8 | 'm', 1, 0, max(c.uint)}
	harfbuzz.shape(linux_font(b.shaper, face.id), buffer, &tabular, 1 if b.p.style.tabular else 0)

	count: c.uint
	infos := harfbuzz.buffer_get_glyph_infos(buffer, &count)
	positions := harfbuzz.buffer_get_glyph_positions(buffer, &count)
	scale := b.em / f32(face.units_per_em)
	x := pen
	uncovered := 0
	uncovered_x := pen
	for info, i in infos[:count] {
		next := uncovered
		for next < len(graphemes) && line_start + graphemes[next].byte_index < int(info.cluster) do next += 1
		starts := next < len(graphemes) && line_start + graphemes[next].byte_index == int(info.cluster)
		if starts && next > uncovered {
			linux_clusters(b, graphemes[uncovered:next], line_start, uncovered_x, x)
			uncovered, uncovered_x = next, x
		}
		position := positions[i]
		append(
			&b.lines.glyphs,
			Placed_Glyph {
				pos = {x + f32(position.x_offset) * scale, -f32(position.y_offset) * scale},
				size = b.em,
				face = face.id,
				id = u16(info.codepoint),
				color = span_color(b.spans, int(info.cluster)),
			},
		)
		x += f32(position.x_advance) * scale
	}
	linux_clusters(b, graphemes[uncovered:], line_start, uncovered_x, x)
	return x
}

@(private = "file")
linux_clusters :: proc(b: ^Builder, graphemes: []utf8.Grapheme, start: int, x0, x1: f32) {
	step := (x1 - x0) / f32(len(graphemes))
	for g, i in graphemes {
		cluster := Cluster {
			bytes = {start + g.byte_index, start + g.byte_index + len(g.text)},
			x0    = x0 + step * f32(i),
			x1    = x0 + step * f32(i + 1),
		}
		first, _ := utf8.decode_rune(g.text)
		if unicode.is_space(first) do cluster.flags += {.Whitespace}
		before, _ := utf8.decode_last_rune(b.lines.str[:cluster.bytes[0]])
		after, _ := utf8.decode_rune(b.lines.str[cluster.bytes[1]:])
		if first == '-' && unicode.is_letter(before) && unicode.is_letter(after) {
			cluster.flags += {.Wrap_After}
		}
		append(&b.lines.clusters, cluster)
	}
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
	if !(b.em > 0) || len(str) > int(max(c.int)) do return false
	base := linux_face(&b, linux_weight(&b, -1)) or_return
	tab := b.em * LINUX_TAB_EMS
	for line, start in lines_next(&b.lines) {
		graphemes, _, _, _ := utf8.decode_grapheme_clusters(line, allocator = context.temp_allocator)
		pen: f32
		for i := 0; i < len(graphemes); {
			weight := linux_weight(&b, start + graphemes[i].byte_index)
			face := linux_face(&b, weight) or_else base
			lines_face(&b.lines, face)
			end := i + 1
			if graphemes[i].text == "\t" {
				next := (math.floor(pen / tab) + 1) * tab
				linux_clusters(&b, graphemes[i:end], start, pen, next)
				pen = next
			} else {
				for end < len(graphemes) &&
				    graphemes[end].text != "\t" &&
				    linux_weight(&b, start + graphemes[end].byte_index) == weight {
					end += 1
				}
				pen = linux_shape_run(&b, face, graphemes[i:end], start, pen)
			}
			i = end
		}
	}
	lines_finish(&b.lines, p, base, out, allocator)
	return true
}
