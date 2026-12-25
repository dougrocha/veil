package graphics

import "backend"
import "core:time"

@(shader_shared)
StorageImageIndex :: distinct u32

Extent2D :: backend.Extent2D

RenderTargets :: struct {
	extent:         backend.Extent2D,
	color:          backend.Image,
	depth:          backend.Image,
	hdr:            backend.Image,
	draw:           backend.Image,
	bloom:          backend.Image,
	hdr_texture:    TextureHandle,
	bloom_textures: [BLOOM_MAX_MIPS]TextureHandle,
}

BLOOM_MAX_MIPS :: 8

STORAGE_SLOT_DRAW :: 0
STORAGE_SLOT_BLOOM :: 1
#assert(STORAGE_SLOT_BLOOM + BLOOM_MAX_MIPS <= BINDLESS_STORAGE_IMAGE_COUNT)

render_targets_create :: proc(engine: ^Engine, width, height: u32) -> bool {
	engine.swapchain = backend.swapchain_create(
		&engine.vk_ctx,
		engine.surface,
		{width = width, height = height, format = .Bgra8_Unorm_Srgb, present_mode = engine.config.present_mode},
	) or_return
	targets := &engine.render_targets
	targets^ = render_targets_images_create(&engine.vk_ctx, engine.swapchain.extent)
	targets.hdr_texture = texture_register_external(engine, targets.hdr)
	bloom_mips := backend.image_desc(&engine.vk_ctx, targets.bloom).mip_levels
	for &handle, i in targets.bloom_textures {
		handle = texture_register_external(engine, targets.bloom, bloom_slot_mip(bloom_mips, u32(i)))
	}
	storage_images_write(engine)
	return true
}

render_targets_destroy :: proc(engine: ^Engine) {
	targets := &engine.render_targets
	texture_unregister_external(engine, targets.hdr_texture)
	for handle in targets.bloom_textures do texture_unregister_external(engine, handle)
	render_targets_images_destroy(&engine.vk_ctx, targets)
	backend.swapchain_destroy(&engine.vk_ctx, &engine.swapchain)
}

render_extent :: proc(engine: ^Engine) -> backend.Extent2D {
	return engine.render_targets.extent
}

render_viewport :: proc(engine: ^Engine) -> Vec2 {
	extent := render_extent(engine)
	return {f32(extent.width), f32(extent.height)}
}

extent_aspect :: proc(extent: Extent2D) -> f32 {
	return f32(extent.width) / f32(extent.height)
}

render_aspect :: proc(engine: ^Engine) -> f32 {
	return extent_aspect(render_extent(engine))
}

render_targets_begin_frame :: proc(engine: ^Engine, width, height: u32) -> (cmd: backend.CommandBuffer, ok: bool) {
	t0 := time.tick_now()
	cmd, ok = backend.frame_begin(&engine.vk_ctx, &engine.swapchain, width, height)
	append(&backend.t_begin, time.duration_milliseconds(time.tick_since(t0)))
	if !ok do return
	render_targets_resize(engine)
	return cmd, true
}

render_targets_end_frame :: proc(engine: ^Engine, cmd: backend.CommandBuffer) {
	backend.frame_end(&engine.vk_ctx, &engine.swapchain, cmd, engine.render_targets.draw)
}

// Waits for idle on resize: in-flight frames may still read the slots being rewritten.
@(private = "file")
render_targets_resize :: proc(engine: ^Engine) {
	targets := &engine.render_targets
	if targets.extent == engine.swapchain.extent do return

	t0 := time.tick_now()
	backend.device_wait_idle(&engine.vk_ctx)
	append(&backend.t_idle, time.duration_milliseconds(time.tick_since(t0)))
	t1 := time.tick_now()
	defer append(&backend.t_targets, time.duration_milliseconds(time.tick_since(t1)))
	render_targets_images_destroy(&engine.vk_ctx, targets)
	images := render_targets_images_create(&engine.vk_ctx, engine.swapchain.extent)
	images.hdr_texture = targets.hdr_texture
	images.bloom_textures = targets.bloom_textures
	targets^ = images

	texture_update_external(engine, targets.hdr_texture, targets.hdr)
	bloom_mips := backend.image_desc(&engine.vk_ctx, targets.bloom).mip_levels
	for handle, i in targets.bloom_textures {
		texture_update_external(engine, handle, targets.bloom, bloom_slot_mip(bloom_mips, u32(i)))
	}
	storage_images_write(engine)
}

@(private = "file")
render_targets_images_create :: proc(ctx: ^backend.Context, extent: backend.Extent2D) -> RenderTargets {
	extent_3d := backend.Extent3D{extent.width, extent.height, 1}
	return RenderTargets {
		extent = extent,
		bloom = bloom_target_create(ctx, extent),
		color = backend.render_target_create(
			ctx,
			extent_3d,
			backend.DRAW_FORMAT,
			{.Transient, .ColorAttachment},
			samples = backend.limits(ctx).msaa_samples,
		),
		depth = backend.render_target_create(
			ctx,
			extent_3d,
			backend.DEPTH_FORMAT,
			{.DepthStencilAttachment},
			samples = backend.limits(ctx).msaa_samples,
		),
		hdr = backend.render_target_create(ctx, extent_3d, backend.DRAW_FORMAT, {.ColorAttachment, .Sampled}),
		draw = backend.render_target_create(
			ctx,
			extent_3d,
			backend.DRAW_FORMAT,
			{.ColorAttachment, .TransferSrc, .TransferDst, .Storage},
		),
	}
}

@(private = "file")
render_targets_images_destroy :: proc(ctx: ^backend.Context, targets: ^RenderTargets) {
	backend.image_destroy(ctx, targets.color)
	backend.image_destroy(ctx, targets.depth)
	backend.image_destroy(ctx, targets.hdr)
	backend.image_destroy(ctx, targets.draw)
	backend.image_destroy(ctx, targets.bloom)
}

@(private = "file")
bloom_target_create :: proc(ctx: ^backend.Context, extent: backend.Extent2D) -> backend.Image {
	half := backend.Extent3D{max(extent.width / 2, 1), max(extent.height / 2, 1), 1}
	full_chain: u32 = 1
	for (min(half.width, half.height) >> full_chain) > 0 do full_chain += 1

	desc := backend.image_desc_default(half, backend.DRAW_FORMAT, {.Storage, .Sampled})
	desc.mip_levels = min(BLOOM_MAX_MIPS, full_chain)
	return backend.image_create(ctx, desc)
}

@(private = "file")
bloom_slot_mip :: proc(mip_levels: u32, slot: u32) -> u32 {
	return min(slot, mip_levels - 1)
}

@(private = "file")
storage_images_write :: proc(engine: ^Engine) {
	targets := &engine.render_targets
	bloom_mips := backend.image_desc(&engine.vk_ctx, targets.bloom).mip_levels
	backend.bindless_write_storage(&engine.vk_ctx, STORAGE_SLOT_DRAW, targets.draw)
	for i in 0 ..< u32(BLOOM_MAX_MIPS) {
		backend.bindless_write_storage(
			&engine.vk_ctx,
			STORAGE_SLOT_BLOOM + i,
			targets.bloom,
			bloom_slot_mip(bloom_mips, i),
		)
	}
}
