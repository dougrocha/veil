package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:strconv"
import "core:thread"
import "core:time"
import win "core:sys/windows"

import gfx "veil:graphics"
import backend "veil:graphics/backend"
import sdl "vendor:sdl3"

Probe :: struct {
	mode:    string,
	fix:     bool,
	hwnd, cover: win.HWND,
	secs:    f64,
	started: time.Tick,
	phase:   int,
	loops, frames0, loops0: int,
	cpu0:    f64,
	cyc0:    f64,
	redraw:  int,
	resize_n: int,
	samples: [dynamic]f64,
	loop_tick: time.Tick,
	max_gap: f64,
}
probe: Probe

probe_env :: proc(name, def: string) -> string {
	v, ok := os.lookup_env(name, context.allocator)
	return v if ok else def
}

probe_on :: proc() -> bool {return probe.mode != ""}

foreign import k32x "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign k32x {
	QueryProcessCycleTime :: proc(h: win.HANDLE, c: ^u64) -> win.BOOL ---
}

mcycles :: proc() -> f64 {
	c: u64
	QueryProcessCycleTime(win.GetCurrentProcess(), &c)
	return f64(c) / 1e6
}

cpu_ms :: proc() -> f64 {
	c, e, k, u: win.FILETIME
	win.GetProcessTimes(win.GetCurrentProcess(), &c, &e, &k, &u)
	f :: proc(t: win.FILETIME) -> f64 {return f64(u64(t.dwHighDateTime) << 32 | u64(t.dwLowDateTime)) / 1e4}
	return f(k) + f(u)
}

cover_proc :: proc "system" (h: win.HWND, m: win.UINT, w: win.WPARAM, l: win.LPARAM) -> win.LRESULT {
	return win.DefWindowProcW(h, m, w, l)
}

probe_window_create :: proc(flags: sdl.WindowFlags) -> ^sdl.Window {
	probe.mode = probe_env("VEIL_PROBE", "")
	probe.fix = probe_env("VEIL_PROBE_FIX", "") != ""
	s, _ := strconv.parse_f64(probe_env("VEIL_PROBE_SECS", "4"))
	probe.secs = s
	w, _ := strconv.parse_int(probe_env("VEIL_W", "1280"))
	h, _ := strconv.parse_int(probe_env("VEIL_H", "720"))
	if !probe_on() do return sdl.CreateWindow("veil", i32(w), i32(h), flags)
	sdl.SetHint(sdl.HINT_WINDOW_ACTIVATE_WHEN_SHOWN, "0")
	window := sdl.CreateWindow("veil probe", i32(w), i32(h), flags + {.HIDDEN})
	hwnd := win.HWND(sdl.GetPointerProperty(sdl.GetWindowProperties(window), sdl.PROP_WINDOW_WIN32_HWND_POINTER, nil))
	probe.hwnd = hwnd
	x := win.GetSystemMetrics(win.SM_XVIRTUALSCREEN) + win.GetSystemMetrics(win.SM_CXVIRTUALSCREEN) + 200
	y := win.GetSystemMetrics(win.SM_YVIRTUALSCREEN) + 50
	if probe_env("VEIL_ON", "") != "" || probe.mode == "covered" || probe.mode == "onscreen" do x, y = 20, 20
	ex := win.GetWindowLongW(hwnd, win.GWL_EXSTYLE)
	win.SetWindowLongW(hwnd, win.GWL_EXSTYLE, ex | i32(win.WS_EX_NOACTIVATE))
	win.SetWindowPos(hwnd, win.HWND_BOTTOM, x, y, 0, 0, win.SWP_NOSIZE | win.SWP_NOACTIVATE)
	if probe.mode == "covered" {
		inst := win.HINSTANCE(win.GetModuleHandleW(nil))
		cls := win.WNDCLASSEXW{cbSize = size_of(win.WNDCLASSEXW), lpfnWndProc = cover_proc, hInstance = inst, lpszClassName = win.L("veil_cover"), hbrBackground = win.HBRUSH(uintptr(6))}
		win.RegisterClassExW(&cls)
		probe.cover = win.CreateWindowExW(win.WS_EX_NOACTIVATE | win.WS_EX_TOOLWINDOW, win.L("veil_cover"), win.L("c"), win.WS_POPUP, 0, 0, i32(w) + 80, i32(h) + 120, nil, nil, inst, nil)
		win.SetWindowPos(probe.cover, win.HWND_BOTTOM, 0, 0, 0, 0, win.SWP_NOSIZE | win.SWP_NOMOVE | win.SWP_NOACTIVATE)
		win.SetWindowPos(hwnd, probe.cover, 0, 0, 0, 0, win.SWP_NOSIZE | win.SWP_NOMOVE | win.SWP_NOACTIVATE)
		win.ShowWindow(probe.cover, win.SW_SHOWNOACTIVATE)
	}
	win.ShowWindow(hwnd, win.SW_SHOWNOACTIVATE)
	win.SetWindowPos(hwnd, probe.cover if probe.cover != nil else win.HWND_BOTTOM, 0, 0, 0, 0, win.SWP_NOSIZE | win.SWP_NOMOVE | win.SWP_NOACTIVATE)
	return window
}

draw_gaps: [dynamic]f64
last_drawn: time.Tick
probe_drawn :: proc() {
	now := time.tick_now()
	if probe.phase == 2 && last_drawn != {} do append(&draw_gaps, time.duration_milliseconds(time.tick_diff(last_drawn, now)))
	last_drawn = now
}

pct :: proc(s: []f64, p: f64) -> f64 {return s[min(int(f64(len(s)) * p), len(s) - 1)] if len(s) > 0 else 0}

stat_line :: proc(name: string, s: []f64) {
	slice.sort(s)
	fmt.printfln("PROBE %-28s n=%d min %.3f med %.3f p95 %.3f max %.3f ms", name, len(s), pct(s, 0), pct(s, 0.5), pct(s, 0.95), pct(s, 1))
}

// Called once per loop. True ends the app.
probe_step :: proc(engine: ^gfx.Engine) -> bool {
	if !probe_on() do return false
	p := &probe
	p.loops += 1
	now := time.tick_now()
	if p.phase == 2 && p.loop_tick != {} do p.max_gap = max(p.max_gap, time.duration_milliseconds(time.tick_diff(p.loop_tick, now)))
	p.loop_tick = now
	if p.phase == 0 {
		p.started = now
		p.phase = 1
		if p.mode == "latency" do win.timeBeginPeriod(1)
		return false
	}
	el := time.duration_seconds(time.tick_diff(p.started, now))
	if p.phase == 1 && el > 1.0 {
		if p.mode == "minimized" do win.ShowWindow(p.hwnd, win.SW_SHOWMINNOACTIVE)
		p.phase = 3
	}
	if p.phase == 3 && el > 2.0 {
		p.phase = 2
		p.started = now
		p.loops0, p.frames0, p.cpu0 = p.loops, int(engine.frame_count), cpu_ms()
		p.cyc0 = mcycles()
		clear(&backend.lat_samples)
		if p.mode == "modal" {
			if !modal_safe() {fmt.println("PROBE not on the private desktop"); return true}
			win.CreateThread(nil, 0, modal_driver, p.hwnd, 0, nil)
		}
		return false
	}
	if p.phase == 2 && p.mode == "modal" {
		if !modal_done do return false
		r: win.RECT
		win.GetClientRect(p.hwnd, &r)
		fmt.printfln("PROBE modal: size loop driven %d steps over 2.1 s, client now %dx%d: longest gap between app frames %.0f ms, frames drawn in total %d (watch draws %d)", modal_steps, r.right, r.bottom, p.max_gap, int(engine.frame_count) - p.frames0, modal_draws)
		if len(p.samples) > 0 do stat_line("modal frame", p.samples[:])
		stat_line("gap between drawn frames", draw_gaps[:])
		return true
	}
	if p.phase == 2 && el > p.secs {
		cyc := mcycles() - p.cyc0
		cpu := cpu_ms() - p.cpu0
		frames := int(engine.frame_count) - p.frames0
		gpu: f64
		for g in engine.stats.gpu[:engine.stats.gpu_count] do if g.name == "frame" do gpu = g.avg
		fmt.printfln(
			"PROBE %s fix=%v %.2f s: loops/s %.0f  frames/s %.1f  cpu %.2f%% of a core (%.1f ms/s, %.3f ms/frame)  gpu/frame %.3f ms (%.1f ms/s)  %.1f Mcycles/s",
			p.mode, p.fix, el, f64(p.loops - p.loops0) / el, f64(frames) / el, cpu / el / 10, cpu / el, cpu / f64(max(frames, 1)),
			gpu, gpu * f64(frames) / el, cyc / el,
		)
		if len(backend.lat_samples) > 0 do stat_line("input poll -> displayed", backend.lat_samples[:])
		if p.mode == "latency" do os.exit(0) // the waiter thread still uses the swapchain
		if len(p.samples) > 0 do stat_line("resize frame", p.samples[:])
		if p.mode == "resize" {
			fmt.printfln("PROBE   old swapchain kept for %d frames", backend.suppressed)
			stat_line("  frame_begin(+recreate)", backend.t_begin[:])
			stat_line("  swapchain_recreate", backend.t_recreate[:])
			stat_line("    surface caps", backend.t_caps[:])
			stat_line("    vkCreateSwapchainKHR", backend.t_create[:])
			stat_line("  device_wait_idle", backend.t_idle[:])
			stat_line("  targets create+destroy", backend.t_targets[:])
		}
		return true
	}
	if p.phase == 2 && p.mode == "resize" {
		p.resize_n += 1
		every, _ := strconv.parse_int(probe_env("VEIL_EVERY", "1"))
		if p.resize_n % every != 0 do return false
		w, _ := strconv.parse_int(probe_env("VEIL_W", "1280"))
		h, _ := strconv.parse_int(probe_env("VEIL_H", "720"))
		d := i32(p.resize_n % 200)
		if d > 100 do d = 200 - d
		win.SetWindowPos(p.hwnd, nil, 0, 0, i32(w) - d * 3, i32(h) - d * 2, win.SWP_NOMOVE | win.SWP_NOZORDER | win.SWP_NOACTIVATE)
	}
	return false
}
