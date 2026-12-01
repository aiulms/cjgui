#pragma once

#import "cjgui_macos_native_private.h"

#import <Foundation/Foundation.h>
#import "cjgui_internal_renderer.h"

// A presentation style run: display byte range plus its permitted attributes.
// Ordinary runs retain their declaration order. Explicit selection-background
// runs may overlap them, but have no authority to change layout or foreground.
// Byte offsets are UTF-8. This struct is private to paired source builds.
typedef struct CjguiInternalTextStyleRun {
    uint32_t start;
    uint32_t end;
    double fontSize;
    uint32_t fontWeight;      // 0/1 legacy boolean, or 100..1000 numeric weight
    uint32_t fontFamily;      // 0 system, 1 monospaced
    float red;
    float green;
    float blue;
    float alpha;
    // Optional run background (inline code, highlighted spans). hasBackground
    // distinguishes "no background" from a fully transparent one.
    uint32_t hasBackground;
    float backgroundRed;
    float backgroundGreen;
    float backgroundBlue;
    float backgroundAlpha;
    uint32_t selectionBackground;
    BOOL strikethrough;
} CjguiInternalTextStyleRun;

static const NSUInteger CjguiTextStyleRunWireByteCapacity = 2u * 1024u * 1024u;

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiDecodeComposableTextRuns(const char *encoded,
    NSString **out);
CJGUI_MACOS_NATIVE_PRIVATE NSData *CjguiComposableDecodeStyleRuns(NSString *encoded);
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiComposableValidateSelectionBackgroundRuns(
    NSString *encoded, NSString *displayText);
CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableRasterStyleSignature(NSString *signature);
