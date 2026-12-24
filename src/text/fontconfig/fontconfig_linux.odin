package fontconfig

import "core:c"

foreign import fontconfig "system:fontconfig"

Pattern :: struct {}

@(default_calling_convention = "c", link_prefix = "Fc")
foreign fontconfig {
	PatternCreate :: proc() -> ^Pattern ---
	PatternDestroy :: proc(pattern: ^Pattern) ---
	PatternAddString :: proc(pattern: ^Pattern, object, value: cstring) -> b32 ---
	PatternAddInteger :: proc(pattern: ^Pattern, object: cstring, value: c.int) -> b32 ---
	PatternGetString :: proc(pattern: ^Pattern, object: cstring, n: c.int, value: ^cstring) -> c.int ---
	PatternGetInteger :: proc(pattern: ^Pattern, object: cstring, n: c.int, value: ^c.int) -> c.int ---
	ConfigSubstitute :: proc(config: rawptr, pattern: ^Pattern, kind: c.int) -> b32 ---
	DefaultSubstitute :: proc(pattern: ^Pattern) ---
	FontMatch :: proc(config: rawptr, pattern: ^Pattern, result: ^c.int) -> ^Pattern ---
	WeightFromOpenType :: proc(weight: c.int) -> c.int ---
}
