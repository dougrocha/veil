#+build windows
package text

import "core:testing"

@(private = "file")
MENU_ICON :: 0xE700

@(test)
menu_icon_keeps_three_clear_lines :: proc(t: ^testing.T) {
	d, created := dwrite_create()
	if !testing.expect(t, created, "DirectWrite") do return
	defer dwrite_destroy(d)
	r := dwrite_rasterizer(d)
	bitmap: Bitmap
	defer delete(bitmap.pixels)
	face, found := r.face(d, .Icon, 400, false, 16)
	if !testing.expect(t, found && face.icon, "the icon font") do return
	points := [1]rune{MENU_ICON}
	glyph: [1]u16
	r.glyphs(d, face.id, points[:], glyph[:])
	for size in ([?]f32{10, 12, 14, 15, 16, 18, 21, 24}) {
		testing.expect(t, r.raster(d, face.id, glyph[0], size, 0, .Lcd, &bitmap))
		testing.expectf(t, bitmap.icon, "at %v", size)
		full, half := 0, 0
		for y in 0 ..< int(bitmap.height) {
			coverage := bitmap.pixels[(y * int(bitmap.width) + int(bitmap.width) / 2) * BITMAP_BYTES_PER_PIXEL]
			if coverage > 150 do full += 1
			else if coverage > 100 && size < 24 do half += 1
		}
		testing.expectf(t, full == 3 && half == 0, "%v: %v clear lines and %v blurred ones", size, full, half)
	}
	letters, _ := r.face(d, .UI, 400, false, 16)
	testing.expect(t, !letters.icon, "letters keep their own contrast")
}
