package main

import "core:testing"
import "core:time"

import gfx "veil:graphics"

@(test)
test_redraw_settles_after_time_and_frames :: proc(t: ^testing.T) {
	r: Redraw
	start := time.tick_now()
	redraw_request(&r, start)
	later := time.tick_add(start, SETTLE_TIME)

	testing.expect(t, !redraw_settled(r, later), "one slow frame isn't enough")
	r.frames = SETTLE_FRAMES
	testing.expect(t, !redraw_settled(r, time.tick_add(start, SETTLE_TIME - 1)), "many fast frames aren't enough")
	testing.expect(t, redraw_settled(r, later))

	redraw_request(&r, later)
	testing.expect(t, !redraw_settled(r, time.tick_add(later, 10 * SETTLE_TIME)), "a change starts over")
}

@(test)
test_redraw_skipped_frames_settle_and_start_over :: proc(t: ^testing.T) {
	r: Redraw
	start := time.tick_now()
	redraw_request(&r, start)
	later := time.tick_add(start, SETTLE_TIME)

	redraw_frame(&r, false)
	testing.expect(t, !redraw_settled(r, time.tick_add(start, SETTLE_TIME - 1)), "retries at first")
	testing.expect(t, redraw_settled(r, later), "a window without an area settles")
	for _ in 0 ..< SETTLE_FRAMES {
		redraw_frame(&r, true)
		testing.expect_value(t, redraw_settled(r, later), r.frames >= SETTLE_FRAMES)
	}
}

@(test)
test_stats_leave_out_frames_drawn_while_idle :: proc(t: ^testing.T) {
	engine := new(gfx.Engine)
	defer free(engine)
	for _ in 0 ..< 240 {
		gfx.stats_pause(engine)
		gfx.stats_add_gpu(engine, "frame", 100)
	}
	gfx.stats_pause(engine)
	gfx.stats_add_gpu(engine, "frame", 1)
	gfx.stats_add_timings(engine, {frame = gfx.STATS_WINDOW_SECONDS * 1000})

	testing.expect_value(t, engine.stats.gpu[0].avg, 1)
	testing.expect_value(t, engine.stats.fps, 1 / gfx.STATS_WINDOW_SECONDS)
}
