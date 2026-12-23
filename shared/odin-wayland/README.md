# odin-wayland

The scanner that writes our Wayland client bindings, from [yasinkaraaslan/odin-wayland](https://github.com/yasinkaraaslan/odin-wayland) `bf6d4498480cd2f1a9f18cee59e76c432c43550c` (MIT, see `LICENSE`).

- `scanner/` is upstream's with these fixes:
  - Protocols outside xdg-shell, such as layer-shell, can refer to `xdg_popup`.
  - `wl_array` arguments are pointers, as in C.
  - Requests with an untyped `new_id`, such as `registry_bind`, pass the trailing `nil` that C passes.
  - Declarations that didn't match `wayland-client-core.h`: `display_dispatch_queue`, `display_dispatch_queue_pending`, `display_get_protocol_error`, `proxy_set_tag`, `proxy_get_tag` and `proxy_get_class`.
- `util.odin` is upstream's with two fixes: `argument` has C's members, and `dispatcher_func_t` returns an `i32`.

`just wayland` generates the bindings from the system's protocol files. They aren't committed. To add a protocol, add a line to that recipe.

`protocols/` holds the XML of what the system doesn't ship, each with its licence inside:

- `wlr-layer-shell-unstable-v1.xml`, unchanged from [wlr-protocols](https://gitlab.freedesktop.org/wlroots/wlr-protocols) `2b8d4332`.
