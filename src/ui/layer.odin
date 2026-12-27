package ui

import "core:math"

import "../draw"
import "../input"

Side :: enum u8 {
	Below,
	Above,
	Right,
	Left,
}

Anchor_Kind :: enum u8 {
	Window,
	Box,
	Rect,
}

Anchor :: struct {
	kind:        Anchor_Kind,
	id:          Id,
	rect:        Rect,
	at:          Vec2,
	offset:      Vec2,
	side:        Side,
	align:       Align,
	gap:         f32,
	margin:      f32,
	match_width: bool,
}

Float_Style :: struct {
	using stack: Stack_Style,
	axis:        Axis,
	layer:       draw.Layer,
	anchor:      Anchor,
	enter:       Anim_Spec,
	exit:        Anim_Spec,
	enter_scale: f32,
	inert:       bool,
}

Dismiss :: enum u8 {
	None,
	Escape,
	Outside,
	Blur,
}

Dismiss_Set :: bit_set[Dismiss;u8]

Overlay_Mouse :: enum u8 {
	Block,
	Reach_Parent,
	Reach_All,
}

Overlay_Keys :: enum u8 {
	Capture,
	Pass,
}

Overlay_Focus :: enum u8 {
	Root,
	First,
}

Overlay_Style :: struct {
	using float: Float_Style,
	dismiss:     Dismiss_Set,
	mouse:       Overlay_Mouse,
	keys:        Overlay_Keys,
	focus:       Overlay_Focus,
	focus_id:    Id,
	scrim:       Color,
}

@(private)
Overlay :: struct {
	id:            Id,
	parent:        Id,
	seq:           u64,
	style:         Overlay_Style,
	return_focus:  Id,
	return_ring:   bool,
	opened:        u64,
	built:         u64,
	focus_pending: bool,
}

@(private)
Dismissal :: struct {
	id:     Id,
	reason: Dismiss,
	build:  u64,
}

@(private)
Root :: struct {
	box:    ^Box,
	style:  Float_Style,
	seq:    u64,
	scrim:  Color,
	ghost:  ^Layer_State,
	shade:  f32,
	bare:   f32,
}

@(private)
Layer_State :: struct {
	id:       Id,
	built:    u64,
	seq:      u64,
	layer:    draw.Layer,
	exit:     Anim_Spec,
	presence: Track,
	shown:    f32,
	scrim:    bool,
	prims:    [dynamic]draw.Prim,
}

anchor_window :: proc(at := Vec2{0.5, 0.5}, offset := Vec2{}, margin: f32 = 16) -> Anchor {
	return {kind = .Window, at = at, offset = offset, margin = margin}
}

anchor_box :: proc(
	id: Id,
	side := Side.Below,
	align := Align.Start,
	gap: f32 = 4,
	margin: f32 = 8,
	match_width := false,
) -> Anchor {
	return {kind = .Box, id = id, side = side, align = align, gap = gap, margin = margin, match_width = match_width}
}

anchor_rect :: proc(
	rect: Rect,
	side := Side.Below,
	align := Align.Start,
	gap: f32 = 0,
	margin: f32 = 8,
	match_width := false,
) -> Anchor {
	a := anchor_box(0, side, align, gap, margin, match_width)
	a.kind = .Rect
	a.rect = rect
	return a
}

anchor_point :: proc(at: Vec2, gap: f32 = 0, margin: f32 = 8) -> Anchor {
	return anchor_rect({at.x, at.y, 0, 0}, gap = gap, margin = margin)
}

float_begin :: proc(c: ^Context, id: Id, s: Float_Style) -> ^Box {
	owner := parent_box(c).owner
	o := overlay_find(c, owner)
	return root_begin(c, id, owner, s, o.seq if o != nil else 0, {})
}

float_end :: proc(c: ^Context) {
	pop(parent_box(c))
}

@(deferred_in = float_done, require_results)
float :: proc(c: ^Context, id: Id, s: Float_Style) -> bool {
	float_begin(c, id, s).block = true
	return true
}

@(private = "file")
float_done :: proc(c: ^Context, _: Id, _: Float_Style) {
	block_end(c)
}

overlay_open :: proc(c: ^Context, id: Id) {
	if overlay_find(c, id) != nil do return
	c.seq += 1
	append(
		&c.overlays,
		Overlay {
			id = id,
			parent = parent_box(c).owner if len(c.stack) > 0 else 0,
			seq = c.seq,
			return_focus = c.focus,
			return_ring = c.focus_ring,
			opened = c.build,
			focus_pending = true,
		},
	)
	c.rebuild = true
}

overlay_close :: proc(c: ^Context, id: Id) {
	o := overlay_find(c, id)
	if o == nil do return
	back, ring := o.return_focus, o.return_ring || c.focus_ring
	held := c.focus == 0
	if s, found := c.states[c.focus]; found do held = overlay_holds(c, id, s.owner)
	for i := len(c.overlays) - 1; i >= 0; i -= 1 {
		if overlay_holds(c, id, c.overlays[i].id) && c.overlays[i].id != id do ordered_remove(&c.overlays, i)
	}
	for other, i in c.overlays {
		if other.id == id {
			ordered_remove(&c.overlays, i)
			break
		}
	}
	if held {
		s, found := c.states[back]
		focus_set(c, back if found && s.built + 1 >= c.build else key_scope(c), ring && found)
	}
	if !c.routing do c.rebuild = true
}

overlay_is_open :: proc(c: ^Context, id: Id) -> bool {
	return overlay_find(c, id) != nil
}

overlay_dismissed :: proc(c: ^Context, id: Id) -> Dismiss {
	for d in c.dismissals {
		if d.id == id && d.build == c.build do return d.reason
	}
	return .None
}

overlay_begin :: proc(c: ^Context, id: Id, s: Overlay_Style) -> ^Box {
	o := overlay_find(c, id)
	if o == nil do return nil
	s := s
	if s.layer == .Base do s.layer = .Popup
	s.flags += {.Block, .Focusable, .No_Tab}
	o.style = s
	o.built = c.build
	return root_begin(c, id, id, s.float, o.seq, s.scrim)
}

overlay_end :: proc(c: ^Context) {
	pop(parent_box(c))
}

key_scope :: proc(c: ^Context) -> Id {
	#reverse for o in c.overlays {
		if o.style.keys == .Capture do return o.id
	}
	return 0
}

@(private)
focus_held :: proc(c: ^Context, id: Id) -> bool {
	if c.focus == id do return true
	for o in c.overlays do if o.return_focus == id do return true
	return false
}

@(private)
owner_reachable :: proc(c: ^Context, owner: Id) -> bool {
	#reverse for o in c.overlays {
		if o.id == owner do return true
		if o.style.mouse == .Block do return false
		if o.style.mouse == .Reach_Parent && o.parent == 0 do return false
	}
	return true
}

@(private)
overlay_press_outside :: proc(c: ^Context, owner: Id, button: input.Mouse_Button) -> (consumed: bool) {
	for i := len(c.overlays) - 1; i >= 0; i = min(i, len(c.overlays)) - 1 {
		o := c.overlays[i]
		if overlay_holds(c, o.id, owner) do return false
		if .Outside not_in o.style.dismiss {
			if o.style.mouse == .Block do return true
			continue
		}
		overlay_dismiss(c, o.id, .Outside)
		if o.style.mouse == .Block && (button == .Left || o.style.scrim[3] > 0) do return true
	}
	return false
}

@(private)
overlay_blur :: proc(c: ^Context) {
	for i := len(c.overlays) - 1; i >= 0; i = min(i, len(c.overlays)) - 1 {
		if .Blur in c.overlays[i].style.dismiss do overlay_dismiss(c, c.overlays[i].id, .Blur)
	}
}

@(private)
overlay_escape :: proc(c: ^Context) {
	for &q, i in c.queue {
		if q.used || q.waits || key_is_stale(c, q) || !key_matches(q.event, {key = .Escape}, false) do continue
		#reverse for o in c.overlays {
			if .Escape in o.style.dismiss {
				key_use(c, i)
				overlay_dismiss(c, o.id, .Escape)
				break
			}
			if o.style.keys == .Capture do break
		}
	}
}

@(private)
overlays_prune :: proc(c: ^Context) {
	for i := len(c.overlays) - 1; i >= 0; i = min(i, len(c.overlays)) - 1 {
		o := c.overlays[i]
		if o.built == c.build do continue
		if o.opened == c.build {
			c.rebuild = true
		} else {
			overlay_close(c, o.id)
		}
	}
}

@(private)
focus_settle :: proc(c: ^Context) {
	for &o in c.overlays {
		if !o.focus_pending || o.built != c.build do continue
		o.focus_pending = false
		if o.style.keys != .Capture || o.id != key_scope(c) do continue
		if s, found := c.states[c.focus]; found && s.owner == o.id do continue
		target := o.id
		if o.style.focus_id in c.live {
			target = o.style.focus_id
		} else if o.style.focus == .First {
			target = focus_first(c, o.id)
		}
		focus_set(c, target, c.focus_ring)
		c.focus_asked = c.build
		c.rebuild = true
	}
	if c.focus == 0 {
		if scope := key_scope(c); scope in c.live do focus_set(c, scope, false)
		return
	}
	s, found := c.states[c.focus]
	if found && s.built == c.build && !s.disabled && .Focusable in s.flags do return
	c.rebuild = true
	if c.focus_asked != c.build do focus_set(c, key_scope(c), false)
}

@(private)
roots_layout :: proc(c: ^Context) {
	layout_box(c, c.root, {0, 0}, c.frame.size)
	for root in c.roots do root_layout(c, root.box, root.style.anchor)
}

@(private)
roots_emit :: proc(c: ^Context) {
	order := make([dynamic]Root, c.allocator)
	append(&order, Root{box = c.root})
	append(&order, ..c.roots[:])
	gone := make([dynamic]Id, c.allocator)
	for id, state in c.layers {
		if state.built == c.build do continue
		shown := track_step(c, &state.presence, 0, state.exit)
		if shown <= 0 || state.shown <= 0 || len(state.prims) == 0 {
			append(&gone, id)
			continue
		}
		ghost := Root {
			ghost = state,
			seq   = state.seq,
			shade = shown / state.shown,
		}
		ghost.style.layer = state.layer
		for p in state.prims do draw.glyph_keep(p, c.text)
		append(&order, ghost)
	}
	for id in gone do layer_free(c, id)
	for i in 1 ..< len(order) {
		for j := i; j > 0 && root_before(order[j], order[j - 1]); j -= 1 {
			order[j], order[j - 1] = order[j - 1], order[j]
		}
	}
	bare := f32(1)
	#reverse for &root in order {
		root.bare = bare
		if root.ghost != nil {
			if root.ghost.scrim do bare *= 1 - root.shade * root.ghost.shown
		} else if root.scrim[3] > 0 {
			bare *= 1 - root.box.opacity
		}
	}
	c.discarded = c.rebuild && c.frame.again
	defer c.discarded = false
	for root in order {
		draw.push_layer(c.list, root.style.layer)
		if root.ghost != nil {
			for p in root.ghost.prims do append(&c.list.prims[root.style.layer], prim_faded(p, root.shade))
		} else {
			root_emit(c, root)
		}
		draw.pop_layer(c.list)
	}
}

@(private)
layer_free :: proc(c: ^Context, id: Id) {
	state := c.layers[id]
	delete(state.prims)
	free(state, c.heap)
	delete_key(&c.layers, id)
}

@(private = "file")
root_begin :: proc(c: ^Context, id: Id, owner: Id, s: Float_Style, seq: u64, scrim: Color) -> ^Box {
	assert(id != 0, "ui: a floating layer needs an id")
	b := box_new(c, id, s.flags if s.inert else s.flags + {.Block}, nil)
	b.owner = owner
	b.axis = s.axis
	stack_style(b, s.stack)
	state, found := c.layers[b.id]
	if !found {
		state = new(Layer_State, c.heap)
		state.prims.allocator = c.heap
		state.id = b.id
		c.layers[b.id] = state
	}
	state.built = c.build
	state.seq = seq
	state.layer = s.layer
	state.exit = s.exit
	b.opacity = track_step(c, &state.presence, 1, s.enter)
	if s.enter_scale > 0 do b.scale = s.enter_scale + (1 - s.enter_scale) * b.opacity
	append(&c.roots, Root{box = b, style = s, seq = seq, scrim = scrim})
	push(c, b)
	return b
}

@(private = "file")
root_before :: proc(a, b: Root) -> bool {
	if a.style.layer != b.style.layer do return a.style.layer < b.style.layer
	return a.seq < b.seq
}

@(private = "file")
root_emit :: proc(c: ^Context, root: Root) {
	l := c.list
	layer := l.layer
	first := len(l.prims[layer])
	b := root.box
	if scrim := color_alpha(root.scrim, b.opacity * root.bare); scrim[3] > 0 do draw.rect(l, l.bounds, scrim)
	box_emit(c, b, {list = l, hits = -1, semantic = -1, inert = root.style.inert})
	state, found := c.layers[b.id]
	if !found || c.discarded do return
	clear(&state.prims)
	state.shown = b.opacity
	state.scrim = root.scrim[3] > 0
	if root.style.exit.seconds > 0 && !anim_off(c) do append(&state.prims, ..l.prims[layer][first:])
}

@(private = "file")
prim_faded :: proc(p: draw.Prim, k: f32) -> draw.Prim {
	p := p
	p.fill = color_alpha(p.fill, k)
	p.fill2 = color_alpha(p.fill2, k)
	p.stroke = color_alpha(p.stroke, k)
	p.stroke2 = color_alpha(p.stroke2, k)
	return p
}

@(private = "file")
root_layout :: proc(c: ^Context, b: ^Box, a: Anchor) {
	window := c.frame.size
	margin := px(c, a.margin)
	room := Vec2{max(window.x - 2 * margin, 0), max(window.y - 2 * margin, 0)}
	target, found := anchor_target(c, a)
	gap := px(c, a.gap)

	layout_measure(c, b, 0)
	size: Vec2
	size.x = layout_natural(c, b, 0, room.x)
	if a.match_width do size.x = min(max(size.x, target.w), room.x)
	layout_assign(c, b, 0, size.x)
	layout_measure(c, b, 1)
	size.y = layout_natural(c, b, 1, room.y)

	at: Vec2
	if !found {
		free := window - size
		at = {math.floor(free.x * a.at.x), math.floor(free.y * a.at.y)}
	} else {
		side := side_with_room(a.side, target, size, window, margin + gap)
		#partial switch side {
		case .Below, .Above:
			size.y = min(size.y, max(side_room(side, target, window, margin + gap), b.minimum.y))
			overflows := target.x + size.x > window.x - margin
			if a.kind == .Rect && target.w == 0 && overflows && target.x - size.x >= margin do target.x -= size.x
		}
		low := Vec2{target.x, target.y}
		span := Vec2{target.w, target.h}
		switch side {
		case .Below:
			at = {low.x + anchor_align(a.align, span.x - size.x), low.y + span.y + gap}
		case .Above:
			at = {low.x + anchor_align(a.align, span.x - size.x), low.y - gap - size.y}
		case .Right:
			at = {low.x + span.x + gap, low.y + anchor_align(a.align, span.y - size.y)}
		case .Left:
			at = {low.x - gap - size.x, low.y + anchor_align(a.align, span.y - size.y)}
		}
	}
	for i in 0 ..< 2 {
		at[i] = math.round(at[i]) + px(c, a.offset[i])
		at[i] = max(min(at[i], window[i] - margin - size[i]), margin)
	}
	layout_assign(c, b, 1, size.y)
	layout_place(c, b, at)
}

@(private = "file")
anchor_target :: proc(c: ^Context, a: Anchor) -> (Rect, bool) {
	switch a.kind {
	case .Window:
		return {}, false
	case .Rect:
		return a.rect, true
	case .Box:
		if b, live := c.live[a.id]; live do return b.rect, true
		return rect_of(c, a.id)
	}
	return {}, false
}

@(private = "file")
anchor_align :: proc(align: Align, free: f32) -> f32 {
	#partial switch align {
	case .Center:
		return math.floor(free / 2)
	case .End:
		return free
	}
	return 0
}

@(private = "file")
side_room :: proc(side: Side, target: Rect, window: Vec2, clear: f32) -> f32 {
	switch side {
	case .Below:
		return window.y - clear - (target.y + target.h)
	case .Above:
		return target.y - clear
	case .Right:
		return window.x - clear - (target.x + target.w)
	case .Left:
		return target.x - clear
	}
	return 0
}

@(private = "file")
side_with_room :: proc(side: Side, target: Rect, size, window: Vec2, clear: f32) -> Side {
	OPPOSITE := [Side]Side {
		.Below = .Above,
		.Above = .Below,
		.Right = .Left,
		.Left  = .Right,
	}
	need := size.y if side == .Below || side == .Above else size.x
	room := side_room(side, target, window, clear)
	if need <= room do return side
	other := OPPOSITE[side]
	return other if side_room(other, target, window, clear) > room else side
}

@(private = "file")
overlay_find :: proc(c: ^Context, id: Id) -> ^Overlay {
	if id == 0 do return nil
	for &o in c.overlays do if o.id == id do return &o
	return nil
}

@(private = "file")
overlay_holds :: proc(c: ^Context, id, owner: Id) -> bool {
	for at := owner; at != 0; {
		if at == id do return true
		o := overlay_find(c, at)
		if o == nil do return false
		at = o.parent
	}
	return false
}

@(private = "file")
overlay_dismiss :: proc(c: ^Context, id: Id, reason: Dismiss) {
	append(&c.dismissals, Dismissal{id, reason, c.build if c.routing else c.build + 1})
	overlay_close(c, id)
}
