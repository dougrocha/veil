package graphics

import "core:math/linalg"
import "core:slice"

// Prototype: the opaque runs, their packed candidate ids and the blended meshes, rebuilt only when a draw
// appears, goes away or changes model.
Retained :: struct {
	built:         bool,
	rebuilt:       bool,
	runs:          [dynamic]DrawRun,
	lo, hi:        [dynamic]Vec3, // per run; grows as draws move, exact after a rebuild
	ids:           [dynamic]u32,
	run_of:        [dynamic]i32, // first opaque run of a draw id
	transparent:   [dynamic]DrawItem,
	candidates:    [dynamic]u32,
	casters_first: u32,
	draw_count:    u32,
}

retained_sync :: proc(r: ^Retained, view: DrawInput, changes: []DrawChange) {
	rebuild := !r.built
	for c in changes do if c.kind != .Update {rebuild = true; break}
	r.rebuilt = rebuild
	if !rebuild {
		for c in changes {
			record := &view.draws[c.id]
			model := pool_get(view.models, record.model)
			for &mesh in model.meshes {
				// Crude: find the run by mesh. Few runs in the test scenes.
				for run, i in r.runs {
					if run.mesh != &mesh do continue
					retained_grow(r, i, record.world, mesh.bounds)
					break
				}
			}
		}
		return
	}
	r.built = true
	clear(&r.runs); clear(&r.lo); clear(&r.hi); clear(&r.ids); clear(&r.transparent)
	r.draw_count = 0
	items := make([dynamic]DrawItem, 0, len(view.draws), context.temp_allocator)
	for &record, id in view.draws {
		if record.model == INVALID_MODEL do continue
		r.draw_count += 1
		model := pool_get(view.models, record.model)
		for &mesh in model.meshes {
			material := pool_get(view.materials, mesh.material)
			if material.alpha_mode == .Blend {
				append(&r.transparent, DrawItem{mesh = &mesh, id = u32(id)})
			} else {
				append(&items, DrawItem{mesh = &mesh, id = u32(id), kind = opaque_pipeline_kind(material)})
			}
		}
	}
	grouped := items_group_by_mesh(items[:])
	resize(&r.ids, len(grouped))
	for item, i in grouped do r.ids[i] = item.id
	start := 0
	for i in 1 ..= len(grouped) {
		if len(grouped) == 0 do break
		if i < len(grouped) && grouped[i].mesh == grouped[start].mesh do continue
		append(&r.runs, DrawRun{mesh = grouped[start].mesh, kind = grouped[start].kind, ids = r.ids[start:i], first = u32(start)})
		append(&r.lo, Vec3(max(f32)))
		append(&r.hi, Vec3(min(f32)))
		for item in grouped[start:i] do retained_grow(r, len(r.runs) - 1, view.draws[item.id].world, item.mesh.bounds)
		start = i
	}
}

retained_grow :: proc(r: ^Retained, run: int, world: Mat4x4, bounds: AABB) {
	c := (world * Vec4{bounds.center.x, bounds.center.y, bounds.center.z, 1}).xyz
	r.lo[run] = linalg.min(r.lo[run], c)
	r.hi[run] = linalg.max(r.hi[run], c)
}

retained_pack :: proc(r: ^Retained, casters: ^ShadowCasters) {
	if !r.rebuilt && !casters.rebuilt do return
	clear(&r.candidates)
	for run in r.runs do for id in run.ids do append(&r.candidates, instance_id_pack(id, run.mesh.material))
	r.casters_first = u32(len(r.candidates))
	for run in casters.runs do for id in run.ids do append(&r.candidates, instance_id_pack(id, run.mesh.material))
}

retained_list :: proc(r: ^Retained, view: DrawInput, frustum: Frustum, camera_pos: Vec3) -> (out: DrawList) {
	Key :: struct {
		run:  DrawRun,
		dist: f32,
	}
	keys := make([]Key, len(r.runs), context.temp_allocator)
	for run, i in r.runs do keys[i] = {run, linalg.length2(camera_pos - linalg.clamp(camera_pos, r.lo[i], r.hi[i]))}
	slice.sort_by(keys, proc(a, b: Key) -> bool {
		if a.run.kind != b.run.kind do return a.run.kind < b.run.kind
		if a.dist != b.dist do return a.dist < b.dist
		return a.run.mesh.sort_key < b.run.mesh.sort_key
	})
	out.opaque = make([]DrawRun, len(keys), context.temp_allocator)
	for k, i in keys do out.opaque[i] = k.run
	Blend :: struct {
		item:  DrawItem,
		dist2: f32,
	}
	blends := make([dynamic]Blend, context.temp_allocator)
	for item in r.transparent {
		world := view.draws[item.id].world
		if !aabb_is_on_frustum(frustum, item.mesh.bounds, world) do continue
		append(&blends, Blend{item, mesh_camera_dist2(world, item.mesh.bounds, camera_pos)})
	}
	slice.sort_by(blends[:], proc(a, b: Blend) -> bool {return a.dist2 > b.dist2})
	out.transparent = make([]DrawItem, len(blends), context.temp_allocator)
	for b, i in blends do out.transparent[i] = b.item
	out.draws_visible = r.draw_count
	return
}
