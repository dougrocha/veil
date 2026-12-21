package graphics

import "core:mem/virtual"
import "core:time"

import "backend"

@(shader_shared)
PARTICLE_GROUP_SIZE :: 256
PARTICLE_COUNT :: 8192

Rect2D :: struct {
	offset: [2]i32,
	extent: [2]u32,
}

Extent2D :: backend.Extent2D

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

EngineConfig :: struct {
	present_mode: PresentMode,
}

LightTypes :: bit_set[LightType;u32]

LIGHT_TYPES_ALL :: LightTypes{.Directional, .Spot, .Point}

RenderSettings :: struct {
	shadows:            bool,
	lights:             LightTypes,
	cascade_colors:     bool,
	particles:          bool,
	gpu_cull:           bool,
	clustered_lighting: bool,
	cluster_heatmap:    bool,
}

RENDER_SETTINGS_DEFAULT :: RenderSettings {
	clustered_lighting = true,
	shadows            = true,
	gpu_cull           = true,
	lights             = LIGHT_TYPES_ALL,
}
