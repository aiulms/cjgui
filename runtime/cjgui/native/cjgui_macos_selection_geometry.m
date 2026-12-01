#import "cjgui_macos_selection_geometry.h"

#include <math.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>

@implementation CjguiSelectionPaintGeometry
@end

static CjguiSelectionPaintGeometry *CjguiCompletedSelectionPaintGeometry(
    NSArray<NSValue *> *rects, CjguiSelectionPaintGeometryCompletion completion) {
    CjguiSelectionPaintGeometry *result = [[CjguiSelectionPaintGeometry alloc] init];
    result.rects = rects; result.completion = completion;
    return result;
}

// Explicit line height can add leading above the glyphs. Use the baseline(s)
// and font metrics of the already prepared line for paint, keeping its full
// line fragment rectangle for layout, hit testing and movement.
CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiTextSelectionLineRect(NSTextStorage *storage,
    NSLayoutManager *layout, NSRange lineGlyphs, NSRect line) {
    if (lineGlyphs.length == 0) return line;
    NSRange characters = [layout characterRangeForGlyphRange:lineGlyphs actualGlyphRange:NULL];
    if (characters.location == NSNotFound || NSMaxRange(characters) > storage.length)
        return line;
    __block CGFloat top = CGFLOAT_MAX, bottom = -CGFLOAT_MAX;
    [storage enumerateAttribute:NSFontAttributeName inRange:characters options:0
        usingBlock:^(id value, NSRange run, BOOL *stop) {
            (void)stop;
            if (![value isKindOfClass:NSFont.class]) return;
            NSFont *font = value;
            NSUInteger glyph = [layout glyphIndexForCharacterAtIndex:run.location];
            if (!NSLocationInRange(glyph, lineGlyphs)) return;
            CGFloat baseline = NSMinY(line) + [layout locationForGlyphAtIndex:glyph].y;
            top = MIN(top, baseline - font.ascender);
            bottom = MAX(bottom, baseline - font.descender);
        }];
    top = MAX(top, NSMinY(line));
    bottom = MIN(bottom, NSMaxY(line));
    if (!(top < bottom)) return line;
    if (getenv("CJGUI_LINE_PAINT_TRACE")) {
        static _Atomic(uint32_t) count = 0;
        if (atomic_fetch_add_explicit(&count, 1, memory_order_relaxed) < 128) {
            CGFloat baseline = NSMinY(line) + [layout locationForGlyphAtIndex:lineGlyphs.location].y;
            fprintf(stderr, "CJGUI_LINE_PAINT chars=%lu:%lu baseline=%.2f line=%.2f:%.2f paint=%.2f:%.2f\n",
                (unsigned long)characters.location, (unsigned long)NSMaxRange(characters),
                baseline, NSMinY(line), NSMaxY(line), top, bottom);
        }
    }
    return NSMakeRect(NSMinX(line), top, NSWidth(line), bottom - top);
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiSelectionPaintGeometry *CjguiTextSelectionGeometry(
    NSTextStorage *storage, NSLayoutManager *layout, NSTextContainer *container,
    NSRange characters, NSRect textRect, NSRect visible, BOOL alignToTextLine) {
    if (characters.length == 0 || NSIsEmptyRect(visible)) return nil;
    if (!storage || !layout || !container ||
        characters.location > storage.length ||
        characters.length > storage.length - characters.location) return nil;
    NSRange selectedGlyphs = [layout glyphRangeForCharacterRange:characters actualCharacterRange:NULL];
    if (selectedGlyphs.location == NSNotFound || selectedGlyphs.length == 0 ||
        selectedGlyphs.location > layout.numberOfGlyphs ||
        selectedGlyphs.length > layout.numberOfGlyphs - selectedGlyphs.location) return nil;
    NSRect visibleLocal = NSOffsetRect(visible, -NSMinX(textRect), -NSMinY(textRect));
    NSRange visibleGlyphs = [layout glyphRangeForBoundingRect:visibleLocal inTextContainer:container];
    NSRange glyphs = NSIntersectionRange(selectedGlyphs, visibleGlyphs);
    NSMutableArray<NSValue *> *rects = [NSMutableArray array];
    [layout enumerateLineFragmentsForGlyphRange:glyphs usingBlock:^(NSRect lineRect, NSRect usedRect,
        NSTextContainer *lineContainer, NSRange lineGlyphs, BOOL *lineStop) {
        (void)usedRect; (void)lineContainer;
        NSRange onLine = NSIntersectionRange(glyphs, lineGlyphs);
        if (onLine.length == 0) return;
        NSRect paintLine = alignToTextLine ? CjguiTextSelectionLineRect(storage, layout, lineGlyphs, lineRect) : lineRect;
        [layout enumerateEnclosingRectsForGlyphRange:onLine withinSelectedGlyphRange:selectedGlyphs
            inTextContainer:container usingBlock:^(NSRect rect, BOOL *stop) {
                if (alignToTextLine && !NSIsEmptyRect(rect)) {
                    rect.origin.y = NSMinY(paintLine);
                    rect.size.height = NSHeight(paintLine);
                }
                NSRect clipped = NSIntersectionRect(
                    NSOffsetRect(rect, NSMinX(textRect), NSMinY(textRect)), visible);
                if (!NSIsEmptyRect(clipped)) [rects addObject:[NSValue valueWithRect:clipped]];
                if (rects.count > 1024) { *stop = YES; *lineStop = YES; }
            }];
    }];
    if (rects.count > 1024) return nil;
    if (rects.count != 0) return CjguiCompletedSelectionPaintGeometry(
        rects, CjguiSelectionPaintGeometryCompleteVisible);

    // An empty visible enumeration alone proves nothing. For this exceptional
    // case, inspect the original selected glyphs in the SAME completed source
    // graph. Only complete, nonempty, finite platform coverage which is wholly
    // removed by the current clip can authorize an empty paint result.
    if (layout.firstUnlaidCharacterIndex < storage.length) return nil;
    NSRange coveredCharacters = [layout characterRangeForGlyphRange:selectedGlyphs actualGlyphRange:NULL];
    if (coveredCharacters.location == NSNotFound || coveredCharacters.location > characters.location ||
        NSMaxRange(coveredCharacters) < NSMaxRange(characters)) return nil;
    __block NSUInteger lines = 0, enclosingCount = 0, coveredGlyphs = 0;
    __block BOOL unresolved = NO, hadUnclippedCoverage = NO;
    [layout enumerateLineFragmentsForGlyphRange:selectedGlyphs usingBlock:^(NSRect lineRect,
        NSRect usedRect, NSTextContainer *lineContainer, NSRange lineGlyphs, BOOL *lineStop) {
        (void)usedRect;
        NSRange onLine = NSIntersectionRange(selectedGlyphs, lineGlyphs);
        if (lineContainer != container || onLine.length == 0 || ++lines > 1024) {
            unresolved = YES; *lineStop = YES; return;
        }
        coveredGlyphs += onLine.length;
        NSRect paintLine = alignToTextLine ? CjguiTextSelectionLineRect(storage, layout, lineGlyphs, lineRect) : lineRect;
        [layout enumerateEnclosingRectsForGlyphRange:onLine withinSelectedGlyphRange:selectedGlyphs
            inTextContainer:container usingBlock:^(NSRect rect, BOOL *stop) {
                if (++enclosingCount > 1024 || !isfinite(rect.origin.x) || !isfinite(rect.origin.y) ||
                    !isfinite(rect.size.width) || !isfinite(rect.size.height)) {
                    unresolved = YES; *stop = YES; *lineStop = YES; return;
                }
                if (NSIsEmptyRect(rect)) return;
                if (alignToTextLine) {
                    rect.origin.y = NSMinY(paintLine);
                    rect.size.height = NSHeight(paintLine);
                }
                hadUnclippedCoverage = YES;
                NSRect world = NSOffsetRect(rect, NSMinX(textRect), NSMinY(textRect));
                if (!NSIsEmptyRect(NSIntersectionRect(world, visible))) {
                    // A visible rectangle missing from the first enumeration
                    // is an unresolved discrepancy, never a clipped-empty win.
                    unresolved = YES; *stop = YES; *lineStop = YES;
                }
            }];
    }];
    if (unresolved || !hadUnclippedCoverage || coveredGlyphs != selectedGlyphs.length) return nil;
    return CjguiCompletedSelectionPaintGeometry(@[], CjguiSelectionPaintGeometryCompleteClippedEmpty);
}
