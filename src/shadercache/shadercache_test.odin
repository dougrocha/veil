package shadercache

import "core:os"
import "core:slice"
import "core:testing"
import "core:time"

SETTINGS := []string{"compiler 1", "COUNT", "8"}
ENTRIES := []string{"vertex_main", "fragment_main"}
CODE := []byte{3, 2, 35, 7, 1, 2, 3, 4}

@(private = "file")
Fixture :: struct {
	root, sources, entries: string,
}

@(private = "file")
fixture_create :: proc(t: ^testing.T) -> (f: Fixture) {
	root, err := os.make_directory_temp("", "shadercache", context.temp_allocator)
	testing.expect_value(t, err, nil)
	f.root = root
	f.sources = join(root, "shaders")
	f.entries = join(root, "cache/entries")
	testing.expect_value(t, os.make_directory(f.sources), nil)
	put(t, join(f.sources, "mesh.slang"), "import types;")
	put(t, join(f.sources, "types.slang"), "struct A {}")
	return
}

@(private = "file")
fixture_destroy :: proc(t: ^testing.T, f: Fixture) {
	testing.expect_value(t, os.remove_all(f.root), nil)
}

@(private = "file")
join :: proc(a, b: string) -> string {
	path, _ := os.join_path({a, b}, context.temp_allocator)
	return path
}

@(private = "file")
put :: proc(t: ^testing.T, path, text: string) {
	testing.expect_value(t, os.write_entire_file(path, transmute([]byte)text), nil)
}

// What one launch sees.
@(private = "file")
launch :: proc(f: Fixture, settings := SETTINGS) -> (c: Cache) {
	open(&c, f.entries, f.sources, settings, context.temp_allocator)
	return
}

@(private = "file")
hit :: proc(c: Cache, module := "mesh", entry_points := ENTRIES) -> bool {
	c := c
	code, ok := load(&c, module, entry_points, context.temp_allocator)
	return ok && slice.equal(code, CODE)
}

@(test)
an_entry_serves_later_launches :: proc(t: ^testing.T) {
	f := fixture_create(t)
	defer fixture_destroy(t, f)
	c := launch(f)
	testing.expect(t, !hit(c))
	store(&c, "mesh", ENTRIES, CODE)
	testing.expect(t, hit(c))
	testing.expect(t, hit(launch(f)))

	files, err := os.read_all_directory_by_path(f.entries, context.temp_allocator)
	testing.expect_value(t, err, nil)
	testing.expect_value(t, len(files), 1)
}

@(test)
every_input_change_misses :: proc(t: ^testing.T) {
	f := fixture_create(t)
	defer fixture_destroy(t, f)
	c := launch(f)
	store(&c, "mesh", ENTRIES, CODE)

	testing.expect(t, !hit(launch(f, {"compiler 2", "COUNT", "8"})), "compiler version")
	testing.expect(t, !hit(launch(f, {"compiler 1", "COUNT", "9"})), "macro value")
	testing.expect(t, !hit(launch(f, {"compiler 1", "COUNT8", ""})), "text moved between settings")
	testing.expect(t, !hit(c, entry_points = {"vertex_main"}), "entry points")
	testing.expect(t, !hit(c, module = "line"), "module")
	testing.expect_value(t, os.rename(join(f.entries, "mesh.bin"), join(f.entries, "line.bin")), nil)
	testing.expect(t, !hit(c, module = "line"), "another module's file")
	testing.expect_value(t, os.rename(join(f.entries, "line.bin"), join(f.entries, "mesh.bin")), nil)

	types := join(f.sources, "types.slang")
	put(t, types, "struct B {}")
	testing.expect(t, !hit(launch(f)), "imported file of the same size")
	put(t, types, "struct A {}")
	testing.expect(t, hit(launch(f)), "edit undone")

	added := join(f.sources, "new.slang")
	put(t, added, "")
	testing.expect(t, !hit(launch(f)), "file added")
	testing.expect_value(t, os.remove(added), nil)
	testing.expect_value(t, os.rename(types, join(f.sources, "kinds.slang")), nil)
	testing.expect(t, !hit(launch(f)), "file renamed")
}

@(test)
a_damaged_entry_misses_and_is_replaced :: proc(t: ^testing.T) {
	f := fixture_create(t)
	defer fixture_destroy(t, f)
	c := launch(f)
	store(&c, "mesh", ENTRIES, CODE)
	path := join(f.entries, "mesh.bin")
	good, err := os.read_entire_file(path, context.temp_allocator)
	testing.expect_value(t, err, nil)

	for size in 0 ..< len(good) {
		testing.expect_value(t, os.write_entire_file(path, good[:size]), nil)
		testing.expectf(t, !hit(c), "cut to %d bytes", size)
	}
	for i in 0 ..< len(good) {
		bad := slice.clone(good, context.temp_allocator)
		bad[i] ~= 1
		testing.expect_value(t, os.write_entire_file(path, bad), nil)
		testing.expectf(t, !hit(c), "bit flipped in byte %d", i)
	}
	store(&c, "mesh", ENTRIES, CODE)
	testing.expect(t, hit(c))
}

@(test)
code_from_files_that_changed_is_not_kept :: proc(t: ^testing.T) {
	f := fixture_create(t)
	defer fixture_destroy(t, f)
	mesh := join(f.sources, "mesh.slang")

	c := launch(f)
	put(t, mesh, "import types; // new")
	store(&c, "mesh", ENTRIES, CODE)
	put(t, mesh, "import types;")
	testing.expect(t, !hit(launch(f)), "edited during the compile")

	c = launch(f)
	later := time.time_add(time.now(), time.Second)
	testing.expect_value(t, os.change_times(mesh, later, later), nil)
	store(&c, "mesh", ENTRIES, CODE)
	testing.expect(t, !hit(launch(f)), "edited and undone during the compile")
}

@(test)
no_cache_folder_only_misses :: proc(t: ^testing.T) {
	f := fixture_create(t)
	defer fixture_destroy(t, f)
	// A file where the folder should be: nothing can be read or written there.
	put(t, join(f.root, "cache"), "")
	c := launch(f)
	store(&c, "mesh", ENTRIES, CODE)
	testing.expect(t, !hit(c))

	off: Cache
	store(&off, "mesh", ENTRIES, CODE)
	testing.expect(t, !hit(off))

	open(&off, f.entries, join(f.root, "absent"), SETTINGS)
	testing.expect_value(t, off.dir, "")
}
