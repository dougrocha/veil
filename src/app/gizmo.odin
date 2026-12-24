package main

import "core:math"
import "core:math/linalg"
import gfx "veil:graphics"

GIZMO_SCREEN_SCALE :: 0.15
GIZMO_HEAD_LENGTH :: 0.18
GIZMO_HEAD_WIDTH :: 0.08
GIZMO_END_ON_THRESHOLD :: 0.94
GIZMO_HIT_RADIUS_PX :: 9.0
GIZMO_RING_SEGMENTS :: 48
GIZMO_RING_SCALE :: 0.9
GIZMO_RING_GAP :: 0.012
GIZMO_RING_MIN_RADIUS :: 0.035

GizmoMode :: enum {
	Translate,
	Rotate,
}

GizmoSpace :: enum {
	World,
	Local,
}

GizmoAxis :: enum {
	None,
	X,
	Y,
	Z,
}

GIZMO_AXES :: [3]GizmoAxis{.X, .Y, .Z}

gizmo_axis_direction :: proc(transform: gfx.Transform, axis: GizmoAxis) -> gfx.Vec3 {
	switch axis {
	case .X:
		return gfx.transform_right(transform)
	case .Y:
		return gfx.transform_up(transform)
	case .Z:
		return -gfx.transform_forward(transform)
	case .None:
		return {}
	}
	return {}
}

gizmo_translation_axis_direction :: proc(transform: gfx.Transform, axis: GizmoAxis, space: GizmoSpace) -> gfx.Vec3 {
	if space == .Local do return gizmo_axis_direction(transform, axis)
	switch axis {
	case .X:
		return {1, 0, 0}
	case .Y:
		return {0, 1, 0}
	case .Z:
		return {0, 0, 1}
	case .None:
		return {}
	}
	return {}
}

gizmo_axis_color :: proc(axis: GizmoAxis, active: bool) -> gfx.Vec4 {
	if active do return {1, 1, 0.3, 1}
	switch axis {
	case .X:
		return {1, 0.15, 0.15, 1}
	case .Y:
		return {0.2, 1, 0.2, 1}
	case .Z:
		return {0.2, 0.4, 1, 1}
	case .None:
		return {}
	}
	return {}
}

gizmo_length :: proc(cam: gfx.Camera, origin: gfx.Vec3) -> f32 {
	depth := linalg.dot(origin - cam.position, cam.front)
	return max(depth, cam.near) * f32(GIZMO_SCREEN_SCALE)
}

gizmo_rotation_radius :: proc(cam: gfx.Camera, transform: gfx.Transform, bounds: gfx.BoundingSphere) -> f32 {
	depth := max(linalg.dot(transform.translation - cam.position, cam.front), cam.near)
	scale := transform.scale
	max_scale := max(math.abs(scale.x), math.abs(scale.y), math.abs(scale.z))
	model_reach := (bounds.radius + linalg.length(bounds.center)) * max_scale
	return min(
		gizmo_length(cam, transform.translation) * f32(GIZMO_RING_SCALE),
		max(model_reach + depth * f32(GIZMO_RING_GAP), depth * f32(GIZMO_RING_MIN_RADIUS)),
	)
}

gizmo_project :: proc(cam: gfx.Camera, point: gfx.Vec3, viewport: gfx.Vec2) -> (gfx.Vec2, bool) {
	clip :=
		gfx.camera_get_projection_matrix(cam, viewport.x / viewport.y) *
		gfx.camera_get_view_matrix(cam) *
		gfx.Vec4{point.x, point.y, point.z, 1}
	if clip.w <= 0 || clip.z < 0 do return {}, false
	return gfx.ndc_to_screen(clip.xy / clip.w, viewport), true
}

gizmo_point_segment_distance_sq :: proc(point, a, b: gfx.Vec2) -> f32 {
	ab := b - a
	length_sq := linalg.dot(ab, ab)
	if length_sq < 1e-6 do return linalg.dot(point - a, point - a)
	t := math.clamp(linalg.dot(point - a, ab) / length_sq, 0, 1)
	delta := point - (a + ab * t)
	return linalg.dot(delta, delta)
}

gizmo_drag_parameter :: proc(
	cam: gfx.Camera,
	axis_origin, axis_direction: gfx.Vec3,
	mouse_pos, viewport: gfx.Vec2,
) -> (
	f32,
	bool,
) {
	if viewport.x <= 0 || viewport.y <= 0 do return 0, false
	ray_origin, ray_dir := gfx.screen_to_world_ray(cam, mouse_pos, viewport)
	axis_ray_dot := linalg.dot(axis_direction, ray_dir)
	denominator := 1 - axis_ray_dot * axis_ray_dot
	if denominator < 0.01 do return 0, false
	from_axis := ray_origin - axis_origin
	parameter := (linalg.dot(axis_direction, from_axis) - axis_ray_dot * linalg.dot(ray_dir, from_axis)) / denominator
	return parameter, true
}

gizmo_ring_point :: proc(transform: gfx.Transform, axis: GizmoAxis, radius, angle: f32) -> gfx.Vec3 {
	normal := gizmo_axis_direction(transform, axis)
	first: gfx.Vec3
	switch axis {
	case .X:
		first = gfx.transform_up(transform)
	case .Y:
		first = -gfx.transform_forward(transform)
	case .Z:
		first = gfx.transform_right(transform)
	case .None:
		return transform.translation
	}
	second := linalg.cross(normal, first)
	return transform.translation + radius * (first * math.cos(angle) + second * math.sin(angle))
}

gizmo_visible_ring_segment :: proc(
	cam: gfx.Camera,
	transform: gfx.Transform,
	axis: GizmoAxis,
	from, to: gfx.Vec3,
) -> (
	gfx.Vec3,
	gfx.Vec3,
	bool,
) {
	view_dir := linalg.normalize(cam.position - transform.translation)
	normal := gizmo_axis_direction(transform, axis)
	front_dir := view_dir - normal * linalg.dot(view_dir, normal)
	if linalg.dot(front_dir, front_dir) < 0.01 {
		front_dir = cam.up - normal * linalg.dot(cam.up, normal)
		if linalg.dot(front_dir, front_dir) < 0.01 {
			front_dir = cam.right - normal * linalg.dot(cam.right, normal)
		}
	}
	front_dir = linalg.normalize(front_dir)

	from_depth := linalg.dot(from - transform.translation, front_dir)
	to_depth := linalg.dot(to - transform.translation, front_dir)
	if from_depth <= 0 && to_depth <= 0 do return {}, {}, false
	if from_depth >= 0 && to_depth >= 0 do return from, to, true

	crossing := from + (to - from) * (from_depth / (from_depth - to_depth))
	if from_depth > 0 do return from, crossing, true
	return crossing, to, true
}

gizmo_pick_rotation :: proc(
	cam: gfx.Camera,
	transform: gfx.Transform,
	bounds: gfx.BoundingSphere,
	mouse_pos, viewport: gfx.Vec2,
) -> GizmoAxis {
	if viewport.x <= 0 || viewport.y <= 0 do return .None
	if linalg.dot(transform.translation - cam.position, cam.front) <= cam.near do return .None
	radius := gizmo_rotation_radius(cam, transform, bounds)
	best := f32(GIZMO_HIT_RADIUS_PX * GIZMO_HIT_RADIUS_PX)
	result: GizmoAxis = .None
	for axis in GIZMO_AXES {
		for segment in 0 ..< GIZMO_RING_SEGMENTS {
			angle0 := 2 * math.PI * f32(segment) / f32(GIZMO_RING_SEGMENTS)
			angle1 := 2 * math.PI * f32(segment + 1) / f32(GIZMO_RING_SEGMENTS)
			world0 := gizmo_ring_point(transform, axis, radius, angle0)
			world1 := gizmo_ring_point(transform, axis, radius, angle1)
			segment_visible: bool
			world0, world1, segment_visible = gizmo_visible_ring_segment(cam, transform, axis, world0, world1)
			if !segment_visible do continue
			point0, visible0 := gizmo_project(cam, world0, viewport)
			point1, visible1 := gizmo_project(cam, world1, viewport)
			if !visible0 || !visible1 do continue
			distance_sq := gizmo_point_segment_distance_sq(mouse_pos, point0, point1)
			if distance_sq < best {
				best = distance_sq
				result = axis
			}
		}
	}
	return result
}

gizmo_rotation_radial :: proc(
	cam: gfx.Camera,
	center, axis: gfx.Vec3,
	mouse_pos, viewport: gfx.Vec2,
) -> (
	gfx.Vec3,
	bool,
) {
	if viewport.x <= 0 || viewport.y <= 0 do return {}, false
	ray_origin, ray_dir := gfx.screen_to_world_ray(cam, mouse_pos, viewport)
	denominator := linalg.dot(axis, ray_dir)
	if math.abs(denominator) < 0.05 do return {}, false
	distance := linalg.dot(axis, center - ray_origin) / denominator
	if distance <= 0 do return {}, false
	radial := ray_origin + ray_dir * distance - center
	if linalg.dot(radial, radial) < 1e-8 do return {}, false
	return linalg.normalize(radial), true
}

gizmo_draw_rotation_sweep :: proc(
	overlay: ^gfx.Overlay,
	center, axis, start_radial: gfx.Vec3,
	radius, angle: f32,
	color: gfx.Vec4,
) {
	if math.abs(angle) < 1e-4 do return
	steps := max(1, int(math.ceil(math.abs(angle) * f32(GIZMO_RING_SEGMENTS) / (2 * math.PI))))
	side := linalg.cross(axis, start_radial)
	point_at :: proc(center, start, side: gfx.Vec3, radius, angle: f32) -> gfx.Vec3 {
		return center + radius * (start * math.cos(angle) + side * math.sin(angle))
	}

	fill := gfx.Vec4{color.x, color.y, color.z, 0.16}
	previous := point_at(center, start_radial, side, radius, 0)
	for step in 1 ..= steps {
		fraction := f32(step) / f32(steps)
		current := point_at(center, start_radial, side, radius, angle * fraction)
		gfx.overlay_sector_triangle(overlay, center, previous, current, fill)
		previous = current
	}
	gfx.overlay_line(overlay, center, center + start_radial * radius, color, on_top = true)
	gfx.overlay_line(overlay, center, previous, color, on_top = true)
}

gizmo_draw_rotation :: proc(
	overlay: ^gfx.Overlay,
	cam: gfx.Camera,
	transform: gfx.Transform,
	bounds: gfx.BoundingSphere,
	active: GizmoAxis = .None,
	dragging := false,
	start_radial: gfx.Vec3 = {},
	sweep_angle: f32 = 0,
) {
	if linalg.dot(transform.translation - cam.position, cam.front) <= cam.near do return
	radius := gizmo_rotation_radius(cam, transform, bounds)
	if dragging && active != .None {
		gizmo_draw_rotation_sweep(
			overlay,
			transform.translation,
			gizmo_axis_direction(transform, active),
			start_radial,
			radius,
			sweep_angle,
			gizmo_axis_color(active, false),
		)
	}
	for axis in GIZMO_AXES {
		if dragging && axis != active do continue
		color := gizmo_axis_color(axis, false)
		for segment in 0 ..< GIZMO_RING_SEGMENTS {
			angle0 := 2 * math.PI * f32(segment) / f32(GIZMO_RING_SEGMENTS)
			angle1 := 2 * math.PI * f32(segment + 1) / f32(GIZMO_RING_SEGMENTS)
			point0 := gizmo_ring_point(transform, axis, radius, angle0)
			point1 := gizmo_ring_point(transform, axis, radius, angle1)
			if !dragging || axis != active {
				visible: bool
				point0, point1, visible = gizmo_visible_ring_segment(cam, transform, axis, point0, point1)
				if !visible do continue
			}
			gfx.overlay_line(overlay, point0, point1, color, on_top = true)
		}
	}
}

gizmo_pick_translation :: proc(
	cam: gfx.Camera,
	transform: gfx.Transform,
	mouse_pos, viewport: gfx.Vec2,
	space: GizmoSpace = .World,
) -> GizmoAxis {
	if viewport.x <= 0 || viewport.y <= 0 do return .None
	if linalg.dot(transform.translation - cam.position, cam.front) <= cam.near do return .None
	length := gizmo_length(cam, transform.translation)
	origin_px, visible := gizmo_project(cam, transform.translation, viewport)
	if !visible do return .None

	best := f32(GIZMO_HIT_RADIUS_PX * GIZMO_HIT_RADIUS_PX)
	result: GizmoAxis = .None
	for axis in GIZMO_AXES {
		tip := transform.translation + gizmo_translation_axis_direction(transform, axis, space) * length
		tip_px, tip_visible := gizmo_project(cam, tip, viewport)
		if !tip_visible do continue
		distance_sq := gizmo_point_segment_distance_sq(mouse_pos, origin_px, tip_px)
		if distance_sq < best {
			best = distance_sq
			result = axis
		}
	}
	return result
}

gizmo_draw_translation :: proc(
	overlay: ^gfx.Overlay,
	cam: gfx.Camera,
	transform: gfx.Transform,
	active: GizmoAxis = .None,
	dragging := false,
	space: GizmoSpace = .World,
) {
	origin := transform.translation
	length := gizmo_length(cam, origin)
	if linalg.dot(origin - cam.position, cam.front) <= cam.near do return
	if dragging && active != .None {
		direction := gizmo_translation_axis_direction(transform, active, space)
		color := gizmo_axis_color(active, false)
		guide_color := gfx.Vec4{color.x * 0.35, color.y * 0.35, color.z * 0.35, 1}
		extent := max(cam.far, length * 20)
		gfx.overlay_line(overlay, origin - direction * extent, origin + direction * extent, guide_color, on_top = true)
	}

	for axis in GIZMO_AXES {
		if dragging && axis != active do continue
		direction := gizmo_translation_axis_direction(transform, axis, space)
		color := gizmo_axis_color(axis, false)
		tip := origin + direction * length
		gfx.overlay_line(overlay, origin, tip, color, on_top = true)

		view_dir := linalg.normalize(cam.position - tip)
		side := linalg.cross(direction, view_dir)
		if linalg.dot(side, side) < 1e-6 do side = cam.right
		side = linalg.normalize(side)

		if math.abs(linalg.dot(direction, view_dir)) >= GIZMO_END_ON_THRESHOLD {
			radius := length * f32(GIZMO_HEAD_WIDTH)
			right := cam.right * radius
			up := cam.up * radius
			gfx.overlay_line(overlay, tip + right, tip + up, color, on_top = true)
			gfx.overlay_line(overlay, tip + up, tip - right, color, on_top = true)
			gfx.overlay_line(overlay, tip - right, tip - up, color, on_top = true)
			gfx.overlay_line(overlay, tip - up, tip + right, color, on_top = true)
		} else {
			base := tip - direction * length * f32(GIZMO_HEAD_LENGTH)
			wing := side * length * f32(GIZMO_HEAD_WIDTH)
			gfx.overlay_line(overlay, tip, base + wing, color, on_top = true)
			gfx.overlay_line(overlay, tip, base - wing, color, on_top = true)
		}
	}
}

TranslateDrag :: struct {
	origin, direction: gfx.Vec3,
	start_parameter:   f32,
}

RotateDrag :: struct {
	origin, axis:                  gfx.Vec3,
	start_radial, previous_radial: gfx.Vec3,
	sweep_angle:                   f32,
}

GizmoDrag :: union {
	TranslateDrag,
	RotateDrag,
}

GizmoController :: struct {
	mode:        GizmoMode,
	space:       GizmoSpace,
	active_axis: GizmoAxis,
	drag:        GizmoDrag,
}

gizmo_dragging :: proc(gc: GizmoController) -> bool {
	return gc.drag != nil
}

gizmo_set_mode :: proc(gc: ^GizmoController, mode: GizmoMode) {
	gc.drag = nil
	gc.active_axis = .None
	gc.mode = mode
}

gizmo_toggle_space :: proc(gc: ^GizmoController) {
	if gc.mode != .Translate do return
	gc.drag = nil
	gc.active_axis = .None
	gc.space = .Local if gc.space == .World else .World
}

gizmo_cancel :: proc(gc: ^GizmoController) {
	gc.drag = nil
}

gizmo_mouse_down :: proc(
	gc: ^GizmoController,
	world: ^World,
	cam: gfx.Camera,
	mouse_pos, viewport: gfx.Vec2,
	bounds: gfx.BoundingSphere,
) -> bool {
	axis: GizmoAxis = .None
	if entity_alive(world, world.selected) {
		transform := entity_world_transform(world, world.selected)
		if gc.mode == .Translate {
			axis = gizmo_pick_translation(cam, transform, mouse_pos, viewport, gc.space)
		} else {
			axis = gizmo_pick_rotation(cam, transform, bounds, mouse_pos, viewport)
		}
	}

	gc.drag = nil
	gc.active_axis = axis
	if axis == .None do return false

	selected := entity_world_transform(world, world.selected)
	origin := selected.translation
	if gc.mode == .Translate {
		direction := gizmo_translation_axis_direction(selected, axis, gc.space)
		if start, ok := gizmo_drag_parameter(cam, origin, direction, mouse_pos, viewport); ok {
			gc.drag = TranslateDrag{origin, direction, start}
		}
	} else {
		normal := gizmo_axis_direction(selected, axis)
		if radial, ok := gizmo_rotation_radial(cam, origin, normal, mouse_pos, viewport); ok {
			gc.drag = RotateDrag{origin, normal, radial, radial, 0}
		}
	}
	return true
}

gizmo_mouse_move :: proc(gc: ^GizmoController, world: ^World, cam: gfx.Camera, mouse_pos, viewport: gfx.Vec2) {
	if gc.drag == nil do return
	handle := world.selected
	if !entity_alive(world, handle) {
		gc.drag = nil
		return
	}
	transform := entity_world_transform(world, handle)

	switch &d in gc.drag {
	case TranslateDrag:
		parameter, ok := gizmo_drag_parameter(cam, d.origin, d.direction, mouse_pos, viewport)
		if !ok do return
		transform.translation = d.origin + d.direction * (parameter - d.start_parameter)
		entity_set_world_transform(world, handle, transform)
	case RotateDrag:
		radial, ok := gizmo_rotation_radial(cam, d.origin, d.axis, mouse_pos, viewport)
		if !ok do return
		angle := math.atan2(
			linalg.dot(d.axis, linalg.cross(d.previous_radial, radial)),
			linalg.dot(d.previous_radial, radial),
		)
		step := linalg.quaternion_angle_axis_f32(angle, d.axis)
		transform.rotation = linalg.normalize(step * transform.rotation)
		entity_set_world_transform(world, handle, transform)
		d.sweep_angle += angle
		if d.sweep_angle >= 2 * math.PI do d.sweep_angle -= 2 * math.PI
		if d.sweep_angle <= -2 * math.PI do d.sweep_angle += 2 * math.PI
		d.previous_radial = radial
	}
}

gizmo_mouse_up :: proc(gc: ^GizmoController) {
	gc.drag = nil
}

gizmo_draw :: proc(
	gc: ^GizmoController,
	overlay: ^gfx.Overlay,
	world: ^World,
	cam: gfx.Camera,
	bounds: gfx.BoundingSphere,
) {
	if !entity_alive(world, world.selected) do return
	transform := entity_world_transform(world, world.selected)
	switch d in gc.drag {
	case nil:
		if gc.mode == .Translate {
			gizmo_draw_translation(overlay, cam, transform, gc.active_axis, false, gc.space)
		} else {
			gizmo_draw_rotation(overlay, cam, transform, bounds, gc.active_axis)
		}
	case TranslateDrag:
		gizmo_draw_translation(overlay, cam, transform, gc.active_axis, true, gc.space)
	case RotateDrag:
		gizmo_draw_rotation(overlay, cam, transform, bounds, gc.active_axis, true, d.start_radial, d.sweep_angle)
	}
}
