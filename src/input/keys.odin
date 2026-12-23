package input

import "core:fmt"
import "core:strings"

Key :: enum u16 {
	None         = 0x00,
	Backspace    = 0x08,
	Tab          = 0x09,
	Clear        = 0x0C,
	Enter        = 0x0D,
	Shift        = 0x10,
	Ctrl         = 0x11,
	Alt          = 0x12,
	Pause        = 0x13,
	Caps_Lock    = 0x14,
	Escape       = 0x1B,
	Space        = 0x20,
	Page_Up      = 0x21,
	Page_Down    = 0x22,
	End          = 0x23,
	Home         = 0x24,
	Left         = 0x25,
	Up           = 0x26,
	Right        = 0x27,
	Down         = 0x28,
	Print_Screen = 0x2C,
	Insert       = 0x2D,
	Delete       = 0x2E,
	N0           = 0x30,
	N1           = 0x31,
	N2           = 0x32,
	N3           = 0x33,
	N4           = 0x34,
	N5           = 0x35,
	N6           = 0x36,
	N7           = 0x37,
	N8           = 0x38,
	N9           = 0x39,
	A            = 0x41,
	B            = 0x42,
	C            = 0x43,
	D            = 0x44,
	E            = 0x45,
	F            = 0x46,
	G            = 0x47,
	H            = 0x48,
	I            = 0x49,
	J            = 0x4A,
	K            = 0x4B,
	L            = 0x4C,
	M            = 0x4D,
	N            = 0x4E,
	O            = 0x4F,
	P            = 0x50,
	Q            = 0x51,
	R            = 0x52,
	S            = 0x53,
	T            = 0x54,
	U            = 0x55,
	V            = 0x56,
	W            = 0x57,
	X            = 0x58,
	Y            = 0x59,
	Z            = 0x5A,
	Left_Win     = 0x5B,
	Right_Win    = 0x5C,
	Menu         = 0x5D,
	Pad_0        = 0x60,
	Pad_1        = 0x61,
	Pad_2        = 0x62,
	Pad_3        = 0x63,
	Pad_4        = 0x64,
	Pad_5        = 0x65,
	Pad_6        = 0x66,
	Pad_7        = 0x67,
	Pad_8        = 0x68,
	Pad_9        = 0x69,
	Pad_Multiply = 0x6A,
	Pad_Add      = 0x6B,
	Pad_Subtract = 0x6D,
	Pad_Decimal  = 0x6E,
	Pad_Divide   = 0x6F,
	F1           = 0x70,
	F2           = 0x71,
	F3           = 0x72,
	F4           = 0x73,
	F5           = 0x74,
	F6           = 0x75,
	F7           = 0x76,
	F8           = 0x77,
	F9           = 0x78,
	F10          = 0x79,
	F11          = 0x7A,
	F12          = 0x7B,
	F13          = 0x7C,
	F14          = 0x7D,
	F15          = 0x7E,
	F16          = 0x7F,
	F17          = 0x80,
	F18          = 0x81,
	F19          = 0x82,
	F20          = 0x83,
	F21          = 0x84,
	F22          = 0x85,
	F23          = 0x86,
	F24          = 0x87,
	Num_Lock     = 0x90,
	Scroll_Lock  = 0x91,
	Semicolon    = 0xBA,
	Equals       = 0xBB,
	Comma        = 0xBC,
	Minus        = 0xBD,
	Period       = 0xBE,
	Slash        = 0xBF,
	Grave        = 0xC0,
	Left_Bracket = 0xDB,
	Backslash    = 0xDC,
	Right_Bracket = 0xDD,
	Quote        = 0xDE,
}

// The values are Windows' virtual-key codes.
#assert(u16(Key.A) == 0x41 && u16(Key.Quote) == 0xDE && u16(Key.F24) == 0x87)

Key_Combo :: struct {
	key:  Key,
	mods: Mods,
}

// What the key with the Windows logo is called here.
WIN_NAME :: "Super" when ODIN_OS == .Linux else "Win"

key_is_modifier :: proc(key: Key) -> bool {
	#partial switch key {
	case .Shift, .Ctrl, .Alt, .Left_Win, .Right_Win:
		return true
	}
	return false
}

key_name :: proc(key: Key) -> string {
	#partial switch key {
	case .Backspace:
		return "Backspace"
	case .Tab:
		return "Tab"
	case .Enter:
		return "Enter"
	case .Escape:
		return "Esc"
	case .Space:
		return "Space"
	case .Page_Up:
		return "PgUp"
	case .Page_Down:
		return "PgDn"
	case .End:
		return "End"
	case .Home:
		return "Home"
	case .Left:
		return "←"
	case .Up:
		return "↑"
	case .Right:
		return "→"
	case .Down:
		return "↓"
	case .Insert:
		return "Ins"
	case .Delete:
		return "Del"
	case .Pause:
		return "Pause"
	case .Print_Screen:
		return "PrtSc"
	case .Semicolon:
		return ";"
	case .Equals:
		return "="
	case .Comma:
		return ","
	case .Minus:
		return "-"
	case .Period:
		return "."
	case .Slash:
		return "/"
	case .Grave:
		return "`"
	case .Left_Bracket:
		return "["
	case .Backslash:
		return "\\"
	case .Right_Bracket:
		return "]"
	case .Quote:
		return "'"
	case .Pad_Multiply:
		return "Num *"
	case .Pad_Add:
		return "Num +"
	case .Pad_Subtract:
		return "Num -"
	case .Pad_Decimal:
		return "Num ."
	case .Pad_Divide:
		return "Num /"
	}
	switch u16(key) {
	case u16(Key.N0) ..= u16(Key.N9), u16(Key.A) ..= u16(Key.Z):
		return KEY_GLYPHS[u16(key) - u16(Key.N0)]
	case u16(Key.Pad_0) ..= u16(Key.Pad_9):
		return PAD_NAMES[u16(key) - u16(Key.Pad_0)]
	case u16(Key.F1) ..= u16(Key.F24):
		return F_NAMES[u16(key) - u16(Key.F1)]
	}
	return ""
}

key_label :: proc(combo: Key_Combo, allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	if .Ctrl in combo.mods do strings.write_string(&b, "Ctrl+")
	if .Alt in combo.mods do strings.write_string(&b, "Alt+")
	if .Shift in combo.mods do strings.write_string(&b, "Shift+")
	if .Win in combo.mods do strings.write_string(&b, WIN_NAME + "+")
	name := key_name(combo.key)
	if name == "" do name = fmt.tprintf("Key %02X", u16(combo.key))
	strings.write_string(&b, name)
	return strings.to_string(b)
}

@(private = "file")
KEY_GLYPHS := [?]string {
	"0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
	"", "", "", "", "", "", "",
	"A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M",
	"N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z",
}

@(private = "file")
PAD_NAMES := [?]string{"Num 0", "Num 1", "Num 2", "Num 3", "Num 4", "Num 5", "Num 6", "Num 7", "Num 8", "Num 9"}

@(private = "file")
F_NAMES := [?]string {
	"F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
	"F13", "F14", "F15", "F16", "F17", "F18", "F19", "F20", "F21", "F22", "F23", "F24",
}
