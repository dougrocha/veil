#+build windows
package platform

import "core:strings"
import win "core:sys/windows"

clipboard_text :: proc(p: ^Platform, allocator := context.temp_allocator) -> (text: string, ok: bool) {
	if !win.OpenClipboard(win.HWND(p.wake_hwnd)) do return "", false
	defer win.CloseClipboard()
	handle := win.GetClipboardData(win.CF_UNICODETEXT)
	if handle == nil do return "", false
	data := ([^]u16)(win.GlobalLock(win.HGLOBAL(handle)))
	if data == nil do return "", false
	defer win.GlobalUnlock(win.HGLOBAL(handle))
	units := int(win.GlobalSize(win.HGLOBAL(handle)) / size_of(u16))
	return text_from_clipboard(data[:units], allocator), true
}

clipboard_set_text :: proc(p: ^Platform, text: string) -> bool {
	units := text_to_clipboard(text, context.temp_allocator)
	handle := win.GlobalAlloc(win.GMEM_MOVEABLE, uint(len(units) * size_of(u16)))
	if handle == nil do return false
	data := ([^]u16)(win.GlobalLock(win.HGLOBAL(handle)))
	if data == nil {
		win.GlobalFree(handle)
		return false
	}
	copy(data[:len(units)], units)
	win.GlobalUnlock(win.HGLOBAL(handle))
	if !win.OpenClipboard(win.HWND(p.wake_hwnd)) {
		win.GlobalFree(handle)
		return false
	}
	defer win.CloseClipboard()
	win.EmptyClipboard()
	if win.SetClipboardData(win.CF_UNICODETEXT, win.HANDLE(handle)) == nil {
		win.GlobalFree(handle)
		return false
	}
	return true
}

text_from_clipboard :: proc(units: []u16, allocator := context.temp_allocator) -> string {
	n := 0
	for n < len(units) && units[n] != 0 do n += 1
	raw, _ := win.utf16_to_utf8(units[:n], context.temp_allocator)
	text, allocated := strings.replace_all(raw, "\r\n", "\n", allocator)
	return text if allocated else strings.clone(text, allocator)
}

text_to_clipboard :: proc(text: string, allocator := context.temp_allocator) -> []u16 {
	plain, _ := strings.replace_all(text, "\r\n", "\n", context.temp_allocator)
	crlf, _ := strings.replace_all(plain, "\n", "\r\n", context.temp_allocator)
	units := win.utf8_to_utf16(crlf, allocator)
	terminated := make([]u16, len(units) + 1, allocator)
	copy(terminated, units)
	return terminated
}
