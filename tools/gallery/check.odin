#+build windows
package gallery

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"

MAX_WORKERS :: 8

TOUR :: `
theme dark
wait
shot dark
scale 1.5
wait
shot dark-150
scale 2
wait
shot dark-200
theme light
wait
shot light-200
scale 1.5
wait
shot light-150
scale 1
wait
shot light
`

Job :: struct {
	name:   string,
	flag:   string,
	target: string,
}

Check :: struct {
	exe:    string,
	args:   Run_Args,
	jobs:   [dynamic]Job,
	next:   int,
	failed: int,
	print:  sync.Mutex,
}

tour_name :: proc(page: string) -> string {
	return strings.concatenate({"page-", harness_slug(page)})
}

tour_script :: proc(page: string) -> string {
	return fmt.aprintf("page %q%s", page, TOUR)
}

check_scripts :: proc(args: Run_Args) -> int {
	c := Check {
		args = args,
	}
	exe, exe_err := os.get_executable_path(context.allocator)
	scripts, glob_err := filepath.glob(SCRIPT_DIR + "/*.kscript", context.allocator)
	if exe_err != nil || glob_err != nil {
		fmt.printfln("FAIL  could not list the scripts in %s", SCRIPT_DIR)
		return 2
	}
	c.exe = exe
	slice.sort(scripts)
	for page in pages[:page_count] do add_job(&c, {tour_name(page.name), "--tour", page.name})
	for script in scripts do add_job(&c, {filepath.stem(script), "--harness", script})
	if len(c.jobs) == 0 || (len(args.names) > 0 && len(c.jobs) != len(args.names)) {
		fmt.printfln("FAIL  expected scripts or tours named %v, found %d", args.names[:], len(c.jobs))
		return 2
	}

	workers: [MAX_WORKERS]^thread.Thread
	for &worker in workers[:min(MAX_WORKERS, len(c.jobs))] {
		worker = thread.create_and_start_with_poly_data(&c, check_worker)
	}
	for worker in workers do if worker != nil do thread.destroy(worker)
	fmt.printfln("%d of %d runs passed", len(c.jobs) - c.failed, len(c.jobs))
	return 0 if c.failed == 0 else 1
}

@(private = "file")
add_job :: proc(c: ^Check, job: Job) {
	if len(c.args.names) == 0 || slice.contains(c.args.names[:], job.name) do append(&c.jobs, job)
}

@(private = "file")
check_worker :: proc(c: ^Check) {
	for {
		index := sync.atomic_add(&c.next, 1)
		if index >= len(c.jobs) do return
		job := c.jobs[index]
		command := make([dynamic]string)
		append(&command, c.exe, job.flag, job.target)
		if c.args.windowed do append(&command, "--windowed")
		state, stdout, stderr, err := os.process_exec({command = command[:]}, context.allocator)
		sync.lock(&c.print)
		defer sync.unlock(&c.print)
		fmt.print(string(stdout))
		fmt.eprint(string(stderr))
		if err == nil && state.exit_code == 0 do continue
		c.failed += 1
		if err != nil || state.exit_code != 1 {
			fmt.printfln("FAIL  %s: exit code %d, %v", job.name, state.exit_code, err)
		}
	}
}
