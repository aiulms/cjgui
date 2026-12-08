package cjgui

import std.env.*

/// Commits the exact admitted source choice against the current native input
/// surface, then publishes its receipt, focus, selection and presentation.
class CjguiWindowSelectionInstallation {
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let selectionRestore: CjguiWindowSelectionRestoreState
    private let selectionReceipts: CjguiWindowSelectionReceipts
    private let textSelectionTransfer: CjguiWindowSelectionTransfer
    private let textBinding: CjguiWindowTextBinding
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let ownerTurns: CjguiWindowOwnerTurns
    private let scenes: CjguiWindowScenePublication
    private let focusRegistration: CjguiWindowFocusRegistration
    private let focusNavigation: CjguiWindowFocusNavigation
    private let focusPublication: CjguiWindowFocusPublication
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let caretInput: CjguiWindowCaretInput
    private let textPositions: CjguiWindowTextPositions
    private let instanceToken: Int64

    init(selectionRestoration: CjguiWindowSelectionRestoreLifecycle, selectionRestore: CjguiWindowSelectionRestoreState,
        selectionReceipts: CjguiWindowSelectionReceipts, textSelectionTransfer: CjguiWindowSelectionTransfer,
        textBinding: CjguiWindowTextBinding, nativeLifetime: CjguiWindowNativeLifetime,
        nativeOutcome: CjguiWindowNativeOutcome, ownerTurns: CjguiWindowOwnerTurns,
        scenes: CjguiWindowScenePublication,
        focusRegistration: CjguiWindowFocusRegistration, focusNavigation: CjguiWindowFocusNavigation,
        focusPublication: CjguiWindowFocusPublication,
        projectionRefresh: CjguiWindowProjectionRefresh,
        candidateCancellation: CjguiWindowCandidateCancellation, caretInput: CjguiWindowCaretInput,
        textPositions: CjguiWindowTextPositions,
        instanceToken: Int64) {
        this.selectionRestoration = selectionRestoration
        this.selectionRestore = selectionRestore
        this.selectionReceipts = selectionReceipts
        this.textSelectionTransfer = textSelectionTransfer
        this.textBinding = textBinding
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.ownerTurns = ownerTurns
        this.scenes = scenes
        this.focusRegistration = focusRegistration
        this.focusNavigation = focusNavigation
        this.focusPublication = focusPublication
        this.projectionRefresh = projectionRefresh
        this.candidateCancellation = candidateCancellation
        this.caretInput = caretInput
        this.textPositions = textPositions
        this.instanceToken = instanceToken
    }

    func installOrdinary(request: CjguiPendingSelectionRestore, session: CjguiTextSession,
        node: CjguiComposableUiLayoutNode, ownerSelection: ?CjguiSourceSelectionSnapshot): Unit {
        selectionRestore.observeAttemptScene(scenes.input.version)
        if (selectionRestore.attemptLimitReached()) {
            // 与 owned-source 路径一致：预算耗尽不静默停车。具名终结一次，
            // 结算分支按 native 真值决定保留（门仍持留）或清除（门已无本请求），
            // 不在预算上清仍被持留的共享 pending。
            selectionRestoration.finish(request.id, "attempt_limit_exhausted")
            return
        }
        // Deferral keeps the request, semantic ticket and attempts unchanged.
        if (!ownerTurns.ownerBudgetAdmits(8000, "selection_install")) { return }
        let (carriesInstalledSource, sourceInstall) = cjguiSelectionRestoreInstallDecision(request,
            internalRendererSourceRangeSupported(), textBinding.rangeDeltaDeliveryEnabled,
            textBinding.surface.nodeId, textBinding.surface.resourceId, ownerTurns.budget.isSome())
        if (sourceInstall && focusNavigation.revealAcceptedNodeIfNeeded(request.nodeId)) {
            projectionRefresh.request()
            return
        }
        candidateCancellation.cancel("selection_install")
        selectionRestore.recordAttempt()
        if (!sourceInstall && !focusNavigation.focusAcceptedNodeById(request.nodeId, ownerTurns, candidateCancellation, projectionRefresh)) {
            selectionRestoration.traceWait(request.id, "focus:${nativeOutcome.failure}")
            return
        }
        if (request.bindingEpoch != textBinding.nativeEpoch || !session.selectionTicketMatches(request.semantic)) {
            selectionRestoration.finish(request.id, "identity_superseded")
            return
        }
        let installScene = scenes.input.version
        let ordinaryPaintNative = CjguiSelectionPaintNativeRestoreBox()
        var sourceBasis: ?CjguiInstalledRangeBasis = None
        if (carriesInstalledSource) {
            let (basis, armDelay) = focusRegistration.prepareOrdinaryRestoreBasis(session, request, installScene)
            sourceBasis = basis
            if (armDelay != "") { selectionRestoration.traceWait(request.id, armDelay); return }
        }
        let install = { =>
            if (request.bindingEpoch != textBinding.nativeEpoch ||
                !session.selectionTicketMatches(request.semantic)) { return false }
            if (!this.declarePresentationBeforeInstall(request)) { return false }
            let installStarted = ownerTurns.ownerPhaseStarted()
            let result = cjguiSelectionRestoreNativeInstall(nativeLifetime.sessionToken, request, installScene, sourceInstall,
                ownerTurns.budget, ordinaryPaintNative)
            ownerTurns.traceOwnerPhase("selection_native_install", installStarted)
            if (result[3]) {
                if (let Some(budget) <- ownerTurns.budget) {
                    let _ = budget.retainPreparedOwner(nativeLifetime.sessionToken + 0x8000000000000000u64)
                }
                selectionRestore.deferAttempt()
                selectionRestoration.traceWait(request.id, "owner_budget_deferred")
                return false
            }
            if (result[0] != CJGUI_INTERNAL_RENDERER_OK) {
                selectionRestoration.traceWait(request.id, "selection_install:${result[0]}")
            }
            return result[0] == CJGUI_INTERNAL_RENDERER_OK && result[1] == request.anchor16 &&
                result[2] == request.focus16 && request.bindingEpoch == textBinding.nativeEpoch &&
                session.selectionTicketMatches(request.semantic) &&
                this.stageSelectionSurface(request.nodeId, request.resourceId, request.nodeKind)
        }
        let installed = cjguiSelectionRestoreCommitInstalled(session, request, install, textSelectionTransfer)
        if (!installed) {
            let _ = textBinding.declareNative(nativeLifetime, nativeOutcome)
            textSelectionTransfer.endInstall()
            return
        }
        if (let Some(basis) <- sourceBasis) {
            if (!focusRegistration.finishOrdinaryRestoreBasis(session, basis, installScene, request.nodeId, request.resourceId)) {
                textSelectionTransfer.endInstall()
                selectionRestoration.traceWait(request.id, "installed_source_receipt_stale")
                return
            }
        }
        if (cjguiSelectionRestoreConfirmRefused(request, session)) {
            selectionRestoration.traceWait(request.id, "session_confirm:${session.lastRejectReason()}")
            let _ = textBinding.declareNative(nativeLifetime, nativeOutcome)
            textSelectionTransfer.endInstall()
            return
        }
        let publishStarted = ownerTurns.ownerPhaseStarted()
        if (sourceInstall) {
            focusPublication.recordProjectedFocus(node, rememberBookmark: false,
                installedRange: Some((request.anchor16, request.focus16)))
            if (request.bindingEpoch != textBinding.nativeEpoch) {
                textSelectionTransfer.endInstall()
                selectionRestoration.finish(request.id, "binding_changed")
                return
            }
        }
        this.publishSelectionSurface(request.nodeId, request.resourceId, request.nodeKind)
        selectionReceipts.recordOrdinaryRestorePaint(instanceToken, request, session, ordinaryPaintNative.value, ownerSelection)
        let result = (Int64(CJGUI_INTERNAL_RENDERER_OK), request.anchor16, request.focus16)
        focusPublication.recordRestoredSelection(node, result[1], result[2])
        if (request.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            textBinding.recordInstalledPresentationChoice(request.nodeId, request.resourceId, request.nodeKind,
                request.value, request.anchor16, request.focus16, session)
        }
        textPositions.invalidatePlainAffinity()
        // Linux reads the native proxy back and adopts what it actually holds, before the
        // owner publishes. The transfer platforms keep their own publication and get None.
        let readback = selectionReceipts.recordReadbackInstallation(request, session, node, installScene, instanceToken)
        if (!request.commitSourceSelection) {
            if (let Some(selected) <- ownerSelection) {
                selectionRestore.ordinaryInstallation = Some(CjguiContextMenuReturnReceipt(request.id,
                    nativeLifetime.sessionToken, textBinding.nativeEpoch, request.semantic.contextEpoch,
                    selected, request.nodeId, request.resourceId, request.nodeKind, request.value))
            }
        }
        selectionReceipts.publishOrdinaryInstallation(readback, { => request.publish() })
        ownerTurns.traceOwnerPhase("selection_publish", publishStarted)
        textSelectionTransfer.endInstall()
        selectionReceipts.restageAcceptedPreviewSelectionDecoration()
        getStdOut().writeln("CJGUI_SEL_RESTORE_DONE id=${request.id} attempts=${selectionRestore.attemptCount()} sel=${result[1]}:${result[2]}")
        getStdOut().flush()
        selectionRestoration.finish(request.id, "installed")
    }

    /// Linux installs the proxy's class from the declaration current when it runs, and the
    /// ordinary path only declared the presentation target after the install. The first
    /// installation on a new target was therefore an ordinary proxy that only the next restore
    /// reclassified, and it could never be read back as an installed selection. Declare first.
    /// A target that changes the presentation takes the next epoch, the one stagePresentationTarget
    /// then advances to; the same target keeps the current one.
    @When[os == "Linux"]
    private func declarePresentationBeforeInstall(request: CjguiPendingSelectionRestore): Bool {
        if (request.nodeKind != CJGUI_COMPOSABLE_UI_TEXT) { return true }
        let sameTarget = textBinding.presentation.nodeId == request.nodeId &&
            textBinding.presentation.resourceId == request.resourceId
        return internalRendererSetComposableOwnedTextSession(nativeLifetime.sessionToken, UInt64(request.nodeId),
            request.resourceId, UInt32(request.nodeKind),
            textBinding.nativeEpoch + (if (sameTarget) { 0u64 } else { 1u64 }), true) == CJGUI_INTERNAL_RENDERER_OK
    }

    @When[os != "Linux"]
    private func declarePresentationBeforeInstall(request: CjguiPendingSelectionRestore): Bool {
        let _ = request
        return true
    }

    private func stageSelectionSurface(nodeId: Int64, resourceId: Int64, kind: Int64): Bool {
        let phaseStarted = ownerTurns.ownerPhaseStarted()
        try {
        if (kind != CJGUI_COMPOSABLE_UI_TEXT ||
            (textBinding.presentation.nodeId == nodeId && textBinding.presentation.resourceId == resourceId)) { return true }
        return internalRendererSetComposableOwnedTextSession(nativeLifetime.sessionToken, UInt64(nodeId), resourceId,
            UInt32(kind), textBinding.nativeEpoch + 1u64, true) == CJGUI_INTERNAL_RENDERER_OK
        } finally {
            ownerTurns.traceOwnerPhase("selection_surface_stage", phaseStarted)
        }
    }

    private func publishSelectionSurface(nodeId: Int64, resourceId: Int64, kind: Int64): Unit {
        if (kind != CJGUI_COMPOSABLE_UI_TEXT) { return }
        let _ = textBinding.stagePresentationTarget(nodeId, resourceId)
        textBinding.recordPresentationScene(scenes.input.version)
        if (internalRendererInstalledRangeSupported() && textBinding.rangeDeltaDeliveryEnabled) {
            focusRegistration.preparePendingSourceHandoff()
        }
    }

    func commitAcceptedSelectionAttempt(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchor16: Int64, sourceFocus16: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, selectionTransferId!: UInt64 = 0u64, restoreRequestId!: Int64 = -1,
        proxyOnlyPaint!: Bool = false): CjguiAcceptedSelectionAttempt {
        let session = match (textBinding.session) {
            case Some(value) => value
            case None => return CjguiAcceptedSelectionAttempt(false, CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, false)
        }
        let bytes = match (session.sourceBytesForSelection16(sourceAnchor16, sourceFocus16)) {
            case Some(value) => value
            case None =>
                let restored = if (selectionTransferId != 0u64) {
                    textSelectionTransfer.abort(selectionTransferId, nativeLifetime.sessionToken, caretInput)
                } else { false }
                return CjguiAcceptedSelectionAttempt(false, CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, restored)
        }
        return this.commitAcceptedSourceSelectionAttempt(ticket, bytes[0], bytes[1], proxyStart16, proxyEnd16,
            publish, selectionTransferId: selectionTransferId, restoreRequestId: restoreRequestId,
            proxyOnlyPaint: proxyOnlyPaint)
    }

    func commitAcceptedSourceSelectionAttempt(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchorByte: Int64, sourceFocusByte: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, selectionTransferId!: UInt64 = 0u64, restoreRequestId!: Int64 = -1,
        proxyOnlyPaint!: Bool = false): CjguiAcceptedSelectionAttempt {
        let cancelSpan = ownerTurns.beginOwnerTracePhase(339u32, request: selectionTransferId)
        candidateCancellation.cancel("accepted_selection")
        ownerTurns.endOwnerTracePhase(339u32, cancelSpan, request: selectionTransferId)
        return textSelectionTransfer.commit(ticket, sourceAnchorByte, sourceFocusByte, proxyStart16, proxyEnd16,
            selectionTransferId, restoreRequestId, nativeLifetime.sessionToken, caretInput, { => textBinding.session },
            { => textSelectionTransfer.acceptedSelectionTicketRefusal(textBinding, scenes, ticket).size == 0 },
            { anchor, focus => selectionRestoration.prepareTransfer(ticket, anchor, focus) },
            { focus => textPositions.candidateForSelection(textBinding.session, ticket, focus) },
            { receipt, generation => focusRegistration.adoptExplicitSelectionBinding(ticket, receipt, generation) },
            { session, candidate => selectionReceipts.publishExplicitSelection(ticket, proxyStart16, proxyEnd16, restoreRequestId,
                session, candidate, publish, proxyOnlyPaint) },
            { => projectionRefresh.request() }, { => focusRegistration.preparePendingSourceHandoff() }, { reason => nativeOutcome.recordFailure(reason) },
            { phase, transfer => ownerTurns.beginOwnerTracePhase(phase, request: transfer) },
            { phase, started, transfer => ownerTurns.endOwnerTracePhase(phase, started, request: transfer) })
    }
}
