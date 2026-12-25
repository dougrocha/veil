package backend

import "core:time"

frame_begin :: proc(ctx: ^Context, swapchain: ^Swapchain, width, height: u32) -> (cmd: CommandBuffer, ok: bool) {
	if width == 0 || height == 0 do return {}, false

	frame_wait_before_render(ctx)
	if lat_last_size != {width, height} {
		lat_last_size = {width, height}
		lat_changed = time.tick_now()
	}
	settled := time.duration_milliseconds(time.tick_since(lat_changed)) > 100
	if lat_scale && !settled && swapchain.requested != {width, height} {
		suppressed += 1
	} else if swapchain.require_recreate || swapchain.requested != {width, height} {
		swapchain_recreate(ctx, swapchain, width, height)
	}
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
	if swapchain.direct do swapchain_backbuffer_acquire(cmd, swapchain)
	return cmd, true
}

frame_backbuffer :: proc(swapchain: ^Swapchain) -> Image {
	return swapchain.backbuffers[swapchain.current_image_index]
}

frame_end :: proc(ctx: ^Context, swapchain: ^Swapchain, cmd: CommandBuffer, present: Image) {
	present_blit(cmd, swapchain, present)
	frame_submit_present(ctx, swapchain, cmd)
}

// False when nothing was presented (OUT_OF_DATE).
@(require_results)
frame_end_direct :: proc(ctx: ^Context, swapchain: ^Swapchain, cmd: CommandBuffer) -> (presented: bool) {
	image_barrier(cmd, frame_backbuffer(swapchain), .Present, ImageAspectFlags{.Color})
	return frame_submit_present(ctx, swapchain, cmd)
}

frame_begin_offscreen :: proc(ctx: ^Context) -> CommandBuffer {
	frame_wait_before_render(ctx)
	cmd := current_frame_sync(ctx).command_buffer
	cmd_begin_recording(cmd)
	return cmd
}

frame_end_offscreen :: proc(ctx: ^Context, cmd: CommandBuffer) {
	cmd_end_recording(cmd)
	queue_submit_frame(ctx, cmd, nil)
}

collect :: proc(ctx: ^Context) {
	release_completed(ctx)
}

frame_slot :: proc(ctx: ^Context) -> int {
	return int(ctx.frame_index % MAX_FRAMES_IN_FLIGHT)
}

@(private = "file")
frame_submit_present :: proc(ctx: ^Context, swapchain: ^Swapchain, cmd: CommandBuffer) -> (presented: bool) {
	cmd_end_recording(cmd)
	queue_submit_frame(ctx, cmd, swapchain)
	result := queue_present_frame(ctx, swapchain)
	if result != .Success do swapchain.require_recreate = true
	return result != .OutOfDate
}
