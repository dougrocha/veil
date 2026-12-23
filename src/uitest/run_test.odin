package uitest

import "core:fmt"
import "core:image/png"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"
import "core:thread"
import "core:time"

import "../input"

// Logs every host call. Frames play `plays` in order and then repeat `rest`.
@(private = "file")
Fake :: struct {
	t:        ^testing.T,
	log:      strings.Builder,
	nodes:    []Node,
	plays:    [dynamic]Activity,
	rest:     Activity,
	cpu:      time.Duration,
	screen:   Bitmap,
	overruns: bool,
}

@(private = "file")
fake_host :: proc(t: ^testing.T) -> (host: Host, f: ^Fake) {
	f = new(Fake, context.temp_allocator)
	f.t = t
	f.log = strings.builder_make(context.temp_allocator)
	nodes := make([]Node, 14, context.temp_allocator)
	nodes[0] = {"button", "Copy", "", {10, 40, 60, 20}, {}}
	nodes[1] = {"button", "Moved", "", {}, {}}
	nodes[2] = {"row", "cat", "one", {0, 0, 100, 20}, {.Selected}}
	nodes[3] = {"row", "cat", "two", {0, 20, 100, 20}, {}}
	for &n in nodes[4:] do n.role = "li"
	f.nodes = nodes
	f.screen = {2, 3, make([]u8, 24, context.temp_allocator)}
	for &b, i in f.screen.pixels do b = u8(i % 4)
	f.screen.pixels[22] = 9
	host = {
		user = f,
		frame = proc(user: rawptr, events: []input.Event, dt: time.Duration) -> Frame {
			f := (^Fake)(user)
			fmt.sbprintln(&f.log, "frame", dt)
			for e in events do fmt.sbprintln(&f.log, e)
			activity := f.rest
			if len(f.plays) > 0 do activity = pop_front(&f.plays)
			if activity == .Loading do return {activity, false, time.Second}
			return {activity, true, f.cpu}
		},
		resize = proc(user: rawptr, size: [2]f32) {fmt.sbprintln(&(^Fake)(user).log, "resize", size)},
		rescale = proc(user: rawptr, scale: f32) {fmt.sbprintln(&(^Fake)(user).log, "rescale", scale)},
		theme = proc(user: rawptr, dark: bool) {fmt.sbprintln(&(^Fake)(user).log, "dark", dark)},
		view = proc(user: rawptr) -> View {return {{300, 200}, (^Fake)(user).nodes}},
		capture = proc(user: rawptr, allocator := context.allocator) -> Bitmap {
			b := (^Fake)(user).screen
			b.pixels = slice.clone(b.pixels, allocator)
			return b
		},
		idle = proc(user: rawptr, window: time.Duration) -> int {
			f := (^Fake)(user)
			fmt.sbprintln(&f.log, "idle", window)
			start := time.tick_now()
			if f.overruns {
				burn()
				testing.expect(f.t, time.tick_since(start) > 10 * time.Millisecond)
				return 1
			}
			// Neither waiting nor another thread's work counts as idle CPU.
			busy := thread.create_and_start(proc() {
				start := time.tick_now()
				for time.tick_since(start) < 40 * time.Millisecond {}
			})
			time.sleep(40 * time.Millisecond)
			thread.destroy(busy)
			return 0
		},
		usage = proc(user: rawptr) -> Usage {return {21, 20, 1} if (^Fake)(user).overruns else {20, 20, 0}},
	}
	return
}

@(private = "file")
burn :: proc() {
	start, before := time.tick_now(), thread_cpu()
	for thread_cpu() - before < 20 * time.Millisecond && time.tick_since(start) < 900 * time.Millisecond {}
}

@(private = "file")
temp_dir :: proc(t: ^testing.T) -> string {
	dir, err := os.make_directory_temp("", "veil-uitest-*", context.temp_allocator)
	testing.expect(t, err == nil)
	return dir
}

@(test)
a_scenario_drives_the_host_and_passes_at_the_limits :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir := temp_dir(t)
	defer os.remove_all(dir)
	out, _ := os.join_path({dir, "é", "smoke"}, context.allocator)
	host, f := fake_host(t)
	r := run("smoke", proc(p: ^Player) {
		f := (^Fake)(p.host.user)
		burn()
		f.cpu = 50 * time.Millisecond
		resize(p, 320, 240)
		rescale(p, 1.5)
		theme(p, true)
		append(&f.plays, Activity.Animating, Activity.Loading)
		wait(p)
		f.cpu = 4 * time.Millisecond
		click(p, {name = "Copy"})
		f.cpu = time.Millisecond
		wheel(p, {role = "row", text = "two"}, {0, -3})
		key(p, .Enter)
		focus(p, true)
		leave(p)
		step(p)
		append(&f.plays, Activity.Loading)
		wait(p)
		expect(p, {name = "cat", text = "one", on = {.Selected}})
		expect_count(p, {role = "row", on = {.Selected}}, 1)
		expect_count(p, {role = "row", off = {.Selected}}, 1)
		expect_count(p, {name = "Nobody"}, 0)
		shot(p, "copied")
	}, host, {out_dir = out, idle_window = 5 * time.Millisecond})

	testing.expectf(t, report_passed(r), "%v", r.failures)
	testing.expect_value(t, r.name, "smoke")
	testing.expect_value(t, r.shots, 1)
	testing.expect(t, r.measured)
	testing.expect_value(t, r.stats.p99_frame_ms, 4)
	testing.expect_value(t, r.stats.worst_frame_ms, 4)
	log := strings.clone(strings.to_string(f.log))
	want := fmt.tprintln(
		"resize [320, 240]\nframe 0s\nrescale 1.5\nframe 0s\ndark true\nframe 0s",
		"frame 0s\nframe 16ms\nframe 0s\nframe 0s",
		input.Mouse_Move{pos = {40, 50}},
		"frame 0s",
		input.Mouse_Event{pos = {40, 50}, down = true, clicks = 1},
		"frame 0s",
		input.Mouse_Event{pos = {40, 50}, clicks = 1},
		"frame 0s",
		input.Mouse_Move{pos = {50, 30}},
		"frame 0s",
		input.Wheel_Event{pos = {50, 30}, delta = {0, -3}},
		"frame 0s",
		input.Key_Event{key = .Enter, down = true},
		"frame 0s",
		input.Key_Event{key = .Enter},
		"frame 0s",
		input.Focus_Event{focused = true},
		"frame 0s",
		input.Mouse_Leave{},
		"frame 0s\nframe 0s\nframe 0s\nframe 0s\nidle 5ms",
		sep = "\n",
	)
	testing.expect_value(t, log, want)

	path, _ := os.join_path({out, "copied.png"}, context.allocator)
	data, _ := os.read_entire_file(path, context.allocator)
	image, err := png.load_from_bytes(data)
	testing.expectf(t, err == nil, "%s: %v", path, err)
	if err != nil do return
	testing.expect(t, image.width == 2 && image.height == 3 && slice.equal(image.pixels[:], f.screen.pixels))
	testing.expect(t, !write_png(path, {4, 4, nil}))

	r = run("no folder", proc(p: ^Player) {step(p)}, host, {out_dir = path})
	testing.expect(t, len(r.failures) == 1 && !r.measured && strings.to_string(f.log) == log)
	testing.expect_value(t, r.failures[0].message, fmt.tprintf("expected an output folder, got %q", path))
}

// Call this on the line after the action that must fail.
@(private = "file")
failed :: proc(p: ^Player, format: string, args: ..any, loc := #caller_location) {
	t := (^Fake)(p.host.user).t
	got := p.failure.? or_else {}
	testing.expect_value(t, got.message, fmt.tprintf(format, ..args), loc = loc)
	testing.expect_value(t, got.loc.line, loc.line - 1, loc = loc)
	p.failure = nil
}

@(test)
failures_name_the_callers_line_and_what_was_there :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir := temp_dir(t)
	defer os.remove_all(dir)
	host, _ := fake_host(t)
	r := run("bad", proc(p: ^Player) {
		f := (^Fake)(p.host.user)
		click(p, {name = "Cpoy"})
		failed(
			p,
			`expected one node name:"Cpoy", got none; the tree has role:button name:"Copy"; role:button name:"Moved"; role:row name:"cat" text:"one" selected:yes; role:row name:"cat" text:"two"`,
		)
		click(p, {role = "row"})
		failed(
			p,
			`expected one node role:row, got 2: role:row name:"cat" text:"one" selected:yes; role:row name:"cat" text:"two"`,
		)
		for size in ([][2]f32{{0, 5}, {5, 0}}) {
			f.nodes[1].rect = {0, 0, size.x, size.y}
			click(p, {name = "Moved"})
			failed(p, `expected name:"Moved" to be visible, but its size is %vx%v`, size.x, size.y)
		}
		for at in ([][2]f32{{-1, 5}, {5, -1}, {300, 5}, {5, 200}}) {
			f.nodes[1].rect = {at.x - 1, at.y - 1, 2, 2}
			wheel(p, {name = "Moved"}, {0, 1})
			failed(p, `expected name:"Moved" inside the 300x200 window, but its center is at %v,%v`, at.x, at.y)
		}
		expect(p, {name = "Copy", text = "Copied", on = {.Focused}, off = {.Disabled}})
		failed(p, `expected name:"Copy" text:"Copied" disabled:no focused:yes, got role:button name:"Copy"`)
		expect_count(p, {role = "li"}, 9)
		failed(
			p,
			"expected 9 of role:li, got 10: role:li; role:li; role:li; role:li; role:li; role:li; role:li; role:li; and 2 more",
		)
		expect_count(p, {role = "button", text = "Copied"}, 1)
		failed(p, `expected 1 of role:button text:"Copied", got role:button name:"Copy"; role:button name:"Moved"`)
		f.nodes = f.nodes[4:]
		expect(p, {name = "Copy"})
		failed(p, `expected name:"Copy", got none, and no node in the tree has a name`)
		f.rest = .Loading
		wait(p)
		failed(p, "expected the UI to settle, but it still loads after 20ms")
		f.rest = .Animating
		wait(p)
		failed(p, "expected the UI to settle, but it still animates after 10s of frame time")
		path, _ := os.join_path({p.out_dir, "no/such/folder.png"}, context.temp_allocator)
		shot(p, "no/such/folder")
		failed(p, "expected to write %s", path)
		f.screen.pixels[22] = 2
		shot(p, "flat")
		failed(p, "expected something on screen, got one flat color")
		f.screen.pixels = nil
		shot(p, "invalid")
		failed(p, "expected an RGBA capture, got 2x3 with 0 bytes")
		testing.expect_value(f.t, p.shots, 0)
	}, host, {out_dir = dir, loading_limit = 20 * time.Millisecond})

	testing.expect(t, len(r.failures) == 1 && !r.measured)
	want := "after the last step: expected the UI to settle, but it still animates after 10s of frame time"
	testing.expect_value(t, r.failures[0].message, want)
}

@(test)
nothing_runs_after_a_failure_and_the_report_owns_its_memory :: proc(t: ^testing.T) {
	heap := context.allocator
	context.allocator = context.temp_allocator
	dir := temp_dir(t)
	defer os.remove_all(dir)
	host, f := fake_host(t)
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, heap)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	r := run("stop", proc(p: ^Player) {
		step(p)
		shot(p, "early")
		fail(p, #location(), "expected %d pages", 2)
		fail(p, #location(), "a later failure")
		step(p)
		resize(p, 1, 1)
		rescale(p, 2)
		theme(p, true)
		wait(p)
		click(p, {name = "Copy"})
		wheel(p, {name = "Copy"}, {0, 1})
		key(p, .Tab)
		focus(p, false)
		leave(p)
		expect(p, {name = "Nobody"})
		expect_count(p, {role = "row"}, 9)
		shot(p, "late")
	}, host, {out_dir = dir})
	testing.expect(t, len(r.failures) == 1 && !report_passed(r) && !r.measured)
	testing.expect_value(t, r.failures[0].message, "expected 2 pages")
	testing.expect_value(t, r.shots, 1)
	testing.expect_value(t, strings.to_string(f.log), "frame 0s\n")
	report_destroy(&r)
	for _, entry in track.allocation_map do testing.expectf(t, false, "leaked %d bytes from %v", entry.size, entry.location)
}

// Without a wait in the scenario every frame counts, the first ones too.
@(test)
each_gate_fails_when_exceeded :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir := temp_dir(t)
	defer os.remove_all(dir)
	host, f := fake_host(t)
	f.overruns = true
	f.cpu = 9 * time.Millisecond
	r := run("gates", proc(p: ^Player) {
		testing.expect_value((^Fake)(p.host.user).t, p.loading_limit, LOADING_LIMIT)
	}, host, {out_dir = dir})
	testing.expect_value(t, strings.to_string(f.log), "frame 0s\nidle 10s\n")
	want := [?]string {
		"expected 0 frames while idle, got 1",
		"expected under 20 ms CPU while idle, got ",
		"expected a p99 frame time of at most 4 ms, got 9.00",
		"expected at most 20 GPU bytes, got 21",
		"expected 0 validation errors, got 1",
	}
	testing.expect_value(t, len(r.failures), len(want))
	for failure, i in r.failures do testing.expect(t, strings.has_prefix(failure.message, want[i]), failure.message)
}

@(test)
the_printed_report_names_file_line_and_stats :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir := temp_dir(t)
	defer os.remove_all(dir)
	path, _ := os.join_path({dir, "out.txt"}, context.allocator)
	r := Report {
		name     = "tour",
		shots    = 3,
		measured = true,
		stats    = {1, 2.5, 3.25, 4.75, 5, 6, 7},
	}
	file, err := os.create(path)
	testing.expect(t, err == nil)
	stdout := os.stdout
	os.stdout = file
	report_print(r)
	r.measured = false
	append(&r.failures, Failure{{file_path = "tools/gallery/tour.odin", line = 12}, "no row"}, Failure{{}, "too slow"})
	report_print(r)
	os.stdout = stdout
	os.close(file)
	data, _ := os.read_entire_file(path, context.allocator)
	want := `      tour: idle 1 frames, 2.5 ms CPU; p99 3.25 ms, slowest 4.75 ms; GPU 5 of 6 bytes; 7 validation errors
ok    tour: 3 shots, 0 failures
FAIL  tour: tour.odin:12: no row
FAIL  tour: too slow
FAIL  tour: 3 shots, 2 failures
`
	testing.expect_value(t, string(data), want)
}

@(test)
percentiles :: proc(t: ^testing.T) {
	samples: [150]time.Duration
	for &s, i in samples do s = time.Duration(150 - i) * time.Millisecond
	testing.expect_value(t, percentile_ms(samples[:], 0.99), 149)
	testing.expect_value(t, percentile_ms(nil, 0.99), 0)
}
