package text

import "core:c"

foreign import freetype "system:freetype"

FT_LOAD_NO_SCALE :: 1 << 0
FT_LOAD_NO_BITMAP :: 1 << 3
FT_LOAD_TARGET_LIGHT :: 1 << 16
FT_RENDER_MODE_LIGHT :: 1

FT_Library :: distinct rawptr
FT_Pos :: c.long
FT_Fixed :: c.long

FT_Vector :: struct {
	x, y: FT_Pos,
}

FT_Matrix :: struct {
	xx, xy, yx, yy: FT_Fixed,
}

FT_Generic :: struct {
	data, finalizer: rawptr,
}

// FreeType allocates the records behind FT_Face and the glyph slot, so only their leading fields are here.
FT_Face :: ^FT_FaceRec

FT_FaceRec :: struct {
	num_faces, face_index, face_flags:       c.long,
	style_flags, num_glyphs:                 c.long,
	family_name, style_name:                 cstring,
	num_fixed_sizes:                         c.int,
	available_sizes:                         rawptr,
	num_charmaps:                            c.int,
	charmaps:                                rawptr,
	generic:                                 FT_Generic,
	bbox:                                    [4]FT_Pos,
	units_per_EM:                            u16,
	ascender, descender, height:             i16,
	max_advance_width, max_advance_height:   i16,
	underline_position, underline_thickness: i16,
	glyph:                                   ^FT_GlyphSlotRec,
}

FT_GlyphSlotRec :: struct {
	library:                              FT_Library,
	face:                                 FT_Face,
	next:                                 rawptr,
	glyph_index:                          c.uint,
	generic:                              FT_Generic,
	metrics:                              FT_Glyph_Metrics,
	linearHoriAdvance, linearVertAdvance: FT_Fixed,
	advance:                              FT_Vector,
	format:                               c.int,
	bitmap:                               FT_Bitmap,
	bitmap_left, bitmap_top:              c.int,
}

FT_Glyph_Metrics :: struct {
	width, height:                           FT_Pos,
	horiBearingX, horiBearingY, horiAdvance: FT_Pos,
	vertBearingX, vertBearingY, vertAdvance: FT_Pos,
}

FT_Bitmap :: struct {
	rows, width:              c.uint,
	pitch:                    c.int,
	buffer:                   [^]u8,
	num_grays:                c.ushort,
	pixel_mode, palette_mode: u8,
	palette:                  rawptr,
}

FT_Var_Axis :: struct {
	name:                  cstring,
	minimum, def, maximum: FT_Fixed,
	tag:                   c.ulong,
	strid:                 c.uint,
}

FT_MM_Var :: struct {
	num_axis, num_designs, num_namedstyles: c.uint,
	axis:                                   [^]FT_Var_Axis,
	namedstyle:                             rawptr,
}

@(default_calling_convention = "c")
foreign freetype {
	FT_Init_FreeType :: proc(library: ^FT_Library) -> c.int ---
	FT_Done_FreeType :: proc(library: FT_Library) -> c.int ---
	FT_New_Face :: proc(library: FT_Library, path: cstring, index: c.long, face: ^FT_Face) -> c.int ---
	FT_Done_Face :: proc(face: FT_Face) -> c.int ---
	FT_Set_Char_Size :: proc(face: FT_Face, width, height: c.long, x_dpi, y_dpi: c.uint) -> c.int ---
	FT_Set_Transform :: proc(face: FT_Face, mtx: ^FT_Matrix, delta: ^FT_Vector) ---
	FT_Render_Glyph :: proc(slot: ^FT_GlyphSlotRec, mode: c.int) -> c.int ---
	FT_GlyphSlot_Embolden :: proc(slot: ^FT_GlyphSlotRec) ---
	FT_Get_Char_Index :: proc(face: FT_Face, codepoint: c.ulong) -> c.uint ---
	FT_Load_Glyph :: proc(face: FT_Face, glyph: c.uint, flags: i32) -> c.int ---
	FT_Get_Advance :: proc(face: FT_Face, glyph: c.uint, flags: i32, advance: ^FT_Fixed) -> c.int ---
	FT_Get_MM_Var :: proc(face: FT_Face, master: ^^FT_MM_Var) -> c.int ---
	FT_Done_MM_Var :: proc(library: FT_Library, master: ^FT_MM_Var) -> c.int ---
	FT_Get_Var_Design_Coordinates :: proc(face: FT_Face, count: c.uint, coords: [^]FT_Fixed) -> c.int ---
	FT_Set_Var_Design_Coordinates :: proc(face: FT_Face, count: c.uint, coords: [^]FT_Fixed) -> c.int ---
}
