struct BlendPushConstants {
    float4 rect;
    float4 color;
    float4 coverage;
    float2 viewport;
};

[[vk_push_constant]] BlendPushConstants pc;

struct VSOutput {
    float4 pos : SV_Position;
};

struct FSOutput {
    [[vk::location(0), vk::index(0)]] float4 color : SV_Target0;
    [[vk::location(0), vk::index(1)]] float4 coverage : SV_Target1;
};

[shader("vertex")]
VSOutput vertex_main(uint vertex_index : SV_VertexID) {
    let corners = uint2(0x32, 0x2C);
    let corner = float2(float((corners.x >> vertex_index) & 1), float((corners.y >> vertex_index) & 1));
    let position = pc.rect.xy + corner * pc.rect.zw;
    VSOutput output;
    output.pos = float4(position / pc.viewport * 2.0 - 1.0, 0.0, 1.0);
    return output;
}

[shader("fragment")]
FSOutput fragment_main(VSOutput input) {
    FSOutput output;
    output.color = pc.color;
    output.coverage = pc.coverage;
    return output;
}
