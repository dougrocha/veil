package text

import "base:runtime"

Shaper :: struct {
	data:    rawptr,
	shape:   proc(
		data: rawptr,
		str: string,
		p: Params,
		spans: []Span,
		out: ^Layout,
		allocator: runtime.Allocator,
	) -> bool,
	destroy: proc(data: rawptr),
}

span_color :: proc(spans: []Span, byte: int) -> u8 {
	color: u8
	for s in spans {
		if s.start <= byte && byte < s.end {
			color = s.color
		}
	}
	return color
}
