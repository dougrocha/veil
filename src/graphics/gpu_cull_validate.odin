package graphics

import "core:fmt"
import "core:log"

GpuCullReport :: struct {
	batches, candidates, kept: int,
	false_negatives, extras:   int,
	structural:                int,
	issues:                    []string,
	mismatches:                []string,
	false_negative_runs:       []int,
}

// Compares main's GPU cull output (commands and the compacted ids they index) with the CPU filter.
// candidate_runs is the unculled draw list the GPU tested; cpu_runs is the CPU-culled one. The expected
// batch layout is rebuilt here, not taken from gpu_cull_batch_count, so the check does not reuse the code
// it checks. An empty run still expects one batch. Each batch's output starts at its own first_candidate,
// and the batches concatenate in candidate order. Pure: the report uses allocator.
gpu_cull_compare :: proc(
	candidate_runs, cpu_runs: []DrawRun,
	commands: []DrawIndexedIndirectCommand,
	ids: []u32,
	allocator := context.temp_allocator,
) -> (
	report: GpuCullReport,
) {
	issues := make([dynamic]string, allocator)
	mismatches := make([dynamic]string, allocator)
	fn_runs := make([dynamic]int, allocator)
	command_index, candidate_offset := 0, 0
	for gpu_run, run_index in candidate_runs {
		cpu_ids: []u32
		for cpu_run in cpu_runs {
			if cpu_run.mesh == gpu_run.mesh {
				cpu_ids = make([]u32, len(cpu_run.ids), allocator)
				for id, i in cpu_run.ids do cpu_ids[i] = instance_id_pack(id, cpu_run.mesh.material)
				break
			}
		}
		run_ids := len(gpu_run.ids)
		mesh := gpu_run.mesh
		gpu_ids := make([dynamic]u32, allocator)
		for first := 0; first < run_ids || first == 0; first += GPU_CULL_BATCH_CANDIDATES {
			expected_count := max(0, min(GPU_CULL_BATCH_CANDIDATES, run_ids - first))
			expected_first := candidate_offset + first
			if command_index >= len(commands) {
				report.structural += 1
				append(
					&issues,
					fmt.aprintf(
						"run %d: no GPU command for candidate %d",
						run_index,
						expected_first,
						allocator = allocator,
					),
				)
				continue
			}
			command := commands[command_index]
			command_index += 1
			if command.first_instance != u32(expected_first) ||
			   command.instance_count > u32(expected_count) ||
			   command.index_count != mesh.index_count ||
			   command.first_index != mesh.first_index ||
			   command.vertex_offset != i32(mesh.first_vertex) {
				report.structural += 1
				append(
					&issues,
					fmt.aprintf(
						"run %d: command %d does not match expected batch at candidate %d",
						run_index,
						command_index - 1,
						expected_first,
						allocator = allocator,
					),
				)
				continue
			}
			if int(command.first_instance) + int(command.instance_count) > len(ids) {
				report.structural += 1
				append(
					&issues,
					fmt.aprintf(
						"run %d: batch at candidate %d overruns the readback",
						run_index,
						expected_first,
						allocator = allocator,
					),
				)
				continue
			}
			append_elems(&gpu_ids, ..ids[command.first_instance:][:command.instance_count])
		}
		candidate_offset += run_ids
		run_fn, matched := 0, 0
		p := 0
		for cpu_id in cpu_ids {
			q := p
			for q < len(gpu_ids) && gpu_ids[q] != cpu_id do q += 1
			if q == len(gpu_ids) {
				run_fn += 1
			} else {
				p = q + 1
				matched += 1
			}
		}
		run_extras := len(gpu_ids) - matched
		report.false_negatives += run_fn
		report.extras += run_extras
		report.kept += len(gpu_ids)
		if run_fn != 0 || run_extras != 0 {
			append(
				&mismatches,
				fmt.aprintf(
					"run %d: mismatches=%d false negatives=%d extras=%d",
					run_index,
					run_fn + run_extras,
					run_fn,
					run_extras,
					allocator = allocator,
				),
			)
			if run_fn != 0 do append(&fn_runs, run_index)
		}
	}
	if command_index != len(commands) {
		report.structural += 1
		append(
			&issues,
			fmt.aprintf("recorded %d batches, validated %d", len(commands), command_index, allocator = allocator),
		)
	}
	if candidate_offset != len(ids) {
		report.structural += 1
		append(
			&issues,
			fmt.aprintf("recorded %d candidates, expected %d", len(ids), candidate_offset, allocator = allocator),
		)
	}
	report.batches = len(commands)
	report.candidates = len(ids)
	report.issues = issues[:]
	report.mismatches = mismatches[:]
	report.false_negative_runs = fn_runs[:]
	return
}

gpu_cull_report_log :: proc(report: GpuCullReport) {
	for issue in report.issues do log.errorf("GPU culling validation %s", issue)
	for line in report.mismatches do log.infof("GPU culling validation %s", line)
	for run in report.false_negative_runs do log.errorf("GPU culling validation found false negatives in run %d", run)
	log.infof(
		"GPU culling validation: batches=%d candidates=%d kept=%d culled=%d mismatches=%d false_negatives=%d extras=%d structural=%d (extras are conservative mesh-AABB visibility beyond CPU model bounds)",
		report.batches,
		report.candidates,
		report.kept,
		report.candidates - report.kept,
		report.false_negatives + report.extras,
		report.false_negatives,
		report.extras,
		report.structural,
	)
}

gpu_visible_sum :: proc(commands: []DrawIndexedIndirectCommand) -> GpuVisible {
	visible := GpuVisible {
		valid = true,
	}
	for command in commands {
		visible.instances += u64(command.instance_count)
		visible.triangles += u64(command.index_count / 3) * u64(command.instance_count)
	}
	return visible
}
