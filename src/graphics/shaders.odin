package graphics

import zt "../ztrace"
import "core:fmt"
import "core:log"
import "core:mem/virtual"
import "core:hash/xxhash"
import "core:os"
import "core:strconv"
import "core:path/filepath"
import "core:slice"
import "core:strings"

import "../shaderc"
import "../watcher"
import "backend"

VERTEX_ENTRY :: "vertex_main"
FRAGMENT_MAIN :: "fragment_main"
FRAGMENT_MASKED :: "fragment_masked"
COMPUTE_MAIN :: "compute_main"

ShaderSystem :: struct {
	arena:                  virtual.Arena,
	compiler:               shaderc.Compiler,
	bindless_texture_count: u32,
	loaded:                 map[string]LoadedShader,
	cache_dir:              string,
	cache_key:              u64,
	salt:                   u32,
	fw:                     watcher.Watcher,
}

LoadedShader :: struct {
	shader:       backend.Shader,
	entry_points: []backend.ShaderEntryPoint,
}

shader_options :: proc(ss: ^ShaderSystem) -> shaderc.Options {
	macros := make([]shaderc.Macro, 1, context.temp_allocator)
	macros[0] = {"BINDLESS_TEXTURE_COUNT", fmt.tprintf("%d", ss.bindless_texture_count)}
	search_paths := make([]string, 1, context.temp_allocator)
	search_paths[0] = "shaders"
	return {
		search_paths = search_paths,
		macros = macros,
		layout_check = gpu_layout_check when GPU_LAYOUT_CHECK else nil,
	}
}

shader_system_create :: proc(self: ^Engine, bindless_texture_count: u32) -> bool {
	ss := &self.shader_system
	assert(backend.shader_target(&self.vk_ctx) == .SPIRV, "shader_system_create: only SPIR-V output is supported")
	proto_init(ss)
	if ss.cache_dir == "" do shaderc.compiler_init(&ss.compiler) or_return
	zt.mark("slang global session")
	ss.bindless_texture_count = bindless_texture_count

	if ss.cache_dir == "" {
		session := shaderc.session_create(&ss.compiler, shader_options(ss)) or_return
		session->release()
	}
	zt.mark("slang probe session")

	if err := virtual.arena_init_growing(&ss.arena); err != nil {
		log.errorf("Failed to create shader system arena: %v", err)
		return false
	}
	ss.loaded = make(map[string]LoadedShader, virtual.arena_allocator(&ss.arena))

	watcher.init(&ss.fw, "shaders")

	return true
}

shader_system_destroy :: proc(self: ^Engine) {
	ss := &self.shader_system
	for _, loaded in ss.loaded do backend.shader_destroy(&self.vk_ctx, loaded.shader)
	virtual.arena_destroy(&ss.arena)
	watcher.destroy(&ss.fw)
	shaderc.compiler_destroy(&ss.compiler)
}

shader_load :: proc(
	self: ^Engine,
	module_name: string,
	entry_points: []backend.ShaderEntryPoint,
) -> (
	shader: backend.Shader,
	ok: bool,
) {
	ss := &self.shader_system
	entry_names := make([]string, len(entry_points), context.temp_allocator)
	for entry, i in entry_points do entry_names[i] = entry.name
	code := proto_code(ss, module_name, entry_names) or_return
	defer delete(code)
	desc := backend.ShaderDesc {
		code         = code,
		entry_points = entry_points,
	}

	if loaded, exists := ss.loaded[module_name]; exists {
		backend.shader_replace(&self.vk_ctx, loaded.shader, desc)
		return loaded.shader, true
	}

	shader = backend.shader_create(&self.vk_ctx, desc)
	allocator := virtual.arena_allocator(&ss.arena)
	ss.loaded[strings.clone(module_name, allocator)] = {
		shader       = shader,
		entry_points = slice.clone(entry_points, allocator),
	}
	return shader, true
}

shader_reload :: proc(self: ^Engine, module_name: string) {
	loaded := self.shader_system.loaded[module_name]
	if _, load_ok := shader_load(self, module_name, loaded.entry_points); !load_ok {
		log.errorf("Shader reload '%s' failed, keeping old pipelines", module_name)
		return
	}
	if pipelines_rebuild_for_shader(self, loaded.shader) do shadow_cache_invalidate(&self.shadows.cache)
}

shader_poll_hotreload :: proc(self: ^Engine) {
	ss := &self.shader_system

	changed := make(map[string]bool, context.temp_allocator)
	shared_changed := false
	types_changed := false
	for ev in watcher.poll(&ss.fw) {
		if ev.event == .Removed {
			continue
		}

		filename := filepath.base(ev.path)

		if strings.has_prefix(filename, ".") || strings.has_prefix(filename, "#") {
			continue
		}

		if filename == "types.slang" {
			types_changed = true
			continue
		}

		if !strings.has_suffix(filename, ".slang") || filename == ".slang" do continue
		module_name := strings.trim_suffix(filename, ".slang")

		if _, ok := ss.loaded[module_name]; ok {
			changed[module_name] = true
		} else {
			if !shared_changed {
				log.infof("Shared shader file changed: %s", filename)
			}
			shared_changed = true
		}
	}

	if types_changed {
		log.warnf("types.slang changed; restart to apply")
	}

	if shared_changed {
		log.infof("Reloading all %d loaded shaders", len(ss.loaded))
		for module_name in ss.loaded {
			shader_reload(self, module_name)
		}
		return
	}

	for module_name in changed {
		log.infof("Shader changed: %s.slang — reloading pipelines", module_name)
		shader_reload(self, module_name)
	}
}

// PROTOTYPE: SPIR-V on disk, keyed by every shader source. Slang starts only on a miss.
proto_init :: proc(ss: ^ShaderSystem) {
	ss.cache_dir, _ = os.lookup_env("VEIL_SPV_CACHE", context.allocator)
	if v, ok := os.lookup_env("VEIL_SPV_SALT", context.temp_allocator); ok {
		n, _ := strconv.parse_int(v)
		ss.salt = u32(n)
	}
	if ss.cache_dir == "" do return
	files, _ := os.read_all_directory_by_path("shaders", context.temp_allocator)
	slice.sort_by(files, proc(a, b: os.File_Info) -> bool {return a.name < b.name})
	key := u64(ss.bindless_texture_count)
	for f in files {
		data, err := os.read_entire_file(f.fullpath, context.temp_allocator)
		if err != nil do continue
		key = xxhash.XXH3_64_with_seed(data, key)
	}
	dll := fmt.tprintf("%s/slang.dll", filepath.dir(os.args[0]))
	if info, err := os.stat(dll, context.temp_allocator); err == nil {
		stamp := fmt.tprintf("%d %v", info.size, info.modification_time)
		key = xxhash.XXH3_64_with_seed(transmute([]byte)stamp, key)
	} else do log.warnf("spv cache: no %s", dll)
	ss.cache_key = key
}

proto_code :: proc(ss: ^ShaderSystem, module: string, entries: []string) -> (code: []byte, ok: bool) {
	path: string
	hit := false
	if ss.cache_dir != "" {
		key := ss.cache_key
		for e in entries do key = xxhash.XXH3_64_with_seed(transmute([]byte)e, key)
		path = fmt.tprintf("%s/%s-%16x.spv", ss.cache_dir, module, key)
		if data, err := os.read_entire_file(path, context.allocator); err == nil do code, hit = data, true
	}
	if ss.cache_dir != "" do fmt.eprintfln("C %s %s", module, "hit" if hit else "miss")
	if !hit {
		if ss.compiler.global_session == nil do shaderc.compiler_init(&ss.compiler) or_return
		code = shaderc.compile(&ss.compiler, module, entries, shader_options(ss)) or_return
		if path != "" do _ = os.write_entire_file(path, code)
	}
	if ss.salt != 0 {
		// OpSource-free salt: bump the SPIR-V bound, so a driver cache keyed by the module misses.
		(cast([^]u32)raw_data(code))[3] += ss.salt
	}
	return code, true
}
