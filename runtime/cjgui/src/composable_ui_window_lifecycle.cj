package cjgui

import std.env.*

/// Resets the per-session scene, input and display state at the native open and destroy boundaries.
class CjguiWindowSessionReset {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let transferLedger: CjguiComposableUiTransferLedger
    private let scenes: CjguiWindowScenePublication
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let scrollState: CjguiWindowScrollState
    private let projectionFailure: CjguiWindowProjectionFailure
    private let refreshState: CjguiWindowRefreshState
    private let eventSchedule: CjguiWindowEventSchedule
    private let startup: CjguiWindowStartupProgress
    private let displayEffects: CjguiWindowDisplayProgressState
    private let windowBackground: CjguiWindowBackgroundState
    private let diagnostics: CjguiWindowDiagnostics
    private let closeRequests: CjguiWindowCloseRequests
    private let passMetrics: CjguiWindowPassMetrics
    private let layoutPreparation: CjguiWindowLayoutPreparation
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let pointerCapture: CjguiWindowPointerCapture
    private let hoverState: CjguiWindowHoverState
    private let pressState: CjguiWindowPressState
    private let textMeasurerState: CjguiWindowTextMeasurerState
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let motionClock: CjguiWindowAnimationClock
    private let interactionPaint: CjguiWindowInteractionPaint
    private let projectedFocus: CjguiWindowFocusState
    private let localText: CjguiWindowLocalTextState
    private let pointerInput: CjguiWindowPointerInput
    private let pointerAccess: CjguiWindowPointerContext
    private let focusPublication: CjguiWindowFocusPublication
    private let layerFocus: CjguiWindowLayerFocus
    private let pageFocus: CjguiWindowPageFocus

    init(nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome, transferLedger:
        CjguiComposableUiTransferLedger, scenes: CjguiWindowScenePublication, acceptedSemanticBindings:
        CjguiWindowSemanticBindings, scrollState: CjguiWindowScrollState, projectionFailure:
        CjguiWindowProjectionFailure, refreshState: CjguiWindowRefreshState, eventSchedule:
        CjguiWindowEventSchedule, startup: CjguiWindowStartupProgress, displayEffects:
        CjguiWindowDisplayProgressState, windowBackground: CjguiWindowBackgroundState, diagnostics:
        CjguiWindowDiagnostics, closeRequests: CjguiWindowCloseRequests, passMetrics:
        CjguiWindowPassMetrics, layoutPreparation: CjguiWindowLayoutPreparation, projectionRevisions:
        CjguiWindowProjectionRevisions, pointerCapture: CjguiWindowPointerCapture, hoverState:
        CjguiWindowHoverState, pressState: CjguiWindowPressState, textMeasurerState:
        CjguiWindowTextMeasurerState, identityRegistry: CjguiComposableUiIdentityRegistry, animationDriver:
        CjguiComposableUiAnimationDriver, motionClock: CjguiWindowAnimationClock, interactionPaint:
        CjguiWindowInteractionPaint, projectedFocus: CjguiWindowFocusState, localText:
        CjguiWindowLocalTextState, pointerInput: CjguiWindowPointerInput, pointerAccess:
        CjguiWindowPointerContext, focusPublication: CjguiWindowFocusPublication, layerFocus:
        CjguiWindowLayerFocus, pageFocus: CjguiWindowPageFocus) {
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.transferLedger = transferLedger
        this.scenes = scenes
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.scrollState = scrollState
        this.projectionFailure = projectionFailure
        this.refreshState = refreshState
        this.eventSchedule = eventSchedule
        this.startup = startup
        this.displayEffects = displayEffects
        this.windowBackground = windowBackground
        this.diagnostics = diagnostics
        this.closeRequests = closeRequests
        this.passMetrics = passMetrics
        this.layoutPreparation = layoutPreparation
        this.projectionRevisions = projectionRevisions
        this.pointerCapture = pointerCapture
        this.hoverState = hoverState
        this.pressState = pressState
        this.textMeasurerState = textMeasurerState
        this.identityRegistry = identityRegistry
        this.animationDriver = animationDriver
        this.motionClock = motionClock
        this.interactionPaint = interactionPaint
        this.projectedFocus = projectedFocus
        this.localText = localText
        this.pointerInput = pointerInput
        this.pointerAccess = pointerAccess
        this.focusPublication = focusPublication
        this.layerFocus = layerFocus
        this.pageFocus = pageFocus
    }

    func resetOpenedSurface(): Unit {
        // Native delivery ordinals belong to one renderer session. The
        // retained receipts/revision remain on this window object so an old
        // (session, event) can be read independently after restart.
        transferLedger.resetDeliveryOrdinal()
        // A reopened native session owns no prior scene snapshot. Retaining
        // the old Cangjie scene here could make `sameRenderedScene` suppress
        // the initial staging/submission into an empty new Metal view.
        scenes.resetForOpen()
        acceptedSemanticBindings.clear()
        scrollState.clearWheelBindings()
        nativeOutcome.recordFailure("none")
        projectionFailure.rememberReportedReason("")
        refreshState.recordReason("none")
        eventSchedule.resetDeferredWork()
        startup.clearFailure()
        startup.recordPhase("viewport")
        displayEffects.acceptScene(0)
        windowBackground.reset()
        displayEffects.clearSubmittedScene()
        projectionFailure.clearEffectPath()
        displayEffects.recordSubmittedFrame(-1)
        displayEffects.reset()
        diagnostics.resetForOpen()
        closeRequests.resetObservation()
        diagnostics.disableSceneWriteTrace()
        displayEffects.clearFullSubmissionSnapshot()
        passMetrics.reset()
        layoutPreparation.resetWorkerStartCount()
        projectionRevisions.resetForOpen()
        pointerCapture.resetForSession()
        hoverState.clearNode()
        pressState.resetForOpen()
        textMeasurerState.resetForSession(nativeLifetime.sessionToken)
        layoutPreparation.resetCache()
        identityRegistry.clear()
    }

    func retireClosedSurface(): Unit {
        // P2：窗口实例不再存在，所有动效绑定与帧请求在此终止；旧完成不会落
        // 到任何后续实例。
        animationDriver.cancelAll()
        motionClock.setMotionTickHandler(None)
        interactionPaint.retireSession()
        nativeLifetime.publishWindowIdentity("")
        scenes.retireInput()
        acceptedSemanticBindings.clear()
        scrollState.clearWheelBindings()
        projectedFocus.clear()
        localText.clearPending()
        localText.clearContinuation()
        pointerInput.clearPointerCapture(pointerAccess)
        hoverState.clearNode()
        pressState.retire()
        focusPublication.resetInteraction()
        layerFocus.resetAcceptedLayers()
        // The window's accepted pages end here, so their focus/selection bookmarks
        // are released with the rest of its per-session view state.
        pageFocus.clearPages()
        refreshState.pause("none")
        displayEffects.acceptScene(0)
        displayEffects.clearSubmittedScene()
        projectionFailure.clearEffectPath()
        displayEffects.recordSubmittedFrame(-1)
        displayEffects.reset()
        textMeasurerState.resetForSession(CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
        layoutPreparation.resetCache()
        identityRegistry.clear()
    }
}

/// Opens the surface and observes the first projection while the window runs its normal refresh turn.
class CjguiWindowStartupSequence {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let nativeSurface: CjguiWindowNativeSurface
    private let startup: CjguiWindowStartupProgress
    private let ownerTurns: CjguiWindowOwnerTurns
    private let diagnostics: CjguiWindowDiagnostics
    private let scenes: CjguiWindowScenePublication
    private let refreshState: CjguiWindowRefreshState
    private let presentSettlement: CjguiWindowPresentSettlement
    private let layoutPreparation: CjguiWindowLayoutPreparation
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let sessionReset: CjguiWindowSessionReset
    private let sessionRetirement: CjguiWindowSessionRetirement

    init(nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome, nativeSurface:
        CjguiWindowNativeSurface, startup: CjguiWindowStartupProgress, ownerTurns: CjguiWindowOwnerTurns,
        diagnostics: CjguiWindowDiagnostics, scenes: CjguiWindowScenePublication, refreshState:
        CjguiWindowRefreshState, presentSettlement: CjguiWindowPresentSettlement, layoutPreparation:
        CjguiWindowLayoutPreparation, projectionRefresh: CjguiWindowProjectionRefresh, sessionReset:
        CjguiWindowSessionReset, sessionRetirement: CjguiWindowSessionRetirement) {
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.nativeSurface = nativeSurface
        this.startup = startup
        this.ownerTurns = ownerTurns
        this.diagnostics = diagnostics
        this.scenes = scenes
        this.refreshState = refreshState
        this.presentSettlement = presentSettlement
        this.layoutPreparation = layoutPreparation
        this.projectionRefresh = projectionRefresh
        this.sessionReset = sessionReset
        this.sessionRetirement = sessionRetirement
    }

    func existingStartOutcome(): ?CjguiComposableUiWindowStartOutcome {
        if (!nativeLifetime.canStart()) { return Some(StartFailed) }
        if (nativeLifetime.isOpen) {
            if (isStartingPending()) { return Some(StartAcceptedPending) }
            if (isStartingPreparing()) { return Some(StartPreparing) }
            return Some(StartReady)
        }
        if (!nativeSurface.validConfiguration()) { return Some(StartFailed) }
        return None
    }

    func beginTurn(): ?CjguiWindowStartupTurn {
        let turn = CjguiWindowStartupTurn(ownerTurns, diagnostics)
        if (!turn.available) {
            startup.recordStartFailure("owner_turn_unavailable")
            return None
        }
        return Some(turn)
    }

    func openForStartup(turn: CjguiWindowStartupTurn): Bool {
        turn.beginTrace(nativeLifetime)
        match (nativeSurface.create()) {
            case CjguiNativeSurfaceStart.Failed => return false
            case CjguiNativeSurfaceStart.Discard(reason) => sessionRetirement.discardSession(reason); return false
            case CjguiNativeSurfaceStart.Created => ()
        }
        sessionReset.resetOpenedSurface()
        if (cjguiOrdinaryOwnerCostObservation.enabled) {
            let _ = diagnostics.configureWorkload(nativeLifetime, ownerTurns, true)
            let _ = diagnostics.configureTiming(nativeLifetime, ownerTurns, true)
        }
        projectionRefresh.request(reason: "request_changed")
        return true
    }

    func finishInitialProjection(refreshedAtStart: Bool): CjguiComposableUiWindowStartOutcome {
        if (!refreshedAtStart) {
            // A1：首帧 PENDING 不是启动失败。native 已受理首帧票据（终态未定），
            // 会话与原事务保留，宿主继续泵送至 Ready/失败；不得 discard——
            // 那会让 native 票据变成不可寻址的孤儿。
            var pendingNow = false
            match (presentSettlement.pending()) {
                case Some(_) => pendingNow = true
                case None => pendingNow = false
            }
            if (nativeLifetime.isOpen && pendingNow) {
                startup.acceptPendingFirstFrame()
                startup.recordPhase("starting_pending")
                startup.clearFailure()
                return StartAcceptedPending
            }
            // A cold layout may have yielded before any native scene ticket
            // exists. This is a live empty initial surface, not an accepted
            // first frame; normal owner turns continue the retained request.
            if (nativeLifetime.isOpen && refreshState.requested && startup.failure == "none" &&
                nativeOutcome.failure == "none") {
                startup.recordPhase(if (layoutPreparation.staticLayout().isSome()) {
                    "starting_preparation"
                } else {
                    "starting_preparation_deferred"
                })
                return StartPreparing
            }
            startup.recordUnexplainedStartupFailure()
            sessionRetirement.discardSession("start_refresh_failed")
            return StartFailed
        }
        return StartReady
    }

    func isStartingPending(): Bool {
        return nativeLifetime.isOpen && startup.pending
    }

    func isStartingPreparing(): Bool {
        return nativeLifetime.isOpen && scenes.rendered.version <= 0 && refreshState.requested &&
            startup.failure == "none" && nativeOutcome.failure == "none" && !presentSettlement.hasPending()
    }
}

/// Keeps native destroy and managed resource retirement on the same close path.
class CjguiWindowSessionRetirement {
    private let activationPrefix: CjguiMacActivationPrefixGate
    private let projectionFailure: CjguiWindowProjectionFailure
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let controller: CjguiComposableUiController
    private let closeRequests: CjguiWindowCloseRequests
    private let exitReadiness: CjguiWindowExitReadiness
    private let fileChoice: CjguiComposableUiFileChoice
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let pointerInput: CjguiWindowPointerInput
    private let viewState: CjguiWindowViewState
    private let scrollState: CjguiWindowScrollState
    private let transferLedger: CjguiComposableUiTransferLedger
    private let textSessionLifecycle: CjguiWindowTextSessionLifecycle
    private let sessionReset: CjguiWindowSessionReset

    init(nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome, controller:
        CjguiComposableUiController, closeRequests: CjguiWindowCloseRequests, exitReadiness:
        CjguiWindowExitReadiness, fileChoice: CjguiComposableUiFileChoice, selectionRestoration:
        CjguiWindowSelectionRestoreLifecycle, candidateCancellation: CjguiWindowCandidateCancellation,
        projectionRefresh: CjguiWindowProjectionRefresh, pointerInput: CjguiWindowPointerInput, viewState:
        CjguiWindowViewState, scrollState: CjguiWindowScrollState, transferLedger:
        CjguiComposableUiTransferLedger, textSessionLifecycle: CjguiWindowTextSessionLifecycle,
        sessionReset: CjguiWindowSessionReset,
        activationPrefix: CjguiMacActivationPrefixGate, projectionFailure: CjguiWindowProjectionFailure) {
        this.activationPrefix = activationPrefix
        this.projectionFailure = projectionFailure
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.controller = controller
        this.closeRequests = closeRequests
        this.exitReadiness = exitReadiness
        this.fileChoice = fileChoice
        this.selectionRestoration = selectionRestoration
        this.candidateCancellation = candidateCancellation
        this.projectionRefresh = projectionRefresh
        this.pointerInput = pointerInput
        this.viewState = viewState
        this.scrollState = scrollState
        this.transferLedger = transferLedger
        this.textSessionLifecycle = textSessionLifecycle
        this.sessionReset = sessionReset
    }


    func finishNativePumpFailure(kind: UInt32, status: Int32): Bool {
        if (kind == 1u32) {
            closeRequests.observeCloseEvent(Int64(kind), status)
            this.discardSession("pump_session_closed")
            return nativeLifetime.isOpen
        }
        activationPrefix.cancel()
        if (status == CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD) {
            // AppKit refused before reading the FIFO or touching the session.
            // Accepted state stays available for the next legal owner turn.
            nativeOutcome.recordFailure("not_main_thread")
            return nativeLifetime.isOpen
        }
        if (!isRecoverableNativeStatus(status)) {
            closeRequests.observeCloseEvent(Int64(kind), status)
            this.discardSession("pump_native_status")
            return nativeLifetime.isOpen
        }
        let _ = projectionFailure.noteRefreshFailure(status)
        return true
    }

    func discardSession(reason: String) {
        selectionRestoration.retireModalForWindowClose()
        candidateCancellation.cancel("window_close")
        if (!selectionRestoration.finishPendingForWindowClose()) {
            nativeLifetime.deferDiscard(reason)
            return
        }
        // Destroy is the commit boundary for closing. A rejected destroy still
        // owns its accepted scene, mutable views, participant resources and
        // native session; no other window may claim them until it succeeds.
        if (nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            let _ = cjguiDrainSourceInstallRecoveryLog(nativeLifetime, controller)
            let status = internalRendererDestroy(nativeLifetime.sessionToken)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                let _ = cjguiDrainSourceInstallRecoveryLog(nativeLifetime, controller)
                // A1：destroy 被拒绝（结算槽有未确认票据）。保留 session token
                // 与窗口状态，记录重试原因；结算 + ACK 完成后重试本 discard。
                // 不能无视拒绝清 token——那会让 native 会话变成不可寻址的孤儿。
                nativeOutcome.recordStatus(status)
                nativeLifetime.deferDiscard(reason)
                return
            }
        }
        this.retireAfterNativeDestroy(reason)
    }

    private func retireAfterNativeDestroy(reason: String): Unit {
        fileChoice.retire()
        closeRequests.clearDecisions()
        nativeLifetime.completeDiscard()
        closeRequests.recordFirstRetirement(reason)
        nativeLifetime.retireNativeIdentity()
        if (let Some(lifecycle) <- (controller as CjguiComposableUiWindowCloseLifecycle)) {
            try {
                lifecycle.windowCloseDidCommit()
            } catch (error: Exception) {
                nativeOutcome.recordFailure("window_close_lifecycle_exception")
                closeRequests.recordLifecycleFailure()
                getStdOut().writeln("CJGUI_WINDOW_CLOSE_LIFECYCLE_ERROR reason=window_close_lifecycle_exception")
                getStdOut().flush()
            }
        }
        pointerInput.retireBeginFrames()
        viewState.discardStagedLayoutFacts()
        // H2：窗口的滚动活动随窗口终结（Surface 退役 / 停机 / 正常关闭同一条
        // 出口）。所有权与 native 销毁仍按既有规则释放。
        scrollState.stopWindowActivities()
        scrollState.clearAcceptedActivities()
        // The native session is gone: accepted view and participant holds may
        // now be released exactly once, including the no-token startup path.
        viewState.releaseOwnedViewStateOwnership()
        let disposeParticipant = controller as CjguiComposableUiSceneRefreshParticipant
        if (let Some(value) <- disposeParticipant) {
            try {
                value.disposeSceneRefreshResources()
            } catch (error: Exception) {
                nativeOutcome.recordFailure("participant_dispose_exception")
            }
        }
        transferLedger.closeSession(nativeLifetime.windowIdentity, nativeLifetime.isOpen)
        // 窗口的 native 会话已经销毁：正文会话随窗口失效（保留引用的一方之后
        // 具名拒绝），声明与代次一并作废，不留任何对新会话有效的旧身份。
        textSessionLifecycle.releaseTextSession()
        sessionReset.retireClosedSurface()
    }

    func finishCommittedApplicationExit(token: UInt64): Bool {
        if (!nativeLifetime.matchesCommittedRetirement(token)) { return false }
        this.retireAfterNativeDestroy("application_exit_committed")
        nativeLifetime.completeCommittedRetirement()
        return true
    }

    func close() {
        match (closeRequests.commitIfReady(exitReadiness)) {
            case CjguiWindowCloseCommit.Wait => ()
            case CjguiWindowCloseCommit.Discard => this.discardSession("close")
            case CjguiWindowCloseCommit.Retire => this.retireAfterNativeDestroy("close")
        }
    }

    func requestCloseFromApplication(): Bool {
        return this.applyCloseDecision(closeRequests.requestFromApplication())
    }

    func serviceDeferredHostCloseDecision(): Bool {
        return this.applyCloseDecision(closeRequests.serviceHostDecision(exitReadiness))
    }

    func canProjectAfterSettlement(): Bool {
        if (!nativeLifetime.isOpen) {
            return false
        }
        // A prior destroy rejection leaves the native session and all accepted
        // resources with this window. Retry that exact close before any new
        // viewport, candidate or animation work on a legal owner turn.
        if (nativeLifetime.discardReason.size > 0) {
            this.discardSession(nativeLifetime.discardReason)
            return false
        }
        if (nativeLifetime.hasCloseIntent) {
            if (nativeLifetime.isOpen) {
                internalRendererRequestCloseBeforeDestroy(nativeLifetime.sessionToken)
            }
            this.discardSession("close_after_settlement")
            return false
        }
        return true
    }

    func resumeDiscardAfterPresent(): Unit {
        if (nativeLifetime.discardReason == "") { return }
        let reason = nativeLifetime.takeDiscardRetry()
        this.discardSession(reason)
    }

    private func applyCloseDecision(decision: CjguiWindowCloseDecision): Bool {
        match (decision) {
            case CjguiWindowCloseDecision.Commit =>
                this.close()
                return true
            case CjguiWindowCloseDecision.Refresh =>
                projectionRefresh.request(reason: "request_changed")
                return false
            case CjguiWindowCloseDecision.Pending => return true
            case CjguiWindowCloseDecision.Refused => return false
        }
    }
}
