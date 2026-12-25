package main

import "core:fmt"
import "core:log"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:math"
import "core:time"

import sdl "vendor:sdl3"

import gfx "veil:graphics"

main :: proc() {
	when ODIN_DEBUG {
		heap_tracker: mem.Tracking_Allocator
		mem.tracking_allocator_init(&heap_tracker, context.allocator)
		context.allocator = mem.tracking_allocator(&heap_tracker)
		defer {
			for _, leak in heap_tracker.allocation_map {
				fmt.eprintfln("leak: %d bytes at %v", leak.size, leak.location)
			}
			mem.tracking_allocator_destroy(&heap_tracker)
		}
	}

	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	ok := sdl.InitSubSystem({.VIDEO})
	if !ok {
		log.errorf("Failed to init")
		return
	}
	defer sdl.Quit()

	engine: gfx.Engine
	world: World
	width, height := u32(1280), u32(720)
	if v, ok := os.lookup_env("X_W", context.temp_allocator); ok { n, _ := strconv.parse_int(v); width = u32(n) }
	if v, ok := os.lookup_env("X_H", context.temp_allocator); ok { n, _ := strconv.parse_int(v); height = u32(n) }
	window: ^sdl.Window

	// Frame dumps compare pixels across runs, so a fixed size keeps a tiling compositor from resizing mid-capture.
	window_flags := sdl.WindowFlags{.VULKAN, .RESIZABLE}
	if width > 1280 do window_flags = {.VULKAN, .BORDERLESS}
	if _, dumping := os.lookup_env("VEIL_DUMP_FRAME", context.temp_allocator); dumping do window_flags -= {.RESIZABLE}

	window = sdl.CreateWindow("veil", i32(width), i32(height), window_flags)
	if window == nil {
		log.errorf("Failed to create window: %s", sdl.GetError())
		return
	}
	defer sdl.DestroyWindow(window)

	init_ok := gfx.engine_create(&engine, window, width, height)
	if !init_ok {
		log.errorf("Failed to initialize the engine")
		return
	}
	when ODIN_DEBUG do gfx.stats_track_heap(&engine, &heap_tracker)
	defer gfx.engine_destroy(&engine)

	ui_font, font_ok := gfx.font_load_default_system(&engine, 20)
	assert(font_ok, "no default system font found")
	defer gfx.font_destroy(&engine, &ui_font)

	world_create(&world)
	defer world_destroy(&world)

	last_frame_time := time.now()
	x_int :: proc(name: string) -> int {
		v, ok := os.lookup_env(name, context.temp_allocator)
		if !ok do return 0
		n, _ := strconv.parse_int(v)
		return n
	}
	x_points, x_spots, x_objs, x_lights := x_int("X_MOVE_POINTS"), x_int("X_MOVE_SPOTS"), x_int("X_MOVE_OBJS"), x_int("X_LIGHTS")
	x_step := x_int("X_STEP")
	_, bench_move := os.lookup_env("VEIL_BENCH_MOVE", context.temp_allocator)

	load_scene_from_env(&engine, &world)
	if !entity_alive(&world, world.active_camera) {
		world.active_camera = entity_spawn_camera(&world, gfx.camera_create())
	}

	if x_lights > 0 {
		for i in 0 ..< x_lights {
			a := f32(i) * 2.399963
			r := 11 * math.sqrt(f32(i) / f32(x_lights))
			light_spawn_point(&world.lights, gfx.PointLight{pos = {math.cos(a) * r, 1.5, math.sin(a) * r}, range = f32(max(x_int("X_RANGE"), 2)), shadow_near = 0.1, color = {1, .8, .6}, intensity = 1.5})
		}
	}
	if x_int("X_INSIDE") > 0 do entity_get(&world, world.active_camera).camera = gfx.camera_create({0, 1.5, 2}, yaw = -90, pitch = -10)
	x_frame := 0
	app := app_create()
	gfx.render_settings_from_env(&app.settings)

	main_loop: for {
		defer free_all(context.temp_allocator)

		ev: sdl.Event
		assert(entity_alive(&world, world.active_camera), "active camera was destroyed")
		active_cam := &entity_get(&world, world.active_camera).camera

		viewport := gfx.render_viewport(&engine)

		for sdl.PollEvent(&ev) {
			#partial switch ev.type {
			case .QUIT:
				break main_loop
			case .KEY_DOWN:
				fx := app_key(&app, &world, ev.key.scancode)
				if fx.mouse_capture_changed do _ = sdl.SetWindowRelativeMouseMode(window, app.mouse_captured)
			case .MOUSE_MOTION:
				if app.mouse_captured {
					camera_process_mouse_movement(active_cam, ev.motion.xrel, -ev.motion.yrel)
				} else if gizmo_dragging(app.gizmo) {
					mouse_pos, ok := mouse_to_pixels(window, &engine, ev.motion.x, ev.motion.y)
					if ok do gizmo_mouse_move(&app.gizmo, &world, world_camera(&world), mouse_pos, viewport)
				}
			case .MOUSE_BUTTON_DOWN:
				if !app.mouse_captured && ev.button.button == sdl.BUTTON_LEFT {
					mouse_pos, ok := mouse_to_pixels(window, &engine, ev.button.x, ev.button.y)
					if !ok do continue
					bounds := entity_bounds(&engine, &world, world.selected)
					if !gizmo_mouse_down(&app.gizmo, &world, world_camera(&world), mouse_pos, viewport, bounds) {
						world.selected = world_pick(&engine, &world, mouse_pos)
						if world.selected != INVALID_ENTITY {
							log.infof(
								"selected: %v",
								gfx.model_name(&engine, entity_get(&world, world.selected).model),
							)
						}
					}
				}
			case .MOUSE_BUTTON_UP:
				if ev.button.button == sdl.BUTTON_LEFT do gizmo_mouse_up(&app.gizmo)
			case .MOUSE_WHEEL:
				camera_process_mouse_scroll(active_cam, ev.wheel.y)
			case .WINDOW_PIXEL_SIZE_CHANGED:
				width = u32(ev.window.data1)
				height = u32(ev.window.data2)
			}
		}

		now := time.now()
		delta_time := f32(time.duration_seconds(time.diff(last_frame_time, now)))
		last_frame_time = now

		held := movement_keys()
		if bench_move do held += {.Right}
		camera_apply_movement(active_cam, held, delta_time)

		x_frame += 1
		{
			d := f32(0.01) if x_frame % 2 == 0 else f32(-0.01)
			for i in 0 ..< min(x_points, int(world.lights.point_light_count)) do world.lights.point_lights[i].pos.x += d
			for i in 0 ..< min(x_spots, int(world.lights.spot_light_count)) do world.lights.spot_lights[i].pos.x += d
			left := x_objs
			for &e in world.entities.values[2:world.entities.high_water] {
				if left == 0 do break
				if .Renderable not_in e.flags do continue
				e.local_transform.translation.x += d
				left -= 1
			}
			if x_step > 0 && x_frame > 100 do active_cam.position.x += f32(x_step) / 1000
		}
		world_flush(&world)
		world_update(&world, delta_time)
		packet := world_extract(&world)

		overlay := gfx.overlay_make()
		packet.settings = app.settings
		packet.overlay = &overlay
		gizmo_draw(&app.gizmo, &overlay, &world, packet.camera, entity_bounds(&engine, &world, world.selected))
		if app.show_stats && x_int("X_NOSTATS") == 0 {
			post := packet.camera.post
			post_line := post_control_line(post, app.post_control, gfx.bloom_levels(&engine, post.bloom_max_levels))
			gfx.stats_draw(&engine, &overlay, &ui_font, 10, 24, 24, {post_line})
		}

		gfx.engine_render(&engine, &packet, width, height)
	}
}
