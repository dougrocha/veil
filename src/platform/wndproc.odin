#+build windows
package platform

import win "core:sys/windows"

import "../input"

@(private)
window_proc :: proc "system" (hwnd: win.HWND, msg: win.UINT, wparam: win.WPARAM, lparam: win.LPARAM) -> win.LRESULT {
	if msg == win.WM_NCCREATE {
		create := (^win.CREATESTRUCTW)(rawptr(uintptr(lparam)))
		w := (^Window)(create.lpCreateParams)
		w.hwnd = rawptr(hwnd)
		win.SetWindowLongPtrW(hwnd, win.GWLP_USERDATA, win.LONG_PTR(uintptr(w)))
		return win.DefWindowProcW(hwnd, msg, wparam, lparam)
	}
	w := (^Window)(rawptr(uintptr(win.GetWindowLongPtrW(hwnd, win.GWLP_USERDATA))))
	if w == nil do return win.DefWindowProcW(hwnd, msg, wparam, lparam)
	context = w.platform.ctx
	return window_message(w, hwnd, msg, wparam, lparam)
}

@(private)
window_message :: proc(
	w: ^Window,
	hwnd: win.HWND,
	msg: win.UINT,
	wparam: win.WPARAM,
	lparam: win.LPARAM,
) -> win.LRESULT {
	switch msg {
	case win.WM_NCCALCSIZE:
		return caption_nccalcsize(w, hwnd, wparam, lparam)

	case win.WM_NCHITTEST:
		return caption_nchittest(w, hwnd, wparam, lparam)

	case win.WM_NCMOUSEMOVE, win.WM_NCLBUTTONDOWN, win.WM_NCLBUTTONUP, win.WM_NCLBUTTONDBLCLK:
		if result, handled := caption_mouse(w, hwnd, msg, wparam, lparam); handled do return result

	case win.WM_NCMOUSELEAVE:
		if w.tracking == .Nonclient {
			w.tracking = .None
			event_push(w, input.Mouse_Leave{})
		}
		return 0

	case win.WM_MOUSELEAVE:
		if w.tracking == .Client {
			w.tracking = .None
			w.hovering = false
			event_push(w, input.Mouse_Leave{})
		}
		return 0

	case win.WM_MOUSEMOVE:
		w.hovering = true
		track_leave(w, hwnd, .Client)
		pos := [2]f32{f32(win.GET_X_LPARAM(lparam)), f32(win.GET_Y_LPARAM(lparam))}
		event_push(w, input.Mouse_Move{pos = pos, mods = mods_from_wparam(wparam)})
		return 0

	case win.WM_LBUTTONDOWN, win.WM_LBUTTONDBLCLK:
		mouse_button(w, hwnd, .Left, true, wparam, lparam)
		return 0
	case win.WM_LBUTTONUP:
		mouse_button(w, hwnd, .Left, false, wparam, lparam)
		return 0
	case win.WM_RBUTTONDOWN, win.WM_RBUTTONDBLCLK:
		mouse_button(w, hwnd, .Right, true, wparam, lparam)
		return 0
	case win.WM_RBUTTONUP:
		mouse_button(w, hwnd, .Right, false, wparam, lparam)
		return 0
	case win.WM_MBUTTONDOWN, win.WM_MBUTTONDBLCLK:
		mouse_button(w, hwnd, .Middle, true, wparam, lparam)
		return 0
	case win.WM_MBUTTONUP:
		mouse_button(w, hwnd, .Middle, false, wparam, lparam)
		return 0
	case win.WM_XBUTTONDOWN, win.WM_XBUTTONDBLCLK, win.WM_XBUTTONUP:
		button: input.Mouse_Button = .X1 if win.GET_XBUTTON_WPARAM(wparam) == win.XBUTTON1 else .X2
		mouse_button(w, hwnd, button, msg != win.WM_XBUTTONUP, wparam, lparam)
		return 1

	case win.WM_CAPTURECHANGED:
		if w.buttons_down != {} && win.HWND(rawptr(uintptr(lparam))) != hwnd {
			w.buttons_down = {}
			event_push(w, input.Mouse_Leave{})
		}
		return 0

	case win.WM_MOUSEWHEEL:
		mouse_wheel(w, hwnd, false, wparam, lparam)
		return 0
	case win.WM_MOUSEHWHEEL:
		mouse_wheel(w, hwnd, true, wparam, lparam)
		return 0

	case win.WM_KEYDOWN, win.WM_SYSKEYDOWN, win.WM_KEYUP, win.WM_SYSKEYUP:
		key_message(w, msg == win.WM_KEYDOWN || msg == win.WM_SYSKEYDOWN, wparam, lparam)
		if msg == win.WM_SYSKEYDOWN || msg == win.WM_SYSKEYUP do return win.DefWindowProcW(hwnd, msg, wparam, lparam)
		return 0

	case win.WM_CHAR:
		char_message(w, u16(wparam))
		return 0
	case win.WM_SYSCHAR:
		if wparam == ' ' do return win.DefWindowProcW(hwnd, msg, wparam, lparam)
		return 0
	case win.WM_UNICHAR:
		if wparam == win.UNICODE_NOCHAR do return 1
		if wparam < 0x10000 {
			char_message(w, u16(wparam))
		} else {
			char_message(w, u16(0xD800 + ((wparam - 0x10000) >> 10)))
			char_message(w, u16(0xDC00 + ((wparam - 0x10000) & 0x3FF)))
		}
		return 0

	case win.WM_SYSCOMMAND:
		if wparam & 0xFFF0 == win.SC_KEYMENU && lparam == 0 do return 0

	case win.WM_IME_SETCONTEXT:
		return win.DefWindowProcW(hwnd, msg, wparam, lparam & ~win.LPARAM(ISC_SHOWUICOMPOSITIONWINDOW))
	case win.WM_IME_STARTCOMPOSITION:
		event_push(w, input.Ime_Event{phase = .Begin})
		ime_place(w, hwnd)
		return 0
	case win.WM_IME_COMPOSITION:
		ime_composition(w, hwnd, lparam)
		return 0
	case win.WM_IME_ENDCOMPOSITION:
		event_push(w, input.Ime_Event{phase = .End})
		return 0
	case win.WM_IME_CHAR:
		return 0

	case win.WM_SETCURSOR:
		if win.LOWORD(u32(lparam)) == win.HTCLIENT {
			win.SetCursor(w.platform.cursors[w.cursor])
			return 1
		}

	case win.WM_SIZE:
		w.client = {i32(win.LOWORD(u32(lparam))), i32(win.HIWORD(u32(lparam)))}
		w.minimized = wparam == win.SIZE_MINIMIZED
		w.maximized = wparam == win.SIZE_MAXIMIZED
		event_push(w, input.Resize_Event{size = w.client, maximized = w.maximized, minimized = w.minimized})
		window_tick(w)
		return 0

	case win.WM_PAINT:
		win.ValidateRect(hwnd, nil)
		w.damaged = true
		window_tick(w)
		return 0

	case win.WM_ERASEBKGND:
		return 1

	case win.WM_ENTERSIZEMOVE, win.WM_ENTERMENULOOP:
		w.modal = true
		win.SetTimer(hwnd, MODAL_TIMER, MODAL_TIMER_MS, nil)
		return 0
	case win.WM_EXITSIZEMOVE, win.WM_EXITMENULOOP:
		w.modal = false
		win.KillTimer(hwnd, MODAL_TIMER)
		return 0
	case win.WM_TIMER:
		if wparam == MODAL_TIMER {
			window_tick(w)
			return 0
		}

	case win.WM_GETMINMAXINFO:
		if w.min_size != {} {
			info := (^win.MINMAXINFO)(rawptr(uintptr(lparam)))
			style, ex := window_style_of(w)
			system_dpi := win.GetDpiForWindow(hwnd)
			min := window_outer_size(
				w.kind,
				style,
				ex,
				dp_to_px(w.min_size, w.dpi if w.dpi != 0 else system_dpi),
				system_dpi,
			)
			info.ptMinTrackSize = {min.x, min.y}
		}
		return 0

	case win.WM_GETDPISCALEDSIZE:
		size := (^win.SIZE)(rawptr(uintptr(lparam)))
		style, ex := window_style_of(w)
		new_dpi := u32(wparam)
		frame: [3]i32
		if w.kind == .Main {
			left, right, bottom := frame_insets(style, ex, new_dpi)
			frame = {left, right, bottom}
		}
		outer := scaled_outer_size(w.client, w.dpi, new_dpi, frame)
		size.cx = outer.x
		size.cy = outer.y
		return 1

	case win.WM_DPICHANGED:
		window_set_dpi(w, u32(win.LOWORD(u32(wparam))))
		event_push(w, input.Scale_Event{dpi = w.dpi, scale = w.scale})
		r := (^win.RECT)(rawptr(uintptr(lparam)))
		win.SetWindowPos(
			hwnd,
			nil,
			r.left,
			r.top,
			r.right - r.left,
			r.bottom - r.top,
			KEEP_ORDER,
		)
		return 0

	case win.WM_MOUSEACTIVATE:
		if w.background do return MA_NOACTIVATE

	case win.WM_ACTIVATE:
		active := win.LOWORD(u32(wparam)) != win.WA_INACTIVE
		if active != w.active {
			w.active = active
			event_push(w, input.Focus_Event{focused = active})
		}
		if w.background do return 0

	case win.WM_SETTINGCHANGE, win.WM_DWMCOLORIZATIONCOLORCHANGED, win.WM_SYSCOLORCHANGE, win.WM_THEMECHANGED:
		look_refresh(w.platform)

	case win.WM_CLOSE:
		event_push(w, input.Close_Event{})
		return 0
	}
	return win.DefWindowProcW(hwnd, msg, wparam, lparam)
}
