package cjgui

import std.collection.*
import std.overflow.*
import std.sync.*

// A viewport first mentioned by a candidate must not be half-solved by a
// sibling while native preparation is pending. This private reservation is
// separate from accepted ownership and is released by the existing candidate
// ownership cleanup on accept/reject/cancel/close.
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
    var imageCursor: Int64 = 0
    var previousScopeCursor: Int64 = 0
    private var runSourcesInitialized: Bool = false
    var nativeBegun: Bool = false
    var nativePreludeCursor: Int64 = 0
    private var forceFullCursor: Int64 = -1
    private var narrowNextMixedPacket: Bool = false
    var ownedProtocolUsed = false
    let operationState = CjguiPreparationOperationState()
    var commandBindingsFrozen = false
    var commandMenuConfigured = false
    var commandBindingEpoch: UInt64 = 0u64
    var commandMenuReady = false
    var commandMenuCursor: Int64 = 0
    var commandMenuBatchLimit: Int64 = CJGUI_OWNED_COMMAND_BATCH_CAPACITY
    let commandBindings = ArrayList<CjguiComposableUiWindowCommandBinding>()
    var ready: Bool = false
    var syncFallback: Bool = false
    var unsupportedReason: String = "none"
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
    func nextNativeNode(): Int64 { return nativeCursor }

    func admitNode(node: CjguiComposableUiPreparedNodePacket): CjguiPreparedNodeAdmission {
        if (node.geometry.clipCount > 4 || !validPreparedSemanticMetadata(node.node)) {
            return CjguiPreparedNodeAdmission.Invalid
        }
        nodes.add(node)
        if (node.node.nodeKind == CJGUI_COMPOSABLE_UI_IMAGE &&
            (!internalRendererPreparedImagesSupported() || node.node.imageTransferOffer.isSome() ||
             node.node.imageResourcePath.startsWith("cjgui-transfer:"))) {
            syncFallback = true
            unsupportedReason = "image_preparation_unsupported"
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
    var viewportDemandEpoch: Int64
    var viewportDemandBases: ArrayList<CjguiStaticLayoutViewportBasis>
    var nativeStaged: Bool = false
    // The native generation is configured once; later owner turns continue
    // the bounded scene transfer at this index instead of restarting it.
    var sceneBatchConfigured: Bool = false
    var sceneBatchCursor: Int64 = 0
    var residentSource: ?CjguiResidentInstalledSelectionSource = None
    var residentSourceGeneration: Int64 = -1
    var selectionTransfer: ?CjguiCandidateSelectionTransfer = None
    var preparedTurn: Int64 = -1
    var modalReturn: ?CjguiCandidateModalReturn = None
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
        this.viewportDemandEpoch = requestEpoch
        this.viewportDemandBases = ArrayList<CjguiStaticLayoutViewportBasis>(viewportBases)
        this.packet = CjguiComposableUiPreparedScenePacket(sceneNodes, previousNodes, inputScopes)
    }
}

class CjguiComposableUiStaticLayoutPreparation {
    let attemptId: UInt64 = CjguiComposableUiPreparationIdAllocator.allocate()
    let participant: ?CjguiComposableUiSceneRefreshParticipant
    let frozenRoot: CjguiComposableUiNode
    let previousNativeSceneVersion: Int64
    let declaredVersion: Int64
    let businessOwnerRevision: Int64
    let viewport: InternalRendererViewportResult
    let candidateVersion: Int64
    let backgroundToken: String
    let backgroundScheme: UInt32
    let commands: ArrayList<CjguiComposableUiCommand>
    let requestEpoch: Int64
    let session: UInt64
    let bindingEpoch: UInt64
    let focus: (Int64, Int64, Int64)
    let selection: ?CjguiTextSelectionTicket
    let selectionPaint: ?CjguiInstalledSelectionCompletion
    let candidateSelection: ?CjguiCandidateSelectionDeclaration
    let selectionObservation: ?CjguiSelectionGeometryRequest
    let preparationDependency: ?Int64
    let scrollLayout: ?(Int64, Int64)
    let viewports: ArrayList<CjguiStaticLayoutViewportBasis>
    let measurer: CjguiPreparedStaticTextMeasurer
    var advancedTurn: Int64 = -1
    var layoutNanoseconds: Int64 = -1
    var nativeCallCount: Int64 = 0
    var nativeMeasurementMs: Int64 = 0
    var noProgressSlices: Int64 = 0
    var workingRoot: ?CjguiComposableUiNode = None
    var readyRoot: ?CjguiComposableUiNode = None
    var readyResult: ?CjguiComposableUiLayoutResult = None
    init(participant: ?CjguiComposableUiSceneRefreshParticipant, root: CjguiComposableUiNode,
        previousNativeSceneVersion: Int64, declaredVersion: Int64, businessOwnerRevision: Int64,
        viewport: InternalRendererViewportResult, candidateVersion: Int64,
        backgroundToken: String, backgroundScheme: UInt32, commands: ArrayList<CjguiComposableUiCommand>,
        requestEpoch: Int64, session: UInt64, bindingEpoch: UInt64, focus: (Int64, Int64, Int64),
        selection: ?CjguiTextSelectionTicket, viewports: ArrayList<CjguiStaticLayoutViewportBasis>,
        measurer: CjguiPreparedStaticTextMeasurer,
        selectionPaint!: ?CjguiInstalledSelectionCompletion = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        preparationDependency!: ?Int64 = None, scrollLayout!: ?(Int64, Int64) = None) {
        this.participant = participant
        this.frozenRoot = root
        this.previousNativeSceneVersion = previousNativeSceneVersion
        this.declaredVersion = declaredVersion
        this.businessOwnerRevision = businessOwnerRevision
        this.viewport = viewport
        this.candidateVersion = candidateVersion
        this.backgroundToken = backgroundToken
        this.backgroundScheme = backgroundScheme
        this.commands = commands
        this.requestEpoch = requestEpoch
        this.session = session
        this.bindingEpoch = bindingEpoch
        this.focus = focus
        this.selection = selection
        this.selectionPaint = selectionPaint
        this.candidateSelection = candidateSelection
        this.selectionObservation = selectionObservation
        this.preparationDependency = preparationDependency
        this.scrollLayout = scrollLayout
        this.viewports = viewports
        this.measurer = measurer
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
