#+build linux
package platform

import "core:c/libc"
import "core:fmt"
import "core:strings"
import "core:sys/linux"
import "core:testing"
import "core:time"

import wl "shared:odin-wayland"
import "shared:odin-wayland/xdg"

import "../input"
import "xkbcommon"

// What a compositor does to make the keymap it hands out.
foreign import xkbcommon_lib "system:xkbcommon"

@(private = "file")
Rule_Names :: struct {
	rules, model, layout, variant, options: cstring,
}

@(private = "file", default_calling_convention = "c")
foreign xkbcommon_lib {
	xkb_keymap_new_from_names :: proc(ctx: ^xkbcommon.Context, names: ^Rule_Names, flags: i32) -> ^xkbcommon.keymap ---
	xkb_keymap_get_as_string :: proc(keymap: ^xkbcommon.keymap, format: i32) -> cstring ---
}

// Evdev codes.
@(private = "file")
KEY_E :: 18
@(private = "file")
KEY_A :: 30
@(private = "file")
KEY_S :: 31

// The bits of the modifiers in an xkb keymap.
@(private = "file")
SHIFT, CAPS_LOCK, CTRL, ALT, NUM_LOCK, SUPER, ALT_GR ::
	u32(1 << 0), u32(1 << 1), u32(1 << 2), u32(1 << 3), u32(1 << 4), u32(1 << 6), u32(1 << 7)

@(private = "file")
RU, DE, US :: u32(0), u32(1), u32(2)

@(private = "file")
keymap_send :: proc(l: ^Lone_Window, format: wl.keyboard_keymap_format) {
	ctx := xkbcommon.context_new(0)
	defer xkbcommon.context_unref(ctx)
	names := Rule_Names{"evdev", "pc105", "ru,de,us", "", "compose:caps"}
	keymap := xkb_keymap_new_from_names(ctx, &names, 0)
	defer xkbcommon.keymap_unref(keymap)
	text := xkb_keymap_get_as_string(keymap, xkbcommon.KEYMAP_FORMAT_TEXT_V1)
	defer libc.free(rawptr(text))
	size := len(text) + 1
	fd, _ := linux.memfd_create("keymap", {})
	linux.write(fd, ([^]u8)(rawptr(text))[:size])
	keyboard_listener.keymap(&l.system, l.system.keyboard.device, format, i32(fd), u32(size))
}

// A lone window that the keyboard is in, on a seat with a Russian, a German and a US layout.
@(private = "file")
keyboard_window_init :: proc(l: ^Lone_Window, delay_ms: i32 = 600) {
	lone_window_init(l)
	l.system.wake_fd, _ = linux.eventfd(0, {.NONBLOCK})
	append(&l.system.windows, &l.window)
	keyboard_init(&l.system.keyboard, "en_US.UTF-8")
	registry_listener.global(&l.system, l.registry, 5, "wl_seat", SEAT_VERSION)
	seat_listener.capabilities(&l.system, l.system.seat, wl.seat_capability(3)) // pointer and keyboard

	keymap_send(l, .xkb_v1)

	keyboard_listener.repeat_info(&l.system, l.system.keyboard.device, 25, delay_ms)
	keyboard_listener.enter(&l.system, l.system.keyboard.device, 1, l.surface, nil)
	keyboard_listener.modifiers(&l.system, l.system.keyboard.device, 1, 0, 0, 0, US) // as after every enter
}

@(private = "file")
press :: proc(l: ^Lone_Window, code: u32) {
	keyboard_listener.key(&l.system, l.system.keyboard.device, 1, 0, code, .pressed)
}

@(private = "file")
release :: proc(l: ^Lone_Window, code: u32) {
	keyboard_listener.key(&l.system, l.system.keyboard.device, 1, 0, code, .released)
}

@(private = "file")
modifiers :: proc(l: ^Lone_Window, depressed: u32, locked: u32 = 0, layout := US) {
	keyboard_listener.modifiers(&l.system, l.system.keyboard.device, 1, depressed, 0, locked, layout)
}

// The key, focus and text events of a frame, one word each: "+A/Shift" a press, "*A" a repeat, "-A" a release.
@(private = "file")
seen :: proc(l: ^Lone_Window) -> string {
	events, _ := window_begin_frame(l)
	b := strings.builder_make(context.temp_allocator)
	for event in events {
		#partial switch e in event {
		case input.Key_Event:
			fmt.sbprintf(&b, "%s%v", "*" if e.repeat else "+" if e.down else "-", e.key)
			for mod in e.mods do fmt.sbprintf(&b, "/%v", mod)
		case input.Text_Event:
			fmt.sbprintf(&b, "%q", e.text)
		case input.Focus_Event:
			strings.write_string(&b, "focus" if e.focused else "blur")
		case:
			continue
		}
		strings.write_byte(&b, ' ')
	}
	return strings.trim_space(strings.to_string(b))
}

@(test)
keys_reach_the_app_with_what_they_type :: proc(t: ^testing.T) {
	l: Lone_Window
	keyboard_window_init(&l)
	defer lone_window_destroy(&l)
	testing.expect_value(t, seen(&l), "focus")

	cases := [?]struct {
		name:              string,
		depressed, locked: u32,
		layout:            u32,
		codes:             []u32,
		want:              string,
	} {
		{"a letter", 0, 0, US, {KEY_A}, `+A "a"`},
		{"shifted", SHIFT, 0, US, {KEY_A}, `+A/Shift "A"`},
		{"Alt types nothing", ALT, 0, US, {KEY_A}, `+A/Alt`},
		{"nor does Super", SUPER, 0, US, {KEY_A}, `+A/Win`},
		{"nor Ctrl, on a key without a control character", CTRL, 0, US, {51}, `+Comma/Ctrl`},
		{"Enter's control character isn't text", 0, 0, US, {28}, `+Enter`},
		{"AltGr", ALT_GR, 0, DE, {16}, `+Q "@"`},
		{"a dead key, then a Shift that types nothing", 0, 0, DE, {13, KEY_E, 42}, `+Equals +E "é" +Shift`},
		{"a dead key in a shortcut", CTRL, 0, DE, {13}, `+Equals/Ctrl`},
		{"starts no letter", 0, 0, DE, {KEY_E}, `+E "e"`},
		{"Compose, with a Shift on the way", 0, 0, US, {58, 40, 42, KEY_E}, `+None +Quote +Shift +E "é"`},
		{"keypad with Num Lock", 0, NUM_LOCK, US, {71}, `+Pad_7 "7"`},
		{"keypad without", 0, 0, US, {71}, `+Home`},
		// The first layout with Latin letters is the German one, which has its Z here.
		{"a layout without them takes a key's name from another", 0, 0, RU, {21}, `+Z "н"`},
		// A screensaver closes on any key, so these have to arrive too.
		{"a key input.Key has no name for", 0, 0, US, {113}, `+None`},
	}
	for c in cases {
		modifiers(&l, c.depressed, c.locked, c.layout)
		for code in c.codes do press(&l, code)
		got := seen(&l)
		testing.expectf(t, got == c.want, "%s: got %s, want %s", c.name, got, c.want)
		for code in c.codes do release(&l, code)
		seen(&l)
	}

	// Another keyboard typing makes the compositor send this one's keymap again, with no modifiers after it.
	modifiers(&l, ALT_GR, NUM_LOCK, DE)
	keymap_send(&l, .xkb_v1)
	press(&l, 16)
	press(&l, 71)
	testing.expect_value(t, seen(&l), `+Q "@" +Pad_7 "7"`)

	press(&l, 113)
	events, _ := window_begin_frame(&l)
	if testing.expect_value(t, len(events), 1) do testing.expect_value(t, events[0].(input.Key_Event).scan, 113)
}

// A wl_keyboard event as the compositor writes it, for pump to read.
@(private = "file")
keyboard_event :: proc(wire: ^[dynamic]u32, l: ^Lone_Window, opcode: u32, args: ..u32) {
	object := wl.proxy_get_id((^wl.proxy)(l.system.keyboard.device))
	append(wire, object, u32(2 + len(args)) * size_of(u32) << 16 | opcode)
	append(wire, ..args)
}

@(test)
a_held_key_repeats_but_not_past_a_release_that_has_arrived :: proc(t: ^testing.T) {
	l: Lone_Window
	keyboard_window_init(&l, delay_ms = 20)
	defer lone_window_destroy(&l)
	press(&l, KEY_A)
	seen(&l)

	// The app's loop: with nothing else to wake it, wait has to return for the repeat by itself.
	started := time.tick_now()
	got := ""
	for got == "" && time.tick_since(started) < time.Second {
		wait(&l.system, 5000)
		pump(&l.system)
		got = seen(&l)
	}
	testing.expect_value(t, got, `*A "a"`)
	testing.expect(t, time.tick_since(started) < time.Second, "wait slept past the repeat")
	time.sleep(60 * time.Millisecond)
	testing.expect(t, wait(&l.system, 0), "a due repeat is something to pump")
	pump(&l.system)
	testing.expect_value(t, seen(&l), `*A "a"`)

	// The app stalls while the release arrives, behind more than one read's worth of other events.
	press(&l, KEY_S)
	seen(&l)
	wire := make([dynamic]u32, context.temp_allocator)
	for _ in 0 ..< 400 do keyboard_event(&wire, &l, 4, 0, 0, 0, 0, 0) // modifiers
	keyboard_event(&wire, &l, 3, 0, 0, KEY_S, 0) // a release
	linux.write(l.peer, ([^]u8)(raw_data(wire))[:len(wire) * size_of(u32)])
	time.sleep(30 * time.Millisecond)
	pump(&l.system)
	testing.expect_value(t, seen(&l), `-S`)
}

@(test)
nothing_held_or_half_typed_survives_a_focus_change :: proc(t: ^testing.T) {
	l: Lone_Window
	keyboard_window_init(&l, delay_ms = 1)
	defer lone_window_destroy(&l)
	l.system.hovered = &l.window
	modifiers(&l, SHIFT, layout = DE)
	pointer_listener.motion(&l.system, nil, 0, 0, 0)
	pointer_listener.button(&l.system, nil, 0, 0, 0x110, .pressed)
	pointer_listener.axis_discrete(&l.system, nil, .vertical_scroll, 1)
	pointer_listener.frame(&l.system, nil)
	events, _ := window_begin_frame(&l)
	held := events[len(events) - 3:]
	testing.expect_value(t, held[0].(input.Mouse_Move).mods, input.Mods{.Shift})
	testing.expect_value(t, held[1].(input.Mouse_Event).mods, input.Mods{.Shift})
	testing.expect_value(t, held[2].(input.Wheel_Event).mods, input.Mods{.Shift})

	modifiers(&l, 0, layout = DE)
	press(&l, KEY_A)
	press(&l, 13) // a dead key, half a letter
	seen(&l)
	modifiers(&l, SHIFT, layout = DE)
	keyboard_listener.leave(&l.system, l.system.keyboard.device, 2, l.surface)
	testing.expect_value(t, seen(&l), "blur")
	pointer_listener.motion(&l.system, nil, 0, 0, 0)
	events, _ = window_begin_frame(&l)
	testing.expect_value(t, events[0].(input.Mouse_Move).mods, input.Mods{})

	keyboard_listener.enter(&l.system, l.system.keyboard.device, 3, l.surface, nil)
	modifiers(&l, 0, layout = DE) // which a compositor sends after every enter
	time.sleep(3 * time.Millisecond)
	pump(&l.system)
	press(&l, KEY_E)
	testing.expect_value(t, seen(&l), `focus +E "e"`)

	// A focused window that is destroyed: what is typed before the compositor knows goes nowhere.
	registry_listener.global(&l.system, l.registry, 6, "xdg_wm_base", 1)
	defer xdg.wm_base_destroy(l.system.wm_base)
	doomed := new(Window)
	doomed.platform = &l.system
	event_queue_init(&doomed.queue)
	event_queue_init(&doomed.taken)
	doomed.surface = wl.compositor_create_surface(l.system.compositor)
	doomed.xdg_surface = xdg.wm_base_get_xdg_surface(l.system.wm_base, doomed.surface)
	doomed.toplevel = xdg.surface_get_toplevel(doomed.xdg_surface)
	append(&l.system.windows, doomed)
	keyboard_listener.leave(&l.system, l.system.keyboard.device, 4, l.surface)
	keyboard_listener.enter(&l.system, l.system.keyboard.device, 5, doomed.surface, nil)
	window_destroy(doomed)
	press(&l, KEY_A)
	time.sleep(3 * time.Millisecond)
	testing.expect(t, !wait(&l.system, 0), "a key is repeating into a destroyed window")
}

@(test)
a_keyboard_can_go_away_and_come_back_without_a_keymap :: proc(t: ^testing.T) {
	l: Lone_Window
	keyboard_window_init(&l, delay_ms = 1)
	defer lone_window_destroy(&l)
	press(&l, KEY_A)
	seen(&l)

	seat_listener.capabilities(&l.system, l.system.seat, .pointer)
	time.sleep(3 * time.Millisecond)
	pump(&l.system)
	testing.expect_value(t, seen(&l), "blur")

	seat_listener.capabilities(&l.system, l.system.seat, wl.seat_capability(3))
	ends: [2]linux.Fd
	linux.pipe2(&ends, {.NONBLOCK})
	defer linux.close(ends[0])
	keyboard_listener.keymap(&l.system, l.system.keyboard.device, .no_keymap, i32(ends[1]), 0)
	end: [1]u8
	_, err := linux.read(ends[0], end[:])
	testing.expect_value(t, err, linux.Errno.NONE) // EAGAIN while the other end is open
	keymap_send(&l, .xkb_v1)
	keyboard_listener.enter(&l.system, l.system.keyboard.device, 4, l.surface, nil)
	modifiers(&l, CTRL)
	keymap_send(&l, .no_keymap) // a real keymap, in a format that has to be left alone

	// Named by their position, typing nothing, and with no modifier left over from the keymap before.
	press(&l, KEY_A)
	testing.expect_value(t, seen(&l), "focus +A")
}

@(test)
caps_lock_is_on_only_while_locked :: proc(t: ^testing.T) {
	l: Lone_Window
	keyboard_window_init(&l)
	defer lone_window_destroy(&l)

	cases := [?]struct {
		name:              string,
		depressed, locked: u32,
		want:              bool,
	} {
		{"off", 0, 0, false},
		{"on", 0, CAPS_LOCK, true},
		{"on, with Shift held", SHIFT, CAPS_LOCK, true},
		{"Shift alone", SHIFT, 0, false},
		{"held but not locked", CAPS_LOCK, 0, false},
		{"Num Lock alone", 0, NUM_LOCK, false},
		{"both locks", 0, CAPS_LOCK | NUM_LOCK, true},
	}
	for c in cases {
		modifiers(&l, c.depressed, c.locked)
		testing.expectf(t, caps_lock_on(&l.system) == c.want, "%s: want %v", c.name, c.want)
	}
	keyboard_listener.modifiers(&l.system, l.system.keyboard.device, 1, 0, CAPS_LOCK, 0, US)
	testing.expect(t, !caps_lock_on(&l.system), "a latch is not the lock")

	modifiers(&l, 0, CAPS_LOCK)
	keymap_send(&l, .xkb_v1)
	testing.expect(t, caps_lock_on(&l.system), "a new keymap lost the lock")

	keymap_send(&l, .no_keymap)
	testing.expect(t, !caps_lock_on(&l.system), "on without a keymap")

	keymap_send(&l, .xkb_v1)
	testing.expect(t, caps_lock_on(&l.system), "the keymap that came back lost the lock")
	seat_listener.capabilities(&l.system, l.system.seat, .pointer)
	testing.expect(t, !caps_lock_on(&l.system), "on without a keyboard")
}

@(test)
a_caps_lock_change_wakes_wait :: proc(t: ^testing.T) {
	l: Lone_Window
	keyboard_window_init(&l)
	defer lone_window_destroy(&l)
	wire := make([dynamic]u32, context.temp_allocator)
	keyboard_event(&wire, &l, 4, 0, 0, 0, CAPS_LOCK, US)
	linux.write(l.peer, ([^]u8)(raw_data(wire))[:len(wire) * size_of(u32)])
	testing.expect(t, wait(&l.system, 1000), "wait slept past the change")
	pump(&l.system)
	testing.expect(t, caps_lock_on(&l.system))
}
