package cjgui

import std.env.*

/// Completes one selection restoration before later input can borrow its
/// target. The pending request stays in the same state as native attempts.
class CjguiWindowSelectionRestoreLifecycle {
    private let state: CjguiWindowSelectionRestoreState
    private let trace: CjguiWindowSelectionRestoreTrace
    private let lifetime: CjguiWindowNativeLifetime
    private let turns: CjguiWindowOwnerTurns
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let textBinding: CjguiWindowTextBinding
    private let transfer: CjguiWindowSelectionTransfer
    private let caretInput: CjguiWindowCaretInput
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let controller: CjguiComposableUiController
    private let composition: CjguiWindowComposition
    private let initialTextFocus: CjguiWindowInitialTextFocus
    private let modalReturns: CjguiWindowModalReturn
    private let layerFocus: CjguiWindowLayerFocus
    private let scenes: CjguiWindowScenePublication
    private let projectedFocus: CjguiWindowFocusState

    init(state: CjguiWindowSelectionRestoreState, trace: CjguiWindowSelectionRestoreTrace,
        lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns,
        nativeOutcome: CjguiWindowNativeOutcome, textBinding: CjguiWindowTextBinding,
        transfer: CjguiWindowSelectionTransfer, caretInput: CjguiWindowCaretInput,
        ownerHandoff: CjguiWindowOwnerHandoff, controller: CjguiComposableUiController,
        composition: CjguiWindowComposition, initialTextFocus: CjguiWindowInitialTextFocus,
        modalReturns: CjguiWindowModalReturn, layerFocus: CjguiWindowLayerFocus,
        scenes: CjguiWindowScenePublication, projectedFocus: CjguiWindowFocusState) {
        this.state = state
        this.trace = trace
        this.lifetime = lifetime
        this.turns = turns
        this.nativeOutcome = nativeOutcome
        this.textBinding = textBinding
        this.transfer = transfer
        this.caretInput = caretInput
        this.ownerHandoff = ownerHandoff
        this.controller = controller
        this.composition = composition
        this.initialTextFocus = initialTextFocus
        this.modalReturns = modalReturns
        this.layerFocus = layerFocus
        this.scenes = scenes
        this.projectedFocus = projectedFocus
    }

    func finish(id: Int64, reason: String, preserveOwnerHandoff!: Bool = false,
        preserveCaretInput!: Bool = false, preservePointerIdentity!: UInt64 = 0u64,
        preservePresentationCommit!: Bool = false): Unit {
        if (modalReturns.traceEnabled() && (id == modalReturns.restoreId() || layerFocus.modalLayerId().size > 0)) {
            cjguiCandidateTraceModalReturn("restore_ticket_finished", "request=${id} reason=${reason}",
                cjguiLiveCandidateModalTraceBasis(modalReturns, layerFocus, textBinding, lifetime, scenes, projectedFocus))
        }
        this.traceRequest("finish", reason, -1, -1, -1, id, if (preserveOwnerHandoff) { 1 } else { 0 })
        if (!preserveOwnerHandoff && reason != "installed" && ownerHandoff.current().isSome() &&
            ownerHandoff.current().getOrThrow().requestId == id) {
            ownerHandoff.retire("restore:${reason}")
        }
        if (let Some(request) <- state.pending()) {
            if (request.id == id) {
                if (!state.retireRequestInput(lifetime, transfer, caretInput,
                    request, reason, preservePointerIdentity)) {
                    this.traceWait(id, "resource_retirement_retained")
                    return
                }
                if (let Some(budget) <- turns.budget) {
                    budget.releasePreparedOwner(lifetime.sessionToken + 0x8000000000000000u64)
                }
                if (!state.settleNativeRequest(lifetime, controller, request, reason)) { return }
            }
        }
        state.recordTerminal(id, reason)
        if (!preservePresentationCommit) { composition.finishPointerPresentationRestore(id) }
        modalReturns.selectionRestoreSettled(id, reason, lifetime.sessionToken, state)
        if (initialTextFocus.ownsRequest(id)) { initialTextFocus.clear() }
        caretInput.finishAfterRestore(id, reason, preserveCaretInput, ownerHandoff)
        // A previous candidate may have retained this carrier while native
        // acknowledgement/recovery was unresolved. Retire only its matching
        // identity after that exact request actually reaches this terminal.
        if (modalReturns.outcome() != "pending") {
            if (let Some(intent) <- modalReturns.carrier()) {
                if (intent.request == id) { modalReturns.retireTerminalCarrier(intent, state) }
            }
        }
        getStdOut().writeln("CJGUI_SEL_RESTORE_END id=${id} reason=${reason}")
        getStdOut().flush()
    }

    func traceRequest(phase: String, origin: String, node: Int64,
        resource: Int64, kind: Int64, a: Int64, b: Int64): Unit {
        trace.traceRequest(ownerHandoff, state, lifetime.sessionToken, textBinding.nativeEpoch,
            phase, origin, node, resource, kind, a, b)
    }

    func traceWait(id: Int64, reason: String): Unit {
        let enabled = match (getVariable("CJGUI_TRACE_IME_PUMP")) {
            case Some(value) => value == "1"
            case None => false
        }
        if (enabled) {
            getStdOut().writeln("CJGUI_SEL_RESTORE_WAIT id=${id} attempts=${state.attemptCount()} scene=${scenes.input.version} reason=${reason} native_status=${nativeOutcome.status}")
            getStdOut().flush()
        }
    }

    func traceGate(reason: String): Unit {
        if (let Some(id) <- trace.admitGate(state, reason,
            getVariable("CJGUI_TRACE_RESTORE_DEFER") == Some("1"))) {
            let remaining = if (let Some(budget) <- turns.budget) { budget.remainingMicroseconds() } else { -1 }
            println("CJGUI_SELECTION_RESTORE_GATE id=${id} reason=${reason} scene=${scenes.input.version} " +
                "budget_us=${remaining} transfer=${state.transferId()}")
        }
    }

    func supersede(preserveOwnerHandoff!: Bool = false,
        preserveCaretInput!: Bool = false, preserveInitialTextFocusIntent!: Bool = false,
        preservePointerIdentity!: UInt64 = 0u64, preservePresentationCommit!: Bool = false): Bool {
        if (let Some(request) <- state.pending()) {
            this.finish(request.id, "superseded", preserveOwnerHandoff: preserveOwnerHandoff,
                preserveCaretInput: preserveCaretInput, preservePointerIdentity: preservePointerIdentity,
                preservePresentationCommit: preservePresentationCommit)
        } else if (!preserveInitialTextFocusIntent && initialTextFocus.hasIntent()) {
            initialTextFocus.clear()
        }
        return state.pending().isNone()
    }

    func requestProxy(nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        value: String, start16: Int64, end16: Int64, preserveInitialIntent!: Bool,
        traceOrigin!: String = "text_public"): Int64 {
        if (transfer.installInProgress() || lifetime.closeStopsNewOwnerWork()) { return -1 }
        let session = match (textBinding.session) { case Some(s) => s; case None => return -1 }
        if (!session.isBound() || start16 < 0 || end16 < start16 || end16 > cjguiUtf16Length(value)) { return -1 }
        let retained = state.reassertProxyRequest(lifetime, textBinding, ownerHandoff,
            trace, initialTextFocus, session, nodeId, resourceId, nodeKind, value,
            start16, end16, preserveInitialIntent, traceOrigin)
        if (retained >= 0) { return retained }
        if (!this.supersede(preserveInitialTextFocusIntent: preserveInitialIntent)) { return -1 }
        state.queueProxyRequest(textBinding, caretInput, ownerHandoff, session, nodeId,
            resourceId, nodeKind, value, start16, end16)
        this.armInstallGate()
        return state.latestRequestId()
    }

    func armInstallGate(): Unit {
        state.armSourceInstallGate(lifetime, textBinding, ownerHandoff, turns.budget,
            textBinding.rangeDeltaDeliveryEnabled)
    }

    func retireTerminalPresentHandoff(candidate: CjguiCandidateSelectionTransfer, reason: String): Unit {
        let transferId = candidate.context.candidate.transferId
        let handoff = match (ownerHandoff.current()) {
            case Some(value) => value
            case None => return
        }
        let projection = candidate.projection
        if (transferId == 0u64 || candidate.ownerHandoffIdentity == 0u64 || handoff.identity != candidate
            .ownerHandoffIdentity) {
            return
        }
        let session = match (textBinding.session) {
            case Some(value) => value
            case None => return
        }
        let currentChoice = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value
            case None => return
        }
        let handoffTarget = match (handoff.target) {
            case Some(value) => value
            case None => return
        }
        if (session.contextEpochValue() != handoff.context || !session.selectionTicketMatches(projection.semantic) ||
            !cjguiSameSourceChoice(currentChoice, projection.selection) ||
            !cjguiSameSourceChoice(handoffTarget, projection.selection) ||
            handoff.sourceForCandidate(projection.selection, projection.semantic, lifetime.sessionToken).isNone()) {
            return
        }
        if (let Some(proof) <- transfer.prepared()) {
            if (proof.candidate.transferId != transferId) {
                return
            }
        }
        if (state.transferId() != 0u64 && state.transferId() != transferId) {
            return
        }

        let restore = state.pending()
        if (handoff.requestId >= 0) {
            let request = match (restore) {
                case Some(value) => value
                case None => return
            }
            let sourceChoice = match (request.frozenSourceChoice) {
                case Some(value) => value
                case None => return
            }
            let requestSemantic = request.semantic
            let projectedSemantic = projection.semantic
            if (request.id != handoff.requestId || request.bindingEpoch != textBinding.nativeEpoch ||
                !session.selectionTicketMatches(requestSemantic) || requestSemantic.contextEpoch != projectedSemantic
                .contextEpoch || requestSemantic.mirrorRevision != projectedSemantic.mirrorRevision ||
                requestSemantic.contentVersion != projectedSemantic.contentVersion || requestSemantic.sourceVersion != projectedSemantic
                .sourceVersion || requestSemantic.selectionRevision != projectedSemantic.selectionRevision ||
                !cjguiSameSourceChoice(sourceChoice, projection.selection) ||
                !handoff.matchesRequestedChoice(requestSemantic, sourceChoice.anchorByte, sourceChoice.focusByte) ||
                request.nodeId != projection.targetNodeId || request.resourceId != projection.targetResourceId ||
                request.nodeKind != projection.targetNodeKind || request.value != projection.targetBody || (request
                .sourceCoordinatesAreBytes && (request.sourceAnchor16 != projection.selection.anchorByte ||
                request.sourceFocus16 != projection.selection.focusByte))) {
                return
            }
        } else {
            // A requestless handoff is terminal only when the exact candidate,
            // owner choice, and non-foreign transfer guards above all match.
            if (restore.isSome()) {
                return
            }
        }

        if (let Some(proof) <- transfer.prepared()) {
            if (proof.candidate.transferId != transferId) {
                return
            }
            session.settleReservedSelectionRevision(transfer.reservationRevision())
            transfer.clearReservationRevision()
            transfer.clearPrepared()
        }
        if (state.transferId() == transferId) {
            state.clearTransfer()
        }

        if (let Some(request) <- restore) {
            this.finish(request.id, reason)
        } else {
            ownerHandoff.retire(reason)
        }
    }
}
