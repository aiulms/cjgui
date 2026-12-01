// Main-thread capture of the values consumed by the session snapshot owner.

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
    CjguiStoreWindowBackgroundSnapshot(index, session.sessionGeneration, &value);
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
    CjguiDiagnosticScalarValues value = {0};
    CjguiFillDiagnosticDisplayProgress(ctx, &value.progress);
    value.workload.sceneVersion = ctx.composableSceneVersion;
    value.workload.frameIndex = ctx.view.frameIndex;
    value.workload.nodeWriteCount = ctx.composableSceneNodeUpdateCount;
    value.workload.nodeCloneCount = ctx.composableSceneCloneCount;
    value.workload.nodeAllocationCount = ctx.composableSceneNodeAllocationCount;
    value.workload.textLayoutPreparationCount = ctx.composableTextLayoutPreparationCount;
    value.workload.imageDecodeStartCount = ctx.composableImageDecodeStartCount;
    value.workload.textRasterCount = ctx.view.textRasterCount;
    value.workload.textRasterBytes = ctx.view.textRasterBytes;
    value.workload.textUploadCount = ctx.view.textUploadCount;
    value.workload.textUploadBytes = ctx.view.textUploadBytes;
    value.workload.textCandidatePeakBytes = ctx.composableTextCandidatePeakBytes;

    // These two byte totals require traversing nodes/caches in the fresh
    // diagnostic getter. They are explicitly unavailable in the scalar API.
    value.workload.reusableResourceBytes = UINT64_MAX;
    value.workload.textTextureLiveBytes = UINT64_MAX;
    value.timing.sceneVersion = ctx.composableSceneVersion;
    value.timing.frameIndex = ctx.view.frameIndex;
    value.timing.enabled = ctx.diagnosticTimingEnabled ? 1u : 0u;
    value.timing.clockAvailable = ctx.diagnosticTimingEnabled ? 1u : 0u;
    value.timing.positionPrepareCount = ctx.positionPrepareCount;
    value.timing.positionQueryCount = ctx.positionQueryCount;
    value.timing.positionLineBuildCount = ctx.positionLineBuildCount;
    value.timing.positionCacheHitCount = ctx.positionCacheHitCount;
    value.timing.positionPrepareNanoseconds = ctx.positionPrepareNanoseconds;
    value.timing.positionQueryNanoseconds = ctx.positionQueryNanoseconds;
    value.timing.positionLineBuildNanoseconds = ctx.positionLineBuildNanoseconds;
    value.timing.encodeNanoseconds = ctx.diagnosticEncodeNanoseconds;
    value.timing.submitNanoseconds = ctx.diagnosticSubmitNanoseconds;
    value.timing.rasterNanoseconds = ctx.diagnosticRasterNanoseconds;
    value.timing.uploadNanoseconds = ctx.diagnosticUploadNanoseconds;
    value.timing.readCount = ctx.diagnosticReadCount;
    value.timing.readNanoseconds = ctx.diagnosticReadNanoseconds;

    CjguiStoreDiagnosticScalarSnapshot(index, ctx.sessionGeneration, &value);
    cjgui_internal_renderer_owner_trace_boundary(ctx.rendererSessionToken, 0,
        CJGUI_OWNER_PHASE_DIAGNOSTIC_PUBLISH_END, 0, 0, 0, UINT64_MAX);
}

static void CjguiPublishViewportSnapshot(CJGuiInternalSession *session) {
    if (!CjguiIsMainThread() || !session || session.destroyed || session.closeRequested ||
        !session.view || !session.rendererSessionToken ||
        session.rendererSessionToken > kCjguiSessionCapacity || !session.sessionGeneration) return;
    NSUInteger index = (NSUInteger)(session.rendererSessionToken - 1);
    CjguiInternalRendererViewport value = {0};
    CjguiFillViewportSnapshot(session, &value);
    const BOOL hasSystemWindow = session.window != nil;
    uint64_t systemWindowWords[CjguiSystemWindowSnapshotWordCount] = {0};
    if(session.window) {
        uint64_t *w = systemWindowWords;
        NSSize points=session.window.contentView.bounds.size;CGSize pixels=session.view.metalLayer.drawableSize;
        w[0]=(session.window.styleMask&NSWindowStyleMaskFullScreen)!=0;
        w[1]=session.fullScreenTransition;w[2]=session.windowStateRevision;
        w[3]=session.window.isMiniaturized;w[4]=session.window.isVisible;
        w[5]=(uint64_t)fmax(0,round(points.width));w[6]=(uint64_t)fmax(0,round(points.height));
        w[7]=session.fullScreenLastFailure;w[8]=session.sessionGeneration;
        w[9]=(uint64_t)fmax(0,round(pixels.width));w[10]=(uint64_t)fmax(0,round(pixels.height));
    }
    CjguiStoreViewportSnapshot(index, session.sessionGeneration, &value,
        hasSystemWindow ? systemWindowWords : NULL);
    CjguiPublishDiagnosticScalarSnapshot(session);
}
