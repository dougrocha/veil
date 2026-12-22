#+build linux
package main

// Lists the globals the Wayland compositor offers, in the order it announces them:
// name, interface, the compositor's version, and the version our bindings would bind ("-" without bindings).

import "base:runtime"
import "core:fmt"
import "core:os"
import wl "shared:odin-wayland"
import "shared:odin-wayland/ext"
import "shared:odin-wayland/wlr"
import "shared:odin-wayland/wp"
import "shared:odin-wayland/xdg"

Global :: struct {
	name:    u32,
	version: u32,
	bind:    u32, // 0 without bindings
}

// The globals shared/odin-wayland has bindings for.
BOUND := []^wl.interface {
	&wl.compositor_interface,
	&wl.subcompositor_interface,
	&wl.shm_interface,
	&wl.seat_interface,
	&wl.output_interface,
	&wl.data_device_manager_interface,
	&wl.fixes_interface,
	&xdg.wm_base_interface,
	&xdg.decoration_manager_v1_interface,
	&wp.viewporter_interface,
	&wp.fractional_scale_manager_v1_interface,
	&wp.cursor_shape_manager_v1_interface,
	&wp.tablet_manager_v2_interface,
	&wp.text_input_manager_v3_interface,
	&wlr.layer_shell_v1_interface,
	&ext.session_lock_manager_v1_interface,
}

// The version to bind a global at: the lower of the compositor's and ours, or 0 when we have no bindings for it.
bind_version :: proc(interface: cstring, version: u32, bound: []^wl.interface) -> u32 {
	for ours in bound {
		if ours.name == interface do return min(version, u32(ours.version))
	}
	return 0
}

registry_listener := wl.registry_listener {
	global = proc "c" (data: rawptr, registry: ^wl.registry, name: u32, interface: cstring, version: u32) {
		context = runtime.default_context()
		global := Global{name, version, bind_version(interface, version, BOUND)}
		if global.bind > 0 {
			fmt.printfln("%3d  %-52s v%-3d v%d", global.name, interface, global.version, global.bind)
		} else {
			fmt.printfln("%3d  %-52s v%-3d -", global.name, interface, global.version)
		}
	},
	global_remove = proc "c" (data: rawptr, registry: ^wl.registry, name: u32) {},
}

main :: proc() {
	display := wl.display_connect(nil)
	if display == nil {
		fmt.eprintln("can't connect to a Wayland compositor (is WAYLAND_DISPLAY set?)")
		os.exit(1)
	}
	defer wl.display_disconnect(display)

	registry := wl.display_get_registry(display)
	defer wl.registry_destroy(registry)
	wl.registry_add_listener(registry, &registry_listener, nil)
	if wl.display_roundtrip(display) < 0 {
		fmt.eprintln("the compositor closed the connection, error", wl.display_get_error(display))
		os.exit(1)
	}
}
