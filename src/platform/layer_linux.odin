#+build linux
package platform

import "core:strings"

import wl "shared:odin-wayland"
import "shared:odin-wayland/wlr"

import "../input"

// The newest version the listener handles.
@(private)
LAYER_SHELL_VERSION :: 5

Overlay_Error :: enum {
	None,
	No_Layer_Shell, // the compositor doesn't offer zwlr_layer_shell_v1
	No_Output, // there is none with that id, or it went while the window was made
	Failed, // out of memory, or the connection to the compositor is gone
}

// An opaque window over all of one output, above everything else on it, with the keyboard to itself.
// output is an Output.id, and namespace is what the compositor's layer rules match.
//
// It is shown, drawn and destroyed like any window. When its output goes away it gets a Close_Event
// and can't be drawn from then on: destroy its swapchain and Vulkan surface, then the window.
// It dispatches events, so p.outputs can change under a loop: compare them with your windows on every turn.
window_create_overlay :: proc(p: ^Platform, output: u32, namespace: string) -> (w: ^Window, err: Overlay_Error) {
	if p.layer_shell == nil do return nil, .No_Layer_Shell
	target := output_find(p, output)
	if target == nil do return nil, .No_Output
	w = window_new(p)
	if w == nil do return nil, .Failed

	name := strings.clone_to_cstring(namespace, context.temp_allocator)
	w.layer = wlr.layer_shell_v1_get_layer_surface(p.layer_shell, w.surface, target.handle, .overlay, name)
	wlr.layer_surface_v1_add_listener(w.layer, &layer_surface_listener, w)
	// Every edge, with no size of its own, is the whole output. -1 takes what bars have reserved too.
	Anchor :: wlr.layer_surface_v1_anchor
	all_edges := Anchor(i32(Anchor.top) | i32(Anchor.bottom) | i32(Anchor.left) | i32(Anchor.right))
	wlr.layer_surface_v1_set_anchor(w.layer, all_edges)
	wlr.layer_surface_v1_set_exclusive_zone(w.layer, -1)
	wlr.layer_surface_v1_set_keyboard_interactivity(w.layer, .exclusive)
	// Nothing under it needs drawing. The compositor cuts the region to the surface, whatever its size.
	region := wl.compositor_create_region(p.compositor)
	wl.region_add(region, 0, 0, max(i32), max(i32))
	wl.surface_set_opaque_region(w.surface, region)
	wl.region_destroy(region)
	wl.surface_commit(w.surface)

	// An output that goes before the compositor reads the request still gets a configure: the window is
	// put on another output, and never closed. Its global_remove comes first, so look again.
	if !window_await_configure(w) do err = .Failed
	else if w.closed || output_find(p, output) == nil do err = .No_Output
	if err != .None {
		window_destroy(w)
		return nil, err
	}
	return w, .None
}

@(private = "file")
output_find :: proc(p: ^Platform, id: u32) -> ^Output {
	for o in p.outputs {
		if o.id == id do return o
	}
	return nil
}

@(private)
layer_surface_listener := wlr.layer_surface_v1_listener {
	configure = proc "c" (data: rawptr, layer: ^wlr.layer_surface_v1, serial, width, height: u32) {
		w := (^Window)(data)
		context = w.platform.ctx
		wlr.layer_surface_v1_ack_configure(layer, serial)
		window_configure(w, {size = {i32(width), i32(height)}})
	},
	closed = proc "c" (data: rawptr, layer: ^wlr.layer_surface_v1) {
		w := (^Window)(data)
		context = w.platform.ctx
		w.closed = true
		event_push(w, input.Close_Event{})
	},
}
