// Drawable slots, acquisition leases and accepted paint wake admission.

static uint64_t gCjguiDrawableRequestSequence = 1;
#ifdef CJGUI_INTERNAL_TESTING
static pthread_mutex_t gCjguiTestDrawableGateLock=PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gCjguiTestDrawableGateCondition=PTHREAD_COND_INITIALIZER;
static BOOL gCjguiTestDrawableGateClosed=NO;
static uint64_t gCjguiTestDrawableGateEntries=0;
static CAMetalLayer *gCjguiTestDrawableGateLayer;
static BOOL gCjguiTestDrawableGateOpenAtOwnerWait;
static uint64_t gCjguiTestDrawableGateOwnerWaitOpens;
void cjgui_internal_renderer_test_drawable_gate_open_on_owner_wait(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    gCjguiTestDrawableGateOpenAtOwnerWait=YES;gCjguiTestDrawableGateOwnerWaitOpens=0;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
}
uint64_t cjgui_internal_renderer_test_drawable_gate_owner_wait_opens(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    uint64_t value=gCjguiTestDrawableGateOwnerWaitOpens;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);return value;
}
static void CjguiTestCloseDrawableGateForLayer(CAMetalLayer *layer) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    gCjguiTestDrawableGateClosed=YES;gCjguiTestDrawableGateEntries=0;
    gCjguiTestDrawableGateLayer=layer;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
}
void cjgui_internal_renderer_test_drawable_gate_close(void) {
    CjguiTestCloseDrawableGateForLayer(nil);
}
uint64_t cjgui_internal_renderer_test_drawable_gate_entries(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    uint64_t result=gCjguiTestDrawableGateEntries;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);return result;
}
void cjgui_internal_renderer_test_drawable_gate_open(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    gCjguiTestDrawableGateClosed=NO;
    gCjguiTestDrawableGateLayer=nil;
    pthread_cond_broadcast(&gCjguiTestDrawableGateCondition);
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
}
static void CjguiTestOpenDrawableGateAtOwnerWait(void) {
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    BOOL open=gCjguiTestDrawableGateOpenAtOwnerWait && gCjguiTestDrawableGateClosed;
    gCjguiTestDrawableGateOpenAtOwnerWait=NO;
    if(open)gCjguiTestDrawableGateOwnerWaitOpens++;
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
    if(open)cjgui_internal_renderer_test_drawable_gate_open();
}
#endif
static id<CAMetalDrawable> CjguiNextDrawable(CAMetalLayer *layer) {
#ifdef CJGUI_INTERNAL_TESTING
    pthread_mutex_lock(&gCjguiTestDrawableGateLock);
    if (gCjguiTestDrawableGateClosed &&
        (!gCjguiTestDrawableGateLayer || gCjguiTestDrawableGateLayer==layer)) {
        if (gCjguiTestDrawableGateEntries<UINT64_MAX) gCjguiTestDrawableGateEntries++;
        pthread_cond_broadcast(&gCjguiTestDrawableGateCondition);
        while (gCjguiTestDrawableGateClosed &&
            (!gCjguiTestDrawableGateLayer || gCjguiTestDrawableGateLayer==layer))
            pthread_cond_wait(&gCjguiTestDrawableGateCondition,&gCjguiTestDrawableGateLock);
    }
    pthread_mutex_unlock(&gCjguiTestDrawableGateLock);
#endif
    return [layer nextDrawable];
}
static dispatch_queue_t CjguiDrawableAcquireQueue(CJGuiInternalMetalView *view) {
    // Called only by main-thread slot admission. Queue lifetime follows the
    // view, while an enqueued worker owns only its layer/slot and frozen ids.
    if (!view.drawableAcquireQueue)
        view.drawableAcquireQueue=dispatch_queue_create("cjgui.metal-drawable-acquire",DISPATCH_QUEUE_SERIAL);
    return view.drawableAcquireQueue;
}
static BOOL CjguiDrawableSlotIdentityMatches(CjguiDrawableAcquireSlot *slot,
    CJGuiInternalSession *ctx,uint64_t preparationId,uint64_t projectionVersion) {
    return slot && ctx && slot.sessionToken==ctx.rendererSessionToken &&
        slot.sessionGeneration==ctx.sessionGeneration && slot.view==ctx.view &&
        slot.layer==ctx.view.metalLayer && slot.device==ctx.view.device &&
        slot.preparationId==preparationId &&
        slot.projectionVersion==projectionVersion &&
        CGSizeEqualToSize(slot.drawableSize,ctx.view.metalLayer.drawableSize) &&
        slot.pixelFormat==ctx.view.metalLayer.pixelFormat;
}
static void CjguiClearDrawableSlot(CjguiDrawableAcquireSlot *slot) {
    if (!slot) return;
    slot.state=0;slot.requestSequence=0;slot.sessionToken=0;slot.sessionGeneration=0;
    slot.preparationId=0;slot.projectionVersion=0;slot.view=nil;slot.layer=nil;slot.device=nil;
    slot.drawable=nil;slot.drawableSize=CGSizeZero;slot.pixelFormat=MTLPixelFormatInvalid;
    slot.cancelled=NO;
}
static void CjguiCancelDrawableSlot(CJGuiInternalSession *ctx) {
    CjguiDrawableAcquireSlot *slot=ctx.view.drawableAcquireSlot;
    if (!slot) return;
    if (slot.state==1) slot.cancelled=YES;
    else if (slot.state==2) {
        CjguiFrameCadenceDrawableEvent(ctx,"acquire_drop",slot,0,YES);
        CjguiClearDrawableSlot(slot);
    }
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
static CjguiDrawableLease *CjguiRequestDrawableLease(CJGuiInternalSession *ctx,
    uint64_t preparationId,uint64_t projectionVersion) {
    if (!CjguiIsMainThread() || !ctx || ctx.destroyed || ctx.closeRequested ||
        !ctx.view || ctx.view.invalidated || !ctx.view.metalLayer) return nil;
    CJGuiInternalMetalView *view=ctx.view;
    [view updateDrawableSize];
    CjguiDrawableAcquireSlot *slot=view.drawableAcquireSlot;
    if (!slot) { slot=[CjguiDrawableAcquireSlot new];view.drawableAcquireSlot=slot; }
    if (slot.state==2) {
        if (!CjguiDrawableSlotIdentityMatches(slot,ctx,preparationId,projectionVersion)) {
            // A different consumer may own the one Ready drawable. It is not
            // stolen; the exact owner either consumes or retires it.
            if ((slot.preparationId==0 && (preparationId!=0 ||
                 (projectionVersion!=0 && slot.projectionVersion!=projectionVersion))) ||
                slot.sessionToken!=ctx.rendererSessionToken ||
                slot.sessionGeneration!=ctx.sessionGeneration || slot.view!=view ||
                slot.layer!=view.metalLayer || slot.device!=view.device ||
                !CGSizeEqualToSize(slot.drawableSize,view.metalLayer.drawableSize) ||
                slot.pixelFormat!=view.metalLayer.pixelFormat) {
                CjguiFrameCadenceDrawableEvent(ctx,"acquire_drop",slot,0,CjguiIsMainThread());
                CjguiClearDrawableSlot(slot);
            }
            if (slot.state!=0) return nil;
        }
        if (slot.state==2) {
        CjguiDrawableLease *lease=[CjguiDrawableLease new];
        lease.slot=slot;lease.drawable=slot.drawable;lease.requestSequence=slot.requestSequence;
        lease.sessionToken=slot.sessionToken;lease.sessionGeneration=slot.sessionGeneration;
        lease.preparationId=slot.preparationId;lease.projectionVersion=slot.projectionVersion;
        lease.drawableSize=slot.drawableSize;lease.pixelFormat=slot.pixelFormat;
        return lease;
        }
    }
    if (slot.state==1) {
        if ((slot.preparationId==0 && (preparationId!=0 ||
             (projectionVersion!=0 && slot.projectionVersion!=projectionVersion))) ||
            slot.sessionToken!=ctx.rendererSessionToken || slot.sessionGeneration!=ctx.sessionGeneration ||
            slot.view!=view || slot.layer!=view.metalLayer || slot.device!=view.device ||
            !CGSizeEqualToSize(slot.drawableSize,view.metalLayer.drawableSize) ||
            slot.pixelFormat!=view.metalLayer.pixelFormat) slot.cancelled=YES;
        return nil;
    }
    if (!gCjguiDrawableRequestSequence || gCjguiDrawableRequestSequence==UINT64_MAX) return nil;
    slot.state=1;slot.requestSequence=gCjguiDrawableRequestSequence++;
    slot.sessionToken=ctx.rendererSessionToken;slot.sessionGeneration=ctx.sessionGeneration;
    slot.preparationId=preparationId;slot.projectionVersion=projectionVersion;
    slot.view=view;slot.layer=view.metalLayer;slot.device=view.device;slot.drawableSize=view.metalLayer.drawableSize;
    slot.pixelFormat=view.metalLayer.pixelFormat;slot.cancelled=NO;
    CjguiFrameCadenceDrawableEvent(ctx,"acquire_request",slot,0,YES);
    uint64_t request=slot.requestSequence,session=slot.sessionToken,generation=slot.sessionGeneration;
    uint64_t prep=slot.preparationId,projection=slot.projectionVersion;
    CAMetalLayer *layer=slot.layer;CGSize size=slot.drawableSize;MTLPixelFormat format=slot.pixelFormat;
    __weak CJGuiInternalMetalView *weakView=view;
    const BOOL observeAcquisition=CjguiFrameCadenceEnabled();
    const CjguiFrameCadenceRecord acquisition=observeAcquisition
        ? CjguiFrameCadenceDrawableSnapshot(ctx,slot) : (CjguiFrameCadenceRecord){0};
    dispatch_async(CjguiDrawableAcquireQueue(view),^{
        @autoreleasepool {
            uint64_t workerThread=0; (void)pthread_threadid_np(NULL,&workerThread);
            CjguiFrameCadenceRecord workerRecord=acquisition;
            workerRecord.drawableThread=workerThread;workerRecord.drawableMain=CjguiIsMainThread()?1u:0u;
            if (observeAcquisition)
                CjguiFrameCadenceStore(workerRecord,"acquire_worker_begin",0,NO);
            id<CAMetalDrawable> drawable=CjguiNextDrawable(layer);
            if (observeAcquisition)
                CjguiFrameCadenceStore(workerRecord,"acquire_worker_end",0,NO);
            dispatch_async(dispatch_get_main_queue(),^{
                // These two events describe publication HERE on main. The
                // acquisition worker's thread is already in worker_begin/end.
                uint64_t publicationThread=0;
                if (observeAcquisition) (void)pthread_threadid_np(NULL,&publicationThread);
                const BOOL publicationMain=CjguiIsMainThread();
                CJGuiInternalMetalView *liveView=weakView;
                CJGuiInternalSession *live=CjguiLookupSession(session);
                BOOL same=slot.state==1 && slot.requestSequence==request &&
                    slot.sessionToken==session && slot.sessionGeneration==generation &&
                    slot.preparationId==prep && slot.projectionVersion==projection;
                BOOL exact=same && live && !live.destroyed && !live.closeRequested &&
                    live.sessionGeneration==generation && live.view==liveView && liveView &&
                    !liveView.invalidated && liveView.metalLayer==layer &&
                    liveView.device==slot.device && layer.device==slot.device &&
                    CGSizeEqualToSize(liveView.metalLayer.drawableSize,size) &&
                    liveView.metalLayer.pixelFormat==format && drawable && drawable.texture &&
                    drawable.texture.width==(NSUInteger)size.width &&
                    drawable.texture.height==(NSUInteger)size.height;
                if (!exact || slot.cancelled) {
                    if (same) {
                        if (live) CjguiFrameCadenceDrawableEvent(live,"acquire_drop",slot,publicationThread,publicationMain);
                        CjguiClearDrawableSlot(slot);
                    }
                    if (live && live.sessionGeneration==generation && !live.destroyed && !live.closeRequested) {
                        cjgui_internal_renderer_owner_notify_work();
                        if (same && !prep && projection)
                            CjguiScheduleAcceptedTextPaintWake(live);
                    }
                    return;
                }
                slot.drawable=drawable;slot.state=2;
                CjguiFrameCadenceDrawableEvent(live,"acquire_ready",slot,publicationThread,publicationMain);
                // Ordinary interaction paint shares the unbound A resource
                // slot and the existing deferred-paint flag in Cangjie.
                // Readiness must wake that owner as well as display-only A.
                cjgui_internal_renderer_owner_notify_work();
                CJGuiInternalComposableSceneOverlay *overlay=live.composableSceneOverlay;
                if (!prep && overlay.acceptedScenePresentScheduled) {
                    // This is already a deferred main-queue turn with a Ready
                    // drawable. Use it once before a display tick for an exact
                    // held drag, and keep the normal tick to coalesce other work.
                    if (!projection && CjguiMayPresentReadyDragPaint(live)) {
                        overlay.acceptedPaintBeforeTick=YES;
                        CjguiFrameCadenceDrawableEvent(live,"selection_ready_wake",slot,publicationThread,publicationMain);
                        [overlay presentAcceptedSceneIfNeeded];
                    } else if (projection || !CjguiServiceAcceptedTextPaint(live)) {
                        [overlay armAcceptedScenePresent];
                    }
                }
            });
        }
    });
    return nil;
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
        lease.sessionToken!=ctx.rendererSessionToken || lease.sessionGeneration!=ctx.sessionGeneration ||
        lease.preparationId!=preparationId || lease.projectionVersion!=projectionVersion ||
        !ctx.view || !CjguiDrawableSlotIdentityMatches(lease.slot,ctx,preparationId,projectionVersion) ||
        lease.slot.state!=2 || lease.slot.requestSequence!=lease.requestSequence ||
        lease.slot.drawable!=lease.drawable || !lease.drawable) return NO;
    *outDrawable=lease.drawable;
    ctx.view.lastDrawableAcquireRequest=lease.requestSequence;
    CjguiFrameCadenceDrawableEvent(ctx,"acquire_consume",lease.slot,0,YES);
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
    if (!p || !p.frameResourceProof) return;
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
        slot.cancelled=YES;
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
        } else if (slot.state==1) slot.cancelled=YES;
    }
    proof.drawableLease=nil;
    if (ctx.composableSceneOverlay.acceptedScenePresentScheduled)
        [ctx.composableSceneOverlay armAcceptedScenePresent];
}
static void CjguiFrameCadenceChoice(CJGuiInternalSession *ctx,int64_t anchor,int64_t focus,int64_t revision) {
    if(!CjguiFrameCadenceEnabled() || !ctx || ctx.rendererSessionToken<1 || ctx.rendererSessionToken>4) return;
    CjguiFrameCadenceRecord r=CjguiFrameCadenceSnapshot(ctx,ctx.view.frameIndex);
    r.anchor=anchor;r.focus=focus;r.revision=revision;r.choiceKnown=YES;
    gCjguiFrameCadenceChoices[r.session-1]=r;
    CjguiFrameCadenceStore(r,"choice",0,NO);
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
