#+build linux
package platform

import wl "shared:odin-wayland"
import "shared:odin-wayland/ext"

@(private)
SESSION_LOCK_VERSION :: 1

Lock_State :: enum {
	None,
	Pending,
	Locked,
	Finished,
}

Lock_Error :: enum {
	None,
	No_Session_Lock,
	Has_Lock,
	Not_Confirmed,
}

Unlock_Error :: enum {
	None,
	Not_Locked,
	Not_Confirmed,
}

Lock_Window_Error :: enum {
	None,
	No_Lock,
	No_Output,
	Has_Window,
	Failed,
}

// p.lock_state says whether the compositor refused. Make a window for every output at once, without waiting for
// .Locked: the compositor may wait for them.
@(require_results)
session_lock :: proc(p: ^Platform) -> Lock_Error {
	if p.lock_manager == nil do return .No_Session_Lock
	if p.lock != nil do return .Has_Lock
	p.lock = ext.session_lock_manager_v1_lock(p.lock_manager)
	ext.session_lock_v1_add_listener(p.lock, &session_lock_listener, p)
	p.lock_state = .Pending
	// Brings a refusal before any window is made: Hyprland makes no lock surface for a refused lock, and
	// destroying one that it didn't make ends the connection.
	return .None if wl.display_roundtrip(p.display) >= 0 else .Not_Confirmed
}

@(require_results)
session_unlock :: proc(p: ^Platform) -> Unlock_Error {
	if p.lock_state != .Locked do return .Not_Locked
	ext.session_lock_v1_unlock_and_destroy(p.lock)
	session_lock_ended(p, .None)
	// An app that exits before the compositor has read the request leaves the session locked.
	return .None if wl.display_roundtrip(p.display) >= 0 else .Not_Confirmed
}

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
	// Neither commits nor waits, unlike other windows: a commit before the first acknowledged configure is a
	// protocol error, and one output that never gets a configure must not hold up the others.
	append(&p.windows, w)
	return w, .None
}

// Sent just before a present, not from the configure: a buffer has to have the size that was last
// acknowledged, and the driver may still be committing one of the size before.
@(private)
window_ack_lock :: proc(w: ^Window) {
	if serial, ok := w.unacked_serial.?; ok {
		ext.session_lock_surface_v1_ack_configure(w.lock_surface, serial)
		w.unacked_serial = nil
	}
}

@(private)
session_lock_drop_without_unlocking :: proc(p: ^Platform) {
	#partial switch p.lock_state {
	case .Pending:
		ext.session_lock_v1_destroy(p.lock)
		wl.display_flush(p.display)
	case .Locked:
		// Only the client's side. Sending destroy is a protocol error now.
		wl.proxy_destroy((^wl.proxy)(p.lock))
	}
	session_lock_ended(p, .None)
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
		w.unacked_serial = serial
		window_configure(w, {size = {i32(width), i32(height)}})
	},
}
