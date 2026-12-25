package main

import "core:fmt"
import "core:log"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import win "core:sys/windows"

import sp "shared:odin-slang/slang"
import "veil:graphics"
import "veil:shaderc"

cpu_ms :: proc() -> f64 {
	c, e, k, u: win.FILETIME
	win.GetProcessTimes(win.GetCurrentProcess(), &c, &e, &k, &u)
	f :: proc(f: win.FILETIME) -> i64 {return i64(f.dwHighDateTime) << 32 | i64(f.dwLowDateTime)}
	return f64(f(k) + f(u)) / 1e4
}
Timer :: struct {
	t: time.Tick,
	c: f64,
}
start :: proc() -> Timer {return {time.tick_now(), cpu_ms()}}
report :: proc(name: string, t: Timer, extra := "") {
	fmt.printfln("%s %.1f %.1f %s", name, time.duration_milliseconds(time.tick_since(t.t)), cpu_ms() - t.c, extra)
}

Job :: struct {
	module:  string,
	entries: []string,
}
jobs: [dynamic]Job

compile_in :: proc(session: ^sp.ISession, job: Job) -> (size: int, load, code: f64) {
	t := time.tick_now()
	diag: ^sp.IBlob
	m := session->loadModule(strings.clone_to_cstring(job.module, context.temp_allocator), &diag)
	assert(m != nil)
	parts := make([]^sp.IComponentType, 1 + len(job.entries), context.temp_allocator)
	parts[0] = m
	for name, i in job.entries {
		ep: ^sp.IEntryPoint
		assert(!sp.FAILED(m->findEntryPointByName(strings.clone_to_cstring(name, context.temp_allocator), &ep)))
		parts[1 + i] = ep
	}
	linked: ^sp.IComponentType
	assert(!sp.FAILED(session->createCompositeComponentType(&parts[0], len(parts), &linked, &diag)))
	load = time.duration_milliseconds(time.tick_since(t))
	t = time.tick_now()
	blob: ^sp.IBlob
	assert(!sp.FAILED(linked->getTargetCode(0, &blob, &diag)))
	return int(blob->getBufferSize()), load, time.duration_milliseconds(time.tick_since(t))
}

main :: proc() {
	context.logger = log.create_console_logger(.Error)
	for module, entries in graphics.pipeline_shaders() {
		names := make([]string, len(entries))
		for e, i in entries do names[i] = strings.clone(e.name)
		append(&jobs, Job{strings.clone(module), names})
	}
	system := graphics.ShaderSystem{bindless_texture_count = 1023}
	options := graphics.shader_options(&system)

	t := start()
	c: shaderc.Compiler
	assert(shaderc.compiler_init(&c))
	report("global_session", t)

	for round in 0 ..< 3 {
		for opt in 0 ..< 2 {
			shaderc.skip_opt = opt == 1
			size: int
			load, code: f64
			t = start()
			for j in jobs {
				s, _ := shaderc.session_create(&c, options)
				n, l, k := compile_in(s, j)
				size += n;load += l;code += k
				s->release()
			}
			report(fmt.tprintf("fresh_sessions_%s", "noopt" if opt == 1 else "opt"), t, fmt.tprintf("load %.1f code %.1f bytes %d", load, code, size))
			size, load, code = 0, 0, 0
			t = start()
			s, _ := shaderc.session_create(&c, options)
			for j in jobs {
				n, l, k := compile_in(s, j)
				size += n;load += l;code += k
			}
			s->release()
			report(fmt.tprintf("shared_session_%s", "noopt" if opt == 1 else "opt"), t, fmt.tprintf("load %.1f code %.1f bytes %d", load, code, size))
		}
	}
	shaderc.skip_opt = false
	for n in ([]int{2, 4, 8}) {
		t = start()
		next: int
		ths: [8]^thread.Thread
		Shared :: struct {
			next: ^int,
		}
		sh := Shared{&next}
		for i in 0 ..< n {
			ths[i] = thread.create_and_start_with_poly_data(&sh, proc(sh: ^Shared) {
				system := graphics.ShaderSystem{bindless_texture_count = 1023}
				opts := graphics.shader_options(&system)
				c: shaderc.Compiler
				assert(shaderc.compiler_init(&c))
				s, _ := shaderc.session_create(&c, opts)
				for {
					i := sync.atomic_add(sh.next, 1)
					if i >= len(jobs) do break
					compile_in(s, jobs[i])
				}
			}, context)
		}
		for i in 0 ..< n do thread.join(ths[i])
		report(fmt.tprintf("threads_%d_incl_global_session", n), t)
	}
}
