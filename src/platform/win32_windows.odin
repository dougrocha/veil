#+build windows
package platform

import win "core:sys/windows"

foreign import user32 "system:User32.lib"
foreign import imm32 "system:Imm32.lib"

@(private)
HIMC :: distinct rawptr

@(private)
CANDIDATEFORM :: struct {
	dwIndex:      win.DWORD,
	dwStyle:      win.DWORD,
	ptCurrentPos: win.POINT,
	rcArea:       win.RECT,
}

@(private)
COMPOSITIONFORM :: struct {
	dwStyle:      win.DWORD,
	ptCurrentPos: win.POINT,
	rcArea:       win.RECT,
}

@(private)
MWMO_INPUTAVAILABLE :: 0x0004
@(private)
WAIT_TIMEOUT :: 258
@(private)
INFINITE :: 0xFFFF_FFFF
@(private)
IACE_DEFAULT :: 0x0010
@(private)
GCS_COMPSTR :: 0x0008
@(private)
GCS_COMPATTR :: 0x0010
@(private)
GCS_CURSORPOS :: 0x0080
NI_COMPOSITIONSTR :: 0x0015
CPS_CANCEL :: 0x0004
@(private)
GCS_RESULTSTR :: 0x0800
@(private)
ISC_SHOWUICOMPOSITIONWINDOW :: 0x8000_0000
@(private)
ATTR_TARGET_CONVERTED :: 1
@(private)
ATTR_TARGET_NOTCONVERTED :: 3
@(private)
CFS_POINT :: 0x0002
@(private)
CFS_EXCLUDE :: 0x0080
@(private)
DWMWCP_ROUND :: 2
@(private)
MA_NOACTIVATE :: 3
@(private)
VK_PROCESSKEY :: 0xE5
@(private)
WPF_RESTORETOMAXIMIZED :: 0x0002
@(private)
ABM_GETAUTOHIDEBAREX :: 0x000B
@(private)
AUTOHIDE_REVEAL :: 2
@(private)
ICON_SMALL :: 0
@(private)
ICON_BIG :: 1

@(default_calling_convention = "system")
@(private)
foreign user32 {
	MsgWaitForMultipleObjectsEx :: proc(count: u32, handles: [^]win.HANDLE, ms, wake_mask, flags: u32) -> u32 ---
	GetMessageTime :: proc() -> win.LONG ---
	GetCaretBlinkTime :: proc() -> win.UINT ---
	GetDoubleClickTime :: proc() -> win.UINT ---
}

@(default_calling_convention = "system")
@(private)
foreign imm32 {
	ImmGetContext :: proc(hwnd: win.HWND) -> HIMC ---
	ImmNotifyIME :: proc(himc: HIMC, action, index, value: win.DWORD) -> win.BOOL ---
	ImmReleaseContext :: proc(hwnd: win.HWND, himc: HIMC) -> win.BOOL ---
	ImmAssociateContextEx :: proc(hwnd: win.HWND, himc: HIMC, flags: win.DWORD) -> win.BOOL ---
	ImmGetCompositionStringW :: proc(himc: HIMC, index: win.DWORD, buf: rawptr, len: win.DWORD) -> win.LONG ---
	ImmSetCandidateWindow :: proc(himc: HIMC, form: ^CANDIDATEFORM) -> win.BOOL ---
	ImmGetCandidateWindow :: proc(himc: HIMC, index: win.DWORD, form: ^CANDIDATEFORM) -> win.BOOL ---
	ImmSetCompositionWindow :: proc(himc: HIMC, form: ^COMPOSITIONFORM) -> win.BOOL ---
}
