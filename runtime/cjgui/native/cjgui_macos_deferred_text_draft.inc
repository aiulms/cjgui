static BOOL CjguiInputProxyIsFirstResponder(CJGuiInternalComposableSceneOverlay *overlay) {
    NSWindow *window = overlay.window;
    return window && overlay.inputHost && window.firstResponder == overlay.inputHost &&
        overlay.inputHost.composableOverlay == overlay && overlay.inputProxy != nil;
}

// Narrow opt-in observation for the responder-chain Select All investigation.
// This reports routing scalars only; it never includes text or changes the
// action's admission, scope, queue, or selection behavior.
static BOOL CjguiSelectAllTraceEnabled(void) {
    const char *enabled = getenv("CJGUI_TRACE_IME_PUMP");
    return enabled && strcmp(enabled, "1") == 0;
}
static void CjguiTraceSelectAllDecision(const char *stage,
    CJGuiInternalComposableSceneOverlay *overlay, const char *reason,
    CJGuiInternalComposableSceneNode *scopeNode, BOOL hasEnqueueResult,
    BOOL enqueueResult, NSUInteger queueBefore) {
    if (!CjguiSelectAllTraceEnabled()) return;
    CJGuiInternalSession *session = overlay.session;
    NSWindow *window = overlay.window;
    NSResponder *first = window.firstResponder;
    NSString *firstClass = first ? NSStringFromClass([first class]) : @"none";
    BOOL activeValid = NO;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.index == overlay.activeNodeIndex && node.node.nodeId == overlay.activeNodeId &&
            node.node.resourceId == overlay.activeNodeResourceId &&
            node.node.nodeKind == overlay.activeNodeKind &&
            node.node.projectionVersion == overlay.activeProjectionVersion) {
            activeValid = YES;
            break;
        }
    }
    fprintf(stderr,
        "CJGUI_SELECT_ALL_TRACE stage=%s reason=%s session=%llu scene=%llu responder=%s "
        "host_first=%d proxy_first=%d active_valid=%d active_kind=%u active_id=%llu active_index=%ld "
        "active_resource=%lld active_projection=%llu scope_kind=%u scope_id=%llu scope_index=%ld "
        "enqueue_known=%d enqueue=%d queue_before=%lu queue_after=%lu\n",
        stage ?: "unknown", reason ?: "unknown",
        (unsigned long long)(session ? session.rendererSessionToken : 0),
        (unsigned long long)(session ? session.composableSceneVersion : 0),
        firstClass.UTF8String ?: "none",
        window && first == (NSResponder *)overlay.inputHost,
        CjguiInputProxyIsFirstResponder(overlay), activeValid, overlay.activeNodeKind,
        (unsigned long long)overlay.activeNodeId, (long)overlay.activeNodeIndex,
        (long long)overlay.activeNodeResourceId, (unsigned long long)overlay.activeProjectionVersion,
        scopeNode ? scopeNode.node.nodeKind : 0,
        (unsigned long long)(scopeNode ? scopeNode.node.nodeId : 0),
        (long)(scopeNode ? scopeNode.index : NSNotFound), hasEnqueueResult,
        enqueueResult, (unsigned long)queueBefore,
        (unsigned long)(session.pendingInteractions.count));
}

// Only the genuine proxy/selector callback may replace its FIFO placeholder.
// Independent reentrant Window events suspend these private credentials.
static void CjguiWithInputProduction(CJGuiInternalSession *ctx,void (^callback)(void)) {
    id previous=ctx.callbackProductionInvocation;
    ctx.callbackProductionInvocation=ctx.materializationInvocation;
    @try { callback(); } @finally {ctx.callbackProductionInvocation=previous;}
}
static NSUInteger CjguiMoveInputProductionToHead(CJGuiInternalSession *ctx,id invocation,
    CjguiOriginalCommandKey *producer) {
    NSArray<CJGuiInternalQueuedInteraction *> *produced =
        [ctx.pendingInteractions promoteProducedForInvocation:invocation];
    CjguiEnrolOriginalKeysAfterProducts(ctx,produced,producer);
    return produced.count;
}

static BOOL CjguiAcceptedTextWriteIsReadOnly(CJGuiInternalSession *ctx);

static void CjguiDetachDeferredTextDraft(CJGuiInternalSession *ctx) {
    if ([ctx.inputTransactions detachOpeningDraft]) {
        CjguiOwnerPumpTicketNoteWork(ctx);
    }
}

static BOOL CjguiDeferredDraftSourceMatches(CJGuiInternalSession *ctx, CjguiDeferredTextDraft *draft,
    CjguiCaretInputSnapshot *source) {
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    return source && draft.host && overlay.inputHost == draft.host && overlay.window == ctx.window &&
        [ctx.window isKeyWindow] && CjguiInstalledRangeBasisMatchesActual(ctx, overlay) &&
        basis.candidate.nonce == source.candidate.nonce && basis.candidate.bindingEpoch == source.candidate.bindingEpoch &&
        basis.candidate.ownerVersion == source.candidate.ownerVersion &&
        basis.candidate.contextEpoch == source.candidate.contextEpoch &&
        basis.candidate.windowInstanceToken == source.candidate.windowInstanceToken &&
        ctx.sessionGeneration == source.candidate.rendererSessionGeneration &&
        overlay.activeNodeKind == source.nodeKind && overlay.inputProxy == source.proxy &&
        ctx.installedRangeProxyGeneration == source.proxyGeneration &&
        overlay.installedRangeSelectionRevision == source.selectionRevision &&
        ctx.installedRangeObservedAckSequence == source.acceptedSequence &&
        ctx.installedRangeObservedAckVersion == source.acceptedVersion &&
        NSEqualRanges(overlay.inputProxy.selectedRange, source.selection);
}

// From native commit up to owner completion, the same draft still owns the
// input host. Only its specific handoff can supply a different receiver.
static CjguiCaretInputSnapshot *CjguiDeferredDraftInstalledSuccessor(CJGuiInternalSession *ctx,
    CjguiDeferredTextDraft *draft, CjguiOwnerSelectionHandoff *h) {
    CjguiCaretInputSnapshot *a = draft.origin;
    CjguiCaretInputSnapshot *b = h.installedB;
    if (!draft || draft.detached || !draft.handoffIdentity || h.identity != draft.handoffIdentity ||
        !h.valid || !h.sealed || h.completed || !h.branch.valid || h.branch != ctx.caretInputBranch ||
        h.initialA != a || !h.installedBCommitted || h.installedBRootIdentity != h.identity ||
        h.installedBSourceNonce != a.candidate.nonce || h.installedBSourceAckSequence != a.acceptedSequence ||
        h.installedBSourceAckVersion != a.acceptedVersion || h.beforeVersion != a.acceptedVersion ||
        h.afterVersion != b.acceptedVersion || h.installedBRequestedChoiceRevision != draft.ownerSelectionRevision ||
        h.choiceRevision != draft.ownerSelectionRevision || h.anchorByte != draft.anchorByte ||
        h.focusByte != draft.focusByte || !CjguiDeferredDraftSourceMatches(ctx, draft, b)) return nil;
    return b;
}

static CjguiDeferredTextDraft *CjguiCurrentDeferredTextDraft(CJGuiInternalComposableSceneOverlay *overlay) {
    CJGuiInternalSession *ctx = overlay.session;
    CjguiDeferredTextDraft *draft = ctx.deferredTextDraft;
    if (!draft || draft.detached) return nil;
    if (CjguiDeferredDraftSourceMatches(ctx, draft, draft.successor ?: draft.origin) ||
        CjguiDeferredDraftInstalledSuccessor(ctx, draft, ctx.ownerSelectionHandoff)) return draft;
    CjguiDetachDeferredTextDraft(ctx);
    return nil;
}

CjguiInternalRendererStatus cjgui_internal_renderer_associate_opening_text_draft(
    uint64_t session, uint64_t draftId, uint64_t handoffId, int64_t anchor, int64_t focus) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiDeferredTextDraft *draft = ctx.deferredTextDraft;
        CjguiOwnerSelectionHandoff *h = ctx.ownerSelectionHandoff;
        CjguiCaretInputSnapshot *a = h.initialA;
        if (!draftId || draft.identity != draftId || draft.detached || draft.handoffIdentity ||
            !handoffId || h.identity != handoffId || !h.valid || h.sealed || h.completed ||
            h.purpose != CJGUI_OWNER_HANDOFF_BODY_MUTATION || h.rangeNonce || h.caretInputSequence ||
            !h.branch.valid || h.branch != ctx.caretInputBranch ||
            h.sourceReceiptOwnerRevision != draft.ownerSelectionRevision || h.sourceReceiptOwnerVersion != a.acceptedVersion ||
            !CjguiDeferredDraftSourceMatches(ctx, draft, a) ||
            !CjguiOriginalCommandSnapshotsEqual(a, draft.origin) ||
            a.acceptedSequence != draft.origin.acceptedSequence ||
            !CjguiCaretSnapshotMatchesActual(ctx, a)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        [draft bindAuthorizedHandoff:handoffId origin:a anchor:anchor focus:focus];
        if (getenv("CJGUI_KEY_ENTRY_TRACE")) {
            fprintf(stderr, "CJGUI_OPENING_DRAFT_HANDOFF phase=associated draft=%llu id=%llu transfer=%llu mono_ns=%llu\n",
                (unsigned long long)draftId, (unsigned long long)handoffId, (unsigned long long)a.candidate.nonce,
                (unsigned long long)CjguiOwnerTraceNanoseconds());
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_deferred_text_draft(
    uint64_t session, uint64_t bindingEpoch, uint32_t operation, uint64_t draftId,
    uint64_t successorTransfer, uint64_t *metadata, uint8_t *text, uint32_t capacity) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        CjguiDeferredTextDraft *draft = ctx.deferredTextDraft;
        if (operation == 0) {
            if (!overlay || !metadata || draft || !CjguiInputProxyIsFirstResponder(overlay) ||
                !CjguiAcceptedTextWriteIsReadOnly(ctx) || ctx.ownedTextSessionBindingEpoch != bindingEpoch ||
                !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) || !ctx.inputTransactions.canOpenDraft)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            CjguiCaretInputSnapshot *origin = CjguiCaptureCaretInputSnapshot(ctx);
            if (!CjguiCaretSnapshotMatchesActual(ctx, origin) || !ctx.installedRangeBasis.selectionTransferId ||
                origin.candidate.nonce != ctx.selectionReceiptTransferId || ctx.selectionReceiptOwnerRevision < 0)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            draft = [ctx.inputTransactions openAuthorizedDraftForHost:overlay.inputHost
                origin:origin ownerSelectionRevision:ctx.selectionReceiptOwnerRevision];
            metadata[0] = draft.identity;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (!draft || (draftId && draft.identity != draftId)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (operation == 4 && draft.detached) {
            [ctx.inputTransactions releaseOpeningDraft:draft];
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (operation == 3) CjguiDetachDeferredTextDraft(ctx);
        CjguiDeferredTextDraft *current = CjguiCurrentDeferredTextDraft(overlay);
        if (operation == 1 || operation == 3) {
            return CjguiCopyDeferredDraftState(draft, metadata, text, capacity);
        }
        if (operation != 2 || !current || bindingEpoch != ctx.ownedTextSessionBindingEpoch)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (draft.editor.hasMarkedText || !overlay.window.isKeyWindow || !overlay.inputProxy.editable ||
            CjguiAcceptedTextWriteIsReadOnly(ctx) || !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) ||
            ctx.selectionTransferId || ctx.installedRangeReservation || ctx.installedRangeProvisional)
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        if (draft.handoffIdentity && !draft.successor) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        CjguiCaretInputSnapshot *target = successorTransfer ? draft.successor : draft.origin;
        if ((!successorTransfer && draft.successor) ||
            (successorTransfer && target.candidate.nonce != successorTransfer) ||
            !CjguiCaretSnapshotMatchesActual(ctx, target))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSString *inserted = [draft.editor.string copy];
        if (inserted.length) {
            // The real proxy produces its normal installed-range intent before
            // the next AppKit key can run. Retirement of that intent retains
            // the ordinary framework recovery payload under its owner.
            uint64_t tail = ctx.installedRangeLocalTailSequence;
            [overlay.inputProxy insertText:inserted replacementRange:NSMakeRange(NSNotFound, 0)];
            if (ctx.installedRangeLocalTailSequence == tail) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
        [ctx.inputTransactions releaseOpeningDraft:draft];
        if (getenv("CJGUI_KEY_ENTRY_TRACE"))
            fprintf(stderr, "CJGUI_DEFERRED_TEXT_SUBMITTED id=%llu length16=%lu sequence=%llu successor=%llu\n",
                (unsigned long long)draft.identity, (unsigned long)inserted.length,
                (unsigned long long)ctx.installedRangeLocalTailSequence, (unsigned long long)successorTransfer);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
