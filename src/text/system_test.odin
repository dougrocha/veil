package text

import "base:runtime"
import "core:fmt"
import "core:testing"

@(private = "file")
@(thread_local)
shaped: int

@(private = "file")
test_system :: proc() -> (s: System) {
	shaped = 0
	s.allocator = context.allocator
	s.layouts.allocator = context.allocator
	s.shaper.shape = proc(
		data: rawptr,
		str: string,
		p: Params,
		spans: []Span,
		out: ^Layout,
		allocator: runtime.Allocator,
	) -> bool {
		shaped += 1
		out.text_len = len(str)
		out.glyphs = make([]Placed_Glyph, len(str), allocator)
		return true
	}
	return
}

@(test)
a_card_that_closes_and_opens_again_is_not_shaped_twice :: proc(t: ^testing.T) {
	s := test_system()
	defer system_destroy(&s)
	first := layout(&s, "Settings", {})
	for _ in 0 ..< 1000 do frame_end(&s)
	testing.expect(t, layout(&s, "Settings", {}) == first)
	testing.expect_value(t, shaped, 1)
}

@(test)
the_layout_cache_drops_the_oldest_text_when_it_is_full :: proc(t: ^testing.T) {
	s := test_system()
	defer system_destroy(&s)
	long := make([]u8, 4096)
	defer delete(long)
	for &c in long do c = 'a'
	kept := layout(&s, "kept", {})
	for i in 0 ..< 400 {
		copy(long, fmt.tprintf("%4d", i))
		layout(&s, string(long), {})
		testing.expect(t, layout(&s, "kept", {}) == kept)
		frame_end(&s)
		testing.expect(t, s.layout_bytes <= LAYOUT_CACHE_BYTES)
	}
	testing.expect_value(t, shaped, 401)
	testing.expect(t, len(s.layouts) < 60 && len(s.layouts) > 15)

	held := 0
	for _, entry in s.layouts do held += entry.bytes
	testing.expect_value(t, s.layout_bytes, held)
}

@(test)
text_on_screen_is_never_dropped :: proc(t: ^testing.T) {
	s := test_system()
	defer system_destroy(&s)
	long := make([]u8, LAYOUT_CACHE_BYTES)
	defer delete(long)
	for &c in long do c = 'a'
	first := layout(&s, string(long), {})
	second := layout(&s, "small", {})
	for _ in 0 ..< 3 {
		testing.expect(t, layout(&s, string(long), {}) == first)
		testing.expect(t, layout(&s, "small", {}) == second)
		frame_end(&s)
	}
	testing.expect_value(t, shaped, 2)
	for _ in 0 ..< 3 do frame_end(&s)
	testing.expect(t, s.layout_bytes < LAYOUT_CACHE_BYTES / 2, "text that left the screen is still held")
}
