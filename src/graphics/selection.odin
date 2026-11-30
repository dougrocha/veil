package graphics

import "core:fmt"

PointLightIndex :: distinct u32
SpotLightIndex :: distinct u32
DirectionalLightIndex :: distinct u32

Selection :: union {
	ModelHandle,
	PointLightIndex,
	SpotLightIndex,
	DirectionalLightIndex,
}

EntityTexture :: struct {
	label: string,
	view:  DebugViewPushConstants,
}

entity_textures :: proc(
	engine: ^Engine,
	lights: ^LightData,
	selection: Selection,
	allocator := context.temp_allocator,
) -> []EntityTexture {
	out := make([dynamic]EntityTexture, allocator)

	switch s in selection {
	case ModelHandle:
		model := pool_get(&engine.model_system.models, s)
		seen := make(map[MaterialHandle]struct{}, allocator = context.temp_allocator)
		for mesh in model.meshes {
			if mesh.material in seen do continue
			seen[mesh.material] = {}

			material := pool_get(&engine.material_system.materials, mesh.material)
			name := material.name if material.name != "" else fmt.tprintf("material %d", mesh.material.index)
			slots := [5]struct {
				label:   string,
				texture: TextureHandle,
			} {
				{"base_color", material.base_color_texture},
				{"normal", material.normal_map_texture},
				{"metallic_roughness", material.metallic_roughness_texture},
				{"occlusion", material.occlusion_texture},
				{"emissive", material.emissive_texture},
			}
			for slot in slots {
				if slot.texture == INVALID_TEXTURE do continue
				append(
					&out,
					EntityTexture {
						label = fmt.aprintf("%s %s", name, slot.label, allocator = allocator),
						view = {mode = .Texture_2D, index = u32(slot.texture.index)},
					},
				)
			}
		}
	case PointLightIndex:
		if u32(s) >= lights.point_light_count do break
		for face in 0 ..< u32(6) {
			append(
				&out,
				EntityTexture {
					label = fmt.aprintf("point %d shadow face %d", s, face, allocator = allocator),
					view = {mode = .Shadow_Cube_Face, index = u32(s), face = face},
				},
			)
		}
	case SpotLightIndex:
		if u32(s) >= lights.spot_light_count do break
		append(
			&out,
			EntityTexture {
				label = fmt.aprintf("spot %d shadow", s, allocator = allocator),
				view = {mode = .Shadow_2D, index = SPOT_SHADOW_SLOT_BASE + u32(s)},
			},
		)
	case DirectionalLightIndex:
		if u32(s) >= lights.directional_light_count do break
		for cascade in 0 ..< u32(SHADOW_MAP_CASCADE_COUNT) {
			append(
				&out,
				EntityTexture {
					label = fmt.aprintf("directional %d cascade %d", s, cascade, allocator = allocator),
					view = {mode = .Shadow_2D, index = u32(s) * SHADOW_MAP_CASCADE_COUNT + cascade},
				},
			)
		}
	}
	return out[:]
}
