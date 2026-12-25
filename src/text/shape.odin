package text

import "base:runtime"

Shaper :: struct {
	data:        rawptr,
	shape:       proc(
		data: rawptr,
		str: string,
		p: Params,
		spans: []Span,
		out: ^Layout,
		allocator: runtime.Allocator,
	) -> bool,
	destroy:     proc(data: rawptr),
	// Text shaped in two parts, cut after a '\n', gives the same lines as shaping it whole.
	lines_apart: bool,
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
