// Native menu projection and original-command source custody.

static CJGuiInternalSession *CjguiComposableCommandMenuKeySession(void) {
    NSWindow *keyWindow = NSApp.keyWindow;
    if (!keyWindow) return nil;
    CJGuiInternalSession *session = objc_getAssociatedObject(keyWindow, &CJGuiSessionWindowAssociationKey);
    return session && !session.destroyed ? session : nil;
}

static BOOL CjguiComposableCommandMenuContainsEnabledCommand(CJGuiInternalSession *session, NSString *commandId) {
    if (!session || commandId.length == 0) return NO;
    for (CJGuiInternalComposableCommandMenuItem *item in session.composableCommandMenuItems) {
        if ([item.commandId isEqualToString:commandId]) {
            CJGuiInternalComposableSceneNode *active = [session.composableSceneOverlay activeFocusableNode];
            // Cangjie treats no explicit focus as the base scope. Preserve
            // that route for an initial button/menu declaration, while a real
            // non-base focused layer still suppresses base commands.
            return item.enabled && (active ? item.focusScope == active.node.inputScope : item.focusScope == 0);
        }
    }
    return NO;
}

#define CJGUI_INTERNAL_MENU_SOURCE_CAPTURE 1
static void CjguiAssociateMenuCommandOrigins(NSMenu *menu,
    NSDictionary<NSString *,CjguiComposableMenuCommandOrigin *> *origins) {
    for (NSMenuItem *item in menu.itemArray) {
        if (item.target==[CJGuiInternalComposableCommandMenuDispatcher sharedDispatcher] &&
            item.action==@selector(invokeComposableCommand:) && [item.representedObject isKindOfClass:NSString.class])
            objc_setAssociatedObject(item,&CJGuiMenuCommandOriginAssociationKey,
                origins[item.representedObject],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (item.submenu) CjguiAssociateMenuCommandOrigins(item.submenu,origins);
    }
}

static void CjguiCaptureComposableMenuCommandSources(NSMenu *menu,NSEvent *event) {
    if (!menu || !event || (event.type!=NSEventTypeLeftMouseDown && event.type!=NSEventTypeRightMouseDown &&
        event.type!=NSEventTypeKeyDown)) return;
    CJGuiInternalSession *session=CjguiComposableCommandMenuKeySession();
    CJGuiInternalComposableCommandMenuDispatcher *dispatcher=
        [CJGuiInternalComposableCommandMenuDispatcher sharedDispatcher];
    if (!session || dispatcher.menuOriginGeneration==UINT64_MAX ||
        (event.windowNumber && event.windowNumber!=session.window.windowNumber)) return;
    // All declarations share this one actual source snapshot. Menu tracking
    // neither copies a large mirror per item nor samples focus at activation.
    CjguiCaretInputSnapshot *source=CjguiCaptureCaretInputSnapshot(session);
    NSMutableDictionary *origins=[NSMutableDictionary dictionary];
    for (CJGuiInternalComposableCommandMenuItem *declaration in CjguiPublishedCommandSourceItems(session)) {
        if (!declaration.menuGroup.length || !declaration.enabled || !declaration.declarationToken) continue;
        CJGuiInternalQueuedInteraction *frozen=[CJGuiInternalQueuedInteraction new];
        frozen.kind=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND;
        CjguiFreezeQueuedCommandSourceWithSnapshot(session,frozen,declaration.commandId,source);
        if (!frozen.commandSource.isValid) continue;
        CjguiComposableMenuCommandOrigin *origin=[CjguiComposableMenuCommandOrigin new];
        origin.interaction=frozen;origin.window=session.window;origin.valid=YES;origin.triggerEvent=event;
        origins[declaration.commandId]=origin;
    }
    dispatcher.menuOriginGeneration+=1;
    dispatcher.menuOrigins=origins;dispatcher.menuOriginRoot=menu;
    CjguiAssociateMenuCommandOrigins(NSApp.mainMenu ?: menu,origins);
    if (menu!=NSApp.mainMenu) CjguiAssociateMenuCommandOrigins(menu,origins);
}

@implementation CJGuiInternalComposableCommandMenuDispatcher

+ (instancetype)sharedDispatcher {
    static CJGuiInternalComposableCommandMenuDispatcher *dispatcher = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatcher = [[CJGuiInternalComposableCommandMenuDispatcher alloc] init];
    });
    return dispatcher;
}

- (void)menuWillOpen:(NSMenu *)menu {
    if (!self.menuOriginRoot) CjguiCaptureComposableMenuCommandSources(menu,NSApp.currentEvent);
}

- (void)menuDidClose:(NSMenu *)menu {
    if (menu!=self.menuOriginRoot) return;
    self.menuOriginRoot=nil;
    uint64_t generation=self.menuOriginGeneration;
    NSDictionary<NSString *,CjguiComposableMenuCommandOrigin *> *origins=self.menuOrigins;
    // AppKit can invoke the selected item as tracking unwinds. The current
    // update gets exactly one opportunity; a later/cancelled callback cannot
    // recover its authority by resolving a new key window.
    dispatch_async(dispatch_get_main_queue(),^{
        for (CjguiComposableMenuCommandOrigin *origin in origins.allValues) {
            origin.valid=NO;origin.interaction=nil;origin.triggerEvent=nil;
        }
        if (self.menuOriginGeneration==generation) self.menuOrigins=nil;
    });
}

- (void)invokeComposableCommand:(id)sender {
    if (![sender isKindOfClass:[NSMenuItem class]]) return;
    NSString *commandId = ((NSMenuItem *)sender).representedObject;
    if (![commandId isKindOfClass:[NSString class]] || commandId.length == 0) return;
    CJGuiInternalSession *session = CjguiComposableCommandMenuKeySession();
    CjguiComposableMenuCommandOrigin *origin=objc_getAssociatedObject(sender,&CJGuiMenuCommandOriginAssociationKey);
    CJGuiInternalQueuedInteraction *frozen=origin.interaction;
    if (origin && (!origin.valid || !frozen || origin.window!=session.window ||
        frozen.commandSource.sessionGeneration!=session.sessionGeneration ||
        frozen.commandSource.bindingEpoch!=session.ownedTextSessionBindingEpoch ||
        !CjguiFrozenCommandSourceMatchesActual(session,frozen))) return;
    if (!CjguiComposableCommandMenuContainsEnabledCommand(session, commandId)) return;
    if (CjguiEnqueueComposableInteraction(session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND,0,commandId,NSMakeRange(0,0)) && frozen) {
        CJGuiInternalQueuedInteraction *queued=session.pendingInteractions.lastObject;
        queued.commandSource=frozen.commandSource;queued.commandFocusScope=frozen.commandFocusScope;
        queued.commandSourceWasKeyWindow=frozen.commandSourceWasKeyWindow;
        queued.commandCaretSource=frozen.commandCaretSource;
        queued.projectionVersion=frozen.commandSource.capturedScene;
        CjguiArmModalExitInput(session,origin.triggerEvent,queued);
        origin.valid=NO;origin.interaction=nil;origin.triggerEvent=nil;
    }
}

@end

static BOOL CjguiComposableMenuShortcutReservedForText(NSString *shortcut) {
    return [shortcut isEqualToString:@"shortcut:command+c"] ||
           [shortcut isEqualToString:@"shortcut:command+x"] ||
           [shortcut isEqualToString:@"shortcut:command+v"] ||
           [shortcut isEqualToString:@"shortcut:command+a"];
}

static void CjguiConfigureComposableMenuKeyEquivalent(NSMenuItem *menuItem, NSString *shortcut) {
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

static void CjguiAddStandardApplicationMenus(NSMenu *mainMenu,
                                             NSMutableDictionary<NSString *, NSMenu *> *menus) {
    NSString *appName = NSProcessInfo.processInfo.processName;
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
    windowMenu.itemArray.lastObject.enabled=NSApp.keyWindow!=nil;
    CjguiAddStandardMenuItem(windowMenu,@"Zoom",@selector(performZoom:),@"",0);
    windowMenu.itemArray.lastObject.enabled=NSApp.keyWindow!=nil;
    [windowMenu addItem:[NSMenuItem separatorItem]];
    CjguiAddStandardMenuItem(windowMenu,@"Bring All to Front",@selector(arrangeInFront:),@"",0);
    NSMenuItem *windowItem=[[NSMenuItem alloc] initWithTitle:@"Window" action:nil keyEquivalent:@""];
    windowItem.submenu=windowMenu;
    [mainMenu addItem:windowItem];
    [menus setObject:windowMenu forKey:@"Window"];
    NSApp.windowsMenu=windowMenu;
    // These windows are created by the narrow bridge, without NSDocument or
    // NSWindowController registering them. Rebind entries to this rebuilt
    // standard menu through AppKit's public window-menu lifecycle.
    for(NSUInteger i=0;i<kCjguiSessionCapacity;i++) {
        CJGuiInternalSession *ctx=gCjguiSessions[i];
        if(!gCjguiSessionOccupied[i] || !ctx || ctx.destroyed || !ctx.window ||
            ctx.window.excludedFromWindowsMenu) continue;
        [NSApp removeWindowsItem:ctx.window];
        [NSApp addWindowsItem:ctx.window title:ctx.window.title filename:NO];
    }
}

static BOOL CjguiComposableMenuDeclaresShortcut(CJGuiInternalSession *session, NSString *shortcut) {
    if (!session || shortcut.length == 0) return NO;
    for (CJGuiInternalComposableCommandMenuItem *entry in session.composableCommandMenuItems) {
        if ([entry.shortcut isEqualToString:shortcut]) return YES;
    }
    return NO;
}

// Match native command forwarding to the same active scope AppKit projects.
// A `presentationOnly` declaration is also admitted while another layer holds
// focus: it changes how commands are presented and never reads the focused
// accepted node, so it cannot act on the covering layer's target.  Cangjie
// still re-resolves the declaration against the accepted scene and rejects a
// stale, disabled or retargeted command.
// `enabled` is deliberately not part of this predicate: a disabled declared
// command still owns its chord long enough for Cangjie to reject it against
// the accepted scene.  Falling through to an unrelated copy/paste action
// would turn a disabled command into a different owner operation.
static BOOL CjguiComposableActiveScopeDeclaresShortcut(CJGuiInternalSession *session, NSString *shortcut) {
    if (!session || shortcut.length == 0 || !session.composableSceneOverlay) return NO;
    CJGuiInternalComposableSceneNode *active = [session.composableSceneOverlay activeFocusableNode];
    uint64_t activeScope = active ? active.node.inputScope : 0;
    for (CJGuiInternalComposableCommandMenuItem *entry in session.composableCommandMenuItems) {
        if ([entry.shortcut isEqualToString:shortcut] &&
            (entry.focusScope == activeScope || entry.presentationOnly)) return YES;
    }
    return NO;
}

static BOOL CjguiComposableActiveNonTextTransferOwnsShortcut(CJGuiInternalSession *session,
                                                              NSString *shortcut, uint32_t transferRole) {
    if (!session || !session.composableSceneOverlay || shortcut.length == 0) return NO;
    CJGuiInternalComposableSceneNode *active = [session.composableSceneOverlay activeFocusableNode];
    // Standard AppKit text editing retains Cmd-C/V/A/X.  Only a focused
    // non-text control may reserve the two transfer equivalents.
    if (!active || CjguiComposableNodeIsTextInput(active.node.nodeKind)) return NO;
    if (CjguiComposableActiveScopeDeclaresShortcut(session, shortcut)) return YES;
    return CjguiComposableDataTransferItemForNode(session, active.node.nodeId, active.node.resourceId,
        active.node.nodeKind, transferRole) != nil;
}

static void CjguiSuppressStandardEditShortcut(NSMenu *editMenu, SEL action,
                                              BOOL hasDeclaredOwnerShortcut) {
    if (!editMenu || !action || !hasDeclaredOwnerShortcut) return;
    for (NSInteger index = 0; index < (NSInteger)editMenu.numberOfItems; index++) {
        NSMenuItem *item = [editMenu itemAtIndex:index];
        if (item.action != action) continue;
        // A disabled or layer-covered owner declaration still reserves its
        // chord. Otherwise AppKit's responder chain could silently execute a
        // different Undo/Redo path before the Cangjie owner has a chance to
        // reject it. Text fallback remains available only without an owner
        // declaration for that standard chord.
        item.keyEquivalent = @"";
        item.keyEquivalentModifierMask = 0;
        return;
    }
}

static void CjguiReserveStandardEditShortcutsForComposableOwner(
    NSMutableDictionary<NSString *, NSMenu *> *menus, CJGuiInternalSession *session) {
    NSMenu *editMenu = [menus objectForKey:@"Edit"];
    // Cmd-C/V have two possible non-text owners: an explicitly declared
    // command in the focused scope, or a declared transfer source/target.
    // Suppress AppKit's responder equivalent only at that focused boundary;
    // a text proxy stays on the standard edit route.
    BOOL reserveCopy = CjguiComposableActiveNonTextTransferOwnsShortcut(
        session, @"shortcut:command+c", CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE);
    BOOL reservePaste = CjguiComposableActiveNonTextTransferOwnsShortcut(
        session, @"shortcut:command+v", CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET);
    if (CjguiDataTransferTraceEnabled()) {
        CJGuiInternalComposableSceneNode *active = [session.composableSceneOverlay activeFocusableNode];
        NSLog(@"cjgui: transfer menu window=%ld active=%@ scene=%llu transfer=%llu reserve_copy=%@ reserve_paste=%@",
              (long)(session.window ? session.window.windowNumber : 0),
              active ? @(active.node.nodeId) : @"none",
              (unsigned long long)session.composableSceneVersion,
              (unsigned long long)session.composableDataTransferVersion,
              reserveCopy ? @"yes" : @"no", reservePaste ? @"yes" : @"no");
    }
    CjguiSuppressStandardEditShortcut(editMenu, @selector(copy:), reserveCopy);
    CjguiSuppressStandardEditShortcut(editMenu, @selector(paste:), reservePaste);
    CjguiSuppressStandardEditShortcut(
        editMenu, @selector(undo:),
        CjguiComposableMenuDeclaresShortcut(session, @"shortcut:command+z"));
    CjguiSuppressStandardEditShortcut(
        editMenu, @selector(redo:),
        CjguiComposableMenuDeclaresShortcut(session, @"shortcut:shift+command+z"));
    CjguiSuppressStandardEditShortcut([menus objectForKey:@"File"],@selector(performClose:),
        CjguiComposableMenuDeclaresShortcut(session,@"shortcut:command+w"));
}

// One actual process-global menu projection. The dispatcher still resolves a
// command against the CURRENT key owner at invocation; scene/body revisions
// are not retained as action authority. The copied key covers every field
// written below and each reserved responder equivalent. A foreign main-menu
// replacement or owner generation change always misses this cache.
static __weak NSMenu *gCjguiInstalledComposableCommandMenu;
static NSArray *gCjguiInstalledComposableCommandMenuProjection;
static NSArray *CjguiComposableCommandMenuProjection(CJGuiInternalSession *session, NSString *appName) {
    NSMutableArray *projection=[NSMutableArray arrayWithObjects:appName,
        @(NSApp.keyWindow.windowNumber),@(session.rendererSessionToken),@(session.sessionGeneration),
        @(CjguiComposableActiveNonTextTransferOwnsShortcut(session,@"shortcut:command+c",CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE)),
        @(CjguiComposableActiveNonTextTransferOwnsShortcut(session,@"shortcut:command+v",CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET)),
        @(CjguiComposableMenuDeclaresShortcut(session,@"shortcut:command+z")),
        @(CjguiComposableMenuDeclaresShortcut(session,@"shortcut:shift+command+z")),
        @(CjguiComposableMenuDeclaresShortcut(session,@"shortcut:command+w")),nil];
    CJGuiInternalComposableSceneNode *active=[session.composableSceneOverlay activeFocusableNode];
    uint64_t scope=active ? active.node.inputScope : 0;
    for(CJGuiInternalComposableCommandMenuItem *entry in session.composableCommandMenuItems) {
        if(entry.menuGroup.length==0) continue;
        [projection addObject:@[entry.menuGroup ?: @"",@(entry.menuSection),entry.title ?: @"",
            entry.commandId ?: @"",@(entry.enabled && entry.focusScope==scope),@(entry.checked),entry.shortcut ?: @"",
            @(entry.declarationToken),@(entry.targetNodeId),@(entry.targetResourceId),@(entry.targetNodeKind)]];
    }
    return [projection copy];
}
static void CjguiRebuildComposableCommandMenuForKeyWindow(void) {
    if (!CjguiIsMainThread()) return;
    NSString *appName = NSProcessInfo.processInfo.processName;
    if (appName.length == 0) appName = @"CJGUI";
    CJGuiInternalSession *session = CjguiComposableCommandMenuKeySession();
    NSArray *projection=CjguiComposableCommandMenuProjection(session,appName);
    if(gCjguiInstalledComposableCommandMenu && NSApp.mainMenu==gCjguiInstalledComposableCommandMenu &&
        [projection isEqualToArray:gCjguiInstalledComposableCommandMenuProjection]) return;
    NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:appName];
    mainMenu.autoenablesItems = NO;
    NSMutableDictionary<NSString *, NSMenu *> *menus = [NSMutableDictionary dictionary];
    CjguiAddStandardApplicationMenus(mainMenu, menus);
    CjguiReserveStandardEditShortcutsForComposableOwner(menus, session);
    if (!session) {
        [NSApp setMainMenu:mainMenu];
        gCjguiInstalledComposableCommandMenu=mainMenu;
        gCjguiInstalledComposableCommandMenuProjection=projection;
        return;
    }
    NSMutableDictionary<NSString *, NSNumber *> *lastSections = [NSMutableDictionary dictionary];
    for (CJGuiInternalComposableCommandMenuItem *entry in session.composableCommandMenuItems) {
        if (entry.menuGroup.length == 0) continue;
        NSMenu *submenu = [menus objectForKey:entry.menuGroup];
        if (!submenu) {
            submenu = [[NSMenu alloc] initWithTitle:entry.menuGroup];
            submenu.autoenablesItems = NO;
            NSMenuItem *groupItem = [[NSMenuItem alloc] initWithTitle:entry.menuGroup action:nil keyEquivalent:@""];
            groupItem.submenu = submenu;
            [mainMenu addItem:groupItem];
            [menus setObject:submenu forKey:entry.menuGroup];
        }
        NSNumber *previousSection = [lastSections objectForKey:entry.menuGroup];
        if ((!previousSection && submenu.numberOfItems > 0) ||
            (previousSection && previousSection.unsignedIntValue != entry.menuSection)) {
            [submenu addItem:[NSMenuItem separatorItem]];
        }
        [lastSections setObject:@(entry.menuSection) forKey:entry.menuGroup];
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:entry.title
                                                       action:@selector(invokeComposableCommand:)
                                                keyEquivalent:@""];
        item.target = [CJGuiInternalComposableCommandMenuDispatcher sharedDispatcher];
        item.representedObject = entry.commandId;
        CJGuiInternalComposableSceneNode *active = [session.composableSceneOverlay activeFocusableNode];
        BOOL activeScopeEnabled = entry.enabled && (active ? entry.focusScope == active.node.inputScope :
                                                     entry.focusScope == 0);
        item.enabled = activeScopeEnabled;
        item.state = entry.checked ? NSControlStateValueOn : NSControlStateValueOff;
        [item setAccessibilityIdentifier:[@"cjgui.composable-command." stringByAppendingString:entry.commandId]];
        if (activeScopeEnabled) CjguiConfigureComposableMenuKeyEquivalent(item, entry.shortcut);
        [submenu addItem:item];
    }
    mainMenu.delegate=[CJGuiInternalComposableCommandMenuDispatcher sharedDispatcher];
    for (NSMenu *submenu in menus.allValues)
        submenu.delegate=[CJGuiInternalComposableCommandMenuDispatcher sharedDispatcher];
    [NSApp setMainMenu:mainMenu];
    gCjguiInstalledComposableCommandMenu=mainMenu;
    gCjguiInstalledComposableCommandMenuProjection=projection;
#ifdef CJGUI_INTERNAL_TESTING
    gCjguiComposableCommandMenuRebuildCount += 1;
#endif
}
