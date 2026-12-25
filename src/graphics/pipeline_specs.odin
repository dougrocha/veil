package graphics

import "backend"

PipelineKind :: enum u8 {
	Shadow,
	Shadow_Directional,
	Shadow_Directional_Masked,
	Shadow_Local,
	Shadow_Local_Masked,
	Mesh,
	Mesh_Transparent,
	Mesh_Double_Sided,
	Mesh_Transparent_Double_Sided,
	Mesh_Masked,
	Mesh_Masked_Double_Sided,
	Skybox,
	UI,
	Particle,
	Debug_View,
	Debug_Line,
	Debug_Line_Overlay,
	Debug_Sector,
	Particle_Simulate,
	Gpu_Cull,
	Tonemap,
	Bloom_Down,
	Bloom_Up,
	Clusters,
}

PipelineStage :: enum u8 {
	Graphics,
	Depth_Only,
	Compute,
}

TargetLayout :: enum u8 {
	Main,
	Overlay,
	Shadow,
}

PipelineSpec :: struct {
	shader:   string,
	fragment: string,
	stage:    PipelineStage,
	targets:  TargetLayout,
	topology: backend.Topology,
	cull:     backend.CullMode,
	blend:    backend.BlendMode,
	depth:    backend.DepthState,
}

@(rodata)
PIPELINE_SPECS := [PipelineKind]PipelineSpec {
	.Shadow = {
		shader = "shadow",
		targets = .Shadow,
		cull = .None,
		depth = {test = true, write = true, bias = true, compare = .LessOrEqual},
	},
	.Shadow_Directional = {
		shader = "shadow",
		stage = .Depth_Only,
		targets = .Shadow,
		cull = .None,
		depth = {test = true, write = true, bias = true, clamp = true, compare = .LessOrEqual},
	},
	.Shadow_Directional_Masked = {
		shader = "shadow",
		fragment = FRAGMENT_MASKED,
		targets = .Shadow,
		cull = .None,
		depth = {test = true, write = true, bias = true, clamp = true, compare = .LessOrEqual},
	},
	.Shadow_Local = {
		shader = "shadow",
		stage = .Depth_Only,
		targets = .Shadow,
		cull = .None,
		depth = {test = true, write = true, compare = .LessOrEqual},
	},
	.Shadow_Local_Masked = {
		shader = "shadow",
		fragment = FRAGMENT_MASKED,
		targets = .Shadow,
		cull = .None,
		depth = {test = true, write = true, compare = .LessOrEqual},
	},
	.Mesh = {shader = "mesh", targets = .Main, depth = {test = true, write = true, compare = .LessOrEqual}},
	.Mesh_Transparent = {shader = "mesh", targets = .Main, blend = .Alpha, depth = {test = true, compare = .Less}},
	.Mesh_Double_Sided = {
		shader = "mesh",
		targets = .Main,
		cull = .None,
		depth = {test = true, write = true, compare = .LessOrEqual},
	},
	.Mesh_Transparent_Double_Sided = {
		shader = "mesh",
		targets = .Main,
		cull = .None,
		blend = .Alpha,
		depth = {test = true, compare = .Less},
	},
	.Mesh_Masked = {
		shader = "mesh",
		fragment = FRAGMENT_MASKED,
		targets = .Main,
		depth = {test = true, write = true, compare = .LessOrEqual},
	},
	.Mesh_Masked_Double_Sided = {
		shader = "mesh",
		fragment = FRAGMENT_MASKED,
		targets = .Main,
		cull = .None,
		depth = {test = true, write = true, compare = .LessOrEqual},
	},
	.Skybox = {shader = "skybox", targets = .Main, cull = .None, depth = {test = true, compare = .LessOrEqual}},
	.UI = {shader = "ui", targets = .Overlay, cull = .None, blend = .Alpha},
	.Particle = {shader = "particle", targets = .Main, topology = .Points, cull = .None, blend = .Alpha},
	.Debug_View = {shader = "debug_view", targets = .Overlay, cull = .None, blend = .Alpha},
	.Debug_Line = {
		shader = "line",
		targets = .Main,
		cull = .None,
		depth = {test = true, write = true, compare = .Less},
	},
	.Debug_Line_Overlay = {shader = "line", targets = .Main, cull = .None, blend = .Alpha},
	.Debug_Sector = {shader = "sector", targets = .Main, cull = .None, blend = .Alpha},
	.Particle_Simulate = {shader = "particle", stage = .Compute},
	.Gpu_Cull = {shader = "gpu_cull", stage = .Compute},
	.Tonemap = {shader = "tonemap", stage = .Compute},
	.Bloom_Down = {shader = "bloom_down", stage = .Compute},
	.Bloom_Up = {shader = "bloom_up", stage = .Compute},
	.Clusters = {shader = "clusters", stage = .Compute},
}

spec_fragment_entry :: proc(spec: PipelineSpec) -> string {
	return spec.fragment if spec.fragment != "" else FRAGMENT_MAIN
}

target_layout :: proc(ctx: ^backend.Context, targets: TargetLayout) -> backend.AttachmentLayout {
	switch targets {
	case .Main:
		return {
			color = {0 = backend.DRAW_FORMAT},
			color_count = 1,
			depth = backend.DEPTH_FORMAT,
			samples = backend.limits(ctx).msaa_samples,
		}
	case .Overlay:
		return {color = {0 = backend.DRAW_FORMAT}, color_count = 1, samples = 1}
	case .Shadow:
		return {depth = SHADOW_DEPTH_FORMAT, samples = 1}
	}
	unreachable()
}

graphics_pipeline_desc :: proc(ctx: ^backend.Context, spec: PipelineSpec) -> backend.GraphicsPipelineDesc {
	return {
		attachments = target_layout(ctx, spec.targets),
		topology = spec.topology,
		cull = spec.cull,
		blend = spec.blend,
		depth = spec.depth,
	}
}
