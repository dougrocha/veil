package main

import gfx "veil:graphics"

STATS_TEXTURES :: 0

StatsOverlay :: struct {
	font: gfx.Baked_Font,
}

stats_overlay_create :: proc(o: ^StatsOverlay, engine: ^gfx.Engine) -> (ok: bool) {
	o.font, ok = gfx.font_load_default_system(engine, 20)
	return
}

stats_overlay_destroy :: proc(o: ^StatsOverlay, engine: ^gfx.Engine) {
	gfx.font_destroy(engine, &o.font)
}

stats_overlay_draw :: proc(o: ^StatsOverlay, packet: ^gfx.FramePacket, _: gfx.Vec2, _: f32, lines: []string) {
	for line, i in lines {
		y := 24 + f32(i) * 24
		gfx.overlay_text(packet.overlay, &o.font, line, 11, y + 1, {0, 0, 0, 255})
		gfx.overlay_text(packet.overlay, &o.font, line, 10, y, {255, 255, 255, 255})
	}
}
