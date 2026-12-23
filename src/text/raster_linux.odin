package text

import "core:c"
import "core:strings"

Freetype_Rasterizer :: struct {
	library: FT_Library,
	ui_font: string,
	faces:   [dynamic]Freetype_Face,
	lookups: map[Freetype_Lookup]Face_Id,
}

Freetype_Face :: struct {
	ft:   FT_Face,
	face: Face,
}

Freetype_Lookup :: struct {
	family: Family,
	weight: u16,
	italic: bool,
}

// ui_font names the family an app wants for Family.UI, ahead of the defaults.
freetype_create :: proc(ui_font := "") -> (r: ^Freetype_Rasterizer, ok: bool) {
	library: FT_Library
	if FT_Init_FreeType(&library) != 0 do return nil, false
	r = new(Freetype_Rasterizer)
	r.library = library
	r.ui_font = strings.clone(ui_font)
	r.faces = make([dynamic]Freetype_Face)
	r.lookups = make(map[Freetype_Lookup]Face_Id)
	return r, true
}

freetype_rasterizer :: proc(r: ^Freetype_Rasterizer) -> Rasterizer {
	return Rasterizer {
		data = r,
		face = freetype_face_proc,
		glyphs = freetype_glyphs_proc,
		advances = freetype_advances_proc,
		destroy = freetype_destroy_proc,
	}
}

freetype_destroy :: proc(r: ^Freetype_Rasterizer) {
	if r == nil do return
	// Frees the faces too.
	FT_Done_FreeType(r.library)
	delete(r.ui_font)
	delete(r.faces)
	delete(r.lookups)
	free(r)
}

@(private = "file")
freetype_entry :: proc(r: ^Freetype_Rasterizer, id: Face_Id) -> ^Freetype_Face {
	if id == NO_FACE || int(id) > len(r.faces) do return nil
	return &r.faces[id - 1]
}

@(private = "file")
freetype_face_proc :: proc(data: rawptr, family: Family, weight: u16, italic: bool, size_dip: f32) -> (Face, bool) {
	r := (^Freetype_Rasterizer)(data)
	key := Freetype_Lookup{family, weight, italic}
	if id, found := r.lookups[key]; found do return r.faces[id - 1].face, true
	// No icon font ships for Linux yet.
	if family != .UI do return {}, false

	match := fontconfig_match({r.ui_font, "Inter", "sans-serif"}, weight, italic)
	if match == nil do return {}, false
	defer FcPatternDestroy(match)
	path: cstring
	index: c.int
	if FcPatternGetString(match, "file", 0, &path) != 0 do return {}, false
	if FcPatternGetInteger(match, "index", 0, &index) != 0 do return {}, false
	// The index names a face in a collection or an instance of a variable font, so it carries the weight.
	ft: FT_Face
	if FT_New_Face(r.library, path, c.long(index), &ft) != 0 do return {}, false
	// A bitmap-only font has no design units to scale.
	if ft.units_per_EM == 0 {
		FT_Done_Face(ft)
		return {}, false
	}
	face := Face {
		id           = Face_Id(len(r.faces) + 1),
		units_per_em = ft.units_per_EM,
		ascent       = ft.ascender,
		descent      = -ft.descender,
		line_gap     = ft.height - (ft.ascender - ft.descender),
	}
	append(&r.faces, Freetype_Face{ft, face})
	r.lookups[key] = face.id
	return face, true
}

@(private = "file")
freetype_glyphs_proc :: proc(data: rawptr, face: Face_Id, codepoints: []rune, out: []u16) -> bool {
	entry := freetype_entry((^Freetype_Rasterizer)(data), face)
	if entry == nil || len(out) < len(codepoints) do return false
	for codepoint, i in codepoints {
		out[i] = u16(FT_Get_Char_Index(entry.ft, c.ulong(codepoint)))
	}
	return true
}

@(private = "file")
freetype_advances_proc :: proc(data: rawptr, face: Face_Id, glyphs: []u16, out: []i32) -> bool {
	entry := freetype_entry((^Freetype_Rasterizer)(data), face)
	if entry == nil || len(out) < len(glyphs) do return false
	for glyph, i in glyphs {
		units: FT_Fixed
		if FT_Get_Advance(entry.ft, c.uint(glyph), FT_LOAD_NO_SCALE, &units) != 0 do return false
		out[i] = i32(units)
	}
	return true
}

@(private = "file")
freetype_destroy_proc :: proc(data: rawptr) {
	freetype_destroy((^Freetype_Rasterizer)(data))
}
