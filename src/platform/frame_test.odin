#+build linux, windows
package platform

import "core:testing"

import "../input"

@(test)
a_frame_takes_only_what_it_can_draw :: proc(t: ^testing.T) {
	w: Window
	event_queue_init(&w.queue)
	event_queue_init(&w.taken)
	defer event_queue_destroy(&w.queue)
	defer event_queue_destroy(&w.taken)

	text_push(&w, "a")
	_, ok := window_begin_frame(&w)
	testing.expect(t, !ok && !window_wants_frame(&w), "a hidden window drew")
	w.visible = true
	when ODIN_OS == .Linux do w.configured = true
	testing.expect(t, window_wants_frame(&w))
	first, _ := window_begin_frame(&w)
	testing.expect(t, !window_wants_frame(&w), "the frame left its events behind")

	text_push(&w, "b") // while the first frame is being drawn
	testing.expect(t, len(first) == 1 && first[0].(input.Text_Event).text == "a", "a frame lost its events")
	second, _ := window_begin_frame(&w)
	testing.expect(t, len(second) == 1 && second[0].(input.Text_Event).text == "b", "lost what came during a frame")
	testing.expect(t, !window_wants_frame(&w), "an old event came back")
}
