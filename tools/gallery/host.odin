#+build windows
package gallery

import zt "veil:ztrace"
import "base:runtime"
import "core:math"

import "veil:draw"
import backend "veil:graphics/backend"
import "veil:input"
import "veil:platform"
import "veil:text"
import "veil:ui"

TARGET_FORMAT :: backend.Format.Bgra8_Unorm
RETRY_SECONDS :: 0.015

Appearance :: enum u8 {
	Auto,
	Light,
	Dark,
}

Host :: struct {
	gpu:           backend.Context,
	renderer:      draw.Renderer,
	fonts:         text.System,
	system:        platform.Platform,
	c:             ui.Context,
	list:          draw.List,
	theme:         ui.Theme,
	view:          proc(h: ^Host),
	window:        ^platform.Window,
	surface:       backend.Surface,
	swapchain:     backend.Swapchain,
	target:        backend.Image,
	client:        [2]i32,
	scale:         f32,
	zoom:          f32,
	appearance:    Appearance,
	active:        bool,
	look:          input.Look,
	gamma:         text.Gamma,
	gamma_auto:    bool,
	gamma_monitor: rawptr,
	script_clock:  Maybe(f64),
	epoch:         f64,
	out:           ui.Frame_Out,
	action:        platform.Hit,
	hash:          u64,
	dirty:         bool,
	retry_at:      f64,
	in_tick:       bool,
	quit:          bool,
	frames:        int,
	presents:      int,
}

host_init :: proc(h: ^Host, name: cstring, raster: text.Raster_Mode, view: proc(h: ^Host)) -> bool {
	h.view = view
	h.gamma = text.DWRITE_DEFAULT_GAMMA
	h.dirty = true
	loader := backend.vulkan_loader_win32() or_return
	zt.mark("vulkan loader dll")
	instance := backend.InstanceDesc {
		app_name   = name,
		loader     = loader,
		extensions = backend.WIN32_INSTANCE_EXTENSIONS[:],
	}
	backend.instance_init(&h.gpu, instance) or_return
	zt.mark("vk instance")
	backend.device_init(&h.gpu, {profile = .UI, prefer = .Low_Power}) or_return
	zt.mark("vk device")
	_, _ = text.dwrite_system_init(&h.fonts, raster, {}, "en-us") or_return
	zt.mark("dwrite init")
	draw.renderer_init(&h.renderer, {ctx = &h.gpu, text = &h.fonts, target_format = TARGET_FORMAT}) or_return
	zt.mark("draw renderer + 2 pipelines")
	ui.init(&h.c, &h.fonts)
	return true
}

host_destroy :: proc(h: ^Host) {
	backend.device_wait_idle(&h.gpu)
	ui.destroy(&h.c)
	draw.list_destroy(&h.list)
	if h.target != {} do backend.image_destroy(&h.gpu, h.target)
	if h.window != nil do window_close(h)
	draw.renderer_destroy(&h.renderer)
	text.system_destroy(&h.fonts)
	backend.context_destroy(&h.gpu)
	platform.shutdown(&h.system)
}

host_now :: proc(h: ^Host) -> f64 {
	return h.script_clock.? or_else platform.now() - h.epoch
}

host_scale :: proc(h: ^Host) -> f32 {
	return h.zoom if h.zoom > 0 else h.scale
}

host_look :: proc(h: ^Host) -> input.Look {
	look := h.look
	if h.appearance != .Auto do look.dark = h.appearance == .Dark
	return look
}

host_due :: proc(h: ^Host) -> f64 {
	if h.client.x <= 0 || h.client.y <= 0 do return ui.WAKE_NEVER
	if h.window != nil {
		if !platform.window_can_draw(h.window) do return ui.WAKE_NEVER
		if platform.window_wants_frame(h.window) do return 0
	}
	moving := h.out.animating || h.out.ambient || h.out.rebuild
	if h.dirty || moving || draw.uploads_queued(&h.renderer) do return h.retry_at
	return h.out.wake_at
}

host_run :: proc(h: ^Host, until := ui.WAKE_NEVER) {
	for !h.quit {
		if platform.pump(&h.system) do h.quit = true
		host_tick(h)
		now := host_now(h)
		if h.quit || now >= until do break
		platform.wait(&h.system, wait_ms(min(host_due(h), until) - now))
	}
}

host_tick :: proc(h: ^Host) {
	if h.in_tick do return
	h.in_tick = true
	defer h.in_tick = false
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	if h.window == nil {
		if host_now(h) >= host_due(h) do host_frame(h, nil)
		return
	}
	window_take_events(h)
	if host_now(h) >= host_due(h) {
		if events, ok := platform.window_begin_frame(h.window); ok do host_frame(h, events)
	}
	window_act(h)
}

host_frame :: proc(h: ^Host, events: []input.Event) {
	now := host_now(h)
	h.theme = ui.theme_from_look(host_look(h))
	h.dirty = false
	h.frames += 1
	build(h, events, now, true)
	zt.mark("frame 1 build")
	if h.out.rebuild do build(h, nil, now, false)
	zt.mark("frame 1 rebuild")
	if h.window != nil do window_apply(h)
	unpaced := h.window == nil && h.script_clock == nil
	h.retry_at = 0 if present(h) && !unpaced else now + RETRY_SECONDS
}

@(private = "file")
build :: proc(h: ^Host, events: []input.Event, now: f64, again: bool) {
	frame := ui.Frame_In {
		events         = events,
		size           = {f32(h.client.x), f32(h.client.y)},
		scale          = host_scale(h),
		now            = now,
		window_active  = h.active,
		theme          = &h.theme,
		reduce_motion  = h.look.reduce_motion,
		caret_blink_ms = h.look.caret_blink_ms,
		again          = again,
	}
	ui.begin(&h.c, frame, &h.list)
	h.view(h)
	h.out = ui.end(&h.c)
}

@(private = "file")
present :: proc(h: ^Host) -> (shown: bool) {
	width, height := u32(h.client.x), u32(h.client.y)
	clear := h.theme.colors.window
	content := draw.list_hash(&h.list)
	_, needed := draw.render_needed(&h.renderer, &h.list, width, height, clear, h.gamma, h.hash, content)
	if !needed && !h.swapchain.require_recreate do return false
	if h.window != nil {
		shown = window_present(h, content = content)
	} else {
		target_fit(h, width, height)
		cmd := backend.frame_begin_offscreen(&h.gpu)
		h.hash = draw.render(&h.renderer, cmd, h.target, &h.list, clear, h.gamma, content).hash
		backend.frame_end_offscreen(&h.gpu, cmd)
		shown = true
	}
	if shown {
		h.presents += 1
		zt.mark("frame 1 present")
		if !draw.uploads_queued(&h.renderer) do _ = zt.finish()
	}
	return
}

@(private = "file")
target_fit :: proc(h: ^Host, width, height: u32) {
	if h.target != {} {
		extent := backend.image_desc(&h.gpu, h.target).extent
		if extent.width == width && extent.height == height do return
		backend.image_destroy(&h.gpu, h.target)
	}
	usage := backend.ImageUsageFlags{.ColorAttachment, .TransferSrc}
	h.target = backend.render_target_create(&h.gpu, {width, height, 1}, TARGET_FORMAT, usage)
}

@(private = "file")
wait_ms :: proc(seconds: f64) -> u32 {
	if seconds >= f64(max(u32)) / 1000 do return max(u32)
	return u32(math.ceil(max(seconds, 0) * 1000))
}
