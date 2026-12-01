package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

public let CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN: Int64 = 37

public let CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE: Int64 = 38

public let CJGUI_COMPOSABLE_UI_EVENT_POINTER_END: Int64 = 39

public let CJGUI_COMPOSABLE_UI_EVENT_POINTER_CANCEL: Int64 = 40

public let CJGUI_COMPOSABLE_UI_EVENT_HOVER_ENTER: Int64 = 43

public let CJGUI_COMPOSABLE_UI_EVENT_HOVER_LEAVE: Int64 = 44

public let CJGUI_COMPOSABLE_UI_EVENT_PRESS_BEGIN: Int64 = 45

public let CJGUI_COMPOSABLE_UI_EVENT_PRESS_END: Int64 = 46

public let CJGUI_COMPOSABLE_UI_EVENT_PRESS_CANCEL: Int64 = 47

/// The human-input kinds a self-drawn control reports, published so a
/// controller never has to hardcode them. They match the native bridge's
/// normalized event kinds: a press activation, an edited text projection, a
/// toggled boolean projection (whose `text` is the projected next value), a
/// scroll intent and a focus change. A generated editor kind maps to exactly
/// one of these through `CjguiGeneratedUiFieldSpec.changeEventKind()`.
public let CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE: Int64 = 27

public let CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED: Int64 = 28

public let CJGUI_COMPOSABLE_UI_EVENT_BOOLEAN_CHANGED: Int64 = 29

public let CJGUI_COMPOSABLE_UI_EVENT_SCROLL: Int64 = 30

public let CJGUI_COMPOSABLE_UI_EVENT_FOCUS: Int64 = 31

/// Platform-owned text selection/caret movement; updates view state only.
public let CJGUI_COMPOSABLE_UI_EVENT_SELECTION_CHANGED: Int64 = 33

/// A human text edit delivered as an edit delta instead of the whole value.
/// `selectionStart`/`selectionEnd` are the replaced UTF-16 range in the value
/// the event was projected from, and `text` is the inserted replacement
/// string. `CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED` (28) keeps its existing
/// "here is the resulting value" meaning, so current consumers are unaffected.
public let CJGUI_COMPOSABLE_UI_EVENT_TEXT_RANGE_CHANGED: Int64 = 51

/// Intent derived from one node in the most recently rendered scene. The
/// window refuses an event whose projection version or array target no longer
/// matches, so an external reorder/delete cannot retarget queued input.
/// AppKit keyboard modifier bits as delivered on pointer events. They are
/// public so controllers can implement ordinary Command/Shift click semantics
/// without a second input mechanism.
public let CJGUI_UI_MODIFIER_SHIFT: Int64 = 1 << 17

public let CJGUI_UI_MODIFIER_CONTROL: Int64 = 1 << 18

public let CJGUI_UI_MODIFIER_OPTION: Int64 = 1 << 19

public let CJGUI_UI_MODIFIER_COMMAND: Int64 = 1 << 20

public class CjguiComposableUiEvent {
    public let node: CjguiComposableUiLayoutNode
    public let eventKind: Int64
    public let text: String
    public let selectionStart: Int64
    public let selectionEnd: Int64
    public let projectionVersion: Int64
    public let pointerX: Int64
    public let pointerY: Int64
    /// Exact accepted window-content point for native pointer events. The
    /// integer pair above remains the compatibility projection.
    public let pointerVisualX: Float64
    public let pointerVisualY: Float64
    public let pointerTranslateX: Float64
    public let pointerTranslateY: Float64
    public let pointerGeometryAccepted: Bool
    /// Keyboard modifier flags of the pointer event (AppKit
    /// NSEventModifierFlag* bits): command = 1 << 20, shift = 1 << 17,
    /// option = 1 << 19, control = 1 << 18. Non-pointer intents carry 0.
    public let modifierFlags: Int64
    /// Provenance of one physical Up/Down input from the exact native pump
    /// result. Zero denotes synthetic or programmatic input.
    public let inputSessionGeneration: UInt64
    public let inputSequence: UInt64
    public let inputPreviousSequence: UInt64
    /// The decoded displacement, when a native wheel packet has one. Opting in changes who
    /// applies the displacement; every admitted consumer can inspect the original packet.
    public let wheelDelta: ?CjguiComposableUiWheelDelta
    /// One admitted wheel dispatch in this window. The observation uses the same event as the
    /// viewport step, so a consumer can avoid applying the same displacement a second time.
    public let wheelEventSerial: Int64
    public let frameworkScrollApplied: Bool
    public let scrollRequestedBefore: Int64
    public let scrollRequestedAfter: Int64
    public let scrollAcceptedBefore: Int64
    public let scrollAcceptedAfter: Int64
    public let sliderCaptureIntent: ?CjguiComposableUiSliderCaptureIntent
    public let installedSelectionInput: ?CjguiInstalledSelectionInput
    /// Immutable renderer-authenticated origin for command dispatches only.
    public let commandProof: ?CjguiComposableUiCommandDispatchProof
    public init(node: CjguiComposableUiLayoutNode, eventKind: Int64, text: String, selectionStart: Int64,
        selectionEnd: Int64, projectionVersion: Int64, pointerX!: Int64 = 0, pointerY!: Int64 = 0,
        pointerVisualX!: Float64 = 0.0, pointerVisualY!: Float64 = 0.0,
        pointerTranslateX!: Float64 = 0.0, pointerTranslateY!: Float64 = 0.0,
        pointerGeometryAccepted!: Bool = false,
        modifierFlags!: Int64 = 0, inputSessionGeneration!: UInt64 = 0u64,
        inputSequence!: UInt64 = 0u64, inputPreviousSequence!: UInt64 = 0u64,
        wheelDelta!: ?CjguiComposableUiWheelDelta = None,
        wheelEventSerial!: Int64 = 0, frameworkScrollApplied!: Bool = false,
        scrollRequestedBefore!: Int64 = 0, scrollRequestedAfter!: Int64 = 0,
        scrollAcceptedBefore!: Int64 = 0, scrollAcceptedAfter!: Int64 = 0,
        sliderCaptureIntent!: ?CjguiComposableUiSliderCaptureIntent = None,
        installedSelectionInput!: ?CjguiInstalledSelectionInput = None,
        commandProof!: ?CjguiComposableUiCommandDispatchProof = None) {
        this.node = node
        this.eventKind = eventKind
        this.text = text
        this.selectionStart = selectionStart
        this.selectionEnd = selectionEnd
        this.projectionVersion = projectionVersion
        this.pointerX = pointerX
        this.pointerY = pointerY
        this.pointerVisualX = pointerVisualX
        this.pointerVisualY = pointerVisualY
        this.pointerTranslateX = pointerTranslateX
        this.pointerTranslateY = pointerTranslateY
        this.pointerGeometryAccepted = pointerGeometryAccepted
        this.modifierFlags = modifierFlags
        this.inputSessionGeneration = inputSessionGeneration
        this.inputSequence = inputSequence
        this.inputPreviousSequence = inputPreviousSequence
        this.wheelDelta = wheelDelta
        this.wheelEventSerial = wheelEventSerial
        this.frameworkScrollApplied = frameworkScrollApplied
        this.scrollRequestedBefore = scrollRequestedBefore
        this.scrollRequestedAfter = scrollRequestedAfter
        this.scrollAcceptedBefore = scrollAcceptedBefore
        this.scrollAcceptedAfter = scrollAcceptedAfter
        this.sliderCaptureIntent = sliderCaptureIntent
        this.installedSelectionInput = installedSelectionInput
        this.commandProof = commandProof
    }
}

public class CjguiComposableUiDispatchResult {
    public let didApply: Bool
    public let shouldClose: Bool
    /// Exact result returned by the single owner CAS, when this dispatch is
    /// a transfer. Legacy controllers may leave it unavailable.
    public let transferResult: ?CjguiSharedOperationTransferResult
    public init(didApply: Bool, shouldClose!: Bool = false,
        transferResult!: ?CjguiSharedOperationTransferResult = None) {
        this.didApply = didApply
        this.shouldClose = shouldClose
        this.transferResult = transferResult
    }
}

/// Experimental consumer boundary. Business state, field validation,
/// authorization and external operations remain with the application domain;
/// this controller only supplies a projection and routes a stable UI intent.
public interface CjguiComposableUiController {
    /// Monotonically advance for every renderer-visible declaration change:
    /// content, hierarchy, style, resource identity and local UI state. It is
    /// a cheap invalidation hint, not a business-content version. `refresh()`
    /// remains an explicit conservative rebuild for compatibility.
    func uiSceneVersion(): Int64
    func buildUi(): CjguiComposableUiNode
    func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult
    /// A queued intent no longer identifies a live rendered target. The
    /// consumer must surface this to the human rather than silently dropping
    /// keystrokes after an external delete/reorder.
    func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult
    func requestWindowClose(): CjguiComposableUiDispatchResult
}

/// Optional close-decision lifecycle. A retained permission is finalized only
/// after this window's native logical close has committed.
/// Invoked after the native close commits and this window is logically closed.
/// An exception is reported by name; it does not prevent remaining retirement.
public interface CjguiComposableUiWindowCloseLifecycle {
    func windowCloseDidCommit(): Unit
}

/// Optional window-scoped background declaration. A generated controller
/// returns its staged root request here; the window reads it only inside the
/// same candidate refresh that stages the scene. It is never a node paint
/// property and does not grant native access to a generated description.
public interface CjguiComposableUiWindowBackgroundProvider {
    func candidateWindowBackground(): String
}

/// An owner may resolve command availability when its state has advanced
/// beyond the accepted scene. Return None for commands governed entirely by
/// the accepted declaration. Implementations must verify that `target` still
/// names the same owner and action; this does not retarget a captured input.
public interface CjguiComposableUiCurrentCommandAvailabilityProvider {
    func currentCommandAvailability(commandId: String, target: CjguiComposableUiLayoutNode): ?Bool
}

/// Optional public transaction boundary for a controller that owns keyed
/// component identities and semantic command declarations. The window calls
/// it around one ordinary build/layout/native-present cycle. Implementers keep
/// domain state outside this API: it carries only candidate component identity
/// and command declarations, never native handles or application callbacks.
public interface CjguiComposableUiSceneRefreshParticipant {
    func beginSceneRefresh(): Bool
    func prepareSceneRefresh(): Bool
    func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand>
    /// Optional basis for static ordinary scroll content: (viewport node,
    /// revision of all child layout and declaration inputs). Empty opts out.
    /// Viewport bounds, clip chain, resource generation and publication remain
    /// owned and checked by the layout/refresh transaction.
    func candidateScrollContentLayout(): ?(Int64, Int64) { return None }
    func commitSceneRefresh(): Unit
    func rollbackSceneRefresh(): Unit
    /// Additive reason transport. Existing participants retain their original
    /// no-argument rollback implementation and are invoked exactly once.
    func rollbackSceneRefresh(reason: String): Unit {
        rollbackSceneRefresh()
    }
    /// Releases view-owned resources when the window is disposed (a normal close
    /// or a startup/native failure). The default does nothing, so existing
    /// participants keep working; a participant that holds references into a
    /// SHARED catalog releases exactly its own holds here, and the release must
    /// be idempotent because dispose can run more than once for one window.
    func disposeSceneRefreshResources(): Unit {
    }
}

// One admitted physical press owns one bounded, revocable activation. Its
// original projection and precise points remain untouched; only a continuous
// accepted binding can carry the terminal across a paint-only scene advance.
class CjguiComposableUiPressLease {
    let sequence: UInt64
    let node: CjguiComposableUiLayoutNode
    let bindingEpoch: UInt64
    let geometry: CjguiComposableUiVisualGeometry
    let viewport: CjguiComposableUiRect
    let modalLayerId: String
    let downX: Float64
    let downY: Float64
    var valid: Bool = true
    var ended: Bool = false
    var endX: Float64 = 0.0
    var endY: Float64 = 0.0
    init(sequence: UInt64, node: CjguiComposableUiLayoutNode, bindingEpoch: UInt64,
        geometry: CjguiComposableUiVisualGeometry, viewport: CjguiComposableUiRect,
        modalLayerId: String, downX: Float64, downY: Float64) {
        this.sequence = sequence
        this.node = node
        this.bindingEpoch = bindingEpoch
        this.geometry = geometry
        this.viewport = viewport
        this.modalLayerId = modalLayerId
        this.downX = downX
        this.downY = downY
    }
}
