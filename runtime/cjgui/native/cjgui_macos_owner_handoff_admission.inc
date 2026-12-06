// Original selection handoff and installed-range admission.
static const uint32_t kCjguiInstalledRangeOwnerFirstPaste = 4u;
static const uint32_t kCjguiInstalledRangeOwnerFirstPasteWithChoice = 6u;

// The original source click changes the selection on the same version.
// Its authorizing receipt is the actual B of this transfer.
static const char *CjguiSourcePointerSelectionFailure(CJGuiInternalSession *ctx,
    CjguiOwnerSelectionHandoff *h) {
    if (!h.valid || !h.sealed || h.completed || h != ctx.ownerSelectionHandoff || ctx.destroyed ||
        h.purpose != CJGUI_OWNER_HANDOFF_SELECTION_ONLY || h.generation != ctx.sessionGeneration ||
        !h.document.length || h.documentEpoch <= 0 || !h.branch.valid || ctx.caretInputBranch != h.branch ||
        h.branch.ownerHandoff != h) return "selection_root";
    if (h.rangeNonce || h.completionPolicy || h.editTicket != -1 || h.afterVersion != h.beforeVersion ||
        h.choiceRevision <= h.sourceReceiptOwnerRevision || h.anchorByte < 0 || h.focusByte < 0)
        return "selection_seal";
    CJGuiInternalQueuedInteraction *active = ctx.activeCaretNavigation;
    if (!CjguiIsSourcePointerSelection(active) || active.caretEditApplied ||
        active.caretInputBranch != h.branch || active.inputSessionGeneration != h.generation ||
        !h.caretInputSequence || active.inputSequence != h.caretInputSequence ||
        h.ownerInputPrevious == UINT64_MAX || h.ownerInputPrevious + 1 != h.caretInputSequence ||
        active.inputPreviousSequence != h.ownerInputPrevious || h.branch.settledSequence != h.ownerInputPrevious)
        return "selection_original_click";
    CjguiCaretInputSnapshot *a = h.initialA;
    if (!CjguiOriginalCommandSnapshotsEqual(a, h.branch.result) || a.acceptedVersion != h.beforeVersion ||
        a.candidate.rendererSessionGeneration != h.generation || a.candidate.contextEpoch != h.contextEpoch ||
        a.candidate.windowInstanceToken != h.windowToken || a.candidate.bindingEpoch != h.bindingEpoch)
        return "selection_original_A";
    CjguiCaretInputSnapshot *b = h.installedB;
    if (!h.transferId || !b || !h.installedBCommitted) return "selection_B_not_committed";
    if (b.candidate.nonce != h.transferId || h.installedBRootIdentity != h.identity ||
        h.installedBRequestedChoiceRevision != h.choiceRevision ||
        h.installedBSourceNonce != a.candidate.nonce || h.installedBSourceAckVersion != a.acceptedVersion ||
        h.installedBSourceAckSequence != a.acceptedSequence)
        return "selection_B_transfer";
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!basis.hasReceipt || basis.selectionTransferId != h.transferId ||
        b.candidate.rendererSessionGeneration != h.generation || b.candidate.windowInstanceToken != h.windowToken ||
        b.candidate.contextEpoch != h.contextEpoch || b.candidate.ownerVersion != h.afterVersion ||
        b.acceptedVersion != h.afterVersion || b.candidate.bindingEpoch != ctx.ownedTextSessionBindingEpoch ||
        b.candidate.nodeId != a.candidate.nodeId || b.candidate.resourceId != a.candidate.resourceId ||
        b.nodeKind != a.nodeKind)
        return "selection_B_target";
    if (ctx.selectionReceiptTransferId != h.transferId || ctx.selectionReceiptOwnerVersion != h.afterVersion ||
        (ctx.selectionReceiptOwnerRevision != -1 && ctx.selectionReceiptOwnerRevision != h.choiceRevision &&
         (h.installedBPublishedRevision < 0 || ctx.selectionReceiptOwnerRevision != h.installedBPublishedRevision)) ||
        ctx.selectionReceiptBindingEpoch != b.candidate.bindingEpoch ||
        ctx.selectionReceiptProxyGeneration != b.proxyGeneration ||
        ctx.selectionReceiptNativeRevision != b.selectionRevision ||
        ctx.selectionReceiptFocusNodeId != b.candidate.nodeId ||
        ctx.selectionReceiptFocusResourceId != b.candidate.resourceId ||
        ctx.selectionReceiptFocusNodeKind != b.nodeKind)
        return "selection_B_receipt";
    if (![ctx.window isKeyWindow] || !CjguiCaretSnapshotMatchesActual(ctx, b))
        return "selection_B_responder";
    return NULL;
}

static CjguiOwnerProducerPhase CjguiOwnerHandoffProducerPhase(CJGuiInternalSession *ctx,
    CjguiOwnerSelectionHandoff *h,const char **outReason) {
#define CJGUI_PRODUCER_REQUIRE(condition,reason) do { if(!(condition)) { \
    if(outReason)*outReason=reason;return CjguiOwnerProducerInvalid; } } while(0)
    if(outReason)*outReason="none";
    CJGUI_PRODUCER_REQUIRE(ctx && !ctx.destroyed && h.valid && !h.completed,
        "root_lifecycle");
    CJGUI_PRODUCER_REQUIRE(h==ctx.ownerSelectionHandoff && h.document.length && h.documentEpoch>0 &&
        h.generation==ctx.sessionGeneration && h.branch.valid && ctx.caretInputBranch==h.branch &&
        h.branch.ownerHandoff==h,"root_identity");
    CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
    // Once B is bound, an A producer must still name that exact choice.
    // Before capture there is no B to require; the actual original A owns it.
    if(h.transferId && (c || !h.installedB)) {
        CJGUI_PRODUCER_REQUIRE(c && c.ownerHandoff==h && h.transferId==c.transferId &&
            ctx.selectionTransferId==c.transferId && (!c.candidateSceneTransfer || c.ownerSelectionRevision==h.choiceRevision) &&
            c.bInputBasis.candidate.ownerVersion==h.afterVersion,"bound_choice");
    }
    if(!h.sealed && !h.transferId && h.bindingEpoch==ctx.ownedTextSessionBindingEpoch &&
        h.contextEpoch==h.initialA.candidate.contextEpoch && h.windowToken==h.initialA.candidate.windowInstanceToken &&
        ctx.selectionReceiptTransferId==h.initialA.candidate.nonce &&
        ctx.selectionReceiptOwnerVersion==h.sourceReceiptOwnerVersion &&
        ctx.selectionReceiptOwnerRevision==h.sourceReceiptOwnerRevision &&
        CjguiFrozenCaretSourceMatchesActual(ctx,h.branch.result)) return CjguiOwnerProducerOriginalA;
    if(CjguiOwnerHandoffAuthorizesCandidateSource(ctx,h.afterVersion,h.choiceRevision))
        return CjguiOwnerProducerOriginalA;
    if (h.purpose == CJGUI_OWNER_HANDOFF_SELECTION_ONLY && h.caretInputSequence) {
        const char *failure = CjguiSourcePointerSelectionFailure(ctx, h);
        CJGUI_PRODUCER_REQUIRE(!failure, failure);
        return CjguiOwnerProducerInstalledOwnB;
    }
    CJGUI_PRODUCER_REQUIRE(h.sealed && h.transferId && h.installedB && h.installedBCommitted,
        "B_not_committed");
    CJGUI_PRODUCER_REQUIRE(h.installedBRequestedChoiceRevision==h.choiceRevision && h.installedBRootIdentity==h.identity,"bound_choice");
    CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
    CjguiCaretInputSnapshot *b=h.installedB;
    if(h.caretInputSequence && h.completionPolicy==1) {
        CJGUI_PRODUCER_REQUIRE(h.ownerReceiptAccepted && h.ownerCommandOrigin.completionPolicy==1 &&
            h.ownerCommandOrigin.sessionGeneration==h.generation &&
            h.ownerInputPrevious!=UINT64_MAX && h.ownerInputPrevious+1==h.caretInputSequence,
            "original_owner_command_receipt");
    } else if(h.caretInputSequence) {
        CJGUI_PRODUCER_REQUIRE(active && active.caretInputBranch==h.branch &&
            active.inputSessionGeneration==ctx.sessionGeneration && active.inputSequence==h.caretInputSequence &&
            active.inputPreviousSequence==h.branch.settledSequence &&
            active.caretEditApplied && active.caretEditBeforeVersion==h.beforeVersion &&
            active.caretEditAfterVersion==h.afterVersion && active.caretInstalledResult==b,
            "original_selector");
    } else if(h.rangeNonce) {
        CJGUI_PRODUCER_REQUIRE(h.installedBSourceNonce==h.rangeNonce &&
            h.installedBSourceAckSequence>=h.cutoffRange && h.installedBSourceAckVersion==h.afterVersion,
            "original_range_ACK");
    } else {
        CJGUI_PRODUCER_REQUIRE(h.installedBSourceAckVersion==h.presentationBeforeVersion &&
            h.initialA.acceptedVersion==h.presentationBeforeVersion,"original_owner_source");
    }
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    CJGUI_PRODUCER_REQUIRE(b && basis.hasReceipt &&
        basis.selectionTransferId==h.transferId && b.candidate.nonce==h.transferId &&
        b.candidate.ownerVersion==h.afterVersion && b.acceptedVersion==h.afterVersion &&
        b.candidate.rendererSessionGeneration==h.generation &&
        b.candidate.contextEpoch==h.contextEpoch && b.candidate.windowInstanceToken==h.windowToken,
        "installed_B_identity");
    CJGUI_PRODUCER_REQUIRE(b.candidate.bindingEpoch==basis.candidate.bindingEpoch &&
        b.nodeKind==basis.proxyNodeKind && basis.candidate.ownerVersion==h.afterVersion &&
        basis.candidate.nodeId==b.candidate.nodeId && basis.candidate.resourceId==b.candidate.resourceId,
        "installed_B_target");
    CJGUI_PRODUCER_REQUIRE(ctx.selectionReceiptTransferId==h.transferId &&
        ctx.selectionReceiptOwnerVersion==h.afterVersion &&
        ctx.selectionReceiptBindingEpoch==b.candidate.bindingEpoch &&
        ctx.selectionReceiptProxyGeneration==b.proxyGeneration &&
        ctx.selectionReceiptNativeRevision==b.selectionRevision &&
        ctx.selectionReceiptFocusNodeId==b.candidate.nodeId &&
        ctx.selectionReceiptFocusResourceId==b.candidate.resourceId &&
        ctx.selectionReceiptFocusNodeKind==b.nodeKind,"installed_B_receipt");
    // -1 is the unpublished owner revision at the exact native install. The
    // sealed choice above supplies its proof; it never authorizes execution.
    CJGUI_PRODUCER_REQUIRE(ctx.selectionReceiptOwnerRevision==-1 ||
        ctx.selectionReceiptOwnerRevision==h.choiceRevision ||
        (h.installedBPublishedRevision>=0 && ctx.selectionReceiptOwnerRevision==h.installedBPublishedRevision),
        "installed_B_owner_publication");
    CJGUI_PRODUCER_REQUIRE(CjguiCaretSnapshotMatchesActual(ctx,b),"installed_B_actual");
    return CjguiOwnerProducerInstalledOwnB;
#undef CJGUI_PRODUCER_REQUIRE
}
static void CjguiTraceOwnerProducerPhaseOnce(CJGuiInternalSession *ctx,
    CjguiOwnerSelectionHandoff *h,CjguiOwnerProducerPhase phase,const char *reason,uint8_t stage) {
    if(!getenv("CJGUI_OWNER_HANDOFF_PRODUCER_TRACE"))return;
    uint8_t record=phase==CjguiOwnerProducerInvalid ? (uint8_t)(stage<<2) : stage;
    if(!h || (h.producerPhaseRecorded&record))return;
    h.producerPhaseRecorded|=record;
    uint32_t state=0;uint8_t cancelled=0;
    (void)CjguiSelectionTransferCellState(ctx.rendererSessionToken,h.transferId,&state,&cancelled);
    CJGuiInternalQueuedInteraction *a=ctx.activeCaretNavigation;
    CjguiCaretInputSnapshot *b=a.caretInstalledResult ?: h.installedB;
    fprintf(stderr,"CJGUI_OWNER_PRODUCER_PHASE id=%llu transfer=%llu stage=%u phase=%u reason=%s "
        "decision=%u cancel=%u held_commit=%u valid=%u sealed=%u complete=%u seq=%llu previous=%llu "
        "edit=%u before=%lld after=%lld expected_A=%lld:%lld actual_receipt=%lld:%lld "
        "saved_B=%u nonce=%llu binding_A=%llu binding_B=%llu proxy=%llu native_revision=%llu "
        "node=%llu source=%llu:%llu first_responder=%u\n",
        (unsigned long long)h.identity,(unsigned long long)h.transferId,stage,phase,reason,
        state,cancelled,h.installedBCommitted,h.valid,h.sealed,h.completed,(unsigned long long)a.inputSequence,
        (unsigned long long)a.inputPreviousSequence,a.caretEditApplied,(long long)a.caretEditBeforeVersion,
        (long long)a.caretEditAfterVersion,(long long)h.sourceReceiptOwnerVersion,
        (long long)h.sourceReceiptOwnerRevision,(long long)ctx.selectionReceiptOwnerVersion,
        (long long)ctx.selectionReceiptOwnerRevision,b!=nil,(unsigned long long)b.candidate.nonce,
        (unsigned long long)h.bindingEpoch,(unsigned long long)b.candidate.bindingEpoch,
        (unsigned long long)b.proxyGeneration,(unsigned long long)b.selectionRevision,
        (unsigned long long)b.candidate.nodeId,(unsigned long long)b.candidate.sourceStartByte,
        (unsigned long long)b.candidate.sourceEndByte,CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay));
}

static BOOL CjguiInstalledRangeHasUnconsumedLegacyRange(
    CJGuiInternalSession *ctx, CjguiInternalInstalledRangeCandidate candidate) {
    if (!ctx) return NO;
    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions)
        if (CjguiInstalledRangeQueuedLegacyRangeMatches(queued, candidate)) return YES;
    return NO;
}

#define CJGUI_INSTALLED_RANGE_BYTE_CAPACITY (4u * 1024u * 1024u)
#define CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS 1u

static NSString *CjguiPlainCaretArrowIntent(NSEvent *event) {
    if (!event || event.type!=NSEventTypeKeyDown ||
        (event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)))
        return nil;
    switch (event.keyCode) {
        case 123: return @"left";
        case 124: return @"right";
        case 125: return @"down";
        case 126: return @"up";
        default: return nil;
    }
}

static BOOL CjguiEventCanProduceOrdinaryTextRange(NSEvent *event) {
    if (!event) return NO;
    // Deletion and line break produce ordinary NSTextView ranges without a
    // printable `characters` value. Navigation remains on its existing
    // owner path because this bridge has not established its coordinates.
    if (event.keyCode == 51 || event.keyCode == 117 || event.keyCode == 36 || event.keyCode == 76)
        return YES;
    NSString *characters = event.characters ?: @"";
    if (characters.length == 0) return NO;
    for (NSUInteger index = 0; index < characters.length; ++index) {
        unichar value = [characters characterAtIndex:index];
        if (value < 0x20 || (value >= 0x7f && value <= 0x9f) ||
            (value >= 0xf700 && value <= 0xf8ff)) return NO;
    }
    return YES;
}

static uint64_t CjguiInstalledRangeStateBytes(CjguiInstalledRangeState *state) {
    return state.sourceUtf8.length;
}

static CjguiInternalRendererStatus CjguiInstalledRangeRunOnMainNamed(uint64_t token,const char *caller,
    CjguiInternalRendererStatus (^operation)(CJGuiInternalSession *)) {
    if (CjguiOwnerPhaseTraceEnabled()) {
        uint64_t hash=UINT64_C(14695981039346656037);
        for (const unsigned char *c=(const unsigned char *)caller;*c;c++) hash=(hash^*c)*UINT64_C(1099511628211);
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,token,
            CjguiOwnerTraceCurrentTurnSequential(),hash,0,0,CJGUI_OWNER_PHASE_RANGE_CALLER,0);
    }
    if (!operation || token == 0 || token > kCjguiSessionCapacity)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (CjguiIsMainThread()) {
        CJGuiInternalSession *ctx = CjguiLookupSession(token);
        if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        return operation(ctx);
    }
    if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    CjguiOwnerTraceDispatchSync(token, 0, CJGUI_OWNER_PHASE_INSTALLED_RANGE_MAIN, ^{
        CJGuiInternalSession *ctx = CjguiLookupSession(token);
        if (!ctx || ctx.destroyed) status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        else status = operation(ctx);
    });
    return status;
}

static void CjguiTraceJointInstallation(CJGuiInternalSession *ctx,const char *phase,uint64_t operation) {
    if (!ctx || !getenv("CJGUI_RESTORE_REQUEST_TRACE") || ctx.jointInstallTraceSerial>=64) return;
    CjguiInstalledRangeState *b=ctx.installedRangeBasis;
    fprintf(stderr,"CJGUI_INSTALL_NATIVE serial=%u mono_ns=%llu phase=%s operation=%llu session=%llu generation=%llu basis=%d nonce=%llu basis_proxy=%llu actual_proxy=%llu joint_transfer=%llu joint_proxy=%llu binding=%llu owner=%lld seq=%llu ack=%llu\n",
        ++ctx.jointInstallTraceSerial,(unsigned long long)cjgui_internal_renderer_owner_clock_ns(),phase,
        (unsigned long long)operation,(unsigned long long)ctx.rendererSessionToken,(unsigned long long)ctx.sessionGeneration,b!=nil,
        (unsigned long long)(b?b.candidate.nonce:0),(unsigned long long)b.proxyGeneration,
        (unsigned long long)ctx.installedRangeProxyGeneration,(unsigned long long)ctx.selectionReceiptTransferId,
        (unsigned long long)ctx.selectionReceiptProxyGeneration,(unsigned long long)ctx.ownedTextSessionBindingEpoch,
        (long long)(b?b.candidate.ownerVersion:-1),(unsigned long long)ctx.installedRangeLocalTailSequence,
        (unsigned long long)ctx.installedRangeObservedAckSequence);
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_arm(
    uint64_t session, const CjguiInternalInstalledRangeCandidate *candidate) {
    if (!candidate || !candidate->nonce || !candidate->windowInstanceToken || !candidate->bindingEpoch ||
        !candidate->nodeId || candidate->ownerVersion < 0 || candidate->sourceEndByte < candidate->sourceStartByte ||
        (!candidate->sourceTextUtf8 && candidate->sourceTextUtf8Length) ||
        candidate->sourceTextUtf8Length > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSData *sourceBytes = candidate->sourceTextUtf8Length
        ? [NSData dataWithBytes:candidate->sourceTextUtf8 length:candidate->sourceTextUtf8Length]
        : [NSData data];
    NSString *sourceText = [[NSString alloc] initWithData:sourceBytes encoding:NSUTF8StringEncoding];
    if (!sourceBytes || !sourceText) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalInstalledRangeCandidate frozen = *candidate;
    frozen.sourceTextUtf8 = NULL;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.ownedTextSessionEnabled ||
            ctx.ownedTextSessionNodeId != frozen.nodeId ||
            ctx.ownedTextSessionResourceId != frozen.resourceId ||
            ctx.ownedTextSessionBindingEpoch != frozen.bindingEpoch ||
            ctx.ownedTextSessionNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
            !ctx.rangeTextEditDeltaDeliveryEnabled ||
            (frozen.rendererSessionGeneration && frozen.rendererSessionGeneration != ctx.sessionGeneration))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (ctx.installedRangeProvisional) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInstalledRangeState *oldCandidate = ctx.installedRangeCandidate;
        uint64_t oldCandidateBytes = CjguiInstalledRangeStateBytes(oldCandidate);
        uint64_t used = ctx.installedRangeBytesUsed >= oldCandidateBytes
            ? ctx.installedRangeBytesUsed - oldCandidateBytes : 0;
        if (used > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY || ctx.installedRangeBytesReserved >
            CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - used || sourceBytes.length >
            CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - used - ctx.installedRangeBytesReserved)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        CjguiInstalledRangeState *state = [CjguiInstalledRangeState new];
        if (!state) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        CjguiInternalInstalledRangeCandidate actualCandidate = frozen;
        actualCandidate.rendererSessionGeneration = ctx.sessionGeneration;
        state.candidate = actualCandidate;
        state.sourceUtf8 = sourceBytes;
        ctx.installedRangeCandidate = state;
        ctx.installedRangeBytesUsed = used + sourceBytes.length;
#ifdef CJGUI_INTERNAL_TESTING
        ctx.testJointArmCalls++;
#endif
        CjguiTraceJointInstallation(ctx,"legacy_arm",frozen.nonce);
        // A newly adopted source extent can have identical text to the old
        // mirror. Keep its old actual adapter parked under the frozen basis;
        // the new extent becomes input-eligible only after its install receipt.
        if (ctx.installedRangeBasis &&
            (ctx.installedRangeBasis.candidate.sourceStartByte != frozen.sourceStartByte ||
             ctx.installedRangeBasis.candidate.sourceEndByte != frozen.sourceEndByte ||
             ctx.installedRangeBasis.candidate.windowInstanceToken != frozen.windowInstanceToken ||
             ctx.installedRangeBasis.candidate.bindingEpoch != frozen.bindingEpoch))
            CjguiMarkInstalledRangeSourceParked(ctx, YES);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_receipt(
    uint64_t session, uint64_t nonce, CjguiInternalInstalledRangeReceipt *outReceipt) {
    if (!nonce || !outReceipt) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(outReceipt, 0, sizeof(*outReceipt));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeState *state = ctx.installedRangeProvisional;
        if (!state || state.candidate.nonce != nonce) state = ctx.sourceHandoffProvisional;
        if (!state || state.candidate.nonce != nonce || !state.hasReceipt || !state.proxy)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInternalInstalledRangeCandidate c = state.candidate;
        outReceipt->nonce = c.nonce;
        outReceipt->rendererSessionGeneration = c.rendererSessionGeneration;
        outReceipt->windowInstanceToken = c.windowInstanceToken;
        outReceipt->bindingEpoch = c.bindingEpoch;
        outReceipt->contextEpoch = c.contextEpoch;
        outReceipt->mirrorRevision = c.mirrorRevision;
        outReceipt->ownerVersion = c.ownerVersion;
        outReceipt->installedSceneVersion = c.installedSceneVersion;
        outReceipt->nodeId = c.nodeId;
        outReceipt->resourceId = c.resourceId;
        outReceipt->sourceStartByte = c.sourceStartByte;
        outReceipt->sourceEndByte = c.sourceEndByte;
        outReceipt->proxyGeneration = state.proxyGeneration;
        outReceipt->selectionRevision = state.selectionRevision;
        outReceipt->actualSelectionStart16 = state.actualSelectionStart16;
        outReceipt->actualSelectionEnd16 = state.actualSelectionEnd16;
        outReceipt->acceptedSequence = 0;
        outReceipt->acceptedVersion = c.ownerVersion;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}


CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_activate(
    uint64_t session, uint64_t nonce, uint64_t proxyGeneration, uint64_t selectionRevision) {
    if (!nonce || !proxyGeneration) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeState *state = ctx.installedRangeProvisional;
        if (!state || state.candidate.nonce != nonce || !state.hasReceipt ||
            state.proxyGeneration != proxyGeneration || state.selectionRevision != selectionRevision ||
            !CjguiInstalledRangeActivationMatches(ctx, state, proxyGeneration, selectionRevision))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (CjguiInstalledRangeHasUnconsumedLegacyRange(ctx, state.candidate))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInstalledRangeState *old = ctx.installedRangeBasis;
        if (old && ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint64_t oldBytes = CjguiInstalledRangeStateBytes(old);
        ctx.installedRangeBasis = state;
        ctx.installedRangeBasis.active = YES;
        ctx.installedRangeBasis.chainClosed = NO;
        ctx.installedRangeProvisional = nil;
        ctx.installedRangeNextSequence = 0;
        ctx.installedRangeLocalTailSequence = 0;
        ctx.installedRangeObservedAckSequence = 0;
        ctx.installedRangeObservedAckVersion = state.candidate.ownerVersion;
        ctx.installedWholeChoiceNonce = 0;
        if (ctx.installedRangeBytesUsed >= oldBytes) ctx.installedRangeBytesUsed -= oldBytes;
        ctx.installedRangeRecoveryBlock = nil;
        CjguiMarkInstalledRangeSourceParked(ctx, NO);
#ifdef CJGUI_INTERNAL_TESTING
        ctx.testJointActivateCalls++;
#endif
        CjguiTraceJointInstallation(ctx,"legacy_activate",nonce);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_cancel(
    uint64_t session, uint64_t nonce) {
    if (!nonce) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeState *candidate = ctx.installedRangeCandidate;
        CjguiInstalledRangeState *provisional = ctx.installedRangeProvisional;
        if (candidate && candidate.candidate.nonce == nonce) {
            uint64_t bytes = CjguiInstalledRangeStateBytes(candidate);
            ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= bytes
                ? ctx.installedRangeBytesUsed - bytes : 0;
            ctx.installedRangeCandidate = nil;
            if (ctx.installedRangeBasis &&
                CjguiInstalledRangeBasisMatchesActual(ctx, ctx.composableSceneOverlay))
                CjguiMarkInstalledRangeSourceParked(ctx, NO);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (provisional && provisional.candidate.nonce == nonce) {
            uint64_t bytes = CjguiInstalledRangeStateBytes(provisional);
            ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= bytes
                ? ctx.installedRangeBytesUsed - bytes : 0;
            ctx.installedRangeProvisional = nil;
            if (!(ctx.installedRangeBasis &&
                CjguiInstalledRangeBasisMatchesActual(ctx, ctx.composableSceneOverlay))) {
                provisional.sourceUtf8 = nil;
                ctx.installedRangeRecoveryBlock = provisional;
                CjguiMarkInstalledRangeSourceParked(ctx, YES);
            } else {
                CjguiMarkInstalledRangeSourceParked(ctx, NO);
            }
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_claim_last_pumped_range(
    uint64_t session, uint64_t nodeId, int64_t resourceId, uint64_t bindingEpoch,
    uint64_t sceneVersion, CjguiInternalInstalledRangeIntent *outIntent) {
    if (!outIntent) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(outIntent, 0, sizeof(*outIntent));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *queued = ctx.pumpedInstalledRangeInteraction;
        ctx.pumpedInstalledRangeInteraction = nil;
        if (!queued || queued.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED)
            return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
        outIntent->nonce = queued.installedRangeNonce;
        CjguiInstalledRangeIntentState *state = queued.installedRangeIntent;
        BOOL identityMatches = queued.nodeId == nodeId && queued.resourceId == resourceId &&
            queued.bindingEpoch == bindingEpoch && queued.projectionVersion == sceneVersion;
        if (!identityMatches && !queued.installedRangeOwnedInvalid && !state)
            return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
        if (!identityMatches) {
            if (state && !state.claimed && !state.settled) {
                ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= state.chargedBytes
                    ? ctx.installedRangeBytesUsed - state.chargedBytes : 0;
                state.settled = YES;
            }
            queued.installedRangeIntent = nil;
            queued.installedRangeOwnedInvalid = YES;
            outIntent->rendererSessionGeneration = ctx.sessionGeneration;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if (queued.installedRangeOwnedInvalid || !state || state.claimed || state.settled) {
            outIntent->rendererSessionGeneration = ctx.sessionGeneration;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if (!ctx.installedRangeBasis || ctx.installedRangeBasis.chainClosed) {
            ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= state.chargedBytes
                ? ctx.installedRangeBytesUsed - state.chargedBytes : 0;
            state.settled = YES;
            queued.installedRangeIntent = nil;
            outIntent->rendererSessionGeneration = ctx.sessionGeneration;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if (ctx.claimedInstalledRangeIntent && !ctx.claimedInstalledRangeIntent.settled) {
            ctx.installedRangeBasis.chainClosed = YES;
            ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= state.chargedBytes
                ? ctx.installedRangeBytesUsed - state.chargedBytes : 0;
            state.settled = YES;
            queued.installedRangeIntent = nil;
            queued.installedRangeOwnedInvalid = YES;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        state.claimed = YES;
        ctx.claimedInstalledRangeIntent = state;
        CjguiInternalInstalledRangeIntent value = state.value;
        value.preBodyUtf8 = state.preBody.bytes;
        value.replacementUtf8 = state.replacement.bytes;
        value.postBodyUtf8 = state.postBody.bytes;
        *outIntent = value;
        return (value.flags & 1u) ? CJGUI_INTERNAL_RENDERER_SCENE_STALE : CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_copy_claimed_range_bytes(
    uint64_t session, uint64_t seq, uint8_t *preBody, uint32_t preBodyCapacity,
    uint8_t *replacement, uint32_t replacementCapacity, uint8_t *postBody, uint32_t postBodyCapacity) {
    if (!seq) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeIntentState *state = ctx.claimedInstalledRangeIntent;
        if (!state || !state.claimed || state.settled || state.value.seq != seq)
            return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
        if (preBodyCapacity != state.preBody.length || replacementCapacity != state.replacement.length ||
            postBodyCapacity != state.postBody.length ||
            (preBodyCapacity && !preBody) || (replacementCapacity && !replacement) ||
            (postBodyCapacity && !postBody)) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
        if (preBodyCapacity) memcpy(preBody, state.preBody.bytes, preBodyCapacity);
        if (replacementCapacity) memcpy(replacement, state.replacement.bytes, replacementCapacity);
        if (postBodyCapacity) memcpy(postBody, state.postBody.bytes, postBodyCapacity);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

#ifdef CJGUI_INTERNAL_TESTING
// A one-shot fault for the real installed-range ACK entry point. The test
// build leaves the claimed native state untouched on the injected return so
// the exact same claim can be retried through this function.
static BOOL gCjguiInstalledRangeAckFaultInjected = NO;
static uint64_t gCjguiInstalledRangeAckFaultSession = 0;
static uint64_t gCjguiInstalledRangeAckFaultSequence = 0;
#endif

CjguiInternalRendererStatus cjgui_internal_renderer_ack_installed_range(
    uint64_t session, const CjguiInternalInstalledRangeIntent *intent,
    uint32_t accepted, int64_t receiptVersionAfter) {
    if (!intent || !intent->nonce || !intent->seq || accepted > 1 || (accepted && receiptVersionAfter < 0))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeIntentState *state = ctx.claimedInstalledRangeIntent;
        CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
        CjguiInternalInstalledRangeIntent v = state ? state.value : (CjguiInternalInstalledRangeIntent){0};
        if (!state || !basis || !state.claimed || state.settled ||
            v.nonce != intent->nonce || v.seq != intent->seq ||
            v.proxyGeneration != intent->proxyGeneration ||
            v.rendererSessionGeneration != intent->rendererSessionGeneration ||
            v.windowInstanceToken != intent->windowInstanceToken || v.bindingEpoch != intent->bindingEpoch ||
            v.contextEpoch != intent->contextEpoch || v.mirrorRevision != intent->mirrorRevision ||
            v.ownerVersion != intent->ownerVersion || v.installedSceneVersion != intent->installedSceneVersion ||
            v.nodeId != intent->nodeId || v.resourceId != intent->resourceId ||
            v.sourceStartByte != intent->sourceStartByte || v.sourceEndByte != intent->sourceEndByte ||
            v.selectionRevision != intent->selectionRevision || v.previousSeq != intent->previousSeq ||
            v.observedAckSeq != intent->observedAckSeq || v.observedAckVersion != intent->observedAckVersion ||
            v.wholeChoiceNonce != intent->wholeChoiceNonce ||
            v.wholeChoicePreviousSeq != intent->wholeChoicePreviousSeq ||
            v.flags != intent->flags ||
            v.rangeStart16 != intent->rangeStart16 || v.rangeLength16 != intent->rangeLength16 ||
            v.selectionStart16 != intent->selectionStart16 || v.selectionEnd16 != intent->selectionEnd16 ||
            v.preBodyUtf8Length != intent->preBodyUtf8Length ||
            v.replacementUtf8Length != intent->replacementUtf8Length ||
            v.postBodyUtf8Length != intent->postBodyUtf8Length)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#ifdef CJGUI_INTERNAL_TESTING
        const char *faultSeqText = getenv("CJGUI_TEST_INSTALLED_RANGE_ACK_FAIL_SEQ");
        const char *faultSessionText = getenv("CJGUI_TEST_INSTALLED_RANGE_ACK_FAIL_SESSION");
        if (!gCjguiInstalledRangeAckFaultInjected && accepted && faultSeqText && *faultSeqText) {
            char *seqEnd = NULL;
            unsigned long long faultSeq = strtoull(faultSeqText, &seqEnd, 10);
            BOOL validSeq = seqEnd != faultSeqText && *seqEnd == '\0';
            BOOL sessionMatches = YES;
            if (faultSessionText && *faultSessionText) {
                char *sessionEnd = NULL;
                unsigned long long faultSession = strtoull(faultSessionText, &sessionEnd, 10);
                sessionMatches = sessionEnd != faultSessionText && *sessionEnd == '\0' &&
                    faultSession == session;
            }
            if (validSeq && sessionMatches && faultSeq == v.seq) {
                gCjguiInstalledRangeAckFaultInjected = YES;
                gCjguiInstalledRangeAckFaultSession = session;
                gCjguiInstalledRangeAckFaultSequence = v.seq;
                fprintf(stderr,
                    "CJGUI_TEST_INSTALLED_RANGE_ACK_FAIL_ONCE session=%llu seq=%llu status=%d\n",
                    (unsigned long long)session, (unsigned long long)v.seq,
                    CJGUI_INTERNAL_RENDERER_READBACK_FAILED);
                return CJGUI_INTERNAL_RENDERER_READBACK_FAILED;
            }
        }
#endif
    if (accepted) {
            if (v.previousSeq != ctx.installedRangeObservedAckSequence ||
                v.seq <= ctx.installedRangeObservedAckSequence ||
                receiptVersionAfter <= ctx.installedRangeObservedAckVersion ||
                !CjguiInstalledRangeBasisMatchesActual(ctx, ctx.composableSceneOverlay) ||
                ![state.preBody isEqualToData:basis.sourceUtf8] ||
                state.postBody.length > UINT64_MAX - basis.candidate.sourceStartByte)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            BOOL ownerFirst = v.flags == kCjguiInstalledRangeOwnerFirstPasteWithChoice;
            if (ownerFirst) {
                CjguiOwnerSelectionHandoff *h = ctx.ownerSelectionHandoff;
                CjguiCaretInputSnapshot *actual = CjguiCaptureCaretInputSnapshot(ctx);
                NSRange selection = actual.selection;
                if (!h.valid || h.sealed || h.completed || !h.branch.valid ||
                    h.branch != ctx.caretInputBranch || h.rangeNonce != v.nonce || h.cutoffRange != v.seq ||
                    h.generation != v.rendererSessionGeneration || h.windowToken != v.windowInstanceToken ||
                    h.contextEpoch != v.contextEpoch || h.bindingEpoch != v.bindingEpoch ||
                    !actual || h.initialA.proxy != actual.proxy || h.initialA.proxyGeneration != v.proxyGeneration ||
                    actual.proxyGeneration != v.proxyGeneration || h.initialA.selectionRevision != v.selectionRevision ||
                    actual.selectionRevision != v.selectionRevision ||
                    selection.location != v.selectionStart16 || NSMaxRange(selection) != v.selectionEnd16 ||
                    ![state.preBody isEqualToData:actual.body] || ![state.preBody isEqualToData:h.initialA.body])
                    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            }
            uint64_t oldBasisBytes = CjguiInstalledRangeStateBytes(basis);
            uint64_t nextBasisBytes = ownerFirst ? oldBasisBytes : state.postBody.length;
            uint64_t releasing = state.chargedBytes;
            uint64_t retained = oldBasisBytes + releasing;
            if (nextBasisBytes > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY ||
                ctx.installedRangeBytesUsed < retained ||
                ctx.installedRangeBytesUsed - retained > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - nextBasisBytes)
                return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
            ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed - retained + nextBasisBytes;
            if (!ownerFirst) {
                basis.sourceUtf8 = state.postBody;
                CjguiInternalInstalledRangeCandidate updatedBasis = basis.candidate;
                // Only the actual first whole replacement establishes source 0.
                // Queued suffixes keep their captured old root and ACK=0 identity.
                if (v.wholeChoiceNonce) updatedBasis.sourceStartByte = 0;
                updatedBasis.sourceEndByte = updatedBasis.sourceStartByte + state.postBody.length;
                basis.candidate = updatedBasis;
            }
            ctx.installedRangeObservedAckSequence = v.seq;
            ctx.installedRangeObservedAckVersion = receiptVersionAfter;
            CjguiSettleInstalledRangeLocalEditForAck(ctx, state, v);
            CjguiAdvanceCaretInputFromOwnerRangeAck(ctx,state,v);
            if (ownerFirst && getenv("CJGUI_TRACE_IME_PUMP"))
                fprintf(stderr, "CJGUI_OWNER_FIRST_PASTE phase=acked transfer=%llu seq=%llu owner=%lld actual_proxy=%u\n",
                    (unsigned long long)v.nonce, (unsigned long long)v.seq, (long long)receiptVersionAfter,
                    v.preBodyUtf8Length);
        } else {
            basis.chainClosed = YES;
            if (v.flags == kCjguiInstalledRangeOwnerFirstPasteWithChoice && state.caretInputBranch == ctx.caretInputBranch)
                CjguiRejectCaretInputBranch(ctx, state.caretInputBranch, "owner_first_paste_refused");
            uint64_t releasing = state.chargedBytes;
            ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= releasing
                ? ctx.installedRangeBytesUsed - releasing : 0;
        }
        state.settled = YES;
        ctx.claimedInstalledRangeIntent = nil;
        // A legal predecessor ACK can make a held FIFO head serviceable.
        CjguiOwnerPumpTicketNoteWork(ctx);
#ifdef CJGUI_INTERNAL_TESTING
        if (gCjguiInstalledRangeAckFaultInjected &&
            session == gCjguiInstalledRangeAckFaultSession &&
            v.seq == gCjguiInstalledRangeAckFaultSequence) {
            fprintf(stderr,
                "CJGUI_TEST_INSTALLED_RANGE_ACK_RETRY_SUCCESS session=%llu seq=%llu accepted=%u version=%lld\n",
                (unsigned long long)session, (unsigned long long)v.seq, accepted,
                (long long)receiptVersionAfter);
        }
#endif
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_release_installed_range(
    uint64_t session, uint64_t windowInstanceToken, uint64_t bindingEpoch) {
    if (!windowInstanceToken || !bindingEpoch) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeState *states[] = {ctx.installedRangeCandidate, ctx.installedRangeProvisional,
            ctx.installedRangeBasis, ctx.installedRangeRecoveryBlock, ctx.sourceHandoffCandidate,
            ctx.sourceHandoffProvisional, ctx.sourceHandoffRollbackBasis};
        for (NSUInteger i=0;i<sizeof(states)/sizeof(states[0]);i++) {
            CjguiInstalledRangeState *state=states[i];
            if (state && state.candidate.windowInstanceToken==windowInstanceToken &&
                state.candidate.bindingEpoch==bindingEpoch) {
                uint64_t bytes=CjguiInstalledRangeStateBytes(state);
                ctx.installedRangeBytesUsed=ctx.installedRangeBytesUsed>=bytes?ctx.installedRangeBytesUsed-bytes:0;
            }
        }
        if (ctx.selectionPaintWindowToken == windowInstanceToken && ctx.selectionPaintBindingEpoch == bindingEpoch) {
            ctx.selectionPaintTransferId = 0;
            ctx.selectionPaintStagedScene = 0;
        }
        if (ctx.selectionPaintWindowToken == windowInstanceToken && ctx.selectionReceiptBindingEpoch == bindingEpoch) {
            ctx.retiredSelectionReceiptTransferId = ctx.selectionReceiptTransferId;
        }
        if (ctx.installedRangeCandidate.candidate.windowInstanceToken==windowInstanceToken &&
            ctx.installedRangeCandidate.candidate.bindingEpoch==bindingEpoch) ctx.installedRangeCandidate=nil;
        if (ctx.installedRangeProvisional.candidate.windowInstanceToken==windowInstanceToken &&
            ctx.installedRangeProvisional.candidate.bindingEpoch==bindingEpoch) ctx.installedRangeProvisional=nil;
        if (ctx.installedRangeBasis.candidate.windowInstanceToken==windowInstanceToken &&
            ctx.installedRangeBasis.candidate.bindingEpoch==bindingEpoch) ctx.installedRangeBasis=nil;
        if (ctx.installedRangeRecoveryBlock.candidate.windowInstanceToken==windowInstanceToken &&
            ctx.installedRangeRecoveryBlock.candidate.bindingEpoch==bindingEpoch) ctx.installedRangeRecoveryBlock=nil;
        if (ctx.sourceHandoffCandidate.candidate.windowInstanceToken==windowInstanceToken &&
            ctx.sourceHandoffCandidate.candidate.bindingEpoch==bindingEpoch) ctx.sourceHandoffCandidate=nil;
        if (ctx.sourceHandoffProvisional.candidate.windowInstanceToken==windowInstanceToken &&
            ctx.sourceHandoffProvisional.candidate.bindingEpoch==bindingEpoch) ctx.sourceHandoffProvisional=nil;
        if (ctx.sourceHandoffCommitted.candidate.windowInstanceToken==windowInstanceToken &&
            ctx.sourceHandoffCommitted.candidate.bindingEpoch==bindingEpoch) {
            ctx.sourceHandoffCommitted=nil; ctx.sourceHandoffInputBlocked=NO;
        }
        if (ctx.sourceHandoffRollbackBasis.candidate.windowInstanceToken==windowInstanceToken &&
            ctx.sourceHandoffRollbackBasis.candidate.bindingEpoch==bindingEpoch) ctx.sourceHandoffRollbackBasis=nil;
        for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            CjguiInstalledRangeIntentState *state=queued.installedRangeIntent;
            if (!state || state.value.windowInstanceToken!=windowInstanceToken || state.value.bindingEpoch!=bindingEpoch) continue;
            queued.installedRangeOwnedInvalid=YES;
            queued.installedRangeNonce=state.value.nonce;
            if (!state.claimed && !state.settled) {
                ctx.installedRangeBytesUsed=ctx.installedRangeBytesUsed>=state.chargedBytes
                    ?ctx.installedRangeBytesUsed-state.chargedBytes:0;
                state.settled=YES; queued.installedRangeIntent=nil;
            }
        }
        CJGuiInternalQueuedInteraction *pumped=ctx.pumpedInstalledRangeInteraction;
        CjguiInstalledRangeIntentState *pumpedState=pumped.installedRangeIntent;
        if (pumpedState && pumpedState.value.windowInstanceToken==windowInstanceToken &&
            pumpedState.value.bindingEpoch==bindingEpoch) {
            pumped.installedRangeOwnedInvalid=YES;
            pumped.installedRangeNonce=pumpedState.value.nonce;
            if (!pumpedState.claimed && !pumpedState.settled) {
                ctx.installedRangeBytesUsed=ctx.installedRangeBytesUsed>=pumpedState.chargedBytes
                    ?ctx.installedRangeBytesUsed-pumpedState.chargedBytes:0;
                pumpedState.settled=YES; pumped.installedRangeIntent=nil;
            }
        }
        if (ctx.claimedInstalledRangeIntent && !ctx.claimedInstalledRangeIntent.settled &&
            ctx.claimedInstalledRangeIntent.value.windowInstanceToken==windowInstanceToken &&
            ctx.claimedInstalledRangeIntent.value.bindingEpoch==bindingEpoch) {
            CjguiInstalledRangeIntentState *state=ctx.claimedInstalledRangeIntent;
            uint64_t releasing=state.chargedBytes;
            ctx.installedRangeBytesUsed=ctx.installedRangeBytesUsed>=releasing
                ?ctx.installedRangeBytesUsed-releasing:0;
            state.settled=YES; ctx.claimedInstalledRangeIntent=nil;
        }
        CjguiInstalledRangeIntentState *reservation=ctx.installedRangeReservation;
        if (reservation && reservation.value.windowInstanceToken==windowInstanceToken &&
            reservation.value.bindingEpoch==bindingEpoch)
            CjguiRetireInstalledRangeReservation(ctx,reservation);
        ctx.installedRangeObservedAckSequence=0; ctx.installedRangeObservedAckVersion=-1;
        ctx.installedRangeLocalTailSequence=0; ctx.installedRangeNextSequence=0;
        CjguiMarkInstalledRangeSourceParked(ctx,NO);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static void CjguiCancelSourceProxyPreparation(CJGuiInternalSession *ctx);
