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
