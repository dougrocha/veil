package dwrite

import win "core:sys/windows"

foreign import dwrite "system:dwrite.lib"

@(default_calling_convention = "system", link_prefix = "DWrite")
foreign dwrite {
	CreateFactory :: proc(factoryType: FACTORY_TYPE, iid: ^win.GUID, factory: ^rawptr) -> win.HRESULT ---
}

E_NOCOLOR :: win.HRESULT(-0x7767AFF4)
E_NOFONT :: win.HRESULT(-0x7767AFFE)

FACTORY_TYPE :: enum u32 {
	SHARED,
	ISOLATED,
}

FONT_WEIGHT :: distinct u32

FONT_STRETCH :: enum u32 {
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

FONT_STYLE :: enum u32 {
	NORMAL,
	OBLIQUE,
	ITALIC,
}

FONT_SIMULATION :: enum u32 {
	BOLD,
	OBLIQUE,
}

FONT_SIMULATIONS :: distinct bit_set[FONT_SIMULATION;u32]

FONT_FACE_TYPE :: enum u32 {
	CFF,
	TRUETYPE,
	OPENTYPE_COLLECTION,
	TYPE1,
	VECTOR,
	BITMAP,
	UNKNOWN,
	RAW_CFF,
}

FONT_FILE_TYPE :: enum u32 {
	UNKNOWN,
	CFF,
	TRUETYPE,
	OPENTYPE_COLLECTION,
	TYPE1_PFM,
	TYPE1_PFB,
	VECTOR,
	BITMAP,
}

RENDERING_MODE :: enum u32 {
	DEFAULT,
	ALIASED,
	GDI_CLASSIC,
	GDI_NATURAL,
	NATURAL,
	NATURAL_SYMMETRIC,
	OUTLINE,
}

MEASURING_MODE :: enum u32 {
	NATURAL,
	GDI_CLASSIC,
	GDI_NATURAL,
}

TEXTURE_TYPE :: enum u32 {
	ALIASED_1x1,
	CLEARTYPE_3x1,
}

PIXEL_GEOMETRY :: enum u32 {
	FLAT,
	RGB,
	BGR,
}

GRID_FIT_MODE :: enum u32 {
	DEFAULT,
	DISABLED,
	ENABLED,
}

TEXT_ANTIALIAS_MODE :: enum u32 {
	CLEARTYPE,
	GRAYSCALE,
}

OUTLINE_THRESHOLD :: enum u32 {
	ANTIALIASED,
	ALIASED,
}

NUMBER_SUBSTITUTION_METHOD :: enum u32 {
	FROM_CULTURE,
	CONTEXTUAL,
	NONE,
	NATIONAL,
	TRADITIONAL,
}

INFORMATIONAL_STRING_ID :: enum u32 {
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

NO_PALETTE_INDEX :: 0xFFFF

FOREGROUND_LAYER_COLOR :: COLOR_F{0, 0, 0, 1}

FONT_METRICS :: struct {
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

FONT_METRICS1 :: struct {
	using metrics:         FONT_METRICS,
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

GLYPH_METRICS :: struct {
	leftSideBearing:   i32,
	advanceWidth:      u32,
	rightSideBearing:  i32,
	topSideBearing:    i32,
	advanceHeight:     u32,
	bottomSideBearing: i32,
	verticalOriginY:   i32,
}

GLYPH_OFFSET :: struct {
	advanceOffset:  f32,
	ascenderOffset: f32,
}

MATRIX :: struct {
	m11, m12, m21, m22, dx, dy: f32,
}

GLYPH_RUN :: struct {
	fontFace:      ^IFontFace,
	fontEmSize:    f32,
	glyphCount:    u32,
	glyphIndices:  [^]u16,
	glyphAdvances: [^]f32,
	glyphOffsets:  [^]GLYPH_OFFSET,
	isSideways:    win.BOOL,
	bidiLevel:     u32,
}

GLYPH_RUN_DESCRIPTION :: struct {
	localeName:   win.wstring,
	text:         [^]u16,
	stringLength: u32,
	clusterMap:   [^]u16,
	textPosition: u32,
}

COLOR_F :: struct {
	r, g, b, a: f32,
}

COLOR_GLYPH_RUN :: struct {
	glyphRun:            GLYPH_RUN,
	glyphRunDescription: ^GLYPH_RUN_DESCRIPTION,
	baselineOriginX:     f32,
	baselineOriginY:     f32,
	runColor:            COLOR_F,
	paletteIndex:        u16,
}

CARET_METRICS :: struct {
	slopeRise: i16,
	slopeRun:  i16,
	offset:    i16,
}

UNICODE_RANGE :: struct {
	first, last: u32,
}

@(rodata)
IFactory_UUID := win.GUID{0xb859ee5a, 0xd838, 0x4b5b, {0xa2, 0xe8, 0x1a, 0xdc, 0x7d, 0x93, 0xdb, 0x48}}
@(rodata)
IFactory1_UUID := win.GUID{0x30572f99, 0xdac6, 0x41db, {0xa1, 0x6e, 0x04, 0x86, 0x30, 0x7e, 0x60, 0x6a}}
@(rodata)
IFactory2_UUID := win.GUID{0x0439fc60, 0xca44, 0x4994, {0x8d, 0xee, 0x3a, 0x9a, 0xf7, 0xb7, 0x32, 0xec}}
@(rodata)
IFontFace_UUID := win.GUID{0x5f49804d, 0x7024, 0x4d43, {0xbf, 0xa9, 0xd2, 0x59, 0x84, 0xf5, 0x38, 0x49}}
@(rodata)
IFontFace1_UUID := win.GUID{0xa71efdb4, 0x9fdb, 0x4838, {0xad, 0x90, 0xcf, 0xc3, 0xbe, 0x8c, 0x3d, 0xaf}}
@(rodata)
IFontFace2_UUID := win.GUID{0xd8b768ff, 0x64bc, 0x4e66, {0x98, 0x2b, 0xec, 0x8e, 0x87, 0xf6, 0x93, 0xf7}}
@(rodata)
ILocalFontFileLoader_UUID := win.GUID{0xb2d9f3ec, 0xc9fe, 0x4a11, {0xa2, 0xec, 0xd8, 0x62, 0x08, 0xf7, 0xc0, 0xa2}}
@(rodata)
IRenderingParams1_UUID := win.GUID{0x94413cf4, 0xa6fc, 0x4248, {0x8b, 0x50, 0x66, 0x74, 0x34, 0x8f, 0xca, 0xd3}}
@(rodata)
IRenderingParams2_UUID := win.GUID{0xf9d711c3, 0x9777, 0x40ae, {0x87, 0xe8, 0x3e, 0x5a, 0xf9, 0xbf, 0x09, 0x48}}

IFactory :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFactory_VTable,
}
IFactory_VTable :: struct {
	using IUnknownVtbl:             win.IUnknownVtbl,
	GetSystemFontCollection:        proc "system" (
		this: ^IFactory,
		fontCollection: ^^IFontCollection,
		checkForUpdates: win.BOOL,
	) -> win.HRESULT,
	CreateCustomFontCollection:     proc "system" (
		this: ^IFactory,
		collectionLoader: ^IFontCollectionLoader,
		collectionKey: rawptr,
		collectionKeySize: u32,
		fontCollection: ^^IFontCollection,
	) -> win.HRESULT,
	RegisterFontCollectionLoader:   proc "system" (
		this: ^IFactory,
		fontCollectionLoader: ^IFontCollectionLoader,
	) -> win.HRESULT,
	UnregisterFontCollectionLoader: proc "system" (
		this: ^IFactory,
		fontCollectionLoader: ^IFontCollectionLoader,
	) -> win.HRESULT,
	CreateFontFileReference:        proc "system" (
		this: ^IFactory,
		filePath: win.wstring,
		lastWriteTime: ^win.FILETIME,
		fontFile: ^^IFontFile,
	) -> win.HRESULT,
	CreateCustomFontFileReference:  proc "system" (
		this: ^IFactory,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		fontFileLoader: ^IFontFileLoader,
		fontFile: ^^IFontFile,
	) -> win.HRESULT,
	CreateFontFace:                 proc "system" (
		this: ^IFactory,
		fontFaceType: FONT_FACE_TYPE,
		numberOfFiles: u32,
		fontFiles: [^]^IFontFile,
		faceIndex: u32,
		fontFaceSimulationFlags: FONT_SIMULATIONS,
		fontFace: ^^IFontFace,
	) -> win.HRESULT,
	CreateRenderingParams:          proc "system" (
		this: ^IFactory,
		renderingParams: ^^IRenderingParams,
	) -> win.HRESULT,
	CreateMonitorRenderingParams:   proc "system" (
		this: ^IFactory,
		monitor: win.HMONITOR,
		renderingParams: ^^IRenderingParams,
	) -> win.HRESULT,
	CreateCustomRenderingParams:    proc "system" (
		this: ^IFactory,
		gamma: f32,
		enhancedContrast: f32,
		clearTypeLevel: f32,
		pixelGeometry: PIXEL_GEOMETRY,
		renderingMode: RENDERING_MODE,
		renderingParams: ^^IRenderingParams,
	) -> win.HRESULT,
	RegisterFontFileLoader:         proc "system" (this: ^IFactory, fontFileLoader: ^IFontFileLoader) -> win.HRESULT,
	UnregisterFontFileLoader:       proc "system" (this: ^IFactory, fontFileLoader: ^IFontFileLoader) -> win.HRESULT,
	CreateTextFormat:               proc "system" (
		this: ^IFactory,
		fontFamilyName: win.wstring,
		fontCollection: ^IFontCollection,
		fontWeight: FONT_WEIGHT,
		fontStyle: FONT_STYLE,
		fontStretch: FONT_STRETCH,
		fontSize: f32,
		localeName: win.wstring,
		textFormat: ^^ITextFormat,
	) -> win.HRESULT,
	CreateTypography:               proc "system" (this: ^IFactory, typography: ^^ITypography) -> win.HRESULT,
	GetGdiInterop:                  proc "system" (this: ^IFactory, gdiInterop: ^^IGdiInterop) -> win.HRESULT,
	CreateTextLayout:               proc "system" (
		this: ^IFactory,
		text: [^]u16,
		stringLength: u32,
		textFormat: ^ITextFormat,
		maxWidth: f32,
		maxHeight: f32,
		textLayout: ^^ITextLayout,
	) -> win.HRESULT,
	CreateGdiCompatibleTextLayout:  proc "system" (
		this: ^IFactory,
		text: [^]u16,
		stringLength: u32,
		textFormat: ^ITextFormat,
		layoutWidth: f32,
		layoutHeight: f32,
		pixelsPerDip: f32,
		transform: ^MATRIX,
		useGdiNatural: win.BOOL,
		textLayout: ^^ITextLayout,
	) -> win.HRESULT,
	CreateEllipsisTrimmingSign:     proc "system" (
		this: ^IFactory,
		textFormat: ^ITextFormat,
		trimmingSign: ^^IInlineObject,
	) -> win.HRESULT,
	CreateTextAnalyzer:             proc "system" (this: ^IFactory, textAnalyzer: ^^ITextAnalyzer) -> win.HRESULT,
	CreateNumberSubstitution:       proc "system" (
		this: ^IFactory,
		substitutionMethod: NUMBER_SUBSTITUTION_METHOD,
		localeName: win.wstring,
		ignoreUserOverride: win.BOOL,
		numberSubstitution: ^^INumberSubstitution,
	) -> win.HRESULT,
	CreateGlyphRunAnalysis:         proc "system" (
		this: ^IFactory,
		glyphRun: ^GLYPH_RUN,
		pixelsPerDip: f32,
		transform: ^MATRIX,
		renderingMode: RENDERING_MODE,
		measuringMode: MEASURING_MODE,
		baselineOriginX: f32,
		baselineOriginY: f32,
		glyphRunAnalysis: ^^IGlyphRunAnalysis,
	) -> win.HRESULT,
}

IFactory1 :: struct #raw_union {
	#subtype IFactory: IFactory,
	using Vtbl:        ^IFactory1_VTable,
}
IFactory1_VTable :: struct {
	using IFactory_VTable:        IFactory_VTable,
	GetEudcFontCollection:        proc "system" (
		this: ^IFactory1,
		fontCollection: ^^IFontCollection,
		checkForUpdates: win.BOOL,
	) -> win.HRESULT,
	CreateCustomRenderingParams1: proc "system" (
		this: ^IFactory1,
		gamma: f32,
		enhancedContrast: f32,
		enhancedContrastGrayscale: f32,
		clearTypeLevel: f32,
		pixelGeometry: PIXEL_GEOMETRY,
		renderingMode: RENDERING_MODE,
		renderingParams: ^^IRenderingParams1,
	) -> win.HRESULT,
}

IFactory2 :: struct #raw_union {
	#subtype IFactory1: IFactory1,
	using Vtbl:         ^IFactory2_VTable,
}
IFactory2_VTable :: struct {
	using IFactory1_VTable:       IFactory1_VTable,
	GetSystemFontFallback:        proc "system" (this: ^IFactory2, fontFallback: ^^IFontFallback) -> win.HRESULT,
	CreateFontFallbackBuilder:    proc "system" (
		this: ^IFactory2,
		fontFallbackBuilder: ^^IFontFallbackBuilder,
	) -> win.HRESULT,
	TranslateColorGlyphRun:       proc "system" (
		this: ^IFactory2,
		baselineOriginX: f32,
		baselineOriginY: f32,
		glyphRun: ^GLYPH_RUN,
		glyphRunDescription: ^GLYPH_RUN_DESCRIPTION,
		measuringMode: MEASURING_MODE,
		worldToDeviceTransform: ^MATRIX,
		colorPaletteIndex: u32,
		colorLayers: ^^IColorGlyphRunEnumerator,
	) -> win.HRESULT,
	CreateCustomRenderingParams2: proc "system" (
		this: ^IFactory2,
		gamma: f32,
		enhancedContrast: f32,
		grayscaleEnhancedContrast: f32,
		clearTypeLevel: f32,
		pixelGeometry: PIXEL_GEOMETRY,
		renderingMode: RENDERING_MODE,
		gridFitMode: GRID_FIT_MODE,
		renderingParams: ^^IRenderingParams2,
	) -> win.HRESULT,
	CreateGlyphRunAnalysis2:      proc "system" (
		this: ^IFactory2,
		glyphRun: ^GLYPH_RUN,
		transform: ^MATRIX,
		renderingMode: RENDERING_MODE,
		measuringMode: MEASURING_MODE,
		gridFitMode: GRID_FIT_MODE,
		antialiasMode: TEXT_ANTIALIAS_MODE,
		baselineOriginX: f32,
		baselineOriginY: f32,
		glyphRunAnalysis: ^^IGlyphRunAnalysis,
	) -> win.HRESULT,
}

IFontCollection :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontCollection_VTable,
}
IFontCollection_VTable :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	GetFontFamilyCount:  proc "system" (this: ^IFontCollection) -> u32,
	GetFontFamily:       proc "system" (this: ^IFontCollection, index: u32, fontFamily: ^^IFontFamily) -> win.HRESULT,
	FindFamilyName:      proc "system" (
		this: ^IFontCollection,
		familyName: win.wstring,
		index: ^u32,
		exists: ^win.BOOL,
	) -> win.HRESULT,
	GetFontFromFontFace: proc "system" (this: ^IFontCollection, fontFace: ^IFontFace, font: ^^IFont) -> win.HRESULT,
}

IFontList :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontList_VTable,
}
IFontList_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
	GetFontCollection:  proc "system" (this: ^IFontList, fontCollection: ^^IFontCollection) -> win.HRESULT,
	GetFontCount:       proc "system" (this: ^IFontList) -> u32,
	GetFont:            proc "system" (this: ^IFontList, index: u32, font: ^^IFont) -> win.HRESULT,
}

IFontFamily :: struct #raw_union {
	#subtype IFontList: IFontList,
	using Vtbl:         ^IFontFamily_VTable,
}
IFontFamily_VTable :: struct {
	using IFontList_VTable: IFontList_VTable,
	GetFamilyNames:         proc "system" (this: ^IFontFamily, names: ^^ILocalizedStrings) -> win.HRESULT,
	GetFirstMatchingFont:   proc "system" (
		this: ^IFontFamily,
		weight: FONT_WEIGHT,
		stretch: FONT_STRETCH,
		style: FONT_STYLE,
		matchingFont: ^^IFont,
	) -> win.HRESULT,
	GetMatchingFonts:       proc "system" (
		this: ^IFontFamily,
		weight: FONT_WEIGHT,
		stretch: FONT_STRETCH,
		style: FONT_STYLE,
		matchingFonts: ^^IFontList,
	) -> win.HRESULT,
}

IFont :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFont_VTable,
}
IFont_VTable :: struct {
	using IUnknownVtbl:      win.IUnknownVtbl,
	GetFontFamily:           proc "system" (this: ^IFont, fontFamily: ^^IFontFamily) -> win.HRESULT,
	GetWeight:               proc "system" (this: ^IFont) -> FONT_WEIGHT,
	GetStretch:              proc "system" (this: ^IFont) -> FONT_STRETCH,
	GetStyle:                proc "system" (this: ^IFont) -> FONT_STYLE,
	IsSymbolFont:            proc "system" (this: ^IFont) -> win.BOOL,
	GetFaceNames:            proc "system" (this: ^IFont, names: ^^ILocalizedStrings) -> win.HRESULT,
	GetInformationalStrings: proc "system" (
		this: ^IFont,
		informationalStringID: INFORMATIONAL_STRING_ID,
		informationalStrings: ^^ILocalizedStrings,
		exists: ^win.BOOL,
	) -> win.HRESULT,
	GetSimulations:          proc "system" (this: ^IFont) -> FONT_SIMULATIONS,
	GetMetrics:              proc "system" (this: ^IFont, fontMetrics: ^FONT_METRICS),
	HasCharacter:            proc "system" (this: ^IFont, unicodeValue: u32, exists: ^win.BOOL) -> win.HRESULT,
	CreateFontFace:          proc "system" (this: ^IFont, fontFace: ^^IFontFace) -> win.HRESULT,
}

IFontFace :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontFace_VTable,
}
IFontFace_VTable :: struct {
	using IUnknownVtbl:           win.IUnknownVtbl,
	GetType:                      proc "system" (this: ^IFontFace) -> FONT_FACE_TYPE,
	GetFiles:                     proc "system" (
		this: ^IFontFace,
		numberOfFiles: ^u32,
		fontFiles: [^]^IFontFile,
	) -> win.HRESULT,
	GetIndex:                     proc "system" (this: ^IFontFace) -> u32,
	GetSimulations:               proc "system" (this: ^IFontFace) -> FONT_SIMULATIONS,
	IsSymbolFont:                 proc "system" (this: ^IFontFace) -> win.BOOL,
	GetMetrics:                   proc "system" (this: ^IFontFace, fontFaceMetrics: ^FONT_METRICS),
	GetGlyphCount:                proc "system" (this: ^IFontFace) -> u16,
	GetDesignGlyphMetrics:        proc "system" (
		this: ^IFontFace,
		glyphIndices: [^]u16,
		glyphCount: u32,
		glyphMetrics: [^]GLYPH_METRICS,
		isSideways: win.BOOL,
	) -> win.HRESULT,
	GetGlyphIndices:              proc "system" (
		this: ^IFontFace,
		codePoints: [^]u32,
		codePointCount: u32,
		glyphIndices: [^]u16,
	) -> win.HRESULT,
	TryGetFontTable:              proc "system" (
		this: ^IFontFace,
		openTypeTableTag: u32,
		tableData: ^rawptr,
		tableSize: ^u32,
		tableContext: ^rawptr,
		exists: ^win.BOOL,
	) -> win.HRESULT,
	ReleaseFontTable:             proc "system" (this: ^IFontFace, tableContext: rawptr),
	GetGlyphRunOutline:           proc "system" (
		this: ^IFontFace,
		emSize: f32,
		glyphIndices: [^]u16,
		glyphAdvances: [^]f32,
		glyphOffsets: [^]GLYPH_OFFSET,
		glyphCount: u32,
		isSideways: win.BOOL,
		isRightToLeft: win.BOOL,
		geometrySink: ^IGeometrySink,
	) -> win.HRESULT,
	GetRecommendedRenderingMode:  proc "system" (
		this: ^IFontFace,
		emSize: f32,
		pixelsPerDip: f32,
		measuringMode: MEASURING_MODE,
		renderingParams: ^IRenderingParams,
		renderingMode: ^RENDERING_MODE,
	) -> win.HRESULT,
	GetGdiCompatibleMetrics:      proc "system" (
		this: ^IFontFace,
		emSize: f32,
		pixelsPerDip: f32,
		transform: ^MATRIX,
		fontFaceMetrics: ^FONT_METRICS,
	) -> win.HRESULT,
	GetGdiCompatibleGlyphMetrics: proc "system" (
		this: ^IFontFace,
		emSize: f32,
		pixelsPerDip: f32,
		transform: ^MATRIX,
		useGdiNatural: win.BOOL,
		glyphIndices: [^]u16,
		glyphCount: u32,
		glyphMetrics: [^]GLYPH_METRICS,
		isSideways: win.BOOL,
	) -> win.HRESULT,
}

IFontFace1 :: struct #raw_union {
	#subtype IFontFace: IFontFace,
	using Vtbl:         ^IFontFace1_VTable,
}
IFontFace1_VTable :: struct {
	using IFontFace_VTable:        IFontFace_VTable,
	GetMetrics1:                   proc "system" (this: ^IFontFace1, fontMetrics: ^FONT_METRICS1),
	GetGdiCompatibleMetrics1:      proc "system" (
		this: ^IFontFace1,
		emSize: f32,
		pixelsPerDip: f32,
		transform: ^MATRIX,
		fontMetrics: ^FONT_METRICS1,
	) -> win.HRESULT,
	GetCaretMetrics:               proc "system" (this: ^IFontFace1, caretMetrics: ^CARET_METRICS),
	GetUnicodeRanges:              proc "system" (
		this: ^IFontFace1,
		maxRangeCount: u32,
		unicodeRanges: [^]UNICODE_RANGE,
		actualRangeCount: ^u32,
	) -> win.HRESULT,
	IsMonospacedFont:              proc "system" (this: ^IFontFace1) -> win.BOOL,
	GetDesignGlyphAdvances:        proc "system" (
		this: ^IFontFace1,
		glyphCount: u32,
		glyphIndices: [^]u16,
		glyphAdvances: [^]i32,
		isSideways: win.BOOL,
	) -> win.HRESULT,
	GetGdiCompatibleGlyphAdvances: proc "system" (
		this: ^IFontFace1,
		emSize: f32,
		pixelsPerDip: f32,
		transform: ^MATRIX,
		useGdiNatural: win.BOOL,
		isSideways: win.BOOL,
		glyphCount: u32,
		glyphIndices: [^]u16,
		glyphAdvances: [^]i32,
	) -> win.HRESULT,
	GetKerningPairAdjustments:     proc "system" (
		this: ^IFontFace1,
		glyphCount: u32,
		glyphIndices: [^]u16,
		glyphAdvanceAdjustments: [^]i32,
	) -> win.HRESULT,
	HasKerningPairs:               proc "system" (this: ^IFontFace1) -> win.BOOL,
	GetRecommendedRenderingMode1:  proc "system" (
		this: ^IFontFace1,
		fontEmSize: f32,
		dpiX: f32,
		dpiY: f32,
		transform: ^MATRIX,
		isSideways: win.BOOL,
		outlineThreshold: OUTLINE_THRESHOLD,
		measuringMode: MEASURING_MODE,
		renderingMode: ^RENDERING_MODE,
	) -> win.HRESULT,
	GetVerticalGlyphVariants:      proc "system" (
		this: ^IFontFace1,
		glyphCount: u32,
		nominalGlyphIndices: [^]u16,
		verticalGlyphIndices: [^]u16,
	) -> win.HRESULT,
	HasVerticalGlyphVariants:      proc "system" (this: ^IFontFace1) -> win.BOOL,
}

IFontFace2 :: struct #raw_union {
	#subtype IFontFace1: IFontFace1,
	using Vtbl:          ^IFontFace2_VTable,
}
IFontFace2_VTable :: struct {
	using IFontFace1_VTable:      IFontFace1_VTable,
	IsColorFont:                  proc "system" (this: ^IFontFace2) -> win.BOOL,
	GetColorPaletteCount:         proc "system" (this: ^IFontFace2) -> u32,
	GetPaletteEntryCount:         proc "system" (this: ^IFontFace2) -> u32,
	GetPaletteEntries:            proc "system" (
		this: ^IFontFace2,
		colorPaletteIndex: u32,
		firstEntryIndex: u32,
		entryCount: u32,
		paletteEntries: [^]COLOR_F,
	) -> win.HRESULT,
	GetRecommendedRenderingMode2: proc "system" (
		this: ^IFontFace2,
		fontEmSize: f32,
		dpiX: f32,
		dpiY: f32,
		transform: ^MATRIX,
		isSideways: win.BOOL,
		outlineThreshold: OUTLINE_THRESHOLD,
		measuringMode: MEASURING_MODE,
		renderingParams: ^IRenderingParams,
		renderingMode: ^RENDERING_MODE,
		gridFitMode: ^GRID_FIT_MODE,
	) -> win.HRESULT,
}

IFontFile :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontFile_VTable,
}
IFontFile_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
	GetReferenceKey:    proc "system" (
		this: ^IFontFile,
		fontFileReferenceKey: ^rawptr,
		fontFileReferenceKeySize: ^u32,
	) -> win.HRESULT,
	GetLoader:          proc "system" (this: ^IFontFile, fontFileLoader: ^^IFontFileLoader) -> win.HRESULT,
	Analyze:            proc "system" (
		this: ^IFontFile,
		isSupportedFontType: ^win.BOOL,
		fontFileType: ^FONT_FILE_TYPE,
		fontFaceType: ^FONT_FACE_TYPE,
		numberOfFaces: ^u32,
	) -> win.HRESULT,
}

IFontFileLoader :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontFileLoader_VTable,
}
IFontFileLoader_VTable :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	CreateStreamFromKey: proc "system" (
		this: ^IFontFileLoader,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		fontFileStream: ^^IFontFileStream,
	) -> win.HRESULT,
}

ILocalFontFileLoader :: struct #raw_union {
	#subtype IFontFileLoader: IFontFileLoader,
	using Vtbl:               ^ILocalFontFileLoader_VTable,
}
ILocalFontFileLoader_VTable :: struct {
	using IFontFileLoader_VTable: IFontFileLoader_VTable,
	GetFilePathLengthFromKey:     proc "system" (
		this: ^ILocalFontFileLoader,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		filePathLength: ^u32,
	) -> win.HRESULT,
	GetFilePathFromKey:           proc "system" (
		this: ^ILocalFontFileLoader,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		filePath: [^]u16,
		filePathSize: u32,
	) -> win.HRESULT,
	GetLastWriteTimeFromKey:      proc "system" (
		this: ^ILocalFontFileLoader,
		fontFileReferenceKey: rawptr,
		fontFileReferenceKeySize: u32,
		lastWriteTime: ^win.FILETIME,
	) -> win.HRESULT,
}

ILocalizedStrings :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^ILocalizedStrings_VTable,
}
ILocalizedStrings_VTable :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	GetCount:            proc "system" (this: ^ILocalizedStrings) -> u32,
	FindLocaleName:      proc "system" (
		this: ^ILocalizedStrings,
		localeName: win.wstring,
		index: ^u32,
		exists: ^win.BOOL,
	) -> win.HRESULT,
	GetLocaleNameLength: proc "system" (this: ^ILocalizedStrings, index: u32, length: ^u32) -> win.HRESULT,
	GetLocaleName:       proc "system" (
		this: ^ILocalizedStrings,
		index: u32,
		localeName: [^]u16,
		size: u32,
	) -> win.HRESULT,
	GetStringLength:     proc "system" (this: ^ILocalizedStrings, index: u32, length: ^u32) -> win.HRESULT,
	GetString:           proc "system" (
		this: ^ILocalizedStrings,
		index: u32,
		stringBuffer: [^]u16,
		size: u32,
	) -> win.HRESULT,
}

IRenderingParams :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IRenderingParams_VTable,
}
IRenderingParams_VTable :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	GetGamma:            proc "system" (this: ^IRenderingParams) -> f32,
	GetEnhancedContrast: proc "system" (this: ^IRenderingParams) -> f32,
	GetClearTypeLevel:   proc "system" (this: ^IRenderingParams) -> f32,
	GetPixelGeometry:    proc "system" (this: ^IRenderingParams) -> PIXEL_GEOMETRY,
	GetRenderingMode:    proc "system" (this: ^IRenderingParams) -> RENDERING_MODE,
}

IRenderingParams1 :: struct #raw_union {
	#subtype IRenderingParams: IRenderingParams,
	using Vtbl:                ^IRenderingParams1_VTable,
}
IRenderingParams1_VTable :: struct {
	using IRenderingParams_VTable: IRenderingParams_VTable,
	GetGrayscaleEnhancedContrast:  proc "system" (this: ^IRenderingParams1) -> f32,
}

IRenderingParams2 :: struct #raw_union {
	#subtype IRenderingParams1: IRenderingParams1,
	using Vtbl:                 ^IRenderingParams2_VTable,
}
IRenderingParams2_VTable :: struct {
	using IRenderingParams1_VTable: IRenderingParams1_VTable,
	GetGridFitMode:                 proc "system" (this: ^IRenderingParams2) -> GRID_FIT_MODE,
}

IGlyphRunAnalysis :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IGlyphRunAnalysis_VTable,
}
IGlyphRunAnalysis_VTable :: struct {
	using IUnknownVtbl:    win.IUnknownVtbl,
	GetAlphaTextureBounds: proc "system" (
		this: ^IGlyphRunAnalysis,
		textureType: TEXTURE_TYPE,
		textureBounds: ^win.RECT,
	) -> win.HRESULT,
	CreateAlphaTexture:    proc "system" (
		this: ^IGlyphRunAnalysis,
		textureType: TEXTURE_TYPE,
		textureBounds: ^win.RECT,
		alphaValues: [^]u8,
		bufferSize: u32,
	) -> win.HRESULT,
	GetAlphaBlendParams:   proc "system" (
		this: ^IGlyphRunAnalysis,
		renderingParams: ^IRenderingParams,
		blendGamma: ^f32,
		blendEnhancedContrast: ^f32,
		blendClearTypeLevel: ^f32,
	) -> win.HRESULT,
}

IColorGlyphRunEnumerator :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IColorGlyphRunEnumerator_VTable,
}
IColorGlyphRunEnumerator_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
	MoveNext:           proc "system" (this: ^IColorGlyphRunEnumerator, hasRun: ^win.BOOL) -> win.HRESULT,
	GetCurrentRun:      proc "system" (
		this: ^IColorGlyphRunEnumerator,
		colorGlyphRun: ^^COLOR_GLYPH_RUN,
	) -> win.HRESULT,
}

// TODO: CreateEnumeratorFromKey is missing from the vtable, so DirectWrite would call past its end if we implement this; add it in dwrite.h order first.
IFontCollectionLoader :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontCollectionLoader_VTable,
}
IFontCollectionLoader_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

// TODO: the methods are missing from the vtable, so DirectWrite would call past its end if we implement this; add them in dwrite.h order first.
IFontFileStream :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontFileStream_VTable,
}
IFontFileStream_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

TEXT_ALIGNMENT :: enum u32 {
	LEADING,
	TRAILING,
	CENTER,
	JUSTIFIED,
}

PARAGRAPH_ALIGNMENT :: enum u32 {
	NEAR,
	FAR,
	CENTER,
}

WORD_WRAPPING :: enum u32 {
	WRAP,
	NO_WRAP,
	EMERGENCY_BREAK,
	WHOLE_WORD,
	CHARACTER,
}

READING_DIRECTION :: enum u32 {
	LEFT_TO_RIGHT,
	RIGHT_TO_LEFT,
	TOP_TO_BOTTOM,
	BOTTOM_TO_TOP,
}

FLOW_DIRECTION :: enum u32 {
	TOP_TO_BOTTOM,
	BOTTOM_TO_TOP,
	LEFT_TO_RIGHT,
	RIGHT_TO_LEFT,
}

TRIMMING_GRANULARITY :: enum u32 {
	NONE,
	CHARACTER,
	WORD,
}

LINE_SPACING_METHOD :: enum u32 {
	DEFAULT,
	UNIFORM,
	PROPORTIONAL,
}

BREAK_CONDITION :: enum u32 {
	NEUTRAL,
	CAN_BREAK,
	MAY_NOT_BREAK,
	MUST_BREAK,
}

FONT_FEATURE_TAG :: distinct u32

opentype_tag :: proc(tag: string) -> FONT_FEATURE_TAG {
	return FONT_FEATURE_TAG(u32(tag[0]) | u32(tag[1]) << 8 | u32(tag[2]) << 16 | u32(tag[3]) << 24)
}

TRIMMING :: struct {
	granularity:    TRIMMING_GRANULARITY,
	delimiter:      u32,
	delimiterCount: u32,
}

FONT_FEATURE :: struct {
	nameTag:   FONT_FEATURE_TAG,
	parameter: u32,
}

TEXT_RANGE :: struct {
	startPosition: u32,
	length:        u32,
}

LINE_METRICS :: struct {
	length:                   u32,
	trailingWhitespaceLength: u32,
	newlineLength:            u32,
	height:                   f32,
	baseline:                 f32,
	isTrimmed:                win.BOOL,
}

CLUSTER_FLAG :: enum u16 {
	CAN_WRAP_LINE_AFTER,
	IS_WHITESPACE,
	IS_NEWLINE,
	IS_SOFT_HYPHEN,
	IS_RIGHT_TO_LEFT,
}

CLUSTER_METRICS :: struct {
	width:  f32,
	length: u16,
	flags:  bit_set[CLUSTER_FLAG;u16],
}

TEXT_METRICS :: struct {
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

OVERHANG_METRICS :: struct {
	left, top, right, bottom: f32,
}

HIT_TEST_METRICS :: struct {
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

INLINE_OBJECT_METRICS :: struct {
	width:            f32,
	height:           f32,
	baseline:         f32,
	supportsSideways: win.BOOL,
}

UNDERLINE :: struct {
	width:            f32,
	thickness:        f32,
	offset:           f32,
	runHeight:        f32,
	readingDirection: READING_DIRECTION,
	flowDirection:    FLOW_DIRECTION,
	localeName:       win.wstring,
	measuringMode:    MEASURING_MODE,
}

STRIKETHROUGH :: struct {
	width:            f32,
	thickness:        f32,
	offset:           f32,
	readingDirection: READING_DIRECTION,
	flowDirection:    FLOW_DIRECTION,
	localeName:       win.wstring,
	measuringMode:    MEASURING_MODE,
}

@(rodata)
IPixelSnapping_UUID := win.GUID{0xeaf3a2da, 0xecf4, 0x4d24, {0xb6, 0x44, 0xb3, 0x4f, 0x68, 0x42, 0x02, 0x4b}}
@(rodata)
ITextRenderer_UUID := win.GUID{0xef8a8135, 0x5cc6, 0x45fe, {0x88, 0x25, 0xc5, 0xa0, 0x72, 0x4e, 0xb8, 0x19}}

ITextFormat :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^ITextFormat_VTable,
}
ITextFormat_VTable :: struct {
	using IUnknownVtbl:      win.IUnknownVtbl,
	SetTextAlignment:        proc "system" (this: ^ITextFormat, textAlignment: TEXT_ALIGNMENT) -> win.HRESULT,
	SetParagraphAlignment:   proc "system" (
		this: ^ITextFormat,
		paragraphAlignment: PARAGRAPH_ALIGNMENT,
	) -> win.HRESULT,
	SetWordWrapping:         proc "system" (this: ^ITextFormat, wordWrapping: WORD_WRAPPING) -> win.HRESULT,
	SetReadingDirection:     proc "system" (this: ^ITextFormat, readingDirection: READING_DIRECTION) -> win.HRESULT,
	SetFlowDirection:        proc "system" (this: ^ITextFormat, flowDirection: FLOW_DIRECTION) -> win.HRESULT,
	SetIncrementalTabStop:   proc "system" (this: ^ITextFormat, incrementalTabStop: f32) -> win.HRESULT,
	SetTrimming:             proc "system" (
		this: ^ITextFormat,
		trimmingOptions: ^TRIMMING,
		trimmingSign: ^IInlineObject,
	) -> win.HRESULT,
	SetLineSpacing:          proc "system" (
		this: ^ITextFormat,
		lineSpacingMethod: LINE_SPACING_METHOD,
		lineSpacing: f32,
		baseline: f32,
	) -> win.HRESULT,
	GetTextAlignment:        proc "system" (this: ^ITextFormat) -> TEXT_ALIGNMENT,
	GetParagraphAlignment:   proc "system" (this: ^ITextFormat) -> PARAGRAPH_ALIGNMENT,
	GetWordWrapping:         proc "system" (this: ^ITextFormat) -> WORD_WRAPPING,
	GetReadingDirection:     proc "system" (this: ^ITextFormat) -> READING_DIRECTION,
	GetFlowDirection:        proc "system" (this: ^ITextFormat) -> FLOW_DIRECTION,
	GetIncrementalTabStop:   proc "system" (this: ^ITextFormat) -> f32,
	GetTrimming:             proc "system" (
		this: ^ITextFormat,
		trimmingOptions: ^TRIMMING,
		trimmingSign: ^^IInlineObject,
	) -> win.HRESULT,
	GetLineSpacing:          proc "system" (
		this: ^ITextFormat,
		lineSpacingMethod: ^LINE_SPACING_METHOD,
		lineSpacing: ^f32,
		baseline: ^f32,
	) -> win.HRESULT,
	GetFontCollection:       proc "system" (this: ^ITextFormat, fontCollection: ^^IFontCollection) -> win.HRESULT,
	GetFontFamilyNameLength: proc "system" (this: ^ITextFormat) -> u32,
	GetFontFamilyName:       proc "system" (this: ^ITextFormat, fontFamilyName: [^]u16, nameSize: u32) -> win.HRESULT,
	GetFontWeight:           proc "system" (this: ^ITextFormat) -> FONT_WEIGHT,
	GetFontStyle:            proc "system" (this: ^ITextFormat) -> FONT_STYLE,
	GetFontStretch:          proc "system" (this: ^ITextFormat) -> FONT_STRETCH,
	GetFontSize:             proc "system" (this: ^ITextFormat) -> f32,
	GetLocaleNameLength:     proc "system" (this: ^ITextFormat) -> u32,
	GetLocaleName:           proc "system" (this: ^ITextFormat, localeName: [^]u16, nameSize: u32) -> win.HRESULT,
}

ITextLayout :: struct #raw_union {
	#subtype ITextFormat: ITextFormat,
	using Vtbl:           ^ITextLayout_VTable,
}
ITextLayout_VTable :: struct {
	using ITextFormat_VTable: ITextFormat_VTable,
	SetMaxWidth:              proc "system" (this: ^ITextLayout, maxWidth: f32) -> win.HRESULT,
	SetMaxHeight:             proc "system" (this: ^ITextLayout, maxHeight: f32) -> win.HRESULT,
	SetFontCollection:        proc "system" (
		this: ^ITextLayout,
		fontCollection: ^IFontCollection,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetFontFamilyName:        proc "system" (
		this: ^ITextLayout,
		fontFamilyName: win.wstring,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetFontWeight:            proc "system" (
		this: ^ITextLayout,
		fontWeight: FONT_WEIGHT,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetFontStyle:             proc "system" (
		this: ^ITextLayout,
		fontStyle: FONT_STYLE,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetFontStretch:           proc "system" (
		this: ^ITextLayout,
		fontStretch: FONT_STRETCH,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetFontSize:              proc "system" (this: ^ITextLayout, fontSize: f32, textRange: TEXT_RANGE) -> win.HRESULT,
	SetUnderline:             proc "system" (
		this: ^ITextLayout,
		hasUnderline: win.BOOL,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetStrikethrough:         proc "system" (
		this: ^ITextLayout,
		hasStrikethrough: win.BOOL,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetDrawingEffect:         proc "system" (
		this: ^ITextLayout,
		drawingEffect: ^win.IUnknown,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetInlineObject:          proc "system" (
		this: ^ITextLayout,
		inlineObject: ^IInlineObject,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetTypography:            proc "system" (
		this: ^ITextLayout,
		typography: ^ITypography,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetLocaleName:            proc "system" (
		this: ^ITextLayout,
		localeName: win.wstring,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	GetMaxWidth:              proc "system" (this: ^ITextLayout) -> f32,
	GetMaxHeight:             proc "system" (this: ^ITextLayout) -> f32,
	GetFontCollection1:       proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		fontCollection: ^^IFontCollection,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetFontFamilyNameLength1: proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		nameLength: ^u32,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetFontFamilyName1:       proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		fontFamilyName: [^]u16,
		nameSize: u32,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetFontWeight1:           proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		fontWeight: ^FONT_WEIGHT,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetFontStyle1:            proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		fontStyle: ^FONT_STYLE,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetFontStretch1:          proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		fontStretch: ^FONT_STRETCH,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetFontSize1:             proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		fontSize: ^f32,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetUnderline:             proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		hasUnderline: ^win.BOOL,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetStrikethrough:         proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		hasStrikethrough: ^win.BOOL,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetDrawingEffect:         proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		drawingEffect: ^^win.IUnknown,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetInlineObject:          proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		inlineObject: ^^IInlineObject,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetTypography:            proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		typography: ^^ITypography,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetLocaleNameLength1:     proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		nameLength: ^u32,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	GetLocaleName1:           proc "system" (
		this: ^ITextLayout,
		currentPosition: u32,
		localeName: [^]u16,
		nameSize: u32,
		textRange: ^TEXT_RANGE,
	) -> win.HRESULT,
	Draw:                     proc "system" (
		this: ^ITextLayout,
		clientDrawingContext: rawptr,
		renderer: ^ITextRenderer,
		originX: f32,
		originY: f32,
	) -> win.HRESULT,
	GetLineMetrics:           proc "system" (
		this: ^ITextLayout,
		lineMetrics: [^]LINE_METRICS,
		maxLineCount: u32,
		actualLineCount: ^u32,
	) -> win.HRESULT,
	GetMetrics:               proc "system" (this: ^ITextLayout, textMetrics: ^TEXT_METRICS) -> win.HRESULT,
	GetOverhangMetrics:       proc "system" (this: ^ITextLayout, overhangs: ^OVERHANG_METRICS) -> win.HRESULT,
	GetClusterMetrics:        proc "system" (
		this: ^ITextLayout,
		clusterMetrics: [^]CLUSTER_METRICS,
		maxClusterCount: u32,
		actualClusterCount: ^u32,
	) -> win.HRESULT,
	DetermineMinWidth:        proc "system" (this: ^ITextLayout, minWidth: ^f32) -> win.HRESULT,
	HitTestPoint:             proc "system" (
		this: ^ITextLayout,
		pointX: f32,
		pointY: f32,
		isTrailingHit: ^win.BOOL,
		isInside: ^win.BOOL,
		hitTestMetrics: ^HIT_TEST_METRICS,
	) -> win.HRESULT,
	HitTestTextPosition:      proc "system" (
		this: ^ITextLayout,
		textPosition: u32,
		isTrailingHit: win.BOOL,
		pointX: ^f32,
		pointY: ^f32,
		hitTestMetrics: ^HIT_TEST_METRICS,
	) -> win.HRESULT,
	HitTestTextRange:         proc "system" (
		this: ^ITextLayout,
		textPosition: u32,
		textLength: u32,
		originX: f32,
		originY: f32,
		hitTestMetrics: [^]HIT_TEST_METRICS,
		maxHitTestMetricsCount: u32,
		actualHitTestMetricsCount: ^u32,
	) -> win.HRESULT,
}

IPixelSnapping :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IPixelSnapping_VTable,
}
IPixelSnapping_VTable :: struct {
	using IUnknownVtbl:      win.IUnknownVtbl,
	IsPixelSnappingDisabled: proc "system" (
		this: ^IPixelSnapping,
		clientDrawingContext: rawptr,
		isDisabled: ^win.BOOL,
	) -> win.HRESULT,
	GetCurrentTransform:     proc "system" (
		this: ^IPixelSnapping,
		clientDrawingContext: rawptr,
		transform: ^MATRIX,
	) -> win.HRESULT,
	GetPixelsPerDip:         proc "system" (
		this: ^IPixelSnapping,
		clientDrawingContext: rawptr,
		pixelsPerDip: ^f32,
	) -> win.HRESULT,
}

ITextRenderer :: struct #raw_union {
	#subtype IPixelSnapping: IPixelSnapping,
	using Vtbl:              ^ITextRenderer_VTable,
}
ITextRenderer_VTable :: struct {
	using IPixelSnapping_VTable: IPixelSnapping_VTable,
	DrawGlyphRun:                proc "system" (
		this: ^ITextRenderer,
		clientDrawingContext: rawptr,
		baselineOriginX: f32,
		baselineOriginY: f32,
		measuringMode: MEASURING_MODE,
		glyphRun: ^GLYPH_RUN,
		glyphRunDescription: ^GLYPH_RUN_DESCRIPTION,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
	DrawUnderline:               proc "system" (
		this: ^ITextRenderer,
		clientDrawingContext: rawptr,
		baselineOriginX: f32,
		baselineOriginY: f32,
		underline: ^UNDERLINE,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
	DrawStrikethrough:           proc "system" (
		this: ^ITextRenderer,
		clientDrawingContext: rawptr,
		baselineOriginX: f32,
		baselineOriginY: f32,
		strikethrough: ^STRIKETHROUGH,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
	DrawInlineObject:            proc "system" (
		this: ^ITextRenderer,
		clientDrawingContext: rawptr,
		originX: f32,
		originY: f32,
		inlineObject: ^IInlineObject,
		isSideways: win.BOOL,
		isRightToLeft: win.BOOL,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
}

ITypography :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^ITypography_VTable,
}
ITypography_VTable :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	AddFontFeature:      proc "system" (this: ^ITypography, fontFeature: FONT_FEATURE) -> win.HRESULT,
	GetFontFeatureCount: proc "system" (this: ^ITypography) -> u32,
	GetFontFeature:      proc "system" (
		this: ^ITypography,
		fontFeatureIndex: u32,
		fontFeature: ^FONT_FEATURE,
	) -> win.HRESULT,
}

IGdiInterop :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IGdiInterop_VTable,
}
IGdiInterop_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

IInlineObject :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IInlineObject_VTable,
}
IInlineObject_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
	Draw:               proc "system" (
		this: ^IInlineObject,
		clientDrawingContext: rawptr,
		renderer: ^ITextRenderer,
		originX: f32,
		originY: f32,
		isSideways: win.BOOL,
		isRightToLeft: win.BOOL,
		clientDrawingEffect: ^win.IUnknown,
	) -> win.HRESULT,
	GetMetrics:         proc "system" (this: ^IInlineObject, metrics: ^INLINE_OBJECT_METRICS) -> win.HRESULT,
	GetOverhangMetrics: proc "system" (this: ^IInlineObject, overhangs: ^OVERHANG_METRICS) -> win.HRESULT,
	GetBreakConditions: proc "system" (
		this: ^IInlineObject,
		breakConditionBefore: ^BREAK_CONDITION,
		breakConditionAfter: ^BREAK_CONDITION,
	) -> win.HRESULT,
}

ITextAnalyzer :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^ITextAnalyzer_VTable,
}
ITextAnalyzer_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

INumberSubstitution :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^INumberSubstitution_VTable,
}
INumberSubstitution_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

// TODO: the methods are missing from the vtable, so GetGlyphRunOutline would call past its end if we implement this; add them in ID2D1SimplifiedGeometrySink order (d2d1.h) first.
IGeometrySink :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IGeometrySink_VTable,
}
IGeometrySink_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

IFontFallback :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontFallback_VTable,
}
IFontFallback_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}

IFontFallbackBuilder :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontFallbackBuilder_VTable,
}
IFontFallbackBuilder_VTable :: struct {
	using IUnknownVtbl: win.IUnknownVtbl,
}
