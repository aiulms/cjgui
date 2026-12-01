#pragma once

#import "cjgui_macos_native_private.h"
#import <AppKit/AppKit.h>

// Both accepted owner declarations and an installed input proxy paint the
// same selected character range from its own prepared graph. TextKit's glyph
// bounding box omits the selected blank tail; whole-range enclosing queries
// can also coalesce several wrapped lines. Enumerate actual visible lines,
// keeping the original selected glyph range for the platform's endpoint rules.
typedef NS_ENUM(NSUInteger, CjguiSelectionPaintGeometryCompletion) {
    CjguiSelectionPaintGeometryCompleteVisible = 1,
    CjguiSelectionPaintGeometryCompleteClippedEmpty = 2
};

@interface CjguiSelectionPaintGeometry : NSObject
@property(nonatomic, copy) NSArray<NSValue *> *rects;
@property(nonatomic, assign) CjguiSelectionPaintGeometryCompletion completion;
@end

// The caller lends one coherent TextKit graph for the duration of the
// operation. Both queries can cause layout and run on the owning thread.
CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiTextSelectionLineRect(NSTextStorage *storage,
    NSLayoutManager *layout, NSRange lineGlyphs, NSRect line);
CJGUI_MACOS_NATIVE_PRIVATE CjguiSelectionPaintGeometry *CjguiTextSelectionGeometry(
    NSTextStorage *storage, NSLayoutManager *layout, NSTextContainer *container,
    NSRange characters, NSRect textRect, NSRect visible, BOOL alignToTextLine);
