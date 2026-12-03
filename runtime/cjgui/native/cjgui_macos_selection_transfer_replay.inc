static BOOL CjguiDispatchRetainedOriginalModalEvent(CJGuiInternalSession *ctx,NSEvent *event) {
    CjguiOriginalCommandKey *input=ctx.interpretingOriginalCommandKey;
    if(!input || input.dependency!=CjguiOriginalKeyModalExit || input.phase!=1 ||
        input.event!=event || input.originalDefaultDispatched || !CjguiModalExitSourceMatches(ctx,input.modalExit))return NO;
    input.originalDefaultDispatched=YES;
    // Command-key equivalents enter through NSApplication before Window.
    // Resume that same synchronous system route for the held NSEvent; do not
    // post/recreate an event or directly manufacture paste/text callbacks.
    if(input.capturedKeyEquivalent)[NSApp sendEvent:event];
    else [(CJGuiInternalWindow *)ctx.window dispatchRetainedOriginalModalEvent:event];
    return YES;
}
static BOOL CjguiDispatchRetainedOriginalKeyUp(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input) {
    if(!ctx || ctx.interpretingOriginalCommandKey!=input || input.phase!=1 || input.originalDefaultDispatched ||
        input.event.type!=NSEventTypeKeyUp || input.window!=ctx.window || input.event.window!=ctx.window ||
        input.origin.sessionGeneration!=ctx.sessionGeneration || NSApp.keyWindow!=ctx.window ||
        !CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) ||
        !CjguiOriginalKeyMatchesCurrentSource(ctx,input,input.branch.result))return NO;
    input.originalDefaultDispatched=YES;
    [(CJGuiInternalWindow *)ctx.window dispatchRetainedOriginalKeyUp:input.event];
    return YES;
}


static BOOL CjguiSelectionTransferRetainInput(CJGuiInternalSession *ctx, uint32_t kind,
    id payload, NSRange selectedRange, NSRange replacementRange) {
    CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
    if (!capsule || !ctx.selectionTransferId || capsule.transferId != ctx.selectionTransferId || !payload)
        return NO;
    uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
    if (!CjguiSelectionTransferCellState(ctx.rendererSessionToken, capsule.transferId, &state, NULL) ||
        (state != CJGUI_SELECTION_TRANSFER_FINALIZING && state != CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED))
        return NO;
    uint64_t cost = CjguiSelectionTransferInputCost(kind, payload);
    if (cost == UINT64_MAX || capsule.retainedInputs.count >= kCjguiSelectionTransferRetainedInputCapacity ||
        cost > kCjguiSelectionTransferRetainedInputByteCapacity -
            MIN(capsule.retainedInputBytes, (uint64_t)kCjguiSelectionTransferRetainedInputByteCapacity)) {
        capsule.recoveryFailed = YES;
        return NO;
    }
    if (cjgui_internal_renderer_selection_transfer_retain(ctx.rendererSessionToken, capsule.transferId) !=
        CJGUI_INTERNAL_RENDERER_OK) return NO;
    CjguiSelectionTransferRetainedInput *input = [CjguiSelectionTransferRetainedInput new];
    input.kind = kind;
    if (kind == 1) input.payload = payload;
    else if ([payload isKindOfClass:[NSAttributedString class]]) input.payload = [payload copy];
    else if ([payload conformsToProtocol:@protocol(NSCopying)]) input.payload = [payload copy];
    else input.payload = payload;
    input.selectedRange = selectedRange;
    input.replacementRange = replacementRange;
    // The temporary B installation must never become an input basis. Queries
    // and callbacks during the decision still belong to the captured A.
    input.baseSelection = capsule.aSelection;
    [capsule.retainedInputs addObject:input];
    capsule.retainedInputBytes += cost;
    if (kind == 1) CjguiEarlyKeyTrace(ctx, payload, "transfer_retained", state);
    return YES;
}

CjguiInternalRendererStatus cjgui_internal_renderer_bind_caret_selection_transfer(
    uint64_t session,uint64_t transferId,uint64_t generation,
    uint64_t sequence,uint64_t previousSequence) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *capsule=ctx.selectionTransferCapsule;
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        CjguiCaretInputBranch *branch=active.caretInputBranch;
        CjguiCaretInputSnapshot *source=branch.result;
        uint32_t state=0;
        if (getenv("CJGUI_TRACE_IME_PUMP") && strcmp(getenv("CJGUI_TRACE_IME_PUMP"),"1")==0) {
            uint64_t mask=0;
#define CJGUI_BIND_DIAG(bit, condition) do { if (!(condition)) mask |= UINT64_C(1)<<(bit); } while(0)
            CJGUI_BIND_DIAG(0,capsule && capsule.transferId==transferId && ctx.selectionTransferId==transferId);
            CJGUI_BIND_DIAG(1,active && branch.valid && ctx.caretInputBranch==branch);
            CJGUI_BIND_DIAG(2,generation==ctx.sessionGeneration && active.inputSessionGeneration==generation);
            CJGUI_BIND_DIAG(3,sequence && active.inputSequence==sequence && active.inputPreviousSequence==previousSequence);
            CJGUI_BIND_DIAG(4,branch.settledSequence==previousSequence && previousSequence!=UINT64_MAX && sequence==previousSequence+1);
            CJGUI_BIND_DIAG(5,CjguiCaretSnapshotMatchesActual(ctx,source));
            CJGUI_BIND_DIAG(6,capsule.proxy==source.proxy);
            CJGUI_BIND_DIAG(7,capsule.aProxyGeneration==source.proxyGeneration);
            CJGUI_BIND_DIAG(8,capsule.aSelectionRevision==source.selectionRevision);
            CJGUI_BIND_DIAG(9,capsule.aOwnedTextSessionBindingEpoch==source.candidate.bindingEpoch);
            CJGUI_BIND_DIAG(10,capsule.aNodeId==source.candidate.nodeId && capsule.aResourceId==source.candidate.resourceId);
            CJGUI_BIND_DIAG(11,capsule.aObservedAckSequence==source.acceptedSequence && capsule.aObservedAckVersion==source.acceptedVersion);
            CJGUI_BIND_DIAG(12,!active.caretEditApplied || (capsule.bInputBasis && capsule.bInputBasis.candidate.ownerVersion==active.caretEditAfterVersion && capsule.bInputBasis.candidate.contextEpoch==source.candidate.contextEpoch && capsule.bInputBasis.candidate.windowInstanceToken==source.candidate.windowInstanceToken));
            CJGUI_BIND_DIAG(13,NSEqualRanges(capsule.aSelection,source.selection));
            CJGUI_BIND_DIAG(14,CjguiSelectionTransferCellState(session,transferId,&state,NULL) && state==CJGUI_SELECTION_TRANSFER_PREPARING);
#undef CJGUI_BIND_DIAG
            CjguiInstalledRangeState *actual=ctx.installedRangeBasis;
            NSString *signature=[NSString stringWithFormat:@"%llu:%llu:%llu:%llu:%llu:%llu",generation,sequence,previousSequence,mask,source.candidate.nonce,actual.candidate.nonce];
            if(ctx.caretAssociationTraceCount<16 && ![ctx.caretAssociationTraceSignature isEqualToString:signature]) {
                ctx.caretAssociationTraceSignature=signature;ctx.caretAssociationTraceCount++;
                fprintf(stderr,"CJGUI_CARET_ASSOCIATION generation=%llu sequence=%llu previous=%llu mask=%llu active_sequence=%llu active_previous=%llu settled=%llu origin_nonce=%llu result_nonce=%llu result_binding=%llu result_node=%llu result_proxy=%llu result_revision=%llu result_ack=%llu result_version=%lld result_selection=%lu:%lu capsule_nonce=%llu capsule_binding=%llu capsule_node=%llu capsule_proxy=%llu capsule_revision=%llu capsule_ack=%llu capsule_version=%lld capsule_selection=%lu:%lu actual_nonce=%llu actual_binding=%llu actual_node=%llu actual_proxy=%llu actual_revision=%llu actual_ack=%llu actual_version=%lld\n",
                    generation,sequence,previousSequence,mask,active.inputSequence,active.inputPreviousSequence,branch.settledSequence,branch.origin.candidate.nonce,
                    source.candidate.nonce,source.candidate.bindingEpoch,source.candidate.nodeId,source.proxyGeneration,source.selectionRevision,source.acceptedSequence,source.acceptedVersion,(unsigned long)source.selection.location,(unsigned long)source.selection.length,
                    capsule.aInstalledRangeBasis.candidate.nonce,capsule.aOwnedTextSessionBindingEpoch,capsule.aNodeId,capsule.aProxyGeneration,capsule.aSelectionRevision,capsule.aObservedAckSequence,capsule.aObservedAckVersion,(unsigned long)capsule.aSelection.location,(unsigned long)capsule.aSelection.length,
                    actual.candidate.nonce,actual.candidate.bindingEpoch,actual.candidate.nodeId,ctx.installedRangeProxyGeneration,ctx.composableSceneOverlay.installedRangeSelectionRevision,ctx.installedRangeObservedAckSequence,ctx.installedRangeObservedAckVersion);
            }
        }
        if(!capsule || capsule.transferId!=transferId || ctx.selectionTransferId!=transferId ||
            !active || !branch.valid || ctx.caretInputBranch!=branch ||
            generation!=ctx.sessionGeneration || active.inputSessionGeneration!=generation ||
            !sequence || active.inputSequence!=sequence || active.inputPreviousSequence!=previousSequence ||
            branch.settledSequence!=previousSequence || previousSequence==UINT64_MAX ||
            sequence!=previousSequence+1 || !CjguiCaretSnapshotMatchesActual(ctx,source) ||
            capsule.proxy!=source.proxy || capsule.aProxyGeneration!=source.proxyGeneration ||
            capsule.aSelectionRevision!=source.selectionRevision ||
            capsule.aOwnedTextSessionBindingEpoch!=source.candidate.bindingEpoch ||
            capsule.aNodeId!=source.candidate.nodeId || capsule.aResourceId!=source.candidate.resourceId ||
            capsule.aObservedAckSequence!=source.acceptedSequence ||
            capsule.aObservedAckVersion!=source.acceptedVersion ||
            (active.caretEditApplied && (!capsule.bInputBasis ||
                capsule.bInputBasis.candidate.ownerVersion!=active.caretEditAfterVersion ||
                capsule.bInputBasis.candidate.contextEpoch!=source.candidate.contextEpoch ||
                capsule.bInputBasis.candidate.windowInstanceToken!=source.candidate.windowInstanceToken)) ||
            !NSEqualRanges(capsule.aSelection,source.selection) ||
            !CjguiSelectionTransferCellState(session,transferId,&state,NULL) ||
            state!=CJGUI_SELECTION_TRANSFER_PREPARING)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(capsule.caretInputBranch &&
            (capsule.caretInputBranch!=branch || capsule.caretInputSequence!=sequence))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#ifdef CJGUI_INTERNAL_TESTING
        if(ctx.testCaretBindRejectOnce) {
            ctx.testCaretBindRejectOnce=NO;ctx.testCaretConfirmationHoldCount++;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
#endif
        capsule.caretInputBranch=branch;capsule.caretInputSequence=sequence;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_bind_caret_projection_transfer(
    uint64_t session,uint64_t transferId,uint64_t generation,uint64_t sequence,uint64_t previousSequence) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInternalRendererStatus status=cjgui_internal_renderer_bind_caret_selection_transfer(
            session,transferId,generation,sequence,previousSequence);
        if(status!=CJGUI_INTERNAL_RENDERER_OK)return status;
        CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        if(!c.candidateSceneTransfer || c.ownerHandoff || active.caretEditApplied ||
            active.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
            !([active.formText isEqualToString:@"left"] || [active.formText isEqualToString:@"right"] ||
              [active.formText isEqualToString:@"up"] || [active.formText isEqualToString:@"down"] ||
              (active.residentCaretSource && ([active.formText isEqualToString:@"deleteBackward"] ||
                                             [active.formText isEqualToString:@"deleteForward"]))))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        c.caretProjectionSource=active.caretInputBranch.result;
        if(!CjguiCaretProjectionSourceIsCurrent(ctx,c)) {
            c.caretProjectionSource=nil;return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static void CjguiRecordCaretProjectionInstalledCommit(CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *c) {
    if(!c.caretProjectionSource)return;
    CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
    CjguiCaretInputBranch *branch=c.caretInputBranch;
    CjguiCaretInputSnapshot *a=c.caretProjectionSource;
    uint32_t state=0;uint8_t cancelled=0;
    CjguiCaretInputSnapshot *b=CjguiCaptureCaretInputSnapshot(ctx);
    if(!c.candidateSceneTransfer || !branch.valid || branch!=ctx.caretInputBranch || branch!=active.caretInputBranch ||
        branch.result!=a || active.caretEditApplied || c.caretInputSequence!=active.inputSequence ||
        active.inputSessionGeneration!=ctx.sessionGeneration || branch.settledSequence!=active.inputPreviousSequence ||
        !CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&state,&cancelled) ||
        state!=CJGUI_SELECTION_TRANSFER_COMMITTED || cancelled || !b || b.candidate.nonce!=c.transferId ||
        b.acceptedVersion!=a.acceptedVersion || b.candidate.contextEpoch!=a.candidate.contextEpoch ||
        b.candidate.windowInstanceToken!=a.candidate.windowInstanceToken ||
        b.proxyGeneration!=c.bInputBasis.proxyGeneration || b.selectionRevision!=c.bInputBasis.selectionRevision ||
        !CjguiCaretSnapshotMatchesActual(ctx,b))return;
    // Original producer, origin, sequence, settledSequence and held suffix do
    // not change. Only this same logical choice's real installed proxy moved.
    branch.result=b;
    if (active.residentCaretSource) active.residentProjectionResult=b;
    if(getenv("CJGUI_TRACE_IME_PUMP") && strcmp(getenv("CJGUI_TRACE_IME_PUMP"),"1")==0)
        fprintf(stderr,"CJGUI_CARET_PROJECTION_COMMITTED sequence=%llu previous=%llu settled=%llu origin_nonce=%llu A=%llu B=%llu owner=%lld\n",
            (unsigned long long)active.inputSequence,(unsigned long long)active.inputPreviousSequence,
            (unsigned long long)branch.settledSequence,(unsigned long long)branch.origin.candidate.nonce,
            (unsigned long long)a.candidate.nonce,(unsigned long long)b.candidate.nonce,(long long)b.acceptedVersion);
}

static BOOL CjguiPendingSelectionKeyIsDeclaredHistory(CJGuiInternalSession *ctx,NSEvent *event) {
    if(event.type!=NSEventTypeKeyDown || event.keyCode!=6 ||
        !(event.modifierFlags & NSEventModifierFlagCommand) ||
        (event.modifierFlags & (NSEventModifierFlagControl | NSEventModifierFlagOption))) return NO;
    NSString *history=(event.modifierFlags & NSEventModifierFlagShift)
        ? @"shortcut:shift+command+z" : @"shortcut:command+z";
    CJGuiInternalComposableSceneNode *active=[ctx.composableSceneOverlay activeFocusableNode];
    if(!active) return NO;
    // Chord reservation deliberately includes disabled declarations. This
    // dependency needs the enabled original command, before its producer
    // freezes its command source into the existing FIFO item. Legacy text
    // history declarations have no structural target token; their owner
    // authority comes from the separately checked installed prefix proof.
    for(CJGuiInternalComposableCommandMenuItem *entry in CjguiPublishedCommandSourceItems(ctx))
        if(entry.enabled && entry.focusScope==active.node.inputScope &&
            [entry.shortcut isEqualToString:history]) return YES;
    return NO;
}

static BOOL CjguiPendingSelectionInputFollowsCaretOwner(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *capsule,uint32_t kind,id payload) {
    CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
    CjguiCaretInputBranch *branch=capsule.caretInputBranch;
    if(!branch || !branch.valid || branch!=ctx.caretInputBranch || branch!=active.caretInputBranch ||
        capsule.caretInputSequence!=active.inputSequence ||
        active.inputSessionGeneration!=ctx.sessionGeneration ||
        branch.lastProducedSequence<=branch.settledSequence ||
        !CjguiCaretSnapshotMatchesActual(ctx,branch.result)) return NO;
    if(kind==2 || kind==3) return YES; // insert/marked callbacks retain their actual source below.
    if(kind==5 && [payload isEqual:@"selectAll"] &&
        ctx.composableSceneOverlay.activeNodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT)
        return YES;
    if(kind!=1 || ![payload isKindOfClass:[NSEvent class]]) return NO;
    NSEvent *event=payload;
    // An ordinary declared Undo/Redo is the same relative owner FIFO as its
    // predecessor. Keep it behind that command's bound Pending installation;
    // unrelated command/control/option actions still supersede the choice.
    if(CjguiPendingSelectionKeyIsDeclaredHistory(ctx,event)) return YES;
    if((event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl))!=0)
        return NO;
    // Relative arrows AND the delete keys join the native caret FIFO: both are
    // ordinary NAVIGATE intents whose target caret is exactly the dequeued
    // navigation this installation belongs to, so neither may cancel it.
    // Printable/line-break input reaches insertText/setMarkedText, which
    // reserves its bounded After copy before mutating any proxy. Other actions
    // still supersede this choice, and an unbound (pointer/external) choice is
    // refused above, so this cannot certify a selection nobody asked for.
    return (event.keyCode>=123 && event.keyCode<=126) ||
        event.keyCode==51 || event.keyCode==117 ||
        CjguiEventCanProduceOrdinaryTextRange(event);
}

// Returns YES when this producer must stop before changing the A/B proxy.
// The atomic cell orders ordinary input against Finalizing; a retained payload
// is kept on the main-thread capsule and carries one native reference until
// replay has been dispatched after a verified A restoration.
// Consult only the actual accepted target; a prepared B cannot change A's
// write permission before acceptance. Fresh forbidden input is never retained.
static BOOL CjguiAcceptedTextWriteIsReadOnly(CJGuiInternalSession *ctx) {
    CJGuiInternalComposableSceneNode *node = [ctx.composableSceneOverlay activeFocusableNode];
    return node && node.node.isReadOnly != 0 &&
        (CjguiComposableNodeIsTextInput(node.node.nodeKind) ||
         node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT);
}
static BOOL CjguiNativeInputMutatesText(uint32_t kind, id payload) {
    if (kind == 2 || kind == 3 || kind == 4) return YES;
    if (kind != 1 || ![payload isKindOfClass:[NSEvent class]]) return NO;
    NSEvent *event = payload;
    if (event.type != NSEventTypeKeyDown) return NO;
    if (event.modifierFlags & NSEventModifierFlagCommand)
        return event.keyCode == 6 || event.keyCode == 7 || event.keyCode == 9;
    return event.keyCode == 51 || event.keyCode == 117 ||
        CjguiEventCanProduceOrdinaryTextRange(event);
}
static BOOL CjguiSelectionTransferDeferNativeInput(CJGuiInternalSession *ctx, uint32_t kind,
    id payload, NSRange selectedRange, NSRange replacementRange) {
    if (CjguiAcceptedTextWriteIsReadOnly(ctx) && CjguiNativeInputMutatesText(kind, payload)) return YES;
    if (!ctx || !ctx.selectionTransferId) return NO;
    CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
    if (!capsule || capsule.transferId != ctx.selectionTransferId) return NO;
    CjguiOwnerSelectionHandoff *ownerH=capsule.ownerHandoff;
    if(ownerH.valid && ownerH==ctx.ownerSelectionHandoff && !ownerH.completed) {
        BOOL follows=(kind==2 || kind==3);
        // A whole-owner selector follows this original root on either the
        // presentation adapter or its real bounded/empty editable source.
        // The shared phase proof below precedes any local selection mutation.
        if(kind==5 && [payload isEqual:@"selectAll"] &&
            CjguiInstalledRangeBasisMatchesActual(ctx,ctx.composableSceneOverlay)) follows=YES;
        if(kind==1 && [payload isKindOfClass:[NSEvent class]]) {
            NSEvent *key=payload;
            follows=key.type==NSEventTypeKeyDown &&
                !(key.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl)) &&
                ((key.keyCode>=123 && key.keyCode<=126) || key.keyCode==51 || key.keyCode==117 ||
                 CjguiEventCanProduceOrdinaryTextRange(key));
            // A real declared history key belongs to this sealed owner
            // prefix only while its exact B and original A proof survive.
            // Enqueue/stamp keeps the original event and predecessor; the
            // shared Present/Finalizing gate still waits for real completion.
            if(CjguiPendingSelectionKeyIsDeclaredHistory(ctx,key)) follows=YES;
        }
        const char *reason="none";
        CjguiOwnerProducerPhase phase=CjguiOwnerHandoffProducerPhase(ctx,ownerH,&reason);
        CjguiTraceOwnerProducerPhaseOnce(ctx,ownerH,phase,follows ? reason : "unrelated_native_choice",1);
        uint32_t rootState=0;
        if(follows && phase!=CjguiOwnerProducerInvalid &&
            CjguiSelectionTransferCellState(ctx.rendererSessionToken,capsule.transferId,&rootState,NULL) &&
            (rootState==CJGUI_SELECTION_TRANSFER_PENDING ||
             phase==CjguiOwnerProducerInstalledOwnB)) return NO;
        if(!follows || phase==CjguiOwnerProducerInvalid)
            CjguiRetireOwnerHandoff(ctx,ownerH,follows ? reason : "unrelated_native_choice");
    }
    uint32_t prefixState=0;
    if(CjguiSelectionTransferCellState(ctx.rendererSessionToken,ctx.selectionTransferId,&prefixState,NULL) &&
        prefixState==CJGUI_SELECTION_TRANSFER_PENDING &&
        CjguiPendingSelectionInputFollowsCaretOwner(ctx,capsule,kind,payload)) return NO;
    uint32_t admission = CJGUI_SELECTION_INPUT_STALE;
    CjguiInternalRendererStatus status = cjgui_internal_renderer_selection_transfer_admit_input(
        ctx.rendererSessionToken, ctx.selectionTransferId, &admission);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return NO;
    if (admission == CJGUI_SELECTION_INPUT_ALLOW) {
        // Pending was atomically aborted before this producer edits A. Retire
        // B immediately on main; a later prepare/install call cannot revive it.
        CjguiCancelSelectionTransferBPreparation(capsule);
        return NO;
    }
    if (admission == CJGUI_SELECTION_INPUT_RETAINED_CANCEL) {
        return CjguiSelectionTransferRetainInput(ctx, kind, payload, selectedRange, replacementRange);
    }
    if (admission == CJGUI_SELECTION_INPUT_RECOVERY_BLOCKED) {
        return CjguiSelectionTransferRetainInput(ctx, kind, payload, selectedRange, replacementRange);
    }
    return NO;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_replay_input(
    uint64_t session, uint64_t transferId) {
    if (!transferId) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        if (!capsule || capsule.transferId != transferId || ctx.selectionTransferId != transferId ||
            !overlay || capsule.overlay != overlay || capsule.proxy != overlay.inputProxy ||
            capsule.recoveryFailed ||
            CjguiSelectionTransferCellState(session, transferId, NULL, NULL) == NO)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
        if (!CjguiSelectionTransferCellState(session, transferId, &state, NULL) ||
            state != CJGUI_SELECTION_TRANSFER_ABORTED)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCancelSelectionTransferBPreparation(capsule);
        // Pending can be defeated by an A input which is then legally handled.
        // With nothing held, retiring a decision must not restore or compare
        // away that newer input. No proxy mutation occurs in this branch.
        if (capsule.retainedInputs.count == 0) {
            if (capsule.preparedOverlay && capsule.preparedOverlay.inputProxy != overlay.inputProxy) {
                [capsule.preparedOverlay.inputScrollProxy removeFromSuperview];
                capsule.preparedOverlay.inputProxy.delegate=nil;
                ((CJGuiInternalComposableInputProxy *)capsule.preparedOverlay.inputProxy).composableOverlay=nil;
            }
            CjguiOwnerSelectionHandoff *h = capsule.ownerHandoff;
            // Retire the aborted paint choice while the acknowledged range
            // edit still owns the installed A. The same handoff can then
            // bind a fresh choice before the next original key.
            if (h == ctx.ownerSelectionHandoff && h.rangeNonce &&
                h.transferId == transferId && !h.installedB && !h.installedBCommitted &&
                ctx.selectionTransferCapsule == capsule && ctx.selectionTransferId == transferId &&
                CjguiOwnerHandoffAuthorizesCandidateSource(ctx, h.afterVersion, h.choiceRevision)) {
                h.transferId = 0;
                capsule.ownerHandoff = nil;
            }
            ctx.selectionTransferCapsule = nil;
            ctx.selectionTransferId = 0;
            return cjgui_internal_renderer_selection_transfer_release(session, transferId);
        }
        if (ctx.composableSceneVersion != capsule.aSceneVersion ||
            overlay.activeNodeId != capsule.aNodeId || overlay.activeProjectionVersion != capsule.aProjectionVersion ||
            overlay.activeNodeResourceId != capsule.aResourceId || overlay.activeNodeKind != capsule.aNodeKind ||
            ctx.window.firstResponder != capsule.firstResponder ||
            !NSEqualRanges(capsule.proxy.selectedRange, capsule.aSelection))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSData *actual = [capsule.proxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        NSData *expected = [capsule.aBody.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        if (!actual || !expected || ![actual isEqualToData:expected])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        for (CjguiSelectionTransferRetainedInput *input in [capsule.retainedInputs copy]) {
            if (input.kind == 1) CjguiEarlyKeyTrace(ctx, input.payload, "transfer_replay", state);
            if (input.kind == 1 && [input.payload isKindOfClass:[NSEvent class]]) {
                [NSApp sendEvent:(NSEvent *)input.payload];
            } else if (input.kind == 2) {
                [capsule.proxy setSelectedRange:input.baseSelection];
                [capsule.proxy insertText:input.payload replacementRange:input.replacementRange];
            } else if (input.kind == 3) {
                [capsule.proxy setSelectedRange:input.baseSelection];
                [capsule.proxy setMarkedText:input.payload selectedRange:input.selectedRange
                    replacementRange:input.replacementRange];
            } else if (input.kind == 4) {
                [capsule.proxy setSelectedRange:input.baseSelection];
                [capsule.proxy insertText:input.payload replacementRange:input.replacementRange];
            } else if (input.kind == 5) {
                [capsule.proxy selectAll:nil];
            } else {
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            }
            (void)cjgui_internal_renderer_selection_transfer_release(session, transferId);
        }
        [capsule.retainedInputs removeAllObjects];
        capsule.retainedInputBytes = 0;
        if (capsule.preparedOverlay && capsule.preparedOverlay.inputProxy != ctx.composableSceneOverlay.inputProxy) {
            [capsule.preparedOverlay.inputScrollProxy removeFromSuperview];
            capsule.preparedOverlay.inputProxy.delegate=nil;
            ((CJGuiInternalComposableInputProxy *)capsule.preparedOverlay.inputProxy).composableOverlay=nil;
        }
        ctx.selectionTransferCapsule = nil;
        ctx.selectionTransferId = 0;
        (void)cjgui_internal_renderer_selection_transfer_release(session, transferId); // native capsule reference
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static CjguiInternalRendererStatus CjguiDiscardSelectionTransferCapsuleOnMain(
    CJGuiInternalSession *ctx, CjguiSelectionTransferCapsule *capsule,
    uint64_t transferId, uint64_t generation) {
        if (!CjguiIsMainThread()) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        uint64_t session = ctx.rendererSessionToken;
        if (!ctx || !capsule || !transferId || !generation || ctx.destroyed ||
            CjguiLookupSession(session) != ctx || ctx.sessionGeneration != generation ||
            ctx.selectionTransferCapsule != capsule || ctx.selectionTransferId != transferId)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint64_t discardPhase = CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_BEGIN, 338, 0);
        @try {
        uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
        if (!capsule || capsule.transferId != transferId || ctx.selectionTransferId != transferId ||
            !CjguiSelectionTransferCellState(session, transferId, &state, NULL) ||
            state != CJGUI_SELECTION_TRANSFER_COMMITTED || capsule.retainedInputs.count != 0)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        // After commit, A's private view has no remaining input or rollback
        // duty. Keep its layout graph available to any retained painter, but
        // detach the view so releasing its scroll hierarchy cannot trigger
        // layout for the old screen on AppKit's main thread.
        if (capsule.aNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            capsule.aBody.length >= 1024) {
            CJGuiInternalComposableSceneOverlay *retired = capsule.bPreparation.preparedOverlay ?: capsule.preparedOverlay;
            CJGuiInternalComposableInputProxy *proxy = (id)retired.inputProxy;
            NSTextView *active = ctx.composableSceneOverlay.inputProxy;
            NSTextContainer *container = proxy.textContainer;
            if (proxy && proxy == capsule.proxy && proxy != active && proxy != ctx.window.firstResponder &&
                container.textView == proxy && container != active.textContainer &&
                proxy.layoutManager != active.layoutManager) {
                proxy.delegate = nil;
                proxy.composableOverlay = nil;
                container.textView = nil;
                if (getenv("CJGUI_TEXT_PREPARE_TRACE"))
                    fprintf(stderr, "CJGUI_RETIRED_MULTILINE_VIEW_DETACHED transfer=%llu\n",
                        (unsigned long long)transferId);
            }
        }
        CjguiCancelSelectionTransferBPreparation(capsule);
        if (capsule.preparedOverlay && capsule.preparedOverlay.inputProxy != ctx.composableSceneOverlay.inputProxy) {
            [capsule.preparedOverlay.inputScrollProxy removeFromSuperview];
            capsule.preparedOverlay.inputProxy.delegate=nil;
            ((CJGuiInternalComposableInputProxy *)capsule.preparedOverlay.inputProxy).composableOverlay=nil;
        }
        // AppKit teardown may re-enter. The captured strong capsule is ours;
        // never clear a replacement context/capsule or release its cell.
        if (ctx.destroyed || CjguiLookupSession(session) != ctx ||
            ctx.sessionGeneration != generation || ctx.selectionTransferCapsule != capsule ||
            ctx.selectionTransferId != transferId)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        ctx.selectionTransferCapsule = nil;
        ctx.selectionTransferId = 0;
        return cjgui_internal_renderer_selection_transfer_release(session, transferId);
        } @finally {
            CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_END, 338, discardPhase);
        }
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_discard_capsule(
    uint64_t session, uint64_t transferId) {
    if (!transferId) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        return CjguiDiscardSelectionTransferCapsuleOnMain(ctx, ctx.selectionTransferCapsule,
            transferId, ctx.sessionGeneration);
    });
}


static CjguiInternalRendererStatus CjguiReadActiveInstalledRangeReceiptOnMain(
    CJGuiInternalSession *ctx, uint64_t nonce, CjguiInternalInstalledRangeReceipt *outReceipt) {
    CjguiInstalledRangeState *state = ctx.installedRangeBasis;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!state || state.candidate.nonce != nonce || !state.active || state.chainClosed ||
        !overlay || !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) ||
        ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent || ctx.pumpedInstalledRangeIntent ||
        ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
        overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight ||
        overlay.sourceInputParked || overlay.installedRangeSelectionRevision == UINT64_MAX)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding
        allowLossyConversion:NO];
    if (!actual || ![actual isEqualToData:state.sourceUtf8] ||
        state.candidate.sourceEndByte < state.candidate.sourceStartByte ||
        state.candidate.sourceEndByte - state.candidate.sourceStartByte != actual.length)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
        if (CjguiQueuedCaretSuccessorOfInflight(ctx,queued)) continue;
        if (queued.nodeId == state.candidate.nodeId && queued.resourceId == state.candidate.resourceId &&
            queued.projectionVersion == state.candidate.installedSceneVersion &&
            (queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
             queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED ||
             queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
             queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION ||
             queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE))
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    CjguiInternalInstalledRangeCandidate c = state.candidate;
    outReceipt->nonce = c.nonce;
    outReceipt->rendererSessionGeneration = c.rendererSessionGeneration;
    outReceipt->windowInstanceToken = c.windowInstanceToken;
    outReceipt->bindingEpoch = c.bindingEpoch;
    outReceipt->contextEpoch = c.contextEpoch;
    outReceipt->mirrorRevision = c.mirrorRevision;
    outReceipt->ownerVersion = c.ownerVersion;
    outReceipt->installedSceneVersion = c.installedSceneVersion;
    outReceipt->nodeId = c.nodeId;
    outReceipt->resourceId = c.resourceId;
    outReceipt->sourceStartByte = c.sourceStartByte;
    outReceipt->sourceEndByte = c.sourceEndByte;
    outReceipt->proxyGeneration = state.proxyGeneration;
    outReceipt->selectionRevision = overlay.installedRangeSelectionRevision;
    outReceipt->actualSelectionStart16 = (uint32_t)MIN(overlay.inputProxy.selectedRange.location, UINT32_MAX);
    outReceipt->actualSelectionEnd16 = (uint32_t)MIN(NSMaxRange(overlay.inputProxy.selectedRange), UINT32_MAX);
    outReceipt->acceptedSequence = ctx.installedRangeObservedAckSequence;
    outReceipt->acceptedVersion = ctx.installedRangeObservedAckVersion >= 0
        ? ctx.installedRangeObservedAckVersion : c.ownerVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_active_receipt(
    uint64_t session, uint64_t nonce, CjguiInternalInstalledRangeReceipt *outReceipt) {
    if (!nonce || !outReceipt) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(outReceipt, 0, sizeof(*outReceipt));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        return CjguiReadActiveInstalledRangeReceiptOnMain(ctx, nonce, outReceipt);
    });
}

// Pure read: current accepted capture and historical resident installation are
// checked in one main-thread observation. The receipt's installedScene stays
// historical; this does not renew, arm or authorize any owner choice.
CjguiInternalRendererStatus cjgui_internal_renderer_unchanged_capture_receipt(
    uint64_t session, uint64_t nonce, uint64_t acceptedScene, uint64_t gesture,
    uint64_t nodeId, int64_t resourceId, uint64_t captureBinding,
    CjguiInternalInstalledRangeReceipt *outReceipt) {
    if (!nonce || !acceptedScene || !gesture || !nodeId || !captureBinding || !outReceipt)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(outReceipt, 0, sizeof(*outReceipt));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
        if (ctx.closeRequested || ctx.composableSceneVersion != acceptedScene ||
            !o.pointerCaptureActive || o.pointerCaptureGestureEpoch != gesture ||
            o.pointerCaptureNodeId != nodeId || o.pointerCaptureResourceId != resourceId ||
            o.pointerCaptureNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
            o.pointerCaptureContinuation || ctx.ownerSelectionHandoff)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CJGuiInternalComposableSceneNode *target = nil;
        for (CJGuiInternalComposableSceneNode *n in o.nodes) {
            if (n.node.nodeId == nodeId && n.node.resourceId == resourceId) { target=n; break; }
        }
        if (!target || target.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
            target.node.acceptedBindingEpoch != captureBinding ||
            target.node.semanticIncarnation != ctx.selectionReceiptFocusSemanticIncarnation ||
            ![(target.semanticId ?: @"") isEqualToString:ctx.selectionReceiptFocusSemanticId ?: @""] ||
            ![(target.semanticBindingKey ?: @"") isEqualToString:ctx.selectionReceiptFocusSemanticBindingKey ?: @""] ||
            ![[target.value dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO]
                isEqualToData:ctx.installedRangeBasis.sourceUtf8])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        return CjguiReadActiveInstalledRangeReceiptOnMain(ctx, nonce, outReceipt);
    });
}
