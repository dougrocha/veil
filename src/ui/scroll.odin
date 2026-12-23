package ui

import "core:math"

import "../input"

@(private = "file")
WHEEL_CLAIM_SECONDS :: 0.2

@(private = "file")
SCROLL_LEAD :: 1.0 / 60.0

Scroll :: struct {
	tracks:   [2]Track,
	limit:    Vec2,
	view:     Vec2,
	content:  Vec2,
	moved_at: f64,
	used:     bool,
}

scroll_state :: proc(c: ^Context, id: Id) -> ^Scroll {
	return &state_ensure(c, id).scroll
}

scroll_offset :: proc(c: ^Context, id: Id) -> Vec2 {
	s := scroll_state(c, id)
	return {scroll_read(c, s, 0), scroll_read(c, s, 1)}
}

scroll_to :: proc(c: ^Context, id: Id, offset: Vec2, smooth := true) {
	s := scroll_state(c, id)
	for i in 0 ..< 2 do scroll_aim(c, s, i, offset[i], smooth)
}

scroll_by :: proc(c: ^Context, id: Id, delta: Vec2, smooth := true) {
	s := scroll_state(c, id)
	for i in 0 ..< 2 {
		if delta[i] != 0 do scroll_aim(c, s, i, s.tracks[i].target + delta[i], smooth)
	}
}

scroll_reveal :: proc(c: ^Context, id: Id, low, high: f32, axis := 1, margin: f32 = 0, smooth := true) {
	s := scroll_state(c, id)
	target := s.tracks[axis].target
	view := s.view[axis]
	if high + margin > target + view do target = high + margin - view
	if low - margin < target do target = low - margin
	scroll_aim(c, s, axis, target, smooth)
}

@(private = "file")
scroll_aim :: proc(c: ^Context, s: ^Scroll, i: int, offset: f32, smooth: bool) {
	target := clamp(offset, 0, s.limit[i]) if s.used else max(offset, 0)
	if target == s.tracks[i].target do return
	s.moved_at = c.now
	if smooth && !anim_off(c) {
		track_aim(&s.tracks[i], c.now, target, anim_spec(c, ANIM_SCROLL))
		s.tracks[i].start -= SCROLL_LEAD
		c.animating = true
	} else {
		s.tracks[i] = track_at(target)
		if !c.routing do c.rebuild = true
	}
}

@(private)
scroll_shift :: proc(c: ^Context, s: ^Scroll, i: int, delta: f32) {
	t := &s.tracks[i]
	target := clamp(t.target + delta, 0, s.limit[i]) if s.used else max(t.target + delta, 0)
	t.from += target - t.target
	t.target = target
}

@(private)
scroll_read :: proc(c: ^Context, s: ^Scroll, i: int) -> f32 {
	value := track_read(c, &s.tracks[i])
	return clamp(value, 0, s.limit[i]) if s.used else max(value, 0)
}

@(private)
scroll_settle :: proc(c: ^Context, b: ^Box, content, view: Vec2) -> Vec2 {
	if b.state == nil do return {}
	s := &b.state.scroll
	limit := Vec2{max(content.x - view.x, 0), max(content.y - view.y, 0)}
	if .Scroll_X not_in b.flags do limit.x = 0
	if .Scroll_Y not_in b.flags do limit.y = 0
	if limit != s.limit || view != s.view do c.rebuild = true
	s.limit = limit
	s.view = view
	s.content = content
	s.used = true
	offset: Vec2
	for i in 0 ..< 2 {
		if s.tracks[i].target > limit[i] do s.tracks[i] = track_at(limit[i])
		offset[i] = math.round(scroll_read(c, s, i))
	}
	return offset
}

@(private)
scroll_reveal_box :: proc(c: ^Context, b: ^Box) {
	margin := px(c, c.theme.metrics.focus_ring_offset + c.theme.metrics.focus_ring_width)
	r := b.rect
	for up := b.parent; up != nil; up = up.parent {
		for i in 0 ..< 2 {
			flag: Flag = .Scroll_X if i == 0 else .Scroll_Y
			if flag not_in up.flags || up.state == nil do continue
			s := &up.state.scroll
			inner := box_inner(c, up)
			top := inner.x if i == 0 else inner.y
			now := math.round(scroll_read(c, s, i))
			low := (r.x if i == 0 else r.y) - top + now
			scroll_reveal(c, up.id, low, low + (r.w if i == 0 else r.h), i, margin)
			moved := now - s.tracks[i].target
			if i == 0 do r.x += moved
			else do r.y += moved
		}
	}
}

@(private)
wheel_route :: proc(c: ^Context, e: input.Wheel_Event) {
	delta := Vec2(e.delta)
	if delta == {} do return // a bare stop
	if .Shift in e.mods && delta.x == 0 do delta = {-delta.y, 0}
	move := Vec2{delta.x, -delta.y}
	target := wheel_target(c, move, c.wheel_owner if c.wheel_until > c.now else 0)
	if target == nil do return
	c.wheel_owner = target.id
	c.wheel_until = c.now + WHEEL_CLAIM_SECONDS
	notch := px(c, c.theme.metrics.wheel_step)
	if .Wheel in target.flags {
		target.now.wheel += delta / notch if e.unit == .Pixels else delta
		return
	}
	step := wheel_axis(target, move) * (1 if e.unit == .Pixels else notch)
	if !e.precise {
		scroll_by(c, target.id, step)
		return
	}
	for i in 0 ..< 2 do scroll_shift(c, &target.scroll, i, step[i])
	target.scroll.moved_at = c.now
}

@(private = "file")
wheel_target :: proc(c: ^Context, move: Vec2, claimed: Id) -> ^State {
	if s, found := c.states[claimed]; found && s.built + 1 >= c.build do return s
	fallback: ^State
	for id in c.chain {
		s, found := c.states[id]
		if !found || s.disabled do continue
		if .Wheel in s.flags do return s
		if s.flags & {.Scroll_X, .Scroll_Y} == {} || s.scroll.limit == {} do continue
		if fallback == nil do fallback = s
		if wheel_has_room(s, move) do return s
	}
	return fallback
}

@(private = "file")
wheel_axis :: proc(s: ^State, move: Vec2) -> Vec2 {
	return {move.y, 0} if .Scroll_Y not_in s.flags && move.x == 0 else move
}

@(private = "file")
wheel_has_room :: proc(s: ^State, move: Vec2) -> bool {
	along := wheel_axis(s, move)
	for i in 0 ..< 2 {
		target := s.scroll.tracks[i].target
		if along[i] > 0 && target < s.scroll.limit[i] do return true
		if along[i] < 0 && target > 0 do return true
	}
	return false
}
