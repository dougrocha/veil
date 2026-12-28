package basisu

// `just basisu` builds this tag of basis_universal.
VERSION :: "v2_50_final_snapshot"
SOURCE :: #load("bc7.cpp", string)

when ODIN_OS == .Windows {
	foreign import lib "basisu_windows_x86_64.lib"
} else when ODIN_OS == .Darwin {
	when ODIN_ARCH == .arm64 {
		foreign import lib {"libbasisu_macosx_ARM64.a", "system:c++"}
	} else {
		foreign import lib {"libbasisu_macosx_x86_64.a", "system:c++"}
	}
} else {
	when ODIN_ARCH == .arm64 {
		foreign import lib {"libbasisu_linux_ARM64.a", "system:stdc++"}
	} else {
		foreign import lib {"libbasisu_linux_x86_64.a", "system:stdc++"}
	}
}

@(default_calling_convention = "c", link_prefix = "veil_")
foreign lib {
	// Call it once, before the others.
	bc7_init :: proc() ---
	// RGBA8 in, 16 bytes out for every 4x4 pixels, partial blocks included.
	bc7_compress :: proc(blocks, pixels: [^]u8, width, height: i32) ---
	bc7_unpack :: proc(block: ^[16]u8, pixels: ^[16][4]u8) -> bool ---
}
