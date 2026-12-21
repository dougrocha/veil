package ui

import "core:math"

Curve :: enum u8 {
	Ease_Out,
	Ease_In_Out,
	Linear,
	Spring,
}

Anim_Spec :: struct {
	seconds: f32,
	curve:   Curve,
}

ANIM_FAST :: Anim_Spec{0.08, .Ease_Out}
ANIM_NORMAL :: Anim_Spec{0.14, .Ease_Out}
ANIM_SLOW :: Anim_Spec{0.24, .Ease_In_Out}
ANIM_SPRING :: Anim_Spec{0.36, .Spring}
ANIM_ENTER :: Anim_Spec{0.13, .Ease_Out}
ANIM_EXIT :: Anim_Spec{0.1, .Linear}
ANIM_SCROLL :: Anim_Spec{0.32, .Spring}

@(private)
HOVER_IN :: Anim_Spec{0.06, .Ease_Out}

@(private)
HOVER_OUT :: Anim_Spec{0.12, .Ease_Out}

@(private = "file")
SPRING_REST :: 10

Track :: struct {
	from:     f32,
	velocity: f32,
	target:   f32,
	start:    f64,
	seconds:  f32,
	curve:    Curve,
}

@(private)
Channel_Key :: struct {
	id:      Id,
	channel: u32,
}

@(private)
Channel :: struct {
	track: Track,
	built: u64,
}

track_at :: proc(value: f32) -> Track {
	return {from = value, target = value}
}

track_value :: proc(t: Track, now: f64) -> f32 {
	elapsed := f32(max(now - t.start, 0))
	if elapsed >= t.seconds do return t.target
	k := elapsed / t.seconds
	switch t.curve {
	case .Ease_Out:
		r := 1 - k
		return t.from + (t.target - t.from) * (1 - r * r * r)
	case .Ease_In_Out:
		return t.from + (t.target - t.from) * (k * k * (3 - 2 * k))
	case .Linear:
		return t.from + (t.target - t.from) * k
	case .Spring:
		w := SPRING_REST / t.seconds
		a := t.from - t.target
		b := t.velocity + w * a
		return t.target + (a + b * elapsed) * math.exp(-w * elapsed)
	}
	return t.target
}

track_velocity :: proc(t: Track, now: f64) -> f32 {
	elapsed := f32(max(now - t.start, 0))
	if t.curve != .Spring || elapsed >= t.seconds do return 0
	w := SPRING_REST / t.seconds
	a := t.from - t.target
	b := t.velocity + w * a
	return (b - w * (a + b * elapsed)) * math.exp(-w * elapsed)
}

track_moving :: proc(t: Track, now: f64) -> bool {
	return now - t.start < f64(t.seconds)
}

track_aim :: proc(t: ^Track, now: f64, target: f32, spec: Anim_Spec) {
	if t.target == target do return
	t^ = {
		from     = track_value(t^, now),
		velocity = track_velocity(t^, now),
		target   = target,
		start    = now,
		seconds  = spec.seconds,
		curve    = spec.curve,
	}
}

anim_off :: proc(c: ^Context) -> bool {
	return c.frame.reduce_motion || c.theme.motion.disabled || c.theme.motion.speed <= 0
}

anim_spec :: proc(c: ^Context, spec: Anim_Spec) -> Anim_Spec {
	if anim_off(c) do return {}
	return {spec.seconds / c.theme.motion.speed, spec.curve}
}

track_step :: proc(c: ^Context, t: ^Track, target: f32, spec: Anim_Spec) -> f32 {
	track_aim(t, c.now, target, anim_spec(c, spec))
	return track_read(c, t)
}

track_read :: proc(c: ^Context, t: ^Track) -> f32 {
	if anim_off(c) do t^ = track_at(t.target)
	if track_moving(t^, c.now) do c.animating = true
	return track_value(t^, c.now)
}

anim :: proc(
	c: ^Context,
	id: Id,
	target: f32,
	spec := ANIM_FAST,
	channel: u32 = 0,
	from: Maybe(f32) = nil,
) -> f32 {
	entry := channel_touch(c, id, channel, from.? or_else target)
	return track_step(c, &entry.track, target, spec)
}

timeline_start :: proc(c: ^Context, id: Id, seconds: f32, channel: u32 = 0) {
	entry := channel_touch(c, id, channel, 0)
	entry.track = track_at(0)
	track_step(c, &entry.track, 1, {seconds, .Linear})
}

timeline :: proc(c: ^Context, id: Id, channel: u32 = 0) -> (t: f32, running: bool) {
	entry, found := &c.channels[{id, channel}]
	if !found do return 0, false
	entry.built = c.build
	t = track_read(c, &entry.track)
	return t, track_moving(entry.track, c.now)
}

keep_animating :: proc(c: ^Context) {
	c.ambient = true
}

wake :: proc(c: ^Context, at: f64) {
	c.wake_at = min(c.wake_at, at)
}

@(private = "file")
channel_touch :: proc(c: ^Context, id: Id, channel: u32, initial: f32) -> ^Channel {
	key := Channel_Key{id, channel}
	if key not_in c.channels do c.channels[key] = {
		track = track_at(initial),
	}
	entry := &c.channels[key]
	entry.built = c.build
	return entry
}
