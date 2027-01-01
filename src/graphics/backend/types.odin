package backend

import "core:log"
import "core:mem/virtual"

import vma "shared:odin-vma"
import vk "vendor:vulkan"

import "../../handles"

MAX_FRAMES_IN_FLIGHT :: 2

VEIL_VALIDATION :: #config(VEIL_VALIDATION, true)

MAX_GPU_TIMESTAMPS :: 64

ImageUsage :: enum {
	TransferSrc,
	TransferDst,
	Sampled,
	Storage,
	ColorAttachment,
	DepthStencilAttachment,
	Transient,
}

ImageUsageFlags :: bit_set[ImageUsage]

ImageAspect :: enum {
	Color,
	Depth,
	Stencil,
}

ImageAspectFlags :: bit_set[ImageAspect]

ImageStateKind :: enum {
	Undefined,
	Depth_Write,
	Depth_Read,
	Color_Write,
	Transfer_Src,
	Transfer_Dst,
	Present,
	Shader_Read,
	General,
}

BorderColor :: enum {
	TransparentBlack,
	OpaqueBlack,
	OpaqueWhite,
}

CompareOp :: enum {
	Never,
	Less,
	Equal,
	LessOrEqual,
	Greater,
	NotEqual,
	GreaterOrEqual,
	Always,
}

LoadOp :: enum u8 {
	Clear,
	Load,
	Dont_Care,
}

PresentMode :: enum {
	Fifo,
	Mailbox,
	Immediate,
}

DEPTH_FORMAT :: Format.D32_Sfloat
DRAW_FORMAT :: Format.Rgba16_Sfloat

Extent2D :: struct {
	width, height: u32,
}

Extent3D :: struct {
	width, height, depth: u32,
}

CommandBuffer :: struct {
	handle: vk.CommandBuffer,
	ctx:    ^Context,
}
RenderEncoder :: distinct CommandBuffer
ComputeEncoder :: distinct CommandBuffer
Sampler :: distinct vk.Sampler

load_op_to_vk :: proc(op: LoadOp) -> vk.AttachmentLoadOp {
	switch op {
	case .Clear:
		return .CLEAR
	case .Load:
		return .LOAD
	case .Dont_Care:
		return .DONT_CARE
	}
	return .DONT_CARE
}

Msaa :: enum {
	X4,
	X2,
	X8,
}

Limits :: struct {
	max_bindless_textures_per_stage: u32,
	msaa_samples:                    u32,
	max_draw_indirect_count:         u32,
	dual_source_blend:               bool,
	bc7:                             bool,
}

Context :: struct {
	arena:                           virtual.Arena,
	instance:                        vk.Instance,
	api_version:                     u32,
	presentable:                     bool,
	wayland_display:                 rawptr,
	physical_device:                 vk.PhysicalDevice,
	device:                          vk.Device,
	vma_allocator:                   vma.Allocator,
	logger:                          log.Logger,
	debug_messenger:                 vk.DebugUtilsMessengerEXT,
	gfx_queue_fam_idx:               u32,
	graphics_queue:                  vk.Queue,
	msaa_samples:                    u32,
	max_draw_indirect_count:         u32,
	upload_pool:                     vk.CommandPool,
	max_bindless_textures_per_stage: u32,
	dual_source_blend:               bool,
	bc7:                             bool,
	timeline_semaphore:              vk.Semaphore,
	frame_sync:                      [MAX_FRAMES_IN_FLIGHT]FrameSync,
	frame_index:                     u64,
	images:                          handles.Pool(ImageSlot),
	buffers:                         handles.Pool(BufferSlot),
	shaders:                         handles.Pool(ShaderSlot),
	bindless:                        BindlessTable,
	pending_releases:                [dynamic]PendingRelease,
}
