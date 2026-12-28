package graphics

import "base:runtime"
import "core:crypto/sha2"
import "core:encoding/hex"
import "core:fmt"
import "core:hash/xxhash"
import "core:math"
import "core:mem"
import "core:os"
import "core:sync"

import "../diskcache"
import "shared:basisu"

BC7_BLOCK_SIZE :: 16

// This file makes the mips and the layout of an entry, so the cache must depend on it.
@(private = "file")
SOURCE :: #load("texture_compress.odin", string)

@(private = "file")
SRGB_STEPS :: 16384

@(private = "file")
tables: struct {
	once:      sync.Once,
	to_linear: [256]f32,
	to_srgb:   [SRGB_STEPS + 1]u8,
}

@(private = "file")
tables_init :: proc() {
	basisu.bc7_init()
	for &linear, i in tables.to_linear {
		c := f32(i) / 255
		linear = c / 12.92 if c <= 0.04045 else math.pow((c + 0.055) / 1.055, 2.4)
	}
	for &srgb, i in tables.to_srgb {
		c := f32(i) / SRGB_STEPS
		encoded := c * 12.92 if c <= 0.0031308 else 1.055 * math.pow(c, 1 / 2.4) - 0.055
		srgb = u8(encoded * 255 + 0.5)
	}
}

mip_level_count :: proc(width, height: int) -> (count: int) {
	for size := max(width, height); size > 0; size /= 2 do count += 1
	return
}

mip_size :: proc(width, height, level: int) -> (int, int) {
	return max(width >> uint(level), 1), max(height >> uint(level), 1)
}

bc7_level_bytes :: proc(width, height: int) -> int {
	return (width + 3) / 4 * ((height + 3) / 4) * BC7_BLOCK_SIZE
}

bc7_chain_bytes :: proc(width, height: int) -> (bytes: int) {
	for level in 0 ..< mip_level_count(width, height) do bytes += bc7_level_bytes(mip_size(width, height, level))
	return
}

// Every mip of the image, the largest first.
bc7_compress_chain :: proc(pixels: [][4]u8, width, height: int, srgb: bool, allocator := context.allocator) -> []byte {
	sync.once_do(&tables.once, tables_init)
	blocks := make([]byte, bc7_chain_bytes(width, height), allocator)
	scratch := make([][4]u8, len(pixels))
	defer delete(scratch)

	source, offset := pixels, 0
	levels := mip_level_count(width, height)
	for level in 0 ..< levels {
		w, h := mip_size(width, height, level)
		basisu.bc7_compress(raw_data(blocks[offset:]), ([^]u8)(raw_data(source)), i32(w), i32(h))
		offset += bc7_level_bytes(w, h)
		if level + 1 == levels do break
		// The halved image never reaches pixels that are still to be read, so all smaller mips share one buffer.
		mip_halve(scratch, source, w, h, srgb)
		source = scratch
	}
	return blocks
}

// The same samples as a linear blit to half the size. dst may be src.
mip_halve :: proc(dst, src: [][4]u8, width, height: int, srgb: bool) {
	sync.once_do(&tables.once, tables_init)
	Tap :: struct {
		a, b:   int,
		weight: f32,
	}
	tap :: proc(i, size, half: int) -> Tap {
		center := (f32(i) + 0.5) * f32(size) / f32(half) - 0.5
		a := int(center)
		return {a, min(a + 1, size - 1), center - f32(a)}
	}

	half_width, half_height := mip_size(width, height, 1)
	columns := make([]Tap, half_width)
	defer delete(columns)
	for &column, x in columns do column = tap(x, width, half_width)

	for y in 0 ..< half_height {
		row := tap(y, height, half_height)
		above, below := src[row.a * width:][:width], src[row.b * width:][:width]
		for column, x in columns {
			corners := [4][4]u8{above[column.a], above[column.b], below[column.a], below[column.b]}
			mixed: [4]u8
			for &channel, c in mixed {
				values: [4]f32
				color := srgb && c < 3
				for corner, i in corners do values[i] = tables.to_linear[corner[c]] if color else f32(corner[c])
				top := math.lerp(values[0], values[1], column.weight)
				bottom := math.lerp(values[2], values[3], column.weight)
				value := math.lerp(top, bottom, row.weight)
				channel = tables.to_srgb[int(value * SRGB_STEPS + 0.5)] if color else u8(value + 0.5)
			}
			dst[y * half_width + x] = mixed
		}
	}
}

@(private = "file")
EntryHeader :: struct {
	checksum:      u64,
	width, height: i32,
	transparent:   b32,
	_:             u32,
}

// Reads the image from the cache in `dir`, or decodes and compresses it and saves it there. An entry that is damaged
// or can't be read is made again, and without a cache folder every image is.
decode_compressed :: proc(path: cstring, data: []byte, srgb: bool, dir: string) -> (img: DecodedImage) {
	source := data
	if path != nil {
		err: os.Error
		source, err = os.read_entire_file(string(path), context.allocator)
		if err != nil {
			img.failure = "can't read the file"
			return
		}
	}
	defer if path != nil do delete(source)

	entry: string
	if dir != "" {
		entry = entry_path(dir, source, srgb)
		if saved, ok := entry_load(entry); ok do return saved
	}

	img = decode_image(nil, source)
	if img.pixels == nil do return
	width, height := int(img.width), int(img.height)
	img.blocks = bc7_compress_chain(([^][4]u8)(img.pixels)[:width * height], width, height, srgb, runtime.heap_allocator())
	decoded_pixels_free(&img)

	if entry != "" {
		header := EntryHeader {
			width       = img.width,
			height      = img.height,
			transparent = b32(img.transparent),
		}
		header.checksum = entry_checksum(header, img.blocks)
		img.cache_error = diskcache.write(entry, mem.ptr_to_bytes(&header), img.blocks)
	}
	return
}

@(private = "file")
entry_path :: proc(dir: string, source: []byte, srgb: bool) -> string {
	srgb := srgb
	hash: sha2.Context_256
	sha2.init_256(&hash)
	for setting in ([]string{basisu.VERSION, basisu.SOURCE, SOURCE}) {
		length := len(setting)
		sha2.update(&hash, mem.ptr_to_bytes(&length))
		sha2.update(&hash, transmute([]byte)setting)
	}
	sha2.update(&hash, mem.ptr_to_bytes(&srgb))
	sha2.update(&hash, source)
	digest: [sha2.DIGEST_SIZE_256]byte
	sha2.final(&hash, digest[:])
	return fmt.tprintf("%s/%s.bc7", dir, string(hex.encode(digest[:], context.temp_allocator)))
}

@(private = "file")
entry_checksum :: proc(header: EntryHeader, blocks: []byte) -> u64 {
	header := header
	header.checksum = 0
	return xxhash.XXH3_64(blocks, xxhash.XXH3_64(mem.ptr_to_bytes(&header)))
}

@(private = "file")
entry_load :: proc(path: string) -> (img: DecodedImage, ok: bool) {
	file, open_err := os.open(path)
	if open_err != nil do return
	defer os.close(file)

	header: EntryHeader
	size, size_err := os.file_size(file)
	if size_err != nil || size <= size_of(header) do return
	if _, err := os.read_full(file, mem.ptr_to_bytes(&header)); err != nil do return

	blocks := make([]byte, int(size) - size_of(header), runtime.heap_allocator())
	defer if !ok do delete(blocks, runtime.heap_allocator())
	if _, err := os.read_full(file, blocks); err != nil do return
	if header.checksum != entry_checksum(header, blocks) do return
	return {
			blocks = blocks,
			width = header.width,
			height = header.height,
			channels = 4,
			transparent = bool(header.transparent),
		},
		true
}
