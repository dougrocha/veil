#+build linux
package probe_wayland

// A window to try src/platform on a compositor by hand or from a script.
// -animate keeps a spinner turning; -log prints every event and frame.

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

BACKGROUND :: draw.Color{0x18, 0x1B, 0x19, 0xFF}
ACCENT :: draw.Color{0x00, 0x78, 0xD4, 0xFF}
FAINT :: draw.Color{0xE8, 0xEA, 0xE9, 0x28}

Probe :: struct {
	system:    platform.Platform,
	window:    ^platform.Window,
	gpu:       backend.Context,
	renderer:  draw.Renderer,
	list:      draw.List,
	surface:   backend.Surface,
	swapchain: backend.Swapchain,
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
	seen := 0
	retry, suspended: bool
	for !stopped {
		if platform.pump(&p.system) do return
		// Looked at as they arrive: a hidden window can be closed, but not drawn.
		for event in w.events[seen:] {
			note(p, "event %v, can draw %v", event, platform.window_can_draw(w))
			if _, closed := event.(input.Close_Event); closed do return
		}
		seen = len(w.events)
		if suspended != w.suspended {
			suspended = w.suspended
			note(p, "suspended %v", suspended)
		}

		events: []input.Event
		due := platform.window_wants_frame(w) || p.animate || retry
		if due do events, due = platform.window_begin_frame(w)
		if due {
			scene_build(&p.list, w.client, p.animate)
			started := time.tick_now()
			retry = !present(p)
			took := time.duration_milliseconds(time.tick_since(started))
			unsent := ", not presented" if retry else ""
			note(p, "frame %d at %v took %d events, %.1f ms%s", p.frames, w.client, len(events), took, unsent)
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

scene_build :: proc(l: ^draw.List, size: [2]i32, animate: bool) {
	width, height := f32(size.x), f32(size.y)
	draw.list_reset(l, {0, 0, width, height})

	center := [2]f32{width / 2, height / 2}
	turn := f32(math.mod(f64(time.to_unix_nanoseconds(time.now())) / 1e9, 1)) if animate else 0
	draw.arc(l, center, 48, 8, 0, math.TAU, FAINT)
	draw.arc(l, center, 48, 8, turn * math.TAU - math.PI / 2, math.TAU / 4, ACCENT)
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
