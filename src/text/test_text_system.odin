package text

@(require) import "core:log" // unused on Windows

// For tests that use a real text engine. Where there is none it returns false, and a test that needs
// one is printed as skipped and must return. check.sh picks the SKIPPED lines out of the test log.
test_text_system :: proc(s: ^System, needed := true, loc := #caller_location) -> bool {
	when ODIN_OS == .Windows {
		_, _, ok := dwrite_system_init(s, .Grayscale, {}, "en-us")
		assert(ok, "DirectWrite text system", loc)
		return true
	} else when ODIN_OS == .Linux {
		_, _, ok := linux_system_init(s, .Grayscale)
		assert(ok, "Linux text system", loc)
		return true
	} else {
		if needed do log.warnf("SKIPPED %s: no text engine on %v", loc.procedure, ODIN_OS, location = loc)
		return false
	}
}

// For what only the Linux engine can't do yet. Where it returns true, the test is printed as skipped
// and must return.
test_not_on_linux :: proc(feature: string, loc := #caller_location) -> bool {
	when ODIN_OS == .Linux {
		log.warnf("SKIPPED %s: no %s on Linux yet", loc.procedure, feature, location = loc)
		return true
	} else {
		return false
	}
}
