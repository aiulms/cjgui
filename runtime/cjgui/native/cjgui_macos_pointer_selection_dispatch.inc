CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_install_b(
    uint64_t session, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt) {
    return CjguiInstallSelectionTransferB(session, transferId, outReceipt, NULL);
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_install_b_retiring(
    uint64_t session, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt,
    uint8_t *outNativeCapsuleRetired) {
    if (outNativeCapsuleRetired) *outNativeCapsuleRetired = 0;
    if (!outNativeCapsuleRetired) {
        if (outReceipt) *outReceipt = (CjguiInternalSelectionTransferReceipt){0};
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    }
    return CjguiInstallSelectionTransferB(session, transferId, outReceipt, outNativeCapsuleRetired);
}

static BOOL CjguiDragEdgeOriginalRequestMatches(CJGuiInternalSession *ctx,
    uint64_t gesture, uint64_t node, int64_t resource, uint64_t binding,
    uint64_t identity, int64_t generation, int64_t requested, int64_t accepted, uint64_t scene) {
    CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
    return gesture && identity && binding && o.pointerCaptureActive &&
        o.pointerCaptureGestureEpoch == gesture && scene == ctx.composableSceneVersion &&
        o.dragEdgeScrollActive && o.dragEdgeScrollSource == CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE &&
        o.dragEdgeScrollPhase == 2 && o.dragEdgeViewportIdentity == identity &&
        o.dragEdgeViewportBinding == binding && o.dragEdgeScrollOwnerNode == node &&
        o.dragEdgeScrollOwnerResource == resource && o.dragEdgeScrollRequestSceneVersion == scene &&
        o.dragEdgeScrollRequestGeneration == generation && o.dragEdgeScrollExpectedOffset == requested &&
        o.dragEdgeScrollRequestAcceptedOffset == accepted;
}

CjguiInternalRendererStatus cjgui_internal_renderer_retire_reversed_drag_edge_request(
    uint64_t session, uint64_t gesture, uint64_t node, int64_t resource,
    uint64_t binding, uint64_t identity, int64_t requestGeneration,
    int64_t requested, int64_t accepted, uint64_t scene,
    uint64_t pointerGeneration, uint64_t pointerSequence, double pointX, double pointY) {
    uint64_t generation = 0, fifoBinding = 0, first = 0, last = 0, previous = 0;
    uint32_t phase = 0;
    // Read the original owner-consumed UPDATE before dispatch. This is not a
    // query of today's mirror or a second consumption of its geometry.
    if (!pointerGeneration || !pointerSequence || !isfinite(pointX) || !isfinite(pointY) ||
        !cjgui_internal_renderer_owner_consumed_pointer_fifo(session,
            &generation, &fifoBinding, &first, &last, &previous, &phase) ||
        generation != pointerGeneration || fifoBinding != gesture || last != pointerSequence ||
        phase != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (ctx.sessionGeneration != pointerGeneration || !CjguiDragEdgeOriginalRequestMatches(ctx,
                gesture, node, resource, binding, identity, requestGeneration, requested, accepted, scene))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
        CJGuiInternalComposableSceneNode *target = [o capturedPointerNode];
        NSUInteger scrollIndex = NSNotFound;
        CGFloat delta = 0.0;
        if (!target || ![o pointerCaptureEdgeScrollTargetForNode:target
                atPoint:NSMakePoint(pointX, pointY) outScrollIndex:&scrollIndex outDelta:&delta] ||
            !((requested > accepted && delta > 0) || (requested < accepted && delta < 0)))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        // Only the unpresented request is retired. Keep the original gesture,
        // latest real platform point, residence deadline and scheduled tick.
        // A stationary reverse therefore continues without another MOVE.
        o.dragEdgeScrollPhase = 0;
        o.dragEdgeScrollRequestGeneration = 0;
        o.dragEdgeScrollExpectedOffset = 0;
        o.dragEdgeScrollRequestAcceptedOffset = 0;
        o.dragEdgeScrollRequestSceneVersion = 0;
        [o scheduleDragEdgeScroll];
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_ack_drag_edge_viewport(
    uint64_t session, uint64_t gesture, uint64_t node, int64_t resource,
    uint64_t binding, uint64_t identity, int64_t requestGeneration,
    int64_t requested, int64_t accepted, uint64_t scene, uint32_t phase) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
        if (phase == 5) {
            // A terminal candidate only retires the exact phase-2 viewport
            // request it was issued for. This check precedes the general
            // identity path below, which can stop an active residence cycle.
            BOOL matchesOriginalRequest = CjguiDragEdgeOriginalRequestMatches(ctx, gesture, node,
                resource, binding, identity, requestGeneration, requested, accepted, scene);
            if (!matchesOriginalRequest) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            [o stopDragEdgeScroll];
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (!gesture || !identity || !binding || !o.pointerCaptureActive ||
            o.pointerCaptureGestureEpoch != gesture || scene != ctx.composableSceneVersion)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        BOOL changedViewport=o.dragEdgeViewportIdentity && (o.dragEdgeViewportIdentity != identity ||
            o.dragEdgeViewportBinding != binding || o.dragEdgeScrollOwnerNode != node ||
            o.dragEdgeScrollOwnerResource != resource);
        if (changedViewport && !(phase==0 && o.dragEdgeScrollPhase==0)) {
            [o stopDragEdgeScroll]; return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if (phase==0 && o.dragEdgeScrollPhase==0 &&
            (changedViewport || o.dragEdgeLastAcceptedOffset!=accepted))
            o.dragEdgeDemand=(CjguiDragEdgeDemand){0};
        o.dragEdgeLastAcceptedOffset=accepted;
        o.dragEdgeViewportIdentity = identity; o.dragEdgeViewportBinding = binding;
        o.dragEdgeScrollOwnerNode = node; o.dragEdgeScrollOwnerResource = resource;
        uint32_t previousPhase = o.dragEdgeScrollPhase;
        if (phase == 4 && o.dragEdgeScrollPhase == 1) {
            // The framework consumed precise points into this binding's
            // fraction without moving its already accepted viewport. No new
            // projection or re-hit is owed; allow the next residence tick.
            if (requested != accepted) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            o.dragEdgeScrollPhase = 0;
        } else if (phase == 1 && o.dragEdgeScrollPhase == 1) {
            if (requested == accepted) {
                BOOL preservePressedLease = o.pointerCaptureActive &&
                    o.pointerCaptureGestureEpoch == gesture &&
                    o.dragEdgeScrollSource == CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE;
                uint64_t residenceDeadline=o.dragEdgeScrollDeadlineMicros;
                [o stopDragEdgeScroll];
                if (preservePressedLease) {
                    o.pointerCaptureBoundaryResidenceDeadlineMicros=residenceDeadline;
                    o.pointerCaptureBoundaryStopped = YES;
                    o.pointerCaptureBoundaryGestureEpoch = gesture;
                    o.pointerCaptureBoundaryViewportIdentity = identity;
                    o.pointerCaptureBoundaryViewportBinding = binding;
                    o.pointerCaptureBoundaryViewportNode = node;
                    o.pointerCaptureBoundaryViewportResource = resource;
                    o.pointerCaptureBoundaryRequestGeneration = requestGeneration;
                    o.pointerCaptureBoundaryAcceptedOffset = accepted;
                }
                return CJGUI_INTERNAL_RENDERER_OK;
            }
            o.pointerCaptureBoundaryStopped = NO;
            o.dragEdgeScrollRequestGeneration = requestGeneration;
            o.dragEdgeScrollExpectedOffset = requested;
            o.dragEdgeScrollRequestAcceptedOffset = accepted;
            o.dragEdgeScrollRequestSceneVersion = scene;
            o.dragEdgeScrollPhase = 2;
        } else if (phase == 2 && o.dragEdgeScrollPhase == 2) {
            if (requestGeneration != o.dragEdgeScrollRequestGeneration) {
                [o stopDragEdgeScroll]; return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            }
            if (accepted == o.dragEdgeScrollExpectedOffset && requested == accepted) {
                CJGuiInternalComposableSceneNode *target = [o capturedPointerNode];
                NSPoint point = NSMakePoint(o.dragEdgeScrollPointX, o.dragEdgeScrollPointY);
                if (!target || !CjguiEnqueueComposableCapturedPointerInteraction(ctx,
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE,
                    target, point, gesture)) { [o stopDragEdgeScroll]; return CJGUI_INTERNAL_RENDERER_SCENE_STALE; }
                o.dragEdgeScrollPhase = 3;
                o.dragEdgeSelectionTransfer = 0;
                o.pointerCaptureBoundaryStopped = NO;
            }
        }
        CjguiFrameCadenceEvent(ctx,"viewport_ack",ctx.view.frameIndex,phase);
        if (previousPhase != 0 && o.dragEdgeScrollPhase == 0)
            [o scheduleDragEdgeScroll];
        if (getenv("CJGUI_DRAG_EDGE_TRACE"))
            fprintf(stderr, "CJGUI_POINTER_EDGE_SCROLL_ACK gesture=%llu phase=%u before=%u after=%u active=%d owner=%llu resource=%lld binding=%llu viewport=%llu generation=%lld requested=%lld accepted=%lld scene=%llu\n",
                (unsigned long long)gesture, phase, previousPhase, o.dragEdgeScrollPhase,
                (int)o.dragEdgeScrollActive, (unsigned long long)node, (long long)resource,
                (unsigned long long)binding, (unsigned long long)identity,
                (long long)requestGeneration, (long long)requested, (long long)accepted,
                (unsigned long long)scene);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_offer_pointer_capture_continuation(
    uint64_t session, const CjguiInternalPointerCaptureContinuationOffer *offer) {
    if (!offer) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalPointerCaptureContinuationOffer frozen = *offer;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
        return [ctx.composableSceneOverlay offerPointerCaptureContinuation:&frozen];
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_complete_pointer_capture_continuation(
    uint64_t session, uint64_t gestureEpoch, uint64_t candidateSceneVersion,
    uint64_t selectionTransferId, int64_t ownerVersion, int64_t ownerRevision) {
    if (!gestureEpoch || !candidateSceneVersion || !selectionTransferId || ownerVersion < 0 || ownerRevision < 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
        return [ctx.composableSceneOverlay completePointerCaptureContinuation:gestureEpoch
            scene:candidateSceneVersion transfer:selectionTransferId ownerVersion:ownerVersion
            ownerRevision:ownerRevision];
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_discard_pointer_capture_continuation(
    uint64_t session, uint64_t gestureEpoch, uint64_t candidateSceneVersion) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
        return [ctx.composableSceneOverlay discardPointerCaptureContinuation:gestureEpoch
            scene:candidateSceneVersion];
    });
}

static BOOL CjguiInstalledOwnerFocusWasSuperseded(CJGuiInternalSession *ctx,
    const CjguiInternalSelectionTransferReceipt *receipt) {
    CjguiSelectionTransferCapsule *capsule=ctx.selectionTransferCapsule;
    CJGuiInternalQueuedInteraction *focus=capsule.supersedingPointerFocus;
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    if (!focus || !focus.physicalProducerNonce || ctx.destroyed || ctx.closeRequested ||
        capsule.window!=ctx.window ||
        capsule.overlay!=overlay || overlay.window!=ctx.window || !ctx.window.isKeyWindow ||
        ctx.window.firstResponder!=overlay ||
        capsule.transferId!=receipt->transferId || capsule.bSceneVersion!=receipt->sceneVersion ||
        ctx.composableSceneVersion!=receipt->sceneVersion || focus.projectionVersion!=receipt->sceneVersion ||
        ctx.ownedTextSessionBindingEpoch!=receipt->bindingEpoch ||
        focus.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
        (focus.nodeId==receipt->nodeId && focus.resourceId==receipt->resourceId &&
         focus.nodeKind==receipt->nodeKind)) return NO;
    CJGuiInternalComposableSceneNode *target=[overlay activeFocusableNode];
    return target && target.index==focus.recordIndex && target.node.nodeId==focus.nodeId &&
        target.node.resourceId==focus.resourceId && target.node.nodeKind==focus.nodeKind;
}

static CjguiInternalRendererStatus CjguiPublishInstalledSelectionOwnerOnMain(
    CJGuiInternalSession *ctx,uint64_t generation,uint64_t window,uint64_t context,
    const CjguiInternalSelectionTransferReceipt *r,int64_t version,int64_t revision,
    BOOL distinguishPointerFocus) {
    CjguiInstalledRangeState *b=ctx.installedRangeBasis;
    if(!r || !r->transferId || !r->firstResponder || revision<0 || !b.hasReceipt ||
        generation!=ctx.sessionGeneration || generation!=b.candidate.rendererSessionGeneration ||
        window!=b.candidate.windowInstanceToken || window!=ctx.selectionPaintWindowToken ||
        context!=b.candidate.contextEpoch || r->transferId!=b.selectionTransferId ||
        r->transferId!=ctx.selectionReceiptTransferId || r->bindingEpoch!=b.candidate.bindingEpoch ||
        r->bindingEpoch!=ctx.selectionReceiptBindingEpoch || r->proxyGeneration!=b.proxyGeneration ||
        r->proxyGeneration!=ctx.selectionReceiptProxyGeneration || r->selectionRevision!=b.selectionRevision ||
        r->selectionRevision!=ctx.selectionReceiptNativeRevision || r->sceneVersion!=ctx.selectionReceiptSceneVersion ||
        r->sceneVersion!=b.candidate.installedSceneVersion || r->nodeId!=b.candidate.nodeId ||
        r->nodeId!=ctx.selectionReceiptFocusNodeId || r->resourceId!=b.candidate.resourceId ||
        r->resourceId!=ctx.selectionReceiptFocusResourceId || r->nodeKind!=b.proxyNodeKind ||
        r->nodeKind!=ctx.selectionReceiptFocusNodeKind || r->projectionVersion!=b.installedProjectionVersion ||
        r->selectionStart16!=b.actualSelectionStart16 || r->selectionEnd16!=b.actualSelectionEnd16 ||
        version!=b.candidate.ownerVersion || version!=ctx.selectionReceiptOwnerVersion ||
        (ctx.selectionReceiptOwnerRevision>=0 && ctx.selectionReceiptOwnerRevision!=revision))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!CjguiInstalledRangeBasisMatchesActual(ctx,ctx.composableSceneOverlay)) {
        if (distinguishPointerFocus && CjguiInstalledOwnerFocusWasSuperseded(ctx,r))
            return CJGUI_INTERNAL_RENDERER_INSTALLED_OWNER_FOCUS_SUPERSEDED;
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    ctx.selectionReceiptOwnerRevision=revision;
    if(ctx.selectionPaintTransferId==r->transferId)ctx.selectionPaintOwnerRevision=revision;
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    if(h.valid && !h.completed && h.installedBCommitted && h.transferId==r->transferId &&
        h.afterVersion==version && h.installedB.proxyGeneration==r->proxyGeneration &&
        h.installedB.selectionRevision==r->selectionRevision && h.installedBPublishedRevision<0)
        h.installedBPublishedRevision=revision;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_publish_installed_selection_owner(
    uint64_t session,uint64_t generation,uint64_t window,uint64_t context,
    const CjguiInternalSelectionTransferReceipt *receipt,int64_t version,int64_t revision) {
    if(!receipt)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalSelectionTransferReceipt frozen=*receipt;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        return CjguiPublishInstalledSelectionOwnerOnMain(ctx,generation,window,context,&frozen,version,revision,YES);
    });
}

#define CJGUI_INTERNAL_POINTER_END_ORIGINAL_KEY_CUSTODY 1
static BOOL CjguiPointerDispatchMatchesTerminal(CjguiPointerSelectionDispatchProof *p,
    CjguiPointerTerminalCustody *t) {
    CJGuiInternalQueuedInteraction *q=p.original,*end=t.originalEnd;
    return p && t && p.window==t.window && p.generation==t.generation &&
        q.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && end.nodeKind==q.nodeKind &&
        q.pointerStreamSessionGeneration==end.pointerStreamSessionGeneration &&
        q.pointerStreamBindingEpoch==end.pointerStreamBindingEpoch && q.pointerStreamFirstSequence>0 &&
        q.pointerStreamLastSequence>=q.pointerStreamFirstSequence &&
        ((q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END && q==end) ||
         ((q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN ||
           q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE) &&
          q.pointerStreamLastSequence<=end.pointerStreamPreviousSequence));
}
static BOOL CjguiPointerDispatchPrecedesTerminal(CjguiPointerSelectionDispatchProof *p,
    CjguiPointerTerminalCustody *t) {
    return CjguiPointerDispatchMatchesTerminal(p,t) &&
        (!t.refusalReason || CjguiPointerMayAcquireDragEndSource(t) || (CjguiPointerMayAcquireOriginalKeySource(t) &&
            (p.original==t.originalBegin || (p.original==t.originalEnd &&
             CjguiOriginalCommandSnapshotsEqual(p.source,t.acquiredAtBegin)))));
}

static BOOL CjguiPointerHasRetiredSelectionReceipt(CJGuiInternalSession *ctx) {
    return !ctx.installedRangeBasis && ctx.ownedTextSessionEnabled && ctx.selectionReceiptTransferId &&
        ctx.selectionReceiptTransferId == ctx.retiredSelectionReceiptTransferId &&
        ctx.selectionReceiptBindingEpoch != ctx.ownedTextSessionBindingEpoch;
}

static BOOL CjguiPointerAcquisitionPredecessorIsCurrent(CJGuiInternalSession *ctx,
    CjguiPointerSelectionDispatchProof *p) {
    return p.acquisitionBinding && p.acquisitionBinding==ctx.ownedTextSessionBindingEpoch &&
        p.acquisitionPrecedingTransfer==ctx.selectionReceiptTransferId &&
        (p.acquisitionAfterRetiredSelection ? CjguiPointerHasRetiredSelectionReceipt(ctx) :
            (p.ownerVersion==ctx.selectionReceiptOwnerVersion && p.ownerRevision==ctx.selectionReceiptOwnerRevision));
}

static BOOL CjguiPointerAcquisitionMatchesTransfer(CJGuiInternalSession *ctx,
    CjguiPointerSelectionDispatchProof *p,CjguiSelectionTransferCapsule *c) {
    CjguiPointerTerminalCustody *terminal=ctx.pointerTerminalCustody;
    CJGuiInternalQueuedInteraction *begin=terminal.originalBegin;
    CjguiInternalInstalledRangeCandidate before=c.aInstalledRangeBasis.candidate;
    CjguiInternalInstalledRangeCandidate after=c.bInputBasis.candidate;
    BOOL original= p.acquisitionFromPendingBegin ?
        (p.original==terminal.originalEnd && CjguiPointerMayAcquireOriginalKeySource(terminal)) :
        p.original==begin;
    return original && !terminal.originalA && !terminal.completed &&
        [terminal.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] &&
        p.window==terminal.window && p.window==ctx.window && NSApp.keyWindow==ctx.window &&
        p.generation==terminal.generation && p.generation==ctx.sessionGeneration &&
        c.window==ctx.window && c.overlay==ctx.composableSceneOverlay &&
        CjguiPointerAcquisitionPredecessorIsCurrent(ctx,p) &&
        p.acquisitionBinding==c.aOwnedTextSessionBindingEpoch &&
        after.windowInstanceToken && after.windowInstanceToken==ctx.selectionPaintWindowToken &&
        after.contextEpoch && (!before.contextEpoch || before.contextEpoch==after.contextEpoch) &&
        after.rendererSessionGeneration==p.generation && after.ownerVersion==p.ownerVersion &&
        c.bNodeId==begin.nodeId && c.bResourceId==begin.resourceId && c.bNodeKind==begin.nodeKind;
}

static BOOL CjguiPointerCommandMatchesEnd(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    CjguiPointerSelectionDispatchProof *p,CjguiPointerTerminalCustody *terminal) {
    CjguiCaretInputSnapshot *source=p.source;
    CJGuiInternalQueuedInteraction *end=terminal.originalEnd;
    return source && input.dependency==CjguiOriginalKeyPointerEnd && input.pointerTerminal==terminal &&
        input.declaration && input.event.type==NSEventTypeKeyDown && input.phase==0 && !input.refusalReason &&
        input.window==ctx.window && input.event.window==ctx.window &&
        input.origin.sessionGeneration==p.generation && p.generation==ctx.sessionGeneration &&
        p.original==end &&
        input.origin.bindingEpoch && input.origin.bindingEpoch==source.candidate.bindingEpoch &&
        input.origin.ownerVersion==p.ownerVersion && source.acceptedVersion==p.ownerVersion &&
        source.candidate.nodeId==end.nodeId && source.candidate.resourceId==end.resourceId &&
        source.nodeKind==end.nodeKind &&
        (input.declaration.completionPolicy==0 ||
         (CjguiOriginalCommandSnapshotsEqual(input.pointerHistorySource,source) &&
          input.pointerHistorySource.acceptedSequence==source.acceptedSequence));
}

static BOOL CjguiOnlyPointerCommandsAwaitEnd(CJGuiInternalSession *ctx,CjguiPointerSelectionDispatchProof *p,
    CjguiPointerTerminalCustody *terminal) {
    if (!CjguiPointerMayAcquireOriginalKeySource(terminal)) return NO;
    BOOL found=NO;
    for (CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if (input.pointerTerminal!=terminal || input.phase || input.event.type!=NSEventTypeKeyDown) continue;
        if (!CjguiPointerCommandMatchesEnd(ctx,input,p,terminal)) return NO;
        found=YES;
    }
    return found;
}

static BOOL CjguiPointerOriginalKeyWaitsForB(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,CjguiSelectionTransferCapsule *c) {
    CjguiPointerSelectionDispatchProof *p=c.pointerSelectionDispatch;
    CjguiCaretInputSnapshot *a=p.source;
    CjguiPointerTerminalCustody *t=input.pointerTerminal;
    BOOL movePredecessor=input.dependency==CjguiOriginalKeyPointerMove && p &&
        p.original==input.pointerPredecessor && p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE &&
        p.original.pointerStreamLastSequence==input.pointerPredecessorSequence &&
        p.original.pointerStreamSessionGeneration==t.generation &&
        p.original.pointerStreamBindingEpoch==t.originalBegin.pointerStreamBindingEpoch &&
        p.original.coordinateEpoch==t.originalBegin.coordinateEpoch &&
        p.original.coordinateSessionGeneration==t.originalBegin.coordinateSessionGeneration &&
        p.original.nodeId==t.originalBegin.nodeId && p.original.resourceId==t.originalBegin.resourceId &&
        p.original.nodeKind==t.originalBegin.nodeKind;
    BOOL predecessor=input.dependency==CjguiOriginalKeyPointerMove ? movePredecessor :
        (CjguiPointerDispatchPrecedesTerminal(p,t) ||
            (CjguiPointerMayAcquireOriginalKeySource(t) &&
             (p.acquisitionFromPendingBegin || CjguiPointerCommandMatchesEnd(ctx,input,p,t))));
    if (!(input.phase==0 && !input.refusalReason && !input.completedB && !t.completed &&
        t==ctx.pointerTerminalCustody && t.window==ctx.window && t.generation==ctx.sessionGeneration &&
        p==ctx.pointerSelectionDispatch && predecessor)) return NO;
    if (p.acquisitionBinding) return CjguiPointerAcquisitionMatchesTransfer(ctx,p,c);
    return a &&
        c.aInstalledRangeBasis.candidate.rendererSessionGeneration==ctx.sessionGeneration && c.window==ctx.window && c.aInstalledRangeBasis.candidate.windowInstanceToken==a.candidate.windowInstanceToken &&
        c.aInstalledRangeBasis.candidate.contextEpoch==a.candidate.contextEpoch && c.aInstalledRangeBasis.candidate.nonce==a.candidate.nonce &&
        c.aOwnedTextSessionBindingEpoch==a.candidate.bindingEpoch && c.aProxyGeneration==a.proxyGeneration &&
        c.aSelectionRevision==a.selectionRevision && c.aObservedAckSequence==a.acceptedSequence &&
        c.aObservedAckVersion==a.acceptedVersion && c.proxy==a.proxy && NSEqualRanges(c.aSelection,a.selection) &&
        [[c.aBody.string dataUsingEncoding:NSUTF8StringEncoding] isEqualToData:a.body];
}
CjguiInternalRendererStatus cjgui_internal_renderer_freeze_pointer_selection_dispatch(uint64_t session,
    const CjguiInternalPointerSelectionOrigin *origin,int64_t version,int64_t revision,
    int64_t anchor,int64_t focus,uint64_t *outIdentity) {
    if(!origin || !outIdentity)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outIdentity=0;CjguiInternalPointerSelectionOrigin v=*origin;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *q=ctx.pumpedPointerInteraction;
        if(!q || q.kind!=v.phase || q.pointerStreamPhase!=v.phase || q.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
            v.generation!=ctx.sessionGeneration || q.pointerStreamSessionGeneration!=v.generation ||
            q.pointerStreamBindingEpoch!=v.gesture || q.pointerStreamFirstSequence!=v.first ||
            q.pointerStreamLastSequence!=v.last || q.pointerStreamPreviousSequence!=v.previous ||
            q.coordinateEpoch!=v.coordinate || q.projectionVersion!=v.scene || q.nodeId!=v.nodeId ||
            q.resourceId!=v.resourceId || q.nodeKind!=v.nodeKind || !v.first || !v.coordinate ||
            ctx.nextPointerSelectionDispatch==UINT64_MAX)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCaretInputSnapshot *source=CjguiCaptureCaretInputSnapshot(ctx);
        CjguiPointerTerminalCustody *terminal=ctx.pointerTerminalCustody;
        if(!source && q==terminal.originalBegin && terminal.window==ctx.window &&
            terminal.generation==ctx.sessionGeneration && !terminal.refusalReason &&
            CjguiPointerPreFocusSnapshotStillInstalled(ctx,terminal.originalA))source=terminal.originalA;
        // An accepted BEGIN can legitimately have no prior text responder.
        // Freeze its real dispatched event and owner metadata. The exact
        // installed target will supply the first usable text snapshot.
        BOOL beginAcquisition=!source && q==terminal.originalBegin && !terminal.originalA &&
            [terminal.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] &&
            terminal.window==ctx.window && terminal.generation==v.generation &&
            ctx.selectionReceiptTransferId && ctx.ownedTextSessionBindingEpoch &&
            NSApp.keyWindow==ctx.window && (!terminal.originalEnd || CjguiPointerMayAcquireOriginalKeySource(terminal));
        // A stationary UP can replace its still-pending BEGIN restore. Carry
        // the same proven predecessor to the single installation for this click.
        CjguiPointerSelectionDispatchProof *begin=ctx.pointerSelectionDispatch;
        BOOL pendingBegin=!source && q==terminal.originalEnd && q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END &&
            CjguiPointerMayAcquireOriginalKeySource(terminal) && !terminal.completed &&
            !terminal.acquiredAtBegin && begin.original==terminal.originalBegin && !begin.actualB &&
            CjguiPointerDispatchMatchesTerminal(begin,terminal) && begin.window==ctx.window &&
            begin.generation==ctx.sessionGeneration && NSApp.keyWindow==ctx.window &&
            begin.ownerVersion==version && begin.ownerRevision==revision && begin.anchor==anchor && begin.focus==focus &&
            CjguiPointerAcquisitionPredecessorIsCurrent(ctx,begin);
        BOOL acquisition=beginAcquisition || pendingBegin;
        // The receipt left by an explicit unbind is a transfer predecessor.
        // The new owner's version and revision come from this BEGIN and are
        // checked again when the new text selection is installed.
        BOOL afterRetiredSelection = acquisition && version>=0 && revision>=0 &&
            CjguiPointerHasRetiredSelectionReceipt(ctx);
        if((!source && !acquisition) || (source && source.acceptedVersion!=version) ||
            (!afterRetiredSelection && (ctx.selectionReceiptOwnerVersion!=version ||
                ctx.selectionReceiptOwnerRevision!=revision))) {
            if (getenv("CJGUI_KEY_ENTRY_TRACE") && [terminal.refusalReason
                isEqualToString:@"pointer_BEGIN_actual_source_unavailable"])
                fprintf(stderr,"CJGUI_POINTER_ACQUISITION phase=freeze_refused event=%u source=%d source_version=%lld "
                    "expected_version=%lld owner_version=%lld revision=%lld expected_revision=%lld\n",
                    q.kind,source!=nil,(long long)source.acceptedVersion,(long long)version,
                    (long long)ctx.selectionReceiptOwnerVersion,(long long)ctx.selectionReceiptOwnerRevision,(long long)revision);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        CjguiRetirePointerDispatchCharge(ctx,ctx.pointerSelectionDispatch);ctx.pointerSelectionDispatch=nil;
        uint64_t charge=256+source.body.length;
        if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        CjguiPointerSelectionDispatchProof *p=[CjguiPointerSelectionDispatchProof new];
        p.identity=++ctx.nextPointerSelectionDispatch;p.original=q;p.window=ctx.window;p.generation=ctx.sessionGeneration;
        p.source=source;p.ownerVersion=version;p.ownerRevision=revision;p.anchor=anchor;p.focus=focus;
        if (acquisition) {
            p.acquisitionBinding=ctx.ownedTextSessionBindingEpoch;
            p.acquisitionPrecedingTransfer=ctx.selectionReceiptTransferId;
            p.acquisitionAfterRetiredSelection=afterRetiredSelection;
            p.acquisitionFromPendingBegin=pendingBegin;
            if (pendingBegin && getenv("CJGUI_KEY_ENTRY_TRACE"))
                fprintf(stderr,"CJGUI_POINTER_ACQUISITION phase=stationary_END_from_pending_BEGIN gesture=%llu transfer=%llu\n",
                    (unsigned long long)q.pointerStreamBindingEpoch,(unsigned long long)p.acquisitionPrecedingTransfer);
            if (afterRetiredSelection && getenv("CJGUI_KEY_ENTRY_TRACE"))
                fprintf(stderr,"CJGUI_POINTER_ACQUISITION phase=retired_predecessor transfer=%llu previous_binding=%llu "
                    "binding=%llu version=%lld revision=%lld\n",
                    (unsigned long long)p.acquisitionPrecedingTransfer,
                    (unsigned long long)ctx.selectionReceiptBindingEpoch,
                    (unsigned long long)p.acquisitionBinding,(long long)version,(long long)revision);
        }
        p.chargedBytes=charge;ctx.retainedAfterCaretInputBytes+=charge;ctx.pointerSelectionDispatch=p;
        *outIdentity=p.identity;return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_bind_pointer_selection_dispatch(uint64_t session,uint64_t identity,uint64_t transfer) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerSelectionDispatchProof *p=ctx.pointerSelectionDispatch;
        CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;CjguiCaretInputSnapshot *a=p.source;
        if (identity && p.identity==identity && c.transferId==transfer && p.acquisitionBinding &&
            CjguiPointerAcquisitionMatchesTransfer(ctx,p,c)) {
            c.pointerSelectionDispatch=p;return CJGUI_INTERNAL_RENDERER_OK;
        }
        if(!identity || p.identity!=identity || !a || c.transferId!=transfer || c.window!=p.window ||
            p.generation!=ctx.sessionGeneration || c.aInstalledRangeBasis.candidate.nonce!=a.candidate.nonce ||
            c.aOwnedTextSessionBindingEpoch!=a.candidate.bindingEpoch || c.aInstalledRangeBasis.candidate.contextEpoch!=a.candidate.contextEpoch ||
            c.aInstalledRangeBasis.candidate.windowInstanceToken!=a.candidate.windowInstanceToken || c.aProxyGeneration!=a.proxyGeneration ||
            c.aSelectionRevision!=a.selectionRevision || c.aObservedAckSequence!=a.acceptedSequence ||
            c.aObservedAckVersion!=a.acceptedVersion || c.proxy!=a.proxy || !NSEqualRanges(c.aSelection,a.selection) ||
            ![[c.aBody.string dataUsingEncoding:NSUTF8StringEncoding] isEqualToData:a.body])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        c.pointerSelectionDispatch=p;return CJGUI_INTERNAL_RENDERER_OK;
    });
}
#include "cjgui_macos_pointer_move_dispatch.inc"

CjguiInternalRendererStatus cjgui_internal_renderer_complete_pointer_selection_dispatch(uint64_t session,uint64_t identity,
    uint64_t generation,uint64_t window,uint64_t context,const CjguiInternalSelectionTransferReceipt *receipt,
    int64_t version,int64_t revision,int64_t anchor,int64_t focus,uint8_t coversEnd) {
    if(!receipt || coversEnd>2)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalSelectionTransferReceipt frozen=*receipt;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerSelectionDispatchProof *p=ctx.pointerSelectionDispatch;
        if(!identity || p.identity!=identity || p.generation!=generation || p.window!=ctx.window ||
            (p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ? !coversEnd : coversEnd!=0))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(ctx);
        BOOL unchangedMove=!coversEnd &&
            p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE &&
            p.original.pointerStreamSessionGeneration==generation &&
            p.original.pointerStreamBindingEpoch==ctx.pointerTerminalCustody.originalBegin.pointerStreamBindingEpoch &&
            p.original.coordinateEpoch==ctx.pointerTerminalCustody.originalBegin.coordinateEpoch &&
            p.original.coordinateSessionGeneration==ctx.pointerTerminalCustody.originalBegin.coordinateSessionGeneration &&
            p.ownerVersion==version && p.ownerRevision==revision && p.anchor==anchor && p.focus==focus &&
            frozen.transferId==actual.candidate.nonce && CjguiOriginalCommandSnapshotsEqual(p.source,actual);
        if(!actual || !CjguiCaretSnapshotMatchesActual(ctx,actual) ||
            (coversEnd==2 ? (!CjguiOriginalCommandSnapshotsEqual(p.source,actual) ||
                p.ownerVersion!=version || p.ownerRevision!=revision || p.anchor!=anchor || p.focus!=focus)
             : ctx.selectionReceiptPointerDispatch!=p && !unchangedMove))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInternalRendererStatus metadata=CjguiPublishInstalledSelectionOwnerOnMain(ctx,generation,window,context,&frozen,version,revision,NO);
        if(metadata!=CJGUI_INTERNAL_RENDERER_OK)return metadata;
        CjguiFrameCadenceChoice(ctx,anchor,focus,revision);
        p.actualB=actual;
        CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
        BOOL refusedMove=NO;
        if (!coversEnd && p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE)
            refusedMove=!CjguiCompletePointerMove(ctx,p,t,actual);
        if (!coversEnd && p.original==t.originalBegin && t.window==ctx.window && t.generation==generation)
            t.beginInstalledTransfer=frozen.transferId;
        if (getenv("CJGUI_KEY_ENTRY_TRACE") && [t.refusalReason
            isEqualToString:@"pointer_BEGIN_actual_source_unavailable"])
            fprintf(stderr,"CJGUI_POINTER_ACQUISITION phase=completion event=%u exact=%d context=%llu:%llu "
                "target=%llu:%llu resource=%lld:%lld version=%lld:%lld begin=%d same=%d sequence=%llu:%llu choice=%lld:%lld:%lld:%lld\n",
                p.original.kind,CjguiPointerMayAcquireOriginalKeySource(t),
                (unsigned long long)actual.candidate.contextEpoch,(unsigned long long)context,
                (unsigned long long)actual.candidate.nodeId,(unsigned long long)p.original.nodeId,
                (long long)actual.candidate.resourceId,(long long)p.original.resourceId,
                (long long)actual.candidate.ownerVersion,(long long)version,t.acquiredAtBegin!=nil,
                CjguiOriginalCommandSnapshotsEqual(p.source,t.acquiredAtBegin),
                (unsigned long long)p.source.acceptedSequence,(unsigned long long)t.acquiredAtBegin.acceptedSequence,
                (long long)p.anchor,(long long)p.focus,(long long)anchor,(long long)focus);
        if (!coversEnd && t.refusalReason && p.original==t.originalBegin &&
            (CjguiPointerMayAcquireOriginalKeySource(t) || !t.originalEnd) &&
            [t.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] &&
            t.generation==generation && t.window==ctx.window && !t.acquiredAtBegin &&
            actual.candidate.windowInstanceToken==window && actual.candidate.contextEpoch==context &&
            actual.candidate.nodeId==p.original.nodeId && actual.candidate.resourceId==p.original.resourceId &&
            actual.candidate.ownerVersion==version && NSApp.keyWindow==ctx.window &&
            CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay)) {
            uint64_t charge=256+actual.body.length;
            if (charge<=kCjguiAfterCaretByteCapacity &&
                ctx.retainedAfterCaretInputBytes<=kCjguiAfterCaretByteCapacity-charge) {
                t.acquiredAtBegin=actual;t.chargedBytes=charge;ctx.retainedAfterCaretInputBytes+=charge;
            }
        }
        if(coversEnd) {
            if(t.completed || p.original!=t.originalEnd || !CjguiPointerDispatchMatchesTerminal(p,t))
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            CjguiCaretInputSnapshot *source=t.originalA;
            if (p.acquisitionFromPendingBegin) {
                CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
                if (coversEnd!=1 || !CjguiPointerMayAcquireOriginalKeySource(t) || t.acquiredAtBegin ||
                    actual.candidate.windowInstanceToken!=window || actual.candidate.contextEpoch!=context ||
                    actual.candidate.ownerVersion!=p.ownerVersion || actual.candidate.nodeId!=p.original.nodeId ||
                    actual.candidate.resourceId!=p.original.resourceId || actual.nodeKind!=p.original.nodeKind ||
                    NSApp.keyWindow!=ctx.window || !CjguiInputProxyIsFirstResponder(overlay) ||
                    overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight)
                    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
                source=actual;
                t.refusalReason=nil;
            } else if (t.refusalReason) {
                CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
                if (t.originalA ||
                    ![t.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] ||
                    !p.source || p.source.candidate.windowInstanceToken!=window ||
                    p.source.candidate.contextEpoch!=context || p.ownerVersion!=version ||
                    NSApp.keyWindow!=ctx.window || !CjguiInputProxyIsFirstResponder(overlay) ||
                    overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight)
                    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
                BOOL sameBeginSource = CjguiPointerMayAcquireOriginalKeySource(t) &&
                    CjguiOriginalCommandSnapshotsEqual(p.source,t.acquiredAtBegin) &&
                    p.source.acceptedSequence==t.acquiredAtBegin.acceptedSequence &&
                    p.anchor==anchor && p.focus==focus;
                // A no-change END can cover the choice already installed by
                // its BEGIN. The original-command recovery still requires a
                // real END installation.
                BOOL sameDragSource = CjguiPointerMayAcquireDragEndSource(t) && p.original==t.originalEnd &&
                    CjguiOriginalCommandSnapshotsEqual(p.source,actual) &&
                    actual.acceptedSequence==p.source.acceptedSequence;
                if (coversEnd==2 && !sameDragSource && (!sameBeginSource ||
                    t.beginInstalledTransfer!=frozen.transferId || actual.acceptedSequence!=p.source.acceptedSequence))
                    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
                if (getenv("CJGUI_KEY_ENTRY_TRACE")) fprintf(stderr,
                    "CJGUI_POINTER_FOCUS_ACQUIRED gesture=%llu end_sequence=%llu transfer=%llu owner=%lld revision=%lld basis=BEGIN_source_unavailable\n",
                    (unsigned long long)t.originalEnd.pointerStreamBindingEpoch,
                    (unsigned long long)t.originalEnd.pointerStreamLastSequence,
                    (unsigned long long)frozen.transferId,(long long)version,(long long)revision);
                if (sameBeginSource) {
                    source=t.acquiredAtBegin;
                    t.refusalReason=nil;
                } else if ((coversEnd==1 || coversEnd==2) && CjguiPointerMayAcquireDragEndSource(t) &&
                           p.original==t.originalEnd && p.ownerVersion==version &&
                           p.source.acceptedVersion==version &&
                           p.source.candidate.nodeId==p.original.nodeId &&
                           p.source.candidate.resourceId==p.original.resourceId &&
                           p.source.nodeKind==p.original.nodeKind &&
                           actual.candidate.nodeId==p.original.nodeId &&
                           actual.candidate.resourceId==p.original.resourceId &&
                           actual.nodeKind==p.original.nodeKind) {
                    // END's installation, or its unchanged exact actual
                    // UPDATE receipt validated above, authorizes the text.
                    source=p.source;
                    t.refusalReason=nil;
                } else if (coversEnd==1 && p.anchor==anchor && p.focus==focus &&
                           CjguiOnlyPointerCommandsAwaitEnd(ctx,p,t)) {
                    // END may certify an already-declared command from its
                    // actual pre-installation source. History additionally
                    // requires the exact source frozen by the original key.
                    source=p.source;
                    t.refusalReason=nil;
                    if (getenv("CJGUI_KEY_ENTRY_TRACE")) fprintf(stderr,
                        "CJGUI_POINTER_COMMAND_END_CERTIFIED gesture=%llu version=%lld binding=%llu transfer=%llu\n",
                        (unsigned long long)t.originalEnd.pointerStreamBindingEpoch,(long long)version,
                        (unsigned long long)p.source.candidate.bindingEpoch,(unsigned long long)frozen.transferId);
                } else {
                    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions)
                        if (queued.originalCommandKey.pointerTerminal==t)
                            queued.originalCommandKey.refusalReason=@"pointer_acquired_source_superseded";
                    CjguiRetirePointerTerminalCharge(ctx,t);
                    ctx.pointerTerminalCustody=nil;
                    CjguiRetirePointerDispatchCharge(ctx,p);
                    CjguiOwnerPumpTicketNoteWork(ctx);
                    return CJGUI_INTERNAL_RENDERER_OK;
                }
            }
            if(ctx.caretInputBranch)CjguiRejectCaretInputBranch(ctx,ctx.caretInputBranch,"pointer_terminal_actual_choice");
            CjguiCaretInputBranch *branch=[CjguiCaretInputBranch new];
            branch.origin=source;branch.result=actual;branch.valid=YES;
            branch.settledSequence=ctx.lastVerticalInputSequence;branch.lastProducedSequence=branch.settledSequence;
            ctx.caretInputBranch=branch;t.branch=branch;t.actualB=actual;t.completed=YES;
            for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
                CjguiOriginalCommandKey *input=q.originalCommandKey;
                if(input.dependency==CjguiOriginalKeyPointerEnd && input.pointerTerminal==t && input.phase==0 && !input.refusalReason) {
                    const NSEventModifierFlags shortcuts=NSEventModifierFlagCommand |
                        NSEventModifierFlagControl | NSEventModifierFlagOption;
                    if (p.acquisitionFromPendingBegin &&
                        (input.declaration || (input.event.modifierFlags & shortcuts) ||
                            (input.event.type==NSEventTypeKeyDown &&
                                !CjguiEventCanProduceOrdinaryTextRange(input.event)))) {
                        input.refusalReason=@"original_pointer_command_predecessor_missing";
                        continue;
                    }
                    if (input.pointerHistorySource && !CjguiPointerCommandMatchesEnd(ctx,input,p,t)) {
                        input.refusalReason=@"original_pointer_history_source_retired";
                        continue;
                    }
                    input.originalA=source;input.branch=branch;input.completedB=actual;
                    CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,actual);
                }
            }
            if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
                "CJGUI_POINTER_END_ORIGINAL_KEYS_READY gesture=%llu end_sequence=%llu transfer=%llu covered=%u owner=%lld revision=%lld\n",
                (unsigned long long)t.originalEnd.pointerStreamBindingEpoch,(unsigned long long)t.originalEnd.pointerStreamLastSequence,
                (unsigned long long)frozen.transferId,coversEnd,(long long)version,(long long)revision);
        }
        BOOL keepLiveMove=refusedMove && CjguiRefusedMoveHasProvenLiveSuccessor(ctx,t,p.original,p.source);
        CjguiRetirePointerDispatchCharge(ctx,p);
        if(refusedMove && !keepLiveMove)CjguiCancelRefusedMoveCapture(ctx,t);
        CjguiOwnerPumpTicketNoteWork(ctx);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_refuse_pointer_selection_dispatch(uint64_t session,uint64_t identity) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerSelectionDispatchProof *p=ctx.pointerSelectionDispatch;
        CjguiPointerTerminalCustody *terminal=ctx.pointerTerminalCustody;
        BOOL refusedMove=NO;
        if(!identity && terminal && !terminal.completed &&
            terminal.originalEnd==ctx.pumpedPointerInteraction &&
            ctx.pumpedPointerInteraction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END) {
            terminal.refusalReason=@"original_pointer_END_not_admitted_by_consumer";
            for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
                CjguiOriginalCommandKey *input=q.originalCommandKey;
                if(input.pointerTerminal==terminal && input.dependency==CjguiOriginalKeyPointerEnd)
                    input.refusalReason=terminal.refusalReason;
            }
            CjguiOwnerPumpTicketNoteWork(ctx);return CJGUI_INTERNAL_RENDERER_OK;
        }
        if(!identity || p.identity!=identity)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE && !p.actualB) {
            refusedMove=YES;
            CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
            CjguiSetPointerMoveDisposition(t,p.original,2);
            for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
                CjguiOriginalCommandKey *input=q.originalCommandKey;
                if(input.dependency==CjguiOriginalKeyPointerMove && input.pointerTerminal==t &&
                    input.pointerPredecessor==p.original && input.pointerPredecessorSequence==p.original.pointerStreamLastSequence &&
                    !input.phase && !input.completedB)input.refusalReason=@"original_pointer_move_refused";
            }
        }
        if(p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END &&
            !ctx.pointerTerminalCustody.completed && p.original==ctx.pointerTerminalCustody.originalEnd) {
            CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;t.refusalReason=@"original_pointer_END_refused";
            for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
                CjguiOriginalCommandKey *input=q.originalCommandKey;
                if(input.pointerTerminal==t && input.dependency==CjguiOriginalKeyPointerEnd)
                    input.refusalReason=t.refusalReason;
            }
        }
        BOOL keepLiveMove=refusedMove && CjguiRefusedMoveHasProvenLiveSuccessor(ctx,terminal,p.original,p.source);
        CjguiRetirePointerDispatchCharge(ctx,p);
        if(refusedMove && !keepLiveMove)CjguiCancelRefusedMoveCapture(ctx,terminal);
        CjguiOwnerPumpTicketNoteWork(ctx);return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_selection_paint_publication(
    uint64_t session, uint64_t transferId, uint64_t generation, uint64_t binding,
    uint64_t proxyGeneration, uint64_t nativeRevision, int64_t ownerVersion,
    int64_t ownerRevision, uint8_t proxyOnly, uint8_t *outNeedsProjection) {
    if (!outNeedsProjection) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outNeedsProjection = 0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
        if (!transferId || ctx.selectionPaintTransferId != transferId ||
            generation != ctx.sessionGeneration || generation != ctx.selectionPaintSessionGeneration ||
            binding != ctx.selectionPaintBindingEpoch || proxyGeneration != ctx.selectionPaintProxyGeneration ||
            nativeRevision != ctx.selectionPaintNativeRevision || ownerVersion != ctx.selectionPaintOwnerVersion ||
            ownerRevision < 0 || !basis.hasReceipt || basis.selectionTransferId != transferId ||
            basis.proxyGeneration != proxyGeneration || basis.selectionRevision != nativeRevision)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInternalSelectionTransferReceipt receipt={0};
        receipt.transferId=transferId;receipt.sceneVersion=ctx.selectionReceiptSceneVersion;
        receipt.bindingEpoch=binding;receipt.proxyGeneration=proxyGeneration;receipt.selectionRevision=nativeRevision;
        receipt.nodeId=basis.candidate.nodeId;receipt.resourceId=basis.candidate.resourceId;
        receipt.nodeKind=basis.proxyNodeKind;receipt.projectionVersion=basis.installedProjectionVersion;
        receipt.selectionStart16=basis.actualSelectionStart16;receipt.selectionEnd16=basis.actualSelectionEnd16;
        receipt.firstResponder=1;
        CjguiInternalRendererStatus published=CjguiPublishInstalledSelectionOwnerOnMain(ctx,generation,
            basis.candidate.windowInstanceToken,basis.candidate.contextEpoch,&receipt,ownerVersion,ownerRevision,NO);
        if(published!=CJGUI_INTERNAL_RENDERER_OK)return published;
        CJGuiInternalComposableSceneOverlay *edge = ctx.composableSceneOverlay;
        if (edge.dragEdgeScrollActive && edge.pointerCaptureActive && edge.dragEdgeScrollPhase == 3) {
            edge.dragEdgeSelectionTransfer = transferId;
            edge.dragEdgeSelectionAfterFrame = ctx.view.frameIndex;
            if (getenv("CJGUI_DRAG_EDGE_TRACE"))
                fprintf(stderr, "CJGUI_POINTER_EDGE_SCROLL_SELECTION gesture=%llu transfer=%llu owner_version=%lld owner_revision=%lld frame=%llu\n",
                    (unsigned long long)edge.pointerCaptureGestureEpoch, (unsigned long long)transferId,
                    (long long)ownerVersion, (long long)ownerRevision,
                    (unsigned long long)ctx.view.frameIndex);
        }
        BOOL otherDeclaredSelection = NO;
        for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
            if (node.node.nodeId != basis.candidate.nodeId && node.textDeclaredSelectionDecorations.count > 0) {
                otherDeclaredSelection = YES; break;
            }
        }
        if (proxyOnly && !otherDeclaredSelection) {
            ctx.selectionPaintTransferId = 0;
            ctx.selectionPaintStagedScene = 0;
            [ctx.composableSceneOverlay setNeedsDisplay:YES];
        } else {
            *outNeedsProjection = 1;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_selection_paint_publication(
    uint64_t session, uint64_t transferId, uint64_t generation, uint64_t binding,
    int64_t ownerVersion, int64_t ownerRevision, uint64_t sceneVersion) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        // A proxy-only publication has already retired this paint obligation.
        if (!ctx.selectionPaintTransferId) return CJGUI_INTERNAL_RENDERER_OK;
        if (ctx.selectionPaintTransferId != transferId || generation != ctx.sessionGeneration ||
            generation != ctx.selectionPaintSessionGeneration || binding != ctx.selectionPaintBindingEpoch ||
            ownerVersion != ctx.selectionPaintOwnerVersion || ownerRevision != ctx.selectionPaintOwnerRevision ||
            ownerRevision < 0 || sceneVersion <= ctx.selectionPaintInstalledScene ||
            ctx.stagedComposableSceneVersion != sceneVersion)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        ctx.selectionPaintStagedScene = sceneVersion;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_restore_a(
    uint64_t session, uint64_t transferId) {
    if (!transferId) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
        CjguiCancelSelectionTransferBPreparation(capsule);
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
        if (!capsule || capsule.transferId != transferId || ctx.selectionTransferId != transferId ||
            !overlay || capsule.overlay != overlay || capsule.window != ctx.window ||
            !CjguiSelectionTransferCellState(session, transferId, &state, NULL) ||
            (state != CJGUI_SELECTION_TRANSFER_FINALIZING && state != CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED) ||
            !capsule.proxy || capsule.proxy != overlay.inputProxy ||
            ctx.composableSceneVersion != capsule.aSceneVersion ||
            (capsule.aNodeId && CjguiSelectionTransferFindNodeIndex(overlay, capsule.aNodeId, capsule.aProjectionVersion,
                capsule.aResourceId, capsule.aNodeKind) == NSNotFound)) {
            (void)cjgui_internal_renderer_selection_transfer_recovery_blocked(session, transferId);
            if (ctx.selectionTransferCapsule) ctx.selectionTransferCapsule.recoveryFailed = YES;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        // A failed command candidate may return only from its own controlled
        // responder transition. User focus, a new binding or changed A is not
        // rollback permission, and must never be overwritten or focused back.
        CjguiCommandTextContext *rollbackCommand=capsule.commandTextContext;
        if (rollbackCommand && (ctx.commandTextContext!=rollbackCommand || !rollbackCommand.valid ||
            (rollbackCommand.wasKeyWindow && NSApp.keyWindow!=ctx.window) ||
            (ctx.window.firstResponder!=capsule.firstResponder &&
             ctx.window.firstResponder!=capsule.preparedSourceResponder) ||
            ctx.ownedTextSessionBindingEpoch!=capsule.aOwnedTextSessionBindingEpoch ||
            ctx.installedRangeBasis!=capsule.aInstalledRangeBasis ||
            ctx.installedRangeProxyGeneration!=capsule.aProxyGeneration ||
            overlay.installedRangeSelectionRevision!=capsule.aSelectionRevision ||
            !NSEqualRanges(capsule.proxy.selectedRange,capsule.aSelection) ||
            ![capsule.proxy.textStorage isEqualToAttributedString:capsule.aBody])) {
            (void)cjgui_internal_renderer_selection_transfer_recovery_blocked(session,transferId);
            capsule.recoveryFailed=YES;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        NSInteger activeIndex = CjguiSelectionTransferFindNodeIndex(overlay, capsule.aNodeId,
            capsule.aProjectionVersion, capsule.aResourceId, capsule.aNodeKind);
        overlay.applyingProjection = YES;
        CjguiRestorePrivateFields(capsule.proxy,capsule.aProxyFields);
        CjguiRestorePrivateFields(capsule.proxy.textContainer,capsule.aContainerFields);
        CjguiRestorePrivateFields(overlay.inputScrollProxy,capsule.aScrollFields);
        [capsule.proxy.textStorage setAttributedString:capsule.aBody ?: [[NSAttributedString alloc] initWithString:@""]];
        [capsule.proxy setSelectedRange:capsule.aSelection];
        overlay.activeNodeIndex = activeIndex;
        overlay.activeNodeId = capsule.aNodeId;
        overlay.activeProjectionVersion = capsule.aProjectionVersion;
        overlay.activeNodeResourceId = capsule.aResourceId;
        overlay.activeNodeKind = capsule.aNodeKind;
        ctx.installedRangeBasis = capsule.aInstalledRangeBasis;
        ctx.installedRangeProvisional = capsule.aInstalledRangeProvisional;
        ctx.installedRangeRecoveryBlock = capsule.aInstalledRangeRecoveryBlock;
        ctx.installedRangeProxyGeneration = capsule.aProxyGeneration;
        overlay.installedRangeSelectionRevision = capsule.aSelectionRevision;
        ctx.installedRangeBytesUsed = capsule.aBytesUsed;
        ctx.installedRangeNextSequence = capsule.aNextSequence;
        ctx.installedRangeLocalTailSequence = capsule.aLocalTailSequence;
        ctx.installedRangeObservedAckSequence = capsule.aObservedAckSequence;
        ctx.installedRangeObservedAckVersion = capsule.aObservedAckVersion;
        ctx.ownedTextSessionBindingEpoch = capsule.aOwnedTextSessionBindingEpoch;
        ctx.ownedTextSessionNodeId = capsule.aOwnedTextSessionNodeId;
        ctx.ownedTextSessionResourceId = capsule.aOwnedTextSessionResourceId;
        ctx.ownedTextSessionNodeKind = capsule.aOwnedTextSessionNodeKind;
        CjguiRestorePrivateFields(overlay,capsule.aOverlayFields);
        overlay.multilineScrollOffsets=capsule.aOffsets;
        overlay.multilineLayoutCache=capsule.aLayoutCache;
        overlay.multilineLayoutCacheOrder=capsule.aLayoutOrder;
        overlay.sourceInputParked = capsule.aSourceInputParked;
        ctx.sourceHandoffInputBlocked = capsule.aSourceHandoffInputBlocked;
        // A transfer is captured only while this very proxy is the responder;
        // B uses the same proxy. Avoid a fallible no-op responder transition
        // during rollback, and retry only if an observed identity changed.
        if (ctx.window.firstResponder != capsule.firstResponder)
            (void)[ctx.window makeFirstResponder:capsule.firstResponder];
        overlay.applyingProjection = NO;
        NSData *actual = [capsule.proxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        BOOL restoredActiveIdentity=rollbackCommand
            ? overlay.activeNodeId==[capsule.aOverlayFields[@"activeNodeId"] unsignedLongLongValue] &&
              overlay.activeProjectionVersion==[capsule.aOverlayFields[@"activeProjectionVersion"] unsignedLongLongValue] &&
              overlay.activeNodeResourceId==[capsule.aOverlayFields[@"activeNodeResourceId"] longLongValue] &&
              overlay.activeNodeKind==[capsule.aOverlayFields[@"activeNodeKind"] unsignedIntValue]
            : overlay.activeNodeId==capsule.aNodeId && overlay.activeProjectionVersion==capsule.aProjectionVersion &&
              overlay.activeNodeResourceId==capsule.aResourceId && overlay.activeNodeKind==capsule.aNodeKind;
        BOOL restored = actual && restoredActiveIdentity && [capsule.proxy.textStorage isEqualToAttributedString:capsule.aBody] &&
            [capsule.proxy.typingAttributes isEqualToDictionary:capsule.aProxyFields[@"typingAttributes"]] &&
            [CjguiCapturePrivateFields(capsule.proxy.textContainer,@[@"containerSize", @"maximumNumberOfLines", @"lineBreakMode", @"lineFragmentPadding", @"widthTracksTextView", @"heightTracksTextView"])
                isEqualToDictionary:capsule.aContainerFields] &&
            NSEqualRanges(capsule.proxy.selectedRange, capsule.aSelection) &&
            ctx.window.firstResponder == capsule.firstResponder;
        if (!restored) {
            (void)cjgui_internal_renderer_selection_transfer_recovery_blocked(session, transferId);
            capsule.recoveryFailed = YES;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        capsule.recoveryFailed = NO;
        CjguiSelectionTransferProveRestored(session, transferId);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static uint64_t CjguiSelectionTransferInputCost(uint32_t kind, id payload) {
    if (kind == 1 && [payload isKindOfClass:[NSEvent class]]) {
        NSEvent *event = payload;
        NSString *characters = event.characters ?: @"";
        return 256u + [characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    }
    if ([payload isKindOfClass:[NSString class]])
        return [(NSString *)payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if ([payload isKindOfClass:[NSAttributedString class]]) {
        NSAttributedString *text = payload;
        return [text.string lengthOfBytesUsingEncoding:NSUTF8StringEncoding] + text.length * 32u;
    }
    return UINT64_MAX;
}

// Bounded facts precede PKEQ holding; identity stays on the actual NSEvent
// through only the replay already permitted by the original transfer proof.
static char gCjguiEarlyKeyIdentityKey;
static uint64_t gCjguiEarlyKeyNextIdentity = 1;
static uint32_t gCjguiEarlyKeyRecordCount;
static void CjguiEarlyKeyTrace(CJGuiInternalSession *ctx, NSEvent *event,
    const char *phase, uint32_t disposition) {
    if (!getenv("CJGUI_EARLY_KEY_TRACE") || !ctx || ![event isKindOfClass:[NSEvent class]] ||
        (event.type != NSEventTypeKeyDown && event.type != NSEventTypeKeyUp) ||
        gCjguiEarlyKeyRecordCount >= 512) return;
    const char *filter=getenv("CJGUI_EARLY_KEY_FILTER");
    if (filter && *filter) {
        char list[160], key[16];
        snprintf(list,sizeof(list),",%.150s,",filter);
        snprintf(key,sizeof(key),",%u,",(unsigned)event.keyCode);
        if (!strstr(list,key)) return;
    }
    NSNumber *identity = objc_getAssociatedObject(event, &gCjguiEarlyKeyIdentityKey);
    if (!identity) {
        identity = @(gCjguiEarlyKeyNextIdentity++);
        objc_setAssociatedObject(event, &gCjguiEarlyKeyIdentityKey, identity, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    ++gCjguiEarlyKeyRecordCount;
    NSString *characters = event.characters ?: @"";
    char shortCharacters[65] = {0};
    NSUInteger shortLength = MIN((NSUInteger)16, characters.length);
    for (NSUInteger i = 0; i < shortLength; ++i)
        snprintf(shortCharacters + i * 4, 5, "%04x", (unsigned)[characters characterAtIndex:i]);
    CGEventRef cgEvent = event.CGEvent;
    fprintf(stderr, "CJGUI_KEY_OBSERVATION pid=%d received=%llu mono_ns=%llu phase=%s disposition=%u "
        "userdata=%lld chars16_len=%lu chars16=%s event_time=%.9f window=%ld key_window=%ld first_class=%s\n",
        getpid(), identity.unsignedLongLongValue,
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns(), phase, disposition,
        (long long)(cgEvent ? CGEventGetIntegerValueField(cgEvent, kCGEventSourceUserData) : 0),
        (unsigned long)characters.length, shortCharacters, event.timestamp,
        (long)event.windowNumber, (long)NSApp.keyWindow.windowNumber,
        NSStringFromClass([ctx.window.firstResponder class]).UTF8String ?: "nil");
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    fprintf(stderr, "CJGUI_EARLY_KEY pid=%d session=%llu received=%llu phase=%s disposition=%u "
        "timestamp=%.9f type=%lu key=%u flags=%llu window=%ld target_window=%ld first=%d "
        "scene=%llu transfer=%llu installed=%llu proxy=%llu selection=%llu binding=%llu retained=%lu\n",
        getpid(), (unsigned long long)ctx.rendererSessionToken, identity.unsignedLongLongValue,
        phase, disposition, event.timestamp, (unsigned long)event.type, event.keyCode,
        (unsigned long long)event.modifierFlags, (long)event.windowNumber, (long)ctx.window.windowNumber,
        CjguiInputProxyIsFirstResponder(overlay), (unsigned long long)ctx.composableSceneVersion,
        (unsigned long long)ctx.selectionTransferId, (unsigned long long)ctx.selectionReceiptTransferId,
        (unsigned long long)ctx.installedRangeProxyGeneration,
        (unsigned long long)overlay.installedRangeSelectionRevision,
        (unsigned long long)ctx.selectionReceiptBindingEpoch,
        (unsigned long)ctx.selectionTransferCapsule.retainedInputs.count);
}

// Default-off own synthetic pointer observations; 40 renderer +24 host =64.
static uint32_t gCjguiOwnedPointerCount;
static void CjguiOwnedPointerTrace(CJGuiInternalSession *ctx,NSEvent *event,const char *phase,BOOL deferred) {
    const char *mode = getenv("CJGUI_OWNED_POINTER_TRACE");
    if (!mode || (strcmp(mode,"receive_only")==0 && strcmp(phase,"window_receive")!=0) || !ctx || !event ||
        (event.type!=NSEventTypeLeftMouseDown && event.type!=NSEventTypeLeftMouseDragged && event.type!=NSEventTypeLeftMouseUp) ||
        gCjguiOwnedPointerCount>=40) return;
    CGEventRef cg=event.CGEvent;
    int64_t data=cg ? CGEventGetIntegerValueField(cg,kCGEventSourceUserData) : 0;
    if (data<0 || data>4096) return;
    NSPoint point=event.locationInWindow;
    CGPoint quartz=cg ? CGEventGetLocation(cg) : CGPointZero;
    CGFloat top=NSMaxY(NSScreen.screens.firstObject.frame);
    NSPoint independent=[ctx.window convertPointFromScreen:NSMakePoint(quartz.x,top-quartz.y)];
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    NSPoint view=overlay ? [overlay convertPoint:point fromView:nil] : NSZeroPoint;
    fprintf(stderr,"CJGUI_OWNED_POINTER pid=%d record=%u phase=%s event_ptr=%p type=%lu userdata=%lld cg_time=%llu window=%ld target_window=%ld x=%.3f y=%.3f quartz_x=%.3f quartz_y=%.3f independent_x=%.3f independent_y=%.3f view_x=%.3f view_y=%.3f deferred=%d capture=%d pressed=%llu dragging=%llu mono_ns=%llu event_ns=%llu\n",
        getpid(),++gCjguiOwnedPointerCount,phase,(__bridge void *)event,(unsigned long)event.type,(long long)data,
        (unsigned long long)(cg ? CGEventGetTimestamp(cg) : 0),(long)event.windowNumber,(long)ctx.window.windowNumber,
        point.x,point.y,quartz.x,quartz.y,independent.x,independent.y,view.x,view.y,deferred,
        overlay.pointerCaptureActive,(unsigned long long)overlay.pressedNodeId,(unsigned long long)overlay.draggingNodeId,
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
        (unsigned long long)CjguiFrameCadenceHostNanoseconds(event.timestamp));
}
