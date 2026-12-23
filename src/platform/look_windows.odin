#+build windows
package platform

import win "core:sys/windows"

DEFAULT_ACCENT :: [4]u8{0x00, 0x78, 0xD4, 0xFF}

look_read :: proc() -> (l: System_Look) {
	light, ok := registry_dword(
		win.L("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize"),
		win.L("AppsUseLightTheme"),
	)
	l.dark = ok && light == 0

	l.accent = DEFAULT_ACCENT
	abgr, has_accent := registry_dword(win.L("Software\\Microsoft\\Windows\\DWM"), win.L("AccentColor"))
	if has_accent do l.accent = accent_from_abgr(abgr)

	animate := win.BOOL(true)
	win.SystemParametersInfoW(win.SPI_GETCLIENTAREAANIMATION, 0, &animate, 0)
	l.reduce_motion = !bool(animate)

	smoothing: win.BOOL
	smoothing_type: u32
	win.SystemParametersInfoW(win.SPI_GETFONTSMOOTHING, 0, &smoothing, 0)
	win.SystemParametersInfoW(win.SPI_GETFONTSMOOTHINGTYPE, 0, &smoothing_type, 0)
	l.cleartype = bool(smoothing) && smoothing_type == win.FE_FONTSMOOTHINGCLEARTYPE

	l.caret_blink_ms = GetCaretBlinkTime()
	l.double_click_ms = GetDoubleClickTime()
	return
}

accent_from_abgr :: proc(abgr: u32) -> [4]u8 {
	return {u8(abgr), u8(abgr >> 8), u8(abgr >> 16), 0xFF}
}

@(private)
registry_dword :: proc(key, value: win.wstring) -> (data: u32, ok: bool) {
	size := u32(size_of(u32))
	status := win.RegGetValueW(win.HKEY_CURRENT_USER, key, value, win.RRF_RT_REG_DWORD, nil, &data, &size)
	return data, status == 0
}
