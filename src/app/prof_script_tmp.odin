package main
import "core:os"
import gfx "veil:graphics"
import "veil:handles"
prof_frame: int
prof_mode: string
// VEIL_X: few = 32 of the entities move, all = every entity moves, select = one selected,
// churn = destroy and respawn 1024 a frame
prof_script :: proc(w: ^World) {
	if prof_frame == 0 do prof_mode = os.get_env("VEIL_X", context.allocator)
	prof_frame += 1
	hw := int(w.entities.high_water)
	switch prof_mode {
	case "few", "all":
		step := 1 if prof_mode == "all" else 1024
		d := f32(0.01) if prof_frame % 2 == 0 else f32(-0.01)
		for i := 1; i < hw; i += step {
			if !handles.pool_is_alive(&w.entities, handles.Index(i)) do continue
			w.entities.values[i].local_transform.translation.x += d
			entity_mark_moved(w, {handles.Index(i), w.entities.generations[i]})
		}
	case "select":
		if prof_frame == 1 do w.selected = {1, w.entities.generations[1]}
	case "churn":
		for i := 1; i < hw; i += 32 {
			h := EntityHandle{handles.Index(i), w.entities.generations[i]}
			if !entity_alive(w, h) || h == w.active_camera do continue
			e := entity_get(w, h)
			m, t := e.model, e.local_transform
			entity_queue_destroy(w, h)
			world_flush(w)
			entity_spawn_model(w, m, t)
		}
	}
}
