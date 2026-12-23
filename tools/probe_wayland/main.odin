#+build linux
package probe_wayland

// A window of shapes that follow the pointer, to try src/platform on a compositor by hand or from a script.
// Each small square gives the pointer one input.Cursor. The stripes are one pixel wide, so they smear
// when anything resamples the window. -animate keeps a spinner turning; -log prints events and frames.

import "core:fmt"
import "core:log"
import "core:math"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:time"

import "veil:draw"
import backend "veil:graphics/backend"
import "veil:input"
import "veil:platform"

TARGET_FORMAT :: backend.Format.Bgra8_Unorm
RETRY_MS :: 10
NOTCH_PX :: 40

BACKGROUND :: draw.Color{0x18, 0x1B, 0x19, 0xFF}
TILE :: draw.Color{0x26, 0x2E, 0x29, 0xFF}
HOVER :: draw.Color{0x3A, 0x46, 0x3F, 0xFF}
ACCENT :: draw.Color{0x00, 0x78, 0xD4, 0xFF}
RED :: draw.Color{0xEF, 0x44, 0x44, 0xFF}
GREEN :: draw.Color{0x22, 0xC5, 0x5E, 0xFF}
INK :: draw.Color{0xE8, 0xEA, 0xE9, 0xFF}
FAINT :: draw.Color{0xE8, 0xEA, 0xE9, 0x28}
SHADOW :: draw.Color{0x00, 0x00, 0x00, 0x90}

Scene :: struct {
	pointer: [2]f32,
	inside:  bool,
	held:    bit_set[input.Mouse_Button],
	clicks:  u8,
	scroll:  [2]f32,
}

Probe :: struct {
	system:    platform.Platform,
	window:    ^platform.Window,
	gpu:       backend.Context,
	renderer:  draw.Renderer,
	list:      draw.List,
	surface:   backend.Surface,
	swapchain: backend.Swapchain,
	scene:     Scene,
	animate:   bool,
	verbose:   bool,
	frames:    int,
}

Validation :: struct {
	console:  log.Logger,
	errors:   int,
	warnings: int,
}

probe: Probe
stopped: bool

main :: proc() {
	for arg in os.args[1:] {
		switch arg {
		case "-animate":
			probe.animate = true
		case "-log":
			probe.verbose = true
		case:
			fmt.eprintfln("unknown argument %s; usage: probe_wayland [-animate] [-log]", arg)
			os.exit(2)
		}
	}
	validation := Validation {
		console = log.create_console_logger(.Warning),
	}
	context.logger = {validation_log, &validation, .Debug, nil}

	if !probe_open(&probe) {
		fmt.eprintln("FAIL probe_wayland: no window")
		os.exit(1)
	}
	posix.signal(.SIGINT, stop)
	posix.signal(.SIGTERM, stop)
	run(&probe)
	fmt.printfln(
		"INFO %d frames; validation active %v: %d errors, %d warnings",
		probe.frames,
		probe.gpu.debug_messenger != 0,
		validation.errors,
		validation.warnings,
	)
	probe_close(&probe)
	if validation.errors + validation.warnings > 0 do os.exit(1)
}

probe_open :: proc(p: ^Probe) -> bool {
	platform.init(&p.system) or_return
	instance := backend.InstanceDesc {
		app_name        = "probe_wayland",
		loader          = backend.vulkan_loader_linux() or_return,
		extensions      = backend.WAYLAND_INSTANCE_EXTENSIONS[:],
		wayland_display = p.system.display,
	}
	backend.instance_init(&p.gpu, instance) or_return
	backend.device_init(&p.gpu, {profile = .UI, prefer = .Low_Power}) or_return
	draw.renderer_init(&p.renderer, {ctx = &p.gpu, target_format = TARGET_FORMAT}) or_return

	p.window = platform.window_create(&p.system, {title = "veil probe", size = {720, 480}, min_size = {360, 240}})
	if p.window == nil do return false
	p.surface = backend.surface_create_wayland(&p.gpu, p.system.display, p.window.surface) or_return
	swapchain := backend.SwapchainDesc {
		width        = u32(p.window.client.x),
		height       = u32(p.window.client.y),
		format       = TARGET_FORMAT,
		present_mode = .Fifo,
		direct       = true,
	}
	p.swapchain = backend.swapchain_create(&p.gpu, p.surface, swapchain) or_return
	platform.window_show(p.window, activate = true)
	return true
}

probe_close :: proc(p: ^Probe) {
	backend.device_wait_idle(&p.gpu)
	backend.swapchain_destroy(&p.gpu, &p.swapchain)
	backend.surface_destroy(&p.gpu, p.surface)
	draw.list_destroy(&p.list)
	draw.renderer_destroy(&p.renderer)
	backend.context_destroy(&p.gpu)
	platform.window_destroy(p.window)
	platform.shutdown(&p.system)
}

run :: proc(p: ^Probe) {
	w := p.window
	seen, outputs := 0, 0
	retry, suspended: bool
	for !stopped {
		if platform.pump(&p.system) do return
		// Looked at as they arrive: a hidden window can be closed, but not drawn.
		for event in w.events[seen:] {
			note(p, "event %v, can draw %v", event, platform.window_can_draw(w))
			if _, closed := event.(input.Close_Event); closed do return
		}
		seen = len(w.events)
		if outputs != len(p.system.outputs) {
			outputs = len(p.system.outputs)
			note(p, "outputs %d", outputs)
		}
		if suspended != w.suspended {
			suspended = w.suspended
			note(p, "suspended %v", suspended)
		}

		events: []input.Event
		due := platform.window_wants_frame(w) || p.animate || retry
		if due do events, due = platform.window_begin_frame(w)
		if due {
			for event in events do scene_apply(&p.scene, event)
			platform.window_set_cursor(w, scene_cursor(&p.scene, w.scale))
			scene_build(&p.scene, &p.list, w.client, w.scale, p.animate)
			started := time.tick_now()
			retry = !present(p)
			took := time.duration_milliseconds(time.tick_since(started))
			unsent := ", not presented" if retry else ""
			note(
				p,
				"frame %d at %v scale %v took %d events, %.1f ms%s",
				p.frames,
				w.client,
				w.scale,
				len(events),
				took,
				unsent,
			)
			seen = 0
			free_all(context.temp_allocator)
		}
		platform.wait(&p.system, RETRY_MS if retry else max(u32))
	}
}

present :: proc(p: ^Probe) -> bool {
	width, height := u32(p.window.client.x), u32(p.window.client.y)
	cmd := backend.frame_begin(&p.gpu, &p.swapchain, width, height) or_return
	draw.render(&p.renderer, cmd, backend.frame_backbuffer(&p.swapchain), &p.list, BACKGROUND, {})
	platform.window_present(p.window, backend.frame_end_direct, &p.gpu, &p.swapchain, cmd) or_return
	p.frames += 1
	return true
}

scene_apply :: proc(s: ^Scene, event: input.Event) {
	#partial switch e in event {
	case input.Mouse_Move:
		s.pointer, s.inside = e.pos, true
	case input.Mouse_Leave:
		s.inside, s.held = false, {}
	case input.Mouse_Event:
		s.pointer = e.pos
		if e.down {
			s.held += {e.button}
			s.clicks = e.clicks
		} else {
			s.held -= {e.button}
		}
	case input.Wheel_Event:
		step: f32 = 1 if e.unit == .Pixels else NOTCH_PX
		s.scroll += [2]f32{e.delta.x, -e.delta.y} * step
	}
}

contains :: proc(r: draw.Rect, at: [2]f32) -> bool {
	return at.x >= r.x && at.x < r.x + r.w && at.y >= r.y && at.y < r.y + r.h
}

cursor_square :: proc(cursor: input.Cursor, scale: f32) -> draw.Rect {
	return {(32 + f32(cursor) * 24) * scale, 120 * scale, 20 * scale, 20 * scale}
}

scene_cursor :: proc(s: ^Scene, scale: f32) -> input.Cursor {
	for cursor in input.Cursor {
		if s.inside && contains(cursor_square(cursor, scale), s.pointer) do return cursor
	}
	return .Arrow
}

// Tiles that light up and count clicks, the cursor squares, stripes, a spinner, two scroll thumbs,
// and a crosshair on the pointer. Everything but the stripes and the hairlines grows with the scale.
scene_build :: proc(s: ^Scene, l: ^draw.List, size: [2]i32, scale: f32, animate: bool) {
	width, height := f32(size.x), f32(size.y)
	draw.list_reset(l, {0, 0, width, height})

	for i in 0 ..< 3 {
		r := draw.Rect{(32 + f32(i) * 104) * scale, 32 * scale, 88 * scale, 72 * scale}
		hot := s.inside && contains(r, s.pointer)
		fill := TILE
		if hot do fill = ACCENT if .Left in s.held else HOVER
		draw.shadow(l, r, 12 * scale, 18 * scale, {0, 6 * scale}, SHADOW)
		draw.rect(l, r, fill, 12 * scale)
		if hot {
			for dot in 0 ..< int(s.clicks) {
				at := [2]f32{r.x + (12 + f32(dot) * 16) * scale, r.y + 52 * scale}
				draw.rect(l, {at.x, at.y, 8 * scale, 8 * scale}, INK, 4 * scale)
			}
		}
	}

	for cursor in input.Cursor {
		r := cursor_square(cursor, scale)
		draw.rect(l, r, HOVER if s.inside && contains(r, s.pointer) else TILE, 4 * scale)
	}

	// On whole pixels: 32 one-pixel columns beside 32 one-pixel rows.
	stripes := [2]f32{math.round(32 * scale), math.round(160 * scale)}
	for i in 0 ..< 32 {
		at := f32(i) * 2
		draw.rect(l, {stripes.x + at, stripes.y, 1, 64}, INK)
		draw.rect(l, {stripes.x + 80, stripes.y + at, 64, 1}, INK)
	}

	center := [2]f32{width / 2, height / 2 + 32 * scale}
	turn := f32(math.mod(f64(time.to_unix_nanoseconds(time.now())) / 1e9, 1)) if animate else 0
	draw.arc(l, center, 48 * scale, 8 * scale, 0, math.TAU, FAINT)
	draw.arc(l, center, 48 * scale, 8 * scale, turn * math.TAU - math.PI / 2, math.TAU / 4, ACCENT)

	s.scroll.x = clamp(s.scroll.x, 0, width - 160 * scale)
	s.scroll.y = clamp(s.scroll.y, 0, height - 120 * scale)
	draw.rect(l, {32 * scale, height - 24 * scale, width - 96 * scale, 8 * scale}, FAINT, 4 * scale)
	draw.rect(l, {32 * scale + s.scroll.x, height - 24 * scale, 64 * scale, 8 * scale}, INK, 4 * scale)
	draw.rect(l, {width - 24 * scale, 32 * scale, 8 * scale, height - 72 * scale}, FAINT, 4 * scale)
	draw.rect(l, {width - 24 * scale, 32 * scale + s.scroll.y, 8 * scale, 48 * scale}, INK, 4 * scale)

	if s.inside {
		color := ACCENT
		if .Left in s.held do color = INK
		if .Right in s.held do color = RED
		if .Middle in s.held do color = GREEN
		draw.rect(l, {s.pointer.x, 0, 1, height}, FAINT)
		draw.rect(l, {0, s.pointer.y, width, 1}, FAINT)
		draw.arc(l, s.pointer, (14 if s.held != {} else 20) * scale, 3 * scale, 0, math.TAU, color)
		draw.rect(l, {s.pointer.x - 3 * scale, s.pointer.y - 3 * scale, 6 * scale, 6 * scale}, INK, 3 * scale)
	}
}

note :: proc(p: ^Probe, format: string, args: ..any) {
	if !p.verbose do return
	seconds := f64(time.to_unix_nanoseconds(time.now())) / 1e9
	fmt.printfln("%.4f %s", seconds, fmt.tprintf(format, ..args))
}

validation_log :: proc(
	data: rawptr,
	level: log.Level,
	text: string,
	options: log.Options,
	location := #caller_location,
) {
	v := (^Validation)(data)
	if level >= .Warning && strings.contains(text, "VALIDATION") {
		if level >= .Error do v.errors += 1
		else do v.warnings += 1
	}
	if level >= v.console.lowest_level do v.console.procedure(v.console.data, level, text, options, location)
}

stop :: proc "c" (_: posix.Signal) {
	stopped = true
	platform.wake(&probe.system)
}
