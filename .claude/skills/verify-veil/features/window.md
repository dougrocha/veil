# Window

`src/platform` gives an app a Windows window with its own title bar, which still moves, resizes and snaps like any other.

## Sub-features

- `caption`: the buttons, the drag area and the borders.
- `resize`: the page is drawn again at each size.
- `idle`: the app sleeps while nothing happens.
- `present`: what is drawn reaches the window.

## How to get to it (user POV)

- The title bar and the edges of the gallery, Kura or voz.

## Driving it with veil.py

Preconditions: Windows, and `doctor` passes.

- **All of it.** `python .claude/skills/verify-veil/veil.py prove window`. It uses a real window, kept off-screen and in the background.

## Gotchas

- Not driven: snapping, coming to the front, several monitors and sleep. They need a window on the user's screen: ask first, then `probe_window`.
