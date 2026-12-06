static void CjguiTraceContextMenuKey(CJGuiInternalSession *ctx,CJGuiInternalQueuedInteraction *q,
    const char *phase) {
    CjguiOriginalCommandKey *input=q.originalCommandKey;
    CjguiModalExitInput *exit=input.modalExit;
    if (!exit.menuRequest || !getenv("CJGUI_KEY_ENTRY_TRACE")) return;
    NSEvent *event=input.event;
    fprintf(stderr,"CJGUI_CONTEXT_MENU_KEY_EDGE phase=%s mono_ns=%llu scene=%llu request=%llu exit=%llu "
        "modal=%llu return=%llu handoff=%llu q=%p input=%p event=%p key=%u event_type=%lu event_time=%.9f "
        "dependency=%d input_phase=%u ready=%d dequeued=%d exits=%d refusal=%s exit_refusal=%s\n",
        phase,(unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)ctx.composableSceneVersion,
        (unsigned long long)exit.menuRequest,(unsigned long long)exit.identity,
        (unsigned long long)ctx.modalExitInput.identity,(unsigned long long)ctx.contextMenuHandoffReturn.identity,
        (unsigned long long)input.handoff.identity,(__bridge const void *)q,(__bridge const void *)input,(__bridge const void *)event,
        event.keyCode,(unsigned long)event.type,event.timestamp,(int)input.dependency,(unsigned int)input.phase,
        exit.ready,exit.dequeued,exit.exits,input.refusalReason.UTF8String ?: "-",exit.refusalReason.UTF8String ?: "-");
}

static BOOL CjguiModalExitSourceMatches(CJGuiInternalSession *ctx,CjguiModalExitInput *exit) {
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *n=[o activeFocusableNode],*old=exit.target;
    return ctx && exit && !exit.refusalReason && !ctx.destroyed && exit.window==ctx.window &&
        exit.generation==ctx.sessionGeneration && exit.binding==ctx.ownedTextSessionBindingEpoch &&
        NSApp.keyWindow==ctx.window && ctx.window.firstResponder==exit.responder &&
        (exit.expectsTextClient ? (CjguiInputProxyIsFirstResponder(o) && o.inputProxy==exit.proxy) : !CjguiInputProxyIsFirstResponder(o)) &&
        n && old && n.node.nodeId==old.node.nodeId && n.node.resourceId==old.node.resourceId &&
        n.node.nodeKind==old.node.nodeKind && n.node.semanticIncarnation==old.node.semanticIncarnation &&
        n.node.inputScope==exit.scope && n.node.isInteractive && !n.node.isReadOnly &&
        o.activeTextBodyGeneration==exit.bodyGeneration && ctx.installedRangeProxyGeneration==exit.proxyGeneration &&
        o.installedRangeSelectionRevision==exit.selectionRevision &&
        (!exit.expectsTextClient || ([o.inputProxy.string isEqualToString:exit.body] && NSEqualRanges(o.inputProxy.selectedRange,exit.selection)));
}

// Only the exact retained event may continue through AppKit's original
// key-equivalent entry with its current production credentials. Independent
// Window events still suspend those credentials in sendEvent: below.
static BOOL CjguiInterpretingOriginalLayerEvent(CJGuiInternalSession *ctx,NSEvent *event) {
    CjguiOriginalCommandKey *input=ctx.interpretingOriginalCommandKey;
    return input.dependency==CjguiOriginalKeyModalExit && input.phase==1 && input.event==event &&
        ctx.materializationInvocation && ctx.callbackProductionInvocation==ctx.materializationInvocation &&
        CjguiModalExitSourceMatches(ctx,input.modalExit);
}
static void CjguiRetireModalExitMetadata(CJGuiInternalSession *ctx,CjguiModalExitInput *exit) {
    if(!exit)return;
    NSCAssert(ctx.retainedAfterCaretInputBytes>=exit.chargedBytes,@"modal exit source charge ownership");
    ctx.retainedAfterCaretInputBytes-=exit.chargedBytes;exit.chargedBytes=0;
    if(ctx.modalExitInput==exit)ctx.modalExitInput=nil;
}
static void CjguiFinishUnusedModalExit(CJGuiInternalSession *ctx,CjguiModalExitInput *exit) {
    if(!exit.ready)return;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
        if(q.originalCommandKey.modalExit==exit)return;
    CjguiRetireModalExitMetadata(ctx,exit);
}
static void CjguiTerminateExactModalExit(CJGuiInternalSession *ctx, CjguiModalExitInput *exit,
    const char *reason) {
    if(!exit)return;
    exit.refusalReason=@(reason ?: "modal_exit_retired");
    for(CJGuiInternalQueuedInteraction *q in [ctx.pendingInteractions copy]) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if(input.modalExit!=exit)continue;
        CjguiTraceContextMenuKey(ctx,q,"exit_terminal");
        const char *firstRefusal = exit.menuRequest ? input.refusalReason.UTF8String : NULL;
        CjguiFinishOriginalCommandKey(ctx,input,firstRefusal ?: exit.refusalReason.UTF8String,0);
        [ctx.pendingInteractions removeObjectIdenticalTo:q];
    }
    CjguiRetireModalExitMetadata(ctx,exit);CjguiOwnerPumpTicketNoteWork(ctx);
}
static void CjguiTerminateModalExitInput(CJGuiInternalSession *ctx,const char *reason) {
    CjguiTerminateExactModalExit(ctx,ctx.modalExitInput,reason);
}
static void CjguiRetireContextMenuReturn(CJGuiInternalSession *ctx, CjguiModalExitInput *exit,
    const char *reason) {
    if (!exit || !exit.menuRequest) return;
    if (ctx.contextMenuHandoffReturn==exit) ctx.contextMenuHandoffReturn=nil;
    CjguiTerminateExactModalExit(ctx,exit,reason);
}

@interface CjguiContextMenuProjectedIdentity : NSObject {
    CjguiInternalRendererComposableNode _node;
    NSString *_semantic;
    NSString *_binding;
}
- (instancetype)initWithNode:(CJGuiInternalComposableSceneNode *)node;
- (BOOL)matchesNode:(CJGuiInternalComposableSceneNode *)node;
@end

@implementation CjguiContextMenuProjectedIdentity
- (instancetype)initWithNode:(CJGuiInternalComposableSceneNode *)node {
    if ((self=[super init])) {
        _node=node.node;
        _semantic=[node.semanticId copy] ?: @"";
        _binding=[node.semanticBindingKey copy] ?: @"";
    }
    return self;
}
- (BOOL)matchesNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node) return NO;
    CjguiInternalRendererComposableNode n=node.node;
    return n.nodeId==_node.nodeId && n.resourceId==_node.resourceId && n.nodeKind==_node.nodeKind &&
        n.inputScope==_node.inputScope && n.semanticIncarnation==_node.semanticIncarnation &&
        [_semantic isEqualToString:node.semanticId ?: @""] &&
        [_binding isEqualToString:node.semanticBindingKey ?: @""];
}
@end

static void CjguiTraceContextMenuArm(CJGuiInternalSession *ctx, CJGuiInternalQueuedInteraction *interaction,
    const char *phase, const char *reason) {
    if (getenv("CJGUI_KEY_ENTRY_TRACE"))
        fprintf(stderr,"CJGUI_CONTEXT_MENU_KEY phase=%s reason=%s request=%llu row=%llu guard_scene=%llu "
            "scene=%llu activation_scene=%llu press=%llu exit=%llu\n",phase,reason,
            (unsigned long long)ctx.composableContextMenuGuardRequestId,
            (unsigned long long)interaction.nodeId,(unsigned long long)ctx.composableContextMenuGuardSceneVersion,
            (unsigned long long)ctx.composableSceneVersion,(unsigned long long)interaction.projectionVersion,
            (unsigned long long)interaction.bindingEpoch,(unsigned long long)ctx.modalExitInput.identity);
}

static void CjguiArmModalExitInputForMenu(CJGuiInternalSession *ctx,NSEvent *event,
    CJGuiInternalQueuedInteraction *interaction,uint64_t contextMenuRequest) {
    BOOL menu=interaction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND;
    BOOL windowCommand=interaction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND;
    BOOL contextMenu=contextMenuRequest && event.type==NSEventTypeLeftMouseUp &&
        interaction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE;
    BOOL trace=getenv("CJGUI_EARLY_KEY_TRACE") && ctx.layerInputArmTraceCount<32;
    if(trace) {
        CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
        CJGuiInternalComposableSceneNode *source=[overlay activeFocusableNode];
        fprintf(stderr,"CJGUI_LAYER_INPUT_ARM sample=%u phase=attempt ns=%llu kind=%u event=%lu key=%u window=%ld target_window=%ld source=%llu scope=%llu command_valid=%u command_scope=%llu policy=%u marked=%d terminal=%d queued=%d dequeue=%llu binding=%llu bytes=%llu\n",
            ++ctx.layerInputArmTraceCount,(unsigned long long)cjgui_internal_renderer_owner_clock_ns(),interaction.kind,
            (unsigned long)event.type,event.type==NSEventTypeKeyDown ? event.keyCode : 0u,
            (long)event.windowNumber,(long)ctx.window.windowNumber,
            (unsigned long long)source.node.nodeId,(unsigned long long)source.node.inputScope,
            interaction.commandSource.isValid,(unsigned long long)interaction.commandFocusScope,
            interaction.commandSource.completionPolicy,overlay.inputProxy.hasMarkedText,overlay.compositionTerminalInFlight,
            [ctx.pendingInteractions indexOfObjectIdenticalTo:interaction]!=NSNotFound,
            (unsigned long long)ctx.inputDequeueSerial,(unsigned long long)ctx.ownedTextSessionBindingEpoch,
            (unsigned long long)ctx.retainedAfterCaretInputBytes);
    }
    if((menu || windowCommand) &&
        interaction.commandSource.completionPolicy==1)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *target=[o activeFocusableNode];
    if(!ctx || !event || (event.type!=NSEventTypeKeyDown && !contextMenu &&
            !(menu && (event.type==NSEventTypeLeftMouseDown || event.type==NSEventTypeRightMouseDown))) ||
        (event.window!=ctx.window && !(interaction.commandSourceWasKeyWindow &&
            ((menu && !event.windowNumber && NSApp.keyWindow==ctx.window) ||
             (windowCommand && CjguiIsWindowlessModalKeyEquivalent(ctx,event))))) ||
        !interaction || ctx.destroyed || !target ||
        o.inputProxy.hasMarkedText || o.compositionTerminalInFlight ||
        (interaction.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE &&
         interaction.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
         interaction.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND &&
         interaction.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER) ||
        ((menu || windowCommand) &&
         (!interaction.commandSource.isValid || interaction.commandFocusScope!=target.node.inputScope)) ||
        ctx.nextModalExitIdentity==UINT64_MAX)return;
    if (contextMenu && (target.node.nodeId!=interaction.nodeId ||
        target.node.resourceId!=interaction.resourceId || target.node.nodeKind!=interaction.nodeKind ||
        target.node.inputScope!=ctx.composableContextMenuGuardLayerScope || NSApp.keyWindow!=ctx.window)) {
        CjguiTraceContextMenuArm(ctx,interaction,"arm_refused","active_row_or_key_window");
        return;
    }
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    CjguiInternalInstalledRangeCandidate menuSource=basis.candidate;
    const BOOL visualMenu=contextMenu && basis.proxyNodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    const BOOL multilineMenu=basis.proxyNodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    if (contextMenu && (!basis.hasReceipt || !basis.sourceUtf8 || !basis.selectionTransferId ||
        basis.selectionTransferId!=ctx.selectionReceiptTransferId ||
        menuSource.rendererSessionGeneration!=ctx.sessionGeneration || menuSource.windowInstanceToken==0 ||
        menuSource.contextEpoch==0 || menuSource.ownerVersion!=ctx.selectionReceiptOwnerVersion ||
        menuSource.bindingEpoch!=ctx.ownedTextSessionBindingEpoch ||
        menuSource.nodeId!=ctx.ownedTextSessionNodeId || menuSource.resourceId!=ctx.ownedTextSessionResourceId ||
        ctx.ownedTextSessionNodeKind!=basis.proxyNodeKind || (!visualMenu && !multilineMenu) ||
        (visualMenu && ctx.selectionReceiptOwnerRevision<0))) {
        CjguiTraceContextMenuArm(ctx,interaction,"arm_refused","installed_context_menu_source");
        return;
    }
    CjguiModalExitInput *exit=ctx.modalExitInput;
    BOOL continuing=exit.ready && ctx.interpretingOriginalCommandKey.modalExit==exit;
    if(!continuing) {CjguiTerminateModalExitInput(ctx,"new_exit_interaction");exit=nil;}
    uint64_t charge=256+(contextMenu ? (uint64_t)basis.sourceUtf8.length :
        (CjguiInputProxyIsFirstResponder(o) ? 2*(uint64_t)o.inputProxy.string.length : 0));
    uint64_t other=ctx.retainedAfterCaretInputBytes-exit.chargedBytes;
    if(charge>kCjguiAfterCaretByteCapacity || other>kCjguiAfterCaretByteCapacity-charge) {
        CjguiTerminateModalExitInput(ctx,"new_layer_source_capacity");
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);return;
    }
    if(!exit)exit=[CjguiModalExitInput new];
    // A retained Enter/shortcut can itself enqueue the next real operation.
    // Reuse custody of its original successors, reset only the transport
    // dependency, and let the next owner decision choose their live scope.
    exit.request=0;exit.inlineOwnedTransfer=0;exit.dequeueSerial=0;
    exit.dequeued=NO;exit.decided=NO;exit.exits=NO;exit.ready=NO;
    exit.identity=++ctx.nextModalExitIdentity;exit.generation=ctx.sessionGeneration;
    exit.window=ctx.window;exit.binding=ctx.ownedTextSessionBindingEpoch;
    exit.scope=target.node.inputScope;exit.interaction=interaction;exit.target=target;
    exit.proxy=o.inputProxy;exit.body=CjguiInputProxyIsFirstResponder(o) ? o.inputProxy.string : nil;
    exit.selection=o.inputProxy.selectedRange;
    exit.expectsTextClient=CjguiInputProxyIsFirstResponder(o);exit.responder=ctx.window.firstResponder;
    exit.bodyGeneration=o.activeTextBodyGeneration;exit.proxyGeneration=ctx.installedRangeProxyGeneration;
    exit.selectionRevision=o.installedRangeSelectionRevision;
    exit.menuRequest=contextMenuRequest;
    exit.menuVisualSelection=visualMenu;
    exit.menuInitialOwnerRevision=ctx.selectionReceiptOwnerRevision;
    exit.menuSelectionTargetBasis=nil;
    exit.menuConfirmedTransfer=0;
    if (contextMenu) {
        menuSource.sourceTextUtf8=NULL;
        exit.menuSource=menuSource;
        exit.menuSourceBody=basis.sourceUtf8;
        exit.menuInitialTransfer=basis.selectionTransferId;
    }
    exit.chargedBytes=charge;ctx.retainedAfterCaretInputBytes=other+charge;ctx.modalExitInput=exit;
    // A command interpreted from the original FIFO can open a new input
    // scope. Its still-queued physical successors belong to that disposition,
    // including keys received before this command could leave the old scope.
    CjguiOriginalCommandKey *producer=ctx.interpretingOriginalCommandKey;
    if (!continuing && producer.phase==1 && producer.event==event &&
        producer.dependency!=CjguiOriginalKeyModalExit) {
        for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=queued.originalCommandKey;
            if (!input || input.phase!=0 || input.refusalReason ||
                input.event.timestamp<event.timestamp || !CjguiSameOriginalKeyRoot(input,producer)) continue;
            input.dependency=CjguiOriginalKeyModalExit;
            input.modalExit=exit;
            input.command=nil;input.activation=nil;input.handoff=nil;input.pointerTerminal=nil;
            input.originalA=nil;input.branch=nil;input.completedB=nil;input.publicationB=nil;
            input.completedHandoff=nil;input.waitingRange=nil;input.waitingHandoff=nil;
        }
    }
    if(trace)fprintf(stderr,"CJGUI_LAYER_INPUT_ARM phase=armed ns=%llu identity=%llu dequeue=%llu\n",
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),(unsigned long long)exit.identity,
        (unsigned long long)ctx.inputDequeueSerial);
}
static void CjguiArmModalExitInput(CJGuiInternalSession *ctx,NSEvent *event,
    CJGuiInternalQueuedInteraction *interaction) {
    CjguiArmModalExitInputForMenu(ctx,event,interaction,0);
}

static void CjguiArmContextMenuReturn(CJGuiInternalSession *ctx,NSEvent *event,NSPoint point,
    CJGuiInternalComposableSceneNode *row,CJGuiInternalComposableSceneNode *pressed,
    CJGuiInternalQueuedInteraction *interaction) {
    if (!ctx.composableContextMenuGuardEnabled || !ctx.composableContextMenuGuardRequestId) return;
    if (event.type!=NSEventTypeLeftMouseUp || event.window!=ctx.window ||
        ctx.composableSceneVersion<ctx.composableContextMenuGuardSceneVersion ||
        interaction.projectionVersion!=ctx.composableSceneVersion || !interaction.bindingEpoch ||
        interaction!=ctx.pendingInteractions.lastObject || row.node.inputScope!=ctx.composableContextMenuGuardLayerScope) {
        CjguiTraceContextMenuArm(ctx,interaction,"arm_refused","release_or_activation");
        return;
    }
    CjguiContextMenuProjectedIdentity *declared=ctx.composableContextMenuReturnRows[@(row.node.nodeId)];
    if (![declared matchesNode:row] || ![declared matchesNode:pressed]) {
        CjguiTraceContextMenuArm(ctx,interaction,"arm_refused","registered_row_identity");
        return;
    }
    // Native may have accepted the next paint projection before the owner can
    // report it. Recheck this request's layer and the original row against the
    // actual accepted scene, including its current geometry.
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *layer=nil;
    for (CJGuiInternalComposableSceneNode *candidate in overlay.nodes) {
        if ([ctx.composableContextMenuGuardLayerIdentity matchesNode:candidate]) {
            layer=candidate;break;
        }
    }
    if (!layer || !NSPointInRect(point,CjguiComposableRect(layer,overlay)) ||
        !CjguiPointInComposableNodeClip(point,layer,overlay)) {
        CjguiTraceContextMenuArm(ctx,interaction,"arm_refused","registered_layer_or_geometry");
        return;
    }
    if (!ctx.composableContextMenuGuardSourceTransfer ||
        ctx.composableContextMenuGuardSourceTransfer!=ctx.selectionReceiptTransferId) {
        CjguiTraceContextMenuArm(ctx,interaction,"arm_refused","registered_source_transfer");
        return;
    }
    CjguiArmModalExitInputForMenu(ctx,event,interaction,ctx.composableContextMenuGuardRequestId);
    if (ctx.modalExitInput.interaction==interaction && ctx.modalExitInput.menuRequest==ctx.composableContextMenuGuardRequestId)
        CjguiTraceContextMenuArm(ctx,interaction,"armed","physical_row_activation");
}

static void CjguiMoveContextMenuKeyToHandoff(CjguiOriginalCommandKey *input,CjguiOwnerSelectionHandoff *h) {
    input.dependency=CjguiOriginalKeyOwnerEdit;
    input.handoff=h;
    input.branch=h.branch;
    input.originalA=h.initialA;
    input.origin=(CjguiInternalCommandSource){.sessionGeneration=h.generation,
        .bindingEpoch=h.bindingEpoch,.ownerVersion=h.beforeVersion};
}

static int CjguiQueueOriginalModalKey(CJGuiInternalSession *ctx,NSEvent *event,CjguiModalExitInput *exit) {
    if(!exit)return 0;
    if(exit.refusalReason || exit.generation!=ctx.sessionGeneration || exit.window!=ctx.window ||
        NSApp.keyWindow!=ctx.window) {
        if (exit.menuRequest) CjguiRetireContextMenuReturn(ctx,exit,"context_menu_window_changed");
        else CjguiTerminateModalExitInput(ctx,"modal_exit_window_changed");
        return -1;
    }
    uint64_t charge=256+[event.characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        CjguiPendingInteractionOccupancy(ctx)+CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS>=kCjguiPendingInteractionCapacity) {
        if (exit.menuRequest) CjguiRetireContextMenuReturn(ctx,exit,"context_menu_key_capacity");
        else CjguiTerminateModalExitInput(ctx,"modal_exit_key_capacity");
        ctx.pendingInputQueueFullNotice=YES;
        CjguiOwnerPumpTicketNoteWork(ctx);return -1;
    }
    CjguiOriginalCommandKey *input=[CjguiOriginalCommandKey new];input.dependency=CjguiOriginalKeyModalExit;
    input.modalExit=exit;input.event=event;input.window=ctx.window;input.chargedBytes=charge;
    input.origin=(CjguiInternalCommandSource){.sessionGeneration=ctx.sessionGeneration};
    if (exit.menuHandoff) CjguiMoveContextMenuKeyToHandoff(input,exit.menuHandoff);
    CJGuiInternalQueuedInteraction *q=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:exit.target.node.nodeId projectionVersion:ctx.composableSceneVersion
        resourceId:exit.target.node.resourceId nodeKind:exit.target.node.nodeKind];
    q.originalCommandKey=input;[ctx.pendingInteractions addObject:q];ctx.retainedAfterCaretInputBytes+=charge;
    CjguiTraceContextMenuKey(ctx,q,"enqueued");
    if (exit.menuRequest && getenv("CJGUI_KEY_ENTRY_TRACE"))
        fprintf(stderr,"CJGUI_CONTEXT_MENU_KEY phase=held request=%llu exit=%llu key=%u event_type=%lu event_time=%.9f\n",
            (unsigned long long)exit.menuRequest,(unsigned long long)exit.identity,event.keyCode,
            (unsigned long)event.type,event.timestamp);
    CjguiOwnerPumpTicketNoteWork(ctx);return 1;
}

static int CjguiRetainOriginalModalKey(CJGuiInternalSession *ctx,NSEvent *event) {
    return CjguiQueueOriginalModalKey(ctx,event,ctx.modalExitInput);
}

static BOOL CjguiIsContextMenuSuccessorKey(NSEvent *event) {
    const NSEventModifierFlags command =
        NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption;
    return event && !(event.modifierFlags & command) &&
        (event.type == NSEventTypeKeyUp ||
         (event.type == NSEventTypeKeyDown && CjguiEventCanProduceOrdinaryTextRange(event)));
}

// Visual rows own one explicit source selection at the same owner version.
static BOOL CjguiVisualContextMenuExitMatches(CJGuiInternalSession *ctx,CjguiModalExitInput *exit) {
    return exit.menuVisualSelection && exit==ctx.modalExitInput && exit.menuRequest &&
        !exit.refusalReason && !ctx.destroyed && !ctx.closeRequested &&
        exit.window==ctx.window && NSApp.keyWindow==ctx.window &&
        exit.generation==ctx.sessionGeneration &&
        exit.interaction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE;
}

static BOOL CjguiVisualContextMenuOriginalKeyMatches(CJGuiInternalSession *ctx,
    CjguiOriginalCommandKey *input) {
    CjguiModalExitInput *exit=input.modalExit;
    return CjguiVisualContextMenuExitMatches(ctx,exit) &&
        input.dependency==CjguiOriginalKeyModalExit && !input.phase && !input.refusalReason &&
        !input.declaration && !input.command && !input.handoff && !input.completedB &&
        input.window==ctx.window && input.event.window==ctx.window &&
        input.origin.sessionGeneration==exit.generation && CjguiIsContextMenuSuccessorKey(input.event);
}

static BOOL CjguiVisualContextMenuInitialReceiptMatches(CJGuiInternalSession *ctx,
    CjguiModalExitInput *exit) {
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    CjguiInternalInstalledRangeCandidate initial=exit.menuSource, actual=basis.candidate;
    return basis.hasReceipt && basis.proxyNodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        basis.selectionTransferId==exit.menuInitialTransfer &&
        ctx.selectionReceiptTransferId==exit.menuInitialTransfer &&
        initial.nonce==actual.nonce && initial.windowInstanceToken==actual.windowInstanceToken &&
        initial.rendererSessionGeneration==actual.rendererSessionGeneration &&
        initial.contextEpoch==actual.contextEpoch && initial.mirrorRevision==actual.mirrorRevision &&
        initial.bindingEpoch==actual.bindingEpoch && initial.bindingEpoch==ctx.ownedTextSessionBindingEpoch &&
        initial.ownerVersion==actual.ownerVersion && initial.nodeId==actual.nodeId &&
        initial.resourceId==actual.resourceId && ctx.selectionReceiptOwnerVersion==initial.ownerVersion &&
        ctx.selectionReceiptOwnerRevision==exit.menuInitialOwnerRevision &&
        [basis.sourceUtf8 isEqualToData:exit.menuSourceBody];
}

static BOOL CjguiVisualContextMenuPreparedTransferMatches(CJGuiInternalSession *ctx,
    CjguiModalExitInput *exit,CjguiSelectionTransferCapsule *c) {
    if (!CjguiVisualContextMenuExitMatches(ctx,exit) || !exit.dequeued || !exit.exits ||
        !exit.request || exit.ready || !c || c!=ctx.selectionTransferCapsule ||
        !c.transferId || c.transferId!=ctx.selectionTransferId || c.transferId==exit.menuInitialTransfer ||
        c.candidateSceneTransfer || c.ownerHandoff || c.window!=ctx.window ||
        c.overlay!=ctx.composableSceneOverlay || c.aInstalledRangeBasis!=ctx.installedRangeBasis ||
        c.aOwnedTextSessionBindingEpoch!=exit.binding || c.bSceneVersion!=ctx.composableSceneVersion ||
        c.bNodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || c.bLayoutNode.inputScope==exit.scope ||
        !c.bLayoutNode.isInteractive || c.bLayoutNode.isReadOnly || !c.bPreparation.ready ||
        c.bPreparation.cancelled || !CjguiVisualContextMenuInitialReceiptMatches(ctx,exit)) return NO;
    CjguiInternalInstalledRangeCandidate b=c.bInputBasis.candidate, a=exit.menuSource;
    uint32_t state=0;uint8_t cancelled=0;
    return c.bInputBasis && b.nonce==c.transferId && b.rendererSessionGeneration==exit.generation &&
        b.windowInstanceToken==a.windowInstanceToken && b.contextEpoch==a.contextEpoch &&
        b.mirrorRevision==a.mirrorRevision && b.ownerVersion==a.ownerVersion &&
        b.bindingEpoch==c.bBindingEpoch && b.bindingEpoch!=a.bindingEpoch &&
        b.nodeId==c.bNodeId && b.resourceId==c.bResourceId &&
        CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&state,&cancelled) &&
        state==CJGUI_SELECTION_TRANSFER_PENDING && !cancelled;
}

static BOOL CjguiVisualContextMenuInstalledReceiptMatches(CJGuiInternalSession *ctx,
    CjguiModalExitInput *exit) {
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    CjguiInternalInstalledRangeCandidate b=basis.candidate, a=exit.menuSource;
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *target=[overlay activeFocusableNode];
    return CjguiVisualContextMenuExitMatches(ctx,exit) && target &&
        exit.inlineOwnedTransfer && exit.menuSelectionTargetBasis==basis && basis.hasReceipt &&
        basis.proxyNodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        b.nonce==exit.inlineOwnedTransfer && basis.selectionTransferId==b.nonce &&
        ctx.selectionReceiptTransferId==b.nonce && b.rendererSessionGeneration==exit.generation &&
        b.windowInstanceToken==a.windowInstanceToken && b.contextEpoch==a.contextEpoch &&
        b.mirrorRevision==a.mirrorRevision && b.ownerVersion==a.ownerVersion &&
        b.installedSceneVersion==ctx.composableSceneVersion &&
        ctx.selectionReceiptSceneVersion==b.installedSceneVersion &&
        ctx.selectionReceiptOwnerVersion==b.ownerVersion &&
        ctx.selectionReceiptBindingEpoch==b.bindingEpoch && ctx.ownedTextSessionBindingEpoch==b.bindingEpoch &&
        ctx.selectionReceiptProxyGeneration==basis.proxyGeneration &&
        ctx.selectionReceiptNativeRevision==basis.selectionRevision &&
        target.node.nodeId==b.nodeId && target.node.resourceId==b.resourceId &&
        target.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        target.node.inputScope!=exit.scope && target.node.isInteractive && !target.node.isReadOnly &&
        CjguiInstalledRangeBasisMatchesActual(ctx,overlay);
}

static CjguiInternalRendererStatus CjguiFinishVisualContextMenuSelection(CJGuiInternalSession *ctx,
    CjguiModalExitInput *exit,uint64_t transfer) {
    if (exit.ready)
        return transfer==exit.menuConfirmedTransfer && CjguiVisualContextMenuExitMatches(ctx,exit) ?
            CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!exit.dequeued || !exit.exits || !exit.request || transfer!=exit.inlineOwnedTransfer ||
        ctx.selectionReceiptOwnerRevision<exit.menuInitialOwnerRevision ||
        !CjguiVisualContextMenuInstalledReceiptMatches(ctx,exit))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;

    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    uint64_t charge=256+2*(uint64_t)overlay.inputProxy.string.length;
    uint64_t other=ctx.retainedAfterCaretInputBytes-exit.chargedBytes;
    if (charge>kCjguiAfterCaretByteCapacity || other>kCjguiAfterCaretByteCapacity-charge) {
        CjguiRetireContextMenuReturn(ctx,exit,"context_menu_selection_capacity");
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CJGuiInternalComposableSceneNode *target=[overlay activeFocusableNode];
    ctx.retainedAfterCaretInputBytes=other+charge;exit.chargedBytes=charge;
    exit.binding=ctx.ownedTextSessionBindingEpoch;
    exit.scope=target.node.inputScope;exit.target=target;exit.proxy=overlay.inputProxy;
    exit.body=overlay.inputProxy.string;exit.selection=overlay.inputProxy.selectedRange;
    exit.expectsTextClient=YES;exit.responder=ctx.window.firstResponder;
    exit.bodyGeneration=overlay.activeTextBodyGeneration;
    exit.proxyGeneration=ctx.installedRangeProxyGeneration;
    exit.selectionRevision=overlay.installedRangeSelectionRevision;
    exit.menuSourceBody=nil;exit.menuConfirmedTransfer=transfer;exit.ready=YES;
    if (getenv("CJGUI_KEY_ENTRY_TRACE"))
        fprintf(stderr,"CJGUI_CONTEXT_MENU_KEY phase=selection_ready request=%llu exit=%llu transfer=%llu owner=%lld\n",
            (unsigned long long)exit.menuRequest,(unsigned long long)exit.identity,(unsigned long long)transfer,
            (long long)ctx.selectionReceiptOwnerVersion);
    CjguiFinishUnusedModalExit(ctx,exit);CjguiOwnerPumpTicketNoteWork(ctx);
    return CJGUI_INTERNAL_RENDERER_OK;
}

// A menu projection may refresh both before the physical activation is
// dequeued and while its real return selection is installed but undispatched.
// It has no declaration to refresh for the ordinary text behind that action.
// This only preserves custody. A must still bind, and the edit must install B.
static BOOL CjguiOriginalKeyAwaitsContextMenuHandoff(CJGuiInternalSession *ctx,
    CjguiOriginalCommandKey *input) {
    CjguiModalExitInput *exit = input.modalExit;
    if (exit.menuVisualSelection) {
        if (!CjguiVisualContextMenuOriginalKeyMatches(ctx,input) ||
            (!exit.dequeued && [ctx.pendingInteractions indexOfObjectIdenticalTo:exit.interaction]==NSNotFound))
            return NO;
        if (exit.ready) return exit.menuConfirmedTransfer && CjguiModalExitSourceMatches(ctx,exit);
        return CjguiVisualContextMenuInitialReceiptMatches(ctx,exit) ||
            (exit.dequeued && exit.exits && CjguiVisualContextMenuInstalledReceiptMatches(ctx,exit));
    }
    if (input.dependency != CjguiOriginalKeyModalExit || !exit.menuRequest ||
        exit != ctx.modalExitInput || input.phase || input.refusalReason ||
        exit.refusalReason || exit.ready || exit.menuHandoff ||
        input.declaration || input.command || input.completedB ||
        exit.interaction.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE ||
        (!exit.dequeued && [ctx.pendingInteractions indexOfObjectIdenticalTo:exit.interaction] == NSNotFound) ||
        ctx.destroyed || ctx.closeRequested || exit.window != ctx.window ||
        input.window != ctx.window || input.event.window != ctx.window || NSApp.keyWindow != ctx.window ||
        exit.generation != ctx.sessionGeneration || input.origin.sessionGeneration != ctx.sessionGeneration ||
        !CjguiIsContextMenuSuccessorKey(input.event))
        return NO;

    CjguiInstalledRangeState *source = ctx.installedRangeBasis;
    if (!source.hasReceipt || source.selectionTransferId != ctx.selectionReceiptTransferId ||
        source.candidate.bindingEpoch != ctx.ownedTextSessionBindingEpoch ||
        !CjguiContextMenuRestoresOriginalSource(exit,source.candidate,source.proxyNodeKind,source.sourceUtf8))
        return NO;
    return source.selectionTransferId == exit.menuInitialTransfer ||
        (exit.dequeued && exit.exits && CjguiInstalledRangeBasisMatchesActual(ctx,ctx.composableSceneOverlay));
}

// For the keys already associated with this menu exit, use its immutable
// history result as the root. The FIFO can advance to a later actual range
// receipt on the same branch before another retained edge is interpreted.
static BOOL CjguiContextMenuKeyHasInstalledHistory(CJGuiInternalSession *ctx,
    CjguiOriginalCommandKey *input) {
    CjguiModalExitInput *exit = input.modalExit;
    CjguiOwnerSelectionHandoff *history = input.handoff;
    return exit == ctx.contextMenuHandoffReturn && !exit.refusalReason &&
        exit.window == ctx.window && input.event.window == ctx.window &&
        exit.generation == ctx.sessionGeneration && history.generation == exit.generation &&
        CjguiIsContextMenuSuccessorKey(input.event) &&
        exit.menuConfirmedTransfer && history.valid && history.completed && history.installedBCommitted &&
        history.installedBRootIdentity == history.identity &&
        history.installedB.candidate.nonce == exit.menuConfirmedTransfer &&
        input.branch == history.branch && input.completedB;
}

static int CjguiRetainContextMenuOriginalKey(CJGuiInternalSession *ctx,NSEvent *event,CjguiModalExitInput *exit) {
    if (exit.menuVisualSelection &&
        !(CjguiVisualContextMenuExitMatches(ctx,exit) &&
            (exit.ready ? CjguiModalExitSourceMatches(ctx,exit) :
             CjguiVisualContextMenuInitialReceiptMatches(ctx,exit) ||
             CjguiVisualContextMenuInstalledReceiptMatches(ctx,exit)))) {
        CjguiRetireContextMenuReturn(ctx,exit,"context_menu_selection_source_changed");
        return 0;
    }
    if (exit.menuHandoff && (ctx.ownerSelectionHandoff!=exit.menuHandoff || !exit.menuHandoff.valid)) {
        CjguiRetireContextMenuReturn(ctx,exit,"context_menu_handoff_changed");
        return 0;
    }
    if (!CjguiIsContextMenuSuccessorKey(event)) {
        CjguiRetireContextMenuReturn(ctx,exit,"independent_key_after_context_menu");
        return 0;
    }
    if (event.type==NSEventTypeKeyUp) {
        BOOL paired=NO;
        for (CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=q.originalCommandKey;
            if (input.modalExit==exit && input.event.type==NSEventTypeKeyDown && input.event.keyCode==event.keyCode) {
                paired=YES;break;
            }
        }
        if (!paired) return 0;
    }
    return CjguiQueueOriginalModalKey(ctx,event,exit);
}

static BOOL CjguiMaterializeOriginalModalKey(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input) {
    CjguiModalExitInput *exit=input.modalExit;
    const char *firstRefusal = exit.menuRequest ? input.refusalReason.UTF8String : NULL;
    if(firstRefusal || exit.refusalReason || ctx.modalExitInput!=exit) {
        CjguiTraceContextMenuKey(ctx,ctx.pendingInteractions.firstObject,"modal_head_terminal");
        CjguiFinishOriginalCommandKey(ctx,input,
            firstRefusal ?: exit.refusalReason.UTF8String ?: "modal_exit_retired",0);
        [ctx.pendingInteractions removeObjectAtIndex:0];return YES;
    }
    if (exit.menuVisualSelection && ctx.closeRequested) {
        CjguiRetireContextMenuReturn(ctx,exit,"context_menu_selection_window_closing");
        return YES;
    }
    if(!exit.ready)return NO;
    if(!CjguiModalExitSourceMatches(ctx,exit)) {CjguiTerminateModalExitInput(ctx,"modal_exit_target_changed");return YES;}
    [ctx.pendingInteractions removeObjectAtIndex:0];
    id invocation=[NSObject new];ctx.materializationInvocation=invocation;
    input.phase=1;ctx.interpretingOriginalCommandKey=input;
    @try {
        CjguiWithInputProduction(ctx,^{(void)CjguiDispatchRetainedOriginalModalEvent(ctx,input.event);});
        // Only this invocation can advance the expected live source. A later
        // external edit/focus cannot authorize a queued key for another object.
        if(ctx.modalExitInput==exit && exit.ready) {
            CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
            CJGuiInternalComposableSceneNode *actual=[overlay activeFocusableNode];
            BOOL textClient=CjguiInputProxyIsFirstResponder(overlay);
            uint64_t charge=256+(textClient ? 2*(uint64_t)overlay.inputProxy.string.length : 0);
            uint64_t other=ctx.retainedAfterCaretInputBytes-exit.chargedBytes;
            if(!actual || charge>kCjguiAfterCaretByteCapacity || other>kCjguiAfterCaretByteCapacity-charge)
                CjguiTerminateModalExitInput(ctx,"layer_interpretation_source_unavailable");
            else {
                // Tab may actually move native focus within this invocation.
                // Follow that fact; an independent focus change still fails
                // the source check before any later original is interpreted.
                ctx.retainedAfterCaretInputBytes=other+charge;exit.chargedBytes=charge;
                exit.target=actual;exit.scope=actual.node.inputScope;exit.proxy=overlay.inputProxy;
                exit.expectsTextClient=textClient;exit.responder=ctx.window.firstResponder;
                exit.body=textClient ? overlay.inputProxy.string : nil;exit.selection=overlay.inputProxy.selectedRange;
                exit.bodyGeneration=overlay.activeTextBodyGeneration;
                exit.proxyGeneration=ctx.installedRangeProxyGeneration;
                exit.selectionRevision=overlay.installedRangeSelectionRevision;
            }
        }
    } @finally {ctx.materializationInvocation=nil;ctx.interpretingOriginalCommandKey=nil;}
    NSUInteger produced=CjguiMoveInputProductionToHead(ctx,invocation,nil);
    CjguiFinishOriginalCommandKey(ctx,input,NULL,produced);CjguiFinishUnusedModalExit(ctx,exit);return YES;
}
