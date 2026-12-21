// Generated from the @(shader_shared) declarations in src/draw. Do not edit.

static const uint PRIM_FLAG_HORIZONTAL = 1;
static const uint PRIM_FLAG_ICON = 2;

static const uint PRIM_KIND_RECT = 0;
static const uint PRIM_KIND_SHADOW = 1;
static const uint PRIM_KIND_IMAGE = 2;
static const uint PRIM_KIND_GLYPH_MASK = 3;
static const uint PRIM_KIND_GLYPH_LCD = 4;
static const uint PRIM_KIND_GLYPH_COLOR = 5;
static const uint PRIM_KIND_ARC = 6;

struct TextureIndex {
    uint value;
};

struct Prim {
    float4 rect;
    float4 clip;
    float4 uv;
    float4 radii;
    uint fill;
    uint fill2;
    uint stroke;
    uint stroke2;
    float stroke_width;
    float blur;
    TextureIndex texture;
    uint kind;
    float2 gradient;
    float clip_radius;
    uint flags;
};

struct DrawPushConstants {
    Prim* prims;
    float2 viewport;
    float4 gamma_ratios;
    float enhanced_contrast;
    float grayscale_contrast;
    float cleartype_level;
    uint bgr;
};
