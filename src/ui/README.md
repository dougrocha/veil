# UI

An immediate-mode UI: the app describes the whole screen again every frame, as boxes inside boxes. Layout works like flexbox. Clicks, keys, focus and accessibility come with each part.

```odin
ui.begin(&c, frame, &list)
if ui.row(&c, {width = ui.fill(), gap = 8}) {
	ui.label(&c, "Dark mode", width = ui.fill())
	ui.toggle(&c, &dark)
}
out := ui.end(&c)
```

## Blocks

What is inside a part goes in the braces of its `if`. The part ends with them.

| Block | Its inside runs |
| --- | --- |
| `row`, `column`, `scroll_area`, `settings_row`, `split_first`, `split_second` | Always |
| `menu`, `submenu`, `picker`, `popover`, `modal` | Only while it is open |

```odin
if ui.menu(c, ACTIONS, "Image actions") {
	if ui.menu_item(c, "Copy") do copy_image()
}
```

Without the `if`, it doesn't compile. `if !ui.menu(...) do return` does compile, but ends the menu before its items.

- `ui.parent_box(c)` is the box of the block you are in.
- When braces don't fit, such as a row that starts in one proc and ends in another, use `row_begin` and `column_begin`, which return the box, and end it with `ui.pop(box)`. `scroll_area`, `menu`, `submenu`, `picker`, `popover` and `modal` have a `_begin` and an `_end`.
- A row or column that remembers something, such as its scroll position, needs an ID: `if ui.column(c, {flags = {.Scroll_Y}}, id = "list") { }`.

## IDs

Veil knows a part from one frame to the next by its ID. Most parts make their own:

| Part | Its ID comes from |
| --- | --- |
| `button`, `pill`, `tab_pill`, `settings_row` | The title |
| `icon_button` | The tip |
| `toggle`, `text_field`, `text_editor`, `search_field` | The pointer to the value |

`combo`, `progress`, `image` and `scroll_area` have nothing to make one from, so they take a name first: `ui.combo(c, "device", value)`.

Give a part its own ID with `id`:

```odin
ui.button(c, "Pause" if playing else "Play", id = "play")
for device, i in devices do ui.button(c, "Remove", id = ui.id(c, "remove", i))
```

This is needed when

- the title changes while the part is on screen. Otherwise it loses its focus and animation.
- two parts in the same block have the same title.
- the pointer is to a local variable, or into an array that grows.

An ID made from a title, a pointer or plain text only has to be unique in the nearest block that has an ID itself. An `Id` you pass, such as one from `ui.id_root`, has to be unique in the whole window. `duplicate_ids` in what `ui.end` returns counts the clashes. For a part you refer to from elsewhere, such as a menu, use a fixed one: `ACTIONS := ui.id_root("actions")`.

## Sizes

| Size | Meaning |
| --- | --- |
| `fit()` | As big as its content. The default |
| `dip(240)` | Fixed, in units that follow the screen's scale |
| `fill()` | The space that is left, shared by weight |
| `percent(0.5)` | A part of the parent |

`fit`, `fill` and `percent` take a `min` and a `max`.

## Text

```odin
ui.label(c, "Appearance", .Title)
ui.text(c, "3:23 PM", {size = 96, weight = 300, tabular = true}, color)
```

- `label` uses a text style and a color of the theme.
- `text` takes any `Text_Style` and color.

## Styles

A style says how a part looks. The part still handles its clicks, keys, focus and accessibility.

Without a style, a part follows the theme. Start from its style and change what should differ:

```odin
square := ui.toggle_style(c.theme)
square.radius, square.thumb_radius = 4, 2
ui.toggle(c, &dark, style = square)
```

To change every one of them in the app, put the style in the theme:

```odin
primary := ui.button_style(&theme, .Primary)
primary.radius = 2
theme.buttons[.Primary] = primary
theme.toggle = square
```

A style in the theme no longer follows the theme's colors. After changing those, or between light and dark, make it again.

### `Button_Style`

From `button_style(theme, kind)`. For `button` only: combos and pills follow the theme's colors.

| Field | Meaning |
| --- | --- |
| `fill`, `fill_hover`, `fill_down` | The background at rest, under the mouse and while pressed |
| `border` | The border, one pixel wide. Transparent for none |
| `ink` | The title and the icon |
| `text` | The title's font |
| `height`, `pad`, `radius` | The height, the space left and right, and the corners |
| `raised` | A small shadow |

### `Toggle_Style`

From `toggle_style(theme)`.

| Field | Meaning |
| --- | --- |
| `off`, `off_hover` | The track when off |
| `on`, `on_hover`, `on_down` | The track when on |
| `thumb_off`, `thumb_on` | The thumb |
| `width`, `height`, `radius` | The track's size and corners |
| `thumb_inset`, `thumb_radius` | The space around the thumb, and its corners |
| `thumb_stretch` | How much wider the thumb gets while pressed |
| `raised` | A small shadow under the thumb |
| `draw` | Draws the toggle in place of all this |

With `draw`, a toggle can have any shape. `look.on`, `look.hover` and `look.down` go from 0 to 1, already animated:

```odin
check_draw :: proc(c: ^ui.Context, b: ^ui.Box, l: ^draw.List, look: ui.Toggle_Look) {
	draw.rect(l, b.rect, look.style.off, 4 * c.scale)
	draw.rect(l, draw.rect_inset(b.rect, ui.px(c, 4)), ui.color_alpha(look.style.on, look.on), 2 * c.scale)
}
```

`tools/gallery` shows these on its Basic page.
