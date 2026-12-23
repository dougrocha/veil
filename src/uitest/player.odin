package uitest

import "base:runtime"
import "core:fmt"
import "core:path/filepath"
import "core:time"

import "../input"

FRAME_STEP :: 16 * time.Millisecond
ANIMATION_LIMIT :: 10 * time.Second
LOADING_LIMIT :: 30 * time.Second
LOADING_POLL :: time.Millisecond

Activity :: enum u8 {
	Settled,
	Animating,
	Loading,
}

Frame :: struct {
	activity: Activity,
	drawn:    bool,
	cpu:      time.Duration,
}

View :: struct {
	size:  [2]f32,
	nodes: []Node,
}

Usage :: struct {
	gpu_bytes:         i64,
	gpu_budget_bytes:  i64,
	validation_errors: int,
}

Host :: struct {
	user:    rawptr,
	frame:   proc(user: rawptr, events: []input.Event, dt: time.Duration) -> Frame,
	resize:  proc(user: rawptr, size: [2]f32),
	rescale: proc(user: rawptr, scale: f32),
	theme:   proc(user: rawptr, dark: bool),
	view:    proc(user: rawptr) -> View,
	capture: proc(user: rawptr, allocator := context.allocator) -> Bitmap,
	idle:    proc(user: rawptr, window: time.Duration) -> (frames: int),
	usage:   proc(user: rawptr) -> Usage,
}

Failure :: struct {
	loc:     runtime.Source_Code_Location,
	message: string,
}

Scenario :: proc(p: ^Player)

// After the first failure every action does nothing.
Player :: struct {
	host:          Host,
	failure:       Maybe(Failure),
	out_dir:       string,
	loading_limit: time.Duration,
	allocator:     runtime.Allocator,
	shots:         int,
	settled_once:  bool,
	warm_frames:   int,
	frame_times:   [dynamic]time.Duration,
}

fail :: proc(p: ^Player, loc: runtime.Source_Code_Location, format: string, args: ..any) {
	if p.failure != nil do return
	p.failure = Failure{loc, fmt.aprintf(format, ..args, allocator = p.allocator)}
}

step :: proc(p: ^Player) {
	if p.failure == nil do send(p, nil)
}

resize :: proc(p: ^Player, width, height: f32) {
	if p.failure != nil do return
	p.host.resize(p.host.user, {width, height})
	send(p, nil)
}

rescale :: proc(p: ^Player, scale: f32) {
	if p.failure != nil do return
	p.host.rescale(p.host.user, scale)
	send(p, nil)
}

theme :: proc(p: ^Player, dark: bool) {
	if p.failure != nil do return
	p.host.theme(p.host.user, dark)
	send(p, nil)
}

wait :: proc(p: ^Player, loc := #caller_location) {
	if p.failure != nil do return
	if problem := settle(p); problem != "" do fail(p, loc, "%s", problem)
}

click :: proc(p: ^Player, target: Selector, loc := #caller_location) {
	pos, ok := move_onto(p, target, loc)
	if !ok do return
	send(p, {input.Mouse_Event{pos = pos, down = true, clicks = 1}})
	send(p, {input.Mouse_Event{pos = pos, clicks = 1}})
}

wheel :: proc(p: ^Player, target: Selector, delta: [2]f32, loc := #caller_location) {
	pos, ok := move_onto(p, target, loc)
	if !ok do return
	send(p, {input.Wheel_Event{pos = pos, delta = delta}})
}

key :: proc(p: ^Player, key: input.Key) {
	if p.failure != nil do return
	send(p, {input.Key_Event{key = key, down = true}})
	send(p, {input.Key_Event{key = key}})
}

focus :: proc(p: ^Player, focused: bool) {
	if p.failure != nil do return
	send(p, {input.Focus_Event{focused = focused}})
}

leave :: proc(p: ^Player) {
	if p.failure != nil do return
	send(p, {input.Mouse_Leave{}})
}

expect :: proc(p: ^Player, target: Selector, loc := #caller_location) {
	if p.failure != nil do return
	nodes := p.host.view(p.host.user).nodes
	if len(find_nodes(nodes, target)) > 0 do return
	fail(p, loc, "expected %s, got %s", selector_text(target), describe_nearest(nodes, target))
}

expect_count :: proc(p: ^Player, target: Selector, count: int, loc := #caller_location) {
	if p.failure != nil do return
	nodes := p.host.view(p.host.user).nodes
	found := find_nodes(nodes, target)
	if len(found) == count do return
	got :=
		fmt.tprintf("%d: %s", len(found), describe_nodes(found)) if len(found) > 0 else describe_nearest(nodes, target)
	fail(p, loc, "expected %d of %s, got %s", count, selector_text(target), got)
}

shot :: proc(p: ^Player, name: string, loc := #caller_location) {
	if p.failure != nil do return
	got := p.host.capture(p.host.user, context.allocator)
	defer bitmap_destroy(&got)
	if !bitmap_valid(got) {
		fail(p, loc, "expected an RGBA capture, got %dx%d with %d bytes", got.width, got.height, len(got.pixels))
		return
	}
	if bitmap_flat(got) {
		fail(p, loc, "expected something on screen, got one flat color")
		return
	}
	path := filepath.join({p.out_dir, fmt.tprintf("%s.png", name)}, context.temp_allocator) or_else ""
	if !write_png(path, got) {
		fail(p, loc, "expected to write %s", path)
		return
	}
	p.shots += 1
}

@(private)
settle :: proc(p: ^Player) -> (problem: string) {
	animated: time.Duration
	dt: time.Duration
	loading_since: Maybe(time.Tick)
	for {
		frame := send(p, nil, dt)
		switch frame.activity {
		case .Settled:
			if !p.settled_once {
				p.settled_once = true
				p.warm_frames = len(p.frame_times)
			}
			return ""
		case .Animating:
			if animated >= ANIMATION_LIMIT {
				return fmt.tprintf("expected the UI to settle, but it still animates after %v of frame time", animated)
			}
			dt = FRAME_STEP
			animated += dt
			loading_since = nil
		case .Loading:
			dt = 0
			since, was_loading := loading_since.?
			if !was_loading {
				since = time.tick_now()
				loading_since = since
			}
			if time.tick_since(since) >= p.loading_limit {
				return fmt.tprintf("expected the UI to settle, but it still loads after %v", p.loading_limit)
			}
			time.sleep(LOADING_POLL)
		}
	}
}

@(private = "file")
send :: proc(p: ^Player, events: []input.Event, dt: time.Duration = 0) -> Frame {
	frame := p.host.frame(p.host.user, events, dt)
	if frame.drawn do append(&p.frame_times, frame.cpu)
	return frame
}

@(private = "file")
move_onto :: proc(p: ^Player, target: Selector, loc: runtime.Source_Code_Location) -> (pos: [2]f32, ok: bool) {
	if p.failure != nil do return
	view := p.host.view(p.host.user)
	found := find_nodes(view.nodes, target)
	wanted := selector_text(target)
	if len(found) == 0 {
		fail(p, loc, "expected one node %s, got %s", wanted, describe_nearest(view.nodes, target))
		return
	}
	if len(found) > 1 {
		fail(p, loc, "expected one node %s, got %d: %s", wanted, len(found), describe_nodes(found))
		return
	}
	r := found[0].rect
	if r.w <= 0 || r.h <= 0 {
		fail(p, loc, "expected %s to be visible, but its size is %vx%v", wanted, r.w, r.h)
		return
	}
	pos = {r.x + r.w / 2, r.y + r.h / 2}
	if pos.x < 0 || pos.y < 0 || pos.x >= view.size.x || pos.y >= view.size.y {
		fail(
			p,
			loc,
			"expected %s inside the %vx%v window, but its center is at %v,%v",
			wanted,
			view.size.x,
			view.size.y,
			pos.x,
			pos.y,
		)
		return
	}
	send(p, {input.Mouse_Move{pos = pos}})
	return pos, true
}
