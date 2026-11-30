package graphics

import "core:math/linalg"

CameraType :: enum {
	FirstPerson,
	ThirdPerson,
	Orbit,
	Free,
}

Perspective_Projection :: struct {
	fov_y: f32,
}

Fixed_Size :: struct {
	width, height: f32,
}

Fixed_Vertical :: struct {
	height: f32,
}

Ortho_Scaling_Mode :: union {
	Fixed_Size,
	Fixed_Vertical,
}

Ortho_Projection :: struct {
	scaling_mode: Ortho_Scaling_Mode,
}

Projection :: union {
	Perspective_Projection,
	Ortho_Projection,
}

ortho_extents_from_scaling_mode :: proc(mode: Ortho_Scaling_Mode, aspect: f32) -> (left, right, bottom, top: f32) {
	switch m in mode {
	case Fixed_Size:
		left, right = -m.width * 0.5, m.width * 0.5
		bottom, top = -m.height * 0.5, m.height * 0.5
	case Fixed_Vertical:
		half_h := m.height * 0.5
		half_w := half_h * aspect
		left, right = -half_w, half_w
		bottom, top = -half_h, half_h
	}
	return
}

Camera :: struct {
	name:              string,
	position:          Vec3,
	front:             Vec3,
	up:                Vec3,
	right:             Vec3,
	world_up:          Vec3,
	yaw:               f32,
	pitch:             f32,
	movement_speed:    f32,
	mouse_sensitivity: f32,
	control_type:      CameraType,
	orbit_target:      Vec3,
	orbit_distance:    f32,
	projection:        Projection,
	near:              f32,
	far:               f32,
	post:              PostSettings,
}

camera_create :: proc(
	position: Vec3 = {0, 0, 0},
	world_up: Vec3 = {0, 1, 0},
	yaw: f32 = -90,
	pitch: f32 = 0,
) -> Camera {
	c := Camera {
		position = position,
		world_up = world_up,
		yaw = yaw,
		pitch = pitch,
		movement_speed = 10,
		mouse_sensitivity = 0.1,
		control_type = .Free,
		projection = Perspective_Projection{fov_y = linalg.to_radians(f32(60))},
		near = 0.1,
		far = 100.0,
		post = POST_SETTINGS_DEFAULT,
	}
	camera_update_vectors(&c)
	return c
}

camera_update_vectors :: proc(camera: ^Camera) {
	yaw_r := linalg.to_radians(camera.yaw)
	pitch_r := linalg.to_radians(camera.pitch)

	front := Vec3 {
		linalg.cos(yaw_r) * linalg.cos(pitch_r),
		linalg.sin(pitch_r),
		linalg.sin(yaw_r) * linalg.cos(pitch_r),
	}
	camera.front = linalg.normalize(front)

	camera.right = linalg.normalize(linalg.cross(camera.front, camera.world_up))
	camera.up = linalg.normalize(linalg.cross(camera.right, camera.front))

	if camera.control_type == .Orbit {
		camera.position = camera.orbit_target - camera.front * camera.orbit_distance
	}
}

camera_orbit_begin :: proc(c: ^Camera, target: Vec3) {
	c.orbit_target = target

	to_target := target - c.position
	dist := linalg.length(to_target)
	c.orbit_distance = max(dist, MIN_ORBIT_DISTANCE)

	if dist > 0.0001 {
		front := to_target / dist
		c.pitch = linalg.to_degrees(linalg.asin(clamp(front.y, -1, 1)))
		c.yaw = linalg.to_degrees(linalg.atan2(front.z, front.x))
	}

	c.control_type = .Orbit
	camera_update_vectors(c)
}

camera_get_view_matrix :: proc(c: Camera) -> Mat4x4 {
	return linalg.matrix4_look_at_f32(c.position, c.position + c.front, c.up)
}

camera_get_projection_matrix :: proc(c: Camera, aspect: f32) -> Mat4x4 {
	switch p in c.projection {
	case Perspective_Projection:
		return matrix4_perspective_z0_f32(p.fov_y, aspect, c.near, c.far)
	case Ortho_Projection:
		left, right, bottom, top := ortho_extents_from_scaling_mode(p.scaling_mode, aspect)
		return matrix4_ortho3d_z0_f32(left, right, bottom, top, c.near, c.far)
	}
	return {}
}

// Unprojects a screen-space mouse position into a world-space ray.
// mouse_pos and viewport_size are both in pixels (mouse_pos: top-left origin).
screen_to_world_ray :: proc(camera: Camera, mouse_pos: Vec2, viewport_size: Vec2) -> (origin: Vec3, dir: Vec3) {
	ndc_xy := screen_to_ndc(mouse_pos, viewport_size)
	ndc := Vec3{ndc_xy.x, ndc_xy.y, 1}

	aspect := viewport_size.x / viewport_size.y
	inverse_proj := linalg.inverse(camera_get_projection_matrix(camera, aspect))
	inverse_view := linalg.inverse(camera_get_view_matrix(camera))

	clip := Vec4{ndc.x, ndc.y, ndc.z, 1}
	view_pos := inverse_proj * clip
	view_pos.xyz /= view_pos.w

	world_pos := (inverse_view * Vec4{view_pos.x, view_pos.y, view_pos.z, 1}).xyz

	origin = camera.position
	dir = linalg.normalize(world_pos - origin)
	return
}

MIN_ORBIT_DISTANCE :: 0.1
