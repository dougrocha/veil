package ui

import "core:math"

@(private = "file")
UNLIMITED :: f32(1e9)

@(private)
layout_measure :: proc(c: ^Context, b: ^Box, i: int) {
	content, least: f32
	along := main_axis(b) == i
	count := 0
	for child := b.first; child != nil; child = child.next {
		layout_measure(c, child, i)
		if .Floating in child.flags do continue
		count += 1
		if along {
			content += child.natural[i]
			least += child.minimum[i]
		} else {
			content = max(content, child.natural[i])
			least = max(least, child.minimum[i])
		}
	}
	gaps := px(c, b.gap) * f32(max(count - 1, 0))
	if along && .Flow not_in b.flags {
		content += gaps
		least += gaps
	}
	if .Flow in b.flags {
		if i == 0 {
			content += gaps
			least = 0
			for child := b.first; child != nil; child = child.next {
				if .Floating not_in child.flags do least = max(least, child.minimum[0])
			}
		} else {
			content = flow_place(c, b, inner_extent(c, b, 0), nil)
			least = content
		}
	}
	if b.text != nil {
		size := text_extent(c, b, i)
		content = max(content, size)
		rigid := i == 1 || (b.text.params.wrap == .None && b.text.params.trim == .None)
		least = max(least, size if rigid else 0)
	}

	frame := axis_frame(c, b, i)
	size := axis_size(b, i)
	clipped := scrolls(b, i) || .Clip in b.flags
	natural := content + frame
	minimum := (least + frame) if size.kind == .Fit && !clipped else 0
	if size.kind == .Dip {
		natural = px(c, size.value)
		minimum = natural
	}
	b.natural[i] = size_clamp(c, size, natural)
	b.minimum[i] = size_clamp(c, size, minimum)
}

@(private)
layout_assign :: proc(c: ^Context, b: ^Box, i: int, extent: f32) {
	b.extent[i] = extent
	inner := max(extent - axis_frame(c, b, i), 0)
	if main_axis(b) == i && .Flow not_in b.flags {
		distribute(c, b, i, inner)
	} else {
		for child := b.first; child != nil; child = child.next {
			if .Floating in child.flags do continue
			lines := .Flow in b.flags && i == 1
			layout_assign(c, child, i, child.natural[1] if lines else cross_extent(c, child, i, inner, scrolls(b, i)))
		}
	}
	for child := b.first; child != nil; child = child.next {
		if .Floating not_in child.flags do continue
		layout_assign(c, child, i, cross_extent(c, child, i, extent, true))
	}
}

@(private)
layout_place :: proc(c: ^Context, b: ^Box, origin: Vec2) {
	b.rect = {origin.x, origin.y, b.extent.x, b.extent.y}
	inner := box_inner(c, b)
	at := Vec2{inner.x, inner.y}
	if b.flags & {.Scroll_X, .Scroll_Y} != {} {
		at -= scroll_settle(c, b, content_extent(c, b), {inner.w, inner.h})
	}
	if .Flow in b.flags {
		flow_place(c, b, inner.w, &at)
	} else {
		stack_place(c, b, at, {inner.w, inner.h})
	}
	scrolled := at - Vec2{inner.x, inner.y}
	for child := b.first; child != nil; child = child.next {
		if .Floating not_in child.flags do continue
		p := child.place
		corner := Vec2{b.rect.x, b.rect.y} + scrolled
		spot := corner + p.at * b.extent - p.pivot * child.extent
		layout_place(c, child, {math.round(spot.x) + px(c, p.offset.x), math.round(spot.y) + px(c, p.offset.y)})
	}
}

@(private)
layout_box :: proc(c: ^Context, b: ^Box, origin, extent: Vec2) {
	layout_measure(c, b, 0)
	layout_assign(c, b, 0, extent.x)
	layout_measure(c, b, 1)
	layout_assign(c, b, 1, extent.y)
	layout_place(c, b, origin)
}

@(private = "file")
stack_place :: proc(c: ^Context, b: ^Box, at, inner: Vec2) {
	i := main_axis(b)
	j := 1 - i
	used, count := f32(0), 0
	for child := b.first; child != nil; child = child.next {
		if .Floating in child.flags do continue
		used += child.extent[i]
		count += 1
	}
	gap := px(c, b.gap)
	used += gap * f32(max(count - 1, 0))
	free := max(inner[i] - used, 0)
	cursor := at[i]
	#partial switch b.justify {
	case .Center:
		cursor += math.floor(free / 2)
	case .End:
		cursor += free
	}
	between := free if b.justify == .Between && count > 1 else 0
	slots := f32(count - 1)
	n := f32(0)
	for child := b.first; child != nil; child = child.next {
		if .Floating in child.flags do continue
		spot: Vec2
		spot[i] = cursor + (math.floor(between * n / slots) if between > 0 else 0)
		spot[j] = at[j] + align_offset(b, child, inner[j] - child.extent[j])
		layout_place(c, child, spot)
		cursor += child.extent[i] + gap
		n += 1
	}
}

@(private = "file")
flow_place :: proc(c: ^Context, b: ^Box, width: f32, at: ^Vec2) -> (height: f32) {
	gap, line_gap := px(c, b.gap), px(c, b.line_gap)
	for line := next_flowing(b.first); line != nil; {
		x, line_height := f32(0), f32(0)
		end := line
		for child := line; child != nil; child = next_flowing(child.next) {
			if child != line && x + child.extent[0] > width do break
			x += child.extent[0] + gap
			line_height = max(line_height, child.extent[1] if at != nil else child.natural[1])
			end = child
		}
		after := next_flowing(end.next)
		if at != nil {
			x = 0
			for child := line; child != after; child = next_flowing(child.next) {
				drop := align_offset(b, child, line_height - child.extent[1])
				layout_place(c, child, {at.x + x, at.y + height + drop})
				x += child.extent[0] + gap
			}
		}
		height += line_height
		if after != nil do height += line_gap
		line = after
	}
	return
}

@(private = "file")
next_flowing :: proc(b: ^Box) -> ^Box {
	b := b
	for (b != nil && .Floating in b.flags) do b = b.next
	return b
}

@(private = "file")
align_offset :: proc(b, child: ^Box, free: f32) -> f32 {
	align := child.self if child.self != .Auto else b.align
	if align == .Auto do align = .Center if b.axis == .Row else .Start
	#partial switch align {
	case .Center:
		return math.floor(max(free, 0) / 2)
	case .End:
		return max(free, 0)
	}
	return 0
}

@(private = "file")
distribute :: proc(c: ^Context, b: ^Box, i: int, inner: f32) {
	scrolling := scrolls(b, i)
	used, give, weight, reserved := f32(0), f32(0), f32(0), f32(0)
	count := 0
	for child := b.first; child != nil; child = child.next {
		if .Floating in child.flags do continue
		count += 1
		size := axis_size(child, i)
		base := child.natural[i]
		#partial switch size.kind {
		case .Fill:
			weight += fill_weight(size)
			reserved += child.minimum[i]
			child.extent[i] = -1
			continue
		case .Percent:
			base = size_clamp(c, size, math.round(inner * size.value))
		}
		child.extent[i] = base
		used += base
		give += max(base - child.minimum[i], 0)
	}
	used += px(c, b.gap) * f32(max(count - 1, 0))

	if used + reserved > inner && give > 0 && !scrolling {
		need := min(used + reserved - inner, give)
		left := need
		for child := b.first; child != nil; child = child.next {
			if .Floating in child.flags || child.extent[i] < 0 do continue
			room := max(child.extent[i] - child.minimum[i], 0)
			cut := min(math.ceil(need * room / give), room, left)
			child.extent[i] -= cut
			left -= cut
			used -= cut
		}
	}

	space := max(inner - used, 0)
	for settled := false; weight > 0 && !settled; {
		// As in CSS flexbox, only the bounds on the side of the total violation are pinned: the
		// others may stop applying once those have taken their space.
		violation := f32(0)
		for child := b.first; child != nil; child = child.next {
			if .Floating in child.flags || child.extent[i] >= 0 do continue
			share, bounded := fill_share(c, child, i, space, weight, scrolling)
			violation += bounded - share
		}
		settled = true
		pinned, pinned_weight := f32(0), f32(0)
		for child := b.first; child != nil; child = child.next {
			if .Floating in child.flags || child.extent[i] >= 0 do continue
			share, bounded := fill_share(c, child, i, space, weight, scrolling)
			if bounded == share || (violation > 0 && bounded < share) || (violation < 0 && bounded > share) do continue
			child.extent[i] = bounded
			pinned += bounded
			pinned_weight += fill_weight(axis_size(child, i))
			settled = false
		}
		space = max(space - pinned, 0)
		weight -= pinned_weight
	}
	for child := b.first; child != nil; child = child.next {
		if .Floating in child.flags do continue
		if child.extent[i] < 0 {
			w := fill_weight(axis_size(child, i))
			share := math.floor(space * w / weight + 0.001) if w < weight else space
			child.extent[i] = share
			space -= share
			weight -= w
		}
		layout_assign(c, child, i, child.extent[i])
	}
}

@(private = "file")
fill_share :: proc(c: ^Context, child: ^Box, i: int, space, weight: f32, scrolling: bool) -> (share, bounded: f32) {
	size := axis_size(child, i)
	share = space * fill_weight(size) / weight
	low := child.natural[i] if scrolling else 0
	return share, size_clamp(c, size, max(share, low))
}

@(private = "file")
cross_extent :: proc(c: ^Context, child: ^Box, i: int, inner: f32, unbounded: bool) -> f32 {
	size := axis_size(child, i)
	switch size.kind {
	case .Dip:
		return child.natural[i]
	case .Fill:
		return size_clamp(c, size, inner)
	case .Percent:
		return size_clamp(c, size, math.round(inner * size.value))
	case .Fit:
		return child.natural[i] if unbounded else max(min(child.natural[i], inner), child.minimum[i])
	}
	return child.natural[i]
}

@(private = "file")
content_extent :: proc(c: ^Context, b: ^Box) -> (content: Vec2) {
	i := main_axis(b)
	if .Flow in b.flags {
		width := inner_extent(c, b, 0)
		return {width, flow_place(c, b, width, nil)}
	}
	count := 0
	for child := b.first; child != nil; child = child.next {
		if .Floating in child.flags do continue
		count += 1
		content[i] += child.extent[i]
		content[1 - i] = max(content[1 - i], child.extent[1 - i])
	}
	content[i] += px(c, b.gap) * f32(max(count - 1, 0))
	return
}

@(private = "file")
text_extent :: proc(c: ^Context, b: ^Box, i: int) -> f32 {
	t := b.text
	if i == 0 {
		t.natural = box_measure_text(c, t, 0)
		return t.natural.x
	}
	width := inner_extent(c, b, 0)
	t.bounded = width < t.natural.x && (t.params.wrap != .None || t.params.trim != .None)
	t.size = box_measure_text(c, t, max(width, 1)) if t.bounded else t.natural
	return t.size.y
}

@(private)
layout_natural :: proc(c: ^Context, b: ^Box, i: int, available: f32) -> f32 {
	size := axis_size(b, i)
	#partial switch size.kind {
	case .Fill:
		return size_clamp(c, size, available)
	case .Percent:
		return size_clamp(c, size, math.round(available * size.value))
	case .Dip:
		return b.natural[i]
	}
	return min(b.natural[i], max(available, b.minimum[i]))
}

@(private = "file")
main_axis :: proc(b: ^Box) -> int {
	return 0 if b.axis == .Row else 1
}

@(private = "file")
axis_size :: proc(b: ^Box, i: int) -> Size {
	return b.width if i == 0 else b.height
}

@(private = "file")
axis_frame :: proc(c: ^Context, b: ^Box, i: int) -> f32 {
	return px(c, b.pad[i]) + px(c, b.pad[i + 2])
}

@(private = "file")
inner_extent :: proc(c: ^Context, b: ^Box, i: int) -> f32 {
	return max(b.extent[i] - axis_frame(c, b, i), 0)
}

@(private = "file")
scrolls :: proc(b: ^Box, i: int) -> bool {
	return (.Scroll_X if i == 0 else .Scroll_Y) in b.flags
}

@(private = "file")
fill_weight :: proc(size: Size) -> f32 {
	return size.value if size.value > 0 else 1
}

@(private = "file")
size_clamp :: proc(c: ^Context, size: Size, v: f32) -> f32 {
	high := px(c, size.max) if size.max > 0 else UNLIMITED
	return clamp(v, px(c, size.min), max(high, px(c, size.min)))
}
