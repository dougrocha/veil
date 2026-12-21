package ui

import "core:math"
import "core:strings"
import "core:testing"

import "../draw"
import "../input"
import txt "../text"

FRAME :: 1.0 / 60.0
GLYPH :: 6
LINE :: 16

Rig :: struct {
	c:      Context,
	list:   draw.List,
	theme:  Theme,
	size:   Vec2,
	scale:  f32,
	now:    f64,
	active: bool,
	view:   proc(r: ^Rig),
	out:    Frame_Out,
	builds: int,
	sig:    map[string]Signal,
	clicks: map[string]int,
	flags:  map[string]bool,
	texts:  strings.Builder,
	count:  int,
	width:  f32,
	last:   Id,
}

rig_init :: proc(r: ^Rig, view: proc(r: ^Rig), size := Vec2{400, 300}, scale: f32 = 1) {
	init(&r.c, nil)
	r.c.measure = {nil, fake_measure}
	r.theme = theme_make(true)
	r.size = size
	r.scale = scale
	r.now = 10
	r.active = true
	r.view = view
	frame(r)
}

rig_destroy :: proc(r: ^Rig) {
	destroy(&r.c)
	draw.list_destroy(&r.list)
	delete(r.sig)
	delete(r.clicks)
	delete(r.flags)
	strings.builder_destroy(&r.texts)
}

fake_measure :: proc(data: rawptr, str: string, p: txt.Params, spans: []txt.Span) -> Vec2 {
	glyph := GLYPH * p.scale
	line := p.line_height if p.line_height > 0 else LINE * p.scale
	width := glyph * f32(len(str))
	if p.max_width <= 0 || width <= p.max_width do return {width, line}
	if p.wrap == .None do return {min(width, p.max_width), line}
	columns := max(int(p.max_width / glyph), 1)
	lines, at, widest := 1, 0, 0
	rest := str
	for word in strings.split_iterator(&rest, " ") {
		step := len(word) if at == 0 else len(word) + 1
		if at > 0 && at + step > columns {
			lines += 1
			at = 0
			step = len(word)
		}
		at += step
		widest = max(widest, at)
	}
	return {f32(widest) * glyph, f32(lines) * line}
}

frame :: proc(r: ^Rig, events: ..input.Event) -> Frame_Out {
	return frame_at(r, FRAME, ..events)
}

frame_at :: proc(r: ^Rig, dt: f64, events: ..input.Event) -> Frame_Out {
	r.now += dt
	clear(&r.sig)
	pass(r, events, true)
	if r.out.rebuild do pass(r, nil, false)
	free_all(context.temp_allocator)
	return r.out
}

pass :: proc(r: ^Rig, events: []input.Event, again: bool) {
	r.builds += 1
	begin(
		&r.c,
		{
			events = events,
			size = r.size,
			scale = r.scale,
			now = r.now,
			window_active = r.active,
			theme = &r.theme,
			caret_blink_ms = 500,
			again = again,
		},
		&r.list,
	)
	r.view(r)
	r.out = end(&r.c)
}

settle :: proc(r: ^Rig, limit := 120) -> int {
	for i in 0 ..< limit {
		if !r.out.animating && !r.out.rebuild do return i
		frame(r)
	}
	return limit
}

note :: proc(r: ^Rig, key: string, s: Signal) {
	old := r.sig[key]
	merged := s
	merged.pressed ||= old.pressed
	merged.released ||= old.released
	merged.clicked ||= old.clicked
	merged.double_clicked ||= old.double_clicked
	merged.focus_gained ||= old.focus_gained
	merged.focus_lost ||= old.focus_lost
	merged.drag_started ||= old.drag_started
	merged.drag_ended ||= old.drag_ended
	merged.dropped ||= old.dropped
	if s.context_at == nil do merged.context_at = old.context_at
	r.sig[key] = merged
	if s.clicked do r.clicks[key] += 1
}

tile :: proc(r: ^Rig, key: string, width, height: f32, flags := Flags{.Clickable, .Focusable}) -> Signal {
	c := &r.c
	b := box(c, id_root(key), flags)
	b.width, b.height = dip(width), dip(height)
	box_describe(b, .Button, key)
	s := signal(c, b)
	note(r, key, s)
	return s
}

middle :: proc(r: ^Rig, key: string) -> Vec2 {
	rect, _ := rect_of(&r.c, id_root(key))
	return {rect.x + rect.w / 2, rect.y + rect.h / 2}
}

at :: proc(r: ^Rig, key: string) -> Rect {
	rect, _ := rect_of(&r.c, id_root(key))
	return rect
}

move_to :: proc(pos: Vec2) -> input.Event {
	return input.Mouse_Move{pos = pos}
}

press_at :: proc(pos: Vec2, clicks: u8 = 1, button := input.Mouse_Button.Left) -> input.Event {
	return input.Mouse_Event{pos = pos, button = button, down = true, clicks = clicks}
}

release_at :: proc(pos: Vec2, button := input.Mouse_Button.Left) -> input.Event {
	return input.Mouse_Event{pos = pos, button = button, clicks = 1}
}

click :: proc(r: ^Rig, key: string) {
	pos := middle(r, key)
	frame(r, move_to(pos), press_at(pos))
	frame(r, release_at(pos))
}

key :: proc(k: input.Key, mods: input.Mods = {}) -> input.Event {
	return input.Key_Event{key = k, mods = mods, down = true}
}

key_up :: proc(k: input.Key, mods: input.Mods = {}) -> input.Event {
	return input.Key_Event{key = k, mods = mods}
}

typed :: proc(text: string) -> input.Event {
	return input.Text_Event{text = text}
}

expect_rect :: proc(t: ^testing.T, got, want: Rect, loc := #caller_location) {
	testing.expect_value(t, got, want, loc)
}

expect_whole :: proc(t: ^testing.T, r: Rect, loc := #caller_location) {
	for v in ([4]f32{r.x, r.y, r.w, r.h}) do testing.expect(t, v == math.round(v), "not on a pixel", loc = loc)
}
