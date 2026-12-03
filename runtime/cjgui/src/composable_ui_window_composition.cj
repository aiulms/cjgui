package cjgui

import std.env.*

struct CjguiWindowCompositionSurfaceFacts {
    let sceneVersion: Int64
    let bindingEpoch: UInt64
    let selectionStart: Int64
    let selectionEnd: Int64

    init(sceneVersion: Int64, bindingEpoch: UInt64, selectionStart: Int64, selectionEnd: Int64) {
        this.sceneVersion = sceneVersion
        this.bindingEpoch = bindingEpoch
        this.selectionStart = selectionStart
        this.selectionEnd = selectionEnd
    }
}

struct CjguiPointerPresentationCommitOrigin {
    let session: UInt64
    let window: UInt64
    let composition: UInt64
    let binding: UInt64
    let scene: UInt64
    let node: UInt64
    let resource: Int64
    let kind: UInt32

    init(session: UInt64, window: UInt64, composition: UInt64, binding: UInt64, scene: UInt64,
        node: UInt64, resource: Int64, kind: UInt32) {
        this.session = session; this.window = window; this.composition = composition; this.binding = binding
        this.scene = scene
        this.node = node; this.resource = resource; this.kind = kind
    }

    func matches(other: CjguiPointerPresentationCommitOrigin): Bool {
        return session == other.session && window == other.window && composition == other.composition &&
            binding == other.binding && scene == other.scene && node == other.node &&
            resource == other.resource && kind == other.kind
    }
}

/// Correlates one accepted presentation edit to a restore of its directed source choice.
class CjguiPointerPresentationCommit {
    let origin: CjguiPointerPresentationCommitOrigin
    let decision: CjguiTextSessionEdit
    let choice: CjguiSourceSelectionSnapshot
    private let semantic: CjguiTextSelectionTicket
    private var restoreId: Int64 = -1
    private var target: ?CjguiAcceptedSelectionTicket = None
    private var settled = false

    init(origin: CjguiPointerPresentationCommitOrigin, decision: CjguiTextSessionEdit,
        choice: CjguiSourceSelectionSnapshot, semantic: CjguiTextSelectionTicket) {
        this.origin = origin; this.decision = decision; this.choice = choice; this.semantic = semantic
    }

    private func matchesChoice(selected: CjguiSourceSelectionSnapshot, requested: CjguiTextSelectionTicket): Bool {
        return cjguiSameSourceChoice(choice, selected) &&
            semantic.contextEpoch == requested.contextEpoch && semantic.mirrorRevision == requested.mirrorRevision &&
            semantic.contentVersion == requested.contentVersion && semantic.sourceVersion == requested.sourceVersion &&
            semantic.selectionRevision == requested.selectionRevision
    }

    func matchesRestore(ticket: CjguiAcceptedSelectionTicket, selected: CjguiSourceSelectionSnapshot,
        anchor: Int64, focus: Int64): Bool {
        return !settled && ticket.nodeKind == CJGUI_COMPOSABLE_UI_TEXT &&
            choice.anchorByte == anchor && choice.focusByte == focus && matchesChoice(selected, ticket.semantic)
    }

    func matchesProjection(projection: CjguiComposableUiCandidateSelectionProjection, binding: UInt64): Bool {
        // This stage permits publication of the proposed map. The real restore
        // and the successor key still require their own installation receipt.
        return !settled && restoreId < 0 && origin.binding == binding &&
            origin.kind == UInt32(CJGUI_COMPOSABLE_UI_TEXT) && decision.accepted && decision.ticket >= 0 &&
            decision.reason != CJGUI_RANGE_TEXT_REASON_COMPOSITION_NO_CHANGE && projection.sourceCompletion.isNone() &&
            projection.targetNodeKind == CJGUI_COMPOSABLE_UI_TEXT && projection.mappingIdentity.size > 0 &&
            matchesChoice(projection.selection, projection.semantic)
    }

    func bindRestore(id: Int64, ticket: CjguiAcceptedSelectionTicket): Unit {
        restoreId = id
        target = Some(ticket)
    }

    func ownsRestore(id: Int64): Bool { return id >= 0 && restoreId == id }

    private func matchesInstallation(value: CjguiInstalledSelectionCompletion): Bool {
        let adopted = value.sourceSelection
        return !settled && value.transferId != 0u64 && value.windowSession == origin.session &&
            value.windowInstanceToken == origin.window && value.targetNodeKind == CJGUI_COMPOSABLE_UI_TEXT &&
            value.sourceContextEpoch == decision.contextEpoch && value.sourceMirrorRevision == decision.mirrorRevision &&
            value.semantic.contextEpoch == semantic.contextEpoch && value.semantic.mirrorRevision == semantic.mirrorRevision &&
            value.semantic.contentVersion == decision.versionAfter && value.semantic.sourceVersion == decision.versionAfter &&
            adopted.documentId == choice.documentId && adopted.sessionEpoch == choice.sessionEpoch &&
            adopted.viewGeneration == choice.viewGeneration && adopted.version == choice.version &&
            value.sourceOwnerVersion == decision.versionAfter && adopted.revision == value.semantic.selectionRevision &&
            adopted.anchorByte == choice.anchorByte && adopted.focusByte == choice.focusByte
    }

    func completeRestore(value: CjguiInstalledSelectionCompletion, notify: () -> Bool): Bool {
        let ticket = match (target) { case Some(request) => request; case None => return false }
        if (!ownsRestore(value.requestId) || value.targetNodeId != ticket.nodeId ||
            value.targetResourceId != ticket.resourceId || !matchesInstallation(value)) { return false }
        settled = notify()
        return settled
    }

    func completeUnchanged(before: CjguiInstalledSelectionCompletion,
        current: CjguiInstalledSelectionCompletion, notify: () -> Bool): Bool {
        // A no-write terminal may reuse the exact transfer observed before it.
        // Matching coordinates alone cannot promote an unassociated install.
        if (decision.reason != CJGUI_RANGE_TEXT_REASON_COMPOSITION_NO_CHANGE || !matchesInstallation(current) ||
            !cjguiSameSourceChoice(choice, before.sourceSelection) ||
            !cjguiSameSourceChoice(choice, current.sourceSelection) ||
            current.windowSession != before.windowSession || current.windowInstanceToken != before.windowInstanceToken ||
            current.transferId != before.transferId || current.rendererSessionGeneration != before.rendererSessionGeneration ||
            current.targetBindingEpoch != before.targetBindingEpoch ||
            current.targetProxyGeneration != before.targetProxyGeneration ||
            current.targetSelectionRevision != before.targetSelectionRevision ||
            current.targetNodeId != Int64(origin.node) || current.targetResourceId != origin.resource ||
            current.targetBindingEpoch != origin.binding) { return false }
        settled = notify()
        return settled
    }
}

/// Owns one window's composition phases and recovery observations. Text
/// sessions decide body edits, and the window finishes focus and source handoff.
class CjguiWindowComposition {
    private var presentationCompositionId: Int64 = -1
    private var presentationLastTerminalId: Int64 = -1
    private var presentationCompositionRange: ?CjguiPreparedSourceRange = None
    private var pointerPresentationCommit: ?CjguiPointerPresentationCommit = None
    private var reportedPointerPresentationTerminal: ?CjguiPointerPresentationCommitOrigin = None
    private var textSessionCompositionDecisions: Int64 = 0
    private var textSessionCompositionRefusals: Int64 = 0
    /// 代次不符/身份不符而被框架消费掉的旧组字事件数（从未进入任何会话或 owner）。
    private var textSessionCompositionStaleRefusals: Int64 = 0
    private var lastTextSessionCompositionReason: String = ""
    /// 已发给 native 的组合重锚基文：接受点装好且读回一致后，平台 preedit 就落在
    /// 这段基文上。只有它仍等于会话镜像时，续接结算才允许采用新的组合基点。
    private var pendingReanchorBase: String = ""
    private var reanchorExperimentMode: Int64 = 0
    /// 生产路径（重锚关闭）上「场景刷新在活动仲裁 claim 之上推进了组合面正文」这一事实：
    /// 由暂存记录、由随后的组字取消相位一次性消费，用来把普通取消与重锚不可用分开。
    private var pendingExternalCompositionDisruption: Bool = false
    /// 最近一次组字判决失败的底层原因（当前仅重锚不可用路径填充）。
    private var lastTextSessionCompositionCause: String = ""

    func hasActivePresentation(): Bool { return presentationCompositionId >= 0 }
    func hasPendingDisruption(): Bool { return pendingExternalCompositionDisruption }
    func decisions(): Int64 { return textSessionCompositionDecisions }
    func refusals(): Int64 { return textSessionCompositionRefusals }
    func staleRefusals(): Int64 { return textSessionCompositionStaleRefusals }
    func reason(): String { return lastTextSessionCompositionReason }
    func cause(): String { return lastTextSessionCompositionCause }
    func noteReason(value: String): Unit { lastTextSessionCompositionReason = value }
    func setReanchorMode(mode: Int64): Unit { reanchorExperimentMode = mode }

    func recordStale(reason: String): Unit {
        textSessionCompositionStaleRefusals += 1
        lastTextSessionCompositionReason = reason
    }

    func resetBindingCounters(): Unit {
        textSessionCompositionDecisions = 0
        textSessionCompositionRefusals = 0
        textSessionCompositionStaleRefusals = 0
        lastTextSessionCompositionReason = ""
    }

    func retirePresentation(): Unit {
        presentationCompositionId = -1
        presentationCompositionRange = None
        retirePointerPresentationCommit()
    }

    func refusePointerPresentationTerminal(origin: CjguiPointerPresentationCommitOrigin): Unit {
        // The original route already settled this id. A duplicate must never
        // cancel an accepted terminal whose native keys still await the pump.
        if (let Some(reported) <- reportedPointerPresentationTerminal) {
            if (reported.matches(origin)) { return }
        }
        let _ = internalRendererRefusePointerPresentationCommit(origin)
    }

    func retirePointerPresentationCommit(): Unit {
        if (let Some(commit) <- pointerPresentationCommit) {
            pointerPresentationCommit = None
            let _ = internalRendererRefusePointerPresentationCommit(commit.origin)
        }
    }

    func acceptPointerPresentationCommit(origin: CjguiPointerPresentationCommitOrigin, decision: CjguiTextSessionEdit,
        acknowledged: Bool, beforeVersion: Int64, selected: ?CjguiSourceSelectionSnapshot,
        semantic: CjguiTextSelectionTicket): Bool {
        let noChange = decision.reason == CJGUI_RANGE_TEXT_REASON_COMPOSITION_NO_CHANGE
        let choice = match (selected) {
            case Some(value) => value
            case None => let _ = internalRendererRefusePointerPresentationCommit(origin); return false
        }
        if (!acknowledged || !decision.accepted || decision.ticket < 0 ||
            decision.reason == "accepted_caret_unprepared" ||
            (if (noChange) { decision.versionAfter != beforeVersion } else { decision.versionAfter <= beforeVersion }) ||
            decision.contextEpoch != semantic.contextEpoch || decision.mirrorRevision != semantic.mirrorRevision ||
            decision.versionAfter != semantic.contentVersion || decision.versionAfter != semantic.sourceVersion ||
            choice.documentId.size == 0 || choice.sessionEpoch <= 0 || choice.version != decision.versionAfter ||
            choice.revision != semantic.selectionRevision || choice.anchorByte < 0 || choice.focusByte < 0) {
            let _ = internalRendererRefusePointerPresentationCommit(origin)
            return false
        }
        let commit = CjguiPointerPresentationCommit(origin, decision, choice, semantic)
        // Ordinary TEXT commits lack a held native episode. Keep their original result.
        if (internalRendererAcceptPointerPresentationCommit(commit) != CJGUI_INTERNAL_RENDERER_OK) {
            let _ = internalRendererRefusePointerPresentationCommit(origin)
            return false
        }
        reportedPointerPresentationTerminal = Some(origin)
        pointerPresentationCommit = Some(commit)
        return true
    }

    func pointerPresentationRestoreFor(ticket: CjguiAcceptedSelectionTicket,
        selected: ?CjguiSourceSelectionSnapshot, anchor: Int64, focus: Int64): ?CjguiPointerPresentationCommit {
        let commit = match (pointerPresentationCommit) { case Some(value) => value; case None => return None }
        let choice = match (selected) { case Some(value) => value; case None => return None }
        return if (commit.matchesRestore(ticket, choice, anchor, focus)) { Some(commit) } else { None }
    }

    private func tracePointerPresentation(tracer: CjguiWindowInputLinkTracer, lifetime: CjguiWindowNativeLifetime,
        stage: String, details: String): Unit {
        tracer.trace(stage, details, lifetime.sessionToken)
    }

    func stagePointerPresentationProjection(candidate: CjguiComposableUiPreparedCandidate,
        lifetime: CjguiWindowNativeLifetime, instanceToken: Int64, textBinding: CjguiWindowTextBinding,
        scenes: CjguiWindowScenePublication, projectedFocus: CjguiWindowFocusState,
        inputLinkTrace: CjguiWindowInputLinkTracer): Unit {
        let commit = match (this.pendingPointerPresentationCommit()) {
            case Some(value) => value
            case None => return
        }
        if (!candidate.nativeStaged || candidate.selectionTransfer.isSome() || candidate.modalReturn.isSome() ||
            candidate.session != lifetime.sessionToken || candidate.bindingEpoch != textBinding.nativeEpoch ||
            candidate.previousScene.version != scenes.input.version ||
            candidate.focus != (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind) ||
            commit.origin.session != candidate.session || commit.origin.window != UInt64(instanceToken)) { return }
        let proposed: ?CjguiComposableUiCandidateSelectionProjection = if (let Some(declaration) <- candidate.candidateSelection) {
            declaration.projection
        } else { None }
        let projection = match (proposed) {
            case Some(value) => value
            case None =>
                if (inputLinkTrace.isEnabled()) {
                    tracePointerPresentation(inputLinkTrace, lifetime, "pointer_presentation_projection", "reason=no_projection " +
                        "ticket=${commit.decision.ticket} preparation=${candidate.preparationId} scene=${candidate.paintScene.version}")
                }
                return
        }
        if (!commit.matchesProjection(projection, candidate.bindingEpoch) ||
            !cjguiCandidateSelectionIsCurrent(projection, textBinding.session)) {
            if (inputLinkTrace.isEnabled()) {
                tracePointerPresentation(inputLinkTrace, lifetime, "pointer_presentation_projection", "reason=selection_mismatch " +
                    "ticket=${commit.decision.ticket} preparation=${candidate.preparationId} scene=${candidate.paintScene.version} " +
                    "choice=${projection.selection.version}:${projection.selection.revision}:" +
                    "${projection.selection.anchorByte}:${projection.selection.focusByte} target=${projection.targetNodeId}")
            }
            return
        }
        let target = candidate.paintScene.nodeForId(projection.targetNodeId)
        if (target.nodeId != projection.targetNodeId || target.resourceId != projection.targetResourceId ||
            target.nodeKind != projection.targetNodeKind || target.value != projection.targetBody) { return }
        let status = internalRendererStagePointerPresentationProjection(commit, candidate.preparationId,
            UInt64(candidate.previousScene.version), UInt64(candidate.paintScene.version))
        if (inputLinkTrace.isEnabled()) {
            tracePointerPresentation(inputLinkTrace, lifetime, "pointer_presentation_projection", "status=${status} ticket=${commit.decision.ticket} " +
                "terminal_scene=${commit.origin.scene} preparation=${candidate.preparationId} " +
                "base_scene=${candidate.previousScene.version} scene=${candidate.paintScene.version} target=${target.nodeId}")
        }
    }
    func pendingPointerPresentationCommit(): ?CjguiPointerPresentationCommit { return pointerPresentationCommit }

    func bindPointerPresentationRestore(expected: CjguiPointerPresentationCommit,
        id: Int64, ticket: CjguiAcceptedSelectionTicket): Unit {
        if (let Some(commit) <- pointerPresentationCommit) {
            if (refEq(commit, expected)) {
                commit.bindRestore(id, ticket)
                tracePointerPresentationRestore("bound", commit, id, 0u64)
            }
        }
    }

    func finishPointerPresentationRestore(id: Int64): Unit {
        if (let Some(commit) <- pointerPresentationCommit) {
            if (commit.ownsRestore(id)) { retirePointerPresentationCommit() }
        }
    }

    func completePointerPresentationRestore(value: CjguiInstalledSelectionCompletion): Unit {
        if (let Some(commit) <- pointerPresentationCommit) {
            if (commit.completeRestore(value, { => internalRendererCompletePointerPresentationCommit(commit, value) ==
                CJGUI_INTERNAL_RENDERER_OK })) {
                pointerPresentationCommit = None
                tracePointerPresentationRestore("installed", commit, value.requestId, value.transferId)
            }
        }
    }

    func completeUnchangedPointerPresentation(before: CjguiInstalledSelectionCompletion,
        current: CjguiInstalledSelectionCompletion): Unit {
        if (let Some(commit) <- pointerPresentationCommit) {
            if (commit.completeUnchanged(before, current, { =>
                internalRendererCompletePointerPresentationCommit(commit, current) == CJGUI_INTERNAL_RENDERER_OK })) {
                pointerPresentationCommit = None
                tracePointerPresentationRestore("unchanged", commit, current.requestId, current.transferId)
            }
        }
    }

    private func tracePointerPresentationRestore(phase: String, commit: CjguiPointerPresentationCommit,
        request: Int64, transfer: UInt64): Unit {
        if (getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
            getStdOut().writeln("CJGUI_POINTER_PRESENTATION_RESTORE phase=${phase} " +
                "composition=${commit.origin.composition} ticket=${commit.decision.ticket} " +
                "version=${commit.decision.versionAfter} request=${request} transfer=${transfer}")
        }
    }

    private func retireTerminal(id: Int64): Unit {
        presentationCompositionRange = None
        presentationCompositionId = -1
        presentationLastTerminalId = id
    }

    func swapPresentationIdentityForTest(id: Int64): Int64 {
        let previous = presentationCompositionId
        presentationCompositionId = id
        return previous
    }

    func routeSource(session: CjguiTextSession, nativeEvent: InternalRendererPumpResult, sessionToken: UInt64,
        captureBefore: () -> ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion), finishWithoutInstall: () -> Unit,
        settleTerminal: (CjguiTextSessionEdit, Bool, Bool, Int64, ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion), Bool) -> Unit,
        recordDecision: (CjguiTextSessionEdit) -> Unit, cancelProxy: () -> Unit, restoreProxy: () -> Unit): Bool {
        let compositionId = Int64(nativeEvent.compositionId)
        let eventText = internalRendererFormEventText(sessionToken)
        // 身份判决先于一切副作用，与 visual 表面同一契约：已终结组合的迟到相位不得
        // 在活组合持有绑定时代入 rebase、清 pending 标志、安排恢复，或把活组合自己的
        // stale 终态(应保存草稿并恢复的那次)解释成旧事件的结果。只留下具名拒绝；
        // 合法持有者的相位照常走下面的正常分支。
        let sessionActiveCompositionId = session.compositionIdValue()
        if ((sessionActiveCompositionId >= 0 && compositionId >= 0 &&
                compositionId != sessionActiveCompositionId) ||
            (sessionActiveCompositionId < 0 && nativeEvent.compositionPhase != 1u32 &&
                compositionId == session.lastTerminalCompositionIdValue())) {
            textSessionCompositionStaleRefusals += 1
            lastTextSessionCompositionReason = if (compositionId == session.lastTerminalCompositionIdValue()) {
                "composition_terminal_duplicate"
            } else {
                "composition_id_mismatch"
            }
            lastTextSessionCompositionCause = ""
            getStdOut().writeln("CJGUI_COMPOSITION_STALE phase=${nativeEvent.compositionPhase} " +
                "id=${compositionId} active_id=${sessionActiveCompositionId} " +
                "reason=${lastTextSessionCompositionReason}")
            finishWithoutInstall()
            return false
        }
        let canRetainSourceTerminal = pendingReanchorBase.isEmpty() && !pendingExternalCompositionDisruption
        textSessionCompositionDecisions += 1
        if (session.hasComposition() && session.compositionArbitrationDeclared() &&
            session.compositionClaimTokenValue() >= 0 && pendingReanchorBase.size > 0 &&
            session.mirrorText() == pendingReanchorBase) {
            // owner 版本在组合期间前进、且代理已被装到这段完全相同的基文上：
            // 在同一 owner 临界点确认 claim 身份后采用新基点，让后续 marked 更新与
            // 终态按同一 claim 继续；claim 已失效时具名拒绝，由既有恢复路径接管。
            let rebased = session.rebaseCompositionBaseFromClaim()
            getStdOut().writeln("CJGUI_COMPOSITION_REANCHOR_BASE rebased=${rebased} " +
                "reason=${session.lastRejectReason()} version=${session.compositionBaseVersionValue()} " +
                "mirror_revision=${session.mirrorRevisionValue()}")
            if (rebased) {
                pendingReanchorBase = ""
            }
        }
        if (nativeEvent.compositionPhase == 1u32) {
            getStdOut().writeln("CJGUI_COMPOSITION_UPDATE id=${compositionId} " +
                "preedit_bytes=${eventText.toArray().size} marked=${nativeEvent.markedStart16} " +
                "replace=${nativeEvent.replacementStart16}:${nativeEvent.replacementLength16} " +
                "inner=${nativeEvent.selectionStart}:${nativeEvent.selectionEnd} " +
                "text=[${eventText}]")
            let decision = session.updateComposition(eventText, nativeEvent.replacementStart16,
                nativeEvent.replacementLength16, nativeEvent.markedStart16, Int64(nativeEvent.selectionStart),
                Int64(nativeEvent.selectionEnd), compositionId: compositionId)
            let (accepted, _) = settleSourceDecision(session, decision, 1, recordDecision, cancelProxy, restoreProxy)
            return accepted
        }
        if (nativeEvent.compositionPhase == 2u32) {
            getStdOut().writeln("CJGUI_COMPOSITION_COMMIT id=${compositionId} " +
                "terminal_bytes=${eventText.toArray().size} text=[${eventText}]")
            let beforeVersion = session.contentVersion()
            let source: ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion) = if (canRetainSourceTerminal) {
                captureBefore()
            } else { None }
            pendingExternalCompositionDisruption = false
            let decision = session.commitComposition(finalText: eventText, compositionId: compositionId)
            let (accepted, acknowledged) = settleSourceDecision(session, decision, 2, recordDecision, cancelProxy, restoreProxy)
            settleTerminal(decision, accepted, acknowledged, beforeVersion, source, canRetainSourceTerminal)
            return accepted
        }
        if (nativeEvent.compositionPhase == 3u32) {
            getStdOut().writeln("CJGUI_COMPOSITION_CANCEL_PHASE id=${compositionId}")
            if (pendingExternalCompositionDisruption || session.compositionBaseStale()) {
                // 外部正文在 claim 之上推进，而本平台无法保留输入源自身的转换会话
                // （真实 IME 判别实验：安装机制 1/2 都丢词或留僵尸）。按 Astra Q4 安全
                // 恢复分支：先保存独立恢复草稿，再按精确 token 结束 claim，持校准锁
                // 关闭输入门，交既有代理恢复链按 owner 现状重建投影并完整确认后放行。
                // 判据不止"被组字片段自己变了"：外部写落在别的片段时表面值不变，
                // 只看它就漏判成普通 cancel(preedit 零草稿丢失)；
                // `compositionBaseStale()` 是 stale 分支同源的 owner 版本判据。
                let disrupted = session.disruptComposition(compositionId,
                    "composition_reanchor_unavailable", "native_context_lost")
                if (disrupted.ticket >= 0) {
                    let _ = session.acknowledge(disrupted.ticket, disrupted.contextEpoch)
                }
                recordDecision(disrupted)
                lastTextSessionCompositionReason = "composition_reanchor_unavailable"
                lastTextSessionCompositionCause = "native_context_lost"
                textSessionCompositionRefusals += 1
                restoreProxy()
                pendingExternalCompositionDisruption = false
                return false
            }
            session.cancelComposition(compositionId: compositionId)
            lastTextSessionCompositionReason = "composition_cancel"
            lastTextSessionCompositionCause = ""
            // 取消零事务：正文与撤销栈都不变，只有草稿被丢弃。
            return false
        }
        pendingExternalCompositionDisruption = false
        textSessionCompositionStaleRefusals += 1
        lastTextSessionCompositionReason = "composition_phase_unknown"
        return false
    }

    private func rejectPresentationComposition(reason: String, phase: UInt32,
        surface: () -> CjguiWindowCompositionSurfaceFacts, cancelProxy: () -> Unit, restoreProxy: () -> Unit): Bool {
        let facts = surface()
        getStdOut().writeln("CJGUI_VISUAL_COMPOSITION_REFUSED phase=${phase} reason=${reason} " +
            "active_id=${presentationCompositionId} scene=${facts.sceneVersion} " +
            "selection=${facts.selectionStart}:${facts.selectionEnd}")
        lastTextSessionCompositionReason = reason
        lastTextSessionCompositionCause = ""
        pendingExternalCompositionDisruption = false
        textSessionCompositionRefusals += 1
        if (phase == 1u32) {
            cancelProxy()
        }
        restoreProxy()
        return false
    }

    /// The first visual update freezes a product-mapped absolute source span.
    /// Preedit updates never write; the matching terminal consumes that same
    /// session credential once, or cancels it with zero owner transactions.
    /// 仲裁绑定的组合把这份冻结跨度升级为**同一 owner claim**（E2 复核第 1 项）：
    /// begin 登记、update 只改草稿、commit 经凭据落一笔事务、cancel/解绑按精确
    /// token 结束 —— 每个阶段都由实际 owner 裁决，组合期间重叠外部写被
    /// `composition_busy` 拒绝。未声明仲裁的绑定保持既有普通 prepared.replace 路径。
    func routePresentation(session: CjguiTextSession, nativeEvent: InternalRendererPumpResult, sessionToken: UInt64,
        nativeInputScene: CjguiComposableUiScene, surface: () -> CjguiWindowCompositionSurfaceFacts,
        mapRange: (CjguiComposableUiLayoutNode, Int64, Int64, Int64) -> CjguiMappedCompositionRange,
        recordDecision: (CjguiTextSessionEdit) -> Unit,
        settleTerminal: (CjguiTextSessionEdit, Bool, Int64, ?CjguiSourceSelectionSnapshot, CjguiTextSelectionTicket) -> Unit,
        refuseTerminal: () -> Unit, cancelProxy: () -> Unit, restoreProxy: () -> Unit): Bool {
        let phase = nativeEvent.compositionPhase
        let id = Int64(nativeEvent.compositionId)
        // Identity must be checked before scene resolution: an A terminal can
        // carry A's old scene while B is already marked in the same proxy.
        // Recovering that stale scene would overwrite B's preedit/selection.
        if ((presentationCompositionId >= 0 && id != presentationCompositionId) ||
            (presentationCompositionId < 0 && phase != 1u32 && id == presentationLastTerminalId)) {
            textSessionCompositionStaleRefusals += 1
            lastTextSessionCompositionReason = if (id == presentationLastTerminalId) {
                "composition_terminal_duplicate"
            } else {
                "composition_id_mismatch"
            }
            getStdOut().writeln("CJGUI_VISUAL_COMPOSITION_STALE phase=${phase} id=${id} " +
                "active_id=${presentationCompositionId} reason=${lastTextSessionCompositionReason}")
            // Settle the original native terminal without changing the live composition.
            if (phase == 2u32 || phase == 3u32) { refuseTerminal() }
            return false
        }
        let facts = surface()
        getStdOut().writeln("CJGUI_VISUAL_COMPOSITION_PHASE phase=${phase} id=${id} " +
            "node=${nativeEvent.nodeId} resource=${nativeEvent.resourceId} " +
            "event_scene=${nativeEvent.projectionVersion} accepted_scene=${nativeInputScene.version} " +
            "surface_scene=${facts.sceneVersion} active_id=${presentationCompositionId} " +
            "replacement=${nativeEvent.replacementStart16}:${nativeEvent.replacementLength16} " +
            "inner=${nativeEvent.selectionStart}:${nativeEvent.selectionEnd} " +
            "focused_selection=${facts.selectionStart}:${facts.selectionEnd} " +
            "binding_epoch=${facts.bindingEpoch}")
        let node = nativeInputScene.resolvePointerTarget(Int64(nativeEvent.nodeId),
            nativeEvent.resourceId, CJGUI_COMPOSABLE_UI_TEXT, Int64(nativeEvent.projectionVersion))
        // 组合自己的冻结场景只能拦住**必须对当前 accepted 场景重新映射一段新范围**的那个
        // 相位：组合的 begin。update 与终态由 owner 裁决 —— 「preedit 期间 owner 版本前进」
        // 的契约本来就在 owner 里（`composition_base_stale` 保留草稿并按精确 token 结束
        // claim）。此前终态在这个场景门前被丢掉、从未作为终态入账：窗口侧的组合 id 与
        // owner claim 一直活着，后续每个组合都在身份门被具名拒绝，人的下一笔输入再也
        // 到不了 owner。（Windows 桥在 begin 时钉住 `compositionSceneVersion`，该组合的
        // 每个相位都带同一个值，所以外部写之后到达的 commit 一定带旧场景。）
        if (phase == 1u32 && presentationCompositionId < 0 &&
            (node.nodeId != Int64(nativeEvent.nodeId) ||
            facts.sceneVersion != Int64(nativeEvent.projectionVersion))) {
            textSessionCompositionStaleRefusals += 1
            return rejectPresentationComposition("visual_scene_stale", phase, surface, cancelProxy, restoreProxy)
        }
        let text = internalRendererFormEventText(sessionToken)
        textSessionCompositionDecisions += 1
        let arbitrated = session.compositionArbitrationDeclared()
        if (phase == 1u32) {
            if (presentationCompositionId < 0) {
                if (nativeEvent.replacementStart16 < 0 || nativeEvent.replacementLength16 < 0) {
                    return rejectPresentationComposition("visual_original_range_missing", phase, surface, cancelProxy, restoreProxy)
                }
                if (arbitrated) {
                    // 首个组字相位接同一 owner begin:映射器给出同版本源跨度,会话登记
                    // claim;冻结凭据是 token,不再保留 prepared 的普通替换通道。
                    let mapped = mapRange(node, nativeEvent.replacementStart16,
                        nativeEvent.replacementStart16 + nativeEvent.replacementLength16,
                        Int64(nativeEvent.projectionVersion))
                    match (mapped.prepared) {
                        case Some(prepared) =>
                            // 首个相位本身也是数据:begin 与 preedit/内部选区在同一
                            // 相位入账,唯一一次 marked update 之后发生扰乱时,保存的
                            // 草稿就是刚显示的文字。
                            let began = session.beginPresentationComposition(prepared.contentVersion,
                                prepared.startByte, prepared.endByte, prepared.contextEpoch,
                                prepared.mirrorRevision, id, firstPreedit: text,
                                firstInnerAnchor16: Int64(nativeEvent.selectionStart),
                                firstInnerFocus16: Int64(nativeEvent.selectionEnd))
                            if (began.accepted) {
                                presentationCompositionId = id
                                presentationCompositionRange = None
                                lastTextSessionCompositionReason = "accepted"
                                return false
                            }
                            if (began.ticket >= 0) {
                                let _ = session.acknowledge(began.ticket, began.contextEpoch)
                            }
                            return rejectPresentationComposition(began.reason, phase, surface, cancelProxy, restoreProxy)
                        case None =>
                            return rejectPresentationComposition(
                                if (mapped.reason == "") { "visual_range_refused" } else { mapped.reason }, phase, surface, cancelProxy, restoreProxy)
                    }
                }
                let mapped = mapRange(node, nativeEvent.replacementStart16,
                    nativeEvent.replacementStart16 + nativeEvent.replacementLength16,
                    Int64(nativeEvent.projectionVersion))
                if (let Some(prepared) <- mapped.prepared) {
                    presentationCompositionId = id
                    presentationCompositionRange = Some(prepared)
                    lastTextSessionCompositionReason = "accepted"
                    return false
                }
                return rejectPresentationComposition(
                    if (mapped.reason == "") { "visual_range_refused" } else { mapped.reason }, phase, surface, cancelProxy, restoreProxy)
            }
            if (id != presentationCompositionId) {
                textSessionCompositionStaleRefusals += 1
                lastTextSessionCompositionReason = "composition_id_mismatch"
                getStdOut().writeln("CJGUI_VISUAL_COMPOSITION_STALE phase=${phase} id=${id} " +
                    "active_id=${presentationCompositionId} reason=composition_id_mismatch")
                return false
            }
            if (arbitrated) {
                let updated = session.updatePresentationComposition(text,
                    Int64(nativeEvent.selectionStart), Int64(nativeEvent.selectionEnd), id)
                if (updated.accepted) {
                    lastTextSessionCompositionReason = "accepted"
                    return false
                }
                if (updated.ticket >= 0) {
                    let _ = session.acknowledge(updated.ticket, updated.contextEpoch)
                }
                recordDecision(updated)
                return rejectPresentationComposition(updated.reason, phase, surface, cancelProxy, restoreProxy)
            }
            if (let Some(prepared) <- presentationCompositionRange) {
                let snapshot = session.mirrorSnapshot()
                if (snapshot.sourceVersion != prepared.contentVersion ||
                    session.contextEpochValue() != prepared.contextEpoch ||
                    session.mirrorRevisionValue() != prepared.mirrorRevision) {
                    return rejectPresentationComposition("composition_base_stale", phase, surface, cancelProxy, restoreProxy)
                }
                let units = cjguiUtf16Length(text)
                if (Int64(nativeEvent.selectionStart) > units ||
                    Int64(nativeEvent.selectionEnd) > units) {
                    return rejectPresentationComposition("composition_inner_range_invalid", phase, surface, cancelProxy, restoreProxy)
                }
                lastTextSessionCompositionReason = "accepted"
                return false
            }
            return rejectPresentationComposition("visual_range_missing", phase, surface, cancelProxy, restoreProxy)
        }
        if (id != presentationCompositionId || presentationCompositionId < 0) {
            textSessionCompositionStaleRefusals += 1
            lastTextSessionCompositionReason = if (id == presentationLastTerminalId) {
                "composition_terminal_duplicate"
            } else {
                "composition_id_mismatch"
            }
            getStdOut().writeln("CJGUI_VISUAL_COMPOSITION_STALE phase=${phase} id=${id} " +
                "active_id=${presentationCompositionId} reason=${lastTextSessionCompositionReason}")
            if (phase == 2u32 || phase == 3u32) { refuseTerminal() }
            return false
        }
        if (phase == 3u32) {
            refuseTerminal()
            retireTerminal(id)
            // "表面值变化"判据会漏判:组合落在标题片段、外部写落在正文片段时,被组字
            // 片段自己的值不变(visual α 链实测),取消相位就落成普通 cancel,preedit
            // 零草稿丢失。`compositionBaseStale()` 是 stale 分支同源的 owner 版本判据,
            // 任一为真即按 Q4 中断处理。
            if (pendingExternalCompositionDisruption || session.compositionBaseStale()) {
                // 与正文表面同一 Q4 恢复分支:保存独立恢复草稿、精确结束 claim,由
                // 可视代理恢复链重建投影;呈现表面的输入门由场景版本判定持有。
                let disrupted = session.disruptComposition(id,
                    "composition_reanchor_unavailable", "native_context_lost")
                if (disrupted.ticket >= 0) {
                    let _ = session.acknowledge(disrupted.ticket, disrupted.contextEpoch)
                }
                recordDecision(disrupted)
                lastTextSessionCompositionReason = "composition_reanchor_unavailable"
                lastTextSessionCompositionCause = "native_context_lost"
                textSessionCompositionRefusals += 1
                rejectPresentationComposition("composition_reanchor_unavailable", phase, surface, cancelProxy, restoreProxy)
                return false
            }
            if (arbitrated) {
                session.cancelPresentationComposition(compositionId: id)
            }
            lastTextSessionCompositionReason = "composition_cancel"
            lastTextSessionCompositionCause = ""
            return false
        }
        if (phase == 2u32) {
            let beforeVersion = session.mirrorSnapshot().sourceVersion
            if (arbitrated) {
                // 终态只经 owner 凭据落一笔事务,不再走 prepared.replace 普通写入。
                let decision = session.commitPresentationComposition(text, id)
                if (settlePresentationTerminal(session, decision, beforeVersion, id, recordDecision, settleTerminal)) {
                    lastTextSessionCompositionReason = "accepted"
                    return true
                }
                return rejectPresentationComposition(decision.reason, phase, surface, cancelProxy, restoreProxy)
            }
            let prepared = match (presentationCompositionRange) {
                case Some(value) => value
                case None =>
                    // 终态没有可用凭据：这次组合到此结束，窗口侧状态必须一起退休，
                    // 否则后续组合会在身份门被永久拒绝。
                    refuseTerminal()
                    retireTerminal(id)
                    return rejectPresentationComposition("visual_range_missing", phase, surface, cancelProxy, restoreProxy)
            }
            let snapshot = session.mirrorSnapshot()
            if (snapshot.sourceVersion != prepared.contentVersion ||
                session.contextEpochValue() != prepared.contextEpoch ||
                session.mirrorRevisionValue() != prepared.mirrorRevision) {
                refuseTerminal()
                retireTerminal(id)
                return rejectPresentationComposition("composition_base_stale", phase, surface, cancelProxy, restoreProxy)
            }
            let decision = prepared.replace(text, sourceProxyChanged: false)
            if (settlePresentationTerminal(session, decision, beforeVersion, id, recordDecision, settleTerminal)) {
                lastTextSessionCompositionReason = "accepted"
                return true
            }
            return rejectPresentationComposition(decision.reason, phase, surface, cancelProxy, restoreProxy)
        }
        return rejectPresentationComposition("composition_phase_unknown", phase, surface, cancelProxy, restoreProxy)
    }

    private func settlePresentationTerminal(session: CjguiTextSession, decision: CjguiTextSessionEdit,
        beforeVersion: Int64, id: Int64, recordDecision: (CjguiTextSessionEdit) -> Unit,
        settleTerminal: (CjguiTextSessionEdit, Bool, Int64, ?CjguiSourceSelectionSnapshot, CjguiTextSelectionTicket) -> Unit): Bool {
        let acknowledged = decision.ticket >= 0 && session.acknowledge(decision.ticket, decision.contextEpoch)
        let semantic = session.freezeSelectionTicket()
        let selected = session.sourceSelectionSnapshot()
        recordDecision(decision)
        // A reentrant rebind or newer marked sequence owns its own state.
        if (presentationCompositionId == id) { retireTerminal(id) }
        settleTerminal(decision, acknowledged, beforeVersion, selected, semantic)
        return decision.accepted
    }

    /// 组字相位的判决结算：与范围意图同规（一意图一票据一判决，票据立即结算），
    /// 拒绝必须具名留痕并触发代理恢复 —— 平台侧 preedit/已提交文本不能留在代理里。
    private func settleSourceDecision(session: CjguiTextSession, decision: CjguiTextSessionEdit, phase: UInt32,
        recordDecision: (CjguiTextSessionEdit) -> Unit, cancelProxy: () -> Unit, restoreProxy: () -> Unit): (Bool, Bool) {
        let acknowledged = decision.ticket >= 0 && session.acknowledge(decision.ticket, decision.contextEpoch)
        recordDecision(decision)
        lastTextSessionCompositionReason = if (decision.reason.isEmpty()) {
            "accepted"
        } else {
            decision.reason
        }
        if (decision.accepted) {
            // 组字相位不进范围意图的 accepted/refused 账：草稿更新根本不产生正文写入，
            // 提交的写入由镜像/版本与 sink 轨迹证明。若把相位算进这一对计数，
            // `rangeDecisionCount == accepted + refused` 这个消费方用来对账的恒等式
            // 会在提交后失效。
            return (true, acknowledged)
        }
        textSessionCompositionRefusals += 1
        if (!decision.proxyRecoveryRequired) {
            // A late A terminal is identified by the session while B may own
            // the same native proxy now. Restoring accepted A bytes here would
            // erase B's live marked text and selection.
            textSessionCompositionStaleRefusals += 1
            return (false, acknowledged)
        }
        // 拒绝时 owner 没有接受这笔正文，而平台代理已经本地应用了它：
        // 先结束进行中的组合（update 相位），再按既有有界回滚把代理恢复到
        // accepted 值，恢复成功后由同一入口把会话签发的回执交回会话解锁。
        if (phase == 1u32) {
            cancelProxy()
        }
        restoreProxy()
        return (false, acknowledged)
    }

    private func armReanchor(sessionToken: UInt64, node: CjguiComposableUiLayoutNode, accepted: CjguiComposableUiScene,
        binding: CjguiWindowTextBinding): Unit {
        if (reanchorExperimentMode == 0) {
            return
        }
        if (!surfaceChanged(sessionToken, node, accepted, binding)) {
            return
        }
        let previous = accepted.nodeForId(node.nodeId)
        // 范围由 native 从存活代理推断（旧前后缀必须逐字保留）；产品映射器的显式
        // 表达在通用协议里接上。模式决定安装后是否重新安装 marked 客户端状态：
        // -1 = 重装（机制 2），-2 = 保持未标记（机制 1，只观察输入源是否还活着）。
        let status = internalRendererArmCompositionReanchor(sessionToken, node.nodeId, node.resourceId,
            node.nodeKind, node.value, reanchorExperimentMode, 0)
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            pendingReanchorBase = node.value
        }
        getStdOut().writeln("CJGUI_COMPOSITION_REANCHOR_ARM node=${node.nodeId} status=${status} " +
            "mode=${reanchorExperimentMode} base_bytes=${node.value.toArray().size} " +
            "previous_bytes=${previous.value.toArray().size}")
    }

    private func noteExternalDisruption(lifetime: CjguiWindowNativeLifetime, node: CjguiComposableUiLayoutNode,
        accepted: CjguiComposableUiScene, binding: CjguiWindowTextBinding): Unit {
        if (reanchorExperimentMode != 0) {
            return
        }
        // 只在看到变化时置位：后续帧的重复暂存（值已相同）不得抹掉尚未被
        // 取消相位消费的事实。
        if (surfaceChanged(lifetime.sessionToken, node, accepted, binding)) {
            pendingExternalCompositionDisruption = true
        }
    }

    private func surfaceChanged(sessionToken: UInt64, node: CjguiComposableUiLayoutNode,
        accepted: CjguiComposableUiScene, binding: CjguiWindowTextBinding): Bool {
        if (sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return false }
        let session = match (binding.session) { case Some(value) => value; case None => return false }
        if (!session.hasComposition() || !session.compositionArbitrationDeclared() ||
            session.compositionClaimTokenValue() < 0) { return false }
        let sourceSurface = binding.surface.matches(node)
        let presentationSurface = node.nodeId == binding.presentation.nodeId &&
            node.resourceId == binding.presentation.resourceId && node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT
        if (!sourceSurface && !presentationSurface) { return false }
        if (!cjguiEditableTextFocusKind(node.nodeKind) || node.isReadOnly || !node.isEnabled) { return false }
        let previous = accepted.nodeForId(node.nodeId)
        return previous.nodeId == node.nodeId && previous.value != node.value
    }

    func prepareReplacement(node: CjguiComposableUiLayoutNode, lifetime: CjguiWindowNativeLifetime,
        scenes: CjguiWindowScenePublication, binding: CjguiWindowTextBinding): Unit {
        noteExternalDisruption(lifetime, node, scenes.input, binding)
        armReanchor(lifetime.sessionToken, node, scenes.input, binding)
    }

    func cancelNative(lifetime: CjguiWindowNativeLifetime): Int32 {
        if (lifetime.sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION
        }
        var hadMarked: Int32 = 0
        var returned: Int32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_cancel_composition(lifetime.sessionToken, inout hadMarked, inout returned)
        }
        return status
    }
}
