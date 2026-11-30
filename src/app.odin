package main

import "core:log"
import "core:math/linalg"
import gfx "veil:graphics"
import sdl "vendor:sdl3"

App :: struct {
	settings:       gfx.RenderSettings,
	gizmo:          GizmoController,
	post_control:   PostControl,
	show_stats:     bool,
	mouse_captured: bool,
}

AppEffects :: struct {
	mouse_capture_changed: bool,
}

app_create :: proc() -> App {
	return {settings = gfx.RENDER_SETTINGS_DEFAULT, show_stats = true}
}

app_key :: proc(app: ^App, world: ^World, key: sdl.Scancode) -> (fx: AppEffects) {
	cam := &entity_get(world, world.active_camera).camera
	#partial switch key {
	case .ESCAPE:
		gizmo_cancel(&app.gizmo)
		app.mouse_captured = !app.mouse_captured
		fx.mouse_capture_changed = true
	case .G:
		gizmo_set_mode(&app.gizmo, .Translate)
	case .R:
		gizmo_set_mode(&app.gizmo, .Rotate)
	case .L:
		gizmo_toggle_space(&app.gizmo)
	case ._1:
		cam.near, cam.far = 0.1, 100.0
	case ._2:
		cam.near, cam.far = 100.0, 200.0
	case ._3:
		cam.near, cam.far = 200.0, 500.0
	case ._4:
		cam.near, cam.far = 500.0, 5000.0
	case .F3:
		app.show_stats = !app.show_stats
	case .B:
		app.settings.shading_model = .Blinn_Phong if app.settings.shading_model == .Ggx else .Ggx
		log.infof("shading model: %v", app.settings.shading_model)
	case .C:
		app.settings.cascade_colors = !app.settings.cascade_colors
	case .V:
		app.settings.shadows = !app.settings.shadows
		log.infof("shadows: %v", app.settings.shadows)
	case .P:
		app.settings.lights ~= {.Point}
		log.infof("lights: %v", app.settings.lights)
	case .K:
		app.settings.lights ~= {.Spot}
		log.infof("lights: %v", app.settings.lights)
	case .J:
		app.settings.lights ~= {.Directional}
		log.infof("lights: %v", app.settings.lights)
	case .LEFT:
		post_control_cycle(&app.post_control, -1)
	case .RIGHT:
		post_control_cycle(&app.post_control, 1)
	case .UP:
		post_control_step(&cam.post, app.post_control, 1)
	case .DOWN:
		post_control_step(&cam.post, app.post_control, -1)
	case .X:
		app.settings.particles = !app.settings.particles
		log.infof("particles: %v", app.settings.particles)
	case .O:
		switch _ in cam.projection {
		case gfx.Perspective_Projection:
			cam.projection = gfx.Ortho_Projection {
				scaling_mode = gfx.Fixed_Vertical{height = 10},
			}
		case gfx.Ortho_Projection:
			cam.projection = gfx.Perspective_Projection {
				fov_y = linalg.to_radians(f32(60)),
			}
		}
	case .T:
		if cam.control_type == .Orbit {
			cam.control_type = .Free
		} else {
			target := gfx.Vec3{0, 0, 0}
			if entity_alive(world, world.selected) {
				target = gfx.matrix_translation(entity_get(world, world.selected).global_transform)
			}
			gfx.camera_orbit_begin(cam, target)
		}
	}
	return
}
