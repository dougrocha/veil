package platform

import "core:math"
import "core:time"

import "../input"

System_Look :: input.Look

DEFAULT_ACCENT :: [4]u8{0x00, 0x78, 0xD4, 0xFF}

now :: proc "contextless" () -> f64 {
	return time.duration_seconds(time.tick_diff(time.Tick{}, time.tick_now()))
}

Window_Kind :: enum u8 {
	Main,
	Panel,
}

Window_Desc :: struct {
	title:      string,
	kind:       Window_Kind,
	size:       [2]i32,
	min_size:   [2]i32,
	position:   Maybe([2]i32),
	icon:       u16,
	background: bool,
	on_tick:    proc(user: rawptr),
	user:       rawptr,
}

Hit :: enum u8 {
	Client,
	Caption,
	Minimize,
	Maximize,
	Close,
}

Hit_Rect :: struct {
	rect: [4]i32,
	hit:  Hit,
}

dp_to_px :: proc(dp: [2]i32, dpi: u32) -> [2]i32 {
	return {
		i32(math.round(f32(dp.x) * f32(dpi) / 96)),
		i32(math.round(f32(dp.y) * f32(dpi) / 96)),
	}
}

caption_hit :: proc(height: i32, rects: []Hit_Rect, pt: [2]i32) -> Hit {
	#reverse for r in rects {
		low := r.rect.xy
		high := low + r.rect.zw
		if pt.x >= low.x && pt.y >= low.y && pt.x < high.x && pt.y < high.y do return r.hit
	}
	return .Caption if pt.y >= 0 && pt.y < height else .Client
}

Click_Tracker :: struct {
	button: input.Mouse_Button,
	pos:    [2]i32,
	time:   u32,
	count:  u8,
}

click_track :: proc(
	t: ^Click_Tracker,
	button: input.Mouse_Button,
	pos: [2]i32,
	time_ms: u32,
	max_ms: u32,
	slop: [2]i32,
) -> u8 {
	near := abs(pos.x - t.pos.x) <= slop.x / 2 && abs(pos.y - t.pos.y) <= slop.y / 2
	soon := time_ms - t.time <= max_ms
	if t.count > 0 && t.button == button && near && soon && t.count < 3 {
		t.count += 1
	} else {
		t.count = 1
	}
	t.button = button
	t.pos = pos
	t.time = time_ms
	return t.count
}
