package cjgui

import std.collection.*
import std.overflow.*

/// A caller-owned, value-only component scope.  It is deliberately separate
/// from a business resource, semantic label or window session: those values
/// retain their existing ownership while this scope names one reusable UI
/// instance below a single window build context.
public class CjguiComposableUiIdentityScope {
    private let canonicalPathValue: String
    private let diagnosticPathValue: String
    private let validValue: Bool

    public init(scopeKey: String) {
        this.canonicalPathValue = segmentFor(scopeKey)
        this.diagnosticPathValue = scopeKey
        this.validValue = validSegment(scopeKey)
    }

    private init(canonicalPath: String, diagnosticPath: String, valid: Bool) {
        this.canonicalPathValue = canonicalPath
        this.diagnosticPathValue = diagnosticPath
        this.validValue = valid
    }

    /// A child may reuse every local key from its siblings without relying on
    /// construction order or a caller-reserved numeric range.
    public func child(localKey: String): CjguiComposableUiIdentityScope {
        let childValid = validValue && validSegment(localKey) && canonicalPathValue.size + localKey.size + 8 <= 256
        return CjguiComposableUiIdentityScope(
            "${canonicalPathValue}/${segmentFor(localKey)}",
            if (diagnosticPathValue.size > 0) {
                "${diagnosticPathValue}--${localKey}"
            } else {
                localKey
            },
            childValid
        )
    }

    public func local(localKey: String): CjguiComposableUiIdentity {
        return CjguiComposableUiIdentity(this, localKey)
    }

    /// Places another scope below this one. Materialised rows that an
    /// application source declares with its own local scope are mounted once
    /// per region, so their identities must carry the region scope instead of
    /// colliding across two independent mounts in one window.
    func prefixed(inner: CjguiComposableUiIdentityScope): CjguiComposableUiIdentityScope {
        return CjguiComposableUiIdentityScope(
            "${canonicalPathValue}/${inner.canonicalPathValue}",
            if (diagnosticPathValue.size > 0) {
                "${diagnosticPathValue}--${inner.diagnosticPathValue}"
            } else {
                inner.diagnosticPathValue
            },
            validValue && inner.isValid() && canonicalPathValue.size + inner.canonicalPathValue.size + 1 <= 256
        )
    }

    func canonicalPath(): String {
        return canonicalPathValue
    }
    func diagnosticPath(): String {
        return diagnosticPathValue
    }
    func isValid(): Bool {
        return validValue
    }

    static func validSegment(value: String): Bool {
        if (value.size == 0 || value.size > 96 || !value.isAscii()) {
            return false
        }
        for (byte in value) {
            let isLetter = (byte >= b'a' && byte <= b'z') || (byte >= b'A' && byte <= b'Z')
            let isDigit = byte >= b'0' && byte <= b'9'
            if (!isLetter && !isDigit && byte != b'_' && byte != b'-') {
                return false
            }
        }
        return true
    }

    private static func segmentFor(value: String): String {
        return "${value.size}:${value}"
    }
}

/// A local identity is pure Cangjie data. It cannot carry a native object or
/// select a domain resource; the window registry resolves it only while a
/// candidate component tree is being assembled.
public class CjguiComposableUiIdentity {
    private let scopeValue: CjguiComposableUiIdentityScope
    private let localKeyValue: String

    public init(scope: CjguiComposableUiIdentityScope, localKey: String) {
        this.scopeValue = scope
        this.localKeyValue = localKey
    }

    func canonicalKey(): String {
        return "${scopeValue.canonicalPath()}/${localKeyValue.size}:${localKeyValue}"
    }

    func diagnosticKey(): String {
        return if (scopeValue.diagnosticPath().size > 0) {
            "${scopeValue.diagnosticPath()}--${localKeyValue}"
        } else {
            localKeyValue
        }
    }

    func diagnosticScope(): String {
        return scopeValue.diagnosticPath()
    }
    func localKey(): String {
        return localKeyValue
    }

    func materializedContentIdentity(): CjguiComposableUiIdentity {
        return scopeValue.child(localKeyValue).local("materialized")
    }

    func rebased(prefix: CjguiComposableUiIdentityScope): CjguiComposableUiIdentity {
        return CjguiComposableUiIdentity(prefix.prefixed(scopeValue), localKeyValue)
    }

    func nodeReference(): CjguiComposableUiNodeReference {
        return CjguiComposableUiNodeReference.scoped(scopeValue, localKeyValue)
    }

    func isValid(): Bool {
        return scopeValue.isValid() && CjguiComposableUiIdentityScope.validSegment(localKeyValue) &&
            canonicalKey().size <= 384
    }
}

/// A value-only declaration that names a component node within the current
/// window candidate. It deliberately accepts either an existing manual node
/// ID or the same scope/key vocabulary used by reusable components; it never
/// carries a native handle, a window lookup table, or business ownership.
public class CjguiComposableUiNodeReference {
    private let manualNodeIdValue: Int64
    private let scopedIdentityValue: ?CjguiComposableUiIdentity

    private init(manualNodeId: Int64, scopedIdentity: ?CjguiComposableUiIdentity) {
        this.manualNodeIdValue = manualNodeId
        this.scopedIdentityValue = scopedIdentity
    }

    public static func manual(nodeId: Int64): CjguiComposableUiNodeReference {
        return CjguiComposableUiNodeReference(nodeId, None)
    }

    public static func scoped(scope: CjguiComposableUiIdentityScope, localKey: String): CjguiComposableUiNodeReference {
        return CjguiComposableUiNodeReference(-1, Some(scope.local(localKey)))
    }

    func manualNodeId(): Int64 {
        return manualNodeIdValue
    }

    func scopedIdentity(): ?CjguiComposableUiIdentity {
        return scopedIdentityValue
    }

    func isValid(): Bool {
        if (let Some(identity) <- scopedIdentityValue) {
            return identity.isValid()
        }
        return manualNodeIdValue >= 0
    }

    func missingIssue(): String {
        if (let Some(identity) <- scopedIdentityValue) {
            if (identity.isValid()) {
                return "identity_reference_missing_scope_${identity.diagnosticScope()}_key_${identity.localKey()}"
            }
        }
        return "identity_reference_invalid"
    }
}

private class CjguiComposableUiIdentityEntry {
    let canonicalKey: String
    let diagnosticKey: String
    let nodeId: Int64
    let reference: CjguiComposableUiNodeReference

    init(canonicalKey: String, diagnosticKey: String, nodeId: Int64,
        reference: CjguiComposableUiNodeReference) {
        this.canonicalKey = canonicalKey
        this.diagnosticKey = diagnosticKey
        this.nodeId = nodeId
        this.reference = reference
    }
}

/// Per-window candidate registry for scoped component identities. The
/// accepted table is bounded by the native scene capacity; it contains only
/// identities in the live accepted tree, never a process-wide history. A
/// monotonic scalar generation supplies a fresh layout node ID when a removed
/// key later returns, while scene/projection generations continue to reject
/// delayed input from the removed declaration.
/// Layout node ids at or above this value are VIRTUAL ids the identity
/// registry assigned to scoped component identities; they are not real
/// allocated node ids and must not be used as manual node references.
public let CJGUI_COMPOSABLE_UI_FIRST_SCOPED_NODE_ID: Int64 = 8000000000000000000

public class CjguiComposableUiIdentityRegistry {
    private static let firstScopedNodeId: Int64 = CJGUI_COMPOSABLE_UI_FIRST_SCOPED_NODE_ID
    private static let maximumScopedIdentityCount: Int64 = 1024

    private let acceptedEntries: ArrayList<CjguiComposableUiIdentityEntry>
    private let acceptedByKey: HashMap<String, Int64>
    private let candidateEntries: ArrayList<CjguiComposableUiIdentityEntry>
    private let candidateByKey: HashMap<String, Int64>
    private let candidateManualNodeIds: HashMap<Int64, String>
    private var candidateRootValue: ?CjguiComposableUiNode
    private var nextScopedNodeIdValue: Int64
    private var candidateNextScopedNodeId: Int64
    private var candidateOpenValue: Bool
    private var candidateResolvedValue: Bool
    private var candidatePreparedValue: Bool
    private var issueValue: String

    public init() {
        this.acceptedEntries = ArrayList<CjguiComposableUiIdentityEntry>()
        this.acceptedByKey = HashMap<String, Int64>()
        this.candidateEntries = ArrayList<CjguiComposableUiIdentityEntry>()
        this.candidateByKey = HashMap<String, Int64>()
        this.candidateManualNodeIds = HashMap<Int64, String>()
        this.candidateRootValue = None
        this.nextScopedNodeIdValue = CjguiComposableUiIdentityRegistry.firstScopedNodeId
        this.candidateNextScopedNodeId = CjguiComposableUiIdentityRegistry.firstScopedNodeId
        this.candidateOpenValue = false
        this.candidateResolvedValue = false
        this.candidatePreparedValue = false
        this.issueValue = ""
    }

    /// Opens one candidate tree. All mapping mutation stays provisional until
    /// the window has accepted its Cangjie and native scene transaction.
    public func beginCandidate(): Bool {
        if (candidateOpenValue || candidatePreparedValue) {
            issueValue = "identity_candidate_already_open"
            return false
        }
        candidateEntries.clear()
        candidateByKey.clear()
        candidateManualNodeIds.clear()
        candidateRootValue = None
        candidateNextScopedNodeId = nextScopedNodeIdValue
        candidateOpenValue = true
        candidateResolvedValue = false
        issueValue = ""
        return true
    }

    /// Resolves every scoped declaration in the candidate root. Repeated
    /// local keys in one scope and manual/scoped numeric collisions fail with
    /// a precise scoped diagnostic before native staging can begin.
    public func resolveCandidate(root: CjguiComposableUiNode): String {
        if (!candidateOpenValue || candidateResolvedValue) {
            issueValue = "identity_candidate_not_open"
            return issueValue
        }
        candidateRootValue = Some(root)
        let _ = resolveNode(root, candidateManualNodeIds)
        validateManualCollisions()
        resolveAvailableReferences(root)
        candidateResolvedValue = true
        return issueValue
    }

    /// Variable-list rows are declared only after layout has narrowed the
    /// visible range. They join the same still-open candidate as the root;
    /// no screen-off row is constructed merely to obtain an identity.
    public func resolveDynamicNode(root: CjguiComposableUiNode): String {
        if (!candidateOpenValue || !candidateResolvedValue || candidatePreparedValue) {
            issueValue = "identity_dynamic_candidate_not_open"
            return issueValue
        }
        let _ = resolveNode(root, candidateManualNodeIds)
        validateManualCollisions()
        resolveAvailableReferences(root)
        return issueValue
    }

    /// Switch the candidate root to the window-owned declaration snapshot
    /// after its caller object has supplied any command IDs. The identity map
    /// remains the same transaction; only future dynamic materialisation and
    /// accepted projection ownership move to the isolated tree.
    public func replaceCandidateRoot(root: CjguiComposableUiNode): String {
        if (!candidateOpenValue || !candidateResolvedValue || candidatePreparedValue) {
            issueValue = "identity_candidate_root_replace_not_open"
            return issueValue
        }
        candidateRootValue = Some(root)
        resolveAvailableReferences(root)
        return issueValue
    }

    /// Materialisation may attach its row subtrees only after their bounded
    /// range is known. Revisit deferred root references then, without
    /// resolving identities a second time or constructing screen-off rows.
    public func resolveAvailableReferences(): String {
        if (!candidateOpenValue || !candidateResolvedValue || candidatePreparedValue) {
            issueValue = "identity_reference_candidate_not_open"
            return issueValue
        }
        if (let Some(root) <- candidateRootValue) {
            resolveAvailableReferences(root)
        } else {
            issueValue = "identity_reference_candidate_root_missing"
        }
        return issueValue
    }

    /// Completes the Cangjie-only candidate phase. The caller must follow a
    /// successful prepare with exactly one commit or rollback.
    public func prepareCandidate(): Bool {
        if (!candidateOpenValue || !candidateResolvedValue) {
            issueValue = "identity_candidate_not_resolved"
            return false
        }
        if (let Some(root) <- candidateRootValue) {
            resolveRequiredReferences(root)
        } else {
            issueValue = "identity_reference_candidate_root_missing"
        }
        candidateOpenValue = false
        candidatePreparedValue = issueValue.size == 0
        return candidatePreparedValue
    }

    /// Promotes only the current live candidate. Removed keys release their
    /// registry entry; their old scene identity remains protected by the
    /// existing projection-version and target checks, and a later rebuild
    /// receives a fresh generated node ID.
    public func commitCandidate(): Unit {
        if (!candidatePreparedValue) {
            issueValue = "identity_candidate_not_prepared"
            return
        }
        acceptedEntries.clear()
        acceptedByKey.clear()
        for (entry in candidateEntries) {
            acceptedByKey.add(entry.canonicalKey, acceptedEntries.size)
            acceptedEntries.add(entry)
        }
        nextScopedNodeIdValue = candidateNextScopedNodeId
        clearCandidate()
        issueValue = ""
    }

    /// Leaves the accepted mapping untouched. The unaccepted candidate has no
    /// native target and does not consume a generation.
    public func rollbackCandidate(): Unit {
        clearCandidate()
    }

    /// A closed window owns no live scoped declaration. Clear both accepted
    /// and candidate values so a reopened native session starts a new,
    /// independent identity generation.
    public func clear(): Unit {
        acceptedEntries.clear()
        acceptedByKey.clear()
        candidateEntries.clear()
        candidateByKey.clear()
        candidateManualNodeIds.clear()
        candidateRootValue = None
        nextScopedNodeIdValue = CjguiComposableUiIdentityRegistry.firstScopedNodeId
        candidateNextScopedNodeId = CjguiComposableUiIdentityRegistry.firstScopedNodeId
        candidateOpenValue = false
        candidateResolvedValue = false
        candidatePreparedValue = false
        issueValue = ""
    }

    public func liveCount(): Int64 {
        return acceptedEntries.size
    }
    public func candidateCount(): Int64 {
        return candidateEntries.size
    }

    /// Resolve a reference only while the current candidate is completely
    /// prepared.  Consumers such as command declarations use this after
    /// layout, before the candidate becomes visible, and must never cause a
    /// second identity-allocation pass merely to obtain a target node.
    func candidateNodeIdForReference(reference: CjguiComposableUiNodeReference): Int64 {
        if (!candidatePreparedValue || !reference.isValid()) {
            return -1
        }
        if (let Some(identity) <- reference.scopedIdentity()) {
            if (let Some(index) <- candidateByKey.get(identity.canonicalKey())) {
                return candidateEntries[index].nodeId
            }
            return -1
        }
        let manualNodeId = reference.manualNodeId()
        if (let Some(_) <- candidateManualNodeIds.get(manualNodeId)) {
            return manualNodeId
        }
        return -1
    }

    /// Resolve a reference against the accepted mapping.  This deliberately
    /// has no candidate fallback: delayed menu and shortcut callbacks may
    /// only address the generation currently owned by the accepted scene.
    func acceptedNodeIdForReference(reference: CjguiComposableUiNodeReference): Int64 {
        if (!reference.isValid()) {
            return -1
        }
        if (let Some(identity) <- reference.scopedIdentity()) {
            if (let Some(index) <- acceptedByKey.get(identity.canonicalKey())) {
                return acceptedEntries[index].nodeId
            }
            return -1
        }
        return reference.manualNodeId()
    }

    // Numeric scoped IDs are transport identities, never manual references.
    // Export the immutable declaration from this accepted generation only.
    func referenceForAcceptedNode(nodeId: Int64): ?CjguiComposableUiNodeReference {
        if (nodeId < 0) { return None }
        for (entry in acceptedEntries) {
            if (entry.nodeId == nodeId) { return Some(entry.reference) }
        }
        return if (nodeId < CjguiComposableUiIdentityRegistry.firstScopedNodeId) {
            Some(CjguiComposableUiNodeReference.manual(nodeId))
        } else { None }
    }

    public func liveRetainedStringBytes(): Int64 {
        return retainedIdentityStringBytes(acceptedEntries)
    }
    public func candidateRetainedStringBytes(): Int64 {
        return retainedIdentityStringBytes(candidateEntries)
    }
    public func lastIssue(): String {
        return issueValue
    }

    private func retainedIdentityStringBytes(entries: ArrayList<CjguiComposableUiIdentityEntry>): Int64 {
        var total: Int64 = 0
        for (entry in entries) {
            total = total.saturatingAdd(entry.canonicalKey.size).saturatingAdd(entry.diagnosticKey.size)
        }
        return total
    }

    private func resolveNode(node: CjguiComposableUiNode, manualNodeIds: HashMap<Int64, String>): Bool {
        if (let Some(identity) <- node.scopedIdentity()) {
            if (!identity.isValid()) {
                issueValue = "identity_invalid_scope_or_key"
                return false
            }
            let canonicalKey = identity.canonicalKey()
            if (let Some(_) <- candidateByKey.get(canonicalKey)) {
                issueValue = identityIssue("identity_duplicate", identity)
                return false
            }
            // Candidate size, rather than just fresh allocation, is the
            // public upper bound. A new declaration may appear before 1,024
            // accepted keys, so reusing an old mapping cannot be allowed to
            // append the 1,025th candidate entry.
            if (candidateEntries.size >= CjguiComposableUiIdentityRegistry.maximumScopedIdentityCount) {
                issueValue = "identity_capacity_scope_key_${identity.diagnosticKey()}"
                return false
            }
            let nodeId = if (let Some(existingIndex) <- acceptedByKey.get(canonicalKey)) {
                acceptedEntries[existingIndex].nodeId
            } else {
                allocateCandidateNodeId(identity.diagnosticKey())
            }
            if (nodeId < 0) {
                return false
            }
            candidateByKey.add(canonicalKey, candidateEntries.size)
            candidateEntries.add(CjguiComposableUiIdentityEntry(canonicalKey, identity.diagnosticKey(), nodeId, identity.nodeReference()))
            node.nodeId = nodeId
        } else {
            // Preserve legacy numeric IDs unchanged. The later canonical
            // duplicate check still diagnoses two manual nodes exactly as it
            // did before scoped composition existed.
            if (node.nodeId >= 0) {
                let _ = manualNodeIds.add(node.nodeId, node.semanticId)
            }
        }
        for (child in node.children()) {
            if (!resolveNode(child, manualNodeIds)) {
                return false
            }
        }
        return true
    }

    private func allocateCandidateNodeId(diagnosticKey: String): Int64 {
        if (candidateEntries.size >= CjguiComposableUiIdentityRegistry.maximumScopedIdentityCount ||
            candidateNextScopedNodeId >= 8999999999999998976) {
            issueValue = "identity_capacity_scope_key_${diagnosticKey}"
            return -1
        }
        let allocated = candidateNextScopedNodeId
        candidateNextScopedNodeId += 1
        return allocated
    }

    private func validateManualCollisions(): Unit {
        if (issueValue.size > 0) {
            return
        }
        for (entry in candidateEntries) {
            if (let Some(_) <- candidateManualNodeIds.get(entry.nodeId)) {
                issueValue = "identity_manual_scope_key_${entry.diagnosticKey}"
                return
            }
        }
    }

    /// Resolve the references that are already present in the candidate. A
    /// root layer is allowed to name a visible virtual row that has not been
    /// built yet, so absence is deferred to `prepareCandidate`; malformed
    /// declarations still fail immediately and safely.
    private func resolveAvailableReferences(node: CjguiComposableUiNode): Unit {
        if (issueValue.size > 0) {
            return
        }
        if (let Some(reference) <- node.layerAnchorReference()) {
            let resolved = resolveReference(reference)
            if (issueValue.size > 0) {
                return
            }
            if (resolved >= 0) {
                node.resolveLayerAnchorNodeId(resolved)
            }
        }
        if (let Some(reference) <- node.layerInitialFocusReference()) {
            let resolved = resolveReference(reference)
            if (issueValue.size > 0) {
                return
            }
            if (resolved >= 0) {
                node.resolveLayerInitialFocusNodeId(resolved)
            }
        }
        for (child in node.children()) {
            resolveAvailableReferences(child)
            if (issueValue.size > 0) {
                return
            }
        }
    }

    /// The acceptance boundary is strict: a referenced declaration must be
    /// in this live candidate. There is no fallback to the previous scene,
    /// an arbitrary layout node, or a process-global identity table.
    private func resolveRequiredReferences(node: CjguiComposableUiNode): Unit {
        if (issueValue.size > 0) {
            return
        }
        if (let Some(reference) <- node.layerAnchorReference()) {
            let resolved = resolveReference(reference)
            if (issueValue.size > 0) {
                return
            }
            if (resolved < 0) {
                issueValue = reference.missingIssue()
                return
            }
            node.resolveLayerAnchorNodeId(resolved)
        }
        if (let Some(reference) <- node.layerInitialFocusReference()) {
            let resolved = resolveReference(reference)
            if (issueValue.size > 0) {
                return
            }
            if (resolved < 0) {
                issueValue = reference.missingIssue()
                return
            }
            node.resolveLayerInitialFocusNodeId(resolved)
        }
        for (child in node.children()) {
            resolveRequiredReferences(child)
            if (issueValue.size > 0) {
                return
            }
        }
    }

    private func resolveReference(reference: CjguiComposableUiNodeReference): Int64 {
        if (!reference.isValid()) {
            issueValue = "identity_reference_invalid"
            return -1
        }
        if (let Some(identity) <- reference.scopedIdentity()) {
            if (let Some(index) <- candidateByKey.get(identity.canonicalKey())) {
                return candidateEntries[index].nodeId
            }
            return -1
        }
        let manualNodeId = reference.manualNodeId()
        if (let Some(_) <- candidateManualNodeIds.get(manualNodeId)) {
            return manualNodeId
        }
        return -1
    }

    private func clearCandidate(): Unit {
        candidateEntries.clear()
        candidateByKey.clear()
        candidateManualNodeIds.clear()
        candidateRootValue = None
        candidateOpenValue = false
        candidateResolvedValue = false
        candidatePreparedValue = false
        candidateNextScopedNodeId = nextScopedNodeIdValue
    }

    private func identityIssue(prefix: String, identity: CjguiComposableUiIdentity): String {
        return "${prefix}_scope_${identity.diagnosticScope()}_key_${identity.localKey()}"
    }
}
