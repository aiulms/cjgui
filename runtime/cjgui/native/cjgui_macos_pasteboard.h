#pragma once

#import "cjgui_macos_native_private.h"

#import <AppKit/AppKit.h>
#import "cjgui_internal_renderer.h"

// Main-thread adapters. nil uses the system pasteboard after text validation.
// The renderer still owns its one main hop and any editing transaction.
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiCopyToPasteboardOnMain(
    const char *text, NSPasteboard *board);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiWritePlainTextSelectionToPasteboard(
    NSString *text, NSPasteboard *board);
CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiReadPlainTextFromPasteboard(NSPasteboard *board);
