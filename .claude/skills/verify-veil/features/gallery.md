# Gallery

The gallery lists every page, and switches theme and scale, so that people can look at the widgets.

## Sub-features

- `pages`: pick one from the list.
- `theme` and `scale`: switch them, or follow Windows.

## How to get to it (user POV)

- `build/gallery.exe`, built from `tools/gallery`.

## Driving it with veil.py

Preconditions: Windows, and `doctor` passes.

- **All of it.** `python .claude/skills/verify-veil/veil.py prove gallery`.

## Gotchas

- Its list changes with every new page, so no picture is taken with it on.
