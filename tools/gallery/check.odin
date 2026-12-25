#+build windows
package gallery

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:unicode"

import "veil:uitest"

MAX_WORKERS :: 12

Named_Scenario :: struct {
	name: string,
	run:  uitest.Scenario,
}

SCENARIOS := [?]Named_Scenario{{"core", scenario_core}, {"host", scenario_host}, {"shell", scenario_shell}}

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
	words := strings.fields_proc(strings.to_lower(page), proc(r: rune) -> bool {
		return !unicode.is_letter(r) && !unicode.is_digit(r)
	})
	return strings.concatenate({"page-", strings.join(words, "-")})
}

check_runs :: proc(args: Run_Args) -> int {
	c := Check {
		args = args,
	}
	exe, exe_err := os.get_executable_path(context.allocator)
	if exe_err != nil {
		fmt.printfln("FAIL  could not find this executable: %v", exe_err)
		return 2
	}
	c.exe = exe
	for page in pages[:page_count] do add_job(&c, {tour_name(page.name), "--tour", page.name})
	for s in SCENARIOS do add_job(&c, {s.name, "--harness", s.name})
	if len(c.jobs) == 0 || (len(args.names) > 0 && len(c.jobs) != len(args.names)) {
		fmt.printfln("FAIL  expected scenarios or tours named %v, found %d", args.names[:], len(c.jobs))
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
