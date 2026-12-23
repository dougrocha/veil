#+build linux
package text


import "core:mem"
import "core:strings"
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

// Right-to-left and unknown text is drawn left to right, but every byte must still have its place.
@(test)
any_text_gives_every_byte_a_place_and_frees_it_all :: proc(t: ^testing.T) {
	if !installed("Inter") do return
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		b: Bench
		bench_init(&b)
		defer system_destroy(&b.sys)
		long := strings.repeat("word ", LINUX_PIECE / 4)
		defer delete(long)
		corpus := [?]string {
			"",
			"\n",
			"abc שלום def بِسْمِ 12",
			"\u200F\u202Eabc\u202C",
			"👨‍👩‍👧 🇯🇵🇺🇸 e\u0301 \u0301 a\u200Bb\u00ADc 東京 नमस्ते",
			"bad \xff\xfe\x00\x01 utf8 \xe2\x82",
			"Мир->a!=b\u2028x\vy\u0085z",
			long,
		}
		for str in corpus {
			l, ok := layout_make(&b.sys, str, {style = {size_dip = SIZE}})
			defer layout_destroy(&l)
			testing.expectf(t, ok, "%q", str)
			byte := 0
			x: f32
			for c in l.clusters {
				testing.expectf(
					t,
					c.bytes[0] == byte && c.bytes[1] > byte,
					"%q: a cluster at %v, not %v",
					str,
					c.bytes,
					byte,
				)
				byte = c.bytes[1]
				if byte > 0 && c.bytes[0] == l.lines[c.line].bytes[0] do x = 0
				testing.expectf(
					t,
					c.x0 >= x - 0.001 && c.x1 >= c.x0,
					"%q: cluster %v goes back to %v",
					str,
					c.bytes,
					c.x0,
				)
				x = c.x1
			}
			testing.expect_value(t, byte, len(str))
			testing.expect(t, len(l.lines) > 0)
		}
	}
	testing.expectf(t, len(track.allocation_map) == 0, "%v allocations left", len(track.allocation_map))
}

@(test)
a_line_past_32k_codepoints_keeps_its_script :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b, "Noto Sans Devanagari") do return
	defer system_destroy(&b.sys)
	// The vowel sign is drawn before its consonant only when the run is known to be Devanagari.
	word := shape(&b, "कि ")
	long := strings.repeat("कि ", 11_000, context.temp_allocator)
	l := shape(&b, long)
	testing.expect_value(t, len(l.glyphs), 11_000 * len(word.glyphs))
	for i in 0 ..< len(word.glyphs) {
		testing.expect_value(t, l.glyphs[i].id, word.glyphs[i].id)
		testing.expect_value(t, l.glyphs[len(l.glyphs) - len(word.glyphs) + i].id, word.glyphs[i].id)
	}
}

@(test)
spaces_of_every_width_hang_off_the_end_of_a_line :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer system_destroy(&b.sys)
	testing.expect_value(t, width(&b, "a \t\u00A0\u2007\u202F\u3000"), width(&b, "a"))
}
