#+build linux
package text

import "core:c"
import "core:log"
import "core:mem"
import "core:os"
import "core:testing"

installed :: proc(family: string, loc := #caller_location) -> bool {
	match := fontconfig_match({family}, 400, false)
	defer FcPatternDestroy(match)
	found: cstring
	FcPatternGetString(match, "family", 0, &found)
	if string(found) == family do return true
	log.warnf("SKIPPED %s: no %s font", loc.procedure, family, location = loc)
	return false
}

@(test)
capital_i_has_the_outlines_size_bearing_and_coverage :: proc(t: ^testing.T) {
	if !installed("Inter") do return
	d, ok := freetype_create("No Such Family")
	if !testing.expect(t, ok) do return
	r := freetype_rasterizer(d)
	defer r.destroy(r.data)
	face, found := r.face(r.data, .UI, 400, false, 20)
	if !testing.expect(t, found) do return
	ft := d.faces[face.id - 1].ft
	testing.expect_value(t, string(ft.family_name), "Inter")
	glyph: [1]u16
	r.glyphs(r.data, face.id, {'I'}, glyph[:])

	// The stem as the font draws it, scaled to 20 px.
	FT_Load_Glyph(ft, u32(glyph[0]), FT_LOAD_NO_SCALE)
	scale := 20 / f32(face.units_per_em)
	outline := ft.glyph.metrics
	stem, cap := f32(outline.width) * scale, f32(outline.height) * scale
	centre := f32(outline.horiBearingX) * scale + stem / 2

	bitmap: Bitmap
	defer bitmap_destroy(&bitmap)
	for subpixel in u8(0) ..< SUBPIXEL_STEPS {
		testing.expect(t, r.raster(r.data, face.id, glyph[0], 20, subpixel, .Grayscale, &bitmap))
		testing.expect(t, abs(f32(bitmap.height) - cap) < 1, "as tall as the capital")
		testing.expect_value(t, bitmap.top, -bitmap.height)
		area, moment: f32
		row := int(bitmap.height / 2 * bitmap.width)
		for x in 0 ..< int(bitmap.width) {
			pixel := (^[4]u8)(&bitmap.pixels[(row + x) * BITMAP_BYTES_PER_PIXEL])^
			testing.expect_value(t, pixel, [4]u8{0 ..< 4 = pixel[0]})
			coverage := f32(pixel[0]) / 255
			area += coverage
			moment += coverage * (f32(bitmap.left) + f32(x) + 0.5)
		}
		testing.expectf(t, abs(area - stem) < 0.05, "%v px of ink for a %v px stem", area, stem)
		at := centre + subpixel_offset(subpixel)
		testing.expectf(t, abs(moment / area - at) < 0.05, "step %v: centre %v, not %v", subpixel, moment / area, at)
	}
}

@(test)
advances_are_freetypes_own_in_static_and_variable_fonts :: proc(t: ^testing.T) {
	for family in ([?]string{"Inter", "Inter Variable"}) {
		if !installed(family) do continue
		d, ok := freetype_create(family)
		if !testing.expect(t, ok) do return
		r := freetype_rasterizer(d)
		defer r.destroy(r.data)
		lighter: i32
		for weight in ([?]u16{400, 600}) {
			face, found := r.face(r.data, .UI, weight, false, 14)
			if !testing.expect(t, found) do return
			again, _ := r.face(r.data, .UI, weight, false, 20)
			testing.expect_value(t, again.id, face.id)
			ft := d.faces[face.id - 1].ft
			testing.expect_value(t, string(ft.family_name), family)

			sample := [?]rune{'H', 'a', 'm', 'b', 'u', 'r', 'g'}
			glyphs: [len(sample)]u16
			advances: [len(sample)]i32
			testing.expect(t, r.glyphs(r.data, face.id, sample[:], glyphs[:]))
			testing.expect(t, r.advances(r.data, face.id, glyphs[:], advances[:]))
			total: i32
			for glyph, i in glyphs {
				FT_Load_Glyph(ft, u32(glyph), FT_LOAD_NO_SCALE)
				testing.expect_value(t, advances[i], i32(ft.glyph.advance.x))
				total += advances[i]
			}
			testing.expectf(t, total > lighter, "%s %v: %v units, lighter %v", family, weight, total, lighter)
			lighter = total
		}
	}
}

// Fontconfig's answer when it picks a variable font as a whole, built here so no user setting matters.
@(test)
a_variable_match_draws_at_its_variations :: proc(t: ^testing.T) {
	if !installed("Inter Variable") do return
	found := fontconfig_match({"Inter Variable"}, 400, false)
	defer FcPatternDestroy(found)
	file: cstring
	FcPatternGetString(found, "file", 0, &file)
	library: FT_Library
	if !testing.expect_value(t, FT_Init_FreeType(&library), 0) do return
	defer FT_Done_FreeType(library)

	widths: [2]FT_Fixed
	for variations, i in ([2]cstring{"", "junk,slnt=x,wght=600,opsz=12"}) {
		match := FcPatternCreate()
		defer FcPatternDestroy(match)
		FcPatternAddString(match, "file", file)
		FcPatternAddInteger(match, "index", 0)
		if variations != "" do FcPatternAddString(match, "fontvariations", variations)
		ft, ok := freetype_open(library, match)
		if !testing.expect(t, ok) do return
		FT_Get_Advance(ft, FT_Get_Char_Index(ft, 'm'), FT_LOAD_NO_SCALE, &widths[i])
	}
	testing.expectf(t, widths[1] > widths[0], "semibold m is %v units, regular %v", widths[1], widths[0])
}

@(test)
a_face_keeps_its_file_path_past_a_short_lived_allocator :: proc(t: ^testing.T) {
	if !installed("Inter") do return
	d, ok := freetype_create()
	if !testing.expect(t, ok) do return
	defer freetype_destroy(d)
	r := freetype_rasterizer(d)
	buffer: [4096]u8
	arena: mem.Arena
	mem.arena_init(&arena, buffer[:])
	{
		context.allocator = mem.arena_allocator(&arena)
		_, found := r.face(r.data, .UI, 400, false, 14)
		testing.expect(t, found)
	}
	// The arena's memory goes to something else.
	mem.zero_slice(buffer[:])
	testing.expectf(t, os.exists(d.faces[0].path), "the face's file is %q", d.faces[0].path)
}

// The ink of one row, and where it is centred in pixels right of the pen.
row_ink :: proc(bitmap: Bitmap, row: int) -> (area, centre: f32) {
	for x in 0 ..< int(bitmap.width) {
		coverage := f32(bitmap.pixels[(row * int(bitmap.width) + x) * BITMAP_BYTES_PER_PIXEL]) / 255
		area += coverage
		centre += coverage * (f32(bitmap.left) + f32(x) + 0.5)
	}
	return area, centre / area
}

// Fontconfig's answer for a font with no italic or bold of its own, built here so no user setting matters.
@(test)
a_match_with_a_matrix_or_embolden_draws_slanted_or_bold :: proc(t: ^testing.T) {
	if !installed("Inter") do return
	found := fontconfig_match({"Inter"}, 400, false)
	defer FcPatternDestroy(found)
	file: cstring
	index: c.int
	FcPatternGetString(found, "file", 0, &file)
	FcPatternGetInteger(found, "index", 0, &index)
	d, ok := freetype_create()
	if !testing.expect(t, ok) do return
	r := freetype_rasterizer(d)
	defer r.destroy(r.data)

	slant := FcMatrix{1, 0.2, 0, 1}
	faces: [3]Face // plain, italic, bold
	for &face, i in faces {
		match := FcPatternCreate()
		defer FcPatternDestroy(match)
		FcPatternAddString(match, "file", file)
		FcPatternAddInteger(match, "index", index)
		if i == 1 do FcPatternAddMatrix(match, "matrix", &slant)
		if i == 2 do FcPatternAddBool(match, "embolden", true)
		face, ok = freetype_add(d, match)
		if !testing.expect(t, ok) do return
	}
	glyph: [1]u16
	r.glyphs(r.data, faces[0].id, {'I'}, glyph[:])
	advances: [3]i32
	for face, i in faces do testing.expect(t, r.advances(r.data, face.id, glyph[:], advances[i:][:1]))
	testing.expect_value(t, advances, [3]i32{0 ..< 3 = advances[0]})

	ft := d.faces[faces[0].id - 1].ft
	FT_Load_Glyph(ft, u32(glyph[0]), FT_LOAD_NO_SCALE)
	scale := 20 / f32(faces[0].units_per_em)
	stem := f32(ft.glyph.metrics.width) * scale
	centre := f32(ft.glyph.metrics.horiBearingX) * scale + stem / 2
	grow := f32(20) / 24

	bitmaps: [3]Bitmap
	defer for &b in bitmaps do bitmap_destroy(&b)
	for subpixel in u8(0) ..< SUBPIXEL_STEPS {
		for &bitmap, i in bitmaps {
			testing.expect(t, r.raster(r.data, faces[i].id, glyph[0], 20, subpixel, .Grayscale, &bitmap))
		}
		plain, italic, bold := bitmaps[0], bitmaps[1], bitmaps[2]
		at := centre + subpixel_offset(subpixel)
		// Every row keeps the stem's ink, moved right by a fifth of its height above the baseline.
		testing.expect_value(t, italic.top, plain.top)
		testing.expect_value(t, italic.height, plain.height)
		for row in 0 ..< int(italic.height) {
			area, mid := row_ink(italic, row)
			want := at + 0.2 * (f32(-italic.top) - f32(row) - 0.5)
			testing.expectf(t, abs(area - stem) < 0.05, "italic row %v: %v px of ink, not %v", row, area, stem)
			testing.expectf(t, abs(mid - want) < 0.05, "step %v row %v: %v, not %v", subpixel, row, mid, want)
		}
		// Bold grows right and up, and still stands on the baseline.
		testing.expect(t, bold.height > plain.height, "bold is taller")
		testing.expect_value(t, bold.top, -bold.height)
		area, mid := row_ink(bold, int(bold.height) / 2)
		testing.expectf(t, abs(area - stem - grow) < 0.05, "bold: %v px of ink, not %v", area, stem + grow)
		testing.expectf(t, abs(mid - at - grow / 2) < 0.05, "bold step %v: centre %v", subpixel, mid)
	}
}
