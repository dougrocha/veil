package basisu

BASIS_UNIVERSAL_TAG :: "v2_50_final_snapshot"
SOURCE :: #load("bc7.cpp", string)

when ODIN_OS == .Windows {
	@(extra_linker_flags = "/NODEFAULTLIB:libcmt /NODEFAULTLIB:libucrt")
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
	bc7_compress :: proc(blocks: [^][16]u8, pixels: [^][4]u8, width, height: i32) ---
	bc7_unpack :: proc(block: ^[16]u8, pixels: ^[16][4]u8) -> bool ---
}
