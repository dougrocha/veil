package draw

import "core:fmt"

import "../graphics/backend"

Texture :: struct {
	index:      u32,
	generation: u32,
}

Texture_Desc :: struct {
	width, height: u32,
	mips:          u32,
}

Pixels :: struct {
	data:          []u8,
	width, height: u32,
	x, y:          u32,
	mip:           u32,
	stride:        u32,
	release:       proc(data: []u8),
}

Texture_Stats :: struct {
	live:         u32,
	bytes:        int,
	queued_bytes: int,
	pending:      int,
	free:         int,
}

@(private)
Slot_State :: enum u8 {
	Free,
	Pending,
	Live,
	Retiring,
}

@(private)
Texture_Slot :: struct {
	image:      backend.Image,
	desc:       Texture_Desc,
	generation: u32,
	state:      Slot_State,
	listed:     bool,
	touched:    bool,
	fresh:      bool,
	queued:     int,
	retire_at:  u64,
}

@(private)
Upload :: struct {
	texture: Texture,
	pixels:  Pixels,
	row:     u32,
}

@(private)
TEXEL_BYTES :: 4

@(private)
NO_BUDGET :: -1

texture_create :: proc(r: ^Renderer, desc: Texture_Desc) -> (Texture, bool) {
	if desc.width == 0 || desc.height == 0 || len(r.free) == 0 do return {}, false
	return slot_open(r, pop(&r.free), desc), true
}

@(private)
slot_open :: proc(r: ^Renderer, index: u32, desc: Texture_Desc) -> Texture {
	slot := &r.slots[index]
	slot.generation = (slot.generation + 1) & REF_GENERATION_MASK
	if slot.generation == 0 do slot.generation = 1
	slot.desc = {desc.width, desc.height, clamp(desc.mips, 1, mip_count(desc.width, desc.height))}
	slot.state = .Pending
	slot.queued = 0
	if !slot.listed {
		slot.listed = true
		append(&r.pending, index)
	}
	r.live += 1
	r.bytes += texture_bytes(slot.desc)
	return {index, slot.generation}
}

texture_write :: proc(r: ^Renderer, t: Texture, px: Pixels, loc := #caller_location) {
	slot, ok := live_slot(r, t)
	if !ok {
		pixels_release(px)
		return
	}
	enqueue(r, &r.uploads, t, slot, px, loc)
}

texture_ready :: proc(r: ^Renderer, t: Texture) -> bool {
	slot := live_slot(r, t) or_return
	return slot.state == .Live && !slot.fresh && slot.queued == 0
}

texture_destroy :: proc(r: ^Renderer, t: Texture) {
	slot, ok := live_slot(r, t)
	if !ok do return
	if slot.image != {} {
		backend.image_destroy(r.ctx, slot.image)
		slot.image = {}
	}
	r.queued_bytes -= slot.queued
	slot.queued = 0
	slot.state = .Retiring
	slot.retire_at = r.ctx.frame_index + backend.MAX_FRAMES_IN_FLIGHT
	append(&r.retiring, t.index)
	r.live -= 1
	r.bytes -= texture_bytes(slot.desc)
	r.epoch += 1
}

texture_stats :: proc(r: ^Renderer) -> Texture_Stats {
	pending := 0
	for index in r.pending {
		if r.slots[index].state == .Pending do pending += 1
	}
	return {live = r.live, bytes = r.bytes, queued_bytes = r.queued_bytes, pending = pending, free = len(r.free)}
}

mip_count :: proc(width, height: u32) -> u32 {
	count: u32 = 1
	for side := max(width, height); side > 1; side >>= 1 do count += 1
	return count
}

@(private)
texture_bytes :: proc(desc: Texture_Desc) -> int {
	bytes := 0
	w, h := desc.width, desc.height
	for _ in 0 ..< desc.mips {
		bytes += int(w) * int(h) * TEXEL_BYTES
		w, h = max(w >> 1, 1), max(h >> 1, 1)
	}
	return bytes
}

@(private)
live_slot :: proc(r: ^Renderer, t: Texture) -> (^Texture_Slot, bool) {
	if t.index == 0 || t.index >= u32(len(r.slots)) do return nil, false
	slot := &r.slots[t.index]
	if slot.generation != t.generation do return nil, false
	return slot, slot.state == .Pending || slot.state == .Live
}

@(private)
enqueue :: proc(
	r: ^Renderer,
	queue: ^[dynamic]Upload,
	t: Texture,
	slot: ^Texture_Slot,
	px: Pixels,
	loc := #caller_location,
) {
	mip_width := max(slot.desc.width >> px.mip, 1)
	mip_height := max(slot.desc.height >> px.mip, 1)
	row_bytes := int(px.width) * TEXEL_BYTES
	stride := int(px.stride) if px.stride > 0 else row_bytes
	fmt.assertf(px.mip < slot.desc.mips, "texture_write: mip %d of a %d-mip texture", px.mip, slot.desc.mips, loc = loc)
	fmt.assertf(
		px.width > 0 && px.height > 0 && px.x + px.width <= mip_width && px.y + px.height <= mip_height,
		"texture_write: %dx%d at %d,%d outside the %dx%d mip",
		px.width,
		px.height,
		px.x,
		px.y,
		mip_width,
		mip_height,
		loc = loc,
	)
	fmt.assertf(
		stride >= row_bytes && len(px.data) >= (int(px.height) - 1) * stride + row_bytes,
		"texture_write: %d bytes with stride %d cannot hold %dx%d pixels",
		len(px.data),
		stride,
		px.width,
		px.height,
		loc = loc,
	)
	bytes := row_bytes * int(px.height)
	append(queue, Upload{texture = t, pixels = px})
	slot.queued += bytes
	r.queued_bytes += bytes
}

@(private)
pixels_release :: proc(px: Pixels) {
	if px.release != nil do px.release(px.data)
}

@(private)
slots_retire :: proc(r: ^Renderer) {
	done := 0
	for index in r.retiring {
		slot := &r.slots[index]
		if slot.retire_at > r.ctx.frame_index do break
		if r.slots[0].image != {} do backend.bindless_write_texture(r.ctx, r.first_slot + index, r.slots[0].image)
		slot.state = .Free
		append(&r.free, index)
		done += 1
	}
	remove_range(&r.retiring, 0, done)
}

@(private)
slot_create_image :: proc(r: ^Renderer, cmd: backend.CommandBuffer, index: u32) {
	slot := &r.slots[index]
	slot.image = backend.image_create(
		r.ctx,
		backend.ImageDesc {
			extent = {slot.desc.width, slot.desc.height, 1},
			format = .Rgba8_Unorm,
			usage = {.Sampled, .TransferDst},
			mip_levels = slot.desc.mips,
			array_layers = 1,
			samples = 1,
		},
	)
	backend.bindless_write_texture(r.ctx, r.first_slot + index, slot.image)
	backend.image_barrier(cmd, slot.image, .Transfer_Dst, backend.ImageAspectFlags{.Color}, 0, slot.desc.mips)
	backend.cmd_clear_color(cmd, slot.image, {})
	slot.state = .Live
	slot.fresh = true
	slot_touch(r, index)
}

@(private)
slots_create_pending :: proc(r: ^Renderer, cmd: backend.CommandBuffer) -> int {
	created, kept := 0, 0
	for index in r.pending {
		slot := &r.slots[index]
		if slot.state != .Pending {
			slot.listed = false
			continue
		}
		if created >= r.creates_budget && index != 0 {
			r.pending[kept] = index
			kept += 1
			continue
		}
		slot.listed = false
		slot_create_image(r, cmd, index)
		created += 1
	}
	resize(&r.pending, kept)
	return created
}

@(private)
slot_touch :: proc(r: ^Renderer, index: u32) {
	slot := &r.slots[index]
	if slot.touched do return
	slot.touched = true
	append(&r.touched, index)
}

@(private)
slots_finish :: proc(r: ^Renderer, cmd: backend.CommandBuffer) {
	for index in r.touched {
		slot := &r.slots[index]
		slot.touched = false
		slot.fresh = false
		if slot.image == {} do continue
		backend.image_barrier(cmd, slot.image, .Shader_Read, backend.ImageAspectFlags{.Color}, 0, slot.desc.mips)
	}
	clear(&r.touched)
}

@(private)
uploads_record :: proc(r: ^Renderer, cmd: backend.CommandBuffer, queue: ^[dynamic]Upload, budget: int) -> (bytes: int) {
	kept := 0
	blocked := false
	for i in 0 ..< len(queue) {
		u := queue[i]
		slot, ok := live_slot(r, u.texture)
		if !ok {
			pixels_release(u.pixels)
			continue
		}
		if !blocked && slot.state == .Live {
			row_bytes := int(u.pixels.width) * TEXEL_BYTES
			fit := min(int(u.pixels.height - u.row), (r.staging_bytes - r.staging_used) / row_bytes)
			if budget != NO_BUDGET do fit = min(fit, max(budget - bytes, 0) / row_bytes)
			if fit > 0 {
				upload_copy(r, cmd, u.texture.index, &u, fit)
				bytes += fit * row_bytes
				if u.row == u.pixels.height {
					pixels_release(u.pixels)
					continue
				}
			}
			blocked = true
		}
		queue[kept] = u
		kept += 1
	}
	resize(queue, kept)
	return
}

@(private = "file")
upload_copy :: proc(r: ^Renderer, cmd: backend.CommandBuffer, index: u32, u: ^Upload, rows: int) {
	slot := &r.slots[index]
	px := u.pixels
	row_bytes := int(px.width) * TEXEL_BYTES
	stride := int(px.stride) if px.stride > 0 else row_bytes
	staging := r.staging[backend.frame_slot(r.ctx)]
	offset := r.staging_used
	staging_fill(r.ctx, staging, offset, px.data, stride, row_bytes, int(u.row), rows)
	backend.image_barrier(cmd, slot.image, .Transfer_Dst, backend.ImageAspectFlags{.Color}, px.mip, 1)
	backend.copy_buffer_to_image(cmd, staging, slot.image, px.width, u32(rows), offset, px.mip, px.x, px.y + u.row)
	slot_touch(r, index)
	u.row += u32(rows)
	r.staging_used += rows * row_bytes
	slot.queued -= rows * row_bytes
	r.queued_bytes -= rows * row_bytes
	r.epoch += 1
}

@(private = "file")
staging_fill :: proc(
	ctx: ^backend.Context,
	staging: backend.Buffer(u8),
	offset: int,
	data: []u8,
	stride, row_bytes, first_row, rows: int,
) {
	dst := backend.buffer_map_write(ctx, staging, offset, rows * row_bytes)
	if stride == row_bytes {
		copy(dst, data[first_row * stride:][:rows * row_bytes])
		return
	}
	for row in 0 ..< rows {
		copy(dst[row * row_bytes:][:row_bytes], data[(first_row + row) * stride:][:row_bytes])
	}
}
