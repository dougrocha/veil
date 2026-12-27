# UI

This is an immediate-mode UI. The app describes the whole screen again every frame, as boxes inside boxes. Layout works like flexbox. Veil handles clicks, keys, focus and accessibility for each part.

```odin
ui.begin(&c, frame, &list)
if ui.row(&c, {width = ui.fill(), gap = 8}) {
	ui.label(&c, "Dark mode", width = ui.fill())
	ui.toggle(&c, &dark)
}
out := ui.end(&c)
```

## Blocks

Put the contents of a part in the braces of its `if`. The part ends at the closing brace.

| Block | When its contents run |
| --- | --- |
| `row`, `column`, `scroll_area`, `settings_row`, `split_first`, `split_second`, `float`, `within`, `list_row`, `grid_cell` | Always |
| `menu`, `submenu`, `picker`, `popover`, `modal` | Only while it is open |

```odin
if ui.menu(c, ACTIONS, "Image actions") {
	if ui.menu_item(c, "Copy") do copy_image()
}
```

A call without the `if` doesn't compile. Neither does `if show && ui.row(c)`, so put the block inside `if show { }`. `if !ui.menu(...) do return` compiles, but it ends the menu before its items.

- `ui.parent_box(c)` is the box of the block you are in.
- `ui.within(c, box)` adds parts to a box you already have.
- In a `list_row` or `grid_cell`, `list.item` is the row or cell you are in. It has the box, the clicks and the text colors.
- For a row that starts in one proc and ends in another, use `row_begin` or `column_begin`. They return the box. End it with `ui.pop(box)`.
- `scroll_area`, `float`, `menu`, `submenu`, `picker`, `popover` and `modal` have a `_begin` and an `_end`.
- A row or column that keeps state, such as a scroll position, needs an ID. Example: `if ui.column(c, {flags = {.Scroll_Y}}, id = "list") { }`.

To make your own block, start it with `block_push` and end it with `block_end` in a second proc with the same parameters:

```odin
@(deferred_in = card_end, require_results)
card :: proc(c: ^ui.Context, title: string) -> bool {
	ui.block_push(c, ui.stack_box(c, ui.id(c, title), .Column, {width = ui.fill(), gap = 8}))
	ui.label(c, title)
	return true
}

card_end :: proc(c: ^ui.Context, _: string) {
	ui.block_end(c)
}
```

Don't write `return ui.column(...)`. That column ends when `card` returns, before the contents.

## IDs

Veil uses the ID to find the same part again in the next frame. Most parts make their own:

| Part | Its ID comes from |
| --- | --- |
| `button`, `pill`, `tab_pill`, `settings_row` | The title |
| `icon_button` | The tip |
| `toggle`, `text_field`, `text_editor`, `search_field` | The pointer to the value |

`combo`, `progress`, `image` and `scroll_area` have no title or pointer to make one from. Pass an ID as the second argument: `ui.combo(c, "device", value)`. Menus, dialogs, lists, grids and splits need an `Id`, such as one from `ui.id_root`.

Give a part its own ID with `id`:

```odin
ui.button(c, "Pause" if playing else "Play", id = "play")
for device, i in devices do ui.button(c, "Remove", id = ui.id(c, "remove", i))
```

You need this in three cases:

- The title changes while the part is on screen. Without a fixed ID, the part loses its focus and animation, and a click is lost if the title changes before the button is released.
- Two parts in the same block have the same title.
- The pointer is to a local variable, or into an array whose items move, because it grows or items are removed or sorted.

An ID made from a title, a pointer or plain text only has to be unique in the nearest block that has an ID itself. An `Id` you pass, such as one from `ui.id_root`, has to be unique in the whole window. `ui.end` returns the number of parts whose ID was already taken in `duplicate_ids`.

For a part that other code opens, such as a menu, make a fixed ID: `ACTIONS := ui.id_root("actions")`.

## Sizes

| Size | Meaning |
| --- | --- |
| `fit()` | As big as its content. This is the default |
| `dip(240)` | A fixed size, in units that follow the screen's scale |
| `fill()` | The space that is left. Parts share it by weight |
| `percent(0.5)` | A part of the parent |

`fit`, `fill` and `percent` take a `min` and a `max`.

## Text

```odin
ui.label(c, "Appearance", .Title)
ui.text(c, "3:23 PM", {size = 96, weight = 300, tabular = true}, color)
```

- `label` uses the theme's text styles and colors.
- `text` takes any `Text_Style` and color.

## Styles

A style sets how a part looks. It doesn't change how the part handles clicks, keys, focus and accessibility.

Without a style, a part follows the theme. To change one part, copy the theme's style and set the fields that differ:

```odin
square := ui.toggle_style(c.theme)
square.radius, square.thumb_radius = 4, 2
ui.toggle(c, &dark, style = square)
```

To change every button or toggle in the app, put the style in the theme:

```odin
primary := ui.button_style(&theme, .Primary)
primary.radius = 2
theme.buttons[.Primary] = primary
theme.toggle = square
```

A style you put in the theme keeps its colors, sizes and font when the rest of the theme changes. To update it, make a new theme with `theme_make` and set the style again. `button_style` and `toggle_style` return the style you set, not the default, while one is set.

### `Button_Style`

`button_style(theme, kind)` returns one. Only `button` uses it. Combos and pills follow the theme's colors.

| Field | Meaning |
| --- | --- |
| `fill`, `fill_hover`, `fill_down` | The background at rest, under the mouse and while pressed |
| `border` | The border, one pixel wide. Transparent for none |
| `ink` | The title and the icon |
| `text` | The title's font |
| `height`, `pad`, `radius` | The height, the space left and right, and the corners |
| `raised` | A small shadow |

### `Toggle_Style`

`toggle_style(theme)` returns one.

| Field | Meaning |
| --- | --- |
| `off`, `off_hover` | The track when off |
| `on`, `on_hover`, `on_down` | The track when on |
| `thumb_off`, `thumb_on` | The thumb |
| `width`, `height`, `radius` | The track's size and corners |
| `thumb_inset`, `thumb_radius` | The space around the thumb, and its corners |
| `thumb_stretch` | How much wider the thumb gets while pressed |
| `raised` | A small shadow under the thumb |
| `draw` | A proc that draws the toggle. Veil then draws nothing itself |

With `draw`, a toggle can have any shape. Veil animates `look.on`, `look.hover` and `look.down` between 0 and 1:

```odin
check_draw :: proc(c: ^ui.Context, b: ^ui.Box, l: ^draw.List, look: ui.Toggle_Look) {
	draw.rect(l, b.rect, look.style.off, 4 * c.scale)
	draw.rect(l, draw.rect_inset(b.rect, ui.px(c, 4)), ui.color_alpha(look.style.on, look.on), 2 * c.scale)
}
```

The Basic page of `tools/gallery` shows these styles.
