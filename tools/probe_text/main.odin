package probe_text

import libc "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import win "core:sys/windows"
import "core:time"

import stbi "vendor:stb/image"

import text "veil:text"
import "veil:text/dwrite"

TOLERANCE :: 0.01
SIZE_DIP :: 14
WEIGHTS :: [2]u16{400, 600}
CANVAS_WIDTH :: 1040
PANEL_WIDTH :: CANVAS_WIDTH / 2
PARAGRAPH_WIDTH :: 440
MARGIN :: 20

Corpus_Entry :: struct {
	name: string,
	text: string,
}

CORPUS := []Corpus_Entry {
	{
		"latin",
		"The quick brown fox jumps over the lazy dog. Kura keeps images, tags and captions together: AVTo WAVE ffi fl 0123456789.",
	},
	{"cjk", "東京は日本の首都です。画像のタグと説明をすばやく検索できます。中文测试：图片标签。한국어 텍스트도 됩니다."},
	{"arabic", "مرحبا بالعالم، هذا نص عربي لاختبار التخطيط والالتفاف ٢٠٢٦"},
	{"emoji", "Faces 😀😃 fox 🦊 flag 🇯🇵 family 👨‍👩‍👧 thumbs 👍🏽 keycap 1️⃣ done ✅"},
	{"mixed", "Kura 蔵 كورا 😀 — mixed línea with שלום and नमस्ते दुनिया e\u0301 tags/ok"},
	{"lines", "first line\nsecond line is longer\r\n\nfourth after blank\n"},
	{"spaces", "  leading and   inner and trailing   "},
	{"empty", ""},
}

Config :: struct {
	name:      string,
	max_width: f32,
	wrap:      text.Wrap,
	align:     text.Align,
	scale:     f32,
	size_dip:  f32,
}

CONFIGS := []Config {
	{"unbounded", 0, .Word, .Start, 1, SIZE_DIP},
	{"w320", 320, .Word, .Start, 1, SIZE_DIP},
	{"w120", 120, .Word, .Start, 1, SIZE_DIP},
	{"w120 anywhere", 120, .Anywhere, .Start, 1, SIZE_DIP},
	{"w320 center", 320, .Word, .Center, 1, SIZE_DIP},
	{"w320 end", 320, .Word, .End, 1, SIZE_DIP},
	{"w300 scale 1.5", 300, .Word, .Start, 1.5, SIZE_DIP},
	{"w240 12 dip", 240, .Word, .Start, 1, 12},
	{"w200 10 dip scale 1.25", 200, .Word, .Start, 1.25, 10},
}

Probe :: struct {
	sys:      text.System,
	dwrite:   ^text.DWrite_Rasterizer,
	shaper:   ^text.DWrite_Shaper,
	failures: int,
	verbose:  bool,
}

Tally :: struct {
	compared:   int,
	mismatched: int,
	examples:   [dynamic]string,
}

Comparison :: struct {
	lines:      Tally,
	widths:     Tally,
	size:       Tally,
	edges:      Tally,
	carets:     Tally,
	hits:       Tally,
	selections: Tally,
	glyphs:     Tally,
}

Canvas :: struct {
	pixels:        []u8,
	width, height: i32,
}

check :: proc(p: ^Probe, ok: bool, format: string, args: ..any) {
	fmt.printf("%s ", "PASS" if ok else "FAIL")
	fmt.printfln(format, ..args)
	if !ok {
		p.failures += 1
	}
}

tally :: proc(t: ^Tally, ok: bool, format: string, args: ..any) {
	t.compared += 1
	if ok {
		return
	}
	t.mismatched += 1
	if len(t.examples) < 4 {
		append(&t.examples, fmt.aprintf(format, ..args))
	}
}

near :: proc(a, b: f32) -> bool {
	return abs(a - b) <= TOLERANCE
}

params_for :: proc(weight: u16, c: Config) -> text.Params {
	return text.Params {
		style = {family = .UI, weight = weight, size_dip = c.size_dip},
		scale = c.scale,
		max_width = c.max_width,
		wrap = c.wrap,
		align = c.align,
	}
}

main :: proc() {
	dump := ""
	p: Probe
	out_dir := "build/probe_text"
	for arg in os.args[1:] {
		switch {
		case arg == "-verbose":
			p.verbose = true
		case strings.has_prefix(arg, "-dump:"):
			dump = arg[len("-dump:"):]
		case strings.has_prefix(arg, "-out:"):
			out_dir = arg[len("-out:"):]
		case:
			fmt.eprintfln("unknown argument %s; usage: probe_text [-verbose] [-out:<dir>]", arg)
			os.exit(2)
		}
	}

	dwrite, shaper, ok := text.dwrite_system_init(&p.sys, .Grayscale, {}, "en-us")
	if !ok {
		fmt.eprintln("FAIL DirectWrite text system could not be created")
		os.exit(1)
	}
	p.dwrite = dwrite
	p.shaper = shaper

	if dump != "" {
		dump_layout(&p, dump)
		return
	}
	compare_corpus(&p)
	check_wrap(&p)
	check_trim(&p)
	check_styles(&p)
	check_boundaries(&p)
	check_cache(&p)
	check_atlas(&p)
	check_lcd(&p)
	time_layouts(&p)

	_ = os.make_directory_all(out_dir)
	paragraphs_path := filepath.join({out_dir, "paragraphs.png"}, context.temp_allocator) or_else ""
	atlas_path := filepath.join({out_dir, "atlas.png"}, context.temp_allocator) or_else ""
	canvas := render_paragraphs(&p)
	check(
		&p,
		write_png(canvas, paragraphs_path),
		"paragraphs written: %s (%dx%d)",
		paragraphs_path,
		canvas.width,
		canvas.height,
	)
	atlas := atlas_canvas(&p.sys)
	check(
		&p,
		write_png(atlas, atlas_path),
		"atlas page 0 written: %s (%d pages, %d slots)",
		atlas_path,
		text.atlas_page_count(&p.sys),
		len(p.sys.atlas.slots),
	)

	text.system_destroy(&p.sys)
	if p.failures > 0 {
		fmt.printfln("probe_text: %d check(s) failed", p.failures)
		os.exit(1)
	}
	fmt.println("probe_text: all checks passed")
}

utf16_map :: proc(str: string, allocator := context.temp_allocator) -> (byte_at: []int) {
	out := make([dynamic]int, allocator)
	for r, i in str {
		append(&out, i)
		if r >= 0x10000 {
			append(&out, i)
		}
	}
	append(&out, len(str))
	return out[:]
}

position_of :: proc(byte_at: []int, byte: int) -> u32 {
	for b, i in byte_at {
		if b >= byte {
			return u32(i)
		}
	}
	return u32(len(byte_at) - 1)
}

compare_corpus :: proc(p: ^Probe) {
	total: Comparison
	runs := 0
	for entry in CORPUS {
		for weight in WEIGHTS {
			for c in CONFIGS {
				params := params_for(weight, c)
				label := fmt.tprintf("%s %d %s", entry.name, weight, c.name)
				cmp: Comparison
				compare_one(p, entry.text, params, label, &cmp)
				merge(&total, cmp)
				runs += 1
				if p.verbose {
					report(p, label, cmp, false)
				}
			}
		}
	}
	fmt.printfln("corpus: %d strings x 2 weights x %d configs = %d layouts", len(CORPUS), len(CONFIGS), runs)
	report(p, "corpus", total, true)
}

merge :: proc(total: ^Comparison, c: Comparison) {
	tallies := []^Tally {
		&total.lines,
		&total.widths,
		&total.size,
		&total.edges,
		&total.carets,
		&total.hits,
		&total.selections,
		&total.glyphs,
	}
	from := []Tally{c.lines, c.widths, c.size, c.edges, c.carets, c.hits, c.selections, c.glyphs}
	for t, i in tallies {
		t.compared += from[i].compared
		t.mismatched += from[i].mismatched
		for e in from[i].examples {
			if len(t.examples) < 4 {
				append(&t.examples, e)
			}
		}
	}
}

report :: proc(p: ^Probe, label: string, c: Comparison, gate: bool) {
	names := []string {
		"line count and metrics",
		"line widths",
		"layout size",
		"cluster edges (glyph positions)",
		"caret rects",
		"hit tests",
		"selection rects",
		"glyph baselines",
	}
	tallies := []Tally{c.lines, c.widths, c.size, c.edges, c.carets, c.hits, c.selections, c.glyphs}
	for t, i in tallies {
		if gate {
			check(
				p,
				t.mismatched == 0 && t.compared > 0,
				"%s: %s agree with IDWriteTextLayout (%d compared, %d differ)",
				label,
				names[i],
				t.compared,
				t.mismatched,
			)
		} else if t.mismatched > 0 {
			fmt.printfln("  %s: %s: %d of %d differ", label, names[i], t.mismatched, t.compared)
		}
		for e in t.examples {
			fmt.printfln("    %s", e)
		}
	}
}

compare_one :: proc(p: ^Probe, str: string, params: text.Params, label: string, cmp: ^Comparison) {
	l, made := text.layout_make(&p.sys, str, params, nil, context.temp_allocator)
	if !made {
		tally(&cmp.lines, false, "%s: layout failed", label)
		return
	}
	dl, created := text.dwrite_text_layout_create(p.shaper, str, params)
	if !created {
		tally(&cmp.lines, false, "%s: IDWriteTextLayout failed", label)
		return
	}
	defer text.dwrite_release(dl)
	byte_at := utf16_map(str)

	count: u32
	dl->GetLineMetrics(nil, 0, &count)
	metrics := make([]dwrite.LINE_METRICS, count, context.temp_allocator)
	if count > 0 {
		dl->GetLineMetrics(raw_data(metrics), count, &count)
	}
	tally(&cmp.lines, int(count) == len(l.lines), "%s: %d lines, DirectWrite %d", label, len(l.lines), count)
	if int(count) != len(l.lines) {
		return
	}
	top: f32
	start := 0
	for m, i in metrics {
		line := l.lines[i]
		ok := near(line.top, top) && near(line.height, m.height) && near(line.baseline, top + m.baseline)
		ok &&= line.bytes[0] == byte_at[start] && line.bytes[1] == byte_at[start + int(m.length)]
		tally(
			&cmp.lines,
			ok,
			"%s line %d: top %.3f height %.3f baseline %.3f bytes %v, DirectWrite %.3f %.3f %.3f",
			label,
			i,
			line.top,
			line.height,
			line.baseline,
			line.bytes,
			top,
			m.height,
			top + m.baseline,
		)

		content := int(m.length) - int(m.trailingWhitespaceLength)
		lo, hi: f32
		found := false
		if content > 0 {
			rects := hit_range(dl, u32(start), u32(content))
			for r in rects {
				lo = min(lo, r.left) if found else r.left
				hi = max(hi, r.left + r.width) if found else r.left + r.width
				found = true
			}
		}
		if !found {
			x, y: f32
			hm: dwrite.HIT_TEST_METRICS
			dl->HitTestTextPosition(u32(start), false, &x, &y, &hm)
			lo, hi = x, x
		}
		tally(
			&cmp.widths,
			near(line.width, hi - lo) && near(line.left, lo),
			"%s line %d: left %.3f width %.3f, DirectWrite %.3f %.3f",
			label,
			i,
			line.left,
			line.width,
			lo,
			hi - lo,
		)
		top += m.height
		start += int(m.length)
	}

	tm: dwrite.TEXT_METRICS
	dl->GetMetrics(&tm)
	tally(
		&cmp.size,
		near(l.size.x, tm.width) && near(l.size.y, tm.height),
		"%s: size %v, DirectWrite %.3f x %.3f",
		label,
		l.size,
		tm.width,
		tm.height,
	)

	for c in l.clusters {
		if .Hidden in c.flags {
			continue
		}
		pos := position_of(byte_at, c.bytes[0])
		lead, trail, y: f32
		hm: dwrite.HIT_TEST_METRICS
		dl->HitTestTextPosition(pos, false, &lead, &y, &hm)
		lead_top := hm.top
		dl->HitTestTextPosition(pos, true, &trail, &y, &hm)
		line := l.lines[c.line]
		ok := near(text.cluster_leading_x(c), lead) && near(text.cluster_trailing_x(c), trail)
		ok &&= line.top <= lead_top + TOLERANCE && lead_top + hm.height <= line.top + line.height + TOLERANCE
		tally(
			&cmp.edges,
			ok,
			"%s cluster at byte %d %v: lead %.3f trail %.3f top %.3f, DirectWrite %.3f %.3f %.3f",
			label,
			c.bytes[0],
			c.flags,
			text.cluster_leading_x(c),
			text.cluster_trailing_x(c),
			line.top,
			lead,
			trail,
			lead_top,
		)
	}

	for line, i in l.lines {
		for g in l.glyphs[line.glyphs[0]:line.glyphs[1]] {
			tally(
				&cmp.glyphs,
				abs(g.pos.y - line.baseline) <= g.size / 2,
				"%s glyph %d at %v sits off line %d baseline %.3f",
				label,
				g.id,
				g.pos,
				i,
				line.baseline,
			)
		}
	}

	positions := make([dynamic]int, context.temp_allocator)
	for c in l.clusters {
		append(&positions, c.bytes[0])
	}
	append(&positions, len(str))
	for byte in positions {
		r := text.caret(&l, byte)
		x, y: f32
		hm: dwrite.HIT_TEST_METRICS
		dl->HitTestTextPosition(position_of(byte_at, byte), false, &x, &y, &hm)
		ok := near(r.x, x) && r.y <= hm.top + TOLERANCE && hm.top + hm.height <= r.y + r.h + TOLERANCE
		tally(
			&cmp.carets,
			ok,
			"%s caret at byte %d: %v, DirectWrite x %.3f top %.3f height %.3f",
			label,
			byte,
			r,
			x,
			hm.top,
			hm.height,
		)
	}

	right := max(l.size.x, params.max_width) + 8
	ys := make([dynamic]f32, context.temp_allocator)
	append(&ys, -6)
	for line in l.lines {
		append(&ys, line.top + 0.31, line.top + line.height / 2, line.top + line.height - 0.31)
	}
	append(&ys, l.size.y + 6)
	for y in ys {
		for x := f32(-8.13); x < right; x += 0.97 {
			ours := text.hit(&l, {x, y})
			trailing, inside: win.BOOL
			hm: dwrite.HIT_TEST_METRICS
			dl->HitTestPoint(x, y, &trailing, &inside, &hm)
			pos := hm.textPosition + (hm.length if trailing else 0)
			theirs := byte_at[min(int(pos), len(byte_at) - 1)]
			tally(
				&cmp.hits,
				ours == theirs,
				"%s hit (%.2f, %.2f): byte %d, DirectWrite %d (trailing %v, length %d)",
				label,
				x,
				y,
				ours,
				theirs,
				bool(trailing),
				hm.length,
			)
		}
	}

	ranges := make([dynamic][2]int, context.temp_allocator)
	append(&ranges, [2]int{0, len(str)})
	for line in l.lines {
		append(&ranges, line.bytes)
	}
	for c in l.clusters {
		append(&ranges, c.bytes)
	}
	n := len(l.clusters)
	if n > 3 {
		append(&ranges, [2]int{l.clusters[n / 3].bytes[0], l.clusters[2 * n / 3].bytes[0]})
		append(&ranges, [2]int{l.clusters[1].bytes[0], l.clusters[n - 2].bytes[1]})
	}
	ours := make([dynamic]text.Rect, context.temp_allocator)
	for r in ranges {
		clear(&ours)
		text.selection(&l, r[0], r[1], &ours)
		start := position_of(byte_at, r[0])
		end := position_of(byte_at, r[1])
		theirs := make([dynamic]text.Rect, context.temp_allocator)
		if end > start {
			for h in hit_range(dl, start, end - start) {
				append(&theirs, text.Rect{h.left, h.top, h.width, h.height})
			}
		}
		a := normalize(ours[:])
		b := normalize(theirs[:])
		ok := len(a) == len(b)
		if ok {
			for x, i in a {
				y := b[i]
				ok &&= near(x.x, y.x) && near(x.y, y.y) && near(x.w, y.w) && near(x.h, y.h)
			}
		}
		tally(&cmp.selections, ok, "%s selection %v: %v, DirectWrite %v", label, r, a, b)
	}
}

hit_range :: proc(dl: ^dwrite.ITextLayout, start, length: u32) -> []dwrite.HIT_TEST_METRICS {
	count: u32
	dl->HitTestTextRange(start, length, 0, 0, nil, 0, &count)
	out := make([]dwrite.HIT_TEST_METRICS, count, context.temp_allocator)
	if count > 0 {
		dl->HitTestTextRange(start, length, 0, 0, raw_data(out), count, &count)
	}
	return out[:count]
}

normalize :: proc(rects: []text.Rect) -> []text.Rect {
	sorted := make([dynamic]text.Rect, context.temp_allocator)
	for r in rects {
		if r.w > TOLERANCE {
			append(&sorted, r)
		}
	}
	slice.sort_by(sorted[:], proc(a, b: text.Rect) -> bool {
		if !near(a.y, b.y) {
			return a.y < b.y
		}
		return a.x < b.x
	})
	merged := make([dynamic]text.Rect, context.temp_allocator)
	for r in sorted {
		if len(merged) > 0 {
			last := &merged[len(merged) - 1]
			if near(last.y, r.y) && r.x <= last.x + last.w + TOLERANCE {
				last.w = max(last.w, r.x + r.w - last.x)
				continue
			}
		}
		append(&merged, r)
	}
	return merged[:]
}

line_text :: proc(str: string, line: text.Line) -> string {
	return str[line.bytes[0]:line.bytes[1]]
}

face_glyph :: proc(p: ^Probe, face: text.Face_Id, r: rune) -> u16 {
	out: [1]u16
	p.sys.raster.glyphs(p.sys.raster.data, face, {r}, out[:])
	return out[0]
}

ends_with_ellipsis :: proc(p: ^Probe, l: ^text.Layout, line: text.Line) -> bool {
	if line.glyphs[1] <= line.glyphs[0] {
		return false
	}
	last := l.glyphs[line.glyphs[1] - 1]
	return last.id != 0 && last.id == face_glyph(p, last.face, '…')
}

has_ellipsis :: proc(p: ^Probe, l: ^text.Layout) -> bool {
	for line in l.lines {
		for g in l.glyphs[line.glyphs[0]:line.glyphs[1]] {
			if g.id != 0 && g.id == face_glyph(p, g.face, '…') {
				return true
			}
		}
	}
	return false
}

check_wrap :: proc(p: ^Probe) {
	for weight in WEIGHTS {
		base := text.Params {
			style = {family = .UI, weight = weight, size_dip = SIZE_DIP},
		}
		words := "alpha beta gamma delta epsilon"
		whole, _ := text.layout_make(&p.sys, words, base, nil, context.temp_allocator)
		gamma_end := strings.index(words, " delta")
		x_after_gamma: f32
		for c in whole.clusters {
			if c.bytes[1] == gamma_end {
				x_after_gamma = c.x1
			}
		}
		wrapped := base
		wrapped.max_width = x_after_gamma + 1
		wrapped.wrap = .Word
		l, _ := text.layout_make(&p.sys, words, wrapped, nil, context.temp_allocator)
		ok := len(l.lines) == 2
		ok &&= line_text(words, l.lines[0]) == "alpha beta gamma "
		ok &&= line_text(words, l.lines[1]) == "delta epsilon"
		check(
			p,
			ok,
			"%d word wrap at %.2f px breaks after \"gamma \": %d lines %q / %q",
			weight,
			wrapped.max_width,
			len(l.lines),
			line_text(words, l.lines[0]) if len(l.lines) > 0 else "",
			line_text(words, l.lines[1]) if len(l.lines) > 1 else "",
		)
		check(
			p,
			l.lines[0].trailing == 1 && l.lines[0].newline == 0,
			"%d the soft-wrapped line keeps one byte of trailing whitespace and no newline",
			weight,
		)

		long := "Supercalifragilisticexpialidocious"
		emergency := base
		emergency.max_width = 80
		emergency.wrap = .Word
		e, _ := text.layout_make(&p.sys, long, emergency, nil, context.temp_allocator)
		fits := true
		for line in e.lines {
			fits &&= line.width <= emergency.max_width + TOLERANCE
		}
		check(
			p,
			len(e.lines) > 1 && fits,
			"%d a word longer than 80 px breaks inside the word: %d lines, all within the width",
			weight,
			len(e.lines),
		)

		anywhere := base
		anywhere.max_width = 60
		anywhere.wrap = .Anywhere
		a, _ := text.layout_make(&p.sys, "abc defghij", anywhere, nil, context.temp_allocator)
		mid_word := false
		for line in a.lines[:max(len(a.lines) - 1, 0)] {
			b := line.bytes[1]
			mid_word ||= b > 4 && b < 11
		}
		fits = true
		for line in a.lines {
			fits &&= line.width <= anywhere.max_width + TOLERANCE
		}
		check(
			p,
			len(a.lines) > 1 && fits && mid_word,
			"%d Anywhere wrap at 60 px breaks inside \"defghij\": %d lines",
			weight,
			len(a.lines),
		)

		none := base
		none.max_width = 100
		n, _ := text.layout_make(
			&p.sys,
			"this line is much wider than one hundred pixels",
			none,
			nil,
			context.temp_allocator,
		)
		check(
			p,
			len(n.lines) == 1 && n.lines[0].width > 100 && !n.trimmed,
			"%d wrap None keeps one line (%.1f px) and does not trim",
			weight,
			n.lines[0].width,
		)

		hard, _ := text.layout_make(&p.sys, "one\ntwo\r\nthree\n", base, nil, context.temp_allocator)
		ok = len(hard.lines) == 4 && hard.lines[0].newline == 1 && hard.lines[1].newline == 2
		ok &&= hard.lines[3].bytes[0] == hard.lines[3].bytes[1]
		check(
			p,
			ok,
			"%d hard breaks: LF and CRLF end lines, a final newline opens an empty last line (%d lines)",
			weight,
			len(hard.lines),
		)
	}
}

check_trim :: proc(p: ^Probe) {
	for weight in WEIGHTS {
		base := text.Params {
			style = {family = .UI, weight = weight, size_dip = SIZE_DIP},
		}
		label := "This label is far too long to fit inside the box it was given"
		single := base
		single.max_width = 150
		single.trim = .Ellipsis
		l, _ := text.layout_make(&p.sys, label, single, nil, context.temp_allocator)
		hidden := 0
		for c in l.clusters {
			if .Hidden in c.flags {
				hidden += 1
			}
		}
		ok := len(l.lines) == 1 && l.trimmed && l.lines[0].width <= single.max_width + TOLERANCE
		ok &&= ends_with_ellipsis(p, &l, l.lines[0]) && hidden > 0
		check(
			p,
			ok,
			"%d one-line trim at 150 px: trimmed %v, width %.2f, ends with an ellipsis glyph, %d clusters hidden",
			weight,
			l.trimmed,
			l.lines[0].width,
			hidden,
		)
		far := text.hit(&l, {1000, l.lines[0].top + 2})
		visible_end := 0
		for c in l.clusters {
			if .Hidden not_in c.flags {
				visible_end = max(visible_end, c.bytes[1])
			}
		}
		check(
			p,
			far <= visible_end,
			"%d hitting past a trimmed line lands at byte %d, inside the visible text (%d)",
			weight,
			far,
			visible_end,
		)

		short := single
		s, _ := text.layout_make(&p.sys, "Short", short, nil, context.temp_allocator)
		check(p, !s.trimmed && !has_ellipsis(p, &s), "%d a label that fits is not trimmed", weight)

		paragraph := "Kura keeps every image you save, with its tags and the words found inside it, so a quick search finds the one you need."
		two := base
		two.max_width = 200
		two.wrap = .Word
		two.max_lines = 2
		two.trim = .Ellipsis
		t, _ := text.layout_make(&p.sys, paragraph, two, nil, context.temp_allocator)
		ok = len(t.lines) == 2 && t.trimmed && ends_with_ellipsis(p, &t, t.lines[1])
		ok &&= near(t.size.y, t.lines[0].height + t.lines[1].height)
		for line in t.lines {
			ok &&= line.width <= two.max_width + TOLERANCE
		}
		check(
			p,
			ok,
			"%d two-line clamp with ellipsis at 200 px: %d lines, trimmed %v, second line ends with an ellipsis",
			weight,
			len(t.lines),
			t.trimmed,
		)

		clamp := two
		clamp.trim = .None
		c, _ := text.layout_make(&p.sys, paragraph, clamp, nil, context.temp_allocator)
		ok = len(c.lines) == 2 && c.trimmed && !has_ellipsis(p, &c)
		ok &&= near(c.size.y, c.lines[0].height + c.lines[1].height)
		check(
			p,
			ok,
			"%d two-line clamp without trim: %d lines, trimmed %v, no ellipsis",
			weight,
			len(c.lines),
			c.trimmed,
		)
	}
}

check_styles :: proc(p: ^Probe) {
	base := text.Params {
		style = {family = .UI, weight = 400, size_dip = SIZE_DIP},
	}
	centered := base
	centered.max_width = 300
	centered.align = .Center
	l, _ := text.layout_make(&p.sys, "Centered", centered, nil, context.temp_allocator)
	line := l.lines[0]
	check(
		p,
		near(line.left, (300 - line.width) / 2),
		"center alignment puts the line at %.3f of (300 - %.3f) / 2",
		line.left,
		line.width,
	)

	spaced := base
	spaced.line_height = 24
	sp, _ := text.layout_make(&p.sys, "one\ntwo\nthree", spaced, nil, context.temp_allocator)
	ok := len(sp.lines) == 3
	for ln in sp.lines {
		ok &&= near(ln.height, 24)
	}
	ok &&= near(sp.size.y, 72)
	check(p, ok, "a 24 px line height gives three 24 px lines, 72 px tall (%.3f)", sp.size.y)

	str := "plain bold plain colored"
	spans := []text.Span{{start = 6, end = 10, weight = 600}, {start = 17, end = 24, color = 3}}
	st, _ := text.layout_make(&p.sys, str, base, spans, context.temp_allocator)
	regular, _ := p.sys.raster.face(p.sys.raster.data, .UI, 400, false, SIZE_DIP)
	faces := make(map[text.Face_Id]int, context.temp_allocator)
	colors := 0
	for g in st.glyphs {
		faces[g.face] += 1
		if g.color == 3 {
			colors += 1
		}
	}
	check(
		p,
		len(faces) == 2 && faces[regular.id] == 20 && colors == 7,
		"spans: the 600 span shapes with its own face (%d faces), the color span marks 7 glyphs (%d)",
		len(faces),
		colors,
	)

	tab := base
	tab.style.tabular = true
	digits := "0123456789"
	t, _ := text.layout_make(&p.sys, digits, tab, nil, context.temp_allocator)
	equal := len(t.clusters) == 10
	for c in t.clusters {
		equal &&= near(c.x1 - c.x0, t.clusters[0].x1 - t.clusters[0].x0)
	}
	check(
		p,
		equal,
		"tabular figures: all ten digits advance %.3f px",
		t.clusters[0].x1 - t.clusters[0].x0 if len(t.clusters) > 0 else 0,
	)

	empty, ok_empty := text.layout_make(&p.sys, "", base, nil, context.temp_allocator)
	check(
		p,
		ok_empty && len(empty.lines) == 1 && empty.size.x == 0 && text.caret(&empty, 0).h > 0,
		"the empty string has one line %.3f px tall and a caret",
		empty.lines[0].height if len(empty.lines) > 0 else 0,
	)
}

check_boundaries :: proc(p: ^Probe) {
	base := text.Params {
		style = {family = .UI, weight = 400, size_dip = SIZE_DIP},
	}
	str := "hello, world  foo-bar 👨‍👩‍👧 e\u0301!"
	l, _ := text.layout_make(&p.sys, str, base, nil, context.temp_allocator)
	forward := make([dynamic]int, context.temp_allocator)
	for b := 0; b < len(str); {
		b = text.boundary(&l, b, .Word, true)
		append(&forward, b)
	}
	family := strings.index(str, "👨")
	expected := []int{7, 14, 18, family, strings.index(str, "e\u0301"), len(str)}
	check(p, slice.equal(forward[:], expected), "word stops going forward: %v, expected %v", forward[:], expected)
	back := text.boundary(&l, len(str), .Word, false)
	check(p, back == expected[len(expected) - 2], "the word stop before the end is %d", back)
	after_family := text.boundary(&l, family, .Grapheme, true)
	check(
		p,
		after_family == family + len("👨‍👩‍👧"),
		"the ZWJ family emoji is one grapheme: %d -> %d",
		family,
		after_family,
	)
	accent := strings.index(str, "e\u0301")
	check(p, text.boundary(&l, accent, .Grapheme, true) == accent + 3, "e plus a combining acute is one grapheme")
	multi, _ := text.layout_make(&p.sys, "one\ntwo", base, nil, context.temp_allocator)
	check(
		p,
		text.boundary(&multi, 1, .Line, true) == 3 && text.boundary(&multi, 5, .Line, false) == 4,
		"line stops: end of \"one\" is 3, start of \"two\" is 4",
	)
}

check_cache :: proc(p: ^Probe) {
	params := text.Params {
		style = {family = .UI, weight = 400, size_dip = SIZE_DIP},
	}
	a := text.layout(&p.sys, "cached", params)
	b := text.layout(&p.sys, "cached", params)
	text.frame_end(&p.sys)
	c := text.layout(&p.sys, "cached", params)
	for _ in 0 ..< 100 do text.frame_end(&p.sys)
	d := text.layout(&p.sys, "cached", params)
	check(
		p,
		a == b && b == c && c == d,
		"the layout cache returns the same layout for the same text and params, 100 drawn frames later",
	)
}

Atlas_Report :: struct {
	overlaps, outside, wrong_pixels, dirty_padding, stale: int,
}

audit_atlas :: proc(sys: ^text.System, scratch: ^text.Bitmap) -> (r: Atlas_Report) {
	a := &sys.atlas
	rects := make([dynamic]struct {
			page: i32,
			x0, y0, x1, y1: i32,
		}, context.temp_allocator)
	for key, slot in a.slots {
		e := slot.entry
		if e.page < 0 {
			continue
		}
		if int(e.page) >= len(a.pages) {
			r.stale += 1
			continue
		}
		x0, y0 := e.x - text.ATLAS_PADDING, e.y - text.ATLAS_PADDING
		x1, y1 := e.x + e.width + text.ATLAS_PADDING, e.y + e.height + text.ATLAS_PADDING
		if x0 < 0 || y0 < 0 || x1 > a.page_size || y1 > a.page_size {
			r.outside += 1
			continue
		}
		for other in rects {
			if other.page == e.page && x0 < other.x1 && other.x0 < x1 && y0 < other.y1 && other.y0 < y1 {
				r.overlaps += 1
			}
		}
		append(&rects, struct {
			page: i32,
			x0, y0, x1, y1: i32,
		}{e.page, x0, y0, x1, y1})
		sys.raster.raster(sys.raster.data, key.face, key.id, transmute(f32)key.size, key.subpixel, key.mode, scratch)
		pixels := a.pages[e.page].pixels
		same := scratch.width == e.width && scratch.height == e.height
		for y in 0 ..< e.height {
			for x in 0 ..< e.width {
				if !same {
					break
				}
				for ch in 0 ..< 4 {
					atlas_value := pixels[((e.y + y) * a.page_size + e.x + x) * 4 + i32(ch)]
					if atlas_value != scratch.pixels[(y * e.width + x) * 4 + i32(ch)] {
						same = false
					}
				}
			}
		}
		if !same {
			r.wrong_pixels += 1
		}
		for y in y0 ..< y1 {
			for x in x0 ..< x1 {
				if x >= e.x && x < e.x + e.width && y >= e.y && y < e.y + e.height {
					continue
				}
				if pixels[(y * a.page_size + x) * 4 + 3] != 0 {
					r.dirty_padding += 1
				}
			}
		}
	}
	return
}

check_atlas :: proc(p: ^Probe) {
	sys: text.System
	shaper, _ := text.dwrite_shaper_create(p.dwrite, "en-us")
	if !text.system_init(&sys, p.sys.raster, text.dwrite_shaper(shaper), .Grayscale, {page_size = 128, max_pages = 2}) {
		check(p, false, "small atlas system created")
		return
	}
	scratch: text.Bitmap
	defer text.bitmap_destroy(&scratch)
	defer text.dwrite_shaper_destroy(shaper)
	defer text.atlas_destroy(&sys.atlas)

	sample := "Kura keeps images AVTo 0123456789 東京 😀"
	sizes := []f32{14, 18, 22, 27, 33, 40}
	worst: Atlas_Report
	most_pages := 0
	placed_total, failed_total := 0, 0
	dirty_frames := 0
	for frame in 0 ..< 18 {
		params := text.Params {
			style = {family = .UI, weight = 400 if frame % 2 == 0 else 600, size_dip = sizes[frame % len(sizes)]},
		}
		l, _ := text.layout_make(&sys, sample, params, nil, context.temp_allocator)
		for g in l.glyphs {
			_, ok := text.glyph_quad(&sys, g, {f32(frame) * 0.25, 0})
			if ok {
				placed_total += 1
			} else {
				failed_total += 1
			}
		}
		dirty := text.atlas_dirty(&sys)
		if len(dirty) > 0 {
			dirty_frames += 1
		}
		again := text.atlas_dirty(&sys)
		if len(again) != 0 {
			worst.stale += 1
		}
		r := audit_atlas(&sys, &scratch)
		worst.overlaps += r.overlaps
		worst.outside += r.outside
		worst.wrong_pixels += r.wrong_pixels
		worst.dirty_padding += r.dirty_padding
		worst.stale += r.stale
		most_pages = max(most_pages, text.atlas_page_count(&sys))
		text.frame_end(&sys)
	}
	check(
		p,
		worst == {} && most_pages <= 2,
		"18 frames through a 2-page 128 px atlas: %d glyphs placed, %d not placed, pages <= %d, overlaps %d, outside %d, wrong pixels %d, dirty padding %d, stale %d",
		placed_total,
		failed_total,
		most_pages,
		worst.overlaps,
		worst.outside,
		worst.wrong_pixels,
		worst.dirty_padding,
		worst.stale,
	)
	check(p, sys.atlas.evictions > 0, "the full atlas evicted %d pages to make room", sys.atlas.evictions)
	check(p, dirty_frames > 0, "new glyphs mark dirty rectangles, and a second read in the same frame finds none")

	pinned_params := text.Params {
		style = {family = .UI, weight = 400, size_dip = 40},
	}
	pinned_layout, _ := text.layout_make(&sys, "W", pinned_params, nil, context.temp_allocator)
	pinned := pinned_layout.glyphs[0]
	first, first_ok := text.glyph(&sys, pinned.face, pinned.id, pinned.size, 0)
	flood := text.Params {
		style = {family = .UI, weight = 600, size_dip = 36},
	}
	refused := 0
	refused_glyph: text.Placed_Glyph
	for size in ([]f32{30, 34, 38, 42}) {
		flood.style.size_dip = size
		fl, _ := text.layout_make(&sys, "abcdefghijklmnopqrstuvwxyz", flood, nil, context.temp_allocator)
		for g in fl.glyphs {
			if _, ok := text.glyph(&sys, g.face, g.id, g.size, 0); !ok {
				if refused == 0 {
					refused_glyph = g
				}
				refused += 1
			}
		}
	}
	second, second_ok := text.glyph(&sys, pinned.face, pinned.id, pinned.size, 0)
	r := audit_atlas(&sys, &scratch)
	check(
		p,
		first_ok && second_ok && first == second && refused > 0 && r == {},
		"within one frame a used glyph is never evicted: %d requests refused instead, the pinned glyph kept its slot, audit %v",
		refused,
		r,
	)
	text.frame_end(&sys)
	retried, retry_ok := text.glyph(&sys, refused_glyph.face, refused_glyph.id, refused_glyph.size, 0)
	r = audit_atlas(&sys, &scratch)
	check(
		p,
		refused > 0 && retry_ok && retried.width > 0 && r == {},
		"in the next frame a refused glyph gets a slot by evicting an idle page (%d evictions in all)",
		sys.atlas.evictions,
	)
}

canvas_make :: proc(width, height: i32) -> Canvas {
	return {pixels = make([]u8, int(width * height * 4), context.temp_allocator), width = width, height = height}
}

fill_rect :: proc(c: ^Canvas, r: text.Rect, rgb: [3]u8, alpha: f32 = 1) {
	x0 := clamp(i32(math.floor(r.x)), 0, c.width)
	y0 := clamp(i32(math.floor(r.y)), 0, c.height)
	x1 := clamp(i32(math.ceil(r.x + r.w)), 0, c.width)
	y1 := clamp(i32(math.ceil(r.y + r.h)), 0, c.height)
	for y in y0 ..< y1 {
		for x in x0 ..< x1 {
			px := c.pixels[(y * c.width + x) * 4:][:4]
			for ch in 0 ..< 3 {
				px[ch] = u8(math.round(f32(rgb[ch]) * alpha + f32(px[ch]) * (1 - alpha)))
			}
			px[3] = 255
		}
	}
}

draw_layout :: proc(sys: ^text.System, c: ^Canvas, l: ^text.Layout, origin: text.Vec2, palette: [][3]u8) {
	for g in l.glyphs {
		q, ok := text.glyph_quad(sys, g, origin)
		if !ok || q.page < 0 {
			continue
		}
		page := text.atlas_page_pixels(sys, int(q.page))
		size := text.atlas_page_size(sys)
		ink := palette[int(g.color) % len(palette)]
		for y in 0 ..< q.height {
			for x in 0 ..< q.width {
				cx, cy := i32(q.pos.x) + x, i32(q.pos.y) + y
				if cx < 0 || cy < 0 || cx >= c.width || cy >= c.height {
					continue
				}
				src := page[((q.y + y) * size + q.x + x) * 4:][:4]
				dst := c.pixels[(cy * c.width + cx) * 4:][:4]
				for ch in 0 ..< 3 {
					d := f32(dst[ch])
					value: f32
					if q.kind == .Color {
						value = f32(src[ch]) + d * (1 - f32(src[3]) / 255)
					} else {
						coverage := f32(src[ch]) / 255
						value = f32(ink[ch]) * coverage + d * (1 - coverage)
					}
					dst[ch] = u8(math.round(clamp(value, 0, 255)))
				}
			}
		}
	}
}

Paragraph :: struct {
	str:    string,
	params: text.Params,
	spans:  []text.Span,
	select: [2]int,
	caret:  int,
}

render_paragraphs :: proc(p: ^Probe) -> Canvas {
	body := text.Style {
		family   = .UI,
		weight   = 400,
		size_dip = SIZE_DIP,
	}
	strong := body
	strong.weight = 600
	title := body
	title.size_dip = 20
	title.weight = 600
	tabular := body
	tabular.tabular = true
	icons := text.Style {
		family   = .Icon,
		weight   = 400,
		size_dip = 16,
	}
	wrapped := text.Params {
		style     = body,
		max_width = PARAGRAPH_WIDTH,
		wrap      = .Word,
	}
	latin := CORPUS[0].text
	paragraphs := []Paragraph {
		{str = "Kura text layout", params = {style = title}, caret = -1},
		{str = latin, params = {style = body, max_width = PARAGRAPH_WIDTH, wrap = .Word}, select = {10, 60}, caret = 4},
		{str = latin, params = {style = strong, max_width = PARAGRAPH_WIDTH, wrap = .Word}, caret = -1},
		{str = CORPUS[1].text, params = wrapped, select = {6, 30}, caret = -1},
		{str = CORPUS[2].text, params = wrapped, select = {10, 40}, caret = 12},
		{str = CORPUS[3].text, params = {style = body, max_width = PARAGRAPH_WIDTH, wrap = .Word}, caret = -1},
		{str = CORPUS[4].text, params = wrapped, select = {5, 30}, caret = -1},
		{
			str = "search hits: the quick brown fox, tags and captions",
			params = {style = body, max_width = PARAGRAPH_WIDTH},
			spans = {{start = 17, end = 22, weight = 600, color = 1}, {start = 29, end = 32, weight = 600, color = 1}},
			caret = -1,
		},
		{
			str = "A label that is much too long for its box gets an ellipsis",
			params = {style = body, max_width = 260, trim = .Ellipsis},
			caret = -1,
		},
		{
			str = latin,
			params = {style = body, max_width = 300, wrap = .Word, max_lines = 2, trim = .Ellipsis},
			caret = -1,
		},
		{
			str = "Centered in 440 px\nsecond centered line",
			params = {style = body, max_width = PARAGRAPH_WIDTH, align = .Center},
			caret = -1,
		},
		{str = "0123456789 tabular 1111111111", params = {style = tabular}, caret = -1},
		{str = "\uE713 \uE721 \uE8C8 \uE74D \uE710", params = {style = icons}, caret = -1},
	}
	layouts := make([]^text.Layout, len(paragraphs), context.temp_allocator)
	height: f32 = MARGIN
	for para, i in paragraphs {
		layouts[i] = text.layout(&p.sys, para.str, para.params, para.spans)
		height += layouts[i].size.y + 14
	}
	canvas := canvas_make(CANVAS_WIDTH, i32(math.ceil(height)) + MARGIN)
	fill_rect(&canvas, {0, 0, PANEL_WIDTH, f32(canvas.height)}, {243, 243, 243})
	fill_rect(&canvas, {PANEL_WIDTH, 0, PANEL_WIDTH, f32(canvas.height)}, {32, 32, 32})
	light := [][3]u8{{26, 26, 26}, {0, 95, 184}}
	dark := [][3]u8{{240, 240, 240}, {96, 205, 255}}
	rects := make([dynamic]text.Rect, context.temp_allocator)
	for panel in 0 ..< 2 {
		y: f32 = MARGIN
		x := f32(MARGIN + panel * PANEL_WIDTH)
		for para, i in paragraphs {
			l := layouts[i]
			if para.params.max_width > 0 {
				fill_rect(
					&canvas,
					{x + para.params.max_width, y, 1, l.size.y},
					{200, 120, 120} if panel == 0 else {140, 70, 70},
				)
			}
			if para.select[1] > para.select[0] {
				clear(&rects)
				text.selection(l, para.select[0], para.select[1], &rects)
				for r in rects {
					fill_rect(&canvas, {x + r.x, y + r.y, r.w, r.h}, {153, 201, 255} if panel == 0 else {38, 79, 120})
				}
			}
			draw_layout(&p.sys, &canvas, l, {x, y}, light if panel == 0 else dark)
			if para.caret >= 0 {
				r := text.caret(l, para.caret)
				fill_rect(&canvas, {x + math.round(r.x), y + r.y, 1, r.h}, {220, 30, 30})
			}
			y += l.size.y + 14
		}
	}
	return canvas
}

atlas_canvas :: proc(sys: ^text.System) -> Canvas {
	size := text.atlas_page_size(sys)
	used: i32 = 1
	if text.atlas_page_count(sys) > 0 {
		page := text.atlas_page_pixels(sys, 0)
		for y in 0 ..< size {
			for x in 0 ..< size {
				if page[(y * size + x) * 4 + 3] != 0 {
					used = y + 2
					break
				}
			}
		}
	}
	c := canvas_make(size, min(used, size))
	if text.atlas_page_count(sys) > 0 {
		copy(c.pixels, text.atlas_page_pixels(sys, 0)[:len(c.pixels)])
	}
	for i in 0 ..< int(c.width * c.height) {
		c.pixels[i * 4 + 3] = 255
	}
	return c
}

write_png :: proc(c: Canvas, path: string) -> bool {
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	stride := libc.ptrdiff_t(c.width * 4)
	return stbi.write_png(cpath, c.width, c.height, 4, raw_data(c.pixels), stride) != 0
}

dump_layout :: proc(p: ^Probe, name: string) {
	for entry in CORPUS {
		if entry.name != name {
			continue
		}
		params := params_for(400, CONFIGS[0])
		l, _ := text.layout_make(&p.sys, entry.text, params, nil, context.temp_allocator)
		for line, i in l.lines {
			fmt.printfln("line %d: %v", i, line)
		}
		for c, i in l.clusters {
			fmt.printfln("cluster %d: %v %q", i, c, entry.text[c.bytes[0]:c.bytes[1]])
		}
		for g, i in l.glyphs {
			fmt.printfln("glyph %d: %v", i, g)
		}
	}
}

check_lcd :: proc(p: ^Probe) {
	sys: text.System
	shaper, _ := text.dwrite_shaper_create(p.dwrite, "en-us")
	defer text.dwrite_shaper_destroy(shaper)
	if !text.system_init(&sys, p.sys.raster, text.dwrite_shaper(shaper), .Lcd) {
		check(p, false, "cleartype system created")
		return
	}
	defer text.atlas_destroy(&sys.atlas)
	params := text.Params {
		style = {family = .UI, weight = 400, size_dip = SIZE_DIP},
	}
	l, _ := text.layout_make(&sys, "Kura 😀", params, nil, context.temp_allocator)
	kinds: [text.Glyph_Kind]int
	for g in l.glyphs {
		if q, ok := text.glyph_quad(&sys, g, {}); ok && q.width > 0 {
			kinds[q.kind] += 1
		}
	}
	check(
		p,
		kinds[.Lcd] == 4 && kinds[.Color] == 1 && kinds[.Mask] == 0,
		"cleartype mode: 4 Lcd glyphs and 1 Color emoji (%v)",
		kinds,
	)
}

time_layouts :: proc(p: ^Probe) {
	params := text.Params {
		style = {family = .UI, weight = 400, size_dip = SIZE_DIP},
		max_width = PARAGRAPH_WIDTH,
		wrap = .Word,
	}
	rounds :: 500
	samples := []string{CORPUS[0].text, CORPUS[1].text, "IMG_2048.gif", "screenshot 2026-12-20 at 14.02.11"}
	for sample in samples {
		start := time.tick_now()
		for _ in 0 ..< rounds {
			l, _ := text.layout_make(&p.sys, sample, params, nil, context.temp_allocator)
			_ = l
			free_all(context.temp_allocator)
		}
		per := time.duration_microseconds(time.tick_since(start)) / rounds
		start = time.tick_now()
		for _ in 0 ..< rounds {
			dl, _ := text.dwrite_text_layout_create(p.shaper, sample, params)
			metrics: dwrite.TEXT_METRICS
			dl->GetMetrics(&metrics)
			text.dwrite_release(dl)
		}
		native := time.duration_microseconds(time.tick_since(start)) / rounds
		fmt.printfln(
			"INFO layout of %d bytes takes %.1f us uncached, of which IDWriteTextLayout alone takes %.1f us",
			len(sample),
			per,
			native,
		)
	}
	start := time.tick_now()
	for _ in 0 ..< rounds {
		_ = text.layout(&p.sys, CORPUS[0].text, params)
	}
	fmt.printfln("INFO cached layout lookup takes %.2f us", time.duration_microseconds(time.tick_since(start)) / rounds)
}
