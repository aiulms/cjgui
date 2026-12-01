#import "cjgui_macos_text_tiles.h"
#import <math.h>

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiCheckedComposableTextTextureBytes(CGFloat logicalWidth, CGFloat logicalHeight,
                                                    CGFloat scaleX, CGFloat scaleY,
                                                    NSUInteger *outWidth, NSUInteger *outHeight,
                                                    NSUInteger *outBytesPerRow, uint64_t *outBytes) {
    if (!outWidth || !outHeight || !outBytesPerRow || !outBytes || logicalWidth <= 0.0 || logicalHeight <= 0.0 ||
        !isfinite(scaleX) || !isfinite(scaleY) || scaleX <= 0.0 || scaleY <= 0.0) return NO;
    CGFloat scaledWidth = ceil(logicalWidth * scaleX), scaledHeight = ceil(logicalHeight * scaleY);
    if (!isfinite(scaledWidth) || !isfinite(scaledHeight) || scaledWidth < 1.0 || scaledHeight < 1.0 ||
        scaledWidth > CjguiComposableTextTextureDimensionCapacity || scaledHeight > CjguiComposableTextTextureDimensionCapacity ||
        scaledWidth > (CGFloat)NSUIntegerMax || scaledHeight > (CGFloat)NSUIntegerMax) return NO;
    NSUInteger width = (NSUInteger)scaledWidth, height = (NSUInteger)scaledHeight;
    if (width > NSUIntegerMax / 4u) return NO;
    NSUInteger bytesPerRow = width * 4u;
    if (height > NSUIntegerMax / bytesPerRow) return NO;
    NSUInteger bytes = bytesPerRow * height;
    if (bytes > CjguiComposableTextTexturePerNodeByteCapacity) return NO;
    *outWidth = width; *outHeight = height; *outBytesPerRow = bytesPerRow; *outBytes = bytes;
    return YES;
}

CJGUI_MACOS_NATIVE_PRIVATE NSArray<NSValue *> *CjguiPlanComposableTextTiles(NSRect visibleRect, NSRect nodeRect,
                                                        CGFloat scale, uint64_t *outBytes) {
    if (outBytes) *outBytes = 0;
    if (NSIsEmptyRect(visibleRect) || NSIsEmptyRect(nodeRect) ||
        !isfinite(scale) || scale <= 0.0) return nil;
    NSRect coverage = NSIntersectionRect(visibleRect, nodeRect);
    if (NSIsEmptyRect(coverage)) return nil;
    // Fixed grid in node-local logical points. A changed clip or a fractional
    // translation changes which cells are requested, never a retained cell's
    // raster coordinates. Each cell is under the old 8 MiB allocation cap.
    CGFloat tileWidth = MIN(512.0, floor(CjguiComposableTextTextureDimensionCapacity / scale));
    CGFloat tileHeight = MIN(256.0, floor(CjguiComposableTextTexturePerNodeByteCapacity /
                                               (tileWidth * scale * scale * 4.0)));
    if (tileWidth < 1.0 || tileHeight < 1.0) return nil;
    NSInteger firstColumn = (NSInteger)floor((NSMinX(coverage) - NSMinX(nodeRect)) / tileWidth);
    NSInteger lastColumn = (NSInteger)ceil((NSMaxX(coverage) - NSMinX(nodeRect)) / tileWidth);
    NSInteger firstRow = (NSInteger)floor((NSMinY(coverage) - NSMinY(nodeRect)) / tileHeight);
    NSInteger lastRow = (NSInteger)ceil((NSMaxY(coverage) - NSMinY(nodeRect)) / tileHeight);
    if (lastColumn <= firstColumn || lastRow <= firstRow ||
        lastColumn - firstColumn > 64 || lastRow - firstRow > 64 ||
        (lastColumn - firstColumn) * (lastRow - firstRow) > 64) return nil;
    NSMutableArray<NSValue *> *tiles = [NSMutableArray array];
    uint64_t total = 0;
    for (NSInteger column = firstColumn; column < lastColumn; column++) {
        for (NSInteger row = firstRow; row < lastRow; row++) {
            NSRect tile = NSIntersectionRect(nodeRect, NSMakeRect(
                NSMinX(nodeRect) + column * tileWidth,
                NSMinY(nodeRect) + row * tileHeight, tileWidth, tileHeight));
            NSUInteger checkedWidth = 0, checkedHeight = 0, rowBytes = 0;
            uint64_t bytes = 0;
            if (NSIsEmptyRect(tile) || !CjguiCheckedComposableTextTextureBytes(
                                                        NSWidth(tile), NSHeight(tile), scale, scale,
                                                        &checkedWidth, &checkedHeight, &rowBytes, &bytes) ||
                bytes > CjguiComposableTextTextureByteCapacity - total || tiles.count >= 64) return nil;
            [tiles addObject:[NSValue valueWithRect:tile]];
            total += bytes;
        }
    }
    if (outBytes) *outBytes = total;
    return tiles;
}

CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableTextTileUnion(NSArray<NSValue *> *tiles) {
    NSRect result = NSZeroRect;
    for (NSValue *tile in tiles)
        result = NSIsEmptyRect(result) ? tile.rectValue : NSUnionRect(result, tile.rectValue);
    return result;
}

// AppKit bitmap contexts here produce premultiplied BGRA8. Normalize RGB in
// place for the Metal text sampler. Text tiles are mostly transparent black;
// opaque pixels are also unchanged by the exact integer formula, so skip both
// cases before doing the per-channel division.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiNormalizeTextBitmapBGRA(uint8_t *pixels, NSUInteger width,
                                         NSUInteger height, NSUInteger bytesPerRow) {
    if (!pixels || width == 0 || height == 0 || bytesPerRow < width * 4) return;
    for (NSUInteger y = 0; y < height; y++) {
        uint8_t *row = pixels + y * bytesPerRow;
        for (NSUInteger x = 0; x < width; x++) {
            uint8_t *pixel = row + x * 4;
            uint32_t packed = 0;
            memcpy(&packed, pixel, sizeof(packed));
            if (packed == 0) continue;
            uint8_t alpha = pixel[3];
            if (alpha == 255) continue;
            if (alpha == 0) {
                pixel[0] = 0;
                pixel[1] = 0;
                pixel[2] = 0;
                continue;
            }
            pixel[0] = (uint8_t)MIN(255, (pixel[0] * 255 + alpha / 2) / alpha);
            pixel[1] = (uint8_t)MIN(255, (pixel[1] * 255 + alpha / 2) / alpha);
            pixel[2] = (uint8_t)MIN(255, (pixel[2] * 255 + alpha / 2) / alpha);
        }
    }
}

@implementation CjguiTextSubmissionCompletion
@end


@implementation CjguiTextSubmissionLedger {
    NSMutableDictionary<NSNumber *, NSArray<id<MTLTexture>> *> *_textures;
    NSMutableDictionary<NSNumber *, CjguiTextSubmissionCompletion *> *_fences;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _textures = [NSMutableDictionary dictionary];
        _fences = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSUInteger)count {
    return _textures.count;
}

- (void)recordTextures:(NSArray<id<MTLTexture>> *)textures
                 fence:(CjguiTextSubmissionCompletion *)fence
                 frame:(uint64_t)frame {
    NSNumber *key = @(frame);
    _textures[key] = textures;
    _fences[key] = fence;
}

- (void)removeFrame:(uint64_t)frame {
    NSNumber *key = @(frame);
    [_textures removeObjectForKey:key];
    [_fences removeObjectForKey:key];
}

- (void)addUnfinishedTexturesTo:(NSHashTable<id<MTLTexture>> *)textures {
    for (NSNumber *key in _fences.allKeys) {
        if (!_fences[key].resourcesReleased) continue;
        [_textures removeObjectForKey:key];
        [_fences removeObjectForKey:key];
    }
    for (NSArray<id<MTLTexture>> *submission in _textures.allValues)
        for (id<MTLTexture> texture in submission) [textures addObject:texture];
}

- (BOOL)hasUnfinishedFrameThrough:(uint64_t)barrier {
    for (NSNumber *key in _fences) {
        if (key.unsignedLongLongValue <= barrier && !_fences[key].resourcesReleased) return YES;
    }
    return NO;
}

#ifdef CJGUI_INTERNAL_TESTING
- (NSArray<id<MTLTexture>> *)texturesForFrame:(uint64_t)frame {
    return _textures[@(frame)];
}

- (CjguiTextSubmissionCompletion *)fenceForFrame:(uint64_t)frame {
    return _fences[@(frame)];
}
#endif
@end

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiCountRetainedTextTextureBytes(
    NSHashTable<id<MTLTexture>> *textures) {
    uint64_t bytes = 0;
    for (id<MTLTexture> texture in textures) {
        uint64_t value = (uint64_t)texture.width * (uint64_t)texture.height * 4u;
        if (value > CjguiComposableTextTextureByteCapacity - bytes)
            return CjguiComposableTextTextureByteCapacity + 1u;
        bytes += value;
    }
    return bytes;
}
