package probe_glyphs

import "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:path/filepath"
import "core:strings"
import win "core:sys/windows"

import stbi "vendor:stb/image"

import text "veil:text"
import "veil:text/dwrite"

SIZE_DIP :: 14
SIZE_PX :: 21
ICON_PX :: 24
EMOJI_PX :: 32
ATLAS_WIDTH :: 512
ATLAS_PADDING :: 1
MARGIN :: 8

SAMPLE :: "Kura: Hamburgefonstiv 0123456789 AVTo"
ICONS :: "\uE713\uE721\uE8C8\uE74D\uE710"
EMOJI :: "\U0001F600\U0001F98A\U0001F308"


Line :: struct {
	name:   string,
	face:   text.Face,
	sample: string,
	size:   f32,
	mode:   text.Raster_Mode,
	pen:    [dynamic]Placed,
	width:  f32,
}

Placed :: struct {
	key: Glyph_Key,
	x:   f32,
}

Glyph_Key :: struct {
	face:     text.Face_Id,
	glyph:    u16,
	size:     f32,
	subpixel: u8,
	mode:     text.Raster_Mode,
}

Slot :: struct {
	x, y:          i32,
	width, height: i32,
	left, top:     i32,
	color:         bool,
}

Atlas :: struct {
	pixels:     [dynamic]u8,
	height:     i32,
	cursor_x:   i32,
	cursor_y:   i32,
	row_height: i32,
	slots:      map[Glyph_Key]Slot,
}

Canvas :: struct {
	pixels:        []u8,
	width, height: i32,
}

Probe :: struct {
	raster:   text.Rasterizer,
	dwrite:   ^text.DWrite_Rasterizer,
	atlas:    Atlas,
	bitmap:   text.Bitmap,
	failures: int,
}

check :: proc(p: ^Probe, ok: bool, format: string, args: ..any) {
	fmt.printf("%s ", "PASS" if ok else "FAIL")
	fmt.printfln(format, ..args)
	if !ok {
		p.failures += 1
	}
}

main :: proc() {
	out_dir := "build/probe_glyphs"
	for arg in os.args[1:] {
		switch {
		case strings.has_prefix(arg, "-out:"):
			out_dir = arg[len("-out:"):]
		case:
			fmt.eprintfln("unknown argument %s; usage: probe_glyphs [-out:<dir>]", arg)
			os.exit(2)
		}
	}

	p: Probe
	dwrite, created := text.dwrite_create()
	if !created {
		fmt.eprintln("FAIL DirectWrite factory could not be created")
		os.exit(1)
	}
	p.dwrite = dwrite
	p.raster = text.dwrite_rasterizer(dwrite)
	defer p.raster.destroy(p.raster.data)

	check_gamma(&p)
	regular, semibold := check_faces(&p)

	icon, icon_ok := p.raster.face(p.raster.data, .Icon, 400, false, SIZE_DIP)
	check(&p, icon_ok, "icon face found: %s", face_family_name(&p, icon.id))
	emoji, emoji_ok := text.dwrite_face_by_name(dwrite, "Segoe UI Emoji", 400, false)
	check(&p, emoji_ok && emoji.color, "emoji face found and reports color glyphs: %s", face_family_name(&p, emoji.id))

	lines := []Line {
		{name = "400 grayscale", face = regular, sample = SAMPLE, size = SIZE_PX, mode = .Grayscale},
		{name = "600 grayscale", face = semibold, sample = SAMPLE, size = SIZE_PX, mode = .Grayscale},
		{name = "400 cleartype", face = regular, sample = SAMPLE, size = SIZE_PX, mode = .Lcd},
		{name = "600 cleartype", face = semibold, sample = SAMPLE, size = SIZE_PX, mode = .Lcd},
		{name = "icons", face = icon, sample = ICONS, size = ICON_PX, mode = .Grayscale},
		{name = "emoji", face = emoji, sample = EMOJI, size = EMOJI_PX, mode = .Grayscale},
	}
	for &line in lines {
		lay_out(&p, &line)
	}
	check(
		&p,
		lines[1].width > lines[0].width,
		"600 is wider than 400 (%.3f px > %.3f px), so each weight is its own instance",
		lines[1].width,
		lines[0].width,
	)

	check_modes(&p, lines)
	check_subpixel(&p, regular)
	check_adoption(&p, regular)

	atlas_path := filepath.join({out_dir, "atlas.png"}, context.temp_allocator) or_else ""
	preview_path := filepath.join({out_dir, "preview.png"}, context.temp_allocator) or_else ""
	_ = os.make_directory_all(out_dir)
	check(
		&p,
		write_atlas(&p.atlas, atlas_path),
		"atlas written: %s (%dx%d, %d glyphs)",
		atlas_path,
		ATLAS_WIDTH,
		p.atlas.height,
		len(p.atlas.slots),
	)
	check(&p, write_preview(&p, lines, preview_path), "preview written: %s", preview_path)

	text.bitmap_destroy(&p.bitmap)
	if p.failures > 0 {
		fmt.printfln("probe_glyphs: %d check(s) failed", p.failures)
		os.exit(1)
	}
	fmt.println("probe_glyphs: all checks passed")
}

check_gamma :: proc(p: ^Probe) {
	monitor := win.MonitorFromWindow(nil, .MONITOR_DEFAULTTOPRIMARY)
	g := p.raster.gamma(p.raster.data, rawptr(monitor))
	plausible := g.gamma >= 1 && g.gamma <= 3 && g.enhanced_contrast >= 0
	plausible &&= g.cleartype_level >= 0 && g.cleartype_level <= 1
	check(
		p,
		plausible,
		"primary monitor rendering params: gamma %.2f, contrast %.2f, grayscale contrast %.2f, " +
		"cleartype level %.2f, bgr %v, system cleartype %v",
		g.gamma,
		g.enhanced_contrast,
		g.grayscale_enhanced_contrast,
		g.cleartype_level,
		g.bgr,
		g.cleartype,
	)
}

check_faces :: proc(p: ^Probe) -> (regular, semibold: text.Face) {
	ok_regular, ok_semibold, ok_again: bool
	again: text.Face
	regular, ok_regular = p.raster.face(p.raster.data, .UI, 400, false, SIZE_DIP)
	semibold, ok_semibold = p.raster.face(p.raster.data, .UI, 600, false, SIZE_DIP)
	again, ok_again = p.raster.face(p.raster.data, .UI, 400, false, SIZE_DIP)
	if !ok_regular || !ok_semibold || !ok_again {
		check(p, false, "UI faces at 400 and 600 were found")
		os.exit(1)
	}
	regular_name, regular_weight := face_description(p, regular.id)
	semibold_name, semibold_weight := face_description(p, semibold.id)
	check(
		p,
		regular_name == "Segoe UI Variable Text" && regular_weight == 400,
		"400 face is %s weight %d, %d units per em, ascent %d, descent %d, line gap %d",
		regular_name,
		regular_weight,
		regular.units_per_em,
		regular.ascent,
		regular.descent,
		regular.line_gap,
	)
	check(
		p,
		semibold_name == "Segoe UI Variable Text" && semibold_weight == 600,
		"600 face is %s weight %d",
		semibold_name,
		semibold_weight,
	)
	check(p, regular.id != semibold.id, "the two weights get different face ids (%d, %d)", regular.id, semibold.id)
	check(p, again.id == regular.id, "looking 400 up again returns the same face id (%d)", again.id)
	for optical in ([]struct {
			size: f32,
			name: string,
		}{{12, "Segoe UI Variable Small"}, {28, "Segoe UI Variable Display"}}) {
		face, ok := p.raster.face(p.raster.data, .UI, 400, false, optical.size)
		name := face_family_name(p, face.id) if ok else "nothing"
		check(p, ok && name == optical.name, "%.0f DIP text uses %s", optical.size, name)
	}
	return
}

lay_out :: proc(p: ^Probe, line: ^Line) {
	codepoints: [dynamic]rune
	defer delete(codepoints)
	for r in line.sample {
		append(&codepoints, r)
	}
	glyphs := make([]u16, len(codepoints))
	defer delete(glyphs)
	advances := make([]i32, len(codepoints))
	defer delete(advances)
	mapped := p.raster.glyphs(p.raster.data, line.face.id, codepoints[:], glyphs)
	missing := 0
	for g in glyphs {
		if g == 0 {
			missing += 1
		}
	}
	check(p, mapped && missing == 0, "%s: %d codepoints map to glyphs, %d missing", line.name, len(codepoints), missing)

	measured := p.raster.advances(p.raster.data, line.face.id, glyphs, advances)
	metrics := make([]dwrite.GLYPH_METRICS, len(glyphs))
	defer delete(metrics)
	font_face := text.dwrite_font_face(p.dwrite, line.face.id)
	designed := win.SUCCEEDED(
		font_face->GetDesignGlyphMetrics(raw_data(glyphs), u32(len(glyphs)), raw_data(metrics), false),
	)
	mismatches := 0
	for m, i in metrics {
		if i32(m.advanceWidth) != advances[i] {
			mismatches += 1
		}
	}
	check(
		p,
		measured && designed && mismatches == 0,
		"%s: %d advances equal IDWriteFontFace::GetDesignGlyphMetrics (%d differ)",
		line.name,
		len(glyphs),
		mismatches,
	)

	pen: f32 = MARGIN
	failed := 0
	for g, i in glyphs {
		whole, subpixel := text.subpixel_split(pen)
		key := Glyph_Key {
			face     = line.face.id,
			glyph    = g,
			size     = line.size,
			subpixel = subpixel,
			mode     = line.mode,
		}
		if !place(p, key) {
			failed += 1
		}
		append(&line.pen, Placed{key = key, x = whole})
		pen += text.design_to_px(advances[i], line.face.units_per_em, line.size)
	}
	line.width = pen - MARGIN
	check(
		p,
		failed == 0,
		"%s: %d glyphs rasterized at %.0f px, %.3f px wide",
		line.name,
		len(glyphs),
		line.size,
		line.width,
	)
}

place :: proc(p: ^Probe, key: Glyph_Key) -> bool {
	if _, found := p.atlas.slots[key]; found {
		return true
	}
	if !p.raster.raster(p.raster.data, key.face, key.glyph, key.size, key.subpixel, key.mode, &p.bitmap) {
		return false
	}
	b := p.bitmap
	slot := Slot {
		width  = b.width,
		height = b.height,
		left   = b.left,
		top    = b.top,
		color  = b.color,
	}
	if !text.bitmap_empty(b) {
		a := &p.atlas
		if a.cursor_x + b.width > ATLAS_WIDTH {
			a.cursor_x = 0
			a.cursor_y += a.row_height + ATLAS_PADDING
			a.row_height = 0
		}
		slot.x, slot.y = a.cursor_x, a.cursor_y
		a.cursor_x += b.width + ATLAS_PADDING
		a.row_height = max(a.row_height, b.height)
		if a.cursor_y + a.row_height > a.height {
			a.height = a.cursor_y + a.row_height
			resize(&a.pixels, int(ATLAS_WIDTH * a.height * text.BITMAP_BYTES_PER_PIXEL))
		}
		for y in 0 ..< b.height {
			src := b.pixels[y * b.width * 4:][:b.width * 4]
			dst := a.pixels[((slot.y + y) * ATLAS_WIDTH + slot.x) * 4:][:b.width * 4]
			copy(dst, src)
		}
	}
	p.atlas.slots[key] = slot
	return true
}

check_modes :: proc(p: ^Probe, lines: []Line) {
	gray_uniform, lcd_fringed, emoji_colored := true, false, false
	gray_count, lcd_count, color_count := 0, 0, 0
	blank, ink, area := 0, 0, 0
	for key, slot in p.atlas.slots {
		darkest: u8
		for y in 0 ..< slot.height {
			for x in 0 ..< slot.width {
				px := p.atlas.pixels[((slot.y + y) * ATLAS_WIDTH + slot.x + x) * 4:][:4]
				darkest = max(darkest, px[0], px[1], px[2])
				if key.mode == .Grayscale && !slot.color {
					ink += int(px[0])
					area += 255
				}
				switch {
				case slot.color:
					if px[3] == 255 && max(px[0], px[1], px[2]) - min(px[0], px[1], px[2]) > 96 {
						emoji_colored = true
					}
				case key.mode == .Grayscale:
					if px[0] != px[1] || px[1] != px[2] || px[2] != px[3] {
						gray_uniform = false
					}
				case key.mode == .Lcd:
					if max(px[0], px[2]) - min(px[0], px[2]) > 32 {
						lcd_fringed = true
					}
				}
			}
		}
		if slot.width * slot.height > 0 && darkest < 128 do blank += 1
		switch {
		case slot.color:
			color_count += 1
		case key.mode == .Grayscale:
			gray_count += 1
		case:
			lcd_count += 1
		}
	}
	covered := f64(ink) / f64(max(area, 1))
	check(p, blank == 0 && covered > 0.2 && covered < 0.6, "every glyph has ink (%d blank) and it covers %.0f%% of the boxes", blank, covered * 100)
	check(
		p,
		gray_count > 0 && gray_uniform,
		"%d grayscale bitmaps carry one coverage value in all four channels",
		gray_count,
	)
	check(
		p,
		lcd_count > 0 && lcd_fringed,
		"%d cleartype bitmaps carry separate red, green and blue coverage",
		lcd_count,
	)
	check(
		p,
		color_count == 3 && emoji_colored,
		"%d emoji came out as color bitmaps with saturated opaque pixels",
		color_count,
	)
}

check_subpixel :: proc(p: ^Probe, face: text.Face) {
	glyph: [1]u16
	if !p.raster.glyphs(p.raster.data, face.id, {'l'}, glyph[:]) {
		check(p, false, "glyph for 'l' found")
		return
	}
	shots: [text.SUBPIXEL_STEPS][dynamic]u8
	lefts: [text.SUBPIXEL_STEPS]i32
	defer for &s in shots {
		delete(s)
	}
	for phase in 0 ..< text.SUBPIXEL_STEPS {
		p.raster.raster(p.raster.data, face.id, glyph[0], SIZE_PX, u8(phase), .Grayscale, &p.bitmap)
		append(&shots[phase], ..p.bitmap.pixels[:])
		lefts[phase] = p.bitmap.left
	}
	distinct_shots := 0
	for phase in 1 ..< text.SUBPIXEL_STEPS {
		same := len(shots[phase]) == len(shots[0]) && lefts[phase] == lefts[0]
		if same {
			for v, i in shots[phase] {
				if v != shots[0][i] {
					same = false
					break
				}
			}
		}
		if !same {
			distinct_shots += 1
		}
	}
	check(
		p,
		distinct_shots == text.SUBPIXEL_STEPS - 1,
		"'l' renders differently at each of the %d subpixel phases",
		text.SUBPIXEL_STEPS,
	)
}

check_adoption :: proc(p: ^Probe, face: text.Face) {
	font: ^dwrite.IFont
	if win.FAILED(p.dwrite.collection->GetFontFromFontFace(text.dwrite_font_face(p.dwrite, face.id), &font)) {
		check(p, false, "font found for the 400 face")
		return
	}
	defer text.dwrite_release(font)
	fresh: ^dwrite.IFontFace
	if win.FAILED(font->CreateFontFace(&fresh)) {
		check(p, false, "a fresh font face created for the 400 face")
		return
	}
	defer text.dwrite_release(fresh)
	adopted, ok := text.dwrite_face_adopt(p.dwrite, fresh)
	check(
		p,
		ok && adopted.id == face.id,
		"a font face DirectWrite hands out again for the same font maps to the same face id (%d)",
		adopted.id,
	)
}

face_description :: proc(p: ^Probe, id: text.Face_Id) -> (family: string, weight: int) {
	font: ^dwrite.IFont
	if win.FAILED(p.dwrite.collection->GetFontFromFontFace(text.dwrite_font_face(p.dwrite, id), &font)) {
		return "?", 0
	}
	defer text.dwrite_release(font)
	weight = int(font->GetWeight())
	family_object: ^dwrite.IFontFamily
	if win.FAILED(font->GetFontFamily(&family_object)) {
		return "?", weight
	}
	defer text.dwrite_release(family_object)
	names: ^dwrite.ILocalizedStrings
	if win.FAILED(family_object->GetFamilyNames(&names)) {
		return "?", weight
	}
	defer text.dwrite_release(names)
	index: u32
	exists: win.BOOL
	if win.FAILED(names->FindLocaleName("en-us", &index, &exists)) || !exists {
		index = 0
	}
	length: u32
	if win.FAILED(names->GetStringLength(index, &length)) {
		return "?", weight
	}
	buffer := make([]u16, length + 1, context.temp_allocator)
	if win.FAILED(names->GetString(index, raw_data(buffer), length + 1)) {
		return "?", weight
	}
	family = win.utf16_to_utf8(buffer[:length], context.temp_allocator) or_else "?"
	return
}

face_family_name :: proc(p: ^Probe, id: text.Face_Id) -> string {
	name, _ := face_description(p, id)
	return name
}

write_atlas :: proc(a: ^Atlas, path: string) -> bool {
	if a.height == 0 {
		return false
	}
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	return stbi.write_png(cpath, ATLAS_WIDTH, a.height, 4, raw_data(a.pixels), ATLAS_WIDTH * 4) != 0
}

write_preview :: proc(p: ^Probe, lines: []Line, path: string) -> bool {
	line_heights := make([]i32, len(lines), context.temp_allocator)
	baselines := make([]i32, len(lines), context.temp_allocator)
	panel_height: i32 = MARGIN
	width: i32 = ATLAS_WIDTH
	for line, i in lines {
		face := line.face
		ascent := i32(math.ceil(text.design_to_px(i32(face.ascent), face.units_per_em, line.size)))
		descent := i32(math.ceil(text.design_to_px(i32(face.descent), face.units_per_em, line.size)))
		baselines[i] = panel_height + ascent
		line_heights[i] = ascent + descent
		panel_height += ascent + descent + MARGIN / 2
		width = max(width, i32(math.ceil(line.width)) + 2 * MARGIN)
	}
	panel_height += MARGIN / 2
	height := panel_height * 2 + p.atlas.height + 2 * MARGIN
	canvas := Canvas {
		pixels = make([]u8, int(width * height * 4), context.temp_allocator),
		width  = width,
		height = height,
	}
	fill(&canvas, 0, panel_height, {250, 250, 250})
	fill(&canvas, panel_height, panel_height, {32, 32, 32})
	fill(&canvas, panel_height * 2, height - panel_height * 2, {0, 0, 0})
	for panel in 0 ..< 2 {
		ink: [3]f32 = {0, 0, 0} if panel == 0 else {255, 255, 255}
		for line, i in lines {
			baseline := baselines[i] + i32(panel) * panel_height
			for placed in line.pen {
				slot := p.atlas.slots[placed.key]
				draw_glyph(&canvas, &p.atlas, slot, i32(placed.x) + slot.left, baseline + slot.top, ink)
			}
		}
	}
	atlas_top := panel_height * 2 + MARGIN
	for y in 0 ..< p.atlas.height {
		for x in 0 ..< i32(ATLAS_WIDTH) {
			src := p.atlas.pixels[(y * ATLAS_WIDTH + x) * 4:][:3]
			dst := canvas.pixels[((atlas_top + y) * width + x) * 4:][:3]
			copy(dst, src)
		}
	}
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	return stbi.write_png(cpath, width, height, 4, raw_data(canvas.pixels), c.ptrdiff_t(width * 4)) != 0
}

fill :: proc(c: ^Canvas, top, rows: i32, rgb: [3]u8) {
	for y in top ..< top + rows {
		for x in 0 ..< c.width {
			px := c.pixels[(y * c.width + x) * 4:][:4]
			px[0], px[1], px[2], px[3] = rgb[0], rgb[1], rgb[2], 255
		}
	}
}

draw_glyph :: proc(c: ^Canvas, a: ^Atlas, slot: Slot, left, top: i32, ink: [3]f32) {
	for y in 0 ..< slot.height {
		for x in 0 ..< slot.width {
			cx, cy := left + x, top + y
			if cx < 0 || cy < 0 || cx >= c.width || cy >= c.height {
				continue
			}
			src := a.pixels[((slot.y + y) * ATLAS_WIDTH + slot.x + x) * 4:][:4]
			dst := c.pixels[(cy * c.width + cx) * 4:][:4]
			for channel in 0 ..< 3 {
				d := f32(dst[channel])
				s := f32(src[channel])
				value: f32
				if slot.color {
					value = s + d * (1 - f32(src[3]) / 255)
				} else {
					coverage := s / 255
					value = ink[channel] * coverage + d * (1 - coverage)
				}
				dst[channel] = u8(math.round(clamp(value, 0, 255)))
			}
		}
	}
}
