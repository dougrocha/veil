package backend
import "core:fmt"
import "core:os"
import "core:strings"
import "../../handles"
import win "core:sys/windows"
import vma "shared:odin-vma"
import vk "vendor:vulkan"

mem_on: bool
fix_staging, fix_slang, fix_shadow, fix_msaa, fix_dedupe: bool
mem_init :: proc() {
	_, mem_on = os.lookup_env("VEIL_MEM", context.temp_allocator)
	f := os.get_env("VEIL_FIX", context.temp_allocator)
	fix_staging = strings.contains(f, "staging")
	fix_slang = strings.contains(f, "slang")
	fix_shadow = strings.contains(f, "shadow")
	fix_dedupe = strings.contains(f, "dedupe")
	fix_msaa = strings.contains(f, "msaa")
}

// Only after the queue is idle: nothing in flight may use buf.
buffer_destroy_now :: proc(ctx: ^Context, buf: Buffer($T)) {
	if !fix_staging { buffer_destroy(ctx, buf); return }
	buffer_slot_release(ctx, buffer_slot(ctx, buf)^)
	handles.pool_free(&ctx.buffers, buf.handle)
}

mem_probe :: proc(ctx: ^Context, label: string) {
	if !mem_on do return
	c: win.PROCESS_MEMORY_COUNTERS_EX
	c.cb = size_of(c)
	win.GetProcessMemoryInfo(win.GetCurrentProcess(), cast(^win.PROCESS_MEMORY_COUNTERS)&c, size_of(c))
	M :: 1024.0 * 1024.0
	dl_b, dl_a, h_b, h_a: f64
	if ctx != nil && ctx.vma_allocator != nil {
		props: vk.PhysicalDeviceMemoryProperties
		vk.GetPhysicalDeviceMemoryProperties(ctx.physical_device, &props)
		b: [vk.MAX_MEMORY_HEAPS]vma.Budget
		vma.get_heap_budgets(ctx.vma_allocator, &b[0])
		for heap, i in props.memoryHeaps[:props.memoryHeapCount] {
			bb, aa := f64(b[i].statistics.block_bytes) / M, f64(b[i].statistics.allocation_bytes) / M
			if .DEVICE_LOCAL in heap.flags { dl_b += bb; dl_a += aa } else { h_b += bb; h_a += aa }
		}
	}
	fmt.eprintfln("MEM %-28s private %7.1f  ws %7.1f  peak_private %7.1f  peak_ws %7.1f | vram blocks %7.1f used %7.1f | hostgpu blocks %7.1f used %7.1f | pending %d",
		label, f64(c.PrivateUsage)/M, f64(c.WorkingSetSize)/M, f64(c.PeakPagefileUsage)/M, f64(c.PeakWorkingSetSize)/M, dl_b, dl_a, h_b, h_a, len(ctx.pending_releases) if ctx != nil else 0)
}

mem_note :: proc(ctx: ^Context, kind: string, what: string, alloc: vma.Allocation) {
	if !mem_on do return
	info: vma.Allocation_Info
	vma.get_allocation_info(ctx.vma_allocator, alloc, &info)
	if info.size < 1 << 20 do return
	props: vk.PhysicalDeviceMemoryProperties
	vk.GetPhysicalDeviceMemoryProperties(ctx.physical_device, &props)
	local := .DEVICE_LOCAL in props.memoryTypes[info.memory_type].propertyFlags
	fmt.eprintfln("ALLOC %s %s %.1f MB %s", kind, what, f64(info.size)/(1024*1024), "vram" if local else "host")
}
