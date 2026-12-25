#+build windows
package gallery

import zt "veil:ztrace"
import win "core:sys/windows"

import "veil:draw"
import backend "veil:graphics/backend"
import "veil:input"
import "veil:platform"
import "veil:ui"

OFFSCREEN_GAP :: 200
OFFSCREEN_LIMIT :: 8192
FRAME_HOOK :: 1
ACQUIRE_TRIES :: 2

@(private = "file")
OUTSIDE :: [2]f32{-1, -1}

window_open :: proc(h: ^Host, title: string, size, min_size: [2]i32, background := false) -> bool {
	desc := platform.Window_Desc {
		title      = title,
		size       = size,
		min_size   = min_size,
		background = background,
		on_tick    = proc(user: rawptr) {host_tick((^Host)(user))},
		user       = h,
	}
	if background do desc.position = offscreen_corner()
	h.window = platform.window_create(&h.system, desc)
	if h.window == nil do return false
	zt.mark("window create")
	w := h.window
	win.SetWindowSubclass(win.HWND(w.hwnd), window_frame_proc, FRAME_HOOK, uint(uintptr(h)))
	h.client = w.client
	h.scale = w.scale
	h.surface = backend.surface_create_win32(&h.gpu, w.hinstance, w.hwnd) or_return
	swapchain := backend.SwapchainDesc {
		width        = u32(w.client.x),
		height       = u32(w.client.y),
		format       = TARGET_FORMAT,
		present_mode = .Fifo,
		direct       = true,
		readable     = background,
	}
	h.swapchain = backend.swapchain_create(&h.gpu, h.surface, swapchain) or_return
	zt.mark("surface+swapchain")
	platform.window_show(w, activate = !background)
	return true
}

window_close :: proc(h: ^Host) {
	if h.swapchain.handle != 0 do backend.swapchain_destroy(&h.gpu, &h.swapchain)
	if h.surface.handle != 0 do backend.surface_destroy(&h.gpu, h.surface)
	platform.window_destroy(h.window)
	h.window = nil
}

window_clipboard :: proc(h: ^Host) -> ui.Clipboard {
	return {
		data = &h.system,
		read = proc(data: rawptr, allocator := context.temp_allocator) -> string {
			text, _ := platform.clipboard_text((^platform.Platform)(data), allocator)
			return text
		},
		write = proc(data: rawptr, text: string) -> bool {
			return platform.clipboard_set_text((^platform.Platform)(data), text)
		},
	}
}

window_take_events :: proc(h: ^Host) {
	for event in h.window.events {
		#partial switch e in event {
		case input.Close_Event:
			h.quit = true
		case input.Focus_Event:
			h.active = e.focused
		case input.Scale_Event:
			h.scale = e.scale
		case input.Theme_Event:
			h.look = e.look
			h.gamma_monitor = nil
		}
	}
	h.client = h.window.client
}

window_apply :: proc(h: ^Host) {
	w := h.window
	rects := make([]platform.Hit_Rect, len(h.out.caption), context.temp_allocator)
	for region, i in h.out.caption {
		r := region.rect
		rects[i] = {{i32(r.x), i32(r.y), i32(r.w), i32(r.h)}, window_hit(region.region)}
	}
	platform.window_set_caption(w, 0, rects)
	platform.window_set_cursor(w, h.out.cursor)
	platform.window_set_dark(w, h.theme.dark)
	if monitor := platform.window_monitor(w); h.gamma_auto && monitor != h.gamma_monitor {
		h.gamma_monitor = monitor
		h.gamma = h.fonts.raster.gamma(h.fonts.raster.data, monitor)
	}
	if caret, has_caret := h.out.ime_rect.?; has_caret {
		platform.window_set_ime(w, [4]f32{caret.x, caret.y, caret.w, caret.h})
	} else {
		platform.window_set_ime(w, nil)
	}
}

window_act :: proc(h: ^Host) {
	action := h.action
	h.action = .Client
	switch action {
	case .Minimize:
		platform.window_minimize(h.window)
	case .Maximize:
		platform.window_toggle_maximize(h.window)
	case .Close:
		h.quit = true
	case .Client, .Caption:
	}
}

window_present :: proc(h: ^Host, copy_to := backend.Buffer(u8){}, content: Maybe(u64) = nil) -> bool {
	width, height := u32(h.client.x), u32(h.client.y)
	for _ in 0 ..< ACQUIRE_TRIES {
		cmd := backend.frame_begin(&h.gpu, &h.swapchain, width, height) or_continue
		backbuffer := backend.frame_backbuffer(&h.swapchain)
		result := draw.render(&h.renderer, cmd, backbuffer, &h.list, h.theme.colors.window, h.gamma, content)
		if copy_to != {} {
			backend.image_barrier(cmd, backbuffer, .Transfer_Src, backend.ImageAspectFlags{.Color})
			backend.copy_image_to_buffer(cmd, backbuffer, copy_to, width, height)
			backend.cmd_barrier_transfer_write_to_host_read(cmd, copy_to)
		}
		platform.window_present(h.window, backend.frame_end_direct, &h.gpu, &h.swapchain, cmd) or_continue
		h.hash = result.hash
		return true
	}
	h.hash = 0
	h.dirty = true
	return false
}

offscreen_corner :: proc() -> [2]i32 {
	right := win.GetSystemMetrics(win.SM_XVIRTUALSCREEN) + win.GetSystemMetrics(win.SM_CXVIRTUALSCREEN)
	return {right + OFFSCREEN_GAP, win.GetSystemMetrics(win.SM_YVIRTUALSCREEN)}
}

window_frame_proc :: proc "system" (
	hwnd: win.HWND,
	msg: win.UINT,
	wparam: win.WPARAM,
	lparam: win.LPARAM,
	id: win.UINT_PTR,
	data: win.DWORD_PTR,
) -> win.LRESULT {
	h := (^Host)(rawptr(uintptr(data)))
	switch msg {
	case win.WM_NCLBUTTONDOWN, win.WM_NCRBUTTONDOWN, win.WM_NCMBUTTONDOWN:
		context = h.system.ctx
		if !is_caption_button(wparam) do window_frame_pressed(h)
	case win.WM_GETMINMAXINFO:
		result := win.DefSubclassProc(hwnd, msg, wparam, lparam)
		limits := (^win.MINMAXINFO)(rawptr(uintptr(lparam)))
		if h.window.background do limits.ptMaxTrackSize = {OFFSCREEN_LIMIT, OFFSCREEN_LIMIT}
		return result
	}
	return win.DefSubclassProc(hwnd, msg, wparam, lparam)
}

window_frame_pressed :: proc(h: ^Host) {
	if len(h.c.overlays) == 0 do return
	press := input.Mouse_Event {
		pos    = OUTSIDE,
		button = .Left,
		down   = true,
		clicks = 1,
	}
	append(&h.window.events, press, input.Mouse_Leave{})
	host_tick(h)
}

@(private = "file")
is_caption_button :: proc(code: win.WPARAM) -> bool {
	return code == win.HTMINBUTTON || code == win.HTMAXBUTTON || code == win.HTCLOSE
}

@(private = "file")
window_hit :: proc(region: ui.Region) -> platform.Hit {
	switch region {
	case .None, .Client:
		return .Client
	case .Caption:
		return .Caption
	case .Minimize:
		return .Minimize
	case .Maximize:
		return .Maximize
	case .Close:
		return .Close
	}
	return .Client
}
