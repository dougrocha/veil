#+build linux
package watcher

import "base:runtime"
import "core:log"
import "core:path/filepath"
import "core:strings"
import linux "core:sys/linux"

Platform_Data :: struct {
	inotify_fd: i32,
	watch_fds:  map[i32]string,
}

_init :: proc(w: ^Watcher, root_path: string) -> bool {
	ifd, errno := linux.inotify_init1({.NONBLOCK})
	if errno != .NONE {
		log.warnf("inotify_init1 failed (%v), file watch disabled", errno)
		w.inotify_fd = -1
		return false
	}
	w.inotify_fd = i32(ifd)
	w.watch_fds = make(map[i32]string)

	path := strings.clone_to_cstring(root_path, context.temp_allocator)
	wfd, werr := linux.inotify_add_watch(
		linux.Fd(w.inotify_fd),
		path,
		{.CLOSE_WRITE, .CREATE, .DELETE, .MOVED_TO, .MOVED_FROM},
	)
	if werr != .NONE {
		log.warnf("inotify_add_watch failed (%v), cannot watch (%v)", werr, root_path)
		return false
	}
	w.watch_fds[i32(wfd)] = w.root_path

	return true
}

_destroy :: proc(w: ^Watcher) {
	if w.inotify_fd != -1 {
		for wd in w.watch_fds {
			linux.inotify_rm_watch(linux.Fd(w.inotify_fd), linux.Wd(wd))
		}
		linux.close(linux.Fd(w.inotify_fd))
	}
	delete(w.watch_fds)
}

_poll :: proc(w: ^Watcher, allocator: runtime.Allocator) -> []Event_Data {
	if w.inotify_fd == -1 {
		return nil
	}

	buf: [4096]u8
	n, _ := linux.read(linux.Fd(w.inotify_fd), buf[:])
	if n <= 0 {
		return nil
	}

	out := make([dynamic]Event_Data, allocator)

	offset := 0
	for offset < n {
		event := (^linux.Inotify_Event)(raw_data(buf[offset:]))
		offset += size_of(linux.Inotify_Event) + int(event.len)

		kind: File_Event
		switch {
		case .CLOSE_WRITE in event.mask:
			kind = .Modified
		case .CREATE in event.mask, .MOVED_TO in event.mask:
			kind = .Added
		case .DELETE in event.mask, .MOVED_FROM in event.mask:
			kind = .Removed
		case:
			continue
		}

		name_ptr := (^u8)(uintptr(rawptr(event)) + size_of(linux.Inotify_Event))
		filename := string(cstring(name_ptr))
		if filename == "" {
			continue
		}

		dir := w.watch_fds[i32(event.wd)] or_else w.root_path
		path := filepath.join({dir, filename}, allocator) or_continue
		append(&out, Event_Data{path = path, event = kind})
	}

	return out[:]
}
