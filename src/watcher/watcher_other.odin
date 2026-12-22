#+build !linux
#+build !darwin
package watcher

import "base:runtime"
import "core:log"

Platform_Data :: struct {}

_init :: proc(w: ^Watcher, root_path: string) -> bool {
	log.warnf("file watch is not supported on %v, shader hot-reload disabled", ODIN_OS)
	return false
}

_destroy :: proc(w: ^Watcher) {}

_poll :: proc(w: ^Watcher, allocator: runtime.Allocator) -> []Event_Data {
	return nil
}
