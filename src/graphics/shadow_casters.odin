package graphics

import "core:slice"
import "core:time"

CasterEntry :: struct { index: u32, mesh: ^Mesh }

ShadowCasters :: struct {
	built:  bool,
	runs:   [dynamic]DrawRun,
	ids:    [dynamic]u32,
	bounds: [dynamic]CasterBounds,
	offsets: [dynamic]u32, // entries of draw id: entries[offsets[id]:offsets[id+1]]
	entries: [dynamic]CasterEntry,
	rebuilt: bool,
}

CasterBounds :: struct {
	sphere: BoundingSphere,
	aabb:   AABB,
}

shadow_casters_destroy :: proc(casters: ^ShadowCasters) {
	delete(casters.runs)
	delete(casters.ids)
	delete(casters.bounds)
}

shadow_casters_sync :: proc(casters: ^ShadowCasters, view: DrawInput, changes: []DrawChange) {
	if casters.built && !caster_set_changed(changes) {
		casters.rebuilt = false
		for change in changes {
			record := &view.draws[change.id]
			sphere := sphere_to_global(record.bounds, record.world)
			for entry in casters.entries[casters.offsets[change.id]:casters.offsets[change.id + 1]] {
				casters.bounds[entry.index] = {sphere, aabb_to_global(entry.mesh.bounds, record.world)}
			}
		}
		return
	}
	casters.built = true
	casters.rebuilt = true

	items := make([dynamic]DrawItem, context.temp_allocator)
	for record, id in view.draws {
		if !record.casts_shadow do continue
		model := pool_get(view.models, record.model)
		for &mesh in model.meshes {
			material := pool_get(view.materials, mesh.material)
			kind := PipelineKind.Shadow_Directional_Masked if material.alpha_mode == .Mask else .Shadow_Directional
			append(&items, DrawItem{mesh = &mesh, id = u32(id), kind = kind})
		}
	}
	resize(&casters.offsets, len(view.draws) + 1)
	resize(&casters.entries, len(items))
	for &o in casters.offsets do o = 0
	for item in items do casters.offsets[item.id + 1] += 1
	for i in 1 ..< len(casters.offsets) do casters.offsets[i] += casters.offsets[i - 1]
	t_sort := time.tick_now()
	slice.sort_by(items[:], draw_item_less)
	prof_add(.casters_sort, t_sort)
	{
		next := slice.clone(casters.offsets[:], context.temp_allocator)
		for item, i in items {
			casters.entries[next[item.id]] = {u32(i), item.mesh}
			next[item.id] += 1
		}
	}

	clear(&casters.runs)
	resize(&casters.ids, len(items))
	resize(&casters.bounds, len(items))
	for item, i in items do casters.ids[i] = item.id
	start := 0
	for i in 1 ..= len(items) {
		if i < len(items) && items[i].mesh == items[start].mesh do continue
		append(&casters.runs, DrawRun{mesh = items[start].mesh, kind = items[start].kind, ids = casters.ids[start:i]})
		start = i
	}
	shadow_casters_update_bounds(casters, view.draws)
}

shadow_casters_filter :: proc(casters: ^ShadowCasters, frustums: []Frustum, skip_near: bool) -> []DrawRun {
	runs := make([dynamic]DrawRun, 0, len(casters.runs), context.temp_allocator)
	ids := make([]u32, len(casters.ids), context.temp_allocator)
	entry, count := 0, 0
	for run in casters.runs {
		start := count
		for id in run.ids {
			bounds := &casters.bounds[entry]
			entry += 1
			for frustum in frustums {
				if !global_sphere_is_on_frustum(frustum, bounds.sphere, skip_near) do continue
				if !global_aabb_is_on_frustum(frustum, bounds.aabb, skip_near) do continue
				ids[count] = id
				count += 1
				break
			}
		}
		if count > start do append(&runs, DrawRun{mesh = run.mesh, kind = run.kind, ids = ids[start:count]})
	}
	return runs[:]
}

@(private = "file")
caster_set_changed :: proc(changes: []DrawChange) -> bool {
	for change in changes {
		if change.kind != .Update || change.old.casts_shadow != change.new.casts_shadow do return true
	}
	return false
}

@(private = "file")
shadow_casters_update_bounds :: proc(casters: ^ShadowCasters, draws: []DrawRecord) {
	entry := 0
	for run in casters.runs {
		for id in run.ids {
			record := &draws[id]
			casters.bounds[entry] = {
				sphere = sphere_to_global(record.bounds, record.world),
				aabb   = aabb_to_global(run.mesh.bounds, record.world),
			}
			entry += 1
		}
	}
}
