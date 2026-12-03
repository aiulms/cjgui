#pragma once

// Text geometry primitives shared by the accepted-scene, caret, selection and
// text-preparation paths: UTF-8/UTF-16 offset conversion, boundary admission,
// attributed-run identity, and the TextKit decoration/selection rect
// accessors. Pure functions over a caller-lent layout; no session, scene or
// drawable ownership lives here.

#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"
#import "cjgui_macos_selection_geometry.h"
#import "cjgui_macos_text_style_wire.h"
#import "cjgui_macos_textkit_layout.h"

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiStrictUtf8Boundary(const char *utf8, NSUInteger utf8Length, NSUInteger byteOffset);

CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiComposableUtf16OffsetForByte(const char *utf8, NSUInteger utf8Length,
                                                                        NSUInteger byteOffset);

CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiByteOffsetForUtf16Index(NSString *text, const char *utf8,
                                                                  NSUInteger utf8Length, NSUInteger charIndex);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiAcceptedTextVisibilityUtf8Offset(NSString *body, NSUInteger utf16Offset,
                                                                     NSUInteger *outUtf8Offset);

CJGUI_MACOS_NATIVE_PRIVATE NSData *CjguiStableUtf8CString(NSString *text);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableTextWithinLayoutBudget(const char *value);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiAttributedTextRasterAttributesEqual(NSAttributedString *left,
                                                                        NSAttributedString *right);

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiSelectionGeometryTextHash(NSString *text);

// Selection paint colour for a decoded style run. The platform colour stays a
// system AppKit value; the run contributes only its own sRGB fields.
CJGUI_MACOS_NATIVE_PRIVATE NSColor *CjguiComposablePlatformSelectionColor(void);

CJGUI_MACOS_NATIVE_PRIVATE NSColor *CjguiSelectionBackgroundColorForRun(const CjguiInternalTextStyleRun *run);

#ifdef CJGUI_INTERNAL_TESTING
CJGUI_MACOS_NATIVE_PRIVATE CGRect CjguiMapMultilineDiagnosticRect(CGRect rect, CGAffineTransform transform);
#endif

static inline NSRect CjguiPreparedTextDecorationLine(CjguiPreparedTextNodeLayout *prepared,
    NSRange lineGlyphs, NSRect line) {
    return CjguiTextSelectionLineRect(prepared.storage, prepared.layoutManager, lineGlyphs, line);
}

static inline CjguiSelectionPaintGeometry *CjguiPreparedSelectionPaintGeometry(
    CjguiPreparedTextNodeLayout *prepared, NSRange characters, NSRect textRect,
    NSRect visible, BOOL alignToTextLine) {
    return CjguiTextSelectionGeometry(prepared.storage, prepared.layoutManager,
        prepared.container, characters, textRect, visible, alignToTextLine);
}
