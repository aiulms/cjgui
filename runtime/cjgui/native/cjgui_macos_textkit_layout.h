#pragma once

#import <AppKit/AppKit.h>
#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"

@class CJGuiInternalSession;
@class CjguiPositionLine;
#define CjguiDeclaredPaintFontAttribute @"cjgui.declaredPaintFont"

typedef struct {
    NSRect contentRect;
    NSUInteger lineCount;
    BOOL ellipsized;
} CjguiReadonlyTextPaintFacts;

// Layout, temporary paint and position cache stay on the graph's owner
// thread. Worker graphs become readable here only after their handoff.
@interface CjguiPreparedTextNodeLayout : NSObject
@property(nonatomic, readonly, strong) NSTextStorage *storage;
@property(nonatomic, readonly, strong) NSLayoutManager *layoutManager;
@property(nonatomic, readonly, strong) NSTextContainer *container;
@property(nonatomic, readonly, assign) NSRect textRect;
@property(nonatomic, readonly, assign) CjguiReadonlyTextPaintFacts readonlyTextPaintFacts;
// Content alignment is part of the layout identity: the same text/size with a
// different horizontal or vertical alignment is a different immutable layout.
@property(nonatomic, readonly, assign) int64_t contentAlignX;
@property(nonatomic, readonly, assign) int64_t contentAlignY;
// TextKit does not supply a truncation token when the last visible paragraph
// ends in a hard break. Shape that entire terminal paint line together, so
// contextual fallback, kerning and fractional glyph positions remain coherent.
// The original storage remains the full source; this is only a paint layout.
// Geometry is immutable after publication. A paint-only candidate may borrow it,
// with scoped temporary colours restored before returning to the owner.
@property(nonatomic, readonly, copy) NSString *metricSignature;
@property(nonatomic, readonly, copy) NSAttributedString *paintOverlay;
// Captured at prepare time because an empty value has no glyph to measure, and
// asking the storage for the attribute at index 0 throws on zero length.
@property(nonatomic, readonly, assign) CGFloat defaultLineHeight;
@property(nonatomic, readonly, assign) CGFloat sourceScroll;
// The lease follows the retained layout, not the scene or a borrowed pointer.
@property(nonatomic, readonly, assign) uint64_t positionLease;
@property(nonatomic, readonly, weak) CJGuiInternalSession *diagnosticSession;
@end

typedef struct {
    NSRect textRect;
    NSSize containerSize;
    CGFloat lineHeightPoints;
    CGFloat containerPadding;
    NSLineBreakMode containerLineBreakMode;
    NSUInteger containerMaximumNumberOfLines;
    BOOL containerHeightTracksTextView;
    BOOL sourceGraphConfigurationPresent;
    BOOL layoutAllowsNonContiguous;
    BOOL layoutUsesFontLeading;
    BOOL layoutShowsInvisibleCharacters;
    BOOL layoutShowsControlCharacters;
} CjguiTextWorkerLayoutOptions;

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiNextPreparedTextPositionLease(void);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextLayoutBindPosition(CjguiPreparedTextNodeLayout *layout,
    CJGuiInternalSession *diagnosticSession);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextLayoutRecordMetricSignature(CjguiPreparedTextNodeLayout *layout, NSString *signature);

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiTextLayoutWrapExisting(
    NSTextStorage *storage, NSLayoutManager *manager, NSTextContainer *container, NSRect textRect);

CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiReadonlyTextLineLimit(CjguiInternalRendererComposableNode raw);

CJGUI_MACOS_NATIVE_PRIVATE id CjguiFreezeRasterAttributeValue(id value, NSUInteger depth);

CJGUI_MACOS_NATIVE_PRIVATE NSArray<NSDictionary *> *CjguiFreezeRasterAttributeRuns(
    NSTextStorage *storage, NSAttributedString **outAttributedBody);

CJGUI_MACOS_NATIVE_PRIVATE NSArray<NSDictionary *> *CjguiFreezeTemporaryAttributeRuns(
    NSLayoutManager *layoutManager, NSUInteger length);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiDrawPreparedGlyphs(CjguiPreparedTextNodeLayout *p, NSRange glyphs, NSPoint origin);

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiTextLayoutCreateForNode(
    CjguiInternalRendererComposableNode node, NSRect textRect, NSAttributedString *frozenText,
    NSFont *baseFont, CJGuiInternalSession *diagnosticSession, uint64_t positionLease,
    NS_NOESCAPE void (^geometryBuilt)(void));

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiPaintLayout(CjguiPreparedTextNodeLayout *geometry,NSAttributedString *paint);

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiTextLayoutCreateSealed(
    NSAttributedString *attributedBody, NSDictionary *description,
    NSArray<NSDictionary *> *temporaryAttributeRuns);

CJGUI_MACOS_NATIVE_PRIVATE CjguiPreparedTextNodeLayout *CjguiTextLayoutCreateForWorker(
    CjguiTextWorkerLayoutOptions settings, NSAttributedString *attributedBody,
    NSFont *baseFont, NSString *metricSignature, NSArray<NSDictionary *> *temporaryAttributeRuns);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiTextPreparationForceCompleteLayout(CjguiPreparedTextNodeLayout *layout);

typedef NS_ENUM(uint32_t, CjguiTextPositionWork) {
    CjguiTextPositionCacheHit,
    CjguiTextPositionBuildStarted,
    CjguiTextPositionBuilt,
};

typedef uint64_t (*CjguiTextPositionReporter)(CjguiPreparedTextNodeLayout *, CjguiTextPositionWork, uint64_t);

@interface CjguiPositionLine : NSObject
@property(nonatomic, readonly, strong) NSData *primary;
@property(nonatomic, readonly, strong) NSData *alternate;
@property(nonatomic, readonly, strong) NSData *stops;
@property(nonatomic, readonly, assign) NSRange glyphs;
@property(nonatomic, readonly, assign) NSRange characters;
@property(nonatomic, readonly, assign) NSRect rect;
@property(nonatomic, readonly, assign) BOOL extra;
@end

typedef struct {
    NSUInteger character;
    double x;
    uint32_t branch;
    uint32_t platformOrdinal;
} CjguiPositionStop;

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiPositionIsBoundary(NSString *text, NSUInteger character);
CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiPositionStopId(CjguiPositionLine *line, NSUInteger ordinal);
CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiPositionFind(CjguiPositionLine *line, NSUInteger character, uint32_t branch);
CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiPositionStepWithinLine(CjguiPositionLine *line, NSUInteger ordinal, BOOL forward);
CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiPositionNearest(CjguiPositionLine *line, double x);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiIsHardLineTerminatorBefore(NSString *text, NSUInteger character);
CJGUI_MACOS_NATIVE_PRIVATE CGFloat CjguiMultilineTerminalInsertionX(NSLayoutManager *layout, NSUInteger length,
                                               NSUInteger glyph, NSRect line);
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiTextLayoutLineForGlyph(
    CjguiPreparedTextNodeLayout *p, NSUInteger glyph, BOOL extra, CjguiPositionLine **out, CjguiTextPositionReporter report);
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiTextLayoutResolvePosition(
    CjguiPreparedTextNodeLayout *p, NSUInteger character, uint32_t side,
    uint64_t lease, uint64_t id, CjguiPositionLine **outLine, NSUInteger *outOrdinal, CjguiTextPositionReporter report);
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiTextLayoutAdjacentLine(CjguiPreparedTextNodeLayout *p,
    CjguiPositionLine *line, BOOL forward, CjguiPositionLine **out, BOOL *boundary, CjguiTextPositionReporter report);
