package text

import "base:runtime"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"

// Lines for a shaper that only shapes one unbroken line. For each line lines_next gives, append its
// glyphs and clusters in text order, x from the line's start and a glyph's y from its baseline, and
// name the faces used with lines_face. lines_finish then places the lines and makes the Layout.
Lines :: struct {
	str:      string,
	lines:    [dynamic]Line,
	glyphs:   [dynamic]Placed_Glyph,
	clusters: [dynamic]Cluster,
	extents:  [dynamic][2]f32, // for each line, the ems its faces reach above and below the baseline
}

lines_make :: proc(str: string) -> Lines {
	return {
		str = str,
		lines = make([dynamic]Line, context.temp_allocator),
		glyphs = make([dynamic]Placed_Glyph, context.temp_allocator),
		clusters = make([dynamic]Cluster, context.temp_allocator),
		extents = make([dynamic][2]f32, context.temp_allocator),
	}
}

// The next hard line of the text, without its newline, and the byte it starts at.
lines_next :: proc(l: ^Lines) -> (line: string, start: int, ok: bool) {
	if len(l.lines) > 0 {
		open := &l.lines[len(l.lines) - 1]
		lines_close(l, open)
		if open.newline == 0 do return
		start = open.bytes[1]
	}
	end, newline := len(l.str), 0
	scan: for r, i in l.str[start:] {
		switch r {
		case '\n', '\v', '\f', 0x85, 0x2028, 0x2029:
			newline = utf8.rune_size(r)
		case '\r':
			newline = 2 if strings.has_prefix(l.str[start + i:], "\r\n") else 1
		case:
			continue
		}
		end = start + i
		break scan
	}
	append(
		&l.lines,
		Line{bytes = {start, end + newline}, newline = newline, clusters = len(l.clusters), glyphs = len(l.glyphs)},
	)
	append(&l.extents, [2]f32{})
	return l.str[start:end], start, true
}

// A line is as tall as the tallest face named for it.
lines_face :: proc(l: ^Lines, face: Face) {
	extent := face_extent(face)
	tallest := &l.extents[len(l.extents) - 1]
	tallest^ = {max(tallest.x, extent.x), max(tallest.y, extent.y)}
}

@(private = "file")
face_extent :: proc(face: Face) -> [2]f32 {
	return {f32(face.ascent), f32(face.descent) + f32(face.line_gap)} / f32(face.units_per_em)
}

@(private = "file")
lines_close :: proc(l: ^Lines, line: ^Line) {
	end := line.bytes[1] - line.newline
	// The width leaves out the whitespace the line ends in.
	content := len(l.clusters)
	for content > line.clusters[0] && (.Whitespace in l.clusters[content - 1].flags) do content -= 1
	line.trailing = end - line.bytes[0]
	if content > line.clusters[0] {
		last := l.clusters[content - 1]
		line.width, line.trailing = last.x1, end - last.bytes[1]
	}
	if line.newline > 0 {
		pen := l.clusters[len(l.clusters) - 1].x1 if len(l.clusters) > line.clusters[0] else 0
		append(&l.clusters, Cluster{bytes = {end, line.bytes[1]}, x0 = pen, x1 = pen, flags = {.Whitespace, .Newline}})
	}
	line.clusters[1] = len(l.clusters)
	line.glyphs[1] = len(l.glyphs)
}

// style is the face of the text's own style. It gives p.line_height its baseline, and stands for a
// line that names no face. Lines align in p.max_width, or in the widest of them.
lines_finish :: proc(l: ^Lines, p: Params, style: Face, out: ^Layout, allocator: runtime.Allocator) {
	em := params_em(p)
	ascent := design_to_px(i32(style.ascent), style.units_per_em, em)
	descent := design_to_px(i32(style.descent), style.units_per_em, em)

	widest: f32
	for line in l.lines do widest = max(widest, line.width)
	box := p.max_width if p.max_width > 0 else widest
	share: f32
	switch p.align {
	case .Start:
	case .Center:
		share = 0.5
	case .End:
		share = 1
	}
	top: f32
	for &line, i in l.lines {
		extent := l.extents[i] if l.extents[i] != {} else face_extent(style)
		line.top = top
		line.height = (extent.x + extent.y) * em
		line.baseline = top + extent.x * em
		if p.line_height > 0 {
			line.height = p.line_height
			line.baseline = top + ascent + (p.line_height - ascent - descent) / 2
		}
		top += line.height
		line.left = (box - line.width) * share
		for &cluster in l.clusters[line.clusters[0]:line.clusters[1]] {
			cluster.x0 += line.left
			cluster.x1 += line.left
		}
		for &glyph in l.glyphs[line.glyphs[0]:line.glyphs[1]] do glyph.pos += {line.left, line.baseline}
	}

	out^ = Layout {
		size     = {widest, top},
		lines    = slice.clone(l.lines[:], allocator),
		glyphs   = slice.clone(l.glyphs[:], allocator),
		clusters = slice.clone(l.clusters[:], allocator),
		text_len = len(l.str),
	}
	layout_finish(out, allocator)
}
