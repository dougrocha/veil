package ui

import "core:fmt"
import "core:math"

import "../draw"
import "../input"

@(private = "file")
BAR_LINGER_SECONDS :: 0.9

@(private = "file")
BAR_FADE_OUT :: Anim_Spec{0.24, .Ease_In_Out}

@(private = "file")
BAR_REPEAT_DELAY :: 0.35

@(private = "file")
BAR_REPEAT_INTERVAL :: 0.06

@(private = "file")
BAR_MIN_THUMB :: 28

@(private = "file")
BAR_REST_WIDTH :: 3

@(private = "file")
BAR_EDGE :: 2

@(private = "file")
BAR_WIDTH_CHANNEL :: 1

@(private = "file")
PAGE_FRACTION :: 0.9

@(private = "file")
ARROW_STEP :: 40

@(private = "file")
GLIDE_VIEWS :: 1.5

@(private = "file")
ANCHORS :: 8

@(private = "file")
CELL_MIN_WIDTH :: 96

@(private = "file")
SPLIT_GRAB_EXTRA :: 4

@(private = "file")
SPLIT_LINE :: 2

Scroll_Axes :: enum u8 {
	Vertical,
	Horizontal,
	Both,
}

Bar_Show :: enum u8 {
	Auto,
	Always,
	Never,
}

Scroll_Style :: struct {
	axes:       Scroll_Axes,
	bar:        Bar_Show,
	gutter:     bool,
	no_keys:    bool,
	using base: Stack_Style,
}

@(private = "file")
Bar_Data :: struct {
	from:    f32,
	paging:  f32,
	next_at: f64,
}

@(private = "file")
Bar_Draw :: struct {
	region: Id,
	axis:   int,
	corner: bool,
	lit:    f32,
	wide:   f32,
}

@(private = "file")
Thumb :: struct {
	start, length: f32,
	room:          f32,
	limit:         f32,
}

@(deferred_in = scroll_area_done, require_results)
scroll_area :: proc(c: ^Context, id: Id_Key, s: Scroll_Style = {}) -> bool {
	scroll_area_begin(c, id, s).block = true
	return true
}

@(private = "file")
scroll_area_done :: proc(c: ^Context, _: Id_Key, _: Scroll_Style) {
	region := parent_box(c)
	assert(region.block, UNPOPPED)
	scroll_area_end(region)
}

scroll_area_begin :: proc(c: ^Context, id: Id_Key, s: Scroll_Style = {}) -> ^Box {
	id := key_id(c, id)
	frame := box(c, id_child(id, "scroll frame"))
	frame.width, frame.height = s.width, s.height
	frame.paint = s.paint
	push(c, frame)

	inner := s.base
	inner.width, inner.height = fill(), fill()
	inner.paint = {
		radii = s.paint.radii,
	}
	if s.axes != .Horizontal do inner.flags += {.Scroll_Y}
	if s.axes != .Vertical do inner.flags += {.Scroll_X}
	if s.gutter {
		if s.axes != .Horizontal do frame.pad[2] = c.theme.metrics.scrollbar_gutter
		if s.axes != .Vertical do frame.pad[3] = c.theme.metrics.scrollbar_gutter
	}
	region := stack_box(c, id, .Row if s.axes == .Horizontal else .Column, inner)
	box_describe(region, .Scroll_Area, "")
	info := frame_new(c, Scroll_Style)
	info^ = s
	frame.draw_data = info
	push(c, region)
	return region
}

scroll_area_end :: proc(region: ^Box) {
	c := region.ctx
	frame := region.parent
	s := (^Scroll_Style)(frame.draw_data)
	pop(region)
	if !s.no_keys do scroll_keys(c, region)
	if s.bar != .Never {
		if s.axes != .Horizontal do scrollbar(c, region.id, 1, s.bar, s.axes == .Both)
		if s.axes != .Vertical do scrollbar(c, region.id, 0, s.bar, s.axes == .Both)
	}
	pop(frame)
}

scrollbar :: proc(c: ^Context, region: Id, axis := 1, show := Bar_Show.Auto, corner := false, outside: f32 = 0) {
	s := scroll_state(c, region)
	if s.limit[axis] <= 0 do return
	frame := parent_box(c)
	b := box(c, id_child(region, "scrollbar", axis), {.Clickable, .Floating, .Keep_Focus, .Wheel})
	gutter := dip(c.theme.metrics.scrollbar_gutter)
	b.place = {
		at    = {1, 1},
		pivot = {1, 1},
	}
	b.place.offset[1 - axis] = outside
	b.width, b.height = (gutter if axis == 1 else fill()), (fill() if axis == 1 else gutter)
	b.cursor = .Arrow
	box_describe(b, .Scrollbar, "Vertical" if axis == 1 else "Horizontal")

	sig := signal(c, b)
	held := scrollbar_track(c, b, sig, region, axis, corner)
	if turned := sig.wheel.x - sig.wheel.y; turned != 0 {
		step := turned * px(c, c.theme.metrics.wheel_step)
		if turned == math.round(turned) do scroll_by(c, region, axis_delta(axis, step))
		else do scroll_shift(c, s, axis, step)
	}

	since := c.now - s.moved_at
	lingering := s.moved_at > 0 && since < BAR_LINGER_SECONDS
	shown := show == .Always || held || lingering || mouse_over(c, frame.id)
	if lingering && show == .Auto do wake(c, s.moved_at + BAR_LINGER_SECONDS)
	b.opacity = anim(c, b.id, 1 if shown else 0, ANIM_FAST if shown else BAR_FADE_OUT, from = f32(0))

	data := frame_new(c, Bar_Draw)
	data^ = {
		region = region,
		axis   = axis,
		corner = corner,
		lit    = 1 if held else sig.hot_t,
		wide   = anim(c, b.id, 1 if held || sig.hovered else 0, ANIM_FAST, BAR_WIDTH_CHANNEL),
	}
	b.draw_data = data
	b.draw = scrollbar_draw
}

@(private = "file")
scrollbar_track :: proc(c: ^Context, b: ^Box, sig: Signal, region: Id, axis: int, corner: bool) -> (held: bool) {
	held = press_id(c) == b.id
	if !held && !sig.pressed do return
	bar := data(c, b.id, Bar_Data)
	s := scroll_state(c, region)
	target := s.tracks[axis].target
	thumb := thumb_place(c, s, sig.rect, axis, corner, target)
	along := c.mouse[axis] - thumb_origin(c, sig.rect, axis)
	if sig.pressed {
		at := sig.press_at[axis] - thumb_origin(c, sig.rect, axis)
		bar^ = {
			from    = target,
			next_at = c.now,
		}
		switch {
		case .Shift in sig.mods:
			bar.from = clamp((at - thumb.length / 2) / max(thumb.room, 1), 0, 1) * thumb.limit
		case at < thumb.start:
			bar.paging = -1
		case at >= thumb.start + thumb.length:
			bar.paging = 1
		}
	}
	if bar.paging == 0 {
		offset := Vec2{s.tracks[0].target, s.tracks[1].target}
		offset[axis] = math.round(bar.from + sig_moved(c, sig)[axis] / max(thumb.room, 1) * thumb.limit)
		if offset[axis] != math.round(target) do scroll_to(c, region, offset, false)
		return
	}
	reached := along >= thumb.start if bar.paging < 0 else along < thumb.start + thumb.length
	if reached do return
	if c.now >= bar.next_at {
		scroll_by(c, region, axis_delta(axis, bar.paging * math.round(s.view[axis] * PAGE_FRACTION)))
		bar.next_at = c.now + (BAR_REPEAT_DELAY if sig.pressed else BAR_REPEAT_INTERVAL)
	}
	if held do wake(c, bar.next_at)
	return
}

@(private = "file")
sig_moved :: proc(c: ^Context, sig: Signal) -> Vec2 {
	return c.mouse - sig.press_at
}

@(private = "file")
scrollbar_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	d := (^Bar_Draw)(b.draw_data)
	s := scroll_state(c, d.region)
	if s.limit[d.axis] <= 0 do return
	thumb := thumb_place(c, s, b.rect, d.axis, d.corner, scroll_read(c, s, d.axis))
	start := math.round(thumb_origin(c, b.rect, d.axis) + thumb.start)
	length := math.round(thumb.length)
	metrics := &c.theme.metrics
	rest, whole := px(c, BAR_REST_WIDTH), px(c, metrics.scrollbar_gutter - 2 * metrics.scrollbar_pad)
	width := rest + (whole - rest) * d.wide
	edge := px(c, BAR_EDGE) + width
	r := Rect{b.rect.x + b.rect.w - edge, start, width, length}
	if d.axis == 0 do r = {start, b.rect.y + b.rect.h - edge, length, width}
	colors := &c.theme.colors
	ink := color_mix(colors.scrollbar, colors.scrollbar_hover, d.lit)
	draw.rect(l, r, ink, min(metrics.scrollbar_radius * c.scale, width / 2))
}

@(private = "file")
thumb_origin :: proc(c: ^Context, track: Rect, axis: int) -> f32 {
	return (track.x if axis == 0 else track.y) + px(c, c.theme.metrics.scrollbar_pad)
}

@(private = "file")
thumb_place :: proc(c: ^Context, s: ^Scroll, track: Rect, axis: int, corner: bool, offset: f32) -> Thumb {
	extent := (track.w if axis == 0 else track.h) - 2 * px(c, c.theme.metrics.scrollbar_pad)
	if corner do extent -= px(c, c.theme.metrics.scrollbar_gutter)
	extent = max(extent, 0)
	limit, view := s.limit[axis], s.view[axis]
	length := min(max(extent * view / max(view + limit, 1), px(c, BAR_MIN_THUMB)), extent)
	room := extent - length
	at := clamp(offset / limit, 0, 1) if limit > 0 else 0
	return {start = room * at, length = length, room = room, limit = limit}
}

@(private = "file")
axis_delta :: proc(axis: int, v: f32) -> (delta: Vec2) {
	delta[axis] = v
	return
}

@(private = "file")
scroll_keys :: proc(c: ^Context, region: ^Box) {
	s := scroll_state(c, region.id)
	if .Scroll_Y not_in region.flags || s.limit.y <= 0 do return
	page := math.round(s.view.y * PAGE_FRACTION)
	line := px(c, ARROW_STEP)
	for &q, i in c.queue {
		e, is_key := q.event.(input.Key_Event)
		if q.used || !is_key || !e.down || e.mods != {} || !is_within(c, q.focus, region.id) do continue
		#partial switch e.key {
		case .Down:
			scroll_by(c, region.id, {0, line})
		case .Up:
			scroll_by(c, region.id, {0, -line})
		case .Page_Down:
			scroll_by(c, region.id, {0, page})
		case .Page_Up:
			scroll_by(c, region.id, {0, -page})
		case .Home:
			scroll_by(c, region.id, {0, -s.tracks[1].target})
		case .End:
			scroll_by(c, region.id, {0, s.limit.y - s.tracks[1].target})
		case:
			continue
		}
		scroll_glide(c, s)
		key_use(c, i)
	}
}

@(private = "file")
scroll_glide :: proc(c: ^Context, s: ^Scroll) {
	t := &s.tracks[1]
	if !track_moving(t^, c.now) do return
	reach := s.view.y * GLIDE_VIEWS
	away := t.target - track_value(t^, c.now)
	if abs(away) <= reach do return
	t.from = t.target - math.sign(away) * reach
	t.velocity = 0
}

Row_Look :: enum u8 {
	Soft,
	Accent,
	None,
}

Items :: struct {
	count:    int,
	selected: Maybe(int),
	key:      proc(data: rawptr, index: int) -> u64,
	data:     rawptr,
}

List_Style :: struct {
	width, height: Size,
	pad:           Edges,
	gap:           f32,
	row_height:    f32,
	look:          Row_Look,
	bar:           Bar_Show,
	paint:         Paint,
	draggable:     bool,
	keys_from:     Id,
}

Grid_Style :: struct {
	width, height: Size,
	pad:           Edges,
	gap:           Vec2,
	columns:       int,
	cell_width:    f32,
	cell_aspect:   f32,
	cell_height:   f32,
	look:          Row_Look,
	bar:           Bar_Show,
	paint:         Paint,
	draggable:     bool,
	keys_from:     Id,
}

List :: struct {
	ctx:         ^Context,
	box:         ^Box,
	signal:      Signal,
	items:       Items,
	first, last: int,
	columns:     int,
	cell:        Vec2,
	look:        Row_Look,
	draggable:   bool,
	keys_from:   Id,
	grid:        bool,
	gap:         Vec2,
	pad:         Vec2,
	width:       f32,
	content:     f32,
	state:       ^List_State,
	item:        List_Item,
	result:      List_Result,
}

List_Item :: struct {
	using signal: Signal,
	index:        int,
	selected:     bool,
	ink:          Color,
	soft:         Color,
}

List_Context :: struct {
	index: Maybe(int),
	at:    Vec2,
}

List_Result :: struct {
	select:        Maybe(int),
	activate:      Maybe(int),
	drag:          Maybe(int),
	context_menu:  Maybe(List_Context),
	empty_pressed: bool,
	first, last:   int,
}

@(private = "file")
Anchor_Item :: struct {
	key:   u64,
	index: int,
	top:   f32,
}

List_State :: struct {
	anchors:      [ANCHORS]Anchor_Item,
	anchor_count: int,
	selected:     Maybe(u64),
	known:        Maybe(u64),
	reveal:       bool,
	tracked:      bool,
	first, last:  int,
}

list_begin :: proc(c: ^Context, id: Id, name: string, items: Items, style: List_Style = {}) -> List {
	l := List {
		look      = style.look,
		draggable = style.draggable,
		keys_from = style.keys_from,
		columns   = 1,
		gap       = {0, px(c, style.gap)},
	}
	l.width = scroll_state(c, id).view.x
	l.cell = {l.width, px(c, style.row_height if style.row_height > 0 else c.theme.metrics.row_height)}
	base := Stack_Style {
		width  = style.width,
		height = style.height,
		pad    = style.pad,
		paint  = style.paint,
	}
	items_begin(c, &l, id, name, items, base, style.bar)
	return l
}

grid_begin :: proc(c: ^Context, id: Id, name: string, items: Items, style: Grid_Style = {}) -> List {
	l := List {
		look      = style.look,
		draggable = style.draggable,
		keys_from = style.keys_from,
		columns   = style.columns,
		gap       = {px(c, style.gap.x), px(c, style.gap.y)},
		grid      = true,
	}
	l.width = scroll_state(c, id).view.x
	if l.columns <= 0 {
		least := px(c, style.cell_width if style.cell_width > 0 else CELL_MIN_WIDTH)
		l.columns = max(int((l.width + l.gap.x) / (least + l.gap.x)), 1)
	}
	l.cell.x = max(math.floor((l.width - l.gap.x * f32(l.columns - 1)) / f32(l.columns)), 0)
	aspect := style.cell_aspect if style.cell_aspect > 0 || style.cell_height > 0 else 1
	l.cell.y = math.round(l.cell.x * aspect) + px(c, style.cell_height)
	base := Stack_Style {
		width  = style.width,
		height = style.height,
		pad    = style.pad,
		paint  = style.paint,
	}
	items_begin(c, &l, id, name, items, base, style.bar)
	return l
}

@(deferred_in = item_end, require_results)
list_row :: proc(l: ^List, index: int) -> bool {
	l.item = item_begin(l, index)
	return true
}

@(deferred_in = item_end, require_results)
grid_cell :: proc(l: ^List, index: int) -> bool {
	l.item = item_begin(l, index)
	return true
}

list_end :: proc(l: ^List) -> List_Result {
	return items_end(l)
}

grid_end :: proc(l: ^List) -> List_Result {
	return items_end(l)
}

list_visible :: proc(c: ^Context, id: Id) -> (first, last: int) {
	entry, found := c.store[{id, List_State}]
	if !found do return 0, -1
	state := (^List_State)(entry.ptr)
	return state.first, state.last
}

@(private = "file")
items_begin :: proc(c: ^Context, l: ^List, id: Id, name: string, items: Items, base: Stack_Style, bar: Bar_Show) {
	l.ctx = c
	l.items = items
	l.pad = {px(c, base.pad[0]), px(c, base.pad[1])}
	l.state = data(c, id, List_State)
	s := scroll_state(c, id)
	rows := row_count(l)
	content := f32(rows) * row_pitch(l) - l.gap.y if rows > 0 else 0
	l.content = px(c, to_dip(c, content))

	items_track_selection(c, l, s)
	if s.used {
		s.limit.y = max(l.content - s.view.y, 0)
		s.content.y = l.content
		items_hold_place(c, l, s)
		if s.tracks[1].target > s.limit.y do s.tracks[1] = track_at(s.limit.y)
		if l.state.reveal && s.view.y > 0 && l.cell.x > 0 {
			l.state.reveal = false
			shown := l.state.anchor_count > 0
			if at, ok := l.items.selected.?; ok do item_reveal(c, id, l, at, shown)
			if !shown do s.moved_at = 0
		}
	}
	items_range(c, l, s, px(c, base.pad[3]))
	items_remember(c, l, s)

	style := Scroll_Style {
		base    = base,
		bar     = bar,
		no_keys = true,
	}
	style.flags = {.Context_Menu, .Keep_Focus if l.keys_from != 0 else .Focusable}
	region := scroll_area_begin(c, id, style)
	l.box = region
	l.signal = signal(c, region)
	box_describe(region, .Grid if l.grid else .List, name, fmt.tprintf("%d", items.count))
	if l.items.selected == nil do region.ring = .Inside
	spacer(c, dip(to_dip(c, l.content)))
}

@(private = "file")
items_track_selection :: proc(c: ^Context, l: ^List, s: ^Scroll) {
	state := l.state
	if at, ok := l.items.selected.?; ok && (at < 0 || at >= l.items.count) do l.items.selected = nil
	now: Maybe(u64)
	if at, ok := l.items.selected.?; ok do now = item_key(l, at)
	if !state.tracked {
		state.tracked = true
		state.reveal = !s.used && now != nil
	} else if now != state.selected {
		state.reveal = now != nil && now != state.known
	}
	// known covers one build: an app that ignored the click may select that row itself later.
	state.known = nil
	state.selected = now
}

@(private = "file")
items_hold_place :: proc(c: ^Context, l: ^List, s: ^Scroll) {
	state := l.state
	if s.tracks[1].target <= 0 do return
	for a in state.anchors[:state.anchor_count] {
		index, found := item_find(l, a.key, a.index)
		if !found do continue
		top := item_origin(l, index).y
		if top != a.top do scroll_shift(c, s, 1, top - a.top)
		return
	}
}

@(private = "file")
items_range :: proc(c: ^Context, l: ^List, s: ^Scroll, pad_bottom: f32) {
	l.first, l.last = 0, -1
	if s.used && l.items.count > 0 && l.cell.x > 0 && l.cell.y > 0 {
		view := s.view.y if s.view.y > 0 else c.frame.size.y
		offset := math.round(scroll_read(c, s, 1))
		pitch := row_pitch(l)
		top := max(int(math.floor((offset - l.pad.y + l.gap.y) / pitch)), 0)
		bottom := max(int(math.ceil((offset + view + pad_bottom) / pitch)) - 1, 0)
		l.first = min(top * l.columns, l.items.count)
		l.last = min((bottom + 1) * l.columns, l.items.count) - 1
	}
	l.state.first, l.state.last = l.first, l.last
	l.result.first, l.result.last = l.first, l.last
}

@(private = "file")
items_remember :: proc(c: ^Context, l: ^List, s: ^Scroll) {
	state := l.state
	if !s.used do return
	state.anchor_count = 0
	for index := l.first; index <= l.last && state.anchor_count < ANCHORS; index += l.columns {
		state.anchors[state.anchor_count] = {item_key(l, index), index, item_origin(l, index).y}
		state.anchor_count += 1
	}
}

@(private = "file")
items_end :: proc(l: ^List) -> List_Result {
	c := l.ctx
	items_context(c, l)
	l.result.empty_pressed = l.signal.pressed
	items_keys(c, l)
	if at, ok := l.result.select.?; ok {
		l.state.known = item_key(l, at)
		c.rebuild = true
	}
	scroll_area_end(l.box)
	return l.result
}

@(private = "file")
items_context :: proc(c: ^Context, l: ^List) {
	at, asked := l.signal.context_at.?
	if !asked do return
	selected, has := l.items.selected.?
	visible := l.box.state.visible
	from_key := at == Vec2{visible.x + px(c, 8), visible.y + min(visible.h, px(c, 32))}
	if !from_key || !has {
		l.result.context_menu = List_Context{nil, at}
		return
	}
	item_reveal(c, l.box.id, l, selected, false)
	s := scroll_state(c, l.box.id)
	origin := item_origin(l, selected)
	x := l.box.state.rect.x + l.pad.x + origin.x
	y := l.box.state.rect.y + l.pad.y + origin.y - math.round(s.tracks[1].target)
	l.result.context_menu = List_Context{selected, {x + px(c, 8), y + min(l.cell.y, px(c, 32))}}
}

@(private = "file")
items_keys :: proc(c: ^Context, l: ^List) {
	selected, has := l.items.selected.?
	at := selected if has else -1
	if chosen, ok := l.result.select.?; ok do at = chosen
	started := at
	last := l.items.count - 1
	if last < 0 do return
	page := max(int(scroll_state(c, l.box.id).view.y / row_pitch(l)) - 1, 1)
	for &q, i in c.queue {
		e, is_key := q.event.(input.Key_Event)
		driven := l.keys_from != 0 && q.focus == l.keys_from
		if (q.used && !(driven && q.submitted)) || !is_key || !e.down || e.mods != {} do continue
		if !driven && !is_within(c, q.focus, l.box.id) do continue
		next := at
		#partial switch e.key {
		case .Down:
			next = items_down(at, 1, l.columns, last)
		case .Up:
			next = items_up(at, 1, l.columns, last)
		case .Page_Down:
			next = items_down(at, page, l.columns, last)
		case .Page_Up:
			next = items_up(at, page, l.columns, last)
		case .Home:
			next = 0
		case .End:
			next = last
		case .Right:
			if !l.grid do continue
			next = min(at + 1, last)
		case .Left:
			if !l.grid do continue
			next = max(at - 1, 0) if at >= 0 else last
		case .Enter:
			if at < 0 || e.repeat do continue
			l.result.activate = at
		case:
			continue
		}
		at = next
		key_use(c, i)
	}
	if at == started do return
	l.result.select = at
	item_reveal(c, l.box.id, l, at, true)
}

@(private = "file")
items_down :: proc(at, rows, columns, last: int) -> int {
	if at < 0 do return 0
	next := at + rows * columns
	if next <= last do return next
	column := at % columns
	low := last - last % columns + column
	if low > last do low = last if at / columns < last / columns else at
	return max(low, at)
}

@(private = "file")
items_up :: proc(at, rows, columns, last: int) -> int {
	if at < 0 do return last
	return max(at - rows * columns, at % columns)
}

@(private = "file")
item_begin :: proc(l: ^List, index: int) -> (item: List_Item) {
	c := l.ctx
	flags := Flags{.Clickable, .Context_Menu, .Floating}
	if l.draggable do flags += {.Drag_Source}
	b := box(c, item_id(l, index), flags)
	origin := item_origin(l, index) + l.pad
	b.place.offset = {to_dip(c, origin.x), to_dip(c, origin.y)}
	b.width, b.height = dip(to_dip(c, l.cell.x)), dip(to_dip(c, l.cell.y))
	b.axis = .Column if l.grid else .Row
	b.paint.radii = c.theme.metrics.row_radius
	selected, has := l.items.selected.?
	item.signal = signal(c, b)
	item.index = index
	item.selected = has && selected == index
	box_describe(b, .Grid_Cell if l.grid else .List_Row, "", marks = {.Selected} if item.selected else {})
	item_look(c, l, &item)

	if item.pressed && !item.selected do l.result.select = index
	if item.double_clicked do l.result.activate = index
	if item.drag_started do l.result.drag = index
	if at, asked := item.context_at.?; asked do l.result.context_menu = List_Context{index, at}
	block_push(c, b)
	return
}

@(private = "file")
item_end :: proc(l: ^List, _: int) {
	block_end(l.ctx)
}

@(private = "file")
item_look :: proc(c: ^Context, l: ^List, item: ^List_Item) {
	colors := &c.theme.colors
	item.ink, item.soft = colors.text, colors.text_muted
	if l.look == .None do return
	paint := &item.box.paint
	paint.fill = color_mix(color_alpha(colors.hover, item.hot_t), colors.down, item.down_t)
	if !item.selected do return
	switch l.look {
	case .Accent:
		paint.fill = color_mix(colors.accent, colors.accent_hover, item.hot_t)
		item.ink = colors.on_accent
		item.soft = color_alpha(colors.on_accent, 0.75)
	case .Soft:
		rest := colors.selected if c.theme.dark else color_alpha(colors.accent, 0.12)
		lit := color_mix(rest, colors.text, 0.07) if c.theme.dark else color_alpha(colors.accent, 0.18)
		paint.fill = color_mix(rest, lit, item.hot_t)
		if l.signal.focus_visible {
			paint.stroke = colors.focus_ring
			paint.stroke_width = c.theme.metrics.focus_ring_width
		}
	case .None:
	}
}

@(private = "file")
item_id :: proc(l: ^List, index: int) -> Id {
	return id_child(l.box.id, "item", int(item_key(l, index)))
}

@(private = "file")
item_key :: proc(l: ^List, index: int) -> u64 {
	return l.items.key(l.items.data, index) if l.items.key != nil else u64(index)
}

@(private = "file")
item_find :: proc(l: ^List, key: u64, near: int) -> (index: int, found: bool) {
	count := l.items.count
	if l.items.key == nil do return near, near < count
	for away in 0 ..< count + abs(near) {
		below, above := near + away, near - away
		if below >= count && above < 0 do break
		if below >= 0 && below < count && item_key(l, below) == key do return below, true
		if above >= 0 && above < count && item_key(l, above) == key do return above, true
	}
	return 0, false
}

@(private = "file")
item_origin :: proc(l: ^List, index: int) -> Vec2 {
	slots := max(l.columns - 1, 1)
	x := math.floor(f32(index % l.columns) * (l.width - l.cell.x) / f32(slots))
	return {x, f32(index / l.columns) * row_pitch(l)}
}

@(private = "file")
item_reveal :: proc(c: ^Context, id: Id, l: ^List, index: int, smooth: bool) {
	top := item_origin(l, index).y
	s := scroll_state(c, id)
	scroll_reveal(c, id, top, top + l.cell.y, smooth = smooth)
	scroll_glide(c, s)
}

@(private = "file")
row_pitch :: proc(l: ^List) -> f32 {
	return l.cell.y + l.gap.y
}

@(private = "file")
row_count :: proc(l: ^List) -> int {
	return (l.items.count + l.columns - 1) / l.columns
}

Split_Style :: struct {
	width, height: Size,
	stacked:       bool,
	gap:           Maybe(f32),
	min_first:     f32,
	max_first:     f32,
	min_second:    f32,
	reset:         f32,
}

Split :: struct {
	ctx:     ^Context,
	box:     ^Box,
	axis:    Axis,
	divider: Id,
	size:    f32,
	gap:     f32,
	result:  Split_Result,
}

Split_Result :: struct {
	size:     f32,
	dragging: bool,
	changed:  bool,
}

@(private = "file")
Split_Data :: struct {
	start:  f32,
	before: f32,
	extent: f32,
}

split_begin :: proc(c: ^Context, id: Id, size: ^f32, style: Split_Style = {}) -> Split {
	axis: Axis = .Column if style.stacked else .Row
	b := stack_box(c, id, axis, {width = style.width, height = style.height})
	b.gap = style.gap.? or_else c.theme.metrics.pane_gap
	i := 0 if axis == .Row else 1
	d := data(c, id, Split_Data)
	b.draw_data = d
	b.draw = split_check
	d.extent = b.state.rect.w if i == 0 else b.state.rect.h
	s := Split {
		ctx     = c,
		box     = b,
		axis    = axis,
		divider = id_child(id, "divider"),
		gap     = px(c, b.gap),
	}

	low := px(c, style.min_first)
	high := px(c, style.max_first) if style.max_first > 0 else math.F32_MAX
	if d.extent > 0 do high = min(high, d.extent - s.gap - px(c, style.min_second))
	high = max(high, low)
	shown := clamp(px(c, size^), low, high)

	if state, found := c.states[s.divider]; found {
		p := state.now
		if p.pressed {
			d.start = shown
			d.before = size^
		}
		s.result.dragging = press_id(c) == s.divider
		origin := press_origin(c.press) if s.result.dragging else p.press_at
		moved := c.mouse[i] - origin[i]
		if (s.result.dragging || p.released) && (moved != 0 || shown != d.start) {
			shown = clamp(d.start + moved, low, high)
			size^ = to_dip(c, shown)
		}
		if p.drag_ended && !p.released {
			size^ = d.before
			shown = clamp(px(c, size^), low, high)
		}
		if p.double_clicked && style.reset > 0 {
			size^ = style.reset
			shown = clamp(px(c, size^), low, high)
			d.start = shown
		}
		s.result.changed = (p.released || p.double_clicked) && size^ != d.before
		if p.double_clicked do d.before = size^
	}
	s.size = shown
	s.result.size = size^
	push(c, b)
	return s
}

@(deferred_in = split_pane_end, require_results)
split_first :: proc(s: ^Split) -> bool {
	b := split_pane(s, "first")
	if s.axis == .Row do b.width = dip(to_dip(s.ctx, s.size))
	else do b.height = dip(to_dip(s.ctx, s.size))
	block_push(s.ctx, b)
	return true
}

@(deferred_in = split_pane_end, require_results)
split_second :: proc(s: ^Split) -> bool {
	block_push(s.ctx, split_pane(s, "second"))
	return true
}

@(private = "file")
split_pane_end :: proc(s: ^Split) {
	block_end(s.ctx)
}

split_end :: proc(s: ^Split) -> Split_Result {
	c := s.ctx
	b := box(c, s.divider, {.Clickable, .Floating, .Keep_Focus})
	grab := dip(to_dip(c, s.gap) + SPLIT_GRAB_EXTRA)
	middle := to_dip(c, s.size + math.floor(s.gap / 2)) - grab.value / 2
	line := box_line(c, s)
	if s.axis == .Row {
		b.width, b.height = grab, fill()
		b.place.offset = {middle, 0}
		b.cursor = .Resize_EW
	} else {
		b.width, b.height = fill(), grab
		b.place.offset = {0, middle}
		b.cursor = .Resize_NS
	}
	sig := signal(c, b)
	line.lit = sig.hot_t
	line.down = anim(c, b.id, 1 if s.result.dragging else 0)
	b.draw_data = line
	b.draw = split_draw
	box_describe(b, .Splitter, "Divider", fmt.tprintf("%.0f", s.result.size))
	pop(s.box)
	return s.result
}

@(private = "file")
Split_Line :: struct {
	axis:      Axis,
	lit, down: f32,
}

@(private = "file")
box_line :: proc(c: ^Context, s: ^Split) -> ^Split_Line {
	line := frame_new(c, Split_Line)
	line.axis = s.axis
	return line
}

@(private = "file")
split_pane :: proc(s: ^Split, key: string) -> ^Box {
	return stack_box(s.ctx, id_child(s.box.id, key), .Column, {width = fill(), height = fill()})
}

@(private = "file")
split_check :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	d := (^Split_Data)(b.draw_data)
	if d.extent != (b.rect.w if b.axis == .Row else b.rect.h) do c.rebuild = true
}

@(private = "file")
split_draw :: proc(c: ^Context, b: ^Box, l: ^draw.List) {
	d := (^Split_Line)(b.draw_data)
	if d.lit <= 0 && d.down <= 0 do return
	colors := &c.theme.colors
	width := px(c, SPLIT_LINE)
	inset := px(c, c.theme.metrics.pane_radius)
	r := Rect{b.rect.x + math.floor((b.rect.w - width) / 2), b.rect.y + inset, width, b.rect.h - 2 * inset}
	if d.axis == .Column {
		r = {b.rect.x + inset, b.rect.y + math.floor((b.rect.h - width) / 2), b.rect.w - 2 * inset, width}
	}
	ink := color_mix(colors.icon_dim, colors.accent, d.down)
	draw.rect(l, r, color_alpha(ink, max(d.lit, d.down)), width / 2)
}
