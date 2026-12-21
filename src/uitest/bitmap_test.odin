package uitest

import "core:bytes"
import "core:image/png"
import "core:os"
import "core:slice"
import "core:testing"

@(private = "file")
pattern :: proc(width, height: int) -> Bitmap {
	b := Bitmap {
		width  = width,
		height = height,
		pixels = make([]u8, width * height * 4),
	}
	for i in 0 ..< width * height {
		x, y := i % width, i / width
		copy(b.pixels[i * 4:], []u8{u8(x * 7), u8(y * 13), u8(x ~ y), u8(x * y)})
	}
	return b
}

@(test)
flat_means_one_color :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	b := Bitmap{8, 8, make([]u8, 8 * 8 * 4)}
	testing.expect(t, bitmap_flat(b))
	b.pixels[len(b.pixels) - 2] = 1
	testing.expect(t, !bitmap_flat(b))
}

@(test)
png_is_lossless :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir, err := os.make_directory_temp("", "veil-uitest-é-*", context.allocator)
	testing.expect(t, err == nil)
	defer os.remove_all(dir)
	for size in ([][2]int{{1, 1}, {257, 131}, {640, 480}}) {
		a := pattern(size.x, size.y)
		path, _ := os.join_path({dir, "shot.png"}, context.allocator)
		testing.expect(t, write_png(path, a))
		data, _ := os.read_entire_file(path, context.allocator)
		image, decode_err := png.load_from_bytes(data)
		testing.expectf(t, decode_err == nil, "core:image/png: %v", decode_err)
		testing.expect(t, image.width == a.width && image.height == a.height && image.channels == 4 && image.depth == 8)
		testing.expect(t, slice.equal(a.pixels, bytes.buffer_to_bytes(&image.pixels)))
	}
	testing.expect(t, !write_png("unused.png", {4, 4, nil}))
}
