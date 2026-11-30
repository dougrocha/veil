package graphics

import "backend"

@(shader_shared)
TonemapPushConstants :: struct #max_field_align(16) {
	hdr_texture:    TextureIndex,
	out_storage:    StorageImageIndex,
	exposure:       f32,
	bloom_texture:  TextureIndex,
	bloom_strength: f32,
}

@(shader_shared)
BloomPushConstants :: struct #max_field_align(16) {
	src_texture:    TextureIndex,
	dst_storage:    StorageImageIndex,
	src_texel_size: Vec2,
	karis:          u32,
	radius:         f32,
}

TONEMAP_EXPOSURE :: 1.0
@(shader_shared)
POST_GROUP_SIZE :: 8

BLOOM_DEFAULT_LEVELS :: 6
BLOOM_DEFAULT_STRENGTH :: 0.15
BLOOM_MIN_MIP_SIZE :: 8
BLOOM_UPSAMPLE_RADIUS :: 1.0

PostSettings :: struct {
	exposure:         f32,
	bloom_strength:   f32,
	bloom_max_levels: u32,
}

POST_SETTINGS_DEFAULT :: PostSettings {
	exposure         = TONEMAP_EXPOSURE,
	bloom_strength   = BLOOM_DEFAULT_STRENGTH,
	bloom_max_levels = BLOOM_DEFAULT_LEVELS,
}

BloomPass :: struct {
	levels:    u32,
	hdr_size:  [2]u32,
	mip_sizes: [BLOOM_MAX_MIPS][2]u32,
}

TonemapPass :: struct {
	size:                     [2]u32,
	exposure, bloom_strength: f32,
}

// Active bloom levels: as many as fit before a mip's short side drops below BLOOM_MIN_MIP_SIZE,
// capped by max_levels and by what the bloom target was allocated with.
bloom_level_count :: proc(targets: TargetInfo, max_levels: u32) -> u32 {
	short_side := min(targets.bloom_extent.width, targets.bloom_extent.height)
	for_screen: u32 = 1
	for (short_side >> for_screen) >= BLOOM_MIN_MIP_SIZE do for_screen += 1
	return max(min(for_screen, max_levels, targets.bloom_mips), 1)
}

post_passes_build :: proc(targets: TargetInfo, post: PostSettings) -> (BloomPass, TonemapPass) {
	levels := bloom_level_count(targets, post.bloom_max_levels)
	bloom := BloomPass {
		levels   = levels,
		hdr_size = {targets.extent.width, targets.extent.height},
	}
	for i in 0 ..< BLOOM_MAX_MIPS {
		bloom.mip_sizes[i] = {
			max(targets.bloom_extent.width >> u32(i), 1),
			max(targets.bloom_extent.height >> u32(i), 1),
		}
	}
	tonemap := TonemapPass {
		size           = {targets.extent.width, targets.extent.height},
		exposure       = post.exposure,
		bloom_strength = post.bloom_strength / f32(levels),
	}
	return bloom, tonemap
}

@(private = "file")
dispatch_post :: proc(encoder: backend.ComputeEncoder, size: [2]u32) {
	backend.cmd_dispatch(
		encoder,
		(size.x + POST_GROUP_SIZE - 1) / POST_GROUP_SIZE,
		(size.y + POST_GROUP_SIZE - 1) / POST_GROUP_SIZE,
		1,
	)
}

record_bloom :: proc(r: ^Recorder, p: ^BloomPass) {
	targets := r.targets
	bloom := targets.bloom
	color := backend.ImageAspectFlags{.Color}
	levels := p.levels

	encoder := backend.begin_compute_pass(r.cmd)
	defer backend.end_compute_pass(encoder)

	down := rec_pipeline(r, .Bloom_Down)
	backend.pipeline_bind_compute(encoder, down)
	for i in 0 ..< levels {
		src_size: [2]u32
		pc := BloomPushConstants {
			dst_storage = StorageImageIndex(STORAGE_SLOT_BLOOM + i),
		}
		if i == 0 {
			src_size = p.hdr_size
			pc.src_texture = texture_index(targets.hdr_texture)
			pc.karis = 1
		} else {
			backend.image_barrier(encoder, bloom, .Shader_Read, color, base_mip_level = i - 1)
			src_size = p.mip_sizes[i - 1]
			pc.src_texture = texture_index(targets.bloom_textures[i - 1])
		}
		pc.src_texel_size = {1 / f32(src_size.x), 1 / f32(src_size.y)}
		backend.image_barrier(encoder, bloom, .General, color, base_mip_level = i)
		backend.pipeline_push_compute(encoder, &pc)
		dispatch_post(encoder, p.mip_sizes[i])
	}

	up := rec_pipeline(r, .Bloom_Up)
	backend.pipeline_bind_compute(encoder, up)
	for i := int(levels) - 2; i >= 0; i -= 1 {
		dst := u32(i)
		src := dst + 1
		src_size := p.mip_sizes[src]
		backend.image_barrier(encoder, bloom, .Shader_Read, color, base_mip_level = src)
		backend.image_barrier(encoder, bloom, .General, color, base_mip_level = dst)
		pc := BloomPushConstants {
			src_texture    = texture_index(targets.bloom_textures[src]),
			dst_storage    = StorageImageIndex(STORAGE_SLOT_BLOOM + dst),
			src_texel_size = {1 / f32(src_size.x), 1 / f32(src_size.y)},
			radius         = BLOOM_UPSAMPLE_RADIUS,
		}
		backend.pipeline_push_compute(encoder, &pc)
		dispatch_post(encoder, p.mip_sizes[dst])
	}

	backend.image_barrier(encoder, bloom, .Shader_Read, color, base_mip_level = 0)
}

record_tonemap :: proc(r: ^Recorder, post: ^TonemapPass) {
	targets := r.targets

	pipeline := rec_pipeline(r, .Tonemap)
	pc := TonemapPushConstants {
		hdr_texture    = texture_index(targets.hdr_texture),
		out_storage    = STORAGE_SLOT_DRAW,
		exposure       = post.exposure,
		bloom_texture  = texture_index(targets.bloom_textures[0]),
		bloom_strength = post.bloom_strength,
	}

	encoder := backend.begin_compute_pass(r.cmd)
	backend.pipeline_bind_compute(encoder, pipeline)
	backend.pipeline_push_compute(encoder, &pc)
	dispatch_post(encoder, post.size)
	backend.end_compute_pass(encoder)
}

bloom_levels :: proc(engine: ^Engine, max_levels: u32) -> u32 {
	desc := backend.image_desc(&engine.vk_ctx, engine.render_targets.bloom)
	targets := TargetInfo {
		extent       = engine.render_targets.extent,
		bloom_extent = {desc.extent.width, desc.extent.height},
		bloom_mips   = desc.mip_levels,
	}
	return bloom_level_count(targets, max_levels)
}
