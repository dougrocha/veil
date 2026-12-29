package backend

import "base:runtime"
import "core:fmt"
import "core:mem"

import vma "shared:odin-vma"
import vk "vendor:vulkan"

import "../../handles"

Buffer :: struct($T: typeid) {
	handle: handles.Handle(BufferSlot),
}

GPUPtr :: struct($T: typeid) {
	address: vk.DeviceAddress,
}

MAX_BUFFERS :: 32768

BufferUsage :: enum {
	Storage,
	Uniform,
	Vertex,
	Index,
	Transfer_Src,
	Transfer_Dst,
	Indirect,
}

BufferUsageFlags :: bit_set[BufferUsage]

BufferMemory :: enum {
	Gpu,
	Upload,
	Shared,
	Readback,
}

BufferDesc :: struct {
	size:   int,
	usage:  BufferUsageFlags,
	memory: BufferMemory,
}

@(private)
BufferSlot :: struct {
	desc:    BufferDesc,
	buffer:  vk.Buffer,
	alloc:   vma.Allocation,
	mapped:  rawptr,
	address: vk.DeviceAddress,
}

@(private = "file")
ADDRESS_USAGE :: BufferUsageFlags{.Storage, .Uniform, .Vertex}

@(private = "file")
buffer_usage_to_vk :: proc(usage: BufferUsageFlags) -> vk.BufferUsageFlags {
	flags: vk.BufferUsageFlags
	if .Storage in usage do flags += {.STORAGE_BUFFER}
	if .Uniform in usage do flags += {.UNIFORM_BUFFER}
	if .Vertex in usage do flags += {.VERTEX_BUFFER}
	if .Index in usage do flags += {.INDEX_BUFFER}
	if .Transfer_Src in usage do flags += {.TRANSFER_SRC}
	if .Transfer_Dst in usage do flags += {.TRANSFER_DST}
	if .Indirect in usage do flags += {.INDIRECT_BUFFER}
	if usage & ADDRESS_USAGE != {} do flags += {.SHADER_DEVICE_ADDRESS}
	return flags
}

@(private = "file")
buffer_memory_to_vma :: proc(memory: BufferMemory) -> vma.Allocation_Create_Flags {
	switch memory {
	case .Gpu:
		return {}
	case .Upload, .Shared:
		// Prefers video memory for a buffer the GPU reads in place. The CPU must only write it, front to back:
		// reading this memory is very slow.
		return {.Mapped, .Host_Access_Sequential_Write}
	case .Readback:
		return {.Mapped, .Host_Access_Random}
	}
	return {}
}

buffers_init :: proc(ctx: ^Context, capacity: u32, allocator: mem.Allocator) {
	ctx.buffers = handles.pool_init(capacity, BufferSlot, allocator)
}

buffers_destroy :: proc(ctx: ^Context) {
	assert(handles.pool_live_count(&ctx.buffers) == 0, "buffers_destroy: buffers still alive")
}

@(private)
buffer_slot :: proc(ctx: ^Context, buf: Buffer($T), loc := #caller_location) -> ^BufferSlot {
	return handles.pool_get_live(&ctx.buffers, buf.handle, loc)
}

buffer_is_valid :: proc(ctx: ^Context, buf: Buffer($T)) -> bool {
	return handles.pool_is_valid(&ctx.buffers, buf.handle)
}

buffer_create :: proc(
	$T: typeid,
	ctx: ^Context,
	count: int,
	usage: BufferUsageFlags,
	memory: BufferMemory,
) -> Buffer(T) {
	desc := BufferDesc {
		size   = size_of(T) * count,
		usage  = usage,
		memory = memory,
	}
	slot := BufferSlot {
		desc = desc,
	}
	alloc_info: vma.Allocation_Info
	vk_check(
		vma.create_buffer(
			ctx.vma_allocator,
			vk.BufferCreateInfo {
				sType = .BUFFER_CREATE_INFO,
				size = vk.DeviceSize(desc.size),
				usage = buffer_usage_to_vk(usage),
			},
			vma.Allocation_Create_Info{usage = .Auto, flags = buffer_memory_to_vma(memory)},
			&slot.buffer,
			&slot.alloc,
			&alloc_info,
		),
	)
	slot.mapped = alloc_info.mapped_data

	if usage & ADDRESS_USAGE != {} {
		addr_info := vk.BufferDeviceAddressInfo {
			sType  = .BUFFER_DEVICE_ADDRESS_INFO,
			buffer = slot.buffer,
		}
		slot.address = vk.GetBufferDeviceAddress(ctx.device, &addr_info)
	}

	return Buffer(T){handle = handles.pool_alloc(&ctx.buffers, slot)}
}

buffer_capacity :: proc(ctx: ^Context, buf: Buffer($T)) -> int {
	return buffer_desc(ctx, buf).size / size_of(T)
}

buffer_grown_capacity :: proc(have, need: int) -> int {
	return have if need <= have else max(need, have * 2)
}

buffer_grow :: proc(ctx: ^Context, buf: ^Buffer($T), need: int, keep := 0) {
	have := buffer_capacity(ctx, buf^)
	if need <= have do return
	assert(keep <= have, "buffer_grow: keeps more than the buffer holds")

	desc := buffer_desc(ctx, buf^)
	grown := buffer_create(T, ctx, buffer_grown_capacity(have, need), desc.usage, desc.memory)
	if keep > 0 {
		cmd := immediate_submit(ctx)
		region := vk.BufferCopy {
			size = vk.DeviceSize(size_of(T) * keep),
		}
		vk.CmdCopyBuffer(cmd.handle, buffer_slot(ctx, buf^).buffer, buffer_slot(ctx, grown).buffer, 1, &region)
	}
	buffer_destroy(ctx, buf^)
	buf^ = grown
}

buffer_destroy :: proc(ctx: ^Context, buf: Buffer($T)) {
	release_deferred(ctx, buffer_slot(ctx, buf)^)
	handles.pool_free(&ctx.buffers, buf.handle)
}

// Frees the memory at once instead of when the current frame completes. Only for a buffer the GPU is done with,
// such as one used by nothing but an immediate_submit whose scope has ended.
buffer_destroy_now :: proc(ctx: ^Context, buf: Buffer($T)) {
	buffer_slot_release(ctx, buffer_slot(ctx, buf)^)
	handles.pool_free(&ctx.buffers, buf.handle)
}

@(private)
buffer_slot_release :: proc(ctx: ^Context, slot: BufferSlot) {
	vma.destroy_buffer(ctx.vma_allocator, slot.buffer, slot.alloc)
}

buffer_desc :: proc(ctx: ^Context, buf: Buffer($T)) -> BufferDesc {
	return buffer_slot(ctx, buf).desc
}

buffer_address :: proc(ctx: ^Context, buf: Buffer($T)) -> GPUPtr(T) {
	slot := buffer_slot(ctx, buf)
	assert(slot.address != 0, "buffer_address: buffer has no Storage/Uniform/Vertex usage")
	return {address = slot.address}
}

@(private = "file")
buffer_mapped_range :: proc(
	ctx: ^Context,
	buf: Buffer($T),
	first, count: int,
	op: string,
	loc: runtime.Source_Code_Location,
) -> []T {
	slot := buffer_slot(ctx, buf)
	fmt.assertf(slot.mapped != nil, "%s: buffer memory is not mapped", op, loc = loc)
	capacity := slot.desc.size / size_of(T)
	fmt.assertf(
		first >= 0 && count >= 0 && first + count <= capacity,
		"%s: elements [%d, %d+%d) out of range for a %d-element buffer",
		op,
		first,
		first,
		count,
		capacity,
		loc = loc,
	)
	return ([^]T)(slot.mapped)[first:][:count]
}

@(deferred_in_out = buffer_map_commit)
buffer_map_write :: proc(ctx: ^Context, buf: Buffer($T), first, count: int, loc := #caller_location) -> []T {
	return buffer_mapped_range(ctx, buf, first, count, "buffer_map_write", loc)
}

@(private)
buffer_map_commit :: proc(ctx: ^Context, buf: Buffer($T), first, count: int, loc := #caller_location, _: []T) {
	slot := buffer_slot(ctx, buf)
	vk_check(
		vma.flush_allocation(
			ctx.vma_allocator,
			slot.alloc,
			vk.DeviceSize(first * size_of(T)),
			vk.DeviceSize(count * size_of(T)),
		),
		"buffer_map_commit: flush failed",
		loc,
	)
}

buffer_write :: proc {
	buffer_write_slice,
	buffer_write_value,
}

buffer_write_slice :: proc(ctx: ^Context, buf: Buffer($T), data: []T, first := 0, loc := #caller_location) {
	dst := buffer_map_write(ctx, buf, first, len(data), loc)
	copy(dst, data)
}

buffer_write_value :: proc(ctx: ^Context, buf: Buffer($T), value: T, index := 0, loc := #caller_location) {
	dst := buffer_map_write(ctx, buf, index, 1, loc)
	dst[0] = value
}

buffer_copy_compute_readback :: proc(ctx: ^Context, src: Buffer($T), dst: Buffer(T), count: int) {
	cmd := immediate_submit(ctx)
	cmd_barrier_compute_write_to_transfer_read(cmd, src)
	region := vk.BufferCopy {
		size = vk.DeviceSize(size_of(T) * count),
	}
	vk.CmdCopyBuffer(cmd.handle, buffer_slot(ctx, src).buffer, buffer_slot(ctx, dst).buffer, 1, &region)
	cmd_barrier_transfer_write_to_host_read(cmd, dst)
}

buffer_read :: proc(ctx: ^Context, buf: Buffer($T), out: []T, first := 0, loc := #caller_location) {
	assert(buffer_desc(ctx, buf).memory == .Readback, "buffer_read: only .Readback memory is fast to read", loc)
	src := buffer_mapped_range(ctx, buf, first, len(out), "buffer_read", loc)
	vk_check(
		vma.invalidate_allocation(
			ctx.vma_allocator,
			buffer_slot(ctx, buf).alloc,
			vk.DeviceSize(first * size_of(T)),
			vk.DeviceSize(len(out) * size_of(T)),
		),
		"buffer_read: invalidate failed",
		loc,
	)
	copy(out, src)
}

buffer_upload :: proc(ctx: ^Context, data: []$T, usage: BufferUsageFlags) -> Buffer(T) {
	staging := buffer_create(T, ctx, len(data), {.Transfer_Src}, .Upload)
	defer buffer_destroy_now(ctx, staging)
	buffer_write(ctx, staging, data)

	dest := buffer_create(T, ctx, len(data), usage + {.Transfer_Dst}, .Gpu)
	cmd := immediate_submit(ctx)
	region := vk.BufferCopy {
		size = vk.DeviceSize(size_of(T) * len(data)),
	}
	vk.CmdCopyBuffer(cmd.handle, buffer_slot(ctx, staging).buffer, buffer_slot(ctx, dest).buffer, 1, &region)
	return dest
}

buffer_upload_range :: proc(ctx: ^Context, buf: Buffer($T), data: []T, first: int, loc := #caller_location) {
	dest_slot := buffer_slot(ctx, buf)
	capacity := dest_slot.desc.size / size_of(T)
	fmt.assertf(
		first >= 0 && first + len(data) <= capacity,
		"buffer_upload_range: elements [%d, %d+%d) out of range for a %d-element buffer",
		first,
		first,
		len(data),
		capacity,
		loc = loc,
	)
	staging := buffer_create(T, ctx, len(data), {.Transfer_Src}, .Upload)
	defer buffer_destroy_now(ctx, staging)
	buffer_write(ctx, staging, data)

	cmd := immediate_submit(ctx)
	region := vk.BufferCopy {
		srcOffset = 0,
		dstOffset = vk.DeviceSize(first * size_of(T)),
		size      = vk.DeviceSize(len(data) * size_of(T)),
	}
	vk.CmdCopyBuffer(cmd.handle, buffer_slot(ctx, staging).buffer, dest_slot.buffer, 1, &region)
}
