// AppKit window adapter. The image domain receives generation-checked values
// and borrowed reads; its loaders never capture a live session or an NSWindow.

// A committed/staged node owns its texture independently of the reusable
// cache. This is the only internal path that may reuse that strong reference;
// callers still receive only scalar resource states across the ABI.
static NSArray<CJGuiInternalComposableSceneNode *> *CjguiPreparationImageNodes(CJGuiInternalSession *session);
void cjgui_internal_renderer_owner_notify_work(void);
static id<MTLTexture> CjguiComposableImageBoundTexture(CJGuiInternalSession *session, NSString *cacheKey) {
    if (!session || cacheKey.length == 0) return nil;
    for (CJGuiInternalComposableSceneNode *node in CjguiPreparationImageNodes(session)) {
        if ([node.imageTextureContentKey isEqualToString:cacheKey] && node.imageTexture) return node.imageTexture;
    }
    for (CJGuiInternalComposableSceneNode *node in session.stagedComposableNodes) {
        if ([node.imageTextureContentKey isEqualToString:cacheKey] && node.imageTexture) return node.imageTexture;
    }
    for (CJGuiInternalComposableSceneNode *node in session.composableNodes) {
        if ([node.imageTextureContentKey isEqualToString:cacheKey] && node.imageTexture) return node.imageTexture;
    }
    return nil;
}

// Reusable-cache eviction removes only the cache's own strong reference. A
// texture retained by a committed/staged node is still a safe application
// domain source for another window on the same device; scanning the fixed
// session table avoids turning that eviction into a duplicate decode.
static id<MTLTexture> CjguiComposableImageDomainBoundTexture(
    CJGuiInternalComposableImageResourceDomain *domain, NSString *cacheKey) {
    if (!domain || cacheKey.length == 0) return nil;
    for (NSUInteger index = 0; index < kCjguiSessionCapacity; index++) {
        CJGuiInternalSession *session = gCjguiSessions[index];
        if (!session || session.destroyed || session.composableImageDomain != domain) continue;
        id<MTLTexture> texture = CjguiComposableImageBoundTexture(session, cacheKey);
        if (texture) return texture;
    }
    return nil;
}

static CJGuiInternalComposableImageResourceDomain *CjguiComposableImageDomainForSession(
    CJGuiInternalSession *session) {
    if (!session || session.destroyed) return nil;
    CJGuiInternalComposableImageResourceDomain *domain = session.composableImageDomain;
    if (!domain || domain.destroyed || domain.device != session.device) return nil;
    return domain;
}

static BOOL CjguiComposableImageKeyIsReferenced(CJGuiInternalSession *session, NSString *cacheKey) {
    if (!session || cacheKey.length == 0) return NO;
    for (CJGuiInternalComposableSceneNode *node in session.composableNodes) {
        if ([node.imageTextureCacheKey isEqualToString:cacheKey]) return YES;
    }
    return NO;
}

static CjguiImageSession CjguiImageIdentity(CJGuiInternalSession *session) {
    return (CjguiImageSession){session.rendererSessionToken, session.sessionGeneration};
}

static CJGuiInternalSession *CjguiLiveImageSession(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession identity) {
    CJGuiInternalSession *live = CjguiLookupSession(identity.token);
    return live && !live.destroyed && live.composableImageDomain == domain &&
        live.sessionGeneration == identity.generation ? live : nil;
}

static CjguiImageSession CjguiImageSessionAt(
    CJGuiInternalComposableImageResourceDomain *domain, NSUInteger index) {
    if (index >= kCjguiSessionCapacity) return (CjguiImageSession){0};
    CJGuiInternalSession *session = gCjguiSessions[index];
    return session && !session.destroyed && session.composableImageDomain == domain
        ? CjguiImageIdentity(session) : (CjguiImageSession){0};
}

static uint32_t CjguiImageSessionState(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession identity) {
    CJGuiInternalSession *session = CjguiLiveImageSession(domain, identity);
    if (!session) return 0;
#ifdef CJGUI_INTERNAL_TESTING
    if (session.testComposableImageLaunchGateHeld)
        return CjguiImageSessionLive | CjguiImageSessionLaunchHeld;
#endif
    return CjguiImageSessionLive;
}

static BOOL CjguiVisitImageNodes(CJGuiInternalComposableImageResourceDomain *domain,
    CjguiImageSession identity, CjguiImageNodeSet set, CjguiImageNodeVisitor visit) {
    CJGuiInternalSession *session = CjguiLiveImageSession(domain, identity);
    if (!session) return YES;
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = nil;
    switch (set) {
        case CjguiImageNodesAccepted: nodes = session.composableNodes; break;
        case CjguiImageNodesStaged: nodes = session.stagedComposableNodes; break;
        case CjguiImageNodesPreparing: nodes = CjguiPreparationImageNodes(session); break;
    }
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        NSString *key = node.imageTextureCacheKey;
        if (key.length == 0) continue;
        if (!visit(key, node.imageTextureContentKey,
                   node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE)) return NO;
    }
    return YES;
}

static BOOL CjguiPublishImageCompletion(CJGuiInternalComposableImageResourceDomain *domain,
    CjguiImageSession identity, NSString *key) {
    CJGuiInternalSession *session = CjguiLiveImageSession(domain, identity);
    if (!session) return NO;
    if ((!key || CjguiComposableImageKeyIsReferenced(session, key)) &&
        session.composableImageResourceCompletionVersion < UINT64_MAX) {
        session.composableImageResourceCompletionVersion += 1;
        CjguiPublishViewportSnapshot(session);
    }
    if (key) for (CJGuiInternalComposableSceneNode *node in CjguiPreparationImageNodes(session)) {
        if ([node.imageTextureCacheKey isEqualToString:key]) return YES;
    }
    return NO;
}

static void CjguiRecordImageDomainWork(CJGuiInternalComposableImageResourceDomain *domain,
    CjguiImageSession identity, CjguiImageWork work, uint64_t value) {
    CJGuiInternalSession *session = CjguiLiveImageSession(domain, identity);
    if (!session) return;
    switch (work) {
        case CjguiImageWorkDecodeStart:
            if (session.composableImageDecodeStartCount < UINT64_MAX) session.composableImageDecodeStartCount++;
            break;
        case CjguiImageWorkDecoded:
            if (session.composableImageDecodeCount < UINT32_MAX) session.composableImageDecodeCount++;
            break;
#ifdef CJGUI_INTERNAL_TESTING
        case CjguiImageWorkAsyncTime:
            session.testComposableImageAsyncTotalMicros += value;
            break;
        case CjguiImageWorkAsyncLaunch:
            if (session.testComposableImageAsyncLaunchCount < UINT64_MAX) session.testComposableImageAsyncLaunchCount++;
            session.testComposableImagePeakInFlight = (uint32_t)MIN(
                UINT32_MAX, MAX((uint64_t)session.testComposableImagePeakInFlight, value));
            break;
        case CjguiImageWorkCacheHit:
            if (session.testComposableImageCacheHitCount < UINT64_MAX) session.testComposableImageCacheHitCount++;
            break;
        case CjguiImageWorkResolveTime:
            session.testComposableImagePathResolveMicros += value;
            break;
#endif
    }
}

static const CjguiImageSceneHooks gCjguiImageSceneHooks = {
    .sessionAt = CjguiImageSessionAt,
    .sessionState = CjguiImageSessionState,
    .visitNodes = CjguiVisitImageNodes,
    .boundTexture = CjguiComposableImageDomainBoundTexture,
    .completed = CjguiPublishImageCompletion,
    .record = CjguiRecordImageDomainWork,
    .notifyWork = cjgui_internal_renderer_owner_notify_work,
    .traceEnabled = CjguiDataTransferTraceEnabled,
#ifdef CJGUI_INTERNAL_TESTING
    .testClockMicros = CjguiMonotonicMicros,
#endif
};

static CJGuiInternalComposableImageResourceDomain *CjguiAcquireComposableImageDomain(
    NSApplication *app, id<MTLDevice> device) {
    return CjguiImageDomainAcquire(app, device, kCjguiSessionCapacity, gCjguiImageSceneHooks);
}

static void CjguiReleaseComposableImageDomain(CJGuiInternalSession *session) {
    CjguiImageDomainReleaseSession(session.composableImageDomain, session.app);
}

static void CjguiRemoveComposableImageSubscriptions(CJGuiInternalSession *session) {
    CjguiImageDomainRemoveSubscriptions(session.composableImageDomain, CjguiImageIdentity(session));
}

static void CjguiRestoreAcceptedComposableImageDemand(CJGuiInternalSession *session) {
    CjguiImageDomainRestoreAcceptedDemand(CjguiComposableImageDomainForSession(session), CjguiImageIdentity(session));
}

// Native commit and rollback have both restored the accepted scene here.
static void CjguiReconcileCommittedComposableImageSubscribers(CJGuiInternalSession *session) {
    CjguiRestoreAcceptedComposableImageDemand(session);
}

static void CjguiAdvanceComposableImageCandidateLeases(CJGuiInternalComposableImageResourceDomain *domain,
    CJGuiInternalSession *session, uint64_t version) {
    CjguiImageDomainAdvanceCandidateLeases(domain, CjguiImageIdentity(session), version);
}

static void CjguiSettleComposableImageCandidateLeases(CJGuiInternalComposableImageResourceDomain *domain,
    CJGuiInternalSession *session, BOOL closing) {
    CjguiImageDomainSettleCandidateLeases(domain, CjguiImageIdentity(session), closing);
}

static void CjguiTakeComposableImageCandidateLease(CJGuiInternalComposableImageResourceDomain *domain,
    CJGuiInternalSession *session, NSString *key, id<MTLTexture> texture) {
    CjguiImageDomainTakeCandidateLease(domain, CjguiImageIdentity(session),
        session.stagedComposableSceneVersion, key, texture);
}

static uint32_t CjguiPrepareComposableImageResourceOnMain(CJGuiInternalSession *session, uint64_t token,
    NSString *path, NSString *resourceId, uint64_t version, NSData *data, BOOL retriesFailed,
    BOOL explicitPreload, NSString **outCacheKey) {
    CjguiImageSession identity = CjguiImageIdentity(session);
    if (identity.token != token) identity = (CjguiImageSession){0};
    return CjguiImageDomainPrepareResource(CjguiComposableImageDomainForSession(session), identity,
        path, resourceId, version, data, retriesFailed, explicitPreload, outCacheKey);
}

static id<MTLTexture> CjguiComposableImageTexture(CJGuiInternalSession *session, uint64_t token,
    NSString *path, NSString *resourceId, uint64_t version, NSData *data, NSString **outCacheKey, uint32_t *outState) {
    CjguiImageSession identity = CjguiImageIdentity(session);
    if (identity.token != token) identity = (CjguiImageSession){0};
    return CjguiImageDomainTexture(CjguiComposableImageDomainForSession(session), identity,
        path, resourceId, version, data, outCacheKey, outState);
}

static CjguiInternalRendererStatus CjguiPrepareComposablePngTransferOnMain(uint64_t token,
    const char *resourceIdentity, const uint8_t *bytes, uint32_t length, uint32_t *outWidth,
    uint32_t *outHeight, uint64_t *outDecodeMicros) {
    CJGuiInternalSession *session = CjguiLookupSession(token);
    return CjguiImageDomainPrepareTransfer(CjguiComposableImageDomainForSession(session),
        session.destroyed ? (CjguiImageSession){0} : CjguiImageIdentity(session),
        resourceIdentity, bytes, length, outWidth, outHeight, outDecodeMicros);
}

CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_png_transfer(
    uint64_t session, const char *resourceIdentity, const uint8_t *bytes, uint32_t length,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outDecodeMicros) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiPrepareComposablePngTransferOnMain(session, resourceIdentity, bytes, length,
                outWidth, outHeight, outDecodeMicros);
        });
        return status;
    }
    return CjguiPrepareComposablePngTransferOnMain(session, resourceIdentity, bytes, length,
        outWidth, outHeight, outDecodeMicros);
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_composable_png_transfer(
    uint64_t sessionToken, const char *resourceIdentity, uint8_t accepted) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_finish_composable_png_transfer(sessionToken, resourceIdentity, accepted);
        });
        return status;
    }
    CJGuiInternalSession *session = CjguiLookupSession(sessionToken);
    if (!session) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(session);
    return CjguiImageDomainFinishTransfer(domain, CjguiImageIdentity(session), resourceIdentity, accepted);
}
