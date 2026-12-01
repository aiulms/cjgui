#pragma once

#import "cjgui_macos_native_private.h"
#import "cjgui_internal_renderer.h"
#import <Foundation/Foundation.h>

// Inspect only the caller's bytes. The transfer owner still decides when
// a path, file scope, clipboard kind, or texture lease may be used.
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiValidateComposableTransferPng(
    const uint8_t *bytes, NSUInteger length, uint32_t *outWidth, uint32_t *outHeight);
CJGUI_MACOS_NATIVE_PRIVATE NSData *CjguiNormalizeTransferImage(NSData *bytes,
    BOOL allowClipboardTiff, uint8_t *imageType, NSUInteger maximumBytes);
