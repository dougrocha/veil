package graphics

import "core:log"
import "core:math"
import "core:mem/virtual"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:time"

import "../diskcache"
import "backend"

import stbi "vendor:stb/image"

@(shader_shared)
TextureIndex :: distinct u32
@(shader_shared)
CubeIndex :: distinct u32

TextureFilter :: backend.TextureFilter
TextureRepeat :: backend.TextureRepeat
TextureFormat :: backend.Format

DEFAULT_TEXTURE_NAME :: "default"

MAX_TEXTURES :: 1024
TEXTURE_UPLOAD_BUDGET :: 4 * time.Millisecond

TextureHandle :: Handle(Texture)
INVALID_TEXTURE :: TextureHandle{}

TextureFlags :: distinct bit_set[TextureFlag;u8]
TextureFlag :: enum u8 {
	Transparent,
	External,
	Loading, // image is the shared white default until the file's own is uploaded
}

TextureCache :: enum u8 {
	None,
	Srgb,
	Linear,
	Cube,
}

Texture :: struct {
	image:         backend.Image,
	extent:        backend.Extent3D,
	channel_count: u8,
	flags:         TextureFlags,
	view_mip:      Maybe(u32),
	cube_slot:     u32,
	cache:         TextureCache,
	key:           string,
}

DefaultTexture :: enum u8 {
	White,
	Flat_Normal,
	Metallic_Roughness,
	Occlusion,
	Black_Cube,
}

TextureSystem :: struct {
	arena:              virtual.Arena,
	config:             TextureSystemConfig,
	samplers:           [BINDLESS_SAMPLER_COUNT]backend.Sampler,
	textures:           Pool(Texture),
	srgb_texture_map:   map[string]TextureHandle,
	linear_texture_map: map[string]TextureHandle,
	cubemap_map:        map[string]TextureHandle,
	defaults:           [DefaultTexture]TextureHandle,
	cube_count:         u32,
	cube_free:          [dynamic]u32,
	loads:              [dynamic]^TextureLoad,
	decodes:            DecodeQueue,
	compress:           bool,
}

TextureSystemConfig :: struct {
	max_textures_count: u32,
}

texture_system_create :: proc(engine: ^Engine, config: TextureSystemConfig) {
	ts := &engine.texture_system
	ts.config = config
	ts.decodes.max_bytes = MAX_DECODED_BYTES
	ts.compress = backend.limits(&engine.vk_ctx).bc7 && !engine.config.uncompressed_textures
	ensure(virtual.arena_init_growing(&ts.arena) == nil, "texture system: could not create arena")
	allocator := virtual.arena_allocator(&ts.arena)
	if ts.compress do ts.decodes.cache_dir, _ = diskcache.user_dir("textures", allocator)
	ts.textures = pool_init(config.max_textures_count, Texture, allocator)
	ts.srgb_texture_map = make(map[string]TextureHandle, allocator)
	ts.linear_texture_map = make(map[string]TextureHandle, allocator)
	ts.cubemap_map = make(map[string]TextureHandle, allocator)
	ts.cube_free = make([dynamic]u32, allocator)

	backend.bindless_init(
		&engine.vk_ctx,
		{
			texture_count = app_textures_first(engine) + engine.config.app_textures,
			sampler_count = BINDLESS_SAMPLER_COUNT,
			cube_count = BINDLESS_CUBE_COUNT,
			storage_count = BINDLESS_STORAGE_IMAGE_COUNT,
		},
	)
	texture_samplers_create(engine)

	texture_create_builtin(engine)
}

app_textures_first :: proc(engine: ^Engine) -> u32 {
	return engine.texture_system.config.max_textures_count + 1
}

texture_destroy :: proc(ctx: ^backend.Context, t: Texture) {
	backend.image_destroy(ctx, t.image)
}

texture_system_destroy :: proc(engine: ^Engine) {
	ts := &engine.texture_system
	for &texture, i in ts.textures.values {
		if !pool_is_alive(&ts.textures, Index(i)) do continue
		assert(.External not_in texture.flags, "external texture still registered; its owner must unregister it")
		if .Loading not_in texture.flags do texture_destroy(&engine.vk_ctx, texture)
		if texture.cache != .None do delete(texture.key)
	}
	for sampler in ts.samplers {
		backend.sampler_destroy(&engine.vk_ctx, sampler)
	}
	virtual.arena_destroy(&ts.arena)
}

texture_system_has_capacity :: proc(ts: ^TextureSystem) -> bool {
	return !pool_is_full(&ts.textures)
}

texture_unload :: proc(engine: ^Engine, handle: TextureHandle) -> bool {
	ts := &engine.texture_system
	if !pool_is_valid(&ts.textures, handle) {
		log.warnf(
			"texture_unload: handle (index %d, generation %d) is stale or invalid",
			handle.index,
			handle.generation,
		)
		return false
	}
	t := pool_get(&ts.textures, handle)
	if .External in t.flags {
		log.errorf("texture_unload: texture %d is external; its owner must unregister it", handle.index)
		return false
	}
	if t.cache == .None {
		log.errorf("texture_unload: texture %d is a builtin default and can't be unloaded", handle.index)
		return false
	}
	if name, found := texture_referenced_by_material(engine, handle); found {
		log.errorf("texture_unload: texture %d is still referenced by material \"%s\"", handle.index, name)
		return false
	}

	// Idle first, so the slot rewrite in texture_retire_slot never races an in-flight frame that
	// samples this slot.
	backend.device_wait_idle(&engine.vk_ctx)

	key := t.key
	cache := t.cache
	is_cube := texture_is_cube(engine, t^)
	cube_slot := t.cube_slot
	image := t.image
	loading := .Loading in t.flags
	if loading {
		for load in ts.loads do if load.handle == handle do decode_cancel(&ts.decodes, load)
	}

	pool_free(&ts.textures, handle)
	stored_key, _ := delete_key(texture_cache_map(ts, cache), key)
	delete(stored_key)
	texture_retire_slot(engine, handle, is_cube, cube_slot)
	if !loading do backend.image_destroy(&engine.vk_ctx, image)
	return true
}

texture_register :: proc(engine: ^Engine, cache: TextureCache, key: string, t: Texture) -> TextureHandle {
	ts := &engine.texture_system
	assert(cache != .None, "texture_register needs a cache kind")
	log.assertf(
		key not_in texture_cache_map(ts, cache)^,
		"texture_register: key \"%s\" is already registered in the %v cache",
		key,
		cache,
	)
	t := t
	t.cache = cache
	t.key = strings.clone(key)
	handle := texture_add(engine, t)
	texture_cache_map(ts, cache)^[t.key] = handle
	return handle
}

@(private = "file")
texture_cache_map :: proc(ts: ^TextureSystem, cache: TextureCache) -> ^map[string]TextureHandle {
	switch cache {
	case .None:
		return nil
	case .Srgb:
		return &ts.srgb_texture_map
	case .Linear:
		return &ts.linear_texture_map
	case .Cube:
		return &ts.cubemap_map
	}
	return nil
}

@(private = "file")
texture_referenced_by_material :: proc(engine: ^Engine, handle: TextureHandle) -> (name: string, found: bool) {
	ms := &engine.material_system
	for &material, i in ms.materials.values {
		if !pool_is_alive(&ms.materials, Index(i)) do continue
		if material_uses_texture(material, handle) do return material.name, true
	}
	return "", false
}

@(private = "file")
texture_retire_slot :: proc(engine: ^Engine, handle: TextureHandle, is_cube: bool, cube_slot: u32) {
	ts := &engine.texture_system
	ctx := &engine.vk_ctx
	if is_cube {
		backend.bindless_write_cube(ctx, cube_slot, pool_get(&ts.textures, ts.defaults[.Black_Cube]).image)
		append(&ts.cube_free, cube_slot)
	} else {
		fallback := pool_get(&ts.textures, ts.defaults[.White]).image
		backend.bindless_write_texture(ctx, u32(handle.index), fallback)
	}
}

texture_register_external :: proc(engine: ^Engine, img: backend.Image, mip: Maybe(u32) = nil) -> TextureHandle {
	return texture_add(engine, Texture{image = img, flags = {.External}, view_mip = mip})
}

texture_update_external :: proc(engine: ^Engine, handle: TextureHandle, img: backend.Image, mip: Maybe(u32) = nil) {
	ts := &engine.texture_system
	t := pool_get(&ts.textures, handle)
	assert(.External in t.flags, "texture_update_external on an owned texture")
	t.image = img
	if mip != nil do t.view_mip = mip
	texture_write_slot(engine, handle)
}

texture_unregister_external :: proc(engine: ^Engine, handle: TextureHandle) {
	ts := &engine.texture_system
	assert(.External in pool_get(&ts.textures, handle).flags, "texture_unregister_external on an owned texture")
	pool_free(&ts.textures, handle)
}

texture_create_builtin :: proc(engine: ^Engine) {
	ts := &engine.texture_system
	white: [4]u8 = {0xFF, 0xFF, 0xFF, 0xFF}
	flat_normal: [4]u8 = {128, 128, 0xFF, 0xFF}

	upload_builtin :: proc(
		engine: ^Engine,
		t: Texture,
		pixels: rawptr,
		format: TextureFormat = .Rgba8_Unorm_Srgb,
	) -> TextureHandle {
		t := t
		texture_upload(&engine.vk_ctx, pixels, &t, format)
		return texture_add(engine, t)
	}

	ts.defaults[.White] = upload_builtin(
		engine,
		Texture{extent = backend.extent3d(1, 1, 1), channel_count = 4},
		&white,
	)
	white_tex := pool_get(&ts.textures, ts.defaults[.White])^
	pool_set_nil(&ts.textures, white_tex)
	backend.bindless_write_texture(&engine.vk_ctx, 0, white_tex.image)
	ts.defaults[.Metallic_Roughness] = upload_builtin(
		engine,
		Texture{extent = backend.extent3d(1, 1, 1), channel_count = 4},
		&white,
	)
	ts.defaults[.Flat_Normal] = upload_builtin(
		engine,
		Texture{extent = backend.extent3d(1, 1, 1), channel_count = 4},
		&flat_normal,
		.Rgba8_Unorm,
	)
	ts.defaults[.Occlusion] = upload_builtin(
		engine,
		Texture{extent = backend.extent3d(1, 1, 1), channel_count = 4},
		&white,
	)

	{
		staging := backend.buffer_create([4]u8, &engine.vk_ctx, 6, {.Transfer_Src}, .Upload)
		defer backend.buffer_destroy_now(&engine.vk_ctx, staging)
		{
			texels := backend.buffer_map_write(&engine.vk_ctx, staging, 0, 6)
			for &texel in texels do texel = {0, 0, 0, 0xFF}
		}

		cube := cubemap_upload(&engine.vk_ctx, staging, 1)
		ts.defaults[.Black_Cube] = texture_add(engine, cube)
	}
}

texture_load :: proc {
	texture_load_from_file,
	texture_load_from_memory,
	texture_load_default,
}

texture_load_default :: #force_inline proc(engine: ^Engine, which: DefaultTexture) -> TextureHandle {
	return engine.texture_system.defaults[which]
}

texture_load_from_file :: proc(engine: ^Engine, path: string, is_srgb: bool = true) -> TextureHandle {
	ts := &engine.texture_system
	cache := TextureCache.Srgb if is_srgb else TextureCache.Linear
	key := texture_path_key(path)
	if handle, done := texture_cache_check(ts, cache, key, ts.defaults[.White]); done do return handle

	c_path := strings.clone_to_cstring(path)
	width, height, channels: i32
	if stbi.info(c_path, &width, &height, &channels) == 0 {
		log.errorf("Failed to read image '%s': %s", path, stbi.failure_reason())
		delete(c_path)
		return ts.defaults[.White]
	}

	log.debugf("Loading texture: %s (%dx%d)", path, width, height)
	return texture_load_add(engine, cache, key, {path = c_path}, width, height)
}

texture_load_from_memory :: proc(engine: ^Engine, name: string, data: []byte, is_srgb: bool = true) -> TextureHandle {
	ts := &engine.texture_system
	cache := TextureCache.Srgb if is_srgb else TextureCache.Linear
	if handle, done := texture_cache_check(ts, cache, name, ts.defaults[.White]); done do return handle

	width, height, channels: i32
	if stbi.info_from_memory(raw_data(data), i32(len(data)), &width, &height, &channels) == 0 {
		log.errorf("Failed to decode image '%s' from memory: %s", name, stbi.failure_reason())
		return ts.defaults[.White]
	}

	log.debugf("Loading texture from memory: %s (%dx%d)", name, width, height)
	return texture_load_add(engine, cache, name, {data = slice.clone(data)}, width, height)
}

TextureLoad :: struct {
	using decode: ImageDecode,
	handle:       TextureHandle,
}

// The handle is good at once. Until the image is uploaded its slot holds the white default.
@(private = "file")
texture_load_add :: proc(
	engine: ^Engine,
	cache: TextureCache,
	key: string,
	decode: ImageDecode,
	width, height: i32,
) -> TextureHandle {
	ts := &engine.texture_system
	white := pool_get(&ts.textures, ts.defaults[.White]).image

	load := new(TextureLoad)
	load.decode = decode
	load.compress = ts.compress
	load.srgb = cache == .Srgb
	// The height of a top-down BMP is negative in its header.
	load.bytes = int(width) * abs(int(height)) * 4
	load.handle = texture_register(engine, cache, key, Texture{image = white, channel_count = 4, flags = {.Loading}})
	append(&ts.loads, load)
	decode_add(&ts.decodes, load, os.get_processor_core_count())
	return load.handle
}

textures_loading :: proc(engine: ^Engine) -> bool {
	return len(engine.texture_system.loads) > 0
}

// What reads pixels or times frames has to wait for every texture.
texture_loads_update :: proc(engine: ^Engine) {
	ts := &engine.texture_system
	wait := engine.frame_dump.enabled || engine.bench.enabled || engine.gpu_cull_validate
	start := time.tick_now()
	for len(ts.loads) > 0 && (wait || decode_ready(&ts.decodes, ts.loads[0])) {
		texture_load_finish(engine)
		if !wait && time.tick_since(start) >= TEXTURE_UPLOAD_BUDGET do break
	}
}

texture_loads_cancel :: proc(engine: ^Engine) {
	ts := &engine.texture_system
	for load in ts.loads do decode_cancel(&ts.decodes, load)
	for len(ts.loads) > 0 do texture_load_finish(engine)
}

@(private = "file")
texture_load_finish :: proc(engine: ^Engine) {
	ts := &engine.texture_system
	load := ts.loads[0]
	decode_wait(&ts.decodes, load)
	if !load.cancelled do texture_load_upload(engine, load)
	decode_release(&ts.decodes, load)
	ordered_remove(&ts.loads, 0)
	delete(load.path)
	delete(load.data)
	free(load)
	if len(ts.loads) > 0 do return
	decode_stop(&ts.decodes)
	delete(ts.loads)
	ts.loads = nil
}

// One key per file, however its path is written: on Windows a glTF's textures arrive with backslashes.
texture_path_key :: proc(path: string) -> string {
	key, err := filepath.clean(path, context.temp_allocator)
	return path if err != nil else key
}

@(private = "file")
texture_load_upload :: proc(engine: ^Engine, load: ^TextureLoad) {
	ts := &engine.texture_system
	t := pool_get(&ts.textures, load.handle)
	format: TextureFormat = .Rgba8_Unorm_Srgb if t.cache == .Srgb else .Rgba8_Unorm
	img := load.image

	if img.cache_error != nil do log.debugf("Could not save the compressed image '%s': %v", t.key, img.cache_error)
	if img.blocks != nil {
		if img.transparent do t.flags += {.Transparent}
		t.extent = backend.extent3d(u32(img.width), u32(img.height), 1)
		texture_upload_bc7(&engine.vk_ctx, img.blocks, t, .Bc7_Unorm_Srgb if t.cache == .Srgb else .Bc7_Unorm)
	} else if img.pixels != nil {
		if img.transparent do t.flags += {.Transparent}
		t.extent = backend.extent3d(u32(img.width), u32(img.height), 1)
		texture_upload(&engine.vk_ctx, img.pixels, t, format)
	} else {
		if load.path != nil {
			log.errorf("Failed to read image '%s': %s", t.key, img.failure)
		} else {
			log.errorf("Failed to decode image '%s' from memory: %s", t.key, img.failure)
		}
		t.extent = backend.extent3d(1, 1, 1)
		white := [4]u8{0xFF, 0xFF, 0xFF, 0xFF}
		texture_upload(&engine.vk_ctx, &white, t, format)
	}
	t.flags -= {.Loading}
	// Frames in flight could still read the slot and the materials, but texture_upload left the queue idle.
	texture_write_slot(engine, load.handle)
	materials_texture_loaded(engine, load.handle)
}

@(private = "file")
texture_cache_check :: proc(
	ts: ^TextureSystem,
	cache: TextureCache,
	key: string,
	fallback: TextureHandle,
) -> (
	TextureHandle,
	bool,
) {
	if handle, ok := texture_cache_map(ts, cache)^[key]; ok do return handle, true
	if !texture_system_has_capacity(ts) {
		log.errorf("Texture system is full (max: %d), can't load '%s'", ts.config.max_textures_count, key)
		return fallback, true
	}
	return {}, false
}

texture_upload :: proc(
	ctx: ^backend.Context,
	pixels: rawptr,
	texture: ^Texture,
	format: TextureFormat = .Rgba8_Unorm_Srgb,
) {
	w := u32(texture.extent.width)
	h := u32(texture.extent.height)
	image_size := w * h * u32(texture.channel_count)

	staging := backend.buffer_create(u8, ctx, int(image_size), {.Transfer_Src}, .Upload)
	defer backend.buffer_destroy_now(ctx, staging)
	backend.buffer_write(ctx, staging, ([^]u8)(pixels)[:image_size])

	mip_levels := u32(math.floor(math.log2(f32(max(w, h)))) + 1)

	desc := backend.image_desc_default(
		backend.extent3d(w, h, 1),
		format,
		{.TransferSrc, .TransferDst, .Sampled, .ColorAttachment},
	)
	desc.mip_levels = mip_levels
	img := backend.image_create(ctx, desc)

	{
		cmd := backend.immediate_submit(ctx)
		backend.image_barrier(cmd, img, .Transfer_Dst, backend.ImageAspectFlags{.Color}, level_count = mip_levels)
		backend.copy_buffer_to_image(cmd, staging, img, w, h)
	}

	backend.generate_mipmaps(ctx, img)
	texture.image = img
}

@(private = "file")
texture_upload_bc7 :: proc(ctx: ^backend.Context, blocks: []byte, texture: ^Texture, format: TextureFormat) {
	width, height := int(texture.extent.width), int(texture.extent.height)
	levels := mip_level_count(width, height)

	staging := backend.buffer_create(u8, ctx, len(blocks), {.Transfer_Src}, .Upload)
	defer backend.buffer_destroy_now(ctx, staging)
	backend.buffer_write(ctx, staging, blocks)

	desc := backend.image_desc_default(texture.extent, format, {.TransferDst, .Sampled})
	desc.mip_levels = u32(levels)
	texture.image = backend.image_create(ctx, desc)

	cmd := backend.immediate_submit(ctx)
	backend.image_barrier(cmd, texture.image, .Transfer_Dst, backend.ImageAspectFlags{.Color}, level_count = u32(levels))
	offset := 0
	for level in 0 ..< levels {
		w, h := mip_size(width, height, level)
		backend.copy_buffer_to_image(cmd, staging, texture.image, u32(w), u32(h), offset, u32(level))
		offset += bc7_level_bytes(w, h)
	}
	backend.image_barrier(cmd, texture.image, .Shader_Read, backend.ImageAspectFlags{.Color}, level_count = u32(levels))
}


texture_load_cubemap :: proc(engine: ^Engine, path: string) -> TextureHandle {
	ts := &engine.texture_system
	key := texture_path_key(path)
	if handle, done := texture_cache_check(ts, .Cube, key, ts.defaults[.Black_Cube]); done do return handle

	img := decode_image(strings.clone_to_cstring(path, context.temp_allocator), nil)
	if img.pixels == nil {
		log.errorf("Failed to read image '%s': %s", path, img.failure)
		return ts.defaults[.Black_Cube]
	}
	defer stbi.image_free(img.pixels)
	width, height, pixels := img.width, img.height, img.pixels

	if width <= 0 || width % 4 != 0 || height % 3 != 0 || width / 4 != height / 3 {
		log.errorf("Cubemap '%s' is %dx%d, expected a 4:3 horizontal cross of square faces", path, width, height)
		return ts.defaults[.Black_Cube]
	}

	log.debugf("Loading cubemap: %s (%dx%d)", path, width, height)

	face_w := u32(width) / 4
	face_h := u32(height) / 3
	face_size := face_w * face_h * 4

	// Vulkan cubemap face order: +X, -X, +Y, -Y, +Z, -Z
	face_positions := [6][2]u32{{2, 1}, {0, 1}, {1, 0}, {1, 2}, {1, 1}, {3, 1}}

	staging := backend.buffer_create(u8, &engine.vk_ctx, int(face_size * 6), {.Transfer_Src}, .Upload)
	defer backend.buffer_destroy_now(&engine.vk_ctx, staging)

	src := ([^]u8)(pixels)
	{
		dst := backend.buffer_map_write(&engine.vk_ctx, staging, 0, int(face_size * 6))
		for face, i in face_positions {
			col := face[0]
			row := face[1]
			for y in 0 ..< face_h {
				src_offset := ((row * face_h + y) * u32(width) + col * face_w) * 4
				dst_offset := u32(i) * u32(face_size) + y * face_w * 4
				copy(dst[dst_offset:][:face_w * 4], src[src_offset:][:face_w * 4])
			}
		}
	}

	t := cubemap_upload(&engine.vk_ctx, staging, face_w)
	return texture_register(engine, .Cube, key, t)
}

@(private = "file")
cubemap_upload :: proc(ctx: ^backend.Context, staging: backend.Buffer($T), size: u32) -> Texture {
	face_size := size * size * 4

	desc := backend.image_desc_default(
		backend.extent3d(size, size, 1),
		.Rgba8_Unorm_Srgb,
		{.TransferSrc, .TransferDst, .Sampled},
	)
	desc.array_layers = 6
	desc.cube = true
	// Full chain: rough reflections and diffuse IBL sample the blurry mips.
	desc.mip_levels = u32(math.floor(math.log2(f32(size)))) + 1
	img := backend.image_create(ctx, desc)

	{
		cmd := backend.immediate_submit(ctx)

		backend.image_barrier(
			cmd,
			img,
			.Transfer_Dst,
			backend.ImageAspectFlags{.Color},
			level_count = desc.mip_levels,
			layer_count = 6,
		)
		backend.copy_buffer_to_cubemap(cmd, staging, img, size, size, face_size)
	}
	backend.generate_mipmaps(ctx, img)

	return Texture{image = img, extent = desc.extent, channel_count = 4}
}

texture_samplers_create :: proc(engine: ^Engine) {
	ts := &engine.texture_system
	ctx := &engine.vk_ctx

	make_sampler :: proc(ctx: ^backend.Context, filter: TextureFilter, repeat: TextureRepeat) -> backend.Sampler {
		desc := backend.sampler_desc_default()
		desc.min_filter = filter
		desc.mag_filter = filter
		desc.address_mode_u = repeat
		desc.address_mode_v = repeat
		desc.address_mode_w = repeat
		desc.anisotropy_enable = filter == .Linear
		desc.max_anisotropy = backend.device_max_anisotropy(ctx)
		desc.max_lod = backend.LOD_CLAMP_NONE
		desc.border_color = .OpaqueBlack
		return backend.sampler_create(ctx, desc)
	}

	ts.samplers[SAMPLER_LINEAR_REPEAT] = make_sampler(ctx, .Linear, .Repeat)
	ts.samplers[SAMPLER_LINEAR_CLAMP] = make_sampler(ctx, .Linear, .Clamp_To_Edge)
	ts.samplers[SAMPLER_NEAREST_CLAMP] = make_sampler(ctx, .Nearest, .Clamp_To_Edge)
	for sampler, i in ts.samplers {
		backend.bindless_write_sampler(ctx, u32(i), sampler)
	}
}


@(private = "file")
texture_add :: proc(engine: ^Engine, t: Texture) -> TextureHandle {
	ts := &engine.texture_system
	t := t
	if texture_is_cube(engine, t) {
		if len(ts.cube_free) > 0 {
			t.cube_slot = pop(&ts.cube_free)
		} else {
			assert(ts.cube_count < BINDLESS_CUBE_COUNT, "texture_add: out of bindless cube slots")
			t.cube_slot = ts.cube_count
			ts.cube_count += 1
		}
	}
	handle := pool_alloc(&ts.textures, t)
	texture_write_slot(engine, handle)
	return handle
}

@(private = "file")
texture_is_cube :: proc(engine: ^Engine, t: Texture) -> bool {
	return backend.image_desc(&engine.vk_ctx, t.image).cube
}

@(private = "file")
texture_write_slot :: proc(engine: ^Engine, handle: TextureHandle) {
	t := pool_get(&engine.texture_system.textures, handle)
	if texture_is_cube(engine, t^) {
		backend.bindless_write_cube(&engine.vk_ctx, t.cube_slot, t.image)
	} else {
		backend.bindless_write_texture(&engine.vk_ctx, u32(handle.index), t.image, t.view_mip)
	}
}

texture_cube_slot :: proc(engine: ^Engine, handle: TextureHandle) -> CubeIndex {
	t := pool_get(&engine.texture_system.textures, handle)
	assert(texture_is_cube(engine, t^), "texture_cube_slot: not a cube texture")
	return CubeIndex(t.cube_slot)
}

texture_index_now :: proc(ts: ^TextureSystem, handle: TextureHandle, stand_in: DefaultTexture) -> TextureIndex {
	loading := .Loading in pool_get(&ts.textures, handle).flags
	return texture_index(ts.defaults[stand_in] if loading else handle)
}

texture_index :: proc(handle: TextureHandle) -> TextureIndex {
	return TextureIndex(handle.index)
}
