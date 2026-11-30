#include "bindless.slang"
import types;

struct VSOutput {
    float4 pos : SV_Position;
    float3 world_pos;
    float2 uv;
    nointerpolation uint material_index;
};

[shader("vertex")]
VSOutput vertex_main(uint vertex_index : SV_VertexID, uint start_vertex_location : SV_StartVertexLocation, uint instance_id : SV_InstanceID, uint start_instance_location : SV_StartInstanceLocation) {
    let v = pc.vertex_buffer[vertex_index + start_vertex_location];
    // Slang lowers SV_InstanceID without the Vulkan base instance; add SV_StartInstanceLocation to restore it.
    let instance_slot = instance_id + start_instance_location;
    let packed_id = pc.instance_ids[instance_slot];
    let transform = pc.transform_buffer[packed_id >> INSTANCE_DRAW_ID_SHIFT];

    float4 world_pos = mul(transform.model, float4(v.pos_uv_x.xyz, 1.0));

    VSOutput output;
    output.pos = mul(pc.view_proj, world_pos);
    output.world_pos = world_pos.xyz;
    output.uv = float2(v.pos_uv_x.w, v.normal_uv_y.w);
    output.material_index = packed_id & INSTANCE_MATERIAL_MASK;
    return output;
}

[[vk_push_constant]] ShadowPushConstants pc;

void alpha_test(VSOutput input) {
    let mat = pc.material_buffer[input.material_index];
    if (mat.alpha_mode == ALPHA_MODE_MASK) {
        float alpha = mat.base_color_texture.get().Sample(gpu_sampler(SAMPLER_LINEAR_REPEAT), input.uv).a * mat.base_color.a;
        if (alpha < mat.alpha_cutoff) discard;
    }
}

// Directional masked casters. Opaque directional casters have no fragment stage; depth clamp pancakes both.
[shader("fragment")]
void fragment_masked(VSOutput input) {
    alpha_test(input);
}

// Point and spot casters store linear distance over range.
[shader("fragment")]
float fragment_main(VSOutput input) : SV_Depth {
    alpha_test(input);

    float3 light_pos = pc.light_type == LIGHT_TYPE_SPOT ? pc.scene_data.spot_lights[pc.light_index].position_range.xyz : pc.scene_data.point_lights[pc.light_index].position_range.xyz;
    float range = pc.light_type == LIGHT_TYPE_SPOT ? pc.scene_data.spot_lights[pc.light_index].position_range.w : pc.scene_data.point_lights[pc.light_index].position_range.w;
    return length(input.world_pos - light_pos) / range;
}
