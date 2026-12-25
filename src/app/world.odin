package main

import "core:container/bit_array"
import "core:math/linalg"
import "core:mem"
import "core:mem/virtual"
import gfx "veil:graphics"
import "veil:handles"

MAX_ENTITIES :: gfx.MAX_DRAWS

World :: struct {
	arena:         virtual.Arena,
	entities:      handles.Pool(Entity),
	active_camera: EntityHandle,
	selected:      EntityHandle,
	pending:       [dynamic]EntityHandle,
	moved:         bit_array.Bit_Array, // slots whose local_transform changed since the last world_update
	lights:        gfx.LightData,
	light_links:   [dynamic]LightLink,
	background:    gfx.Background,
	time:          f32,
	delta_time:    f32,
}

world_create :: proc(w: ^World) {
	ensure(virtual.arena_init_growing(&w.arena) == nil, "world: could not create arena")
	allocator := virtual.arena_allocator(&w.arena)
	w.entities = handles.pool_init(MAX_ENTITIES, Entity, allocator)
	w.pending = make([dynamic]EntityHandle, allocator)
	bit_array.init(&w.moved, MAX_ENTITIES + 1, allocator = allocator)
	w.light_links = make([dynamic]LightLink, allocator)
	w.background = gfx.Vec4{0, 0, 0, 1}
	w.lights.ambient_light = {
		color      = {1, 1, 1, 1},
		brightness = 0.03,
	}
}

world_destroy :: proc(w: ^World) {
	virtual.arena_destroy(&w.arena)
	w^ = {}
}

world_update :: proc(w: ^World, dt: f32) {
	w.delta_time = dt
	w.time += dt
	if entity_alive(w, w.active_camera) {
		entity_set_local_transform(w, w.active_camera, camera_rig_transform(entity_get(w, w.active_camera).camera))
	}
	moved := bit_array.make_iterator(&w.moved)
	for slot in bit_array.iterate_by_set(&moved) {
		if !handles.pool_is_alive(&w.entities, handles.Index(slot)) do continue
		// Start at the highest ancestor that moved too, so that every entity is rebuilt once, after its parent.
		top := EntityHandle{handles.Index(slot), w.entities.generations[slot]}
		for p := entity_get(w, top).parent; p != INVALID_ENTITY; p = entity_get(w, p).parent {
			if bit_array.get(&w.moved, p.index) do top = p
		}
		parent_global := linalg.MATRIX4F32_IDENTITY
		if p := entity_get(w, top).parent; p != INVALID_ENTITY do parent_global = entity_get(w, p).global_transform
		entity_propagate(w, top, parent_global)
	}
	bit_array.clear(&w.moved)
	when ODIN_DEBUG do assert(world_transforms_match(w), "a local_transform changed without entity_set_local_transform")
	lights_follow(w)
}

// Rebuilds every world transform and compares: false when world_update missed an entity that moved.
world_transforms_match :: proc(w: ^World) -> bool {
	matches :: proc(w: ^World, e: ^Entity, parent_global: gfx.Mat4x4) -> bool {
		global := parent_global * gfx.transform_to_matrix(e.local_transform)
		// Bytes, because a NaN never equals itself.
		if mem.compare_ptrs(&global, &e.global_transform, size_of(global)) != 0 do return false
		for c := e.first_child; c != INVALID_ENTITY; {
			child := entity_get(w, c)
			if !matches(w, child, global) do return false
			c = child.next_sibling
		}
		return true
	}
	for &e, i in w.entities.values[:w.entities.high_water] {
		if !handles.pool_is_alive(&w.entities, handles.Index(i)) || e.parent != INVALID_ENTITY do continue
		if !matches(w, &e, linalg.MATRIX4F32_IDENTITY) do return false
	}
	return true
}

entity_propagate :: proc(w: ^World, h: EntityHandle, parent_global: gfx.Mat4x4) {
	e := entity_get(w, h)
	e.global_transform = parent_global * gfx.transform_to_matrix(e.local_transform)
	bit_array.unset(&w.moved, h.index)
	for c := e.first_child; c != INVALID_ENTITY; c = entity_get(w, c).next_sibling {
		entity_propagate(w, c, e.global_transform)
	}
}

world_flush :: proc(w: ^World) {
	for h in w.pending {
		if !handles.pool_is_valid(&w.entities, h) do continue
		entity_unlink(w, h)
		entity_free_tree(w, h)
	}
	clear(&w.pending)
}

@(private = "file")
entity_unlink :: proc(w: ^World, h: EntityHandle) {
	e := entity_get(w, h)
	if e.parent == INVALID_ENTITY do return
	link := &entity_get(w, e.parent).first_child
	for link^ != h do link = &entity_get(w, link^).next_sibling
	link^ = e.next_sibling
}

@(private = "file")
entity_free_tree :: proc(w: ^World, h: EntityHandle) {
	for c := entity_get(w, h).first_child; c != INVALID_ENTITY; {
		next := entity_get(w, c).next_sibling
		entity_free_tree(w, c)
		c = next
	}
	handles.pool_free(&w.entities, h)
}

world_extract :: proc(w: ^World, allocator := context.temp_allocator) -> gfx.FramePacket {
	draws := make([dynamic]gfx.Draw, 0, handles.pool_live_count(&w.entities), allocator)
	for e, i in w.entities.values[:w.entities.high_water] {
		if !handles.pool_is_alive(&w.entities, handles.Index(i)) do continue
		if .Renderable not_in e.flags || .Pending_Destroy in e.flags do continue
		append(
			&draws,
			gfx.Draw {
				id = entity_draw_id(handles.Index(i)),
				model = e.model,
				world = e.global_transform,
				casts_shadow = .Casts_Shadow in e.flags,
			},
		)
	}
	return {
		time = w.time,
		delta_time = w.delta_time,
		draws = draws[:],
		camera = world_camera(w),
		lights = &w.lights,
		background = w.background,
	}
}

world_camera :: proc(w: ^World) -> gfx.Camera {
	if !entity_alive(w, w.active_camera) do return gfx.camera_create()
	e := entity_get(w, w.active_camera)
	camera := e.camera
	x, y, z := gfx.matrix_axes(e.global_transform)
	camera.position = gfx.matrix_translation(e.global_transform)
	camera.right = linalg.normalize(x)
	camera.up = linalg.normalize(y)
	camera.front = -linalg.normalize(z)
	return camera
}

world_pick :: proc(engine: ^gfx.Engine, w: ^World, pos: gfx.Vec2) -> EntityHandle {
	id, hit := gfx.pick(engine, world_camera(w), pos)
	if !hit do return INVALID_ENTITY
	h := entity_from_draw_id(w, id)
	return h if entity_alive(w, h) else INVALID_ENTITY
}

entity_draw_id :: proc(slot: handles.Index) -> u32 {
	return u32(slot) - 1
}

entity_from_draw_id :: proc(w: ^World, id: u32) -> EntityHandle {
	slot := handles.Index(id + 1)
	return {slot, w.entities.generations[slot]}
}

entity_bounds :: proc(engine: ^gfx.Engine, w: ^World, h: EntityHandle) -> gfx.BoundingSphere {
	if !entity_alive(w, h) do return {radius = 1}
	e := entity_get(w, h)
	if .Renderable not_in e.flags do return {radius = 1}
	return gfx.model_bounds(engine, e.model)
}
