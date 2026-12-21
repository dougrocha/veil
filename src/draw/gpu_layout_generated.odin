// Generated from the @(shader_shared) declarations in src/draw by tools/gpu_types_gen.
// Do not edit. Holds each struct to the scalar layout Slang compiles with (see src/shaderc).
package draw

#assert(offset_of(Prim, rect) == 0)
#assert(offset_of(Prim, clip) == 16)
#assert(offset_of(Prim, uv) == 32)
#assert(offset_of(Prim, radii) == 48)
#assert(offset_of(Prim, fill) == 64)
#assert(offset_of(Prim, fill2) == 68)
#assert(offset_of(Prim, stroke) == 72)
#assert(offset_of(Prim, stroke2) == 76)
#assert(offset_of(Prim, stroke_width) == 80)
#assert(offset_of(Prim, blur) == 84)
#assert(offset_of(Prim, texture) == 88)
#assert(offset_of(Prim, kind) == 92)
#assert(offset_of(Prim, gradient) == 96)
#assert(offset_of(Prim, clip_radius) == 104)
#assert(offset_of(Prim, flags) == 108)
#assert(size_of(Prim) == 112)

#assert(offset_of(DrawPushConstants, prims) == 0)
#assert(offset_of(DrawPushConstants, viewport) == 8)
#assert(offset_of(DrawPushConstants, gamma_ratios) == 16)
#assert(offset_of(DrawPushConstants, enhanced_contrast) == 32)
#assert(offset_of(DrawPushConstants, grayscale_contrast) == 36)
#assert(offset_of(DrawPushConstants, cleartype_level) == 40)
#assert(offset_of(DrawPushConstants, bgr) == 44)
#assert(size_of(DrawPushConstants) == 48)
