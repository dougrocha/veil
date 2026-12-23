package backend

import "core:dynlib"
import "core:log"

import vk "vendor:vulkan"

WAYLAND_INSTANCE_EXTENSIONS := [?]cstring{vk.KHR_SURFACE_EXTENSION_NAME, vk.KHR_WAYLAND_SURFACE_EXTENSION_NAME}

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

// display is a wl_display and surface a wl_surface.
surface_create_wayland :: proc(ctx: ^Context, display, surface: rawptr) -> (Surface, bool) {
	if !ctx.presentable || vk.CreateWaylandSurfaceKHR == nil {
		log.errorf("surface_create_wayland: the instance was created without WAYLAND_INSTANCE_EXTENSIONS")
		return {}, false
	}
	info := vk.WaylandSurfaceCreateInfoKHR {
		sType   = .WAYLAND_SURFACE_CREATE_INFO_KHR,
		display = (^vk.wl_display)(display),
		surface = (^vk.wl_surface)(surface),
	}
	handle: vk.SurfaceKHR
	if result := vk.CreateWaylandSurfaceKHR(ctx.instance, &info, nil, &handle); result != .SUCCESS {
		log.errorf("vkCreateWaylandSurfaceKHR failed: %v", result)
		return {}, false
	}
	return Surface{handle = handle}, true
}

@(private)
presentation_supported_without_surface :: proc(ctx: ^Context, physical_device: vk.PhysicalDevice, family: u32) -> bool {
	// Without a Wayland display the surface comes from a library such as SDL, and is checked when it exists.
	if ctx.wayland_display == nil do return true
	display := (^vk.wl_display)(ctx.wayland_display)
	return bool(vk.GetPhysicalDeviceWaylandPresentationSupportKHR(physical_device, family, display))
}
