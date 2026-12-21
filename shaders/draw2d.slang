import draw_types;

[[vk_binding(0, 0)]] Texture2D<float4> textures[];
[[vk_binding(1, 0)]] SamplerState samplers[];

[[vk_push_constant]] DrawPushConstants pc;

static const float PI = 3.14159265358979;
static const float AA_MARGIN = 1.0;
static const float SHADOW_REACH = 1.5;

struct VSOutput {
    float4 pos : SV_Position;
    nointerpolation uint prim;
};

struct DualOutput {
    [[vk::location(0), vk::index(0)]] float4 color : SV_Target0;
    [[vk::location(0), vk::index(1)]] float4 weights : SV_Target1;
};

struct Shaded {
    float4 color;
    float4 weights;
};

float4 unpack_color(uint c) {
    return float4(
        float((c >> 0) & 0xFF),
        float((c >> 8) & 0xFF),
        float((c >> 16) & 0xFF),
        float((c >> 24) & 0xFF)
    ) / 255.0;
}

float4 premultiply(float4 c) {
    return float4(c.rgb * c.a, c.a);
}

bool is_glyph(uint kind) {
    return kind == PRIM_KIND_GLYPH_MASK || kind == PRIM_KIND_GLYPH_LCD || kind == PRIM_KIND_GLYPH_COLOR;
}

float4 prim_bounds(Prim prim) {
    float margin = AA_MARGIN;
    if (prim.kind == PRIM_KIND_SHADOW) {
        margin = prim.blur * SHADOW_REACH + AA_MARGIN;
    } else if (is_glyph(prim.kind)) {
        margin = 0.0;
    }
    float4 bounds = float4(prim.rect.xy - margin, prim.rect.xy + prim.rect.zw + margin);
    bounds.xy = max(bounds.xy, prim.clip.xy - AA_MARGIN);
    bounds.zw = min(bounds.zw, prim.clip.zw + AA_MARGIN);
    bounds.zw = max(bounds.zw, bounds.xy);
    return bounds;
}

[shader("vertex")]
VSOutput vertex_main(uint vertex_index : SV_VertexID, uint instance_index : SV_InstanceID) {
    let prim = pc.prims[instance_index];
    let corners = uint2(0x32, 0x2C);
    let corner = float2(float((corners.x >> vertex_index) & 1), float((corners.y >> vertex_index) & 1));
    let bounds = prim_bounds(prim);
    let position = lerp(bounds.xy, bounds.zw, corner);

    VSOutput output;
    output.pos = float4(position / pc.viewport * 2.0 - 1.0, 0.0, 1.0);
    output.prim = instance_index;
    return output;
}

float coverage(float d) {
    return saturate(0.5 - d);
}

float corner_radius(float2 p, float4 radii) {
    let side = p.x > 0.0 ? radii.yz : radii.xw;
    return p.y > 0.0 ? side.y : side.x;
}

float rounded_box(float2 p, float2 half_size, float radius) {
    radius = min(radius, min(half_size.x, half_size.y));
    let q = abs(p) - half_size + radius;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}

float shape_distance(Prim prim, float2 px) {
    let half_size = prim.rect.zw * 0.5;
    let p = px - prim.rect.xy - half_size;
    return rounded_box(p, half_size, corner_radius(p, prim.radii));
}

float clip_coverage(Prim prim, float2 px) {
    let half_size = (prim.clip.zw - prim.clip.xy) * 0.5;
    let p = px - prim.clip.xy - half_size;
    return coverage(rounded_box(p, half_size, prim.clip_radius));
}

float gradient_t(Prim prim, float2 px) {
    let along = (prim.flags & PRIM_FLAG_HORIZONTAL) != 0 ? px.x - prim.rect.x : px.y - prim.rect.y;
    let span = prim.gradient.y - prim.gradient.x;
    return span > 0.0 ? saturate((along - prim.gradient.x) / span) : step(prim.gradient.x, along);
}

float4 paint(uint top, uint bottom, float t) {
    return lerp(premultiply(unpack_color(top)), premultiply(unpack_color(bottom)), t);
}

float4 with_stroke(Prim prim, float d, float t, float4 inside) {
    let outer = coverage(d);
    var color = inside * outer;
    if (prim.stroke_width > 0.0) {
        let band = outer - coverage(d + prim.stroke_width);
        let stroke = paint(prim.stroke, prim.stroke2, t) * band;
        color = stroke + color * (1.0 - stroke.a);
    }
    return color;
}

float gaussian(float x, float sigma) {
    return exp(-(x * x) / (2.0 * sigma * sigma)) / (sqrt(2.0 * PI) * sigma);
}

float2 erf_approx(float2 x) {
    let s = sign(x);
    let a = abs(x);
    var r = 1.0 + (0.278393 + (0.230389 + 0.078108 * (a * a)) * a) * a;
    r *= r;
    return s - s / (r * r);
}

float shadow_row(float x, float y, float sigma, float corner, float2 half_size) {
    let delta = min(half_size.y - corner - abs(y), 0.0);
    let curved = half_size.x - corner + sqrt(max(0.0, corner * corner - delta * delta));
    let integral = 0.5 + 0.5 * erf_approx((x + float2(-curved, curved)) * (sqrt(0.5) / sigma));
    return integral.y - integral.x;
}

float shadow_mask(Prim prim, float2 px) {
    let sigma = prim.blur * 0.5;
    let half_size = prim.rect.zw * 0.5;
    let p = px - prim.rect.xy - half_size;
    let corner = min(corner_radius(p, prim.radii), min(half_size.x, half_size.y));
    let start = clamp(-3.0 * sigma, p.y - half_size.y, p.y + half_size.y);
    let end = clamp(3.0 * sigma, p.y - half_size.y, p.y + half_size.y);
    let step_size = (end - start) / 4.0;
    var y = start + step_size * 0.5;
    var value = 0.0;
    for (int i = 0; i < 4; i++) {
        value += shadow_row(p.x, p.y - y, sigma, corner, half_size) * gaussian(y, sigma) * step_size;
        y += step_size;
    }
    return value;
}

float arc_distance(Prim prim, float2 px) {
    let thickness = prim.stroke_width;
    let radius = min(prim.rect.z, prim.rect.w) * 0.5 - thickness * 0.5;
    let half_angle = clamp(prim.uv.y, 0.0, 2.0 * PI) * 0.5;
    let mid = prim.uv.x + half_angle;
    let p = px - prim.rect.xy - prim.rect.zw * 0.5;
    let c = cos(mid);
    let s = sin(mid);
    let q = float2(c * p.x + s * p.y, c * p.y - s * p.x);
    let r = float2(abs(q.y), q.x);
    let aperture = float2(sin(half_angle), cos(half_angle));
    let d = aperture.y * r.x > aperture.x * r.y ? length(r - aperture * radius) : abs(length(r) - radius);
    return d - thickness * 0.5;
}

float4 sample_image(Prim prim, float2 px) {
    let local = (px - prim.rect.xy) / prim.rect.zw;
    var uv = lerp(prim.uv.xy, prim.uv.zw, local);
    uint width, height;
    textures[NonUniformResourceIndex(prim.texture.value)].GetDimensions(width, height);
    let half_texel = 0.5 / float2(float(max(width, 1u)), float(max(height, 1u)));
    let lo = min(prim.uv.xy, prim.uv.zw) + half_texel;
    let hi = max(prim.uv.xy, prim.uv.zw) - half_texel;
    uv = clamp(uv, min(lo, hi), max(lo, hi));
    return textures[NonUniformResourceIndex(prim.texture.value)].Sample(samplers[0], uv);
}

float4 glyph_texel(Prim prim, float2 px) {
    let local = (px - prim.rect.xy) / prim.rect.zw;
    let texel = int2(floor(lerp(prim.uv.xy, prim.uv.zw, local)));
    return textures[NonUniformResourceIndex(prim.texture.value)].Load(int3(texel, 0));
}

float light_on_dark(float contrast, float3 color) {
    return contrast * saturate(dot(color, float3(0.30, 0.59, 0.11) * -4.0) + 3.0);
}

float enhance_contrast(float alpha, float k) {
    return alpha * (k + 1.0) / (alpha * k + 1.0);
}

float3 enhance_contrast3(float3 alpha, float k) {
    return alpha * (k + 1.0) / (alpha * k + 1.0);
}

float alpha_correction(float a, float f, float4 g) {
    return a + a * (1.0 - a) * ((g.x * f + g.y) * a + (g.z * f + g.w));
}

float3 alpha_correction3(float3 a, float3 f, float4 g) {
    return a + a * (1.0 - a) * ((g.x * f + g.y) * a + (g.z * f + g.w));
}

float4 mask_glyph(Prim prim, float alpha) {
    let fg = unpack_color(prim.fill);
    let contrast = (prim.flags & PRIM_FLAG_ICON) != 0 ? 0.0 : pc.grayscale_contrast;
    let k = light_on_dark(contrast, fg.rgb);
    let intensity = dot(fg.rgb, float3(0.25, 0.5, 0.25));
    let corrected = alpha_correction(enhance_contrast(alpha, k), intensity, pc.gamma_ratios);
    return premultiply(fg) * saturate(corrected);
}

Shaded lcd_glyph(Prim prim, float4 texel) {
    let fg = unpack_color(prim.fill);
    let subpixels = pc.bgr != 0 ? texel.bgr : texel.rgb;
    let mixed = lerp(texel.aaa, subpixels, pc.cleartype_level);
    let k = light_on_dark(pc.enhanced_contrast, fg.rgb);
    let weights = saturate(alpha_correction3(enhance_contrast3(mixed, k), fg.rgb, pc.gamma_ratios)) * fg.a;
    Shaded shaded;
    shaded.weights = float4(weights, max(weights.r, max(weights.g, weights.b)));
    shaded.color = float4(weights * fg.rgb, shaded.weights.a);
    return shaded;
}

Shaded shade(VSOutput input, bool dual) {
    let prim = pc.prims[input.prim];
    let px = input.pos.xy;
    Shaded shaded;
    shaded.color = float4(0.0);
    shaded.weights = float4(0.0);
    switch (prim.kind) {
    case PRIM_KIND_RECT: {
        let t = gradient_t(prim, px);
        shaded.color = with_stroke(prim, shape_distance(prim, px), t, paint(prim.fill, prim.fill2, t));
        break;
    }
    case PRIM_KIND_SHADOW: {
        let mask = prim.blur >= 1.0 ? shadow_mask(prim, px) : coverage(shape_distance(prim, px));
        shaded.color = premultiply(unpack_color(prim.fill)) * saturate(mask);
        break;
    }
    case PRIM_KIND_IMAGE: {
        let image = sample_image(prim, px) * premultiply(unpack_color(prim.fill));
        shaded.color = with_stroke(prim, shape_distance(prim, px), gradient_t(prim, px), image);
        break;
    }
    case PRIM_KIND_GLYPH_MASK: {
        shaded.color = mask_glyph(prim, glyph_texel(prim, px).a);
        break;
    }
    case PRIM_KIND_GLYPH_LCD: {
        let texel = glyph_texel(prim, px);
        if (dual) {
            let clip = clip_coverage(prim, px);
            var lcd = lcd_glyph(prim, texel);
            lcd.color *= clip;
            lcd.weights *= clip;
            return lcd;
        }
        shaded.color = mask_glyph(prim, texel.a);
        break;
    }
    case PRIM_KIND_GLYPH_COLOR: {
        shaded.color = glyph_texel(prim, px) * unpack_color(prim.fill).a;
        break;
    }
    case PRIM_KIND_ARC: {
        shaded.color = premultiply(unpack_color(prim.fill)) * coverage(arc_distance(prim, px));
        break;
    }
    default:
        break;
    }
    shaded.color *= clip_coverage(prim, px);
    shaded.weights = shaded.color.aaaa;
    return shaded;
}

[shader("fragment")]
float4 fragment_main(VSOutput input) : SV_TARGET {
    return shade(input, false).color;
}

[shader("fragment")]
DualOutput fragment_dual(VSOutput input) {
    let shaded = shade(input, true);
    DualOutput output;
    output.color = shaded.color;
    output.weights = shaded.weights;
    return output;
}
