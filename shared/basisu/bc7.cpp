#include "basisu_transcoder.h"

#include <algorithm>
#include <cstring>

using namespace basist;

extern "C" {

// bc7f::init alone is not enough: the encoder also reads tables that only the transcoder fills.
void veil_bc7_init() {
	basisu_transcoder_init();
	bc7f::init();
}

void veil_bc7_compress(uint8_t *blocks, const uint8_t *pixels, int32_t width, int32_t height) {
	for (int32_t y = 0; y < height; y += 4) {
		for (int32_t x = 0; x < width; x += 4) {
			color_rgba block[16];
			for (int32_t i = 0; i < 16; i++) {
				size_t column = std::min(x + i % 4, width - 1), row = std::min(y + i / 4, height - 1);
				memcpy(&block[i], pixels + (row * width + column) * 4, 4);
			}
			bc7f::fast_pack_bc7_auto_rgba(blocks, block, bc7f::cPackBC7FlagDefaultPartiallyAnalytical);
			blocks += 16;
		}
	}
}

bool veil_bc7_unpack(const uint8_t *block, uint8_t *pixels) {
	return bc7u::unpack_bc7(block, reinterpret_cast<color_rgba *>(pixels));
}
}
