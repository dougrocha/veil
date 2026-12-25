#+build linux
package platform

import wl "shared:odin-wayland"
import "shared:odin-wayland/ext"

// The newest version the listeners handle.
@(private)
SESSION_LOCK_VERSION :: 1

Lock_State :: enum {
	None,
	Pending, // asked for: the desktop can still be on screen
	Locked, // only session_unlock ends this, and the session stays locked when the app is gone
	Finished, // the compositor refused the lock, or took it back
}

Lock_Window_Error :: enum {
	None,
	No_Lock, // lock_state is neither Pending nor Locked, or stopped being so while the window was made
	No_Output, // there is none with that id, or it went while the window was made
	Has_Window, // the output already has a lock window
	Failed, // out of memory, or the connection to the compositor is gone
}

// Asks the compositor to lock the session. pump brings the answer, in p.lock_state. Make a window for
// every output at once, without waiting for it: the compositor may wait for them.
// False when the compositor doesn't offer ext_session_lock_manager_v1, or p already has a lock.
@(require_results)
session_lock :: proc(p: ^Platform) -> (ok: bool) {
	if p.lock_manager == nil || p.lock != nil do return false
	p.lock = ext.session_lock_manager_v1_lock(p.lock_manager)
	ext.session_lock_v1_add_listener(p.lock, &session_lock_listener, p)
	p.lock_state = .Pending
	return true
}

// The only way to unlock. False when p.lock_state isn't Locked, or when the connection was lost before
// the compositor confirmed: the session may then still be locked. Destroy the lock windows afterwards.
@(require_results)
session_unlock :: proc(p: ^Platform) -> (ok: bool) {
	if p.lock_state != .Locked do return false
	ext.session_lock_v1_unlock_and_destroy(p.lock)
	session_lock_ended(p, .None)
	// An app that exits before the compositor has read the request leaves the session locked.
	return wl.display_roundtrip(p.display) >= 0
}

// The window that covers one output while the session is locked. output is an Output.id.
//
// It is shown, drawn and destroyed like any window, and gets no Close_Event. When its output goes away
// or the lock ends it can't be drawn from then on: destroy its swapchain and Vulkan surface, then the
// window. It dispatches events, so p.outputs and p.lock_state can change under a loop: compare the
// outputs with your windows on every turn.
window_create_lock :: proc(p: ^Platform, output: u32) -> (w: ^Window, err: Lock_Window_Error) {
	if p.lock == nil do return nil, .No_Lock
	target := output_find(p, output)
	if target == nil do return nil, .No_Output
	// A second one is a protocol error, which ends the app and leaves the session locked.
	for other in p.windows {
		if other.lock_output == output do return nil, .Has_Window
	}
	w = window_new(p)
	if w == nil do return nil, .Failed
	w.lock_output = output
	w.lock_surface = ext.session_lock_v1_get_lock_surface(p.lock, w.surface, target.handle)
	ext.session_lock_surface_v1_add_listener(w.lock_surface, &lock_surface_listener, w)
	// Without a commit, unlike other windows: before the first acknowledged configure it is a protocol error.
	if !window_await_configure(w) do err = .Failed
	else if p.lock == nil do err = .No_Lock
	else if w.closed do err = .No_Output
	if err != .None {
		window_destroy(w)
		return nil, err
	}
	return w, .None
}

// Sent just before a present, not from the configure: a buffer has to have the size that was last
// acknowledged, and the driver may still be committing one of the size before.
@(private)
window_ack_lock :: proc(w: ^Window) {
	if serial, ok := w.lock_serial.?; ok {
		ext.session_lock_surface_v1_ack_configure(w.lock_surface, serial)
		w.lock_serial = nil
	}
}

// For shutdown. It must never unlock: a session that is locked stays so.
@(private)
session_lock_abandon :: proc(p: ^Platform) {
	#partial switch p.lock_state {
	case .Pending:
		ext.session_lock_v1_destroy(p.lock)
		wl.display_flush(p.display)
	case .Locked:
		// Only the client's side. Sending destroy is a protocol error now.
		wl.proxy_destroy((^wl.proxy)(p.lock))
	}
	p.lock = nil
}

@(private = "file")
session_lock_ended :: proc(p: ^Platform, state: Lock_State) {
	p.lock = nil
	p.lock_state = state
	for w in p.windows {
		if w.lock_surface != nil do w.closed = true
	}
}

@(private)
session_lock_listener := ext.session_lock_v1_listener {
	locked = proc "c" (data: rawptr, lock: ^ext.session_lock_v1) {
		(^Platform)(data).lock_state = .Locked
	},
	finished = proc "c" (data: rawptr, lock: ^ext.session_lock_v1) {
		p := (^Platform)(data)
		context = p.ctx
		// Either one only gives up a lock that the compositor has already ended.
		if p.lock_state == .Locked do ext.session_lock_v1_unlock_and_destroy(lock)
		else do ext.session_lock_v1_destroy(lock)
		session_lock_ended(p, .Finished)
	},
}

@(private)
lock_surface_listener := ext.session_lock_surface_v1_listener {
	configure = proc "c" (data: rawptr, surface: ^ext.session_lock_surface_v1, serial, width, height: u32) {
		w := (^Window)(data)
		context = w.platform.ctx
		w.lock_serial = serial
		window_configure(w, {size = {i32(width), i32(height)}})
	},
}
