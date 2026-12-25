package main
import "core:os"
import "core:fmt"
import "core:strconv"
import sdl "vendor:sdl3"
import gfx "veil:graphics"
import backend "veil:graphics/backend"

mem_stress :: proc(engine: ^gfx.Engine, window: ^sdl.Window, frame: int) {
	@(static) mode: string
	@(static) init: bool
	@(static) n: int
	if !init {
		init = true
		mode = os.get_env("VEIL_STRESS", context.allocator)
		n = strconv.parse_int(os.get_env("VEIL_STRESS_N", context.temp_allocator)) or_else 200
	}
	if mode == "" || frame < 20 || frame > 20 + n do return
	i := frame - 20
	switch mode {
	case "resize":
		sdl.SetWindowSize(window, i32(700 + (i * 37) % 600), i32(400 + (i * 23) % 300))
	case "texture":
		h := gfx.texture_load(engine, "assets/textures/wood_floor.png")
		gfx.texture_unload(engine, h)
	case "cube":
		h := gfx.texture_load_cubemap(engine, "assets/textures/water_scene_cubemap.jpg")
		gfx.texture_unload(engine, h)
	case "material":
		gfx.material_create(engine, fmt.tprintf("stress_%d", i))
	case "mesh":
		gfx.primitive_sphere(engine, radius = 0.1 + f32(i) * 0.001)
	}
	if i % max(n / 5, 1) == 0 do backend.mem_probe(&engine.vk_ctx, fmt.tprintf("%s %d", mode, i))
}
