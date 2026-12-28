#+build linux
package platform

import "core:sys/linux"
import "core:sys/posix"
import "core:time"

import wl "shared:odin-wayland"

import "../input"
import "xkbcommon"

@(private)
Keyboard :: struct {
	device:  ^wl.keyboard,
	window:  ^Window, // the one with keyboard focus
	xkb:     ^xkbcommon.Context,
	keymap:  ^xkbcommon.keymap, // nil, as is state, until the compositor sends one that can be read
	state:   ^xkbcommon.state,
	compose: ^xkbcommon.compose_state, // nil when the locale has no compose table
	latin:   Maybe(u32), // the layout that keys of a layout without Latin letters are named by
	masks:   Modifier_Masks,
	mods:    input.Mods, // what mods_apply makes of masks
	repeat:  Key_Repeat,
}

// The last wl_keyboard.modifiers. A new keymap starts from it: the compositor doesn't send it again when
// another keyboard has been typing.
@(private = "file")
Modifier_Masks :: struct {
	depressed, latched, locked, group: u32,
}

// An event's code is evdev's, which xkb counts from 8.
@(private = "file")
XKB_CODE_OFFSET :: 8

@(private = "file", rodata)
MOD_NAMES := [input.Mod]cstring {
	.Ctrl  = "Control",
	.Shift = "Shift",
	.Alt   = "Mod1",
	.Win   = "Mod4",
}

@(private)
keyboard_init :: proc(k: ^Keyboard, locale: cstring) -> bool {
	k.xkb = xkbcommon.context_new(0)
	if k.xkb == nil do return false
	// A locale may have no compose table: then dead keys type nothing.
	if table := xkbcommon.compose_table_new_from_locale(k.xkb, locale, 0); table != nil {
		k.compose = xkbcommon.compose_state_new(table, 0)
		xkbcommon.compose_table_unref(table)
	}
	return true
}

@(private)
keyboard_destroy :: proc(k: ^Keyboard) {
	keyboard_release(k)
	if k.compose != nil do xkbcommon.compose_state_unref(k.compose)
	if k.xkb != nil do xkbcommon.context_unref(k.xkb)
}

// Gives up the device and its keymap. A new device brings its own.
@(private)
keyboard_release :: proc(k: ^Keyboard) {
	keyboard_focus(k, nil)
	if k.device != nil do wl.keyboard_release(k.device)
	k.device = nil
	k.masks = {}
	keymap_unload(k)
}

// Moves the focus. Nothing that was held or half typed carries over.
@(private)
keyboard_focus :: proc(k: ^Keyboard, w: ^Window) {
	if k.window == w do return
	if k.window != nil do event_push(k.window, input.Focus_Event{focused = false})
	k.window = w
	// Nothing is held any more. Num Lock and the layout stay as they were.
	k.masks.depressed, k.masks.latched = 0, 0
	mods_apply(k)
	repeat_focus_lost(&k.repeat)
	if k.compose != nil do xkbcommon.compose_state_reset(k.compose)
	if w != nil do event_push(w, input.Focus_Event{focused = true})
}

// The one that sets the character type, as setlocale picks it.
@(private)
locale_name :: proc() -> cstring {
	for name in ([?]cstring{"LC_ALL", "LC_CTYPE", "LANG"}) {
		if value := posix.getenv(name); value != nil && value != "" do return value
	}
	return "C"
}

@(private = "file")
keymap_unload :: proc(k: ^Keyboard) {
	if k.state != nil do xkbcommon.state_unref(k.state)
	if k.keymap != nil do xkbcommon.keymap_unref(k.keymap)
	k.state, k.keymap = nil, nil
	k.mods = {}
	k.latin = nil
	k.repeat.held = nil
}

// Takes fd over. Without a keymap that can be read, keys are named by their US position and type nothing.
@(private = "file")
keymap_load :: proc(k: ^Keyboard, format: wl.keyboard_keymap_format, fd: linux.Fd, size: uint) {
	defer linux.close(fd)
	keymap_unload(k)
	if format != .xkb_v1 do return
	// Private, as wl_keyboard asks since version 7.
	text, err := linux.mmap(0, size, {.READ}, {.PRIVATE}, fd)
	if err != .NONE do return
	defer linux.munmap(text, size)
	k.keymap = xkbcommon.keymap_new_from_buffer(k.xkb, ([^]u8)(text), size, xkbcommon.KEYMAP_FORMAT_TEXT_V1, 0)
	if k.keymap == nil do return
	k.state = xkbcommon.state_new(k.keymap)
	k.latin = latin_layout(k.keymap)
	mods_apply(k)
}

// The one place the state and mods are set, so they agree. Without a keymap no modifier is known.
@(private = "file")
mods_apply :: proc(k: ^Keyboard) {
	k.mods = {}
	if k.state == nil do return
	m := k.masks
	xkbcommon.state_update_mask(k.state, m.depressed, m.latched, m.locked, 0, 0, m.group)
	for name, mod in MOD_NAMES {
		if xkbcommon.state_mod_name_is_active(k.state, name, xkbcommon.STATE_MODS_EFFECTIVE) > 0 do k.mods += {mod}
	}
}

caps_lock_on :: proc(p: ^Platform) -> bool {
	state := p.keyboard.state
	return state != nil && xkbcommon.state_mod_name_is_active(state, "Lock", xkbcommon.STATE_MODS_LOCKED) > 0
}

@(private = "file")
keymap_sym :: proc(keymap: ^xkbcommon.keymap, code, layout, level: u32) -> u32 {
	syms: [^]u32
	return syms[0] if xkbcommon.keymap_key_get_syms_by_level(keymap, code, layout, level, &syms) > 0 else 0
}

// The first layout whose key in the US layout's A position types a Latin letter.
@(private = "file")
latin_layout :: proc(keymap: ^xkbcommon.keymap) -> Maybe(u32) {
	A_POSITION :: 30 + XKB_CODE_OFFSET
	for layout in 0 ..< xkbcommon.keymap_num_layouts(keymap) {
		if sym := keymap_sym(keymap, A_POSITION, layout, 0); sym >= 'a' && sym <= 'z' do return layout
	}
	return nil
}

@(private = "file")
key_syms :: proc(k: ^Keyboard, code: u32) -> (syms: Key_Syms) {
	if k.state == nil do return
	at := code + XKB_CODE_OFFSET
	layout := xkbcommon.state_key_get_layout(k.state, at)
	syms.unshifted = keymap_sym(k.keymap, at, layout, 0)
	syms.shifted = keymap_sym(k.keymap, at, layout, 1)
	syms.current = xkbcommon.state_key_get_one_sym(k.state, at)
	if latin, ok := k.latin.?; ok do syms.latin = keymap_sym(k.keymap, at, latin, 0)
	return
}

// Every key reaches the app, as .None when input.Key has no name for it: scan tells those apart.
@(private = "file")
key_push :: proc(k: ^Keyboard, code: u32, down, repeat: bool) {
	w := k.window
	if w == nil do return
	syms := key_syms(k, code)
	event := input.Key_Event {
		key    = key_map(code, syms),
		scan   = u16(code),
		mods   = k.mods,
		down   = down,
		repeat = repeat,
	}
	event_push(w, event)
	if down do key_type(k, w, code, syms.current, repeat)
}

// The text a press types, through dead keys and Compose. A repeat types its own key and leaves a
// sequence as it is, and so does a shortcut, which types nothing.
@(private = "file")
key_type :: proc(k: ^Keyboard, w: ^Window, code, sym: u32, repeat: bool) {
	// AltGr is none of these.
	if k.state == nil || k.mods & {.Ctrl, .Alt, .Win} != {} do return
	status := xkbcommon.compose_status.Nothing
	// A modifier is ignored and leaves the last status, which says nothing about this press.
	if k.compose != nil && !repeat && xkbcommon.compose_state_feed(k.compose, sym) == .Accepted {
		status = xkbcommon.compose_state_get_status(k.compose)
	}
	buf: [256]u8
	length: i32
	switch status {
	case .Nothing:
		length = xkbcommon.state_key_get_utf8(k.state, code + XKB_CODE_OFFSET, &buf[0], len(buf))
	case .Composed:
		length = xkbcommon.compose_state_get_utf8(k.compose, &buf[0], len(buf))
	case .Composing, .Cancelled:
		return
	}
	// Enter, Backspace and the like have a control character, which isn't text.
	if length <= 0 || length >= len(buf) || buf[0] < 0x20 || buf[0] == 0x7F do return
	text_push(w, string(buf[:length]))
}

// Any origin will do, as long as presses, repeats and waits share it.
@(private)
key_clock :: proc "contextless" () -> time.Duration {
	return time.tick_diff(time.Tick{}, time.tick_now())
}

// Only once everything that has arrived is handled: a release in there cancels the repeat.
@(private)
keyboard_repeat :: proc(k: ^Keyboard) {
	if code, due := repeat_take(&k.repeat, key_clock()); due do key_push(k, code, true, true)
}

@(private)
keyboard_listener := wl.keyboard_listener {
	keymap = proc "c" (data: rawptr, keyboard: ^wl.keyboard, format: wl.keyboard_keymap_format, fd: i32, size: u32) {
		p := (^Platform)(data)
		context = p.ctx
		keymap_load(&p.keyboard, format, linux.Fd(fd), uint(size))
	},
	enter = proc "c" (data: rawptr, keyboard: ^wl.keyboard, serial: u32, surface: ^wl.surface, keys: ^wl.array) {
		p := (^Platform)(data)
		context = p.ctx
		for w in p.windows {
			if w.surface == surface do keyboard_focus(&p.keyboard, w)
		}
	},
	leave = proc "c" (data: rawptr, keyboard: ^wl.keyboard, serial: u32, surface: ^wl.surface) {
		p := (^Platform)(data)
		context = p.ctx
		keyboard_focus(&p.keyboard, nil)
	},
	key = proc "c" (data: rawptr, keyboard: ^wl.keyboard, serial, time_ms, code: u32, state: wl.keyboard_key_state) {
		p := (^Platform)(data)
		context = p.ctx
		k := &p.keyboard
		if k.window == nil do return
		down := state == .pressed
		if down {
			repeats := k.keymap != nil && xkbcommon.keymap_key_repeats(k.keymap, code + XKB_CODE_OFFSET) != 0
			repeat_press(&k.repeat, code, repeats, key_clock())
		} else {
			repeat_release(&k.repeat, code)
		}
		key_push(k, code, down, false)
	},
	modifiers = proc "c" (data: rawptr, keyboard: ^wl.keyboard, serial, depressed, latched, locked, group: u32) {
		p := (^Platform)(data)
		context = p.ctx
		p.keyboard.masks = {depressed, latched, locked, group}
		mods_apply(&p.keyboard)
	},
	repeat_info = proc "c" (data: rawptr, keyboard: ^wl.keyboard, rate, delay: i32) {
		p := (^Platform)(data)
		context = p.ctx
		repeat_configure(&p.keyboard.repeat, rate, delay)
	},
}
