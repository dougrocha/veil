package text

import "base:runtime"
import "core:slice"
import win "core:sys/windows"

import "dwrite"

foreign import kernel32 "system:Kernel32.lib"

@(default_calling_convention = "system")
foreign kernel32 {
	@(link_name = "GetUserDefaultLocaleName")
	dwrite_user_locale :: proc(localeName: [^]u16, size: i32) -> i32 ---
}

DWRITE_UNBOUNDED :: f32(1 << 20)
DWRITE_E_NOINTERFACE :: win.HRESULT(-0x7FFFBFFE)
DWRITE_TEXT_INLINE :: -1

DWrite_Format_Key :: struct {
	em:      f32,
	weight:  u16,
	family:  Family,
	optical: DWrite_Optical,
	italic:  bool,
}

DWrite_Format :: struct {
	format:   ^dwrite.ITextFormat,
	ellipsis: ^dwrite.IInlineObject,
	face:     Face,
}

DWrite_Inline :: struct {
	x0, x1: f32,
	line:   int,
}

DWrite_Shaper :: struct {
	renderer:        dwrite.ITextRenderer,
	vtable:          dwrite.ITextRenderer_VTable,
	ctx:             runtime.Context,
	rasterizer:      ^DWrite_Rasterizer,
	locale:          [win.LOCALE_NAME_MAX_LENGTH]u16,
	formats:         map[DWrite_Format_Key]DWrite_Format,
	tabular:         ^dwrite.ITypography,
	wide:            [dynamic]u16,
	byte_at:         [dynamic]int,
	line_metrics:    [dynamic]dwrite.LINE_METRICS,
	cluster_metrics: [dynamic]dwrite.CLUSTER_METRICS,
	baselines:       [dynamic]f32,
	ascending:       bool, // baselines can be searched. Hidden lines have no height, so theirs can go back
	edges:           [dynamic][2]f32,
	drawn:           [dynamic]bool,
	glyphs:          [dynamic]Placed_Glyph,
	glyph_text:      [dynamic]int,
	glyph_line:      [dynamic]int,
	inlines:         [dynamic]DWrite_Inline,
	advances:        [dynamic]f32,
	in_inline:       bool,
}

dwrite_shaper_create :: proc(d: ^DWrite_Rasterizer, locale := "") -> (s: ^DWrite_Shaper, ok: bool) {
	if d == nil {
		return nil, false
	}
	s = new(DWrite_Shaper)
	s.rasterizer = d
	s.ctx = context
	s.formats.allocator = context.allocator
	s.wide.allocator = context.allocator
	s.byte_at.allocator = context.allocator
	s.line_metrics.allocator = context.allocator
	s.cluster_metrics.allocator = context.allocator
	s.baselines.allocator = context.allocator
	s.edges.allocator = context.allocator
	s.drawn.allocator = context.allocator
	s.glyphs.allocator = context.allocator
	s.glyph_text.allocator = context.allocator
	s.glyph_line.allocator = context.allocator
	s.inlines.allocator = context.allocator
	s.advances.allocator = context.allocator
	v := &s.vtable
	v.QueryInterface = dwrite_renderer_query
	v.AddRef = dwrite_renderer_ref
	v.Release = dwrite_renderer_ref
	v.IsPixelSnappingDisabled = dwrite_renderer_snapping
	v.GetCurrentTransform = dwrite_renderer_transform
	v.GetPixelsPerDip = dwrite_renderer_pixels_per_dip
	v.DrawGlyphRun = dwrite_renderer_glyph_run
	v.DrawUnderline = dwrite_renderer_underline
	v.DrawStrikethrough = dwrite_renderer_strikethrough
	v.DrawInlineObject = dwrite_renderer_inline_object
	s.renderer.Vtbl = v
	if locale != "" {
		wide := win.utf8_to_utf16(locale, context.temp_allocator)
		copy(s.locale[:len(s.locale) - 1], wide)
	} else if dwrite_user_locale(&s.locale[0], i32(len(s.locale))) == 0 {
		copy(s.locale[:], []u16{'e', 'n', '-', 'u', 's', 0})
	}
	if win.SUCCEEDED(d.factory->CreateTypography(&s.tabular)) {
		s.tabular->AddFontFeature({nameTag = dwrite.opentype_tag("tnum"), parameter = 1})
	}
	return s, true
}

dwrite_shaper_destroy :: proc(s: ^DWrite_Shaper) {
	if s == nil {
		return
	}
	for _, f in s.formats {
		dwrite_release(f.ellipsis)
		dwrite_release(f.format)
	}
	dwrite_release(s.tabular)
	delete(s.formats)
	delete(s.wide)
	delete(s.byte_at)
	delete(s.line_metrics)
	delete(s.cluster_metrics)
	delete(s.baselines)
	delete(s.edges)
	delete(s.drawn)
	delete(s.glyphs)
	delete(s.glyph_text)
	delete(s.glyph_line)
	delete(s.inlines)
	delete(s.advances)
	free(s)
}

dwrite_shaper :: proc(s: ^DWrite_Shaper) -> Shaper {
	return Shaper {
		data = s,
		shape = dwrite_shape_proc,
		destroy = dwrite_shaper_destroy_proc,
		lines_apart = true,
	}
}

dwrite_system_init :: proc(
	sys: ^System,
	mode: Raster_Mode,
	atlas: Atlas_Desc = {},
	locale := "",
) -> (
	d: ^DWrite_Rasterizer,
	s: ^DWrite_Shaper,
	ok: bool,
) {
	d = dwrite_create() or_return
	s, ok = dwrite_shaper_create(d, locale)
	if !ok {
		dwrite_destroy(d)
		return nil, nil, false
	}
	if !system_init(sys, dwrite_rasterizer(d), dwrite_shaper(s), mode, atlas) {
		dwrite_shaper_destroy(s)
		dwrite_destroy(d)
		return nil, nil, false
	}
	return d, s, true
}

dwrite_text_position :: proc(s: ^DWrite_Shaper, byte: int) -> u32 {
	lo, hi := 0, len(s.byte_at) - 1
	for lo < hi {
		mid := (lo + hi) / 2
		if s.byte_at[mid] < byte {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return u32(lo)
}

dwrite_text_layout_create :: proc(
	s: ^DWrite_Shaper,
	str: string,
	p: Params,
	spans: []Span = nil,
) -> (
	layout: ^dwrite.ITextLayout,
	ok: bool,
) {
	dwrite_widen(s, str)
	format := dwrite_format(s, p) or_return
	unbounded := !(p.max_width > 0)
	width := DWRITE_UNBOUNDED if unbounded else p.max_width
	empty: u16
	text := raw_data(s.wide) if len(s.wide) > 0 else ([^]u16)(&empty)
	factory := s.rasterizer.factory
	if win.FAILED(factory->CreateTextLayout(text, u32(len(s.wide)), format.format, width, DWRITE_UNBOUNDED, &layout)) {
		return nil, false
	}
	whole := dwrite.TEXT_RANGE{0, u32(len(s.wide))}
	wrapping := dwrite.WORD_WRAPPING.EMERGENCY_BREAK
	switch {
	case unbounded || p.wrap == .None:
		wrapping = .NO_WRAP
	case p.wrap == .Anywhere:
		wrapping = .CHARACTER
	}
	layout->SetWordWrapping(wrapping)
	for span in spans {
		if span.weight == 0 || span.start >= span.end {
			continue
		}
		start := dwrite_text_position(s, span.start)
		end := dwrite_text_position(s, span.end)
		if end > start {
			layout->SetFontWeight(dwrite.FONT_WEIGHT(span.weight), {start, end - start})
		}
	}
	if p.style.tabular && s.tabular != nil {
		layout->SetTypography(s.tabular, whole)
	}
	if p.line_height > 0 {
		f := format.face
		em := params_em(p)
		ascent := design_to_px(i32(f.ascent), f.units_per_em, em)
		descent := design_to_px(i32(f.descent), f.units_per_em, em)
		layout->SetLineSpacing(.UNIFORM, p.line_height, (p.line_height - ascent - descent) / 2 + ascent)
	}
	if p.trim == .Ellipsis && format.ellipsis != nil && (!unbounded || p.max_lines > 0) {
		trimming := dwrite.TRIMMING {
			granularity = .CHARACTER,
		}
		layout->SetTrimming(&trimming, format.ellipsis)
	}
	if p.max_lines > 0 && p.trim == .Ellipsis {
		dwrite_line_metrics(s, layout)
		if len(s.line_metrics) > p.max_lines {
			height: f32
			for m in s.line_metrics[:p.max_lines] {
				height += m.height
			}
			layout->SetMaxHeight(height)
		}
	}
	if p.align != .Start {
		if unbounded {
			metrics: dwrite.TEXT_METRICS
			layout->GetMetrics(&metrics)
			layout->SetMaxWidth(metrics.width)
		}
		layout->SetTextAlignment(.CENTER if p.align == .Center else .TRAILING)
	}
	return layout, true
}

@(private = "file")
dwrite_widen :: proc(s: ^DWrite_Shaper, str: string) {
	clear(&s.wide)
	clear(&s.byte_at)
	for r, i in str {
		if r >= 0x10000 {
			v := u32(r) - 0x10000
			append(&s.wide, u16(0xD800 + (v >> 10)), u16(0xDC00 + (v & 0x3FF)))
			append(&s.byte_at, i, i)
		} else {
			append(&s.wide, u16(r))
			append(&s.byte_at, i)
		}
	}
	append(&s.byte_at, len(str))
}

@(private = "file")
dwrite_format :: proc(s: ^DWrite_Shaper, p: Params) -> (DWrite_Format, bool) {
	st := p.style
	weight := st.weight if st.weight > 0 else 400
	key := DWrite_Format_Key {
		em      = params_em(p),
		weight  = weight,
		family  = st.family,
		optical = dwrite_optical(st.size_dip) if st.family == .UI else .Text,
		italic  = st.italic,
	}
	if !(key.em > 0) {
		return {}, false
	}
	if f, found := s.formats[key]; found {
		return f, true
	}
	style: dwrite.FONT_STYLE = .ITALIC if st.italic else .NORMAL
	for name in dwrite_family_names(st.family, st.size_dip) {
		face, found := dwrite_face_by_name(s.rasterizer, name, weight, st.italic)
		if !found {
			continue
		}
		f := DWrite_Format {
			face = face,
		}
		wide := win.utf8_to_wstring(name, context.temp_allocator)
		hr := s.rasterizer.factory->CreateTextFormat(
			wide,
			s.rasterizer.collection,
			dwrite.FONT_WEIGHT(weight),
			style,
			.NORMAL,
			key.em,
			win.wstring(&s.locale[0]),
			&f.format,
		)
		if win.FAILED(hr) {
			continue
		}
		if win.FAILED(s.rasterizer.factory->CreateEllipsisTrimmingSign(f.format, &f.ellipsis)) {
			f.ellipsis = nil
		}
		s.formats[key] = f
		return f, true
	}
	return {}, false
}

@(private = "file")
dwrite_line_metrics :: proc(s: ^DWrite_Shaper, layout: ^dwrite.ITextLayout) {
	count: u32
	layout->GetLineMetrics(nil, 0, &count)
	resize(&s.line_metrics, int(count))
	if count > 0 {
		layout->GetLineMetrics(raw_data(s.line_metrics), count, &count)
	}
}

@(private = "file")
dwrite_cluster_metrics :: proc(s: ^DWrite_Shaper, layout: ^dwrite.ITextLayout) {
	count: u32
	layout->GetClusterMetrics(nil, 0, &count)
	resize(&s.cluster_metrics, int(count))
	if count > 0 {
		layout->GetClusterMetrics(raw_data(s.cluster_metrics), count, &count)
	}
}

@(private = "file")
dwrite_shape_proc :: proc(
	data: rawptr,
	str: string,
	p: Params,
	spans: []Span,
	out: ^Layout,
	allocator: runtime.Allocator,
) -> bool {
	s := (^DWrite_Shaper)(data)
	tl, ok := dwrite_text_layout_create(s, str, p, spans)
	if !ok {
		return false
	}
	defer dwrite_release(tl)
	return dwrite_collect(s, tl, len(str), p, spans, out, allocator)
}

@(private = "file")
dwrite_collect :: proc(
	s: ^DWrite_Shaper,
	tl: ^dwrite.ITextLayout,
	text_len: int,
	p: Params,
	spans: []Span,
	out: ^Layout,
	allocator: runtime.Allocator,
) -> bool {
	dwrite_line_metrics(s, tl)
	dwrite_cluster_metrics(s, tl)
	if len(s.line_metrics) == 0 {
		return false
	}
	n := len(s.wide)
	keep := len(s.line_metrics)
	if p.max_lines > 0 {
		keep = min(keep, p.max_lines)
	}
	resize(&s.baselines, len(s.line_metrics))
	{
		y: f32
		s.ascending = true
		for m, i in s.line_metrics {
			s.baselines[i] = y + m.baseline
			if i > 0 && s.baselines[i] <= s.baselines[i - 1] do s.ascending = false
			y += m.height
		}
	}
	resize(&s.edges, n)
	resize(&s.drawn, n)
	for &d in s.drawn {
		d = false
	}
	clear(&s.glyphs)
	clear(&s.glyph_text)
	clear(&s.glyph_line)
	clear(&s.inlines)

	lines := make([]Line, keep, allocator)
	ends := make([]int, keep, context.temp_allocator)
	top: f32
	pos := 0
	for &line, i in lines {
		m := s.line_metrics[i]
		end := pos + int(m.length)
		line.bytes = {s.byte_at[pos], s.byte_at[end]}
		line.newline = s.byte_at[end] - s.byte_at[end - int(m.newlineLength)]
		line.trailing = s.byte_at[end - int(m.newlineLength)] - s.byte_at[end - int(m.trailingWhitespaceLength)]
		line.top = top
		line.height = m.height
		line.baseline = top + m.baseline
		line.trimmed = bool(m.isTrimmed)
		ends[i] = end
		top += m.height
		pos = end
	}
	visible_end := pos
	if keep < len(s.line_metrics) {
		lines[keep - 1].trimmed = true
	}

	if win.FAILED(tl->Draw(s, &s.renderer, 0, 0)) {
		delete(lines, allocator)
		return false
	}

	breaks := make([]int, keep, context.temp_allocator)
	for &b, i in breaks {
		b = ends[i] - int(s.line_metrics[i].newlineLength)
	}
	list := make([dynamic]Cluster, 0, len(s.cluster_metrics), allocator)
	pos = 0
	li := 0
	for cm in s.cluster_metrics {
		start := pos
		end := min(pos + int(cm.length), n)
		pos = end
		for li < keep - 1 && start >= ends[li] {
			li += 1
		}
		c := Cluster {
			bytes = {s.byte_at[start], s.byte_at[end]},
			line  = li,
		}
		if .IS_RIGHT_TO_LEFT in cm.flags {
			c.flags += {.Rtl}
		}
		if .IS_WHITESPACE in cm.flags {
			c.flags += {.Whitespace}
		}
		if .IS_NEWLINE in cm.flags || (start >= breaks[li] && start < ends[li]) {
			c.flags += {.Newline}
		}
		if .IS_SOFT_HYPHEN in cm.flags {
			c.flags += {.Soft_Hyphen}
		}
		if .CAN_WRAP_LINE_AFTER in cm.flags {
			c.flags += {.Wrap_After}
		}
		dwrite_cluster_edges(s, tl, &c, start, end, visible_end)
		if len(list) > 0 && .Newline in c.flags && start > breaks[li] && start < ends[li] {
			prev := &list[len(list) - 1]
			if .Newline in prev.flags && prev.line == li {
				prev.bytes[1] = c.bytes[1]
				prev.flags += c.flags
				prev.x0, prev.x1 = min(prev.x0, c.x0), max(prev.x1, c.x1)
				continue
			}
		}
		append(&list, c)
	}
	clusters := list[:]

	first := 0
	for &line, i in lines {
		last := first
		for last < len(clusters) && clusters[last].line == i {
			last += 1
		}
		line.clusters = {first, last}
		first = last
	}

	for &line, i in lines {
		content_end := line.bytes[1] - line.newline - line.trailing
		found := false
		lo, hi: f32
		for c in clusters[line.clusters[0]:line.clusters[1]] {
			if .Hidden in c.flags || c.bytes[0] >= content_end {
				continue
			}
			lo = min(lo, c.x0) if found else c.x0
			hi = max(hi, c.x1) if found else c.x1
			found = true
		}
		for inline in s.inlines {
			if inline.line != i {
				continue
			}
			lo = min(lo, inline.x0) if found else inline.x0
			hi = max(hi, inline.x1) if found else inline.x1
			found = true
		}
		if !found {
			x, y: f32
			metrics: dwrite.HIT_TEST_METRICS
			tl->HitTestTextPosition(dwrite_text_position(s, line.bytes[0]), false, &x, &y, &metrics)
			lo, hi = x, x
		}
		line.left = lo
		line.width = hi - lo
	}

	for &c in clusters {
		if .Hidden in c.flags {
			c.x0, c.x1 = dwrite_hidden_x(clusters, lines[c.line], s.inlines[:], c.line)
		}
	}

	counts := make([]int, keep + 2, context.temp_allocator)
	for line in s.glyph_line {
		counts[min(line, keep) + 1] += 1
	}
	for i in 1 ..< len(counts) {
		counts[i] += counts[i - 1]
	}
	kept := counts[keep]
	glyphs := make([]Placed_Glyph, kept, allocator)
	fill := make([]int, keep, context.temp_allocator)
	for g, gi in s.glyphs {
		line := s.glyph_line[gi]
		if line >= keep {
			continue
		}
		placed := g
		text := s.glyph_text[gi]
		if text >= 0 {
			placed.color = span_color(spans, s.byte_at[text])
		} else if fill[line] > 0 {
			placed.color = glyphs[counts[line] + fill[line] - 1].color
		}
		glyphs[counts[line] + fill[line]] = placed
		fill[line] += 1
	}
	for &line, i in lines {
		line.glyphs = {counts[i], counts[i + 1]}
	}

	size: Vec2
	for line in lines {
		size.x = max(size.x, line.width)
	}
	size.y = top
	out^ = Layout {
		size     = size,
		lines    = lines,
		glyphs   = glyphs,
		clusters = clusters,
		text_len = text_len,
	}
	layout_finish(out, allocator)
	return true
}

@(private = "file")
dwrite_cluster_edges :: proc(s: ^DWrite_Shaper, tl: ^dwrite.ITextLayout, c: ^Cluster, start, end, visible_end: int) {
	drawn := false
	for t in start ..< end {
		if !s.drawn[t] {
			continue
		}
		e := s.edges[t]
		if !drawn {
			c.x0, c.x1 = e[0], e[1]
			drawn = true
		} else {
			c.x0, c.x1 = min(c.x0, e[0]), max(c.x1, e[1])
		}
	}
	if drawn {
		return
	}
	if start >= visible_end {
		c.flags += {.Hidden}
		return
	}
	lead, trail, y: f32
	metrics: dwrite.HIT_TEST_METRICS
	tl->HitTestTextPosition(u32(start), false, &lead, &y, &metrics)
	trimmed := bool(metrics.isTrimmed)
	tl->HitTestTextPosition(u32(start), true, &trail, &y, &metrics)
	c.x0, c.x1 = min(lead, trail), max(lead, trail)
	if trimmed && .Newline not_in c.flags {
		c.flags += {.Hidden}
	}
}

@(private = "file")
dwrite_hidden_x :: proc(clusters: []Cluster, line: Line, inlines: []DWrite_Inline, index: int) -> (f32, f32) {
	x: f32 = line.left
	found := false
	for inline in inlines {
		if inline.line == index {
			x = inline.x0 if !found else min(x, inline.x0)
			found = true
		}
	}
	if found {
		return x, x
	}
	for c in clusters[line.clusters[0]:line.clusters[1]] {
		if .Hidden in c.flags {
			continue
		}
		x = c.x1 if !found else max(x, c.x1)
		found = true
	}
	return x, x
}

@(private = "file")
dwrite_line_for :: proc(s: ^DWrite_Shaper, baseline: f32) -> int {
	if s.ascending {
		at, _ := slice.binary_search(s.baselines[:], baseline)
		if at == len(s.baselines) || at > 0 && baseline - s.baselines[at - 1] <= s.baselines[at] - baseline do at -= 1
		return at
	}
	best := 0
	distance := max(f32)
	for b, i in s.baselines {
		if d := abs(b - baseline); d < distance {
			best, distance = i, d
		}
	}
	return best
}

@(private = "file")
dwrite_renderer_query :: proc "system" (this: ^win.IUnknown, riid: win.REFIID, object: ^rawptr) -> win.HRESULT {
	if riid^ == win.IUnknown_UUID^ || riid^ == dwrite.IPixelSnapping_UUID || riid^ == dwrite.ITextRenderer_UUID {
		object^ = this
		return win.S_OK
	}
	object^ = nil
	return DWRITE_E_NOINTERFACE
}

@(private = "file")
dwrite_renderer_ref :: proc "system" (this: ^win.IUnknown) -> win.ULONG {
	return 1
}

@(private = "file")
dwrite_renderer_snapping :: proc "system" (
	this: ^dwrite.IPixelSnapping,
	clientDrawingContext: rawptr,
	isDisabled: ^win.BOOL,
) -> win.HRESULT {
	isDisabled^ = true
	return win.S_OK
}

@(private = "file")
dwrite_renderer_transform :: proc "system" (
	this: ^dwrite.IPixelSnapping,
	clientDrawingContext: rawptr,
	transform: ^dwrite.MATRIX,
) -> win.HRESULT {
	transform^ = {1, 0, 0, 1, 0, 0}
	return win.S_OK
}

@(private = "file")
dwrite_renderer_pixels_per_dip :: proc "system" (
	this: ^dwrite.IPixelSnapping,
	clientDrawingContext: rawptr,
	pixelsPerDip: ^f32,
) -> win.HRESULT {
	pixelsPerDip^ = 1
	return win.S_OK
}

@(private = "file")
dwrite_renderer_glyph_run :: proc "system" (
	this: ^dwrite.ITextRenderer,
	clientDrawingContext: rawptr,
	baselineOriginX: f32,
	baselineOriginY: f32,
	measuringMode: dwrite.MEASURING_MODE,
	glyphRun: ^dwrite.GLYPH_RUN,
	glyphRunDescription: ^dwrite.GLYPH_RUN_DESCRIPTION,
	clientDrawingEffect: ^win.IUnknown,
) -> win.HRESULT {
	s := (^DWrite_Shaper)(this)
	context = s.ctx
	run := glyphRun
	face, adopted := dwrite_face_adopt(s.rasterizer, run.fontFace)
	if !adopted {
		return win.S_OK
	}
	count := int(run.glyphCount)
	rtl := run.bidiLevel & 1 == 1
	line := dwrite_line_for(s, baselineOriginY)
	resize(&s.advances, count + 1)
	s.advances[0] = 0
	for i in 0 ..< count {
		s.advances[i + 1] = s.advances[i] + run.glyphAdvances[i]
	}
	first := len(s.glyphs)
	for i in 0 ..< count {
		offset: dwrite.GLYPH_OFFSET
		if run.glyphOffsets != nil {
			offset = run.glyphOffsets[i]
		}
		x := baselineOriginX + s.advances[i] + offset.advanceOffset
		if rtl {
			x = baselineOriginX - s.advances[i + 1] - offset.advanceOffset
		}
		append(
			&s.glyphs,
			Placed_Glyph {
				pos = {x, baselineOriginY - offset.ascenderOffset},
				size = run.fontEmSize,
				face = face.id,
				id = run.glyphIndices[i],
			},
		)
		append(&s.glyph_text, DWRITE_TEXT_INLINE)
		append(&s.glyph_line, line)
	}
	desc := glyphRunDescription
	if s.in_inline || desc == nil || desc.clusterMap == nil {
		return win.S_OK
	}
	length := int(desc.stringLength)
	base := int(desc.textPosition)
	k := 0
	for k < length {
		g0 := int(desc.clusterMap[k])
		next := k + 1
		for next < length && int(desc.clusterMap[next]) == g0 {
			next += 1
		}
		g1 := int(desc.clusterMap[next]) if next < length else count
		g0 = clamp(g0, 0, count)
		g1 = clamp(g1, g0, count)
		x0 := baselineOriginX + s.advances[g0]
		x1 := baselineOriginX + s.advances[g1]
		if rtl {
			x0, x1 = baselineOriginX - s.advances[g1], baselineOriginX - s.advances[g0]
		}
		for t in base + k ..< min(base + next, len(s.drawn)) {
			if s.drawn[t] {
				s.edges[t] = {min(s.edges[t][0], x0), max(s.edges[t][1], x1)}
			} else {
				s.edges[t] = {x0, x1}
				s.drawn[t] = true
			}
		}
		for g in g0 ..< g1 {
			s.glyph_text[first + g] = base + k
		}
		k = next
	}
	return win.S_OK
}

@(private = "file")
dwrite_renderer_underline :: proc "system" (
	this: ^dwrite.ITextRenderer,
	clientDrawingContext: rawptr,
	baselineOriginX: f32,
	baselineOriginY: f32,
	underline: ^dwrite.UNDERLINE,
	clientDrawingEffect: ^win.IUnknown,
) -> win.HRESULT {
	return win.S_OK
}

@(private = "file")
dwrite_renderer_strikethrough :: proc "system" (
	this: ^dwrite.ITextRenderer,
	clientDrawingContext: rawptr,
	baselineOriginX: f32,
	baselineOriginY: f32,
	strikethrough: ^dwrite.STRIKETHROUGH,
	clientDrawingEffect: ^win.IUnknown,
) -> win.HRESULT {
	return win.S_OK
}

@(private = "file")
dwrite_renderer_inline_object :: proc "system" (
	this: ^dwrite.ITextRenderer,
	clientDrawingContext: rawptr,
	originX: f32,
	originY: f32,
	inlineObject: ^dwrite.IInlineObject,
	isSideways: win.BOOL,
	isRightToLeft: win.BOOL,
	clientDrawingEffect: ^win.IUnknown,
) -> win.HRESULT {
	s := (^DWrite_Shaper)(this)
	context = s.ctx
	metrics: dwrite.INLINE_OBJECT_METRICS
	inlineObject->GetMetrics(&metrics)
	line := dwrite_line_for(s, originY + metrics.baseline)
	append(&s.inlines, DWrite_Inline{x0 = originX, x1 = originX + metrics.width, line = line})
	s.in_inline = true
	hr := inlineObject->Draw(
		clientDrawingContext,
		this,
		originX,
		originY,
		isSideways,
		isRightToLeft,
		clientDrawingEffect,
	)
	s.in_inline = false
	return hr
}

@(private = "file")
dwrite_shaper_destroy_proc :: proc(data: rawptr) {
	dwrite_shaper_destroy((^DWrite_Shaper)(data))
}
