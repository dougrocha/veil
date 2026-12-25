package deskrun

import "core:fmt"
import "core:os"
import win "core:sys/windows"

foreign import u32lib "system:User32.lib"
@(default_calling_convention = "system")
foreign u32lib {
	CreateDesktopW :: proc(name, device: win.LPCWSTR, mode: rawptr, flags, access: u32, attributes: rawptr) -> win.HANDLE ---
	SetThreadDesktop :: proc(h: win.HANDLE) -> win.BOOL ---
	EnumDesktopWindows :: proc(h: win.HANDLE, cb: proc "system" (w: win.HWND, l: win.LPARAM) -> win.BOOL, l: win.LPARAM) -> win.BOOL ---
}
found: win.HWND
pid: u32

// deskrun EXE: runs EXE on a private desktop, minimises its window after 5 s, restores it after 3 s more.
main :: proc() {
	desk := CreateDesktopW(win.L("veil_deskrun"), nil, nil, 0, 0x01FF, nil)
	fmt.println("desktop", desk != nil, "thread", SetThreadDesktop(desk))
	si := win.STARTUPINFOW{cb = size_of(win.STARTUPINFOW), lpDesktop = cast(win.LPWSTR)win.utf8_to_wstring(`WinSta0\veil_deskrun`), dwFlags = win.STARTF_USESTDHANDLES,
		hStdOutput = win.GetStdHandle(win.STD_OUTPUT_HANDLE), hStdError = win.GetStdHandle(win.STD_ERROR_HANDLE)}
	pi: win.PROCESS_INFORMATION
	if !win.CreateProcessW(nil, win.utf8_to_wstring(fmt.tprintf(`"%s"`, os.args[1])), nil, nil, true, 0, nil, nil, &si, &pi) {fmt.println("CreateProcess", win.GetLastError()); return}
	pid = pi.dwProcessId
	cpu :: proc(h: win.HANDLE) -> f64 {
		c, e, k, u: win.FILETIME
		win.GetProcessTimes(h, &c, &e, &k, &u)
		f :: proc(t: win.FILETIME) -> f64 {return f64(u64(t.dwHighDateTime) << 32 | u64(t.dwLowDateTime)) / 1e4}
		return f(k) + f(u)
	}
	win.Sleep(5000)
	EnumDesktopWindows(desk, proc "system" (w: win.HWND, l: win.LPARAM) -> win.BOOL {
		p: u32
		win.GetWindowThreadProcessId(w, &p)
		if p == pid && win.IsWindowVisible(w) do found = w
		return true
	}, 0)
	code: u32
	win.GetExitCodeProcess(pi.hProcess, &code)
	fmt.println("window found", found != nil, "still running", code == 259)
	a := cpu(pi.hProcess); win.Sleep(2000)
	fmt.printfln("visible: cpu %.1f ms/s", (cpu(pi.hProcess) - a) / 2)
	fmt.println("minimise", win.ShowWindow(found, win.SW_SHOWMINNOACTIVE))
	win.Sleep(1000)
	b := cpu(pi.hProcess); win.Sleep(2000)
	win.GetExitCodeProcess(pi.hProcess, &code)
	fmt.printfln("minimised: cpu %.1f ms/s, iconic %v, still running %v (exit code %x)", (cpu(pi.hProcess) - b) / 2, win.IsIconic(found), code == 259, code)
	if code == 259 do win.TerminateProcess(pi.hProcess, 0)
}
