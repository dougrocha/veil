package backend

import "base:runtime"

import "core:log"
import "core:mem/virtual"
import "core:slice"
import "core:strings"

import vma "shared:odin-vma"
import vk "vendor:vulkan"
import "core:os"

VALIDATION_LAYER_NAME :: "VK_LAYER_KHRONOS_validation"

InstanceDesc :: struct {
	app_name:        cstring,
	api_version:     u32,
	loader:          rawptr,
	extensions:      []cstring,
	wayland_display: rawptr, // lets device_init pick a queue that can present before a surface exists
}

DeviceProfile :: enum {
	Engine,
	UI,
}

GpuPreference :: enum {
	High_Performance,
	Low_Power,
}

DeviceDesc :: struct {
	profile:     DeviceProfile,
	prefer:      GpuPreference,
	present_to:  Surface,
	max_buffers: u32,
}

instance_init :: proc(ctx: ^Context, desc: InstanceDesc) -> bool {
	ctx.logger = context.logger
	if desc.loader == nil {
		log.errorf("instance_init: no vkGetInstanceProcAddr to load Vulkan from")
		return false
	}
	vk.load_proc_addresses_global(desc.loader)
	if vk.CreateInstance == nil {
		log.errorf("instance_init: the Vulkan loader returned no vkCreateInstance")
		return false
	}

	ctx.api_version = desc.api_version if desc.api_version != 0 else vk.API_VERSION_1_3
	ctx.presentable = extension_listed(desc.extensions, vk.KHR_SURFACE_EXTENSION_NAME)
	ctx.wayland_display = desc.wayland_display
	return instance_create(ctx, desc)
}

device_init :: proc(ctx: ^Context, desc: DeviceDesc) -> bool {
	physical_device, family, dual_source_blend := physical_device_pick(ctx, desc) or_return
	ctx.physical_device = physical_device
	ctx.gfx_queue_fam_idx = family
	ctx.dual_source_blend = dual_source_blend

	logical_device_create(ctx, desc.profile) or_return
	vma_init(ctx, desc.profile)
	if err := virtual.arena_init_growing(&ctx.arena); err != nil {
		log.errorf("Failed to create backend arena: %v", err)
		return false
	}
	allocator := virtual.arena_allocator(&ctx.arena)
	images_init(ctx, allocator)
	buffers_init(ctx, desc.max_buffers if desc.max_buffers != 0 else MAX_BUFFERS, allocator)
	shaders_init(ctx, allocator)
	ctx.pending_releases = make([dynamic]PendingRelease, allocator)
	upload_pool_create(ctx)
	frame_sync_create(ctx)

	ctx.msaa_samples = vk_get_max_usable_sample_count(ctx)
	properties := vk_get_physical_device_properties(ctx)
	ctx.max_draw_indirect_count = properties.limits.maxDrawIndirectCount
	// MoltenVK supports far less than a desktop GPU, so bindless array sizes must be
	// clamped to what the device actually supports instead of a hardcoded constant.
	ctx.max_bindless_textures_per_stage = vk_get_max_bindless_textures_per_stage(ctx)

	return true
}

instance_handle :: proc(ctx: ^Context) -> rawptr {
	return rawptr(ctx.instance)
}

limits :: proc(ctx: ^Context) -> Limits {
	return {
		max_bindless_textures_per_stage = ctx.max_bindless_textures_per_stage,
		msaa_samples = ctx.msaa_samples,
		max_draw_indirect_count = ctx.max_draw_indirect_count,
		dual_source_blend = ctx.dual_source_blend,
	}
}

device_wait_idle :: proc(ctx: ^Context) {
	vk.DeviceWaitIdle(ctx.device)
}

context_destroy :: proc(ctx: ^Context) {
	device_wait_idle(ctx)
	release_all(ctx)

	frame_sync_destroy(ctx)
	vk.DestroyCommandPool(ctx.device, ctx.upload_pool, nil)
	bindless_destroy(ctx)
	images_destroy(ctx)
	buffers_destroy(ctx)
	shaders_destroy(ctx)
	vma.destroy_allocator(ctx.vma_allocator)
	vk.DestroyDevice(ctx.device, nil)
	vk.DestroyDebugUtilsMessengerEXT(ctx.instance, ctx.debug_messenger, nil)
	vk.DestroyInstance(ctx.instance, nil)
	virtual.arena_destroy(&ctx.arena)
}

validation_layer_available :: proc() -> bool {
	layer_count: u32
	vk.EnumerateInstanceLayerProperties(&layer_count, nil)
	if layer_count == 0 {
		return false
	}

	layers := make([]vk.LayerProperties, layer_count, context.temp_allocator)
	vk.EnumerateInstanceLayerProperties(&layer_count, raw_data(layers))

	for &layer in layers {
		name := cstring(raw_data(layer.layerName[:]))
		if name == VALIDATION_LAYER_NAME {
			return true
		}
	}
	return false
}

@(private = "file")
extension_listed :: proc(extensions: []cstring, name: cstring) -> bool {
	for extension in extensions {
		if extension == name do return true
	}
	return false
}

@(private = "file")
instance_create :: proc(ctx: ^Context, desc: InstanceDesc) -> bool {
	app_info := vk.ApplicationInfo {
		sType            = .APPLICATION_INFO,
		pApplicationName = desc.app_name,
		apiVersion       = ctx.api_version,
		pEngineName      = "Veil",
	}

	extensions := make([dynamic]cstring, context.temp_allocator)
	append(&extensions, vk.EXT_DEBUG_UTILS_EXTENSION_NAME)
	append(&extensions, ..desc.extensions)
	lat_scale = os.get_env("VEIL_SCALE", context.temp_allocator) != ""
	if lat_scale do append(&extensions, "VK_KHR_get_surface_capabilities2", vk.EXT_SURFACE_MAINTENANCE_1_EXTENSION_NAME)

	instance_flags: vk.InstanceCreateFlags
	when ODIN_OS == .Darwin {
		// MoltenVK is a portability driver, the loader hides it unless we opt in
		append(&extensions, vk.KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME)
		instance_flags += {.ENUMERATE_PORTABILITY_KHR}
	}

	has_validation_layer := VEIL_VALIDATION && validation_layer_available()
	requested_layers := make([dynamic]cstring, context.temp_allocator)
	if has_validation_layer {
		append(&requested_layers, VALIDATION_LAYER_NAME)
	} else if VEIL_VALIDATION {
		log.warnf(
			"%s not found; install the Vulkan SDK or your distro's validation layer package to run with validation",
			VALIDATION_LAYER_NAME,
		)
	}

	dbg_create_info := vk.DebugUtilsMessengerCreateInfoEXT {
		sType           = .DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
		messageSeverity = {.VERBOSE, .INFO, .WARNING, .ERROR},
		messageType     = {.GENERAL, .VALIDATION, .PERFORMANCE},
		pfnUserCallback = vk_messenger_callback,
		pUserData       = ctx,
	}

	create_info := vk.InstanceCreateInfo {
		sType                   = .INSTANCE_CREATE_INFO,
		pNext                   = &dbg_create_info,
		flags                   = instance_flags,
		pApplicationInfo        = &app_info,
		enabledLayerCount       = u32(len(requested_layers)),
		ppEnabledLayerNames     = raw_data(requested_layers),
		enabledExtensionCount   = u32(len(extensions)),
		ppEnabledExtensionNames = raw_data(extensions),
	}

	if result := vk.CreateInstance(&create_info, nil, &ctx.instance); result != .SUCCESS {
		log.errorf("vkCreateInstance failed: %v", result)
		return false
	}
	vk.load_proc_addresses_instance(ctx.instance)

	if has_validation_layer {
		vk_check(vk.CreateDebugUtilsMessengerEXT(ctx.instance, &dbg_create_info, nil, &ctx.debug_messenger))
	}
	return true
}

@(private = "file")
DeviceFeatures :: struct {
	v13:           vk.PhysicalDeviceVulkan13Features,
	v12:           vk.PhysicalDeviceVulkan12Features,
	v11:           vk.PhysicalDeviceVulkan11Features,
	dynamic_state: vk.PhysicalDeviceExtendedDynamicStateFeaturesEXT,
	core:          vk.PhysicalDeviceFeatures2,
}

@(private = "file")
device_features_query :: proc(physical_device: vk.PhysicalDevice, features: ^DeviceFeatures) {
	features.v13 = {
		sType = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
	}
	features.v12 = {
		sType = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
		pNext = &features.v13,
	}
	features.v11 = {
		sType = .PHYSICAL_DEVICE_VULKAN_1_1_FEATURES,
		pNext = &features.v12,
	}
	features.dynamic_state = {
		sType = .PHYSICAL_DEVICE_EXTENDED_DYNAMIC_STATE_FEATURES_EXT,
		pNext = &features.v11,
	}
	features.core = {
		sType = .PHYSICAL_DEVICE_FEATURES_2,
		pNext = &features.dynamic_state,
	}
	vk.GetPhysicalDeviceFeatures2(physical_device, &features.core)
}

@(private = "file")
device_profile_supported :: proc(features: ^DeviceFeatures, profile: DeviceProfile) -> bool {
	common := bool(
		features.v13.dynamicRendering &&
		features.v13.synchronization2 &&
		features.v12.timelineSemaphore &&
		features.v12.bufferDeviceAddress &&
		features.v12.scalarBlockLayout &&
		features.v12.descriptorBindingPartiallyBound &&
		features.v12.runtimeDescriptorArray &&
		features.v12.descriptorBindingSampledImageUpdateAfterBind &&
		features.v12.descriptorBindingStorageImageUpdateAfterBind &&
		features.v12.descriptorBindingUpdateUnusedWhilePending &&
		features.v11.shaderDrawParameters,
	)
	switch profile {
	case .Engine:
		return common && bool(
			features.dynamic_state.extendedDynamicState &&
			features.core.features.samplerAnisotropy &&
			features.core.features.sampleRateShading &&
			features.core.features.depthClamp &&
			features.core.features.multiDrawIndirect &&
			features.core.features.drawIndirectFirstInstance,
		)
	case .UI:
		return common && bool(features.v12.shaderSampledImageArrayNonUniformIndexing)
	}
	return false
}

@(private = "file")
physical_device_rank :: proc(physical_device: vk.PhysicalDevice, prefer: GpuPreference) -> int {
	props: vk.PhysicalDeviceProperties
	vk.GetPhysicalDeviceProperties(physical_device, &props)
	#partial switch props.deviceType {
	case .DISCRETE_GPU:
		return 0 if prefer == .High_Performance else 1
	case .INTEGRATED_GPU:
		return 1 if prefer == .High_Performance else 0
	case .VIRTUAL_GPU:
		return 2
	}
	return 3
}

@(private = "file")
physical_device_name :: proc(physical_device: vk.PhysicalDevice) -> string {
	props: vk.PhysicalDeviceProperties
	vk.GetPhysicalDeviceProperties(physical_device, &props)
	return strings.clone_from_cstring(cstring(raw_data(props.deviceName[:])), context.temp_allocator)
}

@(private = "file")
physical_device_pick :: proc(
	ctx: ^Context,
	desc: DeviceDesc,
) -> (
	physical_device: vk.PhysicalDevice,
	family: u32,
	dual_source_blend: bool,
	ok: bool,
) {
	device_count: u32 = 0
	vk.EnumeratePhysicalDevices(ctx.instance, &device_count, nil)
	if device_count == 0 {
		log.errorf("No Vulkan physical devices found")
		return
	}

	physical_devices := make([]vk.PhysicalDevice, device_count, context.temp_allocator)
	vk.EnumeratePhysicalDevices(ctx.instance, &device_count, raw_data(physical_devices))
	Ranked :: struct {
		device: vk.PhysicalDevice,
		rank:   int,
	}
	ranked := make([]Ranked, device_count, context.temp_allocator)
	for device, i in physical_devices do ranked[i] = {device, physical_device_rank(device, desc.prefer)}
	slice.stable_sort_by(ranked, proc(a, b: Ranked) -> bool {
		return a.rank < b.rank
	})

	for entry in ranked {
		candidate := entry.device
		candidate_family, family_ok := graphics_queue_find(ctx, candidate, desc.present_to)
		if !family_ok {
			log.warnf("%s: no queue family does graphics, compute and present", physical_device_name(candidate))
			continue
		}
		features: DeviceFeatures
		device_features_query(candidate, &features)
		if !device_profile_supported(&features, desc.profile) {
			log.warnf("%s: missing features the %v profile requires", physical_device_name(candidate), desc.profile)
			continue
		}
		return candidate, candidate_family, bool(features.core.features.dualSrcBlend), true
	}

	log.errorf("No Vulkan device meets the %v profile's requirements", desc.profile)
	return
}

@(private = "file")
graphics_queue_find :: proc(ctx: ^Context, physical_device: vk.PhysicalDevice, present_to: Surface) -> (u32, bool) {
	queue_fam_count: u32 = 0
	vk.GetPhysicalDeviceQueueFamilyProperties2(physical_device, &queue_fam_count, nil)
	queue_fam_props := make([]vk.QueueFamilyProperties2, queue_fam_count, context.temp_allocator)
	for &p in queue_fam_props {p.sType = .QUEUE_FAMILY_PROPERTIES_2}
	vk.GetPhysicalDeviceQueueFamilyProperties2(physical_device, &queue_fam_count, raw_data(queue_fam_props))

	for i in 0 ..< queue_fam_count {
		flags := queue_fam_props[i].queueFamilyProperties.queueFlags
		if .GRAPHICS in flags && .COMPUTE in flags && queue_family_presents(ctx, physical_device, i, present_to) {
			return i, true
		}
	}
	return 0, false
}

@(private = "file")
logical_device_create :: proc(ctx: ^Context, profile: DeviceProfile) -> bool {
	enabled_features_13 := vk.PhysicalDeviceVulkan13Features {
		sType            = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
		dynamicRendering = true,
		synchronization2 = true,
	}
	enabled_features_12 := vk.PhysicalDeviceVulkan12Features {
		sType                                        = .PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
		pNext                                        = &enabled_features_13,
		timelineSemaphore                            = true,
		bufferDeviceAddress                          = true,
		scalarBlockLayout                            = true,
		descriptorBindingPartiallyBound              = true,
		runtimeDescriptorArray                       = true,
		descriptorBindingSampledImageUpdateAfterBind = true,
		descriptorBindingStorageImageUpdateAfterBind = true,
		descriptorBindingUpdateUnusedWhilePending    = true,
	}
	enabled_features_11 := vk.PhysicalDeviceVulkan11Features {
		sType                = .PHYSICAL_DEVICE_VULKAN_1_1_FEATURES,
		pNext                = &enabled_features_12,
		shaderDrawParameters = true,
	}
	enabled_extended_dynamic_state_features := vk.PhysicalDeviceExtendedDynamicStateFeaturesEXT {
		sType                = .PHYSICAL_DEVICE_EXTENDED_DYNAMIC_STATE_FEATURES_EXT,
		pNext                = &enabled_features_11,
		extendedDynamicState = true,
	}
	enabled_features := vk.PhysicalDeviceFeatures2 {
		sType = .PHYSICAL_DEVICE_FEATURES_2,
		pNext = &enabled_features_11,
		features = {dualSrcBlend = b32(ctx.dual_source_blend)},
	}

	device_extensions := make([dynamic]cstring, context.temp_allocator)
	if ctx.presentable do append(&device_extensions, vk.KHR_SWAPCHAIN_EXTENSION_NAME)

	pw := vk.PhysicalDevicePresentWaitFeaturesKHR{sType = .PHYSICAL_DEVICE_PRESENT_WAIT_FEATURES_KHR, presentWait = true}
	pid := vk.PhysicalDevicePresentIdFeaturesKHR{sType = .PHYSICAL_DEVICE_PRESENT_ID_FEATURES_KHR, pNext = &pw, presentId = true}
	lat_on = os.get_env("VEIL_PROBE", context.temp_allocator) == "latency"
	lat_wait = os.get_env("VEIL_PROBE_FIX", context.temp_allocator) != ""
	sm := vk.PhysicalDeviceSwapchainMaintenance1FeaturesKHR{sType = .PHYSICAL_DEVICE_SWAPCHAIN_MAINTENANCE_1_FEATURES_KHR, swapchainMaintenance1 = true}
	lat_no_old = os.get_env("VEIL_NO_OLD", context.temp_allocator) != ""
	if lat_scale {
		enabled_features_13.pNext = &sm
		append(&device_extensions, vk.EXT_SWAPCHAIN_MAINTENANCE_1_EXTENSION_NAME)
	}
	if lat_on {
		enabled_features_13.pNext = &pid
		append(&device_extensions, vk.KHR_PRESENT_ID_EXTENSION_NAME, vk.KHR_PRESENT_WAIT_EXTENSION_NAME)
	}

	switch profile {
	case .Engine:
		enabled_features.pNext = &enabled_extended_dynamic_state_features
		enabled_features.features.samplerAnisotropy = true
		enabled_features.features.sampleRateShading = true
		enabled_features.features.imageCubeArray = true
		enabled_features.features.depthClamp = true
		enabled_features.features.multiDrawIndirect = true
		enabled_features.features.drawIndirectFirstInstance = true
		append(&device_extensions, vk.EXT_EXTENDED_DYNAMIC_STATE_EXTENSION_NAME)
	case .UI:
		enabled_features_12.shaderSampledImageArrayNonUniformIndexing = true
	}

	queue_priorities := []f32{1.0}
	gfx_queue_info := vk.DeviceQueueCreateInfo {
		sType            = .DEVICE_QUEUE_CREATE_INFO,
		queueFamilyIndex = ctx.gfx_queue_fam_idx,
		queueCount       = 1,
		pQueuePriorities = raw_data(queue_priorities),
	}

	when ODIN_OS == .Darwin {
		// Required by the spec whenever the device advertises it, which MoltenVK does.
		append(&device_extensions, vk.KHR_PORTABILITY_SUBSET_EXTENSION_NAME)
	}

	dev_create_info := vk.DeviceCreateInfo {
		sType                   = .DEVICE_CREATE_INFO,
		pNext                   = &enabled_features,
		queueCreateInfoCount    = 1,
		pQueueCreateInfos       = &gfx_queue_info,
		enabledExtensionCount   = u32(len(device_extensions)),
		ppEnabledExtensionNames = raw_data(device_extensions),
		pEnabledFeatures        = nil,
	}

	if result := vk.CreateDevice(ctx.physical_device, &dev_create_info, nil, &ctx.device); result != .SUCCESS {
		log.errorf("vkCreateDevice failed: %v", result)
		return false
	}

	vk.load_proc_addresses_device(ctx.device)
	vk.GetDeviceQueue(ctx.device, ctx.gfx_queue_fam_idx, 0, &ctx.graphics_queue)
	if ctx.graphics_queue == nil {
		log.errorf("Could not get graphics queue")
		return false
	}

	return true
}

vma_init :: proc(ctx: ^Context, profile: DeviceProfile) {
	vulkan_functions := vma.create_vulkan_functions()

	create_info := vma.Allocator_Create_Info {
		flags              = {.Buffer_Device_Address},
		instance           = ctx.instance,
		physical_device    = ctx.physical_device,
		device             = ctx.device,
		vulkan_api_version = ctx.api_version,
		vulkan_functions   = &vulkan_functions,
	}
	// A UI needs little memory, and the default blocks of up to 256 MiB would stay mostly empty.
	if profile == .UI do create_info.preferred_large_heap_block_size = 16 * 1024 * 1024

	vk_check(vma.create_allocator(create_info, &ctx.vma_allocator))
}

// VK_EXT_memory_budget isn't enabled, so these are VMA's estimates: usage is what VMA allocated
// (not other processes), budget is ~80% of the heap size.
memory_budget :: proc(ctx: ^Context) -> (usage, budget: u64) {
	props: vk.PhysicalDeviceMemoryProperties
	vk.GetPhysicalDeviceMemoryProperties(ctx.physical_device, &props)
	budgets: [vk.MAX_MEMORY_HEAPS]vma.Budget
	vma.get_heap_budgets(ctx.vma_allocator, &budgets[0])
	for heap, i in props.memoryHeaps[:props.memoryHeapCount] {
		if .DEVICE_LOCAL not_in heap.flags do continue
		usage += u64(budgets[i].usage)
		budget += u64(budgets[i].budget)
	}
	return
}

vk_messenger_callback :: proc "system" (
	messageSeverity: vk.DebugUtilsMessageSeverityFlagsEXT,
	messageTypes: vk.DebugUtilsMessageTypeFlagsEXT,
	pCallbackData: ^vk.DebugUtilsMessengerCallbackDataEXT,
	pUserData: rawptr,
) -> b32 {
	ctx := cast(^Context)pUserData
	context = runtime.default_context()
	context.logger = ctx.logger

	level: log.Level
	if .ERROR in messageSeverity {
		level = .Error
	} else if .WARNING in messageSeverity {
		level = .Warning
	} else if .INFO in messageSeverity {
		level = .Info
	} else {
		level = .Debug
	}

	log.logf(level, "vulkan[%v]: %s", messageTypes, pCallbackData.pMessage)

	when ODIN_DEBUG {
		if .ERROR in messageSeverity {
			runtime.debug_trap()
		}
	}

	return false
}

vk_check :: #force_inline proc(result: vk.Result, message := "Vulkan Error", loc := #caller_location) {
	if result != .SUCCESS {
		log.panicf("[Vulkan Failure] %s: %v", message, result, location = loc)
	}
}

vk_get_physical_device_properties :: proc(ctx: ^Context) -> vk.PhysicalDeviceProperties {
	properties: vk.PhysicalDeviceProperties
	vk.GetPhysicalDeviceProperties(ctx.physical_device, &properties)
	return properties
}

vk_get_physical_device_format_properties :: proc(ctx: ^Context, format: vk.Format) -> vk.FormatProperties {
	format_props: vk.FormatProperties
	vk.GetPhysicalDeviceFormatProperties(ctx.physical_device, format, &format_props)
	return format_props
}

vk_get_max_bindless_textures_per_stage :: proc(ctx: ^Context) -> u32 {
	descriptor_indexing_props := vk.PhysicalDeviceDescriptorIndexingProperties {
		sType = .PHYSICAL_DEVICE_DESCRIPTOR_INDEXING_PROPERTIES,
	}
	props2 := vk.PhysicalDeviceProperties2 {
		sType = .PHYSICAL_DEVICE_PROPERTIES_2,
		pNext = &descriptor_indexing_props,
	}
	vk.GetPhysicalDeviceProperties2(ctx.physical_device, &props2)
	return descriptor_indexing_props.maxPerStageDescriptorUpdateAfterBindSampledImages
}

vk_get_max_usable_sample_count :: proc(ctx: ^Context) -> u32 {
	properties := vk_get_physical_device_properties(ctx)
	counts := properties.limits.framebufferColorSampleCounts & properties.limits.framebufferDepthSampleCounts

	if ._64 in counts {return 64}
	if ._32 in counts {return 32}
	if ._16 in counts {return 16}
	if ._8 in counts {return 8}
	if ._4 in counts {return 4}
	if ._2 in counts {return 2}
	return 1
}
