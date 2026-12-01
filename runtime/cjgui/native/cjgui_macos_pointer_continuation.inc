// Gesture continuation across accepted layout and binding changes.

static CJGuiInternalComposableSceneNode *CjguiPointerContinuationFindNode(
    NSArray<CJGuiInternalComposableSceneNode *> *nodes, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind) {
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (node.node.nodeId == nodeId && node.node.resourceId == resourceId &&
            node.node.nodeKind == nodeKind) return node;
    }
    return nil;
}

static BOOL CjguiPointerContinuationSameIdentity(CJGuiInternalComposableSceneNode *left,
    CJGuiInternalComposableSceneNode *right) {
    if (!left || !right) return NO;
    return left.node.nodeId == right.node.nodeId && left.node.resourceId == right.node.resourceId &&
        left.node.nodeKind == right.node.nodeKind &&
        left.node.semanticIncarnation == right.node.semanticIncarnation &&
        [(left.semanticId ?: @"") isEqualToString:right.semanticId ?: @""] &&
        [(left.semanticBindingKey ?: @"") isEqualToString:right.semanticBindingKey ?: @""] &&
        [(left.value ?: @"") isEqualToString:right.value ?: @""];
}

static BOOL CjguiPointerContinuationFocusMatchesInstalledReceipt(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *focus) {
    if (!ctx || !focus || !ctx.installedRangeBasis || !ctx.installedRangeBasis.hasReceipt) return NO;
    NSString *installedBody = ctx.installedRangeBasis.sourceUtf8
        ? [[NSString alloc] initWithData:ctx.installedRangeBasis.sourceUtf8 encoding:NSUTF8StringEncoding] : nil;
    return installedBody &&
        focus.node.nodeId == ctx.selectionReceiptFocusNodeId &&
        focus.node.resourceId == ctx.selectionReceiptFocusResourceId &&
        focus.node.nodeKind == ctx.selectionReceiptFocusNodeKind &&
        focus.node.semanticIncarnation == ctx.selectionReceiptFocusSemanticIncarnation &&
        [(focus.semanticId ?: @"") isEqualToString:ctx.selectionReceiptFocusSemanticId ?: @""] &&
        [(focus.semanticBindingKey ?: @"") isEqualToString:ctx.selectionReceiptFocusSemanticBindingKey ?: @""] &&
        [(focus.value ?: @"") isEqualToString:installedBody];
}

- (BOOL)pointerContinuationReceiptMatches:(CjguiNativePointerCaptureContinuation *)state
                                  context:(CJGuiInternalSession *)ctx {
    if (!state || !ctx || !ctx.installedRangeBasis) return NO;
    CjguiInternalPointerCaptureContinuationOffer offer = state.offer;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    return basis.hasReceipt && basis.active && !basis.chainClosed &&
        basis.selectionTransferId == offer.selectionTransferId &&
        basis.candidate.rendererSessionGeneration == offer.sessionGeneration &&
        basis.candidate.windowInstanceToken == offer.windowInstanceToken &&
        basis.candidate.bindingEpoch == offer.selectionBindingEpoch &&
        basis.candidate.ownerVersion == offer.ownerVersion &&
        basis.candidate.installedSceneVersion == offer.selectionReceiptSceneVersion &&
        basis.proxyGeneration == offer.proxyGeneration && basis.selectionRevision == offer.nativeSelectionRevision &&
        ctx.selectionReceiptTransferId == offer.selectionTransferId &&
        ctx.selectionReceiptSceneVersion == offer.selectionReceiptSceneVersion &&
        ctx.selectionReceiptBindingEpoch == offer.selectionBindingEpoch &&
        ctx.selectionReceiptProxyGeneration == offer.proxyGeneration &&
        ctx.selectionReceiptNativeRevision == offer.nativeSelectionRevision &&
        ctx.selectionReceiptOwnerVersion == offer.ownerVersion &&
        ctx.selectionReceiptOwnerRevision == offer.ownerRevision &&
        ctx.selectionReceiptFocusNodeId == offer.focusNodeId &&
        ctx.selectionReceiptFocusResourceId == offer.focusResourceId &&
        ctx.selectionReceiptFocusNodeKind == offer.focusNodeKind &&
        ctx.selectionPaintOwnerVersion == offer.ownerVersion &&
        ctx.selectionPaintOwnerRevision == offer.ownerRevision &&
        ctx.sessionGeneration == offer.sessionGeneration &&
        ctx.coordinateLifetimeGeneration == offer.coordinateGeneration &&
        basis.proxy == ctx.composableSceneOverlay.inputProxy &&
        basis.proxyGeneration == ctx.installedRangeProxyGeneration &&
        basis.selectionRevision == ctx.composableSceneOverlay.installedRangeSelectionRevision &&
        ctx.composableSceneOverlay.inputProxy != nil &&
        CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) &&
        !ctx.composableSceneOverlay.inputProxy.hasMarkedText &&
        !ctx.composableSceneOverlay.compositionTerminalInFlight &&
        [ctx.composableSceneOverlay.inputProxy.string isEqualToString:
            [[NSString alloc] initWithData:basis.sourceUtf8 encoding:NSUTF8StringEncoding] ?: @""] &&
        ctx.composableSceneOverlay.inputProxy.selectedRange.location == basis.actualSelectionStart16 &&
        NSMaxRange(ctx.composableSceneOverlay.inputProxy.selectedRange) == basis.actualSelectionEnd16;
}

- (BOOL)pointerContinuationMatchesAcceptedScene:(CjguiNativePointerCaptureContinuation *)state
                                        context:(CJGuiInternalSession *)ctx {
    if (!state || !ctx || !state.acceptedSceneInstalled ||
        ctx.composableSceneVersion != state.offer.candidateSceneVersion ||
        ctx.sessionGeneration != state.offer.sessionGeneration ||
        ctx.coordinateLifetimeGeneration != state.offer.coordinateGeneration ||
        !self.pointerCaptureActive || self.pointerCaptureGestureEpoch != state.offer.gestureEpoch ||
        // The immutable logical origin is retained for the gesture history,
        // while each proof-backed continuation advances the current segment's
        // routing target. A later window rebase offers that current segment.
        self.pointerCaptureNodeId != state.offer.originNodeId ||
        self.pointerCaptureResourceId != state.offer.originResourceId ||
        self.pointerCaptureNodeKind != state.offer.originNodeKind ||
        (self.dragEdgeScrollPhase != 0 &&
         !(self.dragEdgeScrollPhase == 3 && self.dragEdgeScrollActive &&
           self.dragEdgeScrollSource == CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE &&
           self.dragEdgeSelectionTransfer == state.offer.selectionTransferId)) ||
        (state.boundaryStopped
            ? (!self.pointerCaptureBoundaryStopped ||
               self.pointerCaptureBoundaryGestureEpoch != state.offer.gestureEpoch ||
               self.pointerCaptureBoundaryViewportIdentity != state.offer.viewportIdentity ||
               self.pointerCaptureBoundaryViewportBinding != state.offer.viewportBindingEpoch ||
               self.pointerCaptureBoundaryViewportNode != state.offer.viewportNodeId ||
               self.pointerCaptureBoundaryViewportResource != state.offer.viewportResourceId ||
               self.pointerCaptureBoundaryAcceptedOffset != state.offer.acceptedOffset)
            : (!self.dragEdgeScrollActive ||
               self.dragEdgeScrollSource != CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE ||
               self.dragEdgeViewportIdentity != state.offer.viewportIdentity ||
               self.dragEdgeViewportBinding != state.offer.viewportBindingEpoch ||
               self.dragEdgeScrollOwnerNode != state.offer.viewportNodeId ||
               self.dragEdgeScrollOwnerResource != state.offer.viewportResourceId ||
               self.dragEdgeScrollRequestGeneration != state.offer.requestGeneration ||
               self.dragEdgeScrollExpectedOffset != state.offer.acceptedOffset)) ||
        ![self pointerContinuationReceiptMatches:state context:ctx]) return NO;

    CJGuiInternalComposableSceneNode *focus = CjguiPointerContinuationFindNode(self.nodes,
        state.offer.focusNodeId, state.offer.focusResourceId, state.offer.focusNodeKind);
    CJGuiInternalComposableSceneNode *viewport = CjguiPointerContinuationFindNode(self.nodes,
        state.offer.viewportNodeId, state.offer.viewportResourceId, state.offer.viewportNodeKind);
    if (!CjguiComposableNodeCanCapturePointer(focus) || !viewport ||
        (viewport.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA &&
         viewport.node.wheelScrollable == 0) ||
        !CjguiPointerContinuationFocusMatchesInstalledReceipt(ctx, focus) ||
        ![(focus.semanticId ?: @"") isEqualToString:state.focusSemanticId] ||
        ![(focus.semanticBindingKey ?: @"") isEqualToString:state.focusBindingKey] ||
        ![(focus.value ?: @"") isEqualToString:state.focusValue] ||
        focus.node.semanticIncarnation != state.offer.focusSemanticIncarnation ||
        ![(viewport.semanticId ?: @"") isEqualToString:state.viewportSemanticId] ||
        ![(viewport.semanticBindingKey ?: @"") isEqualToString:state.viewportBindingKey] ||
        ![(viewport.value ?: @"") isEqualToString:state.viewportValue]) return NO;
    return YES;
}

- (CjguiInternalRendererStatus)offerPointerCaptureContinuation:(
    const CjguiInternalPointerCaptureContinuationOffer *)offer {
    CJGuiInternalSession *ctx = self.session;
    BOOL activeAcknowledgedCycle = offer && self.dragEdgeScrollActive &&
        self.dragEdgeScrollPhase == 3 &&
        self.dragEdgeScrollSource == CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE &&
        self.dragEdgeScrollRequestGeneration == offer->requestGeneration &&
        self.dragEdgeScrollExpectedOffset == offer->acceptedOffset &&
        self.dragEdgeViewportIdentity == offer->viewportIdentity &&
        self.dragEdgeViewportBinding == offer->viewportBindingEpoch &&
        self.dragEdgeScrollOwnerNode == offer->viewportNodeId &&
        self.dragEdgeScrollOwnerResource == offer->viewportResourceId;
    BOOL boundaryAcknowledgement = offer && self.pointerCaptureBoundaryStopped &&
        self.pointerCaptureBoundaryGestureEpoch == offer->gestureEpoch &&
        self.pointerCaptureBoundaryViewportIdentity == offer->viewportIdentity &&
        self.pointerCaptureBoundaryViewportBinding == offer->viewportBindingEpoch &&
        self.pointerCaptureBoundaryViewportNode == offer->viewportNodeId &&
        self.pointerCaptureBoundaryViewportResource == offer->viewportResourceId &&
        self.pointerCaptureBoundaryAcceptedOffset == offer->acceptedOffset;
    if (!offer || !ctx || ctx.destroyed || ctx.closeRequested || self.pointerCaptureContinuation ||
        !offer->gestureEpoch || !offer->sessionGeneration || !offer->windowInstanceToken ||
        !offer->coordinateGeneration || !offer->candidateSceneVersion || !offer->selectionTransferId ||
        !offer->proxyGeneration || !offer->nativeSelectionRevision || offer->ownerVersion < 0 ||
        offer->ownerRevision < 0 || !offer->focusNodeId || !offer->viewportNodeId ||
        offer->focusNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        offer->viewportNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA ||
        offer->focusSemanticIncarnation < 0 || offer->candidateSceneVersion != ctx.stagedComposableSceneVersion ||
        offer->candidateSceneVersion <= ctx.composableSceneVersion ||
        offer->sessionGeneration != ctx.sessionGeneration ||
        offer->coordinateGeneration != ctx.coordinateLifetimeGeneration ||
        !self.pointerCaptureActive || self.pointerCaptureGestureEpoch != offer->gestureEpoch ||
        self.pointerCaptureNodeId != offer->originNodeId ||
        self.pointerCaptureResourceId != offer->originResourceId ||
        self.pointerCaptureNodeKind != offer->originNodeKind ||
        (!activeAcknowledgedCycle && !boundaryAcknowledgement)) {
        if (getenv("CJGUI_DRAG_EDGE_TRACE") && offer && ctx)
            fprintf(stderr, "CJGUI_POINTER_CAPTURE_CONTINUATION_REJECT status=%u reason=offer_state_validation "
                "gesture=%llu/%llu scene=%llu current=%llu staged=%llu receipt_scene=%llu "
                "phase=%u active=%d active_ack=%d boundary_ack=%d viewport=%llu/%llu binding=%llu/%llu "
                "request=%llu/%llu offset=%lld/%lld origin=%llu/%llu route=%llu/%llu\n",
                (unsigned)CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                (unsigned long long)offer->gestureEpoch, (unsigned long long)self.pointerCaptureGestureEpoch,
                (unsigned long long)offer->candidateSceneVersion,
                (unsigned long long)ctx.composableSceneVersion,
                (unsigned long long)ctx.stagedComposableSceneVersion,
                (unsigned long long)offer->selectionReceiptSceneVersion,
                self.dragEdgeScrollPhase, self.dragEdgeScrollActive, activeAcknowledgedCycle,
                boundaryAcknowledgement, (unsigned long long)self.dragEdgeViewportIdentity,
                (unsigned long long)offer->viewportIdentity,
                (unsigned long long)self.dragEdgeViewportBinding,
                (unsigned long long)offer->viewportBindingEpoch,
                (unsigned long long)self.dragEdgeScrollRequestGeneration,
                (unsigned long long)offer->requestGeneration,
                (long long)self.dragEdgeScrollExpectedOffset, (long long)offer->acceptedOffset,
                (unsigned long long)offer->originNodeId,
                (unsigned long long)self.pointerCaptureOriginNodeId,
                (unsigned long long)offer->originNodeId,
                (unsigned long long)self.pointerCaptureNodeId);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }

    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!basis || !basis.hasReceipt || !basis.active || basis.chainClosed ||
        basis.selectionTransferId != offer->selectionTransferId ||
        basis.candidate.rendererSessionGeneration != offer->sessionGeneration ||
        basis.candidate.windowInstanceToken != offer->windowInstanceToken ||
        basis.candidate.bindingEpoch != offer->selectionBindingEpoch ||
        basis.candidate.ownerVersion != offer->ownerVersion ||
        basis.candidate.installedSceneVersion != offer->selectionReceiptSceneVersion ||
        basis.proxyGeneration != offer->proxyGeneration || basis.selectionRevision != offer->nativeSelectionRevision ||
        ctx.selectionReceiptTransferId != offer->selectionTransferId ||
        ctx.selectionReceiptSceneVersion != offer->selectionReceiptSceneVersion ||
        ctx.selectionReceiptBindingEpoch != offer->selectionBindingEpoch ||
        ctx.selectionReceiptProxyGeneration != offer->proxyGeneration ||
        ctx.selectionReceiptNativeRevision != offer->nativeSelectionRevision ||
        ctx.selectionReceiptOwnerVersion != offer->ownerVersion ||
        ctx.selectionReceiptOwnerRevision != offer->ownerRevision ||
        ctx.selectionReceiptFocusNodeId != offer->focusNodeId ||
        ctx.selectionReceiptFocusResourceId != offer->focusResourceId ||
        ctx.selectionReceiptFocusNodeKind != offer->focusNodeKind ||
        ctx.selectionPaintOwnerVersion != offer->ownerVersion ||
        ctx.selectionPaintOwnerRevision != offer->ownerRevision ||
        basis.proxy != ctx.composableSceneOverlay.inputProxy ||
        basis.proxyGeneration != ctx.installedRangeProxyGeneration ||
        basis.selectionRevision != ctx.composableSceneOverlay.installedRangeSelectionRevision ||
        !CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) ||
        ctx.composableSceneOverlay.inputProxy.hasMarkedText ||
        ctx.composableSceneOverlay.compositionTerminalInFlight ||
        ![ctx.composableSceneOverlay.inputProxy.string isEqualToString:
            [[NSString alloc] initWithData:basis.sourceUtf8 encoding:NSUTF8StringEncoding] ?: @""] ||
        ctx.composableSceneOverlay.inputProxy.selectedRange.location != basis.actualSelectionStart16 ||
        NSMaxRange(ctx.composableSceneOverlay.inputProxy.selectedRange) != basis.actualSelectionEnd16) {
        if (getenv("CJGUI_DRAG_EDGE_TRACE"))
            fprintf(stderr, "CJGUI_POINTER_CAPTURE_CONTINUATION_REJECT status=%u reason=installed_receipt_validation "
                "basis=%d receipt=%d active=%d chain_closed=%d transfer=%llu/%llu/%llu "
                "session=%llu/%llu window=%llu/%llu binding=%llu/%llu/%llu "
                "owner=%lld/%lld/%lld revision=%lld/%lld scene=%llu/%llu/%llu "
                "proxy_generation=%llu/%llu/%llu native_revision=%llu/%llu/%llu "
                "proxy_same=%d first_responder=%d marked=%d terminal=%d proxy_body=%d proxy_range=%d "
                "paint_owner=%lld paint_revision=%lld focus=%llu/%llu\n",
                (unsigned)CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                basis != nil, basis.hasReceipt, basis.active, basis.chainClosed,
                (unsigned long long)offer->selectionTransferId, (unsigned long long)basis.selectionTransferId,
                (unsigned long long)ctx.selectionReceiptTransferId,
                (unsigned long long)offer->sessionGeneration, (unsigned long long)basis.candidate.rendererSessionGeneration,
                (unsigned long long)offer->windowInstanceToken, (unsigned long long)basis.candidate.windowInstanceToken,
                (unsigned long long)offer->selectionBindingEpoch, (unsigned long long)basis.candidate.bindingEpoch,
                (unsigned long long)ctx.selectionReceiptBindingEpoch,
                (long long)offer->ownerVersion, (long long)basis.candidate.ownerVersion,
                (long long)ctx.selectionReceiptOwnerVersion,
                (long long)offer->ownerRevision, (long long)ctx.selectionReceiptOwnerRevision,
                (unsigned long long)offer->selectionReceiptSceneVersion,
                (unsigned long long)basis.candidate.installedSceneVersion,
                (unsigned long long)ctx.selectionReceiptSceneVersion,
                (unsigned long long)offer->proxyGeneration, (unsigned long long)basis.proxyGeneration,
                (unsigned long long)ctx.selectionReceiptProxyGeneration,
                (unsigned long long)offer->nativeSelectionRevision, (unsigned long long)basis.selectionRevision,
                (unsigned long long)ctx.selectionReceiptNativeRevision,
                basis.proxy == ctx.composableSceneOverlay.inputProxy,
                CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay),
                ctx.composableSceneOverlay.inputProxy.hasMarkedText,
                ctx.composableSceneOverlay.compositionTerminalInFlight,
                [ctx.composableSceneOverlay.inputProxy.string isEqualToString:
                    [[NSString alloc] initWithData:basis.sourceUtf8 encoding:NSUTF8StringEncoding] ?: @""],
                ctx.composableSceneOverlay.inputProxy.selectedRange.location == basis.actualSelectionStart16 &&
                    NSMaxRange(ctx.composableSceneOverlay.inputProxy.selectedRange) == basis.actualSelectionEnd16,
                (long long)ctx.selectionPaintOwnerVersion, (long long)ctx.selectionPaintOwnerRevision,
                (unsigned long long)offer->focusNodeId, (unsigned long long)ctx.selectionReceiptFocusNodeId);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }

    CJGuiInternalComposableSceneNode *origin = CjguiPointerContinuationFindNode(self.nodes,
        offer->originNodeId, offer->originResourceId, offer->originNodeKind);
    CJGuiInternalComposableSceneNode *focus = CjguiPointerContinuationFindNode(self.nodes,
        offer->focusNodeId, offer->focusResourceId, offer->focusNodeKind);
    CJGuiInternalComposableSceneNode *stagedFocus = CjguiPointerContinuationFindNode(ctx.stagedComposableNodes,
        offer->focusNodeId, offer->focusResourceId, offer->focusNodeKind);
    CJGuiInternalComposableSceneNode *viewport = CjguiPointerContinuationFindNode(self.nodes,
        offer->viewportNodeId, offer->viewportResourceId, offer->viewportNodeKind);
    CJGuiInternalComposableSceneNode *stagedViewport = CjguiPointerContinuationFindNode(ctx.stagedComposableNodes,
        offer->viewportNodeId, offer->viewportResourceId, offer->viewportNodeKind);
    if (!origin || origin.node.projectionVersion != offer->originProjectionVersion ||
        !CjguiComposableNodeCanCapturePointer(focus) || !stagedFocus ||
        !CjguiPointerContinuationSameIdentity(focus, stagedFocus) ||
        focus.node.semanticIncarnation != offer->focusSemanticIncarnation ||
        !CjguiPointerContinuationFocusMatchesInstalledReceipt(ctx, focus) ||
        !viewport || !stagedViewport ||
        (viewport.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA &&
         viewport.node.wheelScrollable == 0) ||
        !CjguiPointerContinuationSameIdentity(viewport, stagedViewport)) {
        if (getenv("CJGUI_DRAG_EDGE_TRACE"))
            fprintf(stderr, "CJGUI_POINTER_CAPTURE_CONTINUATION_REJECT status=%u reason=focus_or_viewport_validation "
                "origin=%d origin_projection=%llu/%llu focus=%d staged_focus=%d interactive=%u readonly=%u "
                "focus_same=%d focus_incarnation=%lld/%lld installed_focus=%d "
                "focus_bytes=%llu installed_bytes=%llu viewport=%d staged_viewport=%d viewport_same=%d\n",
                (unsigned)CJGUI_INTERNAL_RENDERER_SCENE_STALE, origin != nil,
                (unsigned long long)offer->originProjectionVersion, (unsigned long long)origin.node.projectionVersion,
                focus != nil, stagedFocus != nil, focus.node.isInteractive, focus.node.isReadOnly,
                CjguiPointerContinuationSameIdentity(focus, stagedFocus),
                (long long)offer->focusSemanticIncarnation, (long long)focus.node.semanticIncarnation,
                CjguiPointerContinuationFocusMatchesInstalledReceipt(ctx, focus),
                (unsigned long long)[focus.value lengthOfBytesUsingEncoding:NSUTF8StringEncoding],
                (unsigned long long)basis.sourceUtf8.length,
                viewport != nil, stagedViewport != nil, CjguiPointerContinuationSameIdentity(viewport, stagedViewport));
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }

    NSData *focusValue = [(focus.value ?: @"") dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSData *focusKey = [(focus.semanticBindingKey ?: @"") dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSData *focusSemantic = [(focus.semanticId ?: @"") dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSData *viewportValue = [(viewport.value ?: @"") dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSData *viewportKey = [(viewport.semanticBindingKey ?: @"") dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSData *viewportSemantic = [(viewport.semanticId ?: @"") dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!focusValue || focusValue.length > 65536 || !focusKey || focusKey.length > 4096 ||
        !focusSemantic || focusSemantic.length > 4096 || !viewportValue || viewportValue.length > 4096 ||
        !viewportKey || viewportKey.length > 4096 || !viewportSemantic || viewportSemantic.length > 4096)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiNativePointerCaptureContinuation *state = [CjguiNativePointerCaptureContinuation new];
    state.offer = *offer;
    state.boundaryStopped = boundaryAcknowledgement;
    state.residenceDeadlineMicros=CjguiResidenceDeadlineForGesture(self,offer->gestureEpoch);
    state.focusSemanticId = [focus.semanticId copy] ?: @"";
    state.focusBindingKey = [focus.semanticBindingKey copy] ?: @"";
    state.focusValue = [focus.value copy] ?: @"";
    state.viewportSemanticId = [viewport.semanticId copy] ?: @"";
    state.viewportBindingKey = [viewport.semanticBindingKey copy] ?: @"";
    state.viewportValue = [viewport.value copy] ?: @"";
    state.paused = YES;
    self.pointerCaptureContinuation = state;
    // Invalidate only the timer callback; keep the accepted lease and phase
    // facts intact until the candidate scene is accepted or discarded.
    self.dragEdgeScrollGeneration += 1;
    self.dragEdgeScrollScheduled = NO;
    self.dragEdgeScrollDeadlineMicros = 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

- (CjguiInternalRendererStatus)completePointerCaptureContinuation:(uint64_t)gesture
    scene:(uint64_t)scene transfer:(uint64_t)transfer ownerVersion:(int64_t)ownerVersion
    ownerRevision:(int64_t)ownerRevision {
    CjguiNativePointerCaptureContinuation *state = self.pointerCaptureContinuation;
    CJGuiInternalSession *ctx = self.session;
    if (!state || !ctx || state.offer.gestureEpoch != gesture ||
        state.offer.candidateSceneVersion != scene || state.offer.selectionTransferId != transfer ||
        state.offer.ownerVersion != ownerVersion || state.offer.ownerRevision != ownerRevision ||
        ![self pointerContinuationMatchesAcceptedScene:state context:ctx]) {
        if (state && state.offer.gestureEpoch == gesture) {
            BOOL acceptedButInvalid = state.acceptedSceneInstalled &&
                state.offer.candidateSceneVersion == ctx.composableSceneVersion;
            self.pointerCaptureContinuation = nil;
            if (acceptedButInvalid && self.pointerCaptureActive) [self cancelPointerCapture];
            else if (self.dragEdgeScrollActive && self.pointerCaptureActive) {
                CJGuiInternalComposableSceneNode *current = [self capturedPointerNode];
                if (current) [self armDragEdgeScrollForNode:current
                    atPoint:NSMakePoint(self.pointerCaptureX, self.pointerCaptureY)
                    source:CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE];
            }
        }
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    CJGuiInternalComposableSceneNode *focus = CjguiPointerContinuationFindNode(self.nodes,
        state.offer.focusNodeId, state.offer.focusResourceId, state.offer.focusNodeKind);
    if (!focus) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    NSPoint point = NSMakePoint(self.pointerCaptureX, self.pointerCaptureY);
    self.pointerCaptureNodeId = focus.node.nodeId;
    self.pointerCaptureResourceId = focus.node.resourceId;
    self.pointerCaptureNodeKind = focus.node.nodeKind;
    self.pointerCaptureHasContinued = YES;
    self.dragEdgeScrollNodeId = focus.node.nodeId;
    self.dragEdgeScrollResourceId = focus.node.resourceId;
    self.dragEdgeScrollNodeKind = focus.node.nodeKind;
    self.pointerCaptureContinuation = nil;
    // Re-arm from the current accepted geometry. No queued or synthetic MOVE
    // is created here; the next residence tick resolves this point on B.
    [self armDragEdgeScrollForNode:focus atPoint:point source:CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE
        residenceDeadline:state.residenceDeadlineMicros];
    if(CjguiFrameCadenceEnabled()) {
        CjguiFrameCadenceRecord r=CjguiFrameCadenceSnapshot(ctx,ctx.view.frameIndex);
        uint64_t now=CjguiCaretBlinkClockMicros();
        r.dueMicros=state.residenceDeadlineMicros;r.clockMicros=now;
        r.auxiliary=self.dragEdgeScrollDeadlineMicros;
        CjguiFrameCadenceStore(r,"continue_ready",0,NO);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

- (CjguiInternalRendererStatus)discardPointerCaptureContinuation:(uint64_t)gesture scene:(uint64_t)scene {
    CjguiNativePointerCaptureContinuation *state = self.pointerCaptureContinuation;
    if (!state) return CJGUI_INTERNAL_RENDERER_OK;
    if (gesture && state.offer.gestureEpoch != gesture) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (scene && state.offer.candidateSceneVersion != scene) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    BOOL acceptedButUncontinued = state.acceptedSceneInstalled &&
        state.offer.candidateSceneVersion == self.session.composableSceneVersion;
    self.pointerCaptureContinuation = nil;
    if (acceptedButUncontinued && self.pointerCaptureActive) {
        [self cancelPointerCapture];
    } else if (self.dragEdgeScrollActive && self.pointerCaptureActive) {
        CJGuiInternalComposableSceneNode *current = [self capturedPointerNode];
        if (current) [self armDragEdgeScrollForNode:current
            atPoint:NSMakePoint(self.pointerCaptureX, self.pointerCaptureY)
            source:CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE];
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}
