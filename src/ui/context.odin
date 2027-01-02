package ui

import "base:runtime"
import "core:math"
import "core:mem/virtual"

import "../draw"
import "../input"
import txt "../text"

WAKE_NEVER :: math.INF_F64

@(private = "file")
KEEP_BUILDS :: 2

Measure :: struct {
	data:    rawptr,
	measure: proc(data: rawptr, str: string, p: txt.Params, spans: []txt.Span) -> Vec2,
}

Frame_In :: struct {
	events:         []input.Event,
	size:           Vec2,
	scale:          f32,
	now:            f64,
	window_active:  bool,
	theme:          ^Theme,
	reduce_motion:  bool,
	caret_blink_ms: u32,
	again:          bool,
}

Region_Rect :: struct {
	region: Region,
	rect:   Rect,
}

Frame_Out :: struct {
	animating:     bool,
	ambient:       bool,
	rebuild:       bool,
	wake_at:       f64,
	cursor:        input.Cursor,
	ime_rect:      Maybe(Rect),
	drag_begin:    Maybe(Id),
	caption:       []Region_Rect,
	tree:          ^Semantic_Tree,
	boxes:         int,
	duplicate_ids: int,
}

@(private)
Data_Key :: struct {
	id:   Id,
	type: typeid,
}

@(private)
Data :: struct {
	ptr:   rawptr,
	built: u64,
}

Context :: struct {
	text:            ^txt.System,
	measure:         Measure,
	clipboard:       Clipboard,
	theme:           ^Theme,
	scale:           f32,
	now:             f64,
	allocator:       runtime.Allocator,
	heap:            runtime.Allocator,
	mouse:           Vec2,
	mouse_moved:     bool,
	focus:           Id,
	focus_ring:      bool,
	frame:           Frame_In,
	list:            ^draw.List,
	build:           u64,
	arenas:          [2]virtual.Arena,
	root:            ^Box,
	stack:           [dynamic]^Box,
	roots:           [dynamic]Root,
	live:            map[Id]^Box,
	states:          map[Id]^State,
	channels:        map[Channel_Key]Channel,
	store:           map[Data_Key]Data,
	layers:          map[Id]^Layer_State,
	overlays:        [dynamic]Overlay,
	dismissals:      [dynamic]Dismissal,
	seq:             u64,
	hits:            [dynamic]Hit,
	stops:           [dynamic]Tab_Stop,
	chain:           [dynamic]Id,
	queue:           [dynamic]Queued_Input,
	text_runs:       [dynamic]Text_Run,
	tree:            ^Semantic_Tree,
	routing:         bool,
	animating:       bool,
	ambient:         bool,
	rebuild:         bool,
	wake_at:         f64,
	box_count:       int,
	duplicate_ids:   int,
	scaling:         int,
	discarded:       bool,
	has_caption:     bool,
	mouse_inside:    bool,
	hot:             Id,
	press:           Press,
	drag_from:       Vec2,
	drag_begin:      Id,
	last_press:      Id,
	clicks_before:   u8,
	context_press:   Id,
	middle_press:    Id,
	key_press:       Id,
	swallow_text:    bool,
	focus_asked:     u64,
	reveal:          Id,
	drop_active:     bool,
	drop_target:     Id,
	drop_formats:    input.Drop_Formats,
	wheel_owner:     Id,
	wheel_until:     f64,
	ime_box:         ^Box,
	ime_caret:       Rect,
	ime_cancel:      bool,
	caret_epoch:     f64,
	cursor_override: Maybe(input.Cursor),
	tip_build:       u64,
	tip_warm_until:  f64,
}

init :: proc(c: ^Context, text_system: ^txt.System) {
	c^ = {}
	c.heap = context.allocator
	c.stack.allocator = c.heap
	c.roots.allocator = c.heap
	c.live.allocator = c.heap
	c.states.allocator = c.heap
	c.channels.allocator = c.heap
	c.store.allocator = c.heap
	c.layers.allocator = c.heap
	c.overlays.allocator = c.heap
	c.dismissals.allocator = c.heap
	c.hits.allocator = c.heap
	c.stops.allocator = c.heap
	c.chain.allocator = c.heap
	c.queue.allocator = c.heap
	c.text_runs.allocator = c.heap
	c.text = text_system
	c.measure = {text_system, measure_layout}
	c.wake_at = WAKE_NEVER
	for &arena in c.arenas {
		err := virtual.arena_init_growing(&arena)
		assert(err == nil, "ui: could not reserve the frame arena")
	}
}

destroy :: proc(c: ^Context) {
	for _, state in c.states do free(state, c.heap)
	for _, entry in c.store do free(entry.ptr, c.heap)
	for _, state in c.layers {
		delete(state.prims)
		free(state, c.heap)
	}
	delete(c.stack)
	delete(c.roots)
	delete(c.live)
	delete(c.states)
	delete(c.channels)
	delete(c.store)
	delete(c.layers)
	delete(c.overlays)
	delete(c.dismissals)
	delete(c.hits)
	delete(c.stops)
	delete(c.chain)
	delete(c.queue)
	delete(c.text_runs)
	for &arena in c.arenas do virtual.arena_destroy(&arena)
	c^ = {}
}

begin :: proc(c: ^Context, frame: Frame_In, list: ^draw.List) {
	assert(frame.theme != nil, "ui: a frame needs a theme")
	assert(len(c.stack) == 0, "ui: begin called twice without end")
	c.frame = frame
	c.theme = frame.theme
	c.scale = frame.scale if frame.scale > 0 else 1
	c.now = frame.now
	c.list = list
	c.build += 1
	arena := &c.arenas[c.build % 2]
	virtual.arena_free_all(arena)
	c.allocator = virtual.arena_allocator(arena)
	clear(&c.roots)
	clear(&c.live)
	clear(&c.text_runs)
	for i := len(c.dismissals) - 1; i >= 0; i -= 1 {
		if c.dismissals[i].build < c.build do unordered_remove(&c.dismissals, i)
	}
	c.animating = false
	c.ambient = false
	c.rebuild = false
	c.wake_at = WAKE_NEVER
	c.box_count = 0
	c.duplicate_ids = 0
	c.scaling = 0
	c.mouse_moved = false
	c.drag_from = c.mouse
	c.drag_begin = 0
	c.ime_box = nil
	c.cursor_override = nil
	for _, s in c.states {
		s.now = s.next
		s.next = {}
	}
	draw.list_reset(list, {0, 0, frame.size.x, frame.size.y})
	tooltip_warm(c)
	events_route(c, frame.events)

	c.root = box_new(c, 0, {}, nil)
	c.root.width = fill()
	c.root.height = fill()
	push(c, c.root)
}

end :: proc(c: ^Context) -> (out: Frame_Out) {
	assert(len(c.stack) == 1, "ui: a box was pushed and never popped")
	clear(&c.stack)
	overlays_prune(c)
	clear(&c.hits)
	clear(&c.stops)
	c.has_caption = false
	c.tree = frame_new(c, Semantic_Tree)
	c.tree.nodes.allocator = c.allocator

	roots_layout(c)
	if b, live := c.live[c.reveal]; live do scroll_reveal_box(c, b)
	c.reveal = 0
	roots_emit(c)

	overlay_escape(c)
	key_context_menu(c)
	queue_settle(c)
	focus_settle(c)
	if id := press_id(c); id != 0 {
		if s, found := c.states[id]; !found || s.built != c.build do c.press = {}
	}
	if hover_update(c) do c.rebuild = true
	evict(c)

	out = {
		animating     = c.animating,
		ambient       = c.ambient,
		rebuild       = c.rebuild,
		wake_at       = c.wake_at,
		cursor        = cursor_wanted(c),
		caption       = caption_rects(c),
		tree          = c.tree,
		boxes         = c.box_count,
		duplicate_ids = c.duplicate_ids,
	}
	if c.drag_begin != 0 do out.drag_begin = c.drag_begin
	if b := c.ime_box; b != nil && b.id == c.focus && c.frame.window_active {
		out.ime_rect = Rect{b.rect.x + c.ime_caret.x, b.rect.y + c.ime_caret.y, c.ime_caret.w, c.ime_caret.h}
	}
	// One frame with no caret detaches the input method, so its composition can't land in the next field.
	if c.ime_cancel && !c.rebuild {
		c.ime_cancel = false
		out.ime_rect = nil
		out.animating = true
	}
	return
}

data :: proc(c: ^Context, id: Id, $T: typeid) -> ^T {
	key := Data_Key{id, T}
	entry, found := &c.store[key]
	if found {
		entry.built = c.build
		return (^T)(entry.ptr)
	}
	ptr := new(T, c.heap)
	c.store[key] = {ptr, c.build}
	return ptr
}

@(private)
state_ensure :: proc(c: ^Context, id: Id) -> ^State {
	if s, found := c.states[id]; found do return s
	s := new(State, c.heap)
	s.id = id
	s.built = c.build
	c.states[id] = s
	return s
}

@(private)
state_touch :: proc(c: ^Context, id: Id) -> ^State {
	s := state_ensure(c, id)
	s.built = c.build
	return s
}

@(private = "file")
measure_layout :: proc(data: rawptr, str: string, p: txt.Params, spans: []txt.Span) -> Vec2 {
	return txt.layout((^txt.System)(data), str, p, spans).size
}

@(private = "file")
cursor_wanted :: proc(c: ^Context) -> input.Cursor {
	if cursor, set := c.cursor_override.?; set do return cursor
	if s, found := c.states[press_id(c)]; found {
		if cursor, set := s.cursor.?; set do return cursor
	}
	for id in c.chain {
		s, found := c.states[id]
		if !found do continue
		if cursor, set := s.cursor.?; set && !s.disabled do return cursor
	}
	return .Arrow
}

@(private = "file")
caption_rects :: proc(c: ^Context) -> []Region_Rect {
	if !c.has_caption do return nil
	captions := make([dynamic]Rect, c.allocator)
	for h in c.hits do if h.region == .Caption do append(&captions, h.visible)
	out := make([dynamic]Region_Rect, c.allocator)
	for h in c.hits {
		if rect_empty(h.visible) do continue
		region := h.region
		if region == .None {
			if h.flags & INTERACTIVE == {} || !over_caption(captions[:], h.visible) do continue
			region = .Client
		}
		append(&out, Region_Rect{region, h.visible})
	}
	return out[:]
}

@(private = "file")
over_caption :: proc(captions: []Rect, r: Rect) -> bool {
	for caption in captions do if !rect_empty(rect_intersect(caption, r)) do return true
	return false
}

@(private = "file")
evict :: proc(c: ^Context) {
	stale := make([dynamic]Id, c.allocator)
	for id, s in c.states {
		if s.built + KEEP_BUILDS < c.build && !s.scroll.used do append(&stale, id)
	}
	for id in stale {
		free(c.states[id], c.heap)
		delete_key(&c.states, id)
	}
	quiet := make([dynamic]Channel_Key, c.allocator)
	for key, entry in c.channels do if entry.built + KEEP_BUILDS < c.build do append(&quiet, key)
	for key in quiet do delete_key(&c.channels, key)
	unused := make([dynamic]Data_Key, c.allocator)
	for key, entry in c.store do if entry.built + KEEP_BUILDS < c.build do append(&unused, key)
	for key in unused {
		free(c.store[key].ptr, c.heap)
		delete_key(&c.store, key)
	}
}
