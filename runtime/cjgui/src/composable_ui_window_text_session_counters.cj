package cjgui

/// One window's text-session counters: the range intents it decided, how many
/// ended as owner writes, zero-write selections or refusals, the most recent
/// decision identity, the proxy-restore outcomes and the pre-release terminal
/// snapshot. Every entry is a copy of a fact the session already settled;
/// writing it requests no work.
///
/// The window keeps every field private to this object, so each counter has
/// exactly one writer (the settling path) and one reader (the `textSession*`
/// observation). `reset` restores the freshly bound state and keeps `terminal`.
class CjguiWindowTextSessionCounters {
    private var rangeDecisions: Int64 = 0
    /// 成功的零写入选区意图（移动/扩选）：有判决、无正文事务的第三类结果。
    private var zeroWriteSelections: Int64 = 0
    /// 释放前终局快照：close/discard 清零活计数后，消费方在窗口退出循环外读到的
    /// 仍是这份带绑定身份的不可变事实（指导复核：原 real-input 关闭前
    /// decisions=15、关闭后读 0）。
    private var terminal: ?CjguiTextSessionTerminalCounters = None
    private var acceptedEdits: Int64 = 0
    private var refusedEdits: Int64 = 0
    private var lastDecision: Option<CjguiTextSessionEdit> = None
    private var restores: Int64 = 0
    private var restoreFailures: Int64 = 0

    /// Count the intent's decision ticket before the caller's accepted/refused
    /// side effects (owner receipt, native restore). The caller records the
    /// outcome after those effects settle.
    func recordDecisionTicket(): Unit {
        rangeDecisions += 1
    }

    /// The settled outcome categories. Only valid directly after
    /// `recordDecisionTicket`.
    func noteAcceptedOutcome(): Unit {
        acceptedEdits += 1
    }

    func noteZeroWriteOutcome(): Unit {
        zeroWriteSelections += 1
    }

    func noteRefusedOutcome(): Unit {
        refusedEdits += 1
    }

    /// One settled range decision with its full identity: ticket, accepted or
    /// refused outcome, and the last decision consumers report.
    func recordDecision(decision: CjguiTextSessionEdit): Unit {
        recordRangeOutcome(decision.accepted)
        lastDecision = Some(decision)
    }

    func recordRangeOutcome(accepted: Bool): Unit {
        recordDecisionTicket()
        if (accepted) { noteAcceptedOutcome() } else { noteRefusedOutcome() }
    }

    /// A refusal whose identity is known but whose path has no acceptance
    /// branch (a sideband-only captured range).
    func recordRefusedDecision(decision: CjguiTextSessionEdit): Unit {
        lastDecision = Some(decision)
        recordDecisionTicket()
        noteRefusedOutcome()
    }

    /// A refusal without a decision object (selection install still pending).
    func recordRefusedDecision(): Unit {
        recordDecisionTicket()
        noteRefusedOutcome()
    }

    /// An accepted zero-write selection (move/extend) in one settled step.
    func recordZeroWriteDecision(): Unit {
        recordDecisionTicket()
        noteZeroWriteOutcome()
    }

    /// Retain a decision identity that another path settled (composition
    /// phases, caret owner receipt) so consumers can report it.
    func noteDecision(decision: CjguiTextSessionEdit): Unit {
        lastDecision = Some(decision)
    }

    /// The proxy was rolled back and the session receipt was accepted.
    func noteRestore(): Unit {
        restores += 1
    }

    /// The proxy is still locked: receipt identity mismatch, unready mirror or
    /// retries spent. Non-zero must be reported, never called recovered.
    func noteRestoreFailure(): Unit {
        restoreFailures += 1
    }

    /// Freeze the last settled counters with the binding identity before
    /// close/unbind zeroes the live ones.
    func captureTerminal(bindingNodeId: Int64, bindingResourceId: UInt32, bindingNodeKind: Int64,
        bindingEpoch: UInt64, compositionDecisions: Int64, compositionRefusals: Int64): Unit {
        terminal = Some(CjguiTextSessionTerminalCounters(bindingNodeId, bindingResourceId, bindingNodeKind,
            bindingEpoch, rangeDecisions, acceptedEdits, refusedEdits, zeroWriteSelections, restores,
            restoreFailures, compositionDecisions, compositionRefusals))
    }

    /// A freshly bound session starts with zero live counters. The terminal
    /// snapshot survives: after close it is the only remaining fact.
    func reset(): Unit {
        rangeDecisions = 0
        acceptedEdits = 0
        refusedEdits = 0
        zeroWriteSelections = 0
        lastDecision = None
        restores = 0
        restoreFailures = 0
    }

    func rangeDecisionCount(): Int64 {
        return rangeDecisions
    }

    func zeroWriteSelectionCount(): Int64 {
        return zeroWriteSelections
    }

    func terminalCounters(): ?CjguiTextSessionTerminalCounters {
        return terminal
    }

    func acceptedCount(): Int64 {
        return acceptedEdits
    }

    func refusedCount(): Int64 {
        return refusedEdits
    }

    func lastDecisionValue(): Option<CjguiTextSessionEdit> {
        return lastDecision
    }

    func restoreCount(): Int64 {
        return restores
    }

    func restoreFailureCount(): Int64 {
        return restoreFailures
    }
}
