package harfbuzz

import "core:c"

import "../freetype"

foreign import harfbuzz "system:harfbuzz"

DIRECTION_LTR :: 4

face :: struct {}
font :: struct {}
buffer :: struct {}

glyph_info :: struct {
	codepoint: u32, // a glyph id once shaped
	mask:      u32,
	cluster:   u32,
	_:         [2]u32,
}

glyph_position :: struct {
	x_advance, y_advance: i32,
	x_offset, y_offset:   i32,
	_:                    u32,
}

feature :: struct {
	tag, value: u32,
	start, end: c.uint,
}

@(default_calling_convention = "c", link_prefix = "hb_")
foreign harfbuzz {
	ft_face_create_referenced :: proc(ft: freetype.Face) -> ^face ---
	face_destroy :: proc(face: ^face) ---
	font_create :: proc(face: ^face) -> ^font ---
	font_destroy :: proc(font: ^font) ---
	font_set_var_coords_design :: proc(font: ^font, coords: [^]f32, count: c.uint) ---
	buffer_create :: proc() -> ^buffer ---
	buffer_destroy :: proc(buffer: ^buffer) ---
	buffer_clear_contents :: proc(buffer: ^buffer) ---
	buffer_add_utf8 :: proc(buffer: ^buffer, text: [^]u8, length: c.int, offset: c.uint, count: c.int) ---
	buffer_set_direction :: proc(buffer: ^buffer, direction: c.int) ---
	buffer_guess_segment_properties :: proc(buffer: ^buffer) ---
	buffer_get_glyph_infos :: proc(buffer: ^buffer, count: ^c.uint) -> [^]glyph_info ---
	buffer_get_glyph_positions :: proc(buffer: ^buffer, count: ^c.uint) -> [^]glyph_position ---
	shape :: proc(font: ^font, buffer: ^buffer, features: [^]feature, count: c.uint) ---
}
