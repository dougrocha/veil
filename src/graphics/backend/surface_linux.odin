package backend

import "core:dynlib"
import "core:log"

vulkan_loader_linux :: proc() -> (loader: rawptr, ok: bool) {
	library, loaded := dynlib.load_library("libvulkan.so.1")
	if !loaded {
		log.errorf("libvulkan.so.1 not found: %s", dynlib.last_error())
		return nil, false
	}
	loader, ok = dynlib.symbol_address(library, "vkGetInstanceProcAddr")
	if !ok do log.errorf("libvulkan.so.1 has no vkGetInstanceProcAddr")
	return
}
