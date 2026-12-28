package probe_window

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:log"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sync"
import win "core:sys/windows"

import stbi "vendor:stb/image"
import vk "vendor:vulkan"

import "veil:draw"
import backend "veil:graphics/backend"
import "veil:input"
import "veil:platform"

foreign import kernel32 "system:Kernel32.lib"
foreign import user32 "system:User32.lib"

@(default_calling_convention = "system")
foreign kernel32 {
	SetPriorityClass :: proc(process: win.HANDLE, priority_class: win.DWORD) -> win.BOOL ---
	SetErrorMode :: proc(mode: win.UINT) -> win.UINT ---
	QueryProcessCycleTime :: proc(process: win.HANDLE, cycles: ^u64) -> win.BOOL ---
	QueryThreadCycleTime :: proc(thread: win.HANDLE, cycles: ^u64) -> win.BOOL ---
}

@(default_calling_convention = "system")
foreign user32 {
	PrintWindow :: proc(hwnd: win.HWND, hdc: win.HDC, flags: win.UINT) -> win.BOOL ---
}

SEM_FAILCRITICALERRORS :: 0x0001
SEM_NOGPFAULTERRORBOX :: 0x0002
SEM_NOOPENFILEERRORBOX :: 0x8000
PW_RENDERFULLCONTENT :: 2

TARGET_FORMAT :: backend.Format.Bgra8_Unorm
WATCHDOG_MS :: 150_000
OUT_DIR :: "build/probe_window"

MAIN_DP :: [2]i32{480, 320}
MIN_DP :: [2]i32{320, 200}
PANEL_DP :: [2]i32{360, 240}
CAPTION_DP :: 40
BUTTON_DP :: 46
ICON_DP :: 28
INSET_DP :: 6

HOSTS :: 2
MAX_PRIMS :: 8
READBACK_MAX :: 2048
MODAL_STEPS :: 30
IDLE_MS :: 2000
IDLE_PROCESS_LIMIT_MS :: 20.0
IDLE_THREAD_LIMIT_MS :: 1.0
WAKE_LATENCY_LIMIT_MS :: 50.0

CHROME :: [4]u8{0x18, 0x1B, 0x19, 0xFF}
PANE :: [4]u8{0x13, 0x1A, 0x16, 0xFF}
ICON :: [4]u8{0x31, 0x3C, 0x36, 0xFF}
MINIMIZE :: [4]u8{0x23, 0x28, 0x26, 0xFF}
MAXIMIZE :: [4]u8{0x2A, 0x30, 0x2D, 0xFF}
CLOSE :: [4]u8{0xC4, 0x2B, 0x1C, 0xFF}
PANEL_FILL :: [4]u8{0x20, 0x24, 0x22, 0xFF}
PANEL_CARD :: [4]u8{0x31, 0x3C, 0x36, 0xFF}

RESIZE_STEPS := [?][2]i32{{600, 400}, {720, 450}, {530, 380}, {900, 560}, {481, 333}, {640, 420}}

Validation :: struct {
	console:          log.Logger,
	errors:           int,
	warnings:         int,
	general_warnings: int,
	first_error:      string,
}

Layout :: struct {
	caption:  i32,
	icon:     [4]i32,
	minimize: [4]i32,
	maximize: [4]i32,
	close:    [4]i32,
	pane:     [4]i32,
}

Host :: struct {
	index:                 int,
	window:                ^platform.Window,
	surface:               backend.Surface,
	swapchain:             backend.Swapchain,
	presented:             int,
	skipped:               int,
	retry:                 bool,
	extent:                [2]i32,
	extent_mismatches:     int,
	first_present_cloaked: bool,
	capture:               bool,
	pixels:                []u8,
	pixels_size:           [2]i32,
	seen:                  [dynamic]input.Event,
}

Probe :: struct {
	ctx:              backend.Context,
	plat:             platform.Platform,
	hosts:            [HOSTS]Host,
	shader:           backend.Shader,
	pipeline:         backend.Pipeline,
	prims:            backend.Buffer(draw.Prim),
	readback:         backend.Buffer(u8),
	failures:         int,
	ticks:            int,
	quiet_violations: int,
}

output: ^os.File
wake_posted_at: f64
wake_target: ^platform.Platform

validation_log :: proc(
	data: rawptr,
	level: log.Level,
	text: string,
	options: log.Options,
	location := #caller_location,
) {
	v := (^Validation)(data)
	if strings.has_prefix(text, "vulkan[") {
		types := text[:strings.index_byte(text, ']') + 1]
		is_validation := strings.contains(types, "VALIDATION")
		switch {
		case level >= .Error && is_validation:
			v.errors += 1
			if v.first_error == "" do v.first_error = strings.clone(text)
		case level >= .Warning && is_validation:
			v.warnings += 1
		case level >= .Warning:
			v.general_warnings += 1
		}
	}
	if level >= v.console.lowest_level do v.console.procedure(v.console.data, level, text, options, location)
}

watchdog :: proc "system" (param: rawptr) -> win.DWORD {
	win.Sleep(WATCHDOG_MS)
	context = runtime.default_context()
	fmt.eprintln("FAIL watchdog: the probe did not finish in time")
	win.ExitProcess(3)
}

waker :: proc "system" (param: rawptr) -> win.DWORD {
	win.Sleep(u32(uintptr(param)))
	sync.atomic_store(&wake_posted_at, platform.now())
	platform.wake(wake_target)
	return 0
}

expect :: proc(probe: ^Probe, ok: bool, format: string, args: ..any) {
	if !ok do probe.failures += 1
	emit(fmt.tprintf("%s %s", "PASS" if ok else "FAIL", fmt.tprintf(format, ..args)))
}

info :: proc(format: string, args: ..any) {
	emit(fmt.tprintf("INFO %s", fmt.tprintf(format, ..args)))
}

px :: proc(dp: f32, scale: f32) -> i32 {
	return i32(math.round(dp * scale))
}

layout_for :: proc(size: [2]i32, scale: f32) -> (l: Layout) {
	l.caption = px(CAPTION_DP, scale)
	button := px(BUTTON_DP, scale)
	icon := px(ICON_DP, scale)
	inset := px(INSET_DP, scale)
	l.close = {size.x - button, 0, button, l.caption}
	l.maximize = {size.x - 2 * button, 0, button, l.caption}
	l.minimize = {size.x - 3 * button, 0, button, l.caption}
	l.icon = {inset, (l.caption - icon) / 2, icon, icon}
	l.pane = {inset, l.caption, size.x - 2 * inset, size.y - l.caption - inset}
	return
}

caption_apply :: proc(w: ^platform.Window, l: Layout) {
	rects := [?]platform.Hit_Rect {
		{l.icon, .Client},
		{l.minimize, .Minimize},
		{l.maximize, .Maximize},
		{l.close, .Close},
	}
	platform.window_set_caption(w, l.caption, rects[:])
}

center :: proc(r: [4]i32) -> [2]i32 {
	return {r.x + r.z / 2, r.y + r.w / 2}
}

rect_prim :: proc(r: [4]i32, color: [4]u8) -> draw.Prim {
	rect := draw.Vec4{f32(r.x), f32(r.y), f32(r.z), f32(r.w)}
	return {rect = rect, clip = {rect.x, rect.y, rect.x + rect.z, rect.y + rect.w}, fill = color, fill2 = color, kind = .Rect}
}

client_size :: proc(w: ^platform.Window) -> [2]i32 {
	r: win.RECT
	win.GetClientRect(win.HWND(w.hwnd), &r)
	return {r.right - r.left, r.bottom - r.top}
}

window_rect :: proc(w: ^platform.Window) -> win.RECT {
	r: win.RECT
	win.GetWindowRect(win.HWND(w.hwnd), &r)
	return r
}

frame_insets :: proc(w: ^platform.Window, dpi: u32) -> (left, right, bottom: i32) {
	hwnd := win.HWND(w.hwnd)
	style := u32(win.GetWindowLongW(hwnd, win.GWL_STYLE))
	ex := u32(win.GetWindowLongW(hwnd, win.GWL_EXSTYLE))
	r: win.RECT
	win.AdjustWindowRectExForDpi(&r, style, false, ex, dpi)
	return -r.left, r.right, r.bottom
}

outer_for_client :: proc(w: ^platform.Window, client: [2]i32) -> [2]i32 {
	left, right, bottom := frame_insets(w, win.GetDpiForWindow(win.HWND(w.hwnd)))
	return {client.x + left + right, client.y + bottom}
}

make_lparam :: proc(x, y: i32) -> win.LPARAM {
	return win.LPARAM(uintptr(u32(u16(i16(x))) | u32(u16(i16(y))) << 16))
}

wheel_wparam :: proc(delta: i16) -> win.WPARAM {
	return win.WPARAM(u32(transmute(u16)delta) << 16)
}

send :: proc(w: ^platform.Window, msg: win.UINT, wparam: win.WPARAM, lparam: win.LPARAM) -> win.LRESULT {
	return win.SendMessageW(win.HWND(w.hwnd), msg, wparam, lparam)
}

hit_client :: proc(w: ^platform.Window, pt: [2]i32) -> win.LRESULT {
	p := win.POINT{pt.x, pt.y}
	win.ClientToScreen(win.HWND(w.hwnd), &p)
	return send(w, win.WM_NCHITTEST, 0, make_lparam(p.x, p.y))
}

screen_of :: proc(w: ^platform.Window, pt: [2]i32) -> [2]i32 {
	p := win.POINT{pt.x, pt.y}
	win.ClientToScreen(win.HWND(w.hwnd), &p)
	return {p.x, p.y}
}

last_event :: proc(w: ^platform.Window) -> input.Event {
	if len(w.events) == 0 do return nil
	return w.events[len(w.events) - 1]
}

pixel :: proc(host: ^Host, at: [2]i32) -> [4]u8 {
	i := (int(at.y) * int(host.pixels_size.x) + int(at.x)) * 4
	p := host.pixels[i:]
	return {p[2], p[1], p[0], p[3]}
}

check_pixel :: proc(probe: ^Probe, host: ^Host, name: string, at: [2]i32, want: [4]u8) {
	got := pixel(host, at)
	expect(
		probe,
		got == want,
		"%s at %v: got %02X%02X%02X, want %02X%02X%02X",
		name,
		at,
		got[0],
		got[1],
		got[2],
		want[0],
		want[1],
		want[2],
	)
}

write_png_bgra :: proc(path: string, pixels: []u8, size: [2]i32) {
	rgba := make([]u8, len(pixels), context.temp_allocator)
	for i := 0; i + 3 < len(pixels); i += 4 {
		rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3] = pixels[i + 2], pixels[i + 1], pixels[i], 0xFF
	}
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	if stbi.write_png(cpath, size.x, size.y, 4, raw_data(rgba), c.ptrdiff_t(size.x * 4)) != 0 {
		info("wrote %s (%dx%d)", path, size.x, size.y)
	}
}

quiet :: proc(probe: ^Probe, step: string) {
	foreground := win.GetForegroundWindow()
	ours := false
	for host in probe.hosts {
		if host.window != nil && win.HWND(host.window.hwnd) == foreground do ours = true
	}
	active := win.GetActiveWindow()
	capture := win.GetCapture()
	focus := win.GetFocus()
	if ours || active != nil || capture != nil || focus != nil {
		probe.quiet_violations += 1
		fmt.printfln(
			"FAIL quiet after %s: foreground is ours %v, active %v, capture %v, focus %v",
			step,
			ours,
			active,
			capture,
			focus,
		)
	}
}

probe_tick :: proc(user: rawptr) {
	probe := (^Probe)(user)
	probe.ticks += 1
	for &host in probe.hosts {
		if host.window == nil do continue
		if !host.retry && !platform.window_wants_frame(host.window) do continue
		host_frame(probe, &host)
	}
}

host_frame :: proc(probe: ^Probe, host: ^Host) {
	ctx := &probe.ctx
	w := host.window
	events, can_draw := platform.window_begin_frame(w)
	if !can_draw do return
	for e in events {
		#partial switch v in e {
		case input.Text_Event:
			append(&host.seen, input.Text_Event{text = strings.clone(v.text)})
		case input.Ime_Event:
			append(&host.seen, input.Ime_Event{phase = v.phase, text = strings.clone(v.text), cursor = v.cursor})
		case:
			append(&host.seen, e)
		}
	}

	size := client_size(w)
	cmd, ok := backend.frame_begin(ctx, &host.swapchain, u32(size.x), u32(size.y))
	if !ok {
		host.skipped += 1
		host.retry = size.x > 0 && size.y > 0
		return
	}
	host.retry = false
	extent := [2]i32{i32(host.swapchain.extent.width), i32(host.swapchain.extent.height)}

	prims: [MAX_PRIMS]draw.Prim
	count := 0
	clear := CHROME
	if host.index == 0 {
		l := layout_for(extent, w.scale)
		caption_apply(w, l)
		for prim in ([?]draw.Prim {
				rect_prim(l.pane, PANE),
				rect_prim(l.icon, ICON),
				rect_prim(l.minimize, MINIMIZE),
				rect_prim(l.maximize, MAXIMIZE),
				rect_prim(l.close, CLOSE),
			}) {
			prims[count] = prim
			count += 1
		}
	} else {
		clear = PANEL_FILL
		inset := px(12, w.scale)
		prims[0] = rect_prim({inset, inset, extent.x - 2 * inset, extent.y - 2 * inset}, PANEL_CARD)
		count = 1
	}

	slot := backend.frame_slot(ctx)
	first := (slot * HOSTS + host.index) * MAX_PRIMS
	backend.buffer_write_slice(ctx, probe.prims, prims[:count], first)
	backbuffer := backend.frame_backbuffer(&host.swapchain)
	pass := backend.begin_render_pass(
		cmd,
		{
			color = {image = backbuffer},
			clear_color = {f32(clear[0]) / 255, f32(clear[1]) / 255, f32(clear[2]) / 255, 1},
			load_op = .Clear,
		},
	)
	backend.pipeline_bind(pass, probe.pipeline)
	address := backend.buffer_address(ctx, probe.prims)
	address.address += vk.DeviceAddress(first * size_of(draw.Prim))
	push := draw.DrawPushConstants {
		prims    = address,
		viewport = {f32(extent.x), f32(extent.y)},
	}
	backend.pipeline_push(pass, &push)
	backend.cmd_draw(pass, 6, u32(count))
	backend.end_render_pass(pass)

	capture := host.capture && extent.x <= READBACK_MAX && extent.y <= READBACK_MAX
	if capture {
		backend.image_barrier(cmd, backbuffer, .Transfer_Src, backend.ImageAspectFlags{.Color})
		backend.copy_image_to_buffer(cmd, backbuffer, probe.readback, u32(extent.x), u32(extent.y))
		backend.cmd_barrier_transfer_write_to_host_read(cmd, probe.readback)
	}
	cloaked_before := platform.window_is_cloaked(w)
	if !platform.window_present(w, backend.frame_end_direct, ctx, &host.swapchain, cmd) {
		host.retry = true
		return
	}
	host.presented += 1
	if host.presented == 1 do host.first_present_cloaked = cloaked_before
	host.extent = extent
	if client_size(w) != extent do host.extent_mismatches += 1

	if capture {
		backend.device_wait_idle(ctx)
		delete(host.pixels)
		host.pixels = make([]u8, int(extent.x) * int(extent.y) * 4)
		backend.buffer_read(ctx, probe.readback, host.pixels)
		host.pixels_size = extent
		host.capture = false
	}
}

any_wants :: proc(probe: ^Probe) -> bool {
	for host in probe.hosts {
		if host.window != nil && (host.retry || platform.window_wants_frame(host.window)) do return true
	}
	return false
}

settle :: proc(probe: ^Probe) {
	for _ in 0 ..< 64 {
		platform.pump(&probe.plat)
		probe_tick(probe)
		if any_wants(probe) do continue
		if !platform.wait(&probe.plat, 0) do return
	}
}

total_presents :: proc(probe: ^Probe) -> (n: int) {
	for host in probe.hosts do n += host.presented
	return
}

host_attach :: proc(probe: ^Probe, host: ^Host) -> bool {
	w := host.window
	ok: bool
	host.surface, ok = backend.surface_create_win32(&probe.ctx, w.hinstance, w.hwnd)
	if !ok do return false
	size := client_size(w)
	host.swapchain, ok = backend.swapchain_create(
		&probe.ctx,
		host.surface,
		{
			width = u32(size.x),
			height = u32(size.y),
			format = TARGET_FORMAT,
			present_mode = .Fifo,
			direct = true,
			readable = true,
		},
	)
	return ok
}

host_release :: proc(probe: ^Probe, host: ^Host) {
	if host.window == nil do return
	backend.swapchain_destroy(&probe.ctx, &host.swapchain)
	backend.surface_destroy(&probe.ctx, host.surface)
	platform.window_destroy(host.window)
	host.window = nil
}

print_window :: proc(w: ^platform.Window) -> (pixels: []u8, size: [2]i32, ok: bool) {
	r := window_rect(w)
	size = {r.right - r.left, r.bottom - r.top}
	dc := win.CreateCompatibleDC(nil)
	defer win.DeleteDC(dc)
	info := win.BITMAPINFO {
		bmiHeader = {
			biSize = size_of(win.BITMAPINFOHEADER),
			biWidth = size.x,
			biHeight = -size.y,
			biPlanes = 1,
			biBitCount = 32,
			biCompression = win.BI_RGB,
		},
	}
	bits: rawptr
	bitmap := win.CreateDIBSection(dc, &info, win.DIB_RGB_COLORS, &bits, nil, 0)
	if bitmap == nil do return nil, size, false
	defer win.DeleteObject(win.HGDIOBJ(bitmap))
	old := win.SelectObject(dc, win.HGDIOBJ(bitmap))
	printed := PrintWindow(win.HWND(w.hwnd), dc, PW_RENDERFULLCONTENT)
	win.SelectObject(dc, old)
	if !printed do return nil, size, false
	pixels = slice.clone(([^]u8)(bits)[:int(size.x) * int(size.y) * 4])
	return pixels, size, true
}

main :: proc() {
	SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX)
	SetPriorityClass(win.GetCurrentProcess(), win.BELOW_NORMAL_PRIORITY_CLASS)
	win.CreateThread(nil, 0, watchdog, nil, 0, nil)
	output = os.stdout
	if report, isolated := isolated_argument(); isolated do os.exit(isolated_main(report))

	validation := Validation {
		console = log.create_console_logger(.Warning),
	}
	context.logger = log.Logger {
		procedure    = validation_log,
		data         = &validation,
		lowest_level = .Debug,
	}

	probe := new(Probe)
	code := run(probe)
	if code != 0 do os.exit(code)
	run_isolated(probe)

	info(
		"validation messages: %d errors, %d warnings, %d loader or general warnings",
		validation.errors,
		validation.warnings,
		validation.general_warnings,
	)
	expect(probe, validation.errors == 0 && validation.warnings == 0, "validation clean %s", validation.first_error)
	expect(
		probe,
		probe.quiet_violations == 0,
		"never foreground, active, focused or capturing: %d violations",
		probe.quiet_violations,
	)
	if probe.failures > 0 {
		fmt.printfln("FAIL %d checks failed", probe.failures)
		os.exit(1)
	}
	fmt.println("PASS all checks")
}

run :: proc(probe: ^Probe) -> int {
	ctx := &probe.ctx
	os.make_directory(OUT_DIR)

	loader, loader_ok := backend.vulkan_loader_win32()
	if !loader_ok do return 2
	if !backend.instance_init(
		ctx,
		{
			app_name = "probe_window",
			api_version = vk.API_VERSION_1_3,
			loader = loader,
			extensions = backend.WIN32_INSTANCE_EXTENSIONS[:],
		},
	) {
		return 2
	}
	if ctx.debug_messenger == 0 {
		fmt.println("FAIL VK_LAYER_KHRONOS_validation is not active; set VK_ADD_LAYER_PATH to its folder")
		return 2
	}
	if !backend.device_init(ctx, {profile = .UI, prefer = .Low_Power}) do return 2
	info("VK_LAYER_KHRONOS_validation active")

	backend.bindless_init(ctx, {texture_count = 16, sampler_count = 1, cube_count = 1, storage_count = 1})
	probe.shader = backend.shader_create(
		ctx,
		{
			code = slice.to_bytes(#load("../../src/draw/draw2d.spv", []u32)),
			entry_points = {{"vertex_main", .Vertex}, {"fragment_main", .Fragment}},
		},
	)
	attachments := backend.AttachmentLayout {
		color_count = 1,
		samples     = 1,
	}
	attachments.color[0] = TARGET_FORMAT
	probe.pipeline = backend.pipeline_create(
		ctx,
		{attachments = attachments, cull = .None, blend = .Premultiplied},
		{{probe.shader, "vertex_main"}, {probe.shader, "fragment_main"}},
	)
	probe.prims = backend.buffer_create(
		draw.Prim,
		ctx,
		backend.MAX_FRAMES_IN_FLIGHT * HOSTS * MAX_PRIMS,
		{.Storage},
		.Shared,
	)
	probe.readback = backend.buffer_create(u8, ctx, READBACK_MAX * READBACK_MAX * 4, {.Transfer_Dst}, .Readback)

	plat := &probe.plat
	if !platform.init(plat) {
		fmt.println("FAIL platform.init")
		return 2
	}
	look := platform.look(plat)
	info(
		"system look: dark %v, accent %02X%02X%02X, reduce motion %v, cleartype %v, caret %d ms, double click %d ms",
		look.dark,
		look.accent[0],
		look.accent[1],
		look.accent[2],
		look.reduce_motion,
		look.cleartype,
		look.caret_blink_ms,
		look.double_click_ms,
	)

	screen_right := win.GetSystemMetrics(win.SM_XVIRTUALSCREEN) + win.GetSystemMetrics(win.SM_CXVIRTUALSCREEN)
	screen_top := win.GetSystemMetrics(win.SM_YVIRTUALSCREEN)

	main_host := &probe.hosts[0]
	main_host.index = 0
	main_host.window = platform.window_create(
		plat,
		{
			title = "veil probe_window",
			kind = .Main,
			size = MAIN_DP,
			min_size = MIN_DP,
			position = [2]i32{screen_right + 200, screen_top + 50},
			background = true,
			on_tick = probe_tick,
			user = probe,
		},
	)
	if main_host.window == nil {
		fmt.println("FAIL window_create")
		return 2
	}
	w := main_host.window
	hwnd := win.HWND(w.hwnd)

	check_creation(probe, w)
	if !host_attach(probe, main_host) {
		fmt.println("FAIL surface or swapchain for the main window")
		return 2
	}
	quiet(probe, "create")

	check_first_frame(probe, main_host)
	quiet(probe, "first frame")

	check_hit_tests(probe, w, "at 100%")
	check_input(probe, main_host)
	quiet(probe, "input")
	check_ime(probe, w)
	quiet(probe, "ime")

	check_resize_steps(probe, main_host)
	quiet(probe, "resize steps")
	check_modal_resize(probe, main_host)
	quiet(probe, "modal resize")
	check_min_size(probe, main_host)
	check_dpi(probe, main_host)
	quiet(probe, "dpi")

	panel_host := &probe.hosts[1]
	panel_host.index = 1
	panel_host.window = platform.window_create(
		plat,
		{
			title = "veil probe_window panel",
			kind = .Panel,
			size = PANEL_DP,
			position = [2]i32{screen_right + 200, screen_top + 800},
			background = true,
			on_tick = probe_tick,
			user = probe,
		},
	)
	if panel_host.window == nil || !host_attach(probe, panel_host) {
		fmt.println("FAIL panel window")
		return 2
	}
	check_panel(probe, panel_host)
	quiet(probe, "panel")

	check_theme(probe)
	check_close(probe, main_host)
	quiet(probe, "close")

	check_idle(probe)
	check_wake(probe)
	quiet(probe, "idle")

	total_mismatches := main_host.extent_mismatches + panel_host.extent_mismatches
	expect(
		probe,
		total_mismatches == 0,
		"every one of %d presents had the swapchain extent equal to the client rectangle (%d skipped)",
		total_presents(probe),
		main_host.skipped + panel_host.skipped,
	)

	backend.device_wait_idle(ctx)
	host_release(probe, panel_host)
	host_release(probe, main_host)
	expect(probe, !win.IsWindow(hwnd), "window_destroy destroyed the window")
	platform.shutdown(plat)
	backend.buffer_destroy(ctx, probe.prims)
	backend.buffer_destroy(ctx, probe.readback)
	backend.pipeline_destroy(ctx, probe.pipeline)
	backend.shader_destroy(ctx, probe.shader)
	backend.context_destroy(ctx)
	return 0
}
