#+private
package backend

import vk "vendor:vulkan"

Releasable :: union {
	ImageSlot,
	BufferSlot,
	ShaderSlot,
	Pipeline,
	RetiredSwapchain,
}

PendingRelease :: struct {
	retire_value: u64,
	resource:     Releasable,
}

release_deferred :: proc(ctx: ^Context, resource: Releasable) {
	append(&ctx.pending_releases, PendingRelease{retire_value = ctx.frame_index + 1, resource = resource})
}

release_completed :: proc(ctx: ^Context) {
	completed: u64
	vk_check(vk.GetSemaphoreCounterValue(ctx.device, ctx.timeline_semaphore, &completed))
	release_up_to(ctx, completed)
}

release_all :: proc(ctx: ^Context) {
	release_up_to(ctx, max(u64))
}

@(private = "file")
release_up_to :: proc(ctx: ^Context, value: u64) {
	done := 0
	for pending in ctx.pending_releases {
		if pending.retire_value > value do break
		switch resource in pending.resource {
		case ImageSlot:
			image_slot_release(ctx, resource)
		case BufferSlot:
			buffer_slot_release(ctx, resource)
		case ShaderSlot:
			shader_slot_release(ctx, resource)
		case Pipeline:
			vk.DestroyPipeline(ctx.device, resource.pipeline, nil)
		case RetiredSwapchain:
			retired_swapchain_release(ctx, resource)
		}
		done += 1
	}
	remove_range(&ctx.pending_releases, 0, done)
}
