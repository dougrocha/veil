package text

import "base:runtime"

Vec2 :: [2]f32

Rect :: struct {
	x, y, w, h: f32,
}

Style :: struct {
	family:   Family,
	weight:   u16,
	size_dip: f32,
	italic:   bool,
	tabular:  bool,
}

Span :: struct {
	start, end: int,
	weight:     u16,
	color:      u8,
}

Wrap :: enum u8 {
	None,
	Word,
	Anywhere,
}

Trim :: enum u8 {
	None,
	Ellipsis,
}

Align :: enum u8 {
	Start,
	Center,
	End,
}

Params :: struct {
	style:       Style,
	scale:       f32,
	max_width:   f32,
	max_lines:   int,
	wrap:        Wrap,
	trim:        Trim,
	align:       Align,
	line_height: f32,
}

Placed_Glyph :: struct {
	pos:   Vec2,
	size:  f32,
	face:  Face_Id,
	id:    u16,
	color: u8,
}

Line :: struct {
	bytes:    [2]int,
	glyphs:   [2]int,
	clusters: [2]int,
	trailing: int,
	newline:  int,
	top:      f32,
	height:   f32,
	baseline: f32,
	left:     f32,
	width:    f32,
	trimmed:  bool,
}

Cluster_Flag :: enum u8 {
	Rtl,
	Whitespace,
	Newline,
	Soft_Hyphen,
	Wrap_After,
	Word_Start,
	Hidden,
}

Cluster_Flags :: bit_set[Cluster_Flag;u8]

Cluster :: struct {
	bytes:  [2]int,
	x0, x1: f32,
	line:   int,
	flags:  Cluster_Flags,
}

Layout :: struct {
	size:     Vec2,
	lines:    []Line,
	glyphs:   []Placed_Glyph,
	clusters: []Cluster,
	visual:   []int,
	text_len: int,
	trimmed:  bool,
}

Unit :: enum u8 {
	Grapheme,
	Word,
	Line,
	Document,
}

layout_destroy :: proc(l: ^Layout, allocator := context.allocator) {
	delete(l.lines, allocator)
	delete(l.glyphs, allocator)
	delete(l.clusters, allocator)
	delete(l.visual, allocator)
	l^ = {}
}

params_scale :: proc(p: Params) -> f32 {
	return p.scale if p.scale > 0 else 1
}

params_em :: proc(p: Params) -> f32 {
	return p.style.size_dip * params_scale(p)
}

line_at_y :: proc(l: ^Layout, y: f32) -> int {
	if len(l.lines) == 0 {
		return -1
	}
	for line, i in l.lines {
		if y < line.top + line.height {
			return i
		}
	}
	return len(l.lines) - 1
}

line_of_byte :: proc(l: ^Layout, byte: int) -> int {
	if len(l.lines) == 0 {
		return -1
	}
	for line, i in l.lines {
		if byte < line.bytes[1] {
			return i
		}
	}
	return len(l.lines) - 1
}

cluster_at_byte :: proc(l: ^Layout, byte: int) -> int {
	lo, hi := 0, len(l.clusters)
	for lo < hi {
		mid := (lo + hi) / 2
		if l.clusters[mid].bytes[1] <= byte {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	if lo < len(l.clusters) && l.clusters[lo].bytes[0] <= byte {
		return lo
	}
	return -1
}

line_visual :: proc(l: ^Layout, line: int) -> []int {
	r := l.lines[line].clusters
	return l.visual[r[0]:r[1]]
}

cluster_left_edge :: proc(c: Cluster) -> int {
	return c.bytes[1] if .Rtl in c.flags else c.bytes[0]
}

cluster_right_edge :: proc(c: Cluster) -> int {
	return c.bytes[0] if .Rtl in c.flags else c.bytes[1]
}

cluster_leading_x :: proc(c: Cluster) -> f32 {
	return c.x1 if .Rtl in c.flags else c.x0
}

cluster_trailing_x :: proc(c: Cluster) -> f32 {
	return c.x0 if .Rtl in c.flags else c.x1
}

hit :: proc(l: ^Layout, point: Vec2) -> int {
	li := line_at_y(l, point.y)
	if li < 0 {
		return 0
	}
	order := line_visual(l, li)
	first, last := -1, -1
	for index in order {
		if l.clusters[index].flags & {.Hidden, .Newline} != {} {
			continue
		}
		if first < 0 {
			first = index
		}
		last = index
	}
	if first < 0 {
		return l.lines[li].bytes[0]
	}
	if point.x < l.clusters[first].x0 {
		return cluster_left_edge(l.clusters[first])
	}
	for index in order {
		c := l.clusters[index]
		if c.flags & {.Hidden, .Newline} != {} || point.x >= c.x1 {
			continue
		}
		if point.x < (c.x0 + c.x1) / 2 {
			return cluster_left_edge(c)
		}
		return cluster_right_edge(c)
	}
	return cluster_right_edge(l.clusters[last])
}

caret :: proc(l: ^Layout, byte: int) -> Rect {
	li := line_of_byte(l, byte)
	if li < 0 {
		return {}
	}
	line := l.lines[li]
	x := line.left
	ci := cluster_at_byte(l, byte)
	switch {
	case ci >= 0 && l.clusters[ci].line == li:
		x = cluster_leading_x(l.clusters[ci])
	case line.clusters[1] > line.clusters[0]:
		x = cluster_trailing_x(l.clusters[line.clusters[1] - 1])
	}
	return {x, line.top, 0, line.height}
}

selection :: proc(l: ^Layout, lo, hi: int, out: ^[dynamic]Rect) {
	start, end := min(lo, hi), max(lo, hi)
	if start == end {
		return
	}
	for line, li in l.lines {
		if line.bytes[1] <= start || line.bytes[0] >= end {
			continue
		}
		open := false
		current: Rect
		for index in line_visual(l, li) {
			c := l.clusters[index]
			if .Hidden in c.flags || c.bytes[0] >= end || c.bytes[1] <= start {
				if open {
					append(out, current)
					open = false
				}
				continue
			}
			if c.x1 <= c.x0 {
				continue
			}
			if open && c.x0 <= current.x + current.w {
				current.w = max(current.w, c.x1 - current.x)
				continue
			}
			if open {
				append(out, current)
			}
			current = {c.x0, line.top, c.x1 - c.x0, line.height}
			open = true
		}
		if open {
			append(out, current)
		}
	}
}

boundary :: proc(l: ^Layout, byte: int, unit: Unit, forward: bool) -> int {
	switch unit {
	case .Grapheme, .Word:
		need: Cluster_Flags = {.Word_Start} if unit == .Word else {}
		if forward {
			for c in l.clusters {
				if c.bytes[0] > byte && need <= c.flags {
					return c.bytes[0]
				}
			}
			return l.text_len
		}
		#reverse for c in l.clusters {
			if c.bytes[0] < byte && need <= c.flags {
				return c.bytes[0]
			}
		}
		return 0
	case .Line:
		li := line_of_byte(l, byte)
		if li < 0 {
			return 0
		}
		line := l.lines[li]
		return line.bytes[1] - line.newline if forward else line.bytes[0]
	case .Document:
		return l.text_len if forward else 0
	}
	return byte
}

layout_finish :: proc(l: ^Layout, allocator: runtime.Allocator) {
	l.visual = make([]int, len(l.clusters), allocator)
	for &line, li in l.lines {
		r := line.clusters
		order := l.visual[r[0]:r[1]]
		for &v, i in order {
			v = r[0] + i
		}
		for i in 1 ..< len(order) {
			for j := i; j > 0 && l.clusters[order[j]].x0 < l.clusters[order[j - 1]].x0; j -= 1 {
				order[j], order[j - 1] = order[j - 1], order[j]
			}
		}
		for ci in r[0] ..< r[1] {
			l.clusters[ci].line = li
		}
	}
	for &c, i in l.clusters {
		if c.flags & {.Whitespace, .Newline} != {} {
			continue
		}
		if i == 0 || l.clusters[i - 1].flags & {.Whitespace, .Newline, .Wrap_After} != {} {
			c.flags += {.Word_Start}
		}
	}
	l.trimmed = false
	for line in l.lines {
		l.trimmed ||= line.trimmed
	}
}
