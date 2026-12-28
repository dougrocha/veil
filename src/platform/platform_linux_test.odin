#+build linux
package platform

import "core:reflect"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:sys/linux"
import "core:testing"
import "core:thread"
import "core:time"

import wl "shared:odin-wayland"
import "shared:odin-wayland/ext"
import "shared:odin-wayland/wlr"
import "shared:odin-wayland/wp"
import "shared:odin-wayland/xdg"

import "../input"

// A window whose compositor never answers: the test reads its requests, and answers itself.
@(private)
Lone_Window :: struct {
	using window: Window,
	system:       Platform,
	registry:     ^wl.registry,
	peer:         linux.Fd,
}

// With fractional, the compositor offers wp_viewporter and wp_fractional_scale_manager_v1.
@(private)
lone_window_init :: proc(l: ^Lone_Window, fractional := false) {
	ends: [2]linux.Fd
	linux.socketpair(.UNIX, .STREAM, {}, &ends)
	l.peer = ends[1]
	l.system.ctx = context
	l.system.display = wl.display_connect_to_fd(i32(ends[0]))
	l.registry = wl.display_get_registry(l.system.display)
	l.system.compositor = (^wl.compositor)(wl.registry_bind(l.registry, 1, &wl.compositor_interface, 1))
	if fractional {
		registry_listener.global(&l.system, l.registry, 2, "wp_viewporter", 1)
		registry_listener.global(&l.system, l.registry, 3, "wp_fractional_scale_manager_v1", 1)
	}
	l.surface = wl.compositor_create_surface(l.system.compositor)
	l.platform = &l.system
	window_scale_init(l)
	l.visible = true
	l.configured = true
	event_queue_init(&l.queue)
	event_queue_init(&l.taken)
	lone_window_requests(l)
}

@(private)
lone_window_destroy :: proc(l: ^Lone_Window) {
	keyboard_destroy(&l.system.keyboard)
	if l.frame != nil do wl.callback_destroy(l.frame)
	window_scale_destroy(l)
	for o in l.system.outputs do output_destroy(o)
	delete(l.system.outputs)
	delete(l.system.windows)
	pointer_destroy(&l.system)
	if l.system.cursor_shapes != nil do wp.cursor_shape_manager_v1_destroy(l.system.cursor_shapes)
	if l.system.seat != nil do wl.seat_release(l.system.seat)
	wl.surface_destroy(l.surface)
	if l.system.viewporter != nil do wp.viewporter_destroy(l.system.viewporter)
	if l.system.fractional_scales != nil do wp.fractional_scale_manager_v1_destroy(l.system.fractional_scales)
	wl.compositor_destroy(l.system.compositor)
	wl.registry_destroy(l.registry)
	wl.display_disconnect(l.system.display)
	linux.close(l.peer)
	if l.system.wake_fd != 0 do linux.close(l.system.wake_fd)
	event_queue_destroy(&l.queue)
	event_queue_destroy(&l.taken)
}

@(private = "file")
Request :: struct {
	object: u32,
	opcode: u32,
	args:   []i32,
}

// What was sent since the last call.
@(private = "file")
lone_window_sent :: proc(l: ^Lone_Window) -> []Request {
	wl.display_flush(l.system.display)
	words := make([]u32, 256, context.temp_allocator)
	size, _ := linux.recv(l.peer, ([^]u8)(raw_data(words))[:len(words) * size_of(u32)], {.DONTWAIT})
	requests := make([dynamic]Request, context.temp_allocator)
	for at := 0; at < size / size_of(u32); {
		length := int(words[at + 1] >> 16) / size_of(u32)
		args := transmute([]i32)words[at + 2:at + length]
		append(&requests, Request{object = words[at], opcode = words[at + 1] & 0xFFFF, args = args})
		at += length
	}
	return requests[:]
}

// The opcodes sent since the last call. After init only the surface sends any.
@(private = "file")
lone_window_requests :: proc(l: ^Lone_Window) -> []u32 {
	sent := lone_window_sent(l)
	opcodes := make([]u32, len(sent), context.temp_allocator)
	for request, i in sent do opcodes[i] = request.opcode
	return opcodes
}

@(private = "file")
is_request :: proc(r: Request, object: rawptr, opcode: u32, args: ..i32) -> bool {
	return r.object == wl.proxy_get_id((^wl.proxy)(object)) && r.opcode == opcode && slice.equal(r.args, args)
}

@(private = "file")
lone_window_present :: proc(l: ^Lone_Window, queued: bool) -> bool {
	// Stands in for backend.frame_end_direct: the driver commits the surface when it queues a present.
	end :: proc(surface: ^wl.surface, queued: bool, _: int) -> bool {
		if queued do wl.surface_commit(surface)
		return queued
	}
	return window_present(l, end, l.surface, queued, 0)
}

// FrameLoop.tla's two mistakes: drawing without waiting for the callback, and dropping input meanwhile.
@(test)
input_waits_for_the_frame_callback :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)

	for _ in 0 ..< 2 {
		testing.expect(t, lone_window_present(&l, true))
		requests := lone_window_requests(&l)
		asked_first := slice.equal(requests, []u32{wl.SURFACE_FRAME, wl.SURFACE_COMMIT})
		testing.expectf(t, asked_first, "the present has to commit the callback request: %v", requests)

		text_push(&l, "a")
		_, ok := window_begin_frame(&l)
		testing.expect(t, !ok && !window_wants_frame(&l), "a frame before the compositor asked for one")

		frame_listener.done(&l.window, l.frame, 0)
		testing.expect(t, window_wants_frame(&l))
		events, _ := window_begin_frame(&l)
		testing.expect(t, len(events) == 1, "the input didn't reach the next frame")
	}
}

@(test)
a_failed_present_is_not_waited_for :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)

	testing.expect(t, !lone_window_present(&l, false))
	_, ok := window_begin_frame(&l)
	testing.expect(t, ok, "waiting for a callback that no present asked for")
	testing.expect(t, lone_window_present(&l, true))
	_, ok = window_begin_frame(&l)
	testing.expect(t, !ok, "the retry that worked isn't waited for")
	requests := lone_window_requests(&l)
	asked_once := slice.equal(requests, []u32{wl.SURFACE_FRAME, wl.SURFACE_COMMIT})
	testing.expectf(t, asked_once, "both presents share one callback request: %v", requests)
}

// A new scale is reported before the size that follows from it.
@(private = "file")
expect_rescaled :: proc(t: ^testing.T, events: []input.Event, scale: f32, dpi: u32, size: [2]i32) {
	if !testing.expectf(t, len(events) == 2, "want a scale and a size: %v", events) do return
	testing.expect_value(t, events[0].(input.Scale_Event), input.Scale_Event{dpi = dpi, scale = scale})
	testing.expect_value(t, events[1].(input.Resize_Event), input.Resize_Event{size = size})
}

@(test)
a_fractional_scale_draws_every_pixel_the_window_covers :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l, fractional = true)
	defer lone_window_destroy(&l)
	window_configure(&l, {size = {101, 51}})
	window_show(&l, false)
	_, _ = window_begin_frame(&l)

	surface_listener.preferred_buffer_scale(&l.window, l.surface, 2) // sent along with the fraction
	fractional_scale_listener.preferred_scale(&l.window, l.fractional, 180)
	events, _ := window_begin_frame(&l)
	expect_rescaled(t, events, 1.5, 144, {152, 77}) // 151.5 by 76.5, halves rounded up
	testing.expect_value(t, l.client, [2]i32{152, 77})

	lone_window_sent(&l)
	testing.expect(t, lone_window_present(&l, true))
	sent := lone_window_sent(&l)
	mapped := false
	for request in sent[:len(sent) - 1] {
		if is_request(request, l.viewport, wp.VIEWPORT_SET_DESTINATION, 101, 51) do mapped = true
	}
	last := sent[len(sent) - 1]
	testing.expectf(
		t,
		mapped && is_request(last, l.surface, wl.SURFACE_COMMIT),
		"the present has to commit the viewport's size: %v",
		sent,
	)
}

@(test)
a_whole_scale_is_told_to_the_surface_with_the_buffer :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)
	window_configure(&l, {size = {100, 50}})
	window_show(&l, false)
	l.system.hovered = &l.window
	pointer_listener.motion(&l.system, nil, 0, 10 * 256, 20 * 256)
	_, _ = window_begin_frame(&l)

	surface_listener.preferred_buffer_scale(&l.window, l.surface, 2)
	events, _ := window_begin_frame(&l)
	if !testing.expect_value(t, len(events), 3) do return
	expect_rescaled(t, events[:2], 2, 192, {200, 100})
	// The pointer hasn't moved, but it is at other pixels.
	testing.expect_value(t, events[2].(input.Mouse_Move).pos, [2]f32{20, 40})

	// The pointer is in pixels too, before and after it next moves.
	pointer_listener.button(&l.system, nil, 0, 0, 0x110, .pressed)
	// 1.5 logical pixels away is still the same click: the double-click box is in logical pixels too.
	pointer_listener.motion(&l.system, nil, 0, 11 * 256 + 128, 20 * 256)
	pointer_listener.button(&l.system, nil, 0, 0, 0x110, .pressed)
	events, _ = window_begin_frame(&l)
	if testing.expect_value(t, len(events), 3) {
		testing.expect_value(t, events[0].(input.Mouse_Event).pos, [2]f32{20, 40})
		testing.expect_value(t, events[1].(input.Mouse_Move).pos, [2]f32{23, 40})
		testing.expect_value(t, events[2].(input.Mouse_Event).clicks, 2)
	}

	// Not before the present: the surface may still get a buffer of the old, odd size.
	testing.expect_value(t, len(lone_window_sent(&l)), 0)
	testing.expect(t, lone_window_present(&l, true))
	sent := lone_window_sent(&l)
	testing.expectf(
		t,
		len(sent) == 3 &&
		is_request(sent[1], l.surface, wl.SURFACE_SET_BUFFER_SCALE, 2) &&
		is_request(sent[2], l.surface, wl.SURFACE_COMMIT),
		"want the frame request, the scale, then the commit: %v",
		sent,
	)
}

@(test)
an_unplugged_output_stops_counting :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)
	append(&l.system.windows, &l.window)
	// As on a compositor before wl_compositor 6: only the outputs say what the scale is.
	for id in ([]u32{7, 8}) do registry_listener.global(&l.system, l.registry, id, "wl_output", OUTPUT_VERSION)
	if !testing.expect_value(t, len(l.system.outputs), 2) do return
	dense, plain := l.system.outputs[0], l.system.outputs[1]
	output_listener.scale(dense, dense.handle, 2)
	window_configure(&l, {size = {100, 50}})
	window_show(&l, false)
	_, _ = window_begin_frame(&l)

	surface_listener.enter(&l.window, l.surface, plain.handle)
	surface_listener.enter(&l.window, l.surface, dense.handle)
	events, _ := window_begin_frame(&l)
	expect_rescaled(t, events, 2, 192, {200, 100})

	registry_listener.global_remove(&l.system, l.registry, dense.id) // with no wl_surface.leave first
	events, _ = window_begin_frame(&l)
	expect_rescaled(t, events, 1, 96, {100, 50})
	testing.expect_value(t, len(l.system.outputs), 1)

	output_listener.scale(plain, plain.handle, 3)
	output_listener.done(plain, plain.handle)
	events, _ = window_begin_frame(&l)
	expect_rescaled(t, events, 3, 288, {300, 150})

	surface_listener.leave(&l.window, l.surface, plain.handle)
	events, _ = window_begin_frame(&l)
	expect_rescaled(t, events, 1, 96, {100, 50})
}

@(test)
the_cursor_is_set_on_every_enter_and_change :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)
	append(&l.system.windows, &l.window)
	registry_listener.global(&l.system, l.registry, 5, "wl_seat", SEAT_VERSION)
	seat_listener.capabilities(&l.system, l.system.seat, .pointer)
	lone_window_sent(&l)

	// Without wp_cursor_shape a hidden cursor couldn't be shown again, so it isn't hidden.
	window_set_cursor(&l, .Hidden)
	pointer_listener.enter(&l.system, l.system.pointer, 39, l.surface, 0, 0)
	testing.expect_value(t, len(lone_window_sent(&l)), 0)
	pointer_listener.leave(&l.system, l.system.pointer, 40, l.surface)
	registry_listener.global(&l.system, l.registry, 4, "wp_cursor_shape_manager_v1", 2)
	lone_window_sent(&l)

	window_set_cursor(&l, .IBeam) // not under the pointer yet
	testing.expect_value(t, len(lone_window_sent(&l)), 0)

	// The last request is the one that counts, and it names the latest enter.
	expect_shape :: proc(t: ^testing.T, l: ^Lone_Window, serial: i32, shape: wp.cursor_shape_device_v1_shape) {
		sent := lone_window_sent(l)
		ok := len(sent) > 0 && l.system.cursor_device != nil
		ok =
			ok &&
			is_request(
				sent[len(sent) - 1],
				l.system.cursor_device,
				wp.CURSOR_SHAPE_DEVICE_V1_SET_SHAPE,
				serial,
				i32(shape),
			)
		testing.expectf(t, ok, "want shape %v at enter %d: %v", shape, serial, sent)
	}

	pointer_listener.enter(&l.system, l.system.pointer, 41, l.surface, 0, 0)
	expect_shape(t, &l, 41, .text)
	window_set_cursor(&l, .Hand)
	expect_shape(t, &l, 41, .pointer)

	window_set_cursor(&l, .Hidden)
	sent := lone_window_sent(&l)
	testing.expectf(
		t,
		len(sent) == 1 && is_request(sent[0], l.system.pointer, wl.POINTER_SET_CURSOR, 41, 0, 0, 0),
		"hiding is a set_cursor with no surface: %v",
		sent,
	)

	window_set_cursor(&l, .Arrow)
	pointer_listener.leave(&l.system, l.system.pointer, 42, l.surface)
	lone_window_sent(&l)
	pointer_listener.enter(&l.system, l.system.pointer, 43, l.surface, 0, 0)
	expect_shape(t, &l, 43, .default)
}

// Stands in for the compositor while window_create_overlay blocks: once the layer surface is committed,
// it sends that surface one event.
@(private = "file")
Answer :: struct {
	peer:     linux.Fd,
	shell:    u32, // the layer shell's id
	opcode:   u32, // of zwlr_layer_surface_v1's configure or closed
	args:     []u32,
	registry: u32, // its id when output 7 is unplugged ahead of that event, else 0
	returned: ^bool, // window_create_overlay has
}

@(private = "file")
answer_overlay :: proc(a: Answer) {
	answered := false
	for _ in 0 ..< 1000 {
		if sync.atomic_load(a.returned) do return
		if !answered do answered = answer_commit(a)
		time.sleep(time.Millisecond)
	}
	linux.shutdown(a.peer, .RDWR) // still blocked: fail the test instead of hanging it
}

@(private = "file")
answer_commit :: proc(a: Answer) -> bool {
	words: [256]u32
	// Only looked at: the test reads the requests afterwards.
	size, _ := linux.recv(a.peer, ([^]u8)(&words)[:size_of(words)], {.PEEK, .DONTWAIT})
	layer, surface: u32
	for at := 0; at < size / size_of(u32); at += int(words[at + 1] >> 16) / size_of(u32) {
		object, opcode := words[at], words[at + 1] & 0xFFFF
		if object == a.shell && opcode == wlr.LAYER_SHELL_V1_GET_LAYER_SURFACE {
			layer, surface = words[at + 2], words[at + 3]
		}
		if surface != 0 && object == surface && opcode == wl.SURFACE_COMMIT {
			if a.registry != 0 {
				// wl_registry.global_remove
				removed := [3]u32{a.registry, 3 * size_of(u32) << 16 | 1, 7}
				linux.send(a.peer, slice.to_bytes(removed[:]), {})
			}
			event := make([dynamic]u32, context.temp_allocator)
			append(&event, layer, u32(2 + len(a.args)) * size_of(u32) << 16 | a.opcode)
			append(&event, ..a.args)
			linux.send(a.peer, slice.to_bytes(event[:]), {})
			return true
		}
	}
	return false
}

@(private = "file")
LAYER_CONFIGURE :: 0
@(private = "file")
LAYER_CLOSED :: 1

// Gives l's platform a layer shell and output 7.
@(private = "file")
lone_layer_shell_init :: proc(l: ^Lone_Window) {
	registry_listener.global(&l.system, l.registry, 6, "zwlr_layer_shell_v1", LAYER_SHELL_VERSION)
	registry_listener.global(&l.system, l.registry, 7, "wl_output", OUTPUT_VERSION)
	lone_window_sent(l)
}

@(private = "file")
overlay_answered :: proc(
	l: ^Lone_Window,
	output, opcode: u32,
	args: []u32 = nil,
	unplug := false,
) -> (
	w: ^Window,
	err: Overlay_Error,
) {
	lone_window_sent(l) // drop what an earlier call left: the thread looks at what is there
	returned: bool
	answer := Answer {
		peer     = l.peer,
		shell    = wl.proxy_get_id((^wl.proxy)(l.system.layer_shell)) if l.system.layer_shell != nil else 0,
		opcode   = opcode,
		args     = args,
		returned = &returned,
	}
	if unplug do answer.registry = wl.proxy_get_id((^wl.proxy)(l.registry))
	compositor := thread.create_and_start_with_poly_data(answer, answer_overlay)
	defer thread.destroy(compositor)
	w, err = window_create_overlay(&l.system, output, "test")
	sync.atomic_store(&returned, true)
	return
}

@(private = "file")
lone_layer_shell_destroy :: proc(l: ^Lone_Window) {
	wl.proxy_destroy((^wl.proxy)(l.system.layer_shell))
}

@(test)
an_overlay_covers_its_output_on_top_with_the_keyboard :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)
	lone_layer_shell_init(&l)
	defer lone_layer_shell_destroy(&l)

	w, err := overlay_answered(&l, 7, LAYER_CONFIGURE, {31, 1280, 800})
	if !testing.expect_value(t, err, Overlay_Error.None) do return
	testing.expect_value(t, w.client, [2]i32{1280, 800})

	sent := lone_window_sent(&l)
	get: Maybe(Request)
	for r in sent {
		if r.object == wl.proxy_get_id((^wl.proxy)(l.system.layer_shell)) do get = r
	}
	created, ok := get.?
	if !testing.expectf(t, ok, "no layer surface was asked for: %v", sent) do return
	output := i32(wl.proxy_get_id((^wl.proxy)(l.system.outputs[0].handle)))
	testing.expect_value(t, created.args[2], output)
	testing.expect_value(t, created.args[3], i32(wlr.layer_shell_v1_layer.overlay))
	testing.expect_value(t, string(slice.to_bytes(created.args[5:])[:4]), "test")

	// All of it has to be there at the surface's first commit.
	expect_before_commit :: proc(
		t: ^testing.T,
		sent: []Request,
		w: ^Window,
		object: rawptr,
		opcode: u32,
		args: ..i32,
	) {
		for r in sent {
			if is_request(r, w.surface, wl.SURFACE_COMMIT) do break
			if is_request(r, object, opcode, ..args) do return
		}
		testing.expectf(t, false, "no request %v with %v before the commit: %v", opcode, args, sent)
	}
	expect_before_commit(t, sent, w, w.layer, wlr.LAYER_SURFACE_V1_SET_ANCHOR, 15)
	expect_before_commit(t, sent, w, w.layer, wlr.LAYER_SURFACE_V1_SET_EXCLUSIVE_ZONE, -1)
	expect_before_commit(t, sent, w, w.layer, wlr.LAYER_SURFACE_V1_SET_KEYBOARD_INTERACTIVITY, 1)
	surface := wl.proxy_get_id((^wl.proxy)(w.surface))
	region: u32
	for r in sent {
		if r.object == surface && r.opcode == wl.SURFACE_SET_OPAQUE_REGION do region = u32(r.args[0])
	}
	covered := false
	for r in sent {
		if r.object != region || r.opcode != wl.REGION_ADD || len(r.args) != 4 do continue
		x, y, width, height := i64(r.args[0]), i64(r.args[1]), i64(r.args[2]), i64(r.args[3])
		covered |= x <= 0 && y <= 0 && x + width >= 1280 && y + height >= 800
	}
	testing.expectf(t, covered, "the opaque region doesn't cover the surface: %v", sent)
	acked := false
	for r in sent {
		if is_request(r, w.layer, wlr.LAYER_SURFACE_V1_ACK_CONFIGURE, 31) do acked = true
	}
	testing.expectf(t, acked, "the configure wasn't acknowledged: %v", sent)

	// Destroying the surface while it still has its role is a protocol error.
	layer := wl.proxy_get_id((^wl.proxy)(w.layer))
	window_destroy(w)
	role_gone := false
	for r in lone_window_sent(&l) {
		if r.object == layer && r.opcode == wlr.LAYER_SURFACE_V1_DESTROY do role_gone = true
		if r.object == surface && r.opcode == wl.SURFACE_DESTROY {
			testing.expect(t, role_gone, "the surface was destroyed with its layer surface still there")
			return
		}
	}
	testing.expect(t, false, "the surface wasn't destroyed")
}

// Presenting to a layer surface whose output is gone blocks for good.
@(test)
a_closed_overlay_tells_the_app_and_is_not_drawn_again :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)
	lone_layer_shell_init(&l)
	defer lone_layer_shell_destroy(&l)
	l.system.wake_fd, _ = linux.eventfd(0, {.NONBLOCK})

	w, err := overlay_answered(&l, 7, LAYER_CONFIGURE, {31, 1280, 800})
	if !testing.expect_value(t, err, Overlay_Error.None) do return
	defer window_destroy(w)
	window_show(w, true)
	_, _ = window_begin_frame(w)
	end :: proc(surface: ^wl.surface, _: int, _: int) -> bool {
		wl.surface_commit(surface)
		return true
	}
	testing.expect(t, window_present(w, end, w.surface, 0, 0))

	closed := [2]u32{wl.proxy_get_id((^wl.proxy)(w.layer)), 8 << 16 | LAYER_CLOSED}
	linux.send(l.peer, slice.to_bytes(closed[:]), {})
	testing.expect(t, !pump(&l.system))
	told := false
	for event in w.events {
		if _, is_close := event.(input.Close_Event); is_close do told = true
	}
	testing.expectf(t, told, "no Close_Event: %v", w.events)
	// The callback asked for before it closed may still arrive.
	frame_listener.done(w, w.frame, 0)
	_, ok := window_begin_frame(w)
	testing.expect(t, !ok && !window_can_draw(w) && !window_wants_frame(w), "a closed overlay can be drawn")
}

@(test)
an_overlay_that_cannot_be_made_says_why :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)

	w, err := overlay_answered(&l, 7, LAYER_CONFIGURE)
	testing.expect_value(t, err, Overlay_Error.No_Layer_Shell)

	lone_layer_shell_init(&l)
	defer lone_layer_shell_destroy(&l)
	w, err = overlay_answered(&l, 8, LAYER_CONFIGURE, {31, 1280, 800})
	testing.expect_value(t, err, Overlay_Error.No_Output)
	// Closed instead of configured.
	w, err = overlay_answered(&l, 7, LAYER_CLOSED)
	testing.expect_value(t, err, Overlay_Error.No_Output)
	// Unplugged before the compositor read the request: it configures the window all the same.
	wl.registry_add_listener(l.registry, &registry_listener, &l.system)
	w, err = overlay_answered(&l, 7, LAYER_CONFIGURE, {31, 1280, 800}, unplug = true)
	testing.expect_value(t, err, Overlay_Error.No_Output)
	testing.expect(t, w == nil && len(l.system.windows) == 0, "a window was left behind")
}

@(private = "file")
Lone_Answer :: enum {
	Nothing,
	Refused,
	Hung_Up,
}

// Asks for the lock with the compositor's answer already in the socket: libwayland numbers objects in order, so
// the lock comes right after the manager and the roundtrip's callback right after the lock.
@(private = "file")
lone_lock :: proc(l: ^Lone_Window, answer: Lone_Answer) -> (lock_id: u32, err: Lock_Error) {
	FINISHED :: 1
	registry_listener.global(&l.system, l.registry, 8, "ext_session_lock_manager_v1", SESSION_LOCK_VERSION)
	lock_id = wl.proxy_get_id((^wl.proxy)(l.system.lock_manager)) + 1
	finished := [2]u32{lock_id, 8 << 16 | FINISHED}
	done := [3]u32{lock_id + 1, 12 << 16, 0}
	if answer == .Refused do linux.send(l.peer, slice.to_bytes(finished[:]), {})
	if answer == .Hung_Up do linux.shutdown(l.peer, .RDWR)
	else do linux.send(l.peer, slice.to_bytes(done[:]), {})
	return lock_id, session_lock(&l.system)
}

@(private = "file")
lone_lock_held :: proc(l: ^Lone_Window, locked: bool) -> (lock_id: u32) {
	lock_id, _ = lone_lock(l, .Nothing)
	if locked do session_lock_listener.locked(&l.system, l.system.lock)
	lone_window_sent(l)
	return
}

@(test)
a_refused_lock_is_known_before_a_window_can_be_asked_for :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)
	registry_listener.global(&l.system, l.registry, 7, "wl_output", OUTPUT_VERSION)
	_, err := lone_lock(&l, .Refused)
	defer ext.session_lock_manager_v1_destroy(l.system.lock_manager)
	testing.expect_value(t, err, Lock_Error.None)
	testing.expect_value(t, l.system.lock_state, Lock_State.Finished)
	_, window_err := window_create_lock(&l.system, 7)
	testing.expect_value(t, window_err, Lock_Window_Error.No_Lock)
}

// The compositor may have locked before the connection went, so it must not read as not locked.
@(test)
a_lock_without_an_answer_is_not_taken_for_unlocked :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)
	_, err := lone_lock(&l, .Hung_Up)
	defer ext.session_lock_manager_v1_destroy(l.system.lock_manager)
	defer session_lock_drop_without_unlocking(&l.system)
	testing.expect_value(t, err, Lock_Error.Not_Confirmed)
	testing.expect_value(t, l.system.lock_state, Lock_State.Pending)
}

@(test)
a_finished_lock_is_given_up_with_the_request_for_its_state :: proc(t: ^testing.T) {
	for locked in ([]bool{false, true}) {
		l: Lone_Window
		lone_window_init(&l)
		defer lone_window_destroy(&l)
		id := lone_lock_held(&l, locked)
		defer ext.session_lock_manager_v1_destroy(l.system.lock_manager)

		session_lock_listener.finished(&l.system, l.system.lock)
		testing.expect_value(t, l.system.lock_state, Lock_State.Finished)
		sent := lone_window_sent(&l)
		want: u32 = ext.SESSION_LOCK_V1_UNLOCK_AND_DESTROY if locked else ext.SESSION_LOCK_V1_DESTROY
		right := len(sent) == 1 && sent[0].object == id && sent[0].opcode == want
		testing.expectf(t, right, "locked %v: want request %d: %v", locked, want, sent)
	}
}

@(test)
a_lock_window_is_not_drawn_before_its_configure_or_after_its_output_goes :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)
	registry_listener.global(&l.system, l.registry, 7, "wl_output", OUTPUT_VERSION)
	lone_lock_held(&l, false)
	defer ext.session_lock_manager_v1_destroy(l.system.lock_manager)
	defer session_lock_drop_without_unlocking(&l.system)

	w, err := window_create_lock(&l.system, 7)
	if !testing.expect_value(t, err, Lock_Window_Error.None) do return
	defer window_destroy(w)
	window_show(w, true)
	for r in lone_window_sent(&l) {
		testing.expect(t, !is_request(r, w.surface, wl.SURFACE_COMMIT), "committed before the first configure")
	}
	testing.expect(t, !window_can_draw(w), "drawn before the compositor gave it a size")
	lock_surface_listener.configure(w, w.lock_surface, 1, 1280, 800)
	testing.expect(t, window_wants_frame(w))
	testing.expect_value(t, w.client, [2]i32{1280, 800})

	registry_listener.global_remove(&l.system, l.registry, 7)
	testing.expect(t, w.closed && !window_can_draw(w), "drawn on an output that is gone")
}

@(test)
a_lock_window_that_goes_makes_the_others_draw_again :: proc(t: ^testing.T) {
	l: Lone_Window
	lone_window_init(&l)
	defer lone_window_destroy(&l)
	registry_listener.global(&l.system, l.registry, 7, "wl_output", OUTPUT_VERSION)
	registry_listener.global(&l.system, l.registry, 9, "wl_output", OUTPUT_VERSION)
	lone_lock_held(&l, true)
	defer ext.session_lock_manager_v1_destroy(l.system.lock_manager)
	defer session_lock_drop_without_unlocking(&l.system)

	going, going_err := window_create_lock(&l.system, 7)
	if !testing.expect_value(t, going_err, Lock_Window_Error.None) do return
	left, left_err := window_create_lock(&l.system, 9)
	if !testing.expect_value(t, left_err, Lock_Window_Error.None) do return
	defer window_destroy(left)
	window_show(left, true)
	lock_surface_listener.configure(left, left.lock_surface, 1, 1280, 800)
	window_begin_frame(left)
	testing.expect(t, !window_wants_frame(left))

	window_destroy(going)
	testing.expect(t, window_wants_frame(left), "Hyprland gives it the keyboard only after another commit")
}

@(test)
shutdown_and_a_pending_lock_never_unlock :: proc(t: ^testing.T) {
	for locked in ([]bool{false, true}) {
		l: Lone_Window
		lone_window_init(&l)
		defer lone_window_destroy(&l)
		id := lone_lock_held(&l, locked)
		defer ext.session_lock_manager_v1_destroy(l.system.lock_manager)

		if !locked do testing.expect_value(t, session_unlock(&l.system), Unlock_Error.Not_Locked)
		session_lock_drop_without_unlocking(&l.system)
		sent := lone_window_sent(&l)
		if locked {
			testing.expectf(t, len(sent) == 0, "a locked session is left alone: %v", sent)
		} else {
			destroyed := len(sent) == 1 && sent[0].object == id && sent[0].opcode == ext.SESSION_LOCK_V1_DESTROY
			testing.expectf(t, destroyed, "want only a destroy: %v", sent)
		}
	}
}

// libwayland aborts on an event whose listener proc is nil, and a system update can add events.
@(test)
listeners_set_every_proc :: proc(t: ^testing.T) {
	Case :: struct {
		listener:  any,
		interface: wl.interface,
		version:   int,
	}
	cases := []Case {
		{registry_listener, wl.registry_interface, 1},
		{wm_base_listener, xdg.wm_base_interface, WM_BASE_VERSION},
		{xdg_surface_listener, xdg.surface_interface, WM_BASE_VERSION},
		{toplevel_listener, xdg.toplevel_interface, WM_BASE_VERSION},
		{frame_listener, wl.callback_interface, 1},
		{surface_listener, wl.surface_interface, COMPOSITOR_VERSION},
		{fractional_scale_listener, wp.fractional_scale_v1_interface, FRACTIONAL_SCALE_VERSION},
		{layer_surface_listener, wlr.layer_surface_v1_interface, LAYER_SHELL_VERSION},
		{session_lock_listener, ext.session_lock_v1_interface, SESSION_LOCK_VERSION},
		{lock_surface_listener, ext.session_lock_surface_v1_interface, SESSION_LOCK_VERSION},
		{output_listener, wl.output_interface, OUTPUT_VERSION},
		{seat_listener, wl.seat_interface, SEAT_VERSION},
		{pointer_listener, wl.pointer_interface, SEAT_VERSION},
		{keyboard_listener, wl.keyboard_interface, SEAT_VERSION},
	}
	for c in cases {
		testing.expect(t, c.version <= int(c.interface.version) || c.interface.name == "wl_callback")
		for field, i in reflect.struct_fields_zipped(c.listener.id) {
			// A signature starts with the version its event is new in, or with no number for 1.
			signature := string(c.interface.events[i].signature)
			since, _ := strconv.parse_int(signature[:len(signature) - len(strings.trim_left(signature, "0123456789"))])
			set := (^rawptr)(reflect.struct_field_value(c.listener, field).data)^ != nil
			testing.expectf(t, set || since > c.version, "%v has no %s", c.listener.id, field.name)
		}
	}
}

@(test)
wait_sends_what_a_full_socket_held_back :: proc(t: ^testing.T) {
	Peer :: struct {
		fd:     linux.Fd,
		filled: int,
	}
	ends: [2]linux.Fd
	testing.expect_value(t, linux.socketpair(.UNIX, .STREAM, {}, &ends), linux.Errno.NONE)
	defer linux.close(ends[1])
	wake_fd, _ := linux.eventfd(0, {.NONBLOCK})
	defer linux.close(wake_fd)
	p := Platform {
		display = wl.display_connect_to_fd(i32(ends[0])),
		wake_fd = wake_fd,
	}
	defer wl.display_disconnect(p.display)

	// Fill the socket, then queue a request that can't leave.
	junk: [4096]u8
	peer := Peer {
		fd = ends[1],
	}
	for {
		sent, err := linux.send(ends[0], junk[:], {.DONTWAIT})
		if err != .NONE do break
		peer.filled += sent
	}
	callback := wl.display_sync(p.display)
	defer wl.callback_destroy(callback)
	drain := thread.create_and_start_with_poly_data(peer, proc(peer: Peer) {
		time.sleep(20 * time.Millisecond)
		buf: [4096]u8
		for left := peer.filled; left > 0; {
			got, err := linux.recv(peer.fd, buf[:min(left, len(buf))], {})
			if err != .NONE do return
			left -= got
		}
	})
	wait(&p, 1000)
	thread.destroy(drain)

	request: [64]u8
	sent, _ := linux.recv(ends[1], request[:], {.DONTWAIT})
	testing.expect(t, sent > 0, "the request was still buffered when wait returned")
}
