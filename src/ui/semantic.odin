package ui

import "core:fmt"
import "core:strings"

Role :: enum u8 {
	None,
	Group,
	Text,
	Image,
	Button,
	Link,
	Toggle,
	Combo,
	Tab,
	Pill,
	Text_Field,
	Key_Recorder,
	List,
	List_Row,
	Grid,
	Grid_Cell,
	Menu,
	Menu_Item,
	Popover,
	Dialog,
	Tooltip,
	Notice,
	Progress,
	Separator,
	Splitter,
	Scroll_Area,
	Scrollbar,
}

Mark :: enum u8 {
	Disabled,
	Focused,
	Selected,
	Checked,
	Expanded,
	Busy,
}

Marks :: bit_set[Mark;u8]

Semantic_Node :: struct {
	id:      Id,
	parent:  int,
	depth:   int,
	role:    Role,
	name:    string,
	value:   string,
	marks:   Marks,
	rect:    Rect,
	visible: Rect,
}

Semantic_Tree :: struct {
	nodes: [dynamic]Semantic_Node,
}

tree_find :: proc(t: ^Semantic_Tree, role: Role = .None, name := "", nth := 0) -> (node: ^Semantic_Node, ok: bool) {
	left := nth
	for &n in t.nodes {
		if role != .None && n.role != role do continue
		if name != "" && n.name != name do continue
		if left == 0 do return &n, true
		left -= 1
	}
	return nil, false
}

tree_write :: proc(b: ^strings.Builder, t: ^Semantic_Tree) {
	for n in t.nodes {
		for _ in 0 ..< n.depth do strings.write_string(b, "  ")
		fmt.sbprint(b, n.role)
		if n.name != "" do fmt.sbprintf(b, " %q", n.name)
		if n.value != "" do fmt.sbprintf(b, " = %q", n.value)
		for mark in Mark {
			if mark in n.marks do fmt.sbprintf(b, " [%v]", mark)
		}
		if rect_empty(n.visible) do strings.write_string(b, " (offscreen)")
		strings.write_byte(b, '\n')
	}
}

tree_dump :: proc(t: ^Semantic_Tree, allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	tree_write(&b, t)
	return strings.to_string(b)
}

@(private)
semantic_record :: proc(c: ^Context, b: ^Box, visible: Rect, w: ^Walk) {
	if b.role == .None do return
	marks := b.marks
	if b.disabled do marks += {.Disabled}
	if b.id != 0 && b.id == c.focus do marks += {.Focused}
	append(
		&c.tree.nodes,
		Semantic_Node {
			id = b.id,
			parent = w.semantic,
			depth = w.depth,
			role = b.role,
			name = b.name,
			value = b.value,
			marks = marks,
			rect = b.rect,
			visible = visible,
		},
	)
	w.semantic = len(c.tree.nodes) - 1
	w.depth += 1
}
