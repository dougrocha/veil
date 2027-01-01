package graphics

import "core:log"
import "core:mem/virtual"
import "core:time"

import sdl "vendor:sdl3"

import "backend"

Engine :: struct {
	vk_ctx:                   backend.Context,
	surface:                  backend.Surface,
	swapchain:                backend.Swapchain,
	render_targets:           RenderTargets,
	shader_system:            ShaderSystem,
	pipeline_registry:        PipelineRegistry,
	frame_data:               [backend.MAX_FRAMES_IN_FLIGHT]FrameData,
	shadows:                  Shadows,
	gpu_profiler:             GpuProfiler,
	frame_dump:               FrameDump,
	bench:                    Bench,
	line_renderer:            LineRenderer,
	ui_renderer:              UIRenderer,
	model_system:             ModelSystem,
	prev_draws:               DrawHistory,
	opaque_runs:              OpaqueRuns,
	material_system:          MaterialSystem,
	texture_system:           TextureSystem,
	frame_count:              u32,
	gpu_cull_validate:        bool,
	gpu_cull_validated:       bool,
	instance_overflow_warned: bool,
	last_render:              time.Tick,
	stats:                    Stats,
	config:                   EngineConfig,
	cluster_validate:         bool,
	frame_arena:              virtual.Arena,
}

PresentMode :: backend.PresentMode
Msaa :: backend.Msaa

EngineConfig :: struct {
	present_mode:          PresentMode,
	msaa:                  Msaa,
	app_textures:          u32, // FramePacket.app_draw needs at least one
	uncompressed_textures: bool,
}

@(shader_shared)
SkyboxPushConstants :: struct #max_field_align(16) {
	scene_data: backend.GPUPtr(SceneData),
}

// Init failure is fatal: on false the caller exits without engine_destroy and the OS and
// driver reclaim whatever was created. Don't retry or keep running after a failed create.
engine_create :: proc(
	engine: ^Engine,
	window: ^sdl.Window,
	width, height: u32,
	config := EngineConfig{},
) -> (
	ok: bool,
) {
	if err := virtual.arena_init_growing(&engine.frame_arena); err != nil {
		log.errorf("Failed to create engine frame arena: %v", err)
		return false
	}
	engine.config = config
	frame_dump_init(engine)
	bench_init(engine)
	debug_env_init(engine)

	device_create(engine, window) or_return
	assets_create(engine) or_return
	renderer_create(engine, width, height) or_return

	return true
}

engine_destroy :: proc(self: ^Engine) {
	texture_loads_cancel(self)
	backend.device_wait_idle(&self.vk_ctx)

	renderer_destroy(self)
	assets_destroy(self)
	device_destroy(self)

	frame_dump_destroy(self)
	virtual.arena_destroy(&self.frame_arena)
}

@(private = "file")
device_create :: proc(engine: ^Engine, window: ^sdl.Window) -> bool {
	ctx := &engine.vk_ctx
	backend.instance_init(ctx, sdl_instance_desc()) or_return
	engine.surface = sdl_surface_create(ctx, window) or_return
	return backend.device_init(
		ctx,
		{
			profile = .Engine,
			present_to = engine.surface,
			msaa = engine.config.msaa,
			mutable_swapchain = engine.config.app_textures > 0,
		},
	)
}

@(private = "file")
device_destroy :: proc(engine: ^Engine) {
	backend.surface_destroy(&engine.vk_ctx, engine.surface)
	backend.context_destroy(&engine.vk_ctx)
}

@(private = "file")
assets_create :: proc(engine: ^Engine) -> bool {
	// The cube array and the 2 fixed depth slots count against the same per-stage sampled-image limit.
	limits := backend.limits(&engine.vk_ctx)
	max_bindless_textures := min(
		MAX_TEXTURES,
		limits.max_bindless_textures_per_stage - BINDLESS_CUBE_COUNT - 2 - engine.config.app_textures,
	)

	shader_system_create(engine, max_bindless_textures) or_return
	texture_system_create(engine, {max_textures_count = max_bindless_textures - 1})
	material_system_create(engine, {max_material_count = MAX_MATERIALS})
	model_system_create(engine)
	return true
}

@(private = "file")
assets_destroy :: proc(engine: ^Engine) {
	model_system_destroy(engine)
	material_system_destroy(engine)
	texture_system_destroy(engine)
	shader_system_destroy(engine)
}

@(private = "file")
renderer_create :: proc(engine: ^Engine, width, height: u32) -> bool {
	shadows_create(&engine.vk_ctx, &engine.shadows)
	render_targets_create(engine, width, height) or_return
	frame_data_create(engine)
	draw_history_create(&engine.prev_draws)
	gpu_profiler_create(engine)

	pipelines_create(engine) or_return
	line_renderer_create(engine) or_return
	ui_renderer_create(engine)
	return true
}

@(private = "file")
renderer_destroy :: proc(engine: ^Engine) {
	ui_renderer_destroy(engine)
	line_renderer_destroy(engine)
	pipelines_destroy(engine)

	gpu_profiler_destroy(engine)
	draw_history_destroy(&engine.prev_draws)
	opaque_runs_destroy(&engine.opaque_runs)
	frame_data_destroy(engine)
	render_targets_destroy(engine)
	shadows_destroy(&engine.vk_ctx, &engine.shadows)
}

// Draws packet from its camera. width/height: the window's drawable size this frame; used when
// the swapchain must be recreated.
engine_render :: proc(engine: ^Engine, packet: ^FramePacket, width, height: u32) -> bool {
	texture_loads_update(engine)
	context.temp_allocator = virtual.arena_allocator(&engine.frame_arena)
	defer free_all(context.temp_allocator)
	defer stats_memory_sample(engine)
	frame_ms: f64
	if engine.last_render != {} do frame_ms = tick_ms(engine.last_render)
	engine.last_render = time.tick_now()
	draw_history_sync(&engine.prev_draws, &engine.model_system.models, packet.draws, packet.changed)

	wait_start := time.tick_now()
	shadows_fit(&engine.vk_ctx, &engine.shadows, packet)
	cmd, ok := render_targets_begin_frame(engine, width, height)
	if !ok do return false

	engine.frame_count += 1
	gpu_profiler_collect(engine)
	gpu_cull_collect(engine)
	wait_ms := tick_ms(wait_start)
	record_start := time.tick_now()

	shader_poll_hotreload(engine)
	build_start := time.tick_now()
	shadow_casters_sync(&engine.shadows.casters, draw_input(engine), engine.prev_draws.changes[:])
	opaque_runs_sync(&engine.opaque_runs, draw_input(engine), engine.prev_draws.changes[:], packet.settings.gpu_cull)
	passes, uploads, shadow_plan := frame_build(frame_input(engine, packet))
	counters := passes_counters(passes, &shadow_plan, &uploads.layout)
	if uploads.layout.dropped_runs > 0 {
		if !engine.instance_overflow_warned do log.errorf("instance id list full (%d); dropping draws", MAX_INSTANCE_IDS)
		engine.instance_overflow_warned = true
	}
	build_ms := tick_ms(build_start)
	upload_start := time.tick_now()
	instance_buffers_grow(engine, &uploads.layout, passes)
	recorder := recorder_make(engine, cmd)
	frame_upload(&recorder, &uploads, passes, &engine.line_renderer, &engine.ui_renderer)
	upload_ms := tick_ms(upload_start)
	frame_record(&recorder, passes, counters, engine.frame_count)
	app_draw_record(&recorder, &engine.swapchain, packet.app_draw)
	record_ms := tick_ms(record_start)
	submit_start := time.tick_now()

	frame_slot := backend.frame_slot(&engine.vk_ctx)
	render_targets_end_frame(engine, cmd, packet.app_draw.record != nil)
	if _, has_clusters := pass_find(passes, ClustersPass); has_clusters {
		cluster_debug_report_overflow(engine, frame_slot)
	}
	frame_commit(engine, packet, recorder.slot, passes, &shadow_plan, counters)
	timings := CpuTimings {
		frame  = frame_ms,
		wait   = wait_ms,
		record = record_ms,
		build  = build_ms,
		upload = upload_ms,
		submit = tick_ms(submit_start),
	}
	if frame_ms > 0 do stats_add_timings(engine, timings)
	if bench_add_frame(&engine.bench, timings, counters) {
		vram_used, _ := backend.memory_budget(&engine.vk_ctx)
		memory := BenchMemory{vram_used, engine.swapchain.extent, backend.limits(&engine.vk_ctx).msaa_samples}
		log.info(bench_report(&engine.bench, memory, context.temp_allocator))
		quit := sdl.Event {
			type = .QUIT,
		}
		_ = sdl.PushEvent(&quit)
	}

	if engine.frame_dump.enabled {
		backend.device_wait_idle(&engine.vk_ctx)
		if _, has_clusters := pass_find(passes, ClustersPass); has_clusters do cluster_debug_validate(engine, frame_slot)
		pick_test_run(engine, packet)
		if frame_dump_capture(engine) {
			quit := sdl.Event {
				type = .QUIT,
			}
			_ = sdl.PushEvent(&quit)
		}
	}
	if cull, ok := pass_find(passes, CullPass); ok && cull.readback && !engine.gpu_cull_validated {
		backend.device_wait_idle(&engine.vk_ctx)
		gpu_cull_validate_frame(engine, packet, recorder.slot, cull)
		engine.gpu_cull_validated = true
	}
	return true
}

draw_input :: proc(engine: ^Engine) -> DrawInput {
	return {
		draws = draw_history_live(&engine.prev_draws),
		models = &engine.model_system.models,
		materials = &engine.material_system.materials,
	}
}

current_frame_data :: #force_inline proc(engine: ^Engine) -> ^FrameData {
	return &engine.frame_data[backend.frame_slot(&engine.vk_ctx)]
}

gpu_cull_validate_frame :: proc(engine: ^Engine, packet: ^FramePacket, slot: int, cull: ^CullPass) {
	if cull.main_batches == 0 do return
	frame := &engine.frame_data[slot]
	commands := make([]DrawIndexedIndirectCommand, int(cull.main_batches), context.temp_allocator)
	ids := make([]u32, int(cull.main_candidates), context.temp_allocator)
	backend.buffer_read(&engine.vk_ctx, frame.cull_readback_commands, commands)
	if len(ids) > 0 do backend.buffer_read(&engine.vk_ctx, frame.cull_readback_ids, ids)
	frustum := frustum_create_from_camera(&packet.camera, render_aspect(engine))
	candidate_runs := build_draw_list(draw_input(engine), frustum, packet.camera.position, true).opaque
	cpu_runs := build_draw_list(draw_input(engine), frustum, packet.camera.position).opaque
	gpu_cull_report_log(gpu_cull_compare(candidate_runs, cpu_runs, commands, ids))
}

frame_input :: proc(engine: ^Engine, packet: ^FramePacket) -> FrameInput {
	slot := backend.frame_slot(&engine.vk_ctx)
	buffers := &engine.frame_data[slot]
	bloom := backend.image_desc(&engine.vk_ctx, engine.render_targets.bloom)
	sky := engine.texture_system.defaults[.Black_Cube]
	sky_mips: u32
	if cube, ok := packet.background.(TextureHandle); ok {
		sky = cube
		sky_mips = backend.image_desc(&engine.vk_ctx, pool_get(&engine.texture_system.textures, cube).image).mip_levels
	}
	return {
		packet = packet,
		history = &engine.prev_draws,
		opaque_runs = &engine.opaque_runs,
		casters = &engine.shadows.casters,
		cache = &engine.shadows.cache,
		models = &engine.model_system.models,
		materials = &engine.material_system.materials,
		sky = texture_cube_slot(engine, sky),
		sky_mips = sky_mips,
		targets = {
			extent = render_extent(engine),
			bloom_extent = {bloom.extent.width, bloom.extent.height},
			bloom_mips = bloom.mip_levels,
		},
		addresses = {
			point_lights = backend.buffer_address(&engine.vk_ctx, buffers.point_lights_buffer),
			spot_lights = backend.buffer_address(&engine.vk_ctx, buffers.spot_lights_buffer),
			cluster_headers = backend.buffer_address(&engine.vk_ctx, buffers.clusters.headers),
			cluster_indices = backend.buffer_address(&engine.vk_ctx, buffers.clusters.indices),
		},
		slot = slot,
		frame_count = engine.frame_count,
		budget = FRAME_BUDGET_DEFAULT,
		cull_readback = engine.gpu_cull_validate,
		cluster_validate = engine.cluster_validate,
	}
}

recorder_make :: proc(engine: ^Engine, cmd: backend.CommandBuffer) -> Recorder {
	slot := backend.frame_slot(&engine.vk_ctx)
	prev := (slot + backend.MAX_FRAMES_IN_FLIGHT - 1) % backend.MAX_FRAMES_IN_FLIGHT
	return {
		ctx = &engine.vk_ctx,
		cmd = cmd,
		slot = slot,
		frame = &engine.frame_data[slot],
		prev_frame = &engine.frame_data[prev],
		targets = &engine.render_targets,
		atlas_2d = engine.shadows.atlas_2d.image,
		atlas_cube = engine.shadows.point_atlas.image,
		pipelines = &engine.pipeline_registry,
		geometry = {
			index = engine.model_system.index_buffer,
			vertices = backend.buffer_address(&engine.vk_ctx, engine.model_system.vertex_buffer),
			materials = backend.buffer_address(&engine.vk_ctx, engine.material_system.buffer),
		},
		profiler = &engine.gpu_profiler,
	}
}

frame_record :: proc(r: ^Recorder, passes: []Pass, counters: FrameCounters, frame_count: u32) {
	gpu_profiler_reset(r, frame_count)
	scope := gpu_scope_begin(r, "frame")
	passes_record(r, passes)
	gpu_scope_end(r, scope)
	when ODIN_DEBUG {
		assert(r.tally.draw_calls == counters.draw_calls, "planned and recorded draw counts differ")
		assert(r.tally.indirect_calls == counters.indirect_calls, "planned and recorded indirect counts differ")
	}
}

app_draw_record :: proc(r: ^Recorder, swapchain: ^backend.Swapchain, app_draw: AppDraw) {
	if app_draw.record == nil do return
	target := backend.frame_blit(r.cmd, swapchain, r.targets.draw)
	scope := gpu_scope_begin(r, "app")
	app_draw.record(app_draw.user, r.cmd, target)
	gpu_scope_end(r, scope)
}

frame_commit :: proc(
	engine: ^Engine,
	packet: ^FramePacket,
	slot: int,
	passes: []Pass,
	plan: ^ShadowPlan,
	counters: FrameCounters,
) {
	shadow_cache_commit(&engine.shadows.cache, plan, packet.lights)
	draw_history_commit(&engine.prev_draws, slot)
	engine.stats.last = counters
	engine.frame_data[slot].cull_readback_batches = 0
	if cull, ok := pass_find(passes, CullPass); ok do engine.frame_data[slot].cull_readback_batches = int(cull.main_batches)
}

gpu_cull_collect :: proc(engine: ^Engine) {
	frame := current_frame_data(engine)
	batch_count := frame.cull_readback_batches
	frame.cull_readback_batches = 0
	engine.stats.gpu_visible = {}
	if batch_count == 0 do return
	commands := make([]DrawIndexedIndirectCommand, batch_count, context.temp_allocator)
	backend.buffer_read(&engine.vk_ctx, frame.cull_readback_commands, commands)
	engine.stats.gpu_visible = gpu_visible_sum(commands)
}
