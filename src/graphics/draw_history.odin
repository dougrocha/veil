package graphics

import "base:intrinsics"
import "core:math/linalg"
import "core:mem"

import "backend"

DrawHistory :: struct {
	records: []DrawRecord,
	high:    int,
	changes: [dynamic]DrawChange,
	dirty:   [backend.MAX_FRAMES_IN_FLIGHT][MAX_DRAWS / 64]u64,
}

DrawRecord :: struct {
	model:        ModelHandle,
	bounds:       BoundingSphere,
	world:        Mat4x4,
	casts_shadow: bool,
}

DrawState :: struct {
	bounds:       BoundingSphere,
	casts_shadow: bool,
}

DrawChangeKind :: enum {
	Spawn,
	Update,
	Replace,
	Despawn,
}

DrawChange :: struct {
	kind: DrawChangeKind,
	id:   u32,
	old:  DrawState,
	new:  DrawState,
}

draw_history_create :: proc(history: ^DrawHistory) {
	history.records = make([]DrawRecord, MAX_DRAWS)
}

draw_history_destroy :: proc(history: ^DrawHistory) {
	delete(history.records)
	delete(history.changes)
}

draw_history_live :: proc(history: ^DrawHistory) -> []DrawRecord {
	return history.records[:history.high]
}

// Takes over the draws whose ids are in changed, and records what is new about each.
draw_history_sync :: proc(history: ^DrawHistory, models: ^Pool(Model), draws: []Draw, changed: []u32) {
	for id in changed {
		draw := draws[id]
		prev := &history.records[id]
		if draw.model == INVALID_MODEL {
			if prev.model != INVALID_MODEL do draw_change(history, .Despawn, id, prev^, {})
			prev^ = {}
			continue
		}
		if prev.model == draw.model && prev.world == draw.world && prev.casts_shadow == draw.casts_shadow do continue
		next := DrawRecord {
			model        = draw.model,
			bounds       = prev.bounds,
			world        = draw.world,
			casts_shadow = draw.casts_shadow,
		}
		if prev.model != draw.model do next.bounds = pool_get(models, draw.model).bounds
		kind: DrawChangeKind
		switch {
		case prev.model == INVALID_MODEL:
			kind = .Spawn
		case prev.model != draw.model:
			kind = .Replace
		case:
			kind = .Update
		}
		draw_change(history, kind, id, prev^, next)
		prev^ = next
		history.high = max(history.high, int(id) + 1)
	}
	when ODIN_DEBUG do assert(draw_history_matches(history, draws), "a draw changed and its id is not in FramePacket.changed")
}

// Compares every draw: false when draw_history_sync was not told about one that changed.
draw_history_matches :: proc(history: ^DrawHistory, draws: []Draw) -> bool {
	for &record, id in history.records[:max(history.high, len(draws))] {
		draw := draws[id] if id < len(draws) else {}
		if record.model != draw.model || record.casts_shadow != draw.casts_shadow do return false
		// Bytes as well, because a NaN never equals itself.
		if record.world != draw.world && mem.compare_ptrs(&record.world, &draw.world, size_of(Mat4x4)) != 0 do return false
	}
	return true
}

@(private = "file")
draw_change :: proc(history: ^DrawHistory, kind: DrawChangeKind, id: u32, old, new: DrawRecord) {
	change := DrawChange {
		kind = kind,
		id   = id,
	}
	if kind != .Spawn do change.old = {draw_world_sphere(old), old.casts_shadow}
	if kind != .Despawn do change.new = {draw_world_sphere(new), new.casts_shadow}
	append(&history.changes, change)
	for &slot in history.dirty do slot[id / 64] |= 1 << (id % 64)
}

draw_world_sphere :: proc(record: DrawRecord) -> BoundingSphere {
	return sphere_to_global(record.bounds, record.world)
}

TransformWrite :: struct {
	id:    u32,
	value: GpuTransform,
}

transform_writes :: proc(history: ^DrawHistory, slot: int) -> []TransformWrite {
	writes := make([dynamic]TransformWrite, context.temp_allocator)
	for word, word_i in history.dirty[slot] {
		remaining := word
		for remaining != 0 {
			bit := int(intrinsics.count_trailing_zeros(remaining))
			remaining &= remaining - 1
			id := word_i * 64 + bit
			record := history.records[id]
			if record.model == INVALID_MODEL do continue
			normal3 := linalg.transpose(linalg.inverse(linalg.matrix3_from_matrix4(record.world)))
			append(
				&writes,
				TransformWrite {
					id = u32(id),
					value = {model = record.world, normal_matrix = linalg.matrix4_from_matrix3(normal3)},
				},
			)
		}
	}
	return writes[:]
}

draw_history_commit :: proc(history: ^DrawHistory, slot: int) {
	history.dirty[slot] = {}
	clear(&history.changes)
}
