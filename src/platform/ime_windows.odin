#+build windows
package platform

import "core:math"
import win "core:sys/windows"

import "../input"

window_set_ime :: proc(w: ^Window, caret: Maybe([4]f32)) {
	hwnd := win.HWND(w.hwnd)
	rect, has_caret := caret.?
	if !has_caret {
		if w.ime_attached {
			if himc := ImmGetContext(hwnd); himc != nil {
				ImmNotifyIME(himc, NI_COMPOSITIONSTR, CPS_CANCEL, 0)
				ImmReleaseContext(hwnd, himc)
			}
			ImmAssociateContextEx(hwnd, nil, 0)
		}
		w.ime_attached = false
		return
	}
	if !w.ime_attached do ImmAssociateContextEx(hwnd, nil, IACE_DEFAULT)
	w.ime_attached = true
	w.ime_caret = rect
	ime_place(w, hwnd)
}

window_ime_attached :: proc(w: ^Window) -> (attached: bool, candidate: [4]i32) {
	hwnd := win.HWND(w.hwnd)
	himc := ImmGetContext(hwnd)
	if himc == nil do return false, {}
	defer ImmReleaseContext(hwnd, himc)
	form: CANDIDATEFORM
	if ImmGetCandidateWindow(himc, 0, &form) {
		r := form.rcArea
		candidate = {r.left, r.top, r.right - r.left, r.bottom - r.top}
	}
	return true, candidate
}

@(private)
ime_place :: proc(w: ^Window, hwnd: win.HWND) {
	himc := ImmGetContext(hwnd)
	if himc == nil do return
	defer ImmReleaseContext(hwnd, himc)
	c := w.ime_caret
	area := win.RECT {
		i32(math.floor(c.x)),
		i32(math.floor(c.y)),
		i32(math.ceil(c.x + c.z)),
		i32(math.ceil(c.y + c.w)),
	}
	composition := COMPOSITIONFORM {
		dwStyle      = CFS_POINT,
		ptCurrentPos = {area.left, area.top},
	}
	ImmSetCompositionWindow(himc, &composition)
	candidate := CANDIDATEFORM {
		dwIndex      = 0,
		dwStyle      = CFS_EXCLUDE,
		ptCurrentPos = {area.left, area.bottom},
		rcArea       = area,
	}
	ImmSetCandidateWindow(himc, &candidate)
}

@(private)
ime_composition :: proc(w: ^Window, hwnd: win.HWND, lparam: win.LPARAM) {
	himc := ImmGetContext(hwnd)
	if himc == nil do return
	defer ImmReleaseContext(hwnd, himc)
	flags := u32(lparam)
	if flags & GCS_RESULTSTR != 0 {
		units := ime_string(himc, GCS_RESULTSTR)
		text, _ := win.utf16_to_utf8(units, context.temp_allocator)
		text_push(w, text)
	}
	if flags & GCS_COMPSTR != 0 {
		units := ime_string(himc, GCS_COMPSTR)
		text, _ := win.utf16_to_utf8(units, context.temp_allocator)
		cursor := len(text)
		if flags & GCS_CURSORPOS != 0 {
			cursor = utf16_cursor_to_utf8(units, int(ImmGetCompositionStringW(himc, GCS_CURSORPOS, nil, 0)))
		}
		target := ime_target(ime_attributes(himc), units)
		event_push(w, input.Ime_Event{phase = .Update, text = event_text(w, text), cursor = cursor, target = target})
	}
	ime_place(w, hwnd)
}

ime_target :: proc(attributes: []u8, units: []u16) -> [2]int {
	is_target :: proc(attribute: u8) -> bool {
		return attribute == ATTR_TARGET_CONVERTED || attribute == ATTR_TARGET_NOTCONVERTED
	}
	first := 0
	for first < len(attributes) && !is_target(attributes[first]) do first += 1
	last := first
	for last < len(attributes) && is_target(attributes[last]) do last += 1
	if first == last do return {}
	return {utf16_cursor_to_utf8(units, first), utf16_cursor_to_utf8(units, last)}
}

@(private)
ime_attributes :: proc(himc: HIMC) -> []u8 {
	bytes := ImmGetCompositionStringW(himc, GCS_COMPATTR, nil, 0)
	if bytes <= 0 do return nil
	attributes := make([]u8, int(bytes), context.temp_allocator)
	ImmGetCompositionStringW(himc, GCS_COMPATTR, raw_data(attributes), u32(bytes))
	return attributes
}

@(private)
ime_string :: proc(himc: HIMC, index: u32) -> []u16 {
	bytes := ImmGetCompositionStringW(himc, index, nil, 0)
	if bytes <= 0 do return nil
	units := make([]u16, int(bytes) / 2, context.temp_allocator)
	ImmGetCompositionStringW(himc, index, raw_data(units), u32(bytes))
	return units
}
