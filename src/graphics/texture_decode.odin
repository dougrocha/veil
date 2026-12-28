package graphics

import "base:runtime"
import "core:mem"
import "core:os"
import "core:sync"
import "core:thread"

import stbi "vendor:stb/image"

MAX_DECODE_WORKERS :: 8
// Decoded images take their place here until they are uploaded. A larger image still loads, but alone.
MAX_DECODED_BYTES :: 256 * mem.Megabyte

DecodedImage :: struct {
	pixels:                  [^]u8, // RGBA8, nil if the decode failed or gave blocks
	// Every mip as BC7, in place of pixels. From the heap allocator, because the thread that frees it can have another
	// context.allocator than the worker that made it.
	blocks:                  []byte,
	width, height, channels: i32,
	transparent:             bool,
	failure:                 cstring,
	cache_error:             os.Error,
}

ImageDecode :: struct {
	path:      cstring, // read from data instead when nil
	data:      []byte,
	bytes:     int, // the size of the pixels, from the image's header
	compress:  bool,
	srgb:      bool, // how compress averages the colors of a mip
	image:     DecodedImage, // a worker writes it; read it only after decode_wait or decode_ready
	done:      bool,
	cancelled: bool,
}

// Workers take the images in the order they were added, and the caller must release them in that order: a worker
// waiting for room can then never hold up the image the caller waits for.
DecodeQueue :: struct {
	max_bytes:    int,
	cache_dir:    string, // of the compressed images; empty for none
	mutex:        sync.Mutex,
	changed:      sync.Cond,
	images:       [dynamic]^ImageDecode,
	next:         int,
	bytes:        int, // taken and not yet released
	stopping:     bool,
	workers:      [MAX_DECODE_WORKERS]^thread.Thread,
	worker_count: int,
}

// path and data must stay valid until the image is released.
decode_add :: proc(queue: ^DecodeQueue, decode: ^ImageDecode, max_workers: int) {
	{
		sync.guard(&queue.mutex)
		append(&queue.images, decode)
	}
	sync.cond_broadcast(&queue.changed)

	// One more worker per image, so a single image does not start them all. Without any, decode_wait does the work.
	if queue.worker_count < min(max_workers, MAX_DECODE_WORKERS) {
		if worker := thread.create_and_start_with_data(queue, decode_worker); worker != nil {
			queue.workers[queue.worker_count] = worker
			queue.worker_count += 1
		}
	}
}

decode_wait :: proc(queue: ^DecodeQueue, decode: ^ImageDecode) {
	sync.guard(&queue.mutex)
	for !decode.done {
		if queue.next < len(queue.images) && queue.images[queue.next] == decode {
			decode_next(queue)
		} else {
			sync.cond_wait(&queue.changed, &queue.mutex)
		}
	}
}

// Without workers nobody else would ever decode it.
decode_ready :: proc(queue: ^DecodeQueue, decode: ^ImageDecode) -> bool {
	if queue.worker_count == 0 do decode_wait(queue, decode)
	sync.guard(&queue.mutex)
	return decode.done
}

// The image must still be released in its turn.
decode_cancel :: proc(queue: ^DecodeQueue, decode: ^ImageDecode) {
	sync.guard(&queue.mutex)
	decode.cancelled = true
}

decode_release :: proc(queue: ^DecodeQueue, decode: ^ImageDecode) {
	decoded_pixels_free(&decode.image)
	delete(decode.image.blocks, runtime.heap_allocator())
	{
		sync.guard(&queue.mutex)
		queue.bytes -= decode.bytes
	}
	sync.cond_broadcast(&queue.changed)
}

// Every image must have been released. The queue can be used again.
decode_stop :: proc(queue: ^DecodeQueue) {
	{
		sync.guard(&queue.mutex)
		assert(queue.bytes == 0 && queue.next == len(queue.images), "decode_stop: images are still in the queue")
		queue.stopping = true
	}
	sync.cond_broadcast(&queue.changed)
	for worker in queue.workers[:queue.worker_count] do thread.destroy(worker)
	delete(queue.images)
	queue^ = {
		max_bytes = queue.max_bytes,
		cache_dir = queue.cache_dir,
	}
}

@(private = "file")
decode_worker :: proc(data: rawptr) {
	queue := (^DecodeQueue)(data)
	sync.guard(&queue.mutex)
	for !queue.stopping {
		has_room := false
		if queue.next < len(queue.images) {
			has_room = queue.bytes == 0 || queue.bytes + queue.images[queue.next].bytes <= queue.max_bytes
		}
		if has_room {
			decode_next(queue)
		} else {
			sync.cond_wait(&queue.changed, &queue.mutex)
		}
	}
}

// Called with the mutex held, which it lets go of while it decodes.
@(private = "file")
decode_next :: proc(queue: ^DecodeQueue) {
	decode := queue.images[queue.next]
	queue.next += 1
	queue.bytes += decode.bytes
	cancelled := decode.cancelled

	sync.unlock(&queue.mutex)
	image: DecodedImage
	if !cancelled {
		if decode.compress {
			image = decode_compressed(decode.path, decode.data, decode.srgb, queue.cache_dir)
		} else {
			image = decode_image(decode.path, decode.data)
		}
	}
	sync.lock(&queue.mutex)

	decode.image = image
	decode.done = true
	sync.cond_broadcast(&queue.changed)
}

decoded_pixels_free :: proc(img: ^DecodedImage) {
	stbi.image_free(img.pixels)
	img.pixels = nil
}

// Safe on any thread: stb_image keeps its failure reason per thread, so it is read here, and nothing sets its flip flag.
decode_image :: proc(path: cstring, data: []byte) -> (img: DecodedImage) {
	if path != nil {
		img.pixels = stbi.load(path, &img.width, &img.height, &img.channels, 4)
	} else {
		img.pixels = stbi.load_from_memory(raw_data(data), i32(len(data)), &img.width, &img.height, &img.channels, 4)
	}
	if img.pixels == nil {
		img.failure = stbi.failure_reason()
		return
	}
	if img.channels == 4 {
		for i in 0 ..< int(img.width) * int(img.height) {
			if img.pixels[i * 4 + 3] < 255 {
				img.transparent = true
				break
			}
		}
	}
	return
}
