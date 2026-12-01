// Test-only entry points into the same renderer and input implementations.

#ifdef CJGUI_INTERNAL_TESTING
// Test-only seams. They intentionally drive the same production overlay and
// NSTextView delegate used by an ordinary window, but are not part of the
// shipped renderer ABI.
uint64_t cjgui_internal_renderer_test_sole_live_session_token(void) {
    __block uint64_t token = 0;
    __block NSUInteger liveCount = 0;
    CjguiTestHookOnMainThread(^{
        for (NSUInteger index = 0; index < kCjguiSessionCapacity; index++) {
            CJGuiInternalSession *session = gCjguiSessions[index];
            if (!session || session.destroyed) continue;
            liveCount += 1;
            token = session.rendererSessionToken;
        }
    });
    return liveCount == 1 ? token : 0;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_image_launch_gate(uint64_t session, uint8_t held) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_set_composable_image_launch_gate(session, held);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    ctx.testComposableImageLaunchGateHeld = held != 0;
    if (!ctx.testComposableImageLaunchGateHeld) {
        CjguiStartNextComposableImageLoads(CjguiComposableImageDomainForSession(ctx));
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_image_pipeline_stats(
    uint64_t session, uint64_t *outPathResolveMicros, uint64_t *outCacheHitCount,
    uint64_t *outAsyncLaunchCount, uint64_t *outAsyncTotalMicros,
    uint32_t *outPeakInFlight, uint32_t *outPeakPending,
    uint64_t *outCacheBytes, uint64_t *outResourceCompletionVersion) {
    if (!outPathResolveMicros || !outCacheHitCount || !outAsyncLaunchCount || !outAsyncTotalMicros ||
        !outPeakInFlight || !outPeakPending || !outCacheBytes || !outResourceCompletionVersion) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outPathResolveMicros = 0; *outCacheHitCount = 0; *outAsyncLaunchCount = 0; *outAsyncTotalMicros = 0;
    *outPeakInFlight = 0; *outPeakPending = 0; *outCacheBytes = 0; *outResourceCompletionVersion = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(ctx);
    if (!domain) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    uint64_t cacheBytes = 0;
    for (id<MTLTexture> texture in domain.textureCache.allValues) {
        NSUInteger bytes = CjguiComposableImageTextureBytes(texture);
        cacheBytes = bytes > UINT64_MAX - cacheBytes ? UINT64_MAX : cacheBytes + bytes;
    }
    *outPathResolveMicros = domain.testPathResolveMicros;
    *outCacheHitCount = domain.testCacheHitCount;
    *outAsyncLaunchCount = domain.testActualLoadCount;
    *outAsyncTotalMicros = domain.testAsyncTotalMicros;
    *outPeakInFlight = domain.testPeakInFlight;
    *outPeakPending = domain.testPeakPending;
    *outCacheBytes = cacheBytes;
    *outResourceCompletionVersion = ctx.composableImageResourceCompletionVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_image_stats(uint64_t session, uint32_t *outLoadedTextureCount,
                                                    uint32_t *outCacheEntryCount, uint32_t *outDecodeCount) {
    if (!outLoadedTextureCount || !outCacheEntryCount || !outDecodeCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outLoadedTextureCount = 0; *outCacheEntryCount = 0; *outDecodeCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(ctx);
    if (!domain) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    uint32_t loaded = 0;
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && node.imageTexture) loaded += 1;
    }
    *outLoadedTextureCount = loaded;
    *outCacheEntryCount = (uint32_t)MIN(UINT32_MAX, domain.textureCache.count);
    *outDecodeCount = ctx.composableImageDecodeCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_image_decode_start_count(
    uint64_t session, uint64_t *outSessionStarts, uint64_t *outDomainStarts) {
    if (!outSessionStarts || !outDomainStarts) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSessionStarts = 0; *outDomainStarts = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(ctx);
    if (!domain) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    *outSessionStarts = ctx.composableImageDecodeStartCount;
    *outDomainStarts = domain.imageDecodeStartCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_application_image_domain_stats(
    uint64_t session, uint32_t *outReusableCacheEntries, uint64_t *outReusableCacheBytes,
    uint32_t *outInFlight, uint32_t *outPending, uint64_t *outActualLoadCount,
    uint64_t *outActualDecodeCount, uint32_t *outCommittedTextureRefs,
    uint32_t *outSubscriberCount, uint32_t *outActiveSessionCount,
    uint32_t *outResourceRecordCount) {
    if (!outReusableCacheEntries || !outReusableCacheBytes || !outInFlight || !outPending ||
        !outActualLoadCount || !outActualDecodeCount || !outCommittedTextureRefs ||
        !outSubscriberCount || !outActiveSessionCount || !outResourceRecordCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outReusableCacheEntries = 0; *outReusableCacheBytes = 0; *outInFlight = 0; *outPending = 0;
    *outActualLoadCount = 0; *outActualDecodeCount = 0; *outCommittedTextureRefs = 0;
    *outSubscriberCount = 0; *outActiveSessionCount = 0; *outResourceRecordCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(ctx);
    if (!ctx || !domain) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    uint64_t cacheBytes = 0;
    for (id<MTLTexture> texture in domain.textureCache.allValues) {
        NSUInteger bytes = CjguiComposableImageTextureBytes(texture);
        cacheBytes = bytes > UINT64_MAX - cacheBytes ? UINT64_MAX : cacheBytes + bytes;
    }
    uint32_t committedRefs = 0;
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && node.imageTexture) {
            committedRefs = committedRefs == UINT32_MAX ? UINT32_MAX : committedRefs + 1;
        }
    }
    uint32_t subscribers = 0;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        for (NSInteger index = (NSInteger)resource.subscribers.count - 1; index >= 0; index--) {
            CJGuiInternalComposableImageSubscription *subscriber = resource.subscribers[(NSUInteger)index];
            CJGuiInternalSession *live = CjguiLookupSession(subscriber.sessionToken);
            if (!live || live.destroyed || live.composableImageDomain != domain ||
                live.sessionGeneration != subscriber.sessionGeneration) {
                [resource.subscribers removeObjectAtIndex:(NSUInteger)index];
            } else if (subscribers < UINT32_MAX) {
                subscribers += 1;
            }
        }
    }
    *outReusableCacheEntries = (uint32_t)MIN(UINT32_MAX, domain.textureCache.count);
    *outReusableCacheBytes = cacheBytes;
    *outInFlight = (uint32_t)MIN(UINT32_MAX, domain.loaders.count);
    *outPending = (uint32_t)MIN(UINT32_MAX, domain.pendingKeys.count);
    *outActualLoadCount = domain.testActualLoadCount;
    *outActualDecodeCount = domain.testActualDecodeCount;
    *outCommittedTextureRefs = committedRefs;
    *outSubscriberCount = subscribers;
    *outActiveSessionCount = (uint32_t)MIN(UINT32_MAX, domain.sessionCount);
    *outResourceRecordCount = (uint32_t)MIN(UINT32_MAX, domain.resources.count);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_scene_update_stats(uint64_t session, uint32_t *outCommittedNodeCount,
                                                            uint64_t *outNodeUpdateCount) {
    if (!outCommittedNodeCount || !outNodeUpdateCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCommittedNodeCount = 0; *outNodeUpdateCount = 0;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx) {
            status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        *outCommittedNodeCount = (uint32_t)MIN(UINT32_MAX, ctx.composableNodes.count);
        *outNodeUpdateCount = ctx.composableSceneNodeUpdateCount;
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_scene_submission_stats(
    uint64_t session,
    uint64_t *outCloneCount,
    uint64_t *outNodeAllocationCount,
    uint64_t *outConfigureMicros,
    uint64_t *outSetMicros,
    uint64_t *outCommitMicros) {
    if (!outCloneCount || !outNodeAllocationCount || !outConfigureMicros || !outSetMicros || !outCommitMicros) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outCloneCount = 0; *outNodeAllocationCount = 0; *outConfigureMicros = 0;
    *outSetMicros = 0; *outCommitMicros = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outCloneCount = ctx.composableSceneCloneCount;
    *outNodeAllocationCount = ctx.composableSceneNodeAllocationCount;
    *outConfigureMicros = ctx.testComposableSceneConfigureMicros;
    *outSetMicros = ctx.testComposableSceneSetMicros;
    *outCommitMicros = ctx.testComposableSceneCommitMicros;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Writes the bounded distinct clone labels as "label=count\n" lines into the
// caller's buffer. Text never crosses the public ABI: this is a test seam used
// by the probes to name the nodes a refresh rewrote.
CjguiInternalRendererStatus cjgui_internal_renderer_test_composable_scene_clone_labels(
    uint64_t session, char *outBuffer, uint32_t capacity, uint32_t *outWritten) {
    if (!outBuffer || capacity == 0 || !outWritten) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outWritten = 0;
    outBuffer[0] = '\0';
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSMutableString *text = [NSMutableString string];
    NSUInteger count = MIN(ctx.testCloneLabels.count, ctx.testCloneLabelCounts.count);
    for (NSUInteger index = 0; index < count; index++) {
        [text appendFormat:@"%@=%@\n", ctx.testCloneLabels[index], ctx.testCloneLabelCounts[index]];
    }
    const char *utf8 = text.UTF8String ?: "";
    NSUInteger length = strlen(utf8);
    if (length >= capacity) length = capacity - 1;
    memcpy(outBuffer, utf8, length);
    outBuffer[length] = '\0';
    *outWritten = (uint32_t)length;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_interaction_stats(uint64_t session,                                                           uint32_t *outPendingInteractionCount,
                                                           uint32_t *outMaxPendingInteractionCount,
                                                           uint64_t *outAccessibilityNotificationCount) {
    if (!outPendingInteractionCount || !outMaxPendingInteractionCount || !outAccessibilityNotificationCount) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outPendingInteractionCount = 0; *outMaxPendingInteractionCount = 0; *outAccessibilityNotificationCount = 0;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
    *outPendingInteractionCount = (uint32_t)MIN(UINT32_MAX, ctx.pendingInteractions.count);
    *outMaxPendingInteractionCount = ctx.testComposableMaxPendingInteractionCount;
    *outAccessibilityNotificationCount = ctx.testComposableAccessibilityNotificationCount;
    status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_stats(
    uint64_t session,
    uint64_t *outReadCount, uint64_t *outReadBytes, uint64_t *outReadPeakBytes,
    uint64_t *outParseCount, uint64_t *outParseBytes, uint64_t *outParsePeakBytes,
    uint64_t *outSourceWriteCount, uint64_t *outSourceWriteBytes, uint64_t *outSourceWritePeakBytes,
    uint64_t *outSourceCurrentBytes, uint64_t *outSourcePeakBytes,
    uint64_t *outAcceptedCurrentBytes, uint64_t *outAcceptedPeakBytes,
    uint64_t *outCandidateCurrentBytes, uint64_t *outCandidatePeakBytes,
    uint32_t *outFifoCurrentEvents, uint32_t *outFifoPeakEvents,
    uint64_t *outFifoCurrentBytes, uint64_t *outFifoPeakBytes) {
    if (!outReadCount || !outReadBytes || !outReadPeakBytes || !outParseCount || !outParseBytes ||
        !outParsePeakBytes || !outSourceWriteCount || !outSourceWriteBytes || !outSourceWritePeakBytes ||
        !outSourceCurrentBytes || !outSourcePeakBytes || !outAcceptedCurrentBytes || !outAcceptedPeakBytes ||
        !outCandidateCurrentBytes || !outCandidatePeakBytes || !outFifoCurrentEvents || !outFifoPeakEvents ||
        !outFifoCurrentBytes || !outFifoPeakBytes) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outReadCount = 0; *outReadBytes = 0; *outReadPeakBytes = 0;
    *outParseCount = 0; *outParseBytes = 0; *outParsePeakBytes = 0;
    *outSourceWriteCount = 0; *outSourceWriteBytes = 0; *outSourceWritePeakBytes = 0;
    *outSourceCurrentBytes = 0; *outSourcePeakBytes = 0;
    *outAcceptedCurrentBytes = 0; *outAcceptedPeakBytes = 0;
    *outCandidateCurrentBytes = 0; *outCandidatePeakBytes = 0;
    *outFifoCurrentEvents = 0; *outFifoPeakEvents = 0;
    *outFifoCurrentBytes = 0; *outFifoPeakBytes = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    uint32_t fifoEvents = 0;
    uint64_t fifoBytes = CjguiTestTransferFifoBytes(ctx, &fifoEvents);
    *outReadCount = ctx.testDataTransferReadCount;
    *outReadBytes = ctx.testDataTransferReadBytes;
    *outReadPeakBytes = ctx.testDataTransferReadPeakBytes;
    *outParseCount = ctx.testDataTransferParseCount;
    *outParseBytes = ctx.testDataTransferParseBytes;
    *outParsePeakBytes = ctx.testDataTransferParsePeakBytes;
    *outSourceWriteCount = ctx.testDataTransferSourceWriteCount;
    *outSourceWriteBytes = ctx.testDataTransferSourceWriteBytes;
    *outSourceWritePeakBytes = ctx.testDataTransferSourceWritePeakBytes;
    *outSourceCurrentBytes = CjguiTestTransferSourcePayloadBytes(ctx.composableDataTransferItems);
    *outSourcePeakBytes = ctx.testDataTransferSourcePeakBytes;
    *outAcceptedCurrentBytes = CjguiTestTransferDeclarationBytes(ctx.composableDataTransferItems);
    *outAcceptedPeakBytes = ctx.testDataTransferAcceptedPeakBytes;
    *outCandidateCurrentBytes = CjguiTestTransferDeclarationBytes(ctx.stagedComposableDataTransferItems);
    *outCandidatePeakBytes = ctx.testDataTransferCandidatePeakBytes;
    *outFifoCurrentEvents = fifoEvents;
    *outFifoPeakEvents = ctx.testDataTransferFifoPeakEvents;
    *outFifoCurrentBytes = fifoBytes;
    *outFifoPeakBytes = ctx.testDataTransferFifoPeakBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_interaction_trace(uint64_t session,
                                                           uint32_t *outPendingInteractionCount,
                                                           uint32_t *outLastEnqueuedKind,
                                                           uint64_t *outLastEnqueuedNodeId,
                                                           uint64_t *outLastEnqueuedProjectionVersion,
                                                           uint32_t *outLastPumpedKind,
                                                           uint64_t *outLastPumpedNodeId,
                                                           uint64_t *outLastPumpedProjectionVersion) {
    if (!outPendingInteractionCount || !outLastEnqueuedKind || !outLastEnqueuedNodeId ||
        !outLastEnqueuedProjectionVersion || !outLastPumpedKind || !outLastPumpedNodeId || !outLastPumpedProjectionVersion) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outPendingInteractionCount = 0; *outLastEnqueuedKind = 0; *outLastEnqueuedNodeId = 0;
    *outLastEnqueuedProjectionVersion = 0; *outLastPumpedKind = 0; *outLastPumpedNodeId = 0; *outLastPumpedProjectionVersion = 0;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
    *outPendingInteractionCount = (uint32_t)MIN(UINT32_MAX, ctx.pendingInteractions.count);
    *outLastEnqueuedKind = ctx.testComposableLastEnqueuedKind;
    *outLastEnqueuedNodeId = ctx.testComposableLastEnqueuedNodeId;
    *outLastEnqueuedProjectionVersion = ctx.testComposableLastEnqueuedProjectionVersion;
    *outLastPumpedKind = ctx.testComposableLastPumpedKind;
    *outLastPumpedNodeId = ctx.testComposableLastPumpedNodeId;
    *outLastPumpedProjectionVersion = ctx.testComposableLastPumpedProjectionVersion;
    status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_process_resource_stats(uint64_t session,
                                                     uint64_t *outResidentBytes,
                                                     uint64_t *outUserMicros,
                                                     uint64_t *outSystemMicros) {
    if (!outResidentBytes || !outUserMicros || !outSystemMicros) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outResidentBytes = 0; *outUserMicros = 0; *outSystemMicros = 0;
    if (!CjguiLookupSession(session)) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    mach_task_basic_info_data_t taskInfo;
    mach_msg_type_number_t taskInfoCount = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&taskInfo, &taskInfoCount) != KERN_SUCCESS) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    struct rusage usage;
    if (getrusage(RUSAGE_SELF, &usage) != 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outResidentBytes = (uint64_t)taskInfo.resident_size;
    *outUserMicros = (uint64_t)usage.ru_utime.tv_sec * 1000000ULL + (uint64_t)usage.ru_utime.tv_usec;
    *outSystemMicros = (uint64_t)usage.ru_stime.tv_sec * 1000000ULL + (uint64_t)usage.ru_stime.tv_usec;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_measurement_count(uint64_t session, uint32_t *outMeasurementCount) {
    if (!outMeasurementCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outMeasurementCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outMeasurementCount = ctx.composableTextMeasurementCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_local_acknowledgement_count(uint64_t session, uint64_t *outCount) {
    if (!outCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outCount = ctx.composableLocalAcknowledgementCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_input_timing(uint64_t session,
                                                      uint64_t *outMutationMicros,
                                                      uint64_t *outTextDelegateMicros,
                                                      uint64_t *outSelectionDelegateMicros,
                                                      uint64_t *outEventEnqueueMicros,
                                                      uint64_t *outAccessibilityMicros) {
    if (!outMutationMicros || !outTextDelegateMicros || !outSelectionDelegateMicros || !outEventEnqueueMicros || !outAccessibilityMicros) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outMutationMicros = 0; *outTextDelegateMicros = 0; *outSelectionDelegateMicros = 0;
    *outEventEnqueueMicros = 0; *outAccessibilityMicros = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outMutationMicros = ctx.testComposableInputMutationMicros;
    *outTextDelegateMicros = ctx.testComposableTextDelegateMicros;
    *outSelectionDelegateMicros = ctx.testComposableSelectionDelegateMicros;
    *outEventEnqueueMicros = ctx.testComposableEventEnqueueMicros;
    *outAccessibilityMicros = ctx.testComposableAccessibilityMicros;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_bounded_input_layout(uint64_t session, uint8_t enabled) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableSceneOverlay *overlay = ctx ? ctx.composableSceneOverlay : nil;
    if (!overlay || !overlay.inputProxy) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    overlay.testUsesBoundedInputLayout = enabled != 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_selection_body_preparation_mode(uint64_t session, uint8_t mode) {
    if (mode > 1) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableSceneOverlay *overlay = ctx ? ctx.composableSceneOverlay : nil;
    if (!overlay || !overlay.inputProxy) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    overlay.testForceFullBodyPreparationOnSelection = mode == 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_force_full_projection_replacement_once(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableSceneOverlay *overlay = ctx ? ctx.composableSceneOverlay : nil;
    if (!overlay || !overlay.inputProxy) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    overlay.testForceFullProjectionReplacementOnce = YES;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_reset_composable_input_callback_trace(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableInputCallbackTrace *trace = ctx ? ctx.composableSceneOverlay.testInputCallbackTrace : nil;
    if (!trace) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    [trace reset];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_input_callback_trace(
    uint64_t session,
    uint64_t *outSuperInsertMicros, uint64_t *outModeChangeCount,
    uint64_t *outModeChangeMicros, uint64_t *outTextCallbackCount,
    uint64_t *outTextCallbackMicros, uint64_t *outSelectionCallbackCount,
    uint64_t *outPendingEditSelectionCount, uint64_t *outSelectionCallbackMicros,
    uint64_t *outSelectionRevealMicros, uint64_t *outSelectionQueueMicros,
    uint64_t *outSelectionAccessibilityMicros, uint64_t *outRefreshMicros,
    uint64_t *outPreparationMicros, uint64_t *outWholeAttributeWriteCount,
    uint64_t *outWholeAttributeCharacters, uint64_t *outFallbackApplyCount,
    uint64_t *outFallbackCharacters, uint64_t *outFallbackMicros) {
    if (!outSuperInsertMicros || !outModeChangeCount || !outModeChangeMicros || !outTextCallbackCount ||
        !outTextCallbackMicros || !outSelectionCallbackCount || !outPendingEditSelectionCount ||
        !outSelectionCallbackMicros || !outSelectionRevealMicros || !outSelectionQueueMicros ||
        !outSelectionAccessibilityMicros || !outRefreshMicros || !outPreparationMicros ||
        !outWholeAttributeWriteCount || !outWholeAttributeCharacters || !outFallbackApplyCount ||
        !outFallbackCharacters || !outFallbackMicros) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSuperInsertMicros = 0; *outModeChangeCount = 0; *outModeChangeMicros = 0;
    *outTextCallbackCount = 0; *outTextCallbackMicros = 0; *outSelectionCallbackCount = 0;
    *outPendingEditSelectionCount = 0; *outSelectionCallbackMicros = 0; *outSelectionRevealMicros = 0;
    *outSelectionQueueMicros = 0; *outSelectionAccessibilityMicros = 0; *outRefreshMicros = 0;
    *outPreparationMicros = 0; *outWholeAttributeWriteCount = 0; *outWholeAttributeCharacters = 0;
    *outFallbackApplyCount = 0; *outFallbackCharacters = 0; *outFallbackMicros = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableInputCallbackTrace *trace = ctx ? ctx.composableSceneOverlay.testInputCallbackTrace : nil;
    if (!trace) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outSuperInsertMicros = trace.superInsertMicros; *outModeChangeCount = trace.modeChangeCount;
    *outModeChangeMicros = trace.modeChangeMicros; *outTextCallbackCount = trace.textCallbackCount;
    *outTextCallbackMicros = trace.textCallbackMicros; *outSelectionCallbackCount = trace.selectionCallbackCount;
    *outPendingEditSelectionCount = trace.pendingEditSelectionCount; *outSelectionCallbackMicros = trace.selectionCallbackMicros;
    *outSelectionRevealMicros = trace.selectionRevealMicros; *outSelectionQueueMicros = trace.selectionQueueMicros;
    *outSelectionAccessibilityMicros = trace.selectionAccessibilityMicros; *outRefreshMicros = trace.refreshMicros;
    *outPreparationMicros = trace.preparationMicros; *outWholeAttributeWriteCount = trace.wholeAttributeWriteCount;
    *outWholeAttributeCharacters = trace.wholeAttributeCharacters; *outFallbackApplyCount = trace.fallbackApplyCount;
    *outFallbackCharacters = trace.fallbackCharacters; *outFallbackMicros = trace.fallbackMicros;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_substage_stats(uint64_t session,
    uint64_t *outDecorationsMicros, uint64_t *outKeyConstructionMicros,
    uint64_t *outPreparationMicros, uint64_t *outFallbackMicros,
    uint64_t *outFallbackApplyCount, uint64_t *outFallbackCharacters) {
    if (!outDecorationsMicros || !outKeyConstructionMicros || !outPreparationMicros ||
        !outFallbackMicros || !outFallbackApplyCount || !outFallbackCharacters) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outDecorationsMicros = 0; *outKeyConstructionMicros = 0; *outPreparationMicros = 0;
    *outFallbackMicros = 0; *outFallbackApplyCount = 0; *outFallbackCharacters = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableInputCallbackTrace *trace = ctx ? ctx.composableSceneOverlay.testInputCallbackTrace : nil;
    if (!trace) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outDecorationsMicros = trace.decorationsMicros;
    *outKeyConstructionMicros = trace.keyConstructionMicros;
    *outPreparationMicros = trace.preparationMicros;
    *outFallbackMicros = trace.fallbackMicros;
    *outFallbackApplyCount = trace.fallbackApplyCount;
    *outFallbackCharacters = trace.fallbackCharacters;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_active_layout_work_counts(uint64_t session,
                                                                   uint64_t *outRangeLayoutCount,
                                                                   uint64_t *outFullLayoutCount) {
    if (!outRangeLayoutCount || !outFullLayoutCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outRangeLayoutCount = 0; *outFullLayoutCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outRangeLayoutCount = ctx.composableSceneOverlay.activeTextRangeLayoutCount;
    *outFullLayoutCount = ctx.composableSceneOverlay.activeTextFullLayoutCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_reset_composable_active_layout_trace(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.composableSceneOverlay.activeTextLayoutTrace) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    [ctx.composableSceneOverlay.activeTextLayoutTrace reset];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_active_layout_trace(
    uint64_t session,
    uint64_t *outCharacterEnsureCount, uint64_t *outCharacterEnsureMicros,
    uint64_t *outBoundingEnsureCount, uint64_t *outBoundingEnsureMicros,
    uint64_t *outGlyphIndexCount, uint64_t *outGlyphIndexMicros,
    uint64_t *outLineFragmentCount, uint64_t *outLineFragmentMicros,
    uint64_t *outGlyphLocationCount, uint64_t *outGlyphLocationMicros,
    uint64_t *outPositionProxyMicros, uint64_t *outPositionNoopWrites,
    uint64_t *outPositionChangedWrites, uint64_t *outFirstUnlaidBefore,
    uint64_t *outFirstUnlaidAfter, uint64_t *outInvalidatedLocation,
    uint64_t *outInvalidatedLength, uint64_t *outRevealMicros,
    uint64_t *outCandidateMicros, uint64_t *outPositionFirstUnlaidBefore,
    uint64_t *outPositionFirstUnlaidAfter, uint64_t *outPositionChangedMask) {
    if (!outCharacterEnsureCount || !outCharacterEnsureMicros || !outBoundingEnsureCount || !outBoundingEnsureMicros ||
        !outGlyphIndexCount || !outGlyphIndexMicros || !outLineFragmentCount || !outLineFragmentMicros ||
        !outGlyphLocationCount || !outGlyphLocationMicros || !outPositionProxyMicros || !outPositionNoopWrites ||
        !outPositionChangedWrites || !outFirstUnlaidBefore || !outFirstUnlaidAfter || !outInvalidatedLocation ||
        !outInvalidatedLength || !outRevealMicros || !outCandidateMicros || !outPositionFirstUnlaidBefore ||
        !outPositionFirstUnlaidAfter || !outPositionChangedMask) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCharacterEnsureCount = 0; *outCharacterEnsureMicros = 0; *outBoundingEnsureCount = 0; *outBoundingEnsureMicros = 0;
    *outGlyphIndexCount = 0; *outGlyphIndexMicros = 0; *outLineFragmentCount = 0; *outLineFragmentMicros = 0;
    *outGlyphLocationCount = 0; *outGlyphLocationMicros = 0; *outPositionProxyMicros = 0; *outPositionNoopWrites = 0;
    *outPositionChangedWrites = 0; *outFirstUnlaidBefore = UINT64_MAX; *outFirstUnlaidAfter = UINT64_MAX;
    *outInvalidatedLocation = UINT64_MAX; *outInvalidatedLength = 0; *outRevealMicros = 0; *outCandidateMicros = 0;
    *outPositionFirstUnlaidBefore = UINT64_MAX; *outPositionFirstUnlaidAfter = UINT64_MAX; *outPositionChangedMask = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableActiveLayoutTrace *trace = ctx ? ctx.composableSceneOverlay.activeTextLayoutTrace : nil;
    if (!trace) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outCharacterEnsureCount = trace.characterEnsureCount; *outCharacterEnsureMicros = trace.characterEnsureMicros;
    *outBoundingEnsureCount = trace.boundingEnsureCount; *outBoundingEnsureMicros = trace.boundingEnsureMicros;
    *outGlyphIndexCount = trace.glyphIndexCount; *outGlyphIndexMicros = trace.glyphIndexMicros;
    *outLineFragmentCount = trace.lineFragmentCount; *outLineFragmentMicros = trace.lineFragmentMicros;
    *outGlyphLocationCount = trace.glyphLocationCount; *outGlyphLocationMicros = trace.glyphLocationMicros;
    *outPositionProxyMicros = trace.positionProxyMicros; *outPositionNoopWrites = trace.positionNoopWrites;
    *outPositionChangedWrites = trace.positionChangedWrites; *outFirstUnlaidBefore = trace.firstUnlaidBefore;
    *outFirstUnlaidAfter = trace.firstUnlaidAfter; *outInvalidatedLocation = trace.invalidatedLocation;
    *outInvalidatedLength = trace.invalidatedLength; *outRevealMicros = trace.revealMicros; *outCandidateMicros = trace.candidateMicros;
    *outPositionFirstUnlaidBefore = trace.positionFirstUnlaidBefore;
    *outPositionFirstUnlaidAfter = trace.positionFirstUnlaidAfter;
    *outPositionChangedMask = trace.positionChangedMask;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_nstextview_insert_baseline(const char *text,
                                                         uint32_t selectionLocation,
                                                         float contentWidth,
                                                         uint64_t *outMutationMicros) {
    if (!outMutationMicros || !CjguiIsMainThread()) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    *outMutationMicros = 0;
    NSString *value = text ? [NSString stringWithUTF8String:text] : @"";
    if (!value || !(contentWidth > 0.0f)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSTextView *textView = [[NSTextView alloc] initWithFrame:NSMakeRect(0.0, 0.0, contentWidth, 96.0)];
    textView.drawsBackground = NO; textView.editable = YES; textView.selectable = YES;
    textView.richText = NO; textView.usesRuler = NO; textView.allowsUndo = NO;
    textView.continuousSpellCheckingEnabled = NO; textView.grammarCheckingEnabled = NO;
    textView.automaticSpellingCorrectionEnabled = NO; textView.automaticTextReplacementEnabled = NO;
    textView.automaticQuoteSubstitutionEnabled = NO; textView.automaticDashSubstitutionEnabled = NO;
    textView.textContainer.lineFragmentPadding = 0.0;
    textView.textContainer.maximumNumberOfLines = 0;
    textView.textContainer.lineBreakMode = NSLineBreakByWordWrapping;
    textView.textContainer.containerSize = NSMakeSize(contentWidth, CGFLOAT_MAX);
    textView.textContainer.widthTracksTextView = NO;
    textView.layoutManager.allowsNonContiguousLayout = YES;
    textView.layoutManager.backgroundLayoutEnabled = NO;
    textView.font = [NSFont systemFontOfSize:13.0];
    textView.string = value;
    NSUInteger selection = MIN((NSUInteger)selectionLocation, textView.string.length);
    textView.selectedRange = NSMakeRange(selection, 0);
    [textView.layoutManager ensureLayoutForTextContainer:textView.textContainer];
    uint64_t started = CjguiMonotonicMicros();
    [textView insertText:@"X" replacementRange:NSMakeRange(NSNotFound, 0)];
    *outMutationMicros = CjguiMonotonicMicros() - started;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void CjguiEnsureNativeTextViewCaretLayout(NSTextView *textView) {
    NSLayoutManager *layoutManager = textView.layoutManager;
    NSTextContainer *container = textView.textContainer;
    NSUInteger length = textView.string.length;
    if (!layoutManager || !container || length == 0) return;
    NSUInteger location = MIN(textView.selectedRange.location, length);
    NSUInteger character = location >= length ? length - 1 : location;
    [layoutManager ensureLayoutForCharacterRange:NSMakeRange(character, 1)];
    NSUInteger glyph = [layoutManager glyphIndexForCharacterAtIndex:character];
    // These are the same concrete geometry queries used by the composable
    // caret reveal path. The return values are intentionally discarded: the
    // test seam measures their completed TextKit work, not a parallel result.
    if (!(location == length && layoutManager.extraLineFragmentTextContainer == container &&
          !NSIsEmptyRect(layoutManager.extraLineFragmentRect))) {
        (void)[layoutManager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
        (void)[layoutManager locationForGlyphAtIndex:glyph];
    }
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_nstextview_insert_visible_layout_baseline(
    const char *text, uint32_t selectionLocation, float contentWidth,
    uint64_t *outMutationMicros, uint64_t *outSelectionLayoutMicros) {
    if (!outMutationMicros || !outSelectionLayoutMicros || !CjguiIsMainThread()) {
        return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    }
    *outMutationMicros = 0;
    *outSelectionLayoutMicros = 0;
    NSString *value = text ? [NSString stringWithUTF8String:text] : @"";
    if (!value || !(contentWidth > 0.0f)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSTextView *textView = [[NSTextView alloc] initWithFrame:NSMakeRect(0.0, 0.0, contentWidth, 96.0)];
    textView.drawsBackground = NO; textView.editable = YES; textView.selectable = YES;
    textView.richText = NO; textView.usesRuler = NO; textView.allowsUndo = NO;
    textView.continuousSpellCheckingEnabled = NO; textView.grammarCheckingEnabled = NO;
    textView.automaticSpellingCorrectionEnabled = NO; textView.automaticTextReplacementEnabled = NO;
    textView.automaticQuoteSubstitutionEnabled = NO; textView.automaticDashSubstitutionEnabled = NO;
    textView.verticallyResizable = NO; textView.horizontallyResizable = NO;
    textView.minSize = NSMakeSize(contentWidth, 96.0);
    textView.maxSize = NSMakeSize(contentWidth, 96.0);
    textView.textContainer.lineFragmentPadding = 0.0;
    textView.textContainer.maximumNumberOfLines = 0;
    textView.textContainer.lineBreakMode = NSLineBreakByWordWrapping;
    textView.textContainer.containerSize = NSMakeSize(contentWidth, CGFLOAT_MAX);
    textView.textContainer.widthTracksTextView = NO;
    textView.layoutManager.allowsNonContiguousLayout = YES;
    textView.layoutManager.backgroundLayoutEnabled = NO;
    textView.font = [NSFont systemFontOfSize:13.0];
    textView.string = value;
    // Match the self-drawn active control's normal first-frame need: only
    // the viewport is realized before selection and insertion, not the
    // document's full text container.
    [textView.layoutManager ensureLayoutForBoundingRect:NSMakeRect(0.0, 0.0, contentWidth, 96.0)
                                         inTextContainer:textView.textContainer];
    NSUInteger selection = MIN((NSUInteger)selectionLocation, textView.string.length);
    textView.selectedRange = NSMakeRange(selection, 0);
    uint64_t mutationStarted = CjguiMonotonicMicros();
    [textView insertText:@"X" replacementRange:NSMakeRange(NSNotFound, 0)];
    *outMutationMicros = CjguiMonotonicMicros() - mutationStarted;
    uint64_t selectionStarted = CjguiMonotonicMicros();
    CjguiEnsureNativeTextViewCaretLayout(textView);
    *outSelectionLayoutMicros = CjguiMonotonicMicros() - selectionStarted;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_measurement_failures(uint64_t session, uint32_t failureCount) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    ctx.forcedComposableMeasurementFailures = failureCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_scene_node_failures(uint64_t session, uint32_t failureCount) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    ctx.forcedComposableSceneNodeFailures = failureCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_present_failures(uint64_t session, uint32_t failureCount) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx) {
            status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        ctx.forcedComposablePresentFailures = failureCount;
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_window_background_environment(uint64_t session,
                                                                 uint8_t reduceTransparency) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) {
            status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        ctx.testWindowBackgroundEnvironmentOverrideEnabled = YES;
        ctx.testWindowBackgroundReduceTransparency = reduceTransparency != 0;
        [ctx windowBackgroundEnvironmentDidChange:nil];
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_window_background_failures(uint64_t session,
                                                              uint32_t prepareFailures,
                                                              uint32_t hostApplyFailures) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) {
            status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        ctx.forcedWindowMaterialPrepareFailures = prepareFailures;
        ctx.forcedWindowMaterialHostApplyFailures = hostApplyFailures;
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_text_preparation_failures(uint64_t session, uint32_t failureCount) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    ctx.forcedComposableTextPreparationFailures = failureCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_preparation_failures_remaining(uint64_t session,
                                                                             uint32_t *outFailureCount) {
    if (!outFailureCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outFailureCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outFailureCount = ctx.forcedComposableTextPreparationFailures;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_scene_version(uint64_t session, uint64_t *outSceneVersion) {
    if (!outSceneVersion) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSceneVersion = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outSceneVersion = ctx.composableSceneVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_resource_stats(uint64_t session, uint32_t nodeIndex,
                                                             uint64_t *outByteCount, float *outX, float *outY,
                                                             float *outWidth, float *outHeight) {
    if (!outByteCount || !outX || !outY || !outWidth || !outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outByteCount = 0; *outX = 0.0f; *outY = 0.0f; *outWidth = 0.0f; *outHeight = 0.0f;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || nodeIndex >= ctx.composableNodes.count) return ctx ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    NSRect rect = node.textTextureRect;
    *outByteCount = node.textTextureByteCount;
    *outX = (float)NSMinX(rect); *outY = (float)NSMinY(rect);
    *outWidth = (float)NSWidth(rect); *outHeight = (float)NSHeight(rect);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_tile_stats(uint64_t session, uint32_t nodeIndex,
                                                         uint32_t tileIndex, uint32_t *outTileCount,
                                                         uint64_t *outTileBytes, float *outX, float *outY,
                                                         float *outWidth, float *outHeight) {
    if (!outTileCount || !outTileBytes || !outX || !outY || !outWidth || !outHeight)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outTileCount = 0; *outTileBytes = 0; *outX = 0; *outY = 0; *outWidth = 0; *outHeight = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || nodeIndex >= ctx.composableNodes.count)
        return ctx ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    NSUInteger count = node.textTileTextures.count > 0 ? node.textTileTextures.count : (node.textTexture ? 1 : 0);
    *outTileCount = (uint32_t)count;
    if (tileIndex >= count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    id<MTLTexture> texture = node.textTileTextures.count > 0 ? node.textTileTextures[tileIndex] : node.textTexture;
    NSRect rect = node.textTileRects.count > 0 ? node.textTileRects[tileIndex].rectValue : node.textTextureRect;
    *outTileBytes = (uint64_t)texture.width * (uint64_t)texture.height * 4u;
    *outX = (float)NSMinX(rect); *outY = (float)NSMinY(rect);
    *outWidth = (float)NSWidth(rect); *outHeight = (float)NSHeight(rect);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_tile_alpha_pixels(uint64_t session, uint32_t nodeIndex,
                                                                uint32_t tileIndex,
                                                                uint64_t *outNonzeroAlphaPixels) {
    if (!outNonzeroAlphaPixels) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNonzeroAlphaPixels = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || nodeIndex >= ctx.composableNodes.count)
        return ctx ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    NSUInteger count = node.textTileTextures.count > 0 ? node.textTileTextures.count : (node.textTexture ? 1 : 0);
    if (tileIndex >= count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    id<MTLTexture> texture = node.textTileTextures.count > 0 ? node.textTileTextures[tileIndex] : node.textTexture;
    if (!texture || texture.pixelFormat != MTLPixelFormatBGRA8Unorm ||
        texture.width == 0 || texture.height == 0 || texture.width > NSUIntegerMax / 4u ||
        texture.height > NSUIntegerMax / (texture.width * 4u) ||
        (uint64_t)texture.width * (uint64_t)texture.height * 4u > CjguiComposableTextTexturePerNodeByteCapacity)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    @autoreleasepool {
        NSUInteger rowBytes = texture.width * 4u;
        NSMutableData *pixels = [NSMutableData dataWithLength:rowBytes * texture.height];
        if (!pixels) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        [texture getBytes:pixels.mutableBytes bytesPerRow:rowBytes
              fromRegion:MTLRegionMake2D(0, 0, texture.width, texture.height) mipmapLevel:0];
        const uint8_t *bytes = pixels.bytes;
        uint64_t countWithAlpha = 0;
        for (NSUInteger offset = 3; offset < pixels.length; offset += 4u) {
            if (bytes[offset] != 0) countWithAlpha++;
        }
        *outNonzeroAlphaPixels = countWithAlpha;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_selection_rect_stats(uint64_t session, uint32_t nodeIndex,
                                                                  uint32_t *outRectCount,
                                                                  float *outMinY, float *outMaxY) {
    if (!outRectCount || !outMinY || !outMaxY) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outRectCount = 0; *outMinY = 0.0f; *outMaxY = 0.0f;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || nodeIndex >= ctx.composableNodes.count)
        return ctx ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    NSArray<NSValue *> *rects = CjguiEffectiveTransferTextSelectionRects(ctx, node);
    if (rects.count == 0) return CJGUI_INTERNAL_RENDERER_OK;
    CGFloat minimum = CGFLOAT_MAX, maximum = -CGFLOAT_MAX;
    for (NSValue *value in rects) {
        NSRect rect = value.rectValue;
        minimum = MIN(minimum, NSMinY(rect)); maximum = MAX(maximum, NSMaxY(rect));
    }
    *outRectCount = (uint32_t)MIN(rects.count, UINT32_MAX);
    *outMinY = (float)minimum; *outMaxY = (float)maximum;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_active_text_resource_state(uint64_t session,
                                                                    uint8_t *outFailed,
                                                                    uint32_t *outRetryCount) {
    if (!outFailed || !outRetryCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outFailed = 0; *outRetryCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    *outFailed = overlay.activeTextTexturePreparationFailed ? 1 : 0;
    *outRetryCount = overlay.activeTextTextureRetryCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_invalidate_composable_drawable(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_invalidate_composable_drawable(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    [ctx.view invalidateBridgeResources];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_request_composable_drawable_pixel(uint64_t session, uint32_t pointX, uint32_t pointY) {
    return cjgui_internal_renderer_test_request_composable_drawable_pixel_precise(session,
        (double)pointX, (double)pointY);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_request_composable_drawable_pixel_precise(uint64_t session,
    double pointX, double pointY) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed || !isfinite(pointX) || !isfinite(pointY) ||
        pointX < 0.0 || pointY < 0.0 || pointX >= MAX(0.0, ctx.view.bounds.size.width) ||
        pointY >= MAX(0.0, ctx.view.bounds.size.height)) {
        return ctx ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    ctx.testDrawablePixelX = pointX;
    ctx.testDrawablePixelY = pointY;
    ctx.testDrawablePixelCompleted = NO;
    ctx.testDrawablePixelPending = YES;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_drawable_pixel(uint64_t session, uint8_t *outBlue, uint8_t *outGreen,
                                                        uint8_t *outRed, uint8_t *outAlpha) {
    if (!outBlue || !outGreen || !outRed || !outAlpha) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outBlue = 0; *outGreen = 0; *outRed = 0; *outAlpha = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.testDrawablePixelCompleted) {
        return ctx ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    *outBlue = ctx.testDrawablePixelBlue;
    *outGreen = ctx.testDrawablePixelGreen;
    *outRed = ctx.testDrawablePixelRed;
    *outAlpha = ctx.testDrawablePixelAlpha;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_effect_stats(uint64_t session,
                                                      CjguiInternalRendererEffectStats *outStats) {
    if (!outStats) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outStats, 0, sizeof(*outStats));
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalMetalView *view = ctx.view;
    outStats->targetAllocations = view.testEffectTargetAllocationCount;
    outStats->targetReuses = view.testEffectTargetReuseCount;
    outStats->targetCurrentBytes = CjguiEffectLiveTargetBytes(view);
    outStats->targetPeakBytes = view.testEffectTargetPeakBytes;
    outStats->contentRedraws = view.testEffectContentRedrawCount;
    outStats->offscreenPasses = view.testEffectPassCount;
    outStats->compositeDraws = view.testEffectCompositeDrawCount;
    outStats->backdropPrefixPasses = view.testBackdropPrefixPassCount;
    outStats->backdropHorizontalPasses = view.testBackdropHorizontalPassCount;
    outStats->backdropVerticalPasses = view.testBackdropVerticalPassCount;
    outStats->backdropCacheHits = view.testBackdropCacheHitCount;
    outStats->backdropFallbacks = view.testBackdropFallbackCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_fail_next_composable_main_encoder_after_effects(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    ctx.forcedComposableMainEncoderAfterEffectsFailures = 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_fail_next_composable_backdrop_encode(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    ctx.forcedComposableBackdropEncodeFailures = 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiWriteSolidImageFixture(const char *path,
                                                               uint32_t width, uint32_t height,
                                                               uint8_t red, uint8_t green,
                                                               uint8_t blue, uint8_t alpha) {
    if (!path || path[0] == '\0') return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (width == 0 || height == 0 || width > 4096 || height > 4096 || width > NSUIntegerMax / height ||
        (NSUInteger)width * (NSUInteger)height > NSUIntegerMax / 4) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSString *fixturePath = [NSString stringWithUTF8String:path];
    if (!fixturePath) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)width pixelsHigh:(NSInteger)height bitsPerSample:8 samplesPerPixel:4
        hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
        bitmapFormat:NSBitmapFormatAlphaNonpremultiplied bytesPerRow:(NSInteger)width * 4 bitsPerPixel:32];
    if (!bitmap || !bitmap.bitmapData) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint8_t *pixels = bitmap.bitmapData;
    for (NSUInteger index = 0; index < (NSUInteger)width * (NSUInteger)height; index++) {
        uint8_t *pixel = pixels + index * 4u;
        pixel[0] = red; pixel[1] = green; pixel[2] = blue; pixel[3] = alpha;
    }
    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (!png || ![png writeToFile:fixturePath options:NSDataWritingAtomic error:nil]) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_write_solid_image_fixture(const char *path,
                                                        uint8_t red, uint8_t green,
                                                        uint8_t blue, uint8_t alpha) {
    return CjguiWriteSolidImageFixture(path, 16, 16, red, green, blue, alpha);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_write_solid_image_fixture_sized(const char *path,
                                                              uint32_t width, uint32_t height,
                                                              uint8_t red, uint8_t green,
                                                              uint8_t blue, uint8_t alpha) {
    return CjguiWriteSolidImageFixture(path, width, height, red, green, blue, alpha);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_encoder_stats(uint64_t session,
                                                       uint32_t *outShapeNodeCount,
                                                       uint32_t *outShapeBatchCount,
                                                       uint32_t *outTextureDrawCount,
                                                       uint64_t *outShapeVertexBytes) {
    if (!outShapeNodeCount || !outShapeBatchCount || !outTextureDrawCount || !outShapeVertexBytes) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outShapeNodeCount = 0; *outShapeBatchCount = 0; *outTextureDrawCount = 0; *outShapeVertexBytes = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outShapeNodeCount = ctx.view.testComposableShapeNodeCount;
    *outShapeBatchCount = ctx.view.testComposableShapeBatchCount;
    *outTextureDrawCount = ctx.view.testComposableTextureDrawCount;
    *outShapeVertexBytes = ctx.view.testComposableShapeVertexBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_encoder_batch_stats(uint64_t session,
                                                             uint32_t *outVertexStride,
                                                             uint64_t *outMaxShapeBatchVertexBytes) {
    if (!outVertexStride || !outMaxShapeBatchVertexBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outVertexStride = 0;
    *outMaxShapeBatchVertexBytes = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outVertexStride = ctx.view.testComposableShapeVertexStride;
    *outMaxShapeBatchVertexBytes = ctx.view.testComposableMaxShapeBatchVertexBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_encoder_cpu_stats(uint64_t session,
                                                           uint64_t *outEncodeMicros) {
    if (!outEncodeMicros) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outEncodeMicros = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outEncodeMicros = ctx.view.testComposableEncoderCpuMicros;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_submission_timeline(
    uint64_t session, uint64_t frameIndex, CjguiInternalRendererSubmissionTimeline *outTimeline) {
    if (!outTimeline || frameIndex == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outTimeline, 0, sizeof(*outTimeline));
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) return;
        status = CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
        for (NSValue *entry in ctx.testSubmissionTimelines) {
            CjguiInternalRendererSubmissionTimeline value = {0};
            [entry getValue:&value];
            if (value.frameIndex != frameIndex || value.sessionGeneration != ctx.sessionGeneration) continue;
            *outTimeline = value;
            status = CJGUI_INTERNAL_RENDERER_OK;
            return;
        }
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_present_timing_stats(
    uint64_t session,
    uint64_t *outNextDrawableMicros,
    uint64_t *outCommandBufferMicros,
    uint64_t *outPresentMicros,
    uint64_t *outCommitMicros,
    uint64_t *outReadbackWaitMicros,
    uint8_t *outReadbackWaited) {
    if (!outNextDrawableMicros || !outCommandBufferMicros || !outPresentMicros || !outCommitMicros ||
        !outReadbackWaitMicros || !outReadbackWaited) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNextDrawableMicros = 0;
    *outCommandBufferMicros = 0;
    *outPresentMicros = 0;
    *outCommitMicros = 0;
    *outReadbackWaitMicros = 0;
    *outReadbackWaited = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    *outNextDrawableMicros = ctx.view.testComposableNextDrawableMicros;
    *outCommandBufferMicros = ctx.view.testComposableCommandBufferMicros;
    *outPresentMicros = ctx.view.testComposablePresentMicros;
    *outCommitMicros = ctx.view.testComposableCommitMicros;
    *outReadbackWaitMicros = ctx.view.testComposableReadbackWaitMicros;
    *outReadbackWaited = ctx.view.testComposableReadbackWaited;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_vector_submission_stats(uint64_t session,
                                                                 uint32_t *outDrawCount,
                                                                 uint32_t *outBufferUploads,
                                                                 uint32_t *outBufferReuses,
                                                                 uint64_t *outBufferUploadBytes,
                                                                 uint64_t *outResidentBytes) {
    if (!outDrawCount || !outBufferUploads || !outBufferReuses || !outBufferUploadBytes || !outResidentBytes) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outDrawCount = 0; *outBufferUploads = 0; *outBufferReuses = 0;
    *outBufferUploadBytes = 0; *outResidentBytes = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outDrawCount = ctx.view.testComposableVectorDrawCount;
    *outBufferUploads = ctx.view.testComposableVectorBufferUploadCount;
    *outBufferReuses = ctx.view.testComposableVectorBufferReuseCount;
    *outBufferUploadBytes = ctx.view.testComposableVectorBufferUploadBytes;
    uint64_t residentBytes = 0;
    for (CJGuiInternalComposableSceneNode *node in ctx.view.composableNodes) {
        if (!node.vectorPreparedVertexBuffer || node.vectorPreparedVertexBytes == 0) continue;
        uint64_t bytes = node.vectorPreparedVertexBytes;
        residentBytes = bytes > UINT64_MAX - residentBytes ? UINT64_MAX : residentBytes + bytes;
    }
    *outResidentBytes = residentBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_vector_render_stats(
    uint64_t session,
    uint8_t *outSampleCount,
    uint64_t *outMultisampleAttachmentBytes,
    uint64_t *outPipelineBuildCount,
    uint64_t *outGeometryPreparationCount,
    uint64_t *outGeometryPreparedBytes) {
    if (!outSampleCount || !outMultisampleAttachmentBytes || !outPipelineBuildCount ||
        !outGeometryPreparationCount || !outGeometryPreparedBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSampleCount = 0; *outMultisampleAttachmentBytes = 0; *outPipelineBuildCount = 0;
    *outGeometryPreparationCount = 0; *outGeometryPreparedBytes = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outSampleCount = ctx.view.testComposableRenderSampleCount;
    *outMultisampleAttachmentBytes = ctx.view.testComposableMultisampleAttachmentBytes;
    *outPipelineBuildCount = ctx.view.testComposablePipelineBuildCount;
    *outGeometryPreparationCount = ctx.view.testComposableVectorGeometryPreparationCount;
    *outGeometryPreparedBytes = ctx.view.testComposableVectorGeometryPreparedBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_shape_submission_mode(uint64_t session,
                                                                    uint8_t mode) {
    if (mode > 1) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    ctx.view.testComposableShapeSubmissionMode = mode;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_active_text_resource_preparation_state(uint64_t session,
                                                                                 uint8_t *outScheduled,
                                                                                 uint8_t *outFailed,
                                                                                 uint32_t *outRetryCount) {
    if (!outScheduled || !outFailed || !outRetryCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outScheduled = 0; *outFailed = 0; *outRetryCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    *outScheduled = overlay.activeTextResourcePreparationScheduled ? 1 : 0;
    *outFailed = overlay.activeTextTexturePreparationFailed ? 1 : 0;
    *outRetryCount = overlay.activeTextTextureRetryCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_source_proxy_preparation_state(
    uint64_t session, uint64_t requestId, uint64_t nodeId, uint32_t resourceId,
    uint32_t nodeKind, const char *expectedValue, uint32_t selectionStart,
    uint32_t selectionEnd, uint8_t *outState, uint64_t *outSessionGeneration,
    uint64_t *outBindingEpoch, uint64_t *outSceneVersion,
    uint64_t *outActualRequestId, uint32_t *outActualSelectionStart,
    uint32_t *outActualSelectionEnd, uint32_t *outPhase,
    uint32_t *outCharacterCursor, uint32_t *outTileCursor) {
    if (!expectedValue || !outState || !outSessionGeneration || !outBindingEpoch || !outSceneVersion ||
        !outActualRequestId || !outActualSelectionStart || !outActualSelectionEnd || !outPhase ||
        !outCharacterCursor || !outTileCursor || selectionEnd < selectionStart)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outState = 0; *outSessionGeneration = 0; *outBindingEpoch = 0; *outSceneVersion = 0;
    *outActualRequestId = 0; *outActualSelectionStart = 0; *outActualSelectionEnd = 0;
    *outPhase = 0; *outCharacterCursor = 0; *outTileCursor = 0;
    if (!CjguiIsMainThread()) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiSourceProxyPreparation *p = ctx.sourceProxyPreparation;
    if (!p) return CJGUI_INTERNAL_RENDERER_OK;

    *outSessionGeneration = p.sessionGeneration;
    *outBindingEpoch = p.bindingEpoch;
    *outSceneVersion = p.sceneVersion;
    *outActualRequestId = p.requestId;
    if (p.wanted.location > UINT32_MAX || NSMaxRange(p.wanted) > UINT32_MAX ||
        p.phase > UINT32_MAX || p.characterCursor > UINT32_MAX || p.tileCursor > UINT32_MAX) {
        *outState = 3;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    *outActualSelectionStart = (uint32_t)p.wanted.location;
    *outActualSelectionEnd = (uint32_t)NSMaxRange(p.wanted);
    *outPhase = (uint32_t)p.phase;
    *outCharacterCursor = (uint32_t)p.characterCursor;
    *outTileCursor = (uint32_t)p.tileCursor;

    NSString *value = [NSString stringWithUTF8String:expectedValue];
    CJGuiInternalComposableSceneNode *target = nil;
    if (value) {
        for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
            if (node.node.nodeId == nodeId && node.node.resourceId == resourceId &&
                node.node.nodeKind == nodeKind && node.node.isInteractive &&
                [node.value isEqualToString:value]) {
                target = node;
                break;
            }
        }
    }
    NSRange wanted = NSMakeRange(selectionStart, selectionEnd - selectionStart);
    NSUInteger slot = (NSUInteger)(ctx.rendererSessionToken - 1);
    BOOL keyMatches = CjguiSourceInstallPending(ctx) &&
        atomic_load_explicit(&gCjguiSourceInstallRequest[slot], memory_order_acquire) == requestId &&
        atomic_load_explicit(&gCjguiSourceInstallEpoch[slot], memory_order_acquire) == p.bindingEpoch &&
        p.sessionGeneration == ctx.sessionGeneration && p.bindingEpoch == ctx.ownedTextSessionBindingEpoch &&
        p.requestId == requestId && p.sceneVersion == ctx.composableSceneVersion &&
        NSEqualRanges(p.wanted, wanted) && target && [ctx.composableSceneOverlay.nodes containsObject:target] &&
        !NSIsEmptyRect(NSIntersectionRect(CjguiComposableRect(target, ctx.composableSceneOverlay),
            CjguiComposableClipBounds(target)));
    BOOL exact = keyMatches && CjguiSourceProxyPreparationMatches(ctx, p, target,
        ctx.ownedTextSessionBindingEpoch, requestId, wanted);
    if (!exact) {
        *outState = 3;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    *outState = p.ready ? 2 : 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_work_stats(uint64_t session,
                                                         uint64_t *outRasterCount, uint64_t *outRasterBytes,
                                                         uint64_t *outRasterMicros, uint64_t *outUploadCount,
                                                         uint64_t *outUploadBytes, uint64_t *outUploadMicros) {
    if (!outRasterCount || !outRasterBytes || !outRasterMicros || !outUploadCount || !outUploadBytes || !outUploadMicros) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outRasterCount = 0; *outRasterBytes = 0; *outRasterMicros = 0;
    *outUploadCount = 0; *outUploadBytes = 0; *outUploadMicros = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outRasterCount = ctx.view.testComposableTextRasterCount;
    *outRasterBytes = ctx.view.testComposableTextRasterBytes;
    *outRasterMicros = ctx.view.testComposableTextRasterMicros;
    *outUploadCount = ctx.view.testComposableTextUploadCount;
    *outUploadBytes = ctx.view.testComposableTextUploadBytes;
    *outUploadMicros = ctx.view.testComposableTextUploadMicros;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_work_reason_stats(
    uint64_t session,
    uint64_t *outUnknownRaster, uint64_t *outStaticCandidateRaster,
    uint64_t *outActiveContentRaster, uint64_t *outSelectionCaretRaster,
    uint64_t *outVisibleTileScrollRaster, uint64_t *outRetryRaster,
    uint64_t *outProjectionGeometryRaster, uint64_t *outExternalProjectionContentRaster,
    uint64_t *outUnknownUpload, uint64_t *outStaticCandidateUpload,
    uint64_t *outActiveContentUpload, uint64_t *outSelectionCaretUpload,
    uint64_t *outVisibleTileScrollUpload, uint64_t *outRetryUpload,
    uint64_t *outProjectionGeometryUpload, uint64_t *outExternalProjectionContentUpload,
    uint64_t *outLastProjectionVersion, uint64_t *outLastContentUtf8Bytes) {
    uint64_t *raster[] = { outUnknownRaster, outStaticCandidateRaster, outActiveContentRaster,
                           outSelectionCaretRaster, outVisibleTileScrollRaster, outRetryRaster,
                           outProjectionGeometryRaster, outExternalProjectionContentRaster };
    uint64_t *upload[] = { outUnknownUpload, outStaticCandidateUpload, outActiveContentUpload,
                           outSelectionCaretUpload, outVisibleTileScrollUpload, outRetryUpload,
                           outProjectionGeometryUpload, outExternalProjectionContentUpload };
    for (uint32_t index = 0; index < CjguiInternalTextWorkReasonCount; index++) {
        if (!raster[index] || !upload[index]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        *raster[index] = 0; *upload[index] = 0;
    }
    if (!outLastProjectionVersion || !outLastContentUtf8Bytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outLastProjectionVersion = 0; *outLastContentUtf8Bytes = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    for (uint32_t index = 0; index < CjguiInternalTextWorkReasonCount; index++) {
        *raster[index] = ctx.view.testComposableTextWorkReasonCounters.raster[index];
        *upload[index] = ctx.view.testComposableTextWorkReasonCounters.upload[index];
    }
    *outLastProjectionVersion = ctx.view.testComposableTextLastProjectionVersion;
    *outLastContentUtf8Bytes = ctx.view.testComposableTextLastContentUtf8Bytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Classification of staged-reachable text textures against committed-reachable
// ones (TESTING only; pointers never cross the ABI). For staged node objects
// the rule is object identity against the committed node at the same index:
// a staged-only node whose textures are all absent from the committed set is
// candidate-only, and its `textTextureByteCount` is the candidate's own Metal
// attribution. A staged clone that still shows an accepted texture object is
// a shared reference; its bytes are NOT attributed to the candidate.
static void CjguiCollectTextTextures(NSArray<CJGuiInternalComposableSceneNode *> *nodes,
                                     NSHashTable<id<MTLTexture>> *table) {
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (node.textTexture) [table addObject:node.textTexture];
        for (id<MTLTexture> texture in node.textTileTextures) {
            if (texture) [table addObject:texture];
        }
    }
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_candidate_stats(
    uint64_t session,
    uint64_t *outCommittedUniqueTextureCount, uint64_t *outStagedUniqueTextureCount,
    uint64_t *outCandidateOnlyTextureCount, uint64_t *outSharedTextureCount,
    uint64_t *outCandidateOnlyNodeBytes) {
    if (!outCommittedUniqueTextureCount || !outStagedUniqueTextureCount ||
        !outCandidateOnlyTextureCount || !outSharedTextureCount || !outCandidateOnlyNodeBytes) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outCommittedUniqueTextureCount = 0; *outStagedUniqueTextureCount = 0;
    *outCandidateOnlyTextureCount = 0; *outSharedTextureCount = 0; *outCandidateOnlyNodeBytes = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSHashTable<id<MTLTexture>> *committed = [NSHashTable hashTableWithOptions:
        NSPointerFunctionsObjectPersonality | NSPointerFunctionsOpaqueMemory];
    NSHashTable<id<MTLTexture>> *staged = [NSHashTable hashTableWithOptions:
        NSPointerFunctionsObjectPersonality | NSPointerFunctionsOpaqueMemory];
    CjguiCollectTextTextures(ctx.composableNodes, committed);
    CjguiCollectTextTextures(ctx.stagedComposableNodes, staged);
    uint64_t candidateOnlyBytes = 0;
    for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; index++) {
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
        CJGuiInternalComposableSceneNode *live = index < ctx.composableNodes.count ? ctx.composableNodes[index] : nil;
        if (!node || node == live) continue;
        BOOL sharesAccepted = NO;
        if (node.textTexture && [committed containsObject:node.textTexture]) sharesAccepted = YES;
        for (id<MTLTexture> texture in node.textTileTextures) {
            if (texture && [committed containsObject:texture]) sharesAccepted = YES;
        }
        if (!sharesAccepted) candidateOnlyBytes += node.textTextureByteCount;
    }
    uint64_t candidateOnly = 0, shared = 0;
    for (id<MTLTexture> texture in staged) {
        if ([committed containsObject:texture]) {
            shared += 1;
        } else {
            candidateOnly += 1;
        }
    }
    *outCommittedUniqueTextureCount = (uint64_t)committed.count;
    *outStagedUniqueTextureCount = (uint64_t)staged.count;
    *outCandidateOnlyTextureCount = candidateOnly;
    *outSharedTextureCount = shared;
    *outCandidateOnlyNodeBytes = candidateOnlyBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_projection_timing_stats(
    uint64_t session, uint64_t *outAccessibilityMicros, uint64_t *outInputMicros,
    uint64_t *outRefreshMicros) {
    if (!outAccessibilityMicros || !outInputMicros || !outRefreshMicros) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outAccessibilityMicros = 0; *outInputMicros = 0; *outRefreshMicros = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    *outAccessibilityMicros = overlay.testProjectionAccessibilityMicros;
    *outInputMicros = overlay.testProjectionInputMicros;
    *outRefreshMicros = overlay.testProjectionRefreshMicros;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_cpu_scratch_stats(
    uint64_t session, uint64_t *outCurrentBytes, uint64_t *outPeakBytes) {
    if (!outCurrentBytes || !outPeakBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCurrentBytes = 0; *outPeakBytes = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outCurrentBytes = ctx.view.testComposableTextCpuScratchCurrentBytes;
    *outPeakBytes = ctx.view.testComposableTextCpuScratchPeakBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_interval_stats(
    uint64_t session, uint64_t *outStaticDrawWithLayoutMicros, uint64_t *outNormalizeMicros,
    uint64_t *outTextureCreateMicros) {
    if (!outStaticDrawWithLayoutMicros || !outNormalizeMicros || !outTextureCreateMicros) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outStaticDrawWithLayoutMicros = 0; *outNormalizeMicros = 0; *outTextureCreateMicros = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outStaticDrawWithLayoutMicros = ctx.view.testComposableTextStaticDrawWithLayoutMicros;
    *outNormalizeMicros = ctx.view.testComposableTextNormalizeMicros;
    *outTextureCreateMicros = ctx.view.testComposableTextTextureCreateMicros;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_multiline_proxy_opacity(uint64_t session,
                                                                 float *outScrollAlpha,
                                                                 float *outTextAlpha) {
    if (!outScrollAlpha || !outTextAlpha) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outScrollAlpha = 0.0f; *outTextAlpha = 0.0f;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_multiline_proxy_opacity(session, outScrollAlpha, outTextAlpha);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *active = nil;
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId == overlay.activeNodeId && node.index == overlay.activeNodeIndex &&
            node.node.resourceId == overlay.activeNodeResourceId && node.node.nodeKind == overlay.activeNodeKind &&
            node.node.projectionVersion == overlay.activeProjectionVersion) {
            active = node; break;
        }
    }
    if (!active || active.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outScrollAlpha = overlay.inputScrollProxy.alphaValue;
    *outTextAlpha = overlay.inputProxy.alphaValue;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_scroll_composable_multiline(uint64_t session,
                                                          float deltaY,
                                                          float *outScrollOffset,
                                                          uint32_t *outVisibleGlyphCount) {
    if (!outScrollOffset || !outVisibleGlyphCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outScrollOffset = 0.0f; *outVisibleGlyphCount = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_scroll_composable_multiline(
                session, deltaY, outScrollOffset, outVisibleGlyphCount);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *active = nil;
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId == overlay.activeNodeId && node.index == overlay.activeNodeIndex &&
            node.node.resourceId == overlay.activeNodeResourceId && node.node.nodeKind == overlay.activeNodeKind &&
            node.node.projectionVersion == overlay.activeProjectionVersion) {
            active = node; break;
        }
    }
    if (!active || active.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    [overlay scrollActiveMultiline:active deltaY:deltaY];
    [overlay positionInputProxyForNode:active];
    NSLayoutManager *layoutManager = overlay.inputProxy.layoutManager;
    NSTextContainer *container = overlay.inputProxy.textContainer;
    NSRect contentRect = NSInsetRect(CjguiComposableRect(active, overlay), 7.0, 6.0);
    NSRect visibleRect = NSMakeRect(0.0, overlay.multilineScrollOffset, NSWidth(contentRect), NSHeight(contentRect));
    [overlay ensureActiveLayoutForBoundingRect:visibleRect container:container layoutManager:layoutManager];
    NSRange visible = [layoutManager glyphRangeForBoundingRectWithoutAdditionalLayout:visibleRect inTextContainer:container];
    *outScrollOffset = (float)overlay.multilineScrollOffset;
    *outVisibleGlyphCount = visible.location == NSNotFound ? 0u : (uint32_t)MIN(UINT32_MAX, visible.length);
    return *outVisibleGlyphCount > 0 ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_multiline_viewport(uint64_t session, const char *marker,
                                                            float *outScrollOffset, float *outMaximumOffset,
                                                            uint32_t *outVisibleCharacterStart,
                                                            uint32_t *outVisibleCharacterLength,
                                                            uint64_t *outProjectionVersion,
                                                            int *outMarkerFullyVisible) {
    if (!marker || !outScrollOffset || !outMaximumOffset || !outVisibleCharacterStart ||
        !outVisibleCharacterLength || !outProjectionVersion || !outMarkerFullyVisible)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outScrollOffset = 0.0f; *outMaximumOffset = -1.0f;
    *outVisibleCharacterStart = 0; *outVisibleCharacterLength = 0;
    *outProjectionVersion = 0; *outMarkerFullyVisible = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_multiline_viewport(
                session, marker, outScrollOffset, outMaximumOffset, outVisibleCharacterStart,
                outVisibleCharacterLength, outProjectionVersion, outMarkerFullyVisible);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *active = nil;
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId == overlay.activeNodeId && node.index == overlay.activeNodeIndex &&
            node.node.resourceId == overlay.activeNodeResourceId && node.node.nodeKind == overlay.activeNodeKind &&
            node.node.projectionVersion == overlay.activeProjectionVersion) {
            active = node; break;
        }
    }
    if (!active || active.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    [overlay positionInputProxyForNode:active];
    NSLayoutManager *layoutManager = overlay.inputProxy.layoutManager;
    NSTextContainer *container = overlay.inputProxy.textContainer;
    NSRect contentRect = NSInsetRect(CjguiComposableRect(active, overlay), 7.0, 6.0);
    NSRect visibleRect = NSMakeRect(0.0, overlay.multilineScrollOffset,
                                    NSWidth(contentRect), NSHeight(contentRect));
    [overlay ensureActiveLayoutForBoundingRect:visibleRect container:container layoutManager:layoutManager];
    NSRange glyphs = [layoutManager glyphRangeForBoundingRectWithoutAdditionalLayout:visibleRect
                                                                     inTextContainer:container];
    NSRange chars = glyphs.location == NSNotFound || glyphs.length == 0
        ? NSMakeRange(NSNotFound, 0)
        : [layoutManager characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
    *outScrollOffset = (float)overlay.multilineScrollOffset;
    if (overlay.activeTextHasExactContentHeight)
        *outMaximumOffset = (float)MAX(0.0, overlay.activeTextKnownContentHeight - NSHeight(contentRect));
    *outProjectionVersion = active.node.projectionVersion;
    if (chars.location != NSNotFound) {
        *outVisibleCharacterStart = (uint32_t)MIN(UINT32_MAX, chars.location);
        *outVisibleCharacterLength = (uint32_t)MIN(UINT32_MAX, chars.length);
        NSString *text = overlay.inputProxy.string ?: @"";
        NSString *needle = [NSString stringWithUTF8String:marker];
        NSRange match = needle.length > 0 ? [text rangeOfString:needle] : NSMakeRange(NSNotFound, 0);
        *outMarkerFullyVisible = match.location != NSNotFound &&
            chars.location <= match.location && NSMaxRange(chars) >= NSMaxRange(match);
    }
    return chars.location == NSNotFound ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_is_main_thread(int *outIsMainThread, int *outDispatchEnabled) {
    if (outIsMainThread) *outIsMainThread = CjguiIsMainThread() ? 1 : 0;
    if (outDispatchEnabled) *outDispatchEnabled = gCjguiMainThreadDispatchEnabled ? 1 : 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_enqueue_composable_event(uint64_t session, uint32_t nodeIndex, uint32_t eventKind, const char *text) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || nodeIndex >= ctx.composableNodes.count) {
            status = ctx ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        // Test-only injection retains the SAME captured accepted identity and
        // geometry as rightMouseDown. It proves lifecycle refusal, not CGEvent
        // delivery; normal consumer acceptance drives the real right button.
        if (eventKind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_CONTEXT_MENU_REQUEST) {
            if (!ctx.composableSceneOverlay || nodeIndex >= ctx.composableSceneOverlay.nodes.count) return;
            CJGuiInternalComposableSceneNode *node = ctx.composableSceneOverlay.nodes[nodeIndex];
            NSRect visual = CjguiComposableVisualNodeRect(node);
            status = CjguiEnqueueComposableCapturedPointerInteraction(ctx, eventKind, node,
                NSMakePoint(NSMidX(visual), NSMidY(visual)), 0)
                ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            return;
        }
        if (eventKind < CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE || eventKind > CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL) {
            status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            return;
        }
        status = CjguiEnqueueComposableInteraction(ctx, eventKind, nodeIndex,
                                                   text ? [NSString stringWithUTF8String:text] : @"", NSMakeRange(0, 0))
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_arm_midwork_composable_event(uint64_t sourceSession,
                                                           uint64_t targetSession,
                                                           uint32_t targetNodeIndex,
                                                           uint32_t eventKind,
                                                           const char *text,
                                                           uint32_t delayMicros) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *source = CjguiLookupSession(sourceSession);
        CJGuiInternalSession *target = CjguiLookupSession(targetSession);
        if (!source || !target || !source.composableSceneOverlay ||
            targetNodeIndex >= target.composableNodes.count ||
            eventKind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
            delayMicros > 50000 || !text) return;
        NSString *payload = [NSString stringWithUTF8String:text];
        if (!payload) return;
        source.testMidworkEpoch += 1;
        source.testMidworkArmed = YES;
        source.testMidworkTargetSession = targetSession;
        source.testMidworkTargetIndex = targetNodeIndex;
        source.testMidworkEventKind = eventKind;
        source.testMidworkText = payload;
        source.testMidworkDelayMicros = delayMicros;
        source.testMidworkAStartMicros = 0;
        source.testMidworkAEndMicros = 0;
        source.testMidworkProducerReadyMicros = 0;
        source.testMidworkProducerPostMicros = 0;
        source.testMidworkNativeEnqueueMicros = 0;
        source.testMidworkEnqueueStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_release_midwork_composable_event(uint64_t sourceSession) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *source = CjguiLookupSession(sourceSession);
        if (!source || !source.testMidworkArmed) return;
        source.testMidworkArmed = NO;
        uint64_t epoch = source.testMidworkEpoch;
        uint64_t targetToken = source.testMidworkTargetSession;
        uint32_t targetIndex = source.testMidworkTargetIndex;
        uint32_t eventKind = source.testMidworkEventKind;
        NSString *payload = [source.testMidworkText copy] ?: @"";
        uint32_t delayMicros = source.testMidworkDelayMicros;
        source.testMidworkProducerReadyMicros = CjguiMonotonicMicros();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delayMicros * NSEC_PER_USEC),
                       dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            uint64_t posted = CjguiMonotonicMicros();
            dispatch_async(dispatch_get_main_queue(), ^{
                CJGuiInternalSession *liveSource = CjguiLookupSession(sourceSession);
                if (!liveSource || liveSource.testMidworkEpoch != epoch) return;
                liveSource.testMidworkProducerPostMicros = posted;
                CJGuiInternalSession *target = CjguiLookupSession(targetToken);
                liveSource.testMidworkEnqueueStatus = target &&
                    CjguiEnqueueComposableInteraction(target, eventKind, targetIndex,
                                                      payload, NSMakeRange(0, 0))
                    ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                liveSource.testMidworkNativeEnqueueMicros = CjguiMonotonicMicros();
            });
        });
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_arm_submit_gate(
    uint64_t sourceSession, uint32_t holdMicros) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *source = CjguiLookupSession(sourceSession);
        if (!source || holdMicros < 1000 || holdMicros > 50000) return;
        source.testSubmitGateArmed = YES;
        source.testSubmitGateHoldMicros = holdMicros;
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_midwork_composable_event_timing(uint64_t sourceSession,
                                                              uint64_t *outAStartMicros,
                                                              uint64_t *outAEndMicros,
                                                              uint64_t *outProducerReadyMicros,
                                                              uint64_t *outProducerPostMicros,
                                                              uint64_t *outNativeEnqueueMicros,
                                                              int32_t *outEnqueueStatus) {
    if (!outAStartMicros || !outAEndMicros || !outProducerReadyMicros ||
        !outProducerPostMicros || !outNativeEnqueueMicros || !outEnqueueStatus)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *source = CjguiLookupSession(sourceSession);
        if (!source) return;
        *outAStartMicros = source.testMidworkAStartMicros;
        *outAEndMicros = source.testMidworkAEndMicros;
        *outProducerReadyMicros = source.testMidworkProducerReadyMicros;
        *outProducerPostMicros = source.testMidworkProducerPostMicros;
        *outNativeEnqueueMicros = source.testMidworkNativeEnqueueMicros;
        *outEnqueueStatus = source.testMidworkEnqueueStatus;
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_monotonic_micros(uint64_t *outMicros) {
    if (!outMicros) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outMicros = CjguiMonotonicMicros();
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_send_composable_pointer(uint64_t session, uint32_t phase, float pointX, float pointY) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!isfinite(pointX) || !isfinite(pointY)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSPoint point = NSMakePoint(pointX, pointY);
    if (phase == 1) {
        CJGuiInternalComposableSceneNode *node = [overlay nodeAtPoint:point];
        return node && [overlay beginPointerCaptureForNode:node atPoint:point]
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (phase == 2) {
        return [overlay updatePointerCaptureAtPoint:point]
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (phase == 3 || phase == 4) {
        if (!overlay.pointerCaptureActive) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        if (phase == 4) [overlay tracePointerCaptureCancellation:@"test_pointer_cancel"];
        [overlay endPointerCaptureAtPoint:point cancelled:phase == 4];
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

// Test-only: simulates the modifier state a real pointer event would carry
// (`mouseDown:`/`mouseUp:` set exactly this field from NSEvent.modifierFlags).
// It lets a probe drive the production pointer activation path through
// CjguiStampPointerModifiersOnQueuedInteraction without posting a synthetic
// AppKit event, so the native -> queue -> FFI -> window -> controller payload
// can be asserted directly.
void cjgui_internal_renderer_test_set_pointer_modifiers(uint64_t session, int64_t modifierFlags) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return;
    ctx.pointerModifierFlags = modifierFlags;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_activate_composable_point(uint64_t session, float pointX, float pointY) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!isfinite(pointX) || !isfinite(pointY)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *node = [overlay nodeAtPoint:NSMakePoint(pointX, pointY)];
    if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSPoint point = NSMakePoint(pointX, pointY);
    // This testing seam exercises the production physical press/release
    // contract rather than preserving the retired immediate-on-down action.
    [overlay mouseDownAtPoint:point];
    [overlay completePressAtPoint:point];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_actual_activation_pair(
    uint64_t session, uint64_t nodeId) {
    if (!CjguiIsMainThread()) {
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiTestHookOnMainThread(^{ status = cjgui_internal_renderer_test_actual_activation_pair(session, nodeId); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneNode *node = nil;
    for (CJGuiInternalComposableSceneNode *value in ctx.composableNodes)
        if (value.node.nodeId == nodeId) { node = value; break; }
    if (!node) return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    NSUInteger first = ctx.pendingInteractions.count;
    // Exact producer used by accessibilityPerformPress; no events or prefix
    // members are constructed by this test seam.
    [ctx.composableSceneOverlay accessibilityPerformPressForNode:node];
    BOOL pair = ctx.pendingInteractions.count == first + 2 &&
        ctx.pendingInteractions[first].activationPrefix.ordinal == 1 &&
        ctx.pendingInteractions[first + 1].activationPrefix.ordinal == 2;
    if (pair) {
        ctx.testActivationPairSecond = ctx.pendingInteractions[first + 1];
        ctx.testActivationPairFrozenPrefix = ctx.testActivationPairSecond.activationPrefix;
        ctx.testActivationPairReleased = NO;
        ctx.testActivationPairHoldHits = 0;
        ctx.testActivationPairSecondDequeues = 0;
        ctx.testActivationPairRefreshDecision = 0;
    }
    fprintf(stderr, "ACTUAL_PAIR_CONTROL phase=producer tid=%llu mono_ns=%llu first=%lu count=%lu pair=%d generation=%llu nonce=%llu origin=%llu\n",
        (unsigned long long)CjguiCurrentNativeThreadId(), (unsigned long long)CjguiOwnerTraceNanoseconds(),
        (unsigned long)first, (unsigned long)ctx.pendingInteractions.count, pair,
        (unsigned long long)ctx.sessionGeneration,
        (unsigned long long)ctx.testActivationPairFrozenPrefix.nonce,
        (unsigned long long)ctx.testActivationPairFrozenPrefix.sceneVersion);
    return pair ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

static BOOL CjguiTestActualPairSecondAtHead(CJGuiInternalSession *ctx) {
    if (!ctx || !ctx.testActivationPairSecond ||
        ctx.pendingInteractions.firstObject != ctx.testActivationPairSecond) return NO;
    CjguiInternalActivationPrefix actual = ctx.testActivationPairSecond.activationPrefix;
    CjguiInternalActivationPrefix frozen = ctx.testActivationPairFrozenPrefix;
    return actual.ordinal == 2 && actual.sessionGeneration == ctx.sessionGeneration &&
        actual.sessionGeneration == frozen.sessionGeneration && actual.nonce == frozen.nonce &&
        actual.sceneVersion == frozen.sceneVersion && actual.nodeId == frozen.nodeId &&
        actual.resourceId == frozen.resourceId && actual.nodeKind == frozen.nodeKind &&
        actual.bindingEpoch == frozen.bindingEpoch && actual.secondKind == frozen.secondKind;
}

void cjgui_internal_renderer_test_actual_pair_owner_marker(uint64_t session, uint64_t kind,
    uint64_t revision, uint64_t scene, uint64_t node) {
    fprintf(stderr, "ACTUAL_PAIR_CONTROL phase=cj_callback session=%llu kind=%llu revision=%llu scene=%llu node=%llu turn=%llu owner_tid=%llu mono_ns=%llu\n",
        (unsigned long long)session, (unsigned long long)kind, (unsigned long long)revision,
        (unsigned long long)scene, (unsigned long long)node,
        (unsigned long long)CjguiOwnerTraceCurrentTurn(),
        (unsigned long long)CjguiCurrentNativeThreadId(),
        (unsigned long long)CjguiOwnerTraceNanoseconds());
}

// Test-only observation is called from instrumented copies of the real Cj
// window. It records an admitted refresh or an explicit actual-prefix hold;
// a budget yield and a pending present are never labelled a refresh decision.
void cjgui_internal_renderer_test_actual_pair_refresh_decision(uint64_t session, uint64_t decision) {
    uint64_t ownerThread = CjguiCurrentNativeThreadId();
    uint64_t ownerTurn = CjguiOwnerTraceCurrentTurn();
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!CjguiTestActualPairSecondAtHead(ctx) || ctx.testActivationPairReleased ||
            (decision != 1 && decision != 2)) return;
        ctx.testActivationPairRefreshDecision = decision;
        fprintf(stderr, "ACTUAL_PAIR_CONTROL phase=refresh_decision decision=%llu generation=%llu nonce=%llu scene=%llu turn=%llu owner_tid=%llu main_tid=%llu mono_ns=%llu\n",
            (unsigned long long)decision, (unsigned long long)ctx.sessionGeneration,
            (unsigned long long)ctx.testActivationPairFrozenPrefix.nonce,
            (unsigned long long)ctx.composableSceneVersion, (unsigned long long)ownerTurn,
            (unsigned long long)ownerThread, (unsigned long long)CjguiCurrentNativeThreadId(),
            (unsigned long long)CjguiOwnerTraceNanoseconds());
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_actual_pair_snapshot(
    uint64_t session, uint64_t *values, uint32_t count) {
    if (!values || count != 8) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(values, 0, sizeof(uint64_t) * count);
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) return;
        values[0] = ctx.sessionGeneration;
        values[1] = ctx.testActivationPairFrozenPrefix.nonce;
        values[2] = ctx.testActivationPairFrozenPrefix.sceneVersion;
        values[3] = ctx.composableSceneVersion;
        values[4] = ctx.testActivationPairHoldHits;
        values[5] = ctx.testActivationPairSecondDequeues;
        values[6] = ctx.testActivationPairRefreshDecision;
        values[7] = CjguiTestActualPairSecondAtHead(ctx) ? 1 : 0;
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_actual_pair_release(
    uint64_t session, uint64_t generation, uint64_t nonce) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!CjguiTestActualPairSecondAtHead(ctx) || ctx.testActivationPairReleased ||
            ctx.sessionGeneration != generation || ctx.testActivationPairFrozenPrefix.nonce != nonce ||
            ctx.testActivationPairHoldHits == 0 || ctx.testActivationPairRefreshDecision == 0) return;
        ctx.testActivationPairReleased = YES;
        fprintf(stderr, "ACTUAL_PAIR_CONTROL phase=release generation=%llu nonce=%llu origin=%llu accepted=%llu head_original=1 tid=%llu mono_ns=%llu\n",
            (unsigned long long)generation, (unsigned long long)nonce,
            (unsigned long long)ctx.testActivationPairFrozenPrefix.sceneVersion,
            (unsigned long long)ctx.composableSceneVersion,
            (unsigned long long)CjguiCurrentNativeThreadId(),
            (unsigned long long)CjguiOwnerTraceNanoseconds());
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_send_composable_mouse(uint64_t session, uint32_t phase, float pointX, float pointY) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        status = ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        return;
    }
    if (!isfinite(pointX) || !isfinite(pointY)) { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; return; }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSPoint point = NSMakePoint(pointX, pointY);
    if (phase == 1) {
        [overlay mouseDownAtPoint:point];
        { status = CJGUI_INTERNAL_RENDERER_OK; return; }
    }
    if (phase == 2) {
        if (overlay.pointerCaptureActive) {
            { status = [overlay updatePointerCaptureAtPoint:point]
                ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; return; }
        }
        if (overlay.pressedNodeId == 0) { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; return; }
        [overlay updateHoverAtPoint:point];
        CJGuiInternalComposableSceneNode *pressed = [overlay pressedPressableNode];
        CJGuiInternalComposableSceneNode *hit = [overlay nodeAtPoint:point];
        if (pressed && (!hit || hit.node.nodeId != pressed.node.nodeId ||
            hit.node.resourceId != pressed.node.resourceId || hit.node.nodeKind != pressed.node.nodeKind)) {
            [overlay cancelPressAtPoint:point];
        }
        { status = CJGUI_INTERNAL_RENDERER_OK; return; }
    }
    if (phase == 3) {
        if (overlay.pointerCaptureActive) {
            [overlay endPointerCaptureAtPoint:point cancelled:NO];
            { status = CJGUI_INTERNAL_RENDERER_OK; return; }
        }
        if (overlay.pressedNodeId == 0) {
            [overlay clearDraggingSelection];
            { status = CJGUI_INTERNAL_RENDERER_OK; return; }
        }
        [overlay updateHoverAtPoint:point];
        [overlay completePressAtPoint:point];
        { status = CJGUI_INTERNAL_RENDERER_OK; return; }
    }
    if (phase == 4) {
        if (overlay.pointerCaptureActive) {
            [overlay tracePointerCaptureCancellation:@"interaction_cancel"];
            [overlay endPointerCaptureAtPoint:point cancelled:YES];
            { status = CJGUI_INTERNAL_RENDERER_OK; return; }
        }
        if (overlay.pressedNodeId == 0) { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; return; }
        [overlay cancelPressAtPoint:point];
        { status = CJGUI_INTERNAL_RENDERER_OK; return; }
    }
    { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; return; }
    });
    return status;
}

#ifdef CJGUI_INTERNAL_TESTING
CjguiInternalRendererStatus
cjgui_internal_renderer_test_arm_pending_selection_pointer_update(
    uint64_t session, float pointX, float pointY) {
    if (!isfinite(pointX) || !isfinite(pointY)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || !ctx.composableSceneOverlay) {
            status = ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        gCjguiTestPendingSelectionUpdateSession = session;
        gCjguiTestPendingSelectionUpdatePoint = NSMakePoint(pointX, pointY);
        gCjguiTestPendingSelectionUpdateArmed = YES;
        gCjguiTestPendingSelectionUpdateConsumed = NO;
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

int32_t
cjgui_internal_renderer_test_pending_selection_pointer_update_consumed(uint64_t session) {
    __block int32_t consumed = 0;
    CjguiTestHookOnMainThread(^{
        if (gCjguiTestPendingSelectionUpdateSession == session &&
            gCjguiTestPendingSelectionUpdateConsumed) consumed = 1;
    });
    return consumed;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_caret_confirmation_pending_once(
    uint64_t session, uint32_t command) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if(command==1 || command==3) { ctx.testCaretConfirmationPendingOnce=command;ctx.testCaretConfirmationHoldCount=0;return 0; }
        if(command==4) { ctx.testCaretBindRejectOnce=YES;ctx.testCaretConfirmationHoldCount=0;return 0; }
        if(command==2) return ctx.testCaretConfirmationHoldCount;
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_selection_finalizing_pending_once(
    uint64_t session, uint32_t command) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (command==0) { ctx.testHoldSelectionFinalizingOnce=NO;ctx.testHoldSelectionFinalizing=NO;return 0; }
        if (command==1) { ctx.testHoldSelectionFinalizingOnce=YES;ctx.testSelectionFinalizingHoldCount=0;return 0; }
        if (command==2) return ctx.testSelectionFinalizingHoldCount;
        if (command==3) { ctx.testHoldSelectionFinalizing=YES;ctx.testSelectionFinalizingHoldCount=0;return 0; }
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    });
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_arm_selection_geometry_rejection(uint64_t session) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || !ctx.composableSceneOverlay) {
            status = ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        gCjguiTestSelectionGeometryRejectSession = session;
        gCjguiTestSelectionGeometryRejectArmed = YES;
        gCjguiTestSelectionGeometryRejectConsumed = NO;
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

int32_t
cjgui_internal_renderer_test_selection_geometry_rejection_consumed(uint64_t session) {
    __block int32_t consumed = 0;
    CjguiTestHookOnMainThread(^{
        if (gCjguiTestSelectionGeometryRejectSession == session &&
            gCjguiTestSelectionGeometryRejectConsumed) consumed = 1;
    });
    return consumed;
}
#endif

CjguiInternalRendererStatus
cjgui_internal_renderer_test_cancel_composable_platform_interaction(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    // `windowDidResignKey:` invokes this exact overlay method in production.
    // Keep the seam at that boundary instead of emulating a distinct test
    // event, so the press cancellation and FIFO event are identical.
    [ctx.composableSceneOverlay cancelPointerCaptureForPlatformLoss];
    return CJGUI_INTERNAL_RENDERER_OK;
}

// This test producer uses the existing live proxy, without a focus change,
// input-authority fabrication or helper-side writable pre-filter.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_insert_actual_composable_proxy(uint64_t session, const char *text) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        NSString *committed = text ? [NSString stringWithUTF8String:text] : nil;
        if (!ctx || !overlay || !committed ||
            (![overlay activeFocusableNode] && !(overlay.sourceInputParked &&
                CjguiResidentTextSourceMatchesActual(ctx,ctx.residentTextSource))) ||
            !CjguiInputProxyIsFirstResponder(overlay)) return;
        [overlay.inputProxy insertText:committed replacementRange:NSMakeRange(NSNotFound, 0)];
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

// Invoke the real proxy/delegate producers, without a helper pre-filtering
// the read-only declaration. Each producer must refuse before FIFO retention.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_readonly_proxy_mutations(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!ctx || !overlay || !CjguiAcceptedTextWriteIsReadOnly(ctx) ||
        overlay.inputProxy.editable || !overlay.inputProxy.selectable ||
        !CjguiInputProxyIsFirstResponder(overlay)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSString *before = [overlay.inputProxy.string copy];
    NSRange selection = overlay.inputProxy.selectedRange;
    NSUInteger pending = CjguiPendingInteractionOccupancy(ctx);
    NSUInteger retained = ctx.selectionTransferCapsule.retainedInputs.count;
    [overlay.inputProxy insertText:@"FORBIDDEN" replacementRange:NSMakeRange(NSNotFound, 0)];
    [overlay.inputProxy setMarkedText:@"FORBIDDEN" selectedRange:NSMakeRange(0, 1)
        replacementRange:NSMakeRange(NSNotFound, 0)];
    BOOL replacement = [overlay textView:overlay.inputProxy
        shouldChangeTextInRange:selection replacementString:@"FORBIDDEN_PASTE"];
    [overlay.inputProxy deleteBackward:nil];
    BOOL deletion = [overlay textView:overlay.inputProxy doCommandBySelector:@selector(deleteForward:)];
    if (replacement || !deletion || overlay.inputProxy.hasMarkedText ||
        ![before isEqualToString:overlay.inputProxy.string] ||
        !NSEqualRanges(selection, overlay.inputProxy.selectedRange) ||
        pending != CjguiPendingInteractionOccupancy(ctx) ||
        retained != ctx.selectionTransferCapsule.retainedInputs.count)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_edit_composable_text(uint64_t session, uint32_t nodeIndex, const char *text) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || nodeIndex >= ctx.composableNodes.count) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    uint32_t kind = node.node.nodeKind;
    if (node.node.isInteractive == 0 || node.node.isReadOnly != 0 ||
        (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *committed = text ? [NSString stringWithUTF8String:text] : @"";
    if (!committed) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (overlay.activeNodeId != node.node.nodeId || overlay.activeNodeResourceId != node.node.resourceId ||
        overlay.activeNodeKind != node.node.nodeKind) {
        [overlay mouseDownForNode:node];
    }
    overlay.inputProxy.selectedRange = NSMakeRange(0, overlay.inputProxy.string.length);
    [overlay.inputProxy insertText:committed replacementRange:NSMakeRange(NSNotFound, 0)];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_matches(uint64_t session, const char *expected) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSString *expectedValue = expected ? [NSString stringWithUTF8String:expected] : @"";
    if (!expectedValue || !ctx.composableSceneOverlay.inputProxy) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return [ctx.composableSceneOverlay.inputProxy.string isEqualToString:expectedValue]
        ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_multiline_fallback_runs(uint64_t session,
                                                                 uint32_t *outExpectedFallbackRuns,
                                                                 uint32_t *outMismatchedRuns) {
    if (!outExpectedFallbackRuns || !outMismatchedRuns) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outExpectedFallbackRuns = 0;
    *outMismatchedRuns = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalComposableSceneOverlay *overlay = ctx ? ctx.composableSceneOverlay : nil;
    if (!overlay || overlay.activeNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        !overlay.activeTextBaseFont || !overlay.inputProxy) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSTextStorage *storage = overlay.inputProxy.textStorage;
    NSString *value = storage.string ?: @"";
    if (value.length == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSFont *baseFont = overlay.activeTextBaseFont;
    uint64_t expectedFallbackRuns = 0;
    uint64_t mismatchedRuns = 0;
    for (NSUInteger location = 0; location < value.length;) {
        NSRange range = [value rangeOfComposedCharacterSequenceAtIndex:location];
        CTFontRef expected = CTFontCreateForString((__bridge CTFontRef)baseFont,
                                                   (__bridge CFStringRef)value,
                                                   CFRangeMake(range.location, range.length));
        NSFont *actual = [storage attribute:NSFontAttributeName atIndex:range.location effectiveRange:NULL];
        if (!expected || !actual) {
            mismatchedRuns += 1;
        } else {
            NSFont *resolved = (__bridge NSFont *)expected;
            if (![resolved isEqual:baseFont]) expectedFallbackRuns += 1;
            if (![resolved isEqual:actual]) mismatchedRuns += 1;
        }
        if (expected) CFRelease(expected);
        location = NSMaxRange(range);
    }
    *outExpectedFallbackRuns = (uint32_t)MIN(expectedFallbackRuns, UINT32_MAX);
    *outMismatchedRuns = (uint32_t)MIN(mismatchedRuns, UINT32_MAX);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_insert_composable_text(uint64_t session, uint32_t nodeIndex, const char *text) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || nodeIndex >= ctx.composableNodes.count) {
        status = ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return;
    }
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    uint32_t kind = node.node.nodeKind;
    if (node.node.isInteractive == 0 || node.node.isReadOnly != 0 ||
        (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)) {
        status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; return;
    }
    NSString *committed = text ? [NSString stringWithUTF8String:text] : @"";
    if (!committed) { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; return; }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (overlay.activeNodeId != node.node.nodeId || overlay.activeNodeResourceId != node.node.resourceId ||
        overlay.activeNodeKind != node.node.nodeKind) {
        [overlay mouseDownForNode:node];
    }
#ifdef CJGUI_INTERNAL_TESTING
    ctx.testComposableTextDelegateMicros = 0;
    ctx.testComposableSelectionDelegateMicros = 0;
    ctx.testComposableEventEnqueueMicros = 0;
    ctx.testComposableAccessibilityMicros = 0;
    uint64_t started = CjguiMonotonicMicros();
#endif
    [overlay.inputProxy insertText:committed replacementRange:NSMakeRange(NSNotFound, 0)];
#ifdef CJGUI_INTERNAL_TESTING
    ctx.testComposableInputMutationMicros = CjguiMonotonicMicros() - started;
#endif
    status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_delete_composable_text(uint64_t session, uint32_t nodeIndex) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || nodeIndex >= ctx.composableNodes.count) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    uint32_t kind = node.node.nodeKind;
    if (node.node.isInteractive == 0 || node.node.isReadOnly != 0 ||
        (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (overlay.activeNodeId != node.node.nodeId || overlay.activeNodeResourceId != node.node.resourceId ||
        overlay.activeNodeKind != node.node.nodeKind) {
        [overlay mouseDownForNode:node];
    }
    if (overlay.inputProxy.selectedRange.location == 0 && overlay.inputProxy.selectedRange.length == 0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#ifdef CJGUI_INTERNAL_TESTING
    ctx.testComposableTextDelegateMicros = 0;
    ctx.testComposableSelectionDelegateMicros = 0;
    ctx.testComposableEventEnqueueMicros = 0;
    ctx.testComposableAccessibilityMicros = 0;
    uint64_t started = CjguiMonotonicMicros();
#endif
    [overlay.inputProxy deleteBackward:nil];
#ifdef CJGUI_INTERNAL_TESTING
    ctx.testComposableInputMutationMicros = CjguiMonotonicMicros() - started;
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_marked_text(uint64_t session, uint32_t nodeIndex, const char *text) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || nodeIndex >= ctx.composableNodes.count) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    uint32_t kind = node.node.nodeKind;
    if (node.node.isInteractive == 0 || node.node.isReadOnly != 0 ||
        (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *marked = text ? [NSString stringWithUTF8String:text] : @"";
    if (!marked) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    [overlay mouseDownForNode:node];
    [overlay.inputProxy setMarkedText:marked
                        selectedRange:NSMakeRange(marked.length, 0)
                     replacementRange:NSMakeRange(NSNotFound, 0)];
    return overlay.inputProxy.hasMarkedText ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_commit_composable_marked_text(uint64_t session, const char *text) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSString *committed = text ? [NSString stringWithUTF8String:text] : @"";
    if (!committed || !ctx.composableSceneOverlay.inputProxy.hasMarkedText) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    [ctx.composableSceneOverlay.inputProxy insertText:committed replacementRange:NSMakeRange(NSNotFound, 0)];
    return ctx.composableSceneOverlay.inputProxy.hasMarkedText ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_marked_text_ex(uint64_t session, uint32_t nodeIndex,
                                                            const char *text, uint32_t innerStart,
                                                            uint32_t innerEnd, int64_t replacementStart,
                                                            int64_t replacementLength) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || nodeIndex >= ctx.composableNodes.count) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    uint32_t kind = node.node.nodeKind;
    if (node.node.isInteractive == 0 || node.node.isReadOnly != 0 ||
        (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (innerEnd < innerStart) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSString *marked = text ? [NSString stringWithUTF8String:text] : @"";
    if (!marked) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSRange replacement = replacementStart < 0
        ? NSMakeRange(NSNotFound, 0)
        : NSMakeRange((NSUInteger)replacementStart, (NSUInteger)MAX((int64_t)0, replacementLength));
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    [overlay mouseDownForNode:node];
    [overlay.inputProxy setMarkedText:marked
                        selectedRange:NSMakeRange(innerStart, innerEnd - innerStart)
                     replacementRange:replacement];
    return overlay.inputProxy.hasMarkedText ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_unmark_composable_marked_text(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.composableSceneOverlay.inputProxy) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!ctx.composableSceneOverlay.inputProxy.hasMarkedText) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    [ctx.composableSceneOverlay.inputProxy unmarkText];
    return ctx.composableSceneOverlay.inputProxy.hasMarkedText ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_cancel_composable_marked_text(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.composableSceneOverlay.inputProxy) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!ctx.composableSceneOverlay.inputProxy.hasMarkedText) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // The input source's own cancellation shape: an empty marked string
    // removes the preedit and inserts nothing.
    [ctx.composableSceneOverlay.inputProxy setMarkedText:@""
                                          selectedRange:NSMakeRange(0, 0)
                                       replacementRange:NSMakeRange(NSNotFound, 0)];
    return ctx.composableSceneOverlay.inputProxy.hasMarkedText ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_press_composable_node(uint64_t session, uint32_t nodeIndex) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || nodeIndex >= ctx.composableNodes.count) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    if (node.node.isInteractive == 0 || node.node.isReadOnly != 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    [ctx.composableSceneOverlay mouseDownForNode:node];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_queue_composable_selection(uint64_t session, uint32_t nodeIndex,
                                                          uint32_t selectionStart,
                                                          uint32_t selectionEnd) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || nodeIndex >= ctx.composableNodes.count)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        node.node.isInteractive == 0 || node.node.isReadOnly != 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (overlay.activeNodeId != node.node.nodeId || overlay.activeNodeResourceId != node.node.resourceId ||
        overlay.activeNodeKind != node.node.nodeKind)
        [overlay mouseDownForNode:node];
    if (selectionEnd < selectionStart || selectionEnd > overlay.inputProxy.string.length)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSRange selection = CjguiComposedSelection(overlay.inputProxy.string, selectionStart, selectionEnd);
    overlay.inputProxy.selectedRange = selection;
    if (!CjguiEnqueueComposableInteraction(ctx,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED,
            node.index, @"", selection))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    NSRect rect = CjguiComposableRect(node, overlay);
    CjguiStampPointerPositionOnQueuedInteraction(ctx,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED,
        node.index, NSMakePoint(NSMidX(rect), NSMidY(rect)));
    CjguiStampPointerModifiersOnQueuedInteraction(ctx,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED, node.index);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_confirm_source_handoff_selection(uint64_t session,
                                                                uint32_t selectionStart,
    uint32_t selectionEnd) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiInstalledRangeState *state = ctx.sourceHandoffProvisional;
    if (!state) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    return cjgui_internal_renderer_source_handoff_confirm_selection(session, state.candidate.nonce,
        selectionStart, selectionEnd);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_selection(uint64_t session, uint32_t nodeIndex,
                                                       uint32_t selectionStart, uint32_t selectionEnd) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || nodeIndex >= ctx.composableNodes.count) {
        status = ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        return;
    }
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    uint32_t kind = node.node.nodeKind;
    if (node.node.isInteractive == 0 ||
        (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)) {
        status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        return;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (overlay.activeNodeId != node.node.nodeId || overlay.activeNodeIndex != node.index ||
        overlay.activeNodeResourceId != node.node.resourceId || overlay.activeNodeKind != node.node.nodeKind ||
        overlay.activeProjectionVersion != node.node.projectionVersion) {
        [overlay mouseDownForNode:node];
    }
    overlay.inputProxy.selectedRange = CjguiComposedSelection(overlay.inputProxy.string,
                                                                selectionStart, selectionEnd);
    status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_selection(uint64_t session,
                                                  uint32_t *outSelectionStart,
                                                  uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0;
    *outSelectionEnd = 0;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        status = ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        return;
    }
    NSRange selection = ctx.composableSceneOverlay.inputProxy.selectedRange;
    if (selection.location > UINT32_MAX || NSMaxRange(selection) > UINT32_MAX) {
        status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        return;
    }
    *outSelectionStart = (uint32_t)selection.location;
    *outSelectionEnd = (uint32_t)NSMaxRange(selection);
    status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_drag_composable_text_selection(uint64_t session, uint32_t nodeIndex,
                                                             float startX, float startY, float endX, float endY,
                                                             uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0; *outSelectionEnd = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_drag_composable_text_selection(
                session, nodeIndex, startX, startY, endX, endY, outSelectionStart, outSelectionEnd);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window || nodeIndex >= ctx.composableNodes.count) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneNode *node = ctx.composableNodes[nodeIndex];
    uint32_t kind = node.node.nodeKind;
    if (node.node.isInteractive == 0 || node.node.isReadOnly != 0 ||
        (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
         kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown
                                        location:NSMakePoint(startX, startY)
                                   modifierFlags:0 timestamp:0.0 windowNumber:ctx.window.windowNumber
                                        context:nil eventNumber:1 clickCount:1 pressure:1.0];
    NSEvent *drag = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged
                                        location:NSMakePoint(endX, endY)
                                   modifierFlags:0 timestamp:0.01 windowNumber:ctx.window.windowNumber
                                        context:nil eventNumber:1 clickCount:1 pressure:1.0];
    NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp
                                      location:NSMakePoint(endX, endY)
                                 modifierFlags:0 timestamp:0.02 windowNumber:ctx.window.windowNumber
                                      context:nil eventNumber:1 clickCount:1 pressure:0.0];
    if (!down || !drag || !up) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    [overlay mouseDown:down]; [overlay mouseDragged:drag]; [overlay mouseUp:up];
    *outSelectionStart = (uint32_t)MIN(overlay.inputProxy.selectedRange.location, UINT32_MAX);
    *outSelectionEnd = (uint32_t)MIN(NSMaxRange(overlay.inputProxy.selectedRange), UINT32_MAX);
    return *outSelectionEnd > *outSelectionStart ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_send_composable_key(uint64_t session, uint16_t keyCode,
                                                  uint64_t modifiers, uint64_t *outFocusedNodeId) {
    if (!outFocusedNodeId) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outFocusedNodeId = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_send_composable_key(session, keyCode, modifiers, outFocusedNodeId);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSString *characters = keyCode == 48 ? @"\t" : (keyCode == 49 ? @" " : (keyCode == 1 ? @"s" :
        (keyCode == 40 ? @"k" : (keyCode == 0 ? @"a" : (keyCode == 51 ? @"\b" :
        (keyCode == 53 ? @"\033" : @"\r"))))));
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                 modifierFlags:(NSEventModifierFlags)modifiers timestamp:0.0
                                      windowNumber:ctx.window.windowNumber context:nil characters:characters
                         charactersIgnoringModifiers:characters isARepeat:NO keyCode:keyCode];
    if (!event) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSResponder *responder = ctx.window.firstResponder;
    if (CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay)) [ctx.composableSceneOverlay.inputProxy keyDown:event];
    else [ctx.composableSceneOverlay keyDown:event];
    *outFocusedNodeId = ctx.composableSceneOverlay.activeNodeId;
    return *outFocusedNodeId == 0 ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_dispatch_composable_key_through_application(
    uint64_t session, uint16_t keyCode, uint64_t modifiers, uint64_t *outFocusedNodeId,
    uint32_t *outRouteFlags) {
    if (!outFocusedNodeId || !outRouteFlags) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outFocusedNodeId = 0;
    *outRouteFlags = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_dispatch_composable_key_through_application(
                session, keyCode, modifiers, outFocusedNodeId, outRouteFlags);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window || !ctx.app) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    // Bit 0: session application exists; 1: target is key; 2: app key window
    // is target; 3: target responder is the composable overlay; 4: that
    // overlay received the event from NSApplication dispatch.
    *outRouteFlags |= 1u;
    if (ctx.window.isKeyWindow) *outRouteFlags |= 2u;
    if (ctx.app.keyWindow == ctx.window) *outRouteFlags |= 4u;
    if (ctx.window.firstResponder == ctx.composableSceneOverlay) *outRouteFlags |= 8u;
    unichar arrow = keyCode == 123 ? NSLeftArrowFunctionKey :
        (keyCode == 124 ? NSRightArrowFunctionKey :
         (keyCode == 126 ? NSUpArrowFunctionKey : NSDownArrowFunctionKey));
    NSString *characters = [NSString stringWithCharacters:&arrow length:1];
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                 modifierFlags:(NSEventModifierFlags)modifiers timestamp:0.0
                                      windowNumber:ctx.window.windowNumber context:nil characters:characters
                         charactersIgnoringModifiers:characters isARepeat:NO keyCode:keyCode];
    if (!event) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t receiptsBefore = ctx.composableSceneOverlay.testKeyDownReceiptCount;
#endif
    [ctx.app sendEvent:event];
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.composableSceneOverlay.testKeyDownReceiptCount > receiptsBefore) *outRouteFlags |= 16u;
#endif
    *outFocusedNodeId = ctx.composableSceneOverlay.activeNodeId;
    return (*outRouteFlags & 16u) != 0 && *outFocusedNodeId != 0 ?
        CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_capture_composable_accessibility_action(uint64_t session, uint32_t nodeIndex) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_capture_composable_accessibility_action(session, nodeIndex);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || nodeIndex >= ctx.composableNodes.count) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
#ifdef CJGUI_INTERNAL_TESTING
    CJGuiInternalComposableAccessibilityAction *action =
        [ctx.composableSceneOverlay accessibilityActionForNode:ctx.composableNodes[nodeIndex]];
    if (!action) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx.testCapturedComposableAccessibilityAction = action;
    return CJGUI_INTERNAL_RENDERER_OK;
#else
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
#endif
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_captured_composable_accessibility_action(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_invoke_captured_composable_accessibility_action(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
#ifdef CJGUI_INTERNAL_TESTING
    CJGuiInternalComposableAccessibilityAction *action = ctx.testCapturedComposableAccessibilityAction;
    if (!action) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return [action accessibilityPerformPress] ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
#else
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
#endif
}

#ifdef CJGUI_INTERNAL_TESTING
// Fault only members that the existing production AX entry already queued.
// No input action, focus repair, or synthetic pointer edge is produced here.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_fault_actual_activation_pair(uint64_t session,uint32_t fault) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        NSUInteger n=ctx.pendingInteractions.count;
        if (n<2 || fault<1 || fault>7) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CJGuiInternalQueuedInteraction *first=ctx.pendingInteractions[n-2],*last=ctx.pendingInteractions[n-1];
        CjguiInternalActivationPrefix a=first.activationPrefix,b=last.activationPrefix;
        if (first.kind!=31 || last.kind!=27 || !a.nonce || a.nonce!=b.nonce ||
            a.ordinal!=1 || b.ordinal!=2 || a.memberCount!=2 || b.memberCount!=2 ||
            a.secondKind!=27 || b.secondKind!=27) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (fault==1) [ctx.pendingInteractions removeObjectAtIndex:n-2];
        if (fault==2) [ctx.pendingInteractions exchangeObjectAtIndex:n-2 withObjectAtIndex:n-1];
        if (fault==3) [ctx.pendingInteractions addObject:last];
        if (fault==4) { a.bindingEpoch++;b.bindingEpoch++;first.activationPrefix=a;last.activationPrefix=b; }
        if (fault==5) { b.sessionGeneration++;last.activationPrefix=b; }
        if (fault==6) { b.resourceId++;last.activationPrefix=b;last.resourceId=b.resourceId; }
        if (fault==7) last.bindingEpoch=b.nonce;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
#endif

CjguiInternalRendererStatus
cjgui_internal_renderer_test_capture_composable_accessibility_action_for_node(uint64_t session, uint64_t nodeId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_capture_composable_accessibility_action_for_node(session, nodeId);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
#ifdef CJGUI_INTERNAL_TESTING
    // Resolve the accepted node by IDENTITY, then take the element the AX client
    // would reach. The press itself stays the production
    // `accessibilityPerformPress`, so the probe exercises the same entry a
    // desktop Accessibility client uses.
    CJGuiInternalComposableSceneNode *target = nil;
    for (CJGuiInternalComposableSceneNode *candidate in ctx.composableNodes) {
        if (candidate.node.nodeId == nodeId) {
            target = candidate;
            break;
        }
    }
    if (!target) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableAccessibilityAction *action =
        [ctx.composableSceneOverlay accessibilityActionForNode:target];
    if (!action) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx.testCapturedComposableAccessibilityAction = action;
    return CJGUI_INTERNAL_RENDERER_OK;
#else
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
#endif
}

#ifdef CJGUI_INTERNAL_TESTING
// Drive the actual NSClipView notification path, optionally through an AX
// reference retained before scene replacement. No viewport or owner is written.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_move_accessibility_scroll_proxy(
    uint64_t session, uint64_t nodeId, double delta, uint32_t captured) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__,
        ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        id action = captured ? ctx.testCapturedComposableAccessibilityAction : nil;
        if (!captured) for (id candidate in ctx.composableSceneOverlay.accessibilityActions) {
            if (((CJGuiInternalComposableAccessibilityAction *)candidate).node.node.nodeId == nodeId) {
                action = candidate; break;
            }
        }
        if (![action isKindOfClass:CJGuiInternalComposableAccessibilityScrollAreaView.class])
            return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
        CJGuiInternalComposableAccessibilityScrollAreaView *area = action;
        // Suppress the automatic notification, then deliver exactly one real
        // callback. This makes sub-point sequences deterministic under AppKit.
        area.syncingAcceptedScroll = YES;
        [area.contentView scrollToPoint:NSMakePoint(0, area.contentView.bounds.origin.y + delta)];
        area.syncingAcceptedScroll = NO;
        [area proxyBoundsDidChange:nil];
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
#endif

CjguiInternalRendererStatus
cjgui_internal_renderer_test_click_composable_point(uint64_t session, float pointX, float pointY) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_click_composable_point(session, pointX, pointY);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSPoint point = NSMakePoint(pointX, pointY);
    CJGuiInternalComposableSceneNode *node = [overlay nodeAtPoint:point];
    if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    [overlay mouseDownForNode:node atPoint:point];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_resize_composable_window(uint64_t session, uint64_t *outResizeVersion) {
    if (!outResizeVersion) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outResizeVersion = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_resize_composable_window(session, outResizeVersion);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || !ctx.view) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    const uint64_t before = ctx.resizeVersion;
    NSSize current = ctx.window.contentView.bounds.size;
    // NSWindow delivers its normal did-resize delegate notification
    // synchronously for this AppKit content-size change. Do not manufacture a
    // revision here: the test must fail if the ordinary callback did not run.
    [ctx.window setContentSize:NSMakeSize(MAX(200.0, current.width + 17.0),
                                          MAX(160.0, current.height + 11.0))];
    if (ctx.resizeVersion <= before) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outResizeVersion = ctx.resizeVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_content_size(uint64_t session, uint32_t width, uint32_t height,
                                                         uint32_t *outActualWidth, uint32_t *outActualHeight) {
    if (!outActualWidth || !outActualHeight || width < 1 || height < 1 || width > 4096 || height > 4096)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outActualWidth = 0; *outActualHeight = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_set_composable_content_size(session, width, height,
                                                                             outActualWidth, outActualHeight);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    [ctx.window setContentSize:NSMakeSize((CGFloat)width, (CGFloat)height)];
    NSSize actual = ctx.window.contentView.bounds.size;
    *outActualWidth = (uint32_t)MAX(0.0, floor(actual.width));
    *outActualHeight = (uint32_t)MAX(0.0, floor(actual.height));
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_viewport_size(uint64_t session, uint32_t width, uint32_t height,
                                                          uint32_t *outViewWidth, uint32_t *outViewHeight) {
    if (!outViewWidth || !outViewHeight || width < 1 || height < 1 || width > 4096 || height > 4096)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outViewWidth = 0; *outViewHeight = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_set_composable_viewport_size(session, width, height,
                                                                              outViewWidth, outViewHeight);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || !ctx.window)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    [ctx.view setFrameSize:NSMakeSize((CGFloat)width, (CGFloat)height)];
    [ctx.view setNeedsDisplay:YES];
    *outViewWidth = (uint32_t)MAX(0.0, floor(ctx.view.bounds.size.width));
    *outViewHeight = (uint32_t)MAX(0.0, floor(ctx.view.bounds.size.height));
    return CJGUI_INTERNAL_RENDERER_OK;
}

#ifdef CJGUI_INTERNAL_TESTING
CjguiInternalRendererStatus
cjgui_internal_renderer_test_toggle_composable_backing_scale(
    uint64_t session, uint64_t *outResizeVersion,
    double *outBeforeScale, double *outAfterScale,
    uint32_t *outDrawableWidth, uint32_t *outDrawableHeight) {
    if (!outResizeVersion || !outBeforeScale || !outAfterScale || !outDrawableWidth || !outDrawableHeight) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outResizeVersion = 0; *outBeforeScale = 0.0; *outAfterScale = 0.0;
    *outDrawableWidth = 0; *outDrawableHeight = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_toggle_composable_backing_scale(
                session, outResizeVersion, outBeforeScale, outAfterScale, outDrawableWidth, outDrawableHeight);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || !ctx.view || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    const uint64_t beforeRevision = ctx.resizeVersion;
    const NSSize beforePointSize = ctx.view.bounds.size;
    const CGFloat beforeScale = [ctx.view currentBackingScale];
    ctx.view.testBackingScaleOverride = beforeScale > 1.5 ? 1.0 : 2.0;
    // Do not call the session handler directly: this posts the same AppKit
    // notification production receives after a backing-properties change.
    [[NSNotificationCenter defaultCenter] postNotificationName:NSWindowDidChangeBackingPropertiesNotification
                                                        object:ctx.window];
    const CGFloat afterScale = [ctx.view currentBackingScale];
    const CGSize drawable = ctx.view.metalLayer.drawableSize;
    const NSSize afterPointSize = ctx.view.bounds.size;
    if (ctx.resizeVersion <= beforeRevision || beforeScale <= 0.0 || afterScale <= 0.0 ||
        beforeScale == afterScale || !NSEqualSizes(beforePointSize, afterPointSize) ||
        drawable.width <= 0.0 || drawable.height <= 0.0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outResizeVersion = ctx.resizeVersion;
    *outBeforeScale = beforeScale;
    *outAfterScale = afterScale;
    *outDrawableWidth = (uint32_t)drawable.width;
    *outDrawableHeight = (uint32_t)drawable.height;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_set_composable_caret_color_source(
    uint64_t session, uint64_t nodeId, double x, double y, double width, double height,
    uint32_t declared) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_set_composable_caret_color_source(
                session, nodeId, x, y, width, height, declared);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId != nodeId || !CjguiComposableNodeHasGpuText(node.node.nodeKind)) continue;
        node.textCaretRect = NSMakeRect(x, y, width, height);
        node.textCaretIsDeclared = declared != 0;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_caret_blink_clock(
    uint64_t session, uint32_t action, uint64_t nowMicros,
    int32_t *outVisible, int32_t *outHasCaretRect, uint64_t *outDeadlineMicros) {
    if (!outVisible || !outHasCaretRect || !outDeadlineMicros || action > 3)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_caret_blink_clock(
                session, action, nowMicros, outVisible, outHasCaretRect, outDeadlineMicros);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || ctx.destroyed)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
#ifdef CJGUI_INTERNAL_TESTING
    [overlay testLogCaretBlinkSnapshot:[NSString stringWithFormat:@"clock_%u_before", action] focusResult:-1];
#endif
    if (action == 0) {
        overlay.testCaretBlinkClockActive = YES;
        overlay.testCaretBlinkNowMicros = nowMicros;
        [overlay resetCaretBlink];
    } else if (action == 1) {
        if (!overlay.testCaretBlinkClockActive || nowMicros < overlay.testCaretBlinkNowMicros)
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        overlay.testCaretBlinkNowMicros = nowMicros;
        [overlay advanceCaretBlinkAtMicros:nowMicros];
    } else if (action == 2) {
        overlay.testCaretBlinkClockActive = NO;
        [overlay resetCaretBlink];
    } else {
        [overlay stopCaretBlink];
    }
    CJGuiInternalComposableSceneNode *target = [overlay caretBlinkTarget];
    *outVisible = target && !target.textCaretHidden ? 1 : 0;
    *outHasCaretRect = target && !NSIsEmptyRect(
        CjguiEffectiveTransferTextCaretRect(overlay.session, target)) ? 1 : 0;
    *outDeadlineMicros = overlay.caretBlinkDeadlineMicros;
#ifdef CJGUI_INTERNAL_TESTING
    [overlay testLogCaretBlinkSnapshot:[NSString stringWithFormat:@"clock_%u_after", action] focusResult:-1];
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}
#endif

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_standard_editing_commands(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_standard_editing_commands(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableInputProxy *input = (CJGuiInternalComposableInputProxy *)ctx.composableSceneOverlay.inputProxy;
    if (!input || !CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) || input.selectedRange.length == 0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    NSMutableArray<NSPasteboardItem *> *savedItems = [NSMutableArray array];
    for (NSPasteboardItem *item in pasteboard.pasteboardItems ?: @[]) {
        NSPasteboardItem *copy = [[NSPasteboardItem alloc] init];
        for (NSPasteboardType type in item.types) {
            NSData *data = [item dataForType:type];
            if (data) [copy setData:data forType:type];
        }
        [savedItems addObject:copy];
    }
    NSString *before = [input.string copy] ?: @"";
    CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSInteger expectedPasteboardChangeCount = pasteboard.changeCount;
    @try {
        NSEvent *(^commandEvent)(uint16_t, NSString *) = ^NSEvent *(uint16_t keyCode, NSString *characters) {
            return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                modifierFlags:NSEventModifierFlagCommand timestamp:0.0
                                 windowNumber:ctx.window.windowNumber context:nil characters:characters
                    charactersIgnoringModifiers:characters isARepeat:NO keyCode:keyCode];
        };
        NSEvent *copyEvent = commandEvent(8, @"c");
        if (!copyEvent) return result;
        [input keyDown:copyEvent];
        expectedPasteboardChangeCount = pasteboard.changeCount;
        NSString *copied = [pasteboard stringForType:NSPasteboardTypeString];
        if (![copied isEqualToString:before]) return result;
        NSEvent *cutEvent = commandEvent(7, @"x");
        if (!cutEvent) return result;
        [input keyDown:cutEvent];
        expectedPasteboardChangeCount = pasteboard.changeCount;
        if (input.string.length != 0) return result;
        NSString *temporaryPaste = @"cjgui-standard-editing-probe";
        [pasteboard clearContents];
        [pasteboard setString:temporaryPaste forType:NSPasteboardTypeString];
        expectedPasteboardChangeCount = pasteboard.changeCount;
        NSEvent *pasteEvent = commandEvent(9, @"v");
        if (!pasteEvent) return result;
        [input keyDown:pasteEvent];
        if (![input.string isEqualToString:temporaryPaste]) return result;
        // Command navigation is not a window command either. This must take
        // NSTextView's normal key-binding path after the explicit A/C/X/V
        // handling above, rather than being swallowed by the scene overlay.
        input.selectedRange = NSMakeRange(input.string.length, 0);
        unichar leftCharacter = NSLeftArrowFunctionKey;
        NSEvent *commandLeft = commandEvent(123, [NSString stringWithCharacters:&leftCharacter length:1]);
        if (!commandLeft) return result;
        [input keyDown:commandLeft];
        if (input.selectedRange.location != 0 || input.selectedRange.length != 0) return result;
        result = CJGUI_INTERNAL_RENDERER_OK;
    } @finally {
        // Do not overwrite a newer clipboard update made outside this short,
        // synchronous probe. The usual path restores every prior item/type.
        if (pasteboard.changeCount == expectedPasteboardChangeCount) {
            [pasteboard clearContents];
            if (savedItems.count > 0) [pasteboard writeObjects:savedItems];
        }
    }
    return result;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_candidate_rect(uint64_t session, uint32_t location, uint32_t length,
                                                        float *outX, float *outY, float *outWidth, float *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outX = 0.0f; *outY = 0.0f; *outWidth = 0.0f; *outHeight = 0.0f;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_candidate_rect(
                session, location, length, outX, outY, outWidth, outHeight);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *active = [overlay activeFocusableNode];
    if (!active) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSRange actual = NSMakeRange(0, 0);
    NSRect candidate = [overlay.inputProxy firstRectForCharacterRange:NSMakeRange(location, length) actualRange:&actual];
    NSRect nodeInWindow = [overlay convertRect:CjguiComposableRect(active, overlay) toView:nil];
    NSRect nodeOnScreen = [ctx.window convertRectToScreen:nodeInWindow];
#ifdef CJGUI_INTERNAL_TESTING
    if (getenv("PHAROS_TRACE_CANDIDATE_RECT")) {
        fprintf(stderr, "PHAROS_CANDIDATE_RECT loc=%u len=%u activeNode=%llu kind=%u actual=%lu+%lu "
                "candidate=%.1f,%.1f,%.1f,%.1f nodeScreen=%.1f,%.1f,%.1f,%.1f scroll=%.1f proxyLen=%lu\n",
                location, length, (unsigned long long)active.node.nodeId, active.node.nodeKind,
                (unsigned long)actual.location, (unsigned long)actual.length,
                NSMinX(candidate), NSMinY(candidate), NSWidth(candidate), NSHeight(candidate),
                NSMinX(nodeOnScreen), NSMinY(nodeOnScreen), NSWidth(nodeOnScreen), NSHeight(nodeOnScreen),
                overlay.multilineScrollOffset, (unsigned long)overlay.inputProxy.string.length);
    }
#endif
    if (NSIsEmptyRect(candidate) || !NSIntersectsRect(candidate, nodeOnScreen)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outX = (float)NSMinX(candidate); *outY = (float)NSMinY(candidate);
    *outWidth = (float)NSWidth(candidate); *outHeight = (float)NSHeight(candidate);
    return actual.location <= location ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_multiline_layout_ownership(uint64_t session,
                                                                     uint32_t *outInactiveCacheEntries,
                                                                     uint32_t *outInactiveCacheHighWater,
                                                                     uint64_t *outBuildsAfterFirstPass,
                                                                     uint64_t *outBuildsAfterSecondPass) {
    if (!outInactiveCacheEntries || !outInactiveCacheHighWater || !outBuildsAfterFirstPass || !outBuildsAfterSecondPass) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outInactiveCacheEntries = 0; *outInactiveCacheHighWater = 0; *outBuildsAfterFirstPass = 0; *outBuildsAfterSecondPass = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_test_composable_multiline_layout_ownership(
                session, outInactiveCacheEntries, outInactiveCacheHighWater, outBuildsAfterFirstPass, outBuildsAfterSecondPass);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    BOOL hasInactiveMultiline = NO;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            !(node.node.nodeId == overlay.activeNodeId && node.node.resourceId == overlay.activeNodeResourceId &&
              node.node.nodeKind == overlay.activeNodeKind)) {
            hasInactiveMultiline = YES; break;
        }
    }
    if (!hasInactiveMultiline) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    [overlay setNeedsDisplay:YES];
    [overlay displayIfNeeded];
    *outBuildsAfterFirstPass = overlay.multilineLayoutBuildCount;
    [overlay setNeedsDisplay:YES];
    [overlay displayIfNeeded];
    *outBuildsAfterSecondPass = overlay.multilineLayoutBuildCount;
    *outInactiveCacheEntries = (uint32_t)MIN(overlay.multilineLayoutCache.count, UINT32_MAX);
    *outInactiveCacheHighWater = overlay.multilineLayoutCacheHighWater;
    return *outInactiveCacheEntries == 0 && *outInactiveCacheHighWater == 0 &&
        *outBuildsAfterSecondPass == *outBuildsAfterFirstPass
        ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}
#endif
