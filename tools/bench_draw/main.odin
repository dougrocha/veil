package bench_draw

import "core:fmt"
import "core:log"
import "core:slice"
import "core:time"
import vk "vendor:vulkan"

import "veil:draw"
import backend "veil:graphics/backend"
import "veil:text"

W :: 2560
H :: 1440

med :: proc(s: []f64) -> (f64, f64) {
	slice.sort(s)
	return s[0], s[len(s) / 2]
}
ms :: proc(t: time.Tick) -> f64 {return time.duration_milliseconds(time.tick_since(t))}

main :: proc() {
	context.logger = log.create_console_logger(.Warning)
	ctx := new(backend.Context)
	loader, _ := backend.vulkan_loader_win32()
	assert(backend.instance_init(ctx, {app_name = "bench", api_version = vk.API_VERSION_1_3, loader = loader}))
	assert(backend.device_init(ctx, {profile = .UI, prefer = .Low_Power}))
	r := new(draw.Renderer)
	assert(draw.renderer_init(r, {ctx = ctx, target_format = .Bgra8_Unorm}))
	target := backend.render_target_create(ctx, {W, H, 1}, .Bgra8_Unorm, {.ColorAttachment, .TransferSrc})
	timer := backend.gpu_timer_create(ctx)
	list: draw.List
	gamma := text.DWRITE_DEFAULT_GAMMA

	img, _ := draw.texture_create(r, {64, 64, 1})
	px := make([]u8, 64 * 64 * 4)
	slice.fill(px, 200)
	draw.texture_write(r, img, {data = px, width = 64, height = 64})

	for n in ([?]int{1000, 10000, 100000}) {
		b, h, c, g, tot: [dynamic]f64
		for f in 0 ..< 120 {
			t0 := time.tick_now()
			draw.list_reset(&list, {0, 0, W, H})
			for i in 0 ..< n {
				x, y := f32((i * 13) % (W - 12)), f32((i * 7 + f) % (H - 12))
				if i % 4 == 0 do draw.image(&list, {x, y, 10, 10}, img)
				else do draw.rect(&list, {x, y, 10, 10}, {u8(i), 100, 200, 255}, {2, 2, 2, 2})
			}
			tb := ms(t0)
			t1 := time.tick_now()
			_ = draw.list_hash(&list)
			th := ms(t1)
			cmd := backend.frame_begin_offscreen(ctx)
			slot := backend.frame_slot(ctx)
			gt: [2]f64
			got := backend.gpu_timer_read(ctx, &timer, slot, gt[:])
			backend.gpu_timer_reset(cmd, &timer, slot)
			backend.gpu_timer_write(cmd, &timer, slot)
			t2 := time.tick_now()
			draw.render(r, cmd, target, &list, {0, 0, 0, 255}, gamma, u64(f))
			tc := ms(t2)
			backend.gpu_timer_write(cmd, &timer, slot)
			backend.frame_end_offscreen(ctx, cmd)
			if f >= 20 {
				append(&b, tb); append(&h, th); append(&c, tc); append(&tot, ms(t0))
				if got == 2 do append(&g, gt[1] - gt[0])
			}
		}
		bm, bd := med(b[:]); hm, hd := med(h[:]); cm, cd := med(c[:]); gm, gd := med(g[:]); _, td := med(tot[:])
		fmt.printfln("%6d prims (%.1f MB): list build min %.3f med %.3f | hash %.3f %.3f | render CPU %.3f %.3f | GPU %.3f %.3f | frame med %.3f ms",
			n, f64(n * size_of(draw.Prim)) / 1e6, bm, bd, hm, hd, cm, cd, gm, gd, td)
	}

	for budget in ([?]int{32, 256, 1024, 32, 256, 1024}) {
	r.creates_budget = budget
	fmt.println("creates per frame:", budget)
	// Uploads: N new images of one size, frames and time until all are ready.
	for spec in ([?][2]int{{32, 1000}, {128, 1000}, {256, 1000}}) {
		side, n := spec[0], spec[1]
		data := make([]u8, side * side * 4)
		tex := make([dynamic]draw.Texture)
		t0 := time.tick_now()
		for _ in 0 ..< n {
			t, ok := draw.texture_create(r, {u32(side), u32(side), 1})
			if !ok do break
			draw.texture_write(r, t, {data = data, width = u32(side), height = u32(side)})
			append(&tex, t)
		}
		create := ms(t0)
		frames := 0
		fr: [dynamic]f64
		draw.list_reset(&list, {0, 0, W, H})
		for {
			t1 := time.tick_now()
			cmd := backend.frame_begin_offscreen(ctx)
			t2 := time.tick_now()
			res := draw.render(r, cmd, target, &list, {0, 0, 0, 255}, gamma, u64(frames))
			append(&fr, ms(t2))
			backend.frame_end_offscreen(ctx, cmd)
			_ = t1
			frames += 1
			if !res.uploads_pending || frames > 5000 do break
		}
		backend.device_wait_idle(ctx)
		total := ms(t0)
		lo, md := med(fr[:])
		fmt.printfln("upload %4d x %4d^2 (%.0f MB): %d frames, total %.1f ms, render CPU min %.3f med %.3f max %.3f, create calls %.2f ms", len(tex), side, f64(len(tex) * side * side * 4) / 1e6, frames, total, lo, md, fr[len(fr) - 1], create)
		for t in tex do draw.texture_destroy(r, t)
		for _ in 0 ..< 4 {
			cmd := backend.frame_begin_offscreen(ctx)
			draw.render(r, cmd, target, &list, {0, 0, 0, 255}, gamma, 0)
			backend.frame_end_offscreen(ctx, cmd)
		}
	}
	}
}
