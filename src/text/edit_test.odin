package text

import "core:strings"
import "core:testing"

@(private = "file")
FAMILY :: "👨‍👩‍👧"
@(private = "file")
ACUTE :: "e\u0301"
@(private = "file")
FLAG :: "🇯🇵"
@(private = "file")
THUMB :: "👍🏽"
@(private = "file")
KEYCAP :: "1️⃣"
@(private = "file")
SHALOM :: "שלום"
@(private = "file")
BISMI :: "بِسْمِ"

@(private = "file")
Key :: struct {
	op:     Edit_Op,
	extend: bool,
}

@(private = "file")
Type :: distinct string

@(private = "file")
Paste :: distinct string

@(private = "file")
Click :: struct {
	byte:   int,
	clicks: int,
	extend: bool,
}

@(private = "file")
Drag :: struct {
	byte: int,
}

@(private = "file")
Action :: union {
	Key,
	Type,
	Paste,
	Click,
	Drag,
}

@(private = "file")
Step :: struct {
	act:    Action,
	want:   string,
	copied: string,
}

@(private = "file")
Case :: struct {
	name:      string,
	start:     string,
	multiline: bool,
	steps:     []Step,
}

@(private = "file")
Bench :: struct {
	sys:    System,
	layout: Layout,
	params: Params,
}

@(private = "file")
bench_init :: proc(b: ^Bench, width: f32 = 0, loc := #caller_location) -> bool {
	test_text_system(&b.sys, loc = loc) or_return
	b.params = Params {
		style = {family = .UI, weight = 400, size_dip = 14},
		max_width = width,
		wrap = .Word,
	}
	return true
}

@(private = "file")
bench_destroy :: proc(b: ^Bench) {
	layout_destroy(&b.layout)
	system_destroy(&b.sys)
}

@(private = "file")
bench_layout :: proc(b: ^Bench, str: string) -> ^Layout {
	layout_destroy(&b.layout)
	b.layout, _ = layout_make(&b.sys, str, b.params)
	return &b.layout
}

// One line of n one-byte letters, ten pixels each, for checks that need a fresh layout but no engine.
@(private = "file")
ascii_line :: proc(n: int) -> Layout {
	lines := make([]Line, 1, context.temp_allocator)
	lines[0] = {bytes = {0, n}, clusters = {0, n}, height = 20}
	clusters := make([]Cluster, n, context.temp_allocator)
	visual := make([]int, n, context.temp_allocator)
	for &c, i in clusters {
		c = {bytes = {i, i + 1}, x0 = f32(i * 10), x1 = f32(i * 10 + 10)}
		visual[i] = i
	}
	return {lines = lines, clusters = clusters, visual = visual, text_len = n}
}

@(private = "file")
state_parse :: proc(s: string) -> (str: string, cursor, anchor: int) {
	out := strings.builder_make(context.temp_allocator)
	cursor, anchor = -1, -1
	for i := 0; i < len(s); i += 1 {
		switch s[i] {
		case '|':
			cursor = strings.builder_len(out)
		case '^':
			anchor = strings.builder_len(out)
		case:
			strings.write_byte(&out, s[i])
		}
	}
	if anchor < 0 {
		anchor = cursor
	}
	return strings.to_string(out), cursor, anchor
}

@(private = "file")
state_render :: proc(e: ^Edit) -> string {
	out := strings.builder_make(context.temp_allocator)
	for i in 0 ..= len(e.buf) {
		if i == e.anchor && e.anchor != e.cursor {
			strings.write_byte(&out, '^')
		}
		if i == e.cursor {
			strings.write_byte(&out, '|')
		}
		if i < len(e.buf) {
			strings.write_byte(&out, e.buf[i])
		}
	}
	return strings.to_string(out)
}

@(private = "file")
edit_from :: proc(e: ^Edit, state: string, multiline: bool) {
	str, cursor, anchor := state_parse(state)
	edit_init(e, multiline, str)
	e.cursor = cursor
	e.anchor = anchor
}

@(private = "file")
click_point :: proc(l: ^Layout, byte: int) -> Vec2 {
	r := caret(l, byte)
	return {r.x + 0.01, r.y + r.h / 2}
}

@(private = "file")
run_case :: proc(t: ^testing.T, b: ^Bench, c: Case) {
	e: Edit
	edit_from(&e, c.start, c.multiline)
	defer edit_destroy(&e)
	for step, i in c.steps {
		l := bench_layout(b, edit_text(&e))
		r: Edit_Result
		switch act in step.act {
		case Key:
			r = edit_op(&e, l, act.op, act.extend)
		case Type:
			r.edited = edit_insert(&e, string(act))
		case Paste:
			r = edit_op(&e, l, .Paste, false, string(act))
		case Click:
			r.moved = edit_click(&e, l, click_point(l, act.byte), act.clicks, act.extend)
		case Drag:
			r.moved = edit_drag(&e, l, click_point(l, act.byte))
		}
		got := state_render(&e)
		testing.expectf(t, got == step.want, "%s step %d %v: got %q, want %q", c.name, i, step.act, got, step.want)
		testing.expectf(
			t,
			r.copied == step.copied,
			"%s step %d %v: copied %q, want %q",
			c.name,
			i,
			step.act,
			r.copied,
			step.copied,
		)
		l = bench_layout(b, edit_text(&e))
		testing.expectf(t, edit_caret_line(&e, l) >= 0, "%s step %d: caret has a line", c.name, i)
	}
}

@(private = "file")
k :: proc(op: Edit_Op, want: string, copied := "") -> Step {
	return {act = Key{op, false}, want = want, copied = copied}
}

@(private = "file")
ks :: proc(op: Edit_Op, want: string) -> Step {
	return {act = Key{op, true}, want = want}
}

@(private = "file")
ty :: proc(s: string, want: string) -> Step {
	return {act = Type(s), want = want}
}

@(private = "file")
pa :: proc(s: string, want: string) -> Step {
	return {act = Paste(s), want = want}
}

@(private = "file")
cl :: proc(byte: int, clicks: int, want: string, extend := false) -> Step {
	return {act = Click{byte, clicks, extend}, want = want}
}

@(private = "file")
dr :: proc(byte: int, want: string) -> Step {
	return {act = Drag{byte}, want = want}
}

@(private = "file")
cases :: proc() -> []Case {
	list := [?]Case {
		{
			"grapheme moves",
			"|a" + FAMILY + ACUTE + "b" + FLAG + THUMB + KEYCAP,
			false,
			slice(
				k(.Right, "a|" + FAMILY + ACUTE + "b" + FLAG + THUMB + KEYCAP),
				k(.Right, "a" + FAMILY + "|" + ACUTE + "b" + FLAG + THUMB + KEYCAP),
				k(.Right, "a" + FAMILY + ACUTE + "|b" + FLAG + THUMB + KEYCAP),
				k(.Right, "a" + FAMILY + ACUTE + "b|" + FLAG + THUMB + KEYCAP),
				k(.Right, "a" + FAMILY + ACUTE + "b" + FLAG + "|" + THUMB + KEYCAP),
				k(.Right, "a" + FAMILY + ACUTE + "b" + FLAG + THUMB + "|" + KEYCAP),
				k(.Right, "a" + FAMILY + ACUTE + "b" + FLAG + THUMB + KEYCAP + "|"),
				k(.Right, "a" + FAMILY + ACUTE + "b" + FLAG + THUMB + KEYCAP + "|"),
				k(.Left, "a" + FAMILY + ACUTE + "b" + FLAG + THUMB + "|" + KEYCAP),
				k(.Left, "a" + FAMILY + ACUTE + "b" + FLAG + "|" + THUMB + KEYCAP),
				k(.Doc_Start, "|a" + FAMILY + ACUTE + "b" + FLAG + THUMB + KEYCAP),
				k(.Left, "|a" + FAMILY + ACUTE + "b" + FLAG + THUMB + KEYCAP),
				k(.Doc_End, "a" + FAMILY + ACUTE + "b" + FLAG + THUMB + KEYCAP + "|"),
			),
		},
		{
			"grapheme deletes",
			"a" + FAMILY + ACUTE + "|b",
			false,
			slice(
				k(.Backspace, "a" + FAMILY + "|b"),
				k(.Backspace, "a|b"),
				k(.Delete, "a|"),
				k(.Delete, "a|"),
				k(.Undo, "a|b"),
				k(.Undo, "a" + FAMILY + ACUTE + "|b"),
				k(.Undo, "a" + FAMILY + ACUTE + "|b"),
				k(.Redo, "a|b"),
				k(.Redo, "a|"),
				k(.Redo, "a|"),
			),
		},
		{
			"flags are one grapheme",
			"a" + FLAG + FLAG + "|",
			false,
			slice(
				k(.Left, "a" + FLAG + "|" + FLAG),
				k(.Left, "a|" + FLAG + FLAG),
				ks(.Right, "a^" + FLAG + "|" + FLAG),
				k(.Doc_End, "a" + FLAG + FLAG + "|"),
				k(.Backspace, "a" + FLAG + "|"),
				k(.Backspace, "a|"),
				k(.Undo, "a" + FLAG + FLAG + "|"),
			),
		},
		{
			"emoji delete forward",
			"|" + FAMILY + THUMB + FLAG + KEYCAP,
			false,
			slice(
				k(.Delete, "|" + THUMB + FLAG + KEYCAP),
				k(.Delete, "|" + FLAG + KEYCAP),
				k(.Delete, "|" + KEYCAP),
				k(.Delete, "|"),
				k(.Undo, "|" + FAMILY + THUMB + FLAG + KEYCAP),
			),
		},
		{
			"shift selection",
			"|hello world",
			false,
			slice(
				ks(.Right, "^h|ello world"),
				ks(.Right, "^he|llo world"),
				k(.Left, "|hello world"),
				ks(.Word_Right, "^hello |world"),
				k(.Right, "hello |world"),
				ks(.Line_End, "hello ^world|"),
				ks(.Line_Start, "|hello ^world"),
				ks(.Doc_End, "hello ^world|"),
				k(.Select_All, "^hello world|"),
				ks(.Left, "^hello worl|d"),
				ks(.Word_Left, "^hello |world"),
				ks(.Doc_Start, "|hello world"),
				ks(.Doc_End, "^hello world|"),
				k(.Line_Start, "|hello world"),
			),
		},
		{
			"word moves",
			"|hello, world  foo-bar baz",
			false,
			slice(
				k(.Word_Right, "hello, |world  foo-bar baz"),
				k(.Word_Right, "hello, world  |foo-bar baz"),
				k(.Word_Right, "hello, world  foo-|bar baz"),
				k(.Word_Right, "hello, world  foo-bar |baz"),
				k(.Word_Right, "hello, world  foo-bar baz|"),
				k(.Word_Right, "hello, world  foo-bar baz|"),
				k(.Word_Left, "hello, world  foo-bar |baz"),
				k(.Word_Left, "hello, world  foo-|bar baz"),
				k(.Word_Left, "hello, world  |foo-bar baz"),
				k(.Word_Left, "hello, |world  foo-bar baz"),
				k(.Word_Left, "|hello, world  foo-bar baz"),
				k(.Word_Left, "|hello, world  foo-bar baz"),
			),
		},
		{
			"ctrl backspace and ctrl delete",
			"hello brave new world|",
			false,
			slice(
				k(.Delete_Word_Back, "hello brave new |"),
				k(.Delete_Word_Back, "hello brave |"),
				k(.Doc_Start, "|hello brave "),
				k(.Delete_Word_Forward, "|brave "),
				k(.Delete_Word_Forward, "|"),
				k(.Delete_Word_Forward, "|"),
				k(.Undo, "|brave "),
				k(.Undo, "|hello brave "),
				k(.Undo, "hello brave new |"),
				k(.Undo, "hello brave new world|"),
			),
		},
		{
			"ctrl backspace mid word and over a selection",
			"hello wor|ld",
			false,
			slice(
				k(.Delete_Word_Back, "hello |ld"),
				ks(.Word_Left, "|hello ^ld"),
				k(.Delete_Word_Back, "|ld"),
				k(.Undo, "|hello ^ld"),
			),
		},
		{
			"word moves and deletes across lines",
			"|abc  \ndef",
			true,
			slice(
				k(.Word_Right, "abc  |\ndef"),
				k(.Word_Right, "abc  \n|def"),
				k(.Word_Right, "abc  \ndef|"),
				k(.Delete_Word_Back, "abc  \n|"),
				k(.Delete_Word_Back, "abc  |"),
				k(.Delete_Word_Back, "|"),
			),
		},
		{
			"home end and ctrl home end",
			"one two\nthree fo|ur\nsix",
			true,
			slice(
				k(.Line_Start, "one two\n|three four\nsix"),
				k(.Line_End, "one two\nthree four|\nsix"),
				ks(.Line_Start, "one two\n|three four^\nsix"),
				k(.Doc_Start, "|one two\nthree four\nsix"),
				k(.Line_End, "one two|\nthree four\nsix"),
				k(.Doc_End, "one two\nthree four\nsix|"),
				k(.Line_Start, "one two\nthree four\n|six"),
				ks(.Doc_Start, "|one two\nthree four\n^six"),
				k(.Right, "one two\nthree four\n|six"),
			),
		},
		{
			"up and down keep the column",
			"abcde|f\nab\nabcdef",
			true,
			slice(
				k(.Down, "abcdef\nab|\nabcdef"),
				k(.Down, "abcdef\nab\nabcde|f"),
				k(.Up, "abcdef\nab|\nabcdef"),
				k(.Up, "abcde|f\nab\nabcdef"),
				k(.Up, "|abcdef\nab\nabcdef"),
				k(.Down, "abcdef\nab|\nabcdef"),
				ks(.Down, "abcdef\nab^\nabcde|f"),
				k(.Down, "abcdef\nab\nabcdef|"),
				k(.Left, "abcdef\nab\nabcde|f"),
				k(.Up, "abcdef\nab|\nabcdef"),
			),
		},
		{
			"up and down in a single line field",
			"ab|c",
			false,
			slice(k(.Up, "|abc"), k(.Down, "abc|"), ks(.Up, "|abc^")),
		},
		{
			"typing coalesces until the caret moves",
			"|",
			false,
			slice(
				ty("h", "h|"),
				ty("e", "he|"),
				ty("l", "hel|"),
				ty("l", "hell|"),
				ty("o", "hello|"),
				ty(" ", "hello |"),
				ty("w", "hello w|"),
				k(.Undo, "|"),
				k(.Redo, "hello w|"),
				k(.Left, "hello |w"),
				ty("x", "hello x|w"),
				k(.Undo, "hello |w"),
				k(.Undo, "|"),
				k(.Redo, "hello w|"),
				k(.Redo, "hello x|w"),
				k(.Redo, "hello x|w"),
				ty("!", "hello x!|w"),
				k(.Undo, "hello x|w"),
				ty("?", "hello x?|w"),
				k(.Redo, "hello x?|w"),
				k(.Undo, "hello x|w"),
				k(.Undo, "hello |w"),
			),
		},
		{
			"typing over a selection is one undo step",
			"^hello| world",
			false,
			slice(ty("J", "J| world"), ty("o", "Jo| world"), k(.Undo, "^hello| world"), k(.Redo, "Jo| world")),
		},
		{
			"backspace and delete runs coalesce",
			"|",
			false,
			slice(
				ty("abcdef", "abcdef|"),
				k(.Backspace, "abcde|"),
				k(.Backspace, "abcd|"),
				k(.Backspace, "abc|"),
				k(.Undo, "abcdef|"),
				k(.Doc_Start, "|abcdef"),
				k(.Delete, "|bcdef"),
				k(.Delete, "|cdef"),
				k(.Undo, "|abcdef"),
				k(.Undo, "|"),
			),
		},
		{
			"paste in a single line field",
			"ab|cd",
			false,
			slice(
				pa("x\r\ny\nz", "abx y z|cd"),
				k(.Undo, "ab|cd"),
				ty("1", "ab1|cd"),
				pa("2", "ab12|cd"),
				ty("3", "ab123|cd"),
				k(.Undo, "ab12|cd"),
				k(.Undo, "ab1|cd"),
				k(.Undo, "ab|cd"),
				pa("", "ab|cd"),
				ks(.Right, "ab^c|d"),
				pa(FAMILY, "ab" + FAMILY + "|d"),
			),
		},
		{
			"paste in an editor normalizes line breaks and drops controls",
			"^ab|c",
			true,
			slice(pa("a\r\nb\rc\x01d\te", "a\nb\ncd\te|c"), k(.Undo, "^ab|c")),
		},
		{
			"cut and copy",
			"say ^hello| there",
			false,
			slice(
				k(.Copy, "say ^hello| there", "hello"),
				k(.Cut, "say | there", "hello"),
				k(.Copy, "say | there"),
				k(.Cut, "say | there"),
				k(.Undo, "say ^hello| there"),
				k(.Select_All, "^say hello there|"),
				k(.Cut, "|", "say hello there"),
				k(.Paste, "|"),
				pa("say", "say|"),
			),
		},
		{
			"newline and select all",
			"ab|",
			true,
			slice(
				k(.Newline, "ab\n|"),
				ty("c", "ab\nc|"),
				k(.Select_All, "^ab\nc|"),
				k(.Backspace, "|"),
				k(.Undo, "^ab\nc|"),
				k(.Undo, "ab\n|"),
				k(.Undo, "ab|"),
			),
		},
		{"newline in a single line field does nothing", "ab|", false, slice(k(.Newline, "ab|"))},
		{
			"rtl run inside ltr text",
			"abc |" + SHALOM + " def",
			false,
			slice(
				k(.Right, "abc ש|לום def"),
				k(.Right, "abc של|ום def"),
				k(.Right, "abc שלו|ם def"),
				k(.Right, "abc שלום| def"),
				k(.Backspace, "abc שלו| def"),
				k(.Left, "abc של|ו def"),
				ks(.Line_End, "abc של^ו def|"),
				k(.Doc_Start, "|abc שלו def"),
				k(.Word_Right, "abc |שלו def"),
				k(.Word_Right, "abc שלו |def"),
				k(.Delete_Word_Back, "abc |def"),
				k(.Undo, "abc שלו |def"),
			),
		},
		{
			"arabic letters with marks",
			"|" + BISMI,
			false,
			slice(
				k(.Right, "بِ|سْمِ"),
				k(.Right, "بِسْ|مِ"),
				k(.Doc_End, BISMI + "|"),
				k(.Backspace, "بِسْ|"),
				k(.Left, "بِ|سْ"),
				k(.Delete, "بِ|"),
			),
		},
		{
			"double and triple click, shift click, drag",
			"he|llo brave world",
			false,
			slice(
				cl(9, 1, "he^llo bra|ve world", true),
				cl(8, 2, "hello ^brave |world"),
				dr(14, "hello ^brave world|"),
				dr(2, "|hello brave ^world"),
				cl(2, 1, "he|llo brave world"),
				dr(8, "he^llo br|ave world"),
				cl(17, 2, "hello brave ^world|"),
				cl(1, 2, "|hello brave ^world", true),
			),
		},
		{
			"double click on spaces and triple click a paragraph",
			"|ab   cd\nef gh\nij",
			true,
			slice(
				cl(3, 2, "ab^   |cd\nef gh\nij"),
				cl(10, 3, "ab   cd\n^ef gh\n|ij"),
				dr(16, "ab   cd\n^ef gh\nij|"),
				dr(1, "|ab   cd\nef gh\n^ij"),
				cl(16, 3, "ab   cd\nef gh\n^ij|"),
			),
		},
	}
	return slice_clone(list[:])
}

@(private = "file")
slice :: proc(steps: ..Step) -> []Step {
	return slice_clone(steps)
}

@(private = "file")
slice_clone :: proc(s: []$T) -> []T {
	out := make([]T, len(s), context.temp_allocator)
	copy(out, s)
	return out
}

@(test)
edit_table :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer bench_destroy(&b)
	for c in cases() {
		run_case(t, &b, c)
	}
}

@(test)
edit_table_covers_every_op :: proc(t: ^testing.T) {
	seen: bit_set[Edit_Op]
	for c in cases() {
		for step in c.steps {
			switch act in step.act {
			case Key:
				seen += {act.op}
			case Paste:
				seen += {.Paste}
			case Type, Click, Drag:
			}
		}
	}
	missing := ~seen
	testing.expectf(t, missing == {}, "ops with no table row: %v", missing)
}

@(test)
edit_soft_wrap_affinity :: proc(t: ^testing.T) {
	if test_not_on_linux("line wrapping") do return
	b: Bench
	if !bench_init(&b, 90) do return
	defer bench_destroy(&b)
	e: Edit
	edit_init(&e, true, "alpha beta gamma delta epsilon zeta eta theta")
	defer edit_destroy(&e)
	l := bench_layout(&b, edit_text(&e))
	if !testing.expectf(t, len(l.lines) >= 3, "the paragraph wraps to 3 or more lines, got %d", len(l.lines)) {
		return
	}
	l0, l1, l2 := l.lines[0], l.lines[1], l.lines[2]
	testing.expect(t, l0.newline == 0 && l1.newline == 0, "lines 0 and 1 end at soft breaks")

	e.cursor = l1.bytes[0] + 1
	e.anchor = e.cursor
	edit_op(&e, l, .Line_End)
	testing.expectf(t, e.cursor == l1.bytes[1], "End goes to the end of visual line 1: %d, want %d", e.cursor, l1.bytes[1])
	testing.expect(t, e.affinity == .Upstream, "End on a wrapped line is upstream")
	testing.expectf(t, edit_caret_line(&e, l) == 1, "the caret stays on line 1, got %d", edit_caret_line(&e, l))
	rect := edit_caret(&e, l)
	testing.expectf(t, rect.y == l1.top, "the caret draws on line 1: y %v, want %v", rect.y, l1.top)
	testing.expectf(t, rect.x > l.clusters[l1.clusters[0]].x0, "the caret draws at the right of line 1: x %v", rect.x)
	testing.expectf(t, caret(l, e.cursor).y == l2.top, "without affinity the same byte draws on line 2")

	edit_op(&e, l, .Line_Start)
	testing.expectf(t, e.cursor == l1.bytes[0], "Home after End stays on line 1: %d, want %d", e.cursor, l1.bytes[0])

	edit_op(&e, l, .Line_End)
	edit_op(&e, l, .Line_End)
	testing.expect(t, e.cursor == l1.bytes[1] && e.affinity == .Upstream, "End twice stays at the end of line 1")
	edit_op(&e, l, .Down)
	testing.expectf(t, edit_caret_line(&e, l) == 2, "Down from the end of line 1 reaches line 2")
	edit_op(&e, l, .Up)
	testing.expectf(t, edit_caret_line(&e, l) == 1, "Up returns to line 1, got %d", edit_caret_line(&e, l))
	edit_op(&e, l, .Up)
	testing.expectf(t, edit_caret_line(&e, l) == 0, "Up again reaches line 0")

	edit_op(&e, l, .Line_End)
	edit_op(&e, l, .Right)
	testing.expect(t, e.affinity == .Downstream && edit_caret_line(&e, l) == 1, "Right from the end of line 0 enters line 1")

	moved := edit_click(&e, l, {1e4, l0.top + l0.height / 2}, 1, false)
	testing.expect(t, moved, "the click moved the caret")
	testing.expectf(t, e.cursor == l0.bytes[1], "a click right of line 0 lands at its end: %d", e.cursor)
	testing.expectf(t, edit_caret_line(&e, l) == 0, "a click right of line 0 keeps the caret on line 0")
	edit_op(&e, l, .Line_Start)
	testing.expect(t, e.cursor == 0, "Home from there goes to the start of line 0")

	edit_op(&e, l, .Line_End, true)
	testing.expect(t, e.anchor == 0 && e.cursor == l0.bytes[1], "Shift+End selects visual line 0")
	rects := make([dynamic]Rect, context.temp_allocator)
	selection(l, e.anchor, e.cursor, &rects)
	testing.expectf(t, len(rects) == 1 && rects[0].y == l0.top, "the selection is one rect on line 0: %v", rects[:])

	edit_click(&e, l, {1e4, l2.top + l2.height / 2}, 1, false)
	edit_drag(&e, l, {-10, l1.top + l1.height / 2})
	testing.expect(t, e.cursor == l1.bytes[0] && e.anchor == l2.bytes[1], "a drag selects from line 2 end back to line 1 start")
}

@(test)
edit_during_a_word_drag_drops_the_old_range :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer bench_destroy(&b)
	e: Edit
	edit_init(&e, false, "hello world")
	defer edit_destroy(&e)
	l := bench_layout(&b, edit_text(&e))
	edit_click(&e, l, click_point(l, 8), 2, false)
	testing.expect_value(t, edit_selected_text(&e), "world")
	edit_op(&e, l, .Backspace)
	l = bench_layout(&b, edit_text(&e))
	edit_drag(&e, l, click_point(l, 2))
	lo, hi := edit_selection(&e)
	testing.expectf(t, lo >= 0 && hi <= len("hello "), "the selection %d:%d stays inside the text", lo, hi)
	testing.expect(t, edit_insert(&e, "x"))
}

@(test)
edit_rtl_carets :: proc(t: ^testing.T) {
	if test_not_on_linux("right-to-left text") do return
	b: Bench
	if !bench_init(&b) do return
	defer bench_destroy(&b)
	e: Edit
	str := "abc " + SHALOM + " def"
	edit_init(&e, false, str)
	defer edit_destroy(&e)
	l := bench_layout(&b, edit_text(&e))
	run := strings.index(str, SHALOM)
	xs: [5]f32
	e.cursor = run
	e.anchor = run
	for i in 0 ..< 5 {
		xs[i] = edit_caret(&e, l).x
		if i < 4 {
			edit_op(&e, l, .Right)
		}
	}
	testing.expectf(t, e.cursor == run + len(SHALOM), "four Rights cross the Hebrew word: %d", e.cursor)
	testing.expectf(t, xs[0] > xs[1] && xs[1] > xs[2] && xs[2] > xs[3], "carets move left inside the RTL run: %v", xs)
	left := l.clusters[cluster_at_byte(l, run - 1)].x1
	right := l.clusters[cluster_at_byte(l, run + len(SHALOM))].x0
	for x in xs[:4] {
		testing.expectf(t, x >= left - 0.01 && x <= right + 0.01, "caret %v lies inside the run [%v, %v]", x, left, right)
	}
	e.cursor = run
	e.anchor = run
	edit_op(&e, l, .Right, true)
	edit_op(&e, l, .Right, true)
	rects := make([dynamic]Rect, context.temp_allocator)
	selection(l, e.anchor, e.cursor, &rects)
	testing.expectf(t, len(rects) == 1, "two Hebrew letters select as one rect: %v", rects[:])
	if len(rects) == 1 {
		testing.expectf(t, rects[0].x + rects[0].w <= right + 0.01, "the rect is at the right end of the run: %v", rects[0])
		testing.expectf(t, abs(rects[0].x - xs[2]) < 0.01, "the rect starts at the caret after two letters")
	}
	hit_byte := hit(l, {(left + right) / 2, l.lines[0].top + 1})
	testing.expectf(t, hit_byte > run && hit_byte < run + len(SHALOM), "a click inside the run lands inside it: %d", hit_byte)
}

@(test)
edit_composition :: proc(t: ^testing.T) {
	e: Edit
	edit_from(&e, "ab^cd|ef", false)
	defer edit_destroy(&e)
	edit_preedit(&e, {text = "に", cursor = len("に")})
	testing.expect(t, edit_composing(&e), "composing")
	testing.expectf(t, state_render(&e) == "ab|ef", "composition replaces the selection: %q", state_render(&e))
	d := edit_display(&e)
	testing.expectf(t, d.text == "abにef", "display text %q", d.text)
	testing.expect(t, d.composing == {2, 5} && d.caret == 5 && d.selection == {5, 5}, "display ranges")

	// The layout fits the buffer, so only the composition can stop these.
	l := ascii_line(len(e.buf))
	r := edit_op(&e, &l, .Left)
	testing.expect(t, !r.moved && !r.edited, "keys are ignored while composing")
	testing.expect(t, !edit_click(&e, &l, {0, 1}, 1, false), "clicks are ignored while composing")

	edit_preedit(&e, {text = "日本", cursor = 3, target = {3, 6}})
	d = edit_display(&e)
	testing.expectf(t, d.text == "ab日本ef", "display text %q", d.text)
	testing.expect(t, d.caret == 5 && d.target == {5, 8}, "caret and target clause")
	testing.expect(t, edit_insert(&e, "日本"), "commit")
	testing.expect(t, !edit_composing(&e), "commit ends composition")
	testing.expectf(t, state_render(&e) == "ab日本|ef", "after commit %q", state_render(&e))

	edit_preedit(&e, {text = "x", cursor = 1})
	edit_preedit(&e, {})
	testing.expect(t, !edit_composing(&e) && state_render(&e) == "ab日本|ef", "cancel leaves the text alone")

	edit_op(&e, nil, .Undo)
	testing.expectf(t, state_render(&e) == "ab|ef", "undo removes the commit: %q", state_render(&e))
	edit_op(&e, nil, .Undo)
	testing.expectf(t, state_render(&e) == "ab^cd|ef", "undo restores the replaced selection: %q", state_render(&e))
}

@(test)
edit_stale_layout_and_limits :: proc(t: ^testing.T) {
	e: Edit
	edit_init(&e, false, "abc")
	defer edit_destroy(&e)
	l := ascii_line(len(e.buf))
	edit_insert(&e, "d")
	r := edit_op(&e, &l, .Left)
	testing.expect(t, !r.moved && e.cursor == 4, "a stale layout moves nothing")
	r = edit_op(&e, nil, .Doc_Start)
	testing.expect(t, r.moved && e.cursor == 0, "Ctrl+Home needs no layout")
	for _ in 0 ..< EDIT_UNDO_LIMIT + 20 {
		edit_op(&e, nil, .Paste, false, "x")
	}
	testing.expectf(t, len(e.undo) == EDIT_UNDO_LIMIT, "undo history is capped: %d", len(e.undo))
	edit_set_text(&e, "fresh")
	testing.expect(t, len(e.undo) == 0 && e.cursor == 5 && !edit_can_undo(&e), "set_text resets history and caret")
	edit_insert(&e, "a\x00b\u0085c\u00a0")
	testing.expectf(t, edit_text(&e) == "freshabc\u00a0", "controls are dropped: %q", edit_text(&e))
}
