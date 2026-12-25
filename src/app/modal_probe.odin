package main

import "core:fmt"
import "core:os"
import "core:time"
import win "core:sys/windows"
import gfx "veil:graphics"
import sdl "vendor:sdl3"

foreign import u32lib "system:User32.lib"
@(default_calling_convention = "system")
foreign u32lib {
	CreateDesktopW :: proc(name, device: win.LPCWSTR, mode: rawptr, flags, access: u32, attributes: rawptr) -> win.HANDLE ---
	GetThreadDesktop :: proc(id: u32) -> win.HANDLE ---
	OpenInputDesktop :: proc(flags: u32, inherit: win.BOOL, access: u32) -> win.HANDLE ---
}

// Runs this exe again on a private, never shown desktop, so a real size loop can't touch the user's input or cursor.
modal_parent :: proc() -> bool {
	if probe_env("VEIL_PROBE", "") != "modal" || probe_env("VEIL_PROBE_CHILD", "") != "" do return false
	desk := CreateDesktopW(win.L("veil_probe_desk"), nil, nil, 0, 0x01FF, nil)
	if desk == nil {fmt.println("PROBE CreateDesktop failed"); return true}
	os.set_env("VEIL_PROBE_CHILD", "1")
	exe, _ := os.get_executable_path(context.temp_allocator)
	si := win.STARTUPINFOW{cb = size_of(win.STARTUPINFOW), lpDesktop = cast(win.LPWSTR)win.utf8_to_wstring(`WinSta0\veil_probe_desk`), dwFlags = win.STARTF_USESTDHANDLES,
		hStdOutput = win.GetStdHandle(win.STD_OUTPUT_HANDLE), hStdError = win.GetStdHandle(win.STD_ERROR_HANDLE)}
	pi: win.PROCESS_INFORMATION
	if !win.CreateProcessW(nil, win.utf8_to_wstring(fmt.tprintf(`"%s"`, exe)), nil, nil, true, 0, nil, nil, &si, &pi) {fmt.println("PROBE CreateProcess failed", win.GetLastError()); return true}
	if win.WaitForSingleObject(pi.hProcess, 40000) != win.WAIT_OBJECT_0 do win.TerminateProcess(pi.hProcess, 3)
	return true
}

modal_done: bool
modal_start: time.Tick
modal_ms: f64
modal_steps :: 40

modal_driver :: proc "system" (param: rawptr) -> win.DWORD {
	hwnd := win.HWND(param)
	win.PostMessageW(hwnd, win.WM_SYSCOMMAND, win.SC_SIZE, 0)
	win.Sleep(100)
	for i in 0 ..< modal_steps {
		win.PostMessageW(hwnd, win.WM_KEYDOWN, win.VK_RIGHT if i % 2 == 0 else win.VK_DOWN, win.LPARAM(0x014D_0001))
		win.Sleep(50)
	}
	win.PostMessageW(hwnd, win.WM_KEYDOWN, win.VK_RETURN, win.LPARAM(0x001C_0001))
	win.Sleep(100)
	modal_done = true
	return 0
}

// Refuses to run if this thread is on the desktop the user is looking at.
modal_safe :: proc() -> bool {
	name :: proc(h: win.HANDLE) -> [64]u16 {
		b: [64]u16
		n: u32
		win.GetUserObjectInformationW(h, .UOI_NAME, &b[0], size_of(b), &n)
		return b
	}
	mine := name(GetThreadDesktop(win.GetCurrentThreadId()))
	return mine[0] == 'v' && mine[1] == 'e' && mine[2] == 'i'
}

Modal_Draw :: struct {
	engine: ^gfx.Engine,
	draw:   proc(),
}
modal_draws: int
modal_draw: proc()

modal_watch :: proc "c" (user: rawptr, ev: ^sdl.Event) -> bool {
	if ev.type != .WINDOW_EXPOSED do return true
	context = (^type_of(context))(user)^
	if modal_draw != nil {
		modal_draws += 1
		modal_draw()
	}
	return true
}
