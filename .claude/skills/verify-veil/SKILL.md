---
name: verify-veil
description: Drive veil's real drawing, text, widgets and window code through the widget gallery and the probes, without opening a window on the user's screen, and keep proof. Use after changing src/draw, src/text, src/ui, src/input, src/platform, src/uitest, src/graphics/backend or tools/gallery, to reproduce a bug there, or to take before and after pictures for a pull request. The 3D renderer runs on Linux and macOS only.
---

# Verify veil

Run everything from the repo root through one script, `python .claude/skills/verify-veil/veil.py`.

```sh
python .claude/skills/verify-veil/veil.py doctor             # is this PC ready? changes nothing
python .claude/skills/verify-veil/veil.py prove widgets      # build, drive the feature, check it, keep evidence
python .claude/skills/verify-veil/veil.py prove all          # every feature this system can run
```

Pick the feature from [features/README.md](features/README.md). A change to `src/graphics/backend` can break all of them: prove `all`. `prove` exits 0 only when every check held, and prints the lines that failed.

`just check` runs the tests and decides whether a change is ready (AGENTS.md). `prove` drives more of the real code, and keeps pictures and output to show.

Some checks measure frame times. Run them with nothing else busy on the PC, and never two at once. A command that missed only the frame time limit is repeated up to twice, and the output says so. Pass that on to the user; if it still fails, treat it as real.

## Drive it by hand

For behaviour that no feature covers, write a script and play it:

```sh
python .claude/skills/verify-veil/veil.py script tests/gallery/core.kscript
```

A script starts with `page NAME` and then clicks, types, and checks what is on the page. `tools/gallery/README.md` lists the steps. Its pictures land in `build/gallery/<script>/`. A script worth keeping goes in `tests/gallery`; add its name to the feature's `gallery(...)` call in `veil.py`.

`gallery` with no arguments opens a window, and so do `probe_present` and `probe_window`. Don't run them unless the user asks.

## Calling Odin yourself on Windows

Except for `just check`, the `just` recipes are for Linux and macOS. On Windows use these flags:

```sh
F="-collection:shared=shared -collection:veil=src -custom-attribute:shader_shared"
odin test src/ui $F -out:build/t_ui.exe
odin build tools/gallery $F -o:speed -out:build/gallery.exe
```

The gallery and the probes need the Vulkan validation layer. The script finds it in `~/tools/vulkan-validation-layers` or the Vulkan SDK; otherwise set `VK_ADD_LAYER_PATH` to its folder.

## Evidence

`build/verify/<time>/<feature>/` keeps the checks, each command with its output, and the pictures. Nothing removes it, and nothing the script starts stays running.

## Pictures for a pull request

Pictures are never a test and never committed. Take them only when a pull request needs a before and after for a visible change; otherwise skip them.

1. Before editing, or with the change stashed: `python .claude/skills/verify-veil/veil.py pictures before`
2. With the change: `python .claude/skills/verify-veil/veil.py pictures after`. It lists what changed and writes each side by side into `build/shots/changed`.
3. Look at every picture in `changed`, and tell the user which screens you looked at and what you saw.
4. The agent that opens the pull request attaches the ones that show the change: `gh pr create ... --attach 'build/shots/changed/NAME.png#Before and after: settings page'`, or `gh pr comment NUMBER --attach ...` on an open one. If nothing visible changed, write `No visible change: <reason>` instead.

Push or open a pull request only when the user asked for it.

## Not covered

How a page looks, which no check judges, a real screen's refresh and ClearType, touch and pen, and the 3D renderer on Windows.
