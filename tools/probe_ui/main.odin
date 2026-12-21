package probe_ui

import "base:runtime"
import "core:fmt"
import "core:log"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"
import win "core:sys/windows"

import stbi "vendor:stb/image"
import vk "vendor:vulkan"

import "veil:draw"
import backend "veil:graphics/backend"
import "veil:input"
import "veil:text"
import "veil:ui"

foreign import kernel32 "system:Kernel32.lib"

@(default_calling_convention = "system")
foreign kernel32 {
	SetPriorityClass :: proc(process: win.HANDLE, priority_class: win.DWORD) -> win.BOOL ---
	SetErrorMode :: proc(mode: win.UINT) -> win.UINT ---
}

SEM_FAILCRITICALERRORS :: 0x0001
SEM_NOGPFAULTERRORBOX :: 0x0002
SEM_NOOPENFILEERRORBOX :: 0x8000

WATCHDOG_MS :: 300_000
TARGET_FORMAT :: backend.Format.Bgra8_Unorm
WIDTH :: 980
HEIGHT :: 620
FRAME_SECONDS :: 1.0 / 60.0
SETTLE_LIMIT :: 30
BUILD_LIMIT_MS :: 4.0

Validation :: struct {
	console:     log.Logger,
	errors:      int,
	warnings:    int,
	first_error: string,
}

Probe :: struct {
	ctx:      backend.Context,
	renderer: draw.Renderer,
	sys:      text.System,
	list:     draw.List,
	c:        ui.Context,
	theme:    ui.Theme,
	app:      Sample,
	scale:    f32,
	now:      f64,
	out:      ui.Frame_Out,
	builds:   int,
	worst_ms: f64,
	out_dir:  string,
	failures: int,
}

Image :: struct {
	pixels:        []u8,
	width, height: i32,
}

validation_log :: proc(
	data: rawptr,
	level: log.Level,
	message: string,
	options: log.Options,
	location := #caller_location,
) {
	v := (^Validation)(data)
	if strings.has_prefix(message, "vulkan[") {
		types := message[:strings.index_byte(message, ']') + 1]
		if strings.contains(types, "VALIDATION") {
			if level >= .Error {
				v.errors += 1
				if v.first_error == "" do v.first_error = strings.clone(message)
			} else if level >= .Warning {
				v.warnings += 1
			}
		}
	}
	if level >= v.console.lowest_level do v.console.procedure(v.console.data, level, message, options, location)
}

watchdog :: proc "system" (param: rawptr) -> win.DWORD {
	win.Sleep(WATCHDOG_MS)
	context = runtime.default_context()
	fmt.eprintln("FAIL watchdog: the probe did not finish in time")
	win.ExitProcess(3)
}

expect :: proc(p: ^Probe, ok: bool, format: string, args: ..any) {
	if !ok do p.failures += 1
	fmt.printfln("%s %s", "PASS" if ok else "FAIL", fmt.tprintf(format, ..args))
}

main :: proc() {
	SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX)
	SetPriorityClass(win.GetCurrentProcess(), win.BELOW_NORMAL_PRIORITY_CLASS)
	win.CreateThread(nil, 0, watchdog, nil, 0, nil)

	p := new(Probe)
	p.out_dir = "build/probe_ui"
	for arg in os.args[1:] {
		switch {
		case strings.has_prefix(arg, "-out:"):
			p.out_dir = arg[len("-out:"):]
		case:
			fmt.eprintfln("unknown argument %s; usage: probe_ui [-out:<dir>]", arg)
			os.exit(2)
		}
	}
	validation := Validation {
		console = log.create_console_logger(.Warning),
	}
	context.logger = log.Logger {
		procedure    = validation_log,
		data         = &validation,
		lowest_level = .Debug,
	}
	_ = os.make_directory_all(p.out_dir)
	if !session_open(p) do os.exit(2)
	shoot(p, "sample-dark", true, 1)
	shoot(p, "sample-light", false, 1)
	shoot(p, "sample-dark-150", true, 1.5)
	session_close(p)

	if validation.first_error != "" do fmt.printfln("INFO first validation error: %s", validation.first_error)
	expect(
		p,
		validation.errors == 0 && validation.warnings == 0,
		"validation clean (%d errors, %d warnings)",
		validation.errors,
		validation.warnings,
	)
	if p.failures > 0 {
		fmt.printfln("FAIL %d checks failed", p.failures)
		os.exit(1)
	}
	fmt.println("PASS all checks")
}

session_open :: proc(p: ^Probe) -> bool {
	ctx := &p.ctx
	loader := backend.vulkan_loader_win32() or_return
	backend.instance_init(ctx, {app_name = "probe_ui", api_version = vk.API_VERSION_1_3, loader = loader}) or_return
	if ctx.debug_messenger == 0 {
		fmt.println("FAIL VK_LAYER_KHRONOS_validation is not active; set VK_ADD_LAYER_PATH to its folder")
		return false
	}
	backend.device_init(ctx, {profile = .UI, prefer = .Low_Power}) or_return
	_, _ = text.dwrite_system_init(&p.sys, .Grayscale, {}, "en-us") or_return
	draw.renderer_init(&p.renderer, {ctx = ctx, text = &p.sys, target_format = TARGET_FORMAT}) or_return
	return true
}

session_close :: proc(p: ^Probe) {
	draw.list_destroy(&p.list)
	draw.renderer_destroy(&p.renderer)
	text.system_destroy(&p.sys)
	backend.context_destroy(&p.ctx)
}

build :: proc(p: ^Probe, events: []input.Event) {
	frame := ui.Frame_In {
		events         = events,
		size           = {WIDTH * p.scale, HEIGHT * p.scale},
		scale          = p.scale,
		now            = p.now,
		window_active  = true,
		theme          = &p.theme,
		caret_blink_ms = 530,
	}
	start := time.tick_now()
	ui.begin(&p.c, frame, &p.list)
	sample_view(&p.c, &p.app)
	p.out = ui.end(&p.c)
	p.builds += 1
	if p.builds > 4 do p.worst_ms = max(p.worst_ms, time.duration_milliseconds(time.tick_since(start)))
}

step :: proc(p: ^Probe, target: backend.Image, events: ..input.Event) -> draw.Render_Result {
	p.now += FRAME_SECONDS
	build(p, events)
	if p.out.rebuild do build(p, nil)
	cmd := backend.frame_begin_offscreen(&p.ctx)
	result := draw.render(&p.renderer, cmd, target, &p.list, p.theme.colors.window, text.DWRITE_DEFAULT_GAMMA)
	backend.frame_end_offscreen(&p.ctx, cmd)
	return result
}

settle :: proc(p: ^Probe, target: backend.Image) -> (frames: int, last: draw.Render_Result) {
	for frames < SETTLE_LIMIT {
		last = step(p, target)
		frames += 1
		if !p.out.animating && !p.out.rebuild && !last.uploads_pending do return
	}
	return
}

center :: proc(p: ^Probe, role: ui.Role, name: string) -> [2]f32 {
	node, found := ui.tree_find(p.out.tree, role, name)
	expect(p, found, "the tree has %v %q", role, name)
	if !found do return {}
	r := node.visible
	return {r.x + r.w / 2, r.y + r.h / 2}
}

shoot :: proc(p: ^Probe, name: string, dark: bool, scale: f32) {
	p.scale = scale
	p.theme = ui.theme_make(dark)
	p.app = {}
	p.builds, p.worst_ms = 0, 0
	ui.init(&p.c, &p.sys)
	defer ui.destroy(&p.c)
	width, height := u32(WIDTH * scale), u32(HEIGHT * scale)
	target := backend.render_target_create(&p.ctx, {width, height, 1}, TARGET_FORMAT, {.ColorAttachment, .TransferSrc})
	defer backend.image_destroy(&p.ctx, target)

	step(p, target)
	settle(p, target)
	chip := center(p, .Combo, "Library")
	step(p, target, input.Mouse_Move{pos = chip})
	step(p, target, input.Mouse_Event{pos = chip, button = .Left, down = true, clicks = 1})
	step(p, target, input.Mouse_Event{pos = chip, button = .Left, clicks = 1})
	opening := p.out.animating
	frames, _ := settle(p, target)
	expect(p, opening && frames < 12, "%s: the menu opens and comes to rest in %d frames", name, frames)
	for _ in 0 ..< 4 do step(p, target, input.Key_Event{key = .Down, down = true})
	step(p, target, input.Mouse_Move{pos = center(p, .List_Row, PICTURES[5].name)})
	_, last := settle(p, target)
	focused, _ := ui.tree_find(p.out.tree, .Menu_Item, "Reactions")
	expect(p, focused != nil && .Focused in focused.marks, "%s: arrow keys reach the third library", name)

	build(p, nil)
	_, needed := draw.render_needed(
		&p.renderer,
		&p.list,
		width,
		height,
		p.theme.colors.window,
		text.DWRITE_DEFAULT_GAMMA,
		last.hash,
	)
	expect(p, !needed && !p.out.animating, "%s: an idle frame is identical and is skipped", name)
	expect(p, p.out.duplicate_ids == 0, "%s: no duplicate ids over %d boxes", name, p.out.boxes)
	expect(
		p,
		p.worst_ms < BUILD_LIMIT_MS,
		"%s: worst build %.3f ms over %d builds (%d prims)",
		name,
		p.worst_ms,
		p.builds,
		draw.list_count(&p.list),
	)
	image := Image{backend.image_read_rgba8(&p.ctx, target), i32(width), i32(height)}
	defer delete(image.pixels)
	write_png(filepath.join({p.out_dir, fmt.tprintf("%s.png", name)}, context.temp_allocator) or_else "", image)
	if name == "sample-dark" do fmt.print(ui.tree_dump(p.out.tree, context.temp_allocator))
	free_all(context.temp_allocator)
}

write_png :: proc(path: string, image: Image) -> bool {
	target := strings.clone_to_cstring(path, context.temp_allocator)
	return stbi.write_png(target, image.width, image.height, 4, raw_data(image.pixels), image.width * 4) != 0
}
