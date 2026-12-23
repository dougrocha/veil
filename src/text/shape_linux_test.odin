#+build linux
package text


import "core:testing"

@(private = "file")
SIZE :: 20

@(private = "file")
Bench :: struct {
	sys:    System,
	raster: ^Freetype_Rasterizer,
}

@(private = "file")
bench_init :: proc(b: ^Bench, family := "Inter", loc := #caller_location) -> bool {
	installed(family, loc) or_return
	ok: bool
	b.raster, _, ok = linux_system_init(&b.sys, .Grayscale, {}, family)
	assert(ok, "Linux text system", loc)
	return true
}

@(private = "file")
shape :: proc(b: ^Bench, str: string, p := Params{}, spans: []Span = nil) -> Layout {
	p := p
	if p.style.size_dip == 0 do p.style.size_dip = SIZE
	l, ok := layout_make(&b.sys, str, p, spans, context.temp_allocator)
	assert(ok, "shape")
	return l
}

@(private = "file")
width :: proc(b: ^Bench, str: string, p := Params{}, spans: []Span = nil) -> f32 {
	return shape(b, str, p, spans).size.x
}

// A variable font and a face inside a collection must both measure as the rasterizer draws them.
@(test)
glyphs_and_advances_are_the_rasterizers_own :: proc(t: ^testing.T) {
	for family in ([?]string{"Inter", "Inter Variable"}) {
		b: Bench
		if !bench_init(&b, family) do continue
		defer system_destroy(&b.sys)
		r := b.sys.raster
		for weight in ([?]u16{400, 600}) {
			face, _ := r.face(r.data, .UI, weight, false, SIZE)
			want: [1]u16
			units: [1]i32
			r.glyphs(r.data, face.id, {'m'}, want[:])
			r.advances(r.data, face.id, want[:], units[:])
			l := shape(&b, "m", {style = {weight = weight}})
			testing.expectf(
				t,
				l.glyphs[0].id == want[0],
				"%s %v: glyph %v, not %v",
				family,
				weight,
				l.glyphs[0].id,
				want[0],
			)
			px := design_to_px(units[0], face.units_per_em, SIZE)
			testing.expectf(t, abs(l.size.x - px) < 0.001, "%s %v: %v px wide, not %v", family, weight, l.size.x, px)
		}
	}
}

@(test)
fonts_features_are_applied :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer system_destroy(&b.sys)
	testing.expect(t, width(&b, "To") < width(&b, "T") + width(&b, "o"), "To is kerned")
	plain, clock := shape(&b, "a:b"), shape(&b, "14:07")
	testing.expect(t, clock.glyphs[2].id != plain.glyphs[1].id, "the colon between digits is the raised one")
}

@(test)
a_ligature_still_has_a_caret_stop_in_the_middle :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer system_destroy(&b.sys)
	l := shape(&b, "->x")
	testing.expect_value(t, len(l.glyphs), 2) // the arrow is one glyph
	testing.expect_value(t, len(l.clusters), 3)
	testing.expect_value(t, caret(&l, 1).x, l.glyphs[1].pos.x / 2)
}
