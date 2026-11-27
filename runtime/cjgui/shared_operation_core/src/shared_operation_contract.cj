package cjgui_shared_operation_core

import std.collection.*
import std.sync.*
import std.time.*

/// Experimental public value carried by a resource field or action argument.
/// This stage intentionally supports only the concrete value kinds consumed by
/// the list and backup-rule examples. It is not a reflection or schema system.
public class CjguiSharedOperationValue {
    public let valueType: String
    public let stringValue: String
    public let integerValue: Int64
    public let booleanValue: Bool

    private init(valueType: String, stringValue: String, integerValue: Int64, booleanValue: Bool) {
        this.valueType = valueType
        this.stringValue = stringValue
        this.integerValue = integerValue
        this.booleanValue = booleanValue
    }

    public static func string(value: String): CjguiSharedOperationValue {
        return CjguiSharedOperationValue("STRING", value, 0, false)
    }

    public static func integer(value: Int64): CjguiSharedOperationValue {
        return CjguiSharedOperationValue("INTEGER", "", value, false)
    }

    public static func boolean(value: Bool): CjguiSharedOperationValue {
        return CjguiSharedOperationValue("BOOLEAN", "", 0, value)
    }

    /// Canonical single-line text form of this value. Every projection that has
    /// to publish a value as text (field readback, external queries, logs) uses
    /// this one definition instead of each consumer inventing its own encoding:
    /// STRING keeps its text, INTEGER its decimal form, BOOLEAN "true"/"false".
    /// Without it a boolean field published `stringValue` and an external reader
    /// saw an empty value even though the business value was set.
    public func displayText(): String {
        if (valueType == "BOOLEAN") {
            return if (booleanValue) {
                "true"
            } else {
                "false"
            }
        }
        if (valueType == "INTEGER") {
            return "${integerValue}"
        }
        return stringValue
    }

    /// A bounded, transport-decoded list of original-version text ranges.
    /// Only action parameters may use this type; resource projections remain
    /// the three ordinary scalar kinds above.
    public static func textReplacements(value: String): CjguiSharedOperationValue {
        return CjguiSharedOperationValue("TEXT_REPLACEMENTS", value, 0, false)
    }
}

/// Experimental immutable named field projected from application-owned truth.
public class CjguiSharedOperationField {
    public let name: String
    public let value: CjguiSharedOperationValue

    public init(name: String, value: CjguiSharedOperationValue) {
        this.name = name
        this.value = value
    }
}

/// Experimental immutable resource projection. The application owns field
/// truth and keeps resource IDs stable across human and external operations.
public class CjguiSharedOperationResource {
    public let id: Int64
    public let name: String
    public let fields: ArrayList<CjguiSharedOperationField>

    public init(id: Int64, name: String, fields: ArrayList<CjguiSharedOperationField>) {
        this.id = id
        this.name = name
        this.fields = ArrayList<CjguiSharedOperationField>(fields)
    }
}

/// Experimental read-only semantic edge from the consumer's actual component
/// binding. Identifiers are local names, not another writable object graph:
/// resource fields and actions remain owned by the application domain.
public class CjguiSharedOperationRelation {
    public let sourceKind: String
    public let sourceId: String
    public let relation: String
    public let targetKind: String
    public let targetId: String
    /// Resource identities whose visibility is required for this edge. Empty
    /// means the edge has no resource-specific disclosure requirement.
    private let relatedResourceIds: ArrayList<Int64>

    public init(
        sourceKind: String,
        sourceId: String,
        relation: String,
        targetKind: String,
        targetId: String,
        resourceIds!: ArrayList<Int64> = ArrayList<Int64>()
    ) {
        this.sourceKind = sourceKind; this.sourceId = sourceId; this.relation = relation
        this.targetKind = targetKind; this.targetId = targetId
        this.relatedResourceIds = uniqueResourceIds(resourceIds)
    }

    public func resourceIds(): ArrayList<Int64> {
        return ArrayList<Int64>(relatedResourceIds)
    }
}

/// One stable component identity from a live window snapshot. The node ID is
/// the native event target; the semantic ID names the corresponding context
/// relationship. Resource scopes are used for both authorization and targets.
public class CjguiSharedOperationWindowNode {
    public let nodeId: Int64
    public let semanticId: String
    public let nodeKind: String
    private let relatedResourceIds: ArrayList<Int64>

    public init(nodeId: Int64, semanticId: String, nodeKind: String, resourceIds: ArrayList<Int64>) {
        this.nodeId = nodeId
        this.semanticId = semanticId
        this.nodeKind = nodeKind
        this.relatedResourceIds = uniqueResourceIds(resourceIds)
    }

    public func resourceIds(): ArrayList<Int64> {
        return ArrayList<Int64>(relatedResourceIds)
    }
}

/// Direct read-only declaration of a field value shown by a live component.
/// It deliberately carries resource, field, state role and value source as
/// individual fields so an external consumer never has to parse a composed
/// relation target such as `resource42_field_draft`. This is presentation
/// context only; application-owned resource fields remain the durable truth.
public class CjguiSharedOperationWindowFieldValue {
    public let nodeSemanticId: String
    public let resourceId: Int64
    public let fieldId: String
    public let displayValueRole: String
    public let valueSource: String
    public let value: CjguiSharedOperationValue

    public init(
        nodeSemanticId: String,
        resourceId: Int64,
        fieldId: String,
        displayValueRole: String,
        valueSource: String,
        value: CjguiSharedOperationValue
    ) {
        this.nodeSemanticId = nodeSemanticId; this.resourceId = resourceId; this.fieldId = fieldId
        this.displayValueRole = displayValueRole; this.valueSource = valueSource; this.value = value
    }
}

/// Optional read-only state supplied by a live window. It is deliberately
/// separate from application context truth: a headless domain never invents a
/// visible window, and the platform may honestly report presentation as
/// unavailable while it has accepted a scene submission.
public class CjguiSharedOperationWindowProjection {
    public let isActive: Bool
    public let sceneVersion: Int64
    public let nativeSubmissionVersion: Int64
    public let presentationState: String
    /// Opaque Cangjie-owned lifecycle label, never a renderer capability or
    /// native pointer. It distinguishes a closed/reopened window projection.
    public let sessionIdentity: String
    /// The last scene whose complete native staging was accepted. A scene can
    /// be accepted before the platform gives any human-visible presentation
    /// guarantee, which remains `presentationState = unavailable` on macOS.
    public let acceptedSceneVersion: Int64
    /// Scene and Metal frame identities describe different facts: the latter
    /// increments per native submission and is not a business/domain version.
    public let submittedSceneVersion: Int64
    public let submittedFrameIndex: Int64
    /// -1 means no asynchronous Metal completion has been observed; it must
    /// not be treated as a failed frame or a claim that a human saw pixels.
    public let observedMetalCompletionFrameIndex: Int64
    /// -1 means no submitted command buffer has reported a terminal failure.
    /// This is a native diagnostic, never a domain or presentation result.
    public let observedMetalFailureFrameIndex: Int64
    /// -1 means Metal did not provide usable start/end timestamps for the
    /// observed completion.  Non-negative values are microseconds only.
    public let observedMetalGpuDurationMicros: Int64
    /// Last scene version reached from the self-drawn AppKit overlay's actual
    /// drawRect. It is deliberately distinct from a Metal submission.
    public let overlayDrawnSceneVersion: Int64
    /// `none` or a safe, machine-readable reason. Reading it never causes a
    /// refresh attempt; callers may request an explicit retry through the
    /// window owner.
    public let pendingRefreshReason: String
    public let lastNativeFailure: String
    /// Work counters are session-local diagnostics, not durability evidence.
    public let buildPassCount: Int64
    public let layoutPassCount: Int64
    public let nativeSubmissionCount: Int64
    /// Per-most-recent projection diagnostics in monotonic milliseconds.
    /// They are neither domain truth nor a claim of human-visible latency.
    public let lastBuildElapsedMs: Int64
    public let lastLayoutElapsedMs: Int64
    public let lastNativeMeasurementElapsedMs: Int64
    public let lastNativeStageAndSubmitElapsedMs: Int64
    public let lastNativeMeasurementCallCount: Int64
    /// Derived layout-cache facts for the most recently accepted candidate.
    /// They describe Cangjie revalidation/replay work, never business state,
    /// native presentation, or physical pixel visibility.
    public let layoutReuseHitCount: Int64
    public let layoutReuseMissCount: Int64
    public let layoutReuseRevalidationNodeCount: Int64
    public let layoutReuseReplayedNodeCount: Int64
    public let layoutReuseEntryCount: Int64
    public let focusedControlId: String
    public let selectionStart: Int64
    public let selectionEnd: Int64
    /// Selection offsets only have a meaning for a focused text control.
    /// Other controls may receive focus but must not be serialized as though
    /// they held a text range left over from a previous input field.
    public let hasTextSelection: Bool
    /// Logical collection metadata is intentionally distinct from rendered
    /// nodes. It lets an authorized peer understand which small window range
    /// is materialized without pretending off-screen items are visible.
    public let collections: ArrayList<CjguiSharedOperationWindowCollection>
    public let relations: ArrayList<CjguiSharedOperationRelation>
    public let nodes: ArrayList<CjguiSharedOperationWindowNode>
    public let fieldValues: ArrayList<CjguiSharedOperationWindowFieldValue>

    public init(
        isActive: Bool,
        sceneVersion: Int64,
        nativeSubmissionVersion: Int64,
        presentationState: String,
        focusedControlId: String,
        selectionStart: Int64,
        selectionEnd: Int64,
        relations: ArrayList<CjguiSharedOperationRelation>,
        nodes!: ArrayList<CjguiSharedOperationWindowNode> = ArrayList<CjguiSharedOperationWindowNode>(),
        fieldValues!: ArrayList<CjguiSharedOperationWindowFieldValue> = ArrayList<CjguiSharedOperationWindowFieldValue>(),
        collections!: ArrayList<CjguiSharedOperationWindowCollection> = ArrayList<CjguiSharedOperationWindowCollection>(),
        hasTextSelection!: Bool = false,
        sessionIdentity!: String = "unavailable",
        acceptedSceneVersion!: Int64 = 0,
        submittedSceneVersion!: Int64 = -1,
        submittedFrameIndex!: Int64 = -1,
        observedMetalCompletionFrameIndex!: Int64 = -1,
        observedMetalFailureFrameIndex!: Int64 = -1,
        observedMetalGpuDurationMicros!: Int64 = -1,
        overlayDrawnSceneVersion!: Int64 = -1,
        pendingRefreshReason!: String = "none",
        lastNativeFailure!: String = "none",
        buildPassCount!: Int64 = 0,
        layoutPassCount!: Int64 = 0,
        nativeSubmissionCount!: Int64 = 0,
        lastBuildElapsedMs!: Int64 = 0,
        lastLayoutElapsedMs!: Int64 = 0,
        lastNativeMeasurementElapsedMs!: Int64 = 0,
        lastNativeStageAndSubmitElapsedMs!: Int64 = 0,
        lastNativeMeasurementCallCount!: Int64 = 0,
        layoutReuseHitCount!: Int64 = 0,
        layoutReuseMissCount!: Int64 = 0,
        layoutReuseRevalidationNodeCount!: Int64 = 0,
        layoutReuseReplayedNodeCount!: Int64 = 0,
        layoutReuseEntryCount!: Int64 = 0
    ) {
        this.isActive = isActive
        this.sceneVersion = sceneVersion
        this.nativeSubmissionVersion = nativeSubmissionVersion
        this.presentationState = presentationState
        this.sessionIdentity = sessionIdentity
        this.acceptedSceneVersion = acceptedSceneVersion
        this.submittedSceneVersion = submittedSceneVersion
        this.submittedFrameIndex = submittedFrameIndex
        this.observedMetalCompletionFrameIndex = observedMetalCompletionFrameIndex
        this.observedMetalFailureFrameIndex = observedMetalFailureFrameIndex
        this.observedMetalGpuDurationMicros = observedMetalGpuDurationMicros
        this.overlayDrawnSceneVersion = overlayDrawnSceneVersion
        this.pendingRefreshReason = pendingRefreshReason
        this.lastNativeFailure = lastNativeFailure
        this.buildPassCount = buildPassCount
        this.layoutPassCount = layoutPassCount
        this.nativeSubmissionCount = nativeSubmissionCount
        this.lastBuildElapsedMs = lastBuildElapsedMs
        this.lastLayoutElapsedMs = lastLayoutElapsedMs
        this.lastNativeMeasurementElapsedMs = lastNativeMeasurementElapsedMs
        this.lastNativeStageAndSubmitElapsedMs = lastNativeStageAndSubmitElapsedMs
        this.lastNativeMeasurementCallCount = lastNativeMeasurementCallCount
        this.layoutReuseHitCount = layoutReuseHitCount
        this.layoutReuseMissCount = layoutReuseMissCount
        this.layoutReuseRevalidationNodeCount = layoutReuseRevalidationNodeCount
        this.layoutReuseReplayedNodeCount = layoutReuseReplayedNodeCount
        this.layoutReuseEntryCount = layoutReuseEntryCount
        this.focusedControlId = focusedControlId
        this.selectionStart = selectionStart
        this.selectionEnd = selectionEnd
        this.hasTextSelection = hasTextSelection
        this.collections = ArrayList<CjguiSharedOperationWindowCollection>(collections)
        this.relations = ArrayList<CjguiSharedOperationRelation>(relations)
        this.nodes = ArrayList<CjguiSharedOperationWindowNode>(nodes)
        this.fieldValues = ArrayList<CjguiSharedOperationWindowFieldValue>(fieldValues)
    }

    public static func inactive(): CjguiSharedOperationWindowProjection {
        return CjguiSharedOperationWindowProjection(
            false,
            0,
            -1,
            "unavailable",
            "",
            0,
            0,
            ArrayList<CjguiSharedOperationRelation>()
        )
    }
}

/// Read-only metadata for one virtual collection in a live window projection.
/// Keys describe domain-owned logical items; only `[materializedStart,
/// materializedEnd)` is represented by `WINDOW_NODE` entries in this frame.
public class CjguiSharedOperationWindowCollection {
    public let semanticId: String
    public let totalCount: Int64
    public let materializedStart: Int64
    public let materializedEnd: Int64
    public let selectedKey: String
    public let focusedKey: String
    public init(semanticId: String, totalCount: Int64, materializedStart: Int64,
        materializedEnd: Int64, selectedKey: String, focusedKey: String) {
        this.semanticId = semanticId
        this.totalCount = if (totalCount > 0) { totalCount } else { 0 }
        this.materializedStart = if (materializedStart > 0) { materializedStart } else { 0 }
        this.materializedEnd = if (materializedEnd < this.materializedStart) { this.materializedStart }
            else if (materializedEnd > this.totalCount) { this.totalCount } else { materializedEnd }
        this.selectedKey = selectedKey; this.focusedKey = focusedKey
    }
}

/// Optional capability deliberately owned by a live UI consumer rather than a
/// business domain. The connection only reads it while serializing context.
public interface CjguiSharedOperationWindowProjectionProvider {
    func windowProjection(): CjguiSharedOperationWindowProjection
}

/// Optional read-only catalog for an application that owns more than one
/// live window. Targets are opaque, token-safe identities supplied by that
/// application; they neither name a domain resource nor grant a mutation.
/// Returning `None` is the precise closed/unknown-target result. A consumer
/// must not substitute another currently live window for that target.
public interface CjguiSharedOperationWindowProjectionTargetProvider {
    func windowProjectionTargets(): ArrayList<String>
    func windowProjectionForTarget(target: String): ?CjguiSharedOperationWindowProjection
}

/// Optional additive facet for an application that owns multiple live
/// generated-UI targets. A target is an opaque application token; transport
/// never substitutes the foreground/last-selected target. Legacy single-target
/// providers remain valid and use the existing targetless entry points.
public interface CjguiSharedOperationTargetedGeneratedUiProvider {
    /// One `TARGET <token> <logical-name> <window> <region>` line per live
    /// binding. Empty means no live target (not an empty success catalog).
    func uiTargetsPayload(): String
    func targetedCapabilitiesPayload(target: String): String
    func targetedStructurePayload(target: String): String
    func targetedSubmitStructure(target: String, candidatePayload: String,
        expectedVersion: Int64): CjguiSharedOperationGeneratedUiSubmit
    func targetedCandidateTicketPayload(target: String, token: Int64): String
    /// Resolve ONE live target to its complete generated-UI provider. When the
    /// application supplies this facet, the transport forwards fields,
    /// instances, snapshots, changes, sections and UI-document history through
    /// the SAME provider implementation that renders and settles the target's
    /// scene; the application must not answer those operations with a second
    /// protocol. None means the target is unknown or already retired.
    func targetedResolve(target: String): ?CjguiSharedOperationGeneratedUiProvider { None }
}

/// Application-owned generated-UI structure provider. The payload encoding is
/// chosen by the application/framework pair; the connection bounds and
/// forwards it, and never interprets structure or business state itself.
/// Fields, drafts and actions stay with the application's own owner.
public interface CjguiSharedOperationGeneratedUiProvider {
    /// Optional document-history facet on the same generated-UI connection.
    /// Empty payload is UNKNOWN/unsupported on an older provider, not enabled.
    func uiDocumentHistoryPayload(): String { return "" }
    func submitUiDocumentHistory(action: String, expectedVersion: Int64, expectedDigest: String,
        surfaceIdentity: Int64, historyEpoch: Int64): CjguiSharedOperationGeneratedUiSubmit {
        let current = acceptedStructureVersion()
        return CjguiSharedOperationGeneratedUiSubmit(false, "ui_document_history_unavailable", "", current, current)
    }
    /// Typed capability description (components, properties, actions, fields
    /// and the size bounds) that an external client can query.
    func capabilitiesPayload(): String
    /// Live field projections (draft, applied value, validation, focus and
    /// selection) for the fields the application registered. The same shared
    /// field descriptor/projection feeds the handwritten form, the generated
    /// region and this external read.
    func fieldsPayload(): String
    /// The SAME projection for ONE accepted composite instance. Every value
    /// must come from that instance's single owner snapshot; empty means the
    /// provider publishes no per-instance feedback (legacy single owner).
    func fieldsPayload(instanceKey: String): String {
        let _ = instanceKey
        return ""
    }
    /// Experimental. A provider with rebindable instances should check this
    /// authorized owner against the accepted binding while reading its fields.
    func fieldsPayload(instanceKey: String, authorizedOwner!: Int64): String {
        let _ = authorizedOwner
        return fieldsPayload(instanceKey)
    }
    /// The same projection addressed by the instance's accepted owner id.
    func fieldsPayloadForOwner(ownerResourceId: Int64): String {
        let _ = ownerResourceId
        return ""
    }
    /// Experimental. Opaque field payload and whether multiple distinct
    /// accepted instance keys match this owner, resolved in one provider read.
    func readFieldsForOwner(ownerResourceId: Int64): (String, Bool) {
        return (fieldsPayloadForOwner(ownerResourceId), false)
    }
    /// Accepted owner target bound to one instance key, or -1 when unknown.
    /// The transport uses it only to authorize a per-instance read.
    func instanceOwnerResourceId(instanceKey: String): Int64 {
        let _ = instanceKey
        return -1
    }
    /// The currently accepted structure, with its structure version.
    func acceptedStructurePayload(): String
    /// Version of the currently accepted structure (0 when none accepted yet).
    func acceptedStructureVersion(): Int64
    /// Validates and expands a candidate. The previous accepted structure and
    /// its interaction routing stay in place on any rejection.
    func submitStructure(candidatePayload: String, expectedVersion: Int64): CjguiSharedOperationGeneratedUiSubmit
    /// Version a received candidate would install once the scene accepts it
    /// (0 when no candidate is pending). An external reader can therefore see
    /// "candidate received" without mistaking it for "already displayed".
    func candidateStructureVersion(): Int64 {
        return 0
    }
    /// Scene state of the last candidate: "scene_accepted", "scene_pending",
    /// "scene_rejected:<reason>", or "" before any candidate.
    func sceneState(): String {
        return ""
    }
    /// Accepted generated instances an external caller can address by their
    /// DECLARED key, one `INSTANCE ...` line each (the client's
    /// `generated-instances` parser). It answers "which accepted component is
    /// this key, and where is it" without exposing a native handle. Default: no
    /// instances, so a provider without a window scene keeps working.
    func acceptedInstancesPayload(): String {
        return ""
    }
    /// Compact terminal read for ONE submission attempt, addressed by the token
    /// the submit reply reported. The default answers an empty payload, which
    /// the transport reports as an unknown ticket rather than as a state.
    func candidateTicketPayload(token: Int64): String {
        return ""
    }
    /// ONE atomic generated-UI snapshot: stream identity/cursor, the separated
    /// owner and scene facts, and the fields/structure/instances sampled in this
    /// same provider call. The default is empty (no observation seam), so a
    /// provider that has not opted in keeps working.
    func snapshotPayload(): String {
        return ""
    }
    /// Bounded change read at one (streamEpoch, cursor): categories only, no
    /// tree/fields/geometry. `RESYNC_REQUIRED` asks for a fresh snapshot when
    /// the increment cannot be proven continuous.
    func changesPayload(streamEpoch: Int64, cursor: Int64): String {
        return ""
    }
    /// ONE section of the snapshot, read ONLY when the tracker still reports
    /// `expectedCursor`; otherwise it answers `SNAPSHOT_REVISION_CHANGED 1`
    /// with no section content, so a caller can never stitch an unguarded
    /// section response into an older snapshot. Default: no seam.
    func sectionPayload(section: String, expectedCursor: Int64): String {
        return ""
    }
}

/// Test-only observer for the exact moment a public request becomes READY for
/// the owner (it has entered the ready queue, before any owner code runs).
///
/// It carries no capability and adds no protocol surface: it exists so a bounded
/// latency probe can time the real ready-queue entry with the same monotonic
/// clock as the owner commit and the window submission, instead of inferring a
/// boundary from queue counters or from the client's own send time. The callback
/// runs on the transport worker thread and must only record bounded data.
public interface CjguiSharedOperationReadyRequestObserver {
    func readyRequestQueued(sequence: Int64, at: MonoTime): Unit
}

/// Selection provider for a tree/collection surface. The window's own
/// selection object stays the only owner; this interface exposes a snapshot
/// and routes external selection/expansion commands through the same handler
/// the human input path uses, verifying the selection version.
public interface CjguiSharedOperationTreeSelectionProvider {
    /// Keys, focus, anchor and selection/projection versions.
    func selectionPayload(): String
    /// Applies one selection/expansion command (replace, toggle, range,
    /// select-all, clear, expand, collapse) at an exact selection version.
    func applySelection(command: String, key: String,
                         expectedSelectionVersion: Int64): CjguiSharedOperationTreeSelectionResult
}

public class CjguiSharedOperationTreeSelectionResult {
    public let applied: Bool
    public let reason: String
    public let selectionVersion: Int64

    public init(applied: Bool, reason: String, selectionVersion: Int64) {
        this.applied = applied
        this.reason = reason
        this.selectionVersion = selectionVersion
    }
}

/// One structure-submission outcome. Candidate acceptance is reported
/// separately from business/scene effects.
public class CjguiSharedOperationGeneratedUiSubmit {
    public let accepted: Bool
    public let reason: String
    public let path: String
    public let versionBefore: Int64
    public let versionAfter: Int64
    /// True only when the candidate passed validation and was received. The
    /// scene may still be pending; `sceneAccepted` distinguishes the two.
    public let candidateAccepted: Bool
    /// True when the window had already accepted the scene that contains this
    /// structure. A freshly submitted candidate is normally still pending.
    public let sceneAccepted: Bool
    public let candidateVersion: Int64
    /// Token of THIS attempt, allocated by the structure holder before the
    /// candidate was decoded. A caller polls the token to learn what happened to
    /// its own submission; `candidateVersion` alone cannot distinguish two
    /// submitters that share a base version.
    public let candidateToken: Int64
    /// Receipt string that belongs to `candidateToken`.
    public let receipt: String

    public init(accepted: Bool, reason: String, path: String, versionBefore: Int64, versionAfter: Int64,
                sceneAccepted!: Bool = false, candidateVersion!: Int64 = 0,
                candidateToken!: Int64 = 0, receipt!: String = "") {
        this.accepted = accepted
        this.reason = reason
        this.path = path
        this.versionBefore = versionBefore
        this.versionAfter = versionAfter
        this.candidateAccepted = accepted
        this.sceneAccepted = sceneAccepted
        this.candidateVersion = candidateVersion
        this.candidateToken = candidateToken
        this.receipt = receipt
    }
}

/// Narrow, read-only facts from a live window.  The progress endpoint exposes
/// only lifecycle/scene/frame facts; its separately authorized interaction
/// endpoint may expose focus, selection coordinates and the top active layer.
/// Neither endpoint carries a component tree, field values, resource IDs,
/// collection positions, or text content. Their identities remain independent
/// from domain-content versions.
/// Focus facts a window interaction projection may carry. `valid` means the
/// projection holds a LIVE accepted control identity; `unfocused` means the
/// window is active with nothing focused; `unknown` means a focus existed but its
/// accepted identity can no longer be confirmed, so NO stale control id may be
/// published with it.
public let CJGUI_WINDOW_FOCUS_STATE_VALID = "valid"
public let CJGUI_WINDOW_FOCUS_STATE_UNFOCUSED = "unfocused"
public let CJGUI_WINDOW_FOCUS_STATE_UNKNOWN = "unknown"

/// One read-only platform geometry sample. `current` values are the window's
/// latest observed bounds/scale; `submitted` values belong to one committed
/// frame and deliberately remain old after a failed redraw.
public class CjguiSharedOperationWindowGeometry {
    public let state: String
    public let pointUnit: String
    public let currentWidthPoints: Float64
    public let currentHeightPoints: Float64
    public let currentBackingScale: Float64
    public let currentDrawableWidthPixels: Int64
    public let currentDrawableHeightPixels: Int64
    public let currentRevision: Int64
    public let submittedState: String
    public let submittedWidthPoints: Float64
    public let submittedHeightPoints: Float64
    public let submittedBackingScale: Float64
    public let submittedDrawableWidthPixels: Int64
    public let submittedDrawableHeightPixels: Int64
    public let submittedRevision: Int64
    public let submittedSceneVersion: Int64
    public let submittedFrameIndex: Int64

    public init(state: String, currentWidthPoints: Float64, currentHeightPoints: Float64,
        currentBackingScale: Float64, currentDrawableWidthPixels: Int64,
        currentDrawableHeightPixels: Int64, currentRevision: Int64,
        submittedState: String, submittedWidthPoints: Float64, submittedHeightPoints: Float64,
        submittedBackingScale: Float64, submittedDrawableWidthPixels: Int64,
        submittedDrawableHeightPixels: Int64, submittedRevision: Int64,
        submittedSceneVersion: Int64, submittedFrameIndex: Int64) {
        this.state = state; this.pointUnit = "window_point"
        this.currentWidthPoints = currentWidthPoints; this.currentHeightPoints = currentHeightPoints
        this.currentBackingScale = currentBackingScale
        this.currentDrawableWidthPixels = currentDrawableWidthPixels
        this.currentDrawableHeightPixels = currentDrawableHeightPixels
        this.currentRevision = currentRevision; this.submittedState = submittedState
        this.submittedWidthPoints = submittedWidthPoints
        this.submittedHeightPoints = submittedHeightPoints
        this.submittedBackingScale = submittedBackingScale
        this.submittedDrawableWidthPixels = submittedDrawableWidthPixels
        this.submittedDrawableHeightPixels = submittedDrawableHeightPixels
        this.submittedRevision = submittedRevision
        this.submittedSceneVersion = submittedSceneVersion
        this.submittedFrameIndex = submittedFrameIndex
    }

    public static func unavailable(): CjguiSharedOperationWindowGeometry {
        return CjguiSharedOperationWindowGeometry("unavailable", 0.0, 0.0, 0.0, 0, 0, -1,
            "none", 0.0, 0.0, 0.0, 0, 0, -1, -1, -1)
    }
}

/// Bounded scalar work from the real window refresh path. `-1` means the
/// observation is disabled or unavailable; it never carries scene content.
public class CjguiSharedOperationWindowWorkload {
    public let status: String
    public let sceneVersion: Int64
    public let nodeWrites: Int64
    public let nodeClones: Int64
    public let nodeAllocations: Int64
    public let textLayoutPreparations: Int64
    public let imageDecodeStarts: Int64
    public let reusableResourceBytes: Int64
    /// "none" means no observed attempt. "accepted" published the result and
    /// "unchanged" found no change to publish. "rejected" records a refusal
    /// and "cancelled" records an attempt retired before acceptance.
    public let lastAttemptResult: String
    public let lastAttemptNodeWrites: Int64
    public let lastAttemptNodeClones: Int64
    public let lastAttemptNodeAllocations: Int64
    public let lastAttemptTextLayoutPreparations: Int64
    public let lastAttemptImageDecodeStarts: Int64

    public init(status: String, sceneVersion: Int64, nodeWrites: Int64, nodeClones: Int64,
        nodeAllocations: Int64, textLayoutPreparations: Int64, imageDecodeStarts: Int64,
        reusableResourceBytes: Int64, lastAttemptResult: String, lastAttemptNodeWrites: Int64,
        lastAttemptNodeClones: Int64, lastAttemptNodeAllocations: Int64,
        lastAttemptTextLayoutPreparations: Int64, lastAttemptImageDecodeStarts: Int64) {
        this.status = status; this.sceneVersion = sceneVersion
        this.nodeWrites = nodeWrites; this.nodeClones = nodeClones; this.nodeAllocations = nodeAllocations
        this.textLayoutPreparations = textLayoutPreparations; this.imageDecodeStarts = imageDecodeStarts
        this.reusableResourceBytes = reusableResourceBytes; this.lastAttemptResult = lastAttemptResult
        this.lastAttemptNodeWrites = lastAttemptNodeWrites; this.lastAttemptNodeClones = lastAttemptNodeClones
        this.lastAttemptNodeAllocations = lastAttemptNodeAllocations
        this.lastAttemptTextLayoutPreparations = lastAttemptTextLayoutPreparations
        this.lastAttemptImageDecodeStarts = lastAttemptImageDecodeStarts
    }

    public static func disabled(): CjguiSharedOperationWindowWorkload {
        return CjguiSharedOperationWindowWorkload("disabled", -1, -1, -1, -1, -1, -1, -1,
            "none", -1, -1, -1, -1, -1)
    }

    func hasKnownLastAttemptResult(): Bool {
        return lastAttemptResult == "none" || lastAttemptResult == "accepted" ||
            lastAttemptResult == "rejected" || lastAttemptResult == "unchanged" ||
            lastAttemptResult == "cancelled"
    }

    public func factsPayload(): String {
        return "WINDOW_WORKLOAD_STATUS ${status}\n" +
            "WINDOW_WORKLOAD_SCENE_VERSION ${sceneVersion}\n" +
            "WINDOW_WORKLOAD_NODE_WRITES ${nodeWrites}\n" +
            "WINDOW_WORKLOAD_NODE_CLONES ${nodeClones}\n" +
            "WINDOW_WORKLOAD_NODE_ALLOCATIONS ${nodeAllocations}\n" +
            "WINDOW_WORKLOAD_TEXT_LAYOUT_PREPARATIONS ${textLayoutPreparations}\n" +
            "WINDOW_WORKLOAD_IMAGE_DECODE_STARTS ${imageDecodeStarts}\n" +
            "WINDOW_WORKLOAD_REUSABLE_RESOURCE_BYTES ${reusableResourceBytes}\n" +
            "WINDOW_WORKLOAD_LAST_ATTEMPT_RESULT ${lastAttemptResult}\n" +
            "WINDOW_WORKLOAD_LAST_ATTEMPT_NODE_WRITES ${lastAttemptNodeWrites}\n" +
            "WINDOW_WORKLOAD_LAST_ATTEMPT_NODE_CLONES ${lastAttemptNodeClones}\n" +
            "WINDOW_WORKLOAD_LAST_ATTEMPT_NODE_ALLOCATIONS ${lastAttemptNodeAllocations}\n" +
            "WINDOW_WORKLOAD_LAST_ATTEMPT_TEXT_LAYOUT_PREPARATIONS ${lastAttemptTextLayoutPreparations}\n" +
            "WINDOW_WORKLOAD_LAST_ATTEMPT_IMAGE_DECODE_STARTS ${lastAttemptImageDecodeStarts}"
    }
}

public class CjguiSharedOperationWindowProgress {
    public let isActive: Bool
    public let sceneVersion: Int64
    public let nativeSubmissionVersion: Int64
    public let presentationState: String
    public let sessionIdentity: String
    public let geometry: CjguiSharedOperationWindowGeometry
    public let workload: CjguiSharedOperationWindowWorkload
    public let acceptedSceneVersion: Int64
    public let submittedSceneVersion: Int64
    public let submittedFrameIndex: Int64
    public let observedMetalCompletionFrameIndex: Int64
    public let observedMetalFailureFrameIndex: Int64
    public let observedMetalGpuDurationMicros: Int64
    public let overlayDrawnSceneVersion: Int64
    public let pendingRefreshReason: String
    public let lastNativeFailure: String
    public let interactionVersion: Int64
    public let focusedControlId: String
    public let hasTextSelection: Bool
    public let selectionStart: Int64
    public let selectionEnd: Int64
    public let activeLayerId: String
    /// Which kind of focus fact this projection carries. The window's processed
    /// interaction projection can SAY it has a live focus, say nothing is
    /// focused, or admit that the previously focused identity can no longer be
    /// confirmed (removed, rebound or replaced). Collapsing the last two into one
    /// value would let a caller read a dead control as "nothing focused" or read
    /// "nothing focused" as a stale instance. It is a projection of the accepted
    /// scene, NOT a claim about the platform's key window or first responder.
    public let focusState: String
    /// Bounded, printable viewport facts of the accepted scene (one short line
    /// per viewport-bound scroll area). They let an external client tell whether
    /// content exists, whether it is clipped, and which viewport owns it, without
    /// serializing the capability catalog again.
    public let viewportFacts: ArrayList<String>
    /// Current accepted scene's one admitted in-app backdrop request. The
    /// fixed identity is scoped by sessionIdentity and acceptedSceneVersion.
    public let effectIdentity: String
    public let effectRequestedRadiusPoints: Int64
    /// The newest COMMITTED Metal command buffer's effect decision. Completion
    /// is a separate observation of that exact frame, not physical display.
    public let effectSubmittedSceneVersion: Int64
    public let effectSubmittedFrameIndex: Int64
    public let effectSubmittedRadiusPoints: Int64
    public let effectSubmittedMode: String
    public let effectFallbackReason: String
    public let effectCompletion: String
    /// Platform-neutral observation of the system window background material.
    /// This does not claim that a desktop display showed the requested result.
    public let windowBackgroundIdentity: String
    public let windowBackgroundRequested: String
    public let windowBackgroundBackend: String
    public let windowBackgroundActual: String
    public let windowBackgroundFallbackReason: String
    public let windowBackgroundAcceptedSceneVersion: Int64
    public let windowBackgroundFrameIndex: Int64
    public let windowBackgroundRequestRevision: Int64
    public let windowBackgroundEnvironmentRevision: Int64
    public let windowBackgroundObservationRevision: Int64
    public let windowBackgroundCompletion: String
    public let windowBackgroundReduceTransparency: Bool
    public let windowBackgroundActive: Bool
    public let windowBackgroundVisualResult: String
    public let windowBackgroundColorScheme: String

    public init(
        isActive: Bool,
        sceneVersion: Int64,
        nativeSubmissionVersion: Int64,
        presentationState: String,
        sessionIdentity: String,
        acceptedSceneVersion: Int64,
        submittedSceneVersion: Int64,
        submittedFrameIndex: Int64,
        observedMetalCompletionFrameIndex: Int64,
        observedMetalFailureFrameIndex: Int64,
        observedMetalGpuDurationMicros: Int64,
        overlayDrawnSceneVersion: Int64,
        pendingRefreshReason: String,
        lastNativeFailure: String,
        interactionVersion: Int64,
        focusedControlId: String,
        hasTextSelection: Bool,
        selectionStart: Int64,
        selectionEnd: Int64,
        activeLayerId: String,
        focusState!: String = CJGUI_WINDOW_FOCUS_STATE_UNKNOWN,
        viewportFacts!: ArrayList<String> = ArrayList<String>(),
        effectIdentity!: String = "none",
        effectRequestedRadiusPoints!: Int64 = 0,
        effectSubmittedSceneVersion!: Int64 = -1,
        effectSubmittedFrameIndex!: Int64 = -1,
        effectSubmittedRadiusPoints!: Int64 = 0,
        effectSubmittedMode!: String = "unavailable",
        effectFallbackReason!: String = "none",
        effectCompletion!: String = "unavailable",
        windowBackgroundIdentity!: String = "window_content_background",
        windowBackgroundRequested!: String = "opaque",
        windowBackgroundBackend!: String = "unavailable",
        windowBackgroundActual!: String = "opaque",
        windowBackgroundFallbackReason!: String = "not_requested",
        windowBackgroundAcceptedSceneVersion!: Int64 = -1,
        windowBackgroundFrameIndex!: Int64 = -1,
        windowBackgroundRequestRevision!: Int64 = 0,
        windowBackgroundEnvironmentRevision!: Int64 = 0,
        windowBackgroundObservationRevision!: Int64 = 0,
        windowBackgroundCompletion!: String = "unavailable",
        windowBackgroundReduceTransparency!: Bool = false,
        windowBackgroundActive!: Bool = false,
        windowBackgroundColorScheme!: String = "unavailable",
        geometry!: CjguiSharedOperationWindowGeometry = CjguiSharedOperationWindowGeometry.unavailable(),
        workload!: CjguiSharedOperationWindowWorkload = CjguiSharedOperationWindowWorkload.disabled()
    ) {
        this.isActive = isActive; this.sceneVersion = sceneVersion
        this.nativeSubmissionVersion = nativeSubmissionVersion; this.presentationState = presentationState
        this.sessionIdentity = sessionIdentity; this.acceptedSceneVersion = acceptedSceneVersion
        this.geometry = geometry
        this.workload = workload
        this.submittedSceneVersion = submittedSceneVersion; this.submittedFrameIndex = submittedFrameIndex
        this.observedMetalCompletionFrameIndex = observedMetalCompletionFrameIndex
        this.observedMetalFailureFrameIndex = observedMetalFailureFrameIndex
        this.observedMetalGpuDurationMicros = observedMetalGpuDurationMicros
        this.overlayDrawnSceneVersion = overlayDrawnSceneVersion
        this.pendingRefreshReason = pendingRefreshReason; this.lastNativeFailure = lastNativeFailure
        this.interactionVersion = interactionVersion; this.focusedControlId = focusedControlId
        this.hasTextSelection = hasTextSelection; this.selectionStart = selectionStart
        this.selectionEnd = selectionEnd; this.activeLayerId = activeLayerId
        this.focusState = focusState
        this.viewportFacts = ArrayList<String>(viewportFacts)
        this.effectIdentity = effectIdentity
        this.effectRequestedRadiusPoints = effectRequestedRadiusPoints
        this.effectSubmittedSceneVersion = effectSubmittedSceneVersion
        this.effectSubmittedFrameIndex = effectSubmittedFrameIndex
        this.effectSubmittedRadiusPoints = effectSubmittedRadiusPoints
        this.effectSubmittedMode = effectSubmittedMode
        this.effectFallbackReason = effectFallbackReason
        this.effectCompletion = effectCompletion
        this.windowBackgroundIdentity = windowBackgroundIdentity
        this.windowBackgroundRequested = windowBackgroundRequested
        this.windowBackgroundBackend = windowBackgroundBackend
        this.windowBackgroundActual = windowBackgroundActual
        this.windowBackgroundFallbackReason = windowBackgroundFallbackReason
        this.windowBackgroundAcceptedSceneVersion = windowBackgroundAcceptedSceneVersion
        this.windowBackgroundFrameIndex = windowBackgroundFrameIndex
        this.windowBackgroundRequestRevision = windowBackgroundRequestRevision
        this.windowBackgroundEnvironmentRevision = windowBackgroundEnvironmentRevision
        this.windowBackgroundObservationRevision = windowBackgroundObservationRevision
        this.windowBackgroundCompletion = windowBackgroundCompletion
        this.windowBackgroundReduceTransparency = windowBackgroundReduceTransparency
        this.windowBackgroundActive = windowBackgroundActive
        this.windowBackgroundVisualResult = "unobserved"
        this.windowBackgroundColorScheme = windowBackgroundColorScheme
    }

    /// A bounded scalar section sampled with this progress object. It is also
    /// the generated observer's EFFECTS fingerprint, so one cursor and section
    /// describe the same native receipt instead of two independent reads.
    public func effectFactsPayload(): String {
        return "EFFECT_ID ${effectIdentity}\n" +
            "EFFECT_ACCEPTED_SCENE_VERSION ${acceptedSceneVersion}\n" +
            "EFFECT_REQUESTED_RADIUS_POINTS ${effectRequestedRadiusPoints}\n" +
            "EFFECT_SUBMITTED_SCENE_VERSION ${effectSubmittedSceneVersion}\n" +
            "EFFECT_SUBMITTED_FRAME_INDEX ${effectSubmittedFrameIndex}\n" +
            "EFFECT_SUBMITTED_RADIUS_POINTS ${effectSubmittedRadiusPoints}\n" +
            "EFFECT_SUBMITTED_MODE ${effectSubmittedMode}\n" +
            "EFFECT_FALLBACK_REASON ${effectFallbackReason}\n" +
            "EFFECT_COMPLETION ${effectCompletion}\n" +
            "WINDOW_BACKGROUND_IDENTITY ${windowBackgroundIdentity}\n" +
            "WINDOW_BACKGROUND_REQUESTED ${windowBackgroundRequested}\n" +
            "WINDOW_BACKGROUND_BACKEND ${windowBackgroundBackend}\n" +
            "WINDOW_BACKGROUND_ACTUAL ${windowBackgroundActual}\n" +
            "WINDOW_BACKGROUND_FALLBACK_REASON ${windowBackgroundFallbackReason}\n" +
            "WINDOW_BACKGROUND_ACCEPTED_SCENE_VERSION ${windowBackgroundAcceptedSceneVersion}\n" +
            "WINDOW_BACKGROUND_FRAME_INDEX ${windowBackgroundFrameIndex}\n" +
            "WINDOW_BACKGROUND_REQUEST_REVISION ${windowBackgroundRequestRevision}\n" +
            "WINDOW_BACKGROUND_ENVIRONMENT_REVISION ${windowBackgroundEnvironmentRevision}\n" +
            "WINDOW_BACKGROUND_OBSERVATION_REVISION ${windowBackgroundObservationRevision}\n" +
            "WINDOW_BACKGROUND_COMPLETION ${windowBackgroundCompletion}\n" +
            "WINDOW_BACKGROUND_REDUCE_TRANSPARENCY ${windowBackgroundReduceTransparency}\n" +
            "WINDOW_BACKGROUND_ACTIVE ${windowBackgroundActive}\n" +
            "WINDOW_BACKGROUND_VISUAL_RESULT ${windowBackgroundVisualResult}\n" +
            "WINDOW_BACKGROUND_COLOR_SCHEME ${windowBackgroundColorScheme}"
    }

    /// Reused by the narrow window endpoint and the generated PLATFORM
    /// section. Every number comes from one native main-thread sample; the
    /// submitted identity remains separate from the current platform state.
    public func geometryFactsPayload(): String {
        return "WINDOW_GEOMETRY_STATE ${geometry.state}\n" +
            "WINDOW_GEOMETRY_UNIT ${geometry.pointUnit}\n" +
            "WINDOW_CURRENT_POINT_SIZE ${geometry.currentWidthPoints} ${geometry.currentHeightPoints}\n" +
            "WINDOW_CURRENT_BACKING_SCALE ${geometry.currentBackingScale}\n" +
            "WINDOW_CURRENT_DRAWABLE_PIXELS ${geometry.currentDrawableWidthPixels} ${geometry.currentDrawableHeightPixels}\n" +
            "WINDOW_CURRENT_GEOMETRY_REVISION ${geometry.currentRevision}\n" +
            "WINDOW_SUBMITTED_GEOMETRY_STATE ${geometry.submittedState}\n" +
            "WINDOW_SUBMITTED_POINT_SIZE ${geometry.submittedWidthPoints} ${geometry.submittedHeightPoints}\n" +
            "WINDOW_SUBMITTED_BACKING_SCALE ${geometry.submittedBackingScale}\n" +
            "WINDOW_SUBMITTED_DRAWABLE_PIXELS ${geometry.submittedDrawableWidthPixels} ${geometry.submittedDrawableHeightPixels}\n" +
            "WINDOW_SUBMITTED_GEOMETRY_REVISION ${geometry.submittedRevision}\n" +
            "WINDOW_SUBMITTED_GEOMETRY_SCENE_VERSION ${geometry.submittedSceneVersion}\n" +
            "WINDOW_SUBMITTED_GEOMETRY_FRAME_INDEX ${geometry.submittedFrameIndex}"
    }

    public static func inactive(): CjguiSharedOperationWindowProgress {
        return CjguiSharedOperationWindowProgress(false, 0, -1, "unavailable", "", 0, -1, -1, -1, -1, -1, -1, "none", "none", 0, "none", false, 0, 0, "none")
    }
}

/// Optional provider for the narrow progress endpoint.  A consumer must opt
/// in separately rather than paying to build a complete window projection.
public interface CjguiSharedOperationWindowProgressProvider {
    func windowProgress(): CjguiSharedOperationWindowProgress
}

/// One accepted layout node. Parent indices refer to the accepted preorder,
/// with -1 for a root. Text and bindings retain their original field boundaries.
public class CjguiSharedOperationUiStructureNode {
    public let nodeId: Int64
    public let kind: Int64
    public let parentIndex: Int64
    public let semanticId: String
    public let label: String
    public let value: String
    public let fieldId: String
    public let actionName: String
    public let operationActionName: String
    public let operationResourceId: Int64
    public let resourceId: Int64
    public let displayValueRole: String
    public let gap: Int64
    public let padding: Int64
    public let x: Int64
    public let y: Int64
    public let width: Int64
    public let height: Int64
    public let enabled: Bool
    public let readOnly: Bool

    public init(nodeId: Int64, kind: Int64, parentIndex!: Int64, semanticId!: String, label!: String,
        value!: String, fieldId!: String, actionName!: String, operationActionName!: String,
        operationResourceId!: Int64, resourceId!: Int64, displayValueRole!: String, gap!: Int64,
        padding!: Int64, x!: Int64, y!: Int64, width!: Int64, height!: Int64, enabled!: Bool, readOnly!: Bool) {
        this.nodeId = nodeId
        this.kind = kind
        this.parentIndex = parentIndex
        this.semanticId = semanticId
        this.label = label
        this.value = value
        this.fieldId = fieldId
        this.actionName = actionName
        this.operationActionName = operationActionName
        this.operationResourceId = operationResourceId
        this.resourceId = resourceId
        this.displayValueRole = displayValueRole
        this.gap = gap
        this.padding = padding
        this.x = x
        this.y = y
        this.width = width
        this.height = height
        this.enabled = enabled
        this.readOnly = readOnly
    }
}

/// Facts from one accepted scene. The supplied nodes are a bounded prefix
/// of the preorder. totalCount includes any nodes beyond that prefix.
public class CjguiSharedOperationUiStructureSnapshot {
    public let sceneVersion: Int64
    public let sceneValid: Bool
    public let totalCount: Int64
    private let nodes: Array<CjguiSharedOperationUiStructureNode>

    public init(sceneVersion: Int64, sceneValid: Bool, totalCount: Int64,
        nodes: ArrayList<CjguiSharedOperationUiStructureNode>) {
        this.sceneVersion = sceneVersion
        this.sceneValid = sceneValid
        this.totalCount = totalCount
        this.nodes = nodes.toArray()
    }

    public func nodeCount(): Int64 { return nodes.size }
    public func nodeAt(index: Int64): CjguiSharedOperationUiStructureNode { return nodes[index] }
}

/// Optional read-only provider for the same accepted scene used by the window.
public interface CjguiSharedOperationUiStructureProvider {
    /// Historical pipe-separated rows for providers implementing the bare request.
    func uiStructureDump(): String

    /// Return the accepted preorder prefix, up to maxNodes, without refreshing
    /// the window or touching domain state. Legacy providers may omit this method.
    func uiStructureSnapshot(maxNodes: Int64): ?CjguiSharedOperationUiStructureSnapshot {
        return None
    }
}

/// One explicitly exposed accepted position target. The CAS token is opaque to
/// clients and carries the window's accepted session, binding incarnation,
/// scene and motion-request revision. It is never an authorization credential.
public class CjguiSharedOperationPositionMotionFact {
    public let nodeId: Int64
    public let resourceId: Int64
    public let semanticId: String
    public let sessionIdentity: String
    public let casToken: String
    public let requestRevision: Int64
    public let acceptedRequestRevision: Int64
    public let requestedMode: String
    public let requestedX: Float64
    public let requestedY: Float64
    public let presentedX: Float64
    public let presentedY: Float64
    public let declaredX: Float64
    public let declaredY: Float64
    public let acceptedSceneVersion: Int64
    public let submittedFrameIndex: Int64
    public let active: Bool
    public let pending: Bool
    public let lastFailure: String
    public init(nodeId: Int64, resourceId: Int64, semanticId: String, sessionIdentity: String,
        casToken: String, requestRevision: Int64, acceptedRequestRevision: Int64,
        requestedMode: String, requestedX: Float64, requestedY: Float64,
        presentedX: Float64, presentedY: Float64, declaredX: Float64, declaredY: Float64,
        acceptedSceneVersion: Int64, submittedFrameIndex: Int64, active: Bool, pending: Bool,
        lastFailure: String) {
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.semanticId = semanticId
        this.sessionIdentity = sessionIdentity
        this.casToken = casToken
        this.requestRevision = requestRevision
        this.acceptedRequestRevision = acceptedRequestRevision
        this.requestedMode = requestedMode
        this.requestedX = requestedX
        this.requestedY = requestedY
        this.presentedX = presentedX
        this.presentedY = presentedY
        this.declaredX = declaredX
        this.declaredY = declaredY
        this.acceptedSceneVersion = acceptedSceneVersion
        this.submittedFrameIndex = submittedFrameIndex
        this.active = active
        this.pending = pending
        this.lastFailure = lastFailure
    }
}

public class CjguiSharedOperationPositionMotionDecision {
    public let admitted: Bool
    public let reason: String
    public let fact: ?CjguiSharedOperationPositionMotionFact
    public init(admitted: Bool, reason: String, fact: ?CjguiSharedOperationPositionMotionFact) {
        this.admitted = admitted
        this.reason = reason
        this.fact = fact
    }
}

/// Invoked by the existing public queue on the window owner thread. Hosts
/// choose an explicit target allowlist before publishing their descriptor.
public interface CjguiSharedOperationPositionMotionProvider {
    func positionMotionTargets(): ArrayList<Int64>
    func positionMotionRead(nodeId: Int64): ?CjguiSharedOperationPositionMotionFact
    func positionMotionSet(nodeId: Int64, casToken: String, x: Float64, y: Float64,
        motionReference: String): CjguiSharedOperationPositionMotionDecision
    func positionMotionClear(nodeId: Int64, casToken: String): CjguiSharedOperationPositionMotionDecision
}

/// Bounded read-only result of one platform or external transfer operation.
/// The owner versions come from its actual transaction, never from a UI bool.
public class CjguiSharedOperationTransferReceiptFact {
    public let sessionIdentity: String
    public let eventId: UInt64
    public let eventKind: Int64
    public let semanticId: String
    public let nodeId: Int64
    public let bindingEpoch: UInt64
    public let sourceKind: String
    public let format: String
    public let contentDigest: String
    public let state: String
    public let reason: String
    public let expectedOwnerVersion: Int64
    public let ownerAttempted: Bool
    public let ownerVersionBefore: Int64
    public let ownerVersionAfter: Int64
    public let acceptedSceneVersion: Int64
    public let submittedFrameIndex: Int64
    public let revision: Int64
    public init(sessionIdentity: String, eventId: UInt64, eventKind: Int64, semanticId: String,
        nodeId: Int64, bindingEpoch: UInt64, sourceKind: String, format: String,
        contentDigest: String, state: String, reason: String, expectedOwnerVersion: Int64,
        ownerAttempted: Bool, ownerVersionBefore: Int64, ownerVersionAfter: Int64,
        acceptedSceneVersion: Int64, submittedFrameIndex: Int64, revision: Int64) {
        this.sessionIdentity = sessionIdentity
        this.eventId = eventId
        this.eventKind = eventKind
        this.semanticId = semanticId
        this.nodeId = nodeId
        this.bindingEpoch = bindingEpoch
        this.sourceKind = sourceKind
        this.format = format
        this.contentDigest = contentDigest
        this.state = state
        this.reason = reason
        this.expectedOwnerVersion = expectedOwnerVersion
        this.ownerAttempted = ownerAttempted
        this.ownerVersionBefore = ownerVersionBefore
        this.ownerVersionAfter = ownerVersionAfter
        this.acceptedSceneVersion = acceptedSceneVersion
        this.submittedFrameIndex = submittedFrameIndex
        this.revision = revision
    }
}

public class CjguiSharedOperationTransferReceiptPage {
    public let lookupState: String
    public let revision: Int64
    public let retentionFloor: Int64
    public let resyncRequired: Bool
    public let receipts: ArrayList<CjguiSharedOperationTransferReceiptFact>
    public init(lookupState: String, revision: Int64, retentionFloor: Int64,
        resyncRequired: Bool, receipts: ArrayList<CjguiSharedOperationTransferReceiptFact>) {
        this.lookupState = lookupState
        this.revision = revision
        this.retentionFloor = retentionFloor
        this.resyncRequired = resyncRequired
        this.receipts = receipts
    }
}

public interface CjguiSharedOperationTransferReceiptProvider {
    func transferReceiptPage(sessionIdentity: String, eventId: UInt64): CjguiSharedOperationTransferReceiptPage
    func transferReceiptChangesPage(sessionIdentity: String, afterRevision: Int64,
        maximum: Int64): CjguiSharedOperationTransferReceiptPage
}

/// Target-bound narrow facts for an application that owns several windows.
/// The caller must name an opaque target obtained from the matching
/// projection-target catalog. Returning `None` is the precise result for a
/// closed, stale, or foreign target; providers must never substitute a live
/// sibling's progress or interaction state.
public interface CjguiSharedOperationWindowProgressTargetProvider {
    func windowProgressForTarget(target: String): ?CjguiSharedOperationWindowProgress
}

/// Experimental read-only context projection for one application domain.
public class CjguiSharedOperationContextSnapshot {
    public let version: Int64
    /// Optional identity from the same owner read boundary as `version` and
    /// resources. Empty preserves compatibility with legacy snapshot owners;
    /// clients must then use full resyncs rather than incremental cursors.
    public let streamIdentity: String
    public let contextName: String
    public let resourceType: String
    public let resources: ArrayList<CjguiSharedOperationResource>
    public let relations: ArrayList<CjguiSharedOperationRelation>
    /// Owner-declared surface state (e.g. "MODE=preview"). Read on every
    /// GET_CONTEXT. Empty preserves compatibility with legacy snapshot owners.
    public let ownerState: String

    public init(
        version: Int64,
        contextName: String,
        resourceType: String,
        resources: ArrayList<CjguiSharedOperationResource>,
        relations!: ArrayList<CjguiSharedOperationRelation> = ArrayList<CjguiSharedOperationRelation>(),
        streamIdentity!: String = "",
        ownerState!: String = ""
    ) {
        this.version = version
        this.streamIdentity = streamIdentity
        this.contextName = contextName
        this.resourceType = resourceType
        this.resources = ArrayList<CjguiSharedOperationResource>(resources)
        this.relations = ArrayList<CjguiSharedOperationRelation>(relations)
        this.ownerState = ownerState
    }
}

/// Experimental declared parameter shape used for discovery and transport
/// validation before application business code is called.
public class CjguiSharedOperationParameterDescriptor {
    public let name: String
    public let valueType: String
    public let isRequired: Bool

    public init(name: String, valueType: String, isRequired: Bool) {
        this.name = name
        this.valueType = valueType
        this.isRequired = isRequired
    }
}

/// Experimental declared business action. Target bounds are checked by the
/// shared transport; value ranges and business rules stay with the application.
public class CjguiSharedOperationActionDescriptor {
    public let name: String
    public let displayName: String
    public let parameters: ArrayList<CjguiSharedOperationParameterDescriptor>
    public let minimumTargetCount: Int64
    public let maximumTargetCount: Int64

    public init(
        name: String,
        displayName: String,
        parameters: ArrayList<CjguiSharedOperationParameterDescriptor>,
        minimumTargetCount: Int64,
        maximumTargetCount: Int64
    ) {
        this.name = name
        this.displayName = displayName
        this.parameters = ArrayList<CjguiSharedOperationParameterDescriptor>(parameters)
        this.minimumTargetCount = minimumTargetCount
        this.maximumTargetCount = maximumTargetCount
    }
}

/// Experimental one typed action argument after transport-level validation.
public class CjguiSharedOperationActionArgument {
    public let name: String
    public let value: CjguiSharedOperationValue

    public init(name: String, value: CjguiSharedOperationValue) {
        this.name = name
        this.value = value
    }
}

/// Experimental actual action request. `expectedVersion` is checked inside
/// the application's business lock for external calls; the human path carries
/// the same action shape but need not use a compare-and-swap version.
public class CjguiSharedOperationActionInvocation {
    public let actionName: String
    public let expectedVersion: Int64
    public let targetResourceIds: ArrayList<Int64>
    public let arguments: ArrayList<CjguiSharedOperationActionArgument>

    public init(
        actionName: String,
        expectedVersion: Int64,
        targetResourceIds: ArrayList<Int64>,
        arguments: ArrayList<CjguiSharedOperationActionArgument>
    ) {
        this.actionName = actionName
        this.expectedVersion = expectedVersion
        this.targetResourceIds = ArrayList<Int64>(targetResourceIds)
        this.arguments = ArrayList<CjguiSharedOperationActionArgument>(arguments)
    }
}

/// Experimental concrete business outcome. A rejected or stale call must not
/// claim success; applications report their version atomically with the result.
public class CjguiSharedOperationActionResult {
    public let applied: Bool
    public let isVersionConflict: Bool
    public let versionBefore: Int64
    public let versionAfter: Int64
    public let reason: String

    public init(
        applied: Bool,
        isVersionConflict: Bool,
        versionBefore: Int64,
        versionAfter: Int64,
        reason: String
    ) {
        this.applied = applied
        this.isVersionConflict = isVersionConflict
        this.versionBefore = versionBefore
        this.versionAfter = versionAfter
        this.reason = reason
    }
}

/// Experimental owner-thread admission before a socket request claims execution.
/// WaitOriginal retains its original payload, lease, deadline and accounting.
public enum CjguiSharedOperationOwnerWriteAdmissionKind {
    Ready | WaitOriginal | TerminalRefusal
}

public class CjguiSharedOperationOwnerWriteAdmission {
    public let kind: CjguiSharedOperationOwnerWriteAdmissionKind
    public let isReady: Bool
    public let isWaiting: Bool
    public let isTerminal: Bool
    public let ownerKey: String
    public let predecessor: UInt64
    public let binding: Int64
    public let reason: String
    public init(kind: CjguiSharedOperationOwnerWriteAdmissionKind, ownerKey!: String = "",
        predecessor!: UInt64 = 0u64, binding!: Int64 = 0, reason!: String = "") {
        this.isReady = match (kind) { case Ready => true; case _ => false }
        this.isWaiting = match (kind) { case WaitOriginal => true; case _ => false }
        this.isTerminal = match (kind) { case TerminalRefusal => true; case _ => false }
        this.kind = kind; this.ownerKey = ownerKey; this.predecessor = predecessor
        this.binding = binding; this.reason = reason
    }
}

public interface CjguiSharedOperationOwnerWriteGate {
    func admitOwnerWrite(invocation: CjguiSharedOperationActionInvocation,
        previous: ?CjguiSharedOperationOwnerWriteAdmission): CjguiSharedOperationOwnerWriteAdmission
}

/// Application-owned truth and action boundary. The external connection never
/// implements a business action; it validates declared transport facts and
/// calls this interface. A trusted human entry calls `executeFromHuman`, while
/// socket calls can only reach `executeFromExternal`.
public interface CjguiSharedOperationDomain {
    func resourceType(): String
    func contextSnapshot(): CjguiSharedOperationContextSnapshot
    func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor>
    func executeFromHuman(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult
    func executeFromExternal(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult
}

/// Optional owner-side read path for an explicitly requested resource set.
/// It is deliberately unavailable for a whole-context read: callers retain
/// the compatible `contextSnapshot()` semantics unless they name every target
/// they need. Returning `None` means at least one target is unknown to the
/// owner; the transport must not reinterpret that as an empty snapshot.
public interface CjguiSharedOperationTargetedContextDomain {
    func contextSnapshotForExternalTargets(
        targets: ArrayList<Int64>
    ): ?CjguiSharedOperationContextSnapshot
}

/// Experimental bounded change entry derived from a domain's committed truth.
/// It identifies what may need rereading; it is not a second writable model.
public class CjguiSharedOperationChangeEntry {
    public let version: Int64
    public let resourceId: Int64
    public let kind: String
    public init(version: Int64, resourceId: Int64, kind: String) {
        this.version = version; this.resourceId = resourceId; this.kind = kind
    }
}

/// Experimental response for an incremental context read. `requiresResync`
/// is explicit when the bounded history cannot safely answer a cursor.
public class CjguiSharedOperationChanges {
    public let sinceVersion: Int64
    public let currentVersion: Int64
    /// Opaque domain/instance identity. A numeric version alone is not a
    /// cursor because a reopened document can legitimately restart at it.
    public let streamIdentity: String
    public let requiresResync: Bool
    public let entries: ArrayList<CjguiSharedOperationChangeEntry>
    public init(sinceVersion: Int64, currentVersion: Int64, streamIdentity: String, requiresResync: Bool, entries: ArrayList<CjguiSharedOperationChangeEntry>) {
        this.sinceVersion = sinceVersion; this.currentVersion = currentVersion
        this.streamIdentity = streamIdentity; this.requiresResync = requiresResync; this.entries = ArrayList<CjguiSharedOperationChangeEntry>(entries)
    }
}

/// Optional domain capability for bounded incremental reads. Connections only
/// expose it when the application explicitly supplies this capability.
public interface CjguiSharedOperationChangeDomain {
    func changesSince(sinceVersion: Int64, resourceFilter: ArrayList<Int64>, expectedStreamIdentity: String): CjguiSharedOperationChanges
}

/// Experimental bounded text-range response. The body is returned only when
/// the application validates both the resource and the requested boundaries;
/// context discovery therefore never needs to disclose a full document.
public class CjguiSharedOperationRangeRead {
    public let isAvailable: Bool
    public let isVersionConflict: Bool
    public let resourceId: Int64
    public let version: Int64
    public let start: Int64
    public let end: Int64
    public let content: String
    public let reason: String

    public init(
        isAvailable: Bool,
        isVersionConflict: Bool,
        resourceId: Int64,
        version: Int64,
        start: Int64,
        end: Int64,
        content: String,
        reason: String
    ) {
        this.isAvailable = isAvailable
        this.isVersionConflict = isVersionConflict
        this.resourceId = resourceId
        this.version = version
        this.start = start
        this.end = end
        this.content = content
        this.reason = reason
    }
}

/// Optional application capability for reads of an explicitly authorized,
/// bounded document range. Range and version validation remain with document
/// truth; the transport only authenticates and bounds the wire request.
public interface CjguiSharedOperationRangeReadDomain {
    func readRangeFromExternal(
        resourceId: Int64,
        start: Int64,
        end: Int64,
        expectedVersion: Int64
    ): CjguiSharedOperationRangeRead
}

/// Experimental explicit authorization range for one operation over stable
/// resource IDs. `allowsAllResources` is suitable for a reader; a write is
/// normally limited to the resources the developer intentionally granted.
public class CjguiSharedOperationExternalActionScope {
    public let actionName: String
    public let allowsAllResources: Bool
    private let resourceIds: ArrayList<Int64>

    public init(actionName: String, resourceIds: ArrayList<Int64>, allowsAllResources: Bool) {
        this.actionName = actionName
        this.allowsAllResources = allowsAllResources
        this.resourceIds = uniqueResourceIds(resourceIds)
    }

    public func allowedResourceIds(): ArrayList<Int64> {
        return ArrayList<Int64>(resourceIds)
    }

    public func permitsResource(resourceId: Int64): Bool {
        return allowsAllResources || containsResourceId(resourceIds, resourceId)
    }
}

/// Experimental local capability grant. Applications create it through a
/// trusted ingress and hand its descriptor only to the already-authorized
/// caller; socket payloads cannot self-assert a human identity.
public class CjguiSharedOperationExternalAuthorization {
    public let callerId: String
    private let capabilityToken: String
    private let scopes: ArrayList<CjguiSharedOperationExternalActionScope>
    // A document opened after connection start can be granted explicitly by
    // the application without rebuilding the connection or widening an
    // unrelated action. Existing static scopes remain the default policy.
    private let lock: Mutex
    private let additionalResourceIds: HashMap<String, ArrayList<Int64>>

    public init(
        callerId: String,
        capabilityToken: String,
        scopes: ArrayList<CjguiSharedOperationExternalActionScope>
    ) {
        this.callerId = callerId
        this.capabilityToken = capabilityToken
        this.scopes = ArrayList<CjguiSharedOperationExternalActionScope>(scopes)
        this.lock = Mutex()
        this.additionalResourceIds = HashMap<String, ArrayList<Int64>>()
    }

    /// Grants one already-declared action for one exact resource ID. An
    /// unknown action or an all-resource scope is left unchanged.
    public func grantResource(actionName: String, resourceId: Int64): Bool {
        return synchronized(lock) {
            var declared = false
            var alreadyAll = false
            for (scope in scopes) {
                if (scope.actionName == actionName) {
                    declared = true
                    if (scope.allowsAllResources) { alreadyAll = true }
                }
            }
            if (!declared) { return false }
            if (alreadyAll || resourceId < 0) { return alreadyAll }
            var granted = ArrayList<Int64>()
            if (let Some(value) <- additionalResourceIds.get(actionName)) {
                granted = value
            } else {
                let created = ArrayList<Int64>()
                let _ = additionalResourceIds.add(actionName, created)
                granted = created
            }
            if (!containsResourceId(granted, resourceId)) { granted.add(resourceId) }
            return true
        }
    }

    public func actionScopes(): ArrayList<CjguiSharedOperationExternalActionScope> {
        return synchronized(lock) {
            let result = ArrayList<CjguiSharedOperationExternalActionScope>()
            for (scope in scopes) {
                let merged = scope.allowedResourceIds()
                if (let Some(extra) <- additionalResourceIds.get(scope.actionName)) {
                    for (resourceId in extra) {
                        if (!containsResourceId(merged, resourceId)) { merged.add(resourceId) }
                    }
                }
                result.add(CjguiSharedOperationExternalActionScope(
                    scope.actionName, merged, scope.allowsAllResources))
            }
            return result
        }
    }

    /// Removes one previously dynamic grant when its live resource retires.
    /// Static application scopes are never narrowed here, and an all-resource
    /// static scope is left unchanged. Returns true only when an exact dynamic
    /// entry was actually removed.
    public func revokeResource(actionName: String, resourceId: Int64): Bool {
        return synchronized(lock) {
            if (resourceId < 0) { return false }
            if (let Some(extra) <- additionalResourceIds.get(actionName)) {
                var index = 0
                while (index < extra.size) {
                    if (extra[index] == resourceId) {
                        let _ = extra.remove(at: index)
                        if (extra.size == 0) { let _ = additionalResourceIds.remove(actionName) }
                        return true
                    }
                    index += 1
                }
            }
            return false
        }
    }

    public func permitsAction(actionName: String): Bool {
        return synchronized(lock) {
            for (scope in scopes) {
                if (scope.actionName == actionName) {
                    return true
                }
            }
            return false
        }
    }

    public func permitsResource(actionName: String, resourceId: Int64): Bool {
        return synchronized(lock) {
            for (scope in scopes) {
                if (scope.actionName == actionName && scope.permitsResource(resourceId)) {
                    return true
                }
            }
            if (let Some(extra) <- additionalResourceIds.get(actionName)) {
                return containsResourceId(extra, resourceId)
            }
            return false
        }
    }

    public func allowsAllResources(actionName: String): Bool {
        return synchronized(lock) {
            for (scope in scopes) {
                if (scope.actionName == actionName && scope.allowsAllResources) {
                    return true
                }
            }
            return false
        }
    }

    public func allowedResourceIds(actionName: String): ArrayList<Int64> {
        return synchronized(lock) {
            let allowed = ArrayList<Int64>()
            for (scope in scopes) {
                if (scope.actionName == actionName) {
                    for (resourceId in scope.allowedResourceIds()) {
                        if (!containsResourceId(allowed, resourceId)) {
                            allowed.add(resourceId)
                        }
                    }
                }
            }
            if (let Some(extra) <- additionalResourceIds.get(actionName)) {
                for (resourceId in extra) {
                    if (!containsResourceId(allowed, resourceId)) {
                        allowed.add(resourceId)
                    }
                }
            }
            return allowed
        }
    }

    public func matchesCapability(capability: String): Bool {
        return capability == capabilityToken
    }

    public func capabilityForGrantedCaller(): String {
        return capabilityToken
    }
}

/// Experimental discoverable local endpoint. Paths exist only after `start`;
/// the application-created descriptor remains the intended capability handoff.
public class CjguiSharedOperationConnectionInfo {
    public let protocol: String
    public let descriptorPath: String
    public let socketPath: String
    public let callerId: String
    public let capabilityToken: String
    public let actionScopes: ArrayList<CjguiSharedOperationExternalActionScope>
    public let actions: ArrayList<CjguiSharedOperationActionDescriptor>

    public init(
        protocol: String,
        descriptorPath: String,
        socketPath: String,
        callerId: String,
        capabilityToken: String,
        actionScopes: ArrayList<CjguiSharedOperationExternalActionScope>,
        actions: ArrayList<CjguiSharedOperationActionDescriptor>
    ) {
        this.protocol = protocol
        this.descriptorPath = descriptorPath
        this.socketPath = socketPath
        this.callerId = callerId
        this.capabilityToken = capabilityToken
        this.actionScopes = ArrayList<CjguiSharedOperationExternalActionScope>(actionScopes)
        this.actions = ArrayList<CjguiSharedOperationActionDescriptor>(actions)
    }
}

private func uniqueResourceIds(resourceIds: ArrayList<Int64>): ArrayList<Int64> {
    let unique = ArrayList<Int64>()
    for (resourceId in resourceIds) {
        if (!containsResourceId(unique, resourceId)) {
            unique.add(resourceId)
        }
    }
    return unique
}

private func containsResourceId(resourceIds: ArrayList<Int64>, resourceId: Int64): Bool {
    for (candidate in resourceIds) {
        if (candidate == resourceId) {
            return true
        }
    }
    return false
}

// ---------------------------------------------------------------------------
// Fixed-snapshot leases (E1 / Astra 2026-09-28).
//
// A lease freezes ONE version of a resource and keeps it readable while the
// live document moves on. The framework owns the token, the TTL, the limits
// and the accounting; the application supplies an opaque handle whose reads
// never consult current document truth. The framework never copies content and
// never depends on the document implementation.
// ---------------------------------------------------------------------------

/// Immutable identity and size of the snapshot a handle was taken from.
public class CjguiSharedOperationSnapshotInfo {
    public let resourceId: Int64
    public let resourceInstanceId: String
    public let version: Int64
    public let byteLength: Int64

    public init(resourceId: Int64, resourceInstanceId: String, version: Int64,
        byteLength: Int64) {
        this.resourceId = resourceId
        this.resourceInstanceId = resourceInstanceId
        this.version = version
        this.byteLength = byteLength
    }
}

/// Conservative keep-alive upper bounds that hold for the WHOLE lease, not just
/// for the handle object. A provider that cannot state an upper bound must
/// refuse the acquire instead of under-declaring it.
public class CjguiSharedOperationSnapshotRetentionCost {
    public let residentBytesUpperBound: Int64
    public let backingBytesUpperBound: Int64
    public let openResourceCountUpperBound: Int64

    public init(residentBytesUpperBound: Int64, backingBytesUpperBound: Int64,
        openResourceCountUpperBound: Int64) {
        this.residentBytesUpperBound = residentBytesUpperBound
        this.backingBytesUpperBound = backingBytesUpperBound
        this.openResourceCountUpperBound = openResourceCountUpperBound
    }
}

/// What THIS acquire may reserve. The provider must not hand out a handle whose
/// retention exceeds these amounts, and it must not silently clamp them.
public class CjguiSharedOperationSnapshotRetentionBudget {
    public let residentBytes: Int64
    public let backingBytes: Int64
    public let openResources: Int64

    public init(residentBytes: Int64, backingBytes: Int64, openResources: Int64) {
        this.residentBytes = residentBytes
        this.backingBytes = backingBytes
        this.openResources = openResources
    }
}

/// Lease policy. These are starting points, not measured costs.
public class CjguiSharedOperationSnapshotLeaseLimits {
    public let maxActiveLeasesPerGrant: Int64
    public let maxActiveLeasesPerResourceInstance: Int64
    public let maxActiveLeasesPerEndpoint: Int64
    public let maxRetainedRecords: Int64
    public let defaultTtlMs: Int64
    public let maxTtlMs: Int64
    public let maxReadBytes: Int64
    public let maxResidentBytes: Int64
    public let maxBackingBytes: Int64
    public let maxOpenResources: Int64
    /// Bounded diagnostic window a TERMINAL record stays answerable (idempotent
    /// replay of its requestId, first terminal reason) before maintenance may
    /// recycle its slot so a full table can accept again. Values below 1 clamp
    /// to 1ms: the window is bounded, never disabled by a zero.
    public let terminalRetentionMs: Int64

    public init(
        maxActiveLeasesPerGrant!: Int64 = 8,
        maxActiveLeasesPerResourceInstance!: Int64 = 4,
        maxActiveLeasesPerEndpoint!: Int64 = 32,
        maxRetainedRecords!: Int64 = 512,
        defaultTtlMs!: Int64 = 300 * 1000,
        maxTtlMs!: Int64 = 1800 * 1000,
        maxReadBytes!: Int64 = 64 * 1024,
        maxResidentBytes!: Int64 = 256 * 1024 * 1024,
        maxBackingBytes!: Int64 = 64 * 1024 * 1024 * 1024,
        maxOpenResources!: Int64 = 256,
        terminalRetentionMs!: Int64 = 30 * 1000
    ) {
        this.maxActiveLeasesPerGrant = maxActiveLeasesPerGrant
        this.maxActiveLeasesPerResourceInstance = maxActiveLeasesPerResourceInstance
        this.maxActiveLeasesPerEndpoint = maxActiveLeasesPerEndpoint
        this.maxRetainedRecords = maxRetainedRecords
        this.defaultTtlMs = defaultTtlMs
        this.maxTtlMs = maxTtlMs
        this.maxReadBytes = maxReadBytes
        this.maxResidentBytes = maxResidentBytes
        this.maxBackingBytes = maxBackingBytes
        this.maxOpenResources = maxOpenResources
        this.terminalRetentionMs = if (terminalRetentionMs < 1) { 1 } else { terminalRetentionMs }
    }
}

/// One frozen snapshot. `readRange` reads ONLY the frozen version; `release` is
/// idempotent. The framework calls both from the owner thread.
public interface CjguiSharedOperationSnapshotHandle {
    func snapshotInfo(): CjguiSharedOperationSnapshotInfo

    func readRange(start: Int64, end: Int64): CjguiSharedOperationRangeRead

    func release(): Unit
}

/// Acquire outcome. `reason` is a safe identifier in both branches: "acquired"
/// on success, a named refusal otherwise.
public class CjguiSharedOperationSnapshotAcquireResult {
    public let isAcquired: Bool
    public let handle: ?CjguiSharedOperationSnapshotHandle
    public let cost: ?CjguiSharedOperationSnapshotRetentionCost
    public let reason: String

    private init(isAcquired: Bool, handle: ?CjguiSharedOperationSnapshotHandle,
        cost: ?CjguiSharedOperationSnapshotRetentionCost, reason: String) {
        this.isAcquired = isAcquired
        this.handle = handle
        this.cost = cost
        this.reason = reason
    }

    public static func acquired(handle: CjguiSharedOperationSnapshotHandle,
        cost: CjguiSharedOperationSnapshotRetentionCost): CjguiSharedOperationSnapshotAcquireResult {
        return CjguiSharedOperationSnapshotAcquireResult(true, Some(handle), Some(cost), "acquired")
    }

    public static func refused(reason: String): CjguiSharedOperationSnapshotAcquireResult {
        return CjguiSharedOperationSnapshotAcquireResult(false, None, None, reason)
    }
}

/// Bounded liveness/identity probe: never takes a new content snapshot. The
/// provider may return Unknown when it cannot answer cheaply.
public class CjguiSharedOperationSnapshotResourceState {
    public let isKnown: Bool
    public let isOpen: Bool
    public let instanceId: String
    public let reason: String

    public init(isKnown: Bool, isOpen: Bool, instanceId: String, reason: String) {
        this.isKnown = isKnown
        this.isOpen = isOpen
        this.instanceId = instanceId
        this.reason = reason
    }

    public static func open(instanceId: String): CjguiSharedOperationSnapshotResourceState {
        return CjguiSharedOperationSnapshotResourceState(true, true, instanceId, "open")
    }

    public static func closed(instanceId: String): CjguiSharedOperationSnapshotResourceState {
        return CjguiSharedOperationSnapshotResourceState(true, false, instanceId, "resource_closed")
    }

    public static func unknown(): CjguiSharedOperationSnapshotResourceState {
        return CjguiSharedOperationSnapshotResourceState(false, false, "", "unknown_resource")
    }
}

/// The application side of fixed-snapshot reads. `expectedVersion < 0` means
/// ANY: take whatever the owner current version is AT THIS owner execution
/// point. `expectedInstanceId == ""` means the caller did not pin an instance.
public interface CjguiSharedOperationSnapshotProvider {
    func acquireSnapshotFromExternal(
        resourceId: Int64,
        expectedInstanceId: String,
        expectedVersion: Int64,
        retentionBudget: CjguiSharedOperationSnapshotRetentionBudget
    ): CjguiSharedOperationSnapshotAcquireResult

    func snapshotResourceState(resourceId: Int64): CjguiSharedOperationSnapshotResourceState
}

/// Clock seam: leases expire on this clock. The default reads the monotonic
/// clock; tests install a controllable one.
public interface CjguiSharedOperationSnapshotClock {
    func snapshotNow(): MonoTime
}
