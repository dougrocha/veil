package text

import "core:math"
import stbrp "vendor:stb/rect_pack"

ATLAS_PAGE_SIZE :: 1024
ATLAS_KEEP_PAGES :: 4 // past this, reuse an idle page before adding one
ATLAS_MAX_PAGES :: 16
ATLAS_PADDING :: 1

Atlas_Desc :: struct {
	page_size: i32,
	max_pages: int,
}

Glyph_Kind :: enum u8 {
	Mask,
	Lcd,
	Color,
	Icon,
}

Glyph_Key :: struct {
	size:     u32,
	face:     Face_Id,
	id:       u16,
	subpixel: u8,
	mode:     Raster_Mode,
}

Glyph_Entry :: struct {
	page:          i32,
	x, y:          i32,
	width, height: i32,
	left, top:     i32,
	kind:          Glyph_Kind,
}

Glyph_Quad :: struct {
	using entry: Glyph_Entry,
	pos:         Vec2,
}

Atlas_Dirty :: struct {
	page:          int,
	x, y:          i32,
	width, height: i32,
}

Atlas_Slot :: struct {
	entry: Glyph_Entry,
	ok:    bool,
}

Atlas_Page :: struct {
	pixels: []u8,
	packer: stbrp.Context,
	nodes:  []stbrp.Node,
	keys:   [dynamic]Glyph_Key,
	used:   u64,
	dirty:  [4]i32,
}

Atlas :: struct {
	page_size: i32,
	max_pages: int,
	pages:     [dynamic]Atlas_Page,
	slots:     map[Glyph_Key]Atlas_Slot,
	dirty:     [dynamic]Atlas_Dirty,
	evictions: int,
	bitmap:    Bitmap,
}

atlas_init :: proc(a: ^Atlas, desc: Atlas_Desc) {
	a.page_size = desc.page_size if desc.page_size > 0 else ATLAS_PAGE_SIZE
	a.max_pages = desc.max_pages if desc.max_pages > 0 else ATLAS_MAX_PAGES
	// A packer points into itself, so its page must never move.
	reserve(&a.pages, a.max_pages)
}

atlas_destroy :: proc(a: ^Atlas) {
	for &page in a.pages {
		delete(page.pixels)
		delete(page.nodes)
		delete(page.keys)
	}
	delete(a.pages)
	delete(a.slots)
	delete(a.dirty)
	bitmap_destroy(&a.bitmap)
	a^ = {}
}

atlas_page_count :: proc(s: ^System) -> int {
	return len(s.atlas.pages)
}

atlas_page_use :: proc(s: ^System, page: int) {
	s.atlas.pages[page].used = s.frame
}

atlas_page_size :: proc(s: ^System) -> i32 {
	return s.atlas.page_size
}

atlas_page_pixels :: proc(s: ^System, page: int) -> []u8 {
	return s.atlas.pages[page].pixels
}

atlas_dirty :: proc(s: ^System) -> []Atlas_Dirty {
	a := &s.atlas
	clear(&a.dirty)
	for &page, i in a.pages {
		d := page.dirty
		if d[2] > d[0] && d[3] > d[1] {
			append(&a.dirty, Atlas_Dirty{page = i, x = d[0], y = d[1], width = d[2] - d[0], height = d[3] - d[1]})
		}
		page.dirty = {}
	}
	return a.dirty[:]
}

glyph :: proc(s: ^System, face: Face_Id, id: u16, size: f32, subpixel: u8) -> (Glyph_Entry, bool) {
	a := &s.atlas
	key := Glyph_Key {
		size     = transmute(u32)size,
		face     = face,
		id       = id,
		subpixel = subpixel % SUBPIXEL_STEPS,
		mode     = s.mode,
	}
	if slot, found := a.slots[key]; found {
		if slot.entry.page >= 0 {
			a.pages[slot.entry.page].used = s.frame
		}
		return slot.entry, slot.ok
	}
	if !s.raster.raster(s.raster.data, face, id, size, key.subpixel, s.mode, &a.bitmap) {
		return {}, false
	}
	b := &a.bitmap
	entry := Glyph_Entry {
		page = -1,
		left = b.left,
		top  = b.top,
		kind = bitmap_kind(b^, s.mode),
	}
	if bitmap_empty(b^) {
		a.slots[key] = {entry, true}
		return entry, true
	}
	w := b.width + 2 * ATLAS_PADDING
	h := b.height + 2 * ATLAS_PADDING
	if w > a.page_size || h > a.page_size {
		a.slots[key] = {entry, false}
		return entry, false
	}
	page, x, y, packed := atlas_pack(a, w, h, s.frame)
	if !packed {
		return {}, false
	}
	entry.page = i32(page)
	entry.x = x + ATLAS_PADDING
	entry.y = y + ATLAS_PADDING
	entry.width = b.width
	entry.height = b.height
	p := &a.pages[page]
	row_bytes := int(b.width) * BITMAP_BYTES_PER_PIXEL
	for row in 0 ..< int(b.height) {
		src := b.pixels[row * row_bytes:][:row_bytes]
		dst := p.pixels[((int(entry.y) + row) * int(a.page_size) + int(entry.x)) * BITMAP_BYTES_PER_PIXEL:][:row_bytes]
		copy(dst, src)
	}
	atlas_mark(p, entry.x, entry.y, entry.x + entry.width, entry.y + entry.height)
	append(&p.keys, key)
	p.used = s.frame
	a.slots[key] = {entry, true}
	return entry, true
}

glyph_quad :: proc(s: ^System, g: Placed_Glyph, origin: Vec2) -> (Glyph_Quad, bool) {
	whole, subpixel := subpixel_split(origin.x + g.pos.x)
	baseline := math.round(origin.y + g.pos.y)
	entry, ok := glyph(s, g.face, g.id, g.size, subpixel)
	if entry.kind == .Icon do whole = math.round(origin.x + g.pos.x)
	return {entry = entry, pos = {whole + f32(entry.left), baseline + f32(entry.top)}}, ok
}

@(private = "file")
bitmap_kind :: proc(b: Bitmap, mode: Raster_Mode) -> Glyph_Kind {
	if b.color do return .Color
	if b.icon do return .Icon
	return .Lcd if mode == .Lcd else .Mask
}

@(private = "file")
atlas_mark :: proc(p: ^Atlas_Page, x0, y0, x1, y1: i32) {
	d := &p.dirty
	if d[2] <= d[0] || d[3] <= d[1] {
		d^ = {x0, y0, x1, y1}
		return
	}
	d^ = {min(d[0], x0), min(d[1], y0), max(d[2], x1), max(d[3], y1)}
}

@(private = "file")
atlas_page_reset :: proc(a: ^Atlas, p: ^Atlas_Page) {
	for &v in p.pixels {
		v = 0
	}
	clear(&p.keys)
	stbrp.init_target(&p.packer, a.page_size, a.page_size, raw_data(p.nodes), i32(len(p.nodes)))
	atlas_mark(p, 0, 0, a.page_size, a.page_size)
}

@(private = "file")
atlas_try :: proc(a: ^Atlas, p: ^Atlas_Page, w, h: i32) -> (x, y: i32, ok: bool) {
	rect := stbrp.Rect {
		w = stbrp.Coord(w),
		h = stbrp.Coord(h),
	}
	if stbrp.pack_rects(&p.packer, &rect, 1) == 0 || !rect.was_packed {
		return 0, 0, false
	}
	return i32(rect.x), i32(rect.y), true
}

@(private = "file")
atlas_pack :: proc(a: ^Atlas, w, h: i32, frame: u64) -> (page: int, x, y: i32, ok: bool) {
	for &p, i in a.pages {
		if x, y, ok = atlas_try(a, &p, w, h); ok {
			return i, x, y, true
		}
	}
	victim := -1
	if len(a.pages) >= min(ATLAS_KEEP_PAGES, a.max_pages) {
		for p, i in a.pages {
			if p.used < frame && (victim < 0 || p.used < a.pages[victim].used) do victim = i
		}
	}
	if victim < 0 && len(a.pages) < a.max_pages {
		append(&a.pages, Atlas_Page{})
		p := &a.pages[len(a.pages) - 1]
		p.pixels = make([]u8, int(a.page_size) * int(a.page_size) * BITMAP_BYTES_PER_PIXEL)
		p.nodes = make([]stbrp.Node, a.page_size)
		atlas_page_reset(a, p)
		x, y, ok = atlas_try(a, p, w, h)
		return len(a.pages) - 1, x, y, ok
	}
	if victim < 0 {
		return 0, 0, 0, false
	}
	p := &a.pages[victim]
	for key in p.keys {
		delete_key(&a.slots, key)
	}
	atlas_page_reset(a, p)
	a.evictions += 1
	x, y, ok = atlas_try(a, p, w, h)
	return victim, x, y, ok
}
