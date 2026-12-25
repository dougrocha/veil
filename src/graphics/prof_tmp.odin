package graphics
import "core:fmt"
import "core:time"
ProfKind :: enum { flush, update, extract, gizmo, stats_text, engine_render, app_free_all, history_sync, casters_sync, frame_build, mem_sample, engine_free_all, script, casters_sort, transform_writes }
prof_on: bool
prof_sum: [ProfKind]f64
prof_max: [ProfKind]f64
prof_add :: proc(k: ProfKind, t: time.Tick) {
	if !prof_on do return
	ms := tick_ms(t)
	prof_sum[k] += ms
	prof_max[k] = max(prof_max[k], ms)
}
prof_report :: proc(n: int) {
	for v, k in prof_sum do fmt.eprintfln("  prof %v %.3f max %.3f", k, v / f64(n), prof_max[k])
}
