package main

import "core:math/linalg"
import "core:testing"

import gfx "veil:graphics"

@(test)
test_set_world_transform_moves_children :: proc(t: ^testing.T) {
	w: World
	world_create(&w)
	defer world_destroy(&w)

	parent := entity_spawn(&w, {local_transform = gfx.transform_create()})
	child := entity_spawn(&w, {local_transform = gfx.transform_create(translation = {0, 1, 0})}, parent)
	grandchild := entity_spawn(&w, {local_transform = gfx.transform_create(translation = {0, 0, 2})}, child)

	entity_set_world_transform(&w, parent, gfx.transform_create(translation = {5, 0, 0}))

	near :: proc(a, b: gfx.Vec3) -> bool {return linalg.length(a - b) < 1e-5}
	testing.expect(t, near(entity_world_transform(&w, child).translation, {5, 1, 0}))
	testing.expect(t, near(entity_world_transform(&w, grandchild).translation, {5, 1, 2}))

	entity_set_world_transform(&w, child, gfx.transform_create(translation = {0, 0, 0}))
	testing.expect(t, near(entity_get(&w, child).local_transform.translation, {-5, 0, 0}))
	testing.expect(t, near(entity_world_transform(&w, grandchild).translation, {0, 0, 2}))
}

@(private = "file")
at :: proc(x: f32) -> gfx.Transform {return gfx.transform_create(translation = {x, 0, 0})}

@(private = "file")
world_x :: proc(w: ^World, h: EntityHandle) -> f32 {return gfx.matrix_translation(entity_get(w, h).global_transform).x}

@(test)
test_update_rebuilds_what_moved_and_its_children :: proc(t: ^testing.T) {
	w: World
	world_create(&w)
	defer world_destroy(&w)
	// The child takes the lower slot, so the update meets it before the parent that also moved.
	hole := entity_spawn(&w, {})
	parent := entity_spawn(&w, {local_transform = at(1)})
	entity_queue_destroy(&w, hole)
	world_flush(&w)
	child := entity_spawn(&w, {local_transform = at(10)}, parent)
	grandchild := entity_spawn(&w, {local_transform = at(100)}, child)
	bystander := entity_spawn(&w, {local_transform = at(5)})
	testing.expect(t, child.index < parent.index)
	testing.expect_value(t, world_x(&w, grandchild), 111)

	entity_set_local_transform(&w, parent, at(2))
	world_update(&w, 0)
	testing.expect_value(t, world_x(&w, grandchild), 112)

	entity_set_local_transform(&w, grandchild, at(300))
	entity_set_local_transform(&w, child, at(20))
	entity_set_local_transform(&w, parent, at(3))
	world_update(&w, 0)
	testing.expect_value(t, world_x(&w, parent), 3)
	testing.expect_value(t, world_x(&w, child), 23)
	testing.expect_value(t, world_x(&w, grandchild), 323)
	testing.expect_value(t, world_x(&w, bystander), 5)
	testing.expect(t, world_transforms_match(&w))

	// A child of an entity that is about to move follows it too.
	entity_set_local_transform(&w, parent, at(4))
	late := entity_spawn(&w, {local_transform = at(1000)}, grandchild)
	world_update(&w, 0)
	testing.expect_value(t, world_x(&w, late), 1324)
	testing.expect(t, world_transforms_match(&w))
}

@(test)
test_update_after_respawn_in_the_same_slot :: proc(t: ^testing.T) {
	w: World
	world_create(&w)
	defer world_destroy(&w)
	parents := [2]EntityHandle{entity_spawn(&w, {local_transform = at(1)}), entity_spawn(&w, {local_transform = at(2)})}
	old := entity_spawn(&w, {local_transform = at(10)}, parents[0])
	sibling := entity_spawn(&w, {local_transform = at(20)}, parents[0])
	world_update(&w, 0)

	// Moved and destroyed in the same frame, then the slot goes to a child of the other parent.
	entity_set_local_transform(&w, old, at(50))
	entity_queue_destroy(&w, old)
	world_flush(&w)
	new := entity_spawn(&w, {local_transform = at(30)}, parents[1])
	testing.expect(t, new.index == old.index && new != old)
	entity_set_local_transform(&w, parents[0], at(3))
	world_update(&w, 0)
	testing.expect_value(t, world_x(&w, new), 32)
	testing.expect_value(t, world_x(&w, sibling), 23)

	entity_set_local_transform(&w, parents[1], at(4))
	world_update(&w, 0)
	testing.expect_value(t, world_x(&w, new), 34)

	// A moved entity in a slot that stays empty is skipped.
	entity_set_local_transform(&w, new, at(60))
	entity_queue_destroy(&w, new)
	world_flush(&w)
	world_update(&w, 0)
	testing.expect(t, world_transforms_match(&w))
}

@(test)
test_update_follows_camera_and_attached_light :: proc(t: ^testing.T) {
	w: World
	world_create(&w)
	defer world_destroy(&w)
	w.active_camera = entity_spawn_camera(&w, gfx.camera_create())
	held := entity_spawn(&w, {local_transform = at(1)}, w.active_camera)
	light := light_spawn_point(&w.lights, {})
	light_attach_point(&w, light, held)
	world_update(&w, 0)
	before, light_before := world_x(&w, held), w.lights.point_lights[light].pos.x

	entity_get(&w, w.active_camera).camera.position.x += 5
	world_update(&w, 0)
	testing.expect(t, abs(world_x(&w, held) - before - 5) < 1e-5)
	testing.expect(t, abs(w.lights.point_lights[light].pos.x - light_before - 5) < 1e-5)
	testing.expect(t, world_transforms_match(&w))
}

@(test)
test_update_after_gizmo_drag :: proc(t: ^testing.T) {
	w: World
	world_create(&w)
	defer world_destroy(&w)
	parent := entity_spawn(&w, {local_transform = at(1)})
	w.selected = entity_spawn(&w, {local_transform = gfx.transform_create()}, parent)
	child := entity_spawn(&w, {local_transform = at(10)}, w.selected)
	world_update(&w, 0)

	cam := gfx.camera_create({0, 0, 10}, yaw = -90, pitch = 0)
	viewport := gfx.Vec2{1280, 720}
	origin := entity_world_transform(&w, w.selected).translation
	start, _ := gizmo_project(cam, origin + {gizmo_length(cam, origin) * 0.5, 0, 0}, viewport)
	end, _ := gizmo_project(cam, origin + {3, 0, 0}, viewport)
	gizmo: GizmoController
	testing.expect(t, gizmo_mouse_down(&gizmo, &w, cam, start, viewport, {radius = 1}))
	gizmo_mouse_move(&gizmo, &w, cam, end, viewport)
	dragged := world_x(&w, w.selected)
	testing.expect(t, dragged > 2)
	testing.expect(t, abs(world_x(&w, child) - dragged - 10) < 1e-4)

	world_update(&w, 0)
	testing.expect(t, abs(world_x(&w, w.selected) - dragged) < 1e-4)
	testing.expect(t, abs(world_x(&w, child) - dragged - 10) < 1e-4)
	testing.expect(t, world_transforms_match(&w))
}

// The debug build stops at a write that goes around the setter; this is the check it uses.
@(test)
test_transform_check_finds_a_direct_write :: proc(t: ^testing.T) {
	w: World
	world_create(&w)
	defer world_destroy(&w)
	parent := entity_spawn(&w, {local_transform = at(1)})
	child := entity_spawn(&w, {local_transform = at(10)}, parent)
	testing.expect(t, world_transforms_match(&w))
	entity_get(&w, child).local_transform.translation.x = 11
	testing.expect(t, !world_transforms_match(&w))
}
