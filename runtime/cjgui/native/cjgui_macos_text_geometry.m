// runtime/cjgui/native/cjgui_macos_text_geometry.m
//
// Text geometry primitives. Bodies below are moved verbatim from
// cjgui_internal_renderer.m by the module split; behaviour is unchanged. Each
// function reads only system frameworks, cjgui_internal_renderer.h, and the
// declarations of the sibling cjgui_macos_* modules, so it owns no session,
// scene, drawable or Metal state.

#import "cjgui_macos_text_geometry.h"

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

#include <string.h>


// Bound an ordinary composable text candidate before full TextKit shaping,
// focused layout or raster preparation. A range-backed editor normally sends
// a smaller viewport, but direct consumers must receive the same refusal.
enum { CjguiComposableLayoutMaxUtf8Bytes = 262144, CjguiComposableLayoutMaxParagraphBytes = 131072 };
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableTextWithinLayoutBudget(const char *value) {
    if (!value) return YES;
    size_t length = strnlen(value, CjguiComposableLayoutMaxUtf8Bytes + 1u);
    if (length > CjguiComposableLayoutMaxUtf8Bytes) return NO;
    size_t paragraphBytes = 0;
    for (size_t index = 0; index < length; index++) {
        if (value[index] == '\n' || value[index] == '\r') {
            paragraphBytes = 0;
        } else if (++paragraphBytes > CjguiComposableLayoutMaxParagraphBytes) {
            return NO;
        }
    }
    return YES;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiAttributedTextRasterAttributesEqual(NSAttributedString *left,
                                                       NSAttributedString *right) {
    if (!left || !right || left.length != right.length || ![left.string isEqualToString:right.string]) return NO;
    NSUInteger cursor = 0;
    while (cursor < left.length) {
        NSRange leftRange = NSMakeRange(0, 0), rightRange = NSMakeRange(0, 0);
        NSDictionary *leftAttributes = [left attributesAtIndex:cursor effectiveRange:&leftRange];
        NSDictionary *rightAttributes = [right attributesAtIndex:cursor effectiveRange:&rightRange];
        if (![leftAttributes isEqualToDictionary:rightAttributes]) return NO;
        NSUInteger next = MIN(NSMaxRange(leftRange), NSMaxRange(rightRange));
        if (next <= cursor) return NO;
        // Attribute values alone are insufficient: the drawing source also
        // records the effective run boundaries, including NSOriginalFont.
        if (NSMaxRange(leftRange) != NSMaxRange(rightRange)) return NO;
        cursor = next;
    }
    return YES;
}

// Build the attributed string for a node: base attributes plus every run. With
// runCount == 0 this yields exactly the base attributes the single-style path
// uses, which is what makes the "one run covering the whole text" comparison a
// real equivalence check rather than a tautology.
// The product speaks UTF-8 byte offsets (that is what the SourceMap is built
// on), but NSRange is measured in UTF-16 code units. Treating bytes as units
// shifted every run after the first non-ASCII character, so a link or an inline
// code span was coloured in the wrong place (or not visibly at all).
CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiComposableUtf16OffsetForByte(const char *utf8, NSUInteger utf8Length,
                                                    NSUInteger byteOffset) {
    if (!utf8) return 0;
    NSUInteger clamped = MIN(byteOffset, utf8Length);
    while (clamped > 0) {
        NSString *prefix = [[NSString alloc] initWithBytes:utf8 length:clamped encoding:NSUTF8StringEncoding];
        if (prefix) return prefix.length;
        // A mid-scalar offset cannot be honoured: walk back to a boundary.
        clamped--;
    }
    return 0;
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiSelectionGeometryTextHash(NSString *text) {
    NSData *bytes = [(text ?: @"") dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!bytes) return 0;
    uint64_t hash = UINT64_C(1469598103934665603);
    const uint8_t *cursor = bytes.bytes;
    for (NSUInteger index = 0; index < bytes.length; index++) {
        hash ^= cursor[index];
        hash *= UINT64_C(1099511628211);
    }
    return hash;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiAcceptedTextVisibilityUtf8Offset(NSString *body, NSUInteger utf16Offset,
                                                  NSUInteger *outUtf8Offset) {
    if (!body || !outUtf8Offset || utf16Offset > body.length) return NO;
    NSUInteger index = 0;
    NSUInteger bytes = 0;
    while (index < utf16Offset) {
        unichar first = [body characterAtIndex:index];
        if (first >= 0xD800 && first <= 0xDBFF) {
            if (index + 1 >= body.length || index + 1 >= utf16Offset) return NO;
            unichar second = [body characterAtIndex:index + 1];
            if (second < 0xDC00 || second > 0xDFFF) return NO;
            bytes += 4;
            index += 2;
            continue;
        }
        if (first >= 0xDC00 && first <= 0xDFFF) return NO;
        bytes += first <= 0x7F ? 1 : (first <= 0x7FF ? 2 : 3);
        index++;
    }
    *outUtf8Offset = bytes;
    return YES;
}

#ifdef CJGUI_INTERNAL_TESTING
CJGUI_MACOS_NATIVE_PRIVATE CGRect CjguiMapMultilineDiagnosticRect(CGRect rect, CGAffineTransform transform) {
    CGPoint corners[4] = {
        CGPointApplyAffineTransform(CGPointMake(CGRectGetMinX(rect), CGRectGetMinY(rect)), transform),
        CGPointApplyAffineTransform(CGPointMake(CGRectGetMaxX(rect), CGRectGetMinY(rect)), transform),
        CGPointApplyAffineTransform(CGPointMake(CGRectGetMinX(rect), CGRectGetMaxY(rect)), transform),
        CGPointApplyAffineTransform(CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect)), transform),
    };
    CGFloat minX = corners[0].x, maxX = corners[0].x, minY = corners[0].y, maxY = corners[0].y;
    for (NSUInteger index = 1; index < 4; index++) {
        minX = MIN(minX, corners[index].x); maxX = MAX(maxX, corners[index].x);
        minY = MIN(minY, corners[index].y); maxY = MAX(maxY, corners[index].y);
    }
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}
#endif

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiStrictUtf8Boundary(const char *utf8, NSUInteger utf8Length, NSUInteger byteOffset) {
    if (byteOffset > utf8Length) return NO;
    if (byteOffset == 0 || byteOffset == utf8Length) return YES;
    return (utf8[byteOffset] & 0xC0) != 0x80; // continuation byte ⇒ 标量内部
}

// UTF-16 char index → UTF-8 byte offset，严格边界（越界/负 ⇒ NSNotFound 语义）。
// 对 text.UTF8String 前缀线性累积，与既有 caret 路径同一换算事实。
CJGUI_MACOS_NATIVE_PRIVATE NSUInteger CjguiByteOffsetForUtf16Index(NSString *text, const char *utf8,
                                               NSUInteger utf8Length, NSUInteger charIndex) {
    if (charIndex == 0) return 0;
    if (charIndex > text.length) return NSNotFound;
    NSString *prefix = [text substringToIndex:charIndex];
    NSUInteger byte = [prefix lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (byte == 0 && charIndex > 0) return NSNotFound;
    (void)utf8; (void)utf8Length;
    return byte;
}

// Cangjie converts the returned CString after a cross-thread foreign call
// returns. NSString.UTF8String is not a suitable borrowed ABI value across
// that boundary, so retain a NUL-terminated byte copy on the session instead.
CJGUI_MACOS_NATIVE_PRIVATE NSData *CjguiStableUtf8CString(NSString *text) {
    NSData *encoded = [(text ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *stable = [NSMutableData dataWithCapacity:encoded.length + 1];
    [stable appendData:encoded];
    const uint8_t terminator = 0;
    [stable appendBytes:&terminator length:1];
    return [stable copy];
}

// Selection paint colours for a decoded style run. The platform colour
// stays a system AppKit value; the run supplies only its own sRGB fields.
CJGUI_MACOS_NATIVE_PRIVATE NSColor *CjguiComposablePlatformSelectionColor(void) {
    return NSColor.selectedTextBackgroundColor;
}

CJGUI_MACOS_NATIVE_PRIVATE NSColor *CjguiSelectionBackgroundColorForRun(const CjguiInternalTextStyleRun *run) {
    if (run->selectionBackground == 2) return CjguiComposablePlatformSelectionColor();
    return [NSColor colorWithSRGBRed:run->backgroundRed green:run->backgroundGreen
                              blue:run->backgroundBlue alpha:run->backgroundAlpha];
}
