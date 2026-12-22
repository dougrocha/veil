package watcher

import "core:strings"

File_Event :: enum {
	Modified,
	Added,
	Removed,
}

Event_Data :: struct {
	path:  string,
	event: File_Event,
}

Watcher :: struct {
	using platform: Platform_Data,
	root_path:      string,
}

init :: proc(w: ^Watcher, root_path: string) -> bool {
	w.root_path = strings.clone(root_path)
	return _init(w, root_path)
}

destroy :: proc(w: ^Watcher) {
	_destroy(w)
	delete(w.root_path)
}

// Returns the events since the last call. Event paths are allocated with
// `allocator` and stay valid until it is freed.
poll :: proc(w: ^Watcher, allocator := context.temp_allocator) -> []Event_Data {
	return _poll(w, allocator)
}
