// Experimental runtime-generated UI: a typed capability catalog, a validated
// structure value model, a single structure holder and an expansion path that
// reuses the ordinary component/layout/scene acceptance chain.
//
// Ownership: the application owns business fields, drafts and actions and
// exposes them through CjguiGeneratedUiBindingProvider; this module owns only
// the accepted structure description, its version and the node identity
// allocation for accepted keys. Generated descriptions never carry writable
// business data, source code, native handles or new permissions.
package cjgui

import std.convert.*
import std.collection.*
import cjgui_shared_operation_core.*

/// Render outcome for one candidate expansion.
class CjguiGeneratedUiRendered {
    let ok: Bool
    let reason: String
    let path: String
    let node: CjguiComposableUiNode

    init(ok: Bool, reason: String, path: String, node: CjguiComposableUiNode) {
        this.ok = ok
        this.reason = reason
        this.path = path
        this.node = node
    }
}

/// Terminal state of ONE candidate submission attempt.
///
/// A token is allocated for every attempt, including one that fails before any
/// structure exists (a malformed candidate or a structure-version conflict), so
/// an external submitter can always ask what happened to its OWN submission.
/// A version number cannot serve that purpose: two submitters can share a base
/// version, and a receipt string alone cannot cover the asynchronous scene
/// commit that happens after the submit reply.
public class CjguiGeneratedUiCandidateRecord {
    public let token: Int64
    /// Stable per-attempt receipt. Two submits of the SAME payload still get
    /// different receipts, so a reader can tell them apart.
    public let receipt: String
    /// Accepted structure version at the moment of this attempt.
    public let baseVersion: Int64
    /// Version this attempt would install (accepted version + 1).
    public let candidateVersion: Int64
    private var terminalStateValue: String
    private var sceneStateValue: String
    private var reasonValue: String
    private var pathValue: String
    private var acceptedVersionValue: Int64

    init(token: Int64, receipt: String, baseVersion: Int64, candidateVersion: Int64) {
        this.token = token
        this.receipt = receipt
        this.baseVersion = baseVersion
        this.candidateVersion = candidateVersion
        this.terminalStateValue = "PENDING"
        this.sceneStateValue = ""
        this.reasonValue = ""
        this.pathValue = ""
        this.acceptedVersionValue = 0
    }

    /// "PENDING" | "ACCEPTED" | "SUPERSEDED" | "REJECTED".
    public func terminalState(): String {
        return terminalStateValue
    }

    /// Scene-side state of this attempt: "scene_pending", "scene_accepted",
    /// "scene_rejected:<reason>", or a candidate-level rejection note. It is
    /// deliberately separate from `terminalState`: "the window has not shown it
    /// yet" is not "the candidate was rejected".
    public func sceneState(): String {
        return sceneStateValue
    }

    public func reason(): String {
        return reasonValue
    }

    public func path(): String {
        return pathValue
    }

    /// Structure version this attempt produced when it was accepted (0 while it
    /// was never accepted).
    public func acceptedVersion(): Int64 {
        return acceptedVersionValue
    }

    func markRejected(sceneState: String, reason: String, path: String): Unit {
        terminalStateValue = "REJECTED"
        sceneStateValue = sceneState
        reasonValue = reason
        pathValue = path
    }

    /// Records that the candidate was received and is waiting for the window's
    /// scene transaction. It does not settle the attempt.
    func markReceived(): Unit {
        if (terminalStateValue == "PENDING") {
            sceneStateValue = "candidate_received"
        }
    }

    func markSuperseded(): Unit {
        // Never overwrite a terminal state: an ACCEPTED attempt stays accepted.
        if (terminalStateValue != "PENDING") {
            return
        }
        terminalStateValue = "SUPERSEDED"
        // "candidate_received" only means the holder accepted the payload; the
        // attempt then never reached the scene, so the scene state must say so.
        if (sceneStateValue.isEmpty() || sceneStateValue == "candidate_received") {
            sceneStateValue = "superseded_by_newer_candidate"
        }
    }

    func markAccepted(version: Int64): Unit {
        terminalStateValue = "ACCEPTED"
        sceneStateValue = "scene_accepted"
        acceptedVersionValue = version
    }
}

/// The single structure holder:/// owns the accepted description and its
/// version, allocates stable node identities per accepted key, and renders the
/// accepted structure through ordinary component builders. Business fields and
/// drafts remain with the application provider.
/// Identity emitted by this holder's current render attempt. It is only a
/// staging value; accepted instance reads continue to use the committed map.
public class CjguiGeneratedUiRefreshIdentity {
    public let nodeId: Int64
    public let semanticId: String
    let actionCommandOption: ?CjguiGeneratedUiActionCommandOption

    public init(nodeId: Int64, semanticId: String) {
        this.nodeId = nodeId
        this.semanticId = semanticId
        this.actionCommandOption = None
    }

    init(nodeId: Int64, semanticId: String, actionCommandOption: CjguiGeneratedUiActionCommandOption) {
        this.nodeId = nodeId
        this.semanticId = semanticId
        this.actionCommandOption = Some(actionCommandOption)
    }
}

/// One accepted composite instance's real binding identity. The owner target
/// is part of the identity on purpose: returning a key to an owner it used
/// before (A→B→A) is a NEW binding and must not revive an old session.
class CjguiCompositeInstanceIdentity {
    let ownerResourceId: Int64
    let incarnation: Int64

    init(ownerResourceId: Int64, incarnation: Int64) {
        this.ownerResourceId = ownerResourceId
        this.incarnation = incarnation
    }
}

/// Allocates a structural template identity in the SAME instance registry the
/// composite elements use, and adds it to the accepted allocation set so the
/// expansion audit treats it exactly like an element identity.
class CjguiGeneratedCompositeAllocator <: CjguiCompositeIdentityAllocator {
    private let instance: CjguiComposableUiComponentInstance
    private let allocated: HashSet<Int64>

    init(instance: CjguiComposableUiComponentInstance, allocated: HashSet<Int64>) {
        this.instance = instance
        this.allocated = allocated
    }

    public func allocate(slot: String): CjguiCompositeAllocatedIdentity {
        let registryNodeId = instance.nodeId("template-${slot}")
        let nodeId = if (registryNodeId > 0) { 800000 + registryNodeId } else { -1 }
        if (nodeId > 0) { allocated.add(nodeId) }
        return CjguiCompositeAllocatedIdentity(nodeId, instance.semanticId("template-${slot}"))
    }
}

private class CjguiGeneratedUiRebindTables {
    let nodeKeys: HashMap<Int64, String>
    let elements: HashMap<Int64, CjguiCompositeElementBinding>
    let incarnations: HashMap<String, CjguiCompositeInstanceIdentity>

    init(nodeKeys: HashMap<Int64, String>, elements: HashMap<Int64, CjguiCompositeElementBinding>,
        incarnations: HashMap<String, CjguiCompositeInstanceIdentity>) {
        this.nodeKeys = nodeKeys
        this.elements = elements
        this.incarnations = incarnations
    }
}

public class CjguiGeneratedUiStructureHolder {
    private let catalog: CjguiGeneratedUiCapabilityCatalog
    private let validator: CjguiGeneratedUiValidator
    private let registry: CjguiComposableUiComponentRegistry
    private let rootScope: CjguiComposableUiIdentityScope
    // DS51 §12: the REAL holder identity and the composite factories that keep
    // holder-scoped view state. Publishing, rollback and disposal of those
    // mounts belong to THIS accept transaction, never to a build call: a build
    // may still fail after a factory returned, and the LAST instance removal has
    // no replacement build at all.
    private let holderIdentityValue: Int64 = cjguiNextGeneratedUiHolderIdentity()

    /// Stable identity of this holder's accepted scene. Displayed for bounded
    /// diagnostics and used by region-level resolved lookups; it is a runtime
    /// handle, not a business/global name.
    public func holderIdentity(): Int64 {
        return holderIdentityValue
    }
    private var viewStateParticipants: HashMap<Int64, CjguiGeneratedUiViewStateParticipant>
    private var nextViewHolderTransaction: Int64 = 0
    private var candidateViewHolderTransaction: Int64 = 0
    private var acceptedRenderViewHolderTransaction: Int64 = 0
    // A business reassignment can change expanded element routes while the
    // accepted declaration and its stable keys stay exactly the same.
    private var acceptedRebindRequired: Bool = false
    private var acceptedRebindTables: ?CjguiGeneratedUiRebindTables = None
    // Accepted (scene-committed) structure and identity table. Only the
    // commit hook below advances these.
    private var accepted: ?CjguiGeneratedUiNodeSpec
    private var acceptedVersion: Int64
    // Candidate received from an external submission, prepared but not yet
    // scene-accepted. It never becomes visible through the accepted reads.
    private var candidate: ?CjguiGeneratedUiNodeSpec
    private var candidateVersion: Int64
    private var candidatePrepared: Bool
    /// Whether the OPEN identity composition of the pending candidate was already
    /// consumed by a build. A candidate may legitimately be built more than once
    /// (a retried or rebuilt refresh); the second build starts a FRESH
    /// composition instead of re-claiming keys the first pass already claimed.
    private var candidateCompositionUsed: Bool = false
    // The existing scene transaction may outlive a newer admitted submit.
    // Terminal hooks own its captured token, including zero for a style pass.
    private var candidateRefreshToken: Int64 = -1
    // True between beginCandidateRefresh and its commit/rollback: only then does
    // candidateRefreshToken describe the scene being built.
    private var candidateRefreshOpen: Bool = false
    private var lastReason: String
    private var lastSceneOutcomeValue: String
    private var renderFailureReason: String
    private var renderFailurePath: String
    // Node identity -> accepted stable key, rebuilt on every expansion so an
    // event can only resolve to the currently accepted object.
    private var nodeIdToKey: HashMap<Int64, String>
    // Candidate identity table, published only by the commit hook.
    private var candidateNodeIdToKey: HashMap<Int64, String>
    // Current build's exact key -> semantic identity. Candidate declarations
    // need this before acceptance to stage native bindings with that scene.
    // Rebuilt attempts replace the map; commit/rollback remove it.
    private var refreshIdentities: HashMap<String, CjguiGeneratedUiRefreshIdentity>
    // Resource binding each image reference was resolved with. The ACCEPTED map
    // is part of the accepted scene: an application that redeclares the same key
    // at a new version must not make the accepted interface unresolvable, so an
    // ordinary refresh rebuilds from what was accepted and never re-queries the
    // replaced catalog. New candidates are still validated against the CURRENT
    // catalog and stage their own bindings until the scene accepts them.
    private var acceptedImageBindings: HashMap<String, CjguiGeneratedUiImageResourceSpec>
    private var candidateImageBindings: HashMap<String, CjguiGeneratedUiImageResourceSpec>
    // Immutable accepted/candidate resource resolution, alongside the existing
    // image/style bindings. Business values remain in the original form owner.
    private var acceptedFontBindings: HashMap<String, CjguiFontResourceReference>
    private var candidateFontBindings: HashMap<String, CjguiFontResourceReference>
    private let instanceViews = CjguiGeneratedUiInstanceViewStates()
    // True while the tree being rendered is the ACCEPTED one (an immediate build
    // outside a candidate transaction), false for a candidate build.
    private var buildIntoAcceptedTable: Bool = true
    // Definition each named style LAST resolved to. A named style may carry
    // geometry and typography, not only paint, so removing its declaration must
    // not silently turn an accepted instance back into the framework default:
    // the accepted scene would change shape without any accepted change. An
    // accepted build therefore keeps the last committed resolution, while a
    // still-registered name stays authoritative so a legal update reaches the
    // next successful refresh instead of freezing the snapshot forever.
    private var resolvedNamedStyles: HashMap<String, CjguiComposableUiNamedStyle>
    // Resolutions made by the refresh currently in flight. They are promoted into
    // the committed map only when the scene that used them is accepted; a
    // rejected build discards them, so "most recently resolved" can never
    // disagree with "most recently accepted".
    private var stagedNamedStyles: HashMap<String, CjguiComposableUiNamedStyle>
    // Last state SAMPLED for each accepted image binding, on the window's own
    // thread. It is a plain value: the public read never calls native itself.
    private var imageResourceStates: HashMap<String, String>
    // Accepted composite element bindings by node identity. A composite element
    // (field / preset / action) resolves its owner binding from here, so no
    // consumer re-derives it from a control type or a field name.
    private var acceptedCompositeElements: HashMap<Int64, CjguiCompositeElementBinding>
    private var candidateCompositeElements: HashMap<Int64, CjguiCompositeElementBinding>
    // While an immediate ACCEPTED render rebuilds the interface (the fallback
    // after a rejected candidate), these are the bindings that were actually
    // accepted. Matching elements keep them instead of re-resolving the live
    // provider, so a mapping that changed after acceptance cannot rebind an
    // object no scene accepted. Cleared as soon as the render settles.
    private var preservedAcceptedCompositeElements: ?HashMap<Int64, CjguiCompositeElementBinding> = None
    // Per-instance acceptance generation. It stays stable across a pure
    // reorder and changes when the instance key is rebound, removed, or
    // removed and re-added. Range/action sessions freeze this value so a held
    // session can never follow a key to a different accepted object.
    private var compositeInstanceIncarnations: HashMap<String, CjguiCompositeInstanceIdentity>
    private var candidateCompositeInstanceIncarnations: HashMap<String, CjguiCompositeInstanceIdentity>
    // Instance keys the accepted structure of THIS region declares. Set only
    // around an accepted traversal, so a composite factory can retire a mount
    // whose instance the scene no longer declares - removal has no replacement.
    private var acceptedSceneInstanceKeys: ?HashSet<String> = None
    private var nextCompositeInstanceIncarnation: Int64
    // Motion references are staged with the generated candidate and promoted
    // only when the corresponding scene transaction commits.
    private var acceptedMotionRules: HashMap<String, CjguiGeneratedMotionRule>
    private var candidateMotionRules: HashMap<String, CjguiGeneratedMotionRule>
    // Counters proving the expanded-subtree budget is really checked.
    private var lastExpandedNodeCount: Int64
    private var lastExpandedDepth: Int64
    // Candidate ownership. Every submit attempt gets a monotonic, non-reused
    // token and a bounded terminal record; the records are what make "did MY
    // submission arrive, was it replaced, did the scene accept it" answerable.
    private var nextCandidateToken: Int64
    private var pendingCandidateTokenValue: Int64
    private var acceptedCandidateTokenValue: Int64
    private var candidateRecords: ArrayList<CjguiGeneratedUiCandidateRecord>

    private static let candidateRecordLimit: Int64 = 64

    public init(catalog: CjguiGeneratedUiCapabilityCatalog,
        rootScope!: CjguiComposableUiIdentityScope = CjguiComposableUiIdentityScope("generated-root")) {
        this.catalog = catalog
        this.validator = CjguiGeneratedUiValidator(catalog)
        this.registry = CjguiComposableUiComponentRegistry()
        this.rootScope = rootScope
        this.viewStateParticipants = HashMap<Int64, CjguiGeneratedUiViewStateParticipant>()
        this.accepted = None
        this.acceptedVersion = 0
        this.candidate = None
        this.candidateVersion = 0
        this.candidatePrepared = false
        this.candidateCompositionUsed = false
        this.lastReason = ""
        this.lastSceneOutcomeValue = ""
        this.renderFailureReason = ""
        this.renderFailurePath = ""
        this.nodeIdToKey = HashMap<Int64, String>()
        this.candidateNodeIdToKey = HashMap<Int64, String>()
        this.refreshIdentities = HashMap<String, CjguiGeneratedUiRefreshIdentity>()
        this.acceptedImageBindings = HashMap<String, CjguiGeneratedUiImageResourceSpec>()
        this.acceptedFontBindings = HashMap<String, CjguiFontResourceReference>()
        this.candidateImageBindings = HashMap<String, CjguiGeneratedUiImageResourceSpec>()
        this.candidateFontBindings = HashMap<String, CjguiFontResourceReference>()
        this.resolvedNamedStyles = HashMap<String, CjguiComposableUiNamedStyle>()
        this.stagedNamedStyles = HashMap<String, CjguiComposableUiNamedStyle>()
        this.imageResourceStates = HashMap<String, String>()
        this.acceptedCompositeElements = HashMap<Int64, CjguiCompositeElementBinding>()
        this.candidateCompositeElements = HashMap<Int64, CjguiCompositeElementBinding>()
        this.compositeInstanceIncarnations = HashMap<String, CjguiCompositeInstanceIdentity>()
        this.candidateCompositeInstanceIncarnations = HashMap<String, CjguiCompositeInstanceIdentity>()
        this.nextCompositeInstanceIncarnation = 1
        this.acceptedMotionRules = HashMap<String, CjguiGeneratedMotionRule>()
        this.candidateMotionRules = HashMap<String, CjguiGeneratedMotionRule>()
        this.lastExpandedNodeCount = 0
        this.lastExpandedDepth = 0
        this.nextCandidateToken = 0
        this.pendingCandidateTokenValue = 0
        this.acceptedCandidateTokenValue = 0
        this.candidateRecords = ArrayList<CjguiGeneratedUiCandidateRecord>()
    }

    /// Allocates a submission token before the candidate is even decoded, so a
    /// decode or structure-version failure is still attributable to one attempt.
    /// The holder is the only owner of the token: the transport and the external
    /// client cannot see the asynchronous scene commit that settles it.
    public func allocateCandidateAttempt(): Int64 {
        nextCandidateToken += 1
        let token = nextCandidateToken
        recordCandidate(
            CjguiGeneratedUiCandidateRecord(token, CjguiGeneratedUiStructureHolder.receiptForToken(token),
                acceptedVersion, acceptedVersion + 1))
        return token
    }

    /// Receipt of one attempt. Stable and unique per attempt, so two submits of
    /// the same payload are still distinguishable.
    public static func receiptForToken(token: Int64): String {
        return "generated-ui-candidate-${token}"
    }

    /// Identity of ONE resolved image binding: the logical key plus the exact
    /// version. Two declarations of the same key at different versions are two
    /// different bindings, which is what makes the accepted scene independent of
    /// a later catalog replacement.
    public static func imageBindingKey(key: String, version: Int64): String {
        return "${key}#${version}"
    }

    /// Samples the native preparation state of every ACCEPTED image binding ON
    /// THE WINDOW'S OWN THREAD. The application calls this from the scene build
    /// it already runs; the public read path only consumes the plain values
    /// below, so nothing calls native from the protocol thread.
    public func sampleImageResourceStates(window: CjguiComposableUiWindow): Unit {
        let sampled = HashMap<String, String>()
        for ((bindingKey, spec) in acceptedImageBindings) {
            let status = window.imageResourceStatus(spec.rasterPath, spec.key, spec.version)
            sampled.add(bindingKey, status.state)
        }
        imageResourceStates = sampled
    }

    /// Last sampled preparation state of one image binding ("unrequested" when
    /// the binding was never sampled). It reports loading/ready/failed, never a
    /// path or native handle.
    public func imageResourceState(key: String, version: Int64): String {
        if (let Some(state) <- imageResourceStates.get(CjguiGeneratedUiStructureHolder.imageBindingKey(key, version))) {
            return state
        }
        return "unrequested"
    }

    /// Order-independent fingerprint of the sampled resource states, so a
    /// completion or a failure is observable without an external structure
    /// resubmission.
    public func imageResourceStateRevision(): Int64 {
        var accumulator: Int64 = 0
        var count: Int64 = 0
        for ((bindingKey, state) in imageResourceStates) {
            var entry: Int64 = 7
            for (byte in bindingKey.toArray()) {
                entry = (entry * 131 + Int64(byte)) % 2147483647
            }
            for (byte in state.toArray()) {
                entry = (entry * 131 + Int64(byte)) % 2147483647
            }
            accumulator = (accumulator + entry) % 2147483647
            count += 1
        }
        return (accumulator * 1000003 + count) % 2147483647
    }

    /// Marks an attempt that never reached `submit` (malformed payload,
    /// structure-version conflict) as rejected, keeping its exact reason.
    public func rejectCandidateAttempt(token: Int64, reason: String, path: String): Unit {
        if (let Some(record) <- candidateRecord(token)) {
            record.markRejected("candidate_rejected", reason, path)
        }
    }

    /// Terminal record for one token, or None when the token is older than the
    /// bounded table (an evicted token is NOT reported as some other state).
    public func candidateRecord(token: Int64): ?CjguiGeneratedUiCandidateRecord {
        for (record in candidateRecords) {
            if (record.token == token) {
                return Some(record)
            }
        }
        return None
    }

    /// Token of the candidate waiting for scene acceptance (0 when none).
    public func pendingCandidateToken(): Int64 {
        return pendingCandidateTokenValue
    }

    /// Token whose candidate the scene accepted most recently (0 when none yet).
    public func currentAcceptedCandidateToken(): Int64 {
        return acceptedCandidateTokenValue
    }

    /// Token of the most recent submission ATTEMPT, settled or not (0 before any
    /// attempt). It is the observation source's candidate identity: a rejected
    /// decode or a scene-rejected candidate still moved it, so a change reader
    /// must not miss an attempt just because no candidate is pending.
    public func latestCandidateToken(): Int64 {
        return nextCandidateToken
    }

    /// Compact ticket read for ONE attempt, encoded as the line payload of the
    /// `GET_GENERATED_UI_CANDIDATE` command. An evicted token reports
    /// `TERMINAL_STATE UNKNOWN` instead of borrowing another attempt's state.
    public func candidateTicketPayload(token: Int64): String {
        let builder = StringBuilder()
        builder.append("CANDIDATE_TOKEN ${token}\n")
        if (let Some(record) <- candidateRecord(token)) {
            builder.append("RECEIPT ${record.receipt}\n")
            builder.append("BASE_VERSION ${record.baseVersion}\n")
            builder.append("CANDIDATE_VERSION ${record.candidateVersion}\n")
            builder.append("TERMINAL_STATE ${record.terminalState()}\n")
            builder.append("SCENE_STATE ${if (record.sceneState().size > 0) { record.sceneState() } else { "none" }}\n")
            builder.append("REASON ${if (record.reason().size > 0) { record.reason() } else { "none" }}\n")
            builder.append("PATH ${if (record.path().size > 0) { record.path() } else { "none" }}\n")
            builder.append("ACCEPTED_VERSION ${record.acceptedVersion()}\n")
        } else {
            builder.append("RECEIPT none\nBASE_VERSION 0\nCANDIDATE_VERSION 0\nTERMINAL_STATE UNKNOWN\n")
            builder.append("SCENE_STATE none\nREASON none\nPATH none\nACCEPTED_VERSION 0\n")
        }
        builder.append("CURRENT_ACCEPTED_TOKEN ${acceptedCandidateTokenValue}\n")
        builder.append("PENDING_TOKEN ${pendingCandidateTokenValue}")
        return builder.toString()
    }

    private func recordCandidate(record: CjguiGeneratedUiCandidateRecord): Unit {
        candidateRecords.add(record)
        pruneCandidateRecords()
    }

    /// Bounded table: the oldest settled record is dropped first. A pending or
    /// currently accepted record is never dropped, so the answer to "what is my
    /// submission doing" cannot disappear while it is still meaningful.
    private func pruneCandidateRecords(): Unit {
        while (candidateRecords.size > candidateRecordLimit) {
            var index = 0
            var removed = false
            while (index < candidateRecords.size) {
                let candidateRecordValue = candidateRecords[index]
                let settled = candidateRecordValue.terminalState() != "PENDING"
                let stillRelevant = candidateRecordValue.token == acceptedCandidateTokenValue ||
                    candidateRecordValue.token == pendingCandidateTokenValue
                if (settled && !stillRelevant) {
                    let _ = candidateRecords.remove(at: index)
                    removed = true
                    break
                }
                index += 1
            }
            if (!removed) {
                return
            }
        }
    }

    /// Nodes the last composite expansion really produced, and its real depth.
    /// Evidence for the budget check, not a declared value.
    public func lastCompositeExpansionNodes(): Int64 {
        return lastExpandedNodeCount
    }

    public func lastCompositeExpansionDepth(): Int64 {
        return lastExpandedDepth
    }

    /// Scene-accepted structure version. It advances only when the window
    /// committed the candidate, so an external reader can never observe a
    /// structure that the scene has not accepted.
    public func structureVersion(): Int64 {
        return acceptedVersion
    }

    public func acceptedStructure(): ?CjguiGeneratedUiNodeSpec {
        return accepted
    }

    /// Host window policy read for a scene being prepared. While a generated
    /// candidate is pending its root declaration is staged; otherwise the
    /// accepted declaration is the source. Omission always resolves to opaque.
    public func candidateWindowBackground(): String {
        if (let Some(root) <- candidate) {
            return windowBackgroundToken(root)
        }
        return windowBackgroundToken(accepted)
    }

    /// Host window policy published only from the scene accepted transaction.
    public func acceptedWindowBackground(): String {
        return windowBackgroundToken(accepted)
    }

    private func windowBackgroundToken(root: ?CjguiGeneratedUiNodeSpec): String {
        if (let Some(spec) <- root) {
            let declared = spec.property("windowBackground")
            if (CjguiWindowBackgroundPolicy.isValidToken(declared)) {
                return declared
            }
        }
        return CjguiWindowBackgroundPolicy.OPAQUE
    }

    /// The rule referenced by one scene-accepted generated key. Candidate
    /// declarations remain invisible until `commitCandidateRefresh` accepts the
    /// matching rendered scene; an absent key/reference returns None.
    public func acceptedMotionRuleForKey(key: String): ?CjguiGeneratedMotionRule {
        return acceptedMotionRules.get(key)
    }

    /// Version the pending candidate would install (0 when none is pending).
    public func candidateStructureVersion(): Int64 {
        return candidateVersion
    }

    /// True while a validated candidate is prepared and waiting for the
    /// window's scene acceptance.
    public func hasPendingCandidate(): Bool {
        return !candidate.isNone()
    }

    // --- DS51 §12: holder-owned view-state transaction ----------------------

    /// Opens a fresh view-state transaction for the build about to run. A new
    /// build supersedes an uncommitted one: its staging is dropped, never
    /// republished, so a retried build cannot inherit half-prepared mounts.
    private func openViewHolderTransaction(): Int64 {
        nextViewHolderTransaction += 1
        return nextViewHolderTransaction
    }

    private func collectAcceptedInstanceKinds(spec: CjguiGeneratedUiNodeSpec,
        into: HashMap<String, String>): Unit {
        if (catalog.compositeFor(spec.kind).isSome()) {
            into.add(spec.key, spec.kind)
        }
        for (child in spec.children) {
            collectAcceptedInstanceKinds(child, into)
        }
    }

    /// Every composite instance key the ACCEPTED structure declares together
    /// with its kind. It is the reconciliation input: a key that is absent (or
    /// now another kind) is a removal with no replacement build.
    private func acceptedInstanceKinds(): HashMap<String, String> {
        let kinds = HashMap<String, String>()
        if (let Some(structure) <- accepted) {
            collectAcceptedInstanceKinds(structure, kinds)
        }
        return kinds
    }

    private func publishViewStates(transaction: Int64, kinds: HashMap<String, String>): Unit {
        if (transaction <= 0) { return }
        for ((_, participant) in viewStateParticipants) {
            participant.commitViewStateTransaction(holderIdentityValue, transaction, kinds)
        }
    }

    private func discardViewStates(transaction: Int64): Unit {
        if (transaction <= 0) { return }
        for ((_, participant) in viewStateParticipants) {
            participant.rollbackViewStateTransaction(holderIdentityValue, transaction)
        }
    }

    /// Settles the ordinary render the window just accepted. A business rebind
    /// publishes the prepared routes with that scene, like its staged mounts.
    public func settleAcceptedRenderViewState(): Unit {
        candidateRefreshOpen = false
        if (let Some(tables) <- acceptedRebindTables) {
            restoreAcceptedIdentityTables(tables.nodeKeys, tables.elements, tables.incarnations)
        }
        acceptedRebindTables = None
        acceptedRebindRequired = false
        if (acceptedRenderViewHolderTransaction <= 0) { return }
        let transaction = acceptedRenderViewHolderTransaction
        acceptedRenderViewHolderTransaction = 0
        publishViewStates(transaction, acceptedInstanceKinds())
    }

    /// Drops every open view-state transaction of THIS holder (a rejected or
    /// abandoned scene). Accepted mounts are never changed here.
    public func discardSceneViewState(): Unit {
        candidateRefreshOpen = false
        acceptedRebindTables = None
        acceptedRebindRequired = false
        discardViewStates(candidateViewHolderTransaction)
        candidateViewHolderTransaction = 0
        discardViewStates(acceptedRenderViewHolderTransaction)
        acceptedRenderViewHolderTransaction = 0
    }

    /// Releases every accepted and staged mount of THIS holder (window/region
    /// disposal). Other holders of the same registered factory stay untouched.
    public func disposeViewState(): Unit {
        discardSceneViewState()
        for ((_, participant) in viewStateParticipants) {
            participant.disposeViewState(holderIdentityValue)
        }
        viewStateParticipants.clear()
    }

    /// "scene_accepted", "scene_rejected:<reason>", or "" before any commit.
    public func lastSceneOutcome(): String {
        return lastSceneOutcomeValue
    }

    public func lastRejection(): String {
        return lastReason
    }

    /// Reason text of the most recent rejected candidate ("" when the last
    /// submission was accepted).
    public func rejectedReason(): String {
        return lastReason
    }

    /// Registry issue text from the last expansion (test/diagnostic surface).
    public func lastIssue(): String {
        return registry.lastIssue()
    }

    /// Readable note of the last NON-FATAL declaration problem ("" when none):
    /// an encoded `shadow`/`gradient` whose text was malformed was ignored
    /// instead of rejecting the candidate. The scene is still accepted.
    public func lastDeclarationAdvisory(): String {
        return validator.lastAdvisoryNote()
    }

    /// Validates the candidate and records it as pending, but does NOT publish
    /// it: the accepted structure, its version and the event identity table
    /// stay exactly as they were until the window commits the candidate in the
    /// same transaction that accepts the scene. Rendering happens inside that
    /// transaction, so a candidate that cannot be built is rejected at scene
    /// time without ever destroying an accepted instance.
    public func submit(candidate: CjguiGeneratedUiNodeSpec, provider: CjguiGeneratedUiBindingProvider,
        attemptToken!: Int64 = 0): CjguiGeneratedUiSubmitResult {
        let before = acceptedVersion
        // An application that decoded CAS before this call owns the token it
        // allocated; otherwise the attempt gets its own token here.
        let token = if (attemptToken > 0) {
            attemptToken
        } else {
            allocateCandidateAttempt()
        }
        let validation = validator.validate(candidate)
        if (!validation.accepted) {
            lastReason = validation.reason
            if (let Some(record) <- candidateRecord(token)) {
                record.markRejected("candidate_rejected", validation.reason, validation.path)
            }
            return CjguiGeneratedUiSubmitResult(false, false, validation.reason, validation.path, before, before,
                candidateVersion: candidateVersion, candidateToken: token,
                receipt: CjguiGeneratedUiStructureHolder.receiptForToken(token))
        }
        // Superseding an uncommitted candidate is legal: the previous one was
        // never published, so only its (unaccepted) identities are dropped. Its
        // ticket must record that it never reached the scene, not that it failed.
        if (!this.candidate.isNone()) {
            if (let Some(previous) <- candidateRecord(pendingCandidateTokenValue)) {
                previous.markSuperseded()
            }
            registry.rollbackTransaction()
            // Superseding an uncommitted candidate drops ITS holds; the accepted
            // scene's own holds are untouched.
            releaseCandidateImageHolds()
            // Its staged instance view state goes back too, for the same reason a
            // rejected candidate's does.
            instanceViews.restoreStagedInstanceViewStates()
            // Its staged MOUNTS are abandoned with it: they were never part of
            // any accepted scene and must not seed the next one.
            discardViewStates(candidateViewHolderTransaction)
            candidateViewHolderTransaction = 0
        }
        let motionBindings = HashMap<String, CjguiGeneratedMotionRule>()
        cjguiCollectGeneratedMotionRules(candidate, catalog.motionRuleRegistry(), motionBindings)
        candidateMotionRules = motionBindings
        this.candidate = Some(candidate)
        this.candidateVersion = before + 1
        this.candidatePrepared = false
        this.candidateCompositionUsed = false
        this.pendingCandidateTokenValue = token
        this.lastReason = ""
        this.lastSceneOutcomeValue = "scene_pending"
        if (let Some(record) <- candidateRecord(token)) {
            record.markReceived()
        }
        return CjguiGeneratedUiSubmitResult(true, false, "", "", before, before, candidateVersion: candidateVersion,
            candidateToken: token, receipt: CjguiGeneratedUiStructureHolder.receiptForToken(token))
    }

    /// Opens the component-identity transaction for the pending candidate.
    /// Called from the window's begin-scene-refresh hook, before the scene is
    /// built; it publishes nothing.
    public func beginCandidateRefresh(): Bool {
        candidateRefreshToken = pendingCandidateTokenValue
        candidateRefreshOpen = true
        acceptedRebindTables = None
        acceptedRebindRequired = false
        refreshIdentities.clear()
        // A new refresh supersedes any open candidate staging.
        discardViewStates(candidateViewHolderTransaction)
        candidateViewHolderTransaction = 0
        if (candidate.isNone()) {
            return true
        }
        if (!registry.beginTransaction()) {
            lastSceneOutcomeValue = "scene_rejected:${registry.lastIssue()}"
            rejectPendingWith(lastSceneOutcomeValue, registry.lastIssue())
            return false
        }
        candidatePrepared = false
        candidateCompositionUsed = false
        instanceViews.beginCandidate()
        lastSceneOutcomeValue = "scene_pending"
        // Every composite factory build of THIS candidate stages its mounts
        // under this transaction; only the scene commit publishes them.
        candidateViewHolderTransaction = openViewHolderTransaction()
        return true
    }

    /// Builds the tree for the refresh currently in flight: the pending
    /// candidate while its identity transaction is open, otherwise the accepted
    /// structure. The candidate's identities are used for the scene, but the
    /// accepted identity table is only replaced by `commitCandidateRefresh`.
    public func buildRefreshNode(provider: CjguiGeneratedUiBindingProvider, feedback!: ?CjguiGeneratedUiFormFeedback = None): CjguiComposableUiNode {
        // THIS scene transaction captured the candidate that existed when it
        // began. A candidate admitted afterwards is a LATER scene: building it
        // here would display nodes this transaction never settles, and a late
        // consumer hook would then roll back its staged definitions.
        if (candidateRefreshOpen && candidateRefreshToken >= 0 &&
            candidateRefreshToken != pendingCandidateTokenValue && candidate.isSome()) {
            return buildAccepted(provider, feedback: feedback)
        }
        if (let Some(structure) <- candidate) {
            // A SECOND build of the SAME pending candidate must start a fresh
            // identity composition: the first pass already claimed these keys and
            // re-using the open composition is rejected as
            // duplicate_component_key. Exactly one composition stays live for the
            // candidate, and the instances created by the previous pass are reused.
            if (candidateCompositionUsed) {
                registry.rollbackTransaction()
                if (!registry.beginTransaction()) {
                    lastSceneOutcomeValue = "scene_rejected:${registry.lastIssue()}"
                    rejectPendingWith(lastSceneOutcomeValue, registry.lastIssue())
                    candidatePrepared = false
                    candidateCompositionUsed = false
                    return buildAccepted(provider, feedback: feedback)
                }
            }
            candidateCompositionUsed = true
            let rendered = renderIntoCandidate(structure, provider, feedback: feedback)
            if (!rendered.ok) {
                // A candidate that cannot be built must not take the scene down
                // with it: roll its identity transaction back and keep the
                // accepted interface operable.
                registry.rollbackTransaction()
                candidatePrepared = false
                candidateCompositionUsed = false
                lastSceneOutcomeValue = "scene_rejected:${rendered.reason}"
                rejectPendingWith(lastSceneOutcomeValue, rendered.reason)
                return buildAccepted(provider, feedback: feedback)
            }
            candidatePrepared = true
            return rendered.node
        }
        return buildAccepted(provider, feedback: feedback)
    }

    /// Completes the candidate declaration before layout/native submission, so
    /// a duplicate/capacity fault fails while the old interface is untouched.
    public func prepareCandidateRefresh(): Bool {
        if (candidateRefreshToken >= 0 && candidateRefreshToken != pendingCandidateTokenValue &&
            candidate.isSome()) { return false }
        if (candidate.isNone()) {
            // A failed expansion cannot accept a placeholder in place of the
            // last good owner while claiming this scene settled the rebind.
            return !acceptedRebindRequired || acceptedRebindTables.isSome()
        }
        if (!candidatePrepared) {
            // Keep the SPECIFIC rejection recorded by the failed candidate build
            // (for example composite_expansion_node_limit). Replacing it with the
            // generic "candidate_not_prepared" would hide the real cause from the
            // evidence and from a caller deciding how to recover.
            if (!lastSceneOutcomeValue.startsWith("scene_rejected:")) {
                lastSceneOutcomeValue = "scene_rejected:candidate_not_prepared"
            }
            rejectPendingWith(lastSceneOutcomeValue, lastSceneOutcomeValue.replace("scene_rejected:", ""))
            return false
        }
        if (!registry.prepareTransaction()) {
            lastSceneOutcomeValue = "scene_rejected:${registry.lastIssue()}"
            rejectPendingWith(lastSceneOutcomeValue, registry.lastIssue())
            return false
        }
        return true
    }

    /// Publishes the prepared candidate as the accepted structure. Called only
    /// after the window accepted the scene that contains it; the candidate's
    /// component identities are promoted in the same step, and only then are
    /// the instances it dropped destroyed.
    public func commitCandidateRefresh(): Bool {
        if (candidateRefreshToken >= 0 && candidateRefreshToken != pendingCandidateTokenValue &&
            candidate.isSome()) {
            candidateRefreshOpen = false
            return true
        }
        refreshIdentities.clear()
        let pending = candidate
        if (let Some(structure) <- pending) {
            if (!candidatePrepared) {
                lastSceneOutcomeValue = "scene_rejected:candidate_not_prepared"
                rejectPendingWith(lastSceneOutcomeValue, "candidate_not_prepared")
                return false
            }
            registry.commitTransaction()
            accepted = Some(structure)
            acceptedVersion = candidateVersion
            acceptedMotionRules = candidateMotionRules
            candidateMotionRules = HashMap<String, CjguiGeneratedMotionRule>()
            // Ownership transfer, once: the PREVIOUS accepted scene's holds are
            // released and the candidate's own holds become the accepted ones.
            // Each accepted binding therefore owns exactly one hold no matter how
            // many times the same identity is committed successfully. The new
            // accepted map is a fresh copy, so a later candidate can never alias
            // it and release an accepted reference through its own rollback.
            releaseAcceptedImageHolds()
            acceptedImageBindings = HashMap<String, CjguiGeneratedUiImageResourceSpec>(candidateImageBindings)
            acceptedFontBindings = HashMap<String, CjguiFontResourceReference>(candidateFontBindings)
            candidateImageBindings = HashMap<String, CjguiGeneratedUiImageResourceSpec>()
            candidateFontBindings = HashMap<String, CjguiFontResourceReference>()
            nodeIdToKey = candidateNodeIdToKey
            // Removing or re-identifying an element releases its per-instance
            // view state in the SAME transaction that accepts the new structure:
            // the accepted spec tree is the only authority for which instances
            // still exist.
            let acceptedInstanceKeys = ArrayList<String>()
            cjguiCollectGeneratedSpecKeys(structure, acceptedInstanceKeys)
            // The candidate's re-declarations of SURVIVING instances become the
            // published constraints in the same transaction as the structure. This
            // happens before the removal sweep so an instance that is dropped in
            // the same commit is released with its staging already settled.
            instanceViews.acceptCandidate(acceptedInstanceKeys)
            // The composite element bindings are part of the same accepted
            // transaction: an event on a composite element resolves its owner
            // binding only from the accepted table.
            acceptedCompositeElements = candidateCompositeElements
            publishCompositeInstanceIncarnations(candidateCompositeElements, true)
            // The attempt that produced this scene becomes the accepted one, and
            // only now does its ticket settle as ACCEPTED.
            if (let Some(record) <- candidateRecord(pendingCandidateTokenValue)) {
                record.markAccepted(acceptedVersion)
            }
            acceptedCandidateTokenValue = pendingCandidateTokenValue
            pendingCandidateTokenValue = 0
            candidate = None
            candidateMotionRules = HashMap<String, CjguiGeneratedMotionRule>()
            candidatePrepared = false
            candidateCompositionUsed = false
            // No candidate is pending any more: the public candidate read must
            // not keep reporting the version that is now the accepted one.
            candidateVersion = 0
            lastSceneOutcomeValue = "scene_accepted"
            // The accepted scene's style resolutions become the committed ones in
            // the SAME transaction as the accepted structure.
            commitStyleRefresh()
            // Holder-scoped view mounts are published in the SAME transaction:
            // a mount the accepted structure no longer declares (including the
            // last instance, which has no replacement build) retires here.
            let kinds = HashMap<String, String>()
            collectAcceptedInstanceKinds(structure, kinds)
            publishViewStates(candidateViewHolderTransaction, kinds)
            candidateViewHolderTransaction = 0
            candidateRefreshOpen = false
            return true
        }
        lastSceneOutcomeValue = "scene_accepted"
        candidateRefreshOpen = false
        instanceViews.discardUncommittedDeclarations()
        commitStyleRefresh()
        // No candidate was accepted, so nothing this holder staged may publish.
        discardViewStates(candidateViewHolderTransaction)
        candidateViewHolderTransaction = 0
        return true
    }

    /// Discards a candidate whose scene was rejected. The previous accepted
    /// structure, version, identity table and component instances are
    /// untouched, so the old interface stays addressable and editable.
    public func rollbackCandidateRefresh(): Unit {
        rollbackCandidateRefresh("")
    }

    /// A scene carrier may be cancelled for a known source/viewport reason.
    /// Settle only its pending ticket; an older terminal refusal wins.
    public func rollbackCandidateRefresh(reason: String): Unit {
        candidateRefreshOpen = false
        // A rejected/abandoned candidate never publishes its mounts; only the
        // staging of the transaction it built under is dropped.
        discardViewStates(candidateViewHolderTransaction)
        candidateViewHolderTransaction = 0
        // A new request or native source can replace the prepared scene before
        // its content is judged. The window schedules the next scene, which can
        // carry this exact pending ticket with fresh staged identities.
        if ((reason == "native_source_superseded" || reason == "request_changed") &&
            candidateRefreshToken == pendingCandidateTokenValue && candidate.isSome() &&
            (candidateRecord(pendingCandidateTokenValue).map({ record => record.terminalState() == "PENDING" }) ??
                false)) {
            registry.rollbackTransaction()
            refreshIdentities.clear()
            instanceViews.restoreStagedInstanceViewStates()
            releaseCandidateImageHolds()
            candidatePrepared = false
            candidateCompositionUsed = false
            rollbackStyleRefresh()
            return
        }
        if (candidateRefreshToken >= 0 && candidateRefreshToken != pendingCandidateTokenValue && candidate.isSome()) {
            let explicitlyRejected = if (let Some(record) <- candidateRecord(pendingCandidateTokenValue)) {
                record.terminalState() == "REJECTED"
            } else { false }
            if (!explicitlyRejected) {
                // Submit already retires superseded staging. A style-only
                // carrier has no candidate staging; finish only its old style.
                rollbackStyleRefresh()
                return
            }
        }
        refreshIdentities.clear()
        // The candidate's staged identities die with it: a failed candidate
        // must never change the accepted binding a live session is using.
        candidateCompositeInstanceIncarnations = HashMap<String, CjguiCompositeInstanceIdentity>()
        rollbackStyleRefresh()
        releaseCandidateImageHolds()
        // Give back every instance view state this CANDIDATE build created or
        // changed: the accepted structure is the only authority for which
        // instances exist, and an abandoned attempt must not seed the next one.
        instanceViews.restoreStagedInstanceViewStates()
        if (!candidate.isNone()) {
            if (lastSceneOutcomeValue.isEmpty() || lastSceneOutcomeValue == "scene_pending") {
                if (let Some(record) <- candidateRecord(pendingCandidateTokenValue)) {
                    if (record.terminalState() == "REJECTED") { lastSceneOutcomeValue = record.sceneState() }
                }
                if (lastSceneOutcomeValue.isEmpty() || lastSceneOutcomeValue == "scene_pending") {
                    lastSceneOutcomeValue = "scene_rejected:" +
                        if (reason.isEmpty() || reason == "none") { "layout_or_native" } else { reason }
                }
            }
            registry.rollbackTransaction()
            // Keep the SPECIFIC reason a failed build or prepare already
            // recorded; only fill in the generic layout/native reason when the
            // attempt has no reason of its own.
            rejectPendingWith(lastSceneOutcomeValue, lastSceneOutcomeValue.replace("scene_rejected:", ""))
            pendingCandidateTokenValue = 0
            candidate = None
            candidatePrepared = false
            candidateCompositionUsed = false
            candidateVersion = 0
        }
    }

    /// Settles the pending attempt as REJECTED once, preserving a more specific
    /// reason a previous hook already recorded for the same attempt.
    private func rejectPendingWith(sceneState: String, reason: String): Unit {
        if (let Some(record) <- candidateRecord(pendingCandidateTokenValue)) {
            if (record.terminalState() == "PENDING" && record.reason().isEmpty()) {
                record.markRejected(sceneState, reason, "")
            }
        }
    }

    /// The empty/failed-render placeholder, scoped below THIS holder's root
    /// scope: two empty regions in one window must not collide on a fixed
    /// numeric id (a duplicate rejects the whole scene commit). The window
    /// resolves the scoped identity during candidate assembly.
    private func emptyPlaceholder(): CjguiComposableUiNode {
        return CjguiComposableUiNode(-1, "${rootScope.diagnosticPath()}-generated-empty",
            CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, CjguiComposableUiStyle(gap: 4),
            identity: Some(rootScope.local("generated-empty")))
    }

    /// Renders the currently accepted structure (empty group when none was
    /// accepted yet).
    public func buildAccepted(provider: CjguiGeneratedUiBindingProvider, feedback!: ?CjguiGeneratedUiFormFeedback = None): CjguiComposableUiNode {
        if (let Some(structure) <- accepted) {
            let rendered = renderInto(structure, provider, true, feedback: feedback)
            if (rendered.ok) {
                return rendered.node
            }
            // The accepted structure was built successfully when it was
            // committed; a later provider-driven build failure keeps the
            // placeholder so the rest of the window scene still commits.
            return emptyPlaceholder()
        }
        refreshIdentities.clear()
        return emptyPlaceholder()
    }

    /// Renders the accepted structure through the immediate composition path
    /// (begin/finish). Used outside a refresh transaction only.
    private func renderInto(structure: CjguiGeneratedUiNodeSpec, provider: CjguiGeneratedUiBindingProvider,
        intoAcceptedTable: Bool, feedback!: ?CjguiGeneratedUiFormFeedback = None): CjguiGeneratedUiRendered {
        buildIntoAcceptedTable = true
        acceptedRebindTables = None
        acceptedRebindRequired = false
        refreshIdentities.clear()
        // The accepted immediate render is a transaction too. Its factories may
        // prepare mounts, but the window may still reject the scene, so nothing
        // publishes until `settleAcceptedRenderViewState`; a superseded render's
        // staging is dropped immediately.
        discardViewStates(acceptedRenderViewHolderTransaction)
        acceptedRenderViewHolderTransaction = openViewHolderTransaction()
        let viewStateTransaction = acceptedRenderViewHolderTransaction
        // Publish the accepted route/binding/identity tables only when the WHOLE
        // render succeeds. An immediate rebuild that fails (for example the
        // accepted fallback after a rejected candidate) must leave the accepted
        // interface exactly as it was, not a half-populated or empty table.
        let previousNodeIdToKey = nodeIdToKey
        let previousCompositeElements = acceptedCompositeElements
        let previousIncarnations = compositeInstanceIncarnations
        nodeIdToKey = HashMap<Int64, String>()
        acceptedCompositeElements = HashMap<Int64, CjguiCompositeElementBinding>()
        compositeInstanceIncarnations = HashMap<String, CjguiCompositeInstanceIdentity>(previousIncarnations)
        preservedAcceptedCompositeElements = if (previousCompositeElements.size > 0) {
            Some(previousCompositeElements)
        } else {
            None
        }
        lastExpandedNodeCount = 0
        lastExpandedDepth = 0
        renderFailureReason = ""
        renderFailurePath = ""
        if (!registry.begin()) {
            restoreAcceptedIdentityTables(previousNodeIdToKey, previousCompositeElements, previousIncarnations)
            discardViewStates(viewStateTransaction)
            acceptedRenderViewHolderTransaction = 0
            return CjguiGeneratedUiRendered(false, "component_composition_failed", "",
                emptyPlaceholder())
        }
        let frozenFeedback = if (feedback.isSome()) { feedback } else { provider.formFeedback() }
        let sceneKeys = HashSet<String>()
        collectAcceptedInstanceKeys(structure, sceneKeys)
        let previousSceneKeys = acceptedSceneInstanceKeys
        acceptedSceneInstanceKeys = sceneKeys
        let node = nodeFor(structure, provider, intoAcceptedTable, frozenFeedback)
        acceptedSceneInstanceKeys = previousSceneKeys
        if (!registry.finish()) {
            restoreAcceptedIdentityTables(previousNodeIdToKey, previousCompositeElements, previousIncarnations)
            discardViewStates(viewStateTransaction)
            acceptedRenderViewHolderTransaction = 0
            return CjguiGeneratedUiRendered(false, "component_composition_commit_failed", "", node)
        }
        if (!renderFailureReason.isEmpty()) {
            restoreAcceptedIdentityTables(previousNodeIdToKey, previousCompositeElements, previousIncarnations)
            discardViewStates(viewStateTransaction)
            acceptedRenderViewHolderTransaction = 0
            return CjguiGeneratedUiRendered(false, renderFailureReason, renderFailurePath, node)
        }
        preservedAcceptedCompositeElements = None
        publishCompositeInstanceIncarnations(acceptedCompositeElements, false)
        if (acceptedRebindRequired) {
            acceptedRebindTables = Some(CjguiGeneratedUiRebindTables(nodeIdToKey,
                acceptedCompositeElements, compositeInstanceIncarnations))
            restoreAcceptedIdentityTables(previousNodeIdToKey, previousCompositeElements, previousIncarnations)
        }
        return CjguiGeneratedUiRendered(true, "", "", node)
    }

    private func restoreAcceptedIdentityTables(nodeIdToKeyTable: HashMap<Int64, String>,
        elements: HashMap<Int64, CjguiCompositeElementBinding>,
        incarnations: HashMap<String, CjguiCompositeInstanceIdentity>): Unit {
        nodeIdToKey = nodeIdToKeyTable
        acceptedCompositeElements = elements
        compositeInstanceIncarnations = incarnations
        preservedAcceptedCompositeElements = None
    }

    /// Every composite instance key the accepted structure DECLARES, not only
    /// the ones this traversal happened to build. The spec is the authority:
    /// a subtree a node skips for now still keeps its mount.
    private func collectAcceptedInstanceKeys(spec: CjguiGeneratedUiNodeSpec,
        into: HashSet<String>): Unit {
        if (catalog.compositeFor(spec.kind).isSome()) {
            into.add(spec.key)
        }
        for (child in spec.children) {
            collectAcceptedInstanceKeys(child, into)
        }
    }

    /// Renders the pending candidate inside the identity transaction already
    /// opened by `beginCandidateRefresh`. It never commits and never destroys
    /// an accepted instance.
    private func renderIntoCandidate(structure: CjguiGeneratedUiNodeSpec, provider: CjguiGeneratedUiBindingProvider, feedback!: ?CjguiGeneratedUiFormFeedback = None): CjguiGeneratedUiRendered {
        buildIntoAcceptedTable = false
        refreshIdentities.clear()
        candidateNodeIdToKey = HashMap<Int64, String>()
        candidateCompositeElements = HashMap<Int64, CjguiCompositeElementBinding>()
        // A pending candidate may be built more than once (a retried or rebuilt
        // refresh). Each build retains the published identities it resolves, so
        // the rebuild must first RETURN the holds the previous build of this same
        // candidate recorded; otherwise one candidate would own two references
        // and commit/rollback/supersede could only ever return one of them.
        releaseCandidateImageHolds()
        renderFailureReason = ""
        renderFailurePath = ""
        let frozenFeedback = if (feedback.isSome()) { feedback } else { provider.formFeedback() }
        let node = nodeFor(structure, provider, false, frozenFeedback)
        if (!renderFailureReason.isEmpty()) {
            return CjguiGeneratedUiRendered(false, renderFailureReason, renderFailurePath, node)
        }
        if (!registry.lastIssue().isEmpty()) {
            return CjguiGeneratedUiRendered(false, registry.lastIssue(), "", node)
        }
        return CjguiGeneratedUiRendered(true, "", "", node)
    }

    /// Node identity currently bound to an accepted stable key (negative when
    /// the key is not part of the accepted expansion). Consumers use it to
    /// prove that a structure update kept the same identity for a surviving
    /// key, which is what lets focus/selection/drafts continue.
    public func nodeIdForKey(key: String): Int64 {
        for ((nodeId, mappedKey) in nodeIdToKey) {
            if (mappedKey == key) {
                return nodeId
            }
        }
        return -1
    }

    /// The exact identity created by the latest build, valid only until that
    /// build commits or rolls back. A candidate transfer provider uses this
    /// narrow lookup to stage its declaration with the candidate scene.
    public func refreshIdentityForKey(key: String): ?CjguiGeneratedUiRefreshIdentity {
        return refreshIdentities.get(key)
    }

    func actionCommandsForBuiltNode(root: CjguiComposableUiNode): ArrayList<CjguiComposableUiCommand> {
        let result = ArrayList<CjguiComposableUiCommand>()
        if (!catalog.hasActionCommandOptions()) { return result }
        let optionsByNode = HashMap<Int64, CjguiGeneratedUiActionCommandOption>()
        for ((_, identity) in refreshIdentities) {
            if (let Some(option) <- identity.actionCommandOption) { optionsByNode.add(identity.nodeId, option) }
        }
        if (optionsByNode.size > 0) { collectSceneActionCommands(root, optionsByNode, result) }
        return result
    }

    private func collectSceneActionCommands(node: CjguiComposableUiNode,
        optionsByNode: HashMap<Int64, CjguiGeneratedUiActionCommandOption>,
        result: ArrayList<CjguiComposableUiCommand>): Unit {
        if (let Some(option) <- optionsByNode.get(node.nodeId)) {
            result.add(CjguiComposableUiCommand("generated-action.${option.id}",
                CjguiComposableUiNodeReference.manual(node.nodeId), option.displayName,
                option.shortcut, "", 0, node.isEnabled, false, focusScopeId: option.focusScopeId))
        }
        let isTabs = node.nodeKind == CJGUI_COMPOSABLE_UI_TABS
        let active = if (isTabs) { node.layoutTabsActiveKey() } else { "" }
        for (child in node.children()) {
            // The layout omits inactive pages even though the declarative tree
            // retains them. Names for those buttons would be absent targets.
            if (isTabs && !child.tabsPageKey.isEmpty() &&
                !child.tabsPageActive && child.tabsPageKey != active) { continue }
            collectSceneActionCommands(child, optionsByNode, result)
        }
    }

    /// Accepted stable key for a generated node identity. Events resolve their
    /// target through this mapping, never by re-deriving a key from text.
    public func keyForNodeId(nodeId: Int64): String {
        if (let Some(key) <- nodeIdToKey.get(nodeId)) {
            return key
        }
        return ""
    }

    /// Accepted composite element binding for a node identity, or None when the
    /// node is an ordinary generated node.
    public func compositeElementForNodeId(nodeId: Int64): ?CjguiCompositeElementBinding {
        return acceptedCompositeElements.get(nodeId)
    }

    /// Accepted instance key for a composite element node, or empty for an
    /// ordinary generated node. Derived from the same accepted binding that
    /// routed the target, not from a window-global "selected object". An
    /// accepted composite element always wins over an app-declared alias for
    /// the same node id: the generated element is the truth for its own nodes.
    public func compositeInstanceKeyForNodeId(nodeId: Int64): String {
        if (let Some(element) <- acceptedCompositeElements.get(nodeId)) {
            return element.instanceKey
        }
        if (let Some(alias) <- handwrittenInstanceAliases.get(nodeId)) {
            return alias
        }
        return ""
    }

    // App-declared instance aliases for HANDWRITTEN nodes outside this holder
    // (the mixed consumer's selected-card detail editors). The alias only
    // NAMES the instance; the range-session entry still verifies the resolved
    // provider's actual owner against the accepted node's frozen
    // operationResourceId before any owned session is built, so a stale or
    // wrong alias can never install a cross-owner session.
    private var handwrittenInstanceAliases: HashMap<Int64, String> = HashMap<Int64, String>()
    private var stagedHandwrittenInstanceAliases: ?HashMap<Int64, String> = None
    private var handwrittenAliasIncarnations: HashMap<Int64, Int64> = HashMap<Int64, Int64>()
    private var handwrittenAliasNodes: HashMap<Int64, CjguiComposableUiLayoutNode> =
        HashMap<Int64, CjguiComposableUiLayoutNode>()

    /// Experimental scene-participant support. Build declarations belong to
    /// the scene already opened by the region; live range sources keep reading
    /// the accepted table until that exact scene receives its terminal hook.
    public func beginHandwrittenInstanceAliasRefresh(): Unit {
        stagedHandwrittenInstanceAliases = Some(HashMap<Int64, String>(handwrittenInstanceAliases))
    }

    public func rollbackHandwrittenInstanceAliasRefresh(): Unit {
        stagedHandwrittenInstanceAliases = None
    }

    private func sameHandwrittenAliasNode(a: CjguiComposableUiLayoutNode,
        b: CjguiComposableUiLayoutNode): Bool {
        return a.nodeId == b.nodeId && a.semanticId == b.semanticId && a.nodeKind == b.nodeKind &&
            a.fieldId == b.fieldId && a.resourceId == b.resourceId &&
            a.operationActionName == b.operationActionName && a.operationResourceId == b.operationResourceId
    }

    /// Publish only after acceptance. Re-declaring an unchanged binding keeps
    /// its generation; remove/re-add, owner, field or semantic rebind cannot
    /// revive an adapter which captured an older accepted generation.
    public func commitHandwrittenInstanceAliasRefresh(
        acceptedNodes!: ?ArrayList<CjguiComposableUiLayoutNode> = None): Unit {
        let staged = match (stagedHandwrittenInstanceAliases) {
            case Some(value) => value
            case None => return
        }
        let aliases = HashMap<Int64, String>()
        let incarnations = HashMap<Int64, Int64>()
        let nodes = HashMap<Int64, CjguiComposableUiLayoutNode>()
        for ((nodeId, key) in staged) {
            var node: ?CjguiComposableUiLayoutNode = None
            if (let Some(scene) <- acceptedNodes) {
                for (acceptedNode in scene) {
                    if (acceptedNode.nodeId == nodeId) { node = Some(acceptedNode); break }
                }
                if (node.isNone()) { continue }
            }
            var unchanged = handwrittenInstanceAliases.get(nodeId) == Some(key) &&
                handwrittenAliasIncarnations.contains(nodeId)
            if (let Some(currentNode) <- node) {
                let sameNode = match (handwrittenAliasNodes.get(nodeId)) {
                    case Some(previous) => sameHandwrittenAliasNode(previous, currentNode)
                    case None => false
                }
                unchanged = unchanged && sameNode
                nodes.add(nodeId, currentNode)
            }
            var incarnation = handwrittenAliasIncarnations.get(nodeId).getOrDefault({ => 0 })
            if (!unchanged) {
                incarnation = nextCompositeInstanceIncarnation
                nextCompositeInstanceIncarnation += 1
            }
            aliases.add(nodeId, key)
            incarnations.add(nodeId, incarnation)
        }
        handwrittenInstanceAliases = aliases
        handwrittenAliasIncarnations = incarnations
        handwrittenAliasNodes = nodes
        stagedHandwrittenInstanceAliases = None
    }

    private func preparedCompositeBindings(): HashMap<Int64, CjguiCompositeElementBinding> {
        if (candidateRefreshOpen && candidatePrepared && candidate.isSome() &&
            candidateRefreshToken == pendingCandidateTokenValue) {
            return candidateCompositeElements
        }
        if (let Some(tables) <- acceptedRebindTables) { return tables.elements }
        return acceptedCompositeElements
    }

    /// Prospective binding for the open scene, without publishing it to a
    /// range source. A candidate's removed element never falls back to its
    /// previous accepted composite binding.
    public func compositeInstanceKeyForPreparedNodeId(nodeId: Int64): String {
        let elements = preparedCompositeBindings()
        if (let Some(element) <- elements.get(nodeId)) { return element.instanceKey }
        let aliases = stagedHandwrittenInstanceAliases.getOrDefault({ => handwrittenInstanceAliases })
        return aliases.get(nodeId).getOrDefault({ => "" })
    }

    public func compositeInstanceIncarnationForPreparedNodeId(nodeId: Int64): Int64 {
        let elements = preparedCompositeBindings()
        if (let Some(element) <- elements.get(nodeId)) { return element.instanceIncarnation }
        let aliases = stagedHandwrittenInstanceAliases.getOrDefault({ => handwrittenInstanceAliases })
        if (aliases.get(nodeId) != handwrittenInstanceAliases.get(nodeId)) { return 0 }
        return if (aliases.contains(nodeId)) { handwrittenAliasIncarnations.get(nodeId).getOrDefault({ => 0 }) } else { 0 }
    }

    /// Declares (or replaces) the instance key a handwritten node belongs to.
    /// Safe to redeclare on every rebuild; the consumer owns the mapping.
    public func declareHandwrittenInstanceAlias(nodeId: Int64, instanceKey: String): Unit {
        let aliases = stagedHandwrittenInstanceAliases.getOrDefault({ => handwrittenInstanceAliases })
        let unchanged = aliases.get(nodeId) == Some(instanceKey)
        if (aliases.contains(nodeId)) {
            let _ = aliases.remove(nodeId)
        }
        aliases.add(nodeId, instanceKey)
        if (stagedHandwrittenInstanceAliases.isNone() && !unchanged) {
            if (handwrittenAliasIncarnations.contains(nodeId)) { let _ = handwrittenAliasIncarnations.remove(nodeId) }
            handwrittenAliasIncarnations.add(nodeId, nextCompositeInstanceIncarnation)
            nextCompositeInstanceIncarnation += 1
            if (handwrittenAliasNodes.contains(nodeId)) { let _ = handwrittenAliasNodes.remove(nodeId) }
        }
    }

    /// Drops all app-declared aliases in one call so a selection change never
    /// leaves a previous object's mapping behind.
    public func clearHandwrittenInstanceAliases(): Unit {
        if (let Some(staged) <- stagedHandwrittenInstanceAliases) { staged.clear() }
        else {
            handwrittenInstanceAliases.clear()
            handwrittenAliasIncarnations.clear()
            handwrittenAliasNodes.clear()
        }
    }

    /// Framework-assigned generation of one accepted composite instance. It is
    /// stable for a reorder of the same key and becomes a new value after the
    /// key was rebound, removed, or removed and re-added.
    public func compositeInstanceIncarnationForNodeId(nodeId: Int64): Int64 {
        if (let Some(element) <- acceptedCompositeElements.get(nodeId)) {
            return element.instanceIncarnation
        }
        return handwrittenAliasIncarnations.get(nodeId).getOrDefault({ => 0 })
    }

    /// True only while the accepted element for `nodeId` is still the exact
    /// binding an action intent was resolved from. The dispatcher checks this
    /// AFTER resolution and BEFORE the owner transaction, so an owner mapping
    /// that moved in between cannot be followed by the old press.
    public func compositeActionIntentIsBound(nodeId: Int64, actionName: String, instanceKey: String,
        ownerTargetResourceId: Int64, instanceIncarnation: Int64): Bool {
        let element = match (acceptedCompositeElements.get(nodeId)) {
            case Some(value) => value
            case None => return false
        }
        return element.role == CJGUI_COMPOSITE_ELEMENT_ACTION && element.actionName == actionName &&
            element.instanceKey == instanceKey && element.ownerTargetResourceId == ownerTargetResourceId &&
            element.instanceIncarnation == instanceIncarnation
    }

    /// The ONE action-dispatch route every generated consumer reuses: an
    /// instance-scoped intent must still match the accepted element (node,
    /// action, key, ORIGINAL owner target and generation) and then executes
    /// with exactly those identities; anything else is a retired binding and
    /// writes nothing. An ordinary command-capable action passes its captured
    /// owner through the same targeted overload. Legacy buttons keep the
    /// single-owner overload.
    /// Callers resolve the intent on the same owner turn that services this
    /// dispatch; this method takes no lock of its own.
    public func dispatchActionIntent(intent: CjguiGeneratedUiIntent,
        provider: CjguiGeneratedUiBindingProvider): CjguiComposableUiDispatchResult {
        if (intent.instanceKey.size > 0) {
            if (!compositeActionIntentIsBound(intent.nodeId, intent.actionName, intent.instanceKey,
                intent.ownerTargetResourceId, intent.instanceIncarnation)) {
                return CjguiComposableUiDispatchResult(false)
            }
            let outcome = provider.executeAction(intent.actionName, intent.nodeKey, intent.instanceKey,
                intent.ownerTargetResourceId, intent.instanceIncarnation)
            return CjguiComposableUiDispatchResult(outcome.applied)
        }
        if (intent.ownerTargetResourceId >= 0) {
            let spec = match (acceptedNodeForKey(intent.nodeKey)) {
                case Some(value) => value
                case None => return CjguiComposableUiDispatchResult(false)
            }
            if (spec.property("commandOption").isEmpty() || spec.actionName != intent.actionName ||
                keyForNodeId(intent.nodeId) != intent.nodeKey ||
                generatedCommandActionIncarnation(spec, intent.ownerTargetResourceId) != intent.instanceIncarnation ||
                provider.actionOperationResourceId(intent.actionName, "") != intent.ownerTargetResourceId) {
                return CjguiComposableUiDispatchResult(false)
            }
            let outcome = provider.executeAction(intent.actionName, intent.nodeKey, "",
                intent.ownerTargetResourceId, intent.instanceIncarnation)
            return CjguiComposableUiDispatchResult(outcome.applied)
        }
        let outcome = provider.executeAction(intent.actionName, intent.nodeKey)
        return CjguiComposableUiDispatchResult(outcome.applied)
    }

    /// True only when `key` is an instance the ACCEPTED scene still contains.
    /// A provider map entry alone is not enough: a removed or retired card must
    /// read as unknown rather than as a live object.
    public func isAcceptedCompositeInstanceKey(key: String): Bool {
        if (key.isEmpty()) {
            return false
        }
        for ((_, element) in acceptedCompositeElements) {
            if (element.instanceKey == key) {
                return true
            }
        }
        return false
    }

    /// Whether any composite binding is accepted. Used to keep the legacy
    /// single-owner projection only for a scene that has no composites at all.
    public func hasAcceptedCompositeBindings(): Bool {
        return acceptedCompositeElements.size > 0
    }

    /// The accepted instance key that uniquely binds `ownerResourceId`, or ""
    /// when no accepted instance (or more than one) does. Owner-addressed
    /// feedback must never guess between siblings.
    public func compositeInstanceKeyForOwnerTarget(ownerResourceId: Int64): String {
        return compositeInstanceMatchForOwnerTarget(ownerResourceId)[0]
    }

    /// Experimental. Returns the unique accepted key and whether the
    /// requested owner has multiple distinct instance keys.
    public func compositeInstanceMatchForOwnerTarget(ownerResourceId: Int64): (String, Bool) {
        var matched = ""
        for ((_, element) in acceptedCompositeElements) {
            if (element.instanceOwnerTargetResourceId != ownerResourceId || element.instanceKey.isEmpty()) {
                continue
            }
            if (!matched.isEmpty() && matched != element.instanceKey) {
                return ("", true)
            }
            matched = element.instanceKey
        }
        return (matched, false)
    }

    /// Accepted owner target for one instance key, or -1 when the key has no
    /// accepted composite element. Used to authorize/route per-owner reads.
    public func compositeOwnerTargetForInstance(key: String): Int64 {
        for ((_, element) in acceptedCompositeElements) {
            if (element.instanceKey == key && element.instanceOwnerTargetResourceId >= 0) {
                return element.instanceOwnerTargetResourceId
            }
        }
        return -1
    }

    /// The owner target an instance currently binds, derived from the same
    /// resolved field/action targeting the elements use. -1 keeps the legacy
    /// single-owner identity.
    private func compositeOwnerTargetFor(elements: ArrayList<CjguiCompositeElementSpec>, instanceKey: String,
        provider: CjguiGeneratedUiBindingProvider): Int64 {
        for (element in elements) {
            if (element.role == CJGUI_COMPOSITE_ELEMENT_FIELD && element.fieldId.size > 0) {
                let target = provider.fieldOperationResourceId(element.fieldId, instanceKey)
                if (target >= 0) {
                    return target
                }
            } else if (element.role == CJGUI_COMPOSITE_ELEMENT_ACTION && element.actionName.size > 0) {
                let target = provider.actionOperationResourceId(element.actionName, instanceKey)
                if (target >= 0) {
                    return target
                }
            }
        }
        return -1
    }

    /// Stable generation for the SAME key + SAME owner target; a changed owner
    /// target is a real rebind and allocates a NEW generation, so A→B→A can
    /// never revive the binding that existed before B. A candidate only stages
    /// its identity: a rejected candidate leaves the accepted table intact.
    private func compositeIncarnationForInstance(key: String, ownerResourceId: Int64,
        intoAcceptedTable: Bool): Int64 {
        if (let Some(value) <- compositeInstanceIncarnations.get(key)) {
            if (value.ownerResourceId == ownerResourceId) {
                return value.incarnation
            }
        }
        if (!intoAcceptedTable) {
            if (let Some(value) <- candidateCompositeInstanceIncarnations.get(key)) {
                if (value.ownerResourceId == ownerResourceId) {
                    return value.incarnation
                }
            }
        }
        let value = nextCompositeInstanceIncarnation
        nextCompositeInstanceIncarnation += 1
        let identity = CjguiCompositeInstanceIdentity(ownerResourceId, value)
        if (intoAcceptedTable) {
            compositeInstanceIncarnations.add(key, identity)
        } else {
            candidateCompositeInstanceIncarnations.add(key, identity)
        }
        return value
    }

    /// Publishes the identity table of the bindings that just became accepted.
    /// Removed keys lose their generation, so a later re-add is a NEW instance
    /// rather than the old session's target.
    private func publishCompositeInstanceIncarnations(
        bindings: HashMap<Int64, CjguiCompositeElementBinding>, fromCandidate: Bool): Unit {
        let published = HashMap<String, CjguiCompositeInstanceIdentity>()
        for ((_, binding) in bindings) {
            // The instance owner target is resolved once and carried by every
            // element; a container element never decides the instance identity.
            if (!published.contains(binding.instanceKey)) {
                published.add(binding.instanceKey,
                    CjguiCompositeInstanceIdentity(binding.instanceOwnerTargetResourceId,
                        binding.instanceIncarnation))
            }
        }
        compositeInstanceIncarnations = published
        if (fromCandidate) {
            candidateCompositeInstanceIncarnations = HashMap<String, CjguiCompositeInstanceIdentity>()
        }
    }

    /// Accepted binding of ONE declared element of ONE instance. The instance
    /// key and element key are both part of the identity: two cards of the same
    /// composition never share a select state or a write target.
    public func acceptedCompositeElementFor(instanceKey: String,
        elementKey: String): ?CjguiCompositeElementBinding {
        for ((_, element) in acceptedCompositeElements) {
            if (element.instanceKey == instanceKey && element.elementKey == elementKey) {
                return Some(element)
            }
        }
        return None
    }

    /// The SAME accepted binding the radio rows use, re-checked at commit time.
    /// A select popup that outlived a removal/rebind/disable cannot write: the
    /// captured owner target, node identity and generation must all still
    /// match the accepted element.
    public func compositionSelectIntent(instanceKey: String, elementKey: String, optionKey: String,
        ownerTargetResourceId: Int64, nodeId: Int64, instanceIncarnation: Int64): CjguiGeneratedUiIntent {
        let element = match (acceptedCompositeElementFor(instanceKey, elementKey)) {
            case Some(value) => value
            case None => return CjguiGeneratedUiIntent.none("composition_select_stale")
        }
        if (element.role != CJGUI_COMPOSITE_ELEMENT_FIELD || element.nodeId != nodeId ||
            element.ownerTargetResourceId != ownerTargetResourceId ||
            element.instanceIncarnation != instanceIncarnation) {
            return CjguiGeneratedUiIntent.none("composition_select_stale")
        }
        if (!element.ownerAvailable) {
            return CjguiGeneratedUiIntent.none("composition_select_unavailable")
        }
        let field = match (catalog.fieldFor(element.fieldId)) {
            case Some(value) => value
            case None => return CjguiGeneratedUiIntent.none("unknown_field")
        }
        for (option in element.choiceOptions) {
            if (option.key != optionKey) { continue }
            if (!option.enabled) {
                return CjguiGeneratedUiIntent.none("composition_select_option_disabled")
            }
            let value = if (field.editorKind == "BOOLEAN") {
                CjguiSharedOperationValue.boolean(option.value == "true")
            } else {
                CjguiSharedOperationValue.string(option.value)
            }
            return CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, element.instanceKey,
                "", fieldId: element.fieldId, writerOperation: element.writerOperation,
                ownerTargetResourceId: element.ownerTargetResourceId,
                argumentName: element.argumentName, value: value, instanceKey: element.instanceKey,
                nodeId: element.nodeId, instanceIncarnation: element.instanceIncarnation)
        }
        return CjguiGeneratedUiIntent.none("unknown_choice_option")
    }

    /// Accepted composite element bindings belonging to one instance key, so a
    /// consumer (or a test) can address an element without knowing its node id.
    public func compositeElementNodeIdsForKey(key: String): ArrayList<CjguiCompositeElementBinding> {
        let result = ArrayList<CjguiCompositeElementBinding>()
        for ((_, binding) in acceptedCompositeElements) {
            if (keyForNodeId(binding.nodeId) == key) {
                result.add(binding)
            }
        }
        return result
    }

    /// PUBLIC BINDING ADAPTER: resolves a raw control event into a typed intent,
    /// so every consumer dispatches through one contract instead of guessing from
    /// the control type.
    ///
    /// Two behaviours this fixes:
    ///   * a composite PRESET button activates (it is not a text change), yet it
    ///     must reach the field's owner writer with its declared constant - the
    ///     adapter resolves it from the element's role, never from the field's
    ///     editor kind;
    ///   * a control whose event is not a change for its field must not be
    ///     swallowed: if the accepted node declares an action, the adapter
    ///     resolves the ACTION intent instead of silently returning nothing.
    /// Whether one incoming layout node still matches the accepted binding the
    /// framework resolved for its identity. This is the composite counterpart of
    /// the ordinary generated node's `node_binding_mismatch` check: an object
    /// that was replaced while keeping the same node id must not be able to route
    /// its late event through the new object's owner binding.
    private func compositeElementNodeMatches(element: CjguiCompositeElementBinding, node: CjguiComposableUiLayoutNode): Bool {
        if (element.role == CJGUI_COMPOSITE_ELEMENT_FIELD) {
            if (element.runtimeTextNodeKind >= 0 &&
                (node.nodeKind != element.runtimeTextNodeKind || node.semanticId != element.semanticId)) {
                return false
            }
            return node.fieldId == element.fieldId && node.operationActionName == element.writerOperation &&
                node.operationResourceId == element.ownerTargetResourceId && (element.bindingResourceId <= 0 ||
                node.resourceId == element.bindingResourceId)
        }
        if (element.role == CJGUI_COMPOSITE_ELEMENT_PRESET) {
            return node.nodeKind == CJGUI_COMPOSABLE_UI_BUTTON && (element.bindingResourceId <= 0 || node.resourceId == element
                .bindingResourceId) && node.operationActionName == element.writerOperation &&
                node.operationResourceId == element.ownerTargetResourceId
        }
        if (element.role == CJGUI_COMPOSITE_ELEMENT_ACTION) {
            // The declared action reaches the owner through the adapter, so the
            // control itself must be the framework's generic action button. A
            // resolved owner target means a late press from an older object must
            // also carry the SAME target; a legacy -1 keeps the old shape.
            return node.nodeKind == CJGUI_COMPOSABLE_UI_BUTTON && node.actionName == "GENERATED_ACTION" &&
                (element.ownerTargetResourceId < 0 || node.operationResourceId == element.ownerTargetResourceId)
        }
        // A container element carries no owner binding; its identity is the check.
        return true
    }

    /// An accepted composite radio/segmented row is a DYNAMIC child of the
    /// element, not a declared element, so it has no key/accepted-binding row
    /// of its own. It is matched by the element's accepted semantic prefix and
    /// option key, and the resolved edit keeps the element's accepted writer,
    /// owner target and generation. This is deliberately NOT the single-owner
    /// Select controller's commit closure: a per-instance row must write the
    /// instance's own field.
    private func compositeChoiceIntent(node: CjguiComposableUiLayoutNode,
        eventKind: Int64): ?CjguiGeneratedUiIntent {
        if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) {
            return None
        }
        for ((_, element) in acceptedCompositeElements) {
            if (element.role != CJGUI_COMPOSITE_ELEMENT_FIELD || element.choiceOptions.size == 0) {
                continue
            }
            let prefix = "${element.semanticId}${CJGUI_SELECT_CHOOSE_SUFFIX}"
            if (!node.actionName.startsWith(prefix)) {
                continue
            }
            if (!node.semanticId.startsWith("${element.semanticId}-option-")) {
                return Some(CjguiGeneratedUiIntent.none("choice_row_binding_mismatch"))
            }
            let key = node.actionName[prefix.size..node.actionName.size]
            let field = match (catalog.fieldFor(element.fieldId)) {
                case Some(value) => value
                case None => return Some(CjguiGeneratedUiIntent.none("unknown_field"))
            }
            for (option in element.choiceOptions) {
                if (option.key != key) {
                    continue
                }
                if (!option.enabled || !element.ownerAvailable) {
                    return Some(CjguiGeneratedUiIntent.none("choice_option_unavailable"))
                }
                let value = if (field.editorKind == "BOOLEAN") {
                    CjguiSharedOperationValue.boolean(option.value == "true")
                } else {
                    CjguiSharedOperationValue.string(option.value)
                }
                return Some(CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, element.instanceKey,
                    "", fieldId: element.fieldId, writerOperation: element.writerOperation,
                    ownerTargetResourceId: element.ownerTargetResourceId,
                    argumentName: element.argumentName, value: value, instanceKey: element.instanceKey,
                    nodeId: element.nodeId, instanceIncarnation: element.instanceIncarnation))
            }
            return Some(CjguiGeneratedUiIntent.none("unknown_choice_option"))
        }
        return None
    }

    public func resolveIntent(node: CjguiComposableUiLayoutNode, eventKind: Int64, text: String,
        selectionStart!: Int64 = -1, selectionEnd!: Int64 = -1): CjguiGeneratedUiIntent {
        if (let Some(intent) <- compositeChoiceIntent(node, eventKind)) {
            return intent
        }
        let key = keyForNodeId(node.nodeId)
        if (key.isEmpty()) {
            // Handwritten aliases name accepted owner instances without
            // pretending that their controls belong to the generated tree.
            let instance = match (handwrittenInstanceAliases.get(node.nodeId)) {
                case Some(value) => value
                case None => return CjguiGeneratedUiIntent.none("unknown_node")
            }
            let accepted = match (handwrittenAliasNodes.get(node.nodeId)) {
                case Some(value) => value
                case None => return CjguiGeneratedUiIntent.none("handwritten_alias_not_accepted")
            }
            if (!sameHandwrittenAliasNode(accepted, node) ||
                accepted.semanticIncarnation != node.semanticIncarnation) {
                return CjguiGeneratedUiIntent.none("handwritten_alias_binding_mismatch")
            }
            if (!accepted.isEnabled || accepted.isReadOnly) {
                return CjguiGeneratedUiIntent.none("field_not_editable")
            }
            let field = match (catalog.fieldFor(accepted.fieldId)) {
                case Some(value) => value
                case None => return CjguiGeneratedUiIntent.none("unknown_field")
            }
            if (!field.acceptsChangeEventKind(eventKind)) {
                return CjguiGeneratedUiIntent.none("event_not_a_field_change")
            }
            if (node.resourceId != field.resourceId || node.operationActionName != field.writeActionName ||
                node.operationResourceId < 0) {
                return CjguiGeneratedUiIntent.none("node_binding_mismatch")
            }
            let value = if (field.editorKind == "BOOLEAN") {
                CjguiSharedOperationValue.boolean(text == "true")
            } else {
                CjguiSharedOperationValue.string(text)
            }
            return CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, "", "", fieldId: field.fieldId,
                writerOperation: field.writeActionName, ownerTargetResourceId: accepted.operationResourceId,
                argumentName: field.argumentName, value: value, instanceKey: instance, nodeId: node.nodeId,
                instanceIncarnation: compositeInstanceIncarnationForNodeId(node.nodeId),
                selectionStart: selectionStart, selectionEnd: selectionEnd)
        }
        // Composite element: the role and the resolved owner binding are the
        // framework's, not the consumer's.
        if (let Some(element) <- acceptedCompositeElements.get(node.nodeId)) {
            // The event's layout node must still match the CURRENT accepted
            // binding for this identity. A same-key rebind keeps the node id but
            // can change the owner target/resource; without this pre-check an
            // event produced by the OLD object would resolve through the new
            // binding and write the new owner. Only the fields the role really
            // carries are compared, so a container is never rejected for a field
            // it never had.
            if (!compositeElementNodeMatches(element, node)) {
                return CjguiGeneratedUiIntent.none("element_binding_mismatch")
            }
            if (element.role == CJGUI_COMPOSITE_ELEMENT_FIELD) {
                if (element.editorKind == "TEXT" && (element.fieldReadOnly || !element.ownerAvailable)) {
                    return CjguiGeneratedUiIntent.none("field_not_editable")
                }
                let field = match (catalog.fieldFor(element.fieldId)) {
                    case Some(value) => value
                    case None => return CjguiGeneratedUiIntent.none("unknown_field")
                }
                if (!field.acceptsChangeEventKind(eventKind)) {
                    return CjguiGeneratedUiIntent.none("event_not_a_field_change")
                }
                let value = if (field.editorKind == "BOOLEAN") {
                    CjguiSharedOperationValue.boolean(if (text == "true" || text == "false") {
                        text == "true"
                    } else {
                        !element.draftBoolean
                    })
                } else {
                    CjguiSharedOperationValue.string(text)
                }
                return CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, key, "", fieldId: element.fieldId,
                    writerOperation: element.writerOperation, ownerTargetResourceId: element.ownerTargetResourceId,
                    argumentName: element.argumentName, value: value, instanceKey: element.instanceKey,
                    nodeId: element.nodeId, instanceIncarnation: element.instanceIncarnation,
                    selectionStart: selectionStart, selectionEnd: selectionEnd)
            }
            if (element.role == CJGUI_COMPOSITE_ELEMENT_PRESET) {
                if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) {
                    return CjguiGeneratedUiIntent.none("event_not_an_activation")
                }
                // The declared constant goes to the owner unchanged: an
                // out-of-range preset must be refused by the owner's rule, never
                // clamped here.
                return CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, key, "", fieldId: element.fieldId,
                    writerOperation: element.writerOperation, ownerTargetResourceId: element.ownerTargetResourceId,
                    argumentName: element.argumentName, value: CjguiSharedOperationValue.string(element.presetValue),
                    instanceKey: element.instanceKey, nodeId: element.nodeId,
                    instanceIncarnation: element.instanceIncarnation)
            }
            if (element.role == CJGUI_COMPOSITE_ELEMENT_ACTION) {
                if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) {
                    return CjguiGeneratedUiIntent.none("event_not_an_activation")
                }
                return CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_ACTION, key, "",
                    ownerTargetResourceId: element.ownerTargetResourceId,
                    actionName: element.actionName, instanceKey: element.instanceKey,
                    nodeId: element.nodeId, instanceIncarnation: element.instanceIncarnation)
            }
            return CjguiGeneratedUiIntent.none("composite_container_event")
        }
        // Ordinary generated node: keep the same verification the consumers
        // performed themselves (declared writer, field id, binding resource), so
        // a stale or rebound node never writes another field.
        let spec = match (acceptedNodeForKey(key)) {
            case Some(value) => value
            case None => return CjguiGeneratedUiIntent.none("unknown_node_key")
        }
        if (!spec.fieldId.isEmpty()) {
            let field = match (catalog.fieldFor(spec.fieldId)) {
                case Some(value) => value
                case None => return CjguiGeneratedUiIntent.none("unknown_field")
            }
            if (field.acceptsChangeEventKind(eventKind)) {
                if (node.operationActionName.size == 0 || node.operationActionName != field.writeActionName ||
                    node.fieldId != spec.fieldId || node.resourceId != field.resourceId) {
                    return CjguiGeneratedUiIntent.none("node_binding_mismatch")
                }
                if (let Some(component) <- catalog.componentFor(spec.kind)) {
                    // A stable key keeps its slot across a presentation change.
                    // Late text edits must still come from the accepted kind.
                    if (component.presentation == "FIELD_TEXT" && node.nodeKind != generatedTextInputNodeKind(spec)) {
                        return CjguiGeneratedUiIntent.none("node_binding_mismatch")
                    }
                }
                if (node.operationResourceId < 0) {
                    return CjguiGeneratedUiIntent.none("owner_target_missing")
                }
                let value = if (field.editorKind == "BOOLEAN") {
                    CjguiSharedOperationValue.boolean(if (text == "true" || text == "false") {
                        text == "true"
                    } else {
                        true
                    })
                } else {
                    CjguiSharedOperationValue.string(text)
                }
                return CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, key, "", fieldId: spec.fieldId,
                    writerOperation: field.writeActionName, ownerTargetResourceId: node.operationResourceId,
                    argumentName: field.argumentName, value: value,
                    selectionStart: selectionStart, selectionEnd: selectionEnd)
            }
            // Not a change for that field: fall through to the action intent so an
            // activation is never swallowed by the field branch.
        }
        if (node.actionName == "GENERATED_ACTION") {
            let actionName = actionNameForKey(key)
            if (actionName.isEmpty()) {
                return CjguiGeneratedUiIntent.none("unknown_action_key")
            }
            // A stable key keeps its node id across a candidate rebind. The
            // event still carries the old accepted node object, so its declared
            // owner action must match the CURRENT accepted binding before a
            // late activation can reach the new action.
            if (node.operationActionName != actionName) {
                return CjguiGeneratedUiIntent.none("node_binding_mismatch")
            }
            if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) {
                return CjguiGeneratedUiIntent.none("event_not_an_activation")
            }
            if (!spec.property("commandOption").isEmpty()) {
                if (!node.isEnabled || node.operationResourceId < 0 ||
                    node.semanticIncarnation != generatedCommandActionIncarnation(spec, node.operationResourceId)) {
                    return CjguiGeneratedUiIntent.none("action_command_binding_mismatch")
                }
                return CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_ACTION, key, "", actionName: actionName,
                    ownerTargetResourceId: node.operationResourceId,
                    nodeId: node.nodeId, instanceIncarnation: node.semanticIncarnation)
            }
            return CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_ACTION, key, "", actionName: actionName)
        }
        return CjguiGeneratedUiIntent.none("unrouted_event")
    }

    // Only a CURRENT accepted generated slider may enter the shared field
    // adapter. A manually composed field uses the same adapter directly.
    func matchesFieldSlider(node: CjguiComposableUiLayoutNode): Bool {
        let key = keyForNodeId(node.nodeId)
        let spec = match (acceptedNodeForKey(key)) { case Some(value) => value; case None => return false }
        let component = match (catalog.componentFor(spec.kind)) { case Some(value) => value; case None => return false }
        if (component.presentation != "FIELD_SLIDER" || spec.fieldId != node.fieldId) { return false }
        let step = Int64.tryParse(spec.property("step")) ?? 1
        return node.nodeKind == CJGUI_COMPOSABLE_UI_SLIDER && node.pointerControlStep == step
    }

    /// Expands one node into ordinary components through the presentation its
    /// registered kind declares. An unregistered or unimplemented kind is an
    /// explicit render failure - it never degrades into a label. `nodeIdToKey`
    /// is updated for whichever table this render targets (accepted or
    /// candidate), so a candidate never mutates the accepted identity table.
    /// R9: build the existing CjguiNumericStepper for one integer field. Every
    /// node keeps the field's declared writer/owner route; the two buttons
    /// dispatch the public step family handled by the region, so the step and a
    /// typed edit share the same draft/validation/Apply path.
    private func generatedFieldReadOnly(fieldId: String): Bool {
        return match (catalog.fieldFor(fieldId)) {
            case Some(value) => value.readOnly
            case None => false
        }
    }

    /// The stepper's ± buttons keep a real named-style base. The field's
    /// `input` role intentionally has an EMPTY normal paint (the base supplies
    /// it), so handing only the input interaction to the buttons leaves them
    /// with a geometry-only base and no normal foreground/background in dark
    /// appearance. Reuse the existing `secondary_action` named style (same
    /// HIG role the generated action path uses), override only geometry, and
    /// keep that role's interaction for hover/pressed/focused/disabled.
    private func generatedNumericStepperStyle(editorStyle: CjguiComposableUiStyle,
        editorInteraction: CjguiComposableUiInteractionStyle, controlHeight: Int64): CjguiNumericStepperStyle {
        let fallback = CjguiComposableUiStyle(fixedWidth: 30, fixedHeight: controlHeight)
        let (buttonBase, buttonInteraction) = match (catalog.namedStyles().forName("secondary_action")) {
            case Some(named) => (named.localStyle(fixedWidth: 30, fixedHeight: controlHeight), named.interaction)
            case None => (fallback, editorInteraction)
        }
        return CjguiNumericStepperStyle(input: editorStyle, button: buttonBase,
            feedback: cjguiComposableFormValidationStyle(), buttonInteraction: buttonInteraction)
    }

    private func generatedIntegerStepperNode(spec: CjguiGeneratedUiNodeSpec, instance: CjguiComposableUiComponentInstance,
        nodeId: Int64, semanticId: String, valueText: String, bindingResourceId: Int64, ownerTarget: Int64,
        enabled: Bool, accessibleLabel: String, editorLabelVisible!: Bool = true,
        intoAcceptedTable!: Bool = true, validationError!: String = "",
        editorStyle!: CjguiComposableUiStyle = CjguiComposableUiStyle(),
        editorInteraction!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
        readOnly!: Bool = false): CjguiComposableUiNode {
        let field = match (catalog.fieldFor(spec.fieldId)) {
            case Some(value) => value
            case None => return cjguiComposableIntegerInput(nodeId, semanticId, "", valueText, bindingResourceId,
                CjguiComposableUiStyle(), enabled: false, fieldId: spec.fieldId)
        }
        let rowNodeId = allocatedElementNodeId(instance, "stepper-row")
        let inputNodeId = allocatedElementNodeId(instance, "stepper-input")
        let decrementNodeId = allocatedElementNodeId(instance, "stepper-decrement")
        let incrementNodeId = allocatedElementNodeId(instance, "stepper-increment")
        let presetsNodeId = allocatedElementNodeId(instance, "stepper-presets")
        let feedbackNodeId = allocatedElementNodeId(instance, "stepper-feedback")
        let controlHeight = if (editorStyle.fixedHeight > 0) { editorStyle.fixedHeight } else { 28 }
        let stepperStyle = generatedNumericStepperStyle(editorStyle, editorInteraction, controlHeight)
        // R7: the visible label and the accessible name are separate facts. A
        // hidden label renders the stepper without its own text while the
        // declared label remains the AX name below.
        let visibleLabel = if (editorLabelVisible) { accessibleLabel } else { "" }
        let binding = CjguiNumericStepperBinding(nodeId, semanticId, rowNodeId, presetsNodeId, inputNodeId,
            instance.semanticId("stepper-input"), decrementNodeId, instance.semanticId("stepper-decrement"),
            incrementNodeId, instance.semanticId("stepper-increment"), visibleLabel, valueText, field.minimum,
            field.maximum, 1, spec.fieldId, field.writeActionName, bindingResourceId, ownerTarget,
            "${CJGUI_GENERATED_STEP_DECREMENT_PREFIX}${spec.fieldId}",
            "${CJGUI_GENERATED_STEP_INCREMENT_PREFIX}${spec.fieldId}", feedbackNodeId: feedbackNodeId,
            enabled: enabled, readOnly: readOnly, feedback: validationError)
        let built = CjguiNumericStepper.build(binding, style: stepperStyle)
        // R9: the stepper's INTERNAL input node carries the field's declared
        // writer/owner route; registering its node id under the SAME spec key
        // routes a typed edit through the ordinary generated field path instead
        // of dying as unknown_node.
        // R9: the two step buttons are part of the SAME accepted stepper control
        // identity, so an event's node id must resolve back to this spec for the
        // accepted-identity check (input node alone is not enough).
        for (identityNodeId in [inputNodeId, decrementNodeId, incrementNodeId]) {
            if (intoAcceptedTable) {
                nodeIdToKey.add(identityNodeId, spec.key)
            } else {
                candidateNodeIdToKey.add(identityNodeId, spec.key)
            }
        }
        assignHiddenLeafAxLabel(built, accessibleLabel)
        return built
    }

    /// R7: after hiding a control's own label, keep the declared label as its
    /// accessible name so the field stays locatable (AX name, not visual text).
    private func assignHiddenLeafAxLabel(node: CjguiComposableUiNode, accessibleLabel: String): Unit {
        if (accessibleLabel.size == 0) {
            return
        }
        var stack = ArrayList<CjguiComposableUiNode>()
        stack.add(node)
        while (stack.size > 0) {
            let current = stack.remove(at: stack.size - 1)
            if (current.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
                current.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
                current.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
                current.nodeKind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT) {
                current.semanticLabel = accessibleLabel
                return
            }
            for (child in current.children()) {
                stack.add(child)
            }
        }
    }

    private func nodeFor(spec: CjguiGeneratedUiNodeSpec, provider: CjguiGeneratedUiBindingProvider,
        intoAcceptedTable: Bool, feedback: ?CjguiGeneratedUiFormFeedback): CjguiComposableUiNode {
        let declared = match (catalog.componentFor(spec.kind)) {
            case Some(value) => value
            case None => CjguiGeneratedUiComponentSpec("__unregistered__", ArrayList<CjguiGeneratedUiPropertySpec>(),
                false)
        }
        if (!declared.isImplemented()) {
            noteRenderFailure("component_not_implemented", spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        // Identity: the stable key maps to a deterministic identity slot in the
        // accepted expansion. Slots are allocated once per accepted key and
        // reused across re-orders, so an event still resolves to the same
        // object while the node id never overlaps the window's manual ids.
        let instance = registry.use("generated-${spec.key}")
        let registryNodeId = instance.nodeId("node")
        let nodeId = if (registryNodeId > 0) {
            800000 + registryNodeId
        } else {
            -1
        }
        let semanticId = instance.semanticId("node")
        refreshIdentities.add(spec.key, CjguiGeneratedUiRefreshIdentity(nodeId, semanticId))
        if (intoAcceptedTable) {
            nodeIdToKey.add(nodeId, spec.key)
        } else {
            candidateNodeIdToKey.add(nodeId, spec.key)
        }
        let style = styleFor(spec, intoAcceptedTable)
        let presentation = declared.presentation
        if (presentation == CJGUI_GENERATED_PRESENTATION_COMPOSITE) {
            return compositeFor(spec, provider, instance, intoAcceptedTable, feedback)
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_STACK) {
            let group = cjguiComposableStack(nodeId, semanticId, style)
            for (child in spec.children) {
                group.add(nodeFor(child, provider, intoAcceptedTable, feedback))
            }
            return group
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_WRAP) {
            let rowGap = match (parseGeneratedInteger(spec.property("rowGap"))) {
                case Some(value) => value
                case None => 0
            }
            let group = cjguiComposableWrap(nodeId, semanticId, style, rowGap: rowGap)
            for (child in spec.children) {
                group.add(nodeFor(child, provider, intoAcceptedTable, feedback))
            }
            return group
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_ASPECT_RATIO) {
            if (spec.children.size != 1) {
                noteRenderFailure("aspect_ratio_requires_one_child", spec.key)
                return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
            }
            let aspectWidth = match (parseGeneratedInteger(spec.property("aspectWidth"))) {
                case Some(value) => value
                case None => 16
            }
            let aspectHeight = match (parseGeneratedInteger(spec.property("aspectHeight"))) {
                case Some(value) => value
                case None => 9
            }
            let frame = cjguiComposableAspectRatio(nodeId, semanticId, aspectWidth, aspectHeight, style)
            frame.add(nodeFor(spec.children[0], provider, intoAcceptedTable, feedback))
            return frame
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_SPACER) {
            let axis = if (spec.property("axis") == "vertical") {
                CjguiComposableUiSplitAxis.VERTICAL
            } else {
                CjguiComposableUiSplitAxis.HORIZONTAL
            }
            let minimum = match (parseGeneratedInteger(spec.property("minimum"))) {
                case Some(value) => value
                case None => 0
            }
            let weight = match (parseGeneratedInteger(spec.property("weight"))) {
                case Some(value) => value
                case None => 1
            }
            return cjguiComposableSpacer(nodeId, semanticId, axis: axis, grow: weight, minimumSize: minimum)
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_VERTICAL || presentation ==
            CJGUI_GENERATED_PRESENTATION_HORIZONTAL) {
            let group = if (presentation == CJGUI_GENERATED_PRESENTATION_VERTICAL) {
                cjguiComposableVertical(nodeId, semanticId, style)
            } else if (let Some(threshold) <- parseGeneratedInteger(spec.property("stackBelow"))) {
                cjguiComposableAdaptiveRow(nodeId, semanticId, threshold, style)
            } else {
                cjguiComposableHorizontal(nodeId, semanticId, style)
            }
            for (child in spec.children) {
                group.add(nodeFor(child, provider, intoAcceptedTable, feedback))
            }
            return group
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_TAB_PAGE) {
            // A page wrapper contributes ONLY its page metadata: its single child
            // is the content the container presents.
            if (spec.children.size != 1) {
                noteRenderFailure("tabs_page_requires_one_content", spec.key)
                return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
            }
            return nodeFor(spec.children[0], provider, intoAcceptedTable, feedback)
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_TABS) {
            if (spec.children.size < 2 || spec.children.size > 3) {
                noteRenderFailure("tabs_require_two_or_three_pages", spec.key)
                return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
            }
            let declaredPage = spec.property("initialPage")
            let titleHeight = match (parseGeneratedInteger(spec.property("titleHeight"))) {
                case Some(value) => value
                case None => 28
            }
            // The instance's OWN active page wins over the declaration, so an
            // ordinary refresh or a reorder never moves a person back to the
            // declared page; a removed page falls back through reconcile().
            let state = tabsStateForInstance(spec.key, declaredPage)
            let keys = ArrayList<String>()
            let pages = ArrayList<CjguiComposableUiTabPage>()
            for (pageSpec in spec.children) {
                let pageKey = pageSpec.property("pageKey")
                let pageTitle = pageSpec.property("pageTitle")
                let enabled = !(pageSpec.property("disabled") == "true")
                keys.add(pageKey)
                pages.add(
                    CjguiComposableUiTabPage(pageKey, pageTitle, nodeFor(pageSpec, provider, intoAcceptedTable, feedback),
                        enabled: enabled))
            }
            instanceViews.reconcileTabs(state, keys, declaredPage, intoAcceptedTable)
            let scope = CjguiComposableUiIdentityScope("generated-${spec.key}")
            // ONE registered named style feeds BOTH the title's base paint and
            // its interaction states - the same pair the handwritten tabs entry
            // accepts, resolved through the same staged/accepted named-style
            // transaction as every other node. No title paint is invented here.
            // ONE resolution of the role packages base + interaction together
            // (the same whole-group binding the handwritten entry accepts).
            let titleBound = match (namedStyleDefinition(spec.property("titleStyle"), intoAcceptedTable)) {
                case Some(definition) => CjguiComposableUiBoundStyle(definition.base, definition.interaction)
                case None => CjguiComposableUiBoundStyle(CjguiComposableUiStyle(), CjguiComposableUiInteractionStyle())
            }
            return cjguiComposableTabs(scope, semanticId, pages, state, style, titleHeight: titleHeight,
                titleStyle: titleBound.style, titleInteraction: titleBound.interaction, containerNodeId: nodeId)
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_SPLIT) {
            if (spec.children.size != 2) {
                noteRenderFailure("split_requires_two_children", spec.key)
                return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
            }
            let first = nodeFor(spec.children[0], provider, intoAcceptedTable, feedback)
            let second = nodeFor(spec.children[1], provider, intoAcceptedTable, feedback)
            let firstSize = match (parseGeneratedInteger(spec.property("firstSize"))) {
                case Some(value) => value
                case None => 0
            }
            let firstMinimum = match (parseGeneratedInteger(spec.property("firstMinimum"))) {
                case Some(value) => value
                case None => 120
            }
            let secondMinimum = match (parseGeneratedInteger(spec.property("secondMinimum"))) {
                case Some(value) => value
                case None => 120
            }
            // The scoped split owns the divider identity and the one size rule
            // shared by drag and keyboard; the declaration only seeds the initial
            // size and the bounds.
            let scope = CjguiComposableUiIdentityScope("generated-${spec.key}")
            // The instance's OWN view state wins over the declaration, so a human
            // drag is never reset by re-submitting the same structure; the state
            // object is attached to BOTH panes' container and divider so the
            // framework can apply its ONE size rule to the accepted track.
            let splitState = splitStateForInstance(spec.key, firstSize, firstMinimum: firstMinimum,
                secondMinimum: secondMinimum)
            let effectiveFirstSize = splitState.firstSize()
            return cjguiComposableScopedSplitView(scope, semanticId, first, second,
                CjguiComposableUiSplitAxis.HORIZONTAL, effectiveFirstSize, firstMinimum, secondMinimum, style,
                splitState: splitState, containerNodeId: nodeId)
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_SCROLL) {
            // Exactly one content child (validation enforces the declared
            // childLimit). The viewport is per stable instance key, and the
            // framework's own wheel/焦点 path applies to it like any other.
            let initialOffset = match (parseGeneratedInteger(spec.property("offset"))) {
                case Some(value) => value
                case None => 0
            }
            let viewport = scrollViewportForInstance(spec.key, initialOffset)
            let scroll = cjguiComposableScrollArea(nodeId, semanticId, viewport, style)
            if (spec.property("semanticRole") == "outline") {
                scroll.semanticRole = CJGUI_COMPOSABLE_UI_SEMANTIC_TREE
                scroll.semanticLabel = spec.property("semanticLabel")
            }
            for (child in spec.children) {
                scroll.add(nodeFor(child, provider, intoAcceptedTable, feedback))
            }
            return scroll
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_IMAGE) {
            let key = spec.property("resource")
            let version = match (parseGeneratedInteger(spec.property("resourceVersion"))) {
                case Some(value) => value
                case None => 0
            }
            let bindingKey = CjguiGeneratedUiStructureHolder.imageBindingKey(key, version)
            let resolved = match (if (intoAcceptedTable) {
                acceptedImageBindings.get(bindingKey)
            } else {
                candidateImageBindings.get(bindingKey)
            }) {
                case Some(value) => value
                case None => match (catalog.imageResourceFor(key, version)) {
                    case Some(value) =>
                        if (intoAcceptedTable) {
                            // An accepted structure should always carry its own
                            // binding; resolving from the live catalog here only
                            // serves a build outside the commit path and is
                            // cached so the next refresh cannot lose it.
                            acceptedImageBindings.add(bindingKey, value)
                        } else {
                            candidateImageBindings.add(bindingKey, value)
                            // The candidate now HOLDS this published identity, so
                            // the bounded identity table may not forget it even if
                            // the candidate is later rejected within this round.
                            catalog.retainImageIdentity(value.key, value.version)
                        }
                        value
                    case None =>
                        // Validation already refused an unresolvable reference; this
                        // path only exists for a build performed outside a validated
                        // candidate and must not fabricate a path.
                        noteRenderFailure("image_resource_not_registered", spec.key)
                        return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
                }
            }
            // The SAME native image node the handwritten tree builds: the
            // application-resolved raster path plus the logical identity and
            // version, with the shared Style driving its size/layout.
            let mode = if (spec.property("contentMode") == "fill") {
                2
            } else {
                1
            }
            return cjguiComposableImage(nodeId, semanticId, resolved.rasterPath, style, contentMode: mode,
                imageResourceId: resolved.key, imageResourceVersion: resolved.version,
                interactionStyle: interactionStyleFor(spec, intoAcceptedTable))
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_LABEL) {
            let decoded = cjguiDecodeGeneratedTextRuns(spec.property("text"), spec.property("textRuns"), style,
                { key, version => resolvedFontReference(key, version, intoAcceptedTable) })
            if (!decoded.reason.isEmpty()) {
                return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
            }
            return cjguiComposableText(nodeId, semanticId, spec.property("text"), style,
                textStyleRuns: decoded.runs, interactionStyle: interactionStyleFor(spec, intoAcceptedTable))
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_ACTION) {
            let label = if (spec.property("label").size > 0) {
                spec.property("label")
            } else if (let Some(action) <- catalog.actionFor(spec.actionName)) {
                action.label
            } else {
                spec.actionName
            }
            let option = catalog.actionCommandOptionFor(spec.property("commandOption"))
            let owner = if (option.isSome()) { provider.actionOperationResourceId(spec.actionName, "") } else { -1 }
            let action = cjguiComposableButton(nodeId, semanticId, label, "GENERATED_ACTION", nodeId, style,
                enabled: actionEnabledFor(provider, spec.actionName, feedback: feedback) &&
                    spec.property("disabled") != "true" && (option.isNone() || owner >= 0),
                operationActionName: spec.actionName, operationResourceId: owner,
                interactionStyle: interactionStyleFor(spec, intoAcceptedTable))
            if (let Some(command) <- option) {
                action.semanticIncarnation = generatedCommandActionIncarnation(spec, owner)
                refreshIdentities.add(spec.key, CjguiGeneratedUiRefreshIdentity(nodeId, semanticId, command))
            } else {
                action.semanticIncarnation = generatedSemanticActionIncarnation(spec.actionName)
            }
            if (spec.property("semanticRole") == "row") {
                action.semanticRole = CJGUI_COMPOSABLE_UI_SEMANTIC_TREE_ROW
                action.semanticLabel = if (spec.property("semanticLabel").size > 0) {
                    spec.property("semanticLabel")
                } else {
                    label
                }
                action.semanticSelected = spec.property("semanticSelected") == "true"
                action.semanticExpandable = spec.property("semanticExpandable") == "true"
                action.semanticExpanded = spec.property("semanticExpanded") == "true"
                action.semanticLevel = match (parseGeneratedInteger(spec.property("semanticLevel"))) {
                    case Some(value) => value
                    case None => 0
                }
                action.semanticKey = if (spec.property("semanticRowKey").size > 0) {
                    spec.property("semanticRowKey")
                } else {
                    spec.key
                }
                action.semanticParentKey = spec.property("semanticParentKey")
            }
            return action
        }
        let fieldOption = catalog.fieldFor(spec.fieldId)
        if (let None <- fieldOption) {
            noteRenderFailure("field_not_registered", spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        let field = match (fieldOption) {
            case Some(value) => value
            case None => CjguiGeneratedUiFieldSpec("", "", "", -1)
        }
        if (field.writeActionName.isEmpty()) {
            noteRenderFailure("field_has_no_write_operation", spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        // The shared field resource and the owner target come from the field
        // definition plus the live provider, never from a kind-name switch.
        let bindingResourceId = if (field.resourceId > 0) {
            field.resourceId
        } else {
            nodeId
        }
        let ownerTarget = match (feedback) {
            case Some(state) => state.ownerResourceId
            case None => provider.fieldOperationResourceId(spec.fieldId)
        }
        if (presentation == "FIELD_SLIDER") {
            let appearance = CjguiComposableUiSliderAppearance(
                track: declaredColor(spec.properties, "trackColor", CjguiComposableUiSliderAppearance().track),
                fill: declaredColor(spec.properties, "fillColor", CjguiComposableUiSliderAppearance().fill),
                thumb: declaredColor(spec.properties, "thumbColor", CjguiComposableUiSliderAppearance().thumb),
                thumbDiameter: Int64.tryParse(spec.property("thumbDiameter")) ?? 16,
                trackThickness: Int64.tryParse(spec.property("trackThickness")) ?? 4)
            let slider = cjguiComposableFieldSlider(nodeId, semanticId, field, provider, style,
                step: Int64.tryParse(spec.property("step")) ?? 1, appearance: appearance,
                interactionStyle: if (spec.property("style").size == 0) { cjguiComposableSliderInteractionStyle() }
                    else { interactionStyleFor(spec, intoAcceptedTable) })
            if (spec.property("label").size > 0) { slider.semanticLabel = spec.property("label") }
            return slider
        }
        // A generated choice presentation consumes the SAME declared binding,
        // options and owner commit as the handwritten control. It contributes
        // only its allocated presentation identity; value, availability, error
        // and the commit all derive from ONE frozen feedback projection.
        if (presentation == "FIELD_SELECT" || presentation == "FIELD_RADIO_GROUP" ||
            presentation == "FIELD_SEGMENTED") {
            let declaredChoice = match (provider.generatedSelectBinding(spec.fieldId)) {
                case Some(value) => value
                case None =>
                    noteRenderFailure("choice_options_missing", spec.key)
                    return cjguiComposableText(nodeId, semanticId, "未声明选项：${spec.fieldId}",
                        CjguiComposableUiStyle(fixedHeight: 28, textColor: CjguiComposableUiColor(0.55, 0.36, 0.20, 1.0)))
            }
            let label = spec.property("label")
            // ONE frozen fact set: when the accepted feedback carries this field
            // (same resource, same owner), value, availability and validation
            // error all come from that snapshot; otherwise they all come from
            // the live provider. The two sources are never mixed in one frame.
            var frozenValue = ""
            var frozenError = ""
            var frozenEnabled = fieldEnabledFor(provider, spec.fieldId, ownerTarget)
            if (let Some(state) <- feedback) {
                if (let Some(value) <- state.fieldFor(spec.fieldId)) {
                    if (value.resourceId == bindingResourceId && state.ownerResourceId == ownerTarget) {
                        let availability = state.fieldAvailability(spec.fieldId)
                        frozenValue = value.draftText
                        frozenError = value.validationError
                        frozenEnabled = availability.known && availability.isAvailable && ownerTarget >= 0
                    } else {
                        frozenValue = provider.draftText(spec.fieldId)
                    }
                } else {
                    frozenValue = provider.draftText(spec.fieldId)
                }
            } else {
                frozenValue = provider.draftText(spec.fieldId)
            }
            if (presentation == "FIELD_SELECT") {
                if (label.size > 0 && declaredChoice.select.selectedLabel().size == 0) {
                    noteRenderFailure("select_label_unavailable", spec.key)
                }
                // The declared `searchable` property extends the binding's own
                // constructor declaration; a style declared on the node reaches
                // the trigger the same way a handwritten style does.
                declaredChoice.declare(frozenValue,
                    enabled: frozenEnabled && !field.readOnly,
                    placeholder: if (spec.property("placeholder").size > 0) { spec.property("placeholder") } else { label },
                    style: if (specDeclaresStyleProperties(spec)) {
                        Some(CjguiSelectStyle(trigger: style))
                    } else {
                        None
                    },
                    searchable: spec.property("searchable") == "true",
                    error: frozenError)
                let trigger = declaredChoice.select.trigger(nodeId: nodeId, semanticId: semanticId)
                trigger.semanticLabel = if (label.size > 0) {
                    "${label}：${declaredChoice.select.selectedLabel()}"
                } else {
                    declaredChoice.select.selectedLabel()
                }
                if (frozenError.size == 0) { return trigger }
                return choiceValidationGroup(instance, semanticId, trigger, frozenError)
            }
            // RadioGroup and Segmented presentations of the same field: the
            // binding owns the ONE instance per scope, so the scene builder and
            // the consumer's event router see the same interaction state.
            // The always-visible presentations reuse the ONE public choice
            // group over the SAME frozen facts the select projection derived;
            // the binding registers the action family for event routing.
            let declaresStyle = specDeclaresStyleProperties(spec)
            declaredChoice.declare(frozenValue, enabled: frozenEnabled && !field.readOnly,
                style: if (declaresStyle) { Some(CjguiSelectStyle(trigger: style)) } else { None },
                error: frozenError)
            // The declared style must reach the REAL group container/rows, not
            // only the parsed style value: the same resolved style and
            // interaction the select trigger receives feeds the choice group.
            let choiceStyle: ?CjguiChoiceGroupStyle = if (declaresStyle) {
                Some(CjguiChoiceGroupStyleTheme.fromResolvedStyle(style,
                    interaction: interactionStyleFor(spec, intoAcceptedTable)))
            } else {
                None
            }
            let instanceScope = "choice-${cjguiCommonControlKey(spec.key)}-${spec.fieldId}"
            let node = if (presentation == "FIELD_RADIO_GROUP") {
                declaredChoice.radioGroupNode(instanceScope, semanticId, label: label, nodeId: nodeId,
                    style: choiceStyle)
            } else {
                declaredChoice.segmentedNode(instanceScope, semanticId, label: label, nodeId: nodeId,
                    style: choiceStyle)
            }
            return node
        }
        let multilineText = presentation == "FIELD_TEXT" &&
            generatedTextInputNodeKind(spec) == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
        if (let Some(state) <- feedback) {
            if (let Some(descriptor) <- state.descriptorFor(spec.fieldId)) {
                if (let Some(value) <- state.fieldFor(spec.fieldId)) {
                    if (value.resourceId == bindingResourceId && state.ownerResourceId == ownerTarget) {
                        let availability = state.fieldAvailability(spec.fieldId)
                        // View restrictions apply only to a matching field in this owner snapshot.
                        let viewReadOnly = presentation == "FIELD_TEXT" && !availability.isAvailable &&
                            state.isTextReadOnlyInView(spec.fieldId)
                        let enabled = availability.known && ownerTarget >= 0 &&
                            (availability.isAvailable || viewReadOnly ||
                                (descriptor.readOnly && availability.reason == "field_read_only"))
                        // R7: same visible-label / accessible-name split as the
                        // unbound leaf path. The bound field keeps the owner's
                        // exact validation fact; only its editor label differs.
                        let declaredLabel = spec.property("label")
                        let labelHidden = spec.property("labelVisible") == "false"
                        // R7: an omitted label keeps the existing declaration
                        // fallback for BOTH the visible text (when not hidden)
                        // and the accessible name; explicit hiding never
                        // restores the visible default label.
                        let resolvedLabel = if (declaredLabel.size > 0) {
                            declaredLabel
                        } else {
                            field.label
                        }
                        // R9: the stepper presentation replaces only the editor,
                        // not the field/owner/validation facts.
                        if (presentation == "FIELD_INTEGER" && spec.property("stepper") == "true") {
                            return generatedIntegerStepperNode(spec, instance, nodeId, semanticId,
                                value.draftText, bindingResourceId, ownerTarget, enabled, resolvedLabel,
                                editorLabelVisible: !labelHidden, intoAcceptedTable: intoAcceptedTable,
                                validationError: value.validationError, editorStyle: style,
                                editorInteraction: interactionStyleFor(spec, intoAcceptedTable),
                                readOnly: descriptor.readOnly)
                        }
                        // Reserve stable local slots even while no error is visible.
                        // The original editor identity remains the input/event target.
                        let built = cjguiComposableBoundFormField(
                            allocatedElementNodeId(instance, "form-feedback"), instance.semanticId("form-feedback"),
                            nodeId, allocatedElementNodeId(instance, "form-validation"), descriptor, value, ownerTarget,
                            style, cjguiComposableFormValidationStyle(), editorSemanticId: semanticId,
                            validationSemanticId: instance.semanticId("form-validation"),
                            // The owner's exact validation fact, the same one
                            // the handwritten form and the public fields read
                            // return; a generic paraphrase would make the two
                            // projections disagree about the same object.
                            validationDisplayMessage: value.validationError,
                            enabled: enabled,
                            readOnly: viewReadOnly,
                            editorLabel: resolvedLabel,
                            editorLabelVisible: !labelHidden,
                            multilineText: multilineText,
                            textOperationActionName: field.writeActionName,
                            booleanOperationActionName: field.writeActionName,
                            interactionStyle: interactionStyleFor(spec, intoAcceptedTable))
                        if (labelHidden) {
                            assignHiddenLeafAxLabel(built, resolvedLabel)
                        }
                        return built
                    }
                }
            }
        }
        // The declared field value comes from the application's live draft,
        // exactly like the handwritten form: a legally empty draft is a draft
        // and must not be replaced by the applied value.
        // R7: the visible label and the accessible name are separate facts.
        // `labelVisible=false` hides the control's own label (an external label
        // column draws it) while the declared label remains the AX name, so the
        // control is still locatable. Default behaviour is unchanged.
        let declaredLabel = spec.property("label")
        let labelVisible = spec.property("labelVisible") != "false"
        // R7: omitted label falls back to the field declaration for the visible
        // text (unless explicitly hidden) and for the accessible name.
        let resolvedLabel = if (declaredLabel.size > 0) { declaredLabel } else { field.label }
        let visibleLabel = if (labelVisible) { resolvedLabel } else { "" }
        if (presentation == "FIELD_BOOLEAN") {
            let draft = provider.draftBoolean(spec.fieldId) ?? false
            let built = cjguiComposableBooleanInput(nodeId, semanticId, visibleLabel, draft, bindingResourceId,
                style, enabled: fieldEnabledFor(provider, spec.fieldId, ownerTarget) && !generatedFieldReadOnly(spec.fieldId),
                fieldId: spec.fieldId,
                operationActionName: field.writeActionName, operationResourceId: ownerTarget, displayValueRole: "draft",
                interactionStyle: interactionStyleFor(spec, intoAcceptedTable))
            built.semanticLabel = resolvedLabel
            return built
        }
        let value = provider.draftText(spec.fieldId)
        if (presentation == "FIELD_INTEGER" && spec.property("stepper") == "true") {
            // R9: reuse the existing CjguiNumericStepper. Its input node keeps
            // the declared writer/owner route; the two buttons dispatch the
            // public step action family handled by the region.
            let rowNodeId = allocatedElementNodeId(instance, "stepper-row")
            let inputNodeId = allocatedElementNodeId(instance, "stepper-input")
            let decrementNodeId = allocatedElementNodeId(instance, "stepper-decrement")
            let incrementNodeId = allocatedElementNodeId(instance, "stepper-increment")
            let presetsNodeId = allocatedElementNodeId(instance, "stepper-presets")
            let feedbackNodeId = allocatedElementNodeId(instance, "stepper-feedback")
            let controlHeight = if (style.fixedHeight > 0) { style.fixedHeight } else { 28 }
            let stepperStyle = generatedNumericStepperStyle(style,
                interactionStyleFor(spec, intoAcceptedTable), controlHeight)
            let stepperBinding = CjguiNumericStepperBinding(nodeId, semanticId, rowNodeId, presetsNodeId,
                inputNodeId, instance.semanticId("stepper-input"), decrementNodeId,
                instance.semanticId("stepper-decrement"), incrementNodeId,
                instance.semanticId("stepper-increment"), visibleLabel, value, field.minimum, field.maximum, 1,
                spec.fieldId, field.writeActionName, bindingResourceId, ownerTarget,
                "${CJGUI_GENERATED_STEP_DECREMENT_PREFIX}${spec.fieldId}",
                "${CJGUI_GENERATED_STEP_INCREMENT_PREFIX}${spec.fieldId}",
                feedbackNodeId: feedbackNodeId, enabled: fieldEnabledFor(provider, spec.fieldId, ownerTarget),
                readOnly: generatedFieldReadOnly(spec.fieldId))
            let built = CjguiNumericStepper.build(stepperBinding, style: stepperStyle)
            // R9: register the internal input node under the SAME spec key so a
            // typed edit resolves through the ordinary field path.
            for (identityNodeId in [inputNodeId, decrementNodeId, incrementNodeId]) {
                if (intoAcceptedTable) {
                    nodeIdToKey.add(identityNodeId, spec.key)
                } else {
                    candidateNodeIdToKey.add(identityNodeId, spec.key)
                }
            }
            let rows = built.children()
            if (rows.size > 0) {
                let inputRow = rows[0]
                let inputs = inputRow.children()
                if (inputs.size > 0) { inputs[0].semanticLabel = resolvedLabel }
            }
            return built
        }
        if (presentation == "FIELD_INTEGER") {
            let built = cjguiComposableIntegerInput(nodeId, semanticId, visibleLabel, value, bindingResourceId,
                style, enabled: fieldEnabledFor(provider, spec.fieldId, ownerTarget),
                readOnly: generatedFieldReadOnly(spec.fieldId), fieldId: spec.fieldId,
                operationActionName: field.writeActionName, operationResourceId: ownerTarget, displayValueRole: "draft",
                interactionStyle: interactionStyleFor(spec, intoAcceptedTable))
            built.semanticLabel = resolvedLabel
            return built
        }
        let built = cjguiComposableFieldTextInput(nodeId, semanticId, visibleLabel, value, bindingResourceId, style,
            multilineText,
            enabled: fieldEnabledFor(provider, spec.fieldId, ownerTarget),
            readOnly: generatedFieldReadOnly(spec.fieldId), fieldId: spec.fieldId, operationActionName: field.writeActionName,
            operationResourceId: ownerTarget,
            interactionStyle: interactionStyleFor(spec, intoAcceptedTable))
        built.semanticLabel = resolvedLabel
        return built
    }

    private func noteRenderFailure(reason: String, key: String): Unit {
        if (renderFailureReason.isEmpty()) {
            renderFailureReason = reason
            renderFailurePath = key
        }
    }

    /// Whether the node declared any style/paint property. A choice trigger
    /// that declared a style must receive it; one that declared none keeps the
    /// control's own default trigger style instead of a blank override.
    private func specDeclaresStyleProperties(spec: CjguiGeneratedUiNodeSpec): Bool {
        for ((name, _) in spec.properties) {
            if (CjguiGeneratedUiPresentation.isPaintPropertyName(name) ||
                CjguiGeneratedUiPresentation.isStylePropertyName(name) || name == "style") {
                return true
            }
        }
        return false
    }

    /// The owner's exact validation fact under a choice presentation, as a
    /// readable row beside the control - the same shape the bound form field
    /// uses, never a paraphrase of the machine reason.
    private func choiceValidationGroup(instance: CjguiComposableUiComponentInstance, semanticId: String,
        control: CjguiComposableUiNode, errorText: String): CjguiComposableUiNode {
        let group = cjguiComposableVertical(-1, "${semanticId}-field", CjguiComposableUiStyle(gap: 3, growX: 1))
        group.add(control)
        group.add(cjguiComposableText(allocatedElementNodeId(instance, "choice-validation"),
            instance.semanticId("choice-validation"), errorText, cjguiComposableFormValidationStyle()))
        return group
    }

    /// The enabled projection of one field: the owner's CURRENT availability when
    /// it can be evaluated, and only the legacy "a target exists" test when the
    /// provider reports it cannot evaluate a condition. The control keeps its
    /// target and its draft either way: becoming unavailable must not silently
    /// move the edit to another object or discard what was typed.
    private func fieldEnabledFor(provider: CjguiGeneratedUiBindingProvider, fieldId: String, ownerTarget: Int64,
        instanceKey!: String = "", feedback!: ?CjguiGeneratedUiFormFeedback = None): Bool {
        let availability = match (feedback) {
            case Some(value) => value.fieldAvailability(fieldId)
            case None => if (instanceKey.size > 0) {
                provider.fieldAvailability(fieldId, instanceKey)
            } else {
                provider.fieldAvailability(fieldId)
            }
        }
        if (availability.known) {
            // The enabled state is the projection of the owner's answer AND the
            // visible-control constraint (with no owner target there is nothing
            // to edit), never a permission of its own.
            return ownerTarget >= 0 && (availability.isAvailable ||
                (generatedFieldReadOnly(fieldId) && availability.reason == "field_read_only"))
        }
        return ownerTarget >= 0
    }

    /// The enabled projection of one action, on the same terms.
    private func actionEnabledFor(provider: CjguiGeneratedUiBindingProvider, actionName: String,
        instanceKey!: String = "", feedback!: ?CjguiGeneratedUiFormFeedback = None): Bool {
        let availability = match (feedback) {
            case Some(value) => value.actionAvailability(actionName)
            case None => if (instanceKey.size > 0) {
                provider.actionAvailability(actionName, instanceKey)
            } else {
                provider.actionAvailability(actionName)
            }
        }
        if (availability.known) {
            return availability.isAvailable
        }
        if (feedback.isSome()) { return false }
        return provider.actionAvailable(actionName)
    }

    /// The owner's reason when a field is currently blocked ("" otherwise), so a
    /// frozen control can explain itself while staying readable.
    private func fieldBlockedReasonFor(provider: CjguiGeneratedUiBindingProvider, fieldId: String,
        instanceKey!: String = "", feedback!: ?CjguiGeneratedUiFormFeedback = None): String {
        let availability = match (feedback) {
            case Some(value) => value.fieldAvailability(fieldId)
            case None => if (instanceKey.size > 0) {
                provider.fieldAvailability(fieldId, instanceKey)
            } else {
                provider.fieldAvailability(fieldId)
            }
        }
        if (availability.known && !availability.isAvailable) {
            return availability.reason
        }
        return ""
    }

    private func actionBlockedReasonFor(provider: CjguiGeneratedUiBindingProvider, actionName: String,
        instanceKey!: String = "", feedback!: ?CjguiGeneratedUiFormFeedback = None): String {
        let availability = match (feedback) {
            case Some(value) => value.actionAvailability(actionName)
            case None => if (instanceKey.size > 0) {
                provider.actionAvailability(actionName, instanceKey)
            } else {
                provider.actionAvailability(actionName)
            }
        }
        if (availability.known && !availability.isAvailable) {
            return availability.reason
        }
        return ""
    }

    /// The draft the ONE instance snapshot publishes for a field. Falls back to
    /// the provider only when that snapshot carries no projection for it.
    private func compositeDraftText(provider: CjguiGeneratedUiBindingProvider, fieldId: String,
        instanceKey: String, feedback: ?CjguiGeneratedUiFormFeedback): String {
        if (let Some(value) <- feedback) {
            if (let Some(field) <- value.fieldFor(fieldId)) {
                return field.draftText
            }
        }
        return provider.draftText(fieldId, instanceKey)
    }

    /// The BOOLEAN draft of the SAME frozen snapshot a TEXT field already reads.
    /// A boolean used to take the live provider value while its availability and
    /// reason came from the frozen feedback, which could show one generation's
    /// value beside another generation's error. When the snapshot carries the
    /// field, its draft text is authoritative ("true" = checked); the live
    /// provider is only the legacy fallback for a provider that publishes no
    /// per-instance feedback (or no projection for that field).
    private func compositeDraftBoolean(provider: CjguiGeneratedUiBindingProvider, fieldId: String,
        instanceKey: String, feedback: ?CjguiGeneratedUiFormFeedback): Bool {
        if (let Some(value) <- feedback) {
            if (let Some(field) <- value.fieldFor(fieldId)) {
                return field.draftText == "true"
            }
        }
        return provider.draftBoolean(fieldId, instanceKey) ?? false
    }

    /// The text ONE projection element presents, resolved from the SAME frozen
    /// snapshot the instance's fields and actions are resolved from. Every source
    /// is an owner fact the owner itself publishes; the framework never invents
    /// wording. A legacy provider that publishes no per-instance feedback falls
    /// back to the very availability calls the field/action projection uses, so
    /// the text can never disagree with the control state beside it.
    private func compositeProjectionText(provider: CjguiGeneratedUiBindingProvider, source: String,
        fieldId: String, actionName: String, instanceKey: String,
        feedback: ?CjguiGeneratedUiFormFeedback): String {
        if (source == CJGUI_COMPOSITE_PROJECTION_FIELD_ERROR) {
            if (let Some(value) <- feedback) {
                if (let Some(field) <- value.fieldFor(fieldId)) {
                    return field.validationError
                }
            }
            return ""
        }
        if (source == CJGUI_COMPOSITE_PROJECTION_FIELD_REASON) {
            return fieldBlockedReasonFor(provider, fieldId, instanceKey: instanceKey, feedback: feedback)
        }
        if (source == CJGUI_COMPOSITE_PROJECTION_ACTION_REASON) {
            return actionBlockedReasonFor(provider, actionName, instanceKey: instanceKey, feedback: feedback)
        }
        if (source == CJGUI_COMPOSITE_PROJECTION_OWNER_STATUS) {
            if (let Some(value) <- feedback) {
                return value.snapshot.statusMessage
            }
            return ""
        }
        // Registration refuses an unknown source, so an accepted element can only
        // reach this branch through a stale/foreign binding: show nothing rather
        // than a guess.
        return ""
    }

    /// Framework-allocated node identity for one composite element. The formula
    /// matches the ordinary generated identity allocation, so a composite element
    /// can never collide with a window's own manual node ids.
    private func allocatedElementNodeId(instance: CjguiComposableUiComponentInstance, elementKey: String): Int64 {
        let registryNodeId = instance.nodeId(elementKey)
        if (registryNodeId > 0) {
            return 800000 + registryNodeId
        }
        return -1
    }

    /// Rebuilds one preserved element binding for a data refresh: every
    /// identity fact (key, node, generation, writer, accepted owner target)
    /// stays exactly as accepted, while the live projection of THIS instance's
    /// snapshot (draft, availability, blocked reason, action enabled) is read
    /// again. The accepted binding is never reused wholesale for a render that
    /// is only a value / error / availability update.
    private func reprojectCompositeElement(preserved: CjguiCompositeElementBinding,
        provider: CjguiGeneratedUiBindingProvider,
        feedback: ?CjguiGeneratedUiFormFeedback): CjguiCompositeElementBinding {
        if (preserved.role == CJGUI_COMPOSITE_ELEMENT_CONTAINER) {
            // A container carries no live values; its accepted identity is all
            // it has.
            return preserved
        }
        if (preserved.role == CJGUI_COMPOSITE_ELEMENT_PROJECTION) {
            // Owner text is a live projection of the SAME snapshot as the fields
            // and actions beside it: identity stays, the string is read again.
            return CjguiCompositeElementBinding(preserved.elementKey, preserved.role, preserved.nodeId,
                preserved.semanticId, preserved.label, instanceKey: preserved.instanceKey,
                instanceIncarnation: preserved.instanceIncarnation, fieldId: preserved.fieldId,
                actionName: preserved.actionName,
                ownerTargetResourceId: preserved.ownerTargetResourceId,
                instanceOwnerTargetResourceId: preserved.instanceOwnerTargetResourceId,
                projectionText: compositeProjectionText(provider, preserved.projectionSource,
                    preserved.fieldId, preserved.actionName, preserved.instanceKey, feedback),
                projectionSource: preserved.projectionSource)
        }
        if (preserved.role == CJGUI_COMPOSITE_ELEMENT_ACTION) {
            return CjguiCompositeElementBinding(preserved.elementKey, preserved.role, preserved.nodeId,
                preserved.semanticId, preserved.label, instanceKey: preserved.instanceKey,
                instanceIncarnation: preserved.instanceIncarnation, actionName: preserved.actionName,
                actionEnabled: actionEnabledFor(provider, preserved.actionName,
                    instanceKey: preserved.instanceKey, feedback: feedback),
                ownerTargetResourceId: preserved.ownerTargetResourceId,
                instanceOwnerTargetResourceId: preserved.instanceOwnerTargetResourceId,
                blockedReason: actionBlockedReasonFor(provider, preserved.actionName,
                    instanceKey: preserved.instanceKey, feedback: feedback))
        }
        if (preserved.editorKind == "BOOLEAN") {
            let liveSelect = provider.generatedSelectBinding(preserved.fieldId)
            let liveChoiceOptions = match (liveSelect) {
                case Some(binding) => binding.options()
                case None => ArrayList<CjguiSelectOption>()
            }
            return CjguiCompositeElementBinding(preserved.elementKey, preserved.role, preserved.nodeId,
                preserved.semanticId, preserved.label, instanceKey: preserved.instanceKey,
                instanceIncarnation: preserved.instanceIncarnation, fieldId: preserved.fieldId,
                argumentName: preserved.argumentName, writerOperation: preserved.writerOperation,
                ownerTargetResourceId: preserved.ownerTargetResourceId,
                instanceOwnerTargetResourceId: preserved.instanceOwnerTargetResourceId,
                bindingResourceId: preserved.bindingResourceId, editorKind: preserved.editorKind,
                presetValue: preserved.presetValue,
                // SAME resolution as the first build: the instance's frozen
                // snapshot when it projects the field, the legacy provider only
                // as the fallback. A data refresh must never mix one
                // generation's live value with the frozen availability/reason.
                draftBoolean: compositeDraftBoolean(provider, preserved.fieldId, preserved.instanceKey, feedback),
                ownerAvailable: fieldEnabledFor(provider, preserved.fieldId, preserved.ownerTargetResourceId,
                    instanceKey: preserved.instanceKey, feedback: feedback),
                blockedReason: fieldBlockedReasonFor(provider, preserved.fieldId,
                    instanceKey: preserved.instanceKey, feedback: feedback),
                selectBinding: liveSelect, choiceOptions: liveChoiceOptions)
        }
        let liveSelect = provider.generatedSelectBinding(preserved.fieldId)
        let liveChoiceOptions = match (liveSelect) {
            case Some(binding) => binding.options()
            case None => ArrayList<CjguiSelectOption>()
        }
        return CjguiCompositeElementBinding(preserved.elementKey, preserved.role, preserved.nodeId,
            preserved.semanticId, preserved.label, instanceKey: preserved.instanceKey,
            instanceIncarnation: preserved.instanceIncarnation, fieldId: preserved.fieldId,
            argumentName: preserved.argumentName, writerOperation: preserved.writerOperation,
            ownerTargetResourceId: preserved.ownerTargetResourceId,
            instanceOwnerTargetResourceId: preserved.instanceOwnerTargetResourceId,
            bindingResourceId: preserved.bindingResourceId, editorKind: preserved.editorKind,
            presetValue: preserved.presetValue,
            draftText: compositeDraftText(provider, preserved.fieldId, preserved.instanceKey, feedback),
            ownerAvailable: fieldEnabledFor(provider, preserved.fieldId, preserved.ownerTargetResourceId,
                instanceKey: preserved.instanceKey, feedback: feedback),
            blockedReason: fieldBlockedReasonFor(provider, preserved.fieldId,
                instanceKey: preserved.instanceKey, feedback: feedback),
            selectBinding: liveSelect, choiceOptions: liveChoiceOptions,
            runtimeTextNodeKind: preserved.runtimeTextNodeKind, fieldReadOnly: preserved.fieldReadOnly)
    }

    /// Resolves one composite element from the registered field/action
    /// definitions and the live provider. The factory never sees the catalog, so
    /// it cannot substitute a different owner or writer.
    private func resolveCompositeElement(element: CjguiCompositeElementSpec, instanceKey: String,
        instanceIncarnation: Int64, instanceOwnerTarget: Int64, nodeId: Int64,
        semanticId: String, provider: CjguiGeneratedUiBindingProvider,
        feedback: ?CjguiGeneratedUiFormFeedback, runtimePresentation: String): CjguiCompositeElementBinding {
        if (element.role == CJGUI_COMPOSITE_ELEMENT_CONTAINER) {
            return CjguiCompositeElementBinding(element.elementKey, element.role, nodeId, semanticId, element.label,
                instanceKey: instanceKey, instanceIncarnation: instanceIncarnation,
                instanceOwnerTargetResourceId: instanceOwnerTarget)
        }
        if (element.role == CJGUI_COMPOSITE_ELEMENT_PROJECTION) {
            // A projection carries the owner's OWN text for one declared fact and
            // nothing else: no writer, no target, no preset. Its identity is the
            // element's, so a value/error/lock update refreshes the same text node.
            return CjguiCompositeElementBinding(element.elementKey, element.role, nodeId, semanticId,
                element.label, instanceKey: instanceKey, instanceIncarnation: instanceIncarnation,
                fieldId: element.fieldId, actionName: element.actionName,
                instanceOwnerTargetResourceId: instanceOwnerTarget,
                projectionText: compositeProjectionText(provider, element.source, element.fieldId,
                    element.actionName, instanceKey, feedback),
                projectionSource: element.source)
        }
        if (element.role == CJGUI_COMPOSITE_ELEMENT_ACTION) {
            let label = if (element.label.size > 0) {
                element.label
            } else if (let Some(action) <- catalog.actionFor(element.actionName)) {
                action.label
            } else {
                element.actionName
            }
            return CjguiCompositeElementBinding(element.elementKey, element.role, nodeId, semanticId, label,
                instanceKey: instanceKey, instanceIncarnation: instanceIncarnation, actionName: element.actionName,
                actionEnabled: actionEnabledFor(provider, element.actionName, instanceKey: instanceKey,
                    feedback: feedback),
                ownerTargetResourceId: provider.actionOperationResourceId(element.actionName, instanceKey),
                instanceOwnerTargetResourceId: instanceOwnerTarget,
                blockedReason: actionBlockedReasonFor(provider, element.actionName, instanceKey: instanceKey,
                    feedback: feedback))
        }
        let field = match (catalog.fieldFor(element.fieldId)) {
            case Some(value) => value
            case None => CjguiGeneratedUiFieldSpec("", "", "", -1)
        }
        let resourceId = if (field.resourceId > 0) {
            field.resourceId
        } else {
            nodeId
        }
        // The instance key participates in owner resolution: two instances of
        // one kind can name the same field and still write different owners.
        let ownerTarget = provider.fieldOperationResourceId(element.fieldId, instanceKey)
        let label = if (element.label.size > 0) {
            element.label
        } else {
            field.label
        }
        // The option set is a FIELD fact, so every instance of the same field
        // reads the same current declaration; only the selected value and the
        // owner resolve per instance.
        let selectBinding = provider.generatedSelectBinding(element.fieldId)
        let choiceOptions = match (selectBinding) {
            case Some(binding) => binding.options()
            case None => ArrayList<CjguiSelectOption>()
        }
        if (field.editorKind == "BOOLEAN") {
            return CjguiCompositeElementBinding(element.elementKey, element.role, nodeId, semanticId, label,
                instanceKey: instanceKey, instanceIncarnation: instanceIncarnation, fieldId: element.fieldId,
                argumentName: element.argumentName,
                writerOperation: field.writeActionName, ownerTargetResourceId: ownerTarget,
                instanceOwnerTargetResourceId: instanceOwnerTarget,
                bindingResourceId: resourceId, editorKind: field.editorKind, presetValue: element.presetValue,
                draftBoolean: compositeDraftBoolean(provider, element.fieldId, instanceKey, feedback),
                ownerAvailable: fieldEnabledFor(provider, element.fieldId, ownerTarget, instanceKey: instanceKey,
                    feedback: feedback),
                blockedReason: fieldBlockedReasonFor(provider, element.fieldId, instanceKey: instanceKey,
                    feedback: feedback), selectBinding: selectBinding, choiceOptions: choiceOptions)
        }
        return CjguiCompositeElementBinding(element.elementKey, element.role, nodeId, semanticId, label,
            instanceKey: instanceKey, instanceIncarnation: instanceIncarnation, fieldId: element.fieldId,
            argumentName: element.argumentName,
            writerOperation: field.writeActionName, ownerTargetResourceId: ownerTarget,
            instanceOwnerTargetResourceId: instanceOwnerTarget,
            bindingResourceId: resourceId, editorKind: field.editorKind, presetValue: element.presetValue,
            draftText: compositeDraftText(provider, element.fieldId, instanceKey, feedback),
            ownerAvailable: fieldEnabledFor(provider, element.fieldId, ownerTarget, instanceKey: instanceKey,
                feedback: feedback),
            blockedReason: fieldBlockedReasonFor(provider, element.fieldId, instanceKey: instanceKey,
                feedback: feedback), selectBinding: selectBinding, choiceOptions: choiceOptions,
            runtimeTextNodeKind: if (field.editorKind == "TEXT" && element.role == CJGUI_COMPOSITE_ELEMENT_FIELD) {
                cjguiCompositionTextNodeKind(runtimePresentation)
            } else {
                -1
            }, fieldReadOnly: field.readOnly)
    }

    /// Renders one application composite. The framework allocates every
    /// element's identity, resolves its owner binding and validates the REAL
    /// subtree the factory returns against the declared budget before any
    /// identity table is published. A failure keeps the previously accepted
    /// scene and its routes.
    private func compositeFor(spec: CjguiGeneratedUiNodeSpec, provider: CjguiGeneratedUiBindingProvider,
        instance: CjguiComposableUiComponentInstance, intoAcceptedTable: Bool, feedback: ?CjguiGeneratedUiFormFeedback): CjguiComposableUiNode {
        if (let None <- catalog.compositeFor(spec.kind)) {
            noteRenderFailure("composite_not_registered", spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        if (let None <- catalog.compositeFactoryFor(spec.kind)) {
            noteRenderFailure("composite_factory_missing", spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        let composite = match (catalog.compositeFor(spec.kind)) {
            case Some(value) => value
            case None => CjguiCompositeComponentSpec("", ArrayList<CjguiGeneratedUiPropertySpec>(),
                ArrayList<CjguiCompositeElementSpec>())
        }
        let factory = match (catalog.compositeFactoryFor(spec.kind)) {
            case Some(value) => value
            case None => CjguiCompositeMissingFactory()
        }
        // In a compiled factory's expansion plan, presentation is a planning
        // placeholder. Only a runtime template declares the actual text kind.
        let declaresPresentation = (factory as CjguiRuntimeCompositionFactory).isSome()
        // A factory that keeps holder-scoped view state participates in THIS
        // holder's accept transaction. Registration is per holder and stable, so
        // a factory that is no longer declared still receives the commit that
        // retires its last mount.
        if (let Some(participant) <- (factory as CjguiGeneratedUiViewStateParticipant)) {
            viewStateParticipants.add(participant.viewStateParticipantIdentity(), participant)
        }
        let properties = HashMap<String, String>()
        for ((name, value) in spec.properties) {
            properties.add(name, value)
        }
        let bindings = ArrayList<CjguiCompositeElementBinding>()
        let allocated = HashSet<Int64>()
        // A runtime composition may expand nested definitions inline. Their
        // fields/actions bind through THIS instance, so the identity set is the
        // transitive union, not only the kind's own declarations.
        let effectiveElements = cjguiEffectiveCompositeElements(catalog, spec.kind)
        let resolvedOwner = compositeOwnerTargetFor(effectiveElements, spec.key, provider)
        // The expansion plan runs BEFORE any presentation identity is allocated:
        // repeated references and multiple instances are all charged, and a
        // wide legal fan-out is refused while the accepted scene stays intact.
        // The post-expansion audit remains the consistency check on the REAL
        // built subtree.
        let expansionPlan = cjguiCompositionExpansionPlan(catalog, spec.kind,
            composite.expandedNodeLimit, composite.expandedDepthLimit)
        if (!expansionPlan.issue.isEmpty()) {
            noteRenderFailure(expansionPlan.issue, spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        // Reuse an accepted binding for ordinary reprojection. A new owner can
        // be prepared only by a window refresh with no declaration candidate;
        // immediate builds and candidate fallback still use the accepted route.
        var preserved: ?HashMap<Int64, CjguiCompositeElementBinding> = if (intoAcceptedTable) {
            preservedAcceptedCompositeElements
        } else {
            None
        }
        var preservedSource: ?CjguiCompositeElementBinding = None
        if (let Some(table) <- preserved) {
            for ((_, binding) in table) {
                if (binding.instanceKey == spec.key) {
                    preservedSource = Some(binding)
                    break
                }
            }
        }
        if (let Some(source) <- preservedSource) {
            if (candidateRefreshOpen && candidateRefreshToken == 0 && candidate.isNone() &&
                resolvedOwner >= 0 && resolvedOwner != source.instanceOwnerTargetResourceId) {
                // Re-resolve the entire instance, including its actions, and
                // give this owner its own generation in the pending scene.
                preserved = None
                preservedSource = None
                acceptedRebindRequired = true
            }
        }
        var instanceOwnerTarget = resolvedOwner
        var instanceIncarnation = 0
        var instanceFeedback: ?CjguiGeneratedUiFormFeedback = None
        if (let Some(source) <- preservedSource) {
            instanceOwnerTarget = source.instanceOwnerTargetResourceId
            instanceIncarnation = source.instanceIncarnation
            // Feedback belongs to an owner: show the live snapshot only while
            // the provider still resolves this instance to the accepted owner.
            // Otherwise the facts are unknown, never another object's.
            if (resolvedOwner == instanceOwnerTarget) {
                instanceFeedback = provider.formFeedback(spec.key)
            }
        } else {
            instanceIncarnation = compositeIncarnationForInstance(spec.key, instanceOwnerTarget,
                intoAcceptedTable)
            // ONE snapshot per instance: drafts, availability, blocking reasons
            // and the context handed to the factory all read this same
            // projection, so a card never shows one object's draft beside
            // another's error.
            instanceFeedback = provider.formFeedback(spec.key)
        }
        let scopedElements = HashMap<String, CjguiCompositeElementBinding>()
        let occurrences = expansionPlan.occurrences
        var occurrenceIndex = 0
        while (occurrenceIndex < occurrences.size) {
            let occurrence = occurrences[occurrenceIndex]
            let element = occurrence.element
            let slot = occurrence.slotKey()
            let elementNodeId = allocatedElementNodeId(instance, slot)
            if (elementNodeId <= 0) {
                noteRenderFailure("composite_element_identity_missing", spec.key)
                return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
            }
            allocated.add(elementNodeId)
            var preservedBinding: ?CjguiCompositeElementBinding = None
            if (let Some(table) <- preserved) {
                if (let Some(value) <- table.get(elementNodeId)) {
                    if (value.instanceKey == spec.key && value.elementKey == element.elementKey) {
                        preservedBinding = Some(value)
                    }
                }
            }
            let binding: CjguiCompositeElementBinding = if (let Some(value) <- preservedBinding) {
                // Identity stays accepted; the live projection is refreshed only
                // while the provider still resolves this instance to the same
                // accepted owner. A mapping that moved ahead of the accepted
                // scene keeps the frozen facts instead of borrowing another
                // object's values.
                if (resolvedOwner == instanceOwnerTarget) {
                    reprojectCompositeElement(value, provider, instanceFeedback)
                } else {
                    value
                }
            } else {
                resolveCompositeElement(element, spec.key, instanceIncarnation, instanceOwnerTarget,
                    elementNodeId, instance.semanticId(slot), provider, instanceFeedback,
                    if (declaresPresentation) { occurrence.presentation } else { "" })
            }
            bindings.add(binding)
            let _ = scopedElements.add(slot, binding)
            occurrenceIndex += 1
        }
        // Radio/segmented presentations allocate their label and one dynamic
        // row per option inside the factory. Charge those against the SAME
        // pre-expansion limits before the factory runs.
        var dynamicNodes: Int64 = 0
        var dynamicBytes: Int64 = 0
        occurrenceIndex = 0
        while (occurrenceIndex < occurrences.size) {
            let presentation = occurrences[occurrenceIndex].presentation
            if (presentation == CJGUI_COMPOSITION_PRESENTATION_RADIO ||
                presentation == CJGUI_COMPOSITION_PRESENTATION_SEGMENTED) {
                let options = bindings[occurrenceIndex].choiceOptions
                dynamicNodes += 2 + Int64(options.size)
                for (option in options) { dynamicBytes += Int64(option.label.size) }
            }
            occurrenceIndex += 1
        }
        if (expansionPlan.nodes + dynamicNodes > composite.expandedNodeLimit) {
            noteRenderFailure("composite_expansion_node_limit", spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        if (expansionPlan.nodes + dynamicNodes > catalog.maxNodes) {
            noteRenderFailure("composite_expansion_catalog_limit", spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        if (expansionPlan.bytes + dynamicBytes > CJGUI_COMPOSITION_EXPANSION_MAX_BYTES) {
            noteRenderFailure("composite_expansion_byte_limit", spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        let children = ArrayList<CjguiComposableUiNode>()
        for (child in spec.children) {
            children.add(nodeFor(child, provider, intoAcceptedTable, feedback))
        }
        if (!renderFailureReason.isEmpty()) {
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        // The SAME resolved-style mapping the built-in nodes use, so an
        // application composite consumes the declared style properties through
        // the one shared conversion instead of re-parsing them.
        let context = CjguiCompositeBuildContext(spec.key, properties, bindings, children: children,
            resolvedStyle: styleFromDeclaredProperties(properties, false, intoAcceptedTable),
            resolvedInteraction: interactionStyleFor(spec, intoAcceptedTable),
            ownerFeedback: instanceFeedback, namedStyles: catalog.namedStyles(),
            scopedElements: scopedElements,
            identityAllocator: CjguiGeneratedCompositeAllocator(instance, allocated),
            holderScope: Some(rootScope),
            instanceIncarnation: instanceIncarnation,
            acceptedBuild: intoAcceptedTable,
            acceptedSceneKeys: if (intoAcceptedTable) {
                acceptedSceneInstanceKeys
            } else {
                None
            },
            holderIdentity: holderIdentityValue,
            viewStateTransaction: if (intoAcceptedTable) {
                acceptedRenderViewHolderTransaction
            } else {
                candidateViewHolderTransaction
            })
        let built = factory.buildComposite(context)
        let audit = CjguiCompositeExpansionAudit()
        // Caller-provided children carry identities another instance allocated:
        // they are legitimate here, but they are still counted against the budget
        // and must really appear in the returned subtree.
        for (child in children) {
            audit.placedChildren.add(child.nodeId)
        }
        auditExpanded(built, 1, composite, allocated, audit)
        if (audit.issue.isEmpty()) {
            for (allocatedId in allocated) {
                if (!audit.seen.contains(allocatedId)) {
                    // A projection is OPTIONAL presentation of an owner fact: the
                    // fact itself is already part of the accepted binding, and a
                    // factory may have shown it elsewhere or have nothing to show.
                    // Every other element must be mounted - a dropped editor or
                    // action would silently remove the control the declaration
                    // promises.
                    if (compositeElementIsProjection(bindings, allocatedId)) {
                        continue
                    }
                    audit.issue = "composite_element_missing"
                    break
                }
            }
        }
        if (audit.issue.isEmpty()) {
            for (child in children) {
                if (!audit.seen.contains(child.nodeId)) {
                    audit.issue = "composite_children_missing"
                    break
                }
            }
        }
        if (audit.issue.isEmpty()) {
            audit.issue = auditElementBindings(bindings, audit)
        }
        if (!audit.issue.isEmpty()) {
            noteRenderFailure(audit.issue, spec.key)
            return cjguiComposableText(-1, "generated-rejected", "", CjguiComposableUiStyle())
        }
        lastExpandedNodeCount = audit.count
        lastExpandedDepth = audit.maxDepth
        // Only a validated expansion publishes identities and bindings.
        for (binding in bindings) {
            if (intoAcceptedTable) {
                nodeIdToKey.add(binding.nodeId, spec.key)
                acceptedCompositeElements.add(binding.nodeId, binding)
            } else {
                candidateNodeIdToKey.add(binding.nodeId, spec.key)
                candidateCompositeElements.add(binding.nodeId, binding)
            }
        }
        return built
    }

    /// Audits the REAL expanded subtree: node count against the declared limit
    /// and the catalog bound, depth against the declared limit, and every node
    /// identity must be one the framework allocated for this instance exactly
    /// once. A custom declaration therefore cannot expand past capacity, invent
    /// an id, drop a declared element or reuse an identity.
    private func auditExpanded(node: CjguiComposableUiNode, depth: Int64, composite: CjguiCompositeComponentSpec,
        allocated: HashSet<Int64>, audit: CjguiCompositeExpansionAudit): Unit {
        if (!audit.issue.isEmpty()) {
            return
        }
        audit.count += 1
        if (audit.count > composite.expandedNodeLimit) {
            audit.issue = "composite_expansion_node_limit"
            return
        }
        if (audit.count > catalog.maxNodes) {
            audit.issue = "composite_expansion_catalog_limit"
            return
        }
        if (depth > composite.expandedDepthLimit) {
            audit.issue = "composite_expansion_depth_limit"
            return
        }
        if (depth > audit.maxDepth) {
            audit.maxDepth = depth
        }
        if (node.nodeId <= 0) {
            audit.issue = "composite_unidentified_node"
            return
        }
        let isPlacedChild = audit.placedChildren.contains(node.nodeId)
        if (!isPlacedChild && !allocated.contains(node.nodeId)) {
            audit.issue = "composite_foreign_node_id"
            return
        }
        if (audit.seen.contains(node.nodeId)) {
            // A caller-provided child can appear only once too: duplicating it
            // would mount the same identity twice.
            audit.issue = "composite_duplicate_node_id"
            return
        }
        audit.seen.add(node.nodeId)
        audit.nodesById.add(node.nodeId, node)
        for (child in node.children()) {
            auditExpanded(child, depth + 1, composite, allocated, audit)
        }
    }

    /// Whether the element bound to this node id is a read-only owner-text
    /// projection. Only such an element may be absent from the built subtree: the
    /// alternative would reserve a blank line for every error that is not present
    /// (or repeat a reason the factory already showed). A MOUNTED projection is
    /// still checked against the owner's exact text.
    private func compositeElementIsProjection(bindings: ArrayList<CjguiCompositeElementBinding>,
        nodeId: Int64): Bool {
        for (binding in bindings) {
            if (binding.nodeId == nodeId) {
                return binding.role == CJGUI_COMPOSITE_ELEMENT_PROJECTION
            }
        }
        return false
    }

    /// Checks that every framework-allocated element node really carries the
    /// binding the framework resolved for that element: a factory may not mount
    /// an element with another field, writer, owner target or action. The
    /// expansion audit alone (identity/count/depth) could not prove this.
    private func auditElementBindings(bindings: ArrayList<CjguiCompositeElementBinding>,
        audit: CjguiCompositeExpansionAudit): String {
        for (binding in bindings) {
            let node = match (audit.nodesById.get(binding.nodeId)) {
                case Some(value) => value
                case None =>
                    // Same rule as the expansion check: a read-only projection is
                    // optional, every other element must be mounted.
                    if (binding.role == CJGUI_COMPOSITE_ELEMENT_PROJECTION) {
                        continue
                    }
                    return "composite_element_missing"
            }
            if (binding.role == CJGUI_COMPOSITE_ELEMENT_FIELD) {
                // A field element must really carry the resolved field binding,
                // including the editor's own binding resource: comparing only the
                // id/writer/target would accept a control bound to another
                // resource and then route the owner write from the declaration.
                if (node.fieldId != binding.fieldId || node.operationActionName != binding.writerOperation ||
                    node.operationResourceId != binding.ownerTargetResourceId || node.resourceId != binding
                    .bindingResourceId) {
                    return "composite_element_binding_mismatch"
                }
                // The owner's CURRENT answer is a FACT the factory may not paint
                // over: an EDITABLE control the owner has blocked would promise a
                // write the owner will refuse (the exact state a human cannot tell
                // apart from a working field). A read-only copy of the value is not
                // "editable" and keeps whatever enabled state its maker chose.
                if (CjguiCompositeElementIsEditableFieldControl(node.nodeKind) &&
                    !binding.ownerAvailable && node.isEnabled) {
                    return "composite_element_availability_mismatch"
                }
            } else if (binding.role == CJGUI_COMPOSITE_ELEMENT_PROJECTION) {
                // The text is the OWNER's, so the mounted node must be the
                // framework's read-only text carrying exactly the resolved string.
                // A factory may place and paint the projection, never re-word it.
                if (node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || node.value != binding.projectionText) {
                    return "composite_element_projection_mismatch"
                }
            } else if (binding.role == CJGUI_COMPOSITE_ELEMENT_PRESET) {
                // A preset is a BUTTON: the adapter resolves its press from the
                // element's declared role and constant, so its node carries no
                // field binding. It must still carry the RESOLVED owner writer and
                // target (plus its own binding resource), otherwise a same-key
                // rebind to another target would be indistinguishable from the old
                // object and a late press would write the new owner.
                if (node.nodeKind != CJGUI_COMPOSABLE_UI_BUTTON || node.resourceId != binding.bindingResourceId ||
                    node.operationActionName != binding.writerOperation || node.operationResourceId != binding
                    .ownerTargetResourceId) {
                    return "composite_element_binding_mismatch"
                }
            } else if (binding.role == CJGUI_COMPOSITE_ELEMENT_ACTION) {
                // The action is dispatched by the adapter from the DECLARED
                // element, so the real control must be the framework's generic
                // action button in the declared enabled state. A raw
                // business-action token or a different enabled state would mean
                // the control the user sees disagrees with the declaration.
                // A resolved instance target must also be carried by the control.
                if (node.nodeKind != CJGUI_COMPOSABLE_UI_BUTTON || node.actionName != "GENERATED_ACTION" ||
                    node.isEnabled != binding.actionEnabled ||
                    (binding.ownerTargetResourceId >= 0 &&
                        node.operationResourceId != binding.ownerTargetResourceId)) {
                    return "composite_element_binding_mismatch"
                }
            }
        }
        return ""
    }

    /// Layout properties a registered presentation declares are applied here.
    /// Only a CONTAINER presentation consumes gap/padding; a leaf presentation
    /// (label/action/field editor) gets an empty style, exactly like the
    /// handwritten builder that authors the same leaf. Applying a default gap to
    /// a leaf merely because the kind was generated made two authors of the same
    /// panel observably different.
    /// The definition a `style` reference resolves to for this build. A
    /// still-registered name is authoritative and is recorded as the latest
    /// resolution, so a legal update reaches the next successful refresh. A
    /// name that no longer resolves keeps its last committed definition for an
    /// ACCEPTED build (the instance stays as it was accepted), while a candidate
    /// gets nothing: validation refuses the candidate with
    /// `style_reference_not_registered` instead of rendering a silent default.
    private func namedStyleDefinition(reference: String, intoAcceptedTable: Bool): ?CjguiComposableUiNamedStyle {
        if (reference.size == 0) {
            return None
        }
        return match (catalog.namedStyles().forName(reference)) {
            case Some(style) =>
                // STAGED, not committed: this build may still be rejected at
                // layout/prepare/commit, and an accepted interface must keep the
                // resolution its own scene was accepted with.
                stagedNamedStyles.add(reference, style)
                Some(style)
            case None =>
                if (intoAcceptedTable) {
                    // The name is gone: the ACCEPTED interface keeps the value it
                    // was accepted with, never framework defaults.
                    resolvedNamedStyles.get(reference)
                } else {
                    None
                }
        }
    }

    /// The viewport of one stable generated scroll instance. The initial
    /// offset seeds newly created state.
    public func scrollViewportForInstance(key: String, initialOffset: Int64): CjguiComposableUiScrollViewport {
        return instanceViews.scrollViewportForInstance(key, initialOffset)
    }

    /// Declared bounds seed new instances and update existing constraints;
    /// the human's live size is retained and clamped by the next layout solve.
    public func splitStateForInstance(key: String, declaredFirstSize: Int64, firstMinimum!: ?Int64 = None,
        secondMinimum!: ?Int64 = None): CjguiComposableUiSplitState {
        return instanceViews.splitStateForInstance(key, declaredFirstSize, firstMinimum: firstMinimum,
            secondMinimum: secondMinimum, buildingAccepted: buildIntoAcceptedTable)
    }

    /// A new tab instance starts on its declared page.
    public func tabsStateForInstance(key: String, declaredPage: String): CjguiComposableUiTabsState {
        return instanceViews.tabsStateForInstance(key, declaredPage)
    }

    public func splitSizeForInstance(key: String, declaredFirstSize: Int64): Int64 {
        return instanceViews.splitSizeForInstance(key, declaredFirstSize)
    }

    public func updateSplitSizeForInstance(key: String, firstSize: Int64): Unit {
        instanceViews.updateSplitSizeForInstance(key, firstSize)
    }

    public func retainSplitSizesFor(keys: ArrayList<String>): Unit {
        instanceViews.retainSplitSizesFor(keys)
    }

    public func retainInstanceViewStatesFor(keys: ArrayList<String>): Unit {
        instanceViews.retainInstanceViewStatesFor(keys)
    }

    /// How many published image identities this holder still holds, observed
    /// through the shared catalog. Observation only: no raster path or native
    /// handle is exposed.
    public func liveImageIdentityHoldCount(): Int64 {
        return catalog.liveImageIdentityHoldCount()
    }

    /// Releases every identity this holder still owns (the accepted scene's and,
    /// if an attempt was in flight, the pending candidate's). Called exactly once
    /// from the window's dispose path, so a shared catalog does not keep another
    /// window's references alive; calling it again is a no-op.
    public func releaseAcceptedImageIdentities(): Unit {
        releaseCandidateImageHolds()
        releaseAcceptedImageHolds()
        acceptedImageBindings = HashMap<String, CjguiGeneratedUiImageResourceSpec>()
        acceptedFontBindings = HashMap<String, CjguiFontResourceReference>()
    }

    /// Releases the holds the ACCEPTED set owns. Used by the commit transfer and
    /// by dispose.
    private func releaseAcceptedImageHolds(): Unit {
        for ((_, spec) in acceptedImageBindings) {
            catalog.releaseImageIdentity(spec.key, spec.version)
        }
    }

    /// Releases ONLY the pending candidate's holds. The accepted set is never
    /// touched here, so a rejected or superseded attempt cannot drop a reference
    /// the accepted interface still needs.
    private func releaseCandidateImageHolds(): Unit {
        for ((_, spec) in candidateImageBindings) {
            catalog.releaseImageIdentity(spec.key, spec.version)
        }
        candidateImageBindings = HashMap<String, CjguiGeneratedUiImageResourceSpec>()
        candidateFontBindings = HashMap<String, CjguiFontResourceReference>()
    }

    /// Opens the style staging area for the refresh about to be built.
    public func beginStyleRefresh(): Unit {
        stagedNamedStyles = HashMap<String, CjguiComposableUiNamedStyle>()
    }

    /// Promotes the resolutions of an ACCEPTED scene and drops every record no
    /// longer referenced by the accepted structure, so the retained set is
    /// bounded by what is really in use.
    public func commitStyleRefresh(): Unit {
        let staged = stagedNamedStyles
        stagedNamedStyles = HashMap<String, CjguiComposableUiNamedStyle>()
        let referenced = match (accepted) {
            case Some(structure) => referencedStyleNames(structure)
            case None => ArrayList<String>()
        }
        let kept = HashMap<String, CjguiComposableUiNamedStyle>()
        for (name in referenced) {
            if (let Some(style) <- staged.get(name)) {
                kept.add(name, style)
            } else if (let Some(style) <- resolvedNamedStyles.get(name)) {
                kept.add(name, style)
            }
        }
        resolvedNamedStyles = kept
    }

    /// Discards the resolutions of a rejected build; the committed map is
    /// untouched.
    public func rollbackStyleRefresh(): Unit {
        stagedNamedStyles = HashMap<String, CjguiComposableUiNamedStyle>()
    }

    private func referencedStyleNames(spec: CjguiGeneratedUiNodeSpec): ArrayList<String> {
        let names = ArrayList<String>()
        collectReferencedStyleNames(spec, names)
        return names
    }

    private func collectReferencedStyleNames(spec: CjguiGeneratedUiNodeSpec, names: ArrayList<String>): Unit {
        // `style` covers the node itself; `titleStyle` covers a tabs container's
        // title row. Both are named-style references with the same lifetime, so
        // both keep their definition while the structure references them.
        for (propertyName in ["style", "titleStyle"]) {
            let reference = spec.property(propertyName)
            if (reference.size > 0) {
                var known = false
                for (existing in names) {
                    if (existing == reference) {
                        known = true
                        break
                    }
                }
                if (!known) {
                    names.add(reference)
                }
            }
        }
        for (child in spec.children) {
            collectReferencedStyleNames(child, names)
        }
    }

    /// The named base style of one node, or None when no `style` reference is
    /// declared or the reference no longer resolves (validation refuses the
    /// latter before a candidate is received).
    private func namedBaseStyle(properties: HashMap<String, String>, intoAcceptedTable: Bool): ?CjguiComposableUiStyle {
        return match (namedStyleDefinition(propertyOf(properties, "style"), intoAcceptedTable)) {
            case Some(style) => Some(style.base)
            case None => None
        }
    }

    /// The interaction paint of one node's named style (empty when none). A named
    /// style is the ONLY way a generated node gets interaction paint, so an
    /// external author cannot invent a second state machine.
    private func interactionStyleFor(spec: CjguiGeneratedUiNodeSpec, intoAcceptedTable: Bool): CjguiComposableUiInteractionStyle {
        return match (namedStyleDefinition(spec.property("style"), intoAcceptedTable)) {
            case Some(style) => style.interaction
            case None => CjguiComposableUiInteractionStyle()
        }
    }

    private func declaredColor(properties: HashMap<String, String>, name: String, fallback: CjguiComposableUiColor): CjguiComposableUiColor {
        let declared = propertyOf(properties, name)
        if (declared.size == 0) {
            return fallback
        }
        return match (cjguiComposableUiParseColorToken(declared)) {
            case Some(color) => color
            case None => fallback
        }
    }

    /// Resolves the declared outer shadow with the shared three-way contract:
    ///  - an ABSENT property INHERITS the base (a node's unrelated declaration
    ///    must not erase a named style's effect);
    ///  - an explicit `none` or the empty string CLEARS it (returns None);
    ///  - a legal token REPLACES it.
    /// Malformed text is refused as a whole candidate by the validator before
    /// this mapping runs; should one reach here defensively, the base is kept.
    private func declaredShadowOf(properties: HashMap<String, String>, fallback: ?CjguiComposableUiShadowStyle): ?CjguiComposableUiShadowStyle {
        if (let None <- properties.get("shadow")) {
            return fallback
        }
        let declared = propertyOf(properties, "shadow")
        if (cjguiComposableUiEffectTokenIsNone(declared)) {
            return None
        }
        return match (cjguiComposableUiParseShadowToken(declared)) {
            case Some(value) => Some(value)
            case None => fallback
        }
    }

    /// Same three-way contract as `declaredShadowOf` for the linear gradient.
    private func declaredGradientOf(properties: HashMap<String, String>, fallback: ?CjguiComposableUiLinearGradient): ?CjguiComposableUiLinearGradient {
        if (let None <- properties.get("gradient")) {
            return fallback
        }
        let declared = propertyOf(properties, "gradient")
        if (cjguiComposableUiEffectTokenIsNone(declared)) {
            return None
        }
        return match (cjguiComposableUiParseGradientToken(declared)) {
            case Some(value) => Some(value)
            case None => fallback
        }
    }

    /// Same three-way contract as the existing encoded style effects. Absence
    /// inherits a named base group; empty/none clears it; a valid token replaces.
    private func declaredEffectGroupOf(properties: HashMap<String, String>, fallback: ?CjguiComposableUiEffectGroup): ?CjguiComposableUiEffectGroup {
        if (let None <- properties.get("effectGroup")) {
            return fallback
        }
        let declared = propertyOf(properties, "effectGroup")
        if (cjguiComposableUiEffectTokenIsNone(declared)) {
            return None
        }
        return cjguiComposableUiParseEffectGroupToken(declared)
    }

    /// Resolution order: framework default -> named base style -> the node's own
    /// explicit properties -> (later, at paint time) the interaction-state
    /// overrides. Only a DECLARED property overrides the named base, so a
    /// reference does not reset values the author did not mention.
    private func resolvedFontReference(key: String, version: Int64, intoAcceptedTable: Bool): ?CjguiFontResourceReference {
        let identity = "${key}:${version}"
        let bindings = if (intoAcceptedTable) { acceptedFontBindings } else { candidateFontBindings }
        if (let Some(frozen) <- bindings.get(identity)) { return Some(frozen) }
        if (let Some(reference) <- catalog.fontResourceFor(key, version)) {
            bindings[identity] = reference
            return Some(reference)
        }
        return None
    }
    private func resolvedFontFamily(properties: HashMap<String, String>, fallback: String,
        intoAcceptedTable: Bool): String {
        let key = propertyOf(properties, "fontResource")
        let version = Int64.tryParse(propertyOf(properties, "fontVersion")) ?? 0
        if (key.isEmpty() || version < 1) { return fallback }
        return if (let Some(reference) <- resolvedFontReference(key, version, intoAcceptedTable)) {
            reference.fontFamily
        } else { fallback }
    }

    private func styleFromDeclaredProperties(properties: HashMap<String, String>, container: Bool,
        intoAcceptedTable: Bool, interactive!: Bool = false): CjguiComposableUiStyle {
        let named = namedBaseStyle(properties, intoAcceptedTable)
        let base = match (named) {
            case Some(value) => value
            case None => CjguiComposableUiStyle()
        }
        var gap: Int64 = match (named) {
            case Some(value) => value.gap
            case None =>
                if (container) {
                    4
                } else {
                    0
                }
        }
        if (let Some(value) <- parseGeneratedInteger(propertyOf(properties, "gap"))) {
            gap = value
        }
        var padding: Int64 = base.padding
        if (let Some(value) <- parseGeneratedInteger(propertyOf(properties, "padding"))) {
            padding = value
        }
        let fixedWidth = declaredStyleValue(properties, "fixedWidth", base.fixedWidth)
        let fixedHeight = declaredStyleValue(properties, "fixedHeight", base.fixedHeight)
        let minWidth = declaredStyleValue(properties, "minWidth", base.minWidth)
        let maxWidth = declaredStyleValue(properties, "maxWidth", base.maxWidth)
        let minHeight = declaredStyleValue(properties, "minHeight", base.minHeight)
        let maxHeight = declaredStyleValue(properties, "maxHeight", base.maxHeight)
        let growX = declaredStyleValue(properties, "growX", base.growX)
        let growY = declaredStyleValue(properties, "growY", base.growY)
        let fontSize = Float64(declaredStyleValue(properties, "fontSize", Int64(base.fontSize)))
        let fontWeight = declaredStyleValue(properties, "fontWeight", base.fontWeight)
        let borderWidth = declaredStyleValue(properties, "borderWidth", base.borderWidth)
        let alignX = declaredAlignmentOf(properties, "alignX", base.alignX)
        let alignY = declaredAlignmentOf(properties, "alignY", base.alignY)
        let translateX = if (let Some(token) <- properties.get("translateX")) {
            if (token.size == 0) {
                0.0
            } else {
                match (cjguiComposableUiParseTranslationScalar(token)) {
                    case Some(value) => value
                    case None => base.translateX
                }
            }
        } else {
            base.translateX
        }
        let translateY = if (let Some(token) <- properties.get("translateY")) {
            if (token.size == 0) {
                0.0
            } else {
                match (cjguiComposableUiParseTranslationScalar(token)) {
                    case Some(value) => value
                    case None => base.translateY
                }
            }
        } else {
            base.translateY
        }
        // The rebuilt style carries the base's named effect rejection through, so
        // a definition the shared contract already refused can never be laundered
        // into a clean `None` by the ordinary property-resolution rebuild. The
        // window refuses such a candidate before the accepted scene, exactly like
        // a handwritten illegal effect.
        return CjguiComposableUiStyle(background: declaredColor(properties, "background", base.background),
            border: declaredColor(properties, "border", base.border),
            textColor: declaredColor(properties, "textColor", base.textColor), padding: padding, gap: gap,
            fixedWidth: fixedWidth, fixedHeight: fixedHeight, growX: growX, growY: growY, borderWidth: borderWidth,
            fontSize: fontSize, fontWeight: fontWeight, fontFamily: resolvedFontFamily(properties, base.fontFamily, intoAcceptedTable),
            letterSpacing: if (let Some(token) <- properties.get("letterSpacing")) {
                cjguiComposableUiParseTypographyScalar(token, false) ?? base.letterSpacing
            } else { base.letterSpacing },
            lineHeight: if (let Some(token) <- properties.get("lineHeight")) {
                cjguiComposableUiParseTypographyScalar(token, true) ?? base.lineHeight
            } else { base.lineHeight },
            textMaxLines: declaredStyleValue(properties, "textMaxLines", base.textMaxLines),
            textOverflow: if (propertyOf(properties, "textOverflow").size > 0) {
                propertyOf(properties, "textOverflow")
            } else {
                base.textOverflow
            }, minWidth: minWidth, maxWidth: maxWidth, minHeight: minHeight, maxHeight: maxHeight, alignX: alignX,
            alignY: alignY, contentAlignX: base.contentAlignX, contentAlignY: base.contentAlignY,
            cornerRadius: base.cornerRadius, cornerRadii: base.cornerRadii, offsetX: base.offsetX, offsetY: base.offsetY,
            translateX: translateX, translateY: translateY, wheelScrollable: base.wheelScrollable,
            scrollContentAlignY: base.scrollContentAlignY, pointerInteractive: interactive || base.pointerInteractive,
            clipsContent: base.clipsContent, shadow: declaredShadowOf(properties, base.shadow),
            gradient: declaredGradientOf(properties, base.gradient),
            effectGroup: declaredEffectGroupOf(properties, base.effectGroup), effectRejection: base.effectRejection,
            zIndex: base.zIndex, rotateDegrees: base.rotateDegrees, iconTint: base.iconTint)
    }

    private func propertyOf(properties: HashMap<String, String>, name: String): String {
        if (let Some(value) <- properties.get(name)) {
            return value
        }
        return ""
    }

    private func declaredStyleValue(properties: HashMap<String, String>, name: String, fallback: Int64): Int64 {
        let parsed = parseGeneratedInteger(propertyOf(properties, name))
        return match (parsed) {
            case Some(value) => value
            case None => fallback
        }
    }

    private func declaredAlignmentOf(properties: HashMap<String, String>, name: String, fallback: Int64): Int64 {
        let declared = propertyOf(properties, name)
        if (declared == "start") {
            return CJGUI_COMPOSABLE_UI_ALIGN_START
        }
        if (declared == "center") {
            return CJGUI_COMPOSABLE_UI_ALIGN_CENTER
        }
        if (declared == "end") {
            return CJGUI_COMPOSABLE_UI_ALIGN_END
        }
        if (declared == "stretch") {
            return CJGUI_COMPOSABLE_UI_ALIGN_STRETCH
        }
        return fallback
    }

    private func styleFor(spec: CjguiGeneratedUiNodeSpec, intoAcceptedTable: Bool): CjguiComposableUiStyle {
        let declared = match (catalog.componentFor(spec.kind)) {
            case Some(value) => value
            case None => CjguiGeneratedUiComponentSpec("", ArrayList<CjguiGeneratedUiPropertySpec>(), false)
        }
        let presentation = declared.presentation
        if (presentation == CJGUI_GENERATED_PRESENTATION_COMPOSITE) {
            // A composite's own factory owns its internal layout; the framework
            // only passes the declared properties through the shared context.
            return CjguiComposableUiStyle()
        }
        let isContainer = presentation == CJGUI_GENERATED_PRESENTATION_VERTICAL || presentation ==
            CJGUI_GENERATED_PRESENTATION_HORIZONTAL || presentation == CJGUI_GENERATED_PRESENTATION_STACK ||
            presentation == CJGUI_GENERATED_PRESENTATION_WRAP || presentation ==
            CJGUI_GENERATED_PRESENTATION_ASPECT_RATIO
        // The scroll container and the generated split consume the shared leaf
        // style vocabulary exactly like a label (`consumesStyleProperty` accepts
        // it for them), so their RESOLUTION must not silently drop it: a declared
        // `fixedHeight`, growth, alignment, font or paint has to reach the node
        // the framework really builds.
        if (presentation == CJGUI_GENERATED_PRESENTATION_SCROLL || presentation == CJGUI_GENERATED_PRESENTATION_SPLIT) {
            return styleFromDeclaredProperties(spec.properties, isContainer, intoAcceptedTable)
        }
        if (!isContainer && presentation != CJGUI_GENERATED_PRESENTATION_LABEL && presentation !=
            CJGUI_GENERATED_PRESENTATION_ACTION && presentation != CJGUI_GENERATED_PRESENTATION_IMAGE && presentation !=
            "FIELD_TEXT" && presentation != "FIELD_INTEGER" && presentation != "FIELD_BOOLEAN" &&
            presentation != "FIELD_SLIDER" && presentation != "FIELD_SELECT" &&
            presentation != "FIELD_RADIO_GROUP" && presentation != "FIELD_SEGMENTED") {
            return CjguiComposableUiStyle()
        }
        // Generated buttons and editors are real pointer targets. Their kind is
        // not one of the input kinds that pointer capture admits implicitly, so
        // the style must opt in exactly like a handwritten interactive node;
        // otherwise every generated press is rejected before the controller sees
        // it even though the same scene renders and the binding is live.
        let interactive = presentation == CJGUI_GENERATED_PRESENTATION_ACTION || presentation == "FIELD_TEXT" ||
            presentation == "FIELD_INTEGER" || presentation == "FIELD_BOOLEAN" || presentation == "FIELD_SLIDER" ||
            presentation == "FIELD_SELECT" || presentation == "FIELD_RADIO_GROUP" ||
            presentation == "FIELD_SEGMENTED"
        return styleFromDeclaredProperties(spec.properties, isContainer, intoAcceptedTable, interactive: interactive)
    }

    /// The accepted spec for a stable key, or None when that key is not part
    /// of the currently accepted structure. Event routing uses this to verify
    /// kind/field/binding before touching the business owner.
    public func acceptedNodeForKey(key: String): ?CjguiGeneratedUiNodeSpec {
        if (let Some(structure) <- accepted) {
            return findNode(structure, key)
        }
        return None
    }

    private func findNode(spec: CjguiGeneratedUiNodeSpec, key: String): ?CjguiGeneratedUiNodeSpec {
        if (spec.key == key) {
            return Some(spec)
        }
        for (child in spec.children) {
            if (let Some(found) <- findNode(child, key)) {
                return Some(found)
            }
        }
        return None
    }

    /// Resolves the accepted action for a generated node key (used by the
    /// consumer's event routing so a stale key never maps to another action).
    public func actionNameForKey(key: String): String {
        if (let Some(structure) <- accepted) {
            return actionNameIn(structure, key)
        }
        return ""
    }

    private func actionNameIn(spec: CjguiGeneratedUiNodeSpec, key: String): String {
        if (spec.key == key) {
            return spec.actionName
        }
        for (child in spec.children) {
            let found = actionNameIn(child, key)
            if (!found.isEmpty()) {
                return found
            }
        }
        return ""
    }
}
