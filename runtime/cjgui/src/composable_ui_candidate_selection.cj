package cjgui

import std.collection.*
import std.env.*

/// Experimental proposal for one scene candidate. Source provenance and the
/// proposed target remain separate; this value is neither an installation nor
/// input authorization. Providers freeze it before constructing decorations.
public class CjguiComposableUiCandidateSelectionProjection {
    public let sourceCompletion: ?CjguiInstalledSelectionCompletion
    public let selection: CjguiSourceSelectionSnapshot
    public let semantic: CjguiTextSelectionTicket
    public let mappingIdentity: String
    public let targetNodeId: Int64
    public let targetResourceId: Int64
    public let targetNodeKind: Int64
    public let targetBody: String
    public let localAnchor16: Int64
    public let localFocus16: Int64
    public let localCaretByte: Int64
    public let affinity: UInt32

    public init(source: ?CjguiInstalledSelectionCompletion, selection: CjguiSourceSelectionSnapshot,
        semantic: CjguiTextSelectionTicket, mappingIdentity: String,
        targetNodeId: Int64, targetResourceId: Int64, targetNodeKind: Int64, body: String,
        localAnchor16: Int64, localFocus16: Int64, localCaretByte: Int64,
        affinity!: UInt32 = 2u32) {
        this.sourceCompletion = source; this.selection = selection; this.semantic = semantic
        this.mappingIdentity = mappingIdentity; this.targetNodeId = targetNodeId
        this.targetResourceId = targetResourceId; this.targetNodeKind = targetNodeKind
        this.targetBody = body; this.localAnchor16 = localAnchor16; this.localFocus16 = localFocus16
        this.localCaretByte = localCaretByte; this.affinity = affinity
    }
}

/// None explicitly means no candidate caret or input migration. Initial,
/// unfocused scenes need no invented receipt. Unprovided legacy consumers keep
/// their existing behavior and get a frozen copy of the accepted caret.
public interface CjguiComposableUiCandidateSelectionProvider {
    func candidateSelectionProjection(): ?CjguiComposableUiCandidateSelectionProjection
}

// Frozen before preparation; acceptance publishes exactly this candidate key.
// These are identity scalars, never coordinates recovered from a later mirror.
func cjguiCandidateCaretInstalledOrigin(value: CjguiComposableUiCandidateSelectionProjection,
    binding: UInt64, session: UInt64, newTransfer: Bool): Array<Int64> {
    let none = Array<Int64>(16, repeat: 0)
    // B has no installation receipt while it is being prepared. Native attaches
    // its actual receipt only after that same candidate has committed.
    if (newTransfer) { return none }
    let source = match (value.sourceCompletion) { case Some(v) => v; case None => return none }
    let start = if (value.localAnchor16 <= value.localFocus16) { value.localAnchor16 } else { value.localFocus16 }
    let end = if (value.localAnchor16 >= value.localFocus16) { value.localAnchor16 } else { value.localFocus16 }
    // An ordinary completion describes THIS target, not the previous accepted
    // selection. Global direction remains frozen; a clipped range may collapse
    // locally, but a noncollapsed local range cannot reverse that direction.
    if (!source.matches(value.selection, value.semantic, binding, session) ||
        source.targetNodeId != value.targetNodeId || source.targetResourceId != value.targetResourceId ||
        source.targetNodeKind != value.targetNodeKind || source.targetBody != value.targetBody ||
        source.targetSelectionStart16 != start || source.targetSelectionEnd16 != end ||
        (value.localAnchor16 < value.localFocus16 && value.selection.anchorByte >= value.selection.focusByte) ||
        (value.localAnchor16 > value.localFocus16 && value.selection.anchorByte <= value.selection.focusByte)) { return none }
    return [Int64(source.transferId), Int64(source.rendererSessionGeneration), Int64(source.windowInstanceToken),
        Int64(source.targetBindingEpoch), source.targetSceneVersion, source.targetProjectionVersion,
        source.targetNodeId, source.targetResourceId, source.targetNodeKind, Int64(source.targetProxyGeneration),
        Int64(source.targetSelectionRevision), source.sourceSelection.version, source.sourceSelection.revision,
        value.localAnchor16, value.localFocus16, 1]
}

func cjguiCandidateCaretIdentity(value: CjguiComposableUiCandidateSelectionProjection,
    window: UInt64, binding: UInt64): Array<UInt64> {
    let t = value.semantic; let s = value.selection
    return [window, binding, UInt64(t.contextEpoch), UInt64(t.mirrorRevision),
        UInt64(t.contentVersion), UInt64(t.sourceVersion), UInt64(t.selectionRevision),
        UInt64(s.sessionEpoch), UInt64(s.version), UInt64(s.revision),
        UInt64(s.anchorByte), UInt64(s.focusByte)]
}

class CjguiCandidateSelectionDeclaration {
    let projection: ?CjguiComposableUiCandidateSelectionProjection
    init(projection: ?CjguiComposableUiCandidateSelectionProjection) { this.projection = projection }
}

// Installed receipts deliberately do not participate in proposal equality:
// accepting the same proposal produces a successor receipt, not new geometry.
// Mapping and input responsibility still change even when node pixels match.
func cjguiSameCandidateSelection(previous: ?CjguiCandidateSelectionDeclaration,
    candidate: ?CjguiCandidateSelectionDeclaration): Bool {
    if (previous.isNone() || candidate.isNone()) { return previous.isNone() && candidate.isNone() }
    let old = previous.getOrThrow().projection
    let next = candidate.getOrThrow().projection
    if (old.isNone() || next.isNone()) { return old.isNone() && next.isNone() }
    let a = old.getOrThrow(); let b = next.getOrThrow()
    return cjguiSameSourceChoice(a.selection, b.selection) &&
        a.semantic.contextEpoch == b.semantic.contextEpoch && a.semantic.mirrorRevision == b.semantic.mirrorRevision &&
        a.semantic.contentVersion == b.semantic.contentVersion && a.semantic.sourceVersion == b.semantic.sourceVersion &&
        a.semantic.selectionRevision == b.semantic.selectionRevision && a.mappingIdentity == b.mappingIdentity &&
        a.targetNodeId == b.targetNodeId && a.targetResourceId == b.targetResourceId &&
        a.targetNodeKind == b.targetNodeKind && a.targetBody == b.targetBody &&
        a.localAnchor16 == b.localAnchor16 && a.localFocus16 == b.localFocus16 &&
        a.localCaretByte == b.localCaretByte && a.affinity == b.affinity
}

/// The accepted projection and the install policy relative to its source.
/// This state retains lineage and diagnostics; installing an actual native
/// selection remains the window's transaction.
class CjguiWindowCandidateSelectionState {
    private var accepted: ?CjguiCandidateSelectionDeclaration = None
    private let leaves = ArrayList<String>()

    func current(): ?CjguiCandidateSelectionDeclaration { return accepted }

    func matchesAccepted(candidate: ?CjguiCandidateSelectionDeclaration): Bool {
        return cjguiSameCandidateSelection(accepted, candidate)
    }

    func publish(candidate: ?CjguiCandidateSelectionDeclaration, focusSuperseded!: Bool = false): Unit {
        accepted = if (focusSuperseded) { None } else { candidate }
    }

    private func tracePassiveSelectionLeaf(leaf: String,
        value: CjguiComposableUiCandidateSelectionProjection, sessionToken: UInt64): Unit {
        if (getVariable("CJGUI_TRACE_IME_PUMP") != Some("1")) { return }
        for (seen in leaves) { if (seen == leaf) { return } }
        if (leaves.size >= 16) { return }
        leaves.add(leaf)
        let oldMirror = match (value.sourceCompletion) { case Some(v) => v.semantic.mirrorRevision; case None => -1 }
        let oldContext = match (value.sourceCompletion) { case Some(v) => v.semantic.contextEpoch; case None => -1 }
        let oldTransfer = match (value.sourceCompletion) { case Some(v) => v.transferId; case None => 0u64 }
        getStdOut().writeln("CJGUI_PASSIVE_SELECTION mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
            "session=${sessionToken} leaf=${leaf} source_transfer=${oldTransfer} " +
            "owner_version=${value.selection.version} owner_revision=${value.selection.revision} " +
            "old_context=${oldContext} context=${value.semantic.contextEpoch} " +
            "old_mirror=${oldMirror} mirror=${value.semantic.mirrorRevision} " +
            "node=${value.targetNodeId} local_anchor16=${value.localAnchor16} local_focus16=${value.localFocus16}")
        getStdOut().flush()
    }

    func needsInstall(value: CjguiComposableUiCandidateSelectionProjection,
        ownerHandoffCurrent: Bool, sessionToken: UInt64): Bool {
        let previous: ?CjguiComposableUiCandidateSelectionProjection = match (accepted) {
            case Some(result) => result.projection
            case None => None
        }
        if (ownerHandoffCurrent) {
            return true
        }
        let source = match (value.sourceCompletion) {
            case Some(result) => result;
            case None => tracePassiveSelectionLeaf("source_missing_no_install", value, sessionToken); return false
        }
        let needs = previous.isNone() || previous.getOrThrow().mappingIdentity != value.mappingIdentity ||
            source.targetNodeId != value.targetNodeId || source.targetResourceId != value.targetResourceId ||
            source.targetNodeKind != value.targetNodeKind || source.targetBody != value.targetBody ||
            source.targetSelectionStart16 != min(value.localAnchor16, value.localFocus16) ||
            source.targetSelectionEnd16 != max(value.localAnchor16, value.localFocus16)
        let semanticChanged = source.semantic.contextEpoch != value.semantic.contextEpoch ||
            source.semantic.mirrorRevision != value.semantic.mirrorRevision ||
            source.semantic.contentVersion != value.semantic.contentVersion ||
            source.semantic.sourceVersion != value.semantic.sourceVersion ||
            source.semantic.selectionRevision != value.semantic.selectionRevision
        tracePassiveSelectionLeaf(if (needs) { "install_required" }
            else if (semanticChanged) { "semantic_changed_no_install" } else { "reuse_same_semantic" }, value,
            sessionToken)
        return needs
    }
}
