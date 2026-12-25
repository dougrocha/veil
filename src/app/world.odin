package main

import "core:math/linalg"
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
	lights:        gfx.LightData,
	light_links:   [dynamic]LightLink,
	background:    gfx.Background,
	moved: [dynamic]EntityHandle,
	changed: [dynamic]u32,
	table: []gfx.Draw,
	time:          f32,
	delta_time:    f32,
}

world_create :: proc(w: ^World) {
	ensure(virtual.arena_init_growing(&w.arena) == nil, "world: could not create arena")
	allocator := virtual.arena_allocator(&w.arena)
	w.entities = handles.pool_init(MAX_ENTITIES, Entity, allocator)
	w.pending = make([dynamic]EntityHandle, allocator)
	w.moved = make([dynamic]EntityHandle, 0, MAX_ENTITIES, allocator)
	w.changed = make([dynamic]u32, 0, 2 * MAX_ENTITIES, allocator)
	w.table = make([]gfx.Draw, MAX_ENTITIES, allocator)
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
		cam := entity_get(w, w.active_camera)
		cam.local_transform = camera_rig_transform(cam.camera)
	}
	if entity_alive(w, w.active_camera) do entity_mark_moved(w, w.active_camera)
	for h in w.moved {
		if !handles.pool_is_valid(&w.entities, h) do continue
		e := entity_get(w, h)
		e.flags -= {.Moved}
		parent_global := entity_get(w, e.parent).global_transform if e.parent != INVALID_ENTITY else linalg.MATRIX4F32_IDENTITY
		entity_propagate(w, e, parent_global)
	}
	clear(&w.moved)
	lights_follow(w)
}

entity_propagate :: proc(w: ^World, e: ^Entity, parent_global: gfx.Mat4x4) {
	e.global_transform = parent_global * gfx.transform_to_matrix(e.local_transform)
	append(&w.changed, u32((uintptr(e) - uintptr(raw_data(w.entities.values))) / size_of(Entity)) - 1)
	for c := e.first_child; c != INVALID_ENTITY; {
		child := entity_get(w, c)
		entity_propagate(w, child, e.global_transform)
		c = child.next_sibling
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
	append(&w.changed, u32(h.index) - 1)
}

world_extract :: proc(w: ^World, allocator := context.temp_allocator) -> gfx.FramePacket {
	for id in w.changed {
		slot := handles.Index(id + 1)
		e := &w.entities.values[slot]
		if !handles.pool_is_alive(&w.entities, slot) || .Renderable not_in e.flags || .Pending_Destroy in e.flags {
			w.table[id] = {id = id}
			continue
		}
		w.table[id] = {id = id, model = e.model, world = e.global_transform, casts_shadow = .Casts_Shadow in e.flags}
	}
	return {
		time = w.time,
		delta_time = w.delta_time,
		draws = w.table,
		changed = &w.changed,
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
