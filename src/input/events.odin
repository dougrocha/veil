package input

Mod :: enum u8 {
	Ctrl,
	Shift,
	Alt,
	Win,
}

Mods :: bit_set[Mod;u8]

Mouse_Button :: enum u8 {
	Left,
	Right,
	Middle,
	X1,
	X2,
}

Key_Event :: struct {
	key:    Key,
	scan:   u16,
	mods:   Mods,
	down:   bool,
	repeat: bool,
}

Mouse_Event :: struct {
	pos:    [2]f32,
	button: Mouse_Button,
	down:   bool,
	clicks: u8,
	mods:   Mods,
}

Mouse_Move :: struct {
	pos:  [2]f32,
	mods: Mods,
}

Mouse_Leave :: struct {}

Wheel_Unit :: enum u8 {
	Notches,
	Pixels,
}

Wheel_Event :: struct {
	pos:     [2]f32,
	delta:   [2]f32,
	unit:    Wheel_Unit,
	stop:    bool, // a touchpad's fingers lifted
	precise: bool,
	mods:    Mods,
}

Text_Event :: struct {
	text: string,
}

Ime_Phase :: enum u8 {
	Begin,
	Update,
	End,
}

Ime_Event :: struct {
	phase:  Ime_Phase,
	text:   string,
	cursor: int,
	target: [2]int,
}

Focus_Event :: struct {
	focused: bool,
}

Drop_Phase :: enum u8 {
	Enter,
	Over,
	Leave,
	Drop,
}

Drop_Format :: enum u8 {
	Files,
	Url,
	Image,
	Text,
}

Drop_Formats :: bit_set[Drop_Format;u8]

Drop_Event :: struct {
	phase:   Drop_Phase,
	pos:     [2]f32,
	formats: Drop_Formats,
}

Resize_Event :: struct {
	size:      [2]i32,
	maximized: bool,
	minimized: bool,
}

Scale_Event :: struct {
	dpi:   u32,
	scale: f32,
}

Look :: struct {
	dark:            bool,
	accent:          [4]u8,
	reduce_motion:   bool,
	cleartype:       bool,
	caret_blink_ms:  u32,
	double_click_ms: u32,
}

Theme_Event :: struct {
	look: Look,
}

Close_Event :: struct {}

Event :: union {
	Key_Event,
	Mouse_Event,
	Mouse_Move,
	Mouse_Leave,
	Wheel_Event,
	Text_Event,
	Ime_Event,
	Focus_Event,
	Drop_Event,
	Resize_Event,
	Scale_Event,
	Theme_Event,
	Close_Event,
}

Cursor :: enum u8 {
	Arrow,
	IBeam,
	Hand,
	Resize_EW,
	Resize_NS,
	Resize_NWSE,
	Resize_NESW,
	Move,
	Wait,
	Progress,
	Not_Allowed,
	Crosshair,
	Hidden,
}
