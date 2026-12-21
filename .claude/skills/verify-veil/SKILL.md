---
name: verify-veil
description: Show that a veil UI change draws and behaves correctly, and take before and after pictures of the widget gallery. Use after changing src/draw, src/text, src/ui, src/uitest or tools/gallery.
---

# Verify veil

Windows, Git Bash, from the repo root. Pictures are never a test and never committed.

```sh
mkdir -p build
F="-collection:shared=shared -collection:veil=src -custom-attribute:shader_shared"
(for p in draw input platform text ui uitest; do odin test src/$p $F -out:build/t_$p.exe || exit; done) &&
odin build tools/gallery $F -o:speed -out:build/gallery.exe &&
./build/gallery.exe --check
```

`--check` opens no window. It plays the scripts, draws every widget page in both themes at three scales, and fails on a blank page, validation errors, slow frames or drawing while idle. It does not judge how a page looks. It needs the Vulkan validation layers; set `VK_ADD_LAYER_PATH` to their folder if they aren't installed with the Vulkan SDK.

After a change to `src/draw` or `src/text`, also run the four offscreen probes. Run them alone: `probe_draw` fails on a slow frame, and a busy PC causes that too. Don't run `probe_present` or `probe_window`; they open windows.

```sh
F="-collection:shared=shared -collection:veil=src -custom-attribute:shader_shared"
(for p in draw text glyphs ui; do odin build tools/probe_$p $F -o:speed -out:build/probe_$p.exe && ./build/probe_$p.exe || exit; done)
```

## Pictures, before and after

1. Before editing (or with the change stashed), build the gallery as above, then:
   `rm -rf build/gallery/* build/before build/changed && ./build/gallery.exe --check && mv build/gallery build/before`
2. With the change, build the gallery again, then:
   `rm -rf build/gallery/* build/changed && ./build/gallery.exe --check && python .claude/skills/verify-veil/before_after.py build/before build/gallery build/changed`

`--check` never deletes old pictures, so both steps clear them first. Keep the `/*`: without it, Git Bash deletes `gallery.exe` when the folder is missing.

After any visual change, take both sets, read every picture in `build/changed`, and tell the user which screens you looked at and what you saw. No test judges looks, so this is the only check. The script needs Pillow (`pip install pillow`).

`gallery` with no arguments opens a real window. Don't run it unless the user asks.

## In a pull request

The agent that opens the pull request adds the pictures itself. Attach the side-by-side files from `build/changed`, only the ones that show the change:

`gh pr create --title "..." --body-file body.md --attach 'build/changed/NAME.png#Before and after: settings page'`

For an open pull request use `gh pr comment NUMBER --attach ...`. GitHub hosts the files, so nothing is committed. Up to 50 per command. If nothing visible changed, write `No visible change: <reason>` instead. Only push or open a pull request when the user asked for it.
