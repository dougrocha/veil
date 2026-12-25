package graphics

PointShadowKey :: struct {
	pos:         Vec3,
	range:       f32,
	shadow_near: f32,
}

SpotShadowKey :: struct {
	pos:          Vec3,
	direction:    Vec3,
	range:        f32,
	shadow_near:  f32,
	outer_cutoff: f32,
}

ShadowCacheEntry :: struct($Key: typeid) {
	key:   Key,
	valid: bool,
}

ShadowCache :: struct {
	cascade: [MAX_DIRECTIONAL_LIGHTS * SHADOW_MAP_CASCADE_COUNT]ShadowCacheEntry(Mat4x4),
	point:   [MAX_POINT_SHADOW_LIGHTS]ShadowCacheEntry(PointShadowKey),
	spot:    [MAX_SPOT_LIGHTS]ShadowCacheEntry(SpotShadowKey),
}

point_shadow_key :: proc(light: PointLight) -> PointShadowKey {
	return {light.pos, light.range, light.shadow_near}
}

spot_shadow_key :: proc(light: SpotLight) -> SpotShadowKey {
	return {light.pos, light.direction, light.range, light.shadow_near, light.outer_cutoff}
}

shadow_cache_invalidate :: proc(cache: ^ShadowCache) {
	for kind in ShadowAtlasKind do shadow_cache_invalidate_atlas(cache, kind)
}

shadow_cache_invalidate_atlas :: proc(cache: ^ShadowCache, kind: ShadowAtlasKind) {
	switch kind {
	case .Atlas_2D:
		for &entry in cache.cascade do entry.valid = false
		for &entry in cache.spot do entry.valid = false
	case .Cube:
		for &entry in cache.point do entry.valid = false
	}
}

shadow_cache_commit :: proc(cache: ^ShadowCache, plan: ^ShadowPlan, lights: ^LightData) {
	shadow_entries_clear(cache.cascade[:], plan.invalidated_cascade[:])
	shadow_entries_clear(cache.point[:], plan.invalidated_point[:])
	shadow_entries_clear(cache.spot[:], plan.invalidated_spot[:])
	for view in plan.views {
		switch view.light_type {
		case .Directional:
			if plan.dropped_cascade[view.layer] do continue
			shadow_entry_rendered(&cache.cascade[view.layer], view.view_proj)
		case .Point:
			if plan.dropped_point[view.light_index] do continue
			shadow_entry_rendered(
				&cache.point[view.light_index],
				point_shadow_key(lights.point_lights[view.light_index]),
			)
		case .Spot:
			if plan.dropped_spot[view.light_index] do continue
			shadow_entry_rendered(&cache.spot[view.light_index], spot_shadow_key(lights.spot_lights[view.light_index]))
		}
	}
}

@(private = "file")
shadow_entries_clear :: proc(entries: []ShadowCacheEntry($Key), invalidated: []bool) {
	for hit, i in invalidated do if hit do entries[i].valid = false
}

@(private = "file")
shadow_entry_rendered :: proc(entry: ^ShadowCacheEntry($Key), key: Key) {
	entry^ = {key, true}
}
