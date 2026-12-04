package cjgui


let CJGUI_INTERNAL_RENDERER_OK: Int32 = 0

let CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD: Int32 = 1

let CJGUI_INTERNAL_RENDERER_APP_INIT_FAILED: Int32 = 2

let CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED: Int32 = 3

let CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE: Int32 = 4

let CJGUI_INTERNAL_RENDERER_METAL_COMMAND_QUEUE_UNAVAILABLE: Int32 = 5

let CJGUI_INTERNAL_RENDERER_METAL_LAYER_UNAVAILABLE: Int32 = 6

let CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE: Int32 = 7

let CJGUI_INTERNAL_RENDERER_METAL_COMMAND_BUFFER_UNAVAILABLE: Int32 = 8

let CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE: Int32 = 9

let CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED: Int32 = 10

let CJGUI_INTERNAL_RENDERER_INVALID_SESSION: Int32 = 11

let CJGUI_INTERNAL_RENDERER_SESSION_TABLE_FULL: Int32 = 12

let CJGUI_INTERNAL_RENDERER_READBACK_FAILED: Int32 = 13

// 提交未定（Sol 提交边界协议）：native 已取得平台提交许可但结果尚未落定。
// 核心不得把它当成拒绝回滚候选；保留候选与 staged 事实，等待 native 侧
// 结算槽给出一次性 commit/rollback（见 ohos_renderer.cpp 结算协议）。
let CJGUI_INTERNAL_RENDERER_PRESENT_PENDING: Int32 = 20

let CJGUI_INTERNAL_RENDERER_INVALID_UTF8: Int32 = 14

let CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED: Int32 = 15

let CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED: Int32 = 16

let CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED: Int32 = 21

let CJGUI_INTERNAL_RENDERER_EFFECT_RESOURCE_BUDGET_EXCEEDED: Int32 = 22

let CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED: Int32 = 23

let CJGUI_INTERNAL_RENDERER_PNG_INVALID: Int32 = 25

let CJGUI_INTERNAL_RENDERER_PNG_DIMENSION_EXCEEDED: Int32 = 26

let CJGUI_INTERNAL_RENDERER_PNG_DECODE_FAILED: Int32 = 27

let CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED: Int32 = 28

let CJGUI_INTERNAL_RENDERER_PNG_PAYLOAD_TOO_LARGE: Int32 = 29

let CJGUI_INTERNAL_RENDERER_PNG_QUEUE_BUDGET_EXCEEDED: Int32 = 30

let CJGUI_INTERNAL_RENDERER_PNG_UNSUPPORTED: Int32 = 31

let CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED: Int32 = 32

// M1（2026-09-30）：位置查询的具名拒绝码——无此节点（17）、无已持留排版（18）、
// 场景尚未 staged（19）、调用方携带的 accepted 场景版本已前进（33）。
let CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND: Int32 = 17

let CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY: Int32 = 18

let CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED: Int32 = 19

let CJGUI_INTERNAL_RENDERER_SCENE_STALE: Int32 = 33

let CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING: Int32 = 39

let CJGUI_INTERNAL_RENDERER_INSTALLED_OWNER_FOCUS_SUPERSEDED: Int32 = 40

let CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID: Int32 = 34

// M2：视觉导航的行插入点枚举超出有界预算——不具名邻位，调用方保持 caret。
let CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED: Int32 = 35

let CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR: Int32 = 99

let CJGUI_SELECTION_TRANSFER_EMPTY: UInt32 = 0u32

let CJGUI_SELECTION_TRANSFER_PREPARING: UInt32 = 1u32

let CJGUI_SELECTION_TRANSFER_PENDING: UInt32 = 2u32

let CJGUI_SELECTION_TRANSFER_FINALIZING: UInt32 = 3u32

let CJGUI_SELECTION_TRANSFER_COMMITTED: UInt32 = 4u32

let CJGUI_SELECTION_TRANSFER_ABORTED: UInt32 = 5u32

let CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED: UInt32 = 6u32

let CJGUI_SELECTION_INPUT_ALLOW: UInt32 = 0u32

let CJGUI_SELECTION_INPUT_RETAINED_CANCEL: UInt32 = 1u32

let CJGUI_SELECTION_INPUT_RECOVERY_BLOCKED: UInt32 = 2u32

let CJGUI_SELECTION_INPUT_STALE: UInt32 = 3u32

// Secondary pointer context request; the C enum value is mirrored here without
// changing the POD event ABI.
let CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_CONTEXT_MENU_REQUEST: UInt32 = 56u32

// Invalid session token sentinel.
let CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN: UInt64 = 0

// ---- @C struct mappings (layout-identical to the C POD structs) ----

// New package-private sideband records. Existing Node/Event PODs are unchanged.
@C
struct CjguiInternalInstalledRangeCandidate {
    var nonce: UInt64 = 0
    var rendererSessionGeneration: UInt64 = 0
    var windowInstanceToken: UInt64 = 0
    var bindingEpoch: UInt64 = 0
    var contextEpoch: UInt64 = 0
    var mirrorRevision: UInt64 = 0
    var ownerVersion: Int64 = -1
    var installedSceneVersion: UInt64 = 0
    var nodeId: UInt64 = 0
    var resourceId: Int64 = -1
    var sourceStartByte: UInt64 = 0
    var sourceEndByte: UInt64 = 0
    var sourceTextUtf8: CPointer<UInt8> = CPointer<UInt8>()
    var sourceTextUtf8Length: UInt32 = 0
}

@C
struct CjguiInternalSelectionTransferCandidate {
    var transferId: UInt64 = 0
    var sourceInstalledNonce: UInt64 = 0
    var sourceRendererSessionGeneration: UInt64 = 0
    var sourceWindowInstanceToken: UInt64 = 0
    var sourceBindingEpoch: UInt64 = 0
    var sourceContextEpoch: UInt64 = 0
    var sourceMirrorRevision: UInt64 = 0
    var sourceOwnerVersion: Int64 = -1
    var sourceAcceptedVersion: Int64 = -1
    var sourceAcceptedSequence: UInt64 = 0
    var sourceStartByte: UInt64 = 0
    var sourceEndByte: UInt64 = 0
    var sourceProxyGeneration: UInt64 = 0
    var sourceSelectionRevision: UInt64 = 0
    var sourceNodeId: UInt64 = 0
    var sourceProjectionVersion: UInt64 = 0
    var sourceResourceId: Int64 = -1
    var sourceNodeKind: UInt32 = 0
    var sourceSceneVersion: UInt64 = 0
    var sourceSelectionStart16: UInt32 = 0
    var sourceSelectionEnd16: UInt32 = 0
    var sourceBodyUtf8: CPointer<UInt8> = CPointer<UInt8>()
    var sourceBodyUtf8Length: UInt32 = 0
    var targetNodeId: UInt64 = 0
    var targetProjectionVersion: UInt64 = 0
    var targetResourceId: Int64 = -1
    var targetNodeKind: UInt32 = 0
    var targetSceneVersion: UInt64 = 0
    var targetAnchor16: UInt32 = 0
    var targetFocus16: UInt32 = 0
    var targetBodyUtf8: CPointer<UInt8> = CPointer<UInt8>()
    var targetBodyUtf8Length: UInt32 = 0
}

// Immutable command-origin sideband consumed from the same native pump as
// event kinds 34/41. Field order mirrors the private native ABI exactly.
@C
struct CjguiInternalRendererCommandSource {
    var originSerial: UInt64 = 0u64
    var sessionGeneration: UInt64 = 0u64
    var capturedScene: UInt64 = 0u64
    var declarationToken: UInt64 = 0u64
    var targetNodeId: UInt64 = 0u64
    var targetResourceId: Int64 = -1
    var targetNodeKind: UInt32 = 0u32
    var isValid: UInt32 = 0u32
    var focusedNodeId: UInt64 = 0u64
    var focusedResourceId: Int64 = -1
    var focusedNodeKind: UInt32 = 0u32
    var originEventKind: UInt32 = 0u32
    var bindingEpoch: UInt64 = 0u64
    var ownerVersion: Int64 = -1
    var completionPolicy: UInt32 = 0u32
    var retirementReason: UInt32 = 0u32
}

let CJGUI_INTERNAL_COMMAND_SOURCE_DOCUMENT_BINDING_CHANGED: UInt32 = 1u32

@C
struct CjguiInternalPointerSelectionOrigin {
    var generation: UInt64 = 0
    var gesture: UInt64 = 0
    var first: UInt64 = 0
    var last: UInt64 = 0
    var previous: UInt64 = 0
    var coordinate: UInt64 = 0
    var scene: UInt64 = 0
    var nodeId: UInt64 = 0
    var resourceId: Int64 = -1
    var nodeKind: UInt32 = 0
    var phase: UInt32 = 0
}

@C
struct CjguiInternalSelectionTransferReceipt {
    var transferId: UInt64 = 0
    var sceneVersion: UInt64 = 0
    var bindingEpoch: UInt64 = 0
    var nodeId: UInt64 = 0
    var projectionVersion: UInt64 = 0
    var resourceId: Int64 = -1
    var nodeKind: UInt32 = 0
    var selectionStart16: UInt32 = 0
    var selectionEnd16: UInt32 = 0
    var selectionRevision: UInt64 = 0
    var proxyGeneration: UInt64 = 0
    var firstResponder: UInt8 = 0
}

@C
struct CjguiInternalInstalledRangeReceipt {
    var nonce: UInt64 = 0
    var rendererSessionGeneration: UInt64 = 0
    var windowInstanceToken: UInt64 = 0
    var bindingEpoch: UInt64 = 0
    var contextEpoch: UInt64 = 0
    var mirrorRevision: UInt64 = 0
    var ownerVersion: Int64 = -1
    var installedSceneVersion: UInt64 = 0
    var nodeId: UInt64 = 0
    var resourceId: Int64 = -1
    var sourceStartByte: UInt64 = 0
    var sourceEndByte: UInt64 = 0
    var proxyGeneration: UInt64 = 0
    var selectionRevision: UInt64 = 0
    var actualSelectionStart16: UInt32 = 0
    var actualSelectionEnd16: UInt32 = 0
    var acceptedSequence: UInt64 = 0
    var acceptedVersion: Int64 = -1
}

@C
struct CjguiInternalInstalledRangeIntent {
    var nonce: UInt64 = 0
    var rendererSessionGeneration: UInt64 = 0
    var windowInstanceToken: UInt64 = 0
    var bindingEpoch: UInt64 = 0
    var contextEpoch: UInt64 = 0
    var mirrorRevision: UInt64 = 0
    var ownerVersion: Int64 = -1
    var installedSceneVersion: UInt64 = 0
    var nodeId: UInt64 = 0
    var resourceId: Int64 = -1
    var sourceStartByte: UInt64 = 0
    var sourceEndByte: UInt64 = 0
    var proxyGeneration: UInt64 = 0
    var selectionRevision: UInt64 = 0
    var seq: UInt64 = 0
    var previousSeq: UInt64 = 0
    var observedAckSeq: UInt64 = 0
    var observedAckVersion: Int64 = -1
    var wholeChoiceNonce: UInt64 = 0
    var wholeChoicePreviousSeq: UInt64 = 0
    var flags: UInt32 = 0
    var rangeStart16: UInt32 = 0
    var rangeLength16: UInt32 = 0
    var selectionStart16: UInt32 = 0
    var selectionEnd16: UInt32 = 0
    var preBodyUtf8: CPointer<UInt8> = CPointer<UInt8>()
    var preBodyUtf8Length: UInt32 = 0
    var replacementUtf8: CPointer<UInt8> = CPointer<UInt8>()
    var replacementUtf8Length: UInt32 = 0
    var postBodyUtf8: CPointer<UInt8> = CPointer<UInt8>()
    var postBodyUtf8Length: UInt32 = 0
}

class InternalRendererInstalledRangeClaim {
    let raw: CjguiInternalInstalledRangeIntent
    let input: CjguiInstalledRangeInput
    let replacement: String
    let postBody: String
    init(raw: CjguiInternalInstalledRangeIntent, input: CjguiInstalledRangeInput,
        replacement: String, postBody: String) {
        this.raw = raw; this.input = input; this.replacement = replacement; this.postBody = postBody
    }
}

@C
struct CjguiInternalRendererConfig {
    var windowWidth: UInt32 = 0
    var windowHeight: UInt32 = 0
    var clearColorRed: Float64 = 0.0
    var clearColorGreen: Float64 = 0.0
    var clearColorBlue: Float64 = 0.0
    var clearColorAlpha: Float64 = 0.0
    init(windowWidth!: UInt32, windowHeight!: UInt32, clearColorRed!: Float64, clearColorGreen!: Float64,
        clearColorBlue!: Float64, clearColorAlpha!: Float64) {
        this.windowWidth = windowWidth
        this.windowHeight = windowHeight
        this.clearColorRed = clearColorRed
        this.clearColorGreen = clearColorGreen
        this.clearColorBlue = clearColorBlue
        this.clearColorAlpha = clearColorAlpha
    }
}

@C
struct CjguiInternalRendererClearColor {
    var red: Float64 = 0.0
    var green: Float64 = 0.0
    var blue: Float64 = 0.0
    var alpha: Float64 = 0.0
    init(red!: Float64, green!: Float64, blue!: Float64, alpha!: Float64) {
        this.red = red
        this.green = green
        this.blue = blue
        this.alpha = alpha
    }
}

@C
struct CjguiInternalRendererFrameObservation {
    var frameIndex: UInt64 = 0
    var drawableWidthPixels: UInt32 = 0
    var drawableHeightPixels: UInt32 = 0
    var contentsScale: Float64 = 0.0
    var readbackAttempted: UInt8 = 0
    var readbackCompleted: UInt8 = 0
    var readbackColorMatched: UInt8 = 0
    // A1：本次提交的票据编号。非 0 表示该票据已登记在 native 结算槽，必须经
    // queryPresent 取终态、acknowledgePresent 确认。0 表示未登记票据。
    var ticketId: UInt64 = 0
}

// A1 票据裁决（镜像 CjguiInternalRendererPresentDecision）。
let CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_NONE: UInt32 = 0

let CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_PENDING: UInt32 = 1

let CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_ACCEPTED: UInt32 = 2

let CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_REJECTED: UInt32 = 3

@C
struct CjguiInternalRendererPresentReceipt {
    var ticketId: UInt64 = 0
    var projectionVersion: UInt64 = 0
    var decision: UInt32 = 0
    var terminalStatus: Int32 = 0
    var observation: CjguiInternalRendererFrameObservation = CjguiInternalRendererFrameObservation()
    var resyncRequired: UInt8 = 0
    var settled: UInt8 = 0
}

@C
struct CjguiInternalRendererPresentTicketStats {
    var nextTicketId: Int64 = 0
    var unackedTicketId: Int64 = 0
    var acceptedCount: Int64 = 0
    var rejectedCount: Int64 = 0
    var queryCount: Int64 = 0
    var ackCount: Int64 = 0
    var duplicateSettlementCount: Int64 = 0
    var destroyRefusedCount: Int64 = 0
    var available: UInt8 = 0
}

@C
struct CjguiInternalRendererComposableDisplayProgress {
    var submittedFrameIndex: UInt64 = 0
    var observedMetalCompletionFrameIndex: UInt64 = 0
    var observedMetalFailureFrameIndex: UInt64 = 0
    var observedMetalGpuDurationMicros: Int64 = -1
    var overlayDrawnProjectionVersion: UInt64 = 0
    var effectSubmittedSceneVersion: UInt64 = 0
    var effectSubmittedFrameIndex: UInt64 = 0
    var effectRequestedRadiusPoints: UInt32 = 0
    var effectMode: UInt32 = 0
    var effectFallbackReason: UInt32 = 0
    var effectCompletion: UInt32 = 0
    var currentPointWidth: Float64 = 0.0
    var currentPointHeight: Float64 = 0.0
    var currentBackingScale: Float64 = 0.0
    var currentDrawableWidthPixels: UInt32 = 0
    var currentDrawableHeightPixels: UInt32 = 0
    var currentGeometryRevision: UInt64 = 0
    var submittedPointWidth: Float64 = 0.0
    var submittedPointHeight: Float64 = 0.0
    var submittedBackingScale: Float64 = 0.0
    var submittedDrawableWidthPixels: UInt32 = 0
    var submittedDrawableHeightPixels: UInt32 = 0
    var submittedGeometryRevision: UInt64 = 0
    var submittedSceneVersion: UInt64 = 0
}

@C
struct CjguiInternalRendererDiagnosticNodeGeometry {
    var sceneVersion: UInt64 = 0
    var frameIndex: UInt64 = 0
    var outputX: Float64 = 0.0
    var outputY: Float64 = 0.0
    var outputWidth: Float64 = 0.0
    var outputHeight: Float64 = 0.0
    var sampleX: Float64 = 0.0
    var sampleY: Float64 = 0.0
    var sampleWidth: Float64 = 0.0
    var sampleHeight: Float64 = 0.0
    var flags: UInt32 = 0
    var reserved: UInt32 = 0
}

@C
struct CjguiInternalRendererDiagnosticTextLayout {
    var sceneVersion: UInt64 = 0
    var frameIndex: UInt64 = 0
    var contentX: Float64 = 0.0
    var contentY: Float64 = 0.0
    var contentWidth: Float64 = 0.0
    var contentHeight: Float64 = 0.0
    var lineCount: UInt32 = 0
    var ellipsized: UInt32 = 0
}

@C
struct CjguiInternalRendererDiagnosticResources {
    var sceneVersion: UInt64 = 0
    var frameIndex: UInt64 = 0
    var liveEffectBytes: UInt64 = 0
    var cachedEffectBytes: UInt64 = 0
    var overlayDrawCount: UInt64 = 0
}

/// C mirror of the bounded workload scalars: saturating totals of real work
/// points (node writes, COW clones, node allocations, scene text-layout
/// preparations, image decode starts) plus the currently reusable bytes.
@C
struct CjguiInternalRendererDiagnosticWorkload {
    var sceneVersion: UInt64 = 0
    var frameIndex: UInt64 = 0
    var nodeWriteCount: UInt64 = 0
    var nodeCloneCount: UInt64 = 0
    var nodeAllocationCount: UInt64 = 0
    var textLayoutPreparationCount: UInt64 = 0
    var imageDecodeStartCount: UInt64 = 0
    var reusableResourceBytes: UInt64 = 0
    var textRasterCount: UInt64 = 0
    var textRasterBytes: UInt64 = 0
    var textRasterMicros: UInt64 = 0
    var textUploadCount: UInt64 = 0
    var textUploadBytes: UInt64 = 0
    var textUploadMicros: UInt64 = 0
    var textTextureLiveBytes: UInt64 = 0
    var textCandidatePeakBytes: UInt64 = 0
}

/// Current cumulative work, sampled without querying AppKit. It is not an
/// accepted-scene snapshot; a refresh binds its first read's incarnation.
@C
struct CjguiInternalRendererWorkloadAttemptCounts {
    var sessionGeneration: UInt64 = 0
    var nodeWriteCount: UInt64 = 0
    var nodeCloneCount: UInt64 = 0
    var nodeAllocationCount: UInt64 = 0
    var textLayoutPreparationCount: UInt64 = 0
    var imageDecodeStartCount: UInt64 = 0
}

struct InternalRendererWorkloadAttemptCountsResult {
    let status: Int32
    let counts: CjguiInternalRendererWorkloadAttemptCounts
    init(status: Int32, counts: CjguiInternalRendererWorkloadAttemptCounts) {
        this.status = status
        this.counts = counts
    }
}

/// Fixed-size, per-window opt-in timing totals. All durations are nanoseconds
/// from mach_continuous_time; counters are session-owned and saturating.
@C
struct CjguiInternalRendererDiagnosticTiming {
    var sceneVersion: UInt64 = 0
    var frameIndex: UInt64 = 0
    var enabled: UInt32 = 0
    var clockAvailable: UInt32 = 0
    var positionPrepareCount: UInt64 = 0
    var positionQueryCount: UInt64 = 0
    var positionLineBuildCount: UInt64 = 0
    var positionCacheHitCount: UInt64 = 0
    var positionPrepareNanoseconds: UInt64 = 0
    var positionQueryNanoseconds: UInt64 = 0
    var positionLineBuildNanoseconds: UInt64 = 0
    var encodeNanoseconds: UInt64 = 0
    var submitNanoseconds: UInt64 = 0
    var rasterNanoseconds: UInt64 = 0
    var uploadNanoseconds: UInt64 = 0
    var readCount: UInt64 = 0
    var readNanoseconds: UInt64 = 0
}

/// C mirror of the native window-background observation. This describes
/// AppKit host adoption and the matching Metal submission, never a sampled
/// WindowServer pixel or an AppKit object.
@C
struct CjguiInternalRendererWindowBackgroundSnapshot {
    var acceptedSceneVersion: UInt64 = 0
    var frameIndex: UInt64 = 0
    var requestRevision: UInt64 = 0
    var environmentRevision: UInt64 = 0
    var observationRevision: UInt64 = 0
    var requestedMode: UInt32 = 0
    var backend: UInt32 = 0
    var actualMode: UInt32 = 0
    var fallbackReason: UInt32 = 0
    var completion: UInt32 = 0
    var reduceTransparency: UInt32 = 0
    var windowActive: UInt32 = 0
    var colorScheme: UInt32 = 0
}

@C
struct CjguiInternalRendererEvent {
    var kind: UInt32 = 0
    var recordIndex: UInt32 = 0
    var selectionStart: UInt32 = 0
    var selectionEnd: UInt32 = 0
    var nodeId: UInt64 = 0
    var projectionVersion: UInt64 = 0
    var resourceId: Int64 = -1
    var nodeKind: UInt32 = 0
    var textNotificationPair: UInt32 = 0
    var pointerX: Int64 = 0
    var pointerY: Int64 = 0
    var modifierFlags: Int64 = 0
    // kind 52 组字相位记录（其余 kind 恒为 0/-1，与 C 头逐字段同序）。
    var compositionPhase: UInt32 = 0
    var replacementStart16: Int64 = -1
    var replacementLength16: Int64 = 0
    var markedStart16: Int64 = -1
    var markedLength16: Int64 = 0
    var compositionId: UInt64 = 0
    var bindingEpoch: UInt64 = 0
    var dataTransferEventId: UInt64 = 0
    var gestureAppInstance: UInt64 = 0
    var gestureComponentInstance: UInt64 = 0
    var gestureSurfaceGeneration: UInt64 = 0
    var gesturePointerId: Int64 = -1
    var gestureEpoch: UInt64 = 0
    var acceptedBindingEpoch: UInt64 = 0
}

@C
struct CjguiInternalRendererPointerBeginOrigin {
    var sessionGeneration: UInt64 = 0u64
    var coordinateEpoch: UInt64 = 0u64
    var gestureEpoch: UInt64 = 0u64
    var sceneVersion: UInt64 = 0u64
    var nodeId: UInt64 = 0u64
    var resourceId: Int64 = -1
    var nodeKind: UInt32 = 0u32
    var reserved: UInt32 = 0u32
    var acceptedBindingEpoch: UInt64 = 0u64
    var sourcePublication: UInt64 = 0u64
}

@C
struct CjguiInternalRendererPointerEventGeometry {
    var present: UInt32 = 0
    var kind: UInt32 = 0
    var nodeId: UInt64 = 0
    var projectionVersion: UInt64 = 0
    var resourceId: Int64 = -1
    var nodeKind: UInt32 = 0
    var reserved: UInt32 = 0
    var x: Float64 = 0.0
    var y: Float64 = 0.0
    var translateX: Float64 = 0.0
    var translateY: Float64 = 0.0
}

@C
struct CjguiInternalRendererComposableDataTransferItem {
    var nodeId: UInt64 = 0
    var projectionVersion: UInt64 = 0
    var resourceId: Int64 = -1
    var nodeKind: UInt32 = 0
    var role: UInt32 = 0
    var maximumPayloadBytes: UInt32 = 0
    var sourceId: Int64 = -1
    var bindingEpoch: UInt64 = 0
    var expectedOwnerVersion: Int64 = -1
    var localPngFileAllowed: UInt32 = 0
    init(nodeId!: UInt64, projectionVersion!: UInt64, resourceId!: Int64, nodeKind!: UInt32, role!: UInt32,
        maximumPayloadBytes!: UInt32, sourceId!: Int64, bindingEpoch!: UInt64 = 0u64,
        expectedOwnerVersion!: Int64 = -1, localPngFileAllowed!: UInt32 = 0u32) {
        this.nodeId = nodeId
        this.projectionVersion = projectionVersion
        this.resourceId = resourceId
        this.nodeKind = nodeKind
        this.role = role
        this.maximumPayloadBytes = maximumPayloadBytes
        this.sourceId = sourceId
        this.bindingEpoch = bindingEpoch
        this.expectedOwnerVersion = expectedOwnerVersion
        this.localPngFileAllowed = localPngFileAllowed
    }
}

@C
struct CjguiInternalRendererComposableGeometry {
    var nodeId: UInt64 = 0
    var clipCount: UInt32 = 0
    var reserved: UInt32 = 0
    var translateX: Float64 = 0.0
    var translateY: Float64 = 0.0
    var clip0X: Float64 = 0.0
    var clip0Y: Float64 = 0.0
    var clip1X: Float64 = 0.0
    var clip1Y: Float64 = 0.0
    var clip2X: Float64 = 0.0
    var clip2Y: Float64 = 0.0
    var clip3X: Float64 = 0.0
    var clip3Y: Float64 = 0.0
    var scaleX: Float64 = 1.0
    var scaleY: Float64 = 1.0
}

@C
struct CjguiInternalRendererComposableNode {
    var nodeId: UInt64 = 0
    var projectionVersion: UInt64 = 0
    var resourceId: Int64 = -1
    var x: Int64 = 0
    var y: Int64 = 0
    var width: Int64 = 0
    var height: Int64 = 0
    var clipX: Int64 = 0
    var clipY: Int64 = 0
    var clipWidth: Int64 = 0
    var clipHeight: Int64 = 0
    var nodeKind: UInt32 = 0
    var isInteractive: UInt32 = 0
    var isReadOnly: UInt32 = 0
    var tabInsertsText: UInt32 = 0
    var preservesActiveLocalText: UInt32 = 0
    var borderWidth: UInt32 = 0
    var cornerRadius: Float64 = 0.0
    var clipCornerRadius: Float64 = 0.0
    var clipConstraintCount: UInt32 = 0
    var clip0X: Int64 = 0
    var clip0Y: Int64 = 0
    var clip0Width: Int64 = 0
    var clip0Height: Int64 = 0
    var clip0CornerRadius: Float64 = 0.0
    var clip1X: Int64 = 0
    var clip1Y: Int64 = 0
    var clip1Width: Int64 = 0
    var clip1Height: Int64 = 0
    var clip1CornerRadius: Float64 = 0.0
    var clip2X: Int64 = 0
    var clip2Y: Int64 = 0
    var clip2Width: Int64 = 0
    var clip2Height: Int64 = 0
    var clip2CornerRadius: Float64 = 0.0
    var clip3X: Int64 = 0
    var clip3Y: Int64 = 0
    var clip3Width: Int64 = 0
    var clip3Height: Int64 = 0
    var clip3CornerRadius: Float64 = 0.0
    var fontSize: Float64 = 13.0
    var fontWeight: UInt32 = 0
    var fontFamily: UInt32 = 0
    var imageContentMode: UInt32 = 1
    var fillRed: Float64 = 0.0
    var fillGreen: Float64 = 0.0
    var fillBlue: Float64 = 0.0
    var fillAlpha: Float64 = 0.0
    var borderRed: Float64 = 0.0
    var borderGreen: Float64 = 0.0
    var borderBlue: Float64 = 0.0
    var borderAlpha: Float64 = 0.0
    var textRed: Float64 = 0.0
    var textGreen: Float64 = 0.0
    var textBlue: Float64 = 0.0
    var textAlpha: Float64 = 0.0
    var inputScope: UInt64 = 0
    var tabGroupId: UInt64 = 0
    var tabSelected: UInt32 = 0
    var semanticRole: UInt32 = 0
    var semanticState: UInt32 = 0
    var semanticLevel: Int64 = 0
    var semanticIncarnation: Int64 = 0
    var shadowPresent: UInt32 = 0
    var shadowOffsetX: Float64 = 0.0
    var shadowOffsetY: Float64 = 0.0
    var shadowBlurRadius: Float64 = 0.0
    var shadowSpread: Float64 = 0.0
    var shadowRed: Float64 = 0.0
    var shadowGreen: Float64 = 0.0
    var shadowBlue: Float64 = 0.0
    var shadowAlpha: Float64 = 0.0
    var gradientPresent: UInt32 = 0
    var gradientStopCount: UInt32 = 0
    var gradientStartX: Float64 = 0.0
    var gradientStartY: Float64 = 0.0
    var gradientEndX: Float64 = 0.0
    var gradientEndY: Float64 = 0.0
    var gradientStop0Position: Float64 = 0.0
    var gradientStop0Red: Float64 = 0.0
    var gradientStop0Green: Float64 = 0.0
    var gradientStop0Blue: Float64 = 0.0
    var gradientStop0Alpha: Float64 = 0.0
    var gradientStop1Position: Float64 = 0.0
    var gradientStop1Red: Float64 = 0.0
    var gradientStop1Green: Float64 = 0.0
    var gradientStop1Blue: Float64 = 0.0
    var gradientStop1Alpha: Float64 = 0.0
    var gradientStop2Position: Float64 = 0.0
    var gradientStop2Red: Float64 = 0.0
    var gradientStop2Green: Float64 = 0.0
    var gradientStop2Blue: Float64 = 0.0
    var gradientStop2Alpha: Float64 = 0.0
    var gradientStop3Position: Float64 = 0.0
    var gradientStop3Red: Float64 = 0.0
    var gradientStop3Green: Float64 = 0.0
    var gradientStop3Blue: Float64 = 0.0
    var gradientStop3Alpha: Float64 = 0.0
    var effectGroupPresent: UInt32 = 0
    var effectGroupSubtreeCount: UInt32 = 0
    var effectGroupOpacity: Float64 = 1.0
    var effectGroupBlendMode: UInt32 = 0
    var effectMaskPresent: UInt32 = 0
    var effectMaskStopCount: UInt32 = 0
    var effectMaskStartX: Float64 = 0.0
    var effectMaskStartY: Float64 = 0.0
    var effectMaskEndX: Float64 = 0.0
    var effectMaskEndY: Float64 = 0.0
    var effectMaskStop0Position: Float64 = 0.0
    var effectMaskStop0Alpha: Float64 = 0.0
    var effectMaskStop1Position: Float64 = 0.0
    var effectMaskStop1Alpha: Float64 = 0.0
    var effectMaskStop2Position: Float64 = 0.0
    var effectMaskStop2Alpha: Float64 = 0.0
    var effectMaskStop3Position: Float64 = 0.0
    var effectMaskStop3Alpha: Float64 = 0.0
    var effectBackdropBlurRadiusPoints: UInt32 = 0
    var effectBackdropBlurFallback: UInt32 = 0
    var wheelScrollable: UInt32 = 0
    var textMaxLines: UInt32 = 0
    var textOverflow: UInt32 = 0
    var acceptedBindingEpoch: UInt64 = 0
    // ABI 5 typography / per-corner backfill. Admission and defaults match the
    // OHOS snapshot; main-tree renderers carry these without painting yet.
    var letterSpacing: Float64 = 0.0
    var lineHeightPoints: Float64 = 0.0
    var maxLines: UInt32 = 0
    var ellipsisEnabled: UInt32 = 0
    var cornerRadiiPresent: UInt32 = 0
    var cornerTopLeft: Float64 = 0.0
    var cornerTopRight: Float64 = 0.0
    var cornerBottomRight: Float64 = 0.0
    var cornerBottomLeft: Float64 = 0.0
    var zIndex: Int64 = 0
    // Paint-only rotation around the node's own centre, in degrees. Layout,
    // clipping and hit testing keep the unrotated rectangle.
    var rotateDegrees: Float64 = 0.0
    // Monochrome image tint; alpha 0 keeps the source pixels untouched.
    var iconTintRed: Float64 = 0.0
    var iconTintGreen: Float64 = 0.0
    var iconTintBlue: Float64 = 0.0
    var iconTintAlpha: Float64 = 0.0
    var pointerControlMinimum: Int64 = 0
    var pointerControlMaximum: Int64 = 0
    var scrollProjectionPresent: UInt32 = 0
    var scrollRangePresent: UInt32 = 0
    var scrollOffset: Int64 = 0
    var scrollMinimum: Int64 = 0
    var scrollMaximum: Int64 = 0
    var scrollContentExtent: Int64 = 0
    var scrollViewportExtent: Int64 = 0
    var contentAlignX: Int64 = 0
    var contentAlignY: Int64 = 0
    init(nodeId!: UInt64, projectionVersion!: UInt64, resourceId!: Int64, x!: Int64, y!: Int64, width!: Int64,
        height!: Int64, clipX!: Int64, clipY!: Int64, clipWidth!: Int64, clipHeight!: Int64, nodeKind!: UInt32,
        isInteractive!: UInt32, isReadOnly!: UInt32, tabInsertsText!: UInt32, preservesActiveLocalText!: UInt32 = 0u32,
        borderWidth!: UInt32, cornerRadius!: Float64 = 0.0, clipCornerRadius!: Float64 = 0.0,
        clipConstraintCount!: UInt32 = 0u32, clip0X!: Int64 = 0, clip0Y!: Int64 = 0, clip0Width!: Int64 = 0,
        clip0Height!: Int64 = 0, clip0CornerRadius!: Float64 = 0.0, clip1X!: Int64 = 0, clip1Y!: Int64 = 0,
        clip1Width!: Int64 = 0, clip1Height!: Int64 = 0, clip1CornerRadius!: Float64 = 0.0, clip2X!: Int64 = 0,
        clip2Y!: Int64 = 0, clip2Width!: Int64 = 0, clip2Height!: Int64 = 0, clip2CornerRadius!: Float64 = 0.0,
        clip3X!: Int64 = 0, clip3Y!: Int64 = 0, clip3Width!: Int64 = 0, clip3Height!: Int64 = 0,
        clip3CornerRadius!: Float64 = 0.0, fontSize!: Float64, fontWeight!: UInt32, fontFamily!: UInt32,
        imageContentMode!: UInt32, fillRed!: Float64, fillGreen!: Float64, fillBlue!: Float64, fillAlpha!: Float64,
        borderRed!: Float64, borderGreen!: Float64, borderBlue!: Float64, borderAlpha!: Float64, textRed!: Float64,
        textGreen!: Float64, textBlue!: Float64, textAlpha!: Float64, inputScope!: UInt64 = 0, tabGroupId!: UInt64 = 0,
        tabSelected!: UInt32 = 0, semanticRole!: UInt32 = 0u32, semanticState!: UInt32 = 0u32,
        semanticLevel!: Int64 = 0, semanticIncarnation!: Int64 = 0,
        shadowPresent!: UInt32 = 0u32, shadowOffsetX!: Float64 = 0.0,
        shadowOffsetY!: Float64 = 0.0, shadowBlurRadius!: Float64 = 0.0, shadowSpread!: Float64 = 0.0,
        shadowRed!: Float64 = 0.0, shadowGreen!: Float64 = 0.0, shadowBlue!: Float64 = 0.0, shadowAlpha!: Float64 = 0.0,
        gradientPresent!: UInt32 = 0u32, gradientStopCount!: UInt32 = 0u32, gradientStartX!: Float64 = 0.0,
        gradientStartY!: Float64 = 0.0, gradientEndX!: Float64 = 0.0, gradientEndY!: Float64 = 0.0,
        gradientStop0Position!: Float64 = 0.0, gradientStop0Red!: Float64 = 0.0, gradientStop0Green!: Float64 = 0.0,
        gradientStop0Blue!: Float64 = 0.0, gradientStop0Alpha!: Float64 = 0.0, gradientStop1Position!: Float64 = 0.0,
        gradientStop1Red!: Float64 = 0.0, gradientStop1Green!: Float64 = 0.0, gradientStop1Blue!: Float64 = 0.0,
        gradientStop1Alpha!: Float64 = 0.0, gradientStop2Position!: Float64 = 0.0, gradientStop2Red!: Float64 = 0.0,
        gradientStop2Green!: Float64 = 0.0, gradientStop2Blue!: Float64 = 0.0, gradientStop2Alpha!: Float64 = 0.0,
        gradientStop3Position!: Float64 = 0.0, gradientStop3Red!: Float64 = 0.0, gradientStop3Green!: Float64 = 0.0,
        gradientStop3Blue!: Float64 = 0.0, gradientStop3Alpha!: Float64 = 0.0,
        effectGroupPresent!: UInt32 = 0u32, effectGroupSubtreeCount!: UInt32 = 0u32,
        effectGroupOpacity!: Float64 = 1.0, effectGroupBlendMode!: UInt32 = 0u32,
        effectMaskPresent!: UInt32 = 0u32, effectMaskStopCount!: UInt32 = 0u32,
        effectMaskStartX!: Float64 = 0.0, effectMaskStartY!: Float64 = 0.0,
        effectMaskEndX!: Float64 = 0.0, effectMaskEndY!: Float64 = 0.0,
        effectMaskStop0Position!: Float64 = 0.0, effectMaskStop0Alpha!: Float64 = 0.0,
        effectMaskStop1Position!: Float64 = 0.0, effectMaskStop1Alpha!: Float64 = 0.0,
        effectMaskStop2Position!: Float64 = 0.0, effectMaskStop2Alpha!: Float64 = 0.0,
        effectMaskStop3Position!: Float64 = 0.0, effectMaskStop3Alpha!: Float64 = 0.0,
        effectBackdropBlurRadiusPoints!: UInt32 = 0u32, effectBackdropBlurFallback!: UInt32 = 0u32,
        textMaxLines!: UInt32 = 0u32, textOverflow!: UInt32 = 0u32,
        letterSpacing!: Float64 = 0.0, lineHeightPoints!: Float64 = 0.0,
        maxLines!: UInt32 = 0u32, ellipsisEnabled!: UInt32 = 0u32, cornerRadiiPresent!: UInt32 = 0u32,
        cornerTopLeft!: Float64 = 0.0, cornerTopRight!: Float64 = 0.0,
        cornerBottomRight!: Float64 = 0.0, cornerBottomLeft!: Float64 = 0.0, zIndex!: Int64 = 0,
        rotateDegrees!: Float64 = 0.0, iconTintRed!: Float64 = 0.0, iconTintGreen!: Float64 = 0.0,
        iconTintBlue!: Float64 = 0.0, iconTintAlpha!: Float64 = 0.0,
        pointerControlMinimum!: Int64 = 0, pointerControlMaximum!: Int64 = 0,
        scrollProjectionPresent!: UInt32 = 0u32, scrollRangePresent!: UInt32 = 0u32,
        scrollOffset!: Int64 = 0, scrollMinimum!: Int64 = 0, scrollMaximum!: Int64 = 0,
        scrollContentExtent!: Int64 = 0, scrollViewportExtent!: Int64 = 0,
        contentAlignX!: Int64 = 0, contentAlignY!: Int64 = 0) {
        this.pointerControlMinimum = pointerControlMinimum
        this.pointerControlMaximum = pointerControlMaximum
        this.scrollProjectionPresent = scrollProjectionPresent
        this.scrollRangePresent = scrollRangePresent
        this.scrollOffset = scrollOffset
        this.scrollMinimum = scrollMinimum
        this.scrollMaximum = scrollMaximum
        this.scrollContentExtent = scrollContentExtent
        this.scrollViewportExtent = scrollViewportExtent
        this.contentAlignX = contentAlignX
        this.contentAlignY = contentAlignY
        this.textMaxLines = textMaxLines
        this.textOverflow = textOverflow
        this.letterSpacing = letterSpacing
        this.lineHeightPoints = lineHeightPoints
        this.maxLines = maxLines
        this.ellipsisEnabled = ellipsisEnabled
        this.cornerRadiiPresent = cornerRadiiPresent
        this.cornerTopLeft = cornerTopLeft
        this.cornerTopRight = cornerTopRight
        this.cornerBottomRight = cornerBottomRight
        this.cornerBottomLeft = cornerBottomLeft
        this.zIndex = zIndex
        this.rotateDegrees = rotateDegrees
        this.iconTintRed = iconTintRed
        this.iconTintGreen = iconTintGreen
        this.iconTintBlue = iconTintBlue
        this.iconTintAlpha = iconTintAlpha
        this.nodeId = nodeId
        this.projectionVersion = projectionVersion
        this.resourceId = resourceId
        this.x = x
        this.y = y
        this.width = width
        this.height = height
        this.clipX = clipX
        this.clipY = clipY
        this.clipWidth = clipWidth
        this.clipHeight = clipHeight
        this.nodeKind = nodeKind
        this.isInteractive = isInteractive
        this.isReadOnly = isReadOnly
        this.tabInsertsText = tabInsertsText
        this.preservesActiveLocalText = preservesActiveLocalText
        this.borderWidth = borderWidth
        this.cornerRadius = cornerRadius
        this.clipCornerRadius = clipCornerRadius
        this.clipConstraintCount = clipConstraintCount
        this.clip0X = clip0X
        this.clip0Y = clip0Y
        this.clip0Width = clip0Width
        this.clip0Height = clip0Height
        this.clip0CornerRadius = clip0CornerRadius
        this.clip1X = clip1X
        this.clip1Y = clip1Y
        this.clip1Width = clip1Width
        this.clip1Height = clip1Height
        this.clip1CornerRadius = clip1CornerRadius
        this.clip2X = clip2X
        this.clip2Y = clip2Y
        this.clip2Width = clip2Width
        this.clip2Height = clip2Height
        this.clip2CornerRadius = clip2CornerRadius
        this.clip3X = clip3X
        this.clip3Y = clip3Y
        this.clip3Width = clip3Width
        this.clip3Height = clip3Height
        this.clip3CornerRadius = clip3CornerRadius
        this.fontSize = fontSize
        this.fontWeight = fontWeight
        this.fontFamily = fontFamily
        this.imageContentMode = imageContentMode
        this.fillRed = fillRed
        this.fillGreen = fillGreen
        this.fillBlue = fillBlue
        this.fillAlpha = fillAlpha
        this.borderRed = borderRed
        this.borderGreen = borderGreen
        this.borderBlue = borderBlue
        this.borderAlpha = borderAlpha
        this.textRed = textRed
        this.textGreen = textGreen
        this.textBlue = textBlue
        this.textAlpha = textAlpha
        this.inputScope = inputScope
        this.tabGroupId = tabGroupId
        this.tabSelected = tabSelected
        this.semanticRole = semanticRole
        this.semanticState = semanticState
        this.semanticLevel = semanticLevel
        this.semanticIncarnation = semanticIncarnation
        this.shadowPresent = shadowPresent
        this.shadowOffsetX = shadowOffsetX
        this.shadowOffsetY = shadowOffsetY
        this.shadowBlurRadius = shadowBlurRadius
        this.shadowSpread = shadowSpread
        this.shadowRed = shadowRed
        this.shadowGreen = shadowGreen
        this.shadowBlue = shadowBlue
        this.shadowAlpha = shadowAlpha
        this.gradientPresent = gradientPresent
        this.gradientStopCount = gradientStopCount
        this.gradientStartX = gradientStartX
        this.gradientStartY = gradientStartY
        this.gradientEndX = gradientEndX
        this.gradientEndY = gradientEndY
        this.gradientStop0Position = gradientStop0Position
        this.gradientStop0Red = gradientStop0Red
        this.gradientStop0Green = gradientStop0Green
        this.gradientStop0Blue = gradientStop0Blue
        this.gradientStop0Alpha = gradientStop0Alpha
        this.gradientStop1Position = gradientStop1Position
        this.gradientStop1Red = gradientStop1Red
        this.gradientStop1Green = gradientStop1Green
        this.gradientStop1Blue = gradientStop1Blue
        this.gradientStop1Alpha = gradientStop1Alpha
        this.gradientStop2Position = gradientStop2Position
        this.gradientStop2Red = gradientStop2Red
        this.gradientStop2Green = gradientStop2Green
        this.gradientStop2Blue = gradientStop2Blue
        this.gradientStop2Alpha = gradientStop2Alpha
        this.gradientStop3Position = gradientStop3Position
        this.gradientStop3Red = gradientStop3Red
        this.gradientStop3Green = gradientStop3Green
        this.gradientStop3Blue = gradientStop3Blue
        this.gradientStop3Alpha = gradientStop3Alpha
        this.effectGroupPresent = effectGroupPresent
        this.effectGroupSubtreeCount = effectGroupSubtreeCount
        this.effectGroupOpacity = effectGroupOpacity
        this.effectGroupBlendMode = effectGroupBlendMode
        this.effectMaskPresent = effectMaskPresent
        this.effectMaskStopCount = effectMaskStopCount
        this.effectMaskStartX = effectMaskStartX
        this.effectMaskStartY = effectMaskStartY
        this.effectMaskEndX = effectMaskEndX
        this.effectMaskEndY = effectMaskEndY
        this.effectMaskStop0Position = effectMaskStop0Position
        this.effectMaskStop0Alpha = effectMaskStop0Alpha
        this.effectMaskStop1Position = effectMaskStop1Position
        this.effectMaskStop1Alpha = effectMaskStop1Alpha
        this.effectMaskStop2Position = effectMaskStop2Position
        this.effectMaskStop2Alpha = effectMaskStop2Alpha
        this.effectMaskStop3Position = effectMaskStop3Position
        this.effectMaskStop3Alpha = effectMaskStop3Alpha
        this.effectBackdropBlurRadiusPoints = effectBackdropBlurRadiusPoints
        this.effectBackdropBlurFallback = effectBackdropBlurFallback
    }
}

@C
struct CjguiInternalRendererViewport {
    var width: UInt32 = 0
    var height: UInt32 = 0
    var resizeVersion: UInt64 = 0
    var resourceCompletionVersion: UInt64 = 0
}

@C
struct CjguiInternalRendererTextMeasurement {
    var width: UInt32 = 0
    var height: UInt32 = 0
    var lineHeight: UInt32 = 0
    var baseline: UInt32 = 0
}

@C
struct CjguiInternalRendererSharedOperationState {
    var selectedRecordId: Int64 = -1
    var markedRecordMask: UInt64 = 0
    var version: UInt64 = 0
    var selectedRecordIndex: UInt32 = 0
    var recordCount: UInt32 = 0
    var viewportStart: UInt32 = 0
    var totalRecordCount: UInt32 = 0
    init(
        selectedRecordId!: Int64,
        markedRecordMask!: UInt64,
        version!: UInt64,
        selectedRecordIndex!: UInt32,
        recordCount!: UInt32,
        viewportStart!: UInt32,
        totalRecordCount!: UInt32
    ) {
        this.selectedRecordId = selectedRecordId
        this.markedRecordMask = markedRecordMask
        this.version = version
        this.selectedRecordIndex = selectedRecordIndex
        this.recordCount = recordCount
        this.viewportStart = viewportStart
        this.totalRecordCount = totalRecordCount
    }
}

// ---- plain internal scalar result records ----
//
// Plain (non-@C) records carrying the real status + frame/event scalars. They
// exist only because @C structs cannot be tuple members in Cangjie. They hold
// real data, not Bool/readiness/facts.

struct InternalRendererCreateResult {
    let token: UInt64
    let status: Int32
    init(token: UInt64, status: Int32) {
        this.token = token
        this.status = status
    }
}

struct InternalRendererFrameResult {
    let status: Int32
    let frameIndex: UInt64
    let drawableWidthPixels: UInt32
    let drawableHeightPixels: UInt32
    let contentsScale: Float64
    let readbackAttempted: UInt8
    let readbackCompleted: UInt8
    let readbackColorMatched: UInt8
    /// A1：本次提交的票据编号（0 = 未登记票据）。非 0 时调用方必须经
    /// queryPresent 取终态并 acknowledgePresent 确认，才能提交下一个候选。
    let ticketId: UInt64
    init(status: Int32, frameIndex: UInt64, drawableWidthPixels: UInt32, drawableHeightPixels: UInt32,
        contentsScale: Float64, readbackAttempted: UInt8, readbackCompleted: UInt8, readbackColorMatched: UInt8,
        ticketId!: UInt64 = 0) {
        this.status = status
        this.frameIndex = frameIndex
        this.drawableWidthPixels = drawableWidthPixels
        this.drawableHeightPixels = drawableHeightPixels
        this.contentsScale = contentsScale
        this.readbackAttempted = readbackAttempted
        this.readbackCompleted = readbackCompleted
        this.readbackColorMatched = readbackColorMatched
        this.ticketId = ticketId
    }
}

/// A1：queryPresent 的仓颉侧回执（不把 C POD 布局带进核心）。
struct InternalRendererPresentReceipt {
    let status: Int32
    let ticketId: UInt64
    let projectionVersion: UInt64
    let decision: UInt32
    let terminalStatus: Int32
    let frameIndex: UInt64
    let contentsScale: Float64
    let resyncRequired: Bool
    let settled: Bool
    init(status: Int32, ticketId: UInt64, projectionVersion: UInt64, decision: UInt32, terminalStatus: Int32,
        frameIndex: UInt64, contentsScale: Float64, resyncRequired: Bool, settled: Bool) {
        this.status = status
        this.ticketId = ticketId
        this.projectionVersion = projectionVersion
        this.decision = decision
        this.terminalStatus = terminalStatus
        this.frameIndex = frameIndex
        this.contentsScale = contentsScale
        this.resyncRequired = resyncRequired
        this.settled = settled
    }
}

/// A1：present 票据取证计数（见 ABI 头字段说明）。available=false 表示该平台
/// 没有实现计数入口，此时所有值都不得被当作事实使用。
struct InternalRendererTicketStats {
    let nextTicketId: Int64
    let unackedTicketId: Int64
    let acceptedCount: Int64
    let rejectedCount: Int64
    let queryCount: Int64
    let ackCount: Int64
    let duplicateSettlementCount: Int64
    let destroyRefusedCount: Int64
    let available: Bool
    init(nextTicketId: Int64, unackedTicketId: Int64, acceptedCount: Int64, rejectedCount: Int64, queryCount: Int64,
        ackCount: Int64, duplicateSettlementCount: Int64, destroyRefusedCount: Int64, available: Bool) {
        this.nextTicketId = nextTicketId
        this.unackedTicketId = unackedTicketId
        this.acceptedCount = acceptedCount
        this.rejectedCount = rejectedCount
        this.queryCount = queryCount
        this.ackCount = ackCount
        this.duplicateSettlementCount = duplicateSettlementCount
        this.destroyRefusedCount = destroyRefusedCount
        this.available = available
    }
}

@C
struct InternalRendererActivationPrefix {
    var sessionGeneration: UInt64 = 0u64
    var nonce: UInt64 = 0u64
    var sceneVersion: UInt64 = 0u64
    var nodeId: UInt64 = 0u64
    var resourceId: Int64 = 0
    var bindingEpoch: UInt64 = 0u64
    var nodeKind: UInt32 = 0u32
    var ordinal: UInt32 = 0u32
    var secondKind: UInt32 = 0u32
    var memberCount: UInt32 = 0u32
    var memberKind: UInt32 = 0u32
}

@C
struct CjguiInternalInputTrace {
    var rawId: UInt64 = 0
    var receivedNs: UInt64 = 0
    var dequeueSerial: UInt64 = 0
    var origin: UInt64 = 0
    var dequeueNs: UInt64 = 0
    var sourceSession: UInt64 = 0
    var sourceGeneration: UInt64 = 0
    var pumpPath: UInt64 = 0
}

struct InternalRendererPumpResult {
    let traceRawId: UInt64
    let traceReceivedNs: UInt64
    let traceDequeueSerial: UInt64
    let traceOrigin: UInt64
    let traceDequeueNs: UInt64
    let tracePumpPath: UInt64
    let activationPrefix: InternalRendererActivationPrefix
    let installedRangeOwned: Bool
    let installedRangeClaim: ?InternalRendererInstalledRangeClaim
    let status: Int32
    let eventKind: UInt32
    let recordIndex: UInt32
    let selectionStart: UInt32
    let selectionEnd: UInt32
    let nodeId: UInt64
    let projectionVersion: UInt64
    let resourceId: Int64
    let nodeKind: UInt32
    let pointerX: Int64
    let pointerY: Int64
    let pointerVisualX: Float64
    let pointerVisualY: Float64
    let pointerTranslateX: Float64
    let pointerTranslateY: Float64
    let pointerGeometryAccepted: Bool
    let modifierFlags: Int64
    let compositionPhase: UInt32
    let replacementStart16: Int64
    let replacementLength16: Int64
    let markedStart16: Int64
    let markedLength16: Int64
    let compositionId: UInt64
    let bindingEpoch: UInt64
    let dataTransferEventId: UInt64
    let gestureAppInstance: UInt64
    let gestureComponentInstance: UInt64
    let gestureSurfaceGeneration: UInt64
    let gesturePointerId: Int64
    let gestureEpoch: UInt64
    let acceptedBindingEpoch: UInt64
    let inputSessionGeneration: UInt64
    let inputSequence: UInt64
    let inputPreviousSequence: UInt64
    let textNotificationPair: UInt32
    init(status: Int32, eventKind: UInt32, recordIndex: UInt32, selectionStart: UInt32, selectionEnd: UInt32,
        nodeId: UInt64, projectionVersion: UInt64, resourceId: Int64, nodeKind: UInt32, pointerX: Int64,
        pointerY: Int64, pointerVisualX: Float64, pointerVisualY: Float64, pointerTranslateX: Float64,
        pointerTranslateY: Float64, pointerGeometryAccepted: Bool, modifierFlags: Int64,
        compositionPhase: UInt32, replacementStart16: Int64,
        replacementLength16: Int64, markedStart16: Int64, markedLength16: Int64, compositionId: UInt64,
        bindingEpoch: UInt64, dataTransferEventId: UInt64,
        gestureAppInstance: UInt64, gestureComponentInstance: UInt64,
        gestureSurfaceGeneration: UInt64, gesturePointerId: Int64,
        gestureEpoch: UInt64, acceptedBindingEpoch: UInt64,
        installedRangeOwned!: Bool = false,
        installedRangeClaim!: ?InternalRendererInstalledRangeClaim = None,
        activationPrefix!: InternalRendererActivationPrefix = InternalRendererActivationPrefix(),
        inputSessionGeneration!: UInt64 = 0u64, inputSequence!: UInt64 = 0u64,
        inputPreviousSequence!: UInt64 = 0u64, traceRawId!: UInt64 = 0u64,
        traceReceivedNs!: UInt64 = 0u64, traceDequeueSerial!: UInt64 = 0u64, traceOrigin!: UInt64 = 0u64,
        traceDequeueNs!: UInt64 = 0u64, tracePumpPath!: UInt64 = 0u64,
        textNotificationPair!: UInt32 = 0u32) {
        this.traceRawId = traceRawId; this.traceReceivedNs = traceReceivedNs
        this.traceDequeueSerial = traceDequeueSerial; this.traceOrigin = traceOrigin
        this.traceDequeueNs = traceDequeueNs; this.tracePumpPath = tracePumpPath
        this.activationPrefix = activationPrefix
        this.installedRangeOwned = installedRangeOwned
        this.installedRangeClaim = installedRangeClaim
        this.status = status
        this.eventKind = eventKind
        this.recordIndex = recordIndex
        this.selectionStart = selectionStart
        this.selectionEnd = selectionEnd
        this.nodeId = nodeId
        this.projectionVersion = projectionVersion
        this.resourceId = resourceId
        this.nodeKind = nodeKind
        this.pointerX = pointerX
        this.pointerY = pointerY
        this.pointerVisualX = pointerVisualX
        this.pointerVisualY = pointerVisualY
        this.pointerTranslateX = pointerTranslateX
        this.pointerTranslateY = pointerTranslateY
        this.pointerGeometryAccepted = pointerGeometryAccepted
        this.modifierFlags = modifierFlags
        this.compositionPhase = compositionPhase
        this.replacementStart16 = replacementStart16
        this.replacementLength16 = replacementLength16
        this.markedStart16 = markedStart16
        this.markedLength16 = markedLength16
        this.compositionId = compositionId
        this.bindingEpoch = bindingEpoch
        this.dataTransferEventId = dataTransferEventId
        this.gestureAppInstance = gestureAppInstance
        this.gestureComponentInstance = gestureComponentInstance
        this.gestureSurfaceGeneration = gestureSurfaceGeneration
        this.gesturePointerId = gesturePointerId
        this.gestureEpoch = gestureEpoch
        this.acceptedBindingEpoch = acceptedBindingEpoch
        this.inputSessionGeneration = inputSessionGeneration
        this.inputSequence = inputSequence
        this.inputPreviousSequence = inputPreviousSequence
        this.textNotificationPair = textNotificationPair
    }
}

struct InternalRendererViewportResult {
    let status: Int32
    let width: UInt32
    let height: UInt32
    let resizeVersion: UInt64
    let resourceCompletionVersion: UInt64
    init(status: Int32, width: UInt32, height: UInt32, resizeVersion: UInt64, resourceCompletionVersion: UInt64) {
        this.status = status
        this.width = width
        this.height = height
        this.resizeVersion = resizeVersion
        this.resourceCompletionVersion = resourceCompletionVersion
    }
}

struct InternalRendererImageResourceResult {
    let status: Int32
    let stateCode: UInt32
    init(status: Int32, stateCode: UInt32) {
        this.status = status
        this.stateCode = stateCode
    }
}

struct InternalRendererComposableDisplayProgressResult {
    let status: Int32
    let submittedFrameIndex: UInt64
    let observedMetalCompletionFrameIndex: UInt64
    let observedMetalFailureFrameIndex: UInt64
    let observedMetalGpuDurationMicros: Int64
    let overlayDrawnProjectionVersion: UInt64
    let effectSubmittedSceneVersion: UInt64
    let effectSubmittedFrameIndex: UInt64
    let effectRequestedRadiusPoints: UInt32
    let effectMode: UInt32
    let effectFallbackReason: UInt32
    let effectCompletion: UInt32
    let geometry: CjguiInternalRendererComposableDisplayProgress
    init(status: Int32, submittedFrameIndex: UInt64, observedMetalCompletionFrameIndex: UInt64,
        observedMetalFailureFrameIndex: UInt64, observedMetalGpuDurationMicros: Int64,
        overlayDrawnProjectionVersion: UInt64, effectSubmittedSceneVersion: UInt64,
        effectSubmittedFrameIndex: UInt64, effectRequestedRadiusPoints: UInt32,
        effectMode: UInt32, effectFallbackReason: UInt32, effectCompletion: UInt32,
        geometry: CjguiInternalRendererComposableDisplayProgress) {
        this.status = status
        this.submittedFrameIndex = submittedFrameIndex
        this.observedMetalCompletionFrameIndex = observedMetalCompletionFrameIndex
        this.observedMetalFailureFrameIndex = observedMetalFailureFrameIndex
        this.observedMetalGpuDurationMicros = observedMetalGpuDurationMicros
        this.overlayDrawnProjectionVersion = overlayDrawnProjectionVersion
        this.effectSubmittedSceneVersion = effectSubmittedSceneVersion
        this.effectSubmittedFrameIndex = effectSubmittedFrameIndex
        this.effectRequestedRadiusPoints = effectRequestedRadiusPoints
        this.effectMode = effectMode
        this.effectFallbackReason = effectFallbackReason
        this.effectCompletion = effectCompletion
        this.geometry = geometry
    }
}

struct InternalRendererWindowBackgroundResult {
    let status: Int32
    let snapshot: CjguiInternalRendererWindowBackgroundSnapshot
    init(status: Int32, snapshot: CjguiInternalRendererWindowBackgroundSnapshot) {
        this.status = status
        this.snapshot = snapshot
    }
}

struct InternalRendererSelectionTransferVerifyBResult {
    let status: Int32
    let receipt: CjguiInternalSelectionTransferReceipt
    let nativeCapsuleRetired: Bool
    init(status: Int32, receipt: CjguiInternalSelectionTransferReceipt, nativeCapsuleRetired!: Bool = false) {
        this.status = status
        this.receipt = receipt
        this.nativeCapsuleRetired = nativeCapsuleRetired
    }
}

struct InternalRendererActivationPrefixResult {
    let status: Int32
    let prefix: InternalRendererActivationPrefix
    init(status: Int32, prefix: InternalRendererActivationPrefix) {
        this.status = status
        this.prefix = prefix
    }
}

// ---- foreign func declarations (internal/unstable C ABI) ----
