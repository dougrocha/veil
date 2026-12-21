package backend

import vk "vendor:vulkan"

cmd_clear_color :: proc(cmd: CommandBuffer, img: Image, color: [4]f32) {
	slot := image_slot(cmd.ctx, img)
	value := vk.ClearColorValue {
		float32 = color,
	}
	whole := vk.ImageSubresourceRange {
		aspectMask = {.COLOR},
		levelCount = slot.desc.mip_levels,
		layerCount = slot.desc.array_layers,
	}
	vk.CmdClearColorImage(cmd.handle, slot.image, .TRANSFER_DST_OPTIMAL, &value, 1, &whole)
}
