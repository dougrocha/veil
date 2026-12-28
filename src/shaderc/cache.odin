package shaderc

import "core:crypto/sha2"
import "core:encoding/endian"
import "core:fmt"
import "core:log"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"

Digest :: [sha2.DIGEST_SIZE_256]byte

Cache :: struct {
	dir:        string,
	source_dir: string,
	settings:   Digest,
	sources:    Sources,
}

Sources :: struct {
	digest: Digest,
	// The times of the files and their folder. Not part of an entry's hash. They show an edit that was undone while
	// the compiler ran.
	times:  Digest,
}

cache_user_dir :: proc(allocator := context.allocator) -> (dir: string, ok: bool) {
	base, err := os.user_cache_dir(context.temp_allocator)
	if err != nil || base == "" do return "", false
	joined, join_err := filepath.join({base, "veil", "shaders"}, allocator)
	return joined, join_err == nil
}

// `settings` must hold everything but the files in `source_dir` that changes the compiler's output.
cache_open :: proc(c: ^Cache, dir, source_dir: string, settings: []string, allocator := context.allocator) {
	sources, ok := read_sources(source_dir)
	if !ok do return

	hash: sha2.Context_256
	sha2.init_256(&hash)
	for setting in settings do add(&hash, transmute([]byte)setting)
	sha2.final(&hash, c.settings[:])
	c.sources = sources
	c.dir = strings.clone(dir, allocator)
	c.source_dir = strings.clone(source_dir, allocator)
}

cache_load :: proc(
	c: ^Cache,
	module: string,
	entry_points: []string,
	allocator := context.allocator,
) -> (
	code: []byte,
	ok: bool,
) {
	if c.dir == "" do return nil, false
	data, err := os.read_entire_file(entry_path(c, module), context.temp_allocator)
	if err != nil || len(data) <= size_of(Digest) do return nil, false

	saved := data[size_of(Digest):]
	digest := entry_digest(c, module, entry_points, saved)
	if !slice.equal(data[:size_of(Digest)], digest[:]) do return nil, false
	return slice.clone(saved, allocator), true
}

// Call only with code compiled after `cache_open`, from files in `source_dir` alone.
cache_store :: proc(c: ^Cache, module: string, entry_points: []string, code: []byte) {
	if c.dir == "" do return
	// The compiler may have read text that is newer than the hash.
	if sources, ok := read_sources(c.source_dir); !ok || sources != c.sources do return

	digest := entry_digest(c, module, entry_points, code)
	if err := write(entry_path(c, module), digest[:], code); err != nil {
		log.debugf("Could not save the compiled shader %s: %v", module, err)
	}
}

// Another process may read or write the same entry, so a file only gets its name when it is complete.
@(private)
write :: proc(path: string, digest, code: []byte) -> os.Error {
	dir, name := filepath.dir(path), filepath.base(path)
	if err := os.make_directory_all(dir); err != nil && err != .Exist do return err

	file := os.create_temp_file(dir, fmt.tprintf("%s.*.tmp", name)) or_return
	temp_path := strings.clone(os.name(file), context.temp_allocator)
	_, err := os.write(file, digest)
	if err == nil do _, err = os.write(file, code)
	if close_err := os.close(file); err == nil do err = close_err
	if err == nil do err = os.rename(temp_path, path)
	if err != nil do os.remove(temp_path)
	return err
}

@(private)
entry_path :: proc(c: ^Cache, module: string) -> string {
	return fmt.tprintf("%s/%s.bin", c.dir, module)
}

@(private)
entry_digest :: proc(c: ^Cache, module: string, entry_points: []string, code: []byte) -> (digest: Digest) {
	hash: sha2.Context_256
	sha2.init_256(&hash)
	add(&hash, c.sources.digest[:])
	add(&hash, c.settings[:])
	add(&hash, transmute([]byte)module)
	for entry in entry_points do add(&hash, transmute([]byte)entry)
	add(&hash, code)
	sha2.final(&hash, digest[:])
	return
}

// Editors' swap, lock and backup files. They come and go while a shader is open, so they are not hashed, and code
// compiled from one must not be kept.
is_editor_file :: proc(name: string) -> bool {
	return strings.has_prefix(name, ".") || strings.has_prefix(name, "#") || strings.has_suffix(name, "~")
}

// All other files, not only the ones a module names today: a new file can take the place of one that Slang found before.
@(private)
read_sources :: proc(dir: string) -> (sources: Sources, ok: bool) {
	files, err := os.read_all_directory_by_path(dir, context.temp_allocator)
	if err != nil do return {}, false
	slice.sort_by(files, proc(a, b: os.File_Info) -> bool {return a.name < b.name})

	folder, folder_err := os.stat(dir, context.temp_allocator)
	if folder_err != nil do return {}, false

	hash, times: sha2.Context_256
	sha2.init_256(&hash)
	sha2.init_256(&times)
	add_time(&times, folder)
	for file in files {
		if file.type == .Directory || is_editor_file(file.name) do continue
		text, read_err := os.read_entire_file(file.fullpath, context.temp_allocator)
		if read_err != nil do return {}, false
		add(&hash, transmute([]byte)file.name)
		add(&hash, text)
		add_time(&times, file)
	}
	sha2.final(&hash, sources.digest[:])
	sha2.final(&times, sources.times[:])
	return sources, true
}

@(private)
add_time :: proc(hash: ^sha2.Context_256, file: os.File_Info) {
	nanoseconds := file.modification_time._nsec
	add(hash, mem.ptr_to_bytes(&nanoseconds))
}

// With its length, so that moving text from one part to the next changes the hash.
@(private)
add :: proc(hash: ^sha2.Context_256, part: []byte) {
	size: [8]byte
	endian.unchecked_put_u64le(size[:], u64(len(part)))
	sha2.update(hash, size[:])
	sha2.update(hash, part)
}
