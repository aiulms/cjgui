#pragma once

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import "cjgui_macos_native_private.h"

// Text is derived presentation, not document storage.  Keep a single scene
// bounded even when a malformed projection supplies enormous logical bounds.
// A Retina normal Host can expose several dozen short text rows at once.
// 24 MiB stays explicitly bounded (and below the existing image-cache
// envelope) while admitting that ordinary 256-node viewport during resize.
// A 1000x400pt editor is 6.4 MiB at 2x, so a 4 MiB per-tile limit rejected a
// normal fully visible editor.  Keep one CPU bitmap + one scene texture
// bounded at 8 MiB; the scene admission check still caps all live text at
// 24 MiB rather than letting individual controls grow without limit.
enum { CjguiComposableTextTextureByteCapacity = 24u * 1024u * 1024u };
enum { CjguiComposableTextTexturePerNodeByteCapacity = 8u * 1024u * 1024u };
enum { CjguiComposableTextTextureDimensionCapacity = 4096u };

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiCheckedComposableTextTextureBytes(CGFloat logicalWidth, CGFloat logicalHeight,
                                                    CGFloat scaleX, CGFloat scaleY,
                                                    NSUInteger *outWidth, NSUInteger *outHeight,
                                                    NSUInteger *outBytesPerRow, uint64_t *outBytes);

CJGUI_MACOS_NATIVE_PRIVATE NSArray<NSValue *> *CjguiPlanComposableTextTiles(NSRect visibleRect, NSRect nodeRect,
                                                        CGFloat scale, uint64_t *outBytes);

CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableTextTileUnion(NSArray<NSValue *> *tiles);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiNormalizeTextBitmapBGRA(uint8_t *pixels, NSUInteger width,
                                         NSUInteger height, NSUInteger bytesPerRow);

// The completion is written after the Metal callback drops its captures.
// Only the AppKit owner records, collects and removes submitted resources.
@interface CjguiTextSubmissionCompletion : NSObject
@property(atomic, assign) BOOL resourcesReleased;
@end

__attribute__((visibility("hidden")))
@interface CjguiTextSubmissionLedger : NSObject
@property(nonatomic, readonly) NSUInteger count;
- (void)recordTextures:(NSArray<id<MTLTexture>> *)textures
                 fence:(CjguiTextSubmissionCompletion *)fence
                 frame:(uint64_t)frame;
- (void)removeFrame:(uint64_t)frame;
- (void)addUnfinishedTexturesTo:(NSHashTable<id<MTLTexture>> *)textures;
- (BOOL)hasUnfinishedFrameThrough:(uint64_t)barrier;
#ifdef CJGUI_INTERNAL_TESTING
- (NSArray<id<MTLTexture>> *)texturesForFrame:(uint64_t)frame;
- (CjguiTextSubmissionCompletion *)fenceForFrame:(uint64_t)frame;
#endif
@end

// Count unique physical generations after the owner has collected references.
CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiCountRetainedTextTextureBytes(
    NSHashTable<id<MTLTexture>> *textures);
