# kb_text_shape 2.34a

- `kb_text_shape.h`, `LICENSE` (zlib): <https://github.com/JimmyLefevre/kb> at `bb4b226e3343f13e3043f3291193f180d54c5c76`, with `veil.patch` applied.
- `*.odin`, `LICENSE-bindings`: Odin's `vendor:kb_text_shape` (`d6257182a`), changed only to link the library `just kb` builds.

`veil.patch` keeps a Korean syllable precomposed when the font has its glyph, as HarfBuzz does (upstream always splits it into jamo), stops a tone mark from dropping its syllable, and lets a face in a `.ttc` use tables shared from before its directory (without it most faces of `Inter.ttc` shape every letter as missing). It also reuses any freed scratch block that fits, since upstream tries only the last one and some mixed-script text then keeps memory every time it is shaped.

To update: copy the new header here, `git apply` the patch from this folder, and run `just kb`.
