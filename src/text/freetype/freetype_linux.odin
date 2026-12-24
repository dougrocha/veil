package freetype

import "core:c"

// TODO: this, harfbuzz and fontconfig were split out on Windows, never linked or run. Run `just check` on Linux.
foreign import freetype "system:freetype"

LOAD_NO_SCALE :: 1 << 0
LOAD_RENDER :: 1 << 2
LOAD_NO_BITMAP :: 1 << 3
LOAD_TARGET_LIGHT :: 1 << 16

Library :: distinct rawptr
Pos :: c.long
Fixed :: c.long

Vector :: struct {
	x, y: Pos,
}

Generic :: struct {
	data, finalizer: rawptr,
}

// FreeType allocates the records behind Face and the glyph slot, so only their leading fields are here.
Face :: ^FaceRec

FaceRec :: struct {
	num_faces, face_index, face_flags:       c.long,
	style_flags, num_glyphs:                 c.long,
	family_name, style_name:                 cstring,
	num_fixed_sizes:                         c.int,
	available_sizes:                         rawptr,
	num_charmaps:                            c.int,
	charmaps:                                rawptr,
	generic:                                 Generic,
	bbox:                                    [4]Pos,
	units_per_EM:                            u16,
	ascender, descender, height:             i16,
	max_advance_width, max_advance_height:   i16,
	underline_position, underline_thickness: i16,
	glyph:                                   ^GlyphSlotRec,
}

GlyphSlotRec :: struct {
	library:                              Library,
	face:                                 Face,
	next:                                 rawptr,
	glyph_index:                          c.uint,
	generic:                              Generic,
	metrics:                              Glyph_Metrics,
	linearHoriAdvance, linearVertAdvance: Fixed,
	advance:                              Vector,
	format:                               c.int,
	bitmap:                               Bitmap,
	bitmap_left, bitmap_top:              c.int,
}

Glyph_Metrics :: struct {
	width, height:                           Pos,
	horiBearingX, horiBearingY, horiAdvance: Pos,
	vertBearingX, vertBearingY, vertAdvance: Pos,
}

Bitmap :: struct {
	rows, width:              c.uint,
	pitch:                    c.int,
	buffer:                   [^]u8,
	num_grays:                c.ushort,
	pixel_mode, palette_mode: u8,
	palette:                  rawptr,
}

Var_Axis :: struct {
	name:                  cstring,
	minimum, def, maximum: Fixed,
	tag:                   c.ulong,
	strid:                 c.uint,
}

MM_Var :: struct {
	num_axis, num_designs, num_namedstyles: c.uint,
	axis:                                   [^]Var_Axis,
	namedstyle:                             rawptr,
}

@(default_calling_convention = "c", link_prefix = "FT_")
foreign freetype {
	Init_FreeType :: proc(library: ^Library) -> c.int ---
	Done_FreeType :: proc(library: Library) -> c.int ---
	New_Face :: proc(library: Library, path: cstring, index: c.long, face: ^Face) -> c.int ---
	Done_Face :: proc(face: Face) -> c.int ---
	Set_Char_Size :: proc(face: Face, width, height: c.long, x_dpi, y_dpi: c.uint) -> c.int ---
	Set_Transform :: proc(face: Face, mtx: rawptr, delta: ^Vector) ---
	Get_Char_Index :: proc(face: Face, codepoint: c.ulong) -> c.uint ---
	Load_Glyph :: proc(face: Face, glyph: c.uint, flags: i32) -> c.int ---
	Get_Advance :: proc(face: Face, glyph: c.uint, flags: i32, advance: ^Fixed) -> c.int ---
	Get_MM_Var :: proc(face: Face, master: ^^MM_Var) -> c.int ---
	Done_MM_Var :: proc(library: Library, master: ^MM_Var) -> c.int ---
	Get_Var_Design_Coordinates :: proc(face: Face, count: c.uint, coords: [^]Fixed) -> c.int ---
	Set_Var_Design_Coordinates :: proc(face: Face, count: c.uint, coords: [^]Fixed) -> c.int ---
}
