package graphics

import "backend"

// Shaders read ids[SV_InstanceID + SV_StartInstanceLocation] because Slang drops the Vulkan base instance
// from SV_InstanceID.

@(shader_shared)
INSTANCE_MATERIAL_BITS :: 14
@(shader_shared)
INSTANCE_MATERIAL_MASK :: (1 << INSTANCE_MATERIAL_BITS) - 1
@(shader_shared)
INSTANCE_DRAW_ID_SHIFT :: INSTANCE_MATERIAL_BITS
@(shader_shared)
INSTANCE_DRAW_ID_BITS :: 15

instance_id_pack :: #force_inline proc(draw_id: u32, material: MaterialHandle) -> u32 {
	return (draw_id << u32(INSTANCE_DRAW_ID_SHIFT)) | u32(material.index)
}

@(shader_shared)
DrawIndexedIndirectCommand :: struct #max_field_align(16) {
	index_count:    u32,
	instance_count: u32,
	first_index:    u32,
	vertex_offset:  i32,
	first_instance: u32,
}

#assert(size_of(DrawIndexedIndirectCommand) == 20)

#assert(MAX_DRAWS <= 1 << INSTANCE_DRAW_ID_BITS)
#assert(MAX_MATERIALS < 1 << INSTANCE_MATERIAL_BITS)

MAX_INSTANCE_IDS :: MAX_DRAWS * (1 + MAX_SHADOW_2D_SLOTS + MAX_POINT_SHADOW_LIGHTS * 6)
MAX_INDIRECT_COMMANDS_PER_FRAME :: 64 * 1024
GPU_CULL_BATCH_CANDIDATES :: 1024
// The test dispatch uses one workgroup row per batch, so a frame's batches must fit maxComputeWorkGroupCount[1].
GPU_CULL_MAX_BATCHES :: 65535
MAX_CULL_VIEWS :: 1 + MAX_SHADOW_2D_SLOTS + MAX_POINT_SHADOW_LIGHTS * 6

@(shader_shared)
GpuCullView :: struct #max_field_align(16) {
	skip_near: u32,
	_pad:      [3]u32,
	planes:    [6]Vec4,
}

@(shader_shared)
GpuCullRun :: struct #max_field_align(16) {
	first_candidate: u32,
	candidate_count: u32,
	first_output:    u32,
	view_index:      u32,
	first_index:     u32,
	vertex_offset:   i32,
	index_count:     u32,
	_reserved:       u32,
	bounds_center:   Vec4,
	bounds_extents:  Vec4,
}

@(shader_shared)
GpuCullPushConstants :: struct #max_field_align(16) {
	candidates:    backend.GPUPtr(u32),
	runs:          backend.GPUPtr(GpuCullRun),
	transforms:    backend.GPUPtr(GpuTransform),
	views:         backend.GPUPtr(GpuCullView),
	output_ids:    backend.GPUPtr(u32),
	commands:      backend.GPUPtr(DrawIndexedIndirectCommand),
	run_count:     u32,
	init_commands: u32,
}
