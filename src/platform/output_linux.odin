#+build linux
package platform

import wl "shared:odin-wayland"

// The newest version the listener handles.
@(private)
OUTPUT_VERSION :: 4

// A monitor, from the moment it is announced until it is unplugged, which frees it. Its id is never
// used again, so keep that rather than the pointer across a pump.
Output :: struct {
	id:       u32,
	handle:   ^wl.output,
	scale:    i32,
	platform: ^Platform,
}

@(private)
output_add :: proc(p: ^Platform, registry: ^wl.registry, id, version: u32) {
	o := new(Output)
	o^ = {
		id       = id,
		handle   = (^wl.output)(wl.registry_bind(registry, id, &wl.output_interface, min(version, OUTPUT_VERSION))),
		scale    = 1,
		platform = p,
	}
	wl.output_add_listener(o.handle, &output_listener, o)
	append(&p.outputs, o)
}

// Any global can go, so an id that isn't an output's does nothing. A window need not be told that it
// left an output before the output is gone.
@(private)
output_remove :: proc(p: ^Platform, id: u32) {
	for o, i in p.outputs {
		if o.id != id do continue
		ordered_remove(&p.outputs, i)
		for w in p.windows {
			window_left(w, o)
			if w.lock_output == id do w.closed = true
		}
		output_destroy(o)
		return
	}
}

@(private)
output_destroy :: proc(o: ^Output) {
	if wl.proxy_get_version((^wl.proxy)(o.handle)) >= 3 do wl.output_release(o.handle)
	else do wl.output_destroy(o.handle)
	free(o)
}

@(private)
window_entered :: proc(w: ^Window, handle: ^wl.output) {
	for o in w.platform.outputs {
		if o.handle != handle do continue
		append(&w.entered, o)
		window_update(w, w.maximized)
		return
	}
}

@(private)
window_left :: proc(w: ^Window, output: ^Output) {
	for o, i in w.entered {
		if o != output do continue
		unordered_remove(&w.entered, i)
		window_update(w, w.maximized)
		return
	}
}

@(private)
output_listener := wl.output_listener {
	geometry = proc "c" (
		data: rawptr,
		output: ^wl.output,
		x, y, physical_width, physical_height: i32,
		subpixel: wl.output_subpixel,
		make, model: cstring,
		transform: wl.output_transform,
	) {},
	mode = proc "c" (data: rawptr, output: ^wl.output, flags: wl.output_mode, width, height, refresh: i32) {},
	// The events before it take effect together.
	done = proc "c" (data: rawptr, output: ^wl.output) {
		o := (^Output)(data)
		context = o.platform.ctx
		for w in o.platform.windows do window_update(w, w.maximized)
	},
	scale = proc "c" (data: rawptr, output: ^wl.output, factor: i32) {
		(^Output)(data).scale = factor
	},
	name = proc "c" (data: rawptr, output: ^wl.output, name: cstring) {},
	description = proc "c" (data: rawptr, output: ^wl.output, description: cstring) {},
}
