#+build !darwin

package graphics

system_ui_font_path :: proc(allocator := context.allocator) -> (path: string, ok: bool) {
	return "", false
}
