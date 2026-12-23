#+build linux
package text

import "core:log"
import "core:testing"

@(private = "file")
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
