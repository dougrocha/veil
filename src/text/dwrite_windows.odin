package text

import "core:math"
import "core:slice"
import win "core:sys/windows"

import "dwrite"

DWrite_Optical :: enum u8 {
	Small,
	Text,
	Display,
}

DWRITE_SMALL_MAX_DIP :: 12
DWRITE_DISPLAY_MIN_DIP :: 20

DWrite_Face :: struct {
	font_face: ^dwrite.IFontFace2,
	face:      Face,
}

DWrite_Lookup :: struct {
	family:  Family,
	weight:  u16,
	italic:  bool,
	optical: DWrite_Optical,
}

DWrite_Layer :: struct {
	analysis: ^dwrite.IGlyphRunAnalysis,
	bounds:   win.RECT,
	color:    dwrite.COLOR_F,
}

DWrite_Rasterizer :: struct {
	factory:    ^dwrite.IFactory2,
	collection: ^dwrite.IFontCollection,
	faces:      [dynamic]DWrite_Face,
	by_pointer: map[^dwrite.IFontFace]Face_Id,
	lookups:    map[DWrite_Lookup]Face_Id,
	coverage:   [dynamic]u8,
	layers:     [dynamic]DWrite_Layer,
	paint:      [dynamic][4]f32,
}

DWRITE_DEFAULT_GAMMA :: Gamma {
	gamma                       = 1.8,
	enhanced_contrast           = 0.5,
	grayscale_enhanced_contrast = 1.0,
	cleartype_level             = 1.0,
}

dwrite_create :: proc() -> (d: ^DWrite_Rasterizer, ok: bool) {
	factory: ^dwrite.IFactory2
	if win.FAILED(dwrite.CreateFactory(.SHARED, &dwrite.IFactory2_UUID, (^rawptr)(&factory))) {
		return nil, false
	}
	collection: ^dwrite.IFontCollection
	if win.FAILED(factory->GetSystemFontCollection(&collection, false)) {
		dwrite_release(factory)
		return nil, false
	}
	d = new(DWrite_Rasterizer)
	d.factory = factory
	d.collection = collection
	return d, true
}

dwrite_rasterizer :: proc(d: ^DWrite_Rasterizer) -> Rasterizer {
	return Rasterizer {
		data = d,
		face = dwrite_face_proc,
		glyphs = dwrite_glyphs_proc,
		advances = dwrite_advances_proc,
		raster = dwrite_raster_proc,
		gamma = dwrite_gamma_proc,
		destroy = dwrite_destroy_proc,
	}
}

dwrite_destroy :: proc(d: ^DWrite_Rasterizer) {
	if d == nil {
		return
	}
	for entry in d.faces {
		dwrite_release(entry.font_face)
	}
	dwrite_release(d.collection)
	dwrite_release(d.factory)
	delete(d.faces)
	delete(d.by_pointer)
	delete(d.lookups)
	delete(d.coverage)
	delete(d.layers)
	delete(d.paint)
	free(d)
}

dwrite_optical :: proc(size_dip: f32) -> DWrite_Optical {
	switch {
	case size_dip <= DWRITE_SMALL_MAX_DIP:
		return .Small
	case size_dip >= DWRITE_DISPLAY_MIN_DIP:
		return .Display
	}
	return .Text
}

dwrite_family_names :: proc(family: Family, size_dip: f32) -> [2]string {
	switch family {
	case .Icon:
		return {"Segoe Fluent Icons", "Segoe MDL2 Assets"}
	case .UI:
		switch dwrite_optical(size_dip) {
		case .Small:
			return {"Segoe UI Variable Small", "Segoe UI"}
		case .Display:
			return {"Segoe UI Variable Display", "Segoe UI"}
		case .Text:
			return {"Segoe UI Variable Text", "Segoe UI"}
		}
	}
	return {"Segoe UI", "Segoe UI"}
}

dwrite_face_by_name :: proc(d: ^DWrite_Rasterizer, name: string, weight: u16, italic: bool) -> (Face, bool) {
	index: u32
	exists: win.BOOL
	wide := win.utf8_to_wstring(name, context.temp_allocator)
	if win.FAILED(d.collection->FindFamilyName(wide, &index, &exists)) || !exists {
		return {}, false
	}
	family: ^dwrite.IFontFamily
	if win.FAILED(d.collection->GetFontFamily(index, &family)) {
		return {}, false
	}
	defer dwrite_release(family)
	style: dwrite.FONT_STYLE = .ITALIC if italic else .NORMAL
	font: ^dwrite.IFont
	if win.FAILED(family->GetFirstMatchingFont(dwrite.FONT_WEIGHT(weight), .NORMAL, style, &font)) {
		return {}, false
	}
	defer dwrite_release(font)
	font_face: ^dwrite.IFontFace
	if win.FAILED(font->CreateFontFace(&font_face)) {
		return {}, false
	}
	defer dwrite_release(font_face)
	return dwrite_face_adopt(d, font_face)
}

dwrite_face_adopt :: proc(d: ^DWrite_Rasterizer, font_face: ^dwrite.IFontFace) -> (Face, bool) {
	if font_face == nil {
		return {}, false
	}
	if id, found := d.by_pointer[font_face]; found {
		return d.faces[id - 1].face, true
	}
	face2: ^dwrite.IFontFace2
	if win.FAILED(font_face->QueryInterface(&dwrite.IFontFace2_UUID, (^rawptr)(&face2))) {
		return {}, false
	}
	metrics: dwrite.FONT_METRICS
	face2->GetMetrics(&metrics)
	face := Face {
		id                  = Face_Id(len(d.faces) + 1),
		units_per_em        = metrics.designUnitsPerEm,
		ascent              = i16(metrics.ascent),
		descent             = i16(metrics.descent),
		line_gap            = metrics.lineGap,
		cap_height          = i16(metrics.capHeight),
		x_height            = i16(metrics.xHeight),
		underline_position  = metrics.underlinePosition,
		underline_thickness = i16(metrics.underlineThickness),
		color               = bool(face2->IsColorFont()),
		icon                = dwrite_draws_icons(face2),
	}
	append(&d.faces, DWrite_Face{font_face = face2, face = face})
	d.by_pointer[font_face] = face.id
	d.by_pointer[(^dwrite.IFontFace)(face2)] = face.id
	return face, true
}

@(private = "file")
dwrite_draws_icons :: proc(font_face: ^dwrite.IFontFace2) -> bool {
	samples := [2]u32{0xE700, 'A'}
	found: [2]u16
	if win.FAILED(font_face->GetGlyphIndices(&samples[0], len(samples), &found[0])) {
		return false
	}
	return found[0] != 0 && found[1] == 0
}

dwrite_font_face :: proc(d: ^DWrite_Rasterizer, id: Face_Id) -> ^dwrite.IFontFace2 {
	entry := dwrite_entry(d, id)
	return entry.font_face if entry != nil else nil
}

dwrite_release :: proc(object: ^win.IUnknown) {
	if object != nil {
		object->Release()
	}
}

@(private = "file")
dwrite_entry :: proc(d: ^DWrite_Rasterizer, id: Face_Id) -> ^DWrite_Face {
	if id == NO_FACE || int(id) > len(d.faces) {
		return nil
	}
	return &d.faces[id - 1]
}

@(private = "file")
dwrite_face_proc :: proc(data: rawptr, family: Family, weight: u16, italic: bool, size_dip: f32) -> (Face, bool) {
	d := (^DWrite_Rasterizer)(data)
	optical := dwrite_optical(size_dip) if family == .UI else .Text
	key := DWrite_Lookup {
		family  = family,
		weight  = weight,
		italic  = italic,
		optical = optical,
	}
	if id, found := d.lookups[key]; found {
		return d.faces[id - 1].face, true
	}
	for name in dwrite_family_names(family, size_dip) {
		if face, ok := dwrite_face_by_name(d, name, weight, italic); ok {
			d.lookups[key] = face.id
			return face, true
		}
	}
	return {}, false
}

@(private = "file")
dwrite_glyphs_proc :: proc(data: rawptr, face: Face_Id, codepoints: []rune, out: []u16) -> bool {
	d := (^DWrite_Rasterizer)(data)
	entry := dwrite_entry(d, face)
	if entry == nil || len(out) < len(codepoints) {
		return false
	}
	if len(codepoints) == 0 {
		return true
	}
	points := ([^]u32)(rawptr(raw_data(codepoints)))
	return win.SUCCEEDED(entry.font_face->GetGlyphIndices(points, u32(len(codepoints)), raw_data(out)))
}

@(private = "file")
dwrite_advances_proc :: proc(data: rawptr, face: Face_Id, glyphs: []u16, out: []i32) -> bool {
	d := (^DWrite_Rasterizer)(data)
	entry := dwrite_entry(d, face)
	if entry == nil || len(out) < len(glyphs) {
		return false
	}
	if len(glyphs) == 0 {
		return true
	}
	return win.SUCCEEDED(
		entry.font_face->GetDesignGlyphAdvances(u32(len(glyphs)), raw_data(glyphs), raw_data(out), false),
	)
}

@(private = "file")
dwrite_raster_proc :: proc(
	data: rawptr,
	face: Face_Id,
	glyph: u16,
	size_px: f32,
	subpixel: u8,
	mode: Raster_Mode,
	out: ^Bitmap,
) -> bool {
	d := (^DWrite_Rasterizer)(data)
	clear(&out.pixels)
	out.width, out.height, out.left, out.top, out.color, out.icon = 0, 0, 0, 0, false, false
	entry := dwrite_entry(d, face)
	if entry == nil || !(size_px > 0) {
		return false
	}
	index := glyph
	advance: f32 = 0
	run := dwrite.GLYPH_RUN {
		fontFace      = entry.font_face,
		fontEmSize    = size_px,
		glyphCount    = 1,
		glyphIndices  = &index,
		glyphAdvances = &advance,
	}
	if entry.face.icon {
		return dwrite_raster_icon(d, &run, entry.face.units_per_em, out)
	}
	origin_x := subpixel_offset(subpixel)
	if entry.face.color {
		if handled, ok := dwrite_raster_color(d, &run, origin_x, out); handled {
			return ok
		}
	}
	return dwrite_raster_mask(d, &run, origin_x, mode, out)
}

@(private = "file")
dwrite_analysis :: proc(
	d: ^DWrite_Rasterizer,
	run: ^dwrite.GLYPH_RUN,
	antialias: dwrite.TEXT_ANTIALIAS_MODE,
	origin_x, origin_y: f32,
	transform: ^dwrite.MATRIX = nil,
) -> (
	^dwrite.IGlyphRunAnalysis,
	bool,
) {
	analysis: ^dwrite.IGlyphRunAnalysis
	hr := d.factory->CreateGlyphRunAnalysis2(
		run,
		transform,
		.NATURAL_SYMMETRIC,
		.NATURAL,
		.DEFAULT,
		antialias,
		origin_x,
		origin_y,
		&analysis,
	)
	return analysis, win.SUCCEEDED(hr)
}

@(private = "file")
ICON_SAMPLES :: 4

@(private = "file")
ICON_STROKES_PER_EM :: 16

@(private = "file")
ICON_RESIZE_MAX :: 0.8

@(private = "file")
ICON_STRETCH_MAX :: 0.1

@(private = "file")
ICON_STRETCH_LEAST :: 4

@(private = "file")
ICON_SQUARE_SLACK :: 0.5

@(private = "file")
Icon_Axis :: struct {
	low, extent: f32,
}

@(private = "file")
Icon_Fit :: struct {
	using axis: Icon_Axis,
	sharpness:  f32,
}

@(private = "file")
dwrite_raster_icon :: proc(d: ^DWrite_Rasterizer, run: ^dwrite.GLYPH_RUN, units_per_em: u16, out: ^Bitmap) -> bool {
	m: dwrite.GLYPH_METRICS
	if win.FAILED(run.fontFace->GetDesignGlyphMetrics(run.glyphIndices, 1, &m, false)) {
		return false
	}
	k := run.fontEmSize / f32(units_per_em)
	from := [2]Icon_Axis {
		{f32(m.leftSideBearing) * k, f32(i32(m.advanceWidth) - m.leftSideBearing - m.rightSideBearing) * k},
		{f32(m.topSideBearing - m.verticalOriginY) * k, f32(i32(m.advanceHeight) - m.topSideBearing - m.bottomSideBearing) * k},
	}
	out.icon = true
	if from.x.extent <= 0 || from.y.extent <= 0 {
		return true
	}
	loose := [2]Icon_Axis{{0, math.ceil(from.x.extent)}, {0, math.ceil(from.y.extent)}}
	dwrite_cover_icon(d, run, from, loose) or_return
	icon_shrink(d, icon_fit(d, from, loose, run.fontEmSize / ICON_STROKES_PER_EM), int(loose.x.extent) * ICON_SAMPLES, out)
	return true
}

@(private = "file")
icon_fit :: proc(d: ^DWrite_Rasterizer, from, loose: [2]Icon_Axis, stroke: f32) -> (fitted: [2]Icon_Axis) {
	square := abs(from.x.extent - from.y.extent) < ICON_SQUARE_SLACK
	small := min(from.x.extent, from.y.extent) <= ICON_STRETCH_LEAST
	width, height := int(loose.x.extent) * ICON_SAMPLES, int(loose.y.extent) * ICON_SAMPLES
	columns := make([]f32, width, context.temp_allocator)
	rows := make([]f32, height, context.temp_allocator)
	#no_bounds_check for &row, y in rows {
		for four, i in icon_fours(d.coverage[y * width:][:width]) {
			if four == {} do continue
			for v, x in four {
				row += f32(v)
				columns[i * ICON_SAMPLES + x] += f32(v)
			}
		}
	}
	across, down := icon_fits(from.x, columns, stroke), icon_fits(from.y, rows, stroke)
	fitted = {across[0].axis, down[0].axis}
	best := f32(-1)
	for x in across {
		for y in down {
			stretch := abs(x.extent / from.x.extent - y.extent / from.y.extent)
			if square && x.extent != y.extent || !small && stretch > ICON_STRETCH_MAX {
				continue
			}
			if x.sharpness + y.sharpness > best {
				best = x.sharpness + y.sharpness
				fitted = {x.axis, y.axis}
			}
		}
	}
	return
}

@(private = "file")
icon_fits :: proc(from: Icon_Axis, profile: []f32, stroke: f32) -> [2]Icon_Fit {
	fits: [2]Icon_Fit
	for &fit, i in fits {
		fit.extent = max(math.floor(from.extent) + f32(i), 1)
		fit.low = math.round(from.low + (from.extent - fit.extent) / 2)
		fit.sharpness = icon_sharpness(profile, int(fit.extent)) / min(stroke * fit.extent / from.extent, 1)
	}
	if abs(fits[1].extent - from.extent) > ICON_RESIZE_MAX do fits[1] = fits[0]
	if abs(fits[0].extent - from.extent) > ICON_RESIZE_MAX do fits[0] = fits[1]
	return fits
}

@(private = "file")
icon_sharpness :: proc(profile: []f32, pixels: int) -> f32 {
	sums := make([]f32, pixels + 1, context.temp_allocator)
	most: f32
	for share, i in icon_shares(len(profile), pixels) {
		sums[share.pixel] += profile[i] * share.here
		sums[share.pixel + 1] += profile[i] * share.after
		most = max(most, profile[i])
	}
	ink, sharp: f32
	for sum in sums {
		ink += sum
		sharp += sum * sum
	}
	return sharp / (ink * most) if ink > 0 else 0
}

@(private = "file")
dwrite_cover_icon :: proc(d: ^DWrite_Rasterizer, run: ^dwrite.GLYPH_RUN, from, to: [2]Icon_Axis) -> bool {
	wide, tall := to.x.extent / from.x.extent * ICON_SAMPLES, to.y.extent / from.y.extent * ICON_SAMPLES
	fit := dwrite.MATRIX{wide, 0, 0, tall, -from.x.low * wide, -from.y.low * tall}
	analysis := dwrite_analysis(d, run, .GRAYSCALE, 0, 0, &fit) or_return
	defer dwrite_release(analysis)
	bounds := win.RECT{0, 0, i32(to.x.extent) * ICON_SAMPLES, i32(to.y.extent) * ICON_SAMPLES}
	resize(&d.coverage, int(bounds.right) * int(bounds.bottom))
	return win.SUCCEEDED(analysis->CreateAlphaTexture(.ALIASED_1x1, &bounds, raw_data(d.coverage), u32(len(d.coverage))))
}

@(private = "file")
icon_shrink :: proc(d: ^DWrite_Rasterizer, to: [2]Icon_Axis, stride: int, out: ^Bitmap) {
	out.width, out.height = i32(to.x.extent), i32(to.y.extent)
	out.left, out.top = i32(to.x.low), i32(to.y.low)
	width, height := int(out.width), int(out.height)
	lines := len(d.coverage) / stride
	columns := icon_shares(stride, width)
	rows := icon_shares(lines, height)
	sums := make([]f32, width * height, context.temp_allocator)
	line := make([]f32, width + 1, context.temp_allocator)
	#no_bounds_check for y in 0 ..< lines {
		slice.zero(line)
		inked := false
		for four, i in icon_fours(d.coverage[y * stride:][:stride]) {
			if four == {} do continue
			inked = true
			for v, x in four {
				share := columns[i * ICON_SAMPLES + x]
				line[share.pixel] += f32(v) * share.here
				line[share.pixel + 1] += f32(v) * share.after
			}
		}
		if !inked do continue
		row := rows[y]
		for x in 0 ..< width {
			sums[row.pixel * width + x] += line[x] * row.here
			if row.after > 0 do sums[(row.pixel + 1) * width + x] += line[x] * row.after
		}
	}
	resize(&out.pixels, len(sums) * BITMAP_BYTES_PER_PIXEL)
	for sum, i in sums do (^[4]u8)(&out.pixels[i * BITMAP_BYTES_PER_PIXEL])^ = u8(clamp(math.round(sum), 0, 255))
}

@(private = "file")
icon_fours :: proc(line: []u8) -> [][ICON_SAMPLES]u8 {
	return slice.reinterpret([][ICON_SAMPLES]u8, line)
}

@(private = "file")
Icon_Share :: struct {
	pixel:       int,
	here, after: f32,
}

@(private = "file")
icon_shares :: proc(samples, pixels: int) -> []Icon_Share {
	shares := make([]Icon_Share, samples, context.temp_allocator)
	step := f32(pixels) / f32(samples)
	for &share, i in shares {
		low, high := f32(i) * step, f32(i + 1) * step
		share.pixel = min(int(low + step * 0.01), pixels - 1)
		share.after = clamp(high - f32(share.pixel + 1), 0, step) if share.pixel + 1 < pixels else 0
		share.here = step - share.after
	}
	return shares
}

@(private = "file")
dwrite_raster_mask :: proc(
	d: ^DWrite_Rasterizer,
	run: ^dwrite.GLYPH_RUN,
	origin_x: f32,
	mode: Raster_Mode,
	out: ^Bitmap,
) -> bool {
	lcd := mode == .Lcd
	antialias: dwrite.TEXT_ANTIALIAS_MODE = .CLEARTYPE if lcd else .GRAYSCALE
	texture: dwrite.TEXTURE_TYPE = .CLEARTYPE_3x1 if lcd else .ALIASED_1x1
	analysis, ok := dwrite_analysis(d, run, antialias, origin_x, 0)
	if !ok {
		return false
	}
	defer dwrite_release(analysis)
	bounds: win.RECT
	if win.FAILED(analysis->GetAlphaTextureBounds(texture, &bounds)) {
		return false
	}
	width := bounds.right - bounds.left
	height := bounds.bottom - bounds.top
	if width <= 0 || height <= 0 {
		return true
	}
	channels := 3 if lcd else 1
	count := int(width) * int(height)
	resize(&d.coverage, count * channels)
	if win.FAILED(analysis->CreateAlphaTexture(texture, &bounds, raw_data(d.coverage), u32(len(d.coverage)))) {
		return false
	}
	resize(&out.pixels, count * BITMAP_BYTES_PER_PIXEL)
	if lcd {
		for i in 0 ..< count {
			r, g, b := d.coverage[i * 3], d.coverage[i * 3 + 1], d.coverage[i * 3 + 2]
			out.pixels[i * 4 + 0] = r
			out.pixels[i * 4 + 1] = g
			out.pixels[i * 4 + 2] = b
			out.pixels[i * 4 + 3] = u8((u32(r) + u32(g) + u32(b) + 1) / 3)
		}
	} else {
		for i in 0 ..< count {
			c := d.coverage[i]
			out.pixels[i * 4 + 0] = c
			out.pixels[i * 4 + 1] = c
			out.pixels[i * 4 + 2] = c
			out.pixels[i * 4 + 3] = c
		}
	}
	out.width, out.height = width, height
	out.left, out.top = bounds.left, bounds.top
	return true
}

@(private = "file")
dwrite_raster_color :: proc(
	d: ^DWrite_Rasterizer,
	run: ^dwrite.GLYPH_RUN,
	origin_x: f32,
	out: ^Bitmap,
) -> (
	handled: bool,
	ok: bool,
) {
	layers: ^dwrite.IColorGlyphRunEnumerator
	hr := d.factory->TranslateColorGlyphRun(origin_x, 0, run, nil, .NATURAL, nil, 0, &layers)
	if hr == dwrite.E_NOCOLOR {
		return false, false
	}
	if win.FAILED(hr) {
		return true, false
	}
	defer dwrite_release(layers)
	defer {
		for layer in d.layers {
			dwrite_release(layer.analysis)
		}
		clear(&d.layers)
	}
	area := win.RECT{max(i32), max(i32), min(i32), min(i32)}
	for {
		has_run: win.BOOL
		if win.FAILED(layers->MoveNext(&has_run)) {
			return true, false
		}
		if !has_run {
			break
		}
		color_run: ^dwrite.COLOR_GLYPH_RUN
		if win.FAILED(layers->GetCurrentRun(&color_run)) {
			return true, false
		}
		analysis, created := dwrite_analysis(
			d,
			&color_run.glyphRun,
			.GRAYSCALE,
			color_run.baselineOriginX,
			color_run.baselineOriginY,
		)
		if !created {
			return true, false
		}
		layer := DWrite_Layer {
			analysis = analysis,
			color    = color_run.runColor,
		}
		if color_run.paletteIndex == dwrite.NO_PALETTE_INDEX {
			layer.color = dwrite.FOREGROUND_LAYER_COLOR
		}
		append(&d.layers, layer)
		if win.FAILED(analysis->GetAlphaTextureBounds(.ALIASED_1x1, &d.layers[len(d.layers) - 1].bounds)) {
			return true, false
		}
		bounds := d.layers[len(d.layers) - 1].bounds
		if bounds.right > bounds.left && bounds.bottom > bounds.top {
			area.left = min(area.left, bounds.left)
			area.top = min(area.top, bounds.top)
			area.right = max(area.right, bounds.right)
			area.bottom = max(area.bottom, bounds.bottom)
		}
	}
	out.color = true
	if area.right <= area.left || area.bottom <= area.top {
		return true, true
	}
	width := area.right - area.left
	height := area.bottom - area.top
	resize(&d.paint, int(width) * int(height))
	for &p in d.paint {
		p = {}
	}
	for &layer in d.layers {
		b := layer.bounds
		layer_width := b.right - b.left
		layer_height := b.bottom - b.top
		if layer_width <= 0 || layer_height <= 0 {
			continue
		}
		resize(&d.coverage, int(layer_width) * int(layer_height))
		if win.FAILED(
			layer.analysis->CreateAlphaTexture(.ALIASED_1x1, &layer.bounds, raw_data(d.coverage), u32(len(d.coverage))),
		) {
			return true, false
		}
		c := layer.color
		for y in 0 ..< layer_height {
			row := (y + b.top - area.top) * width + (b.left - area.left)
			for x in 0 ..< layer_width {
				coverage := f32(d.coverage[y * layer_width + x]) / 255
				alpha := c.a * coverage
				if alpha <= 0 {
					continue
				}
				dst := &d.paint[row + x]
				keep := 1 - alpha
				dst^ = {c.r * alpha, c.g * alpha, c.b * alpha, alpha} + dst^ * keep
			}
		}
	}
	resize(&out.pixels, len(d.paint) * BITMAP_BYTES_PER_PIXEL)
	for p, i in d.paint {
		for channel in 0 ..< 4 {
			out.pixels[i * 4 + channel] = u8(math.round(clamp(p[channel], 0, 1) * 255))
		}
	}
	out.width, out.height = width, height
	out.left, out.top = area.left, area.top
	return true, true
}

@(private = "file")
dwrite_gamma_proc :: proc(data: rawptr, monitor: rawptr) -> Gamma {
	d := (^DWrite_Rasterizer)(data)
	params: ^dwrite.IRenderingParams
	hr: win.HRESULT
	if monitor != nil {
		hr = d.factory->CreateMonitorRenderingParams(win.HMONITOR(monitor), &params)
	} else {
		hr = d.factory->CreateRenderingParams(&params)
	}
	if win.FAILED(hr) {
		return DWRITE_DEFAULT_GAMMA
	}
	defer dwrite_release(params)
	geometry := params->GetPixelGeometry()
	g := Gamma {
		gamma             = params->GetGamma(),
		enhanced_contrast = params->GetEnhancedContrast(),
		cleartype_level   = params->GetClearTypeLevel(),
		bgr               = geometry == .BGR,
	}
	g.grayscale_enhanced_contrast = g.enhanced_contrast
	params1: ^dwrite.IRenderingParams1
	if win.SUCCEEDED(params->QueryInterface(&dwrite.IRenderingParams1_UUID, (^rawptr)(&params1))) {
		g.grayscale_enhanced_contrast = params1->GetGrayscaleEnhancedContrast()
		dwrite_release(params1)
	}
	g.cleartype = dwrite_system_cleartype() && geometry != .FLAT && g.cleartype_level > 0
	return g
}

@(private = "file")
dwrite_system_cleartype :: proc() -> bool {
	smoothing: win.BOOL
	if !win.SystemParametersInfoW(win.SPI_GETFONTSMOOTHING, 0, &smoothing, 0) || !smoothing {
		return false
	}
	kind: win.UINT
	if !win.SystemParametersInfoW(win.SPI_GETFONTSMOOTHINGTYPE, 0, &kind, 0) {
		return false
	}
	return kind == win.FE_FONTSMOOTHINGCLEARTYPE
}

@(private = "file")
dwrite_destroy_proc :: proc(data: rawptr) {
	dwrite_destroy((^DWrite_Rasterizer)(data))
}
