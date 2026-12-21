package graphics

import "core:log"

import sdl "vendor:sdl3"
import vk "vendor:vulkan"

import "backend"

sdl_instance_desc :: proc() -> backend.InstanceDesc {
	count: u32
	names := sdl.Vulkan_GetInstanceExtensions(&count)
	return {
		app_name = "veil",
		api_version = vk.API_VERSION_1_4,
		loader = rawptr(sdl.Vulkan_GetVkGetInstanceProcAddr()),
		extensions = names[:count],
	}
}

sdl_surface_create :: proc(ctx: ^backend.Context, window: ^sdl.Window) -> (backend.Surface, bool) {
	surface: vk.SurfaceKHR
	if !sdl.Vulkan_CreateSurface(window, vk.Instance(backend.instance_handle(ctx)), nil, &surface) {
		log.errorf("Failed to create vulkan surface: %s", sdl.GetError())
		return {}, false
	}
	return backend.surface_adopt(ctx, rawptr(uintptr(surface))), true
}
