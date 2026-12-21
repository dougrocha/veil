# ui: writing a widget

`src/ui` is an immediate-mode box tree. A view runs on every drawn frame, input is matched against the boxes of the previous build, and layout and drawing happen in `end`.

## Units

What you give the framework is in DIP: sizes, padding, gaps, radii, text styles, theme metrics. What it gives you back is in physical pixels: `Box.rect`, `Signal.mouse`, `drag_delta`, `rect_of`, scroll offsets and everything inside a draw callback. `px` and `to_dip` convert. Use `hairline(c)` for a one pixel line.

## A widget

```odin
b := row(c, id(c, "copy"), {flags = {.Clickable, .Focusable}, height = dip(28), pad = pad_xy(12, 0)})
s := signal(c, b)
b.ring = .Outside
b.paint.fill = color_mix(rest, hover, s.hot_t)
box_describe(b, .Button, "Copy")
```

- `row`, `column`, `within`, `float` pop at the end of the scope. For a begin/end pair across procs use `stack_box` + `push` and `pop`, `float_begin`/`float_end`, `overlay_begin`/`overlay_end`.
- `id(c, key, index)` is seeded by the enclosing box. `id_root(key)` is not, and works as a package-level value, so an app can name a box it wants to focus or anchor to.
- A box without an id has no state: no signals, no scrolling, no animation. `Frame_Out.duplicate_ids` must stay 0.
- Strings passed to `box_text` and `box_describe` are copied for the frame. `frame_new` allocates for `draw_data`.
- `b.draw` runs after the background and before the children, `b.draw_over` after them. Draw text with `draw_text`, not `draw.text`, so popups can scale in.
- Glyphs of the icon font are drawn in gray, moved and resized by under a pixel so that their strokes fall on whole pixels, and without the extra contrast that letters get.

## Input

- `signal` has edges (`pressed`, `released`, `clicked`, `drag_started`) and levels (`down`, `hovered`, `dragging`). `hovered` includes hovered children, `hot` does not. A click goes to the innermost `Clickable` box only.
- A press focuses the nearest `Focusable` ancestor. `Keep_Focus` stops that. `No_Tab` keeps a box out of the tab order.
- Enter and Space click a focused `Clickable` box. `Text_Input` turns that off and keeps plain keys away from `shortcut`. `Raw_Keys` turns off everything, Tab included, for a key recorder.
- `box_key(c, b, combo)` takes a key when focus is inside `b`. `shortcut(c, combo)` takes one that no widget used, and only in the layer that has the keyboard. Handle widgets first, shortcuts last.
- `inputs` and `input_next` walk the raw key, text and IME events of one focused box in order. Set `used`.
- A focused text field calls `text_input(c, b, caret)` with the caret relative to its box each build; that sets `Frame_Out.ime_rect`. `caret_reset` and `caret_visible` blink without animating. `c.clipboard` reads and writes text.
- `context_at` is set by a right click, the Menu key or Shift+F10 on the nearest `Context_Menu` box.
- `focus_lost` stays false while an overlay opened from the box has the keyboard, so a rename field survives its own context menu.

## Scrolling

`Scroll_X` and `Scroll_Y` make a scroll region; `scroll_state`, `scroll_offset`, `scroll_to`, `scroll_by` and `scroll_reveal` work on its id. One region keeps the wheel for 0.2 s, then the innermost one with room gets it. A box with `Wheel` takes the wheel itself. Floating children scroll with the content, so put a `scrollbar` beside the region, not in it; `outside` moves it past the edge, into the padding of a popup. For long lists use a `spacer` above and below the visible rows.

## Overlays

`overlay_open(c, id)` and `overlay_close(c, id)` hold the open state; both do nothing when already so. `overlay_begin` returns nil when closed. An open overlay takes the mouse and keyboard, traps Tab, focuses its root or first tab stop, and gives focus back on close. `dismiss` picks Escape, outside clicks and window blur; `overlay_dismissed` says which one just happened. Closing fades by itself from the last drawn frame, so do not build closed content. When overlays with a `scrim` stack, only the top one draws it, so what lies below is dimmed once. `float` is a layer without any of that, for tooltips and notices.

## Time

`anim` animates one value per id and channel, `timeline_start` and `timeline` play a one-shot, and `track_*` is the raw form. Everything ends exactly on time, follows `Theme.motion` and snaps when animations are off. `wake(c, at)` asks for a frame later without animating. `keep_animating(c)` is for motion that never ends, such as a spinner: it sets `ambient`, not `animating`, so a script can still wait for the rest of the screen to settle.

## The host

After `end`: if `rebuild` is set, run the view once more with no events and the same `now` before drawing. Draw again next frame while `animating` or `ambient`, and at `wake_at` otherwise. Call `press_cancel` after a system drag that started from `drag_begin`. `caption` lists the title-bar regions in hit order, last match wins.

## Checks

`src/ui/rig_test.odin` drives a view with synthetic events, a fake text measure and a fixed clock; widget tests can reuse it. `tools/probe_ui` drives a sample screen offscreen in both themes and checks its state. `tools/gallery` shows every page and runs the scripts in `tests/gallery`; see its README.
