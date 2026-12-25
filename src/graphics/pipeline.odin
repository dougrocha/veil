package graphics

import "core:fmt"
import zt "../ztrace"
import "core:log"
import "core:os"
import "core:strconv"
import "core:thread"

import "backend"

PipelineRegistry :: struct {
	pipelines: [PipelineKind]backend.Pipeline,
	shaders:   [PipelineKind]backend.Shader,
}

// The modules the app compiles at startup, with the entry points its pipelines take from each.
pipeline_shaders :: proc() -> map[string][dynamic]backend.ShaderEntryPoint {
	uses := make(map[string][dynamic]backend.ShaderEntryPoint, context.temp_allocator)
	for spec in PIPELINE_SPECS {
		entries, found := uses[spec.shader]
		if !found do entries = make([dynamic]backend.ShaderEntryPoint, context.temp_allocator)
		switch spec.stage {
		case .Graphics:
			add_entry(&entries, {VERTEX_ENTRY, .Vertex})
			add_entry(&entries, {spec_fragment_entry(spec), .Fragment})
		case .Depth_Only:
			add_entry(&entries, {VERTEX_ENTRY, .Vertex})
		case .Compute:
			add_entry(&entries, {COMPUTE_MAIN, .Compute})
		}
		uses[spec.shader] = entries
	}
	return uses
}

pipelines_create :: proc(engine: ^Engine) -> (ok: bool) {
	reg := &engine.pipeline_registry

	shaders := make(map[string]backend.Shader, context.temp_allocator)
	for name, entries in pipeline_shaders() {
		shaders[name] = shader_load(engine, name, entries[:]) or_return
		zt.mark(name)
	}

	if v, threaded := os.lookup_env("VEIL_PIPE_THREADS", context.temp_allocator); threaded {
		n, _ := strconv.parse_int(v)
		for spec, kind in PIPELINE_SPECS do reg.shaders[kind] = shaders[spec.shader]
		pool: thread.Pool
		thread.pool_init(&pool, context.allocator, n)
		for _, kind in PIPELINE_SPECS {
			thread.pool_add_task(&pool, context.allocator, proc(t: thread.Task) {
				engine := (^Engine)(t.data)
				kind := PipelineKind(t.user_index)
				engine.pipeline_registry.pipelines[kind] = pipeline_build(engine, kind)
			}, engine, int(kind))
		}
		thread.pool_start(&pool)
		thread.pool_finish(&pool)
		zt.mark("all pipelines, threaded")
		return true
	}
	for spec, kind in PIPELINE_SPECS {
		reg.shaders[kind] = shaders[spec.shader]
		reg.pipelines[kind] = pipeline_build(engine, kind)
		zt.mark(fmt.aprintf("pipe %v", kind))
	}
	return true
}

@(private = "file")
add_entry :: proc(entries: ^[dynamic]backend.ShaderEntryPoint, entry: backend.ShaderEntryPoint) {
	for existing in entries^ do if existing.name == entry.name do return
	append(entries, entry)
}

@(private = "file")
pipeline_build :: proc(engine: ^Engine, kind: PipelineKind) -> backend.Pipeline {
	spec := PIPELINE_SPECS[kind]
	shader := engine.pipeline_registry.shaders[kind]
	switch spec.stage {
	case .Graphics:
		stages := [2]backend.ShaderStageDesc {
			{shader = shader, entry = VERTEX_ENTRY},
			{shader = shader, entry = spec_fragment_entry(spec)},
		}
		desc := graphics_pipeline_desc(&engine.vk_ctx, spec)
		return backend.pipeline_create(&engine.vk_ctx, desc, stages[:])
	case .Depth_Only:
		stages := [1]backend.ShaderStageDesc{{shader = shader, entry = VERTEX_ENTRY}}
		desc := graphics_pipeline_desc(&engine.vk_ctx, spec)
		return backend.pipeline_create(&engine.vk_ctx, desc, stages[:])
	case .Compute:
		return backend.pipeline_create_compute(&engine.vk_ctx, {shader = shader, entry = COMPUTE_MAIN})
	}
	unreachable()
}

pipeline_get :: #force_inline proc(engine: ^Engine, kind: PipelineKind) -> backend.Pipeline {
	return engine.pipeline_registry.pipelines[kind]
}

pipelines_rebuild_for_shader :: proc(engine: ^Engine, shader: backend.Shader) -> (shadow_rebuilt: bool) {
	reg := &engine.pipeline_registry
	for kind in PipelineKind {
		if reg.shaders[kind] != shader do continue
		backend.pipeline_destroy(&engine.vk_ctx, reg.pipelines[kind])
		reg.pipelines[kind] = pipeline_build(engine, kind)
		if kind == .Shadow || kind == .Shadow_Directional || kind == .Shadow_Directional_Masked do shadow_rebuilt = true
		log.infof("Rebuilt pipeline: %v", kind)
	}
	return
}

pipelines_destroy :: proc(engine: ^Engine) {
	for pipeline in engine.pipeline_registry.pipelines do backend.pipeline_destroy(&engine.vk_ctx, pipeline)
}
