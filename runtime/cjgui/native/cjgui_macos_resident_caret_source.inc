// Accepted resident text and caret authority across focus and owner edits.

static BOOL CjguiResidentRangeOwnsPostBody(CJGuiInternalSession *ctx,
    CjguiResidentTextSource *resident, CjguiInstalledRangeIntentState *state) {
    CjguiCaretInputSnapshot *a=resident.source;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    return state && state.localEditRecorded && !state.settled &&
        state.localEditProxy==a.proxy && state.localEditBindingEpoch==a.candidate.bindingEpoch &&
        state.localEditNodeId==a.candidate.nodeId && state.localEditResourceId==a.candidate.resourceId &&
        state.value.nonce==a.candidate.nonce && state.value.proxyGeneration==a.proxyGeneration &&
        state.value.seq>a.acceptedSequence && state.localEditGeneration==o.activeLocalEditGeneration &&
        [state.postBody isEqualToData:[o.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding]];
}

static BOOL CjguiResidentTextSourceMatchesActual(CJGuiInternalSession *ctx,
    CjguiResidentTextSource *resident) {
    if (!resident || !resident.source || !ctx || ctx.destroyed ||
        ctx.installedRangeBasis.selectionTransferId!=resident.transferId ||
        !CjguiInstalledRangeBasisMatchesActual(ctx,ctx.composableSceneOverlay)) return NO;
    CjguiCaretInputSnapshot *a=resident.source;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    if (basis.candidate.nonce!=a.candidate.nonce || basis.proxy!=a.proxy ||
        basis.candidate.windowInstanceToken!=a.candidate.windowInstanceToken ||
        basis.candidate.contextEpoch!=a.candidate.contextEpoch ||
        basis.candidate.bindingEpoch!=a.candidate.bindingEpoch ||
        ctx.installedRangeProxyGeneration!=a.proxyGeneration) return NO;
    if (CjguiFrozenCaretSourceMatchesActual(ctx,a)) return YES;
    // A real single-use reservation can already have changed the proxy while
    // its original owner/FIFO ACK is in flight. Static A equality must not
    // retire that admitted producer; its recorded mutation now owns the tail.
    if (CjguiResidentRangeOwnsPostBody(ctx,resident,ctx.installedRangeReservation) ||
        CjguiResidentRangeOwnsPostBody(ctx,resident,ctx.pumpedInstalledRangeIntent) ||
        CjguiResidentRangeOwnsPostBody(ctx,resident,ctx.claimedInstalledRangeIntent)) return YES;
    for (CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
        if (CjguiResidentRangeOwnsPostBody(ctx,resident,q.installedRangeIntent)) return YES;
    return NO;
}

static BOOL CjguiResidentViewportInNodes(CjguiResidentTextSource *resident, NSArray *nodes) {
    CJGuiInternalComposableSceneNode *container=nil;
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (node.node.nodeId==resident.source.candidate.nodeId) return NO;
        if (node.node.nodeId==resident.viewportNode) container=node;
    }
    return container && container.node.resourceId==resident.viewportResource &&
        container.node.nodeKind==resident.viewportKind;
}

static CjguiCaretInputSnapshot *CjguiPendingOwnerCaretSource(CJGuiInternalSession *ctx) {
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    if(h.valid && !h.completed && h.branch.valid && ctx.caretInputBranch==h.branch)
        return h.branch.result;
    CJGuiInternalQueuedInteraction *edit=ctx.activeCaretNavigation;
    if(edit.caretEditApplied && edit.caretInputBranch.valid && ctx.caretInputBranch==edit.caretInputBranch) {
        CjguiCaretInputSnapshot *installed=edit.caretInstalledResult;
        CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
        if(installed && installed.acceptedVersion==edit.caretEditAfterVersion &&
            installed.candidate.ownerVersion==edit.caretEditAfterVersion &&
            ctx.installedRangeObservedAckVersion==installed.acceptedVersion && basis.hasReceipt &&
            basis.selectionTransferId==installed.candidate.nonce &&
            CjguiFrozenCaretSourceMatchesActual(ctx,installed)) return installed;
        return edit.caretInputBranch.result;
    }
    return nil;
}

CjguiInternalRendererStatus cjgui_internal_renderer_parked_text_input_focus(uint64_t session,
    uint64_t window,uint64_t context,uint64_t node,int64_t resource,uint32_t kind) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiCaretInputSnapshot *a=CjguiPendingOwnerCaretSource(ctx);
        BOOL resident=NO;
        if (!a && ctx.composableSceneOverlay.sourceInputParked &&
            CjguiResidentTextSourceMatchesActual(ctx,ctx.residentTextSource)) {
            a=ctx.residentTextSource.source;resident=YES;
        }
        return a && a.candidate.windowInstanceToken==window && a.candidate.contextEpoch==context &&
            a.candidate.nodeId==node && a.candidate.resourceId==resource && a.nodeKind==kind &&
            (resident || CjguiFrozenCaretSourceMatchesActual(ctx,a))
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    });
}

static void CjguiAdvanceCaretInputFromOwnerRangeAck(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *state, CjguiInternalInstalledRangeIntent value) {
    BOOL ownerFirst = value.flags == kCjguiInstalledRangeOwnerFirstPasteWithChoice;
    NSData *actualBody = ownerFirst ? state.preBody : state.postBody;
    CjguiCaretInputBranch *caret=state.caretInputBranch;
    if(!ownerFirst && caret.valid && caret.result.candidate.nonce==value.nonce &&
        caret.result.proxyGeneration==value.proxyGeneration &&
        caret.result.acceptedSequence==value.previousSeq &&
        [caret.result.body isEqualToData:state.preBody] &&
        ctx.composableSceneOverlay.installedRangeSelectionRevision==value.selectionRevision) {
        // Only this exact range's real owner result advances the prefix.
        CjguiCaretInputSnapshot *after=CjguiCaptureCaretInputSnapshot(ctx);
        if(after && [after.body isEqualToData:state.postBody]) caret.result=after;
    }
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    if(h.valid && !h.completed && !h.sealed && h.branch.valid &&
        ctx.caretInputBranch==h.branch && h.rangeNonce==value.nonce &&
        h.cutoffRange==value.seq && h.generation==value.rendererSessionGeneration &&
        h.windowToken==value.windowInstanceToken && h.contextEpoch==value.contextEpoch &&
        h.initialA.candidate.nonce==value.nonce &&
        [h.initialA.body isEqualToData:actualBody]) {
        // This exact cutoff ACK advances the installed source extent. Keep
        // every producer's original snapshot immutable; only the branch's
        // result receives the real ACK receipt. A later scene/mirror cannot
        // reconstruct it, and a body/selection/focus change cannot borrow it.
        CjguiCaretInputSnapshot *a=h.initialA;
        CjguiCaretInputSnapshot *after=CjguiCaptureCaretInputSnapshot(ctx);
        if(!after)return;
        CjguiInternalInstalledRangeCandidate before=a.candidate,next=after.candidate;
        if(after.acceptedSequence==value.seq &&
            after.acceptedVersion==ctx.installedRangeObservedAckVersion &&
            next.nonce==before.nonce && next.rendererSessionGeneration==before.rendererSessionGeneration &&
            next.windowInstanceToken==before.windowInstanceToken && next.contextEpoch==before.contextEpoch &&
            next.bindingEpoch==before.bindingEpoch && next.nodeId==before.nodeId &&
            next.resourceId==before.resourceId && after.proxy==a.proxy &&
            after.proxyGeneration==a.proxyGeneration && after.nodeKind==a.nodeKind &&
            after.selectionRevision==a.selectionRevision && NSEqualRanges(after.selection,a.selection) &&
            [after.body isEqualToData:actualBody]) {
            h.branch.result=after;
        }
    }
    CjguiOriginalCommandKey *producer=state.custodyProducer;
    CjguiCaretInputSnapshot *source=state.custodySource;
    if(producer.phase==2 && producer.branch==caret && caret.valid && ctx.caretInputBranch==caret &&
        source && source.candidate.nonce==value.nonce && source.proxyGeneration==value.proxyGeneration &&
        source.acceptedSequence==value.previousSeq && source.acceptedVersion==value.observedAckVersion &&
        [source.body isEqualToData:state.preBody] && [caret.result.body isEqualToData:state.postBody] &&
        caret.result.acceptedSequence==value.seq &&
        caret.result.acceptedVersion==ctx.installedRangeObservedAckVersion) {
        state.custodyAck=caret.result;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=q.originalCommandKey;
            if(input.phase!=0 || input.refusalReason || input.waitingRange!=state ||
                !CjguiSameOriginalKeyRoot(input,producer))continue;
            if(h.valid && !h.completed && h.branch==caret && h.rangeNonce==value.nonce &&
                h.cutoffRange==value.seq && h.beforeVersion==source.acceptedVersion &&
                h.generation==value.rendererSessionGeneration && h.windowToken==value.windowInstanceToken &&
                h.contextEpoch==value.contextEpoch && h.bindingEpoch==value.bindingEpoch &&
                [h.initialA.body isEqualToData:state.postBody])input.waitingHandoff=h;
            else if(!h || h.completed)input.waitingRange=nil; // the genuine in-place native ACK needs no new installation
            else input.refusalReason=@"original_range_ACK_has_unrelated_owner_handoff";
        }
    }

}

static BOOL CjguiCaretSnapshotAuthorityMatchesActual(CJGuiInternalSession *ctx,
    CjguiCaretInputSnapshot *snapshot) {
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    if(!snapshot || !CjguiInstalledRangeBasisIdentityMatchesActual(ctx,overlay) ||
        ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent ||
        ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ||
        basis.candidate.nonce!=snapshot.candidate.nonce ||
        basis.candidate.windowInstanceToken!=snapshot.candidate.windowInstanceToken ||
        basis.candidate.contextEpoch!=snapshot.candidate.contextEpoch ||
        basis.candidate.bindingEpoch!=snapshot.candidate.bindingEpoch ||
        basis.candidate.sourceStartByte!=snapshot.candidate.sourceStartByte ||
        basis.candidate.sourceEndByte!=snapshot.candidate.sourceEndByte ||
        overlay.inputProxy!=snapshot.proxy ||
        ctx.installedRangeProxyGeneration!=snapshot.proxyGeneration ||
        overlay.installedRangeSelectionRevision!=snapshot.selectionRevision ||
        ctx.installedRangeObservedAckSequence!=snapshot.acceptedSequence ||
        ctx.installedRangeObservedAckVersion!=snapshot.acceptedVersion) return NO;
    return YES;
}

static BOOL CjguiCaretSnapshotMatchesActual(CJGuiInternalSession *ctx,
    CjguiCaretInputSnapshot *snapshot) {
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    if(!CjguiCaretSnapshotAuthorityMatchesActual(ctx,snapshot) || overlay.inputProxy.hasMarkedText ||
        overlay.compositionTerminalInFlight ||
        !NSEqualRanges(overlay.inputProxy.selectedRange,snapshot.selection)) return NO;
    NSData *actual=[overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    return actual && [actual isEqualToData:snapshot.body] && [actual isEqualToData:basis.sourceUtf8];
}

// Custody is distinct from accepted screen geometry. Only this exact actual
// predecessor can let a relative selector leave the existing FIFO without A's paint node.
static BOOL CjguiResidentCaretSnapshotIsActual(CJGuiInternalSession *ctx,CjguiCaretInputSnapshot *a) {
    CjguiResidentTextSource *resident=ctx.residentTextSource;
    CjguiCaretInputSnapshot *r=resident.source;
    return a && r && ctx.composableSceneOverlay.sourceInputParked &&
        CjguiResidentTextSourceMatchesActual(ctx,resident) &&
        CjguiResidentViewportInNodes(resident,ctx.composableNodes) &&
        CjguiCaretSnapshotMatchesActual(ctx,a) &&
        a.candidate.nonce==r.candidate.nonce && a.proxy==r.proxy &&
        a.proxyGeneration==r.proxyGeneration && a.selectionRevision==r.selectionRevision &&
        a.acceptedVersion==r.acceptedVersion && a.acceptedSequence==r.acceptedSequence &&
        NSEqualRanges(a.selection,r.selection) && [a.body isEqualToData:r.body];
}

// Read only the current actually dequeued resident selector. Frozen A remains
// immutable; a preparation-only real B is separately recorded by its original
// projection-transfer commit, never inferred from the currently visible body.
CjguiInternalRendererStatus cjgui_internal_renderer_resident_caret_source(uint64_t session,
    uint64_t generation,uint64_t sequence,uint64_t previous,int64_t *meta,
    uint8_t *bytes,uint64_t capacity) {
    if (!meta || !bytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(meta,0,21*sizeof(int64_t));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *head=ctx.activeCaretNavigation;
        CjguiCaretInputBranch *branch=head.caretInputBranch;
        CjguiCaretInputSnapshot *a=head.residentCaretSource,*actual=branch.result;
        if (!head || !a || !branch.valid || ctx.caretInputBranch!=branch ||
            generation!=ctx.sessionGeneration || head.inputSessionGeneration!=generation ||
            !sequence || head.inputSequence!=sequence || head.inputPreviousSequence!=previous ||
            previous==UINT64_MAX || previous+1!=sequence || branch.settledSequence!=previous ||
            head.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
            !CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) ||
            !CjguiCaretSnapshotMatchesActual(ctx,actual) ||
            (actual==a ? !CjguiResidentCaretSnapshotIsActual(ctx,a) : head.residentProjectionResult!=actual) ||
            a.body.length>capacity) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        int64_t values[21]={(int64_t)generation,(int64_t)sequence,(int64_t)previous,
            (int64_t)a.candidate.nonce,(int64_t)a.proxyGeneration,
            (int64_t)a.candidate.windowInstanceToken,(int64_t)a.candidate.contextEpoch,
            (int64_t)a.candidate.bindingEpoch,(int64_t)a.selectionRevision,a.acceptedVersion,
            (int64_t)a.acceptedSequence,(int64_t)a.candidate.installedSceneVersion,
            (int64_t)a.candidate.nodeId,a.candidate.resourceId,a.nodeKind,
            (int64_t)a.selection.location,(int64_t)NSMaxRange(a.selection),(int64_t)a.body.length,
            (int64_t)a.candidate.sourceStartByte,(int64_t)a.candidate.sourceEndByte,actual!=a};
        memcpy(meta,values,sizeof(values));memcpy(bytes,a.body.bytes,a.body.length);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

// A relative key's After(previous) result names an actual installed source.
// Resolve its current accepted node only by the same full body and native
// binding. Installation scene numbers remain immutable input evidence; they
// are not the current paint scene, and cannot be substituted for that scene.
static CJGuiInternalComposableSceneNode *CjguiCaretPrefixNodeInAcceptedScene(
    CJGuiInternalSession *ctx, CjguiCaretInputSnapshot *snapshot, BOOL acceptsRetainedNode) {
    if (!ctx.view || !snapshot || !CjguiCaretSnapshotMatchesActual(ctx, snapshot)) return nil;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId != basis.candidate.nodeId ||
            node.node.resourceId != basis.candidate.resourceId ||
            node.node.nodeKind != overlay.activeNodeKind ||
            node.index >= ctx.view.composableNodes.count ||
            ctx.view.composableNodes[node.index] != node) continue;
        if (node.node.projectionVersion != ctx.composableSceneVersion) {
            // Copy-on-write can keep a focused presentation node in the accepted scene.
            // Its real selection-transfer receipt establishes the owned input basis.
            uint32_t kind = node.node.nodeKind;
            BOOL ownedPresentation = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
                basis.hasReceipt && basis.selectionTransferId && basis.proxyNodeKind == kind &&
                node.node.projectionVersion != 0 &&
                basis.candidate.installedSceneVersion <= ctx.composableSceneVersion;
            if (!acceptsRetainedNode || node.node.projectionVersion >= ctx.composableSceneVersion ||
                (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT && !ownedPresentation) ||
                ctx.ownedTextSessionNodeKind != kind || ctx.ownedTextSessionNodeId != node.node.nodeId ||
                ctx.ownedTextSessionResourceId != node.node.resourceId ||
                ctx.ownedTextSessionBindingEpoch != basis.candidate.bindingEpoch ||
                node != [overlay activeFocusableNode]) continue;
        }
        NSData *body = [(node.value ?: @"") dataUsingEncoding:NSUTF8StringEncoding
                                               allowLossyConversion:NO];
        if (body && [body isEqualToData:snapshot.body]) return node;
    }
    return nil;
}

static CJGuiInternalComposableSceneNode *CjguiCaretPrefixAcceptedNode(
    CJGuiInternalSession *ctx, CjguiCaretInputSnapshot *snapshot) {
    return CjguiCaretPrefixNodeInAcceptedScene(ctx, snapshot, NO);
}

static BOOL CjguiOwnerHandoffContainsReceipt(CjguiOwnerSelectionHandoff *tail,CjguiOwnerSelectionHandoff *receipt) {
    if(!receipt)return NO;
    for(NSUInteger n=0;tail && n<kCjguiPendingInteractionCapacity;n++,tail=tail.ownerCommandPredecessor)
        if(tail==receipt)return YES;
    return NO;
}
static BOOL CjguiOwnerHandoffPresentationPending(CjguiOwnerSelectionHandoff *h) {
    return h.valid && !h.completed && !h.presentationCoveredBySuccessor;
}
static BOOL CjguiOwnerHandoffHasPresentationSource(CjguiOwnerSelectionHandoff *h) {
    if(h.presentationBeforeVersion==h.beforeVersion)return YES;
    CjguiOwnerSelectionHandoff *previous=h.ownerCommandPredecessor;
    return h.completionPolicy==1 && previous.valid && previous.ownerReceiptAccepted && previous.sealed &&
        previous.afterVersion==h.beforeVersion && previous.caretInputSequence==h.ownerInputPrevious &&
        previous.branch==h.branch && previous.initialA==h.initialA &&
        previous.contextEpoch==h.contextEpoch && previous.bindingEpoch==h.bindingEpoch &&
        previous.documentEpoch==h.documentEpoch && [previous.document isEqualToString:h.document];
}
static BOOL CjguiOwnerCommandDeclarationMatches(CJGuiInternalSession *ctx,CJGuiInternalQueuedInteraction *input) {
    CjguiInternalCommandSource source=input.commandSource;
    if(!CjguiInteractionHasOwnerReceiptPolicy(input) || source.sessionGeneration!=ctx.sessionGeneration ||
        source.bindingEpoch!=ctx.ownedTextSessionBindingEpoch ||
        (input.commandSourceWasKeyWindow && NSApp.keyWindow!=ctx.window))return NO;
    CJGuiInternalComposableSceneNode *focused=[ctx.composableSceneOverlay activeFocusableNode];
    if((focused ? focused.node.inputScope : 0)!=input.commandFocusScope)return NO;
    for(CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx))
        if(item.declarationToken==source.declarationToken && item.completionPolicy==1 && item.enabled &&
            item.focusScope==input.commandFocusScope && item.targetNodeId==source.targetNodeId &&
            item.targetResourceId==source.targetResourceId && item.targetNodeKind==source.targetNodeKind)return YES;
    return NO;
}
static BOOL CjguiOwnerCommandSourceMatches(CJGuiInternalSession *ctx,CJGuiInternalQueuedInteraction *input) {
    CjguiCaretInputBranch *branch=input.caretInputBranch;
    CjguiCaretInputSnapshot *origin=input.caretInputOrigin;
    CjguiInternalCommandSource source=input.commandSource;
    if(!ctx) return CjguiCommandSourceDecision(ctx,input,"owner","_ctx",NO);
    if(!CjguiOwnerCommandDeclarationMatches(ctx,input)) return CjguiCommandSourceDecision(ctx,input,"owner","_CjguiOwnerCommandDeclarationMatches_ctx_input_",NO);
    if(!branch.valid) return CjguiCommandSourceDecision(ctx,input,"owner","_branch_valid",NO);
    if(ctx.caretInputBranch!=branch) return CjguiCommandSourceDecision(ctx,input,"owner","ctx_caretInputBranch_branch",NO);
    if(!origin) return CjguiCommandSourceDecision(ctx,input,"owner","_origin",NO);
    if(input.inputSessionGeneration!=ctx.sessionGeneration) return CjguiCommandSourceDecision(ctx,input,"owner","input_inputSessionGeneration_ctx_sessionGeneration",NO);
    if(source.sessionGeneration!=ctx.sessionGeneration) return CjguiCommandSourceDecision(ctx,input,"owner","source_sessionGeneration_ctx_sessionGeneration",NO);
    if(input.inputPreviousSequence==UINT64_MAX) return CjguiCommandSourceDecision(ctx,input,"owner","input_inputPreviousSequence_UINT64_MAX",NO);
    if(input.inputPreviousSequence+1!=input.inputSequence) return CjguiCommandSourceDecision(ctx,input,"owner","input_inputPreviousSequence_1_input_inputSequence",NO);
    if(source.originSerial==0) return CjguiCommandSourceDecision(ctx,input,"owner","source_originSerial_0",NO);
    if(source.bindingEpoch!=ctx.ownedTextSessionBindingEpoch) return CjguiCommandSourceDecision(ctx,input,"owner","source_bindingEpoch_ctx_ownedTextSessionBindingEpoch",NO);
    if((input.ownerHandoff && !input.ownerHandoff.valid)) return CjguiCommandSourceDecision(ctx,input,"owner","_input_ownerHandoff_input_ownerHandoff_valid_",NO);
    if((input.commandSourceWasKeyWindow && NSApp.keyWindow!=ctx.window)) return CjguiCommandSourceDecision(ctx,input,"owner","_input_commandSourceWasKeyWindow_NSApp_keyWindow_ctx_window_",NO);
    if(origin.candidate.rendererSessionGeneration!=ctx.sessionGeneration) return CjguiCommandSourceDecision(ctx,input,"owner","origin_candidate_rendererSessionGeneration_ctx_sessionGeneration",NO);
    if(origin.candidate.windowInstanceToken!=branch.result.candidate.windowInstanceToken) return CjguiCommandSourceDecision(ctx,input,"owner","origin_candidate_windowInstanceToken_branch_result_candidate_windowInstanceToken",NO);
    if(origin.candidate.contextEpoch!=branch.result.candidate.contextEpoch) return CjguiCommandSourceDecision(ctx,input,"owner","origin_candidate_contextEpoch_branch_result_candidate_contextEpoch",NO);
    if(source.ownerVersion!=origin.acceptedVersion) return CjguiCommandSourceDecision(ctx,input,"owner","source_ownerVersion_origin_acceptedVersion",NO);
    if(ctx.composableSceneOverlay.inputProxy.hasMarkedText) return CjguiCommandSourceDecision(ctx,input,"owner","ctx_composableSceneOverlay_inputProxy_hasMarkedText",NO);
    if(ctx.composableSceneOverlay.compositionTerminalInFlight) return CjguiCommandSourceDecision(ctx,input,"owner","ctx_composableSceneOverlay_compositionTerminalInFlight",NO);
    CJGuiInternalComposableSceneNode *focused=[ctx.composableSceneOverlay activeFocusableNode];
    if((focused ? focused.node.inputScope : 0)!=input.commandFocusScope) return CjguiCommandSourceDecision(ctx,input,"owner","_focused_focused_node_inputScope_0_input_commandFocusScope",NO);
    BOOL declaration=NO;
    for(CJGuiInternalComposableCommandMenuItem *item in CjguiPublishedCommandSourceItems(ctx)) {
        if(item.declarationToken==source.declarationToken && item.completionPolicy==1 && item.enabled &&
            item.focusScope==input.commandFocusScope && item.targetNodeId==source.targetNodeId &&
            item.targetResourceId==source.targetResourceId && item.targetNodeKind==source.targetNodeKind) {
            declaration=YES;break;
        }
    }
    if(!declaration) return CjguiCommandSourceDecision(ctx,input,"owner","item_declarationToken_source_declarationToken_item_completionPolicy_1_item_enabled_item_focusScope_i",NO);
    // A real installed prefix also covers preceding position-dependent input.
    if(branch.settledSequence==input.inputPreviousSequence &&
        origin.acceptedVersion<=branch.result.acceptedVersion && CjguiCaretSnapshotMatchesActual(ctx,branch.result))
        return CjguiCommandSourceDecision(ctx,input,"owner","actual_installed_prefix",YES);
    CjguiOwnerSelectionHandoff *h=branch.ownerHandoff;
    BOOL tailMatches=h==ctx.ownerSelectionHandoff && h.valid && !h.completed && h.sealed && h.ownerReceiptAccepted &&
        h.completionPolicy==1 && h.caretInputSequence==input.inputPreviousSequence && h.branch==branch &&
        h.contextEpoch==origin.candidate.contextEpoch && h.windowToken==origin.candidate.windowInstanceToken &&
        h.bindingEpoch==ctx.ownedTextSessionBindingEpoch && origin.acceptedVersion>=h.lineageOwnerBefore &&
        origin.acceptedVersion<=h.afterVersion && CjguiFrozenCaretSourceMatchesActual(ctx,branch.result);    return CjguiCommandSourceDecision(ctx,input,"owner","confirmed_owner_tail",tailMatches);
}

static BOOL CjguiQueuedCaretSuccessorOfInflight(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued) {
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    if(h.valid && !h.completed && CjguiOwnerHandoffContainsReceipt(h,queued.ownerHandoff) && queued.caretInputBranch==h.branch &&
        queued.inputSessionGeneration==h.generation && queued.inputSequence>h.branch.settledSequence &&
        queued.inputPreviousSequence>=h.branch.settledSequence &&
        queued.inputPreviousSequence+1==queued.inputSequence && queued.caretInputOrigin)
        return YES;
    CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
    return active && active.caretInputBranch.valid &&
        (queued.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
         CjguiInteractionIsTextHistory(queued) || CjguiInteractionHasOwnerReceiptPolicy(queued)) &&
        queued.caretInputBranch==active.caretInputBranch &&
        queued.inputSessionGeneration==ctx.sessionGeneration &&
        queued.inputSequence>active.inputSequence &&
        queued.inputPreviousSequence>=active.inputSequence &&
        queued.inputPreviousSequence+1==queued.inputSequence;
}

static void CjguiRejectCaretInputBranch(CJGuiInternalSession *ctx,
    CjguiCaretInputBranch *branch, const char *reason) {
    if(!ctx || !branch) return;
    BOOL unfinished=branch.settledSequence!=branch.lastProducedSequence ||
        ctx.activeCaretNavigation.caretInputBranch==branch;
    BOOL removedCaret=NO;
    branch.valid=NO;
    if(!ctx.rejectedAfterCaretInputs) ctx.rejectedAfterCaretInputs=[NSMutableArray array];
    NSMutableArray<CjguiAfterCaretTextInput *> *rejected=[NSMutableArray array];
    for(NSInteger index=(NSInteger)ctx.pendingInteractions.count-1;index>=0;index--) {
        CJGuiInternalQueuedInteraction *queued=ctx.pendingInteractions[(NSUInteger)index];
        if(queued.afterCaretTextInput.branch==branch) {
            // The complete payload and its original source remain owned. It
            // is never replayed into a newer selection, binding or document.
            queued.afterCaretTextInput.refusalReason=reason ? @(reason) : @"caret_prefix_refused";
            [rejected insertObject:queued.afterCaretTextInput atIndex:0];
            [ctx.pendingInteractions removeObjectAtIndex:(NSUInteger)index];
        } else if(queued.caretInputBranch==branch) {
            removedCaret=YES;
            [ctx.pendingInteractions removeObjectAtIndex:(NSUInteger)index];
        }
    }
    [ctx.rejectedAfterCaretInputs addObjectsFromArray:rejected];
    if(ctx.activeCaretNavigation.caretInputBranch==branch) {
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        ctx.retiredCaretGeneration=active.inputSessionGeneration;
        ctx.retiredCaretSequence=active.inputSequence;
        ctx.retiredCaretPrevious=active.inputPreviousSequence;
        ctx.retiredCaretOwnerApplied=active.caretEditApplied;
        fprintf(stderr,"CJGUI_CARET_INPUT_TERMINAL generation=%llu sequence=%llu previous=%llu "
            "reason=%s owner_applied=%u settled=false\n",
            (unsigned long long)active.inputSessionGeneration,(unsigned long long)active.inputSequence,
            (unsigned long long)active.inputPreviousSequence,reason,active.caretEditApplied);
        ctx.retainedAfterCaretInputBytes-=active.ownerCommandReservedBytes;
        active.ownerCommandReservedBytes=0;active.ownerCommandAdmissionSource=nil;
        ctx.activeCaretNavigation=nil;
    }
    if(ctx.caretInputBranch==branch) ctx.caretInputBranch=nil;
    // A fully settled branch has no refused input. Its ordinary focus
    // retirement cannot emit a delayed failure that cancels a newer press.
    // Never clear an independently pending failure notice here.
    BOOL refused=unfinished || removedCaret || rejected.count!=0;
    if(refused) {
        ctx.pendingInputQueueFullNotice=YES;
        CjguiOwnerPumpTicketNoteWork(ctx);
    }
    fprintf(stderr,"CJGUI_CARET_PREFIX_%s reason=%s generation=%llu settled=%llu produced=%llu retained=%lu bytes=%llu wrote_owner=false\n",
        refused ? "REFUSED" : "RETIRED",reason,
        (unsigned long long)ctx.sessionGeneration,(unsigned long long)branch.settledSequence,
        (unsigned long long)branch.lastProducedSequence,(unsigned long)ctx.rejectedAfterCaretInputs.count,
        (unsigned long long)ctx.retainedAfterCaretInputBytes);
    if(branch.ownerHandoff.valid && !branch.ownerHandoff.completed)
        CjguiRetireOwnerHandoff(ctx,branch.ownerHandoff,reason);
}

static void CjguiRetireOwnerHandoff(CJGuiInternalSession *ctx, CjguiOwnerSelectionHandoff *h,
    const char *reason) {
    if(!h || !h.valid || h.completed)return;
    h.valid=NO;
    CjguiRetireSourceCompositionCommit(ctx,h.sourceCompositionCommit,reason ?: "source_composition_handoff_cancelled");
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
        if(q.originalCommandKey.handoff==h || (q.originalCommandKey.branch && q.originalCommandKey.branch==h.branch))
            q.originalCommandKey.refusalReason=@(reason ?: "original_handoff_cancelled");
    CjguiOwnerPumpTicketNoteWork(ctx);
    if(h.branch.valid)CjguiRejectCaretInputBranch(ctx,h.branch,reason);
    for(NSUInteger n=0;h && n<kCjguiPendingInteractionCapacity;n++) {
        CjguiOwnerSelectionHandoff *previous=h.ownerCommandPredecessor;
        if (ctx.deferredTextDraft.handoffIdentity == h.identity) CjguiDetachDeferredTextDraft(ctx);
        h.valid=NO;
        if(h.transferId)(void)cjgui_internal_renderer_selection_transfer_request_cancel(ctx.rendererSessionToken,h.transferId);
        ctx.retainedAfterCaretInputBytes-=h.chargedBytes;h.chargedBytes=0;h.initialA=nil;h.installedB=nil;
        h.ownerCommandPredecessor=nil;
        if(ctx.ownerSelectionHandoff==h)ctx.ownerSelectionHandoff=nil;
        fprintf(stderr,"CJGUI_OWNER_HANDOFF_ABORT id=%llu reason=%s wrote_owner=%s before=%lld after=%lld owner_receipt=%d\n",
            (unsigned long long)h.identity,reason ?: "owner_handoff_aborted",
            h.sealed && h.afterVersion!=h.beforeVersion ? "true" : "false",
            (long long)h.beforeVersion,(long long)h.afterVersion,h.ownerReceiptAccepted);
        h=previous;
    }
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_begin_with_purpose(uint64_t session,
    const char *document,int64_t documentEpoch,uint64_t window,uint64_t context,
    uint64_t binding,int64_t beforeVersion,uint64_t rangeNonce,uint64_t rangeSequence,
    CjguiOwnerHandoffPurpose purpose,uint64_t *outId) {
    if(outId)*outId=0;
    if(!outId || !document || strlen(document)>4096 || documentEpoch<=0 || !window ||
        !context || !binding || beforeVersion<0 ||
        (purpose!=CJGUI_OWNER_HANDOFF_BODY_MUTATION && purpose!=CJGUI_OWNER_HANDOFF_SELECTION_ONLY) ||
        (purpose==CJGUI_OWNER_HANDOFF_SELECTION_ONLY && rangeNonce))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSString *doc=[[NSString alloc] initWithUTF8String:document];
    if(!doc.length)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        CjguiInstalledRangeIntentState *claim=ctx.claimedInstalledRangeIntent;
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        CjguiDetachedSourceReading *reading=ctx.composableSceneOverlay.detachedSourceReading;
        BOOL sourceClick=purpose==CJGUI_OWNER_HANDOFF_SELECTION_ONLY && rangeSequence &&
            CjguiIsSourcePointerSelection(active) &&
            (active.installedSourcePointerSelection
                ? active.caretInputOrigin.candidate.bindingEpoch==binding &&
                    active.caretInputOrigin.candidate.nodeId==active.nodeId &&
                    active.caretInputOrigin.candidate.resourceId==active.resourceId &&
                    active.caretInputOrigin.nodeKind==active.nodeKind
                : reading.clickSequence==rangeSequence && reading.binding==binding);
        if(purpose==CJGUI_OWNER_HANDOFF_SELECTION_ONLY && rangeSequence && !sourceClick)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        // A pure navigation cannot retire or overtake an already admitted A
        // event. This check precedes every mutation of the original branch.
        if(purpose==CJGUI_OWNER_HANDOFF_SELECTION_ONLY &&
            ((h.valid && !h.completed) || claim || ctx.selectionTransferId ||
             ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ||
             (!sourceClick && (active || !CjguiOnlyOriginalCommandSuccessors(ctx,ctx.commandTextContext) ||
              (ctx.caretInputBranch.valid && ctx.caretInputBranch.lastProducedSequence!=ctx.caretInputBranch.settledSequence)))))
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        if(rangeNonce && (!claim || claim.value.nonce!=rangeNonce || claim.value.seq!=rangeSequence))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        // nonce=0/sequence=0 remains an independent owner operation. A nonzero
        // sequence in the nonce=0 domain binds this exact owner command to
        // its already-dequeued prefix before the Sink writes. It is not a
        // range claim, and cannot borrow another active/current input.
        BOOL caretMutation=!rangeNonce && rangeSequence;
        CjguiCaretInputBranch *caretBranch=active.caretInputBranch;
        BOOL ownerCommand=sourceClick || active.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND ||
            (active.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE &&
             ([active.formText isEqualToString:@"deleteBackward"] ||
              [active.formText isEqualToString:@"deleteForward"]));
        BOOL receiptPolicy=caretMutation && CjguiInteractionHasOwnerReceiptPolicy(active);
        CjguiOwnerSelectionHandoff *previous=receiptPolicy && CjguiOwnerHandoffPresentationPending(h) ? h : nil;
        if(receiptPolicy && (!active.ownerCommandReservedBytes || !CjguiOwnerCommandSourceMatches(ctx,active) ||
            active.inputSequence!=rangeSequence || active.inputSessionGeneration!=ctx.sessionGeneration ||
            (previous ? (previous.afterVersion!=beforeVersion || !previous.ownerReceiptAccepted ||
                previous.caretInputSequence!=active.inputPreviousSequence || previous.windowToken!=window ||
                previous.contextEpoch!=context || previous.bindingEpoch!=binding || previous.documentEpoch!=documentEpoch ||
                ![previous.document isEqualToString:doc]) : caretBranch.result.acceptedVersion!=beforeVersion)))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(caretMutation && !receiptPolicy && (!active || !ownerCommand ||
            active.caretEditApplied || active.inputSequence!=rangeSequence ||
            active.inputSessionGeneration!=ctx.sessionGeneration || !caretBranch.valid ||
            ctx.caretInputBranch!=caretBranch || active.inputPreviousSequence!=caretBranch.settledSequence ||
            active.inputPreviousSequence==UINT64_MAX || active.inputPreviousSequence+1!=rangeSequence ||
            caretBranch.result.acceptedVersion!=beforeVersion ||
            !CjguiCaretSnapshotMatchesActual(ctx,caretBranch.result) || (h.valid && !h.completed)))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        // Original range events captured before the cutoff keep their own
        // coordinates/FIFO. They settle before this root can be sealed.
        if(h.valid && !h.sealed && rangeNonce && h.rangeNonce==rangeNonce &&
            rangeSequence<=h.cutoffRange && h.windowToken==window && h.contextEpoch==context &&
            h.bindingEpoch==binding && [h.document isEqualToString:doc] && h.documentEpoch==documentEpoch) {
            *outId=h.identity;return CJGUI_INTERNAL_RENDERER_OK;
        }
        if(h && !previous)CjguiRetireOwnerHandoff(ctx,h,"new_owner_transaction");
        if(!rangeNonce && !caretMutation && ctx.caretInputBranch)
            CjguiRejectCaretInputBranch(ctx,ctx.caretInputBranch,"owner_transaction_superseded_prefix");
        CjguiCaretInputSnapshot *a=receiptPolicy ? active.ownerCommandAdmissionSource : CjguiCaptureCaretInputSnapshot(ctx);
        if(!a)return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        if (rangeNonce && claim.value.flags == kCjguiInstalledRangeOwnerFirstPasteWithChoice) {
            CjguiInternalInstalledRangeIntent v = claim.value;
            CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
            if (v.seq != ctx.installedRangeLocalTailSequence ||
                v.previousSeq != ctx.installedRangeObservedAckSequence ||
                !claim.caretInputBranch.valid || claim.caretInputBranch != ctx.caretInputBranch ||
                !CjguiFrozenCaretSourceMatchesActual(ctx, claim.caretInputBranch.origin) ||
                v.observedAckSeq != a.acceptedSequence || v.observedAckVersion != a.acceptedVersion ||
                a.acceptedVersion != beforeVersion || !basis.hasReceipt ||
                basis.selectionTransferId != v.nonce || a.proxyGeneration != v.proxyGeneration ||
                a.selectionRevision != v.selectionRevision ||
                a.selection.location != v.selectionStart16 || NSMaxRange(a.selection) != v.selectionEnd16 ||
                ![a.body isEqualToData:claim.preBody] || ![basis.sourceUtf8 isEqualToData:claim.preBody])
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if(purpose==CJGUI_OWNER_HANDOFF_SELECTION_ONLY &&
            (a.acceptedVersion!=beforeVersion || ctx.selectionReceiptOwnerVersion!=beforeVersion ||
             ctx.selectionReceiptOwnerRevision<0))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(!CjguiFrozenCaretSourceMatchesActual(ctx,a) ||
            a.candidate.windowInstanceToken!=window || a.candidate.contextEpoch!=context ||
            ctx.ownedTextSessionBindingEpoch!=binding || ctx.nextOwnerSelectionHandoff==UINT64_MAX)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint64_t charge=receiptPolicy ? active.ownerCommandReservedBytes : a.body.length;
        if(!receiptPolicy && (charge>kCjguiAfterCaretByteCapacity ||
            ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
            CjguiPendingInteractionOccupancy(ctx)>=kCjguiPendingInteractionCapacity)) {
            // Own successors cannot free this budget by waiting for B. Refuse
            // their raw originals explicitly so the existing retry can settle.
            if(CjguiOnlyOriginalCommandSuccessors(ctx,ctx.commandTextContext))
                CjguiCancelOriginalCommandKeys(ctx,ctx.commandTextContext,"original_handoff_capacity");
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
        h=[CjguiOwnerSelectionHandoff new];h.identity=++ctx.nextOwnerSelectionHandoff;h.purpose=purpose;
        h.document=doc;h.documentEpoch=documentEpoch;h.generation=ctx.sessionGeneration;
        h.windowToken=window;h.contextEpoch=context;h.bindingEpoch=binding;h.beforeVersion=beforeVersion;
        h.afterVersion=-1;h.choiceRevision=-1;h.rangeNonce=rangeNonce;
        h.presentationBeforeVersion=a.acceptedVersion;
        h.completionPolicy=receiptPolicy ? 1 : 0;
        h.ownerInputPrevious=caretMutation ? active.inputPreviousSequence : 0;
        h.ownerCommandOrigin=receiptPolicy ? active.commandSource : (CjguiInternalCommandSource){0};
        h.ownerCommandPredecessor=previous;
        h.ownerReceiptDepth=receiptPolicy ? previous.ownerReceiptDepth+1 : 0;
        h.lineageOwnerBefore=previous ? previous.lineageOwnerBefore : MIN(beforeVersion,active.caretInputOrigin.acceptedVersion);
        h.caretInputSequence=caretMutation ? rangeSequence : 0;
        h.sourceReceiptOwnerVersion=ctx.selectionReceiptOwnerVersion;
        h.sourceReceiptOwnerRevision=ctx.selectionReceiptOwnerRevision;
        h.cutoffCaret=ctx.lastVerticalInputSequence;
        h.cutoffRange=rangeNonce ? ctx.installedRangeLocalTailSequence : 0;
        h.initialA=a;h.valid=YES;h.chargedBytes=charge;
        CjguiCaretInputBranch *branch=(rangeNonce || caretMutation) ? ctx.caretInputBranch : nil;
        if(!branch || !branch.valid) {
            branch=[CjguiCaretInputBranch new];branch.origin=a;branch.result=a;branch.valid=YES;
            branch.settledSequence=h.cutoffCaret;branch.lastProducedSequence=h.cutoffCaret;
        }
        h.branch=branch;branch.ownerHandoff=h;ctx.caretInputBranch=branch;
        ctx.ownerSelectionHandoff=h;
        CjguiCommandTextContext *originalCommand=ctx.commandTextContext;
        if(originalCommand.admitted && originalCommand.admissionAccepted &&
            CjguiOriginalCommandActionSequence(ctx,ctx.pumpedCommandInteraction,originalCommand) &&
            originalCommand.origin.ownerVersion==beforeVersion && originalCommand.origin.bindingEpoch==binding &&
            CjguiOriginalCommandSnapshotsEqual(originalCommand.source,a)) {
            originalCommand.selectionHandoff=h;
            for(CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions)
                if(CjguiOriginalCommandSuccessor(ctx,queued,originalCommand)) {
                    queued.originalCommandKey.handoff=h;queued.originalCommandKey.branch=branch;
                }
        }
        if(receiptPolicy) {active.ownerCommandReservedBytes=0;active.ownerCommandAdmissionSource=nil;}
        else ctx.retainedAfterCaretInputBytes+=charge;
        // A relative successor may have arrived after the range producer but
        // before its Sink was called. Enrol its original record at this fixed
        // cutoff; never replace its producer snapshot with the current A/B.
        if(rangeNonce || caretMutation)for(CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            CjguiCaretInputSnapshot *origin=queued.caretInputOrigin;
            if(queued.caretInputBranch==branch && origin &&
                queued.inputSessionGeneration==h.generation && queued.inputSequence<=h.cutoffCaret &&
                queued.inputSequence>branch.settledSequence &&
                origin.candidate.contextEpoch==context && origin.candidate.windowInstanceToken==window) {
                queued.ownerHandoff=h;
            } else if(queued.afterCaretTextInput.branch==branch &&
                queued.afterCaretTextInput.previousSequence<=h.cutoffCaret &&
                queued.afterCaretTextInput.origin.candidate.contextEpoch==context &&
                queued.afterCaretTextInput.origin.candidate.windowInstanceToken==window) {
                queued.afterCaretTextInput.ownerHandoff=h;queued.ownerHandoff=h;
            }
        }
        *outId=h.identity;
        fprintf(stderr,"CJGUI_OWNER_HANDOFF_BEGIN id=%llu before=%lld actual_A=%lld cutoff_caret=%llu cutoff_range=%llu nonce=%llu\n",
            (unsigned long long)h.identity,(long long)beforeVersion,(long long)a.acceptedVersion,
            (unsigned long long)h.cutoffCaret,(unsigned long long)h.cutoffRange,(unsigned long long)rangeNonce);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

// Existing callers keep the original body-mutation admission and seal rules.
CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_begin(uint64_t session,
    const char *document,int64_t documentEpoch,uint64_t window,uint64_t context,
    uint64_t binding,int64_t beforeVersion,uint64_t rangeNonce,uint64_t rangeSequence,uint64_t *outId) {
    return cjgui_internal_renderer_owner_handoff_begin_with_purpose(session,document,documentEpoch,
        window,context,binding,beforeVersion,rangeNonce,rangeSequence,CJGUI_OWNER_HANDOFF_BODY_MUTATION,outId);
}

static BOOL CjguiSourceCompositionPostIsCurrent(CJGuiInternalSession *ctx,CjguiSourceCompositionCommit *commit) {
    CjguiCaretInputSnapshot *a=commit.before;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    return commit.valid && commit==ctx.sourceCompositionContinuation && a && !ctx.destroyed && !ctx.closeRequested &&
        commit.choiceEpoch==ctx.sourceCompositionChoiceEpoch && commit.window==ctx.window && ctx.window.isKeyWindow &&
        commit.host==o.inputHost && CjguiInputProxyIsFirstResponder(o) &&
        a.proxy==o.inputProxy && !o.inputProxy.hasMarkedText && !o.compositionTerminalInFlight &&
        a.candidate.bindingEpoch==ctx.ownedTextSessionBindingEpoch &&
        ctx.selectionReceiptTransferId==a.candidate.nonce &&
        ctx.selectionReceiptOwnerVersion==a.acceptedVersion &&
        ctx.selectionReceiptOwnerRevision==commit.receiptOwnerRevision &&
        ctx.selectionReceiptNativeRevision==commit.receiptNativeRevision &&
        CjguiInstalledRangeBasisIdentityMatchesActual(ctx,o) &&
        a.candidate.rendererSessionGeneration==ctx.sessionGeneration &&
        ctx.installedRangeBasis.hasReceipt && ctx.installedRangeBasis.candidate.nonce==a.candidate.nonce &&
        ctx.installedRangeProxyGeneration==a.proxyGeneration &&
        ctx.installedRangeObservedAckVersion==a.acceptedVersion &&
        ctx.installedRangeObservedAckSequence==a.acceptedSequence &&
        ctx.installedRangeLocalTailSequence==a.acceptedSequence &&
        !ctx.installedRangeReservation && !ctx.claimedInstalledRangeIntent &&
        o.installedRangeSelectionRevision==commit.postNativeRevision &&
        NSEqualRanges(o.inputProxy.selectedRange,commit.postSelection) &&
        [o.inputProxy.string isEqualToString:commit.postBody];
}

static BOOL CjguiSourceCompositionUtf16Choice(CjguiInternalInstalledRangeCandidate basis,NSData *body,
    int64_t anchor,int64_t focus,NSRange selection) {
    if(anchor<0 || focus<0 || (uint64_t)MIN(anchor,focus)<basis.sourceStartByte)return NO;
    uint64_t left=(uint64_t)MIN(anchor,focus)-basis.sourceStartByte;
    uint64_t right=(uint64_t)MAX(anchor,focus)-basis.sourceStartByte;
    const uint8_t *bytes=body.bytes;
    if(!body || right>body.length || (left<body.length && (bytes[left]&0xC0)==0x80) ||
        (right<body.length && (bytes[right]&0xC0)==0x80))return NO;
    NSUInteger start=CjguiComposableUtf16OffsetForByte((const char *)bytes,body.length,left);
    NSUInteger end=CjguiComposableUtf16OffsetForByte((const char *)bytes,body.length,right);
    return NSEqualRanges(selection,NSMakeRange(start,end-start));
}

static BOOL CjguiSourceCompositionTransferMatches(CJGuiInternalSession *ctx,CjguiOwnerSelectionHandoff *h,
    CjguiSelectionTransferCapsule *c) {
    CjguiSourceCompositionCommit *commit=h.sourceCompositionCommit;
    CjguiCaretInputSnapshot *a=commit.before;
    if(!commit.valid || ctx.sourceCompositionContinuation!=commit || commit.handoff!=h ||
        commit.choiceEpoch!=ctx.sourceCompositionChoiceEpoch || !h.valid || !h.sealed || h.completed ||
        !h.branch.valid || ctx.caretInputBranch!=h.branch || c.window!=commit.window ||
        c.proxy!=a.proxy || c.aProxyGeneration!=a.proxyGeneration || c.aSelectionRevision!=commit.postNativeRevision ||
        c.aObservedAckSequence!=a.acceptedSequence || c.aObservedAckVersion!=a.acceptedVersion ||
        c.aInstalledRangeBasis.candidate.nonce!=a.candidate.nonce ||
        c.aOwnedTextSessionBindingEpoch!=a.candidate.bindingEpoch ||
        !NSEqualRanges(c.aSelection,commit.postSelection) ||
        ![c.aBody.string isEqualToString:commit.postBody] || !c.bInputBasis)return NO;
    CjguiInternalInstalledRangeCandidate b=c.bInputBasis.candidate;
    return b.rendererSessionGeneration==h.generation && b.windowInstanceToken==h.windowToken &&
        b.contextEpoch==h.contextEpoch && b.ownerVersion==h.afterVersion &&
        b.nodeId==a.candidate.nodeId && b.resourceId==a.candidate.resourceId && c.bNodeKind==a.nodeKind &&
        (!c.candidateSceneTransfer || c.ownerSelectionRevision==h.choiceRevision) &&
        CjguiSourceCompositionUtf16Choice(b,c.bInputBasis.sourceUtf8,h.anchorByte,h.focusByte,c.bSelection);
}

CjguiInternalRendererStatus cjgui_internal_renderer_begin_source_composition_handoff(
    uint64_t session,uint64_t composition,uint64_t binding,const char *document,int64_t documentEpoch,
    uint64_t window,uint64_t context,int64_t before,int64_t beforeRevision,int64_t anchor,int64_t focus,
    uint64_t precedingTransfer,uint64_t *outIdentity) {
    if(!outIdentity)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outIdentity=0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *terminal=ctx.pumpedSourceCompositionCommit;
        CjguiSourceCompositionCommit *commit=terminal.sourceCompositionCommit;
        CjguiCaretInputSnapshot *a=commit.before;
        const char *reason=NULL;
        if(!commit || commit.terminal!=terminal || terminal.compositionId!=composition ||
            terminal.bindingEpoch!=binding || commit.handoff || commit.ready)reason="dequeued_terminal";
        else if(!CjguiSourceCompositionPostIsCurrent(ctx,commit))reason="native_post_choice";
        else if(a.candidate.nonce!=precedingTransfer || a.candidate.contextEpoch!=context ||
            a.candidate.windowInstanceToken!=window || a.acceptedVersion!=before ||
            beforeRevision<commit.receiptOwnerRevision ||
            !CjguiSourceCompositionUtf16Choice(a.candidate,a.body,anchor,focus,a.selection))reason="owner_before";
        else if(ctx.activeCaretNavigation || CjguiOwnerHandoffPresentationPending(ctx.ownerSelectionHandoff) ||
            ctx.caretInputBranch.lastProducedSequence!=ctx.caretInputBranch.settledSequence)reason="preceding_input_unsettled";
        if(reason) {
            if(getenv("CJGUI_KEY_ENTRY_TRACE"))
                fprintf(stderr,"CJGUI_SOURCE_COMPOSITION_CUSTODY phase=begin_refused id=%llu reason=%s owner=%lld source=%lld:%lld transfer=%llu\n",
                    (unsigned long long)composition,reason,(long long)before,(long long)anchor,(long long)focus,
                    (unsigned long long)precedingTransfer);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        CjguiInternalRendererStatus status=cjgui_internal_renderer_owner_handoff_begin(session,document,documentEpoch,
            window,context,binding,before,0,0,outIdentity);
        if(status!=CJGUI_INTERNAL_RENDERER_OK)return status;
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        commit.handoff=h;h.sourceCompositionCommit=commit;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=q.originalCommandKey;
            if(input.sourceCompositionCommit==commit && !input.refusalReason) {
                input.branch=h.branch;input.handoff=h;
            }
        }
        if(getenv("CJGUI_KEY_ENTRY_TRACE"))
            fprintf(stderr,"CJGUI_SOURCE_COMPOSITION_CUSTODY phase=bound id=%llu handoff=%llu owner=%lld source=%lld:%lld mono_ns=%llu\n",
                (unsigned long long)composition,(unsigned long long)h.identity,(long long)before,
                (long long)anchor,(long long)focus,(unsigned long long)CjguiOwnerTraceNanoseconds());
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_source_composition_without_install(
    uint64_t session,uint64_t composition,uint64_t binding,uint8_t unchanged) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *terminal=ctx.pumpedSourceCompositionCommit;
        CjguiSourceCompositionCommit *commit=terminal.sourceCompositionCommit;
        if(!commit || commit.terminal!=terminal || terminal.compositionId!=composition || terminal.bindingEpoch!=binding)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(!unchanged || commit.handoff || !CjguiSourceCompositionPostIsCurrent(ctx,commit) ||
            !CjguiCaretSnapshotMatchesActual(ctx,commit.before)) {
            CjguiRetireSourceCompositionCommit(ctx,commit,"source_composition_unchanged_not_installed");
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        CjguiCaretInputBranch *branch=ctx.caretInputBranch;
        if(!branch.valid) {
            branch=[CjguiCaretInputBranch new];branch.valid=YES;
            branch.origin=commit.before;branch.result=commit.before;
            branch.settledSequence=ctx.lastVerticalInputSequence;branch.lastProducedSequence=branch.settledSequence;
            ctx.caretInputBranch=branch;
        }
        if(!CjguiOriginalCommandSnapshotsEqual(branch.result,commit.before) ||
            CjguiOwnerHandoffPresentationPending(branch.ownerHandoff)) {
            CjguiRetireSourceCompositionCommit(ctx,commit,"source_composition_unchanged_prefix_changed");
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        commit.ready=YES;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input=q.originalCommandKey;
            if(input.sourceCompositionCommit==commit && !input.refusalReason) {
                input.branch=branch;input.completedB=branch.result;input.publicationB=branch.result;
            }
        }
        CjguiFinishUnusedSourceComposition(ctx,commit);
        CjguiOwnerPumpTicketNoteWork(ctx);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
