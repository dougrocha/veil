package backend

import "core:log"

import vk "vendor:vulkan"
import "core:time"

Swapchain :: struct {
	handle:              vk.SwapchainKHR,
	images:              []vk.Image,
	// Signaled by the frame's submit, waited on by present. One per image, not per frame in
	// flight: the presentation engine can still hold it after that frame's fence has passed.
	present_semaphores:  []vk.Semaphore,
	require_recreate:    bool,
	requested:           Extent2D,
	extent:              Extent2D,
	current_image_index: u32,
	present_mode:        PresentMode,
	surface:             Surface,
	format:              Format,
	direct:              bool,
	readable:            bool,
	first_use_stage:     vk.PipelineStageFlags2,
	backbuffers:         []Image,
}

@(private)
RetiredSwapchain :: struct {
	handle:             vk.SwapchainKHR,
	surface:            Surface,
	backbuffers:        []ImageSlot,
	present_semaphores: []vk.Semaphore,
}

SwapchainDesc :: struct {
	width, height: u32,
	format:        Format,
	present_mode:  PresentMode,
	direct:        bool,
	readable:      bool,
}

swapchain_create :: proc(ctx: ^Context, surface: Surface, desc: SwapchainDesc) -> (Swapchain, bool) {
	if !surface_format_supported(ctx, surface, desc.format) {
		log.errorf("the surface cannot present %v", desc.format)
		return {}, false
	}
	mode := desc.present_mode
	if !present_mode_supported(ctx, surface, mode) {
		log.warnf("present mode %v not supported by the surface, falling back to Fifo", mode)
		mode = .Fifo
	}
	if mode != .Fifo do log.infof("present mode: %v", mode)

	swapchain := Swapchain {
		surface         = surface,
		format          = desc.format,
		present_mode    = mode,
		direct          = desc.direct,
		readable        = desc.readable,
		first_use_stage = {.COLOR_ATTACHMENT_OUTPUT} if desc.direct else {.TRANSFER},
	}
	swapchain_build(ctx, &swapchain, desc.width, desc.height, 0)
	return swapchain, true
}

swapchain_recreate :: proc(ctx: ^Context, swapchain: ^Swapchain, width, height: u32) {
	t0 := time.tick_now()
	defer append(&t_recreate, time.duration_milliseconds(time.tick_since(t0)))
	old := swapchain^
	swapchain_build(ctx, swapchain, width, height, old.handle)
	release_deferred(ctx, swapchain_retire(ctx, &old))
}

@(private = "file")
present_mode_to_vk :: proc(mode: PresentMode) -> vk.PresentModeKHR {
	switch mode {
	case .Fifo:
		return .FIFO
	case .Mailbox:
		return .MAILBOX
	case .Immediate:
		return .IMMEDIATE
	}
	return .FIFO
}

@(private = "file")
present_mode_supported :: proc(ctx: ^Context, surface: Surface, mode: PresentMode) -> bool {
	if mode == .Fifo do return true // required by the spec

	count: u32
	vk_check(vk.GetPhysicalDeviceSurfacePresentModesKHR(ctx.physical_device, surface.handle, &count, nil))
	modes := make([]vk.PresentModeKHR, count, context.temp_allocator)
	vk_check(vk.GetPhysicalDeviceSurfacePresentModesKHR(ctx.physical_device, surface.handle, &count, raw_data(modes)))

	for m in modes[:count] {
		if m == present_mode_to_vk(mode) do return true
	}
	return false
}

@(private = "file")
surface_format_supported :: proc(ctx: ^Context, surface: Surface, format: Format) -> bool {
	count: u32
	vk_check(vk.GetPhysicalDeviceSurfaceFormatsKHR(ctx.physical_device, surface.handle, &count, nil))
	formats := make([]vk.SurfaceFormatKHR, count, context.temp_allocator)
	vk_check(vk.GetPhysicalDeviceSurfaceFormatsKHR(ctx.physical_device, surface.handle, &count, raw_data(formats)))

	wanted := format_to_vk(format)
	for supported in formats[:count] {
		if supported.format == wanted && supported.colorSpace == .SRGB_NONLINEAR do return true
	}
	return false
}

@(private = "file")
swapchain_build :: proc(ctx: ^Context, swapchain: ^Swapchain, width, height: u32, old_handle: vk.SwapchainKHR) {
	swapchain.requested = {width, height}
	swapchain.require_recreate = false
	swapchain.current_image_index = 0
	present_mode := swapchain.present_mode

	tq := time.tick_now()
	surface_caps: vk.SurfaceCapabilitiesKHR
	vk_check(vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(ctx.physical_device, swapchain.surface.handle, &surface_caps))

	append(&t_caps, time.duration_milliseconds(time.tick_since(tq)))
	// A defined currentExtent must be used as-is; 0xFFFFFFFF means the surface takes our size.
	if surface_caps.currentExtent.width != max(u32) {
		swapchain.extent = {surface_caps.currentExtent.width, surface_caps.currentExtent.height}
	} else {
		swapchain.extent = {
			clamp(width, surface_caps.minImageExtent.width, surface_caps.maxImageExtent.width),
			clamp(height, surface_caps.minImageExtent.height, surface_caps.maxImageExtent.height),
		}
	}

	requested_image_count := max(2, surface_caps.minImageCount)
	// Without vsync, a spare image lets acquire return while one image is queued and another is
	// on screen; with only the minimum, Mailbox blocks on the display like Fifo.
	if present_mode != .Fifo {
		requested_image_count = max(requested_image_count, surface_caps.minImageCount + 1)
	}
	if surface_caps.maxImageCount > 0 {
		requested_image_count = min(requested_image_count, surface_caps.maxImageCount)
	}

	image_usage := vk.ImageUsageFlags{.COLOR_ATTACHMENT, .TRANSFER_DST}
	if swapchain.readable do image_usage += {.TRANSFER_SRC}

	create_info := vk.SwapchainCreateInfoKHR {
		sType            = .SWAPCHAIN_CREATE_INFO_KHR,
		surface          = swapchain.surface.handle,
		minImageCount    = u32(requested_image_count),
		imageFormat      = format_to_vk(swapchain.format),
		imageColorSpace  = .SRGB_NONLINEAR,
		imageExtent      = {swapchain.extent.width, swapchain.extent.height},
		imageArrayLayers = 1,
		imageUsage       = image_usage,
		imageSharingMode = .EXCLUSIVE,
		preTransform     = surface_caps.currentTransform,
		compositeAlpha   = {.OPAQUE},
		presentMode      = present_mode_to_vk(present_mode),
		clipped          = true,
		oldSwapchain     = old_handle,
	}
	scaling := vk.SwapchainPresentScalingCreateInfoKHR{sType = .SWAPCHAIN_PRESENT_SCALING_CREATE_INFO_KHR, scalingBehavior = {.STRETCH}}
	if lat_scale do create_info.pNext = &scaling
	tc := time.tick_now()
	if lat_no_old do create_info.oldSwapchain = 0
	vk_check(vk.CreateSwapchainKHR(ctx.device, &create_info, nil, &swapchain.handle))
	append(&t_create, time.duration_milliseconds(time.tick_since(tc)))

	image_count: u32 = 0
	vk.GetSwapchainImagesKHR(ctx.device, swapchain.handle, &image_count, nil)
	swapchain.images = make([]vk.Image, image_count)
	vk.GetSwapchainImagesKHR(ctx.device, swapchain.handle, &image_count, raw_data(swapchain.images))

	swapchain.present_semaphores = make([]vk.Semaphore, image_count)
	for &sem in swapchain.present_semaphores {
		sem = binary_semaphore_create(ctx)
	}

	if swapchain.direct {
		desc := image_desc_default(
			{swapchain.extent.width, swapchain.extent.height, 1},
			swapchain.format,
			{.ColorAttachment, .TransferDst},
		)
		if swapchain.readable do desc.usage += {.TransferSrc}
		swapchain.backbuffers = make([]Image, image_count)
		for &backbuffer, i in swapchain.backbuffers {
			backbuffer = image_adopt(ctx, swapchain.images[i], desc)
		}
	}
}

swapchain_destroy :: proc(ctx: ^Context, swapchain: ^Swapchain) {
	retired_swapchains_release_now(ctx, swapchain.surface)
	retired_swapchain_release(ctx, swapchain_retire(ctx, swapchain))
}

@(private = "file")
swapchain_retire :: proc(ctx: ^Context, swapchain: ^Swapchain) -> RetiredSwapchain {
	retired := RetiredSwapchain {
		handle             = swapchain.handle,
		surface            = swapchain.surface,
		present_semaphores = swapchain.present_semaphores,
	}
	if len(swapchain.backbuffers) > 0 {
		retired.backbuffers = make([]ImageSlot, len(swapchain.backbuffers))
		for backbuffer, i in swapchain.backbuffers {
			retired.backbuffers[i] = image_slot_take(ctx, backbuffer)
		}
	}
	delete(swapchain.backbuffers)
	delete(swapchain.images)
	return retired
}

@(private)
retired_swapchain_release :: proc(ctx: ^Context, retired: RetiredSwapchain) {
	for slot in retired.backbuffers do image_slot_release(ctx, slot)
	delete(retired.backbuffers)
	for sem in retired.present_semaphores do vk.DestroySemaphore(ctx.device, sem, nil)
	delete(retired.present_semaphores)
	vk.DestroySwapchainKHR(ctx.device, retired.handle, nil)
}

@(private = "file")
retired_swapchains_release_now :: proc(ctx: ^Context, surface: Surface) {
	kept := 0
	for pending in ctx.pending_releases {
		if retired, is_swapchain := pending.resource.(RetiredSwapchain); is_swapchain && retired.surface == surface {
			retired_swapchain_release(ctx, retired)
			continue
		}
		ctx.pending_releases[kept] = pending
		kept += 1
	}
	resize(&ctx.pending_releases, kept)
}

swapchain_acquire_next_image :: proc(
	ctx: ^Context,
	swapchain: ^Swapchain,
	frame_sync: ^FrameSync,
) -> AcquireImageResult {
	image_index: u32
	acquire_result := vk.AcquireNextImageKHR(
		ctx.device,
		swapchain.handle,
		max(u64),
		frame_sync.image_acquired_semaphore,
		0,
		&image_index,
	)
	swapchain.current_image_index = image_index

	#partial switch acquire_result {
	case .SUCCESS:
		return .Success
	case .ERROR_OUT_OF_DATE_KHR:
		return .OutOfDate
	case .SUBOPTIMAL_KHR:
		return .Suboptimal
	case .NOT_READY, .TIMEOUT:
		return .NotReady
	case:
		log.panicf("vkAcquireNextImageKHR failed: %v", acquire_result)
	}
}

// First transition of a just-acquired swapchain image. The source is UNDEFINED (the previous
// contents are discarded on purpose; the blit overwrites the whole image), but not "no prior
// access": the presentation engine may still be reading it until the acquire semaphore wait.
@(private = "file")
swapchain_acquire_barrier :: proc(cmd: CommandBuffer, swapchain: ^Swapchain, dst: ImageStateKind) {
	dst := IMAGE_STATES[dst]
	barrier := vk.ImageMemoryBarrier2 {
		sType               = .IMAGE_MEMORY_BARRIER_2,
		srcStageMask        = swapchain.first_use_stage,
		srcAccessMask       = {},
		oldLayout           = .UNDEFINED,
		dstStageMask        = dst.stage,
		dstAccessMask       = dst.access,
		newLayout           = dst.layout,
		srcQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		dstQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		image               = swapchain.images[swapchain.current_image_index],
		subresourceRange    = {{.COLOR}, 0, 1, 0, 1},
	}
	dep_info := vk.DependencyInfo {
		sType                   = .DEPENDENCY_INFO,
		imageMemoryBarrierCount = 1,
		pImageMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep_info)
}

@(private)
swapchain_backbuffer_acquire :: proc(cmd: CommandBuffer, swapchain: ^Swapchain) {
	swapchain_acquire_barrier(cmd, swapchain, .Color_Write)
	image_assume_state(cmd.ctx, swapchain.backbuffers[swapchain.current_image_index], .Color_Write)
}

present_blit :: proc(cmd: CommandBuffer, swapchain: ^Swapchain, src: Image) {
	image_barrier(cmd, src, .Transfer_Src, ImageAspectFlags{.Color})
	swapchain_acquire_barrier(cmd, swapchain, .Transfer_Dst)
	copy_image_to_image(
		cmd,
		image_slot(cmd.ctx, src).image,
		swapchain.images[swapchain.current_image_index],
		swapchain.extent,
		swapchain.extent,
	)
	image_barrier_raw(
		cmd,
		swapchain.images[swapchain.current_image_index],
		.Transfer_Dst,
		.Present,
		image_aspect_to_vk({.Color}),
	)
}

queue_present_frame :: proc(ctx: ^Context, swapchain: ^Swapchain) -> PresentFrameResult {
	sem := swapchain.present_semaphores[swapchain.current_image_index]
	handle := swapchain.handle
	idx := swapchain.current_image_index

	lat_id += 1
	pid := vk.PresentIdKHR{sType = .PRESENT_ID_KHR, swapchainCount = 1, pPresentIds = &lat_id}
	lat_q[lat_id % 64] = lat_poll
	defer sync_atomic_store(&lat_last, lat_id)
	present_info := vk.PresentInfoKHR {
		pNext              = &pid if lat_on else nil,
		sType              = .PRESENT_INFO_KHR,
		waitSemaphoreCount = 1,
		pWaitSemaphores    = &sem,
		swapchainCount     = 1,
		pSwapchains        = &handle,
		pImageIndices      = &idx,
	}

	present_result := vk.QueuePresentKHR(ctx.graphics_queue, &present_info)

	#partial switch present_result {
	case .SUCCESS:
		return .Success
	case .ERROR_OUT_OF_DATE_KHR:
		return .OutOfDate
	case .SUBOPTIMAL_KHR:
		return .Suboptimal
	case:
		// The present may not have been queued, leaving the present semaphore's state unknown;
		// nothing here is safely recoverable.
		log.panicf("vkQueuePresentKHR failed: %v", present_result)
	}
}
