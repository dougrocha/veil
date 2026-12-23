package text

@(require) import "core:log" // unused on Windows

// For tests that use a real text engine. Where there is none it returns false, and a test that needs
// one is printed as skipped and must return. check.sh picks the SKIPPED lines out of the test log.
test_text_system :: proc(s: ^System, needed := true, loc := #caller_location) -> bool {
	when ODIN_OS == .Windows {
		_, _, ok := dwrite_system_init(s, .Grayscale, {}, "en-us")
		assert(ok, "DirectWrite text system", loc)
		return true
	} else {
		if needed do log.warnf("SKIPPED %s: no text engine on %v", loc.procedure, ODIN_OS, location = loc)
		return false
	}
}
