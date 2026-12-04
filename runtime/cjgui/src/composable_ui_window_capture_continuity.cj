package cjgui

/// The current capture, origin dispatch and continuation already froze this
/// choice, native lifetime and accepted scenes; the live capture must match.
func captureContinuityHoldsFrozenChoice(live: CjguiMacTextCaptureFacts,
    origin: CjguiMacTextPointerSelectionDispatch,
    prior: CjguiMacTextPointerContinuation, expected: CjguiSourceSelectionSnapshot,
    completed: CjguiInstalledSelectionCompletion, targetScene: Int64,
    generation: UInt64, coordinate: UInt64, anchor: Int64, focus: Int64): Bool {
    return generation == live.nativeGeneration && coordinate == live.coordinateGeneration &&
        cjguiSameSourceChoice(origin.previousChoice, expected) &&
        cjguiSameSourceChoice(expected, prior.completed.sourceSelection) &&
        cjguiSameSourceChoice(expected, completed.sourceSelection) &&
        prior.completed.transferId == completed.transferId && anchor == expected.anchorByte &&
        focus == expected.focusByte &&
        live.containsScene(completed.targetSceneVersion) && live.containsScene(targetScene)
}

/// This path requires the frozen scroll offset and extents as well as the same bounds.
func captureContinuityKeepsFrozenGeometry(node: CjguiComposableUiLayoutNode,
    live: CjguiMacTextCaptureFacts): Bool {
    if (!CjguiComposableUiProjectionComparison.sameRect(node.bounds, live.node.bounds) ||
        !CjguiComposableUiProjectionComparison.sameRect(node.clip, live.node.clip)) { return false }
    let scroll = match (live.scroll) {
        case Some(value) => value; case None => return true
    }
    return scroll.binding.viewport.acceptedOffset() == scroll.offset &&
        scroll.binding.viewport.contentExtent() == scroll.contentExtent &&
        scroll.binding.viewport.viewportExtent() == scroll.viewportExtent
}

/// Identity of the unchanged-capture native receipt. Cached managed completion
/// metadata alone cannot authorize the reuse: every field must still describe
/// this transfer, owner versions, source range and installed target.
func captureContinuityMatchesReceipt(actual: CjguiInternalInstalledRangeReceipt,
    completed: CjguiInstalledSelectionCompletion, expected: CjguiSourceSelectionSnapshot,
    proxyStart16: Int64, proxyEnd16: Int64): Bool {
    return actual.rendererSessionGeneration == completed.rendererSessionGeneration &&
        actual.windowInstanceToken == completed.windowInstanceToken &&
        actual.bindingEpoch == completed.targetBindingEpoch &&
        actual.contextEpoch == UInt64(completed.sourceContextEpoch) &&
        actual.acceptedVersion == expected.version && actual.ownerVersion == expected.version &&
        actual.mirrorRevision == UInt64(completed.semantic.mirrorRevision) &&
        actual.sourceStartByte == UInt64(completed.sourceStartByte) &&
        actual.sourceEndByte == UInt64(completed.sourceEndByte) &&
        actual.installedSceneVersion == UInt64(completed.targetSceneVersion) &&
        actual.nodeId == UInt64(completed.targetNodeId) && actual.resourceId == completed.targetResourceId &&
        actual.proxyGeneration == completed.targetProxyGeneration &&
        actual.selectionRevision == completed.targetSelectionRevision &&
        Int64(actual.actualSelectionStart16) == proxyStart16 &&
        Int64(actual.actualSelectionEnd16) == proxyEnd16
}

/// Admits an explicit choice, including a repeat of a still-captured drag
/// choice. Admission, native input settlement and public publication keep
/// their original order; the accepted restore owns every other installation.
class CjguiWindowSelectionSubmission {
    private let pointerInput: CjguiWindowPointerInput
    private let pointer: CjguiWindowPointerContext
    private let restoration: CjguiWindowSelectionRestoreLifecycle
    private let installation: CjguiWindowSelectionInstallation
    private let activationPrefixGate: CjguiMacActivationPrefixGate
    private let pressState: CjguiWindowPressState
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let projectionRefresh: CjguiWindowProjectionRefresh

    init(pointerInput: CjguiWindowPointerInput, pointer: CjguiWindowPointerContext,
        restoration: CjguiWindowSelectionRestoreLifecycle, installation: CjguiWindowSelectionInstallation,
        activationPrefixGate: CjguiMacActivationPrefixGate, pressState: CjguiWindowPressState,
        acceptedSemanticBindings: CjguiWindowSemanticBindings, projectionRevisions: CjguiWindowProjectionRevisions,
        projectionRefresh: CjguiWindowProjectionRefresh) {
        this.pointerInput = pointerInput
        this.pointer = pointer
        this.restoration = restoration
        this.installation = installation
        this.activationPrefixGate = activationPrefixGate
        this.pressState = pressState
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.projectionRevisions = projectionRevisions
        this.projectionRefresh = projectionRefresh
    }

    func pump(): Unit {
        restoration.pump(installation, activationPrefixGate, pressState,
            acceptedSemanticBindings, projectionRevisions, projectionRefresh)
    }

    func finishInput(deferAutomaticRestore: Bool, refresh: CjguiWindowRefreshState): Unit {
        if (!deferAutomaticRestore) {
            let _ = restoration.admitOwnedRestoreAfterAcceptedScene(refresh, projectionRefresh)
        }
        this.pump()
    }

    func reinstallOwnedSelectionToProxyNow(): Bool {
        let requestId = match (restoration.enqueueOwnedProxyReinstall()) {
            case Some(value) => value
            case None => return false
        }
        this.pump()
        return restoration.stateForRequest(requestId) == "installed"
    }

    func restoreOwnedTextSelectionNow(refreshState: CjguiWindowRefreshState): Bool {
        let _ = restoration.admitOwnedRestoreAfterAcceptedScene(refreshState, projectionRefresh)
        this.pump()
        return restoration.ownedSelectionRestored()
    }

    func submit(ticket: CjguiAcceptedSelectionTicket, sourceAnchor16: Int64, sourceFocus16: Int64,
        proxyStart16: Int64, proxyEnd16: Int64, publish: () -> Unit, proxyOnlyPaint!: Bool): CjguiSelectionSubmission {
        let id = restoration.requestMapped(ticket, sourceAnchor16, sourceFocus16,
            proxyStart16, proxyEnd16, publish, proxyOnlyPaint: proxyOnlyPaint)
        return this.advanceSelectionSubmission(id, ticket, "selection_ticket_or_restore_admission")
    }

    func submitSource(ticket: CjguiAcceptedSelectionTicket, sourceAnchorByte: Int64, sourceFocusByte: Int64,
        proxyStart16: Int64, proxyEnd16: Int64, publish: () -> Unit, proxyOnlyPaint!: Bool,
        retainedInputSequence!: UInt64, admitRestore!: (Int64) -> Bool = { _ => true }): CjguiSelectionSubmission {
        if (let Some(completed) <- this.unchangedCapturedSourceSelection(ticket,
            sourceAnchorByte, sourceFocusByte, proxyStart16, proxyEnd16, proxyOnlyPaint && retainedInputSequence == 0u64)) {
            let original = pointerInput.selectionDispatch().getOrThrow()
            let unchangedEnd = original.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END
            if (!unchangedEnd) {
                pointerInput.rememberMacTextPointerSelection(pointerInput.selectionDispatch(), completed)
                pointerInput.selectionPaintHandled()
            }
            publish()
            if (!unchangedEnd && original.nativeIdentity != 0u64) {
                let current = pointer.installedSelection()
                let same = match (current) {
                    case Some(value) => value.transferId == completed.transferId &&
                        cjguiSameSourceChoice(value.sourceSelection, completed.sourceSelection)
                    case None => false
                }
                let status = if (same) {
                    internalRendererCompletePointerSelectionDispatch(original.nativeIdentity, completed, 0u8)
                } else { CJGUI_INTERNAL_RENDERER_SCENE_STALE }
                if (status == CJGUI_INTERNAL_RENDERER_OK) {
                    pointerInput.completeDispatch(original.nativeIdentity)
                } else {
                    let _ = internalRendererRefusePointerSelectionDispatch(pointer.session(), original.nativeIdentity)
                }
            }
            pointerInput.traceMacTextContinuation("reused", if (unchangedEnd) { "unchanged_pointer_end" } else {
                "unchanged_pointer_update" }, completed.transferId)
            return CjguiSelectionSubmission.Committed
        }
        // A new accepted presenter can map the already accepted history
        // choice while its original caret prefix still awaits installation.
        // Carry that exact captured prefix through the existing restore path;
        // the immediate-transfer path would cancel it as a competing choice.
        let caretRemap = restoration.pendingCaretSourceChoiceMatches(ticket, sourceAnchorByte, sourceFocusByte)
        let id = restoration.requestMapped(ticket, sourceAnchorByte, sourceFocusByte,
            proxyStart16, proxyEnd16, publish, sourceCoordinatesAreBytes: true, proxyOnlyPaint: proxyOnlyPaint, retainedInputSequence: retainedInputSequence)
        if (id >= 0 && !admitRestore(id)) {
            restoration.finish(id, "context_menu_selection_restore_refused")
            return CjguiSelectionSubmission.NotAdmitted("context_menu_selection_restore_refused")
        }
        if (caretRemap) {
            return if (id >= 0) { CjguiSelectionSubmission.Retained(id) }
                else { CjguiSelectionSubmission.NotAdmitted("source_caret_restore_remap") }
        }
        return this.advanceSelectionSubmission(id, ticket, "source_selection_ticket_or_restore_admission")
    }

    // Both short and long submissions own the same original restore slot.
    // Prepare B under the common round before reserving an owner revision;
    // an unfinished graph keeps A and this request's original caret FIFO.
    private func advanceSelectionSubmission(id: Int64, ticket: CjguiAcceptedSelectionTicket,
        refusal: String): CjguiSelectionSubmission {
        if (id < 0) { return CjguiSelectionSubmission.NotAdmitted(refusal) }
        if (cjguiUtf16Length(ticket.value) < 1024 && internalRendererSelectionTransferSupported()) {
            this.pump()
            let state = pointer.restore.state(id)
            if (state == "installed") { return CjguiSelectionSubmission.Committed }
            if (restoration.pendingId() != id) {
                return CjguiSelectionSubmission.NotAdmitted(state)
            }
        }
        return CjguiSelectionSubmission.Retained(id)
    }

    // Reuse an unchanged choice inside the same capture. A physical END can
    // also settle the last installed drag choice when the original END and
    // that receiver are still exact. It must still release its own input FIFO.
    private func unchangedCapturedSourceSelection(ticket: CjguiAcceptedSelectionTicket,
        anchor: Int64, focus: Int64, proxyStart16: Int64, proxyEnd16: Int64, allowUnchangedEnd: Bool):
        ?CjguiInstalledSelectionCompletion {
        let origin = match (pointerInput.selectionDispatch()) { case Some(value) => value; case None => return None }
        let end = origin.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END
        if ((!end && origin.eventKind != CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE) ||
            (end && (!allowUnchangedEnd || anchor == focus || origin.nativeIdentity == 0u64)) || !pointer.capture.isActive() ||
            !pointer.windowOpen() || pointer.closeStopsNewOwnerWork() || !restoration.canReuseCapturedSourceSelection(ticket)) { return None }
        let live = match (pointerInput.activeTextCapture()) { case Some(value) => value; case None => return None }
        let prior = match (pointerInput.textContinuation()) { case Some(value) => value; case None => return None }
        let expected = match (pointerInput.sourceChoice()) { case Some(value) => value; case None => return None }
        let completed = match (pointer.installedSelection()) { case Some(value) => value; case None => return None }
        let (generation, coordinate) = internalRendererCoordinateLifetime(pointer.session())
        if (live.revokedReason.size != 0 || origin.capture.serial != live.serial ||
            prior.capture.serial != live.serial || live.gestureEpoch != pointer.capture.gestureEpoch() ||
            origin.capture.gestureEpoch != prior.capture.gestureEpoch ||
            prior.dispatch.sequence == UInt64.Max || origin.sequence != prior.dispatch.sequence + 1u64 ||
            origin.sequence != pointerInput.dispatchSequence() || pointer.layerFocus.modalLayerId() != live.modalLayer ||
            !captureContinuityHoldsFrozenChoice(live, origin, prior, expected, completed, ticket.sceneVersion,
                generation, coordinate, anchor, focus) ||
            pointerInput.macTextCaptureMismatch(pointer, live).size != 0 ||
            ticket.nodeId != completed.targetNodeId || ticket.resourceId != completed.targetResourceId ||
            ticket.nodeKind != completed.targetNodeKind || ticket.value != completed.targetBody ||
            proxyStart16 != completed.targetSelectionStart16 || proxyEnd16 != completed.targetSelectionEnd16) { return None }
        // General capture continuity permits scroll compensation. This fast
        // path does not: all accepted geometry must remain at the frozen origin.
        let node = pointer.scene().nodeForId(ticket.nodeId)
        if (!captureContinuityKeepsFrozenGeometry(node, live)) { return None }
        if (end) {
            if (prior.dispatch.eventKind != CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE ||
                ticket.sceneVersion != completed.targetSceneVersion) { return None }
            // AppKit has already released its capture. Confirm this original
            // END against current B, then publish the identical owner choice.
            // A refusal keeps the ordinary END installation path available.
            if (internalRendererCompletePointerSelectionDispatch(origin.nativeIdentity, completed, 2u8) !=
                CJGUI_INTERNAL_RENDERER_OK) { return None }
            pointerInput.completeDispatch(origin.nativeIdentity)
            return Some(completed)
        }
        // This existing native read rejects pending local input, composition,
        // parked proxies and any changed actual body/selection/binding. Cached
        // managed completion metadata alone cannot authorize the reuse.
        let actual = match (internalRendererUnchangedCaptureReceipt(pointer.session(), completed.transferId, UInt64(ticket.sceneVersion),
            live.gestureEpoch, UInt64(ticket.nodeId), ticket.resourceId, live.bindingEpoch)) {
            case Some(value) => value; case None => return None
        }
        if (!captureContinuityMatchesReceipt(actual, completed, expected, proxyStart16, proxyEnd16) ||
            !pointerInput.macTextSourceChoiceIsCurrent() || !restoration.acceptedSelectionTicketMatches(ticket)) { return None }
        return Some(completed)
    }

    func currentCandidatePointerContinuation(sourceTransfer: UInt64): ?CjguiMacTextPointerContinuation {
        if (let Some(value) <- pointerInput.textContinuation()) {
            if (value.completed.transferId == sourceTransfer &&
                pointerInput.macTextContinuationIsCurrent(value)) { return Some(value) }
        }
        return None
    }

    // The actual receipt is adopted before focus reconciliation. The managed
    // capture additionally depends on the product's accepted mapping and the
    // committed viewport, so freeze its successor only after participant commit.
    // Its original dispatch/gesture and actual predecessor remain immutable.
    func adoptCandidatePointerContinuation(transfer: ?CjguiCandidateSelectionTransfer,
        completed: ?CjguiInstalledSelectionCompletion): Unit {
        let value = match (transfer) { case Some(result) => result; case None => return }
        let installed = match (completed) { case Some(result) => result; case None => return }
        if (installed.transferId != value.context.candidate.transferId ||
            !cjguiCandidateSelectionIsCurrent(value.projection, pointer.textSession())) { return }
        let target = pointer.scene().nodeForId(value.projection.targetNodeId)
        if (let Some(old) <- value.continuation) {
            let actual = match (pointerInput.activeTextCapture()) { case Some(item) => item; case None => return }
            if (pointer.capture.isActive() && actual.serial == old.capture.serial && actual.gestureEpoch == old.capture.gestureEpoch) {
                if (let Some(successor) <- pointerInput.freezeMacTextCaptureTarget(pointer, target, actual.gestureEpoch,
                    actual.nativeGeneration, actual.coordinateGeneration)) {
                    pointerInput.adoptAcceptedSuccessor(pointer, actual, successor, target, old.dispatch,
                        installed, value.projection.selection)
                }
            }
        }
    }
}
