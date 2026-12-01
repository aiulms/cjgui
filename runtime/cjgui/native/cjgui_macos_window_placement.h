#pragma once

#import "cjgui_macos_native_private.h"

#import <AppKit/AppKit.h>

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiResolveNewWindowOrigin(NSRect original, NSRect visibleArea,
    NSArray<NSValue *> *visibleSiblings, NSPoint *outOrigin);

// Enumerates AppKit windows and installs the chosen origin during window
// creation on main. Passing no usable sibling leaves the original frame.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiPlaceNewWindowWithoutObscuringVisibleSibling(NSWindow *window);
