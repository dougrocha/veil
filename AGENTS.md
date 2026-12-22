# AGENTS.md

## Before you call a change ready

- `just check` must print `ready`; quote that line. It checks uncommitted files too, so commit everything it checked. Never push with `--no-verify`.
- If it lists "Not checked here" and your change touches that part, the change is ready only after a computer that checks it says `ready`. Run `just check` there, or ask the user to. Only Linux checks the baked draw2d.spv.
- When behaviour changes, run the app (`just run`) or prove it with the verify-veil skill: `just check` never opens a window.
- Before a push, run `just review` for a second opinion from Codex. It decides nothing: fix what you agree with and tell the user the rest.
- If a check fails and then passes on the same files, tell the user which one.

## Traps

- Build and run through `just`, never bare `odin`: the justfile sets the collections and the Slang rpath. On Windows, use the commands in `.claude/skills/verify-veil`.
- Measure performance with the release build: `VEIL_SCENE=<name> VEIL_BENCH=600 VEIL_PRESENT_MODE=immediate just release`. `VEIL_BENCH_MOVE=1` moves the camera.
- New pure logic gets a check in `tools/frame_checks`. Game logic in package `main` gets an `@(test)` proc.
- `shared/` is vendored: don't edit it. Read the related note in `docs/` before you change a system.
- Run `just format` after you edit `.odin` files.

## Functional core, imperative shell

- Decisions live in pure procs. They take values, slices, read-only pointers and an `allocator`, and return a result. They never take `^Engine`, `^Recorder`, backend handles, SDL or `os`, and never read globals or the clock.
- The shell does the IO (GPU recording, uploads and readbacks, files, shader loads, SDL, time). It gathers inputs, calls the core, and applies the result. In the renderer, `frame_build` is the core; `Recorder` and `engine_render` are the shell.
- GPU readbacks are async: feed them into the next frame's core, and never wait on one inside it.
