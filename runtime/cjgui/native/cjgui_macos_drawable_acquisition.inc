// AppKit admission and paint wake for the drawable resource owner.

static void CjguiCancelPresentationReadback(CJGuiInternalSession *ctx, const char *stage);
static void CjguiTracePresentationAcquisition(CJGuiInternalSession *ctx, CjguiDrawableAcquireSlot *slot,
    id<CAMetalDrawable> drawable, const char *stage);

static BOOL CjguiDrawableSlotIdentityMatches(CjguiDrawableAcquireSlot *slot,
    CJGuiInternalSession *ctx,uint64_t preparationId,uint64_t projectionVersion) {
    return ctx && CjguiDrawableSlotMatchesView(slot, ctx.view, ctx.rendererSessionToken,
        ctx.sessionGeneration, preparationId, projectionVersion);
}
static void CjguiCancelDrawableSlot(CJGuiInternalSession *ctx) {
    if (ctx.destroyed || ctx.closeRequested)
        CjguiCancelPresentationReadback(ctx, ctx.destroyed ? "readback_retired" : "readback_closed");
    CjguiDrawableAcquireSlot *slot=ctx.view.drawableAcquireSlot;
    if (!slot) return;
    if (slot.state==1) CjguiCancelInFlightDrawable(slot);
    else if (slot.state==2) {
        CjguiFrameCadenceDrawableEvent(ctx,"acquire_drop",slot,0,YES);
        CjguiClearDrawableSlot(slot);
    }
}
// The exact frame that consumes a candidate/interaction lease records the
// drawable's own presentation terminal. Zero preserved here means "still
// awaiting presentation"; the Cangjie owner never fabricates a display time.
void CjguiRecordPresentedDrawableTerminal(uint64_t session, uint64_t generation,
    uint64_t drawableRequest, uint32_t terminal) {
    if (!session || !generation || !drawableRequest || !terminal) return;
    if (!CjguiIsMainThread()) {
        dispatch_async(dispatch_get_main_queue(), ^{
            CjguiRecordPresentedDrawableTerminal(session, generation, drawableRequest, terminal);
        });
        return;
    }
    CJGuiInternalSession *live=CjguiLookupSession(session);
    if (!live || live.destroyed || live.closeRequested || live.sessionGeneration!=generation) return;
    // A terminal for an older lease cannot release the newest first frame.
    // First terminal wins for the exact current request.
    if (live.firstFramePresentationRequest!=drawableRequest ||
        live.firstFramePresentationTerminal!=0) return;
    live.firstFramePresentationTerminal=terminal;
    cjgui_internal_renderer_owner_notify_work();
}
static BOOL CjguiStagedDrawableLeaseIsCurrent(CJGuiInternalSession *ctx,
    CjguiPreparedFrameResourceProof *proof);

static BOOL CjguiRetainedCandidateDrawableReadyOnMain(uint64_t session,
    uint64_t preparationId, uint64_t projectionVersion) {
    CJGuiInternalSession *live=CjguiLookupSession(session);
    if (!live || live.destroyed || live.closeRequested || !live.view || live.view.invalidated)
        return NO;
    CjguiDrawableAcquireSlot *slot=live.view.drawableAcquireSlot;
    CjguiPreparedFrameResourceProof *proof=live.stagedFrameResourceProof;
    return slot && slot.state==2 &&
        CjguiDrawableSlotIdentityMatches(slot,live,preparationId,projectionVersion) &&
        proof.preparationId==preparationId && proof.sceneVersion==projectionVersion &&
        CjguiStagedDrawableLeaseIsCurrent(live,proof);
}
uint32_t cjgui_internal_renderer_retained_candidate_drawable_ready(uint64_t session,
    uint64_t preparationId, uint64_t projectionVersion) {
    if (CjguiIsMainThread())
        return CjguiRetainedCandidateDrawableReadyOnMain(session,preparationId,projectionVersion)?1u:0u;
    if (!gCjguiMainThreadDispatchEnabled) return 0;
    __block uint32_t ready=0;
    dispatch_sync(dispatch_get_main_queue(), ^{
        ready=CjguiRetainedCandidateDrawableReadyOnMain(session,preparationId,projectionVersion)?1u:0u;
    });
    return ready;
}
uint32_t cjgui_internal_renderer_first_frame_presentation(uint64_t session,
    uint64_t *outDrawableRequest, uint32_t *outTerminal) {
    if (!outDrawableRequest || !outTerminal) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outDrawableRequest=0;*outTerminal=0;
    __block uint32_t status=CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    void (^read)(void)=^{
        CJGuiInternalSession *live=CjguiLookupSession(session);
        if (!live || live.destroyed) return;
        status=CJGUI_INTERNAL_RENDERER_OK;
        *outDrawableRequest=live.firstFramePresentationRequest;
        *outTerminal=live.firstFramePresentationTerminal;
    };
    if (CjguiIsMainThread()) read();
    else {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(),read);
    }
    return status;
}
// A local edit may be encoded before the owner ACK. Only that exact
// texture in a committed frame discharges the edit's paint obligation.
static uint64_t CjguiUnpaintedInstalledRangeEdit(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node) {
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    uint64_t edit=o.activeLocalEditGeneration;
    if (!edit || edit==o.paintedInstalledRangeEditGeneration || !node ||
        !ctx.installedRangeLocalTailSequence || o.activeTextTexturePreparationFailed ||
        o.activeLocalEditProxy!=o.inputProxy || o.activeLocalEditBindingEpoch!=ctx.ownedTextSessionBindingEpoch ||
        o.activeLocalEditNodeId!=node.node.nodeId || o.activeLocalEditResourceId!=node.node.resourceId ||
        node.node.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        !CjguiInstalledRangeBasisMatchesActual(ctx,o)) return 0;
    CjguiTextRasterSourceCredential *source=node.textTextureSourceCredential;
    return source && source.bodyGeneration==o.activeTextBodyGeneration &&
        source.attributedGeneration==o.activeTextAttributedGeneration &&
        [source.body isEqualToString:o.inputProxy.string] ? edit : 0;
}

static void CjguiScheduleAcceptedTextPaintWake(CJGuiInternalSession *ctx);
static BOOL CjguiServiceAcceptedTextPaint(CJGuiInternalSession *ctx);

static BOOL CjguiMayPresentReadyDragPaint(CJGuiInternalSession *ctx) {
    if (@available(macOS 14.0, *)) {
        CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
        CjguiCandidateCaretProjection *paint=ctx.acceptedCaretProjection;
        NSWindow *window=overlay.window;
        return overlay.acceptedPaintDisplayLink && !overlay.acceptedPaintDisplayLink.paused &&
            !overlay.acceptedPaintBeforeTick && window==ctx.window && window.isKeyWindow &&
            (window.occlusionState & NSWindowOcclusionStateVisible) &&
            !ctx.composablePreparation && !ctx.composableScenePublishInProgress &&
            ctx.pendingInteractions.count==0 && overlay.pointerCaptureActive &&
            paint.acceptedDragPaintGesture==overlay.pointerCaptureGestureEpoch &&
            paint.acceptedDragPaintScene==ctx.composableSceneVersion &&
            CjguiCaretSnapshotMatchesActual(ctx,paint.originSnapshot);
    }
    return NO;
}
static void CjguiRecordDrawableTransition(id context, const char *stage,
    CjguiDrawableAcquireSlot *slot, BOOL mainThread) {
    CJGuiInternalSession *ctx = (CJGuiInternalSession *)context;
    if (strcmp(stage, "acquire_request") == 0)
        CjguiCancelPresentationReadback(ctx, "readback_superseded");
    CjguiFrameCadenceDrawableEvent(ctx, stage, slot, 0, mainThread);
}

static CjguiFrameCadenceRecord CjguiCaptureDrawableTransition(id context, CjguiDrawableAcquireSlot *slot) {
    return CjguiFrameCadenceDrawableSnapshot((CJGuiInternalSession *)context, slot);
}

static void CjguiAdmitDrawableCompletion(CjguiDrawableAcquireSlot *slot, CJGuiInternalMetalView *liveView,
    CAMetalLayer *layer, id<CAMetalDrawable> drawable, CjguiDrawableAcquisitionRequest request,
    uint64_t publicationThread, BOOL publicationMain) {
    CJGuiInternalSession *live=CjguiLookupSession(request.session);
    BOOL same=CjguiDrawableRequestStillInFlight(slot, request);
    BOOL exact=same && live && !live.destroyed && !live.closeRequested &&
        live.sessionGeneration==request.generation && live.view==liveView &&
        CjguiDrawableMatchesAcquiredAsset(slot, liveView, layer, drawable, request);
    if (!exact || slot.cancelled) {
        if (same) {
            if (live) CjguiFrameCadenceDrawableEvent(live,"acquire_drop",slot,publicationThread,publicationMain);
            CjguiClearDrawableSlot(slot);
        }
        if (live && live.sessionGeneration==request.generation && !live.destroyed && !live.closeRequested) {
            cjgui_internal_renderer_owner_notify_work();
            if (same && !request.preparation && request.projection)
                CjguiScheduleAcceptedTextPaintWake(live);
        }
        return;
    }
    CjguiPublishReadyDrawable(slot, drawable);
    CjguiFrameCadenceDrawableEvent(live,"acquire_ready",slot,publicationThread,publicationMain);
    CjguiTracePresentationAcquisition(live, slot, drawable, "acquire_ready");
    // Ordinary interaction paint shares the unbound A resource
    // slot and the existing deferred-paint flag in Cangjie.
    // Readiness must wake that owner as well as display-only A.
    cjgui_internal_renderer_owner_notify_work();
    CJGuiInternalComposableSceneOverlay *overlay=live.composableSceneOverlay;
    if (!request.preparation && overlay.acceptedScenePresentScheduled) {
        // This is already a deferred main-queue turn with a Ready
        // drawable. Use it once before a display tick for an exact
        // held drag, and keep the normal tick to coalesce other work.
        if (!request.projection && CjguiMayPresentReadyDragPaint(live)) {
            overlay.acceptedPaintBeforeTick=YES;
            CjguiFrameCadenceDrawableEvent(live,"selection_ready_wake",slot,publicationThread,publicationMain);
            [overlay presentAcceptedSceneIfNeeded];
        } else if (request.projection || !CjguiServiceAcceptedTextPaint(live)) {
            [overlay armAcceptedScenePresent];
        }
    }
}

static CjguiDrawableLease *CjguiRequestDrawableLease(CJGuiInternalSession *ctx,
    uint64_t preparationId,uint64_t projectionVersion) {
    if (!CjguiIsMainThread() || !ctx || ctx.destroyed || ctx.closeRequested ||
        !ctx.view || ctx.view.invalidated || !ctx.view.metalLayer) return nil;
    CJGuiInternalMetalView *view=ctx.view;
    [view updateDrawableSize];
    static const CjguiDrawableAcquisitionCallbacks callbacks = {
        .record = CjguiRecordDrawableTransition,
        .snapshot = CjguiCaptureDrawableTransition,
        .complete = CjguiAdmitDrawableCompletion,
    };
    return CjguiRequestViewDrawable(view, ctx.rendererSessionToken, ctx.sessionGeneration,
        preparationId, projectionVersion, ctx, &callbacks);
}
static BOOL CjguiAcceptedTextPaintUsesRoot(CJGuiInternalMetalView *view,
                                          CJGuiInternalComposableSceneNode *textNode) {
    NSArray<CJGuiInternalComposableSceneNode *> *paintNodes = view.composableNodes;
    const NSUInteger count = paintNodes.count;
    for (NSUInteger index = 0; index < count;) {
        CJGuiInternalComposableSceneNode *node = paintNodes[index];
        CjguiInternalRendererComposableNode value = node.node;
        if (value.effectGroupPresent) {
            // The root composites one target and skips this entire range,
            // including the group root itself, even if it has no target.
            if (!value.effectGroupSubtreeCount || value.effectGroupSubtreeCount > count - index) return NO;
            index += value.effectGroupSubtreeCount;
            continue;
        }
        if (node == textNode) return YES;
        index++;
    }
    return NO;
}

static BOOL CjguiAcceptedTextPaintIsPending(CJGuiInternalSession *ctx) {
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    uint64_t edit=o.activeLocalEditSettledGeneration;
    if (!edit || edit!=o.activeLocalEditGeneration || edit==o.paintedInstalledRangeEditGeneration ||
        ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ||
        o.applyingProjection || o.detachedSourcePreparation || o.sourceSelectionInstallActive ||
        o.sourceInputParked || o.pointerCaptureActive || ctx.closeRequested || ctx.destroyed) return NO;
    CJGuiInternalComposableSceneNode *node=[o activeFocusableNode];
    if (!node) return NO;
    CjguiInternalRendererComposableNode value = node.node;
    if (value.width <= 0 || value.height <= 0 || value.clipWidth <= 0 || value.clipHeight <= 0 ||
        ((!node.textTexture || NSIsEmptyRect(node.textTextureRect)) && !node.textTileTextures.count)) return NO;
    // Only direct root encoding can settle this edit on commit. Use the
    // current paint list and visible body again whenever we attempt a wake.
    CJGuiInternalMetalView *view = ctx.view;
    NSSize size = view.bounds.size;
    NSRect viewport = NSMakeRect(0, 0, size.width, size.height);
    NSRect visualBody = CjguiComposableClippedBodyRect(
        node, CjguiComposableVisualClipBounds(node), CjguiComposableMetalRotation(node));
    return NSIntersectsRect(visualBody, viewport) && CjguiAcceptedTextPaintUsesRoot(view, node) &&
        CjguiUnpaintedInstalledRangeEdit(ctx, node) == edit;
}

static BOOL CjguiServiceAcceptedTextPaint(CJGuiInternalSession *ctx) {
    if (@available(macOS 14.0, *)) {
        CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
        NSWindow *window=o.window;
        if (!o.acceptedScenePresentScheduled || o.acceptedPaintBeforeTick ||
            !o.acceptedPaintDisplayLink || o.acceptedPaintDisplayLink.paused ||
            window!=ctx.window || !window.isKeyWindow ||
            !(window.occlusionState & NSWindowOcclusionStateVisible) ||
            ctx.composableScenePublishInProgress || ctx.stagedFrameResourceProof.requiresDrawableLease ||
            !CjguiAcceptedTextPaintIsPending(ctx) ||
            CjguiPresentInputDispositionOnMain(ctx,nil)!=CjguiPresentNoActualInput) return NO;

        CjguiDrawableAcquireSlot *slot=ctx.view.drawableAcquireSlot;
        if (!slot.state) {
            // A new accepted-scene request competes under the existing slot
            // rules. An interaction preflight or prepared candidate keeps its
            // exact request and can still take priority while acquiring.
            (void)CjguiRequestDrawableLease(ctx,0,0);
        } else if (slot.state==2 && CjguiDrawableSlotIdentityMatches(slot,ctx,0,0)) {
            o.acceptedPaintBeforeTick=YES;
            CjguiFrameCadenceDrawableEvent(ctx,"text_ready_wake",slot,0,YES);
            [o presentAcceptedSceneIfNeeded];
            return YES;
        }
    }
    return NO;
}

static void CjguiScheduleAcceptedTextPaintWake(CJGuiInternalSession *ctx) {
    if (@available(macOS 14.0, *)) {
        CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
        if (!CjguiAcceptedTextPaintIsPending(ctx)) return;
        [o scheduleAcceptedScenePresent];
        if (o.acceptedTextPaintWakeScheduled || o.acceptedPaintBeforeTick) return;
        o.acceptedTextPaintWakeScheduled=YES;
        uint64_t token=ctx.rendererSessionToken, generation=ctx.sessionGeneration;
        __weak CJGuiInternalComposableSceneOverlay *weakOverlay=o;
        dispatch_async(dispatch_get_main_queue(), ^{
            CJGuiInternalComposableSceneOverlay *overlay=weakOverlay;
            overlay.acceptedTextPaintWakeScheduled=NO;
            CJGuiInternalSession *live=CjguiLookupSession(token);
            if (overlay && live && live.sessionGeneration==generation &&
                live.composableSceneOverlay==overlay)
                (void)CjguiServiceAcceptedTextPaint(live);
        });
    }
}

static BOOL CjguiConsumeDrawableLease(CJGuiInternalSession *ctx,CjguiDrawableLease *lease,
    uint64_t preparationId,uint64_t projectionVersion,id<CAMetalDrawable> *outDrawable) {
    if (outDrawable) *outDrawable=nil;
    if (!CjguiIsMainThread() || !ctx || !lease || !outDrawable ||
        !CjguiDrawableLeaseMatchesView(lease, ctx.view, ctx.rendererSessionToken, ctx.sessionGeneration,
            preparationId, projectionVersion)) return NO;
    *outDrawable=lease.drawable;
    ctx.view.lastDrawableAcquireRequest=lease.requestSequence;
    CjguiFrameCadenceDrawableEvent(ctx,"acquire_consume",lease.slot,0,YES);
    CjguiTracePresentationAcquisition(ctx, lease.slot, *outDrawable, "acquire_consume");
    CjguiClearDrawableSlot(lease.slot);
    if (ctx.composablePreparation) cjgui_internal_renderer_owner_notify_work();
    if (ctx.stagedFrameResourceProof.requiresDrawableLease)
        cjgui_internal_renderer_owner_notify_work();
    return YES;
}
static BOOL CjguiStagedDrawableLeaseIsCurrent(CJGuiInternalSession *ctx,
    CjguiPreparedFrameResourceProof *proof) {
    CjguiDrawableLease *lease=(CjguiDrawableLease *)proof.drawableLease;
    return proof && proof.requiresDrawableLease && lease && lease.drawable &&
        lease.sessionToken==proof.sessionToken && lease.sessionGeneration==proof.sessionGeneration &&
        lease.preparationId==proof.preparationId && lease.projectionVersion==proof.sceneVersion &&
        lease.slot.state==2 && lease.slot.requestSequence==lease.requestSequence &&
        CjguiDrawableSlotIdentityMatches(lease.slot,ctx,proof.preparationId,proof.sceneVersion);
}
static void CjguiRetirePreparationDrawableLease(CJGuiInternalSession *ctx,CjguiComposablePreparation *p) {
    if (!p) return;
    CjguiDrawableLease *lease=(CjguiDrawableLease *)p.frameResourceProof.drawableLease;
    p.frameResourceProof.drawableLease=nil;
    CjguiDrawableAcquireSlot *slot=lease ? lease.slot : ctx.view.drawableAcquireSlot;
    if (!slot) return;
    if (slot.state==2 && slot.preparationId==p.preparationId &&
        (!lease || (slot.requestSequence==lease.requestSequence && slot.drawable==lease.drawable))) {
        if (ctx) CjguiFrameCadenceDrawableEvent(ctx,"acquire_drop",slot,0,YES);
        CjguiClearDrawableSlot(slot);
        if (ctx.composableSceneOverlay.acceptedScenePresentScheduled)
            [ctx.composableSceneOverlay armAcceptedScenePresent];
    } else if (slot.state==1 && slot.preparationId==p.preparationId &&
        (!lease || slot.requestSequence==lease.requestSequence)) {
        CjguiCancelInFlightDrawable(slot);
    }
}
static void CjguiRetireStagedDrawableLease(CJGuiInternalSession *ctx) {
    CjguiPreparedFrameResourceProof *proof=ctx.stagedFrameResourceProof;
    CjguiDrawableLease *lease=(CjguiDrawableLease *)proof.drawableLease;
    CjguiDrawableAcquireSlot *slot=lease ? lease.slot : ctx.view.drawableAcquireSlot;
    if (slot && slot.sessionToken==ctx.rendererSessionToken &&
        slot.sessionGeneration==ctx.sessionGeneration && proof &&
        slot.preparationId==proof.preparationId && slot.projectionVersion==proof.sceneVersion) {
        if (slot.state==2) {
            CjguiFrameCadenceDrawableEvent(ctx,"acquire_drop",slot,0,YES);
            CjguiClearDrawableSlot(slot);
        } else if (slot.state==1) CjguiCancelInFlightDrawable(slot);
    }
    proof.drawableLease=nil;
    if (ctx.composableSceneOverlay.acceptedScenePresentScheduled)
        [ctx.composableSceneOverlay armAcceptedScenePresent];
}
static void CjguiFrameCadenceChoice(CJGuiInternalSession *ctx,int64_t anchor,int64_t focus,int64_t revision) {
    if(!CjguiFrameCadenceEnabled() || !ctx || ctx.rendererSessionToken<1 || ctx.rendererSessionToken>4) return;
    CjguiFrameCadenceRecord r=CjguiFrameCadenceSnapshot(ctx,ctx.view.frameIndex);
    r.anchor=anchor;r.focus=focus;r.revision=revision;r.choiceKnown=YES;
    CjguiFrameCadenceRememberChoice(r);
}

// A pause keeps the one timer's promise, never its accumulated displacement.
// Both existing continuation transports freeze this same gesture/source fact.
static uint64_t CjguiResidenceDeadlineForGesture(CJGuiInternalComposableSceneOverlay *o,uint64_t gesture) {
    if(!gesture || !o.pointerCaptureActive || o.pointerCaptureGestureEpoch!=gesture ||
        o.dragEdgeScrollSource!=CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE) return 0;
    CjguiNativePointerCaptureContinuation *c=o.pointerCaptureContinuation;
    if(c && c.offer.gestureEpoch==gesture && c.residenceDeadlineMicros) return c.residenceDeadlineMicros;
    if(o.pointerCaptureBoundaryStopped && o.pointerCaptureBoundaryGestureEpoch==gesture)
        return o.pointerCaptureBoundaryResidenceDeadlineMicros;
    return o.dragEdgeScrollDeadlineMicros;
}
