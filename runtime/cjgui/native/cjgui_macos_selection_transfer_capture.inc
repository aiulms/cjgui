// Freeze and validate the exact old selection source.

static CjguiInternalRendererStatus CjguiSelectionTransferBeginFinalizingWithPrecheck(
    uint64_t session, uint64_t transferId, BOOL independentInstall) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
        if (capsule) {
            CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
            if (capsule.transferId != transferId || ctx.selectionTransferId != transferId ||
                !overlay || capsule.overlay != overlay || capsule.proxy != overlay.inputProxy)
                return CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                    "selection_finalizing_identity", ctx.selectionTransferId, transferId);
            CjguiTraceSelectionActivationOrdering(ctx,transferId);
            // A standalone restore can replace the binding without a scene
            // commit. Its final decision must also leave an earlier accepted
            // control activation to the original input pump.
            if (independentInstall && CjguiOriginalActivationPrecedesIndependentSelection(ctx,capsule))
                return CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_PRESENT_PENDING,
                    "selection_finalizing_original_activation", ctx.ownedTextSessionBindingEpoch, transferId);
            if (!ctx.window || (!CjguiInputProxyIsFirstResponder(overlay) &&
                !CjguiCommandContextMatchesCandidate(ctx,capsule)))
                return CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                    "selection_finalizing_responder", CjguiInputProxyIsFirstResponder(overlay), 1);
#ifdef CJGUI_INTERNAL_TESTING
            if (ctx.testHoldSelectionFinalizingOnce || ctx.testHoldSelectionFinalizing) {
                ctx.testHoldSelectionFinalizingOnce=NO;ctx.testSelectionFinalizingHoldCount++;
                return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
            }
#endif
            if (overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight ||
                ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent || ctx.pumpedInstalledRangeIntent)
                return CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_PRESENT_PENDING,
                    "selection_finalizing_input_inflight", ctx.installedRangeLocalTailSequence,
                    ctx.installedRangeObservedAckSequence);
            if (ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence)
                return CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_PRESENT_PENDING,
                    "selection_finalizing_input_tail", ctx.installedRangeLocalTailSequence,
                    ctx.installedRangeObservedAckSequence);
            for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
                if (CjguiQueuedInputWaitsForThisB(ctx,queued,capsule)) continue;
                if (queued.nodeId == capsule.aNodeId && queued.resourceId == capsule.aResourceId &&
                    (queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED ||
                     queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
                     queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
                     queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION ||
                     queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE))
                    return CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_PRESENT_PENDING,
                        "selection_finalizing_input_fifo", queued.kind, 0);
            }
        }
        // The cell transition is the total-order point against producer and
        // owner-writer admission. This runs on main so no already-enqueued
        // AppKit selection/range intent can slip between the FIFO proof and it.
        return CjguiSelectionTransferTransition(session, transferId,
            CJGUI_SELECTION_TRANSFER_PENDING, CJGUI_SELECTION_TRANSFER_FINALIZING, YES);
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_capture_a(
    uint64_t session, const CjguiInternalSelectionTransferCandidate *candidate) {
    if (!candidate || !candidate->transferId || !candidate->sourceNodeId || !candidate->targetNodeId ||
        !candidate->sourceInstalledNonce || !candidate->sourceRendererSessionGeneration ||
        !candidate->sourceWindowInstanceToken || !candidate->sourceBindingEpoch ||
        !candidate->sourceProxyGeneration ||
        candidate->sourceOwnerVersion < 0 || candidate->sourceAcceptedVersion < candidate->sourceOwnerVersion ||
        candidate->sourceEndByte < candidate->sourceStartByte ||
        candidate->sourceSelectionEnd16 < candidate->sourceSelectionStart16 ||
        (!candidate->sourceBodyUtf8 && candidate->sourceBodyUtf8Length) ||
        (!candidate->targetBodyUtf8 && candidate->targetBodyUtf8Length) ||
        candidate->sourceBodyUtf8Length > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY ||
        candidate->targetBodyUtf8Length > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSData *sourceBytes = candidate->sourceBodyUtf8Length
        ? [NSData dataWithBytes:candidate->sourceBodyUtf8 length:candidate->sourceBodyUtf8Length] : [NSData data];
    NSData *targetBytes = candidate->targetBodyUtf8Length
        ? [NSData dataWithBytes:candidate->targetBodyUtf8 length:candidate->targetBodyUtf8Length] : [NSData data];
    NSString *sourceText = [[NSString alloc] initWithData:sourceBytes encoding:NSUTF8StringEncoding];
    NSString *targetText = [[NSString alloc] initWithData:targetBytes encoding:NSUTF8StringEncoding];
    if (!sourceText || !targetText || candidate->targetFocus16 > targetText.length ||
        candidate->targetAnchor16 > targetText.length) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalSelectionTransferCandidate frozen = *candidate;
    frozen.sourceBodyUtf8 = NULL;
    frozen.targetBodyUtf8 = NULL;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        CJGuiInternalComposableInputProxy *proxy = overlay.inputProxy;
        uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
        uint8_t cancelled = 0;
        if (!overlay || !proxy || !ctx.window || ctx.selectionTransferCapsule ||
            ctx.selectionTransferId != 0 ||
            !CjguiSelectionTransferCellState(session, frozen.transferId, &state, &cancelled) ||
            state != CJGUI_SELECTION_TRANSFER_PREPARING || cancelled ||
            ctx.composableSceneVersion != frozen.sourceSceneVersion ||
            overlay.activeNodeId != frozen.sourceNodeId ||
            overlay.activeProjectionVersion != frozen.sourceProjectionVersion ||
            overlay.activeNodeResourceId != frozen.sourceResourceId ||
            overlay.activeNodeKind != frozen.sourceNodeKind ||
            !CjguiInputProxyIsFirstResponder(overlay) || proxy.hasMarkedText || overlay.compositionTerminalInFlight ||
            CjguiSelectionTransferFindNodeIndex(overlay, frozen.sourceNodeId,
                frozen.sourceProjectionVersion, frozen.sourceResourceId, frozen.sourceNodeKind) == NSNotFound ||
            proxy.selectedRange.location != frozen.sourceSelectionStart16 ||
            NSMaxRange(proxy.selectedRange) != frozen.sourceSelectionEnd16)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInstalledRangeState *installedSource = ctx.installedRangeBasis;
        uint64_t actualAcceptedVersion = ctx.installedRangeObservedAckVersion >= 0
            ? (uint64_t)ctx.installedRangeObservedAckVersion
            : (uint64_t)(installedSource ? installedSource.candidate.ownerVersion : -1);
        if (!installedSource || !installedSource.active || installedSource.chainClosed ||
            installedSource.candidate.nonce != frozen.sourceInstalledNonce ||
            installedSource.candidate.rendererSessionGeneration != frozen.sourceRendererSessionGeneration ||
            installedSource.candidate.windowInstanceToken != frozen.sourceWindowInstanceToken ||
            installedSource.candidate.bindingEpoch != frozen.sourceBindingEpoch ||
            installedSource.candidate.contextEpoch != frozen.sourceContextEpoch ||
            installedSource.candidate.mirrorRevision != frozen.sourceMirrorRevision ||
            installedSource.candidate.ownerVersion != frozen.sourceOwnerVersion ||
            installedSource.candidate.sourceStartByte != frozen.sourceStartByte ||
            installedSource.candidate.sourceEndByte != frozen.sourceEndByte ||
            installedSource.proxyGeneration != frozen.sourceProxyGeneration ||
            ctx.installedRangeObservedAckSequence != frozen.sourceAcceptedSequence ||
            actualAcceptedVersion != (uint64_t)frozen.sourceAcceptedVersion ||
            overlay.installedRangeSelectionRevision != frozen.sourceSelectionRevision ||
            installedSource.proxy != proxy ||
            ![installedSource.sourceUtf8 isEqualToData:sourceBytes] ||
            !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) || overlay.sourceInputParked ||
            ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
            ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent || ctx.pumpedInstalledRangeIntent ||
            ctx.composableSceneVersion != installedSource.candidate.installedSceneVersion ||
            frozen.sourceSceneVersion != installedSource.candidate.installedSceneVersion ||
            frozen.sourceProjectionVersion != overlay.activeProjectionVersion)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSData *actual = [proxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        if (!actual || ![actual isEqualToData:sourceBytes]) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiSelectionTransferCapsule *capsule = [CjguiSelectionTransferCapsule new];
        capsule.transferId = frozen.transferId;
        capsule.overlay = overlay;
        capsule.window = ctx.window;
        capsule.proxy = proxy;
        capsule.firstResponder = ctx.window.firstResponder;
        capsule.aBody = [proxy.attributedString copy];
        capsule.aSelection = proxy.selectedRange;
        capsule.aNodeId = overlay.activeNodeId;
        capsule.aProjectionVersion = overlay.activeProjectionVersion;
        capsule.aResourceId = overlay.activeNodeResourceId;
        capsule.aNodeKind = overlay.activeNodeKind;
        capsule.aSceneVersion = ctx.composableSceneVersion;
        capsule.aInstalledRangeBasis = ctx.installedRangeBasis;
        capsule.aInstalledRangeProvisional = ctx.installedRangeProvisional;
        capsule.aInstalledRangeRecoveryBlock = ctx.installedRangeRecoveryBlock;
        capsule.aProxyGeneration = ctx.installedRangeProxyGeneration;
        capsule.aSelectionRevision = overlay.installedRangeSelectionRevision;
        capsule.aBytesUsed = ctx.installedRangeBytesUsed;
        capsule.aOverlayFields = CjguiCapturePrivateFields(overlay,CjguiSourceProxyOverlayKeys());
        capsule.aProxyFields = CjguiCapturePrivateFields(proxy,
            @[@"frame", @"minSize", @"maxSize", @"textContainerInset", @"font", @"textColor", @"typingAttributes",
              @"editable", @"selectable", @"verticallyResizable", @"horizontallyResizable", @"alphaValue"]);
        capsule.aContainerFields = CjguiCapturePrivateFields(proxy.textContainer,
            @[@"containerSize", @"maximumNumberOfLines", @"lineBreakMode", @"lineFragmentPadding",
              @"widthTracksTextView", @"heightTracksTextView"]);
        capsule.aScrollFields = CjguiCapturePrivateFields(overlay.inputScrollProxy,@[@"frame", @"alphaValue"]);
        capsule.aOffsets = [overlay.multilineScrollOffsets mutableCopy];
        capsule.aLayoutCache = [overlay.multilineLayoutCache mutableCopy];
        capsule.aLayoutOrder = [overlay.multilineLayoutCacheOrder mutableCopy];
        capsule.aNextSequence = ctx.installedRangeNextSequence;
        capsule.aLocalTailSequence = ctx.installedRangeLocalTailSequence;
        capsule.aObservedAckSequence = ctx.installedRangeObservedAckSequence;
        capsule.aObservedAckVersion = ctx.installedRangeObservedAckVersion;
        capsule.aOwnedTextSessionBindingEpoch = ctx.ownedTextSessionBindingEpoch;
        capsule.aOwnedTextSessionNodeId = ctx.ownedTextSessionNodeId;
        capsule.aOwnedTextSessionResourceId = ctx.ownedTextSessionResourceId;
        capsule.aOwnedTextSessionNodeKind = ctx.ownedTextSessionNodeKind;
        capsule.aSourceInputParked = overlay.sourceInputParked;
        capsule.aSourceHandoffInputBlocked = ctx.sourceHandoffInputBlocked;
        capsule.bNodeId = frozen.targetNodeId;
        capsule.bProjectionVersion = frozen.targetProjectionVersion;
        capsule.bResourceId = frozen.targetResourceId;
        capsule.bNodeKind = frozen.targetNodeKind;
        capsule.bSceneVersion = frozen.targetSceneVersion;
        capsule.bBody = [targetText copy];
        NSArray *frozenTargets = overlay.nodes;
        for (CJGuiInternalComposableSceneNode *frozenNode in frozenTargets) {
            if (frozenNode.node.nodeId == frozen.targetNodeId &&
                frozenNode.node.projectionVersion == frozen.targetProjectionVersion &&
                frozenNode.node.resourceId == frozen.targetResourceId && frozenNode.node.nodeKind == frozen.targetNodeKind) {
                capsule.bLayoutNode = frozenNode.node;
                break;
            }
        }
        capsule.bRuns = [ctx.composableTextStyleRunsRaw[@(frozen.targetNodeId)] copy] ?: @"";
        capsule.bLayoutScale = MAX(1.0, [ctx.view currentBackingScale]);
        capsule.bLayoutViewport = ctx.view.bounds.size;
        capsule.bAnchor16=frozen.targetAnchor16;capsule.bFocus16=frozen.targetFocus16;
        capsule.bSelection = NSMakeRange(MIN(frozen.targetAnchor16, frozen.targetFocus16),
            (NSUInteger)llabs((int64_t)frozen.targetFocus16 - (int64_t)frozen.targetAnchor16));
        capsule.retainedInputs = [NSMutableArray array];
        ctx.selectionTransferCapsule = capsule;
        ctx.selectionTransferId = frozen.transferId;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}


static CjguiInternalRendererStatus CjguiCandidateFailure(CJGuiInternalSession *ctx,
    CjguiInternalRendererStatus status, const char *branch, uint64_t actual, uint64_t expected);

// Snapshot the ACTUAL current proxy. No Cangjie mirror bytes are substituted for
// AppKit A. The caller supplies only the owner version/context and accepted B.
// The bounded copied A body and scalar identity are returned in caller storage.
static CjguiInternalRendererStatus CjguiCaptureSelectionTransferCurrent(
    uint64_t session, CjguiInternalSelectionTransferCandidate *candidate,
    uint8_t *aBytes, uint32_t capacity, BOOL candidateScene,
    const CjguiInternalSelectionTransferReceipt *sourceReceipt,
    uint64_t targetContextEpoch, uint64_t targetMirrorRevision, int64_t ownerRevision, uint64_t gestureEpoch) {
    if (!candidate || !candidate->transferId || !aBytes || capacity < 65536u ||
        !candidate->sourceWindowInstanceToken || candidate->sourceOwnerVersion < 0 ||
        !candidate->targetBodyUtf8 || candidate->targetBodyUtf8Length > 65536u)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSData *targetBytes=[NSData dataWithBytes:candidate->targetBodyUtf8 length:candidate->targetBodyUtf8Length];
    NSString *targetText=[[NSString alloc] initWithData:targetBytes encoding:NSUTF8StringEncoding];
    if (!targetText || candidate->targetAnchor16>targetText.length || candidate->targetFocus16>targetText.length)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
        CJGuiInternalComposableInputProxy *proxy=overlay.inputProxy;
        uint32_t state=0; uint8_t cancelled=0;
        // Scene identity and immutable COW payload identity are separate.
        // Resolve only within the exact accepted scene below, while retaining
        // resource/kind/body checks. Explicit projection requests stay strict.
        NSInteger targetIndex = NSNotFound;
        NSUInteger targetIdentityCount = 0;
        NSArray<CJGuiInternalComposableSceneNode *> *targets = candidateScene ? ctx.stagedComposableNodes : overlay.nodes;
        for (CJGuiInternalComposableSceneNode *node in targets) {
            if (node.node.nodeId != candidate->targetNodeId) continue;
            targetIdentityCount += 1;
            if (node.node.projectionVersion != 0 &&
                node.node.resourceId == candidate->targetResourceId &&
                node.node.nodeKind == candidate->targetNodeKind &&
                (!candidate->targetProjectionVersion ||
                 node.node.projectionVersion == candidate->targetProjectionVersion) &&
                [node.value isEqualToString:targetText]) {
                targetIndex = (NSInteger)node.index;
            }
        }
        if (targetIdentityCount != 1) targetIndex = NSNotFound;
        BOOL prefixSource=candidateScene && CjguiOwnerHandoffAuthorizesCandidateSource(ctx,
            candidate->sourceOwnerVersion,ownerRevision);
        CjguiSourceCompositionCommit *sourceCommit=ctx.ownerSelectionHandoff.sourceCompositionCommit;
        BOOL sourceRevisionMatches=sourceReceipt && (overlay.installedRangeSelectionRevision==sourceReceipt->selectionRevision ||
            (prefixSource && sourceCommit.receiptNativeRevision==sourceReceipt->selectionRevision &&
             CjguiSourceCompositionPostIsCurrent(ctx,sourceCommit)));
        CjguiCommandTextContext *command=ctx.commandTextContext;
        BOOL commandSource=CjguiCommandContextOwnsResidentSource(ctx,YES) && !command.transferId;
        uint64_t sourceNode=commandSource ? command.source.candidate.nodeId : overlay.activeNodeId;
        int64_t sourceResource=commandSource ? command.source.candidate.resourceId : overlay.activeNodeResourceId;
        uint32_t sourceKind=commandSource ? command.source.nodeKind : overlay.activeNodeKind;
        uint64_t sourceProjection=commandSource ? command.sourceProjectionVersion : overlay.activeProjectionVersion;
        BOOL captureRejected = !overlay || !proxy || !ctx.window || ctx.selectionTransferCapsule || ctx.selectionTransferId ||
            !CjguiSelectionTransferCellState(session,candidate->transferId,&state,&cancelled) ||
            state!=CJGUI_SELECTION_TRANSFER_PREPARING || cancelled ||
            (candidateScene ? ctx.stagedComposableSceneVersion : ctx.composableSceneVersion)!=candidate->targetSceneVersion ||
            (candidateScene && (!sourceReceipt || !ctx.installedRangeBasis || !ctx.installedRangeBasis.hasReceipt ||
                ctx.selectionReceiptTransferId != sourceReceipt->transferId ||
                ctx.selectionReceiptSceneVersion != sourceReceipt->sceneVersion ||
                ctx.selectionReceiptBindingEpoch != sourceReceipt->bindingEpoch ||
                ctx.installedRangeBasis.candidate.nonce != sourceReceipt->transferId ||
                ctx.installedRangeProxyGeneration != sourceReceipt->proxyGeneration ||
                !sourceRevisionMatches ||
                sourceNode != sourceReceipt->nodeId || sourceResource != sourceReceipt->resourceId ||
                sourceKind != sourceReceipt->nodeKind ||
                (!prefixSource && (proxy.selectedRange.location != sourceReceipt->selectionStart16 ||
                    NSMaxRange(proxy.selectedRange) != sourceReceipt->selectionEnd16 ||
                    ctx.selectionReceiptOwnerRevision != ownerRevision ||
                    ctx.selectionReceiptOwnerVersion != candidate->sourceOwnerVersion)) ||
                (!CjguiInputProxyIsFirstResponder(overlay) && !commandSource) ||
                (gestureEpoch && (!overlay.pointerCaptureActive || overlay.pointerCaptureGestureEpoch != gestureEpoch)))) ||
            proxy.hasMarkedText ||
            overlay.compositionTerminalInFlight || ctx.installedRangeReservation ||
            ctx.claimedInstalledRangeIntent || ctx.pumpedInstalledRangeIntent ||
            ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ||
            targetIndex == NSNotFound;
        if (captureRejected) {
            const char *first=!overlay ? "overlay" : !proxy ? "proxy" : !ctx.window ? "window" :
                ctx.selectionTransferCapsule ? "capsule" : ctx.selectionTransferId ? "active_transfer" :
                !CjguiSelectionTransferCellState(session,candidate->transferId,NULL,NULL) ? "transfer_cell" :
                state!=CJGUI_SELECTION_TRANSFER_PREPARING ? "cell_state" : cancelled ? "cancelled" :
                (candidateScene ? ctx.stagedComposableSceneVersion : ctx.composableSceneVersion)!=candidate->targetSceneVersion ? "target_scene" :
                candidateScene && !sourceReceipt ? "source_receipt" :
                candidateScene && (!ctx.installedRangeBasis || !ctx.installedRangeBasis.hasReceipt) ? "installed_receipt" :
                candidateScene && ctx.selectionReceiptTransferId!=sourceReceipt->transferId ? "receipt_transfer" :
                candidateScene && ctx.selectionReceiptSceneVersion!=sourceReceipt->sceneVersion ? "receipt_scene" :
                candidateScene && ctx.selectionReceiptBindingEpoch!=sourceReceipt->bindingEpoch ? "receipt_binding" :
                candidateScene && ctx.installedRangeBasis.candidate.nonce!=sourceReceipt->transferId ? "source_nonce" :
                candidateScene && ctx.installedRangeProxyGeneration!=sourceReceipt->proxyGeneration ? "source_proxy" :
                candidateScene && !sourceRevisionMatches ? "source_native_revision" :
                candidateScene && sourceNode!=sourceReceipt->nodeId ? "chosen_source_node" :
                candidateScene && sourceResource!=sourceReceipt->resourceId ? "chosen_source_resource" :
                candidateScene && sourceKind!=sourceReceipt->nodeKind ? "chosen_source_kind" :
                candidateScene && !prefixSource && proxy.selectedRange.location!=sourceReceipt->selectionStart16 ? "source_range_start" :
                candidateScene && !prefixSource && NSMaxRange(proxy.selectedRange)!=sourceReceipt->selectionEnd16 ? "source_range_end" :
                candidateScene && !prefixSource && ctx.selectionReceiptOwnerRevision!=ownerRevision ? "source_owner_revision" :
                candidateScene && !prefixSource && ctx.selectionReceiptOwnerVersion!=candidate->sourceOwnerVersion ? "source_owner_version" :
                candidateScene && !CjguiInputProxyIsFirstResponder(overlay) && !commandSource ? "first_responder" :
                candidateScene && gestureEpoch && (!overlay.pointerCaptureActive || overlay.pointerCaptureGestureEpoch!=gestureEpoch) ? "gesture" :
                proxy.hasMarkedText ? "marked_text" : overlay.compositionTerminalInFlight ? "composition_terminal" :
                ctx.installedRangeReservation ? "reservation" : ctx.claimedInstalledRangeIntent ? "claimed_range" :
                ctx.pumpedInstalledRangeIntent ? "pumped_range" :
                ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ? "range_ACK" : "target_identity";
            CjguiRecordCommandFirstFailure(ctx,ctx.commandTraceAttemptTarget,"CANDIDATE",first,commandSource,prefixSource);
            // Diagnostic facts follow the actual candidate branch. A future B
            // is checked in staged nodes, while its receipt still proves A.
            // Keep this mask separate from the admission predicate above.
            uint64_t sourceMismatch = 0;
            if (candidateScene) {
                if (!sourceReceipt) sourceMismatch |= UINT64_C(1) << 0;
                if (!ctx.installedRangeBasis || !ctx.installedRangeBasis.hasReceipt)
                    sourceMismatch |= UINT64_C(1) << 1;
                if (sourceReceipt) {
                    if (ctx.selectionReceiptTransferId != sourceReceipt->transferId) sourceMismatch |= UINT64_C(1) << 2;
                    if (ctx.selectionReceiptSceneVersion != sourceReceipt->sceneVersion) sourceMismatch |= UINT64_C(1) << 3;
                    if (ctx.selectionReceiptBindingEpoch != sourceReceipt->bindingEpoch) sourceMismatch |= UINT64_C(1) << 4;
                    if (!ctx.installedRangeBasis || ctx.installedRangeBasis.candidate.nonce != sourceReceipt->transferId) sourceMismatch |= UINT64_C(1) << 5;
                    if (ctx.installedRangeProxyGeneration != sourceReceipt->proxyGeneration) sourceMismatch |= UINT64_C(1) << 6;
                    if (!sourceRevisionMatches) sourceMismatch |= UINT64_C(1) << 7;
                    if (overlay.activeNodeId != sourceReceipt->nodeId) sourceMismatch |= UINT64_C(1) << 8;
                    if (overlay.activeNodeResourceId != sourceReceipt->resourceId) sourceMismatch |= UINT64_C(1) << 9;
                    if (overlay.activeNodeKind != sourceReceipt->nodeKind) sourceMismatch |= UINT64_C(1) << 10;
                    if (!proxy || proxy.selectedRange.location != sourceReceipt->selectionStart16) sourceMismatch |= UINT64_C(1) << 11;
                    if (!proxy || NSMaxRange(proxy.selectedRange) != sourceReceipt->selectionEnd16) sourceMismatch |= UINT64_C(1) << 12;
                }
                if (!CjguiInputProxyIsFirstResponder(overlay)) sourceMismatch |= UINT64_C(1) << 13;
                if (ctx.selectionReceiptOwnerRevision != ownerRevision) sourceMismatch |= UINT64_C(1) << 14;
                if (ctx.selectionReceiptOwnerVersion != candidate->sourceOwnerVersion) sourceMismatch |= UINT64_C(1) << 15;
                if (gestureEpoch && (!overlay.pointerCaptureActive || overlay.pointerCaptureGestureEpoch != gestureEpoch))
                    sourceMismatch |= UINT64_C(1) << 16;
            }
            if (sourceMismatch) CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                "candidate_capture_actual_source", sourceMismatch, 0);
            const char *trace = getenv("CJGUI_TRACE_IME_PUMP");
            if (trace && strcmp(trace, "1") == 0) {
                uint32_t traceState = 0;
                uint8_t traceCancelled = 0;
                BOOL traceCellMatches = CjguiSelectionTransferCellState(session,candidate->transferId,
                    &traceState,&traceCancelled);
                NSInteger exactIndex = targetIndex;
                NSInteger nodeIdIndex = NSNotFound;
                uint64_t actualProjection = 0;
                int64_t actualResource = 0;
                uint32_t actualKind = 0;
                if (overlay) {
                    for (CJGuiInternalComposableSceneNode *node in targets) {
                        if (node.node.nodeId == candidate->targetNodeId) {
                            nodeIdIndex = (NSInteger)node.index;
                            actualProjection = node.node.projectionVersion;
                            actualResource = node.node.resourceId;
                            actualKind = node.node.nodeKind;
                            break;
                        }
                    }
                }
                uint32_t rejectMask = 0;
                if (!overlay) rejectMask |= 1u << 0;
                if (!proxy) rejectMask |= 1u << 1;
                if (!ctx.window) rejectMask |= 1u << 2;
                if (ctx.selectionTransferCapsule) rejectMask |= 1u << 3;
                if (ctx.selectionTransferId) rejectMask |= 1u << 4;
                if (!traceCellMatches) rejectMask |= 1u << 5;
                if (traceState != CJGUI_SELECTION_TRANSFER_PREPARING) rejectMask |= 1u << 6;
                if (traceCancelled) rejectMask |= 1u << 7;
                if ((candidateScene ? ctx.stagedComposableSceneVersion : ctx.composableSceneVersion) !=
                    candidate->targetSceneVersion) rejectMask |= 1u << 8;
                if (proxy.hasMarkedText) rejectMask |= 1u << 9;
                if (overlay.compositionTerminalInFlight) rejectMask |= 1u << 10;
                if (ctx.installedRangeReservation) rejectMask |= 1u << 11;
                if (ctx.claimedInstalledRangeIntent) rejectMask |= 1u << 12;
                if (ctx.pumpedInstalledRangeIntent) rejectMask |= 1u << 13;
                if (ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence)
                    rejectMask |= 1u << 14;
                if (exactIndex == NSNotFound) rejectMask |= 1u << 15;
                fprintf(stderr, "CJGUI_SELECTION_TRANSFER_CAPTURE_GUARD session=%llu transfer=%llu reject_mask=0x%08x source_mismatch=0x%llx candidate_scene=%d scene=%llu target_scene=%llu target_projection=%llu exact_index=%ld node_id_index=%ld actual_projection=%llu actual_resource=%lld actual_kind=%u active_node=%llu active_projection=%llu active_resource=%lld active_kind=%u cell_match=%d cell_state=%u cancelled=%u marked=%d capsule=%d transfer_active=%d reservation=%d claimed=%d pumped=%d tail=%llu ack=%llu\n",
                    (unsigned long long)session, (unsigned long long)candidate->transferId,
                    rejectMask, (unsigned long long)sourceMismatch, candidateScene,
                    (unsigned long long)ctx.composableSceneVersion,
                    (unsigned long long)candidate->targetSceneVersion,
                    (unsigned long long)candidate->targetProjectionVersion,
                    (long)exactIndex, (long)nodeIdIndex, (unsigned long long)actualProjection,
                    (long long)actualResource, actualKind,
                    (unsigned long long)overlay.activeNodeId,
                    (unsigned long long)overlay.activeProjectionVersion,
                    (long long)overlay.activeNodeResourceId, overlay.activeNodeKind,
                    traceCellMatches, traceState, traceCancelled, proxy.hasMarkedText,
                    ctx.selectionTransferCapsule != nil, ctx.selectionTransferId != 0,
                    ctx.installedRangeReservation != nil, ctx.claimedInstalledRangeIntent != nil,
                    ctx.pumpedInstalledRangeIntent != nil,
                    (unsigned long long)ctx.installedRangeLocalTailSequence,
                    (unsigned long long)ctx.installedRangeObservedAckSequence);
            }
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        NSData *sourceBytes=[proxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        if (!sourceBytes || sourceBytes.length>65536u || proxy.selectedRange.location==NSNotFound ||
            NSMaxRange(proxy.selectedRange)>proxy.string.length ||
            ctx.installedRangeBytesUsed+ctx.installedRangeBytesReserved+targetBytes.length>
                CJGUI_INSTALLED_RANGE_BYTE_CAPACITY) return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        CjguiInternalSelectionTransferCandidate frozen=*candidate;
        if (candidateScene && [ctx.composableNodes containsObject:targets[targetIndex]]) {
            CJGuiInternalComposableSceneNode *copy = CjguiCloneComposableSceneNode(ctx, targets[targetIndex],
                (uint32_t)targetIndex, ctx.stagedComposableSceneVersion);
            if (!copy) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            ctx.stagedComposableNodes[targetIndex] = copy;
            targets = ctx.stagedComposableNodes;
        }
        frozen.targetProjectionVersion = targets[targetIndex].node.projectionVersion;
        CjguiInstalledRangeState *old=ctx.installedRangeBasis;
        if (candidateScene) {
            frozen.sourceContextEpoch = old.candidate.contextEpoch;
            frozen.sourceMirrorRevision = old.candidate.mirrorRevision;
        }
        BOOL sourceBasis=CjguiInstalledRangeBasisMatchesActual(ctx,overlay) &&
            old.sourceUtf8 && [old.sourceUtf8 isEqualToData:sourceBytes];
        frozen.sourceInstalledNonce=sourceBasis?old.candidate.nonce:frozen.transferId;
        frozen.sourceRendererSessionGeneration=ctx.sessionGeneration;
        frozen.sourceBindingEpoch=ctx.ownedTextSessionBindingEpoch;
        frozen.sourceAcceptedSequence=ctx.installedRangeObservedAckSequence;
        frozen.sourceAcceptedVersion=frozen.sourceOwnerVersion;
        // For a presentation A, these are proxy byte extent evidence ONLY.
        frozen.sourceStartByte=sourceBasis?old.candidate.sourceStartByte:0;
        frozen.sourceEndByte=sourceBasis?old.candidate.sourceEndByte:sourceBytes.length;
        frozen.sourceProxyGeneration=ctx.installedRangeProxyGeneration;
        frozen.sourceSelectionRevision=overlay.installedRangeSelectionRevision;
        frozen.sourceNodeId=sourceNode; frozen.sourceResourceId=sourceResource;
        frozen.sourceProjectionVersion=sourceProjection;
        frozen.sourceNodeKind=sourceKind; frozen.sourceSceneVersion=ctx.composableSceneVersion;
        frozen.sourceSelectionStart16=(uint32_t)proxy.selectedRange.location;
        frozen.sourceSelectionEnd16=(uint32_t)NSMaxRange(proxy.selectedRange);
        frozen.sourceBodyUtf8Length=(uint32_t)sourceBytes.length;
        frozen.sourceBodyUtf8=NULL; frozen.targetBodyUtf8=NULL;
        CjguiSelectionTransferCapsule *capsule = [CjguiSelectionTransferCapsule new];
        capsule.transferId = frozen.transferId;
        if (prefixSource) capsule.ownerHandoff=ctx.ownerSelectionHandoff;
        capsule.overlay = overlay;
        capsule.window = ctx.window;
        capsule.proxy = proxy;
        capsule.firstResponder = ctx.window.firstResponder;
        capsule.aBody = [proxy.attributedString copy];
        capsule.aSelection = proxy.selectedRange;
        capsule.aNodeId = sourceNode;
        capsule.aProjectionVersion = sourceProjection;
        capsule.aResourceId = sourceResource;
        capsule.aNodeKind = sourceKind;
        if (commandSource) { capsule.commandTextContext=command;command.transferId=frozen.transferId; }
        capsule.aSceneVersion = ctx.composableSceneVersion;
        capsule.aInstalledRangeBasis = ctx.installedRangeBasis;
        capsule.aInstalledRangeProvisional = ctx.installedRangeProvisional;
        capsule.aInstalledRangeRecoveryBlock = ctx.installedRangeRecoveryBlock;
        capsule.aProxyGeneration = ctx.installedRangeProxyGeneration;
        capsule.aSelectionRevision = overlay.installedRangeSelectionRevision;
        capsule.aBytesUsed = ctx.installedRangeBytesUsed;
        capsule.aOverlayFields = CjguiCapturePrivateFields(overlay,CjguiSourceProxyOverlayKeys());
        capsule.aProxyFields = CjguiCapturePrivateFields(proxy,
            @[@"frame", @"minSize", @"maxSize", @"textContainerInset", @"font", @"textColor", @"typingAttributes",
              @"editable", @"selectable", @"verticallyResizable", @"horizontallyResizable", @"alphaValue"]);
        capsule.aContainerFields = CjguiCapturePrivateFields(proxy.textContainer,
            @[@"containerSize", @"maximumNumberOfLines", @"lineBreakMode", @"lineFragmentPadding",
              @"widthTracksTextView", @"heightTracksTextView"]);
        capsule.aScrollFields = CjguiCapturePrivateFields(overlay.inputScrollProxy,@[@"frame", @"alphaValue"]);
        capsule.aOffsets = [overlay.multilineScrollOffsets mutableCopy];
        capsule.aLayoutCache = [overlay.multilineLayoutCache mutableCopy];
        capsule.aLayoutOrder = [overlay.multilineLayoutCacheOrder mutableCopy];
        capsule.aNextSequence = ctx.installedRangeNextSequence;
        capsule.aLocalTailSequence = ctx.installedRangeLocalTailSequence;
        capsule.aObservedAckSequence = ctx.installedRangeObservedAckSequence;
        capsule.aObservedAckVersion = ctx.installedRangeObservedAckVersion;
        capsule.aOwnedTextSessionBindingEpoch = ctx.ownedTextSessionBindingEpoch;
        capsule.aOwnedTextSessionNodeId = ctx.ownedTextSessionNodeId;
        capsule.aOwnedTextSessionResourceId = ctx.ownedTextSessionResourceId;
        capsule.aOwnedTextSessionNodeKind = ctx.ownedTextSessionNodeKind;
        capsule.aSourceInputParked = overlay.sourceInputParked;
        capsule.aSourceHandoffInputBlocked = ctx.sourceHandoffInputBlocked;
        capsule.bNodeId = frozen.targetNodeId;
        capsule.bProjectionVersion = frozen.targetProjectionVersion;
        capsule.bResourceId = frozen.targetResourceId;
        capsule.bNodeKind = frozen.targetNodeKind;
        capsule.bSceneVersion = frozen.targetSceneVersion;
        capsule.bBody = [targetText copy];
        NSArray *frozenTargets = targets;
        for (CJGuiInternalComposableSceneNode *frozenNode in frozenTargets) {
            if (frozenNode.node.nodeId == frozen.targetNodeId &&
                frozenNode.node.projectionVersion == frozen.targetProjectionVersion &&
                frozenNode.node.resourceId == frozen.targetResourceId && frozenNode.node.nodeKind == frozen.targetNodeKind) {
                capsule.bLayoutNode = frozenNode.node;
                break;
            }
        }
        capsule.bRuns = [ctx.composableTextStyleRunsRaw[@(frozen.targetNodeId)] copy] ?: @"";
        capsule.bLayoutScale = MAX(1.0, [ctx.view currentBackingScale]);
        capsule.bLayoutViewport = ctx.view.bounds.size;
        capsule.bAnchor16=frozen.targetAnchor16;capsule.bFocus16=frozen.targetFocus16;
        capsule.bSelection = NSMakeRange(MIN(frozen.targetAnchor16, frozen.targetFocus16),
            (NSUInteger)llabs((int64_t)frozen.targetFocus16 - (int64_t)frozen.targetAnchor16));
        capsule.retainedInputs = [NSMutableArray array];

        // Reserve the complete B input basis before entering Finalizing. It is
        // private proxy provenance: flag 2 forces the directed owner-choice route.
        CjguiInstalledRangeState *basis=[CjguiInstalledRangeState new];
        if (!basis) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        CjguiInternalInstalledRangeCandidate b={0};
        b.nonce=frozen.transferId; b.rendererSessionGeneration=ctx.sessionGeneration;
        b.windowInstanceToken=frozen.sourceWindowInstanceToken;
        b.bindingEpoch=ctx.ownedTextSessionBindingEpoch+1;
        if (!b.bindingEpoch) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        b.contextEpoch=frozen.sourceContextEpoch; b.mirrorRevision=frozen.sourceMirrorRevision;
        b.ownerVersion=frozen.sourceOwnerVersion; b.installedSceneVersion=frozen.targetSceneVersion;
        b.nodeId=frozen.targetNodeId; b.resourceId=frozen.targetResourceId;
        b.sourceStartByte=0; b.sourceEndByte=targetBytes.length;
        basis.candidate=b; basis.sourceUtf8=targetBytes;
        basis.selectionTransferId=frozen.transferId; basis.proxyNodeKind=frozen.targetNodeKind;
        capsule.bInputBasis=basis; capsule.bBindingEpoch=b.bindingEpoch;
        if (candidateScene) {
            capsule.candidateSceneTransfer = YES; capsule.ownerSelectionRevision = ownerRevision;
            capsule.sourceGestureEpoch = gestureEpoch;
            capsule.residenceDeadlineMicros=CjguiResidenceDeadlineForGesture(ctx.composableSceneOverlay,gestureEpoch);
            b.contextEpoch = targetContextEpoch; b.mirrorRevision = targetMirrorRevision;
            basis.candidate = b;
        }
        ctx.selectionTransferCapsule=capsule; ctx.selectionTransferId=frozen.transferId;
        if (sourceBytes.length) memcpy(aBytes,sourceBytes.bytes,sourceBytes.length);
        *candidate=frozen;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_capture_current(
    uint64_t session, CjguiInternalSelectionTransferCandidate *candidate, uint8_t *aBytes, uint32_t capacity) {
    return CjguiCaptureSelectionTransferCurrent(session, candidate, aBytes, capacity, NO, NULL, 0, 0, -1, 0);
}
CjguiInternalRendererStatus cjgui_internal_renderer_capture_candidate_selection(uint64_t session,
    CjguiInternalSelectionTransferCandidate *candidate, const CjguiInternalSelectionTransferReceipt *sourceReceipt,
    uint8_t *aBytes, uint32_t capacity, uint64_t targetContextEpoch, uint64_t targetMirrorRevision,
    int64_t ownerRevision, uint64_t gestureEpoch) {
    if (!sourceReceipt || !sourceReceipt->transferId || !targetContextEpoch || !targetMirrorRevision || ownerRevision < 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiCaptureSelectionTransferCurrent(session, candidate, aBytes, capacity, YES, sourceReceipt,
        targetContextEpoch, targetMirrorRevision, ownerRevision, gestureEpoch);
}

static BOOL CjguiCaretProjectionSourceIsCurrent(CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *c) {
    if(!c.caretProjectionSource)return YES;
    CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
    CjguiCaretInputBranch *branch=c.caretInputBranch;
    CjguiCaretInputSnapshot *a=c.caretProjectionSource;
    return c.candidateSceneTransfer && !c.ownerHandoff && active && !active.caretEditApplied &&
        branch.valid && branch==ctx.caretInputBranch && branch==active.caretInputBranch && branch.result==a &&
        active.inputSessionGeneration==ctx.sessionGeneration && c.caretInputSequence==active.inputSequence &&
        active.inputPreviousSequence==branch.settledSequence && active.inputPreviousSequence!=UINT64_MAX &&
        active.inputSequence==active.inputPreviousSequence+1 && CjguiCaretSnapshotMatchesActual(ctx,a) &&
        c.aInstalledRangeBasis.candidate.nonce==a.candidate.nonce &&
        c.bInputBasis.candidate.ownerVersion==a.acceptedVersion &&
        c.bInputBasis.candidate.contextEpoch==a.candidate.contextEpoch &&
        c.bInputBasis.candidate.windowInstanceToken==a.candidate.windowInstanceToken;
}

static BOOL CjguiCandidateSelectionActualSourceReadbackMatches(CJGuiInternalSession *ctx, CjguiSelectionTransferCapsule *c) {
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    return c && c.candidateSceneTransfer && CjguiCaretProjectionSourceIsCurrent(ctx,c) &&
        !ctx.destroyed && c.overlay==o && c.window==ctx.window &&
        c.proxy==o.inputProxy && (CjguiInputProxyIsFirstResponder(o) || CjguiCommandContextMatchesCandidate(ctx,c)) &&
        !o.inputProxy.hasMarkedText &&
        !o.compositionTerminalInFlight && [c.proxy.textStorage isEqualToAttributedString:c.aBody] &&
        NSEqualRanges(c.proxy.selectedRange,c.aSelection) && ctx.installedRangeBasis==c.aInstalledRangeBasis &&
        ctx.installedRangeProxyGeneration==c.aProxyGeneration && o.installedRangeSelectionRevision==c.aSelectionRevision &&
        ctx.ownedTextSessionBindingEpoch==c.aOwnedTextSessionBindingEpoch &&
        ((ctx.selectionReceiptOwnerVersion==c.bInputBasis.candidate.ownerVersion &&
          ctx.selectionReceiptOwnerRevision==c.ownerSelectionRevision) ||
         (c.ownerHandoff==ctx.ownerSelectionHandoff &&
          c.ownerHandoff.transferId==c.transferId &&
          CjguiOwnerHandoffAuthorizesCandidateSourceWithCustody(ctx,c.bInputBasis.candidate.ownerVersion,c.ownerSelectionRevision,c))) &&
        (!c.sourceGestureEpoch || (o.pointerCaptureActive && o.pointerCaptureGestureEpoch==c.sourceGestureEpoch));
}

static BOOL CjguiCandidateSelectionSourceReadbackMatches(CJGuiInternalSession *ctx, CjguiSelectionTransferCapsule *c) {
    uint32_t state=CJGUI_SELECTION_TRANSFER_EMPTY; uint8_t cancelled=0;
    return CjguiCandidateSelectionActualSourceReadbackMatches(ctx,c) &&
        CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&state,&cancelled) &&
        state==CJGUI_SELECTION_TRANSFER_PENDING && !cancelled;
}

// GPU preparation can call platform objects after Finalizing was acquired.
// A real reentrant input keeps its original A payload and cancels the proposal.
// Test that decision again before submission; an uncommitted buffer is safely
// discarded and the existing abort path consumes that input on A once.
static BOOL CjguiCandidateSelectionMaySubmitFrame(CJGuiInternalSession *ctx) {
    CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
    if (!c.candidateSceneTransfer || ctx.selectionPaintPublishingScene!=c.bSceneVersion) return YES;
    uint32_t state=CJGUI_SELECTION_TRANSFER_EMPTY; uint8_t cancelled=0;
    return CjguiCandidateSelectionActualSourceReadbackMatches(ctx,c) &&
        CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&state,&cancelled) &&
        state==CJGUI_SELECTION_TRANSFER_FINALIZING && !cancelled && c.retainedInputs.count==0;
}

static BOOL CjguiSelectionTransferSourceSceneMatches(CJGuiInternalSession *ctx, CjguiSelectionTransferCapsule *c) {
    return c.candidateSceneTransfer
        ? ctx.composableSceneVersion == c.aSceneVersion && ctx.stagedComposableSceneVersion == c.bSceneVersion
        : ctx.composableSceneVersion == c.bSceneVersion;
}
static CJGuiInternalComposableSceneNode *CjguiSelectionTransferTargetNode(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *c) {
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = c.candidateSceneTransfer ? ctx.stagedComposableNodes : c.overlay.nodes;
    if (!c || !CjguiSelectionTransferSourceSceneMatches(ctx, c)) return nil;
    CJGuiInternalComposableSceneNode *found = nil;
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (node.node.nodeId != c.bNodeId) continue;
        if (found || node.node.projectionVersion != c.bProjectionVersion || node.node.resourceId != c.bResourceId ||
            node.node.nodeKind != c.bNodeKind || ![node.value isEqualToString:c.bBody]) return nil;
        found = node;
    }
    return found;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_verify_b(
    uint64_t session, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt) {
    if (outReceipt) *outReceipt = (CjguiInternalSelectionTransferReceipt){0};
    if (!outReceipt || !transferId) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        CJGuiInternalComposableInputProxy *proxy = overlay.inputProxy;
        uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
        if (!capsule || capsule.transferId != transferId || ctx.selectionTransferId != transferId ||
            !proxy || capsule.overlay != overlay || capsule.window != ctx.window ||
            !CjguiSelectionTransferCellState(session, transferId, &state, NULL) ||
            (state != CJGUI_SELECTION_TRANSFER_FINALIZING && state != CJGUI_SELECTION_TRANSFER_PENDING) ||
            ctx.composableSceneVersion != capsule.bSceneVersion ||
            overlay.activeNodeId != capsule.bNodeId || overlay.activeProjectionVersion != capsule.bProjectionVersion ||
            overlay.activeNodeResourceId != capsule.bResourceId || overlay.activeNodeKind != capsule.bNodeKind ||
            CjguiSelectionTransferFindNodeIndex(overlay, capsule.bNodeId, capsule.bProjectionVersion,
                capsule.bResourceId, capsule.bNodeKind) == NSNotFound ||
            !CjguiInputProxyIsFirstResponder(overlay) || proxy.hasMarkedText || overlay.compositionTerminalInFlight)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSData *actual = [proxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        NSData *expected = [capsule.bBody dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        NSRange selected = proxy.selectedRange;
        if (!actual || !expected || ![actual isEqualToData:expected] ||
            selected.location != capsule.bSelection.location || NSMaxRange(selected) != NSMaxRange(capsule.bSelection))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        outReceipt->transferId = transferId;
        outReceipt->sceneVersion = ctx.composableSceneVersion;
        outReceipt->bindingEpoch = ctx.ownedTextSessionBindingEpoch;
        outReceipt->nodeId = overlay.activeNodeId;
        outReceipt->projectionVersion = overlay.activeProjectionVersion;
        outReceipt->resourceId = overlay.activeNodeResourceId;
        outReceipt->nodeKind = overlay.activeNodeKind;
        outReceipt->selectionStart16 = (uint32_t)selected.location;
        outReceipt->selectionEnd16 = (uint32_t)NSMaxRange(selected);
        outReceipt->selectionRevision = overlay.installedRangeSelectionRevision;
        outReceipt->proxyGeneration = CjguiInstalledRangeBasisMatchesActual(ctx, overlay)
            ? ctx.installedRangeProxyGeneration : 0;
        outReceipt->firstResponder = CjguiInputProxyIsFirstResponder(overlay) ? 1u : 0u;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
