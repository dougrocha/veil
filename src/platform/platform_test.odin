package platform

import "core:mem/virtual"
import "core:slice"
import "core:testing"

import "../input"

@(test)
click_counting :: proc(t: ^testing.T) {
	tracker: Click_Tracker
	slop := [2]i32{4, 4}
	testing.expect_value(t, click_track(&tracker, .Left, {10, 10}, 1000, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Left, {11, 9}, 1200, 500, slop), 2)
	testing.expect_value(t, click_track(&tracker, .Left, {11, 9}, 1400, 500, slop), 3)
	testing.expect_value(t, click_track(&tracker, .Left, {11, 9}, 1500, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Left, {11, 9}, 2100, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Right, {11, 9}, 2200, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Right, {20, 9}, 2300, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Right, {20, 9}, max(u32) - 10, 500, slop), 1)
	testing.expect_value(t, click_track(&tracker, .Right, {20, 9}, 100, 500, slop), 2)
}

@(test)
caption_hits :: proc(t: ^testing.T) {
	rects := []Hit_Rect {
		{{0, 0, 40, 40}, .Client},
		{{800 - 138, 0, 46, 40}, .Minimize},
		{{800 - 92, 0, 46, 40}, .Maximize},
		{{800 - 46, 0, 46, 40}, .Close},
		{{100, 4, 200, 32}, .Client},
	}
	Case :: struct {
		pt:   [2]i32,
		want: Hit,
	}
	cases := []Case {
		{{400, 20}, .Caption},
		{{20, 20}, .Client},
		{{150, 20}, .Client},
		{{800 - 120, 20}, .Minimize},
		{{800 - 60, 20}, .Maximize},
		{{800 - 10, 20}, .Close},
		{{400, 40}, .Client},
		{{400, 300}, .Client},
	}
	for c in cases {
		got := caption_hit(40, rects, c.pt)
		testing.expectf(t, got == c.want, "%v: got %v, want %v", c.pt, got, c.want)
	}
	testing.expect_value(t, caption_hit(0, rects[:0], {5, 5}), Hit.Client)

	// Where rects overlap, the last one wins, and a rect ends before its far edge.
	overlapping := []Hit_Rect{{{0, 0, 40, 40}, .Close}, {{20, 0, 40, 40}, .Minimize}}
	testing.expect_value(t, caption_hit(0, overlapping, {30, 10}), Hit.Minimize)
	testing.expect_value(t, caption_hit(0, overlapping, {10, 10}), Hit.Close)
	testing.expect_value(t, caption_hit(0, overlapping, {60, 10}), Hit.Client)
}

@(test)
moves_and_resizes_collapse_only_in_a_row :: proc(t: ^testing.T) {
	q: Event_Queue
	testing.expect(t, event_queue_init(&q))
	defer event_queue_destroy(&q)
	event_push(&q, input.Mouse_Move{pos = {1, 1}})
	event_push(&q, input.Mouse_Move{pos = {2, 2}})
	event_push(&q, input.Resize_Event{size = {10, 10}})
	event_push(&q, input.Resize_Event{size = {20, 20}})
	event_push(&q, input.Mouse_Move{pos = {3, 3}})
	testing.expect_value(t, len(q.events), 3)
	testing.expect_value(t, q.events[0].(input.Mouse_Move).pos, [2]f32{2, 2})
	testing.expect_value(t, q.events[1].(input.Resize_Event).size, [2]i32{20, 20})
	testing.expect_value(t, q.events[2].(input.Mouse_Move).pos, [2]f32{3, 3})
}

@(test)
typed_text_joins_and_outlives_the_source :: proc(t: ^testing.T) {
	q: Event_Queue
	testing.expect(t, event_queue_init(&q))
	defer event_queue_destroy(&q)
	text_push(&q, "")
	testing.expect_value(t, len(q.events), 0)
	source := [1]u8{'a'}
	text_push(&q, string(source[:]))
	source = {'b'}
	text_push(&q, string(source[:]))
	source = {'x'}
	testing.expect_value(t, len(q.events), 1)
	testing.expect_value(t, q.events[0].(input.Text_Event).text, "ab")
	event_queue_clear(&q)
	testing.expect_value(t, len(q.events), 0)
}

@(test)
a_cleared_queue_keeps_nothing_typed :: proc(t: ^testing.T) {
	q: Event_Queue
	testing.expect(t, event_queue_init(&q))
	defer event_queue_destroy(&q)
	event_push(&q, input.Key_Event{key = .A, scan = 30, down = true})
	text_push(&q, "a")
	events := slice.to_bytes(q.events[:])
	text := transmute([]u8)q.events[1].(input.Text_Event).text
	event_queue_clear(&q)
	testing.expect(t, slice.all_of(events, 0), "the events are still in memory")
	testing.expect(t, slice.all_of(text, 0), "the text is still in memory")
}

@(test)
a_queue_that_grows_leaves_nothing_typed_behind :: proc(t: ^testing.T) {
	// Its free does nothing, so the array that was outgrown can still be looked at.
	arena: virtual.Arena
	testing.expect(t, virtual.arena_init_growing(&arena) == nil)
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	q: Event_Queue
	testing.expect(t, event_queue_init(&q))
	defer event_queue_destroy(&q)
	count := cap(q.events) + 1
	for i in 0 ..< count - 1 do event_push(&q, input.Key_Event{key = .A, scan = u16(i), down = true})
	outgrown := slice.to_bytes(q.events[:])
	event_push(&q, input.Key_Event{key = .A, scan = u16(count - 1), down = true})
	testing.expect(t, slice.all_of(outgrown, 0), "the events are still in the old array")
	testing.expect_value(t, len(q.events), count)
	for event, i in q.events do testing.expect_value(t, event.(input.Key_Event).scan, u16(i))
}
