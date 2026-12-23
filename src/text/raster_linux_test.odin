#+build linux
package text

import "core:log"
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

// Fontconfig's answer when it picks a variable font as a whole, built here so no user setting matters.
whole_variable_match :: proc(variations: cstring) -> ^FcPattern {
	found := fontconfig_match({"Inter Variable"}, 400, false)
	defer FcPatternDestroy(found)
	file: cstring
	FcPatternGetString(found, "file", 0, &file)
	match := FcPatternCreate()
	FcPatternAddString(match, "file", file)
	FcPatternAddInteger(match, "index", 0)
	if variations != "" do FcPatternAddString(match, "fontvariations", variations)
	return match
}

@(test)
a_variable_match_draws_at_its_variations :: proc(t: ^testing.T) {
	if !installed("Inter Variable") do return
	library: FT_Library
	if !testing.expect_value(t, FT_Init_FreeType(&library), 0) do return
	defer FT_Done_FreeType(library)

	widths: [2]FT_Fixed
	for variations, i in ([2]cstring{"", "junk,slnt=x,wght=600,opsz=12"}) {
		match := whole_variable_match(variations)
		defer FcPatternDestroy(match)
		ft, ok := freetype_open(library, match)
		if !testing.expect(t, ok) do return
		FT_Get_Advance(ft, FT_Get_Char_Index(ft, 'm'), FT_LOAD_NO_SCALE, &widths[i])
	}
	testing.expectf(t, widths[1] > widths[0], "semibold m is %v units, regular %v", widths[1], widths[0])
}
