package cjgui

import std.env.*

// Gate the whole foreign block, as with the macOS ABI below. Even an unused
// unguarded declaration emits a foreign stub in the static unittest archive.
// Windows signatures and its existing wrappers retain the same contract.
@When[os == "Windows"]
foreign {
    func cjgui_internal_renderer_finish_source_install(session: UInt64,
        requestId: UInt64, outcome: UInt32, receiptNonce: UInt64): Int32
    func cjgui_internal_renderer_source_install_receipt(session: UInt64,
        requestId: UInt64, outNonce: CPointer<UInt64>): Int32
    func cjgui_internal_renderer_install_recovery(session: UInt64,
        outReason: CPointer<UInt32>, outOutcome: CPointer<UInt32>,
        outInputId: CPointer<UInt64>, outBytes: CPointer<UInt8>,
        capacity: UInt32, outLength: CPointer<UInt32>,
        outKind: CPointer<UInt32>, outModifiers: CPointer<Int64>,
        outRepeat: CPointer<UInt32>, outCompositionId: CPointer<UInt64>,
        outPhase: CPointer<UInt32>, outCursor16: CPointer<UInt32>,
        outExtraBytes: CPointer<UInt8>, extraCapacity: UInt32,
        outExtraLength: CPointer<UInt32>): Int32
    func cjgui_internal_renderer_source_install_gate_state(session: UInt64,
        requestId: UInt64, outPending: CPointer<UInt8>,
        outProvisional: CPointer<UInt8>): Int32
}

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_consumed_activation_prefix(
        session: UInt64, outPrefix: CPointer<InternalRendererActivationPrefix>): Int32
    func cjgui_internal_renderer_set_composable_command_completion_policy(session: UInt64, index: UInt32,
        policy: UInt32): Int32
    func cjgui_internal_renderer_set_composable_command_identity(session: UInt64, index: UInt32,
        token: UInt64, target: UInt64, resource: Int64, kind: UInt32): Int32
    func cjgui_internal_renderer_owner_consumed_command_source(session: UInt64,
        outSource: CPointer<CjguiInternalRendererCommandSource>): Int32
    func cjgui_internal_renderer_admit_command_text_context(session: UInt64, serial: UInt64,
        declarationToken: UInt64, pressSequence: UInt64, targetNodeId: UInt64,
        targetResourceId: Int64, targetNodeKind: UInt32, bindingEpoch: UInt64,
        ownerVersion: Int64, ownerHandoffId: UInt64): Int32
    func cjgui_internal_renderer_finish_command_text_context_admission(session: UInt64,
        sequence: UInt64, node: UInt64, resource: Int64, kind: UInt32, admittedSerial: UInt64): Int32
    func cjgui_internal_renderer_commit_installed_selection_command_menu(session: UInt64,
        transfer: UInt64, generation: UInt64, binding: UInt64, version: Int64, revision: Int64): Int32
    func cjgui_internal_renderer_stage_installed_history_continuity(session: UInt64, index: UInt32,
        transfer: UInt64, previousToken: UInt64, stagedToken: UInt64): Int32
    func cjgui_internal_renderer_owner_consumed_input_provenance(session: UInt64,
        outSessionGeneration: CPointer<UInt64>, outSequence: CPointer<UInt64>,
        outPreviousSequence: CPointer<UInt64>, outEventKind: CPointer<UInt32>): Int32
    func cjgui_internal_renderer_caret_input_terminal(session: UInt64, generation: UInt64,
        sequence: UInt64, previous: UInt64, outRetired: CPointer<UInt8>): Int32
    func cjgui_internal_renderer_finish_caret_input(session: UInt64, generation: UInt64,
        sequence: UInt64, previous: UInt64, outcome: UInt32, nonce: UInt64,
        proxyGeneration: UInt64, selectionRevision: UInt64, ownerVersion: Int64,
        contextEpoch: UInt64, windowToken: UInt64): Int32
    func cjgui_internal_renderer_bind_caret_selection_transfer(session: UInt64, transferId: UInt64,
        generation: UInt64, sequence: UInt64, previousSequence: UInt64): Int32
    func cjgui_internal_renderer_bind_caret_projection_transfer(session: UInt64, transferId: UInt64,
        generation: UInt64, sequence: UInt64, previousSequence: UInt64): Int32
}

@When[os == "macOS"]
func internalRendererSetComposableCommandCompletionPolicy(session: UInt64, index: UInt32, policy: UInt32): Int32 {
    unsafe { cjgui_internal_renderer_set_composable_command_completion_policy(session, index, policy) }
}

@When[os != "macOS"]
func internalRendererSetComposableCommandCompletionPolicy(session: UInt64, index: UInt32, policy: UInt32): Int32 {
    // This platform's existing strict input path remains unchanged.
    CJGUI_INTERNAL_RENDERER_OK
}

@When[os == "macOS"]
func internalRendererSetComposableCommandIdentity(session: UInt64, index: UInt32, token: UInt64,
    target: UInt64, resource: Int64, kind: UInt32): Int32 {
    unsafe { cjgui_internal_renderer_set_composable_command_identity(session, index, token, target, resource, kind) }
}

@When[os != "macOS"]
func internalRendererSetComposableCommandIdentity(session: UInt64, index: UInt32, token: UInt64,
    target: UInt64, resource: Int64, kind: UInt32): Int32 {
    CJGUI_INTERNAL_RENDERER_OK
}

// Classification of the exact command returned by this pump, even if its
// captured origin can no longer authorize dispatch.
@When[os == "macOS"]
func internalRendererConsumedCommandClassification(session: UInt64): (UInt32, UInt32) {
    var source = CjguiInternalRendererCommandSource()
    let status = unsafe { cjgui_internal_renderer_owner_consumed_command_source(session, inout source) }
    if (getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome() && source.completionPolicy == 1u32) {
        println("CJGUI_COMMAND_ORIGIN_MANAGED_READ phase=policy status=${status} valid=${source.isValid} serial=${source.originSerial} token=${source.declarationToken} target=${source.targetNodeId}:${source.targetResourceId}:${source.targetNodeKind} binding=${source.bindingEpoch} scene=${source.capturedScene} owner=${source.ownerVersion}")
    }
    return if (status == CJGUI_INTERNAL_RENDERER_OK) {
        (source.completionPolicy, source.retirementReason)
    } else {
        (0u32, 0u32)
    }
}

@When[os != "macOS"]
func internalRendererConsumedCommandClassification(session: UInt64): (UInt32, UInt32) { (0u32, 0u32) }

@When[os == "macOS"]
func internalRendererOwnerConsumedCommandSource(session: UInt64): ?CjguiInternalRendererCommandSource {
    var source = CjguiInternalRendererCommandSource()
    let status = unsafe { cjgui_internal_renderer_owner_consumed_command_source(session, inout source) }
    if (getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome() && source.completionPolicy == 1u32) {
        println("CJGUI_COMMAND_ORIGIN_MANAGED_READ phase=dispatch status=${status} valid=${source.isValid} serial=${source.originSerial} token=${source.declarationToken} target=${source.targetNodeId}:${source.targetResourceId}:${source.targetNodeKind} binding=${source.bindingEpoch} scene=${source.capturedScene} owner=${source.ownerVersion}")
    }
    if (status == CJGUI_INTERNAL_RENDERER_OK && source.isValid == 1u32) { return Some(source) }
    return None
}

@When[os != "macOS"]
func internalRendererOwnerConsumedCommandSource(session: UInt64): ?CjguiInternalRendererCommandSource {
    None
}

@When[os == "macOS"]
func internalRendererAdmitCommandTextContext(session: UInt64, serial: UInt64,
    declarationToken: UInt64, pressSequence: UInt64, targetNodeId: UInt64,
    targetResourceId: Int64, targetNodeKind: UInt32, bindingEpoch: UInt64,
    ownerVersion: Int64, ownerHandoffId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_admit_command_text_context(session, serial,
        declarationToken, pressSequence, targetNodeId, targetResourceId, targetNodeKind,
        bindingEpoch, ownerVersion, ownerHandoffId) }
}

@When[os != "macOS"]
func internalRendererAdmitCommandTextContext(session: UInt64, serial: UInt64,
    declarationToken: UInt64, pressSequence: UInt64, targetNodeId: UInt64,
    targetResourceId: Int64, targetNodeKind: UInt32, bindingEpoch: UInt64,
    ownerVersion: Int64, ownerHandoffId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererFinishCommandTextContextAdmission(session: UInt64, sequence: UInt64,
    node: UInt64, resource: Int64, kind: UInt32, admittedSerial: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_finish_command_text_context_admission(session,
        sequence, node, resource, kind, admittedSerial) }
}

@When[os != "macOS"]
func internalRendererFinishCommandTextContextAdmission(session: UInt64, sequence: UInt64,
    node: UInt64, resource: Int64, kind: UInt32, admittedSerial: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererStageInstalledHistoryContinuity(session: UInt64, index: UInt32,
    transfer: UInt64, previousToken: UInt64, stagedToken: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_stage_installed_history_continuity(session, index,
        transfer, previousToken, stagedToken) }
}

@When[os == "macOS"]
func internalRendererCommitInstalledSelectionCommands(value: CjguiInstalledSelectionCompletion): Int32 {
    unsafe { cjgui_internal_renderer_commit_installed_selection_command_menu(value.windowSession,
        value.transferId, value.rendererSessionGeneration, value.targetBindingEpoch,
        value.sourceSelection.version, value.sourceSelection.revision) }
}

@When[os != "macOS"]
func internalRendererCommitInstalledSelectionCommands(value: CjguiInstalledSelectionCompletion): Int32 {
    internalRendererCommitComposableCommandMenu(value.windowSession)
}

@When[os == "macOS"]
func internalRendererBindCaretSelectionTransfer(session: UInt64, transferId: UInt64,
    input: InternalRendererInputProvenance): Int32 {
    unsafe { cjgui_internal_renderer_bind_caret_selection_transfer(session, transferId,
        input.sessionGeneration, input.sequence, input.previousSequence) }
}

@When[os != "macOS"]
func internalRendererBindCaretSelectionTransfer(session: UInt64, transferId: UInt64,
    input: InternalRendererInputProvenance): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererBindCaretProjectionTransfer(session: UInt64, transferId: UInt64,
    input: InternalRendererInputProvenance): Int32 {
    unsafe { cjgui_internal_renderer_bind_caret_projection_transfer(session, transferId,
        input.sessionGeneration, input.sequence, input.previousSequence) }
}

@When[os != "macOS"]
func internalRendererBindCaretProjectionTransfer(session: UInt64, transferId: UInt64,
    input: InternalRendererInputProvenance): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererFinishCaretInput(session: UInt64, input: InternalRendererInputProvenance,
    outcome: UInt32, receipt: ?CjguiInternalInstalledRangeReceipt): Int32 {
    let r = match (receipt) {
        case Some(value) => value
        case None => CjguiInternalInstalledRangeReceipt()
    }
    return unsafe { cjgui_internal_renderer_finish_caret_input(session, input.sessionGeneration,
        input.sequence, input.previousSequence, outcome, r.nonce, r.proxyGeneration,
        r.selectionRevision, r.acceptedVersion, r.contextEpoch, r.windowInstanceToken) }
}

@When[os != "macOS"]
func internalRendererFinishCaretInput(session: UInt64, input: InternalRendererInputProvenance,
    outcome: UInt32, receipt: ?CjguiInternalInstalledRangeReceipt): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererCaretInputWasRetired(session: UInt64, input: InternalRendererInputProvenance): Bool {
    var retired = 0u8
    let status = unsafe { cjgui_internal_renderer_caret_input_terminal(session, input.sessionGeneration,
        input.sequence, input.previousSequence, inout retired) }
    return status == CJGUI_INTERNAL_RENDERER_OK && retired == 1u8
}

@When[os != "macOS"]
func internalRendererCaretInputWasRetired(session: UInt64, input: InternalRendererInputProvenance): Bool { false }

// Immutable, bounded copy of one refused physical input. This private bridge
// carries its actual installation source, never a replacement Node/Event POD.
class InternalRendererCaretRecovery {
    let session: UInt64
    let metadata: Array<UInt64>
    let content: String
    let reason: String
    init(session: UInt64, metadata: Array<UInt64>, content: String, reason: String) {
        this.session = session
        this.metadata = metadata
        this.content = content
        this.reason = reason
    }
}

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_peek_caret_recovery(session: UInt64, metadata: CPointer<UInt64>, count: UInt32): Int32

    func cjgui_internal_renderer_copy_caret_recovery(session: UInt64, generation: UInt64, recoveryId: UInt64,
        payload: CPointer<UInt8>, payloadLength: UInt32, reason: CPointer<UInt8>, reasonLength: UInt32): Int32

    func cjgui_internal_renderer_finish_caret_recovery(session: UInt64, generation: UInt64, recoveryId: UInt64,
        disposition: UInt32): Int32

    func cjgui_internal_renderer_cancel_caret_prefix(session: UInt64, windowToken: UInt64, bindingEpoch: UInt64): Int32
}

@When[os == "macOS"]
func internalRendererPeekCaretRecovery(session: UInt64): (Int32, ?InternalRendererCaretRecovery) {
    let metadata = Array<UInt64>(21, repeat: 0u64)
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let out = acquireArrayRawData(metadata)
        status = cjgui_internal_renderer_peek_caret_recovery(session, out.pointer, 21u32)
        releaseArrayRawData(out)
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK || metadata[0] == 0u64) {
        return (status, None)
    }
    if (metadata[0] >= 281474976710656u64 || metadata[1] == 0u64 || metadata[12] > 262144u64 || metadata[18] > 256u64 ||
        metadata[4] > UInt64(Int64.Max) || metadata[5] > UInt64(Int64.Max) || metadata[6] > metadata[7] || metadata[7] >
        UInt64(Int64.Max)) {
        return (CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, None)
    }
    let payload = Array<UInt8>(Int64(metadata[12]), repeat: 0u8)
    let reason = Array<UInt8>(Int64(metadata[18]), repeat: 0u8)
    unsafe {
        let p = acquireArrayRawData(payload);
        let r = acquireArrayRawData(reason)
        status = cjgui_internal_renderer_copy_caret_recovery(session, metadata[1], metadata[0], p.pointer,
            UInt32(payload.size), r.pointer, UInt32(reason.size))
        releaseArrayRawData(r);
        releaseArrayRawData(p)
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        return (status, None)
    }
    return (status, Some(
            InternalRendererCaretRecovery(session, metadata, String.fromUtf8(payload), String.fromUtf8(reason))))
}

@When[os != "macOS"]
func internalRendererPeekCaretRecovery(session: UInt64): (Int32, ?InternalRendererCaretRecovery) {
    return (CJGUI_INTERNAL_RENDERER_OK, None)
}

@When[os == "macOS"]
func internalRendererFinishCaretRecovery(recovery: InternalRendererCaretRecovery, disposition: UInt32): Int32 {
    return unsafe { cjgui_internal_renderer_finish_caret_recovery(recovery.session, recovery.metadata[1],
        recovery.metadata[0], disposition) }
}

@When[os != "macOS"]
func internalRendererFinishCaretRecovery(recovery: InternalRendererCaretRecovery, disposition: UInt32): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererCancelCaretPrefix(session: UInt64, windowToken: UInt64, bindingEpoch: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_cancel_caret_prefix(session, windowToken, bindingEpoch) }
}

@When[os != "macOS"]
func internalRendererCancelCaretPrefix(session: UInt64, windowToken: UInt64, bindingEpoch: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_OK
}

@When[os == "macOS"]
foreign func cjgui_internal_renderer_deferred_text_draft(session: UInt64, binding: UInt64, operation: UInt32,
    draftId: UInt64, successorTransfer: UInt64, metadata: CPointer<UInt64>, text: CPointer<UInt8>, capacity: UInt32): Int32

@When[os == "macOS"]
foreign func cjgui_internal_renderer_associate_opening_text_draft(session: UInt64, draftId: UInt64,
    handoffId: UInt64, anchor: Int64, focus: Int64): Int32

@When[os == "macOS"]
func internalRendererAssociateOpeningTextDraft(session: UInt64, draftId: UInt64, handoffId: UInt64,
    anchor: Int64, focus: Int64): Int32 {
    return unsafe { cjgui_internal_renderer_associate_opening_text_draft(session, draftId, handoffId, anchor, focus) }
}

@When[os != "macOS"]
func internalRendererAssociateOpeningTextDraft(session: UInt64, draftId: UInt64, handoffId: UInt64,
    anchor: Int64, focus: Int64): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererDeferredTextDraft(session: UInt64, binding: UInt64, operation: UInt32,
    draftId: UInt64, text: Array<UInt8>, successorTransfer!: UInt64 = 0u64): (Int32, ?CjguiDeferredTextInputDraft) {
    let metadata = Array<UInt64>(3, repeat: 0u64)
    let status = unsafe {
        let m = acquireArrayRawData(metadata)
        let b = acquireArrayRawData(text)
        let value = cjgui_internal_renderer_deferred_text_draft(session, binding, operation, draftId, successorTransfer,
            m.pointer, b.pointer, UInt32(text.size))
        releaseArrayRawData(b)
        releaseArrayRawData(m)
        value
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK || metadata[0] == 0u64 || metadata[2] > UInt64(text.size)) {
        return (status, None)
    }
    return (status, Some(CjguiDeferredTextInputDraft(metadata[0], String.fromUtf8(text.slice(0, Int64(metadata[2]))),
        (metadata[1] & 1u64) != 0u64, (metadata[1] & 2u64) != 0u64, (metadata[1] & 4u64) != 0u64)))
}

@When[os != "macOS"]
func internalRendererDeferredTextDraft(session: UInt64, binding: UInt64, operation: UInt32,
    draftId: UInt64, text: Array<UInt8>, successorTransfer!: UInt64 = 0u64): (Int32, ?CjguiDeferredTextInputDraft) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, None)
}

@When[os == "macOS"]
func internalRendererConsumedActivationPrefix(session: UInt64): InternalRendererActivationPrefixResult {
    var value = InternalRendererActivationPrefix()
    let status = unsafe { cjgui_internal_renderer_consumed_activation_prefix(session, inout value) }
    return InternalRendererActivationPrefixResult(status,
        if (status == CJGUI_INTERNAL_RENDERER_OK) { value } else { InternalRendererActivationPrefix() })
}

@When[os != "macOS"]
func internalRendererConsumedActivationPrefix(session: UInt64): InternalRendererActivationPrefixResult {
    return InternalRendererActivationPrefixResult(CJGUI_INTERNAL_RENDERER_OK, InternalRendererActivationPrefix())
}

struct InternalRendererInputProvenance {
    let sessionGeneration: UInt64
    let sequence: UInt64
    let previousSequence: UInt64
    let eventKind: UInt32
    init(sessionGeneration: UInt64, sequence: UInt64, previousSequence: UInt64, eventKind: UInt32) {
        this.sessionGeneration = sessionGeneration
        this.sequence = sequence
        this.previousSequence = previousSequence
        this.eventKind = eventKind
    }
    func isValidFor(expectedKind: UInt32): Bool {
        return sessionGeneration != 0u64 && sequence != 0u64 &&
            previousSequence != UInt64.Max && previousSequence + 1 == sequence && eventKind == expectedKind
    }
}

@When[os == "macOS"]
func internalRendererConsumedInputProvenance(session: UInt64): InternalRendererInputProvenance {
    var generation: UInt64 = 0u64
    var sequence: UInt64 = 0u64
    var previous: UInt64 = 0u64
    var kind: UInt32 = 0u32
    let status = unsafe { cjgui_internal_renderer_owner_consumed_input_provenance(session,
        inout generation, inout sequence, inout previous, inout kind) }
    if (status == 0) {
        return InternalRendererInputProvenance(0u64, 0u64, 0u64, 0u32)
    }
    return InternalRendererInputProvenance(generation, sequence, previous, kind)
}

// Linux 与 Windows 并列：无 macOS 的已消费输入来源票据。全零 provenance 让
// 依赖它的 owner 完成票据守卫具名拒绝，不会伪造一条已消费输入。
@When[os == "Linux"]
func internalRendererConsumedInputProvenance(session: UInt64): InternalRendererInputProvenance {
    return InternalRendererInputProvenance(0u64, 0u64, 0u64, 0u32)
}

@When[os != "macOS" && os != "Linux"]
func internalRendererConsumedInputProvenance(session: UInt64): InternalRendererInputProvenance {
    return InternalRendererInputProvenance(0u64, 0u64, 0u64, 0u32)
}

@When[os == "macOS"]
func internalRendererInstalledRangeSupported(): Bool { true }

// Linux 本阶段不实现 installed-range 家族（审计文档 §3.5 列出全部消费点表现）。
@When[os == "Linux"]
func internalRendererInstalledRangeSupported(): Bool { false }

@When[os != "macOS" && os != "Linux"]
func internalRendererInstalledRangeSupported(): Bool { false }

// 普通来源范围（installed-range 链）能力：macOS 与 Windows 各自实现生产者侧。
// 跨选择 transfer / source-handoff 仍由上面的 macOS-only 能力门控制。
@When[os == "macOS" || os == "Windows"]
func internalRendererSourceRangeSupported(): Bool { true }

// Linux 的普通来源范围生产者侧已由 platforms/linux/native/cjgui_linux_installed_range.c
// 实现（arm / receipt / active_receipt / activate / cancel / claim / copy / ack / release）。
// 它是示例正文（node 4，绑定窗口文本会话）唯一的编辑入口：没有这条链，键盘意图会落到
// 控制器被当泄漏。跨选择 transfer / source-handoff 仍只有 macOS 有完整实现。
@When[os == "Linux"]
func internalRendererSourceRangeSupported(): Bool { true }

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererSourceRangeSupported(): Bool { false }

// 跨选择 transfer 能力：当前仅 macOS 有完整原生实现。Windows 的普通选择提交
// 直接走 restore 路径（原生已实现），不进入 transfer 分支。
@When[os == "macOS"]
func internalRendererSelectionTransferSupported(): Bool { true }

// 跨选择 transfer 仍只有 macOS 有完整原生实现；Linux 与 Windows 并列走
// 普通选择提交（restore 路径）。Linux 的显式 false 见审计文档 §3.6。
@When[os == "Linux"]
func internalRendererSelectionTransferSupported(): Bool { false }

@When[os != "macOS" && os != "Linux"]
func internalRendererSelectionTransferSupported(): Bool { false }

// Linux 的文本代理把点击、拖选、方向键扩选和全选报成 kind 33。呈现类 TEXT 节点的这类事件
// 以前在共同层被整块丢弃；现在经原生读回守卫后转给产品（见 route）。macOS 的呈现选区走
// 指针事件，Windows 不报，保持原样。
@When[os == "Linux"]
func internalRendererReportsProxySelectionChanges(): Bool { true }

@When[os != "Linux"]
func internalRendererReportsProxySelectionChanges(): Bool { false }

@When[os == "Linux"]
func internalRendererVisualTextDragCrossFragment(session: UInt64): Bool {
    return unsafe { cjgui_internal_renderer_visual_text_drag_cross_fragment(session) } != 0
}

@When[os != "Linux"]
func internalRendererVisualTextDragCrossFragment(_: UInt64): Bool { false }

// Linux 的已安装选区回执读回（platforms/linux/native/cjgui_linux_selection_receipt.c）。
// 答案只来自活动代理此刻的事实：身份、正文、owned 绑定、场景版本、键盘焦点和选区
// 范围都与预期一致才 OK，并带回这次安装的原生序号。安装函数的返回值是请求的回显，
// 不能证明代理真的持有这份选区。登记时钉住安装到的场景并要求键盘焦点；之后每次读取都
// 不钉这两项（产品发布新场景会推进代理的场景版本，窗口失活会清键盘焦点）。其它平台没有
// 这个入口，调用点由能力门排除。
@When[os == "Linux"]
func internalRendererInstalledSelectionReadbackSupported(): Bool { true }

@When[os != "Linux"]
func internalRendererInstalledSelectionReadbackSupported(): Bool { false }

struct InternalRendererInstalledSelectionReadback {
    let status: Int32
    let installSequence: UInt64
    let proxyGeneration: UInt64
    let selectionStart16: Int64
    let selectionEnd16: Int64
    init(status: Int32, installSequence: UInt64, proxyGeneration: UInt64, selectionStart16: Int64,
        selectionEnd16: Int64) {
        this.status = status
        this.installSequence = installSequence
        this.proxyGeneration = proxyGeneration
        this.selectionStart16 = selectionStart16
        this.selectionEnd16 = selectionEnd16
    }
}

@When[os == "Linux"]
func internalRendererReadInstalledSelection(session: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
    bindingEpoch: UInt64, sceneVersion: Int64, value: String, start16: Int64, end16: Int64,
    requireFocus: Bool): InternalRendererInstalledSelectionReadback {
    if (nodeId < 0 || nodeKind < 0 || sceneVersion < 0 || start16 < 0 || end16 < start16 ||
        start16 > 4294967295 || end16 > 4294967295) {
        return InternalRendererInstalledSelectionReadback(CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, 0u64, 0u64, 0, 0)
    }
    let cValue = unsafe { LibC.mallocCString(value) }
    var installSequence: UInt64 = 0u64
    var proxyGeneration: UInt64 = 0u64
    var currentStart: UInt32 = 0
    var currentEnd: UInt32 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (valueResource = cValue.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_read_installed_selection(session, UInt64(nodeId), resourceId,
                UInt32(nodeKind), bindingEpoch, UInt64(sceneVersion), valueResource.value,
                UInt32(start16), UInt32(end16), if (requireFocus) { 1u8 } else { 0u8 }, inout installSequence,
                inout proxyGeneration, inout currentStart, inout currentEnd)
        }
    }
    return InternalRendererInstalledSelectionReadback(status, installSequence, proxyGeneration,
        Int64(currentStart), Int64(currentEnd))
}

@When[os != "Linux"]
func internalRendererReadInstalledSelection(session: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
    bindingEpoch: UInt64, sceneVersion: Int64, value: String, start16: Int64, end16: Int64,
    requireFocus: Bool): InternalRendererInstalledSelectionReadback {
    let _ = requireFocus
    let _ = session
    let _ = nodeId
    let _ = resourceId
    let _ = nodeKind
    let _ = bindingEpoch
    let _ = sceneVersion
    let _ = value
    let _ = start16
    let _ = end16
    return InternalRendererInstalledSelectionReadback(CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, 0u64, 0u64, 0, 0)
}

// Windows 安装结局结算：finish_source_install 区分成功/取消/取代/冲突/关闭，
// 替代 Bool 清门；仅 Windows 原生实现，其它平台恒 false 且不声明 foreign。
@When[os == "Windows"]
func internalRendererWindowsSourceSettlementSupported(): Bool { true }

@When[os != "Windows"]
func internalRendererWindowsSourceSettlementSupported(): Bool { false }

// 跨平台窗口代码不能直接引用仅 Windows 声明的 foreign 函数，否则 macOS 侧编译期
// 就报 `undeclared identifier`（实测：composable_ui_window.cj 的结算点）。按本仓既有
// 做法把 Windows 专属调用包成 @When 成对包装：Windows 走真实实现，其它平台是恒零桩，
// 而调用点仍由 `internalRendererWindowsSourceSettlementSupported()` 在运行期排除。
@When[os == "Windows"]
func internalRendererSourceInstallReceipt(session: UInt64, requestId: UInt64): (Int32, UInt64) {
    var nonce: UInt64 = 0u64
    let status = unsafe {
        cjgui_internal_renderer_source_install_receipt(session, requestId, inout nonce)
    }
    return (status, nonce)
}

@When[os != "Windows"]
func internalRendererSourceInstallReceipt(session: UInt64, requestId: UInt64): (Int32, UInt64) {
    let _ = session
    let _ = requestId
    return (0, 0u64)
}

@When[os == "Windows"]
func internalRendererFinishSourceInstall(session: UInt64, requestId: UInt64, outcome: UInt32,
    receiptNonce: UInt64): Int32 {
    return unsafe {
        cjgui_internal_renderer_finish_source_install(session, requestId, outcome, receiptNonce)
    }
}

@When[os != "Windows"]
func internalRendererFinishSourceInstall(session: UInt64, requestId: UInt64, outcome: UInt32,
    receiptNonce: UInt64): Int32 {
    let _ = session
    let _ = requestId
    let _ = outcome
    let _ = receiptNonce
    return 0
}

@When[os == "Windows"]
func internalRendererSourceInstallGateState(session: UInt64, requestId: UInt64): (Int32, Bool, Bool) {
    var pending: UInt8 = 0u8
    var provisional: UInt8 = 0u8
    let status = unsafe {
        cjgui_internal_renderer_source_install_gate_state(session, requestId,
            inout pending, inout provisional)
    }
    return (status, pending != 0u8, provisional != 0u8)
}

@When[os != "Windows"]
func internalRendererSourceInstallGateState(session: UInt64, requestId: UInt64): (Int32, Bool, Bool) {
    let _ = session
    let _ = requestId
    return (0, false, false)
}

// Private, macOS-only common decision cell used by owner selection transfers.
// The numeric status is kept internal so tests can drive exact transition
// boundaries without creating a public state API.
@When[os == "macOS"]
func internalRendererCreateSelectionTransfer(session: UInt64): (Int32, UInt64) {
    var transferId: UInt64 = 0u64
    let status = unsafe { cjgui_internal_renderer_selection_transfer_create(session, inout transferId) }
    return (status, transferId)
}

@When[os != "macOS"]
func internalRendererCreateSelectionTransfer(session: UInt64): (Int32, UInt64) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, 0u64)
}

@When[os == "macOS"]
func internalRendererPublishSelectionTransferPending(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_publish_pending(session, transferId) }
}

@When[os != "macOS"]
func internalRendererPublishSelectionTransferPending(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererBeginSelectionTransferFinalizing(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_begin_finalizing(session, transferId) }
}

@When[os != "macOS"]
func internalRendererBeginSelectionTransferFinalizing(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererRequestSelectionTransferCancel(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_request_cancel(session, transferId) }
}

@When[os != "macOS"]
func internalRendererRequestSelectionTransferCancel(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererCommitSelectionTransfer(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_commit(session, transferId) }
}

@When[os != "macOS"]
func internalRendererCommitSelectionTransfer(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererFinishSelectionTransferAbort(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_finish_abort(session, transferId) }
}

@When[os != "macOS"]
func internalRendererFinishSelectionTransferAbort(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererBlockSelectionTransferRecovery(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_recovery_blocked(session, transferId) }
}

@When[os != "macOS"]
func internalRendererBlockSelectionTransferRecovery(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererSelectionTransferState(session: UInt64, transferId: UInt64): (Int32, UInt32, UInt8, UInt32) {
    var state: UInt32 = 0u32
    var cancelled: UInt8 = 0u8
    var references: UInt32 = 0u32
    let status = unsafe { cjgui_internal_renderer_selection_transfer_state(session, transferId,
        inout state, inout cancelled, inout references) }
    return (status, state, cancelled, references)
}

@When[os != "macOS"]
func internalRendererSelectionTransferState(session: UInt64, transferId: UInt64): (Int32, UInt32, UInt8, UInt32) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, 0u32, 0u8, 0u32)
}

@When[os == "macOS"]
func internalRendererAdmitSelectionTransferInput(session: UInt64, transferId: UInt64): (Int32, UInt32) {
    var admission: UInt32 = 3u32
    let status = unsafe { cjgui_internal_renderer_selection_transfer_admit_input(session, transferId, inout admission) }
    return (status, admission)
}

@When[os != "macOS"]
func internalRendererAdmitSelectionTransferInput(session: UInt64, transferId: UInt64): (Int32, UInt32) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, 3u32)
}

@When[os == "macOS"]
func internalRendererRetainSelectionTransfer(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_retain(session, transferId) }
}

@When[os != "macOS"]
func internalRendererRetainSelectionTransfer(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererReleaseSelectionTransfer(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_release(session, transferId) }
}

@When[os != "macOS"]
func internalRendererReleaseSelectionTransfer(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererCaptureSelectionTransferCandidate(session: UInt64,
    candidate: CjguiInternalSelectionTransferCandidate, sourceBody: String, targetBody: String): Int32 {
    var frozen = candidate
    let sourceBytes = sourceBody.toArray()
    let targetBytes = targetBody.toArray()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let sourceData = acquireArrayRawData(sourceBytes)
        let targetData = acquireArrayRawData(targetBytes)
        frozen.sourceBodyUtf8 = sourceData.pointer
        frozen.sourceBodyUtf8Length = UInt32(sourceBytes.size)
        frozen.targetBodyUtf8 = targetData.pointer
        frozen.targetBodyUtf8Length = UInt32(targetBytes.size)
        status = cjgui_internal_renderer_selection_transfer_capture_a(session, inout frozen)
        releaseArrayRawData(targetData)
        releaseArrayRawData(sourceData)
    }
    return status
}

@When[os != "macOS"]
func internalRendererCaptureSelectionTransferCandidate(session: UInt64,
    candidate: CjguiInternalSelectionTransferCandidate, sourceBody: String, targetBody: String): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererCaptureSelectionTransferA(session: UInt64, transferId: UInt64,
    sourceNodeId: UInt64, sourceProjectionVersion: UInt64, sourceResourceId: Int64,
    sourceNodeKind: UInt32, sourceSceneVersion: UInt64, sourceSelectionStart16: UInt32,
    sourceSelectionEnd16: UInt32, sourceBody: String,
    nodeId: UInt64, projectionVersion: UInt64, resourceId: Int64, nodeKind: UInt32,
    sceneVersion: UInt64, anchor16: UInt32, focus16: UInt32, body: String): Int32 {
    var candidate = CjguiInternalSelectionTransferCandidate()
    candidate.transferId = transferId; candidate.targetNodeId = nodeId
    candidate.sourceNodeId = sourceNodeId
    candidate.sourceProjectionVersion = sourceProjectionVersion
    candidate.sourceResourceId = sourceResourceId
    candidate.sourceNodeKind = sourceNodeKind
    candidate.sourceSceneVersion = sourceSceneVersion
    candidate.sourceSelectionStart16 = sourceSelectionStart16
    candidate.sourceSelectionEnd16 = sourceSelectionEnd16
    candidate.targetProjectionVersion = projectionVersion; candidate.targetResourceId = resourceId
    candidate.targetNodeKind = nodeKind; candidate.targetSceneVersion = sceneVersion
    candidate.targetAnchor16 = anchor16; candidate.targetFocus16 = focus16
    let sourceBytes = sourceBody.toArray()
    let bytes = body.toArray()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let sourceData = acquireArrayRawData(sourceBytes)
        let data = acquireArrayRawData(bytes)
        candidate.sourceBodyUtf8 = sourceData.pointer
        candidate.sourceBodyUtf8Length = UInt32(sourceBytes.size)
        candidate.targetBodyUtf8 = data.pointer
        candidate.targetBodyUtf8Length = UInt32(bytes.size)
        status = cjgui_internal_renderer_selection_transfer_capture_a(session, inout candidate)
        releaseArrayRawData(data)
        releaseArrayRawData(sourceData)
    }
    return status
}

@When[os != "macOS"]
func internalRendererCaptureSelectionTransferA(session: UInt64, transferId: UInt64,
    sourceNodeId: UInt64, sourceProjectionVersion: UInt64, sourceResourceId: Int64,
    sourceNodeKind: UInt32, sourceSceneVersion: UInt64, sourceSelectionStart16: UInt32,
    sourceSelectionEnd16: UInt32, sourceBody: String,
    nodeId: UInt64, projectionVersion: UInt64, resourceId: Int64, nodeKind: UInt32,
    sceneVersion: UInt64, anchor16: UInt32, focus16: UInt32, body: String): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

class InternalRendererCaptureSelectionResult {
    let status: Int32
    let candidate: CjguiInternalSelectionTransferCandidate
    let sourceBody: String
    init(status: Int32, candidate: CjguiInternalSelectionTransferCandidate, sourceBody: String) {
        this.status = status; this.candidate = candidate; this.sourceBody = sourceBody
    }
}

@When[os == "macOS"]
func internalRendererCaptureCurrentSelectionTransfer(session: UInt64,
    candidate: CjguiInternalSelectionTransferCandidate, targetBody: String):
    InternalRendererCaptureSelectionResult {
    var frozen = candidate
    let source = Array<UInt8>(65536, repeat: 0u8)
    let target = targetBody.toArray()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let output = acquireArrayRawData(source)
        let input = acquireArrayRawData(target)
        frozen.targetBodyUtf8 = input.pointer; frozen.targetBodyUtf8Length = UInt32(target.size)
        status = cjgui_internal_renderer_selection_transfer_capture_current(session, inout frozen,
            output.pointer, 65536u32)
        releaseArrayRawData(input); releaseArrayRawData(output)
    }
    let body = if (status == CJGUI_INTERNAL_RENDERER_OK && frozen.sourceBodyUtf8Length <= 65536u32) {
        String.fromUtf8(source.slice(0, Int64(frozen.sourceBodyUtf8Length)))
    } else { "" }
    return InternalRendererCaptureSelectionResult(status, frozen, body)
}

@When[os != "macOS"]
func internalRendererCaptureCurrentSelectionTransfer(session: UInt64,
    candidate: CjguiInternalSelectionTransferCandidate, targetBody: String):
    InternalRendererCaptureSelectionResult {
    return InternalRendererCaptureSelectionResult(CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, candidate, "")
}

@When[os == "macOS"]
func internalRendererPrepareSelectionTransferB(session: UInt64, transferId: UInt64,
    deadlineNs: UInt64): (Int32, Bool) {
    var ready = 0u8
    let status = unsafe { cjgui_internal_renderer_selection_transfer_prepare_b(
        session, transferId, deadlineNs, inout ready) }
    return (status, ready != 0u8)
}

@When[os != "macOS"]
func internalRendererPrepareSelectionTransferB(session: UInt64, transferId: UInt64,
    deadlineNs: UInt64): (Int32, Bool) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, false)
}

@When[os == "macOS"]
func internalRendererInstallSelectionTransferB(session: UInt64, transferId: UInt64):
    InternalRendererSelectionTransferVerifyBResult {
    var receipt = CjguiInternalSelectionTransferReceipt()
    var nativeRetired = 0u8
    let status = unsafe { cjgui_internal_renderer_selection_transfer_install_b_retiring(
        session, transferId, inout receipt, inout nativeRetired) }
    return InternalRendererSelectionTransferVerifyBResult(status, receipt,
        nativeCapsuleRetired: nativeRetired == 1u8)
}

@When[os != "macOS"]
func internalRendererInstallSelectionTransferB(session: UInt64, transferId: UInt64):
    InternalRendererSelectionTransferVerifyBResult {
    return InternalRendererSelectionTransferVerifyBResult(
        CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, CjguiInternalSelectionTransferReceipt())
}

@When[os == "macOS"]
func internalRendererVerifySelectionTransferB(session: UInt64, transferId: UInt64):
    InternalRendererSelectionTransferVerifyBResult {
    var receipt = CjguiInternalSelectionTransferReceipt()
    let status = unsafe { cjgui_internal_renderer_selection_transfer_verify_b(session, transferId, inout receipt) }
    return InternalRendererSelectionTransferVerifyBResult(status, receipt)
}

@When[os != "macOS"]
func internalRendererVerifySelectionTransferB(session: UInt64, transferId: UInt64):
    InternalRendererSelectionTransferVerifyBResult {
    return InternalRendererSelectionTransferVerifyBResult(
        CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, CjguiInternalSelectionTransferReceipt())
}

@When[os == "macOS"]
func internalRendererRestoreSelectionTransferA(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_restore_a(session, transferId) }
}

@When[os != "macOS"]
func internalRendererRestoreSelectionTransferA(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererReplaySelectionTransferInput(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_replay_input(session, transferId) }
}

@When[os != "macOS"]
func internalRendererReplaySelectionTransferInput(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererDiscardSelectionTransferCapsule(session: UInt64, transferId: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_selection_transfer_discard_capsule(session, transferId) }
}

@When[os != "macOS"]
func internalRendererDiscardSelectionTransferCapsule(session: UInt64, transferId: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

    @When[os == "macOS" || os == "Windows" || os == "Linux"]

func internalRendererArmInstalledRange(session: UInt64, basis: CjguiInstalledRangeBasis,
    scene: UInt64, node: UInt64, resource: Int64): Int32 {
    var candidate = CjguiInternalInstalledRangeCandidate()
    candidate.nonce = basis.nonce; candidate.windowInstanceToken = basis.document
    candidate.bindingEpoch = basis.binding; candidate.contextEpoch = UInt64(basis.context)
    candidate.mirrorRevision = UInt64(basis.mirror); candidate.ownerVersion = basis.ownerVersion
    candidate.installedSceneVersion = scene; candidate.nodeId = node; candidate.resourceId = resource
    candidate.sourceStartByte = UInt64(basis.sourceStart); candidate.sourceEndByte = UInt64(basis.sourceEnd)
    let bytes = basis.text.toArray()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let data = acquireArrayRawData(bytes)
        candidate.sourceTextUtf8 = data.pointer; candidate.sourceTextUtf8Length = UInt32(bytes.size)
        status = cjgui_internal_renderer_installed_range_arm(session, inout candidate)
        releaseArrayRawData(data)
    }
    return status
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererArmInstalledRange(session: UInt64, basis: CjguiInstalledRangeBasis,
    scene: UInt64, node: UInt64, resource: Int64): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

    @When[os == "macOS" || os == "Windows" || os == "Linux"]

func internalRendererInstalledRangeReceipt(session: UInt64, nonce: UInt64): ?CjguiInternalInstalledRangeReceipt {
    var receipt = CjguiInternalInstalledRangeReceipt()
    let status = unsafe { cjgui_internal_renderer_installed_range_receipt(session, nonce, inout receipt) }
    return if (status == CJGUI_INTERNAL_RENDERER_OK) { Some(receipt) } else { None }
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererInstalledRangeReceipt(session: UInt64, nonce: UInt64): ?CjguiInternalInstalledRangeReceipt { None }

    @When[os == "macOS" || os == "Windows" || os == "Linux"]

func internalRendererActiveInstalledRangeReceipt(session: UInt64, nonce: UInt64):
    ?CjguiInternalInstalledRangeReceipt {
    var receipt = CjguiInternalInstalledRangeReceipt()
    let status = unsafe { cjgui_internal_renderer_installed_range_active_receipt(session, nonce, inout receipt) }
    return if (status == CJGUI_INTERNAL_RENDERER_OK) { Some(receipt) } else { None }
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererActiveInstalledRangeReceipt(session: UInt64, nonce: UInt64):
    ?CjguiInternalInstalledRangeReceipt { None }

@When[os == "macOS"]
func internalRendererUnchangedCaptureReceipt(session: UInt64, nonce: UInt64, scene: UInt64,
    gesture: UInt64, node: UInt64, resource: Int64, captureBinding: UInt64): ?CjguiInternalInstalledRangeReceipt {
    var receipt = CjguiInternalInstalledRangeReceipt()
    let status = unsafe { cjgui_internal_renderer_unchanged_capture_receipt(session, nonce, scene,
        gesture, node, resource, captureBinding, inout receipt) }
    return if (status == CJGUI_INTERNAL_RENDERER_OK) { Some(receipt) } else { None }
}

@When[os != "macOS"]
func internalRendererUnchangedCaptureReceipt(session: UInt64, nonce: UInt64, scene: UInt64,
    gesture: UInt64, node: UInt64, resource: Int64, captureBinding: UInt64): ?CjguiInternalInstalledRangeReceipt { None }

    @When[os == "macOS" || os == "Windows" || os == "Linux"]

func internalRendererActivateInstalledRange(session: UInt64, nonce: UInt64,
    proxy: UInt64, selectionRevision: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_installed_range_activate(session, nonce, proxy, selectionRevision) }
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererActivateInstalledRange(session: UInt64, nonce: UInt64,
    proxy: UInt64, selectionRevision: UInt64): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

    @When[os == "macOS" || os == "Windows" || os == "Linux"]

func internalRendererCancelInstalledRange(session: UInt64, nonce: UInt64): Unit {
    let _ = unsafe { cjgui_internal_renderer_installed_range_cancel(session, nonce) }
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererCancelInstalledRange(session: UInt64, nonce: UInt64): Unit {}

@When[os == "macOS"]
func internalRendererArmSourceHandoff(session: UInt64, basis: CjguiInstalledRangeBasis,
    scene: UInt64, node: UInt64, resource: Int64,
    expectedBinding: UInt64, expectedNode: UInt64, expectedResource: Int64,
    expectedKind: UInt32): Int32 {
    var candidate = CjguiInternalInstalledRangeCandidate()
    candidate.nonce = basis.nonce; candidate.windowInstanceToken = basis.document
    candidate.bindingEpoch = basis.binding; candidate.contextEpoch = UInt64(basis.context)
    candidate.mirrorRevision = UInt64(basis.mirror); candidate.ownerVersion = basis.ownerVersion
    candidate.installedSceneVersion = scene; candidate.nodeId = node; candidate.resourceId = resource
    candidate.sourceStartByte = UInt64(basis.sourceStart); candidate.sourceEndByte = UInt64(basis.sourceEnd)
    let bytes = basis.text.toArray()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let data = acquireArrayRawData(bytes)
        candidate.sourceTextUtf8 = data.pointer; candidate.sourceTextUtf8Length = UInt32(bytes.size)
        status = cjgui_internal_renderer_source_handoff_arm(session, inout candidate,
            expectedBinding, expectedNode, expectedResource, expectedKind)
        releaseArrayRawData(data)
    }
    return status
}

@When[os != "macOS"]
func internalRendererArmSourceHandoff(session: UInt64, basis: CjguiInstalledRangeBasis,
    scene: UInt64, node: UInt64, resource: Int64,
    expectedBinding: UInt64, expectedNode: UInt64, expectedResource: Int64,
    expectedKind: UInt32): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererConfirmSourceHandoffSelection(session: UInt64, nonce: UInt64,
    selectionStart16: UInt32, selectionEnd16: UInt32): Int32 {
    unsafe { cjgui_internal_renderer_source_handoff_confirm_selection(session, nonce,
        selectionStart16, selectionEnd16) }
}

@When[os != "macOS"]
func internalRendererConfirmSourceHandoffSelection(session: UInt64, nonce: UInt64,
    selectionStart16: UInt32, selectionEnd16: UInt32): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererActivateSourceHandoff(session: UInt64, nonce: UInt64,
    proxy: UInt64, selectionRevision: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_source_handoff_activate(session, nonce, proxy, selectionRevision) }
}

@When[os != "macOS"]
func internalRendererActivateSourceHandoff(session: UInt64, nonce: UInt64,
    proxy: UInt64, selectionRevision: UInt64): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererFinishSourceHandoff(session: UInt64, nonce: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_source_handoff_finish(session, nonce) }
}

@When[os != "macOS"]
func internalRendererFinishSourceHandoff(session: UInt64, nonce: UInt64): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererCancelSourceHandoff(session: UInt64, nonce: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_source_handoff_cancel(session, nonce) }
}

@When[os != "macOS"]
func internalRendererCancelSourceHandoff(session: UInt64, nonce: UInt64): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

    @When[os == "macOS" || os == "Windows" || os == "Linux"]

func internalRendererReleaseInstalledRange(session: UInt64, document: UInt64, binding: UInt64): Unit {
    let _ = unsafe { cjgui_internal_renderer_release_installed_range(session, document, binding) }
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererReleaseInstalledRange(session: UInt64, document: UInt64, binding: UInt64): Unit {}

    @When[os == "macOS" || os == "Windows" || os == "Linux"]

func internalRendererAckInstalledRange(session: UInt64, claim: InternalRendererInstalledRangeClaim,
    accepted: Bool, version: Int64): Int32 {
    var raw = claim.raw
    unsafe { cjgui_internal_renderer_ack_installed_range(session, inout raw,
        if (accepted) { 1u32 } else { 0u32 }, version) }
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererAckInstalledRange(session: UInt64, claim: InternalRendererInstalledRangeClaim,
    accepted: Bool, version: Int64): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

    @When[os == "macOS" || os == "Windows" || os == "Linux"]

func internalRendererClaimInstalledRange(session: UInt64, node: UInt64, resource: Int64,
    binding: UInt64, scene: UInt64): (Bool, ?InternalRendererInstalledRangeClaim) {
    var raw = CjguiInternalInstalledRangeIntent()
    let status = unsafe { cjgui_internal_renderer_claim_last_pumped_range(session, node, resource,
        binding, scene, inout raw) }
    if (status == CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND) { return (false, None) }
    // Non-OK owned claims have already been retired by the native claim gate.
    if (status != CJGUI_INTERNAL_RENDERER_OK) { return (true, None) }
    let payloadBytes = Int64(raw.preBodyUtf8Length) + Int64(raw.replacementUtf8Length) +
        Int64(raw.postBodyUtf8Length)
    if (payloadBytes > CJGUI_INSTALLED_RANGE_PAYLOAD_BUDGET / CJGUI_INSTALLED_RANGE_PAYLOAD_COPIES) {
        // The materialized source window may grow after an edit. Enforce the
        // already-reserved payload/copy budget instead of rejecting a one-byte
        // insertion into a full 64 KiB window. Settle any invalid reservation.
        let _ = unsafe { cjgui_internal_renderer_ack_installed_range(session, inout raw, 0u32, -1) }
        return (true, None)
    }
    let pre = Array<UInt8>(Int64(raw.preBodyUtf8Length), repeat: 0)
    let replacement = Array<UInt8>(Int64(raw.replacementUtf8Length), repeat: 0)
    let post = Array<UInt8>(Int64(raw.postBodyUtf8Length), repeat: 0)
    var copied: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let preData = acquireArrayRawData(pre)
        let replacementData = acquireArrayRawData(replacement)
        let postData = acquireArrayRawData(post)
        copied = cjgui_internal_renderer_copy_claimed_range_bytes(session, raw.seq,
            preData.pointer, raw.preBodyUtf8Length, replacementData.pointer, raw.replacementUtf8Length,
            postData.pointer, raw.postBodyUtf8Length)
        releaseArrayRawData(postData); releaseArrayRawData(replacementData); releaseArrayRawData(preData)
    }
    if (copied != CJGUI_INTERNAL_RENDERER_OK) {
        let _ = unsafe { cjgui_internal_renderer_ack_installed_range(session, inout raw, 0u32, -1) }
        return (true, None)
    }
    let basis = CjguiInstalledRangeBasis(raw.nonce, raw.windowInstanceToken, raw.bindingEpoch,
        Int64(raw.contextEpoch), Int64(raw.mirrorRevision), raw.ownerVersion,
        Int64(raw.sourceStartByte), Int64(raw.sourceEndByte), "")
    let input = CjguiInstalledRangeInput(basis, raw.proxyGeneration, raw.seq, raw.previousSeq,
        raw.observedAckSeq, raw.observedAckVersion, String.fromUtf8(pre),
        Int64(raw.rangeStart16), Int64(raw.rangeStart16) + Int64(raw.rangeLength16),
        wholeChoiceNonce: raw.wholeChoiceNonce, wholeChoicePrevious: raw.wholeChoicePreviousSeq)
    return (true, Some(InternalRendererInstalledRangeClaim(raw, input, String.fromUtf8(replacement), String.fromUtf8(post))))
}

@When[os == "macOS"]
func internalRendererAcceptedCaretValue(session: UInt64, scene: UInt64, node: Int64,
    byte: Int64, affinity: UInt32, identity: Array<UInt64>): (Int32, Array<UInt64>, Array<Float64>) {
    let meta = Array<UInt64>(16, repeat: 0u64); let rect = Array<Float64>(8, repeat: 0.0)
    if (identity.size != 12) { return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, meta, rect) }
    let (generation, _) = internalRendererCoordinateLifetime(session)
    let status = unsafe {
        let i = acquireArrayRawData(identity); let m = acquireArrayRawData(meta); let r = acquireArrayRawData(rect)
        let result = cjgui_internal_renderer_accepted_caret_value(session, generation, scene,
            node, byte, affinity, i.pointer, m.pointer, r.pointer)
        releaseArrayRawData(r); releaseArrayRawData(m); releaseArrayRawData(i)
        result
    }
    return (status, meta, rect)
}

@When[os != "macOS"]
func internalRendererAcceptedCaretValue(session: UInt64, scene: UInt64, node: Int64,
    byte: Int64, affinity: UInt32, identity: Array<UInt64>): (Int32, Array<UInt64>, Array<Float64>) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED,
        Array<UInt64>(16, repeat: 0u64), Array<Float64>(8, repeat: 0.0))
}

@When[os == "macOS"]
func internalRendererStageCandidateCaret(session: UInt64, preparationId: UInt64,
    sceneVersion: UInt64, present: UInt8, nodeId: Int64, localByte: Int64, affinity: UInt32,
    identity: Array<UInt64>, origin: Array<Int64>): Int32 {
    if (identity.size != 12 || origin.size != 16) { return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR }
    return unsafe {
        let data = acquireArrayRawData(identity); let source = acquireArrayRawData(origin)
        let result = cjgui_internal_renderer_stage_candidate_caret_identity(session, preparationId,
            sceneVersion, present, nodeId, localByte, affinity, data.pointer, source.pointer)
        releaseArrayRawData(source); releaseArrayRawData(data)
        result
    }
}

@When[os != "macOS"]
func internalRendererStageCandidateCaret(session: UInt64, preparationId: UInt64,
    sceneVersion: UInt64, present: UInt8, nodeId: Int64, localByte: Int64, affinity: UInt32,
    identity: Array<UInt64>, origin: Array<Int64>): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererCaptureCandidateSelection(session: UInt64, candidate: CjguiInternalSelectionTransferCandidate,
    source: CjguiInstalledSelectionCompletion, targetBody: String, targetContext: UInt64, targetMirror: UInt64,
    ownerRevision: Int64, gestureEpoch: UInt64): InternalRendererCaptureSelectionResult {
    var frozen = candidate
    var receipt = CjguiInternalSelectionTransferReceipt()
    receipt.transferId = source.transferId; receipt.sceneVersion = UInt64(source.targetSceneVersion)
    receipt.bindingEpoch = source.targetBindingEpoch; receipt.nodeId = UInt64(source.targetNodeId)
    receipt.projectionVersion = UInt64(source.targetProjectionVersion); receipt.resourceId = source.targetResourceId
    receipt.nodeKind = UInt32(source.targetNodeKind); receipt.selectionStart16 = UInt32(source.targetSelectionStart16)
    receipt.selectionEnd16 = UInt32(source.targetSelectionEnd16); receipt.selectionRevision = source.targetSelectionRevision
    receipt.proxyGeneration = source.targetProxyGeneration; receipt.firstResponder = 1u8
    let target = targetBody.toArray(); let output = Array<UInt8>(65536, repeat: 0u8)
    var status: Int32 = CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID
    unsafe {
        let inputData = acquireArrayRawData(target); let outputData = acquireArrayRawData(output)
        frozen.targetBodyUtf8 = inputData.pointer; frozen.targetBodyUtf8Length = UInt32(target.size)
        status = cjgui_internal_renderer_capture_candidate_selection(session, inout frozen, inout receipt,
            outputData.pointer, 65536u32, targetContext, targetMirror, ownerRevision, gestureEpoch)
        releaseArrayRawData(outputData); releaseArrayRawData(inputData)
    }
    let body = if (status == CJGUI_INTERNAL_RENDERER_OK && frozen.sourceBodyUtf8Length <= 65536u32) {
        String.fromUtf8(output.slice(0, Int64(frozen.sourceBodyUtf8Length)))
    } else { "" }
    return InternalRendererCaptureSelectionResult(status, frozen, body)
}

@When[os != "macOS"]
func internalRendererCaptureCandidateSelection(session: UInt64, candidate: CjguiInternalSelectionTransferCandidate,
    source: CjguiInstalledSelectionCompletion, targetBody: String, targetContext: UInt64, targetMirror: UInt64,
    ownerRevision: Int64, gestureEpoch: UInt64): InternalRendererCaptureSelectionResult {
    return InternalRendererCaptureSelectionResult(CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, candidate, "")
}

@When[os == "macOS"]
func internalRendererPrepareCandidateSelection(session: UInt64, transfer: UInt64, deadlineNs: UInt64): (Int32, Bool) {
    var ready = 0u8
    let status = unsafe { cjgui_internal_renderer_prepare_candidate_selection(session, transfer, deadlineNs, inout ready) }
    return (status, ready != 0u8)
}

@When[os != "macOS"]
func internalRendererPrepareCandidateSelection(session: UInt64, transfer: UInt64, deadlineNs: UInt64): (Int32, Bool) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, false)
}

@When[os == "macOS"]
func internalRendererCandidateSelectionReceipt(session: UInt64, scene: UInt64, transfer: UInt64): InternalRendererSelectionTransferVerifyBResult {
    var receipt = CjguiInternalSelectionTransferReceipt()
    let status = unsafe { cjgui_internal_renderer_candidate_selection_receipt(session, scene, transfer, inout receipt) }
    return InternalRendererSelectionTransferVerifyBResult(status, receipt)
}

@When[os != "macOS"]
func internalRendererCandidateSelectionReceipt(session: UInt64, scene: UInt64, transfer: UInt64): InternalRendererSelectionTransferVerifyBResult {
    return InternalRendererSelectionTransferVerifyBResult(CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, CjguiInternalSelectionTransferReceipt())
}

// Darwin-only private pointer provenance. These carry actual native FIFO
// facts captured at the owner's dispatch, never a local dispatch sequence.
@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_freeze_pointer_selection_dispatch(session: UInt64,
        origin: CPointer<CjguiInternalPointerSelectionOrigin>, version: Int64, revision: Int64,
        anchor: Int64, focus: Int64, identity: CPointer<UInt64>): Int32
    func cjgui_internal_renderer_bind_pointer_selection_dispatch(session: UInt64, identity: UInt64,
        transfer: UInt64): Int32
    func cjgui_internal_renderer_complete_pointer_selection_dispatch(session: UInt64, identity: UInt64,
        generation: UInt64, window: UInt64, context: UInt64,
        receipt: CPointer<CjguiInternalSelectionTransferReceipt>, version: Int64, revision: Int64,
        anchor: Int64, focus: Int64, coversEnd: UInt8): Int32
    func cjgui_internal_renderer_refuse_pointer_selection_dispatch(session: UInt64, identity: UInt64): Int32
    func cjgui_internal_renderer_refuse_pointer_selection_update_origin(session: UInt64,
        origin: CPointer<CjguiInternalPointerSelectionOrigin>): Int32
    func cjgui_internal_renderer_accept_pointer_presentation_commit(session: UInt64, window: UInt64,
        composition: UInt64, oldBinding: UInt64, nodeId: UInt64, resourceId: Int64, nodeKind: UInt32,
        seq: Int64, ticket: Int64, context: Int64, version: Int64, mirror: Int64, sourceRevision: Int64,
        anchorByte: Int64, focusByte: Int64): Int32
    func cjgui_internal_renderer_stage_pointer_presentation_projection(session: UInt64, window: UInt64,
        composition: UInt64, oldBinding: UInt64, nodeId: UInt64, resourceId: Int64, nodeKind: UInt32,
        seq: Int64, ticket: Int64, context: Int64, version: Int64, mirror: Int64, sourceRevision: Int64,
        anchorByte: Int64, focusByte: Int64, terminalScene: UInt64, preparation: UInt64, baseScene: UInt64,
        scene: UInt64): Int32
    func cjgui_internal_renderer_complete_pointer_presentation_commit(session: UInt64, window: UInt64,
        composition: UInt64, oldBinding: UInt64, nodeId: UInt64, resourceId: Int64, nodeKind: UInt32,
        seq: Int64, ticket: Int64, context: Int64, version: Int64, mirror: Int64, sourceRevision: Int64,
        anchorByte: Int64, focusByte: Int64, receipt: CPointer<CjguiInternalSelectionTransferReceipt>,
        installedOwnerRevision: Int64): Int32
    func cjgui_internal_renderer_refuse_pointer_presentation_commit(session: UInt64, window: UInt64,
        composition: UInt64, oldBinding: UInt64, nodeId: UInt64, resourceId: Int64, nodeKind: UInt32): Int32
}

@When[os == "macOS"]
func internalRendererAcceptPointerPresentationCommit(commit: CjguiPointerPresentationCommit): Int32 {
    let origin = commit.origin
    let decision = commit.decision
    let choice = commit.choice
    return unsafe { cjgui_internal_renderer_accept_pointer_presentation_commit(origin.session, origin.window,
        origin.composition, origin.binding, origin.node, origin.resource, origin.kind, decision.seq, decision.ticket,
        decision.contextEpoch, decision.versionAfter, decision.mirrorRevision, choice.revision, choice.anchorByte,
        choice.focusByte) }
}

@When[os != "macOS"]
func internalRendererAcceptPointerPresentationCommit(_: CjguiPointerPresentationCommit): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererStagePointerPresentationProjection(commit: CjguiPointerPresentationCommit,
    preparation: UInt64, baseScene: UInt64, scene: UInt64): Int32 {
    let origin = commit.origin
    let decision = commit.decision
    let choice = commit.choice
    return unsafe { cjgui_internal_renderer_stage_pointer_presentation_projection(origin.session, origin.window,
        origin.composition, origin.binding, origin.node, origin.resource, origin.kind, decision.seq, decision.ticket,
        decision.contextEpoch, decision.versionAfter, decision.mirrorRevision, choice.revision, choice.anchorByte,
        choice.focusByte, origin.scene, preparation, baseScene, scene) }
}

@When[os != "macOS"]
func internalRendererStagePointerPresentationProjection(_: CjguiPointerPresentationCommit,
    _: UInt64, _: UInt64, _: UInt64): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererCompletePointerPresentationCommit(commit: CjguiPointerPresentationCommit,
    value: CjguiInstalledSelectionCompletion): Int32 {
    let origin = commit.origin
    let decision = commit.decision
    let choice = commit.choice
    var receipt = internalRendererActualSelectionReceipt(value)
    return unsafe { cjgui_internal_renderer_complete_pointer_presentation_commit(origin.session, origin.window,
        origin.composition, origin.binding, origin.node, origin.resource, origin.kind, decision.seq, decision.ticket,
        decision.contextEpoch, decision.versionAfter, decision.mirrorRevision, choice.revision, choice.anchorByte,
        choice.focusByte, inout receipt, value.sourceSelection.revision) }
}

@When[os != "macOS"]
func internalRendererCompletePointerPresentationCommit(_: CjguiPointerPresentationCommit,
    _: CjguiInstalledSelectionCompletion): Int32 { CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererRefusePointerPresentationCommit(origin: CjguiPointerPresentationCommitOrigin): Int32 {
    return unsafe { cjgui_internal_renderer_refuse_pointer_presentation_commit(origin.session, origin.window,
        origin.composition, origin.binding, origin.node, origin.resource, origin.kind) }
}

@When[os != "macOS"]
func internalRendererRefusePointerPresentationCommit(_: CjguiPointerPresentationCommitOrigin): Int32 {
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

func internalRendererPointerSelectionOrigin(fifo: CjguiMacSliderPointerFifo,
    coordinate: UInt64, event: InternalRendererPumpResult): CjguiInternalPointerSelectionOrigin {
    var origin = CjguiInternalPointerSelectionOrigin()
    origin.generation = fifo.generation; origin.gesture = fifo.binding
    origin.first = fifo.first; origin.last = fifo.last; origin.previous = fifo.previous
    origin.coordinate = coordinate; origin.scene = event.projectionVersion
    origin.nodeId = event.nodeId; origin.resourceId = event.resourceId
    origin.nodeKind = event.nodeKind; origin.phase = fifo.phase
    return origin
}

@When[os == "macOS"]
func internalRendererFreezePointerSelectionDispatch(session: UInt64, fifo: CjguiMacSliderPointerFifo,
    coordinate: UInt64, event: InternalRendererPumpResult, selected: CjguiSourceSelectionSnapshot): UInt64 {
    var origin = internalRendererPointerSelectionOrigin(fifo, coordinate, event)
    var identity: UInt64 = 0
    let status = unsafe { cjgui_internal_renderer_freeze_pointer_selection_dispatch(session, inout origin,
        selected.version, selected.revision, selected.anchorByte, selected.focusByte, inout identity) }
    return if (status == CJGUI_INTERNAL_RENDERER_OK) { identity } else { 0u64 }
}

@When[os != "macOS"]
func internalRendererFreezePointerSelectionDispatch(session: UInt64, fifo: CjguiMacSliderPointerFifo,
    coordinate: UInt64, event: InternalRendererPumpResult, selected: CjguiSourceSelectionSnapshot): UInt64 { 0u64 }

@When[os == "macOS"]
func internalRendererBindPointerSelectionDispatch(session: UInt64, identity: UInt64, transfer: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_bind_pointer_selection_dispatch(session, identity, transfer) }
}

@When[os != "macOS"]
func internalRendererBindPointerSelectionDispatch(session: UInt64, identity: UInt64, transfer: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_OK
}

@When[os == "macOS"]
func internalRendererCompletePointerSelectionDispatch(identity: UInt64,
    value: CjguiInstalledSelectionCompletion, covered: UInt8): Int32 {
    var r = internalRendererActualSelectionReceipt(value)
    return unsafe { cjgui_internal_renderer_complete_pointer_selection_dispatch(value.windowSession, identity,
        value.rendererSessionGeneration, value.windowInstanceToken, UInt64(value.semantic.contextEpoch),
        inout r, value.sourceSelection.version, value.sourceSelection.revision,
        value.sourceSelection.anchorByte, value.sourceSelection.focusByte, covered) }
}

@When[os != "macOS"]
func internalRendererCompletePointerSelectionDispatch(identity: UInt64,
    value: CjguiInstalledSelectionCompletion, covered: UInt8): Int32 { CJGUI_INTERNAL_RENDERER_OK }

@When[os == "macOS"]
func internalRendererRefusePointerSelectionDispatch(session: UInt64, identity: UInt64): Int32 {
    unsafe { cjgui_internal_renderer_refuse_pointer_selection_dispatch(session, identity) }
}

@When[os == "macOS"]
func internalRendererRefusePointerSelectionUpdateOrigin(session: UInt64, fifo: CjguiMacSliderPointerFifo,
    coordinate: UInt64, event: InternalRendererPumpResult): Int32 {
    var origin = internalRendererPointerSelectionOrigin(fifo, coordinate, event)
    return unsafe { cjgui_internal_renderer_refuse_pointer_selection_update_origin(session, inout origin) }
}

@When[os != "macOS"]
func internalRendererRefusePointerSelectionUpdateOrigin(session: UInt64, fifo: CjguiMacSliderPointerFifo,
    coordinate: UInt64, event: InternalRendererPumpResult): Int32 { CJGUI_INTERNAL_RENDERER_OK }

@When[os != "macOS"]
func internalRendererRefusePointerSelectionDispatch(session: UInt64, identity: UInt64): Int32 {
    CJGUI_INTERNAL_RENDERER_OK
}
