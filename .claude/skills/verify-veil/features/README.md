# veil feature map

veil's users are the apps built on it (Kura and voz) and the people using those apps. Each file covers one part they rely on, and how to prove it with `veil.py`.

## Rules for every feature

- `prove` holds the expected results. When a feature changes on purpose, change its check in `veil.py` in the same commit, and see the check fail on the old behaviour or a deliberate break.
- A feature file names the ways a user gets there, the command, and the traps. Don't copy expected output into it.
- Report a way in that `prove` doesn't drive as not verified. Don't count it as covered by another one.
- A new feature gets a file here, a line below, and a check in `veil.py`.

## Features

- [Widgets](widgets.md): buttons, menus, lists, text fields, dialogs.
- [Text](text.md): fonts, wrapping, sharp letters.
- [Drawing](drawing.md): shapes, pictures, clipping, speed.
- [Window](window.md): title bar, dragging, resizing, idling.
- [Gallery](gallery.md): the app that shows every page.
- [3D renderer](renderer.md): Linux and macOS only.
