static void CjguiClearMainPumpedPointerStream(CJGuiInternalSession *session) {
    if (!session) return;
    CjguiResetMainPumpedPointerStream(session.rendererSessionToken);
}

static void CjguiPublishMainPumpedPointerStream(CJGuiInternalSession *session,
    CJGuiInternalQueuedInteraction *interaction) {
    if (!session || !interaction) return;
    CjguiStoreMainPumpedPointerStream(session.rendererSessionToken, session.sessionGeneration, interaction);
}

static void CjguiClearMainPumpedInputProvenance(CJGuiInternalSession *session) {
    if (!session) return;
    CjguiResetMainPumpedInputProvenance(session.rendererSessionToken);
}

static void CjguiPublishMainPumpedInputProvenance(CJGuiInternalSession *session,
    CJGuiInternalQueuedInteraction *interaction) {
    if (!session || !interaction) return;
    CjguiStoreMainPumpedInputProvenance(session.rendererSessionToken, session.sessionGeneration, interaction,
        interaction.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND && interaction.caretInputBranch.valid);
}

static void CjguiClearMainPumpedPointerCoordinateLifetime(CJGuiInternalSession *session) {
    if (!session) return;
    CjguiResetMainPumpedPointerCoordinateLifetime(session.rendererSessionToken, session.sessionGeneration);
}

static void CjguiPublishMainPumpedPointerCoordinateLifetime(CJGuiInternalSession *session,
    CJGuiInternalQueuedInteraction *interaction) {
    if (!session || !interaction) return;
    CjguiStoreMainPumpedPointerCoordinateLifetime(session.rendererSessionToken, session.sessionGeneration, interaction);
}

CjguiInternalRendererStatus cjgui_internal_renderer_consumed_activation_prefix(
    uint64_t session, CjguiInternalActivationPrefix *outPrefix) {
    if (!outPrefix) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outPrefix = (CjguiInternalActivationPrefix){0};
    if (!session || session > kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (CjguiIsMainThread()) {
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        *outPrefix = ctx.pumpedActivationPrefix;
        ctx.pumpedActivationPrefix = (CjguiInternalActivationPrefix){0};
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CjguiTakeOwnerConsumedActivationPrefix(session, outPrefix);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiBumpCoordinateLifetimeForIdentity(uint64_t sessionToken,
    uint64_t sessionGeneration) {
    uint64_t next = 0;
    if (!CjguiAdvanceCoordinateLifetimeEpoch(sessionToken, sessionGeneration, &next)) return;
    CJGuiInternalSession *live = gCjguiSessions[sessionToken - 1];
    if (live && live.sessionGeneration == sessionGeneration) live.coordinateLifetimeGeneration = next;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiInvalidateCoordinateLifetimeForIdentity(uint64_t sessionToken,
    uint64_t sessionGeneration) {
    if (!CjguiInvalidateCoordinateLifetimeEpoch(sessionToken, sessionGeneration)) return;
    CjguiMacRetirePresentedSceneHistory(sessionToken, sessionGeneration);
    CJGuiInternalSession *live = gCjguiSessions[sessionToken - 1];
    if (live && live.sessionGeneration == sessionGeneration) live.coordinateLifetimeGeneration = 0;
}

static void CjguiBumpCoordinateLifetimeForSession(CJGuiInternalSession *session) {
    if(!session || session.destroyed) return;
    CjguiBumpCoordinateLifetimeForIdentity(session.rendererSessionToken,session.sessionGeneration);
}

uint8_t cjgui_internal_renderer_source_install_pending_scalar(uint64_t session) {
    if (!session || session > kCjguiSessionCapacity) return 0;
    return atomic_load_explicit(&gCjguiSourceInstallRequest[session-1], memory_order_acquire) != 0;
}
#ifdef CJGUI_INTERNAL_TESTING
static _Atomic(uint64_t) gCjguiSourceInstallGateTestCalls[kCjguiSessionCapacity];
#endif
CjguiInternalRendererStatus cjgui_internal_renderer_set_source_install_gate(
    uint64_t session, uint64_t bindingEpoch, uint64_t requestId, uint8_t pending) {
    if (session == 0 || session > kCjguiSessionCapacity || requestId == 0)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
#ifdef CJGUI_INTERNAL_TESTING
    atomic_fetch_add_explicit(&gCjguiSourceInstallGateTestCalls[index],1,memory_order_relaxed);
#endif
    if (pending) {
        atomic_store_explicit(&gCjguiSourceInstallEpoch[index], bindingEpoch, memory_order_relaxed);
        atomic_store_explicit(&gCjguiSourceInstallRequest[index], requestId, memory_order_release);
    } else {
        uint64_t expected = requestId;
        if (atomic_load_explicit(&gCjguiSourceInstallEpoch[index], memory_order_acquire) == bindingEpoch)
            (void)atomic_compare_exchange_strong_explicit(&gCjguiSourceInstallRequest[index],
                &expected, 0, memory_order_acq_rel, memory_order_acquire);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}
static BOOL CjguiSourceInstallPending(CJGuiInternalSession *session) {
    uint64_t token = session.rendererSessionToken;
    if (!session || session.destroyed || token == 0 || token > kCjguiSessionCapacity ||
        !session.ownedTextSessionEnabled ||
        session.ownedTextSessionNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return NO;
    NSUInteger index = (NSUInteger)(token - 1);
    return atomic_load_explicit(&gCjguiSourceInstallRequest[index], memory_order_acquire) != 0 &&
        atomic_load_explicit(&gCjguiSourceInstallEpoch[index], memory_order_acquire) == session.ownedTextSessionBindingEpoch;
}
static BOOL CjguiInstalledRangeActivationMatches(CJGuiInternalSession *ctx,
    CjguiInstalledRangeState *state, uint64_t proxyGeneration, uint64_t selectionRevision);
static BOOL CjguiInstalledRangeBasisMatchesActual(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay);
static CjguiCaretInputSnapshot *CjguiCaptureCaretInputSnapshot(CJGuiInternalSession *ctx);
static BOOL CjguiCommandContextOwnsResidentSource(CJGuiInternalSession *ctx,BOOL admitted);
static BOOL CjguiOriginalKeyWaitsForB(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued,CjguiSelectionTransferCapsule *capsule);
static BOOL CjguiMaterializeOriginalCommandKeyAtHead(CJGuiInternalSession *ctx);
static void CjguiRecordPointerTerminalCustody(CJGuiInternalSession *ctx,CJGuiInternalQueuedInteraction *event);
static void CjguiSetPointerMoveDisposition(CjguiPointerTerminalCustody *terminal,
    CJGuiInternalQueuedInteraction *move,uint8_t disposition);
static void CjguiCancelPointerTerminalCustody(CJGuiInternalSession *ctx,const char *reason);
static int CjguiRetainOriginalPointerKey(CJGuiInternalSession *ctx,NSEvent *event,CjguiOriginalCommandKey *first);
static BOOL CjguiPointerOriginalKeyWaitsForB(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,CjguiSelectionTransferCapsule *c);

static void CjguiEnrolOriginalKeysAfterProducts(CJGuiInternalSession *ctx,
    NSArray<CJGuiInternalQueuedInteraction *> *produced,CjguiOriginalCommandKey *producer);
static void CjguiRetireSourceCompositionCommit(CJGuiInternalSession *ctx,
    CjguiSourceCompositionCommit *commit,const char *reason);
static BOOL CjguiSourceCompositionPostIsCurrent(CJGuiInternalSession *ctx,CjguiSourceCompositionCommit *commit);
static BOOL CjguiSourceCompositionTransferMatches(CJGuiInternalSession *ctx,CjguiOwnerSelectionHandoff *h,
    CjguiSelectionTransferCapsule *c);
static BOOL CjguiSourceCompositionKeyOwnsActualSource(CJGuiInternalSession *ctx,
    CjguiOriginalCommandKey *input,CjguiCaretInputSnapshot *source);
static BOOL CjguiDispatchRetainedOriginalKeyUp(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input);
static void CjguiTerminateModalExitInput(CJGuiInternalSession *ctx,const char *reason);
static int CjguiRetainOriginalModalKey(CJGuiInternalSession *ctx,NSEvent *event);
static BOOL CjguiDispatchRetainedOriginalModalEvent(CJGuiInternalSession *ctx,NSEvent *event);

static BOOL CjguiCommandContextMatchesCandidate(CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *capsule);
static void CjguiRetireCommandTextContext(CJGuiInternalSession *ctx,const char *reason);
static CjguiCaretInputSnapshot *CjguiPendingOwnerCaretSource(CJGuiInternalSession *ctx);
static BOOL CjguiButtonKeySourceIsCurrent(CJGuiInternalSession *ctx,CjguiButtonKeyInterpretation *scope);
static BOOL CjguiCompletedOriginalCommandKeySourceIsCurrent(CJGuiInternalSession *ctx,CjguiButtonKeyInterpretation *scope);
static BOOL CjguiCompletedOriginalPointerSourceIsCurrent(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    NSEvent *event,CjguiOwnerSelectionHandoff *handoff,CjguiCaretInputSnapshot *source);
static BOOL CjguiFrozenCaretSourceMatchesActual(CJGuiInternalSession *ctx,
    CjguiCaretInputSnapshot *snapshot);
static BOOL CjguiCaretSnapshotMatchesActual(CJGuiInternalSession *ctx,
    CjguiCaretInputSnapshot *snapshot);
static BOOL CjguiCaretSnapshotAuthorityMatchesActual(CJGuiInternalSession *ctx,
    CjguiCaretInputSnapshot *snapshot);
static void CjguiTraceOwnerHandoffProducerIdentity(CJGuiInternalSession *ctx,
    CjguiOwnerSelectionHandoff *h,CjguiCaretInputSnapshot *actual);
static BOOL CjguiQueuedCaretSuccessorOfInflight(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued);
static void CjguiRetireOwnerHandoff(CJGuiInternalSession *ctx, CjguiOwnerSelectionHandoff *h,
    const char *reason);
static void CjguiRejectCaretInputBranch(CJGuiInternalSession *ctx,
    CjguiCaretInputBranch *branch, const char *reason);
static BOOL CjguiRetainAfterCaretText(CJGuiInternalComposableInputProxy *proxy,
    id payload, NSRange replacementRange, uint32_t kind);
static void CjguiAdvanceCaretInputFromOwnerRangeAck(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *state, CjguiInternalInstalledRangeIntent value);
static BOOL CjguiInstalledRangeScopeMatchesCurrent(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, CjguiInstalledRangeState *state);
static void CjguiSettleInstalledRangeLocalEditForAck(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *state, CjguiInternalInstalledRangeIntent intent);
static void CjguiMarkInstalledRangeSourceParked(CJGuiInternalSession *ctx, BOOL parked);
static void CjguiRetireInstalledRangeReservation(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *reservation);

static BOOL CjguiInstalledRangeQueuedLegacyRangeMatches(CJGuiInternalQueuedInteraction *queued,
    CjguiInternalInstalledRangeCandidate candidate) {
    return queued && queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED &&
        queued.nodeId == candidate.nodeId && queued.resourceId == candidate.resourceId &&
        queued.projectionVersion == candidate.installedSceneVersion &&
        !queued.installedRangeIntent && !queued.installedRangeOwnedInvalid;
}

// The successor relationship alone is not permission to publish a different
// B. Both Present and Finalizing use this exact candidate/prefix proof.
static BOOL CjguiQueuedInputWaitsForThisB(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued, CjguiSelectionTransferCapsule *c) {
    if (!ctx || !queued || !c || !c.bInputBasis || c.transferId!=ctx.selectionTransferId)
        return NO;
    if (queued.originalCommandKey) return CjguiOriginalKeyWaitsForB(ctx,queued,c);
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    CjguiCaretInputBranch *branch=queued.caretInputBranch ?: queued.afterCaretTextInput.branch;
    CjguiInternalInstalledRangeCandidate b=c.bInputBasis.candidate;
    if (h && (CjguiOwnerHandoffContainsReceipt(h,queued.ownerHandoff) ||
        CjguiOwnerHandoffContainsReceipt(h,queued.afterCaretTextInput.ownerHandoff))) {
        BOOL successor=CjguiQueuedCaretSuccessorOfInflight(ctx,queued) ||
            (queued.afterCaretTextInput && queued.afterCaretTextInput.branch==h.branch &&
             queued.afterCaretTextInput.previousSequence>=h.branch.settledSequence &&
             queued.afterCaretTextInput.origin);
        BOOL matches=successor && h.valid && h.sealed && !h.completed && h.document.length>0 &&
            h.documentEpoch>=0 && h.generation==ctx.sessionGeneration && h.branch.valid &&
            branch==h.branch && ctx.caretInputBranch==h.branch && c.ownerHandoff==h &&
            h.transferId==c.transferId && h.bindingEpoch==ctx.ownedTextSessionBindingEpoch &&
            h.initialA.candidate.bindingEpoch==h.bindingEpoch &&
            h.initialA.candidate.contextEpoch==h.contextEpoch &&
            h.initialA.candidate.windowInstanceToken==h.windowToken &&
            // A continued FIFO keeps its immutable original origin. This
            // root's predecessor is the actual A frozen at its own begin.
            h.initialA.acceptedVersion==h.presentationBeforeVersion && CjguiOwnerHandoffHasPresentationSource(h) &&
            b.ownerVersion==h.afterVersion && b.contextEpoch==h.contextEpoch &&
            b.windowInstanceToken==h.windowToken &&
            (!c.candidateSceneTransfer || c.ownerSelectionRevision==h.choiceRevision) &&
            (!h.rangeNonce || (ctx.installedRangeBasis.candidate.nonce==h.rangeNonce &&
                ctx.installedRangeObservedAckSequence>=h.cutoffRange &&
                ctx.installedRangeObservedAckVersion==h.afterVersion));
        if (!matches && !h.inputWaitRefusalRecorded && getenv("CJGUI_TRACE_IME_PUMP")) {
            h.inputWaitRefusalRecorded=YES;
            const char *first=!successor ? "successor" : !h.valid ? "handoff_valid" :
                !h.sealed ? "handoff_sealed" : h.completed ? "handoff_completed" :
                !h.document.length ? "document" : h.documentEpoch<0 ? "document_epoch" :
                h.generation!=ctx.sessionGeneration ? "generation" : !h.branch.valid ? "branch_valid" :
                branch!=h.branch ? "queued_branch" : ctx.caretInputBranch!=h.branch ? "current_branch" :
                c.ownerHandoff!=h ? "candidate_handoff" : h.transferId!=c.transferId ? "transfer" :
                h.bindingEpoch!=ctx.ownedTextSessionBindingEpoch ? "binding" :
                h.initialA.candidate.bindingEpoch!=h.bindingEpoch ? "initial_A_binding" :
                h.initialA.candidate.contextEpoch!=h.contextEpoch ? "initial_A_context" :
                h.initialA.candidate.windowInstanceToken!=h.windowToken ? "initial_A_window" :
                h.initialA.acceptedVersion!=h.presentationBeforeVersion ? "initial_A_before_version" :
                b.ownerVersion!=h.afterVersion ? "B_version" : b.contextEpoch!=h.contextEpoch ? "B_context" :
                b.windowInstanceToken!=h.windowToken ? "B_window" :
                c.candidateSceneTransfer && c.ownerSelectionRevision!=h.choiceRevision ? "B_choice_revision" :
                "range_cutoff_ACK";
            fprintf(stderr,"CJGUI_OWNER_INPUT_WAIT_FIRST id=%llu branch=%s origin_owner=%lld initial_A_owner=%lld before=%lld after=%lld transfer=%llu target_owner=%lld settled=%llu previous=%llu sequence=%llu text=%d wrote_owner=false\n",
                (unsigned long long)h.identity,first,(long long)h.branch.origin.acceptedVersion,
                (long long)h.initialA.acceptedVersion,(long long)h.beforeVersion,(long long)h.afterVersion,
                (unsigned long long)c.transferId,(long long)b.ownerVersion,
                (unsigned long long)h.branch.settledSequence,
                (unsigned long long)(queued.afterCaretTextInput ? queued.afterCaretTextInput.previousSequence : queued.inputPreviousSequence),
                (unsigned long long)queued.inputSequence,queued.afterCaretTextInput!=nil);
        }
        return matches;
    }
    CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
    BOOL successor=CjguiQueuedCaretSuccessorOfInflight(ctx,queued) ||
        (queued.afterCaretTextInput && branch==active.caretInputBranch &&
         queued.afterCaretTextInput.previousSequence>=active.inputSequence &&
         queued.afterCaretTextInput.origin);
    BOOL samePrefix=successor && active && branch.valid &&
        ctx.caretInputBranch==branch && c.caretInputBranch==branch &&
        c.caretInputSequence==active.inputSequence &&
        active.inputPreviousSequence==branch.settledSequence &&
        active.inputPreviousSequence!=UINT64_MAX &&
        active.inputPreviousSequence+1==active.inputSequence &&
        active.inputSessionGeneration==ctx.sessionGeneration &&
        b.contextEpoch==branch.result.candidate.contextEpoch &&
        b.windowInstanceToken==branch.result.candidate.windowInstanceToken &&
        branch.result.candidate.bindingEpoch==ctx.ownedTextSessionBindingEpoch;
    if (!samePrefix) return NO;
    if (active.caretEditApplied)
        return active.caretEditBeforeVersion==branch.result.acceptedVersion &&
            active.caretEditAfterVersion==b.ownerVersion;
    // A pure selection predecessor must install its bound B before its actual
    // FIFO successor can run. An uncommitted Delete/history is not this class.
    BOOL pureSelection=active.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE &&
        ([active.formText isEqualToString:@"select_all"] || [active.formText isEqualToString:@"up"] ||
         [active.formText isEqualToString:@"down"] || [active.formText isEqualToString:@"left"] ||
         [active.formText isEqualToString:@"right"]);
    CjguiCaretInputSnapshot *a=branch.result;
    if (!pureSelection || b.ownerVersion!=a.acceptedVersion ||
        !CjguiCaretSnapshotMatchesActual(ctx,a) || c.proxy!=a.proxy ||
        c.aInstalledRangeBasis!=ctx.installedRangeBasis ||
        c.aProxyGeneration!=a.proxyGeneration || c.aSelectionRevision!=a.selectionRevision ||
        c.aOwnedTextSessionBindingEpoch!=a.candidate.bindingEpoch ||
        c.aObservedAckSequence!=a.acceptedSequence || c.aObservedAckVersion!=a.acceptedVersion ||
        c.aNodeId!=a.candidate.nodeId || c.aResourceId!=a.candidate.resourceId ||
        !NSEqualRanges(c.aSelection,a.selection)) return NO;
    // Verify the original produced sequence up to this particular successor.
    // A later sequence cannot hide a missing predecessor behind >=.
    uint64_t previous=active.inputSequence;
    for (CJGuiInternalQueuedInteraction *item in ctx.pendingInteractions) {
        if (item.afterCaretTextInput.branch==branch) {
            if (!item.afterCaretTextInput.origin || item.afterCaretTextInput.previousSequence!=previous)
                return NO;
            if (item==queued) return YES;
        } else if (item.caretInputBranch==branch) {
            if (previous==UINT64_MAX || item.inputSessionGeneration!=ctx.sessionGeneration ||
                item.inputPreviousSequence!=previous || item.inputSequence!=previous+1 ||
                !item.caretInputOrigin) return NO;
            if (item==queued) return YES;
            previous=item.inputSequence;
        }
    }
    return NO;
}

typedef enum CjguiPresentInputDisposition {
    CjguiPresentNoActualInput=0,
    CjguiPresentDispatchOriginalA=1,
    CjguiPresentSuccessorWaitingThisB=2,
    CjguiPresentConflictedInput=3,
} CjguiPresentInputDisposition;
static CjguiPresentInputDisposition CjguiPresentInputDispositionOnMain(
    CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *candidate);
static BOOL CjguiOriginalActivationPrecedesIndependentSelection(
    CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *candidate);
static void CjguiTraceSelectionActivationOrdering(CJGuiInternalSession *ctx,uint64_t transferId);

static BOOL CjguiPreparedHandoffHasOriginalACustody(CJGuiInternalSession *ctx,CjguiOwnerSelectionHandoff *h,CjguiSelectionTransferCapsule *c);
static BOOL CjguiOwnerHandoffAuthorizesCandidateSourceWithCustody(CJGuiInternalSession *ctx,
    int64_t targetOwnerVersion,int64_t targetSelectionRevision,CjguiSelectionTransferCapsule *candidate) {
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    return h.valid && h.sealed && !h.completed && h.document.length>0 &&
        h.generation==ctx.sessionGeneration && h.branch.valid && ctx.caretInputBranch==h.branch &&
        h.afterVersion==targetOwnerVersion && h.choiceRevision==targetSelectionRevision &&
        h.presentationBeforeVersion==h.sourceReceiptOwnerVersion && CjguiOwnerHandoffHasPresentationSource(h) && h.sourceReceiptOwnerRevision>=0 &&
        ctx.selectionReceiptOwnerVersion==h.sourceReceiptOwnerVersion &&
        ctx.selectionReceiptOwnerRevision==h.sourceReceiptOwnerRevision &&
        ctx.selectionReceiptTransferId==h.initialA.candidate.nonce &&
        h.contextEpoch==h.initialA.candidate.contextEpoch &&
        h.windowToken==h.initialA.candidate.windowInstanceToken &&
        h.bindingEpoch==ctx.ownedTextSessionBindingEpoch &&
        (CjguiFrozenCaretSourceMatchesActual(ctx,h.branch.result) ||
         (candidate && CjguiPreparedHandoffHasOriginalACustody(ctx,h,candidate))) &&
        (!h.rangeNonce || (ctx.installedRangeBasis.candidate.nonce==h.rangeNonce &&
            ctx.installedRangeObservedAckSequence>=h.cutoffRange &&
            ctx.installedRangeObservedAckVersion==h.afterVersion &&
            h.branch.result.acceptedVersion==h.afterVersion));
}
static BOOL CjguiOwnerHandoffAuthorizesCandidateSource(CJGuiInternalSession *ctx,
    int64_t targetOwnerVersion,int64_t targetSelectionRevision) {
    return CjguiOwnerHandoffAuthorizesCandidateSourceWithCustody(ctx,targetOwnerVersion,targetSelectionRevision,nil);
}

// Preparation still requires original A. Producers arriving after the real
// commit instead prove the B saved by that very selector's installation.
typedef enum CjguiOwnerProducerPhase {
    CjguiOwnerProducerInvalid=0,
    CjguiOwnerProducerOriginalA=1,
    CjguiOwnerProducerInstalledOwnB=2,
} CjguiOwnerProducerPhase;
static BOOL CjguiInputProxyIsFirstResponder(CJGuiInternalComposableSceneOverlay *overlay);
static BOOL CjguiOriginalCommandSnapshotsEqual(CjguiCaretInputSnapshot *a,CjguiCaretInputSnapshot *b);

static BOOL CjguiIsSourcePointerSelection(CJGuiInternalQueuedInteraction *event) {
    return event.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE &&
        (event.installedSourcePointerSelection || [event.formText hasPrefix:@"source_reading_click:"]);
}
