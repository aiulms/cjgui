// Original keyboard/selection command custody and one-shot delivery.

static BOOL CjguiInstalledRangeActivationMatches(CJGuiInternalSession *ctx,
    CjguiInstalledRangeState *state, uint64_t proxyGeneration, uint64_t selectionRevision) {
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!ctx || ctx.destroyed || !overlay || !state || !state.hasReceipt || !state.proxy ||
        state.proxyGeneration != proxyGeneration || state.selectionRevision != selectionRevision ||
        state.proxy != overlay.inputProxy || overlay.installedRangeSelectionRevision != selectionRevision ||
        ctx.installedRangeProxyGeneration != proxyGeneration ||
        ctx.sessionGeneration != state.candidate.rendererSessionGeneration ||
        ctx.composableSceneVersion != state.candidate.installedSceneVersion ||
        ctx.ownedTextSessionBindingEpoch != state.candidate.bindingEpoch ||
        ctx.ownedTextSessionNodeId != state.candidate.nodeId ||
        ctx.ownedTextSessionResourceId != state.candidate.resourceId ||
        overlay.activeNodeId != state.candidate.nodeId ||
        overlay.activeNodeResourceId != state.candidate.resourceId ||
        overlay.activeNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        !CjguiInputProxyIsFirstResponder(overlay) || overlay.inputProxy.hasMarkedText ||
        overlay.compositionTerminalInFlight)
        return NO;
    NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    return actual && [actual isEqualToData:state.sourceUtf8] &&
        overlay.inputProxy.selectedRange.location == state.actualSelectionStart16 &&
        NSMaxRange(overlay.inputProxy.selectedRange) == state.actualSelectionEnd16;
}

static void CjguiMarkInstalledRangeSourceParked(CJGuiInternalSession *ctx, BOOL parked) {
    if (ctx.composableSceneOverlay) ctx.composableSceneOverlay.sourceInputParked = parked;
}

static BOOL CjguiInstalledRangeBasisIdentityMatchesActual(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay) {
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    return ctx && !ctx.destroyed && overlay && basis && basis.active && !basis.chainClosed && basis.proxy &&
        basis.proxy == overlay.inputProxy && ctx.sessionGeneration == basis.candidate.rendererSessionGeneration &&
        ctx.installedRangeProxyGeneration == basis.proxyGeneration &&
        ctx.ownedTextSessionEnabled && ctx.ownedTextSessionNodeId == basis.candidate.nodeId &&
        ctx.ownedTextSessionResourceId == basis.candidate.resourceId &&
        ctx.ownedTextSessionBindingEpoch == basis.candidate.bindingEpoch &&
        (ctx.ownedTextSessionNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
         (basis.selectionTransferId && ctx.ownedTextSessionNodeKind == basis.proxyNodeKind)) &&
        overlay.activeNodeId == basis.candidate.nodeId && overlay.activeNodeResourceId == basis.candidate.resourceId &&
        (overlay.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
         (basis.selectionTransferId && overlay.activeNodeKind == basis.proxyNodeKind)) &&
        CjguiInputProxyIsFirstResponder(overlay);
}

static BOOL CjguiInstalledRangeBasisMatchesActual(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay) {
    return CjguiInstalledRangeBasisIdentityMatchesActual(ctx,overlay) &&
        !overlay.inputProxy.hasMarkedText && !overlay.compositionTerminalInFlight;
}

static BOOL CjguiAdmittedRangeTailOwnsPointerSource(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay) {
    uint64_t tail=ctx.installedRangeLocalTailSequence;
    if (tail<=ctx.installedRangeObservedAckSequence ||
        !CjguiInstalledRangeBasisMatchesActual(ctx,overlay)) return NO;

    CjguiInstalledRangeIntentState *state=ctx.claimedInstalledRangeIntent;
    if (!state || state.value.seq!=tail) state=ctx.pumpedInstalledRangeInteraction.installedRangeIntent;
    if (!state || state.value.seq!=tail) {
        for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions.reverseObjectEnumerator) {
            CjguiInstalledRangeIntentState *pending=queued.installedRangeIntent;
            if (!pending || pending.value.seq!=tail) continue;
            state=pending;
            break;
        }
    }
    if (!state || state.settled || !state.localEditRecorded) return NO;
    CjguiInternalInstalledRangeIntent value=state.value;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    if ((value.flags & 1u) || value.seq!=tail || value.nonce!=basis.candidate.nonce ||
        value.rendererSessionGeneration!=ctx.sessionGeneration ||
        value.windowInstanceToken!=basis.candidate.windowInstanceToken ||
        value.contextEpoch!=basis.candidate.contextEpoch ||
        value.bindingEpoch!=basis.candidate.bindingEpoch || value.nodeId!=basis.candidate.nodeId ||
        value.resourceId!=basis.candidate.resourceId || value.proxyGeneration!=basis.proxyGeneration ||
        state.localEditProxy!=overlay.inputProxy || state.localEditNodeKind!=overlay.activeNodeKind ||
        state.localEditGeneration!=overlay.activeLocalEditGeneration) return NO;
    return [state.postBody isEqualToData:[overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding]];
}

static const uint64_t kCjguiAfterCaretByteCapacity=262144;

static void CjguiTraceOwnerHandoffProducerIdentity(CJGuiInternalSession *ctx,
    CjguiOwnerSelectionHandoff *h,CjguiCaretInputSnapshot *actual) {
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    fprintf(stderr,"CJGUI_OWNER_HANDOFF_PRODUCER_IDENTITY id=%llu actual_binding=%llu owner_binding=%llu original_binding=%llu actual_nonce=%llu original_nonce=%llu actual_kind=%u active_kind=%u active_node=%llu first_responder=%u\n",
        (unsigned long long)h.identity,(unsigned long long)actual.candidate.bindingEpoch,
        (unsigned long long)h.bindingEpoch,(unsigned long long)h.initialA.candidate.bindingEpoch,
        (unsigned long long)actual.candidate.nonce,(unsigned long long)h.initialA.candidate.nonce,
        actual.nodeKind,overlay.activeNodeKind,(unsigned long long)overlay.activeNodeId,
        CjguiInputProxyIsFirstResponder(overlay)?1u:0u);
}

static CjguiCaretInputSnapshot *CjguiCaptureCaretInputSnapshot(CJGuiInternalSession *ctx) {
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    BOOL textFocus=overlay.activeNodeId==basis.candidate.nodeId &&
        overlay.activeNodeResourceId==basis.candidate.resourceId &&
        overlay.activeNodeKind==(basis.proxyNodeKind ?: CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) &&
        CjguiInputProxyIsFirstResponder(overlay);
    if(!ctx || ctx.destroyed || !basis || !overlay.inputProxy ||
        basis.proxy!=overlay.inputProxy || !ctx.sessionGeneration ||
        basis.candidate.rendererSessionGeneration!=ctx.sessionGeneration ||
        (!textFocus && !CjguiCommandContextOwnsResidentSource(ctx,NO))) return nil;
    NSString *actual=overlay.inputProxy.string ?: @"";
    if([actual lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>kCjguiAfterCaretByteCapacity) return nil;
    NSData *body=[actual dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSRange selection=overlay.inputProxy.selectedRange;
    if(!body || selection.location==NSNotFound || NSMaxRange(selection)>actual.length) return nil;
    CjguiCaretInputSnapshot *snapshot=[CjguiCaretInputSnapshot new];
    CjguiInternalInstalledRangeCandidate origin=basis.candidate;
    origin.sourceTextUtf8=NULL;
    snapshot.candidate=origin;snapshot.body=body;snapshot.proxy=overlay.inputProxy;
    snapshot.proxyGeneration=ctx.installedRangeProxyGeneration;
    snapshot.selectionRevision=overlay.installedRangeSelectionRevision;
    snapshot.selection=selection;
    snapshot.nodeKind=basis.proxyNodeKind ?: CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    snapshot.acceptedSequence=ctx.installedRangeObservedAckSequence;
    snapshot.acceptedVersion=ctx.installedRangeObservedAckVersion;
    return snapshot;
}

static NSArray<CJGuiInternalComposableCommandMenuItem *> *CjguiPublishedCommandSourceItems(
    CJGuiInternalSession *ctx) {
    return ctx.publishingCommandSourceScene ? ctx.publishingCommandSourceItems : ctx.composableCommandMenuItems;
}

static int64_t CjguiCommandSourceOwnerVersion(CJGuiInternalSession *ctx) {
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    if (!basis.hasReceipt || !basis.active || basis.chainClosed) return -1;
    return ctx.installedRangeObservedAckSequence ? ctx.installedRangeObservedAckVersion : basis.candidate.ownerVersion;
}

static BOOL CjguiCommandContextHasPublishedDeclaration(CJGuiInternalSession *ctx,CjguiCommandTextContext *command) {
    for (CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx)) {
        if (item.declarationToken==command.origin.declarationToken && item.enabled &&
            item.focusScope==command.focusScope && item.targetNodeId==command.origin.targetNodeId &&
            item.targetResourceId==command.origin.targetResourceId && item.targetNodeKind==command.origin.targetNodeKind)
            return YES;
    }
    return NO;
}

// Read-only proof of this admitted selection command's controlled return to A.
// No FrozenCaret/Capture call here: those callers use this predicate themselves.
static BOOL CjguiCommandContextHasPreparedSourceCustody(CJGuiInternalSession *ctx,
    CjguiCommandTextContext *command) {
    CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiCaretInputSnapshot *a=command.source;
    uint32_t state=0;uint8_t cancelled=0;
    if (!command.admitted || command.origin.completionPolicy!=0 || !command.origin.originSerial ||
        !command.origin.declarationToken || !command.pressSequence ||
        !c.candidateSceneTransfer || !c.candidateInstallReady || c.commandTextContext!=command ||
        c.transferId!=command.transferId || ctx.selectionTransferId!=c.transferId ||
        c.overlay!=o || c.window!=ctx.window || c.firstResponder!=o ||
        c.preparedSourceResponder!=o.inputHost || ctx.window.firstResponder!=c.preparedSourceResponder ||
        !CjguiInputProxyIsFirstResponder(o) ||
        !h.valid || !h.sealed || h.completed || h.purpose!=CJGUI_OWNER_HANDOFF_SELECTION_ONLY ||
        c.ownerHandoff!=h || h.transferId!=c.transferId || h.generation!=ctx.sessionGeneration ||
        h.branch!=ctx.caretInputBranch || !h.branch.valid ||
        (command.admittedHandoffId && command.admittedHandoffId!=h.identity) ||
        h.beforeVersion!=command.origin.ownerVersion || h.afterVersion!=h.beforeVersion ||
        h.afterVersion!=c.bInputBasis.candidate.ownerVersion || h.choiceRevision!=c.ownerSelectionRevision ||
        h.sourceReceiptOwnerRevision>=h.choiceRevision ||
        h.bindingEpoch!=ctx.ownedTextSessionBindingEpoch || h.contextEpoch!=a.candidate.contextEpoch ||
        h.windowToken!=a.candidate.windowInstanceToken ||
        h.initialA.candidate.nonce!=a.candidate.nonce || h.branch.result!=h.initialA ||
        c.aInstalledRangeBasis!=ctx.installedRangeBasis || c.aInstalledRangeBasis.proxy!=c.proxy ||
        c.proxy!=o.inputProxy || c.proxy!=a.proxy ||
        c.aInstalledRangeBasis.candidate.nonce!=a.candidate.nonce ||
        c.aOwnedTextSessionBindingEpoch!=command.origin.bindingEpoch ||
        c.aSceneVersion!=command.origin.capturedScene || c.aProjectionVersion!=command.sourceProjectionVersion ||
        c.aNodeId!=a.candidate.nodeId || c.aResourceId!=a.candidate.resourceId || c.aNodeKind!=a.nodeKind ||
        c.aProxyGeneration!=a.proxyGeneration || ctx.installedRangeProxyGeneration!=c.aProxyGeneration ||
        c.aSelectionRevision!=a.selectionRevision || o.installedRangeSelectionRevision!=c.aSelectionRevision ||
        !NSEqualRanges(c.aSelection,a.selection) || !NSEqualRanges(c.proxy.selectedRange,c.aSelection) ||
        ![c.proxy.textStorage isEqualToAttributedString:c.aBody] ||
        ![[c.proxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO] isEqualToData:a.body] ||
        ctx.installedRangeObservedAckSequence!=a.acceptedSequence ||
        ctx.installedRangeObservedAckVersion!=a.acceptedVersion ||
        ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent || ctx.pumpedInstalledRangeIntent ||
        !CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&state,&cancelled) || cancelled ||
        (state!=CJGUI_SELECTION_TRANSFER_PENDING && state!=CJGUI_SELECTION_TRANSFER_FINALIZING)) return NO;
    return YES;
}

// Only the exact ready candidate may rely on its still-live original A.
static BOOL CjguiPreparedHandoffHasOriginalACustody(CJGuiInternalSession *ctx,CjguiOwnerSelectionHandoff *h,CjguiSelectionTransferCapsule *c) {
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiCaretInputSnapshot *a=h.initialA;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    uint32_t state=0;uint8_t cancelled=0;
    if (!a || !basis || !o || !h.valid || !h.sealed || h.completed ||
        h.purpose!=CJGUI_OWNER_HANDOFF_BODY_MUTATION || h.rangeNonce || h.caretInputSequence || h.branch.result!=a ||
        !h.branch.valid || ctx.caretInputBranch!=h.branch ||
        ctx.ownerSelectionHandoff!=h || c!=ctx.selectionTransferCapsule ||
        c.ownerHandoff!=h || h.transferId!=c.transferId || ctx.selectionTransferId!=c.transferId ||
        !c.candidateSceneTransfer || !c.candidateInstallReady ||
        !CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&state,&cancelled) || cancelled ||
        (state!=CJGUI_SELECTION_TRANSFER_PENDING && state!=CJGUI_SELECTION_TRANSFER_FINALIZING) ||
        ctx.destroyed || !basis.active || basis.chainClosed || c.aInstalledRangeBasis!=basis ||
        c.overlay!=o || c.window!=ctx.window || c.proxy!=o.inputProxy || c.proxy!=basis.proxy || c.proxy!=a.proxy ||
        c.preparedSourceResponder!=o.inputHost || ctx.window.firstResponder!=c.preparedSourceResponder ||
        !CjguiInputProxyIsFirstResponder(o) || o.inputProxy.hasMarkedText || o.compositionTerminalInFlight ||
        basis.candidate.nonce!=a.candidate.nonce || basis.candidate.rendererSessionGeneration!=a.candidate.rendererSessionGeneration ||
        basis.candidate.windowInstanceToken!=a.candidate.windowInstanceToken || basis.candidate.contextEpoch!=a.candidate.contextEpoch ||
        basis.candidate.bindingEpoch!=a.candidate.bindingEpoch || basis.candidate.nodeId!=a.candidate.nodeId ||
        basis.candidate.resourceId!=a.candidate.resourceId || basis.candidate.sourceStartByte!=a.candidate.sourceStartByte ||
        basis.candidate.sourceEndByte!=a.candidate.sourceEndByte || basis.proxyNodeKind!=a.nodeKind ||
        c.aProxyGeneration!=a.proxyGeneration || ctx.installedRangeProxyGeneration!=a.proxyGeneration ||
        c.aSelectionRevision!=a.selectionRevision || o.installedRangeSelectionRevision!=a.selectionRevision ||
        !NSEqualRanges(c.aSelection,a.selection) || !NSEqualRanges(c.proxy.selectedRange,a.selection) ||
        ![c.proxy.textStorage isEqualToAttributedString:c.aBody] ||
        ![[c.proxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO] isEqualToData:a.body]) return NO;
    return YES;
}

static BOOL CjguiCommandContextOwnsResidentSource(CJGuiInternalSession *ctx,BOOL admitted) {
    CjguiCommandTextContext *command=ctx.commandTextContext;
    CjguiCaretInputSnapshot *source=command.source;CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    if (!command.valid || !source || command.window!=ctx.window || ctx.destroyed ||
        (admitted && (!command.activated || !command.admitted)) ||
        command.origin.sessionGeneration!=ctx.sessionGeneration ||
        command.origin.bindingEpoch!=ctx.ownedTextSessionBindingEpoch ||
        (command.wasKeyWindow && NSApp.keyWindow!=ctx.window) ||
        !basis.active || basis.chainClosed || basis.proxy!=source.proxy || o.inputProxy!=source.proxy ||
        basis.candidate.nonce!=source.candidate.nonce ||
        basis.candidate.windowInstanceToken!=source.candidate.windowInstanceToken ||
        basis.candidate.contextEpoch!=source.candidate.contextEpoch ||
        basis.candidate.bindingEpoch!=source.candidate.bindingEpoch ||
        basis.candidate.nodeId!=source.candidate.nodeId || basis.candidate.resourceId!=source.candidate.resourceId ||
        ctx.installedRangeProxyGeneration!=source.proxyGeneration ||
        o.inputProxy.hasMarkedText || o.compositionTerminalInFlight ||
        !CjguiCommandContextHasPublishedDeclaration(ctx,command)) return NO;
    if (command.capturingFocus) return YES;
    CJGuiInternalComposableSceneNode *button=[o activeFocusableNode];
    return button && button.node.nodeId==command.origin.targetNodeId &&
        button.node.resourceId==command.origin.targetResourceId && button.node.nodeKind==command.origin.targetNodeKind &&
        button.node.inputScope==command.focusScope &&
        (ctx.window.firstResponder==o || CjguiCommandContextHasPreparedSourceCustody(ctx,command)) &&
        (command.activated || (o.pressedSequence==command.pressSequence && !o.pressedCancelled));
}

static BOOL CjguiButtonKeySourceIsCurrent(CJGuiInternalSession *ctx,
    CjguiButtonKeyInterpretation *scope) {
    if(scope.completedOriginalKey)return CjguiCompletedOriginalCommandKeySourceIsCurrent(ctx,scope);
    CjguiCommandTextContext *command=scope.command;
    CjguiOwnerSelectionHandoff *h=scope.handoff;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    const char *reason="none";
    if (!scope || !ctx || scope.session!=ctx || ctx.destroyed || scope.window!=ctx.window || NSApp.keyWindow!=ctx.window ||
        scope.event.window!=ctx.window || scope.event.type!=NSEventTypeKeyDown ||
        command!=ctx.commandTextContext || !command.admitted || !command.activated ||
        command.origin.originSerial!=scope.origin.originSerial ||
        command.origin.declarationToken!=scope.origin.declarationToken ||
        command.pressSequence!=scope.pressSequence || command.origin.completionPolicy!=0 ||
        !CjguiCommandContextOwnsResidentSource(ctx,YES) ||
        h!=ctx.ownerSelectionHandoff || !h.valid || !h.sealed || h.completed ||
        h.purpose!=CJGUI_OWNER_HANDOFF_SELECTION_ONLY || h.generation!=ctx.sessionGeneration ||
        h.branch!=ctx.caretInputBranch || !h.branch.valid || h.initialA!=h.branch.result ||
        h.beforeVersion!=command.origin.ownerVersion || h.afterVersion!=h.beforeVersion ||
        h.initialA.candidate.nonce!=scope.source.candidate.nonce ||
        h.bindingEpoch!=scope.source.candidate.bindingEpoch || h.contextEpoch!=scope.source.candidate.contextEpoch ||
        h.windowToken!=scope.source.candidate.windowInstanceToken ||
        o.inputProxy!=scope.source.proxy || o.inputProxy.hasMarkedText || o.compositionTerminalInFlight ||
        (h.transferId && (ctx.selectionTransferId!=h.transferId ||
            ctx.selectionTransferCapsule.ownerHandoff!=h || ctx.selectionTransferCapsule.commandTextContext!=command)) ||
        !CjguiFrozenCaretSourceMatchesActual(ctx,scope.source) ||
        CjguiOwnerHandoffProducerPhase(ctx,h,&reason)!=CjguiOwnerProducerOriginalA) return NO;
    return YES;
}
static CjguiButtonKeyInterpretation *CjguiButtonKeySource(CJGuiInternalSession *ctx,NSEvent *event) {
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiCommandTextContext *command=ctx.commandTextContext;
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    if (!event || event.type!=NSEventTypeKeyDown || event.window!=ctx.window ||
        (event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) ||
        event.keyCode==51 || event.keyCode==117 || event.keyCode==36 || event.keyCode==76 ||
        !CjguiEventCanProduceOrdinaryTextRange(event) || ((CJGuiInternalComposableInputProxy *)o.inputProxy).buttonKeyInterpretation ||
        o.activeNodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        !command.admitted || !h.sealed || !command.origin.originSerial || !command.origin.declarationToken ||
        !command.pressSequence) return nil;
    CjguiButtonKeyInterpretation *scope=[CjguiButtonKeyInterpretation new];
    scope.session=ctx;scope.event=event;scope.command=command;scope.handoff=h;scope.source=h.initialA;scope.window=ctx.window;
    scope.origin=command.origin;scope.pressSequence=command.pressSequence;scope.previousSequence=h.branch.lastProducedSequence;
    return CjguiButtonKeySourceIsCurrent(ctx,scope) ? scope : nil;
}

static BOOL CjguiCommandContextMatchesCandidate(CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *c) {
    CjguiCommandTextContext *command=c.commandTextContext;
    return command && command==ctx.commandTextContext && command.transferId==c.transferId &&
        command.source.candidate.nodeId==c.aNodeId && command.source.candidate.resourceId==c.aResourceId &&
        command.source.nodeKind==c.aNodeKind && CjguiCommandContextOwnsResidentSource(ctx,YES);
}

static void CjguiRetireCommandTextContext(CJGuiInternalSession *ctx,const char *reason) {
    CjguiCommandTextContext *command=ctx.commandTextContext;
    if (!command) return;
    CjguiCancelOriginalCommandKeys(ctx,command,reason);
    command.valid=NO;command.admitted=NO;
    if (command.transferId && ctx.selectionTransferCapsule.commandTextContext==command)
        (void)cjgui_internal_renderer_selection_transfer_request_cancel(ctx.rendererSessionToken,command.transferId);
    ctx.commandTextContext=nil;
    if (getenv("CJGUI_TRACE_IME_PUMP")) fprintf(stderr,"CJGUI_COMMAND_CONTEXT_RETIRED serial=%llu reason=%s wrote_owner=false\n",
        (unsigned long long)command.origin.originSerial,reason ?: "retired");
}

static void CjguiRecordCommandFirstFailure(CJGuiInternalSession *ctx,uint64_t target,
    const char *stage,const char *branch,BOOL commandSource,BOOL prefixSource) {
    const char *configured=getenv("CJGUI_COMMAND_CONTEXT_TRACE_TARGET");
    if (!configured || !target || strtoull(configured,NULL,10)!=target || ctx.commandTraceFirstFailureRecorded) return;
    ctx.commandTraceFirstFailureRecorded=YES;
    CjguiCommandTextContext *command=ctx.commandTextContext;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    CJGuiInternalComposableSceneNode *focused=[o activeFocusableNode];
    fprintf(stderr,"CJGUI_COMMAND_CONTEXT_FIRST_FAILURE stage=%s branch=%s target=%llu press=%llu serial=%llu token=%llu command_valid=%d capturing_focus=%d activated=%d admitted=%d command_source=%d prefix_source=%d focused_node=%llu focused_kind=%u focused_scope=%llu first_responder_proxy=%d basis_active=%d basis_closed=%d basis_nonce=%llu source_nonce=%llu binding=%llu source_binding=%llu owner=%lld receipt_owner=%lld marked=%d wrote_owner=false\n",
        stage,branch,(unsigned long long)target,(unsigned long long)ctx.commandTraceAttemptPress,
        (unsigned long long)command.origin.originSerial,(unsigned long long)command.origin.declarationToken,
        command.valid,command.capturingFocus,command.activated,command.admitted,commandSource,prefixSource,
        (unsigned long long)focused.node.nodeId,focused.node.nodeKind,(unsigned long long)focused.node.inputScope,
        CjguiInputProxyIsFirstResponder(o),basis.active,basis.chainClosed,
        (unsigned long long)basis.candidate.nonce,(unsigned long long)command.source.candidate.nonce,
        (unsigned long long)ctx.ownedTextSessionBindingEpoch,(unsigned long long)command.origin.bindingEpoch,
        (long long)ctx.installedRangeObservedAckVersion,(long long)ctx.selectionReceiptOwnerVersion,o.inputProxy.hasMarkedText);
}

static void CjguiCaptureDeclaredCommandTextContext(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *button,uint64_t pressSequence,CjguiCommandProducerDomain domain,const char *stage,const char *replacementReason) {
    ctx.commandTraceAttemptTarget=button.node.nodeId;ctx.commandTraceAttemptPress=pressSequence;
    CjguiRetireCommandTextContext(ctx,replacementReason);
    CjguiCaretInputSnapshot *source=CjguiCaptureCaretInputSnapshot(ctx);
    if (!source || !pressSequence || ctx.nextCommandOriginSerial==UINT64_MAX ||
        ctx.composableSceneOverlay.inputProxy.hasMarkedText) {
        CjguiRecordCommandFirstFailure(ctx,button.node.nodeId,stage,
            !source ? "actual_source_unavailable" : !pressSequence ? "press_sequence" :
            ctx.nextCommandOriginSerial==UINT64_MAX ? "origin_serial_capacity" : "marked_text",NO,NO);return;
    }
    CJGuiInternalComposableSceneNode *focused=[ctx.composableSceneOverlay activeFocusableNode];
    if (!focused) { CjguiRecordCommandFirstFailure(ctx,button.node.nodeId,stage,"focused_node_unavailable",NO,NO);return; }
    CJGuiInternalComposableCommandMenuItem *declaration=nil;
    for (CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx)) {
        if (!item.enabled || !item.declarationToken || item.focusScope!=focused.node.inputScope ||
            item.focusScope!=button.node.inputScope || item.targetNodeId!=button.node.nodeId ||
            item.targetResourceId!=button.node.resourceId || item.targetNodeKind!=button.node.nodeKind) continue;
        if (declaration) { CjguiRecordCommandFirstFailure(ctx,button.node.nodeId,stage,"declaration_ambiguous",NO,NO);return; }declaration=item;
    }
    if (!declaration) { CjguiRecordCommandFirstFailure(ctx,button.node.nodeId,stage,"same_scope_declaration_unavailable",NO,NO);return; }
    CjguiCommandTextContext *command=[CjguiCommandTextContext new];command.valid=YES;command.capturingFocus=YES;
    command.source=source;command.window=ctx.window;command.wasKeyWindow=ctx.window.isKeyWindow;
    command.pressSequence=pressSequence;command.producerDomain=domain;command.focusScope=focused.node.inputScope;
    command.sourceProjectionVersion=ctx.composableSceneOverlay.activeProjectionVersion;
    command.cutoffRange=ctx.installedRangeLocalTailSequence;
    command.cutoffCaret=ctx.caretInputBranch.lastProducedSequence;
    command.origin=(CjguiInternalCommandSource){
        .originSerial=++ctx.nextCommandOriginSerial,.sessionGeneration=ctx.sessionGeneration,
        .capturedScene=ctx.publishingCommandSourceScene ?: ctx.composableSceneVersion,
        .declarationToken=declaration.declarationToken,.targetNodeId=button.node.nodeId,
        .targetResourceId=button.node.resourceId,.targetNodeKind=button.node.nodeKind,.isValid=1,
        .focusedNodeId=focused.node.nodeId,.focusedResourceId=focused.node.resourceId,
        .focusedNodeKind=focused.node.nodeKind,.originEventKind=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE,
        .bindingEpoch=ctx.ownedTextSessionBindingEpoch,.ownerVersion=CjguiCommandSourceOwnerVersion(ctx),
        .completionPolicy=declaration.completionPolicy,
    };
    ctx.commandTextContext=command;
}

static void CjguiCaptureButtonCommandContext(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *button,uint64_t pressSequence) {
    CjguiCaptureDeclaredCommandTextContext(ctx,button,pressSequence,CjguiCommandProducerPhysicalPress,"DOWN","new_command_DOWN");
}

// The two scalar namespaces may contain the same number. The actual producer
// domain and this original queued object choose one branch; never try the other
// domain after a mismatch, nor consume the one-shot transported prefix again.
static uint64_t CjguiCommandActionSequenceForOriginalQueued(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued,CjguiCommandTextContext *command) {
    if (!queued || !command || command != ctx.commandTextContext ||
        queued.commandTextContext != command || !command.valid || !command.activated ||
        queued.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE ||
        queued.commandCaretSource != command.source || queued.commandFocusScope != command.focusScope ||
        queued.commandSourceWasKeyWindow != command.wasKeyWindow) return 0;
    CjguiInternalCommandSource a=queued.commandSource,b=command.origin;
    if (a.isValid!=1 || b.isValid!=1 || !a.originSerial || a.originSerial!=b.originSerial ||
        a.declarationToken!=b.declarationToken || a.sessionGeneration!=ctx.sessionGeneration ||
        a.sessionGeneration!=b.sessionGeneration || a.capturedScene!=b.capturedScene ||
        a.targetNodeId!=b.targetNodeId || a.targetResourceId!=b.targetResourceId || a.targetNodeKind!=b.targetNodeKind ||
        a.focusedNodeId!=b.focusedNodeId || a.focusedResourceId!=b.focusedResourceId ||
        a.focusedNodeKind!=b.focusedNodeKind || a.bindingEpoch!=b.bindingEpoch ||
        a.originEventKind!=b.originEventKind || a.completionPolicy!=b.completionPolicy ||
        a.ownerVersion!=b.ownerVersion || queued.nodeId!=a.targetNodeId ||
        queued.resourceId!=a.targetResourceId || queued.nodeKind!=a.targetNodeKind ||
        queued.projectionVersion!=a.capturedScene) return 0;
    CjguiInternalActivationPrefix p=queued.activationPrefix;
    if (command.producerDomain==CjguiCommandProducerPhysicalPress) {
        if (p.nonce && p.secondKind!=45u) return 0;
        return queued.bindingEpoch && queued.bindingEpoch==command.pressSequence ? queued.bindingEpoch : 0;
    }
    if (command.producerDomain!=CjguiCommandProducerActualAXPair || queued.bindingEpoch) return 0;
    CjguiInternalActivationPrefix frozen=command.actualActivationPrefix;
    if (!p.nonce || p.nonce!=command.pressSequence || p.nonce!=frozen.nonce ||
        p.sessionGeneration!=ctx.sessionGeneration || p.sessionGeneration!=frozen.sessionGeneration ||
        p.sceneVersion!=queued.projectionVersion || p.sceneVersion!=b.capturedScene || p.sceneVersion!=frozen.sceneVersion ||
        p.nodeId!=b.targetNodeId || p.nodeId!=frozen.nodeId || p.resourceId!=b.targetResourceId ||
        p.resourceId!=frozen.resourceId || p.nodeKind!=b.targetNodeKind || p.nodeKind!=frozen.nodeKind ||
        !p.bindingEpoch || p.bindingEpoch!=ctx.ownedTextSessionBindingEpoch || p.bindingEpoch!=b.bindingEpoch ||
        p.bindingEpoch!=frozen.bindingEpoch || p.memberCount!=2 || p.memberCount!=frozen.memberCount ||
        p.ordinal!=2 || p.ordinal!=frozen.ordinal || p.secondKind!=27 || p.secondKind!=frozen.secondKind ||
        p.memberKind!=27 || p.memberKind!=frozen.memberKind) return 0;
    return p.nonce;
}

static uint64_t CjguiOriginalCommandActionSequence(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued,CjguiCommandTextContext *command) {
    return queued==ctx.pumpedCommandInteraction
        ? CjguiCommandActionSequenceForOriginalQueued(ctx,queued,command) : 0;
}

static BOOL CjguiOriginalCommandSnapshotsEqual(CjguiCaretInputSnapshot *a,CjguiCaretInputSnapshot *b) {
    if(!a || !b)return NO;
    CjguiInternalInstalledRangeCandidate x=a.candidate,y=b.candidate;
    return x.nonce==y.nonce && x.rendererSessionGeneration==y.rendererSessionGeneration &&
        x.windowInstanceToken==y.windowInstanceToken && x.contextEpoch==y.contextEpoch &&
        x.bindingEpoch==y.bindingEpoch && x.ownerVersion==y.ownerVersion && x.nodeId==y.nodeId &&
        x.resourceId==y.resourceId && x.sourceStartByte==y.sourceStartByte && x.sourceEndByte==y.sourceEndByte &&
        a.proxy==b.proxy && a.proxyGeneration==b.proxyGeneration && a.nodeKind==b.nodeKind &&
        a.selectionRevision==b.selectionRevision && a.acceptedVersion==b.acceptedVersion &&
        NSEqualRanges(a.selection,b.selection) && [a.body isEqualToData:b.body];
}

static BOOL CjguiSameOriginalKeyRoot(CjguiOriginalCommandKey *a,CjguiOriginalCommandKey *b) {
    if(a.dependency==CjguiOriginalKeyPointerPresentation || b.dependency==CjguiOriginalKeyPointerPresentation)
        return a && b && a.dependency==b.dependency && a.presentationEpisode &&
            a.presentationEpisode==b.presentationEpisode && a.presentationPredecessor &&
            a.presentationPredecessor==b.presentationPredecessor;
    if(a.dependency==CjguiOriginalKeySourceComposition || b.dependency==CjguiOriginalKeySourceComposition)
        return a.sourceCompositionCommit && a.sourceCompositionCommit==b.sourceCompositionCommit;
    if(a.dependency==CjguiOriginalKeyOwnerEdit || b.dependency==CjguiOriginalKeyOwnerEdit)
        return a.dependency==b.dependency && a.handoff && a.handoff==b.handoff;
    if(a.dependency==CjguiOriginalKeyPointerMove || b.dependency==CjguiOriginalKeyPointerMove)
        return a && b && a.dependency==b.dependency && a.pointerTerminal==b.pointerTerminal &&
            a.pointerPredecessor==b.pointerPredecessor && a.pointerPredecessorSequence==b.pointerPredecessorSequence &&
            a.originalA==b.originalA && a.branch==b.branch && a.window==b.window &&
            a.origin.sessionGeneration==b.origin.sessionGeneration;
    if(a.dependency==CjguiOriginalKeyPointerEnd || b.dependency==CjguiOriginalKeyPointerEnd)
        return a && b && a.dependency==b.dependency && a.pointerTerminal==b.pointerTerminal &&
            a.originalA==b.originalA && a.branch==b.branch && a.window==b.window &&
            a.origin.sessionGeneration==b.origin.sessionGeneration;
    return a && b && a.dependency==b.dependency && a.command==b.command && a.activation==b.activation && a.originalA==b.originalA &&
        a.window==b.window && a.origin.sessionGeneration==b.origin.sessionGeneration &&
        a.origin.originSerial==b.origin.originSerial && a.origin.declarationToken==b.origin.declarationToken &&
        a.domain==b.domain && a.actionSequence==b.actionSequence && a.branch==b.branch;
}
static void CjguiAssignSourceCompositionKey(CjguiOriginalCommandKey *input,CjguiSourceCompositionCommit *commit) {
    input.dependency=CjguiOriginalKeySourceComposition;
    input.pointerTerminal=nil;input.pointerHistorySource=nil;input.publicationB=nil;
    input.originalA=commit.before;input.sourceCompositionCommit=commit;
    input.handoff=commit.handoff;input.branch=commit.handoff.branch;
    input.completedHandoff=nil;input.completedB=nil;
}

static void CjguiEnrolOriginalKeysAfterProducts(CJGuiInternalSession *ctx,
    NSArray<CJGuiInternalQueuedInteraction *> *produced,CjguiOriginalCommandKey *original) {
    for(CJGuiInternalQueuedInteraction *q in produced) {
        CjguiPointerPresentationEpisode *episode=ctx.pointerPresentationEpisode;
        CjguiPointerTerminalCustody *pointer=episode.pointer;
        if(q==episode.presentationTerminal && pointer && original.phase==1 && original.pointerTerminal==pointer &&
            original.pointerPredecessor==pointer.markedMove) {
            for(NSUInteger i=produced.count;i<ctx.pendingInteractions.count;i++) {
                CjguiOriginalCommandKey *next=ctx.pendingInteractions[i].originalCommandKey;
                if(!next || next.phase || next.refusalReason || next.declaration ||
                    next.dependency!=CjguiOriginalKeyPointerMove || next.pointerTerminal!=pointer ||
                    next.pointerPredecessor!=pointer.markedMove ||
                    next.pointerPredecessorSequence!=pointer.markedMoveSequence)break;
                next.dependency=CjguiOriginalKeyPointerPresentation;
                next.presentationPredecessor=q;next.presentationEpisode=episode;
                next.originalA=nil;next.branch=nil;next.completedB=nil;next.publicationB=nil;
            }
        }
        if(q==episode.presentationTerminal && original.phase==1 &&
            original.dependency==CjguiOriginalKeyPointerPresentation && original.presentationEpisode!=episode) {
            for(NSUInteger i=produced.count;i<ctx.pendingInteractions.count;i++) {
                CjguiOriginalCommandKey *next=ctx.pendingInteractions[i].originalCommandKey;
                if(!next || next.phase || next.refusalReason ||
                    next.dependency!=CjguiOriginalKeyPointerPresentation || next.pointerTerminal!=original.pointerTerminal ||
                    next.presentationEpisode!=original.presentationEpisode ||
                    next.presentationPredecessor!=original.presentationPredecessor)break;
                next.presentationEpisode=episode;next.presentationPredecessor=q;next.pointerTerminal=pointer;
                next.originalA=nil;next.branch=nil;next.completedB=nil;next.publicationB=nil;
                next.completedHandoff=nil;next.waitingRange=nil;next.waitingHandoff=nil;
            }
        }
        CjguiSourceCompositionCommit *commit=q.sourceCompositionCommit;
        if (commit && commit.valid && original && original.phase==1 && commit.producer==original &&
            commit==ctx.sourceCompositionContinuation && commit.terminal==q) {
            NSUInteger next=produced.count;
            while(next<ctx.pendingInteractions.count) {
                CjguiOriginalCommandKey *input=ctx.pendingInteractions[next++].originalCommandKey;
                if(!input || input.phase!=0 || input.refusalReason || input.declaration ||
                    input.waitingRange || input.waitingHandoff)break;
                if(input.sourceCompositionCommit==commit)continue;
                if(!CjguiSameOriginalKeyRoot(input,original))break;
                CjguiAssignSourceCompositionKey(input,commit);
            }
            if(original.sourceCompositionCommit)
                CjguiRetireSourceCompositionCommit(ctx,original.sourceCompositionCommit,"source_composition_prefix_advanced");
        }
        CjguiInstalledRangeIntentState *state=q.installedRangeIntent;
        CjguiOriginalCommandKey *producer=state.custodyProducer;
        if(!producer || !state.custodySource || producer.phase!=1 || state.caretInputBranch!=producer.branch)continue;
        for(CJGuiInternalQueuedInteraction *later in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=later.originalCommandKey;
            if(input.phase==0 && !input.refusalReason && CjguiSameOriginalKeyRoot(input,producer) &&
                input.completedB==producer.completedB && !input.waitingRange && !input.waitingHandoff)
                input.waitingRange=state;
        }
    }
}
static BOOL CjguiOriginalKeyHasRangeHop(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    CjguiOwnerSelectionHandoff *h) {
    CjguiInstalledRangeIntentState *state=input.waitingRange;
    CjguiInternalInstalledRangeIntent v=state.value;
    CjguiCaretInputSnapshot *source=state.custodySource,*ack=state.custodyAck,*a=h.initialA;
    return state && state.settled && state.custodyProducer.phase==2 &&
        CjguiSameOriginalKeyRoot(input,state.custodyProducer) && input.waitingHandoff==h &&
        h.valid && h.sealed && h.branch==input.branch && state.caretInputBranch==input.branch &&
        ctx.caretInputBranch==input.branch && h.generation==input.origin.sessionGeneration &&
        h.generation==ctx.sessionGeneration && h.windowToken==v.windowInstanceToken && h.contextEpoch==v.contextEpoch &&
        h.rangeNonce==v.nonce && h.cutoffRange==v.seq && h.bindingEpoch==v.bindingEpoch &&
        h.beforeVersion==source.acceptedVersion && source.acceptedVersion==v.observedAckVersion &&
        h.afterVersion==ack.acceptedVersion && ack.acceptedSequence==v.seq && source.acceptedSequence==v.previousSeq &&
        v.seq>v.previousSeq && v.proxyGeneration==source.proxyGeneration &&
        source.candidate.nonce==v.nonce && source.candidate.bindingEpoch==v.bindingEpoch &&
        source.candidate.windowInstanceToken==v.windowInstanceToken && source.candidate.contextEpoch==v.contextEpoch &&
        source.candidate.nodeId==v.nodeId && source.candidate.resourceId==v.resourceId &&
        [source.body isEqualToData:state.preBody] && [ack.body isEqualToData:state.postBody] &&
        a && a.candidate.nonce==v.nonce && a.candidate.bindingEpoch==v.bindingEpoch &&
        a.candidate.windowInstanceToken==v.windowInstanceToken && a.candidate.contextEpoch==v.contextEpoch &&
        a.proxy==ack.proxy && a.proxyGeneration==ack.proxyGeneration && a.nodeKind==ack.nodeKind &&
        a.selectionRevision==ack.selectionRevision && NSEqualRanges(a.selection,ack.selection) &&
        [a.body isEqualToData:state.postBody];
}

static BOOL CjguiPresentationCompositionClientIsCurrent(CJGuiInternalSession *ctx,
    CjguiPresentationCompositionSource *source) {
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    // The same host carries the system input context across an actual B install.
    // The inactive NSTextView used at the start may be replaced by that install.
    return source && source.window && source.window==ctx.window && source.host &&
        source.host==overlay.inputHost &&
        source.selection.candidate.rendererSessionGeneration==ctx.sessionGeneration &&
        CjguiInputProxyIsFirstResponder(overlay);
}

static BOOL CjguiPresentationEpisodeClientIsCurrent(CJGuiInternalSession *ctx,
    CjguiPointerPresentationEpisode *episode) {
    if(episode.pointer)
        return episode.pointer.window==ctx.window && episode.pointer.generation==ctx.sessionGeneration;
    return CjguiPresentationCompositionClientIsCurrent(ctx,episode.directSource);
}

static BOOL CjguiOriginalKeyAwaitsPresentationCommit(CJGuiInternalSession *ctx, CjguiOriginalCommandKey *input) {
    CjguiPointerPresentationEpisode *episode = input.presentationEpisode;
    CjguiPointerTerminalCustody *pointer = episode.pointer;
    return input.event && input.dependency == CjguiOriginalKeyPointerPresentation &&
        input.phase == 0 && !input.refusalReason && !input.declaration && !input.completedB &&
        episode && episode == ctx.pointerPresentationEpisode && episode.presentationTerminal &&
        input.presentationPredecessor == episode.presentationTerminal && input.pointerTerminal == pointer &&
        !episode.presentationReady && !episode.presentationRefused && !ctx.destroyed && !ctx.closeRequested &&
        CjguiPresentationEpisodeClientIsCurrent(ctx,episode) &&
        input.window == ctx.window && input.origin.sessionGeneration == ctx.sessionGeneration && NSApp.keyWindow == ctx.window;
}

static BOOL CjguiOriginalCommandDeclarationLive(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input) {
    if(input.dependency==CjguiOriginalKeyPointerPresentation)
        return !input.declaration && input.presentationEpisode && input.presentationEpisode==ctx.pointerPresentationEpisode &&
            input.presentationPredecessor==input.presentationEpisode.presentationTerminal &&
            input.presentationEpisode.presentationReady && !input.presentationEpisode.presentationRefused &&
            CjguiPresentationEpisodeClientIsCurrent(ctx,input.presentationEpisode);
    if (input.dependency==CjguiOriginalKeyPointerMove)
        return !input.declaration && input.pointerTerminal==ctx.pointerTerminalCustody;
    if (input.dependency==CjguiOriginalKeySourceComposition)
        return !input.declaration && input.sourceCompositionCommit.valid;
    if (input.dependency==CjguiOriginalKeyPointerEnd) {
        if (!input.pointerTerminal || input.pointerTerminal.refusalReason) return NO;
        if (!input.declaration) return YES;
        if (input.completedB && !input.publicationB) return NO;
    }
    CJGuiInternalComposableCommandMenuItem *a=input.declaration;
    if(input.dependency==CjguiOriginalKeyOwnerEdit && !a)return input.publicationB!=nil;
    for(CJGuiInternalComposableCommandMenuItem *b in CjguiPublishedCommandSourceItems(ctx)) {
        // A real B can republish the same semantic declaration with its new
        // binding token. Revocation/disable/retarget/scope changes cannot.
        if(a && b.declarationToken==(input.publicationB ? input.declarationAtCompletedB : input.origin.declarationToken) &&
            b.enabled && a.completionPolicy==b.completionPolicy && a.focusScope==b.focusScope &&
            a.targetNodeId==b.targetNodeId && a.targetResourceId==b.targetResourceId &&
            a.targetNodeKind==b.targetNodeKind && [a.commandId isEqualToString:b.commandId] &&
            [a.shortcut isEqualToString:b.shortcut])return YES;
    }
    return NO;
}

static void CjguiCertifyOriginalCommandDeclarationAtB(CJGuiInternalSession *ctx,
    CjguiOriginalCommandKey *input,CjguiCaretInputSnapshot *actual) {
    if((input.dependency==CjguiOriginalKeyPointerEnd || input.dependency==CjguiOriginalKeyPointerMove ||
        input.dependency==CjguiOriginalKeyPointerPresentation || input.dependency==CjguiOriginalKeySourceComposition) &&
        !input.declaration) {input.publicationB=actual;return;}
    if(input.dependency==CjguiOriginalKeyOwnerEdit && !input.declaration) {input.publicationB=actual;return;}
    input.declarationAtCompletedB=0;
    if(!actual || ctx.composableCommandMenuVersion!=actual.candidate.installedSceneVersion)return;
    CJGuiInternalComposableCommandMenuItem *a=input.declaration;
    for(CJGuiInternalComposableCommandMenuItem *b in CjguiPublishedCommandSourceItems(ctx))
        if(a && b.enabled && a.completionPolicy==b.completionPolicy && a.focusScope==b.focusScope &&
            a.targetNodeId==b.targetNodeId && a.targetResourceId==b.targetResourceId &&
            a.targetNodeKind==b.targetNodeKind && [a.commandId isEqualToString:b.commandId] &&
            [a.shortcut isEqualToString:b.shortcut]) {
            input.declarationAtCompletedB=b.declarationToken;input.publicationB=actual;return;
        }
    input.refusalReason=@"original_declaration_absent_at_actual_B";
}

static BOOL CjguiCompletedOriginalPointerOwnsSource(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    CjguiCaretInputSnapshot *source) {
    CjguiPointerTerminalCustody *terminal=input.pointerTerminal;
    if (input.dependency==CjguiOriginalKeyPointerMove) {
        return ctx && terminal==ctx.pointerTerminalCustody && input.pointerPredecessor &&
            input.pointerPredecessorSequence==input.pointerPredecessor.pointerStreamLastSequence &&
            input.event.window==ctx.window && input.window==ctx.window && terminal.window==ctx.window &&
            NSApp.keyWindow==ctx.window && terminal.generation==ctx.sessionGeneration &&
            input.origin.sessionGeneration==ctx.sessionGeneration && !ctx.destroyed && !input.waitingHandoff &&
            input.completedB && (!input.completedHandoff || (input.completedHandoff.completed &&
                input.completedHandoff.installedBCommitted && input.completedB==input.completedHandoff.installedB)) &&
            input.branch.valid && ctx.caretInputBranch==input.branch && input.originalA==input.branch.origin &&
            source==input.branch.result && CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay);
    }
    return ctx && input.dependency==CjguiOriginalKeyPointerEnd && terminal==ctx.pointerTerminalCustody &&
        terminal.completed && !terminal.refusalReason && input.event.window==ctx.window && input.window==ctx.window &&
        terminal.window==ctx.window && NSApp.keyWindow==ctx.window &&
        terminal.generation==ctx.sessionGeneration && input.origin.sessionGeneration==ctx.sessionGeneration &&
        !ctx.destroyed && !input.waitingHandoff &&
        input.completedB && (input.completedHandoff ? (input.completedHandoff.completed &&
            input.completedHandoff.installedBCommitted && input.completedB==input.completedHandoff.installedB) :
            input.completedB==terminal.actualB) &&
        input.branch==terminal.branch && input.branch.valid && ctx.caretInputBranch==input.branch &&
        input.originalA==input.branch.origin && source==input.branch.result &&
        CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay);
}

static BOOL CjguiOriginalMarkedSpanMatches(CJGuiInternalComposableInputProxy *proxy,CjguiCaretInputSnapshot *source) {
    NSRange baseSelection=proxy.compositionBaseSelection;
    NSRange marked=proxy.markedRange, selected=proxy.selectedRange;
    NSString *base=proxy.compositionBaseString, *live=proxy.string;
    if (!NSEqualRanges(baseSelection,source.selection) || NSMaxRange(baseSelection)>base.length ||
        marked.location!=baseSelection.location || NSMaxRange(marked)>live.length ||
        selected.location<marked.location || NSMaxRange(selected)>NSMaxRange(marked) ||
        live.length-NSMaxRange(marked)!=base.length-NSMaxRange(baseSelection)) return NO;
    NSRange prefix=NSMakeRange(0,marked.location);
    NSRange suffix=NSMakeRange(NSMaxRange(marked),live.length-NSMaxRange(marked));
    return [live compare:[base substringWithRange:prefix] options:NSLiteralSearch range:prefix]==NSOrderedSame &&
        [live compare:[base substringFromIndex:NSMaxRange(baseSelection)]
            options:NSLiteralSearch range:suffix]==NSOrderedSame;
}

static CjguiPresentationCompositionSource *CjguiDirectPresentationSourceForTerminal(CJGuiInternalSession *ctx,
    CJGuiInternalComposableInputProxy *proxy,CJGuiInternalQueuedInteraction *terminal) {
    CjguiPresentationCompositionSource *source=proxy.presentationCompositionSource;
    CjguiCaretInputSnapshot *before=source.selection;
    if(!terminal || terminal.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || !proxy.isEditable ||
        !proxy.compositionSessionOwned || proxy.hasMarkedText ||
        !CjguiPresentationCompositionClientIsCurrent(ctx,source) ||
        before.proxy!=proxy || !CjguiCaretSnapshotAuthorityMatchesActual(ctx,before) || !ctx.window.isKeyWindow ||
        before.candidate.nonce!=ctx.selectionReceiptTransferId ||
        before.acceptedVersion!=ctx.selectionReceiptOwnerVersion ||
        before.candidate.bindingEpoch!=terminal.bindingEpoch || before.candidate.nodeId!=terminal.nodeId ||
        before.candidate.resourceId!=terminal.resourceId || before.nodeKind!=terminal.nodeKind ||
        !NSEqualRanges(proxy.compositionBaseSelection,before.selection))return nil;
    NSString *base=proxy.compositionBaseString;
    NSString *insert=terminal.formText;
    NSRange choice=before.selection;
    if(!base || !insert || choice.location>base.length || choice.length>base.length-choice.location ||
        !NSEqualRanges(proxy.selectedRange,NSMakeRange(choice.location+insert.length,0)) ||
        ![[base stringByReplacingCharactersInRange:choice withString:insert] isEqualToString:proxy.string])return nil;
    return source;
}

static BOOL CjguiOriginalPointerMarkedSourceIsCurrent(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    CjguiCaretInputSnapshot *source) {
    CjguiPointerTerminalCustody *terminal=input.pointerTerminal;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CJGuiInternalComposableInputProxy *proxy=(CJGuiInternalComposableInputProxy *)o.inputProxy;
    NSEvent *event=input.event;
    if (!terminal.markedCompositionId || terminal.markedSource!=source || terminal.markedHost!=o.inputHost ||
        !terminal.markedBase || terminal.markedBase!=proxy.compositionBaseString || input.declaration ||
        (event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) ||
        (event.type!=NSEventTypeKeyUp &&
         (event.type!=NSEventTypeKeyDown || (!CjguiEventCanProduceOrdinaryTextRange(event) &&
           !CjguiPlainCaretArrowIntent(event) && event.keyCode!=53))) ||
        !proxy.hasMarkedText || !proxy.compositionSessionOwned || o.compositionTerminalInFlight ||
        proxy.compositionSessionId!=terminal.markedCompositionId ||
        proxy.compositionSessionEpoch!=source.candidate.bindingEpoch ||
        proxy.compositionSessionNodeId!=source.candidate.nodeId ||
        proxy.compositionSessionResourceId!=source.candidate.resourceId ||
        proxy.compositionSessionNodeKind!=source.nodeKind ||
        !CjguiCompletedOriginalPointerOwnsSource(ctx,input,source) ||
        !CjguiCaretSnapshotAuthorityMatchesActual(ctx,source)) return NO;
    return CjguiOriginalMarkedSpanMatches(proxy,source);
}

static BOOL CjguiOriginalPresentationMarkedSourceIsCurrent(CJGuiInternalSession *ctx,
    CjguiOriginalCommandKey *input,CjguiCaretInputSnapshot *source) {
    CjguiPointerTerminalCustody *t=input.pointerTerminal;
    CjguiPointerPresentationEpisode *episode=input.presentationEpisode;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CJGuiInternalComposableInputProxy *proxy=(id)o.inputProxy;
    CjguiPresentationCompositionSource *direct=proxy.presentationCompositionSource;
    BOOL exactMarkedSource=(t && t.window==ctx.window && t.generation==ctx.sessionGeneration &&
        t.markedCompositionId==proxy.compositionSessionId && t.markedSource==source &&
        t.markedHost==o.inputHost && t.markedBase && t.markedBase==proxy.compositionBaseString) ||
        (CjguiPresentationCompositionClientIsCurrent(ctx,direct) &&
         CjguiOriginalCommandSnapshotsEqual(direct.selection,source));
    return input.dependency==CjguiOriginalKeyPointerPresentation &&
        episode && episode==ctx.pointerPresentationEpisode && input.presentationPredecessor==episode.presentationTerminal &&
        episode.presentationReady && !episode.presentationRefused && episode.pointer==t &&
        exactMarkedSource && proxy.hasMarkedText &&
        proxy.compositionSessionOwned && !o.compositionTerminalInFlight &&
        proxy.compositionSessionEpoch==source.candidate.bindingEpoch &&
        proxy.compositionSessionNodeId==source.candidate.nodeId &&
        proxy.compositionSessionResourceId==source.candidate.resourceId &&
        proxy.compositionSessionNodeKind==source.nodeKind && input.branch.valid &&
        input.branch==ctx.caretInputBranch && input.branch.result==source &&
        CjguiCaretSnapshotAuthorityMatchesActual(ctx,source) && CjguiOriginalMarkedSpanMatches(proxy,source);
}

static BOOL CjguiSourceCompositionKeyOwnsActualSource(CJGuiInternalSession *ctx,
    CjguiOriginalCommandKey *input,CjguiCaretInputSnapshot *source) {
    CjguiSourceCompositionCommit *commit=input.sourceCompositionCommit;
    return commit.valid && commit.ready && commit==ctx.sourceCompositionContinuation &&
        commit.choiceEpoch==ctx.sourceCompositionChoiceEpoch && !ctx.destroyed && !ctx.closeRequested &&
        input.origin.sessionGeneration==ctx.sessionGeneration && commit.window==ctx.window &&
        input.window==ctx.window && input.event.window==ctx.window && ctx.window.isKeyWindow &&
        commit.host==ctx.composableSceneOverlay.inputHost && CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) &&
        input.branch.valid && ctx.caretInputBranch==input.branch && source && input.branch.result==source &&
        input.completedB && !input.waitingHandoff &&
        (input.completedHandoff ? (input.completedHandoff.completed && input.completedHandoff.installedBCommitted &&
            input.completedB==input.completedHandoff.installedB) : !commit.handoff) &&
        source.candidate.bindingEpoch==ctx.ownedTextSessionBindingEpoch;
}

static BOOL CjguiOriginalSourceCompositionIsMarked(CJGuiInternalSession *ctx,
    CjguiOriginalCommandKey *input,CjguiCaretInputSnapshot *source) {
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    CJGuiInternalComposableInputProxy *proxy=(id)overlay.inputProxy;
    NSRange marked=proxy.markedRange, selected=proxy.selectedRange;
    // This proxy captured the actual, unmarked source before its first
    // mutation. Recheck its authority and live marked range, not a copy of
    // the source text on every continuation key.
    return proxy.compositionPredecessor==input.sourceCompositionCommit &&
        proxy.compositionSourceBefore==source && proxy.hasMarkedText && proxy.compositionSessionOwned &&
        !overlay.compositionTerminalInFlight && proxy.compositionSourceBasis==ctx.installedRangeBasis &&
        proxy.compositionSourceChoiceEpoch==ctx.sourceCompositionChoiceEpoch &&
        proxy.compositionSessionEpoch==source.candidate.bindingEpoch &&
        CjguiCaretSnapshotAuthorityMatchesActual(ctx,source) &&
        marked.location==source.selection.location && selected.location>=marked.location &&
        NSMaxRange(selected)<=NSMaxRange(marked);
}

static BOOL CjguiOriginalKeyMatchesCurrentSource(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    CjguiCaretInputSnapshot *source) {
    if (input.dependency==CjguiOriginalKeySourceComposition)
        return CjguiSourceCompositionKeyOwnsActualSource(ctx,input,source) &&
            (CjguiCaretSnapshotMatchesActual(ctx,source) || CjguiOriginalSourceCompositionIsMarked(ctx,input,source));
    if(input.dependency==CjguiOriginalKeyPointerPresentation &&
        CjguiOriginalPresentationMarkedSourceIsCurrent(ctx,input,source))return YES;
    return CjguiCaretSnapshotMatchesActual(ctx,source) ||
        CjguiOriginalPointerMarkedSourceIsCurrent(ctx,input,source);
}

static BOOL CjguiCompletedOriginalPointerSourceIsCurrent(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    NSEvent *event,CjguiOwnerSelectionHandoff *handoff,CjguiCaretInputSnapshot *source) {
    return input.phase==1 && ctx.interpretingOriginalCommandKey==input && input.event==event &&
        (!input.completedHandoff || handoff==input.completedHandoff) &&
        CjguiCompletedOriginalPointerOwnsSource(ctx,input,source) &&
        CjguiOriginalKeyMatchesCurrentSource(ctx,input,source);
}

static BOOL CjguiCompletedOriginalCommandKeySourceIsCurrent(CJGuiInternalSession *ctx,CjguiButtonKeyInterpretation *scope) {
    CjguiOriginalCommandKey *input=scope.completedOriginalKey;
    if(input.dependency==CjguiOriginalKeyPointerPresentation)
        return input.phase==1 && ctx.interpretingOriginalCommandKey==input && scope.event==input.event &&
            CjguiOriginalCommandDeclarationLive(ctx,input) &&
            CjguiOriginalKeyMatchesCurrentSource(ctx,input,scope.source);
    if(input.dependency==CjguiOriginalKeyPointerEnd || input.dependency==CjguiOriginalKeyPointerMove)
        return CjguiCompletedOriginalPointerSourceIsCurrent(ctx,input,scope.event,scope.handoff,scope.source);
    if(input.dependency==CjguiOriginalKeySourceComposition)
        return input.phase==1 && ctx.interpretingOriginalCommandKey==input && scope.event==input.event &&
            CjguiOriginalKeyMatchesCurrentSource(ctx,input,scope.source);
    return ctx && input && ctx.interpretingOriginalCommandKey==input && input.phase==1 &&
        scope.event==input.event && scope.window==ctx.window && scope.event.window==ctx.window &&
        NSApp.keyWindow==ctx.window && CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) &&
        !ctx.destroyed && input.origin.sessionGeneration==ctx.sessionGeneration &&
        scope.command==input.command && scope.origin.originSerial==input.origin.originSerial &&
        scope.origin.declarationToken==input.origin.declarationToken && input.domain==input.command.producerDomain &&
        input.actionSequence==input.command.pressSequence && input.activation.commandTextContext==input.command &&
        input.activation.commandSource.originSerial==input.origin.originSerial &&
        input.activation.commandSource.declarationToken==input.origin.declarationToken &&
        input.command.admissionAccepted && input.command.retiredByInstallation &&
        input.completedB && input.completedHandoff.completed && input.completedHandoff.installedBCommitted &&
        input.completedB==input.completedHandoff.installedB && input.completedHandoff==scope.handoff &&
        input.branch.valid && ctx.caretInputBranch==input.branch && scope.source==input.branch.result &&
        CjguiOriginalCommandSnapshotsEqual(input.branch.origin,input.originalA) &&
        CjguiOriginalCommandDeclarationLive(ctx,input) && CjguiCaretSnapshotMatchesActual(ctx,scope.source);
}

static void CjguiCancelOriginalCommandKeys(CJGuiInternalSession *ctx,
    CjguiCommandTextContext *command,const char *reason) {
    if(!command) {
        CjguiTerminateModalExitInput(ctx,reason);
        CjguiCancelPointerTerminalCustody(ctx,reason);
        ctx.pointerPresentationEpisode=nil;
        ctx.sourceCompositionChoiceEpoch++;
        CjguiRetireSourceCompositionCommit(ctx,ctx.sourceCompositionContinuation,reason);
    }
    BOOL changed=NO;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if(input && input.phase==0 && (!command || input.command==command) && !input.refusalReason) {
            input.refusalReason=@(reason ?: "original_command_cancelled");changed=YES;
        }
    }
    if(changed)CjguiOwnerPumpTicketNoteWork(ctx);
}

static BOOL CjguiOriginalCommandSuccessor(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *q,CjguiCommandTextContext *command) {
    CjguiOriginalCommandKey *input=q.originalCommandKey;
    return input && input.phase==0 && !input.refusalReason && !input.completedB &&
        command && command.valid && command.activated && command.admitted && command.admissionAccepted &&
        input.command==command && input.activation==command.originalActivation &&
        input.activation==ctx.pumpedCommandInteraction && input.domain==command.producerDomain &&
        input.actionSequence==CjguiOriginalCommandActionSequence(ctx,input.activation,command) &&
        input.origin.originSerial==command.origin.originSerial && input.origin.declarationToken==command.origin.declarationToken &&
        input.origin.sessionGeneration==ctx.sessionGeneration && input.originalA==command.source;
}

static BOOL CjguiOnlyOriginalCommandSuccessors(CJGuiInternalSession *ctx,CjguiCommandTextContext *command) {
    if(!ctx.pendingInteractions.count)return YES;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
        if(!CjguiOriginalCommandSuccessor(ctx,q,command))return NO;
    return YES;
}

// Range edits and history commands can hold the same original event FIFO.
// Each handoff must prove its own kind of business receipt.
static BOOL CjguiOriginalKeyHasOwnerEditReceipt(CjguiOwnerSelectionHandoff *h) {
    if(!h || h.afterVersion<=h.beforeVersion)return NO;
    if(h.rangeNonce)return YES;
    CjguiInternalCommandSource origin=h.ownerCommandOrigin;
    return h.completionPolicy==1 && h.ownerReceiptAccepted && h.caretInputSequence &&
        h.ownerInputPrevious!=UINT64_MAX && h.ownerInputPrevious+1==h.caretInputSequence &&
        origin.isValid && origin.completionPolicy==1 && origin.sessionGeneration==h.generation &&
        origin.bindingEpoch==h.bindingEpoch && origin.ownerVersion==h.presentationBeforeVersion;
}

// A menu action can publish one structural edit while its original A is
// still installed. This seal is distinct from a keyboard history receipt.
static BOOL CjguiOriginalKeyHasStructuralEdit(CjguiOwnerSelectionHandoff *h) {
    return h.valid && h.sealed && h.purpose==CJGUI_OWNER_HANDOFF_BODY_MUTATION &&
        !h.rangeNonce && !h.caretInputSequence && h.completionPolicy==0 && h.editTicket==-1 &&
        h.beforeVersion<INT64_MAX && h.afterVersion==h.beforeVersion+1 &&
        h.presentationBeforeVersion==h.beforeVersion && h.sourceReceiptOwnerVersion==h.beforeVersion &&
        (h.completed ? h.installedBCommitted : h.initialA.acceptedVersion==h.beforeVersion);
}

// Layout can abort an unpublished B while the same sealed owner operation
// still owns A. A raw history key can wait for its replacement candidate;
// neither the aborted transfer nor the resident A can execute the key.
static BOOL CjguiStructuralHistoryAwaitsB(CJGuiInternalSession *ctx,CjguiOwnerSelectionHandoff *h,
    const char *producerReason) {
    if(!h.transferId || h.installedBCommitted || h.completed || h.branch.result!=h.initialA ||
        (strcmp(producerReason,"bound_choice") && strcmp(producerReason,"B_not_committed")))return NO;
    CjguiSelectionTransferCapsule *candidate=ctx.selectionTransferCapsule;
    uint32_t state=0;uint8_t cancelled=0;
    BOOL known=CjguiSelectionTransferCellState(ctx.rendererSessionToken,h.transferId,&state,&cancelled);
    BOOL detached=!candidate && !ctx.selectionTransferId && state==CJGUI_SELECTION_TRANSFER_ABORTED;
    BOOL matching=candidate && candidate.ownerHandoff==h && candidate.transferId==h.transferId &&
        ctx.selectionTransferId==h.transferId && candidate.aInstalledRangeBasis==ctx.installedRangeBasis &&
        candidate.aProxyGeneration==h.initialA.proxyGeneration && candidate.bInputBasis &&
        candidate.bInputBasis.candidate.ownerVersion==h.afterVersion &&
        (!candidate.candidateSceneTransfer || candidate.ownerSelectionRevision==h.choiceRevision) &&
        (state==CJGUI_SELECTION_TRANSFER_PENDING || state==CJGUI_SELECTION_TRANSFER_FINALIZING);
    BOOL actualA=known && !cancelled && (detached || matching) &&
        CjguiOwnerHandoffAuthorizesCandidateSourceWithCustody(ctx,h.afterVersion,h.choiceRevision,candidate);
    if(getenv("CJGUI_OWNER_HANDOFF_PRODUCER_TRACE"))fprintf(stderr,
        "CJGUI_STRUCTURAL_HISTORY_WAIT id=%llu reason=%s transfer=%llu candidate=%llu candidate_owner=%llu "
        "active_transfer=%llu decision=%u cancelled=%u detached=%d matching=%d actual_A=%d\n",
        (unsigned long long)h.identity,producerReason,(unsigned long long)h.transferId,
        (unsigned long long)candidate.transferId,(unsigned long long)candidate.ownerHandoff.identity,
        (unsigned long long)ctx.selectionTransferId,state,cancelled,detached,matching,actualA);
    return actualA;
}

static BOOL CjguiOriginalKeyFollowsOwnerHistory(CjguiOriginalCommandKey *input,CjguiOwnerSelectionHandoff *h) {
    BOOL completedPointer=input.dependency==CjguiOriginalKeyPointerEnd && input.pointerTerminal.completed &&
        !input.pointerTerminal.refusalReason && input.pointerTerminal.branch==input.branch;
    return (input.dependency==CjguiOriginalKeyOwnerEdit || completedPointer) && input.handoff!=h && input.completedB &&
        !h.rangeNonce && CjguiOriginalKeyHasOwnerEditReceipt(h) && input.branch==h.branch &&
        input.origin.sessionGeneration==h.generation && h.ownerInputPrevious==h.branch.settledSequence &&
        CjguiOriginalCommandSnapshotsEqual(input.publicationB,h.initialA);
}

// Return carrier mode 4 records removal of the old inline scope. Unlike the
// other carrier modes it neither moves focus nor installs a text range.
enum { CjguiModalReturnDeferredInlineOwned = 4 };

static BOOL CjguiModalExitOwnsAcceptedInlineClose(CJGuiInternalSession *ctx,
    CjguiModalExitInput *exit,CjguiCandidateModalReturn *fact) {
    return exit && ctx.modalExitInput==exit && exit.exits && !exit.ready && !exit.refusalReason &&
        fact && fact.installed && fact->words[9]==CjguiModalReturnDeferredInlineOwned &&
        fact->words[0]==exit.request && fact->words[3]==exit.binding &&
        fact.generation==exit.generation && exit.generation==ctx.sessionGeneration &&
        exit.window==ctx.window && NSApp.keyWindow==ctx.window;
}

static BOOL CjguiInlineOwnedReturnCandidateMatches(CJGuiInternalSession *ctx,
    CjguiCandidateModalReturn *fact,CjguiSelectionTransferCapsule *c) {
    if(!c.bInputBasis || !c.transferId || c.transferId!=ctx.selectionTransferId ||
        c.candidateSceneTransfer || c.bNodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) return NO;
    CjguiInternalInstalledRangeCandidate b=c.bInputBasis.candidate;
    return c.bSceneVersion==ctx.composableSceneVersion && c.bSceneVersion==fact->words[1] &&
        b.ownerVersion==(int64_t)fact->words[10] && b.contextEpoch==fact->words[11] &&
        b.rendererSessionGeneration==ctx.sessionGeneration && b.windowInstanceToken!=0;
}

static BOOL CjguiOriginalKeyWaitsForB(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *q,CjguiSelectionTransferCapsule *c) {
    CjguiOriginalCommandKey *input=q.originalCommandKey;
    if(input.dependency==CjguiOriginalKeyModalExit) {
        CjguiModalExitInput *exit=input.modalExit;
        CjguiCandidateModalReturn *fact=ctx.acceptedModalReturn;
        if(!exit || ctx.modalExitInput!=exit || !exit.exits || exit.ready || exit.refusalReason ||
            input.phase!=0 || !fact || !fact.installed || !c || !c.bInputBasis)return NO;
        uint64_t *w=fact->words;
        if(w[9]==CjguiModalReturnDeferredInlineOwned)
            return CjguiModalExitOwnsAcceptedInlineClose(ctx,exit,fact) &&
                exit.inlineOwnedTransfer==c.transferId && CjguiInlineOwnedReturnCandidateMatches(ctx,fact,c);
        CjguiInternalInstalledRangeCandidate b=c.bInputBasis.candidate;
        return w[0]==exit.request && w[9]==1 && w[6]==CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            fact.generation==exit.generation && exit.generation==ctx.sessionGeneration &&
            exit.window==ctx.window && w[3]==exit.binding &&
            b.ownerVersion==(int64_t)w[10] && b.contextEpoch==w[11] &&
            c.bNodeId==w[4] && c.bResourceId==(int64_t)w[5] && c.bNodeKind==w[6] &&
            NSEqualRanges(c.bSelection,NSMakeRange(w[7],w[8]-w[7])) && [c.bBody isEqualToString:fact.body];
    }
    CjguiOwnerSelectionHandoff *h=input.handoff;
    if(input.dependency==CjguiOriginalKeyPointerPresentation && !input.completedB) {
        CjguiPointerPresentationEpisode *episode=input.presentationEpisode;
        if(!c || !c.bInputBasis)return NO;
        CjguiInternalInstalledRangeCandidate b=c.bInputBasis.candidate;
        return CjguiOriginalKeyAwaitsPresentationCommit(ctx,input) && episode.presentationAccepted &&
            b.rendererSessionGeneration==ctx.sessionGeneration && b.windowInstanceToken==episode.presentationWindow &&
            b.contextEpoch==(uint64_t)episode.presentationContext && b.ownerVersion==episode.presentationVersion &&
            b.mirrorRevision==(uint64_t)episode.presentationMirror;
    }
    if(input.dependency==CjguiOriginalKeySourceComposition && !input.completedB)
        return input.phase==0 && !input.refusalReason && input.sourceCompositionCommit==h.sourceCompositionCommit &&
            input.sourceCompositionCommit==ctx.sourceCompositionContinuation &&
            input.branch==h.branch && c.ownerHandoff==h && h.transferId==c.transferId &&
            CjguiSourceCompositionTransferMatches(ctx,h,c);
    if((input.dependency==CjguiOriginalKeyPointerEnd || input.dependency==CjguiOriginalKeyPointerMove) && !input.completedB)
        return CjguiPointerOriginalKeyWaitsForB(ctx,input,c);
    if(input.waitingHandoff) {
        h=input.waitingHandoff;
        CjguiInternalInstalledRangeCandidate b=c.bInputBasis.candidate;
        return input.phase==0 && !input.refusalReason && !h.completed && h==ctx.ownerSelectionHandoff &&
            h==c.ownerHandoff && h.transferId==c.transferId && CjguiOriginalKeyHasRangeHop(ctx,input,h) &&
            b.windowInstanceToken==h.windowToken && b.contextEpoch==h.contextEpoch && b.ownerVersion==h.afterVersion &&
            c.aInstalledRangeBasis.candidate.nonce==h.rangeNonce && c.aProxyGeneration==input.waitingRange.custodyAck.proxyGeneration &&
            c.aObservedAckSequence==h.cutoffRange && c.aObservedAckVersion==h.afterVersion &&
            [c.aBody.string isEqualToString:[[NSString alloc] initWithData:input.waitingRange.postBody encoding:NSUTF8StringEncoding]] &&
            (!c.candidateSceneTransfer || c.ownerSelectionRevision==h.choiceRevision);
    }
    BOOL historySuccessor=CjguiOriginalKeyFollowsOwnerHistory(input,c.ownerHandoff);
    if(historySuccessor)h=c.ownerHandoff;
    if(!input || !h || !c || !c.bInputBasis || input.phase!=0 || input.refusalReason ||
        (input.completedB && !historySuccessor) || h!=c.ownerHandoff ||
        h!=ctx.ownerSelectionHandoff || !h.valid || !h.sealed || h.completed || h.transferId!=c.transferId ||
        input.origin.sessionGeneration!=ctx.sessionGeneration || input.branch!=h.branch || !h.branch.valid ||
        ctx.caretInputBranch!=h.branch)return NO;
    if(!historySuccessor && (input.origin.ownerVersion!=h.beforeVersion || input.origin.bindingEpoch!=h.bindingEpoch ||
        !CjguiOriginalCommandSnapshotsEqual(input.originalA,h.initialA)))return NO;
    if(input.dependency==CjguiOriginalKeyOwnerEdit || historySuccessor) {
        if(!CjguiOriginalKeyHasOwnerEditReceipt(h) && !CjguiOriginalKeyHasStructuralEdit(h))return NO;
    } else if(!input.command.admissionAccepted || input.command.selectionHandoff!=h ||
              input.command.transferId!=c.transferId)return NO;
    CjguiInternalInstalledRangeCandidate b=c.bInputBasis.candidate;
    return b.windowInstanceToken==h.windowToken && b.contextEpoch==h.contextEpoch &&
        b.ownerVersion==h.afterVersion && (!c.candidateSceneTransfer || c.ownerSelectionRevision==h.choiceRevision);
}

static void CjguiRetirePointerDispatchCharge(CJGuiInternalSession *ctx,CjguiPointerSelectionDispatchProof *proof) {
    if(!proof.chargedBytes)return;
    NSCAssert(ctx.retainedAfterCaretInputBytes>=proof.chargedBytes,@"pointer dispatch charge ownership");
    ctx.retainedAfterCaretInputBytes-=proof.chargedBytes;proof.chargedBytes=0;proof.source=nil;
}
static void CjguiRetirePointerTerminalCharge(CJGuiInternalSession *ctx,CjguiPointerTerminalCustody *terminal) {
    if(!terminal.chargedBytes)return;
    NSCAssert(ctx.retainedAfterCaretInputBytes>=terminal.chargedBytes,@"pointer terminal charge ownership");
    ctx.retainedAfterCaretInputBytes-=terminal.chargedBytes;terminal.chargedBytes=0;
}
static void CjguiCancelPointerTerminalCustody(CJGuiInternalSession *ctx,const char *reason) {
    CjguiPointerTerminalCustody *terminal=ctx.pointerTerminalCustody;
    if(terminal && !terminal.refusalReason)terminal.refusalReason=@(reason ?: "pointer_terminal_cancelled");
    CjguiRetirePointerTerminalCharge(ctx,terminal);ctx.pointerTerminalCustody=nil;
    CjguiRetirePointerTerminalCharge(ctx,ctx.pointerPreFocusDownCustody);ctx.pointerPreFocusDownCustody=nil;
    CjguiRetirePointerDispatchCharge(ctx,ctx.pointerSelectionDispatch);ctx.pointerSelectionDispatch=nil;
}
// Only this original Window DOWN can transport its pre-AppKit source to the
// BEGIN it synchronously produced. This does not restore focus or authorize input.
static BOOL CjguiPointerPreFocusSnapshotStillInstalled(CJGuiInternalSession *ctx,CjguiCaretInputSnapshot *a) {
    CjguiInstalledRangeState *b=ctx.installedRangeBasis;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    return ctx && !ctx.destroyed && a && b.active && !b.chainClosed && !o.inputProxy.hasMarkedText && !o.compositionTerminalInFlight &&
        b.candidate.nonce==a.candidate.nonce && b.candidate.rendererSessionGeneration==ctx.sessionGeneration &&
        b.candidate.windowInstanceToken==a.candidate.windowInstanceToken &&
        b.candidate.contextEpoch==a.candidate.contextEpoch && b.candidate.bindingEpoch==a.candidate.bindingEpoch &&
        b.candidate.nodeId==a.candidate.nodeId && b.candidate.resourceId==a.candidate.resourceId &&
        b.candidate.sourceStartByte==a.candidate.sourceStartByte && b.candidate.sourceEndByte==a.candidate.sourceEndByte &&
        b.proxy==a.proxy && o.inputProxy==a.proxy && ctx.installedRangeProxyGeneration==a.proxyGeneration &&
        ctx.ownedTextSessionEnabled && ctx.ownedTextSessionNodeId==a.candidate.nodeId &&
        ctx.ownedTextSessionResourceId==a.candidate.resourceId &&
        o.activeNodeId==a.candidate.nodeId && o.activeNodeResourceId==a.candidate.resourceId &&
        o.activeNodeKind==a.nodeKind &&
        (ctx.window.firstResponder==o || CjguiInputProxyIsFirstResponder(o)) &&
        o.installedRangeSelectionRevision==a.selectionRevision &&
        ctx.installedRangeObservedAckSequence==a.acceptedSequence &&
        ctx.installedRangeObservedAckVersion==a.acceptedVersion &&
        ctx.installedRangeLocalTailSequence==a.acceptedSequence && !ctx.installedRangeReservation &&
        !ctx.claimedInstalledRangeIntent && ctx.ownedTextSessionBindingEpoch==a.candidate.bindingEpoch &&
        NSEqualRanges(o.inputProxy.selectedRange,a.selection) &&
        [[o.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding] isEqualToData:a.body];
}

static BOOL CjguiPointerPreFocusSourceMatchesBegin(CJGuiInternalSession *ctx,
    CjguiPointerTerminalCustody *seed,CJGuiInternalQueuedInteraction *q) {
    CjguiInternalRendererComposableNode hit=seed.downTarget.node;
    return seed.originalDown && seed.originalDown.window==ctx.window && seed.window==ctx.window &&
        seed.generation==ctx.sessionGeneration && seed.downGesture==q.pointerStreamBindingEpoch &&
        q.pointerStreamSessionGeneration==seed.generation && q.pointerStreamFirstSequence==1 &&
        q.nodeId==hit.nodeId && q.resourceId==hit.resourceId && q.nodeKind==hit.nodeKind &&
        CjguiPointerPreFocusSnapshotStillInstalled(ctx,seed.originalA);
}

static BOOL CjguiPointerHasStationaryEnd(CjguiPointerTerminalCustody *terminal);

static BOOL CjguiKeyRetainedBeforePointerEnd(CjguiOriginalCommandKey *key, CjguiPointerTerminalCustody *terminal) {
    return key.retainedBeforePointerEnd && key.pointerTerminal==terminal && key.phase==0 && !key.refusalReason;
}

static void CjguiRefuseKeysRetainedBeforePointerEnd(CJGuiInternalSession *ctx,
    CjguiPointerTerminalCustody *terminal, NSString *reason) {
    BOOL changed=NO;
    for (CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        if (!CjguiKeyRetainedBeforePointerEnd(q.originalCommandKey,terminal)) continue;
        q.originalCommandKey.refusalReason=reason;
        changed=YES;
    }
    if (changed) CjguiOwnerPumpTicketNoteWork(ctx);
}

// Sole writer of the latest admitted MOVE and its actual terminal outcome.
static void CjguiSetPointerMoveDisposition(CjguiPointerTerminalCustody *terminal,
    CJGuiInternalQueuedInteraction *move,uint8_t disposition) {
    if(!terminal || !move || disposition>2)return;
    if(disposition==0) {
        terminal.lastMove=move;terminal.lastMoveSequence=move.pointerStreamLastSequence;
        terminal.lastMoveDisposition=0;
    } else if(terminal.lastMove==move && terminal.lastMoveSequence==move.pointerStreamLastSequence) {
        terminal.lastMoveDisposition=disposition;
    }
}

static void CjguiCancelRefusedMoveCapture(CJGuiInternalSession *ctx,CjguiPointerTerminalCustody *terminal) {
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    uint64_t gesture=terminal.originalBegin.pointerStreamBindingEpoch;
    // A live marked run owns its frozen source independently of a later MOVE.
    // Do not cancel that composition just because the later MOVE failed.
    if(!terminal || terminal!=ctx.pointerTerminalCustody || !gesture ||
        !o.pointerCaptureActive || o.pointerCaptureGestureEpoch!=gesture ||
        o.inputProxy.hasMarkedText || o.compositionTerminalInFlight ||
        (ctx.pointerPresentationEpisode.pointer==terminal &&
         ctx.pointerPresentationEpisode.presentationTerminal && !ctx.pointerPresentationEpisode.presentationReady))return;
    [o endPointerCaptureAtPoint:NSMakePoint(o.pointerCaptureX,o.pointerCaptureY) cancelled:YES];
}

// A newer, physically admitted MOVE may outlive one rejected selection
// installation. This keeps capture only; the newer MOVE still needs its own
// normal source/owner freeze and actual B before any original key can run.
static BOOL CjguiRefusedMoveHasProvenLiveSuccessor(CJGuiInternalSession *ctx,
    CjguiPointerTerminalCustody *t,CJGuiInternalQueuedInteraction *failed,CjguiCaretInputSnapshot *source) {
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CJGuiInternalQueuedInteraction *next=t.lastMove;
    if(!ctx || !t || t!=ctx.pointerTerminalCustody || t.window!=ctx.window ||
        t.generation!=ctx.sessionGeneration || ctx.destroyed || ctx.closeRequested ||
        !ctx.window.isKeyWindow || !o.pointerCaptureActive || t.originalEnd ||
        !failed || !next || next==failed || failed.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE ||
        next.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE ||
        failed.pointerStreamSessionGeneration!=t.generation || next.pointerStreamSessionGeneration!=t.generation ||
        !failed.pointerStreamBindingEpoch || failed.pointerStreamBindingEpoch!=t.originalBegin.pointerStreamBindingEpoch ||
        next.pointerStreamBindingEpoch!=failed.pointerStreamBindingEpoch ||
        o.pointerCaptureGestureEpoch!=failed.pointerStreamBindingEpoch ||
        !failed.coordinateEpoch || next.coordinateEpoch!=failed.coordinateEpoch ||
        next.coordinateSessionGeneration!=failed.coordinateSessionGeneration ||
        next.nodeId!=failed.nodeId || next.resourceId!=failed.resourceId || next.nodeKind!=failed.nodeKind ||
        failed.pointerStreamLastSequence==UINT64_MAX ||
        next.pointerStreamPreviousSequence!=failed.pointerStreamLastSequence ||
        next.pointerStreamFirstSequence!=failed.pointerStreamLastSequence+1 ||
        next.pointerStreamLastSequence<next.pointerStreamFirstSequence ||
        [ctx.pendingInteractions indexOfObjectIdenticalTo:next]==NSNotFound)return NO;
    if(CjguiCaretSnapshotMatchesActual(ctx,source))return YES;
    // Projection can temporarily change the proxy selection over the same
    // installed source. Preserve capture; the next MOVE still needs its own B.
    if(!CjguiCaretSnapshotAuthorityMatchesActual(ctx,source))return NO;
    CjguiCaretInputSnapshot *current=CjguiCaptureCaretInputSnapshot(ctx);
    return CjguiCaretSnapshotMatchesActual(ctx,current) && [current.body isEqualToData:source.body];
}

static void CjguiRecordPointerTerminalCustody(CJGuiInternalSession *ctx,CJGuiInternalQueuedInteraction *event) {
    if(!event.pointerStreamPhase || event.pointerStreamPhase!=event.kind)return;
    if(event.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL) {
        CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
        CjguiPointerPresentationEpisode *episode=ctx.pointerPresentationEpisode;
        if(episode.pointer==t && episode.presentationCancelling && episode.presentationReady && t.window==ctx.window &&
            t.generation==ctx.sessionGeneration &&
            event.pointerStreamBindingEpoch==t.originalBegin.pointerStreamBindingEpoch)return;
        CjguiCancelOriginalCommandKeys(ctx,nil,"original_pointer_cancelled");return;
    }
    if(event.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN) {
        CjguiPointerTerminalCustody *seed=ctx.pointerPreFocusDownCustody;ctx.pointerPreFocusDownCustody=nil;
        CjguiCancelOriginalCommandKeys(ctx,nil,"independent_pointer_stream");
        if(event.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || !ctx.ownedTextSessionEnabled) {
            CjguiRetirePointerTerminalCharge(ctx,seed);return;
        }
        if(seed && !CjguiPointerPreFocusSourceMatchesBegin(ctx,seed,event)) {
            CjguiRetirePointerTerminalCharge(ctx,seed);seed=nil;
        }
        if(!seed) {
            seed=[CjguiPointerTerminalCustody new];seed.window=ctx.window;seed.generation=ctx.sessionGeneration;
            seed.originalA=CjguiCaptureCaretInputSnapshot(ctx);
            uint64_t charge=256+seed.originalA.body.length;
            if(!seed.originalA)seed.refusalReason=@"pointer_BEGIN_actual_source_unavailable";
            else if(charge>kCjguiAfterCaretByteCapacity ||
                ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge) {
                seed.refusalReason=@"pointer_terminal_capacity";ctx.pendingInputQueueFullNotice=YES;
            } else {seed.chargedBytes=charge;ctx.retainedAfterCaretInputBytes+=charge;}
        }
        seed.originalBegin=event;seed.originalDown=nil;seed.downTarget=nil;ctx.pointerTerminalCustody=seed;return;
    }
    CjguiPointerTerminalCustody *terminal=ctx.pointerTerminalCustody;
    if(!terminal || terminal.originalEnd || terminal.generation!=ctx.sessionGeneration || terminal.window!=ctx.window ||
        terminal.originalBegin.pointerStreamBindingEpoch!=event.pointerStreamBindingEpoch ||
        terminal.originalBegin.pointerStreamSessionGeneration!=event.pointerStreamSessionGeneration ||
        terminal.originalBegin.pointerStreamFirstSequence!=1 || event.pointerStreamPreviousSequence<1) return;
    if (event.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE) {
        CjguiSetPointerMoveDisposition(terminal,event,0);
        CjguiRefuseKeysRetainedBeforePointerEnd(ctx,terminal,@"original_pointer_became_drag");
        return;
    }
    if(event.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
        event.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || !ctx.ownedTextSessionEnabled)return;
    terminal.originalEnd=event;
    // The admitted UP may pass its own waiting raw key suffix. No unrelated
    // interaction can be reordered and only END's real installation grants B.
    NSUInteger end=ctx.pendingInteractions.count-1, first=end;
    for (NSUInteger i=0;i<end;i++) {
        if (CjguiKeyRetainedBeforePointerEnd(ctx.pendingInteractions[i].originalCommandKey,terminal)) {
            if (first==end) first=i;
        } else if (first!=end) {
            CjguiRefuseKeysRetainedBeforePointerEnd(ctx,terminal,@"original_pointer_interaction_before_END");
            return;
        }
    }
    if (first==end) return;
    if (!CjguiPointerHasStationaryEnd(terminal)) {
        CjguiRefuseKeysRetainedBeforePointerEnd(ctx,terminal,@"original_pointer_END_order_changed");
        return;
    }
    [ctx.pendingInteractions removeObjectAtIndex:end];
    [ctx.pendingInteractions insertObject:event atIndex:first];
}

static BOOL CjguiPointerHasStationaryEnd(CjguiPointerTerminalCustody *terminal) {
    CJGuiInternalQueuedInteraction *begin=terminal.originalBegin,*end=terminal.originalEnd;
    return begin && end && end.pointerStreamPreviousSequence==begin.pointerStreamLastSequence &&
        end.pointerStreamFirstSequence==begin.pointerStreamLastSequence+1 &&
        begin.coordinateEpoch!=0 && end.coordinateEpoch==begin.coordinateEpoch &&
        end.coordinateSessionGeneration==begin.coordinateSessionGeneration &&
        end.nodeId==begin.nodeId && end.resourceId==begin.resourceId &&
        end.nodeKind==begin.nodeKind && end.pointerX==begin.pointerX && end.pointerY==begin.pointerY;
}

// An original click can acquire a text client from a non-text control.
// After the matching UP has entered the FIFO we can hold the actual key,
// but only the verified BEGIN and END installations authorize interpretation.
static BOOL CjguiPointerMayAcquireOriginalKeySource(CjguiPointerTerminalCustody *terminal) {
    return !terminal.originalA &&
        [terminal.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] &&
        CjguiPointerHasStationaryEnd(terminal);
}

// A drag is different from a click: the final choice is not BEGIN's caret.
// Only an already-admitted END of the same captured stream can hold a plain
// text key; its actual installed selection will separately authorize replay.
static BOOL CjguiPointerMayAcquireDragEndSource(CjguiPointerTerminalCustody *terminal) {
    CJGuiInternalQueuedInteraction *begin=terminal.originalBegin,*end=terminal.originalEnd;
    return begin && end && !terminal.originalA && terminal.acquiredAtBegin &&
        [terminal.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] &&
        begin.pointerStreamFirstSequence==1 && end.pointerStreamPreviousSequence>begin.pointerStreamLastSequence &&
        end.pointerStreamFirstSequence==end.pointerStreamPreviousSequence+1 &&
        begin.pointerStreamBindingEpoch && begin.pointerStreamBindingEpoch==end.pointerStreamBindingEpoch &&
        begin.pointerStreamSessionGeneration==end.pointerStreamSessionGeneration &&
        begin.coordinateEpoch && begin.coordinateEpoch==end.coordinateEpoch &&
        begin.coordinateSessionGeneration==end.coordinateSessionGeneration &&
        begin.nodeId==end.nodeId && begin.resourceId==end.resourceId && begin.nodeKind==end.nodeKind;
}

static BOOL CjguiPointerMayAwaitStationaryEnd(CJGuiInternalSession *ctx,CjguiPointerTerminalCustody *terminal) {
    CJGuiInternalQueuedInteraction *begin=terminal.originalBegin;
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    return begin && !terminal.originalEnd && !terminal.completed &&
        terminal.window==ctx.window && terminal.generation==ctx.sessionGeneration && NSApp.keyWindow==ctx.window &&
        terminal.beginInstalledTransfer && ctx.selectionReceiptTransferId==terminal.beginInstalledTransfer &&
        overlay.pointerCaptureActive && overlay.pointerCaptureGestureEpoch==begin.pointerStreamBindingEpoch &&
        ctx.activePointerStreamBindingEpoch==begin.pointerStreamBindingEpoch &&
        ctx.nextPointerStreamSequence==begin.pointerStreamLastSequence+1 &&
        ctx.ownedTextSessionNodeId==begin.nodeId && ctx.ownedTextSessionResourceId==begin.resourceId &&
        ctx.ownedTextSessionNodeKind==begin.nodeKind &&
        CjguiInstalledRangeBasisMatchesActual(ctx,overlay) &&
        (!terminal.refusalReason || (terminal.acquiredAtBegin &&
            [terminal.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"]));
}

static CJGuiInternalComposableCommandMenuItem *CjguiPointerCommandDeclaration(CJGuiInternalSession *ctx,
    CjguiPointerTerminalCustody *terminal, NSString *shortcut) {
    BOOL history=CjguiIsTextHistoryShortcut(shortcut);
    if (terminal.completed || !CjguiPointerHasStationaryEnd(terminal) ||
        (!history && ![shortcut isEqualToString:@"shortcut:command+s"])) return nil;
    CJGuiInternalComposableSceneNode *active=[ctx.composableSceneOverlay activeFocusableNode];
    CJGuiInternalQueuedInteraction *end=terminal.originalEnd;
    if (!active || active.node.nodeId!=end.nodeId || active.node.resourceId!=end.resourceId ||
        active.node.nodeKind!=end.nodeKind || !active.node.inputScope ||
        ctx.composableSceneOverlay.inputProxy.hasMarkedText || ctx.composableSceneOverlay.compositionTerminalInFlight)
        return nil;
    CJGuiInternalComposableCommandMenuItem *declaration=nil;
    for (CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx)) {
        if (!item.enabled || item.completionPolicy!=(history ? 1 : 0) || !item.declarationToken ||
            item.focusScope!=active.node.inputScope || ![item.shortcut isEqualToString:shortcut]) continue;
        if (declaration) return nil;
        declaration=item;
    }
    return declaration;
}

static int CjguiRetainOriginalPointerKey(CJGuiInternalSession *ctx,NSEvent *event,CjguiOriginalCommandKey *first) {
    CjguiPointerTerminalCustody *terminal=first ? first.pointerTerminal : ctx.pointerTerminalCustody;
    if(!terminal)return 0;
    BOOL beforeEnd=!terminal.originalEnd && (first.retainedBeforePointerEnd || CjguiPlainCaretArrowIntent(event));
    if (beforeEnd && (!CjguiPointerMayAwaitStationaryEnd(ctx,terminal) ||
        (event.type==NSEventTypeKeyDown && !CjguiPlainCaretArrowIntent(event) &&
         ((event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) ||
          !CjguiEventCanProduceOrdinaryTextRange(event))))) {
        if (first) CjguiRefuseKeysRetainedBeforePointerEnd(ctx,terminal,@"original_pointer_interrupted_before_END");
        return 0;
    }
    CJGuiInternalComposableCommandMenuItem *declaration=event.type==NSEventTypeKeyDown ?
        CjguiPointerCommandDeclaration(ctx,terminal,CjguiComposableShortcutForEvent(event)) : nil;
    CjguiCaretInputSnapshot *historySource=nil;
    if (declaration.completionPolicy==1) {
        // During the click, a real BEGIN installation can already receive the
        // shortcut while END still owes a new binding. Hold the original key
        // with this actual source; an old menu token alone cannot authorize Undo.
        historySource=CjguiCaptureCaretInputSnapshot(ctx);
        if (!historySource || !CjguiCaretSnapshotMatchesActual(ctx,historySource)) return 0;
    }
    // An installed BEGIN can already receive the arrow. Keep its original
    // event in this FIFO until the matching UP actually installs the choice.
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    BOOL awaitsArrow=!terminal.completed && CjguiPlainCaretArrowIntent(event) &&
        (beforeEnd || CjguiPointerHasStationaryEnd(terminal)) &&
        !overlay.inputProxy.hasMarkedText && !overlay.compositionTerminalInFlight;
    if(!first && !declaration && !awaitsArrow &&
        (event.type!=NSEventTypeKeyDown || !CjguiEventCanProduceOrdinaryTextRange(event)))return 0;
    BOOL dragText=CjguiPointerMayAcquireDragEndSource(terminal) && !beforeEnd && !declaration &&
        !(event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) &&
        (event.type==NSEventTypeKeyUp ? first!=nil : CjguiEventCanProduceOrdinaryTextRange(event));
    if((terminal.refusalReason && !beforeEnd && !CjguiPointerMayAcquireOriginalKeySource(terminal) && !dragText) ||
        terminal.window!=ctx.window || terminal.generation!=ctx.sessionGeneration ||
        NSApp.keyWindow!=ctx.window) {
        fprintf(stderr,"CJGUI_POINTER_ORIGINAL_KEY_REFUSED gesture=%llu reason=%s wrote_owner=false\n",
            (unsigned long long)terminal.originalEnd.pointerStreamBindingEpoch,
            terminal.refusalReason.UTF8String ?: "pointer_origin_window_or_generation");return -1;
    }
    uint64_t bytes=[event.characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    uint64_t charge=256+bytes+historySource.body.length;
    if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        CjguiPendingInteractionOccupancy(ctx)+CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS>=kCjguiPendingInteractionCapacity) {
        CjguiCancelOriginalCommandKeys(ctx,nil,"pointer_original_key_capacity");
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);return -1;
    }
    CjguiOriginalCommandKey *input=[CjguiOriginalCommandKey new];
    input.dependency=CjguiOriginalKeyPointerEnd;input.pointerTerminal=terminal;
    input.retainedBeforePointerEnd=beforeEnd;
    input.event=event;input.window=ctx.window;input.chargedBytes=charge;
    input.origin=(CjguiInternalCommandSource){.sessionGeneration=ctx.sessionGeneration,
        .declarationToken=declaration.declarationToken,
        .bindingEpoch=declaration ? ctx.ownedTextSessionBindingEpoch : 0,
        .ownerVersion=declaration ? CjguiCommandSourceOwnerVersion(ctx) : 0};
    input.declaration=declaration;
    input.pointerHistorySource=historySource;
    input.branch=first ? first.branch : terminal.branch;input.originalA=first ? first.originalA : terminal.originalA;
    input.completedB=first ? first.completedB : terminal.actualB;input.completedHandoff=first.completedHandoff;
    input.waitingRange=first.waitingRange;input.waitingHandoff=first.waitingHandoff;
    input.publicationB=first ? first.publicationB : terminal.actualB;
    CJGuiInternalQueuedInteraction *pointer=terminal.originalEnd ?: terminal.originalBegin;
    CJGuiInternalQueuedInteraction *q=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:pointer.nodeId projectionVersion:pointer.projectionVersion
        resourceId:pointer.resourceId nodeKind:pointer.nodeKind];
    q.originalCommandKey=input;[ctx.pendingInteractions addObject:q];ctx.retainedAfterCaretInputBytes+=charge;
    CjguiOwnerPumpTicketNoteWork(ctx);
    if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
        "CJGUI_POINTER_ORIGINAL_KEY_HELD gesture=%llu end_sequence=%llu event_time=%.9f key=%u completed=%d save_token=%llu history_token=%llu history_transfer=%llu before_end=%d\n",
        (unsigned long long)pointer.pointerStreamBindingEpoch,
        (unsigned long long)terminal.originalEnd.pointerStreamLastSequence,event.timestamp,event.keyCode,terminal.completed,
        (unsigned long long)(historySource ? 0 : declaration.declarationToken),
        (unsigned long long)(historySource ? declaration.declarationToken : 0),
        (unsigned long long)(historySource ? historySource.candidate.nonce : 0),beforeEnd);
    return 1;
}

// A receipt can change the available history while the installed A still
// declares the old commands. Keep the original event ahead of its followers
// until B can prove the same declaration is enabled.
static int CjguiRetainOwnerEditKey(CJGuiInternalSession *ctx,NSEvent *event,CjguiOriginalCommandKey *first) {
    if(!ctx || !event || event.window!=ctx.window || NSApp.keyWindow!=ctx.window ||
        (event.type!=NSEventTypeKeyDown && event.type!=NSEventTypeKeyUp))return 0;
    CjguiOwnerSelectionHandoff *h=first ? first.handoff : ctx.ownerSelectionHandoff;
    if(first && first.dependency!=CjguiOriginalKeyOwnerEdit)return 0;
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    BOOL structuralEdit=CjguiOriginalKeyHasStructuralEdit(h);
    if(!h.valid || !h.sealed || (!CjguiOriginalKeyHasOwnerEditReceipt(h) && !structuralEdit) ||
        h.generation!=ctx.sessionGeneration ||
        !h.branch.valid || h.branch!=ctx.caretInputBranch || !CjguiInputProxyIsFirstResponder(overlay))return 0;
    BOOL historyHandoff=!h.rangeNonce && !structuralEdit;
    if(!first) {
        if(h.completed || event.type!=NSEventTypeKeyDown)return 0;
        const char *producerReason="none";
        CjguiOwnerProducerPhase phase=CjguiOwnerHandoffProducerPhase(ctx,h,&producerReason);
        if(structuralEdit && (h.branch.lastProducedSequence!=h.cutoffCaret || h.branch.settledSequence!=h.cutoffCaret ||
            overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight))return 0;
        if((phase==CjguiOwnerProducerInvalid &&
            (!structuralEdit || !CjguiStructuralHistoryAwaitsB(ctx,h,producerReason))) ||
            (historyHandoff && (phase!=CjguiOwnerProducerOriginalA ||
            h.branch.lastProducedSequence!=h.caretInputSequence || overlay.inputProxy.hasMarkedText ||
            overlay.compositionTerminalInFlight)))return 0;
    }
    CJGuiInternalComposableCommandMenuItem *declaration=nil;
    NSString *shortcut=event.type==NSEventTypeKeyDown ? CjguiComposableShortcutForEvent(event) : nil;
    BOOL history=[shortcut isEqualToString:@"shortcut:command+z"] ||
        [shortcut isEqualToString:@"shortcut:shift+command+z"];
    BOOL save=[shortcut isEqualToString:@"shortcut:command+s"];
    BOOL followDeclared=first && !h.rangeNonce && shortcut.length;
    CJGuiInternalComposableSceneNode *focused=[overlay activeFocusableNode];
    if(focused && (history || save || followDeclared)) {
        for(CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx)) {
            if(item.focusScope!=focused.node.inputScope || !item.declarationToken ||
                ![item.shortcut isEqualToString:shortcut] ||
                (history ? item.completionPolicy!=1 : !item.enabled))continue;
            if(declaration)return 0;
            declaration=item;
        }
    }
    if(!h.rangeNonce && shortcut.length && !declaration)return 0;
    if(!first && structuralEdit && (!history || !declaration || focused.node.isReadOnly))return 0;
    if(!first && (!declaration || (historyHandoff && (!history || declaration.enabled ||
        focused.node.isReadOnly || declaration.targetResourceId!=h.ownerCommandOrigin.targetResourceId))))return 0;
    uint64_t keyBytes=[event.characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    uint64_t charge=256u+keyBytes;
    if(CjguiPendingInteractionOccupancy(ctx)+CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS>=kCjguiPendingInteractionCapacity ||
        charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge) {
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);return -1;
    }
    CjguiOriginalCommandKey *input=[CjguiOriginalCommandKey new];
    input.dependency=CjguiOriginalKeyOwnerEdit;input.event=event;input.window=ctx.window;
    input.handoff=h;input.branch=h.branch;input.originalA=h.initialA;input.declaration=declaration;
    input.origin=(CjguiInternalCommandSource){.sessionGeneration=ctx.sessionGeneration,
        .bindingEpoch=h.bindingEpoch,.ownerVersion=h.beforeVersion};
    input.chargedBytes=charge;
    if(h.completed) {
        input.completedB=first.completedB;input.completedHandoff=first.completedHandoff;
        CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,first.publicationB);
    }
    CjguiInternalInstalledRangeCandidate source=h.initialA.candidate;
    CJGuiInternalQueuedInteraction *q=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:source.nodeId projectionVersion:source.installedSceneVersion
        resourceId:source.resourceId nodeKind:h.initialA.nodeKind];
    q.originalCommandKey=input;
    [ctx.pendingInteractions addObject:q];ctx.retainedAfterCaretInputBytes+=input.chargedBytes;
    CjguiOwnerPumpTicketNoteWork(ctx);
    if(getenv("CJGUI_EARLY_KEY_TRACE")) {
        if(structuralEdit)fprintf(stderr,
            "CJGUI_STRUCTURAL_HISTORY_KEY_HELD id=%llu key=%u time=%.9f owner=%lld before=%lld token=%llu\n",
            (unsigned long long)h.identity,event.keyCode,event.timestamp,(long long)h.afterVersion,
            (long long)h.beforeVersion,(unsigned long long)declaration.declarationToken);
        else if(historyHandoff)fprintf(stderr,
            "CJGUI_OWNER_HISTORY_KEY_HELD id=%llu after_sequence=%llu transfer=%llu completed=%d key=%u time=%.9f shortcut=%s enabled=%d token=%llu owner=%lld\n",
            (unsigned long long)h.identity,(unsigned long long)h.caretInputSequence,
            (unsigned long long)h.transferId,h.completed,event.keyCode,event.timestamp,shortcut.UTF8String ?: "-",
            declaration.enabled,(unsigned long long)declaration.declarationToken,(long long)h.afterVersion);
        else fprintf(stderr,"CJGUI_OWNER_RANGE_KEY_HELD id=%llu key=%u enabled=%d version=%lld\n",
            (unsigned long long)h.identity,event.keyCode,declaration.enabled,(long long)h.afterVersion);
    }
    return 1;
}

// Result: 0=not this mechanism, 1=held original event, -1=explicit zero-write refusal.
static void CjguiRetireSourceCompositionCommit(CJGuiInternalSession *ctx,
    CjguiSourceCompositionCommit *commit,const char *reason) {
    if(!commit.valid)return;
    commit.valid=NO;
    if(ctx.sourceCompositionContinuation==commit)ctx.sourceCompositionContinuation=nil;
    if(ctx.pumpedSourceCompositionCommit.sourceCompositionCommit==commit)
        ctx.pumpedSourceCompositionCommit=nil;
    NSCAssert(ctx.retainedAfterCaretInputBytes>=commit.chargedBytes,@"source composition charge ownership");
    ctx.retainedAfterCaretInputBytes-=commit.chargedBytes;
    commit.chargedBytes=0;commit.before=nil;commit.postBody=nil;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *key=q.originalCommandKey;
        if(key && key.sourceCompositionCommit==commit) {
            if(!key.refusalReason) key.refusalReason=@(reason ?: "source_composition_retired");
            key.originalA=nil;
        }
    }
    if (reason && getenv("CJGUI_KEY_ENTRY_TRACE"))
        fprintf(stderr,"CJGUI_SOURCE_COMPOSITION_CUSTODY phase=retired id=%llu reason=%s mono_ns=%llu\n",
            (unsigned long long)commit.composition,reason,(unsigned long long)CjguiOwnerTraceNanoseconds());
    if (commit.handoff.valid && !commit.handoff.completed)
        CjguiRetireOwnerHandoff(ctx,commit.handoff,reason);
    CjguiOwnerPumpTicketNoteWork(ctx);
}

static void CjguiFinishUnusedSourceComposition(CJGuiInternalSession *ctx,CjguiSourceCompositionCommit *commit) {
    if(!commit.ready || ctx.sourceCompositionContinuation!=commit)return;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
        if(q.originalCommandKey.sourceCompositionCommit==commit)return;
    CjguiRetireSourceCompositionCommit(ctx,commit,NULL);
}

static int CjguiRetainSourceCompositionKey(CJGuiInternalSession *ctx,NSEvent *event,
    CjguiSourceCompositionCommit *commit,CjguiOriginalCommandKey *first) {
    if(!commit.valid || ctx.sourceCompositionChoiceEpoch!=commit.choiceEpoch || commit.window!=ctx.window ||
        !ctx.window.isKeyWindow || !CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) ||
        commit.host!=ctx.composableSceneOverlay.inputHost)return 0;
    if(first && (first.refusalReason ||
        (first.sourceCompositionCommit!=commit && first!=commit.producer &&
         !CjguiSameOriginalKeyRoot(first,commit.producer))))return 0;
    if(commit.ready && !first)return 0;
    if(!commit.ready && !commit.terminal && !commit.handoff.valid)return 0;
    if(event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption) ||
        (event.type==NSEventTypeKeyDown && !CjguiEventCanProduceOrdinaryTextRange(event) &&
         !CjguiPlainCaretArrowIntent(event) && event.keyCode!=53 && event.keyCode!=51 && event.keyCode!=117))return 0;
    uint64_t charge=256+[event.characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        CjguiPendingInteractionOccupancy(ctx)+CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS>=kCjguiPendingInteractionCapacity) {
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);
        return -1;
    }
    CjguiCaretInputSnapshot *a=commit.before;
    CjguiOriginalCommandKey *input=[CjguiOriginalCommandKey new];
    input.event=event;input.window=ctx.window;input.chargedBytes=charge;
    input.origin=(CjguiInternalCommandSource){.sessionGeneration=ctx.sessionGeneration,
        .bindingEpoch=a.candidate.bindingEpoch,.ownerVersion=a.acceptedVersion};
    CjguiAssignSourceCompositionKey(input,commit);
    if(commit.ready) {
        input.branch=first.branch;input.handoff=first.handoff;
        input.completedHandoff=first.completedHandoff;input.completedB=first.completedB;
        input.publicationB=first.publicationB;input.waitingHandoff=first.waitingHandoff;input.waitingRange=first.waitingRange;
    }
    CJGuiInternalQueuedInteraction *q=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:a.candidate.nodeId projectionVersion:a.candidate.installedSceneVersion
        resourceId:a.candidate.resourceId nodeKind:a.nodeKind];
    q.originalCommandKey=input;
    ctx.retainedAfterCaretInputBytes+=charge;[ctx.pendingInteractions addObject:q];
    CjguiOwnerPumpTicketNoteWork(ctx);
    if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
        "CJGUI_SOURCE_COMPOSITION_CUSTODY phase=held id=%llu key=%u type=%lu event_time=%.9f bound=%d ready=%d mono_ns=%llu\n",
        (unsigned long long)commit.composition,event.keyCode,(unsigned long)event.type,event.timestamp,
        commit.handoff!=nil,commit.ready,(unsigned long long)CjguiOwnerTraceNanoseconds());
    return 1;
}

#include "cjgui_macos_pointer_move_original_key.inc"

static int CjguiRetainOriginalCommandKey(CJGuiInternalSession *ctx,NSEvent *event,BOOL ownerEditOnly) {
    if(!ctx || !event || ctx.destroyed || event.window!=ctx.window ||
        (event.type!=NSEventTypeKeyDown && event.type!=NSEventTypeKeyUp))return 0;
    if(ownerEditOnly && !ctx.ownerSelectionHandoff && !ctx.retainedAfterCaretInputBytes)return 0;
    if(ctx.interpretingOriginalCommandKey.event==event)return 1;
    CjguiOriginalCommandKey *first=ctx.interpretingOriginalCommandKey;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if(input.event==event)return 1; // same original dispatch reentry, never equal-content deduplication
        if(input && !first)first=input;
    }
    if(ctx.modalExitInput)return ownerEditOnly ? 0 : CjguiRetainOriginalModalKey(ctx,event);
    if(!ownerEditOnly && ctx.sourceCompositionContinuation) {
        int held=CjguiRetainSourceCompositionKey(ctx,event,ctx.sourceCompositionContinuation,first);
        if(held || first.dependency==CjguiOriginalKeySourceComposition)return held;
    }
    CjguiPointerTerminalCustody *pointer=ctx.pointerTerminalCustody;
    if(!ownerEditOnly && ctx.pointerPresentationEpisode.presentationTerminal) {
        int held=CjguiRetainPointerPresentationKey(ctx,event,first);
        if(held)return held;
    }
    if(!ownerEditOnly && first.dependency==CjguiOriginalKeyPointerPresentation)return 0;
    if(!ownerEditOnly && pointer.markedCompositionId) {
        int held=CjguiRetainMarkedMoveSuccessor(ctx,event,first);
        if(held)return held;
    }
    if (!ownerEditOnly && first.dependency==CjguiOriginalKeyPointerMove && pointer.originalEnd && !pointer.completed &&
        !ctx.composableSceneOverlay.pointerCaptureActive) {
        // The prior MOVE key remains ahead of UP; a later key depends on the
        // actual END instead of bypassing that still-pending prefix.
        int held=CjguiRetainOriginalPointerKey(ctx,event,first);
        return held ? held : -1;
    }
    if (!ownerEditOnly && (first.dependency==CjguiOriginalKeyPointerMove ||
        (!first && pointer.lastMove && !pointer.originalEnd))) {
        int held=CjguiRetainOriginalMoveKey(ctx,event,first);
        if (held || first.dependency==CjguiOriginalKeyPointerMove) return held;
    }
    if(first.dependency==CjguiOriginalKeyPointerEnd || (!first &&
        ((pointer.originalEnd && !pointer.completed) ||
         (CjguiPlainCaretArrowIntent(event) && CjguiPointerMayAwaitStationaryEnd(ctx,pointer)))))
        return ownerEditOnly ? 0 : CjguiRetainOriginalPointerKey(ctx,event,first);
    if(!first || first.dependency==CjguiOriginalKeyOwnerEdit) {
        int held=CjguiRetainOwnerEditKey(ctx,event,first);
        if(held || first)return held;
    }
    if(ownerEditOnly)return 0;
    CjguiCommandTextContext *command=first ? first.command : ctx.commandTextContext;
    CJGuiInternalQueuedInteraction *activation=first ? first.activation : command.originalActivation;
    if(!first) {
        if(event.type!=NSEventTypeKeyDown || !CjguiEventCanProduceOrdinaryTextRange(event) ||
            (event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) ||
            !command.valid || !command.activated || !activation ||
            (activation!=ctx.pumpedCommandInteraction &&
                [ctx.pendingInteractions indexOfObjectIdenticalTo:activation]==NSNotFound) ||
            !CjguiCommandActionSequenceForOriginalQueued(ctx,activation,command) ||
            !CjguiCommandContextOwnsResidentSource(ctx,NO))return 0;
    }
    if(NSApp.keyWindow!=ctx.window || (first && first.refusalReason)) {
        CjguiCancelOriginalCommandKeys(ctx,command,"original_window_or_prefix_refused");return -1;
    }
    uint64_t bytes=[event.characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    uint64_t charge=256u+bytes;
    if(bytes>kCjguiAfterCaretByteCapacity || charge>kCjguiAfterCaretByteCapacity ||
        ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        CjguiPendingInteractionOccupancy(ctx)+CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS>=kCjguiPendingInteractionCapacity) {
        CjguiCancelOriginalCommandKeys(ctx,command,"original_key_capacity");
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);
        fprintf(stderr,"CJGUI_ORIGINAL_COMMAND_KEY_REFUSED serial=%llu reason=capacity key=%u wrote_owner=false\n",
            (unsigned long long)command.origin.originSerial,event.keyCode);return -1;
    }
    CjguiOriginalCommandKey *input=[CjguiOriginalCommandKey new];
    input.dependency=CjguiOriginalKeyCommand;
    input.event=event;input.window=ctx.window;input.command=command;input.activation=activation;
    input.originalA=first ? first.originalA : command.source;
    input.origin=first ? first.origin : command.origin;input.domain=command.producerDomain;
    input.actionSequence=first ? first.actionSequence : CjguiCommandActionSequenceForOriginalQueued(ctx,activation,command);
    input.chargedBytes=charge;input.handoff=first ? first.handoff : command.selectionHandoff;
    input.branch=first ? first.branch : command.selectionHandoff.branch;
    input.completedB=first.completedB;input.publicationB=first.publicationB;
    input.completedHandoff=first.completedHandoff;input.waitingHandoff=first.waitingHandoff;
    input.waitingRange=first.waitingRange;

    input.declarationAtCompletedB=first.declarationAtCompletedB;
    input.declaration=first.declaration;
    if(!first)for(CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx))
        if(item.declarationToken==input.origin.declarationToken) {input.declaration=item;break;}
    CJGuiInternalQueuedInteraction *q=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:input.origin.targetNodeId projectionVersion:input.origin.capturedScene
        resourceId:input.origin.targetResourceId nodeKind:input.origin.targetNodeKind];
    q.originalCommandKey=input;
    ctx.retainedAfterCaretInputBytes+=charge;[ctx.pendingInteractions addObject:q];
    CjguiOwnerPumpTicketNoteWork(ctx);
    if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
        "CJGUI_ORIGINAL_COMMAND_KEY_HELD mono_ns=%llu serial=%llu key=%u event_time=%.9f admitted=%d completed=%d bytes=%llu\n",
        (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)input.origin.originSerial,
        event.keyCode,event.timestamp,command.admissionAccepted,input.completedB!=nil,(unsigned long long)charge);
    return 1;
}

static void CjguiFinishOriginalCommandKey(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    const char *reason,NSUInteger produced) {
    if(input.phase==2)return;
    input.phase=2;
    NSCAssert(ctx.retainedAfterCaretInputBytes>=input.chargedBytes,@"original key charge ownership");
    ctx.retainedAfterCaretInputBytes-=input.chargedBytes;input.chargedBytes=0;
    if(reason) {
        NSString *original=[[(input.event.characters ?: @"") dataUsingEncoding:NSUTF8StringEncoding]
            base64EncodedStringWithOptions:0];
        fprintf(stderr,"CJGUI_ORIGINAL_COMMAND_KEY_TERMINAL serial=%llu reason=%s raw_key=%u modifiers=%llu repeat=%d event_time=%.9f raw_utf8_base64=%s interpreted=false wrote_owner=false\n",
            (unsigned long long)input.origin.originSerial,reason,input.event.keyCode,
            (unsigned long long)input.event.modifierFlags,input.event.isARepeat,input.event.timestamp,original.UTF8String);
    } else if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
        "CJGUI_ORIGINAL_COMMAND_KEY_INTERPRETED mono_ns=%llu serial=%llu key=%u event_time=%.9f transfer=%llu produced=%lu once=true\n",
        (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)input.origin.originSerial,
        input.event.keyCode,input.event.timestamp,(unsigned long long)input.completedB.candidate.nonce,(unsigned long)produced);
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
static void CjguiTerminateModalExitInput(CJGuiInternalSession *ctx,const char *reason) {
    CjguiModalExitInput *exit=ctx.modalExitInput;if(!exit)return;
    exit.refusalReason=@(reason ?: "modal_exit_retired");
    for(CJGuiInternalQueuedInteraction *q in [ctx.pendingInteractions copy]) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if(input.modalExit!=exit)continue;
        CjguiFinishOriginalCommandKey(ctx,input,exit.refusalReason.UTF8String,0);
        [ctx.pendingInteractions removeObjectIdenticalTo:q];
    }
    CjguiRetireModalExitMetadata(ctx,exit);CjguiOwnerPumpTicketNoteWork(ctx);
}
static void CjguiArmModalExitInput(CJGuiInternalSession *ctx,NSEvent *event,
    CJGuiInternalQueuedInteraction *interaction) {
    BOOL menu=interaction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND;
    BOOL trace=getenv("CJGUI_EARLY_KEY_TRACE") && ctx.layerInputArmTraceCount<32;
    if(trace) {
        CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
        CJGuiInternalComposableSceneNode *source=[overlay activeFocusableNode];
        fprintf(stderr,"CJGUI_LAYER_INPUT_ARM sample=%u phase=attempt ns=%llu kind=%u event=%lu key=%u window=%ld target_window=%ld source=%llu scope=%llu command_valid=%u command_scope=%llu policy=%u marked=%d terminal=%d queued=%d dequeue=%llu binding=%llu bytes=%llu\n",
            ++ctx.layerInputArmTraceCount,(unsigned long long)cjgui_internal_renderer_owner_clock_ns(),interaction.kind,
            (unsigned long)event.type,event.keyCode,(long)event.windowNumber,(long)ctx.window.windowNumber,
            (unsigned long long)source.node.nodeId,(unsigned long long)source.node.inputScope,
            interaction.commandSource.isValid,(unsigned long long)interaction.commandFocusScope,
            interaction.commandSource.completionPolicy,overlay.inputProxy.hasMarkedText,overlay.compositionTerminalInFlight,
            [ctx.pendingInteractions indexOfObjectIdenticalTo:interaction]!=NSNotFound,
            (unsigned long long)ctx.inputDequeueSerial,(unsigned long long)ctx.ownedTextSessionBindingEpoch,
            (unsigned long long)ctx.retainedAfterCaretInputBytes);
    }
    if((menu || interaction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND) &&
        interaction.commandSource.completionPolicy==1)return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *target=[o activeFocusableNode];
    if(!ctx || !event || (event.type!=NSEventTypeKeyDown &&
            !(menu && (event.type==NSEventTypeLeftMouseDown || event.type==NSEventTypeRightMouseDown))) ||
        (event.window!=ctx.window && !(menu && !event.windowNumber &&
            interaction.commandSourceWasKeyWindow && NSApp.keyWindow==ctx.window)) ||
        !interaction || ctx.destroyed || !target ||
        o.inputProxy.hasMarkedText || o.compositionTerminalInFlight ||
        (interaction.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE &&
         interaction.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
         interaction.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND &&
         interaction.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER) ||
        ((menu || interaction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND) &&
         (!interaction.commandSource.isValid || interaction.commandFocusScope!=target.node.inputScope)) ||
        ctx.nextModalExitIdentity==UINT64_MAX)return;
    CjguiModalExitInput *exit=ctx.modalExitInput;
    BOOL continuing=exit.ready && ctx.interpretingOriginalCommandKey.modalExit==exit;
    if(!continuing) {CjguiTerminateModalExitInput(ctx,"new_exit_interaction");exit=nil;}
    uint64_t charge=256+(CjguiInputProxyIsFirstResponder(o) ? 2*(uint64_t)o.inputProxy.string.length : 0);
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
static int CjguiRetainOriginalModalKey(CJGuiInternalSession *ctx,NSEvent *event) {
    CjguiModalExitInput *exit=ctx.modalExitInput;
    if(!exit)return 0;
    if(exit.refusalReason || exit.generation!=ctx.sessionGeneration || exit.window!=ctx.window ||
        NSApp.keyWindow!=ctx.window) {CjguiTerminateModalExitInput(ctx,"modal_exit_window_changed");return -1;}
    uint64_t charge=256+[event.characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        CjguiPendingInteractionOccupancy(ctx)+CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS>=kCjguiPendingInteractionCapacity) {
        CjguiTerminateModalExitInput(ctx,"modal_exit_key_capacity");ctx.pendingInputQueueFullNotice=YES;
        CjguiOwnerPumpTicketNoteWork(ctx);return -1;
    }
    CjguiOriginalCommandKey *input=[CjguiOriginalCommandKey new];input.dependency=CjguiOriginalKeyModalExit;
    input.modalExit=exit;input.event=event;input.window=ctx.window;input.chargedBytes=charge;
    input.origin=(CjguiInternalCommandSource){.sessionGeneration=ctx.sessionGeneration};
    CJGuiInternalQueuedInteraction *q=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:exit.target.node.nodeId projectionVersion:ctx.composableSceneVersion
        resourceId:exit.target.node.resourceId nodeKind:exit.target.node.nodeKind];
    q.originalCommandKey=input;[ctx.pendingInteractions addObject:q];ctx.retainedAfterCaretInputBytes+=charge;
    CjguiOwnerPumpTicketNoteWork(ctx);return 1;
}
static BOOL CjguiMaterializeOriginalModalKey(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input) {
    CjguiModalExitInput *exit=input.modalExit;
    if(exit.refusalReason || ctx.modalExitInput!=exit) {
        CjguiFinishOriginalCommandKey(ctx,input,exit.refusalReason.UTF8String ?: "modal_exit_retired",0);
        [ctx.pendingInteractions removeObjectAtIndex:0];return YES;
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

static void CjguiCompleteOriginalCommandKeys(CJGuiInternalSession *ctx,CjguiOwnerSelectionHandoff *h,
    CjguiCaretInputSnapshot *actual) {
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if(!input || input.phase!=0 || input.refusalReason)continue;
        if(input.waitingHandoff==h) {
            if(!CjguiOriginalKeyHasRangeHop(ctx,input,h) || !h.installedBCommitted ||
                h.installedBRootIdentity!=h.identity || h.installedBRequestedChoiceRevision!=h.choiceRevision ||
                h.installedBSourceNonce!=h.rangeNonce || h.installedBSourceAckSequence!=h.cutoffRange ||
                h.installedBSourceAckVersion!=h.afterVersion || actual!=h.installedB ||
                !CjguiCaretSnapshotMatchesActual(ctx,actual)) {
                input.refusalReason=@"original_ACK_completion_identity";continue;
            }
            input.completedB=actual;input.completedHandoff=h;
            if(!CjguiOriginalCommandSnapshotsEqual(input.publicationB,actual))
                CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,actual);
            input.waitingHandoff=nil;input.waitingRange=nil;
            continue;
        }
        if(input.dependency==CjguiOriginalKeySourceComposition && input.handoff==h) {
            if(h.sourceCompositionCommit.ready && input.sourceCompositionCommit==h.sourceCompositionCommit &&
                input.branch==h.branch && actual==h.installedB) {
                input.completedB=actual;input.completedHandoff=h;input.publicationB=actual;
            } else input.refusalReason=@"source_composition_install_identity";
            continue;
        }
        if(input.handoff!=h) {
            // A genuine range/selector in this same admitted FIFO may have
            // advanced the prefix. Certify at its actual completion, never by
            // reading a later global mirror while draining a raw key.
            if(CjguiOriginalKeyFollowsOwnerHistory(input,h)) {
                input.completedB=actual;input.completedHandoff=h;
                CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,actual);
                continue;
            }
            CjguiCaretInputSnapshot *before=input.publicationB;
            if(input.completedB && before && input.branch==h.branch && h.branch.valid &&
                (h.rangeNonce || h.caretInputSequence) && before.acceptedVersion==h.beforeVersion &&
                before.candidate.windowInstanceToken==h.windowToken && before.candidate.contextEpoch==h.contextEpoch &&
                (!h.rangeNonce || before.candidate.nonce==h.rangeNonce) &&
                (input.dependency==CjguiOriginalKeyOwnerEdit ||
                 CjguiOriginalCommandSnapshotsEqual(h.branch.origin,input.originalA)))
                CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,actual);
            continue;
        }
        if(input.dependency==CjguiOriginalKeyOwnerEdit) {
            if(h.installedBCommitted && (CjguiOriginalKeyHasOwnerEditReceipt(h) || CjguiOriginalKeyHasStructuralEdit(h)) &&
                actual==h.installedB &&
                input.branch==h.branch && input.originalA==h.initialA &&
                input.origin.sessionGeneration==h.generation &&
                CjguiCaretSnapshotMatchesActual(ctx,actual)) {
                input.completedB=actual;input.completedHandoff=h;
                CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,actual);
            } else {input.refusalReason=@"original_owner_range_completion_identity";}
            continue;
        }
        CjguiCommandTextContext *command=input.command;
        if(!command.admissionAccepted || command.selectionHandoff!=h || input.activation!=command.originalActivation ||
            input.origin.originSerial!=command.origin.originSerial || input.origin.declarationToken!=command.origin.declarationToken ||
            input.domain!=command.producerDomain || input.actionSequence!=command.pressSequence ||
            input.origin.sessionGeneration!=ctx.sessionGeneration || input.origin.ownerVersion!=h.beforeVersion ||
            !CjguiOriginalCommandSnapshotsEqual(input.originalA,h.initialA) || input.branch!=h.branch ||
            !command.retiredByInstallation || command.transferId!=actual.candidate.nonce) {
            input.refusalReason=@"original_command_completion_identity";continue;
        }
        input.completedB=actual;input.completedHandoff=h;
        if(!input.publicationB)CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,actual);
        else if(!CjguiOriginalCommandSnapshotsEqual(input.publicationB,actual))
            input.refusalReason=@"original_command_publication_not_same_completed_B";
    }
    CjguiOwnerPumpTicketNoteWork(ctx);
}

static BOOL CjguiMaterializeOriginalCommandKeyAtHead(CJGuiInternalSession *ctx) {
    if(ctx.interpretingOriginalCommandKey || ctx.materializingAfterCaretInput)return NO;
    CJGuiInternalQueuedInteraction *head=ctx.pendingInteractions.firstObject;
    CjguiOriginalCommandKey *input=head.originalCommandKey;
    if(!input)return YES;
    if(input.phase==1)return NO;
    if(input.dependency==CjguiOriginalKeyModalExit)return CjguiMaterializeOriginalModalKey(ctx,input);
    const char *refusal=input.refusalReason.UTF8String;
    if(!refusal && (ctx.destroyed || input.origin.sessionGeneration!=ctx.sessionGeneration ||
        input.window!=ctx.window || NSApp.keyWindow!=ctx.window))refusal="original_key_window_or_generation";
    if(!refusal && input.dependency==CjguiOriginalKeyPointerPresentation) {
        if(!input.presentationEpisode || input.presentationEpisode!=ctx.pointerPresentationEpisode ||
            input.presentationEpisode.presentationRefused ||
            !CjguiPresentationEpisodeClientIsCurrent(ctx,input.presentationEpisode) ||
            input.presentationPredecessor!=input.presentationEpisode.presentationTerminal)
            refusal="pointer_presentation_terminal_retired";
        else if(!input.presentationEpisode.presentationReady || !input.completedB)return NO;
    }
    if(!refusal && input.dependency==CjguiOriginalKeyPointerMove) {
        if(input.pointerTerminal!=ctx.pointerTerminalCustody || !input.pointerPredecessor ||
            input.pointerPredecessorSequence!=input.pointerPredecessor.pointerStreamLastSequence)
            refusal="original_pointer_move_superseded";
        else if(!input.completedB)return NO;
    }
    if(!refusal && input.dependency==CjguiOriginalKeyPointerEnd) {
        if(CjguiPlainCaretArrowIntent(input.event) && input.pointerTerminal!=ctx.pointerTerminalCustody)
            refusal="original_pointer_terminal_superseded";
        else if (input.retainedBeforePointerEnd && !input.pointerTerminal.originalEnd) {
            // A failed/cancelled admission or an intervening event must not
            // leave a placeholder blocking unrelated window work.
            if (!CjguiPointerMayAwaitStationaryEnd(ctx,input.pointerTerminal))
                refusal="original_pointer_BEGIN_installation_retired";
            else {
                for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
                    if (!CjguiKeyRetainedBeforePointerEnd(queued.originalCommandKey,input.pointerTerminal)) {
                        refusal="original_pointer_interaction_before_END";
                        break;
                    }
                }
                if (!refusal) return NO;
            }
        }
        else if(input.pointerTerminal.refusalReason && !CjguiPointerMayAcquireOriginalKeySource(input.pointerTerminal) &&
                !CjguiPointerMayAcquireDragEndSource(input.pointerTerminal))
            refusal=input.pointerTerminal.refusalReason.UTF8String;
        else if(!input.completedB)return NO;
    }
    if(!refusal && input.dependency==CjguiOriginalKeySourceComposition && !input.completedB) {
        CjguiSourceCompositionCommit *commit=input.sourceCompositionCommit;
        if(commit.valid && ctx.sourceCompositionContinuation==commit &&
            (commit.terminal || (commit.handoff.valid && !commit.handoff.completed)))return NO;
        refusal="source_composition_terminal_retired";
    }
    if(!refusal && input.dependency==CjguiOriginalKeyOwnerEdit && !input.completedB) {
        if(input.handoff.valid && !input.handoff.completed)return NO;
        refusal="original_owner_range_retired";
    }
    if(!refusal && input.dependency==CjguiOriginalKeyCommand && !input.completedB && !input.command.retiredByInstallation &&
        (ctx.commandTextContext!=input.command || input.origin.bindingEpoch!=ctx.ownedTextSessionBindingEpoch ||
            !CjguiOriginalCommandDeclarationLive(ctx,input)))refusal="original_key_source_or_declaration_retired";
    if(!refusal && !input.completedB) {
        if(!input.command.admissionDecided)return NO;
        if(!input.command.admissionAccepted)refusal="original_command_not_admitted";
        else if(input.handoff && !input.handoff.valid)refusal="original_handoff_cancelled";
        else if(!input.command.valid && !input.command.retiredByInstallation)refusal="original_command_retired";
        else return NO;
    }
    if(!refusal && input.waitingHandoff) {
        if(!input.waitingHandoff.valid)refusal="original_ACK_handoff_cancelled";
        else return NO;
    }
    if(!refusal && (!input.branch.valid || ctx.caretInputBranch!=input.branch ||
        !CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) ||
        (input.dependency==CjguiOriginalKeyCommand && (input.domain!=input.command.producerDomain ||
        input.actionSequence!=input.command.pressSequence || input.activation.commandTextContext!=input.command ||
        input.origin.originSerial!=input.activation.commandSource.originSerial ||
        input.origin.declarationToken!=input.activation.commandSource.declarationToken)) ||
        (input.dependency!=CjguiOriginalKeyOwnerEdit && input.dependency!=CjguiOriginalKeySourceComposition &&
         (!CjguiOriginalCommandSnapshotsEqual(input.branch.origin,input.originalA) ||
          !CjguiOriginalCommandDeclarationLive(ctx,input)))))refusal="original_key_prefix_or_declaration_superseded";
    if(!refusal && (ctx.activeCaretNavigation ||
        ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ||
        input.branch.lastProducedSequence!=input.branch.settledSequence ||
        CjguiOwnerHandoffPresentationPending(input.branch.ownerHandoff)))return NO;
    if(!refusal && input.dependency==CjguiOriginalKeyOwnerEdit && !CjguiOriginalCommandDeclarationLive(ctx,input))
        refusal="original_key_declaration_superseded_after_owner_edit";
    if(!refusal && input.declaration && CjguiOriginalKeyHasStructuralEdit(input.handoff)) {
        CJGuiInternalComposableSceneNode *focused=[ctx.composableSceneOverlay activeFocusableNode];
        if(!focused || focused.node.inputScope!=input.declaration.focusScope)
            refusal="original_structural_history_scope_changed";
    }
    if(!refusal && !CjguiOriginalKeyMatchesCurrentSource(ctx,input,input.branch.result))
        refusal="original_key_actual_B_or_prefix_changed";
    if(!refusal && input.dependency==CjguiOriginalKeyOwnerEdit && ctx.modalExitInput) {
        // A preceding command such as Save can open a layer. Await its
        // real disposition before interpreting the next original key.
        CjguiModalExitInput *exit=ctx.modalExitInput;
        if(!exit.ready)return NO;
        if(!CjguiModalExitSourceMatches(ctx,exit))refusal="original_owner_edit_layer_source_changed";
        else {
            input.dependency=CjguiOriginalKeyModalExit;input.modalExit=exit;
            return CjguiMaterializeOriginalModalKey(ctx,input);
        }
    }
    if(refusal) {
        CjguiFinishOriginalCommandKey(ctx,input,refusal,0);
        [ctx.pendingInteractions removeObjectAtIndex:0];return YES;
    }
    // Remove only this placeholder before reserving its replacement range
    // slot. The invocation reference handles same-event window reentry.
    [ctx.pendingInteractions removeObjectAtIndex:0];
    id invocation=[NSObject new];ctx.materializationInvocation=invocation;
    input.phase=1;ctx.interpretingOriginalCommandKey=input;
    ctx.materializingAfterCaretInput=YES;ctx.materializingAfterCaretBranch=input.branch;
    @try {
        CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
        NSEvent *event=input.event;
        if(input.dependency==CjguiOriginalKeyPointerPresentation && getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
            "CJGUI_POINTER_PRESENTATION_CUSTODY phase=interpreting composition=%llu key=%u event_time=%.9f transfer=%llu mono_ns=%llu\n",
            (unsigned long long)input.presentationPredecessor.compositionId,event.keyCode,event.timestamp,
            (unsigned long long)input.completedB.candidate.nonce,(unsigned long long)CjguiOwnerTraceNanoseconds());
        BOOL command=(event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption))!=0;
        BOOL markedPointer=CjguiOriginalPointerMarkedSourceIsCurrent(ctx,input,input.branch.result);
        BOOL markedSource=input.dependency==CjguiOriginalKeySourceComposition &&
            CjguiOriginalSourceCompositionIsMarked(ctx,input,input.branch.result);
        if(markedPointer && getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
            "CJGUI_POINTER_MARKED_CUSTODY phase=continue id=%llu key=%u type=%lu event_time=%.9f\n",
            (unsigned long long)input.pointerTerminal.markedCompositionId,event.keyCode,(unsigned long)event.type,
            event.timestamp);
        if(event.type==NSEventTypeKeyUp) {
            if(!CjguiDispatchRetainedOriginalKeyUp(ctx,input))refusal="original_keyup_source_invalidated";
        }
        else if((markedPointer || markedSource) && event.keyCode==53) {
            CjguiWithInputProduction(ctx, ^{ [o cancelActiveComposition]; });
        }
        else if(!markedPointer && !markedSource &&
            (command || event.keyCode==51 || event.keyCode==117 || (event.keyCode>=123 && event.keyCode<=126))) {
            CjguiWithInputProduction(ctx, ^{ if(!command || ![o performKeyEquivalent:event])[o keyDown:event]; });
        } else if(input.dependency==CjguiOriginalKeyOwnerEdit) {
            CjguiWithInputProduction(ctx, ^{ [o keyDown:event]; });
        } else {
            CjguiButtonKeyInterpretation *scope=[CjguiButtonKeyInterpretation new];
            scope.session=ctx;scope.event=event;scope.window=ctx.window;scope.command=input.command;
            scope.handoff=input.completedHandoff;scope.source=input.branch.result;scope.origin=input.origin;
            scope.pressSequence=input.actionSequence;scope.previousSequence=input.branch.settledSequence;
            scope.completedOriginalKey=input;
            if (input.dependency==CjguiOriginalKeySourceComposition && getenv("CJGUI_KEY_ENTRY_TRACE"))
                fprintf(stderr,"CJGUI_SOURCE_COMPOSITION_CUSTODY phase=interpret id=%llu key=%u mono_ns=%llu marked_before=%d\n",
                    (unsigned long long)input.sourceCompositionCommit.composition,event.keyCode,
                    (unsigned long long)CjguiOwnerTraceNanoseconds(),markedSource);
            (void)[(CJGuiInternalComposableInputProxy *)o.inputProxy interpretInputEvent:event commandSource:scope];
        }
    } @finally {
        ctx.materializationInvocation=nil;
        ctx.interpretingOriginalCommandKey=nil;
        ctx.materializingAfterCaretInput=NO;ctx.materializingAfterCaretBranch=nil;
    }
    NSUInteger produced=CjguiMoveInputProductionToHead(ctx,invocation,input);
    CjguiFinishOriginalCommandKey(ctx,input,refusal,produced);
    CjguiFinishUnusedSourceComposition(ctx,input.sourceCompositionCommit);
    if(input.dependency==CjguiOriginalKeyPointerPresentation && input.presentationEpisode.presentationReady &&
        input.presentationEpisode==ctx.pointerPresentationEpisode &&
        input.presentationPredecessor==input.presentationEpisode.presentationTerminal &&
        !ctx.composableSceneOverlay.inputProxy.hasMarkedText) {
        BOOL waiting=NO;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
            if(q.originalCommandKey.dependency==CjguiOriginalKeyPointerPresentation &&
                q.originalCommandKey.presentationEpisode==input.presentationEpisode &&
                q.originalCommandKey.presentationPredecessor==input.presentationPredecessor &&
                !q.originalCommandKey.refusalReason) {
                waiting=YES;break;
            }
        if(!waiting) {
            ctx.pointerPresentationEpisode=nil;
        }
    }
    return YES;
}

CjguiInternalRendererStatus cjgui_internal_renderer_admit_command_text_context(
    uint64_t session,uint64_t serial,uint64_t token,uint64_t sequence,uint64_t node,int64_t resource,
    uint32_t kind,uint64_t binding,int64_t owner,uint64_t handoffId) {
    if (!serial || !token || !sequence) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiCommandTextContext *command=ctx.commandTextContext;
        CJGuiInternalQueuedInteraction *actual=ctx.pumpedCommandInteraction;
        uint64_t originalSequence=CjguiOriginalCommandActionSequence(ctx,actual,command);
        if (!command.valid || command.admitted || !command.activated || actual.commandTextContext!=command ||
            actual.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE ||
            originalSequence!=sequence || command.pressSequence!=sequence ||
            command.origin.originSerial!=serial || command.origin.declarationToken!=token ||
            command.origin.targetNodeId!=node || command.origin.targetResourceId!=resource ||
            command.origin.targetNodeKind!=kind || command.origin.bindingEpoch!=binding ||
            !CjguiCommandContextOwnsResidentSource(ctx,NO)) {
            CjguiRecordCommandFirstFailure(ctx,node,"ADMIT",!command.valid ? "command_invalid" :
                command.admitted ? "already_admitted" : !command.activated ? "not_activated" :
                actual.commandTextContext!=command ? "original_interaction" :
                actual.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE ? "event_kind" :
                originalSequence!=sequence ? "producer_action_sequence" : command.pressSequence!=sequence ? "DOWN_sequence" :
                command.origin.originSerial!=serial ? "serial" : command.origin.declarationToken!=token ? "token" :
                command.origin.targetNodeId!=node ? "target_node" : command.origin.targetResourceId!=resource ? "target_resource" :
                command.origin.targetNodeKind!=kind ? "target_kind" : command.origin.bindingEpoch!=binding ? "binding" :
                "resident_source_predicate",NO,NO);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        CjguiCaretInputSnapshot *expected=command.source;
        if (handoffId) {
            CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
            if (!h.valid || !h.sealed || h.completed || h.identity!=handoffId ||
                h.generation!=command.origin.sessionGeneration || h.bindingEpoch!=binding ||
                h.beforeVersion!=command.origin.ownerVersion || h.afterVersion!=owner ||
                h.initialA.candidate.nonce!=command.source.candidate.nonce ||
                h.initialA.candidate.contextEpoch!=command.source.candidate.contextEpoch ||
                h.initialA.candidate.windowInstanceToken!=command.source.candidate.windowInstanceToken ||
                h.cutoffRange>command.cutoffRange || h.cutoffCaret>command.cutoffCaret ||
                !CjguiFrozenCaretSourceMatchesActual(ctx,h.branch.result)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            expected=h.branch.result;
        } else if (owner!=command.origin.ownerVersion || CjguiCommandSourceOwnerVersion(ctx)!=owner) {
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if (!CjguiFrozenCaretSourceMatchesActual(ctx,expected)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        command.admitted=YES;command.admittedHandoffId=handoffId;
        command.admissionDecided=YES;command.admissionAccepted=YES;
        CjguiOwnerPumpTicketNoteWork(ctx);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_command_text_context_admission(
    uint64_t session,uint64_t sequence,uint64_t node,int64_t resource,uint32_t kind,uint64_t admittedSerial) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiCommandTextContext *command=ctx.commandTextContext;
        if(!command.valid || !sequence || CjguiOriginalCommandActionSequence(ctx,ctx.pumpedCommandInteraction,command)!=sequence ||
            command.origin.targetNodeId!=node || command.origin.targetResourceId!=resource ||
            command.origin.targetNodeKind!=kind || (admittedSerial &&
                (command.origin.originSerial!=admittedSerial || !command.admitted || !command.admissionAccepted)))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        command.admissionDecided=YES;
        if(!admittedSerial) {
            if(command.admitted)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            CjguiRetireCommandTextContext(ctx,"original_common_admission_refused");
        }
        CjguiOwnerPumpTicketNoteWork(ctx);return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static void CjguiFreezeQueuedCommandSourceWithSnapshot(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued,NSString *declaration,CjguiCaretInputSnapshot *caretSource) {
    if (!ctx || !queued || !declaration.length || ctx.nextCommandOriginSerial==UINT64_MAX) return;
    uint32_t kind=queued.kind;
    if (kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
        kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND) return;
    CJGuiInternalComposableSceneNode *focused=[ctx.composableSceneOverlay activeFocusableNode];
    uint64_t scope=focused ? focused.node.inputScope : 0;
    CJGuiInternalComposableCommandMenuItem *selected=nil;
    for (CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx)) {
        BOOL matches=kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND
            ? [item.shortcut isEqualToString:declaration] : [item.commandId isEqualToString:declaration];
        if (!matches || item.focusScope!=scope || !item.enabled || !item.declarationToken) continue;
        if (selected) return; // Ambiguous declarations do not mint a proof.
        selected=item;
    }
    if (!selected) return;
    queued.commandSource=(CjguiInternalCommandSource){
        .originSerial=++ctx.nextCommandOriginSerial,.sessionGeneration=ctx.sessionGeneration,
        .capturedScene=ctx.publishingCommandSourceScene ?: ctx.composableSceneVersion,
        .declarationToken=selected.declarationToken,.targetNodeId=selected.targetNodeId,
        .targetResourceId=selected.targetResourceId,.targetNodeKind=selected.targetNodeKind,.isValid=1,
        .focusedNodeId=focused.node.nodeId,.focusedResourceId=focused ? focused.node.resourceId : -1,
        .focusedNodeKind=focused.node.nodeKind,.originEventKind=kind,
        .bindingEpoch=ctx.ownedTextSessionBindingEpoch,.ownerVersion=CjguiCommandSourceOwnerVersion(ctx),
        .completionPolicy=selected.completionPolicy,
    };
    queued.commandFocusScope=scope;
    queued.commandSourceWasKeyWindow=ctx.window.isKeyWindow;
    queued.commandCaretSource=caretSource;
}

static void CjguiFreezeQueuedCommandSource(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued,NSString *declaration) {
    CjguiFreezeQueuedCommandSourceWithSnapshot(ctx,queued,declaration,CjguiCaptureCaretInputSnapshot(ctx));
}

// Residency is an actual installed A fact, independent of the current target
// declaration. It does not authorize an edit or turn A into the new owner B.
// A missing paint node can leave this real responder parked; a real focus,
// proxy, context, body or selection change cannot inherit its responsibility.
static BOOL CjguiFrozenCaretSourceMatchesActual(CJGuiInternalSession *ctx,
    CjguiCaretInputSnapshot *snapshot) {
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(ctx);
    if(!snapshot || !actual || !basis.active || basis.chainClosed ||
        ctx.composableSceneOverlay.inputProxy.hasMarkedText ||
        ctx.composableSceneOverlay.compositionTerminalInFlight) return NO;
    CjguiInternalInstalledRangeCandidate a=actual.candidate,s=snapshot.candidate;
    return a.nonce==s.nonce && a.rendererSessionGeneration==s.rendererSessionGeneration &&
        a.windowInstanceToken==s.windowInstanceToken && a.contextEpoch==s.contextEpoch &&
        a.bindingEpoch==s.bindingEpoch && a.nodeId==s.nodeId && a.resourceId==s.resourceId &&
        a.sourceStartByte==s.sourceStartByte && a.sourceEndByte==s.sourceEndByte &&
        actual.proxy==snapshot.proxy && actual.proxyGeneration==snapshot.proxyGeneration &&
        actual.nodeKind==snapshot.nodeKind && actual.selectionRevision==snapshot.selectionRevision &&
        NSEqualRanges(actual.selection,snapshot.selection) && [actual.body isEqualToData:snapshot.body];
}

static BOOL CjguiCommandSourceDecision(CJGuiInternalSession *ctx,CJGuiInternalQueuedInteraction *q,
    const char *phase,const char *reason,BOOL decision) {
    static uint32_t count=0;
    if(getenv("CJGUI_COMMAND_ORIGIN_TRACE") && count++<128)
        fprintf(stderr,"CJGUI_COMMAND_ORIGIN_DECISION mono_ns=%llu phase=%s reason=%s pass=%d serial=%llu seq=%llu prev=%llu source_valid=%u token=%llu source_binding=%llu actual_binding=%llu source_owner=%lld settled=%llu tid=%llu\n",
            (unsigned long long)CjguiOwnerTraceNanoseconds(),phase,reason,decision,
            (unsigned long long)q.commandSource.originSerial,(unsigned long long)q.inputSequence,
            (unsigned long long)q.inputPreviousSequence,q.commandSource.isValid,
            (unsigned long long)q.commandSource.declarationToken,(unsigned long long)q.commandSource.bindingEpoch,
            (unsigned long long)ctx.ownedTextSessionBindingEpoch,(long long)q.commandSource.ownerVersion,
            (unsigned long long)q.caretInputBranch.settledSequence,(unsigned long long)CjguiCurrentNativeThreadId());
    return decision;
}

static BOOL CjguiFrozenCommandSourceMatchesActual(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued) {
    CjguiInternalCommandSource origin=queued.commandSource;
    if(!origin.isValid) return CjguiCommandSourceDecision(ctx,queued,"frozen","_origin_isValid",NO);
    if(origin.sessionGeneration!=ctx.sessionGeneration) return CjguiCommandSourceDecision(ctx,queued,"frozen","origin_sessionGeneration_ctx_sessionGeneration",NO);
    if((queued.commandSourceWasKeyWindow && NSApp.keyWindow!=ctx.window)) return CjguiCommandSourceDecision(ctx,queued,"frozen","_queued_commandSourceWasKeyWindow_NSApp_keyWindow_ctx_window_",NO);
    if(ctx.ownedTextSessionBindingEpoch!=origin.bindingEpoch) return CjguiCommandSourceDecision(ctx,queued,"frozen","ctx_ownedTextSessionBindingEpoch_origin_bindingEpoch",NO);
    if(CjguiCommandSourceOwnerVersion(ctx)!=origin.ownerVersion) return CjguiCommandSourceDecision(ctx,queued,"frozen","CjguiCommandSourceOwnerVersion_ctx_origin_ownerVersion",NO);
    CJGuiInternalComposableSceneNode *focused=[ctx.composableSceneOverlay activeFocusableNode];
    if((focused.node.nodeId ?: 0)!=origin.focusedNodeId) return CjguiCommandSourceDecision(ctx,queued,"frozen","_focused_node_nodeId_0_origin_focusedNodeId",NO);
    if((focused ? focused.node.resourceId : -1)!=origin.focusedResourceId) return CjguiCommandSourceDecision(ctx,queued,"frozen","_focused_focused_node_resourceId_1_origin_focusedResourceId",NO);
    if(focused.node.nodeKind!=origin.focusedNodeKind) return CjguiCommandSourceDecision(ctx,queued,"frozen","focused_node_nodeKind_origin_focusedNodeKind",NO);
    if((focused ? focused.node.inputScope : 0)!=queued.commandFocusScope) return CjguiCommandSourceDecision(ctx,queued,"frozen","_focused_focused_node_inputScope_0_queued_commandFocusScope",NO);
    if((queued.commandCaretSource && !CjguiFrozenCaretSourceMatchesActual(ctx,queued.commandCaretSource))) return CjguiCommandSourceDecision(ctx,queued,"frozen","_queued_commandCaretSource_CjguiFrozenCaretSourceMatchesActual_ctx_queued_commandCaretSource_",NO);
    for (CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx)) {
        if(item.declarationToken==origin.declarationToken && item.completionPolicy==origin.completionPolicy && item.enabled &&
            item.focusScope==queued.commandFocusScope && item.targetNodeId==origin.targetNodeId &&
            item.targetResourceId==origin.targetResourceId && item.targetNodeKind==origin.targetNodeKind) return CjguiCommandSourceDecision(ctx,queued,"frozen","matched",YES);
    }
    return CjguiCommandSourceDecision(ctx,queued,"frozen","published_declaration",NO);
}
