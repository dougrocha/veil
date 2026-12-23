#+build windows
package platform

import "base:runtime"
import "core:time"
import win "core:sys/windows"

import "../input"

WM_WAKE :: win.WM_APP + 0x3F00

System_Look :: input.Look

Platform :: struct {
	hinstance: rawptr,
	wake_hwnd: rawptr,
	ctx:       runtime.Context,
	windows:   [dynamic]^Window,
	look:      System_Look,
	cursors:   [input.Cursor]win.HCURSOR,
	pumping:   bool,
	in_tick:   bool,
	wakes:     int,
}

@(private)
WAKE_CLASS :: "veil_platform_wake"
@(private)
WINDOW_CLASS :: "veil_platform_window"

init :: proc(p: ^Platform) -> bool {
	win.SetProcessDpiAwarenessContext(win.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)
	p.ctx = context
	p.hinstance = rawptr(win.GetModuleHandleW(nil))
	instance := win.HINSTANCE(p.hinstance)

	wake_class := win.WNDCLASSEXW {
		cbSize        = size_of(win.WNDCLASSEXW),
		lpfnWndProc   = wake_proc,
		hInstance     = instance,
		lpszClassName = win.L(WAKE_CLASS),
	}
	window_class := win.WNDCLASSEXW {
		cbSize        = size_of(win.WNDCLASSEXW),
		lpfnWndProc   = window_proc,
		hInstance     = instance,
		lpszClassName = win.L(WINDOW_CLASS),
	}
	if win.RegisterClassExW(&wake_class) == 0 do return false
	if win.RegisterClassExW(&window_class) == 0 {
		win.UnregisterClassW(win.L(WAKE_CLASS), instance)
		return false
	}

	p.wake_hwnd = rawptr(
		win.CreateWindowExW(0, win.L(WAKE_CLASS), nil, 0, 0, 0, 0, 0, win.HWND_MESSAGE, nil, instance, p),
	)
	if p.wake_hwnd == nil {
		shutdown(p)
		return false
	}

	cursor_ids := [input.Cursor]cstring {
		.Arrow       = win.IDC_ARROW,
		.IBeam       = win.IDC_IBEAM,
		.Hand        = win.IDC_HAND,
		.Resize_EW   = win.IDC_SIZEWE,
		.Resize_NS   = win.IDC_SIZENS,
		.Resize_NWSE = win.IDC_SIZENWSE,
		.Resize_NESW = win.IDC_SIZENESW,
		.Move        = win.IDC_SIZEALL,
		.Wait        = win.IDC_WAIT,
		.Progress    = win.IDC_APPSTARTING,
		.Not_Allowed = win.IDC_NO,
		.Crosshair   = win.IDC_CROSS,
		.Hidden      = nil,
	}
	for id, cursor in cursor_ids {
		if id != nil do p.cursors[cursor] = win.LoadCursorW(nil, win.wstring(rawptr(id)))
	}
	p.look = look_read()
	return true
}

shutdown :: proc(p: ^Platform) {
	for len(p.windows) > 0 do window_destroy(p.windows[len(p.windows) - 1])
	delete(p.windows)
	if p.wake_hwnd != nil do win.DestroyWindow(win.HWND(p.wake_hwnd))
	p.wake_hwnd = nil
	instance := win.HINSTANCE(p.hinstance)
	win.UnregisterClassW(win.L(WINDOW_CLASS), instance)
	win.UnregisterClassW(win.L(WAKE_CLASS), instance)
}

pump :: proc(p: ^Platform) -> (quit: bool) {
	p.pumping = true
	defer p.pumping = false
	msg: win.MSG
	for win.PeekMessageW(&msg, nil, 0, 0, win.PM_REMOVE) {
		if msg.message == win.WM_QUIT {
			quit = true
			continue
		}
		win.TranslateMessage(&msg)
		win.DispatchMessageW(&msg)
	}
	return
}

wait :: proc(p: ^Platform, ms: u32) -> (woke: bool) {
	return MsgWaitForMultipleObjectsEx(0, nil, ms, win.QS_ALLINPUT, MWMO_INPUTAVAILABLE) != WAIT_TIMEOUT
}

wake :: proc "contextless" (p: ^Platform) {
	win.PostMessageW(win.HWND(p.wake_hwnd), WM_WAKE, 0, 0)
}

now :: proc "contextless" () -> f64 {
	return time.duration_seconds(time.tick_diff(time.Tick{}, time.tick_now()))
}

look :: proc(p: ^Platform) -> System_Look {
	return p.look
}

@(private)
look_refresh :: proc(p: ^Platform) {
	fresh := look_read()
	if fresh == p.look do return
	p.look = fresh
	for w in p.windows do event_push(w, input.Theme_Event{look = fresh})
}

@(private)
window_tick :: proc(w: ^Window) {
	p := w.platform
	if w.on_tick == nil || p.in_tick do return
	if !p.pumping && !w.modal do return
	p.in_tick = true
	defer p.in_tick = false
	w.on_tick(w.user)
}

@(private)
wake_proc :: proc "system" (hwnd: win.HWND, msg: win.UINT, wparam: win.WPARAM, lparam: win.LPARAM) -> win.LRESULT {
	switch msg {
	case win.WM_NCCREATE:
		create := (^win.CREATESTRUCTW)(rawptr(uintptr(lparam)))
		win.SetWindowLongPtrW(hwnd, win.GWLP_USERDATA, win.LONG_PTR(uintptr(create.lpCreateParams)))
	case WM_WAKE:
		p := (^Platform)(rawptr(uintptr(win.GetWindowLongPtrW(hwnd, win.GWLP_USERDATA))))
		if p == nil do return 0
		context = p.ctx
		p.wakes += 1
		for w in p.windows {
			if w.modal {
				window_tick(w)
				break
			}
		}
		return 0
	}
	return win.DefWindowProcW(hwnd, msg, wparam, lparam)
}
