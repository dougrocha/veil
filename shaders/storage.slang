import types;

[[vk_binding(3, 0)]] [format("rgba16f")] RWTexture2D<float4> storage_images[BINDLESS_STORAGE_IMAGE_COUNT];

extension StorageImageIndex {
    RWTexture2D<float4> get() {
        return storage_images[value];
    }
}
