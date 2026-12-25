package graphics

import "core:fmt"
import "core:log"
import "core:mem/virtual"
import "core:path/filepath"
import "core:slice"
import "core:strings"

import "../shaderc"
import "../shadercache"
import "../watcher"
import "backend"

VERTEX_ENTRY :: "vertex_main"
FRAGMENT_MAIN :: "fragment_main"
FRAGMENT_MASKED :: "fragment_masked"
COMPUTE_MAIN :: "compute_main"

ShaderSystem :: struct {
	arena:                  virtual.Arena,
	compiler:               shaderc.Compiler, // started by the first compile
	cache:                  shadercache.Cache,
	bindless_texture_count: u32,
	loaded:                 map[string]LoadedShader,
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
	ss.bindless_texture_count = bindless_texture_count

	if err := virtual.arena_init_growing(&ss.arena); err != nil {
		log.errorf("Failed to create shader system arena: %v", err)
		return false
	}
	ss.loaded = make(map[string]LoadedShader, virtual.arena_allocator(&ss.arena))

	watcher.init(&ss.fw, "shaders")
	// The layout check reads Slang's reflection, which the cache doesn't have, so those builds always compile.
	when !GPU_LAYOUT_CHECK do shader_cache_open(ss)

	return true
}

@(private = "file")
shader_cache_open :: proc(ss: ^ShaderSystem) {
	allocator := virtual.arena_allocator(&ss.arena)
	dir, ok := shadercache.user_dir(allocator)
	if !ok do return

	options := shader_options(ss)
	assert(len(options.search_paths) == 1, "the shader cache hashes one folder")
	settings := make([dynamic]string, context.temp_allocator)
	append(&settings, string(shaderc.build_tag()), shaderc.SOURCE)
	for macro in options.macros do append(&settings, macro.name, macro.value)
	shadercache.open(&ss.cache, dir, options.search_paths[0], settings[:], allocator)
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
	loaded, exists := ss.loaded[module_name]
	code := shader_code(ss, module_name, entry_names, is_reload = exists) or_return
	defer delete(code)
	desc := backend.ShaderDesc {
		code         = code,
		entry_points = entry_points,
	}

	if exists {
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

@(private = "file")
shader_code :: proc(
	ss: ^ShaderSystem,
	module_name: string,
	entry_names: []string,
	is_reload: bool,
) -> (
	code: []byte,
	ok: bool,
) {
	// The cache knows the files as they were at launch, so a reload always compiles.
	if !is_reload {
		if code, ok = shadercache.load(&ss.cache, module_name, entry_names); ok do return code, true
	}

	if ss.compiler.global_session == nil do shaderc.compiler_init(&ss.compiler) or_return
	cacheable: bool
	code, cacheable = shaderc.compile(&ss.compiler, module_name, entry_names, shader_options(ss)) or_return
	if cacheable && !is_reload do shadercache.store(&ss.cache, module_name, entry_names, code)
	return code, true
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
