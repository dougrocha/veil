package graphics

import "core:fmt"
import "core:log"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"

import "backend"

BENCH_WARMUP_FRAMES :: 120

BenchScope :: struct {
	name:    string,
	sum:     f64,
	min:     f64,
	max:     f64,
	samples: int,
}

// VEIL_BENCH=N runs N frames after a warmup, logs per-scope GPU and CPU averages, then quits.
Bench :: struct {
	enabled:   bool,
	frames:    int,
	seen:      int,
	gpu:       [MAX_GPU_SCOPES]BenchScope,
	gpu_count: int,
	cpu:       CpuTimings,
	cpu_max:   f64,
	views:     u64,
	cached:    u64,
}

BenchMemory :: struct {
	vram_used:    u64,
	extent:       backend.Extent2D,
	msaa_samples: u32,
}

bench_init :: proc(engine: ^Engine) {
	value, found := os.lookup_env("VEIL_BENCH", context.temp_allocator)
	if !found do return
	frames, ok := strconv.parse_int(strings.trim_space(value))
	if !ok || frames <= 0 do frames = 600
	engine.bench = {
		enabled = true,
		frames  = frames,
	}
	log.infof("bench: %d frames after %d warmup", frames, BENCH_WARMUP_FRAMES)
}

bench_measuring :: proc(b: ^Bench) -> bool {
	return b.enabled && b.seen >= BENCH_WARMUP_FRAMES && b.seen < BENCH_WARMUP_FRAMES + b.frames
}

bench_add_gpu :: proc(b: ^Bench, name: string, ms: f64) {
	if !bench_measuring(b) do return
	for &s in b.gpu[:b.gpu_count] {
		if s.name != name do continue
		s.sum += ms
		s.min = min(s.min, ms)
		s.max = max(s.max, ms)
		s.samples += 1
		return
	}
	if b.gpu_count >= len(b.gpu) do return
	b.gpu[b.gpu_count] = {name, ms, ms, ms, 1}
	b.gpu_count += 1
}

// Returns true once the measured window is complete.
bench_add_frame :: proc(b: ^Bench, t: CpuTimings, counters: FrameCounters) -> (done: bool) {
	if !b.enabled do return false
	if bench_measuring(b) {
		b.cpu.frame += t.frame
		b.cpu.wait += t.wait
		b.cpu.record += t.record
		b.cpu.submit += t.submit
		b.cpu.build += t.build
		b.cpu.upload += t.upload
		b.cpu_max = max(b.cpu_max, t.frame)
		b.views += u64(counters.shadow_views)
		b.cached += u64(counters.shadow_views_cached)
	}
	b.seen += 1
	return b.seen == BENCH_WARMUP_FRAMES + b.frames
}

bench_report :: proc(b: ^Bench, memory: BenchMemory, allocator := context.allocator) -> string {
	sb := strings.builder_make(allocator)
	n := f64(b.frames)
	fmt.sbprintfln(&sb, "bench: %d frames", b.frames)
	fmt.sbprintfln(
		&sb,
		"  cpu  frame %.3f ms (max %.3f)  wait %.3f  record %.3f (build %.3f  upload %.3f)  submit %.3f",
		b.cpu.frame / n,
		b.cpu_max,
		b.cpu.wait / n,
		b.cpu.record / n,
		b.cpu.build / n,
		b.cpu.upload / n,
		b.cpu.submit / n,
	)
	fmt.sbprintfln(&sb, "  shadow views %.2f rendered, %.2f cached per frame", f64(b.views) / n, f64(b.cached) / n)
	scopes := slice.clone(b.gpu[:b.gpu_count], context.temp_allocator)
	slice.sort_by(scopes, proc(a, b: BenchScope) -> bool {return a.sum > b.sum})
	for s in scopes {
		avg := s.sum / f64(max(s.samples, 1))
		fmt.sbprintfln(&sb, "  gpu  %-10s %7.3f ms  min %7.3f  max %7.3f  (%d)", s.name, avg, s.min, s.max, s.samples)
	}
	fmt.sbprintfln(
		&sb,
		"  vram %.1f MiB at %dx%d, %dx MSAA",
		f64(memory.vram_used) / (1 << 20),
		memory.extent.width,
		memory.extent.height,
		memory.msaa_samples,
	)
	return strings.to_string(sb)
}
