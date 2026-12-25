#+build windows
package gallery

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import win "core:sys/windows"

import "veil:platform"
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

WATCHDOG_MS :: 180_000
// Longer than every UI timer: the longest animation loop takes 1.4 s.
IDLE_WINDOW :: 3 * time.Second
OUT_DIR :: #directory + "/../../build/gallery"

USAGE :: `gallery                                         open the gallery
gallery --check [--windowed] [NAME..]            run every scenario and page tour, or the named ones, in parallel
gallery --harness SCENARIO [--windowed]          run one scenario
gallery --tour PAGE [--windowed]                 shoot one page in both themes at three scales
gallery --probe                                  drive a real window off-screen and check it`

Run_Mode :: enum u8 {
	Open,
	Check,
	Harness,
	Tour,
	Probe,
}

Run_Args :: struct {
	mode:     Run_Mode,
	windowed: bool,
	names:    [dynamic]string,
}

main :: proc() {
	args, ok := args_read(os.args[1:])
	if !ok {
		fmt.eprintln(USAGE)
		os.exit(2)
	}
	shell_sort_pages()
	switch args.mode {
	case .Open:
		os.exit(open_gallery())
	case .Check:
		os.exit(check_runs(args))
	case .Harness, .Tour:
		quiet_process()
		os.exit(harness_scenario(args))
	case .Probe:
		quiet_process()
		os.exit(probe_window())
	}
}

args_read :: proc(words: []string) -> (args: Run_Args, ok: bool) {
	for word in words {
		switch word {
		case "--check":
			args.mode = .Check
		case "--harness":
			args.mode = .Harness
		case "--tour":
			args.mode = .Tour
		case "--probe":
			args.mode = .Probe
		case "--windowed":
			args.windowed = true
		case:
			if strings.has_prefix(word, "-") do return
			append(&args.names, word)
		}
	}
	if args.mode == .Open && len(words) > 0 do return
	one_name := args.mode == .Harness || args.mode == .Tour
	return args, !one_name || len(args.names) == 1
}

open_gallery :: proc() -> int {
	h := new(Host)
	context.logger = validation_logger()
	if !platform.init(&h.system) do return 2
	h.look = platform.look(&h.system)
	if !host_init(h, "veil gallery", .Lcd if h.look.cleartype else .Grayscale, shell_view) do return 2
	shell_prepare(h)
	h.gamma_auto = true
	h.c.clipboard = window_clipboard(h)
	if !window_open(h, "veil gallery", SHELL_SIZE, SHELL_MIN_SIZE) do return 2
	host_run(h)
	host_destroy(h)
	return 0
}

harness_scenario :: proc(args: Run_Args) -> int {
	name := args.names[0]
	scenario: uitest.Scenario
	if args.mode == .Tour {
		tour_page = name
		name = tour_name(name)
		scenario = scenario_tour
	} else {
		for s in SCENARIOS do if s.name == name do scenario = s.run
		if scenario == nil {
			known := make([dynamic]string)
			for s in SCENARIOS do append(&known, s.name)
			fmt.printfln("FAIL  expected a scenario (%s), got %q", strings.join(known[:], ", "), name)
			return 2
		}
	}
	h := new(Host)
	context.logger = validation_logger()
	if !platform.init(&h.system) do return 2
	if !host_init(h, "veil gallery", .Grayscale, shell_view) do return 2
	if h.gpu.debug_messenger == 0 {
		fmt.println("FAIL  the Khronos validation layer is not active; set VK_ADD_LAYER_PATH to its folder")
		return 2
	}
	shell_prepare(h)
	shell.bare = true
	host := harness_host(h)
	if args.windowed && !window_open(h, "veil gallery", SHELL_SIZE, {}, background = true) do return 2
	host.resize(h, {f32(SHELL_SIZE.x), f32(SHELL_SIZE.y)})
	options := uitest.Options {
		out_dir     = fmt.aprintf("%s/%s%s", OUT_DIR, name, "-windowed" if args.windowed else ""),
		idle_window = IDLE_WINDOW,
	}
	report := uitest.run(name, scenario, host, options)
	host_destroy(h)
	uitest.report_print(report)
	if harness_duplicate_ids > 0 {
		fmt.printfln("FAIL  %s: %d boxes share an id with another box", name, harness_duplicate_ids)
		return 1
	}
	if validation.count > report.stats.validation_errors {
		fmt.printfln("FAIL  %s: %d validation errors by the end of teardown", name, validation.count)
		return 1
	}
	return 0 if uitest.report_passed(report) else 1
}

quiet_process :: proc() {
	SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX)
	SetPriorityClass(win.GetCurrentProcess(), win.BELOW_NORMAL_PRIORITY_CLASS)
	watchdog :: proc "system" (param: rawptr) -> win.DWORD {
		win.Sleep(WATCHDOG_MS)
		context = runtime.default_context()
		fmt.eprintln("FAIL  watchdog: the run did not finish in time")
		win.ExitProcess(3)
	}
	win.CreateThread(nil, 0, watchdog, nil, 0, nil)
}
