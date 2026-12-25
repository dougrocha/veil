package text

import "base:runtime"
import "core:math"
import "core:slice"
import "core:unicode/utf8"

// Shorter text is always shaped whole.
SPLICE_MIN_BYTES :: 1024

// An editor lays its text out twice, unwrapped and wrapped, so this is enough for two editors.
SPLICE_SOURCES :: 4

// Lays out a long text from the last layout with the same params: shapes the hard lines that differ and
// copies the rest. If it is not ok, the text has to be shaped whole.
@(private)
layout_splice :: proc(
	s: ^System,
	str: string,
	p: Params,
	spans: []Span,
	allocator: runtime.Allocator,
) -> (
	out: Layout,
	ok: bool,
) {
	if !splice_allowed(s, str, p, spans) do return
	entry: ^Cached_Layout
	for key in s.splice_sources {
		if found := s.layouts[key]; found != nil && found.params == p && len(found.spans) == 0 do entry = found
	}
	if entry == nil do return
	old, was := &entry.layout, entry.text

	prefix := slice.prefix_length(transmute([]u8)was, transmute([]u8)str)
	suffix := slice.suffix_length(transmute([]u8)was, transmute([]u8)str)
	suffix = min(suffix, min(len(was), len(str)) - prefix)

	// Keep the lines before head and those from tail on, cut only after a '\n'. Text direction carries on past
	// other breaks, such as a form feed. The rune after the cut must be the same too: a variation selector there
	// joins the newline.
	head, tail := 0, len(old.lines)
	for line, i in old.lines {
		end := line.bytes[1]
		if end + utf8.UTF_MAX > prefix do break
		if was[end - 1] == '\n' do head = i + 1
	}
	for i := len(old.lines) - 1; i > head; i -= 1 {
		begin := old.lines[i].bytes[0]
		if begin <= len(was) - suffix do break
		if was[begin - 1] == '\n' do tail = i
	}
	start, end := 0, len(str)
	if head > 0 do start = old.lines[head - 1].bytes[1]
	if tail < len(old.lines) do end += old.lines[tail].bytes[0] - len(was)
	if (end - start) * 2 > len(str) do return

	changed := layout_make(s, str[start:end], p, nil, s.allocator) or_return
	defer layout_destroy(&changed, s.allocator)
	changed_lines := len(changed.lines)
	// It ends in a newline when lines follow, and the empty line after that is not there in the whole text.
	if tail < len(old.lines) do changed_lines -= 1

	parts := [3]Splice_Part {
		{old, old.lines[:head]},
		{&changed, changed.lines[:changed_lines]},
		{old, old.lines[tail:]},
	}
	lines, clusters, glyphs: int
	for part in parts do if n := len(part.lines); n > 0 {
		lines += n
		clusters += part.lines[n - 1].clusters[1] - part.lines[0].clusters[0]
		glyphs += part.lines[n - 1].glyphs[1] - part.lines[0].glyphs[0]
	}
	out = {
		lines    = make([]Line, lines, allocator),
		clusters = make([]Cluster, clusters, allocator),
		visual   = make([]int, clusters, allocator),
		glyphs   = make([]Placed_Glyph, glyphs, allocator),
		text_len = len(str),
	}
	next: Line
	line := 0
	for part in parts do splice_copy(&out, part, &line, &next)
	for l in out.lines do out.size.x = max(out.size.x, l.width)
	out.size.y = next.top
	return out, true
}

// A new layout takes the place of the last one with its params as the source of the next splice.
@(private)
splice_remember :: proc(s: ^System, key: u64, str: string, p: Params, spans: []Span) {
	if !splice_allowed(s, str, p, spans) do return
	slot := &s.splice_sources[s.splice_next]
	for &source in s.splice_sources {
		if entry := s.layouts[source]; entry != nil && entry.params == p do slot = &source
	}
	if slot == &s.splice_sources[s.splice_next] do s.splice_next = (s.splice_next + 1) % SPLICE_SOURCES
	slot^ = key
}

@(private = "file")
splice_allowed :: proc(s: ^System, str: string, p: Params, spans: []Span) -> bool {
	// Whole-pixel lines move by an exact distance, so positions do not drift over many edits.
	whole_lines := p.line_height > 0 && p.line_height == math.floor(p.line_height)
	plain := len(spans) == 0 && p.max_lines == 0 && p.trim == .None && p.align == .Start
	return s.shaper.lines_apart && len(str) >= SPLICE_MIN_BYTES && whole_lines && plain
}

@(private = "file")
Splice_Part :: struct {
	from:  ^Layout,
	lines: []Line, // of from
}

// next holds where the next line starts: its first byte, cluster and glyph, and its top.
@(private = "file")
splice_copy :: proc(out: ^Layout, part: Splice_Part, line: ^int, next: ^Line) {
	if len(part.lines) == 0 do return
	first := part.lines[0]
	bytes := next.bytes[0] - first.bytes[0]
	clusters := next.clusters[0] - first.clusters[0]
	glyphs := next.glyphs[0] - first.glyphs[0]
	down := next.top - first.top
	for l, i in part.lines {
		moved := l
		moved.bytes += bytes
		moved.clusters += clusters
		moved.glyphs += glyphs
		moved.top += down
		moved.baseline += down
		out.lines[line^ + i] = moved
		for c in l.clusters[0] ..< l.clusters[1] {
			cluster := part.from.clusters[c]
			cluster.bytes += bytes
			cluster.line = line^ + i
			out.clusters[c + clusters] = cluster
			out.visual[c + clusters] = part.from.visual[c] + clusters
		}
		for g in l.glyphs[0] ..< l.glyphs[1] {
			glyph := part.from.glyphs[g]
			glyph.pos.y += down
			out.glyphs[g + glyphs] = glyph
		}
	}
	line^ += len(part.lines)
	last := out.lines[line^ - 1]
	next^ = {
		bytes    = last.bytes[1],
		clusters = last.clusters[1],
		glyphs   = last.glyphs[1],
		top      = last.top + last.height,
	}
}
