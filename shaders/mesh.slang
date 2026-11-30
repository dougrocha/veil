#include "bindless.slang"
import types;
#include "pbr.slang"

struct VSInput {
    uint vertex_index : SV_VertexID;
    uint start_vertex_location : SV_StartVertexLocation;
    uint instance_id : SV_InstanceID;
    uint start_instance_location : SV_StartInstanceLocation;
};

struct VSOutput {
    float4 pos : SV_Position;
    float2 frag_uv;
    float3 frag_normal;
    float3 frag_tangent;
    float3 frag_bitangent;
    float3 frag_pos;
    nointerpolation uint material_index;
};

[shader("vertex")]
VSOutput vertex_main(VSInput input) {
    // Slang's SV_VertexID excludes the Vulkan base vertex; add SV_StartVertexLocation to restore it.
    let v = pc.vertex_buffer[input.vertex_index + input.start_vertex_location];
    // Slang lowers SV_InstanceID without the Vulkan base instance; add SV_StartInstanceLocation to restore it.
    let instance_slot = input.instance_id + input.start_instance_location;
    let packed_id = pc.instance_ids[instance_slot];
    let transform = pc.transform_buffer[packed_id >> INSTANCE_DRAW_ID_SHIFT];

    VSOutput output;
    float4 world_pos = mul(transform.model, float4(v.pos_uv_x.xyz, 1.0));
    output.frag_pos = world_pos.xyz;
    output.material_index = packed_id & INSTANCE_MATERIAL_MASK;

    output.pos = mul(pc.scene_data.proj, mul(pc.scene_data.view, world_pos));

    float3x3 normal_mat = (float3x3)transform.normal_matrix;
    float3 N            = normalize(mul(normal_mat, v.normal_uv_y.xyz));

    float3 T = float3(0.0);
    float3 B = float3(0.0);
    float3 tangent_ws = mul(normal_mat, v.tangent.xyz);
    if (dot(tangent_ws, tangent_ws) > 1e-12) {
        T = normalize(tangent_ws);
        T = T - dot(T, N) * N;
        if (dot(T, T) > 1e-12) {
            T = normalize(T);
            B = cross(N, T) * v.tangent.w;
        } else {
            T = float3(0.0);
        }
    }
    output.frag_normal    = N;
    output.frag_tangent   = T;
    output.frag_bitangent = B;

    output.frag_uv = float2(v.pos_uv_x.w, v.normal_uv_y.w);
    return output;
}

static const float MAX_SHININESS = 256.0;

struct MeshSurface {
    float4 tex_color;
    float3 normal;
    float ao;
    float roughness;
    float metallic;
    float3 emissive;
};

// Blinn-Phong reference, kept to A/B against GGX.
float3 blinn_phong(MeshSurface s, float3 V, float3 L, float diffuse_int, float specular_int) {
    float smoothness = 1.0 - s.roughness;
    float shininess = max(MAX_SHININESS * smoothness * smoothness, 1.0);
    float diffuse = max(dot(s.normal, L), 0.0);
    float specular = pow(max(dot(s.normal, normalize(L + V)), 0.0), shininess);
    return s.tex_color.rgb * (diffuse_int * diffuse + specular_int * smoothness * specular);
}

// Radiance from one light before attenuation and shadowing.
float3 shade_light(MeshSurface s, float3 V, float3 L, float3 color, float diffuse_int, float specular_int) {
    if (pc.scene_data.debug_settings.shading_model == SHADING_MODEL_BLINN_PHONG) {
        return blinn_phong(s, V, L, diffuse_int, specular_int) * color;
    }
    // x PI: a white Lambert surface facing the light returns diffuse_int, as Blinn-Phong does.
    return brdf_direct(s.tex_color.rgb, s.metallic, s.roughness, s.normal, V, L) * color * diffuse_int * PI;
}

float3 sky_sample(float3 dir, float mip) {
    return pc.scene_data.skybox_cube.get().SampleLevel(gpu_sampler(SAMPLER_LINEAR_REPEAT), dir, mip).rgb;
}

// Image-based ambient from the skybox mip chain; flat ambient without a sky.
float3 shade_ambient(MeshSurface s, float3 V, float3 ambient) {
    if (pc.scene_data.debug_settings.shading_model == SHADING_MODEL_BLINN_PHONG) {
        return ambient * s.ao * s.tex_color.rgb;
    }
    float3 albedo = s.tex_color.rgb;
    float3 f0 = pbr_f0(albedo, s.metallic);
    uint mips = pc.scene_data.ambient_light.sky_mip_count;
    if (mips == 0) {
        return ambient * s.ao * (albedo * (1.0 - s.metallic) + f0);
    }
    float last_mip = float(mips - 1);
    float NoV = max(dot(s.normal, V), 1e-4);
    float3 diffuse = albedo * (1.0 - s.metallic) * sky_sample(s.normal, last_mip);
    float3 specular = sky_sample(reflect(-V, s.normal), s.roughness * last_mip) * env_brdf_approx(f0, s.roughness, NoV);
    return (diffuse + specular) * pc.scene_data.ambient_light.sky_intensity * s.ao;
}

float calc_attenuation(float distance, float constant, float linear, float quadratic) {
    return 1.0 / (constant + linear * distance + quadratic * (distance * distance));
}

float calc_range_attenuation(float distance, float range) {
    return clamp(1.0 - pow(distance / range, 4.0), 0.0, 1.0);
}

float3 calc_dir_light(DirectionalLight light, MeshSurface s, float3 view_dir) {
    float3 to_light = normalize(-light.direction_diffuse.xyz);
    return shade_light(s, view_dir, to_light, light.color_specular.xyz, light.direction_diffuse.w, light.color_specular.w);
}

float3 calc_point_light(PointLight light, MeshSurface s, float3 view_dir, float3 frag_pos) {
    float3 to_light = normalize(light.position_range.xyz - frag_pos);
    float distance = length(light.position_range.xyz - frag_pos);
    float attenuation = calc_attenuation(distance, light.attenuation_diffuse.x, light.attenuation_diffuse.y, light.attenuation_diffuse.z) * calc_range_attenuation(distance, light.position_range.w);
    return shade_light(s, view_dir, to_light, light.color_shadow_near.xyz, light.attenuation_diffuse.w, light.specular_reserved.x) * attenuation;
}

float3 calc_spot_light(SpotLight light, MeshSurface s, float3 view_dir, float3 frag_pos) {
    float3 to_light = normalize(light.position_range.xyz - frag_pos);
    float theta = dot(to_light, normalize(-light.direction_inner.xyz));
    float epsilon = light.direction_inner.w - light.color_outer.w;
    float intensity = clamp((theta - light.color_outer.w) / epsilon, 0.0, 1.0);
    float distance = length(light.position_range.xyz - frag_pos);
    float attenuation = calc_attenuation(distance, light.attenuation.y, light.attenuation.z, light.attenuation.w) * calc_range_attenuation(distance, light.position_range.w);
    return shade_light(s, view_dir, to_light, light.color_outer.xyz, light.intensity.x, light.intensity.y) * intensity * attenuation;
}

[[vk_push_constant]] MeshPushConstants pc;
[[vk_binding(4, 0)]] SamplerCubeArrayShadow shadow_cubes;
[[vk_binding(5, 0)]] Sampler2DArrayShadow shadow_2d_maps;

float4 sample_base_color(TextureIndex texture, float2 uv) {
    return texture.get().Sample(gpu_sampler(SAMPLER_LINEAR_REPEAT), uv);
}

float4 sample_normal_map(TextureIndex texture, float2 uv) {
    return texture.get().Sample(gpu_sampler(SAMPLER_LINEAR_REPEAT), uv);
}

float4 sample_metallic_roughness(TextureIndex texture, float2 uv) {
    return texture.get().Sample(gpu_sampler(SAMPLER_LINEAR_REPEAT), uv);
}

float4 sample_occlusion(TextureIndex texture, float2 uv) {
    return texture.get().Sample(gpu_sampler(SAMPLER_LINEAR_REPEAT), uv);
}

float4 sample_emissive(TextureIndex texture, float2 uv) {
    return texture.get().Sample(gpu_sampler(SAMPLER_LINEAR_REPEAT), uv);
}

static const float NORMAL_OFFSET_TEXELS = 1.5;

float3 normal_offset(float3 frag_pos, float3 geo_normal, float3 to_light, float texel_world) {
    float slope = saturate(1.0 - dot(geo_normal, to_light));
    return frag_pos + geo_normal * texel_world * NORMAL_OFFSET_TEXELS * (0.5 + slope);
}

float calc_point_shadow_factor(PointLight light, uint light_index, float3 frag_pos, float3 normal) {
    if (light_index >= MAX_POINT_SHADOW_LIGHTS) return 1.0;
    float3 light_pos = light.position_range.xyz;
    float texel_world = 2.0 * length(frag_pos - light_pos) / POINT_SHADOW_MAP_SIZE;
    frag_pos = normal_offset(frag_pos, normal, normalize(light_pos - frag_pos), texel_world);
    float3 light_to_frag = frag_pos - light_pos;
    float current_depth = length(light_to_frag) / light.position_range.w;

    float3 light_dir = normalize(light_to_frag);
    float bias = max(0.005 * (1.0 - dot(normal, -light_dir)), 0.0005);

    // Level zero: these run in non-uniform control flow, so no implicit derivatives; shadow maps have one mip.
    return shadow_cubes.SampleCmpLevelZero(float4(light_to_frag, float(light_index)), current_depth - bias);
}

float select_component(float4 v, uint idx) {
    if (idx == 0) return v.x;
    if (idx == 1) return v.y;
    if (idx == 2) return v.z;
    return v.w;
}

float2 shadow_uv_from_ndc(float2 ndc) {
    return ndc * 0.5 + 0.5;
}

bool outside_shadow_map(float2 uv, float depth) {
    return any(uv < 0.0) || any(uv > 1.0) || depth < 0.0 || depth > 1.0;
}

float sample_cascade(float3 frag_pos, float3 normal, float3 to_light, uint light_index, uint cascade) {
    uint slot = light_index * SHADOW_MAP_CASCADE_COUNT + cascade;

    float4 light_space_pos = mul(pc.scene_data.shadow_2d_view_proj[slot], float4(frag_pos, 1.0));
    float3 proj_coords = light_space_pos.xyz / light_space_pos.w;
    proj_coords.xy = shadow_uv_from_ndc(proj_coords.xy);

    if (outside_shadow_map(proj_coords.xy, proj_coords.z)) return 1.0;

    float cascade_bias = select_component(pc.scene_data.shadow_cascade_data[light_index].bias, cascade);
    float bias = max(cascade_bias * (1.0 - dot(normal, to_light)), cascade_bias * 0.1);

    float half_texel = 0.5 / pc.scene_data.cam_pos_shadow_map_size.w;
    float depth = proj_coords.z - bias;
    float shadow = shadow_2d_maps.SampleCmpLevelZero(
        float3(proj_coords.xy + float2(-half_texel, -half_texel), float(slot)), depth);
    shadow += shadow_2d_maps.SampleCmpLevelZero(
        float3(proj_coords.xy + float2(-half_texel, half_texel), float(slot)), depth);
    shadow += shadow_2d_maps.SampleCmpLevelZero(
        float3(proj_coords.xy + float2(half_texel, -half_texel), float(slot)), depth);
    shadow += shadow_2d_maps.SampleCmpLevelZero(
        float3(proj_coords.xy + float2(half_texel, half_texel), float(slot)), depth);
    return shadow * 0.25;
}

float calc_dir_shadow_factor(float3 frag_pos, float3 normal, float3 to_light, uint light_index, out uint cascade_out) {
    float view_depth = -mul(pc.scene_data.view, float4(frag_pos, 1.0)).z;

    float4 splits = pc.scene_data.shadow_cascade_data[light_index].split;
    uint cascade = SHADOW_MAP_CASCADE_COUNT;
    if (view_depth < splits.x) cascade = 0;
    else if (view_depth < splits.y) cascade = 1;
    else if (view_depth < splits.z) cascade = 2;
    else if (view_depth < splits.w) cascade = 3;

    cascade_out = cascade;

    if (cascade == SHADOW_MAP_CASCADE_COUNT) return 1.0;

    return sample_cascade(frag_pos, normal, to_light, light_index, cascade);
}

uint spot_shadow_slot(uint light_index) {
    return (MAX_DIRECTIONAL_LIGHTS * SHADOW_MAP_CASCADE_COUNT) + light_index;
}

float calc_spot_shadow_factor(SpotLight light, uint slot, float3 frag_pos, float3 normal, float3 geo_normal, float3 to_light) {
    float cos_outer = clamp(light.color_outer.w, 0.01, 0.9999);
    float tan_outer = sqrt(1.0 - cos_outer * cos_outer) / cos_outer;
    float texel_world = 2.0 * tan_outer * length(frag_pos - light.position_range.xyz) / pc.scene_data.cam_pos_shadow_map_size.w;
    frag_pos = normal_offset(frag_pos, geo_normal, to_light, texel_world);
    float4 light_space_pos = mul(pc.scene_data.shadow_2d_view_proj[slot], float4(frag_pos, 1.0));
    float3 proj_coords = light_space_pos.xyz / light_space_pos.w;
    float2 uv = shadow_uv_from_ndc(proj_coords.xy);

    float current_depth = length(frag_pos - light.position_range.xyz) / light.position_range.w;

    if (light_space_pos.w <= 0.0 || outside_shadow_map(uv, current_depth)) return 1.0;

    float bias = max(0.005 * (1.0 - dot(normal, to_light)), 0.0005);
    return shadow_2d_maps.SampleCmpLevelZero(float3(uv, float(slot)), current_depth - bias);
}

// Every texture sample. Implicit-LOD samples need quad derivatives, so they all run before any discard.
MeshSurface sample_mesh_surface(VSOutput vert, bool is_front) {
    let mat = pc.material_buffer[vert.material_index];

    float3 geo_normal = (mat.double_sided != 0 && !is_front) ? -vert.frag_normal : vert.frag_normal;

    float4 tex_color = sample_base_color(mat.base_color_texture, vert.frag_uv) * mat.base_color;

    float3 normal;
    if (length(vert.frag_tangent) > 0.001) {
        float3x3 TBN = float3x3(vert.frag_tangent, vert.frag_bitangent, geo_normal);
        float3 normal_sample = sample_normal_map(mat.normal_map_texture, vert.frag_uv).rgb;
        normal_sample.g = 1.0 - normal_sample.g;
        normal = normalize(mul(normal_sample * 2.0 - 1.0, TBN));
    } else {
        normal = normalize(geo_normal);
    }

    float4 arm = sample_metallic_roughness(mat.metallic_roughness_texture, vert.frag_uv);
    float roughness = clamp(arm.g * mat.perceptual_roughness, 0.089, 1.0);
    float metallic = arm.b * mat.metallic;

    float ao = sample_occlusion(mat.occlusion_texture, vert.frag_uv).r;

    float3 emissive = sample_emissive(mat.emissive_texture, vert.frag_uv).rgb * mat.emissive.rgb;

    return {tex_color, normal, ao, roughness, metallic, emissive};
}

bool point_light_out_of_range(PointLight light, float3 frag_pos) {
    return length(light.position_range.xyz - frag_pos) >= light.position_range.w;
}

bool spot_light_out_of_range(SpotLight light, float3 frag_pos) {
    if (length(light.position_range.xyz - frag_pos) >= light.position_range.w) return true;
    float3 to_light = normalize(light.position_range.xyz - frag_pos);
    float theta = dot(to_light, normalize(-light.direction_inner.xyz));
    float inner = light.direction_inner.w;
    float outer = light.color_outer.w;
    return inner > outer && theta <= outer;
}

float4 light_mesh_surface(VSOutput vert, MeshSurface surf) {
    let mat = pc.material_buffer[vert.material_index];
    float3 normal = surf.normal;
    float3 view_dir = normalize(pc.scene_data.cam_pos_shadow_map_size.xyz - vert.frag_pos);

    let ambient = pc.scene_data.ambient_light.color_brightness;
    float3 total_light = shade_ambient(surf, view_dir, ambient.rgb * ambient.w);

    static const float3 CASCADE_DEBUG_COLORS[5] = {
        float3(1.0, 0.0, 0.0),
        float3(0.0, 1.0, 0.0),
        float3(0.0, 0.0, 1.0),
        float3(1.0, 1.0, 0.0),
        float3(1.0, 1.0, 1.0),
    };
    float3 cascade_tint = float3(1.0, 1.0, 1.0);
    bool shadows_disabled = pc.scene_data.debug_settings.disable_shadows != 0;
    uint light_mask = pc.scene_data.debug_settings.light_mask;

    for (uint i = 0; i < ((light_mask & (1u << LIGHT_TYPE_DIRECTIONAL)) != 0 ? pc.scene_data.directional_light_count : 0); i++) {
        float3 to_light = normalize(-pc.scene_data.directional_lights[i].direction_diffuse.xyz);
        uint cascade = SHADOW_MAP_CASCADE_COUNT;
        float shadow = shadows_disabled ? 1.0 : calc_dir_shadow_factor(vert.frag_pos, normal, to_light, i, cascade);
        total_light += calc_dir_light(pc.scene_data.directional_lights[i], surf, view_dir) * shadow;
        if (i == 0) cascade_tint = CASCADE_DEBUG_COLORS[cascade];
    }

    if (pc.scene_data.debug_settings.show_cascades != 0) total_light *= cascade_tint;

    bool use_cluster_list = pc.scene_data.debug_settings.clustered_lighting != 0;
    if (use_cluster_list) {
        float3 view_pos = mul(pc.scene_data.view, float4(vert.frag_pos, 1.0)).xyz;
        float4x4 proj = pc.scene_data.proj;
        bool ortho = abs(proj[3][2]) < 1e-6;
        float sign_z = proj[3][2] < 0.0 || (ortho && proj[2][2] < 0.0) ? -1.0 : 1.0;
        float view_depth = view_pos.z * sign_z;
        uint x = min(uint(floor(vert.pos.x / pc.scene_data.cluster_extent.x * float(CLUSTER_X))), CLUSTER_X - 1);
        uint y = min(uint(floor(vert.pos.y / pc.scene_data.cluster_extent.y * float(CLUSTER_Y))), CLUSTER_Y - 1);
        float near_z = pc.scene_data.cluster_near_far.x;
        float far_z = pc.scene_data.cluster_near_far.y;
        uint z = uint(clamp(floor(log(view_depth / near_z) / log(far_z / near_z) * float(CLUSTER_Z)), 0.0, float(CLUSTER_Z - 1)));
        uint cluster = x + y * CLUSTER_X + z * CLUSTER_X * CLUSTER_Y;
        ClusterHeader header = pc.scene_data.cluster_headers[cluster];
        use_cluster_list = (header.light_count & CLUSTER_OVERFLOW_BIT) == 0;
        for (uint i = 0; use_cluster_list && i < header.light_count; ++i) {
            uint light_index = pc.scene_data.cluster_indices[header.light_offset + i];
            if (light_index < MAX_POINT_LIGHTS) {
                if ((light_mask & (1u << LIGHT_TYPE_POINT)) == 0 || light_index >= pc.scene_data.point_light_count) continue;
                if (point_light_out_of_range(pc.scene_data.point_lights[light_index], vert.frag_pos)) continue;
                float shadow = shadows_disabled ? 1.0 : calc_point_shadow_factor(pc.scene_data.point_lights[light_index], light_index, vert.frag_pos, normalize(vert.frag_normal));
                total_light += calc_point_light(pc.scene_data.point_lights[light_index], surf, view_dir, vert.frag_pos) * shadow;
            } else {
                uint spot_index = light_index - MAX_POINT_LIGHTS;
                if ((light_mask & (1u << LIGHT_TYPE_SPOT)) == 0 || spot_index >= pc.scene_data.spot_light_count) continue;
                if (spot_light_out_of_range(pc.scene_data.spot_lights[spot_index], vert.frag_pos)) continue;
                float3 to_light = normalize(pc.scene_data.spot_lights[spot_index].position_range.xyz - vert.frag_pos);
                float shadow = shadows_disabled ? 1.0 : calc_spot_shadow_factor(pc.scene_data.spot_lights[spot_index], spot_shadow_slot(spot_index), vert.frag_pos, normal, normalize(vert.frag_normal), to_light);
                total_light += calc_spot_light(pc.scene_data.spot_lights[spot_index], surf, view_dir, vert.frag_pos) * shadow;
            }
        }
    }
    if (!use_cluster_list) {
        for (uint i = 0; i < ((light_mask & (1u << LIGHT_TYPE_POINT)) != 0 ? pc.scene_data.point_light_count : 0); i++) {
            if (point_light_out_of_range(pc.scene_data.point_lights[i], vert.frag_pos)) continue;
            float shadow = shadows_disabled ? 1.0 : calc_point_shadow_factor(pc.scene_data.point_lights[i], i, vert.frag_pos, normalize(vert.frag_normal));
            total_light += calc_point_light(pc.scene_data.point_lights[i], surf, view_dir, vert.frag_pos) * shadow;
        }

        for (uint i = 0; i < ((light_mask & (1u << LIGHT_TYPE_SPOT)) != 0 ? pc.scene_data.spot_light_count : 0); i++) {
            if (spot_light_out_of_range(pc.scene_data.spot_lights[i], vert.frag_pos)) continue;
            float3 to_light = normalize(pc.scene_data.spot_lights[i].position_range.xyz - vert.frag_pos);
            float shadow = shadows_disabled ? 1.0 : calc_spot_shadow_factor(pc.scene_data.spot_lights[i], spot_shadow_slot(i), vert.frag_pos, normal, normalize(vert.frag_normal), to_light);
            total_light += calc_spot_light(pc.scene_data.spot_lights[i], surf, view_dir, vert.frag_pos) * shadow;
        }
    }

    float output_alpha = mat.alpha_mode == ALPHA_MODE_BLEND ? surf.tex_color.a : 1.0;
    float3 color = total_light + surf.emissive;
    return float4(color, output_alpha);
}

[shader("fragment")]
float4 fragment_main(VSOutput vert, bool is_front : SV_IsFrontFace) : SV_TARGET {
    return light_mesh_surface(vert, sample_mesh_surface(vert, is_front));
}

[shader("fragment")]
float4 fragment_masked(VSOutput vert, bool is_front : SV_IsFrontFace) : SV_TARGET {
    MeshSurface surf = sample_mesh_surface(vert, is_front);
    let mat = pc.material_buffer[vert.material_index];
    if (mat.alpha_mode == ALPHA_MODE_MASK && surf.tex_color.a < mat.alpha_cutoff) discard;
    return light_mesh_surface(vert, surf);
}
