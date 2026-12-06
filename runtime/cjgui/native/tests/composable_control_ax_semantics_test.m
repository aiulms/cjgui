// Exercises the production AX projection with accepted control facts. The
// title's paint kind must not decide its public role, and the accepted tab
// group must remain discoverable when it is not itself pointer interactive.
#define CJGUI_INTERNAL_TESTING 1
#import "../cjgui_internal_renderer.m"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

// NSAccessibilityElement implements the optional disclosure getters for every
// instance, so respondsToSelector cannot prove the capability is absent.
// AppKit projects an optional AX attribute from the class that overrides the
// getter; compare implementations to keep the historical shared-class leak red.
static BOOL CjguiExposesRowDisclosure(Class cls) {
    Class appKitBase = [cls isSubclassOfClass:NSScrollView.class] ? NSScrollView.class : NSAccessibilityElement.class;
    Method base = class_getInstanceMethod(appKitBase, @selector(isAccessibilityDisclosed));
    Method disclosed = class_getInstanceMethod(cls, @selector(isAccessibilityDisclosed));
    Method baseLevel = class_getInstanceMethod(appKitBase, @selector(accessibilityDisclosureLevel));
    Method level = class_getInstanceMethod(cls, @selector(accessibilityDisclosureLevel));
    return (disclosed && (!base || method_getImplementation(disclosed) != method_getImplementation(base))) ||
           (level && (!baseLevel || method_getImplementation(level) != method_getImplementation(baseLevel)));
}

static CJGuiInternalComposableSceneNode *control(uint32_t kind, uint64_t nodeId,
                                                  NSString *semanticId, NSString *label,
                                                  uint32_t selected) {
    CJGuiInternalComposableSceneNode *node = [CJGuiInternalComposableSceneNode new];
    CjguiInternalRendererComposableNode value = {0};
    value.nodeKind = kind;
    value.nodeId = nodeId;
    value.projectionVersion = 1;
    value.resourceId = -1;
    value.x = 0; value.y = 0; value.width = 120; value.height = 30;
    value.clipX = 0; value.clipY = 0; value.clipWidth = 120; value.clipHeight = 30;
    value.tabSelected = selected;
    value.effectGroupSubtreeCount = 1;
    value.isInteractive = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ? 1 : 0;
    node.node = value;
    node.semanticId = semanticId;
    node.semanticBindingKey = semanticId;
    node.label = label;
    node.value = @"";
    return node;
}

// Supply just the accepted focus fact without creating a window or responder chain.
@interface CjguiPopupTestOverlay : CJGuiInternalComposableSceneOverlay
@end
@implementation CjguiPopupTestOverlay
- (BOOL)accessibilityNodeIsFocused:(id<CjguiMacAccessibilityNode>)node {
    return node.node.nodeId == self.activeNodeId;
}
@end

static CJGuiInternalComposableSceneNode *popupNode(uint32_t kind, uint64_t nodeId,
    NSString *key, NSString *parent, NSString *label, uint32_t role, uint32_t state, uint64_t scope) {
    CJGuiInternalComposableSceneNode *node = control(kind, nodeId, key, @"", 0);
    CjguiInternalRendererComposableNode raw = node.node;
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

static BOOL popupTrace(NSMutableArray<NSString *> *log, NSString *stage, NSArray<NSString *> *expected) {
    finishPopupTurn();
    BOOL passed = [log isEqualToArray:expected];
    fprintf(stderr, "%s popup_%s [%s]\n", passed ? "PASS" : "RED",
        stage.UTF8String, [log componentsJoinedByString:@" -> "].UTF8String);
    if (!passed) fprintf(stderr, "  expected [%s]\n", [expected componentsJoinedByString:@" -> "].UTF8String);
    [log removeAllObjects];
    return passed;
}

static NSEvent *popupKey(unsigned short keyCode, NSString *characters, NSEventModifierFlags flags) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
        timestamp:0 windowNumber:0 context:nil characters:characters
        charactersIgnoringModifiers:characters isARepeat:NO keyCode:keyCode];
}

#define POPUP_CHECK(condition, message) do { \
    if (!(condition)) { fprintf(stderr, "RED popup_%s\n", message); return 1; } \
} while (0)

static int popupTransitionRegression(void) {
    unsetenv("CJGUI_AX_POPUP_ANNOUNCEMENT");
    CJGuiInternalSession *session = [CJGuiInternalSession new];
    CJGuiInternalComposableSceneOverlay *overlay = [[CjguiPopupTestOverlay alloc]
        initWithFrame:NSMakeRect(0, 0, 340, 180) session:session];
    session.composableSceneOverlay = overlay;
    session.composableSceneVersion = 1;

    NSMutableArray<NSString *> *log = [NSMutableArray array];
    overlay.accessibilityProjection.notificationObserver =
        ^(id target, NSAccessibilityNotificationName name, NSDictionary *info) {
            NSCAssert(NSThread.isMainThread, @"AX notification left the main thread");
            if ([name isEqualToString:NSAccessibilityLayoutChangedNotification]) {
                NSMutableArray *elements = [NSMutableArray array];
                for (id element in info[NSAccessibilityUIElementsKey]) [elements addObject:popupTestTarget(element)];
                [log addObject:[@"layout:" stringByAppendingString:elements.count ?
                    [elements componentsJoinedByString:@","] : popupTestTarget(target)]];
            } else if ([name isEqualToString:CjguiAXMenuOpened] || [name isEqualToString:@"AXMenuClosed"]) {
                [log addObject:[name isEqualToString:@"AXMenuClosed"] ?
                    name : [NSString stringWithFormat:@"%@:%@", name, popupTestTarget(target)]];
            } else if ([name isEqualToString:CjguiAXExpandedChanged]) {
                [log addObject:[NSString stringWithFormat:@"expanded:%@:%d", popupTestTarget(target),
                    (int)[target isAccessibilityExpanded]]];
            } else if ([name isEqualToString:NSAccessibilityFocusedUIElementChangedNotification]) {
                [log addObject:[@"focus:" stringByAppendingString:popupTestTarget(target)]];
            } else if ([name isEqualToString:NSAccessibilityAnnouncementRequestedNotification]) {
                [log addObject:[NSString stringWithFormat:@"announcement:%@:%@", info[NSAccessibilityAnnouncementKey],
                    info[NSAccessibilityPriorityKey]]];
            }
        };

    const uint32_t button = CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON;
    const uint32_t container = CJGUI_INTERNAL_RENDERER_COMPOSABLE_LAYER_BACKDROP;
    const uint32_t field = CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT;
    const uint32_t expandable = CjguiAXExpandable, expanded = expandable | CjguiAXExpanded;
    const uint32_t menuButton = CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON;
    const uint32_t popupButton = CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON;
    const uint32_t menu = CJGUI_COMPOSABLE_UI_SEMANTIC_MENU;
    const uint32_t item = CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM;
    const uint32_t dialog = CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG;

    CJGuiInternalComposableSceneNode *editor = popupNode(field, 101, @"editor", nil, @"原编辑框", 0, 0, 0);
    editor.value = @"123456原稿";
    CJGuiInternalComposableSceneNode *more = popupNode(button, 102, @"more", nil, @"更多", menuButton, expandable, 0);
    CJGuiInternalComposableSceneNode *moreOpen = popupNode(button, 102, @"more", nil, @"更多", menuButton, expanded, 0);
    CJGuiInternalComposableSceneNode *actions = popupNode(container, 103, @"actions", @"more", @"更多操作", menu, 0, 1);
    CJGuiInternalComposableSceneNode *search = popupNode(button, 104, @"search", @"actions", @"查找规则", item, 0, 1);
    CJGuiInternalComposableSceneNode *selector = popupNode(button, 105, @"selector", @"actions", @"排序", popupButton, expandable, 1);
    CJGuiInternalComposableSceneNode *selectorOpen = popupNode(button, 105, @"selector", @"actions", @"排序", popupButton, expanded, 1);
    CJGuiInternalComposableSceneNode *options = popupNode(container, 106, @"options", @"selector", @"排序方式", menu, 0, 2);
    CJGuiInternalComposableSceneNode *option = popupNode(button, 107, @"option", @"options", @"按名称", item, 1, 2);
    CJGuiInternalComposableSceneNode *searchPanel = popupNode(container, 108, @"dialog", @"editor", @"查找规则", dialog, expanded, 3);
    CJGuiInternalComposableSceneNode *query = popupNode(field, 109, @"query", @"dialog", @"查询", 0, 0, 3);
    NSArray *base = @[editor, more];
    NSArray *primary = @[editor, moreOpen, actions, search, selector];
    NSArray *nested = @[editor, moreOpen, actions, search, selectorOpen, options, option];
    NSArray *searchTree = @[editor, more, searchPanel, query];
    CJGuiInternalComposableSceneNode *ordinaryOpener =
        popupNode(button, 110, @"find", nil, @"查找规则", 6, 0, 0);
    CJGuiInternalComposableSceneNode *ownedPanel =
        popupNode(container, 108, @"dialog", @"find", @"查找规则", dialog, expanded, 3);
    NSArray *ownedSearchTree = @[editor, more, ownedPanel, ordinaryOpener, query];

    acceptPopupTree(overlay, base);
    [overlay focusNode:editor enqueue:NO selection:NSMakeRange(6, 0) revealSelection:NO];
    [log removeAllObjects];
    id<NSAccessibility> opener = (id)[overlay.accessibilityProjection actionForNode:more];
    POPUP_CHECK([opener.accessibilityRole isEqualToString:NSAccessibilityMenuButtonRole] &&
        !opener.accessibilityExpanded && [opener.accessibilityLabel isEqual:@"更多"], "role_8_collapsed");

    POPUP_CHECK([opener accessibilityPerformPress] &&
        ((CJGuiInternalQueuedInteraction *)session.pendingInteractions.lastObject).kind ==
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE && log.count == 0, "AXPress_focus_prelude");
    acceptPopupTree(overlay, primary);
    [overlay focusNode:selector enqueue:NO];
    [overlay focusNode:search enqueue:NO];
    [overlay postAccessibilityFocusChangedForNode:search];
    POPUP_CHECK(log.count == 0, "pending_before_main_delivery");
    POPUP_CHECK(popupTrace(log, @"menu_open", @[@"expanded:more:1", @"AXMenuOpened:actions", @"focus:search"]), "menu_open_order");
    id<NSAccessibility> actionsAX = (id)[overlay.accessibilityProjection actionForNode:actions];
    id<NSAccessibility> searchAX = (id)[overlay.accessibilityProjection actionForNode:search];
    id<NSAccessibility> selectorAX = (id)[overlay.accessibilityProjection actionForNode:selector];
    POPUP_CHECK(opener.accessibilityExpanded && actionsAX.accessibilityParent == opener &&
        [opener.accessibilityChildren isEqualToArray:@[actionsAX]] &&
        [actionsAX.accessibilityRole isEqualToString:NSAccessibilityMenuRole] &&
        [actionsAX.accessibilityLabel isEqual:@"更多操作"] &&
        [searchAX.accessibilityRole isEqualToString:NSAccessibilityMenuItemRole] &&
        searchAX.accessibilityParent == actionsAX && [searchAX.accessibilityLabel isEqual:@"查找规则"] &&
        [selectorAX.accessibilityRole isEqualToString:NSAccessibilityPopUpButtonRole] &&
        !selectorAX.accessibilityExpanded, "roles_8_to_11_and_owner_tree");

    acceptPopupTree(overlay, nested);
    [overlay focusNode:selectorOpen enqueue:NO]; // Outside the new submenu.
    POPUP_CHECK(popupTrace(log, @"nested_open", @[@"expanded:selector:1", @"AXMenuOpened:options"]),
        "nested_open_structural_before_late_focus");
    [overlay focusNode:option enqueue:NO];
    POPUP_CHECK(popupTrace(log, @"nested_late_focus", @[@"focus:option"]), "nested_late_focus_once");
    id<NSAccessibility> optionAX = (id)[overlay.accessibilityProjection actionForNode:option];
    id<NSAccessibility> optionsAX = (id)[overlay.accessibilityProjection actionForNode:options];
    POPUP_CHECK(selectorAX.accessibilityExpanded && optionsAX.accessibilityParent == selectorAX &&
        optionAX.accessibilitySelected && optionAX.accessibilityParent == optionsAX, "nested_roles_and_selected_state");
    [overlay keyDown:popupKey(53, @"\x1b", 0)];
    POPUP_CHECK(((CJGuiInternalQueuedInteraction *)session.pendingInteractions.lastObject).kind ==
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER, "nested_escape_routes_dismiss");
    acceptPopupTree(overlay, primary);
    [overlay focusNode:selector enqueue:NO];
    POPUP_CHECK(popupTrace(log, @"nested_escape", @[@"layout:selector", @"expanded:selector:0", @"focus:selector"]),
        "nested_focus_bookmark");
    POPUP_CHECK(!selectorAX.accessibilityExpanded && optionAX.accessibilityParent == nil, "nested_provider_retired");

    acceptPopupTree(overlay, nested);
    [overlay focusNode:option enqueue:NO];
    acceptPopupTree(overlay, primary);
    [overlay focusNode:selector enqueue:NO];
    POPUP_CHECK(popupTrace(log, @"superseded_nested", @[]), "superseded_notifications");
    acceptPopupTree(overlay, base);
    [overlay focusNode:more enqueue:NO];
    POPUP_CHECK(popupTrace(log, @"menu_close", @[@"layout:more", @"expanded:more:0", @"focus:more"]), "menu_close_order");
    POPUP_CHECK(!opener.accessibilityExpanded && opener.accessibilityChildren.count == 0 &&
        actionsAX.accessibilityParent == nil, "closed_popup_unlinked");

    acceptPopupTree(overlay, primary);
    [overlay focusNode:search enqueue:NO];
    acceptPopupTree(overlay, base);
    [overlay focusNode:more enqueue:NO];
    acceptPopupTree(overlay, primary);
    [overlay focusNode:search enqueue:NO];
    POPUP_CHECK(popupTrace(log, @"rapid_reopen", @[@"expanded:more:1", @"AXMenuOpened:actions", @"focus:search"]), "rapid_reopen_order");

    // The search action switches from the menu into a named dialog. Across
    // both accepted scenes only the surviving modal destination may speak.
    acceptPopupTree(overlay, base);
    [overlay focusNode:editor enqueue:NO selection:NSMakeRange(6, 0) revealSelection:NO];
    acceptPopupTree(overlay, ownedSearchTree);
    [overlay focusNode:query enqueue:NO];
    POPUP_CHECK(popupTrace(log, @"switch_to_dialog", @[@"layout:more", @"expanded:more:0", @"layout:dialog", @"focus:query"]),
        "menu_to_dialog_order");
    id<NSAccessibility> panelAX = (id)[overlay.accessibilityProjection actionForNode:ownedPanel];
    id<NSAccessibility> findAX = (id)[overlay.accessibilityProjection actionForNode:ordinaryOpener];
    id<NSAccessibility> queryAX = (id)[overlay.accessibilityProjection actionForNode:query];
    POPUP_CHECK([panelAX.accessibilityRole isEqualToString:NSAccessibilityGroupRole] &&
        [panelAX.accessibilitySubrole isEqualToString:NSAccessibilityDialogSubrole] &&
        [panelAX.accessibilityLabel isEqual:@"查找规则"] && panelAX.accessibilityRoleDescription.length &&
        queryAX.accessibilityParent == panelAX && [queryAX isAccessibilityFocused] &&
        panelAX.accessibilityParent == findAX && [findAX.accessibilityRole isEqual:NSAccessibilityButtonRole],
        "role_12_dialog_and_real_query_focus");

    acceptPopupTree(overlay, base);
    [overlay focusNode:editor enqueue:NO selection:NSMakeRange(6, 0) revealSelection:NO];
    POPUP_CHECK(popupTrace(log, @"dialog_escape_return", @[@"layout:scene", @"focus:editor"]), "editor_focus_bookmark");
    POPUP_CHECK(NSEqualRanges(overlay.inputProxy.selectedRange, NSMakeRange(6, 0)), "editor_utf16_bookmark");

    CJGuiInternalComposableCommandMenuItem *command = [CJGuiInternalComposableCommandMenuItem new];
    command.commandId = @"find-rule";
    command.shortcut = @"shortcut:command+k";
    command.enabled = YES;
    session.composableCommandMenuItems = [NSMutableArray arrayWithObject:command];
    [session.pendingInteractions removeAllObjects];
    NSTextInputContext *context = overlay.inputHost.inputContext;
    [overlay.inputHost keyDown:popupKey(40, @"k", NSEventModifierFlagCommand)];
    CJGuiInternalQueuedInteraction *shortcut = session.pendingInteractions.lastObject;
    POPUP_CHECK([shortcut.formText isEqualToString:command.shortcut], "cmd_k_ordinary_shortcut");
    acceptPopupTree(overlay, searchTree);
    [overlay focusNode:query enqueue:NO];
    id<NSAccessibility> keyboardPanel = (id)[overlay.accessibilityProjection actionForNode:searchPanel];
    id<NSAccessibility> editorAX = (id)[overlay.accessibilityProjection actionForNode:editor];
    POPUP_CHECK(keyboardPanel.accessibilityParent == editorAX, "cmd_k_dialog_uses_live_declared_owner");
    [session.pendingInteractions removeAllObjects];
    [(id<NSTextInputClient>)overlay.inputHost insertText:@"a" replacementRange:NSMakeRange(NSNotFound, 0)];
    POPUP_CHECK([overlay.inputProxy.string isEqual:@"a"] && log.count == 0, "first_text_callback_before_AX_delivery");
    [(id<NSTextInputClient>)overlay.inputHost setMarkedText:@"zhong" selectedRange:NSMakeRange(5, 0)
        replacementRange:NSMakeRange(NSNotFound, 0)];
    POPUP_CHECK(overlay.inputHost.inputContext == context && overlay.inputProxy.hasMarkedText &&
        NSEqualRanges(overlay.inputProxy.markedRange, NSMakeRange(1, 5)), "preedit_before_AX_delivery");
    setenv("CJGUI_AX_POPUP_ANNOUNCEMENT", "1", 1);
    POPUP_CHECK(popupTrace(log, @"cmd_k_ime", @[@"layout:dialog", @"focus:query", @"announcement:查找规则:50"]),
        "ordinary_priority_popup_fallback");
    unsetenv("CJGUI_AX_POPUP_ANNOUNCEMENT");
    POPUP_CHECK(overlay.activeNodeId == query.node.nodeId && overlay.inputHost.inputContext == context &&
        overlay.inputProxy.hasMarkedText, "notification_does_not_resign_input_context");
    [(id<NSTextInputClient>)overlay.inputHost insertText:@"中" replacementRange:NSMakeRange(NSNotFound, 0)];
    POPUP_CHECK(!overlay.inputProxy.hasMarkedText && [overlay.inputProxy.string isEqual:@"a中"], "ime_commit_once");
    [overlay.inputHost keyDown:popupKey(53, @"\x1b", 0)];
    POPUP_CHECK(((CJGuiInternalQueuedInteraction *)session.pendingInteractions.lastObject).kind ==
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER, "query_escape_routes_dismiss");
    acceptPopupTree(overlay, base);
    [overlay focusNode:editor enqueue:NO selection:NSMakeRange(6, 0) revealSelection:NO];
    POPUP_CHECK(popupTrace(log, @"cmd_k_escape_bookmark", @[@"layout:editor", @"focus:editor"]) &&
        overlay.inputHost.inputContext == context && overlay.activeNodeId == editor.node.nodeId &&
        NSEqualRanges(overlay.inputProxy.selectedRange, NSMakeRange(6, 0)) &&
        [overlay.inputProxy.string isEqual:editor.value], "escape_editor_same_context_and_caret");
    POPUP_CHECK(overlay.window == nil, "windowless");
    fprintf(stderr, "PASS popup_windowless keyboard_text_callbacks_context_retained\n");
    return 0;
}

#undef POPUP_CHECK

int main(void) {
    @autoreleasepool {
        CJGuiInternalComposableSceneOverlay *overlay =
            [[CJGuiInternalComposableSceneOverlay alloc] initWithFrame:NSMakeRect(0, 0, 120, 60)];
        CJGuiInternalSession *session = [CJGuiInternalSession new];
        overlay.session = session;
        CJGuiInternalComposableSceneNode *tabs = control(16, 1, @"main-tabs", @"Views", 0);
        CJGuiInternalComposableSceneNode *title = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE,
                                                            2, @"main-tabs-tab-a", @"Overview", 1);
        overlay.nodes = @[tabs, title];
        if (!CjguiComposableNodeIsAccessibilityElement(tabs)) {
            fprintf(stderr, "RED tab group absent from accepted AX elements\n");
            return 1;
        }
        CJGuiInternalComposableAccessibilityAction *tabAction =
            [[CJGuiInternalComposableAccessibilityAction alloc] initWithOverlay:overlay node:title];
        if (![[tabAction accessibilityRole] isEqualToString:NSAccessibilityRadioButtonRole]) {
            fprintf(stderr, "RED tab title role=%s expected=radio button\n",
                    [tabAction accessibilityRole].UTF8String);
            return 2;
        }
        if (![tabAction isAccessibilitySelected]) {
            fprintf(stderr, "RED accepted selected tab is not AX selected\n");
            return 3;
        }
        CjguiInternalRendererComposableNode tabsValue = tabs.node;
        tabsValue.effectGroupSubtreeCount = 2;
        tabs.node = tabsValue;
        overlay.nodes = @[tabs, title];
        [overlay reconcileAccessibilityActions];
        if (overlay.accessibilityRoots.count != 1 || overlay.accessibilityRoots.firstObject != overlay.accessibilityActions.firstObject ||
            [overlay.accessibilityRoots.firstObject accessibilityChildren].count != 1) {
            // The parent and child assertions below use object identity; the
            // extra count check first makes a flat list an explicit RED.
            fprintf(stderr, "RED accepted tab hierarchy is flat\n");
            return 4;
        }
        if ([overlay.accessibilityActions.lastObject accessibilityParent] != overlay.accessibilityRoots.firstObject) {
            fprintf(stderr, "RED title parent is not accepted tab group\n");
            return 5;
        }

        CJGuiInternalComposableSceneNode *a = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON, 20, @"a", @"A", 0);
        CJGuiInternalComposableSceneNode *b = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON, 21, @"b", @"B", 0);
        CjguiInternalRendererComposableNode av = a.node; av.isInteractive = 1; a.node = av;
        CjguiInternalRendererComposableNode bv = b.node; bv.isInteractive = 1; b.node = bv;
        overlay.nodes = @[a, b]; [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *oldA = overlay.accessibilityActions.firstObject;
        overlay.nodes = @[b, a]; [overlay reconcileAccessibilityActions];
        if (overlay.accessibilityActions.lastObject != oldA || [oldA currentNode] != a) {
            fprintf(stderr, "RED reorder replaced stable AX identity\n"); return 6;
        }
        CJGuiInternalComposableSceneNode *reboundA = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON, 20, @"a", @"A", 0);
        av = reboundA.node; av.isInteractive = 1; reboundA.node = av;
        reboundA.semanticBindingKey = @"a/new-operation-owner";
        overlay.nodes = @[b, reboundA]; [overlay reconcileAccessibilityActions];
        if ([oldA currentNode] || overlay.accessibilityActions.lastObject == oldA || [oldA accessibilityPerformPress]) {
            fprintf(stderr, "RED retired AX action retargeted rebound owner\n"); return 7;
        }

        // A same-owner command can become checkable without changing its
        // node identity. Assistive clients must be told that its role changed.
        CJGuiInternalComposableSceneNode *command = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON, 22, @"command", @"Command", 0);
        CjguiInternalRendererComposableNode commandValue = command.node;
        commandValue.isInteractive = 1; commandValue.semanticRole = 6; command.node = commandValue;
        overlay.nodes = @[command]; [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *commandAX = overlay.accessibilityActions.firstObject;
        uint64_t roleNotices = session.testComposableAccessibilityNotificationCount;
        CJGuiInternalComposableSceneNode *checkable = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON, 22, @"command", @"Command", 0);
        commandValue = checkable.node; commandValue.isInteractive = 1; commandValue.semanticRole = 7; checkable.node = commandValue;
        overlay.nodes = @[checkable]; [overlay reconcileAccessibilityActions];
        if (overlay.accessibilityActions.firstObject != commandAX ||
            ![[commandAX accessibilityRole] isEqualToString:NSAccessibilityCheckBoxRole] ||
            session.testComposableAccessibilityNotificationCount != roleNotices + 1) {
            fprintf(stderr, "RED same identity role change did not notify AX clients\n"); return 40;
        }

        CJGuiInternalComposableSceneNode *outline = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA, 30, @"tree", @"Tree", 0);
        CjguiInternalRendererComposableNode ov = outline.node; ov.semanticRole = 4; ov.effectGroupSubtreeCount = 3; outline.node = ov;
        CJGuiInternalComposableSceneNode *row = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON, 31, @"row-1", @"Parent", 0);
        CjguiInternalRendererComposableNode rv = row.node; rv.semanticRole = 5; rv.semanticState = 2u | 4u; rv.isInteractive = 1; row.node = rv;
        row.semanticRowKey = @"parent";
        CJGuiInternalComposableSceneNode *child = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON, 32, @"row-2", @"Child", 0);
        CjguiInternalRendererComposableNode cv = child.node; cv.semanticRole = 5; cv.semanticState = 1u | 8u; cv.semanticLevel = 1; child.node = cv;
        child.semanticRowKey = @"child"; child.semanticParentRowKey = @"parent";
        overlay.nodes = @[outline, row, child]; [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *outlineAX = overlay.accessibilityRoots.firstObject;
        CJGuiInternalComposableAccessibilityAction *rowAX = overlay.accessibilityActions[1];
        CJGuiInternalComposableAccessibilityAction *childAX = overlay.accessibilityActions[2];
        if (![outlineAX.accessibilityRole isEqualToString:NSAccessibilityOutlineRole] ||
            CjguiExposesRowDisclosure(object_getClass(outlineAX)) ||
            ![rowAX isMemberOfClass:[CJGuiInternalComposableAccessibilityRowAction class]] ||
            ![rowAX.accessibilityRole isEqualToString:NSAccessibilityRowRole] ||
            ![[rowAX accessibilityChildren] containsObject:childAX] ||
            [rowAX accessibilityParent] != outlineAX || [childAX accessibilityParent] != rowAX ||
            ![rowAX isAccessibilityExpanded] || ![childAX isAccessibilitySelected] ||
            [childAX accessibilityDisclosureLevel] != 1 || [childAX isAccessibilityEnabled]) {
            fprintf(stderr, "RED outline hierarchy/state or disabled row incorrect\n"); return 8;
        }
        uint64_t settledNotifications = session.testComposableAccessibilityNotificationCount;
        [overlay reconcileAccessibilityActions];
        if (session.testComposableAccessibilityNotificationCount != settledNotifications) {
            fprintf(stderr, "RED equal accepted semantics repeated AX notifications before=%llu after=%llu actions=%lu\n",
                    (unsigned long long)settledNotifications,
                    (unsigned long long)session.testComposableAccessibilityNotificationCount,
                    (unsigned long)overlay.accessibilityActions.count); return 9;
        }
        CJGuiInternalComposableSceneNode *movedChild = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON,
                                                                 32, @"row-2", @"Child", 0);
        cv = movedChild.node; cv.semanticRole = 5; cv.semanticState = 1u | 8u;
        cv.semanticLevel = 1; cv.x = 8; movedChild.node = cv;
        movedChild.semanticRowKey = @"child";
        movedChild.semanticParentRowKey = @"parent";
        overlay.nodes = @[outline, row, movedChild];
        [overlay reconcileAccessibilityActions];
        if (session.testComposableAccessibilityNotificationCount != settledNotifications + 1) {
            fprintf(stderr, "RED accepted geometry change did not issue one AX layout notification\n"); return 10;
        }

        // A stable node identity may change role. Optional AX getters are class
        // capabilities, so a cache hit with the wrong wrapper class must be
        // retired and replaced instead of reused.
        CJGuiInternalComposableSceneNode *morph = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON,
                                                          70, @"morph", @"Morph", 0);
        CjguiInternalRendererComposableNode morphValue = morph.node;
        morphValue.isInteractive = 1;
        morphValue.semanticRole = 6;
        morphValue.semanticIncarnation = 7;
        morph.node = morphValue;
        overlay.nodes = @[morph];
        [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *morphPlainAX = overlay.accessibilityActions.firstObject;
        if ([morphPlainAX isMemberOfClass:[CJGuiInternalComposableAccessibilityRowAction class]] ||
            CjguiExposesRowDisclosure(object_getClass(morphPlainAX))) {
            fprintf(stderr, "RED non-row wrapper exposed row disclosure capability\n"); return 33;
        }
        uint64_t morphNotices = session.testComposableAccessibilityNotificationCount;
        morphValue = morph.node;
        morphValue.semanticRole = 5;
        morphValue.semanticState = 1u | 4u;
        morphValue.semanticLevel = 2;
        morph.node = morphValue;
        morph.semanticRowKey = @"morph";
        overlay.nodes = @[morph];
        [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *morphRowAX = overlay.accessibilityActions.firstObject;
        if (morphRowAX == morphPlainAX || [morphPlainAX currentNode] ||
            ![morphRowAX isMemberOfClass:[CJGuiInternalComposableAccessibilityRowAction class]] ||
            ![morphRowAX.accessibilityRole isEqualToString:NSAccessibilityRowRole] ||
            ![morphRowAX isAccessibilityExpanded] || [morphRowAX accessibilityDisclosureLevel] != 2 ||
            session.testComposableAccessibilityNotificationCount != morphNotices + 1) {
            fprintf(stderr, "RED non-row to row reused a base wrapper or lost row disclosure\n"); return 34;
        }
        CJGuiInternalComposableSceneNode *morphRowUpdated = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON,
                                                                    70, @"morph", @"Morph renamed", 0);
        CjguiInternalRendererComposableNode morphUpdatedValue = morphRowUpdated.node;
        morphUpdatedValue.isInteractive = 1;
        morphUpdatedValue.semanticRole = 5;
        morphUpdatedValue.semanticState = 1u | 4u;
        morphUpdatedValue.semanticLevel = 2;
        morphUpdatedValue.semanticIncarnation = 7;
        morphRowUpdated.node = morphUpdatedValue;
        morphRowUpdated.semanticRowKey = @"morph";
        uint64_t rowUpdateNotices = session.testComposableAccessibilityNotificationCount;
        overlay.nodes = @[morphRowUpdated];
        [overlay reconcileAccessibilityActions];
        if (overlay.accessibilityActions.firstObject != morphRowAX ||
            ![[morphRowAX accessibilityLabel] isEqualToString:@"Morph renamed"] ||
            session.testComposableAccessibilityNotificationCount != rowUpdateNotices + 1) {
            fprintf(stderr, "RED same-class row update lost AX identity\n"); return 35;
        }
        CJGuiInternalComposableSceneNode *morphPlainAgain = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON,
                                                                    70, @"morph", @"Morph", 0);
        morphValue = morphPlainAgain.node;
        morphValue.isInteractive = 1;
        morphValue.semanticRole = 6;
        morphValue.semanticIncarnation = 7;
        morphPlainAgain.node = morphValue;
        uint64_t plainNotices = session.testComposableAccessibilityNotificationCount;
        overlay.nodes = @[morphPlainAgain];
        [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *morphPlainAgainAX = overlay.accessibilityActions.firstObject;
        if (morphPlainAgainAX == morphRowAX || [morphRowAX currentNode] ||
            ![morphPlainAgainAX isMemberOfClass:[CJGuiInternalComposableAccessibilityAction class]] ||
            CjguiExposesRowDisclosure(object_getClass(morphPlainAgainAX)) ||
            ![morphPlainAgainAX.accessibilityRole isEqualToString:NSAccessibilityButtonRole] ||
            session.testComposableAccessibilityNotificationCount != plainNotices + 1) {
            fprintf(stderr, "RED row to non-row reused a row wrapper or kept disclosure\n"); return 36;
        }
        CJGuiInternalComposableSceneNode *morphReturn = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON,
                                                                70, @"morph", @"Morph", 0);
        morphValue = morphReturn.node;
        morphValue.isInteractive = 1;
        morphValue.semanticRole = 5;
        morphValue.semanticState = 1u;
        morphValue.semanticIncarnation = 7;
        morphReturn.node = morphValue;
        morphReturn.semanticRowKey = @"morph";
        uint64_t returnNotices = session.testComposableAccessibilityNotificationCount;
        overlay.nodes = @[morphReturn];
        [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *morphReturnAX = overlay.accessibilityActions.firstObject;
        if (morphReturnAX == morphPlainAgainAX || [morphPlainAgainAX currentNode] ||
            ![morphReturnAX isMemberOfClass:[CJGuiInternalComposableAccessibilityRowAction class]] ||
            ![morphReturnAX.accessibilityRole isEqualToString:NSAccessibilityRowRole] ||
            [morphReturnAX isAccessibilityExpanded] || [morphReturnAX accessibilityDisclosureLevel] != 0 ||
            session.testComposableAccessibilityNotificationCount != returnNotices + 1 ||
            [morphPlainAgainAX accessibilityPerformPress]) {
            fprintf(stderr, "RED retained non-row AX reference survived return to row\n"); return 37;
        }

        CJGuiInternalComposableSceneNode *slider = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER,
            50, @"preview-limit", @"Preview limit", 0);
        CjguiInternalRendererComposableNode sv = slider.node;
        sv.isInteractive = 1; slider.node = sv; slider.value = @"160";
        overlay.nodes = @[slider]; [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *sliderAX = overlay.accessibilityActions.firstObject;
        if (![sliderAX.accessibilityRole isEqualToString:NSAccessibilitySliderRole] ||
            ![[sliderAX accessibilityValue] isKindOfClass:NSNumber.class] ||
            [[sliderAX accessibilityValue] longLongValue] != 160) {
            fprintf(stderr, "RED slider must expose AXSlider and an exact numeric accepted value\n"); return 11;
        }
        if (![sliderAX.accessibilityActionNames containsObject:NSAccessibilityIncrementAction] ||
            ![sliderAX.accessibilityActionNames containsObject:NSAccessibilityDecrementAction]) {
            fprintf(stderr, "RED slider increment/decrement actions absent\n"); return 12;
        }
        sv.pointerControlMinimum = 128; sv.pointerControlMaximum = 512; slider.node = sv;
        if ([[sliderAX accessibilityMinValue] longLongValue] != 128 ||
            [[sliderAX accessibilityMaxValue] longLongValue] != 512 ||
            [sliderAX accessibilityNumberOfCharacters] != 0) {
            fprintf(stderr, "RED slider range must read accepted signed facts without text selectors\n"); return 13;
        }
        session.composableNodes = [NSMutableArray arrayWithArray:@[slider]];
        session.composableSceneVersion = 1;
        [session.pendingInteractions removeAllObjects];
        if (![sliderAX accessibilityPerformIncrement] ||
            session.pendingInteractions.lastObject.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
            ![session.pendingInteractions.lastObject.formText isEqualToString:@"right"] ||
            session.pendingInteractions.lastObject.nodeId != 50 ||
            session.pendingInteractions.lastObject.projectionVersion != 1 ||
            session.pendingInteractions.lastObject.modifierFlags != 0 ||
            ![slider.value isEqualToString:@"160"]) {
            fprintf(stderr, "RED AX increment must queue existing NAVIGATE without mutating value\n"); return 14;
        }
        [sliderAX accessibilityPerformAction:NSAccessibilityDecrementAction];
        if (![session.pendingInteractions.lastObject.formText isEqualToString:@"left"] ||
            ![slider.value isEqualToString:@"160"]) {
            fprintf(stderr, "RED legacy AX decrement must share NAVIGATE and leave owner authoritative\n"); return 15;
        }
        NSUInteger queued = session.pendingInteractions.count;
        sv.isInteractive = 0; slider.node = sv;
        if (!CjguiComposableNodeIsAccessibilityElement(slider) || [sliderAX isAccessibilityEnabled] ||
            sliderAX.accessibilityActionNames.count || [sliderAX accessibilityPerformIncrement] ||
            session.pendingInteractions.count != queued) {
            fprintf(stderr, "RED disabled slider must remain readable and reject actions\n"); return 16;
        }
        sv.isInteractive = 1; sv.isReadOnly = 1; slider.node = sv;
        if ([sliderAX accessibilityPerformDecrement] || session.pendingInteractions.count != queued) {
            fprintf(stderr, "RED read-only slider accepted AX write\n"); return 17;
        }
        sv.isReadOnly = 0; sv.inputScope = 2; slider.node = sv;
        CJGuiInternalComposableSceneNode *modal = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON,
            51, @"modal", @"Modal", 0);
        CjguiInternalRendererComposableNode mv = modal.node; mv.inputScope = 3; mv.isInteractive = 1;
        modal.node = mv; modal.index = 1;
        overlay.nodes = @[slider, modal]; session.composableNodes = [NSMutableArray arrayWithArray:overlay.nodes];
        overlay.activeNodeId = 51; overlay.activeNodeResourceId = -1;
        overlay.activeNodeKind = mv.nodeKind; overlay.activeProjectionVersion = 1; overlay.activeNodeIndex = 1;
        if ([sliderAX accessibilityPerformIncrement] || session.pendingInteractions.count != queued) {
            fprintf(stderr, "RED slider AX action escaped active input scope\n"); return 18;
        }
        CJGuiInternalComposableSceneNode *reboundSlider = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER,
            50, @"preview-limit", @"Preview limit", 0);
        reboundSlider.node = sv; reboundSlider.semanticBindingKey = @"preview-limit/new-owner";
        reboundSlider.value = @"160";
        overlay.nodes = @[reboundSlider]; [overlay reconcileAccessibilityActions];
        if ([sliderAX currentNode] || [sliderAX accessibilityPerformDecrement] ||
            [sliderAX accessibilityValue] || [sliderAX accessibilityMinValue] ||
            session.pendingInteractions.count != queued) {
            fprintf(stderr, "RED retired slider action retargeted a new owner\n"); return 19;
        }
        CJGuiInternalComposableAccessibilityAction *liveSlider = overlay.accessibilityActions.firstObject;
        CJGuiInternalComposableSceneNode *rangedSlider = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER,
            50, @"preview-limit", @"Preview limit", 0);
        rangedSlider.semanticBindingKey = reboundSlider.semanticBindingKey;
        sv.pointerControlMinimum = INT64_MIN; sv.pointerControlMaximum = INT64_MAX;
        rangedSlider.node = sv; rangedSlider.value = @"-9223372036854775808";
        uint64_t notices = session.testComposableAccessibilityNotificationCount;
        overlay.nodes = @[rangedSlider]; [overlay reconcileAccessibilityActions];
        if (overlay.accessibilityActions.firstObject != liveSlider ||
            [[liveSlider accessibilityMinValue] longLongValue] != INT64_MIN ||
            [[liveSlider accessibilityMaxValue] longLongValue] != INT64_MAX ||
            [[liveSlider accessibilityValue] longLongValue] != INT64_MIN ||
            session.testComposableAccessibilityNotificationCount != notices + 1) {
            fprintf(stderr, "RED accepted slider range/value update lost identity, precision or notification\n"); return 20;
        }
        fprintf(stderr, "PASS slider role numeric_range NAVIGATE disabled readonly scope retired_identity range_update\n");
        CJGuiInternalComposableSceneNode *field = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT,
            60, @"name", @"Name", 0);
        field.value = @"";
        // The common owner publishes help separately from the editable value.
        // KVC keeps this counterexample compilable before the new fact exists.
        if (![field respondsToSelector:NSSelectorFromString(@"setSemanticHelp:")]) {
            fprintf(stderr, "RED common field help has no native transport\n"); return 21;
        }
        [field setValue:@"Name is required (required)" forKey:@"semanticHelp"];
        overlay.activeNodeId = 0; overlay.nodes = @[field]; [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *fieldAX = overlay.accessibilityActions.firstObject;
        if (![[fieldAX accessibilityHelp] isEqualToString:@"Name is required (required)"] ||
            ![[fieldAX accessibilityValue] isEqualToString:@""]) {
            fprintf(stderr, "RED field help absent or overwrote business value\n"); return 22;
        }
        uint64_t helpNotices = session.testComposableAccessibilityNotificationCount;
        [overlay reconcileAccessibilityActions];
        if (session.testComposableAccessibilityNotificationCount != helpNotices) return 23;
        CJGuiInternalComposableSceneNode *helpOnly = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT,
            60, @"name", @"Name", 0);
        [helpOnly setValue:@"Different explanation" forKey:@"semanticHelp"];
        overlay.nodes = @[helpOnly]; [overlay reconcileAccessibilityActions];
        if (session.testComposableAccessibilityNotificationCount != ++helpNotices ||
            ![[fieldAX accessibilityHelp] isEqualToString:@"Different explanation"]) return 26;
        CJGuiInternalComposableSceneNode *repaired = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT,
            60, @"name", @"Name", 0);
        repaired.value = @"fixed";
        overlay.nodes = @[repaired]; [overlay reconcileAccessibilityActions];
        if (overlay.accessibilityActions.firstObject != fieldAX || [fieldAX accessibilityHelp].length ||
            ![[fieldAX accessibilityValue] isEqualToString:@"fixed"] ||
            session.testComposableAccessibilityNotificationCount != helpNotices + 1) return 24;
        overlay.nodes = @[]; [overlay reconcileAccessibilityActions];
        if ([fieldAX accessibilityHelp] || [fieldAX accessibilityValue]) return 25;
        session.rendererSessionToken = 1; session.sessionGeneration = 1;
        gCjguiSessions[0] = session; gCjguiSessionOccupied[0] = YES;
        session.composableNodes = [NSMutableArray arrayWithObject:field];
        session.stagedComposableNodes = [NSMutableArray arrayWithObject:field];
        if (cjgui_internal_renderer_set_composable_node_semantic_help(1, 0, 0, "Staged only") != 0 ||
            session.stagedComposableNodes[0] == field ||
            ![field.semanticHelp isEqualToString:@"Name is required (required)"] ||
            ![session.stagedComposableNodes[0].semanticHelp isEqualToString:@"Staged only"]) return 27;
        if (cjgui_internal_renderer_set_composable_node_semantic_metadata(1, 0, "name", "", "", "Name") != 0 ||
            session.stagedComposableNodes[0].semanticHelp.length) return 28;
        CjguiComposablePreparation *preparation = [CjguiComposablePreparation new];
        preparation.preparationId = 2; preparation.projectionVersion = 1;
        preparation.nodes = [NSMutableArray arrayWithObject:field];
        preparation.filled = [NSMutableIndexSet indexSetWithIndex:0];
        session.composablePreparation = preparation;
        if (cjgui_internal_renderer_set_composable_node_semantic_help(1, 2, 0, "Prepared only") != 0 ||
            preparation.nodes[0] == field || ![preparation.nodes[0].semanticHelp isEqualToString:@"Prepared only"] ||
            ![field.semanticHelp isEqualToString:@"Name is required (required)"]) return 29;
        session.composablePreparation = nil;
        if (cjgui_internal_renderer_set_composable_node_semantic_help(1, 2, 0, "retired") == 0) return 30;
        gCjguiSessions[0] = nil; gCjguiSessionOccupied[0] = NO;
        CjguiInternalRendererComposableNode readonly = field.node;
        readonly.isInteractive = 1; readonly.isReadOnly = 1; field.node = readonly;
        overlay.nodes = @[field]; [overlay reconcileAccessibilityActions];
        fieldAX = overlay.accessibilityActions.firstObject;
        if ([fieldAX isAccessibilitySelectorAllowed:@selector(setAccessibilityValue:)] ||
            [fieldAX isAccessibilitySelectorAllowed:@selector(accessibilityPerformIncrement)] ||
            [fieldAX isAccessibilitySelectorAllowed:@selector(accessibilityPerformPress)] ||
            ![fieldAX isAccessibilitySelectorAllowed:@selector(setAccessibilitySelectedTextRange:)]) {
            fprintf(stderr, "RED AppKit selectors advertise readonly writes or foreign actions\n"); return 31;
        }
        readonly.inputScope = 1; field.node = readonly;
        overlay.activeNodeId = field.node.nodeId; overlay.activeNodeResourceId = field.node.resourceId;
        overlay.activeNodeKind = field.node.nodeKind; overlay.activeProjectionVersion = field.node.projectionVersion;
        overlay.activeNodeIndex = field.index;
        readonly.inputScope = 2;
        CJGuiInternalComposableSceneNode *covered = control(CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT,
            61, @"covered", @"Covered", 0); covered.node = readonly;
        readonly = covered.node; readonly.nodeId = 61; covered.node = readonly;
        overlay.nodes = @[field, covered]; [overlay reconcileAccessibilityActions];
        CJGuiInternalComposableAccessibilityAction *coveredAX = overlay.accessibilityActions.lastObject;
        if ([coveredAX isAccessibilitySelectorAllowed:@selector(setAccessibilityFocused:)] ||
            [coveredAX isAccessibilitySelectorAllowed:@selector(setAccessibilitySelectedTextRange:)]) return 32;
        fprintf(stderr, "PASS field_help separate_value accepted_clear change_only retired_identity\n");
        fprintf(stderr, "PASS help_transport staged_COW prepared_COW discard_clear obsolete_preparation\n");
        fprintf(stderr, "PASS AppKit_selectors readonly_value role_actions scope_focus_selection\n");
        if (popupTransitionRegression()) return 33;
    }
    return 0;
}
