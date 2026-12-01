#import "cjgui_macos_image_transfer_codec.h"
#import <ImageIO/ImageIO.h>
#include <string.h>

static uint32_t CjguiPngBigEndian32(const uint8_t *bytes) {
    return ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) |
           ((uint32_t)bytes[2] << 8) | (uint32_t)bytes[3];
}

static uint32_t CjguiPngCrc32(const uint8_t *bytes, NSUInteger length) {
    uint32_t crc = UINT32_MAX;
    for (NSUInteger index = 0; index < length; index++) {
        crc ^= bytes[index];
        for (uint32_t bit = 0; bit < 8; bit++) {
            crc = (crc >> 1) ^ ((crc & 1u) ? 0xEDB88320u : 0u);
        }
    }
    return ~crc;
}

// This first PNG exchange supports static noninterlaced 8-bit RGB/RGBA images. A complete
// chunk/CRC walk runs before ImageKit's actual decode so a header-only or
// truncated source never reaches the owner. Dimensions use divide-before-
// multiply checks; the sync Metal decode below validates compressed pixels.
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiValidateComposableTransferPng(
    const uint8_t *bytes, NSUInteger length, uint32_t *outWidth, uint32_t *outHeight) {
    static const uint8_t signature[8] = {137, 80, 78, 71, 13, 10, 26, 10};
    if (!bytes || length < 8 + 25 + 12 || length > 512u * 1024u ||
        memcmp(bytes, signature, sizeof(signature)) != 0) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    NSUInteger offset = 8;
    BOOL sawIHDR = NO, sawIDAT = NO, sawIEND = NO, sawPLTE = NO, idatEnded = NO;
    BOOL unsupportedVariant = NO;
    uint32_t width = 0, height = 0;
    uint8_t colorType = 0;
    while (offset < length) {
        if (length - offset < 12) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        uint32_t chunkLength = CjguiPngBigEndian32(bytes + offset);
        if ((NSUInteger)chunkLength > length - offset - 12) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        const uint8_t *type = bytes + offset + 4;
        const uint8_t *payload = bytes + offset + 8;
        if (CjguiPngCrc32(type, (NSUInteger)chunkLength + 4) !=
            CjguiPngBigEndian32(payload + chunkLength)) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        if (!sawIHDR) {
            if (memcmp(type, "IHDR", 4) != 0 || chunkLength != 13) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            width = CjguiPngBigEndian32(payload);
            height = CjguiPngBigEndian32(payload + 4);
            if (width == 0 || height == 0 || width > 2048 || height > 2048 ||
                height > 1048576u / width) return CJGUI_INTERNAL_RENDERER_PNG_DIMENSION_EXCEEDED;
            uint8_t depth = payload[8], color = payload[9];
            colorType = color;
            BOOL legalDepthColor = (color == 0 && (depth == 1 || depth == 2 || depth == 4 ||
                depth == 8 || depth == 16)) || (color == 2 && (depth == 8 || depth == 16)) ||
                (color == 3 && (depth == 1 || depth == 2 || depth == 4 || depth == 8)) ||
                (color == 4 && (depth == 8 || depth == 16)) ||
                (color == 6 && (depth == 8 || depth == 16));
            if (!legalDepthColor || payload[10] != 0 || payload[11] != 0 || payload[12] > 1) {
                return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            }
            unsupportedVariant = depth != 8 || (color != 2 && color != 6) || payload[12] != 0;
            sawIHDR = YES;
        } else if (memcmp(type, "IHDR", 4) == 0) {
            return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        } else if (memcmp(type, "acTL", 4) == 0) {
            unsupportedVariant = YES;
            if (sawIDAT || chunkLength != 8) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        } else if (memcmp(type, "PLTE", 4) == 0) {
            if (sawPLTE || sawIDAT || chunkLength == 0 || chunkLength > 768 || chunkLength % 3 != 0 ||
                colorType == 0 || colorType == 4) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            sawPLTE = YES;
        } else if (memcmp(type, "IDAT", 4) == 0) {
            if (idatEnded || (colorType == 3 && !sawPLTE)) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            sawIDAT = sawIDAT || chunkLength > 0;
        } else if (memcmp(type, "IEND", 4) == 0) {
            if (chunkLength != 0 || !sawIDAT || offset + 12 != length) {
                return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            }
            sawIEND = YES;
        } else if ((type[0] & 0x20u) == 0) {
            // Unknown critical chunks change pixel interpretation; the first
            // transfer subset cannot safely hand them to a permissive decoder.
            return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        }
        if (sawIDAT && memcmp(type, "IDAT", 4) != 0 && memcmp(type, "IEND", 4) != 0) idatEnded = YES;
        offset += (NSUInteger)chunkLength + 12;
        if (sawIEND) break;
    }
    if (!sawIHDR || !sawIDAT || !sawIEND || offset != length) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    if (unsupportedVariant) return CJGUI_INTERNAL_RENDERER_PNG_UNSUPPORTED;
    if (outWidth) *outWidth = width;
    if (outHeight) *outHeight = height;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE NSData *CjguiNormalizeTransferImage(NSData *bytes, BOOL allowClipboardTiff, uint8_t *imageType,
                                            NSUInteger maximumBytes) {
    if (!bytes.length || bytes.length > maximumBytes) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)bytes, NULL);
    if (!source) return nil;
    NSString *type = (__bridge NSString *)CGImageSourceGetType(source);
    NSDictionary *metadata = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
    uint64_t width = [metadata[(__bridge NSString *)kCGImagePropertyPixelWidth] unsignedLongLongValue];
    uint64_t height = [metadata[(__bridge NSString *)kCGImagePropertyPixelHeight] unsignedLongLongValue];
    if (CGImageSourceGetCount(source) != 1 || !width || !height || width > 16384 || height > 16384 ||
        width * height > 32u * 1024u * 1024u || CGImageSourceGetStatus(source) != kCGImageStatusComplete) {
        CFRelease(source);
        return nil;
    }
    if ([type isEqualToString:@"public.png"] || [type isEqualToString:@"public.jpeg"]) {
        *imageType = [type isEqualToString:@"public.png"] ? 1 : 2;
        CFRelease(source);
        return bytes;
    }
    NSData *result = nil;
    if (allowClipboardTiff && [type isEqualToString:@"public.tiff"]) {
        NSMutableData *output = [NSMutableData data];
        CGImageDestinationRef destination = CGImageDestinationCreateWithData(
            (__bridge CFMutableDataRef)output, CFSTR("public.png"), 1, NULL);
        if (destination) {
            CGImageDestinationAddImageFromSource(destination, source, 0, NULL);
            if (CGImageDestinationFinalize(destination) && output.length <= maximumBytes) {
                result = [output copy];
                *imageType = 1;
            }
            CFRelease(destination);
        }
    }
    CFRelease(source);
    return result;
}
