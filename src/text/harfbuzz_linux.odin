package text

import "core:c"

foreign import harfbuzz "system:harfbuzz"

HB_DIRECTION_LTR :: 4

hb_face :: struct {}
hb_font :: struct {}
hb_buffer :: struct {}

hb_glyph_info :: struct {
	codepoint: u32, // a glyph id once shaped
	mask:      u32,
	cluster:   u32,
	_:         [2]u32,
}

hb_glyph_position :: struct {
	x_advance, y_advance: i32,
	x_offset, y_offset:   i32,
	_:                    u32,
}

hb_feature :: struct {
	tag, value: u32,
	start, end: c.uint,
}

@(default_calling_convention = "c")
foreign harfbuzz {
	hb_ft_face_create_referenced :: proc(ft: FT_Face) -> ^hb_face ---
	hb_face_destroy :: proc(face: ^hb_face) ---
	hb_font_create :: proc(face: ^hb_face) -> ^hb_font ---
	hb_font_destroy :: proc(font: ^hb_font) ---
	hb_font_set_var_coords_design :: proc(font: ^hb_font, coords: [^]f32, count: c.uint) ---
	hb_buffer_create :: proc() -> ^hb_buffer ---
	hb_buffer_destroy :: proc(buffer: ^hb_buffer) ---
	hb_buffer_clear_contents :: proc(buffer: ^hb_buffer) ---
	hb_buffer_add_utf8 :: proc(buffer: ^hb_buffer, text: [^]u8, length: c.int, offset: c.uint, count: c.int) ---
	hb_buffer_set_direction :: proc(buffer: ^hb_buffer, direction: c.int) ---
	hb_buffer_guess_segment_properties :: proc(buffer: ^hb_buffer) ---
	hb_buffer_get_glyph_infos :: proc(buffer: ^hb_buffer, count: ^c.uint) -> [^]hb_glyph_info ---
	hb_buffer_get_glyph_positions :: proc(buffer: ^hb_buffer, count: ^c.uint) -> [^]hb_glyph_position ---
	hb_shape :: proc(font: ^hb_font, buffer: ^hb_buffer, features: [^]hb_feature, count: c.uint) ---
}
