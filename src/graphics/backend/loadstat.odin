package backend

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:time"
import "core:sync"
import win "core:sys/windows"

LoadStat :: enum {Read, Decode, AlphaScan, StagingCreate, StagingCopy, ImageCreate, SubmitWait, GltfOpen, GltfTotal, Vertices, GeomUpload, TexWaitMain, Cubemap}
ls_ns: [LoadStat]i64
ls_n: [LoadStat]int
ls_staging_bytes, ls_staging_peak: int
ls_tex_uploaded: int
ls_tex_bytes: int
ls_free_now, ls_norm_path: bool
ls_mode: string
ls_disk_mbps: int
ls_threads: int
ls_first_frame_done: bool
ls_done: bool

ls_env_int :: proc(name: string, def: int) -> int {
	v, ok := os.lookup_env(name, context.temp_allocator)
	if !ok do return def
	n, ok2 := strconv.parse_int(v)
	return n if ok2 else def
}

ls_init :: proc() {
	if c := ls_env_int("VEIL_CORES", 0); c > 0 do win.SetProcessAffinityMask(win.GetCurrentProcess(), uint((1 << uint(c * 2)) - 1))
	ls_free_now = ls_env_int("VEIL_FREE_NOW", 0) != 0
	ls_norm_path = ls_env_int("VEIL_NORM_PATH", 0) != 0
	ls_disk_mbps = ls_env_int("VEIL_DISK_MBPS", 0)
	ls_threads = ls_env_int("VEIL_THREADS", 8)
	m, ok := os.lookup_env("VEIL_TEX", context.allocator)
	ls_mode = m if ok else "sync"
}

// Called from one thread per stat, or with small races that do not matter for a report.
ls_add :: proc "contextless" (s: LoadStat, t: time.Tick) {
	d := i64(time.tick_since(t))
	#force_inline intrinsics_add(&ls_ns[s], d)
	ls_n[s] += 1
}

@(private = "file")
intrinsics_add :: #force_inline proc "contextless" (p: ^i64, d: i64) {
	_ = runtime_atomic_add(p, d)
}

import "base:intrinsics"
@(private = "file")
runtime_atomic_add :: #force_inline proc "contextless" (p: ^i64, d: i64) -> i64 {
	return intrinsics.atomic_add(p, d)
}

ls_disk_mutex: sync.Mutex
ls_disk_seen: map[int]bool // by file size: no two asset files here share one unless identical

// One disk shared by all threads; a second read of the same file is an OS cache hit and is free.
ls_disk_delay :: proc(bytes: int) {
	if ls_disk_mbps <= 0 do return
	sync.guard(&ls_disk_mutex)
	if ls_disk_seen[bytes] do return
	ls_disk_seen[bytes] = true
	time.sleep(time.Duration(i64(bytes) * 1000 / i64(ls_disk_mbps)))
}

PMC :: struct {
	cb, faults: u32,
	peak_ws, ws, qpp, qp, qpnp, qnp, pagefile, peak_pagefile: uint,
}
foreign import k32 "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign k32 {
	K32GetProcessMemoryInfo :: proc(h: win.HANDLE, p: ^PMC, cb: u32) -> win.BOOL ---
}

ls_since_start_ms :: proc() -> f64 {
	c, e, k, u, now: win.FILETIME
	win.GetProcessTimes(win.GetCurrentProcess(), &c, &e, &k, &u)
	win.GetSystemTimePreciseAsFileTime(&now)
	return f64(transmute(i64)now - transmute(i64)c) / 1e4
}
ls_cpu_ms :: proc() -> f64 {
	c, e, k, u: win.FILETIME
	win.GetProcessTimes(win.GetCurrentProcess(), &c, &e, &k, &u)
	return f64(transmute(i64)k + transmute(i64)u) / 1e4
}

ls_report :: proc(label: string) {
	p: PMC
	p.cb = size_of(PMC)
	K32GetProcessMemoryInfo(win.GetCurrentProcess(), &p, p.cb)
	fmt.eprintfln("LOAD %s t=%.0fms cpu=%.0fms peak_ws=%dMB ws=%dMB peak_commit=%dMB commit=%dMB staging_peak=%dMB tex=%d texMB=%d", label, ls_since_start_ms(), ls_cpu_ms(), p.peak_ws >> 20, p.ws >> 20, p.peak_pagefile >> 20, p.pagefile >> 20, ls_staging_peak >> 20, ls_tex_uploaded, ls_tex_bytes >> 20)
	for s in LoadStat do if ls_n[s] > 0 do fmt.eprintf(" %v=%.1fms/%d", s, f64(ls_ns[s]) / 1e6, ls_n[s])
	fmt.eprintln()
}
