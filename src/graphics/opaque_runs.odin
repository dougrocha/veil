package graphics

import "core:slice"

// The main view's draws grouped by mesh, for GPU culling, where every draw is a candidate. Which draws there are
// changes far less often than the camera or the transforms, so the groups are kept between frames.
OpaqueRuns :: struct {
	built:   bool,
	runs:    [dynamic]DrawRun, // in no useful order
	ids:     [dynamic]u32,
	packed:  [dynamic]u32,
	blended: [dynamic]DrawItem, // in id order
}

opaque_runs_destroy :: proc(kept: ^OpaqueRuns) {
	delete(kept.runs)
	delete(kept.ids)
	delete(kept.packed)
	delete(kept.blended)
}

// Models and materials never change after creation, so only a draw that appears, goes away or takes another
// model changes the groups. Without GPU culling nothing reads them, so they are built again when it comes back.
opaque_runs_sync :: proc(kept: ^OpaqueRuns, view: DrawInput, changes: []DrawChange, gpu_cull: bool) {
	if !gpu_cull {
		kept.built = false
		return
	}
	regroup := !kept.built
	for change in changes do regroup ||= change.kind != .Update
	if !regroup do return
	kept.built = true

	clear(&kept.runs)
	clear(&kept.blended)
	items := make([dynamic]DrawItem, 0, len(view.draws), context.temp_allocator)
	for &record, id in view.draws {
		if record.model == INVALID_MODEL do continue
		model := pool_get(view.models, record.model)
		for &mesh in model.meshes {
			material := pool_get(view.materials, mesh.material)
			if material.alpha_mode == .Blend {
				append(&kept.blended, DrawItem{mesh = &mesh, id = u32(id)})
			} else {
				append(&items, DrawItem{mesh = &mesh, id = u32(id), kind = opaque_pipeline_kind(material)})
			}
		}
	}
	resize(&kept.ids, len(items))
	resize(&kept.packed, len(items))
	draw_runs_group(items[:], kept.ids[:], &kept.runs)
	start := 0
	for &run in kept.runs {
		run.packed = kept.packed[start:start + len(run.ids)]
		for id, i in run.ids do run.packed[i] = instance_id_pack(id, run.mesh.material)
		start += len(run.ids)
	}
}

// The same list as build_draw_list with gpu_candidates, without its counts, which GPU culling doesn't use.
opaque_runs_draw_list :: proc(kept: ^OpaqueRuns, view: DrawInput, frustum: Frustum, camera_pos: Vec3) -> DrawList {
	transparent := make([dynamic]TransparentMesh, context.temp_allocator)
	for item in kept.blended {
		world := view.draws[item.id].world
		if !aabb_is_on_frustum(frustum, item.mesh.bounds, world) do continue
		append(&transparent, TransparentMesh{item, mesh_camera_dist2(world, item.mesh.bounds, camera_pos)})
	}
	list := DrawList {
		opaque      = draw_runs_sort(kept.runs[:], view.draws, camera_pos),
		transparent = transparent_back_to_front(transparent[:]),
	}
	when ODIN_DEBUG {
		full := build_draw_list(view, frustum, camera_pos, true)
		assert(draw_lists_match(list, full), "the kept runs differ from the ones the draws give now")
	}
	return list
}

draw_lists_match :: proc(kept, full: DrawList) -> bool {
	if len(kept.opaque) != len(full.opaque) || !slice.equal(kept.transparent, full.transparent) do return false
	for run, i in kept.opaque {
		if run.mesh != full.opaque[i].mesh || run.kind != full.opaque[i].kind do return false
		if !slice.equal(run.ids, full.opaque[i].ids) || len(run.packed) != len(run.ids) do return false
		for id, j in run.ids do if run.packed[j] != instance_id_pack(id, run.mesh.material) do return false
	}
	return true
}
