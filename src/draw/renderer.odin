package draw

import "core:hash/xxhash"
import "core:math"
import "core:slice"

import "../graphics/backend"
import txt "../text"

DRAW2D_SPV :: #load("draw2d.spv", []u32)

DEFAULT_MAX_TEXTURES :: 4096
DEFAULT_STAGING_BYTES :: 8 * 1024 * 1024
DEFAULT_UPLOAD_BUDGET :: 8 * 1024 * 1024
DEFAULT_CREATES_BUDGET :: 32

@(private)
MIN_PRIM_CAPACITY :: 1024

@(private)
MAX_TEXTURE_SLOTS :: 0xFFFF

Slot_Range :: struct {
	first, count: u32,
}

Renderer_Desc :: struct {
	ctx:            ^backend.Context,
	text:           ^txt.System,
	target_format:  backend.Format,
	shared:         Maybe(Slot_Range),
	shader:         []u32,
	max_textures:   u32,
	staging_bytes:  int,
	upload_budget:  int,
	creates_budget: int,
	grayscale:      bool,
}

Render_Result :: struct {
	prims:           int,
	uploads_pending: bool,
	uploaded_bytes:  int,
	created:         int,
	hash:            u64,
}

@(private)
Pipeline_Set :: struct {
	single: backend.Pipeline,
	dual:   backend.Pipeline,
	made:   bool,
}

Renderer :: struct {
	ctx:            ^backend.Context,
	text:           ^txt.System,
	shader:         backend.Shader,
	pipelines:      [backend.Format]Pipeline_Set,
	dual:           bool,
	sampler:        backend.Sampler,
	first_slot:     u32,
	slots:          []Texture_Slot,
	free:           [dynamic]u32,
	pending:        [dynamic]u32,
	retiring:       [dynamic]u32,
	touched:        [dynamic]u32,
	uploads:        [dynamic]Upload,
	atlas_uploads:  [dynamic]Upload,
	atlas:          [dynamic]Texture,
	prims:          [backend.MAX_FRAMES_IN_FLIGHT]backend.Buffer(Prim),
	prim_capacity:  [backend.MAX_FRAMES_IN_FLIGHT]int,
	staging:        [backend.MAX_FRAMES_IN_FLIGHT]backend.Buffer(u8),
	staging_bytes:  int,
	staging_used:   int,
	upload_budget:  int,
	creates_budget: int,
	epoch:          u64,
	live:           u32,
	bytes:          int,
	queued_bytes:   int,
}

renderer_init :: proc(r: ^Renderer, desc: Renderer_Desc) -> bool {
	ctx := desc.ctx
	if ctx == nil do return false
	r^ = {}
	r.ctx = ctx
	r.text = desc.text
	r.dual = backend.limits(ctx).dual_source_blend && !desc.grayscale
	r.staging_bytes = desc.staging_bytes if desc.staging_bytes > 0 else DEFAULT_STAGING_BYTES
	r.upload_budget = desc.upload_budget if desc.upload_budget > 0 else DEFAULT_UPLOAD_BUDGET
	r.creates_budget = desc.creates_budget if desc.creates_budget > 0 else DEFAULT_CREATES_BUDGET

	// Slot 0 is the blank texture, then one slot for each glyph page, then the app's textures.
	first := 1 + (u32(r.text.atlas.max_pages) if r.text != nil else 0)
	count: u32
	if shared, is_shared := desc.shared.?; is_shared {
		if shared.count < first || shared.count > MAX_TEXTURE_SLOTS do return false
		r.first_slot = shared.first
		count = shared.count
	} else {
		limit := min(backend.limits(ctx).max_bindless_textures_per_stage, MAX_TEXTURE_SLOTS)
		// bindless_init adds a cube and two depth maps, which count towards the same limit.
		if limit <= first + 3 do return false
		limit -= 3
		count = first + min(desc.max_textures if desc.max_textures > 0 else DEFAULT_MAX_TEXTURES, limit - first)
		backend.bindless_init(ctx, {texture_count = count, sampler_count = 1, cube_count = 1, storage_count = 1})

		sampler_desc := backend.sampler_desc_default()
		sampler_desc.max_lod = backend.LOD_CLAMP_NONE
		r.sampler = backend.sampler_create(ctx, sampler_desc)
		backend.bindless_write_sampler(ctx, 0, r.sampler)
	}

	code := desc.shader if len(desc.shader) > 0 else DRAW2D_SPV
	r.shader = backend.shader_create(
		ctx,
		{
			code = slice.to_bytes(code),
			entry_points = {{"vertex_main", .Vertex}, {"fragment_main", .Fragment}, {"fragment_dual", .Fragment}},
		},
	)

	r.slots = make([]Texture_Slot, count)
	reserve(&r.free, int(count - first))
	for index := count - 1; index >= first; index -= 1 do append(&r.free, index)
	r.slots[0] = {
		desc   = {1, 1, 1},
		state  = .Pending,
		listed = true,
	}
	append(&r.pending, 0)

	for i in 0 ..< backend.MAX_FRAMES_IN_FLIGHT {
		r.staging[i] = backend.buffer_create(u8, ctx, r.staging_bytes, {.Transfer_Src}, .Upload)
	}
	pipelines_for(r, desc.target_format if desc.target_format != .Undefined else .Bgra8_Unorm)
	return true
}

renderer_destroy :: proc(r: ^Renderer) {
	ctx := r.ctx
	if ctx == nil do return
	backend.device_wait_idle(ctx)
	for &slot in r.slots {
		if slot.image != {} do backend.image_destroy(ctx, slot.image)
	}
	for u in r.uploads do pixels_release(u.pixels)
	for u in r.atlas_uploads do pixels_release(u.pixels)
	for i in 0 ..< backend.MAX_FRAMES_IN_FLIGHT {
		if r.prim_capacity[i] > 0 do backend.buffer_destroy(ctx, r.prims[i])
		backend.buffer_destroy(ctx, r.staging[i])
	}
	for set in r.pipelines {
		if !set.made do continue
		backend.pipeline_destroy(ctx, set.single)
		if r.dual do backend.pipeline_destroy(ctx, set.dual)
	}
	backend.shader_destroy(ctx, r.shader)
	if r.sampler != {} do backend.sampler_destroy(ctx, r.sampler)
	delete(r.slots)
	delete(r.free)
	delete(r.pending)
	delete(r.retiring)
	delete(r.touched)
	delete(r.uploads)
	delete(r.atlas_uploads)
	delete(r.atlas)
	r^ = {}
}

render :: proc(
	r: ^Renderer,
	cmd: backend.CommandBuffer,
	target: backend.Image,
	list: ^List,
	clear: Maybe(Color),
	gamma: txt.Gamma,
	content: Maybe(u64) = nil,
) -> (
	result: Render_Result,
) {
	ctx := r.ctx
	r.staging_used = 0
	slots_retire(r)
	atlas_sync(r, cmd)
	result.created = slots_create_pending(r, cmd)
	result.uploaded_bytes = uploads_record(r, cmd, &r.atlas_uploads, NO_BUDGET)
	result.uploaded_bytes += uploads_record(r, cmd, &r.uploads, r.upload_budget)
	slots_finish(r, cmd)

	count, prims := prims_write(r, list)
	extent := backend.image_desc(ctx, target).extent
	set := pipelines_for(r, backend.image_desc(ctx, target).format)

	backend.image_barrier(cmd, target, .Color_Write, backend.ImageAspectFlags{.Color})
	color, clears := clear.?
	pass := backend.begin_render_pass(
		cmd,
		{color = {image = target}, clear_color = clear_value(color), load_op = .Clear if clears else .Load},
	)
	if count > 0 {
		backend.pipeline_bind(pass, set.dual if r.dual else set.single)
		push := DrawPushConstants {
			prims              = prims,
			viewport           = {f32(extent.width), f32(extent.height)},
			gamma_ratios       = gamma_ratios(gamma.gamma),
			enhanced_contrast  = gamma.enhanced_contrast,
			grayscale_contrast = gamma.grayscale_enhanced_contrast,
			cleartype_level    = gamma.cleartype_level,
			bgr                = 1 if gamma.bgr else 0,
		}
		backend.pipeline_push(pass, &push)
		backend.cmd_draw(pass, 6, u32(count))
	}
	backend.end_render_pass(pass)
	if r.text != nil do txt.frame_end(r.text)

	result.prims = count
	result.uploads_pending = uploads_queued(r)
	result.hash = frame_hash(r, content.? or_else list_hash(list), extent.width, extent.height, clear, gamma)
	return
}

frame_hash :: proc(r: ^Renderer, content: u64, width, height: u32, clear: Maybe(Color), gamma: txt.Gamma) -> u64 {
	color, clears := clear.?
	key := [?]u32 {
		u32(content),
		u32(content >> 32),
		u32(r.epoch),
		u32(r.epoch >> 32),
		width,
		height,
		transmute(u32)color,
		u32(clears),
		transmute(u32)gamma.gamma,
		transmute(u32)gamma.enhanced_contrast,
		transmute(u32)gamma.grayscale_enhanced_contrast,
		transmute(u32)gamma.cleartype_level,
		u32(gamma.bgr),
	}
	return xxhash.XXH3_64_default(slice.to_bytes(key[:]))
}

render_needed :: proc(
	r: ^Renderer,
	list: ^List,
	width, height: u32,
	clear: Maybe(Color),
	gamma: txt.Gamma,
	last: u64,
	content: Maybe(u64) = nil,
) -> (
	hash: u64,
	needed: bool,
) {
	hash = frame_hash(r, content.? or_else list_hash(list), width, height, clear, gamma)
	return hash, hash != last || uploads_queued(r)
}

uploads_queued :: proc(r: ^Renderer) -> bool {
	if len(r.uploads) > 0 || len(r.atlas_uploads) > 0 do return true
	for index in r.pending {
		if r.slots[index].state == .Pending do return true
	}
	if r.text == nil do return false
	if txt.atlas_page_count(r.text) > len(r.atlas) do return true
	for page in r.text.atlas.pages {
		if page.dirty[2] > page.dirty[0] && page.dirty[3] > page.dirty[1] do return true
	}
	return false
}

atlas_texture :: proc(r: ^Renderer, page: int) -> (Texture, bool) {
	if page < 0 || page >= len(r.atlas) do return {}, false
	return r.atlas[page], true
}

@(private = "file")
GAMMA_TARGET_RATIOS := [13][4]f32 {
	{0.0000 / 4, 0.0000 / 4, 0.0000 / 4, 0.0000 / 4},
	{0.0166 / 4, -0.0807 / 4, 0.2227 / 4, -0.0751 / 4},
	{0.0350 / 4, -0.1760 / 4, 0.4325 / 4, -0.1370 / 4},
	{0.0543 / 4, -0.2821 / 4, 0.6302 / 4, -0.1876 / 4},
	{0.0739 / 4, -0.3963 / 4, 0.8167 / 4, -0.2287 / 4},
	{0.0933 / 4, -0.5161 / 4, 0.9926 / 4, -0.2616 / 4},
	{0.1121 / 4, -0.6395 / 4, 1.1588 / 4, -0.2877 / 4},
	{0.1300 / 4, -0.7649 / 4, 1.3159 / 4, -0.3080 / 4},
	{0.1469 / 4, -0.8911 / 4, 1.4644 / 4, -0.3234 / 4},
	{0.1627 / 4, -1.0170 / 4, 1.6051 / 4, -0.3347 / 4},
	{0.1773 / 4, -1.1420 / 4, 1.7385 / 4, -0.3426 / 4},
	{0.1908 / 4, -1.2652 / 4, 1.8650 / 4, -0.3476 / 4},
	{0.2031 / 4, -1.3864 / 4, 1.9851 / 4, -0.3501 / 4},
}

gamma_ratios :: proc(gamma: f32) -> Vec4 {
	NORM13 :: f32(f64(0x10000) / (255 * 255) * 4)
	NORM24 :: f32(f64(0x100) / 255 * 4)
	index := int(math.round((clamp(gamma, 1, 2.2) - 1) / 0.1))
	ratios := GAMMA_TARGET_RATIOS[index]
	return {NORM13 * ratios[0], NORM24 * ratios[1], NORM13 * ratios[2], NORM24 * ratios[3]}
}

@(private = "file")
clear_value :: proc(c: Color) -> [4]f32 {
	a := f32(c[3]) / 255
	return {f32(c[0]) / 255 * a, f32(c[1]) / 255 * a, f32(c[2]) / 255 * a, a}
}

@(private = "file")
pipelines_for :: proc(r: ^Renderer, format: backend.Format) -> Pipeline_Set {
	set := &r.pipelines[format]
	if set.made do return set^
	attachments := backend.AttachmentLayout {
		color_count = 1,
		samples     = 1,
	}
	attachments.color[0] = format
	set.single = backend.pipeline_create(
		r.ctx,
		{attachments = attachments, cull = .None, blend = .Premultiplied},
		{{r.shader, "vertex_main"}, {r.shader, "fragment_main"}},
	)
	if r.dual {
		set.dual = backend.pipeline_create(
			r.ctx,
			{attachments = attachments, cull = .None, blend = .Dual_Source},
			{{r.shader, "vertex_main"}, {r.shader, "fragment_dual"}},
		)
	}
	set.made = true
	return set^
}

@(private = "file")
atlas_sync :: proc(r: ^Renderer, cmd: backend.CommandBuffer) {
	if r.text == nil do return
	size := u32(txt.atlas_page_size(r.text))
	for len(r.atlas) < txt.atlas_page_count(r.text) {
		index := 1 + u32(len(r.atlas))
		append(&r.atlas, slot_open(r, index, {size, size, 1}))
		slot_create_image(r, cmd, index)
	}
	for d in txt.atlas_dirty(r.text) {
		if d.page >= len(r.atlas) do continue
		t := r.atlas[d.page]
		slot, ok := live_slot(r, t)
		if !ok do continue
		pixels := txt.atlas_page_pixels(r.text, d.page)
		start := (int(d.y) * int(size) + int(d.x)) * TEXEL_BYTES
		px := Pixels {
			data   = pixels[start:],
			width  = u32(d.width),
			height = u32(d.height),
			x      = u32(d.x),
			y      = u32(d.y),
			stride = size * TEXEL_BYTES,
		}
		enqueue(r, &r.atlas_uploads, t, slot, px)
	}
}

@(private = "file")
resolve :: proc(r: ^Renderer, p: Prim) -> TextureIndex {
	#partial switch p.kind {
	case .Rect, .Shadow, .Arc:
		return 0
	}
	ref := u32(p.texture)
	if ref & ATLAS_REF != 0 {
		page := int(ref & REF_INDEX_MASK)
		if page >= len(r.atlas) do return 0
		ref = u32(texture_ref(r.atlas[page]))
	}
	index := ref & REF_INDEX_MASK
	if index == 0 || index >= u32(len(r.slots)) do return 0
	slot := &r.slots[index]
	if slot.state != .Live || slot.generation != ref >> 16 do return 0
	return TextureIndex(index)
}

@(private = "file")
prims_write :: proc(r: ^Renderer, list: ^List) -> (count: int, address: backend.GPUPtr(Prim)) {
	count = list_count(list)
	if count == 0 do return
	ctx := r.ctx
	frame := backend.frame_slot(ctx)
	if count > r.prim_capacity[frame] {
		if r.prim_capacity[frame] > 0 do backend.buffer_destroy(ctx, r.prims[frame])
		capacity := MIN_PRIM_CAPACITY
		for capacity < count do capacity *= 2
		r.prims[frame] = backend.buffer_create(Prim, ctx, capacity, {.Storage}, .Shared)
		r.prim_capacity[frame] = capacity
	}
	dst := backend.buffer_map_write(ctx, r.prims[frame], 0, count)
	i := 0
	for layer in list.prims {
		for p in layer {
			dst[i] = p
			dst[i].texture = TextureIndex(r.first_slot) + resolve(r, p)
			i += 1
		}
	}
	return count, backend.buffer_address(ctx, r.prims[frame])
}
