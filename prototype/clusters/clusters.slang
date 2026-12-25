import types;

[[vk_push_constant]] ClusterPushConstants pc;

float3 view_position(float3 p, float4x4 view) {
    return mul(view, float4(p, 1.0)).xyz;
}

bool sphere_aabb(float3 center, float radius, float3 lo, float3 hi) {
    float3 delta = center - clamp(center, lo, hi);
    return dot(delta, delta) <= radius * radius;
}

static const uint GROUP_X = 8;
static const uint MASK_WORDS = (MAX_POINT_LIGHTS + MAX_SPOT_LIGHTS + 31) / 32;
groupshared uint group_mask[MASK_WORDS];
groupshared float4 group_lights[MAX_POINT_LIGHTS + MAX_SPOT_LIGHTS];

struct CellBounds { float3 lo; float3 hi; };

CellBounds cell_bounds(SceneData* scene, uint2 c0, uint2 c1, uint z) {
    float near_z = scene->cluster_near_far.x;
    float far_z = scene->cluster_near_far.y;
    float z0 = near_z * pow(far_z / near_z, float(z) / float(CLUSTER_Z));
    float z1 = near_z * pow(far_z / near_z, float(z + 1) / float(CLUSTER_Z));
    float2 ndc0 = float2(c0) / float2(CLUSTER_X, CLUSTER_Y) * 2.0 - 1.0;
    float2 ndc1 = float2(c1) / float2(CLUSTER_X, CLUSTER_Y) * 2.0 - 1.0;
    float4x4 proj = scene->proj;
    bool ortho = abs(proj[3][2]) < 1e-6;
    float sign_z = proj[3][2] < 0.0 || (ortho && proj[2][2] < 0.0) ? -1.0 : 1.0;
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
    CellBounds b;
    b.lo = float3(min(min(px0.x, px0.y), min(px1.x, px1.y)), min(min(py0.x, py0.y), min(py1.x, py1.y)), z0);
    b.hi = float3(max(max(px0.x, px0.y), max(px1.x, px1.y)), max(max(py0.x, py0.y), max(py1.x, py1.y)), z1);
    return b;
}

// One group covers half a depth slice. It first finds the lights that touch the whole group, then each
// cell tests only those. Bits keep the lights in index order.
[shader("compute")]
[numthreads(GROUP_X, CLUSTER_Y, 1)]
void compute_main(uint3 group : SV_GroupID, uint3 local : SV_GroupThreadID, uint slot : SV_GroupIndex) {
    SceneData* scene = (SceneData*)pc.scene_data;
    ClusterHeader* headers = (ClusterHeader*)pc.clusters;
    uint* indices = (uint*)pc.indices;
    uint* counter = (uint*)pc.counter;
    if (slot < MASK_WORDS) group_mask[slot] = 0;
    GroupMemoryBarrierWithGroupSync();

    float4x4 proj = scene->proj;
    bool ortho = abs(proj[3][2]) < 1e-6;
    float sign_z = proj[3][2] < 0.0 || (ortho && proj[2][2] < 0.0) ? -1.0 : 1.0;
    uint x0 = group.x * GROUP_X;
    CellBounds whole = cell_bounds(scene, uint2(x0, 0), uint2(x0 + GROUP_X, CLUSTER_Y), group.z);
    uint points = scene->point_light_count;
    uint total = points + scene->spot_light_count;
    float4x4 view = scene->view;
    for (uint i = slot; i < total; i += GROUP_X * CLUSTER_Y) {
        bool point = i < points;
        uint id = point ? i : MAX_POINT_LIGHTS + (i - points);
        float4 light = point ? scene->point_lights[i].position_range : scene->spot_lights[i - points].position_range;
        float3 center = view_position(light.xyz, view);
        center.z *= sign_z;
        if (!sphere_aabb(center, light.w, whole.lo, whole.hi)) continue;
        group_lights[id] = float4(center, light.w);
        InterlockedOr(group_mask[id >> 5], 1u << (id & 31));
    }
    GroupMemoryBarrierWithGroupSync();

    uint2 cell = uint2(x0 + local.x, local.y);
    CellBounds b = cell_bounds(scene, cell, cell + 1, group.z);
    uint hit[MASK_WORDS];
    uint count = 0;
    for (uint w = 0; w < MASK_WORDS; ++w) {
        uint out_bits = 0;
        for (uint bits = group_mask[w]; bits != 0; bits &= bits - 1) {
            uint bit = firstbitlow(bits);
            float4 light = group_lights[w * 32 + bit];
            if (sphere_aabb(light.xyz, light.w, b.lo, b.hi)) out_bits |= 1u << bit;
        }
        hit[w] = out_bits;
        count += countbits(out_bits);
    }
    uint offset;
    InterlockedAdd(counter[0], count, offset);
    uint stored = offset < CLUSTER_INDEX_CAPACITY ? min(count, CLUSTER_INDEX_CAPACITY - offset) : 0;
    uint n = 0;
    for (uint w = 0; w < MASK_WORDS; ++w) {
        for (uint bits = hit[w]; bits != 0 && n < stored; bits &= bits - 1) indices[offset + n++] = w * 32 + firstbitlow(bits);
    }
    uint id = cell.x + cell.y * CLUSTER_X + group.z * CLUSTER_X * CLUSTER_Y;
    headers[id].light_offset = min(offset, CLUSTER_INDEX_CAPACITY);
    headers[id].light_count = stored | (stored < count ? CLUSTER_OVERFLOW_BIT : 0);
}
