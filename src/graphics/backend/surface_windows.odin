package backend

import "core:log"
import win "core:sys/windows"

import vk "vendor:vulkan"

WIN32_INSTANCE_EXTENSIONS := [?]cstring{vk.KHR_SURFACE_EXTENSION_NAME, vk.KHR_WIN32_SURFACE_EXTENSION_NAME}

vulkan_loader_win32 :: proc() -> (loader: rawptr, ok: bool) {
	module := win.LoadLibraryW(win.L("vulkan-1.dll"))
	if module == nil {
		log.errorf("vulkan-1.dll not found: no Vulkan driver is installed")
		return nil, false
	}
	loader = rawptr(win.GetProcAddress(module, "vkGetInstanceProcAddr"))
	if loader == nil {
		log.errorf("vulkan-1.dll has no vkGetInstanceProcAddr")
		return nil, false
	}
	return loader, true
}

surface_create_win32 :: proc(ctx: ^Context, hinstance, hwnd: rawptr) -> (Surface, bool) {
	if !ctx.presentable || vk.CreateWin32SurfaceKHR == nil {
		log.errorf("surface_create_win32: the instance was created without WIN32_INSTANCE_EXTENSIONS")
		return {}, false
	}
	info :=vk.Win32SurfaceCreateInfoKHR {
		sType     = .WIN32_SURFACE_CREATE_INFO_KHR,
		hinstance = vk.HINSTANCE(hinstance),
		hwnd      = vk.HWND(hwnd),
	}
	surface: vk.SurfaceKHR
	if result := vk.CreateWin32SurfaceKHR(ctx.instance, &info, nil, &surface); result != .SUCCESS {
		log.errorf("vkCreateWin32SurfaceKHR failed: %v", result)
		return {}, false
	}
	return Surface{handle = surface}, true
}

@(private)
presentation_supported_without_surface :: proc(ctx: ^Context, physical_device: vk.PhysicalDevice, family: u32) -> bool {
	return bool(vk.GetPhysicalDeviceWin32PresentationSupportKHR(physical_device, family))
}
