package text

import "core:c"
import "core:strings"

import "fontconfig"

// The installed font closest to the first family that exists. The caller destroys it.
@(require_results)
fontconfig_match :: proc(families: []string, weight: u16, italic: bool) -> ^fontconfig.Pattern {
	query := fontconfig.PatternCreate()
	defer fontconfig.PatternDestroy(query)
	for family in families {
		if family == "" do continue
		fontconfig.PatternAddString(query, "family", strings.clone_to_cstring(family, context.temp_allocator))
	}
	fontconfig.PatternAddInteger(query, "weight", fontconfig.WeightFromOpenType(c.int(weight)))
	fontconfig.PatternAddInteger(query, "slant", 100 if italic else 0)
	fontconfig.ConfigSubstitute(nil, query, 0)
	fontconfig.DefaultSubstitute(query)
	result: c.int
	return fontconfig.FontMatch(nil, query, &result)
}
