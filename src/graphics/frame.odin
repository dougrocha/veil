package graphics

import "backend"

TargetInfo :: struct {
	extent:       backend.Extent2D,
	bloom_extent: backend.Extent2D,
	bloom_mips:   u32,
}

UploadAddresses :: struct {
	point_lights:    backend.GPUPtr(GpuPointLight),
	spot_lights:     backend.GPUPtr(GpuSpotLight),
	cluster_headers: backend.GPUPtr(ClusterHeader),
	cluster_indices: backend.GPUPtr(u32),
}

// Everything frame_build reads. Pointers are read-only by contract; Odin can't enforce it.
FrameInput :: struct {
	packet:           ^FramePacket,
	history:          ^DrawHistory,
	casters:          ^ShadowCasters,
	cache:            ^ShadowCache,
	models:           ^Pool(Model),
	materials:        ^Pool(Material),
	sky:              CubeIndex,
	sky_mips:         u32,
	targets:          TargetInfo,
	addresses:        UploadAddresses,
	slot:             int,
	frame_count:      u32,
	budget:           FrameBudget,
	cull_readback:    bool,
	cluster_validate: bool,
}

GeometryBuffers :: struct {
	index:     backend.Buffer(u32),
	vertices:  backend.GPUPtr(Vertex),
	materials: backend.GPUPtr(GpuMaterial),
}

RecordTally :: struct {
	draw_calls:     u32,
	indirect_calls: u32,
}

Recorder :: struct {
	ctx:                  ^backend.Context,
	cmd:                  backend.CommandBuffer,
	slot:                 int,
	frame:                ^FrameData,
	prev_frame:           ^FrameData,
	targets:              ^RenderTargets,
	atlas_2d, atlas_cube: backend.Image,
	pipelines:            ^PipelineRegistry,
	geometry:             GeometryBuffers,
	profiler:             ^GpuProfiler,
	overlay:              UploadedOverlay,
	tally:                RecordTally,
}

FrameUploads :: struct {
	scene:        SceneData,
	point_lights: []GpuPointLight,
	spot_lights:  []GpuSpotLight,
	transforms:   []TransformWrite,
	layout:       FrameLayout,
}

rec_pipeline :: #force_inline proc(r: ^Recorder, kind: PipelineKind) -> backend.Pipeline {
	return r.pipelines.pipelines[kind]
}

rec_scene_data :: #force_inline proc(r: ^Recorder) -> backend.GPUPtr(SceneData) {
	return backend.buffer_address(r.ctx, r.frame.scene_data_buffer)
}

// Pure: reads input and writes only its return values. With gpu_cull on, it first tries every view on
// the GPU; if the frame's candidates, outputs or batches overflow the budget, it builds again with the
// CPU filter for main and shadows alike.
frame_build :: proc(input: FrameInput) -> (passes: []Pass, uploads: FrameUploads, shadow_plan: ShadowPlan) {
	if input.packet.settings.gpu_cull {
		cull := cull_builder_make(input.budget)
		cull.candidates = input.history.retained.candidates
		cull.casters = input.history.retained.casters_first
		passes, uploads, shadow_plan = frame_build_passes(input, &cull)
		if !cull.overflow do return
	}
	return frame_build_passes(input, nil)
}

frame_build_passes :: proc(
	input: FrameInput,
	cull: ^CullBuilder,
) -> (
	passes: []Pass,
	uploads: FrameUploads,
	shadow_plan: ShadowPlan,
) {
	list := make([dynamic]Pass, context.temp_allocator)
	settings := input.packet.settings
	layout := layout_builder_make(input.budget)
	if p, ok := particles_pass_build(input.packet); ok do append(&list, p)
	cull_at := len(list)
	main: MainPass
	if cull != nil do main = main_pass_build(input, &layout, cull)
	shadow_plan = shadow_passes_build(input, &layout, cull, &list)
	uploads.scene, uploads.point_lights, uploads.spot_lights = scene_data_build(input, &shadow_plan)
	clusters_enabled := settings.clustered_lighting || settings.cluster_heatmap || input.cluster_validate
	if p, ok := clusters_pass_build(input.packet.camera, clusters_enabled); ok do append(&list, p)
	if cull == nil do main = main_pass_build(input, &layout, nil)
	append(&list, main)
	bloom, tonemap := post_passes_build(input.targets, input.packet.camera.post)
	append(&list, bloom, tonemap)
	append(&list, overlay_pass_build(input.packet.overlay, settings, input.targets.extent))
	if cull != nil && len(cull.runs) > 0 {
		draws := main.opaque.(CullDraws)
		pass := CullPass {
			upload          = cull_builder_finish(cull),
			main_batches    = draws.batch_count,
			main_candidates = draws.candidate_count,
			readback        = input.cull_readback,
		}
		inject_at(&list, cull_at, Pass(pass))
	}
	uploads.transforms = transform_writes(input.history, input.slot)
	uploads.layout = layout_finish(&layout)
	return list[:], uploads, shadow_plan
}
