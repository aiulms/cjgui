#import "cjgui_macos_pasteboard.h"

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiCopyToPasteboardOnMain(
    const char *text, NSPasteboard *board) {
    if (!text) {
        return CJGUI_INTERNAL_RENDERER_INVALID_ARGUMENT;
    }
    NSString *value = [NSString stringWithUTF8String:text];
    if (!value) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    board = board ?: [NSPasteboard generalPasteboard];
    [board clearContents];
    if (![board setString:value forType:NSPasteboardTypeString]) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiWritePlainTextSelectionToPasteboard(
    NSString *text, NSPasteboard *board) {
    [board clearContents];
    [board writeObjects:@[text]];
}

CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiReadPlainTextFromPasteboard(NSPasteboard *board) {
    return [board stringForType:NSPasteboardTypeString];
}
