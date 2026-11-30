package graphics

import "core:math/linalg"
import "core:slice"

DrawInput :: struct {
	draws:     []DrawRecord,
	models:    ^Pool(Model),
	materials: ^Pool(Material),
}

DrawItem :: struct {
	mesh: ^Mesh,
	id:   u32,
	kind: PipelineKind,
}

DrawRun :: struct {
	mesh: ^Mesh,
	kind: PipelineKind,
	ids:  []u32,
}

DrawList :: struct {
	opaque:        []DrawRun,
	transparent:   []DrawItem,
	draws_visible: u32,
	meshes_culled: u32,
}

build_draw_list :: proc(view: DrawInput, frustum: Frustum, camera_pos: Vec3, gpu_candidates := false) -> DrawList {
	opaque_items := make([dynamic]DrawItem, context.temp_allocator)
	transparent_items := make([dynamic]DrawItem, context.temp_allocator)
	draws_viewed, culled: u32

	TransparentMesh :: struct {
		item:  DrawItem,
		dist2: f32,
	}
	transparent_meshes := make([dynamic]TransparentMesh, context.temp_allocator)

	for record, id in view.draws {
		if record.model == INVALID_MODEL do continue

		model := pool_get(view.models, record.model)

		if !gpu_candidates && !volume_is_on_frustum(frustum, model.bounds, record.world) do continue

		for &mesh in model.meshes {
			material := pool_get(view.materials, mesh.material)

			transparent := material.alpha_mode == .Blend
			if material.alpha_mode != .Blend && gpu_candidates {
				append(&opaque_items, DrawItem{mesh = &mesh, id = u32(id), kind = opaque_pipeline_kind(material)})
				continue
			}
			if !aabb_is_on_frustum(frustum, mesh.bounds, record.world) {
				culled += 1
				continue
			}
			item := DrawItem {
				mesh = &mesh,
				id   = u32(id),
			}
			if transparent {
				dist2 := mesh_camera_dist2(record.world, mesh.bounds, camera_pos)
				append(&transparent_meshes, TransparentMesh{item = item, dist2 = dist2})
			} else {
				item.kind = opaque_pipeline_kind(material)
				append(&opaque_items, item)
			}
		}

		draws_viewed += 1
	}

	slice.sort_by(transparent_meshes[:], proc(a, b: TransparentMesh) -> bool {return a.dist2 > b.dist2})
	for transparent in transparent_meshes do append(&transparent_items, transparent.item)

	return {
		opaque = draw_runs_front_to_back(opaque_items[:], view.draws, camera_pos),
		transparent = transparent_items[:],
		draws_visible = draws_viewed,
		meshes_culled = culled,
	}
}

opaque_pipeline_kind :: proc(material: ^Material) -> PipelineKind {
	masked := material.alpha_mode == .Mask
	switch {
	case masked && material.double_sided:
		return .Mesh_Masked_Double_Sided
	case masked:
		return .Mesh_Masked
	case material.double_sided:
		return .Mesh_Double_Sided
	}
	return .Mesh
}

draw_item_less :: proc(a, b: DrawItem) -> bool {
	if a.kind != b.kind do return a.kind < b.kind
	ka, kb := a.mesh.first_index, b.mesh.first_index
	if ka != kb do return ka < kb
	if a.mesh.sort_key != b.mesh.sort_key do return a.mesh.sort_key < b.mesh.sort_key
	return a.id < b.id
}

mesh_camera_dist2 :: proc(world: Mat4x4, bounds: AABB, camera_pos: Vec3) -> f32 {
	center := world * Vec4{bounds.center.x, bounds.center.y, bounds.center.z, 1}
	return linalg.length2(center.xyz - camera_pos)
}

// items must be in ascending id order, as build_draw_list appends them.
draw_runs_front_to_back :: proc(items: []DrawItem, draws: []DrawRecord, camera_pos: Vec3) -> []DrawRun {
	items := items_group_by_mesh(items)

	ids := make([]u32, len(items), context.temp_allocator)
	for item, i in items do ids[i] = item.id

	Span :: struct {
		start, end: int,
		mesh:       ^Mesh,
		kind:       PipelineKind,
		nearest:    f32,
	}
	spans := make([dynamic]Span, context.temp_allocator)
	start := 0
	for i in 1 ..= len(items) {
		if i < len(items) && items[i].mesh == items[start].mesh do continue
		nearest := max(f32)
		for item in items[start:i] {
			nearest = min(nearest, mesh_camera_dist2(draws[item.id].world, item.mesh.bounds, camera_pos))
		}
		first := items[start]
		append(&spans, Span{start = start, end = i, mesh = first.mesh, kind = first.kind, nearest = nearest})
		start = i
	}

	slice.sort_by(spans[:], proc(a, b: Span) -> bool {
		if a.kind != b.kind do return a.kind < b.kind
		if a.nearest != b.nearest do return a.nearest < b.nearest
		return a.mesh.sort_key < b.mesh.sort_key
	})

	runs := make([]DrawRun, len(spans), context.temp_allocator)
	for span, i in spans {
		runs[i] = DrawRun {
			mesh = span.mesh,
			kind = span.kind,
			ids  = ids[span.start:span.end],
		}
	}
	return runs
}

// Stable counting sort on the mesh sort_key, which is unique per mesh and dense from 1, so each mesh's
// items stay contiguous and keep their id order. Falls back to a comparison sort when the key range is sparse.
@(private = "file")
items_group_by_mesh :: proc(items: []DrawItem) -> []DrawItem {
	if len(items) < 2 do return items
	lo, hi := items[0].mesh.sort_key, items[0].mesh.sort_key
	for item in items {
		lo = min(lo, item.mesh.sort_key)
		hi = max(hi, item.mesh.sort_key)
	}
	span := hi - lo + 1
	if span > u64(4 * len(items) + 1024) {
		slice.sort_by(items, draw_item_less)
		return items
	}
	offsets := make([]u32, span + 1, context.temp_allocator)
	for item in items do offsets[item.mesh.sort_key - lo + 1] += 1
	for i in 1 ..< len(offsets) do offsets[i] += offsets[i - 1]
	sorted := make([]DrawItem, len(items), context.temp_allocator)
	for item in items {
		slot := &offsets[item.mesh.sort_key - lo]
		sorted[slot^] = item
		slot^ += 1
	}
	return sorted
}
