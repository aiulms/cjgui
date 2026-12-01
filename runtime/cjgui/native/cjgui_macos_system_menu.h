#pragma once

#import "cjgui_macos_native_private.h"
#import <AppKit/AppKit.h>

// AppKit-main construction. The caller installs the resulting menu and
// keeps session tracking, actual command sources and the responder chain.
CJGUI_MACOS_NATIVE_PRIVATE NSMenu *CjguiConstructStandardApplicationMenus(NSMenu *mainMenu,
    NSMutableDictionary<NSString *, NSMenu *> *menus, NSString *appName, BOOL hasKeyWindow);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiConfigureComposableMenuKeyEquivalent(NSMenuItem *menuItem,
    NSString *shortcut);
