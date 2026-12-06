package cjgui

import std.random.*
import std.collection.*

/// One accepted generated instance an external caller can address by its
/// DECLARED key: the composite element (when the instance is a composite), the
/// accepted component identity, its binding references and the geometry the
/// window really accepted. It is a read-only projection with no native handle.
public class CjguiGeneratedUiAcceptedInstance {
    public let key: String
    public let elementKey: String
    public let role: String
    public let nodeId: Int64
    public let semanticId: String
    public let kindToken: String
    public let fieldId: String
    public let actionName: String
    public let label: String
    public let visible: Bool
    public let bounds: CjguiComposableUiRect
    /// Logical image resource this accepted node references ("" when none) and
    /// the exact version it was accepted with. An external reader therefore
    /// learns WHICH application resource the window accepted without ever
    /// seeing or supplying a local path.
    public let imageResourceId: String
    public let imageResourceVersion: Int64
    /// Last sampled preparation state of that binding: loading / ready / failed
    /// (or "unrequested" when no sampling happened yet). It distinguishes
    /// "the scene accepted this reference" from "the raster is ready", and it
    /// never exposes a path or a native handle.
    public let imageResourceState: String
    /// Canonical accepted effect group declaration (`none` when no group is
    /// present). This reads the accepted scene style; it does not claim that a
    /// renderer has completed or presented the effect.
    public let effectGroupToken: String
    public let controlRole: String
    public let controlSelected: Bool
    public let controlExpandable: Bool
    public let controlExpanded: Bool
    public let controlEnabled: Bool
    public let controlLevel: Int64
    public let controlRowKey: String
    public let controlParentKey: String
    /// Owner target this accepted element was bound to. A public client uses it
    /// with the existing invoke/read path to address the SAME object instance;
    /// it does not derive a target from a field name or a window-global state.
    public let ownerTargetResourceId: Int64

    public init(key: String, elementKey: String, role: String, nodeId: Int64, semanticId: String, kindToken: String,
        fieldId: String, actionName: String, label: String, visible: Bool, bounds: CjguiComposableUiRect,
        imageResourceId!: String = "", imageResourceVersion!: Int64 = 0, imageResourceState!: String = "unrequested",
        effectGroupToken!: String = "none", controlRole!: String = "none", controlSelected!: Bool = false,
        controlExpandable!: Bool = false, controlExpanded!: Bool = false, controlEnabled!: Bool = true,
        controlLevel!: Int64 = 0, controlRowKey!: String = "", controlParentKey!: String = "",
        ownerTargetResourceId!: Int64 = -1) {
        this.key = key
        this.elementKey = elementKey
        this.role = role
        this.nodeId = nodeId
        this.semanticId = semanticId
        this.kindToken = kindToken
        this.fieldId = fieldId
        this.actionName = actionName
        this.label = label
        this.visible = visible
        this.bounds = bounds
        this.imageResourceId = imageResourceId
        this.imageResourceVersion = imageResourceVersion
        this.imageResourceState = imageResourceState
        this.effectGroupToken = effectGroupToken
        this.controlRole = controlRole
        this.controlSelected = controlSelected
        this.controlExpandable = controlExpandable
        this.controlExpanded = controlExpanded
        this.controlEnabled = controlEnabled
        this.controlLevel = controlLevel
        this.controlRowKey = controlRowKey
        this.controlParentKey = controlParentKey
        this.ownerTargetResourceId = ownerTargetResourceId
    }
}

/// The presentation token of one accepted node kind. A client uses it to decide
/// whether an accepted instance is an editor, a button or a container without
/// interpreting a private numeric enum.
public func cjguiGeneratedUiKindToken(nodeKind: Int64): String {
    if (nodeKind == CJGUI_COMPOSABLE_UI_SLIDER) { return "slider" }
    if (nodeKind == CJGUI_COMPOSABLE_UI_VERTICAL) {
        return "vertical"
    }
    if (nodeKind == CJGUI_COMPOSABLE_UI_HORIZONTAL) {
        return "horizontal"
    }
    if (nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
        return "label"
    }
    if (nodeKind == CJGUI_COMPOSABLE_UI_BUTTON) {
        return "action"
    }
    if (nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT) {
        return "textInput"
    }
    if (nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
        return "multilineTextInput"
    }
    if (nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT) {
        return "integerInput"
    }
    if (nodeKind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT) {
        return "booleanInput"
    }
    if (nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
        return "scrollArea"
    }
    if (nodeKind == CJGUI_COMPOSABLE_UI_IMAGE) {
        return "image"
    }
    return "unknown"
}

public func cjguiGeneratedUiControlRoleToken(role: Int64): String {
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_TAB_GROUP) {
        return "tab_group"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_TAB) {
        return "tab"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_SCROLL_AREA) {
        return "scroll_area"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_TREE) {
        return "outline"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_TREE_ROW) {
        return "row"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_BUTTON) {
        return "button"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_CHECKBOX) {
        return "checkbox"
    }
    // Wave 14 U2 popup roles keep a stable presentation token so a generated-UI
    // client can tell an action menu trigger from a value selector and can name
    // an opened menu, its items and a dialog without reading a numeric enum.
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON) {
        return "menu_button"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON) {
        return "popup_button"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU) {
        return "menu"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM) {
        return "menu_item"
    }
    if (role == CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG) {
        return "dialog"
    }
    return "none"
}

/// Every accepted generated instance of one window, addressed by its declared
/// key. `visible` is the accepted clipped intersection with area on an enabled
/// node: a projection of the accepted layout, never a claim about GPU
/// presentation.
public func cjguiGeneratedUiAcceptedInstances(window: CjguiComposableUiWindow, holder: CjguiGeneratedUiStructureHolder): ArrayList<CjguiGeneratedUiAcceptedInstance> {
    let result = ArrayList<CjguiGeneratedUiAcceptedInstance>()
    for (node in window.acceptedSceneNodes()) {
        let key = holder.keyForNodeId(node.nodeId)
        if (key.size == 0) {
            continue
        }
        var elementKey = ""
        var role = ""
        var ownerTarget = node.operationResourceId
        if (let Some(element) <- holder.compositeElementForNodeId(node.nodeId)) {
            elementKey = element.elementKey
            role = element.role
            // Every element of one accepted instance addresses the SAME
            // instance target. A container carries no element-level writer, so
            // reporting its node binding (-1) would make a public client
            // discover the instance through a row that claims no owner.
            ownerTarget = element.instanceOwnerTargetResourceId
        }
        let publicActionName = if (node.actionName == "GENERATED_ACTION" && elementKey.size == 0) {
            holder.actionNameForKey(key)
        } else {
            node.actionName
        }
        let visible = node.bounds.width > 0 && node.bounds.height > 0 && node.clip.width > 0 && node.clip.height > 0
        result.add(
            CjguiGeneratedUiAcceptedInstance(key, elementKey, role, node.nodeId, node.semanticId,
                cjguiGeneratedUiKindToken(node.nodeKind), node.fieldId, publicActionName, node.label, visible,
                node.bounds, imageResourceId: node.imageResourceId, imageResourceVersion: node.imageResourceVersion,
                imageResourceState: holder.imageResourceState(node.imageResourceId, node.imageResourceVersion),
                effectGroupToken: if (let Some(group) <- node.style.effectGroup) {
                    cjguiComposableUiEffectGroupToken(group)
                } else {
                    "none"
                }, controlRole: cjguiGeneratedUiControlRoleToken(node.semanticRole),
                controlSelected: node.semanticSelected, controlExpandable: node.semanticExpandable,
                controlExpanded: node.semanticExpanded, controlEnabled: node.isEnabled, controlLevel: node.semanticLevel,
                controlRowKey: node.semanticKey, controlParentKey: node.semanticParentKey,
                ownerTargetResourceId: ownerTarget))
    }
    return result
}

/// One observed change, at the cursor position where it was noticed.
public class CjguiGeneratedUiObservationChange {
    public let cursor: Int64
    public let category: String
    public let detail: String

    init(cursor: Int64, category: String, detail: String) {
        this.cursor = cursor
        this.category = category
        this.detail = detail
    }
}

/// Everything a generated-UI reader can observe, sampled at ONE moment by the
/// application that owns the state. It is deliberately a plain value: building
/// it must not build, layout or submit anything.
public class CjguiGeneratedUiObservationSource {
    /// Endpoint/window session identity. A change means a DIFFERENT endpoint:
    /// the tracker starts a new stream epoch and drops the old history.
    public let endpointIdentity: String
    /// Owner business revision (applied writes).
    public let ownerRevision: Int64
    /// Owner draft revision (draft-only edits).
    public let draftRevision: Int64
    /// Key -> owner binding revision (a rekeyed/rebound element changes this
    /// while the structure version may not move).
    public let bindingRevision: Int64
    public let acceptedStructureVersion: Int64
    public let candidateToken: Int64
    public let candidateState: String
    public let acceptedSceneVersion: Int64
    public let geometryRevision: Int64
    public let interactionRevision: Int64
    public let instanceRevision: Int64
    /// The OWNER projection (fields/draft/binding/instances) differs from the
    /// projection the accepted scene was built from: a business write has been
    /// accepted by the owner but the window has not shown it yet. It is NOT the
    /// structure candidate's state.
    public let ownerPendingScene: Bool
    /// A STRUCTURE candidate is received and waiting for the scene transaction.
    /// It is a separate fact from owner progress: a normal field write never
    /// makes a structure candidate pending, and a pending structure candidate
    /// never pretends a field change is shown.
    public let structureCandidatePending: Bool
    /// Fingerprint of the application's registered image declarations. A change
    /// means an external reference may have been withdrawn or replaced.
    public let resourceRevision: Int64
    /// Revision of the application's named-style directory. It is its OWN
    /// category: a style-directory change must reach a client without moving the
    /// business or structure version, so a client knows to re-read the style
    /// definitions while the accepted structure stays exactly what it was.
    public let styleRevision: Int64
    /// Fingerprint of the sampled preparation states of the ACCEPTED image
    /// bindings. A completion or a failure moves it, so image readiness is
    /// observable without an external structure resubmission.
    public let imageStateRevision: Int64
    /// Bounded scalar facts describing actual accepted effect presentation.
    /// This is sampled from window progress, not inferred from declarations.
    public let effectFacts: String
    public let platformFacts: String

    public init(endpointIdentity: String, ownerRevision: Int64, draftRevision: Int64, bindingRevision: Int64,
        acceptedStructureVersion: Int64, candidateToken: Int64, candidateState: String, acceptedSceneVersion: Int64,
        geometryRevision: Int64, interactionRevision: Int64, instanceRevision: Int64, ownerPendingScene: Bool,
        resourceRevision!: Int64 = 0, structureCandidatePending!: Bool = false, imageStateRevision!: Int64 = 0,
        styleRevision!: Int64 = 0, effectFacts!: String = "", platformFacts!: String = "") {
        this.endpointIdentity = endpointIdentity
        this.ownerRevision = ownerRevision
        this.draftRevision = draftRevision
        this.bindingRevision = bindingRevision
        this.acceptedStructureVersion = acceptedStructureVersion
        this.candidateToken = candidateToken
        this.candidateState = candidateState
        this.acceptedSceneVersion = acceptedSceneVersion
        this.geometryRevision = geometryRevision
        this.interactionRevision = interactionRevision
        this.instanceRevision = instanceRevision
        this.ownerPendingScene = ownerPendingScene
        this.structureCandidatePending = structureCandidatePending
        this.resourceRevision = resourceRevision
        this.styleRevision = styleRevision
        this.imageStateRevision = imageStateRevision
        this.effectFacts = effectFacts
        this.platformFacts = platformFacts
    }

    /// A source for an application that has not attached its window yet.
    public static func unknown(): CjguiGeneratedUiObservationSource {
        return CjguiGeneratedUiObservationSource("", 0, 0, 0, 0, 0, "none", 0, 0, 0, 0, false)
    }
}

/// Bounded, monotonic change cursor over one observation source.
///
/// It owns no application state: the application samples its own state into a
/// `CjguiGeneratedUiObservationSource`, and the tracker turns the difference
/// into a bounded history of categories. The history is bounded, so a cursor
/// older than the floor asks for `RESYNC_REQUIRED` instead of pretending the
/// increment is complete.
public class CjguiGeneratedUiObservationTracker {
    private let historyLimit: Int64
    private var streamEpochValue: Int64
    private var streamIdentityValue: String
    private var cursorValue: Int64
    private var history: ArrayList<CjguiGeneratedUiObservationChange>
    private var historyFloorValue: Int64
    private var lastSource: ?CjguiGeneratedUiObservationSource

    public init(historyLimit!: Int64 = 128) {
        this.historyLimit = if (historyLimit > 0) {
            historyLimit
        } else {
            128
        }
        // The stream epoch identifies ONE endpoint instance. A process-local
        // counter that restarts at a fixed value would let a client that holds
        // an old (epoch, cursor) believe a RESTARTED endpoint is the same
        // stream, so the initial value is a random nonce instead.
        let streamNonce = Int64(Random().nextUInt64() & 0x7FFFFFFFFFFFFFFF)
        this.streamEpochValue = if (streamNonce > 0) {
            streamNonce
        } else {
            1
        }
        this.streamIdentityValue = ""
        this.cursorValue = 0
        this.history = ArrayList<CjguiGeneratedUiObservationChange>()
        this.historyFloorValue = 0
        this.lastSource = None
    }

    public func streamEpoch(): Int64 {
        return streamEpochValue
    }

    public func streamIdentity(): String {
        return streamIdentityValue
    }

    public func currentCursor(): Int64 {
        return cursorValue
    }

    /// Cursors at or below this floor cannot be served incrementally.
    public func historyFloor(): Int64 {
        return historyFloorValue
    }

    /// Samples one source and records the categories that changed since the last
    /// sample. The first sample establishes the baseline and records nothing (the
    /// snapshot that accompanies it is the full state).
    public func observeSource(source: CjguiGeneratedUiObservationSource): Int64 {
        let previous = lastSource
        if (let Some(old) <- previous) {
            if (source.endpointIdentity != old.endpointIdentity) {
                // A different endpoint: its cursor space is not ours.
                streamEpochValue += 1
                streamIdentityValue = source.endpointIdentity
                history.clear()
                historyFloorValue = cursorValue
                lastSource = Some(source)
                return cursorValue
            }
        } else {
            streamIdentityValue = source.endpointIdentity
        }
        if (let Some(old) <- previous) {
            for ((category, detail) in categoriesBetween(old, source)) {
                recordChange(category, detail)
            }
        }
        lastSource = Some(source)
        return cursorValue
    }

    /// Categories implied by a source difference. A structure change also
    /// re-creates instances and the scene; the order is stable so evidence and
    /// test expectations do not depend on map iteration order.
    private func categoriesBetween(old: CjguiGeneratedUiObservationSource, current: CjguiGeneratedUiObservationSource): ArrayList<(String,
        String)> {
        let categories = ArrayList<(String, String)>()
        let structureChanged = current.acceptedStructureVersion != old.acceptedStructureVersion
        if (structureChanged) {
            categories.add(("STRUCTURE", "version=${current.acceptedStructureVersion}"))
        }
        if (current.candidateToken != old.candidateToken || current.candidateState != old.candidateState ||
            current.structureCandidatePending != old.structureCandidatePending) {
            categories.add(
                ("CANDIDATE", "token=${current.candidateToken} state=${current.candidateState} " +
                        "pending=${if (current.structureCandidatePending) { 1 } else { 0 }}"))
        }
        if (current.ownerRevision != old.ownerRevision || current.draftRevision != old.draftRevision) {
            categories.add(("FIELDS", "owner=${current.ownerRevision} draft=${current.draftRevision}"))
        }
        if (current.resourceRevision != old.resourceRevision || current.imageStateRevision != old.imageStateRevision) {
            categories.add(("RESOURCES", "revision=${current.resourceRevision} " + "state=${current.imageStateRevision}"))
        }
        // The named-style directory is reported on its own; it deliberately does
        // NOT imply STRUCTURE/SCENE/FIELDS, so a theme change never looks like a
        // business or structure change.
        if (current.styleRevision != old.styleRevision) {
            categories.add(("STYLES", "revision=${current.styleRevision}"))
        }
        if (current.effectFacts != old.effectFacts) {
            // The bounded change stream carries only the category signal. The
            // potentially multi-line facts are re-read from the guarded section.
            categories.add(("EFFECTS", "changed"))
        }
        if (current.platformFacts != old.platformFacts) {
            categories.add(("PLATFORM", "changed"))
        }
        if (current.bindingRevision != old.bindingRevision) {
            categories.add(("BINDINGS", "revision=${current.bindingRevision}"))
        }
        if (structureChanged || current.instanceRevision != old.instanceRevision) {
            categories.add(("INSTANCES", "revision=${current.instanceRevision}"))
        }
        if (structureChanged || current.acceptedSceneVersion != old.acceptedSceneVersion || current.geometryRevision != old
            .geometryRevision || current.interactionRevision != old.interactionRevision) {
            categories.add(
                ("SCENE", "scene=${current.acceptedSceneVersion} " +
                        "geometry=${current.geometryRevision} interaction=${current.interactionRevision}"))
        }
        return categories
    }

    private func recordChange(category: String, detail: String): Unit {
        cursorValue += 1
        history.add(CjguiGeneratedUiObservationChange(cursorValue, category, detail))
        while (history.size > historyLimit) {
            let expired = history[0]
            let _ = history.remove(at: 0)
            historyFloorValue = expired.cursor
        }
    }

    /// Whether a client at (streamEpoch, cursor) can be served incrementally.
    /// A stream replacement, a truncated history and a cursor from the future all
    /// ask for a fresh snapshot rather than a fabricated increment.
    public func resyncRequired(streamEpoch: Int64, cursor: Int64): Bool {
        return streamEpoch != streamEpochValue || cursor < historyFloorValue || cursor > cursorValue
    }

    /// Bounded `GET_GENERATED_UI_CHANGES` body: no tree, no fields, no geometry.
    public func changesPayload(streamEpoch: Int64, cursor: Int64): String {
        let builder = StringBuilder()
        builder.append("STREAM_EPOCH ${streamEpochValue}\n")
        builder.append("STREAM_IDENTITY ${if (streamIdentityValue.size > 0) { streamIdentityValue } else { "none" }}\n")
        builder.append("SINCE ${cursor}\n")
        builder.append("CURRENT ${cursorValue}\n")
        let resync = resyncRequired(streamEpoch, cursor)
        builder.append("RESYNC_REQUIRED ${if (resync) { 1 } else { 0 }}\n")
        if (!resync) {
            for (change in history) {
                if (change.cursor > cursor) {
                    builder.append("CHANGE ${change.cursor} ${change.category} ${change.detail}\n")
                }
            }
        }
        builder.append("END")
        return builder.toString()
    }
}

/// Prefixes every non-empty line of a section payload with one marker, so one
/// response can carry the fields, the accepted structure and the accepted
/// instances of a SINGLE provider call without a second framing layer. Each line
/// stays self-describing and the client can slice the response with a prefix.
private func snapshotSection(marker: String, payload: String): String {
    if (payload.size == 0) {
        return ""
    }
    let builder = StringBuilder()
    var first = true
    for (line in payload.split("\n")) {
        if (line.size == 0) {
            continue
        }
        if (!first) {
            builder.append("\n")
        }
        builder.append("${marker} ${line}")
        first = false
    }
    return builder.toString()
}

/// ONE section of the generated-UI snapshot, read at a GUARDED cursor.
///
/// The caller resolves the cursor FIRST and only then serializes the one
/// requested section, so an invalid cursor can never force the work of building
/// three payloads. The response carries its section name and stream identity, so
/// a client can reject a section that belongs to another stream, cursor or type
/// even when the provider did not set the revision flag.
public func cjguiGeneratedUiSectionPayload(tracker: CjguiGeneratedUiObservationTracker, section: String,
    expectedCursor: Int64, payload: String): String {
    let builder = StringBuilder()
    let current = tracker.currentCursor()
    builder.append("SECTION ${section}\n")
    builder.append("STREAM_EPOCH ${tracker.streamEpoch()}\n")
    builder.append(
        "STREAM_IDENTITY ${if (tracker.streamIdentity().size > 0) { tracker.streamIdentity() } else { "none" }}\n")
    builder.append("CURSOR ${current}\n")
    if (current != expectedCursor) {
        builder.append("SNAPSHOT_REVISION_CHANGED 1")
        return builder.toString()
    }
    var marker = ""
    if (section == "FIELDS") {
        marker = "SNAPSHOT_FIELD"
    } else if (section == "STRUCTURE") {
        marker = "SNAPSHOT_STRUCTURE"
    } else if (section == "INSTANCES") {
        marker = "SNAPSHOT_INSTANCE"
    } else if (section == "STYLES") {
        // The style-definition directory is a section of its own: a client that
        // saw a STYLES change re-reads definitions without pulling a tree.
        marker = "SNAPSHOT_STYLE"
    } else if (section == "EFFECTS") {
        // Actual renderer effect mode/reason is a separate, guarded section.
        marker = "SNAPSHOT_EFFECT"
    } else if (section == "PLATFORM") {
        marker = "SNAPSHOT_PLATFORM"
    } else {
        // An unknown section is never answered with another one.
        builder.append("SNAPSHOT_REVISION_CHANGED 1")
        return builder.toString()
    }
    builder.append("SNAPSHOT_REVISION_CHANGED 0\n")
    let encoded = snapshotSection(marker, payload)
    if (encoded.size > 0) {
        builder.append(encoded)
    }
    return builder.toString()
}

/// THE consistent generated-UI snapshot: the cursor/stream identity, the
/// separated owner/scene facts, and the field/structure/instance sections the
/// application sampled in the SAME provider call.
public func cjguiGeneratedUiSnapshotPayload(tracker: CjguiGeneratedUiObservationTracker,
    source: CjguiGeneratedUiObservationSource, fieldsPayload: String, structurePayload: String,
    instancesPayload: String, stylesPayload!: String = ""): String {
    let builder = StringBuilder()
    builder.append("STREAM_EPOCH ${tracker.streamEpoch()}\n")
    builder.append(
        "STREAM_IDENTITY ${if (tracker.streamIdentity().size > 0) { tracker.streamIdentity() } else { "none" }}\n")
    builder.append("CURSOR ${tracker.currentCursor()}\n")
    builder.append("OWNER_FIELD_REVISION ${source.ownerRevision}\n")
    builder.append("OWNER_DRAFT_REVISION ${source.draftRevision}\n")
    builder.append("BINDING_REVISION ${source.bindingRevision}\n")
    builder.append("ACCEPTED_STRUCTURE_VERSION ${source.acceptedStructureVersion}\n")
    builder.append("CANDIDATE_TOKEN ${source.candidateToken}\n")
    builder.append("CANDIDATE_STATE ${if (source.candidateState.size > 0) { source.candidateState } else { "none" }}\n")
    builder.append("WINDOW_ACCEPTED_SCENE_VERSION ${source.acceptedSceneVersion}\n")
    builder.append("WINDOW_GEOMETRY_REVISION ${source.geometryRevision}\n")
    builder.append("WINDOW_INTERACTION_REVISION ${source.interactionRevision}\n")
    builder.append("INSTANCE_REVISION ${source.instanceRevision}\n")
    builder.append("RESOURCE_REVISION ${source.resourceRevision}\n")
    builder.append("STYLE_REVISION ${source.styleRevision}\n")
    builder.append("IMAGE_RESOURCE_STATE_REVISION ${source.imageStateRevision}\n")
    builder.append("OWNER_PENDING_SCENE ${if (source.ownerPendingScene) { 1 } else { 0 }}\n")
    builder.append("STRUCTURE_CANDIDATE_PENDING ${if (source.structureCandidatePending) { 1 } else { 0 }}\n")
    let sections = ArrayList<String>()
    let effectFacts = snapshotSection("SNAPSHOT_EFFECT", source.effectFacts)
    if (effectFacts.size > 0) {
        sections.add(effectFacts)
    }
    let platformFacts = snapshotSection("SNAPSHOT_PLATFORM", source.platformFacts)
    if (platformFacts.size > 0) {
        sections.add(platformFacts)
    }
    for ((marker, payload) in [("SNAPSHOT_FIELD", fieldsPayload), ("SNAPSHOT_STRUCTURE", structurePayload),
        ("SNAPSHOT_INSTANCE", instancesPayload), ("SNAPSHOT_STYLE", stylesPayload)]) {
        let encoded = snapshotSection(marker, payload)
        if (encoded.size > 0) {
            sections.add(encoded)
        }
    }
    var index = 0
    while (index < sections.size) {
        builder.append(sections[index])
        builder.append("\n")
        index += 1
    }
    builder.append("END")
    return builder.toString()
}

// --- observation fingerprints ----------------------------------------------
// The tracker compares revisions, so the application needs cheap, stable
// fingerprints of the accepted projection. They are derived from the SAME
// accepted-instance list the external identity read publishes - never from a
// second hand-maintained counter that could drift from the real geometry.

// A bounded 30-bit FNV-1a accumulator. Cangjie integer multiplication throws on
// overflow, and a fingerprint must never take a live application down, so the
// state is masked on every step: 2^30 * 16777619 < 2^54 fits in Int64. This is a
// change detector, not a cryptographic hash.
private let CJGUI_GENERATED_UI_FNV_OFFSET: Int64 = 2166136261

private let CJGUI_GENERATED_UI_FNV_PRIME: Int64 = 16777619

private let CJGUI_GENERATED_UI_FNV_MASK: Int64 = 0x3FFFFFFF

private func fingerprintAccumulate(hash: Int64, value: Int64): Int64 {
    let state = (hash ^ (value & CJGUI_GENERATED_UI_FNV_MASK)) & CJGUI_GENERATED_UI_FNV_MASK
    return (state * CJGUI_GENERATED_UI_FNV_PRIME) & CJGUI_GENERATED_UI_FNV_MASK
}

private func fingerprintMix(value: Int64): Int64 {
    var hash = fingerprintAccumulate(CJGUI_GENERATED_UI_FNV_OFFSET, value)
    var index = 0
    while (index < 8) {
        hash = fingerprintAccumulate(hash, (value >> (index * 8)) & 0xFF)
        index += 1
    }
    return hash
}

private func fingerprintText(text: String): Int64 {
    var hash = CJGUI_GENERATED_UI_FNV_OFFSET
    for (byte in text.toArray()) {
        hash = fingerprintAccumulate(hash, Int64(byte))
    }
    return hash
}

private func cjguiBackdropIdHasSeparator(text: String): Bool {
    let bytes = text.toArray()
    let marker = "-backdrop-".toArray()
    if (bytes.size < marker.size) { return false }
    var start = 0
    while (start + marker.size <= bytes.size) {
        var index = 0
        var matched = true
        while (index < marker.size) {
            if (bytes[start + index] != marker[index]) {
                matched = false
                break
            }
            index += 1
        }
        if (matched) { return true }
        start += 1
    }
    return false
}

/// Bounded public semantic identity for a framework-generated layer backdrop.
/// Declaration names are never truncated: a long or separator-bearing host/layer
/// pair is represented by fingerprints of a length-prefixed tuple, plus its
/// sibling ordinal. Length-prefixing keeps distinct pairs distinct even when
/// simple concatenation would spell the same string (`a` / `x-backdrop-y` versus
/// `a-backdrop-x` / `y`). Where the readable spelled form is unambiguous and
/// fits the 64-character contract, it is kept.
func cjguiBoundedLayerBackdropSemanticId(hostSemanticId: String, layerId: String,
    ordinal: Int64): String {
    let full = "${hostSemanticId}-backdrop-${layerId}"
    if (full.size <= 64 && !cjguiBackdropIdHasSeparator(hostSemanticId)) { return full }
    let canonical = "${hostSemanticId.size}:${hostSemanticId}|${layerId.size}:${layerId}"
    let first = fingerprintText(canonical)
    let second = fingerprintText("${canonical}|sibling")
    return "backdrop-${first}-${second}-${ordinal}"
}

/// Fingerprint of what the window ACCEPTED as the generated geometry: the
/// declared keys with their node identity and bounds. A resize changes it even
/// when the structure version does not.
public func cjguiGeneratedUiGeometryRevision(instances: ArrayList<CjguiGeneratedUiAcceptedInstance>): Int64 {
    var hash = CJGUI_GENERATED_UI_FNV_OFFSET & CJGUI_GENERATED_UI_FNV_MASK
    for (instance in instances) {
        hash = fingerprintAccumulate(hash, fingerprintText(instance.key))
        hash = fingerprintAccumulate(hash, fingerprintMix(instance.nodeId))
        hash = fingerprintAccumulate(hash, fingerprintMix(instance.bounds.x))
        hash = fingerprintAccumulate(hash, fingerprintMix(instance.bounds.y))
        hash = fingerprintAccumulate(hash, fingerprintMix(instance.bounds.width))
        hash = fingerprintAccumulate(hash, fingerprintMix(instance.bounds.height))
        hash = fingerprintAccumulate(hash, fingerprintMix(if (instance.visible) {
            1
        } else {
            0
        }))
    }
    return hash
}

/// Fingerprint of the key -> owner bindings, WITHOUT node identity and WITHOUT
/// counting unbound elements: a pure re-layout that adds a label (no field, no
/// action) must not report a rebind, while the same declared key pointing at a
/// different owner field must. The number of BOUND elements is mixed in, so
/// adding or removing a bound element changes the revision too.
public func cjguiGeneratedUiBindingRevision(instances: ArrayList<CjguiGeneratedUiAcceptedInstance>): Int64 {
    var hash = CJGUI_GENERATED_UI_FNV_OFFSET
    var bound: Int64 = 0
    for (instance in instances) {
        if (instance.fieldId.size == 0 && instance.actionName.size == 0) {
            continue
        }
        bound += 1
        hash = hash ^ fingerprintText(
            "${instance.key}|${instance.elementKey}|${instance.role}|" +
                "${instance.fieldId}|${instance.actionName}|${instance.ownerTargetResourceId}")
    }
    return hash ^ fingerprintMix(bound)
}

/// Fingerprint of the accepted instance IDENTITY set (which declared keys exist
/// and what node identity each one owns).
public func cjguiGeneratedUiInstanceRevision(instances: ArrayList<CjguiGeneratedUiAcceptedInstance>): Int64 {
    var hash = CJGUI_GENERATED_UI_FNV_OFFSET
    for (instance in instances) {
        hash = hash ^ fingerprintText(instance.key)
        hash = hash ^ fingerprintMix(instance.nodeId)
        hash = hash ^ fingerprintText(
            "${instance.controlRole}|${instance.controlRowKey}|" +
                "${instance.controlParentKey}|${instance.controlSelected}|${instance.controlExpandable}|" +
                "${instance.controlExpanded}|${instance.controlEnabled}|${instance.controlLevel}|${instance.label}")
    }
    return hash
}
