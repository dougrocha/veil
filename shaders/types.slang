// Generated from the @(shader_shared) declarations in src/graphics. Do not edit.

static const uint CLUSTER_X = 16;
static const uint CLUSTER_Y = 9;
static const uint CLUSTER_Z = 24;
static const uint CLUSTER_COUNT = ((CLUSTER_X * CLUSTER_Y) * CLUSTER_Z);
static const uint CLUSTER_INDEX_CAPACITY = 131072;
static const uint CLUSTER_OVERFLOW_BIT = 0x80000000;
static const uint CLUSTER_BLOCK_X = 8;
static const uint CLUSTER_BLOCK_Y = 9;
static const uint CLUSTER_BLOCKS_X = (CLUSTER_X / CLUSTER_BLOCK_X);
static const uint CLUSTER_BLOCKS_Y = (CLUSTER_Y / CLUSTER_BLOCK_Y);
static const uint CLUSTER_BLOCK_COUNT = ((CLUSTER_BLOCKS_X * CLUSTER_BLOCKS_Y) * CLUSTER_Z);
static const uint CLUSTER_LIGHT_WORDS = ((((MAX_POINT_LIGHTS + MAX_SPOT_LIGHTS) + 31)) / 32);
static const uint FRUSTUM_NEAR_PLANE = 0;
static const uint SAMPLER_LINEAR_REPEAT = 0;
static const uint SAMPLER_LINEAR_CLAMP = 1;
static const uint SAMPLER_NEAREST_CLAMP = 2;
static const uint BINDLESS_SAMPLER_COUNT = 3;
static const uint BINDLESS_STORAGE_IMAGE_COUNT = 16;
static const uint BINDLESS_CUBE_COUNT = 16;
static const uint INSTANCE_MATERIAL_BITS = 14;
static const uint INSTANCE_MATERIAL_MASK = (((1 << INSTANCE_MATERIAL_BITS)) - 1);
static const uint INSTANCE_DRAW_ID_SHIFT = INSTANCE_MATERIAL_BITS;
static const uint INSTANCE_DRAW_ID_BITS = 15;
static const uint MAX_POINT_LIGHTS = 512;
static const uint MAX_DIRECTIONAL_LIGHTS = 2;
static const uint MAX_SPOT_LIGHTS = 32;
static const uint PARTICLE_GROUP_SIZE = 256;
static const uint POST_GROUP_SIZE = 8;
static const uint MAX_POINT_SHADOW_LIGHTS = 8;
static const uint SHADOW_MAP_CASCADE_COUNT = 4;
static const uint POINT_SHADOW_MAP_SIZE = 1024;
static const uint MAX_SHADOW_2D_SLOTS = (((MAX_DIRECTIONAL_LIGHTS * SHADOW_MAP_CASCADE_COUNT)) + MAX_SPOT_LIGHTS);

static const uint DEBUG_VIEW_MODE_TEXTURE_2D = 0;
static const uint DEBUG_VIEW_MODE_SHADOW_CUBE_FACE = 1;
static const uint DEBUG_VIEW_MODE_SHADOW_2D = 2;
static const uint DEBUG_VIEW_MODE_CLUSTER_HEATMAP = 3;

static const uint LIGHT_TYPE_DIRECTIONAL = 0;
static const uint LIGHT_TYPE_SPOT = 1;
static const uint LIGHT_TYPE_POINT = 2;

static const uint ALPHA_MODE_OPAQUE = 0;
static const uint ALPHA_MODE_MASK = 1;
static const uint ALPHA_MODE_BLEND = 2;

struct StorageImageIndex {
    uint value;
};

struct TextureIndex {
    uint value;
};

struct CubeIndex {
    uint value;
};

struct Particle {
    float4 position;
    float4 velocity;
    float4 color;
};

struct ShadowCascadeData {
    float4 split;
    float4 bias;
};

struct TimeInfo {
    float time;
    float delta_time;
    uint frame_count;
    uint _reserved;
};

struct PointLight {
    float4 position_range;
    float4 color_intensity;
};

struct SpotLight {
    float4 position_range;
    float4 direction_inner;
    float4 color_outer;
    float4 intensity_pad;
};

struct ClusterHeader {
    uint light_offset;
    uint light_count;
};

struct DirectionalLight {
    float4 direction_intensity;
    float4 color_shadow_maximum;
};

struct AmbientLight {
    float4 color_brightness;
    uint sky_mip_count;
    float sky_intensity;
    uint _pad1;
    uint _pad2;
};

struct DebugSettings {
    uint show_cascades;
    uint disable_shadows;
    uint light_mask;
    uint clustered_lighting;
};

struct SceneData {
    float4x4 view;
    float4x4 proj;
    float4x4 point_light_view_proj[6][MAX_POINT_SHADOW_LIGHTS];
    float4x4 shadow_2d_view_proj[MAX_SHADOW_2D_SLOTS];
    ShadowCascadeData shadow_cascade_data[MAX_DIRECTIONAL_LIGHTS];
    float4 cam_pos_shadow_map_size;
    TimeInfo time_info;
    PointLight* point_lights;
    SpotLight* spot_lights;
    ClusterHeader* cluster_headers;
    uint* cluster_indices;
    float2 cluster_extent;
    float2 cluster_near_far;
    uint point_light_count;
    uint directional_light_count;
    uint spot_light_count;
    CubeIndex skybox_cube;
    DirectionalLight directional_lights[MAX_DIRECTIONAL_LIGHTS];
    AmbientLight ambient_light;
    DebugSettings debug_settings;
};

struct ParticlePushConstants {
    SceneData* scene_data;
    Particle* particles_in;
    Particle* particles_out;
    float delta_time;
};

struct ClusterPushConstants {
    SceneData* scene_data;
    ClusterHeader* clusters;
    uint* indices;
    uint* counter;
    uint* block_lights;
    uint mark_blocks;
};

struct DebugViewPushConstants {
    uint mode;
    uint index;
    uint face;
    SceneData* scene_data;
};

struct SkyboxPushConstants {
    SceneData* scene_data;
};

struct Transform {
    float4x4 model;
    float4x4 normal_matrix;
};

struct DrawIndexedIndirectCommand {
    uint index_count;
    uint instance_count;
    uint first_index;
    int vertex_offset;
    uint first_instance;
};

struct CullView {
    uint skip_near;
    uint _pad[3];
    float4 planes[6];
};

struct CullRun {
    uint first_candidate;
    uint candidate_count;
    uint first_output;
    uint view_index;
    uint first_index;
    int vertex_offset;
    uint index_count;
    uint _reserved;
    float4 bounds_center;
    float4 bounds_extents;
};

struct CullPushConstants {
    uint* candidates;
    CullRun* runs;
    Transform* transforms;
    CullView* views;
    uint* output_ids;
    DrawIndexedIndirectCommand* commands;
    uint run_count;
    uint init_commands;
};

struct LineVertex {
    float4 position;
    float4 color;
};

struct LinePushConstants {
    SceneData* scene_data;
    LineVertex* vertex_buffer;
    float2 screen_size;
    float thickness;
};

struct Material {
    float4 base_color;
    float4 emissive;
    float perceptual_roughness;
    float metallic;
    TextureIndex base_color_texture;
    TextureIndex metallic_roughness_texture;
    TextureIndex normal_map_texture;
    TextureIndex occlusion_texture;
    uint alpha_mode;
    float alpha_cutoff;
    uint double_sided;
    TextureIndex emissive_texture;
    uint _pad1;
    uint _pad2;
};

struct Vertex {
    float4 pos_uv_x;
    float4 normal_uv_y;
    float4 tangent;
};

struct MeshPushConstants {
    SceneData* scene_data;
    Vertex* vertex_buffer;
    Material* material_buffer;
    Transform* transform_buffer;
    uint* instance_ids;
};

struct TonemapPushConstants {
    TextureIndex hdr_texture;
    StorageImageIndex out_storage;
    float exposure;
    TextureIndex bloom_texture;
    float bloom_strength;
};

struct BloomPushConstants {
    TextureIndex src_texture;
    StorageImageIndex dst_storage;
    float2 src_texel_size;
    uint karis;
    float radius;
};

struct ShadowPushConstants {
    float4x4 view_proj;
    SceneData* scene_data;
    Vertex* vertex_buffer;
    Material* material_buffer;
    Transform* transform_buffer;
    uint* instance_ids;
    uint light_type;
    uint light_index;
};

struct UIVertex {
    float2 position;
    float2 uv;
    uint color;
    uint _pad0;
};

struct UIPushConstants {
    UIVertex* vertex_buffer;
    float2 screen_size;
    TextureIndex atlas_texture;
};
