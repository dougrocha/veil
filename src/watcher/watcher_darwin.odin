#+build darwin
package watcher

import "base:runtime"
import "core:log"
import "core:strings"

Platform_Data :: struct {
	stream:            FSEventStreamRef,
	run_loop:          CFRunLoopRef,
	pending:           [dynamic]Event_Data,
	pending_allocator: runtime.Allocator,
}

_init :: proc(w: ^Watcher, root_path: string) -> bool {
	w.pending_allocator = runtime.default_allocator()
	w.pending = make([dynamic]Event_Data, w.pending_allocator)

	path := strings.clone_to_cstring(root_path, context.temp_allocator)
	cf_path := CFStringCreateWithCString(nil, path, kCFStringEncodingUTF8)
	if cf_path == nil {
		log.warnf("CFStringCreateWithCString failed, file watch disabled")
		return false
	}
	defer CFRelease(rawptr(cf_path))

	values := [1]rawptr{rawptr(cf_path)}
	cf_paths := CFArrayCreate(nil, &values[0], 1, &kCFTypeArrayCallBacks)
	defer CFRelease(rawptr(cf_paths))

	ctx := FSEventStreamContext {
		info = w,
	}
	w.stream = FSEventStreamCreate(
		nil,
		_fsevents_callback,
		&ctx,
		cf_paths,
		kFSEventStreamEventIdSinceNow,
		0.05,
		kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagFileEvents,
	)
	if w.stream == nil {
		log.warnf("FSEventStreamCreate failed, file watch disabled")
		return false
	}

	// scheduled on the current (main) run loop: poll() pumps it, which
	// invokes _fsevents_callback synchronously on this same thread
	w.run_loop = CFRunLoopGetCurrent()
	FSEventStreamScheduleWithRunLoop(w.stream, w.run_loop, kCFRunLoopDefaultMode)

	if !FSEventStreamStart(w.stream) {
		log.warnf("FSEventStreamStart failed, file watch disabled")
		FSEventStreamInvalidate(w.stream)
		FSEventStreamRelease(w.stream)
		w.stream = nil
		return false
	}

	return true
}

_destroy :: proc(w: ^Watcher) {
	if w.stream != nil {
		FSEventStreamStop(w.stream)
		FSEventStreamInvalidate(w.stream)
		FSEventStreamRelease(w.stream)
		w.stream = nil
	}
	for ev in w.pending {
		delete(ev.path, w.pending_allocator)
	}
	delete(w.pending)
}

_poll :: proc(w: ^Watcher, allocator: runtime.Allocator) -> []Event_Data {
	if w.stream == nil {
		return nil
	}

	CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, false)

	if len(w.pending) == 0 {
		return nil
	}

	out := make([]Event_Data, len(w.pending), allocator)
	for ev, i in w.pending {
		out[i] = {
			path  = strings.clone(ev.path, allocator),
			event = ev.event,
		}
		delete(ev.path, w.pending_allocator)
	}
	clear(&w.pending)

	return out
}

foreign import CoreFoundation "system:CoreFoundation.framework"
foreign import CoreServices "system:CoreServices.framework"

CFIndex :: int
CFTimeInterval :: f64
CFStringRef :: distinct rawptr
CFArrayRef :: distinct rawptr
CFRunLoopRef :: distinct rawptr
FSEventStreamRef :: distinct rawptr

kCFStringEncodingUTF8: u32 : 0x0800_0100

CFArrayCallBacks :: struct {
	version:         CFIndex,
	retain:          rawptr,
	release:         rawptr,
	copyDescription: rawptr,
	equal:           rawptr,
}

FSEventStreamContext :: struct {
	version:         CFIndex,
	info:            rawptr,
	retain:          rawptr,
	release:         rawptr,
	copyDescription: rawptr,
}

FSEventStreamCallback :: proc "c" (
	stream: FSEventStreamRef,
	info: rawptr,
	num_events: uint,
	event_paths: rawptr, // [^]cstring with the flags used here
	event_flags: [^]u32,
	event_ids: [^]u64,
)

kFSEventStreamEventIdSinceNow: u64 : 0xFFFF_FFFF_FFFF_FFFF

kFSEventStreamCreateFlagNoDefer: u32 : 0x0000_0002
kFSEventStreamCreateFlagFileEvents: u32 : 0x0000_0010

kFSEventStreamEventFlagItemCreated: u32 : 0x0000_0100
kFSEventStreamEventFlagItemRemoved: u32 : 0x0000_0200
kFSEventStreamEventFlagItemRenamed: u32 : 0x0000_0800
kFSEventStreamEventFlagItemModified: u32 : 0x0000_1000

@(default_calling_convention = "c")
foreign CoreFoundation {
	kCFRunLoopDefaultMode: CFStringRef
	kCFTypeArrayCallBacks: CFArrayCallBacks

	CFStringCreateWithCString :: proc(alloc: rawptr, str: cstring, encoding: u32) -> CFStringRef ---
	CFArrayCreate :: proc(alloc: rawptr, values: [^]rawptr, num_values: CFIndex, callbacks: ^CFArrayCallBacks) -> CFArrayRef ---
	CFRelease :: proc(cf: rawptr) ---
	CFRunLoopGetCurrent :: proc() -> CFRunLoopRef ---
	CFRunLoopRunInMode :: proc(mode: CFStringRef, seconds: CFTimeInterval, return_after_source_handled: bool) -> i32 ---
}

@(default_calling_convention = "c")
foreign CoreServices {
	FSEventStreamCreate :: proc(allocator: rawptr, callback: FSEventStreamCallback, ctx: ^FSEventStreamContext, paths_to_watch: CFArrayRef, since_when: u64, latency: CFTimeInterval, flags: u32) -> FSEventStreamRef ---
	FSEventStreamScheduleWithRunLoop :: proc(stream: FSEventStreamRef, run_loop: CFRunLoopRef, mode: CFStringRef) ---
	FSEventStreamStart :: proc(stream: FSEventStreamRef) -> bool ---
	FSEventStreamStop :: proc(stream: FSEventStreamRef) ---
	FSEventStreamInvalidate :: proc(stream: FSEventStreamRef) ---
	FSEventStreamRelease :: proc(stream: FSEventStreamRef) ---
}

@(private)
_fsevents_callback :: proc "c" (
	stream: FSEventStreamRef,
	info: rawptr,
	num_events: uint,
	event_paths: rawptr,
	event_flags: [^]u32,
	event_ids: [^]u64,
) {
	context = runtime.default_context()

	w := (^Watcher)(info)
	paths := ([^]cstring)(event_paths)

	for i in 0 ..< num_events {
		flags := event_flags[i]

		kind: File_Event
		switch {
		case flags & kFSEventStreamEventFlagItemRemoved != 0:
			kind = .Removed
		case flags & kFSEventStreamEventFlagItemCreated != 0:
			kind = .Added
		case flags & (kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemRenamed) != 0:
			kind = .Modified
		case:
			continue
		}

		append(&w.pending, Event_Data{path = strings.clone(string(paths[i]), w.pending_allocator), event = kind})
	}
}
