package text

import "core:c"
import "core:strings"

foreign import fontconfig "system:fontconfig"

FcPattern :: struct {}

FcMatrix :: struct {
	xx, xy, yx, yy: c.double,
}

@(default_calling_convention = "c")
foreign fontconfig {
	FcPatternCreate :: proc() -> ^FcPattern ---
	FcPatternDestroy :: proc(pattern: ^FcPattern) ---
	FcPatternAddString :: proc(pattern: ^FcPattern, object, value: cstring) -> b32 ---
	FcPatternAddInteger :: proc(pattern: ^FcPattern, object: cstring, value: c.int) -> b32 ---
	FcPatternAddBool :: proc(pattern: ^FcPattern, object: cstring, value: b32) -> b32 ---
	FcPatternAddMatrix :: proc(pattern: ^FcPattern, object: cstring, value: ^FcMatrix) -> b32 ---
	FcPatternGetBool :: proc(pattern: ^FcPattern, object: cstring, n: c.int, value: ^b32) -> c.int ---
	FcPatternGetMatrix :: proc(pattern: ^FcPattern, object: cstring, n: c.int, value: ^^FcMatrix) -> c.int ---
	FcPatternGetString :: proc(pattern: ^FcPattern, object: cstring, n: c.int, value: ^cstring) -> c.int ---
	FcPatternGetInteger :: proc(pattern: ^FcPattern, object: cstring, n: c.int, value: ^c.int) -> c.int ---
	FcConfigSubstitute :: proc(config: rawptr, pattern: ^FcPattern, kind: c.int) -> b32 ---
	FcDefaultSubstitute :: proc(pattern: ^FcPattern) ---
	FcFontMatch :: proc(config: rawptr, pattern: ^FcPattern, result: ^c.int) -> ^FcPattern ---
	FcWeightFromOpenType :: proc(weight: c.int) -> c.int ---
}

// The installed font closest to the first family that exists. The caller destroys it.
@(require_results)
fontconfig_match :: proc(families: []string, weight: u16, italic: bool) -> ^FcPattern {
	query := FcPatternCreate()
	defer FcPatternDestroy(query)
	for family in families {
		if family == "" do continue
		FcPatternAddString(query, "family", strings.clone_to_cstring(family, context.temp_allocator))
	}
	FcPatternAddInteger(query, "weight", FcWeightFromOpenType(c.int(weight)))
	FcPatternAddInteger(query, "slant", 100 if italic else 0)
	FcConfigSubstitute(nil, query, 0)
	FcDefaultSubstitute(query)
	result: c.int
	return FcFontMatch(nil, query, &result)
}
