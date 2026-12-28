#+build linux, windows
package platform

import "../input"

// One turn of an app's loop: pump, window_begin_frame if there is something to draw, draw,
// window_present, wait. w.events may be looked at at any time, for a Close_Event say, but only
// window_begin_frame takes from it, so what arrives while the window can't draw is kept.

window_wants_frame :: proc(w: ^Window) -> bool {
	return window_can_draw(w) && (len(w.events) > 0 || w.damaged)
}

// The events since the last frame, valid until the next one begins. Not ok while the window can't draw.
window_begin_frame :: proc(w: ^Window) -> (events: []input.Event, ok: bool) {
	if !window_can_draw(w) do return
	w.queue, w.taken = w.taken, w.queue
	event_queue_clear(&w.queue)
	w.damaged = false
	return w.taken.events[:], true
}

// The one way to present to a window: end is backend.frame_end_direct. When it presented nothing,
// the window is as it was and the caller draws again.
@(require_results)
window_present :: proc(
	w: ^Window,
	end: proc(gpu: $G, swapchain: $S, cmd: $C) -> bool,
	gpu: G,
	swapchain: S,
	cmd: C,
) -> (
	presented: bool,
) {
	// The present is what commits all of these.
	when ODIN_OS == .Linux {
		frame_request(w)
		window_send_scale(w)
		window_ack_lock(w)
	}
	presented = end(gpu, swapchain, cmd)
	if presented do window_presented(w)
	return
}
