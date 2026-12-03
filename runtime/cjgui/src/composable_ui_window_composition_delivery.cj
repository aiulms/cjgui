package cjgui

/// Routes queued IME phases to the currently bound surface and settles the exact
/// source or presentation receipt that the input phase originally claimed.
class CjguiWindowCompositionDelivery {
    private let composition: CjguiWindowComposition
    private let controller: CjguiComposableUiController
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let instanceToken: Int64
    private let textBinding: CjguiWindowTextBinding
    private let scenes: CjguiWindowScenePublication
    private let projectedFocus: CjguiWindowFocusState
    private let focusPublication: CjguiWindowFocusPublication
    private let selectionReceipts: CjguiWindowSelectionReceipts
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let textOwnerOperations: CjguiWindowTextOwnerOperations
    private let textSessionCounters: CjguiWindowTextSessionCounters
    private let proxyRecovery: CjguiWindowProxyRecovery
    private let localText: CjguiWindowLocalTextState

    init(composition: CjguiWindowComposition, controller: CjguiComposableUiController,
        nativeLifetime: CjguiWindowNativeLifetime, instanceToken: Int64, textBinding: CjguiWindowTextBinding,
        scenes: CjguiWindowScenePublication, projectedFocus: CjguiWindowFocusState,
        focusPublication: CjguiWindowFocusPublication, selectionReceipts: CjguiWindowSelectionReceipts,
        ownerHandoff: CjguiWindowOwnerHandoff, textOwnerOperations: CjguiWindowTextOwnerOperations,
        textSessionCounters: CjguiWindowTextSessionCounters, proxyRecovery: CjguiWindowProxyRecovery,
        localText: CjguiWindowLocalTextState) {
        this.composition = composition
        this.controller = controller
        this.nativeLifetime = nativeLifetime
        this.instanceToken = instanceToken
        this.textBinding = textBinding
        this.scenes = scenes
        this.projectedFocus = projectedFocus
        this.focusPublication = focusPublication
        this.selectionReceipts = selectionReceipts
        this.ownerHandoff = ownerHandoff
        this.textOwnerOperations = textOwnerOperations
        this.textSessionCounters = textSessionCounters
        this.proxyRecovery = proxyRecovery
        this.localText = localText
    }

    @When[os == "macOS"]
    private func finishSourceCompositionWithoutInstall(event: InternalRendererPumpResult, unchanged: Bool): Unit {
        if (event.compositionPhase == 2u32 &&
            Int64(event.nodeKind) == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT && event.compositionId > 0u64) {
            let _ = unsafe { cjgui_internal_renderer_finish_source_composition_without_install(
                nativeLifetime.sessionToken, event.compositionId, event.bindingEpoch, if (unchanged) { 1u8 } else { 0u8 }) }
        }
    }

    @When[os != "macOS"]
    private func finishSourceCompositionWithoutInstall(_: InternalRendererPumpResult, _: Bool): Unit {}

    @When[os == "macOS"]
    private func sourceCompositionHandoffBefore(session: CjguiTextSession, event: InternalRendererPumpResult):
        ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion) {
        if (Int64(event.nodeKind) != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || !nativeLifetime.isOpen ||
            nativeLifetime.closeStopsNewOwnerWork() || ownerHandoff.current().isSome() ||
            projectedFocus.nodeId != textBinding.surface.nodeId || projectedFocus.resourceId != textBinding.surface.resourceId ||
            projectedFocus.nodeKind != textBinding.surface.nodeKind ||
            session.compositionIdValue() != Int64(event.compositionId)) { return None }
        let before = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return None }
        // A drag can advance the source choice without reinstalling its proxy.
        // The private installation is still only a lease for that actual A.
        // Native independently checks this terminal's frozen body and choice.
        let a = match (selectionReceipts.currentSourceLease()) {
            case Some(value) => value
            case None => return None
        }
        let installed = a.sourceSelection
        let context = session.contextEpochValue()
        let mirror = session.mirrorSnapshot()
        if (before.documentId.isEmpty() || before.sessionEpoch <= 0 || context <= 0 ||
            before.version != session.compositionBaseVersionValue() || before.version != session.contentVersion() ||
            before.anchorByte < 0 || before.focusByte < 0 || !mirror.prepared ||
            mirror.contentVersion != before.version || mirror.sourceVersion != before.version ||
            installed.documentId != before.documentId || installed.sessionEpoch != before.sessionEpoch ||
            installed.viewGeneration != before.viewGeneration || installed.version != before.version ||
            installed.revision > before.revision || a.semantic.contextEpoch != context ||
            a.semantic.mirrorRevision != mirror.mirrorRevision || a.targetBody != mirror.text ||
            a.windowSession != nativeLifetime.sessionToken || a.windowInstanceToken != UInt64(instanceToken) ||
            a.targetBindingEpoch != event.bindingEpoch || a.targetNodeId != Int64(event.nodeId) ||
            a.targetResourceId != event.resourceId || a.targetNodeKind != Int64(event.nodeKind) ||
            selectionReceipts.acceptedTransferId(a.targetNodeId, a.targetResourceId) != a.transferId) { return None }
        return Some((before, a))
    }

    @When[os != "macOS"]
    private func sourceCompositionHandoffBefore(_: CjguiTextSession, _: InternalRendererPumpResult):
        ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion) { None }

    @When[os == "macOS"]
    private func settleSourceCompositionSuccessor(session: CjguiTextSession, event: InternalRendererPumpResult,
        receipt: CjguiTextSessionEdit, acknowledged: Bool, beforeVersion: Int64,
        source: ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion)): Unit {
        if (Int64(event.nodeKind) != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || event.compositionId == 0u64) { return }
        if (!receipt.accepted || (receipt.ticket >= 0 && !acknowledged) || event.bindingEpoch != textBinding.nativeEpoch ||
            receipt.contextEpoch != session.contextEpochValue() || receipt.versionAfter != session.contentVersion() ||
            !nativeLifetime.isOpen || nativeLifetime.closeStopsNewOwnerWork()) {
            this.finishSourceCompositionWithoutInstall(event, false)
            return
        }
        if (receipt.versionAfter == beforeVersion) {
            this.finishSourceCompositionWithoutInstall(event, true)
            return
        }
        let (before, installation) = match (source) {
            case Some(value) => value
            case None =>
                ownerHandoff.traceBoundary("source_composition_before_install_unavailable", false)
                this.finishSourceCompositionWithoutInstall(event, false)
                return
        }
        let target = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value
            case None =>
                this.finishSourceCompositionWithoutInstall(event, false)
                return
        }
        if (ownerHandoff.current().isSome() || beforeVersion == Int64.Max || receipt.versionAfter != beforeVersion + 1 ||
            receipt.ticket < 0 || receipt.mirrorRevision != session.mirrorRevisionValue() ||
            session.awaitingCalibration() || target.documentId != before.documentId ||
            target.sessionEpoch != before.sessionEpoch || target.viewGeneration != before.viewGeneration ||
            target.version != receipt.versionAfter || target.anchorByte < 0 || target.focusByte < 0) {
            ownerHandoff.traceBoundary("source_composition_accepted_result_superseded", false)
            this.finishSourceCompositionWithoutInstall(event, false)
            return
        }
        let identity = ownerHandoff.beginSourceComposition(nativeLifetime.sessionToken, instanceToken, event,
            receipt, before, installation)
        if (ownerHandoff.beginStatus() != CJGUI_INTERNAL_RENDERER_OK || identity == 0u64) {
            ownerHandoff.traceBoundary("source_composition_native_begin_refused", false)
            this.finishSourceCompositionWithoutInstall(event, false)
            return
        }
        textOwnerOperations.sealOwnerSelectionHandoff(identity, Some(target), receipt.ticket)
    }

    @When[os != "macOS"]
    private func settleSourceCompositionSuccessor(_: CjguiTextSession, _: InternalRendererPumpResult,
        _: CjguiTextSessionEdit, _: Bool, _: Int64,
        _: ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion)): Unit {}

    @When[os == "macOS"]
    private func isPaintedNativeSourcePreedit(nativeEvent: InternalRendererPumpResult, accepted: Bool,
        turns: CjguiWindowOwnerTurns, transfer: CjguiWindowSelectionTransfer): Bool {
        // The active bounded source adapter has already changed its marked
        // text. Keep owner decisions and wakeups, without rebuilding the scene
        // for each letter. Commits, cancellation and recovery still refresh.
        return accepted && nativeEvent.compositionPhase == 1u32 && nativeEvent.markedStart16 >= 0 &&
            turns.budget.isSome() && transfer.active().isSome() &&
            nativeEvent.bindingEpoch == textBinding.nativeEpoch &&
            Int64(nativeEvent.nodeId) == textBinding.surface.nodeId &&
            nativeEvent.resourceId == textBinding.surface.resourceId &&
            Int64(nativeEvent.nodeKind) == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
            projectedFocus.nodeId == textBinding.surface.nodeId && projectedFocus.resourceId == textBinding.surface.resourceId &&
            projectedFocus.nodeKind == textBinding.surface.nodeKind && !composition.hasPendingDisruption()
    }

    @When[os != "macOS"]
    private func isPaintedNativeSourcePreedit(_: InternalRendererPumpResult, _: Bool,
        _: CjguiWindowOwnerTurns, _: CjguiWindowSelectionTransfer): Bool { false }

    func dispatchInDrain(event: InternalRendererPumpResult, projectionRequested: Bool, turns: CjguiWindowOwnerTurns,
        transfer: CjguiWindowSelectionTransfer): CjguiWindowNativeEventEffect {
        let committed = this.dispatch(event)
        let requiresProjection = projectionRequested || !this.isPaintedNativeSourcePreedit(event, committed, turns, transfer)
        return CjguiWindowNativeEventEffect(applied: committed, projection: requiresProjection)
    }

    func dispatch(nativeEvent: InternalRendererPumpResult): Bool {
        let origin = CjguiPointerPresentationCommitOrigin(nativeLifetime.sessionToken, UInt64(instanceToken),
            nativeEvent.compositionId, nativeEvent.bindingEpoch, nativeEvent.projectionVersion, nativeEvent.nodeId,
            nativeEvent.resourceId, nativeEvent.nodeKind)
        let presentationTerminal = origin.kind == UInt32(CJGUI_COMPOSABLE_UI_TEXT) &&
            (nativeEvent.compositionPhase == 2u32 || nativeEvent.compositionPhase == 3u32)
        let session = match (textBinding.session) {
            case Some(owned) => owned
            case None =>
                this.finishSourceCompositionWithoutInstall(nativeEvent, false)
                if (presentationTerminal) { composition.refusePointerPresentationTerminal(origin) }
                return false
        }
        if (nativeEvent.bindingEpoch != textBinding.nativeEpoch) {
            // 换绑/销毁前入队的旧组合相位：新会话不能继承旧代次的坐标与草稿。
            composition.recordStale("composition_stale_binding")
            this.finishSourceCompositionWithoutInstall(nativeEvent, false)
            if (presentationTerminal) { composition.refusePointerPresentationTerminal(origin) }
            return false
        }
        let sourceSurface = Int64(nativeEvent.nodeId) == textBinding.surface.nodeId &&
            nativeEvent.resourceId == textBinding.surface.resourceId &&
            Int64(nativeEvent.nodeKind) == textBinding.surface.nodeKind
        let presentationSurface = Int64(nativeEvent.nodeId) == textBinding.presentation.nodeId &&
            nativeEvent.resourceId == textBinding.presentation.resourceId &&
            Int64(nativeEvent.nodeKind) == CJGUI_COMPOSABLE_UI_TEXT
        if (!sourceSurface && !presentationSurface) {
            composition.recordStale("composition_node_mismatch")
            this.finishSourceCompositionWithoutInstall(nativeEvent, false)
            if (presentationTerminal) { composition.refusePointerPresentationTerminal(origin) }
            return false
        }
        if (presentationSurface) {
            let sourceEpoch = textBinding.sourceEpoch
            let sourceContext = session.contextEpochValue()
            let before: ?CjguiInstalledSelectionCompletion = if (nativeEvent.compositionPhase == 2u32) {
                selectionReceipts.currentInstallation()
            } else { None }
            return composition.routePresentation(session, nativeEvent, nativeLifetime.sessionToken, scenes.input,
                { => CjguiWindowCompositionSurfaceFacts(textBinding.presentation.sceneVersion, textBinding.nativeEpoch,
                    projectedFocus.selectionStart, projectedFocus.selectionEnd) },
                { node, start, end, version => this.mapPresentationCompositionRange(node, start, end, version) },
                { decision => textSessionCounters.noteDecision(decision) },
                { decision, acknowledged, beforeVersion, selected, semantic =>
                    if (origin.session == nativeLifetime.sessionToken && textBinding.sourceEpoch == sourceEpoch &&
                        sourceContext == semantic.contextEpoch && textBinding.matchesSession(session)) {
                        let accepted = composition.acceptPointerPresentationCommit(origin, decision, acknowledged, beforeVersion,
                            selected, semantic)
                        if (accepted && decision.reason == CJGUI_RANGE_TEXT_REASON_COMPOSITION_NO_CHANGE) {
                            if (let Some(prior) <- before) {
                                if (let Some(current) <- selectionReceipts.currentInstallation()) {
                                    composition.completeUnchangedPointerPresentation(prior, current)
                                }
                            }
                        }
                    } else { composition.refusePointerPresentationTerminal(origin) } },
                { => composition.refusePointerPresentationTerminal(origin) },
                { => let _ = composition.cancelNative(nativeLifetime) },
                { => proxyRecovery.schedule(textBinding.presentation.nodeId, textBinding.presentation.resourceId,
                    CJGUI_COMPOSABLE_UI_TEXT, textBinding.nativeEpoch) })
        }
        return composition.routeSource(session, nativeEvent, nativeLifetime.sessionToken,
            { => this.sourceCompositionHandoffBefore(session, nativeEvent) },
            { => this.finishSourceCompositionWithoutInstall(nativeEvent, false) },
            { decision, accepted, acknowledged, beforeVersion, source, canRetain =>
                this.finishSourceCompositionTerminal(session, nativeEvent, decision, accepted,
                    acknowledged, beforeVersion, source, canRetain) },
            { decision => textSessionCounters.noteDecision(decision) },
            { => let _ = composition.cancelNative(nativeLifetime) },
            { => this.scheduleCompositionProxyRecovery()
                localText.clearPending() })
    }

    private func mapPresentationCompositionRange(node: CjguiComposableUiLayoutNode, start: Int64, end: Int64,
        version: Int64): CjguiMappedCompositionRange {
        return match (controller as CjguiComposableUiCompositionRangeProvider) {
            case Some(provider) => provider.prepareCompositionSourceRange(node, start, end, version)
            case None => CjguiMappedCompositionRange(None, reason: "visual_mapper_missing")
        }
    }

    private func finishSourceCompositionTerminal(session: CjguiTextSession, nativeEvent: InternalRendererPumpResult,
        decision: CjguiTextSessionEdit, accepted: Bool, acknowledged: Bool, beforeVersion: Int64,
        source: ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion), canRetainSourceTerminal: Bool): Unit {
        if (accepted && nativeEvent.bindingEpoch == textBinding.nativeEpoch &&
            projectedFocus.nodeId == textBinding.surface.nodeId && projectedFocus.resourceId == textBinding.surface.resourceId &&
            projectedFocus.nodeKind == textBinding.surface.nodeKind && nativeEvent.selectionStart <= nativeEvent.selectionEnd &&
            nativeEvent.selectionEnd != UInt32.Max) {
            // The terminal carries the native UTF-16 selection after insertion.
            // Marked updates carry preedit-relative coordinates and leave this projection alone.
            let focused = scenes.input.nodeForId(projectedFocus.nodeId)
            if (focused.nodeId == projectedFocus.nodeId && focused.resourceId == projectedFocus.resourceId &&
                focused.nodeKind == projectedFocus.nodeKind) {
                focusPublication.rememberInteraction(focused, 33, Int64(nativeEvent.selectionStart), Int64(nativeEvent.selectionEnd))
            }
        }
        if (canRetainSourceTerminal) {
            this.settleSourceCompositionSuccessor(session, nativeEvent, decision, acknowledged, beforeVersion, source)
        } else {
            this.finishSourceCompositionWithoutInstall(nativeEvent, false)
        }
    }

    /// 组字拒绝后的代理恢复意图：复用范围编辑的同一槽位与同一条恢复路径
    /// （`recoverRefusedRangeTextProxy`），目标是声明节点在最近场景里的 accepted 值。
    private func scheduleCompositionProxyRecovery(): Unit {
        proxyRecovery.schedule(textBinding.surface.nodeId, textBinding.surface.resourceId,
            textBinding.surface.nodeKind, textBinding.nativeEpoch)
    }
}
