#+build linux
package xkbcommon

import "core:c"

// The system's libxkbcommon, only what the keyboard uses.
// TODO: split out on Windows, never linked or run. Run `just check` on Linux, which tests src/platform.
foreign import xkbcommon "system:xkbcommon"

Context :: struct {}
keymap :: struct {}
state :: struct {}
compose_table :: struct {}
compose_state :: struct {}

KEYMAP_FORMAT_TEXT_V1 :: 1
STATE_MODS_EFFECTIVE :: 1 << 3

compose_feed_result :: enum c.int {
	Ignored,
	Accepted,
}

compose_status :: enum c.int {
	Nothing,
	Composing,
	Composed,
	Cancelled,
}

@(default_calling_convention = "c", link_prefix = "xkb_")
foreign xkbcommon {
	context_new :: proc(flags: c.int) -> ^Context ---
	context_unref :: proc(ctx: ^Context) ---
	keymap_new_from_buffer :: proc(ctx: ^Context, buffer: [^]u8, length: c.size_t, format, flags: c.int) -> ^keymap ---
	keymap_unref :: proc(keymap: ^keymap) ---
	keymap_num_layouts :: proc(keymap: ^keymap) -> u32 ---
	keymap_key_repeats :: proc(keymap: ^keymap, key: u32) -> c.int ---
	keymap_key_get_syms_by_level :: proc(keymap: ^keymap, key, layout, level: u32, syms: ^[^]u32) -> c.int ---
	state_new :: proc(keymap: ^keymap) -> ^state ---
	state_unref :: proc(state: ^state) ---
	state_update_mask :: proc(state: ^state, depressed_mods, latched_mods, locked_mods, depressed_layout, latched_layout, locked_layout: u32) -> c.int ---
	state_key_get_layout :: proc(state: ^state, key: u32) -> u32 ---
	state_key_get_one_sym :: proc(state: ^state, key: u32) -> u32 ---
	state_key_get_utf8 :: proc(state: ^state, key: u32, buffer: [^]u8, size: c.size_t) -> c.int ---
	state_mod_name_is_active :: proc(state: ^state, name: cstring, type: c.int) -> c.int ---
	compose_table_new_from_locale :: proc(ctx: ^Context, locale: cstring, flags: c.int) -> ^compose_table ---
	compose_table_unref :: proc(table: ^compose_table) ---
	compose_state_new :: proc(table: ^compose_table, flags: c.int) -> ^compose_state ---
	compose_state_unref :: proc(state: ^compose_state) ---
	compose_state_reset :: proc(state: ^compose_state) ---
	compose_state_feed :: proc(state: ^compose_state, sym: u32) -> compose_feed_result ---
	compose_state_get_status :: proc(state: ^compose_state) -> compose_status ---
	compose_state_get_utf8 :: proc(state: ^compose_state, buffer: [^]u8, size: c.size_t) -> c.int ---
}
