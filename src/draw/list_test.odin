package draw

import "core:testing"

@(private = "file")
hash_of :: proc(l: ^List, seen: ^map[u64]bool) -> (new: bool) {
	h := list_hash(l)
	new = h not_in seen
	seen[h] = true
	return
}

@(test)
list_hash_sees_every_change :: proc(t: ^testing.T) {
	l: List
	defer list_destroy(&l)
	list_reset(&l, {0, 0, 100, 100})
	seen: map[u64]bool
	defer delete(seen)
	testing.expect(t, hash_of(&l, &seen))
	for i in 0 ..< 3 do rect(&l, {f32(i), 0, 10, 10}, WHITE)
	testing.expect(t, hash_of(&l, &seen))
	testing.expect_value(t, list_hash(&l), list_hash(&l))

	for i in 0 ..< 3 {
		words := transmute(^[size_of(Prim) / 4]u32)&l.prims[.Base][i]
		for &word in words do for bit in 0 ..< u32(32) {
			word ~= 1 << bit
			testing.expect(t, hash_of(&l, &seen))
			word ~= 1 << bit
		}
	}

	prims := l.prims[.Base][:]
	prims[0], prims[1] = prims[1], prims[0]
	testing.expect(t, hash_of(&l, &seen), "the order of prims counts")
	prims[0], prims[1] = prims[1], prims[0]
	append(&l.prims[.Popup], pop(&l.prims[.Base]))
	testing.expect(t, hash_of(&l, &seen), "the layer of a prim counts")
}
