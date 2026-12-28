package graphics

import "core:math/rand"

import "backend"

@(shader_shared)
Particle :: struct #max_field_align(16) {
	position: Vec4,
	velocity: Vec4,
	color:    Vec4,
}

@(shader_shared)
ParticlePushConstants :: struct #max_field_align(16) {
	scene_data:    backend.GPUPtr(SceneData),
	particles_in:  backend.GPUPtr(Particle),
	particles_out: backend.GPUPtr(Particle),
	delta_time:    f32,
}

FrameData :: struct {
	scene_data_buffer:      backend.Buffer(SceneData),
	point_lights_buffer:    backend.Buffer(GpuPointLight),
	spot_lights_buffer:     backend.Buffer(GpuSpotLight),
	clusters:               ClusterBuffers,
	particle_buffer:        backend.Buffer(Particle),
	transforms_buffer:      backend.Buffer(GpuTransform),
	instance_ids_buffer:    backend.Buffer(u32),
	indirect_buffer:        backend.Buffer(DrawIndexedIndirectCommand),
	cull_candidates:        backend.Buffer(u32),
	cull_runs:              backend.Buffer(GpuCullRun),
	cull_output_ids:        backend.Buffer(u32),
	cull_commands:          backend.Buffer(DrawIndexedIndirectCommand),
	cull_views:             backend.Buffer(GpuCullView),
	cull_readback_ids:      backend.Buffer(u32),
	cull_readback_commands: backend.Buffer(DrawIndexedIndirectCommand),
	cull_readback_batches:  int,
}

#assert(MAX_DRAWS % 64 == 0)

frame_data_create :: proc(engine: ^Engine) {
	// cluster_debug_validate reads these back.
	scene_memory := backend.BufferMemory.Readback if engine.cluster_validate else .Shared
	for i in 0 ..< backend.MAX_FRAMES_IN_FLIGHT {
		engine.frame_data[i].scene_data_buffer = backend.buffer_create(
			SceneData,
			&engine.vk_ctx,
			1,
			{.Uniform},
			scene_memory,
		)
		engine.frame_data[i].point_lights_buffer = backend.buffer_create(
			GpuPointLight,
			&engine.vk_ctx,
			MAX_POINT_LIGHTS,
			{.Storage},
			scene_memory,
		)
		engine.frame_data[i].spot_lights_buffer = backend.buffer_create(
			GpuSpotLight,
			&engine.vk_ctx,
			MAX_SPOT_LIGHTS,
			{.Storage},
			scene_memory,
		)
		engine.frame_data[i].transforms_buffer = backend.buffer_create(
			GpuTransform,
			&engine.vk_ctx,
			MAX_DRAWS,
			{.Storage},
			.Shared,
		)
		engine.frame_data[i].instance_ids_buffer = backend.buffer_create(
			u32,
			&engine.vk_ctx,
			INSTANCE_IDS_START,
			{.Storage},
			.Shared,
		)
		engine.frame_data[i].indirect_buffer = backend.buffer_create(
			DrawIndexedIndirectCommand,
			&engine.vk_ctx,
			MAX_INDIRECT_COMMANDS_PER_FRAME,
			{.Storage, .Indirect},
			.Upload,
		)
		engine.frame_data[i].particle_buffer = backend.buffer_upload(
			&engine.vk_ctx,
			particles_seed(PARTICLE_SEED),
			{.Storage, .Vertex},
		)
		engine.frame_data[i].cull_candidates = backend.buffer_create(
			u32,
			&engine.vk_ctx,
			INSTANCE_IDS_START,
			{.Storage},
			.Shared,
		)
		engine.frame_data[i].cull_runs = backend.buffer_create(
			GpuCullRun,
			&engine.vk_ctx,
			MAX_INDIRECT_COMMANDS_PER_FRAME,
			{.Storage},
			.Shared,
		)
		engine.frame_data[i].cull_output_ids = backend.buffer_create(
			u32,
			&engine.vk_ctx,
			INSTANCE_IDS_START,
			{.Storage, .Transfer_Src},
			.Gpu,
		)
		engine.frame_data[i].cull_commands = backend.buffer_create(
			DrawIndexedIndirectCommand,
			&engine.vk_ctx,
			MAX_INDIRECT_COMMANDS_PER_FRAME,
			{.Storage, .Indirect, .Transfer_Src},
			.Gpu,
		)
		engine.frame_data[i].cull_readback_commands = backend.buffer_create(
			DrawIndexedIndirectCommand,
			&engine.vk_ctx,
			MAX_INDIRECT_COMMANDS_PER_FRAME,
			{.Transfer_Dst},
			.Readback,
		)
		if engine.gpu_cull_validate {
			engine.frame_data[i].cull_readback_ids = backend.buffer_create(
				u32,
				&engine.vk_ctx,
				INSTANCE_IDS_START,
				{.Transfer_Dst},
				.Readback,
			)
		}
		engine.frame_data[i].cull_views = backend.buffer_create(
			GpuCullView,
			&engine.vk_ctx,
			MAX_CULL_VIEWS,
			{.Storage},
			.Shared,
		)
	}
	cluster_buffers_create(engine)
}

// Only for the slot of the frame being built: the GPU may still read the other one.
instance_buffers_grow :: proc(ctx: ^backend.Context, frame: ^FrameData, layout: ^FrameLayout, passes: []Pass) {
	backend.buffer_grow(ctx, &frame.instance_ids_buffer, len(layout.instance_ids))
	cull, ok := pass_find(passes, CullPass)
	if !ok do return
	backend.buffer_grow(ctx, &frame.cull_candidates, len(cull.upload.candidates))
	backend.buffer_grow(ctx, &frame.cull_output_ids, int(cull.outputs))
	if cull.readback do backend.buffer_grow(ctx, &frame.cull_readback_ids, int(cull.main_candidates))
}

frame_data_destroy :: proc(engine: ^Engine) {
	for &res in engine.frame_data {
		backend.buffer_destroy(&engine.vk_ctx, res.scene_data_buffer)
		backend.buffer_destroy(&engine.vk_ctx, res.point_lights_buffer)
		backend.buffer_destroy(&engine.vk_ctx, res.spot_lights_buffer)
		backend.buffer_destroy(&engine.vk_ctx, res.particle_buffer)
		backend.buffer_destroy(&engine.vk_ctx, res.transforms_buffer)
		backend.buffer_destroy(&engine.vk_ctx, res.instance_ids_buffer)
		backend.buffer_destroy(&engine.vk_ctx, res.indirect_buffer)
		backend.buffer_destroy(&engine.vk_ctx, res.cull_candidates)
		backend.buffer_destroy(&engine.vk_ctx, res.cull_runs)
		backend.buffer_destroy(&engine.vk_ctx, res.cull_output_ids)
		backend.buffer_destroy(&engine.vk_ctx, res.cull_commands)
		backend.buffer_destroy(&engine.vk_ctx, res.cull_views)
		if backend.buffer_is_valid(&engine.vk_ctx, res.cull_readback_ids) do backend.buffer_destroy(&engine.vk_ctx, res.cull_readback_ids)
		if backend.buffer_is_valid(&engine.vk_ctx, res.cull_readback_commands) do backend.buffer_destroy(&engine.vk_ctx, res.cull_readback_commands)
	}
	cluster_buffers_destroy(engine)
}

PARTICLE_SEED :: 0x7e11

particles_seed :: proc(seed: u64, allocator := context.temp_allocator) -> []Particle {
	state := rand.create(seed)
	gen := rand.default_random_generator(&state)
	particles := make([]Particle, PARTICLE_COUNT, allocator)
	for &p in particles {
		x := rand.float32(gen) * 20.0 - 10.0
		y := rand.float32(gen) * 15.0
		z := rand.float32(gen) * 20.0 - 10.0
		p.position = {x, y, z, 1.0}
		p.velocity = {0, -(rand.float32(gen) * 4.0 + 3.0), 0, 0}
		brightness := rand.float32(gen) * 0.3 + 0.7
		p.color = {brightness * 0.6, brightness * 0.8, brightness, 0.8}
	}
	return particles
}
