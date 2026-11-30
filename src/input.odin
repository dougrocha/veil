package main

import "core:c"
import gfx "veil:graphics"
import sdl "vendor:sdl3"

mouse_to_pixels :: proc(window: ^sdl.Window, engine: ^gfx.Engine, x, y: f32) -> (pos: gfx.Vec2, ok: bool) {
	window_w, window_h: c.int
	_ = sdl.GetWindowSize(window, &window_w, &window_h)
	return window_to_render_pixels({f32(window_w), f32(window_h)}, gfx.render_viewport(engine), {x, y})
}

window_to_render_pixels :: proc(window_size, viewport, pos: gfx.Vec2) -> (gfx.Vec2, bool) {
	if window_size.x <= 0 || window_size.y <= 0 || viewport.x <= 0 || viewport.y <= 0 do return {}, false
	return pos * viewport / window_size, true
}

movement_keys :: proc() -> bit_set[CameraMovement] {
	keys := sdl.GetKeyboardState(nil)
	held: bit_set[CameraMovement]
	if keys[sdl.Scancode.W] do held += {.Forward}
	if keys[sdl.Scancode.S] do held += {.Backward}
	if keys[sdl.Scancode.A] do held += {.Left}
	if keys[sdl.Scancode.D] do held += {.Right}
	if keys[sdl.Scancode.SPACE] do held += {.Up}
	if keys[sdl.Scancode.LCTRL] do held += {.Down}
	return held
}
