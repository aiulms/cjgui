package cjgui

import std.collection.*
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

class CjguiComposableUiPreparedScenePacket {
    let sceneNodes: ArrayList<CjguiComposableUiLayoutNode>
    let previousNodes: ArrayList<CjguiComposableUiLayoutNode>
    let nodes = ArrayList<CjguiComposableUiPreparedNodePacket>()
    let inputScopes: CjguiComposableUiNativeInputScopeTable
    let previousInputScopes = CjguiComposableUiNativeInputScopeTable()
    let runSources = ArrayList<CjguiComposableUiNode>()
    let runDeclarations = ArrayList<CjguiComposableUiPreparedRunDeclaration>()
    let runsByNodeId = HashMap<Int64, String>()
    var packetCursor: Int64 = 0
    var nativeCursor: Int64 = 0
    var imageCursor: Int64 = 0
    var previousScopeCursor: Int64 = 0
    var runSourcesInitialized: Bool = false
    var nativeBegun: Bool = false
    var nativePreludeCursor: Int64 = 0
    var forceFullCursor: Int64 = -1
    var narrowNextMixedPacket: Bool = false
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
    var hasImageNodes: Bool = false
    var syncFallback: Bool = false
    var unsupportedReason: String = "none"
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

class CjguiComposableUiPendingPresentTransaction {
    /// 提交类型：0 = 完整刷新投影；1 = 交互投影。
    /// 交互投影没有 participant/identity/layout 候选，因此不得调用完整刷新的
    /// 回滚链，也只做自己的收尾（Astra：交互投影走自己的收尾）。
    let kind: Int64
    /// 本地单调递增的提交尝试编号（每窗口唯一在途事务的护栏）。
    let attemptId: Int64
    /// native 侧票据编号；0 表示 native 声称 PENDING 却没给票据（协议缺口）。
    let ticketId: UInt64
    /// 发起本次提交时的刷新请求代际。结算只消费它，不消费更新值。
    let consumedRequestEpoch: Int64
    /// 本次提交要晋升的场景（两类提交都有）。
    let paintScene: CjguiComposableUiScene
    // ---- kind = 0（完整刷新）专用 ----
    let root: ?CjguiComposableUiNode
    let previouslySubmittedScene: ?CjguiComposableUiScene
    let participant: ?CjguiComposableUiSceneRefreshParticipant
    let candidateCommands: ?ArrayList<CjguiComposableUiCommand>
    let candidateDataTransferBindings: ?ArrayList<CjguiComposableUiDataTransferBinding>
    let declaredVersion: Int64
    let candidateBusinessOwnerRevision: Int64
    let viewportResizeVersion: UInt64
    let viewportResourceCompletionVersion: UInt64
    // The window-scoped background request frozen with this scene candidate.
    // A later generated submission cannot change a pending transaction.
    let windowBackgroundToken: String
    let windowBackgroundColorScheme: UInt32
    // ---- kind = 1（交互投影）专用 ----
    let interactionDataTransferBindings: ?ArrayList<CjguiComposableUiDataTransferBinding>
    let selectionTransfer: ?CjguiCandidateSelectionTransfer
    let candidateSelection: ?CjguiCandidateSelectionDeclaration
    let selectionObservation: ?CjguiSelectionGeometryRequest
    let residentSource: ?CjguiResidentInstalledSelectionSource
    let modalReturn: ?CjguiCandidateModalReturn
    /// 是否已结算。结算只发生一次；重复查询不得再次 commit/rollback。
    var settled: Bool = false
    // ---- A1：native 终态、核心收尾、ACK 完成三者分开 ----
    // settled 只表示 native 终态已观察（Accepted/Rejected），不再改判；
    // acceptanceStarted 表示核心收尾已进入过一次——一旦为真绝不再进入同一
    // 回调（防止重复 participant/focus 调用）；
    // coreSettled 表示核心收尾完整成功；ackCompleted 只表示原票 ACK 完成
    // （协议层了结），不得当成核心收尾成功；settlementFault 是核心未完整
    // 收尾时的命名原因（进入不可回滚的终止收敛路径）。
    var acceptanceStarted: Bool = false
    var coreSettled: Bool = false
    var ackCompleted: Bool = false
    var settlementFault: String = ""

    init(kind: Int64, attemptId: Int64, ticketId: UInt64, consumedRequestEpoch: Int64,
        paintScene: CjguiComposableUiScene, root!: ?CjguiComposableUiNode = None,
        previouslySubmittedScene!: ?CjguiComposableUiScene = None,
        participant!: ?CjguiComposableUiSceneRefreshParticipant = None,
        candidateCommands!: ?ArrayList<CjguiComposableUiCommand> = None,
        candidateDataTransferBindings!: ?ArrayList<CjguiComposableUiDataTransferBinding> = None,
        declaredVersion!: Int64 = 0, candidateBusinessOwnerRevision!: Int64 = -1,
        viewportResizeVersion!: UInt64 = 0u64,
        viewportResourceCompletionVersion!: UInt64 = 0u64,
        windowBackgroundToken!: String = CjguiWindowBackgroundPolicy.OPAQUE,
        windowBackgroundColorScheme!: UInt32 = 2u32,
        interactionDataTransferBindings!: ?ArrayList<CjguiComposableUiDataTransferBinding> = None,
        selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        residentSource!: ?CjguiResidentInstalledSelectionSource = None,
        modalReturn!: ?CjguiCandidateModalReturn = None) {
        this.kind = kind
        this.attemptId = attemptId
        this.ticketId = ticketId
        this.consumedRequestEpoch = consumedRequestEpoch
        this.paintScene = paintScene
        this.root = root
        this.previouslySubmittedScene = previouslySubmittedScene
        this.participant = participant
        this.candidateCommands = candidateCommands
        this.candidateDataTransferBindings = candidateDataTransferBindings
        this.declaredVersion = declaredVersion
        this.candidateBusinessOwnerRevision = candidateBusinessOwnerRevision
        this.viewportResizeVersion = viewportResizeVersion
        this.viewportResourceCompletionVersion = viewportResourceCompletionVersion
        this.windowBackgroundToken = windowBackgroundToken
        this.windowBackgroundColorScheme = windowBackgroundColorScheme
        this.interactionDataTransferBindings = interactionDataTransferBindings
        this.selectionTransfer = selectionTransfer
        this.candidateSelection = candidateSelection
        this.selectionObservation = selectionObservation
        this.residentSource = residentSource
        this.modalReturn = modalReturn
    }
}
