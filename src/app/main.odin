package main

import "core:fmt"
import "core:log"
import "core:mem"
import "core:os"
import "core:time"

import sdl "vendor:sdl3"

import gfx "veil:graphics"
import backend "veil:graphics/backend"

g_engine: ^gfx.Engine
g_world: ^World
g_app: ^App
g_window: ^sdl.Window

main :: proc() {
	if modal_parent() do return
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
	window: ^sdl.Window

	// Frame dumps compare pixels across runs, so a fixed size keeps a tiling compositor from resizing mid-capture.
	window_flags := sdl.WindowFlags{.VULKAN, .RESIZABLE}
	if _, dumping := os.lookup_env("VEIL_DUMP_FRAME", context.temp_allocator); dumping do window_flags -= {.RESIZABLE}

	window = probe_window_create(window_flags)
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
	_, bench_move := os.lookup_env("VEIL_BENCH_MOVE", context.temp_allocator)

	load_scene_from_env(&engine, &world)
	if !entity_alive(&world, world.active_camera) {
		world.active_camera = entity_spawn_camera(&world, gfx.camera_create())
	}

	app := app_create()
	gfx.render_settings_from_env(&app.settings)

	g_engine, g_world, g_app, g_window = &engine, &world, &app, window
	probe_ctx := context
	if probe.mode == "modal" && probe.fix {
		modal_draw = proc() {
			w, h: i32
			sdl.GetWindowSizeInPixels(g_window, &w, &h)
			world_update(g_world, 0)
			packet := world_extract(g_world)
			overlay := gfx.overlay_make()
			packet.settings = g_app.settings
			packet.overlay = &overlay
			t := time.tick_now()
			gfx.engine_render(g_engine, &packet, u32(w), u32(h))
			append(&probe.samples, time.duration_milliseconds(time.tick_since(t)))
			probe_drawn()
		}
		_ = sdl.AddEventWatch(modal_watch, &probe_ctx)
	}

	main_loop: for {
		defer free_all(context.temp_allocator)

		ev: sdl.Event
		assert(entity_alive(&world, world.active_camera), "active camera was destroyed")
		active_cam := &entity_get(&world, world.active_camera).camera

		viewport := gfx.render_viewport(&engine)
		if probe_step(&engine) do break main_loop
		if probe.fix {
			// Crude render-on-demand: nothing changed, so sleep until an event (or 250 ms).
			minimized := .MINIMIZED in sdl.GetWindowFlags(window)
			active := bench_move || movement_keys() != {} || app.settings.particles || probe.mode == "resize" || probe.mode == "latency" || probe.mode == "modal"
			if minimized {
				_ = sdl.WaitEventTimeout(nil, 250)
				probe.redraw = 2
				ev2: sdl.Event
				for sdl.PollEvent(&ev2) {}
				continue
			}
			if probe.redraw > 0 do probe.redraw -= 1
			else if minimized || !active {
				if !sdl.WaitEventTimeout(nil, 250) do continue
				probe.redraw = 2
				last_frame_time = time.now()
			}
		}
		if probe.mode == "latency" do backend.latency_poll(&engine.vk_ctx, &engine.swapchain)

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

		world_flush(&world)
		world_update(&world, delta_time)
		packet := world_extract(&world)

		overlay := gfx.overlay_make()
		packet.settings = app.settings
		packet.overlay = &overlay
		gizmo_draw(&app.gizmo, &overlay, &world, packet.camera, entity_bounds(&engine, &world, world.selected))
		if app.show_stats {
			post := packet.camera.post
			post_line := post_control_line(post, app.post_control, gfx.bloom_levels(&engine, post.bloom_max_levels))
			gfx.stats_draw(&engine, &overlay, &ui_font, 10, 24, 24, {post_line})
		}

		rs := time.tick_now()
		if probe.phase == 0 || probe.phase == 1 {
			w, h: i32
			sdl.GetWindowSizeInPixels(window, &w, &h)
			if w > 0 do width, height = u32(w), u32(h)
		}
		gfx.engine_render(&engine, &packet, width, height)
		probe_drawn()
		if probe.mode == "resize" && probe.phase == 2 do append(&probe.samples, time.duration_milliseconds(time.tick_since(rs)))
	}
}
