#import "cjgui_macos_window_placement.h"

static BOOL CjguiWindowFrameFitsVisibleArea(NSRect frame, NSRect visibleArea) {
    return NSWidth(frame) > 0.0 && NSHeight(frame) > 0.0 && NSContainsRect(visibleArea, frame);
}

static BOOL CjguiWindowFrameAvoidsVisibleWindows(NSRect frame, NSArray<NSValue *> *visibleSiblings) {
    for (NSValue *existing in visibleSiblings) {
        if (NSIntersectsRect(frame, existing.rectValue)) return NO;
    }
    return YES;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiResolveNewWindowOrigin(NSRect original, NSRect visibleArea,
    NSArray<NSValue *> *visibleSiblings, NSPoint *outOrigin) {
    if (!outOrigin || NSIsEmptyRect(visibleArea)) return NO;
    for (NSValue *existing in visibleSiblings) {
        NSRect sibling = existing.rectValue;
        NSRect candidates[] = {
            NSMakeRect(NSMaxX(sibling) + 24.0, NSMinY(sibling), NSWidth(original), NSHeight(original)),
            NSMakeRect(NSMinX(sibling) - 24.0 - NSWidth(original), NSMinY(sibling),
                       NSWidth(original), NSHeight(original)),
            NSMakeRect(NSMinX(sibling), NSMinY(sibling) - 24.0 - NSHeight(original),
                       NSWidth(original), NSHeight(original)),
            NSMakeRect(NSMinX(sibling), NSMaxY(sibling) + 24.0, NSWidth(original), NSHeight(original)),
        };
        for (NSUInteger index = 0; index < sizeof(candidates) / sizeof(candidates[0]); index++) {
            if (CjguiWindowFrameFitsVisibleArea(candidates[index], visibleArea) &&
                CjguiWindowFrameAvoidsVisibleWindows(candidates[index], visibleSiblings)) {
                *outOrigin = candidates[index].origin;
                return YES;
            }
        }
    }
    return NO;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPlaceNewWindowWithoutObscuringVisibleSibling(NSWindow *window) {
    if (!window) return;
    NSScreen *screen = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    NSRect visibleArea = screen ? screen.visibleFrame : NSZeroRect;
    if (NSIsEmptyRect(visibleArea)) return;
    NSRect original = window.frame;
    NSMutableArray<NSValue *> *siblings = [NSMutableArray array];
    for (NSWindow *existing in NSApp.windows) {
        if (existing == window || !existing.isVisible || existing.isMiniaturized) continue;
        [siblings addObject:[NSValue valueWithRect:existing.frame]];
    }
    NSPoint origin;
    if (CjguiResolveNewWindowOrigin(original, visibleArea, siblings, &origin)) {
        [window setFrameOrigin:origin];
    }
}
