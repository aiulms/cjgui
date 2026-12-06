package cjgui

import std.collection.*
import std.env.*
import std.time.*

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_begin_source_composition_handoff(session: UInt64, composition: UInt64,
        binding: UInt64, document: CString, documentEpoch: Int64, window: UInt64, context: UInt64,
        before: Int64, beforeRevision: Int64, anchorByte: Int64, focusByte: Int64, precedingTransfer: UInt64,
        outIdentity: CPointer<UInt64>): Int32
    func cjgui_internal_renderer_finish_source_composition_without_install(session: UInt64, composition: UInt64,
        binding: UInt64, unchanged: UInt8): Int32
}

func cjguiSelectionUtf16Length(value: String): Int64 {
    var length: Int64 = 0
    for (rune in value.runes()) {
        length += if (rune.toString().size == 4) {
            2
        } else {
            1
        }
    }
    return length
}

/// Actual native source-selection transfer proof. A proves where the current
/// source proxy came from; B proves only the real local intersection held by
/// TextKit. Product code receives this proof from the window and cannot build
/// one from a same-valued mirror.
public class CjguiInstalledSelectionInputProof {
    public let transferId: UInt64
    public let inputId: UInt64
    public let inputSequence: UInt64
    public let previousInputSequence: UInt64
    public let sourceInstalledNonce: UInt64
    public let rendererSessionGeneration: UInt64
    public let windowInstanceToken: UInt64
    public let sourceBindingEpoch: UInt64
    public let sourceContextEpoch: Int64
    public let sourceMirrorRevision: Int64
    public let sourceOwnerVersion: Int64
    public let sourceStartByte: Int64
    public let sourceEndByte: Int64
    public let sourceProxyGeneration: UInt64
    public let sourceSelectionRevision: UInt64
    public let sourceNodeId: Int64
    public let sourceResourceId: Int64
    public let sourceSceneVersion: Int64
    public let sourceSelectionStart16: Int64
    public let sourceSelectionEnd16: Int64
    public let sourceBody: String
    public let targetNodeId: Int64
    public let targetResourceId: Int64
    public let targetProjectionVersion: Int64
    public let targetSceneVersion: Int64
    public let targetBindingEpoch: UInt64
    public let targetNodeKind: Int64
    public let targetSelectionRevision: UInt64
    public let targetProxyGeneration: UInt64
    public let targetSelectionStart16: Int64
    public let targetSelectionEnd16: Int64
    public let targetFocus16: Int64
    public let targetBody: String
    public let editStart16: Int64
    public let editEnd16: Int64
    public let replacement: String
    init(transferId: UInt64, inputId: UInt64, sequence: UInt64, previous: UInt64,
        sourceNonce: UInt64, sessionGeneration: UInt64, windowToken: UInt64, sourceBinding: UInt64,
        sourceContext: Int64, sourceMirror: Int64, ownerVersion: Int64, sourceStart: Int64,
        sourceEnd: Int64, sourceProxy: UInt64, sourceSelectionRevision: UInt64,
        sourceNode: Int64, sourceResource: Int64, sourceScene: Int64,
        sourceSelectionStart: Int64, sourceSelectionEnd: Int64, sourceBody: String,
        targetNode: Int64, targetResource: Int64, targetProjection: Int64, targetScene: Int64,
        targetBinding: UInt64,
        targetKind: Int64, targetSelectionRevision: UInt64, targetProxyGeneration: UInt64,
        targetSelectionStart: Int64, targetSelectionEnd: Int64,
        targetFocus: Int64, targetBody: String, editStart: Int64, editEnd: Int64,
        replacement: String) {
        this.transferId = transferId; this.inputId = inputId
        this.inputSequence = sequence; this.previousInputSequence = previous
        this.sourceInstalledNonce = sourceNonce; this.rendererSessionGeneration = sessionGeneration
        this.windowInstanceToken = windowToken; this.sourceBindingEpoch = sourceBinding
        this.sourceContextEpoch = sourceContext; this.sourceMirrorRevision = sourceMirror
        this.sourceOwnerVersion = ownerVersion; this.sourceStartByte = sourceStart
        this.sourceEndByte = sourceEnd; this.sourceProxyGeneration = sourceProxy
        this.sourceSelectionRevision = sourceSelectionRevision; this.sourceNodeId = sourceNode
        this.sourceResourceId = sourceResource; this.sourceSceneVersion = sourceScene
        this.sourceSelectionStart16 = sourceSelectionStart; this.sourceSelectionEnd16 = sourceSelectionEnd
        this.sourceBody = sourceBody; this.targetNodeId = targetNode
        this.targetResourceId = targetResource; this.targetProjectionVersion = targetProjection
        this.targetSceneVersion = targetScene; this.targetNodeKind = targetKind
        this.targetBindingEpoch = targetBinding
        this.targetSelectionRevision = targetSelectionRevision
        this.targetProxyGeneration = targetProxyGeneration
        this.targetSelectionStart16 = targetSelectionStart; this.targetSelectionEnd16 = targetSelectionEnd
        this.targetFocus16 = targetFocus; this.targetBody = targetBody
        this.editStart16 = editStart; this.editEnd16 = editEnd; this.replacement = replacement
    }
}

/// Product-authorized, owner-global selection identity for one text input.
/// The endpoints preserve direction; only their min/max are used for a write.
public class CjguiOwnerSelectionChoice {
    public let documentId: String
    public let sessionEpoch: Int64
    public let contentVersion: Int64
    public let acceptedProjectionId: Int64
    public let contextEpoch: Int64
    public let selectionRevision: Int64
    public let choiceId: Int64
    public let anchorByte: Int64
    public let focusByte: Int64
    public init(documentId: String, sessionEpoch: Int64, contentVersion: Int64,
        acceptedProjectionId: Int64, contextEpoch: Int64, selectionRevision: Int64,
        choiceId: Int64, anchorByte: Int64, focusByte: Int64) {
        this.documentId = documentId; this.sessionEpoch = sessionEpoch
        this.contentVersion = contentVersion; this.acceptedProjectionId = acceptedProjectionId
        this.contextEpoch = contextEpoch; this.selectionRevision = selectionRevision
        this.choiceId = choiceId; this.anchorByte = anchorByte; this.focusByte = focusByte
    }
}

/// Typed edit captured before TextKit changes the B proxy. `replacement` is
/// the actual delegate payload; editStart/editEnd remain B-local evidence.
public class CjguiInstalledSelectionInput {
    public let proof: CjguiInstalledSelectionInputProof
    public init(proof: CjguiInstalledSelectionInputProof) { this.proof = proof }
}

/// Optional owner boundary for an ordinary insert/Delete arriving on the
/// verified B TextKit surface of an installed A-to-B selection transfer.
/// The callback returns the product's directed, owner-global choice; the
/// window never derives it from B-local UTF-16 coordinates.
public interface CjguiComposableUiInstalledSelectionInputProvider {
    func authorizeInstalledSelectionInput(proof: CjguiInstalledSelectionInputProof):
        ?CjguiOwnerSelectionChoice
    func installedSelectionChoiceIsCurrent(choice: CjguiOwnerSelectionChoice): Bool
}

let cjguiInstalledRangeOwnerFirstPasteWithChoice: UInt32 = 6u32

class CjguiSelectionTransferProofContext {
    let candidate: CjguiInternalSelectionTransferCandidate
    let sourceBody: String
    let sourceSemantic: ?CjguiTextSelectionTicket
    var receipt: CjguiInternalSelectionTransferReceipt
    var currentTargetBody: String
    var lastInputSequence: UInt64
    var active: Bool = false
    var reservation: ?CjguiSourceSelectionReservation = None
    // Facts returned for this exact explicit install, not authority inferred
    // from the current native context or a later completion.
    var nativeCapsuleRetired: Bool = false
    var ownerDescriptorReleased: Bool = false
    let pointerDispatch: ?CjguiMacTextPointerSelectionDispatch
    private var proofTraceCount: Int64 = 0
    init(candidate: CjguiInternalSelectionTransferCandidate, sourceBody: String, targetBody: String,
        pointerDispatch!: ?CjguiMacTextPointerSelectionDispatch = None,
        sourceSemantic!: ?CjguiTextSelectionTicket = None) {
        this.candidate = candidate
        this.pointerDispatch = pointerDispatch
        this.sourceBody = sourceBody
        this.sourceSemantic = sourceSemantic
        this.currentTargetBody = targetBody
        this.lastInputSequence = candidate.sourceAcceptedSequence
        this.receipt = CjguiInternalSelectionTransferReceipt()
    }
    private func traceProof(claim: InternalRendererInstalledRangeClaim, outcome: String): Unit {
        if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isNone() || proofTraceCount>=4) { return }
        proofTraceCount+=1
        let raw=claim.raw
        getStdOut().writeln("CJGUI_INSTALL_PROOF outcome=${outcome} transfer=${candidate.transferId} nonce=${raw.nonce} flags=${raw.flags} proxy=${raw.proxyGeneration}:${receipt.proxyGeneration} revision=${raw.selectionRevision}:${receipt.selectionRevision} binding=${raw.bindingEpoch}:${receipt.bindingEpoch} scene=${raw.installedSceneVersion}:${candidate.targetSceneVersion} previous=${raw.previousSeq}:${lastInputSequence} seq=${raw.seq} active=${active} body_matches=${claim.input.preBody==currentTargetBody}")
        getStdOut().flush()
    }
    func activate(receipt: CjguiInternalSelectionTransferReceipt): Unit {
        this.receipt = receipt
        this.active = receipt.proxyGeneration != 0u64 && receipt.firstResponder == 1u8
    }
    func proof(claim: InternalRendererInstalledRangeClaim, inputId: UInt64):
        ?CjguiInstalledSelectionInputProof {
        let raw = claim.raw
        let input = claim.input
        if (!active || inputId == 0u64 || raw.proxyGeneration != receipt.proxyGeneration ||
            raw.selectionRevision != receipt.selectionRevision ||
            raw.rendererSessionGeneration != candidate.sourceRendererSessionGeneration ||
            raw.windowInstanceToken != candidate.sourceWindowInstanceToken ||
            (raw.flags != 2u32 && raw.flags != cjguiInstalledRangeOwnerFirstPasteWithChoice) ||
            raw.nonce != candidate.transferId ||
            raw.bindingEpoch != receipt.bindingEpoch ||
            raw.nodeId != candidate.targetNodeId || raw.resourceId != candidate.targetResourceId ||
            raw.installedSceneVersion != candidate.targetSceneVersion ||
            raw.previousSeq != lastInputSequence || raw.seq <= raw.previousSeq ||
            input.preBody != currentTargetBody || raw.selectionEnd16 < raw.selectionStart16 ||
            Int64(raw.selectionEnd16) > cjguiUtf16Length(input.preBody) ||
            UInt64(raw.rangeStart16) + UInt64(raw.rangeLength16) > UInt64(cjguiUtf16Length(input.preBody))) {
            this.traceProof(claim, "refused")
            return None
        }
        this.traceProof(claim, "accepted")
        return Some(CjguiInstalledSelectionInputProof(
            candidate.transferId, inputId, raw.seq, raw.previousSeq,
            candidate.sourceInstalledNonce, candidate.sourceRendererSessionGeneration,
            candidate.sourceWindowInstanceToken, candidate.sourceBindingEpoch,
            Int64(candidate.sourceContextEpoch), Int64(candidate.sourceMirrorRevision),
            candidate.sourceOwnerVersion, Int64(candidate.sourceStartByte), Int64(candidate.sourceEndByte),
            candidate.sourceProxyGeneration, candidate.sourceSelectionRevision,
            Int64(candidate.sourceNodeId), candidate.sourceResourceId, Int64(candidate.sourceSceneVersion),
            Int64(candidate.sourceSelectionStart16), Int64(candidate.sourceSelectionEnd16), sourceBody,
            Int64(receipt.nodeId), receipt.resourceId, Int64(receipt.projectionVersion),
            Int64(receipt.sceneVersion), receipt.bindingEpoch, Int64(receipt.nodeKind), receipt.selectionRevision,
            receipt.proxyGeneration, Int64(raw.selectionStart16),
            Int64(raw.selectionEnd16), Int64(raw.selectionEnd16), input.preBody,
            Int64(raw.rangeStart16), Int64(raw.rangeStart16) + Int64(raw.rangeLength16), claim.replacement))
    }
}

/// One owner decision whose native FIFO ACK has not fully settled yet. The
/// immutable claim/decision and input identity stay together until native
/// confirmation and (when present) managed memo retirement both succeed.
class CjguiHeldInstalledRangeSettlement {
    let claim: InternalRendererInstalledRangeClaim
    let decision: CjguiTextSessionEdit
    let session: CjguiTextSession
    let transferId: UInt64
    let inputId: UInt64
    let needsMemoRetirement: Bool
    let proofContext: ?CjguiSelectionTransferProofContext
    var nativeAckConfirmed: Bool = false
    var lastNativeAckStatus: Int32 = CJGUI_INTERNAL_RENDERER_OK
    var ownerHandoffId: UInt64 = 0u64
    var ownerHandoffTarget: ?CjguiSourceSelectionSnapshot = None

    init(claim: InternalRendererInstalledRangeClaim, decision: CjguiTextSessionEdit,
        session: CjguiTextSession, transferId: UInt64, inputId: UInt64,
        needsMemoRetirement: Bool,
        proofContext: ?CjguiSelectionTransferProofContext) {
        this.claim = claim
        this.decision = decision
        this.session = session
        this.transferId = transferId
        this.inputId = inputId
        this.needsMemoRetirement = needsMemoRetirement
        this.proofContext = proofContext
    }
}

// A real history callback has already written the owner once. Only this exact
// receipt may be confirmed on a later pump; the callback is never retained.
class CjguiHeldCaretOwnerReceipt {
    let input: InternalRendererInputProvenance
    let before: CjguiTextSelectionTicket
    let target: CjguiTextSelectionTicket
    let afterVersion: Int64
    let ownerCommandReceipt: ?CjguiOwnerCommandReceipt
    init(input: InternalRendererInputProvenance, before: CjguiTextSelectionTicket,
        target: CjguiTextSelectionTicket, afterVersion: Int64,
        ownerCommandReceipt!: ?CjguiOwnerCommandReceipt = None) {
        this.ownerCommandReceipt = ownerCommandReceipt
        this.input = input
        this.before = before
        this.target = target
        this.afterVersion = afterVersion
    }
}

class CjguiSelectionTransferReceiptBox {
    var value: ?CjguiInternalSelectionTransferReceipt = None
}

class CjguiSelectionInstallStatusBox {
    var value: Int32 = -1
}

/// An application maps the first replacement range of a presentation TEXT
/// composition to its own source coordinates. The window retains the returned
/// single-use credential and owns all subsequent IME phases and recovery.
public class CjguiMappedCompositionRange {
    public let prepared: ?CjguiPreparedSourceRange
    public let reason: String

    public init(prepared: ?CjguiPreparedSourceRange, reason!: String = "") {
        this.prepared = prepared
        this.reason = reason
    }
}

public interface CjguiComposableUiCompositionRangeProvider {
    func prepareCompositionSourceRange(node: CjguiComposableUiLayoutNode,
        start16: Int64, end16: Int64, sceneVersion: Int64): CjguiMappedCompositionRange
}

/// The installed state of one reanchor attempt: which platform mechanism the
/// live marked run survived with, and where the marked run and its inner
/// selection actually sit afterwards. `installed=false` means NOTHING was
/// changed — the caller must cancel the composition, not treat it as continued.
/// The readback fields describe the proxy, so a caller can bind a receipt to the
/// exact draft revision instead of trusting its own request.
public class CjguiCompositionReanchorReceipt {
    public let installed: Bool
    /// 1 = the marked run survived the storage update; 2 = it was re-installed
    /// through the ordinary client entry; 0 when not installed.
    public let mechanism: Int64
    public let markedStart16: Int64
    public let markedLength16: Int64
    public let innerStart16: Int64
    public let innerEnd16: Int64
    public let status: Int32

    public init(installed: Bool, mechanism: Int64, markedStart16: Int64, markedLength16: Int64,
        innerStart16: Int64, innerEnd16: Int64, status: Int32) {
        this.installed = installed
        this.mechanism = mechanism
        this.markedStart16 = markedStart16
        this.markedLength16 = markedLength16
        this.innerStart16 = innerStart16
        this.innerEnd16 = innerEnd16
        this.status = status
    }

    public static func refused(status: Int32): CjguiCompositionReanchorReceipt {
        return CjguiCompositionReanchorReceipt(false, 0, 0, 0, 0, 0, status)
    }

    public func describe(): String {
        return "installed=${this.installed} mechanism=${this.mechanism} " +
            "marked=${this.markedStart16}:${this.markedLength16} " +
            "inner=${this.innerStart16}:${this.innerEnd16} status=${this.status}"
    }
}

/// Optional revision of accepted business owner truth, independent of
/// `uiSceneVersion()` and generated structure versions. Advance it for every
/// independently accepted owner write, including a same-value replacement;
/// a generated structure reorder alone must leave it unchanged. Without this
/// boundary the window conservatively rotates native text editing context.
/// Return a nonnegative monotonic revision; -1 disables this continuation.
public interface CjguiComposableUiBusinessOwnerRevisionProvider {
    func uiBusinessOwnerRevision(): Int64
}

// A recycled renderer slot cannot inherit either a local-edit handoff or an
// owner-stable reordering handoff. Compare the whole field binding and focus
// domain; geometry, paint and caption may change without changing ownership.
func cjguiSameFocusedTextBinding(previous: CjguiComposableUiLayoutNode,
    candidate: CjguiComposableUiLayoutNode,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64): Bool {
    if (focusedNodeId < 0 || previous.nodeId != focusedNodeId || previous.resourceId != focusedResourceId ||
        previous.nodeKind != focusedNodeKind || !previous.canReceiveInput() || !candidate.canReceiveInput()) {
        return false
    }
    if (candidate.nodeKind != CJGUI_COMPOSABLE_UI_TEXT_INPUT && candidate.nodeKind !=
        CJGUI_COMPOSABLE_UI_INTEGER_INPUT && candidate.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
        return false
    }
    return previous.nodeId == candidate.nodeId && previous.identityKey == candidate.identityKey &&
        previous.semanticId == candidate.semanticId && previous.nodeKind == candidate.nodeKind &&
        previous.resourceId == candidate.resourceId && previous.fieldId == candidate.fieldId &&
        previous.actionName == candidate.actionName && previous.operationActionName == candidate.operationActionName &&
        previous.operationResourceId == candidate.operationResourceId && previous.displayValueRole == candidate
        .displayValueRole && previous.inputScopeId == candidate.inputScopeId && previous.layerId == candidate.layerId &&
        previous.layerKind == candidate.layerKind && previous.isEnabled == candidate.isEnabled && previous.isReadOnly ==
        candidate.isReadOnly && previous.tabInsertsText == candidate.tabInsertsText &&
        previous.semanticIncarnation == candidate.semanticIncarnation
}

// A native present may be needed only because another node moved or repainted.
// Restage the focused editor with the existing native continuation hint only
// when the accepted owner and every field-binding identity still match.
func cjguiPreservesOwnerStableText(previous: CjguiComposableUiLayoutNode,
    candidate: CjguiComposableUiLayoutNode, acceptedOwnerRevision: Int64, candidateOwnerRevision: Int64,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64): Bool {
    return acceptedOwnerRevision >= 0 && candidateOwnerRevision == acceptedOwnerRevision &&
        cjguiSameFocusedTextBinding(previous, candidate, focusedNodeId, focusedResourceId, focusedNodeKind) &&
        previous.value == candidate.value
}

func cjguiLocalTextOwnerRevisionMatches(providerExists: Bool, localRevision: Int64,
    candidateRevision: Int64): Bool {
    return !providerExists || (localRevision >= 0 && candidateRevision == localRevision)
}

func cjguiOwnerRevisionRequiresNativeTextReconcile(acceptedRevision: Int64, candidateRevision: Int64,
    focused: CjguiComposableUiLayoutNode, focusedNodeId: Int64, focusedResourceId: Int64,
    focusedNodeKind: Int64): Bool {
    return (acceptedRevision >= 0 || candidateRevision >= 0) && candidateRevision != acceptedRevision &&
        cjguiSameFocusedTextBinding(focused, focused, focusedNodeId, focusedResourceId, focusedNodeKind)
}

func cjguiFocusedTextBindingRequiresNativeReconcile(accepted: CjguiComposableUiLayoutNode,
    candidate: CjguiComposableUiLayoutNode, focusedNodeId: Int64, focusedResourceId: Int64,
    focusedNodeKind: Int64): Bool {
    return cjguiSameFocusedTextBinding(accepted, accepted, focusedNodeId, focusedResourceId, focusedNodeKind) &&
        !cjguiSameFocusedTextBinding(accepted, candidate, focusedNodeId, focusedResourceId, focusedNodeKind)
}

/// Optional invalidation boundary for a captured continuous control. A
/// controller may expose an owner-scoped revision for one pointer target so
/// unrelated scene changes (for example a different document or status row)
/// do not revoke a live drag. The returned revision must advance whenever an
/// independently accepted write changes that target's owner truth. Controllers
/// also keep this revision stable only while the target's source mapping is
/// unchanged: retained mapped selections reuse this same invalidation boundary
/// when an unrelated accepted scene replaces a private preparation.
/// Controllers that do not implement this interface retain the conservative whole-scene
/// invalidation policy.
public interface CjguiComposableUiPointerCaptureVersionProvider {
    func pointerCaptureVersion(node: CjguiComposableUiLayoutNode): Int64
}

public enum CjguiComposableUiTextPointerRegion {
    Outside | Background | Target
}

/// Lets a text owner include the empty parts of its editing surface in
/// physical primary-button hit testing. A background hit resolves to the
/// nearest visible target in that accepted input scope. The target's normal
/// pointer and text-selection contracts still decide the source position.
public interface CjguiComposableUiTextPointerRegionProvider {
    func textPointerRegion(node: CjguiComposableUiLayoutNode): CjguiComposableUiTextPointerRegion
}

// Compact native focus-scope IDs are assigned by Cangjie for a single staged
// scene.  Keep the prior first-seen order, but use a key table so a complex
// tree with many independent layers does not repeatedly linearly scan every
// scope seen before it.  The table is temporary transaction metadata: it
// contains no controller/domain object and is discarded after each refresh.
class CjguiComposableUiNativeInputScopeTable {
    private let codes: HashMap<String, UInt64>
    private var nextCode: UInt64

    init() {
        this.codes = HashMap<String, UInt64>()
        this.nextCode = 1u64
    }

    func codeFor(value: String): UInt64 {
        if (value.size == 0) {
            return 0u64
        }
        if (let Some(existing) <- codes.get(value)) {
            return existing
        }
        let assigned = nextCode
        let _ = codes.add(value, assigned)
        nextCode += 1u64
        return assigned
    }
}

/// A1：一次 PENDING 提交的原事务。native 拥有提交任务、原生资源与提交结果；
/// 核心记录「结算这一次提交」所需的全部原事实，使“提交新候选”与“查询原提交”
/// 拆成两个入口之后，收尾仍然只用原事实完成，不去读最新 owner。
///
/// 保存的可变对象引用都是**本次候选自己的快照**（`cloneForWindowCandidate()` /
/// `sceneWithResolvedInteractionPaint()` 的产物），不会被后续候选就地改写，因此
/// “保存引用”在这里等价于保存原事实。viewport 的 staged 数据属于窗口对象，仍在
/// 原处保留，直到本次结算把它提升或丢弃。
// A1 注入开关（默认恒 false，休眠）：仅由测试变体的验证接缝置位；普通产物
// 没有任何写入路径（verify 文件不编入）。置位后，生产结算路径的接受/回滚
// 回调以显式异常失败——异常结果仍由生产 settle 逻辑裁决（终止收敛），
// 闸门本身只注入失败，不产生任何“成功”。
public var CJGUI_WINDOW_GATE_ACCEPTANCE_THROW = false

// A paced candidate has completed Cangjie build/layout, but has made NO native
// staging or present call. Accepted input keeps its original native scene. The
// next legal owner turn either submits these exact frozen values or retires the
// candidate before an accepted input/owner invalidation can read staged facts.
class CjguiCandidateSelectionTransfer {
    let projection: CjguiComposableUiCandidateSelectionProjection
    let context: CjguiSelectionTransferProofContext
    let continuation: ?CjguiMacTextPointerContinuation
    let ownerHandoffIdentity: UInt64
    init(projection: CjguiComposableUiCandidateSelectionProjection, context: CjguiSelectionTransferProofContext,
        continuation: ?CjguiMacTextPointerContinuation, ownerHandoffIdentity!: UInt64 = 0u64) {
        this.projection = projection
        this.context = context
        this.continuation = continuation
        this.ownerHandoffIdentity = ownerHandoffIdentity
    }
}

// The original installed input may outlive its materialized paint fragment.
// Only a genuine passive-origin candidate can first acquire this one role.
// It retains immutable provenance, never old hit/caret geometry or another FIFO.
class CjguiResidentInstalledSelectionSource {
    let completed: CjguiInstalledSelectionCompletion
    let viewport: CjguiComposableUiScrollViewport
    let container: CjguiComposableUiLayoutNode
    init(completed: CjguiInstalledSelectionCompletion, viewport: CjguiComposableUiScrollViewport,
        container: CjguiComposableUiLayoutNode) {
        this.completed = completed; this.viewport = viewport; this.container = container
    }
}

/// Committed and marked text in the installed receiver's separate startup draft.
/// Reading it never writes the text owner or changes its source selection.
public class CjguiDeferredTextInputDraft {
    public let identity: UInt64
    public let text: String
    public let detached: Bool
    public let composing: Bool
    public let full: Bool

    init(identity: UInt64, text: String, detached: Bool, composing: Bool, full: Bool) {
        this.identity = identity
        this.text = text
        this.detached = detached
        this.composing = composing
        this.full = full
    }

    /// For an explicit recovery action after automatic insertion has been retired.
    public func asRecoveryDraft(source: CjguiSourceSelectionSnapshot, cause: String): CjguiTextSessionRecoveryDraft {
        return CjguiTextSessionRecoveryDraft(Int64(1125899906842624u64 + identity), text,
            min(source.anchorByte, source.focusByte), max(source.anchorByte, source.focusByte), source.version,
            -1, -1, -1, source.documentId, 1, "deferred_open_input", cause)
    }
}

/// 会话释放前最后一次已结算事件后的不可变计数快照（带绑定身份）。活计数在
/// close/换绑照常清零；窗口退出循环后的汇总读这份终局，不拿若干帧前采样冒充。
/// 守恒：rangeDecisions == acceptedEdits + refusedEdits + zeroWriteSelections。
/// acceptedEdits 只计实际正文接受（owner 写入），移动/扩选不计入。
public class CjguiTextSessionTerminalCounters {
    public let bindingNodeId: Int64
    public let bindingResourceId: UInt32
    public let bindingNodeKind: Int64
    public let bindingEpoch: UInt64
    public let rangeDecisions: Int64
    public let acceptedEdits: Int64
    public let refusedEdits: Int64
    public let zeroWriteSelections: Int64
    public let restores: Int64
    public let restoreFailures: Int64
    public let compositionDecisions: Int64
    public let compositionRefusals: Int64

    init(bindingNodeId: Int64, bindingResourceId: UInt32, bindingNodeKind: Int64,
        bindingEpoch: UInt64, rangeDecisions: Int64, acceptedEdits: Int64,
        refusedEdits: Int64, zeroWriteSelections: Int64, restores: Int64,
        restoreFailures: Int64, compositionDecisions: Int64, compositionRefusals: Int64) {
        this.bindingNodeId = bindingNodeId
        this.bindingResourceId = bindingResourceId
        this.bindingNodeKind = bindingNodeKind
        this.bindingEpoch = bindingEpoch
        this.rangeDecisions = rangeDecisions
        this.acceptedEdits = acceptedEdits
        this.refusedEdits = refusedEdits
        this.zeroWriteSelections = zeroWriteSelections
        this.restores = restores
        this.restoreFailures = restoreFailures
        this.compositionDecisions = compositionDecisions
        this.compositionRefusals = compositionRefusals
    }
}

/// Identity of a text-geometry answer: which fragment, and under which versions. Astra: geometry that
/// cannot name its identity must not be used to place a caret or a selection overlay.
public class CjguiComposableTextGeometryIdentity {
    public let fragmentNodeId: Int64
    public let contentVersion: Int64
    public let layoutVersion: Int64
    public let transformVersion: Int64

    public init(fragmentNodeId: Int64, contentVersion: Int64, layoutVersion: Int64, transformVersion: Int64) {
        this.fragmentNodeId = fragmentNodeId
        this.contentVersion = contentVersion
        this.layoutVersion = layoutVersion
        this.transformVersion = transformVersion
    }
}

/// One geometry answer. `reason` is a NAMED refusal (never a silent zero rect):
/// `pending`, `stale_layout`, `out_of_coverage`, `invalid_utf8_boundary`, `grapheme_boundary`,
/// `unavailable`. Coordinates, when available, are window content logical points.
public class CjguiComposableTextGeometry {
    public let available: Bool
    public let isPartial: Bool
    public let reason: String
    public let identity: CjguiComposableTextGeometryIdentity
    public let xPt: Float64
    public let yPt: Float64
    public let widthPt: Float64
    public let heightPt: Float64

    public init(available: Bool, isPartial: Bool, reason: String, identity: CjguiComposableTextGeometryIdentity,
        xPt: Float64, yPt: Float64, widthPt: Float64, heightPt: Float64) {
        this.available = available
        this.isPartial = isPartial
        this.reason = reason
        this.identity = identity
        this.xPt = xPt
        this.yPt = yPt
        this.widthPt = widthPt
        this.heightPt = heightPt
    }

    public static func pending(identity: CjguiComposableTextGeometryIdentity, reason: String): CjguiComposableTextGeometry {
        return CjguiComposableTextGeometry(false, false, reason, identity, 0.0, 0.0, 0.0, 0.0)
    }
}

/// 垂直导航一次查询的命名结果（M1，2026-09-30）：不再用 `None` 合并「几何未就绪 /
/// 真实行界 / 身份过期 / 字素服务失败」。只有 `Ready` 携带新位置；`AtLineBoundary`
/// 是**已证实**的本排版内无相邻落点（由停靠点邻接查询确认），可交给调用方的片段
/// 邻接语义；`NeedPrepare`/`Rejected` 一律保持原 caret/选区零写入。
public enum CjguiVerticalMoveResult {
    | Ready(Int64, Float64, UInt32)
    | AtLineBoundary
    | NeedPrepare(String)
    | Rejected(String)
}

/// A cross-node TEXT edge hit whose scene, row, layout lease, stop and UTF-8
/// display byte were validated against one accepted native layout.
public enum CjguiNodeEdgeLandingResult {
    | Ready(Int64, Float64, UInt32)
    | NeedPrepare(String)
    | Rejected(String)
}

/// Common intent admission. Only NotApplicable permits platform fallback.
/// Retained keeps a request id until selectionRestoreState reports completion;
/// it neither claims a committed selection nor repeats the key on the platform.
public enum CjguiPlainIntentDisposition {
    | NotApplicable
    | Success
    | Retained(Int64)
    | AtBoundary
    | NeedPrepare(String)
    | Refused(String)
}

/// 带身份的选区恢复请求（组二）：窗口持有的待办数据。
public class CjguiAcceptedSelectionTicket {
    let bindingEpoch: UInt64
    let semantic: CjguiTextSelectionTicket
    let sceneVersion: Int64
    let nodeId: Int64
    let resourceId: Int64
    let nodeKind: Int64
    let value: String
    init(binding: UInt64, semantic: CjguiTextSelectionTicket, scene: Int64, node: Int64,
        resource: Int64, kind: Int64, value: String) {
        this.bindingEpoch = binding
        this.semantic = semantic
        this.sceneVersion = scene
        this.nodeId = node
        this.resourceId = resource
        this.nodeKind = kind
        this.value = value
    }
}

/// One retained physical arrow input waiting for its accepted owner scene.
/// The identity and source ticket are copied from the actual window pump; the
/// framework does not synthesize navigation events for product callbacks.
public class CjguiVisualInputIntent {
    public let rendererSessionGeneration: UInt64
    public let sequence: UInt64
    public let previousSequence: UInt64
    public let acceptedSourceTicket: ?CjguiAcceptedSelectionTicket
    public let installedSource: ?CjguiInstalledTextIntentProof
    /// Accepted-display records only. Installed records expose installedSource.
    public prop sourceTicket: CjguiAcceptedSelectionTicket { get() { return acceptedSourceTicket.getOrThrow() } }
    public let direction: String
    public let shift: Bool
    public let preferredX: Float64
    public let transferId: UInt64
    let sourceChoice: ?CjguiSourceSelectionSnapshot
    let confirmationSource: ?CjguiAcceptedSelectionTicket
    let confirmationPreferredX: Float64
    init(rendererSessionGeneration: UInt64, sequence: UInt64, previousSequence: UInt64,
        sourceTicket: ?CjguiAcceptedSelectionTicket, direction: String, shift: Bool,
        preferredX: Float64, transferId: UInt64,
        sourceChoice!: ?CjguiSourceSelectionSnapshot = None,
        installedSource!: ?CjguiInstalledTextIntentProof = None,
        confirmationSource!: ?CjguiAcceptedSelectionTicket = None, confirmationPreferredX!: Float64 = -1.0) {
        this.sourceChoice = sourceChoice
        this.confirmationSource = confirmationSource
        this.confirmationPreferredX = confirmationPreferredX
        this.rendererSessionGeneration = rendererSessionGeneration
        this.sequence = sequence
        this.previousSequence = previousSequence
        this.acceptedSourceTicket = sourceTicket
        this.installedSource = installedSource
        this.direction = direction
        this.shift = shift
        this.preferredX = preferredX
        this.transferId = transferId
    }
    func rebased(ticket: CjguiAcceptedSelectionTicket, preferred: Float64,
        choice!: ?CjguiSourceSelectionSnapshot = None): CjguiVisualInputIntent {
        return CjguiVisualInputIntent(rendererSessionGeneration, sequence, previousSequence,
            Some(ticket), direction, shift, preferred, transferId, sourceChoice: choice)
    }
    func withTransfer(transfer: UInt64): CjguiVisualInputIntent {
        return CjguiVisualInputIntent(rendererSessionGeneration, sequence, previousSequence,
            acceptedSourceTicket, direction, shift, preferredX, transfer, sourceChoice: sourceChoice,
            installedSource: installedSource,
            confirmationSource: confirmationSource, confirmationPreferredX: confirmationPreferredX)
    }
    func withConfirmation(ticket: CjguiAcceptedSelectionTicket, transfer: UInt64,
        preferred: Float64): CjguiVisualInputIntent {
        return CjguiVisualInputIntent(rendererSessionGeneration, sequence, previousSequence,
            acceptedSourceTicket, direction, shift, preferredX, transfer, sourceChoice: sourceChoice,
            installedSource: installedSource,
            confirmationSource: Some(ticket), confirmationPreferredX: preferred)
    }
}

public enum CjguiVisualInputIntentOutcome {
    | Committed
    | AtBoundary
    | Aborted
}

/// Experimental selection admission. Retained ids are completed by
/// selectionRestoreState; callbacks run only after the unique commit.
struct CjguiAcceptedSelectionAttempt {
    let committed: Bool
    let nativeStatus: Int32
    let restoredA: Bool
    let pending: Bool
    init(committed: Bool, nativeStatus: Int32, restoredA: Bool, pending!: Bool = false) {
        this.committed = committed
        this.nativeStatus = nativeStatus
        this.restoredA = restoredA
        this.pending = pending
    }
}

public enum CjguiSelectionSubmission {
    | Committed
    | Retained(Int64)
    | NotAdmitted(String)
}

struct CjguiPendingSelectionRestore {
    let id: Int64
    let bindingEpoch: UInt64
    let semantic: CjguiTextSelectionTicket
    let nodeId: Int64
    let resourceId: Int64
    let nodeKind: Int64
    let value: String
    let anchor16: Int64
    let focus16: Int64
    let sourceAnchor16: Int64
    let sourceFocus16: Int64
    let commitSourceSelection: Bool
    let sourceCoordinatesAreBytes: Bool
    let targetCaptureRevision: Int64
    let proxyOnlyPaint: Bool
    let foregroundOnly: Bool
    // Captured when the original restore is requested, never reconstructed
    // from a later mirror, scene or installed receipt.
    let frozenSourceChoice: ?CjguiSourceSelectionSnapshot
    let caretInputSequence: UInt64
    let pointerDispatch: ?CjguiMacTextPointerSelectionDispatch
    let publish: () -> Unit
    init(id: Int64, binding: UInt64, semantic: CjguiTextSelectionTicket, node: Int64,
        resource: Int64, kind: Int64, value: String, anchor: Int64, focus: Int64,
        sourceAnchor: Int64, sourceFocus: Int64, commitSource: Bool, publish: () -> Unit,
        sourceCoordinatesAreBytes!: Bool = false, targetCaptureRevision!: Int64 = -1,
        proxyOnlyPaint!: Bool = false, frozenSourceChoice!: ?CjguiSourceSelectionSnapshot = None,
        foregroundOnly!: Bool = false, caretInputSequence!: UInt64 = 0u64,
        pointerDispatch!: ?CjguiMacTextPointerSelectionDispatch = None) {
        this.pointerDispatch = pointerDispatch
        this.id = id
        this.bindingEpoch = binding
        this.semantic = semantic
        this.nodeId = node
        this.resourceId = resource
        this.nodeKind = kind
        this.value = value
        this.anchor16 = anchor
        this.focus16 = focus
        this.sourceAnchor16 = sourceAnchor
        this.sourceFocus16 = sourceFocus
        this.commitSourceSelection = commitSource
        this.sourceCoordinatesAreBytes = sourceCoordinatesAreBytes
        this.targetCaptureRevision = targetCaptureRevision
        this.proxyOnlyPaint = proxyOnlyPaint
        this.frozenSourceChoice = frozenSourceChoice
        this.foregroundOnly = foregroundOnly
        this.caretInputSequence = caretInputSequence
        this.publish = publish
    }

    // Reaffirming a live request does not sign a new source choice or replace
    // its transfer, callback, deadline/attempt budget or original input.
    func reassertionRefusal(binding: UInt64, semanticCurrent: Bool,
        choice: ?CjguiSourceSelectionSnapshot, node: Int64, resource: Int64, kind: Int64,
        body: String, a: Int64, b: Int64, sourceA: Int64, sourceB: Int64,
        sameInitialPurpose: Bool): String {
        if (id <= 0) { return "request_id" }
        if (bindingEpoch != binding) { return "binding" }
        if (!semanticCurrent) { return "semantic" }
        if (let Some(frozen) <- frozenSourceChoice) {
            let actual = match (choice) { case Some(value) => value; case None => return "source_owner_missing" }
            if (!cjguiSameSourceChoice(frozen, actual)) { return "source_choice" }
        } else if (choice.isSome()) { return "source_owner_added" }
        if (nodeId != node || resourceId != resource || nodeKind != kind) { return "target" }
        if (value != body) { return "body" }
        // A plain reassertion may have the old installed proxy range. Keep the
        // already mapped request and its more precise callback/geometry.
        if (commitSourceSelection) { return "" }
        if (!sameInitialPurpose || foregroundOnly || proxyOnlyPaint || sourceCoordinatesAreBytes ||
            targetCaptureRevision >= 0 || pointerDispatch.isSome()) { return "ordinary_purpose" }
        if (anchor16 != a || focus16 != b || sourceAnchor16 != sourceA || sourceFocus16 != sourceB) {
            return "ordinary_range"
        }
        return ""
    }

    func matchesCaretSourceRemap(accepted: CjguiTextSelectionTicket, binding: UInt64,
        sequence: UInt64, anchorByte: Int64, focusByte: Int64): Bool {
        let captured = match (frozenSourceChoice) { case Some(value) => value; case None => return false }
        return caretInputSequence != 0u64 && sequence == caretInputSequence && binding == bindingEpoch &&
            accepted.contextEpoch == semantic.contextEpoch && accepted.mirrorRevision == semantic.mirrorRevision &&
            accepted.contentVersion == semantic.contentVersion && accepted.sourceVersion == semantic.sourceVersion &&
            accepted.selectionRevision == semantic.selectionRevision && captured.version == semantic.contentVersion &&
            captured.revision == semantic.selectionRevision && anchorByte == captured.anchorByte &&
            focusByte == captured.focusByte && (!commitSourceSelection ||
                (sourceCoordinatesAreBytes && sourceAnchor16 == anchorByte && sourceFocus16 == focusByte))
    }
}

/// 水平**视觉**导航一次查询的命名结果（M2，2026-09-30）：邻位来自平台插入点
/// 几何（视觉顺序），落点已对齐簇边界。`AtBoundary` = 已证实的可视边界（首行
/// 之上/末行之下/空文），邻位字节与原字节相同；`Ready` 携带邻位 UTF-8 字节。
public enum CjguiVisualNeighborResult {
    | Ready(Int64, UInt32)
    | AtBoundary
    | NeedPrepare(String)
    | Rejected(String)
}

/// The exact native whole-value text and the owner revision that admitted it.
/// Until presentation catches up, only that same node may reuse the value.
struct CjguiWindowLocalTextValue {
    let nodeId: Int64
    let resourceId: Int64
    let nodeKind: Int64
    let value: String
    let revision: Int64

    init(nodeId: Int64, resourceId: Int64, nodeKind: Int64, value: String, revision: Int64) {
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.nodeKind = nodeKind
        this.value = value
        this.revision = revision
    }

    static func absent(): CjguiWindowLocalTextValue { return CjguiWindowLocalTextValue(-1, -1, -1, "", -1) }
}

private struct CjguiWindowTextNotificationPair {
    let session: UInt64
    let pair: UInt32
    let scene: UInt64
    let target: (UInt64, Int64, UInt32)
    let binding: UInt64
    let semanticEpoch: UInt64

    init(event: InternalRendererPumpResult, session: UInt64, binding: UInt64, semanticEpoch: UInt64) {
        this.session = session
        this.pair = event.textNotificationPair
        this.scene = event.projectionVersion
        this.target = (event.nodeId, event.resourceId, event.nodeKind)
        this.binding = binding
        this.semanticEpoch = semanticEpoch
    }

    func matches(event: InternalRendererPumpResult, session: UInt64, binding: UInt64, semanticEpoch: UInt64): Bool {
        return this.session == session && pair == event.textNotificationPair && scene == event.projectionVersion &&
            target[0] == event.nodeId && target[1] == event.resourceId && target[2] == event.nodeKind &&
            this.binding == binding && this.semanticEpoch == semanticEpoch
    }
}

class CjguiWindowLocalTextState {
    private var pendingValue = CjguiWindowLocalTextValue.absent()
    private var continuationValue = CjguiWindowLocalTextValue.absent()
    private var wholeNotification: ?CjguiWindowTextNotificationPair = None

    func pending(): CjguiWindowLocalTextValue { return pendingValue }
    func continuation(): CjguiWindowLocalTextValue { return continuationValue }
    func clearPending(): Unit { pendingValue = CjguiWindowLocalTextValue.absent() }
    func clearContinuation(): Unit {
        continuationValue = CjguiWindowLocalTextValue.absent()
        wholeNotification = None
    }

    /// A refused companion cannot undo an accepted whole value from the same TextKit callback.
    func settleTextNotification(event: InternalRendererPumpResult, session: UInt64, binding: UInt64,
        semanticEpoch: UInt64, applied: Bool): Bool {
        let previous = wholeNotification
        wholeNotification = None
        if (event.textNotificationPair == 0u32 || semanticEpoch == 0u64) { return false }
        if (event.eventKind == 28u32 && applied) {
            wholeNotification = Some(CjguiWindowTextNotificationPair(event, session, binding, semanticEpoch))
        } else if (event.eventKind == 51u32 && !applied) {
            if (let Some(whole) <- previous) { return whole.matches(event, session, binding, semanticEpoch) }
        }
        return false
    }

    func rememberHumanValue(node: CjguiComposableUiLayoutNode, value: String,
        businessRevision: () -> Int64, declarationVersion: () -> Int64): Unit {
        pendingValue = CjguiWindowLocalTextValue(node.nodeId, node.resourceId, node.nodeKind, value, businessRevision())
        continuationValue = CjguiWindowLocalTextValue(node.nodeId, node.resourceId, node.nodeKind, value, declarationVersion())
    }

    func rememberHumanValueFromController(node: CjguiComposableUiLayoutNode, value: String,
        controller: CjguiComposableUiController): Unit {
        pendingValue = CjguiWindowLocalTextValue(node.nodeId, node.resourceId, node.nodeKind, value,
            cjguiCurrentBusinessOwnerRevision(controller))
        // The declaration callback can reenter scene staging and read the
        // new pending value. The prior continuation remains in force until
        // that callback has completed.
        continuationValue = CjguiWindowLocalTextValue(node.nodeId, node.resourceId, node.nodeKind, value,
            controller.uiSceneVersion())
    }

    /// Continue at most one generation of the prior accepted local text value.
    /// No new input may borrow it after the owner has replaced the value.
    func resolveContinuation(eventKind: Int64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        eventText: String, projectionVersion: Int64, scene: CjguiComposableUiScene,
        focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64,
        controller: CjguiComposableUiController): CjguiComposableUiLayoutNode {
        if (eventKind != 28 || !cjguiEditableTextFocusKind(nodeKind) || projectionVersion + 1 != scene.version ||
            nodeId != continuation().nodeId || resourceId != continuation().resourceId || nodeKind !=
            continuation().nodeKind || nodeId != focusedNodeId || resourceId != focusedResourceId || nodeKind !=
            focusedNodeKind || eventText == continuation().value) {
            return CjguiComposableUiLayoutNode.missing()
        }
        // `scene` is a rendered input snapshot, not the real-time
        // domain owner.  In particular, an external same-object replacement
        // can leave its value unchanged while advancing the controller's
        // declared revision.  Admit this one callback only while the durable
        // owner still reports exactly the revision that accepted its first
        // local character.
        if (controller.uiSceneVersion() != continuation().revision) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let current = scene.nodeForId(nodeId)
        if (!current.canReceiveInput() || current.resourceId != resourceId || current.nodeKind != nodeKind ||
            current.value != continuation().value) {
            return CjguiComposableUiLayoutNode.missing()
        }
        return current
    }
}

/// Routes pointer feedback and tab navigation through the accepted scene and its interaction states.
class CjguiWindowInputFeedback {
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let controller: CjguiComposableUiController
    private let displayEffects: CjguiWindowDisplayProgressState
    private let focusNavigation: CjguiWindowFocusNavigation
    private let focusPublication: CjguiWindowFocusPublication
    private let hoverState: CjguiWindowHoverState
    private let layerFocus: CjguiWindowLayerFocus
    private let pressState: CjguiWindowPressState
    private let projectedFocus: CjguiWindowFocusState
    private let scenes: CjguiWindowScenePublication
    private let pressMotion: CjguiWindowPressMotionState

    init(acceptedSemanticBindings: CjguiWindowSemanticBindings, controller: CjguiComposableUiController,
        displayEffects: CjguiWindowDisplayProgressState, focusNavigation: CjguiWindowFocusNavigation,
        focusPublication: CjguiWindowFocusPublication, hoverState: CjguiWindowHoverState,
        layerFocus: CjguiWindowLayerFocus, pressState: CjguiWindowPressState,
        projectedFocus: CjguiWindowFocusState, scenes: CjguiWindowScenePublication,
        pressMotion: CjguiWindowPressMotionState) {
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.controller = controller
        this.displayEffects = displayEffects
        this.focusNavigation = focusNavigation
        this.focusPublication = focusPublication
        this.hoverState = hoverState
        this.layerFocus = layerFocus
        this.pressState = pressState
        this.projectedFocus = projectedFocus
        this.scenes = scenes
        this.pressMotion = pressMotion
        pressState.bindMotionCancellation({ node =>
            let _ = controller.applyUiEvent(CjguiComposableUiEvent(node,
                CJGUI_COMPOSABLE_UI_EVENT_PRESS_CANCEL, "", 0, 0, scenes.input.version))
        })
    }

    /// 处理一个真实指针交互意图（43 hover / 44 leave / 45 press-down / 46 press-up /
    /// 47 cancel）。它与真实事件循环使用同一决策；返回真表示需要一次交互绘制投影。
    /// 抽成独立函数是为了让该状态机能被确定性地驱动（probe 使用同一条路径），
    /// 而不是为测试另开一条输入路由。
    func interactionStateFor(node: CjguiComposableUiLayoutNode, pressedAllowed!: Bool = true): Int64 {
        return cjguiInteractionStateFor(node, pressedAllowed, hoverState.node, pressState,
            projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
    }

    func candidateBindingEpoch(node: CjguiComposableUiLayoutNode, sceneVersion: Int64): UInt64 {
        return acceptedSemanticBindings.candidateEpoch(node, sceneVersion)
    }

    func paintLease(): (Bool, ?CjguiComposableUiPressLease) { return pressState.paintLease() }

    func pressLeaseIsContinuous(lease: CjguiComposableUiPressLease, scene: CjguiComposableUiScene,
        candidateModalLayerId: ?String): Bool {
        let node = scene.nodeForId(lease.node.nodeId)
        let modalLayerId = candidateModalLayerId ?? layerFocus.modalLayerId()
        let epoch = acceptedSemanticBindings.candidateEpoch(node, scene.version)
        if (let Some(handoff) <- pressState.motionHandoffForLease(lease.sequence)) {
            return cjguiPressLeaseIsContinuousWithMotion(lease, handoff, scene, modalLayerId, epoch)
        }
        return cjguiPressLeaseIsContinuousInScene(lease, scene, modalLayerId, epoch)
    }

    func reconcilePressLeaseAfterProjection(eventSchedule: CjguiWindowEventSchedule): Unit {
        if (pressState.reconcileAcceptedScene(scenes.input, layerFocus, acceptedSemanticBindings)) {
            eventSchedule.deferPaint()
        }
    }

    func reconcileHoverAfterProjection(): Unit { hoverState.reconcileAcceptedScene(scenes.input) }

    /// Hover and press feedback only affects the current accepted interaction.
    /// A rejected prefix may finish its old press without consuming help owed
    /// by a different dequeued input.
    func dispatchPumpedInteraction(event: InternalRendererPumpResult,
        consumeHelpRefresh!: Bool = true): (Bool, Bool) {
        let needsPaint = this.applyInteractionIntent(event.eventKind, event.nodeId, event.resourceId, event.nodeKind,
            event.projectionVersion, pressSequence: event.bindingEpoch,
            pointX: if (event.pointerGeometryAccepted) { event.pointerVisualX } else { Float64(event.pointerX) },
            pointY: if (event.pointerGeometryAccepted) { event.pointerVisualY } else { Float64(event.pointerY) })
        return (needsPaint, consumeHelpRefresh && hoverState.takeHelpRefresh())
    }

    func traceConsumedTabPointer(diagnostics: CjguiWindowDiagnostics, event: InternalRendererPumpResult): Unit {
        diagnostics.traceTabsPointerEvent(event, scenes.input, pressState, acceptedSemanticBindings)
    }

    func rejectRefusedInput(caretInput: CjguiWindowCaretInput): (CjguiComposableUiDispatchResult, Bool) {
        let _ = caretInput.collectRecovery()
        // A native refusal owes cleanup of the previously admitted press
        // before the product can be notified or start another interaction.
        let needsPaint = pressState.discardRefusedPress()
        return (controller.rejectUiEvent(11, 0), needsPaint)
    }

    /// A clipped focused control needs a document reveal after its own
    /// admission. A paired activation must keep its original viewport until
    /// the prefix settles.
    func revealPumpedNodeFocus(kind: UInt32, nodeId: Int64, target: CjguiComposableUiLayoutNode,
        gestureBindingReady: Bool, activationPrefix: CjguiMacActivationPrefixGate,
        focusRequests: CjguiWindowFocusRequests): Bool {
        let candidate = gestureBindingReady && kind == 31u32 && target.nodeId == nodeId
        if (candidate && activationPrefix.pending()) { focusRequests.deferPairedReveal(target.nodeId) }
        return candidate && !activationPrefix.pending() && focusNavigation.revealAcceptedNodeIfNeeded(target.nodeId)
    }

    func applyInteractionIntent(eventKind: UInt32, nodeIdValue: UInt64, resourceId: Int64, nodeKind: UInt32,
        projectionVersion: UInt64, pressSequence!: UInt64 = 0, pointX!: Float64 = 0.0,
        pointY!: Float64 = 0.0): Bool {
        let nodeId = Int64(nodeIdValue)
        if (getVariable("CJGUI_PRESS_LEASE_TRACE").isSome() &&
            eventKind >= 45u32 && eventKind <= 47u32) {
            println("CJGUI_PRESS_INPUT kind=${eventKind} node=${nodeId} sequence=${pressSequence} " +
                "event_scene=${projectionVersion} accepted_scene=${scenes.input.version} " +
                "point=${pointX}:${pointY} lease=${pressState.hasLease()}")
        }
        // Terminating an old admitted press is independent from authorizing
        // its action. It can clear only its own visual press, never a newer
        // sequence, even when its original scene is no longer current.
        if ((eventKind == 46u32 || eventKind == 47u32) && pressSequence != 0u64) {
            return pressState.finishLease(eventKind: eventKind, sequence: pressSequence,
                target: (nodeId, resourceId, Int64(nodeKind)), point: (pointX, pointY),
                scene: scenes.input, layerFocus: layerFocus, bindings: acceptedSemanticBindings)
        }
        let resolved = cjguiResolveInteractionTarget(scenes.input, nodeIdValue, resourceId, nodeKind,
            projectionVersion)
        if (resolved.nodeId != nodeId) {
            return false
        }
        if (eventKind == 43u32) {
            if (hoverState.enter(resolved)) {
                let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(resolved,
                    CJGUI_COMPOSABLE_UI_EVENT_HOVER_ENTER, "", 0, 0, displayEffects.acceptedSceneVersion))
                if (dispatch.didApply) { hoverState.noteAppliedHelp() }
            }
        } else if (eventKind == 44u32) {
            let (notifyHelp, leaving) = hoverState.leave(resolved)
            if (notifyHelp) {
                let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(leaving,
                    CJGUI_COMPOSABLE_UI_EVENT_HOVER_LEAVE, "", 0, 0, displayEffects.acceptedSceneVersion))
                if (dispatch.didApply) { hoverState.noteAppliedHelp() }
            }
        } else if (eventKind == 45u32) {
            if (!pressState.beginPress(resolved, sequence: pressSequence, pointX: pointX, pointY: pointY,
                scene: scenes.input, layerFocus: layerFocus, bindings: acceptedSemanticBindings)) { return false }
            focusPublication.recordProjectedFocus(resolved)
            // The handoff is attempted only after the ordinary lease was
            // admitted, so a refused press can never stop a product animation.
            let _ = pressMotion.beginHandoff(pressSequence, resolved, pointX, pointY, scenes.input,
                MonoTime.now(), pressState)
        } else if (eventKind == 46u32 || eventKind == 47u32) {
            pressState.releaseUnsequencedPress(resolved, cancelled: eventKind == 47u32)
        } else {
            return false
        }
        return true
    }

    /// ONE tab view intent, shared by pointer activation and the keyboard: a
    /// title whose container bound shared tab view state is owned by the
    /// framework, so switching a page never invents a business write and never
    /// depends on which author built the container. Returns true when the active
    /// page moved and the caller must present a new projection.
    func applyTabsActivationStep(node: CjguiComposableUiLayoutNode): Bool {
        if (!node.isTabTitle() || !node.isEnabled) {
            return false
        }
        if (let Some(state) <- node.tabsState) {
            // The page being LEFT keeps the person's place: the accepted scene is
            // still presenting it, so this is the moment the bookmark is exact.
            if (projectedFocus.nodeId >= 0) {
                let focused = scenes.input.nodeForId(projectedFocus.nodeId)
                if (focused.nodeId == projectedFocus.nodeId) {
                    focusPublication.refreshPageFocusBookmark(focused)
                }
            }
            if (state.select(node.tabsPageKey)) {
                // The focus/selection restore is driven by the commit that really
                // presents the new page (see restorePageFocusAfterAcceptedScene).
                return true
            }
            // The page is already active: the intent is consumed (the title is
            // framework-owned) even though nothing has to be re-presented.
            return true
        }
        return false
    }

    /// Moves the TITLE focus inside ONE accepted tab group. Left/Right only move
    /// the title focus; selecting a page stays the ordinary ACTIVATE interaction,
    /// so an arrow can never switch a page by itself. Disabled titles are skipped
    /// and both ends clamp, which keeps the rule deterministic for a person and
    /// for a program (a press at the end is simply consumed).
    func applyTabsTitleNavigation(node: CjguiComposableUiLayoutNode, direction: String): Bool {
        let next = cjguiTabsTitleNavigationTarget(scenes.input, node, direction)
        if (next < 0) {
            return false
        }
        return focusNavigation.focusProjectedNode(next)
    }

    /// The keyboard size rule for a state-bound divider: the same ±8 nudge the
    /// handwritten split uses, bounded by the framework's ONE rule against the
    /// track the ACCEPTED scene really solved. Returns true when the size moved.
    func applySplitStateKeyboardStep(node: CjguiComposableUiLayoutNode, text: String): Bool {
        return cjguiApplySplitStateKeyboardStep(node, text)
    }

    func isSplitSizeNavigation(text: String): Bool {
        return cjguiIsSplitSizeNavigation(text)
    }
}
