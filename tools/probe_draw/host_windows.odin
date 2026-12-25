package probe_draw

import "base:runtime"
import "core:fmt"
import win "core:sys/windows"

import backend "veil:graphics/backend"
import "veil:text"
import "veil:uitest"

foreign import kernel32 "system:Kernel32.lib"

@(default_calling_convention = "system")
foreign kernel32 {
	SetPriorityClass :: proc(process: win.HANDLE, priority_class: win.DWORD) -> win.BOOL ---
	SetErrorMode :: proc(mode: win.UINT) -> win.UINT ---
}

SEM_FAILCRITICALERRORS :: 0x0001
SEM_NOGPFAULTERRORBOX :: 0x0002
SEM_NOOPENFILEERRORBOX :: 0x8000

vulkan_loader :: backend.vulkan_loader_win32

// Times the stress test's render calls. CPU time, so a busy computer can't fail it by preempting us.
render_clock :: uitest.thread_cpu
RENDER_CLOCK_NAME :: "thread CPU"

// No error dialogs, below normal priority, and a time limit.
host_init :: proc() {
	SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX)
	SetPriorityClass(win.GetCurrentProcess(), win.BELOW_NORMAL_PRIORITY_CLASS)
	win.CreateThread(nil, 0, watchdog, nil, 0, nil)
}

text_open :: proc(s: ^text.System, mode: text.Raster_Mode) -> (engine: ^text.System, gamma: text.Gamma, ok: bool) {
	_, _ = text.dwrite_system_init(s, mode, {}, "en-us") or_return
	return s, text.DWRITE_DEFAULT_GAMMA, true
}

@(private = "file")
watchdog :: proc "system" (param: rawptr) -> win.DWORD {
	win.Sleep(WATCHDOG_MS)
	context = runtime.default_context()
	fmt.eprintln(WATCHDOG_MESSAGE)
	win.ExitProcess(3)
}
