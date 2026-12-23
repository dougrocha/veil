#+build linux
package platform

import "core:c"

// The system's libxkbcommon, only what the keyboard uses.
foreign import xkbcommon "system:xkbcommon"

@(private)
xkb_context :: struct {}
@(private)
xkb_keymap :: struct {}
@(private)
xkb_state :: struct {}
@(private)
xkb_compose_table :: struct {}
@(private)
xkb_compose_state :: struct {}

@(private)
XKB_KEYMAP_FORMAT_TEXT_V1 :: 1
@(private)
XKB_STATE_MODS_EFFECTIVE :: 1 << 3

@(private)
xkb_compose_feed_result :: enum c.int {
	Ignored,
	Accepted,
}

@(private)
xkb_compose_status :: enum c.int {
	Nothing,
	Composing,
	Composed,
	Cancelled,
}

@(private, default_calling_convention = "c")
foreign xkbcommon {
	xkb_context_new :: proc(flags: c.int) -> ^xkb_context ---
	xkb_context_unref :: proc(ctx: ^xkb_context) ---
	xkb_keymap_new_from_buffer :: proc(ctx: ^xkb_context, buffer: [^]u8, length: c.size_t, format, flags: c.int) -> ^xkb_keymap ---
	xkb_keymap_unref :: proc(keymap: ^xkb_keymap) ---
	xkb_keymap_num_layouts :: proc(keymap: ^xkb_keymap) -> u32 ---
	xkb_keymap_key_repeats :: proc(keymap: ^xkb_keymap, key: u32) -> c.int ---
	xkb_keymap_key_get_syms_by_level :: proc(keymap: ^xkb_keymap, key, layout, level: u32, syms: ^[^]u32) -> c.int ---
	xkb_state_new :: proc(keymap: ^xkb_keymap) -> ^xkb_state ---
	xkb_state_unref :: proc(state: ^xkb_state) ---
	xkb_state_update_mask :: proc(state: ^xkb_state, depressed_mods, latched_mods, locked_mods, depressed_layout, latched_layout, locked_layout: u32) -> c.int ---
	xkb_state_key_get_layout :: proc(state: ^xkb_state, key: u32) -> u32 ---
	xkb_state_key_get_one_sym :: proc(state: ^xkb_state, key: u32) -> u32 ---
	xkb_state_key_get_utf8 :: proc(state: ^xkb_state, key: u32, buffer: [^]u8, size: c.size_t) -> c.int ---
	xkb_state_mod_name_is_active :: proc(state: ^xkb_state, name: cstring, type: c.int) -> c.int ---
	xkb_compose_table_new_from_locale :: proc(ctx: ^xkb_context, locale: cstring, flags: c.int) -> ^xkb_compose_table ---
	xkb_compose_table_unref :: proc(table: ^xkb_compose_table) ---
	xkb_compose_state_new :: proc(table: ^xkb_compose_table, flags: c.int) -> ^xkb_compose_state ---
	xkb_compose_state_unref :: proc(state: ^xkb_compose_state) ---
	xkb_compose_state_reset :: proc(state: ^xkb_compose_state) ---
	xkb_compose_state_feed :: proc(state: ^xkb_compose_state, sym: u32) -> xkb_compose_feed_result ---
	xkb_compose_state_get_status :: proc(state: ^xkb_compose_state) -> xkb_compose_status ---
	xkb_compose_state_get_utf8 :: proc(state: ^xkb_compose_state, buffer: [^]u8, size: c.size_t) -> c.int ---
}
