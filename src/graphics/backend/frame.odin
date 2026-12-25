package backend

import "core:log"
import "core:time"

x_sum: [3]f64
x_n: int

frame_begin :: proc(ctx: ^Context, swapchain: ^Swapchain, width, height: u32) -> (cmd: CommandBuffer, ok: bool) {
	if width == 0 || height == 0 do return {}, false

	frame_wait_before_render(ctx)
	if swapchain.require_recreate || swapchain.requested != {width, height} {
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
	t0 := time.tick_now()
	cmd_end_recording(cmd)
	t1 := time.tick_now()
	queue_submit_frame(ctx, cmd, swapchain)
	t2 := time.tick_now()
	result := queue_present_frame(ctx, swapchain)
	t3 := time.tick_now()
	x_n += 1
	if x_n > 120 {
		x_sum[0] += time.duration_milliseconds(time.tick_diff(t0, t1))
		x_sum[1] += time.duration_milliseconds(time.tick_diff(t1, t2))
		x_sum[2] += time.duration_milliseconds(time.tick_diff(t2, t3))
	}
	if x_n == 400 do log.errorf("X end %.3f submit %.3f present %.3f", x_sum[0] / 280, x_sum[1] / 280, x_sum[2] / 280)
	if result != .Success do swapchain.require_recreate = true
	return result != .OutOfDate
}
