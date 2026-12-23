package uitest

import "core:fmt"
import "core:strings"

Rect :: struct {
	x, y, w, h: f32,
}

Node_Flag :: enum u8 {
	Disabled,
	Focused,
	Checked,
	Selected,
	Expanded,
}

Node_Flags :: bit_set[Node_Flag;u8]

Node :: struct {
	role:  string,
	name:  string,
	text:  string,
	rect:  Rect,
	flags: Node_Flags,
}

// An empty string matches anything. Flags in `on` must be set and flags in `off` must be clear.
Selector :: struct {
	role:    string,
	name:    string,
	text:    string,
	on, off: Node_Flags,
}

LISTED_NODES :: 8

@(private)
find_nodes :: proc(nodes: []Node, s: Selector) -> []Node {
	found := make([dynamic]Node, context.temp_allocator)
	for n in nodes {
		if s.role != "" && n.role != s.role do continue
		if s.name != "" && n.name != s.name do continue
		if s.text != "" && n.text != s.text do continue
		if s.on <= n.flags && n.flags & s.off == {} do append(&found, n)
	}
	return found[:]
}

@(private)
selector_text :: proc(s: Selector) -> string {
	b := strings.builder_make(context.temp_allocator)
	if s.role != "" do fmt.sbprintf(&b, "role:%s ", s.role)
	if s.name != "" do fmt.sbprintf(&b, "name:%q ", s.name)
	if s.text != "" do fmt.sbprintf(&b, "text:%q ", s.text)
	for flag in s.on + s.off {
		name := strings.to_lower(fmt.tprint(flag), context.temp_allocator)
		fmt.sbprintf(&b, "%s:%s ", name, "yes" if flag in s.on else "no")
	}
	return strings.trim_right_space(strings.to_string(b))
}

@(private)
describe_nodes :: proc(nodes: []Node) -> string {
	b := strings.builder_make(context.temp_allocator)
	for n, i in nodes {
		if i == LISTED_NODES {
			fmt.sbprintf(&b, "; and %d more", len(nodes) - LISTED_NODES)
			break
		}
		if i > 0 do strings.write_string(&b, "; ")
		strings.write_string(&b, selector_text({role = n.role, name = n.name, text = n.text, on = n.flags}))
	}
	return strings.to_string(b)
}

@(private)
describe_nearest :: proc(nodes: []Node, s: Selector) -> string {
	if s.role != "" || s.name != "" {
		near := find_nodes(nodes, {role = s.role, name = s.name})
		if len(near) > 0 do return describe_nodes(near)
	}
	named := make([dynamic]Node, context.temp_allocator)
	for n in nodes do if n.name != "" do append(&named, n)
	if len(named) == 0 do return "none, and no node in the tree has a name"
	return fmt.tprintf("none; the tree has %s", describe_nodes(named[:]))
}
