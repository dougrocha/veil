package probe_window

import "base:intrinsics"
import "core:fmt"
import "core:sync"
import win "core:sys/windows"
import "core:time"

import "veil:input"
import "veil:platform"

check_creation :: proc(probe: ^Probe, w: ^platform.Window) {
	hwnd := win.HWND(w.hwnd)
	style := u32(win.GetWindowLongW(hwnd, win.GWL_STYLE))
	ex := u32(win.GetWindowLongW(hwnd, win.GWL_EXSTYLE))
	expect(
		probe,
		ex & (win.WS_EX_NOACTIVATE | win.WS_EX_TOOLWINDOW) == win.WS_EX_NOACTIVATE | win.WS_EX_TOOLWINDOW,
		"background window has WS_EX_NOACTIVATE and WS_EX_TOOLWINDOW (ex style %08X)",
		ex,
	)
	expect(
		probe,
		style & win.WS_OVERLAPPEDWINDOW == win.WS_OVERLAPPEDWINDOW,
		"main window keeps WS_OVERLAPPEDWINDOW for snap, the system menu and maximize (style %08X)",
		style,
	)
	expect(probe, platform.window_is_cloaked(w), "the window is cloaked before its first frame")
	expect(probe, !platform.window_is_shown(w), "the window is not shown before window_show")

	r := window_rect(w)
	origin := screen_of(w, {0, 0})
	client := client_size(w)
	left, right, bottom := frame_insets(w, win.GetDpiForWindow(hwnd))
	expect(
		probe,
		origin.y == r.top,
		"custom caption: the client area starts at the window's top edge (client top %d, window top %d)",
		origin.y,
		r.top,
	)
	expect(
		probe,
		origin.x == r.left + left && client == {r.right - r.left - left - right, r.bottom - r.top - bottom},
		"left, right and bottom keep the system resize borders (%d, %d, %d px)",
		left,
		right,
		bottom,
	)
	want := platform.dp_to_px(MAIN_DP, w.dpi)
	expect(probe, client == want, "client %v px is %v dp at %d dpi", client, MAIN_DP, w.dpi)
	expect(probe, w.client == client, "Window.client %v tracks GetClientRect %v", w.client, client)
}

check_first_frame :: proc(probe: ^Probe, host: ^Host) {
	w := host.window
	platform.window_show(w, false)
	expect(probe, bool(win.IsWindowVisible(win.HWND(w.hwnd))), "window_show(activate = false) made it visible")
	expect(probe, platform.window_is_cloaked(w), "still cloaked after show, before any present")
	expect(probe, host.presented == 0, "nothing presented before the loop ran")

	host.capture = true
	settle(probe)
	expect(probe, host.presented == 1, "the loop presented exactly one first frame (%d)", host.presented)
	expect(probe, host.first_present_cloaked, "the first frame was presented while the window was still cloaked")
	expect(probe, !platform.window_is_cloaked(w), "window_presented uncloaked it after the first present")
	if len(host.pixels) == 0 {
		expect(probe, false, "first frame readback")
		return
	}
	l := layout_for(host.pixels_size, w.scale)
	check_pixel(
		probe,
		host,
		"first frame caption drag area",
		{(l.icon.x + l.icon.z + l.minimize.x) / 2, l.caption / 2},
		CHROME,
	)
	check_pixel(probe, host, "first frame icon button", center(l.icon), ICON)
	check_pixel(probe, host, "first frame minimize", center(l.minimize), MINIMIZE)
	check_pixel(probe, host, "first frame maximize", center(l.maximize), MAXIMIZE)
	check_pixel(probe, host, "first frame close", center(l.close), CLOSE)
	check_pixel(probe, host, "first frame pane", center(l.pane), PANE)
	write_png_bgra(OUT_DIR + "/first_frame.png", host.pixels, host.pixels_size)

	shot, size, printed := print_window(w)
	if !printed {
		expect(probe, false, "PrintWindow(PW_RENDERFULLCONTENT) captured the window")
		return
	}
	defer delete(shot)
	write_png_bgra(OUT_DIR + "/printwindow.png", shot, size)
	r := window_rect(w)
	origin := screen_of(w, {0, 0})
	offset := [2]i32{origin.x - r.left, origin.y - r.top}
	composed := Host {
		pixels      = shot,
		pixels_size = size,
	}
	check_pixel(probe, &composed, "composed by DWM: close", center(l.close) + offset, CLOSE)
	check_pixel(
		probe,
		&composed,
		"composed by DWM: caption drag area",
		{(l.icon.x + l.icon.z + l.minimize.x) / 2, l.caption / 2} + offset,
		CHROME,
	)
	check_pixel(probe, &composed, "composed by DWM: top-left client pixel", offset + {2, 2}, CHROME)
	check_pixel(probe, &composed, "composed by DWM: pane", center(l.pane) + offset, PANE)
}

check_hit_tests :: proc(probe: ^Probe, w: ^platform.Window, label: string) {
	size := client_size(w)
	l := layout_for(size, w.scale)
	r := window_rect(w)
	Case :: struct {
		name:   string,
		screen: bool,
		at:     [2]i32,
		want:   win.LRESULT,
	}
	mid_y := (r.top + r.bottom) / 2
	mid_x := (r.left + r.right) / 2
	cases := [?]Case {
		{"caption drag area", false, {(l.icon.x + l.icon.z + l.minimize.x) / 2, l.caption / 2}, win.HTCAPTION},
		{"icon button", false, center(l.icon), win.HTCLIENT},
		{"minimize", false, center(l.minimize), win.HTMINBUTTON},
		{"maximize (snap layouts)", false, center(l.maximize), win.HTMAXBUTTON},
		{"close", false, center(l.close), win.HTCLOSE},
		{"pane", false, center(l.pane), win.HTCLIENT},
		{"just below the caption", false, {size.x / 2, l.caption + 1}, win.HTCLIENT},
		{"top resize band", false, {size.x / 2, 2}, win.HTTOP},
		{"top band over close", false, {center(l.close).x, 1}, win.HTTOP},
		{"left border", true, {r.left + 2, mid_y}, win.HTLEFT},
		{"right border", true, {r.right - 3, mid_y}, win.HTRIGHT},
		{"bottom border", true, {mid_x, r.bottom - 3}, win.HTBOTTOM},
		{"bottom-right corner", true, {r.right - 3, r.bottom - 3}, win.HTBOTTOMRIGHT},
		{"bottom-left corner", true, {r.left + 2, r.bottom - 3}, win.HTBOTTOMLEFT},
	}
	for c in cases {
		got: win.LRESULT
		if c.screen {
			got = send(w, win.WM_NCHITTEST, 0, make_lparam(c.at.x, c.at.y))
		} else {
			got = hit_client(w, c.at)
		}
		expect(probe, got == c.want, "hit test %s %s at %v: got %d, want %d", label, c.name, c.at, got, c.want)
	}
}

check_input :: proc(probe: ^Probe, host: ^Host) {
	w := host.window
	settle(probe)
	l := layout_for(client_size(w), w.scale)

	send(w, win.WM_MOUSEMOVE, 0, make_lparam(100, 150))
	move, is_move := last_event(w).(input.Mouse_Move)
	expect(probe, is_move && move.pos == {100, 150}, "WM_MOUSEMOVE -> Mouse_Move %v", last_event(w))

	send(w, win.WM_LBUTTONDOWN, win.MK_LBUTTON, make_lparam(100, 150))
	down, is_down := last_event(w).(input.Mouse_Event)
	expect(
		probe,
		is_down && down.button == .Left && down.down && down.clicks == 1 && down.pos == {100, 150},
		"WM_LBUTTONDOWN -> Mouse_Event %v",
		last_event(w),
	)
	expect(probe, win.GetCapture() == nil, "a background window never takes the mouse capture")
	send(w, win.WM_LBUTTONUP, 0, make_lparam(100, 150))
	up, is_up := last_event(w).(input.Mouse_Event)
	expect(probe, is_up && up.button == .Left && !up.down, "WM_LBUTTONUP -> Mouse_Event %v", last_event(w))

	send(w, win.WM_RBUTTONDOWN, win.MK_RBUTTON, make_lparam(30, 60))
	right, is_right := last_event(w).(input.Mouse_Event)
	expect(probe, is_right && right.button == .Right && right.down, "WM_RBUTTONDOWN -> Right %v", last_event(w))
	send(w, win.WM_RBUTTONUP, 0, make_lparam(30, 60))
	send(w, win.WM_XBUTTONDOWN, win.WPARAM(win.XBUTTON2) << 16, make_lparam(30, 60))
	x2, is_x2 := last_event(w).(input.Mouse_Event)
	expect(probe, is_x2 && x2.button == .X2 && x2.down, "WM_XBUTTONDOWN XBUTTON2 -> X2 %v", last_event(w))
	send(w, win.WM_XBUTTONUP, win.WPARAM(win.XBUTTON2) << 16, make_lparam(30, 60))

	wheel_at := screen_of(w, {100, 150})
	send(w, win.WM_MOUSEWHEEL, wheel_wparam(120), make_lparam(wheel_at.x, wheel_at.y))
	wheel, is_wheel := last_event(w).(input.Wheel_Event)
	expect(
		probe,
		is_wheel && wheel.delta == {0, 1} && !wheel.precise && wheel.pos == {100, 150},
		"WM_MOUSEWHEEL +120 -> Wheel_Event %v",
		last_event(w),
	)
	send(w, win.WM_MOUSEWHEEL, wheel_wparam(-30), make_lparam(wheel_at.x, wheel_at.y))
	fine, is_fine := last_event(w).(input.Wheel_Event)
	expect(probe, is_fine && fine.delta == {0, -0.25} && fine.precise, "WM_MOUSEWHEEL -30 -> precise %v", last_event(w))
	send(w, win.WM_MOUSEHWHEEL, wheel_wparam(120), make_lparam(wheel_at.x, wheel_at.y))
	tilt, is_tilt := last_event(w).(input.Wheel_Event)
	expect(probe, is_tilt && tilt.delta == {1, 0}, "WM_MOUSEHWHEEL -> horizontal %v", last_event(w))

	send(w, win.WM_KEYDOWN, win.WPARAM('A'), win.LPARAM(0x001E_0001))
	key, is_key := last_event(w).(input.Key_Event)
	expect(
		probe,
		is_key && key.key == .A && key.scan == 0x1E && key.down && !key.repeat,
		"WM_KEYDOWN A -> %v",
		last_event(w),
	)
	send(w, win.WM_KEYDOWN, win.WPARAM('A'), win.LPARAM(0x401E_0001))
	again, is_again := last_event(w).(input.Key_Event)
	expect(probe, is_again && again.repeat, "auto-repeat flag -> repeat %v", last_event(w))
	send(w, win.WM_KEYUP, win.WPARAM('A'), win.LPARAM(uintptr(0xC01E_0001)))
	key_up, is_key_up := last_event(w).(input.Key_Event)
	expect(probe, is_key_up && key_up.key == .A && !key_up.down, "WM_KEYUP A -> %v", last_event(w))
	send(w, win.WM_KEYDOWN, win.VK_RIGHT, win.LPARAM(0x014D_0001))
	arrow, is_arrow := last_event(w).(input.Key_Event)
	expect(
		probe,
		is_arrow && arrow.key == .Right && arrow.scan == 0xE04D,
		"extended Right arrow -> scan E04D %v",
		last_event(w),
	)
	before := len(w.events)
	send(w, win.WM_KEYDOWN, 0xE5, win.LPARAM(0x001E_0001))
	expect(probe, len(w.events) == before, "VK_PROCESSKEY (the IME owns the key) produces no Key_Event")

	send(w, win.WM_CHAR, 'h', 1)
	send(w, win.WM_CHAR, 'i', 1)
	text, is_text := last_event(w).(input.Text_Event)
	expect(probe, is_text && text.text == "hi", "two WM_CHAR -> one Text_Event %q", text.text)
	before = len(w.events)
	send(w, win.WM_CHAR, 0x08, 1)
	send(w, win.WM_CHAR, 0x1B, 1)
	expect(probe, len(w.events) == before, "control characters (Backspace, Esc) produce no Text_Event")
	send(w, win.WM_KEYDOWN, win.VK_SPACE, win.LPARAM(0x0039_0001))
	send(w, win.WM_CHAR, 0xD83D, 1)
	send(w, win.WM_CHAR, 0xDE00, 1)
	emoji, is_emoji := last_event(w).(input.Text_Event)
	expect(probe, is_emoji && emoji.text == "😀", "UTF-16 surrogate pair -> %q", emoji.text)
	expect(probe, send(w, win.WM_UNICHAR, win.UNICODE_NOCHAR, 0) == 1, "WM_UNICHAR UNICODE_NOCHAR answers TRUE")
	send(w, win.WM_KEYDOWN, win.VK_SPACE, win.LPARAM(0x0039_0001))
	send(w, win.WM_UNICHAR, 0x1F389, 1)
	party, is_party := last_event(w).(input.Text_Event)
	expect(probe, is_party && party.text == "🎉", "WM_UNICHAR U+1F389 -> %q", party.text)

	send(w, win.WM_IME_STARTCOMPOSITION, 0, 0)
	ime_begin, is_begin := last_event(w).(input.Ime_Event)
	expect(probe, is_begin && ime_begin.phase == .Begin, "WM_IME_STARTCOMPOSITION -> Ime_Event Begin")
	send(w, win.WM_IME_ENDCOMPOSITION, 0, 0)
	ime_end, is_end := last_event(w).(input.Ime_Event)
	expect(probe, is_end && ime_end.phase == .End, "WM_IME_ENDCOMPOSITION -> Ime_Event End")

	close_at := screen_of(w, center(l.close))
	nc := send(w, win.WM_NCMOUSEMOVE, win.HTCLOSE, make_lparam(close_at.x, close_at.y))
	hover, is_hover := last_event(w).(input.Mouse_Move)
	expect(
		probe,
		nc == 0 && is_hover && hover.pos == {f32(center(l.close).x), f32(center(l.close).y)},
		"WM_NCMOUSEMOVE over HTCLOSE -> Mouse_Move at the close button in client px %v",
		last_event(w),
	)
	send(w, win.WM_NCLBUTTONDOWN, win.HTCLOSE, make_lparam(close_at.x, close_at.y))
	press, is_press := last_event(w).(input.Mouse_Event)
	expect(
		probe,
		is_press && press.down && press.button == .Left,
		"WM_NCLBUTTONDOWN on HTCLOSE -> Mouse_Event down %v",
		last_event(w),
	)
	send(w, win.WM_NCLBUTTONUP, win.HTCLOSE, make_lparam(close_at.x, close_at.y))
	release, is_release := last_event(w).(input.Mouse_Event)
	expect(probe, is_release && !release.down, "WM_NCLBUTTONUP on HTCLOSE -> Mouse_Event up %v", last_event(w))
	expect(
		probe,
		bool(win.IsWindow(win.HWND(w.hwnd))) && w.visible,
		"the caption button press left the window to the UI (not closed by DefWindowProc)",
	)

	max_at := screen_of(w, center(l.maximize))
	send(w, win.WM_NCLBUTTONDOWN, win.HTMAXBUTTON, make_lparam(max_at.x, max_at.y))
	send(w, win.WM_NCLBUTTONUP, win.HTMAXBUTTON, make_lparam(max_at.x, max_at.y))
	expect(probe, !bool(win.IsZoomed(win.HWND(w.hwnd))), "a maximize button press does not maximize by itself")

	send(w, win.WM_ACTIVATE, win.WPARAM(1), 0)
	focus, is_focus := last_event(w).(input.Focus_Event)
	expect(probe, is_focus && focus.focused && w.active, "WM_ACTIVATE -> Focus_Event focused")
	send(w, win.WM_ACTIVATE, win.WPARAM(0), 0)
	blur, is_blur := last_event(w).(input.Focus_Event)
	expect(probe, is_blur && !blur.focused && !w.active, "WM_ACTIVATE inactive -> Focus_Event unfocused")

	host_seen_before := len(host.seen)
	settle(probe)
	saw_leave := false
	for e in host.seen[host_seen_before:] {
		if _, is_leave := e.(input.Mouse_Leave); is_leave do saw_leave = true
	}
	expect(probe, saw_leave, "TrackMouseEvent delivered Mouse_Leave (the real cursor is elsewhere)")
	expect(probe, !platform.window_wants_frame(w), "the frame after input consumed every event")
}

check_ime :: proc(probe: ^Probe, w: ^platform.Window) {
	attached, _ := platform.window_ime_attached(w)
	expect(probe, attached, "the IME context starts attached")
	platform.window_set_ime(w, nil)
	attached, _ = platform.window_ime_attached(w)
	expect(probe, !attached, "window_set_ime(nil) detaches the IME context when no text field has focus")
	caret := [4]f32{120, 60, 2, 18}
	platform.window_set_ime(w, caret)
	candidate: [4]i32
	attached, candidate = platform.window_ime_attached(w)
	expect(
		probe,
		attached && candidate == {120, 60, 2, 18},
		"window_set_ime(caret) reattaches and excludes the caret %v from the candidate window",
		candidate,
	)
	platform.window_set_ime(w, nil)
	attached, _ = platform.window_ime_attached(w)
	expect(probe, !attached, "detached again")
}

check_resize_steps :: proc(probe: ^Probe, host: ^Host) {
	w := host.window
	hwnd := win.HWND(w.hwnd)
	for step in RESIZE_STEPS {
		outer := outer_for_client(w, step)
		before := host.presented
		host.capture = true
		win.SetWindowPos(hwnd, nil, 0, 0, outer.x, outer.y, win.SWP_NOMOVE | win.SWP_NOZORDER | win.SWP_NOACTIVATE)
		settle(probe)
		client := client_size(w)
		expect(
			probe,
			client == step && host.presented == before + 1 && host.extent == client && w.client == client,
			"programmatic resize to %v: client %v, presented %d frame, extent %v",
			step,
			client,
			host.presented - before,
			host.extent,
		)
		if len(host.pixels) > 0 && host.pixels_size == client {
			l := layout_for(client, w.scale)
			got_close := pixel(host, center(l.close))
			got_corner := pixel(host, {client.x - 2, client.y - 2})
			expect(
				probe,
				got_close == CLOSE && got_corner == CHROME,
				"frame at %v follows the new layout: close %v, bottom-right chrome %v",
				client,
				got_close == CLOSE,
				got_corner == CHROME,
			)
		}
	}
}

check_modal_resize :: proc(probe: ^Probe, host: ^Host) {
	w := host.window
	hwnd := win.HWND(w.hwnd)
	settle(probe)
	send(w, win.WM_ENTERSIZEMOVE, 0, 0)
	expect(probe, w.modal, "WM_ENTERSIZEMOVE starts the modal tick")

	base := client_size(w)
	missing, mismatched := 0, 0
	slowest, total: time.Duration
	for i in 1 ..= MODAL_STEPS {
		target := base + {i32(i) * 9, i32(i) * 5}
		outer := outer_for_client(w, target)
		before := host.presented
		start := time.tick_now()
		win.SetWindowPos(hwnd, nil, 0, 0, outer.x, outer.y, win.SWP_NOMOVE | win.SWP_NOZORDER | win.SWP_NOACTIVATE)
		took := time.tick_since(start)
		slowest = max(slowest, took)
		total += took
		if host.presented != before + 1 do missing += 1
		if host.extent != client_size(w) || host.extent != target do mismatched += 1
	}
	expect(
		probe,
		missing == 0,
		"every one of %d drag-resize steps presented inside WM_SIZE, before SetWindowPos returned (%d missing)",
		MODAL_STEPS,
		missing,
	)
	expect(probe, mismatched == 0, "every drag-resize step presented at the new client size (%d wrong)", mismatched)
	info(
		"drag-resize step (WM_SIZE, swapchain recreate, draw, present): mean %.2f ms, slowest %.2f ms",
		time.duration_milliseconds(total) / MODAL_STEPS,
		time.duration_milliseconds(slowest),
	)

	ticks := probe.ticks
	presents := host.presented
	deadline := time.tick_now()
	for time.tick_since(deadline) < 150 * time.Millisecond {
		platform.pump(&probe.plat)
		platform.wait(&probe.plat, 10)
	}
	expect(
		probe,
		probe.ticks - ticks >= 5 && host.presented == presents,
		"inside the size loop the 10 ms timer ticked %d times and drew nothing new (%d presents)",
		probe.ticks - ticks,
		host.presented - presents,
	)

	wake_target = &probe.plat
	thread := win.CreateThread(nil, 0, waker, rawptr(uintptr(0)), 0, nil)
	win.WaitForSingleObject(thread, win.INFINITE)
	win.CloseHandle(thread)
	msg: win.MSG
	got := win.PeekMessageW(&msg, win.HWND(probe.plat.wake_hwnd), platform.WM_WAKE, platform.WM_WAKE, win.PM_REMOVE)
	wakes := probe.plat.wakes
	ticks = probe.ticks
	if got do win.DispatchMessageW(&msg)
	expect(
		probe,
		bool(got) && probe.plat.wakes == wakes + 1 && probe.ticks == ticks + 1,
		"a wake posted from a worker thread during the size loop ran the tick (results keep flowing while dragging)",
	)

	send(w, win.WM_EXITSIZEMOVE, 0, 0)
	expect(probe, !w.modal, "WM_EXITSIZEMOVE ends the modal tick")
	settle(probe)

	thread = win.CreateThread(nil, 0, waker, rawptr(uintptr(0)), 0, nil)
	win.WaitForSingleObject(thread, win.INFINITE)
	win.CloseHandle(thread)
	ticks = probe.ticks
	platform.pump(&probe.plat)
	expect(
		probe,
		probe.ticks == ticks,
		"outside a modal loop the wake only wakes the loop; the window procedure does not tick",
	)
}

check_min_size :: proc(probe: ^Probe, host: ^Host) {
	w := host.window
	win.SetWindowPos(win.HWND(w.hwnd), nil, 0, 0, 100, 80, win.SWP_NOMOVE | win.SWP_NOZORDER | win.SWP_NOACTIVATE)
	settle(probe)
	client := client_size(w)
	want := platform.dp_to_px(MIN_DP, w.dpi)
	expect(
		probe,
		client == want && host.extent == client,
		"a 100x80 window is held at the minimum client %v (got %v)",
		want,
		client,
	)
	outer := outer_for_client(w, platform.dp_to_px(MAIN_DP, w.dpi))
	win.SetWindowPos(
		win.HWND(w.hwnd),
		nil,
		0,
		0,
		outer.x,
		outer.y,
		win.SWP_NOMOVE | win.SWP_NOZORDER | win.SWP_NOACTIVATE,
	)
	settle(probe)
}

check_dpi :: proc(probe: ^Probe, host: ^Host) {
	w := host.window
	hwnd := win.HWND(w.hwnd)
	settle(probe)
	original_dpi := w.dpi
	original_client := client_size(w)
	targets := [2]u32{original_dpi * 3 / 2, original_dpi}
	for new_dpi in targets {
		old_client := client_size(w)
		old_dpi := w.dpi
		size: win.SIZE
		answered := send(w, win.WM_GETDPISCALEDSIZE, win.WPARAM(new_dpi), win.LPARAM(uintptr(&size)))
		left, right, bottom := frame_insets(w, new_dpi)
		scaled := [2]i32 {
			i32((i64(old_client.x) * i64(new_dpi) + i64(old_dpi) / 2) / i64(old_dpi)),
			i32((i64(old_client.y) * i64(new_dpi) + i64(old_dpi) / 2) / i64(old_dpi)),
		}
		expect(
			probe,
			answered == 1 && size.cx == scaled.x + left + right && size.cy == scaled.y + bottom,
			"WM_GETDPISCALEDSIZE %d -> %d keeps the client in dp: window %dx%d for client %v",
			old_dpi,
			new_dpi,
			size.cx,
			size.cy,
			scaled,
		)

		r := window_rect(w)
		real_left, real_right, real_bottom := frame_insets(w, win.GetDpiForWindow(hwnd))
		suggested := win.RECT {
			r.left,
			r.top,
			r.left + size.cx - (left + right) + (real_left + real_right),
			r.top + size.cy - bottom + real_bottom,
		}
		first_event := len(w.events)
		host.capture = true
		send(w, win.WM_DPICHANGED, win.WPARAM(uintptr(new_dpi | new_dpi << 16)), win.LPARAM(uintptr(&suggested)))
		scale_seen, resize_after_scale := false, false
		for e in w.events[first_event:] {
			#partial switch v in e {
			case input.Scale_Event:
				scale_seen = v.dpi == new_dpi && abs(v.scale - f32(new_dpi) / 96) < 0.0001
			case input.Resize_Event:
				resize_after_scale = scale_seen
			}
		}
		expect(
			probe,
			scale_seen && resize_after_scale,
			"WM_DPICHANGED %d queued Scale_Event then Resize_Event",
			new_dpi,
		)
		after := window_rect(w)
		expect(probe, after == suggested, "the suggested rectangle was applied: %v", after)
		settle(probe)
		client := client_size(w)
		expect(
			probe,
			client == scaled && host.extent == client && w.client == client,
			"after the DPI change the window presented at %v (extent %v)",
			client,
			host.extent,
		)
		if len(host.pixels) > 0 && host.pixels_size == client {
			l := layout_for(client, w.scale)
			check_pixel(probe, host, fmt.tprintf("%d dpi close", new_dpi), center(l.close), CLOSE)
			check_pixel(
				probe,
				host,
				fmt.tprintf("%d dpi caption bottom row", new_dpi),
				{client.x / 2, l.caption - 2},
				CHROME,
			)
			check_pixel(probe, host, fmt.tprintf("%d dpi pane top row", new_dpi), {client.x / 2, l.caption + 2}, PANE)
			if new_dpi != original_dpi {
				write_png_bgra(fmt.tprintf("%s/dpi_%d.png", OUT_DIR, new_dpi), host.pixels, host.pixels_size)
			}
		}
		check_hit_tests(probe, w, fmt.tprintf("at %d dpi", new_dpi))
	}
	expect(
		probe,
		client_size(w) == original_client && w.dpi == original_dpi,
		"back at %d dpi the client is %v again",
		original_dpi,
		client_size(w),
	)
}

check_panel :: proc(probe: ^Probe, host: ^Host) {
	w := host.window
	expect(probe, platform.window_is_cloaked(w), "the panel is cloaked until its first frame")
	platform.window_show(w, false)
	host.capture = true
	settle(probe)
	client := client_size(w)
	r := window_rect(w)
	expect(
		probe,
		host.presented == 1 && host.first_present_cloaked && !platform.window_is_cloaked(w),
		"the panel presented its first frame cloaked, then uncloaked",
	)
	expect(
		probe,
		client == {r.right - r.left, r.bottom - r.top} && client == platform.dp_to_px(PANEL_DP, w.dpi),
		"the panel has no frame: client %v equals the window %dx%d",
		client,
		r.right - r.left,
		r.bottom - r.top,
	)
	expect(
		probe,
		hit_client(w, {2, 2}) == win.HTCLIENT && hit_client(w, {client.x / 2, 10}) == win.HTCLIENT,
		"the panel hit-tests as client everywhere",
	)
	if len(host.pixels) > 0 {
		check_pixel(probe, host, "panel card", client / 2, PANEL_CARD)
		check_pixel(probe, host, "panel edge", {3, 3}, PANEL_FILL)
	}
	platform.window_hide(w)
	expect(
		probe,
		platform.window_is_cloaked(w) && !w.visible,
		"window_hide re-cloaks so the next show presents before it appears",
	)
	platform.window_show(w, false)
	settle(probe)
	expect(probe, host.presented == 2 && !platform.window_is_cloaked(w), "showing again presented once, then uncloaked")
}

check_theme :: proc(probe: ^Probe) {
	settle(probe)
	real := platform.look(&probe.plat)
	probe.plat.look.dark = !real.dark
	w := probe.hosts[0].window
	setting := win.utf8_to_wstring("ImmersiveColorSet", context.temp_allocator)
	send(w, win.WM_SETTINGCHANGE, 0, win.LPARAM(uintptr(rawptr(setting))))
	all := true
	for host in probe.hosts {
		theme, is_theme := last_event(host.window).(input.Theme_Event)
		all &&= is_theme && theme.look == real
	}
	expect(
		probe,
		all && platform.look(&probe.plat) == real,
		"WM_SETTINGCHANGE ImmersiveColorSet re-read the look and queued Theme_Event on every window",
	)
	before := len(w.events)
	send(w, win.WM_SETTINGCHANGE, 0, win.LPARAM(uintptr(rawptr(setting))))
	expect(probe, len(w.events) == before, "an unchanged look queues no Theme_Event")
	settle(probe)
}

check_close :: proc(probe: ^Probe, host: ^Host) {
	w := host.window
	send(w, win.WM_CLOSE, 0, 0)
	_, is_close := last_event(w).(input.Close_Event)
	expect(
		probe,
		is_close && bool(win.IsWindow(win.HWND(w.hwnd))),
		"WM_CLOSE -> Close_Event; the app decides, the window stays",
	)
	settle(probe)
}

cycle_counts :: proc() -> (process, thread: u64) {
	QueryProcessCycleTime(win.GetCurrentProcess(), &process)
	QueryThreadCycleTime(win.GetCurrentThread(), &thread)
	return
}

cycles_per_ms :: proc() -> f64 {
	start := time.tick_now()
	first := intrinsics.read_cycle_counter()
	win.Sleep(100)
	last := intrinsics.read_cycle_counter()
	return f64(last - first) / time.duration_milliseconds(time.tick_since(start))
}

check_idle :: proc(probe: ^Probe) {
	settle(probe)
	per_ms := cycles_per_ms()
	presents := total_presents(probe)
	ticks := probe.ticks
	wakeups := 0
	process_start, thread_start := cycle_counts()
	start := time.tick_now()
	for {
		left := IDLE_MS - time.duration_milliseconds(time.tick_since(start))
		if left <= 0 do break
		platform.pump(&probe.plat)
		probe_tick(probe)
		if platform.wait(&probe.plat, u32(left) + 1) do wakeups += 1
	}
	process_end, thread_end := cycle_counts()
	process_ms := f64(process_end - process_start) / per_ms
	thread_ms := f64(thread_end - thread_start) / per_ms
	expect(
		probe,
		total_presents(probe) == presents,
		"idle for %d ms: %d frames presented",
		IDLE_MS,
		total_presents(probe) - presents,
	)
	expect(
		probe,
		thread_ms < IDLE_THREAD_LIMIT_MS && wakeups == 0,
		"idle for %d ms: the UI thread used %.3f ms of CPU, %d wakeups, %d ticks",
		IDLE_MS,
		thread_ms,
		wakeups,
		probe.ticks - ticks,
	)
	expect(
		probe,
		process_ms < IDLE_PROCESS_LIMIT_MS,
		"idle for %d ms: the whole process, driver threads included, used %.2f ms of CPU (limit %.0f)",
		IDLE_MS,
		process_ms,
		IDLE_PROCESS_LIMIT_MS,
	)
}

check_wake :: proc(probe: ^Probe) {
	wake_target = &probe.plat
	thread := win.CreateThread(nil, 0, waker, rawptr(uintptr(150)), 0, nil)
	woke := platform.wait(&probe.plat, 2000)
	latency := (platform.now() - sync.atomic_load(&wake_posted_at)) * 1000
	win.WaitForSingleObject(thread, win.INFINITE)
	win.CloseHandle(thread)
	presents := total_presents(probe)
	platform.pump(&probe.plat)
	probe_tick(probe)
	expect(
		probe,
		woke && latency < WAKE_LATENCY_LIMIT_MS && total_presents(probe) == presents,
		"a wake from another thread ended an infinite wait in %.2f ms and drew nothing",
		latency,
	)
}
