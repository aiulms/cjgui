// Source handoff activation and focus settlement.

CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_arm(
    uint64_t session, const CjguiInternalInstalledRangeCandidate *candidate,
    uint64_t expectedBindingEpoch, uint64_t expectedNodeId,
    int64_t expectedResourceId, uint32_t expectedNodeKind) {
    if (!candidate || !candidate->nonce || !candidate->windowInstanceToken || !candidate->bindingEpoch ||
        !candidate->nodeId || candidate->ownerVersion < 0 || candidate->sourceEndByte < candidate->sourceStartByte ||
        (!candidate->sourceTextUtf8 && candidate->sourceTextUtf8Length) ||
        candidate->sourceTextUtf8Length > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY ||
        candidate->sourceEndByte - candidate->sourceStartByte != candidate->sourceTextUtf8Length ||
        expectedBindingEpoch == UINT64_MAX || candidate->bindingEpoch != expectedBindingEpoch + 1 ||
        !expectedNodeId || expectedNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    NSData *sourceBytes = candidate->sourceTextUtf8Length
        ? [NSData dataWithBytes:candidate->sourceTextUtf8 length:candidate->sourceTextUtf8Length]
        : [NSData data];
    NSString *sourceText = [[NSString alloc] initWithData:sourceBytes encoding:NSUTF8StringEncoding];
    if (!sourceBytes || !sourceText) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalInstalledRangeCandidate frozen = *candidate;
    frozen.sourceTextUtf8 = NULL;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        if (!ctx.ownedTextSessionEnabled || !ctx.rangeTextEditDeltaDeliveryEnabled || !overlay ||
            ctx.sessionGeneration == 0 ||
            (frozen.rendererSessionGeneration && frozen.rendererSessionGeneration != ctx.sessionGeneration) ||
            ctx.ownedTextSessionBindingEpoch != expectedBindingEpoch ||
            ctx.ownedTextSessionNodeId != expectedNodeId ||
            ctx.ownedTextSessionResourceId != expectedResourceId ||
            ctx.ownedTextSessionNodeKind != expectedNodeKind ||
            ctx.ownedTextSourceNodeId != frozen.nodeId ||
            ctx.ownedTextSourceResourceId != frozen.resourceId ||
            ctx.ownedTextSourceNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
            frozen.installedSceneVersion != ctx.composableSceneVersion ||
            ctx.sourceHandoffCommitted || ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent ||
            ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
            overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight ||
            CjguiInstalledRangeHasUnconsumedLegacyRange(ctx, frozen))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            if (queued.nodeId == frozen.nodeId && queued.resourceId == frozen.resourceId &&
                (queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
                 queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
                 queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION))
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        CjguiInstalledRangeState *old = ctx.sourceHandoffProvisional ?: ctx.sourceHandoffCandidate;
        uint64_t oldBytes = CjguiInstalledRangeStateBytes(old);
        uint64_t used = ctx.installedRangeBytesUsed >= oldBytes ? ctx.installedRangeBytesUsed - oldBytes : 0;
        if (used > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY ||
            ctx.installedRangeBytesReserved > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - used ||
            sourceBytes.length > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - used - ctx.installedRangeBytesReserved)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        CjguiInstalledRangeState *state = [CjguiInstalledRangeState new];
        if (!state) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        CjguiInternalInstalledRangeCandidate actual = frozen;
        actual.rendererSessionGeneration = ctx.sessionGeneration;
        state.candidate = actual;
        state.sourceUtf8 = sourceBytes;
        state.handoffExpectedBindingEpoch = expectedBindingEpoch;
        state.handoffExpectedNodeId = expectedNodeId;
        state.handoffExpectedResourceId = expectedResourceId;
        state.handoffExpectedNodeKind = expectedNodeKind;
        state.handoffOldActiveNodeId = overlay.activeNodeId;
        state.handoffOldActiveResourceId = overlay.activeNodeResourceId;
        state.handoffOldActiveNodeKind = overlay.activeNodeKind;
        state.handoffOldSelection = overlay.inputProxy.selectedRange;
        ctx.sourceHandoffCandidate = state;
        ctx.sourceHandoffProvisional = nil;
        ctx.installedRangeBytesUsed = used + sourceBytes.length;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_activate(
    uint64_t session, uint64_t nonce, uint64_t proxyGeneration, uint64_t selectionRevision) {
    if (!nonce || !proxyGeneration) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        CjguiInstalledRangeState *state = ctx.sourceHandoffProvisional;
        if (!overlay || !state || state.candidate.nonce != nonce || !state.hasReceipt || !state.proxy ||
            state.proxyGeneration != proxyGeneration || state.selectionRevision != selectionRevision ||
            state.proxy != overlay.inputProxy || overlay.installedRangeSelectionRevision != selectionRevision ||
            ctx.installedRangeProxyGeneration != proxyGeneration ||
            ctx.sessionGeneration != state.candidate.rendererSessionGeneration ||
            ctx.composableSceneVersion != state.candidate.installedSceneVersion ||
            ctx.ownedTextSessionBindingEpoch != state.handoffExpectedBindingEpoch ||
            ctx.ownedTextSessionNodeId != state.handoffExpectedNodeId ||
            ctx.ownedTextSessionResourceId != state.handoffExpectedResourceId ||
            ctx.ownedTextSessionNodeKind != state.handoffExpectedNodeKind ||
            ctx.ownedTextSourceNodeId != state.candidate.nodeId ||
            ctx.ownedTextSourceResourceId != state.candidate.resourceId ||
            overlay.activeNodeId != state.candidate.nodeId ||
            overlay.activeNodeResourceId != state.candidate.resourceId ||
            overlay.activeNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
            !CjguiInputProxyIsFirstResponder(overlay) || overlay.inputProxy.hasMarkedText ||
            overlay.compositionTerminalInFlight ||
            overlay.inputProxy.selectedRange.location != state.actualSelectionStart16 ||
            NSMaxRange(overlay.inputProxy.selectedRange) != state.actualSelectionEnd16 ||
            CjguiInstalledRangeHasUnconsumedLegacyRange(ctx, state.candidate))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        if (!actual || ![actual isEqualToData:state.sourceUtf8]) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            if (queued.nodeId == state.candidate.nodeId && queued.resourceId == state.candidate.resourceId &&
                (queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
                 queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
                 queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION))
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if (ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
            ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        ctx.sourceHandoffRollbackBasis = ctx.installedRangeBasis;
        ctx.installedRangeBasis = state;
        state.active = YES;
        state.chainClosed = NO;
        ctx.sourceHandoffCommitted = state;
        ctx.sourceHandoffProvisional = nil;
        ctx.sourceHandoffCandidate = nil;
        ctx.installedRangeNextSequence = 0;
        ctx.installedRangeLocalTailSequence = 0;
        ctx.installedRangeObservedAckSequence = 0;
        ctx.installedRangeObservedAckVersion = state.candidate.ownerVersion;
        ctx.ownedTextSessionNodeId = state.candidate.nodeId;
        ctx.ownedTextSessionResourceId = state.candidate.resourceId;
        ctx.ownedTextSessionNodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
        ctx.ownedTextSessionBindingEpoch = state.candidate.bindingEpoch;
        ctx.sourceHandoffInputBlocked = YES;
        CjguiMarkInstalledRangeSourceParked(ctx, YES);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_confirm_selection(
    uint64_t session, uint64_t nonce, uint32_t selectionStart16, uint32_t selectionEnd16) {
    if (!nonce || selectionEnd16 < selectionStart16)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        CjguiInstalledRangeState *state = ctx.sourceHandoffProvisional;
        if (!overlay || !state || state.candidate.nonce != nonce || !state.hasReceipt || !state.proxy ||
            state.proxy != overlay.inputProxy || ctx.sessionGeneration != state.candidate.rendererSessionGeneration ||
            ctx.installedRangeProxyGeneration != state.proxyGeneration ||
            ctx.composableSceneVersion != state.candidate.installedSceneVersion ||
            ctx.ownedTextSessionBindingEpoch != state.handoffExpectedBindingEpoch ||
            ctx.ownedTextSessionNodeId != state.handoffExpectedNodeId ||
            ctx.ownedTextSessionResourceId != state.handoffExpectedResourceId ||
            ctx.ownedTextSessionNodeKind != state.handoffExpectedNodeKind ||
            ctx.ownedTextSourceNodeId != state.candidate.nodeId ||
            ctx.ownedTextSourceResourceId != state.candidate.resourceId ||
            overlay.activeNodeId != state.candidate.nodeId ||
            overlay.activeNodeResourceId != state.candidate.resourceId ||
            overlay.activeNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
            !CjguiInputProxyIsFirstResponder(overlay) || overlay.inputProxy.hasMarkedText ||
            overlay.compositionTerminalInFlight || overlay.inputProxy.selectedRange.location != selectionStart16 ||
            NSMaxRange(overlay.inputProxy.selectedRange) != selectionEnd16 ||
            overlay.installedRangeSelectionRevision == UINT64_MAX ||
            CjguiInstalledRangeHasUnconsumedLegacyRange(ctx, state.candidate))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        if (!actual || ![actual isEqualToData:state.sourceUtf8]) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        state.actualSelectionStart16 = selectionStart16;
        state.actualSelectionEnd16 = selectionEnd16;
        state.selectionRevision = overlay.installedRangeSelectionRevision;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_finish(
    uint64_t session, uint64_t nonce) {
    if (!nonce) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeState *state = ctx.sourceHandoffCommitted;
        if (!state || state.candidate.nonce != nonce || ctx.installedRangeBasis != state ||
            ctx.ownedTextSessionNodeId != state.candidate.nodeId ||
            ctx.ownedTextSessionResourceId != state.candidate.resourceId ||
            ctx.ownedTextSessionBindingEpoch != state.candidate.bindingEpoch ||
            ctx.ownedTextSessionNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
            !CjguiInstalledRangeBasisMatchesActual(ctx, ctx.composableSceneOverlay))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint64_t oldBytes = CjguiInstalledRangeStateBytes(ctx.sourceHandoffRollbackBasis);
        if (ctx.installedRangeBytesUsed >= oldBytes) ctx.installedRangeBytesUsed -= oldBytes;
        ctx.sourceHandoffRollbackBasis = nil;
        ctx.sourceHandoffCommitted = nil;
        ctx.sourceHandoffInputBlocked = NO;
        CjguiMarkInstalledRangeSourceParked(ctx, NO);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_cancel(
    uint64_t session, uint64_t nonce) {
    if (!nonce) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeState *candidate = ctx.sourceHandoffCandidate;
        CjguiInstalledRangeState *provisional = ctx.sourceHandoffProvisional;
        CjguiInstalledRangeState *committed = ctx.sourceHandoffCommitted;
        if (committed && committed.candidate.nonce == nonce) {
            CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
            if (!overlay || ![overlay focusCommittedNodeId:committed.handoffOldActiveNodeId])
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            uint64_t bytes = CjguiInstalledRangeStateBytes(committed);
            ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= bytes
                ? ctx.installedRangeBytesUsed - bytes : 0;
            ctx.installedRangeBasis = ctx.sourceHandoffRollbackBasis;
            ctx.sourceHandoffRollbackBasis = nil;
            ctx.ownedTextSessionBindingEpoch = committed.handoffExpectedBindingEpoch;
            ctx.ownedTextSessionNodeId = committed.handoffExpectedNodeId;
            ctx.ownedTextSessionResourceId = committed.handoffExpectedResourceId;
            ctx.ownedTextSessionNodeKind = committed.handoffExpectedNodeKind;
            ctx.sourceHandoffCommitted = nil;
            ctx.sourceHandoffInputBlocked = NO;
            CjguiMarkInstalledRangeSourceParked(ctx, NO);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if ((candidate && candidate.candidate.nonce == nonce) ||
            (provisional && provisional.candidate.nonce == nonce)) {
            CjguiInstalledRangeState *state = provisional ?: candidate;
            CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
            if (overlay && overlay.activeNodeId == state.candidate.nodeId &&
                overlay.activeNodeResourceId == state.candidate.resourceId &&
                overlay.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
                state.handoffOldActiveNodeId != 0 &&
                ![overlay focusCommittedNodeId:state.handoffOldActiveNodeId])
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            uint64_t bytes = CjguiInstalledRangeStateBytes(state);
            ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= bytes
                ? ctx.installedRangeBytesUsed - bytes : 0;
            if (candidate.candidate.nonce == nonce) ctx.sourceHandoffCandidate = nil;
            if (provisional.candidate.nonce == nonce) ctx.sourceHandoffProvisional = nil;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    });
}
