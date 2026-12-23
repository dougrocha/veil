# Gallery

Shows every page that `page_add` registers, in a real window or through scenarios.

Windows only. Build from the repository root:

```sh
odin build tools/gallery -collection:shared=shared -collection:veil=src -custom-attribute:shader_shared -o:speed -out:build/gallery.exe
```

- `gallery` opens the window: pages on the left, theme and scale below them.
- `gallery --check [--windowed] [NAME..]` runs everything in parallel: each scenario in `scenarios.odin`, and for each page a tour called `page-<name>` that shoots it in both themes at 100, 150 and 200 percent. A new page needs no scenario for that. Shots are for looking at, such as before and after a change; nothing compares them. Output goes to `build/gallery/<run>/`.
- `gallery --harness SCENARIO` runs one scenario and `gallery --tour PAGE` one tour. `--windowed` plays it through a background window off-screen and reads the pixels back from the swapchain.
- `gallery --probe` sends window messages to a background window and checks the title bar, resizing and idling.

Every mode but the first needs the Khronos validation layer: set `VK_ADD_LAYER_PATH` to its folder.

## Pages

`page_add(name, build)` in an `@(init)` proc adds a page. A page that needs textures also calls `page_prepare(proc(r: ^draw.Renderer))`, which runs once before the first frame.

## Scenarios

A scenario is an Odin proc in `scenarios.odin`, listed in `SCENARIOS` in `check.odin`. It starts in the light theme, at scale 1 and 1100 by 740, with only the page on screen. The actions are in `src/uitest/player.odin`. The gallery adds:

- `show_page` shows one page. Start with it.
- `show_shell` adds or removes the title bar and the page list. Take no shots with it on: they would change with every new page.
- `set_clipboard` fills the harness's clipboard, `expect_clipboard` checks it. The real one is never touched.

Roles are the names in `ui.Role` in lower case, such as `text_field`.

A scenario must end with nothing moving, because every run then idles for 10 seconds and allows no frame. End with `uitest.focus(p, false)` when a caret blinks, and with `show_page(p, "Core")` when the page has a spinner.

The frame-time gate skips the frames that first draw a page or a new scale, because they fill the glyph cache.

## Files to copy into an app

- `host.odin`: the frame and the loop. `host_due` says when to draw next.
- `window.odin`: the window side. `window_frame_proc` and `window_frame_pressed` close an open menu when the user presses the drag area or a resize border, which Windows handles without telling the UI.
- `harness.odin`: the `uitest.Host` over that host.
