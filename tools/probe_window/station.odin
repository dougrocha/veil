package probe_window

import "core:fmt"
import "core:os"
import "core:strings"
import win "core:sys/windows"

foreign import station_user32 "system:User32.lib"

@(default_calling_convention = "system")
foreign station_user32 {
	CreateWindowStationW :: proc(name: win.LPCWSTR, flags: u32, access: u32, attributes: rawptr) -> win.HANDLE ---
	GetProcessWindowStation :: proc() -> win.HANDLE ---
	SetProcessWindowStation :: proc(station: win.HANDLE) -> win.BOOL ---
	CloseWindowStation :: proc(station: win.HANDLE) -> win.BOOL ---
	CreateDesktopW :: proc(name, device: win.LPCWSTR, mode: rawptr, flags, access: u32, attributes: rawptr) -> win.HANDLE ---
	CloseDesktop :: proc(desktop: win.HANDLE) -> win.BOOL ---
	SetKeyboardState :: proc(state: [^]u8) -> win.BOOL ---
	GetCursor :: proc() -> win.HCURSOR ---
}

ISOLATED_FLAG :: "-isolated"
STATION_VARIABLE :: "VEIL_PROBE_STATION"
STATION_ACCESS :: 0x037F
CREATE_NO_WINDOW :: 0x0800_0000
ISOLATED_TIMEOUT_MS :: 30_000

station_name :: proc(station: win.HANDLE) -> string {
	name: [256]u16
	needed: u32
	if !win.GetUserObjectInformationW(station, .UOI_NAME, &name[0], size_of(name), &needed) do return ""
	length := 0
	for length < len(name) && name[length] != 0 do length += 1
	text, _ := win.utf16_to_utf8(name[:length], context.temp_allocator)
	return text
}

in_private_station :: proc() -> bool {
	name := station_name(GetProcessWindowStation())
	expected := os.get_env(STATION_VARIABLE, context.temp_allocator)
	return name != "" && name == expected && !strings.equal_fold(name, "WinSta0")
}

run_isolated :: proc(probe: ^Probe) {
	original := GetProcessWindowStation()
	station := CreateWindowStationW(nil, 0, STATION_ACCESS, nil)
	if station == nil {
		expect(probe, false, "private window station: CreateWindowStationW failed with %d", win.GetLastError())
		return
	}
	defer CloseWindowStation(station)
	name := station_name(station)
	if name == "" || strings.equal_fold(name, station_name(original)) || strings.equal_fold(name, "WinSta0") {
		expect(probe, false, "private window station: got %q", name)
		return
	}
	os.set_env(STATION_VARIABLE, name)
	if !SetProcessWindowStation(station) {
		expect(probe, false, "private window station: SetProcessWindowStation failed with %d", win.GetLastError())
		return
	}
	desktop := CreateDesktopW(win.L("Default"), nil, nil, 0, STATION_ACCESS, nil)
	desktop_error := win.GetLastError()
	SetProcessWindowStation(original)
	if desktop == nil {
		expect(probe, false, "private desktop: CreateDesktopW failed with %d", desktop_error)
		return
	}
	defer CloseDesktop(desktop)

	exe, _ := os.get_executable_path(context.temp_allocator)
	report := OUT_DIR + "/isolated.txt"
	os.remove(report)
	command := fmt.tprintf(`"%s" %s "%s"`, exe, ISOLATED_FLAG, report)
	startup := win.STARTUPINFOW {
		cb        = size_of(win.STARTUPINFOW),
		lpDesktop = cast(win.LPWSTR)win.utf8_to_wstring(fmt.tprintf(`%s\Default`, name)),
	}
	process: win.PROCESS_INFORMATION
	command_line := win.utf8_to_wstring(command)
	if !win.CreateProcessW(nil, command_line, nil, nil, false, CREATE_NO_WINDOW, nil, nil, &startup, &process) {
		expect(probe, false, "isolated run: CreateProcessW failed with %d", win.GetLastError())
		return
	}
	defer win.CloseHandle(process.hProcess)
	defer win.CloseHandle(process.hThread)
	info("isolated checks run in private window station %s (own desktop, own clipboard, no input)", name)
	if win.WaitForSingleObject(process.hProcess, ISOLATED_TIMEOUT_MS) != win.WAIT_OBJECT_0 {
		win.TerminateProcess(process.hProcess, 3)
		win.WaitForSingleObject(process.hProcess, 5000)
		expect(probe, false, "isolated run ended after %d ms", ISOLATED_TIMEOUT_MS)
	}
	code: u32
	win.GetExitCodeProcess(process.hProcess, &code)
	text, err := os.read_entire_file(report, context.temp_allocator)
	if err == nil do fmt.print(string(text))
	expect(probe, err == nil && code == 0, "isolated checks exited %d", code)
}
