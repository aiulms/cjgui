// Prepare and install the replacement selection source and receipt.

// Record only the specific main-thread adoption calls under investigation.
// This uses the existing bounded ring and performs no formatting or dispatch.
static uint64_t CjguiSelectionMainPhase(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *capsule, uint32_t kind, uint32_t phase, uint64_t span) {
    if (!ctx || !capsule || !CjguiOwnerPhaseTraceEnabled()) return 0;
    return CjguiOwnerTraceAppend(kind, ctx.rendererSessionToken,
        CjguiOwnerTraceCurrentTurn(),
        capsule.transferId, 0, ctx.sessionGeneration, phase, span);
}

static BOOL CjguiSelectionTransferBStillMatches(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *capsule, CjguiSelectionTransferBPreparation *b,
    CJGuiInternalComposableSceneNode **outNode, uint32_t *outState, BOOL *outViewportChanged) {
    if (outNode) *outNode = nil;
    if (outViewportChanged) *outViewportChanged = NO;
    if (!ctx || !capsule || !b || b.cancelled || ctx.destroyed ||
        capsule.transferId != b.transferId ||
        b.sessionGeneration != ctx.sessionGeneration || !CjguiSelectionTransferSourceSceneMatches(ctx, capsule) ||
        ctx.composableSceneOverlay != capsule.overlay || capsule.window != ctx.window ||
        ctx.selectionTransferId != capsule.transferId || !capsule.bBody ||
        !NSEqualRanges(b.selection, capsule.bSelection)) return NO;
    uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
    uint8_t cancelled = 0;
    if (!CjguiSelectionTransferCellState(ctx.rendererSessionToken, capsule.transferId, &state, &cancelled) ||
        state != CJGUI_SELECTION_TRANSFER_PENDING || cancelled) {
        if (outState) *outState = state;
        return NO;
    }
    CJGuiInternalComposableSceneNode *node = CjguiSelectionTransferTargetNode(ctx, capsule);
    if (!node) return NO;
    NSString *runs = ctx.composableTextStyleRunsRaw[@(capsule.bNodeId)] ?: @"";
    if (node != b.acceptedTarget || ![node.value isEqualToString:capsule.bBody] ||
        ![runs isEqualToString:b.encodedRuns] ||
        (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
         node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) ||
        node.node.nodeKind != capsule.bNodeKind ||
        node.node.nodeId != capsule.bNodeId || node.node.projectionVersion != capsule.bProjectionVersion ||
        node.node.resourceId != capsule.bResourceId ||
        b.admission.baseSceneVersion != capsule.bSceneVersion ||
        b.admission.projectionVersion != capsule.bProjectionVersion ||
        b.admission.bindingEpoch != capsule.bBindingEpoch)
        return NO;
    CjguiInternalRendererComposableNode frozen = capsule.bLayoutNode, current = node.node;
    if (frozen.nodeId != current.nodeId || frozen.width != current.width || frozen.height != current.height ||
        frozen.fontSize != current.fontSize || frozen.fontWeight != current.fontWeight ||
        frozen.fontFamily != current.fontFamily || frozen.textRed != current.textRed ||
        frozen.textGreen != current.textGreen || frozen.textBlue != current.textBlue) return NO;
    NSSize currentViewport = ctx.view.bounds.size;
    CGFloat currentScale = MAX(1.0, [ctx.view currentBackingScale]);
    if (!NSEqualSizes(currentViewport, b.admission.viewport) || currentScale != b.admission.scale) {
        if (outViewportChanged) {
            *outViewportChanged = YES;
            if (getenv("CJGUI_TRACE_IME_PUMP")) {
                fprintf(stderr, "CJGUI_SELECTION_B_VIEWPORT_CHANGED transfer=%llu scene=%llu "
                    "old=%.2fx%.2f@%.2f current=%.2fx%.2f@%.2f\n",
                    (unsigned long long)b.transferId, (unsigned long long)b.sceneVersion,
                    b.admission.viewport.width, b.admission.viewport.height, b.admission.scale,
                    currentViewport.width, currentViewport.height, currentScale);
            }
        }
        return NO;
    }
    if (outNode) *outNode = node;
    if (outState) *outState = state;
    return YES;
}

static CjguiInternalRendererStatus CjguiAdvanceSelectionTransferBPreparation(
    CJGuiInternalSession *ctx, CjguiSelectionTransferCapsule *capsule,
    uint64_t deadlineNs, uint8_t *outReady) {
    *outReady = 0;
    if (!ctx || !capsule || !capsule.bBody) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    BOOL shortText = capsule.bBody.length < 1024;
    if (deadlineNs && cjgui_internal_renderer_owner_clock_ns() >= deadlineNs)
        return CJGUI_INTERNAL_RENDERER_OK;
    if (capsule.bBody.length > CjguiTextPreparationWorkerMaxUtf16Length)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
    CJGuiInternalComposableSceneNode *node = nil;
    CjguiSelectionTransferBPreparation *b = capsule.bPreparation;
    BOOL viewportChanged = NO;
    if (b && !CjguiSelectionTransferBStillMatches(ctx, capsule, b, &node, &state, &viewportChanged)) {
        CjguiCancelSelectionTransferBPreparation(capsule);
        return viewportChanged ? CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (!b) {
        if (deadlineNs && cjgui_internal_renderer_owner_clock_ns() >= deadlineNs)
            return CJGUI_INTERNAL_RENDERER_OK;
        node = CjguiSelectionTransferTargetNode(ctx, capsule);
        if (!node) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if ((node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
             node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) ||
            ![node.value isEqualToString:capsule.bBody]) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        b = [CjguiSelectionTransferBPreparation new];
        CjguiComposablePreparation *admission = [CjguiComposablePreparation new];
        if (!b || !admission) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        b.transferId = capsule.transferId;
        b.sessionGeneration = ctx.sessionGeneration;
        b.sceneVersion = capsule.bSceneVersion;
        b.selection = capsule.bSelection;
        b.acceptedTarget = node;
        b.previousTargetLayout = node.preparedTextLayout;
        b.startedMonoNs = cjgui_internal_renderer_owner_clock_ns();
        b.encodedRuns = [capsule.bRuns copy] ?: @"";
        uint64_t bIdentity = atomic_fetch_add_explicit(&gCjguiNextSelectionBPreparationIdentity, 1,
            memory_order_relaxed);
        if (!bIdentity || bIdentity >= (UINT64_C(1) << 63)) {
            atomic_store_explicit(&gCjguiNextSelectionBPreparationIdentity, 2, memory_order_relaxed);
            bIdentity = 1;
        }
        admission.preparationId = (UINT64_C(1) << 63) | bIdentity;
        admission.sessionToken = ctx.rendererSessionToken;
        admission.sessionGeneration = ctx.sessionGeneration;
        admission.baseSceneVersion = capsule.bSceneVersion;
        admission.projectionVersion = capsule.bProjectionVersion;
        admission.bindingEpoch = capsule.bBindingEpoch;
        admission.scale = capsule.bLayoutScale;
        admission.viewport = capsule.bLayoutViewport;
        b.admission = admission;
        capsule.bPreparation = b;
    }
    if (!node) node = b.acceptedTarget;
    if (!CjguiSelectionTransferBStillMatches(ctx, capsule, b, &node, &state, &viewportChanged)) {
        CjguiCancelSelectionTransferBPreparation(capsule);
        return viewportChanged ? CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (b.ready) { *outReady = 1; return CJGUI_INTERNAL_RENDERER_OK; }
    CjguiComposablePreparation *admission = b.admission;
    CjguiTextPreparationWorkerJob *job = admission.textLayoutJob;
    CjguiTextPreparationWorkerInput *input = nil;
    CjguiPreparedTextNodeLayout *source = nil, *painter = nil;
    NSString *failure = nil;
    CjguiTextPreparationWorkerState jobState = CjguiTextPreparationWorkerStateQueued;
    BOOL reusedSpare = NO;
    if (shortText) {
        if (![NSThread isMainThread]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        if (!b.sourceLayout) {
            if (deadlineNs && cjgui_internal_renderer_owner_clock_ns() >= deadlineNs)
                return CJGUI_INTERNAL_RENDERER_OK;
            CJGuiInternalComposableSceneNode *frozenNode = [CJGuiInternalComposableSceneNode new];
            frozenNode.node = capsule.bLayoutNode; frozenNode.value = capsule.bBody;
            source = CjguiPrepareTextNodeLayout(frozenNode, capsule.bBody, capsule.bLayoutScale,
                CjguiComposableDecodeStyleRuns(b.encodedRuns), ctx);
            if (!source) {
                CjguiCancelSelectionTransferBPreparation(capsule);
                return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
            }
            b.sourceLayout = source;
        }
        source = b.sourceLayout;
        if (deadlineNs && cjgui_internal_renderer_owner_clock_ns() >= deadlineNs)
            return CJGUI_INTERNAL_RENDERER_OK;
        if (!CjguiTextPreparationForceCompleteLayout(source)) {
            CjguiCancelSelectionTransferBPreparation(capsule);
            return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        }
        if (deadlineNs && cjgui_internal_renderer_owner_clock_ns() >= deadlineNs)
            return CJGUI_INTERNAL_RENDERER_OK;
        input = [CjguiTextPreparationWorkerInput new];
        input.body = capsule.bBody; input.node = capsule.bLayoutNode;
        input.textRect = source.textRect; input.baseFont = CjguiComposableFont(node);
        painter = source;
        b.measuredExtent = [source.layoutManager usedRectForTextContainer:source.container].size;
        jobState = CjguiTextPreparationWorkerStateReady;
    } else if (!job) {
        uint64_t reservedBytes = admission.textLayoutPendingBytes;
        input = admission.textLayoutPendingInput;
        if (!input) input = CjguiCreateTextPreparationWorkerInput(ctx, admission, node,
            capsule.bBody, b.encodedRuns, &reservedBytes);
        if (!input || !reservedBytes) {
            CjguiCancelSelectionTransferBPreparation(capsule);
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        }
        CjguiSelectionTransferBSpare *spare = ctx.selectionBSpare;
        BOOL cacheIdentityMatches = spare && CjguiSelectionBInputsShareLayoutIdentity(spare.identity, input);
        BOOL cacheGraphMatches = spare && CjguiSelectionBSpareLayoutMatches(spare.painter, input);
        if (spare && !spare.inUse && cacheIdentityMatches && cacheGraphMatches) {
            spare.inUse = YES;
            b.reusedSpare = spare;
            b.workerInput = input;
            source = spare.painter;
            painter = spare.painter;
            b.measuredExtent = spare.measuredExtent;
            reusedSpare = YES;
            jobState = CjguiTextPreparationWorkerStateReady;
            admission.textLayoutPendingInput = nil;
            admission.textLayoutPendingBytes = 0;
        } else {
            if (spare && getenv("CJGUI_TEXT_PREPARE_TRACE")) fprintf(stderr,
                "CJGUI_SELECTION_B_SPARE_MISS transfer=%llu in_use=%u identity=%u graph=%u scene=%llu/%llu binding=%llu/%llu projection=%llu/%llu node=%llu/%llu body=%lu/%lu\n",
                (unsigned long long)capsule.transferId,(unsigned)spare.inUse,
                (unsigned)cacheIdentityMatches,(unsigned)cacheGraphMatches,
                (unsigned long long)spare.identity.baseSceneVersion,(unsigned long long)input.baseSceneVersion,
                (unsigned long long)spare.identity.bindingEpoch,(unsigned long long)input.bindingEpoch,
                (unsigned long long)spare.identity.projectionVersion,(unsigned long long)input.projectionVersion,
                (unsigned long long)spare.identity.nodeId,(unsigned long long)input.nodeId,
                (unsigned long)spare.identity.body.length,(unsigned long)input.body.length);
            // A cold/different identity may need the same global bytes held by
            // detached spares. Evict them before it joins the fair worker queue.
            CjguiDiscardIdleSelectionBSpares();
            CjguiTextPreparationAdmission result = CjguiTextPreparationAdmissionNotAdmitted;
            job = CjguiTextPreparationReserve(admission, reservedBytes, &result);
            if (!job) {
                if (result == CjguiTextPreparationAdmissionWaiting) {
                    admission.textLayoutPendingInput = input;
                    admission.textLayoutPendingBytes = reservedBytes;
                    return CJGUI_INTERNAL_RENDERER_OK;
                }
                CjguiCancelSelectionTransferBPreparation(capsule);
                return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
            }
            admission.textLayoutPendingInput = nil;
            admission.textLayoutPendingBytes = 0;
            pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
            job.input = input;
            job.workerLive = YES;
            job.traceTransferId = capsule.transferId;
            job.traceOwnerTurn = CjguiOwnerTraceCurrentTurn();
            admission.textLayoutJob = job;
            pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
            CjguiSelectionBWorkerTrace(job, input, CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, 320, reservedBytes);
            dispatch_async(CjguiTextPreparationWorkerQueue(), ^{ CjguiRunTextPreparationWorker(job); });
            return CJGUI_INTERNAL_RENDERER_OK;
        }
    }
    if (!shortText && !reusedSpare) {
        pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
        jobState = job.state;
        if (job.workerLive || jobState == CjguiTextPreparationWorkerStateQueued ||
            jobState == CjguiTextPreparationWorkerStateRunning) {
            pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        input = job.input; source = job.sourceLayout; painter = job.painter; failure = job.failure;
        pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    }
    uint64_t identityPhase = CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_BEGIN, 331, 0);
    BOOL identityMatches = CjguiSelectionTransferBStillMatches(ctx, capsule, b, &node, &state, NULL) &&
        (shortText || CjguiTextPreparationInputMatches(ctx, admission, node, input));
    CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_END, 331, identityPhase);
    if (!identityMatches) {
        CjguiCancelSelectionTransferBPreparation(capsule);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (jobState != CjguiTextPreparationWorkerStateReady || !source || !painter ||
        (!shortText && !reusedSpare && (source == painter || source.storage == painter.storage ||
         source.layoutManager == painter.layoutManager || source.container == painter.container)) ||
        ![source.storage.string isEqualToString:capsule.bBody] ||
        source.layoutManager.firstUnlaidCharacterIndex < source.storage.length ||
        painter.layoutManager.firstUnlaidCharacterIndex < painter.storage.length ||
        (failure && failure.length)) {
        CjguiCancelSelectionTransferBPreparation(capsule);
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    }

    // The worker is fully retired before the main thread adopts either graph.
    // Keep the reservation/slot live while the private B graphs are pending
    // installation; cancellation or commit releases it exactly once.
    source.positionLease = ++gCjguiNextPreparedTextPositionLease;
    source.diagnosticSession = ctx;
    painter.positionLease = ++gCjguiNextPreparedTextPositionLease;
    painter.diagnosticSession = ctx;
    CJGuiInternalComposableSceneOverlay *accepted = capsule.overlay;
    NSFont *baseFont = input.baseFont ?: CjguiComposableFont(node);
    NSColor *baseColor = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
        blue:node.node.textBlue alpha:1.0];
    // A plain NSTextView's default typing dictionary contains its system font
    // and foreground colour; paragraph behavior remains AppKit's default.
    // Recreate those declared defaults from B, without allocating a throwaway
    // default NSTextView/TextKit graph just to copy its attributes.
    NSMutableDictionary *typing = [NSMutableDictionary dictionaryWithCapacity:2];
    if (baseFont) typing[NSFontAttributeName] = baseFont;
    if (baseColor) typing[NSForegroundColorAttributeName] = baseColor;
    uint64_t overlayPhase = CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_BEGIN, 332, 0);
    CJGuiInternalComposableSceneOverlay *prepared = [[CJGuiInternalComposableSceneOverlay alloc]
        initForSelectionBPreparationWithFrame:accepted.frame session:ctx sourceLayout:source
        targetNode:node typingAttributes:typing];
    CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_END, 332, overlayPhase);
    if (!prepared) {
        CjguiCancelSelectionTransferBPreparation(capsule);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    prepared.detachedSourceRuns = @{ @(capsule.bNodeId): b.encodedRuns ?: @"" };
    prepared.appearance = accepted.effectiveAppearance;
    prepared.nodes = capsule.candidateSceneTransfer ? ctx.stagedComposableNodes : accepted.nodes;
    prepared.activeNodeIndex = node.index; prepared.activeNodeId = capsule.bNodeId;
    prepared.activeProjectionVersion = capsule.bProjectionVersion;
    prepared.activeNodeResourceId = capsule.bResourceId; prepared.activeNodeKind = capsule.bNodeKind;
    prepared.multilineScrollOffsets = [accepted.multilineScrollOffsets mutableCopy];
    prepared.multilineLayoutCache = [accepted.multilineLayoutCache mutableCopy];
    prepared.multilineLayoutCacheOrder = [accepted.multilineLayoutCacheOrder mutableCopy];
    prepared.activeTextBodyGeneration = accepted.activeTextBodyGeneration;
    prepared.activeLocalEditGeneration = accepted.activeLocalEditGeneration;
    prepared.activeLocalEditSettledGeneration = accepted.activeLocalEditSettledGeneration;
    CJGuiInternalComposableInputProxy *proxy = (id)prepared.inputProxy;
    if (!proxy || proxy.textStorage != source.storage || proxy.layoutManager != source.layoutManager ||
        proxy.textContainer != source.container || source.layoutManager.firstUnlaidCharacterIndex < source.storage.length) {
        CjguiCancelSelectionTransferBPreparation(capsule);
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    }
    uint64_t selectedPhase = CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_BEGIN, 349, 0);
    proxy.selectedRange = b.selection;
    CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_END, 349, selectedPhase);
    prepared.activeTextBaseFont = baseFont;
    prepared.inputProxyAssignedBaseFont = baseFont;
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        CGFloat contentWidth = MAX(1.0, node.node.width - 14.0);
        prepared.activeTextLayoutSignature = [prepared activeTextLayoutSignatureForNode:node contentWidth:contentWidth];
        prepared.activeTextAttributeSignature = [prepared activeTextAttributeSignatureForNode:node];
        prepared.activeTextRunsSignature = [prepared activeTextRunsSignatureForNode:node];
        prepared.activeTextFallbackRunsDirty = NO;
        prepared.activeTextFallbackNeedsFullRefresh = NO;
        prepared.activeTextFallbackHasDirtyRange = NO;
        prepared.activeTextLayoutNeedsVisibleGlyphs = NO;
        prepared.activeTextBodyGeneration = MAX((uint64_t)1, accepted.activeTextBodyGeneration);
        prepared.activeTextAttributedGeneration = MAX((uint64_t)1, accepted.activeTextAttributedGeneration);
    }
    uint64_t readbackPhase = CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_BEGIN, 336, 0);
    BOOL readbackMatches = !(proxy.textStorage != source.storage || proxy.layoutManager != source.layoutManager ||
        proxy.textContainer != source.container || ![proxy.string isEqualToString:capsule.bBody] ||
        !NSEqualRanges(proxy.selectedRange, b.selection) ||
        source.layoutManager.firstUnlaidCharacterIndex < source.storage.length);
    CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_END, 336, readbackPhase);
    if (!readbackMatches) {
        CjguiCancelSelectionTransferBPreparation(capsule);
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    }
    b.sourceLayout = source; b.painter = painter;
    // A warm spare owns the matching extent as well as the complete graph.
    // It has no worker job: reading a struct result from nil would replace
    // the retained extent with zero and erase scrolled text coverage.
    if (job) b.measuredExtent = job.measuredExtent;
    b.workerStartedMonoNs = job ? job.workerStartedMicros * UINT64_C(1000) : 0;
    b.workerCompletedMonoNs = job ? job.workerCompletedMicros * UINT64_C(1000) : 0;
    b.workerInput = input;
    if (shortText) {
        NSArray<NSValue *> *rects = nil; NSRect caret = NSZeroRect;
        if (!CjguiSelectionTransferBStillMatches(ctx, capsule, b, &node, &state, NULL) ||
            !CjguiBuildAcceptedTextSelectionGeometry(ctx, node, source, proxy, b.selection,
                &rects, &caret, capsule.candidateSceneTransfer)) {
            CjguiCancelSelectionTransferBPreparation(capsule);
            return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        }
    }
    b.preparedOverlay = prepared; b.ready = YES;
    capsule.preparedOverlay = prepared;
    admission.textLayoutJob = job;
    if (CjguiOwnerPhaseTraceEnabled()) {
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, ctx.rendererSessionToken,
            CjguiOwnerTraceCurrentTurn(), capsule.transferId,
            job ? job.generation : 0, b.sessionGeneration, 325, input.body.length);
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, ctx.rendererSessionToken,
            CjguiOwnerTraceCurrentTurn(), capsule.transferId,
            job ? job.generation : 0, b.sessionGeneration, 326, reusedSpare ? 1 : 0);
    }
    *outReady = 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_prepare_b(
    uint64_t session, uint64_t transferId, uint64_t deadlineNs, uint8_t *outReady) {
    if (!outReady || !transferId) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outReady = 0;
    uint64_t callerStart = cjgui_internal_renderer_owner_clock_ns();
    __block uint64_t startedMono = 0, mainSpanNs = 0, cumulativeMainNs = 0;
    __block uint64_t workerStartedNs = 0, workerCompletedNs = 0;
    __block BOOL traceCandidate = NO;
    CjguiInternalRendererStatus status = CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        uint64_t serviceStart = cjgui_internal_renderer_owner_clock_ns();
        CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
        uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY; uint8_t cancelled = 0;
        if (!capsule || capsule.transferId != transferId || ctx.selectionTransferId != transferId ||
            !capsule.bInputBasis || !CjguiSelectionTransferCellState(session, transferId, &state, &cancelled) ||
            state != CJGUI_SELECTION_TRANSFER_PENDING || cancelled) {
            if (capsule && capsule.transferId == transferId) CjguiCancelSelectionTransferBPreparation(capsule);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        traceCandidate = YES;
        CjguiInternalRendererStatus result = CjguiAdvanceSelectionTransferBPreparation(
            ctx, capsule, deadlineNs, outReady);
        uint64_t serviceEnd = cjgui_internal_renderer_owner_clock_ns();
        mainSpanNs = serviceEnd >= serviceStart ? serviceEnd - serviceStart : 0;
        CjguiSelectionTransferBPreparation *b = capsule.bPreparation;
        if (b) {
            startedMono = b.startedMonoNs;
            b.mainServiceNs = CjguiSaturatingAddU64(b.mainServiceNs, mainSpanNs);
            cumulativeMainNs = b.mainServiceNs;
            CjguiTextPreparationWorkerJob *job = b.admission.textLayoutJob;
            if (job) {
                pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
                b.workerStartedMonoNs = job.workerStartedMicros * UINT64_C(1000);
                b.workerCompletedMonoNs = job.workerCompletedMicros * UINT64_C(1000);
                pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
            }
            workerStartedNs = b.workerStartedMonoNs;
            workerCompletedNs = b.workerCompletedMonoNs;
        }
        return result;
    });
    uint64_t callerEnd = cjgui_internal_renderer_owner_clock_ns();
    if (traceCandidate && getenv("CJGUI_TEXT_PREPARE_TRACE")) {
        uint64_t total = *outReady && startedMono && callerEnd >= startedMono ? callerEnd - startedMono : 0;
        fprintf(stderr, "CJGUI_SELECTION_B_PREPARE transfer=%llu status=%u ready=%u "
            "started_mono_ns=%llu caller_span_ns=%llu main_service_ns=%llu cumulative_main_service_ns=%llu "
            "total_to_ready_ns=%llu worker_started_mono_ns=%llu worker_completed_mono_ns=%llu\n",
            (unsigned long long)transferId, (unsigned)status, *outReady,
            (unsigned long long)startedMono,
            (unsigned long long)(callerEnd >= callerStart ? callerEnd - callerStart : 0),
            (unsigned long long)mainSpanNs, (unsigned long long)cumulativeMainNs,
            (unsigned long long)total, (unsigned long long)workerStartedNs,
            (unsigned long long)workerCompletedNs);
    }
    return status;
}

#ifdef CJGUI_INTERNAL_TESTING
// One-shot FIFO race fixture. The hook is armed by a test for one renderer
// session, then consumed only while its selection B decision is still Pending
// and the accepted overlay has a captured pointer. It exercises the ordinary
// mouseDragged -> selection-transfer admission -> captured UPDATE route.
static uint64_t gCjguiTestPendingSelectionUpdateSession = 0;
static NSPoint gCjguiTestPendingSelectionUpdatePoint = {0, 0};
static BOOL gCjguiTestPendingSelectionUpdateArmed = NO;
static BOOL gCjguiTestPendingSelectionUpdateConsumed = NO;
static uint64_t gCjguiTestSelectionGeometryRejectSession = 0;
static BOOL gCjguiTestSelectionGeometryRejectArmed = NO;
static BOOL gCjguiTestSelectionGeometryRejectConsumed = NO;

static BOOL CjguiTestConsumeSelectionGeometryReject(uint64_t session) {
    if (!gCjguiTestSelectionGeometryRejectArmed ||
        gCjguiTestSelectionGeometryRejectSession != session) return NO;
    gCjguiTestSelectionGeometryRejectArmed = NO;
    gCjguiTestSelectionGeometryRejectConsumed = YES;
    return YES;
}

static BOOL CjguiTestInjectPendingSelectionUpdate(uint64_t session,
    CJGuiInternalComposableSceneOverlay *overlay, uint64_t transferId) {
    if (!gCjguiTestPendingSelectionUpdateArmed ||
        gCjguiTestPendingSelectionUpdateSession != session || !overlay ||
        !overlay.pointerCaptureActive) return NO;
    uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
    uint8_t cancelled = 0;
    if (!CjguiSelectionTransferCellState(session, transferId, &state, &cancelled) ||
        state != CJGUI_SELECTION_TRANSFER_PENDING || cancelled) return NO;
    gCjguiTestPendingSelectionUpdateArmed = NO;
    gCjguiTestPendingSelectionUpdateConsumed = YES;
    NSPoint windowPoint = [overlay convertPoint:gCjguiTestPendingSelectionUpdatePoint toView:nil];
    NSEvent *event = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged
        location:windowPoint modifierFlags:0 timestamp:0.01 windowNumber:overlay.window.windowNumber
        context:nil eventNumber:1 clickCount:1 pressure:1.0];
    if (!event) return NO;
    [overlay mouseDragged:event];
    return YES;
}
#endif

// A selection transfer is anchored to its SOURCE identity, not to the display
// generation it happened to be captured in. Zed keeps selections as buffer
// Anchors and re-resolves them against the current DisplaySnapshot
// (crates/editor/src/selections_collection.rs: `Selection<Anchor>`,
// `all_anchors(&snapshot)`), so rebuilding the display never invalidates a
// selection. Here the same node, resource, projection, body and range still
// resolve in the live scene, so a scene published between prepare and install --
// including the one this very selection update causes -- must re-base the
// transfer onto the live scene instead of refusing it. The old-scene gate that
// governs PUBLISHED decorations (CjguiEffectiveDeclaredSelectionDecorations)
// is deliberately untouched: a newer accepted scene still wins as a whole.
static BOOL CjguiRebaseSelectionTransferScene(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *capsule) {
    if (!ctx || !capsule || capsule.bSceneVersion == ctx.composableSceneVersion) return YES;
    if (!capsule.overlay || capsule.overlay != ctx.composableSceneOverlay) return NO;
    NSInteger index = CjguiSelectionTransferFindNodeIndex(capsule.overlay, capsule.bNodeId,
        capsule.bProjectionVersion, capsule.bResourceId, capsule.bNodeKind);
    if (index == NSNotFound) return NO;
    CJGuiInternalComposableSceneNode *node = capsule.overlay.nodes[index];
    if (node.node.nodeKind != capsule.bNodeKind ||
        node.node.nodeId != capsule.bNodeId ||
        node.node.resourceId != capsule.bResourceId ||
        node.node.projectionVersion != capsule.bProjectionVersion ||
        ![node.value isEqualToString:capsule.bBody]) return NO;
    uint64_t previous = capsule.bSceneVersion;
    capsule.bSceneVersion = ctx.composableSceneVersion;
    if (capsule.bPreparation) {
        capsule.bPreparation.sceneVersion = capsule.bSceneVersion;
        capsule.bPreparation.admission.baseSceneVersion = capsule.bSceneVersion;
    }
    if (getenv("CJGUI_SELECTION_REBASE_TRACE"))
        fprintf(stderr, "CJGUI_SELECTION_REBASE from=%llu to=%llu node=%llu projection=%llu\n",
            (unsigned long long)previous, (unsigned long long)capsule.bSceneVersion,
            (unsigned long long)capsule.bNodeId, (unsigned long long)capsule.bProjectionVersion);
    return YES;
}

static CjguiInternalRendererStatus CjguiPrepareSelectionTransferInstallation(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *c, CJGuiInternalComposableSceneNode **outNode,
    CJGuiInternalComposableSceneOverlay **outPrepared, NSArray<NSValue *> **outRects,
    NSRect *outCaret, CjguiInternalSelectionTransferReceipt *outReceipt) {
    uint64_t session=ctx.rendererSessionToken, transferId=c.transferId;
        CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
        uint32_t state=0; uint8_t cancelled=0;
        BOOL hasDecision = CjguiSelectionTransferCellState(session,transferId,&state,&cancelled);
        if (!c || c.transferId!=transferId || !c.bInputBasis || c.overlay!=o ||
            c.proxy!=o.inputProxy || c.window!=ctx.window || !hasDecision ||
            state!=CJGUI_SELECTION_TRANSFER_PENDING || cancelled) {
            if (c && c.transferId==transferId && (cancelled || state!=CJGUI_SELECTION_TRANSFER_PENDING))
                CjguiCancelSelectionTransferBPreparation(c);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        CJGuiInternalComposableSceneNode *node=CjguiSelectionTransferTargetNode(ctx,c);
        if (!node) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSRange wanted=CjguiComposedSelection(c.bBody,c.bSelection.location,NSMaxRange(c.bSelection));
        if (![node.value isEqualToString:c.bBody] || !NSEqualRanges(wanted,c.bSelection) ||
            ctx.installedRangeProxyGeneration==UINT64_MAX || o.installedRangeSelectionRevision==UINT64_MAX)
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        // Source identity is intact, so a scene advance re-bases instead of
        // refusing. A transfer whose node/body/range no longer resolves above
        // still fails, so this is not a gate removal.
        if (!c.candidateSceneTransfer && !CjguiRebaseSelectionTransferScene(ctx, c))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (!CjguiSelectionTransferSourceSceneMatches(ctx,c))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;

        CjguiSelectionTransferBPreparation *bPreparation = c.bPreparation;
        uint32_t pendingState = CJGUI_SELECTION_TRANSFER_EMPTY;
        if (!bPreparation || !bPreparation.ready || bPreparation.cancelled ||
            !bPreparation.preparedOverlay || !bPreparation.sourceLayout ||
            !CjguiSelectionTransferBStillMatches(ctx, c, bPreparation, &node, &pendingState, NULL) ||
            bPreparation.preparedOverlay.inputProxy.textStorage != bPreparation.sourceLayout.storage ||
            bPreparation.sourceLayout.layoutManager.firstUnlaidCharacterIndex < bPreparation.sourceLayout.storage.length)
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        CJGuiInternalComposableSceneOverlay *prepared = bPreparation.preparedOverlay;
        uint64_t geometryPhase = CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_BEGIN, 352, 0);
        NSArray<NSValue *> *candidateSelectionRects = nil;
        NSRect candidateSelectionCaret = NSZeroRect;
        CjguiPreparedTextNodeLayout *candidateSelectionLayout = bPreparation.sourceLayout;
#ifdef CJGUI_INTERNAL_TESTING
        if (CjguiTestConsumeSelectionGeometryReject(session))
            return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
#endif
        BOOL geometryReady = c.candidateSceneTransfer
            ? CjguiBuildAcceptedTextSelectionGeometry(ctx, node, candidateSelectionLayout, prepared.inputProxy, wanted,
                &candidateSelectionRects, &candidateSelectionCaret, YES)
            : [prepared prepareSourceSelectionGeometryForNode:node layout:candidateSelectionLayout
                proxy:prepared.inputProxy selection:wanted selectionRects:&candidateSelectionRects caret:&candidateSelectionCaret];
        CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_END, 352, geometryPhase);
        if (!geometryReady) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
#ifdef CJGUI_INTERNAL_TESTING
        // Trigger a real captured UPDATE while this transfer is still Pending,
        // before B takes responder/ownership. Production has no branch here.
        (void)CjguiTestInjectPendingSelectionUpdate(session, o, transferId);
#endif
        // Attach and configure delegates before taking the decision lease.
        uint64_t hostPhase = CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_BEGIN, 353, 0);
        [prepared.inputScrollProxy removeFromSuperview];
        [o addSubview:prepared.inputScrollProxy];
        prepared.inputProxy.delegate=o;
        ((CJGuiInternalComposableInputProxy *)prepared.inputProxy).composableOverlay=o;
        BOOL hostReady = [o activateInputHost];
        CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_END, 353, hostPhase);
        if (!hostReady) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        c.preparedSourceResponder=ctx.window.firstResponder;
#ifdef CJGUI_INTERNAL_TESTING
        const char *corrupt=getenv("CJGUI_TEST_SELECTION_TRANSFER_CORRUPT_B_BEFORE_VERIFY");
        if (corrupt && strcmp(corrupt,"1")==0) {
            unsetenv("CJGUI_TEST_SELECTION_TRANSFER_CORRUPT_B_BEFORE_VERIFY");
            NSRange bad=wanted; bad.location=bad.location==0?1:0;
            prepared.inputProxy.selectedRange=bad;
        }
#endif
        // These are real readbacks, all before Finalizing. Inputs during any
        // AppKit callback abort Pending and execute once against A's FIFO.
        if (!c.candidateSceneTransfer && !CjguiRebaseSelectionTransferScene(ctx, c))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (!CjguiSelectionTransferSourceSceneMatches(ctx,c) || c.proxy!=o.inputProxy ||
            ![c.proxy.textStorage isEqualToAttributedString:c.aBody] ||
            !NSEqualRanges(c.proxy.selectedRange,c.aSelection) ||
            ![prepared.inputProxy.string isEqualToString:c.bBody] ||
            !NSEqualRanges(prepared.inputProxy.selectedRange,wanted) || prepared.inputProxy.hasMarkedText ||
            ((prepared.inputProxy.layoutManager.firstUnlaidCharacterIndex <
                prepared.inputProxy.textStorage.length || prepared.inputProxy.textStorage != bPreparation.sourceLayout.storage)) ||
            ctx.installedRangeBasis!=c.aInstalledRangeBasis ||
            ctx.installedRangeProxyGeneration!=c.aProxyGeneration ||
            o.installedRangeSelectionRevision!=c.aSelectionRevision ||
            ctx.ownedTextSessionBindingEpoch!=c.aOwnedTextSessionBindingEpoch ||
            !CjguiInputProxyIsFirstResponder(o)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInstalledRangeState *basis=c.bInputBasis;
        basis.proxy=prepared.inputProxy; basis.proxyGeneration=c.aProxyGeneration+1;
        basis.selectionRevision=c.aSelectionRevision+1;
        basis.actualSelectionStart16=(uint32_t)wanted.location;
        basis.actualSelectionEnd16=(uint32_t)NSMaxRange(wanted);
        basis.hasReceipt=YES; basis.active=YES;
        basis.installedProjectionVersion=c.bProjectionVersion;
        CjguiInternalSelectionTransferReceipt receipt={0};
        receipt.transferId=transferId; receipt.sceneVersion=c.bSceneVersion; receipt.bindingEpoch=c.bBindingEpoch;
        receipt.nodeId=c.bNodeId; receipt.projectionVersion=c.bProjectionVersion;
        receipt.resourceId=c.bResourceId; receipt.nodeKind=c.bNodeKind;
        receipt.selectionStart16=basis.actualSelectionStart16; receipt.selectionEnd16=basis.actualSelectionEnd16;
        receipt.selectionRevision=basis.selectionRevision; receipt.proxyGeneration=basis.proxyGeneration;
        receipt.firstResponder=1;
        if (c.candidateSceneTransfer) c.candidateSelectionLayout=candidateSelectionLayout;
        *outNode=node; *outPrepared=prepared; *outRects=candidateSelectionRects;
        *outCaret=candidateSelectionCaret; *outReceipt=receipt;
        return CJGUI_INTERNAL_RENDERER_OK;
}

static void CjguiMovePreparedSelectionTransfer(CJGuiInternalSession *ctx, CjguiSelectionTransferCapsule *c,
    CJGuiInternalComposableSceneOverlay *prepared) {
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis=c.bInputBasis;
        // Callback-free publication. Every released reference is also retained
        // by c/prepared; no resource retirement can run in this interval.
        [o swapPrivateInputGraphWith:prepared];
        ctx.ownedTextSessionNodeId=c.bNodeId; ctx.ownedTextSessionResourceId=c.bResourceId;
        ctx.ownedTextSessionNodeKind=c.bNodeKind; ctx.ownedTextSessionBindingEpoch=c.bBindingEpoch;
        ctx.installedRangeBasis=basis; ctx.installedRangeProvisional=nil; ctx.installedRangeRecoveryBlock=nil;
        ctx.installedRangeProxyGeneration=basis.proxyGeneration;
        o.installedRangeSelectionRevision=basis.selectionRevision;
        ctx.installedRangeBytesUsed=c.aBytesUsed-CjguiInstalledRangeStateBytes(c.aInstalledRangeBasis)+basis.sourceUtf8.length;
        ctx.installedRangeObservedAckVersion=basis.candidate.ownerVersion;
        o.sourceInputParked=NO; ctx.sourceHandoffInputBlocked=NO;
#ifdef CJGUI_INTERNAL_TESTING
        ctx.testJointGraphCalls++;
#endif
        CjguiTraceJointInstallation(ctx,"joint_graph",c.transferId);
 }

CjguiInternalRendererStatus cjgui_internal_renderer_prepare_candidate_selection(uint64_t session,
    uint64_t transferId, uint64_t deadlineNs, uint8_t *outReady) {
    if (!outReady) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outReady=0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
        if (!c || c.transferId!=transferId || !c.candidateSceneTransfer)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (c.candidateInstallReady) { *outReady=1; return CJGUI_INTERNAL_RENDERER_OK; }
        uint8_t prepared=0;
        CjguiInternalRendererStatus status=CjguiAdvanceSelectionTransferBPreparation(ctx,c,deadlineNs,&prepared);
        if (status!=CJGUI_INTERNAL_RENDERER_OK || !prepared) return status;
        CJGuiInternalComposableSceneNode *node=nil; CJGuiInternalComposableSceneOverlay *graph=nil;
        NSArray<NSValue *> *rects=nil; NSRect caret=NSZeroRect; CjguiInternalSelectionTransferReceipt receipt={0};
        status=CjguiPrepareSelectionTransferInstallation(ctx,c,&node,&graph,&rects,&caret,&receipt);
        if (status!=CJGUI_INTERNAL_RENDERER_OK) return status;
        if (c.candidateSelectionLayout) {
            // The prepared B graph is immutable and belongs to this private
            // scene. Selection-only staging may still share A's node object.
            if ([ctx.composableNodes containsObject:node]) {
                node=CjguiCloneComposableSceneNode(ctx,node,node.index,ctx.stagedComposableSceneVersion);
                if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                ctx.stagedComposableNodes[node.index]=node;
            }
            node.preparedTextLayout=c.candidateSelectionLayout;
        }
        node.textSelectionRects=rects; node.textSelectionTransferId=transferId;
        if (!node.textCaretIsDeclared) node.textCaretRect=caret;
        c.preparedOverlay=graph; c.candidateReceipt=receipt;
        c.candidateSelectionRects=rects; c.candidateSelectionCaret=caret;
        c.candidateInstallReady=YES; *outReady=1;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static void CjguiPublishSelectionTransferReceipt(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *c, CJGuiInternalComposableSceneNode *node) {
    uint64_t transferId=c.transferId; CjguiInstalledRangeState *basis=c.bInputBasis;
    ctx.selectionReceiptPointerDispatch=c.pointerSelectionDispatch;
            ctx.selectionPaintTransferId = transferId;
            ctx.selectionPaintSessionGeneration = ctx.sessionGeneration;
            ctx.selectionPaintWindowToken = basis.candidate.windowInstanceToken;
            ctx.selectionPaintBindingEpoch = basis.candidate.bindingEpoch;
            ctx.selectionPaintProxyGeneration = basis.proxyGeneration;
            ctx.selectionPaintNativeRevision = basis.selectionRevision;
            ctx.selectionPaintInstalledScene = c.bSceneVersion;
            ctx.selectionPaintOwnerVersion = basis.candidate.ownerVersion;
            ctx.selectionPaintOwnerRevision = -1;
            ctx.selectionReceiptTransferId = transferId;
            ctx.selectionReceiptSceneVersion = c.bSceneVersion;
            ctx.selectionReceiptBindingEpoch = basis.candidate.bindingEpoch;
            ctx.selectionReceiptProxyGeneration = basis.proxyGeneration;
            ctx.selectionReceiptNativeRevision = basis.selectionRevision;
            ctx.selectionReceiptOwnerVersion = basis.candidate.ownerVersion;
            ctx.selectionReceiptOwnerRevision = -1;
            CjguiTraceJointInstallation(ctx,"joint_receipt",transferId);
            ctx.selectionReceiptFocusNodeId = c.bNodeId;
            ctx.selectionReceiptFocusResourceId = c.bResourceId;
            ctx.selectionReceiptFocusNodeKind = c.bNodeKind;
            ctx.selectionReceiptFocusSemanticId = [node.semanticId copy] ?: @"";
            ctx.selectionReceiptFocusSemanticBindingKey = [node.semanticBindingKey copy] ?: @"";
            ctx.selectionReceiptFocusSemanticIncarnation = node.node.semanticIncarnation;
            ctx.selectionPaintStagedScene = 0;
            ctx.selectionPaintPublishingScene = 0;
    CjguiCaretInputSnapshot *installed=CjguiCaptureCaretInputSnapshot(ctx);
    CjguiOwnerSelectionHandoff *h=c.ownerHandoff;
    if(h.valid && h.sealed && !h.completed && h==ctx.ownerSelectionHandoff &&
        h.transferId==transferId && h.generation==ctx.sessionGeneration &&
        (!c.candidateSceneTransfer || c.ownerSelectionRevision==h.choiceRevision) &&
        installed && installed.candidate.nonce==transferId && installed.acceptedVersion==h.afterVersion &&
        installed.candidate.contextEpoch==h.contextEpoch && installed.candidate.windowInstanceToken==h.windowToken &&
        installed.proxyGeneration==basis.proxyGeneration && installed.selectionRevision==basis.selectionRevision &&
        [installed.body isEqualToData:basis.sourceUtf8] && !h.installedB) {
        installed.body=basis.sourceUtf8;
        h.installedB=installed;h.installedBRootIdentity=h.identity;h.installedBRequestedChoiceRevision=h.choiceRevision;
        h.installedBPublishedRevision=-1;
        h.installedBSourceNonce=c.aInstalledRangeBasis.candidate.nonce;
        h.installedBSourceAckSequence=c.aObservedAckSequence;h.installedBSourceAckVersion=c.aObservedAckVersion;
    }
    // Both explicit restore and candidate Present publish here. Retain the
    // exact installed B for this original selector before either path releases
    // its capsule; no later mirror/scene may reconstruct this ACK proof.
    CJGuiInternalQueuedInteraction *caretOwner=ctx.activeCaretNavigation;
    if(c.caretInputBranch && c.caretInputBranch.valid &&
        c.caretInputBranch==ctx.caretInputBranch && c.caretInputBranch==caretOwner.caretInputBranch &&
        c.caretInputSequence==caretOwner.inputSequence && caretOwner.caretEditApplied &&
        caretOwner.caretEditAfterVersion==basis.candidate.ownerVersion &&
        caretOwner.caretInputBranch.result.acceptedVersion==caretOwner.caretEditBeforeVersion) {
        installed=h.installedB ?: installed;
        if(installed && installed.candidate.nonce==transferId &&
            installed.proxyGeneration==basis.proxyGeneration &&
            installed.selectionRevision==basis.selectionRevision &&
            installed.acceptedVersion==caretOwner.caretEditAfterVersion &&
            [installed.body isEqualToData:basis.sourceUtf8]) {
            installed.body=basis.sourceUtf8;
            caretOwner.caretInstalledResult=installed;
        }
    }
    CjguiCommandTextContext *command=c.commandTextContext;
    if (command && ctx.commandTextContext==command && command.transferId==transferId) {
        command.retiredByInstallation=YES;
        command.valid=NO;command.admitted=NO;
        ctx.commandTextContext=nil;
    }
}

static void CjguiRecordOwnerHandoffInstalledCommit(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *c) {
    CjguiOwnerSelectionHandoff *h=c.ownerHandoff;
    uint32_t state=0;uint8_t cancelled=0;
    if(h.valid && h.sealed && !h.completed && h==ctx.ownerSelectionHandoff &&
        h.transferId==c.transferId && h.installedB.candidate.nonce==c.transferId &&
        h.installedBRequestedChoiceRevision==h.choiceRevision && h.installedBRootIdentity==h.identity &&
        CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&state,&cancelled) &&
        state==CJGUI_SELECTION_TRANSFER_COMMITTED && !cancelled &&
        CjguiCaretSnapshotMatchesActual(ctx,h.installedB)) h.installedBCommitted=YES;
}

static CjguiInternalRendererStatus CjguiDiscardSelectionTransferCapsuleOnMain(
    CJGuiInternalSession *ctx, CjguiSelectionTransferCapsule *capsule,
    uint64_t transferId, uint64_t generation);

static CjguiInternalRendererStatus CjguiInstallSelectionTransferB(
    uint64_t session, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt,
    uint8_t *outNativeCapsuleRetired) {
    if (outNativeCapsuleRetired) *outNativeCapsuleRetired = 0;
    if (!outReceipt) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outReceipt=(CjguiInternalSelectionTransferReceipt){0};
    __block uint64_t decisionBeforeNs=0, decisionAfterNs=0;
    __block BOOL traceDecision=NO;
    __block uint64_t decisionScene=0, decisionGeneration=0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
        uint64_t installGeneration = ctx.sessionGeneration;
        uint64_t installPhase = CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_BEGIN, 337, 0);
        @try {
        CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay, *prepared=nil;
        CJGuiInternalComposableSceneNode *node=nil;
        NSArray<NSValue *> *candidateSelectionRects=nil; NSRect candidateSelectionCaret=NSZeroRect;
        CjguiInternalSelectionTransferReceipt receipt={0};
        // Compatible explicit short installs also enter the common private
        // preparation. Normal window/candidate callers already did this under
        // their owner-round budget, so installation reuses that exact graph.
        if (c && c.bBody.length < 1024 && !c.bPreparation.ready) {
            uint8_t ready = 0;
            CjguiInternalRendererStatus admission = CjguiAdvanceSelectionTransferBPreparation(ctx, c,
                cjgui_internal_renderer_owner_clock_ns() + UINT64_C(4000000), &ready);
            if (admission != CJGUI_INTERNAL_RENDERER_OK) return admission;
            if (!ready) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
        CjguiInternalRendererStatus preparedStatus=CjguiPrepareSelectionTransferInstallation(ctx,c,
            &node,&prepared,&candidateSelectionRects,&candidateSelectionCaret,&receipt);
        if (preparedStatus!=CJGUI_INTERNAL_RENDERER_OK) return preparedStatus;
        BOOL longText=c.bBody.length>=1024;
        CjguiSelectionTransferBPreparation *bPreparation=c.bPreparation;
        CjguiInstalledRangeState *basis=c.bInputBasis;
        CjguiInternalRendererStatus status=CjguiSelectionTransferBeginFinalizingWithPrecheck(session,transferId,YES);
        if (status!=CJGUI_INTERNAL_RENDERER_OK) return status;

        CjguiPreparedTextNodeLayout *oldTargetLayout = node.preparedTextLayout;
        if (bPreparation) {
            node.preparedTextLayout = bPreparation.sourceLayout;
            node.textMeasuredSource = c.bBody;
            node.textMeasuredWidth = NSWidth(bPreparation.sourceLayout.textRect);
            node.textMeasuredFontSize = node.node.fontSize;
    node.textMeasuredLetterSpacing = node.node.letterSpacing;
    node.textMeasuredLineHeight = node.node.lineHeightPoints;
            node.textMeasuredFontWeight = node.node.fontWeight;
            node.textMeasuredFontFamily = node.node.fontFamily;
            node.textMeasuredNodeKind = node.node.nodeKind;
            node.textMeasuredExtent = bPreparation.measuredExtent;
            node.textMeasureValid = YES;
        }

        CjguiMovePreparedSelectionTransfer(ctx,c,prepared);
        CjguiSelectionTransferCell *cell=&gCjguiSelectionTransferCells[session-1];
        traceDecision = getenv("CJGUI_TEXT_PREPARE_TRACE") != NULL;
        CjguiLockSelectionTransferCell(cell);
        uint64_t word=atomic_load_explicit(&cell->decision,memory_order_acquire);
        BOOL commit=CjguiSelectionTransferCellMatchesLocked(cell,session,transferId) &&
            CjguiSelectionTransferStateOf(word)==CJGUI_SELECTION_TRANSFER_FINALIZING &&
            !CjguiSelectionTransferCancelled(word);
        if (!commit) {
            [o swapPrivateInputGraphWith:prepared];
            if (bPreparation) node.preparedTextLayout = oldTargetLayout;
            ctx.ownedTextSessionNodeId=c.aOwnedTextSessionNodeId; ctx.ownedTextSessionResourceId=c.aOwnedTextSessionResourceId;
            ctx.ownedTextSessionNodeKind=c.aOwnedTextSessionNodeKind; ctx.ownedTextSessionBindingEpoch=c.aOwnedTextSessionBindingEpoch;
            ctx.installedRangeBasis=c.aInstalledRangeBasis; ctx.installedRangeProvisional=c.aInstalledRangeProvisional;
            ctx.installedRangeRecoveryBlock=c.aInstalledRangeRecoveryBlock;
            ctx.installedRangeProxyGeneration=c.aProxyGeneration; o.installedRangeSelectionRevision=c.aSelectionRevision;
            ctx.installedRangeBytesUsed=c.aBytesUsed; ctx.installedRangeObservedAckVersion=c.aObservedAckVersion;
            o.sourceInputParked=c.aSourceInputParked; ctx.sourceHandoffInputBlocked=c.aSourceHandoffInputBlocked;
            cell->restoredProof=YES;
        }
        if (traceDecision) decisionBeforeNs=cjgui_internal_renderer_owner_clock_ns();
        atomic_store_explicit(&cell->decision,commit?CJGUI_SELECTION_TRANSFER_COMMITTED:CJGUI_SELECTION_TRANSFER_ABORTED,
            memory_order_release);
        if (traceDecision) decisionAfterNs=cjgui_internal_renderer_owner_clock_ns();
        CjguiUnlockSelectionTransferCell(cell);
        if (commit) {
            if (o.pointerCaptureContinuation) {
                (void)[o discardPointerCaptureContinuation:o.pointerCaptureGestureEpoch
                    scene:o.pointerCaptureContinuation.offer.candidateSceneVersion];
            }
            CjguiPublishSelectionTransferReceipt(ctx,c,node);
            CjguiRecordOwnerHandoffInstalledCommit(ctx,c);
        }
        decisionScene=c.bSceneVersion;
        decisionGeneration=basis.proxyGeneration;
        if (traceDecision) fprintf(stderr,"CJGUI_SELECTION_DECISION transfer=%llu decision_before_ns=%llu decision_after_ns=%llu state=%s scene=%llu proxy_generation=%llu\n",
            (unsigned long long)transferId,(unsigned long long)decisionBeforeNs,(unsigned long long)decisionAfterNs,
            commit?"committed":"aborted",(unsigned long long)decisionScene,(unsigned long long)decisionGeneration);
        // Everything below observes a terminal decision. Cleanup/paint can
        // never downgrade an accepted owner choice or replay its body edit.
        uint64_t retirePhase = CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_BEGIN, 354, 0);
        uint64_t detachPhase = CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_BEGIN, 356, 0);
        [prepared.inputScrollProxy removeFromSuperview];
        CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_END, 356, detachPhase);
        uint64_t delegatePhase = CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_BEGIN, 357, 0);
        prepared.inputProxy.delegate=nil;
        ((CJGuiInternalComposableInputProxy *)prepared.inputProxy).composableOverlay=nil;
        CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_END, 357, delegatePhase);
        if (!commit) {
            CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_END, 354, retirePhase);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        uint64_t sparePhase = CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_BEGIN, 358, 0);
        if (longText) {
            CjguiTextPreparationWorkerInput *workerInput = bPreparation.workerInput;
            CjguiSelectionTransferBSpare *spare = bPreparation.reusedSpare;
            BOOL spareEligible = NO;
            if (bPreparation.reusedSpare) {
                CjguiPreparedTextNodeLayout *retiredA =
                    CjguiSelectionBRetiredAInputLayout(c, prepared, workerInput);
                spareEligible = retiredA != nil;
                if (spareEligible) spare.painter = retiredA;
            } else {
                spareEligible = CjguiSelectionBSpareLayoutMatches(bPreparation.painter, workerInput);
                if (spareEligible && !spare) spare = [CjguiSelectionTransferBSpare new];
                if (!spare) spareEligible = NO;
                if (spareEligible) spare.painter = bPreparation.painter;
            }
            if (spareEligible) {
                spare.identity = workerInput;
                spare.measuredExtent = bPreparation.measuredExtent;
                spare.inUse = NO;
            }
            pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
            CjguiTextPreparationWorkerJob *job = bPreparation.admission.textLayoutJob;
            if (job) {
                job.consumerLive = NO;
                if (spareEligible && !bPreparation.reusedSpare) {
                    spare.chargedBytes = CjguiTextPreparationReleaseSlotKeepingChargeLocked(job);
                } else {
                    CjguiTextPreparationReleaseSlotLocked(job);
                }
                bPreparation.admission.textLayoutJob = nil;
            }
            pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
            if (spareEligible && (bPreparation.reusedSpare || spare.chargedBytes)) ctx.selectionBSpare = spare;
            else if (bPreparation.reusedSpare) {
                bPreparation.reusedSpare.inUse = NO;
                CjguiDiscardSelectionBSpare(ctx);
            }
            bPreparation.sourceLayout = nil;
            bPreparation.painter = nil;
            bPreparation.preparedOverlay = nil;
            c.bPreparation = nil;
        }
        CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_END, 358, sparePhase);
        CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_END, 354, retirePhase);
        *outReceipt=receipt;
        CjguiTraceSelectionTransferInstalled(ctx,c,basis,receipt.proxyGeneration,receipt.selectionRevision);
        uint64_t gpuPhase = CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_BEGIN, 355, 0);
        [o refreshGpuTextForActiveInput];
        CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_END, 355, gpuPhase);
        node.textSelectionRects = candidateSelectionRects ?: @[];
        node.textCaretRect = candidateSelectionCaret;
        node.textCaretIsDeclared = NO;
        node.textSelectionTransferId = transferId;
        o.installedSourceSelectionGeometryTransferId = transferId;
        CjguiPublishAcceptedCaretValue(ctx);
        [o resetCaretBlink]; [o setNeedsDisplay:YES];
        // B is genuinely COMMITTED and its actual receipt/geometry have been
        // published. Retire only this native reference, inside the original
        // main operation; the descriptor still pins the terminal for settle.
        // A failed cleanup never changes installation or the owner decision.
        if (outNativeCapsuleRetired && !c.candidateSceneTransfer &&
            CjguiDiscardSelectionTransferCapsuleOnMain(ctx, c, transferId,
                installGeneration) == CJGUI_INTERNAL_RENDERER_OK)
            *outNativeCapsuleRetired = 1;
        return CJGUI_INTERNAL_RENDERER_OK;
        } @finally {
            CjguiSelectionMainPhase(ctx, c, CJGUI_OWNER_TRACE_PHASE_END, 337, installPhase);
        }
    });
}
