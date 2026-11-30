package backend

frame_begin :: proc(ctx: ^Context, swapchain: ^Swapchain, width, height: u32) -> (cmd: CommandBuffer, ok: bool) {
	if width == 0 || height == 0 do return {}, false

	if swapchain.require_recreate || swapchain.requested != {width, height} {
		device_wait_idle(ctx)
		swapchain_recreate(ctx, swapchain, width, height)
	}

	frame_wait_before_render(ctx)
	frame_sync := current_frame_sync(ctx)

	switch swapchain_acquire_next_image(ctx, swapchain, frame_sync) {
	case .Success:
	case .Suboptimal:
		swapchain.require_recreate = true
	case .OutOfDate:
		swapchain.require_recreate = true
		return {}, false
	case .NotReady:
		return {}, false
	}

	cmd = frame_sync.command_buffer
	cmd_begin_recording(cmd)
	return cmd, true
}

frame_end :: proc(ctx: ^Context, swapchain: ^Swapchain, cmd: CommandBuffer, present: Image) {
	present_blit(cmd, swapchain, present)
	cmd_end_recording(cmd)

	queue_submit_frame(ctx, cmd, swapchain)
	switch queue_present_frame(ctx, swapchain) {
	case .Success:
	case .OutOfDate, .Suboptimal:
		swapchain.require_recreate = true
	}
}

frame_slot :: proc(ctx: ^Context) -> int {
	return int(ctx.frame_index % MAX_FRAMES_IN_FLIGHT)
}
