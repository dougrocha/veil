package backend

import "core:time"

import vk "vendor:vulkan"

@(private)
begin_immediate_submit :: proc(ctx: ^Context) -> CommandBuffer {
	alloc_info := vk.CommandBufferAllocateInfo {
		sType              = .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool        = ctx.upload_pool,
		level              = .PRIMARY,
		commandBufferCount = 1,
	}
	cmd: vk.CommandBuffer
	vk_check(vk.AllocateCommandBuffers(ctx.device, &alloc_info, &cmd))
	vk_check(
		vk.BeginCommandBuffer(
			cmd,
			&vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}},
		),
	)
	return CommandBuffer{handle = cmd, ctx = ctx}
}

@(private)
end_immediate_submit :: proc(ctx: ^Context, cmd: CommandBuffer) {
	cmd := cmd.handle
	vk_check(vk.EndCommandBuffer(cmd))

	cmd_info := vk.CommandBufferSubmitInfo {
		sType         = .COMMAND_BUFFER_SUBMIT_INFO,
		commandBuffer = cmd,
	}
	submit_info := vk.SubmitInfo2 {
		sType                  = .SUBMIT_INFO_2,
		commandBufferInfoCount = 1,
		pCommandBufferInfos    = &cmd_info,
	}

	t0 := time.tick_now()
	vk_check(vk.QueueSubmit2(ctx.graphics_queue, 1, &submit_info, 0))
	vk_check(vk.QueueWaitIdle(ctx.graphics_queue))
	ls_add(.SubmitWait, t0)
	vk.FreeCommandBuffers(ctx.device, ctx.upload_pool, 1, &cmd)
}

@(deferred_in_out = end_immediate_submit)
immediate_submit :: proc(ctx: ^Context) -> (cmd: CommandBuffer) {
	return begin_immediate_submit(ctx)
}

cmd_begin_recording :: proc(cmd: CommandBuffer) {
	frame_sync := current_frame_sync(cmd.ctx)
	vk.ResetCommandPool(cmd.ctx.device, frame_sync.command_pool, {})

	begin_info := vk.CommandBufferBeginInfo {
		sType = .COMMAND_BUFFER_BEGIN_INFO,
		flags = {.ONE_TIME_SUBMIT},
	}
	vk_check(vk.BeginCommandBuffer(cmd.handle, &begin_info))
}

cmd_end_recording :: proc(cmd: CommandBuffer) {
	vk_check(vk.EndCommandBuffer(cmd.handle))
}

cmd_set_depth_bias :: proc(cmd: RenderEncoder, bias, clamp, slope: f32) {
	vk.CmdSetDepthBias(cmd.handle, bias, clamp, slope)
}

cmd_draw :: proc(
	cmd: RenderEncoder,
	vertex_count: u32 = 3,
	instance_count: u32 = 1,
	first_vertex: u32 = 0,
	first_instance: u32 = 0,
) {
	vk.CmdDraw(cmd.handle, vertex_count, instance_count, first_vertex, first_instance)
}

cmd_draw_points :: proc(cmd: RenderEncoder, vertex_count: u32, instance_count: u32 = 1, first_vertex: u32 = 0) {
	vk.CmdDraw(cmd.handle, vertex_count, instance_count, first_vertex, 0)
}

cmd_bind_index_buffer :: proc(cmd: RenderEncoder, index_buffer: Buffer(u32)) {
	vk.CmdBindIndexBuffer(cmd.handle, buffer_slot(cmd.ctx, index_buffer).buffer, 0, .UINT32)
}

cmd_draw_indexed :: proc(
	cmd: RenderEncoder,
	index_count: u32,
	instance_count: u32 = 1,
	first_index: u32 = 0,
	vertex_offset: i32 = 0,
	first_instance: u32 = 0,
) {
	vk.CmdDrawIndexed(cmd.handle, index_count, instance_count, first_index, vertex_offset, first_instance)
}

cmd_draw_indexed_indirect :: proc(cmd: RenderEncoder, buffer: Buffer($T), offset: u64, draw_count, stride: u32) {
	assert(stride >= size_of(T) && stride % 4 == 0, "cmd_draw_indexed_indirect: invalid stride")
	assert(.Indirect in buffer_desc(cmd.ctx, buffer).usage, "cmd_draw_indexed_indirect: buffer lacks indirect usage")
	handle := buffer_slot(cmd.ctx, buffer).buffer
	limit := max(cmd.ctx.max_draw_indirect_count, 1)
	for first: u32 = 0; first < draw_count; first += limit {
		count := min(limit, draw_count - first)
		vk.CmdDrawIndexedIndirect(cmd.handle, handle, vk.DeviceSize(offset + u64(first) * u64(stride)), count, stride)
	}
}

cmd_dispatch :: proc(cmd: ComputeEncoder, x, y, z: u32) {
	vk.CmdDispatch(cmd.handle, x, y, z)
}

cmd_fill_u32 :: proc(cmd: CommandBuffer, buf: Buffer(u32), value: u32) {
	vk.CmdFillBuffer(cmd.handle, buffer_slot(cmd.ctx, buf).buffer, 0, vk.DeviceSize(vk.WHOLE_SIZE), value)
	cmd_barrier_transfer_clear_write_to_compute_read_write(cmd, buf)
}

cmd_clear_color :: proc(cmd: CommandBuffer, img: Image, color: [4]f32) {
	slot := image_slot(cmd.ctx, img)
	value := vk.ClearColorValue {
		float32 = color,
	}
	whole := vk.ImageSubresourceRange {
		aspectMask = {.COLOR},
		levelCount = slot.desc.mip_levels,
		layerCount = slot.desc.array_layers,
	}
	vk.CmdClearColorImage(cmd.handle, slot.image, .TRANSFER_DST_OPTIMAL, &value, 1, &whole)
}

cmd_barrier_transfer_clear_write_to_compute_read_write :: proc(cmd: CommandBuffer, buf: Buffer($T)) {
	barrier := vk.BufferMemoryBarrier2 {
		sType         = .BUFFER_MEMORY_BARRIER_2,
		srcStageMask  = {.CLEAR},
		srcAccessMask = {.TRANSFER_WRITE},
		dstStageMask  = {.COMPUTE_SHADER},
		dstAccessMask = {.SHADER_READ, .SHADER_WRITE},
		buffer        = buffer_slot(cmd.ctx, buf).buffer,
		size          = vk.DeviceSize(vk.WHOLE_SIZE),
	}
	dep := vk.DependencyInfo {
		sType                    = .DEPENDENCY_INFO,
		bufferMemoryBarrierCount = 1,
		pBufferMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep)
}

cmd_barrier_compute_write_to_transfer_read :: proc(cmd: CommandBuffer, buf: Buffer($T)) {
	barrier := vk.BufferMemoryBarrier2 {
		sType         = .BUFFER_MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER},
		srcAccessMask = {.SHADER_WRITE},
		dstStageMask  = {.COPY},
		dstAccessMask = {.TRANSFER_READ},
		buffer        = buffer_slot(cmd.ctx, buf).buffer,
		size          = vk.DeviceSize(vk.WHOLE_SIZE),
	}
	dep := vk.DependencyInfo {
		sType                    = .DEPENDENCY_INFO,
		bufferMemoryBarrierCount = 1,
		pBufferMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep)
}

cmd_barrier_compute_write_to_vertex_read :: proc(cmd: ComputeEncoder) {
	barrier := vk.MemoryBarrier2 {
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER},
		srcAccessMask = {.SHADER_WRITE},
		dstStageMask  = {.VERTEX_SHADER},
		dstAccessMask = {.SHADER_READ},
	}
	dep_info := vk.DependencyInfo {
		sType              = .DEPENDENCY_INFO,
		memoryBarrierCount = 1,
		pMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep_info)
}

cmd_barrier_compute_write_to_draw_read :: proc(cmd: ComputeEncoder) {
	barrier := vk.MemoryBarrier2 {
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER},
		srcAccessMask = {.SHADER_WRITE},
		dstStageMask  = {.VERTEX_SHADER, .DRAW_INDIRECT},
		dstAccessMask = {.SHADER_READ, .INDIRECT_COMMAND_READ},
	}
	dep_info := vk.DependencyInfo {
		sType              = .DEPENDENCY_INFO,
		memoryBarrierCount = 1,
		pMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep_info)
}

cmd_barrier_compute_write_to_fragment_read :: proc(cmd: ComputeEncoder) {
	barrier := vk.MemoryBarrier2 {
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER},
		srcAccessMask = {.SHADER_WRITE},
		dstStageMask  = {.FRAGMENT_SHADER},
		dstAccessMask = {.SHADER_READ},
	}
	dep_info := vk.DependencyInfo {
		sType              = .DEPENDENCY_INFO,
		memoryBarrierCount = 1,
		pMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep_info)
}

cmd_barrier_host_write_to_compute :: proc(cmd: ComputeEncoder) {
	barrier := vk.MemoryBarrier2 {
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.HOST},
		srcAccessMask = {.HOST_WRITE},
		dstStageMask  = {.COMPUTE_SHADER},
		dstAccessMask = {.SHADER_READ, .SHADER_WRITE},
	}
	dep_info := vk.DependencyInfo {
		sType              = .DEPENDENCY_INFO,
		memoryBarrierCount = 1,
		pMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep_info)
}

cmd_barrier_compute_write_to_compute_read :: proc(cmd: ComputeEncoder) {
	barrier := vk.MemoryBarrier2 {
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER},
		srcAccessMask = {.SHADER_WRITE},
		dstStageMask  = {.COMPUTE_SHADER},
		dstAccessMask = {.SHADER_READ, .SHADER_WRITE},
	}
	dep_info := vk.DependencyInfo {
		sType              = .DEPENDENCY_INFO,
		memoryBarrierCount = 1,
		pMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep_info)
}

cmd_barrier_compute_write_to_copy_read :: proc(cmd: ComputeEncoder) {
	barrier := vk.MemoryBarrier2 {
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER},
		srcAccessMask = {.SHADER_WRITE},
		dstStageMask  = {.COPY},
		dstAccessMask = {.TRANSFER_READ},
	}
	dep_info := vk.DependencyInfo {
		sType              = .DEPENDENCY_INFO,
		memoryBarrierCount = 1,
		pMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep_info)
}

cmd_copy_buffer :: proc(cmd: CommandBuffer, src: Buffer($T), dst: Buffer(T), count: int) {
	region := vk.BufferCopy {
		size = vk.DeviceSize(count * size_of(T)),
	}
	vk.CmdCopyBuffer(cmd.handle, buffer_slot(cmd.ctx, src).buffer, buffer_slot(cmd.ctx, dst).buffer, 1, &region)
}

// Host reads of a buffer the GPU just wrote. The queue wait only orders device work, so this barrier is
// what makes the writes visible to the CPU.
cmd_barrier_transfer_write_to_host_read :: proc(cmd: CommandBuffer, buf: Buffer($T)) {
	barrier := vk.BufferMemoryBarrier2 {
		sType         = .BUFFER_MEMORY_BARRIER_2,
		srcStageMask  = {.COPY},
		srcAccessMask = {.TRANSFER_WRITE},
		dstStageMask  = {.HOST},
		dstAccessMask = {.HOST_READ},
		buffer        = buffer_slot(cmd.ctx, buf).buffer,
		size          = vk.DeviceSize(vk.WHOLE_SIZE),
	}
	dep_info := vk.DependencyInfo {
		sType                    = .DEPENDENCY_INFO,
		bufferMemoryBarrierCount = 1,
		pBufferMemoryBarriers    = &barrier,
	}
	vk.CmdPipelineBarrier2(cmd.handle, &dep_info)
}

pipeline_bind_compute :: proc(cmd: ComputeEncoder, pipeline: Pipeline) {
	vk.CmdBindPipeline(cmd.handle, .COMPUTE, pipeline.pipeline)
	vk.CmdBindDescriptorSets(
		cmd.handle,
		.COMPUTE,
		cmd.ctx.bindless.pipeline_layout,
		0,
		1,
		&cmd.ctx.bindless.set,
		0,
		nil,
	)
}

pipeline_push_compute :: proc(cmd: ComputeEncoder, data: ^$T) {
	#assert(size_of(T) <= PUSH_CONSTANT_SIZE)
	vk.CmdPushConstants(cmd.handle, cmd.ctx.bindless.pipeline_layout, PUSH_CONSTANT_STAGES, 0, u32(size_of(T)), data)
}

begin_compute_pass :: proc(cmd: CommandBuffer) -> ComputeEncoder {
	return ComputeEncoder(cmd)
}

end_compute_pass :: proc(encoder: ComputeEncoder) {
}
