#+build windows
package gallery

import "core:fmt"
import "core:strings"
import "core:time"

import "veil:draw"
import backend "veil:graphics/backend"
import "veil:input"
import "veil:platform"
import "veil:ui"
import "veil:uitest"

HARNESS_LOOK :: input.Look {
	accent         = {0x00, 0x78, 0xD4, 0xFF},
	caret_blink_ms = 530,
}

GPU_BUDGET :: 192 << 20

@(private = "file")
fake_clipboard: string

@(private = "file")
script_size: [2]f32

@(private = "file")
warming: bool

harness_duplicate_ids: int

harness_host :: proc(h: ^Host) -> uitest.Host {
	h.look = HARNESS_LOOK
	h.script_clock = 1
	h.scale = 1
	h.active = true
	h.c.clipboard = harness_clipboard()
	return {
		user = h,
		frame = harness_frame,
		resize = proc(user: rawptr, size: [2]f32) {
			h := (^Host)(user)
			script_size = size
			harness_fit(h)
		},
		rescale = proc(user: rawptr, scale: f32) {
			h := (^Host)(user)
			h.scale = scale
			harness_fit(h)
		},
		theme = proc(user: rawptr, dark: bool) {
			h := (^Host)(user)
			h.look.dark = dark
			h.dirty = true
		},
		view = proc(user: rawptr) -> uitest.View {
			h := (^Host)(user)
			size := [2]f32{f32(h.client.x), f32(h.client.y)}
			return {size, harness_nodes(h.out.tree, context.temp_allocator)}
		},
		capture = harness_capture,
		idle = harness_idle,
		usage = proc(user: rawptr) -> uitest.Usage {
			h := (^Host)(user)
			used, _ := backend.memory_budget(&h.gpu)
			return {gpu_bytes = i64(used), gpu_budget_bytes = GPU_BUDGET, validation_errors = validation.count}
		},
	}
}

harness_frame :: proc(user: rawptr, events: []input.Event, dt: time.Duration) -> uitest.Frame {
	h := (^Host)(user)
	h.script_clock = host_now(h) + time.duration_seconds(dt)
	harness_pump(h)
	for event in events {
		if focus, is_focus := event.(input.Focus_Event); is_focus do h.active = focus.focused
	}
	frames, scale := h.frames, h.c.scale
	started := uitest.thread_cpu()
	if len(events) > 0 || host_now(h) >= host_due(h) do host_frame(h, events)
	cpu := uitest.thread_cpu() - started

	activity := uitest.Activity.Settled
	if h.out.animating || h.out.rebuild || h.dirty {
		activity = .Animating
	} else if draw.uploads_queued(&h.renderer) {
		activity = .Loading
	}
	if h.c.scale != scale do warming = true
	harness_duplicate_ids = max(harness_duplicate_ids, h.out.duplicate_ids)
	timed := h.frames > frames && !warming
	if activity == .Settled do warming = false
	return {activity = activity, drawn = timed, cpu = cpu}
}

harness_idle :: proc(user: rawptr, window: time.Duration) -> (frames: int) {
	h := (^Host)(user)
	start := host_now(h)
	h.epoch = platform.now() - start
	h.script_clock = nil
	before := h.frames
	host_run(h, start + time.duration_seconds(window))
	h.script_clock = host_now(h)
	return h.frames - before
}

harness_capture :: proc(user: rawptr, allocator := context.allocator) -> uitest.Bitmap {
	h := (^Host)(user)
	bitmap := uitest.Bitmap {
		width  = int(h.client.x),
		height = int(h.client.y),
	}
	if h.window == nil {
		if h.target != {} do bitmap.pixels = backend.image_read_rgba8(&h.gpu, h.target, allocator)
		return bitmap
	}
	bytes := bitmap.width * bitmap.height * 4
	readback := backend.buffer_create(u8, &h.gpu, bytes, {.Transfer_Dst}, .Readback)
	defer backend.buffer_destroy(&h.gpu, readback)
	if !window_present(h, readback) do return bitmap
	backend.device_wait_idle(&h.gpu)
	bitmap.pixels = make([]u8, bytes, allocator)
	backend.buffer_read(&h.gpu, readback, bitmap.pixels)
	for i := 0; i < bytes; i += 4 do bitmap.pixels[i], bitmap.pixels[i + 2] = bitmap.pixels[i + 2], bitmap.pixels[i]
	return bitmap
}

show_page :: proc(p: ^uitest.Player, name: string, loc := #caller_location) {
	if p.failure != nil do return
	h := (^Host)(p.host.user)
	h.dirty = true
	warming = true
	if !shell_open_page(name) {
		names := make([dynamic]string, context.temp_allocator)
		for page in pages[:page_count] do append(&names, page.name)
		list := strings.join(names[:], ", ", context.temp_allocator)
		uitest.fail(p, loc, "expected a page (%s), got %q", list, name)
	}
	uitest.step(p)
}

show_shell :: proc(p: ^uitest.Player, on: bool, loc := #caller_location) {
	if p.failure != nil do return
	h := (^Host)(p.host.user)
	h.dirty = true
	shell.bare = !on
	uitest.step(p)
}

set_clipboard :: proc(p: ^uitest.Player, text: string, loc := #caller_location) {
	if p.failure != nil do return
	h := (^Host)(p.host.user)
	h.dirty = true
	clipboard_replace(text)
	uitest.step(p)
}

expect_clipboard :: proc(p: ^uitest.Player, text: string, loc := #caller_location) {
	if p.failure != nil do return
	h := (^Host)(p.host.user)
	h.dirty = true
	if fake_clipboard != text do uitest.fail(p, loc, "expected the clipboard to hold %q, got %q", text, fake_clipboard)
	uitest.step(p)
}

harness_nodes :: proc(tree: ^ui.Semantic_Tree, allocator := context.allocator) -> []uitest.Node {
	if tree == nil do return nil
	nodes := make([]uitest.Node, len(tree.nodes), allocator)
	for n, i in tree.nodes {
		flags: uitest.Node_Flags
		if .Disabled in n.marks do flags += {.Disabled}
		if .Focused in n.marks do flags += {.Focused}
		if .Checked in n.marks do flags += {.Checked}
		if .Selected in n.marks do flags += {.Selected}
		if .Expanded in n.marks do flags += {.Expanded}
		nodes[i] = {
			role  = strings.to_lower(fmt.tprint(n.role), allocator),
			name  = n.name,
			text  = n.value,
			rect  = {n.visible.x, n.visible.y, n.visible.w, n.visible.h},
			flags = flags,
		}
	}
	return nodes
}

@(private = "file")
harness_fit :: proc(h: ^Host) {
	want := [2]i32{i32(script_size.x * h.scale + 0.5), i32(script_size.y * h.scale + 0.5)}
	h.dirty = true
	if h.window == nil {
		h.client = want
		return
	}
	bounds := platform.window_bounds(h.window)
	outer := bounds.zw + want - h.window.client
	platform.window_set_bounds(h.window, bounds.x, bounds.y, outer.x, outer.y)
	harness_pump(h)
}

@(private = "file")
harness_pump :: proc(h: ^Host) {
	if h.window == nil do return
	h.in_tick = true
	platform.pump(&h.system)
	h.in_tick = false
	h.client = h.window.client
	platform.window_begin_frame(h.window)
}

@(private = "file")
harness_clipboard :: proc() -> ui.Clipboard {
	return {
		read = proc(data: rawptr, allocator := context.temp_allocator) -> string {
			return strings.clone(fake_clipboard, allocator)
		},
		write = proc(data: rawptr, text: string) -> bool {
			clipboard_replace(text)
			return true
		},
	}
}

@(private = "file")
clipboard_replace :: proc(text: string) {
	delete(fake_clipboard)
	fake_clipboard = strings.clone(text)
}
