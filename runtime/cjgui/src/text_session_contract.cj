package cjgui


/// Semantic ticket: selection has its own revision even when bytes and content
/// version stay equal. A click A -> B -> A still retires a pending candidate.
public struct CjguiTextSelectionTicket {
    public let contextEpoch: Int64
    public let mirrorRevision: Int64
    public let contentVersion: Int64
    public let sourceVersion: Int64
    public let selectionRevision: Int64
    init(context: Int64, mirror: Int64, content: Int64, source: Int64, selection: Int64) {
        contextEpoch = context
        mirrorRevision = mirror
        contentVersion = content
        sourceVersion = source
        selectionRevision = selection
    }
}

/// 一次会话编辑的判决结果。`contextEpoch` + `ticket` 一起构成回执身份:代次不同的
/// 回执不得校准任何当前状态(重绑后 nodeId 可能被复用,身份由代次区分)。
public class CjguiTextSessionEdit {
    /// 已接受事务的序号;被拒的提交不推进它。
    public let seq: Int64
    /// 本次提交在串行队列上的票据号:每笔提交(含被拒的)都有唯一票据,回执据此
    /// 指认被结算的是哪一笔。-1 表示该判决没有提交正文。
    public let ticket: Int64
    public let accepted: Bool
    public let versionAfter: Int64
    /// 本次判决完成后的镜像修订:接受会重读镜像所以推进,拒绝不动。
    public let mirrorRevision: Int64
    public let contextEpoch: Int64
    public let reason: String
    /// False only for a stale composition identity whose native event cannot
    /// describe the current proxy. The window must leave that proxy untouched.
    public let proxyRecoveryRequired: Bool

    init(seq: Int64, ticket: Int64, accepted: Bool, versionAfter: Int64, mirrorRevision: Int64,
        contextEpoch: Int64, reason: String, proxyRecoveryRequired!: Bool = true) {
        this.seq = seq
        this.ticket = ticket
        this.accepted = accepted
        this.versionAfter = versionAfter
        this.mirrorRevision = mirrorRevision
        this.contextEpoch = contextEpoch
        this.reason = reason
        this.proxyRecoveryRequired = proxyRecoveryRequired
    }
}

/// A single-use source-byte intent prepared against one bounded session mirror.
/// The submission closure is owned by the issuing session, so a consumer cannot
/// pass this credential to a different window or invent a second Sink.
public class CjguiPreparedSourceRange {
    public let contentVersion: Int64
    public let startByte: Int64
    public let endByte: Int64
    public let contextEpoch: Int64
    public let mirrorRevision: Int64
    private let submitter: (String, Bool, () -> Bool) -> CjguiTextSessionEdit
    private var consumed: Bool = false

    init(contentVersion: Int64, startByte: Int64, endByte: Int64, contextEpoch: Int64,
        mirrorRevision: Int64, submitter: (String, Bool, () -> Bool) -> CjguiTextSessionEdit) {
        this.contentVersion = contentVersion
        this.startByte = startByte
        this.endByte = endByte
        this.contextEpoch = contextEpoch
        this.mirrorRevision = mirrorRevision
        this.submitter = submitter
    }

    /// `sourceProxyChanged` describes this session's SOURCE native proxy. A
    /// visual fragment is a separate native target recovered by the window;
    /// its edit does not mutate the source proxy before the Sink responds.
    public func replace(text: String, sourceProxyChanged!: Bool = false): CjguiTextSessionEdit {
        if (this.consumed) {
            return CjguiTextSessionEdit(-1, -1, false, this.contentVersion,
                this.mirrorRevision, this.contextEpoch, "prepared_range_consumed")
        }
        this.consumed = true
        return this.submitter(text, sourceProxyChanged, { => true })
    }
    public func replaceAuthorized(text: String, choiceIsCurrent: () -> Bool,
        sourceProxyChanged!: Bool = false): CjguiTextSessionEdit {
        if (this.consumed) {
            return CjguiTextSessionEdit(-1, -1, false, this.contentVersion,
                this.mirrorRevision, this.contextEpoch, "prepared_range_consumed")
        }
        this.consumed = true
        return this.submitter(text, sourceProxyChanged, choiceIsCurrent)
    }
}

/// Experimental explicit whole-document choice. Its endpoints are versioned
/// source metadata, independent of the bounded native mirror. The constructor
/// is package-only; a local UTF-16 range cannot acquire this authority.
public class CjguiWholeDocumentSelection {
    public let contentVersion: Int64
    public let byteLength: Int64
    public let contextEpoch: Int64
    public let selectionRevision: Int64
    let choiceId: Int64
    private let current: () -> Bool
    private let submitter: (String, Bool) -> CjguiTextSessionEdit
    private var consumed: Bool = false
    init(version: Int64, total: Int64, context: Int64, revision: Int64, choice: Int64,
        current: () -> Bool, submitter: (String, Bool) -> CjguiTextSessionEdit) {
        contentVersion = version; byteLength = total; contextEpoch = context
        selectionRevision = revision; choiceId = choice
        this.current = current; this.submitter = submitter
    }
    public func isCurrent(): Bool { return current() }
    public func replace(text: String, sourceProxyChanged!: Bool = false): CjguiTextSessionEdit {
        if (consumed) {
            return CjguiTextSessionEdit(-1, -1, false, contentVersion, -1,
                contextEpoch, "whole_choice_consumed")
        }
        consumed = true
        return submitter(text, sourceProxyChanged)
    }
}

/// 已提交、尚未结算的编辑。串行 pending:后一笔的范围建立在前一笔的镜像之上,
/// 因此需要记录它依据的镜像修订,拒绝时才能判定从哪一处起需要重新校准。
class CjguiTextSessionPending {
    let ticket: Int64
    let baseMirrorRevision: Int64
    let edit: CjguiTextSessionEdit
    let sourceProxyChanged: Bool

    init(ticket: Int64, baseMirrorRevision: Int64, edit: CjguiTextSessionEdit,
        sourceProxyChanged!: Bool = true) {
        this.ticket = ticket
        this.baseMirrorRevision = baseMirrorRevision
        this.edit = edit
        this.sourceProxyChanged = sourceProxyChanged
    }
}

// Once-only ledger for captured TextKit input. The range is owner-global and
// directed by the product descriptor; the native local range never appears in
// this record. Entries remain until the matching managed ACK retires the FIFO
// head, so a duplicate pump cannot submit a second owner write.
class CjguiSelectionInputMemo {
    let transferId: UInt64
    let inputId: UInt64
    let sequence: UInt64
    let previousSequence: UInt64
    let expectedVersion: Int64
    let choiceRevision: Int64
    let anchorByte: Int64
    let focusByte: Int64
    let replacement: String
    let edit: CjguiTextSessionEdit
    init(transferId: UInt64, inputId: UInt64, sequence: UInt64, previousSequence: UInt64,
        expectedVersion: Int64, choiceRevision: Int64, anchorByte: Int64, focusByte: Int64,
        replacement: String, edit: CjguiTextSessionEdit) {
        this.transferId = transferId; this.inputId = inputId; this.sequence = sequence
        this.previousSequence = previousSequence; this.expectedVersion = expectedVersion
        this.choiceRevision = choiceRevision; this.anchorByte = anchorByte; this.focusByte = focusByte
        this.replacement = replacement; this.edit = edit
    }
    func matches(transferId: UInt64, inputId: UInt64, sequence: UInt64, previousSequence: UInt64,
        expectedVersion: Int64, choiceRevision: Int64, anchorByte: Int64, focusByte: Int64,
        replacement: String): Bool {
        return this.transferId == transferId && this.inputId == inputId && this.sequence == sequence &&
            this.previousSequence == previousSequence && this.expectedVersion == expectedVersion &&
            this.choiceRevision == choiceRevision && this.anchorByte == anchorByte &&
            this.focusByte == focusByte && this.replacement == replacement
    }
}

/// A single-read view of the text session's bounded mirror and its owner metadata.
/// Consumers should use this instead of keeping a second range-window projection
/// whose text and version could be observed at different times.
public class CjguiTextSessionMirrorSnapshot {
    public let contextEpoch: Int64
    public let mirrorRevision: Int64
    public let contentVersion: Int64
    public let sourceVersion: Int64
    public let startByte: Int64
    public let sourceByteLength: Int64
    public let text: String
    public let prepared: Bool
    public let complete: Bool
    public let pendingReason: String

    init(contextEpoch: Int64, mirrorRevision: Int64, contentVersion: Int64, sourceVersion: Int64,
        startByte: Int64, sourceByteLength: Int64,
        text: String, prepared: Bool, complete: Bool, pendingReason: String) {
        this.contextEpoch = contextEpoch
        this.mirrorRevision = mirrorRevision
        this.contentVersion = contentVersion
        this.sourceVersion = sourceVersion
        this.startByte = startByte
        this.sourceByteLength = sourceByteLength
        this.text = text
        this.prepared = prepared
        this.complete = complete
        this.pendingReason = pendingReason
    }
}

/// 一份**独立于活动组合**的恢复草稿(Astra 重锚裁决 Q4:先保存草稿、再取消)。
/// 外部正文在 owner claim 之上推进而平台无法保留输入源自身的转换会话时,组字被
/// 迫结束;用户已输入的 preedit 不能随之蒸发。草稿是纯证据+可取回内容:取回(作为
/// 一笔显式的新编辑落回正文)或放弃由**消费方的明确用户动作**决定,会话绝不静默
/// 自动提交它。迟到 cancel、重复终态与后续新组合都不能删掉这份草稿。
public class CjguiTextSessionRecoveryDraft {
    /// 会话内单调的草稿身份。通知、取回与放弃都绑定它:多份未处理草稿并存时,
    /// 界面显示的那一份就是取回动作消费的那一份。
    public let draftId: Int64
    /// 被中断的 preedit 文本(用户看到并可取回的内容)。
    public let content: String
    /// 组合开始时冻结的 owner 字节范围(旧版本坐标,仅作证据;取回时不得直接套用)。
    public let sourceStartByte: Int64
    public let sourceEndByte: Int64
    /// 草稿所属的 owner 内容版本。
    public let sourceVersion: Int64
    /// 草稿产生时的会话上下文代次与平台组合编号。
    public let contextEpoch: Int64
    public let compositionId: Int64
    /// 被中断组合的 owner claim 凭据(该 claim 已终结;此值只标识来源,不可再消费)。
    public let token: Int64
    /// 产生草稿的绑定身份:换绑后取回必须按名字拒绝,禁止恢复到新目标。
    public let bindingIdentity: String
    /// 0 = 正文(mirror)表面,1 = 呈现(presentation TEXT)表面。
    public let surface: Int64
    public let reason: String
    public let cause: String

    init(draftId: Int64, content: String, sourceStartByte: Int64, sourceEndByte: Int64,
        sourceVersion: Int64, contextEpoch: Int64, compositionId: Int64, token: Int64,
        bindingIdentity: String, surface: Int64, reason: String, cause: String) {
        this.draftId = draftId
        this.content = content
        this.sourceStartByte = sourceStartByte
        this.sourceEndByte = sourceEndByte
        this.sourceVersion = sourceVersion
        this.contextEpoch = contextEpoch
        this.compositionId = compositionId
        this.token = token
        this.bindingIdentity = bindingIdentity
        this.surface = surface
        this.reason = reason
        this.cause = cause
    }
}

/// Reserves one slot in the receiver's bounded pool on the serial owner turn.
/// The receiver must return a new reservation for each successful admission.
/// Neither reserve nor settlement may reenter its owning session or window, or
/// edit the owner. Settlement must not fail. Both run on the serial owner turn.
public interface CjguiTextSessionCompositionRecoveryReceiver {
    func reserveCompositionRecovery(): ?CjguiTextSessionCompositionRecoveryReservation
}

/// A single-use capacity slot. None releases it; Some transfers the interrupted
/// draft to its pool. A returned reservation can be claimed by only one session.
public class CjguiTextSessionCompositionRecoveryReservation {
    private let settleCallback: (?CjguiTextSessionRecoveryDraft) -> Unit
    private var state: Int64 = 0 // available, claimed, settled

    public init(settle: (?CjguiTextSessionRecoveryDraft) -> Unit) {
        this.settleCallback = settle
    }

    func claim(): Bool {
        if (this.state != 0) { return false }
        this.state = 1
        return true
    }

    func finish(draft: ?CjguiTextSessionRecoveryDraft): Unit {
        if (this.state != 1) { return }
        this.state = 2
        this.settleCallback(draft)
    }
}

/// 恢复草稿队列容量:未处理草稿并存的上界。容量在组合 begin 处生效——
/// 已满时新的组字被具名拒绝(`recovery_draft_capacity`),中断后绝不静默覆盖。
public let CJGUI_TEXT_SESSION_MAX_RECOVERY_DRAFTS: Int64 = 2

/// 普通文字意图（Astra Q5 共同处理器词汇）：一次按键表达的**用户级**动作。
/// 单位是用户感知字素（平台 oracle），不是 UTF-8/UTF-16 标量。
public enum CjguiTextPlainIntent {
    | DeleteBackward
    | DeleteForward
    | MoveLeft
    | MoveRight
    | ExtendLeft
    | ExtendRight
    | MoveDocumentStart
    | MoveDocumentEnd
    | ExtendDocumentStart
    | ExtendDocumentEnd
}

/// 一次普通文字意图的判决结果。`handled=false` 是具名拒绝（零写入、零选区
/// 变化），调用方不得再让平台默认行为执行一遍；`wroteOwner=true` 表示恰好一
/// 笔 owner 事务（移动/扩选恒为 false）。
public class CjguiPlainIntentOutcome {
    public let handled: Bool
    public let reason: String
    public let wroteOwner: Bool
    public let selectionStart16: Int64
    public let selectionEnd16: Int64

    init(handled!: Bool, reason!: String, wroteOwner!: Bool, start16!: Int64, end16!: Int64) {
        this.handled = handled
        this.reason = reason
        this.wroteOwner = wroteOwner
        this.selectionStart16 = start16
        this.selectionEnd16 = end16
    }
}
