// Metallic-roughness BRDF for punctual lights. Pure: values in, radiance out.

static const float PI = 3.14159265;

// GGX / Trowbridge-Reitz normal distribution. a = perceptual_roughness^2.
float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}

// Height-correlated Smith visibility: G / (4 NoV NoL) folded into one term.
float V_SmithGGXCorrelated(float NoV, float NoL, float a) {
    float a2 = a * a;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / (gv + gl);
}

float3 F_Schlick(float3 f0, float VoH) {
    return f0 + (1.0 - f0) * pow(1.0 - VoH, 5.0);
}

float3 pbr_f0(float3 albedo, float metallic) {
    return lerp(float3(0.04), albedo, metallic);
}

// Karis' analytic fit of the split-sum environment BRDF (scale, bias) applied to f0.
float3 env_brdf_approx(float3 f0, float perceptual_roughness, float NoV) {
    const float4 c0 = float4(-1.0, -0.0275, -0.572, 0.022);
    const float4 c1 = float4(1.0, 0.0425, 1.04, -0.04);
    float4 r = perceptual_roughness * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    float2 ab = float2(-1.04, 1.04) * a004 + r.zw;
    return f0 * ab.x + ab.y;
}

// Outgoing radiance per unit light irradiance, NoL included.
float3 brdf_direct(float3 albedo, float metallic, float perceptual_roughness, float3 N, float3 V, float3 L) {
    float3 H = normalize(V + L);
    float NoV = max(dot(N, V), 1e-4);
    float NoL = saturate(dot(N, L));
    float NoH = saturate(dot(N, H));
    float VoH = saturate(dot(V, H));

    float a = perceptual_roughness * perceptual_roughness;
    float3 F = F_Schlick(pbr_f0(albedo, metallic), VoH);
    float3 specular = D_GGX(NoH, a) * V_SmithGGXCorrelated(NoV, NoL, a) * F;
    float3 diffuse = (1.0 - F) * (1.0 - metallic) * albedo / PI;
    return (diffuse + specular) * NoL;
}
