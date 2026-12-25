package shaderc

import "core:log"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"

import "../shadercache"
import sp "shared:odin-slang/slang"

when ODIN_OS == .Windows {
	foreign import libslang "shared:odin-slang/slang/lib/slang.lib"
} else when ODIN_OS == .Darwin {
	foreign import libslang "shared:odin-slang/slang/lib/libslang.dylib"
} else {
	foreign import libslang "shared:odin-slang/slang/lib/libslang.so"
}

@(default_calling_convention = "c")
foreign libslang {
	@(link_name = "spGetBuildTagString")
	build_tag :: proc() -> cstring ---
}

// Slang loads its optimiser from this file and doesn't report its version.
when ODIN_OS == .Darwin {
	GLSLANG :: "shared/odin-slang/slang/lib/libslang-glslang.dylib"
} else {
	GLSLANG :: "shared/odin-slang/slang/lib/libslang-glslang.so"
}

// This file sets the options that Slang compiles with, so a cache of its output must depend on it.
SOURCE :: #load("shaderc.odin", string)

Macro :: struct {
	name:  string,
	value: string,
}

Layout_Check :: #type proc(layout: ^sp.ProgramLayout, module_name: string) -> bool

Options :: struct {
	source_dir:   string,
	macros:       []Macro,
	layout_check: Layout_Check,
}

Compiler :: struct {
	global_session: ^sp.IGlobalSession,
}

compiler_init :: proc(c: ^Compiler) -> bool {
	if res := sp.createGlobalSession(sp.API_VERSION, &c.global_session); sp.FAILED(res) {
		log.errorf("Could not create Slang global session")
		return false
	}
	return true
}

compiler_destroy :: proc(c: ^Compiler) {
	if c.global_session != nil do c.global_session->release()
	c.global_session = nil
}

session_create :: proc(c: ^Compiler, options: Options) -> (^sp.ISession, bool) {
	compiler_option_entries := []sp.CompilerOptionEntry {
		{name = .VulkanUseEntryPointName, value = {kind = .Int, intValue0 = 1}},
		{name = .GLSLForceScalarLayout, value = {kind = .Int, intValue0 = 1}},
	}
	target_desc := sp.TargetDesc {
		structureSize            = size_of(sp.TargetDesc),
		format                   = .SPIRV,
		flags                    = {.GENERATE_SPIRV_DIRECTLY},
		profile                  = c.global_session->findProfile("spirv"),
		compilerOptionEntries    = &compiler_option_entries[0],
		compilerOptionEntryCount = u32(len(compiler_option_entries)),
	}

	search_path := strings.clone_to_cstring(options.source_dir, context.temp_allocator)
	macros := make([]sp.PreprocessorMacroDesc, len(options.macros), context.temp_allocator)
	for macro, i in options.macros {
		macros[i] = {
			name  = strings.clone_to_cstring(macro.name, context.temp_allocator),
			value = strings.clone_to_cstring(macro.value, context.temp_allocator),
		}
	}
	session_desc := sp.SessionDesc {
		structureSize           = size_of(sp.SessionDesc),
		targets                 = &target_desc,
		targetCount             = 1,
		defaultMatrixLayoutMode = .COLUMN_MAJOR,
		searchPaths             = &search_path,
		searchPathCount         = 1,
		preprocessorMacros      = raw_data(macros),
		preprocessorMacroCount  = len(macros),
	}

	session: ^sp.ISession = nil
	if res := c.global_session->createSession(session_desc, &session); sp.FAILED(res) {
		log.errorf("Could not create Slang session")
		return nil, false
	}
	return session, true
}

// `cacheable` means the same call gives the same code while the files that shadercache hashes in `source_dir` don't
// change, and that Slang had nothing to say, which a cached copy would hide.
compile :: proc(
	c: ^Compiler,
	module_name: string,
	entry_points: []string,
	options: Options,
	allocator := context.allocator,
) -> (
	code: []byte,
	cacheable: bool,
	ok: bool,
) {
	session := session_create(c, options) or_return
	defer session->release()

	log.debugf("Compiling shader module: %s", module_name)

	path := strings.concatenate({options.source_dir, "/", module_name, ".slang"}, context.temp_allocator)
	source, read_err := os.read_entire_file(path, context.temp_allocator)
	if read_err != nil {
		log.errorf("Could not read %s: %v", path, read_err)
		return nil, false, false
	}

	// Not loadModule: it takes a file of this name in the working folder before the one in `source_dir`.
	diagnostics: ^sp.IBlob = nil
	slang_module := session->loadModuleFromSourceString(
		strings.clone_to_cstring(module_name, context.temp_allocator),
		strings.clone_to_cstring(path, context.temp_allocator),
		strings.clone_to_cstring(string(source), context.temp_allocator),
		&diagnostics,
	)
	log_diagnostics(diagnostics, slang_module == nil)
	if slang_module == nil {
		log.errorf("Could not load Slang module: %s", module_name)
		return nil, false, false
	}
	silent := diagnostics == nil

	entry_handles := make([]^sp.IEntryPoint, len(entry_points), context.temp_allocator)
	defer for entry in entry_handles {
		if entry != nil do entry->release()
	}
	for name, i in entry_points {
		name_cstr := strings.clone_to_cstring(name, context.temp_allocator)
		if res := slang_module->findEntryPointByName(name_cstr, &entry_handles[i]); sp.FAILED(res) {
			log.errorf("Could not find Slang entry point: %s", name)
			return nil, false, false
		}
	}

	components := make([]^sp.IComponentType, 1 + len(entry_points), context.temp_allocator)
	components[0] = slang_module
	for entry, i in entry_handles do components[1 + i] = entry

	linked: ^sp.IComponentType = nil
	link_diagnostics: ^sp.IBlob = nil
	link_res := session->createCompositeComponentType(
		&components[0],
		len(components),
		&linked,
		&link_diagnostics,
	)
	log_diagnostics(link_diagnostics, sp.FAILED(link_res))
	if sp.FAILED(link_res) {
		log.errorf("Could not link Slang module: %s", module_name)
		return nil, false, false
	}
	defer linked->release()
	silent &&= link_diagnostics == nil

	if options.layout_check != nil {
		layout_diagnostics: ^sp.IBlob = nil
		program_layout := linked->getLayout(0, &layout_diagnostics)
		log_diagnostics(layout_diagnostics, program_layout == nil)
		if program_layout == nil || !options.layout_check(program_layout, module_name) {
			log.errorf("Shared GPU struct layout check failed: %s", module_name)
			return nil, false, false
		}
	}

	target_code: ^sp.IBlob = nil
	code_diagnostics: ^sp.IBlob = nil
	code_res := linked->getTargetCode(0, &target_code, &code_diagnostics)
	log_diagnostics(code_diagnostics, sp.FAILED(code_res))
	if sp.FAILED(code_res) {
		log.errorf("Could not get target code from Slang module: %s", module_name)
		return nil, false, false
	}
	defer target_code->release()
	silent &&= code_diagnostics == nil

	code = slice.clone(
		slice.bytes_from_ptr(target_code->getBufferPointer(), int(target_code->getBufferSize())),
		allocator,
	)
	// Without the slang-glslang library Slang skips its optimiser, and warns only for the first module.
	optimised := sp.SUCCEEDED(c.global_session->checkPassThroughSupport(.SPIRV_OPT))
	return code, silent && optimised && reads_only_hashed_files(slang_module, options.source_dir), true
}

// Slang gives full paths, so the folders are compared as files, not as text.
@(private = "file")
reads_only_hashed_files :: proc(module: ^sp.IModule, source_dir: string) -> bool {
	source, source_err := os.stat(source_dir, context.temp_allocator)
	if source_err != nil do return false
	for i in 0 ..< module->getDependencyFileCount() {
		path := string(module->getDependencyFilePath(i))
		if shadercache.is_editor_file(filepath.base(path)) do return false
		dir, err := os.stat(filepath.dir(path), context.temp_allocator)
		if err != nil || !os.same_file(dir, source) do return false
	}
	return true
}

@(private = "file")
log_diagnostics :: proc(diagnostics: ^sp.IBlob, failed: bool) {
	if diagnostics == nil do return
	defer diagnostics->release()
	message := cstring(diagnostics->getBufferPointer())
	if failed {
		log.errorf("Slang: %s", message)
	} else {
		log.warnf("Slang: %s", message)
	}
}
