#+build windows
package platform

import win "core:sys/windows"

import "../input"

caption_hit :: proc(height: i32, rects: []Hit_Rect, pt: [2]i32) -> Hit {
	#reverse for r in rects {
		low := r.rect.xy
		high := low + r.rect.zw
		if pt.x >= low.x && pt.y >= low.y && pt.x < high.x && pt.y < high.y do return r.hit
	}
	return .Caption if pt.y >= 0 && pt.y < height else .Client
}

caption_hit_code :: proc(height: i32, rects: []Hit_Rect, pt: [2]i32, border: i32, maximized: bool) -> win.LRESULT {
	if !maximized && pt.y >= 0 && pt.y < border do return win.HTTOP
	switch caption_hit(height, rects, pt) {
	case .Client:
		return win.HTCLIENT
	case .Caption:
		return win.HTCAPTION
	case .Minimize:
		return win.HTMINBUTTON
	case .Maximize:
		return win.HTMAXBUTTON
	case .Close:
		return win.HTCLOSE
	}
	return win.HTCLIENT
}

caption_client_top :: proc(window_top: i32, maximized: bool, border: i32) -> i32 {
	return window_top + border if maximized else window_top
}

scaled_outer_size :: proc(client: [2]i32, old_dpi, new_dpi: u32, frame: [3]i32) -> [2]i32 {
	scaled := [2]i32 {
		i32((i64(client.x) * i64(new_dpi) + i64(old_dpi) / 2) / i64(old_dpi)),
		i32((i64(client.y) * i64(new_dpi) + i64(old_dpi) / 2) / i64(old_dpi)),
	}
	return {scaled.x + frame[0] + frame[1], scaled.y + frame[2]}
}

@(private)
is_caption_button :: proc(code: win.WPARAM) -> bool {
	return code == win.HTMINBUTTON || code == win.HTMAXBUTTON || code == win.HTCLOSE
}

@(private)
caption_nccalcsize :: proc(w: ^Window, hwnd: win.HWND, wparam: win.WPARAM, lparam: win.LPARAM) -> win.LRESULT {
	if w.kind == .Panel do return 0
	rect: ^win.RECT
	if wparam != 0 {
		rect = &(^win.NCCALCSIZE_PARAMS)(rawptr(uintptr(lparam))).rgrc[0]
	} else {
		rect = (^win.RECT)(rawptr(uintptr(lparam)))
	}
	top := rect.top
	win.DefWindowProcW(hwnd, win.WM_NCCALCSIZE, wparam, lparam)
	maximized := bool(win.IsZoomed(hwnd))
	rect.top = caption_client_top(top, maximized, top_border(win.GetDpiForWindow(hwnd)))
	if maximized do rect^ = autohide_reveal(rect^, autohide_edges(hwnd))
	return 0
}

@(private)
Edges :: bit_set[Edge;u8]

@(private)
Edge :: enum u8 {
	Left   = win.ABE_LEFT,
	Top    = win.ABE_TOP,
	Right  = win.ABE_RIGHT,
	Bottom = win.ABE_BOTTOM,
}

@(private)
autohide_edges :: proc(hwnd: win.HWND) -> (edges: Edges) {
	bar := win.APPBARDATA {
		cbSize = size_of(win.APPBARDATA),
	}
	if win.SHAppBarMessage(win.ABM_GETSTATE, &bar) & win.ABS_AUTOHIDE == 0 do return
	monitor := win.MONITORINFO {
		cbSize = size_of(win.MONITORINFO),
	}
	if !win.GetMonitorInfoW(win.MonitorFromWindow(hwnd, .MONITOR_DEFAULTTONEAREST), &monitor) do return
	bar.rc = monitor.rcMonitor
	for edge in Edge {
		bar.uEdge = u32(edge)
		if win.SHAppBarMessage(ABM_GETAUTOHIDEBAREX, &bar) != 0 do edges += {edge}
	}
	return
}

@(private)
autohide_reveal :: proc(rect: win.RECT, edges: Edges) -> (r: win.RECT) {
	r = rect
	if .Left in edges do r.left += AUTOHIDE_REVEAL
	if .Top in edges do r.top += AUTOHIDE_REVEAL
	if .Right in edges do r.right -= AUTOHIDE_REVEAL
	if .Bottom in edges do r.bottom -= AUTOHIDE_REVEAL
	return
}

@(private)
caption_nchittest :: proc(w: ^Window, hwnd: win.HWND, wparam: win.WPARAM, lparam: win.LPARAM) -> win.LRESULT {
	if w.kind == .Panel do return win.HTCLIENT
	code := win.DefWindowProcW(hwnd, win.WM_NCHITTEST, wparam, lparam)
	if code != win.HTCLIENT do return code
	pt := win.POINT{win.GET_X_LPARAM(lparam), win.GET_Y_LPARAM(lparam)}
	win.ScreenToClient(hwnd, &pt)
	return caption_hit_code(
		w.caption_height,
		w.caption_rects[:],
		{pt.x, pt.y},
		top_border(win.GetDpiForWindow(hwnd)),
		bool(win.IsZoomed(hwnd)),
	)
}

@(private)
caption_mouse :: proc(
	w: ^Window,
	hwnd: win.HWND,
	msg: win.UINT,
	wparam: win.WPARAM,
	lparam: win.LPARAM,
) -> (
	result: win.LRESULT,
	handled: bool,
) {
	over_button := is_caption_button(wparam)
	if !over_button && wparam != win.HTCAPTION do return 0, false
	pt := win.POINT{win.GET_X_LPARAM(lparam), win.GET_Y_LPARAM(lparam)}
	win.ScreenToClient(hwnd, &pt)
	pos := [2]f32{f32(pt.x), f32(pt.y)}
	mods := mods_now()
	switch msg {
	case win.WM_NCMOUSEMOVE:
		event_push(w, input.Mouse_Move{pos = pos, mods = mods})
		track_leave(w, hwnd, .Nonclient)
	case win.WM_NCLBUTTONDOWN, win.WM_NCLBUTTONDBLCLK:
		if !over_button do return 0, false
		clicks := click_track(
			&w.clicks,
			.Left,
			{pt.x, pt.y},
			u32(GetMessageTime()),
			w.platform.look.double_click_ms,
			double_click_slop(w),
		)
		event_push(w, input.Mouse_Event{pos = pos, button = .Left, down = true, clicks = clicks, mods = mods})
	case win.WM_NCLBUTTONUP:
		event_push(w, input.Mouse_Event{pos = pos, button = .Left, down = false, clicks = w.clicks.count, mods = mods})
	case:
		return 0, false
	}
	if over_button do return 0, true
	return 0, false
}
