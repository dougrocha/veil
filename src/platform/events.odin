package platform

import "core:mem"
import "core:mem/virtual"
import "core:strings"

import "../input"

Event_Queue :: struct {
	events:     [dynamic]input.Event,
	text_arena: virtual.Arena,
}

@(private)
event_queue_init :: proc(q: ^Event_Queue) -> bool {
	q.events = make([dynamic]input.Event, 0, 64)
	return virtual.arena_init_growing(&q.text_arena) == nil
}

@(private)
event_queue_destroy :: proc(q: ^Event_Queue) {
	event_queue_clear(q)
	delete(q.events)
	virtual.arena_destroy(&q.text_arena)
}

// Frees the events and their strings together, so no event can outlive its text.
@(private)
event_queue_clear :: proc(q: ^Event_Queue) {
	mem.zero_explicit(raw_data(q.events), len(q.events) * size_of(input.Event))
	clear(&q.events)
	virtual.arena_free_all(&q.text_arena)
}

@(private)
event_push :: proc(q: ^Event_Queue, event: input.Event) {
	if n := len(q.events); n > 0 {
		#partial switch e in event {
		case input.Mouse_Move:
			if _, is_move := q.events[n - 1].(input.Mouse_Move); is_move {
				q.events[n - 1] = event
				return
			}
		case input.Resize_Event:
			if _, is_resize := q.events[n - 1].(input.Resize_Event); is_resize {
				q.events[n - 1] = event
				return
			}
		}
	}
	if len(q.events) == cap(q.events) do event_queue_grow(q)
	append(&q.events, event)
}

@(private = "file")
event_queue_grow :: proc(q: ^Event_Queue) {
	old := q.events
	q.events = make([dynamic]input.Event, len(old), 2 * cap(old), old.allocator)
	copy(q.events[:], old[:])
	mem.zero_explicit(raw_data(old), len(old) * size_of(input.Event))
	delete(old)
}

@(private)
event_text :: proc(q: ^Event_Queue, text: string) -> string {
	return strings.clone(text, virtual.arena_allocator(&q.text_arena))
}

@(private)
text_push :: proc(q: ^Event_Queue, text: string) {
	if len(text) == 0 do return
	if n := len(q.events); n > 0 {
		if last, is_text := q.events[n - 1].(input.Text_Event); is_text {
			joined := make([]u8, len(last.text) + len(text), virtual.arena_allocator(&q.text_arena))
			copy(joined, last.text)
			copy(joined[len(last.text):], text)
			q.events[n - 1] = input.Text_Event{text = string(joined)}
			return
		}
	}
	event_push(q, input.Text_Event{text = event_text(q, text)})
}
