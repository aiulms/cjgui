package cjgui

import std.collection.*

enum CjguiWindowPresentAdvance {
    | Pending
    | QueryFailed(Int32)
    | AckFailed(Int32, Bool)
    | CoreIncomplete(String, Bool)
    | TicketLost
    | Drained
    | Accepted
    | Rejected
}

/// Owns the one pending native present ticket and its frozen publication basis.
class CjguiWindowPresentSettlement {
    private var transaction: ?CjguiComposableUiPendingPresentTransaction = None
    private var attemptSequence: Int64 = 0
    private var settlementFault = ""
    private let outcome: CjguiWindowNativeOutcome
    private let refresh: CjguiWindowRefreshState
    private let startup: CjguiWindowStartupProgress
    private let display: CjguiWindowDisplayProgressState

    init(outcome: CjguiWindowNativeOutcome, refresh: CjguiWindowRefreshState,
        startup: CjguiWindowStartupProgress, display: CjguiWindowDisplayProgressState) {
        this.outcome = outcome
        this.refresh = refresh
        this.startup = startup
        this.display = display
    }

    prop lastFault: String { get() { return settlementFault } }

    func hasPending(): Bool { return transaction.isSome() }
    func pending(): ?CjguiComposableUiPendingPresentTransaction { return transaction }

    private func nextAttempt(): Int64 {
        attemptSequence += 1
        return attemptSequence
    }

    private func retain(value: CjguiComposableUiPendingPresentTransaction): Unit { transaction = Some(value) }
    private func retire(): Unit { transaction = None }

    /// A1：把一次 PENDING 的完整刷新收进事务，并请求下一轮结算。候选与 staged
    /// 事实全部保留（不回滚、不丢弃视口/所有权）；native 的一次性 commit/rollback
    /// 仍是唯一的 accepted 裁决点。
    func retainFull(participant!: ?CjguiComposableUiSceneRefreshParticipant,
        root!: CjguiComposableUiNode, paintScene!: CjguiComposableUiScene,
        previouslySubmittedScene!: CjguiComposableUiScene, declaredVersion!: Int64,
        candidateBusinessOwnerRevision!: Int64,
        viewport!: InternalRendererViewportResult, candidateCommands!: ArrayList<CjguiComposableUiCommand>,
        candidateDataTransferBindings!: ArrayList<CjguiComposableUiDataTransferBinding>, ticketId!: UInt64,
        windowBackgroundToken!: String, windowBackgroundColorScheme!: UInt32,
        consumedRequestEpoch!: Int64,
        selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        residentSource!: ?CjguiResidentInstalledSelectionSource = None,
        modalReturn!: ?CjguiCandidateModalReturn = None): Bool {
        return recordPendingTransaction(0, ticketId, consumedRequestEpoch, paintScene, root: root,
            previouslySubmittedScene: previouslySubmittedScene, participant: participant,
            candidateCommands: candidateCommands, candidateDataTransferBindings: candidateDataTransferBindings,
            declaredVersion: declaredVersion, candidateBusinessOwnerRevision: candidateBusinessOwnerRevision,
            viewportResizeVersion: viewport.resizeVersion,
            viewportResourceCompletionVersion: viewport.resourceCompletionVersion,
            windowBackgroundToken: windowBackgroundToken,
            windowBackgroundColorScheme: windowBackgroundColorScheme,
            selectionTransfer: selectionTransfer, candidateSelection: candidateSelection, selectionObservation: selectionObservation, residentSource: residentSource, modalReturn: modalReturn)
    }

    func retainFullCandidate(candidate: CjguiComposableUiPreparedCandidate, ticketId: UInt64): Bool {
        return this.retainFull(participant: candidate.participant, root: candidate.root, paintScene: candidate.paintScene,
            previouslySubmittedScene: candidate.previousScene, declaredVersion: candidate.declaredVersion,
            candidateBusinessOwnerRevision: candidate.businessOwnerRevision, viewport: candidate.viewport,
            candidateCommands: candidate.commands, candidateDataTransferBindings: candidate.transfers, ticketId: ticketId,
            windowBackgroundToken: candidate.backgroundToken, windowBackgroundColorScheme: candidate.backgroundColorScheme,
            consumedRequestEpoch: candidate.requestEpoch, selectionTransfer: candidate.selectionTransfer,
            candidateSelection: candidate.candidateSelection, selectionObservation: candidate.selectionObservation,
            residentSource: candidate.residentSource, modalReturn: candidate.modalReturn)
    }

    /// A1：把一次 PENDING 的交互投影收进事务。
    func retainInteraction(paintScene!: CjguiComposableUiScene,
        dataTransferBindings!: ArrayList<CjguiComposableUiDataTransferBinding>, ticketId!: UInt64,
        consumedRequestEpoch!: Int64,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None): Bool {
        return recordPendingTransaction(1, ticketId, consumedRequestEpoch, paintScene,
            interactionDataTransferBindings: dataTransferBindings, selectionObservation: selectionObservation)
    }

    /// A1：事务登记的唯一实现点。ticketId == 0 说明 native 声称“未定”却没有给出
    /// 票据编号——核心无从查询，这是协议缺口，不得伪造成事务无限重试。
    private func recordPendingTransaction(kind: Int64, ticketId: UInt64, consumedRequestEpoch: Int64,
        paintScene: CjguiComposableUiScene, root!: ?CjguiComposableUiNode = None,
        previouslySubmittedScene!: ?CjguiComposableUiScene = None,
        participant!: ?CjguiComposableUiSceneRefreshParticipant = None,
        candidateCommands!: ?ArrayList<CjguiComposableUiCommand> = None,
        candidateDataTransferBindings!: ?ArrayList<CjguiComposableUiDataTransferBinding> = None,
        declaredVersion!: Int64 = 0, candidateBusinessOwnerRevision!: Int64 = -1,
        viewportResizeVersion!: UInt64 = 0u64,
        viewportResourceCompletionVersion!: UInt64 = 0u64,
        windowBackgroundToken!: String = CjguiWindowBackgroundPolicy.OPAQUE,
        windowBackgroundColorScheme!: UInt32 = 2u32,
        interactionDataTransferBindings!: ?ArrayList<CjguiComposableUiDataTransferBinding> = None,
        selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        residentSource!: ?CjguiResidentInstalledSelectionSource = None,
        modalReturn!: ?CjguiCandidateModalReturn = None): Bool {
        outcome.recordStatus(CJGUI_INTERNAL_RENDERER_PRESENT_PENDING)
        refresh.recordReason("refresh_present_pending")
        refresh.retain()
        let attempt = nextAttempt()
        if (ticketId == 0) {
            outcome.recordFailure("present_pending_without_ticket")
            startup.recordPhase("pending_without_ticket")
            startup.recordProjectionFailure(startup.phase, "present_pending_without_ticket", display.acceptedSceneVersion)
            refresh.pause("refresh_present_pending_without_ticket")
            return false
        }
        outcome.recordFailure("present_pending")
        retain(
            CjguiComposableUiPendingPresentTransaction(kind, attempt, ticketId, consumedRequestEpoch,
                paintScene, root: root, previouslySubmittedScene: previouslySubmittedScene, participant: participant,
                candidateCommands: candidateCommands, candidateDataTransferBindings: candidateDataTransferBindings,
                declaredVersion: declaredVersion, candidateBusinessOwnerRevision: candidateBusinessOwnerRevision,
                viewportResizeVersion: viewportResizeVersion,
                viewportResourceCompletionVersion: viewportResourceCompletionVersion,
                windowBackgroundToken: windowBackgroundToken,
                windowBackgroundColorScheme: windowBackgroundColorScheme,
                interactionDataTransferBindings: interactionDataTransferBindings,
                selectionTransfer: selectionTransfer, candidateSelection: candidateSelection, selectionObservation: selectionObservation, residentSource: residentSource, modalReturn: modalReturn))
        return false
    }

    /// A retired ticket can release a deferred destroy. Its value records whether this turn
    /// must stop before submitting again. A pending or failed query still owns its slot.
    func recordAdvance(result: CjguiWindowPresentAdvance): ?Bool {
        match (result) {
            case CjguiWindowPresentAdvance.QueryFailed(status) =>
                outcome.recordStatus(status)
                outcome.recordFailure("present_query_${nativeStatusReason(status)}")
                refresh.recordReason("refresh_present_query_failed")
            case CjguiWindowPresentAdvance.Pending =>
                outcome.recordStatus(CJGUI_INTERNAL_RENDERER_PRESENT_PENDING)
                outcome.recordFailure("present_pending")
            case CjguiWindowPresentAdvance.AckFailed(status, retry) =>
                outcome.recordStatus(status)
                outcome.recordFailure(if (retry) { "present_ack_retry" } else { "present_ack_failed" })
                refresh.recordReason("present_ack_retry")
            case CjguiWindowPresentAdvance.CoreIncomplete(fault, acknowledged) =>
                if (acknowledged) {
                    outcome.recordStatus(CJGUI_INTERNAL_RENDERER_OK)
                    settlementFault = fault
                }
                outcome.recordFailure(fault)
                refresh.recordReason("refresh_settlement_incomplete")
            case CjguiWindowPresentAdvance.TicketLost =>
                outcome.recordStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                outcome.recordFailure("present_ticket_lost")
                refresh.recordReason("refresh_present_ticket_lost")
            case CjguiWindowPresentAdvance.Drained =>
                retire()
                return Some(false)
            case CjguiWindowPresentAdvance.Accepted =>
                startup.settleAcceptedFirstFrame()
                retire()
                return Some(true)
            case CjguiWindowPresentAdvance.Rejected =>
                retire()
                refresh.retainFor("refresh_after_present_rejected")
                return Some(true)
        }
        return None
    }
}

class CjguiComposableUiPendingPresentTransaction {
    /// 提交类型：0 = 完整刷新投影；1 = 交互投影。
    /// 交互投影没有 participant/identity/layout 候选，因此不得调用完整刷新的
    /// 回滚链，也只做自己的收尾（Astra：交互投影走自己的收尾）。
    let kind: Int64
    /// 本地单调递增的提交尝试编号（每窗口唯一在途事务的护栏）。
    let attemptId: Int64
    /// native 侧票据编号；0 表示 native 声称 PENDING 却没给票据（协议缺口）。
    let ticketId: UInt64
    /// 发起本次提交时的刷新请求代际。结算只消费它，不消费更新值。
    let consumedRequestEpoch: Int64
    /// 本次提交要晋升的场景（两类提交都有）。
    let paintScene: CjguiComposableUiScene
    // ---- kind = 0（完整刷新）专用 ----
    let root: ?CjguiComposableUiNode
    let previouslySubmittedScene: ?CjguiComposableUiScene
    let participant: ?CjguiComposableUiSceneRefreshParticipant
    let candidateCommands: ?ArrayList<CjguiComposableUiCommand>
    let candidateDataTransferBindings: ?ArrayList<CjguiComposableUiDataTransferBinding>
    let declaredVersion: Int64
    let candidateBusinessOwnerRevision: Int64
    let viewportResizeVersion: UInt64
    let viewportResourceCompletionVersion: UInt64
    // The window-scoped background request frozen with this scene candidate.
    // A later generated submission cannot change a pending transaction.
    let windowBackgroundToken: String
    let windowBackgroundColorScheme: UInt32
    // ---- kind = 1（交互投影）专用 ----
    let interactionDataTransferBindings: ?ArrayList<CjguiComposableUiDataTransferBinding>
    let selectionTransfer: ?CjguiCandidateSelectionTransfer
    let candidateSelection: ?CjguiCandidateSelectionDeclaration
    let selectionObservation: ?CjguiSelectionGeometryRequest
    let residentSource: ?CjguiResidentInstalledSelectionSource
    let modalReturn: ?CjguiCandidateModalReturn
    /// 是否已结算。结算只发生一次；重复查询不得再次 commit/rollback。
    private var settled: Bool = false
    // ---- A1：native 终态、核心收尾、ACK 完成三者分开 ----
    // settled 只表示 native 终态已观察（Accepted/Rejected），不再改判；
    // acceptanceStarted 表示核心收尾已进入过一次——一旦为真绝不再进入同一
    // 回调（防止重复 participant/focus 调用）；
    // coreSettled 表示核心收尾完整成功；ackCompleted 只表示原票 ACK 完成
    // （协议层了结），不得当成核心收尾成功；settlementFault 是核心未完整
    // 收尾时的命名原因（进入不可回滚的终止收敛路径）。
    private var acceptanceStarted: Bool = false
    private var coreSettled: Bool = false
    private var ackCompleted: Bool = false
    private var settlementFault: String = ""

    init(kind: Int64, attemptId: Int64, ticketId: UInt64, consumedRequestEpoch: Int64,
        paintScene: CjguiComposableUiScene, root!: ?CjguiComposableUiNode = None,
        previouslySubmittedScene!: ?CjguiComposableUiScene = None,
        participant!: ?CjguiComposableUiSceneRefreshParticipant = None,
        candidateCommands!: ?ArrayList<CjguiComposableUiCommand> = None,
        candidateDataTransferBindings!: ?ArrayList<CjguiComposableUiDataTransferBinding> = None,
        declaredVersion!: Int64 = 0, candidateBusinessOwnerRevision!: Int64 = -1,
        viewportResizeVersion!: UInt64 = 0u64,
        viewportResourceCompletionVersion!: UInt64 = 0u64,
        windowBackgroundToken!: String = CjguiWindowBackgroundPolicy.OPAQUE,
        windowBackgroundColorScheme!: UInt32 = 2u32,
        interactionDataTransferBindings!: ?ArrayList<CjguiComposableUiDataTransferBinding> = None,
        selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        residentSource!: ?CjguiResidentInstalledSelectionSource = None,
        modalReturn!: ?CjguiCandidateModalReturn = None) {
        this.kind = kind
        this.attemptId = attemptId
        this.ticketId = ticketId
        this.consumedRequestEpoch = consumedRequestEpoch
        this.paintScene = paintScene
        this.root = root
        this.previouslySubmittedScene = previouslySubmittedScene
        this.participant = participant
        this.candidateCommands = candidateCommands
        this.candidateDataTransferBindings = candidateDataTransferBindings
        this.declaredVersion = declaredVersion
        this.candidateBusinessOwnerRevision = candidateBusinessOwnerRevision
        this.viewportResizeVersion = viewportResizeVersion
        this.viewportResourceCompletionVersion = viewportResourceCompletionVersion
        this.windowBackgroundToken = windowBackgroundToken
        this.windowBackgroundColorScheme = windowBackgroundColorScheme
        this.interactionDataTransferBindings = interactionDataTransferBindings
        this.selectionTransfer = selectionTransfer
        this.candidateSelection = candidateSelection
        this.selectionObservation = selectionObservation
        this.residentSource = residentSource
        this.modalReturn = modalReturn
    }

    /// Settle only this ticket. The window's actual publication and rollback
    /// are called once at the terminal, before the first acknowledgement.
    func fullSceneInputs(): ?(CjguiComposableUiNode, ArrayList<CjguiComposableUiCommand>,
        ArrayList<CjguiComposableUiDataTransferBinding>, CjguiComposableUiScene) {
        let rootValue = match (root) {
            case Some(value) => value
            case None => return None
        }
        let commands = match (candidateCommands) {
            case Some(value) => value
            case None => return None
        }
        let bindings = match (candidateDataTransferBindings) {
            case Some(value) => value
            case None => return None
        }
        let previous = match (previouslySubmittedScene) {
            case Some(value) => value
            case None => paintScene
        }
        return Some((rootValue, commands, bindings, previous))
    }

    func advance(session: UInt64, accept: (UInt64) -> Bool,
        reject: (InternalRendererPresentReceipt) -> Unit): CjguiWindowPresentAdvance {
        if (settled) {
            if (!ackCompleted) {
                let status = internalRendererAcknowledgePresent(session, ticketId)
                if (status != CJGUI_INTERNAL_RENDERER_OK) {
                    return CjguiWindowPresentAdvance.AckFailed(status, true)
                }
                ackCompleted = true
            }
            if (!coreSettled) { return CjguiWindowPresentAdvance.CoreIncomplete(settlementFault, true) }
            return CjguiWindowPresentAdvance.Drained
        }
        let receipt = internalRendererQueryPresent(session, ticketId)
        if (receipt.status != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiWindowPresentAdvance.QueryFailed(receipt.status)
        }
        if (receipt.decision == CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_PENDING) {
            return CjguiWindowPresentAdvance.Pending
        }
        let accepted = receipt.decision == CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_ACCEPTED
        if (!accepted && receipt.decision != CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_REJECTED) {
            return CjguiWindowPresentAdvance.TicketLost
        }
        settled = true
        if (!acceptanceStarted) {
            acceptanceStarted = true
            try {
                if (accepted) {
                    coreSettled = accept(receipt.frameIndex)
                    if (!coreSettled) { settlementFault = "present_acceptance_incomplete" }
                } else {
                    reject(receipt)
                    coreSettled = true
                }
            } catch (e: Exception) {
                coreSettled = false
                settlementFault = if (accepted) { "present_acceptance_exception" } else { "present_rollback_exception" }
            }
        }
        if (!coreSettled) { return CjguiWindowPresentAdvance.CoreIncomplete(settlementFault, false) }
        let status = internalRendererAcknowledgePresent(session, ticketId)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiWindowPresentAdvance.AckFailed(status, false)
        }
        ackCompleted = true
        return if (accepted) { CjguiWindowPresentAdvance.Accepted } else { CjguiWindowPresentAdvance.Rejected }
    }
}
