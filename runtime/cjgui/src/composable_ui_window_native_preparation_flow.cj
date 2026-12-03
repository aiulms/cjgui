package cjgui

/// Executes a candidate's native preparation using existing live business owners.
/// No candidate, scene, session or budget is retained across calls by this owner.
class CjguiWindowNativePreparationFlow {
    private let commands: CjguiWindowCommandState
    private let outcome: CjguiWindowNativeOutcome
    private let cancellation: CjguiWindowCandidateCancellation
    private let writer: CjguiWindowSceneNodeWriter
    private let caret: CjguiWindowCaretInput
    private let handoff: CjguiWindowOwnerHandoff
    private let scroll: CjguiWindowScrollState
    private let turns: CjguiWindowOwnerTurns
    private let observer: CjguiWindowCandidateObserver
    private let failure: CjguiWindowProjectionFailure
    private let inputTrace: CjguiWindowInputLinkTracer
    private let lifetime: CjguiWindowNativeLifetime

    init(commands: CjguiWindowCommandState, outcome: CjguiWindowNativeOutcome,
        cancellation: CjguiWindowCandidateCancellation, writer: CjguiWindowSceneNodeWriter,
        caret: CjguiWindowCaretInput, handoff: CjguiWindowOwnerHandoff, scroll: CjguiWindowScrollState,
        turns: CjguiWindowOwnerTurns, observer: CjguiWindowCandidateObserver,
        failure: CjguiWindowProjectionFailure, inputTrace: CjguiWindowInputLinkTracer,
        lifetime: CjguiWindowNativeLifetime) {
        this.commands = commands; this.outcome = outcome; this.cancellation = cancellation; this.writer = writer
        this.caret = caret; this.handoff = handoff; this.scroll = scroll; this.turns = turns
        this.observer = observer; this.failure = failure; this.inputTrace = inputTrace; this.lifetime = lifetime
    }

    func advance(candidate: CjguiComposableUiPreparedCandidate, budget: CjguiOwnerTurnBudget,
        instanceToken: Int64, resourceCompletion: UInt64, hasOwnerRevision: Bool, traceFirstNative: Bool): Int64 {
        return candidate.packet.advanceNative(candidate, budget, this, instanceToken,
            resourceCompletion, hasOwnerRevision, traceFirstNative)
    }

    func advanceCommandMenu(candidate: CjguiComposableUiPreparedCandidate, budget: CjguiOwnerTurnBudget,
        selectionBinding!: ?UInt64 = None): Int64 {
        return candidate.packet.advanceCommandMenu(candidate, budget, selectionBinding, this)
    }

    func commandIdentity(candidate: CjguiComposableUiPreparedCandidate, command: CjguiComposableUiCommand,
        binding: UInt64): ?CjguiComposableUiCommandOriginIdentity {
        return commands.commandOriginIdentityFor(command, candidate.paintScene, true, candidate.businessOwnerRevision, binding)
    }
    func commandToken(identity: CjguiComposableUiCommandOriginIdentity): UInt64 {
        return commands.reusableCommandOriginToken(identity)
    }
    func reportStatus(status: Int32): Unit { outcome.recordStatus(status) }
    func cancel(reason: String): Unit { cancellation.cancel(reason) }
    func freezeNode(candidate: CjguiComposableUiPreparedCandidate, index: Int64,
        hasOwnerRevision: Bool, resourceChanged: Bool): CjguiComposableUiPreparedNodePacket {
        return writer.freezePreparedNode(candidate, index, hasOwnerRevision, resourceChanged)
    }
    func residentSource(candidate: CjguiComposableUiPreparedCandidate): ?CjguiResidentInstalledSelectionSource {
        return caret.residentSourceForCandidate(candidate, handoff, scroll)
    }
    func caretOrigin(candidate: CjguiComposableUiPreparedCandidate,
        selection: CjguiComposableUiCandidateSelectionProjection): Array<Int64> {
        return cjguiCandidateInstalledCaretOrigin(candidate, selection)
    }
    func budgetAdmits(usec: Int64, phase: String): Bool { return turns.ownerBudgetAdmits(usec, phase) }
    func recordFailure(stage: String, reason: String): Unit { observer.recordCandidateLifecycle(stage, reason, failure: true) }
    func noteRefreshFailure(status: Int32): Bool { return failure.noteRefreshFailure(status) }
    func beginTrace(candidate: CjguiComposableUiPreparedCandidate, phase: UInt32): UInt64 {
        return turns.beginOwnerTracePhase(phase, request: candidate.preparationId)
    }
    func endTrace(candidate: CjguiComposableUiPreparedCandidate, phase: UInt32, span: UInt64): Unit {
        turns.endOwnerTracePhase(phase, span, request: candidate.preparationId)
    }
    func traceInput(stage: String, details: String): Unit { inputTrace.trace(stage, details, lifetime.sessionToken) }
    func traceFallback(candidate: CjguiComposableUiPreparedCandidate, phase: UInt32, status: Int32): Unit {
        observer.traceFallbackCandidate(phase, status, candidate, 0u64)
    }
}
