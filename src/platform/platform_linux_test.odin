#+build linux
package platform

import "core:reflect"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sys/linux"
import "core:testing"
import "core:thread"
import "core:time"

import wl "shared:odin-wayland"
import "shared:odin-wayland/xdg"

// A window whose compositor never answers: the test reads its requests, and answers itself.
@(private = "file")
Lone_Window :: struct {
	using window: Window,
	system:       Platform,
	registry:     ^wl.registry,
	peer:         linux.Fd,
}

@(private = "file")
lone_window_init :: proc(l: ^Lone_Window) {
	ends: [2]linux.Fd
	linux.socketpair(.UNIX, .STREAM, {}, &ends)
	l.peer = ends[1]
	l.system.ctx = context
	l.system.display = wl.display_connect_to_fd(i32(ends[0]))
	l.registry = wl.display_get_registry(l.system.display)
	l.system.compositor = (^wl.compositor)(wl.registry_bind(l.registry, 1, &wl.compositor_interface, 1))
	l.surface = wl.compositor_create_surface(l.system.compositor)
	l.platform = &l.system
	l.visible = true
	event_queue_init(&l.queue)
	event_queue_init(&l.taken)
	lone_window_requests(l)
}

@(private = "file")
lone_window_destroy :: proc(l: ^Lone_Window) {
	if l.frame != nil do wl.callback_destroy(l.frame)
	wl.surface_destroy(l.surface)
	wl.compositor_destroy(l.system.compositor)
	wl.registry_destroy(l.registry)
	wl.display_disconnect(l.system.display)
	linux.close(l.peer)
	event_queue_destroy(&l.queue)
	event_queue_destroy(&l.taken)
}

// The opcodes sent since the last call. After init only the surface sends any.
@(private = "file")
lone_window_requests :: proc(l: ^Lone_Window) -> []u32 {
	wl.display_flush(l.system.display)
	words: [256]u32
	size, _ := linux.recv(l.peer, ([^]u8)(&words)[:size_of(words)], {.DONTWAIT})
	opcodes := make([dynamic]u32, context.temp_allocator)
	for at := 0; at < size / size_of(u32); at += int(words[at + 1] >> 16) / size_of(u32) {
		append(&opcodes, words[at + 1] & 0xFFFF)
	}
	return opcodes[:]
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
		{seat_listener, wl.seat_interface, SEAT_VERSION},
		{pointer_listener, wl.pointer_interface, SEAT_VERSION},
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
