package main

import "core:fmt"
import "core:log"
import "core:mem"
import "core:os"
import "core:time"

import sdl "vendor:sdl3"

import gfx "veil:graphics"

SKIPPED_FRAME_WAIT_MS :: 10
// While idle, how often to draw anyway, for what sends no event: a shader edit, Ctrl-C, or a change nobody listed.
IDLE_WAIT_MS :: 250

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
	window: ^sdl.Window

	// Frame dumps compare pixels across runs, so a fixed size keeps a tiling compositor from resizing mid-capture.
	_, dumping := os.lookup_env("VEIL_DUMP_FRAME", context.temp_allocator)
	window_flags := sdl.WindowFlags{.VULKAN, .RESIZABLE}
	// The old text on macOS has one fixed pixel size, so it would shrink there.
	when ODIN_OS != .Darwin do window_flags += {.HIGH_PIXEL_DENSITY}
	if dumping do window_flags -= {.RESIZABLE, .HIGH_PIXEL_DENSITY}

	window = sdl.CreateWindow("veil", i32(width), i32(height), window_flags)
	if window == nil {
		log.errorf("Failed to create window: %s", sdl.GetError())
		return
	}
	defer sdl.DestroyWindow(window)
	pixels_w, pixels_h: i32
	if sdl.GetWindowSizeInPixels(window, &pixels_w, &pixels_h) do width, height = u32(pixels_w), u32(pixels_h)

	init_ok := gfx.engine_create(&engine, window, width, height, {app_textures = STATS_TEXTURES})
	if !init_ok {
		log.errorf("Failed to initialize the engine")
		return
	}
	when ODIN_DEBUG do gfx.stats_track_heap(&engine, &heap_tracker)
	defer gfx.engine_destroy(&engine)

	stats_overlay: StatsOverlay
	stats_ok := stats_overlay_create(&stats_overlay, &engine)
	assert(stats_ok, "could not set up the stats text")
	defer stats_overlay_destroy(&stats_overlay, &engine)

	world_create(&world)
	defer world_destroy(&world)

	last_frame_time := time.now()
	_, bench_move := os.lookup_env("VEIL_BENCH_MOVE", context.temp_allocator)

	load_scene_from_env(&engine, &world)
	if !entity_alive(&world, world.active_camera) {
		world.active_camera = entity_spawn_camera(&world, gfx.camera_create())
	}

	app := app_create()
	// The stats text changes from run to run.
	if dumping do app.show_stats = false
	gfx.render_settings_from_env(&app.settings)

	redraw: Redraw
	redraw_request(&redraw, time.tick_now())
	// These count frames, so they never wait.
	draw_always := bench_move || engine.bench.enabled || engine.frame_dump.enabled

	main_loop: for {
		defer free_all(context.temp_allocator)

		ev: sdl.Event
		assert(entity_alive(&world, world.active_camera), "active camera was destroyed")
		active_cam := &entity_get(&world, world.active_camera).camera

		viewport := gfx.render_viewport(&engine)

		// Drawing slows down when the picture stops changing. An event speeds it up again. Whatever else can change
		// the picture has to be listed here, or it is only seen every IDLE_WAIT_MS.
		if draw_always || app.settings.particles || movement_keys() != {} || gfx.textures_loading(&engine) {
			redraw_request(&redraw, time.tick_now())
		}
		waited := redraw_settled(redraw, time.tick_now()) || (!draw_always && .MINIMIZED in sdl.GetWindowFlags(window))
		if waited {
			_ = sdl.WaitEventTimeout(nil, IDLE_WAIT_MS)
			gfx.stats_pause(&engine)
		}

		for sdl.PollEvent(&ev) {
			redraw_request(&redraw, time.tick_now())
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

		if !draw_always && .MINIMIZED in sdl.GetWindowFlags(window) do continue

		now := time.now()
		// What the event starts, such as a held key, starts now and not when the wait began.
		if waited && redraw.frames == 0 do last_frame_time = now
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
			lines := gfx.stats_lines(&engine)
			append(&lines, post_line)
			scale := max(sdl.GetWindowDisplayScale(window), 1)
			stats_overlay_draw(&stats_overlay, &packet, viewport, scale, lines[:])
		}

		// Nothing was drawn, so no present holds the loop back. Try again soon, or as soon as an event says why.
		drawn := gfx.engine_render(&engine, &packet, width, height)
		redraw_frame(&redraw, drawn)
		if !drawn do _ = sdl.WaitEventTimeout(nil, SKIPPED_FRAME_WAIT_MS)
	}
}
