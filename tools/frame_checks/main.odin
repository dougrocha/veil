package main

import "core:fmt"
import "core:math/linalg"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import gfx "veil:graphics"
import "veil:graphics/backend"
import "veil:handles"
import "shared:basisu"

main :: proc() {
	check_shared_layout()
	check_local_shadow_kinds()
	check_shadow_near_limit()
	check_id_overflow()
	check_cull_batches()
	check_cull_pass()
	check_dirty_commit()
	check_overlay_views()
	check_overlay_budgets()
	check_overlay_ui_order()
	check_packet_settings()
	check_shadow_overflow_commit()
	check_post_levels()
	check_pass_uses()
	check_main_pass_choice()
	check_overlay_counters()
	check_pool_nil()
	check_history_sync()
	check_shadow_casters_sync()
	check_pick_ray()
	check_runs_front_to_back()
	check_opaque_runs_sync()
	check_cascade_cache()
	check_shadow_atlas_growth()
	check_gpu_cull_compare()
	check_image_decode()
	check_image_compress()
	check_compressed_image_cache()
	check_compressed_image_freed_by_another_allocator()
	check_image_cancel()
	check_texture_stand_ins()
	check_buffer_growth()
	fmt.println(
		"PASS: shared layout, ID overflow, GPU batches/fallback, cull pass ranges, dirty-slot commit, overlay clipping/budgets, packet settings/resize, shadow overflow commit, post levels, pass uses, main pass CPU/GPU choice, overlay counters, pool nil slot, history sync, shadow casters sync, pick ray, GPU cull compare, front-to-back runs, opaque runs sync, cascade cache, image decode, image compress, compressed image cache, compressed image allocator, image cancel, texture stand-ins, shadow atlas growth, buffer growth",
	)
}

Built :: struct {
	passes:   []gfx.Pass,
	uploads:  gfx.FrameUploads,
	plan:     gfx.ShadowPlan,
	counters: gfx.FrameCounters,
}

build_frame :: proc(input: gfx.FrameInput) -> Built {
	b: Built
	b.passes, b.uploads, b.plan = gfx.frame_build(input)
	b.counters = gfx.passes_counters(b.passes, &b.plan, &b.uploads.layout)
	return b
}

find_shadow :: proc(passes: []gfx.Pass, atlas: gfx.ShadowAtlasKind) -> (gfx.ShadowPass, bool) {
	for pass in passes {
		if p, ok := pass.(gfx.ShadowPass); ok && p.atlas == atlas do return p, true
	}
	return {}, false
}

pass_order :: proc(passes: []gfx.Pass) -> string {
	names := make([dynamic]string, context.temp_allocator)
	for pass in passes {
		switch p in pass {
		case gfx.ParticlesPass:
			append(&names, "particles")
		case gfx.CullPass:
			append(&names, "cull")
		case gfx.ShadowPass:
			append(&names, "shadow:2d" if p.atlas == .Atlas_2D else "shadow:cube")
		case gfx.ClustersPass:
			append(&names, "clusters")
		case gfx.MainPass:
			append(&names, "main")
		case gfx.BloomPass:
			append(&names, "bloom")
		case gfx.TonemapPass:
			append(&names, "tonemap")
		case gfx.OverlayPass:
			append(&names, "overlay")
		}
	}
	return strings.join(names[:], " ", context.temp_allocator)
}

check_shared_layout :: proc() {
	a := gfx.Mesh {
		index_count = 6,
		first_index = 10,
		first_vertex = 2,
		material = {index = 7},
	}
	b := gfx.Mesh {
		index_count = 9,
		first_index = 20,
		first_vertex = 4,
		material = {index = 9},
	}
	layout := gfx.layout_builder_make({instance_ids = 8, indirect_commands = 1})
	shadow, dropped := gfx.layout_push_runs(&layout, {{mesh = &a, kind = .Shadow_Directional, ids = {2, 3}}}, true)
	assert(!dropped)
	assert(shadow.counters == gfx.DrawCounters{draw_calls = 1, indirect_calls = 1, triangles = 4})
	assert(len(shadow.groups) == 1 && shadow.groups[0].kind == .Shadow_Local)
	assert(shadow.groups[0].indirect == gfx.IndirectSpan{0, 1})
	main, _ := gfx.layout_push_runs(&layout, {{mesh = &b, kind = .Mesh, ids = {4}}}, false)
	assert(main.counters == gfx.DrawCounters{draw_calls = 1, triangles = 3})
	assert(main.groups[0].indirect.count == 0 && len(main.groups[0].direct) == 1)
	assert(
		main.groups[0].direct[0] ==
		gfx.DirectDraw{index_count = 9, first_index = 20, vertex_offset = 4, instances = {2, 1}, triangles = 3},
	)
	transparent, ok := gfx.layout_push_single(&layout, {mesh = &b, id = 5}).(gfx.DirectDraw)
	assert(ok && transparent.instances == gfx.InstanceSpan{3, 1})
	result := gfx.layout_finish(&layout)
	assert(len(result.instance_ids) == 4 && len(result.indirect) == 1 && result.dropped_runs == 0)
	expected := [4]u32{32775, 49159, 65545, 81929}
	for value, i in result.instance_ids do assert(value == expected[i], "shadow/main/transparent packing order")
	assert(result.indirect[0] == gfx.DrawIndexedIndirectCommand{6, 2, 10, 2, 0})
}

check_local_shadow_kinds :: proc() {
	mesh := gfx.Mesh {
		index_count = 6,
	}
	runs := []gfx.DrawRun {
		{mesh = &mesh, kind = .Shadow_Directional, ids = {0}},
		{mesh = &mesh, kind = .Shadow_Directional_Masked, ids = {1}},
	}
	layout := gfx.layout_builder_make({instance_ids = 8, indirect_commands = 8})
	cpu, _ := gfx.layout_push_runs(&layout, runs, true)
	assert(len(cpu.groups) == 2)
	assert(cpu.groups[0].kind == .Shadow_Local && cpu.groups[1].kind == .Shadow_Local_Masked)
	cull := gfx.cull_builder_make({instance_ids = 8, indirect_commands = 8})
	gpu := gfx.cull_push_runs(&cull, runs, gfx.cull_push_view(&cull, {}, false), true, nil)
	assert(len(gpu.groups) == 2)
	assert(gpu.groups[0].kind == .Shadow_Local && gpu.groups[1].kind == .Shadow_Local_Masked)
}

check_shadow_near_limit :: proc() {
	depth_at :: proc(view_proj: gfx.Mat4x4, pos: gfx.Vec3) -> f32 {
		clip := view_proj * gfx.Vec4{pos.x, pos.y, pos.z, 1}
		return clip.z / clip.w
	}
	RANGE :: f32(10)
	assert(gfx.shadow_near_limited(0.1, RANGE) == 0.1)
	assert(gfx.shadow_near_limited(0.1, 0) == 0.1)
	for near in ([?]f32{0, 1e-6, 0.1, RANGE, RANGE * 2}) {
		limited := gfx.shadow_near_limited(near, RANGE)
		assert(limited > 0 && limited < RANGE)
		point := gfx.PointLight {
			range       = RANGE,
			shadow_near = near,
		}
		spot := gfx.SpotLight {
			direction    = {1, 0, 0},
			range        = RANGE,
			shadow_near  = near,
			outer_cutoff = 0.7,
		}
		point_view_proj := gfx.compute_point_light_view_proj(point)[0]
		spot_view_proj := gfx.compute_spot_light_view_proj(spot)
		proj := gfx.point_shadow_proj(point)
		last := f32(-1)
		for step in 0 ..= 4 {
			distance := limited + (RANGE - limited) * f32(step) / 4
			depth := depth_at(point_view_proj, {distance, 0, 0})
			assert(depth > last && depth > -1e-4 && depth < 1 + 1e-4)
			assert(abs(depth - (proj.x + proj.y / distance)) < 1e-4)
			assert(abs(depth - depth_at(spot_view_proj, {distance, 0, 0})) < 1e-4)
			last = depth
		}
	}
}

check_id_overflow :: proc() {
	mesh := gfx.Mesh {
		index_count = 6,
		material = {index = 3},
	}
	layout := gfx.layout_builder_make({instance_ids = 3, indirect_commands = 8})
	draws, dropped := gfx.layout_push_runs(
		&layout,
		{
			{mesh = &mesh, kind = .Mesh, ids = {1, 2}},
			{mesh = &mesh, kind = .Mesh, ids = {3, 4}},
			{mesh = &mesh, kind = .Mesh, ids = {5}},
		},
		false,
	)
	assert(dropped && draws.counters.draw_calls == 1)
	result := gfx.layout_finish(&layout)
	assert(result.dropped_runs == 2 && len(result.instance_ids) == 2 && len(result.indirect) == 1)
	assert(result.instance_ids[0] == 16387 && result.instance_ids[1] == 32771)
	single, ok := gfx.layout_push_single(&layout, {mesh = &mesh, id = 6}).(gfx.DirectDraw)
	assert(ok && single.instances == gfx.InstanceSpan{2, 1})
	assert(gfx.layout_push_single(&layout, {mesh = &mesh, id = 7}) == nil)
}

check_opaque_runs_sync :: proc() {
	models := gfx.pool_init(3, gfx.Model)
	materials := gfx.pool_init(4, gfx.Material)
	defer gfx.pool_destroy(&models)
	defer gfx.pool_destroy(&materials)
	solid := gfx.pool_alloc(&materials, gfx.Material{})
	masked := gfx.pool_alloc(&materials, gfx.Material{alpha_mode = .Mask})
	two_sided := gfx.pool_alloc(&materials, gfx.Material{double_sided = true})
	blended := gfx.pool_alloc(&materials, gfx.Material{alpha_mode = .Blend})

	mesh_materials := [3][]gfx.MaterialHandle{{solid, masked}, {two_sided, blended}, {blended, solid, blended}}
	handles: [3]gfx.ModelHandle
	meshes: [3][dynamic]gfx.Mesh
	defer for list in meshes do delete(list)
	sort_key: u64
	for list, m in mesh_materials {
		for material in list {
			sort_key += 1
			append(&meshes[m], gfx.Mesh{sort_key = sort_key, material = material, bounds = {extents = 1}})
		}
		handles[m] = gfx.pool_alloc(&models, gfx.Model{meshes = meshes[m], bounds = {radius = 2}})
	}

	State :: struct {
		history:   gfx.DrawHistory,
		kept:      gfx.OpaqueRuns,
		draws:     [40]gfx.Draw,
		blended:   int,
		models:    ^gfx.Pool(gfx.Model),
		materials: ^gfx.Pool(gfx.Material),
	}
	s := State {
		models    = &models,
		materials = &materials,
	}
	gfx.draw_history_create(&s.history)
	defer gfx.draw_history_destroy(&s.history)
	defer gfx.opaque_runs_destroy(&s.kept)

	sync :: proc(s: ^State, changed: []u32, gpu_cull := true) -> gfx.DrawInput {
		gfx.draw_history_sync(&s.history, s.models, s.draws[:], changed)
		view := gfx.DrawInput{gfx.draw_history_live(&s.history), s.models, s.materials}
		gfx.opaque_runs_sync(&s.kept, view, s.history.changes[:], gpu_cull)
		return view
	}
	// Syncs one frame, then compares the kept runs with the ones built from all draws, for two cameras.
	frame :: proc(s: ^State, changed: []u32, what: string) {
		view := sync(s, changed)
		for z in ([]f32{0, -60}) {
			camera := gfx.Camera {
				position   = {0, 0, z},
				front      = {0, 0, -1},
				up         = {0, 1, 0},
				right      = {1, 0, 0},
				projection = gfx.Perspective_Projection{fov_y = 1},
				near       = 0.1,
				far        = 100,
			}
			frustum := gfx.frustum_create_from_camera(&camera, 1)
			kept := gfx.opaque_runs_draw_list(&s.kept, view, frustum, camera.position)
			full := gfx.build_draw_list(view, frustum, camera.position, true)
			fmt.assertf(gfx.draw_lists_match(kept, full), "the kept runs are wrong after: %s", what)
			s.blended += len(full.transparent)
		}
		gfx.draw_history_commit(&s.history, 0)
	}
	at :: proc(x, z: f32) -> gfx.Mat4x4 {return linalg.matrix4_translate_f32({x, 0, z})}

	ids: [30]u32
	for &id, i in ids {
		id = u32(i)
		s.draws[i] = {
			model = handles[i % 3],
			world = at(f32(i % 5) - 2, -4 - f32((i * 7) % 30)),
		}
	}
	frame(&s, ids[:], "first frame")
	frame(&s, {}, "nothing changed")
	s.draws[4].world = at(0, -100)
	s.draws[5].world = at(500, -10)
	frame(&s, {4, 5}, "moved, one out of view")
	s.draws[6].model = handles[1]
	frame(&s, {6}, "another model")
	s.draws[7].model = handles[2]
	s.draws[7].world = at(1, -9)
	frame(&s, {7}, "another model and moved")
	s.draws[8] = {}
	s.draws[29] = {}
	frame(&s, {8, 29}, "despawned")
	s.draws[8] = {
		model = handles[2],
		world = at(0, -7),
	}
	s.draws[35] = {
		model = handles[0],
		world = at(0, -8),
	}
	frame(&s, {8, 35}, "spawned, one past the old end")

	s.draws[10] = {}
	sync(&s, {10})
	s.draws[11].world = at(2, -11)
	frame(&s, {11}, "a frame that was not drawn")

	sync(&s, {}, gpu_cull = false)
	gfx.draw_history_commit(&s.history, 0)
	s.draws[12] = {}
	sync(&s, {12}, gpu_cull = false)
	gfx.draw_history_commit(&s.history, 0)
	frame(&s, {}, "culling on the GPU again")

	r := u32(1)
	next :: proc(r: ^u32, n: u32) -> u32 {
		r^ = r^ * 1664525 + 1013904223
		return (r^ >> 16) % n
	}
	for _ in 0 ..< 300 {
		id := next(&r, len(s.draws))
		switch next(&r, 4) {
		case 0:
			s.draws[id] = {}
		case 1:
			s.draws[id].world = at(f32(next(&r, 9)) - 4, -f32(next(&r, 90)))
		case:
			s.draws[id] = {
				model = handles[next(&r, 3)],
				world = at(f32(next(&r, 9)) - 4, -f32(next(&r, 90))),
			}
		}
		frame(&s, {id}, "a random change")
		free_all(context.temp_allocator)
	}
	assert(s.blended > 0, "no blended mesh was in view")
}

check_cull_batches :: proc() {
	a := gfx.Mesh {
		index_count = 6,
		first_index = 10,
		first_vertex = 2,
		material = {index = 7},
	}
	b := gfx.Mesh {
		index_count = 9,
		first_index = 20,
		first_vertex = 4,
		material = {index = 9},
	}
	ids_a := make([]u32, 1024, context.temp_allocator)
	ids_b := make([]u32, 1025, context.temp_allocator)
	for &id, i in ids_a do id = u32(i)
	for &id, i in ids_b do id = u32(i)
	runs := []gfx.DrawRun {
		{mesh = &a, kind = .Mesh, ids = ids_a},
		{mesh = &b, kind = .Mesh, ids = ids_b},
		{mesh = &a, kind = .Mesh_Masked, ids = nil},
	}
	cull := gfx.cull_builder_make({instance_ids = 2049, indirect_commands = 4})
	draws := gfx.cull_push_main(&cull, runs, {})
	upload := gfx.cull_builder_finish(&cull)
	assert(!cull.overflow && len(upload.runs) == 4 && len(upload.candidates) == 2049 && len(upload.views) == 1)
	assert(draws.batch_count == 4 && draws.candidate_count == 2049)
	assert(
		draws.counters ==
		gfx.DrawCounters{draw_calls = 3, indirect_calls = 2, candidate_instances = 2049, candidate_triangles = 5123},
	)
	assert(
		len(draws.groups) == 2 &&
		draws.groups[0].commands == gfx.IndirectSpan{0, 3} &&
		draws.groups[1].commands == gfx.IndirectSpan{3, 1},
	)
	expected_first := [4]u32{0, 1024, 2048, 2049}
	expected_count := [4]u32{1024, 1024, 1, 0}
	for run, i in upload.runs {
		assert(run.first_candidate == expected_first[i] && run.candidate_count == expected_count[i])
		assert(
			run.first_output == expected_first[i] && run.view_index == 0,
			"main outputs start at 0, in candidate order",
		)
	}
	assert(upload.candidates[0] == 7 && upload.candidates[1023] == 16760839)
	assert(upload.candidates[1024] == 9 && upload.candidates[2048] == 16777225)
	few_commands := gfx.cull_builder_make({instance_ids = 2049, indirect_commands = 3})
	gfx.cull_push_main(&few_commands, runs, {})
	assert(few_commands.overflow)
	few_ids := gfx.cull_builder_make({instance_ids = 2048, indirect_commands = 4})
	gfx.cull_push_main(&few_ids, runs, {})
	assert(few_ids.overflow)
}

check_cull_pass :: proc() {
	history: gfx.DrawHistory
	gfx.draw_history_create(&history)
	defer gfx.draw_history_destroy(&history)
	models := gfx.pool_init(1, gfx.Model)
	materials := gfx.pool_init(1, gfx.Material)
	defer gfx.pool_destroy(&models)
	defer gfx.pool_destroy(&materials)
	material := gfx.pool_alloc(&materials, gfx.Material{})
	model := gfx.Model {
		meshes = make([dynamic]gfx.Mesh),
	}
	defer delete(model.meshes)
	append(&model.meshes, gfx.Mesh{index_count = 6, material = material, bounds = {extents = {1, 1, 1}}})
	handle := gfx.pool_alloc(&models, model)
	for i in 0 ..< 3 {
		history.records[i] = {
			model = handle,
			bounds = {radius = 2},
			world = gfx.Mat4x4(1) * linalg.matrix4_translate_f32({f32(i), 0, -3}),
			casts_shadow = true,
		}
	}
	history.high = 3
	casters: gfx.ShadowCasters
	defer gfx.shadow_casters_destroy(&casters)
	gfx.shadow_casters_sync(
		&casters,
		{draws = gfx.draw_history_live(&history), models = &models, materials = &materials},
		nil,
	)
	lights := gfx.LightData {
		point_light_count       = 1,
		directional_light_count = 1,
	}
	lights.point_lights[0] = {
		range       = 10,
		shadow_near = 0.1,
		color       = {1, 1, 1},
	}
	lights.directional_lights[0] = {
		direction               = {0, -1, 0},
		color                   = {1, 1, 1},
		shadow_maximum_distance = 20,
	}
	cache: gfx.ShadowCache
	packet := gfx.FramePacket {
		camera   = gfx.camera_create(),
		lights   = &lights,
		settings = gfx.RENDER_SETTINGS_DEFAULT,
	}
	input := gfx.FrameInput {
		packet = &packet,
		history = &history,
		casters = &casters,
		cache = &cache,
		models = &models,
		materials = &materials,
		targets = {extent = {1280, 720}, bloom_extent = {640, 360}, bloom_mips = 6},
		budget = {instance_ids = 64, indirect_commands = 64},
		cull_readback = true,
	}
	built := build_frame(input)
	assert(pass_order(built.passes) == "cull shadow:2d shadow:cube clusters main bloom tonemap overlay")
	cull, has_cull := gfx.pass_find(built.passes, gfx.CullPass)
	main, _ := gfx.pass_find(built.passes, gfx.MainPass)
	main_draws, main_gpu := main.opaque.(gfx.CullDraws)
	assert(has_cull && main_gpu && cull.readback)
	upload := cull.upload
	assert(cull.main_batches == 1 && cull.main_candidates == 3 && main_draws.batch_count == 1)
	assert(len(main_draws.groups) == 1 && main_draws.groups[0].commands == gfx.IndirectSpan{0, 1})
	assert(upload.runs[0].first_candidate == 0 && upload.runs[0].first_output == 0 && upload.runs[0].view_index == 0)
	assert(len(upload.candidates) == int(cull.main_candidates) + len(casters.ids), "casters are uploaded once")
	assert(len(upload.runs) == 11 && len(upload.views) == 11)
	cascades_end := 1 + gfx.SHADOW_MAP_CASCADE_COUNT
	assert(upload.views[0].skip_near == 0)
	for view in upload.views[1:cascades_end] do assert(view.skip_near == 1)
	for view in upload.views[cascades_end:] do assert(view.skip_near == 0)

	claimed := make([]bool, len(upload.runs), context.temp_allocator)
	used := make([]bool, 64, context.temp_allocator)
	claim :: proc(
		upload: gfx.CullUpload,
		claimed, used: []bool,
		draws: gfx.CullDraws,
		view: u32,
		shared: bool,
		base: u32,
	) {
		for group in draws.groups {
			for i in group.commands.first ..< group.commands.first + group.commands.count {
				run := upload.runs[i]
				assert(!claimed[i] && run.view_index == view, "batches belong to one view")
				claimed[i] = true
				if shared do assert(run.first_candidate >= base && run.first_candidate + run.candidate_count <= u32(len(upload.candidates)))
				for out in run.first_output ..< run.first_output + run.candidate_count {
					assert(!used[out], "output ranges are disjoint")
					used[out] = true
				}
			}
		}
	}
	claim(upload, claimed, used, main_draws, 0, false, 0)
	view_index: u32 = 1
	shadow_candidates: u32
	for pass in built.passes {
		shadow := pass.(gfx.ShadowPass) or_continue
		for planned in shadow.views {
			draws, is_gpu := planned.draws.(gfx.CullDraws)
			assert(is_gpu)
			claim(upload, claimed, used, draws, view_index, true, cull.main_candidates)
			view_index += 1
			shadow_candidates += draws.candidate_count
		}
	}
	for c in claimed do assert(c)
	for taken, i in used do assert(taken == (i < int(cull.outputs)), "the pass must report every output id it writes")
	assert(view_index == 11 && shadow_candidates == 30)
	assert(built.counters.shadow_views == 10 && built.counters.indirect_calls == 11 && built.counters.draw_calls == 11)
	assert(built.counters.candidate_instances == cull.main_candidates)

	for budget in ([2]gfx.FrameBudget{{6, 64}, {64, 7}}) {
		input.budget = budget
		fallback := build_frame(input)
		_, has_cull = gfx.pass_find(fallback.passes, gfx.CullPass)
		fallback_main, _ := gfx.pass_find(fallback.passes, gfx.MainPass)
		_, main_cpu := fallback_main.opaque.(gfx.DrawGroups)
		assert(!has_cull && main_cpu && fallback_main.draws_visible == 3)
		assert(pass_order(fallback.passes) == "shadow:2d shadow:cube clusters main bloom tonemap overlay")
		for pass in fallback.passes {
			shadow := pass.(gfx.ShadowPass) or_continue
			for planned in shadow.views {
				_, cpu_view := planned.draws.(gfx.DrawGroups)
				assert(cpu_view)
			}
		}
	}
}

check_dirty_commit :: proc() {
	history: gfx.DrawHistory
	gfx.draw_history_create(&history)
	defer gfx.draw_history_destroy(&history)
	history.records[2] = {
		model = {index = 1, generation = 1},
		world = gfx.Mat4x4{1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1},
	}
	history.dirty[0][0] = 6
	history.dirty[1][0] = 6
	append(&history.changes, gfx.DrawChange{kind = .Update, id = 2})
	writes := gfx.transform_writes(&history, 0)
	assert(len(writes) == 1 && writes[0].id == 2 && writes[0].value.model == history.records[2].world)
	assert(history.dirty[0][0] == 6 && len(history.changes) == 1, "build must preserve skipped-frame changes")
	assert(len(gfx.transform_writes(&history, 0)) == 1)
	gfx.draw_history_commit(&history, 0)
	assert(history.dirty[0][0] == 0 && history.dirty[1][0] == 6 && len(history.changes) == 0)
	assert(len(gfx.transform_writes(&history, 0)) == 0 && len(gfx.transform_writes(&history, 1)) == 1)
}

check_overlay_views :: proc() {
	p := gfx.overlay_pass_build(nil, {}, {100, 80})
	assert(p.draw_calls == 0 && len(p.debug_views) == 0 && len(p.ui) == 0)
	o := gfx.overlay_make()
	gfx.overlay_texture_view(&o, {index = 5}, {{-10, 60}, {40, 40}})
	gfx.overlay_texture_view(&o, {index = 6}, {{100, 0}, {20, 20}})
	gfx.overlay_texture_view(&o, {index = 7}, {{10, 10}, {0, 20}})
	gfx.overlay_texture_view(&o, {index = 8}, {{10, 10}, {20, 0}})
	p = gfx.overlay_pass_build(&o, {}, {100, 80})
	assert(p.draw_calls == 1 && len(p.debug_views) == 1)
	assert(p.debug_views[0].view.index == 5)
	assert(p.debug_views[0].rect == gfx.Rect2D{{-10, 60}, {40, 40}}, "clipping must crop the requested viewport")
	assert(p.debug_views[0].clip == gfx.Rect2D{{0, 60}, {30, 20}})
	p = gfx.overlay_pass_build(&o, {cluster_heatmap = true}, {100, 80})
	assert(p.draw_calls == 2 && len(p.debug_views) == 2)
	assert(p.debug_views[0].view.mode == .Texture_2D && p.debug_views[1].view.mode == .Cluster_Heatmap)
	assert(p.debug_views[1].rect == gfx.Rect2D{{0, 0}, {100, 80}})

	capped := gfx.overlay_make()
	for i in 0 ..< 64 do gfx.overlay_texture_view(&capped, {index = gfx.Index(i)}, {{0, 0}, {20, 20}})
	p = gfx.overlay_pass_build(&capped, {cluster_heatmap = true}, {100, 80})
	assert(p.draw_calls == 64 && len(p.debug_views) == 64 && p.dropped_debug_views == 1)
	assert(p.debug_views[63].view.mode == .Texture_2D && p.debug_views[63].view.index == 63)
	gfx.overlay_texture_view(&capped, {index = 99}, {{0, 0}, {20, 20}})
	p = gfx.overlay_pass_build(&capped, {}, {100, 80})
	assert(p.draw_calls == 64 && p.dropped_debug_views == 1)
	assert(p.debug_views[63].view.index == 63)
}

check_overlay_budgets :: proc() {
	o := gfx.overlay_make()
	for i in 0 ..< 32770 do gfx.overlay_line(&o, {f32(i), 0, 0}, {f32(i), 1, 0}, {1, 1, 1, 1})
	for i in 0 ..< 21847 do gfx.overlay_sector_triangle(&o, {f32(i), 0, 0}, {f32(i), 1, 0}, {f32(i), 0, 1}, {1, 1, 1, 1})
	gfx.overlay_line(&o, {7, 0, 0}, {8, 0, 0}, {1, 0, 0, 1}, on_top = true)
	ui := gfx.overlay_ui_batch(&o, 5)
	resize(ui, 65544)
	ui^[65531].color = {1, 2, 3, 4}
	p := gfx.overlay_pass_build(&o, {}, {100, 80})
	assert(p.draw_calls == 4 && p.dropped_lines == 4 && p.dropped_ui == 2)
	assert(len(p.lines[.Tested]) == 65536 && len(p.lines[.Sector]) == 65535 && len(p.lines[.On_Top]) == 2)
	assert(p.lines[.Tested][65535].position == gfx.Vec3{32767, 1, 0})
	assert(p.lines[.Sector][65534].position == gfx.Vec3{21844, 0, 1})
	assert(p.lines[.On_Top][1].position == gfx.Vec3{8, 0, 0})
	assert(len(p.ui) == 1 && p.ui[0].atlas_texture == gfx.TextureIndex(5) && len(p.ui[0].vertices) == 65532)
	assert(p.ui[0].vertices[65531].color == [4]u8{1, 2, 3, 4})
	assert(
		len(o.lines[.Tested]) == 65540 && len(o.lines[.Sector]) == 65541 && len(ui^) == 65544,
		"building must not drain game-owned geometry",
	)
}

check_overlay_ui_order :: proc() {
	o := gfx.overlay_make()
	for atlas in ([?]u32{9, 3, 6, 3, 9}) {
		batch := gfx.overlay_ui_batch(&o, atlas)
		resize(batch, len(batch^) + 6)
	}
	p := gfx.overlay_pass_build(&o, {}, {100, 80})
	assert(p.draw_calls == 3 && len(p.ui) == 3, "each atlas must produce one batch")
	assert(p.ui[0].atlas_texture == 9 && p.ui[1].atlas_texture == 3 && p.ui[2].atlas_texture == 6)
	assert(len(p.ui[0].vertices) == 12 && len(p.ui[1].vertices) == 12 && len(p.ui[2].vertices) == 6)
}

check_packet_settings :: proc() {
	history: gfx.DrawHistory
	gfx.draw_history_create(&history)
	defer gfx.draw_history_destroy(&history)
	models := gfx.pool_init(1, gfx.Model)
	materials := gfx.pool_init(1, gfx.Material)
	defer gfx.pool_destroy(&models)
	defer gfx.pool_destroy(&materials)
	casters: gfx.ShadowCasters
	defer gfx.shadow_casters_destroy(&casters)
	gfx.shadow_casters_sync(
		&casters,
		{draws = gfx.draw_history_live(&history), models = &models, materials = &materials},
		nil,
	)
	lights := gfx.LightData {
		point_light_count = 1,
	}
	lights.point_lights[0] = {
		pos         = {1, 2, 3},
		range       = 10,
		shadow_near = 0.1,
		color       = {1, 1, 1},
	}
	cache: gfx.ShadowCache
	packet := gfx.FramePacket {
		camera     = gfx.camera_create(),
		lights     = &lights,
		background = gfx.Vec4{0.1, 0.2, 0.3, 1},
		settings   = gfx.RENDER_SETTINGS_DEFAULT,
	}
	input := gfx.FrameInput {
		packet = &packet,
		history = &history,
		casters = &casters,
		cache = &cache,
		models = &models,
		materials = &materials,
		targets = {extent = {1280, 720}, bloom_extent = {640, 360}, bloom_mips = 6},
		budget = {instance_ids = 32, indirect_commands = 32},
	}
	first := build_frame(input)
	second := build_frame(input)
	assert(first.counters == gfx.FrameCounters{shadow_views = 6} && second.counters == first.counters)
	assert(first.uploads.scene == second.uploads.scene)
	assert(len(first.plan.views) == 6 && len(second.plan.views) == 6)
	_, has_2d := find_shadow(first.passes, .Atlas_2D)
	shadow_cube, has_cube := find_shadow(first.passes, .Cube)
	assert(!has_2d && has_cube && len(shadow_cube.views) == 6)
	assert(
		len(first.uploads.point_lights) == 1 &&
		len(second.uploads.point_lights) == 1 &&
		first.uploads.point_lights[0] == second.uploads.point_lights[0],
	)
	first_main, _ := gfx.pass_find(first.passes, gfx.MainPass)
	second_main, _ := gfx.pass_find(second.passes, gfx.MainPass)
	assert(first_main.clear_color == gfx.Vec4{0.1, 0.2, 0.3, 1} && second_main.clear_color == first_main.clear_color)
	first_cull, first_gpu := first_main.opaque.(gfx.CullDraws)
	second_cull, second_gpu := second_main.opaque.(gfx.CullDraws)
	assert(
		first_gpu &&
		second_gpu &&
		first_cull.candidate_count == 0 &&
		second_cull.candidate_count == 0 &&
		len(first_cull.groups) == 0 &&
		len(second_cull.groups) == 0,
	)
	_, has_clusters := gfx.pass_find(first.passes, gfx.ClustersPass)
	_, has_particles := gfx.pass_find(first.passes, gfx.ParticlesPass)
	assert(has_clusters && !has_particles)
	assert(
		len(first.uploads.transforms) == 0 &&
		len(second.uploads.transforms) == 0 &&
		len(first.uploads.layout.instance_ids) == 0 &&
		len(second.uploads.layout.instance_ids) == 0,
	)
	assert(
		first.uploads.scene.cluster_extent == gfx.Vec2{1280, 720} &&
		second.uploads.scene.cluster_extent == gfx.Vec2{1280, 720},
	)
	first_bloom, _ := gfx.pass_find(first.passes, gfx.BloomPass)
	first_tonemap, _ := gfx.pass_find(first.passes, gfx.TonemapPass)
	assert(first_bloom.hdr_size == [2]u32{1280, 720} && first_bloom.mip_sizes[0] == [2]u32{640, 360})
	second_bloom, _ := gfx.pass_find(second.passes, gfx.BloomPass)
	second_tonemap, _ := gfx.pass_find(second.passes, gfx.TonemapPass)
	assert(first_bloom^ == second_bloom^ && first_tonemap^ == second_tonemap^)
	assert(history.high == 0 && len(history.changes) == 0 && history.dirty[0][0] == 0 && cache == gfx.ShadowCache{})

	assert(pass_order(first.passes) == "shadow:cube clusters main bloom tonemap overlay")

	packet.settings.gpu_cull = false
	packet.settings.shadows = false
	packet.settings.clustered_lighting = false
	packet.settings.particles = true
	packet.delta_time = 0.25
	changed := build_frame(input)
	changed_main, _ := gfx.pass_find(changed.passes, gfx.MainPass)
	cpu_draws, cpu_path := changed_main.opaque.(gfx.DrawGroups)
	_, changed_cull := gfx.pass_find(changed.passes, gfx.CullPass)
	assert(!changed_cull && cpu_path && len(cpu_draws.groups) == 0 && cpu_draws.counters == gfx.DrawCounters{})
	_, has_2d = find_shadow(changed.passes, .Atlas_2D)
	_, has_cube = find_shadow(changed.passes, .Cube)
	_, has_clusters = gfx.pass_find(changed.passes, gfx.ClustersPass)
	assert(!has_2d && !has_cube && !has_clusters)
	particles, particle_enabled := gfx.pass_find(changed.passes, gfx.ParticlesPass)
	assert(particle_enabled && particles.delta_time == 0.25)
	assert(changed_main.particles && changed.counters.draw_calls == 1)
	assert(pass_order(changed.passes) == "particles main bloom tonemap overlay")
	assert(
		changed.uploads.scene.debug_settings.disable_shadows == 1 &&
		changed.uploads.scene.debug_settings.clustered_lighting == 0,
	)
	packet.settings.shadows = true
	changed = build_frame(input)
	_, has_2d = find_shadow(changed.passes, .Atlas_2D)
	_, has_cube = find_shadow(changed.passes, .Cube)
	assert(
		has_cube &&
		!has_2d &&
		changed.counters.shadow_views == 6 &&
		changed.uploads.scene.debug_settings.disable_shadows == 0,
	)
	packet.settings.shadows = false
	packet.settings.cluster_heatmap = true
	changed = build_frame(input)
	changed_overlay, _ := gfx.pass_find(changed.passes, gfx.OverlayPass)
	_, has_clusters = gfx.pass_find(changed.passes, gfx.ClustersPass)
	assert(has_clusters && changed_overlay.draw_calls == 1 && changed.counters.draw_calls == 2)
	assert(changed_overlay.debug_views[0].view.mode == .Cluster_Heatmap)
	packet.settings.cluster_heatmap = false
	input.cluster_validate = true
	changed = build_frame(input)
	changed_overlay, _ = gfx.pass_find(changed.passes, gfx.OverlayPass)
	_, has_clusters = gfx.pass_find(changed.passes, gfx.ClustersPass)
	assert(has_clusters && changed_overlay.draw_calls == 0)
	input.targets = {
		extent       = {320, 180},
		bloom_extent = {160, 90},
		bloom_mips   = 4,
	}
	changed = build_frame(input)
	assert(changed.uploads.scene.cluster_extent == gfx.Vec2{320, 180})
	small_bloom, _ := gfx.pass_find(changed.passes, gfx.BloomPass)
	small_tonemap, _ := gfx.pass_find(changed.passes, gfx.TonemapPass)
	assert(
		small_bloom.hdr_size == [2]u32{320, 180} &&
		small_bloom.mip_sizes[0] == [2]u32{160, 90} &&
		small_bloom.mip_sizes[1] == [2]u32{80, 45},
	)
	assert(small_tonemap.size == [2]u32{320, 180})
}

check_post_levels :: proc() {
	targets := gfx.TargetInfo {
		extent       = {1280, 720},
		bloom_extent = {640, 360},
		bloom_mips   = 6,
	}
	post := gfx.POST_SETTINGS_DEFAULT
	bloom, tonemap := gfx.post_passes_build(targets, post)
	assert(bloom.levels == gfx.bloom_level_count(targets, post.bloom_max_levels) && bloom.levels > 1)
	assert(tonemap.bloom_strength == post.bloom_strength / f32(bloom.levels))
	assert(tonemap.exposure == post.exposure && tonemap.size == [2]u32{1280, 720})
	post.bloom_max_levels = 2
	bloom, tonemap = gfx.post_passes_build(targets, post)
	assert(bloom.levels == 2 && tonemap.bloom_strength == post.bloom_strength / 2)
	targets.bloom_mips = 1
	bloom, tonemap = gfx.post_passes_build(targets, post)
	assert(bloom.levels == 1 && tonemap.bloom_strength == post.bloom_strength)
}

check_pass_uses :: proc() {
	has_use :: proc(uses: []gfx.PassUse, use: gfx.PassUse) -> bool {
		for u in uses do if u == use do return true
		return false
	}
	for pass in ([?]gfx.Pass{gfx.MainPass{}, gfx.OverlayPass{}}) {
		uses := gfx.pass_uses(pass)
		assert(has_use(uses, {.Shadow_2D, .Depth_Read}) && has_use(uses, {.Shadow_Cube, .Depth_Read}))
	}
	assert(has_use(gfx.pass_uses(gfx.ShadowPass{atlas = .Atlas_2D}), {.Shadow_2D, .Depth_Write}))
	assert(has_use(gfx.pass_uses(gfx.ShadowPass{atlas = .Cube}), {.Shadow_Cube, .Depth_Write}))
	assert(
		len(gfx.pass_uses(gfx.ParticlesPass{})) == 0 &&
		len(gfx.pass_uses(gfx.CullPass{})) == 0 &&
		len(gfx.pass_uses(gfx.ClustersPass{})) == 0,
	)
}

check_main_pass_choice :: proc() {
	history: gfx.DrawHistory
	gfx.draw_history_create(&history)
	defer gfx.draw_history_destroy(&history)
	models := gfx.pool_init(1, gfx.Model)
	materials := gfx.pool_init(1, gfx.Material)
	defer gfx.pool_destroy(&models)
	defer gfx.pool_destroy(&materials)
	material := gfx.pool_alloc(&materials, gfx.Material{})
	model := gfx.Model {
		meshes = make([dynamic]gfx.Mesh),
	}
	defer delete(model.meshes)
	append(&model.meshes, gfx.Mesh{index_count = 6, material = material, bounds = {extents = {1, 1, 1}}})
	handle := gfx.pool_alloc(&models, model)
	history.records[0] = {
		model = handle,
		bounds = {radius = 2},
		world = gfx.Mat4x4(1) * linalg.matrix4_translate_f32({0, 0, -3}),
	}
	history.high = 1
	lights: gfx.LightData
	packet := gfx.FramePacket {
		camera   = gfx.camera_create(),
		lights   = &lights,
		settings = gfx.RENDER_SETTINGS_DEFAULT,
	}
	packet.settings.gpu_cull = true
	input := gfx.FrameInput {
		packet = &packet,
		history = &history,
		models = &models,
		materials = &materials,
		targets = {extent = {1280, 720}, bloom_extent = {640, 360}, bloom_mips = 6},
		budget = {instance_ids = 32, indirect_commands = 32},
		cull_readback = true,
	}
	gpu := build_frame(input)
	cull_pass, has_cull := gfx.pass_find(gpu.passes, gfx.CullPass)
	gpu_main, _ := gfx.pass_find(gpu.passes, gfx.MainPass)
	cull, is_gpu := gpu_main.opaque.(gfx.CullDraws)
	assert(is_gpu && has_cull && cull_pass.readback && cull.candidate_count == 1)
	assert(
		gpu_main.counters.candidate_instances == 1 && gpu_main.draws_visible == 0,
		"GPU path reports candidates, not visibility",
	)

	input.cull_readback = false
	cull_pass, _ = gfx.pass_find(build_frame(input).passes, gfx.CullPass)
	assert(!cull_pass.readback)

	input.cull_readback = true
	input.budget = {
		instance_ids      = 1,
		indirect_commands = 0,
	}
	cpu := build_frame(input)
	_, has_cull = gfx.pass_find(cpu.passes, gfx.CullPass)
	cpu_main, _ := gfx.pass_find(cpu.passes, gfx.MainPass)
	cpu_draws, is_cpu := cpu_main.opaque.(gfx.DrawGroups)
	assert(is_cpu && !has_cull)
	assert(cpu_main.draws_visible == 1 && cpu_draws.counters.draw_calls == 1 && cpu_main.counters.draw_calls == 1)

	packet.settings.gpu_cull = false
	input.budget = {
		instance_ids      = 32,
		indirect_commands = 32,
	}
	cpu = build_frame(input)
	_, has_cull = gfx.pass_find(cpu.passes, gfx.CullPass)
	cpu_main, _ = gfx.pass_find(cpu.passes, gfx.MainPass)
	_, is_cpu = cpu_main.opaque.(gfx.DrawGroups)
	assert(is_cpu && !has_cull && cpu_main.draws_visible == 1)
}

check_overlay_counters :: proc() {
	o := gfx.overlay_make()
	gfx.overlay_line(&o, {0, 0, 0}, {1, 0, 0}, {1, 1, 1, 1})
	ui := gfx.overlay_ui_batch(&o, 5)
	resize(ui, 6)
	gfx.overlay_texture_view(&o, {index = 5}, {{0, 0}, {20, 20}})
	overlay := gfx.overlay_pass_build(&o, {}, {100, 80})
	main := gfx.MainPass {
		counters = {draw_calls = 3, indirect_calls = 1, triangles = 12},
	}
	plan := gfx.ShadowPlan {
		views_cached = 2,
	}
	layout := gfx.FrameLayout {
		dropped_runs = 4,
	}
	counters := gfx.passes_counters({main, overlay}, &plan, &layout)
	assert(overlay.draw_calls == 3 && counters.dropped_runs == 4)
	assert(counters.draw_calls == 6 && counters.indirect_calls == 1 && counters.triangles == 12)
	assert(counters.shadow_views_cached == 2 && counters.shadow_views == 0)
}

check_shadow_overflow_commit :: proc() {
	history: gfx.DrawHistory
	gfx.draw_history_create(&history)
	defer gfx.draw_history_destroy(&history)
	models := gfx.pool_init(1, gfx.Model)
	materials := gfx.pool_init(1, gfx.Material)
	defer gfx.pool_destroy(&models)
	defer gfx.pool_destroy(&materials)
	model := gfx.Model {
		meshes = make([dynamic]gfx.Mesh),
	}
	defer delete(model.meshes)
	append(&model.meshes, gfx.Mesh{index_count = 6, bounds = {extents = {1, 1, 1}}})
	handle := gfx.pool_alloc(&models, model)
	draws := []gfx.DrawRecord {
		{
			model = handle,
			bounds = {radius = 2},
			world = gfx.Mat4x4(1) * linalg.matrix4_translate_f32({0, 0, -3}),
			casts_shadow = true,
		},
	}
	casters: gfx.ShadowCasters
	defer gfx.shadow_casters_destroy(&casters)
	gfx.shadow_casters_sync(&casters, {draws = draws, models = &models, materials = &materials}, nil)

	lights := gfx.LightData {
		point_light_count = 1,
	}
	lights.point_lights[0] = {
		range       = 10,
		shadow_near = 0.1,
		color       = {1, 1, 1},
	}
	cache: gfx.ShadowCache
	packet := gfx.FramePacket {
		camera   = gfx.camera_create(),
		lights   = &lights,
		settings = gfx.RENDER_SETTINGS_DEFAULT,
	}
	input := gfx.FrameInput {
		packet = &packet,
		history = &history,
		casters = &casters,
		cache = &cache,
		models = &models,
		materials = &materials,
		targets = {extent = {1280, 720}, bloom_extent = {640, 360}, bloom_mips = 6},
		budget = {instance_ids = 32, indirect_commands = 32},
	}
	fitting := build_frame(input)
	assert(!fitting.plan.dropped_point[0])
	gfx.shadow_cache_commit(&cache, &fitting.plan, &lights)
	assert(cache.point[0].valid)

	cache = {}
	input.budget = {}
	starved := build_frame(input)
	assert(starved.plan.dropped_point[0] && starved.uploads.layout.dropped_runs > 0)
	assert(starved.counters.dropped_runs == u32(starved.uploads.layout.dropped_runs))
	assert(fitting.counters.dropped_runs == 0)
	gfx.shadow_cache_commit(&cache, &starved.plan, &lights)
	assert(!cache.point[0].valid)
	assert(len(build_frame(input).plan.views) == 6)
}

check_cascade_cache :: proc() {
	lights := gfx.LightData {
		directional_light_count = 1,
	}
	lights.directional_lights[0] = {
		direction               = linalg.normalize(gfx.Vec3{0.3, -1, 0.2}),
		color                   = {1, 1, 1},
		shadow_maximum_distance = 50,
	}
	camera := gfx.camera_create()
	cache: gfx.ShadowCache
	plan_views :: proc(
		lights: ^gfx.LightData,
		changes: []gfx.DrawChange,
		camera: gfx.Camera,
		cache: ^gfx.ShadowCache,
		enabled := gfx.LIGHT_TYPES_ALL,
	) -> gfx.ShadowPlan {
		plan := gfx.shadow_plan(lights, changes, camera, 16.0 / 9.0, cache, enabled)
		gfx.shadow_cache_commit(cache, &plan, lights)
		return plan
	}
	moved :: proc(center: gfx.Vec3) -> []gfx.DrawChange {
		state := gfx.DrawState{{center, 0.5}, true}
		changes := make([]gfx.DrawChange, 1, context.temp_allocator)
		changes[0] = {
			kind = .Update,
			old  = state,
			new  = state,
		}
		return changes
	}

	first := plan_views(&lights, nil, camera, &cache)
	assert(len(first.views) == gfx.SHADOW_MAP_CASCADE_COUNT && first.views_cached == 0)
	still := plan_views(&lights, nil, camera, &cache)
	assert(len(still.views) == 0 && still.views_cached == gfx.SHADOW_MAP_CASCADE_COUNT)

	far_away := plan_views(&lights, moved({1e5, 0, 1e5}), camera, &cache)
	assert(len(far_away.views) == 0, "a change outside every cascade keeps the cache")

	nearby := plan_views(&lights, moved(camera.position), camera, &cache)
	assert(len(nearby.views) > 0 && nearby.views[0].layer == 0, "a change in cascade 0 re-renders it")
	assert(len(plan_views(&lights, nil, camera, &cache).views) == 0)

	plan := gfx.shadow_plan(&lights, moved(camera.position), camera, 16.0 / 9.0, &cache, gfx.LIGHT_TYPES_ALL)
	plan.dropped_cascade[0] = true
	gfx.shadow_cache_commit(&cache, &plan, &lights)
	assert(!cache.cascade[0].valid, "a dropped cascade is not cached")
	assert(len(plan_views(&lights, nil, camera, &cache).views) == 1)

	disabled := plan_views(&lights, moved(camera.position), camera, &cache, {})
	assert(len(disabled.views) == 0 && !cache.cascade[0].valid, "changes while disabled still invalidate")
	assert(len(plan_views(&lights, nil, camera, &cache).views) >= 1)

	camera.position += {40, 0, 0}
	assert(len(plan_views(&lights, nil, camera, &cache).views) == gfx.SHADOW_MAP_CASCADE_COUNT)
}

check_shadow_atlas_growth :: proc() {
	lights: gfx.LightData
	for &light in lights.directional_lights do light.direction = {0, -1, 0}
	for &light in lights.spot_lights do light = {direction = {0, -1, 0}, range = 5, shadow_near = 0.1, outer_cutoff = 0.7}
	for &light in lights.point_lights do light = {range = 5, shadow_near = 0.1}
	camera := gfx.camera_create()
	least := [gfx.ShadowAtlasKind]u32 {
		.Atlas_2D = gfx.SHADOW_2D_MIN_LAYERS,
		.Cube     = gfx.SHADOW_CUBE_MIN_LAYERS,
	}
	most := [gfx.ShadowAtlasKind]u32 {
		.Atlas_2D = gfx.MAX_SHADOW_2D_SLOTS,
		.Cube     = gfx.MAX_POINT_SHADOW_LIGHTS * 6,
	}

	assert(gfx.shadow_layers_needed(&lights, gfx.LIGHT_TYPES_ALL) == {}, "no lights need no layers")

	// Lights appear one at a time, past every maximum.
	have: [gfx.ShadowAtlasKind]u32
	grown: [gfx.ShadowAtlasKind]int
	for i in 0 ..= u32(gfx.MAX_POINT_LIGHTS) {
		lights.directional_light_count = min(i, gfx.MAX_DIRECTIONAL_LIGHTS)
		lights.spot_light_count = min(i, gfx.MAX_SPOT_LIGHTS)
		lights.point_light_count = i
		need := gfx.shadow_layers_needed(&lights, gfx.LIGHT_TYPES_ALL)
		cache: gfx.ShadowCache
		plan := gfx.shadow_plan(&lights, nil, camera, 1, &cache, gfx.LIGHT_TYPES_ALL)
		last: [gfx.ShadowAtlasKind]u32
		for view in plan.views do last[view.atlas] = max(last[view.atlas], view.layer + 1)
		assert(last == need, "the needed layers must end at the last planned view")
		for kind in gfx.ShadowAtlasKind {
			layers := gfx.shadow_atlas_grown_layers(have[kind], need[kind], least[kind], most[kind])
			assert(layers >= need[kind] && layers >= have[kind] && layers <= most[kind])
			assert(layers == 0 || layers >= least[kind], "a single layer or cube would not get an array view")
			assert(kind != .Cube || layers % 6 == 0)
			if layers != have[kind] do grown[kind] += 1
			have[kind] = layers
		}
	}
	assert(have == most && grown[.Atlas_2D] <= 4 && grown[.Cube] <= 4, "one light at a time must not grow every time")

	assert(gfx.shadow_layers_needed(&lights, {}) == {}, "shadows off need no layers")
	only_sun := gfx.shadow_layers_needed(&lights, {.Directional})
	assert(only_sun[.Atlas_2D] == gfx.MAX_DIRECTIONAL_LIGHTS * gfx.SHADOW_MAP_CASCADE_COUNT && only_sun[.Cube] == 0)
	for kind in gfx.ShadowAtlasKind {
		assert(gfx.shadow_atlas_grown_layers(have[kind], 0, least[kind], most[kind]) == have[kind], "an atlas never shrinks")
	}

	cache: gfx.ShadowCache
	cache.cascade[0].valid, cache.spot[0].valid, cache.point[0].valid = true, true, true
	gfx.shadow_cache_invalidate_atlas(&cache, .Atlas_2D)
	assert(!cache.cascade[0].valid && !cache.spot[0].valid && cache.point[0].valid, "only the grown atlas loses its maps")
	gfx.shadow_cache_invalidate_atlas(&cache, .Cube)
	assert(!cache.point[0].valid)
}

check_buffer_growth :: proc() {
	assert(backend.buffer_grown_capacity(8, 0) == 8 && backend.buffer_grown_capacity(8, 8) == 8, "a buffer never shrinks")
	assert(backend.buffer_grown_capacity(8, 9) == 16, "one more element must at least double it")
	assert(backend.buffer_grown_capacity(8, 100) == 100)
}

check_pool_nil :: proc() {
	Item :: struct {
		value: int,
	}
	pool := handles.pool_init(2, Item)
	defer handles.pool_destroy(&pool)
	handles.pool_set_nil(&pool, Item{value = 7})

	assert(handles.pool_get(&pool, {}).value == 7)
	handles.pool_set_nil(&pool, Item{value = 9})
	assert(handles.pool_get(&pool, {}).value == 9)
	handles.pool_set_nil(&pool, Item{value = 7})
	assert(!handles.pool_is_valid(&pool, {}))
	assert(handles.pool_live_count(&pool) == 0 && handles.pool_capacity(&pool) == 2)

	a := handles.pool_alloc(&pool, Item{value = 1})
	b := handles.pool_alloc(&pool, Item{value = 2})
	assert(a.index == 1 && b.index == 2 && handles.pool_is_full(&pool))
	assert(handles.pool_live_count(&pool) == 2)
	assert(handles.pool_get(&pool, a).value == 1 && handles.pool_get(&pool, {}).value == 7)

	handles.pool_free(&pool, a)
	assert(!handles.pool_is_valid(&pool, a) && handles.pool_live_count(&pool) == 1)
	c := handles.pool_alloc(&pool, Item{value = 3})
	assert(c.index == a.index && c.generation != a.generation && !handles.pool_is_valid(&pool, a))
	handles.pool_free(&pool, b)
	handles.pool_free(&pool, c)
	assert(handles.pool_live_count(&pool) == 0)
}

check_history_sync :: proc() {
	history: gfx.DrawHistory
	gfx.draw_history_create(&history)
	defer gfx.draw_history_destroy(&history)
	models := gfx.pool_init(2, gfx.Model)
	defer gfx.pool_destroy(&models)
	a := gfx.pool_alloc(&models, gfx.Model{bounds = {radius = 1}})
	b := gfx.pool_alloc(&models, gfx.Model{bounds = {radius = 2}})
	identity := gfx.Mat4x4(1)
	moved := linalg.matrix4_translate_f32({5, 0, 0})

	draws: [4]gfx.Draw
	draws[0] = {
		model = a,
		world = identity,
	}
	draws[3] = draws[0]
	gfx.draw_history_sync(&history, &models, draws[:], {0, 3})
	assert(len(history.changes) == 2 && history.changes[0].kind == .Spawn && history.high == 4)
	assert(history.records[3].bounds.radius == 1)
	for slot in history.dirty do assert(slot[0] == 0b1001)
	clear(&history.changes)

	gfx.draw_history_sync(&history, &models, draws[:], {0, 3})
	assert(len(history.changes) == 0)

	draws[0].world = moved
	draws[3].model = b
	assert(!gfx.draw_history_matches(&history, draws[:]))
	gfx.draw_history_sync(&history, &models, draws[:], {0, 3})
	assert(gfx.draw_history_matches(&history, draws[:]))
	assert(len(history.changes) == 2)
	assert(history.changes[0].kind == .Update && history.changes[0].new.bounds.center == {5, 0, 0})
	assert(history.changes[1].kind == .Replace && history.records[3].bounds.radius == 2)
	clear(&history.changes)

	draws[3] = {}
	gfx.draw_history_sync(&history, &models, draws[:], {3})
	assert(len(history.changes) == 1 && history.changes[0].kind == .Despawn && history.changes[0].id == 3)
	assert(history.records[3].model == gfx.INVALID_MODEL)

	assert(gfx.draw_history_matches(&history, draws[:]))
	assert(!gfx.draw_history_matches(&history, draws[:0]))
	longer: [6]gfx.Draw
	longer[0] = draws[0]
	assert(gfx.draw_history_matches(&history, longer[:]))
	longer[5] = draws[0]
	assert(!gfx.draw_history_matches(&history, longer[:]))
}

check_shadow_casters_sync :: proc() {
	history: gfx.DrawHistory
	gfx.draw_history_create(&history)
	defer gfx.draw_history_destroy(&history)
	models := gfx.pool_init(1, gfx.Model)
	materials := gfx.pool_init(1, gfx.Material)
	defer gfx.pool_destroy(&models)
	defer gfx.pool_destroy(&materials)
	model := gfx.Model {
		meshes = make([dynamic]gfx.Mesh),
		bounds = {radius = 2},
	}
	defer delete(model.meshes)
	append(&model.meshes, gfx.Mesh{index_count = 6, bounds = {extents = {1, 1, 1}}})
	handle := gfx.pool_alloc(&models, model)
	casters: gfx.ShadowCasters
	defer gfx.shadow_casters_destroy(&casters)

	// Syncs one frame that draws the model at each x, and checks the caster bounds against those places.
	frame :: proc(
		history: ^gfx.DrawHistory,
		casters: ^gfx.ShadowCasters,
		models: ^gfx.Pool(gfx.Model),
		materials: ^gfx.Pool(gfx.Material),
		model: gfx.ModelHandle,
		xs: []f32,
	) {
		draws := make([]gfx.Draw, max(len(xs), history.high), context.temp_allocator)
		changed := make([]u32, len(draws), context.temp_allocator)
		for &id, i in changed do id = u32(i)
		for x, i in xs {
			draws[i] = {
				model        = model,
				world        = linalg.matrix4_translate_f32({x, 0, 0}),
				casts_shadow = true,
			}
		}
		gfx.draw_history_sync(history, models, draws, changed)
		view := gfx.DrawInput {
			draws     = gfx.draw_history_live(history),
			models    = models,
			materials = materials,
		}
		gfx.shadow_casters_sync(casters, view, history.changes[:])
		gfx.draw_history_commit(history, 0)
		assert(len(casters.bounds) == len(xs))
		for id, i in casters.ids {
			assert(casters.bounds[i].sphere.center.x == xs[id] && casters.bounds[i].aabb.center.x == xs[id])
		}
	}
	frame(&history, &casters, &models, &materials, handle, {0, 5})
	frame(&history, &casters, &models, &materials, handle, {0, 5})
	frame(&history, &casters, &models, &materials, handle, {0, 7})
	frame(&history, &casters, &models, &materials, handle, {0, 7})
	frame(&history, &casters, &models, &materials, handle, {3})
	frame(&history, &casters, &models, &materials, handle, {3, 9})
}

check_pick_ray :: proc() {
	models := gfx.pool_init(1, gfx.Model)
	defer gfx.pool_destroy(&models)
	model := gfx.Model {
		meshes = make([dynamic]gfx.Mesh),
		bounds = {radius = 2},
	}
	defer delete(model.meshes)
	positions := []gfx.Vec3{{-1, -1, 0}, {1, -1, 0}, {0, 1, 0}}
	indices := []u32{0, 1, 2}
	append(&model.meshes, gfx.Mesh{positions = positions, indices = indices})
	quad := gfx.pool_alloc(&models, model)
	draws := []gfx.DrawRecord {
		{},
		{model = quad, bounds = model.bounds, world = linalg.matrix4_translate_f32({0, 0, -10})},
		{model = quad, bounds = model.bounds, world = linalg.matrix4_translate_f32({0, 0, -4})},
		{model = quad, bounds = model.bounds, world = linalg.matrix4_translate_f32({8, 0, -4})},
	}
	id, hit := gfx.pick_ray(draws, &models, {0, 0, 0}, {0, 0, -1})
	assert(hit && id == 2)
	_, hit = gfx.pick_ray(draws, &models, {0, 0, 0}, {0, 0, 1})
	assert(!hit)
}

check_runs_front_to_back :: proc() {
	meshes := [4]gfx.Mesh {
		{sort_key = 3, first_index = 0, bounds = {extents = 1}},
		{sort_key = 1, first_index = 30, bounds = {extents = 1}},
		{sort_key = 4, first_index = 30, bounds = {extents = 1}},
		{sort_key = 2, first_index = 60, bounds = {extents = 1}},
	}
	kinds := [4]gfx.PipelineKind{.Mesh, .Mesh_Masked, .Mesh, .Mesh}
	draws := make([]gfx.DrawRecord, 40, context.temp_allocator)
	items := make([dynamic]gfx.DrawItem, context.temp_allocator)
	for &draw, id in draws {
		draw.world = linalg.matrix4_translate_f32({0, 0, -f32((id * 7) % 40)})
		for m in 0 ..< 4 do if (id + m) % 3 != 0 do append(&items, gfx.DrawItem{&meshes[m], u32(id), kinds[m]})
	}
	runs := gfx.draw_runs_front_to_back(items[:], draws, {})
	assert(len(runs) == 4)
	for run, i in runs {
		if i > 0 {
			prev := runs[i - 1]
			assert(prev.kind < run.kind || (prev.kind == run.kind && prev.mesh.sort_key != run.mesh.sort_key))
		}
		mesh_of_key := [5]int{-1, 1, 3, 0, 2}
		m := mesh_of_key[run.mesh.sort_key]
		assert(run.kind == kinds[m])
		expected := 0
		for id in 0 ..< len(draws) do if (id + m) % 3 != 0 do expected += 1
		assert(len(run.ids) == expected)
		for j in 1 ..< len(run.ids) do assert(run.ids[j - 1] < run.ids[j], "ids stay ascending within a run")
	}
	assert(runs[len(runs) - 1].kind == .Mesh_Masked)
}

check_gpu_cull_compare :: proc() {
	mesh := gfx.Mesh {
		index_count = 3,
		material = {index = 2, generation = 1},
	}
	candidates := []u32{1, 2, 3}
	visible := []u32{1, 3}
	candidate_runs := []gfx.DrawRun{{mesh = &mesh, ids = candidates}}
	cpu_runs := []gfx.DrawRun{{mesh = &mesh, ids = visible}}
	packed := []u32{gfx.instance_id_pack(1, mesh.material), gfx.instance_id_pack(3, mesh.material), 0}
	commands := []gfx.DrawIndexedIndirectCommand{{index_count = 3, instance_count = 2}}

	ok := gfx.gpu_cull_compare(candidate_runs, cpu_runs, commands, packed)
	assert(ok.structural == 0 && ok.false_negatives == 0 && ok.extras == 0 && ok.kept == 2)
	assert(len(ok.issues) == 0 && len(ok.mismatches) == 0)

	dropped := []gfx.DrawIndexedIndirectCommand{{index_count = 3, instance_count = 1}}
	missing := gfx.gpu_cull_compare(candidate_runs, cpu_runs, dropped, packed)
	assert(missing.false_negatives == 1 && len(missing.false_negative_runs) == 1 && missing.structural == 0)

	wrong := []gfx.DrawIndexedIndirectCommand{{index_count = 6, instance_count = 2}}
	assert(gfx.gpu_cull_compare(candidate_runs, cpu_runs, wrong, packed).structural == 1)

	visible_sum := gfx.gpu_visible_sum(commands)
	assert(visible_sum.valid && visible_sum.instances == 2 && visible_sum.triangles == 2)
}

check_image_decode :: proc() {
	WIDTH, HEIGHT :: 8, 4
	SIZE :: WIDTH * HEIGHT * 4
	ppm :: proc(shade: int) -> []byte {
		header := fmt.tprintf("P6 %d %d 255\n", WIDTH, HEIGHT)
		file := make([]byte, len(header) + WIDTH * HEIGHT * 3, context.temp_allocator)
		copy(file, header)
		for &b in file[len(header):] do b = u8(shade)
		return file
	}

	corrupt := ppm(0)
	corrupt[1] = 'x'
	transparent_tga := make([]byte, 18 + SIZE, context.temp_allocator)
	copy(transparent_tga, []byte{2 = 2, 12 = WIDTH, 14 = HEIGHT, 16 = 32, 17 = 8})
	for &b in transparent_tga[18:] do b = 255
	transparent_tga[len(transparent_tga) - 1] = 254
	// Without workers the caller decodes. The second round reuses the queue.
	for workers in ([]int{0, 1, 8}) {
		queue := gfx.DecodeQueue {
			max_bytes = 2 * SIZE,
		}
		for _ in 0 ..< 2 {
			images: [40]gfx.ImageDecode
			for &image, i in images {
				image = {
					data  = ppm(i),
					bytes = SIZE,
				}
				if i == 7 do image.data = corrupt
				if i == 8 do image.data = transparent_tga
				if i == 9 do image.path = "no/such/image.png"
				if i == 20 do image.bytes = 100 * SIZE
				gfx.decode_add(&queue, &image, workers)
			}
			for &image, i in images {
				gfx.decode_wait(&queue, &image)
				{
					sync.guard(&queue.mutex)
					assert(queue.bytes <= queue.max_bytes || (i == 20 && queue.bytes == image.bytes))
				}
				if i == 7 || i == 9 {
					assert(image.image.data == nil && image.image.failure != nil)
				} else if i == 8 {
					assert(image.image.width == WIDTH && image.image.height == HEIGHT && image.image.transparent)
				} else {
					assert(image.image.width == WIDTH && image.image.height == HEIGHT)
					pixels := image.image.data.(gfx.Rgba8Pixels)
					assert(pixels[0].r == u8(i) && pixels[WIDTH * HEIGHT - 1].b == u8(i))
					assert(pixels[WIDTH * HEIGHT - 1].a == 255 && !image.image.transparent)
				}
				gfx.decode_release(&queue, &image)
			}
			gfx.decode_stop(&queue)
		}
	}
}

check_image_compress :: proc() {
	BLACK, WHITE :: [4]u8{0, 0, 0, 0}, [4]u8{255, 255, 255, 255}
	STRIPES :: [8][4]u8{BLACK, WHITE, BLACK, WHITE, BLACK, WHITE, BLACK, WHITE}
	data, color := STRIPES, STRIPES
	gfx.mip_halve_in_place(data[:], 4, 2, false)
	assert(data[0] == {128, 128, 128, 128} && data[1] == data[0])
	gfx.mip_halve_in_place(color[:], 4, 2, true)
	assert(color[0] == {188, 188, 188, 128} && color[1] == color[0], "colors must be averaged as light, alpha as it is")
	odd := [3][4]u8{BLACK, {9, 9, 9, 9}, WHITE}
	gfx.mip_halve_in_place(odd[:], 3, 1, false)
	assert(odd[0] == {9, 9, 9, 9})

	WIDTH, HEIGHT :: 13, 6
	assert(gfx.mip_level_count(WIDTH, HEIGHT) == 4 && gfx.mip_level_count(1, 1) == 1)
	assert(gfx.bc7_chain_bytes(WIDTH, HEIGHT) == (4 * 2 + 2 + 1 + 1) * gfx.BC7_BLOCK_SIZE)
	pixels: [WIDTH * HEIGHT][4]u8
	for &pixel, i in pixels do pixel = {u8(i % WIDTH * 10), u8(i / WIDTH * 20), 90, 255}
	blocks := gfx.bc7_compress_chain(pixels[:], WIDTH, HEIGHT, true)
	defer gfx.image_data_free(blocks)
	assert(len(blocks) == gfx.bc7_chain_bytes(WIDTH, HEIGHT))
	for y in 0 ..< HEIGHT do for x in 0 ..< WIDTH {
		block: [16]u8
		texels: [16][4]u8
		copy(block[:], ([]byte)(blocks)[(y / 4 * 4 + x / 4) * gfx.BC7_BLOCK_SIZE:])
		assert(basisu.bc7_unpack(&block, &texels))
		for channel, c in texels[y % 4 * 4 + x % 4] {
			assert(abs(int(channel) - int(pixels[y * WIDTH + x][c])) <= 8)
		}
	}
}

check_compressed_image_cache :: proc() {
	root, root_err := os.make_directory_temp("", "veil-textures", context.temp_allocator)
	assert(root_err == nil)
	defer os.remove_all(root)
	dir := fmt.tprintf("%s/textures", root)
	image := transmute([]byte)string("P6 2 1 255\nabcxyz")

	load :: proc(image: []byte, srgb: bool, dir: Maybe(string)) -> (gfx.Bc7Blocks, os.Error) {
		img := gfx.compressed_image_load(nil, image, srgb, dir)
		assert(img.failure == nil && img.width == 2 && img.height == 1 && !img.transparent)
		blocks := img.data.(gfx.Bc7Blocks)
		assert(len(blocks) == gfx.bc7_chain_bytes(2, 1))
		return blocks, img.cache_error
	}
	entries :: proc(dir: string) -> []os.File_Info {
		files, err := os.read_all_directory_by_path(dir, context.temp_allocator)
		assert(err == nil)
		return files
	}

	first, first_error := load(image, false, dir)
	defer gfx.image_data_free(first)
	assert(first_error == nil && len(entries(dir)) == 1)
	saved := entries(dir)[0]
	assert(len(saved.name) == 64 + len(".bc7"))
	good, read_err := os.read_entire_file(saved.fullpath, context.temp_allocator)
	assert(read_err == nil)

	again, _ := load(image, false, dir)
	defer gfx.image_data_free(again)
	assert(slice.equal(again, first))
	assert(entries(dir)[0].modification_time == saved.modification_time, "a hit must not write the entry again")

	for damage in 0 ..< 4 {
		bad := slice.clone(good, context.temp_allocator)
		switch damage {
		case 0:
			bad[len(bad) - 1] ~= 1
		case 1:
			bad[8] ~= 1
		case 2:
			bad = bad[:len(bad) - gfx.BC7_BLOCK_SIZE]
		case 3:
			bad = nil
		}
		assert(os.write_entire_file(saved.fullpath, bad) == nil)
		repaired, _ := load(image, false, dir)
		defer gfx.image_data_free(repaired)
		assert(slice.equal(repaired, first))
		now, err := os.read_entire_file(saved.fullpath, context.temp_allocator)
		assert(err == nil && slice.equal(now, good), "a damaged entry must be replaced")
	}

	color, _ := load(image, true, dir)
	defer gfx.image_data_free(color)
	assert(len(entries(dir)) == 2, "colors and data average differently, so they need their own entries")

	uncached, _ := load(image, false, nil)
	defer gfx.image_data_free(uncached)
	unwritable, unwritable_error := load(image, false, saved.fullpath)
	defer gfx.image_data_free(unwritable)
	assert(unwritable_error != nil && slice.equal(unwritable, first))

	broken := gfx.compressed_image_load(nil, transmute([]byte)string("not an image"), false, dir)
	missing := gfx.compressed_image_load("no/such/image.png", nil, false, dir)
	assert(broken.failure != nil && broken.data == nil && missing.failure != nil && missing.data == nil)
	assert(len(entries(dir)) == 2)
}

check_compressed_image_freed_by_another_allocator :: proc() {
	image := transmute([]byte)string("P6 2 1 255\nabcxyz")
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	context.allocator = mem.tracking_allocator(&tracking)

	queue := gfx.DecodeQueue {
		max_bytes = 8,
	}
	images: [10]gfx.ImageDecode
	for &decode in images {
		decode = {
			data     = image,
			bytes    = 8,
			compress = true,
		}
		gfx.decode_add(&queue, &decode, 4)
	}
	for &decode in images {
		gfx.decode_wait(&queue, &decode)
		assert(len(decode.image.data.(gfx.Bc7Blocks)) == gfx.bc7_chain_bytes(2, 1))
		gfx.decode_release(&queue, &decode)
	}
	gfx.decode_stop(&queue)
}

check_image_cancel :: proc() {
	pixel := transmute([]byte)string("P6 1 1 255\nabc")
	for workers in ([]int{0, 1, 8}) {
		queue := gfx.DecodeQueue {
			max_bytes = 4,
		}
		images: [20]gfx.ImageDecode
		for &image in images {
			image = {
				data  = pixel,
				bytes = 4,
			}
			gfx.decode_add(&queue, &image, workers)
		}
		// No worker can have started these: there is only room for the first.
		for &image in images[10:] do gfx.decode_cancel(&queue, &image)
		for &image, i in images {
			for !gfx.decode_ready(&queue, &image) do thread.yield()
			assert((image.image.data != nil) == (i < 10))
			gfx.decode_release(&queue, &image)
		}
		gfx.decode_stop(&queue)
	}
}

check_texture_stand_ins :: proc() {
	ts: gfx.TextureSystem
	ts.textures = handles.pool_init(16, gfx.Texture, context.temp_allocator)
	for &handle in ts.defaults do handle = handles.pool_alloc(&ts.textures, gfx.Texture{})
	file := handles.pool_alloc(&ts.textures, gfx.Texture{flags = {.Loading}})
	material := gfx.Material {
		base_color_texture         = file,
		metallic_roughness_texture = file,
		normal_map_texture         = file,
		occlusion_texture          = file,
		emissive_texture           = file,
		emissive                   = {1, 2, 3},
	}

	loading := gfx.material_to_gpu(&ts, material)
	assert(loading.base_color_texture == gfx.texture_index(ts.defaults[.White]))
	assert(loading.metallic_roughness_texture == gfx.texture_index(ts.defaults[.Metallic_Roughness]))
	assert(loading.normal_map_texture == gfx.texture_index(ts.defaults[.Flat_Normal]))
	assert(loading.occlusion_texture == gfx.texture_index(ts.defaults[.Occlusion]))
	assert(loading.emissive == {}, "a texture that is still loading must not glow")

	handles.pool_get(&ts.textures, file).flags = {}
	loaded := gfx.material_to_gpu(&ts, material)
	index := gfx.texture_index(file)
	assert(loaded.base_color_texture == index && loaded.metallic_roughness_texture == index)
	assert(loaded.normal_map_texture == index && loaded.occlusion_texture == index && loaded.emissive_texture == index)
	assert(loaded.emissive == {1, 2, 3, 0})
}
