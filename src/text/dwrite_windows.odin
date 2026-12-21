package text

import "core:math"
import "core:slice"
import win "core:sys/windows"

foreign import dwrite "system:dwrite.lib"

@(default_calling_convention = "system")
foreign dwrite {
	DWriteCreateFactory :: proc(factoryType: DWRITE_FACTORY_TYPE, iid: ^win.GUID, factory: ^rawptr) -> win.HRESULT ---
}

DWRITE_E_NOCOLOR :: win.HRESULT(-0x7767AFF4)
DWRITE_E_NOFONT :: win.HRESULT(-0x7767AFFE)

DWRITE_FACTORY_TYPE :: enum u32 {
	SHARED,
	ISOLATED,
}

DWRITE_FONT_WEIGHT :: distinct u32

DWRITE_FONT_STRETCH :: enum u32 {
	UNDEFINED,
	ULTRA_CONDENSED,
	EXTRA_CONDENSED,
	CONDENSED,
	SEMI_CONDENSED,
	NORMAL,
	SEMI_EXPANDED,
	EXPANDED,
	EXTRA_EXPANDED,
	ULTRA_EXPANDED,
}

DWRITE_FONT_STYLE :: enum u32 {
	NORMAL,
	OBLIQUE,
	ITALIC,
}

DWRITE_FONT_SIMULATION :: enum u32 {
	BOLD,
	OBLIQUE,
}

DWRITE_FONT_SIMULATIONS :: distinct bit_set[DWRITE_FONT_SIMULATION;u32]

DWRITE_FONT_FACE_TYPE :: enum u32 {
	CFF,
	TRUETYPE,
	OPENTYPE_COLLECTION,
	TYPE1,
	VECTOR,
	BITMAP,
	UNKNOWN,
	RAW_CFF,
}

DWRITE_FONT_FILE_TYPE :: enum u32 {
	UNKNOWN,
	CFF,
	TRUETYPE,
	OPENTYPE_COLLECTION,
	TYPE1_PFM,
	TYPE1_PFB,
	VECTOR,
	BITMAP,
}

DWRITE_RENDERING_MODE :: enum u32 {
	DEFAULT,
	ALIASED,
	GDI_CLASSIC,
	GDI_NATURAL,
	NATURAL,
	NATURAL_SYMMETRIC,
	OUTLINE,
}

DWRITE_MEASURING_MODE :: enum u32 {
	NATURAL,
	GDI_CLASSIC,
	GDI_NATURAL,
}

DWRITE_TEXTURE_TYPE :: enum u32 {
	ALIASED_1x1,
	CLEARTYPE_3x1,
}

DWRITE_PIXEL_GEOMETRY :: enum u32 {
	FLAT,
	RGB,
	BGR,
}

DWRITE_GRID_FIT_MODE :: enum u32 {
	DEFAULT,
	DISABLED,
	ENABLED,
}

DWRITE_TEXT_ANTIALIAS_MODE :: enum u32 {
	CLEARTYPE,
	GRAYSCALE,
}

DWRITE_OUTLINE_THRESHOLD :: enum u32 {
	ANTIALIASED,
	ALIASED,
}

DWRITE_NUMBER_SUBSTITUTION_METHOD :: enum u32 {
	FROM_CULTURE,
	CONTEXTUAL,
	NONE,
	NATIONAL,
	TRADITIONAL,
}

DWRITE_INFORMATIONAL_STRING_ID :: enum u32 {
	NONE,
	COPYRIGHT_NOTICE,
	VERSION_STRINGS,
	TRADEMARK,
	MANUFACTURER,
	DESIGNER,
	DESIGNER_URL,
	DESCRIPTION,
	FONT_VENDOR_URL,
	LICENSE_DESCRIPTION,
	LICENSE_INFO_URL,
	WIN32_FAMILY_NAMES,
	WIN32_SUBFAMILY_NAMES,
	TYPOGRAPHIC_FAMILY_NAMES,
	TYPOGRAPHIC_SUBFAMILY_NAMES,
	SAMPLE_TEXT,
	FULL_NAME,
	POSTSCRIPT_NAME,
	POSTSCRIPT_CID_NAME,
	WEIGHT_STRETCH_STYLE_FAMILY_NAME,
	DESIGN_SCRIPT_LANGUAGE_TAG,
	SUPPORTED_SCRIPT_LANGUAGE_TAG,
}

DWRITE_NO_PALETTE_INDEX :: 0xFFFF

DWRITE_FOREGROUND_LAYER_COLOR :: DWRITE_COLOR_F{0, 0, 0, 1}

DWRITE_FONT_METRICS :: struct {
	designUnitsPerEm:       u16,
	ascent:                 u16,
	descent:                u16,
	lineGap:                i16,
	capHeight:              u16,
	xHeight:                u16,
	underlinePosition:      i16,
	underlineThickness:     u16,
	strikethroughPosition:  i16,
	strikethroughThickness: u16,
}

DWRITE_FONT_METRICS1 :: struct {
	using metrics:         DWRITE_FONT_METRICS,
	glyphBoxLeft:          i16,
	glyphBoxTop:           i16,
	glyphBoxRight:         i16,
	glyphBoxBottom:        i16,
	subscriptPositionX:    i16,
	subscriptPositionY:    i16,
	subscriptSizeX:        i16,
	subscriptSizeY:        i16,
	superscriptPositionX:  i16,
	superscriptPositionY:  i16,
	superscriptSizeX:      i16,
	superscriptSizeY:      i16,
	hasTypographicMetrics: win.BOOL,
}

DWRITE_GLYPH_METRICS :: struct {
	leftSideBearing:   i32,
	advanceWidth:      u32,
	rightSideBearing:  i32,
	topSideBearing:    i32,
	advanceHeight:     u32,
	bottomSideBearing: i32,
	verticalOriginY:   i32,
}

DWRITE_GLYPH_OFFSET :: struct {
	advanceOffset:  f32,
	ascenderOffset: f32,
}

DWRITE_MATRIX :: struct {
	m11, m12, m21, m22, dx, dy: f32,
}

DWRITE_GLYPH_RUN :: struct {
	fontFace:      ^IDWriteFontFace,
	fontEmSize:    f32,
	glyphCount:    u32,
	glyphIndices:  [^]u16,
	glyphAdvances: [^]f32,
	glyphOffsets:  [^]DWRITE_GLYPH_OFFSET,
	isSideways:    win.BOOL,
	bidiLevel:     u32,
}

DWRITE_GLYPH_RUN_DESCRIPTION :: struct {
	localeName:   win.wstring,
	text:         [^]u16,
	stringLength: u32,
	clusterMap:   [^]u16,
	textPosition: u32,
}

DWRITE_COLOR_F :: struct {
	r, g, b, a: f32,
}

DWRITE_COLOR_GLYPH_RUN :: struct {
	glyphRun:            DWRITE_GLYPH_RUN,
	glyphRunDescription: ^DWRITE_GLYPH_RUN_DESCRIPTION,
	baselineOriginX:     f32,
	baselineOriginY:     f32,
	runColor:            DWRITE_COLOR_F,
	paletteIndex:        u16,
}

DWRITE_CARET_METRICS :: struct {
	slopeRise: i16,
	slopeRun:  i16,
	offset:    i16,
}

DWRITE_UNICODE_RANGE :: struct {
	first, last: u32,
}

@(rodata)
IID_IDWriteFactory := win.GUID{0xb859ee5a, 0xd838, 0x4b5b, {0xa2, 0xe8, 0x1a, 0xdc, 0x7d, 0x93, 0xdb, 0x48}}
@(rodata)
IID_IDWriteFactory1 := win.GUID{0x30572f99, 0xdac6, 0x41db, {0xa1, 0x6e, 0x04, 0x86, 0x30, 0x7e, 0x60, 0x6a}}
@(rodata)
IID_IDWriteFactory2 := win.GUID{0x0439fc60, 0xca44, 0x4994, {0x8d, 0xee, 0x3a, 0x9a, 0xf7, 0xb7, 0x32, 0xec}}
@(rodata)
IID_IDWriteFontFace := win.GUID{0x5f49804d, 0x7024, 0x4d43, {0xbf, 0xa9, 0xd2, 0x59, 0x84, 0xf5, 0x38, 0x49}}
@(rodata)
IID_IDWriteFontFace1 := win.GUID{0xa71efdb4, 0x9fdb, 0x4838, {0xad, 0x90, 0xcf, 0xc3, 0xbe, 0x8c, 0x3d, 0xaf}}
@(rodata)
IID_IDWriteFontFace2 := win.GUID{0xd8b768ff, 0x64bc, 0x4e66, {0x98, 0x2b, 0xec, 0x8e, 0x87, 0xf6, 0x93, 0xf7}}
@(rodata)
IID_IDWriteLocalFontFileLoader := win.GUID{0xb2d9f3ec, 0xc9fe, 0x4a11, {0xa2, 0xec, 0xd8, 0x62, 0x08, 0xf7, 0xc0, 0xa2}}
@(rodata)
IID_IDWriteRenderingParams1 := win.GUID{0x94413cf4, 0xa6fc, 0x4248, {0x8b, 0x50, 0x66, 0x74, 0x34, 0x8f, 0xca, 0xd3}}
@(rodata)
IID_IDWriteRenderingParams2 := win.GUID{0xf9d711c3, 0x9777, 0x40ae, {0x87, 0xe8, 0x3e, 0x5a, 0xf9, 0xbf, 0x09, 0x48}}

IDWriteFactory :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFactoryVtbl,
}
IDWriteFactoryVtbl :: struct {
	using IUnknownVtbl:             win.IUnknownVtbl,
	GetSystemFontCollection:        proc "system" (
		this: ^IDWriteFactory,
		fontCollection: ^^IDWriteFontCollection,
		checkForUpdates: win.BOOL,
	) -> win.HRESULT,
	CreateCustomFontCollection:     proc "system" (
		this: ^IDWriteFactory,
		collectionLoader: ^IDWriteFontCollectionLoader,
		collectionKey: rawptr,
		collectionKeySize: u32,
		fontCollection: ^^IDWriteFontCollection,
	) -> win.HRESULT,
	RegisterFontCollectionLoader:   proc "system" (
		this: ^IDWriteFactory,
		fontCollectionLoader: ^IDWriteFontCollectionLoader,
	) -> win.HRESULT,
	UnregisterFontCollectionLoader: proc "system" (
		this: ^IDWriteFactory,
		fontCollectionLoader: ^IDWriteFontCollectionLoader,
	) -> win.HRESULT,
	CreateFontFileReference:        proc "system" (
		this: ^IDWriteFactory,
		filePath: win.wstring,
		lastWriteTime: ^win.FILETIME,
		fontFile: ^^IDWriteFontFile,
	) -> win.HRESULT,
	CreateCustomFontFileReference:  proc "system" (
		this: ^IDWriteFactory,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		fontFileLoader: ^IDWriteFontFileLoader,
		fontFile: ^^IDWriteFontFile,
	) -> win.HRESULT,
	CreateFontFace:                 proc "system" (
		this: ^IDWriteFactory,
		fontFaceType: DWRITE_FONT_FACE_TYPE,
		numberOfFiles: u32,
		fontFiles: [^]^IDWriteFontFile,
		faceIndex: u32,
		fontFaceSimulationFlags: DWRITE_FONT_SIMULATIONS,
		fontFace: ^^IDWriteFontFace,
	) -> win.HRESULT,
	CreateRenderingParams:          proc "system" (
		this: ^IDWriteFactory,
		renderingParams: ^^IDWriteRenderingParams,
	) -> win.HRESULT,
	CreateMonitorRenderingParams:   proc "system" (
		this: ^IDWriteFactory,
		monitor: win.HMONITOR,
		renderingParams: ^^IDWriteRenderingParams,
	) -> win.HRESULT,
	CreateCustomRenderingParams:    proc "system" (
		this: ^IDWriteFactory,
		gamma: f32,
		enhancedContrast: f32,
		clearTypeLevel: f32,
		pixelGeometry: DWRITE_PIXEL_GEOMETRY,
		renderingMode: DWRITE_RENDERING_MODE,
		renderingParams: ^^IDWriteRenderingParams,
	) -> win.HRESULT,
	RegisterFontFileLoader:         proc "system" (
		this: ^IDWriteFactory,
		fontFileLoader: ^IDWriteFontFileLoader,
	) -> win.HRESULT,
	UnregisterFontFileLoader:       proc "system" (
		this: ^IDWriteFactory,
		fontFileLoader: ^IDWriteFontFileLoader,
	) -> win.HRESULT,
	CreateTextFormat:               proc "system" (
		this: ^IDWriteFactory,
		fontFamilyName: win.wstring,
		fontCollection: ^IDWriteFontCollection,
		fontWeight: DWRITE_FONT_WEIGHT,
		fontStyle: DWRITE_FONT_STYLE,
		fontStretch: DWRITE_FONT_STRETCH,
		fontSize: f32,
		localeName: win.wstring,
		textFormat: ^^IDWriteTextFormat,
	) -> win.HRESULT,
	CreateTypography:               proc "system" (
		this: ^IDWriteFactory,
		typography: ^^IDWriteTypography,
	) -> win.HRESULT,
	GetGdiInterop:                  proc "system" (
		this: ^IDWriteFactory,
		gdiInterop: ^^IDWriteGdiInterop,
	) -> win.HRESULT,
	CreateTextLayout:               proc "system" (
		this: ^IDWriteFactory,
		text: [^]u16,
		stringLength: u32,
		textFormat: ^IDWriteTextFormat,
		maxWidth: f32,
		maxHeight: f32,
		textLayout: ^^IDWriteTextLayout,
	) -> win.HRESULT,
	CreateGdiCompatibleTextLayout:  proc "system" (
		this: ^IDWriteFactory,
		text: [^]u16,
		stringLength: u32,
		textFormat: ^IDWriteTextFormat,
		layoutWidth: f32,
		layoutHeight: f32,
		pixelsPerDip: f32,
		transform: ^DWRITE_MATRIX,
		useGdiNatural: win.BOOL,
		textLayout: ^^IDWriteTextLayout,
	) -> win.HRESULT,
	CreateEllipsisTrimmingSign:     proc "system" (
		this: ^IDWriteFactory,
		textFormat: ^IDWriteTextFormat,
		trimmingSign: ^^IDWriteInlineObject,
	) -> win.HRESULT,
	CreateTextAnalyzer:             proc "system" (
		this: ^IDWriteFactory,
		textAnalyzer: ^^IDWriteTextAnalyzer,
	) -> win.HRESULT,
	CreateNumberSubstitution:       proc "system" (
		this: ^IDWriteFactory,
		substitutionMethod: DWRITE_NUMBER_SUBSTITUTION_METHOD,
		localeName: win.wstring,
		ignoreUserOverride: win.BOOL,
		numberSubstitution: ^^IDWriteNumberSubstitution,
	) -> win.HRESULT,
	CreateGlyphRunAnalysis:         proc "system" (
		this: ^IDWriteFactory,
		glyphRun: ^DWRITE_GLYPH_RUN,
		pixelsPerDip: f32,
		transform: ^DWRITE_MATRIX,
		renderingMode: DWRITE_RENDERING_MODE,
		measuringMode: DWRITE_MEASURING_MODE,
		baselineOriginX: f32,
		baselineOriginY: f32,
		glyphRunAnalysis: ^^IDWriteGlyphRunAnalysis,
	) -> win.HRESULT,
}

IDWriteFactory1 :: struct #raw_union {
	#subtype IDWriteFactory: IDWriteFactory,
	using Vtbl:              ^IDWriteFactory1Vtbl,
}
IDWriteFactory1Vtbl :: struct {
	using IDWriteFactoryVtbl:     IDWriteFactoryVtbl,
	GetEudcFontCollection:        proc "system" (
		this: ^IDWriteFactory1,
		fontCollection: ^^IDWriteFontCollection,
		checkForUpdates: win.BOOL,
	) -> win.HRESULT,
	CreateCustomRenderingParams1: proc "system" (
		this: ^IDWriteFactory1,
		gamma: f32,
		enhancedContrast: f32,
		enhancedContrastGrayscale: f32,
		clearTypeLevel: f32,
		pixelGeometry: DWRITE_PIXEL_GEOMETRY,
		renderingMode: DWRITE_RENDERING_MODE,
		renderingParams: ^^IDWriteRenderingParams1,
	) -> win.HRESULT,
}

IDWriteFactory2 :: struct #raw_union {
	#subtype IDWriteFactory1: IDWriteFactory1,
	using Vtbl:               ^IDWriteFactory2Vtbl,
}
IDWriteFactory2Vtbl :: struct {
	using IDWriteFactory1Vtbl:    IDWriteFactory1Vtbl,
	GetSystemFontFallback:        proc "system" (
		this: ^IDWriteFactory2,
		fontFallback: ^^IDWriteFontFallback,
	) -> win.HRESULT,
	CreateFontFallbackBuilder:    proc "system" (
		this: ^IDWriteFactory2,
		fontFallbackBuilder: ^^IDWriteFontFallbackBuilder,
	) -> win.HRESULT,
	TranslateColorGlyphRun:       proc "system" (
		this: ^IDWriteFactory2,
		baselineOriginX: f32,
		baselineOriginY: f32,
		glyphRun: ^DWRITE_GLYPH_RUN,
		glyphRunDescription: ^DWRITE_GLYPH_RUN_DESCRIPTION,
		measuringMode: DWRITE_MEASURING_MODE,
		worldToDeviceTransform: ^DWRITE_MATRIX,
		colorPaletteIndex: u32,
		colorLayers: ^^IDWriteColorGlyphRunEnumerator,
	) -> win.HRESULT,
	CreateCustomRenderingParams2: proc "system" (
		this: ^IDWriteFactory2,
		gamma: f32,
		enhancedContrast: f32,
		grayscaleEnhancedContrast: f32,
		clearTypeLevel: f32,
		pixelGeometry: DWRITE_PIXEL_GEOMETRY,
		renderingMode: DWRITE_RENDERING_MODE,
		gridFitMode: DWRITE_GRID_FIT_MODE,
		renderingParams: ^^IDWriteRenderingParams2,
	) -> win.HRESULT,
	CreateGlyphRunAnalysis2:      proc "system" (
		this: ^IDWriteFactory2,
		glyphRun: ^DWRITE_GLYPH_RUN,
		transform: ^DWRITE_MATRIX,
		renderingMode: DWRITE_RENDERING_MODE,
		measuringMode: DWRITE_MEASURING_MODE,
		gridFitMode: DWRITE_GRID_FIT_MODE,
		antialiasMode: DWRITE_TEXT_ANTIALIAS_MODE,
		baselineOriginX: f32,
		baselineOriginY: f32,
		glyphRunAnalysis: ^^IDWriteGlyphRunAnalysis,
	) -> win.HRESULT,
}

IDWriteFontCollection :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontCollectionVtbl,
}
IDWriteFontCollectionVtbl :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	GetFontFamilyCount:  proc "system" (this: ^IDWriteFontCollection) -> u32,
	GetFontFamily:       proc "system" (
		this: ^IDWriteFontCollection,
		index: u32,
		fontFamily: ^^IDWriteFontFamily,
	) -> win.HRESULT,
	FindFamilyName:      proc "system" (
		this: ^IDWriteFontCollection,
		familyName: win.wstring,
		index: ^u32,
		exists: ^win.BOOL,
	) -> win.HRESULT,
	GetFontFromFontFace: proc "system" (
		this: ^IDWriteFontCollection,
		fontFace: ^IDWriteFontFace,
		font: ^^IDWriteFont,
	) -> win.HRESULT,
}

IDWriteFontList :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontListVtbl,
}
IDWriteFontListVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
	GetFontCollection:  proc "system" (
		this: ^IDWriteFontList,
		fontCollection: ^^IDWriteFontCollection,
	) -> win.HRESULT,
	GetFontCount:       proc "system" (this: ^IDWriteFontList) -> u32,
	GetFont:            proc "system" (this: ^IDWriteFontList, index: u32, font: ^^IDWriteFont) -> win.HRESULT,
}

IDWriteFontFamily :: struct #raw_union {
	#subtype IDWriteFontList: IDWriteFontList,
	using Vtbl:               ^IDWriteFontFamilyVtbl,
}
IDWriteFontFamilyVtbl :: struct {
	using IDWriteFontListVtbl: IDWriteFontListVtbl,
	GetFamilyNames:            proc "system" (
		this: ^IDWriteFontFamily,
		names: ^^IDWriteLocalizedStrings,
	) -> win.HRESULT,
	GetFirstMatchingFont:      proc "system" (
		this: ^IDWriteFontFamily,
		weight: DWRITE_FONT_WEIGHT,
		stretch: DWRITE_FONT_STRETCH,
		style: DWRITE_FONT_STYLE,
		matchingFont: ^^IDWriteFont,
	) -> win.HRESULT,
	GetMatchingFonts:          proc "system" (
		this: ^IDWriteFontFamily,
		weight: DWRITE_FONT_WEIGHT,
		stretch: DWRITE_FONT_STRETCH,
		style: DWRITE_FONT_STYLE,
		matchingFonts: ^^IDWriteFontList,
	) -> win.HRESULT,
}

IDWriteFont :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontVtbl,
}
IDWriteFontVtbl :: struct {
	using IUnknownVtbl:      win.IUnknownVtbl,
	GetFontFamily:           proc "system" (this: ^IDWriteFont, fontFamily: ^^IDWriteFontFamily) -> win.HRESULT,
	GetWeight:               proc "system" (this: ^IDWriteFont) -> DWRITE_FONT_WEIGHT,
	GetStretch:              proc "system" (this: ^IDWriteFont) -> DWRITE_FONT_STRETCH,
	GetStyle:                proc "system" (this: ^IDWriteFont) -> DWRITE_FONT_STYLE,
	IsSymbolFont:            proc "system" (this: ^IDWriteFont) -> win.BOOL,
	GetFaceNames:            proc "system" (this: ^IDWriteFont, names: ^^IDWriteLocalizedStrings) -> win.HRESULT,
	GetInformationalStrings: proc "system" (
		this: ^IDWriteFont,
		informationalStringID: DWRITE_INFORMATIONAL_STRING_ID,
		informationalStrings: ^^IDWriteLocalizedStrings,
		exists: ^win.BOOL,
	) -> win.HRESULT,
	GetSimulations:          proc "system" (this: ^IDWriteFont) -> DWRITE_FONT_SIMULATIONS,
	GetMetrics:              proc "system" (this: ^IDWriteFont, fontMetrics: ^DWRITE_FONT_METRICS),
	HasCharacter:            proc "system" (this: ^IDWriteFont, unicodeValue: u32, exists: ^win.BOOL) -> win.HRESULT,
	CreateFontFace:          proc "system" (this: ^IDWriteFont, fontFace: ^^IDWriteFontFace) -> win.HRESULT,
}

IDWriteFontFace :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontFaceVtbl,
}
IDWriteFontFaceVtbl :: struct {
	using IUnknownVtbl:           win.IUnknownVtbl,
	GetType:                      proc "system" (this: ^IDWriteFontFace) -> DWRITE_FONT_FACE_TYPE,
	GetFiles:                     proc "system" (
		this: ^IDWriteFontFace,
		numberOfFiles: ^u32,
		fontFiles: [^]^IDWriteFontFile,
	) -> win.HRESULT,
	GetIndex:                     proc "system" (this: ^IDWriteFontFace) -> u32,
	GetSimulations:               proc "system" (this: ^IDWriteFontFace) -> DWRITE_FONT_SIMULATIONS,
	IsSymbolFont:                 proc "system" (this: ^IDWriteFontFace) -> win.BOOL,
	GetMetrics:                   proc "system" (this: ^IDWriteFontFace, fontFaceMetrics: ^DWRITE_FONT_METRICS),
	GetGlyphCount:                proc "system" (this: ^IDWriteFontFace) -> u16,
	GetDesignGlyphMetrics:        proc "system" (
		this: ^IDWriteFontFace,
		glyphIndices: [^]u16,
		glyphCount: u32,
		glyphMetrics: [^]DWRITE_GLYPH_METRICS,
		isSideways: win.BOOL,
	) -> win.HRESULT,
	GetGlyphIndices:              proc "system" (
		this: ^IDWriteFontFace,
		codePoints: [^]u32,
		codePointCount: u32,
		glyphIndices: [^]u16,
	) -> win.HRESULT,
	TryGetFontTable:              proc "system" (
		this: ^IDWriteFontFace,
		openTypeTableTag: u32,
		tableData: ^rawptr,
		tableSize: ^u32,
		tableContext: ^rawptr,
		exists: ^win.BOOL,
	) -> win.HRESULT,
	ReleaseFontTable:             proc "system" (this: ^IDWriteFontFace, tableContext: rawptr),
	GetGlyphRunOutline:           proc "system" (
		this: ^IDWriteFontFace,
		emSize: f32,
		glyphIndices: [^]u16,
		glyphAdvances: [^]f32,
		glyphOffsets: [^]DWRITE_GLYPH_OFFSET,
		glyphCount: u32,
		isSideways: win.BOOL,
		isRightToLeft: win.BOOL,
		geometrySink: ^IDWriteGeometrySink,
	) -> win.HRESULT,
	GetRecommendedRenderingMode:  proc "system" (
		this: ^IDWriteFontFace,
		emSize: f32,
		pixelsPerDip: f32,
		measuringMode: DWRITE_MEASURING_MODE,
		renderingParams: ^IDWriteRenderingParams,
		renderingMode: ^DWRITE_RENDERING_MODE,
	) -> win.HRESULT,
	GetGdiCompatibleMetrics:      proc "system" (
		this: ^IDWriteFontFace,
		emSize: f32,
		pixelsPerDip: f32,
		transform: ^DWRITE_MATRIX,
		fontFaceMetrics: ^DWRITE_FONT_METRICS,
	) -> win.HRESULT,
	GetGdiCompatibleGlyphMetrics: proc "system" (
		this: ^IDWriteFontFace,
		emSize: f32,
		pixelsPerDip: f32,
		transform: ^DWRITE_MATRIX,
		useGdiNatural: win.BOOL,
		glyphIndices: [^]u16,
		glyphCount: u32,
		glyphMetrics: [^]DWRITE_GLYPH_METRICS,
		isSideways: win.BOOL,
	) -> win.HRESULT,
}

IDWriteFontFace1 :: struct #raw_union {
	#subtype IDWriteFontFace: IDWriteFontFace,
	using Vtbl:               ^IDWriteFontFace1Vtbl,
}
IDWriteFontFace1Vtbl :: struct {
	using IDWriteFontFaceVtbl:     IDWriteFontFaceVtbl,
	GetMetrics1:                   proc "system" (this: ^IDWriteFontFace1, fontMetrics: ^DWRITE_FONT_METRICS1),
	GetGdiCompatibleMetrics1:      proc "system" (
		this: ^IDWriteFontFace1,
		emSize: f32,
		pixelsPerDip: f32,
		transform: ^DWRITE_MATRIX,
		fontMetrics: ^DWRITE_FONT_METRICS1,
	) -> win.HRESULT,
	GetCaretMetrics:               proc "system" (this: ^IDWriteFontFace1, caretMetrics: ^DWRITE_CARET_METRICS),
	GetUnicodeRanges:              proc "system" (
		this: ^IDWriteFontFace1,
		maxRangeCount: u32,
		unicodeRanges: [^]DWRITE_UNICODE_RANGE,
		actualRangeCount: ^u32,
	) -> win.HRESULT,
	IsMonospacedFont:              proc "system" (this: ^IDWriteFontFace1) -> win.BOOL,
	GetDesignGlyphAdvances:        proc "system" (
		this: ^IDWriteFontFace1,
		glyphCount: u32,
		glyphIndices: [^]u16,
		glyphAdvances: [^]i32,
		isSideways: win.BOOL,
	) -> win.HRESULT,
	GetGdiCompatibleGlyphAdvances: proc "system" (
		this: ^IDWriteFontFace1,
		emSize: f32,
		pixelsPerDip: f32,
		transform: ^DWRITE_MATRIX,
		useGdiNatural: win.BOOL,
		isSideways: win.BOOL,
		glyphCount: u32,
		glyphIndices: [^]u16,
		glyphAdvances: [^]i32,
	) -> win.HRESULT,
	GetKerningPairAdjustments:     proc "system" (
		this: ^IDWriteFontFace1,
		glyphCount: u32,
		glyphIndices: [^]u16,
		glyphAdvanceAdjustments: [^]i32,
	) -> win.HRESULT,
	HasKerningPairs:               proc "system" (this: ^IDWriteFontFace1) -> win.BOOL,
	GetRecommendedRenderingMode1:  proc "system" (
		this: ^IDWriteFontFace1,
		fontEmSize: f32,
		dpiX: f32,
		dpiY: f32,
		transform: ^DWRITE_MATRIX,
		isSideways: win.BOOL,
		outlineThreshold: DWRITE_OUTLINE_THRESHOLD,
		measuringMode: DWRITE_MEASURING_MODE,
		renderingMode: ^DWRITE_RENDERING_MODE,
	) -> win.HRESULT,
	GetVerticalGlyphVariants:      proc "system" (
		this: ^IDWriteFontFace1,
		glyphCount: u32,
		nominalGlyphIndices: [^]u16,
		verticalGlyphIndices: [^]u16,
	) -> win.HRESULT,
	HasVerticalGlyphVariants:      proc "system" (this: ^IDWriteFontFace1) -> win.BOOL,
}

IDWriteFontFace2 :: struct #raw_union {
	#subtype IDWriteFontFace1: IDWriteFontFace1,
	using Vtbl:                ^IDWriteFontFace2Vtbl,
}
IDWriteFontFace2Vtbl :: struct {
	using IDWriteFontFace1Vtbl:   IDWriteFontFace1Vtbl,
	IsColorFont:                  proc "system" (this: ^IDWriteFontFace2) -> win.BOOL,
	GetColorPaletteCount:         proc "system" (this: ^IDWriteFontFace2) -> u32,
	GetPaletteEntryCount:         proc "system" (this: ^IDWriteFontFace2) -> u32,
	GetPaletteEntries:            proc "system" (
		this: ^IDWriteFontFace2,
		colorPaletteIndex: u32,
		firstEntryIndex: u32,
		entryCount: u32,
		paletteEntries: [^]DWRITE_COLOR_F,
	) -> win.HRESULT,
	GetRecommendedRenderingMode2: proc "system" (
		this: ^IDWriteFontFace2,
		fontEmSize: f32,
		dpiX: f32,
		dpiY: f32,
		transform: ^DWRITE_MATRIX,
		isSideways: win.BOOL,
		outlineThreshold: DWRITE_OUTLINE_THRESHOLD,
		measuringMode: DWRITE_MEASURING_MODE,
		renderingParams: ^IDWriteRenderingParams,
		renderingMode: ^DWRITE_RENDERING_MODE,
		gridFitMode: ^DWRITE_GRID_FIT_MODE,
	) -> win.HRESULT,
}

IDWriteFontFile :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontFileVtbl,
}
IDWriteFontFileVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
	GetReferenceKey:    proc "system" (
		this: ^IDWriteFontFile,
		fontFileReferenceKey: ^rawptr,
		fontFileReferenceKeySize: ^u32,
	) -> win.HRESULT,
	GetLoader:          proc "system" (this: ^IDWriteFontFile, fontFileLoader: ^^IDWriteFontFileLoader) -> win.HRESULT,
	Analyze:            proc "system" (
		this: ^IDWriteFontFile,
		isSupportedFontType: ^win.BOOL,
		fontFileType: ^DWRITE_FONT_FILE_TYPE,
		fontFaceType: ^DWRITE_FONT_FACE_TYPE,
		numberOfFaces: ^u32,
	) -> win.HRESULT,
}

IDWriteFontFileLoader :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontFileLoaderVtbl,
}
IDWriteFontFileLoaderVtbl :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	CreateStreamFromKey: proc "system" (
		this: ^IDWriteFontFileLoader,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		fontFileStream: ^^IDWriteFontFileStream,
	) -> win.HRESULT,
}

IDWriteLocalFontFileLoader :: struct #raw_union {
	#subtype IDWriteFontFileLoader: IDWriteFontFileLoader,
	using Vtbl:                     ^IDWriteLocalFontFileLoaderVtbl,
}
IDWriteLocalFontFileLoaderVtbl :: struct {
	using IDWriteFontFileLoaderVtbl: IDWriteFontFileLoaderVtbl,
	GetFilePathLengthFromKey:        proc "system" (
		this: ^IDWriteLocalFontFileLoader,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		filePathLength: ^u32,
	) -> win.HRESULT,
	GetFilePathFromKey:              proc "system" (
		this: ^IDWriteLocalFontFileLoader,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		filePath: [^]u16,
		filePathSize: u32,
	) -> win.HRESULT,
	GetLastWriteTimeFromKey:         proc "system" (
		this: ^IDWriteLocalFontFileLoader,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		lastWriteTime: ^win.FILETIME,
	) -> win.HRESULT,
}

IDWriteLocalizedStrings :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteLocalizedStringsVtbl,
}
IDWriteLocalizedStringsVtbl :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	GetCount:            proc "system" (this: ^IDWriteLocalizedStrings) -> u32,
	FindLocaleName:      proc "system" (
		this: ^IDWriteLocalizedStrings,
		localeName: win.wstring,
		index: ^u32,
		exists: ^win.BOOL,
	) -> win.HRESULT,
	GetLocaleNameLength: proc "system" (this: ^IDWriteLocalizedStrings, index: u32, length: ^u32) -> win.HRESULT,
	GetLocaleName:       proc "system" (
		this: ^IDWriteLocalizedStrings,
		index: u32,
		localeName: [^]u16,
		size: u32,
	) -> win.HRESULT,
	GetStringLength:     proc "system" (this: ^IDWriteLocalizedStrings, index: u32, length: ^u32) -> win.HRESULT,
	GetString:           proc "system" (
		this: ^IDWriteLocalizedStrings,
		index: u32,
		stringBuffer: [^]u16,
		size: u32,
	) -> win.HRESULT,
}

IDWriteRenderingParams :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteRenderingParamsVtbl,
}
IDWriteRenderingParamsVtbl :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	GetGamma:            proc "system" (this: ^IDWriteRenderingParams) -> f32,
	GetEnhancedContrast: proc "system" (this: ^IDWriteRenderingParams) -> f32,
	GetClearTypeLevel:   proc "system" (this: ^IDWriteRenderingParams) -> f32,
	GetPixelGeometry:    proc "system" (this: ^IDWriteRenderingParams) -> DWRITE_PIXEL_GEOMETRY,
	GetRenderingMode:    proc "system" (this: ^IDWriteRenderingParams) -> DWRITE_RENDERING_MODE,
}

IDWriteRenderingParams1 :: struct #raw_union {
	#subtype IDWriteRenderingParams: IDWriteRenderingParams,
	using Vtbl:                      ^IDWriteRenderingParams1Vtbl,
}
IDWriteRenderingParams1Vtbl :: struct {
	using IDWriteRenderingParamsVtbl: IDWriteRenderingParamsVtbl,
	GetGrayscaleEnhancedContrast:     proc "system" (this: ^IDWriteRenderingParams1) -> f32,
}

IDWriteRenderingParams2 :: struct #raw_union {
	#subtype IDWriteRenderingParams1: IDWriteRenderingParams1,
	using Vtbl:                       ^IDWriteRenderingParams2Vtbl,
}
IDWriteRenderingParams2Vtbl :: struct {
	using IDWriteRenderingParams1Vtbl: IDWriteRenderingParams1Vtbl,
	GetGridFitMode:                    proc "system" (this: ^IDWriteRenderingParams2) -> DWRITE_GRID_FIT_MODE,
}

IDWriteGlyphRunAnalysis :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteGlyphRunAnalysisVtbl,
}
IDWriteGlyphRunAnalysisVtbl :: struct {
	using IUnknownVtbl:    win.IUnknownVtbl,
	GetAlphaTextureBounds: proc "system" (
		this: ^IDWriteGlyphRunAnalysis,
		textureType: DWRITE_TEXTURE_TYPE,
		textureBounds: ^win.RECT,
	) -> win.HRESULT,
	CreateAlphaTexture:    proc "system" (
		this: ^IDWriteGlyphRunAnalysis,
		textureType: DWRITE_TEXTURE_TYPE,
		textureBounds: ^win.RECT,
		alphaValues: [^]u8,
		bufferSize: u32,
	) -> win.HRESULT,
	GetAlphaBlendParams:   proc "system" (
		this: ^IDWriteGlyphRunAnalysis,
		renderingParams: ^IDWriteRenderingParams,
		blendGamma: ^f32,
		blendEnhancedContrast: ^f32,
		blendClearTypeLevel: ^f32,
	) -> win.HRESULT,
}

IDWriteColorGlyphRunEnumerator :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteColorGlyphRunEnumeratorVtbl,
}
IDWriteColorGlyphRunEnumeratorVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
	MoveNext:           proc "system" (this: ^IDWriteColorGlyphRunEnumerator, hasRun: ^win.BOOL) -> win.HRESULT,
	GetCurrentRun:      proc "system" (
		this: ^IDWriteColorGlyphRunEnumerator,
		colorGlyphRun: ^^DWRITE_COLOR_GLYPH_RUN,
	) -> win.HRESULT,
}

IDWriteFontCollectionLoader :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontCollectionLoaderVtbl,
}
IDWriteFontCollectionLoaderVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

IDWriteFontFileStream :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontFileStreamVtbl,
}
IDWriteFontFileStreamVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

DWRITE_TEXT_ALIGNMENT :: enum u32 {
	LEADING,
	TRAILING,
	CENTER,
	JUSTIFIED,
}

DWRITE_PARAGRAPH_ALIGNMENT :: enum u32 {
	NEAR,
	FAR,
	CENTER,
}

DWRITE_WORD_WRAPPING :: enum u32 {
	WRAP,
	NO_WRAP,
	EMERGENCY_BREAK,
	WHOLE_WORD,
	CHARACTER,
}

DWRITE_READING_DIRECTION :: enum u32 {
	LEFT_TO_RIGHT,
	RIGHT_TO_LEFT,
	TOP_TO_BOTTOM,
	BOTTOM_TO_TOP,
}

DWRITE_FLOW_DIRECTION :: enum u32 {
	TOP_TO_BOTTOM,
	BOTTOM_TO_TOP,
	LEFT_TO_RIGHT,
	RIGHT_TO_LEFT,
}

DWRITE_TRIMMING_GRANULARITY :: enum u32 {
	NONE,
	CHARACTER,
	WORD,
}

DWRITE_LINE_SPACING_METHOD :: enum u32 {
	DEFAULT,
	UNIFORM,
	PROPORTIONAL,
}

DWRITE_BREAK_CONDITION :: enum u32 {
	NEUTRAL,
	CAN_BREAK,
	MAY_NOT_BREAK,
	MUST_BREAK,
}

DWRITE_FONT_FEATURE_TAG :: distinct u32

dwrite_opentype_tag :: proc(tag: string) -> DWRITE_FONT_FEATURE_TAG {
	return DWRITE_FONT_FEATURE_TAG(u32(tag[0]) | u32(tag[1]) << 8 | u32(tag[2]) << 16 | u32(tag[3]) << 24)
}

DWRITE_TRIMMING :: struct {
	granularity:    DWRITE_TRIMMING_GRANULARITY,
	delimiter:      u32,
	delimiterCount: u32,
}

DWRITE_FONT_FEATURE :: struct {
	nameTag:   DWRITE_FONT_FEATURE_TAG,
	parameter: u32,
}

DWRITE_TEXT_RANGE :: struct {
	startPosition: u32,
	length:        u32,
}

DWRITE_LINE_METRICS :: struct {
	length:                   u32,
	trailingWhitespaceLength: u32,
	newlineLength:            u32,
	height:                   f32,
	baseline:                 f32,
	isTrimmed:                win.BOOL,
}

DWRITE_CLUSTER_FLAG :: enum u16 {
	CAN_WRAP_LINE_AFTER,
	IS_WHITESPACE,
	IS_NEWLINE,
	IS_SOFT_HYPHEN,
	IS_RIGHT_TO_LEFT,
}

DWRITE_CLUSTER_METRICS :: struct {
	width:  f32,
	length: u16,
	flags:  bit_set[DWRITE_CLUSTER_FLAG;u16],
}

DWRITE_TEXT_METRICS :: struct {
	left:                             f32,
	top:                              f32,
	width:                            f32,
	widthIncludingTrailingWhitespace: f32,
	height:                           f32,
	layoutWidth:                      f32,
	layoutHeight:                     f32,
	maxBidiReorderingDepth:           u32,
	lineCount:                        u32,
}

DWRITE_OVERHANG_METRICS :: struct {
	left, top, right, bottom: f32,
}

DWRITE_HIT_TEST_METRICS :: struct {
	textPosition: u32,
	length:       u32,
	left:         f32,
	top:          f32,
	width:        f32,
	height:       f32,
	bidiLevel:    u32,
	isText:       win.BOOL,
	isTrimmed:    win.BOOL,
}

DWRITE_INLINE_OBJECT_METRICS :: struct {
	width:            f32,
	height:           f32,
	baseline:         f32,
	supportsSideways: win.BOOL,
}

DWRITE_UNDERLINE :: struct {
	width:            f32,
	thickness:        f32,
	offset:           f32,
	runHeight:        f32,
	readingDirection: DWRITE_READING_DIRECTION,
	flowDirection:    DWRITE_FLOW_DIRECTION,
	localeName:       win.wstring,
	measuringMode:    DWRITE_MEASURING_MODE,
}

DWRITE_STRIKETHROUGH :: struct {
	width:            f32,
	thickness:        f32,
	offset:           f32,
	readingDirection: DWRITE_READING_DIRECTION,
	flowDirection:    DWRITE_FLOW_DIRECTION,
	localeName:       win.wstring,
	measuringMode:    DWRITE_MEASURING_MODE,
}

@(rodata)
IID_IUnknown := win.GUID{0x00000000, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}
@(rodata)
IID_IDWritePixelSnapping := win.GUID{0xeaf3a2da, 0xecf4, 0x4d24, {0xb6, 0x44, 0xb3, 0x4f, 0x68, 0x42, 0x02, 0x4b}}
@(rodata)
IID_IDWriteTextRenderer := win.GUID{0xef8a8135, 0x5cc6, 0x45fe, {0x88, 0x25, 0xc5, 0xa0, 0x72, 0x4e, 0xb8, 0x19}}

IDWriteTextFormat :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteTextFormatVtbl,
}
IDWriteTextFormatVtbl :: struct {
	using IUnknownVtbl:      win.IUnknownVtbl,
	SetTextAlignment:        proc "system" (
		this: ^IDWriteTextFormat,
		textAlignment: DWRITE_TEXT_ALIGNMENT,
	) -> win.HRESULT,
	SetParagraphAlignment:   proc "system" (
		this: ^IDWriteTextFormat,
		paragraphAlignment: DWRITE_PARAGRAPH_ALIGNMENT,
	) -> win.HRESULT,
	SetWordWrapping:         proc "system" (
		this: ^IDWriteTextFormat,
		wordWrapping: DWRITE_WORD_WRAPPING,
	) -> win.HRESULT,
	SetReadingDirection:     proc "system" (
		this: ^IDWriteTextFormat,
		readingDirection: DWRITE_READING_DIRECTION,
	) -> win.HRESULT,
	SetFlowDirection:        proc "system" (
		this: ^IDWriteTextFormat,
		flowDirection: DWRITE_FLOW_DIRECTION,
	) -> win.HRESULT,
	SetIncrementalTabStop:   proc "system" (this: ^IDWriteTextFormat, incrementalTabStop: f32) -> win.HRESULT,
	SetTrimming:             proc "system" (
		this: ^IDWriteTextFormat,
		trimmingOptions: ^DWRITE_TRIMMING,
		trimmingSign: ^IDWriteInlineObject,
	) -> win.HRESULT,
	SetLineSpacing:          proc "system" (
		this: ^IDWriteTextFormat,
		lineSpacingMethod: DWRITE_LINE_SPACING_METHOD,
		lineSpacing: f32,
		baseline: f32,
	) -> win.HRESULT,
	GetTextAlignment:        proc "system" (this: ^IDWriteTextFormat) -> DWRITE_TEXT_ALIGNMENT,
	GetParagraphAlignment:   proc "system" (this: ^IDWriteTextFormat) -> DWRITE_PARAGRAPH_ALIGNMENT,
	GetWordWrapping:         proc "system" (this: ^IDWriteTextFormat) -> DWRITE_WORD_WRAPPING,
	GetReadingDirection:     proc "system" (this: ^IDWriteTextFormat) -> DWRITE_READING_DIRECTION,
	GetFlowDirection:        proc "system" (this: ^IDWriteTextFormat) -> DWRITE_FLOW_DIRECTION,
	GetIncrementalTabStop:   proc "system" (this: ^IDWriteTextFormat) -> f32,
	GetTrimming:             proc "system" (
		this: ^IDWriteTextFormat,
		trimmingOptions: ^DWRITE_TRIMMING,
		trimmingSign: ^^IDWriteInlineObject,
	) -> win.HRESULT,
	GetLineSpacing:          proc "system" (
		this: ^IDWriteTextFormat,
		lineSpacingMethod: ^DWRITE_LINE_SPACING_METHOD,
		lineSpacing: ^f32,
		baseline: ^f32,
	) -> win.HRESULT,
	GetFontCollection:       proc "system" (
		this: ^IDWriteTextFormat,
		fontCollection: ^^IDWriteFontCollection,
	) -> win.HRESULT,
	GetFontFamilyNameLength: proc "system" (this: ^IDWriteTextFormat) -> u32,
	GetFontFamilyName:       proc "system" (
		this: ^IDWriteTextFormat,
		fontFamilyName: [^]u16,
		nameSize: u32,
	) -> win.HRESULT,
	GetFontWeight:           proc "system" (this: ^IDWriteTextFormat) -> DWRITE_FONT_WEIGHT,
	GetFontStyle:            proc "system" (this: ^IDWriteTextFormat) -> DWRITE_FONT_STYLE,
	GetFontStretch:          proc "system" (this: ^IDWriteTextFormat) -> DWRITE_FONT_STRETCH,
	GetFontSize:             proc "system" (this: ^IDWriteTextFormat) -> f32,
	GetLocaleNameLength:     proc "system" (this: ^IDWriteTextFormat) -> u32,
	GetLocaleName:           proc "system" (this: ^IDWriteTextFormat, localeName: [^]u16, nameSize: u32) -> win.HRESULT,
}

IDWriteTextLayout :: struct #raw_union {
	#subtype IDWriteTextFormat: IDWriteTextFormat,
	using Vtbl:                 ^IDWriteTextLayoutVtbl,
}
IDWriteTextLayoutVtbl :: struct {
	using IDWriteTextFormatVtbl: IDWriteTextFormatVtbl,
	SetMaxWidth:                 proc "system" (this: ^IDWriteTextLayout, maxWidth: f32) -> win.HRESULT,
	SetMaxHeight:                proc "system" (this: ^IDWriteTextLayout, maxHeight: f32) -> win.HRESULT,
	SetFontCollection:           proc "system" (
		this: ^IDWriteTextLayout,
		fontCollection: ^IDWriteFontCollection,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetFontFamilyName:           proc "system" (
		this: ^IDWriteTextLayout,
		fontFamilyName: win.wstring,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetFontWeight:               proc "system" (
		this: ^IDWriteTextLayout,
		fontWeight: DWRITE_FONT_WEIGHT,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetFontStyle:                proc "system" (
		this: ^IDWriteTextLayout,
		fontStyle: DWRITE_FONT_STYLE,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetFontStretch:              proc "system" (
		this: ^IDWriteTextLayout,
		fontStretch: DWRITE_FONT_STRETCH,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetFontSize:                 proc "system" (
		this: ^IDWriteTextLayout,
		fontSize: f32,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetUnderline:                proc "system" (
		this: ^IDWriteTextLayout,
		hasUnderline: win.BOOL,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetStrikethrough:            proc "system" (
		this: ^IDWriteTextLayout,
		hasStrikethrough: win.BOOL,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetDrawingEffect:            proc "system" (
		this: ^IDWriteTextLayout,
		drawingEffect: ^win.IUnknown,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetInlineObject:             proc "system" (
		this: ^IDWriteTextLayout,
		inlineObject: ^IDWriteInlineObject,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetTypography:               proc "system" (
		this: ^IDWriteTextLayout,
		typography: ^IDWriteTypography,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	SetLocaleName:               proc "system" (
		this: ^IDWriteTextLayout,
		localeName: win.wstring,
		textRange: DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetMaxWidth:                 proc "system" (this: ^IDWriteTextLayout) -> f32,
	GetMaxHeight:                proc "system" (this: ^IDWriteTextLayout) -> f32,
	GetFontCollection1:          proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		fontCollection: ^^IDWriteFontCollection,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetFontFamilyNameLength1:    proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		nameLength: ^u32,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetFontFamilyName1:          proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		fontFamilyName: [^]u16,
		nameSize: u32,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetFontWeight1:              proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		fontWeight: ^DWRITE_FONT_WEIGHT,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetFontStyle1:               proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		fontStyle: ^DWRITE_FONT_STYLE,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetFontStretch1:             proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		fontStretch: ^DWRITE_FONT_STRETCH,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetFontSize1:                proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		fontSize: ^f32,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetUnderline:                proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		hasUnderline: ^win.BOOL,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetStrikethrough:            proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		hasStrikethrough: ^win.BOOL,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetDrawingEffect:            proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		drawingEffect: ^^win.IUnknown,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetInlineObject:             proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		inlineObject: ^^IDWriteInlineObject,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetTypography:               proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		typography: ^^IDWriteTypography,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetLocaleNameLength1:        proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		nameLength: ^u32,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	GetLocaleName1:              proc "system" (
		this: ^IDWriteTextLayout,
		currentPosition: u32,
		localeName: [^]u16,
		nameSize: u32,
		textRange: ^DWRITE_TEXT_RANGE,
	) -> win.HRESULT,
	Draw:                        proc "system" (
		this: ^IDWriteTextLayout,
		clientDrawingContext: rawptr,
		renderer: ^IDWriteTextRenderer,
		originX: f32,
		originY: f32,
	) -> win.HRESULT,
	GetLineMetrics:              proc "system" (
		this: ^IDWriteTextLayout,
		lineMetrics: [^]DWRITE_LINE_METRICS,
		maxLineCount: u32,
		actualLineCount: ^u32,
	) -> win.HRESULT,
	GetMetrics:                  proc "system" (
		this: ^IDWriteTextLayout,
		textMetrics: ^DWRITE_TEXT_METRICS,
	) -> win.HRESULT,
	GetOverhangMetrics:          proc "system" (
		this: ^IDWriteTextLayout,
		overhangs: ^DWRITE_OVERHANG_METRICS,
	) -> win.HRESULT,
	GetClusterMetrics:           proc "system" (
		this: ^IDWriteTextLayout,
		clusterMetrics: [^]DWRITE_CLUSTER_METRICS,
		maxClusterCount: u32,
		actualClusterCount: ^u32,
	) -> win.HRESULT,
	DetermineMinWidth:           proc "system" (this: ^IDWriteTextLayout, minWidth: ^f32) -> win.HRESULT,
	HitTestPoint:                proc "system" (
		this: ^IDWriteTextLayout,
		pointX: f32,
		pointY: f32,
		isTrailingHit: ^win.BOOL,
		isInside: ^win.BOOL,
		hitTestMetrics: ^DWRITE_HIT_TEST_METRICS,
	) -> win.HRESULT,
	HitTestTextPosition:         proc "system" (
		this: ^IDWriteTextLayout,
		textPosition: u32,
		isTrailingHit: win.BOOL,
		pointX: ^f32,
		pointY: ^f32,
		hitTestMetrics: ^DWRITE_HIT_TEST_METRICS,
	) -> win.HRESULT,
	HitTestTextRange:            proc "system" (
		this: ^IDWriteTextLayout,
		textPosition: u32,
		textLength: u32,
		originX: f32,
		originY: f32,
		hitTestMetrics: [^]DWRITE_HIT_TEST_METRICS,
		maxHitTestMetricsCount: u32,
		actualHitTestMetricsCount: ^u32,
	) -> win.HRESULT,
}

IDWritePixelSnapping :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWritePixelSnappingVtbl,
}
IDWritePixelSnappingVtbl :: struct {
	using IUnknownVtbl:      win.IUnknownVtbl,
	IsPixelSnappingDisabled: proc "system" (
		this: ^IDWritePixelSnapping,
		clientDrawingContext: rawptr,
		isDisabled: ^win.BOOL,
	) -> win.HRESULT,
	GetCurrentTransform:     proc "system" (
		this: ^IDWritePixelSnapping,
		clientDrawingContext: rawptr,
		transform: ^DWRITE_MATRIX,
	) -> win.HRESULT,
	GetPixelsPerDip:         proc "system" (
		this: ^IDWritePixelSnapping,
		clientDrawingContext: rawptr,
		pixelsPerDip: ^f32,
	) -> win.HRESULT,
}

IDWriteTextRenderer :: struct #raw_union {
	#subtype IDWritePixelSnapping: IDWritePixelSnapping,
	using Vtbl:                    ^IDWriteTextRendererVtbl,
}
IDWriteTextRendererVtbl :: struct {
	using IDWritePixelSnappingVtbl: IDWritePixelSnappingVtbl,
	DrawGlyphRun:                   proc "system" (
		this: ^IDWriteTextRenderer,
		clientDrawingContext: rawptr,
		baselineOriginX: f32,
		baselineOriginY: f32,
		measuringMode: DWRITE_MEASURING_MODE,
		glyphRun: ^DWRITE_GLYPH_RUN,
		glyphRunDescription: ^DWRITE_GLYPH_RUN_DESCRIPTION,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
	DrawUnderline:                  proc "system" (
		this: ^IDWriteTextRenderer,
		clientDrawingContext: rawptr,
		baselineOriginX: f32,
		baselineOriginY: f32,
		underline: ^DWRITE_UNDERLINE,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
	DrawStrikethrough:              proc "system" (
		this: ^IDWriteTextRenderer,
		clientDrawingContext: rawptr,
		baselineOriginX: f32,
		baselineOriginY: f32,
		strikethrough: ^DWRITE_STRIKETHROUGH,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
	DrawInlineObject:               proc "system" (
		this: ^IDWriteTextRenderer,
		clientDrawingContext: rawptr,
		originX: f32,
		originY: f32,
		inlineObject: ^IDWriteInlineObject,
		isSideways: win.BOOL,
		isRightToLeft: win.BOOL,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
}

IDWriteTypography :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteTypographyVtbl,
}
IDWriteTypographyVtbl :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	AddFontFeature:      proc "system" (this: ^IDWriteTypography, fontFeature: DWRITE_FONT_FEATURE) -> win.HRESULT,
	GetFontFeatureCount: proc "system" (this: ^IDWriteTypography) -> u32,
	GetFontFeature:      proc "system" (
		this: ^IDWriteTypography,
		fontFeatureIndex: u32,
		fontFeature: ^DWRITE_FONT_FEATURE,
	) -> win.HRESULT,
}

IDWriteGdiInterop :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteGdiInteropVtbl,
}
IDWriteGdiInteropVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

IDWriteInlineObject :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteInlineObjectVtbl,
}
IDWriteInlineObjectVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
	Draw:               proc "system" (
		this: ^IDWriteInlineObject,
		clientDrawingContext: rawptr,
		renderer: ^IDWriteTextRenderer,
		originX: f32,
		originY: f32,
		isSideways: win.BOOL,
		isRightToLeft: win.BOOL,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
	GetMetrics:         proc "system" (
		this: ^IDWriteInlineObject,
		metrics: ^DWRITE_INLINE_OBJECT_METRICS,
	) -> win.HRESULT,
	GetOverhangMetrics: proc "system" (
		this: ^IDWriteInlineObject,
		overhangs: ^DWRITE_OVERHANG_METRICS,
	) -> win.HRESULT,
	GetBreakConditions: proc "system" (
		this: ^IDWriteInlineObject,
		breakConditionBefore: ^DWRITE_BREAK_CONDITION,
		breakConditionAfter: ^DWRITE_BREAK_CONDITION,
	) -> win.HRESULT,
}

IDWriteTextAnalyzer :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteTextAnalyzerVtbl,
}
IDWriteTextAnalyzerVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

IDWriteNumberSubstitution :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteNumberSubstitutionVtbl,
}
IDWriteNumberSubstitutionVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

IDWriteGeometrySink :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteGeometrySinkVtbl,
}
IDWriteGeometrySinkVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

IDWriteFontFallback :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontFallbackVtbl,
}
IDWriteFontFallbackVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

IDWriteFontFallbackBuilder :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IDWriteFontFallbackBuilderVtbl,
}
IDWriteFontFallbackBuilderVtbl :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

DWrite_Optical :: enum u8 {
	Small,
	Text,
	Display,
}

DWRITE_SMALL_MAX_DIP :: 12
DWRITE_DISPLAY_MIN_DIP :: 20

DWrite_Face :: struct {
	font_face: ^IDWriteFontFace2,
	face:      Face,
}

DWrite_Lookup :: struct {
	family:  Family,
	weight:  u16,
	italic:  bool,
	optical: DWrite_Optical,
}

DWrite_Layer :: struct {
	analysis: ^IDWriteGlyphRunAnalysis,
	bounds:   win.RECT,
	color:    DWRITE_COLOR_F,
}

DWrite_Rasterizer :: struct {
	factory:    ^IDWriteFactory2,
	collection: ^IDWriteFontCollection,
	faces:      [dynamic]DWrite_Face,
	by_pointer: map[^IDWriteFontFace]Face_Id,
	lookups:    map[DWrite_Lookup]Face_Id,
	coverage:   [dynamic]u8,
	layers:     [dynamic]DWrite_Layer,
	paint:      [dynamic][4]f32,
}

DWRITE_DEFAULT_GAMMA :: Gamma {
	gamma                       = 1.8,
	enhanced_contrast           = 0.5,
	grayscale_enhanced_contrast = 1.0,
	cleartype_level             = 1.0,
}

dwrite_create :: proc() -> (d: ^DWrite_Rasterizer, ok: bool) {
	factory: ^IDWriteFactory2
	if win.FAILED(DWriteCreateFactory(.SHARED, &IID_IDWriteFactory2, (^rawptr)(&factory))) {
		return nil, false
	}
	collection: ^IDWriteFontCollection
	if win.FAILED(factory->GetSystemFontCollection(&collection, false)) {
		dwrite_release(factory)
		return nil, false
	}
	d = new(DWrite_Rasterizer)
	d.factory = factory
	d.collection = collection
	return d, true
}

dwrite_rasterizer :: proc(d: ^DWrite_Rasterizer) -> Rasterizer {
	return Rasterizer {
		data = d,
		face = dwrite_face_proc,
		glyphs = dwrite_glyphs_proc,
		advances = dwrite_advances_proc,
		raster = dwrite_raster_proc,
		gamma = dwrite_gamma_proc,
		destroy = dwrite_destroy_proc,
	}
}

dwrite_destroy :: proc(d: ^DWrite_Rasterizer) {
	if d == nil {
		return
	}
	for entry in d.faces {
		dwrite_release(entry.font_face)
	}
	dwrite_release(d.collection)
	dwrite_release(d.factory)
	delete(d.faces)
	delete(d.by_pointer)
	delete(d.lookups)
	delete(d.coverage)
	delete(d.layers)
	delete(d.paint)
	free(d)
}

dwrite_optical :: proc(size_dip: f32) -> DWrite_Optical {
	switch {
	case size_dip <= DWRITE_SMALL_MAX_DIP:
		return .Small
	case size_dip >= DWRITE_DISPLAY_MIN_DIP:
		return .Display
	}
	return .Text
}

dwrite_family_names :: proc(family: Family, size_dip: f32) -> [2]string {
	switch family {
	case .Icon:
		return {"Segoe Fluent Icons", "Segoe MDL2 Assets"}
	case .UI:
		switch dwrite_optical(size_dip) {
		case .Small:
			return {"Segoe UI Variable Small", "Segoe UI"}
		case .Display:
			return {"Segoe UI Variable Display", "Segoe UI"}
		case .Text:
			return {"Segoe UI Variable Text", "Segoe UI"}
		}
	}
	return {"Segoe UI", "Segoe UI"}
}

dwrite_face_by_name :: proc(d: ^DWrite_Rasterizer, name: string, weight: u16, italic: bool) -> (Face, bool) {
	index: u32
	exists: win.BOOL
	wide := win.utf8_to_wstring(name, context.temp_allocator)
	if win.FAILED(d.collection->FindFamilyName(wide, &index, &exists)) || !exists {
		return {}, false
	}
	family: ^IDWriteFontFamily
	if win.FAILED(d.collection->GetFontFamily(index, &family)) {
		return {}, false
	}
	defer dwrite_release(family)
	style: DWRITE_FONT_STYLE = .ITALIC if italic else .NORMAL
	font: ^IDWriteFont
	if win.FAILED(family->GetFirstMatchingFont(DWRITE_FONT_WEIGHT(weight), .NORMAL, style, &font)) {
		return {}, false
	}
	defer dwrite_release(font)
	font_face: ^IDWriteFontFace
	if win.FAILED(font->CreateFontFace(&font_face)) {
		return {}, false
	}
	defer dwrite_release(font_face)
	return dwrite_face_adopt(d, font_face)
}

dwrite_face_adopt :: proc(d: ^DWrite_Rasterizer, font_face: ^IDWriteFontFace) -> (Face, bool) {
	if font_face == nil {
		return {}, false
	}
	if id, found := d.by_pointer[font_face]; found {
		return d.faces[id - 1].face, true
	}
	face2: ^IDWriteFontFace2
	if win.FAILED(font_face->QueryInterface(&IID_IDWriteFontFace2, (^rawptr)(&face2))) {
		return {}, false
	}
	metrics: DWRITE_FONT_METRICS
	face2->GetMetrics(&metrics)
	face := Face {
		id                  = Face_Id(len(d.faces) + 1),
		units_per_em        = metrics.designUnitsPerEm,
		ascent              = i16(metrics.ascent),
		descent             = i16(metrics.descent),
		line_gap            = metrics.lineGap,
		cap_height          = i16(metrics.capHeight),
		x_height            = i16(metrics.xHeight),
		underline_position  = metrics.underlinePosition,
		underline_thickness = i16(metrics.underlineThickness),
		color               = bool(face2->IsColorFont()),
		icon                = dwrite_draws_icons(face2),
	}
	append(&d.faces, DWrite_Face{font_face = face2, face = face})
	d.by_pointer[font_face] = face.id
	d.by_pointer[(^IDWriteFontFace)(face2)] = face.id
	return face, true
}

@(private = "file")
dwrite_draws_icons :: proc(font_face: ^IDWriteFontFace2) -> bool {
	samples := [2]u32{0xE700, 'A'}
	found: [2]u16
	if win.FAILED(font_face->GetGlyphIndices(&samples[0], len(samples), &found[0])) {
		return false
	}
	return found[0] != 0 && found[1] == 0
}

dwrite_font_face :: proc(d: ^DWrite_Rasterizer, id: Face_Id) -> ^IDWriteFontFace2 {
	entry := dwrite_entry(d, id)
	return entry.font_face if entry != nil else nil
}

dwrite_release :: proc(object: ^win.IUnknown) {
	if object != nil {
		object->Release()
	}
}

@(private = "file")
dwrite_entry :: proc(d: ^DWrite_Rasterizer, id: Face_Id) -> ^DWrite_Face {
	if id == NO_FACE || int(id) > len(d.faces) {
		return nil
	}
	return &d.faces[id - 1]
}

@(private = "file")
dwrite_face_proc :: proc(data: rawptr, family: Family, weight: u16, italic: bool, size_dip: f32) -> (Face, bool) {
	d := (^DWrite_Rasterizer)(data)
	optical := dwrite_optical(size_dip) if family == .UI else .Text
	key := DWrite_Lookup {
		family  = family,
		weight  = weight,
		italic  = italic,
		optical = optical,
	}
	if id, found := d.lookups[key]; found {
		return d.faces[id - 1].face, true
	}
	for name in dwrite_family_names(family, size_dip) {
		if face, ok := dwrite_face_by_name(d, name, weight, italic); ok {
			d.lookups[key] = face.id
			return face, true
		}
	}
	return {}, false
}

@(private = "file")
dwrite_glyphs_proc :: proc(data: rawptr, face: Face_Id, codepoints: []rune, out: []u16) -> bool {
	d := (^DWrite_Rasterizer)(data)
	entry := dwrite_entry(d, face)
	if entry == nil || len(out) < len(codepoints) {
		return false
	}
	if len(codepoints) == 0 {
		return true
	}
	points := ([^]u32)(rawptr(raw_data(codepoints)))
	return win.SUCCEEDED(entry.font_face->GetGlyphIndices(points, u32(len(codepoints)), raw_data(out)))
}

@(private = "file")
dwrite_advances_proc :: proc(data: rawptr, face: Face_Id, glyphs: []u16, out: []i32) -> bool {
	d := (^DWrite_Rasterizer)(data)
	entry := dwrite_entry(d, face)
	if entry == nil || len(out) < len(glyphs) {
		return false
	}
	if len(glyphs) == 0 {
		return true
	}
	return win.SUCCEEDED(
		entry.font_face->GetDesignGlyphAdvances(u32(len(glyphs)), raw_data(glyphs), raw_data(out), false),
	)
}

@(private = "file")
dwrite_raster_proc :: proc(
	data: rawptr,
	face: Face_Id,
	glyph: u16,
	size_px: f32,
	subpixel: u8,
	mode: Raster_Mode,
	out: ^Bitmap,
) -> bool {
	d := (^DWrite_Rasterizer)(data)
	clear(&out.pixels)
	out.width, out.height, out.left, out.top, out.color, out.icon = 0, 0, 0, 0, false, false
	entry := dwrite_entry(d, face)
	if entry == nil || !(size_px > 0) {
		return false
	}
	index := glyph
	advance: f32 = 0
	run := DWRITE_GLYPH_RUN {
		fontFace      = entry.font_face,
		fontEmSize    = size_px,
		glyphCount    = 1,
		glyphIndices  = &index,
		glyphAdvances = &advance,
	}
	if entry.face.icon {
		return dwrite_raster_icon(d, &run, entry.face.units_per_em, out)
	}
	origin_x := subpixel_offset(subpixel)
	if entry.face.color {
		if handled, ok := dwrite_raster_color(d, &run, origin_x, out); handled {
			return ok
		}
	}
	return dwrite_raster_mask(d, &run, origin_x, mode, out)
}

@(private = "file")
dwrite_analysis :: proc(
	d: ^DWrite_Rasterizer,
	run: ^DWRITE_GLYPH_RUN,
	antialias: DWRITE_TEXT_ANTIALIAS_MODE,
	origin_x, origin_y: f32,
	transform: ^DWRITE_MATRIX = nil,
) -> (
	^IDWriteGlyphRunAnalysis,
	bool,
) {
	analysis: ^IDWriteGlyphRunAnalysis
	hr := d.factory->CreateGlyphRunAnalysis2(
		run,
		transform,
		.NATURAL_SYMMETRIC,
		.NATURAL,
		.DEFAULT,
		antialias,
		origin_x,
		origin_y,
		&analysis,
	)
	return analysis, win.SUCCEEDED(hr)
}

@(private = "file")
ICON_SAMPLES :: 4

@(private = "file")
ICON_STROKES_PER_EM :: 16

@(private = "file")
ICON_RESIZE_MAX :: 0.8

@(private = "file")
ICON_STRETCH_MAX :: 0.1

@(private = "file")
ICON_STRETCH_LEAST :: 4

@(private = "file")
ICON_SQUARE_SLACK :: 0.5

@(private = "file")
Icon_Axis :: struct {
	low, extent: f32,
}

@(private = "file")
Icon_Fit :: struct {
	using axis: Icon_Axis,
	sharpness:  f32,
}

@(private = "file")
dwrite_raster_icon :: proc(d: ^DWrite_Rasterizer, run: ^DWRITE_GLYPH_RUN, units_per_em: u16, out: ^Bitmap) -> bool {
	m: DWRITE_GLYPH_METRICS
	if win.FAILED(run.fontFace->GetDesignGlyphMetrics(run.glyphIndices, 1, &m, false)) {
		return false
	}
	k := run.fontEmSize / f32(units_per_em)
	from := [2]Icon_Axis {
		{f32(m.leftSideBearing) * k, f32(i32(m.advanceWidth) - m.leftSideBearing - m.rightSideBearing) * k},
		{f32(m.topSideBearing - m.verticalOriginY) * k, f32(i32(m.advanceHeight) - m.topSideBearing - m.bottomSideBearing) * k},
	}
	out.icon = true
	if from.x.extent <= 0 || from.y.extent <= 0 {
		return true
	}
	loose := [2]Icon_Axis{{0, math.ceil(from.x.extent)}, {0, math.ceil(from.y.extent)}}
	dwrite_cover_icon(d, run, from, loose) or_return
	icon_shrink(d, icon_fit(d, from, loose, run.fontEmSize / ICON_STROKES_PER_EM), int(loose.x.extent) * ICON_SAMPLES, out)
	return true
}

@(private = "file")
icon_fit :: proc(d: ^DWrite_Rasterizer, from, loose: [2]Icon_Axis, stroke: f32) -> (fitted: [2]Icon_Axis) {
	square := abs(from.x.extent - from.y.extent) < ICON_SQUARE_SLACK
	small := min(from.x.extent, from.y.extent) <= ICON_STRETCH_LEAST
	width, height := int(loose.x.extent) * ICON_SAMPLES, int(loose.y.extent) * ICON_SAMPLES
	columns := make([]f32, width, context.temp_allocator)
	rows := make([]f32, height, context.temp_allocator)
	#no_bounds_check for &row, y in rows {
		for four, i in icon_fours(d.coverage[y * width:][:width]) {
			if four == {} do continue
			for v, x in four {
				row += f32(v)
				columns[i * ICON_SAMPLES + x] += f32(v)
			}
		}
	}
	across, down := icon_fits(from.x, columns, stroke), icon_fits(from.y, rows, stroke)
	fitted = {across[0].axis, down[0].axis}
	best := f32(-1)
	for x in across {
		for y in down {
			stretch := abs(x.extent / from.x.extent - y.extent / from.y.extent)
			if square && x.extent != y.extent || !small && stretch > ICON_STRETCH_MAX {
				continue
			}
			if x.sharpness + y.sharpness > best {
				best = x.sharpness + y.sharpness
				fitted = {x.axis, y.axis}
			}
		}
	}
	return
}

@(private = "file")
icon_fits :: proc(from: Icon_Axis, profile: []f32, stroke: f32) -> [2]Icon_Fit {
	fits: [2]Icon_Fit
	for &fit, i in fits {
		fit.extent = max(math.floor(from.extent) + f32(i), 1)
		fit.low = math.round(from.low + (from.extent - fit.extent) / 2)
		fit.sharpness = icon_sharpness(profile, int(fit.extent)) / min(stroke * fit.extent / from.extent, 1)
	}
	if abs(fits[1].extent - from.extent) > ICON_RESIZE_MAX do fits[1] = fits[0]
	if abs(fits[0].extent - from.extent) > ICON_RESIZE_MAX do fits[0] = fits[1]
	return fits
}

@(private = "file")
icon_sharpness :: proc(profile: []f32, pixels: int) -> f32 {
	sums := make([]f32, pixels + 1, context.temp_allocator)
	most: f32
	for share, i in icon_shares(len(profile), pixels) {
		sums[share.pixel] += profile[i] * share.here
		sums[share.pixel + 1] += profile[i] * share.after
		most = max(most, profile[i])
	}
	ink, sharp: f32
	for sum in sums {
		ink += sum
		sharp += sum * sum
	}
	return sharp / (ink * most) if ink > 0 else 0
}

@(private = "file")
dwrite_cover_icon :: proc(d: ^DWrite_Rasterizer, run: ^DWRITE_GLYPH_RUN, from, to: [2]Icon_Axis) -> bool {
	wide, tall := to.x.extent / from.x.extent * ICON_SAMPLES, to.y.extent / from.y.extent * ICON_SAMPLES
	fit := DWRITE_MATRIX{wide, 0, 0, tall, -from.x.low * wide, -from.y.low * tall}
	analysis := dwrite_analysis(d, run, .GRAYSCALE, 0, 0, &fit) or_return
	defer dwrite_release(analysis)
	bounds := win.RECT{0, 0, i32(to.x.extent) * ICON_SAMPLES, i32(to.y.extent) * ICON_SAMPLES}
	resize(&d.coverage, int(bounds.right) * int(bounds.bottom))
	return win.SUCCEEDED(analysis->CreateAlphaTexture(.ALIASED_1x1, &bounds, raw_data(d.coverage), u32(len(d.coverage))))
}

@(private = "file")
icon_shrink :: proc(d: ^DWrite_Rasterizer, to: [2]Icon_Axis, stride: int, out: ^Bitmap) {
	out.width, out.height = i32(to.x.extent), i32(to.y.extent)
	out.left, out.top = i32(to.x.low), i32(to.y.low)
	width, height := int(out.width), int(out.height)
	lines := len(d.coverage) / stride
	columns := icon_shares(stride, width)
	rows := icon_shares(lines, height)
	sums := make([]f32, width * height, context.temp_allocator)
	line := make([]f32, width + 1, context.temp_allocator)
	#no_bounds_check for y in 0 ..< lines {
		slice.zero(line)
		inked := false
		for four, i in icon_fours(d.coverage[y * stride:][:stride]) {
			if four == {} do continue
			inked = true
			for v, x in four {
				share := columns[i * ICON_SAMPLES + x]
				line[share.pixel] += f32(v) * share.here
				line[share.pixel + 1] += f32(v) * share.after
			}
		}
		if !inked do continue
		row := rows[y]
		for x in 0 ..< width {
			sums[row.pixel * width + x] += line[x] * row.here
			if row.after > 0 do sums[(row.pixel + 1) * width + x] += line[x] * row.after
		}
	}
	resize(&out.pixels, len(sums) * BITMAP_BYTES_PER_PIXEL)
	for sum, i in sums do (^[4]u8)(&out.pixels[i * BITMAP_BYTES_PER_PIXEL])^ = u8(clamp(math.round(sum), 0, 255))
}

@(private = "file")
icon_fours :: proc(line: []u8) -> [][ICON_SAMPLES]u8 {
	return slice.reinterpret([][ICON_SAMPLES]u8, line)
}

@(private = "file")
Icon_Share :: struct {
	pixel:       int,
	here, after: f32,
}

@(private = "file")
icon_shares :: proc(samples, pixels: int) -> []Icon_Share {
	shares := make([]Icon_Share, samples, context.temp_allocator)
	step := f32(pixels) / f32(samples)
	for &share, i in shares {
		low, high := f32(i) * step, f32(i + 1) * step
		share.pixel = min(int(low + step * 0.01), pixels - 1)
		share.after = clamp(high - f32(share.pixel + 1), 0, step) if share.pixel + 1 < pixels else 0
		share.here = step - share.after
	}
	return shares
}

@(private = "file")
dwrite_raster_mask :: proc(
	d: ^DWrite_Rasterizer,
	run: ^DWRITE_GLYPH_RUN,
	origin_x: f32,
	mode: Raster_Mode,
	out: ^Bitmap,
) -> bool {
	lcd := mode == .Lcd
	antialias: DWRITE_TEXT_ANTIALIAS_MODE = .CLEARTYPE if lcd else .GRAYSCALE
	texture: DWRITE_TEXTURE_TYPE = .CLEARTYPE_3x1 if lcd else .ALIASED_1x1
	analysis, ok := dwrite_analysis(d, run, antialias, origin_x, 0)
	if !ok {
		return false
	}
	defer dwrite_release(analysis)
	bounds: win.RECT
	if win.FAILED(analysis->GetAlphaTextureBounds(texture, &bounds)) {
		return false
	}
	width := bounds.right - bounds.left
	height := bounds.bottom - bounds.top
	if width <= 0 || height <= 0 {
		return true
	}
	channels := 3 if lcd else 1
	count := int(width) * int(height)
	resize(&d.coverage, count * channels)
	if win.FAILED(analysis->CreateAlphaTexture(texture, &bounds, raw_data(d.coverage), u32(len(d.coverage)))) {
		return false
	}
	resize(&out.pixels, count * BITMAP_BYTES_PER_PIXEL)
	if lcd {
		for i in 0 ..< count {
			r, g, b := d.coverage[i * 3], d.coverage[i * 3 + 1], d.coverage[i * 3 + 2]
			out.pixels[i * 4 + 0] = r
			out.pixels[i * 4 + 1] = g
			out.pixels[i * 4 + 2] = b
			out.pixels[i * 4 + 3] = u8((u32(r) + u32(g) + u32(b) + 1) / 3)
		}
	} else {
		for i in 0 ..< count {
			c := d.coverage[i]
			out.pixels[i * 4 + 0] = c
			out.pixels[i * 4 + 1] = c
			out.pixels[i * 4 + 2] = c
			out.pixels[i * 4 + 3] = c
		}
	}
	out.width, out.height = width, height
	out.left, out.top = bounds.left, bounds.top
	return true
}

@(private = "file")
dwrite_raster_color :: proc(
	d: ^DWrite_Rasterizer,
	run: ^DWRITE_GLYPH_RUN,
	origin_x: f32,
	out: ^Bitmap,
) -> (
	handled: bool,
	ok: bool,
) {
	layers: ^IDWriteColorGlyphRunEnumerator
	hr := d.factory->TranslateColorGlyphRun(origin_x, 0, run, nil, .NATURAL, nil, 0, &layers)
	if hr == DWRITE_E_NOCOLOR {
		return false, false
	}
	if win.FAILED(hr) {
		return true, false
	}
	defer dwrite_release(layers)
	defer {
		for layer in d.layers {
			dwrite_release(layer.analysis)
		}
		clear(&d.layers)
	}
	area := win.RECT{max(i32), max(i32), min(i32), min(i32)}
	for {
		has_run: win.BOOL
		if win.FAILED(layers->MoveNext(&has_run)) {
			return true, false
		}
		if !has_run {
			break
		}
		color_run: ^DWRITE_COLOR_GLYPH_RUN
		if win.FAILED(layers->GetCurrentRun(&color_run)) {
			return true, false
		}
		analysis, created := dwrite_analysis(
			d,
			&color_run.glyphRun,
			.GRAYSCALE,
			color_run.baselineOriginX,
			color_run.baselineOriginY,
		)
		if !created {
			return true, false
		}
		layer := DWrite_Layer {
			analysis = analysis,
			color    = color_run.runColor,
		}
		if color_run.paletteIndex == DWRITE_NO_PALETTE_INDEX {
			layer.color = DWRITE_FOREGROUND_LAYER_COLOR
		}
		append(&d.layers, layer)
		if win.FAILED(analysis->GetAlphaTextureBounds(.ALIASED_1x1, &d.layers[len(d.layers) - 1].bounds)) {
			return true, false
		}
		bounds := d.layers[len(d.layers) - 1].bounds
		if bounds.right > bounds.left && bounds.bottom > bounds.top {
			area.left = min(area.left, bounds.left)
			area.top = min(area.top, bounds.top)
			area.right = max(area.right, bounds.right)
			area.bottom = max(area.bottom, bounds.bottom)
		}
	}
	out.color = true
	if area.right <= area.left || area.bottom <= area.top {
		return true, true
	}
	width := area.right - area.left
	height := area.bottom - area.top
	resize(&d.paint, int(width) * int(height))
	for &p in d.paint {
		p = {}
	}
	for &layer in d.layers {
		b := layer.bounds
		layer_width := b.right - b.left
		layer_height := b.bottom - b.top
		if layer_width <= 0 || layer_height <= 0 {
			continue
		}
		resize(&d.coverage, int(layer_width) * int(layer_height))
		if win.FAILED(
			layer.analysis->CreateAlphaTexture(.ALIASED_1x1, &layer.bounds, raw_data(d.coverage), u32(len(d.coverage))),
		) {
			return true, false
		}
		c := layer.color
		for y in 0 ..< layer_height {
			row := (y + b.top - area.top) * width + (b.left - area.left)
			for x in 0 ..< layer_width {
				coverage := f32(d.coverage[y * layer_width + x]) / 255
				alpha := c.a * coverage
				if alpha <= 0 {
					continue
				}
				dst := &d.paint[row + x]
				keep := 1 - alpha
				dst^ = {c.r * alpha, c.g * alpha, c.b * alpha, alpha} + dst^ * keep
			}
		}
	}
	resize(&out.pixels, len(d.paint) * BITMAP_BYTES_PER_PIXEL)
	for p, i in d.paint {
		for channel in 0 ..< 4 {
			out.pixels[i * 4 + channel] = u8(math.round(clamp(p[channel], 0, 1) * 255))
		}
	}
	out.width, out.height = width, height
	out.left, out.top = area.left, area.top
	return true, true
}

@(private = "file")
dwrite_gamma_proc :: proc(data: rawptr, monitor: rawptr) -> Gamma {
	d := (^DWrite_Rasterizer)(data)
	params: ^IDWriteRenderingParams
	hr: win.HRESULT
	if monitor != nil {
		hr = d.factory->CreateMonitorRenderingParams(win.HMONITOR(monitor), &params)
	} else {
		hr = d.factory->CreateRenderingParams(&params)
	}
	if win.FAILED(hr) {
		return DWRITE_DEFAULT_GAMMA
	}
	defer dwrite_release(params)
	geometry := params->GetPixelGeometry()
	g := Gamma {
		gamma             = params->GetGamma(),
		enhanced_contrast = params->GetEnhancedContrast(),
		cleartype_level   = params->GetClearTypeLevel(),
		bgr               = geometry == .BGR,
	}
	g.grayscale_enhanced_contrast = g.enhanced_contrast
	params1: ^IDWriteRenderingParams1
	if win.SUCCEEDED(params->QueryInterface(&IID_IDWriteRenderingParams1, (^rawptr)(&params1))) {
		g.grayscale_enhanced_contrast = params1->GetGrayscaleEnhancedContrast()
		dwrite_release(params1)
	}
	g.cleartype = dwrite_system_cleartype() && geometry != .FLAT && g.cleartype_level > 0
	return g
}

@(private = "file")
dwrite_system_cleartype :: proc() -> bool {
	smoothing: win.BOOL
	if !win.SystemParametersInfoW(win.SPI_GETFONTSMOOTHING, 0, &smoothing, 0) || !smoothing {
		return false
	}
	kind: win.UINT
	if !win.SystemParametersInfoW(win.SPI_GETFONTSMOOTHINGTYPE, 0, &kind, 0) {
		return false
	}
	return kind == win.FE_FONTSMOOTHINGCLEARTYPE
}

@(private = "file")
dwrite_destroy_proc :: proc(data: rawptr) {
	dwrite_destroy((^DWrite_Rasterizer)(data))
}
