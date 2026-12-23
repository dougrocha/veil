package uitest

import "core:fmt"
import "core:math"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:time"

IDLE_WINDOW :: 10 * time.Second

IDLE_FRAMES_MAX :: 0
IDLE_CPU_MS_MAX :: 20.0
P99_FRAME_MS_MAX :: 4.0
VALIDATION_ERRORS_MAX :: 0

Options :: struct {
	out_dir:       string,
	idle_window:   time.Duration,
	loading_limit: time.Duration,
}

Stats :: struct {
	idle_frames:       int,
	idle_cpu_ms:       f64,
	p99_frame_ms:      f64,
	worst_frame_ms:    f64,
	gpu_bytes:         i64,
	gpu_budget_bytes:  i64,
	validation_errors: int,
}

Report :: struct {
	name:     string,
	shots:    int,
	measured: bool,
	stats:    Stats,
	failures: [dynamic]Failure,
}

run :: proc(
	name: string,
	scenario: Scenario,
	host: Host,
	options: Options,
	allocator := context.allocator,
) -> (
	report: Report,
) {
	report = {
		name     = strings.clone(name, allocator),
		failures = make([dynamic]Failure, allocator),
	}
	os.make_directory_all(options.out_dir)
	if !os.is_directory(options.out_dir) {
		report_fail(&report, "expected an output folder, got %q", options.out_dir)
		return
	}
	p := Player {
		host          = host,
		out_dir       = options.out_dir,
		loading_limit = options.loading_limit if options.loading_limit > 0 else LOADING_LIMIT,
		allocator     = allocator,
		frame_times   = make([dynamic]time.Duration, allocator),
	}
	defer delete(p.frame_times)

	scenario(&p)
	report.shots = p.shots
	if failure, failed := p.failure.?; failed {
		append(&report.failures, failure)
		return
	}
	first_warm := p.warm_frames
	if problem := settle(&p); problem != "" {
		report_fail(&report, "after the last step: %s", problem)
		return
	}
	measure(&report, host, p.frame_times[first_warm:], options)
	return
}

report_passed :: proc(r: Report) -> bool {
	return len(r.failures) == 0
}

report_print :: proc(r: Report) {
	for failure in r.failures do fmt.println(failure_line(r.name, failure))
	if r.measured {
		s := r.stats
		fmt.printfln(
			"      %s: idle %d frames, %.1f ms CPU; p99 %.2f ms, slowest %.2f ms; GPU %d of %d bytes; %d validation errors",
			r.name,
			s.idle_frames,
			s.idle_cpu_ms,
			s.p99_frame_ms,
			s.worst_frame_ms,
			s.gpu_bytes,
			s.gpu_budget_bytes,
			s.validation_errors,
		)
	}
	verdict := "ok  " if report_passed(r) else "FAIL"
	fmt.printfln("%s  %s: %d shots, %d failures", verdict, r.name, r.shots, len(r.failures))
}

report_destroy :: proc(r: ^Report) {
	allocator := r.failures.allocator
	for failure in r.failures do delete(failure.message, allocator)
	delete(r.failures)
	delete(r.name, allocator)
	r^ = {}
}

@(private)
failure_line :: proc(name: string, f: Failure) -> string {
	if f.loc.line == 0 do return fmt.tprintf("FAIL  %s: %s", name, f.message)
	return fmt.tprintf("FAIL  %s: %s:%d: %s", name, filepath.base(f.loc.file_path), f.loc.line, f.message)
}

@(private)
percentile_ms :: proc(samples: []time.Duration, fraction: f64) -> f64 {
	if len(samples) == 0 do return 0
	sorted := slice.clone(samples, context.temp_allocator)
	slice.sort(sorted)
	rank := int(math.ceil(f64(len(sorted)) * fraction))
	return time.duration_milliseconds(sorted[clamp(rank - 1, 0, len(sorted) - 1)])
}

@(private = "file")
report_fail :: proc(r: ^Report, format: string, args: ..any) {
	append(&r.failures, Failure{message = fmt.aprintf(format, ..args, allocator = r.failures.allocator)})
}

@(private = "file")
measure :: proc(r: ^Report, host: Host, frame_times: []time.Duration, options: Options) {
	window := options.idle_window if options.idle_window > 0 else IDLE_WINDOW
	cpu := thread_cpu()
	frames := host.idle(host.user, window)
	idle_cpu := thread_cpu() - cpu
	usage := host.usage(host.user)
	r.stats = {
		idle_frames       = frames,
		idle_cpu_ms       = time.duration_milliseconds(idle_cpu),
		p99_frame_ms      = percentile_ms(frame_times, 0.99),
		worst_frame_ms    = percentile_ms(frame_times, 1),
		gpu_bytes         = usage.gpu_bytes,
		gpu_budget_bytes  = usage.gpu_budget_bytes,
		validation_errors = usage.validation_errors,
	}
	r.measured = true
	check_gates(r, r.stats)
}

@(private = "file")
check_gates :: proc(r: ^Report, s: Stats) {
	if s.idle_frames > IDLE_FRAMES_MAX {
		report_fail(r, "expected %d frames while idle, got %d", IDLE_FRAMES_MAX, s.idle_frames)
	}
	if s.idle_cpu_ms >= IDLE_CPU_MS_MAX {
		report_fail(r, "expected under %.0f ms CPU while idle, got %.1f", IDLE_CPU_MS_MAX, s.idle_cpu_ms)
	}
	if s.p99_frame_ms > P99_FRAME_MS_MAX {
		report_fail(r, "expected a p99 frame time of at most %.0f ms, got %.2f", P99_FRAME_MS_MAX, s.p99_frame_ms)
	}
	if s.gpu_bytes > s.gpu_budget_bytes {
		report_fail(r, "expected at most %d GPU bytes, got %d", s.gpu_budget_bytes, s.gpu_bytes)
	}
	if s.validation_errors > VALIDATION_ERRORS_MAX {
		report_fail(r, "expected %d validation errors, got %d", VALIDATION_ERRORS_MAX, s.validation_errors)
	}
}
