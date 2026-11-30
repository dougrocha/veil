package graphics

import "base:intrinsics"
import "core:log"
import "core:math/linalg"

import "backend"

DrawHistory :: struct {
	records: []DrawRecord,
	high:    int,
	seen:    []u64,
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
	history.seen = make([]u64, MAX_DRAWS / 64)
}

draw_history_destroy :: proc(history: ^DrawHistory) {
	delete(history.records)
	delete(history.seen)
	delete(history.changes)
}

draw_history_live :: proc(history: ^DrawHistory) -> []DrawRecord {
	return history.records[:history.high]
}

draw_history_sync :: proc(history: ^DrawHistory, models: ^Pool(Model), draws: []Draw) {
	for &word in history.seen do word = 0
	for draw in draws {
		if draw.id >= MAX_DRAWS || draw.model == INVALID_MODEL {
			log.errorf("draw %d: id out of range or no model; skipped", draw.id)
			continue
		}
		word, bit := draw.id / 64, draw.id % 64
		assert(history.seen[word] & (1 << bit) == 0, "draw id appears twice in one packet")
		history.seen[word] |= 1 << bit

		prev := &history.records[draw.id]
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
		draw_change(history, kind, draw.id, prev^, next)
		prev^ = next
		history.high = max(history.high, int(draw.id) + 1)
	}
	for &prev, id in draw_history_live(history) {
		if prev.model == INVALID_MODEL || history.seen[id / 64] & (1 << (uint(id) % 64)) != 0 do continue
		draw_change(history, .Despawn, u32(id), prev, {})
		prev = {}
	}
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
