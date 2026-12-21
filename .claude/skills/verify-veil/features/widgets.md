# Widgets

An app puts buttons, menus, lists, text fields and dialogs on a page, and they answer to mouse, keyboard and clipboard.

## Sub-features

- `input`: clicks, keys, focus, Tab, the wheel, copy and paste.
- `overlays`: menus and dialogs open, trap the keyboard and close.
- `looks`: every page draws in both themes at 100, 150 and 200 percent.
- `rest`: nothing is drawn while nothing changes.

## How to get to it (user POV)

- Any page of the gallery, or any screen of Kura or voz.

## Driving it with veil.py

Preconditions: Windows, and `doctor` passes.

- **All of it.** `python .claude/skills/verify-veil/veil.py prove widgets`. It plays `core` and `host` from `tests/gallery` and tours every page.
- **One interaction.** `python .claude/skills/verify-veil/veil.py script FILE.kscript`.

## Gotchas

- A new page is toured without any work, but touring only proves that it draws. Behaviour needs a script or a test.
- A script must end with nothing moving. End with `focus off` when a caret blinks.
- The clipboard is a fake one. Two boxes with the same id fail the run.
