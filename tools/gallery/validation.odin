package gallery

import "core:log"
import "core:strings"

Validation :: struct {
	console: log.Logger,
	count:   int,
}

validation: Validation

validation_logger :: proc() -> log.Logger {
	validation.console = log.create_console_logger(.Warning)
	return {procedure = validation_log, data = &validation, lowest_level = .Debug}
}

validation_log :: proc(
	data: rawptr,
	level: log.Level,
	message: string,
	options: log.Options,
	location := #caller_location,
) {
	v := (^Validation)(data)
	if level < v.console.lowest_level do return
	if strings.has_prefix(message, "vulkan[") {
		types := message[:strings.index_byte(message, ']') + 1]
		if strings.contains(types, "VALIDATION") {
			v.count += 1
		} else if level < .Error {
			return
		}
	}
	v.console.procedure(v.console.data, level, message, options, location)
}
