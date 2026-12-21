# Text

Apps draw text with Windows' own fonts: measured, wrapped, cut with an ellipsis, and sharp at every scale.

## Sub-features

- `shaping`: letters, accents, emoji and fallback fonts.
- `layout`: wrapping, alignment and cutting.
- `glyphs`: letters are drawn once and kept, and drawn again after the cache fills up.

## How to get to it (user POV)

- The Text page of the gallery, and every label.

## Driving it with veil.py

Preconditions: Windows, and `doctor` passes.

- **All of it.** `python .claude/skills/verify-veil/veil.py prove text`.
- **Text fields.** They are widgets: `python .claude/skills/verify-veil/veil.py prove widgets`.

## Gotchas

- Fonts differ between Windows versions, so a check on exact widths can fail on another PC without a bug.
- ClearType shows only on a real screen. The checks draw gray letters.
