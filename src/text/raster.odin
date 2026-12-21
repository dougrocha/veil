package text

import "core:math"

Face_Id :: distinct u32

NO_FACE :: Face_Id(0)

Family :: enum u8 {
	UI,
	Icon,
}

Raster_Mode :: enum u8 {
	Grayscale,
	Lcd,
}

SUBPIXEL_STEPS :: 4

BITMAP_BYTES_PER_PIXEL :: 4

Face :: struct {
	id:                  Face_Id,
	units_per_em:        u16,
	ascent:              i16,
	descent:             i16,
	line_gap:            i16,
	cap_height:          i16,
	x_height:            i16,
	underline_position:  i16,
	underline_thickness: i16,
	color:               bool,
	icon:                bool,
}

Bitmap :: struct {
	pixels:        [dynamic]u8,
	width, height: i32,
	left, top:     i32,
	color:         bool,
	icon:          bool,
}

Gamma :: struct {
	gamma:                       f32,
	enhanced_contrast:           f32,
	grayscale_enhanced_contrast: f32,
	cleartype_level:             f32,
	bgr:                         bool,
	cleartype:                   bool,
}

Rasterizer :: struct {
	data:     rawptr,
	face:     proc(data: rawptr, family: Family, weight: u16, italic: bool, size_dip: f32) -> (Face, bool),
	glyphs:   proc(data: rawptr, face: Face_Id, codepoints: []rune, out: []u16) -> bool,
	advances: proc(data: rawptr, face: Face_Id, glyphs: []u16, out: []i32) -> bool,
	raster:   proc(
		data: rawptr,
		face: Face_Id,
		glyph: u16,
		size_px: f32,
		subpixel: u8,
		mode: Raster_Mode,
		out: ^Bitmap,
	) -> bool,
	gamma:    proc(data: rawptr, monitor: rawptr) -> Gamma,
	destroy:  proc(data: rawptr),
}

bitmap_destroy :: proc(b: ^Bitmap) {
	delete(b.pixels)
	b^ = {}
}

bitmap_empty :: proc(b: Bitmap) -> bool {
	return b.width <= 0 || b.height <= 0
}

subpixel_offset :: proc(subpixel: u8) -> f32 {
	return f32(subpixel % SUBPIXEL_STEPS) / SUBPIXEL_STEPS
}

subpixel_split :: proc(x: f32) -> (whole: f32, subpixel: u8) {
	whole = math.floor(x)
	steps := int(math.round((x - whole) * SUBPIXEL_STEPS))
	if steps >= SUBPIXEL_STEPS {
		whole += 1
		steps = 0
	}
	return whole, u8(steps)
}

design_to_px :: proc(units: i32, units_per_em: u16, size_px: f32) -> f32 {
	return f32(units) * size_px / f32(units_per_em)
}
