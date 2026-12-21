package ui

import "base:runtime"
import "core:testing"

import "../draw"
import txt "../text"

@(private = "file")
fake_shape :: proc(
	data: rawptr,
	str: string,
	p: txt.Params,
	spans: []txt.Span,
	out: ^txt.Layout,
	allocator: runtime.Allocator,
) -> bool {
	out.text_len = len(str)
	out.glyphs = make([]txt.Placed_Glyph, len(str), allocator)
	for &g, i in out.glyphs do g = {pos = {f32(i) * 8, 10}, size = 10, face = 1, id = u16(str[i])}
	return true
}

@(private = "file")
fake_raster :: proc(
	data: rawptr,
	face: txt.Face_Id,
	glyph: u16,
	size_px: f32,
	subpixel: u8,
	mode: txt.Raster_Mode,
	out: ^txt.Bitmap,
) -> bool {
	out.width, out.height = 4, 4
	resize(&out.pixels, 4 * 4 * txt.BITMAP_BYTES_PER_PIXEL)
	return true
}

@(private = "file")
labels_view :: proc(r: ^Rig) {
	label(&r.c, "main")
	if overlay_begin(&r.c, id_root("menu"), {float = {anchor = {kind = .Window}, exit = ANIM_EXIT}}) != nil {
		label(&r.c, "item")
		overlay_end(&r.c)
	}
	r.c.rebuild ||= r.flags["changed"]
}

@(private = "file")
glyphs_in :: proc(l: ^draw.List, layer: draw.Layer) -> (count: int) {
	for p in l.prims[layer] do if p.kind == .Glyph_Mask do count += 1
	return
}

@(test)
a_build_that_is_thrown_away_draws_no_text :: proc(t: ^testing.T) {
	s: txt.System
	testing.expect(t, txt.system_init(&s, {raster = fake_raster}, {shape = fake_shape}, .Grayscale))
	defer txt.system_destroy(&s)
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, labels_view)
	r.c.text = &s
	overlay_open(&r.c, id_root("menu"))
	settle(&r)
	pass(&r, nil, true)
	testing.expect_value(t, glyphs_in(&r.list, .Base), 4)
	testing.expect_value(t, glyphs_in(&r.list, .Popup), 4)

	r.flags["changed"] = true
	pass(&r, nil, true)
	testing.expect(t, r.out.rebuild)
	testing.expect_value(t, glyphs_in(&r.list, .Base), 0)
	testing.expect_value(t, glyphs_in(&r.list, .Popup), 0)

	pass(&r, nil, false)
	testing.expect(t, r.out.rebuild)
	testing.expect_value(t, glyphs_in(&r.list, .Base), 4)
	testing.expect_value(t, glyphs_in(&r.list, .Popup), 4)

	pass(&r, nil, true)
	testing.expect_value(t, glyphs_in(&r.list, .Popup), 0)
	overlay_close(&r.c, id_root("menu"))
	r.flags["changed"] = false
	pass(&r, nil, false)
	testing.expect_value(t, glyphs_in(&r.list, .Popup), 4)
	settle(&r)
	testing.expect_value(t, glyphs_in(&r.list, .Popup), 0)
	free_all(context.temp_allocator)
}
