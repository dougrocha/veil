package probe_draw

import "core:sys/posix"

import backend "veil:graphics/backend"
import "veil:text"
import "veil:uitest"

vulkan_loader :: backend.vulkan_loader_linux

// Times the stress test's render calls. CPU time, so a busy computer can't fail it by preempting us.
render_clock :: uitest.thread_cpu
RENDER_CLOCK_NAME :: "thread CPU"

// Below normal priority, and a time limit.
host_init :: proc() {
	posix.nice(10)
	posix.signal(.SIGALRM, watchdog)
	posix.alarm(WATCHDOG_MS / 1000)
}

// Linux has no text engine yet, so the probe draws without labels.
text_open :: proc(s: ^text.System, mode: text.Raster_Mode) -> (engine: ^text.System, gamma: text.Gamma, ok: bool) {
	return nil, {}, true
}

@(private = "file")
watchdog :: proc "c" (_: posix.Signal) {
	message := WATCHDOG_MESSAGE + "\n"
	posix.write(posix.STDERR_FILENO, raw_data(message), len(message))
	posix._exit(3)
}
