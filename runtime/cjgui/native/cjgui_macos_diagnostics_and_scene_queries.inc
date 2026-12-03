CjguiInternalRendererStatus
cjgui_internal_renderer_present_composable_scene(uint64_t session,
                                                  CjguiInternalRendererFrameObservation *outObservation) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block uint64_t traceGeneration = UINT64_MAX;
        uint64_t turn = CjguiOwnerTraceCurrentTurn();
        uint64_t dispatch = cjgui_internal_renderer_owner_trace_dispatch_begin(session, turn,
            0, UINT64_MAX, CJGUI_OWNER_PHASE_REFRESH_PROJECTION, 0);
        uint64_t dispatchStarted = cjgui_internal_renderer_owner_trace_ns();
        dispatch_sync(dispatch_get_main_queue(), ^{
            CJGuiInternalSession *traceSession = CjguiLookupSession(session);
            traceGeneration = traceSession ? traceSession.sessionGeneration : UINT64_MAX;
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,
                session, turn, dispatch, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_PROJECTION, 0);
            uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
            status = CjguiPresentComposableSceneOnMain(session, outObservation);
            CjguiTraceOwnerPhase(session, "present_composable_scene.main", mainStarted);
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,
                session, turn, dispatch, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_PROJECTION, 0);
        });
        CjguiTraceOwnerPhase(session, "present_composable_scene.dispatch_sync", dispatchStarted);
        cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
            session, turn, dispatch, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_PROJECTION, 0);
        return status;
    }
    uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
    CjguiInternalRendererStatus status = CjguiPresentComposableSceneOnMain(session, outObservation);
    CjguiTraceOwnerPhase(session, "present_composable_scene.main", mainStarted);
    return status;
}

static CjguiInternalRendererStatus CjguiPrepareComposableImageResourceAbiOnMain(
    uint64_t sessionToken, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!outState) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outState = CjguiComposableImageResourceUnrequested;
    CJGuiInternalSession *session = CjguiLookupSession(sessionToken);
    if (!session || session.destroyed || !session.view) {
        return session ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSString *path = resourcePath ? [NSString stringWithUTF8String:resourcePath] : @"";
    NSString *identifier = resourceId ? [NSString stringWithUTF8String:resourceId] : @"";
    if (!path || !identifier) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outState = CjguiPrepareComposableImageResourceOnMain(session, sessionToken, path, identifier,
                                                           resourceVersion, nil, YES, YES, NULL);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_prepare_composable_image_resource(
    uint64_t session, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiPrepareComposableImageResourceAbiOnMain(session, resourcePath, resourceId,
                                                                    resourceVersion, outState);
        });
        return status;
    }
    return CjguiPrepareComposableImageResourceAbiOnMain(session, resourcePath, resourceId, resourceVersion, outState);
}

static CjguiInternalRendererStatus CjguiComposableImageResourceStateOnMain(
    uint64_t sessionToken, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!outState) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outState = CjguiComposableImageResourceUnrequested;
    CJGuiInternalSession *session = CjguiLookupSession(sessionToken);
    if (!session || session.destroyed || !session.view) {
        return session ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSString *path = resourcePath ? [NSString stringWithUTF8String:resourcePath] : @"";
    NSString *identifier = resourceId ? [NSString stringWithUTF8String:resourceId] : @"";
    NSString *cacheKey = CjguiComposableImageCacheKey(path, identifier, resourceVersion, NULL);
    if (!path || !identifier || !cacheKey) {
        *outState = CjguiComposableImageResourceFailed;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(session);
    if (!domain) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    *outState = CjguiImageDomainState(domain, cacheKey);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_composable_image_resource_state(
    uint64_t session, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiComposableImageResourceStateOnMain(session, resourcePath, resourceId,
                                                               resourceVersion, outState);
        });
        return status;
    }
    return CjguiComposableImageResourceStateOnMain(session, resourcePath, resourceId, resourceVersion, outState);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_composable_viewport(uint64_t session, CjguiInternalRendererViewport *outViewport) {
    if (!outViewport) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outViewport = (CjguiInternalRendererViewport){0};
    if (!CjguiIsMainThread()) return CjguiReadViewportSnapshot(session, outViewport);
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    [ctx.view updateDrawableSize];
    CjguiFillViewportSnapshot(ctx, outViewport);
    CjguiPublishViewportSnapshot(ctx);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void CjguiFillDiagnosticDisplayProgress(CJGuiInternalSession *ctx,
    CjguiInternalRendererComposableDisplayProgress *outProgress) {
    outProgress->submittedFrameIndex = ctx.view.frameIndex;
    outProgress->observedMetalCompletionFrameIndex = ctx.observedMetalCompletionFrameIndex;
    outProgress->observedMetalFailureFrameIndex = ctx.observedMetalFailureFrameIndex;
    outProgress->observedMetalGpuDurationMicros = ctx.observedMetalGpuDurationMicros;
    outProgress->overlayDrawnProjectionVersion = ctx.composableSceneOverlay.lastDrawnProjectionVersion;
    outProgress->effectSubmittedSceneVersion = ctx.effectSubmittedSceneVersion;
    outProgress->effectSubmittedFrameIndex = ctx.effectSubmittedFrameIndex;
    outProgress->effectRequestedRadiusPoints = ctx.effectRequestedRadiusPoints;
    outProgress->effectMode = ctx.effectMode;
    outProgress->effectFallbackReason = ctx.effectFallbackReason;
    outProgress->effectCompletion = ctx.effectCompletion;
    outProgress->currentPointWidth = ctx.view.bounds.size.width;
    outProgress->currentPointHeight = ctx.view.bounds.size.height;
    outProgress->currentBackingScale = [ctx.view currentBackingScale];
    outProgress->currentDrawableWidthPixels = (uint32_t)MAX(0.0, ctx.view.metalLayer.drawableSize.width);
    outProgress->currentDrawableHeightPixels = (uint32_t)MAX(0.0, ctx.view.metalLayer.drawableSize.height);
    outProgress->currentGeometryRevision = ctx.resizeVersion;
    if (ctx.view.frameIndex > 0) {
        outProgress->submittedPointWidth = ctx.view.lastSubmittedPointSize.width;
        outProgress->submittedPointHeight = ctx.view.lastSubmittedPointSize.height;
        outProgress->submittedBackingScale = ctx.view.lastSubmittedContentsScale;
        outProgress->submittedDrawableWidthPixels = (uint32_t)ctx.view.lastSubmittedDrawableSize.width;
        outProgress->submittedDrawableHeightPixels = (uint32_t)ctx.view.lastSubmittedDrawableSize.height;
        outProgress->submittedGeometryRevision = ctx.lastSubmittedResizeVersion;
        outProgress->submittedSceneVersion = ctx.lastSubmittedSceneVersion;
    }
}


CjguiInternalRendererStatus
cjgui_internal_renderer_composable_display_progress(
    uint64_t session, CjguiInternalRendererComposableDisplayProgress *outProgress) {
    if (!outProgress) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outProgress, 0, sizeof(*outProgress));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_DISPLAY_PROGRESS, ^{
            status = cjgui_internal_renderer_composable_display_progress(session, outProgress);
        });
        cjgui_internal_renderer_owner_trace_boundary(session, 0,
            CJGUI_OWNER_PHASE_DISPLAY_NATIVE_RETURN, 0, CJGUI_OWNER_PHASE_NATIVE_DISPLAY_PROGRESS,
            0, UINT64_MAX);
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CjguiFillDiagnosticDisplayProgress(ctx, outProgress);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_text_layout(uint64_t session, uint64_t sceneVersion,
    uint32_t nodeIndex, uint64_t nodeId, CjguiInternalRendererDiagnosticTextLayout *outLayout) {
    if (!outLayout) return CJGUI_INTERNAL_RENDERER_INVALID_ARGUMENT;
    *outLayout = (CjguiInternalRendererDiagnosticTextLayout){0};
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeId, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_NODE_GEOMETRY, ^{
            status = cjgui_internal_renderer_diagnostic_text_layout(session, sceneVersion, nodeIndex, nodeId, outLayout);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (sceneVersion != ctx.composableSceneVersion || sceneVersion != ctx.lastSubmittedSceneVersion ||
        !ctx.view.frameIndex) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = ctx.view.composableNodes;
    if (nodeIndex >= nodes.count || nodes[nodeIndex].node.nodeId != nodeId)
        return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    CJGuiInternalComposableSceneNode *node = nodes[nodeIndex];
    if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        node.node.isInteractive || node.node.textOverflow != 1)
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    CjguiReadonlyTextPaintFacts facts = node.readonlyTextPaintFacts;
    if ((!node.textTexture && !node.textTileTextures.count) || !facts.lineCount)
        return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
    *outLayout = (CjguiInternalRendererDiagnosticTextLayout){
        .sceneVersion = sceneVersion, .frameIndex = ctx.view.frameIndex,
        .contentX = NSMinX(facts.contentRect), .contentY = NSMinY(facts.contentRect),
        .contentWidth = NSWidth(facts.contentRect), .contentHeight = NSHeight(facts.contentRect),
        .lineCount = (uint32_t)facts.lineCount, .ellipsized = facts.ellipsized
    };
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_node_geometry(
    uint64_t session, uint32_t nodeIndex, CjguiInternalRendererDiagnosticNodeGeometry *outGeometry) {
    if (!outGeometry) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outGeometry, 0, sizeof(*outGeometry));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeIndex, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_NODE_GEOMETRY, ^{
            status = cjgui_internal_renderer_diagnostic_node_geometry(session, nodeIndex, outGeometry);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view || !ctx.composableSceneOverlay)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = ctx.composableSceneOverlay.nodes;
    if (nodeIndex >= nodes.count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneNode *node = nodes[nodeIndex];
    outGeometry->sceneVersion = ctx.composableSceneVersion;
    outGeometry->frameIndex = ctx.view.frameIndex;
    NSRect output = node.node.effectGroupPresent
        ? CjguiEffectGroupOutputBounds(ctx, nodes, nodeIndex,
            MIN(nodes.count, (NSUInteger)nodeIndex + node.node.effectGroupSubtreeCount))
        : CjguiEffectNodeOutputBounds(ctx, node);
    if (!NSIsEmptyRect(output)) {
        outGeometry->flags |= 1u;
        outGeometry->outputX = NSMinX(output); outGeometry->outputY = NSMinY(output);
        outGeometry->outputWidth = NSWidth(output); outGeometry->outputHeight = NSHeight(output);
    }
    CJGuiInternalComposableEffectTarget *target = node.backdropTarget;
    CGSize drawable = ctx.view.lastSubmittedDrawableSize;
    NSSize points = ctx.view.lastSubmittedPointSize;
    if (target && target.samplePixelWidth && target.samplePixelHeight &&
        drawable.width > 0 && drawable.height > 0 &&
        ctx.effectSubmittedSceneVersion == ctx.composableSceneVersion &&
        ctx.effectSubmittedFrameIndex == ctx.view.frameIndex &&
        ctx.effectMode == CJGUI_INTERNAL_BACKDROP_BLURRED) {
        double sx = points.width / drawable.width, sy = points.height / drawable.height;
        outGeometry->flags |= 2u;
        if (target.lastRedrawnFrameIndex == ctx.view.frameIndex) outGeometry->flags |= 4u;
        outGeometry->sampleX = target.samplePixelX * sx;
        outGeometry->sampleY = target.samplePixelY * sy;
        outGeometry->sampleWidth = target.samplePixelWidth * sx;
        outGeometry->sampleHeight = target.samplePixelHeight * sy;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_effect_observation(uint64_t session, uint32_t enabled) {
    if (enabled > 1) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_effect_observation(session, enabled);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (enabled && !CjguiEffectEnableObservation()) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (enabled && !ctx.effectObservationEnabled)
        ctx.effectObservationBarrierFrame = ctx.view.frameIndex;
    ctx.effectObservationEnabled = enabled != 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_effect_observation(
    uint64_t session, uint64_t scene, uint64_t frame, uint64_t *values, uint32_t capacity) {
    if (!values || capacity < 3) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_effect_observation(session, scene, frame, values, capacity);
        });
        return status;
    }
    memset(values, 0, 3 * sizeof(*values));
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (ctx.composableSceneVersion != scene || ctx.view.frameIndex != frame)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!ctx.effectObservationEnabled) return CJGUI_INTERNAL_RENDERER_OK;
    if ([ctx.submittedTextLedger hasUnfinishedFrameThrough:ctx.effectObservationBarrierFrame])
        return CJGUI_INTERNAL_RENDERER_OK;
    values[0] = 1;
    values[1] = [ctx.view.effectResources observedInFlightBytes];
    values[2] = ctx.view.effectResources.observationCommittedPasses;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_application_image_lifecycle_snapshot(uint64_t *values, uint32_t capacity) {
    if (!values || capacity < 14) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(0, 0, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_RESOURCES, ^{
            status = cjgui_internal_renderer_application_image_lifecycle_snapshot(values, capacity);
        });
        return status;
    }
    memset(values, 0, (capacity >= 16 ? 16 : 14) * sizeof(*values));
    values[0] = 1;
    @autoreleasepool {
        CJGuiInternalComposableImageResourceDomain *domains[4] = {nil};
        NSUInteger domainCount = 0;
        for (NSUInteger i = 0; i < sizeof(gCjguiSessions) / sizeof(gCjguiSessions[0]); ++i) {
            CJGuiInternalSession *ctx = gCjguiSessions[i];
            if (!ctx || ctx.destroyed) continue;
            values[1]++;
            for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes)
                if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && node.imageTexture)
                    values[7]++;
            CJGuiInternalComposableImageResourceDomain *domain = ctx.composableImageDomain;
            if (!domain || domain.destroyed) continue;
            BOOL seen = NO;
            for (NSUInteger j = 0; j < domainCount; ++j) if (domains[j] == domain) seen = YES;
            if (!seen) domains[domainCount++] = domain;
        }
        for (NSUInteger i = 0; i < domainCount; ++i) {
            CJGuiInternalComposableImageResourceDomain *domain = domains[i];
            CjguiImageDomainObservation observed = CjguiImageDomainObserve(domain);
            values[2] += observed.cacheEntries;
            values[3] += observed.cacheBytes;
            values[4] += observed.cacheByteCapacity;
            values[5] += observed.inFlight;
            values[6] += observed.pending;
            values[8] += observed.liveSubscribers;
            values[9] += observed.resourceRecords;
            values[10] += observed.decodeStarts;
            values[11] += observed.subscriberRecords;
            values[12] += observed.liveAllocations;
            values[13] += observed.liveBytes;
        }
        if (capacity >= 16) CjguiEffectReadApplicationObservation(&values[14], &values[15]);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_resources(
    uint64_t session, CjguiInternalRendererDiagnosticResources *outResources) {
    if (!outResources) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outResources, 0, sizeof(*outResources));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_RESOURCES, ^{
            status = cjgui_internal_renderer_diagnostic_resources(session, outResources);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    outResources->sceneVersion = ctx.composableSceneVersion;
    outResources->frameIndex = ctx.view.frameIndex;
    outResources->liveEffectBytes = [ctx.view.effectResources liveBytes];
    outResources->cachedEffectBytes = [ctx.view.effectResources cachedBytes];
    outResources->overlayDrawCount = ctx.diagnosticOverlay ? ctx.diagnosticOverlay.drawCount : 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_diagnostic_timing(uint64_t session, uint32_t enabled) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, enabled, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_TIMING, ^{
            status = cjgui_internal_renderer_set_diagnostic_timing(session, enabled);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    BOOL next = enabled != 0;
    if (ctx.diagnosticTimingEnabled != next) {
        ctx.diagnosticTimingEnabled = next;
        ctx.positionPrepareNanoseconds = 0;
        ctx.positionQueryNanoseconds = 0;
        ctx.positionLineBuildNanoseconds = 0;
        ctx.diagnosticEncodeNanoseconds = 0;
        ctx.diagnosticSubmitNanoseconds = 0;
        ctx.diagnosticRasterNanoseconds = 0;
        ctx.diagnosticUploadNanoseconds = 0;
        ctx.diagnosticReadCount = 0;
        ctx.diagnosticReadNanoseconds = 0;
    }
    CjguiPublishDiagnosticScalarSnapshot(ctx);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_timing(
    uint64_t session, CjguiInternalRendererDiagnosticTiming *outTiming) {
    if (!outTiming) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outTiming, 0, sizeof(*outTiming));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_TIMING, ^{
            status = cjgui_internal_renderer_diagnostic_timing(session, outTiming);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    outTiming->sceneVersion = ctx.composableSceneVersion;
    outTiming->frameIndex = ctx.view.frameIndex;
    outTiming->enabled = ctx.diagnosticTimingEnabled ? 1u : 0u;
    if (!ctx.diagnosticTimingEnabled) return CJGUI_INTERNAL_RENDERER_OK;
    uint64_t started = CjguiDiagnosticMonotonicNanoseconds();
    outTiming->clockAvailable = 1u;
    outTiming->positionPrepareCount = ctx.positionPrepareCount;
    outTiming->positionQueryCount = ctx.positionQueryCount;
    outTiming->positionLineBuildCount = ctx.positionLineBuildCount;
    outTiming->positionCacheHitCount = ctx.positionCacheHitCount;
    outTiming->positionPrepareNanoseconds = ctx.positionPrepareNanoseconds;
    outTiming->positionQueryNanoseconds = ctx.positionQueryNanoseconds;
    outTiming->positionLineBuildNanoseconds = ctx.positionLineBuildNanoseconds;
    outTiming->encodeNanoseconds = ctx.diagnosticEncodeNanoseconds;
    outTiming->submitNanoseconds = ctx.diagnosticSubmitNanoseconds;
    outTiming->rasterNanoseconds = ctx.diagnosticRasterNanoseconds;
    outTiming->uploadNanoseconds = ctx.diagnosticUploadNanoseconds;
    ctx.diagnosticReadCount = CjguiSaturatingAddU64(ctx.diagnosticReadCount, 1);
    uint64_t elapsed = CjguiDiagnosticMonotonicNanoseconds() - started;
    ctx.diagnosticReadNanoseconds = CjguiSaturatingAddU64(ctx.diagnosticReadNanoseconds, elapsed);
    outTiming->readCount = ctx.diagnosticReadCount;
    outTiming->readNanoseconds = ctx.diagnosticReadNanoseconds;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_workload(
    uint64_t session, CjguiInternalRendererDiagnosticWorkload *outWorkload) {
    if (!outWorkload) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outWorkload, 0, sizeof(*outWorkload));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_WORKLOAD, ^{
            status = cjgui_internal_renderer_diagnostic_workload(session, outWorkload);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    outWorkload->sceneVersion = ctx.composableSceneVersion;
    outWorkload->frameIndex = ctx.view.frameIndex;
    outWorkload->nodeWriteCount = ctx.composableSceneNodeUpdateCount;
    outWorkload->nodeCloneCount = ctx.composableSceneCloneCount;
    outWorkload->nodeAllocationCount = ctx.composableSceneNodeAllocationCount;
    outWorkload->textLayoutPreparationCount = ctx.composableTextLayoutPreparationCount;
    outWorkload->imageDecodeStartCount = ctx.composableImageDecodeStartCount;
    outWorkload->textRasterCount = ctx.view.textRasterCount;
    outWorkload->textRasterBytes = ctx.view.textRasterBytes;
    outWorkload->textRasterMicros = ctx.view.textRasterMicros;
    outWorkload->textUploadCount = ctx.view.textUploadCount;
    outWorkload->textUploadBytes = ctx.view.textUploadBytes;
    outWorkload->textUploadMicros = ctx.view.textUploadMicros;
    outWorkload->textCandidatePeakBytes = ctx.composableTextCandidatePeakBytes;
    // Current-holding bytes that a later refresh can reuse: the accepted
    // scene's text textures and resident vector vertex buffers plus the shared
    // image texture cache. This is a read-only sum over the accepted node
    // array, not a new retained copy.
    uint64_t reusableBytes = 0;
    uint64_t textLiveBytes = 0;
    for (CJGuiInternalComposableSceneNode *node in ctx.view.composableNodes) {
        uint64_t bytes = node.textTextureByteCount;
        textLiveBytes = bytes > UINT64_MAX - textLiveBytes ? UINT64_MAX : textLiveBytes + bytes;
        uint64_t vectorBytes = node.vectorAsset.vertexByteCount;
        bytes = vectorBytes > UINT64_MAX - bytes ? UINT64_MAX : bytes + vectorBytes;
        reusableBytes = bytes > UINT64_MAX - reusableBytes ? UINT64_MAX : reusableBytes + bytes;
    }
    outWorkload->textTextureLiveBytes = textLiveBytes;
    CJGuiInternalComposableImageResourceDomain *domain = ctx.composableImageDomain;
    if (domain && !domain.destroyed) {
        uint64_t bytes = CjguiImageDomainCacheBytes(domain);
        reusableBytes = bytes > UINT64_MAX - reusableBytes ? UINT64_MAX : reusableBytes + bytes;
    }
    outWorkload->reusableResourceBytes = reusableBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_diagnostic_overlay(
    uint64_t session, uint32_t flags, uint64_t selectedNodeId, uint8_t hasSelection) {
    if (flags & ~15u) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_diagnostic_overlay(session, flags, selectedNodeId, hasSelection);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view || !ctx.composableSceneOverlay)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalDiagnosticOverlay *overlay = ctx.diagnosticOverlay;
    if (!flags) {
        if (overlay) { overlay.flags = 0; overlay.hasSelection = NO; overlay.hidden = YES; }
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (!overlay) {
        overlay = [[CJGuiInternalDiagnosticOverlay alloc] initWithFrame:ctx.view.bounds session:ctx];
        if (!overlay) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        [ctx.view addSubview:overlay positioned:NSWindowAbove relativeTo:ctx.composableSceneOverlay];
        ctx.diagnosticOverlay = overlay;
    }
    if (overlay.flags == flags && overlay.hasSelection == (hasSelection != 0) &&
        overlay.selectedNodeId == selectedNodeId && !overlay.hidden) return CJGUI_INTERNAL_RENDERER_OK;
    overlay.flags = flags; overlay.hasSelection = hasSelection != 0;
    overlay.selectedNodeId = selectedNodeId; overlay.hidden = NO;
    [overlay setNeedsDisplay:YES];
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiMeasureComposableTextOnMain(
    uint64_t session, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t maximumWidth, CjguiInternalRendererTextMeasurement *outMeasurement,
    double letterSpacing, double lineHeightPoints) {
    if (!outMeasurement) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outMeasurement, 0, sizeof(*outMeasurement));
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (ctx.forcedComposableMeasurementFailures > 0) {
        ctx.forcedComposableMeasurementFailures -= 1;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (!CjguiComposableTextWithinLayoutBudget(text))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    if (ctx.composableTextMeasurementCount < UINT32_MAX) ctx.composableTextMeasurementCount += 1;
    NSFont *font = CjguiComposableFontForStyle(fontSize, fontWeight, fontFamily);
    if (!font) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSString *value = text ? [NSString stringWithUTF8String:text] : @"";
    if (!value) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    // Composable prose wraps by word: character wrapping split an English word
    // across two lines ("tre" / "e"). CJK still breaks per character because the
    // line breaker treats each ideograph as a break opportunity.
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    NSMutableDictionary *attributes = [@{ NSFontAttributeName: font, NSParagraphStyleAttributeName: paragraph } mutableCopy];
    CjguiApplyComposableTypography(attributes, letterSpacing, lineHeightPoints);
    if (CjguiComposableLetterSpacing(letterSpacing) != 0.0 || CjguiComposableLineHeight(lineHeightPoints) > 0.0) {
        paragraph.lineBreakStrategy = NSLineBreakStrategyPushOut;
        attributes[NSParagraphStyleAttributeName] = paragraph;
        CjguiApplyComposableTypography(attributes, letterSpacing, lineHeightPoints);
        CjguiComposableTextMetrics measured = CjguiMeasureComposableTypography(value, attributes, font,
            maximumWidth, lineHeightPoints);
        outMeasurement->width = (uint32_t)MIN(UINT32_MAX, MAX(0.0, ceil(measured.width)));
        outMeasurement->height = (uint32_t)MIN(UINT32_MAX, MAX(1.0, ceil(measured.height)));
        outMeasurement->lineHeight = (uint32_t)MIN(UINT32_MAX, MAX(1.0, ceil(measured.lineHeight)));
        outMeasurement->baseline = (uint32_t)MIN(UINT32_MAX, MAX(0.0, ceil(measured.baseline)));
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    CGFloat constrainedWidth = maximumWidth > 0 ? (CGFloat)maximumWidth : CGFLOAT_MAX / 4.0;
    NSRect bounds = [value boundingRectWithSize:NSMakeSize(constrainedWidth, CGFLOAT_MAX / 4.0)
                                        options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                     attributes:attributes];
    CGFloat lineHeight = MAX(1.0, font.ascender - font.descender + font.leading);
    CGFloat height = MAX(lineHeight, ceil(bounds.size.height));
    outMeasurement->width = (uint32_t)MIN(UINT32_MAX, MAX(0.0, ceil(bounds.size.width)));
    outMeasurement->height = (uint32_t)MIN(UINT32_MAX, height);
    outMeasurement->lineHeight = (uint32_t)MIN(UINT32_MAX, ceil(lineHeight));
    outMeasurement->baseline = (uint32_t)MIN(UINT32_MAX, MAX(0.0, ceil(font.ascender)));
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Install the style runs of one scene node. `encoded` is
// "start:end:fontSize:weight:family:r:g:b:a;..." in display byte offsets.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_text_runs(uint64_t session, uint64_t nodeId, const char *encoded);

// Read-only hit test for a composable text node.
//
// The caller passes a point in scene coordinates and receives the UTF-8 byte
// offset into the node's display text plus a caret affinity. Geometry comes from
// a temporary TextKit layout of the SAME attributed string the raster path
// draws, so a hit and a painted glyph cannot disagree about where a character is.
CjguiInternalRendererStatus
cjgui_internal_renderer_hit_test_composable_text(uint64_t session, uint64_t nodeId,
                                                 double x, double y,
                                                 uint64_t expectedSceneVersion,
                                                 uint32_t *outByteOffset, uint32_t *outAffinity) {
    if (!outByteOffset || !outAffinity) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t m[8]; double r[4];
    CjguiInternalRendererStatus st=cjgui_internal_renderer_text_position_v1(session,nodeId,
        expectedSceneVersion,1,0,2,0,0,0,x,y,m,r);
    *outByteOffset=(uint32_t)m[2]; *outAffinity=(uint32_t)m[3]; return st;
}

// Whether this window is the key/main window and whether the app is active. A
// synthetic-pointer test that cannot observe this is guessing.
// The accepted rect of one scene node. A caller that sees clipped text needs the
// layout's own numbers instead of guessing from pixels.
CjguiInternalRendererStatus
cjgui_internal_renderer_node_rect(uint64_t session, uint64_t nodeId,
                                  int64_t *outX, int64_t *outY, int64_t *outWidth, int64_t *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
        if (node.node.nodeId == nodeId) {
            *outX = (int64_t)node.node.x;
            *outY = (int64_t)node.node.y;
            *outWidth = (int64_t)node.node.width;
            *outHeight = (int64_t)node.node.height;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
    }
    return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
}

