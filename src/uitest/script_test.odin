package uitest

import "core:fmt"
import "core:reflect"
import "core:strings"
import "core:testing"
import "core:time"

import "../input"

EVERY_COMMAND :: `size 900 600.5
scale 1.5
theme dark
theme light
wait
tick 2500
click name:"Search Images"
click role:button name~"Copy" nth:2
double-click id:row-3
right-click role:row selected:yes
hover id:copy disabled:no
leave
press id:"has space"
release
drag role:row name:"cat" to id:trash
drag id:splitter by -40 0.5
wheel role:list 0 -3
type cat pictures "quoted" inside \ too
type "  padded\t\"both\" ways\\\n"
key Down
key Ctrl+C
key Ctrl+Alt+Shift+Win+K
key 5
key Slash
compose にほ 3
compose "に ほ"
commit 日本
cancel
focus off
focus on
expect name:"Notice" text:"Copied cat-01"
expect role:row focused:yes checked:no count:0
shot search-cat
tree search-cat
drop "C:\\Users\\me\\My Files\\a.png" plain\path.gif ""
`

HOST_COMMANDS := [?]Command_Spec{{"drop", "drop FILE...", 1, ANY_COUNT}, {"window", "window main|quickpick", 1, 1}}

@(test)
script_round_trips :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	steps, failures := parse(EVERY_COMMAND, HOST_COMMANDS[:])
	testing.expectf(t, len(failures) == 0, "%v", failures)
	text := format(steps)
	testing.expectf(t, text == EVERY_COMMAND, "formatted text:\n%s", text)

	again, _ := parse(text, HOST_COMMANDS[:])
	testing.expect_value(t, len(again), len(steps))
	for step, i in steps {
		before, after := fmt.tprint(step), fmt.tprint(again[i])
		testing.expectf(t, before == after, "step %d: %s and %s", i, before, after)
	}

	seen: bit_set[Verb]
	for line in strings.split_lines(EVERY_COMMAND) {
		word := strings.fields(line)
		if len(word) == 0 do continue
		for spec, verb in VERBS do if spec.name == word[0] do seen += {verb}
	}
	for spec, verb in VERBS do testing.expectf(t, verb in seen, "%s is not covered", spec.name)
}

@(test)
script_values :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	steps, failures := parse(
		"\ufeffsize 900 600\r\n\r\n  click   name:\"Search Images\"  focused:no\r\ntype  a b\r\nkey ctrl+pgdn\r\ntick 40\r\n",
	)
	testing.expectf(t, len(failures) == 0, "%v", failures)
	testing.expect_value(t, len(steps), 5)
	testing.expect_value(t, steps[0].action.(Size_Step), Size_Step{900, 600})
	click := steps[1].action.(Click_Step)
	testing.expect_value(t, steps[1].line, 3)
	testing.expect_value(t, click.target.conditions[0].value, "Search Images")
	testing.expect(t, click.target.tested == {.Focused} && click.target.wanted == {})
	testing.expect_value(t, steps[2].action.(Type_Step).text, "a b")
	testing.expect_value(t, steps[3].action.(Key_Step).combo, input.Key_Combo{.Page_Down, {.Ctrl}})
	testing.expect_value(t, steps[4].action.(Tick_Step).duration, 40 * time.Millisecond)
}

@(test)
script_errors_name_line_and_expectation :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	cases := [?]struct {
		source: string,
		line:   int,
		want:   string,
	} {
		{"wait\nclik id:a", 2, `expected a command (size, scale, theme, wait, tick, click, double-click, right-click, hover, leave, press, release, drag, wheel, type, key, compose, commit, cancel, focus, expect, shot, tree, drop, window), got "clik"`},
		{"size 900", 1, "expected `size WIDTH HEIGHT`, got `size 900`"},
		{"\n\nsize 900 tall", 3, `expected a height, got "tall"`},
		{"scale 0", 1, "expected a scale above 0, got 0"},
		{"scale nan", 1, `expected a scale, got "nan"`},
		{"theme blue", 1, `expected dark or light, got "blue"`},
		{"wait 5", 1, "expected `wait`, got `wait 5`"},
		{"tick -5", 1, `expected a number of milliseconds, got "-5"`},
		{"click", 1, "expected `click SELECTOR`, got `click`"},
		{"click Copy", 1, `expected FIELD:VALUE such as name:"Copy", got "Copy"`},
		{"click label:Copy", 1, `expected a field (role, id, name, text, disabled, focused, checked, selected, expanded, nth, count), got "label"`},
		{"click name:a name:b", 1, "expected each field once, got name twice"},
		{"click name:a count:2", 1, "expected a selector without count, because only expect takes count:N"},
		{"click nth:2", 1, "expected at least one of role, id, name, text or a state in the selector"},
		{"click id:a nth:0", 1, `expected a position from 1, got "0"`},
		{"click id:a focused:maybe", 1, `expected yes or no, got "maybe"`},
		{"click checked~yes", 1, `expected role, id, name or text before ~, got "checked"`},
		{`click name:"Copy`, 1, "expected a closing quote for `\"Copy`"},
		{`click name:"Copy"x`, 1, "expected a space after a closing quote, got `x`"},
		{`type "a\q"`, 1, `expected \", \\, \n, \r or \t in a quoted text, got \q"`},
		{`type "a" b`, 1, "expected one quoted text after type, got `\"a\" b`"},
		{"drag id:a id:b id:c", 1, "expected `drag SELECTOR to SELECTOR, or drag SELECTOR by DX DY`, got `drag id:a id:b id:c`"},
		{"drag id:a by 5", 1, "expected `drag SELECTOR to SELECTOR, or drag SELECTOR by DX DY`, got `drag id:a by 5`"},
		{"key Ctrl+Nope", 1, `expected a key such as Down, F5 or Ctrl+C, got "Ctrl+Nope"`},
		{"compose に 1", 1, "expected a cursor on a character boundary in 0..3, got 1"},
		{"expect id:a nth:1", 1, "expected a selector without nth, because expect takes count:N"},
		{"shot a.b", 1, `expected a name of letters, digits, - and _, got "a.b"`},
		{"shot a\ntree a\nshot A", 3, `expected a new name, but line 1 already writes "A"`},
		{"window", 1, "expected `window main|quickpick`, got `window`"},
	}
	for c in cases {
		_, failures := parse(c.source, HOST_COMMANDS[:])
		if !testing.expectf(t, len(failures) == 1, "%q gave %v", c.source, failures) do continue
		testing.expectf(t, failures[0].line == c.line, "%q failed on line %d", c.source, failures[0].line)
		testing.expectf(t, failures[0].message == c.want, "%q\n got %s\nwant %s", c.source, failures[0].message, c.want)
	}
	_, failures := parse("one\nwait\ntwo\nthree")
	testing.expect_value(t, len(failures), 3)
	testing.expect_value(t, failures[2].line, 4)
}

@(test)
every_key_round_trips :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for field in reflect.enum_fields_zipped(input.Key) {
		key := input.Key(field.value)
		if key == .None do continue
		b := strings.builder_make()
		write_combo(&b, {key, {.Shift}})
		combo, ok := parse_combo(strings.to_string(b))
		testing.expectf(t, ok && combo == {key, {.Shift}}, "%v became %q, then %v", key, strings.to_string(b), combo)
	}
	for r in rune(' ') ..= '~' {
		combo, ok := combo_of_rune(r)
		back, prints := rune_of_combo(combo)
		testing.expectf(t, ok && prints && back == r, "%c became %v, then %c", r, combo, back)
	}
}

@(test)
tree_dump_and_selectors :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	nodes := []Node {
		{role = "window", name = "Kura"},
		{role = "textbox", id = "search", name = "Search \"Images\"", text = "cat", depth = 1, flags = {.Focused}},
		{role = "list", id = "rows", depth = 1},
		{role = "row", name = "cat-01", depth = 2, flags = {.Selected}},
		{role = "row", name = "cat-02", depth = 2, flags = {.Disabled, .Checked}},
	}
	want := `role:window name:"Kura"
  role:textbox id:search name:"Search \"Images\"" text:"cat" focused:yes
  role:list id:rows
    role:row name:"cat-01" selected:yes
    role:row name:"cat-02" disabled:yes checked:yes
`
	got := dump_tree(nodes)
	testing.expectf(t, got == want, "%s", got)

	cases := [?]struct {
		selector: string,
		names:    []string,
	} {
		{`role:row`, {"cat-01", "cat-02"}},
		{`role:row nth:2`, {"cat-02"}},
		{`role:row nth:3`, {}},
		{`name~"cat"`, {"cat-01", "cat-02"}},
		{`role:row selected:no`, {"cat-02"}},
		{`role:row disabled:no selected:yes`, {"cat-01"}},
		{`text:"cat"`, {`Search "Images"`}},
		{`name:"cat"`, {}},
	}
	for c in cases {
		tokens, _ := scan_tokens(c.selector)
		s, _, problem := parse_selector(tokens)
		testing.expectf(t, problem == nil, "%s: %v", c.selector, problem)
		found := find_nodes(nodes, s)
		testing.expectf(t, len(found) == len(c.names), "%s found %v", c.selector, found)
		if len(found) != len(c.names) do continue
		for n, i in found do testing.expect_value(t, n.name, c.names[i])
	}
	for n in nodes {
		b := strings.builder_make()
		write_node(&b, n)
		tokens, _ := scan_tokens(strings.to_string(b))
		s, _, _ := parse_selector(tokens)
		found := find_nodes(nodes, s)
		testing.expectf(t, len(found) == 1 && found[0].name == n.name, "a dumped row selects its node: %s", strings.to_string(b))
	}
}
