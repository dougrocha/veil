package graphics

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:sync/chan"
import "core:thread"
import "core:time"

import "backend"
import stbi "vendor:stb/image"

TexJob :: struct {
	handle:   TextureHandle,
	path:     string,
	data:     []byte,
	is_srgb:  bool,
	img:      DecodedImage,
	ok, clear: bool,
}

ta_pool: [dynamic]^thread.Thread
ta_in: chan.Chan(^TexJob)
ta_out: chan.Chan(^TexJob)
ta_pending: int
ta_budget: sync.Sema // bounds decoded images held in RAM

ta_worker :: proc() {
	for {
		job, ok := chan.recv(ta_in)
		if !ok do return
		sync.sema_wait(&ta_budget)
		if job.path != "" {
			t := time.tick_now()
			data, err := os.read_entire_file(job.path, context.allocator)
			if err == nil do backend.ls_disk_delay(len(data))
			job.data = data
			backend.ls_add(.Read, t)
		}
		t := time.tick_now()
		job.img.pixels = stbi.load_from_memory(raw_data(job.data), i32(len(job.data)), &job.img.width, &job.img.height, &job.img.channels, 4)
		backend.ls_add(.Decode, t)
		delete(job.data)
		job.ok = job.img.pixels != nil
		if job.ok do job.clear = rgba_transparent(job.img)
		chan.send(ta_out, job)
	}
}

ta_enqueue :: proc(engine: ^Engine, cache: TextureCache, key: string, path: string, data: []byte, is_srgb: bool) -> TextureHandle {
	if len(ta_pool) == 0 {
		ta_in, _ = chan.create(chan.Chan(^TexJob), 2048, context.allocator)
		ta_out, _ = chan.create(chan.Chan(^TexJob), 2048, context.allocator)
		sync.sema_post(&ta_budget, backend.ls_env_int("VEIL_INFLIGHT", backend.ls_threads + 2))
		for _ in 0 ..< backend.ls_threads do append(&ta_pool, thread.create_and_start(ta_worker, context))
	}
	ts := &engine.texture_system
	white := pool_get(&ts.textures, ts.defaults[.White])^
	h := texture_register(engine, cache, key, Texture{image = white.image, extent = white.extent, channel_count = 4})
	job := new(TexJob)
	job^ = {handle = h, path = strings.clone(path), data = slice.clone(data), is_srgb = is_srgb}
	ta_pending += 1
	chan.send(ta_in, job)
	texture_pump(engine, 1 << 30, false)
	return h
}

// Uploads finished textures until max_bytes. With wait, blocks until none is pending.
texture_pump :: proc(engine: ^Engine, max_bytes: int, wait: bool) {
	bytes := 0
	for ta_pending > 0 && bytes < max_bytes {
		job: ^TexJob
		ok: bool
		if wait {
			t := time.tick_now()
			job, ok = chan.recv(ta_out)
			backend.ls_add(.TexWaitMain, t)
		} else {
			job, ok = chan.try_recv(ta_out)
		}
		if !ok do break
		ta_pending -= 1
		if job.ok {
			t := pool_get(&engine.texture_system.textures, job.handle)
			t.extent = backend.extent3d(u32(job.img.width), u32(job.img.height), 1)
			if job.clear do t.flags += {.Transparent}
			texture_upload(&engine.vk_ctx, job.img.pixels, t, job.is_srgb ? .Rgba8_Unorm_Srgb : .Rgba8_Unorm)
			// texture_upload idled the queue, so no frame in flight reads the slot.
			texture_write_slot(engine, job.handle)
			bytes += int(job.img.width * job.img.height * 4)
			stbi.image_free(job.img.pixels)
		}
		sync.sema_post(&ta_budget)
		delete(job.path)
		free(job)
	}
}
