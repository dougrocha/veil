#+build linux, windows
package main

import "core:math"

import "veil:draw"
import gfx "veil:graphics"
import "veil:graphics/backend"
import "veil:text"

STATS_TEXTURES :: 1 + text.ATLAS_MAX_PAGES
STATS_STAGING_BYTES :: 1024 * 1024

@(private = "file")
SIZE :: 16
@(private = "file")
LINE_HEIGHT :: 24
@(private = "file")
ORIGIN :: [2]f32{10, 6}

StatsOverlay :: struct {
	fonts:    text.System,
	renderer: draw.Renderer,
	list:     draw.List,
	gamma:    text.Gamma,
}

// The renderer points into o, so o must not move afterwards.
stats_overlay_create :: proc(o: ^StatsOverlay, engine: ^gfx.Engine) -> bool {
	when ODIN_OS == .Windows {
		_, _ = text.dwrite_system_init(&o.fonts, .Grayscale) or_return
	} else {
		text.linux_system_init(&o.fonts, .Grayscale) or_return
	}
	o.gamma = o.fonts.raster.gamma(o.fonts.raster.data, nil)
	return draw.renderer_init(
		&o.renderer,
		{
			ctx = &engine.vk_ctx,
			text = &o.fonts,
			target_format = gfx.APP_DRAW_FORMAT,
			shared = draw.Slot_Range{gfx.app_textures_first(engine), STATS_TEXTURES},
			staging_bytes = STATS_STAGING_BYTES,
			grayscale = true,
		},
	)
}

stats_overlay_destroy :: proc(o: ^StatsOverlay, _: ^gfx.Engine) {
	draw.list_destroy(&o.list)
	draw.renderer_destroy(&o.renderer)
	text.system_destroy(&o.fonts)
}

stats_overlay_draw :: proc(
	o: ^StatsOverlay,
	packet: ^gfx.FramePacket,
	viewport: gfx.Vec2,
	scale: f32,
	lines: []string,
) {
	draw.list_reset(&o.list, {0, 0, viewport.x, viewport.y})
	style := text.Params {
		style = {size_dip = SIZE, tabular = true},
		scale = scale,
	}
	shadow := max(math.round(scale), 1)
	for line, i in lines {
		layout := text.layout(&o.fonts, line, style)
		at := (ORIGIN + {0, f32(i) * LINE_HEIGHT}) * scale
		draw.text(&o.list, &o.fonts, layout, at + shadow, {{0, 0, 0, 255}})
		draw.text(&o.list, &o.fonts, layout, at, {draw.WHITE})
	}
	packet.app_draw = {
		record = proc(user: rawptr, cmd: backend.CommandBuffer, target: backend.Image) {
			o := (^StatsOverlay)(user)
			draw.render(&o.renderer, cmd, target, &o.list, nil, o.gamma)
		},
		user = o,
	}
}
