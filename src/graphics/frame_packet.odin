package graphics

import "backend"

// The window's image is sRGB. The app writes to it as UNORM, or its already encoded colors would be encoded twice.
APP_DRAW_FORMAT :: backend.Format.Bgra8_Unorm

AppDraw :: struct {
	record: proc(user: rawptr, cmd: backend.CommandBuffer, target: backend.Image),
	user:   rawptr,
}

Background :: union #no_nil {
	Vec4,
	TextureHandle,
}

// Everything one engine_render call draws. Borrowed for the call. The renderer remembers the draws of the last
// packet and reads only the changed ones, so every packet must reach engine_render, in order.
FramePacket :: struct {
	time:       f32, // game time in seconds; the game decides pause, slow motion and fixed steps
	delta_time: f32,
	draws:      []Draw, // by draw id, at most MAX_DRAWS; an id without a model, or past the end, draws nothing
	changed:    []u32, // the ids whose draw may differ from the last packet, each once
	camera:     Camera, // world space: position, front, up and right are final
	lights:     ^LightData,
	background: Background,
	settings:   RenderSettings,
	overlay:    ^Overlay,
	app_draw:   AppDraw,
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

// One model to draw. Its place in FramePacket.draws is its id, which names the same object across frames, so
// the renderer can tell what moved, appeared or went away; the game uses its entity slot.
Draw :: struct {
	model:        ModelHandle,
	world:        Mat4x4,
	casts_shadow: bool,
}

MAX_DRAWS :: 32768
