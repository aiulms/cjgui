// Window-level original input custody and platform event delivery.

@interface CJGuiInternalWindow : NSWindow
@property(nonatomic, weak) CJGuiInternalSession *cjguiSession;
- (void)dispatchRetainedOriginalKeyUp:(NSEvent *)event;
- (void)dispatchRetainedOriginalModalEvent:(NSEvent *)event;
@end
@implementation CJGuiInternalWindow
- (void)dispatchRetainedOriginalKeyUp:(NSEvent *)event { [super sendEvent:event]; }
- (void)dispatchRetainedOriginalModalEvent:(NSEvent *)event { [super sendEvent:event]; }
- (void)keyDown:(NSEvent *)event {
    CJGuiInternalSession *ctx = self.cjguiSession;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSResponder *responder = self.firstResponder;
    // A new self-drawn window has no control responder until the first focus
    // event. Route its first Tab through the existing accepted traversal,
    // without focusing a field during staging or taking a foreign responder.
    BOOL emptyHost = !responder || responder == self || responder == ctx.view ||
        responder == ctx.windowContentHost;
    NSEventModifierFlags commandModifiers = NSEventModifierFlagCommand |
        NSEventModifierFlagControl | NSEventModifierFlagOption;
    if (event.keyCode == 48 && !(event.modifierFlags & commandModifiers) &&
        emptyHost && overlay && overlay.window == self && !ctx.destroyed &&
        !overlay.detachedSourcePreparation && ctx.composableSceneVersion != 0 &&
        overlay.activeNodeId == 0 && overlay.nodes.count != 0) {
        [overlay keyDown:event];
        return;
    }
    [super keyDown:event];
}
- (void)sendEvent:(NSEvent *)event {
    CJGuiInternalSession *ctx=self.cjguiSession;
    if(CjguiInterpretingOriginalLayerEvent(ctx,event)) {
        if (!CjguiInputTraceEnabled()) { [super sendEvent:event]; return; }
        CjguiInternalInputTrace previous = CjguiInputTraceEnter((CjguiInternalInputTrace){0});
        @try { [super sendEvent:event]; } @finally { CjguiInputTraceLeave(previous); }
        return;
    }
    uint64_t traceOrigin = (event.type == NSEventTypeKeyDown || event.type == NSEventTypeKeyUp) ? 1 :
        (event.type == NSEventTypeScrollWheel ? 3 :
        (event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeLeftMouseUp ? 4 : 0));
    CjguiInternalInputTrace incoming = traceOrigin ? CjguiInputTraceEvent(ctx, event, traceOrigin) :
        (CjguiInternalInputTrace){0};
    BOOL inputTraceEnabled = CjguiInputTraceEnabled();
    CjguiInternalInputTrace previousInputTrace = inputTraceEnabled ? CjguiInputTraceEnter(incoming) :
        (CjguiInternalInputTrace){0};
    id invocation=ctx.materializationInvocation,callback=ctx.callbackProductionInvocation;
    CjguiCaretInputBranch *branch=ctx.materializingAfterCaretBranch;
    CJGuiInternalComposableInputProxy *proxy=(id)ctx.composableSceneOverlay.inputProxy;
    CJGuiInternalComposableInputHost *host=ctx.composableSceneOverlay.inputHost;
    CjguiButtonKeyInterpretation *proxyScope=proxy.buttonKeyInterpretation,*hostScope=host.buttonKeyInterpretation;
    ctx.materializationInvocation=nil;ctx.callbackProductionInvocation=nil;ctx.materializingAfterCaretBranch=nil;
    proxy.buttonKeyInterpretation=nil;host.buttonKeyInterpretation=nil;
    @try {[self deliverOriginalWindowEvent:event];}
    @finally {
        if (inputTraceEnabled) CjguiInputTraceLeave(previousInputTrace);
        ctx.materializationInvocation=invocation;ctx.callbackProductionInvocation=callback;
        ctx.materializingAfterCaretBranch=branch;
        proxy.buttonKeyInterpretation=proxyScope;host.buttonKeyInterpretation=hostScope;
    }
}
- (void)deliverOriginalWindowEvent:(NSEvent *)event {
    CJGuiInternalSession *ctx = self.cjguiSession;
    CjguiTrackPointerPresentationEvent(ctx, self, event);
    CjguiEarlyKeyTrace(ctx, event, "window_receive", 0);
    CjguiOwnedPointerTrace(ctx,event,"window_receive",NO);
    if(event.type==NSEventTypeLeftMouseDown)CjguiCancelOriginalCommandKeys(ctx,nil,"independent_pointer_choice");
    int held=CjguiRetainOriginalCommandKey(ctx,event,NO);
    if(held) {CjguiEarlyKeyTrace(ctx,event,"window_original_key_custody",held);return;}
    CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
    // Resolve a press on the displayed source before AppKit changes the
    // responder. There is intentionally no text responder in the reading view.
    if (o.detachedSourceReading && event.window == self && self.isKeyWindow &&
        [o routeDetachedSourcePointerEvent:event]) {
        CjguiOwnedPointerTrace(ctx,event,"detached_reading",NO);
        return;
    }
    // AppKit changes the view responder before delivering mouseDown:. Freeze
    // the real source on this original DOWN, before that platform transition;
    // the ordinary button path still owns focus, press admission and activation.
    NSEvent *previousPreservingPress = o.pressPreservingTextFocus;
    if (event.type == NSEventTypeLeftMouseDown && event.window == self && !ctx.destroyed &&
        o.window == self && !o.detachedSourcePreparation && CjguiInputProxyIsFirstResponder(o) &&
        ctx.nextPointerGestureEpoch != UINT64_MAX) {
        NSPoint point = [o convertPoint:event.locationInWindow fromView:nil];
        CjguiMacPointerPresentationEvent origin = CjguiReadPointerPresentationEvent(event);
        CJGuiInternalComposableSceneNode *hit = [o primaryDownNodeAtPoint:point presentation:&origin];
        if (hit && hit.node.isInteractive && !hit.node.isReadOnly &&
            CjguiComposableNodeIsPressable(hit.node.nodeKind)) {
            CjguiCaptureButtonCommandContext(ctx, hit, ctx.nextPointerGestureEpoch + 1);
            if (ctx.commandTextContext.valid) ctx.commandPreFocusDownEvent = event;
        } else if (hit && self.isKeyWindow && hit.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE &&
            CjguiComposableNodeCanCapturePointer(hit)) {
            // The image captures the original pointer, while the existing
            // text host keeps its installed selection for a later owner edit.
            o.pressPreservingTextFocus = event;
        } else if(hit && hit.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
            hit.node.isInteractive && !hit.node.isReadOnly && CjguiComposableNodeCanCapturePointer(hit)) {
            CjguiSelectionTransferCapsule *candidate = ctx.selectionTransferCapsule;
            CjguiInternalSelectionTransferReceipt receipt = ctx.candidateSelectionReceipt;
            uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
            BOOL cancelled = NO;
            if (self.isKeyWindow && candidate.candidateSceneTransfer && candidate.window == self &&
                candidate.overlay == o && receipt.transferId && receipt.transferId == candidate.transferId &&
                receipt.transferId == ctx.selectionTransferId && receipt.transferId == ctx.selectionReceiptTransferId &&
                receipt.sceneVersion == ctx.composableSceneVersion && receipt.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
                CjguiInstalledRangeBasisMatchesActual(ctx,o) &&
                CjguiSelectionTransferCellState(ctx.rendererSessionToken,receipt.transferId,&state,&cancelled) &&
                state == CJGUI_SELECTION_TRANSFER_COMMITTED && !cancelled) {
                // B is already visible and installed. Its owner receipt is
                // still being adopted. AppKit must not move the responder
                // before that adoption can verify B. The original text press
                // still queues its own hit, capture and one-shot receipt.
                o.pressPreservingTextFocus = event;
                if (getenv("CJGUI_TRACE_IME_PUMP"))
                    fprintf(stderr, "CJGUI_CANDIDATE_TEXT_PRESS mono_ns=%llu scene=%llu transfer=%llu installed=%llu hit=%llu\n",
                        (unsigned long long)CjguiOwnerTraceNanoseconds(),
                        (unsigned long long)receipt.sceneVersion,(unsigned long long)receipt.transferId,
                        (unsigned long long)receipt.nodeId,(unsigned long long)hit.node.nodeId);
            } else if (self.isKeyWindow && CjguiAdmittedRangeTailOwnsPointerSource(ctx,o)) {
                // The earlier local edit already has a FIFO entry and needs
                // this real responder until its owner claims it. Queue the
                // original click normally behind it without AppKit moving
                // focus to the overlay on the way to mouseDown:.
                o.pressPreservingTextFocus = event;
                if (getenv("CJGUI_TRACE_IME_PUMP"))
                    fprintf(stderr,"CJGUI_RANGE_BEFORE_TEXT_PRESS mono_ns=%llu scene=%llu binding=%llu tail=%llu hit=%llu\n",
                        (unsigned long long)CjguiOwnerTraceNanoseconds(),
                        (unsigned long long)ctx.composableSceneVersion,(unsigned long long)ctx.ownedTextSessionBindingEpoch,
                        (unsigned long long)ctx.installedRangeLocalTailSequence,(unsigned long long)hit.node.nodeId);
            }
            CjguiCaretInputSnapshot *source=CjguiCaptureCaretInputSnapshot(ctx);
            uint64_t charge=256+source.body.length;
            if(source && charge<=kCjguiAfterCaretByteCapacity &&
                ctx.retainedAfterCaretInputBytes<=kCjguiAfterCaretByteCapacity-charge) {
                CjguiPointerTerminalCustody *seed=[CjguiPointerTerminalCustody new];
                seed.originalDown=event;seed.downTarget=hit;seed.downGesture=ctx.nextPointerGestureEpoch+1;
                seed.originalA=source;seed.window=self;seed.generation=ctx.sessionGeneration;seed.chargedBytes=charge;
                ctx.retainedAfterCaretInputBytes+=charge;ctx.pointerPreFocusDownCustody=seed;
            }
        }
    }
    @try {
        [super sendEvent:event];
    } @finally {
        o.pressPreservingTextFocus = previousPreservingPress;
        if(ctx.pointerPreFocusDownCustody.originalDown==event) {
            CjguiRetirePointerTerminalCharge(ctx,ctx.pointerPreFocusDownCustody);ctx.pointerPreFocusDownCustody=nil;
        }
        if (ctx.commandPreFocusDownEvent == event) {
            ctx.commandPreFocusDownEvent = nil;
            if (ctx.commandTextContext.capturingFocus)
                CjguiRetireCommandTextContext(ctx, "original_DOWN_not_delivered");
        }
        CjguiEarlyKeyTrace(ctx, event, "window_return", 0);
        CjguiOwnedPointerTrace(ctx,event,"window_return",NO);
    }
}
@end
