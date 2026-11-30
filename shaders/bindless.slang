// BINDLESS_TEXTURE_COUNT is injected by shader_system_create at
// runtime. These fallbacks only exist so slangd / a bare slangc invocation can
// still parse the shaders; the engine always overrides them.
#ifndef BINDLESS_TEXTURE_COUNT
#define BINDLESS_TEXTURE_COUNT 1024
#endif

import types;

[[vk_binding(0, 0)]] Texture2D<float4> textures[BINDLESS_TEXTURE_COUNT];
[[vk_binding(1, 0)]] SamplerState samplers[BINDLESS_SAMPLER_COUNT];
[[vk_binding(2, 0)]] TextureCube<float4> cubes[BINDLESS_CUBE_COUNT];

Texture2D<float4> gpu_texture(uint index) {
    return textures[index];
}

SamplerState gpu_sampler(uint index) {
    return samplers[index];
}

extension TextureIndex {
    Texture2D<float4> get() {
        return textures[value];
    }
}

extension CubeIndex {
    TextureCube<float4> get() {
        return cubes[value];
    }
}
