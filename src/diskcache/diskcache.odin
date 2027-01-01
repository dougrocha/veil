package diskcache

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"

user_dir :: proc(name: string, allocator := context.allocator) -> (dir: string, ok: bool) {
	base, err := os.user_cache_dir(context.temp_allocator)
	if err != nil || base == "" do return "", false
	joined, join_err := filepath.join({base, "veil", name}, allocator)
	return joined, join_err == nil
}

// Another process may read or write the same entry, so a file only gets its name when it is complete.
write :: proc(path: string, header, body: []byte) -> os.Error {
	dir, name := filepath.dir(path), filepath.base(path)
	if err := os.make_directory_all(dir); err != nil && err != .Exist do return err

	file := os.create_temp_file(dir, fmt.tprintf("%s.*.tmp", name)) or_return
	temp_path := strings.clone(os.name(file), context.temp_allocator)
	_, err := os.write(file, header)
	if err == nil do _, err = os.write(file, body)
	if close_err := os.close(file); err == nil do err = close_err
	if err == nil do err = os.rename(temp_path, path)
	if err != nil do os.remove(temp_path)
	return err
}
