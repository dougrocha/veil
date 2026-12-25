package main

import "core:log"
import "core:math/linalg"

import gfx "veil:graphics"
import "veil:handles"

EntityFlag :: enum {
	Renderable,
	Casts_Shadow,
	Camera,
	Pending_Destroy,
	Moved,
}

Entity :: struct {
	flags:                             bit_set[EntityFlag],
	local_transform:                   gfx.Transform,
	global_transform:                  gfx.Mat4x4,
	parent, first_child, next_sibling: EntityHandle,
	model:                             gfx.ModelHandle,
	camera:                            gfx.Camera,
}

EntityHandle :: handles.Handle(Entity)
INVALID_ENTITY :: EntityHandle{}

EntityDesc :: struct {
	flags:           bit_set[EntityFlag],
	local_transform: gfx.Transform,
	model:           gfx.ModelHandle,
	camera:          gfx.Camera,
}

entity_spawn :: proc(w: ^World, desc: EntityDesc, parent := INVALID_ENTITY) -> EntityHandle {
	if handles.pool_is_full(&w.entities) {
		log.errorf("entity_spawn: world full (%d)", MAX_ENTITIES)
		return INVALID_ENTITY
	}
	if parent != INVALID_ENTITY && !entity_alive(w, parent) {
		log.errorf("entity_spawn: parent is stale or being destroyed")
		return INVALID_ENTITY
	}
	assert(.Renderable not_in desc.flags || desc.model != gfx.INVALID_MODEL, "renderable entity without a model")

	e := Entity {
		flags           = desc.flags - {.Pending_Destroy},
		local_transform = desc.local_transform if desc.local_transform != {} else gfx.transform_create(),
		model           = desc.model,
		camera          = desc.camera,
		parent          = parent,
	}
	parent_global := linalg.MATRIX4F32_IDENTITY
	if parent != INVALID_ENTITY {
		p := entity_get(w, parent)
		parent_global = p.global_transform
		e.next_sibling = p.first_child
	}
	e.global_transform = parent_global * gfx.transform_to_matrix(e.local_transform)
	handle := handles.pool_alloc(&w.entities, e)
	if parent != INVALID_ENTITY do entity_get(w, parent).first_child = handle
	append(&w.changed, u32(handle.index) - 1)
	return handle
}

entity_spawn_model :: proc(
	w: ^World,
	model: gfx.ModelHandle,
	transform: gfx.Transform,
	casts_shadow := true,
	parent := INVALID_ENTITY,
) -> EntityHandle {
	flags: bit_set[EntityFlag] = {.Renderable}
	if casts_shadow do flags += {.Casts_Shadow}
	return entity_spawn(w, {flags = flags, local_transform = transform, model = model}, parent)
}

entity_spawn_camera :: proc(w: ^World, camera: gfx.Camera, parent := INVALID_ENTITY) -> EntityHandle {
	return entity_spawn(
		w,
		{flags = {.Camera}, local_transform = camera_rig_transform(camera), camera = camera},
		parent,
	)
}

entity_spawn_parts :: proc(
	w: ^World,
	parts: []gfx.ModelPart,
	transform: gfx.Transform,
	casts_shadow := true,
) -> EntityHandle {
	root := entity_spawn(w, {local_transform = transform})
	if root == INVALID_ENTITY do return root
	for part in parts do entity_spawn_model(w, part.model, part.transform, casts_shadow, parent = root)
	return root
}

entity_get :: proc(w: ^World, h: EntityHandle, loc := #caller_location) -> ^Entity {
	return handles.pool_get_live(&w.entities, h, loc)
}

entity_alive :: proc(w: ^World, h: EntityHandle) -> bool {
	return handles.pool_is_valid(&w.entities, h) && .Pending_Destroy not_in entity_get(w, h).flags
}

entity_queue_destroy :: proc(w: ^World, h: EntityHandle) {
	if !entity_alive(w, h) do return
	entity_get(w, h).flags += {.Pending_Destroy}
	append(&w.pending, h)
	append(&w.changed, u32(h.index) - 1)
}

entity_world_transform :: proc(w: ^World, h: EntityHandle) -> gfx.Transform {
	return gfx.transform_from_matrix(entity_get(w, h).global_transform)
}

entity_set_world_transform :: proc(w: ^World, h: EntityHandle, world: gfx.Transform) {
	e := entity_get(w, h)
	world_matrix := gfx.transform_to_matrix(world)
	e.local_transform = world
	if e.parent != INVALID_ENTITY {
		parent_global := entity_get(w, e.parent).global_transform
		e.local_transform = gfx.transform_from_matrix(linalg.inverse(parent_global) * world_matrix)
	}
	e.global_transform = world_matrix
	append(&w.changed, u32(h.index) - 1)
	for c := e.first_child; c != INVALID_ENTITY; {
		child := entity_get(w, c)
		entity_propagate(w, child, e.global_transform)
		c = child.next_sibling
	}
}

entity_mark_moved :: proc(w: ^World, h: EntityHandle) {
	e := entity_get(w, h)
	if .Moved in e.flags do return
	e.flags += {.Moved}
	append(&w.moved, h)
}
