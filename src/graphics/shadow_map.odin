package graphics

import "backend"

SHADOW_MAP_SIZE :: 2048
SHADOW_DEPTH_FORMAT :: backend.Format.D32_Sfloat

SPOT_SHADOW_SLOT_BASE :: MAX_DIRECTIONAL_LIGHTS * SHADOW_MAP_CASCADE_COUNT

// The shaders read both atlases as arrays, and a single layer or a single cube would get a view that is not one.
SHADOW_2D_MIN_LAYERS :: 2
SHADOW_CUBE_MIN_LAYERS :: 2 * 6

ShadowAtlas :: struct {
	image:   backend.Image,
	sampler: backend.Sampler,
	layers:  u32, // 0: image is a 1x1 stand-in that no light samples
}

shadow_atlas_create :: proc(ctx: ^backend.Context, kind: ShadowAtlasKind) -> ShadowAtlas {
	atlas: ShadowAtlas

	sampler_desc := backend.sampler_desc_default()
	sampler_desc.compare_enable = true
	sampler_desc.compare_op = .LessOrEqual
	atlas.sampler = backend.sampler_create(ctx, sampler_desc)

	shadow_atlas_image_create(ctx, &atlas, kind, 0)
	return atlas
}

shadow_atlas_image_create :: proc(ctx: ^backend.Context, atlas: ^ShadowAtlas, kind: ShadowAtlasKind, layers: u32) {
	size, min_layers: u32
	fixed: backend.BindlessFixed
	switch kind {
	case .Atlas_2D:
		size, min_layers, fixed = SHADOW_MAP_SIZE, SHADOW_2D_MIN_LAYERS, .Depth_2D_Array
	case .Cube:
		size, min_layers, fixed = POINT_SHADOW_MAP_SIZE, SHADOW_CUBE_MIN_LAYERS, .Depth_Cube_Array
	}
	if layers == 0 do size = 1

	desc := backend.image_desc_default(
		backend.extent3d(size, size, 1),
		SHADOW_DEPTH_FORMAT,
		{.DepthStencilAttachment, .Sampled},
	)
	desc.array_layers = max(layers, min_layers)
	desc.cube = kind == .Cube
	atlas.image = backend.image_create(ctx, desc)
	atlas.layers = desc.array_layers if layers > 0 else 0
	backend.bindless_write_fixed(ctx, fixed, atlas.image, atlas.sampler)
}

// At least doubles, so lights that appear one at a time grow an atlas only a few times. Atlases never shrink.
shadow_atlas_grown_layers :: proc(have, need, most: u32) -> u32 {
	if need <= have do return have
	return min(max(need, have * 2), most)
}

shadow_atlas_destroy :: proc(ctx: ^backend.Context, atlas: ^ShadowAtlas) {
	backend.sampler_destroy(ctx, atlas.sampler)
	backend.image_destroy(ctx, atlas.image)
}
