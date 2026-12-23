package text

import "core:c"
import "core:math"
import "core:strconv"
import "core:strings"

// FreeType's coverage through the shader as a plain alpha blend, which is how GTK draws it.
FREETYPE_GAMMA :: Gamma {
	gamma           = 1.0,
	cleartype_level = 1.0,
}

Freetype_Rasterizer :: struct {
	library: FT_Library,
	ui_font: string,
	faces:   [dynamic]Freetype_Face,
	lookups: map[Freetype_Lookup]Face_Id,
}

Freetype_Face :: struct {
	ft:        FT_Face,
	face:      Face,
	// Where the face came from, for the shaper.
	path:      string,
	index:     c.int,
	// What Fontconfig asks for when the font has no italic or bold of its own.
	transform: FT_Matrix,
	embolden:  bool,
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
		raster = freetype_raster_proc,
		gamma = freetype_gamma_proc,
		destroy = freetype_destroy_proc,
	}
}

freetype_destroy :: proc(r: ^Freetype_Rasterizer) {
	if r == nil do return
	// Frees the faces too.
	FT_Done_FreeType(r.library)
	for f in r.faces do delete(f.path, r.faces.allocator)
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
	face, ok := freetype_add(r, match)
	if ok do r.lookups[key] = face.id
	return face, ok
}

// Adds the face a Fontconfig match describes, drawn the way the match asks.
freetype_add :: proc(r: ^Freetype_Rasterizer, match: ^FcPattern) -> (face: Face, ok: bool) {
	ft := freetype_open(r.library, match) or_return
	face = Face {
		id           = Face_Id(len(r.faces) + 1),
		units_per_em = ft.units_per_EM,
		ascent       = ft.ascender,
		descent      = -ft.descender,
		line_gap     = ft.height - (ft.ascender - ft.descender),
	}
	path: cstring
	index: c.int
	FcPatternGetString(match, "file", 0, &path)
	FcPatternGetInteger(match, "index", 0, &index)
	slant := FcMatrix{1, 0, 0, 1}
	found: ^FcMatrix
	if FcPatternGetMatrix(match, "matrix", 0, &found) == 0 do slant = found^
	embolden: b32
	FcPatternGetBool(match, "embolden", 0, &embolden)
	entry := Freetype_Face {
		ft        = ft,
		face      = face,
		path      = strings.clone_from_cstring(path, r.faces.allocator),
		index     = index,
		transform = {
			FT_Fixed(slant.xx * 65536),
			FT_Fixed(slant.xy * 65536),
			FT_Fixed(slant.yx * 65536),
			FT_Fixed(slant.yy * 65536),
		},
		embolden  = bool(embolden),
	}
	append(&r.faces, entry)
	return face, true
}

// Opens the face a Fontconfig match describes.
freetype_open :: proc(library: FT_Library, match: ^FcPattern) -> (ft: FT_Face, ok: bool) {
	path, variations: cstring
	index: c.int
	if FcPatternGetString(match, "file", 0, &path) != 0 do return
	if FcPatternGetInteger(match, "index", 0, &index) != 0 do return
	// The index names a face in a collection or a named instance of a variable font.
	if FT_New_Face(library, path, c.long(index), &ft) != 0 do return
	// A bitmap-only font has no design units to scale.
	if ft.units_per_EM == 0 {
		FT_Done_Face(ft)
		return nil, false
	}
	// A variable font matched as a whole comes with its place on the axes instead.
	if FcPatternGetString(match, "fontvariations", 0, &variations) == 0 {
		freetype_set_variations(library, ft, string(variations))
	}
	return ft, true
}

// variations is Fontconfig's list, as in "wght=600,opsz=12". What doesn't parse or name an axis is left out.
@(private = "file")
freetype_set_variations :: proc(library: FT_Library, ft: FT_Face, variations: string) {
	mm: ^FT_MM_Var
	if FT_Get_MM_Var(ft, &mm) != 0 do return
	defer FT_Done_MM_Var(library, mm)
	coords := make([]FT_Fixed, mm.num_axis, context.temp_allocator)
	if FT_Get_Var_Design_Coordinates(ft, mm.num_axis, raw_data(coords)) != 0 do return
	rest := variations
	for setting in strings.split_iterator(&rest, ",") {
		tag, _, value := strings.partition(setting, "=")
		tag = strings.trim_space(tag)
		number, parsed := strconv.parse_f64(strings.trim_space(value))
		if !parsed || math.is_nan(number) || len(tag) != 4 do continue
		packed := c.ulong(tag[0]) << 24 | c.ulong(tag[1]) << 16 | c.ulong(tag[2]) << 8 | c.ulong(tag[3])
		for axis, i in mm.axis[:mm.num_axis] {
			if axis.tag == packed do coords[i] = FT_Fixed(clamp(number * 65536, f64(axis.minimum), f64(axis.maximum)))
		}
	}
	FT_Set_Var_Design_Coordinates(ft, mm.num_axis, raw_data(coords))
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

// Grayscale coverage in all four channels, whatever the mode.
@(private = "file")
freetype_raster_proc :: proc(
	data: rawptr,
	face: Face_Id,
	glyph: u16,
	size_px: f32,
	subpixel: u8,
	mode: Raster_Mode,
	out: ^Bitmap,
) -> bool {
	clear(&out.pixels)
	out.width, out.height, out.left, out.top, out.color, out.icon = 0, 0, 0, 0, false, false
	entry := freetype_entry((^Freetype_Rasterizer)(data), face)
	if entry == nil || !(size_px > 0) do return false
	ft := entry.ft
	// At 72 dpi a point is a pixel. The size is in 64ths, so a fractional scale keeps its fraction.
	if FT_Set_Char_Size(ft, 0, c.long(math.round(size_px * 64)), 72, 72) != 0 do return false
	shift := FT_Vector {
		x = FT_Pos(subpixel % SUBPIXEL_STEPS) * (64 / SUBPIXEL_STEPS),
	}
	FT_Set_Transform(ft, &entry.transform, &shift)
	// Light hinting snaps heights only, so advances and subpixel positions stay true.
	if FT_Load_Glyph(ft, c.uint(glyph), FT_LOAD_TARGET_LIGHT | FT_LOAD_NO_BITMAP) != 0 do return false
	// em/24 wider and taller, as Cairo draws it. The advance stays the font's, as GTK lays it out.
	if entry.embolden do FT_GlyphSlot_Embolden(ft.glyph)
	if FT_Render_Glyph(ft.glyph, FT_RENDER_MODE_LIGHT) != 0 do return false
	bitmap := ft.glyph.bitmap
	width, height := int(bitmap.width), int(bitmap.rows)
	resize(&out.pixels, width * height * BITMAP_BYTES_PER_PIXEL)
	for y in 0 ..< height {
		for coverage, x in bitmap.buffer[y * int(bitmap.pitch):][:width] {
			(^[BITMAP_BYTES_PER_PIXEL]u8)(&out.pixels[(y * width + x) * BITMAP_BYTES_PER_PIXEL])^ = coverage
		}
	}
	out.width, out.height = i32(width), i32(height)
	out.left, out.top = ft.glyph.bitmap_left, -ft.glyph.bitmap_top
	return true
}

@(private = "file")
freetype_gamma_proc :: proc(data: rawptr, monitor: rawptr) -> Gamma {
	return FREETYPE_GAMMA
}

@(private = "file")
freetype_destroy_proc :: proc(data: rawptr) {
	freetype_destroy((^Freetype_Rasterizer)(data))
}
