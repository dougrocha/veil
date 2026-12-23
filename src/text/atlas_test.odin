package text

import "core:testing"

// Draws every glyph as a square filled with its own id.
@(private = "file")
fake_raster :: proc(
	data: rawptr,
	face: Face_Id,
	glyph: u16,
	size_px: f32,
	subpixel: u8,
	mode: Raster_Mode,
	out: ^Bitmap,
) -> bool {
	out.width, out.height = 6, 6
	resize(&out.pixels, 6 * 6 * BITMAP_BYTES_PER_PIXEL)
	for &v in out.pixels do v = u8(glyph)
	return true
}

@(test)
an_evicted_glyph_is_drawn_again :: proc(t: ^testing.T) {
	s := System {
		raster = {raster = fake_raster},
	}
	// Room for one glyph.
	atlas_init(&s.atlas, {page_size = 8, max_pages = 1})
	defer atlas_destroy(&s.atlas)
	for id in ([?]u16{1, 2, 1}) {
		s.frame += 1
		entry, ok := glyph(&s, NO_FACE, id, 6, 0)
		if !testing.expect(t, ok) do return
		at := (int(entry.y) * 8 + int(entry.x)) * BITMAP_BYTES_PER_PIXEL
		testing.expect_value(t, atlas_page_pixels(&s, int(entry.page))[at], u8(id))
	}
}
