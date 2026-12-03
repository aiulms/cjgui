package cjgui

import std.env.*

/// A single pending request retains its original owner ticket across layout
/// retries. The window coordinates native focus, final owner adoption, and
/// callback order, while this slot owns the request and its installation debt.
class CjguiWindowSelectionRestoreState {
    private var request: ?CjguiPendingSelectionRestore = None
    private var transfer: UInt64 = 0u64
    private var attempts: Int64 = 0
    private var sceneVersion: Int64 = -1
    private var latestId: Int64 = 0
    private var lastTerminalId: Int64 = -1
    private var lastTerminalReason = "none"
    private var viewportRetryId: Int64 = -1
    private var automaticTicket: ?CjguiTextSelectionTicket = None
    private var automaticBinding: UInt64 = 0u64

    func matchesAutomaticRequest(session: CjguiTextSession, binding: UInt64): Bool {
        if (automaticBinding != binding) { return false }
        if (let Some(previous) <- automaticTicket) {
            return session.selectionTicketMatches(previous)
        }
        return false
    }

    func rememberAutomaticRequest(ticket: CjguiTextSelectionTicket, binding: UInt64): Unit {
        automaticTicket = Some(ticket)
        automaticBinding = binding
    }

    func pending(): ?CjguiPendingSelectionRestore { return request }
    func transferId(): UInt64 { return transfer }
    func attemptCount(): Int64 { return attempts }
    func terminalId(): Int64 { return lastTerminalId }
    func terminalReason(): String { return lastTerminalReason }
    func latestRequestId(): Int64 { return latestId }
    func attemptLimitReached(): Bool { return attempts >= 8 }

    func allocateRequestId(): Int64 {
        latestId += 1
        return latestId
    }

    func start(value: CjguiPendingSelectionRestore): Unit {
        request = Some(value)
        attempts = 0
        sceneVersion = -1
    }

    func state(id: Int64): String {
        if (let Some(value) <- request) {
            if (value.id == id) {
                return if (attemptLimitReached()) { "need_prepare_installation" } else { "pending" }
            }
        }
        if (lastTerminalId == id) { return lastTerminalReason }
        return "superseded"
    }

    func observeAttemptScene(version: Int64): Unit {
        if (sceneVersion != version) {
            sceneVersion = version
            attempts = 0
        }
    }

    func recordAttempt(): Unit { attempts += 1 }
    func deferAttempt(): Unit { attempts -= 1 }
    func clearTransfer(): Unit { transfer = 0u64 }

    /// Detach the same request around capture or installation so that it
    /// cannot be seen as a competing choice by those existing entry points.
    func suspendForNativeCapture(): Unit { request = None }

    func resumeAfterNativeCapture(value: CjguiPendingSelectionRestore, nativeTransfer: ?UInt64): Unit {
        request = Some(value)
        if (let Some(id) <- nativeTransfer) { transfer = id }
    }

    func beginTransferInstall(): UInt64 {
        request = None
        attempts += 1
        return transfer
    }

    func resumeAfterTransferInstall(value: CjguiPendingSelectionRestore, nativeTransfer: UInt64): Unit {
        transfer = nativeTransfer
        request = Some(value)
    }

    func reassertProxyRequest(lifetime: CjguiWindowNativeLifetime, textBinding: CjguiWindowTextBinding,
        handoff: CjguiWindowOwnerHandoff, trace: CjguiWindowSelectionRestoreTrace,
        initialTextFocus: CjguiWindowInitialTextFocus,
        session: CjguiTextSession, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        value: String, start16: Int64, end16: Int64, preserveInitialIntent: Bool, traceOrigin: String): Int64 {
        trace.traceRequest(handoff, this, lifetime.sessionToken, textBinding.nativeEpoch, "request", traceOrigin,
            nodeId, resourceId, nodeKind, start16, end16)
        // A menu can close before an already mapped selection reaches native.
        // Its captured proxy range may still be the old installed range. The
        // unchanged semantic ticket is not a new selection: retain the mapped
        // installation and its publish callback instead of replacing them.
        if (let Some(request) <- this.pending()) {
            let reuseRefusal = request.reassertionRefusal(textBinding.nativeEpoch,
                session.selectionTicketMatches(request.semantic), session.sourceSelectionSnapshot(),
                nodeId, resourceId, nodeKind, value, start16, end16,
                session.plainSelectionAnchorValue(), session.plainSelectionFocusValue(),
                preserveInitialIntent == (initialTextFocus.ownsRequest(request.id)))
            trace.traceRequest(handoff, this, lifetime.sessionToken, textBinding.nativeEpoch, "decision", reuseRefusal,
                nodeId, resourceId, nodeKind, start16, end16)
            if (reuseRefusal.size == 0) {
                trace.traceRequest(handoff, this, lifetime.sessionToken, textBinding.nativeEpoch, "reuse", traceOrigin,
                    nodeId, resourceId, nodeKind, start16, end16)
                getStdOut().writeln("CJGUI_SEL_RESTORE_RETAIN id=${request.id} reason=${if (request.commitSourceSelection) { "mapped_restore_pending" } else { "same_restore_pending" }} " +
                    "requested_proxy=${start16}:${end16} retained_proxy=${request.anchor16}:${request.focus16}")
                getStdOut().flush()
                return request.id
            }
        }
        trace.traceRequest(handoff, this, lifetime.sessionToken, textBinding.nativeEpoch, "supersede", traceOrigin,
            nodeId, resourceId, nodeKind, start16, end16)
        return -1
    }

    func queueProxyRequest(textBinding: CjguiWindowTextBinding, caretInput: CjguiWindowCaretInput,
        ownerHandoff: CjguiWindowOwnerHandoff, session: CjguiTextSession, nodeId: Int64, resourceId: Int64,
        nodeKind: Int64, value: String, start16: Int64, end16: Int64): Unit {
        let restoreId = this.allocateRequestId()
        this.start(CjguiPendingSelectionRestore(restoreId,
            textBinding.nativeEpoch, session.freezeSelectionTicket(), nodeId, resourceId, nodeKind,
            value, start16, end16, session.plainSelectionAnchorValue(), session.plainSelectionFocusValue(),
            false, { => }, frozenSourceChoice: session.sourceSelectionSnapshot(),
            foregroundOnly: false,
            caretInputSequence: if (caretInput.editApplied() && caretInput.prefix().isSome()) {
                caretInput.prefix().getOrThrow().sequence
            } else { 0u64 }))
        if (caretInput.editApplied() && caretInput.prefix().isSome()) { caretInput.associateRestore(this.latestRequestId()) }
        if (ownerHandoff.current().isSome()) {
            ownerHandoff.associateRestore(this.pending().getOrThrow().semantic, this.latestRequestId())
        }
        getStdOut().writeln("CJGUI_SEL_RESTORE_REQ id=${this.latestRequestId()} epoch=${textBinding.nativeEpoch} node=${nodeId} sel=${start16}:${end16}")
        getStdOut().flush()
    }

    func armSourceInstallGate(lifetime: CjguiWindowNativeLifetime, textBinding: CjguiWindowTextBinding,
        ownerHandoff: CjguiWindowOwnerHandoff, budget: ?CjguiOwnerTurnBudget, rangeDeltaDelivery: Bool): Unit {
        if (budget.isNone() &&
            !(internalRendererSourceRangeSupported() && rangeDeltaDelivery)) { return }
        if (let Some(request) <- this.pending()) {
            if ((!request.commitSourceSelection && request.nodeId == textBinding.surface.nodeId &&
                request.resourceId == textBinding.surface.resourceId &&
                request.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) || ownerHandoff.current().isSome()) {
                let _ = unsafe { cjgui_internal_renderer_set_source_install_gate(lifetime.sessionToken,
                    request.bindingEpoch, UInt64(request.id), 1u8) }
            }
        }
    }

    // A retained transfer keeps the request alive. The window may already have
    // retired a handoff above us, so abort still uses the live renderer identity.
    func retireRequestInput(lifetime: CjguiWindowNativeLifetime, textSelectionTransfer: CjguiWindowSelectionTransfer,
        caretInput: CjguiWindowCaretInput, request: CjguiPendingSelectionRestore, reason: String,
        preservePointerIdentity: UInt64): Bool {
        if (reason != "installed") {
            if (let Some(original) <- request.pointerDispatch) {
                if ((original.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE &&
                        original.nativeIdentity != 0u64 && original.nativeIdentity != preservePointerIdentity) ||
                    (original.eventKind != CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE &&
                        reason != "superseded" && reason != "human_selection_superseded")) {
                    let _ = internalRendererRefusePointerSelectionDispatch(lifetime.sessionToken, original.nativeIdentity)
                }
            }
        }
        if (this.transferId() != 0u64) {
            if (reason != "installed" &&
                !textSelectionTransfer.abort(this.transferId(), lifetime.sessionToken, caretInput)) {
                return false
            }
            this.clearTransfer()
            textSelectionTransfer.clearPrepared()
        }
        return true
    }

    func deferUntilViewport(id: Int64): Unit { viewportRetryId = id }
    func waitsForViewport(id: Int64): Bool { return viewportRetryId == id }
    func clearViewportRetry(): Unit { viewportRetryId = -1 }
    func removeSettledRequest(): Unit { request = None }

    func recordTerminal(id: Int64, reason: String): Unit {
        lastTerminalId = id
        lastTerminalReason = reason
    }

    func amendTerminalReason(reason: String): Unit { lastTerminalReason = reason }

    /// Retire the native gate for this exact request before publishing its
    /// terminal. A retained native ACK has no authority to repeat owner input.
    func settleNativeRequest(lifetime: CjguiWindowNativeLifetime, controller: CjguiComposableUiController,
        request: CjguiPendingSelectionRestore, reason: String): Bool {
        let sessionToken = lifetime.sessionToken
        if (internalRendererWindowsSourceSettlementSupported()) {
            let outcome: UInt32 = if (reason == "installed") {
                1u32
            } else if (reason == "binding_changed") {
                4u32
            } else if (reason == "superseded" ||
                reason == "human_selection_superseded" ||
                reason == "identity_superseded" ||
                reason == "input_superseded" ||
                reason == "source_mapping_superseded") {
                3u32
            } else {
                2u32
            }
            var nonce = 0u64
            if (outcome == 1u32) {
                let (readStatus, readNonce) = internalRendererSourceInstallReceipt(
                    sessionToken, UInt64(request.id))
                nonce = if (readStatus != 0) { 0u64 } else { readNonce }
            }
            let finishStatus = internalRendererFinishSourceInstall(
                sessionToken, UInt64(request.id), outcome, nonce)
            if (finishStatus != 0) {
                let _ = cjguiDrainSourceInstallRecoveryLog(lifetime, controller)
                getStdOut().writeln(
                    "CJGUI_SEL_RESTORE_SETTLE_RETAINED id=${request.id} reason=${reason} status=${finishStatus}")
                getStdOut().flush()
                // 安装尝试预算与已提交后的 ACK 责任分开：native 尚未明确
                // 受理时不清共享 pending、不记终态；重试只补结算，不重复
                // owner 写入。8 次预算只作热泵退避（同场景不再重复调
                // native），不作清除依据。
                if (attempts < 8) {
                    attempts += 1
                }
                if (finishStatus == CJGUI_INTERNAL_RENDERER_INVALID_SESSION) {
                    // 会话槽已释放：native 不再持有任何责任，可清。
                } else if (finishStatus != CJGUI_INTERNAL_RENDERER_SCENE_STALE) {
                    return false
                } else {
                    let gateState = internalRendererSourceInstallGateState(
                        sessionToken, UInt64(request.id))
                    if (!(gateState[0] == CJGUI_INTERNAL_RENDERER_OK && !gateState[1])) {
                        return false
                    }
                }
            }
            if (outcome != 1u32) {
                let _ = cjguiDrainSourceInstallRecoveryLog(lifetime, controller)
                let (status, pending) = internalRendererPeekSourceInstallRecovery(lifetime.sessionToken)
                if (status != CJGUI_INTERNAL_RENDERER_OK || pending.isSome()) { return false }
            }
        } else {
            let _ = unsafe { cjgui_internal_renderer_set_source_install_gate(sessionToken,
                request.bindingEpoch, UInt64(request.id), 0u8) }
        }
        this.removeSettledRequest()
        return true
    }

    /// Advance the original mapped or owned-source request across native B
    /// preparation, one owner reservation and terminal acknowledgement.
    /// Only the already validated accepted choice is committed by the window.
    func advanceMapped(request: CjguiPendingSelectionRestore, session: CjguiTextSession,
        ownerSelection: ?CjguiSourceSelectionSnapshot,
        facts: CjguiInstalledSourceFacts, ownerTurnBudget: ?CjguiOwnerTurnBudget, caretInput: CjguiWindowCaretInput,
        textSelectionTransfer: CjguiWindowSelectionTransfer, currentSceneVersion: () -> Int64, currentBinding: () -> UInt64,
        currentNativeOutcome: () -> (Int32, String), ticketMatches: (CjguiAcceptedSelectionTicket) -> Bool,
        budgetAdmits: () -> Bool, traceBudgetWait: () -> Unit, traceWait: (String) -> Unit, settle: (String) -> Unit,
        prepareTransfer: (CjguiAcceptedSelectionTicket, Int64, Int64) -> ?UInt64,
        install: (CjguiAcceptedSelectionTicket, Int64, Int64, Bool, UInt64) -> CjguiAcceptedSelectionAttempt,
        associateInlineRestore: (UInt64) -> Bool, abortOriginalSequence: (UInt64) -> Unit,
        registerAcceptedSource: (Int64, Int64) -> Unit): Bool {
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
                settle("identity_superseded")
                return true
            }
            let sourceAnchor = if (restoresOwnedSource) { selected.anchorByte } else { request.sourceAnchor16 }
            let sourceFocus = if (restoresOwnedSource) { selected.focusByte } else { request.sourceFocus16 }
            let sourceBytes = restoresOwnedSource || request.sourceCoordinatesAreBytes
            if (let Some(proof) <- textSelectionTransfer.prepared()) {
                if (transferId() == proof.candidate.transferId &&
                    proof.candidate.targetSceneVersion != UInt64(currentSceneVersion())) {
                    // Only the private resource has expired. Keep the original
                    // source ticket and completion callback while retiring it;
                    // A is restored before input is reopened. Replay may admit
                    // a new owner choice, so the next turn rechecks all facts.
                    retirePreparation(proof.candidate.transferId, "preparation_scene_rebase_retained",
                        sessionToken, caretInput, textSelectionTransfer, ownerTurnBudget, traceWait)
                    return true
                }
            }
            observeAttemptScene(currentSceneVersion())
            if (attemptLimitReached()) {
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
                settle("attempt_limit_exhausted")
                return true
            }
            if (!budgetAdmits()) {
                traceBudgetWait(); return true
            }
            let ticket = CjguiAcceptedSelectionTicket(request.bindingEpoch, request.semantic,
                currentSceneVersion(), request.nodeId, request.resourceId, request.nodeKind, request.value)
            if (internalRendererSelectionTransferSupported()) {
                if (transferId() == 0u64) {
                    // Temporarily detach this same request, so the capture
                    // entry cannot mistake it for a newer competing choice.
                    suspendForNativeCapture()
                    let transfer = prepareTransfer(ticket,
                        if (sourceAnchor <= sourceFocus) { request.anchor16 } else { request.focus16 },
                        if (sourceAnchor <= sourceFocus) { request.focus16 } else { request.anchor16 })
                    resumeAfterNativeCapture(request, transfer)
                    if (transfer.isNone()) {
                        // Only the exact retained capsule's retirement can
                        // make this refusal progress without another choice.
                        // A stale capture/bind has no such dependency: retire
                        // this original once and export its complete suffix.
                        let (nativeStatus, nativeFailure) = currentNativeOutcome()
                        if (nativeStatus == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING &&
                            textSelectionTransfer.retirementId() != 0u64) {
                            traceWait("capsule_retirement_retained")
                            return true
                        }
                        let reason = "source_preparation_rejected:${nativeFailure}:${nativeStatus}"
                        let originalSequence = if (caretInput.restoreRequestId() == request.id && caretInput.prefix().isSome()) {
                            caretInput.prefix().getOrThrow().sequence
                        } else { 0u64 }
                        settle(reason)
                        if (originalSequence != 0u64) {
                            abortOriginalSequence(originalSequence)
                        }
                        return true
                    }
                }
                let state = internalRendererSelectionTransferState(sessionToken, transferId())
                if (state[0] != CJGUI_INTERNAL_RENDERER_OK || state[1] != CJGUI_SELECTION_TRANSFER_PENDING) {
                    settle("input_superseded")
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
                    transferId(), deadline)
                if (prepared[0] == CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED) {
                    traceWait("preparation_capacity_retained")
                    return true
                }
                if (prepared[0] == CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED) {
                    // Native proved that only the viewport or backing scale
                    // changed. Retire that preparation and keep this exact
                    // choice until a layout for the new viewport is accepted.
                    deferUntilViewport(request.id)
                    retirePreparation(transferId(), "preparation_viewport_rebase_retained",
                        sessionToken, caretInput, textSelectionTransfer, ownerTurnBudget, traceWait)
                    return true
                }
                if (prepared[0] != CJGUI_INTERNAL_RENDERER_OK) {
                    settle("preparation_invalidated:${prepared[0]}")
                    return true
                }
                if (!prepared[1]) {
                    if (let Some(budget) <- ownerTurnBudget) {
                        let _ = budget.retainPreparedOwner(sessionToken + 0x8000000000000000u64)
                    }
                    traceWait("private_input_preparing")
                    return true
                }
            }
            if (!associateInlineRestore(transferId())) {
                settle("inline_owned_restore_association_refused")
                return true
            }
            // Transfer preparation sees this same request, held on this stack;
            // it is not a competing pending selection. A failed attempt puts
            // it back only while its original owner identity is still current.
            let preparedTransfer = beginTransferInstall()
            let hadPreparedTransfer = preparedTransfer != 0u64
            let attempt = install(ticket, sourceAnchor, sourceFocus, sourceBytes, transferId())
            let installed = attempt.committed
            if (getVariable("CJGUI_SELECTION_ADOPT_TRACE").isSome()) {
                // Named outcome of each install attempt: an attempt that keeps failing on an unchanged
                // scene is what burned the budget and kept every keystroke unclaimed.
                getStdOut().writeln("CJGUI_SEL_RESTORE_ATTEMPT id=${request.id} attempts=${attemptCount()} " +
                    "installed=${installed} committed=${attempt.committed} nativeStatus=${attempt.nativeStatus} " +
                    "restoredA=${attempt.restoredA} scene=${currentSceneVersion()} node=${request.nodeId} " +
                    "sel16=${request.anchor16}:${request.focus16} source=${sourceAnchor}:${sourceFocus}")
                getStdOut().flush()
            }
            resumeAfterTransferInstall(request,
                if (!installed && textSelectionTransfer.prepared().isSome()) { preparedTransfer } else { 0u64 })
            if (installed) {
                settle("installed")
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
                deferAttempt()
                if (let Some(budget) <- ownerTurnBudget) {
                    let _ = budget.retainPreparedOwner(sessionToken + 0x8000000000000000u64)
                }
                traceWait("original_owner_reservation_pending")
            } else if (attempt.nativeStatus == CJGUI_INTERNAL_RENDERER_SCENE_STALE && attempt.restoredA &&
                request.bindingEpoch == currentBinding() &&
                session.selectionTicketMatches(request.semantic) && ticketMatches(ticket)) {
                traceWait("native_input_aborted_pending_retained")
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
                settle("native_refused_${attempt.nativeStatus}")
            } else if (hadPreparedTransfer) {
                settle("selection_not_admitted")
            } else if (request.bindingEpoch == currentBinding() &&
                session.selectionTicketMatches(request.semantic)) {
                traceWait("selection_transfer_pending")
            } else {
                settle("identity_superseded")
            }
            return true
        }
        return false
    }

    private func retirePreparation(transfer: UInt64, reason: String,
        sessionToken: UInt64, caretInput: CjguiWindowCaretInput, textSelectionTransfer: CjguiWindowSelectionTransfer,
        ownerTurnBudget: ?CjguiOwnerTurnBudget, traceWait: (String) -> Unit): Unit {
        if (textSelectionTransfer.abort(transfer, sessionToken, caretInput)) {
            clearTransfer()
            textSelectionTransfer.clearPrepared()
            if (let Some(budget) <- ownerTurnBudget) {
                budget.releasePreparedOwner(sessionToken + 0x8000000000000000u64)
            }
            traceWait( reason)
        } else {
            traceWait( "resource_retirement_retained")
        }
    }

}
