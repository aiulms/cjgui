#import "cjgui_macos_system_menu.h"

static BOOL CjguiComposableMenuShortcutReservedForText(NSString *shortcut) {
    return [shortcut isEqualToString:@"shortcut:command+c"] ||
           [shortcut isEqualToString:@"shortcut:command+x"] ||
           [shortcut isEqualToString:@"shortcut:command+v"] ||
           [shortcut isEqualToString:@"shortcut:command+a"];
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiConfigureComposableMenuKeyEquivalent(NSMenuItem *menuItem, NSString *shortcut) {
    if (!menuItem || shortcut.length == 0 || CjguiComposableMenuShortcutReservedForText(shortcut)) return;
    NSArray<NSString *> *parts = [shortcut componentsSeparatedByString:@"+"];
    if (parts.count < 2) return;
    NSString *key = parts.lastObject.lowercaseString;
    if (key.length != 1) return;
    NSEventModifierFlags modifiers = 0;
    if ([shortcut rangeOfString:@"control+"].location != NSNotFound) modifiers |= NSEventModifierFlagControl;
    if ([shortcut rangeOfString:@"option+"].location != NSNotFound) modifiers |= NSEventModifierFlagOption;
    if ([shortcut rangeOfString:@"shift+"].location != NSNotFound) modifiers |= NSEventModifierFlagShift;
    if ([shortcut rangeOfString:@"command+"].location != NSNotFound) modifiers |= NSEventModifierFlagCommand;
    if (modifiers == 0) return;
    menuItem.keyEquivalent = key;
    menuItem.keyEquivalentModifierMask = modifiers;
}

static void CjguiAddStandardMenuItem(NSMenu *menu, NSString *title, SEL action, NSString *key,
                                     NSEventModifierFlags modifiers) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key ?: @""];
    item.target = nil;
    item.enabled = YES;
    if (key.length > 0) item.keyEquivalentModifierMask = modifiers;
    [menu addItem:item];
}

CJGUI_MACOS_NATIVE_PRIVATE NSMenu *CjguiConstructStandardApplicationMenus(NSMenu *mainMenu,
    NSMutableDictionary<NSString *, NSMenu *> *menus, NSString *appName, BOOL hasKeyWindow) {
    if (appName.length == 0) appName = @"CJGUI";
    NSMenu *applicationMenu = [[NSMenu alloc] initWithTitle:appName];
    applicationMenu.autoenablesItems = NO;
    CjguiAddStandardMenuItem(applicationMenu, [@"About " stringByAppendingString:appName],
                             @selector(orderFrontStandardAboutPanel:), @"", 0);
    [applicationMenu addItem:[NSMenuItem separatorItem]];
    CjguiAddStandardMenuItem(applicationMenu, [@"Hide " stringByAppendingString:appName], @selector(hide:), @"h",
                             NSEventModifierFlagCommand);
    CjguiAddStandardMenuItem(applicationMenu, @"Hide Others", @selector(hideOtherApplications:), @"h",
                             NSEventModifierFlagCommand | NSEventModifierFlagOption);
    CjguiAddStandardMenuItem(applicationMenu, @"Show All", @selector(unhideAllApplications:), @"", 0);
    [applicationMenu addItem:[NSMenuItem separatorItem]];
    CjguiAddStandardMenuItem(applicationMenu, [@"Quit " stringByAppendingString:appName], @selector(terminate:), @"q",
                             NSEventModifierFlagCommand);
    NSMenuItem *applicationItem = [[NSMenuItem alloc] initWithTitle:appName action:nil keyEquivalent:@""];
    applicationItem.submenu = applicationMenu;
    [mainMenu addItem:applicationItem];

    // Standard responder action, so Command-W reaches windowShouldClose and
    // the established Cangjie owner decision just like the title-bar button.
    NSMenu *fileMenu=[[NSMenu alloc] initWithTitle:@"File"];
    fileMenu.autoenablesItems=NO;
    CjguiAddStandardMenuItem(fileMenu,@"Close Window",@selector(performClose:),@"w",NSEventModifierFlagCommand);
    NSMenuItem *fileItem=[[NSMenuItem alloc] initWithTitle:@"File" action:nil keyEquivalent:@""];
    fileItem.submenu=fileMenu;[mainMenu addItem:fileItem];[menus setObject:fileMenu forKey:@"File"];

    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    editMenu.autoenablesItems = NO;
    // 标准 Undo/Redo 菜单项退役：它们把 Cmd+Z 发给空 undoManager 并阻止
    // keyDown 收到事件。撤销走 keyDown 的 NAVIGATE "undo"/"redo" 路由。
    [editMenu addItem:[NSMenuItem separatorItem]];
    CjguiAddStandardMenuItem(editMenu, @"Cut", @selector(cut:), @"x", NSEventModifierFlagCommand);
    CjguiAddStandardMenuItem(editMenu, @"Copy", @selector(copy:), @"c", NSEventModifierFlagCommand);
    CjguiAddStandardMenuItem(editMenu, @"Paste", @selector(paste:), @"v", NSEventModifierFlagCommand);
    CjguiAddStandardMenuItem(editMenu, @"Select All", @selector(selectAll:), @"a", NSEventModifierFlagCommand);
    NSMenuItem *editItem = [[NSMenuItem alloc] initWithTitle:@"Edit" action:nil keyEquivalent:@""];
    editItem.submenu = editMenu;
    [mainMenu addItem:editItem];
    [menus setObject:editMenu forKey:@"Edit"];

    // Keep normal AppKit window selection available when every custom-drawn
    // window is minimized. AppKit owns the window entries and their restore
    // actions; no private restore callback or extra window ownership is used.
    NSMenu *windowMenu=[[NSMenu alloc] initWithTitle:@"Window"];
    windowMenu.autoenablesItems=NO;
    CjguiAddStandardMenuItem(windowMenu,@"Minimize",@selector(performMiniaturize:),@"m",
        NSEventModifierFlagCommand);
    windowMenu.itemArray.lastObject.enabled=hasKeyWindow;
    CjguiAddStandardMenuItem(windowMenu,@"Zoom",@selector(performZoom:),@"",0);
    windowMenu.itemArray.lastObject.enabled=hasKeyWindow;
    [windowMenu addItem:[NSMenuItem separatorItem]];
    CjguiAddStandardMenuItem(windowMenu,@"Bring All to Front",@selector(arrangeInFront:),@"",0);
    NSMenuItem *windowItem=[[NSMenuItem alloc] initWithTitle:@"Window" action:nil keyEquivalent:@""];
    windowItem.submenu=windowMenu;
    [mainMenu addItem:windowItem];
    [menus setObject:windowMenu forKey:@"Window"];
    return windowMenu;
}
