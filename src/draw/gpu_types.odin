package draw

import "../graphics/backend"

Vec2 :: [2]f32
Vec4 :: [4]f32

@(shader_shared)
TextureIndex :: distinct u32

@(shader_shared)
Prim_Kind :: enum u32 {
	Rect,
	Shadow,
	Image,
	Glyph_Mask,
	Glyph_Lcd,
	Glyph_Color,
	Arc,
}

@(shader_shared)
PRIM_FLAG_HORIZONTAL :: 1

@(shader_shared)
PRIM_FLAG_ICON :: 2

@(shader_shared)
Prim :: struct #max_field_align(16) {
	rect:         Vec4,
	clip:         Vec4,
	uv:           Vec4,
	radii:        Vec4,
	fill:         [4]u8,
	fill2:        [4]u8,
	stroke:       [4]u8,
	stroke2:      [4]u8,
	stroke_width: f32,
	blur:         f32,
	texture:      TextureIndex,
	kind:         Prim_Kind,
	gradient:     Vec2,
	clip_radius:  f32,
	flags:        u32,
}

@(shader_shared)
DrawPushConstants :: struct #max_field_align(16) {
	prims:              backend.GPUPtr(Prim),
	viewport:           Vec2,
	gamma_ratios:       Vec4,
	enhanced_contrast:  f32,
	grayscale_contrast: f32,
	cleartype_level:    f32,
	bgr:                u32,
}
