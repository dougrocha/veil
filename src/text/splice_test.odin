package text

import "base:runtime"
import "core:math"
import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
EDITOR :: Params {
	style = {family = .UI, weight = 400, size_dip = 14},
	scale = 1,
	max_width = 300,
	wrap = .Word,
	line_height = 20,
}

@(private = "file")
PIECES := []string {
	"",
	"x",
	" ",
	"fi",
	"ffi office ",
	"word word word word word word word word word word word word ",
	"\t",
	"\n",
	"\n\n\n",
	"\r\n",
	"\r",
	"\v",
	"\f",
	"\u0085",
	"\u2028",
	"\u2029",
	"\u0301",
	"e\u0301",
	"\u00AD",
	"\u200D",
	"\u200F",
	"\u202E",
	"\u2067",
	"\u2069",
	"(12) ",
	"\n\uFE0F",
	"\n\u0301",
	"\n(12) 3-4, ",
	"שלום 12 (ab) ",
	"\nשלום",
	"بِسْمِ ",
	"\nلا",
	"क्षि ",
	"กำ",
	"漢字かな",
	"。",
	"한국어 ",
	"👨‍👩‍👧",
	"🇯🇵",
	"👍🏽",
	"\uFE0F",
	"one\ntwo\r\n\r\nthree שלום\n漢字\n",
}

@(private = "file")
Random :: struct {
	state: u32,
}

@(private = "file")
below :: proc(r: ^Random, n: int) -> int {
	r.state = r.state * 1664525 + 1013904223
	return int(r.state >> 8) % n
}

@(private = "file")
rune_start :: proc(str: string, byte: int) -> int {
	at := byte
	for at > 0 && at < len(str) && str[at] & 0xC0 == 0x80 do at -= 1
	return at
}

@(private = "file")
document :: proc(r: ^Random, bytes: int, allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	for strings.builder_len(b) < bytes {
		strings.write_string(&b, PIECES[below(r, len(PIECES))])
		if below(r, 4) == 0 do strings.write_string(&b, "plain words\n")
	}
	return strings.to_string(b)
}

// The largest distance between two positions, or false when anything else differs.
@(private = "file")
layouts_compare :: proc(a, b: ^Layout) -> (apart: f32, same: bool) {
	if len(a.lines) != len(b.lines) || len(a.clusters) != len(b.clusters) || len(a.glyphs) != len(b.glyphs) do return
	if a.text_len != b.text_len || a.trimmed != b.trimmed || !slice.equal(a.visual, b.visual) do return
	take :: proc(apart: ^f32, x: ^f32, y: f32) {
		apart^ = max(apart^, abs(x^ - y))
		x^ = y
	}
	size := a.size
	take(&apart, &size.x, b.size.x)
	take(&apart, &size.y, b.size.y)
	for line, i in a.lines {
		l, m := line, b.lines[i]
		take(&apart, &l.top, m.top)
		take(&apart, &l.height, m.height)
		take(&apart, &l.baseline, m.baseline)
		take(&apart, &l.left, m.left)
		take(&apart, &l.width, m.width)
		if l != m do return
	}
	for cluster, i in a.clusters {
		c, d := cluster, b.clusters[i]
		take(&apart, &c.x0, d.x0)
		take(&apart, &c.x1, d.x1)
		if c != d do return
	}
	for glyph, i in a.glyphs {
		g, h := glyph, b.glyphs[i]
		take(&apart, &g.pos.x, h.pos.x)
		take(&apart, &g.pos.y, h.pos.y)
		if g != h do return
	}
	return apart, true
}

@(private = "file")
Counted_Shaper :: struct {
	shaper: Shaper,
	bytes:  int,
}

// Counts the bytes that are shaped, to tell a splice from a whole text.
@(private = "file")
count_shaped :: proc(s: ^System, counted: ^Counted_Shaper) {
	counted.shaper = s.shaper
	s.shaper.data = counted
	s.shaper.shape = proc(
		data: rawptr,
		str: string,
		p: Params,
		spans: []Span,
		out: ^Layout,
		allocator: runtime.Allocator,
	) -> bool {
		counted := (^Counted_Shaper)(data)
		counted.bytes += len(str)
		return counted.shaper.shape(counted.shaper.data, str, p, spans, out, allocator)
	}
	s.shaper.destroy = proc(data: rawptr) {
		counted := (^Counted_Shaper)(data)
		counted.shaper.destroy(counted.shaper.data)
	}
}

// Lays out str and compares it with a whole shape. Says whether it was spliced.
@(private = "file")
expect_as_whole :: proc(t: ^testing.T, s: ^System, str: string, p: Params, loc := #caller_location) -> bool {
	counted := (^Counted_Shaper)(s.shaper.data)
	counted.bytes = 0
	made := layout(s, str, p)
	// Nothing is shaped when the text was laid out before.
	spliced := 0 < counted.bytes && counted.bytes < len(str)
	whole, ok := layout_make(s, str, p)
	defer layout_destroy(&whole)
	apart, same := layouts_compare(made, &whole)
	testing.expectf(t, ok && same, "differs from a whole shape, spliced %v: %q", spliced, str, loc = loc)
	testing.expectf(t, apart < 0.01, "%v px from a whole shape", apart, loc = loc)
	return spliced
}

@(test)
a_spliced_layout_is_the_same_as_a_whole_one :: proc(t: ^testing.T) {
	if skip_on_linux("layout splicing") do return
	s: System
	if !test_text_system(&s) do return
	defer system_destroy(&s)
	counted: Counted_Shaper
	count_shaped(&s, &counted)

	sizes := [?]f32{9, 11, 12, 14, 15.5, 20, 32}
	r := Random{1}
	spliced := 0
	for round in 0 ..< 24 {
		p := EDITOR
		if round % 3 == 0 do p.max_width = 0
		if round % 3 == 1 do p.max_width = 60
		p.wrap = Wrap(round / 3 % 3)
		p.scale = 1 if round % 2 == 0 else 1.5
		p.style.size_dip = sizes[round % len(sizes)]
		p.line_height = math.round(p.style.size_dip * p.scale * 1.4)
		str := document(&r, 2500)
		defer delete(str)
		for _ in 0 ..< 25 {
			lo := below(&r, len(str) + 1)
			if edge := below(&r, 8); edge < 2 do lo = edge * len(str)
			lo = rune_start(str, lo)
			hi := lo
			if below(&r, 2) == 0 do hi = rune_start(str, min(lo + below(&r, 120), len(str)))
			piece := PIECES[below(&r, len(PIECES))]
			if below(&r, 12) == 0 do piece = document(&r, 400, context.temp_allocator)
			edited := strings.concatenate({str[:lo], piece, str[hi:]})

			old := layout(&s, str, p)
			spliced += int(expect_as_whole(t, &s, edited, p))
			before, _ := layout_make(&s, str, p)
			apart, same := layouts_compare(old, &before)
			testing.expect(t, same && apart < 0.01, "the layout before the edit changed")
			layout_destroy(&before)

			delete(str)
			str = edited
			frame_end(&s)
			free_all(context.temp_allocator)
		}
	}
	testing.expectf(t, spliced > 400, "only %d of 600 edits were spliced", spliced)
}

@(test)
typing_undo_and_a_new_width_lay_out_as_a_whole_text :: proc(t: ^testing.T) {
	if skip_on_linux("layout splicing") do return
	s: System
	if !test_text_system(&s) do return
	defer system_destroy(&s)
	counted: Counted_Shaper
	count_shaped(&s, &counted)

	r := Random{2}
	text := document(&r, 3000)
	defer delete(text)
	e: Edit
	edit_init(&e, true, text)
	defer edit_destroy(&e)
	p := EDITOR
	spliced := 0
	for i in 0 ..< 300 {
		switch below(&r, 10) {
		case 0:
			for _ in 0 ..< 3 do edit_op(&e, nil, .Undo)
		case 1:
			edit_op(&e, nil, .Redo)
		case 2:
			p.max_width = f32(100 + below(&r, 300))
		case 3:
			p.scale = 1 if p.scale > 1 else 1.25
		case:
			at := edit_text(&e)
			e.anchor = rune_start(at, below(&r, len(at) + 1))
			e.cursor = rune_start(at, min(e.anchor + below(&r, 40), len(at)))
			edit_insert(&e, PIECES[below(&r, len(PIECES))])
		}
		// As an editor does it: unwrapped, then in its width.
		unwrapped := p
		unwrapped.max_width = 0
		spliced += int(expect_as_whole(t, &s, edit_text(&e), unwrapped))
		spliced += int(expect_as_whole(t, &s, edit_text(&e), p))
		frame_end(&s)
		free_all(context.temp_allocator)
		testing.expect(t, s.layout_bytes <= LAYOUT_CACHE_BYTES)
	}
	testing.expectf(t, spliced > 250, "only %d of 600 layouts were spliced", spliced)
}

@(test)
only_a_plain_long_text_is_spliced :: proc(t: ^testing.T) {
	if skip_on_linux("layout splicing") do return
	s: System
	if !test_text_system(&s) do return
	defer system_destroy(&s)
	counted: Counted_Shaper
	count_shaped(&s, &counted)
	lines := strings.repeat("some words\n", 200)
	defer delete(lines)

	edit :: proc(t: ^testing.T, s: ^System, str: string, p: Params, spans: []Span = nil) -> bool {
		counted := (^Counted_Shaper)(s.shaper.data)
		layout(s, str, p, spans)
		edited := strings.concatenate({str, "x"}, context.temp_allocator)
		counted.bytes = 0
		layout(s, edited, p, spans)
		return counted.bytes < len(edited)
	}
	p := EDITOR
	testing.expect(t, edit(t, &s, lines, p))
	testing.expect(t, !edit(t, &s, lines[:SPLICE_MIN_BYTES - 11], p), "a short text")
	testing.expect(t, !edit(t, &s, lines, p, []Span{{start = 0, end = 4, weight = 700}}), "a text with spans")
	one_line, _ := strings.replace_all(lines, "\n", " ", context.temp_allocator)
	testing.expect(t, !edit(t, &s, one_line, p), "one long line")
	for change in 0 ..< 5 {
		p = EDITOR
		switch change {
		case 0:
			p.max_lines = 3
		case 1:
			p.trim = .Ellipsis
		case 2:
			p.align = .Center
		case 3:
			p.line_height = 0
		case 4:
			p.line_height = 20.5
		}
		testing.expectf(t, !edit(t, &s, lines, p), "%v", p)
	}
}
