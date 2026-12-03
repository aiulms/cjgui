// Included from cjgui_internal_renderer.m between cjgui_internal_renderer_copy_data_transfer_event_binary and the form-event enqueue seam; composable command-menu and key-equivalent test entry points under CJGUI_INTERNAL_TESTING.
#ifdef CJGUI_INTERNAL_TESTING
static NSMenuItem *gCjguiCapturedComposableCommandMenuItem;

static NSMenuItem *CjguiFindComposableCommandMenuItem(NSMenu *menu, NSString *commandId) {
    if (!menu || commandId.length == 0) return nil;
    for (NSInteger index = 0; index < (NSInteger)menu.numberOfItems; index++) {
        NSMenuItem *item = [menu itemAtIndex:index];
        if ([item.representedObject isKindOfClass:[NSString class]] &&
            [(NSString *)item.representedObject isEqualToString:commandId]) {
            return item;
        }
        NSMenuItem *nested = CjguiFindComposableCommandMenuItem(item.submenu, commandId);
        if (nested) return nested;
    }
    return nil;
}

static BOOL CjguiPerformComposableCommandMenuItem(NSMenu *menu, NSString *commandId, NSMenuItem **outItem) {
    NSMenuItem *item = CjguiFindComposableCommandMenuItem(menu, commandId);
    NSMenu *parent = item.menu;
    NSInteger index = parent ? [parent indexOfItem:item] : -1;
    if (!item || !item.enabled || !parent || index < 0) return NO;
    [parent performActionForItemAtIndex:index];
    if (outItem) *outItem = item;
    return YES;
}

static BOOL CjguiMenuContainsAction(NSMenu *menu, SEL action) {
    if (!menu || !action) return NO;
    for (NSInteger index = 0; index < (NSInteger)menu.numberOfItems; index++) {
        NSMenuItem *item = [menu itemAtIndex:index];
        if (item.action == action) return YES;
        if (CjguiMenuContainsAction(item.submenu, action)) return YES;
    }
    return NO;
}

static NSMenuItem *CjguiFindMenuItemWithAction(NSMenu *menu, SEL action) {
    if (!menu || !action) return nil;
    for (NSInteger index = 0; index < (NSInteger)menu.numberOfItems; index++) {
        NSMenuItem *item = [menu itemAtIndex:index];
        if (item.action == action) return item;
        NSMenuItem *nested = CjguiFindMenuItemWithAction(item.submenu, action);
        if (nested) return nested;
    }
    return nil;
}

static BOOL CjguiMenuItemHasKeyEquivalent(NSMenuItem *item, NSString *key,
                                          NSEventModifierFlags modifiers) {
    return item && [item.keyEquivalent.lowercaseString isEqualToString:key] &&
        item.keyEquivalentModifierMask == modifiers;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_observe_composable_command_menu_projection(uint64_t *outRebuildCount,
                                                                          uint32_t *outStandardMenuFlags) {
    if (!outRebuildCount || !outStandardMenuFlags) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outRebuildCount = 0;
    *outStandardMenuFlags = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_observe_composable_command_menu_projection(outRebuildCount,
                                                                                               outStandardMenuFlags);
        });
        return status;
    }
    NSMenu *mainMenu = NSApp.mainMenu;
    *outRebuildCount = gCjguiComposableCommandMenuRebuildCount;
    if (CjguiMenuContainsAction(mainMenu, @selector(terminate:)) &&
        CjguiMenuContainsAction(mainMenu, @selector(hide:))) {
        *outStandardMenuFlags |= 1u;
    }
    if (CjguiMenuContainsAction(mainMenu, @selector(copy:)) &&
        CjguiMenuContainsAction(mainMenu, @selector(paste:)) &&
        CjguiMenuContainsAction(mainMenu, @selector(selectAll:))) {
        *outStandardMenuFlags |= 2u;
    }
    return mainMenu && *outStandardMenuFlags == 3u ? CJGUI_INTERNAL_RENDERER_OK :
        CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_observe_current_composable_menu_item(const char *commandId,
                                                                    uint32_t *outStateFlags) {
    if (!outStateFlags) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outStateFlags = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_observe_current_composable_menu_item(commandId, outStateFlags);
        });
        return status;
    }
    NSString *nativeCommandId = commandId ? [NSString stringWithUTF8String:commandId] : nil;
    NSMenuItem *item = CjguiFindComposableCommandMenuItem(NSApp.mainMenu, nativeCommandId);
    if (!nativeCommandId || !item) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (item.enabled) *outStateFlags |= 1u;
    if (item.state == NSControlStateValueOn) *outStateFlags |= 2u;
    if (item.keyEquivalent.length > 0) *outStateFlags |= 4u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// This does not synthesize a renderer event. It finds the NSMenuItem that the
// accepted Cangjie command projection installed and invokes its AppKit action
// exactly as a menu selection would. The Cangjie probe then drains the normal
// FIFO and proves owner dispatch independently.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_prepare_composable_command_menu(uint64_t session,
                                                              uint32_t *outReadinessFlags) {
    if (!outReadinessFlags) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outReadinessFlags = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_prepare_composable_command_menu(session, outReadinessFlags);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || !ctx.app) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    // These short-lived notification observations belong exclusively to the
    // integration test. They establish the AppKit precondition before menu
    // selection, without adding a production focus policy or a nested run
    // loop on the main thread.
    __block BOOL didBecomeActive = NO;
    __block BOOL didBecomeKey = NO;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id activeObserver = [center addObserverForName:NSApplicationDidBecomeActiveNotification
                                             object:ctx.app queue:nil
                                         usingBlock:^(NSNotification *note) {
        (void)note;
        didBecomeActive = YES;
    }];
    id keyObserver = [center addObserverForName:NSWindowDidBecomeKeyNotification
                                          object:ctx.window queue:nil
                                      usingBlock:^(NSNotification *note) {
        (void)note;
        didBecomeKey = YES;
    }];
    [ctx.app activateIgnoringOtherApps:YES];
    [ctx.window makeKeyAndOrderFront:nil];
    [ctx.app updateWindows];
    [center removeObserver:activeObserver];
    [center removeObserver:keyObserver];

    if (CjguiIsMainThread()) *outReadinessFlags |= 1u;
    if (ctx.app.activationPolicy == NSApplicationActivationPolicyRegular) *outReadinessFlags |= 2u;
    if (ctx.app.isRunning) *outReadinessFlags |= 4u;
    if (ctx.app.isActive) *outReadinessFlags |= 8u;
    if (ctx.window.isVisible) *outReadinessFlags |= 16u;
    if (ctx.window.canBecomeKeyWindow) *outReadinessFlags |= 32u;
    if (ctx.window.isKeyWindow) *outReadinessFlags |= 64u;
    if (ctx.app.keyWindow == ctx.window) *outReadinessFlags |= 128u;
    if (didBecomeActive) *outReadinessFlags |= 256u;
    if (didBecomeKey) *outReadinessFlags |= 512u;
    return (ctx.app.keyWindow == ctx.window && ctx.window.isKeyWindow) ?
        CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_observe_current_composable_command_menu(uint32_t *outReadinessFlags) {
    if (!outReadinessFlags) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outReadinessFlags = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_observe_current_composable_command_menu(outReadinessFlags);
        });
        return status;
    }
    NSApplication *app = NSApp;
    NSWindow *window = app.keyWindow;
    CJGuiInternalSession *ctx = window ? objc_getAssociatedObject(window, &CJGuiSessionWindowAssociationKey) : nil;
    if (CjguiIsMainThread()) *outReadinessFlags |= 1u;
    if (app.activationPolicy == NSApplicationActivationPolicyRegular) *outReadinessFlags |= 2u;
    if (app.isRunning) *outReadinessFlags |= 4u;
    if (app.isActive) *outReadinessFlags |= 8u;
    if (window.isVisible) *outReadinessFlags |= 16u;
    if (window.canBecomeKeyWindow) *outReadinessFlags |= 32u;
    if (window.isKeyWindow) *outReadinessFlags |= 64u;
    if (window && app.keyWindow == window && ctx && !ctx.destroyed) *outReadinessFlags |= 128u;
    return (window && window.isKeyWindow && ctx && !ctx.destroyed) ?
        CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_prepare_composable_command_menu_window(const char *title,
                                                                     uint32_t *outReadinessFlags) {
    if (!outReadinessFlags) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outReadinessFlags = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_prepare_composable_command_menu_window(title, outReadinessFlags);
        });
        return status;
    }
    NSString *targetTitle = title ? [NSString stringWithUTF8String:title] : nil;
    if (!targetTitle) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSWindow *target = nil;
    for (NSWindow *candidate in NSApp.windows) {
        if ([candidate.title isEqualToString:targetTitle] &&
            objc_getAssociatedObject(candidate, &CJGuiSessionWindowAssociationKey)) {
            target = candidate;
            break;
        }
    }
    if (!target) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // LaunchServices starts the normal bundle with regular activation policy,
    // but a user foreground application may still own activation at this
    // instant. This test-only request does not claim success; the Cangjie
    // scheduler's following observation must prove the key transition.
    [NSApp activateIgnoringOtherApps:YES];
    [target makeKeyAndOrderFront:nil];
    // `makeKeyAndOrderFront:` can enqueue the activation/key transition. Do
    // not spin a nested run loop here: the normal Cangjie application
    // scheduler owns the bounded wait. Its next observation must prove the
    // actual key window before a test is allowed to select any menu item.
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_standard_quit_menu_item(void) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_invoke_standard_quit_menu_item();
        });
        return status;
    }
    NSMenuItem *item = CjguiFindMenuItemWithAction(NSApp.mainMenu, @selector(terminate:));
    NSMenu *parent = item.menu;
    NSInteger index = parent ? [parent indexOfItem:item] : -1;
    if (item && item.enabled && parent && index >= 0) {
        [parent performActionForItemAtIndex:index];
    } else {
        // A hidden normal application has no enabled main-menu item, yet its
        // Dock/Application Quit path still enters this exact standard AppKit
        // responder. This test seam invokes that responder rather than
        // fabricating a Cangjie event or selecting a renderer session.
        [NSApp terminate:nil];
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_application_hidden(uint8_t hidden,
                                                     uint32_t *outNoKeyWindow) {
    if (!outNoKeyWindow) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNoKeyWindow = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_set_application_hidden(hidden, outNoKeyWindow);
        });
        return status;
    }
    if (hidden) {
        [NSApp hide:nil];
    } else {
        [NSApp unhideWithoutActivation];
    }
    *outNoKeyWindow = NSApp.keyWindow ? 0u : 1u;
    // AppKit may deliver the hide transition on the next ordinary scheduler
    // turn. The test observes the resulting no-key state separately instead
    // of spinning a nested main loop here.
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_observe_standard_edit_shortcuts(uint32_t *outShortcutFlags) {
    if (!outShortcutFlags) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outShortcutFlags = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_observe_standard_edit_shortcuts(outShortcutFlags);
        });
        return status;
    }
    NSMenuItem *undoItem = CjguiFindMenuItemWithAction(NSApp.mainMenu, @selector(undo:));
    NSMenuItem *redoItem = CjguiFindMenuItemWithAction(NSApp.mainMenu, @selector(redo:));
    if (!undoItem || !redoItem) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (CjguiMenuItemHasKeyEquivalent(undoItem, @"z", NSEventModifierFlagCommand)) {
        *outShortcutFlags |= 1u;
    }
    if (CjguiMenuItemHasKeyEquivalent(redoItem, @"z",
                                      NSEventModifierFlagCommand | NSEventModifierFlagShift)) {
        *outShortcutFlags |= 2u;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_composable_menu_item(uint64_t session, const char *commandId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_invoke_composable_menu_item(session, commandId);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    NSString *nativeCommandId = commandId ? [NSString stringWithUTF8String:commandId] : nil;
    // This helper intentionally performs no activation, focus mutation or
    // nested run loop. The preceding preparation step must already have made
    // a normal AppKit window key; production dispatch likewise resolves only
    // from the current NSApp.keyWindow at selection time.
    if (!ctx || !ctx.window || !nativeCommandId || ctx.window != NSApp.keyWindow) {
        NSLog(@"cjgui command menu test: invalid key session=%@ key=%@", ctx.window, NSApp.keyWindow);
        return ctx ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSUInteger pendingBefore = ctx.pendingInteractions.count;
    NSMenuItem *selectedItem = nil;
    if (!CjguiPerformComposableCommandMenuItem(NSApp.mainMenu, nativeCommandId, &selectedItem) || !selectedItem) {
        NSLog(@"cjgui command menu test: menu item missing id=%@ root=%@", nativeCommandId, NSApp.mainMenu);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CJGuiInternalQueuedInteraction *last = ctx.pendingInteractions.lastObject;
    if (!(ctx.pendingInteractions.count == pendingBefore + 1 &&
        last.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND &&
        [last.formText isEqualToString:nativeCommandId])) {
        NSLog(@"cjgui command menu test: no FIFO action before=%lu after=%lu kind=%u text=%@", (unsigned long)pendingBefore,
              (unsigned long)ctx.pendingInteractions.count, last.kind, last.formText);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_current_composable_menu_item(const char *commandId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_invoke_current_composable_menu_item(commandId);
        });
        return status;
    }
    NSWindow *window = NSApp.keyWindow;
    CJGuiInternalSession *ctx = window ? objc_getAssociatedObject(window, &CJGuiSessionWindowAssociationKey) : nil;
    NSString *nativeCommandId = commandId ? [NSString stringWithUTF8String:commandId] : nil;
    if (!window || !ctx || ctx.destroyed || !nativeCommandId) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSUInteger pendingBefore = ctx.pendingInteractions.count;
    NSMenuItem *selectedItem = nil;
    if (!CjguiPerformComposableCommandMenuItem(NSApp.mainMenu, nativeCommandId, &selectedItem) || !selectedItem) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CJGuiInternalQueuedInteraction *last = ctx.pendingInteractions.lastObject;
    return (ctx.pendingInteractions.count == pendingBefore + 1 &&
            last.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND &&
            [last.formText isEqualToString:nativeCommandId]) ?
        CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_dispatch_current_composable_command_shortcut(
    uint16_t keyCode, uint64_t modifiers, const char *characters) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_dispatch_current_composable_command_shortcut(
                keyCode, modifiers, characters);
        });
        return status;
    }
    NSWindow *window = NSApp.keyWindow;
    CJGuiInternalSession *ctx = window ? objc_getAssociatedObject(window, &CJGuiSessionWindowAssociationKey) : nil;
    NSString *text = characters ? [NSString stringWithUTF8String:characters] : nil;
    if (!window || !ctx || ctx.destroyed || text.length == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // A physical Shift-Cmd-Z event has characters "Z" but
    // charactersIgnoringModifiers "z". Using the same value for both makes
    // AppKit key-equivalent matching diverge from a normal keyboard event.
    NSString *unmodifiedText = text.lowercaseString;
    NSUInteger pendingBefore = ctx.pendingInteractions.count;
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                 modifierFlags:(NSEventModifierFlags)modifiers timestamp:0.0
                                      windowNumber:window.windowNumber context:nil characters:text
                         charactersIgnoringModifiers:unmodifiedText isARepeat:NO keyCode:keyCode];
    if (!event) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    [NSApp sendEvent:event];
    return ctx.pendingInteractions.count == pendingBefore + 1 ?
        CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_dispatch_current_composable_key(
    uint16_t keyCode, uint64_t modifiers, const char *characters) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_dispatch_current_composable_key(
                keyCode, modifiers, characters);
        });
        return status;
    }
    NSWindow *window = NSApp.keyWindow;
    CJGuiInternalSession *ctx = window ? objc_getAssociatedObject(window, &CJGuiSessionWindowAssociationKey) : nil;
    NSString *text = characters ? [NSString stringWithUTF8String:characters] : nil;
    if (!window || !ctx || ctx.destroyed || text.length == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                 modifierFlags:(NSEventModifierFlags)modifiers timestamp:0.0
                                  windowNumber:window.windowNumber context:nil characters:text
                     charactersIgnoringModifiers:text isARepeat:NO keyCode:keyCode];
    if (!event) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSUInteger pendingBefore = ctx.pendingInteractions.count;
    [NSApp sendEvent:event];
    // At least one queued interaction means the event was delivered into the
    // production route; a Command chord may legitimately produce a declared
    // shortcut interaction in addition to the generic navigation route, so the
    // probe asserts the delivered kinds/texts instead of a fixed count.
    return ctx.pendingInteractions.count > pendingBefore ?
        CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

// Exercise the actual NSWindow key-equivalent route for a named test session.
// This does not change the key window, synthesize an interaction, or retry.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_dispatch_session_composable_key_equivalent(
    uint64_t session, uint16_t keyCode, uint64_t modifiers, const char *characters,
    uint32_t *outRouteFlags) {
    if (!outRouteFlags) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outRouteFlags = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_dispatch_session_composable_key_equivalent(
                session, keyCode, modifiers, characters, outRouteFlags);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.window || !ctx.composableSceneOverlay)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outRouteFlags |= 1u;
    if (ctx.composableSceneOverlay.window != ctx.window) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    *outRouteFlags |= 2u;
    if (CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay)) *outRouteFlags |= 4u;
    NSString *text = characters ? [NSString stringWithUTF8String:characters] : nil;
    if (text.length == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                 modifierFlags:(NSEventModifierFlags)modifiers timestamp:0.0
                                  windowNumber:ctx.window.windowNumber context:nil characters:text
                     charactersIgnoringModifiers:text.lowercaseString isARepeat:NO keyCode:keyCode];
    if (!event) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSUInteger pendingBefore = ctx.pendingInteractions.count;
    if ([ctx.window performKeyEquivalent:event]) *outRouteFlags |= 8u;
    if (ctx.pendingInteractions.count > pendingBefore) *outRouteFlags |= 16u;
    return (*outRouteFlags & 24u) == 24u ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_capture_current_composable_menu_item(const char *commandId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_capture_current_composable_menu_item(commandId);
        });
        return status;
    }
    NSWindow *window = NSApp.keyWindow;
    CJGuiInternalSession *ctx = window ? objc_getAssociatedObject(window, &CJGuiSessionWindowAssociationKey) : nil;
    NSString *nativeCommandId = commandId ? [NSString stringWithUTF8String:commandId] : nil;
    NSMenuItem *item = CjguiFindComposableCommandMenuItem(NSApp.mainMenu, nativeCommandId);
    if (!window || !ctx || ctx.destroyed || !item || !item.enabled) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    gCjguiCapturedComposableCommandMenuItem = item;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_captured_composable_menu_item(void) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_invoke_captured_composable_menu_item();
        });
        return status;
    }
    NSWindow *keyWindow = NSApp.keyWindow;
    CJGuiInternalSession *target = keyWindow ? objc_getAssociatedObject(keyWindow, &CJGuiSessionWindowAssociationKey) : nil;
    NSMenuItem *item = gCjguiCapturedComposableCommandMenuItem;
    if (!keyWindow || !target || target.destroyed || !item || !item.enabled || !item.target || !item.action) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSUInteger pendingBefore = target.pendingInteractions.count;
    // A key-window transition rebuilds NSApp.mainMenu, so an old item no
    // longer has a parent menu/index. Replaying that real item's retained
    // target and selector is the AppKit representation of a delayed callback;
    // the dispatcher still resolves the receiver from the *current* key
    // window and then queues the ordinary FIFO event.
    [NSApp sendAction:item.action to:item.target from:item];
    CJGuiInternalQueuedInteraction *last = target.pendingInteractions.lastObject;
    return (target.pendingInteractions.count == pendingBefore + 1 &&
            last.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND) ?
        CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}
#endif
