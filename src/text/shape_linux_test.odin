#+build linux
package text

import "core:mem"
import "core:strings"
import "core:testing"

import "fontconfig"
import "freetype"

@(private = "file")
SIZE :: 20

@(private = "file")
Bench :: struct {
	sys: System,
}

@(private = "file")
bench_init :: proc(b: ^Bench, family := "Inter", loc := #caller_location) -> bool {
	installed(family, loc) or_return
	assert(linux_system_init(&b.sys, .Grayscale, {}, family), "Linux text system", loc)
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

@(test)
glyphs_and_advances_are_the_rasterizers_own :: proc(t: ^testing.T) {
	for family in ([?]string{"Inter", "Inter Variable"}) {
		b: Bench
		if !bench_init(&b, family) do continue
		defer system_destroy(&b.sys)
		r := b.sys.raster
		lighter: i32
		for weight in ([?]u16{400, 600}) {
			face, _ := r.face(r.data, .UI, weight, false, SIZE)
			again, _ := r.face(r.data, .UI, weight, false, 14)
			testing.expect_value(t, again.id, face.id)
			want: [1]u16
			units: [1]i32
			r.glyphs(r.data, face.id, {'m'}, want[:])
			r.advances(r.data, face.id, want[:], units[:])
			testing.expectf(t, units[0] > lighter, "%s %v: %v units, lighter %v", family, weight, units[0], lighter)
			lighter = units[0]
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

// A variable font matched as a whole comes with its place on the axes, which HarfBuzz has to be told too.
@(test)
a_variable_match_is_shaped_at_its_variations :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b, "Inter Variable") do return
	defer system_destroy(&b.sys)
	r := (^Freetype_Rasterizer)(b.sys.raster.data)
	match := whole_variable_match("wght=600")
	defer fontconfig.PatternDestroy(match)
	ft, ok := freetype_open(r.library, match)
	if !testing.expect(t, ok) do return
	id := Face_Id(len(r.faces) + 1)
	append(&r.faces, Freetype_Face{ft, {id = id, units_per_em = ft.units_per_EM}})
	r.lookups[{.UI, 600, false}] = id
	units: freetype.Fixed
	freetype.Get_Advance(ft, freetype.Get_Char_Index(ft, 'm'), freetype.LOAD_NO_SCALE, &units)
	l := shape(&b, "m", {style = {weight = 600}})
	px := design_to_px(i32(units), ft.units_per_EM, SIZE)
	testing.expectf(t, abs(l.size.x - px) < 0.001, "%v px wide, not %v", l.size.x, px)
}

@(test)
a_ligature_still_has_a_caret_stop_in_the_middle :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer system_destroy(&b.sys)
	testing.expect(t, width(&b, "To") < width(&b, "T") + width(&b, "o"), "To is kerned")
	l := shape(&b, "->x")
	testing.expect_value(t, len(l.glyphs), 2)
	testing.expect_value(t, len(l.clusters), 3)
	testing.expect_value(t, caret(&l, 1).x, l.glyphs[1].pos.x / 2)
}

@(test)
a_hyphen_between_letters_is_a_word_stop_in_any_script :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer system_destroy(&b.sys)
	for str in ([?]string{"foo-bar", "café-bar", "Мир-да", "日本-東京"}) {
		l := shape(&b, str)
		after := strings.index_byte(str, '-') + 1
		testing.expectf(t, boundary(&l, 0, .Word, true) == after, "%q: no word stop at %v", str, after)
	}
	l := shape(&b, "12-34")
	testing.expect_value(t, boundary(&l, 0, .Word, true), len("12-34"))
}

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
		long := strings.repeat("word ", 4096)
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
			l, ok := layout_make(&b.sys, str, {style = {size_dip = SIZE}}, {{start = 1, end = 9, weight = 700}})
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
span_weights_and_colours :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer system_destroy(&b.sys)
	spans := []Span{{start = 2, end = 4, weight = 700, color = 1}}
	mixed := shape(&b, "mmmm", {}, spans)
	testing.expect(t, mixed.size.x > width(&b, "mmmm"), "the bold span is wider")
	testing.expect(t, mixed.glyphs[0].color == 0 && mixed.glyphs[2].color == 1)
	testing.expect(t, mixed.glyphs[0].face != mixed.glyphs[2].face)

	coloured := shape(&b, "To", {}, {{start = 1, end = 2, color = 1}})
	testing.expect_value(t, coloured.size.x, width(&b, "To"))
	testing.expect_value(t, coloured.glyphs[1].color, 1)
}

@(test)
a_bold_span_raises_the_line_as_bold_text_does :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b, "DejaVu Serif") do return
	defer system_destroy(&b.sys)
	bold := shape(&b, "A", {style = {weight = 700}}).size.y
	testing.expect(t, bold > shape(&b, "A").size.y)
	for str in ([?]string{"A", "\t"}) {
		testing.expect_value(t, shape(&b, str, {}, {{start = 0, end = 1, weight = 700}}).size.y, bold)
	}
}

@(test)
tabular_figures_are_all_one_width :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer system_destroy(&b.sys)
	tabular := Params {
		style = {tabular = true},
	}
	testing.expect(t, width(&b, "111") < width(&b, "000"))
	testing.expect_value(t, width(&b, "111", tabular), width(&b, "000", tabular))
}

@(test)
a_tab_reaches_the_next_stop :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer system_destroy(&b.sys)
	l := shape(&b, "a\tb\t")
	testing.expect_value(t, caret(&l, 2).x, 4 * SIZE)
	testing.expect_value(t, l.clusters[3].x1, 8 * SIZE)
	testing.expect_value(t, len(l.glyphs), 2)
}
