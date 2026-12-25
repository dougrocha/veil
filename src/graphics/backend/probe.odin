package backend

import "base:intrinsics"
import "core:thread"
import "core:time"
import vk "vendor:vulkan"

lat_on, lat_wait: bool
lat_no_old: bool
lat_scale: bool // keep the old swapchain while the size changes; the driver stretches it
lat_changed: time.Tick
lat_last_size: Extent2D
suppressed: int
lat_id, lat_last: u64
lat_poll: time.Tick
lat_q: [64]time.Tick
lat_samples: [dynamic]f64
lat_thread: ^thread.Thread
lat_ctx: ^Context
lat_sc: ^Swapchain
t_caps, t_create, t_begin, t_recreate, t_idle, t_targets: [dynamic]f64

sync_atomic_store :: proc(p: ^u64, v: u64) {intrinsics.atomic_store(p, v)}

// Marks "input is read now". With lat_wait it first waits until the previous frame is on screen.
latency_poll :: proc(ctx: ^Context, sc: ^Swapchain) {
	if !lat_on do return
	if lat_thread == nil {
		lat_ctx, lat_sc = ctx, sc
		reserve(&lat_samples, 100000)
		lat_thread = thread.create_and_start(proc() {
			next := u64(1)
			for {
				if intrinsics.atomic_load(&lat_last) < next {
					time.accurate_sleep(50 * time.Microsecond)
					continue
				}
				if vk.WaitForPresentKHR(lat_ctx.device, lat_sc.handle, next, 500_000_000) == .SUCCESS {
					append(&lat_samples, time.duration_milliseconds(time.tick_since(lat_q[next % 64])))
				}
				next += 1
			}
		})
	}
	if lat_wait && lat_id > 0 do vk.WaitForPresentKHR(ctx.device, sc.handle, lat_id, 100_000_000)
	lat_poll = time.tick_now()
}
