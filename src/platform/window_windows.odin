#+build windows
package platform

import "core:math"
import "core:mem/virtual"
import "core:strings"
import win "core:sys/windows"

import "../input"

Window_Kind :: enum u8 {
	Main,
	Panel,
}

Window_Desc :: struct {
	title:      string,
	kind:       Window_Kind,
	size:       [2]i32,
	min_size:   [2]i32,
	position:   Maybe([2]i32),
	icon:       u16,
	background: bool,
	on_tick:    proc(user: rawptr),
	user:       rawptr,
}

Hit :: enum u8 {
	Client,
	Caption,
	Minimize,
	Maximize,
	Close,
}

Hit_Rect :: struct {
	rect: [4]i32,
	hit:  Hit,
}

Placement :: struct {
	bounds:    [4]i32,
	maximized: bool,
}

Window :: struct {
	hwnd:           rawptr,
	hinstance:      rawptr,
	dpi:            u32,
	scale:          f32,
	client:         [2]i32,
	visible:        bool,
	active:         bool,
	minimized:      bool,
	maximized:      bool,
	damaged:        bool,
	cloaked:        bool,
	modal:          bool,
	events:         [dynamic]input.Event,
	platform:       ^Platform,
	kind:           Window_Kind,
	background:     bool,
	min_size:       [2]i32,
	on_tick:        proc(user: rawptr),
	user:           rawptr,
	caption_height: i32,
	caption_rects:  [dynamic]Hit_Rect,
	cursor:         input.Cursor,
	hovering:       bool,
	tracking:       Tracking,
	buttons_down:   bit_set[input.Mouse_Button],
	high_surrogate: u16,
	ime_attached:   bool,
	icons:          [2]rawptr,
	show_maximized: bool,
	ime_caret:      [4]f32,
	clicks:         Click_Tracker,
	text_arena:     virtual.Arena,
}

@(private)
Tracking :: enum u8 {
	None,
	Client,
	Nonclient,
}

@(private)
KEEP_ORDER :: win.SWP_NOZORDER | win.SWP_NOACTIVATE | win.SWP_NOOWNERZORDER

@(private)
MODAL_TIMER :: 0x7EA1
@(private)
MODAL_TIMER_MS :: 10

window_create :: proc(p: ^Platform, desc: Window_Desc) -> ^Window {
	w := new(Window)
	w.platform = p
	w.hinstance = p.hinstance
	w.kind = desc.kind
	w.background = desc.background
	w.min_size = desc.min_size
	w.on_tick = desc.on_tick
	w.user = desc.user
	w.events = make([dynamic]input.Event, 0, 64)
	w.caption_rects = make([dynamic]Hit_Rect, 0, 16)
	w.ime_attached = true
	if virtual.arena_init_growing(&w.text_arena) != nil {
		window_free(w)
		return nil
	}

	style, ex := window_styles(desc.kind, desc.background)
	origin, has_origin := desc.position.?
	anchor := origin if has_origin else {0, 0}
	monitor := win.MonitorFromPoint(
		{anchor.x, anchor.y},
		.MONITOR_DEFAULTTONEAREST if has_origin else .MONITOR_DEFAULTTOPRIMARY,
	)
	dpi_x, dpi_y: u32 = 96, 96
	win.GetDpiForMonitor(monitor, .MDT_EFFECTIVE_DPI, &dpi_x, &dpi_y)
	outer := window_outer_size(desc.kind, style, ex, dp_to_px(desc.size, dpi_x), dpi_x)

	x, y := i32(win.CW_USEDEFAULT), i32(win.CW_USEDEFAULT)
	if has_origin do x, y = origin.x, origin.y
	title := win.utf8_to_wstring(desc.title, context.temp_allocator)
	hwnd := win.CreateWindowExW(
		ex,
		win.L(WINDOW_CLASS),
		title,
		style,
		x,
		y,
		outer.x,
		outer.y,
		nil,
		nil,
		win.HINSTANCE(p.hinstance),
		w,
	)
	if hwnd == nil {
		window_free(w)
		return nil
	}
	w.hwnd = rawptr(hwnd)
	append(&p.windows, w)

	window_cloak(w, true)
	if desc.kind == .Panel {
		corner: u32 = DWMWCP_ROUND
		win.DwmSetWindowAttribute(
			hwnd,
			u32(win.DWMWINDOWATTRIBUTE.DWMWA_WINDOW_CORNER_PREFERENCE),
			&corner,
			size_of(corner),
		)
		margins := win.MARGINS{1, 1, 1, 1}
		win.DwmExtendFrameIntoClientArea(hwnd, &margins)
	}
	win.SetWindowPos(
		hwnd,
		nil,
		0,
		0,
		0,
		0,
		win.SWP_FRAMECHANGED | win.SWP_NOMOVE | win.SWP_NOSIZE | KEEP_ORDER,
	)

	window_set_dpi(w, win.GetDpiForWindow(hwnd))
	if w.dpi != dpi_x {
		outer = window_outer_size(desc.kind, style, ex, dp_to_px(desc.size, w.dpi), w.dpi)
		win.SetWindowPos(hwnd, nil, 0, 0, outer.x, outer.y, win.SWP_NOMOVE | win.SWP_NOZORDER | win.SWP_NOACTIVATE)
	}
	window_read_client(w)
	if desc.icon != 0 do window_load_icon(w, desc.icon)
	return w
}

window_destroy :: proc(w: ^Window) {
	p := w.platform
	for other, i in p.windows {
		if other == w {
			ordered_remove(&p.windows, i)
			break
		}
	}
	if w.hwnd != nil {
		hwnd := win.HWND(w.hwnd)
		win.SetWindowLongPtrW(hwnd, win.GWLP_USERDATA, 0)
		win.DestroyWindow(hwnd)
	}
	for icon in w.icons do if icon != nil do win.DestroyIcon(win.HICON(icon))
	window_free(w)
}

window_show :: proc(w: ^Window, activate: bool) {
	hwnd := win.HWND(w.hwnd)
	if activate && !w.background {
		command := win.SW_SHOW
		if w.show_maximized do command = win.SW_SHOWMAXIMIZED
		if win.IsIconic(hwnd) do command = win.SW_RESTORE
		win.ShowWindow(hwnd, command)
		win.SetForegroundWindow(hwnd)
		w.show_maximized = false
	} else {
		win.SetWindowPos(
			hwnd,
			nil,
			0,
			0,
			0,
			0,
			win.SWP_SHOWWINDOW | win.SWP_NOMOVE | win.SWP_NOSIZE | KEEP_ORDER,
		)
	}
	w.visible = window_is_shown(w)
	w.damaged = true
}

window_presented :: proc(w: ^Window) {
	if w.cloaked do window_cloak(w, false)
}

window_hide :: proc(w: ^Window) {
	win.ShowWindow(win.HWND(w.hwnd), win.SW_HIDE)
	w.visible = false
	window_cloak(w, true)
}

window_is_shown :: proc(w: ^Window) -> bool {
	style, _ := window_style_of(w)
	return style & win.WS_VISIBLE != 0
}

window_is_cloaked :: proc(w: ^Window) -> bool {
	cloaked: u32
	win.DwmGetWindowAttribute(win.HWND(w.hwnd), u32(win.DWMWINDOWATTRIBUTE.DWMWA_CLOAKED), &cloaked, size_of(cloaked))
	return cloaked != 0
}

window_set_bounds :: proc(w: ^Window, x, y, width, height: i32) {
	win.SetWindowPos(
		win.HWND(w.hwnd),
		nil,
		x,
		y,
		width,
		height,
		KEEP_ORDER,
	)
}

window_bounds :: proc(w: ^Window) -> [4]i32 {
	r: win.RECT
	win.GetWindowRect(win.HWND(w.hwnd), &r)
	return {r.left, r.top, r.right - r.left, r.bottom - r.top}
}

window_placement :: proc(w: ^Window) -> Placement {
	pl := win.WINDOWPLACEMENT {
		length = size_of(win.WINDOWPLACEMENT),
	}
	win.GetWindowPlacement(win.HWND(w.hwnd), &pl)
	r := pl.rcNormalPosition
	returns_maximized := pl.showCmd == u32(win.SW_SHOWMINIMIZED) && pl.flags & WPF_RESTORETOMAXIMIZED != 0
	return {
		bounds = {r.left, r.top, r.right - r.left, r.bottom - r.top},
		maximized = pl.showCmd == u32(win.SW_SHOWMAXIMIZED) || returns_maximized,
	}
}

window_set_placement :: proc(w: ^Window, placement: Placement) {
	b := placement.bounds
	if w.background {
		window_set_bounds(w, b.x, b.y, b.z, b.w)
		return
	}
	pl := win.WINDOWPLACEMENT {
		length           = size_of(win.WINDOWPLACEMENT),
		rcNormalPosition = {b.x, b.y, b.x + b.z, b.y + b.w},
	}
	switch {
	case !w.visible:
		pl.showCmd = u32(win.SW_HIDE)
	case placement.maximized:
		pl.showCmd = u32(win.SW_SHOWMAXIMIZED)
	case:
		pl.showCmd = u32(win.SW_SHOWNOACTIVATE)
	}
	win.SetWindowPlacement(win.HWND(w.hwnd), &pl)
	w.show_maximized = placement.maximized && !w.visible
}

window_minimize :: proc(w: ^Window) {
	if w.background do return
	win.ShowWindow(win.HWND(w.hwnd), win.SW_MINIMIZE)
}

window_toggle_maximize :: proc(w: ^Window) {
	if w.background do return
	hwnd := win.HWND(w.hwnd)
	win.ShowWindow(hwnd, win.SW_RESTORE if win.IsZoomed(hwnd) else win.SW_MAXIMIZE)
}

window_set_dark :: proc(w: ^Window, dark: bool) {
	value := win.BOOL(dark)
	win.DwmSetWindowAttribute(
		win.HWND(w.hwnd),
		u32(win.DWMWINDOWATTRIBUTE.DWMWA_USE_IMMERSIVE_DARK_MODE),
		&value,
		size_of(value),
	)
}

window_set_title :: proc(w: ^Window, title: string) {
	win.SetWindowTextW(win.HWND(w.hwnd), win.utf8_to_wstring(title, context.temp_allocator))
}

window_set_cursor :: proc(w: ^Window, cursor: input.Cursor) {
	if w.cursor == cursor do return
	w.cursor = cursor
	if w.hovering && !w.background do win.SetCursor(w.platform.cursors[cursor])
}

window_set_caption :: proc(w: ^Window, height: i32, rects: []Hit_Rect) {
	w.caption_height = height
	clear(&w.caption_rects)
	append(&w.caption_rects, ..rects)
}

window_monitor :: proc(w: ^Window) -> rawptr {
	return rawptr(win.MonitorFromWindow(win.HWND(w.hwnd), .MONITOR_DEFAULTTONEAREST))
}

window_work_area :: proc(w: ^Window) -> [4]i32 {
	info := win.MONITORINFO {
		cbSize = size_of(win.MONITORINFO),
	}
	win.GetMonitorInfoW(win.HMONITOR(window_monitor(w)), &info)
	r := info.rcWork
	return {r.left, r.top, r.right - r.left, r.bottom - r.top}
}

window_wants_frame :: proc(w: ^Window) -> bool {
	return w.visible && !w.minimized && (len(w.events) > 0 || w.damaged)
}

window_clear_events :: proc(w: ^Window) {
	clear(&w.events)
	virtual.arena_free_all(&w.text_arena)
	w.damaged = false
}

dp_to_px :: proc(dp: [2]i32, dpi: u32) -> [2]i32 {
	return {
		i32(math.round(f32(dp.x) * f32(dpi) / 96)),
		i32(math.round(f32(dp.y) * f32(dpi) / 96)),
	}
}

@(private)
window_free :: proc(w: ^Window) {
	delete(w.events)
	delete(w.caption_rects)
	virtual.arena_destroy(&w.text_arena)
	free(w)
}

@(private)
window_cloak :: proc(w: ^Window, cloak: bool) {
	value := win.BOOL(cloak)
	status := win.DwmSetWindowAttribute(
		win.HWND(w.hwnd),
		u32(win.DWMWINDOWATTRIBUTE.DWMWA_CLOAK),
		&value,
		size_of(value),
	)
	w.cloaked = cloak && status == 0
}

@(private)
window_styles :: proc(kind: Window_Kind, background: bool) -> (style, ex: u32) {
	switch kind {
	case .Main:
		style = win.WS_OVERLAPPEDWINDOW
	case .Panel:
		style = win.WS_POPUP | win.WS_THICKFRAME
		ex = win.WS_EX_TOOLWINDOW | win.WS_EX_TOPMOST
	}
	if background do ex |= win.WS_EX_NOACTIVATE | win.WS_EX_TOOLWINDOW
	return
}

@(private)
frame_insets :: proc(style, ex: u32, dpi: u32) -> (left, right, bottom: i32) {
	r: win.RECT
	win.AdjustWindowRectExForDpi(&r, style, false, ex, dpi)
	return -r.left, r.right, r.bottom
}

@(private)
top_border :: proc(dpi: u32) -> i32 {
	return win.GetSystemMetricsForDpi(win.SM_CYSIZEFRAME, dpi) + win.GetSystemMetricsForDpi(win.SM_CXPADDEDBORDER, dpi)
}

@(private)
window_outer_size :: proc(kind: Window_Kind, style, ex: u32, client: [2]i32, dpi: u32) -> [2]i32 {
	if kind == .Panel do return client
	left, right, bottom := frame_insets(style, ex, dpi)
	return {client.x + left + right, client.y + bottom}
}

@(private)
window_style_of :: proc(w: ^Window) -> (style, ex: u32) {
	hwnd := win.HWND(w.hwnd)
	return u32(win.GetWindowLongW(hwnd, win.GWL_STYLE)), u32(win.GetWindowLongW(hwnd, win.GWL_EXSTYLE))
}

@(private)
window_set_dpi :: proc(w: ^Window, dpi: u32) {
	w.dpi = dpi if dpi != 0 else 96
	w.scale = f32(w.dpi) / 96
}

@(private)
window_read_client :: proc(w: ^Window) {
	r: win.RECT
	win.GetClientRect(win.HWND(w.hwnd), &r)
	w.client = {r.right - r.left, r.bottom - r.top}
}

@(private)
window_load_icon :: proc(w: ^Window, icon: u16) {
	hwnd := win.HWND(w.hwnd)
	instance := win.HINSTANCE(w.hinstance)
	sizes := [2]i32{win.SM_CXICON, win.SM_CXSMICON}
	kinds := [2]uintptr{ICON_BIG, ICON_SMALL}
	for metric, i in sizes {
		edge := win.GetSystemMetricsForDpi(metric, w.dpi)
		handle := win.LoadImageW(
			instance,
			cast(win.wstring)win.MAKEINTRESOURCEW(icon),
			win.IMAGE_ICON,
			edge,
			edge,
			win.LR_DEFAULTCOLOR,
		)
		if handle == nil do continue
		w.icons[i] = rawptr(handle)
		win.SendMessageW(hwnd, win.WM_SETICON, win.WPARAM(kinds[i]), win.LPARAM(uintptr(handle)))
	}
}

@(private)
event_push :: proc(w: ^Window, event: input.Event) {
	if n := len(w.events); n > 0 {
		#partial switch e in event {
		case input.Mouse_Move:
			if _, is_move := w.events[n - 1].(input.Mouse_Move); is_move {
				w.events[n - 1] = event
				return
			}
		case input.Resize_Event:
			if _, is_resize := w.events[n - 1].(input.Resize_Event); is_resize {
				w.events[n - 1] = event
				return
			}
		}
	}
	append(&w.events, event)
}

@(private)
event_text :: proc(w: ^Window, text: string) -> string {
	return strings.clone(text, virtual.arena_allocator(&w.text_arena))
}
