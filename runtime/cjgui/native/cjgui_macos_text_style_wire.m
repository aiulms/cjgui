#import "cjgui_macos_text_style_wire.h"

#import "cjgui_composable_font_snapshot.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

static const NSUInteger CjguiSelectionBackgroundRunCapacity = 1024;
static const NSUInteger CjguiSelectionBackgroundTotalRunCapacity = 2048;
static const NSUInteger CjguiSelectionBackgroundTextByteCapacity = 65536;

static BOOL CjguiSelectionBackgroundParseByte(NSString *field, uint32_t *outValue) {
    const char *bytes = field.UTF8String;
    if (!bytes || !bytes[0]) return NO;
    uint32_t value = 0;
    for (const unsigned char *cursor = (const unsigned char *)bytes; *cursor; cursor++) {
        if (*cursor < '0' || *cursor > '9') return NO;
        uint32_t digit = *cursor - '0';
        if (value > (UINT32_MAX - digit) / 10u) return NO;
        value = value * 10u + digit;
    }
    *outValue = value;
    return YES;
}

static BOOL CjguiSelectionBackgroundParseColor(NSString *field, float *outValue) {
    const char *bytes = field.UTF8String;
    if (!bytes || !bytes[0] || (unsigned char)bytes[0] <= ' ') return NO;
    char *end = NULL;
    double value = strtod(bytes, &end);
    if (end == bytes || !end || *end ||
        !isfinite(value) || value < 0.0 || value > 1.0) return NO;
    *outValue = (float)value;
    return YES;
}

static CjguiInternalRendererStatus CjguiSelectionBackgroundRunFromFields(
    NSArray<NSString *> *fields, CjguiInternalTextStyleRun *outRun) {
    if (fields.count != 15 ||
        (![fields[14] isEqualToString:@"1"] && ![fields[14] isEqualToString:@"2"]) ||
        ![fields[9] isEqualToString:@"1"]) return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
    CjguiInternalTextStyleRun run = {0};
    if (!CjguiSelectionBackgroundParseByte(fields[0], &run.start) ||
        !CjguiSelectionBackgroundParseByte(fields[1], &run.end) || run.end <= run.start)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (!CjguiSelectionBackgroundParseColor(fields[10], &run.backgroundRed) ||
        !CjguiSelectionBackgroundParseColor(fields[11], &run.backgroundGreen) ||
        !CjguiSelectionBackgroundParseColor(fields[12], &run.backgroundBlue) ||
        !CjguiSelectionBackgroundParseColor(fields[13], &run.backgroundAlpha))
        return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
    // Fields 2..8 are wire placeholders, never font/foreground permissions.
    run.hasBackground = 1;
    run.selectionBackground = [fields[14] isEqualToString:@"2"] ? 2 : 1;
    if (outRun) *outRun = run;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static BOOL CjguiTextStyleRunHasStrike(NSArray<NSString *> *fields) {
    return fields.count == 15 && [fields[14] isEqualToString:@"3"];
}

// A nil text validates the wire before it is staged. Final admission MUST use
// the actual candidate text: set_text_runs can precede set_scene_node, so an
// older node's value is not a valid range witness for this candidate.
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiComposableValidateSelectionBackgroundRuns(
    NSString *encoded, NSString *displayText) {
    if (!encoded.length) return CJGUI_INTERNAL_RENDERER_OK;
    if ([encoded lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > CjguiTextStyleRunWireByteCapacity)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    NSUInteger selectionCount = 0, totalCount = 0;
    NSUInteger textLength = 0;
    const unsigned char *textBytes = NULL;
    BOOL readText = NO;
    for (NSString *item in [encoded componentsSeparatedByString:@";"]) {
        if (!item.length) continue;
        totalCount++;
        NSArray<NSString *> *fields = [item componentsSeparatedByString:@":"];
        BOOL strikethrough = CjguiTextStyleRunHasStrike(fields);
        // Only real font-bearing runs need a live resource lease. Selection
        // decorations intentionally carry non-authoritative font placeholders.
        if (fields.count >= 5 && (fields.count <= 14 || strikethrough || [fields[14] intValue] == 0)) {
            uint32_t family = (uint32_t)[fields[4] longLongValue];
            if (family >= 4 && !CjguiFontResourceLease(family)) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        }
        if (fields.count <= 14) continue; // Existing ordinary-run interpretation.
        CjguiInternalTextStyleRun run = {0};
        if (strikethrough) {
            if (!CjguiSelectionBackgroundParseByte(fields[0], &run.start) ||
                !CjguiSelectionBackgroundParseByte(fields[1], &run.end) || run.end <= run.start)
                return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        } else {
            CjguiInternalRendererStatus status = CjguiSelectionBackgroundRunFromFields(fields, &run);
            if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        }
        if (displayText && !readText) {
            // Only the new tag pays for a bounded UTF-8 witness. Ordinary
            // large-document runs keep their existing preparation behavior.
            if (displayText.length > CjguiSelectionBackgroundTextByteCapacity)
                return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
            textLength = [displayText lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
            if (textLength > CjguiSelectionBackgroundTextByteCapacity)
                return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
            textBytes = (const unsigned char *)displayText.UTF8String;
            readText = YES;
        }
        selectionCount++;
        if (selectionCount > CjguiSelectionBackgroundRunCapacity ||
            totalCount > CjguiSelectionBackgroundTotalRunCapacity ||
            (displayText && textLength > CjguiSelectionBackgroundTextByteCapacity))
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        if (displayText && (!textBytes || run.end > textLength ||
            (run.start < textLength && (textBytes[run.start] & 0xC0) == 0x80) ||
            (run.end < textLength && (textBytes[run.end] & 0xC0) == 0x80)))
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    }
    if (selectionCount && totalCount > CjguiSelectionBackgroundTotalRunCapacity)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiDecodeComposableTextRuns(const char *encoded, NSString **out) {
    if (!encoded || !encoded[0]) { *out = @""; return CJGUI_INTERNAL_RENDERER_OK; }
    size_t bytes = strnlen(encoded, CjguiTextStyleRunWireByteCapacity + 1u);
    if (bytes > CjguiTextStyleRunWireByteCapacity) return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    NSString *value = [[NSString alloc] initWithBytes:encoded length:bytes encoding:NSUTF8StringEncoding];
    if (!value) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    CjguiInternalRendererStatus status = CjguiComposableValidateSelectionBackgroundRuns(value, nil);
    if (status == CJGUI_INTERNAL_RENDERER_OK) *out = value;
    return status;
}

// Decode "start:end:fontSize:weight:family:r:g:b:a;..." into a C array. The
// caller owns the buffer via the returned NSData.
CJGUI_MACOS_NATIVE_PRIVATE NSData *CjguiComposableDecodeStyleRuns(NSString *encoded) {
    if (encoded.length == 0) return nil;
    if (CjguiComposableValidateSelectionBackgroundRuns(encoded, nil) != CJGUI_INTERNAL_RENDERER_OK)
        return nil;
    NSMutableData *buffer = [NSMutableData data];
    for (NSString *item in [encoded componentsSeparatedByString:@";"]) {
        if (item.length == 0) continue;
        NSArray<NSString *> *fields = [item componentsSeparatedByString:@":"];
        if (fields.count < 9) continue;
        CjguiInternalTextStyleRun run = {0};
        run.strikethrough = CjguiTextStyleRunHasStrike(fields);
        if (fields.count == 15 && !run.strikethrough) {
            // Validation rejects every other extended tag before any decode;
            // an unknown extension cannot be reinterpreted as an ordinary run.
            if (CjguiSelectionBackgroundRunFromFields(fields, &run) != CJGUI_INTERNAL_RENDERER_OK)
                return nil;
            [buffer appendBytes:&run length:sizeof(run)];
            continue;
        }
        run.start = (uint32_t)fields[0].intValue;
        run.end = (uint32_t)fields[1].intValue;
        run.fontSize = fields[2].doubleValue;
        run.fontWeight = (uint32_t)fields[3].intValue;
        run.fontFamily = (uint32_t)fields[4].intValue;
        run.red = fields[5].floatValue;
        run.green = fields[6].floatValue;
        run.blue = fields[7].floatValue;
        run.alpha = fields[8].floatValue;
        if (fields.count >= 13) {
            run.hasBackground = (uint32_t)fields[9].intValue;
            run.backgroundRed = fields[10].floatValue;
            run.backgroundGreen = fields[11].floatValue;
            run.backgroundBlue = fields[12].floatValue;
            run.backgroundAlpha = fields.count >= 14 ? fields[13].floatValue : 1.0f;
        }
        [buffer appendBytes:&run length:sizeof(run)];
    }
    return buffer.length > 0 ? buffer : nil;
}

// The key must cover EVERYTHING that changes the rasterized pixels. Style runs
// are part of that: a run-only change (an inline-code tint, a caret mark, a
// newly bold span) left the key identical and reused a stale texture, so the
// window kept painting the previous appearance.
// A tagged selection background is a scene decoration. It does not change a
// glyph pixel or TextKit layout and must not evict the immutable body tiles.
CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableRasterStyleSignature(NSString *signature) {
    if (signature.length == 0) return @"";
    NSMutableArray<NSString *> *raster = [NSMutableArray array];
    for (NSString *entry in [signature componentsSeparatedByString:@";"]) {
        NSArray<NSString *> *fields = [entry componentsSeparatedByString:@":"];
        if (fields.count == 15 && ([fields[14] isEqualToString:@"1"] ||
            [fields[14] isEqualToString:@"2"])) continue;
        [raster addObject:entry];
    }
    return [raster componentsJoinedByString:@";"];
}
