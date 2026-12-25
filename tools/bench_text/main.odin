package bench_text

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import win "core:sys/windows"

import "veil:draw"
import "veil:input"
import "veil:text"
import "veil:ui"

WORDS := []string{"the", "quick", "brown", "fox", "renders", "glyphs", "into", "an", "atlas", "while", "typing", "continues", "smoothly", "layout"}

make_doc :: proc(bytes, line: int) -> string {
	b := strings.builder_make()
	seed := u32(1)
	col := 0
	for strings.builder_len(b) < bytes {
		seed = seed * 1664525 + 1013904223
		w := WORDS[(seed >> 16) % u32(len(WORDS))]
		strings.write_string(&b, w)
		col += len(w) + 1
		if line > 0 && col >= line {
			strings.write_byte(&b, '\n')
			col = 0
		} else do strings.write_byte(&b, ' ')
	}
	return strings.to_string(b)
}

ms :: proc(t: time.Tick) -> f64 {return time.duration_milliseconds(time.tick_since(t))}

foreign import k32 "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign k32 {
	QueryThreadCycleTime :: proc(t: win.HANDLE, c: ^u64) -> win.BOOL ---
}
cycles :: proc() -> f64 {
	c: u64
	QueryThreadCycleTime(win.GetCurrentThread(), &c)
	return f64(c) / 1e6
}

Stat :: struct {
	med, lo: f64,
}
stat :: proc(v: []f64) -> Stat {
	slice.sort(v)
	return {v[len(v) / 2], v[0]}
}

P :: text.Params {
	style = {family = .UI, weight = 400, size_dip = 14},
	scale = 1,
	wrap = .Word,
	max_width = 700,
	line_height = 20,
}

main :: proc() {
	mode := os.args[1]
	size := strconv.parse_int(os.args[2]) or_else 1024
	line := strconv.parse_int(os.args[3]) or_else 80
	reps := strconv.parse_int(os.args[4]) or_else 5
	sys: text.System
	t := time.tick_now()
	_, _, ok := text.dwrite_system_init(&sys, .Grayscale, {}, "en-us")
	assert(ok)
	if mode == "start" {
		a := ms(t)
		t = time.tick_now()
		l := text.layout(&sys, "Hello", P)
		b := ms(t)
		t = time.tick_now()
		for g in l.glyphs do text.glyph_quad(&sys, g, {})
		fmt.printfln("start: system_init %.2f ms, first layout %.2f ms, first raster %.2f ms", a, b, ms(t))
		return
	}
	doc := make_doc(size, line)
	switch mode {
	case "layout":
		miss, hit, caret, sel, mv, ed := make([]f64, reps), make([]f64, reps), make([]f64, reps), make([]f64, reps), make([]f64, reps), make([]f64, reps)
		lines, clusters, bytes: int
		for i in 0 ..< reps {
			c0 := cycles()
			t = time.tick_now()
			l, _ := text.layout_make(&sys, doc, P)
			miss[i] = ms(t)
			fmt.printf("[%.0f Mcyc] ", cycles() - c0)
			free_all(context.temp_allocator)
			lines, clusters = len(l.lines), len(l.clusters)
			bytes = slice.size(l.lines) + slice.size(l.glyphs) + slice.size(l.clusters) + slice.size(l.visual)
			t = time.tick_now()
			_ = text.caret(&l, len(doc) - 2)
			caret[i] = ms(t)
			t = time.tick_now()
			rects := make([dynamic]text.Rect)
			text.selection(&l, 0, len(doc), &rects)
			sel[i] = ms(t)
			delete(rects)
			e: text.Edit
			text.edit_init(&e, true, doc)
			e.cursor = len(doc) / 2
			e.anchor = e.cursor
			t = time.tick_now()
			text.edit_op(&e, &l, .Down)
			mv[i] = ms(t)
			t = time.tick_now()
			text.edit_insert(&e, "x")
			ed[i] = ms(t)
			text.edit_destroy(&e)
			text.layout_destroy(&l)
			_ = text.layout(&sys, doc, P)
			t = time.tick_now()
			_ = text.layout(&sys, doc, P)
			hit[i] = ms(t)
		}
		m, h := stat(miss), stat(hit)
		fmt.printfln(
			"layout %d B line %d: miss med %.3f min %.3f ms | hit med %.4f ms | caret end %.4f | select all %.3f | down %.4f | insert %.4f | lines %d clusters %d layout %.2f MB",
			len(doc), line, m.med, m.lo, h.med, stat(caret).med, stat(sel).med, stat(mv).med, stat(ed).med, lines, clusters, f64(bytes) / (1 << 20),
		)
	case "editor", "field":
		c: ui.Context
		ui.init(&c, &sys)
		list: draw.List
		theme := ui.theme_make(true)
		e: text.Edit
		text.edit_init(&e, mode == "editor", doc)
		now := 1.0
		width: f32 = 800
		frame :: proc(c: ^ui.Context, list: ^draw.List, theme: ^ui.Theme, e: ^text.Edit, now: ^f64, width: f32, editor: bool, events: []input.Event) -> f64 {
			now^ += 1.0 / 60
			ev := events
			t := time.tick_now()
			for pass := 0; pass < 4; pass += 1 {
				ui.begin(c, {events = ev, size = {width, 600}, scale = 1, now = now^, window_active = true, theme = theme, caret_blink_ms = 500, again = pass > 0}, list)
				if editor do ui.text_editor(c, ui.id_root("e"), e, {height = ui.dip(560)})
				else do ui.text_field(c, ui.id_root("e"), e)
				out := ui.end(c)
				ev = nil
				if !out.rebuild do break
			}
			text.frame_end(c.text)
			free_all(context.temp_allocator)
			return ms(t)
		}
		ed := mode == "editor"
		first := frame(&c, &list, &theme, &e, &now, width, ed, nil)
		frame(&c, &list, &theme, &e, &now, width, ed, {input.Mouse_Move{pos = {200, 15}}})
		frame(&c, &list, &theme, &e, &now, width, ed, {input.Mouse_Event{pos = {200, 15}, button = .Left, down = true, clicks = 1}})
		frame(&c, &list, &theme, &e, &now, width, ed, {input.Mouse_Event{pos = {200, 15}, button = .Left, clicks = 1}})
		for _ in 0 ..< 3 do frame(&c, &list, &theme, &e, &now, width, ed, nil)
		idle, move := make([]f64, reps), make([]f64, reps)
		type: [3][]f64
		type_cyc: [3]f64
		for i in 0 ..< reps do idle[i] = frame(&c, &list, &theme, &e, &now, width, ed, nil)
		at := [3]int{0, len(doc) / 2, len(doc)}
		n0 := len(e.buf)
		for &v, k in type {
			v = make([]f64, reps)
			c0 := cycles()
			defer type_cyc[k] = (cycles() - c0) / f64(reps)
			e.cursor = at[k]
			e.anchor = e.cursor
			for i in 0 ..< reps do v[i] = frame(&c, &list, &theme, &e, &now, width, ed, {input.Text_Event{text = "x"}})
		}
		for i in 0 ..< reps do move[i] = frame(&c, &list, &theme, &e, &now, width, ed, {input.Key_Event{key = .Left, down = true}})
		resize := make([]f64, reps)
		for i in 0 ..< reps {
			width -= 3
			resize[i] = frame(&c, &list, &theme, &e, &now, width, ed, nil)
		}
		fmt.printfln(
			"%s %d B line %d: first %.2f | idle %.3f | caret move %.3f | type start %.3f mid %.3f end %.3f | resize %.3f ms (medians) | type min %.3f ms, %.1f Mcycles a key | typed %d | prims %d | cache %.1f MB",
			mode, len(doc), line, first, stat(idle).med, stat(move).med, stat(type[0]).med, stat(type[1]).med, stat(type[2]).med, stat(resize).med, stat(type[1]).lo, type_cyc[1],
			len(e.buf) - n0, draw.list_count(&list), f64(sys.layout_bytes) / (1 << 20),
		)
	}
}
