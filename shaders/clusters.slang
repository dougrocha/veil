import types;

[[vk_push_constant]] ClusterPushConstants pc;

float3 view_position(float3 p, float4x4 view) {
    return mul(view, float4(p, 1.0)).xyz;
}

struct Bounds {
    float3 lo;
    float3 hi;
};

bool sphere_aabb(float3 center, float radius, Bounds box) {
    float3 delta = center - clamp(center, box.lo, box.hi);
    return dot(delta, delta) <= radius * radius;
}

float view_forward_sign(float4x4 proj) {
    bool ortho = abs(proj[3][2]) < 1e-6;
    return proj[3][2] < 0.0 || (ortho && proj[2][2] < 0.0) ? -1.0 : 1.0;
}

// View-space bounds of the cells from cell0 up to, not including, cell1 in depth slice z.
Bounds cell_bounds(SceneData* scene, uint2 cell0, uint2 cell1, uint z) {
    float near_z = scene->cluster_near_far.x;
    float far_z = scene->cluster_near_far.y;
    float z0 = near_z * pow(far_z / near_z, float(z) / float(CLUSTER_Z));
    float z1 = near_z * pow(far_z / near_z, float(z + 1) / float(CLUSTER_Z));
    float2 uv0 = float2(cell0) / float2(CLUSTER_X, CLUSTER_Y);
    float2 uv1 = float2(cell1) / float2(CLUSTER_X, CLUSTER_Y);
    float2 ndc0 = uv0 * 2.0 - 1.0;
    float2 ndc1 = uv1 * 2.0 - 1.0;
    float4x4 proj = scene->proj;
    bool ortho = abs(proj[3][2]) < 1e-6;
    float sign_z = view_forward_sign(proj);
    float2 px0, px1, py0, py1;
    if (ortho) {
        px0 = (ndc0.x - proj[0][3]) / proj[0][0];
        px1 = (ndc1.x - proj[0][3]) / proj[0][0];
        py0 = (ndc0.y - proj[1][3]) / proj[1][1];
        py1 = (ndc1.y - proj[1][3]) / proj[1][1];
    } else {
        float scale = abs(proj[3][2]);
        px0 = ((ndc0.x * scale - proj[0][2] * sign_z) * float2(z0, z1) - proj[0][3]) / proj[0][0];
        px1 = ((ndc1.x * scale - proj[0][2] * sign_z) * float2(z0, z1) - proj[0][3]) / proj[0][0];
        py0 = ((ndc0.y * scale - proj[1][2] * sign_z) * float2(z0, z1) - proj[1][3]) / proj[1][1];
        py1 = ((ndc1.y * scale - proj[1][2] * sign_z) * float2(z0, z1) - proj[1][3]) / proj[1][1];
    }
    Bounds box;
    box.lo = float3(min(min(px0.x, px0.y), min(px1.x, px1.y)), min(min(py0.x, py0.y), min(py1.x, py1.y)), z0);
    box.hi = float3(max(max(px0.x, px0.y), max(px1.x, px1.y)), max(max(py0.x, py0.y), max(py1.x, py1.y)), z1);
    return box;
}

// Point lights come first, then spot lights.
float4 light_position_range(SceneData* scene, uint light) {
    uint point_count = scene->point_light_count;
    return light < point_count ? scene->point_lights[light].position_range : scene->spot_lights[light - point_count].position_range;
}

// Marks the lights that touch a block of cells, 32 lights per invocation, so that a cell tests only those.
void mark_block_lights(SceneData* scene, uint index, uint light_count) {
    uint word = index % CLUSTER_LIGHT_WORDS;
    uint block = index / CLUSTER_LIGHT_WORDS;
    if (block >= CLUSTER_BLOCK_COUNT || word * 32 >= light_count) return;
    uint2 cell0 = uint2(block % CLUSTER_BLOCKS_X, (block / CLUSTER_BLOCKS_X) % CLUSTER_BLOCKS_Y) * uint2(CLUSTER_BLOCK_X, CLUSTER_BLOCK_Y);
    uint z = block / (CLUSTER_BLOCKS_X * CLUSTER_BLOCKS_Y);
    Bounds box = cell_bounds(scene, cell0, cell0 + uint2(CLUSTER_BLOCK_X, CLUSTER_BLOCK_Y), z);
    float reach = length(max(abs(box.lo), abs(box.hi)));
    float4x4 view = scene->view;
    float sign_z = view_forward_sign(scene->proj);
    uint bits = 0;
    for (uint i = word * 32; i < min(word * 32 + 32, light_count); ++i) {
        float4 light = light_position_range(scene, i);
        float3 center = view_position(light.xyz, view);
        center.z *= sign_z;
        // Rounding must never drop a light that one of the cells would accept.
        float slack = 1e-5 * (reach + length(light.xyz));
        if (sphere_aabb(center, light.w + slack, box)) bits |= 1u << (i % 32);
    }
    pc.block_lights[index] = bits;
}

[shader("compute")]
[numthreads(64, 1, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
    SceneData* scene = (SceneData*)pc.scene_data;
    uint point_count = scene->point_light_count;
    uint light_count = point_count + scene->spot_light_count;
    if (pc.mark_blocks != 0) {
        mark_block_lights(scene, id.x, light_count);
        return;
    }
    if (id.x >= CLUSTER_COUNT) return;
    ClusterHeader* headers = (ClusterHeader*)pc.clusters;
    uint* indices = (uint*)pc.indices;
    uint* counter = (uint*)pc.counter;
    uint x = id.x % CLUSTER_X;
    uint y = (id.x / CLUSTER_X) % CLUSTER_Y;
    uint z = id.x / (CLUSTER_X * CLUSTER_Y);
    Bounds box = cell_bounds(scene, uint2(x, y), uint2(x + 1, y + 1), z);
    uint block = x / CLUSTER_BLOCK_X + CLUSTER_BLOCKS_X * (y / CLUSTER_BLOCK_Y + CLUSTER_BLOCKS_Y * z);
    float4x4 view = scene->view;
    float sign_z = view_forward_sign(scene->proj);
    uint candidates[MAX_POINT_LIGHTS + MAX_SPOT_LIGHTS];
    uint count = 0;
    for (uint word = 0; word * 32 < light_count; ++word) {
        uint bits = pc.block_lights[block * CLUSTER_LIGHT_WORDS + word];
        for (uint i = word * 32; bits != 0; ++i, bits >>= 1) {
            if ((bits & 1) == 0) continue;
            float4 light = light_position_range(scene, i);
            float3 center = view_position(light.xyz, view);
            center.z *= sign_z;
            if (sphere_aabb(center, light.w, box)) candidates[count++] = i < point_count ? i : MAX_POINT_LIGHTS + i - point_count;
        }
    }
    uint offset;
    InterlockedAdd(counter[0], count, offset);
    uint stored = offset < CLUSTER_INDEX_CAPACITY ? min(count, CLUSTER_INDEX_CAPACITY - offset) : 0;
    for (uint i = 0; i < stored; ++i) indices[offset + i] = candidates[i];
    headers[id.x].light_offset = min(offset, CLUSTER_INDEX_CAPACITY);
    headers[id.x].light_count = stored | (stored < count ? CLUSTER_OVERFLOW_BIT : 0);
}
