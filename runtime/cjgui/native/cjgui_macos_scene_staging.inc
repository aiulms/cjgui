// Populate and validate private scene geometry, data and semantic inputs.

// ---- ABI: generic composable scene ----

static CjguiInternalRendererStatus CjguiConfigureComposableSceneOnMain(uint64_t session, uint64_t projectionVersion, uint32_t nodeCount) {
    if (nodeCount == 0 || nodeCount > 1024) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.view.invalidated) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!overlay) {
        overlay = [[CJGuiInternalComposableSceneOverlay alloc] initWithFrame:ctx.view.bounds session:ctx];
        if (!overlay) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        overlay.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [ctx.view addSubview:overlay];
        ctx.composableSceneOverlay = overlay;
    }
    // Copy only the container. The immutable current node objects are shared
    // with staging until `set_composable_scene_node` writes a changed index.
    // This preserves the all-or-nothing live snapshot while removing the
    // former per-node allocation/string-copy pass for sparse updates.
    CjguiRetireStagedDrawableLease(ctx);
    ctx.stagedNativeTextSourcePreparation=nil;
    ctx.stagedFrameResourceProof = nil;
    ctx.stagedModalReturn = nil;
    NSArray<CJGuiInternalComposableSceneNode *> *currentNodes = ctx.composableNodes;
    NSMutableArray<CJGuiInternalComposableSceneNode *> *nextStaging = [NSMutableArray arrayWithCapacity:nodeCount];
    for (uint32_t index = 0; index < nodeCount; index++) {
        CJGuiInternalComposableSceneNode *node = index < currentNodes.count
            ? currentNodes[index] : nil;
        if (!node) {
            node = [[CJGuiInternalComposableSceneNode alloc] init];
            if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            if (ctx.composableSceneNodeAllocationCount < UINT64_MAX) {
                ctx.composableSceneNodeAllocationCount += 1;
            }
            node.index = index; node.label = @""; node.value = @""; node.imageResourcePath = @"";
            node.imageResourceId = @""; node.imageResourceVersion = 0; node.imageTextureCacheKey = @"";
            node.imageTextureContentKey = @""; node.textTextureCacheKey = @"";
            node.textTextureByteCount = 0; node.textTextureRect = NSZeroRect;
        }
        [nextStaging addObject:node];
    }
    CjguiAdvanceComposableImageCandidateLeases(CjguiComposableImageDomainForSession(ctx), ctx, projectionVersion);
    ctx.stagedComposableSceneVersion = projectionVersion;
    ctx.stagedCaretProjection = CjguiFreezeAcceptedCaret(ctx);
    ctx.stagedComposableNodes = nextStaging;
    ctx.stagedComposableGeometryIndices = [NSMutableIndexSet indexSet];
    // Every scene candidate starts with an explicit empty transfer table. A
    // caller that declares transfers replaces it below; legacy consumers
    // therefore cannot accidentally retain a prior scene's paste/drop target.
    ctx.stagedComposableDataTransferItems = [NSMutableArray array];
    ctx.stagedComposableDataTransferVersion = projectionVersion;
#ifdef CJGUI_INTERNAL_TESTING
    ctx.testComposableSceneConfigureMicros += CjguiMonotonicMicros() - started;
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_composable_scene(uint64_t session, uint64_t projectionVersion, uint32_t nodeCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, projectionVersion, CJGUI_OWNER_PHASE_NATIVE_SCENE_CONFIGURE, ^{ status = CjguiConfigureComposableSceneOnMain(session, projectionVersion, nodeCount); });
        return status;
    }
    return CjguiConfigureComposableSceneOnMain(session, projectionVersion, nodeCount);
}

static BOOL CjguiComposableGeometryScalarValid(double value) {
    return isfinite(value) && value >= -4096.0 && value <= 4096.0;
}

// One bounded counter, not a per-call trace: it counts actual synchronous
// entries into the candidate-transfer setters so an experiment can compare
// two representations of the same candidate and payload without relying on
// a ring that may have overwritten its history.
static _Atomic uint64_t gCjguiSceneTransferEntryCount = 0;
static inline void CjguiCountSceneTransferEntry(void) {
    atomic_fetch_add_explicit(&gCjguiSceneTransferEntryCount, 1, memory_order_relaxed);
}
uint64_t cjgui_internal_renderer_scene_transfer_entry_count(void) {
    return atomic_load_explicit(&gCjguiSceneTransferEntryCount, memory_order_acquire);
}

static CjguiInternalRendererStatus CjguiSetComposableSceneGeometryOnMain(
    uint64_t session, uint64_t projectionVersion, uint32_t nodeIndex,
    const CjguiInternalRendererComposableGeometry *geometry) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!geometry || projectionVersion == 0 || projectionVersion != ctx.stagedComposableSceneVersion ||
        nodeIndex >= ctx.stagedComposableNodes.count ||
        [ctx.stagedComposableGeometryIndices containsIndex:nodeIndex]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneNode *staged = ctx.stagedComposableNodes[nodeIndex];
    if (!staged || staged.node.nodeId != geometry->nodeId ||
        geometry->clipCount != staged.node.clipConstraintCount ||
        geometry->clipCount > CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY ||
        geometry->reserved != 0 ||
        !CjguiComposableGeometryScalarValid(geometry->translateX) ||
        !CjguiComposableGeometryScalarValid(geometry->translateY) ||
        !CjguiComposableGeometryScalarValid(geometry->clip0X) ||
        !CjguiComposableGeometryScalarValid(geometry->clip0Y) ||
        !CjguiComposableGeometryScalarValid(geometry->clip1X) ||
        !CjguiComposableGeometryScalarValid(geometry->clip1Y) ||
        !CjguiComposableGeometryScalarValid(geometry->clip2X) ||
        !CjguiComposableGeometryScalarValid(geometry->clip2Y) ||
        !CjguiComposableGeometryScalarValid(geometry->clip3X) ||
        !CjguiComposableGeometryScalarValid(geometry->clip3Y) ||
        fabs((double)staged.node.x + geometry->translateX) > 1000000000.0 ||
        fabs((double)staged.node.y + geometry->translateY) > 1000000000.0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CjguiInternalRendererComposableGeometry stagedGeometry = staged.geometry;
    if (memcmp(&stagedGeometry, geometry, sizeof(*geometry)) != 0) {
        CJGuiInternalComposableSceneNode *live = nodeIndex < ctx.composableNodes.count
            ? ctx.composableNodes[nodeIndex] : nil;
        if (staged == live) {
            staged = CjguiCloneComposableSceneNode(ctx, live, nodeIndex, projectionVersion);
            if (!staged) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            ctx.stagedComposableNodes[nodeIndex] = staged;
        }
        staged.geometry = *geometry;
    }
    [ctx.stagedComposableGeometryIndices addIndex:nodeIndex];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_scene_geometry(
    uint64_t session, uint64_t projectionVersion, uint32_t nodeIndex,
    const CjguiInternalRendererComposableGeometry *geometry) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiCountSceneTransferEntry();
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, projectionVersion, CJGUI_OWNER_PHASE_NATIVE_SCENE_GEOMETRY, ^{
            status = CjguiSetComposableSceneGeometryOnMain(session, projectionVersion, nodeIndex, geometry);
        });
        return status;
    }
    return CjguiSetComposableSceneGeometryOnMain(session, projectionVersion, nodeIndex, geometry);
}

static void CjguiPruneUnreferencedComposableTransferResources(
    CJGuiInternalComposableImageResourceDomain *domain) {
    if (!domain || domain.destroyed) return;
    NSMutableSet<NSString *> *protected = CjguiComposableImageProtectedKeys(domain, YES);
    for (NSString *key in [domain.resources.allKeys copy]) {
        if (![key hasPrefix:@"cjgui-transfer:"] || [protected containsObject:key]) continue;
        CJGuiInternalComposableImageResource *resource = domain.resources[key];
        resource.texture = nil;
        resource.encodedData = nil;
        [domain.textureCache removeObjectForKey:key];
        [domain.resources removeObjectForKey:key];
    }
    CjguiPruneComposableImageTextureCache(domain, YES);
}

CjguiInternalRendererStatus cjgui_internal_renderer_discard_composable_scene_candidate(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_SCENE_DISCARD, ^{
            result = cjgui_internal_renderer_discard_composable_scene_candidate(session);
        });
        return result;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    ctx.stagedModalReturn = nil;
    CjguiRetireStagedDrawableLease(ctx);
    ctx.stagedFrameResourceProof = nil;
    [ctx.stagedComposableNodes removeAllObjects];
    [ctx.stagedComposableGeometryIndices removeAllIndexes];
    ctx.stagedComposableSceneVersion = 0;
    CjguiRestoreAcceptedComposableImageDemand(ctx);
    // An accepted transfer whose candidate was discarded goes back to ordinary
    // reusable-cache ownership; the lease must not outlive the candidate.
    CjguiSettleComposableImageCandidateLeases(CjguiComposableImageDomainForSession(ctx), ctx, NO);
    CjguiPruneUnreferencedComposableTransferResources(CjguiComposableImageDomainForSession(ctx));
    return CJGUI_INTERNAL_RENDERER_OK;
}

static const NSUInteger kCjguiComposableDataTransferItemCapacity = 128;
static const NSUInteger kCjguiComposableDataTransferPayloadByteCapacity = 512u * 1024u;

static BOOL CjguiComposableDataTransferFormatIsValid(NSString *format) {
    if (!format || format.length == 0 || format.length > 128) return NO;
    if ([format isEqualToString:@"text/plain"]) return YES;
    if ([format isEqualToString:@"image/png"]) return YES;
    if (![format hasPrefix:@"application/"] && ![format hasPrefix:@"cjgui."]) return NO;
    for (NSUInteger index = 0; index < format.length; index++) {
        unichar character = [format characterAtIndex:index];
        BOOL allowed = (character >= 'a' && character <= 'z') ||
            (character >= '0' && character <= '9') || character == '/' ||
            character == '.' || character == '-' || character == '+';
        if (!allowed) return NO;
    }
    return YES;
}

static BOOL CjguiComposableStagedNodeMatchesDataTransferItem(
    CJGuiInternalSession *ctx, const CjguiInternalRendererComposableDataTransferItem *item) {
    if (!ctx || !item) return NO;
    for (CJGuiInternalComposableSceneNode *node in ctx.stagedComposableNodes) {
        if (node.node.nodeId == item->nodeId &&
            node.node.resourceId == item->resourceId &&
            node.node.nodeKind == item->nodeKind &&
            node.node.isInteractive != 0 && node.node.isReadOnly == 0) return YES;
    }
    return NO;
}

static CjguiInternalRendererStatus CjguiConfigureComposableDataTransferOnMain(
    uint64_t session, uint64_t projectionVersion, uint32_t itemCount) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.view.invalidated) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (projectionVersion == 0 || projectionVersion != ctx.stagedComposableSceneVersion ||
        itemCount > kCjguiComposableDataTransferItemCapacity) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    NSMutableArray<CJGuiInternalComposableDataTransferItem *> *items =
        [NSMutableArray arrayWithCapacity:itemCount];
    for (uint32_t index = 0; index < itemCount; index++) {
        CJGuiInternalComposableDataTransferItem *placeholder =
            [[CJGuiInternalComposableDataTransferItem alloc] init];
        if (!placeholder) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        placeholder.format = @"";
        placeholder.payload = @"";
        [items addObject:placeholder];
    }
    ctx.stagedComposableDataTransferItems = items;
    ctx.stagedComposableDataTransferVersion = projectionVersion;
#ifdef CJGUI_INTERNAL_TESTING
    CjguiUpdateTestDataTransferRetentionPeaks(ctx);
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_composable_data_transfer(
    uint64_t session, uint64_t projectionVersion, uint32_t itemCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, projectionVersion, CJGUI_OWNER_PHASE_NATIVE_DATA_TRANSFER_CONFIGURE, ^{
            status = CjguiConfigureComposableDataTransferOnMain(session, projectionVersion, itemCount);
        });
        return status;
    }
    return CjguiConfigureComposableDataTransferOnMain(session, projectionVersion, itemCount);
}

static CjguiInternalRendererStatus CjguiSetComposableDataTransferItemOnMain(
    uint64_t session, uint32_t itemIndex,
    const CjguiInternalRendererComposableDataTransferItem *item,
    const char *formatBytes, const char *payloadBytes,
    const char *sourceKindBytes, const char *sourceIdentityBytes) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!item || itemIndex >= ctx.stagedComposableDataTransferItems.count ||
        item->projectionVersion == 0 || item->projectionVersion != ctx.stagedComposableDataTransferVersion ||
        item->projectionVersion != ctx.stagedComposableSceneVersion ||
        (item->role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE &&
         item->role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET) ||
        item->maximumPayloadBytes == 0 || item->maximumPayloadBytes > kCjguiLocalImageBatchMaximumBytes ||
        !CjguiComposableStagedNodeMatchesDataTransferItem(ctx, item)) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    NSString *format = formatBytes ? [NSString stringWithUTF8String:formatBytes] : nil;
    NSString *payload = payloadBytes ? [NSString stringWithUTF8String:payloadBytes] : nil;
    NSString *sourceKind = sourceKindBytes ? [NSString stringWithUTF8String:sourceKindBytes] : nil;
    NSString *sourceIdentity = sourceIdentityBytes ? [NSString stringWithUTF8String:sourceIdentityBytes] : nil;
    if (!CjguiComposableDataTransferFormatIsValid(format) || !payload || !sourceKind || !sourceIdentity) {
        return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    }
    BOOL imageBatch = [format isEqualToString:kCjguiLocalImageBatchFormat];
    if ((imageBatch && (item->role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET ||
                        item->expectedOwnerVersion < 0)) ||
        (!imageBatch && item->maximumPayloadBytes > kCjguiComposableDataTransferPayloadByteCapacity)) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    if (item->localPngFileAllowed > 1 ||
        (item->localPngFileAllowed && (item->role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET ||
         ![format isEqualToString:@"image/png"] || item->expectedOwnerVersion < 0))) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    NSData *payloadData = [payload dataUsingEncoding:NSUTF8StringEncoding];
    if (!payloadData || payloadData.length > item->maximumPayloadBytes ||
        (item->role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET && (payloadData.length != 0 ||
         sourceKind.length != 0 || sourceIdentity.length != 0 || item->sourceId >= 0)) ||
        (item->role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE && (sourceKind.length == 0 ||
         sourceKind.length > 128 || sourceIdentity.length == 0 || sourceIdentity.length > 256 || item->sourceId < 0))) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    CJGuiInternalComposableDataTransferItem *copy =
        ctx.stagedComposableDataTransferItems[itemIndex];
    copy.item = *item;
    copy.format = [format copy];
    copy.payload = [payload copy];
    copy.binaryPayload = nil;
    copy.sourceKind = [sourceKind copy];
    copy.sourceIdentity = [sourceIdentity copy];
#ifdef CJGUI_INTERNAL_TESTING
    [copy markObservationFilled];
    CjguiUpdateTestDataTransferRetentionPeaks(ctx);
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Only a staged PNG source uses this length-bearing setter. The borrowed FFI
// pointer is copied before return; neither a Cangjie array nor a pasteboard
// provider survives in the native declaration.
static CjguiInternalRendererStatus CjguiSetComposableDataTransferItemBytesOnMain(
    uint64_t session, uint32_t itemIndex, const uint8_t *bytes, uint32_t length) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!bytes || length == 0 || length > kCjguiComposableDataTransferPayloadByteCapacity ||
        itemIndex >= ctx.stagedComposableDataTransferItems.count) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    CJGuiInternalComposableDataTransferItem *item = ctx.stagedComposableDataTransferItems[itemIndex];
    if (item.item.role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE ||
        item.item.bindingEpoch == 0 || ![item.format isEqualToString:@"image/png"] ||
        length > item.item.maximumPayloadBytes || item.payload.length != 0) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    NSUInteger retained = 0;
    for (CJGuiInternalComposableDataTransferItem *candidate in ctx.stagedComposableDataTransferItems) {
        if (candidate == item) continue;
        retained += candidate.binaryPayload.length;
        if (retained > 2u * 1024u * 1024u) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    if (length > 2u * 1024u * 1024u - retained) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    item.binaryPayload = [NSData dataWithBytes:bytes length:length];
    return item.binaryPayload ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_data_transfer_item_bytes(
    uint64_t session, uint32_t itemIndex, const uint8_t *bytes, uint32_t length) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, itemIndex, CJGUI_OWNER_PHASE_NATIVE_DATA_TRANSFER_BYTES, ^{
            status = CjguiSetComposableDataTransferItemBytesOnMain(session, itemIndex, bytes, length);
        });
        return status;
    }
    return CjguiSetComposableDataTransferItemBytesOnMain(session, itemIndex, bytes, length);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_data_transfer_item(
    uint64_t session, uint32_t itemIndex,
    const CjguiInternalRendererComposableDataTransferItem *item,
    const char *format, const char *payload,
    const char *sourceKind, const char *sourceIdentity) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, itemIndex, CJGUI_OWNER_PHASE_NATIVE_DATA_TRANSFER_ITEM, ^{
            status = CjguiSetComposableDataTransferItemOnMain(session, itemIndex, item, format, payload,
                                                               sourceKind, sourceIdentity);
        });
        return status;
    }
    return CjguiSetComposableDataTransferItemOnMain(session, itemIndex, item, format, payload,
                                                     sourceKind, sourceIdentity);
}

static CjguiInternalRendererStatus CjguiSetComposableSceneNodeOnMain(
    uint64_t session, uint32_t nodeIndex, const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion, NSData *imageEncodedData) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
#endif
    if (!node || nodeIndex >= ctx.stagedComposableNodes.count || node->projectionVersion != ctx.stagedComposableSceneVersion ||
        node->width < 0 || node->height < 0 || node->clipWidth < 0 || node->clipHeight < 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (CjguiComposableNodeHasGpuText(node->nodeKind) &&
        !CjguiComposableTextWithinLayoutBudget(value))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.forcedComposableSceneNodeFailures > 0) {
        ctx.forcedComposableSceneNodeFailures -= 1;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#endif
    // A transfer image can be declared directly by a normal application,
    // without a paste/drop prepare. Admit and decode it through the SAME
    // bounded domain path before COW staging, cache lookup, or the previous-
    // texture shortcut. A file-looking path must never turn transfer bytes
    // into an unbounded ordinary asset load.
    if (imageEncodedData) {
        NSString *transferPath = imageResourcePath ? [NSString stringWithUTF8String:imageResourcePath] : nil;
        NSString *transferId = imageResourceId ? [NSString stringWithUTF8String:imageResourceId] : nil;
        if (node->nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE ||
            ![transferPath hasPrefix:@"cjgui-transfer:"] || ![transferId isEqualToString:transferPath] ||
            imageResourceVersion != 0 || imageEncodedData.length == 0 ||
            imageEncodedData.length > 512u * 1024u) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
        uint32_t width = 0, height = 0;
        uint64_t decodeMicros = 0;
        CjguiInternalRendererStatus admitted = CjguiPrepareComposablePngTransferOnMain(
            session, imageResourcePath, imageEncodedData.bytes, (uint32_t)imageEncodedData.length,
            &width, &height, &decodeMicros);
        if (admitted != CJGUI_INTERNAL_RENDERER_OK) return admitted;
        // The scene itself, not the clipboard owner CAS, owns this texture.
        // Consume exactly the temporary preparation reference while keeping
        // the ready cache entry available for the candidate scene node.
        admitted = cjgui_internal_renderer_finish_composable_png_transfer(session, imageResourcePath, 1);
        if (admitted != CJGUI_INTERNAL_RENDERER_OK) return admitted;
    } else if (imageResourcePath && strncmp(imageResourcePath, "cjgui-transfer:", 15) == 0) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    CJGuiInternalComposableSceneNode *copy = CjguiCandidateWithStaticTextSource(ctx,
        ctx.stagedComposableNodes[nodeIndex], node, nodeIndex, node->projectionVersion);
    if (!copy) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx.stagedComposableNodes[nodeIndex] = copy;
    // A setter is the COW boundary. It runs only for Cangjie nodes whose
    // rendered/input state changed, so untouched staged entries still point
    // to the accepted live snapshot and cannot be mutated by this candidate.
    CJGuiInternalComposableSceneNode *live = nodeIndex < ctx.composableNodes.count
        ? ctx.composableNodes[nodeIndex] : nil;
    if (copy == live) {
        copy = CjguiCloneComposableSceneNode(ctx, live, nodeIndex, node->projectionVersion);
        if (!copy) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        ctx.stagedComposableNodes[nodeIndex] = copy;
    }
    if (node->fontFamily >= 4 && !CjguiFontResourceLease(node->fontFamily)) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    copy.node = *node; copy.index = nodeIndex;
    if (ctx.composableSceneNodeUpdateCount < UINT64_MAX) ctx.composableSceneNodeUpdateCount += 1;
    if (copy.node.preservesActiveLocalText != 0 && copy.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        ctx.composableLocalAcknowledgementCount += 1;
    }
    copy.label = label ? [NSString stringWithUTF8String:label] : @"";
    copy.value = value ? [NSString stringWithUTF8String:value] : @"";
    copy.preservedValueIsFrozen=NO;
    copy.imageResourcePath = imageResourcePath ? [NSString stringWithUTF8String:imageResourcePath] : @"";
    copy.imageEncodedData = [imageEncodedData copy];
    if ([copy.imageResourcePath hasPrefix:@"cjgui-transfer:"] &&
        (copy.imageEncodedData.length == 0 || copy.imageEncodedData.length > 512u * 1024u)) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    copy.imageResourceId = imageResourceId ? [NSString stringWithUTF8String:imageResourceId] : copy.imageResourcePath;
    copy.imageResourceVersion = imageResourceVersion;
    if (copy.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC) {
        CjguiInternalComposableVectorGeometry geometry = {0};
        if (!CjguiParseComposableVectorGeometry(copy.value, &geometry)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        // Local triangles are independent of paint but not of path/stroke
        // geometry. Keep a COW-reused cache only through paint/layout/clip
        // changes; a changed path gets exactly one new preparation on draw.
        if (!copy.hasVectorPreparedGeometry ||
            !CjguiComposableVectorPreparationGeometryEquals(copy.vectorPreparedGeometry, geometry)) {
            copy.vectorPreparedTriangles = nil;
            copy.vectorPreparedVertexBuffer = nil;
            copy.vectorPreparedVertexCount = 0;
            copy.vectorPreparedVertexBytes = 0;
            copy.hasVectorPreparedGeometry = NO;
            CjguiInternalComposableVectorGeometry emptyPreparedGeometry = {0};
            copy.vectorPreparedGeometry = emptyPreparedGeometry;
        }
        copy.vectorGeometry = geometry;
        copy.hasVectorGeometry = YES;
    } else {
        copy.hasVectorGeometry = NO;
        CjguiInternalComposableVectorGeometry emptyGeometry = {0};
        copy.vectorGeometry = emptyGeometry;
        copy.vectorPreparedTriangles = nil;
        copy.vectorPreparedVertexBuffer = nil;
        copy.vectorPreparedVertexCount = 0;
        copy.vectorPreparedVertexBytes = 0;
        copy.hasVectorPreparedGeometry = NO;
        copy.vectorPreparedGeometry = emptyGeometry;
    }
    if (copy.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) {
        NSString *resolved = nil;
        NSString *declaredCacheKey = CjguiComposableImageCacheKey(copy.imageResourcePath, copy.imageResourceId,
                                                                   copy.imageResourceVersion, &resolved);
        id<MTLTexture> previousTexture = copy.imageTexture;
        if (declaredCacheKey && previousTexture && [copy.imageTextureContentKey isEqualToString:declaredCacheKey]) {
            // A cache eviction drops only reuse ownership. The live/staged
            // node already has the exact declared texture, so a completion
            // for some other resource must not start it again.
            copy.imageTextureCacheKey = declaredCacheKey;
        } else {
        NSString *cacheKey = nil;
        uint32_t resourceState = CjguiComposableImageResourceFailed;
        id<MTLTexture> texture = CjguiComposableImageTexture(ctx, session, copy.imageResourcePath,
            copy.imageResourceId, copy.imageResourceVersion, copy.imageEncodedData, &cacheKey, &resourceState);
        copy.imageTextureCacheKey = cacheKey ?: @"";
        // Loading/failed resources are accepted projection states, never a
        // reason to reject a user action. Preserve a prior texture as a
        // visible fallback until the keyed completion causes one normal
        // refresh; a first load renders its declared fill/placeholder only.
            if (texture) {
                copy.imageTexture = texture;
                copy.imageTextureContentKey = cacheKey ?: @"";
            } else if (!previousTexture) {
                copy.imageTexture = nil;
                copy.imageTextureContentKey = @"";
            }
        }
        // Only an exact staged texture can take this session's lease. A
        // missing/failed image must leave the candidate's old projection
        // intact until commit or discard settles this session's hold.
        if ([copy.imageTextureContentKey isEqualToString:declaredCacheKey]) {
            CjguiTakeComposableImageCandidateLease(CjguiComposableImageDomainForSession(ctx), ctx,
                                                   declaredCacheKey, copy.imageTexture);
        }
    } else {
        copy.imageTexture = nil; copy.imageTextureCacheKey = @""; copy.imageTextureContentKey = @"";
    }
#ifdef CJGUI_INTERNAL_TESTING
    ctx.testComposableSceneSetMicros += CjguiMonotonicMicros() - started;
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_scene_node(
    uint64_t session, uint32_t nodeIndex, const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiCountSceneTransferEntry();
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeIndex, CJGUI_OWNER_PHASE_NATIVE_SCENE_NODE, ^{
            status = CjguiSetComposableSceneNodeOnMain(session, nodeIndex, node, label, value, imageResourcePath,
                                                        imageResourceId, imageResourceVersion, nil);
        });
        return status;
    }
    return CjguiSetComposableSceneNodeOnMain(session, nodeIndex, node, label, value, imageResourcePath,
                                              imageResourceId, imageResourceVersion, nil);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_scene_node_bytes(
    uint64_t session, uint32_t nodeIndex, const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion,
    const uint8_t *bytes, uint32_t length) {
    if (!bytes || length == 0 || length > 512u * 1024u) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    // Copy before crossing to another thread; the Cangjie raw-array borrow
    // ends when this call returns, never in the dispatched block.
    NSData *encoded = [NSData dataWithBytes:bytes length:length];
    if (!encoded) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiCountSceneTransferEntry();
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeIndex, CJGUI_OWNER_PHASE_NATIVE_SCENE_NODE, ^{
            status = CjguiSetComposableSceneNodeOnMain(session, nodeIndex, node, label, value,
                imageResourcePath, imageResourceId, imageResourceVersion, encoded);
        });
        return status;
    }
    return CjguiSetComposableSceneNodeOnMain(session, nodeIndex, node, label, value,
        imageResourcePath, imageResourceId, imageResourceVersion, encoded);
}

// Stores the accepted public semantic identity of one staged composable node.
// The identity is what a human-facing driver or assistant addresses an instance
// by; the rendered caption is only a projection and two instances can share it.
// This is a separate entry point so every existing node-setter caller (probes,
// native tests, the platform lab copy) keeps its signature.
static CjguiInternalRendererStatus CjguiSetComposableNodeSemanticIdentityOnMain(
    uint64_t session, uint32_t nodeIndex, const char *semanticId) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (nodeIndex >= ctx.stagedComposableNodes.count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneNode *copy = ctx.stagedComposableNodes[nodeIndex];
    CJGuiInternalComposableSceneNode *live = nodeIndex < ctx.composableNodes.count
        ? ctx.composableNodes[nodeIndex] : nil;
    // Same COW boundary as the node setter: an identity update must never mutate
    // a snapshot the accepted scene still presents.
    if (copy == live) {
        copy = CjguiCloneComposableSceneNode(ctx, live, nodeIndex,
                                            live ? live.node.projectionVersion : 0);
        if (!copy) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        ctx.stagedComposableNodes[nodeIndex] = copy;
    }
    copy.semanticId = semanticId ? [NSString stringWithUTF8String:semanticId] : @"";
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_node_semantic_identity(uint64_t session, uint32_t nodeIndex,
                                                              const char *semanticId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiCountSceneTransferEntry();
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeIndex, CJGUI_OWNER_PHASE_NATIVE_SEMANTIC_IDENTITY, ^{
            status = CjguiSetComposableNodeSemanticIdentityOnMain(session, nodeIndex, semanticId);
        });
        return status;
    }
    return CjguiSetComposableNodeSemanticIdentityOnMain(session, nodeIndex, semanticId);
}

static CjguiInternalRendererStatus CjguiSetComposableNodeSemanticMetadataOnMain(
    uint64_t session, uint32_t nodeIndex, const char *bindingKey, const char *rowKey,
    const char *parentRowKey, const char *semanticLabel) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (nodeIndex >= ctx.stagedComposableNodes.count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneNode *copy = ctx.stagedComposableNodes[nodeIndex];
    CJGuiInternalComposableSceneNode *live = nodeIndex < ctx.composableNodes.count
        ? ctx.composableNodes[nodeIndex] : nil;
    if (copy == live) {
        copy = CjguiCloneComposableSceneNode(ctx, live, nodeIndex,
                                            live ? live.node.projectionVersion : 0);
        if (!copy) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        ctx.stagedComposableNodes[nodeIndex] = copy;
    }
    copy.semanticBindingKey = bindingKey ? [NSString stringWithUTF8String:bindingKey] : @"";
    copy.semanticRowKey = rowKey ? [NSString stringWithUTF8String:rowKey] : @"";
    copy.semanticParentRowKey = parentRowKey ? [NSString stringWithUTF8String:parentRowKey] : @"";
    copy.semanticLabel = semanticLabel ? [NSString stringWithUTF8String:semanticLabel] : @"";
    copy.semanticHelp = @"";
    if (!copy.semanticBindingKey || !copy.semanticRowKey || !copy.semanticParentRowKey || !copy.semanticLabel) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiSetComposableSemanticHelpOnMain(uint64_t session,
    uint64_t preparationId, uint32_t index, const char *help) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    size_t length = help ? strnlen(help, 8193) : 0;
    if (length > 8192) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSString *value = help ? [[NSString alloc] initWithBytes:help length:length encoding:NSUTF8StringEncoding] : @"";
    if (!value) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSMutableArray *nodes = ctx.stagedComposableNodes;
    if (preparationId) {
        CjguiComposablePreparation *p = ctx.composablePreparation;
        if (!p || p.preparationId != preparationId || p.phase != 0 || p.nodeCursor || p.ready ||
            ![p.filled containsIndex:index]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        nodes = p.nodes;
    }
    if (index >= nodes.count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneNode *node = nodes[index];
    if (CjguiAccessibilitySameText(node.semanticHelp, value)) return CJGUI_INTERNAL_RENDERER_OK;
    // Reused nodes may still belong to the accepted scene. Never mutate that
    // scene while preparing a candidate which may later be refused.
    CJGuiInternalComposableSceneNode *copy = CjguiCloneComposableSceneNode(ctx, node, index, node.node.projectionVersion);
    if (!copy) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    copy.semanticHelp = value; nodes[index] = copy;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_node_semantic_help(uint64_t session,
    uint64_t preparationId, uint32_t nodeIndex, const char *help) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiCountSceneTransferEntry();
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeIndex, CJGUI_OWNER_PHASE_NATIVE_SEMANTIC_METADATA, ^{
            status = CjguiSetComposableSemanticHelpOnMain(session, preparationId, nodeIndex, help);
        });
        return status;
    }
    return CjguiSetComposableSemanticHelpOnMain(session, preparationId, nodeIndex, help);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_node_semantic_metadata(
    uint64_t session, uint32_t nodeIndex, const char *bindingKey, const char *rowKey,
    const char *parentRowKey, const char *semanticLabel) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiCountSceneTransferEntry();
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeIndex, CJGUI_OWNER_PHASE_NATIVE_SEMANTIC_METADATA, ^{
            status = CjguiSetComposableNodeSemanticMetadataOnMain(session, nodeIndex, bindingKey, rowKey,
                                                                  parentRowKey, semanticLabel);
        });
        return status;
    }
    return CjguiSetComposableNodeSemanticMetadataOnMain(session, nodeIndex, bindingKey, rowKey, parentRowKey,
                                                        semanticLabel);
}

// One candidate-scoped synchronous batch. It carries the exact node POD,
// UTF8/bytes, semantic identity/metadata/help and geometry sidecars that the
// legacy path sends one entry at a time. Every slot still goes through the
// same OnMain validators, COW boundary and rejection rules; a failure anywhere
// returns before geometry for the rest and the caller discards the whole
// candidate. Borrowed Cangjie buffers are valid only until this call returns.
static const uint32_t kCjguiComposableSceneBatchCapacity = 4096u;
static const uint32_t kCjguiComposableSceneBatchStringCapacity = 40960u;
static const uint64_t kCjguiComposableSceneBatchStringBytes = 8u * 1024u * 1024u;
static const uint32_t kCjguiComposableSceneBatchPayloadBytes = 8u * 1024u * 1024u;
static const uint32_t kCjguiComposableSceneBatchNodeFlag = 1u;
static const uint32_t kCjguiComposableSceneBatchBytesFlag = 2u;
static const uint32_t kCjguiComposableSceneBatchHelpFlag = 4u;
static const uint32_t kCjguiComposableSceneBatchStringsPerNode = 10u;

static CjguiInternalRendererStatus CjguiSetComposableSceneNodeBatchOnMain(
    uint64_t session, uint64_t projectionVersion, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes, uint32_t nodeCount,
    const uint32_t *nodeSlots, const uint64_t *imageVersions,
    const CjguiInternalRendererComposableGeometry *geometry,
    const uint32_t *flags, const uint32_t *stringBases, uint32_t stringCount,
    const char *const *strings, const uint32_t *byteOffsets, const uint32_t *byteLengths,
    const uint8_t *bytes, uint32_t byteLength, uint64_t deadlineNs) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
#ifdef CJGUI_INTERNAL_TESTING
    atomic_fetch_add_explicit(&gCjguiTestSceneBatchChunkCalls, 1, memory_order_relaxed);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkLastCount, count, memory_order_relaxed);
    uint32_t previousMax = atomic_load_explicit(&gCjguiTestSceneBatchChunkMaxCount, memory_order_relaxed);
    while (count > previousMax &&
           !atomic_compare_exchange_weak_explicit(&gCjguiTestSceneBatchChunkMaxCount, &previousMax, count,
                                                  memory_order_relaxed, memory_order_relaxed)) {}
    atomic_store_explicit(&gCjguiTestSceneBatchChunkLastPayloadBytes, byteLength, memory_order_relaxed);
#endif
    if (!count || count > kCjguiComposableSceneBatchCapacity ||
        firstIndex > UINT32_MAX - count ||
        firstIndex + count > ctx.stagedComposableNodes.count ||
        projectionVersion == 0 || projectionVersion != ctx.stagedComposableSceneVersion ||
        !nodes || !nodeSlots || !imageVersions || !geometry || !flags ||
        !stringBases || !strings || !byteOffsets || !byteLengths ||
        nodeCount > count || stringCount > kCjguiComposableSceneBatchStringCapacity ||
        byteLength > kCjguiComposableSceneBatchPayloadBytes ||
        (byteLength && !bytes)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#ifdef CJGUI_INTERNAL_TESTING
    {
        uint64_t callStringBytes = 0;
        for (uint32_t stringIndex = 0; stringIndex < stringCount; ++stringIndex) {
            const char *value = strings[stringIndex];
            if (value) callStringBytes += (uint64_t)strlen(value);
        }
        atomic_store_explicit(&gCjguiTestSceneBatchChunkLastStringBytes, callStringBytes, memory_order_relaxed);
        uint64_t previousStringMax =
            atomic_load_explicit(&gCjguiTestSceneBatchChunkMaxStringBytes, memory_order_relaxed);
        while (callStringBytes > previousStringMax &&
               !atomic_compare_exchange_weak_explicit(&gCjguiTestSceneBatchChunkMaxStringBytes,
                                                      &previousStringMax, callStringBytes,
                                                      memory_order_relaxed, memory_order_relaxed)) {}
        atomic_fetch_add_explicit(&gCjguiTestSceneBatchChunkTotalStringBytes, callStringBytes, memory_order_relaxed);
    }
#endif
    // A bounded admission check. The batch never abandons a candidate midway
    // for budget reasons; it matches or reduces the legacy path's work once
    // admitted, so an exhausted turn starts nothing rather than half-publishing.
    if (deadlineNs && cjgui_internal_renderer_owner_clock_ns() >= deadlineNs) {
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    uint64_t stringBytes = 0;
    for (uint32_t offset = 0; offset < count; ++offset) {
        uint32_t entryFlags = flags[offset];
        if (entryFlags & ~(kCjguiComposableSceneBatchNodeFlag |
                           kCjguiComposableSceneBatchBytesFlag |
                           kCjguiComposableSceneBatchHelpFlag)) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        if (!(entryFlags & kCjguiComposableSceneBatchNodeFlag)) {
            if (entryFlags & (kCjguiComposableSceneBatchBytesFlag | kCjguiComposableSceneBatchHelpFlag) ||
                byteLengths[offset] != 0) {
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            continue;
        }
        uint32_t slot = nodeSlots[offset];
        if (slot >= nodeCount || nodes[slot].projectionVersion != projectionVersion) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        uint32_t base = stringBases[offset];
        if (base > stringCount || stringCount - base < kCjguiComposableSceneBatchStringsPerNode) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        const char *const *entryStrings = strings + (size_t)base;
        for (uint32_t field = 0; field < kCjguiComposableSceneBatchStringsPerNode; ++field) {
            if (!entryStrings[field]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            size_t limit = field + 1u == kCjguiComposableSceneBatchStringsPerNode ? 8192u : 2u * 1024u * 1024u;
            size_t length = strnlen(entryStrings[field], limit + 1u);
            if (length > limit || stringBytes > kCjguiComposableSceneBatchStringBytes - length) {
                return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
            }
            stringBytes += length;
        }
        uint32_t entryBytes = byteLengths[offset];
        if (entryBytes) {
            uint32_t entryOffset = byteOffsets[offset];
            if (entryBytes > kCjguiComposableSceneBatchPayloadBytes ||
                entryOffset > byteLength || entryBytes > byteLength - entryOffset) {
                return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
            }
        }
    }
    for (uint32_t offset = 0; offset < count; ++offset) {
        if (!(flags[offset] & kCjguiComposableSceneBatchNodeFlag)) continue;
        uint32_t index = firstIndex + offset;
        uint32_t slot = nodeSlots[offset];
        const char *const *entryStrings = strings + (size_t)stringBases[offset];
        NSData *imageData = nil;
        if (byteLengths[offset]) {
            imageData = [NSData dataWithBytes:bytes + byteOffsets[offset] length:byteLengths[offset]];
            if (!imageData) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        CjguiInternalRendererStatus status = CjguiSetComposableSceneNodeOnMain(session, index,
            nodes + slot, entryStrings[0], entryStrings[1], entryStrings[2], entryStrings[3],
            imageVersions[slot], imageData);
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            status = CjguiSetComposableNodeSemanticIdentityOnMain(session, index, entryStrings[4]);
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            status = CjguiSetComposableNodeSemanticMetadataOnMain(session, index, entryStrings[5],
                entryStrings[6], entryStrings[7], entryStrings[8]);
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK &&
            (flags[offset] & kCjguiComposableSceneBatchHelpFlag)) {
            status = CjguiSetComposableSemanticHelpOnMain(session, 0, index, entryStrings[9]);
        }
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
#ifdef CJGUI_INTERNAL_TESTING
        if (atomic_load_explicit(&gCjguiTestSceneBatchFailAfter, memory_order_relaxed) > 0) {
            if (atomic_fetch_sub(&gCjguiTestSceneBatchFailAfter, 1) == 1) {
                // Injected per-slot failure after earlier slots were written.
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
        }
#endif
    }
    for (uint32_t offset = 0; offset < count; ++offset) {
        CjguiInternalRendererStatus status = CjguiSetComposableSceneGeometryOnMain(
            session, projectionVersion, firstIndex + offset, geometry + offset);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_scene_node_batch(
    uint64_t session, uint64_t projectionVersion, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes, uint32_t nodeCount,
    const uint32_t *nodeSlots, const uint64_t *imageVersions,
    const CjguiInternalRendererComposableGeometry *geometry,
    const uint32_t *flags, const uint32_t *stringBases, uint32_t stringCount,
    const char *const *strings, const uint32_t *byteOffsets, const uint32_t *byteLengths,
    const uint8_t *bytes, uint32_t byteLength, uint64_t deadlineNs) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiCountSceneTransferEntry();
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, projectionVersion, CJGUI_OWNER_PHASE_NATIVE_SCENE_NODE, ^{
            status = CjguiSetComposableSceneNodeBatchOnMain(session, projectionVersion, firstIndex, count,
                nodes, nodeCount, nodeSlots, imageVersions, geometry, flags, stringBases, stringCount,
                strings, byteOffsets, byteLengths, bytes, byteLength, deadlineNs);
        });
        return status;
    }
    return CjguiSetComposableSceneNodeBatchOnMain(session, projectionVersion, firstIndex, count,
        nodes, nodeCount, nodeSlots, imageVersions, geometry, flags, stringBases, stringCount,
        strings, byteOffsets, byteLengths, bytes, byteLength, deadlineNs);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_focus_composable_node(uint64_t session, uint64_t nodeId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        uint64_t dispatchStarted = cjgui_internal_renderer_owner_trace_ns();
        CjguiOwnerTraceDispatchSync(session, nodeId, CJGUI_OWNER_PHASE_NATIVE_FOCUS_NODE, ^{
            status = cjgui_internal_renderer_focus_composable_node(session, nodeId);
        });
        CjguiTraceOwnerPhase(session, "focus_composable_node.dispatch_sync", dispatchStarted);
        return status;
    }
    uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        CjguiInternalRendererStatus status = ctx
            ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        CjguiTraceOwnerPhase(session, "focus_composable_node.main", mainStarted);
        return status;
    }
    BOOL focused = [ctx.composableSceneOverlay focusCommittedNodeId:nodeId];
    CjguiTraceOwnerPhase(session, "focus_composable_node.main", mainStarted);
    return focused ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}
