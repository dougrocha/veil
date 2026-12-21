package uitest

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "core:thread"
import "core:time"

import "../input"

FADE :: 160 * time.Millisecond
NOTICE_LIFE :: 2 * time.Second
LOAD_FRAMES :: 5
ROW_HEIGHT :: 20

@(private = "file")
FAKE_COMMANDS := [?]Command_Spec{{"drop", "drop FILE", 1, 1}}

@(private = "file", thread_local)
fake_cpu: time.Duration

@(private = "file")
Fake :: struct {
	size:         [2]f32,
	scale:        f32,
	dark:         bool,
	query:        [dynamic]u8,
	preedit:      string,
	focused:      string,
	notice:       string,
	notice_age:   time.Duration,
	rows:         int,
	selected:     int,
	loading:      int,
	pointer:      [2]f32,
	pressed:      string,
	split:        f32,
	scroll:       f32,
	dropped:      string,
	window_focus: bool,
	dirty:        bool,
	events:       [dynamic]input.Event,
	nodes:        [dynamic]Node,
	spins:        bool,
	hangs:        bool,
	frame_cpu:    time.Duration,
	first_cpu:    time.Duration,
	work:         proc(),
	frames:       int,
	idle_frames:  int,
	idle_burn:    time.Duration,
	usage:        Usage,
}

@(private = "file")
fake_new :: proc() -> ^Fake {
	f := new(Fake)
	f.size = {300, 200}
	f.scale = 1
	f.rows = 2
	f.selected = -1
	f.split = 150
	f.window_focus = true
	f.dirty = true
	f.frame_cpu = time.Millisecond
	f.first_cpu = 50 * time.Millisecond
	f.usage = {
		gpu_bytes        = 10,
		gpu_budget_bytes = 20,
	}
	fake_layout(f)
	return f
}

@(private = "file")
fake_host :: proc(f: ^Fake) -> Host {
	return {
		user = f,
		commands = FAKE_COMMANDS[:],
		frame = fake_frame,
		resize = proc(user: rawptr, size: [2]f32) {(^Fake)(user).size = size},
		rescale = proc(user: rawptr, scale: f32) {(^Fake)(user).scale = scale},
		theme = proc(user: rawptr, dark: bool) {(^Fake)(user).dark = dark},
		view = proc(user: rawptr) -> View {
			f := (^Fake)(user)
			return {f.size * f.scale, f.scale, f.nodes[:]}
		},
		capture = fake_capture,
		idle = proc(user: rawptr, window: time.Duration) -> int {
			f := (^Fake)(user)
			fake_cpu += f.idle_burn
			return f.idle_frames
		},
		usage = proc(user: rawptr) -> Usage {return (^Fake)(user).usage},
		command = proc(user: rawptr, name: string, args: []string) -> Problem {
			f := (^Fake)(user)
			if !strings.has_suffix(args[0], ".png") do return fmt.tprintf("expected a .png file, got %s", args[0])
			f.dropped = strings.clone(args[0])
			f.loading = LOAD_FRAMES
			return nil
		},
	}
}

@(private = "file")
fake_layout :: proc(f: ^Fake) {
	context.allocator = context.temp_allocator
	clear(&f.nodes)
	put :: proc(f: ^Fake, n: Node) {
		n := n
		n.rect = {n.rect.x * f.scale, n.rect.y * f.scale, n.rect.w * f.scale, n.rect.h * f.scale}
		if n.id != "" && n.id == f.focused do n.flags += {.Focused}
		append(&f.nodes, n)
	}
	put(f, {role = "window", name = "Fake", rect = {0, 0, f.size.x, f.size.y}})
	put(f, {role = "textbox", id = "search", name = "Search", text = strings.clone(string(f.query[:])), rect = {10, 10, 100, 20}, depth = 1})
	put(f, {role = "button", id = "copy", name = "Copy", rect = {10, 40, 60, 20}, depth = 1})
	put(f, {role = "button", id = "folded", name = "Folded", rect = {10, 70, 0, 0}, depth = 1})
	put(f, {role = "button", id = "far", name = "Far", rect = {900, 70, 20, 20}, depth = 1})
	put(f, {role = "splitter", id = "split", text = fmt.aprintf("%.0f", f.split), rect = {f.split, 0, 4, f.size.y}, depth = 1})
	put(f, {role = "list", id = "rows", text = fmt.aprintf("%.0f", f.scroll), rect = {160, 0, 100, 100}, depth = 1})
	for i in 0 ..< f.rows {
		flags: Node_Flags = {.Selected} if i == f.selected else {}
		y := f32(i * ROW_HEIGHT)
		put(f, {role = "row", name = fmt.aprintf("cat-%02d", i + 1), rect = {160, y, 100, ROW_HEIGHT}, depth = 2, flags = flags})
	}
	if f.notice != "" do put(f, {role = "status", name = "Notice", text = f.notice, rect = {10, 170, 100, 20}, depth = 1})
}

@(private = "file")
fake_hit :: proc(f: ^Fake, pos: [2]f32) -> Node {
	#reverse for n in f.nodes {
		if pos.x >= n.rect.x && pos.x < n.rect.x + n.rect.w && pos.y >= n.rect.y && pos.y < n.rect.y + n.rect.h do return n
	}
	return {}
}

@(private = "file")
fake_copy :: proc(f: ^Fake) {
	f.notice = "Copied cat-01"
	f.notice_age = 0
}

@(private = "file")
fake_frame :: proc(user: rawptr, events: []input.Event, dt: time.Duration) -> Frame {
	context.allocator = context.temp_allocator
	f := (^Fake)(user)
	if len(events) > 0 do f.dirty = true
	for event in events {
		if text, is_text := event.(input.Text_Event); is_text {
			append(&f.events, input.Text_Event{text = strings.clone(text.text)})
		} else {
			append(&f.events, event)
		}
		#partial switch e in event {
		case input.Mouse_Move:
			if f.pressed == "split" do f.split += (e.pos.x - f.pointer.x) / f.scale
			f.pointer = e.pos
		case input.Mouse_Event:
			hit := fake_hit(f, e.pos)
			if e.down {
				f.pressed = hit.id
				f.focused = hit.id
				if hit.role == "row" {
					f.selected = int(hit.name[len(hit.name) - 1] - '1')
					if e.clicks == 2 do fake_copy(f)
				}
			} else {
				if hit.id == "copy" && f.pressed == "copy" do fake_copy(f)
				f.pressed = ""
			}
		case input.Wheel_Event:
			f.scroll -= e.delta.y
		case input.Text_Event:
			if f.focused == "search" do append(&f.query, e.text)
		case input.Ime_Event:
			f.preedit = strings.clone(e.text)
		case input.Key_Event:
			if e.down && e.key == .C && e.mods == {.Ctrl} do fake_copy(f)
			if e.down && e.key == .Backspace && len(f.query) > 0 do pop(&f.query)
		case input.Focus_Event:
			f.window_focus = e.focused
		}
	}
	activity := Activity.Settled
	if f.notice != "" {
		f.notice_age += dt
		if f.notice_age < FADE do activity = .Animating
		if f.notice_age >= NOTICE_LIFE do f.notice = ""
		if dt > 0 do f.dirty = true
	}
	if f.spins do activity = .Animating
	if f.loading > 0 {
		f.loading -= 1
		if f.loading == 0 do f.rows += 1
		activity = .Loading if f.loading > 0 else .Animating
	}
	if f.hangs do activity = .Loading
	fake_layout(f)
	drawn := f.dirty
	f.dirty = false
	if drawn do f.frames += 1
	cpu := f.first_cpu if f.frames == 1 else f.frame_cpu
	if drawn && f.work != nil {
		started := thread_cpu()
		f.work()
		cpu = thread_cpu() - started
	}
	return {activity, drawn, cpu}
}

@(private = "file")
fake_capture :: proc(user: rawptr, allocator := context.allocator) -> Bitmap {
	f := (^Fake)(user)
	b := Bitmap {
		width  = int(f.size.x * f.scale),
		height = int(f.size.y * f.scale),
	}
	b.pixels = make([]u8, b.width * b.height * 4, allocator)
	fill :: proc(b: Bitmap, r: Rect, color: [4]u8) {
		color := color
		for y in max(int(r.y), 0) ..< min(int(r.y + r.h), b.height) {
			for x in max(int(r.x), 0) ..< min(int(r.x + r.w), b.width) do copy(b.pixels[(y * b.width + x) * 4:], color[:])
		}
	}
	for n in f.nodes {
		shade := u8(40 + n.depth * 60 + len(n.text) * 3) if f.dark else u8(250 - n.depth * 60 - len(n.text) * 3)
		if .Selected in n.flags do shade += 20
		fill(b, n.rect, {shade, shade, 90, 255})
	}
	if f.notice != "" {
		alpha := u8(min(f.notice_age, FADE) * 200 / FADE)
		fill(b, {10 * f.scale, 170 * f.scale, 100 * f.scale, 20 * f.scale}, {alpha, 255, alpha, 255})
	}
	return b
}

@(private = "file")
Bench :: struct {
	root:    string,
	options: Options,
}

@(private = "file")
bench_make :: proc(t: ^testing.T) -> Bench {
	root, err := os.make_directory_temp("", "veil-uitest-*", context.allocator)
	testing.expect(t, err == nil)
	out, _ := os.join_path({root, "out", "smoke"}, context.allocator)
	return {root, {out_dir = out, idle_window = time.Millisecond, cpu_clock = proc() -> time.Duration {return fake_cpu}}}
}

@(private = "file")
SMOKE :: `size 300 200
scale 1.5
theme dark
wait
click id:search
type cat 1
expect id:search text:"cat 1" focused:yes
key Backspace
expect id:search text:"cat "
click id:copy
wait
expect name:"Notice" text:"Copied cat-01"
shot copied
tree copied
tick 2000
expect name:"Notice" count:0
drop C:\pictures\dog.png
wait
expect role:row count:3
double-click role:row nth:2
expect role:row selected:yes name:"cat-02"
tick 80
shot fading
wheel id:rows 0 -3
expect id:rows text:"3"
drag id:split by -40 0
expect id:split text:"110"
drag id:split to id:copy
expect id:split text:"38"
`

@(private = "file")
expect_failure :: proc(t: ^testing.T, r: Report, line: int, message: string, loc := #caller_location) {
	for f in r.failures {
		if f.line == line && strings.contains(f.message, message) do return
	}
	testing.expectf(t, false, "no failure on line %d with %q in %v", line, message, r.failures, loc = loc)
}

@(test)
runner_plays_a_script :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	b := bench_make(t)
	defer os.remove_all(b.root)

	script, _ := os.join_path({b.root, "smoke.kscript"}, context.allocator)
	testing.expect(t, os.write_entire_file(script, SMOKE) == nil)
	f := fake_new()
	passed := run(script, fake_host(f), b.options)
	testing.expectf(t, report_passed(passed), "%v", passed.failures)
	testing.expect_value(t, passed.name, "smoke")
	testing.expect_value(t, passed.steps, 29)
	testing.expect_value(t, passed.shots, 2)
	testing.expect_value(t, passed.trees, 1)
	testing.expect_value(t, f.dropped, `C:\pictures\dog.png`)

	for file in ([]string{"copied.png", "copied.txt", "fading.png"}) {
		path, _ := os.join_path({b.options.out_dir, file}, context.allocator)
		testing.expectf(t, os.exists(path), "%s is written", file)
	}

	stats_path, _ := os.join_path({b.options.out_dir, STATS_FILE}, context.allocator)
	data, _ := os.read_entire_file(stats_path, context.allocator)
	value, parse_err := json.parse(data)
	testing.expectf(t, parse_err == nil, "stats.json: %s", string(data))
	object := value.(json.Object)
	testing.expect_value(t, len(object), 7)
	testing.expect_value(t, object["p99_frame_ms"].(json.Float), 1.0)
	testing.expect_value(t, object["worst_frame_ms"].(json.Float), 1.0)
	testing.expect_value(t, object["gpu_budget_bytes"].(json.Float), 20.0)
}

@(test)
runner_errors_name_line_and_expectation :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	b := bench_make(t)
	defer os.remove_all(b.root)
	b.options.animation_limit = 200 * time.Millisecond
	b.options.loading_limit = 20 * time.Millisecond
	cases := [?]struct {
		source: string,
		line:   int,
		want:   string,
	} {
		{"wait\nclick name:\"Cpoy\"", 2, `expected one node name:"Cpoy", got none; the tree has role:window name:"Fake"; role:textbox`},
		{"click role:row", 1, `expected one node role:row, got 2 (add nth:N): role:row name:"cat-01"; role:row name:"cat-02"`},
		{"click id:folded", 1, "expected id:folded to be visible, but its size is 0x0"},
		{"hover id:far", 1, "expected id:far inside the 300x200 window, but its center is at 910,80"},
		{"click id:copy\nwait\n\nexpect name:\"Notice\" text:\"Copied dog\"", 4, `expected name:"Notice" text:"Copied dog", got role:status name:"Notice" text:"Copied cat-01"`},
		{"expect role:row count:3", 1, `expected 3 of role:row, got 2: role:row`},
		{"expect role:row selected:yes", 1, `expected role:row selected:yes, got role:row name:"cat-01"; role:row name:"cat-02"`},
		{"release", 1, "expected press before release"},
		{"press id:copy\npress id:copy", 2, "expected release before another press"},
		{"commit x", 1, "expected compose before commit"},
		{"wait\ndrop notes.txt", 2, "expected a .png file, got notes.txt"},
		{"wait\nsize 5", 2, "expected `size WIDTH HEIGHT`, got `size 5`"},
	}
	for c in cases {
		r := run_source("bad", c.source, fake_host(fake_new()), b.options)
		testing.expectf(t, len(r.failures) == 1, "%q gave %v", c.source, r.failures)
		testing.expect(t, !r.measured)
		expect_failure(t, r, c.line, c.want)
	}

	spinning := fake_new()
	spinning.spins = true
	expect_failure(t, run_source("spin", "tick 5\nwait", fake_host(spinning), b.options), 2, "it still animates after")
	hanging := fake_new()
	hanging.hangs = true
	expect_failure(t, run_source("hang", "wait", fake_host(hanging), b.options), 1, "it still loads after 20ms")

	expect_failure(t, run_source("empty", "\n\n", fake_host(fake_new()), b.options), 0, "expected at least one command")
	expect_failure(t, run("no-such.kscript", fake_host(fake_new()), b.options), 0, "expected a script at no-such.kscript")
}

@(test)
runner_gates :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	b := bench_make(t)
	defer os.remove_all(b.root)
	f := fake_new()
	f.idle_frames = 3
	f.idle_burn = 40 * time.Millisecond
	f.frame_cpu = 9 * time.Millisecond
	f.usage = {
		gpu_bytes         = 30,
		gpu_budget_bytes  = 20,
		validation_errors = 1,
	}
	r := run_source("gates", "wait\nclick id:copy", fake_host(f), b.options)
	testing.expect_value(t, len(r.failures), 5)
	expect_failure(t, r, 0, "expected 0 frames while idle, got 3")
	expect_failure(t, r, 0, "expected under 20 ms CPU while idle, got 40.0")
	expect_failure(t, r, 0, "expected a p99 frame time of at most 4 ms, got 9.00")
	expect_failure(t, r, 0, "expected at most 20 GPU bytes, got 30")
	expect_failure(t, r, 0, "expected 0 validation errors, got 1")
	stats_path, _ := os.join_path({b.options.out_dir, STATS_FILE}, context.allocator)
	testing.expect(t, os.exists(stats_path), "stats.json is written when a gate fails")

	cold := run_source("cold", "click id:copy", fake_host(fake_new()), b.options)
	expect_failure(t, cold, 0, "got 50.00")
}

@(test)
the_frame_gate_counts_work_and_not_waiting :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	b := bench_make(t)
	defer os.remove_all(b.root)
	waits := fake_new()
	waits.work = proc() {time.sleep(10 * time.Millisecond)}
	waited := run_source("waits", "wait\nclick id:copy", fake_host(waits), b.options)
	testing.expectf(t, report_passed(waited), "%v", waited.failures)

	works := fake_new()
	works.work = proc() {
		started := thread_cpu()
		for thread_cpu() - started < 6 * time.Millisecond {}
	}
	worked := run_source("works", "wait\nclick id:copy", fake_host(works), b.options)
	testing.expect_value(t, len(worked.failures), 1)
	expect_failure(t, worked, 0, "expected a p99 frame time of at most 4 ms, got ")
	testing.expect(t, worked.stats.worst_frame_ms >= 6)
}

@(test)
thread_cpu_counts_work :: proc(t: ^testing.T) {
	before := thread_cpu()
	start := time.tick_now()
	for thread_cpu() - before < 20 * time.Millisecond && time.tick_since(start) < 5 * time.Second {}
	testing.expect(t, thread_cpu() - before >= 20 * time.Millisecond)
}

@(test)
percentiles :: proc(t: ^testing.T) {
	samples: [200]time.Duration
	for &s, i in samples do s = time.Duration(200 - i) * time.Millisecond
	testing.expect_value(t, percentile_ms(samples[:], 0.99), 198)
	testing.expect_value(t, percentile_ms(samples[:1], 0.99), 200)
	testing.expect_value(t, percentile_ms(nil, 0.99), 0)
	free_all(context.temp_allocator)
}

@(test)
player_event_sequences :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	cases := [?]struct {
		line: string,
		want: []input.Event,
	} {
		{
			"double-click id:copy",
			{
				input.Mouse_Move{pos = {40, 50}},
				input.Mouse_Event{pos = {40, 50}, down = true, clicks = 1},
				input.Mouse_Event{pos = {40, 50}, clicks = 1},
				input.Mouse_Event{pos = {40, 50}, down = true, clicks = 2},
				input.Mouse_Event{pos = {40, 50}, clicks = 2},
			},
		},
		{
			"key Ctrl+Shift+P",
			{
				input.Key_Event{key = .Ctrl, mods = {.Ctrl}, down = true},
				input.Key_Event{key = .Shift, mods = {.Ctrl, .Shift}, down = true},
				input.Key_Event{key = .P, mods = {.Ctrl, .Shift}, down = true},
				input.Key_Event{key = .P, mods = {.Ctrl, .Shift}},
				input.Key_Event{key = .Shift, mods = {.Ctrl}},
				input.Key_Event{key = .Ctrl},
			},
		},
		{
			"key Slash",
			{input.Key_Event{key = .Slash, down = true}, input.Text_Event{text = "/"}, input.Key_Event{key = .Slash}},
		},
		{
			`type "é\n"`,
			{input.Text_Event{text = "é"}, input.Key_Event{key = .Enter, down = true}, input.Key_Event{key = .Enter}},
		},
		{
			"compose にほ 3",
			{input.Ime_Event{phase = .Begin}, input.Ime_Event{phase = .Update, text = "にほ", cursor = 3}},
		},
		{"commit 日本", {input.Text_Event{text = "日本"}, input.Ime_Event{phase = .End}}},
		{"focus off", {input.Focus_Event{}}},
		{"leave", {input.Mouse_Leave{}}},
	}
	f := fake_new()
	p: Player
	player_init(&p, fake_host(f))
	for c in cases {
		clear(&f.events)
		action, problem := parse_line(c.line)
		testing.expectf(t, problem == nil, "%s: %v", c.line, problem)
		problem = player_execute(&p, action)
		testing.expectf(t, problem == nil, "%s: %v", c.line, problem)
		got, want := fmt.tprint(f.events[:]), fmt.tprint(c.want)
		testing.expectf(t, got == want, "%s\n got %s\nwant %s", c.line, got, want)
	}
	testing.expect_value(t, p.clock, 0)
	player_advance(&p, 40 * time.Millisecond)
	testing.expect_value(t, p.clock, 40 * time.Millisecond)
}

@(test)
runner_frees_what_it_allocates :: proc(t: ^testing.T) {
	f: ^Fake
	b: Bench
	{
		context.allocator = context.temp_allocator
		f = fake_new()
		b = bench_make(t)
	}
	defer os.remove_all(b.root)
	r := run_source("smoke", "wait\nshot a\ntree a\nexpect name:none", fake_host(f), b.options)
	testing.expect_value(t, len(r.failures), 1)
	report_destroy(&r)
}

@(test)
thread_cpu_ignores_sleep_and_other_threads :: proc(t: ^testing.T) {
	busy := thread.create_and_start(proc() {
		start := time.tick_now()
		for time.tick_since(start) < 60 * time.Millisecond {}
	})
	before := thread_cpu()
	time.sleep(60 * time.Millisecond)
	used := thread_cpu() - before
	thread.destroy(busy)
	testing.expectf(t, used < 5 * time.Millisecond, "a sleeping thread was charged %v", used)
}
