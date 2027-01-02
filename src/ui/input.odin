package ui

import "../input"

@(private = "file")
TOOLTIP_DELAY :: 0.5

@(private = "file")
TOOLTIP_WARM :: 0.4

@(private = "file")
CARET_BLINK_DEFAULT_MS :: 530

@(private)
PRESSABLE :: Flags{.Clickable, .Focusable, .Drag_Source}

@(private)
INTERACTIVE :: PRESSABLE + Flags{.Block, .Scroll_X, .Scroll_Y, .Wheel, .Drop_Target, .Context_Menu}

Signal :: struct {
	box:            ^Box,
	hovered:        bool,
	hot:            bool,
	down:           bool,
	pressed:        bool,
	released:       bool,
	clicked:        bool,
	double_clicked: bool,
	activated:      bool,
	middle_clicked: bool,
	context_at:     Maybe(Vec2),
	clicks:         u8,
	mods:           input.Mods,
	focused:        bool,
	focus_visible:  bool,
	focus_gained:   bool,
	focus_lost:     bool,
	dragging:       bool,
	drag_started:   bool,
	drag_ended:     bool,
	drag_delta:     Vec2,
	drag_total:     Vec2,
	press_at:       Vec2,
	mouse:          Vec2,
	wheel:          Vec2,
	drop_over:      bool,
	dropped:        bool,
	drop_formats:   input.Drop_Formats,
	rect:           Rect,
	hot_t:          f32,
	down_t:         f32,
}

Queued_Input :: struct {
	event:     input.Event,
	focus:     Id,
	used:      bool,
	waits:     bool, // a shortcut wants it, but the focused text field chooses first
	again:     bool, // the field left it, so this build offers it to the shortcuts
	submitted: bool, // a text field submitted with it; a list it drives still activates
	scope:     Id, // the key_scope of the shortcut that wanted it
}

Input_Iter :: struct {
	ctx:   ^Context,
	focus: Id,
	index: int,
}

Clipboard :: struct {
	data:  rawptr,
	read:  proc(data: rawptr, allocator := context.temp_allocator) -> string,
	write: proc(data: rawptr, text: string) -> bool,
}

@(private)
Pulse :: struct {
	pressed:        bool,
	released:       bool,
	clicked:        bool,
	double_clicked: bool,
	activated:      bool,
	middle_clicked: bool,
	drag_started:   bool,
	drag_ended:     bool,
	dropped:        bool,
	context_at:     Maybe(Vec2),
	clicks:         u8,
	mods:           input.Mods,
	wheel:          Vec2,
}

@(private)
State :: struct {
	id:           Id,
	parent:       Id,
	owner:        Id,
	flags:        Flags,
	disabled:     bool,
	cursor:       Maybe(input.Cursor),
	rect:         Rect,
	visible:      Rect,
	built:        u64,
	hover_at:     f64,
	focus_at:     f64,
	tip_muted:    bool,
	tip_shown:    bool,
	hot:          Track,
	down:         Track,
	ring:         Track,
	scroll:       Scroll,
	now, next:    Pulse,
	signal_build: u64,
	focus_seen:   bool,
	focus_before: bool,
}

@(private)
Hit :: struct {
	id:      Id,
	parent:  int,
	owner:   Id,
	flags:   Flags,
	rect:    Rect,
	visible: Rect,
	region:  Region,
}

@(private)
Tab_Stop :: struct {
	id:    Id,
	owner: Id,
	tab:   bool,
}

// Idle keeps the last press origin so the release frame can still report it.
// A union's zero value is nil, which is also idle.
@(private)
Press_Idle :: struct {
	at: Vec2,
}

@(private)
Press_Held :: struct {
	id:        Id,
	button:    input.Mouse_Button,
	at:        Vec2,
	threshold: f32,
}

@(private)
Press_Dragging :: struct {
	id:     Id,
	button: input.Mouse_Button,
	at:     Vec2,
}

@(private)
Press :: union {
	Press_Idle,
	Press_Held,
	Press_Dragging,
}

press_id :: proc(c: ^Context) -> Id {
	return press_target_id(c.press)
}

press_dragging :: proc(c: ^Context) -> bool {
	_, dragging := c.press.(Press_Dragging)
	return dragging
}

@(private)
press_target_id :: proc(press: Press) -> Id {
	switch p in press {
	case Press_Held:
		return p.id
	case Press_Dragging:
		return p.id
	case Press_Idle:
		return 0
	}
	return 0
}

@(private)
press_origin :: proc(press: Press) -> Vec2 {
	switch p in press {
	case Press_Idle:
		return p.at
	case Press_Held:
		return p.at
	case Press_Dragging:
		return p.at
	}
	return {}
}

@(private)
press_button :: proc(press: Press) -> input.Mouse_Button {
	switch p in press {
	case Press_Held:
		return p.button
	case Press_Dragging:
		return p.button
	case Press_Idle:
		return .Left
	}
	return .Left
}

@(private)
press_start :: proc(id: Id, button: input.Mouse_Button, at: Vec2, threshold: f32) -> Press {
	return Press_Held{id = id, button = button, at = at, threshold = threshold}
}

@(private)
press_moved :: proc(press: Press, pos: Vec2) -> (next: Press, started: bool) {
	held, ok := press.(Press_Held)
	if !ok do return press, false
	moved := pos - held.at
	if moved.x * moved.x + moved.y * moved.y < held.threshold * held.threshold do return press, false
	return Press_Dragging{id = held.id, button = held.button, at = held.at}, true
}

@(private)
press_released :: proc(press: Press) -> Press {
	return Press_Idle{at = press_origin(press)}
}

signal :: proc(c: ^Context, b: ^Box) -> (s: Signal) {
	s.box = b
	s.mouse = c.mouse
	if b.state == nil do return
	st := b.state
	s.rect = st.rect
	if st.signal_build != c.build {
		st.signal_build = c.build
		st.focus_before = st.focus_seen
		st.focus_seen = focus_held(c, b.id)
	}
	s.focused = c.focus == b.id
	s.focus_visible = s.focused && c.focus_ring && c.frame.window_active
	s.focus_gained = st.focus_seen && !st.focus_before
	s.focus_lost = !st.focus_seen && st.focus_before
	if b.disabled {
		s.hot_t = track_step(c, &st.hot, 0, HOVER_OUT)
		s.down_t = track_step(c, &st.down, 0, HOVER_OUT)
		return
	}

	p := st.now
	s.hovered = box_hovered(c, b.id)
	s.hot = s.hovered && c.hot == b.id
	s.pressed = p.pressed
	s.released = p.released
	s.clicked = p.clicked
	s.double_clicked = p.double_clicked
	s.activated = p.activated
	s.middle_clicked = p.middle_clicked
	s.context_at = p.context_at
	s.clicks = p.clicks
	s.mods = p.mods
	s.wheel = p.wheel
	s.drag_started = p.drag_started
	s.drag_ended = p.drag_ended
	s.dropped = p.dropped
	s.drop_over = c.drop_active && c.drop_target == b.id
	if s.drop_over || s.dropped do s.drop_formats = c.drop_formats
	held := press_id(c) == b.id
	s.down = (held && s.hovered) || c.key_press == b.id
	if held {
		s.dragging = press_dragging(c)
		s.press_at = press_origin(c.press)
		s.drag_delta = c.mouse - c.drag_from
		s.drag_total = c.mouse - s.press_at
	} else if p.pressed || p.released {
		s.press_at = press_origin(c.press)
		s.drag_total = c.mouse - s.press_at
	}
	hot := s.hovered || (held && press_button(c.press) == .Left)
	s.hot_t = track_step(c, &st.hot, 1 if hot else 0, HOVER_IN if hot else HOVER_OUT)
	s.down_t = track_step(c, &st.down, 1 if s.down else 0, HOVER_IN if s.down else HOVER_OUT)
	return
}

mouse_over :: proc(c: ^Context, id: Id) -> bool {
	return chain_has(c, id)
}

rect_of :: proc(c: ^Context, id: Id) -> (Rect, bool) {
	s, found := c.states[id]
	return s.rect if found else {}, found
}

is_within :: proc(c: ^Context, id, ancestor: Id) -> bool {
	for at := id; at != 0; {
		if at == ancestor do return true
		s, found := c.states[at]
		if !found do return false
		at = s.parent
	}
	return false
}

focus :: proc(c: ^Context, id: Id, ring := false) {
	if c.focus == id && c.focus_ring == ring do return
	focus_set(c, id, ring)
	c.focus_asked = c.build
	c.rebuild = true
}

focus_move :: proc(c: ^Context, within: Id, step: int, wrap := true) -> Id {
	inside := make([dynamic]Id, c.allocator)
	at := -1
	for stop in c.stops {
		if stop.id == within || !is_within(c, stop.id, within) do continue
		if stop.id == c.focus do at = len(inside)
		append(&inside, stop.id)
	}
	n := len(inside)
	if n == 0 do return c.focus
	next := at + step
	switch {
	case at < 0:
		next = 0 if step > 0 else n - 1
	case wrap:
		next = (next % n + n) % n
	case:
		next = clamp(next, 0, n - 1)
	}
	focus(c, inside[next], true)
	c.reveal = inside[next]
	return inside[next]
}

box_key :: proc(c: ^Context, b: ^Box, combo: input.Key_Combo, repeat := true) -> bool {
	for &q, i in c.queue {
		if q.used || !key_matches(q.event, combo, repeat) || !is_within(c, q.focus, b.id) do continue
		key_use(c, i)
		return true
	}
	return false
}

shortcut :: proc(c: ^Context, combo: input.Key_Combo, repeat := false, everywhere := false) -> bool {
	scope := key_scope(c)
	if !everywhere && parent_box(c).owner != scope do return false
	for &q, i in c.queue {
		if q.used || !key_matches(q.event, combo, repeat) do continue
		if q.again {
			if key_is_stale(c, q) && !everywhere do continue
		} else if state, found := c.states[q.focus]; found {
			if .Raw_Keys in state.flags do continue
			if .Text_Input in state.flags {
				if key_belongs_to_text(combo) do continue
				if !q.waits && state.built != c.build do q.waits, q.scope = true, scope
			}
		}
		if q.waits do continue
		key_use(c, i)
		return true
	}
	return false
}

inputs :: proc(c: ^Context, b: ^Box) -> Input_Iter {
	return {ctx = c, focus = b.id}
}

input_next :: proc(it: ^Input_Iter) -> (item: ^Queued_Input, ok: bool) {
	for it.index < len(it.ctx.queue) {
		q := &it.ctx.queue[it.index]
		it.index += 1
		if !q.used && !q.again && q.focus == it.focus do return q, true
	}
	return nil, false
}

text_input :: proc(c: ^Context, b: ^Box, caret: Rect) {
	if c.focus != b.id do return
	c.ime_box = b
	c.ime_caret = caret
}

caret_reset :: proc(c: ^Context) {
	c.caret_epoch = c.now
}

caret_visible :: proc(c: ^Context) -> bool {
	if !c.frame.window_active do return false
	half := f64(c.frame.caret_blink_ms if c.frame.caret_blink_ms > 0 else CARET_BLINK_DEFAULT_MS) / 1000
	phase := int((c.now - c.caret_epoch) / half + 1e-6)
	wake(c, c.caret_epoch + f64(phase + 1) * half)
	return phase % 2 == 0
}

tooltip_due :: proc(c: ^Context, b: ^Box) -> bool {
	s := b.state
	if s == nil || s.tip_muted || press_id(c) != 0 do return false
	since: f64
	switch {
	case box_hovered(c, b.id):
		since = s.hover_at
	case c.focus == b.id && c.focus_ring && c.frame.window_active:
		since = s.focus_at
	case:
		return false
	}
	delay := 0 if s.tip_shown || c.now < c.tip_warm_until else TOOLTIP_DELAY
	if c.now - since + 1e-6 < delay {
		wake(c, since + delay)
		return false
	}
	s.tip_shown = true
	c.tip_build = c.build
	return true
}

cursor_override :: proc(c: ^Context, cursor: input.Cursor) {
	c.cursor_override = cursor
}

press_cancel :: proc(c: ^Context) {
	if dragging, ok := c.press.(Press_Dragging); ok {
		if s, found := c.states[dragging.id]; found {
			if c.routing do s.now.drag_ended = true
			else do s.next.drag_ended = true
		}
	}
	c.press = {}
	c.context_press = 0
	c.middle_press = 0
}

@(private)
events_route :: proc(c: ^Context, events: []input.Event) {
	c.routing = true
	defer c.routing = false
	for event in events {
		switch e in event {
		case input.Mouse_Move:
			mouse_moved(c, e.pos)
		case input.Mouse_Leave:
			c.mouse_inside = false
			press_cancel(c)
			hover_update(c)
		case input.Mouse_Event:
			mouse_moved(c, e.pos)
			if e.down do mouse_down(c, e)
			else do mouse_up(c, e)
		case input.Wheel_Event:
			mouse_moved(c, e.pos)
			wheel_route(c, e)
		case input.Key_Event:
			key_route(c, e)
		case input.Text_Event:
			used := c.swallow_text
			c.swallow_text = false
			append(&c.queue, Queued_Input{event = e, focus = c.focus, used = used})
		case input.Ime_Event:
			append(&c.queue, Queued_Input{event = e, focus = c.focus})
		case input.Focus_Event:
			if !e.focused do window_blurred(c)
		case input.Drop_Event:
			drop_route(c, e)
		case input.Resize_Event, input.Scale_Event, input.Theme_Event, input.Close_Event:
		}
	}
}

@(private)
hover_update :: proc(c: ^Context) -> (changed: bool) {
	before := make([]Id, len(c.chain), c.allocator)
	copy(before, c.chain[:])
	hot_before := c.hot
	clear(&c.chain)
	c.hot = 0
	at := hit_find(c, c.mouse, true) if c.mouse_inside else -1
	for i := at; i >= 0; i = c.hits[i].parent {
		h := c.hits[i]
		if h.id == 0 do continue
		append(&c.chain, h.id)
	}
	if target := press_target(c, at); target >= 0 do c.hot = c.hits[target].id
	for id in c.chain {
		if ids_have(before, id) do continue
		if s, found := c.states[id]; found {
			s.hover_at = c.now
			s.tip_muted = false
			s.tip_shown = false
		}
	}
	return c.hot != hot_before || !ids_equal(before, c.chain[:])
}

@(private)
box_record :: proc(c: ^Context, b: ^Box, w: ^Walk) {
	edges := w.list.clip.edges
	visible := rect_intersect(b.rect, {edges[0], edges[1], edges[2] - edges[0], edges[3] - edges[1]})
	semantic_record(c, b, visible, w)
	hit := Hit {
		id      = b.id,
		parent  = w.hits,
		owner   = b.owner,
		flags   = b.flags,
		rect    = b.rect,
		visible = visible,
		region  = b.region,
	}
	if s := b.state; s != nil {
		s.parent = c.hits[w.hits].id if w.hits >= 0 else 0
		s.owner = b.owner
		s.flags = b.flags
		s.disabled = b.disabled
		s.cursor = b.cursor
		s.rect = b.rect
		s.visible = visible
		s.built = c.build
		if .Focusable in b.flags && !b.disabled && !w.inert {
			append(&c.stops, Tab_Stop{b.id, b.owner, .No_Tab not_in b.flags})
		}
	}
	if w.inert || (b.id == 0 && b.flags & INTERACTIVE == {} && b.region == .None) do return
	append(&c.hits, hit)
	w.hits = len(c.hits) - 1
	if b.region == .Caption do c.has_caption = true
}

@(private)
focus_set :: proc(c: ^Context, id: Id, ring: bool) {
	c.focus_ring = ring
	if c.focus == id do return
	c.focus = id
	c.key_press = 0
	c.caret_epoch = c.now
	if s, found := c.states[id]; found {
		s.focus_at = c.now
		if ring {
			s.tip_muted = false
			s.tip_shown = false
		}
	}
}

@(private)
focus_first :: proc(c: ^Context, owner: Id) -> Id {
	for stop in c.stops {
		if stop.owner == owner && stop.tab do return stop.id
	}
	return owner
}

@(private)
key_context_menu :: proc(c: ^Context) {
	for &q, i in c.queue {
		menu := key_matches(q.event, {key = .Menu}, false) || key_matches(q.event, {.F10, {.Shift}}, false)
		if q.used || q.waits || key_is_stale(c, q) || !menu do continue
		for at := q.focus; at != 0; {
			s, found := c.states[at]
			if !found do break
			if .Context_Menu in s.flags && !s.disabled {
				s.next.context_at = Vec2{s.visible.x + px(c, 8), s.visible.y + min(s.visible.h, px(c, 32))}
				key_use(c, i)
				c.focus_ring = true
				c.rebuild = true
				break
			}
			at = s.parent
		}
	}
}

@(private)
key_matches :: proc(event: input.Event, combo: input.Key_Combo, repeat: bool) -> bool {
	e, is_key := event.(input.Key_Event)
	return is_key && e.down && e.key == combo.key && e.mods == combo.mods && (repeat || !e.repeat)
}

// A key that waited for a text field and is still unused goes to the next build, for the shortcuts to take.
@(private)
queue_settle :: proc(c: ^Context) {
	kept := 0
	for q in c.queue {
		if q.used || !q.waits do continue
		c.queue[kept] = {
			event = q.event,
			focus = q.focus,
			again = true,
			scope = q.scope,
		}
		kept += 1
	}
	resize(&c.queue, kept)
	if kept > 0 do c.rebuild = true
}

// An overlay opened or closed since the key was typed, so it was meant for something else.
@(private)
key_is_stale :: proc(c: ^Context, q: Queued_Input) -> bool {
	return q.again && q.scope != key_scope(c)
}

@(private)
key_use :: proc(c: ^Context, index: int) {
	c.queue[index].used = true
	e, is_key := c.queue[index].event.(input.Key_Event)
	if !is_key || !key_makes_text(e.key, e.mods) do return
	for &q in c.queue[index + 1:] {
		#partial switch next in q.event {
		case input.Text_Event:
			q.used = true
			return
		case input.Key_Event:
			if next.down do return
		}
	}
	c.swallow_text = true
}

@(private)
box_hovered :: proc(c: ^Context, id: Id) -> bool {
	held := press_id(c)
	return chain_has(c, id) && (held == 0 || chain_has(c, held))
}

@(private = "file")
chain_has :: proc(c: ^Context, id: Id) -> bool {
	return id != 0 && ids_have(c.chain[:], id)
}

@(private = "file")
ids_have :: proc(ids: []Id, id: Id) -> bool {
	for other in ids do if other == id do return true
	return false
}

@(private = "file")
ids_equal :: proc(a, b: []Id) -> bool {
	if len(a) != len(b) do return false
	for id, i in a do if id != b[i] do return false
	return true
}

@(private = "file")
hit_find :: proc(c: ^Context, pos: Vec2, reachable: bool) -> int {
	#reverse for h, i in c.hits {
		if h.flags & INTERACTIVE == {} || !rect_contains(h.visible, pos) do continue
		if reachable && !owner_reachable(c, h.owner) do continue
		return i
	}
	return -1
}

@(private = "file")
press_target :: proc(c: ^Context, from: int) -> int {
	for i := from; i >= 0; i = c.hits[i].parent {
		if c.hits[i].flags & PRESSABLE != {} do return i
		if .Block in c.hits[i].flags do return -1
	}
	return -1
}

@(private = "file")
flagged :: proc(c: ^Context, flag: Flag) -> ^State {
	for id in c.chain {
		s, found := c.states[id]
		if found && flag in s.flags && !s.disabled do return s
	}
	return nil
}

@(private = "file")
mouse_moved :: proc(c: ^Context, pos: Vec2) {
	if pos != c.mouse || !c.mouse_inside do c.mouse_moved = true
	c.mouse = pos
	c.mouse_inside = true
	hover_update(c)
	next, started := press_moved(c.press, pos)
	if !started do return
	s, found := c.states[press_target_id(next)]
	if !found do return
	c.press = next
	s.now.drag_started = true
	if .Drag_Source in s.flags do c.drag_begin = press_target_id(next)
}

@(private = "file")
mouse_down :: proc(c: ^Context, e: input.Mouse_Event) {
	inside := hit_find(c, e.pos, false)
	owner := c.hits[inside].owner if inside >= 0 else 0
	if overlay_press_outside(c, owner, e.button) do return
	hover_update(c)
	for id in c.chain {
		if s, found := c.states[id]; found do s.tip_muted = true
	}
	if e.button == .Left || e.button == .Right do focus_from_press(c)
	target, found := c.states[c.hot]
	#partial switch e.button {
	case .Right:
		if s := flagged(c, .Context_Menu); s != nil do c.context_press = s.id
	case .Middle:
		if found && !target.disabled do c.middle_press = c.hot
	case .Left:
		if !found || target.disabled do return
		if e.clicks <= 1 || c.last_press != c.hot do c.clicks_before = max(e.clicks, 1) - 1
		c.last_press = c.hot
		c.press = press_start(c.hot, e.button, e.pos, px(c, c.theme.metrics.drag_threshold))
		c.drag_from = e.pos
		clicks := max(e.clicks, 1) - c.clicks_before
		target.now.pressed = true
		target.now.clicks = clicks
		target.now.mods = e.mods
		target.now.double_clicked = clicks == 2
	}
}

@(private = "file")
mouse_up :: proc(c: ^Context, e: input.Mouse_Event) {
	#partial switch e.button {
	case .Right:
		pressed := c.context_press
		c.context_press = 0
		if s := flagged(c, .Context_Menu); s != nil && s.id == pressed do s.now.context_at = e.pos
	case .Middle:
		pressed := c.middle_press
		c.middle_press = 0
		if s, found := c.states[pressed]; found && c.hot == pressed do s.now.middle_clicked = true
	case .Left:
		id := press_id(c)
		if id == 0 do return
		over := box_hovered(c, id)
		dragging := press_dragging(c)
		c.press = press_released(c.press)
		s, found := c.states[id]
		if !found do return
		s.now.released = true
		s.now.mods = e.mods
		s.now.drag_ended = dragging
		carried := dragging && .Drag_Source in s.flags
		if over && !carried && .Clickable in s.flags do s.now.clicked = true
	}
}

@(private = "file")
focus_from_press :: proc(c: ^Context) {
	for id in c.chain {
		s, found := c.states[id]
		if !found do continue
		if .Keep_Focus in s.flags || s.disabled do return
		if .Focusable in s.flags {
			focus_set(c, id, false)
			c.focus_asked = c.build
			return
		}
	}
	focus_set(c, key_scope(c), false)
}

@(private = "file")
key_route :: proc(c: ^Context, e: input.Key_Event) {
	if e.down do c.swallow_text = false
	append(&c.queue, Queued_Input{event = e, focus = c.focus})
	index := len(c.queue) - 1
	if !e.down && e.key == .Space && c.key_press != 0 {
		if s, found := c.states[c.key_press]; found && c.key_press == c.focus do key_activate(s, e.mods)
		c.key_press = 0
		c.queue[index].used = true
		return
	}
	if !e.down do return
	if e.key == .Escape && (press_dragging(c) || c.key_press != 0) {
		press_cancel(c)
		c.key_press = 0
		c.queue[index].used = true
		return
	}
	s, found := c.states[c.focus]
	if found && .Raw_Keys in s.flags do return
	if e.key == .Tab && e.mods - {.Shift} == {} {
		tab_move(c, -1 if .Shift in e.mods else 1)
		key_use(c, index)
		return
	}
	if !found || s.disabled || e.mods != {} || .Clickable not_in s.flags || .Text_Input in s.flags do return
	#partial switch e.key {
	case .Enter:
		if !e.repeat do key_activate(s, e.mods)
		key_use(c, index)
	case .Space:
		if !e.repeat do c.key_press = c.focus
		key_use(c, index)
	}
}

@(private = "file")
key_activate :: proc(s: ^State, mods: input.Mods) {
	s.now.clicked = true
	s.now.activated = true
	s.now.mods = mods
}

@(private = "file")
tab_move :: proc(c: ^Context, step: int) {
	owner := key_scope(c)
	at, before := -1, -1
	reachable := make([dynamic]Id, c.allocator)
	for stop in c.stops {
		if stop.owner != owner do continue
		if stop.id == c.focus {
			if !stop.tab do before = len(reachable)
			else do at = len(reachable)
		}
		if stop.tab do append(&reachable, stop.id)
	}
	n := len(reachable)
	if n == 0 do return
	next := at + step
	if at < 0 {
		next = 0 if step > 0 else n - 1
		if before >= 0 do next = before if step > 0 else before - 1
	}
	next = (next % n + n) % n
	focus_set(c, reachable[next], true)
	c.focus_asked = c.build
	c.reveal = reachable[next]
}

@(private = "file")
key_makes_text :: proc(key: input.Key, mods: input.Mods) -> bool {
	alt_gr := mods & {.Ctrl, .Alt} == {.Ctrl, .Alt}
	if .Win in mods || (!alt_gr && mods & {.Ctrl, .Alt} != {}) do return false
	switch u16(key) {
	case u16(input.Key.Space),
	     u16(input.Key.N0) ..= u16(input.Key.N9),
	     u16(input.Key.A) ..= u16(input.Key.Z),
	     u16(input.Key.Pad_0) ..= u16(input.Key.Pad_Divide),
	     u16(input.Key.Semicolon) ..= 0xE2:
		return true
	}
	return false
}

@(private = "file")
key_belongs_to_text :: proc(combo: input.Key_Combo) -> bool {
	if key_makes_text(combo.key, combo.mods) do return true
	#partial switch combo.key {
	case .Backspace, .Delete, .Left, .Right, .Home, .End:
		return .Alt not_in combo.mods && .Win not_in combo.mods
	}
	return false
}

@(private = "file")
window_blurred :: proc(c: ^Context) {
	press_cancel(c)
	c.key_press = 0
	overlay_blur(c)
}

@(private = "file")
drop_route :: proc(c: ^Context, e: input.Drop_Event) {
	c.mouse = e.pos
	c.mouse_inside = true
	hover_update(c)
	c.drop_formats = e.formats
	c.drop_active = e.phase == .Enter || e.phase == .Over
	target := flagged(c, .Drop_Target)
	c.drop_target = target.id if target != nil else 0
	if e.phase == .Drop && target != nil do target.now.dropped = true
	if e.phase == .Leave {
		c.mouse_inside = false
		c.drop_target = 0
		hover_update(c)
	}
}

@(private)
tooltip_warm :: proc(c: ^Context) {
	if c.tip_build != 0 && c.tip_build + 1 == c.build do c.tip_warm_until = c.now + TOOLTIP_WARM
}
