package text

import "base:runtime"
import "core:strings"
import "core:unicode/utf8"

EDIT_UNDO_LIMIT :: 256

Affinity :: enum u8 {
	Downstream,
	Upstream,
}

Preedit :: struct {
	text:   string,
	cursor: int,
	target: [2]int,
}

Edit_Op :: enum u8 {
	Left,
	Right,
	Up,
	Down,
	Word_Left,
	Word_Right,
	Line_Start,
	Line_End,
	Doc_Start,
	Doc_End,
	Backspace,
	Delete,
	Delete_Word_Back,
	Delete_Word_Forward,
	Select_All,
	Cut,
	Copy,
	Paste,
	Undo,
	Redo,
	Newline,
}

Edit_Kind :: enum u8 {
	Other,
	Typing,
	Delete_Back,
	Delete_Forward,
}

Edit_Change :: struct {
	at:       int,
	removed:  [dynamic]u8,
	inserted: [dynamic]u8,
	before:   [2]int,
	after:    [2]int,
	kind:     Edit_Kind,
}

Select_Unit :: enum u8 {
	Grapheme,
	Word,
	Paragraph,
}

Edit :: struct {
	buf:         [dynamic]u8,
	cursor:      int,
	anchor:      int,
	affinity:    Affinity,
	preedit:     Preedit,
	preedit_buf: [dynamic]u8,
	multiline:   bool,
	desired_x:   f32,
	keep_x:      bool,
	undo:        [dynamic]Edit_Change,
	redo:        [dynamic]Edit_Change,
	coalesce:    bool,
	drag_unit:   Select_Unit,
	drag_origin: [2]int,
	allocator:   runtime.Allocator,
}

Edit_Result :: struct {
	edited: bool,
	moved:  bool,
	copied: string,
}

Edit_Display :: struct {
	text:      string,
	caret:     int,
	selection: [2]int,
	composing: [2]int,
	target:    [2]int,
}

edit_init :: proc(e: ^Edit, multiline := false, initial := "", allocator := context.allocator) {
	e^ = {}
	e.allocator = allocator
	e.multiline = multiline
	e.buf.allocator = allocator
	e.preedit_buf.allocator = allocator
	e.undo.allocator = allocator
	e.redo.allocator = allocator
	edit_set_text(e, initial)
}

edit_destroy :: proc(e: ^Edit) {
	history_clear(&e.undo)
	history_clear(&e.redo)
	delete(e.undo)
	delete(e.redo)
	delete(e.buf)
	delete(e.preedit_buf)
	e^ = {}
}

edit_set_text :: proc(e: ^Edit, s: string) {
	clear(&e.buf)
	edit_append_clean(e, &e.buf, s)
	history_clear(&e.undo)
	history_clear(&e.redo)
	clear(&e.preedit_buf)
	e.preedit = {}
	e.cursor = len(e.buf)
	e.anchor = e.cursor
	e.affinity = .Downstream
	e.keep_x = false
	e.coalesce = false
	e.drag_unit = .Grapheme
}

edit_text :: proc(e: ^Edit) -> string {
	return string(e.buf[:])
}

edit_selection :: proc(e: ^Edit) -> (lo, hi: int) {
	return min(e.cursor, e.anchor), max(e.cursor, e.anchor)
}

edit_selected_text :: proc(e: ^Edit) -> string {
	lo, hi := edit_selection(e)
	return string(e.buf[lo:hi])
}

edit_composing :: proc(e: ^Edit) -> bool {
	return len(e.preedit.text) > 0
}

edit_can_undo :: proc(e: ^Edit) -> bool {
	return len(e.undo) > 0
}

edit_can_redo :: proc(e: ^Edit) -> bool {
	return len(e.redo) > 0
}

edit_display :: proc(e: ^Edit, allocator := context.temp_allocator) -> Edit_Display {
	if !edit_composing(e) {
		return {
			text = string(e.buf[:]),
			caret = e.cursor,
			selection = {e.anchor, e.cursor},
			composing = {e.cursor, e.cursor},
			target = {e.cursor, e.cursor},
		}
	}
	at := e.cursor
	p := e.preedit
	composed := strings.concatenate({string(e.buf[:at]), p.text, string(e.buf[at:])}, allocator)
	caret := at + p.cursor
	return {
		text = composed,
		caret = caret,
		selection = {caret, caret},
		composing = {at, at + len(p.text)},
		target = {at + p.target[0], at + p.target[1]},
	}
}

edit_layout_fresh :: proc(e: ^Edit, l: ^Layout) -> bool {
	return l != nil && l.text_len == len(e.buf) && len(l.lines) > 0
}

edit_caret_line :: proc(e: ^Edit, l: ^Layout) -> int {
	li := line_of_byte(l, e.cursor)
	if li > 0 && e.affinity == .Upstream && e.cursor == l.lines[li].bytes[0] && soft_break(l, li - 1) {
		return li - 1
	}
	return li
}

edit_caret :: proc(e: ^Edit, l: ^Layout) -> Rect {
	li := edit_caret_line(e, l)
	if li < 0 {
		return {}
	}
	if li == line_of_byte(l, e.cursor) {
		return caret(l, e.cursor)
	}
	line := l.lines[li]
	x := line.left
	if line.clusters[1] > line.clusters[0] {
		x = cluster_trailing_x(l.clusters[line.clusters[1] - 1])
	}
	return {x, line.top, 0, line.height}
}

edit_insert :: proc(e: ^Edit, s: string) -> (changed: bool) {
	clear(&e.preedit_buf)
	e.preedit = {}
	return edit_insert_kind(e, s, .Typing)
}

edit_preedit :: proc(e: ^Edit, p: Preedit) {
	if len(p.text) > 0 && !edit_composing(e) && e.cursor != e.anchor {
		lo, hi := edit_selection(e)
		edit_replace(e, lo, hi, "", .Other)
	}
	clear(&e.preedit_buf)
	append(&e.preedit_buf, p.text)
	n := len(e.preedit_buf)
	e.preedit = {
		text   = string(e.preedit_buf[:]),
		cursor = clamp(p.cursor, 0, n),
		target = {clamp(p.target[0], 0, n), clamp(p.target[1], 0, n)},
	}
	e.keep_x = false
	e.coalesce = false
}

edit_op :: proc(
	e: ^Edit,
	l: ^Layout,
	op: Edit_Op,
	extend := false,
	paste := "",
	allocator := context.temp_allocator,
) -> (
	r: Edit_Result,
) {
	if edit_composing(e) {
		return
	}
	before := edit_mark(e)
	fresh := edit_layout_fresh(e, l)
	keep_x := false
	switch op {
	case .Left, .Right:
		forward := op == .Right
		if !extend && e.cursor != e.anchor {
			lo, hi := edit_selection(e)
			edit_place(e, hi if forward else lo, false)
		} else if fresh {
			edit_place(e, grapheme_step(e, l, e.cursor, forward), extend)
		}
	case .Up, .Down:
		if fresh {
			edit_vertical(e, l, op == .Down, extend)
			keep_x = true
		}
	case .Word_Left, .Word_Right:
		if fresh {
			edit_place(e, word_stop(l, e.cursor, op == .Word_Right), extend)
		}
	case .Line_Start, .Line_End:
		if fresh {
			edit_line_edge(e, l, op == .Line_End, extend)
		}
	case .Doc_Start:
		edit_place(e, 0, extend)
	case .Doc_End:
		edit_place(e, len(e.buf), extend)
	case .Select_All:
		e.anchor = 0
		e.cursor = len(e.buf)
		e.affinity = .Downstream
	case .Backspace, .Delete, .Delete_Word_Back, .Delete_Word_Forward:
		r.edited = edit_delete(e, l, op, fresh)
	case .Cut, .Copy:
		if e.cursor != e.anchor {
			r.copied = strings.clone(edit_selected_text(e), allocator)
			if op == .Cut {
				lo, hi := edit_selection(e)
				r.edited = edit_replace(e, lo, hi, "", .Other)
			}
		}
	case .Paste:
		r.edited = edit_insert_kind(e, paste, .Other)
	case .Undo:
		r.edited = edit_undo(e)
	case .Redo:
		r.edited = edit_redo(e)
	case .Newline:
		if e.multiline {
			r.edited = edit_insert_kind(e, "\n", .Other)
		}
	}
	e.keep_x = keep_x
	if !r.edited {
		e.coalesce = false
	}
	r.moved = edit_mark(e) != before
	return
}

edit_click :: proc(e: ^Edit, l: ^Layout, point: Vec2, clicks: int, extend: bool) -> (moved: bool) {
	if edit_composing(e) || !edit_layout_fresh(e, l) {
		return false
	}
	before := edit_mark(e)
	b, upstream := edit_hit(l, point)
	e.keep_x = false
	e.coalesce = false
	switch {
	case clicks <= 1:
		e.drag_unit = .Grapheme
		edit_place(e, b, extend)
		if upstream {
			e.affinity = .Upstream
		}
	case extend:
		e.drag_unit = .Word if clicks == 2 else .Paragraph
		e.drag_origin = {e.anchor, e.anchor}
		edit_drag_to(e, l, b)
	case:
		e.drag_unit = .Word if clicks == 2 else .Paragraph
		e.drag_origin = unit_range(e, l, b, e.drag_unit)
		e.anchor = e.drag_origin[0]
		e.cursor = e.drag_origin[1]
		e.affinity = .Downstream
	}
	return edit_mark(e) != before
}

edit_drag :: proc(e: ^Edit, l: ^Layout, point: Vec2) -> (moved: bool) {
	if edit_composing(e) || !edit_layout_fresh(e, l) {
		return false
	}
	before := edit_mark(e)
	b, upstream := edit_hit(l, point)
	if e.drag_unit == .Grapheme {
		e.cursor = b
		e.affinity = .Upstream if upstream else .Downstream
	} else {
		edit_drag_to(e, l, b)
	}
	return edit_mark(e) != before
}

@(private = "file")
Edit_Mark :: struct {
	cursor, anchor: int,
	affinity:       Affinity,
	len:            int,
}

@(private = "file")
edit_mark :: proc(e: ^Edit) -> Edit_Mark {
	return {e.cursor, e.anchor, e.affinity, len(e.buf)}
}

@(private = "file")
soft_break :: proc(l: ^Layout, li: int) -> bool {
	return li + 1 < len(l.lines) && l.lines[li].newline == 0
}

@(private = "file")
edit_place :: proc(e: ^Edit, byte: int, extend: bool) {
	e.cursor = clamp(byte, 0, len(e.buf))
	if !extend {
		e.anchor = e.cursor
	}
	e.affinity = .Downstream
}

@(private = "file")
edit_hit :: proc(l: ^Layout, point: Vec2) -> (byte: int, upstream: bool) {
	byte = hit(l, point)
	li := line_at_y(l, point.y)
	if li >= 0 {
		line := l.lines[li]
		upstream = byte == line.bytes[1] && byte > line.bytes[0] && soft_break(l, li)
	}
	return
}

@(private = "file")
edit_vertical :: proc(e: ^Edit, l: ^Layout, down: bool, extend: bool) {
	if !e.keep_x {
		e.desired_x = edit_caret(e, l).x
	}
	target := edit_caret_line(e, l) + (1 if down else -1)
	if target < 0 {
		edit_place(e, 0, extend)
		return
	}
	if target >= len(l.lines) {
		edit_place(e, len(e.buf), extend)
		return
	}
	line := l.lines[target]
	b, upstream := edit_hit(l, {e.desired_x, line.top + line.height / 2})
	edit_place(e, b, extend)
	if upstream {
		e.affinity = .Upstream
	}
}

@(private = "file")
edit_line_edge :: proc(e: ^Edit, l: ^Layout, to_end: bool, extend: bool) {
	li := edit_caret_line(e, l)
	line := l.lines[li]
	if !to_end {
		edit_place(e, line.bytes[0], extend)
		return
	}
	end := line.bytes[1] - line.newline
	edit_place(e, end, extend)
	if soft_break(l, li) && end > line.bytes[0] {
		e.affinity = .Upstream
	}
}

@(private = "file")
grapheme_step :: proc(e: ^Edit, l: ^Layout, byte: int, forward: bool) -> int {
	b := boundary(l, byte, .Grapheme, forward)
	if b > 0 && b < len(e.buf) && splits_regional_pair(e.buf[:], b) {
		b = boundary(l, b, .Grapheme, forward)
	}
	return b
}

@(private = "file")
is_regional_indicator :: proc(r: rune) -> bool {
	return r >= 0x1F1E6 && r <= 0x1F1FF
}

@(private = "file")
splits_regional_pair :: proc(buf: []u8, b: int) -> bool {
	next, _ := utf8.decode_rune(buf[b:])
	if !is_regional_indicator(next) {
		return false
	}
	before := 0
	for i := b; i > 0; {
		r, size := utf8.decode_last_rune(buf[:i])
		if !is_regional_indicator(r) {
			break
		}
		before += 1
		i -= size
	}
	return before % 2 == 1
}

@(private = "file")
word_stop_at :: proc(l: ^Layout, i: int) -> bool {
	c := l.clusters[i]
	if .Hidden in c.flags {
		return false
	}
	return .Word_Start in c.flags || .Newline in c.flags || (i > 0 && .Newline in l.clusters[i - 1].flags)
}

@(private = "file")
word_stop :: proc(l: ^Layout, byte: int, forward: bool) -> int {
	if forward {
		for c, i in l.clusters {
			if c.bytes[0] > byte && word_stop_at(l, i) {
				return c.bytes[0]
			}
		}
		return l.text_len
	}
	#reverse for c, i in l.clusters {
		if c.bytes[0] < byte && word_stop_at(l, i) {
			return c.bytes[0]
		}
	}
	return 0
}

@(private = "file")
unit_range :: proc(e: ^Edit, l: ^Layout, byte: int, unit: Select_Unit) -> [2]int {
	switch unit {
	case .Grapheme:
		return {byte, byte}
	case .Word:
		return word_range(l, byte)
	case .Paragraph:
		return paragraph_range(e, byte)
	}
	return {byte, byte}
}

@(private = "file")
word_range :: proc(l: ^Layout, byte: int) -> [2]int {
	ci := cluster_at_byte(l, byte)
	if (ci < 0 || .Newline in l.clusters[ci].flags) && byte > 0 {
		ci = cluster_at_byte(l, byte - 1)
	}
	if ci < 0 || l.clusters[ci].flags & {.Newline, .Hidden} != {} {
		return {byte, byte}
	}
	c := l.clusters[ci]
	if .Whitespace in c.flags {
		lo, hi := ci, ci
		for lo > 0 && l.clusters[lo - 1].flags & {.Whitespace, .Newline} == {.Whitespace} {
			lo -= 1
		}
		for hi + 1 < len(l.clusters) && l.clusters[hi + 1].flags & {.Whitespace, .Newline} == {.Whitespace} {
			hi += 1
		}
		return {l.clusters[lo].bytes[0], l.clusters[hi].bytes[1]}
	}
	start := c.bytes[0] if word_stop_at(l, ci) else word_stop(l, c.bytes[0], false)
	return {start, word_stop(l, c.bytes[0], true)}
}

@(private = "file")
paragraph_range :: proc(e: ^Edit, byte: int) -> [2]int {
	start := byte
	for start > 0 && e.buf[start - 1] != '\n' {
		start -= 1
	}
	end := byte
	for end < len(e.buf) && e.buf[end] != '\n' {
		end += 1
	}
	if end < len(e.buf) {
		end += 1
	}
	return {start, end}
}

@(private = "file")
edit_drag_to :: proc(e: ^Edit, l: ^Layout, byte: int) {
	r := unit_range(e, l, byte, e.drag_unit)
	origin := e.drag_origin
	if r[0] < origin[0] {
		e.anchor = origin[1]
		e.cursor = r[0]
	} else {
		e.anchor = origin[0]
		e.cursor = max(r[1], origin[1])
	}
	e.affinity = .Downstream
}

@(private = "file")
edit_delete :: proc(e: ^Edit, l: ^Layout, op: Edit_Op, fresh: bool) -> bool {
	if e.cursor != e.anchor {
		lo, hi := edit_selection(e)
		return edit_replace(e, lo, hi, "", .Other)
	}
	if !fresh {
		return false
	}
	at := e.cursor
	#partial switch op {
	case .Backspace:
		return edit_replace(e, grapheme_step(e, l, at, false), at, "", .Delete_Back)
	case .Delete:
		return edit_replace(e, at, grapheme_step(e, l, at, true), "", .Delete_Forward)
	case .Delete_Word_Back:
		return edit_replace(e, word_stop(l, at, false), at, "", .Other)
	case .Delete_Word_Forward:
		return edit_replace(e, at, word_stop(l, at, true), "", .Other)
	}
	return false
}

@(private = "file")
edit_insert_kind :: proc(e: ^Edit, s: string, kind: Edit_Kind) -> bool {
	clean := make([dynamic]u8, context.temp_allocator)
	edit_append_clean(e, &clean, s)
	lo, hi := edit_selection(e)
	return edit_replace(e, lo, hi, string(clean[:]), kind)
}

@(private = "file")
edit_append_clean :: proc(e: ^Edit, out: ^[dynamic]u8, s: string) {
	line_break := "\n" if e.multiline else " "
	for i := 0; i < len(s); {
		r, n := utf8.decode_rune_in_string(s[i:])
		switch {
		case r == '\r':
			append(out, line_break)
			if i + 1 < len(s) && s[i + 1] == '\n' {
				n += 1
			}
		case r == '\n':
			append(out, line_break)
		case r == utf8.RUNE_ERROR && n <= 1:
			append(out, "\uFFFD")
		case r == '\t' || (r >= 0x20 && r != 0x7f && !(r >= 0x80 && r < 0xa0)):
			append(out, s[i:i + n])
		}
		i += n
	}
}

@(private = "file")
edit_replace :: proc(e: ^Edit, lo, hi: int, s: string, kind: Edit_Kind) -> bool {
	if lo == hi && len(s) == 0 {
		return false
	}
	before := [2]int{e.cursor, e.anchor}
	removed := string(e.buf[lo:hi])
	top: ^Edit_Change
	if e.coalesce && kind != .Other && len(e.undo) > 0 {
		last := &e.undo[len(e.undo) - 1]
		if last.kind == kind {
			switch kind {
			case .Typing:
				if lo == hi && last.at + len(last.inserted) == lo {
					append(&last.inserted, s)
					top = last
				}
			case .Delete_Back:
				if len(s) == 0 && len(last.inserted) == 0 && hi == last.at {
					inject_at(&last.removed, 0, removed)
					last.at = lo
					top = last
				}
			case .Delete_Forward:
				if len(s) == 0 && len(last.inserted) == 0 && lo == last.at {
					append(&last.removed, removed)
					top = last
				}
			case .Other:
			}
		}
	}
	if top == nil {
		if len(e.undo) >= EDIT_UNDO_LIMIT {
			change_free(&e.undo[0])
			ordered_remove(&e.undo, 0)
		}
		change := Edit_Change {
			at     = lo,
			before = before,
			kind   = kind,
		}
		change.removed.allocator = e.allocator
		change.inserted.allocator = e.allocator
		append(&change.removed, removed)
		append(&change.inserted, s)
		append(&e.undo, change)
		top = &e.undo[len(e.undo) - 1]
	}
	history_clear(&e.redo)
	remove_range(&e.buf, lo, hi)
	inject_at(&e.buf, lo, s)
	e.cursor = lo + len(s)
	e.anchor = e.cursor
	e.affinity = .Downstream
	e.drag_unit = .Grapheme // drag_origin points into the old text
	top.after = {e.cursor, e.anchor}
	e.coalesce = kind != .Other
	return true
}

@(private = "file")
edit_undo :: proc(e: ^Edit) -> bool {
	change, ok := pop_safe(&e.undo)
	if !ok {
		return false
	}
	remove_range(&e.buf, change.at, change.at + len(change.inserted))
	inject_at(&e.buf, change.at, string(change.removed[:]))
	e.cursor, e.anchor = change.before[0], change.before[1]
	e.affinity = .Downstream
	e.coalesce = false
	e.drag_unit = .Grapheme
	append(&e.redo, change)
	return true
}

@(private = "file")
edit_redo :: proc(e: ^Edit) -> bool {
	change, ok := pop_safe(&e.redo)
	if !ok {
		return false
	}
	remove_range(&e.buf, change.at, change.at + len(change.removed))
	inject_at(&e.buf, change.at, string(change.inserted[:]))
	e.cursor, e.anchor = change.after[0], change.after[1]
	e.affinity = .Downstream
	e.coalesce = false
	e.drag_unit = .Grapheme
	append(&e.undo, change)
	return true
}

@(private = "file")
change_free :: proc(c: ^Edit_Change) {
	delete(c.removed)
	delete(c.inserted)
}

@(private = "file")
history_clear :: proc(h: ^[dynamic]Edit_Change) {
	for &c in h {
		change_free(&c)
	}
	clear(h)
}
