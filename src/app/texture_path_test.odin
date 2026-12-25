package main

import "core:path/filepath"
import "core:testing"

import gfx "veil:graphics"

@(test)
test_texture_path_key_is_one_per_file :: proc(t: ^testing.T) {
	want := gfx.texture_path_key("assets/models/textures/a.jpg")

	// What the glTF loader asks for. On Windows this has backslashes.
	joined, err := filepath.join({"assets/models", "textures/a.jpg"}, context.temp_allocator)
	testing.expect(t, err == nil)
	testing.expect_value(t, gfx.texture_path_key(joined), want)

	testing.expect_value(t, gfx.texture_path_key("assets/./models//textures/a.jpg"), want)
	testing.expect_value(t, gfx.texture_path_key("assets/textures/../models/textures/a.jpg"), want)
	testing.expect(t, gfx.texture_path_key("assets/textures/a.jpg") != want)
}
