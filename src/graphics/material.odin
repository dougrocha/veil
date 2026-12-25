package graphics

import "core:log"
import "core:mem/virtual"
import "core:strings"

import "backend"

@(shader_shared)
AlphaMode :: enum u32 {
	Opaque,
	Mask,
	Blend,
}

@(shader_shared)
GpuMaterial :: struct #max_field_align(16) {
	base_color:                 Vec4,
	emissive:                   Vec4,
	perceptual_roughness:       f32,
	metallic:                   f32,
	base_color_texture:         TextureIndex,
	metallic_roughness_texture: TextureIndex,
	normal_map_texture:         TextureIndex,
	occlusion_texture:          TextureIndex,
	alpha_mode:                 AlphaMode,
	alpha_cutoff:               f32,
	double_sided:               u32,
	emissive_texture:           TextureIndex,
	_pad1:                      u32,
	_pad2:                      u32,
}

DEFAULT_MATERIAL_NAME :: "default"

MAX_MATERIALS :: (1 << INSTANCE_MATERIAL_BITS) - 1

Material :: struct {
	name:                       string,
	base_color:                 Vec4,
	perceptual_roughness:       f32,
	metallic:                   f32,
	base_color_texture:         TextureHandle,
	metallic_roughness_texture: TextureHandle,
	normal_map_texture:         TextureHandle,
	occlusion_texture:          TextureHandle,
	alpha_mode:                 AlphaMode,
	alpha_cutoff:               f32,
	emissive:                   Vec3,
	emissive_texture:           TextureHandle,
	double_sided:               bool,
}

MaterialHandle :: Handle(Material)
INVALID_MATERIAL :: MaterialHandle{}

MaterialSystemConfig :: struct {
	max_material_count: u32,
}

MaterialSystem :: struct {
	arena:        virtual.Arena,
	materials:    Pool(Material),
	material_map: map[string]MaterialHandle,
	buffer:       backend.Buffer(GpuMaterial),
	config:       MaterialSystemConfig,
}

material_system_create :: proc(engine: ^Engine, config: MaterialSystemConfig) {
	ms := &engine.material_system
	ms.config = config
	ensure(virtual.arena_init_growing(&ms.arena) == nil, "material system: could not create arena")
	allocator := virtual.arena_allocator(&ms.arena)
	ms.materials = pool_init(config.max_material_count, Material, allocator)
	ms.material_map = make(map[string]MaterialHandle, allocator)

	engine.material_system.buffer = backend.buffer_create(
		GpuMaterial,
		&engine.vk_ctx,
		int(config.max_material_count) + 1,
		{.Storage},
		.Shared,
	)

	material_create_default(engine)
}

material_create :: proc(
	engine: ^Engine,
	key: string,
	base_color: Vec4 = {1, 1, 1, 1},
	perceptual_roughness: f32 = 0,
	metallic: f32 = 0,
	base_color_texture: TextureHandle = INVALID_TEXTURE,
	metallic_roughness_texture: TextureHandle = INVALID_TEXTURE,
	normal_map_texture: TextureHandle = INVALID_TEXTURE,
	occlusion_texture: TextureHandle = INVALID_TEXTURE,
	alpha_mode: AlphaMode = .Opaque,
	alpha_cutoff: f32 = 0.5,
	emissive: Vec3 = {0, 0, 0}, // HDR, bake the strength in (e.g. color * 20)
	emissive_texture: TextureHandle = INVALID_TEXTURE, // sRGB, multiplied by emissive
	double_sided := false,
	display_name := "", // defaults to key; the key is identity, the display name is only for UI
) -> MaterialHandle {
	if handle, ok := engine.material_system.material_map[key]; ok {
		log.warnf("Material \"%s\" already exists; returning existing material", key)
		return handle
	}

	if pool_is_full(&engine.material_system.materials) {
		log.errorf("Material system is full (max: %d)", engine.material_system.config.max_material_count)
		return INVALID_MATERIAL
	}

	log.debugf("Creating material: %s", key)
	allocator := virtual.arena_allocator(&engine.material_system.arena)
	map_key := strings.clone(key, allocator)
	name := strings.clone(display_name if display_name != "" else key, allocator)
	resolve :: proc(engine: ^Engine, key: string, h: TextureHandle, default: DefaultTexture) -> TextureHandle {
		if h == INVALID_TEXTURE do return texture_load(engine, default)
		if pool_is_valid(&engine.texture_system.textures, h) do return h
		log.warnf(
			"Material \"%s\": texture handle (index %d, generation %d) is stale; using default",
			key,
			h.index,
			h.generation,
		)
		return texture_load(engine, default)
	}
	resolved_base_color := resolve(engine, key, base_color_texture, .White)
	resolved_metallic_roughness := resolve(engine, key, metallic_roughness_texture, .Metallic_Roughness)
	resolved_normal := resolve(engine, key, normal_map_texture, .Flat_Normal)
	resolved_occlusion := resolve(engine, key, occlusion_texture, .Occlusion)
	resolved_emissive := resolve(engine, key, emissive_texture, .White)

	material := Material {
		name                       = name,
		base_color                 = base_color,
		perceptual_roughness       = perceptual_roughness,
		metallic                   = metallic,
		base_color_texture         = resolved_base_color,
		metallic_roughness_texture = resolved_metallic_roughness,
		normal_map_texture         = resolved_normal,
		occlusion_texture          = resolved_occlusion,
		alpha_mode                 = alpha_mode,
		alpha_cutoff               = alpha_cutoff,
		emissive                   = emissive,
		emissive_texture           = resolved_emissive,
		double_sided               = double_sided,
	}

	handle := pool_alloc(&engine.material_system.materials, material)
	engine.material_system.material_map[map_key] = handle

	material_write_gpu(engine, handle.index, material)

	return handle
}

material_system_destroy :: proc(engine: ^Engine) {
	ms := &engine.material_system
	backend.buffer_destroy(&engine.vk_ctx, ms.buffer)
	virtual.arena_destroy(&ms.arena)
}

material_create_default :: proc(engine: ^Engine) {
	handle := material_create(
		engine,
		DEFAULT_MATERIAL_NAME,
		perceptual_roughness = 0.5,
		base_color_texture = texture_load(engine, DefaultTexture.White),
		metallic_roughness_texture = texture_load(engine, DefaultTexture.Metallic_Roughness),
		normal_map_texture = texture_load(engine, DefaultTexture.Flat_Normal),
		occlusion_texture = texture_load(engine, DefaultTexture.Occlusion),
		emissive_texture = texture_load(engine, DefaultTexture.White),
	)
	default := pool_get(&engine.material_system.materials, handle)^
	pool_set_nil(&engine.material_system.materials, default)
	material_write_gpu(engine, 0, default)
}

material_uses_texture :: proc(m: Material, handle: TextureHandle) -> bool {
	return(
		m.base_color_texture == handle ||
		m.metallic_roughness_texture == handle ||
		m.normal_map_texture == handle ||
		m.occlusion_texture == handle ||
		m.emissive_texture == handle \
	)
}

// Rewrites materials that frames in flight may read: call it only while the queue is idle.
materials_texture_loaded :: proc(engine: ^Engine, handle: TextureHandle) {
	ms := &engine.material_system
	for material, i in ms.materials.values {
		if !pool_is_alive(&ms.materials, Index(i)) || !material_uses_texture(material, handle) do continue
		material_write_gpu(engine, Index(i), material)
		// Cached shadows of a masked material were cut out with the stand-in's alpha.
		if material.alpha_mode == .Mask && material.base_color_texture == handle {
			shadow_cache_invalidate(&engine.shadows.cache)
		}
	}
}

material_to_gpu :: proc(ts: ^TextureSystem, m: Material) -> GpuMaterial {
	emissive := m.emissive
	// A white stand-in would glow.
	if .Loading in pool_get(&ts.textures, m.emissive_texture).flags do emissive = {}
	return GpuMaterial {
		base_color = m.base_color,
		perceptual_roughness = m.perceptual_roughness,
		metallic = m.metallic,
		base_color_texture = texture_index_now(ts, m.base_color_texture, .White),
		metallic_roughness_texture = texture_index_now(ts, m.metallic_roughness_texture, .Metallic_Roughness),
		normal_map_texture = texture_index_now(ts, m.normal_map_texture, .Flat_Normal),
		occlusion_texture = texture_index_now(ts, m.occlusion_texture, .Occlusion),
		alpha_mode = m.alpha_mode,
		alpha_cutoff = m.alpha_cutoff,
		double_sided = u32(m.double_sided),
		emissive = {emissive.x, emissive.y, emissive.z, 0},
		emissive_texture = texture_index_now(ts, m.emissive_texture, .White),
	}
}

@(private = "file")
material_write_gpu :: proc(engine: ^Engine, slot: Index, m: Material) {
	gpu_mat := material_to_gpu(&engine.texture_system, m)
	backend.buffer_write(&engine.vk_ctx, engine.material_system.buffer, gpu_mat, int(slot))
}
