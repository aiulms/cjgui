// Accepted Metal frame encoding, submission and completion.

// ---- ABI: presentClear ----

static id<MTLTexture> CjguiComposableMultisampleTarget(CJGuiInternalMetalView *view, id<MTLTexture> drawableTexture) {
    if (!view || !drawableTexture || drawableTexture.width == 0 || drawableTexture.height == 0) return nil;
    id<MTLTexture> existing = view.composableMultisampleTexture;
    if (existing && existing.width == drawableTexture.width && existing.height == drawableTexture.height &&
        existing.pixelFormat == drawableTexture.pixelFormat && existing.sampleCount == 4) {
        return existing;
    }
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:drawableTexture.pixelFormat
                                                                                             width:drawableTexture.width
                                                                                            height:drawableTexture.height
                                                                                         mipmapped:NO];
    descriptor.textureType = MTLTextureType2DMultisample;
    descriptor.sampleCount = 4;
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.usage = MTLTextureUsageRenderTarget;
    id<MTLTexture> replacement = [view.device newTextureWithDescriptor:descriptor];
    if (!replacement) return nil;
    view.composableMultisampleTexture = replacement;
    return replacement;
}

// MSAA is a vector-edge quality choice, not a blanket cost for text/forms.
// The committed native node array is the same accepted snapshot consumed by
// painter order and hit testing, so this scan cannot observe a partial scene.
static BOOL CjguiComposableSceneNeedsMultisampling(NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (node.hasVectorGeometry) return YES;
    }
    return NO;
}

// Ordinary macOS presents settle synchronously. A testing-only hold defers
// one real staged commit until explicit resolution, exercising the shared
// pending protocol. Receipt reads and ACKs obey the same AppKit owner thread
// as the session table and staged resource graph.
CjguiInternalRendererStatus
cjgui_internal_renderer_query_present(uint64_t session, uint64_t ticketId,
                                      CjguiInternalRendererPresentReceipt *outReceipt) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block uint64_t traceGeneration = UINT64_MAX;
        uint64_t turn = CjguiOwnerTraceCurrentTurn();
        uint64_t dispatch = cjgui_internal_renderer_owner_trace_dispatch_begin(session, turn,
            ticketId, UINT64_MAX, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        dispatch_sync(dispatch_get_main_queue(), ^{
            CJGuiInternalSession *traceSession = CjguiLookupSession(session);
            traceGeneration = traceSession ? traceSession.sessionGeneration : UINT64_MAX;
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,
                session, turn, ticketId, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
            status = cjgui_internal_renderer_query_present(session, ticketId, outReceipt);
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,
                session, turn, ticketId, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        });
        cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
            session, turn, ticketId, dispatch, traceGeneration,
            CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        return status;
    }
    if (outReceipt) memset(outReceipt, 0, sizeof(CjguiInternalRendererPresentReceipt));
    if (ticketId == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.testPendingComposableTicket == ticketId) {
        ctx.testComposableTicketQueryCount += 1;
        if (outReceipt) *outReceipt = ctx.testPendingComposableReceipt;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
#endif
    if (outReceipt) {
        outReceipt->ticketId = ticketId;
        outReceipt->decision = CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_NONE;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_acknowledge_present(uint64_t session, uint64_t ticketId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block uint64_t traceGeneration = UINT64_MAX;
        uint64_t turn = CjguiOwnerTraceCurrentTurn();
        uint64_t dispatch = cjgui_internal_renderer_owner_trace_dispatch_begin(session, turn,
            ticketId, UINT64_MAX, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        dispatch_sync(dispatch_get_main_queue(), ^{
            CJGuiInternalSession *traceSession = CjguiLookupSession(session);
            traceGeneration = traceSession ? traceSession.sessionGeneration : UINT64_MAX;
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,
                session, turn, ticketId, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
            status = cjgui_internal_renderer_acknowledge_present(session, ticketId);
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,
                session, turn, ticketId, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        });
        cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
            session, turn, ticketId, dispatch, traceGeneration,
            CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT, 0);
        return status;
    }
    if (ticketId == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.testPendingComposableTicket == ticketId && ctx.testPendingComposableReceipt.settled) {
        ctx.testPendingComposableTicket = 0;
        CjguiInternalRendererPresentReceipt empty = {0};
        ctx.testPendingComposableReceipt = empty;
        ctx.testComposableTicketAckCount += 1;
    }
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_present_ticket_stats(uint64_t session,
                                             CjguiInternalRendererPresentTicketStats *out) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_present_ticket_stats(session, out);
        });
        return status;
    }
    if (!out) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(out, 0, sizeof(*out));
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    // macOS 同步提交没有票据，计数恒为 0，但 available=1：这些 0 是真实读数，
    // 不是“平台未实现”。
    out->available = 1;
#ifdef CJGUI_INTERNAL_TESTING
    out->nextTicketId = (int64_t)(ctx.testNextComposableTicket + 1);
    out->unackedTicketId = (int64_t)ctx.testPendingComposableTicket;
    out->queryCount = (int64_t)ctx.testComposableTicketQueryCount;
    out->ackCount = (int64_t)ctx.testComposableTicketAckCount;
    out->acceptedCount = (int64_t)ctx.testComposableTicketAcceptedCount;
    out->rejectedCount = (int64_t)ctx.testComposableTicketRejectedCount;
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_hold_next_composable_present(uint64_t session) {
#ifdef CJGUI_INTERNAL_TESTING
    __block CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) {
            result = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        } else if (ctx.testPendingComposableTicket != 0) {
            result = CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        } else {
            ctx.testHoldNextComposablePresent = 1;
            result = CJGUI_INTERNAL_RENDERER_OK;
        }
    });
    return result;
#else
    (void)session;
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
#endif
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_resolve_pending_composable_present(uint64_t session) {
#ifdef CJGUI_INTERNAL_TESTING
    __block CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) {
            result = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        if (ctx.testPendingComposableTicket == 0) return;
        CjguiInternalRendererPresentReceipt receipt = ctx.testPendingComposableReceipt;
        if (receipt.settled) { result = receipt.terminalStatus; return; }
        CjguiInternalRendererFrameObservation observed = {0};
        ctx.testResolvingComposableTicket = YES;
        CjguiInternalRendererStatus status = cjgui_internal_renderer_present_composable_scene(session, &observed);
        ctx.testResolvingComposableTicket = NO;
        receipt.terminalStatus = status;
        receipt.decision = status == CJGUI_INTERNAL_RENDERER_OK ||
            status == CJGUI_INTERNAL_RENDERER_READBACK_FAILED
                ? CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_ACCEPTED
                : CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_REJECTED;
        receipt.resyncRequired = receipt.decision == CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_REJECTED ? 1 : 0;
        receipt.observation = observed;
        receipt.settled = 1;
        ctx.testPendingComposableReceipt = receipt;
        if (receipt.decision == CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_ACCEPTED)
            ctx.testComposableTicketAcceptedCount += 1;
        else ctx.testComposableTicketRejectedCount += 1;
        result = status;
    });
    return result;
#else
    (void)session;
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
#endif
}

// Minimal call boundaries inside the already observed frame-present span.
// These use the existing fixed-capacity recorder and the actual OS thread;
// they neither move work out of the owner turn nor classify a wait by CPU.
static uint64_t CjguiFrameCallBegin(CJGuiInternalSession *ctx, uint32_t phase) {
    return CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_BEGIN, ctx.rendererSessionToken,
        CjguiOwnerTraceCurrentTurn(),
        ctx.composableSceneVersion, 0, ctx.sessionGeneration, phase, 0);
}
static void CjguiFrameCallEnd(CJGuiInternalSession *ctx, uint32_t phase, uint64_t span) {
    CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, ctx.rendererSessionToken,
        CjguiOwnerTraceCurrentTurn(),
        ctx.composableSceneVersion, 0, ctx.sessionGeneration, phase, span);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_present_clear(uint64_t session,
                                      const CjguiInternalRendererClearColor *color,
                                      CjguiInternalRendererFrameObservation *outObservation) {
    if (outObservation) {
        memset(outObservation, 0, sizeof(CjguiInternalRendererFrameObservation));
    }
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_present_clear(session, color, outObservation);
        });
        return status;
    }

    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }

    if (ctx.selectionPaintTransferId &&
        ctx.selectionPaintPublishingScene != ctx.composableSceneVersion) {
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    CJGuiInternalMetalView *view = ctx.view;
    if (!view || view.invalidated || !view.metalLayer || !view.commandQueue) {
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }

    double red = color ? color->red : 0.0;
    double green = color ? color->green : 0.0;
    double blue = color ? color->blue : 0.0;
    double alpha = color ? color->alpha : 1.0;
    if (ctx.windowBackgroundActualMode == 1) {
        red = 0.0; green = 0.0; blue = 0.0; alpha = 0.0;
    } else if (ctx.windowBackgroundRequestedMode == 1 || ctx.hasStagedWindowBackground) {
        uint32_t scheme = ctx.hasStagedWindowBackground &&
            ctx.stagedWindowBackgroundVersion == ctx.stagedComposableSceneVersion
                ? ctx.stagedWindowBackgroundColorScheme : ctx.windowBackgroundColorScheme;
        if (scheme == 1) { red = 0.94; green = 0.95; blue = 0.97; }
        else { red = 0.08; green = 0.16; blue = 0.20; }
        alpha = 1.0;
    }
    MTLClearColor clearColor = MTLClearColorMake(red, green, blue, alpha);

    @autoreleasepool {
        view.encodedImageTextures = [NSMutableArray array];
        @try {
#ifdef CJGUI_INTERNAL_TESTING
        const uint64_t testStageBeginMicros = CjguiMonotonicMicros();
        view.testComposableNextDrawableMicros = 0;
        view.testComposableCommandBufferMicros = 0;
        view.testComposablePresentMicros = 0;
        view.testComposableCommitMicros = 0;
        view.testComposableReadbackWaitMicros = 0;
        view.testComposableReadbackWaited = 0;
#endif
        uint64_t sizeSpan = CjguiFrameCallBegin(ctx, 370);
        [view updateDrawableSize];
        CjguiFrameCallEnd(ctx, 370, sizeSpan);

#ifdef CJGUI_INTERNAL_TESTING
        uint64_t nextDrawableStarted = CjguiMonotonicMicros();
#endif
        BOOL leasedCandidate=ctx.composableScenePublishInProgress &&
            view.preparedFrameResourceProof.requiresDrawableLease;
        BOOL readyInteractionLease=!leasedCandidate && ctx.composableScenePublishInProgress &&
            CjguiDrawableSlotIdentityMatches(view.drawableAcquireSlot,ctx,0,ctx.composableSceneVersion) &&
            view.drawableAcquireSlot.state==2;
        BOOL leasedAcquisition=leasedCandidate ||
            ctx.composableSceneOverlay.acceptedPaintAcquisitionMode || readyInteractionLease;
        if (!leasedAcquisition) view.lastDrawableAcquireRequest=0;
        if (!leasedAcquisition) CjguiFrameCadenceEvent(ctx,"acquire_begin",view.frameIndex+1,0);
        uint64_t drawableSpan = CjguiFrameCallBegin(ctx, 371);
        id<CAMetalDrawable> drawable=nil;
        if (leasedCandidate) {
            CjguiPreparedFrameResourceProof *proof=view.preparedFrameResourceProof;
            CjguiDrawableLease *lease=(CjguiDrawableLease *)proof.drawableLease;
            if (!proof || !lease || proof.sessionToken!=ctx.rendererSessionToken ||
                proof.sessionGeneration!=ctx.sessionGeneration ||
                proof.sceneVersion!=ctx.composableSceneVersion ||
                !CjguiConsumeDrawableLease(ctx,lease,proof.preparationId,proof.sceneVersion,&drawable)) {
                CjguiFrameCallEnd(ctx,371,drawableSpan);
                return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
            }
            proof.drawableLease=nil;
            view.preparedFrameResourceProof=nil;
        } else if (ctx.composableSceneOverlay.acceptedPaintAcquisitionMode || readyInteractionLease) {
            uint64_t resourceProjection=readyInteractionLease ? ctx.composableSceneVersion : 0;
            CjguiDrawableLease *lease=CjguiRequestDrawableLease(ctx,0,resourceProjection);
            if (!lease || !CjguiConsumeDrawableLease(ctx,lease,0,resourceProjection,&drawable)) {
                CjguiFrameCallEnd(ctx,371,drawableSpan);
                return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
            }
        } else {
            // Existing direct/zero-deadline native callers and interaction-only
            // presentations keep their synchronous contract. The normal Cj
            // prepared-candidate seam explicitly requires the lease above.
            drawable=CjguiNextDrawable(view.metalLayer);
        }
        CjguiFrameCallEnd(ctx, 371, drawableSpan);
        if (!leasedAcquisition) CjguiFrameCadenceEvent(ctx,"acquire_end",view.frameIndex+1,drawable ? 1 : 0);
#ifdef CJGUI_INTERNAL_TESTING
        view.testComposableNextDrawableMicros = CjguiMonotonicMicros() - nextDrawableStarted;
#endif
        if (!drawable) {
            return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
        }
        CGSize drawableSize = drawable.texture ? CGSizeMake(drawable.texture.width, drawable.texture.height) : CGSizeZero;

#ifdef CJGUI_INTERNAL_TESTING
        uint64_t commandBufferStarted = CjguiMonotonicMicros();
#endif
        uint64_t bufferSpan = CjguiFrameCallBegin(ctx, 372);
        id<MTLCommandBuffer> commandBuffer = [view.commandQueue commandBuffer];
        CjguiFrameCallEnd(ctx, 372, bufferSpan);
#ifdef CJGUI_INTERNAL_TESTING
        view.testComposableCommandBufferMicros = CjguiMonotonicMicros() - commandBufferStarted;
#endif
        if (!commandBuffer) {
            return CJGUI_INTERNAL_RENDERER_METAL_COMMAND_BUFFER_UNAVAILABLE;
        }

        uint64_t encodeSpan = CjguiFrameCallBegin(ctx, 373);
        BOOL needsMultisampling = CjguiComposableSceneNeedsMultisampling(view.composableNodes);
        view.composableUsesMultisampling = needsMultisampling;
        BOOL hasEffectGroups = CjguiComposableSceneHasEffectGroups(view.composableNodes);
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *redrawnEffectTargets = [NSMutableArray array];
        if (hasEffectGroups) {
            CjguiInternalRendererStatus effectStatus = CjguiEncodeEffectGroupContents(
                view, commandBuffer, drawableSize, redrawnEffectTargets);
            if (effectStatus != CJGUI_INTERNAL_RENDERER_OK) return effectStatus;
        }
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *backdropScratch = [NSMutableArray array];
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *redrawnBackdrops = [NSMutableArray array];
        CjguiInternalBackdropOutcome backdropOutcome = {0};
        BOOL backdropEncoded = CjguiEncodeBackdrop(view, commandBuffer, drawableSize, clearColor,
                                                    backdropScratch, redrawnBackdrops, &backdropOutcome);
#ifdef CJGUI_INTERNAL_TESTING
        if (backdropEncoded && redrawnBackdrops.count > 0 && ctx.forcedComposableBackdropEncodeFailures > 0) {
            ctx.forcedComposableBackdropEncodeFailures--;
            backdropEncoded = NO;
        }
#endif
        if (!backdropEncoded) {
            backdropOutcome.mode = CJGUI_INTERNAL_BACKDROP_UNBLURRED;
            backdropOutcome.reason = CJGUI_INTERNAL_BACKDROP_REASON_ENCODE_FAILED;
            // A partial replay/compute submission cannot be followed by the
            // main pass. Abandon it, including any foreground target writes,
            // and encode a fresh accepted frame with the declared unblurred
            // fallback. No abandoned target becomes a cache hit.
            for (CJGuiInternalComposableSceneNode *node in view.composableNodes)
                if (node.node.effectBackdropBlurRadiusPoints > 0) node.backdropTarget = nil;
            [backdropScratch removeAllObjects];
            [redrawnBackdrops removeAllObjects];
            // These encodes belonged only to the abandoned command buffer.
            [view.encodedImageTextures removeAllObjects];
#ifdef CJGUI_INTERNAL_TESTING
            view.testBackdropFallbackCount++;
#endif
            commandBuffer = [view.commandQueue commandBuffer];
            if (!commandBuffer) return CJGUI_INTERNAL_RENDERER_METAL_COMMAND_BUFFER_UNAVAILABLE;
            [redrawnEffectTargets removeAllObjects];
            if (hasEffectGroups) {
                CjguiInternalRendererStatus fallbackStatus = CjguiEncodeEffectGroupContents(
                    view, commandBuffer, drawableSize, redrawnEffectTargets);
                if (fallbackStatus != CJGUI_INTERNAL_RENDERER_OK) return fallbackStatus;
            }
        }
#ifdef CJGUI_INTERNAL_TESTING
        if ((redrawnEffectTargets.count > 0 || redrawnBackdrops.count > 0) &&
            ctx.forcedComposableMainEncoderAfterEffectsFailures > 0) {
            ctx.forcedComposableMainEncoderAfterEffectsFailures--;
            return CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE;
        }
#endif
        id<MTLTexture> composableTarget = drawable.texture;
        if (needsMultisampling) {
            composableTarget = CjguiComposableMultisampleTarget(view, drawable.texture);
            if (!composableTarget) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        } else {
            // Release the private 4x attachment when the accepted scene no
            // longer contains vectors. The 1x pipelines remain lazily reused.
            view.composableMultisampleTexture = nil;
        }
        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = composableTarget;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].resolveTexture = needsMultisampling ? drawable.texture : nil;
        pass.colorAttachments[0].storeAction = needsMultisampling ? MTLStoreActionMultisampleResolve : MTLStoreActionStore;
        pass.colorAttachments[0].clearColor = clearColor;
#ifdef CJGUI_INTERNAL_TESTING
        view.testComposableRenderSampleCount = needsMultisampling ? 4 : 1;
        uint64_t pixels = (uint64_t)drawable.texture.width * (uint64_t)drawable.texture.height;
        view.testComposableMultisampleAttachmentBytes = needsMultisampling && pixels <= UINT64_MAX / 16u ? pixels * 16u : 0;
#endif

        // Probe only a final, visible opaque colour. The scene can contain a
        // clipped row, alpha overlay or image whose centre does not identify
        // one deterministic output pixel; claiming otherwise produced the
        // resize-time scene_color_mismatch reported by the normal rule app.
        BOOL shouldProbe = !view.readbackProbeCompleted && !view.readbackProbeTask;
        BOOL planProbe = shouldProbe || !CjguiScrollKeepsImageProbe();
        CjguiComposableReadbackProbePoint sceneProbePoint = {0};
        CJGuiInternalComposableSceneNode *sceneProbeNode =
            (hasEffectGroups || !planProbe) ? nil : CjguiComposableSafeOpaqueProbeNode(
                ctx, view.composableNodes, view.bounds.size, drawableSize, &sceneProbePoint);
        BOOL sceneHasPotentialMetalDraw = planProbe && CjguiComposableSceneHasPotentialMetalDraw(ctx, view.composableNodes);
        MTLClearColor expectedReadbackColor = clearColor;
        if (sceneProbeNode) {
            CjguiInternalRendererComposableNode sceneValue = sceneProbeNode.node;
            expectedReadbackColor = MTLClearColorMake(sceneValue.fillRed, sceneValue.fillGreen, sceneValue.fillBlue, sceneValue.fillAlpha);
        }
        // A clear-only scene has a known central pixel. A scene that draws but
        // exposes no deterministic opaque point is rendered normally and
        // reported as a skipped diagnostic, not as either a false success or
        // a false rendering failure.
        BOOL readbackSkippedNoDeterministicScenePixel = !view.readbackProbeCompleted && !sceneProbeNode && sceneHasPotentialMetalDraw;
        // Retain the one-shot completion observation even when colour is not
        // derivable. It preserves the first-frame lifecycle fact without
        // manufacturing a pixel match or adding a repeating GPU wait.
        const NSUInteger readbackBytesPerRow = 256;
        id<MTLBuffer> readbackBuffer = nil;
        BOOL readbackBlitEncoded = NO;
        BOOL readbackCompleted = NO;
        BOOL readbackMatched = NO;
        BOOL readbackFailed = NO;
        const char *readbackDegradedReason = "none";
        BOOL readbackHasDegraded = NO;
        BOOL commandBufferWaited = NO;
        NSUInteger readbackSampleX = 0;
        NSUInteger readbackSampleY = 0;
#ifdef CJGUI_INTERNAL_TESTING
        BOOL testDrawablePixelRequested = ctx.testDrawablePixelPending;
        id<MTLBuffer> testDrawablePixelBuffer = nil;
        BOOL testDrawablePixelBlitEncoded = NO;
#endif

        if (shouldProbe) {
            readbackBuffer = [ctx.device newBufferWithLength:readbackBytesPerRow
                                                     options:MTLResourceStorageModeShared];
            if (!readbackBuffer) {
                readbackDegradedReason = "buffer_unavailable";
                readbackHasDegraded = YES;
                readbackFailed = YES;
            }
        }

        uint64_t encoderSpan = CjguiFrameCallBegin(ctx, 381);
        id<MTLRenderCommandEncoder> encoder =
            [commandBuffer renderCommandEncoderWithDescriptor:pass];
        CjguiFrameCallEnd(ctx, 381, encoderSpan);
        if (!encoder) {
            return CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE;
        }
#ifdef CJGUI_INTERNAL_TESTING
        uint64_t composableEncodeStarted = CjguiMonotonicMicros();
#endif
        BOOL diagnosticTiming = ctx.diagnosticTimingEnabled;
        uint64_t diagnosticEncodeStarted = diagnosticTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
        uint64_t sceneEncodeSpan = CjguiFrameCallBegin(ctx, 382);
        view.encodedInstalledRangeEditGeneration=0;
        BOOL composableEncoded = [view encodeComposableNodes:encoder
            drawableSize:drawableSize];
        CjguiFrameCallEnd(ctx, 382, sceneEncodeSpan);
        if (diagnosticTiming) ctx.diagnosticEncodeNanoseconds = CjguiSaturatingAddU64(
            ctx.diagnosticEncodeNanoseconds,
            CjguiDiagnosticMonotonicNanoseconds() - diagnosticEncodeStarted);
#ifdef CJGUI_INTERNAL_TESTING
        view.testComposableEncoderCpuMicros = CjguiMonotonicMicros() - composableEncodeStarted;
#endif
        if (!composableEncoded) {
            [encoder endEncoding];
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        [encoder endEncoding];

        if (shouldProbe && readbackBuffer) {
            NSUInteger textureWidth = drawable.texture.width;
            NSUInteger textureHeight = drawable.texture.height;
            if (textureWidth == 0 || textureHeight == 0) {
                readbackDegradedReason = "empty_texture";
                readbackHasDegraded = YES;
                readbackFailed = YES;
            } else {
                id<MTLBlitCommandEncoder> blit = [commandBuffer blitCommandEncoder];
                if (!blit) {
                    readbackDegradedReason = "blit_encoder_unavailable";
                    readbackHasDegraded = YES;
                    readbackFailed = YES;
                } else {
                    NSUInteger sampleX = textureWidth / 2;
                    NSUInteger sampleY = textureHeight / 2;
                    if (sceneProbeNode) {
                        sampleX = MIN(textureWidth - 1, sceneProbePoint.sampleX);
                        sampleY = MIN(textureHeight - 1, sceneProbePoint.sampleY);
                    }
                    readbackSampleX = sampleX;
                    readbackSampleY = sampleY;
                    MTLOrigin origin = MTLOriginMake(sampleX, sampleY, 0);
                    MTLSize size = MTLSizeMake(1, 1, 1);
                    [blit copyFromTexture:drawable.texture
                              sourceSlice:0
                              sourceLevel:0
                             sourceOrigin:origin
                               sourceSize:size
                                 toBuffer:readbackBuffer
                        destinationOffset:0
                   destinationBytesPerRow:readbackBytesPerRow
                 destinationBytesPerImage:readbackBytesPerRow];
                    [blit endEncoding];
                    readbackBlitEncoded = YES;
                }
            }
        }

#ifdef CJGUI_INTERNAL_TESTING
        if (testDrawablePixelRequested) {
            NSUInteger textureWidth = drawable.texture.width;
            NSUInteger textureHeight = drawable.texture.height;
            if (textureWidth > 0 && textureHeight > 0 &&
                view.bounds.size.width > 0.0 && view.bounds.size.height > 0.0) {
                NSUInteger sampleX = MIN(textureWidth - 1, (NSUInteger)((CGFloat)ctx.testDrawablePixelX * (CGFloat)textureWidth / view.bounds.size.width));
                NSUInteger sampleY = MIN(textureHeight - 1, (NSUInteger)((CGFloat)ctx.testDrawablePixelY * (CGFloat)textureHeight / view.bounds.size.height));
                testDrawablePixelBuffer = [ctx.device newBufferWithLength:readbackBytesPerRow options:MTLResourceStorageModeShared];
                id<MTLBlitCommandEncoder> testBlit = testDrawablePixelBuffer ? [commandBuffer blitCommandEncoder] : nil;
                if (testBlit) {
                    [testBlit copyFromTexture:drawable.texture
                                  sourceSlice:0
                                  sourceLevel:0
                                 sourceOrigin:MTLOriginMake(sampleX, sampleY, 0)
                                   sourceSize:MTLSizeMake(1, 1, 1)
                                      toBuffer:testDrawablePixelBuffer
                             destinationOffset:0
                        destinationBytesPerRow:readbackBytesPerRow
                      destinationBytesPerImage:readbackBytesPerRow];
                    [testBlit endEncoding];
                    testDrawablePixelBlitEncoded = YES;
                }
            }
        }
#endif

        // Hold the exact scene resources through this command buffer's
        // completion. A subsequent Cangjie scene may remove or rebind an
        // image immediately, but the in-flight encoder still owns this
        // generation's texture until Metal signals completion. The captured
        // array contains only native copies, never a Cangjie pointer/handle.
        // Metal may keep a completed command buffer (and its completion block)
        // alive after signalling completion. Drop our strong texture owners in
        // that callback itself; waiting for command-buffer deallocation would
        // retain retired group generations beyond the GPU fence and exhaust
        // the bounded effect budget after repeated replacements.
        __block NSArray<CJGuiInternalComposableSceneNode *> *submittedComposableResources = [view.composableNodes copy];
        __block NSArray<id<MTLTexture>> *submittedImageTextures = [view.encodedImageTextures copy];
        __block NSArray<id<MTLTexture>> *submittedTextTextures =
            CjguiComposableTextTexturesInNodes(view.composableNodes);
        CjguiTextSubmissionCompletion *textCompletion = [[CjguiTextSubmissionCompletion alloc] init];
        // The node array above is shallow. A later accepted redraw can replace
        // effectTarget on the very same node object, so retain the exact target
        // generations this submission read or wrote, including cache hits.
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *usedEffectTargets = [NSMutableArray array];
        for (CJGuiInternalComposableSceneNode *node in view.composableNodes) {
            CJGuiInternalComposableEffectTarget *target = node.node.effectGroupPresent ? node.effectTarget : nil;
            if (target && ![usedEffectTargets containsObject:target]) [usedEffectTargets addObject:target];
            target = node.node.effectBackdropBlurRadiusPoints > 0 ? node.backdropTarget : nil;
            if (target && ![usedEffectTargets containsObject:target]) [usedEffectTargets addObject:target];
        }
        for (CJGuiInternalComposableEffectTarget *target in backdropScratch)
            if (![usedEffectTargets containsObject:target]) [usedEffectTargets addObject:target];
        __block NSArray<CJGuiInternalComposableEffectTarget *> *submittedEffectTargets = [usedEffectTargets copy];
        NSMutableArray<CJGuiInternalComposableEffectTarget *> *allWritten = [redrawnEffectTargets mutableCopy];
        [allWritten addObjectsFromArray:redrawnBackdrops];
        __block NSArray<CJGuiInternalComposableEffectTarget *> *submittedRedrawnEffects = [allWritten copy];
        __block NSArray<CJGuiInternalComposableEffectTarget *> *submittedRedrawnBackdrops = [redrawnBackdrops copy];
        const BOOL observeEffectResources = ctx.effectObservationEnabled;
        // Frame identity becomes a submission fact before commit.  The
        // completion block carries only scalars and returns to the main
        // thread before it looks up the session again; it never captures or
        // mutates a domain/controller object.  A slot token alone may be
        // reused after close, so the session generation rejects a late
        // completion from the retired instance.
        const uint64_t submittedFrameIndex = view.frameIndex + 1;
        const uint64_t submittedEffectSceneVersion = ctx.composableSceneVersion;
        const uint64_t submittedBackgroundRequestRevision =
            ctx.hasStagedWindowBackground && ctx.stagedWindowBackgroundVersion == ctx.composableSceneVersion
                ? ctx.stagedWindowBackgroundRequestRevision : ctx.windowBackgroundRequestRevision;
        const uint64_t submittedBackgroundEnvironmentRevision = ctx.windowBackgroundEnvironmentRevision;
        const uint64_t submittedBackgroundSceneVersion = ctx.composableSceneVersion;
        const uint64_t submissionGeneration = ctx.sessionGeneration;
        const BOOL cadenceEnabled=CjguiFrameCadenceEnabled();
        CjguiFrameCadenceRecord cadenceMutable=cadenceEnabled
            ? CjguiFrameCadenceSnapshot(ctx,submittedFrameIndex) : (CjguiFrameCadenceRecord){0};
        if (cadenceEnabled) {
            if (@available(macOS 10.15.4,*)) {
                cadenceMutable.submittedDrawableAvailable = drawable != nil;
                cadenceMutable.submittedDrawableID = drawable.drawableID;
                cadenceMutable.drawableLayer = (uint64_t)(uintptr_t)(__bridge void *)drawable.layer;
            }
        }
        const CjguiFrameCadenceRecord cadenceSubmission = cadenceMutable;
        if(cadenceEnabled) {
            if(@available(macOS 10.15.4,*)) [drawable addPresentedHandler:^(id<MTLDrawable> presented) {
                CjguiFrameCadenceRecord callback = cadenceSubmission;
                if (presented) {
                    callback.callbackDrawableAvailable = 1;
                    callback.callbackDrawableID = presented.drawableID;
                    callback.presentedRawAvailable = 1;
                    callback.presentedTimeRaw = presented.presentedTime;
                    if ([presented conformsToProtocol:@protocol(CAMetalDrawable)]) {
                        callback.callbackDrawableLayer = (uint64_t)(uintptr_t)
                            (__bridge void *)((id<CAMetalDrawable>)presented).layer;
                        callback.callbackLayerAvailable = callback.callbackDrawableLayer != 0;
                    }
                }
                CjguiFrameCadenceStore(callback,"presented",
                    CjguiFrameCadenceHostNanoseconds(callback.presentedTimeRaw),YES);
            }];
        }
#ifdef CJGUI_INTERNAL_TESTING
        const uint64_t testEncodeEndMicros = CjguiMonotonicMicros();
        [commandBuffer addScheduledHandler:^(id<MTLCommandBuffer> scheduledBuffer) {
            (void)scheduledBuffer;
            const uint64_t when = CjguiMonotonicMicros();
            dispatch_async(dispatch_get_main_queue(), ^{
                CJGuiInternalSession *live = CjguiLookupSession(session);
                if (!live || live.sessionGeneration != submissionGeneration) return;
                NSMutableArray<NSValue *> *history = live.testSubmissionTimelines;
                for (NSUInteger index = 0; index < history.count; index++) {
                    CjguiInternalRendererSubmissionTimeline value = {0};
                    [history[index] getValue:&value];
                    if (value.frameIndex != submittedFrameIndex || value.sessionGeneration != submissionGeneration) continue;
                    value.scheduledMicros = when;
                    history[index] = [NSValue valueWithBytes:&value objCType:@encode(CjguiInternalRendererSubmissionTimeline)];
                    break;
                }
            });
        }];
#endif
        [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completedBuffer) {
            if(cadenceEnabled) {
                CjguiFrameCadenceRecord completion=cadenceSubmission;
                completion.commandBufferTerminalKnown=1;
                completion.commandBufferStatus=(uint32_t)completedBuffer.status;
                completion.commandBufferErrorCode=(int64_t)completedBuffer.error.code;
                CjguiFrameCadenceStore(completion,"command_complete",0,NO);
                CjguiFrameCadenceStore(completion,"gpu_begin",
                    CjguiFrameCadenceHostNanoseconds(completedBuffer.GPUStartTime),YES);
                CjguiFrameCadenceStore(completion,"gpu_end",
                    CjguiFrameCadenceHostNanoseconds(completedBuffer.GPUEndTime),YES);
            }
#ifdef CJGUI_INTERNAL_TESTING
            const uint64_t testCompletedMicros = CjguiMonotonicMicros();
#endif
            (void)submittedComposableResources;
            (void)submittedImageTextures;
            (void)submittedTextTextures;
            (void)submittedEffectTargets;
            const MTLCommandBufferStatus completionStatus = completedBuffer.status;
            if (observeEffectResources) {
                pthread_mutex_lock(&gCjguiEffectObservationLock);
                for (CJGuiInternalComposableEffectTarget *target in submittedEffectTargets)
                    atomic_fetch_sub_explicit(&target->observationInFlightReferences, 1, memory_order_acq_rel);
                pthread_mutex_unlock(&gCjguiEffectObservationLock);
            }
            if (completionStatus == MTLCommandBufferStatusCompleted) {
                for (CJGuiInternalComposableEffectTarget *target in submittedRedrawnEffects)
                    target.gpuCompleted = YES;
            }
            NSArray<CJGuiInternalComposableEffectTarget *> *failedRedrawnEffects =
                completionStatus == MTLCommandBufferStatusCompleted ? nil : submittedRedrawnEffects;
            for (CJGuiInternalComposableEffectTarget *target in submittedEffectTargets) {
                if (target.traceIdentity) fprintf(stderr,
                    "CJGUI_EFFECT_LIFETIME event=reference_finished target=%llu session=%llu generation=%llu frame=%llu status=%ld mono_ns=%llu\n",
                    (unsigned long long)target.traceIdentity,(unsigned long long)session,
                    (unsigned long long)submissionGeneration,(unsigned long long)submittedFrameIndex,
                    (long)completionStatus,(unsigned long long)CjguiDiagnosticMonotonicNanoseconds());
            }
            submittedComposableResources = nil;
            submittedImageTextures = nil;
            submittedTextTextures = nil;
            submittedEffectTargets = nil;
            submittedRedrawnEffects = nil;
            submittedRedrawnBackdrops = nil;
            textCompletion.resourcesReleased = YES;
            if(CjguiFontLifetimeDebugEnabled())fprintf(stderr,"FONT_LIFE gpu_complete session=%llu generation=%llu frame=%llu status=%ld captures_released=1\n",
                (unsigned long long)session,(unsigned long long)submissionGeneration,(unsigned long long)submittedFrameIndex,(long)completionStatus);
            int64_t gpuDurationMicros = -1;
            if (completionStatus == MTLCommandBufferStatusCompleted) {
                if (@available(macOS 10.15, *)) {
                    const CFTimeInterval gpuStart = completedBuffer.GPUStartTime;
                    const CFTimeInterval gpuEnd = completedBuffer.GPUEndTime;
                    const double duration = (gpuEnd - gpuStart) * 1000000.0;
                    if (isfinite(gpuStart) && isfinite(gpuEnd) && gpuStart > 0.0 && gpuEnd >= gpuStart &&
                        isfinite(duration) && duration >= 0.0 && duration <= (double)LLONG_MAX) {
                        gpuDurationMicros = (int64_t)llround(duration);
                    }
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                CJGuiInternalSession *live = CjguiLookupSession(session);
                if (!live || live.destroyed || live.sessionGeneration != submissionGeneration) return;
                [live.submittedTextTextures removeObjectForKey:@(submittedFrameIndex)];
                [live.submittedTextCompletionFlags removeObjectForKey:@(submittedFrameIndex)];
#ifdef CJGUI_INTERNAL_TESTING
                NSMutableArray<NSValue *> *history = live.testSubmissionTimelines;
                for (NSUInteger index = 0; index < history.count; index++) {
                    CjguiInternalRendererSubmissionTimeline value = {0};
                    [history[index] getValue:&value];
                    if (value.frameIndex != submittedFrameIndex || value.sessionGeneration != submissionGeneration) continue;
                    value.completedMicros = testCompletedMicros;
                    value.completionStatus = (int32_t)completionStatus;
                    history[index] = [NSValue valueWithBytes:&value objCType:@encode(CjguiInternalRendererSubmissionTimeline)];
                    break;
                }
#endif
                if (completionStatus != MTLCommandBufferStatusCompleted) {
                    for (CJGuiInternalComposableEffectTarget *target in failedRedrawnEffects)
                        target.invalidatedByGpuFailure = YES;
                }
                (void)CjguiEffectLiveTargetBytes(live.view);
                if (completionStatus == MTLCommandBufferStatusCompleted) {
                    if (submittedFrameIndex >= live.observedMetalCompletionFrameIndex) {
                        live.observedMetalCompletionFrameIndex = submittedFrameIndex;
                        live.observedMetalGpuDurationMicros = gpuDurationMicros;
                    }
                } else if (submittedFrameIndex >= live.observedMetalFailureFrameIndex) {
                    live.observedMetalFailureFrameIndex = submittedFrameIndex;
                }
                if (live.effectSubmittedFrameIndex == submittedFrameIndex &&
                    live.effectSubmittedSceneVersion == submittedEffectSceneVersion &&
                    live.effectCompletion == CJGUI_INTERNAL_BACKDROP_COMPLETION_PENDING) {
                    live.effectCompletion = completionStatus == MTLCommandBufferStatusCompleted
                        ? CJGUI_INTERNAL_BACKDROP_COMPLETION_SUCCEEDED
                        : CJGUI_INTERNAL_BACKDROP_COMPLETION_FAILED;
                }
                if (live.windowBackgroundSubmittedFrameIndex == submittedFrameIndex &&
                    live.windowBackgroundSubmittedRequestRevision == submittedBackgroundRequestRevision &&
                    live.windowBackgroundAcceptedSceneVersion == submittedBackgroundSceneVersion) {
                    live.windowBackgroundCompletion = completionStatus == MTLCommandBufferStatusCompleted ? 1u : 2u;
                    if (completionStatus != MTLCommandBufferStatusCompleted &&
                        live.windowBackgroundRequestedMode == CJGUI_INTERNAL_WINDOW_BACKGROUND_SYSTEM_CONTENT_AREA &&
                        live.windowBackgroundEnvironmentRevision == submittedBackgroundEnvironmentRevision) {
                        CjguiSetOpaqueWindowFallback(live);
                        live.windowBackgroundActualMode = 2;
                        live.windowBackgroundFallbackReason = 6;
                    }
                    live.windowBackgroundObservationRevision += 1;
                    CjguiPublishWindowBackgroundSnapshot(live);
                }
                CjguiPublishDiagnosticScalarSnapshot(live);
            });
        }];

#ifdef CJGUI_INTERNAL_TESTING
        uint64_t presentStarted = CjguiMonotonicMicros();
#endif
        // This is encoded/submitted preparation evidence only. It is emitted
        // once for the exact installed transfer/proxy/selection after the
        // actual scene node and installed basis have both matched; drawable
        // presentation and external observation remain separate evidence.
        CjguiFrameCallEnd(ctx, 373, encodeSpan);
        if (!CjguiCandidateSelectionMaySubmitFrame(ctx)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint64_t evidenceSpan = CjguiFrameCallBegin(ctx, 374);
        if (!ctx.selectionTransferCapsule.candidateSceneTransfer) {
            CjguiTraceSelectionDrawEncodedIfMatching(ctx, view, submittedFrameIndex);
            CjguiTraceAcceptedTextSurfaceEncoded(ctx, view, submittedFrameIndex);
        }
        CjguiFrameCallEnd(ctx, 374, evidenceSpan);
        uint64_t presentSpan = CjguiFrameCallBegin(ctx, 375);
        [commandBuffer presentDrawable:drawable];
        if (cadenceEnabled) CjguiFrameCadenceStore(cadenceSubmission,"present_enqueued",0,NO);
        CjguiFrameCallEnd(ctx, 375, presentSpan);
 #ifdef CJGUI_INTERNAL_TESTING
        view.testComposablePresentMicros = CjguiMonotonicMicros() - presentStarted;
        if (ctx.testSubmitGateArmed) {
            ctx.testSubmitGateArmed = NO;
            ctx.testMidworkAStartMicros = CjguiMonotonicMicros();
            if (ctx.testMidworkArmed) {
                (void)cjgui_internal_renderer_test_release_midwork_composable_event(
                    ctx.rendererSessionToken);
            } else {
                // Test-only handoff: the public UDS client sends exactly one
                // request once the actual native submit gate has opened.
                const char *marker = getenv("CJGUI_TEST_PUBLIC_GATE_MARKER");
                if (marker && marker[0]) {
                    int markerFd = open(marker, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
                    if (markerFd >= 0) { (void)write(markerFd, "gate\n", 5); close(markerFd); }
                }
            }
            usleep(ctx.testSubmitGateHoldMicros);
            ctx.testMidworkAEndMicros = CjguiMonotonicMicros();
        }
 #endif
 #ifdef CJGUI_INTERNAL_TESTING
        uint64_t commitStarted = CjguiMonotonicMicros();
 #endif
        uint64_t retentionSpan = CjguiFrameCallBegin(ctx, 376);
        if (!ctx.submittedTextTextures) ctx.submittedTextTextures = [NSMutableDictionary dictionary];
        if (!ctx.submittedTextCompletionFlags)
            ctx.submittedTextCompletionFlags = [NSMutableDictionary dictionary];
        ctx.submittedTextTextures[@(submittedFrameIndex)] = submittedTextTextures;
        ctx.submittedTextCompletionFlags[@(submittedFrameIndex)] = textCompletion;
        if (shouldProbe) {
            // The diagnostic belongs to this submitted frame, not to the
            // synchronous owner turn. Keep at most one probe per view and
            // publish its actual pixel result only after Metal completes.
            id probeTask = [NSObject new];
            id imageTag = view.readbackProbeImageTag;
            view.readbackProbeTask = probeTask;
            __weak CJGuiInternalMetalView *probeView = view;
            const CjguiInternalRendererComposableNode readbackSceneValue =
                sceneProbeNode ? sceneProbeNode.node : (CjguiInternalRendererComposableNode){0};
            const BOOL hasSceneProbe = sceneProbeNode != nil;
            const uint32_t readbackSceneIndex = sceneProbeNode ? sceneProbeNode.index : 0;
            const BOOL preparedReadbackFailed = readbackFailed;
            const BOOL preparedReadbackHasDegraded = readbackHasDegraded;
            const char *preparedReadbackDegradedReason = readbackDegradedReason;
            [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completedBuffer) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    CJGuiInternalSession *ctx = CjguiLookupSession(session);
                    CJGuiInternalMetalView *view = probeView;
                    if (!ctx || ctx.destroyed || ctx.sessionGeneration != submissionGeneration ||
                        !view || view.invalidated || ctx.view != view || view.readbackProbeTask != probeTask) return;
                    view.readbackProbeTask = nil;
                    // An image change invalidates only this diagnostic's
                    // publication. The older buffer remains retained until
                    // its own completion and cannot certify a newer image.
                    if (view.readbackProbeImageTag != imageTag) {
                        NSLog(@"cjgui: metal readback: frame=%llu result=stale_image",
                            (unsigned long long)submittedFrameIndex);
                        return;
                    }
                    BOOL readbackCompleted = NO, readbackMatched = NO;
                    BOOL readbackFailed = preparedReadbackFailed;
                    BOOL readbackHasDegraded = preparedReadbackHasDegraded;
                    const char *readbackDegradedReason = preparedReadbackDegradedReason;
                    if (readbackBlitEncoded && readbackBuffer) {
                        readbackCompleted = completedBuffer.status == MTLCommandBufferStatusCompleted;
                        if (readbackCompleted) {
                            const uint8_t *sample = (const uint8_t *)[readbackBuffer contents];
                            if (sample) {
                                uint8_t expectedBlue = CjguiColorChannelToByte(expectedReadbackColor.blue);
                                uint8_t expectedGreen = CjguiColorChannelToByte(expectedReadbackColor.green);
                                uint8_t expectedRed = CjguiColorChannelToByte(expectedReadbackColor.red);
                                uint8_t expectedAlpha = CjguiColorChannelToByte(expectedReadbackColor.alpha);
                                if (readbackSkippedNoDeterministicScenePixel) {
                                    readbackDegradedReason = "no_deterministic_scene_pixel";
                                    readbackHasDegraded = YES;
                                } else {
                                    readbackMatched = CjguiColorByteMatches(sample[0], expectedBlue) &&
                                                      CjguiColorByteMatches(sample[1], expectedGreen) &&
                                                      CjguiColorByteMatches(sample[2], expectedRed) &&
                                                      CjguiColorByteMatches(sample[3], expectedAlpha);
                                }
                                if (!readbackMatched && !readbackHasDegraded) {
                                    readbackDegradedReason = hasSceneProbe ? "scene_color_mismatch" : "clear_color_mismatch";
                                    readbackHasDegraded = YES;
                                    readbackFailed = YES;
                                    if (hasSceneProbe) {
                                        CjguiInternalRendererComposableNode sceneValue = readbackSceneValue;
                                        NSLog(@"cjgui: scene readback mismatch: node_index=%u node_id=%llu kind=%u logical=%.3f,%.3f drawable=%lux%lu sample=%lu,%lu node=%.0f,%.0f,%.0f,%.0f clip=%.0f,%.0f,%.0f,%.0f expected_bgra=%u,%u,%u,%u actual_bgra=%u,%u,%u,%u",
                                              readbackSceneIndex, (unsigned long long)sceneValue.nodeId, sceneValue.nodeKind,
                                              (double)sceneProbePoint.logicalX, (double)sceneProbePoint.logicalY,
                                              (unsigned long)drawable.texture.width, (unsigned long)drawable.texture.height,
                                              (unsigned long)readbackSampleX, (unsigned long)readbackSampleY,
                                              (double)sceneValue.x, (double)sceneValue.y, (double)sceneValue.width, (double)sceneValue.height,
                                              (double)sceneValue.clipX, (double)sceneValue.clipY,
                                              (double)sceneValue.clipWidth, (double)sceneValue.clipHeight,
                                              expectedBlue, expectedGreen, expectedRed, expectedAlpha,
                                              sample[0], sample[1], sample[2], sample[3]);
                                    }
                                }
                            } else {
                                readbackDegradedReason = "buffer_contents_unavailable";
                                readbackHasDegraded = YES;
                                readbackFailed = YES;
                            }
                        } else {
                            readbackDegradedReason = "command_buffer_not_completed";
                            readbackHasDegraded = YES;
                            readbackFailed = YES;
                        }
                    } else if (!readbackHasDegraded) {
                        readbackDegradedReason = "blit_not_encoded";
                        readbackHasDegraded = YES;
                        readbackFailed = YES;
                    }

                    NSLog(@"cjgui: metal readback: requested=true");
                    NSLog(@"cjgui: metal readback: command_buffer_completed=%s",
                          readbackCompleted ? "true" : "false");
                    NSLog(@"cjgui: metal readback: source=%s", readbackSkippedNoDeterministicScenePixel ? "none" :
                          (hasSceneProbe ? "composable_opaque_scene_probe" : "clear_color_probe"));
                    NSLog(@"cjgui: metal readback: pixel_match=%s", readbackSkippedNoDeterministicScenePixel ? "unavailable" :
                          (readbackMatched ? "true" : "false"));
                    NSLog(@"cjgui: metal readback: success=%s degraded=%s",
                          readbackMatched ? "true" : "false",
                          readbackHasDegraded ? readbackDegradedReason : "none");
                    view.readbackProbeCompleted = YES;
                    view.readbackProbeColorMatched = readbackMatched;

                    NSLog(@"cjgui: metal readback terminal: frame=%llu scene=%llu generation=%llu completed=%s matched=%s failed=%s",
                        (unsigned long long)submittedFrameIndex,(unsigned long long)submittedEffectSceneVersion,
                        (unsigned long long)submissionGeneration,readbackCompleted?"true":"false",
                        readbackMatched?"true":"false",readbackFailed?"true":"false");
                });
            }];
        }
        BOOL diagnosticCommitTiming = ctx.diagnosticTimingEnabled;
        uint64_t diagnosticSubmitStarted = diagnosticCommitTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
        CjguiFrameCallEnd(ctx, 376, retentionSpan);
        if (ctx.composableScenePublishInProgress) {
            CjguiPresentInputDisposition disposition=CjguiPresentInputDispositionOnMain(
                ctx,ctx.selectionTransferCapsule);
            if (disposition==CjguiPresentDispatchOriginalA)
                return CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING;
            if (disposition==CjguiPresentConflictedInput)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if (!CjguiCandidateSelectionMaySubmitFrame(ctx)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint64_t commitSpan = CjguiFrameCallBegin(ctx, 377);
        // Observe the existing exact-generation strong references; add no new
        // retention. A completion row precedes the original array release.
        for (CJGuiInternalComposableEffectTarget *target in submittedEffectTargets) {
            if (target.traceIdentity) fprintf(stderr,
                "CJGUI_EFFECT_LIFETIME event=reference_submitting target=%llu session=%llu generation=%llu frame=%llu mono_ns=%llu\n",
                (unsigned long long)target.traceIdentity,(unsigned long long)session,
                (unsigned long long)submissionGeneration,(unsigned long long)submittedFrameIndex,
                (unsigned long long)CjguiDiagnosticMonotonicNanoseconds());
        }
        if (observeEffectResources) {
            pthread_mutex_lock(&gCjguiEffectObservationLock);
            for (CJGuiInternalComposableEffectTarget *target in submittedEffectTargets) {
                [gCjguiObservedEffectTargets addObject:target];
                atomic_fetch_add_explicit(&target->observationInFlightReferences, 1, memory_order_acq_rel);
            }
            pthread_mutex_unlock(&gCjguiEffectObservationLock);
            ctx.effectObservationCommittedPasses = CjguiSaturatingAddU64(
                ctx.effectObservationCommittedPasses, redrawnEffectTargets.count);
        }
        [commandBuffer commit];
        CjguiFrameCadenceEvent(ctx,"commit",submittedFrameIndex,0);
        CjguiFrameCallEnd(ctx, 377, commitSpan);
        if (view.encodedInstalledRangeEditGeneration)
            ctx.composableSceneOverlay.paintedInstalledRangeEditGeneration=
                view.encodedInstalledRangeEditGeneration;
        // This main-thread submission encoded the current accepted paint.
        // Consume its queued repaint only after commit. A failed submission
        // keeps the obligation; later input/publication can request a new one.
        ctx.composableSceneOverlay.acceptedScenePresentScheduled = NO;
        // A legacy submission can satisfy paint while an earlier A acquisition
        // is still in flight. Retire that obsolete request/Ready resource so it
        // cannot orphan the shared slot and starve the next prepared candidate.
        if (!leasedAcquisition && ctx.view.drawableAcquireSlot.preparationId==0)
            CjguiCancelDrawableSlot(ctx);
        if (@available(macOS 14.0, *))
            ctx.composableSceneOverlay.acceptedPaintDisplayLink.paused =
                !ctx.composableSceneOverlay.acceptedPaintBeforeTick;
        CjguiScheduleAcceptedTextPaintWake(ctx);
        if (diagnosticCommitTiming) ctx.diagnosticSubmitNanoseconds = CjguiSaturatingAddU64(
            ctx.diagnosticSubmitNanoseconds,
            CjguiDiagnosticMonotonicNanoseconds() - diagnosticSubmitStarted);
#ifdef CJGUI_INTERNAL_TESTING
        const uint64_t testCommittedMicros = CjguiMonotonicMicros();
        CjguiInternalRendererSubmissionTimeline testTimeline = {0};
        testTimeline.sessionGeneration = submissionGeneration;
        testTimeline.sceneVersion = submittedEffectSceneVersion;
        testTimeline.frameIndex = submittedFrameIndex;
        testTimeline.stageBeginMicros = testStageBeginMicros;
        testTimeline.encodeEndMicros = testEncodeEndMicros;
        testTimeline.presentCallMicros = presentStarted;
        testTimeline.commitCallBeginMicros = commitStarted;
        testTimeline.commitCallMicros = testCommittedMicros;
        if (!ctx.testSubmissionTimelines) ctx.testSubmissionTimelines = [NSMutableArray array];
        [ctx.testSubmissionTimelines addObject:[NSValue valueWithBytes:&testTimeline
            objCType:@encode(CjguiInternalRendererSubmissionTimeline)]];
        if (ctx.testSubmissionTimelines.count > 8) [ctx.testSubmissionTimelines removeObjectAtIndex:0];
#endif
        uint64_t publicationSpan = CjguiFrameCallBegin(ctx, 378);
        ctx.effectSubmittedSceneVersion = submittedEffectSceneVersion;
        ctx.effectSubmittedFrameIndex = submittedFrameIndex;
        ctx.effectRequestedRadiusPoints = backdropOutcome.requestedRadiusPoints;
        ctx.effectMode = backdropOutcome.mode;
        ctx.effectFallbackReason = backdropOutcome.reason;
        ctx.effectCompletion = CJGUI_INTERNAL_BACKDROP_COMPLETION_PENDING;
        // No pre-commit exit may publish a reusable content generation. Metal
        // completion failure separately invalidates its written targets.
        for (CJGuiInternalComposableEffectTarget *target in redrawnEffectTargets)
            target.needsRedraw = NO;
        for (CJGuiInternalComposableEffectTarget *target in redrawnBackdrops)
            target.needsRedraw = NO;
        for (CJGuiInternalComposableEffectTarget *target in redrawnBackdrops)
            target.lastRedrawnFrameIndex = submittedFrameIndex;
        view.frameIndex = submittedFrameIndex;
        view.lastSubmittedDrawableSize = drawableSize;
        view.lastSubmittedPointSize = view.bounds.size;
        view.lastSubmittedContentsScale = view.metalLayer.contentsScale;
        ctx.lastSubmittedResizeVersion = ctx.resizeVersion;
        ctx.lastSubmittedSceneVersion = ctx.composableSceneVersion;
        ctx.windowBackgroundSubmittedFrameIndex = submittedFrameIndex;
        ctx.windowBackgroundSubmittedRequestRevision = submittedBackgroundRequestRevision;
        CjguiPublishWindowBackgroundSnapshot(ctx);
        CjguiPublishAcceptedEffectCache(view);
 #ifdef CJGUI_INTERNAL_TESTING
        view.testComposableCommitMicros = CjguiMonotonicMicros() - commitStarted;
 #endif


#ifdef CJGUI_INTERNAL_TESTING
        if (testDrawablePixelRequested) {
            if (!commandBufferWaited) {
 #ifdef CJGUI_INTERNAL_TESTING
                uint64_t readbackWaitStarted = CjguiMonotonicMicros();
 #endif
                [commandBuffer waitUntilCompleted];
 #ifdef CJGUI_INTERNAL_TESTING
                view.testComposableReadbackWaitMicros += CjguiMonotonicMicros() - readbackWaitStarted;
                view.testComposableReadbackWaited = 1;
 #endif
                commandBufferWaited = YES;
            }
            ctx.testDrawablePixelPending = NO;
            ctx.testDrawablePixelCompleted = NO;
            if (testDrawablePixelBlitEncoded && commandBuffer.status == MTLCommandBufferStatusCompleted) {
                const uint8_t *sample = (const uint8_t *)[testDrawablePixelBuffer contents];
                if (sample) {
                    ctx.testDrawablePixelBlue = sample[0];
                    ctx.testDrawablePixelGreen = sample[1];
                    ctx.testDrawablePixelRed = sample[2];
                    ctx.testDrawablePixelAlpha = sample[3];
                    ctx.testDrawablePixelCompleted = YES;
                }
            }
        }
#endif

        if (readbackCompleted) {
            ctx.observedMetalCompletionFrameIndex = view.frameIndex;
        }
        CGFloat scale = view.metalLayer.contentsScale;
        NSLog(@"cjgui: frame metadata: index=%llu drawable=%.0fx%.0f scale=%.2f pixel_format=%s clear_color=%.2f,%.2f,%.2f,%.2f submitted=true committed=unknown attempts=%llu success=true degraded=%s",
              (unsigned long long)view.frameIndex,
              (double)drawableSize.width,
              (double)drawableSize.height,
              (double)scale,
              "BGRA8Unorm",
              clearColor.red, clearColor.green, clearColor.blue, clearColor.alpha,
              (unsigned long long)view.frameIndex,
              readbackSkippedNoDeterministicScenePixel ? "no_deterministic_scene_pixel" :
              ((readbackFailed && readbackHasDegraded) ? readbackDegradedReason : "none"));

        if (view.frameIndex == 1) {
            NSLog(@"cjgui: first frame rendered");
        }

        if (outObservation) {
            outObservation->frameIndex = view.frameIndex;
            outObservation->drawableWidthPixels = (uint32_t)drawableSize.width;
            outObservation->drawableHeightPixels = (uint32_t)drawableSize.height;
            outObservation->contentsScale = scale;
            outObservation->readbackAttempted = shouldProbe ? 1 : 0;
            outObservation->readbackCompleted = readbackCompleted ? 1 : 0;
            outObservation->readbackColorMatched = readbackMatched ? 1 : 0;
        }

        CJGuiInternalComposableSceneOverlay *edge = ctx.composableSceneOverlay;
        if (edge.dragEdgeScrollActive && edge.pointerCaptureActive && edge.dragEdgeScrollPhase == 3 &&
            edge.dragEdgeSelectionTransfer && view.frameIndex > edge.dragEdgeSelectionAfterFrame &&
            ctx.installedRangeBasis.hasReceipt &&
            ctx.installedRangeBasis.selectionTransferId == edge.dragEdgeSelectionTransfer &&
            (!ctx.selectionPaintTransferId || ctx.selectionPaintTransferId == edge.dragEdgeSelectionTransfer)) {
            if (getenv("CJGUI_DRAG_EDGE_TRACE"))
                fprintf(stderr, "CJGUI_POINTER_EDGE_SCROLL_PRESENTED gesture=%llu transfer=%llu frame=%llu after_frame=%llu before=3 after=0\n",
                    (unsigned long long)edge.pointerCaptureGestureEpoch,
                    (unsigned long long)edge.dragEdgeSelectionTransfer,
                    (unsigned long long)view.frameIndex,
                    (unsigned long long)edge.dragEdgeSelectionAfterFrame);
            edge.dragEdgeScrollPhase = 0;
            edge.dragEdgeSelectionTransfer = 0;
            CjguiFrameCadenceEvent(ctx,"selection_frame_complete",view.frameIndex,0);
            [edge scheduleDragEdgeScroll];
        }
        CjguiPublishDiagnosticScalarSnapshot(ctx);
        CjguiFrameCallEnd(ctx, 378, publicationSpan);
        if (shouldProbe && readbackFailed) {
            return CJGUI_INTERNAL_RENDERER_READBACK_FAILED;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
        } @finally {
            // Also runs on every pre-commit failure. No partial command may
            // retain image generations as if it had been submitted.
            view.encodedImageTextures = nil;
        }
    }
}
