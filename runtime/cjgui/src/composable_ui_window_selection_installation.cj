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
    private let activationPrefixGate: CjguiMacActivationPrefixGate
    private let scenes: CjguiWindowScenePublication
    private let pressState: CjguiWindowPressState
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let focusRegistration: CjguiWindowFocusRegistration
    private let focusNavigation: CjguiWindowFocusNavigation
    private let focusPublication: CjguiWindowFocusPublication
    private let projectedFocus: CjguiWindowFocusState
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let caretInput: CjguiWindowCaretInput
    private let scrollState: CjguiWindowScrollState
    private let installedSource: CjguiWindowInstalledSource
    private let selectionPaintState: CjguiWindowSelectionPaintState
    private let textPositions: CjguiWindowTextPositions
    private let instanceToken: Int64

    init(selectionRestoration: CjguiWindowSelectionRestoreLifecycle, selectionRestore: CjguiWindowSelectionRestoreState,
        selectionReceipts: CjguiWindowSelectionReceipts, textSelectionTransfer: CjguiWindowSelectionTransfer,
        textBinding: CjguiWindowTextBinding, nativeLifetime: CjguiWindowNativeLifetime,
        nativeOutcome: CjguiWindowNativeOutcome, ownerTurns: CjguiWindowOwnerTurns,
        activationPrefixGate: CjguiMacActivationPrefixGate, scenes: CjguiWindowScenePublication,
        pressState: CjguiWindowPressState, acceptedSemanticBindings: CjguiWindowSemanticBindings,
        focusRegistration: CjguiWindowFocusRegistration, focusNavigation: CjguiWindowFocusNavigation,
        focusPublication: CjguiWindowFocusPublication, projectedFocus: CjguiWindowFocusState,
        projectionRefresh: CjguiWindowProjectionRefresh, projectionRevisions: CjguiWindowProjectionRevisions,
        candidateCancellation: CjguiWindowCandidateCancellation, caretInput: CjguiWindowCaretInput,
        scrollState: CjguiWindowScrollState, installedSource: CjguiWindowInstalledSource,
        selectionPaintState: CjguiWindowSelectionPaintState, textPositions: CjguiWindowTextPositions,
        instanceToken: Int64) {
        this.selectionRestoration = selectionRestoration
        this.selectionRestore = selectionRestore
        this.selectionReceipts = selectionReceipts
        this.textSelectionTransfer = textSelectionTransfer
        this.textBinding = textBinding
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.ownerTurns = ownerTurns
        this.activationPrefixGate = activationPrefixGate
        this.scenes = scenes
        this.pressState = pressState
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.focusRegistration = focusRegistration
        this.focusNavigation = focusNavigation
        this.focusPublication = focusPublication
        this.projectedFocus = projectedFocus
        this.projectionRefresh = projectionRefresh
        this.projectionRevisions = projectionRevisions
        this.candidateCancellation = candidateCancellation
        this.caretInput = caretInput
        this.scrollState = scrollState
        this.installedSource = installedSource
        this.selectionPaintState = selectionPaintState
        this.textPositions = textPositions
        this.instanceToken = instanceToken
    }

    func pumpPendingSelectionRestore(): Unit {
        selectionRestoration.pump(this, activationPrefixGate, pressState, acceptedSemanticBindings,
            projectionRevisions, projectionRefresh)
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
        if (sourceInstall && scrollState.revealAcceptedNodeIfNeeded(scenes.input, request.nodeId)) {
            projectionRefresh.request()
            return
        }
        candidateCancellation.cancel("selection_install")
        selectionRestore.recordAttempt()
        if (!sourceInstall && !focusNavigation.focusAcceptedNodeById(request.nodeId, ownerTurns, candidateCancellation,
            scrollState, acceptedSemanticBindings, projectionRefresh)) {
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
            sourceBasis = installedSource.basisForRestore(nativeLifetime.sessionToken, session, request.id, installScene,
                instanceToken, textBinding.nativeEpoch)
            let armDelay = cjguiSelectionRestoreArmBasis(sourceBasis, nativeLifetime.sessionToken, request, installScene)
            if (armDelay != "") { selectionRestoration.traceWait(request.id, armDelay); return }
        }
        let install = { =>
            if (request.bindingEpoch != textBinding.nativeEpoch ||
                !session.selectionTicketMatches(request.semantic)) { return false }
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
            if (!focusRegistration.finishInstalledRangeBasis(session, basis, installScene, request.nodeId, request.resourceId)) {
                internalRendererCancelInstalledRange(nativeLifetime.sessionToken, basis.nonce)
                installedSource.discardRestoreBasis()
                textSelectionTransfer.endInstall()
                selectionRestoration.traceWait(request.id, "installed_source_receipt_stale")
                return
            }
            installedSource.clearRestoreCandidate()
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
        if (!selectionPaintState.freezeOrdinaryRestore(nativeLifetime, scenes, textBinding, instanceToken,
            request, session, ordinaryPaintNative.value, ownerSelection) &&
            internalRendererSupportsStagedPreviewSelectionPaint() && request.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            selectionPaintState.invalidateOrdinaryRestore(nativeLifetime)
        }
        let result = (Int64(CJGUI_INTERNAL_RENDERER_OK), request.anchor16, request.focus16)
        projectedFocus.recordSelection(result[1], result[2])
        focusPublication.refreshPageFocusBookmark(node)
        focusPublication.recordInteraction()
        textPositions.invalidatePlainAffinity()
        request.publish()
        ownerTurns.traceOwnerPhase("selection_publish", publishStarted)
        textSelectionTransfer.endInstall()
        selectionReceipts.restageAcceptedPreviewSelectionDecoration()
        getStdOut().writeln("CJGUI_SEL_RESTORE_DONE id=${request.id} attempts=${selectionRestore.attemptCount()} sel=${result[1]}:${result[2]}")
        getStdOut().flush()
        selectionRestoration.finish(request.id, "installed")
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
            { receipt, generation => this.adoptExplicitSelectionBinding(ticket, receipt, generation) },
            { session, candidate => selectionReceipts.publishExplicitSelection(ticket, proxyStart16, proxyEnd16, restoreRequestId,
                session, candidate, publish, proxyOnlyPaint) },
            { => projectionRefresh.request() }, { => focusRegistration.preparePendingSourceHandoff() }, { reason => nativeOutcome.recordFailure(reason) },
            { phase, transfer => ownerTurns.beginOwnerTracePhase(phase, request: transfer) },
            { phase, started, transfer => ownerTurns.endOwnerTracePhase(phase, started, request: transfer) })
    }

    private func adoptExplicitSelectionBinding(ticket: CjguiAcceptedSelectionTicket,
        receipt: CjguiInternalSelectionTransferReceipt, rendererGeneration: UInt64): Unit {
        // An installed source proxy stays on the owned MULTILINE surface.
        let presentation = if (ticket.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            CjguiPresentationTextSurface(ticket.nodeId, ticket.resourceId, ticket.sceneVersion)
        } else { CjguiPresentationTextSurface.absent() }
        textBinding.adoptSelectionReceipt(receipt.bindingEpoch, presentation)
        installedSource.adoptGeneration(rendererGeneration)
    }
}
