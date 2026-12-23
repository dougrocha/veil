#+build linux
package platform

import "core:testing"

import "../input"

@(test)
scroll_frames_become_wheel_events :: proc(t: ^testing.T) {
	Case :: struct {
		name:  string,
		frame: Scroll_Frame,
		want:  input.Wheel_Event,
	}
	cases := [?]Case {
		{"a notch down", {value120 = {0, 120}, pixels = {0, 15}}, {delta = {0, -1}}},
		{"a notch right", {value120 = {120, 0}, pixels = {15, 0}}, {delta = {1, 0}}},
		{"a high-resolution step", {value120 = {0, -30}, pixels = {0, -4}}, {delta = {0, 0.25}, precise = true}},
		{"a seat below v8", {discrete = {0, 1}, pixels = {0, 15}}, {delta = {0, -1}}},
		{"a touchpad, at scale 2", {pixels = {3, 10}}, {delta = {6, -20}, unit = .Pixels, precise = true}},
		{"fingers lifting", {stop = true}, {unit = .Pixels, stop = true, precise = true}},
	}
	for c in cases {
		got, ok := scroll_wheel(c.frame, 2 if c.want.unit == .Pixels else 1)
		testing.expectf(t, ok && got == c.want, "%s: got %v, want %v", c.name, got, c.want)
	}
	_, ok := scroll_wheel({}, 1)
	testing.expect(t, !ok, "a frame without scrolling made a wheel event")
}
