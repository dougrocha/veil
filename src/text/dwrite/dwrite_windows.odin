// Slots typed rawptr are methods we do not call. DirectWrite finds a method by its place in the vtable, so never
// remove or reorder a slot; give one its signature from dwrite.h, dwrite_1.h or dwrite_2.h before calling it.
package dwrite

import win "core:sys/windows"

foreign import dwrite "system:dwrite.lib"

@(default_calling_convention = "system", link_prefix = "DWrite")
foreign dwrite {
	CreateFactory :: proc(factoryType: FACTORY_TYPE, iid: ^win.GUID, factory: ^rawptr) -> win.HRESULT ---
}

E_NOCOLOR :: win.HRESULT(-0x7767AFF4)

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

@(rodata)
IFactory2_UUID := win.GUID{0x0439fc60, 0xca44, 0x4994, {0x8d, 0xee, 0x3a, 0x9a, 0xf7, 0xb7, 0x32, 0xec}}
@(rodata)
IFontFace2_UUID := win.GUID{0xd8b768ff, 0x64bc, 0x4e66, {0x98, 0x2b, 0xec, 0x8e, 0x87, 0xf6, 0x93, 0xf7}}
@(rodata)
IRenderingParams1_UUID := win.GUID{0x94413cf4, 0xa6fc, 0x4248, {0x8b, 0x50, 0x66, 0x74, 0x34, 0x8f, 0xca, 0xd3}}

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
	CreateCustomFontCollection:     rawptr,
	RegisterFontCollectionLoader:   rawptr,
	UnregisterFontCollectionLoader: rawptr,
	CreateFontFileReference:        rawptr,
	CreateCustomFontFileReference:  rawptr,
	CreateFontFace:                 rawptr,
	CreateRenderingParams:          proc "system" (
		this: ^IFactory,
		renderingParams: ^^IRenderingParams,
	) -> win.HRESULT,
	CreateMonitorRenderingParams:   proc "system" (
		this: ^IFactory,
		monitor: win.HMONITOR,
		renderingParams: ^^IRenderingParams,
	) -> win.HRESULT,
	CreateCustomRenderingParams:    rawptr,
	RegisterFontFileLoader:         rawptr,
	UnregisterFontFileLoader:       rawptr,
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
	GetGdiInterop:                  rawptr,
	CreateTextLayout:               proc "system" (
		this: ^IFactory,
		text: [^]u16,
		stringLength: u32,
		textFormat: ^ITextFormat,
		maxWidth: f32,
		maxHeight: f32,
		textLayout: ^^ITextLayout,
	) -> win.HRESULT,
	CreateGdiCompatibleTextLayout:  rawptr,
	CreateEllipsisTrimmingSign:     proc "system" (
		this: ^IFactory,
		textFormat: ^ITextFormat,
		trimmingSign: ^^IInlineObject,
	) -> win.HRESULT,
	CreateTextAnalyzer:             rawptr,
	CreateNumberSubstitution:       rawptr,
	CreateGlyphRunAnalysis:         rawptr,
}

IFactory1 :: struct #raw_union {
	#subtype IFactory: IFactory,
	using Vtbl:        ^IFactory1_VTable,
}
IFactory1_VTable :: struct {
	using IFactory_VTable:        IFactory_VTable,
	GetEudcFontCollection:        rawptr,
	CreateCustomRenderingParams1: rawptr,
}

IFactory2 :: struct #raw_union {
	#subtype IFactory1: IFactory1,
	using Vtbl:         ^IFactory2_VTable,
}
IFactory2_VTable :: struct {
	using IFactory1_VTable:       IFactory1_VTable,
	GetSystemFontFallback:        rawptr,
	CreateFontFallbackBuilder:    rawptr,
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
	CreateCustomRenderingParams2: rawptr,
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
	GetFontFamilyCount:  rawptr,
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
	GetFontCollection:  rawptr,
	GetFontCount:       rawptr,
	GetFont:            rawptr,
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
	GetMatchingFonts:       rawptr,
}

IFont :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFont_VTable,
}
IFont_VTable :: struct {
	using IUnknownVtbl:      win.IUnknownVtbl,
	GetFontFamily:           proc "system" (this: ^IFont, fontFamily: ^^IFontFamily) -> win.HRESULT,
	GetWeight:               proc "system" (this: ^IFont) -> FONT_WEIGHT,
	GetStretch:              rawptr,
	GetStyle:                rawptr,
	IsSymbolFont:            rawptr,
	GetFaceNames:            rawptr,
	GetInformationalStrings: rawptr,
	GetSimulations:          rawptr,
	GetMetrics:              rawptr,
	HasCharacter:            rawptr,
	CreateFontFace:          proc "system" (this: ^IFont, fontFace: ^^IFontFace) -> win.HRESULT,
}

IFontFace :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^IFontFace_VTable,
}
IFontFace_VTable :: struct {
	using IUnknownVtbl:           win.IUnknownVtbl,
	GetType:                      rawptr,
	GetFiles:                     rawptr,
	GetIndex:                     rawptr,
	GetSimulations:               rawptr,
	IsSymbolFont:                 rawptr,
	GetMetrics:                   proc "system" (this: ^IFontFace, fontFaceMetrics: ^FONT_METRICS),
	GetGlyphCount:                rawptr,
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
	TryGetFontTable:              rawptr,
	ReleaseFontTable:             rawptr,
	GetGlyphRunOutline:           rawptr,
	GetRecommendedRenderingMode:  rawptr,
	GetGdiCompatibleMetrics:      rawptr,
	GetGdiCompatibleGlyphMetrics: rawptr,
}

IFontFace1 :: struct #raw_union {
	#subtype IFontFace: IFontFace,
	using Vtbl:         ^IFontFace1_VTable,
}
IFontFace1_VTable :: struct {
	using IFontFace_VTable:        IFontFace_VTable,
	GetMetrics1:                   rawptr,
	GetGdiCompatibleMetrics1:      rawptr,
	GetCaretMetrics:               rawptr,
	GetUnicodeRanges:              rawptr,
	IsMonospacedFont:              rawptr,
	GetDesignGlyphAdvances:        proc "system" (
		this: ^IFontFace1,
		glyphCount: u32,
		glyphIndices: [^]u16,
		glyphAdvances: [^]i32,
		isSideways: win.BOOL,
	) -> win.HRESULT,
	GetGdiCompatibleGlyphAdvances: rawptr,
	GetKerningPairAdjustments:     rawptr,
	HasKerningPairs:               rawptr,
	GetRecommendedRenderingMode1:  rawptr,
	GetVerticalGlyphVariants:      rawptr,
	HasVerticalGlyphVariants:      rawptr,
}

IFontFace2 :: struct #raw_union {
	#subtype IFontFace1: IFontFace1,
	using Vtbl:          ^IFontFace2_VTable,
}
IFontFace2_VTable :: struct {
	using IFontFace1_VTable:      IFontFace1_VTable,
	IsColorFont:                  proc "system" (this: ^IFontFace2) -> win.BOOL,
	GetColorPaletteCount:         rawptr,
	GetPaletteEntryCount:         rawptr,
	GetPaletteEntries:            rawptr,
	GetRecommendedRenderingMode2: rawptr,
}

ILocalizedStrings :: struct #raw_union {
	#subtype IUnknown: win.IUnknown,
	using Vtbl:        ^ILocalizedStrings_VTable,
}
ILocalizedStrings_VTable :: struct {
	using IUnknownVtbl:  win.IUnknownVtbl,
	GetCount:            rawptr,
	FindLocaleName:      proc "system" (
		this: ^ILocalizedStrings,
		localeName: win.wstring,
		index: ^u32,
		exists: ^win.BOOL,
	) -> win.HRESULT,
	GetLocaleNameLength: rawptr,
	GetLocaleName:       rawptr,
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
	GetRenderingMode:    rawptr,
}

IRenderingParams1 :: struct #raw_union {
	#subtype IRenderingParams: IRenderingParams,
	using Vtbl:                ^IRenderingParams1_VTable,
}
IRenderingParams1_VTable :: struct {
	using IRenderingParams_VTable: IRenderingParams_VTable,
	GetGrayscaleEnhancedContrast:  proc "system" (this: ^IRenderingParams1) -> f32,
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
	GetAlphaBlendParams:   rawptr,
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

TEXT_ALIGNMENT :: enum u32 {
	LEADING,
	TRAILING,
	CENTER,
	JUSTIFIED,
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
	SetParagraphAlignment:   rawptr,
	SetWordWrapping:         proc "system" (this: ^ITextFormat, wordWrapping: WORD_WRAPPING) -> win.HRESULT,
	SetReadingDirection:     rawptr,
	SetFlowDirection:        rawptr,
	SetIncrementalTabStop:   rawptr,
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
	GetTextAlignment:        rawptr,
	GetParagraphAlignment:   rawptr,
	GetWordWrapping:         rawptr,
	GetReadingDirection:     rawptr,
	GetFlowDirection:        rawptr,
	GetIncrementalTabStop:   rawptr,
	GetTrimming:             rawptr,
	GetLineSpacing:          rawptr,
	GetFontCollection:       rawptr,
	GetFontFamilyNameLength: rawptr,
	GetFontFamilyName:       rawptr,
	GetFontWeight:           rawptr,
	GetFontStyle:            rawptr,
	GetFontStretch:          rawptr,
	GetFontSize:             rawptr,
	GetLocaleNameLength:     rawptr,
	GetLocaleName:           rawptr,
}

ITextLayout :: struct #raw_union {
	#subtype ITextFormat: ITextFormat,
	using Vtbl:           ^ITextLayout_VTable,
}
ITextLayout_VTable :: struct {
	using ITextFormat_VTable: ITextFormat_VTable,
	SetMaxWidth:              proc "system" (this: ^ITextLayout, maxWidth: f32) -> win.HRESULT,
	SetMaxHeight:             proc "system" (this: ^ITextLayout, maxHeight: f32) -> win.HRESULT,
	SetFontCollection:        rawptr,
	SetFontFamilyName:        rawptr,
	SetFontWeight:            proc "system" (
		this: ^ITextLayout,
		fontWeight: FONT_WEIGHT,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetFontStyle:             rawptr,
	SetFontStretch:           rawptr,
	SetFontSize:              rawptr,
	SetUnderline:             rawptr,
	SetStrikethrough:         rawptr,
	SetDrawingEffect:         rawptr,
	SetInlineObject:          rawptr,
	SetTypography:            proc "system" (
		this: ^ITextLayout,
		typography: ^ITypography,
		textRange: TEXT_RANGE,
	) -> win.HRESULT,
	SetLocaleName:            rawptr,
	GetMaxWidth:              rawptr,
	GetMaxHeight:             rawptr,
	GetFontCollection1:       rawptr,
	GetFontFamilyNameLength1: rawptr,
	GetFontFamilyName1:       rawptr,
	GetFontWeight1:           rawptr,
	GetFontStyle1:            rawptr,
	GetFontStretch1:          rawptr,
	GetFontSize1:             rawptr,
	GetUnderline:             rawptr,
	GetStrikethrough:         rawptr,
	GetDrawingEffect:         rawptr,
	GetInlineObject:          rawptr,
	GetTypography:            rawptr,
	GetLocaleNameLength1:     rawptr,
	GetLocaleName1:           rawptr,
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
	GetOverhangMetrics:       rawptr,
	GetClusterMetrics:        proc "system" (
		this: ^ITextLayout,
		clusterMetrics: [^]CLUSTER_METRICS,
		maxClusterCount: u32,
		actualClusterCount: ^u32,
	) -> win.HRESULT,
	DetermineMinWidth:        rawptr,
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
	GetFontFeatureCount: rawptr,
	GetFontFeature:      rawptr,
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
	GetOverhangMetrics: rawptr,
	GetBreakConditions: rawptr,
}
