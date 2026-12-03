package cjgui

import std.collection.*
import std.env.*
import std.overflow.*
import std.time.*

/// Owns the bounded static-layout attempt and the per-window derived layout
/// cache. The scene transaction promotes or discards the pass after acceptance.
class CjguiWindowLayoutPreparation {
    private let admissionTraceEnabled = getVariable("CJGUI_STATIC_LAYOUT_ADMISSION_TRACE") == Some("1")
    private let admissionRefusals = ArrayList<String>()
    private let reuseTranslatedScrollContent = getVariable("CJGUI_SCROLL_CONTENT_LAYOUT_REUSE") != Some("0")
    private var cache = CjguiComposableUiLayoutReuseCache()
    private var layout: ?CjguiComposableUiStaticLayoutPreparation = None
    private var latestWorkerStarts: Int64 = 0

    func staticLayout(): ?CjguiComposableUiStaticLayoutPreparation { return layout }
    func retainStaticLayout(value: CjguiComposableUiStaticLayoutPreparation): Unit { layout = Some(value) }

    func resetCache(): Unit { cache = CjguiComposableUiLayoutReuseCache() }
    func commitPass(): Unit { cache.commitPass() }
    func discardPass(): Unit { cache.discardPass() }
    func workerStartCount(): Int64 { return latestWorkerStarts }
    func resetWorkerStartCount(): Unit { latestWorkerStarts = 0 }

    func recordPreparedSlice(elapsed: Int64, workerStarts: Int64, attempt: UInt64, pins: UInt64,
        keyBytes: UInt64, report: (Int64, UInt64, UInt64, UInt64) -> Unit): Unit {
        latestWorkerStarts = workerStarts
        report(elapsed, attempt, pins, keyBytes)
    }

    func retire(candidate: CjguiComposableUiStaticLayoutPreparation, budget: ?CjguiOwnerTurnBudget,
        remember!: Bool = false): Unit {
        layout = None
        if (let Some(value) <- budget) { value.releasePreparedOwner(candidate.session) }
        candidate.releaseMeasurements(remember)
    }

    func measureScene(root: CjguiComposableUiNode, viewport: InternalRendererViewportResult,
        version: Int64, measurer: CjguiComposableUiTextMeasurer, registry: CjguiComposableUiIdentityRegistry,
        scrollLayout: ?(Int64, Int64)): CjguiComposableUiLayoutResult {
        return CjguiComposableUiLayoutEngine.layoutWithMetrics(root,
            CjguiComposableUiRect(0, 0, Int64(viewport.width), Int64(viewport.height)), version, measurer,
            reuseCache: cache, commitReusePass: false, identityRegistry: Some(registry),
            scrollLayout: scrollLayout, resourceGeneration: viewport.resourceCompletionVersion,
            reuseTranslatedScrollContent: reuseTranslatedScrollContent)
    }

    private func noteStaticLayoutAdmissionRefusal(reason: String, node: Int64, depth: Int64, nodes: Int64,
        bytes: Int64, basis: CjguiWindowCandidateBasis, turns: CjguiWindowOwnerTurns): Bool {
        if (admissionTraceEnabled && admissionRefusals.size < 16 && !admissionRefusals.contains(reason)) {
            admissionRefusals.add(reason)
            basis.traceStaticLayoutAdmissionRefusal(reason, node, depth, nodes, bytes, turns)
        }
        return false
    }

    func canPrepare(root: CjguiComposableUiNode, instanceToken: Int64, textSession: ?CjguiTextSession,
        basis: CjguiWindowCandidateBasis, turns: CjguiWindowOwnerTurns): Bool {
        if (!basis.staticLayoutMovementIdle()) {
            return noteStaticLayoutAdmissionRefusal("movement", root.nodeId, 0, 0, 0, basis, turns)
        }
        if (let Some(session) <- textSession) {
            if (!session.isBound()) {
                return noteStaticLayoutAdmissionRefusal("text_session_unbound", root.nodeId, 0, 0, 0, basis, turns)
            }
            if (session.hasComposition()) {
                return noteStaticLayoutAdmissionRefusal("composition", root.nodeId, 0, 0, 0, basis, turns)
            }
            if (session.awaitingCalibration()) {
                return noteStaticLayoutAdmissionRefusal("calibration", root.nodeId, 0, 0, 0, basis, turns)
            }
        }
        return staticLayoutTreeAdmitted(root, 0, ArrayList<Int64>([0, 0]), instanceToken, basis, turns)
    }

    // Viewport-bound scroll emits just its first child. Stop at the known
    // lower bound without materializing dynamic rows or measuring text.
    func collectKnownEmittedNodeMinimum(node: CjguiComposableUiNode, depth: Int64, counts: ArrayList<Int64>): Unit {
        counts[0] += 1
        if (counts[0] > 1024 || depth >= 64 || node.isTabsContainer() || node.isSplitView() || node.nodeKind ==
            CJGUI_COMPOSABLE_UI_LAYER_HOST || node.virtualListSource().isSome() ||
            node.variableHeightListSource().isSome() || node.virtualListState().isSome()) {
            return
        }
        let children = node.children()
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
            if (let Some(viewport) <- node.scrollViewport) {
                // An unresolved origin may reject before emitting its content.
                if (viewport.originStageRefusal().size > 0 || viewport.pendingOriginAnchor().isSome()) {
                    return
                }
            }
            if (children.size > 0) {
                collectKnownEmittedNodeMinimum(children[0], depth + 1, counts)
            }
            return
        }
        for (child in children) {
            collectKnownEmittedNodeMinimum(child, depth + 1, counts)
            if (counts[0] > 1024) {
                return
            }
        }
    }

    private func staticLayoutTreeAdmitted(node: CjguiComposableUiNode, depth: Int64, counts: ArrayList<Int64>, instanceToken: Int64,
        basis: CjguiWindowCandidateBasis, turns: CjguiWindowOwnerTurns): Bool {
        counts[0] += 1
        counts[1] += node.value.size + node.label.size + node.semanticId.size + node.textStyleRuns.size * 160
        var reason = ""
        if (depth > 64) {
            reason = "depth"
        } else if (counts[0] > 1024) {
            reason = "nodes"
        } else if (counts[1] > 1048576) {
            reason = "bytes"
        } else if ((node.virtualListSource().isSome() || node.variableHeightListSource().isSome()) &&
            node.virtualListState().isNone()) {
            reason = "source_without_state"
        } else if (node.style.effectGroup.isSome()) {
            reason = "effect_group"
        }
        if (reason.size > 0) {
            return noteStaticLayoutAdmissionRefusal(reason, node.nodeId, depth, counts[0], counts[1], basis, turns)
        }
        if (let Some(viewport) <- node.scrollViewport) {
            if (viewport.ownerWindowToken() != instanceToken &&
                !(viewport.ownerWindowToken() == 0 && CjguiCandidateViewportReservations.matches(
                viewport.viewStateIdentity(), instanceToken))) {
                return noteStaticLayoutAdmissionRefusal("viewport_owner", node.nodeId, depth, counts[0], counts[1], basis, turns)
            }
        }
        for (child in node.children()) {
            if (!staticLayoutTreeAdmitted(child, depth + 1, counts, instanceToken, basis, turns)) {
                return false
            }
        }
        return true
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
    private let measurer: CjguiPreparedStaticTextMeasurer
    private var advancedTurn: Int64 = -1
    private var layoutNanoseconds: Int64 = -1
    private var nativeCallCount: Int64 = 0
    private var nativeMeasurementMs: Int64 = 0
    private var noProgressSlices: Int64 = 0
    private var workingRoot: ?CjguiComposableUiNode = None
    private var readyRoot: ?CjguiComposableUiNode = None
    private var readyResult: ?CjguiComposableUiLayoutResult = None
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
    func totalLayoutNanoseconds(): Int64 { return layoutNanoseconds }
    func totalNativeCallCount(): Int64 { return nativeCallCount }
    func totalNativeMeasurementMs(): Int64 { return nativeMeasurementMs }

    func diagnosticProgress(includeNoProgress: Bool): String {
        let wait = if (includeNoProgress) { "no_progress=${noProgressSlices} " } else { "" }
        return "pins=${measurer.pinCount()} workers=${measurer.workerStartCount()} ${wait}ready=${readyResult.isSome()}"
    }

    func advanceLayout(owner: CjguiWindowLayoutPreparation, budget: CjguiOwnerTurnBudget,
        textMeasurer: CjguiInternalRendererTextMeasurer, identityRegistry: CjguiComposableUiIdentityRegistry,
        viewState: CjguiWindowViewState, admitsAdvance: () -> Bool,
        beginMeasurement: () -> (?MonoTime, UInt64), endMeasurement: (?MonoTime, UInt64) -> Int64,
        newTiming: (Int64, UInt64, UInt64, UInt64) -> Unit): Bool {
        if (this.readyResult.isNone()) {
            // The private TextKit worker owns only copied candidate data.
            // Poll it before cloning so a slow paragraph never repeats
            // the whole owner traversal on every frame.
            if (!this.measurer.pollPendingMultiline()) { return false }
            let allowance = budget.remainingMicroseconds()
            // A natural 17.167ms turn combined 5.329ms build with a
            // 4.071ms hot traversal and real diagnostics/main-queue work.
            // The frozen root survives this boundary; no build or user
            // intent is repeated, and all later slices keep the same turn.
            if (!admitsAdvance()) { return false }
            let pinsBefore = this.measurer.pinCount()
            let (layoutStarted, layoutSpan) = beginMeasurement()
            textMeasurer.beginMeasurementPass()
            var yielded = false
            var waitingForWorker = false
            var workerAtCapacity = false
            try {
                // No application callback, dynamic identity or shared
                // virtual state is present in this conservatively admitted
                // tree. Only the successful final clone becomes registry root.
                // This candidate owns every mutable derivative. Keep its
                // frozen working tree through measurement yields rather
                // than cloning and discarding it on every cold miss.
                if (this.workingRoot.isNone()) {
                    this.workingRoot = Some(this.frozenRoot.cloneForWindowCandidate(preservePreparedLayout: true))
                }
                let root = this.workingRoot.getOrThrow()
                let result = owner.measureScene(root, this.viewport, this.candidateVersion,
                    this.measurer, identityRegistry, this.scrollLayout)
                this.readyRoot = Some(root)
                this.readyResult = Some(result)
                viewState.stageLayoutFacts(result.viewports, result.splitTracks)
            } catch (_: CjguiLayoutMeasurementNeedBudget) {
                yielded = true
            } catch (pending: CjguiLayoutMeasurementNeedWorker) {
                yielded = true
                waitingForWorker = true
                workerAtCapacity = pending.capacity
            } finally {
                let elapsed = endMeasurement(layoutStarted, layoutSpan)
                if (elapsed >= 0) {
                    this.layoutNanoseconds = if (this.layoutNanoseconds < 0) { elapsed }
                        else { this.layoutNanoseconds.saturatingAdd(elapsed) }
                }
                this.nativeCallCount += textMeasurer.measurementPassNativeCallCount()
                this.nativeMeasurementMs += textMeasurer.measurementPassNativeElapsedMs()
                owner.recordPreparedSlice(this.layoutNanoseconds, this.measurer.workerStartCount(), this.attemptId,
                    UInt64(this.measurer.pinCount()), UInt64(this.measurer.retainedKeyBytes()), newTiming)
            }
            if (yielded) {
                if (!waitingForWorker) { budget.needsReadyContinuation() }
                if (waitingForWorker && !workerAtCapacity) {
                    this.noProgressSlices = 0
                } else if (allowance >= 12000 && this.measurer.pinCount() == pinsBefore) {
                    this.noProgressSlices += 1
                } else { this.noProgressSlices = 0 }
                if (this.noProgressSlices >= 3) {
                    throw CjguiLayoutPreparationFailure("layout_hot_prefix_budget")
                }
                return false
            }
        }
        return true
    }

    func claimTurn(budget: CjguiOwnerTurnBudget, servicingSharedWaitTail: Bool): Bool {
        if (!budget.isActive() || (advancedTurn == budget.turnIdentity() && !servicingSharedWaitTail)) { return false }
        advancedTurn = budget.turnIdentity()
        return true
    }

    func readyLayout(): (CjguiComposableUiNode, CjguiComposableUiLayoutResult) {
        return (readyRoot.getOrThrow(), readyResult.getOrThrow())
    }

    func releaseMeasurements(remember: Bool): Unit {
        if (remember) { measurer.rememberCompletedLayoutMeasurements() }
        measurer.release()
    }
}
