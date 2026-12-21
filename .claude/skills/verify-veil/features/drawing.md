# Drawing

`src/draw` turns rectangles, borders, shadows, pictures and clipping into pixels on the GPU.

## Sub-features

- `shapes`: corners, borders, shadows and lines on whole pixels.
- `pictures`: uploads, scaling and tinting.
- `speed`: a frame stays within its time.
- `clean`: Vulkan reports no misuse.

## How to get to it (user POV)

- Everything an app shows.

## Driving it with veil.py

Preconditions: Windows, and `doctor` passes.

- **All of it.** `python .claude/skills/verify-veil/veil.py prove drawing`.
- **After changing `shaders/draw2d.slang` or the types it shares.** On Linux, `just shaders` bakes it and `just shaders-check` proves the committed file is current. Windows uses the committed `src/draw/draw2d.spv`, so an unbaked change has no effect there.

## Gotchas

- `probe_draw` fails on one slow frame. Run it with nothing else going on.
