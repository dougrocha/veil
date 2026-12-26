#+build linux
package session_lock

import "core:fmt"
import "core:log"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sys/posix"

import backend "veil:graphics/backend"
import "veil:input"
import "veil:platform"

FORMAT :: backend.Format.Bgra8_Unorm
COLOR :: [4]f32{0, 0.5, 0.25, 1}
RETRY_MS :: 10
LOCK_RETRY_MS :: 200

Screen :: struct {
	output:    u32,
	window:    ^platform.Window,
	surface:   backend.Surface,
	swapchain: backend.Swapchain,
}

system: platform.Platform
gpu: backend.Context
screens: [dynamic]Screen
stopped: bool

main :: proc() {
	seconds, retry, ok := args_parse(os.args[1:])
	if !ok {
		fmt.eprintln("usage: session_lock SECONDS|never [retry]")
		os.exit(2)
	}
	if !display_is_nested() {
		fmt.eprintln("refused: WAYLAND_DISPLAY is not a nested compositor")
		os.exit(2)
	}
	context.logger = log.create_console_logger(.Warning)
	posix.signal(.SIGINT, stop)

	problem := run(seconds, retry)
	if problem != "" {
		fmt.println(problem)
		os.exit(1)
	}
}

args_parse :: proc(args: []string) -> (seconds: f64, retry, ok: bool) {
	if len(args) == 2 && args[1] == "retry" do retry = true
	else if len(args) != 1 do return
	if args[0] == "never" do return math.INF_F64, retry, true
	seconds, ok = strconv.parse_f64(args[0])
	return
}

// Must hold before anything connects: the real session's socket is under /run/user.
display_is_nested :: proc() -> bool {
	// libwayland prefers this connection, which was opened already, and it could be to anything.
	if posix.getenv("WAYLAND_SOCKET") != nil do return false
	path := os.get_env("WAYLAND_DISPLAY", context.temp_allocator)
	if path == "" do return false
	if path[0] != '/' do path = fmt.tprintf("%s/%s", os.get_env("XDG_RUNTIME_DIR", context.temp_allocator), path)
	resolved := posix.realpath(strings.clone_to_cstring(path, context.temp_allocator))
	return resolved != nil && !strings.has_prefix(string(resolved), "/run/user/")
}

run :: proc(seconds: f64, retry: bool) -> (problem: string) {
	if !platform.init(&system) do return "cannot connect to a Wayland compositor"
	defer platform.shutdown(&system)
	if !gpu_open() do return "cannot use a Vulkan GPU"
	defer backend.context_destroy(&gpu)
	defer screens_destroy()

	state := platform.Lock_State.None
	lock_at := platform.now()
	unlock_at := math.INF_F64
	for !stopped {
		if system.lock == nil && platform.now() >= lock_at {
			switch platform.session_lock(&system) {
			case .None, .Has_Lock:
			case .No_Session_Lock:
				return "the compositor has no session lock"
			case .Not_Confirmed:
				return "lost the connection while asking for the lock"
			}
			lock_at = platform.now() + LOCK_RETRY_MS / 1000.0
		}
		if platform.pump(&system) do return "lost the connection to the compositor"
		if problem = screens_match_outputs(); problem != "" do return
		if state != system.lock_state {
			state = system.lock_state
			fmt.println("state", state)
			if state == .Finished && !retry do return "the compositor ended the lock"
			if state == .Locked do unlock_at = platform.now() + seconds
		}
		if platform.now() >= unlock_at {
			if platform.session_unlock(&system) != .None do return "the unlock was not confirmed"
			fmt.println("unlocked")
			return
		}

		timeout: u32 = LOCK_RETRY_MS if system.lock == nil else max(u32)
		if unlock_at < math.INF_F64 do timeout = u32(math.ceil((unlock_at - platform.now()) * 1000))
		for &s in screens {
			if !platform.window_wants_frame(s.window) do continue
			if !screen_draw(&s) {
				s.window.damaged = true
				timeout = min(timeout, RETRY_MS)
			}
		}
		free_all(context.temp_allocator)
		platform.wait(&system, timeout)
	}
	return "stopped without unlocking"
}

gpu_open :: proc() -> bool {
	instance := backend.InstanceDesc {
		app_name        = "session_lock",
		loader          = backend.vulkan_loader_linux() or_return,
		extensions      = backend.WAYLAND_INSTANCE_EXTENSIONS[:],
		wayland_display = system.display,
	}
	backend.instance_init(&gpu, instance) or_return
	return backend.device_init(&gpu, {profile = .UI, prefer = .Low_Power})
}

screens_match_outputs :: proc() -> (problem: string) {
	#reverse for &s, i in screens {
		if !s.window.closed do continue
		fmt.println("output", s.output, "gone")
		screen_close(&s)
		ordered_remove(&screens, i)
	}
	for o in system.outputs {
		window, err := platform.window_create_lock(&system, o.id)
		switch err {
		case .None:
		case .Has_Window, .No_Output, .No_Lock:
			continue
		case .Failed:
			return "cannot make a lock window"
		}
		surface, surface_ok := backend.surface_create_wayland(&gpu, system.display, window.surface)
		if !surface_ok do return "cannot create a Vulkan surface"
		platform.window_show(window, activate = true)
		append(&screens, Screen{output = o.id, window = window, surface = surface})
	}
	return
}

screen_draw :: proc(s: ^Screen) -> (drawn: bool) {
	w := s.window
	events, _ := platform.window_begin_frame(w)
	for event in events {
		if key, is_key := event.(input.Key_Event); is_key && key.down do fmt.println("key", key.key)
	}
	if len(s.swapchain.images) == 0 {
		desc := backend.SwapchainDesc {
			width        = u32(w.client.x),
			height       = u32(w.client.y),
			format       = FORMAT,
			present_mode = .Fifo,
			direct       = true,
		}
		s.swapchain = backend.swapchain_create(&gpu, s.surface, desc) or_return
	}
	cmd := backend.frame_begin(&gpu, &s.swapchain, u32(w.client.x), u32(w.client.y)) or_return
	color := backend.AttachmentInfo {
		image = backend.frame_backbuffer(&s.swapchain),
	}
	backend.end_render_pass(backend.begin_render_pass(cmd, {color = color, clear_color = COLOR, load_op = .Clear}))
	platform.window_present(w, backend.frame_end_direct, &gpu, &s.swapchain, cmd) or_return
	fmt.println("output", s.output, "drawn at", w.client)
	return true
}

screen_close :: proc(s: ^Screen) {
	backend.device_wait_idle(&gpu)
	if len(s.swapchain.images) > 0 do backend.swapchain_destroy(&gpu, &s.swapchain)
	backend.surface_destroy(&gpu, s.surface)
	platform.window_destroy(s.window)
}

screens_destroy :: proc() {
	for &s in screens do screen_close(&s)
	delete(screens)
}

stop :: proc "c" (_: posix.Signal) {
	stopped = true
	platform.wake(&system)
}
