package graphics

Background :: union #no_nil {
	Vec4,
	TextureHandle,
}

// Everything one engine_render call draws, rebuilt by the game every frame. Borrowed for the call.
FramePacket :: struct {
	time:       f32, // game time in seconds; the game decides pause, slow motion and fixed steps
	delta_time: f32,
	draws:      []Draw,
	changed:    ^[dynamic]u32,
	camera:     Camera, // world space: position, front, up and right are final
	lights:     ^LightData,
	background: Background,
	settings:   RenderSettings,
	overlay:    ^Overlay,
}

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

// One model to draw. id names the same object across frames, so the renderer can tell what moved,
// appeared or went away; the game uses its entity slot. Ids are unique within a packet.
Draw :: struct {
	id:           u32, // < MAX_DRAWS
	model:        ModelHandle,
	world:        Mat4x4,
	casts_shadow: bool,
}

MAX_DRAWS :: 32768
