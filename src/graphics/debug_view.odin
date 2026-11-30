package graphics

import "backend"

@(shader_shared)
DebugViewMode :: enum u32 {
	Texture_2D,
	Shadow_Cube_Face,
	Shadow_2D,
	Cluster_Heatmap,
}

@(shader_shared)
DebugViewPushConstants :: struct #max_field_align(16) {
	mode:       DebugViewMode,
	index:      u32,
	face:       u32,
	scene_data: backend.GPUPtr(SceneData),
}

MAX_DEBUG_VIEWS :: 64

DebugViewRequest :: struct {
	mode:  DebugViewMode,
	index: u32,
	face:  u32,
	rect:  Rect2D,
}
