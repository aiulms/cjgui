// Generation-fenced window, viewport and diagnostic scalar publication.

static void CjguiFillWindowBackgroundSnapshot(CJGuiInternalSession *session,
    CjguiInternalRendererWindowBackgroundSnapshot *outSnapshot) {
    if (!outSnapshot) return;
    *outSnapshot = (CjguiInternalRendererWindowBackgroundSnapshot){0};
    if (!session || session.destroyed) return;
    outSnapshot->acceptedSceneVersion = session.windowBackgroundAcceptedSceneVersion;
    outSnapshot->frameIndex = session.view ? session.view.frameIndex : 0;
    outSnapshot->requestRevision = session.windowBackgroundRequestRevision;
    outSnapshot->environmentRevision = session.windowBackgroundEnvironmentRevision;
    outSnapshot->observationRevision = session.windowBackgroundObservationRevision;
    outSnapshot->requestedMode = session.windowBackgroundRequestedMode;
    outSnapshot->backend = session.windowBackgroundBackend;
    outSnapshot->actualMode = session.windowBackgroundActualMode;
    outSnapshot->fallbackReason = session.windowBackgroundFallbackReason;
    outSnapshot->completion = session.windowBackgroundCompletion;
    outSnapshot->reduceTransparency = session.windowBackgroundReduceTransparency ? 1u : 0u;
    outSnapshot->windowActive = session.windowBackgroundWindowActive ? 1u : 0u;
    outSnapshot->colorScheme = session.windowBackgroundColorScheme;
}

static void CjguiPublishWindowBackgroundSnapshot(CJGuiInternalSession *session) {
    if (!CjguiIsMainThread() || !session || session.destroyed ||
        session.closeRequested ||
        !session.rendererSessionToken || session.rendererSessionToken > kCjguiSessionCapacity ||
        !session.sessionGeneration) return;
    NSUInteger index = (NSUInteger)(session.rendererSessionToken - 1);
    CjguiInternalRendererWindowBackgroundSnapshot value = {0};
    CjguiFillWindowBackgroundSnapshot(session, &value);
    pthread_mutex_lock(&gCjguiWindowBackgroundSnapshotLock);
    uint64_t liveGeneration = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],
        memory_order_acquire);
    if (liveGeneration == session.sessionGeneration) {
        gCjguiWindowBackgroundSnapshots[index] = (CjguiWindowBackgroundSnapshotEntry){
            .sessionGeneration = session.sessionGeneration,
            .valid = YES,
            .value = value,
        };
    }
    pthread_mutex_unlock(&gCjguiWindowBackgroundSnapshotLock);
}

static void CjguiClearWindowBackgroundSnapshotForSlot(NSUInteger index,
    uint64_t expectedGeneration) {
    if (index >= kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiWindowBackgroundSnapshotLock);
    CjguiWindowBackgroundSnapshotEntry *entry = &gCjguiWindowBackgroundSnapshots[index];
    if (!expectedGeneration || !entry->sessionGeneration ||
        entry->sessionGeneration == expectedGeneration) {
        *entry = (CjguiWindowBackgroundSnapshotEntry){0};
    }
    pthread_mutex_unlock(&gCjguiWindowBackgroundSnapshotLock);
}

static CjguiInternalRendererStatus CjguiReadWindowBackgroundSnapshot(uint64_t session,
    CjguiInternalRendererWindowBackgroundSnapshot *outSnapshot) {
    if (!outSnapshot) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSnapshot = (CjguiInternalRendererWindowBackgroundSnapshot){0};
    if (!session || session > kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiWindowBackgroundSnapshotLock);
    uint64_t liveGeneration = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],
        memory_order_acquire);
    CjguiWindowBackgroundSnapshotEntry entry = gCjguiWindowBackgroundSnapshots[index];
    if (entry.sessionGeneration != liveGeneration) {
        // The generation is read under this same lock: a stale reader cannot
        // erase a replacement session's already-published snapshot.
        gCjguiWindowBackgroundSnapshots[index] = (CjguiWindowBackgroundSnapshotEntry){0};
    }
    pthread_mutex_unlock(&gCjguiWindowBackgroundSnapshotLock);
    if (!liveGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!entry.valid || entry.sessionGeneration != liveGeneration)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t liveAfter = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],
        memory_order_acquire);
    if (liveAfter != liveGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outSnapshot = entry.value;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void CjguiFillViewportSnapshot(CJGuiInternalSession *session,
    CjguiInternalRendererViewport *outViewport) {
    if (!outViewport) return;
    *outViewport = (CjguiInternalRendererViewport){0};
    if (!session || session.destroyed || !session.view) return;
    outViewport->width = (uint32_t)MAX(0.0, session.view.bounds.size.width);
    outViewport->height = (uint32_t)MAX(0.0, session.view.bounds.size.height);
    outViewport->resizeVersion = session.resizeVersion;
    outViewport->resourceCompletionVersion = session.composableImageResourceCompletionVersion;
}


static void CjguiPublishDiagnosticScalarSnapshot(CJGuiInternalSession *ctx) {
    if (!CjguiIsMainThread() || !ctx || ctx.destroyed || ctx.closeRequested ||
        !ctx.view || !ctx.composableSceneOverlay || !ctx.rendererSessionToken ||
        ctx.rendererSessionToken > kCjguiSessionCapacity || !ctx.sessionGeneration) return;
    cjgui_internal_renderer_owner_trace_boundary(ctx.rendererSessionToken, 0,
        CJGUI_OWNER_PHASE_DIAGNOSTIC_PUBLISH_BEGIN, 0, 0, 0, UINT64_MAX);
    NSUInteger index = (NSUInteger)(ctx.rendererSessionToken - 1);
    CjguiDiagnosticScalarSnapshotEntry entry = {.sessionGeneration = ctx.sessionGeneration, .valid = YES};
    CjguiFillDiagnosticDisplayProgress(ctx, &entry.progress);
    entry.workload.sceneVersion = ctx.composableSceneVersion;
    entry.workload.frameIndex = ctx.view.frameIndex;
    entry.workload.nodeWriteCount = ctx.composableSceneNodeUpdateCount;
    entry.workload.nodeCloneCount = ctx.composableSceneCloneCount;
    entry.workload.nodeAllocationCount = ctx.composableSceneNodeAllocationCount;
    entry.workload.textLayoutPreparationCount = ctx.composableTextLayoutPreparationCount;
    entry.workload.imageDecodeStartCount = ctx.composableImageDecodeStartCount;
    entry.workload.textRasterCount = ctx.view.textRasterCount;
    entry.workload.textRasterBytes = ctx.view.textRasterBytes;
    entry.workload.textUploadCount = ctx.view.textUploadCount;
    entry.workload.textUploadBytes = ctx.view.textUploadBytes;
    entry.workload.textCandidatePeakBytes = ctx.composableTextCandidatePeakBytes;

    // These two byte totals require traversing nodes/caches in the fresh
    // diagnostic getter. They are explicitly unavailable in the scalar API.
    entry.workload.reusableResourceBytes = UINT64_MAX;
    entry.workload.textTextureLiveBytes = UINT64_MAX;
    entry.timing.sceneVersion = ctx.composableSceneVersion;
    entry.timing.frameIndex = ctx.view.frameIndex;
    entry.timing.enabled = ctx.diagnosticTimingEnabled ? 1u : 0u;
    entry.timing.clockAvailable = ctx.diagnosticTimingEnabled ? 1u : 0u;
    entry.timing.positionPrepareCount = ctx.positionPrepareCount;
    entry.timing.positionQueryCount = ctx.positionQueryCount;
    entry.timing.positionLineBuildCount = ctx.positionLineBuildCount;
    entry.timing.positionCacheHitCount = ctx.positionCacheHitCount;
    entry.timing.positionPrepareNanoseconds = ctx.positionPrepareNanoseconds;
    entry.timing.positionQueryNanoseconds = ctx.positionQueryNanoseconds;
    entry.timing.positionLineBuildNanoseconds = ctx.positionLineBuildNanoseconds;
    entry.timing.encodeNanoseconds = ctx.diagnosticEncodeNanoseconds;
    entry.timing.submitNanoseconds = ctx.diagnosticSubmitNanoseconds;
    entry.timing.rasterNanoseconds = ctx.diagnosticRasterNanoseconds;
    entry.timing.uploadNanoseconds = ctx.diagnosticUploadNanoseconds;
    entry.timing.readCount = ctx.diagnosticReadCount;
    entry.timing.readNanoseconds = ctx.diagnosticReadNanoseconds;

    pthread_mutex_lock(&gCjguiDiagnosticScalarSnapshotLock);
    uint64_t live = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire);
    if (live == entry.sessionGeneration) gCjguiDiagnosticScalarSnapshots[index] = entry;
    pthread_mutex_unlock(&gCjguiDiagnosticScalarSnapshotLock);
    cjgui_internal_renderer_owner_trace_boundary(ctx.rendererSessionToken, 0,
        CJGUI_OWNER_PHASE_DIAGNOSTIC_PUBLISH_END, 0, 0, 0, UINT64_MAX);
}

static void CjguiClearDiagnosticScalarSnapshot(NSUInteger index, uint64_t expectedGeneration) {
    if (index >= kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiDiagnosticScalarSnapshotLock);
    CjguiDiagnosticScalarSnapshotEntry *entry = &gCjguiDiagnosticScalarSnapshots[index];
    if (!expectedGeneration || !entry->sessionGeneration || entry->sessionGeneration == expectedGeneration)
        *entry = (CjguiDiagnosticScalarSnapshotEntry){0};
    pthread_mutex_unlock(&gCjguiDiagnosticScalarSnapshotLock);
}

static CjguiInternalRendererStatus CjguiReadDiagnosticScalarSnapshot(uint64_t session,
    uint64_t expectedGeneration, uint64_t expectedSceneVersion,
    CjguiInternalRendererComposableDisplayProgress *outProgress,
    CjguiInternalRendererDiagnosticWorkload *outWorkload,
    CjguiInternalRendererDiagnosticTiming *outTiming) {
    if (!outProgress || !outWorkload || !outTiming) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outProgress = (CjguiInternalRendererComposableDisplayProgress){0};
    *outWorkload = (CjguiInternalRendererDiagnosticWorkload){0};
    *outTiming = (CjguiInternalRendererDiagnosticTiming){0};
    if (!session || session > kCjguiSessionCapacity || !expectedGeneration)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiDiagnosticScalarSnapshotLock);
    uint64_t live = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire);
    CjguiDiagnosticScalarSnapshotEntry entry = gCjguiDiagnosticScalarSnapshots[index];
    // Only clear a genuinely old entry, never a replacement generation.
    if (entry.sessionGeneration != live) gCjguiDiagnosticScalarSnapshots[index] = (CjguiDiagnosticScalarSnapshotEntry){0};
    pthread_mutex_unlock(&gCjguiDiagnosticScalarSnapshotLock);
    if (!live || live != expectedGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!entry.valid || entry.sessionGeneration != live) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (entry.workload.sceneVersion != expectedSceneVersion || entry.timing.sceneVersion != expectedSceneVersion)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (entry.workload.frameIndex != entry.progress.submittedFrameIndex ||
        entry.timing.frameIndex != entry.progress.submittedFrameIndex)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire) != live)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outProgress = entry.progress; *outWorkload = entry.workload; *outTiming = entry.timing;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Pure observation of the last published state, not an ACK/freshness gate.
CjguiInternalRendererStatus cjgui_internal_renderer_diagnostic_scalar_snapshot(
    uint64_t session, uint64_t expectedGeneration, uint64_t expectedSceneVersion,
    CjguiInternalRendererComposableDisplayProgress *outProgress,
    CjguiInternalRendererDiagnosticWorkload *outWorkload,
    CjguiInternalRendererDiagnosticTiming *outTiming) {
    cjgui_internal_renderer_owner_trace_boundary(session, 0,
        CJGUI_OWNER_PHASE_DIAGNOSTIC_SCALAR_READ_BEGIN, 0, 0, 0, UINT64_MAX);
    CjguiInternalRendererStatus status = CjguiReadDiagnosticScalarSnapshot(session,
        expectedGeneration, expectedSceneVersion, outProgress, outWorkload, outTiming);
    cjgui_internal_renderer_owner_trace_boundary(session, 0,
        CJGUI_OWNER_PHASE_DIAGNOSTIC_SCALAR_READ_END, 0, 0, 0, UINT64_MAX);
    return status;
}

static void CjguiPublishViewportSnapshot(CJGuiInternalSession *session) {
    if (!CjguiIsMainThread() || !session || session.destroyed || session.closeRequested ||
        !session.view || !session.rendererSessionToken ||
        session.rendererSessionToken > kCjguiSessionCapacity || !session.sessionGeneration) return;
    NSUInteger index = (NSUInteger)(session.rendererSessionToken - 1);
    CjguiInternalRendererViewport value = {0};
    CjguiFillViewportSnapshot(session, &value);
    CjguiViewportSnapshotEntry published={.sessionGeneration=session.sessionGeneration,
        .valid=YES,.value=value,.systemWindowValid=session.window!=nil};
    if(session.window) {
        uint64_t *w=published.systemWindowWords;
        NSSize points=session.window.contentView.bounds.size;CGSize pixels=session.view.metalLayer.drawableSize;
        w[0]=(session.window.styleMask&NSWindowStyleMaskFullScreen)!=0;
        w[1]=session.fullScreenTransition;w[2]=session.windowStateRevision;
        w[3]=session.window.isMiniaturized;w[4]=session.window.isVisible;
        w[5]=(uint64_t)fmax(0,round(points.width));w[6]=(uint64_t)fmax(0,round(points.height));
        w[7]=session.fullScreenLastFailure;w[8]=session.sessionGeneration;
        w[9]=(uint64_t)fmax(0,round(pixels.width));w[10]=(uint64_t)fmax(0,round(pixels.height));
    }
    pthread_mutex_lock(&gCjguiViewportSnapshotLock);
    uint64_t liveGeneration = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],
        memory_order_acquire);
    if (liveGeneration == session.sessionGeneration) {
        gCjguiViewportSnapshots[index] = published;
    }
    pthread_mutex_unlock(&gCjguiViewportSnapshotLock);
    CjguiPublishDiagnosticScalarSnapshot(session);
}

static void CjguiClearViewportSnapshotForSlot(NSUInteger index, uint64_t expectedGeneration) {
    if (index >= kCjguiSessionCapacity) return;
    CjguiClearDiagnosticScalarSnapshot(index, expectedGeneration);
    pthread_mutex_lock(&gCjguiViewportSnapshotLock);
    CjguiViewportSnapshotEntry *entry = &gCjguiViewportSnapshots[index];
    if (!expectedGeneration || !entry->sessionGeneration ||
        entry->sessionGeneration == expectedGeneration) {
        *entry = (CjguiViewportSnapshotEntry){0};
    }
    pthread_mutex_unlock(&gCjguiViewportSnapshotLock);
}

static CjguiInternalRendererStatus CjguiReadViewportSnapshot(uint64_t session,
    CjguiInternalRendererViewport *outViewport) {
    if (!outViewport) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outViewport = (CjguiInternalRendererViewport){0};
    if (!session || session > kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiViewportSnapshotLock);
    uint64_t liveGeneration = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],
        memory_order_acquire);
    CjguiViewportSnapshotEntry entry = gCjguiViewportSnapshots[index];
    if (entry.sessionGeneration != liveGeneration) {
        // The slot and cache share this lock so an old reader cannot erase a
        // snapshot already published for a replacement renderer generation.
        gCjguiViewportSnapshots[index] = (CjguiViewportSnapshotEntry){0};
    }
    pthread_mutex_unlock(&gCjguiViewportSnapshotLock);
    if (!liveGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!entry.valid || entry.sessionGeneration != liveGeneration)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire) !=
        liveGeneration) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outViewport = entry.value;
    return CJGUI_INTERNAL_RENDERER_OK;
}
