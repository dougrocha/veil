package probe_draw

import "base:runtime"

import "core:fmt"
import "core:log"
import "core:math"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"

import vk "vendor:vulkan"

import "veil:draw"
import backend "veil:graphics/backend"
import "veil:text"
import "veil:uitest"

WATCHDOG_MS :: 600_000
WATCHDOG_MESSAGE :: "FAIL watchdog: the probe did not finish in time"
TARGET_FORMAT :: backend.Format.Bgra8_Unorm
SETTLE_FRAMES :: 8

CARD_W :: 560
CARD_H :: 432
SCALES := [?]f32{1, 1.5, 2}

STRESS_FRAMES :: 600
STRESS_TEXTURES :: 5000
STRESS_SIZE :: 512
STRESS_BIG_SIDE :: 2048
RENDER_LIMIT_MS :: 4.0

WINDOW :: draw.Color{0x18, 0x1B, 0x19, 0xFF}
PANE :: draw.Color{0x13, 0x1A, 0x16, 0xFF}
PANE_BORDER :: draw.Color{0x26, 0x2E, 0x29, 0xFF}
PILL :: draw.Color{0x31, 0x3C, 0x36, 0xFF}
HOVER :: draw.Color{0x32, 0x32, 0x32, 0xFF}
POPUP :: draw.Color{0x1F, 0x23, 0x21, 0xFF}
INK :: draw.Color{0xE8, 0xEA, 0xE9, 0xFF}
MUTED :: draw.Color{0xE8, 0xEA, 0xE9, 0x8C}
ACCENT :: draw.Color{0x00, 0x78, 0xD4, 0xFF}
LAYER_TOP :: draw.Color{0xEF, 0x44, 0x44, 0xFF}
LAYER_BOTTOM :: draw.Color{0x3B, 0x82, 0xF6, 0xFF}
SHEET_RED :: [4]u8{230, 30, 30, 255}
SHEET_GREEN :: [4]u8{30, 200, 60, 255}

Validation :: struct {
	console:          log.Logger,
	errors:           int,
	warnings:         int,
	general_warnings: int,
	first_error:      string,
}

Marks :: struct {
	layer_overlap: [2]i32,
	opacity:       [2]i32,
	sheet_edge:    [4]i32,
	clip_corner:   [2]i32,
	clip_inside:   [2]i32,
	shadow_near:   [2]i32,
	shadow_far:    [2]i32,
	lcd_line:      [4]i32,
}

Probe :: struct {
	ctx:      backend.Context,
	renderer: draw.Renderer,
	sys:      text.System,
	checker:  draw.Texture,
	sheet:    draw.Texture,
	list:     draw.List,
	gamma:    text.Gamma,
	out_dir:  string,
	failures: int,
}

Image :: struct {
	pixels:        []u8,
	width, height: i32,
}

released_writes: int

validation_log :: proc(
	data: rawptr,
	level: log.Level,
	text: string,
	options: log.Options,
	location := #caller_location,
) {
	v := (^Validation)(data)
	if strings.has_prefix(text, "vulkan[") {
		types := text[:strings.index_byte(text, ']') + 1]
		is_validation := strings.contains(types, "VALIDATION")
		switch {
		case level >= .Error && is_validation:
			v.errors += 1
			if v.first_error == "" do v.first_error = strings.clone(text)
		case level >= .Warning && is_validation:
			v.warnings += 1
		case level >= .Warning:
			v.general_warnings += 1
		}
	}
	if level >= v.console.lowest_level do v.console.procedure(v.console.data, level, text, options, location)
}

expect :: proc(p: ^Probe, ok: bool, format: string, args: ..any) {
	if !ok do p.failures += 1
	fmt.printfln("%s %s", "PASS" if ok else "FAIL", fmt.tprintf(format, ..args))
}

release_pixels :: proc(data: []u8) {
	released_writes += 1
	delete(data)
}

main :: proc() {
	host_init()

	p: Probe
	p.out_dir = "build/probe_draw"
	run_stress := true
	for arg in os.args[1:] {
		switch {
		case arg == "-no-stress":
			run_stress = false
		case strings.has_prefix(arg, "-out:"):
			p.out_dir = arg[len("-out:"):]
		case:
			fmt.eprintfln("unknown argument %s; usage: probe_draw [-no-stress] [-out:<dir>]", arg)
			os.exit(2)
		}
	}

	validation := Validation {
		console = log.create_console_logger(.Warning),
	}
	context.logger = log.Logger {
		procedure    = validation_log,
		data         = &validation,
		lowest_level = .Debug,
	}

	code := run(&p, run_stress)
	if code != 0 do os.exit(code)

	fmt.printfln(
		"INFO validation messages: %d errors, %d warnings, %d loader or general warnings",
		validation.errors,
		validation.warnings,
		validation.general_warnings,
	)
	if validation.first_error != "" do fmt.printfln("INFO first validation error: %s", validation.first_error)
	expect(&p, validation.errors == 0 && validation.warnings == 0, "validation clean")
	if p.failures > 0 {
		fmt.printfln("FAIL %d checks failed", p.failures)
		os.exit(1)
	}
	fmt.println("PASS all checks")
}

run :: proc(p: ^Probe, run_stress: bool) -> int {
	_ = os.make_directory_all(p.out_dir)

	if !session_open(p, .Grayscale) do return 2
	list_checks(p)
	for scale in SCALES {
		image := card_render(p, scale, fmt.tprintf("card-%d", int(scale * 100)))
		delete(image.pixels)
	}
	hash_checks(p)
	keep_checks(p)
	if run_stress do stress(p)
	session_close(p)

	if !session_open(p, .Lcd) do return 2
	expect(p, p.renderer.dual, "the renderer uses the dual-source pipeline for ClearType")
	dual := card_render(p, 1, "card-100-cleartype")
	p.renderer.dual = false
	single := card_render(p, 1, "card-100-fallback")
	p.renderer.dual = true
	lcd_checks(p, dual, single)
	delete(dual.pixels)
	delete(single.pixels)
	session_close(p)

	if !full_checks(p) do return 2
	return 0
}

gpu_open :: proc(ctx: ^backend.Context) -> bool {
	loader := vulkan_loader() or_return
	backend.instance_init(ctx, {app_name = "probe_draw", api_version = vk.API_VERSION_1_3, loader = loader}) or_return
	if ctx.debug_messenger == 0 {
		fmt.println("FAIL VK_LAYER_KHRONOS_validation is not active; set VK_ADD_LAYER_PATH to its folder")
		return false
	}
	return backend.device_init(ctx, {profile = .UI, prefer = .Low_Power})
}

session_open :: proc(p: ^Probe, mode: text.Raster_Mode) -> bool {
	ctx := &p.ctx
	gpu_open(ctx) or_return
	props: vk.PhysicalDeviceProperties
	vk.GetPhysicalDeviceProperties(ctx.physical_device, &props)
	fmt.printfln(
		"INFO %v text session on %s, dual source blend %v, VK_LAYER_KHRONOS_validation active",
		mode,
		cstring(raw_data(props.deviceName[:])),
		backend.limits(ctx).dual_source_blend,
	)
	engine: ^text.System
	engine, p.gamma = text_open(&p.sys, mode) or_return
	draw.renderer_init(&p.renderer, {ctx = ctx, text = engine, target_format = TARGET_FORMAT}) or_return
	card_textures(p)
	return true
}

session_close :: proc(p: ^Probe) {
	draw.texture_destroy(&p.renderer, p.checker)
	draw.texture_destroy(&p.renderer, p.sheet)
	draw.list_destroy(&p.list)
	draw.renderer_destroy(&p.renderer)
	text.system_destroy(&p.sys)
	backend.context_destroy(&p.ctx)
	p.ctx = {}
}

list_checks :: proc(p: ^Probe) {
	l: draw.List
	defer draw.list_destroy(&l)
	red := draw.Color{255, 0, 0, 255}

	draw.list_reset(&l, {0, 0, 100, 100})
	draw.rect(&l, {10, 10, 20, 20}, red)
	first := draw.list_hash(&l)
	draw.list_reset(&l, {0, 0, 100, 100})
	draw.rect(&l, {10, 10, 20, 20}, red)
	again := draw.list_hash(&l)
	draw.rect(&l, {40, 10, 20, 20}, red)
	more := draw.list_hash(&l)
	draw.list_reset(&l, {0, 0, 100, 100})
	draw.rect(&l, {10, 10, 20, 20}, {255, 0, 1, 255})
	changed := draw.list_hash(&l)
	expect(
		p,
		first == again && first != more && first != changed,
		"list_hash: same prims hash equal, an added prim or a one-bit color change differ",
	)

	draw.list_reset(&l, {0, 0, 100, 100})
	draw.push_clip(&l, {50, 50, 100, 100})
	draw.rect(&l, {0, 0, 10, 10}, red)
	draw.rect(&l, {40, 40, 20, 20}, red)
	clipped := l.prims[.Base][0].clip if len(l.prims[.Base]) == 1 else {}
	draw.pop_clip(&l)
	expect(
		p,
		len(l.prims[.Base]) == 1 && clipped == {50, 50, 100, 100},
		"clips intersect with the bounds and cull prims outside them (%d kept, clip %v)",
		len(l.prims[.Base]),
		clipped,
	)

	draw.list_reset(&l, {0, 0, 100, 100})
	draw.push_clip(&l, {0, 0, 60, 60}, 8)
	draw.push_clip(&l, {-10, -10, 30, 30})
	corner := l.clip.radius
	draw.push_clip(&l, {5, 5, 10, 10})
	inner := l.clip.radius
	draw.pop_clip(&l)
	draw.pop_clip(&l)
	draw.pop_clip(&l)
	expect(
		p,
		corner == 8 && inner == 0 && l.clip.radius == 0,
		"a clip sharing the rounded clip's corner keeps its radius (%.0f), an inner one does not (%.0f)",
		corner,
		inner,
	)

	draw.list_reset(&l, {0, 0, 100, 100})
	draw.push_opacity(&l, 0.5)
	draw.rect(&l, {0, 0, 10, 10}, red)
	draw.push_opacity(&l, 0.5)
	draw.rect(&l, {0, 0, 10, 10}, red)
	draw.pop_opacity(&l)
	draw.pop_opacity(&l)
	draw.rect(&l, {0, 0, 10, 10}, red)
	alphas := [3]u8{l.prims[.Base][0].fill[3], l.prims[.Base][1].fill[3], l.prims[.Base][2].fill[3]}
	expect(p, alphas == {128, 64, 255}, "opacity groups multiply and restore: alphas %v", alphas)

	draw.list_reset(&l, {0, 0, 100, 100})
	draw.push_layer(&l, .Popup)
	draw.rect(&l, {0, 0, 10, 10}, red)
	draw.pop_layer(&l)
	draw.rect(&l, {0, 0, 10, 10}, red)
	draw.shadow(&l, {-30, 0, 20, 20}, {}, 20, {}, red)
	draw.shadow(&l, {-60, 0, 20, 20}, {}, 20, {}, red)
	expect(
		p,
		len(l.prims[.Popup]) == 1 && len(l.prims[.Base]) == 2 && draw.list_count(&l) == 3,
		"layers collect separately; a shadow is kept while its blur reaches the clip and culled beyond",
	)

	draw.list_reset(&l, {0, 0, 100, 100})
	draw.box(&l, {0, 10, 40, 30}, {fill = red, fill2 = draw.Color{0, 0, 255, 255}})
	draw.box(&l, {0, 10, 40, 30}, {fill = red, fill2 = draw.Color{0, 0, 255, 255}, gradient = {horizontal = true}})
	draw.box(&l, {0, 10, 40, 30}, {fill = red, stroke = red, stroke_width = 1})
	b := l.prims[.Base][:]
	expect(
		p,
		b[0].gradient == {0, 30} &&
		b[1].gradient == {0, 40} &&
		b[1].flags == draw.PRIM_FLAG_HORIZONTAL &&
		b[2].fill2 == red &&
		b[2].stroke2 == red,
		"box gradients default to the whole rect and flat styles repeat their color",
	)
}

checker_pixels :: proc(side: u32) -> []u8 {
	pixels := make([]u8, side * side * 4)
	for y in 0 ..< side {
		for x in 0 ..< side {
			i := (y * side + x) * 4
			light := ((x / 8) + (y / 8)) % 2 == 0
			pixels[i + 0] = u8(60 + x * 190 / side)
			pixels[i + 1] = 200 if light else 70
			pixels[i + 2] = u8(60 + y * 190 / side)
			pixels[i + 3] = 255
		}
	}
	return pixels
}

downsample :: proc(src: []u8, side: u32) -> []u8 {
	half := max(side / 2, 1)
	out := make([]u8, half * half * 4)
	for y in 0 ..< half {
		for x in 0 ..< half {
			for c in 0 ..< u32(4) {
				sum := 0
				for dy in 0 ..< u32(2) {
					for dx in 0 ..< u32(2) {
						sx, sy := min(x * 2 + dx, side - 1), min(y * 2 + dy, side - 1)
						sum += int(src[(sy * side + sx) * 4 + c])
					}
				}
				out[(y * half + x) * 4 + c] = u8((sum + 2) / 4)
			}
		}
	}
	return out
}

card_textures :: proc(p: ^Probe) {
	r := &p.renderer
	ok: bool
	side :: u32(32)
	mips := draw.mip_count(side, side)
	p.checker, ok = draw.texture_create(r, {side, side, mips})
	expect(p, ok, "checker texture created with %d mips", mips)
	level := checker_pixels(side)
	w := side
	for mip in 0 ..< mips {
		draw.texture_write(r, p.checker, {data = level, width = w, height = w, mip = mip, release = release_pixels})
		if mip + 1 < mips do level = downsample(level, w)
		w = max(w / 2, 1)
	}

	p.sheet, ok = draw.texture_create(r, {32, 16, 1})
	expect(p, ok, "sprite sheet texture created")
	sheet := make([]u8, 32 * 16 * 4)
	for y in 0 ..< 16 {
		for x in 0 ..< 32 {
			color := SHEET_RED if x < 16 else SHEET_GREEN
			copy(sheet[(y * 32 + x) * 4:][:4], color[:])
		}
	}
	draw.texture_write(r, p.sheet, {data = sheet, width = 32, height = 16, release = release_pixels})
}

Card :: struct {
	p:     ^Probe,
	l:     ^draw.List,
	s:     f32,
	marks: Marks,
}

at :: proc(c: ^Card, x, y: f32) -> [2]i32 {
	return {i32(x * c.s), i32(y * c.s)}
}

box_of :: proc(c: ^Card, x, y, w, h: f32) -> draw.Rect {
	return draw.rect_snap({x * c.s, y * c.s, w * c.s, h * c.s})
}

radius :: proc(c: ^Card, r: f32) -> draw.Radii {
	v := r * c.s
	return {v, v, v, v}
}

hairline :: proc(c: ^Card) -> f32 {
	return max(1, math.floor(c.s))
}

label :: proc(
	c: ^Card,
	str: string,
	x, y, size: f32,
	color: draw.Color,
	weight: u16 = 400,
	family: text.Family = .UI,
) -> ^text.Layout {
	params := text.Params {
		style = {family = family, weight = weight, size_dip = size},
		scale = c.s,
	}
	layout := text.layout(&c.p.sys, str, params)
	draw.text(c.l, &c.p.sys, layout, {math.round(x * c.s), math.round(y * c.s)}, []draw.Color{color})
	return layout
}

card_build :: proc(p: ^Probe, scale: f32) -> Marks {
	l := &p.list
	c := Card {
		p = p,
		l = l,
		s = scale,
	}
	draw.list_reset(l, {0, 0, CARD_W * scale, CARD_H * scale})
	line := hairline(&c)
	soft := draw.Color{0xFF, 0xFF, 0xFF, 0x1A}
	r6, r10 := radius(&c, 6), radius(&c, 10)
	draw.box(
		l,
		box_of(&c, 6, 6, CARD_W - 12, CARD_H - 12),
		{fill = PANE, stroke = PANE_BORDER, stroke_width = line, radii = r6},
	)

	label(&c, "Shapes, borders, gradients", 18, 12, 10, MUTED)
	draw.rect(l, box_of(&c, 18, 30, 40, 28), {0x3A, 0x4A, 0x40, 0xFF})
	draw.rect(l, box_of(&c, 66, 30, 40, 28), ACCENT, radius(&c, 6))
	draw.rect(l, box_of(&c, 114, 30, 40, 28), {0x8B, 0x5C, 0xF6, 0xFF}, {0, 14 * scale, 0, 14 * scale})
	draw.box(
		l,
		box_of(&c, 162, 30, 56, 28),
		{fill = PANE, stroke = {0x3A, 0x45, 0x40, 0xFF}, stroke_width = line, radii = r6},
	)
	draw.box(
		l,
		box_of(&c, 226, 30, 56, 28),
		{
			fill = {0x3B, 0x82, 0xF6, 0xFF},
			fill2 = draw.Color{0x1D, 0x4E, 0xD8, 0xFF},
			stroke = {0xFF, 0xFF, 0xFF, 0x33},
			stroke2 = draw.Color{0xFF, 0xFF, 0xFF, 0x0D},
			stroke_width = line,
			radii = radius(&c, 6),
		},
	)
	draw.box(
		l,
		box_of(&c, 290, 30, 72, 28),
		{
			fill = {0xF9, 0x73, 0x16, 0xFF},
			fill2 = draw.Color{0xF9, 0x73, 0x16, 0x00},
			radii = radius(&c, 4),
			gradient = {horizontal = true},
		},
	)
	draw.rect(l, box_of(&c, 370, 32, 76, 24), PILL, radius(&c, 12))
	draw.rect(l, box_of(&c, 378, 36, 16, 16), ACCENT, radius(&c, 4))
	label(&c, "Library", 400, 36, 12, INK)
	draw.rect(l, box_of(&c, 462, 32, 56, 24), HOVER, radius(&c, 6))
	draw.box(l, box_of(&c, 459, 29, 62, 30), {stroke = ACCENT, stroke_width = 2 * line, radii = radius(&c, 9)})
	draw.rect(l, box_of(&c, 18, 66, 520, 1), {0xFF, 0xFF, 0xFF, 0x14})

	label(&c, "Popups and soft shadows", 18, 72, 10, MUTED)
	card := box_of(&c, 18, 90, 200, 96)
	draw.shadow(l, card, radius(&c, 10), 24 * scale, {0, 8 * scale}, {0, 0, 0, 0x80})
	draw.box(l, card, {fill = POPUP, stroke = soft, stroke_width = line, radii = r10})
	draw.box(
		l,
		box_of(&c, 26, 98, 184, 26),
		{fill = {0xFF, 0xFF, 0xFF, 0x0D}, stroke = {0xFF, 0xFF, 0xFF, 0x14}, stroke_width = line, radii = r6},
	)
	label(&c, "\uE721", 33, 104, 12, MUTED, family = .Icon)
	label(&c, "Filter or create...", 52, 103, 12, MUTED)
	draw.rect(l, box_of(&c, 26, 128, 184, 26), ACCENT, radius(&c, 6))
	label(&c, "\uE73E", 33, 135, 12, {255, 255, 255, 255}, family = .Icon)
	label(&c, "Screenshot 2026-12", 52, 133, 12, {255, 255, 255, 255})
	label(&c, "Ctrl+C", 170, 134, 10, {255, 255, 255, 0xB3})
	label(&c, "cat-loaf.gif", 52, 160, 12, INK)
	label(&c, "Enter", 176, 161, 10, MUTED)
	c.marks.shadow_near = at(&c, 118, 192)
	c.marks.shadow_far = at(&c, 540, 220)

	button := box_of(&c, 240, 98, 64, 28)
	draw.shadow(l, button, radius(&c, 6), 4 * scale, {0, 2 * scale}, {0, 0, 0, 0x66})
	draw.box(l, button, {fill = {0x2B, 0x30, 0x2D, 0xFF}, stroke = soft, stroke_width = line, radii = r6})
	label(&c, "Copy", 258, 104, 12, INK)
	hard := box_of(&c, 320, 98, 48, 28)
	draw.shadow(l, hard, radius(&c, 4), 0, {4 * scale, 4 * scale}, {0, 0, 0, 0xAA})
	draw.rect(l, hard, {0x3A, 0x4A, 0x40, 0xFF}, radius(&c, 4))
	light := box_of(&c, 388, 90, 150, 96)
	draw.shadow(l, light, radius(&c, 10), 16 * scale, {0, 6 * scale}, {0, 0, 0, 0x59})
	draw.box(l, light, {fill = draw.WHITE, stroke = {0, 0, 0, 0x1A}, stroke_width = line, radii = r10})
	label(&c, "Light card", 400, 102, 14, {0x1A, 0x1A, 0x1A, 0xFF}, 600)
	label(&c, "Dark text on white", 400, 124, 12, {0x1A, 0x1A, 0x1A, 0xFF})
	label(&c, "Muted secondary line", 400, 144, 10, {0x5C, 0x5C, 0x5C, 0xFF})
	draw.rect(l, box_of(&c, 400, 162, 60, 16), {0x00, 0x67, 0xC0, 0xFF}, radius(&c, 8))

	label(&c, "Images: mips, radii, borders, tint, sprite cells", 18, 200, 10, MUTED)
	draw.image(
		l,
		box_of(&c, 18, 218, 64, 64),
		p.checker,
		radii = radius(&c, 8),
		stroke = {0xFF, 0xFF, 0xFF, 0x33},
		stroke_width = line,
	)
	draw.image(l, box_of(&c, 90, 218, 16, 16), p.checker)
	draw.image(l, box_of(&c, 90, 238, 8, 8), p.checker)
	draw.image(l, box_of(&c, 114, 218, 64, 64), p.checker, tint = {255, 255, 255, 128})
	sheet_cell := box_of(&c, 186, 218, 64, 64)
	draw.image(l, sheet_cell, p.sheet, uv = {0, 0, 0.5, 1})
	draw.image(l, box_of(&c, 258, 218, 64, 64), p.sheet, uv = {0.5, 0, 1, 1}, radii = radius(&c, 32))
	c.marks.sheet_edge = {
		i32(sheet_cell.x + sheet_cell.w) - 1,
		i32(sheet_cell.y),
		i32(sheet_cell.x + sheet_cell.w),
		i32(sheet_cell.y + sheet_cell.h),
	}
	diagonal := draw.Radii{12 * scale, 0, 12 * scale, 0}
	draw.image(l, box_of(&c, 330, 218, 96, 64), p.checker, uv = {0.25, 0.25, 0.75, 0.75}, radii = diagonal)

	label(&c, "Arcs, rounded clips, layers, opacity", 18, 292, 10, MUTED)
	spinner := [2]f32{40 * scale, 330 * scale}
	draw.arc(l, spinner, 14 * scale, 3 * scale, 0, 2 * math.PI, {0xFF, 0xFF, 0xFF, 0x1F})
	draw.arc(l, spinner, 14 * scale, 3 * scale, -math.PI / 2, 1.5 * math.PI, ACCENT)
	draw.arc(l, {80 * scale, 330 * scale}, 10 * scale, 2 * scale, 0, math.PI / 2, INK)

	draw.push_clip(l, box_of(&c, 106, 308, 120, 48), 12 * scale)
	draw.box(
		l,
		box_of(&c, 96, 298, 160, 80),
		{fill = {0x22, 0xC5, 0x5E, 0xFF}, fill2 = draw.Color{0x15, 0x80, 0x3D, 0xFF}},
	)
	label(&c, "Clipped text runs past the edge", 114, 324, 12, INK)
	draw.pop_clip(l)
	c.marks.clip_corner = at(&c, 107, 309)
	c.marks.clip_inside = at(&c, 166, 314)

	draw.push_layer(l, .Popup)
	draw.rect(l, box_of(&c, 260, 316, 40, 32), LAYER_TOP, radius(&c, 4))
	draw.pop_layer(l)
	draw.rect(l, box_of(&c, 240, 308, 40, 32), LAYER_BOTTOM, radius(&c, 4))
	c.marks.layer_overlap = at(&c, 270, 328)

	draw.push_opacity(l, 0.5)
	draw.rect(l, box_of(&c, 312, 308, 40, 40), {255, 255, 255, 255})
	draw.pop_opacity(l)
	c.marks.opacity = at(&c, 332, 328)
	draw.push_opacity(l, 0.6)
	label(&c, "Faded group", 364, 320, 12, INK)
	draw.pop_opacity(l)

	label(&c, "Text: grayscale, weights, icons, emoji, ClearType", 18, 362, 10, MUTED)
	label(&c, "Kura \u00B7 Hamburgefonstiv 0123456789", 18, 378, 12, INK)
	label(&c, "Library (1,204)", 260, 376, 14, INK, 600)
	label(&c, "12 tagged \u00B7 3 devices", 380, 380, 10, MUTED)
	label(&c, "\uE713 \uE721 \uE8C8 \uE74D \uE710", 18, 400, 16, INK, family = .Icon)
	label(&c, "\U0001F98A\U0001F308\U0001F600", 130, 398, 16, INK)
	line_text := "Subpixel line: Hamburgefonstiv 0123"
	layout := label(&c, line_text, 220, 402, 12, INK)
	origin := at(&c, 220, 402)
	c.marks.lcd_line = {origin.x, origin.y, origin.x + i32(layout.size.x), origin.y + i32(layout.size.y)}
	return c.marks
}

card_render :: proc(p: ^Probe, scale: f32, name: string) -> Image {
	ctx := &p.ctx
	r := &p.renderer
	width, height := u32(CARD_W * scale), u32(CARD_H * scale)
	target := backend.render_target_create(ctx, {width, height, 1}, TARGET_FORMAT, {.ColorAttachment, .TransferSrc})
	defer backend.image_destroy(ctx, target)

	marks := card_build(p, scale)
	result: draw.Render_Result
	frames := 0
	for frames < SETTLE_FRAMES {
		cmd := backend.frame_begin_offscreen(ctx)
		result = draw.render(r, cmd, target, &p.list, WINDOW, p.gamma)
		backend.frame_end_offscreen(ctx, cmd)
		frames += 1
		if !result.uploads_pending do break
	}
	expect(
		p,
		!result.uploads_pending,
		"%s: %d prims in one draw call, uploads settled after %d frame(s)",
		name,
		result.prims,
		frames,
	)
	_, needed := draw.render_needed(r, &p.list, width, height, WINDOW, p.gamma, result.hash)
	expect(p, !needed, "%s: an unchanged list and no uploads skip the next frame (dl_hash)", name)

	pixels := backend.image_read_rgba8(ctx, target)
	image := Image{pixels, i32(width), i32(height)}
	pixel_checks(p, name, image, marks)
	path := filepath.join({p.out_dir, fmt.tprintf("%s.png", name)}, context.temp_allocator) or_else ""
	if !uitest.write_png(path, {int(width), int(height), pixels}) do expect(p, false, "%s: cannot write %s", name, path)
	return image
}

pixel :: proc(image: Image, at: [2]i32) -> [4]u8 {
	i := (int(at.y) * int(image.width) + int(at.x)) * 4
	return {image.pixels[i], image.pixels[i + 1], image.pixels[i + 2], image.pixels[i + 3]}
}

near :: proc(a, b: [4]u8, tolerance: int) -> bool {
	for i in 0 ..< 3 {
		if abs(int(a[i]) - int(b[i])) > tolerance do return false
	}
	return true
}

pixel_checks :: proc(p: ^Probe, name: string, image: Image, marks: Marks) {
	top := pixel(image, marks.layer_overlap)
	expect(p, near(top, LAYER_TOP, 1), "%s: the Popup layer draws over a later Base prim (%v)", name, top)

	faded := pixel(image, marks.opacity)
	want: [4]u8
	alpha := f32(128) / 255
	pane := PANE
	for i in 0 ..< 3 do want[i] = u8(math.round(255 * alpha + f32(pane[i]) * (1 - alpha)))
	expect(p, near(faded, want, 2), "%s: opacity 0.5 over the pane gives %v (want %v)", name, faded, want)

	worst_green := 0
	for y in marks.sheet_edge[1] ..< marks.sheet_edge[3] {
		for x in marks.sheet_edge[0] ..< marks.sheet_edge[2] {
			worst_green = max(worst_green, int(pixel(image, {x, y})[1]))
		}
	}
	expect(
		p,
		worst_green <= int(SHEET_RED[1]) + 2,
		"%s: a sprite cell's edge does not bleed its neighbour (max green %d, cell %d)",
		name,
		worst_green,
		SHEET_RED[1],
	)

	corner := pixel(image, marks.clip_corner)
	inside := pixel(image, marks.clip_inside)
	expect(
		p,
		near(corner, PANE, 2) && inside[1] > inside[0] + 60,
		"%s: the rounded clip hides its corner (%v) and shows its content (%v)",
		name,
		corner,
		inside,
	)

	shade := pixel(image, marks.shadow_near)
	far := pixel(image, marks.shadow_far)
	expect(
		p,
		int(shade[1]) + 6 < int(PANE[1]) && near(far, PANE, 0),
		"%s: the popup shadow darkens under the card (%v) and fades to the pane (%v)",
		name,
		shade,
		far,
	)
}

fringed_pixels :: proc(image: Image, region: [4]i32) -> int {
	count := 0
	for y in region[1] ..< region[3] {
		for x in region[0] ..< region[2] {
			c := pixel(image, {x, y})
			if abs(int(c[0]) - int(c[2])) > 24 do count += 1
		}
	}
	return count
}

inked_pixels :: proc(image: Image, region: [4]i32) -> int {
	count := 0
	for y in region[1] ..< region[3] {
		for x in region[0] ..< region[2] {
			if !near(pixel(image, {x, y}), PANE, 48) do count += 1
		}
	}
	return count
}

lcd_checks :: proc(p: ^Probe, dual, single: Image) {
	region := card_build(p, 1).lcd_line
	colored := fringed_pixels(dual, region)
	gray := fringed_pixels(single, region)
	when ODIN_OS == .Linux {
		ink := min(inked_pixels(dual, region), inked_pixels(single, region))
		expect(
			p,
			ink > 100 && colored == 0 && gray == 0,
			"text line: at least %d inked pixels, %d and %d subpixel-colored through dual-source blending and the fallback",
			ink,
			colored,
			gray,
		)
		fmt.println("SKIPPED probe_draw.lcd_checks: no ClearType on Linux, FreeType draws grayscale only")
	} else {
		expect(
			p,
			colored > 50 && gray == 0,
			"ClearType line: %d subpixel-colored pixels through dual-source blending, %d with the grayscale fallback",
			colored,
			gray,
		)
	}
}

hash_checks :: proc(p: ^Probe) {
	ctx := &p.ctx
	r := &p.renderer
	width, height := u32(CARD_W), u32(CARD_H)
	target := backend.render_target_create(ctx, {width, height, 1}, TARGET_FORMAT, {.ColorAttachment, .TransferSrc})
	defer backend.image_destroy(ctx, target)

	card_build(p, 1)
	cmd := backend.frame_begin_offscreen(ctx)
	result := draw.render(r, cmd, target, &p.list, WINDOW, p.gamma)
	backend.frame_end_offscreen(ctx, cmd)

	card_build(p, 1)
	_, rebuilt := draw.render_needed(r, &p.list, width, height, WINDOW, p.gamma, result.hash)
	expect(p, !rebuilt, "dl_hash: rebuilding the same card gives the presented hash, so the frame is skipped")

	_, resized := draw.render_needed(r, &p.list, width + 1, height, WINDOW, p.gamma, result.hash)
	expect(p, resized, "dl_hash: a new target size needs a frame")

	draw.rect(&p.list, {1, 1, 2, 2}, INK)
	_, edited := draw.render_needed(r, &p.list, width, height, WINDOW, p.gamma, result.hash)
	expect(p, edited, "dl_hash: one more prim needs a frame")

	card_build(p, 1)
	draw.texture_write(r, p.sheet, {data = make([]u8, 16 * 16 * 4), width = 16, height = 16, release = release_pixels})
	_, uploading := draw.render_needed(r, &p.list, width, height, WINDOW, p.gamma, result.hash)
	cmd = backend.frame_begin_offscreen(ctx)
	after := draw.render(r, cmd, target, &p.list, WINDOW, p.gamma)
	backend.frame_end_offscreen(ctx, cmd)
	_, settled := draw.render_needed(r, &p.list, width, height, WINDOW, p.gamma, after.hash)
	expect(
		p,
		uploading && after.hash != result.hash && !settled,
		"dl_hash: a texture write needs a frame and changes the hash; the next identical frame is skipped",
	)
}

keep_checks :: proc(p: ^Probe) {
	ctx := &p.ctx
	target := backend.render_target_create(ctx, {64, 64, 1}, TARGET_FORMAT, {.ColorAttachment, .TransferSrc})
	defer backend.image_destroy(ctx, target)
	list: draw.List
	defer draw.list_destroy(&list)
	first, second := draw.Color{200, 40, 40, 255}, draw.Color{40, 200, 40, 255}
	for color, i in ([2]draw.Color{first, second}) {
		draw.list_reset(&list, {0, 0, 64, 64})
		draw.rect(&list, {f32(i) * 32 + 8, 8, 16, 16}, color)
		cmd := backend.frame_begin_offscreen(ctx)
		draw.render(&p.renderer, cmd, target, &list, WINDOW if i == 0 else nil, p.gamma)
		backend.frame_end_offscreen(ctx, cmd)
	}
	image := Image{backend.image_read_rgba8(ctx, target), 64, 64}
	defer delete(image.pixels)
	left, right, empty := pixel(image, {16, 16}), pixel(image, {48, 16}), pixel(image, {32, 48})
	expect(
		p,
		near(left, first, 0) && near(right, second, 0) && near(empty, WINDOW, 0),
		"no clear color: the target keeps the last frame (%v, %v) under the new one (%v)",
		left,
		empty,
		right,
	)
}

Live_Texture :: struct {
	texture: draw.Texture,
	die_at:  int,
	big:     bool,
	born:    int,
}

Rng :: struct {
	state: u64,
}

next :: proc(rng: ^Rng) -> u32 {
	rng.state ~= rng.state << 13
	rng.state ~= rng.state >> 7
	rng.state ~= rng.state << 17
	return u32(rng.state >> 11)
}

stress_write :: proc(r: ^draw.Renderer, t: draw.Texture, width, height, mips: u32, seed: u32) -> int {
	writes := 0
	w, h := width, height
	for mip in 0 ..< mips {
		data := make([]u8, w * h * 4)
		for i := 0; i < len(data); i += 4 {
			data[i + 0] = u8(seed)
			data[i + 1] = u8(seed >> 8)
			data[i + 2] = u8(i / 4)
			data[i + 3] = 255
		}
		draw.texture_write(r, t, {data = data, width = w, height = h, mip = mip, release = release_pixels})
		writes += 1
		w, h = max(w / 2, 1), max(h / 2, 1)
	}
	return writes
}

stress :: proc(p: ^Probe) {
	ctx := &p.ctx
	r := &p.renderer
	extent := backend.extent3d(STRESS_SIZE, STRESS_SIZE, 1)
	target := backend.render_target_create(ctx, extent, TARGET_FORMAT, {.ColorAttachment, .TransferSrc})
	defer backend.image_destroy(ctx, target)
	list: draw.List
	defer draw.list_destroy(&list)
	live: [dynamic]Live_Texture
	defer delete(live)

	rng := Rng{0x9E3779B97F4A7C15}
	before := draw.texture_stats(r)
	released_at_start := released_writes
	created, destroyed, writes, failed_creates := 0, 0, 0, 0
	worst_ms, total_ms: f64
	worst_frame, frames, max_live, max_prims := 0, 0, 0, 0
	big_ready := make([dynamic]int, context.temp_allocator)
	uploaded := 0

	for frame := 0; frame < STRESS_FRAMES || len(live) > 0 || frames < STRESS_FRAMES + 8; frame += 1 {
		if frame < STRESS_FRAMES {
			want := (frame + 1) * STRESS_TEXTURES / STRESS_FRAMES - frame * STRESS_TEXTURES / STRESS_FRAMES
			for _ in 0 ..< want {
				big := created % 1000 == 500
				w := STRESS_BIG_SIDE if big else 16 + next(&rng) % 241
				h := STRESS_BIG_SIDE if big else 16 + next(&rng) % 241
				mips := draw.mip_count(w, h) if !big && next(&rng) % 3 == 0 else 1
				t, ok := draw.texture_create(r, {w, h, mips})
				created += 1
				if !ok {
					failed_creates += 1
					continue
				}
				writes += stress_write(r, t, w, h, mips, next(&rng))
				lifetime := 120 if big else int(next(&rng) % 61)
				if lifetime == 0 {
					draw.texture_destroy(r, t)
					destroyed += 1
					continue
				}
				append(&live, Live_Texture{texture = t, die_at = frame + lifetime, big = big, born = frame})
			}
		}
		for i := 0; i < len(live); {
			e := live[i]
			if e.big && draw.texture_ready(r, e.texture) {
				append(&big_ready, frame - e.born)
				live[i].big = false
			}
			if e.die_at <= frame || frame >= STRESS_FRAMES {
				draw.texture_destroy(r, e.texture)
				destroyed += 1
				unordered_remove(&live, i)
				continue
			}
			i += 1
		}
		max_live = max(max_live, len(live))

		draw.list_reset(&list, {0, 0, STRESS_SIZE, STRESS_SIZE})
		draw.rect(&list, {0, 0, STRESS_SIZE, STRESS_SIZE}, PANE)
		for e, i in live {
			x := f32(i % 32) * 16
			y := f32((i / 32) % 32) * 16
			draw.image(&list, {x + 1, y + 1, 14, 14}, e.texture, radii = {3, 3, 3, 3})
		}
		cmd := backend.frame_begin_offscreen(ctx)
		start := render_clock()
		result := draw.render(r, cmd, target, &list, WINDOW, p.gamma)
		ms := time.duration_milliseconds(render_clock() - start)
		backend.frame_end_offscreen(ctx, cmd)
		frames += 1
		uploaded += result.uploaded_bytes
		max_prims = max(max_prims, result.prims)
		total_ms += ms
		if ms > worst_ms {
			worst_ms = ms
			worst_frame = frame
		}
	}
	backend.device_wait_idle(ctx)
	after := draw.texture_stats(r)

	expect(
		p,
		created == STRESS_TEXTURES && destroyed == STRESS_TEXTURES && failed_creates == 0,
		"stress: %d textures created and %d destroyed over %d frames (%d failed creates, up to %d live, up to %d prims)",
		created,
		destroyed,
		frames,
		failed_creates,
		max_live,
		max_prims,
	)
	expect(
		p,
		released_writes - released_at_start == writes,
		"stress: every one of %d pixel writes was released exactly once (%d), %.1f MB uploaded",
		writes,
		released_writes - released_at_start,
		f64(uploaded) / (1024 * 1024),
	)
	expect(
		p,
		after.live == before.live && after.bytes == before.bytes && after.queued_bytes == 0 && after.pending == 0,
		"stress: no texture left behind (live %d -> %d, bytes %d -> %d, queued %d, pending %d)",
		before.live,
		after.live,
		before.bytes,
		after.bytes,
		after.queued_bytes,
		after.pending,
	)
	expect(
		p,
		after.free == before.free,
		"stress: every slot went back to the free list after retiring (%d -> %d free)",
		before.free,
		after.free,
	)
	expect(
		p,
		len(big_ready) == STRESS_TEXTURES / 1000,
		"stress: %d of %d 16 MB textures became ready, split over the 8 MB staging in %v frames",
		len(big_ready),
		STRESS_TEXTURES / 1000,
		big_ready[:],
	)
	expect(
		p,
		worst_ms < RENDER_LIMIT_MS,
		"stress: no render call over %.0f ms of %s time, validation on (worst %.3f ms at frame %d, mean %.3f ms)",
		RENDER_LIMIT_MS,
		RENDER_CLOCK_NAME,
		worst_ms,
		worst_frame,
		total_ms / f64(frames),
	)
}

FULL_GLYPHS :: "0123456789ABCDEF"
FULL_GLYPH_SIDE :: 40

full_shape :: proc(
	data: rawptr,
	str: string,
	p: text.Params,
	spans: []text.Span,
	out: ^text.Layout,
	allocator: runtime.Allocator,
) -> bool {
	out.glyphs = make([]text.Placed_Glyph, len(str), allocator)
	for &g, i in out.glyphs do g = {
		pos  = {f32(i * FULL_GLYPH_SIDE), 0},
		size = FULL_GLYPH_SIDE,
		face = 1,
		id   = u16(str[i]),
	}
	return true
}

full_raster :: proc(
	data: rawptr,
	face: text.Face_Id,
	glyph: u16,
	size_px: f32,
	subpixel: u8,
	mode: text.Raster_Mode,
	out: ^text.Bitmap,
) -> bool {
	out.width, out.height = FULL_GLYPH_SIDE, FULL_GLYPH_SIDE
	resize(&out.pixels, FULL_GLYPH_SIDE * FULL_GLYPH_SIDE * text.BITMAP_BYTES_PER_PIXEL)
	for &v in out.pixels do v = 255
	return true
}

// An app creates textures until refused, then the first text fills every glyph page, one glyph to a page.
full_checks :: proc(p: ^Probe) -> bool {
	#assert(len(FULL_GLYPHS) == text.ATLAS_MAX_PAGES)
	ctx: backend.Context
	gpu_open(&ctx) or_return
	defer backend.context_destroy(&ctx)
	sys: text.System
	text.system_init(&sys, {raster = full_raster}, {shape = full_shape}, .Grayscale, {page_size = 64}) or_return
	defer text.system_destroy(&sys)
	r: draw.Renderer
	draw.renderer_init(&r, {ctx = &ctx, text = &sys, target_format = TARGET_FORMAT}) or_return
	defer draw.renderer_destroy(&r)

	count := 0
	for {
		_, ok := draw.texture_create(&r, {1, 1, 1})
		if !ok do break
		count += 1
	}
	expect(p, count > 0 && count == len(r.slots) - 1 - text.ATLAS_MAX_PAGES, "full: refused after %d textures", count)

	extent := backend.extent3d(len(FULL_GLYPHS) * FULL_GLYPH_SIDE, FULL_GLYPH_SIDE, 1)
	target := backend.render_target_create(&ctx, extent, TARGET_FORMAT, {.ColorAttachment, .TransferSrc})
	defer backend.image_destroy(&ctx, target)
	list: draw.List
	defer draw.list_destroy(&list)
	draw.list_reset(&list, {0, 0, f32(extent.width), f32(extent.height)})
	for pending := true; pending; {
		cmd := backend.frame_begin_offscreen(&ctx)
		pending = draw.render(&r, cmd, target, &list, WINDOW, {gamma = 1}).uploads_pending
		backend.frame_end_offscreen(&ctx, cmd)
	}

	draw.text(&list, &sys, text.layout(&sys, FULL_GLYPHS, {scale = 1}), {}, []draw.Color{INK})
	cmd := backend.frame_begin_offscreen(&ctx)
	draw.render(&r, cmd, target, &list, WINDOW, {gamma = 1})
	backend.frame_end_offscreen(&ctx, cmd)
	image := Image{backend.image_read_rgba8(&ctx, target), i32(extent.width), i32(extent.height)}
	defer delete(image.pixels)
	drawn := 0
	for i in 0 ..< len(FULL_GLYPHS) {
		if near(pixel(image, {i32(i) * FULL_GLYPH_SIDE + FULL_GLYPH_SIDE / 2, FULL_GLYPH_SIDE / 2}), INK, 2) do drawn += 1
	}
	expect(p, drawn == len(FULL_GLYPHS), "full: %d of %d glyph pages draw after that", drawn, len(FULL_GLYPHS))
	return true
}
