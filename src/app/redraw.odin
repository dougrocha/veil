package main

import "core:time"

import gfx "veil:graphics"

// Long enough for the stats overlay to fill its averaging window and show it.
SETTLE_TIME :: time.Second
// On a slow GPU the time alone could pass in one frame. Later frames recreate a suboptimal swapchain and release
// what the frames in flight still used.
SETTLE_FRAMES :: 4
#assert(SETTLE_TIME > time.Duration(gfx.STATS_WINDOW_SECONDS * f64(time.Second)))

// Decides when the loop may slow down: some time and some frames after the last change.
Redraw :: struct {
	changed_at: time.Tick,
	frames:     int,
	skipped:    bool,
}

redraw_request :: proc(r: ^Redraw, now: time.Tick) {
	r^ = {
		changed_at = now,
	}
}

// A skipped frame is tried again until one is drawn, and then the frames count from there.
redraw_frame :: proc(r: ^Redraw, drawn: bool) {
	r.frames = r.frames + 1 if drawn else 0
	r.skipped = !drawn
}

// A window collapsed to its title bar skips every frame, so it settles by time alone.
redraw_settled :: proc(r: Redraw, now: time.Tick) -> bool {
	return (r.skipped || r.frames >= SETTLE_FRAMES) && time.tick_diff(r.changed_at, now) >= SETTLE_TIME
}
