package main

import "core:testing"
import "core:time"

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
