package cjgui

import std.collection.*
import std.overflow.*
import std.sync.*

// A viewport first mentioned by a candidate must not be half-solved by a
// sibling while native preparation is pending. This private reservation is
// separate from accepted ownership and is released by the existing candidate
// ownership cleanup on accept/reject/cancel/close.
enum CjguiCandidateOwnerAdmission {
    | Direct
    | Retained
    | CapacityRefused
}

class CjguiWindowPreparationState {
    func retainCandidateForOwnerTurn(candidate: CjguiComposableUiPreparedCandidate,
        turns: CjguiWindowOwnerTurns, lifetime: CjguiWindowNativeLifetime,
        observer: CjguiWindowCandidateObserver, refresh: CjguiWindowRefreshState): CjguiCandidateOwnerAdmission {
        if (let Some(budget) <- turns.budget) {
            if (budget.isActive()) {
                if (!budget.retainPreparedOwner(lifetime.sessionToken)) {
                    return CjguiCandidateOwnerAdmission.CapacityRefused
                }
                candidate.preparedTurn = budget.turnIdentity()
                this.retainNativeCandidate(candidate)
                budget.needsReadyContinuation()
                observer.recordCandidateLifecycle("create", "native_preparation")
                refresh.recordReason("refresh_preparing_resources")
                refresh.retain()
                return CjguiCandidateOwnerAdmission.Retained
            }
        }
        return CjguiCandidateOwnerAdmission.Direct
    }

    func retainPending(candidate: CjguiComposableUiPreparedCandidate, turns: CjguiWindowOwnerTurns,
        lifetime: CjguiWindowNativeLifetime, refresh: CjguiWindowRefreshState,
        observer: CjguiWindowCandidateObserver, refreshReason: String, traceReason: String): Unit {
        this.retainNativeCandidate(candidate)
        if (let Some(budget) <- turns.budget) { let _ = budget.retainPreparedOwner(lifetime.sessionToken) }
        refresh.retainFor(refreshReason)
        observer.recordCandidateLifecycle("retain", traceReason)
    }

    private var candidate: ?CjguiComposableUiPreparedCandidate = None

    func nativeCandidate(): ?CjguiComposableUiPreparedCandidate { return candidate }
    func retainNativeCandidate(value: CjguiComposableUiPreparedCandidate): Unit { candidate = Some(value) }
    func releaseNativeCandidate(): Unit { candidate = None }
}

class CjguiCandidateViewportReservations {
    private static let lock = Mutex()
    private static let owners = HashMap<Int64, Int64>()
    static func reserve(identity: Int64, owner: Int64): Bool {
        return synchronized(lock) {
            if (let Some(prior) <- owners.get(identity)) { return prior == owner }
            if (owners.size >= 32768) { return false }
            owners[identity] = owner
            return true
        }
    }
    static func matches(identity: Int64, owner: Int64): Bool {
        return synchronized(lock) { (owners.get(identity) ?? 0) == owner }
    }
    static func release(identity: Int64, owner: Int64): Unit {
        synchronized(lock) {
            if ((owners.get(identity) ?? 0) == owner) { owners.remove(identity) }
        }
    }
}

class CjguiComposableUiPreparationIdAllocator {
    private static let lock = Mutex()
    private static var nextId: Int64 = 1

    static func allocate(): UInt64 {
        return synchronized(CjguiComposableUiPreparationIdAllocator.lock) {
            let value = CjguiComposableUiPreparationIdAllocator.nextId
            CjguiComposableUiPreparationIdAllocator.nextId += 1
            UInt64(value)
        }
    }
}

// Immutable, owned projection for one node. Strings are Cangjie-owned values;
// no CString or borrowed native address crosses an owner turn.
class CjguiComposableUiPreparedNodePacket {
    let node: CjguiComposableUiLayoutNode
    let nativeNode: CjguiInternalRendererComposableNode
    let geometry: CjguiInternalRendererComposableGeometry
    let label: String
    let value: String
    let semanticId: String
    let semanticBindingKey: String
    let semanticRowKey: String
    let semanticParentRowKey: String
    let semanticLabel: String
    let semanticHelp: String
    let encodedRuns: String
    let preservesActiveLocalText: Bool
    let hasDisruptionIntent: Bool
    let shouldPrepare: Bool
    let preserveOwnerRevisionBasis: Int64
    let preserveHasOwnerRevisionProvider: Bool
    let pendingTextNodeIdBasis: Int64
    let pendingTextResourceIdBasis: Int64
    let pendingTextNodeKindBasis: Int64
    let pendingTextValueBasis: String
    let pendingTextOwnerRevisionBasis: Int64

    init(node: CjguiComposableUiLayoutNode, nativeNode: CjguiInternalRendererComposableNode,
        geometry: CjguiInternalRendererComposableGeometry, label: String, value: String,
        semanticId: String, semanticBindingKey: String, semanticRowKey: String,
        semanticParentRowKey: String, semanticLabel: String, semanticHelp: String, encodedRuns: String,
        preservesActiveLocalText: Bool, hasDisruptionIntent: Bool, shouldPrepare: Bool,
        preserveOwnerRevisionBasis: Int64, preserveHasOwnerRevisionProvider: Bool,
        pendingTextNodeIdBasis: Int64, pendingTextResourceIdBasis: Int64,
        pendingTextNodeKindBasis: Int64, pendingTextValueBasis: String,
        pendingTextOwnerRevisionBasis: Int64) {
        this.node = node
        this.nativeNode = nativeNode
        this.geometry = geometry
        this.label = label
        this.value = value
        this.semanticId = semanticId
        this.semanticBindingKey = semanticBindingKey
        this.semanticRowKey = semanticRowKey
        this.semanticParentRowKey = semanticParentRowKey
        this.semanticLabel = semanticLabel
        this.semanticHelp = semanticHelp
        this.encodedRuns = encodedRuns
        this.preservesActiveLocalText = preservesActiveLocalText
        this.hasDisruptionIntent = hasDisruptionIntent
        this.shouldPrepare = shouldPrepare
        this.preserveOwnerRevisionBasis = preserveOwnerRevisionBasis
        this.preserveHasOwnerRevisionProvider = preserveHasOwnerRevisionProvider
        this.pendingTextNodeIdBasis = pendingTextNodeIdBasis
        this.pendingTextResourceIdBasis = pendingTextResourceIdBasis
        this.pendingTextNodeKindBasis = pendingTextNodeKindBasis
        this.pendingTextValueBasis = pendingTextValueBasis
        this.pendingTextOwnerRevisionBasis = pendingTextOwnerRevisionBasis
    }
}

class CjguiComposableUiPreparedRunDeclaration {
    let nodeId: Int64
    let encoded: String
    init(nodeId: Int64, encoded: String) {
        this.nodeId = nodeId
        this.encoded = encoded
    }
}

enum CjguiPreparedNodeAdmission { | Admitted | Invalid | Fallback }
enum CjguiPreparedNodeReceipt { | Accepted | Retry | Pending | Failed | Fallback | InvalidPrefix }

struct CjguiPreparedNativeNodeRequest {
    let data: CjguiPreparationOperationData
    let count: Int64
    let mixed: Bool
    let forcedFull: Bool
    let reuse: Bool
    let newAdmission: Bool

    init(data: CjguiPreparationOperationData, count: Int64, mixed: Bool,
        forcedFull: Bool, reuse: Bool, newAdmission: Bool) {
        this.data = data
        this.count = count
        this.mixed = mixed
        this.forcedFull = forcedFull
        this.reuse = reuse
        this.newAdmission = newAdmission
    }
}

struct CjguiPreparedCommandEffects {
    let commandIdentity: (CjguiComposableUiCommand, UInt64) -> ?CjguiComposableUiCommandOriginIdentity
    let commandToken: (CjguiComposableUiCommandOriginIdentity) -> UInt64
    let reportStatus: (Int32) -> Unit
    let cancel: (String) -> Unit

    init(commandIdentity: (CjguiComposableUiCommand, UInt64) -> ?CjguiComposableUiCommandOriginIdentity,
        commandToken: (CjguiComposableUiCommandOriginIdentity) -> UInt64,
        reportStatus: (Int32) -> Unit, cancel: (String) -> Unit) {
        this.commandIdentity = commandIdentity
        this.commandToken = commandToken
        this.reportStatus = reportStatus
        this.cancel = cancel
    }
}

struct CjguiNativePreparationEffects {
    let commands: CjguiPreparedCommandEffects
    let instanceToken: Int64
    let lastResourceCompletionVersion: UInt64
    let hasOwnerRevision: Bool
    let traceFirstNative: Bool
    let freezeNode: (Int64, Bool, Bool) -> CjguiComposableUiPreparedNodePacket
    let residentSource: () -> ?CjguiResidentInstalledSelectionSource
    let caretOrigin: (CjguiComposableUiCandidateSelectionProjection) -> Array<Int64>
    let budgetAdmits: (Int64, String) -> Bool
    let recordFailure: (String, String) -> Unit
    let noteRefreshFailure: (Int32) -> Bool
    let beginTrace: (UInt32) -> UInt64
    let endTrace: (UInt32, UInt64) -> Unit
    let traceInput: (String, String) -> Unit
    let traceFallback: (UInt32, Int32) -> Unit

    init(commands: CjguiPreparedCommandEffects, instanceToken: Int64, lastResourceCompletionVersion: UInt64,
        hasOwnerRevision: Bool, traceFirstNative: Bool,
        freezeNode: (Int64, Bool, Bool) -> CjguiComposableUiPreparedNodePacket,
        residentSource: () -> ?CjguiResidentInstalledSelectionSource,
        caretOrigin: (CjguiComposableUiCandidateSelectionProjection) -> Array<Int64>,
        budgetAdmits: (Int64, String) -> Bool, recordFailure: (String, String) -> Unit,
        noteRefreshFailure: (Int32) -> Bool, beginTrace: (UInt32) -> UInt64, endTrace: (UInt32, UInt64) -> Unit,
        traceInput: (String, String) -> Unit, traceFallback: (UInt32, Int32) -> Unit) {
        this.commands = commands
        this.instanceToken = instanceToken
        this.lastResourceCompletionVersion = lastResourceCompletionVersion
        this.hasOwnerRevision = hasOwnerRevision
        this.traceFirstNative = traceFirstNative
        this.freezeNode = freezeNode
        this.residentSource = residentSource
        this.caretOrigin = caretOrigin
        this.budgetAdmits = budgetAdmits
        this.recordFailure = recordFailure
        this.noteRefreshFailure = noteRefreshFailure
        this.beginTrace = beginTrace
        this.endTrace = endTrace
        this.traceInput = traceInput
        this.traceFallback = traceFallback
    }
}

/// A candidate's bounded, copied payload and its native prefix acknowledgments.
class CjguiComposableUiPreparedScenePacket {
    let sceneNodes: ArrayList<CjguiComposableUiLayoutNode>
    let previousNodes: ArrayList<CjguiComposableUiLayoutNode>
    private let nodes = ArrayList<CjguiComposableUiPreparedNodePacket>()
    let inputScopes: CjguiComposableUiNativeInputScopeTable
    let previousInputScopes = CjguiComposableUiNativeInputScopeTable()
    private let runSources = ArrayList<CjguiComposableUiNode>()
    private let runDeclarations = ArrayList<CjguiComposableUiPreparedRunDeclaration>()
    private let runsByNodeId = HashMap<Int64, String>()
    private var packetCursor: Int64 = 0
    private var nativeCursor: Int64 = 0
    private var imageCursorValue: Int64 = 0
    prop imageCursor: Int64 { get() { return imageCursorValue } }
    private var previousScopeCursor: Int64 = 0
    private var runSourcesInitialized: Bool = false
    private var nativeBegunValue: Bool = false
    prop nativeBegun: Bool { get() { return nativeBegunValue } }
    private var nativePreludeCursor: Int64 = 0
    private var forceFullCursor: Int64 = -1
    private var narrowNextMixedPacket: Bool = false
    private var ownedProtocolUsedValue = false
    prop ownedProtocolUsed: Bool { get() { return ownedProtocolUsedValue } }
    private let operationState = CjguiPreparationOperationState()
    private var commandBindingsFrozen = false
    private var commandMenuConfigured = false
    private var commandBindingEpochValue: UInt64 = 0u64
    prop commandBindingEpoch: UInt64 { get() { return commandBindingEpochValue } }
    private var commandMenuReadyValue = false
    prop commandMenuReady: Bool { get() { return commandMenuReadyValue } }
    private var commandMenuCursor: Int64 = 0
    private var commandMenuBatchLimit: Int64 = CJGUI_OWNED_COMMAND_BATCH_CAPACITY
    private let commandBindings = ArrayList<CjguiComposableUiWindowCommandBinding>()
    private var readyValue: Bool = false
    prop ready: Bool { get() { return readyValue } }
    private var syncFallbackValue: Bool = false
    prop syncFallback: Bool { get() { return syncFallbackValue } }
    private var unsupportedReasonValue: String = "none"
    prop unsupportedReason: String { get() { return unsupportedReasonValue } }
    func startRunDeclarations(root: CjguiComposableUiNode): Unit {
        if (!runSourcesInitialized) {
            runSources.add(root)
            runSourcesInitialized = true
        }
    }

    func advanceRunDeclarations(budget: CjguiOwnerTurnBudget): Unit {
        while (runSources.size > 0 && budget.remainingMicroseconds() > 2000) {
            let sourceIndex = runSources.size - 1
            let source = runSources[sourceIndex]
            runSources.remove(at: sourceIndex)
            let encoded = cjguiEncodeNativeTextRuns(source)
            let _ = runsByNodeId.add(source.nodeId, encoded)
            runDeclarations.add(
                CjguiComposableUiPreparedRunDeclaration(source.nodeId, encoded))
            let children = source.children()
            var childIndex = children.size - 1
            while (childIndex >= 0) {
                runSources.add(children[childIndex])
                childIndex -= 1
            }
        }
    }

    func remainingRunSources(): Int64 { return runSources.size }
    func encodedRuns(nodeId: Int64): ?String { return runsByNodeId.get(nodeId) }
    func installRunDeclarations(session: UInt64, version: UInt64): Int32 {
        return internalRendererInstallRunDeclarations(session, version, runDeclarations)
    }

    func preparedNodeCount(): Int64 { return nodes.size }
    func preparedNode(index: Int64): CjguiComposableUiPreparedNodePacket { return nodes[index] }
    func nextLocalNode(): Int64 { return packetCursor }
    func scopesForNode(index: Int64, node: CjguiComposableUiLayoutNode): (UInt64, UInt64) {
        while (previousScopeCursor <= index &&
            previousScopeCursor < previousNodes.size) {
            let previous = previousNodes[previousScopeCursor]
            let _ = previousInputScopes.codeFor(previous.inputScopeId)
            previousScopeCursor += 1
        }
        let scope = inputScopes.codeFor(node.inputScopeId)
        let previousScope = if (index < previousNodes.size) {
            previousInputScopes.codeFor(previousNodes[index].inputScopeId)
        } else { 0u64 }
        return (scope, previousScope)
    }

    func nextNativeNode(): Int64 { return nativeCursor }

    func admitNode(node: CjguiComposableUiPreparedNodePacket): CjguiPreparedNodeAdmission {
        if (node.geometry.clipCount > 4 || !validPreparedSemanticMetadata(node.node)) {
            return CjguiPreparedNodeAdmission.Invalid
        }
        nodes.add(node)
        if (node.node.nodeKind == CJGUI_COMPOSABLE_UI_IMAGE &&
            (!internalRendererPreparedImagesSupported() || node.node.imageTransferOffer.isSome() ||
             node.node.imageResourcePath.startsWith("cjgui-transfer:"))) {
            syncFallbackValue = true
            unsupportedReasonValue = "image_preparation_unsupported"
            return CjguiPreparedNodeAdmission.Fallback
        }
        packetCursor += 1
        return CjguiPreparedNodeAdmission.Admitted
    }

    private func validPreparedSemanticMetadata(node: CjguiComposableUiLayoutNode): Bool {
        return node.semanticRole >= CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO &&
            node.semanticRole <= CJGUI_COMPOSABLE_UI_SEMANTIC_CHECKBOX && node.semanticLevel >= 0 &&
            node.semanticLevel <= 64 && node.semanticIncarnation >= 0 &&
            (!node.semanticExpanded || node.semanticExpandable) &&
            (node.semanticRole != CJGUI_COMPOSABLE_UI_SEMANTIC_TREE_ROW || !node.semanticKey.isEmpty())
    }

    func buildNativeNodeRequest(): CjguiPreparedNativeNodeRequest {
        // The packet owns the complete copied declaration and help. A
        // pending reuse is not a cache miss and cannot start a full upload.
        let first = nativeCursor
        let mixed = internalRendererUsesOwnedPreparationOperations()
        let forceFull = forceFullCursor == first
        let reuse = !forceFull && !nodes[first].shouldPrepare
        let maximumCount = if (forceFull) { 1 } else {
            // Owned packets share one deadline. AppKit still checks it
            // at each node and returns only the completed prefix.
            let packetLimit = if (mixed && !narrowNextMixedPacket) {
                CJGUI_OWNED_MIXED_NODE_CAPACITY
            } else { 8 }
            min(packetLimit, nodes.size - first)
        }
        var count: Int64 = if (mixed) { maximumCount } else { 1 }
        while (!mixed && count < maximumCount && nodes[first + count].shouldPrepare == !reuse) { count += 1 }
        let data = CjguiPreparationOperationData(if (mixed) { 9u32 } else if (reuse) { 3u32 } else { 2u32 })
        data.firstIndex = UInt32(first)
        if (operationState.nonce == 0u64) {
            if (mixed) {
                for (i in 0..count) {
                    if (forceFull || nodes[first + i].shouldPrepare) {
                        data.values[0] = data.values[0] | (1u64 << i)
                    }
                }
            }
            data.nodes = Array<CjguiInternalRendererComposableNode>(count, { i => nodes[first + i].nativeNode })
            data.geometry = Array<CjguiInternalRendererComposableGeometry>(count, { i => nodes[first + i].geometry })
            data.strings = Array<String>(count * 9, { i =>
                let node = nodes[first + i / 9]
                match (i % 9) {
                    case 0 => node.label
                    case 1 => node.value
                    case 2 => node.semanticId
                    case 3 => node.semanticBindingKey
                    case 4 => node.semanticRowKey
                    case 5 => node.semanticParentRowKey
                    case 6 => node.semanticLabel
                    case 7 => node.encodedRuns
                    case _ => node.semanticHelp
                }
            })
        }
        let newAdmission = operationState.nonce == 0u64
        return CjguiPreparedNativeNodeRequest(data, count, mixed, forceFull, reuse, newAdmission)
    }

    func acceptNativeNodeResult(request: CjguiPreparedNativeNodeRequest,
        result: CjguiPreparationOperationResult): CjguiPreparedNodeReceipt {
        // An oversized packet can be refused before starting its first row.
        if (request.mixed && request.count > 8 && request.newAdmission && result.prefix == 0u32 &&
            result.status == CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED) {
            narrowNextMixedPacket = true
            return CjguiPreparedNodeReceipt.Retry
        }
        narrowNextMixedPacket = false
        if (result.status == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED) { return CjguiPreparedNodeReceipt.Fallback }
        if (result.status != CJGUI_INTERNAL_RENDERER_OK) { return CjguiPreparedNodeReceipt.Failed }
        if (result.prefix > UInt32(request.count)) { return CjguiPreparedNodeReceipt.InvalidPrefix }
        nativeCursor += Int64(result.prefix)
        if (result.prefix > 0u32 && request.forcedFull) { forceFullCursor = -1 }
        if (!request.mixed && request.reuse && result.stop == 1u32) {
            forceFullCursor = nativeCursor
            return CjguiPreparedNodeReceipt.Retry
        }
        if (result.stop == 2u32 || result.prefix < UInt32(request.count)) { return CjguiPreparedNodeReceipt.Pending }
        return CjguiPreparedNodeReceipt.Accepted
    }

    func retireNativeAdmission(): Unit { nativeBegunValue = false }
    func operationNonce(): UInt64 { return operationState.nonce }
    func operationKind(): UInt32 { return operationState.kind }
    func preludeProgress(): Int64 { return nativePreludeCursor }
    func waitsForOperationCapacity(): Bool { return operationState.capacity }

    func stagePendingMenuBindings(authority: CjguiWindowCommandState): Unit {
        authority.stagePreparedBindings(commandBindings)
    }

    func cancelNative(candidate: CjguiComposableUiPreparedCandidate, reportStatus: (Int32) -> Unit): Unit {
        if (ownedProtocolUsed) {
            internalRendererRetirePreparationOperation(candidate.session, candidate.preparationId)
            operationState.clear()
            nativeBegunValue = false
            readyValue = false
            return
        }
        if (!nativeBegun) { return }
        let status = internalRendererCancelComposablePreparation(candidate.session, candidate.preparationId)
        if (status != CJGUI_INTERNAL_RENDERER_OK) { reportStatus(status) }
        nativeBegunValue = false
        readyValue = false
    }

    func cancelNativeWithOutcome(candidate: CjguiComposableUiPreparedCandidate, outcome: CjguiWindowNativeOutcome): Unit {
        if (ownedProtocolUsed) {
            internalRendererRetirePreparationOperation(candidate.session, candidate.preparationId)
            operationState.clear()
            nativeBegunValue = false
            readyValue = false
            return
        }
        if (!nativeBegun) { return }
        let status = internalRendererCancelComposablePreparation(candidate.session, candidate.preparationId)
        if (status != CJGUI_INTERNAL_RENDERER_OK) { outcome.recordStatus(status) }
        nativeBegunValue = false
        readyValue = false
    }

    func stepOperation(candidate: CjguiComposableUiPreparedCandidate,
        budget: CjguiOwnerTurnBudget, data: CjguiPreparationOperationData): CjguiPreparationOperationResult {
        ownedProtocolUsedValue = internalRendererUsesOwnedPreparationOperations()
        var result = internalRendererStepPreparationOperation(candidate.session, candidate.preparationId,
            budget.deadlineNs(), operationState, data)
        if (result.state == 4u32) { result.state = 2u32; result.status = CJGUI_INTERNAL_RENDERER_SCENE_STALE }
        if (result.state == 2u32 && result.stop == 2u32) { budget.needsReadyContinuation() }
        return result
    }

    func advanceCommandMenu(candidate: CjguiComposableUiPreparedCandidate, budget: CjguiOwnerTurnBudget,
        selectionBinding: ?UInt64, effects: CjguiPreparedCommandEffects): Int64 {
        let menuBinding = match (selectionBinding) { case Some(value) => value; case None => candidate.bindingEpoch }
        if (commandMenuReady && commandBindingEpoch == menuBinding) { return 1 }
        if (commandBindingsFrozen && commandBindingEpoch != menuBinding) {
            if (operationState.nonce != 0u64) {
                effects.reportStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                effects.cancel("prepared_command_binding_pending"); return 3
            }
            commandBindings.clear(); commandBindingsFrozen = false
            commandMenuConfigured = false; commandMenuReadyValue = false; commandMenuCursor = 0
            commandMenuBatchLimit = CJGUI_OWNED_COMMAND_BATCH_CAPACITY
        }
        if (!commandBindingsFrozen) {
            commandBindingEpochValue = menuBinding
            if (candidate.commands.size > 128) {
                effects.reportStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                effects.cancel("prepared_command_count_invalid"); return 3
            }
            for (command in candidate.commands) {
                let identity = match (effects.commandIdentity(command, menuBinding)) {
                    case Some(value) => value
                    case None =>
                        effects.reportStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                        effects.cancel("prepared_command_identity_invalid"); return 3
                }
                let token = effects.commandToken(identity)
                if (token == 0u64) {
                    effects.reportStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                    effects.cancel("prepared_command_token_invalid"); return 3
                }
                commandBindings.add(CjguiComposableUiWindowCommandBinding(command,
                    originToken: token, identity: Some(identity)))
            }
            commandBindingsFrozen = true
        }
        if (!commandMenuConfigured) {
            let data = CjguiPreparationOperationData(7u32)
            data.values[0] = UInt64(candidate.paintScene.version)
            data.values[1] = UInt64(candidate.commands.size)
            data.values[16] = UInt64(candidate.previousScene.version)
            data.values[17] = UInt64(candidate.paintScene.version)
            let result = stepOperation(candidate, budget, data)
            if (result.state != 2u32 || result.stop == 2u32) { return 0 }
            if (result.status != CJGUI_INTERNAL_RENDERER_OK) {
                effects.reportStatus(result.status)
                effects.cancel("prepared_command_configure_failed"); return 3
            }
            commandMenuConfigured = true
        }
        while (commandMenuCursor < commandBindings.size && budget.remainingMicroseconds() > 2000) {
            let first = commandMenuCursor
            let count = min(commandMenuBatchLimit, commandBindings.size - first)
            let admitting = operationState.nonce == 0u64
            let data = CjguiPreparationOperationData(11u32)
            data.firstIndex = UInt32(first)
            if (admitting) {
                let rows = Array<CjguiPreparedCommandRow>(count, repeat: CjguiPreparedCommandRow())
                let strings = ArrayList<String>()
                for (row in 0..count) {
                    let binding = commandBindings[first + row]
                    let command = binding.declaration
                    let identity = match (binding.identity) {
                        case Some(value) => value
                        case None =>
                            effects.reportStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                            effects.cancel("prepared_command_identity_missing"); return 3
                    }
                    strings.add(command.id)
                    strings.add(command.displayName)
                    strings.add(command.menuGroup)
                    strings.add(if (command.hasShortcut()) { command.shortcut.encoded() } else { "" })
                    var facts = CjguiPreparedCommandRow()
                    facts.menuSection = cjguiWindowNonnegativeUInt32(command.menuSection)
                    facts.focusScope = inputScopes.codeFor(command.focusScopeId)
                    facts.declarationToken = binding.originToken
                    facts.targetNodeId = UInt64(identity.targetNodeId)
                    facts.targetNodeKind = UInt32(identity.targetNodeKind)
                    facts.targetResourceId = identity.targetResourceId
                    facts.enabled = if (command.isEnabled) { 1u32 } else { 0u32 }
                    facts.checked = if (command.isChecked) { 1u32 } else { 0u32 }
                    facts.presentationOnly = if (command.presentationOnly) { 1u32 } else { 0u32 }
                    facts.completionPolicy = cjguiCommandCompletionPolicyCode(command.completionPolicy)
                    rows[row] = facts
                }
                data.commandRows = rows
                data.strings = strings.toArray()
                data.values[30] = UInt64(candidate.previousScene.version)
                data.values[31] = UInt64(candidate.paintScene.version)
            }
            let result = stepOperation(candidate, budget, data)
            if (result.state != 2u32) { return 0 }
            if (admitting && count > 1 && result.prefix == 0u32 &&
                result.status == CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED) {
                // A large group may exceed the transport cap even though its
                // members fit individually. No staging occurred on admission.
                commandMenuBatchLimit = 1
                continue
            }
            if (result.status != CJGUI_INTERNAL_RENDERER_OK || result.prefix > UInt32(count)) {
                effects.reportStatus(if (result.status != CJGUI_INTERNAL_RENDERER_OK) { result.status }
                    else { CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR })
                effects.cancel("prepared_command_item_failed"); return 3
            }
            // Only acknowledged declarations have reached the private menu.
            // An expired allowance resumes at the next item on a later turn.
            commandMenuCursor += Int64(result.prefix)
            if (result.stop == 2u32) { return 0 }
            if (result.prefix != UInt32(count)) {
                effects.reportStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                effects.cancel("prepared_command_prefix_invalid"); return 3
            }
            commandMenuBatchLimit = CJGUI_OWNED_COMMAND_BATCH_CAPACITY
        }
        if (commandMenuCursor < commandBindings.size) {
            budget.needsReadyContinuation(); return 0
        }
        commandMenuReadyValue = true
        return 1
    }

    private func advanceFallbackResources(candidate: CjguiComposableUiPreparedCandidate,
        budget: CjguiOwnerTurnBudget, effects: CjguiNativePreparationEffects): Int64 {
        if (budget.remainingMicroseconds() < 2000) { return 0 }
        if (internalRendererUsesOwnedPreparationOperations()) {
            if (operationState.nonce == 0u64 &&
                internalRendererPreparationOperationWaiting(candidate.session)) { return 0 }
            let menuProgress = advanceCommandMenu(candidate, budget, None, effects.commands)
            effects.traceFallback(3u32, Int32(menuProgress))
            if (menuProgress != 1) { return menuProgress }
        }
        let (frameStatus, frameReady) = internalRendererPrepareFrameResources(candidate.session,
            candidate.preparationId, budget.deadlineNs())
        effects.traceFallback(if (frameReady) { 16u32 } else { 17u32 }, frameStatus)
        if (frameStatus != CJGUI_INTERNAL_RENDERER_OK) {
            effects.commands.reportStatus(frameStatus)
            effects.recordFailure("frame_prepare", "frame_resource_preparation_failed")
            effects.commands.cancel("frame_resource_preparation_failed")
            let _ = effects.noteRefreshFailure(frameStatus)
            return 3
        }
        return if (frameReady) { 1 } else { 0 }
    }

    func advanceNative(candidate: CjguiComposableUiPreparedCandidate, budget: CjguiOwnerTurnBudget,
        effects: CjguiNativePreparationEffects): Int64 {
        let packetSpan = effects.beginTrace(64u32)
        try {
        // A direct refresh may have staged the complete scene before waiting
        // for selection/drawable readiness. That continuation owes only its
        // existing submit tail; beginning another native preparation here
        // would leave it unpromoted when nativeStaged skips staging below.
        if (candidate.nativeStaged) { return 1 }
        // A real native Ready packet already owns its completed resource key.
        // Candidate/viewport/source gates above remain mandatory on every turn.
        if (ready) { return 1 }
        if (!effects.budgetAdmits(2000, "prepared_advance")) { return 0 }
        if (syncFallback) { return advanceFallbackResources(candidate, budget, effects) }
        if (budget.remainingMicroseconds() < 2000) { budget.needsReadyContinuation(); return 0 }
        let nodes = sceneNodes
        startRunDeclarations(candidate.root)
        let runSpan = effects.beginTrace(97u32)
        try {
        advanceRunDeclarations(budget)
        } finally {
            effects.endTrace(97u32, runSpan)
        }
        // Local packet work has no worker completion to wake the owner.
        // Retain the original cursor and request the next legal budget turn;
        // only actual asynchronous resource waits may sleep indefinitely.
        if (remainingRunSources() > 0) { budget.needsReadyContinuation(); return 0 }
        let hasOwnerRevision = effects.hasOwnerRevision
        let resourceCompletionChanged = candidate.viewport.resourceCompletionVersion != effects.lastResourceCompletionVersion
        let freezeSpan = effects.beginTrace(98u32)
        try {
        while (nextLocalNode() < nodes.size && budget.remainingMicroseconds() > 2000) {
            let index = nextLocalNode()
            let packetNode = effects.freezeNode(index, hasOwnerRevision, resourceCompletionChanged)
            match (admitNode(packetNode)) {
                case CjguiPreparedNodeAdmission.Invalid =>
                    effects.commands.reportStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                    effects.commands.cancel("packet_validation_failed")
                    return 3
                case CjguiPreparedNodeAdmission.Fallback => return advanceFallbackResources(candidate, budget, effects)
                case CjguiPreparedNodeAdmission.Admitted => ()
            }
        }
        } finally {
            effects.endTrace(98u32, freezeSpan)
        }
        if (nextLocalNode() < nodes.size) { budget.needsReadyContinuation(); return 0 }
        // Begin and its ordered metadata use the same owned-operation mailbox.
        // A queued request is not nativeBegun, and its original deadline remains
        // unchanged until the actual result is consumed.
        while (nativePreludeCursor < 3) {
            let phase = nativePreludeCursor
            let data = CjguiPreparationOperationData(if (phase == 0) { 1u32 } else if (phase == 1) { 4u32 } else { 5u32 })
            if (phase == 0) {
                data.values[0] = UInt64(candidate.previousScene.version)
                data.values[1] = UInt64(candidate.paintScene.version)
                data.values[2] = UInt64(nodes.size)
            } else if (phase == 1) {
                if (operationState.nonce == 0u64) {
                    candidate.residentSource = effects.residentSource()
                    if (let Some(resident) <- candidate.residentSource) {
                        candidate.residentSourceGeneration = resident.viewport.requestGeneration()
                    }
                }
                if (let Some(resident) <- candidate.residentSource) {
                    let completed = resident.completed
                    data.values[0] = completed.transferId
                    data.values[1] = completed.targetProxyGeneration
                    data.values[2] = completed.windowInstanceToken
                    data.values[3] = UInt64(completed.semantic.contextEpoch)
                    data.values[4] = completed.targetBindingEpoch
                    data.values[5] = completed.targetSelectionRevision
                    data.values[6] = UInt64(completed.targetSelectionStart16)
                    data.values[7] = UInt64(completed.targetSelectionEnd16)
                    data.values[8] = UInt64(resident.container.nodeId)
                    data.values[9] = UInt64(CJGUI_COMPOSABLE_UI_SCROLL_AREA)
                    data.signedValues[0] = completed.sourceSelection.version
                    data.signedValues[1] = resident.container.resourceId
                } else { nativePreludeCursor += 1; continue }
            } else {
                let selection = match (candidate.candidateSelection) {
                    case Some(value) => value
                    case None => nativePreludeCursor += 1; continue
                }
                data.values[0] = UInt64(candidate.paintScene.version)
                data.values[2] = 2u64; data.signedValues[0] = -1; data.signedValues[1] = -1
                if (let Some(value) <- selection.projection) {
                    let target = candidate.paintScene.nodeForId(value.targetNodeId)
                    if (target.nodeId != value.targetNodeId || target.resourceId != value.targetResourceId ||
                        target.nodeKind != value.targetNodeKind) {
                        effects.commands.reportStatus(CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID)
                        effects.commands.cancel("candidate_caret_target_changed"); return 3
                    }
                    if (target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
                        data.values[1] = 1u64; data.values[2] = UInt64(value.affinity)
                        data.signedValues[0] = value.targetNodeId; data.signedValues[1] = value.localCaretByte
                        let identity = cjguiCandidateCaretIdentity(value, UInt64(effects.instanceToken), candidate.bindingEpoch)
                        let origin = effects.caretOrigin(value)
                        for (i in 0..12) { data.values[8 + i] = identity[i] }
                        for (i in 0..16) { data.signedValues[8 + i] = origin[i] }
                    } else if (target.nodeKind != CJGUI_COMPOSABLE_UI_TEXT_INPUT &&
                        target.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
                        effects.commands.reportStatus(CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID)
                        effects.commands.cancel("candidate_caret_kind_changed"); return 3
                    }
                }
            }
            let traceFirstNative = effects.traceFirstNative && phase == 0 && !ownedProtocolUsed
            let traceStart = if (traceFirstNative) { unsafe { cjgui_internal_renderer_owner_clock_ns() } } else { 0u64 }
            let result = stepOperation(candidate, budget, data)
            if (traceFirstNative) {
                effects.traceInput("scroll_candidate_first_native", "preparation=${candidate.preparationId} " +
                    "scene=${candidate.paintScene.version} base=${candidate.previousScene.version} " +
                    "request_epoch=${candidate.requestEpoch} start_ns=${traceStart} " +
                    "state=${result.state} nonce=${result.nonce} status=${result.status}")
            }
            if (result.state != 2u32 || result.stop == 2u32) { return 0 }
            effects.commands.reportStatus(result.status)
            if (result.status == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED && phase == 0) {
                cancelNative(candidate, effects.commands.reportStatus)
                syncFallbackValue = true
                unsupportedReasonValue = "native_begin_unsupported"
                return advanceFallbackResources(candidate, budget, effects)
            }
            if (result.status != CJGUI_INTERNAL_RENDERER_OK) {
                effects.recordFailure("native_prelude", "native_prepare_prelude_failed")
                effects.commands.cancel("native_prepare_prelude_failed"); return 3
            }
            if (phase == 0) { nativeBegunValue = true }
            nativePreludeCursor += 1
        }
        while (nextNativeNode() < preparedNodeCount() &&
            budget.remainingMicroseconds() > 2000) {
            let request = buildNativeNodeRequest()
            let result = stepOperation(candidate, budget, request.data)
            if (result.state != 2u32) { return 0 }
            effects.commands.reportStatus(result.status)
            match (acceptNativeNodeResult(request, result)) {
                case CjguiPreparedNodeReceipt.Retry => continue
                case CjguiPreparedNodeReceipt.Fallback =>
                    cancelNative(candidate, effects.commands.reportStatus)
                    syncFallbackValue = true
                    unsupportedReasonValue = "native_node_unsupported"
                    return advanceFallbackResources(candidate, budget, effects)
                case CjguiPreparedNodeReceipt.Failed =>
                    effects.recordFailure("native_node", "native_prepare_node_failed")
                    effects.commands.cancel("native_prepare_node_failed")
                    return 3
                case CjguiPreparedNodeReceipt.InvalidPrefix =>
                    effects.commands.cancel("native_prepare_prefix_invalid")
                    return 3
                case CjguiPreparedNodeReceipt.Pending => budget.needsReadyContinuation(); return 0
                case CjguiPreparedNodeReceipt.Accepted => ()
            }
        }
        if (nextNativeNode() < preparedNodeCount()) { budget.needsReadyContinuation(); return 0 }
        // Keep resource declaration progress separate from the bounded POD
        // upload prefix. No native advance can observe an undeclared image.
        while (imageCursor < preparedNodeCount() && budget.remainingMicroseconds() > 2000) {
            let index = imageCursor
            let node = preparedNode(index).node
            if (node.nodeKind == CJGUI_COMPOSABLE_UI_IMAGE) {
                let data = CjguiPreparationOperationData(6u32)
                data.firstIndex = UInt32(index); data.values[0] = UInt64(node.imageResourceVersion)
                data.strings = [node.imageResourcePath, node.imageResourceId]
                let result = stepOperation(candidate, budget, data)
                if (result.state != 2u32 || result.stop == 2u32) { return 0 }
                effects.commands.reportStatus(result.status)
                if (result.status != CJGUI_INTERNAL_RENDERER_OK) {
                    effects.commands.cancel("image_resource_declaration_failed")
                    let _ = effects.noteRefreshFailure(result.status)
                    return 3
                }
            }
            imageCursorValue += 1
        }
        if (imageCursor < preparedNodeCount()) { budget.needsReadyContinuation(); return 0 }
        if (internalRendererUsesOwnedPreparationOperations()) {
            let menuProgress = advanceCommandMenu(candidate, budget, None, effects.commands)
            if (menuProgress != 1) { return menuProgress }
        }
        // Natural trace: one real tile used 8.275ms and subsequent owner work
        // used 3.515ms. Admit that indivisible unit with the existing 12ms
        // refresh allowance; native repeats the check on actual main entry.
        // Native already batches actual progress inside this absolute allowance.
        // A pending result yields, rather than polling the same async resource
        // repeatedly through synchronous main dispatch in one owner round.
        if (effects.budgetAdmits(12000, "prepared_advance")) {
            let (status, ready) = internalRendererAdvanceComposablePreparation(candidate.session,
                candidate.preparationId, budget.deadlineNs())
            effects.commands.reportStatus(status)
            if (status == CJGUI_INTERNAL_RENDERER_SCENE_STALE) {
                // The native preparation froze the actual TextKit source. A
                // later input or choice supersedes it without rejecting the
                // accepted scene. Cancellation keeps that input and FIFO;
                // refreshRequested carries the new candidate to a legal turn.
                effects.commands.cancel("native_source_superseded")
                return 3
            }
            if (status == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED) {
                cancelNative(candidate, effects.commands.reportStatus)
                syncFallbackValue = true
                unsupportedReasonValue = "native_advance_unsupported"
                return advanceFallbackResources(candidate, budget, effects)
            }
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                effects.recordFailure("native_advance", "native_prepare_advance_failed")
                effects.commands.cancel("native_prepare_advance_failed")
                let _ = effects.noteRefreshFailure(status)
                return 3
            }
            if (ready) {
                readyValue = true
                return 1
            }
        }
        return 0
        } finally {
            effects.endTrace(64u32, packetSpan)
        }
    }

    init(sceneNodes: ArrayList<CjguiComposableUiLayoutNode>,
        previousNodes: ArrayList<CjguiComposableUiLayoutNode>,
        inputScopes: CjguiComposableUiNativeInputScopeTable) {
        this.sceneNodes = sceneNodes
        this.previousNodes = previousNodes
        this.inputScopes = inputScopes
    }
}

class CjguiComposableUiPreparedCandidate {
    let preparationId: UInt64
    let participant: ?CjguiComposableUiSceneRefreshParticipant
    let root: CjguiComposableUiNode
    let paintScene: CjguiComposableUiScene
    let previousScene: CjguiComposableUiScene
    let declaredVersion: Int64
    let businessOwnerRevision: Int64
    let viewport: InternalRendererViewportResult
    let commands: ArrayList<CjguiComposableUiCommand>
    let transfers: ArrayList<CjguiComposableUiDataTransferBinding>
    let backgroundToken: String
    let backgroundColorScheme: UInt32
    let requestEpoch: Int64
    let session: UInt64
    let bindingEpoch: UInt64
    let focus: (Int64, Int64, Int64)
    let selectionBasis: ?CjguiTextSelectionTicket
    let selectionPaint: ?CjguiInstalledSelectionCompletion
    let candidateSelection: ?CjguiCandidateSelectionDeclaration
    let selectionObservation: ?CjguiSelectionGeometryRequest
    let preparationDependency: ?Int64
    let viewportBases: ArrayList<CjguiStaticLayoutViewportBasis>
    let packet: CjguiComposableUiPreparedScenePacket
    // Later, proven wheel demand is separate from immutable layout A. Neither
    // requestEpoch nor viewportBases/paintScene/packet is relabelled as B.
    private var viewportDemandEpochValue: Int64
    prop viewportDemandEpoch: Int64 { get() { return viewportDemandEpochValue } }
    private var viewportDemandBasesValue: ArrayList<CjguiStaticLayoutViewportBasis>
    prop viewportDemandBases: ArrayList<CjguiStaticLayoutViewportBasis> { get() { return viewportDemandBasesValue } }
    let staging = CjguiWindowCandidateSceneStaging()
    prop nativeStaged: Bool { get() { return staging.isStaged() } }
    prop sceneBatchConfigured: Bool { get() { return staging.isConfigured() } }
    var residentSource: ?CjguiResidentInstalledSelectionSource = None
    var residentSourceGeneration: Int64 = -1
    private var capturedSelection: ?CjguiCandidateSelectionTransfer = None
    prop selectionTransfer: ?CjguiCandidateSelectionTransfer { get() { return capturedSelection } }
    func attachSelectionTransfer(value: CjguiCandidateSelectionTransfer): Unit { capturedSelection = Some(value) }
    var preparedTurn: Int64 = -1
    var modalReturn: ?CjguiCandidateModalReturn = None
    func adoptViewportDemand(epoch: Int64, bases: ArrayList<CjguiStaticLayoutViewportBasis>): Unit {
        viewportDemandEpochValue = epoch
        viewportDemandBasesValue = bases
    }

    init(participant: ?CjguiComposableUiSceneRefreshParticipant, root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene, previousScene: CjguiComposableUiScene,
        declaredVersion: Int64, businessOwnerRevision: Int64, viewport: InternalRendererViewportResult,
        commands: ArrayList<CjguiComposableUiCommand>, transfers: ArrayList<CjguiComposableUiDataTransferBinding>,
        backgroundToken: String, backgroundColorScheme: UInt32, requestEpoch: Int64,
        session: UInt64, bindingEpoch: UInt64, focus: (Int64, Int64, Int64),
        sceneNodes: ArrayList<CjguiComposableUiLayoutNode>,
        previousNodes: ArrayList<CjguiComposableUiLayoutNode>,
        inputScopes: CjguiComposableUiNativeInputScopeTable,
        selectionBasis: ?CjguiTextSelectionTicket, viewportBases: ArrayList<CjguiStaticLayoutViewportBasis>,
        selectionPaint!: ?CjguiInstalledSelectionCompletion = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        preparationDependency!: ?Int64 = None) {
        this.participant = participant
        this.preparationId = CjguiComposableUiPreparationIdAllocator.allocate()
        this.root = root
        this.paintScene = scene
        this.previousScene = previousScene
        this.declaredVersion = declaredVersion
        this.businessOwnerRevision = businessOwnerRevision
        this.viewport = viewport
        this.commands = commands
        this.transfers = transfers
        this.backgroundToken = backgroundToken
        this.backgroundColorScheme = backgroundColorScheme
        this.requestEpoch = requestEpoch
        this.session = session
        this.bindingEpoch = bindingEpoch
        this.focus = focus
        this.selectionBasis = selectionBasis
        this.selectionPaint = selectionPaint
        this.candidateSelection = candidateSelection
        this.selectionObservation = selectionObservation
        this.preparationDependency = preparationDependency
        this.viewportBases = viewportBases
        this.viewportDemandEpochValue = requestEpoch
        this.viewportDemandBasesValue = ArrayList<CjguiStaticLayoutViewportBasis>(viewportBases)
        this.packet = CjguiComposableUiPreparedScenePacket(sceneNodes, previousNodes, inputScopes)
    }
}

// One encoding for the original scalar fallback and both batch callers.
private func cjguiEncodeNativeTextRuns(node: CjguiComposableUiNode): String {
    var encoded = ""
    var index: Int64 = 0
    while (index < node.textStyleRuns.size) {
        if (index > 0) { encoded += ";" }
        encoded += node.textStyleRuns[index].encoded()
        index += 1
    }
    return encoded
}

private func cjguiNativeRunDeclarationCount(node: CjguiComposableUiNode): Int64 {
    var count: Int64 = 1
    for (child in node.children()) { count = count.saturatingAdd(cjguiNativeRunDeclarationCount(child)) }
    return count
}

private func cjguiVisitNativeRunDeclarations(node: CjguiComposableUiNode,
    emit: (UInt64, String) -> Unit): Unit {
    emit(UInt64(node.nodeId), cjguiEncodeNativeTextRuns(node))
    for (child in node.children()) { cjguiVisitNativeRunDeclarations(child, emit) }
}

private func internalRendererInstallRunDeclarations(session: UInt64, projectionVersion: UInt64,
    declarations: ArrayList<CjguiComposableUiPreparedRunDeclaration>): Int32 {
    return internalRendererSetComposableTextRunsBatch(session, projectionVersion, declarations.size, { emit =>
        for (value in declarations) { emit(UInt64(value.nodeId), value.encoded) }
    })
}

func internalRendererInstallComposableTextRuns(session: UInt64, node: CjguiComposableUiNode,
    projectionVersion: UInt64): Int32 {
    return internalRendererSetComposableTextRunsBatch(session, projectionVersion,
        cjguiNativeRunDeclarationCount(node), { emit => cjguiVisitNativeRunDeclarations(node, emit) })
}

/// Install style runs for every node in a composable tree. The controller's tree
/// is the authoritative carrier of presentation runs; walking it here means the
/// runs do not have to survive every layout/clone path inside the engine.
func internalRendererInstallComposableTextRuns(session: UInt64, node: CjguiComposableUiNode): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_OK
    // Always publish this node's runs, INCLUDING the empty case: a node that had a caret
    // run and no longer does must clear the session entry, otherwise the stale mark stays
    // in the accepted picture (the run table is the renderer's source of truth).
    let encoded = cjguiEncodeNativeTextRuns(node)
    status = internalRendererSetComposableTextRuns(session, UInt64(node.nodeId), encoded)
    let children = node.children()
    var index: Int64 = 0
    while (index < children.size) {
        let childStatus = internalRendererInstallComposableTextRuns(session, children[index])
        if (childStatus != CJGUI_INTERNAL_RENDERER_OK && status == CJGUI_INTERNAL_RENDERER_OK) {
            status = childStatus
        }
        index += 1
    }
    return status
}

/// Install one node's encoded presentation runs into the renderer session.
func internalRendererSetComposableTextRuns(session: UInt64, nodeId: UInt64, encoded: String): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    let cEncoded = unsafe { LibC.mallocCString(encoded) }
    try (resource = cEncoded.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_set_composable_text_runs(session, nodeId, resource.value)
        }
    }
    return status
}
