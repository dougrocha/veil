package probe_present

import "base:runtime"
import "core:fmt"
import "core:log"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import win "core:sys/windows"

import vk "vendor:vulkan"

import "veil:draw"
import backend "veil:graphics/backend"

foreign import kernel32 "system:Kernel32.lib"

@(default_calling_convention = "system")
foreign kernel32 {
	SetPriorityClass :: proc(process: win.HANDLE, priority_class: win.DWORD) -> win.BOOL ---
	SetErrorMode :: proc(mode: win.UINT) -> win.UINT ---
}

SEM_FAILCRITICALERRORS :: 0x0001
SEM_NOGPFAULTERRORBOX :: 0x0002
SEM_NOOPENFILEERRORBOX :: 0x8000
MA_NOACTIVATE :: 3

TARGET_FORMAT :: backend.Format.Bgra8_Unorm
OFFSCREEN_SIZE :: 96
ALTERNATING_FRAMES :: 1000
RESIZE_EVERY :: 25
MAX_ATTEMPTS :: ALTERNATING_FRAMES * 4
WATCHDOG_MS :: 180_000
READBACK_MAX :: 512

WINDOW_SIZES := [?][2]i32{{160, 120}, {200, 150}, {136, 104}, {248, 184}, {176, 176}}

CLEAR :: [4]u8{0x33, 0x66, 0x99, 0xFF}
FILL :: [4]u8{0xCC, 0x22, 0x44, 0xFF}
AFTER_A :: [4]u8{0x10, 0x80, 0xF0, 0xFF}
AFTER_B :: [4]u8{0xF0, 0x40, 0x08, 0xFF}
DUAL_COLOR :: [4]f32{0.4, 0.2, 0.0, 1.0}
DUAL_COVERAGE :: [4]f32{1.0, 0.5, 0.0, 1.0}

DRAW2D_SPV :: #load("../../src/draw/draw2d.spv", []u32)
DUAL_SOURCE_SPV :: #load("dual_source.spirv", []u32)

BlendPushConstants :: struct {
	rect:     [4]f32,
	color:    [4]f32,
	coverage: [4]f32,
	viewport: [2]f32,
}

Validation :: struct {
	console:          log.Logger,
	errors:           int,
	warnings:         int,
	general_warnings: int,
	first_error:      string,
}

Window :: struct {
	hwnd:      win.HWND,
	surface:   backend.Surface,
	swapchain: backend.Swapchain,
	size:      int,
}

Probe :: struct {
	ctx:        backend.Context,
	prims:      backend.Buffer(draw.Prim),
	readback:   backend.Buffer(u8),
	draw2d:     backend.Shader,
	dual:       backend.Shader,
	rects:      backend.Pipeline,
	dual_blend: backend.Pipeline,
	failures:   int,
}

validation_log :: proc(data: rawptr, level: log.Level, text: string, options: log.Options, location := #caller_location) {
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

window_proc :: proc "system" (hwnd: win.HWND, msg: win.UINT, wparam: win.WPARAM, lparam: win.LPARAM) -> win.LRESULT {
	if msg == win.WM_MOUSEACTIVATE do return MA_NOACTIVATE
	return win.DefWindowProcW(hwnd, msg, wparam, lparam)
}

watchdog :: proc "system" (param: rawptr) -> win.DWORD {
	win.Sleep(WATCHDOG_MS)
	context = runtime.default_context()
	fmt.eprintln("FAIL watchdog: the probe did not finish in time")
	win.ExitProcess(3)
}

check :: proc(probe: ^Probe, name: string, got, want: [4]u8, tolerance: int = 0) {
	ok := true
	for i in 0 ..< 4 {
		if abs(int(got[i]) - int(want[i])) > tolerance do ok = false
	}
	if !ok do probe.failures += 1
	fmt.printfln(
		"%s %s: got %02X %02X %02X %02X, want %02X %02X %02X %02X",
		"PASS" if ok else "FAIL",
		name,
		got[0],
		got[1],
		got[2],
		got[3],
		want[0],
		want[1],
		want[2],
		want[3],
	)
}

expect :: proc(probe: ^Probe, ok: bool, format: string, args: ..any) {
	if !ok do probe.failures += 1
	fmt.printfln("%s %s", "PASS" if ok else "FAIL", fmt.tprintf(format, ..args))
}

layout_rects :: proc(width, height: u32) -> (rect, dual: [4]f32, rect_center, dual_center, background: [2]u32) {
	w, h := f32(width), f32(height)
	top, rect_h := f32(int(h * 0.2)), f32(int(h * 0.6))
	rect = {f32(int(w * 0.1)), top, f32(int(w * 0.35)), rect_h}
	dual = {f32(int(w * 0.55)), top, f32(int(w * 0.35)), rect_h}
	rect_center = {u32(rect.x + rect.z / 2), u32(rect.y + rect.w / 2)}
	dual_center = {u32(dual.x + dual.z / 2), u32(dual.y + dual.w / 2)}
	background = {2, 2}
	return
}

record_scene :: proc(probe: ^Probe, cmd: backend.CommandBuffer, target: backend.Image, width, height: u32, clear: [4]u8) {
	ctx := &probe.ctx
	rect, dual, _, _, _ := layout_rects(width, height)
	slot := backend.frame_slot(ctx)
	backend.buffer_write(
		ctx,
		probe.prims,
		draw.Prim{rect = rect, clip = {0, 0, f32(width), f32(height)}, fill = FILL, fill2 = FILL, kind = .Rect},
		slot,
	)

	pass := backend.begin_render_pass(
		cmd,
		{
			color = {image = target},
			clear_color = {f32(clear[0]) / 255, f32(clear[1]) / 255, f32(clear[2]) / 255, f32(clear[3]) / 255},
			load_op = .Clear,
		},
	)
	backend.pipeline_bind(pass, probe.rects)
	prims := backend.buffer_address(ctx, probe.prims)
	prims.address += vk.DeviceAddress(slot * size_of(draw.Prim))
	push := draw.DrawPushConstants {
		prims    = prims,
		viewport = {f32(width), f32(height)},
	}
	backend.pipeline_push(pass, &push)
	backend.cmd_draw(pass, 6, 1)

	backend.pipeline_bind(pass, probe.dual_blend)
	blend := BlendPushConstants {
		rect     = dual,
		color    = DUAL_COLOR,
		coverage = DUAL_COVERAGE,
		viewport = {f32(width), f32(height)},
	}
	backend.pipeline_push(pass, &blend)
	backend.cmd_draw(pass, 6, 1)
	backend.end_render_pass(pass)
}

pixel :: proc(pixels: []u8, width: u32, at: [2]u32, bgra: bool) -> [4]u8 {
	i := (int(at.y) * int(width) + int(at.x)) * 4
	p := [4]u8{pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]}
	return {p[2], p[1], p[0], p[3]} if bgra else p
}

check_scene :: proc(probe: ^Probe, name: string, pixels: []u8, width, height: u32, bgra: bool, clear: [4]u8) {
	_, _, rect_center, dual_center, background := layout_rects(width, height)
	check(probe, fmt.tprintf("%s clear", name), pixel(pixels, width, background, bgra), clear)
	check(probe, fmt.tprintf("%s premultiplied rect", name), pixel(pixels, width, rect_center, bgra), FILL)
	check(probe, fmt.tprintf("%s dual-source blend", name), pixel(pixels, width, dual_center, bgra), dual_expected(clear), 1)
}

dual_expected :: proc(dst: [4]u8) -> (out: [4]u8) {
	color, coverage := DUAL_COLOR, DUAL_COVERAGE
	for i in 0 ..< 4 {
		out[i] = u8(math.round_f32((color[i] + f32(dst[i]) / 255 * (1 - coverage[i])) * 255))
	}
	return
}

frame_color :: proc(frame: int) -> [4]u8 {
	return {u8(frame * 7), u8(255 - frame % 256), u8(frame * 13), 0xFF}
}

client_size :: proc(hwnd: win.HWND) -> (u32, u32) {
	r: win.RECT
	win.GetClientRect(hwnd, &r)
	return u32(r.right - r.left), u32(r.bottom - r.top)
}

pump :: proc() {
	msg: win.MSG
	for win.PeekMessageW(&msg, nil, 0, 0, win.PM_REMOVE) {
		win.TranslateMessage(&msg)
		win.DispatchMessageW(&msg)
	}
}

window_create :: proc(probe: ^Probe, instance: win.HINSTANCE, index: int) -> (w: Window, ok: bool) {
	right := win.GetSystemMetrics(win.SM_XVIRTUALSCREEN) + win.GetSystemMetrics(win.SM_CXVIRTUALSCREEN)
	top := win.GetSystemMetrics(win.SM_YVIRTUALSCREEN)
	w.size = index
	size := WINDOW_SIZES[w.size]
	w.hwnd = win.CreateWindowExW(
		win.WS_EX_NOACTIVATE | win.WS_EX_TOOLWINDOW,
		win.L("veil_probe_present"),
		win.L("veil probe_present"),
		win.WS_POPUP,
		right + 200,
		top + 50 + i32(index) * 400,
		size.x,
		size.y,
		nil,
		nil,
		instance,
		nil,
	)
	if w.hwnd == nil {
		fmt.eprintln("CreateWindowExW failed")
		return
	}
	win.ShowWindow(w.hwnd, win.SW_SHOWNOACTIVATE)
	w.surface = backend.surface_create_win32(&probe.ctx, rawptr(instance), rawptr(w.hwnd)) or_return
	width, height := client_size(w.hwnd)
	w.swapchain = backend.swapchain_create(
		&probe.ctx,
		w.surface,
		{width = width, height = height, format = TARGET_FORMAT, present_mode = .Fifo, direct = true, readable = true},
	) or_return
	return w, true
}

window_resize :: proc(w: ^Window) {
	w.size = (w.size + 2) % len(WINDOW_SIZES)
	size := WINDOW_SIZES[w.size]
	win.SetWindowPos(
		w.hwnd,
		nil,
		0,
		0,
		size.x,
		size.y,
		win.SWP_NOMOVE | win.SWP_NOZORDER | win.SWP_NOACTIVATE | win.SWP_NOOWNERZORDER,
	)
}

present_with_readback :: proc(probe: ^Probe, w: ^Window, name: string, clear: [4]u8) {
	ctx := &probe.ctx
	cmd: backend.CommandBuffer
	ok: bool
	for _ in 0 ..< 8 {
		pump()
		width, height := client_size(w.hwnd)
		cmd, ok = backend.frame_begin(ctx, &w.swapchain, width, height)
		if ok do break
	}
	if !ok {
		expect(probe, false, "%s: frame_begin never returned an image", name)
		return
	}
	extent := w.swapchain.extent
	backbuffer := backend.frame_backbuffer(&w.swapchain)
	record_scene(probe, cmd, backbuffer, extent.width, extent.height, clear)
	backend.image_barrier(cmd, backbuffer, .Transfer_Src, backend.ImageAspectFlags{.Color})
	backend.copy_image_to_buffer(cmd, backbuffer, probe.readback, extent.width, extent.height)
	backend.cmd_barrier_transfer_write_to_host_read(cmd, probe.readback)
	expect(probe, backend.frame_end_direct(ctx, &w.swapchain, cmd), "%s: the frame was presented", name)
	backend.device_wait_idle(ctx)

	pixels := make([]u8, int(extent.width) * int(extent.height) * 4, context.temp_allocator)
	backend.buffer_read(ctx, probe.readback, pixels)
	width, height := client_size(w.hwnd)
	expect(
		probe,
		extent == {width, height},
		"%s extent %dx%d matches the client area %dx%d",
		name,
		extent.width,
		extent.height,
		width,
		height,
	)
	check_scene(probe, name, pixels, extent.width, extent.height, true, clear)
}

offscreen_check :: proc(probe: ^Probe) {
	ctx := &probe.ctx
	target := backend.render_target_create(
		ctx,
		{OFFSCREEN_SIZE, OFFSCREEN_SIZE, 1},
		TARGET_FORMAT,
		{.ColorAttachment, .TransferSrc},
	)
	defer backend.image_destroy(ctx, target)

	cmd := backend.frame_begin_offscreen(ctx)
	backend.image_barrier(cmd, target, .Color_Write, backend.ImageAspectFlags{.Color})
	record_scene(probe, cmd, target, OFFSCREEN_SIZE, OFFSCREEN_SIZE, CLEAR)
	backend.frame_end_offscreen(ctx, cmd)

	pixels := backend.image_read_rgba8(ctx, target)
	defer delete(pixels)
	check_scene(probe, "offscreen", pixels, OFFSCREEN_SIZE, OFFSCREEN_SIZE, false, CLEAR)
}

alternate :: proc(probe: ^Probe, windows: []Window) {
	ctx := &probe.ctx
	presented, attempts, recreations, skipped := 0, 0, 0, 0
	resized_at := -1
	begin_max, recreate_max: time.Duration
	extents := make(map[[2]u32]int, context.temp_allocator)
	start := time.tick_now()

	for presented < ALTERNATING_FRAMES && attempts < MAX_ATTEMPTS {
		pump()
		w := &windows[presented % len(windows)]
		if presented > 0 && presented % RESIZE_EVERY == 0 && resized_at != presented {
			window_resize(w)
			resized_at = presented
			pump()
		}
		width, height := client_size(w.hwnd)
		handle := w.swapchain.handle
		begin_start := time.tick_now()
		cmd, ok := backend.frame_begin(ctx, &w.swapchain, width, height)
		begin_time := time.tick_since(begin_start)
		attempts += 1
		if w.swapchain.handle != handle {
			recreations += 1
			recreate_max = max(recreate_max, begin_time)
		} else {
			begin_max = max(begin_max, begin_time)
		}
		if !ok {
			skipped += 1
			continue
		}
		extent := w.swapchain.extent
		extents[{extent.width, extent.height}] += 1
		record_scene(probe, cmd, backend.frame_backbuffer(&w.swapchain), extent.width, extent.height, frame_color(presented))
		if backend.frame_end_direct(ctx, &w.swapchain, cmd) do presented += 1
		else do skipped += 1
	}
	elapsed := time.tick_since(start)

	expect(
		probe,
		presented == ALTERNATING_FRAMES,
		"alternating presents: %d of %d frames over %d swapchains in %.0f ms (%d attempts, %d skipped)",
		presented,
		ALTERNATING_FRAMES,
		len(windows),
		time.duration_milliseconds(elapsed),
		attempts,
		skipped,
	)
	expect(
		probe,
		recreations >= ALTERNATING_FRAMES / RESIZE_EVERY - 1,
		"swapchain recreations without device_wait_idle: %d (slowest frame_begin with recreation %.2f ms, without %.2f ms)",
		recreations,
		time.duration_milliseconds(recreate_max),
		time.duration_milliseconds(begin_max),
	)
	fmt.printfln("INFO extents presented: %v", extents)
}

main :: proc() {
	SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX)
	SetPriorityClass(win.GetCurrentProcess(), win.BELOW_NORMAL_PRIORITY_CLASS)
	win.CreateThread(nil, 0, watchdog, nil, 0, nil)

	deliberate_error := slice.contains(os.args[1:], "-deliberate-error")

	validation := Validation {
		console = log.create_console_logger(.Warning),
	}
	context.logger = log.Logger {
		procedure    = validation_log,
		data         = &validation,
		lowest_level = .Debug,
	}

	probe: Probe
	code := run(&probe, deliberate_error)
	if code != 0 do os.exit(code)

	fmt.printfln(
		"INFO validation messages: %d errors, %d warnings, %d loader or general warnings",
		validation.errors,
		validation.warnings,
		validation.general_warnings,
	)
	if deliberate_error {
		caught := validation.errors >= 1
		fmt.printfln("%s deliberate error reported by the layer: %s", "PASS" if caught else "FAIL", validation.first_error)
		os.exit(0 if caught else 1)
	}
	expect(&probe, validation.errors == 0 && validation.warnings == 0, "validation clean")
	if probe.failures > 0 {
		fmt.printfln("FAIL %d checks failed", probe.failures)
		os.exit(1)
	}
	fmt.println("PASS all checks")
}

run :: proc(probe: ^Probe, deliberate_error: bool) -> int {
	ctx := &probe.ctx
	loader, loader_ok := backend.vulkan_loader_win32()
	if !loader_ok do return 2
	if !backend.instance_init(
		ctx,
		{
			app_name = "probe_present",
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

	props: vk.PhysicalDeviceProperties
	vk.GetPhysicalDeviceProperties(ctx.physical_device, &props)
	fmt.printfln(
		"INFO device %s, profile UI, prefer Low_Power, api %d.%d, dual source blend %v",
		cstring(raw_data(props.deviceName[:])),
		vk.API_VERSION_MAJOR(props.apiVersion),
		vk.API_VERSION_MINOR(props.apiVersion),
		backend.limits(ctx).dual_source_blend,
	)
	fmt.println("INFO VK_LAYER_KHRONOS_validation active")

	if deliberate_error {
		sampler_desc := backend.sampler_desc_default()
		sampler_desc.anisotropy_enable = true
		sampler_desc.max_anisotropy = 4
		sampler := backend.sampler_create(ctx, sampler_desc)
		backend.sampler_destroy(ctx, sampler)
		backend.context_destroy(ctx)
		return 0
	}

	expect(probe, backend.limits(ctx).dual_source_blend, "the UI profile enabled dualSrcBlend")
	backend.bindless_init(ctx, {texture_count = 16, sampler_count = 1, cube_count = 1, storage_count = 1})
	probe.draw2d = backend.shader_create(
		ctx,
		{
			code = slice.to_bytes(DRAW2D_SPV),
			entry_points = {{"vertex_main", .Vertex}, {"fragment_main", .Fragment}},
		},
	)
	probe.dual = backend.shader_create(
		ctx,
		{
			code = slice.to_bytes(DUAL_SOURCE_SPV),
			entry_points = {{"vertex_main", .Vertex}, {"fragment_main", .Fragment}},
		},
	)
	attachments := backend.AttachmentLayout {
		color_count = 1,
		samples     = 1,
	}
	attachments.color[0] = TARGET_FORMAT
	probe.rects = backend.pipeline_create(
		ctx,
		{attachments = attachments, cull = .None, blend = .Premultiplied},
		{{probe.draw2d, "vertex_main"}, {probe.draw2d, "fragment_main"}},
	)
	probe.dual_blend = backend.pipeline_create(
		ctx,
		{attachments = attachments, cull = .None, blend = .Dual_Source},
		{{probe.dual, "vertex_main"}, {probe.dual, "fragment_main"}},
	)
	probe.prims = backend.buffer_create(draw.Prim, ctx, backend.MAX_FRAMES_IN_FLIGHT, {.Storage}, .Shared)
	probe.readback = backend.buffer_create(u8, ctx, READBACK_MAX * READBACK_MAX * 4, {.Transfer_Dst}, .Readback)

	offscreen_check(probe)

	instance := win.HINSTANCE(win.GetModuleHandleW(nil))
	class := win.WNDCLASSEXW {
		cbSize        = size_of(win.WNDCLASSEXW),
		lpfnWndProc   = window_proc,
		hInstance     = instance,
		lpszClassName = win.L("veil_probe_present"),
	}
	win.RegisterClassExW(&class)
	windows: [2]Window
	for &w, i in windows {
		ok: bool
		w, ok = window_create(probe, instance, i)
		if !ok do return 2
	}

	present_with_readback(probe, &windows[0], "swapchain A", CLEAR)
	present_with_readback(probe, &windows[1], "swapchain B", CLEAR)
	alternate(probe, windows[:])
	present_with_readback(probe, &windows[0], "swapchain A after resizes", AFTER_A)
	present_with_readback(probe, &windows[1], "swapchain B after resizes", AFTER_B)

	backend.device_wait_idle(ctx)
	backend.buffer_destroy(ctx, probe.prims)
	backend.buffer_destroy(ctx, probe.readback)
	backend.pipeline_destroy(ctx, probe.rects)
	backend.pipeline_destroy(ctx, probe.dual_blend)
	backend.shader_destroy(ctx, probe.draw2d)
	backend.shader_destroy(ctx, probe.dual)
	for &w in windows {
		backend.swapchain_destroy(ctx, &w.swapchain)
		backend.surface_destroy(ctx, w.surface)
		win.DestroyWindow(w.hwnd)
	}
	backend.context_destroy(ctx)
	win.UnregisterClassW(win.L("veil_probe_present"), instance)
	return 0
}
