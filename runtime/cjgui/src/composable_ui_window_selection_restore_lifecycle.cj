package cjgui

import std.env.*
import std.collection.*

// The accepted modal keeps input through its closing candidate. A passive
// background caret has no right to acquire the modal's actual text proxy.
func cjguiDeferPassiveSelectionForModal(activeModalId: String, focus: CjguiWindowFocusState,
    accepted: CjguiComposableUiScene, target: CjguiComposableUiLayoutNode, ownerTransferActive: Bool): Bool {
    if (ownerTransferActive || activeModalId.isEmpty() || target.nodeId < 0 || target.inputScopeId == activeModalId) {
        return false
    }
    let focused = accepted.nodeForId(focus.nodeId)
    return focused.nodeId == focus.nodeId && focused.resourceId == focus.resourceId &&
        focused.nodeKind == focus.nodeKind && focused.inputScopeId == activeModalId && focused.canReceiveFocus()
}

/// Admits, advances and settles selection restorations before later input
/// can borrow their target. One state owns the request and native attempt debt.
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
    private let instanceToken: Int64
    private let pointerInput: CjguiWindowPointerInput
    private let candidateObserver: CjguiWindowCandidateObserver
    private let counters: CjguiWindowTextSessionCounters
    private let focusRegistration: CjguiWindowFocusRegistration
    private let completionPublication: CjguiSelectionCompletionPublication
    // The text editor a layer last opened onto, and the newest request id
    // when it opened: requests signed up to there predate that editor.
    private var openedLayerEditorNode: Int64 = -1
    private var openedLayerRequestWatermark: Int64 = -1

    init(state: CjguiWindowSelectionRestoreState, trace: CjguiWindowSelectionRestoreTrace,
        lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns,
        nativeOutcome: CjguiWindowNativeOutcome, textBinding: CjguiWindowTextBinding,
        transfer: CjguiWindowSelectionTransfer, caretInput: CjguiWindowCaretInput,
        ownerHandoff: CjguiWindowOwnerHandoff, controller: CjguiComposableUiController,
        composition: CjguiWindowComposition, initialTextFocus: CjguiWindowInitialTextFocus,
        modalReturns: CjguiWindowModalReturn, layerFocus: CjguiWindowLayerFocus,
        scenes: CjguiWindowScenePublication, projectedFocus: CjguiWindowFocusState,
        instanceToken: Int64, pointerInput: CjguiWindowPointerInput, candidateObserver: CjguiWindowCandidateObserver,
        counters: CjguiWindowTextSessionCounters, focusRegistration: CjguiWindowFocusRegistration,
        completionPublication: CjguiSelectionCompletionPublication) {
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
        this.instanceToken = instanceToken
        this.pointerInput = pointerInput
        this.candidateObserver = candidateObserver
        this.counters = counters
        this.focusRegistration = focusRegistration
        this.completionPublication = completionPublication
    }

    func traceFirstSourceStale(status: Int32, stage: String, reason: String,
        preparation: CjguiWindowPreparationState): Unit {
        trace.observeFirstStale(status, stage, reason, state.pending(), lifetime.sessionToken,
            scenes.input.version, textBinding.nativeEpoch, state.transferId(), preparation.nativeCandidate())
    }

    func candidateOwnsInput(candidate: CjguiComposableUiPreparedCandidate): Bool {
        return candidate.modalReturn.isSome() || modalReturns.carrier().isSome() ||
            candidate.selectionTransfer.isSome() || candidate.selectionObservation.isSome() ||
            state.pending().isSome() || ownerHandoff.current().isSome() || pointerInput.activeTextCapture().isSome()
    }

    func traceModalReturn(stage: String, details: String): Unit {
        cjguiCandidateTraceModalReturn(stage, details,
            cjguiLiveCandidateModalTraceBasis(modalReturns, layerFocus, textBinding, lifetime, scenes, projectedFocus))
    }

    func retryTransferRecoveryBeforeInput(): Bool {
        return transfer.retryRecovery(lifetime.sessionToken, textBinding.session, state, caretInput)
    }

    func terminateFailedInputModalExit(): Unit {
        modalReturns.terminateExit("modal_exit_dispatch_exception", lifetime.sessionToken)
    }

    func traceConsumedModalInput(nativeEvent: InternalRendererPumpResult): Unit {
        this.traceModalReturn("pump_event",
            "kind=${nativeEvent.eventKind} node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
            "event_scene=${nativeEvent.projectionVersion} captured_binding=${nativeEvent.bindingEpoch} " +
            "range=${nativeEvent.selectionStart}:${nativeEvent.selectionEnd} installed=${nativeEvent.installedRangeOwned}")
    }

    func finishInlineDismissalReturnFromReceipt(value: CjguiInstalledSelectionCompletion,
        commandDeclarationsReady: Bool): Unit {
        modalReturns.finishInlineRestore(value, commandDeclarationsReady, lifetime.sessionToken,
            { completion => completionPublication.isCurrentCompletion(completion, textBinding, lifetime, transfer) },
            { stage, detail => this.traceModalReturn(stage, detail) })
    }

    func completePointerPresentationRestoreIfCurrent(value: CjguiInstalledSelectionCompletion): Unit {
        if (completionPublication.isCurrentCompletion(value, textBinding, lifetime, transfer)) {
            composition.completePointerPresentationRestore(value)
        }
    }

    func abortCandidateTransfer(id: UInt64): Bool { return transfer.abort(id, lifetime.sessionToken, caretInput) }

    func traceModalCandidate(stage: String, root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene): Unit {
        cjguiCandidateTraceModalCandidate(stage, root, scene,
            cjguiLiveCandidateModalTraceBasis(modalReturns, layerFocus, textBinding, lifetime, scenes, projectedFocus))
    }

    func terminateModalCandidate(intent: CjguiCandidateModalReturn, reason: String): Unit {
        modalReturns.terminateCandidate(intent, reason, lifetime.sessionToken, state, this, nativeOutcome)
    }

    func freezeAcceptedSelection(nodeId: Int64): ?CjguiAcceptedSelectionTicket {
        return transfer.freezeAcceptedSelection(textBinding, scenes, nodeId)
    }

    /// Coordinate the owned mirror and selection with the closing candidate's
    /// published body BEFORE any candidate basis is frozen. The source adapter
    /// owns the replacement policy (a generated field's external whole-value
    /// write moves its choice to the end); the framework adopts the exact
    /// body that candidate publishes. No owner write happens here.
    func coordinateOwnedModalReturnSelection(root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene): Unit {
        this.traceModalCandidate("coordinate_begin", root, scene)
        if (layerFocus.modalLayerId().size == 0 || cjguiTopModalFocusLayer(root).isSome() || layerFocus.restoreNodeId() < 0) { return }
        let session = match (textBinding.session) { case Some(value) => value; case None => return }
        if (!session.isBound() || session.hasComposition() || session.awaitingCalibration()) { return }
        let target = scene.nodeForId(layerFocus.restoreNodeId())
        if (target.nodeId != textBinding.surface.nodeId || target.resourceId != textBinding.surface.resourceId ||
            target.nodeKind != textBinding.surface.nodeKind) { return }
        let _ = session.refreshMirrorForAcceptedScene(target.value)
        if (modalReturns.traceEnabled()) { this.traceModalReturn("coordinate_end", "target=${target.nodeId}") }
    }

    func prepareCandidateSelection(candidate: CjguiComposableUiPreparedCandidate,
        candidateSelectionState: CjguiWindowCandidateSelectionState, selectionReceipts: CjguiWindowSelectionReceipts,
        submission: CjguiWindowSelectionSubmission): Int64 {
        var openingModalId = ""
        if (let Some(layer) <- candidate.modalReturn) {
            if (layer.focusMode == 4u64) {
                // Closing proves only scope removal. Installing a second
                // selection here would change the old binding and bypass the
                // independently mapped owner's completion.
                return 1
            }
            if (layer.opensInlineLayer && layer.focusMode == 3u64) {
                // This accepted scene has one input recipient. Installing the
                // body as well would make its receipt stale when the new
                // inline text field acquires the actual responder. Leave any
                // previous owner handoff to actual focus/transaction settlement.
                if (modalReturns.traceEnabled()) {
                    this.traceModalReturn("inline_focus_arbitrated",
                        "candidate=${candidate.paintScene.version} target=${layer.target.nodeId}")
                }
                return 1
            }
            if (layer.focusMode == 3u64) {
                if (let Some(modal) <- cjguiTopModalFocusLayer(candidate.root)) {
                    if (layer.target.inputScopeId == modal.layerId() && !layerFocus.hasAcceptedLayer(modal.layerId())) {
                        openingModalId = modal.layerId()
                    }
                }
            }
        }
        let activeModalId = layerFocus.modalLayerId()
        if (!activeModalId.isEmpty() || !openingModalId.isEmpty()) {
            if (let Some(declaration) <- candidate.candidateSelection) {
                if (let Some(projected) <- declaration.projection) {
                    let target = candidate.paintScene.nodeForId(projected.targetNodeId)
                    let ownerTransferActive = ownerHandoff.current().isSome() || candidate.selectionTransfer.isSome()
                    // Opening and updating have the same constraint: a passive
                    // document caret must not compete with the modal's input.
                    let opensAwayFromTarget = !openingModalId.isEmpty() && target.inputScopeId != openingModalId
                    if (target.nodeId >= 0 && target.resourceId == projected.targetResourceId &&
                        target.nodeKind == projected.targetNodeKind && !ownerTransferActive &&
                        (opensAwayFromTarget ||
                         cjguiDeferPassiveSelectionForModal(activeModalId, projectedFocus, scenes.input, target, false))) {
                        this.traceModalReturn("passive_selection_deferred",
                            "candidate=${candidate.paintScene.version} target=${target.nodeId}")
                        return 1
                    }
                }
            }
        }
        return transfer.prepareCandidateSelection(candidate, ownerHandoff, caretInput, textBinding,
            candidateSelectionState, selectionReceipts, submission, candidateObserver, nativeOutcome, lifetime, turns)
    }

    func cancelCandidateModal(intent: CjguiCandidateModalReturn, reason: String, nativeCancelled: Bool,
        focusRegistration: CjguiWindowFocusRegistration): Unit {
        if (!(reason == "accepted_input" && nativeCancelled &&
            modalReturns.candidateIsCurrent(intent, focusRegistration.installedSourceFacts(), layerFocus))) {
            this.terminateModalCandidate(intent, "candidate_cancelled_${reason}")
        }
    }

    func finish(id: Int64, reason: String, preserveOwnerHandoff!: Bool = false,
        preserveCaretInput!: Bool = false, preservePointerIdentity!: UInt64 = 0u64,
        preservePresentationCommit!: Bool = false): Unit {
        if (modalReturns.traceEnabled() && (id == modalReturns.restoreId() || layerFocus.modalLayerId().size > 0)) {
            this.traceModalReturn("restore_ticket_finished", "request=${id} reason=${reason}")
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


    func canReuseCapturedSourceSelection(ticket: CjguiAcceptedSelectionTicket): Bool {
        return !transfer.installInProgress() && state.pending().isNone() && transfer.prepared().isNone() &&
            ownerHandoff.current().isNone() && caretInput.prefix().isNone() && !initialTextFocus.hasIntent() &&
            ticket.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && this.acceptedSelectionTicketMatches(ticket)
    }

    func acceptedSelectionTicketMatches(ticket: CjguiAcceptedSelectionTicket): Bool {
        return transfer.acceptedSelectionTicketRefusal(textBinding, scenes, ticket).size == 0
    }

    func pendingCaretSourceChoiceMatches(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchorByte: Int64, sourceFocusByte: Int64): Bool {
        return cjguiPendingCaretSourceChoiceMatches(ticket, sourceAnchorByte, sourceFocusByte, caretInput,
            state, textBinding.session)
    }

    func retireModalForWindowClose(): Unit {
        if (let Some(intent) <- modalReturns.carrier()) {
            this.terminateModalCandidate(intent, "window_closed")
        }
        modalReturns.clearBookmarks()
    }

    func finishPendingForWindowClose(): Bool {
        if (let Some(request) <- state.pending()) {
            this.finish(request.id, "window_closed")
            return state.pending().isNone()
        }
        return true
    }

    func pendingId(): Int64 {
        return match (state.pending()) {
            case Some(request) => request.id
            case None => -1
        }
    }

    func ordinaryInstallationFor(requestId: Int64): ?CjguiContextMenuReturnReceipt {
        return match (state.ordinaryInstallation) {
            case Some(value) where value.requestId == requestId => Some(value)
            case _ => None
        }
    }

    func stateForRequest(requestId: Int64): String {
        return state.state(requestId)
    }

    func cancelForAuthorFocus(requestId: Int64): Bool {
        if (requestId < 0 || this.pendingId() != requestId) { return false }
        this.finish(requestId, "human_selection_superseded")
        return this.pendingId() != requestId
    }

    func requestMapped(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchor16: Int64, sourceFocus16: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, sourceCoordinatesAreBytes!: Bool = false, proxyOnlyPaint!: Bool = false,
        foregroundOnly!: Bool = false, retainedInputSequence!: UInt64 = 0u64,
        completesInlineDismissal!: Bool = false): Int64 {
        var refusal = ""
        if (transfer.installInProgress()) { refusal = "selection_commit_active" }
        else if (lifetime.closeStopsNewOwnerWork()) { refusal = "owner_closing" }
        else { refusal = transfer.acceptedSelectionTicketRefusal(textBinding, scenes, ticket) }
        if (refusal.size == 0 && (proxyStart16 < 0 || proxyEnd16 < proxyStart16 ||
            proxyEnd16 > cjguiUtf16Length(ticket.value))) { refusal = "proxy_range" }
        if (refusal.size > 0) {
            candidateObserver.recordCandidateLifecycle("selection_restore_admission", refusal, failure: true)
            cjguiTraceCaretInputSettlement("CJGUI_SEL_RESTORE_REFUSED reason=${refusal} " +
                "node=${ticket.nodeId} scene=${ticket.sceneVersion}:${scenes.input.version} " +
                "binding=${ticket.bindingEpoch}:${textBinding.nativeEpoch} " +
                "context=${ticket.semantic.contextEpoch} mirror=${ticket.semantic.mirrorRevision} " +
                "version=${ticket.semantic.contentVersion} selection=${ticket.semantic.selectionRevision}")
            return -1
        }
        let retainedCaret = retainedInputSequence != 0u64
        if (retainedCaret && !caretInput.retainedVisualRequestMatches(retainedInputSequence, ticket)) {
            candidateObserver.recordCandidateLifecycle("selection_restore_admission", "retained_caret_identity", failure: true)
            return -1
        }
        if (completesInlineDismissal && sourceCoordinatesAreBytes) {
            if (let Some(returning) <- modalReturns.matchingInlineRestore(ticket, sourceAnchor16, sourceFocus16,
                focusRegistration.installedSourceFacts())) {
                // Installing against the still-open scene would cancel the
                // closing candidate. The caller retains its source choice and
                // maps it again after the native closing receipt.
                if (modalReturns.inlineAwaitingClose(returning, focusRegistration.installedSourceFacts(), layerFocus, projectedFocus.nodeId)) {
                    if (modalReturns.traceEnabled()) {
                        this.traceModalReturn("inline_owned_restore_waits_for_close",
                            "interaction=${returning.interaction} carrier=${returning.carrier} " +
                            "source=${sourceAnchor16}:${sourceFocus16}")
                    }
                    return -1
                }
            }
        }
        ownerHandoff.validate()
        let session = textBinding.session.getOrThrow()
        let _ = caretInput.recordAppliedEdit(ownerHandoff, candidateObserver, counters)
        if (sourceAnchor16 < 0 || sourceFocus16 < 0 || (!sourceCoordinatesAreBytes &&
            (sourceAnchor16 > cjguiUtf16Length(session.mirrorText()) ||
             sourceFocus16 > cjguiUtf16Length(session.mirrorText())))) {
            candidateObserver.recordCandidateLifecycle("selection_restore_admission", "source_range", failure: true)
            cjguiTraceCaretInputSettlement("CJGUI_SEL_RESTORE_REFUSED reason=source_range node=${ticket.nodeId}")
            return -1
        }
        // An unmapped source restore and its accepted SourceMap restore may
        // describe the very same sealed owner choice. Retire only the former
        // geometry request, carrying the original producer barrier forward.
        let sameChoice = if (sourceCoordinatesAreBytes && ownerHandoff.current().isSome() &&
            state.pending().isSome()) {
            let handoff = ownerHandoff.current().getOrThrow()
            let prior = state.pending().getOrThrow()
            handoff.requestId == prior.id && session.selectionTicketMatches(prior.semantic) &&
                handoff.matchesRequestedChoice(ticket.semantic, sourceAnchor16, sourceFocus16)
        } else { false }
        let sameCaretChoice = sourceCoordinatesAreBytes &&
            cjguiPendingCaretSourceChoiceMatches(ticket, sourceAnchor16, sourceFocus16, caretInput, state, textBinding.session)
        let frozenChoice = if (sameCaretChoice) {
            state.pending().getOrThrow().frozenSourceChoice
        } else { session.sourceSelectionSnapshot() }
        let presentationRestore: ?CjguiPointerPresentationCommit = if (sourceCoordinatesAreBytes) {
            composition.pointerPresentationRestoreFor(ticket, frozenChoice, sourceAnchor16, sourceFocus16)
        } else { None }
        let pointerDispatch = pointerInput.freezeMacTextRestoreDispatch(ticket, frozenChoice,
            sourceAnchor16, sourceFocus16, sourceCoordinatesAreBytes)
        let preservedPointerIdentity = match (pointerDispatch) {
            case Some(value) => value.nativeIdentity
            case None => 0u64
        }
        let priorId = this.pendingId()
        if (!this.supersede(preserveOwnerHandoff: sameChoice,
            preserveCaretInput: sameCaretChoice || retainedCaret, preservePointerIdentity: preservedPointerIdentity,
            preservePresentationCommit: presentationRestore.isSome())) {
            candidateObserver.recordCandidateLifecycle("selection_restore_admission", "predecessor_settlement", failure: true)
            cjguiTraceCaretInputSettlement("CJGUI_SEL_RESTORE_REFUSED reason=predecessor_settlement " +
                "node=${ticket.nodeId} request=${priorId}")
            return -1
        }
        let restoreId = state.allocateRequestId()
        state.start(CjguiPendingSelectionRestore(restoreId,
            ticket.bindingEpoch, ticket.semantic, ticket.nodeId, ticket.resourceId, ticket.nodeKind,
            ticket.value, proxyStart16, proxyEnd16, sourceAnchor16, sourceFocus16, true, publish,
            sourceCoordinatesAreBytes: sourceCoordinatesAreBytes,
            targetCaptureRevision: cjguiPointerCaptureVersion(controller, scenes.input.nodeForId(ticket.nodeId)),
            proxyOnlyPaint: proxyOnlyPaint, frozenSourceChoice: frozenChoice, foregroundOnly: foregroundOnly,
            pointerDispatch: pointerDispatch, caretInputSequence: if ((caretInput.isDispatching() || caretInput.editApplied() || retainedCaret) && caretInput.prefix().isSome()) {
                caretInput.prefix().getOrThrow().sequence
            } else { 0u64 }))
        if (let Some(commit) <- presentationRestore) {
            composition.bindPointerPresentationRestore(commit, restoreId, ticket)
            // An already published install must carry this same request id.
            if (let Some(current) <- completionPublication.installedSelectionCompletion(textBinding, lifetime, transfer)) {
                composition.completePointerPresentationRestore(current)
            }
        }
        if (completesInlineDismissal && sourceCoordinatesAreBytes) {
            modalReturns.bindClosedInlineRestore(ticket, sourceAnchor16, sourceFocus16, focusRegistration.installedSourceFacts(),
                state.latestRequestId())
        }
        if ((caretInput.isDispatching() || caretInput.editApplied() || retainedCaret) && caretInput.prefix().isSome()) {
            caretInput.associateRestore(state.latestRequestId())
        }
        if (sameCaretChoice) {
            cjguiTraceCaretInputSettlement("CJGUI_SEL_RESTORE_REMAP before=${priorId} " +
                "after=${state.latestRequestId()} sequence=${caretInput.prefix().getOrThrow().sequence} " +
                "owner_reapplied=false source=${sourceAnchor16}:${sourceFocus16}")
        }
        ownerHandoff.associateRestore(ticket.semantic, state.latestRequestId())
        getStdOut().writeln("CJGUI_SEL_RESTORE_REQ id=${state.latestRequestId()} epoch=${ticket.bindingEpoch} node=${ticket.nodeId} sel=${proxyStart16}:${proxyEnd16} mapped=true")
        getStdOut().flush()
        this.armInstallGate()
        return state.latestRequestId()
    }

    func enqueueOwned(preserveInitialIntent: Bool, traceOrigin!: String = "owned_public"): Int64 {
        let session = match (textBinding.session) { case Some(s) => s; case None => return -1 }
        if (!session.isBound() || session.hasComposition() || session.awaitingCalibration()) { return -1 }
        // A session that still mirrors an older owner version cannot sign a
        // restore for the current scene. Only the accepted-scene refresh may
        // adopt newer bytes; until then this is a named failure, not a pass.
        let snapshot = session.mirrorSnapshot()
        if (!snapshot.prepared || snapshot.contentVersion != snapshot.sourceVersion) { return -1 }
        // Pull the owner's current source choice before checking its bounded
        // projection. The coordinate proof remains required for this mirror.
        let (a, b) = session.selection16()
        if (!session.selectionCoordinatesMatchMirror()) { return -1 }
        return this.requestProxy(textBinding.surface.nodeId, textBinding.surface.resourceId,
            textBinding.surface.nodeKind, session.mirrorText(), a, b,
            preserveInitialIntent: preserveInitialIntent, traceOrigin: traceOrigin)
    }

    func initialWindowIsEligible(): Bool {
        if (let Some(eligible) <- initialTextFocus.fixtureEligibility()) { return eligible }
        let number = lifetime.windowNumber()
        if (number <= 0 || !CjguiComposableUiPlatformFacts.windowVisible(number) ||
            CjguiComposableUiPlatformFacts.windowMinimized(number)) { return false }
        let activation = match (cjguiWindowActivationState(lifetime.sessionToken)) { case Some(value) => value; case None => return false }
        return activation[0] && activation[1] && activation[2]
    }

    func pumpInitialFocus(): Unit {
        if (!initialTextFocus.canQueue() || !lifetime.isOpen || lifetime.closeStopsNewOwnerWork()) { return }
        let session = match (initialTextFocus.sessionForIntent(textBinding.session)) {
            case Some(bound) => bound
            case None =>
                initialTextFocus.clear()
                return
        }
        if (projectedFocus.nodeId > 0 && (projectedFocus.nodeId != textBinding.surface.nodeId ||
            projectedFocus.resourceId != textBinding.surface.resourceId || projectedFocus.nodeKind != textBinding.surface.nodeKind)) {
            initialTextFocus.clear()
            return
        }
        if (scenes.input.version <= 0 || !this.initialWindowIsEligible() ||
            !cjguiInitialTextFocusNodeEligible(scenes.input, session, textBinding.surface.nodeId,
                textBinding.surface.resourceId, textBinding.surface.nodeKind)) { return }
        let requestId = this.enqueueOwned(true)
        if (requestId >= 0) {
            initialTextFocus.recordQueuedRequest(requestId)
            getStdOut().writeln("CJGUI_FIRST_FOCUS_INTENT phase=restore_queued id=${requestId} scene=${scenes.input.version}")
            getStdOut().flush()
        }
    }

    func abortTransfer(transferId: UInt64): Bool {
        return transfer.abort(transferId, lifetime.sessionToken, caretInput)
    }

    func prepareTransfer(ticket: CjguiAcceptedSelectionTicket, targetAnchor16: Int64,
        targetFocus16: Int64): ?UInt64 {
        nativeOutcome.recordStatus(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        nativeOutcome.recordFailure("selection_transfer_entry")
        ownerHandoff.validate()
        if (ownerHandoff.current().isSome() && ownerHandoff.current().getOrThrow().target.isNone()) {
            return transfer.refusePreparation("owner_handoff_unsealed", CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                textBinding.nativeEpoch, caretInput)
        }
        if (state.pending().isSome() && !this.supersede()) {
            return transfer.refusePreparation("pending_restore_retirement", CJGUI_INTERNAL_RENDERER_PRESENT_PENDING,
                textBinding.nativeEpoch, caretInput)
        }
        return transfer.prepare(ticket, targetAnchor16, targetFocus16, lifetime, instanceToken, textBinding, scenes,
            state, caretInput, pointerInput, ownerHandoff, nativeOutcome)
    }

    /// Advance the original mapped or owned-source request across native B
    /// preparation, one owner reservation and terminal acknowledgement.
    /// Only the already validated accepted choice is committed by the window.
    func advanceMapped(request: CjguiPendingSelectionRestore, session: CjguiTextSession,
        ownerSelection: ?CjguiSourceSelectionSnapshot,
        install: (CjguiAcceptedSelectionTicket, Int64, Int64, Bool, UInt64) -> CjguiAcceptedSelectionAttempt,
        registerAcceptedSource: (Int64, Int64) -> Unit): Bool {
        let facts = focusRegistration.installedSourceFacts()
        // The captured preparation keeps this budget. Admission and later
        // terminal settlement still consult the current turn at their own gates.
        let ownerTurnBudget = turns.budget
        let sessionToken = facts.session
        let restoresOwnedSource = !request.commitSourceSelection &&
            request.nodeId == facts.sourceNode && request.resourceId == facts.sourceResource &&
            request.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
        if ((request.commitSourceSelection || restoresOwnedSource) && ownerSelection.isSome() &&
            internalRendererInstalledRangeSupported() && facts.deliversDelta) {
            let selected = ownerSelection.getOrThrow()
            if (restoresOwnedSource && (selected.version != request.semantic.contentVersion ||
                selected.revision != request.semantic.selectionRevision ||
                selected.anchorByte < 0 || selected.focusByte < 0)) {
                this.finish(request.id, "identity_superseded")
                return true
            }
            let sourceAnchor = if (restoresOwnedSource) { selected.anchorByte } else { request.sourceAnchor16 }
            let sourceFocus = if (restoresOwnedSource) { selected.focusByte } else { request.sourceFocus16 }
            let sourceBytes = restoresOwnedSource || request.sourceCoordinatesAreBytes
            if (let Some(proof) <- transfer.prepared()) {
                if (state.transferId() == proof.candidate.transferId &&
                    proof.candidate.targetSceneVersion != UInt64(scenes.input.version)) {
                    // Only the private resource has expired. Keep the original
                    // source ticket and completion callback while retiring it;
                    // A is restored before input is reopened. Replay may admit
                    // a new owner choice, so the next turn rechecks all facts.
                    retirePreparation(proof.candidate.transferId, "preparation_scene_rebase_retained",
                        sessionToken, ownerTurnBudget, request.id)
                    return true
                }
            }
            state.observeAttemptScene(scenes.input.version)
            if (state.attemptLimitReached()) {
                // A failed install must not gate input forever. Retaining the request past its attempt
                // budget livelocked the window: `needsNativeSelectionRestore()` stayed true, so every
                // selection intent was refused (`pendingNative`) and `preparePendingSourceHandoff`
                // refused, so no keystroke could be claimed -- and because no input landed the scene
                // version never advanced, so the counter could never reset. Measured: 1466 consecutive
                // `source_attempt_limit_retained` traces at one scene version, with every following
                // human keystroke refused as `installed_range_sideband_invalid`.
                // Retire it BY NAME only. Arming a handoff candidate here does NOT obtain an install
                // credential -- in the presentation branch that same call is refused by its own pending
                // gate, and arming one at this point BLOCKED INPUT entirely (measured: the mode button
                // stopped activating while body clicks still worked). A credential must come from the
                // real install, never from a retirement.
                this.finish(request.id, "attempt_limit_exhausted")
                return true
            }
            if (!turns.ownerBudgetAdmits(8000, "selection_install")) {
                this.traceGate("selection_budget"); return true
            }
            let ticket = CjguiAcceptedSelectionTicket(request.bindingEpoch, request.semantic,
                scenes.input.version, request.nodeId, request.resourceId, request.nodeKind, request.value)
            if (internalRendererSelectionTransferSupported()) {
                if (state.transferId() == 0u64) {
                    // Temporarily detach this same request, so the capture
                    // entry cannot mistake it for a newer competing choice.
                    state.suspendForNativeCapture()
                    let start = if (sourceAnchor <= sourceFocus) { request.anchor16 } else { request.focus16 }
                    let end = if (sourceAnchor <= sourceFocus) { request.focus16 } else { request.anchor16 }
                    let captured = pointerInput.withSelectionRestorePointer(request.pointerDispatch, { =>
                        this.prepareTransfer(ticket, start, end)
                    })
                    state.resumeAfterNativeCapture(request, captured)
                    if (captured.isNone()) {
                        // Only the exact retained capsule's retirement can
                        // make this refusal progress without another choice.
                        // A stale capture/bind has no such dependency: retire
                        // this original once and export its complete suffix.
                        let (nativeStatus, nativeFailure) = (nativeOutcome.status, nativeOutcome.failure)
                        if (nativeStatus == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING &&
                            transfer.retirementId() != 0u64) {
                            this.traceWait(request.id, "capsule_retirement_retained")
                            return true
                        }
                        let reason = "source_preparation_rejected:${nativeFailure}:${nativeStatus}"
                        let originalSequence = if (caretInput.restoreRequestId() == request.id && caretInput.prefix().isSome()) {
                            caretInput.prefix().getOrThrow().sequence
                        } else { 0u64 }
                        this.finish(request.id, reason)
                        if (originalSequence != 0u64) {
                            let _ = caretInput.settleVisual(originalSequence, CjguiVisualInputIntentOutcome.Aborted,
                                None, -1.0, ownerHandoff)
                            let _ = caretInput.collectRecovery()
                        }
                        return true
                    }
                }
                let nativeState = internalRendererSelectionTransferState(sessionToken, state.transferId())
                if (nativeState[0] != CJGUI_INTERNAL_RENDERER_OK || nativeState[1] != CJGUI_SELECTION_TRANSFER_PENDING) {
                    this.finish(request.id, "input_superseded")
                    return true
                }
                let sharedDeadline = match (ownerTurnBudget) {
                    case Some(budget) => budget.deadlineNs()
                    case None => 0u64
                }
                let now = unsafe { cjgui_internal_renderer_owner_clock_ns() }
                let deadline = if (sharedDeadline != 0u64) { sharedDeadline } else {
                    if (now <= UInt64.Max - 4000000u64) { now + 4000000u64 } else { UInt64.Max }
                }
                let prepared = internalRendererPrepareSelectionTransferB(sessionToken,
                    state.transferId(), deadline)
                if (prepared[0] == CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED) {
                    this.traceWait(request.id, "preparation_capacity_retained")
                    return true
                }
                if (prepared[0] == CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED) {
                    // Native proved that only the viewport or backing scale
                    // changed. Retire that preparation and keep this exact
                    // choice until a layout for the new viewport is accepted.
                    state.deferUntilViewport(request.id)
                    retirePreparation(state.transferId(), "preparation_viewport_rebase_retained",
                        sessionToken, ownerTurnBudget, request.id)
                    return true
                }
                if (prepared[0] != CJGUI_INTERNAL_RENDERER_OK) {
                    this.finish(request.id, "preparation_invalidated:${prepared[0]}")
                    return true
                }
                if (!prepared[1]) {
                    if (let Some(budget) <- ownerTurnBudget) {
                        let _ = budget.retainPreparedOwner(sessionToken + 0x8000000000000000u64)
                    }
                    this.traceWait(request.id, "private_input_preparing")
                    return true
                }
            }
            if (!modalReturns.associateInlineRestore(request.id, state.transferId(), lifetime.sessionToken)) {
                this.finish(request.id, "inline_owned_restore_association_refused")
                return true
            }
            // Transfer preparation sees this same request, held on this stack;
            // it is not a competing pending selection. A failed attempt puts
            // it back only while its original owner identity is still current.
            let preparedTransfer = state.beginTransferInstall()
            let hadPreparedTransfer = preparedTransfer != 0u64
            let attempt = install(ticket, sourceAnchor, sourceFocus, sourceBytes, state.transferId())
            let installed = attempt.committed
            if (getVariable("CJGUI_SELECTION_ADOPT_TRACE").isSome()) {
                // Named outcome of each install attempt: an attempt that keeps failing on an unchanged
                // scene is what burned the budget and kept every keystroke unclaimed.
                getStdOut().writeln("CJGUI_SEL_RESTORE_ATTEMPT id=${request.id} attempts=${state.attemptCount()} " +
                    "installed=${installed} committed=${attempt.committed} nativeStatus=${attempt.nativeStatus} " +
                    "restoredA=${attempt.restoredA} scene=${scenes.input.version} node=${request.nodeId} " +
                    "sel16=${request.anchor16}:${request.focus16} source=${sourceAnchor}:${sourceFocus}")
                getStdOut().flush()
            }
            state.resumeAfterTransferInstall(request,
                if (!installed && transfer.prepared().isSome()) { preparedTransfer } else { 0u64 })
            if (installed) {
                this.finish(request.id, "installed")
                // Common commits already installed the input graph and basis.
                // Registration verifies that same actual receipt without arm /
                // focus / activation; only legacy first-focus may install here.
                if (restoresOwnedSource) {
                    let (restoredStart16, restoredEnd16) = session.selection16()
                    registerAcceptedSource(restoredStart16, restoredEnd16)
                }
            } else if (attempt.pending) {
                // Observing the same unfinished decision is not another install
                // attempt or reservation. Keep this request, transfer and FIFO.
                state.deferAttempt()
                if (let Some(budget) <- ownerTurnBudget) {
                    let _ = budget.retainPreparedOwner(sessionToken + 0x8000000000000000u64)
                }
                this.traceWait(request.id, "original_owner_reservation_pending")
            } else if (attempt.nativeStatus == CJGUI_INTERNAL_RENDERER_SCENE_STALE && attempt.restoredA &&
                request.bindingEpoch == textBinding.nativeEpoch &&
                session.selectionTicketMatches(request.semantic) && transfer.acceptedSelectionTicketRefusal(textBinding, scenes, ticket).size == 0) {
                this.traceWait(request.id, "native_input_aborted_pending_retained")
            } else if (attempt.nativeStatus != CJGUI_INTERNAL_RENDERER_OK &&
                attempt.nativeStatus != CJGUI_INTERNAL_RENDERER_SCENE_STALE &&
                attempt.nativeStatus != CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
                // PRESENT_PENDING (20) is BY DEFINITION "not ready yet, come back": the B candidate's
                // preparation has not finished, which is exactly the waitable case the ruling says must
                // reuse the existing candidate and its bounded completion instead of being read as a
                // permanent refusal. Retiring it here destroyed the install credential: the next
                // keystroke WAS captured natively (`reservation=1 handled=1`, gate all-pass) yet had no
                // matching proof context left, so the session refused it by name
                // (`installed_range_sideband_invalid`). Retryable statuses keep the request; only
                // genuinely terminal ones (32/34) retire.
                // Only SCENE_STALE is retryable. Retrying TEXT_SERVICE_UNSUPPORTED (32) or
                // TEXT_RANGE_INVALID (34) burned the whole attempt budget on an UNCHANGED scene and
                // kept the window deaf: the request stayed pending, so `needsNativeSelectionRestore()`
                // stayed true, so no keystroke could be claimed (measured on one auto-restore:
                // attempts 1-3 status=32, attempts 4-8 status=34, then every human keystroke refused as
                // `installed_range_sideband_invalid`). Retire it BY NAME instead of retaining it.
                this.finish(request.id, "native_refused_${attempt.nativeStatus}")
            } else if (hadPreparedTransfer) {
                this.finish(request.id, "selection_not_admitted")
            } else if (request.bindingEpoch == textBinding.nativeEpoch &&
                session.selectionTicketMatches(request.semantic)) {
                this.traceWait(request.id, "selection_transfer_pending")
            } else {
                this.finish(request.id, "identity_superseded")
            }
            return true
        }
        return false
    }

    private func retirePreparation(transferId: UInt64, reason: String, sessionToken: UInt64,
        ownerTurnBudget: ?CjguiOwnerTurnBudget, requestId: Int64): Unit {
        if (transfer.abort(transferId, sessionToken, caretInput)) {
            state.clearTransfer()
            transfer.clearPrepared()
            if (let Some(budget) <- ownerTurnBudget) {
                budget.releasePreparedOwner(sessionToken + 0x8000000000000000u64)
            }
            this.traceWait(requestId, reason)
        } else {
            this.traceWait(requestId, "resource_retirement_retained")
        }
    }

    func pump(installation: CjguiWindowSelectionInstallation, activationPrefixGate: CjguiMacActivationPrefixGate,
        pressState: CjguiWindowPressState, acceptedSemanticBindings: CjguiWindowSemanticBindings,
        projectionRevisions: CjguiWindowProjectionRevisions, projectionRefresh: CjguiWindowProjectionRefresh): Unit {
        ownerHandoff.validate()
        let phaseStarted = turns.ownerPhaseStarted()
        try {
            if (transfer.installInProgress() || lifetime.closeStopsNewOwnerWork()) {
                this.traceGate("selection_commit_or_close"); return
            }
            // A prefix may already be checked out of the native pump. Keep its
            // binding until the original activation or cancellation runs here.
            if (activationPrefixGate.pending()) { this.traceGate("activation_prefix"); return }
            if (let Some(returning) <- modalReturns.inlineRestore()) {
                if (returning.closedScene >= 0 && (!modalReturns.inlineSourceCurrent(returning, focusRegistration.installedSourceFacts()) ||
                    scenes.input.version != returning.closedScene)) {
                    modalReturns.retireInline(returning, "inline_owned_return_source_changed", lifetime.sessionToken)
                }
            }
            if (pressState.hasContinuousLease(scenes.input, layerFocus, acceptedSemanticBindings)) {
                this.traceGate("press_lease"); return
            }
            this.pumpInitialFocus()
            let request = match (state.pending()) { case Some(r) => r; case None => return }
            let session = match (textBinding.session) {
                case Some(s) => s
                case None => this.finish(request.id, "binding_changed"); return
            }
            if (request.bindingEpoch != textBinding.nativeEpoch || !session.selectionTicketMatches(request.semantic)) {
                this.finish(request.id, "identity_superseded")
                return
            }
            let isInitialTextFocus = initialTextFocus.ownsRequest(request.id)
            if (isInitialTextFocus) {
                if (projectedFocus.nodeId > 0 && (projectedFocus.nodeId != textBinding.surface.nodeId ||
                    projectedFocus.resourceId != textBinding.surface.resourceId || projectedFocus.nodeKind != textBinding.surface.nodeKind)) {
                    this.finish(request.id, "human_selection_superseded")
                    return
                }
                if (!this.initialWindowIsEligible()) { this.traceGate("initial_window"); return }
            }
            if (request.foregroundOnly) {
                if (projectedFocus.nodeId > 0 && (projectedFocus.nodeId != request.nodeId ||
                    projectedFocus.resourceId != request.resourceId || projectedFocus.nodeKind != request.nodeKind)) {
                    this.finish(request.id, "human_selection_superseded")
                    return
                }
                if (!this.initialWindowIsEligible()) { this.traceGate("foreground_window"); return }
            }
            // The text editor a layer opened onto after this request was signed
            // keeps the keyboard: installing would move the focus off it. The
            // request waits until the focus leaves that editor.
            if (this.openedLayerHoldsKeyboard(request)) {
                this.traceGate("opened_layer_focus")
                if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
                    getStdOut().writeln("CJGUI_SEL_RESTORE_WAIT id=${request.id} reason=opened_layer_focus " +
                        "scene=${scenes.input.version} target=${request.nodeId} focus=${projectedFocus.nodeId}")
                    getStdOut().flush()
                }
                return
            }
            let node = scenes.input.nodeForId(request.nodeId)
            if (node.nodeId != request.nodeId || node.resourceId != request.resourceId ||
                node.nodeKind != request.nodeKind || node.value != request.value) {
                projectionRefresh.traceGate("restore_wait_body")
                if (request.commitSourceSelection) {
                    this.traceRequest("mapping", "accepted_node_changed", node.nodeId, node.resourceId,
                        node.nodeKind, Int64(request.value.size), Int64(node.value.size))
                    this.finish(request.id, "source_mapping_superseded")
                }
                return
            }
            // Equal text does not prove an equal source range. Reuse the existing
            // capture revision, whose consumer contract includes the accepted map,
            // before allowing this already admitted request onto a newer scene.
            if (request.commitSourceSelection) {
                let currentCaptureRevision = cjguiPointerCaptureVersion(controller, node)
                if (currentCaptureRevision != request.targetCaptureRevision) {
                    this.traceRequest("mapping", "capture_revision_changed", node.nodeId, node.resourceId,
                        node.nodeKind, request.targetCaptureRevision, currentCaptureRevision)
                    this.finish(request.id, "source_mapping_superseded")
                    return
                }
            }
            if (state.waitsForViewport(request.id) && state.transferId() == 0u64) {
                let viewport = internalRendererComposableViewport(lifetime.sessionToken)
                if (viewport.status != CJGUI_INTERNAL_RENDERER_OK || viewport.resizeVersion != projectionRevisions.acceptedResizeVersion) {
                    this.traceGate("accepted_viewport"); return
                }
                state.clearViewportRetry()
            }
            // An owned-source restore can follow Undo or a public selection while
            // native still owns a presentation proxy. It needs the same A -> B
            // decision as a pointer choice; legacy arm requires B already active.
            // The frozen owner ticket, not this request's local proxy intersection,
            // supplies the directed global source range. This settles selection
            // and input ownership only; it never replays the accepted body edit.
            let ownerSelection = session.sourceSelectionSnapshot()
            if (this.advanceMapped(request, session, ownerSelection,
                { ticket, anchor, focus, sourceBytes, transfer => pointerInput.withSelectionRestorePointer(request.pointerDispatch, { =>
                    if (sourceBytes) {
                        installation.commitAcceptedSourceSelectionAttempt(ticket, anchor, focus, request.anchor16, request.focus16,
                            request.publish, selectionTransferId: transfer, restoreRequestId: request.id,
                            proxyOnlyPaint: request.proxyOnlyPaint)
                    } else {
                        installation.commitAcceptedSelectionAttempt(ticket, request.sourceAnchor16, request.sourceFocus16,
                            request.anchor16, request.focus16, request.publish, selectionTransferId: transfer,
                            restoreRequestId: request.id, proxyOnlyPaint: request.proxyOnlyPaint)
                    }
                }) }, { selectionStart, selectionEnd =>
                    focusRegistration.registerInstalledRangeForNativeFocus(projectionRefresh, node, acceptedSourceSelection: true,
                        selectionStart16: selectionStart, selectionEnd16: selectionEnd, traceOrigin: "restore_success")
                })) { return }
            installation.installOrdinary(request, session, node, ownerSelection)
        } finally {
            turns.traceOwnerPhase("selection_restore", phaseStarted)
        }
    }

    /// A layer that just opened started on the text editor `nodeId`. Restore
    /// requests signed up to this moment wait while that editor holds the
    /// focus (see pump).
    func noteOpenedLayerFocus(nodeId: Int64): Unit {
        if (nodeId >= 0 && cjguiEditableTextFocusKind(scenes.input.nodeForId(nodeId).nodeKind)) {
            openedLayerEditorNode = nodeId
            openedLayerRequestWatermark = state.latestRequestId()
        }
    }

    private func openedLayerHoldsKeyboard(request: CjguiPendingSelectionRestore): Bool {
        return openedLayerEditorNode >= 0 && request.id <= openedLayerRequestWatermark &&
            projectedFocus.nodeId == openedLayerEditorNode && request.nodeId != openedLayerEditorNode
    }

    /// This accepted scene released the presentation that the window focus
    /// still names. Platforms with a parked owner responder keep that focus
    /// natively and never reach here.
    private func focusWasReleasedWithPresentation(): Bool {
        return !internalRendererOwnerHandoffSupported() && projectedFocus.nodeKind == CJGUI_COMPOSABLE_UI_TEXT &&
            textBinding.presentationReleasedWithFocus(projectedFocus.nodeId, projectedFocus.resourceId,
                scenes.input.version)
    }

    /// A request signed before the release carries the retired binding. It is
    /// voided here exactly as the pump voids it, so the automatic request for
    /// this scene can be signed on the new binding.
    private func voidRequestOfRetiredBinding(): Unit {
        if (let Some(request) <- state.pending()) {
            if (request.bindingEpoch != textBinding.nativeEpoch) { this.finish(request.id, "identity_superseded") }
        }
    }

    /// Finalize the owner-side decision after an accepted declaration. The
    /// caller installs synchronously only at a boundary that can run the pump.
    func admitOwnedRestoreAfterAcceptedScene(refreshState: CjguiWindowRefreshState,
        projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        let session = match (textBinding.session) {
            case Some(value) => value
            case None => return false
        }
        textBinding.refreshOwnedTextMirrorFromAcceptedScene(scenes, session)
        let mirror = session.mirrorSnapshot()
        let focusedSource = projectedFocus.nodeId == textBinding.surface.nodeId &&
            projectedFocus.resourceId == textBinding.surface.resourceId && projectedFocus.nodeKind == textBinding.surface.nodeKind
        // An empty source is a real [0,0] target even when its previous TEXT
        // fragment disappeared. The frozen actual responder proves eligibility;
        // only the same installed B receipt will publish the new logical focus.
        let parkedEmptySource = mirror.sourceByteLength == 0 && caretInput.hasParkedOwnerTextFocus(ownerHandoff)
        // The same handoff without a parked owner responder: this scene released
        // the presentation the window still names as its focus.
        let releasedEmptySource = mirror.sourceByteLength == 0 && this.focusWasReleasedWithPresentation()
        if (transfer.installInProgress() || session.hasComposition() || session.awaitingCalibration() ||
            !session.needsNativeSelectionRestore() || session.boundNode() != textBinding.surface.nodeId ||
            (!focusedSource && !parkedEmptySource && !releasedEmptySource)) {
            return false
        }
        let node = scenes.input.nodeForId(textBinding.surface.nodeId)
        if (node.nodeId != textBinding.surface.nodeId || node.resourceId != textBinding.surface.resourceId ||
            node.nodeKind != textBinding.surface.nodeKind || node.value != mirror.text ||
            !mirror.prepared || mirror.contentVersion != mirror.sourceVersion) {
            // This is an observation of the old accepted body, not another
            // owner edit. A requested candidate must finish before its exact
            // restore can install. Re-marking it here cancels that candidate
            // every owner turn and makes acceptance depend on another input.
            if (!refreshState.requested) { projectionRefresh.request() }
            return false
        }
        if (releasedEmptySource) { this.voidRequestOfRetiredBinding() }
        // Do not replace an in-flight mapped request or re-sign a failed
        // request each turn: its identity and attempt budget must survive.
        if (state.pending().isNone()) {
            if (state.matchesAutomaticRequest(session, textBinding.nativeEpoch)) { return false }
            let frozen = session.freezeSelectionTicket()
            if (this.enqueueOwned(false) >= 0) {
                state.rememberAutomaticRequest(frozen, textBinding.nativeEpoch)
                getStdOut().writeln("CJGUI_SEL_RESTORE_AUTO id=${state.latestRequestId()} binding=${textBinding.nativeEpoch} content_version=${frozen.contentVersion} selection_revision=${frozen.selectionRevision}")
                getStdOut().flush()
            }
        }
        // Preserve synchronous accepted-boundary installation before any
        // later queued selection. Idle pumping only signs the missing ticket.
        return true
    }

    /// A selection-only move can update the already accepted proxy directly.
    /// Read the current binding and request the regular projection on refusal.
    func pushOwnedPlainSelectionToProxy(session: CjguiTextSession,
        focusPublication: CjguiWindowFocusPublication, projectionRefresh: CjguiWindowProjectionRefresh): Unit {
        if (!session.needsNativeSelectionRestore() || session.boundNode() != textBinding.surface.nodeId ||
            projectedFocus.nodeId != textBinding.surface.nodeId || projectedFocus.resourceId != textBinding.surface.resourceId ||
            projectedFocus.nodeKind != textBinding.surface.nodeKind) {
            return
        }
        let node = scenes.input.nodeForId(textBinding.surface.nodeId)
        let mirror = session.mirrorSnapshot()
        if (node.nodeId != textBinding.surface.nodeId || node.resourceId != textBinding.surface.resourceId ||
            node.nodeKind != textBinding.surface.nodeKind || node.value != mirror.text || !mirror.prepared) {
            projectionRefresh.request()
            return
        }
        let selected = session.selection16()
        let nativeSelection = internalRendererRestoreComposableSelection(lifetime.sessionToken, node.nodeId,
            node.resourceId, node.nodeKind, scenes.input.version, node.value,
            selected[0], selected[1])
        if (nativeSelection[0] == CJGUI_INTERNAL_RENDERER_OK &&
            session.confirmNativeSelectionRestored(mirror.contentVersion,
                nativeSelection[1], nativeSelection[2])) {
            projectedFocus.recordSelection(nativeSelection[1], nativeSelection[2])
            focusPublication.refreshPageFocusBookmark(node)
            focusPublication.recordInteraction()
        } else {
            projectionRefresh.request()
        }
    }

    func enqueueOwnedProxyReinstall(): ?Int64 {
        let session = match (textBinding.session) {
            case Some(value) => value
            case None => return None
        }
        if (!session.isBound() || session.boundNode() != textBinding.surface.nodeId ||
            projectedFocus.nodeId != textBinding.surface.nodeId || projectedFocus.resourceId != textBinding.surface.resourceId ||
            projectedFocus.nodeKind != textBinding.surface.nodeKind) {
            return None
        }
        let node = scenes.input.nodeForId(textBinding.surface.nodeId)
        let mirror = session.mirrorSnapshot()
        if (node.nodeId != textBinding.surface.nodeId || node.resourceId != textBinding.surface.resourceId ||
            node.nodeKind != textBinding.surface.nodeKind || node.value != mirror.text || !mirror.prepared) {
            return None
        }
        if (this.enqueueOwned(false) < 0) { return None }
        return Some(state.latestRequestId())
    }

    func ownedInputFocusInstalled(): Bool {
        let surface = textBinding.surface
        return surface.hasFocus(projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
    }

    func ownedSelectionRestored(): Bool {
        match (textBinding.session) {
            case Some(session) => return !session.needsNativeSelectionRestore()
            case None => return true
        }
    }

    /// Prepares the candidate's selection before any drawable is reserved.
    func prepareCandidateForSubmit(candidate: CjguiComposableUiPreparedCandidate,
        selectionState: CjguiWindowCandidateSelectionState, receipts: CjguiWindowSelectionReceipts,
        submission: CjguiWindowSelectionSubmission, preparation: CjguiWindowPreparationState,
        refresh: CjguiWindowRefreshState, failure: CjguiWindowProjectionFailure): Bool {
        let progress = this.prepareCandidateSelection(candidate, selectionState, receipts, submission)
        candidateObserver.traceFallbackCandidate(14u32, Int32(progress), candidate, 0u64)
        if (progress == 3) { candidateObserver.traceFallbackCandidate(15u32, nativeOutcome.status, candidate, 0u64) }
        if (progress == 3) {
            return failure.rejectParticipantCandidate(candidate.participant, nativeOutcome.status,
                selectionTransfer: candidate.selectionTransfer, reason: "candidate_selection_superseded")
        }
        if (progress == 0) {
            preparation.retainPending(candidate, turns, lifetime, refresh, candidateObserver,
                "refresh_preparing_selection_target", "selection_target_preparation")
            return false
        }
        return true
    }


    /// Restores accepted focus using the live source and binding at the original focus boundary.
    func restoreFocusAfterAcceptedScene(previous: CjguiComposableUiScene,
        offsets: ?ArrayList<(CjguiComposableUiScrollViewport, Int64)>, declaredVersion: Int64,
        reading: CjguiWindowReadingLayoutFocus, requests: CjguiWindowFocusRequests,
        navigation: CjguiWindowFocusNavigation, projectionRefresh: CjguiWindowProjectionRefresh,
        refresh: CjguiWindowRefreshState, focusTrace: CjguiWindowFocusScrollTracer): Unit {
        let readingLayout = reading.consume(declaredVersion, instanceToken, scenes.input,
            (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind), textBinding.session,
            textBinding.nativeEpoch, layerFocus, requests)
        // A scene that released the focused presentation of an empty source
        // leaves the keyboard with that source. No fallback control receives
        // the focus: the restore below installs the [0,0) caret on it.
        if (!this.emptySourceReleasedWithFocus()) {
            navigation.restoreFocusAfterProjectionChange(previous, offsets, readingLayout, caretInput, ownerHandoff,
                projectionRefresh, refresh, focusTrace, turns)
        }
    }

    private func emptySourceReleasedWithFocus(): Bool {
        if (!this.focusWasReleasedWithPresentation()) { return false }
        if (let Some(session) <- textBinding.session) {
            textBinding.refreshOwnedTextMirrorFromAcceptedScene(scenes, session)
            return session.mirrorSnapshot().sourceByteLength == 0
        }
        return false
    }

}
