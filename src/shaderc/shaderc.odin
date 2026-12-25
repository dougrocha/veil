package shaderc

import "core:log"
import "core:slice"
import "core:strings"

import sp "shared:odin-slang/slang"

Macro :: struct {
	name:  string,
	value: string,
}

Layout_Check :: #type proc(layout: ^sp.ProgramLayout, module_name: string) -> bool

Options :: struct {
	search_paths: []string,
	macros:       []Macro,
	layout_check: Layout_Check,
}

skip_opt: bool // PROTOTYPE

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
		{name = .Optimization, value = {kind = .Int, intValue0 = i32(sp.OptimizationLevel.NONE) if skip_opt else i32(sp.OptimizationLevel.DEFAULT)}},
	}
	target_desc := sp.TargetDesc {
		structureSize            = size_of(sp.TargetDesc),
		format                   = .SPIRV,
		flags                    = {.GENERATE_SPIRV_DIRECTLY},
		profile                  = c.global_session->findProfile("spirv"),
		compilerOptionEntries    = &compiler_option_entries[0],
		compilerOptionEntryCount = u32(len(compiler_option_entries)),
	}

	search_paths := make([]cstring, len(options.search_paths), context.temp_allocator)
	for path, i in options.search_paths {
		search_paths[i] = strings.clone_to_cstring(path, context.temp_allocator)
	}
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
		searchPaths             = raw_data(search_paths),
		searchPathCount         = len(search_paths),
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

compile :: proc(
	c: ^Compiler,
	module_name: string,
	entry_points: []string,
	options: Options,
	allocator := context.allocator,
) -> (
	code: []byte,
	ok: bool,
) {
	session := session_create(c, options) or_return
	defer session->release()

	log.debugf("Compiling shader module: %s", module_name)

	diagnostics: ^sp.IBlob = nil
	slang_module := session->loadModule(strings.clone_to_cstring(module_name, context.temp_allocator), &diagnostics)
	log_diagnostics(diagnostics, slang_module == nil)
	if slang_module == nil {
		log.errorf("Could not load Slang module: %s", module_name)
		return nil, false
	}

	entry_handles := make([]^sp.IEntryPoint, len(entry_points), context.temp_allocator)
	defer for entry in entry_handles {
		if entry != nil do entry->release()
	}
	for name, i in entry_points {
		name_cstr := strings.clone_to_cstring(name, context.temp_allocator)
		if res := slang_module->findEntryPointByName(name_cstr, &entry_handles[i]); sp.FAILED(res) {
			log.errorf("Could not find Slang entry point: %s", name)
			return nil, false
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
		return nil, false
	}
	defer linked->release()

	if options.layout_check != nil {
		layout_diagnostics: ^sp.IBlob = nil
		program_layout := linked->getLayout(0, &layout_diagnostics)
		log_diagnostics(layout_diagnostics, program_layout == nil)
		if program_layout == nil || !options.layout_check(program_layout, module_name) {
			log.errorf("Shared GPU struct layout check failed: %s", module_name)
			return nil, false
		}
	}

	target_code: ^sp.IBlob = nil
	code_diagnostics: ^sp.IBlob = nil
	code_res := linked->getTargetCode(0, &target_code, &code_diagnostics)
	log_diagnostics(code_diagnostics, sp.FAILED(code_res))
	if sp.FAILED(code_res) {
		log.errorf("Could not get target code from Slang module: %s", module_name)
		return nil, false
	}
	defer target_code->release()

	code = slice.clone(
		slice.bytes_from_ptr(target_code->getBufferPointer(), int(target_code->getBufferSize())),
		allocator,
	)
	return code, true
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
