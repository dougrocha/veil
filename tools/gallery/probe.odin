#+build windows
package gallery

import "core:fmt"
import win "core:sys/windows"

import "veil:platform"
import "veil:ui"
import "veil:uitest"

foreign import comctl32 "system:Comctl32.lib"

@(default_calling_convention = "system")
foreign comctl32 {
	RemoveWindowSubclass :: proc(hwnd: win.HWND, subclass: win.SUBCLASSPROC, id: win.UINT_PTR) -> win.BOOL ---
}

PROBE_HOOK :: 2
PROBE_IDLE_SECONDS :: 10.0
PROBE_SETTLE_SECONDS :: 0.6

@(private = "file")
Probe :: struct {
	h:          ^Host,
	failures:   int,
	os_presses: int,
}

@(private = "file")
probe: Probe

probe_window :: proc() -> int {
	h := new(Host)
	context.logger = validation_logger()
	if !platform.init(&h.system) do return 2
	if !host_init(h, "veil gallery probe", .Lcd, shell_view) do return 2
	h.look = HARNESS_LOOK
	h.look.dark = true
	shell_prepare(h)
	h.gamma_auto = true
	probe.h = h
	if !window_open(h, "veil gallery probe", SHELL_SIZE, SHELL_MIN_SIZE, background = true) do return 2
	shell_open_page("Core")
	expect(h.gpu.debug_messenger != 0, "the validation layer is active")
	swallow_frame_presses(h)
	settle(h)

	check_quiet("open")
	check_look("probe-dark")
	check_hit_tests()
	check_drag_area_dismisses()
	check_drag_area_leaves_the_rest_alone()
	check_shell()
	check_resize()
	check_idle()
	check_quiet("the end")

	host_destroy(h)
	expect(validation.count == 0, "validation is clean after teardown (%d messages)", validation.count)
	fmt.printfln("%s %d checks failed", "FAIL" if probe.failures > 0 else "PASS", probe.failures)
	return 0 if probe.failures == 0 else 1
}

@(private = "file")
expect :: proc(ok: bool, message: string, args: ..any) {
	if !ok do probe.failures += 1
	fmt.printfln("%s %s", "PASS" if ok else "FAIL", fmt.tprintf(message, ..args))
}

@(private = "file")
settle :: proc(h: ^Host) {
	host_run(h, host_now(h) + PROBE_SETTLE_SECONDS)
}

@(private = "file")
swallow_frame_presses :: proc(h: ^Host) {
	hwnd := win.HWND(h.window.hwnd)
	swallow :: proc "system" (
		hwnd: win.HWND,
		msg: win.UINT,
		wparam: win.WPARAM,
		lparam: win.LPARAM,
		id: win.UINT_PTR,
		data: win.DWORD_PTR,
	) -> win.LRESULT {
		switch msg {
		case win.WM_NCLBUTTONDOWN, win.WM_NCRBUTTONDOWN:
			probe.os_presses += 1
			return 0
		}
		return win.DefSubclassProc(hwnd, msg, wparam, lparam)
	}
	RemoveWindowSubclass(hwnd, window_frame_proc, FRAME_HOOK)
	win.SetWindowSubclass(hwnd, swallow, PROBE_HOOK, 0)
	win.SetWindowSubclass(hwnd, window_frame_proc, FRAME_HOOK, uint(uintptr(h)))
}

@(private = "file")
node_center :: proc(role: ui.Role, name: string) -> [2]i32 {
	node, found := ui.tree_find(probe.h.out.tree, role, name)
	if !found {
		expect(false, "the tree has %v %q", role, name)
		return {}
	}
	r := node.visible
	return {i32(r.x + r.w / 2), i32(r.y + r.h / 2)}
}

@(private = "file")
packed :: proc(at: [2]i32) -> win.LPARAM {
	return win.LPARAM(uintptr(u32(u16(i16(at.x))) | u32(u16(i16(at.y))) << 16))
}

@(private = "file")
send :: proc(msg: win.UINT, wparam: win.WPARAM, at: [2]i32) -> win.LRESULT {
	return win.SendMessageW(win.HWND(probe.h.window.hwnd), msg, wparam, packed(at))
}

@(private = "file")
on_screen :: proc(at: [2]i32) -> [2]i32 {
	p := win.POINT{at.x, at.y}
	win.ClientToScreen(win.HWND(probe.h.window.hwnd), &p)
	return {p.x, p.y}
}

@(private = "file")
click :: proc(role: ui.Role, name: string) {
	at := node_center(role, name)
	send(win.WM_LBUTTONDOWN, win.MK_LBUTTON, at)
	send(win.WM_LBUTTONUP, 0, at)
	settle(probe.h)
}

@(private = "file")
menu_shown :: proc() -> bool {
	_, found := ui.tree_find(probe.h.out.tree, .Menu, "Commands")
	return found
}

@(private = "file")
drag_area :: proc() -> [2]i32 {
	return {probe.h.client.x / 2, 20}
}

@(private = "file")
check_look :: proc(name: string) {
	bitmap := harness_capture(probe.h)
	path := fmt.tprintf("%s/%s.png", OUT_DIR, name)
	expect(uitest.write_png(path, bitmap), "captured the swapchain to %s", path)
}

@(private = "file")
check_quiet :: proc(step: string) {
	hwnd := win.HWND(probe.h.window.hwnd)
	untouched := win.GetActiveWindow() == nil && win.GetFocus() == nil && win.GetCapture() == nil
	quiet := untouched && win.GetForegroundWindow() != hwnd
	expect(quiet, "after %s: never foreground, active, focused or capturing", step)
}

@(private = "file")
check_hit_tests :: proc() {
	hit :: proc(at: [2]i32) -> win.LRESULT {
		return send(win.WM_NCHITTEST, 0, on_screen(at))
	}
	drag, close := hit(drag_area()), hit(node_center(.Button, "Close"))
	maximize, row := hit(node_center(.Button, "Maximize")), hit(node_center(.List_Row, "Core"))
	expect(
		drag == win.HTCAPTION && close == win.HTCLOSE && maximize == win.HTMAXBUTTON && row == win.HTCLIENT,
		"hit tests come from the drawn title bar: drag %d, close %d, maximize %d, page row %d",
		drag,
		close,
		maximize,
		row,
	)
}

@(private = "file")
check_drag_area_dismisses :: proc() {
	click(.Button, "Menu")
	opened := menu_shown()
	check_look("probe-menu")
	probe.os_presses = 0
	send(win.WM_NCLBUTTONDOWN, win.HTCAPTION, on_screen(drag_area()))
	at_once := !menu_shown()
	settle(probe.h)
	expect(
		opened && at_once && !menu_shown() && probe.os_presses == 1,
		"a press on the drag area closes the open menu before Windows gets the press (%d passed on)",
		probe.os_presses,
	)
	click(.Button, "Menu")
	opened = menu_shown()
	send(win.WM_NCRBUTTONDOWN, win.HTCAPTION, on_screen(drag_area()))
	expect(opened && !menu_shown(), "so does a right press, which opens the system menu")
	settle(probe.h)
}

@(private = "file")
check_drag_area_leaves_the_rest_alone :: proc() {
	click(.Text_Field, "Caret")
	focused := probe.h.c.focus
	frames := probe.h.frames
	send(win.WM_NCLBUTTONDOWN, win.HTCAPTION, on_screen(drag_area()))
	expect(
		focused != 0 && probe.h.c.focus == focused && probe.h.frames == frames,
		"with nothing open, the drag area keeps the focus and draws nothing",
	)
	click(.Button, "Count")
}

@(private = "file")
check_shell :: proc() {
	h := probe.h
	click(.Tab, "Theme Light")
	light := !h.theme.dark
	check_look("probe-light")
	click(.Tab, "Scale 150")
	expect(light && h.c.scale == 1.5, "the theme and scale switches work (light %v, scale %.1f)", light, h.c.scale)
	check_look("probe-150")
	click(.Tab, "Scale Auto")
	click(.Tab, "Theme Auto")
}

@(private = "file")
check_resize :: proc() {
	h := probe.h
	presents := h.presents
	steps := [?][2]i32{{900, 600}, {1240, 800}, {700, 500}, {1100, 740}}
	matched := true
	for size in steps {
		b := platform.window_bounds(h.window)
		platform.window_set_bounds(h.window, b.x, b.y, size.x, size.y)
		settle(h)
		matched &&= [2]i32{i32(h.swapchain.extent.width), i32(h.swapchain.extent.height)} == h.window.client
	}
	expect(h.gamma_monitor != nil, "text gamma follows the monitor (%.1f)", h.gamma.gamma)
	expect(matched && h.presents - presents >= len(steps), "every resize step presents at the client size")
}

@(private = "file")
check_idle :: proc() {
	h := probe.h
	settle(h)
	frames, presents := h.frames, h.presents
	cpu := uitest.thread_cpu()
	host_run(h, host_now(h) + PROBE_IDLE_SECONDS)
	spent := f64(uitest.thread_cpu() - cpu) / 1e6
	expect(
		h.frames == frames && h.presents == presents && spent < uitest.IDLE_CPU_MS_MAX,
		"idle for %.0f s: %d frames, %d presents, %.2f ms CPU on the UI thread",
		PROBE_IDLE_SECONDS,
		h.frames - frames,
		h.presents - presents,
		spent,
	)
}
