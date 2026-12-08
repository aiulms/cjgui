package cjgui


/// Experimental narrow user-assistance bridge: write one UTF-8 string to the
/// general pasteboard (clear-then-set, no read). True on success.
func internalRendererCopyToPasteboard(text: String): Bool {
    let bytes = text.toArray()
    let buffer = Array<UInt8>(bytes.size + 1, repeat: 0u8)
    var index: Int64 = 0
    while (index < bytes.size) {
        buffer[index] = bytes[index]
        index += 1
    }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let raw = acquireArrayRawData(buffer)
        status = cjgui_internal_renderer_copy_to_pasteboard(raw.pointer)
        releaseArrayRawData(raw)
    }
    return status == CJGUI_INTERNAL_RENDERER_OK
}

func internalRendererStageWindowBackground(session: UInt64, projectionVersion: UInt64, mode: UInt32,
    colorScheme: UInt32): Int32 {
    return unsafe { cjgui_internal_renderer_stage_window_background(session, projectionVersion, mode, colorScheme) }
}

// Pure atomic private lifetime read; never waits on AppKit or owns a native object.
func internalRendererCoordinateLifetime(session: UInt64): (UInt64, UInt64) {
    var generation: UInt64 = 0u64
    let coordinate = unsafe { cjgui_internal_renderer_coordinate_lifetime(session, inout generation) }
    return (generation, coordinate)
}

func internalRendererConsumedPointerCoordinateLifetime(session: UInt64): (UInt64, UInt64) {
    var generation: UInt64 = 0u64
    var coordinate: UInt64 = 0u64
    let ok = unsafe { cjgui_internal_renderer_owner_consumed_pointer_coordinate_lifetime(
        session, inout generation, inout coordinate) }
    return if (ok == 1) { (generation, coordinate) } else { (0u64, 0u64) }
}

@When[os == "macOS"]
func internalRendererSupportsPointerBeginOrigin(): Bool { return true }

// 鸿蒙（os 复用 Linux）：桥提供"按下节点持续路由 + 逐事件几何 + 坐标生命周期 + 已消费 FIFO"。
// 用构建 cfg 显式打开；桌面 Linux 不定义该 cfg，保持既有具名拒绝。
@When[cjgui_ohos_slider_capture == "on"]
func internalRendererSupportsSliderPointerCapture(): Bool { return true }

@When[cjgui_ohos_slider_capture != "on"]
func internalRendererSupportsSliderPointerCapture(): Bool { return false }

// Linux 与 Windows 并列：都没有 macOS 的 pointer BEGIN origin 票据。
// 消费点 composable_ui_window.cj:16618 的 requiresBeginOrigin 因此恒假，
// Linux 走普通 pointer BEGIN 守卫链（审计文档 §3.4）。
@When[os == "Linux"]
func internalRendererSupportsPointerBeginOrigin(): Bool { return false }

@When[os != "macOS" && os != "Linux"]
func internalRendererSupportsPointerBeginOrigin(): Bool { return false }

@When[os == "macOS"]
func internalRendererPointerBeginFrameRetained(session: UInt64, publication: UInt64): Bool {
    return publication > 0u64 && unsafe { cjgui_internal_renderer_pointer_begin_frame_retained(session, publication) } == 1
}

@When[os == "Linux"]
func internalRendererPointerBeginFrameRetained(session: UInt64, publication: UInt64): Bool { return false }

@When[os != "macOS" && os != "Linux"]
func internalRendererPointerBeginFrameRetained(session: UInt64, publication: UInt64): Bool { return false }

@When[os == "macOS"]
func internalRendererPublishPointerBeginSource(session: UInt64, generation: UInt64,
    publication: UInt64, scene: Int64): Int32 {
    return unsafe { cjgui_internal_renderer_publish_pointer_begin_source(session, generation, publication, UInt64(scene)) }
}

@When[os == "Linux"]
func internalRendererPublishPointerBeginSource(session: UInt64, generation: UInt64,
    publication: UInt64, scene: Int64): Int32 { return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os != "macOS" && os != "Linux"]
func internalRendererPublishPointerBeginSource(session: UInt64, generation: UInt64,
    publication: UInt64, scene: Int64): Int32 { return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererConsumePointerBeginOrigin(session: UInt64, gesture: UInt64): ?CjguiInternalRendererPointerBeginOrigin {
    var origin = CjguiInternalRendererPointerBeginOrigin()
    let status = unsafe { cjgui_internal_renderer_consume_pointer_begin_origin(session, gesture, inout origin) }
    return if (status == CJGUI_INTERNAL_RENDERER_OK) { Some(origin) } else { None }
}

@When[os == "Linux"]
func internalRendererConsumePointerBeginOrigin(session: UInt64, gesture: UInt64): ?CjguiInternalRendererPointerBeginOrigin {
    return None
}

@When[os != "macOS" && os != "Linux"]
func internalRendererConsumePointerBeginOrigin(session: UInt64, gesture: UInt64): ?CjguiInternalRendererPointerBeginOrigin {
    return None
}

@When[os == "macOS" || os == "Windows"]
func internalRendererConsumedPointerFifo(session: UInt64): CjguiMacSliderPointerFifo {
    var generation: UInt64 = 0u64
    var binding: UInt64 = 0u64
    var first: UInt64 = 0u64
    var last: UInt64 = 0u64
    var previous: UInt64 = 0u64
    var phase: UInt32 = 0u32
    let ok = unsafe { cjgui_internal_renderer_owner_consumed_pointer_fifo(session,
        inout generation, inout binding, inout first, inout last, inout previous, inout phase) }
    return if (ok == 1) { CjguiMacSliderPointerFifo(generation, binding, first, last, previous, phase) }
        else { CjguiMacSliderPointerFifo(0u64, 0u64, 0u64, 0u64, 0u64, 0u32) }
}

// Linux 本阶段没有 owner 已消费指针流（native 无该票据）。显式落点是「具名拒绝」
// 而不是「非 macOS 兜底」：全零 FIFO 让 follows()/相位匹配恒假，四个消费点各自的
// 守卫具名拒绝（审计文档 §3.4）。接通需 native 实现
// cjgui_internal_renderer_owner_consumed_pointer_fifo 并返回 1。
@When[cjgui_ohos_slider_capture == "on"]
func internalRendererConsumedPointerFifo(session: UInt64): CjguiMacSliderPointerFifo {
    var generation: UInt64 = 0u64
    var binding: UInt64 = 0u64
    var first: UInt64 = 0u64
    var last: UInt64 = 0u64
    var previous: UInt64 = 0u64
    var phase: UInt32 = 0u32
    let ok = unsafe { cjgui_internal_renderer_owner_consumed_pointer_fifo(session,
        inout generation, inout binding, inout first, inout last, inout previous, inout phase) }
    return if (ok == 1) { CjguiMacSliderPointerFifo(generation, binding, first, last, previous, phase) }
        else { CjguiMacSliderPointerFifo(0u64, 0u64, 0u64, 0u64, 0u64, 0u32) }
}

@When[os == "Linux" && cjgui_ohos_slider_capture != "on"]
func internalRendererConsumedPointerFifo(session: UInt64): CjguiMacSliderPointerFifo {
    return CjguiMacSliderPointerFifo(0u64, 0u64, 0u64, 0u64, 0u64, 0u32)
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererConsumedPointerFifo(session: UInt64): CjguiMacSliderPointerFifo {
    return CjguiMacSliderPointerFifo(0u64, 0u64, 0u64, 0u64, 0u64, 0u32)
}

// 选区背景版本只有三个合法值：0 = 无能力，1 = 显式选区色（Windows/Linux），
// 2 = 平台选区色（macOS）。Linux 与 Windows 并列走 native 探针；其它平台显式 0，
// 让消费者按「版本不支持」具名拒绝整个候选场景。
@When[os == "macOS" || os == "Windows" || os == "Linux"]
func internalRendererSelectionBackgroundVersion(): UInt32 {
    return unsafe { cjgui_internal_renderer_selection_background_version() }
}

// 其余（当前主树不产出的）平台：没有任何选区背景后端。0 不是「静默少画」，
// 而是 composable_ui_window.cj:9321-9329 的具名整场拒绝。
@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererSelectionBackgroundVersion(): UInt32 { return 0u32 }

func internalRendererWindowBackgroundSnapshot(session: UInt64): InternalRendererWindowBackgroundResult {
    var snapshot = CjguiInternalRendererWindowBackgroundSnapshot()
    let status = unsafe { cjgui_internal_renderer_window_background_snapshot(session, inout snapshot) }
    return InternalRendererWindowBackgroundResult(status, snapshot)
}

func internalRendererPresentClear(session: UInt64, color: CjguiInternalRendererClearColor): InternalRendererFrameResult {
    var col = color
    var observation = CjguiInternalRendererFrameObservation()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_present_clear(session, inout col, inout observation)
    }
    return InternalRendererFrameResult(
        status,
        observation.frameIndex,
        observation.drawableWidthPixels,
        observation.drawableHeightPixels,
        observation.contentsScale,
        observation.readbackAttempted,
        observation.readbackCompleted,
        observation.readbackColorMatched
    )
}

@C
struct CjguiInternalRendererFrameObservationCanary {
    var observation: CjguiInternalRendererFrameObservation = CjguiInternalRendererFrameObservation()
    var canaryTail1: UInt64 = 0xA5A5A5A55A5A5A5A
    var canaryTail2: UInt64 = 0x5A5A5A5AA5A5A5A5
}

// Keep the canary's direct CFunc call in the declaration's compilation unit.
// A cjpm unittest body is linked from `cjgui$test`; its direct reference to a
// private foreign declaration can acquire a package-prefixed linker symbol.
// This still passes the nested observation field to the exact native writer.
func internalRendererPresentClearCanaryInvalidSession(): Bool {
    var wrapper = CjguiInternalRendererFrameObservationCanary()
    let status = unsafe { cjgui_internal_renderer_present_clear(
        987654321, CPointer<CjguiInternalRendererClearColor>(), inout wrapper.observation) }
    return status == CJGUI_INTERNAL_RENDERER_INVALID_SESSION && wrapper.observation.frameIndex == 0 &&
        wrapper.observation.ticketId == 0 && wrapper.canaryTail1 == 0xA5A5A5A55A5A5A5A &&
        wrapper.canaryTail2 == 0x5A5A5A5AA5A5A5A5
}

@C
struct CjguiInternalRendererEventCanary {
    var event: CjguiInternalRendererEvent = CjguiInternalRendererEvent()
    var canaryTail1: UInt64 = 0xA5A5A5A55A5A5A5A
    var canaryTail2: UInt64 = 0x5A5A5A5AA5A5A5A5
}

// pump_event 的 native 端先按自己的 sizeof(Event) 清零整块再写字段:仓颉镜像
// 偏小会被完整清零越界写坏哨兵,偏大则读不到 native 写入的字段尾部。无效会话
// 仍走这条清零路径,因此这个形状能同时锁尺寸与写入边界。
func internalRendererPumpEventCanaryInvalidSession(): Bool {
    var wrapper = CjguiInternalRendererEventCanary()
    let status = unsafe { cjgui_internal_renderer_pump_event(987654321, 0, inout wrapper.event) }
    return status == CJGUI_INTERNAL_RENDERER_INVALID_SESSION && wrapper.event.kind == 0 &&
        wrapper.event.compositionPhase == 0 && wrapper.event.bindingEpoch == 0 &&
        wrapper.event.gestureEpoch == 0 && wrapper.event.acceptedBindingEpoch == 0 &&
        wrapper.canaryTail1 == 0xA5A5A5A55A5A5A5A && wrapper.canaryTail2 == 0x5A5A5A5AA5A5A5A5
}

@When[os == "macOS"]
func internalRendererOwnerPumpHasUnconsumedInput(session: UInt64): Bool {
    return unsafe { cjgui_internal_renderer_owner_pump_has_unconsumed_input(session) == 1u32 }
}

@When[os != "macOS"]
func internalRendererOwnerPumpHasUnconsumedInput(session: UInt64): Bool { return false }

// Atomic refresh-gate claim: 0 open, 1 pending acquisition (demand recorded
// when demanded), 2 ready real event, 3 ready empty completion.
@When[os == "macOS"]
func internalRendererOwnerPumpClaimRefreshDemand(session: UInt64, demanded: Bool): UInt32 {
    return unsafe {
        cjgui_internal_renderer_owner_pump_claim_refresh_demand(
            session, if (demanded) { 1u32 } else { 0u32 })
    }
}

@When[os != "macOS"]
func internalRendererOwnerPumpClaimRefreshDemand(session: UInt64, demanded: Bool): UInt32 {
    return 0u32
}

// Linux reads and translates each X key when it is pumped, so a key read right
// after a keyboard event wrote the owner would be judged by the older accepted
// scene. Such an event ends its drain, and the native session keeps later keys
// untranslated until the window reports the declared scene accepted again.
// Kinds: 34 window command, 35 plain key, 51 range edit, 57 owned paste.
@When[os == "Linux"]
func cjguiKeyboardWorkEndsDrain(kind: UInt32): Bool {
    return kind == 34u32 || kind == 35u32 || kind == 51u32 || kind == 57u32
}

@When[os != "Linux"]
func cjguiKeyboardWorkEndsDrain(_: UInt32): Bool { false }

@When[os == "Linux"]
func internalRendererHoldKeyboard(session: UInt64, hold: Bool): Unit {
    let _ = unsafe { cjgui_internal_renderer_linux_hold_keyboard(session, if (hold) { 1u8 } else { 0u8 }) }
}

@When[os != "Linux"]
func internalRendererHoldKeyboard(_: UInt64, _: Bool): Unit { () }

@When[os == "macOS"]
func cjguiInputLinkTraceAvailable(): Bool { return true }

@When[os != "macOS"]
func cjguiInputLinkTraceAvailable(): Bool { return false }

@When[os == "macOS"]
func cjguiInputLinkTraceGeneration(session: UInt64): UInt64 {
    return unsafe { cjgui_internal_renderer_trace_session_generation(session) }
}

@When[os != "macOS"]
func cjguiInputLinkTraceGeneration(session: UInt64): UInt64 { return 0u64 }

@When[os == "macOS"]
func cjguiOwnerTraceTargetBegin(session: UInt64, generation: UInt64, raw: UInt64, receiptNs: UInt64): Unit {
    unsafe { cjgui_internal_renderer_owner_trace_target_begin(session, generation, raw, receiptNs) }
}

@When[os != "macOS"]
func cjguiOwnerTraceTargetBegin(session: UInt64, generation: UInt64, raw: UInt64, receiptNs: UInt64): Unit {}

@When[os == "macOS"]
func cjguiOwnerTraceTargetBind(session: UInt64, generation: UInt64, request: UInt64): Unit {
    unsafe { cjgui_internal_renderer_owner_trace_target_bind(session, generation, request) }
}

@When[os != "macOS"]
func cjguiOwnerTraceTargetBind(session: UInt64, generation: UInt64, request: UInt64): Unit {}

@When[os == "macOS"]
func cjguiOwnerTraceTargetAccepted(session: UInt64, generation: UInt64, request: UInt64,
    scene: UInt64, frame: UInt64): Unit {
    unsafe { cjgui_internal_renderer_owner_trace_target_accepted(session, generation, request, scene, frame) }
}

@When[os != "macOS"]
func cjguiOwnerTraceTargetAccepted(session: UInt64, generation: UInt64, request: UInt64,
    scene: UInt64, frame: UInt64): Unit {}

@When[os == "macOS"]
func cjguiOwnerTraceTargetSelectedRaw(session: UInt64, generation: UInt64): UInt64 {
    return unsafe { cjgui_internal_renderer_owner_trace_target_selected_raw(session, generation) }
}

@When[os != "macOS"]
func cjguiOwnerTraceTargetSelectedRaw(session: UInt64, generation: UInt64): UInt64 { return 0u64 }

@When[os == "macOS"]
func internalRendererFallbackTrace(session: UInt64, generation: UInt64, handoff: UInt64,
    preparation: UInt64, stage: UInt32, status: Int32, base: UInt64, target: UInt64,
    request: UInt64, binding: UInt64, transfer: UInt64, owner: Int64, context: Int64,
    nonce: UInt64, sequence: UInt64, sourceStart: UInt64, sourceEnd: UInt64, flags: UInt64): Unit {
    unsafe { cjgui_internal_renderer_fallback_trace(session, generation, handoff, preparation, stage,
        status, base, target, request, binding, transfer, owner, context, nonce, sequence,
        sourceStart, sourceEnd, flags) }
}

@When[os != "macOS"]
func internalRendererFallbackTrace(session: UInt64, generation: UInt64, handoff: UInt64,
    preparation: UInt64, stage: UInt32, status: Int32, base: UInt64, target: UInt64,
    request: UInt64, binding: UInt64, transfer: UInt64, owner: Int64, context: Int64,
    nonce: UInt64, sequence: UInt64, sourceStart: UInt64, sourceEnd: UInt64, flags: UInt64): Unit {}

@When[os == "macOS"]
func cjguiTracePump(): CFunc<(UInt64, UInt32, CPointer<CjguiInternalRendererEvent>,
    CPointer<UInt64>, CPointer<CjguiInternalInputTrace>) -> Int32> {
    return cjgui_internal_renderer_pump_event_with_input_trace
}

@When[os != "macOS"]
func cjguiTracePump(): CFunc<(UInt64, UInt32, CPointer<CjguiInternalRendererEvent>,
    CPointer<UInt64>, CPointer<CjguiInternalInputTrace>) -> Int32> {
    return { session, timeoutMs, event, idle, trace =>
        unsafe { cjgui_internal_renderer_pump_event_measured(session, timeoutMs, event, idle) }
    }
}

@When[os == "macOS"]
private func cjguiPumpedTextNotificationPair(event: CjguiInternalRendererEvent): UInt32 {
    return event.textNotificationPair
}

@When[os != "macOS"]
private func cjguiPumpedTextNotificationPair(_: CjguiInternalRendererEvent): UInt32 { return 0u32 }

func internalRendererPumpEvent(session: UInt64, timeoutMs: UInt32,
    budget!: ?CjguiOwnerTurnBudget = None, inputLinkTrace!: Bool = false): InternalRendererPumpResult {
    var event = CjguiInternalRendererEvent()
    var geometry = CjguiInternalRendererPointerEventGeometry()
    var activationPrefix = InternalRendererActivationPrefix()
    var inputTrace = CjguiInternalInputTrace()
    let inputTraceEnabled = inputLinkTrace
    var inputProvenance = InternalRendererInputProvenance(0u64, 0u64, 0u64, 0u32)
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        if (let Some(ownerBudget) <- budget) {
            var idleWaitNs: UInt64 = 0
            cjguiOwnerTraceBoundary(session, 0u64, 300u32, 0u32, timeoutMs, 0u64, UInt64.Max)
            status = if (inputTraceEnabled) {
                let tracePump = cjguiTracePump()
                tracePump(session, timeoutMs, inout event, inout idleWaitNs, inout inputTrace)
            } else {
                cjgui_internal_renderer_pump_event_measured(session, timeoutMs, inout event, inout idleWaitNs)
            }
            cjguiOwnerTraceBoundary(session, 0u64, 301u32, event.kind, timeoutMs, idleWaitNs, UInt64.Max)
            ownerBudget.creditPumpIdle(Int64(idleWaitNs))
            cjguiOwnerTraceBoundary(session, 0u64, 302u32, event.kind, timeoutMs, idleWaitNs, UInt64.Max)
        } else {
            status = if (inputTraceEnabled) {
                let tracePump = cjguiTracePump()
                tracePump(session, timeoutMs, inout event, CPointer<UInt64>(), inout inputTrace)
            } else { cjgui_internal_renderer_pump_event(session, timeoutMs, inout event) }
        }
        // NONE has no captured pointer. Its geometry query used to synchronously
        // revisit AppKit after the measured idle wait. For real events, native
        // returns the geometry copied with this consumed event's private ticket.
        if (status == CJGUI_INTERNAL_RENDERER_OK && event.kind != 0u32) {
            let prefix = internalRendererConsumedActivationPrefix(session)
            activationPrefix = prefix.prefix
            if (prefix.status != CJGUI_INTERNAL_RENDERER_OK) { status = prefix.status }
            let geometryStatus = cjgui_internal_renderer_pumped_pointer_geometry(session, inout geometry)
            if (geometryStatus != CJGUI_INTERNAL_RENDERER_OK) { geometry.present = 0 }
            inputProvenance = internalRendererConsumedInputProvenance(session)
            if (!inputProvenance.isValidFor(event.kind)) {
                inputProvenance = InternalRendererInputProvenance(0u64, 0u64, 0u64, 0u32)
            }
        }
    }
    // Fixed native-ring boundaries use the native clock and actual OS TID.
    // They intentionally do not look up a managed thread or install a watch.
    cjguiOwnerTraceBoundary(session, 0u64, 303u32, event.kind, timeoutMs, inputProvenance.sequence, UInt64.Max)
    let exact = geometry.present == 1u32 && geometry.kind == event.kind && geometry.nodeId == event.nodeId &&
        geometry.projectionVersion == event.projectionVersion && geometry.resourceId == event.resourceId &&
        geometry.nodeKind == event.nodeKind
    let range: (Bool, ?InternalRendererInstalledRangeClaim) = if (status == CJGUI_INTERNAL_RENDERER_OK && event.kind == 51u32) {
        internalRendererClaimInstalledRange(session, event.nodeId, event.resourceId,
            event.bindingEpoch, event.projectionVersion)
    } else { (false, None) }
    let result = InternalRendererPumpResult(status, event.kind, event.recordIndex, event.selectionStart, event.selectionEnd,
        event.nodeId, event.projectionVersion, event.resourceId, event.nodeKind, event.pointerX, event.pointerY,
        if (exact) { geometry.x } else { Float64(event.pointerX) },
        if (exact) { geometry.y } else { Float64(event.pointerY) },
        if (exact) { geometry.translateX } else { 0.0 },
        if (exact) { geometry.translateY } else { 0.0 }, exact,
        event.modifierFlags, event.compositionPhase, event.replacementStart16, event.replacementLength16,
        event.markedStart16, event.markedLength16, event.compositionId, event.bindingEpoch,
        event.dataTransferEventId, event.gestureAppInstance, event.gestureComponentInstance,
        event.gestureSurfaceGeneration, event.gesturePointerId, event.gestureEpoch,
        event.acceptedBindingEpoch, installedRangeOwned: range[0], installedRangeClaim: range[1],
        activationPrefix: activationPrefix,
        inputSessionGeneration: inputProvenance.sessionGeneration,
        inputSequence: inputProvenance.sequence,
        inputPreviousSequence: inputProvenance.previousSequence,
        textNotificationPair: if (status == CJGUI_INTERNAL_RENDERER_OK) {
            cjguiPumpedTextNotificationPair(event)
        } else { 0u32 },
        traceRawId: if (status == CJGUI_INTERNAL_RENDERER_OK) { inputTrace.rawId } else { 0u64 },
        traceReceivedNs: if (status == CJGUI_INTERNAL_RENDERER_OK) { inputTrace.receivedNs } else { 0u64 },
        traceDequeueSerial: if (status == CJGUI_INTERNAL_RENDERER_OK) { inputTrace.dequeueSerial } else { 0u64 },
        traceOrigin: if (status == CJGUI_INTERNAL_RENDERER_OK) { inputTrace.origin } else { 0u64 },
        traceDequeueNs: if (status == CJGUI_INTERNAL_RENDERER_OK) { inputTrace.dequeueNs } else { 0u64 },
        tracePumpPath: if (status == CJGUI_INTERNAL_RENDERER_OK) { inputTrace.pumpPath } else { 0u64 })
    cjguiOwnerTraceBoundary(session, 0u64, 304u32, event.kind, timeoutMs, inputProvenance.sequence, UInt64.Max)
    return result
}
