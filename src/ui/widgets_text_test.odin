package ui

import "core:math"
import "core:strings"
import "core:testing"

import "../input"
import txt "../text"

@(private = "file")
SHALOM :: "שלום"

@(private = "file")
NIHONGO :: "日本語"

@(private = "file")
FIELD := id_root("field")

@(private = "file")
Board :: struct {
	text:   strings.Builder,
	reads:  int,
	writes: int,
	busy:   bool,
}

@(private = "file")
Bench :: struct {
	using rig: Rig,
	sys:       txt.System,
	edit:      txt.Edit,
	board:     Board,
	kind:      enum {
		Line,
		Search,
		Editor,
		Rename,
		Recorder,
	},
	style:     Field_Style,
	recorder:  Recorder_Style,
	combo:     Maybe(input.Key_Combo),
	box_width: f32,
	editing:   bool,
	menu:      bool,
	label:     string,
	changed:   int,
	submitted: int,
	cancelled: int,
	cleared:   int,
	started:   int,
	reset:     int,
	name:      strings.Builder,
	rejected:  [Recorder_Reject]int,
	recording: bool,
	outside:   int,
	escaped:   int,
	early:     bool, // the app's shortcuts come before the field
	gone:      bool,
	focused:   bool,
	asked_at:  Maybe(Vec2),
}

@(private = "file")
board_read :: proc(data: rawptr, allocator := context.temp_allocator) -> string {
	b := (^Board)(data)
	b.reads += 1
	return strings.clone(strings.to_string(b.text), allocator)
}

@(private = "file")
board_write :: proc(data: rawptr, text: string) -> bool {
	b := (^Board)(data)
	b.writes += 1
	if b.busy do return false
	strings.builder_reset(&b.text)
	strings.write_string(&b.text, text)
	return true
}

@(private = "file")
board_text :: proc(b: ^Bench) -> string {
	return strings.to_string(b.board.text)
}

@(private = "file")
bench_view :: proc(r: ^Rig) {
	b := (^Bench)(r)
	c := &r.c
	if column(c, {width = fill(), height = fill(), pad = pad_all(20), gap = 10}, id = id_root("page")) {
		if b.early do bench_shortcuts(b)
		if !b.gone {
			if column(c) {
				holder := parent_box(c)
				holder.width = dip(b.box_width)
				if b.kind == .Recorder {
					s := key_recorder(c, FIELD, b.combo, b.recorder)
					if combo, ok := s.recorded.?; ok do b.combo = combo
					if s.cleared do b.combo = nil
					b.started += int(s.started)
					b.cancelled += int(s.cancelled)
					b.reset += int(s.reset)
					b.recording = s.recording
					if s.rejected != .None do b.rejected[s.rejected] += 1
				} else {
					s: Field_Signal
					switch b.kind {
					case .Line:
						s = text_field(c, &b.edit, b.style, id = FIELD)
					case .Search:
						s = search_field(c, &b.edit, "Search images", b.style, id = FIELD)
					case .Editor:
						s = text_editor(c, &b.edit, b.style, id = FIELD)
					case .Rename:
						rename := rename_field(c, FIELD, &b.edit, b.label, &b.editing, b.style)
						s = rename.field
						b.started += int(rename.started)
						if rename.submitted {
							strings.builder_reset(&b.name)
							strings.write_string(&b.name, rename.name)
						}
					case .Recorder:
					}
					b.changed += int(s.changed)
					b.submitted += int(s.submitted)
					b.cancelled += int(s.cancelled)
					b.cleared += int(s.cleared)
					b.focused = s.focused
					if at, asked := s.context_at.?; asked do b.asked_at = at
					if b.menu && s.context_at != nil do overlay_open(c, id_root("menu"))
				}
			}
		}
		tile(r, "other", 60, 24)
		if menu := overlay_begin(c, id_root("menu"), {dismiss = {.Escape, .Outside}}); menu != nil {
			tile(r, "paste", 60, 24)
			if r.sig["paste"].clicked {
				field_perform(c, FIELD, .Paste)
				overlay_close(c, id_root("menu"))
			}
			overlay_end(c)
		}
		if !b.early do bench_shortcuts(b)
	}
}

@(private = "file")
bench_shortcuts :: proc(b: ^Bench) {
	c := &b.rig.c
	if shortcut(c, {.Enter, {}}) do b.outside += 1
	if shortcut(c, {.C, {.Ctrl}}) do b.outside += 1
	if shortcut(c, {.V, {.Ctrl}}) do b.outside += 1
	if shortcut(c, {.A, {}}) do b.outside += 1
	if shortcut(c, {.Down, {}}) do b.outside += 1
	if shortcut(c, {.Delete, {}}) do b.outside += 1
	if shortcut(c, {.Escape, {}}) do b.escaped += 1
}

@(private = "file")
bench_init :: proc(b: ^Bench, initial := "", scale: f32 = 1, needs_engine := true, loc := #caller_location) -> bool {
	engine := txt.test_text_system(&b.sys, needs_engine, loc)
	if !engine && needs_engine do return false
	r := &b.rig
	init(&r.c, &b.sys if engine else nil)
	if !engine do r.c.measure = {nil, fake_measure}
	r.c.clipboard = {&b.board, board_read, board_write}
	r.theme = theme_make(true)
	r.size = {400, 300} * scale
	r.scale = scale
	r.now = 10
	r.active = true
	r.view = bench_view
	if b.box_width == 0 do b.box_width = 200
	txt.edit_init(&b.edit, b.kind == .Editor, initial)
	step(b)
	return true
}

@(private = "file")
bench_destroy :: proc(b: ^Bench) {
	rig_destroy(&b.rig)
	txt.edit_destroy(&b.edit)
	txt.system_destroy(&b.sys)
	strings.builder_destroy(&b.board.text)
	strings.builder_destroy(&b.name)
}

@(private = "file")
step :: proc(b: ^Bench, events: ..input.Event) -> Frame_Out {
	out := frame(&b.rig, ..events)
	txt.frame_end(&b.sys)
	return out
}

@(private = "file")
rest :: proc(t: ^testing.T, b: ^Bench, loc := #caller_location) {
	for _ in 0 ..< 60 {
		if !b.out.animating && !b.out.rebuild do return
		step(b)
	}
	testing.expect(t, false, "the field never came to rest", loc = loc)
}

@(private = "file")
write_keys :: proc(b: ^Bench, text: string) {
	for r in text {
		one: [1]rune = {r}
		piece := one[:]
		s := strings.builder_make(context.temp_allocator)
		strings.write_rune(&s, piece[0])
		if r >= 'a' && r <= 'z' {
			letter := input.Key(u16(r) - 'a' + 'A')
			step(b, key(letter), typed(strings.to_string(s)), key_up(letter))
		} else {
			step(b, typed(strings.to_string(s)))
		}
	}
}

@(private = "file")
state_of :: proc(b: ^Bench) -> string {
	e := &b.edit
	out := strings.builder_make(context.temp_allocator)
	for i in 0 ..= len(e.buf) {
		if i == e.anchor && e.anchor != e.cursor do strings.write_byte(&out, '^')
		if i == e.cursor do strings.write_byte(&out, '|')
		if i < len(e.buf) do strings.write_byte(&out, e.buf[i])
	}
	return strings.to_string(out)
}

@(private = "file")
expect_state :: proc(t: ^testing.T, b: ^Bench, want: string, loc := #caller_location) {
	testing.expect_value(t, state_of(b), want, loc)
}

@(private = "file")
part :: proc(b: ^Bench, key: string) -> Rect {
	r, _ := rect_of(&b.c, id_child(FIELD, key))
	return r
}

@(private = "file")
layout_now :: proc(b: ^Bench) -> ^txt.Layout {
	return layout_of(b, txt.edit_text(&b.edit))
}

@(private = "file")
layout_of :: proc(b: ^Bench, str: string) -> ^txt.Layout {
	style := b.theme.text[b.style.text]
	p := txt.Params {
		style = {family = style.family, weight = style.weight, size_dip = style.size},
		scale = b.scale,
		line_height = math.round(style.line_height * b.scale),
	}
	if b.kind == .Editor {
		p.wrap = .Word
		p.max_width = part(b, "content").w
	}
	return txt.layout(&b.sys, str, p)
}

@(private = "file")
byte_at :: proc(b: ^Bench, byte: int) -> Vec2 {
	box := part(b, "content" if b.kind == .Editor else "area")
	// Without a text engine fake_measure sizes the text, one GLYPH for each byte.
	if b.c.text == nil do return {box.x + GLYPH * b.scale * f32(byte) + 0.1, box.y + box.h / 2}
	r := txt.caret(layout_now(b), byte)
	return {box.x + r.x + 0.1, box.y + r.y + r.h / 2}
}

@(private = "file")
drag_text :: proc(b: ^Bench, from, to: Vec2) {
	step(b, move_to(from), press_at(from))
	step(b, move_to(from + (to - from) / 2))
	step(b, move_to(to))
	step(b, release_at(to))
}

@(private = "file")
click_text :: proc(b: ^Bench, at: Vec2, clicks: u8 = 1, mods: input.Mods = {}) {
	step(b, move_to(at))
	for n in 1 ..= clicks {
		step(b, input.Mouse_Event{pos = at, button = .Left, down = true, clicks = n, mods = mods})
		step(b, release_at(at))
	}
}

@(private = "file")
painted :: proc(b: ^Bench, color: Color) -> (rects: [dynamic]Rect) {
	rects.allocator = context.temp_allocator
	for p in b.list.prims[.Base] {
		if p.kind == .Rect && p.fill == color do append(&rects, Rect{p.rect[0], p.rect[1], p.rect[2], p.rect[3]})
	}
	return
}

@(private = "file")
compose :: proc(text: string, cursor: int, target := [2]int{}) -> input.Event {
	return input.Ime_Event{phase = .Update, text = text, cursor = cursor, target = target}
}

@(private = "file")
IME_BEGIN :: input.Ime_Event {
	phase = .Begin,
}

@(private = "file")
IME_END :: input.Ime_Event {
	phase = .End,
}

@(test)
text_field_types_selects_cuts_pastes_and_undoes :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b) do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	testing.expect_value(t, b.focused, true)

	write_keys(&b, "hello world")
	expect_state(t, &b, "hello world|")
	testing.expect_value(t, b.changed, 11)
	step(&b, key(.Left, {.Ctrl, .Shift}))
	expect_state(t, &b, "hello |world^")
	step(&b, key(.C, {.Ctrl}))
	testing.expect_value(t, board_text(&b), "world")
	testing.expect_value(t, b.changed, 11)
	step(&b, key(.X, {.Ctrl}))
	expect_state(t, &b, "hello |")
	testing.expect_value(t, b.changed, 12)
	step(&b, key(.Home))
	step(&b, key(.V, {.Ctrl}))
	expect_state(t, &b, "world|hello ")
	step(&b, key(.Z, {.Ctrl}))
	expect_state(t, &b, "|hello ")
	step(&b, key(.Z, {.Ctrl}))
	expect_state(t, &b, "hello |world^")
	step(&b, key(.Z, {.Ctrl}))
	expect_state(t, &b, "|")
	step(&b, key(.Y, {.Ctrl}))
	expect_state(t, &b, "hello world|")
	step(&b, key(.Z, {.Ctrl, .Shift}))
	expect_state(t, &b, "hello |")

	step(&b, key(.A, {.Ctrl}))
	expect_state(t, &b, "^hello |")
	step(&b, key(.Insert, {.Ctrl}))
	testing.expect_value(t, board_text(&b), "hello ")
	step(&b, key(.Delete, {.Shift}))
	expect_state(t, &b, "|")
	step(&b, key(.Insert, {.Shift}))
	expect_state(t, &b, "hello |")
	step(&b, key(.Backspace, {.Ctrl}))
	expect_state(t, &b, "|")

	board_write(&b.board, "two\nlines")
	step(&b, key(.V, {.Ctrl}))
	expect_state(t, &b, "two lines|")
	step(&b, key(.Enter))
	testing.expect_value(t, b.submitted, 1)
	expect_state(t, &b, "two lines|")
	node, _ := tree_find(b.out.tree, .Text_Field)
	testing.expect(t, node != nil && node.value == "two lines" && .Focused in node.marks)
	testing.expect_value(t, b.out.duplicate_ids, 0)
}

@(test)
text_field_leaves_unused_keys_for_the_app :: proc(t: ^testing.T) {
	for early in ([2]bool{false, true}) do leaves_unused_keys(t, early)
}

@(private = "file")
leaves_unused_keys :: proc(t: ^testing.T, early: bool) {
	b: Bench
	b.early = early
	if !bench_init(&b, "abc", needs_engine = false) do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	expect_state(t, &b, "abc|")
	write_keys(&b, "a")
	step(&b, key(.Delete))
	testing.expect_value(t, b.outside, 0)
	step(&b, key(.Down))
	testing.expect_value(t, b.outside, 1)
	step(&b, key(.C, {.Ctrl}))
	testing.expect_value(t, b.outside, 2)
	testing.expect_value(t, b.board.writes, 0)
	step(&b, key(.V, {.Ctrl}))
	testing.expect_value(t, b.outside, 3)
	step(&b, key(.A, {.Ctrl}), key(.C, {.Ctrl}))
	testing.expect_value(t, b.outside, 3)
	testing.expect_value(t, board_text(&b), "abca")
	step(&b, key(.V, {.Ctrl}))
	testing.expect_value(t, b.outside, 3)
	step(&b, key(.Escape))
	testing.expect_value(t, b.escaped, 1)
	step(&b, key(.Tab))
	testing.expect_value(t, b.c.focus, id_root("other"))
	step(&b, key(.A), typed("a"))
	testing.expect_value(t, b.outside, 4)
	expect_state(t, &b, "abca|")
}

@(test)
text_editor_keeps_its_keys_from_an_earlier_shortcut :: proc(t: ^testing.T) {
	b: Bench
	b.kind = .Editor
	b.early = true
	if !bench_init(&b, needs_engine = false) do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	step(&b, key(.Enter))
	step(&b, key(.Down))
	testing.expect_value(t, b.outside, 0)
	testing.expect_value(t, txt.edit_text(&b.edit), "\n")
}

@(test)
text_field_and_shortcut_share_a_frame_of_events :: proc(t: ^testing.T) {
	for early in ([2]bool{false, true}) {
		b: Bench
		b.early = early
		if !bench_init(&b, "abc", needs_engine = false) do return
		defer bench_destroy(&b)
		click(&b.rig, "field")
		board_write(&b.board, "x")
		step(&b, key(.V, {.Ctrl}))
		testing.expect_value(t, b.board.reads, 1)

		step(&b, compose("ni", 2), key(.Enter), key(.Down))
		testing.expect_value(t, b.outside, 0)
		testing.expect_value(t, b.submitted, 0)
		step(&b, IME_END, key(.Down))
		testing.expect_value(t, b.outside, 1)

		b.gone = true
		step(&b, key(.V, {.Ctrl}))
		testing.expect_value(t, b.outside, 2)
	}
}

@(test)
first_shortcut_wins_around_a_text_field :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		if shortcut(c, {key = .Escape}) do r.clicks["above"] += 1
		if shortcut(c, {key = .Menu}) do r.clicks["menu"] += 1
		b := box(c, id_root("field"), {.Focusable, .Text_Input, .Context_Menu})
		b.width, b.height = dip(80), dip(20)
		if shortcut(c, {key = .Escape}) do r.clicks["below"] += 1
		if overlay_begin(c, id_root("card"), {dismiss = {.Escape}, keys = .Pass}) != nil do overlay_end(c)
	})
	click(&r, "field")
	overlay_open(&r.c, id_root("card"))
	frame(&r)
	testing.expect_value(t, r.c.focus, id_root("field"))
	frame(&r, key(.Escape))
	testing.expect_value(t, r.clicks["above"], 1)
	testing.expect_value(t, r.clicks["below"], 0)
	testing.expect(t, overlay_is_open(&r.c, id_root("card")))
	frame(&r, key(.Menu))
	testing.expect_value(t, r.clicks["menu"], 1)
}

@(test)
a_waiting_key_stays_in_its_dialog :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		if shortcut(c, {.K, {.Ctrl}}) do r.clicks["page"] += 1
		if overlay_begin(c, id_root("dialog"), {keys = .Capture}) != nil {
			if shortcut(c, {.K, {.Ctrl}}) do r.clicks["dialog"] += 1
			b := box(c, id_root("field"), {.Focusable, .Text_Input})
			b.width, b.height = dip(80), dip(20)
			it := inputs(c, b)
			for q in input_next(&it) {
				if key_matches(q.event, {key = .Enter}, false) {
					q.used = true
					overlay_close(c, id_root("dialog"))
				}
			}
			overlay_end(c)
		}
	})
	overlay_open(&r.c, id_root("dialog"))
	frame(&r)
	focus(&r.c, id_root("field"))
	frame(&r)
	frame(&r, key(.K, {.Ctrl}))
	testing.expect_value(t, r.clicks["dialog"], 1)
	frame(&r, key(.K, {.Ctrl}), key(.Enter))
	testing.expect(t, !overlay_is_open(&r.c, id_root("dialog")))
	testing.expect_value(t, r.clicks["page"], 0)
}

@(test)
a_waiting_key_stops_at_a_new_dialog :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		shortcut(c, {key = .Escape})
		shortcut(c, {key = .Menu})
		b := box(c, id_root("field"), {.Focusable, .Text_Input, .Context_Menu})
		b.width, b.height = dip(80), dip(20)
		if box_key(c, b, {key = .Enter}) do overlay_open(c, id_root("dialog"))
		if signal(c, b).context_at != nil do r.clicks["menu"] += 1
		if overlay_begin(c, id_root("dialog"), {dismiss = {.Escape}, keys = .Capture}) != nil do overlay_end(c)
	})
	click(&r, "field")
	frame(&r, key(.Escape), key(.Menu), key(.Enter))
	frame(&r)
	testing.expect(t, overlay_is_open(&r.c, id_root("dialog")))
	testing.expect_value(t, r.clicks["menu"], 0)
	frame(&r, key(.Escape))
	testing.expect(t, !overlay_is_open(&r.c, id_root("dialog")))
}

@(test)
a_waiting_menu_key_still_opens_the_field_menu :: proc(t: ^testing.T) {
	r: Rig
	defer rig_destroy(&r)
	rig_init(&r, proc(r: ^Rig) {
		c := &r.c
		if !r.flags["typed"] && shortcut(c, {key = .Menu}) do r.clicks["app"] += 1
		b := box(c, id_root("field"), {.Focusable, .Text_Input, .Context_Menu})
		b.width, b.height = dip(80), dip(20)
		if box_key(c, b, {key = .Enter}) do r.flags["typed"] = true
		if _, asked := signal(c, b).context_at.?; asked do r.clicks["menu"] += 1
	})
	click(&r, "field")
	frame(&r, key(.Enter), key(.Menu))
	frame(&r)
	testing.expect_value(t, r.clicks["app"], 0)
	testing.expect_value(t, r.clicks["menu"], 1)
}

@(test)
text_field_focus_selects_all_but_a_click_does_not :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b, "abc def") do return
	defer bench_destroy(&b)
	step(&b, key(.Tab))
	testing.expect_value(t, b.c.focus, FIELD)
	expect_state(t, &b, "^abc def|")
	testing.expect_value(t, len(painted(&b, b.theme.colors.text_selection)), 1)
	step(&b, key(.Tab))
	testing.expect_value(t, len(painted(&b, b.theme.colors.text_selection)), 0)
	click_text(&b, byte_at(&b, 2))
	expect_state(t, &b, "ab|c def")
	click(&b.rig, "other")
	focus(&b.c, FIELD)
	step(&b)
	expect_state(t, &b, "^abc def|")

	b.active = false
	rest(t, &b)
	testing.expect_value(t, b.out.ime_rect, nil)
	testing.expect_value(t, b.out.wake_at, WAKE_NEVER)
	testing.expect_value(t, len(painted(&b, color_alpha(b.theme.colors.text, 0.16))), 1)
	testing.expect_value(t, len(painted(&b, b.theme.colors.caret)), 0)
}

@(test)
text_field_mouse_selects_by_letter_word_and_line :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b, "say hello there") do return
	defer bench_destroy(&b)
	click_text(&b, byte_at(&b, 6))
	expect_state(t, &b, "say he|llo there")
	click_text(&b, byte_at(&b, 11), 1, {.Shift})
	expect_state(t, &b, "say he^llo t|here")
	click_text(&b, byte_at(&b, 6), 2)
	expect_state(t, &b, "say ^hello |there")
	click_text(&b, byte_at(&b, 6), 3)
	expect_state(t, &b, "^say hello there|")
	drag_text(&b, byte_at(&b, 2), byte_at(&b, 7))
	expect_state(t, &b, "sa^y hel|lo there")

	from, to := byte_at(&b, 12), byte_at(&b, 4)
	step(&b, move_to(from), press_at(from), move_to(to), release_at(to))
	expect_state(t, &b, "say |hello th^ere")
	step(&b, move_to(from), press_at(from), move_to(from + {2, 0}), release_at(from + {2, 0}))
	expect_state(t, &b, "say hello th|ere")

	at := byte_at(&b, 5)
	step(&b, press_at(at, 1), release_at(at), press_at(at, 2), move_to(byte_at(&b, 11)))
	step(&b, release_at(byte_at(&b, 11)))
	expect_state(t, &b, "say ^hello there|")
}

@(test)
text_field_scrolls_to_keep_the_caret_visible :: proc(t: ^testing.T) {
	for scale in ([?]f32{1, 1.5, 2}) {
		b: Bench
		b.box_width = 120
		if !bench_init(&b, "", scale) do return
		defer bench_destroy(&b)
		click(&b.rig, "field")
		area := part(&b, "area")
		inside :: proc(t: ^testing.T, b: ^Bench, area: Rect, loc := #caller_location) -> f32 {
			r, has := b.out.ime_rect.?
			testing.expect(t, has, "a focused field asks for the IME", loc = loc)
			testing.expectf(
				t,
				r.x >= area.x && r.x + r.w <= area.x + area.w,
				"the caret %v stays inside %v",
				r,
				area,
				loc = loc,
			)
			carets := painted(b, b.theme.colors.caret)
			testing.expect(t, len(carets) == 1 && carets[0] == r, "the caret is drawn where the IME goes", loc = loc)
			return r.x
		}
		before := inside(t, &b, area)
		for _ in 0 ..< 4 do write_keys(&b, "wide words ")
		testing.expect(t, inside(t, &b, area) > before)
		testing.expect(t, layout_now(&b).size.x > area.w)
		for _ in 0 ..< len(b.edit.buf) {
			step(&b, key(.Left))
			inside(t, &b, area)
		}
		testing.expect_value(t, inside(t, &b, area), area.x)
		step(&b, key(.End))
		inside(t, &b, area)
		for _ in 0 ..< 40 {
			step(&b, key(.Backspace))
			inside(t, &b, area)
		}
	}
}

@(test)
text_field_drag_scrolls_past_the_edge_and_then_rests :: proc(t: ^testing.T) {
	b: Bench
	b.box_width = 120
	long := "one two three four five six seven eight nine ten eleven twelve"
	if !bench_init(&b, long) do return
	defer bench_destroy(&b)
	area := part(&b, "area")
	start := byte_at(&b, 4)
	step(&b, move_to(start), press_at(start))
	out := step(&b, move_to({area.x + area.w + 30, start.y}))
	testing.expect(t, out.animating, "a drag past the edge keeps scrolling")
	reached := b.edit.cursor
	testing.expect(t, reached > 4 && reached < len(long))
	frames := 0
	for b.out.animating && frames < 400 {
		step(&b)
		frames += 1
		testing.expect(t, b.edit.cursor >= reached, "the selection only grows")
		reached = b.edit.cursor
	}
	testing.expectf(t, frames > 5 && frames < 300, "the scroll took %d frames", frames)
	testing.expect_value(t, b.edit.cursor, len(long))
	testing.expect_value(t, b.edit.anchor, 4)
	testing.expect(t, !step(&b).animating, "a held drag at the end draws nothing new")
	step(&b, move_to({area.x - 200, start.y}))
	for i := 0; i < 400 && b.out.animating; i += 1 do step(&b)
	testing.expect_value(t, b.edit.cursor, 0)
	step(&b, release_at({area.x - 200, start.y}))
	click(&b.rig, "other")
	rest(t, &b)
	testing.expect_value(t, b.out.wake_at, WAKE_NEVER)
}

@(test)
text_field_composes_through_an_ime :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b, "ab") do return
	defer bench_destroy(&b)
	click_text(&b, byte_at(&b, 1))
	plain := (b.out.ime_rect.? or_else {}).x
	step(&b, IME_BEGIN, compose("に", 3))
	testing.expect(t, txt.edit_composing(&b.edit))
	testing.expect_value(t, b.changed, 0)
	testing.expect_value(t, txt.edit_text(&b.edit), "ab")
	first := (b.out.ime_rect.? or_else {}).x
	testing.expect(t, first > plain, "the caret follows the composition")
	testing.expect_value(t, len(painted(&b, b.theme.colors.text_muted)), 1)

	step(&b, compose(NIHONGO, len(NIHONGO), {3, 9}))
	testing.expect_value(t, len(painted(&b, b.theme.colors.accent_text)), 1)
	step(&b, key(.Left), key(.Escape), key(.Enter))
	testing.expect_value(t, b.escaped + b.submitted, 0)
	testing.expect(t, txt.edit_composing(&b.edit), "keys belong to the IME while it composes")

	step(&b, input.Text_Event{text = NIHONGO}, IME_END)
	expect_state(t, &b, "a" + NIHONGO + "|b")
	testing.expect_value(t, b.changed, 1)
	testing.expect_value(t, len(painted(&b, b.theme.colors.accent_text)), 0)
	step(&b, key(.Z, {.Ctrl}))
	expect_state(t, &b, "a|b")

	step(&b, IME_BEGIN, compose("한", 3))
	step(&b, input.Text_Event{text = "한"}, compose("ㄱ", 3))
	testing.expect(t, txt.edit_composing(&b.edit))
	expect_state(t, &b, "a한|b")
	step(&b, compose("", 0), IME_END)
	testing.expect(t, !txt.edit_composing(&b.edit))
	expect_state(t, &b, "a한|b")

	step(&b, key(.A, {.Ctrl}))
	step(&b, IME_BEGIN, compose("か", 3))
	testing.expect_value(t, txt.edit_text(&b.edit), "")
	click(&b.rig, "other")
	testing.expect_value(t, txt.edit_text(&b.edit), "か")
	testing.expect_value(t, txt.edit_composing(&b.edit), false)
	testing.expect_value(t, b.out.ime_rect, nil)
}

@(test)
text_field_edits_mixed_direction_text :: proc(t: ^testing.T) {
	if txt.skip_on_linux("right-to-left text") do return
	b: Bench
	if !bench_init(&b) do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	write_keys(&b, "ab ")
	x := (b.out.ime_rect.? or_else {}).x
	at := x
	for r in SHALOM {
		letter := strings.builder_make(context.temp_allocator)
		strings.write_rune(&letter, r)
		step(&b, typed(strings.to_string(letter)))
		next := (b.out.ime_rect.? or_else {}).x
		testing.expect(t, abs(next - x) <= 1, "typing right to left keeps the caret at the left of the run")
		at = next
	}
	write_keys(&b, " cd")
	testing.expect(t, (b.out.ime_rect.? or_else {}).x > at)
	expect_state(t, &b, "ab " + SHALOM + " cd|")

	click_text(&b, byte_at(&b, 5))
	expect_state(t, &b, "ab ש|לום cd")
	from := (b.out.ime_rect.? or_else {}).x
	step(&b, key(.Right))
	expect_state(t, &b, "ab של|ום cd")
	testing.expect(t, (b.out.ime_rect.? or_else {}).x < from, "logical forward moves left inside the run")

	click_text(&b, byte_at(&b, 5), 2)
	expect_state(t, &b, "ab ^" + SHALOM + " |cd")
	step(&b, key(.C, {.Ctrl}))
	testing.expect_value(t, board_text(&b), SHALOM + " ")
	drag_text(&b, byte_at(&b, 1), byte_at(&b, 5))
	expect_state(t, &b, "a^b ש|לום cd")
	testing.expect_value(t, len(painted(&b, b.theme.colors.text_selection)), 2)
	step(&b, key(.X, {.Ctrl}))
	expect_state(t, &b, "a|לום cd")
	step(&b, key(.Z, {.Ctrl}))
	step(&b, IME_BEGIN, compose("ש", 2))
	testing.expect_value(t, txt.edit_text(&b.edit), "aלום cd")
	step(&b, input.Text_Event{text = "ש"}, IME_END)
	expect_state(t, &b, "aש|לום cd")
}

@(test)
text_editor_scrolls_pages_and_submits :: proc(t: ^testing.T) {
	b: Bench
	b.kind = .Editor
	b.style.height = dip(80)
	if !bench_init(&b) do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	write_keys(&b, "alpha")
	for _ in 0 ..< 6 do step(&b, key(.Enter))
	testing.expect_value(t, b.submitted, 0)
	area := part(&b, "area")
	rest(t, &b)
	r := b.out.ime_rect.? or_else {}
	testing.expectf(
		t,
		r.y >= area.y && r.y + r.h <= area.y + area.h,
		"after new lines the caret %v is inside %v",
		r,
		area,
	)
	testing.expect(t, scroll_offset(&b.c, id_child(FIELD, "area")).y > 0)
	step(&b, key(.Page_Up))
	step(&b, key(.Page_Up))
	step(&b, key(.Page_Up))
	step(&b, key(.Page_Up))
	rest(t, &b)
	testing.expect_value(t, scroll_offset(&b.c, id_child(FIELD, "area")).y, 0)
	testing.expect_value(t, b.edit.cursor, 0)
	step(&b, key(.Enter, {.Ctrl}))
	testing.expect_value(t, b.submitted, 1)

	step(&b, input.Wheel_Event{pos = {area.x + 10, area.y + 10}, delta = {0, -1}})
	rest(t, &b)
	testing.expect(t, scroll_offset(&b.c, id_child(FIELD, "area")).y > 0, "the wheel scrolls the editor")
}

@(test)
text_editor_wraps_and_composes :: proc(t: ^testing.T) {
	if txt.skip_on_linux("line wrapping") do return
	b: Bench
	b.kind = .Editor
	b.box_width = 160
	b.style.height = dip(80)
	if !bench_init(&b) do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	write_keys(&b, "alpha beta gamma delta epsilon zeta")
	l := layout_now(&b)
	testing.expectf(t, len(l.lines) >= 2, "the text wraps, got %d lines", len(l.lines))
	caret_line :: proc(b: ^Bench) -> int {
		r := b.out.ime_rect.? or_else {}
		return int(math.round((r.y - part(b, "content").y) / layout_now(b).lines[0].height))
	}
	testing.expect_value(t, caret_line(&b), len(l.lines) - 1)

	step(&b, key(.Home, {.Ctrl}))
	step(&b, key(.End))
	testing.expect_value(t, b.edit.cursor, l.lines[0].bytes[1])
	testing.expect_value(t, caret_line(&b), 0)
	step(&b, key(.End, {.Shift}))
	step(&b, key(.Home))
	step(&b, key(.Down, {.Shift}))
	testing.expect_value(t, b.edit.cursor, l.lines[1].bytes[0])
	testing.expect_value(t, len(painted(&b, b.theme.colors.text_selection)), 1)
	step(&b, key(.Down, {.Shift}), key(.End, {.Shift}))
	testing.expect_value(t, len(painted(&b, b.theme.colors.text_selection)), len(l.lines))

	step(&b, key(.Home, {.Ctrl}))
	step(&b, key(.End))
	at := b.edit.cursor
	step(&b, IME_BEGIN, compose(NIHONGO + NIHONGO + NIHONGO + NIHONGO + NIHONGO, 18, {9, 18}))
	composed := layout_of(&b, txt.edit_display(&b.edit).text)
	first, last := txt.line_of_byte(composed, at), txt.line_of_byte(composed, at + 44)
	testing.expect(t, last > first, "the composition wraps")
	testing.expect_value(t, len(painted(&b, b.theme.colors.text_muted)), last - first + 1)
	target := txt.caret(composed, at + 9)
	box := part(&b, "content")
	shown := b.out.ime_rect.? or_else {}
	testing.expect_value(t, shown.x, math.round(box.x + target.x))
	testing.expect_value(t, shown.y, box.y + target.y)
	step(&b, input.Text_Event{text = NIHONGO}, IME_END)
	testing.expect(t, strings.contains(txt.edit_text(&b.edit), NIHONGO))
	step(&b, key(.Z, {.Ctrl}))
	testing.expect_value(t, txt.edit_text(&b.edit), "alpha beta gamma delta epsilon zeta")
}

@(test)
text_editor_wraps_right_to_left_text :: proc(t: ^testing.T) {
	if txt.skip_on_linux("line wrapping or right-to-left text") do return
	b: Bench
	b.kind = .Editor
	b.box_width = 150
	if !bench_init(&b) do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	for _ in 0 ..< 8 do write_keys(&b, SHALOM + " ")
	step(&b, key(.Backspace))
	l := layout_now(&b)
	testing.expectf(t, len(l.lines) >= 2, "the text wraps, got %d lines", len(l.lines))
	second := l.lines[1]
	testing.expect(t, .Rtl in l.clusters[second.clusters[0]].flags)

	inside := second.bytes[0] + 4
	click_text(&b, byte_at(&b, inside))
	testing.expect_value(t, b.edit.cursor, inside)
	before := b.out.ime_rect.? or_else {}
	step(&b, key(.Right))
	testing.expect(t, (b.out.ime_rect.? or_else {}).x < before.x, "forward moves left on a wrapped line")
	step(&b, key(.Left), key(.Up))
	testing.expect_value(t, txt.edit_caret_line(&b.edit, l), 0)
	above := b.out.ime_rect.? or_else {}
	testing.expect(t, abs(above.x - before.x) <= 6 && above.y < before.y, "up keeps the column")

	step(&b, key(.A, {.Ctrl}))
	testing.expect_value(t, len(painted(&b, b.theme.colors.text_selection)), len(l.lines))
	click_text(&b, byte_at(&b, inside), 2)
	testing.expect_value(t, strings.trim_space(txt.edit_selected_text(&b.edit)), SHALOM)
	step(&b, key(.X, {.Ctrl}))
	testing.expect_value(t, strings.trim_space(board_text(&b)), SHALOM)
	testing.expect_value(t, strings.count(txt.edit_text(&b.edit), SHALOM), 7)
	step(&b, key(.V, {.Ctrl}))
	testing.expect_value(t, strings.count(txt.edit_text(&b.edit), SHALOM), 8)
	step(&b, IME_BEGIN, compose(SHALOM, 4))
	testing.expect(t, txt.edit_composing(&b.edit) && b.out.ime_rect != nil)
	step(&b, input.Text_Event{text = SHALOM}, IME_END)
	testing.expect_value(t, strings.count(txt.edit_text(&b.edit), SHALOM), 9)
}

@(test)
text_editor_drags_a_selection_past_the_bottom :: proc(t: ^testing.T) {
	b: Bench
	b.kind = .Editor
	b.style.height = dip(60)
	if !bench_init(&b, "1\n2\n3\n4\n5\n6\n7\n8\n9\n10") do return
	defer bench_destroy(&b)
	area := part(&b, "area")
	step(&b, move_to({area.x + 9, area.y + 10}), press_at({area.x + 9, area.y + 10}))
	step(&b, move_to({area.x + 60, area.y + area.h + 40}))
	testing.expect(t, b.out.animating)
	for i := 0; i < 400 && b.out.animating; i += 1 do step(&b)
	testing.expect_value(t, b.edit.cursor, len(b.edit.buf))
	testing.expect_value(t, b.edit.anchor, 0)
	step(&b, release_at({area.x + 60, area.y + area.h + 40}))
	step(&b, key(.C, {.Ctrl}))
	testing.expect_value(t, board_text(&b), "1\n2\n3\n4\n5\n6\n7\n8\n9\n10")

	bar, _ := rect_of(&b.c, id_child(id_child(FIELD, "area"), "scrollbar", 1))
	scroll := scroll_state(&b.c, id_child(FIELD, "area"))
	testing.expect_value(t, area.y - at(&b, "field").y, 6)
	testing.expect_value(t, scroll.tracks[1].target, scroll.limit.y)
	at := Vec2{bar.x + bar.w / 2, bar.y + bar.h - 8}
	step(&b, move_to(at), press_at(at))
	step(&b, move_to({at.x, bar.y - 50}))
	step(&b, release_at({at.x, bar.y - 50}))
	rest(t, &b)
	testing.expect_value(t, scroll.tracks[1].target, 0)
	testing.expect_value(t, b.edit.anchor, 0)
	testing.expect_value(t, b.edit.cursor, len(b.edit.buf))
}

@(test)
text_editor_read_only_still_selects_and_copies :: proc(t: ^testing.T) {
	b: Bench
	b.kind = .Editor
	b.style.read_only = true
	b.style.height = fit(0, 60)
	if !bench_init(&b, "one line") do return
	defer bench_destroy(&b)
	testing.expect_value(t, at(&b, "field").h, 30)
	click_text(&b, byte_at(&b, 1), 2)
	step(&b, key(.X), typed("x"), key(.Backspace), key(.Enter), key(.X, {.Ctrl}), key(.V, {.Ctrl}))
	step(&b, IME_BEGIN, compose("に", 3))
	expect_state(t, &b, "^one |line")
	step(&b, key(.C, {.Ctrl}))
	testing.expect_value(t, board_text(&b), "one ")
	testing.expect_value(t, b.changed, 0)
	testing.expect_value(t, len(painted(&b, b.theme.colors.caret)), 0)
}

@(test)
search_field_clears_by_button_and_escape :: proc(t: ^testing.T) {
	for early in ([2]bool{false, true}) do clears_by_button_and_escape(t, early)
}

@(private = "file")
clears_by_button_and_escape :: proc(t: ^testing.T, early: bool) {
	b: Bench
	b.early = early
	b.kind = .Search
	if !bench_init(&b, needs_engine = false) do return
	defer bench_destroy(&b)
	_, found := tree_find(b.out.tree, .Button, "Clear")
	testing.expect(t, !found, "an empty search has no clear button")
	click(&b.rig, "field")
	write_keys(&b, "cat")
	rest(t, &b)
	clear_button, shown := tree_find(b.out.tree, .Button, "Clear")
	if !testing.expect(t, shown, "text brings the clear button") do return
	at := Vec2{clear_button.rect.x + 10, clear_button.rect.y + 10}
	step(&b, move_to(at), press_at(at))
	testing.expect_value(t, b.c.focus, FIELD)
	step(&b, release_at(at))
	expect_state(t, &b, "|")
	testing.expect_value(t, b.cleared, 1)
	testing.expect_value(t, b.c.focus, FIELD)
	step(&b, key(.Z, {.Ctrl}))
	testing.expect_value(t, txt.edit_text(&b.edit), "cat")

	step(&b, key(.Escape))
	testing.expect_value(t, b.cleared, 2)
	testing.expect_value(t, b.escaped, 0)
	step(&b, key(.Escape))
	testing.expect_value(t, b.escaped, 1)
	step(&b, key(.Enter), key(.Down))
	testing.expect_value(t, b.submitted, 1)
	testing.expect_value(t, b.outside, 1)
}

@(test)
text_field_context_menu_hook :: proc(t: ^testing.T) {
	b: Bench
	b.menu = true
	if !bench_init(&b, "say hello there") do return
	defer bench_destroy(&b)
	at := byte_at(&b, 6)
	step(&b, move_to(at), press_at(at, 1, .Right))
	step(&b, release_at(at, .Right))
	expect_state(t, &b, "say he|llo there")
	testing.expect_value(t, b.asked_at, Maybe(Vec2)(at))
	testing.expect(t, overlay_is_open(&b.c, id_root("menu")))
	step(&b, key(.Escape))
	testing.expect_value(t, b.c.focus, FIELD)

	click_text(&b, at, 2)
	expect_state(t, &b, "say ^hello |there")
	step(&b, press_at(at, 1, .Right), release_at(at, .Right))
	expect_state(t, &b, "say ^hello |there")
	testing.expect_value(t, len(painted(&b, color_alpha(b.theme.colors.text, 0.16))), 1)
	board_write(&b.board, "bye ")
	rest(t, &b)
	click(&b.rig, "paste")
	expect_state(t, &b, "say bye |there")
	testing.expect_value(t, b.changed, 1)
	testing.expect_value(t, b.c.focus, FIELD)

	step(&b, key(.End))
	caret := b.out.ime_rect.? or_else {}
	step(&b, key(.Menu))
	testing.expect_value(t, b.asked_at, Maybe(Vec2)(Vec2{caret.x, caret.y + caret.h}))
	step(&b, key(.Escape))
	expect_state(t, &b, "say bye there|")

	testing.expect(t, field_can(&b.edit, .Undo) && !field_can(&b.edit, .Redo))
	testing.expect(t, !field_can(&b.edit, .Cut) && field_can(&b.edit, .Select_All))
	testing.expect(t, !field_can(&b.edit, .Paste, true))
	field_perform(&b.c, FIELD, .Select_All)
	step(&b)
	field_perform(&b.c, FIELD, .Cut)
	step(&b)
	expect_state(t, &b, "|")
	testing.expect_value(t, board_text(&b), "say bye there")
}

@(test)
cut_keeps_text_that_did_not_reach_the_clipboard :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b, "abc", needs_engine = false) do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	step(&b, key(.A, {.Ctrl}))
	b.board.busy = true
	step(&b, key(.X, {.Ctrl}))
	b.c.clipboard.write = nil
	step(&b, key(.Delete, {.Shift}))
	expect_state(t, &b, "^abc|")
	testing.expect_value(t, b.changed, 0)
	b.c.clipboard.write = board_write
	b.board.busy = false
	step(&b, key(.X, {.Ctrl}))
	expect_state(t, &b, "|")
	testing.expect_value(t, board_text(&b), "abc")
}

@(test)
rename_field_puts_the_caret_in_the_cleaned_name :: proc(t: ^testing.T) {
	b: Bench
	b.kind = .Rename
	b.label = "one\r\ntwo"
	b.box_width = 360
	if !bench_init(&b, needs_engine = false) do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	write_keys(&b, "x")
	testing.expect_value(t, txt.edit_text(&b.edit), "x")
}

@(private = "file")
Two_Fields :: struct {
	using rig: Rig,
	a, b:      txt.Edit,
}

@(test)
leaving_a_field_mid_composition_drops_the_ime_for_a_frame :: proc(t: ^testing.T) {
	f: Two_Fields
	sys: txt.System
	if !txt.test_text_system(&sys) do return
	defer txt.system_destroy(&sys)
	txt.edit_init(&f.a)
	txt.edit_init(&f.b)
	defer {rig_destroy(&f.rig); txt.edit_destroy(&f.a); txt.edit_destroy(&f.b)}
	rig_init(&f.rig, proc(r: ^Rig) {
		f := (^Two_Fields)(r)
		if column(&r.c, {width = fill(), height = fill(), gap = 10}) {
			text_field(&r.c, &f.a, id = id_root("a"))
			text_field(&r.c, &f.b, id = id_root("b"))
		}
	})
	f.c.text = &sys
	click(&f.rig, "a")
	frame(&f.rig, input.Ime_Event{phase = .Update, text = "ni", cursor = 2})
	testing.expect(t, f.out.ime_rect != nil)
	pos := middle(&f.rig, "b")
	frame(&f.rig, move_to(pos), press_at(pos))
	testing.expect_value(t, txt.edit_text(&f.a), "ni")
	testing.expect_value(t, f.out.ime_rect, nil)
	frame(&f.rig)
	testing.expect(t, f.out.ime_rect != nil, "the next field gets its input method back")
}

@(test)
rename_selects_the_name_without_its_extension :: proc(t: ^testing.T) {
	cases := [?][2]string {
		{".env", "^.env|"},
		{"a.tar.gz", "^a.tar|.gz"},
		{"v1.2", "^v1|.2"},
		{"draft.", "^draft.|"},
		{"notes.backup", "^notes.backup|"},
	}
	for each in cases {
		b: Bench
		b.kind = .Rename
		b.label = each[0]
		b.box_width = 360
		if !bench_init(&b, needs_engine = false) do return
		defer bench_destroy(&b)
		click(&b.rig, "field")
		expect_state(t, &b, each[1])
	}
}

@(test)
rename_field_edits_in_place :: proc(t: ^testing.T) {
	b: Bench
	b.kind = .Rename
	b.label = "cat-loaf.gif"
	b.menu = true
	b.box_width = 360
	if !bench_init(&b, needs_engine = false) do return
	defer bench_destroy(&b)
	idle, has_label := tree_find(b.out.tree, .Button, "Name")
	testing.expect(t, has_label && idle.value == "cat-loaf.gif")
	height := idle.rect.h
	click(&b.rig, "field")
	testing.expect_value(t, b.editing, true)
	testing.expect_value(t, b.started, 1)
	expect_state(t, &b, "^cat-loaf|.gif")
	testing.expect_value(t, b.focused, true)
	testing.expect_value(t, at(&b.rig, "field").h, height)
	write_keys(&b, " dog ")
	step(&b, key(.Enter))
	testing.expect_value(t, strings.to_string(b.name), "dog .gif")
	testing.expect_value(t, b.submitted, 1)
	testing.expect_value(t, b.editing, true)
	step(&b, key(.A, {.Ctrl}))
	write_keys(&b, "  bird  ")
	testing.expect_value(t, b.focused, true)

	pos := byte_at(&b, 3)
	step(&b, move_to(pos), press_at(pos, 1, .Right))
	step(&b, release_at(pos, .Right))
	testing.expect(t, overlay_is_open(&b.c, id_root("menu")))
	step(&b)
	testing.expect_value(t, b.submitted, 1)
	testing.expect_value(t, b.editing, true)
	step(&b, key(.Escape))
	testing.expect_value(t, b.editing, true)

	click(&b.rig, "other")
	testing.expect_value(t, b.submitted, 2)
	testing.expect_value(t, strings.to_string(b.name), "bird")
	step(&b)
	testing.expect_value(t, b.submitted, 2)

	b.editing = false
	step(&b)
	b.editing = true
	step(&b)
	expect_state(t, &b, "^cat-loaf|.gif")
	step(&b, key(.Escape))
	testing.expect_value(t, b.editing, false)
	testing.expect_value(t, b.cancelled, 1)
	testing.expect_value(t, b.escaped, 0)
	step(&b, key(.Enter))
	testing.expect_value(t, b.editing, true)
	step(&b, key(.Enter))
	testing.expect_value(t, b.editing, false)
	testing.expect_value(t, b.submitted, 2)
	testing.expect_value(t, b.cancelled, 2)
}

@(test)
text_field_shows_an_error_and_takes_no_input_when_disabled :: proc(t: ^testing.T) {
	b: Bench
	b.style.error = "That name is taken."
	b.style.placeholder = "Name"
	if !bench_init(&b, "abc", needs_engine = false) do return
	defer bench_destroy(&b)
	rest(t, &b)
	_, told := tree_find(b.out.tree, .Text, "That name is taken.")
	testing.expect(t, told, "the message is in the tree")
	red := 0
	for p in b.list.prims[.Base] do if p.stroke == b.theme.colors.danger do red += 1
	testing.expect_value(t, red, 1)
	b.style.disabled = true
	step(&b)
	step(&b, key(.Tab))
	testing.expect_value(t, b.c.focus, id_root("other"))
	pos := middle(&b.rig, "field")
	step(&b, move_to(pos), press_at(pos), release_at(pos), typed("x"))
	expect_state(t, &b, "abc|")
	node, _ := tree_find(b.out.tree, .Text_Field, "Name")
	testing.expect(t, node != nil && .Disabled in node.marks)
}

@(test)
focused_field_blinks_without_animating :: proc(t: ^testing.T) {
	b: Bench
	if !bench_init(&b, "abc") do return
	defer bench_destroy(&b)
	click(&b.rig, "field")
	rest(t, &b)
	testing.expect(t, b.out.wake_at != WAKE_NEVER)
	shown := 0
	for _ in 0 ..< 4 {
		wait := b.out.wake_at - b.now
		testing.expect(t, wait > 0.3 && wait <= 0.5)
		out := frame_at(&b.rig, wait)
		testing.expect(t, !out.animating && !out.rebuild)
		shown += len(painted(&b, b.theme.colors.caret))
	}
	testing.expect_value(t, shown, 2)
}

@(test)
key_recorder_reports_combos_and_reasons :: proc(t: ^testing.T) {
	b: Bench
	b.kind = .Recorder
	b.recorder = {
		name = "Quick Pick",
		can_reset = true,
		judge = proc(combo: input.Key_Combo) -> Recorder_Answer {
			if combo == {key = .Escape} do return .Cancel
			if combo == {key = .Backspace} do return .Clear
			return .Record if combo.mods & {.Ctrl, .Alt, .Win} != {} else .Reject
		},
	}
	if !bench_init(&b, needs_engine = false) do return
	defer bench_destroy(&b)
	value :: proc(b: ^Bench) -> string {
		node, _ := tree_find(b.out.tree, .Key_Recorder, "Quick Pick")
		return node.value if node != nil else "missing"
	}
	testing.expect_value(t, value(&b), "")
	click(&b.rig, "field")
	testing.expect_value(t, b.recording, true)
	testing.expect_value(t, value(&b), "Press keys…")

	step(&b, key(.Ctrl, {.Ctrl}))
	step(&b, key(.Alt, {.Ctrl, .Alt}))
	testing.expect_value(t, value(&b), "Ctrl+Alt+…")
	step(&b, key_up(.Alt, {.Ctrl}), key_up(.Ctrl))
	testing.expect_value(t, b.rejected[.Modifiers_Only], 1)
	step(&b, key(.A), typed("a"))
	testing.expect_value(t, b.rejected[.Refused], 1)
	testing.expect_value(t, b.outside, 0)
	testing.expect(t, b.out.animating, "a refusal shakes")
	step(&b, key(input.Key(0xFF)))
	testing.expect_value(t, b.rejected[.Unknown_Key], 1)
	step(&b, key(.Tab))
	testing.expect_value(t, b.c.focus, FIELD)
	testing.expect_value(t, b.rejected[.Refused], 2)
	testing.expect_value(t, b.recording, true)

	step(&b, key(.Ctrl, {.Ctrl}), key(.K, {.Ctrl}), key_up(.K, {.Ctrl}), key_up(.Ctrl))
	testing.expect_value(t, b.recording, false)
	testing.expect_value(t, b.combo, Maybe(input.Key_Combo)(input.Key_Combo{.K, {.Ctrl}}))
	testing.expect_value(t, value(&b), "Ctrl+K")

	step(&b, key(.Enter))
	testing.expect_value(t, b.recording, true)
	step(&b, input.Key_Event{key = .Enter, down = true, repeat = true}, key_up(.Enter))
	testing.expect_value(t, b.rejected[.Refused], 2)
	step(&b, key(.Escape))
	testing.expect_value(t, b.recording, false)
	testing.expect_value(t, b.cancelled, 1)
	testing.expect_value(t, b.escaped, 0)
	testing.expect_value(t, value(&b), "Ctrl+K")

	click(&b.rig, "field")
	step(&b, key(.Backspace))
	testing.expect_value(t, b.combo, nil)
	testing.expect_value(t, value(&b), "")
	click(&b.rig, "field")
	click(&b.rig, "other")
	testing.expect_value(t, b.recording, false)
	testing.expect_value(t, b.cancelled, 2)
	click(&b.rig, "field")
	b.active = false
	step(&b)
	testing.expect_value(t, b.recording, false)
	b.active = true

	node, _ := tree_find(b.out.tree, .Key_Recorder)
	step(&b, move_to({node.rect.x + 5, node.rect.y + 5}))
	rest(t, &b)
	reset, offered := tree_find(b.out.tree, .Button, "Use Default")
	if !testing.expect(t, offered, "hover offers the default") do return
	pos := Vec2{reset.rect.x + 5, reset.rect.y + 5}
	step(&b, move_to(pos), press_at(pos))
	step(&b, release_at(pos))
	testing.expect_value(t, b.reset, 1)
	testing.expect_value(t, b.out.duplicate_ids, 0)
}
