package graphics

import "core:math/linalg"

ShadowAtlasKind :: enum {
	Atlas_2D,
	Cube,
}

ShadowView :: struct {
	atlas:       ShadowAtlasKind,
	layer:       u32,
	light_type:  LightType,
	light_index: u32,
	view_proj:   Mat4x4,
}

ShadowPlan :: struct {
	shadow_2d_view_proj: [MAX_SHADOW_2D_SLOTS]Mat4x4,
	point_view_proj:     [MAX_POINT_SHADOW_LIGHTS][6]Mat4x4,
	cascade_data:        [MAX_DIRECTIONAL_LIGHTS]GpuShadowCascadeData,
	views:               [dynamic]ShadowView,
	views_cached:        u32,
	invalidated_cascade: [MAX_DIRECTIONAL_LIGHTS * SHADOW_MAP_CASCADE_COUNT]bool,
	invalidated_point:   [MAX_POINT_SHADOW_LIGHTS]bool,
	invalidated_spot:    [MAX_SPOT_LIGHTS]bool,
	dropped_cascade:     [MAX_DIRECTIONAL_LIGHTS * SHADOW_MAP_CASCADE_COUNT]bool,
	dropped_point:       [MAX_POINT_SHADOW_LIGHTS]bool,
	dropped_spot:        [MAX_SPOT_LIGHTS]bool,
}

packet_shadow_lights :: proc(packet: ^FramePacket) -> LightTypes {
	return packet.settings.lights if packet.settings.shadows else {}
}

// The layers each atlas must have for shadow_plan to render, and the shaders to sample, these lights.
shadow_layers_needed :: proc(lights: ^LightData, shadow_lights: LightTypes) -> (layers: [ShadowAtlasKind]u32) {
	dir_count := min(lights.directional_light_count, MAX_DIRECTIONAL_LIGHTS)
	spot_count := min(lights.spot_light_count, MAX_SPOT_LIGHTS)
	point_count := min(lights.point_light_count, MAX_POINT_SHADOW_LIGHTS)
	if .Directional in shadow_lights do layers[.Atlas_2D] = dir_count * SHADOW_MAP_CASCADE_COUNT
	if .Spot in shadow_lights && spot_count > 0 do layers[.Atlas_2D] = SPOT_SHADOW_SLOT_BASE + spot_count
	if .Point in shadow_lights do layers[.Cube] = point_count * 6
	return
}

shadow_plan :: proc(
	lights: ^LightData,
	changes: []DrawChange,
	camera: Camera,
	aspect: f32,
	cache: ^ShadowCache,
	shadow_lights: LightTypes,
	allocator := context.temp_allocator,
) -> (
	plan: ShadowPlan,
) {
	plan.views = make([dynamic]ShadowView, allocator)
	dir_count := min(int(lights.directional_light_count), MAX_DIRECTIONAL_LIGHTS)
	spot_count := min(int(lights.spot_light_count), MAX_SPOT_LIGHTS)
	point_count := min(int(lights.point_light_count), MAX_POINT_SHADOW_LIGHTS)
	for l in 0 ..< dir_count {
		data := compute_directional_shadow_data(lights.directional_lights[l], camera, {aspect = aspect})
		for c in 0 ..< SHADOW_MAP_CASCADE_COUNT do plan.shadow_2d_view_proj[l * SHADOW_MAP_CASCADE_COUNT + c] = data.view_proj[c]
		plan.cascade_data[l] = {
			split = data.splits,
			bias  = data.bias,
		}
		for c in 0 ..< SHADOW_MAP_CASCADE_COUNT {
			slot := l * SHADOW_MAP_CASCADE_COUNT + c
			view_proj := plan.shadow_2d_view_proj[slot]
			plan.invalidated_cascade[slot] = cascade_invalidated(cache.cascade[slot], view_proj, changes)
			if .Directional not_in shadow_lights do continue
			if cache.cascade[slot].valid && !plan.invalidated_cascade[slot] {
				plan.views_cached += 1
				continue
			}
			append(&plan.views, ShadowView{.Atlas_2D, u32(slot), .Directional, u32(l), view_proj})
		}
	}
	for l in 0 ..< spot_count {
		slot := SPOT_SHADOW_SLOT_BASE + u32(l)
		plan.shadow_2d_view_proj[slot] = compute_spot_light_view_proj(lights.spot_lights[l])
		light := lights.spot_lights[l]
		plan.invalidated_spot[l] = shadow_entry_invalidated(
			cache.spot[l],
			spot_shadow_key(light),
			light.pos,
			light.range,
			changes,
		)
		if .Spot not_in shadow_lights do continue
		if cache.spot[l].valid && !plan.invalidated_spot[l] {
			plan.views_cached += 1
			continue
		}
		append(&plan.views, ShadowView{.Atlas_2D, slot, .Spot, u32(l), plan.shadow_2d_view_proj[slot]})
	}
	for l in 0 ..< point_count {
		plan.point_view_proj[l] = compute_point_light_view_proj(lights.point_lights[l])
		light := lights.point_lights[l]
		plan.invalidated_point[l] = shadow_entry_invalidated(
			cache.point[l],
			point_shadow_key(light),
			light.pos,
			light.range,
			changes,
		)
		if .Point not_in shadow_lights do continue
		if cache.point[l].valid && !plan.invalidated_point[l] {
			plan.views_cached += 6
			continue
		}
		for f in 0 ..< 6 do append(&plan.views, ShadowView{.Cube, u32(l * 6 + f), .Point, u32(l), plan.point_view_proj[l][f]})
	}
	return
}

@(private = "file")
shadow_entry_invalidated :: proc(
	entry: ShadowCacheEntry($Key),
	key: Key,
	light_pos: Vec3,
	light_range: f32,
	changes: []DrawChange,
) -> bool {
	if entry.key != key do return true
	bound := BoundingSphere{light_pos, light_range}
	for change in changes {
		if change.kind != .Despawn && change.new.casts_shadow && spheres_overlap(change.new.bounds, bound) do return true
		if change.kind != .Spawn && change.old.casts_shadow && spheres_overlap(change.old.bounds, bound) do return true
	}
	return false
}

// Depth clamp pancakes casters between the light and the near plane into the map, so the near plane
// does not bound which changes matter.
@(private = "file")
cascade_invalidated :: proc(entry: ShadowCacheEntry(Mat4x4), view_proj: Mat4x4, changes: []DrawChange) -> bool {
	if entry.key != view_proj do return true
	if len(changes) == 0 do return false
	frustum := frustum_from_view_proj(view_proj)
	for change in changes {
		if change.kind != .Despawn && change.new.casts_shadow && global_sphere_is_on_frustum(frustum, change.new.bounds, true) do return true
		if change.kind != .Spawn && change.old.casts_shadow && global_sphere_is_on_frustum(frustum, change.old.bounds, true) do return true
	}
	return false
}

@(private = "file")
spheres_overlap :: proc(a, b: BoundingSphere) -> bool {
	r := a.radius + b.radius
	return linalg.length2(a.center - b.center) <= r * r
}
