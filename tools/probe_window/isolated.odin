package probe_window

import "core:fmt"
import "core:os"
import win "core:sys/windows"

import "veil:input"
import "veil:platform"

Isolated :: struct {
	probe:           ^Probe,
	window:          ^platform.Window,
	ticks_by_resize: int,
	ticks_by_timer:  int,
	last_client:     [2]i32,
}

isolated_tick :: proc(user: rawptr) {
	s := (^Isolated)(user)
	if s.window == nil do return
	if s.window.client != s.last_client {
		s.last_client = s.window.client
		s.ticks_by_resize += 1
	} else {
		s.ticks_by_timer += 1
	}
}

isolated_main :: proc(report: string) -> int {
	if !in_private_station() do return 4
	file, err := os.create(report)
	if err != nil do return 5
	output = file

	probe := new(Probe)
	if !platform.init(&probe.plat) {
		expect(probe, false, "platform.init in the private station")
		return 1
	}
	state := Isolated {
		probe = probe,
	}
	state.window = platform.window_create(
		&probe.plat,
		{
			title = "isolated",
			size = MAIN_DP,
			min_size = MIN_DP,
			position = [2]i32{60, 40},
			on_tick = isolated_tick,
			user = &state,
		},
	)
	if state.window == nil {
		expect(probe, false, "window_create in the private station")
		return 1
	}
	w := state.window
	l := layout_for(w.client, w.scale)
	caption_apply(w, l)

	isolated_clipboard(probe)
	isolated_activation(probe, w)
	isolated_capture(probe, w)
	isolated_cursor(probe, w)
	isolated_keys(probe, w)
	isolated_placement(probe, w)
	isolated_maximize(probe, w)
	isolated_minimize(probe, w)
	isolated_background(probe)
	isolated_size_loop(&state)

	platform.shutdown(&probe.plat)
	return 0 if probe.failures == 0 else 1
}

isolated_clipboard :: proc(probe: ^Probe) {
	empty_private_clipboard()
	defer empty_private_clipboard()
	_, had := platform.clipboard_text(&probe.plat)
	expect(probe, !had, "an empty clipboard reads as no text")
	set := platform.clipboard_set_text(&probe.plat, "one\ntwo é😀")
	units := 0
	if win.OpenClipboard(nil) {
		handle := win.GetClipboardData(win.CF_UNICODETEXT)
		if handle != nil do units = int(win.GlobalSize(win.HGLOBAL(handle))) / size_of(u16)
		win.CloseClipboard()
	}
	text, ok := platform.clipboard_text(&probe.plat)
	expect(probe, set && ok && text == "one\ntwo é😀", "text clipboard round trip %q", text)
	expect(probe, units >= len("one\r\ntwo ") + 4, "the clipboard holds CRLF text with a terminator (%d units)", units)
	platform.clipboard_set_text(&probe.plat, "again")
	text, ok = platform.clipboard_text(&probe.plat)
	expect(probe, ok && text == "again", "a second copy replaces the first %q", text)
}

empty_private_clipboard :: proc() {
	if !in_private_station() || !win.OpenClipboard(nil) do return
	win.EmptyClipboard()
	win.CloseClipboard()
}

isolated_activation :: proc(probe: ^Probe, w: ^platform.Window) {
	platform.window_show(w, true)
	hwnd := win.HWND(w.hwnd)
	focus, is_focus := last_event_of(w, input.Focus_Event)
	expect(
		probe,
		win.GetActiveWindow() == hwnd && w.active && is_focus && focus.focused,
		"window_show(activate = true) activates a normal window and queues Focus_Event",
	)
	platform.window_clear_events(w)
}

isolated_capture :: proc(probe: ^Probe, w: ^platform.Window) {
	hwnd := win.HWND(w.hwnd)
	send(w, win.WM_LBUTTONDOWN, win.MK_LBUTTON, make_lparam(50, 100))
	held := win.GetCapture() == hwnd
	send(w, win.WM_LBUTTONUP, 0, make_lparam(-40, 100))
	up, is_up := last_event(w).(input.Mouse_Event)
	expect(
		probe,
		held && win.GetCapture() == nil && is_up && !up.down && up.pos == {-40, 100},
		"a press captures the mouse and a release outside the window still arrives %v",
		last_event(w),
	)
	send(w, win.WM_LBUTTONDOWN, win.MK_LBUTTON, make_lparam(50, 100))
	win.ReleaseCapture()
	_, is_leave := last_event(w).(input.Mouse_Leave)
	expect(probe, is_leave && w.buttons_down == {}, "losing the capture mid-press cancels it with Mouse_Leave")
	platform.window_clear_events(w)
}

isolated_cursor :: proc(probe: ^Probe, w: ^platform.Window) {
	platform.window_set_cursor(w, .IBeam)
	handled := send(w, win.WM_SETCURSOR, win.WPARAM(uintptr(w.hwnd)), make_lparam(win.HTCLIENT, win.WM_MOUSEMOVE))
	expect(
		probe,
		handled == 1 && GetCursor() == probe.plat.cursors[.IBeam],
		"WM_SETCURSOR shows the cursor the UI asked for",
	)
	platform.window_set_cursor(w, .Hidden)
	send(w, win.WM_SETCURSOR, win.WPARAM(uintptr(w.hwnd)), make_lparam(win.HTCLIENT, win.WM_MOUSEMOVE))
	expect(probe, GetCursor() == nil, "the hidden cursor hides it")
	platform.window_set_cursor(w, .Arrow)
}

isolated_keys :: proc(probe: ^Probe, w: ^platform.Window) {
	keys: [256]u8
	keys[win.VK_CONTROL] = 0x80
	keys[win.VK_SHIFT] = 0x80
	SetKeyboardState(raw_data(keys[:]))
	send(w, win.WM_KEYDOWN, win.WPARAM('K'), win.LPARAM(0x0025_0001))
	key, is_key := last_event(w).(input.Key_Event)
	expect(
		probe,
		is_key && key.key == .K && key.mods == {.Ctrl, .Shift},
		"held modifiers reach Key_Event.mods %v",
		last_event(w),
	)
	keys = {}
	SetKeyboardState(raw_data(keys[:]))

	send(w, win.WM_SYSCOMMAND, win.SC_KEYMENU, 0)
	expect(probe, !w.modal, "tapping Alt or F10 does not enter the menu loop")

	platform.window_clear_events(w)
	send(w, win.WM_SYSKEYDOWN, win.VK_F4, win.LPARAM(0x203E_0001))
	platform.pump(&probe.plat)
	_, closed := last_event_of(w, input.Close_Event)
	expect(probe, closed && bool(win.IsWindow(win.HWND(w.hwnd))), "Alt+F4 becomes Close_Event and the window stays")
	platform.window_clear_events(w)
}

isolated_placement :: proc(probe: ^Probe, w: ^platform.Window) {
	before := platform.window_placement(w)
	moved := before
	moved.bounds.x += 10
	moved.bounds.y += 20
	platform.window_set_placement(w, moved)
	after := platform.window_placement(w)
	r := window_rect(w)
	expect(
		probe,
		!before.maximized && after == moved && r.right - r.left == moved.bounds.z,
		"placement round trip %v -> %v",
		before.bounds,
		after.bounds,
	)
	shown_before := platform.window_is_shown(w)
	platform.window_hide(w)
	platform.window_set_placement(w, {bounds = before.bounds, maximized = true})
	expect(
		probe,
		shown_before && !platform.window_is_shown(w),
		"restoring a placement while hidden keeps the window hidden",
	)
	platform.window_show(w, true)
	restored := platform.window_placement(w)
	expect(
		probe,
		w.maximized && restored.maximized && restored.bounds == before.bounds,
		"the next show opens it maximized, with the normal bounds kept",
	)
	platform.window_toggle_maximize(w)
	platform.window_clear_events(w)
}

isolated_maximize :: proc(probe: ^Probe, w: ^platform.Window) {
	hwnd := win.HWND(w.hwnd)
	before := window_rect(w)
	platform.window_toggle_maximize(w)
	resize, is_resize := last_event_of(w, input.Resize_Event)
	work := platform.window_work_area(w)
	origin := screen_of(w, {0, 0})
	client := client_size(w)
	covers := origin == {work.x, work.y} && client == {work.z, work.w}
	reveal := work.w - client.y
	expect(
		probe,
		w.maximized && is_resize && resize.maximized && (covers || (origin.x == work.x && reveal > 0 && reveal <= 2)),
		"maximized: the client %v at %v fills the work area %v",
		client,
		origin,
		work,
	)
	l := layout_for(client, w.scale)
	caption_apply(w, l)
	expect(
		probe,
		hit_client(w, {client.x - 1, 0}) == win.HTCLOSE && hit_client(w, {client.x / 2, 0}) == win.HTCAPTION,
		"maximized: the top-right screen corner is the close button and the top edge drags instead of resizing",
	)
	platform.window_toggle_maximize(w)
	expect(
		probe,
		!w.maximized && !bool(win.IsZoomed(hwnd)) && window_rect(w) == before,
		"toggling again restores the bounds %v",
		window_rect(w),
	)
	platform.window_clear_events(w)
}

isolated_minimize :: proc(probe: ^Probe, w: ^platform.Window) {
	w.damaged = true
	wanted_before := platform.window_wants_frame(w)
	platform.window_minimize(w)
	w.damaged = true
	expect(
		probe,
		wanted_before && w.minimized && !platform.window_wants_frame(w),
		"a damaged window wants a frame until it is minimized",
	)
	platform.window_show(w, true)
	expect(probe, !w.minimized && platform.window_wants_frame(w), "window_show restores a minimized window")
	platform.window_clear_events(w)
}

isolated_background :: proc(probe: ^Probe) {
	active := win.GetActiveWindow()
	w := platform.window_create(
		&probe.plat,
		{title = "isolated background", size = MAIN_DP, position = [2]i32{4000, 40}, background = true},
	)
	platform.window_show(w, true)
	before := window_rect(w)
	platform.window_toggle_maximize(w)
	platform.window_minimize(w)
	platform.window_set_placement(w, {bounds = {4010, 40, 496, 328}, maximized = true})
	after := window_rect(w)
	expect(
		probe,
		win.GetActiveWindow() == active && !w.active && !w.maximized && !w.minimized && after.left == before.left + 10,
		"a background window refuses activation, maximize and minimize, and stays off-screen at %d",
		after.left,
	)
	platform.window_destroy(w)
}

isolated_size_loop :: proc(s: ^Isolated) {
	w := s.window
	hwnd := win.HWND(w.hwnd)
	before := client_size(w)
	s.last_client = before
	s.ticks_by_resize, s.ticks_by_timer = 0, 0
	thread := win.CreateThread(nil, 0, size_loop_driver, w.hwnd, 0, nil)
	send(w, win.WM_SYSCOMMAND, win.SC_SIZE, 0)
	win.WaitForSingleObject(thread, win.INFINITE)
	win.CloseHandle(thread)
	after := client_size(w)
	expect(
		s.probe,
		after != before && s.ticks_by_resize > 0 && s.last_client == after && !w.modal,
		"Windows' own size loop, driven by posted arrow keys: %v -> %v, ticked on %d sizes",
		before,
		after,
		s.ticks_by_resize,
	)
	expect(s.probe, s.ticks_by_timer > 0, "that loop also ran the 10 ms tick %d times between sizes", s.ticks_by_timer)
	expect(s.probe, bool(win.IsWindow(hwnd)), "the size loop ended cleanly")
}

size_loop_driver :: proc "system" (param: rawptr) -> win.DWORD {
	hwnd := win.HWND(param)
	win.Sleep(100)
	for _ in 0 ..< 6 {
		win.PostMessageW(hwnd, win.WM_KEYDOWN, win.VK_RIGHT, win.LPARAM(0x014D_0001))
		win.Sleep(40)
	}
	win.PostMessageW(hwnd, win.WM_KEYDOWN, win.VK_RETURN, win.LPARAM(0x001C_0001))
	return 0
}

last_event_of :: proc(w: ^platform.Window, $T: typeid) -> (event: T, ok: bool) {
	#reverse for e in w.events {
		if v, is := e.(T); is do return v, true
	}
	return
}

isolated_argument :: proc() -> (report: string, ok: bool) {
	if len(os.args) == 3 && os.args[1] == ISOLATED_FLAG do return os.args[2], true
	return
}

emit :: proc(line: string) {
	fmt.fprintln(output, line)
	os.flush(output)
}
