package ztrace

import "core:fmt"
import "core:os"
import "core:time"
import win "core:sys/windows"

Mark :: struct {
	name:      string,
	wall, cpu: f64,
}
marks: [dynamic]Mark
start: i64
done: bool

ft :: proc(f: win.FILETIME) -> i64 {return i64(f.dwHighDateTime) << 32 | i64(f.dwLowDateTime)}

mark :: proc(name: string) {
	if done do return
	c, e, k, u: win.FILETIME
	win.GetProcessTimes(win.GetCurrentProcess(), &c, &e, &k, &u)
	now: win.FILETIME
	win.GetSystemTimePreciseAsFileTime(&now)
	append(&marks, Mark{name, f64(ft(now) - ft(c)) / 1e4, f64(ft(k) + ft(u)) / 1e4})
}

// Prints one line per phase and ends the process, so a run is start to first frame.
quit_at: time.Tick
quit_done :: proc() {
	if quit_at != {} do fmt.eprintfln("QUIT %.1f ms", time.duration_milliseconds(time.tick_since(quit_at)))
}

finish :: proc() -> (quit: bool) {
	if done do return
	done = true
	prev: Mark
	for m in marks {
		fmt.eprintfln("T %-28s %8.2f %8.2f cpu %8.2f", m.name, m.wall - prev.wall, m.wall, m.cpu)
		prev = m
	}
	if _, q := os.lookup_env("ZT_QUIT", context.temp_allocator); q {
		quit_at = time.tick_now()
		return true
	}
	if _, stay := os.lookup_env("ZT_STAY", context.temp_allocator); !stay do os.exit(0)
	return
}
