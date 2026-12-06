// Tests only a local command queue and a detached Edit item. No NSPasteboard,
// NSApplication, NSWindow, or process-global menu is involved.
#define CJGUI_INTERNAL_TESTING 1
#import "../cjgui_internal_renderer.m"

static BOOL check(BOOL condition, const char *name) {
    fprintf(stderr, "%s %s\n", condition ? "PASS" : "RED", name);
    return condition;
}

int main(void) {
    @autoreleasepool {
        CJGuiInternalSession *session = [CJGuiInternalSession new];
        CJGuiInternalComposableSceneOverlay *overlay = [[CJGuiInternalComposableSceneOverlay alloc]
            initWithFrame:NSMakeRect(0, 0, 220, 120) session:session];
        session.composableSceneOverlay = overlay;
        session.composableSceneVersion = 1;
        CJGuiInternalComposableSceneNode *text = [CJGuiInternalComposableSceneNode new];
        text.node = (CjguiInternalRendererComposableNode){
            .nodeId = 1, .nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT,
            .resourceId = 1, .projectionVersion = 1, .isInteractive = 1
        };
        overlay.nodes = @[text];
        session.composableNodes = [@[text] mutableCopy];
        CJGuiInternalComposableCommandMenuItem *declaration = [CJGuiInternalComposableCommandMenuItem new];
        declaration.shortcut = @"shortcut:command+x";
        declaration.commandId = @"document.cut";
        declaration.enabled = YES;
        declaration.declarationToken = 21;
        declaration.focusScope = 0;
        session.composableCommandMenuItems = [@[declaration] mutableCopy];

        NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Detached Edit"];
        NSMenuItem *cut = [[NSMenuItem alloc] initWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
        cut.keyEquivalentModifierMask = NSEventModifierFlagCommand;
        [edit addItem:cut];
        NSMutableDictionary *menus = [@{@"Edit": edit} mutableCopy];

        CjguiReserveStandardEditShortcutsForComposableOwner(menus, session);
        BOOL reserved = check(cut.keyEquivalent.length == 0, "declared_cut_reserves_standard_equivalent");
        BOOL consumed = [overlay textView:overlay.inputProxy doCommandBySelector:@selector(cut:)];
        CJGuiInternalQueuedInteraction *command = session.pendingInteractions.lastObject;
        BOOL forwarded = check(consumed && command.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
            [command.formText isEqual:@"shortcut:command+x"] && session.pendingInteractions.count == 1,
            "declared_cut_selector_queues_one_window_command");

        [session.pendingInteractions removeAllObjects];
        [overlay.inputProxy cut:nil];
        BOOL responder = check(session.pendingInteractions.count == 1 &&
            [((CJGuiInternalQueuedInteraction *)session.pendingInteractions.lastObject).formText
                isEqual:@"shortcut:command+x"], "declared_cut_direct_responder_queues_once");

        [session.pendingInteractions removeAllObjects];
        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
            modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:0 context:nil
            characters:@"x" charactersIgnoringModifiers:@"x" isARepeat:NO keyCode:7];
        BOOL keyboard = check([overlay performKeyEquivalent:key] && session.pendingInteractions.count == 1 &&
            [((CJGuiInternalQueuedInteraction *)session.pendingInteractions.lastObject).formText
                isEqual:@"shortcut:command+x"], "physical_key_equivalent_queues_declared_cut_once");

        declaration.focusScope = 2;
        [session.pendingInteractions removeAllObjects];
        cut.keyEquivalent = @"x";
        CjguiReserveStandardEditShortcutsForComposableOwner(menus, session);
        BOOL available = check([cut.keyEquivalent isEqual:@"x"] &&
            ![overlay textView:overlay.inputProxy doCommandBySelector:@selector(cut:)] &&
            session.pendingInteractions.count == 0, "other_scope_preserves_standard_cut");
        return reserved && forwarded && responder && keyboard && available ? 0 : 1;
    }
}
