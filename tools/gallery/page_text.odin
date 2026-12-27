package gallery

import "veil:input"
import "veil:text"
import "veil:ui"

@(private = "file")
Text_Page :: struct {
	name:          text.Edit,
	empty:         text.Edit,
	noted:         text.Edit,
	taken:         text.Edit,
	locked:        text.Edit,
	fixed:         text.Edit,
	long:          text.Edit,
	tag:           text.Edit,
	find:          text.Edit,
	filter:        text.Edit,
	pick:          text.Edit,
	caption:       text.Edit,
	blank:         text.Edit,
	title:         text.Edit,
	title_name:    [dynamic]u8,
	title_editing: bool,
	title_error:   bool,
	quick:         Maybe(input.Key_Combo),
	rename:        Maybe(input.Key_Combo),
	add:           Maybe(input.Key_Combo),
	reload:        Maybe(input.Key_Combo),
	remove:        Maybe(input.Key_Combo),
}

@(private = "file")
CAPTION ::
	"Release checklist, written on the whiteboard after standup.\n" +
	"Ship the build, then tell שלום the launch is live. " +
	"日本語の字幕も検索できます。 Paste into chat with 🎉 or 👩‍💻, and undo if it looks wrong.\n" +
	"\n" +
	"مرحبا بالعالم\n" +
	"Search finds every word in this text."

@(private = "file")
page: Text_Page

@(init, private = "file")
text_register :: proc "contextless" () {
	page_add("Text", text_page)
}

@(private = "file")
text_page_reset :: proc() {
	edits := [?]^text.Edit {
		&page.name,
		&page.empty,
		&page.noted,
		&page.taken,
		&page.locked,
		&page.fixed,
		&page.long,
		&page.tag,
		&page.find,
		&page.filter,
		&page.pick,
		&page.caption,
		&page.blank,
		&page.title,
	}
	if cap(page.title_name) > 0 {
		for e in edits do text.edit_destroy(e)
		delete(page.title_name)
	}
	page = {}
	text.edit_init(&page.name, false, "deploy-friday.png")
	text.edit_init(&page.empty)
	text.edit_init(&page.noted, false, "192.168.1.24:7420")
	text.edit_init(&page.taken, false, "cat-loaf.gif")
	text.edit_init(&page.locked, false, "Managed by your team")
	text.edit_init(&page.fixed, false, "C:\\Users\\kura\\Pictures")
	text.edit_init(&page.long, false, "Screenshot 2026-12-18 at 14.02.37, second monitor, cropped.png")
	text.edit_init(&page.tag, false, "reaction")
	text.edit_init(&page.find)
	text.edit_init(&page.filter, false, "cats")
	text.edit_init(&page.pick)
	text.edit_init(&page.caption, true, CAPTION)
	text.edit_init(&page.blank, true)
	text.edit_init(&page.title)
	append(&page.title_name, "mind-blown.webp")
	page.quick = input.Key_Combo{.K, {.Ctrl, .Alt}}
	page.rename = input.Key_Combo{.F2, {}}
	page.reload = input.Key_Combo{.R, {.Ctrl}}
	page.remove = input.Key_Combo{.Delete, {}}
}

@(private = "file")
judge :: proc(combo: input.Key_Combo) -> ui.Recorder_Answer {
	if combo == {key = .Escape} do return .Cancel
	if combo == {key = .Backspace} do return .Clear
	if combo.mods & {.Ctrl, .Alt, .Win} != {} do return .Record
	return .Record if combo.key >= .F1 && combo.key <= .F24 else .Reject
}

@(private = "file")
text_page :: proc(c: ^ui.Context) {
	fresh := ui.data(c, ui.id(c, "text page"), bool)
	if !fresh^ {
		text_page_reset()
		fresh^ = true
	}
	gap := c.theme.metrics.pane_gap
	if ui.row(
		c,
		{flags = {.Scroll_Y}, width = ui.fill(), height = ui.fill(), gap = gap, pad = ui.pad_all(gap), align = .Start},
		id = "text",
	) {
		area := ui.parent_box(c)
		area.paint.fill = c.theme.colors.window
		if ui.column(c, {width = ui.fill(), gap = gap}) {
			fields_pane(c)
			tag_pane(c)
		}
		if ui.column(c, {width = ui.fill(), gap = gap}) {
			search_pane(c)
			editor_pane(c)
			recorder_pane(c)
		}
	}
}

@(private = "file")
pane_begin :: proc(c: ^ui.Context, title: string) -> ^ui.Box {
	colors := &c.theme.colors
	m := &c.theme.metrics
	pane := ui.stack_box(c, 0, .Column, {width = ui.fill(), gap = 8, pad = {12, 6, 12, 12}})
	pane.paint = {
		fill         = colors.pane,
		stroke       = colors.pane_border,
		stroke_width = 1,
		radii        = m.pane_radius,
	}
	ui.push(c, pane)
	if ui.row(c, {width = ui.fill(), height = ui.dip(m.pane_header - 4)}) {
		words(c, title, .Body, .Main)
	}
	return pane
}

@(private = "file")
Ink :: enum u8 {
	Main,
	Muted,
}

@(private = "file")
words :: proc(c: ^ui.Context, str: string, role: ui.Text_Role, ink := Ink.Muted) -> ^ui.Box {
	b := ui.box(c)
	ui.box_text(c, b, str, c.theme.text[role], c.theme.colors.text if ink == .Main else c.theme.colors.text_muted)
	return b
}

@(private = "file")
labelled :: proc(c: ^ui.Context, title: string) -> ^ui.Box {
	line := ui.stack_box(c, 0, .Row, {width = ui.fill(), gap = 10, align = .Start})
	ui.push(c, line)
	if ui.row(c, {width = ui.dip(84), height = ui.dip(c.theme.metrics.control_height)}) {
		words(c, title, .Body, .Main)
	}
	return line
}

@(private = "file")
fields_pane :: proc(c: ^ui.Context) {
	pane := pane_begin(c, "Text fields")
	defer ui.pop(pane)
	{
		line := labelled(c, "Name")
		defer ui.pop(line)
		ui.text_field(c, &page.name, {name = "Name"}, id = ui.id_root("name"))
	}
	{
		line := labelled(c, "Empty")
		defer ui.pop(line)
		ui.text_field(c, &page.empty, {placeholder = "Give it a name"}, id = ui.id_root("empty"))
	}
	{
		line := labelled(c, "Address")
		defer ui.pop(line)
		style := ui.Field_Style {
			name = "Address",
			note = "Shown on the other device under Settings, Devices.",
		}
		ui.text_field(c, &page.noted, style, id = ui.id_root("address"))
	}
	{
		line := labelled(c, "Taken")
		defer ui.pop(line)
		style := ui.Field_Style {
			name  = "Taken",
			error = "Another image is already called cat-loaf.gif.",
		}
		ui.text_field(c, &page.taken, style, id = ui.id_root("taken"))
	}
	{
		line := labelled(c, "Long")
		defer ui.pop(line)
		ui.text_field(c, &page.long, {name = "Long"}, id = ui.id_root("long"))
	}
	{
		line := labelled(c, "Read only")
		defer ui.pop(line)
		ui.text_field(c, &page.fixed, {name = "Read only", read_only = true}, id = ui.id_root("fixed"))
	}
	{
		line := labelled(c, "Disabled")
		defer ui.pop(line)
		ui.text_field(c, &page.locked, {name = "Disabled", disabled = true}, id = ui.id_root("locked"))
	}
}

@(private = "file")
tag_pane :: proc(c: ^ui.Context) {
	pane := pane_begin(c, "Inline")
	defer ui.pop(pane)
	if ui.column(c, {width = ui.fill(), align = .Center, gap = 8, pad = ui.pad_xy(0, 4)}) {
		s := ui.rename_field(
			c,
			ui.id_root("title"),
			&page.title,
			string(page.title_name[:]),
			&page.title_editing,
			{
				name = "Image name",
				text = .Title,
				align = .Center,
				error = "That name is taken." if page.title_error else "",
				keep_message_space = true,
			},
		)
		if s.changed || s.cancelled do page.title_error = false
		if s.submitted {
			page.title_error = s.name == "cat-loaf.gif"
			if !page.title_error {
				clear(&page.title_name)
				append(&page.title_name, s.name)
				page.title_editing = false
				c.rebuild = true
			}
		}
		ui.text_field(
			c,
			&page.tag,
			{name = "Tag", placeholder = "Tag", icon = "\uE8EC", width = ui.fit(96, 200), radius = 14},
			id = ui.id_root("tag"),
		)
	}
}

@(private = "file")
search_pane :: proc(c: ^ui.Context) {
	pane := pane_begin(c, "Search")
	defer ui.pop(pane)
	ui.search_field(c, &page.find, "Search images", {hint = "Ctrl+F"}, id = ui.id_root("find"))
	ui.search_field(
		c,
		&page.filter,
		"Filter or create...",
		{icon = "\uE71C", look = .Quiet},
		id = ui.id_root("filter"),
	)
	if ui.row(c, {width = ui.fill(), pad = ui.pad_xy(4, 4)}) {
		style := ui.Field_Style {
			text   = .Title,
			weight = 400,
			look   = .Bare,
		}
		ui.search_field(c, &page.pick, "Search your images", style, id = ui.id_root("pick"))
	}
}

@(private = "file")
editor_pane :: proc(c: ^ui.Context) {
	pane := pane_begin(c, "Editor")
	defer ui.pop(pane)
	ui.text_editor(c, &page.caption, {name = "Caption", height = ui.dip(112)}, id = ui.id_root("caption"))
	ui.text_editor(
		c,
		&page.blank,
		{
			name = "Blank",
			placeholder = "Write what the image says. Leave it empty if there are no words.",
			height = ui.dip(48),
		},
		id = ui.id_root("blank"),
	)
}

@(private = "file")
recorder_pane :: proc(c: ^ui.Context) {
	pane := pane_begin(c, "Shortcuts")
	defer ui.pop(pane)
	recorder_row(c, "Quick Pick", &page.quick, {.K, {.Ctrl, .Alt}})
	recorder_row(c, "Rename Image", &page.rename, {.F2, {}})
	recorder_row(c, "Add Images", &page.add, {.O, {.Ctrl}})
	recorder_row(c, "Reload", &page.reload, {.R, {.Ctrl}}, warning = true)
	recorder_row(c, "Delete Image", &page.remove, {.Delete, {}}, disabled = true)
}

@(private = "file")
recorder_row :: proc(
	c: ^ui.Context,
	title: string,
	combo: ^Maybe(input.Key_Combo),
	standard: input.Key_Combo,
	warning := false,
	disabled := false,
) {
	if ui.row(c, {width = ui.fill()}) {
		words(c, title, .Body, .Main).width = ui.fill()
		style := ui.Recorder_Style {
			name      = title,
			judge     = judge,
			can_reset = combo^ != standard,
			warning   = warning,
			disabled  = disabled,
		}
		s := ui.key_recorder(c, ui.id_root(title), combo^, style)
		if recorded, ok := s.recorded.?; ok do combo^ = recorded
		if s.cleared do combo^ = nil
		if s.reset do combo^ = standard
	}
}
