package main

import "core:bytes"
import "core:fmt"
import "core:log"
import "core:os"

import "veil:graphics"
import "veil:shaderc"

Bake :: struct {
	module:       string,
	entry_points: []string,
	output:       string,
}

BAKES := []Bake {
	{
		module = "draw2d",
		entry_points = []string{"vertex_main", "fragment_main", "fragment_dual"},
		output = "src/draw/draw2d.spv",
	},
}

SPIRV_MAGIC :: 0x07230203

fail :: proc(message: string, args: ..any) -> ! {
	fmt.eprintfln(message, ..args)
	os.exit(1)
}

// The app compiles these when it starts and nothing bakes them, so a check only compiles them.
compile_runtime_shaders :: proc(compiler: ^shaderc.Compiler) {
	// The app takes the count from the device. Any count compiles the same code.
	system := graphics.ShaderSystem{bindless_texture_count = 1}
	options := graphics.shader_options(&system)
	for module, entries in graphics.pipeline_shaders() {
		names := make([]string, len(entries), context.temp_allocator)
		for entry, i in entries do names[i] = entry.name
		_, cacheable, ok := shaderc.compile(compiler, module, names, options, context.temp_allocator)
		if !ok do fail("could not compile %s", module)
		if !cacheable do fail("%s can't be cached: Slang gave a message, or it reads a file outside shaders/", module)
	}
}

is_spirv :: proc(code: []byte) -> bool {
	if len(code) < 4 || len(code) % 4 != 0 do return false
	return (cast(^u32le)raw_data(code))^ == SPIRV_MAGIC
}

main :: proc() {
	context.logger = log.create_console_logger(.Warning)
	check := len(os.args) == 2 && os.args[1] == "--check"
	if len(os.args) > 1 && !check do fail("usage: shader_bake [--check]")

	compiler: shaderc.Compiler
	if !shaderc.compiler_init(&compiler) do fail("could not start Slang")
	defer shaderc.compiler_destroy(&compiler)

	if check do compile_runtime_shaders(&compiler)

	stale := false
	for bake in BAKES {
		code, _, ok := shaderc.compile(&compiler, bake.module, bake.entry_points, {source_dir = "shaders"})
		if !ok do fail("could not compile %s", bake.module)
		if !is_spirv(code) do fail("%s did not compile to SPIR-V", bake.module)
		// The files are baked on Linux. Slang writes different, still valid, SPIR-V elsewhere, so only Linux compares it.
		if check && ODIN_OS != .Linux do continue
		old, read_err := os.read_entire_file(bake.output, context.allocator)
		current := read_err == nil && bytes.equal(old, code)
		if current do continue
		if check {
			fmt.eprintfln("%s is stale", bake.output)
			stale = true
			continue
		}
		if err := os.write_entire_file(bake.output, code); err != nil do fail("could not write %s", bake.output)
		fmt.printfln("wrote %s (%d bytes)", bake.output, len(code))
	}
	if stale do fail("run `just shaders`")
}
