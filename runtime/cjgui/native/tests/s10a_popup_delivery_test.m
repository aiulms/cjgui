// Directly drives the accepted AX projection and native pointer/AX activation.
// No application window, AppKit menu tree, or desktop input is used.
#define CJGUI_INTERNAL_TESTING 1
#import "../cjgui_internal_renderer.m"

// Supply the accepted responder fact without instantiating an NSWindow.
@interface S10APopupOverlay : CJGuiInternalComposableSceneOverlay
@end
@implementation S10APopupOverlay
- (BOOL)accessibilityNodeIsFocused:(id<CjguiMacAccessibilityNode>)node {
    return node.node.nodeId == self.activeNodeId;
}
@end

static CJGuiInternalComposableSceneNode *popupNode(uint32_t kind, uint64_t nodeId,
    NSString *key, NSString *parent, NSString *label, uint32_t role, uint32_t state, uint64_t scope) {
    CJGuiInternalComposableSceneNode *node = [CJGuiInternalComposableSceneNode new];
    CjguiInternalRendererComposableNode raw = {0};
    raw.nodeKind = kind;
    raw.nodeId = nodeId;
    raw.projectionVersion = 1;
    raw.width = raw.clipWidth = 120;
    raw.height = raw.clipHeight = 30;
    node.semanticId = node.semanticBindingKey = key;
    node.label = @"";
    node.value = @"";
    raw.semanticRole = role;
    raw.semanticState = state;
    raw.inputScope = scope;
    raw.isInteractive = !CjguiAccessibilityIsPopupContainer(role);
    raw.resourceId = (int64_t)nodeId;
    raw.fontSize = 13;
    raw.textAlpha = 1;
    node.node = raw;
    node.semanticRowKey = key;
    node.semanticParentRowKey = parent;
    node.semanticLabel = label;
    return node;
}

static void acceptPopupTree(CJGuiInternalComposableSceneOverlay *overlay, NSArray *nodes) {
    [nodes enumerateObjectsUsingBlock:^(CJGuiInternalComposableSceneNode *node, NSUInteger i, BOOL *stop) {
        node.index = i;
    }];
    overlay.session.composableNodes = [nodes mutableCopy];
    overlay.nodes = nodes;
    [overlay reconcileAccessibilityActions];
}

static void finishPopupTurn(void) {
    // A sentinel follows the production dispatch block on the main queue.
    // The test drives its top-level run loop, with no time-based ordering.
    dispatch_async(dispatch_get_main_queue(), ^{ CFRunLoopStop(CFRunLoopGetMain()); });
    CFRunLoopRun();
}

static NSString *popupTestTarget(id target) { return [target accessibilityIdentifier] ?: @"scene"; }

#define POPUP_CHECK(condition, message) do { \
    if (!(condition)) { fprintf(stderr, "RED popup_%s\n", message); return 1; } \
} while (0)

static int testDirectPopupDelivery(BOOL pointer, BOOL dialog, BOOL supersede, BOOL alreadyFocused,
                                   const char *intervalMs, NSTimeInterval expectedDelay,
                                   NSTimeInterval pointerHold) {
    if (intervalMs) setenv("CJGUI_AX_POPUP_SPEECH_INTERVAL_MS", intervalMs, 1);
    else unsetenv("CJGUI_AX_POPUP_SPEECH_INTERVAL_MS");
    CJGuiInternalSession *session = [CJGuiInternalSession new];
    CJGuiInternalComposableSceneOverlay *overlay = [[S10APopupOverlay alloc]
        initWithFrame:NSMakeRect(0, 0, 340, 180) session:session];
    session.composableSceneOverlay = overlay;
    session.composableSceneVersion = 1;
    uint32_t role = dialog ? 6u : CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON;
    uint32_t state = dialog ? 0 : CjguiAXExpandable;
    NSString *openerLabel = dialog ? @"查找规则" : @"更多";
    CJGuiInternalComposableSceneNode *opener = popupNode(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON,
        101, @"opener", nil, openerLabel, role, state, 0);
    CJGuiInternalComposableSceneNode *opened = popupNode(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON,
        101, @"opener", nil, openerLabel, role, dialog ? state : state | CjguiAXExpanded, 0);
    CJGuiInternalComposableSceneNode *popup = popupNode(CJGUI_INTERNAL_RENDERER_COMPOSABLE_LAYER_BACKDROP,
        102, @"popup", @"opener", @"结果", dialog ? CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG :
        CJGUI_COMPOSABLE_UI_SEMANTIC_MENU, 0, 1);
    CJGuiInternalComposableSceneNode *child = popupNode(dialog ? CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT :
        CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON, 103, @"child", @"popup", @"项目",
        dialog ? 0 : CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM, 0, 1);
    __block NSTimeInterval openerFocus = 0, destinationFocus = 0;
    __block NSUInteger openerFocusCount = 0, destinationCount = 0;
    __block id openedTarget = nil, closureTarget = nil;
    __block BOOL menuClosedPosted = NO, closing = NO;
    overlay.accessibilityProjection.notificationObserver = ^(id target, NSString *name, NSDictionary *info) {
        if ([name isEqual:NSAccessibilityFocusedUIElementChangedNotification]) {
            if ([popupTestTarget(target) isEqual:@"opener"]) {
                openerFocus = NSProcessInfo.processInfo.systemUptime;
                openerFocusCount++;
            }
            if ([popupTestTarget(target) isEqual:@"child"]) {
                destinationFocus = NSProcessInfo.processInfo.systemUptime;
                destinationCount++;
            }
        }
        if ([name isEqual:@"AXMenuOpened"]) openedTarget = target;
        if ([name isEqual:@"AXMenuClosed"]) menuClosedPosted = YES;
        if (closing && [name isEqual:NSAccessibilityLayoutChangedNotification]) closureTarget = target;
    };

    acceptPopupTree(overlay, @[opener]);
    id openerElement = [overlay.accessibilityProjection actionForNode:opener];
    if (alreadyFocused) [overlay focusNode:opener enqueue:NO];
    if (pointer) {
        NSPoint point = NSMakePoint(10, 10);
        [overlay beginPressForNode:opener atPoint:point];
        POPUP_CHECK(openerFocusCount == 1, "pointer_posts_opener_focus");
        if (pointerHold > 0) [NSThread sleepForTimeInterval:pointerHold];
        [overlay completePressAtPoint:point];
    } else {
        NSUInteger before = openerFocusCount;
        POPUP_CHECK([openerElement accessibilityPerformPress], "AXPress_accepted");
        POPUP_CHECK(openerFocusCount == before, "AXPress_suppresses_opener_focus");
    }
    POPUP_CHECK(((CJGuiInternalQueuedInteraction *)session.pendingInteractions.lastObject).kind ==
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE, "physical_activate_enqueued");
    acceptPopupTree(overlay, @[opened, popup, child]);
    [overlay focusNode:child enqueue:NO];
    // Native focus/AX state is queryable immediately. Only the notification
    // that would interrupt the opener is withheld.
    POPUP_CHECK(overlay.activeNodeId == 103 &&
        [popupTestTarget([overlay.accessibilityProjection focusedElement]) isEqual:@"child"], "child_focus_immediate");
    finishPopupTurn();
    BOOL delayed = expectedDelay > 0;
    POPUP_CHECK((destinationCount == 0) == delayed, "opening_delay_matches_activation");
    if (supersede) {
        acceptPopupTree(overlay, @[opener]);
        [overlay focusNode:opener enqueue:NO];
    }
    if (delayed) {
        NSTimeInterval remaining = MAX(0, openerFocus + expectedDelay - NSProcessInfo.processInfo.systemUptime);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, remaining + 0.2, false);
    }
    POPUP_CHECK(destinationCount == (supersede ? 0 : 1), "latest_destination_delivered_once");
    if (delayed && !supersede) {
        NSTimeInterval elapsed = destinationFocus - openerFocus;
        fprintf(stderr, "opener_focus_to_destination=%.3fs expected=%.3fs hold=%.3fs\n",
            elapsed, expectedDelay, pointerHold);
        POPUP_CHECK(elapsed >= expectedDelay - 0.02 && elapsed <= expectedDelay + 0.2,
            "deadline_starts_at_posted_focus");
    }
    if (supersede) {
        POPUP_CHECK(!openedTarget && !menuClosedPosted, "superseded_menu_is_silent");
    } else if (!dialog) {
        id menuElement = [overlay.accessibilityProjection actionForNode:popup];
        POPUP_CHECK(openedTarget == menuElement, "menu_open_targets_current_wrapper");
        closing = YES;
        // Removing the opener as well exercises the host fallback.
        acceptPopupTree(overlay, pointer ? @[opener] : @[]);
        if (pointer) [overlay focusNode:opener enqueue:NO];
        finishPopupTurn();
        POPUP_CHECK(![menuElement isAccessibilityElement] && !menuClosedPosted &&
            closureTarget == (pointer ? openerElement : overlay), "menu_close_targets_live_attachment");
    }
    fprintf(stderr, "PASS popup_delivery source=%s popup=%s prior_focus=%d superseded=%d interval=%s\n",
        pointer ? "pointer" : "AXPress", dialog ? "dialog" : "menu", alreadyFocused, supersede,
        intervalMs ?: "default");
    return 0;
}

static int testSpeechIntervalConfiguration(void) {
    unsetenv("CJGUI_AX_POPUP_SPEECH_INTERVAL_MS");
    POPUP_CHECK(CjguiAXDirectPopupSpeechInterval() == 1.0, "interval_default");
    setenv("CJGUI_AX_POPUP_SPEECH_INTERVAL_MS", "999999999999999999999999", 1);
    POPUP_CHECK(CjguiAXDirectPopupSpeechInterval() == 3.0, "interval_clamps_without_overflow");
    setenv("CJGUI_AX_POPUP_SPEECH_INTERVAL_MS", "250ms", 1);
    POPUP_CHECK(CjguiAXDirectPopupSpeechInterval() == 1.0, "interval_invalid_uses_default");
    setenv("CJGUI_AX_POPUP_SPEECH_INTERVAL_MS", "-5", 1);
    POPUP_CHECK(CjguiAXDirectPopupSpeechInterval() == 1.0, "interval_negative_uses_default");
    fprintf(stderr, "PASS popup_interval_configuration default clamp invalid negative\n");
    return 0;
}

int main(void) {
    @autoreleasepool {
        int failures = testSpeechIntervalConfiguration();
        failures += testDirectPopupDelivery(YES, NO, NO, NO, NULL, 1.0, 0.65);
        failures += testDirectPopupDelivery(YES, YES, NO, NO, "250", 0.25, 0.1);
        failures += testDirectPopupDelivery(YES, NO, NO, NO, "0", 0, 0);
        failures += testDirectPopupDelivery(YES, NO, YES, NO, "150", 0.15, 0);
        failures += testDirectPopupDelivery(NO, NO, NO, NO, NULL, 0, 0);
        failures += testDirectPopupDelivery(NO, YES, NO, NO, NULL, 0, 0);
        failures += testDirectPopupDelivery(NO, NO, NO, YES, NULL, 0, 0);
        failures += testDirectPopupDelivery(YES, NO, NO, NO, "100", 0, 0.25);
        fprintf(stderr, "S10A popup scenarios passed=%d failed=%d\n", 9 - failures, failures);
        return failures != 0;
    }
}
