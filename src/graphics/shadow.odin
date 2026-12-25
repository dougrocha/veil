package graphics

import "core:log"
import "core:math"
import "core:math/linalg"
import "core:os"

import "backend"

@(shader_shared)
MAX_POINT_SHADOW_LIGHTS :: 8
@(shader_shared)
SHADOW_MAP_CASCADE_COUNT :: 4
@(shader_shared)
POINT_SHADOW_MAP_SIZE :: 1024
@(shader_shared)
MAX_SHADOW_2D_SLOTS :: (MAX_DIRECTIONAL_LIGHTS * SHADOW_MAP_CASCADE_COUNT) + MAX_SPOT_LIGHTS

@(shader_shared)
GpuShadowCascadeData :: struct #max_field_align(16) {
	split: Vec4,
	bias:  Vec4,
}

@(shader_shared)
ShadowPushConstants :: struct #max_field_align(16) {
	view_proj:        Mat4x4,
	scene_data:       backend.GPUPtr(SceneData),
	vertex_buffer:    backend.GPUPtr(Vertex),
	material_buffer:  backend.GPUPtr(GpuMaterial),
	transform_buffer: backend.GPUPtr(GpuTransform),
	instance_ids:     backend.GPUPtr(u32),
	light_type:       LightType,
	light_index:      u32,
}

Shadows :: struct {
	point_atlas: ShadowAtlas,
	atlas_2d:    ShadowAtlas,
	cache:       ShadowCache,
	casters:     ShadowCasters,
}

x_static: [ShadowAtlasKind]ShadowAtlas
x_split_on, x_split_now: bool
x_saved: [ShadowAtlasKind][64]bool

shadows_create :: proc(ctx: ^backend.Context, shadows: ^Shadows) {
	if backend.format_supports_linear_filter(ctx, SHADOW_DEPTH_FORMAT) {
		log.infof("Shadow depth format %v supports linear filtering", SHADOW_DEPTH_FORMAT)
	} else {
		log.warnf(
			"Shadow depth format %v lacks linear filtering; linear comparison filtering is not guaranteed, PCF quality may degrade",
			SHADOW_DEPTH_FORMAT,
		)
	}
	cube_layers, layers_2d := u32(MAX_POINT_SHADOW_LIGHTS * 6), u32(MAX_SHADOW_2D_SLOTS)
	if _, small := os.lookup_env("X_SMALL_SHADOW", context.temp_allocator); small do cube_layers, layers_2d = 6, 4
	shadows.point_atlas = shadow_atlas_create(ctx, POINT_SHADOW_MAP_SIZE, cube_layers, cube = true)
	backend.bindless_write_fixed(ctx, .Depth_Cube_Array, shadows.point_atlas.image, shadows.point_atlas.sampler)
	shadows.atlas_2d = shadow_atlas_create(ctx, SHADOW_MAP_SIZE, layers_2d, cube = false)
	if _, on := os.lookup_env("X_SPLIT", context.temp_allocator); on {
		x_split_on = true
		x_static[.Atlas_2D] = shadow_atlas_create(ctx, SHADOW_MAP_SIZE, layers_2d, cube = false)
		x_static[.Cube] = shadow_atlas_create(ctx, POINT_SHADOW_MAP_SIZE, cube_layers, cube = true)
	}
	backend.bindless_write_fixed(ctx, .Depth_2D_Array, shadows.atlas_2d.image, shadows.atlas_2d.sampler)
}

shadows_destroy :: proc(ctx: ^backend.Context, shadows: ^Shadows) {
	shadow_atlas_destroy(ctx, &shadows.atlas_2d)
	shadow_atlas_destroy(ctx, &shadows.point_atlas)
	if x_split_on do for &a in x_static do shadow_atlas_destroy(ctx, &a)
	shadow_casters_destroy(&shadows.casters)
}

ShadowParams :: struct {
	aspect: f32,
}

DirectionalShadowData :: struct {
	view_proj: [SHADOW_MAP_CASCADE_COUNT]Mat4x4,
	splits:    Vec4,
	bias:      Vec4,
}

CUBE_FACE_DIRS := [6]struct {
	target, up: Vec3,
} {
	{{1, 0, 0}, {0, -1, 0}},
	{{-1, 0, 0}, {0, -1, 0}},
	{{0, 1, 0}, {0, 0, 1}},
	{{0, -1, 0}, {0, 0, -1}},
	{{0, 0, 1}, {0, -1, 0}},
	{{0, 0, -1}, {0, -1, 0}},
}

compute_point_light_view_proj :: proc(light: PointLight) -> [6]Mat4x4 {
	light_proj := matrix4_perspective_z0_f32(
		linalg.to_radians(f32(90.0)),
		1.0,
		light.shadow_near,
		light.range,
		flip_y_axis = false,
	)

	view_proj: [6]Mat4x4
	for face_dir, face_i in CUBE_FACE_DIRS {
		light_view := linalg.matrix4_look_at(light.pos, light.pos + face_dir.target, face_dir.up)
		view_proj[face_i] = light_proj * light_view
	}
	return view_proj
}

// Cascade radii round up to 1/16 unit and centers snap to whole texels on all three light-space axes,
// so a cascade's view_proj repeats exactly between frames and the shadow cache can reuse it.
CASCADE_RADIUS_STEPS :: 16

compute_directional_shadow_data :: proc(
	light: DirectionalLight,
	camera: Camera,
	params: ShadowParams,
) -> DirectionalShadowData {
	up := Vec3{0, 1, 0}
	if abs(light.direction.y) > 0.999 do up = {0, 0, 1}

	cascade_lambda: f32 = 0.5

	near := camera.near
	far := camera.far
	if light.shadow_maximum_distance > 0 {
		far = min(light.shadow_maximum_distance, camera.far)
	}
	far = max(far, near + 1e-4)
	range := far - near
	ratio := far / near

	splits: [SHADOW_MAP_CASCADE_COUNT]f32
	for i in 0 ..< SHADOW_MAP_CASCADE_COUNT {
		p := f32(i + 1) / f32(SHADOW_MAP_CASCADE_COUNT)
		log_split := near * math.pow(ratio, p)
		uniform_split := near + range * p
		splits[i] = cascade_lambda * (log_split - uniform_split) + uniform_split
	}

	data: DirectionalShadowData
	for i in 0 ..< SHADOW_MAP_CASCADE_COUNT {
		shadow_camera := camera

		cascade_near := i == 0 ? near : splits[i - 1]
		cascade_far := splits[i]
		shadow_camera.near = cascade_near
		shadow_camera.far = cascade_far

		corners := frustum_corners_from_camera(&shadow_camera, params.aspect)

		center := Vec3{0, 0, 0}
		for c in corners do center += c
		center /= 8

		radius: f32 = 0
		for c in corners do radius = max(radius, linalg.length(c - center))
		radius = math.ceil(radius * CASCADE_RADIUS_STEPS) / CASCADE_RADIUS_STEPS

		texel_size := (radius * 2) / f32(SHADOW_MAP_SIZE)
		data.bias[i] = texel_size / (radius * 2)

		snap_view := linalg.matrix4_look_at(Vec3{0, 0, 0}, light.direction, up, true)
		center_light_space := (snap_view * Vec4{center.x, center.y, center.z, 1.0}).xyz
		center_light_space.x = math.floor(center_light_space.x / texel_size) * texel_size
		center_light_space.y = math.floor(center_light_space.y / texel_size) * texel_size
		center_light_space.z = math.floor(center_light_space.z / texel_size) * texel_size
		center =
			(linalg.inverse(snap_view) * Vec4{center_light_space.x, center_light_space.y, center_light_space.z, 1.0}).xyz

		eye := center - light.direction * radius
		dir_view := linalg.matrix4_look_at(eye, center, up, true)

		dir_proj := matrix4_ortho3d_z0_f32(-radius, radius, -radius, radius, 0, radius * 2)

		data.view_proj[i] = dir_proj * dir_view
	}

	#assert(SHADOW_MAP_CASCADE_COUNT <= 4, "cascade splits are packed into a Vec4")
	for split, i in splits do data.splits[i] = split
	return data
}

compute_spot_light_view_proj :: proc(light: SpotLight) -> Mat4x4 {
	up := Vec3{0, 1, 0}
	if abs(light.direction.y) > 0.999 do up = {0, 0, 1}

	spot_fov := 2 * math.acos(light.outer_cutoff)
	spot_view := linalg.matrix4_look_at(light.pos, light.pos + light.direction, up)
	spot_proj := matrix4_perspective_z0_f32(spot_fov, 1.0, light.shadow_near, light.range)

	return spot_proj * spot_view
}

ShadowPassView :: struct {
	view:  ShadowView,
	draws: ViewDraws,
}

ShadowPass :: struct {
	atlas:    ShadowAtlasKind,
	views:    []ShadowPassView,
	counters: DrawCounters,
}

shadow_passes_build :: proc(
	input: FrameInput,
	layout: ^LayoutBuilder,
	cull: ^CullBuilder,
	passes: ^[dynamic]Pass,
) -> (
	plan: ShadowPlan,
) {
	packet := input.packet
	shadow_lights := packet.settings.lights if packet.settings.shadows else LightTypes{}
	aspect := extent_aspect(input.targets.extent)
	input := input
	x_movers: ShadowCasters
	if _, on := os.lookup_env("X_MOVERS", context.temp_allocator); on && len(input.history.changes) > 0 {
		moved := make(map[u32]bool, context.temp_allocator)
		for c in input.history.changes do moved[c.id] = true
		x_movers.runs = make([dynamic]DrawRun, context.temp_allocator)
		x_movers.ids = make([dynamic]u32, context.temp_allocator)
		x_movers.bounds = make([dynamic]CasterBounds, context.temp_allocator)
		for run in input.casters.runs {
			ids := make([dynamic]u32, context.temp_allocator)
			for id in run.ids do if id in moved do append(&ids, id)
			if len(ids) > 0 do append(&x_movers.runs, DrawRun{mesh = run.mesh, kind = run.kind, ids = ids[:]})
		}
		input.casters = &x_movers
		x_split_now = len(input.history.changes) < 1000
	}
	plan = shadow_plan(packet.lights, input.history.changes[:], packet.camera, aspect, input.cache, shadow_lights)
	for kind in ShadowAtlasKind {
		views := make([dynamic]ShadowPassView, context.temp_allocator)
		p := ShadowPass {
			atlas = kind,
		}
		for view in plan.views {
			if view.atlas != kind do continue
			frustum := frustum_from_view_proj(view.view_proj)
			skip_near := view.light_type == .Directional
			pipeline: Maybe(PipelineKind) = nil if view.light_type == .Directional else PipelineKind.Shadow
			draws: ViewDraws
			if cull != nil {
				first := cull_push_casters(cull, input.casters)
				draws = cull_push_runs(
					cull,
					input.casters.runs[:],
					cull_push_view(cull, frustum, skip_near),
					pipeline,
					first,
				)
			} else {
				runs := shadow_casters_filter(input.casters, {frustum}, skip_near)
				groups, dropped := layout_push_runs(layout, runs, pipeline)
				draws = groups
				if dropped {
					switch view.light_type {
					case .Directional:
						plan.dropped_cascade[view.layer] = true
					case .Point:
						plan.dropped_point[view.light_index] = true
					case .Spot:
						plan.dropped_spot[view.light_index] = true
					}
				}
			}
			append(&views, ShadowPassView{view, draws})
			switch d in draws {
			case DrawGroups:
				draw_counters_add(&p.counters, d.counters)
			case CullDraws:
				c := d.counters
				c.candidate_instances, c.candidate_triangles = 0, 0
				draw_counters_add(&p.counters, c)
			}
		}
		if len(views) == 0 do continue
		p.views = views[:]
		append(passes, p)
	}
	return
}

record_shadow :: proc(r: ^Recorder, p: ^ShadowPass) {
	atlas := r.atlas_2d if p.atlas == .Atlas_2D else r.atlas_cube
	for planned in p.views {
		view := planned.view
		split := x_split_on && x_split_now && x_saved[p.atlas][view.layer]
		if split {
			backend.x_copy_layer(r.cmd, x_static[p.atlas].image, atlas, view.layer)
			backend.image_barrier(r.cmd, atlas, .Depth_Write, backend.ImageAspectFlags{.Depth}, base_array_layer = view.layer)
		}
		encoder := backend.begin_render_pass(
			r.cmd,
			backend.PassConfig{depth = {image = atlas, layer = view.layer}, load_op = .Load if split else .Clear, store_depth = true},
		)
		backend.cmd_bind_index_buffer(encoder, r.geometry.index)
		backend.cmd_set_depth_bias(encoder, 1.25, 0, 1.75)
		pc := ShadowPushConstants {
			view_proj        = view.view_proj,
			scene_data       = rec_scene_data(r),
			vertex_buffer    = r.geometry.vertices,
			material_buffer  = r.geometry.materials,
			transform_buffer = backend.buffer_address(r.ctx, r.frame.transforms_buffer),
			instance_ids     = backend.buffer_address(r.ctx, r.frame.instance_ids_buffer),
			light_type       = view.light_type,
			light_index      = view.light_index,
		}
		switch draws in planned.draws {
		case DrawGroups:
			layout_record_groups(r, encoder, draws, &pc)
		case CullDraws:
			cull_record_groups(r, encoder, draws, &pc)
		}
		backend.end_render_pass(encoder)
		if x_split_on && !split {
			backend.x_copy_layer(r.cmd, atlas, x_static[p.atlas].image, view.layer)
			backend.image_barrier(r.cmd, atlas, .Depth_Write, backend.ImageAspectFlags{.Depth}, base_array_layer = view.layer)
			x_saved[p.atlas][view.layer] = true
		}
	}
}
