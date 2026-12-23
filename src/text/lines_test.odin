package text

import "core:testing"
import "core:unicode/utf8"

// At 20 px: 16 above the baseline, 4 below, 22 from one line to the next.
@(private = "file")
FACE :: Face {
	units_per_em = 100,
	ascent       = 80,
	descent      = 20,
	line_gap     = 10,
}

// At 20 px: 24 above the baseline and 6 below.
@(private = "file")
TALL :: Face {
	units_per_em = 100,
	ascent       = 120,
	descent      = 30,
}

// Every rune is a cluster 10 px wide with one glyph, so no font or engine is needed. A T is drawn
// with the taller face.
@(private = "file")
fixed_layout :: proc(str: string, p := Params{}) -> (out: Layout) {
	p := p
	p.style.size_dip = 20
	lines := lines_make(str)
	for line, start in lines_next(&lines) {
		x: f32
		for r, i in line {
			cluster := Cluster {
				bytes = {start + i, start + i + utf8.rune_size(r)},
				x0    = x,
				x1    = x + 10,
			}
			if r == ' ' do cluster.flags = {.Whitespace}
			append(&lines.clusters, cluster)
			append(&lines.glyphs, Placed_Glyph{pos = {x, -1}})
			lines_face(&lines, TALL if r == 'T' else FACE)
			x += 10
		}
	}
	lines_finish(&lines, p, FACE, &out, context.temp_allocator)
	return
}

@(test)
hard_newlines_split_the_text_into_lines :: proc(t: ^testing.T) {
	l := fixed_layout("ab  \r\n\ncd\n")
	want := [][3]int{{0, 2, 2}, {6, 1, 0}, {7, 1, 0}, {10, 0, 0}} // first byte, newline, trailing
	testing.expect_value(t, len(l.lines), len(want))
	for line, i in l.lines {
		testing.expect_value(t, [3]int{line.bytes[0], line.newline, line.trailing}, want[i])
	}
	testing.expect_value(t, l.lines[0].width, 20)
	testing.expect_value(t, l.size, Vec2{20, 88})
	testing.expect_value(t, caret(&l, 6), Rect{0, 22, 0, 22})
	testing.expect_value(t, hit(&l, {100, 30}), 6)
	// The caret steps over a CRLF as one.
	testing.expect_value(t, boundary(&l, 4, .Grapheme, true), 6)

	testing.expect_value(t, len(fixed_layout("a\rb\vc\fd\u0085e\u2028f\u2029g").lines), 7)
	testing.expect_value(t, len(fixed_layout("").lines), 1)
}

@(test)
a_line_is_as_tall_as_its_tallest_face :: proc(t: ^testing.T) {
	l := fixed_layout("a\naTa\na")
	testing.expect_value(t, l.size.y, 74)
	want := [][3]f32{{0, 22, 16}, {22, 30, 46}, {52, 22, 68}} // top, height, baseline
	for line, i in l.lines do testing.expect_value(t, [3]f32{line.top, line.height, line.baseline}, want[i])

	// A given line height holds for every line, around the text's own face.
	for line in fixed_layout("a\naTa", {line_height = 40}).lines {
		testing.expect_value(t, line.baseline - line.top, 26)
		testing.expect_value(t, line.height, 40)
	}
}

@(test)
a_taller_line_height_centres_the_text :: proc(t: ^testing.T) {
	for c in ([?]struct {
			line_height, scale, height, baseline: f32,
		}{{0, 1, 22, 16}, {30, 1, 30, 21}, {0, 2, 44, 32}}) {
		l := fixed_layout("a\nb", {line_height = c.line_height, scale = c.scale})
		testing.expect_value(t, l.size.y, 2 * c.height)
		for line, i in l.lines {
			top := f32(i) * c.height
			testing.expect_value(
				t,
				[3]f32{line.top, line.height, line.baseline},
				[3]f32{top, c.height, top + c.baseline},
			)
			// A glyph keeps its own offset from the baseline.
			testing.expect_value(t, l.glyphs[i].pos.y, line.baseline - 1)
		}
	}
}

@(test)
alignment_places_each_line_in_the_width :: proc(t: ^testing.T) {
	for align, i in ([?]Align{.Start, .Center, .End}) {
		for max_width in ([?]f32{0, 100}) {
			// The box is the widest line when there is no width to fill.
			box := max_width if max_width > 0 else 40
			l := fixed_layout("mmmm\nii   ", {align = align, max_width = max_width})
			left := (box - 20) * f32(i) / 2
			testing.expectf(t, l.lines[1].left == left, "%v in %v: left %v, not %v", align, box, l.lines[1].left, left)
			testing.expect_value(t, caret(&l, 5).x, left)
			testing.expect_value(t, l.glyphs[4].pos.x, left)
		}
	}
}
