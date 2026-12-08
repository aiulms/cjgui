package cjgui

import cjgui_shared_operation_core.CjguiSharedOperationFrame
import std.env.*

/// Owned-text horizontal navigation, plain-selection proxy synchronisation,
/// and terminal Present selection-handoff retirement.
///
/// The window supplies live input facts at the original call sites. It
/// coordinates focus, native synchronization and owner callbacks.

/// The owned text surface: the exact input-node identity the window's session
/// is bound to. One rule answers both questions every sync helper asks —
/// whether an accepted-layout node is still this surface, and whether the
/// window's real responder is still on it.
struct CjguiOwnedTextSurface {
    let nodeId: Int64
    let resourceId: Int64
    let nodeKind: Int64

    init(nodeId: Int64, resourceId: Int64, nodeKind: Int64) {
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.nodeKind = nodeKind
    }

    func matches(node: CjguiComposableUiLayoutNode): Bool {
        return node.nodeId == nodeId && node.resourceId == resourceId && node.nodeKind == nodeKind
    }

    func hasFocus(focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64): Bool {
        return focusedNodeId == nodeId && focusedResourceId == resourceId && focusedNodeKind == nodeKind
    }
}

struct CjguiPresentationTextSurface {
    let nodeId: Int64
    let resourceId: Int64
    let sceneVersion: Int64

    init(nodeId: Int64, resourceId: Int64, sceneVersion: Int64) {
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.sceneVersion = sceneVersion
    }

    static func absent(): CjguiPresentationTextSurface {
        return CjguiPresentationTextSurface(-1, -1, -1)
    }
}

/// The source session and the native surface that currently receives input.
/// Presentation changes may advance the native binding while the logical
/// source remains live.
class CjguiWindowTextBinding {
    private var rangeDeltaEnabled = false
    private var sourceSession: ?CjguiTextSession = None
    private var sourceGeneration: UInt64 = 0u64
    private var sourceIdentity = CjguiOwnedTextSurface(-1, -1, -1)
    private var rendererBindingEpoch: UInt64 = 0u64
    private var presentationValue = CjguiPresentationTextSurface.absent()
    private var installedChoice: ?CjguiInstalledPresentationChoice = None
    // The presentation an accepted scene released while the window focus named
    // it. Only the empty-source restore at that same scene reads this record.
    private var releasedFocusNode: Int64 = -1
    private var releasedFocusResource: Int64 = -1
    private var releasedFocusScene: Int64 = -1

    prop nativeEpoch: UInt64 { get() { return rendererBindingEpoch } }
    prop presentation: CjguiPresentationTextSurface { get() { return presentationValue } }
    prop session: ?CjguiTextSession { get() { return sourceSession } }
    prop sourceEpoch: UInt64 { get() { return sourceGeneration } }
    prop surface: CjguiOwnedTextSurface { get() { return sourceIdentity } }

    func notePresentationReleasedWithFocus(nodeId: Int64, resourceId: Int64, sceneVersion: Int64): Unit {
        releasedFocusNode = nodeId
        releasedFocusResource = resourceId
        releasedFocusScene = sceneVersion
    }

    func presentationReleasedWithFocus(nodeId: Int64, resourceId: Int64, sceneVersion: Int64): Bool {
        return releasedFocusScene >= 0 && releasedFocusScene == sceneVersion &&
            releasedFocusNode == nodeId && releasedFocusResource == resourceId
    }

    private func forgetPresentationReleasedWithFocus(): Unit { releasedFocusScene = -1 }

    prop rangeDeltaDeliveryEnabled: Bool { get() { return rangeDeltaEnabled } }

    func recordRangeDeltaDeliveryEnabled(enabled: Bool): Unit { rangeDeltaEnabled = enabled }

    func rejectCapturedLegacyRange(nativeEvent: InternalRendererPumpResult): Bool {
        // Windows keyboard edits carry the binding that owned their value
        // and UTF-16 range at capture time. Binding retirement can happen
        // before this queued event is consumed, so retire it here rather
        // than letting a controller reinterpret stale coordinates.
        // A sealed installed-range input names the actual presentation
        // proxy, which need not be the source mirror node. Its complete
        // receipt is settled below before legacy scene/binding routing.
        if (!nativeEvent.installedRangeOwned && nativeEvent.bindingEpoch != 0u64) {
            // Linux 本阶段没有 installed-range 家族：呈现面（presentation）的旧式
            // 范围事件带同一个已声明绑定纪元，并指向呈现节点。它属于本绑定的呈现
            // 消费者，不是借用来源镜像坐标的外来事件；routeRangeEdit 的呈现分支
            // 用 continuation 再核对一次，这里只为它放行准入。
            let presentationIdentity = this.presentation.nodeId >= 0 &&
                Int64(nativeEvent.nodeId) == this.presentation.nodeId &&
                nativeEvent.resourceId == this.presentation.resourceId &&
                Int64(nativeEvent.nodeKind) == CJGUI_COMPOSABLE_UI_TEXT
            let sourceIdentity = Int64(nativeEvent.nodeId) == this.surface.nodeId &&
                nativeEvent.resourceId == this.surface.resourceId &&
                Int64(nativeEvent.nodeKind) == this.surface.nodeKind
            if (nativeEvent.bindingEpoch != this.nativeEpoch || this.session.isNone() ||
                (!sourceIdentity && !presentationIdentity)) {
                if (getVariable("CJGUI_RANGE_ROUTE_TRACE").isSome()) {
                    println("CJGUI_EVENT51_IDENTITY_DROP evEpoch=${nativeEvent.bindingEpoch} " +
                        "ownedEpoch=${this.nativeEpoch} node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
                        "owned=${this.surface.nodeId}:${this.surface.resourceId}:${this.surface.nodeKind} " +
                        "presented=${this.presentation.nodeId}:${this.presentation.resourceId}")
                }
                return true
            }
        }
        return false
    }

    func matchesSession(expected: CjguiTextSession): Bool {
        if (let Some(current) <- sourceSession) {
            return refEq(current, expected)
        }
        return false
    }

    func textSessionRecoveryDraft(): ?CjguiTextSessionRecoveryDraft {
        return match (this.session) {
            case Some(session) => session.recoveryDraftValue()
            case None => None
        }
    }

    func textSessionRecoveryDrafts(): Array<CjguiTextSessionRecoveryDraft> {
        return match (this.session) {
            case Some(session) => session.recoveryDraftsValue()
            case None => Array<CjguiTextSessionRecoveryDraft>()
        }
    }

    func textSessionRecoveryDraftsDisplaced(): Int64 {
        return match (this.session) {
            case Some(session) => session.recoveryDraftsDisplacedCount()
            case None => 0
        }
    }

    func publishSource(session: CjguiTextSession, nodeId: Int64, resourceId: Int64, nodeKind: Int64): Unit {
        sourceSession = Some(session)
        sourceGeneration += 1u64
        sourceIdentity = CjguiOwnedTextSurface(nodeId, resourceId, nodeKind)
    }

    func retireSession(): Unit {
        sourceSession = None
        sourceGeneration += 1u64
        installedChoice = None
        forgetPresentationReleasedWithFocus()
    }

    // The window clears its accepted geometry between the two retire steps.
    func clearSourceIdentity(): Unit {
        sourceIdentity = CjguiOwnedTextSurface(-1, -1, -1)
    }

    func nativeDeclaration(): (Bool, UInt64, Int64, UInt32) {
        if (sourceSession.isNone() || sourceIdentity.nodeId == 0 || sourceIdentity.nodeKind < 0) {
            return (false, 0u64, -1, 0u32)
        }
        if (presentationValue.nodeId >= 0) {
            return (true, UInt64(presentationValue.nodeId), presentationValue.resourceId, UInt32(CJGUI_COMPOSABLE_UI_TEXT))
        }
        return (true, UInt64(sourceIdentity.nodeId), sourceIdentity.resourceId, UInt32(sourceIdentity.nodeKind))
    }

    func advanceNativeEpoch(): Unit { rendererBindingEpoch += 1u64 }

    /// The native declaration uses this target before its scene is published.
    func stagePresentationTarget(nodeId: Int64, resourceId: Int64): Bool {
        if (presentationValue.nodeId == nodeId && presentationValue.resourceId == resourceId) { return false }
        presentationValue = CjguiPresentationTextSurface(nodeId, resourceId, presentationValue.sceneVersion)
        advanceNativeEpoch()
        // A successor presentation takes the focus handoff from here.
        forgetPresentationReleasedWithFocus()
        return true
    }

    func recordPresentationScene(sceneVersion: Int64): Unit {
        presentationValue = CjguiPresentationTextSurface(presentationValue.nodeId, presentationValue.resourceId,
            sceneVersion)
    }

    /// A refused declaration clears its target and retains the prior scene version.
    func refusePresentationTarget(): Unit {
        presentationValue = CjguiPresentationTextSurface(-1, -1, presentationValue.sceneVersion)
        advanceNativeEpoch()
    }

    func recordPresentationSurface(surface: CjguiPresentationTextSurface): Unit { presentationValue = surface }
    func clearPresentation(): Unit {
        presentationValue = CjguiPresentationTextSurface.absent()
        installedChoice = None
    }

    func adoptSelectionReceipt(bindingEpoch: UInt64, surface: CjguiPresentationTextSurface): Unit {
        rendererBindingEpoch = bindingEpoch
        recordPresentationSurface(surface)
    }

    func beginSourceHandoff(bindingEpoch: UInt64): (UInt64, CjguiPresentationTextSurface) {
        let prior = (rendererBindingEpoch, presentationValue)
        adoptSelectionReceipt(bindingEpoch, CjguiPresentationTextSurface.absent())
        installedChoice = None
        return prior
    }

    /// Remember the owner choice a presentation TEXT proxy shows selected, with
    /// the node-local range the window installed for it. A platform that
    /// captures installed-range input proves the same choice natively, so only
    /// the others keep this record. A collapsed install is an ordinary caret.
    func recordInstalledPresentationChoice(nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        value: String, start16: Int64, end16: Int64, session: CjguiTextSession): Unit {
        if (internalRendererInstalledRangeSupported() || start16 >= end16) {
            installedChoice = None
            return
        }
        installedChoice = Some(CjguiInstalledPresentationChoice(nodeId, resourceId, nodeKind, value,
            start16, end16, session.freezeSelectionTicket()))
    }

    /// The installed owner choice one node-local range event replaces, or None
    /// for any other presentation edit: a caret insertion, a range inside the
    /// fragment, or a choice the owner has since changed.
    func installedChoiceReplacedBy(continuation: CjguiComposableUiLayoutNode,
        nativeEvent: InternalRendererPumpResult, session: CjguiTextSession): ?CjguiInstalledPresentationChoice {
        if (internalRendererInstalledRangeSupported() || nativeEvent.installedRangeOwned) { return None }
        let choice = match (installedChoice) {
            case Some(value) => value
            case None => return None
        }
        if (choice.replacedBy(session, continuation.nodeId, continuation.resourceId, continuation.nodeKind,
            continuation.value, Int64(nativeEvent.selectionStart), Int64(nativeEvent.selectionEnd))) {
            return Some(choice)
        }
        return None
    }

    func restoreSourceHandoff(prior: (UInt64, CjguiPresentationTextSurface)): Unit {
        adoptSelectionReceipt(prior[0], prior[1])
    }

    func refreshOwnedTextMirrorFromAcceptedScene(scenes: CjguiWindowScenePublication, session: CjguiTextSession): Unit {
        if (!session.isBound() || session.boundNode() != this.surface.nodeId ||
            session.hasComposition() || session.awaitingCalibration()) {
            return
        }
        let node = scenes.input.nodeForId(this.surface.nodeId)
        if (node.nodeId != this.surface.nodeId || node.resourceId != this.surface.resourceId ||
            node.nodeKind != this.surface.nodeKind) {
            return
        }
        let _ = session.refreshMirrorForAcceptedScene(node.value)
    }

    func declareNative(lifetime: CjguiWindowNativeLifetime, outcome: CjguiWindowNativeOutcome): Int32 {
        if (lifetime.sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION
        }
        let (enabled, nodeId, resourceId, kind) = this.nativeDeclaration()
        let status = internalRendererSetComposableOwnedTextSession(lifetime.sessionToken, nodeId, resourceId,
            kind, this.nativeEpoch, enabled)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            outcome.recordStatus(status)
        }
        return status
    }

    // The release can be refused or can reenter the binding API. Inspect the
    // current owner only after the release, then publish this exact successful bind.
    func bindSource(lifetime: CjguiWindowNativeLifetime, outcome: CjguiWindowNativeOutcome,
        nodeId: Int64, semanticId: String, source: CjguiRangeTextSource, sink: CjguiRangeTextEditSink,
        resourceId: Int64, nodeKind: Int64, materializeLimit: Int64, compositionArbitration: Bool,
        materializeUtf16Limit: Int64): CjguiTextSession {
        if (let Some(previous) <- this.session) { return previous }
        let mirror = CjguiRangeTextWindow(nodeId, semanticId, source, sink, materializeLimit: materializeLimit,
            materializeUtf16Limit: materializeUtf16Limit)
        let compositionSink: ?CjguiRangeTextCompositionSink = match (sink as CjguiRangeTextCompositionSink) {
            case Some(wired) => Some(wired)
            case None => None
        }
        let session = CjguiTextSession(mirror, compositionSink: compositionSink,
            compositionArbitration: compositionArbitration)
        session.bind()
        this.publishSource(session, nodeId, resourceId, nodeKind)
        this.declareNative(lifetime, outcome)
        return session
    }

    func retireBoundSource(lifetime: CjguiWindowNativeLifetime, textSessionCounters: CjguiWindowTextSessionCounters,
        composition: CjguiWindowComposition, caretInput: CjguiWindowCaretInput): Unit {
        // 释放前终局快照：最后已结算事件后的完整计数，带绑定身份；活计数随后
        // 照常清零（换绑/关窗语义不变）。
        if (this.surface.nodeId >= 0) {
            textSessionCounters.captureTerminal(this.surface.nodeId, UInt32(this.surface.resourceId),
                this.surface.nodeKind, this.nativeEpoch, composition.decisions(),
                composition.refusals())
        }
        if (let Some(previous) <- this.session) {
            // 旧平台组合先显式取消：否则它的 preedit 会在代理里活着，以旧代次
            // 走普通路径落到新会话的镜像上。取消产生的事件带旧代次，被路由具名吞掉。
            composition.cancelNative(lifetime)
            caretInput.rememberRetiredRecovery(previous)
            previous.invalidate()
        }
        this.retireSession()
    }

    func publishPresentationTarget(lifetime: CjguiWindowNativeLifetime, outcome: CjguiWindowNativeOutcome,
        nodeId: Int64, resourceId: Int64, sceneVersion: Int64): Bool {
        if (this.stagePresentationTarget(nodeId, resourceId)) {
            if (this.declareNative(lifetime, outcome) != CJGUI_INTERNAL_RENDERER_OK) {
                this.refusePresentationTarget()
                this.declareNative(lifetime, outcome)
                return false
            }
        }
        this.recordPresentationScene(sceneVersion)
        return true
    }

    /// The original range edit belongs to the bound source or presentation.
    /// Only an unclaimed event can fall through to the window controller.
    func routeRangeEdit(nativeEvent: InternalRendererPumpResult,
        continuation: CjguiComposableUiLayoutNode, eventText: String, composition: CjguiWindowComposition,
        controller: CjguiComposableUiController, textSessionCounters: CjguiWindowTextSessionCounters,
        proxyRecovery: CjguiWindowProxyRecovery, modalReturns: CjguiWindowModalReturn, layerFocus: CjguiWindowLayerFocus,
        lifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication, projectedFocus: CjguiWindowFocusState):
        ?CjguiComposableUiDispatchResult {
        let rangeTrace = getVariable("CJGUI_RANGE_ROUTE_TRACE").isSome()
        if (rangeTrace) {
            println("CJGUI_RANGE_ENTER epoch=${nativeEvent.bindingEpoch}/${this.nativeEpoch} " +
                "node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
                "owned=${this.surface.nodeId}:${this.surface.resourceId}:${this.surface.nodeKind} " +
                "bound=${this.session.isSome()} cont=${continuation.nodeId}:${continuation.resourceId}")
        }
        if (modalReturns.traceEnabled()) { cjguiCandidateTraceModalReturn("range_enter",
            "event_scene=${nativeEvent.projectionVersion} captured_binding=${nativeEvent.bindingEpoch} " +
            "node=${nativeEvent.nodeId} text_hex=${CjguiSharedOperationFrame.encodeUtf8Hex(eventText)}",
            cjguiLiveCandidateModalTraceBasis(modalReturns, layerFocus, this, lifetime, scenes, projectedFocus)) }
        if (nativeEvent.bindingEpoch != 0u64 && nativeEvent.bindingEpoch != this.nativeEpoch) {
            return Some(CjguiComposableUiDispatchResult(false))
        }
        let session = match (this.session) {
            case Some(owned) => owned
            case None =>
                if (nativeEvent.bindingEpoch != 0u64) {
                    return Some(CjguiComposableUiDispatchResult(false))
                }
                return None
        }
        let presentationIdentity = this.presentation.nodeId >= 0 &&
            Int64(nativeEvent.nodeId) == this.presentation.nodeId &&
            nativeEvent.resourceId == this.presentation.resourceId &&
            Int64(nativeEvent.nodeKind) == CJGUI_COMPOSABLE_UI_TEXT
        if (nativeEvent.bindingEpoch != 0u64 && !presentationIdentity &&
            (Int64(nativeEvent.nodeId) != this.surface.nodeId ||
            nativeEvent.resourceId != this.surface.resourceId ||
            Int64(nativeEvent.nodeKind) != this.surface.nodeKind)) {
            return Some(CjguiComposableUiDispatchResult(false))
        }
        let presentationSurface = continuation.nodeId == this.presentation.nodeId &&
            continuation.resourceId == this.presentation.resourceId &&
            continuation.nodeKind == CJGUI_COMPOSABLE_UI_TEXT
        if (!presentationSurface &&
            (continuation.nodeId != this.surface.nodeId ||
            continuation.resourceId != this.surface.resourceId)) {
            return None
        }
        if (rangeTrace) {
            println("CJGUI_RANGE_ROUTE event=${nativeEvent.eventKind} node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
                "owned=${this.surface.nodeId}:${this.surface.resourceId}:${this.surface.nodeKind} " +
                "epoch=${nativeEvent.bindingEpoch}/${this.nativeEpoch} sel=${nativeEvent.selectionStart}:${nativeEvent.selectionEnd} " +
                "text=${eventText} presentation=${presentationSurface} pending_native=${session.needsNativeSelectionRestore()}")
        }
        // 组字期间直接输入让位给 marked 提交路径：会话返回具名 `composition_busy`，
        // 不产生第二个正文写入者，也不吞掉用户已经看到的 preedit。
        let decision = if (presentationSurface) {
            if (let Some(choice) <- this.installedChoiceReplacedBy(continuation, nativeEvent, session)) {
                if (rangeTrace) {
                    println("CJGUI_RANGE_CHOICE node=${choice.nodeId} proxy=${choice.start16}:${choice.end16} " +
                        "selection=${choice.ticket.selectionRevision} content_version=${choice.ticket.contentVersion}")
                }
                cjguiInstalledChoiceReplacement(session, choice, eventText)
            } else {
                cjguiPresentationRangeEditDecision(session, continuation, nativeEvent, eventText,
                    composition.hasActivePresentation(),
                    (controller as CjguiComposableUiCompositionRangeProvider))
            }
        } else if (internalRendererInstalledRangeSupported() && rangeDeltaDeliveryEnabled &&
            continuation.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
            // Every macOS owned source range must be captured before mutation.
            // An unclaimed legacy callback cannot borrow the current mirror's
            // coordinates, even if it arrived while the scene still matches.
            // Text equality is NOT a source proof: a pending restore that happens to carry the same
            // body still has no captured input identity, so this must keep refusing. Retention, when
            // needed, belongs to the capture/bounded-retention mechanism with the original input id,
            // proxy/binding generation, content version, coordinate basis and FIFO predecessor.
            session.refuseCapturedInstalledRange()
        } else {
            let legacy = session.replaceRange16(Int64(nativeEvent.selectionStart),
                Int64(nativeEvent.selectionEnd), eventText)
            // Direct range delivery has no installed-range claim: this decision
            // is the only proof that the native proxy moved without an accepted
            // owner write. Schedule the same bounded rollback used by claimed
            // inputs; otherwise the session stays locked after an owner refusal
            // (including a concurrent external write) and every later key is
            // refused with recalibration_required.
            if (!legacy.accepted && legacy.proxyRecoveryRequired &&
                legacy.reason != "composition_busy") {
                proxyRecovery.schedule(this.surface.nodeId, this.surface.resourceId,
                    this.surface.nodeKind, this.nativeEpoch)
            }
            legacy
        }
        if (decision.ticket >= 0) {
            let _ = session.acknowledge(decision.ticket, decision.contextEpoch)
        }
        textSessionCounters.recordRangeOutcome(decision.accepted)
        if (rangeTrace) {
            println("CJGUI_RANGE_DECISION accepted=${decision.accepted} reason=${decision.reason} " +
                "version=${decision.versionAfter}")
        }
        textSessionCounters.noteDecision(decision)
        if (modalReturns.traceEnabled()) { cjguiCandidateTraceModalReturn("range_decision",
            "applied=${decision.accepted} reason=[${decision.reason}] version=${decision.versionAfter}",
            cjguiLiveCandidateModalTraceBasis(modalReturns, layerFocus, this, lifetime, scenes, projectedFocus)) }
        return Some(CjguiComposableUiDispatchResult(decision.accepted))
    }
}

// -------------------------------------------------------------------------
// Horizontal visual navigation on the accepted layout.
// -------------------------------------------------------------------------

/// Decision for one visual horizontal neighbour query, plus the exact stop the
/// window must retain as its next candidate.
struct CjguiAcceptedHorizontalNeighborPlan {
    let result: CjguiVisualNeighborResult
    let candidate: ?CjguiAcceptedTextPosition

    init(result: CjguiVisualNeighborResult, candidate: ?CjguiAcceptedTextPosition) {
        this.result = result
        this.candidate = candidate
    }
}

/// Visual left/right neighbour of one accepted caret position. The caller has
/// already proven the node/text binding and resolved `start`; a `Ready` result
/// also carries the stop the window records, so the returned result and the
/// retained candidate cannot disagree. `AtBoundary` is the proven visual edge
/// (the same byte), never a failed query.
func cjguiPlanAcceptedLayoutHorizontalNeighbor(sessionToken: UInt64, nodeId: Int64, left: Bool,
    start: CjguiAcceptedTextPosition): CjguiAcceptedHorizontalNeighborPlan {
    if (start.status != CJGUI_INTERNAL_RENDERER_OK) {
        let reason = cjguiTextGeometryReasonForStatus(start.status)
        return CjguiAcceptedHorizontalNeighborPlan(if (start.status == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
            CjguiVisualNeighborResult.NeedPrepare(reason)
        } else { CjguiVisualNeighborResult.Rejected(reason) }, None)
    }
    let target = cjguiQueryAcceptedPosition(sessionToken, nodeId, start.sceneVersion, 2u32,
        start.displayByte, start.affinity, start.layoutLease, start.stopId, !left, start.x, start.y)
    if (target.status != CJGUI_INTERNAL_RENDERER_OK) {
        return CjguiAcceptedHorizontalNeighborPlan(
            CjguiVisualNeighborResult.Rejected(cjguiTextGeometryReasonForStatus(target.status)), None)
    }
    if (target.atBoundary) {
        return CjguiAcceptedHorizontalNeighborPlan(CjguiVisualNeighborResult.AtBoundary, None)
    }
    return CjguiAcceptedHorizontalNeighborPlan(
        CjguiVisualNeighborResult.Ready(target.displayByte, target.affinity), Some(target))
}

// -------------------------------------------------------------------------
// Plain-selection proxy sync.
// -------------------------------------------------------------------------

/// Only a newly accepted choice in this original binding invalidates the
/// selection projection. Endpoint equality does not erase its new revision;
/// rejected/no-change intents and a different owner/mirror do not create one.
func cjguiPlainSelectionChangedInBinding(session: CjguiTextSession, binding: UInt64,
    before: CjguiTextSelectionTicket, beforeSource: ?CjguiSourceSelectionSnapshot,
    bindingEpoch: UInt64, ownerNodeId: Int64): Bool {
    if (binding != bindingEpoch || !session.isBound() || session.boundNode() != ownerNodeId) { return false }
    let after = session.freezeSelectionTicket()
    if (after.contextEpoch != before.contextEpoch || after.mirrorRevision != before.mirrorRevision ||
        after.contentVersion != before.contentVersion || after.sourceVersion != before.sourceVersion ||
        after.selectionRevision == before.selectionRevision) { return false }
    let afterSource = session.sourceSelectionSnapshot()
    return match ((beforeSource, afterSource)) {
        case (Some(a), Some(b)) =>
            a.documentId == b.documentId && a.sessionEpoch == b.sessionEpoch &&
            a.viewGeneration == b.viewGeneration && a.version == b.version &&
            a.revision == before.selectionRevision && b.revision == after.selectionRevision
        case (None, None) => true
        case _ => false
    }
}
