#define CJGUI_INTERNAL_TESTING 1
#import "../cjgui_internal_renderer.m"

// Exercise the renderer's custody and command routing without creating an
// AppKit application or window. The fixture only supplies responder facts and
// stands in for the platform delivery of the retained NSEvent.
@interface Wave14ReopenWindow : NSObject
@property(nonatomic, strong) NSResponder *firstResponder;
@property(nonatomic, readonly) BOOL isKeyWindow;
@property(nonatomic, copy) void (^deliver)(NSEvent *);
@end
@implementation Wave14ReopenWindow
- (BOOL)isKeyWindow { return NSApp.keyWindow == (NSWindow *)self; }
- (void)dispatchRetainedOriginalModalEvent:(NSEvent *)event { self.deliver(event); }
@end

@interface Wave14ReopenApplication : NSObject
@property(nonatomic, strong) NSWindow *keyWindow;
@property(nonatomic, strong) NSEvent *currentEvent;
@end
@implementation Wave14ReopenApplication
- (void)sendEvent:(NSEvent *)event {
    self.currentEvent = event;
    ((Wave14ReopenWindow *)self.keyWindow).deliver(event);
    self.currentEvent = nil;
}
@end

@interface Wave14ReopenEvent : NSObject
@property(nonatomic) NSEventType type;
@property(nonatomic) NSEventModifierFlags modifierFlags;
@property(nonatomic) unsigned short keyCode;
@property(nonatomic) NSInteger windowNumber;
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, copy) NSString *characters;
@property(nonatomic) NSTimeInterval timestamp;
@end
@implementation Wave14ReopenEvent
- (BOOL)isARepeat { return NO; }
- (NSString *)charactersIgnoringModifiers { return self.characters; }
@end

@interface Wave14ReopenOverlay : CJGuiInternalComposableSceneOverlay
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *focus;
@end
@implementation Wave14ReopenOverlay
- (CJGuiInternalComposableSceneNode *)activeFocusableNode { return self.focus; }
@end

static unsigned failures;
#define CHECK(condition, label) do { \
    BOOL passed = (condition); \
    printf("%s %s\n", passed ? "PASS" : "FAIL", label); \
    failures += !passed; \
} while (0)

static Wave14ReopenEvent *Key(NSWindow *window, NSInteger windowNumber, unsigned short code,
    NSString *characters, NSEventModifierFlags flags) {
    Wave14ReopenEvent *event = [Wave14ReopenEvent new];
    event.type = NSEventTypeKeyDown;
    event.keyCode = code;
    event.characters = characters;
    event.modifierFlags = flags;
    event.window = window;
    event.windowNumber = windowNumber;
    return event;
}

static CJGuiInternalComposableSceneNode *Node(uint64_t nodeID, uint64_t scope) {
    CJGuiInternalComposableSceneNode *node = [CJGuiInternalComposableSceneNode new];
    node.node = (CjguiInternalRendererComposableNode){
        .nodeId = nodeID, .inputScope = scope, .isInteractive = 1,
        .nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT,
    };
    return node;
}

static void PublishFocus(Wave14ReopenOverlay *overlay, CJGuiInternalComposableSceneNode *node,
    CjguiModalExitInput *exit) {
    overlay.focus = node;
    if (exit) {
        // The actual owner/selection transaction supplies this ready receipt.
        exit.target = node;
        exit.scope = node.node.inputScope;
        exit.ready = YES;
    }
}

int main(void) { @autoreleasepool {
    NSApplication *previousApp = NSApp;
    Wave14ReopenApplication *app = [Wave14ReopenApplication new];
    Wave14ReopenWindow *window = [Wave14ReopenWindow new];
    NSApp = (NSApplication *)app;
    app.keyWindow = (NSWindow *)window;
    CJGuiInternalSession *ctx = [CJGuiInternalSession new];
    ctx.window = (NSWindow *)window;
    ctx.sessionGeneration = 1;
    ctx.composableSceneVersion = 1;
    Wave14ReopenOverlay *overlay = [[Wave14ReopenOverlay alloc] initWithFrame:NSZeroRect];
    overlay.session = ctx;
    ctx.composableSceneOverlay = overlay;
    window.firstResponder = overlay;
    CJGuiInternalComposableSceneNode *editor = Node(101, 0);
    CJGuiInternalComposableSceneNode *query = Node(102, 42);
    PublishFocus(overlay, query, nil);

    CJGuiInternalQueuedInteraction *dismiss = [CJGuiInternalQueuedInteraction new];
    dismiss.kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER;
    Wave14ReopenEvent *escape = Key(ctx.window, 71, 53, @"\033", 0);
    CjguiArmModalExitInput(ctx, (NSEvent *)escape, dismiss);
    CjguiModalExitInput *close = ctx.modalExitInput;
    uint64_t closingIdentity = close.identity;
    CHECK(closingIdentity != 0 && !close.ready, "escape_waits_for_accepted_focus_return");

    Wave14ReopenEvent *otherWindow = Key(nil, 83, 40, @"k", NSEventModifierFlagCommand);
    CHECK(CjguiRetainOriginalCommandKey(ctx, (NSEvent *)otherWindow, NO) == 0,
        "unresolved_explicit_foreign_window_cannot_join");
    Wave14ReopenEvent *untargetedPlain = Key(nil, 0, 0, @"a", 0);
    CHECK(CjguiRetainOriginalCommandKey(ctx, (NSEvent *)untargetedPlain, NO) == 0,
        "plain_text_without_a_window_cannot_join");
    Wave14ReopenEvent *open = Key(nil, 0, 40, @"k", NSEventModifierFlagCommand);
    CHECK([overlay performKeyEquivalent:(NSEvent *)open] &&
        ctx.pendingInteractions.firstObject.originalCommandKey.event == (NSEvent *)open,
        "windowless_key_equivalent_is_held_behind_escape");
    Wave14ReopenEvent *firstLetter = Key(ctx.window, 71, 0, @"a", 0);
    CHECK(CjguiRetainOriginalCommandKey(ctx, (NSEvent *)firstLetter, NO) == 1 &&
        !CjguiMaterializeOriginalModalKey(ctx, ctx.pendingInteractions.firstObject.originalCommandKey),
        "successor_waits_for_escape_return");

    CJGuiInternalComposableCommandMenuItem *command = [CJGuiInternalComposableCommandMenuItem new];
    command.commandId = @"find-record";
    command.shortcut = @"shortcut:command+k";
    command.enabled = YES;
    command.declarationToken = 1;
    command.targetNodeId = editor.node.nodeId;
    command.targetNodeKind = editor.node.nodeKind;
    ctx.composableCommandMenuItems = [NSMutableArray arrayWithObject:command];
    ctx.composableNodes = [NSMutableArray arrayWithObject:editor];
    PublishFocus(overlay, editor, close);
    __block NSUInteger opens = 0;
    __block NSUInteger letters = 0;
    __block uint64_t inputTarget = 0;
    window.deliver = ^(NSEvent *event) {
        if (event == (NSEvent *)open) {
            if ([overlay performKeyEquivalent:event]) opens++;
        } else if (event == (NSEvent *)firstLetter) {
            letters++;
            inputTarget = overlay.focus.node.nodeId;
        }
    };
    CHECK(CjguiMaterializeOriginalModalKey(ctx, ctx.pendingInteractions.firstObject.originalCommandKey) &&
        opens == 1 && ctx.pendingInteractions.firstObject.kind ==
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND,
        "restored_editor_routes_original_reopen_once");
    CHECK(ctx.modalExitInput == close && close.identity > closingIdentity && !close.ready && letters == 0,
        "replayed_reopen_rearms_the_same_successor_fifo");
    if (ctx.pendingInteractions.firstObject.kind ==
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND)
        [ctx.pendingInteractions removeObjectAtIndex:0];
    CjguiOriginalCommandKey *letter = ctx.pendingInteractions.firstObject.originalCommandKey;
    CHECK(letter.event == (NSEvent *)firstLetter && !CjguiMaterializeOriginalModalKey(ctx, letter) &&
        letters == 0, "first_letter_cannot_reach_restored_editor_before_reopen");
    PublishFocus(overlay, query, close);
    if (letter) (void)CjguiMaterializeOriginalModalKey(ctx, letter);
    CHECK(letters == 1 && inputTarget == query.node.nodeId && !ctx.modalExitInput &&
        ctx.pendingInteractions.count == 0 && ctx.retainedAfterCaretInputBytes == 0,
        "first_letter_goes_once_to_reopened_query_and_custody_is_released");

    window.deliver = nil;
    NSApp = previousApp;
    return failures != 0;
} }
