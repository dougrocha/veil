package backend

import vk "vendor:vulkan"

Surface :: struct {
	handle: vk.SurfaceKHR,
}

surface_adopt :: proc(ctx: ^Context, raw: rawptr) -> Surface {
	return Surface{handle = vk.SurfaceKHR(uintptr(raw))}
}

surface_destroy :: proc(ctx: ^Context, surface: Surface) {
	if surface.handle == 0 do return
	vk.DestroySurfaceKHR(ctx.instance, surface.handle, nil)
}

@(private)
queue_family_presents :: proc(
	ctx: ^Context,
	physical_device: vk.PhysicalDevice,
	family: u32,
	surface: Surface,
) -> bool {
	if !ctx.presentable do return true
	if surface.handle == 0 do return presentation_supported_without_surface(ctx, physical_device, family)
	supported: b32
	vk_check(vk.GetPhysicalDeviceSurfaceSupportKHR(physical_device, family, surface.handle, &supported))
	return bool(supported)
}

when ODIN_OS != .Windows && ODIN_OS != .Linux {
	@(private)
	presentation_supported_without_surface :: proc(ctx: ^Context, physical_device: vk.PhysicalDevice, family: u32) -> bool {
		return true
	}
}
