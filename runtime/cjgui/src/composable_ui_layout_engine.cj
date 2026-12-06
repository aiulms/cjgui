package cjgui

import std.collection.*
import std.time.*
import std.overflow.*

/// Read-only work observed while resolving one component tree. These counters
/// describe derived calculation only; they are never stored in a component,
/// renderer scene, or application domain.
public class CjguiComposableUiLayoutMetrics {
    public let measurementRequestCount: Int64
    public let measurerCallCount: Int64
    public let measurementReuseHitCount: Int64
    public let recursiveNodeLayoutCount: Int64
    public let verticalContainerSolveCount: Int64
    public let horizontalContainerSolveCount: Int64
    public let layerHostSolveCount: Int64
    public let scrollAreaSolveCount: Int64
    /// A cross-pass region hit replays immutable resolved layout nodes. It
    /// never means the controller skipped building its current value tree.
    public let subtreeReuseHitCount: Int64
    public let subtreeReuseMissCount: Int64
    /// Signature traversal is reported separately from solver recursion so a
    /// cache hit cannot be presented as no Cangjie work at all.
    public let subtreeReuseRevalidationNodeCount: Int64
    public let subtreeReuseReplayedNodeCount: Int64
    public let subtreeReuseEntryCount: Int64
    /// All retained values are scalar layout output. These counts include
    /// copied node/string payload estimates rather than only signature text.
    public let subtreeReuseRetainedNodeCount: Int64
    public let subtreeReuseRetainedStringBytes: Int64
    public let subtreeReuseRetainedBytes: Int64
    /// Pending candidates are never accepted state. They are exposed only so
    /// test/report paths can prove the same bounds apply before commit.
    public let subtreeReusePendingNodeCount: Int64
    public let subtreeReusePendingStringBytes: Int64
    public let subtreeReusePendingBytes: Int64
    public let subtreeReuseBudgetSkipCount: Int64
    public init(
        measurementRequestCount: Int64,
        measurerCallCount: Int64,
        measurementReuseHitCount: Int64,
        recursiveNodeLayoutCount: Int64,
        verticalContainerSolveCount: Int64,
        horizontalContainerSolveCount: Int64,
        layerHostSolveCount: Int64,
        scrollAreaSolveCount: Int64,
        subtreeReuseHitCount!: Int64 = 0,
        subtreeReuseMissCount!: Int64 = 0,
        subtreeReuseRevalidationNodeCount!: Int64 = 0,
        subtreeReuseReplayedNodeCount!: Int64 = 0,
        subtreeReuseEntryCount!: Int64 = 0,
        subtreeReuseRetainedNodeCount!: Int64 = 0,
        subtreeReuseRetainedStringBytes!: Int64 = 0,
        subtreeReuseRetainedBytes!: Int64 = 0,
        subtreeReusePendingNodeCount!: Int64 = 0,
        subtreeReusePendingStringBytes!: Int64 = 0,
        subtreeReusePendingBytes!: Int64 = 0,
        subtreeReuseBudgetSkipCount!: Int64 = 0
    ) {
        this.measurementRequestCount = measurementRequestCount
        this.measurerCallCount = measurerCallCount
        this.measurementReuseHitCount = measurementReuseHitCount
        this.recursiveNodeLayoutCount = recursiveNodeLayoutCount
        this.verticalContainerSolveCount = verticalContainerSolveCount
        this.horizontalContainerSolveCount = horizontalContainerSolveCount
        this.layerHostSolveCount = layerHostSolveCount
        this.scrollAreaSolveCount = scrollAreaSolveCount
        this.subtreeReuseHitCount = subtreeReuseHitCount
        this.subtreeReuseMissCount = subtreeReuseMissCount
        this.subtreeReuseRevalidationNodeCount = subtreeReuseRevalidationNodeCount
        this.subtreeReuseReplayedNodeCount = subtreeReuseReplayedNodeCount
        this.subtreeReuseEntryCount = subtreeReuseEntryCount
        this.subtreeReuseRetainedNodeCount = subtreeReuseRetainedNodeCount
        this.subtreeReuseRetainedStringBytes = subtreeReuseRetainedStringBytes
        this.subtreeReuseRetainedBytes = subtreeReuseRetainedBytes
        this.subtreeReusePendingNodeCount = subtreeReusePendingNodeCount
        this.subtreeReusePendingStringBytes = subtreeReusePendingStringBytes
        this.subtreeReusePendingBytes = subtreeReusePendingBytes
        this.subtreeReuseBudgetSkipCount = subtreeReuseBudgetSkipCount
    }
}

/// Experimental diagnostic result. Normal application paths continue to use
/// `layout` and retain only the returned canonical scene.
public class CjguiComposableUiLayoutResult {
    public let scene: CjguiComposableUiScene
    public let metrics: CjguiComposableUiLayoutMetrics
    /// The public scroll viewports this solve STAGED candidate facts for. The
    /// window promotes them with the scene it accepts and discards them when it
    /// rejects the candidate, so no caller has to remember a rollback.
    public let viewports: ArrayList<CjguiComposableUiScrollViewport>
    /// The public split instances this solve STAGED candidate track facts for,
    /// promoted and discarded with the same scene as `viewports`.
    public let splitTracks: ArrayList<CjguiComposableUiSplitTrackFact>
    public init(scene: CjguiComposableUiScene, metrics: CjguiComposableUiLayoutMetrics,
        viewports!: ArrayList<CjguiComposableUiScrollViewport> = ArrayList<CjguiComposableUiScrollViewport>(),
        splitTracks!: ArrayList<CjguiComposableUiSplitTrackFact> = ArrayList<CjguiComposableUiSplitTrackFact>()) {
        this.scene = scene
        this.metrics = metrics
        this.viewports = viewports
        this.splitTracks = splitTracks
    }
}

/// One measured horizontal wrap plan. It is a transient layout calculation,
/// not a second node tree or persistent state: natural height and placement
/// each call the same wrapPlan algorithm with the same inputs, producing
/// equivalent runs; the plan itself is not cached or shared across passes.
private class CjguiComposableUiWrapPlan {
    let childWidths: ArrayList<Int64>
    let childHeights: ArrayList<Int64>
    let rowStarts: ArrayList<Int64>
    let rowHeights: ArrayList<Int64>
    let totalHeight: Int64

    init(childWidths: ArrayList<Int64>, childHeights: ArrayList<Int64>, rowStarts: ArrayList<Int64>,
        rowHeights: ArrayList<Int64>, totalHeight: Int64) {
        this.childWidths = childWidths
        this.childHeights = childHeights
        this.rowStarts = rowStarts
        this.rowHeights = rowHeights
        this.totalHeight = totalHeight
    }
}

/// One declaration-validation receipt for a frozen static working tree.
/// A static attempt clones exactly one working root and may re-enter the same
/// engine across measurement yields; the receipt lets that private attempt
/// skip the second full declaration walk. Public and dynamic entries pass no
/// receipt and therefore validate every time. The original error string is
/// retained, so a refused tree keeps refusing identically.
class CjguiComposableUiLayoutDeclarationCheck {
    let workingRoot: CjguiComposableUiNode
    var completed: Bool = false
    var issue: String = ""
    var validationCount: Int64 = 0
    init(workingRoot: CjguiComposableUiNode) { this.workingRoot = workingRoot }
}

public class CjguiComposableUiLayoutEngine {
    // Validate declarations recursively before cached layout or virtual-list
    // materialization can hide them. Text shaping admission also keeps one
    // value within the native total and unbroken-paragraph work budgets.
    private static func layoutDeclarationIssue(node: CjguiComposableUiNode): String {
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA && node.children().size > 1) {
            return "scroll_area_requires_at_most_one_child"
        }
        if (let Some(issue) <- cjguiOrdinaryTextRunsRejection(node.value, node.textStyleRuns)) { return issue }
        let kind = node.nodeKind
        if (kind == CJGUI_COMPOSABLE_UI_TEXT || kind == CJGUI_COMPOSABLE_UI_BUTTON ||
            kind == CJGUI_COMPOSABLE_UI_TAB_TITLE || kind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
            kind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT || kind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
            kind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT) {
            if (Int64(node.value.size) > 262144) {
                return "text_layout_budget_exceeded"
            }
            let bytes = node.value.toArray()
            if (Int64(bytes.size) > 262144) {
                return "text_layout_budget_exceeded"
            }
            var paragraphBytes: Int64 = 0
            for (value in bytes) {
                if (value == 0x0A || value == 0x0D) {
                    paragraphBytes = 0
                } else {
                    paragraphBytes += 1
                    if (paragraphBytes > 131072) {
                        return "text_layout_budget_exceeded"
                    }
                }
            }
        }
        for (child in node.children()) {
            let issue = layoutDeclarationIssue(child)
            if (issue.size > 0) {
                return issue
            }
        }
        return ""
    }

    private static func scrollOriginTextStyleMatches(left: CjguiComposableUiLayoutNode,
        right: CjguiComposableUiLayoutNode): Bool {
        let a = left.declaredStyle
        let b = right.declaredStyle
        if (a.fontSize != b.fontSize || a.fontWeight != b.fontWeight || a.fontFamily != b.fontFamily ||
            a.textMaxLines != b.textMaxLines || a.textOverflow != b.textOverflow ||
            a.letterSpacing != b.letterSpacing || a.lineHeight != b.lineHeight ||
            a.padding != b.padding || a.fixedWidth != b.fixedWidth || a.fixedHeight != b.fixedHeight ||
            a.minWidth != b.minWidth || a.maxWidth != b.maxWidth || a.idealWidth != b.idealWidth ||
            a.minHeight != b.minHeight || a.maxHeight != b.maxHeight || a.idealHeight != b.idealHeight ||
            a.alignX != b.alignX || a.alignY != b.alignY || a.contentAlignX != b.contentAlignX ||
            a.contentAlignY != b.contentAlignY || a.offsetX != b.offsetX || a.offsetY != b.offsetY ||
            a.translateX != b.translateX || a.translateY != b.translateY ||
            a.scaleX != b.scaleX || a.scaleY != b.scaleY) {
            return false
        }
        // Selection backgrounds are transient paint-only decorations. Ignore
        // them while keeping every ordinary run attribute in the shaping
        // compatibility check (including inline-code backgrounds).
        var leftIndex: Int64 = 0
        var rightIndex: Int64 = 0
        while (true) {
            while (leftIndex < left.textStyleRuns.size &&
                left.textStyleRuns[leftIndex].isSelectionBackground()) {
                leftIndex += 1
            }
            while (rightIndex < right.textStyleRuns.size &&
                right.textStyleRuns[rightIndex].isSelectionBackground()) {
                rightIndex += 1
            }
            if (leftIndex >= left.textStyleRuns.size || rightIndex >= right.textStyleRuns.size) {
                return leftIndex >= left.textStyleRuns.size && rightIndex >= right.textStyleRuns.size
            }
            let x = left.textStyleRuns[leftIndex]
            let y = right.textStyleRuns[rightIndex]
            if (x.start != y.start || x.end != y.end || x.fontSize != y.fontSize ||
                x.fontWeight != y.fontWeight || x.fontFamily != y.fontFamily || x.red != y.red ||
                x.green != y.green || x.blue != y.blue || x.alpha != y.alpha ||
                x.hasBackground != y.hasBackground || x.backgroundRed != y.backgroundRed ||
                x.backgroundGreen != y.backgroundGreen || x.backgroundBlue != y.backgroundBlue ||
                x.backgroundAlpha != y.backgroundAlpha) {
                return false
            }
            leftIndex += 1
            rightIndex += 1
        }
        return false
    }

    private static func translateScrollCandidate(nodes: ArrayList<CjguiComposableUiLayoutNode>, deltaY: Int64,
        fixedClipCount: Int64): Unit {
        if (deltaY == 0) {
            return
        }
        var index: Int64 = 0
        while (index < nodes.size) {
            let old = nodes[index]
            let constraints = old.clipConstraints()
            var constraintIndex = fixedClipCount
            while (constraintIndex < constraints.size) {
                let constraint = constraints[constraintIndex]
                constraints[constraintIndex] = CjguiComposableUiClipConstraint(
                    CjguiComposableUiRect(constraint.rect.x, constraint.rect.y + deltaY,
                        constraint.rect.width, constraint.rect.height), cornerRadius: constraint.cornerRadius,
                    ownerIdentity: constraint.ownerIdentity)
                constraintIndex += 1
            }
            nodes[index] = old.withResolvedGeometry(
                CjguiComposableUiRect(old.bounds.x, old.bounds.y + deltaY, old.bounds.width, old.bounds.height),
                constraints)
            index += 1
        }
    }

    public static func layout(root: CjguiComposableUiNode, viewport: CjguiComposableUiRect, version: Int64): CjguiComposableUiScene {
        return layoutWithMetrics(root, viewport, version, CjguiComposableUiFallbackTextMeasurer()).scene
    }
    public static func layout(root: CjguiComposableUiNode, viewport: CjguiComposableUiRect, version: Int64,
        measurer: CjguiComposableUiTextMeasurer, reuseCache!: ?CjguiComposableUiLayoutReuseCache = None,
        commitReusePass!: Bool = true): CjguiComposableUiScene {
        return layoutWithMetrics(root, viewport, version, measurer, reuseCache: reuseCache,
            commitReusePass: commitReusePass).scene
    }
    /// Runs the canonical solver and returns ephemeral cost counters. Passing
    /// `reuseMeasurements: false` provides a cache-free reference for tests;
    /// it is not a second production scene or state owner.
    public static func layoutWithMetrics(root: CjguiComposableUiNode, viewport: CjguiComposableUiRect, version: Int64,
        measurer: CjguiComposableUiTextMeasurer, reuseMeasurements!: Bool = true,
        reuseCache!: ?CjguiComposableUiLayoutReuseCache = None, commitReusePass!: Bool = true,
        identityRegistry!: ?CjguiComposableUiIdentityRegistry = None,
        scrollLayout!: ?(Int64, Int64) = None, resourceGeneration!: UInt64 = 0u64,
        reuseTranslatedScrollContent!: Bool = true): CjguiComposableUiLayoutResult {
        return layoutWithMetricsInternal(root, viewport, version, measurer, reuseMeasurements: reuseMeasurements,
            reuseCache: reuseCache, commitReusePass: commitReusePass, identityRegistry: identityRegistry,
            scrollLayout: scrollLayout, resourceGeneration: resourceGeneration,
            reuseTranslatedScrollContent: reuseTranslatedScrollContent, declarationCheck: None)
    }
    /// Internal entry for one frozen static attempt. A receipt is only supplied
    /// by the attempt that owns the exact working root; everything else passes
    /// `None` and receives the ordinary full declaration walk.
    static func layoutWithMetricsInternal(root: CjguiComposableUiNode, viewport: CjguiComposableUiRect, version: Int64,
        measurer: CjguiComposableUiTextMeasurer, reuseMeasurements!: Bool = true,
        reuseCache!: ?CjguiComposableUiLayoutReuseCache = None, commitReusePass!: Bool = true,
        identityRegistry!: ?CjguiComposableUiIdentityRegistry = None,
        scrollLayout!: ?(Int64, Int64) = None, resourceGeneration!: UInt64 = 0u64,
        reuseTranslatedScrollContent!: Bool = true,
        declarationCheck!: ?CjguiComposableUiLayoutDeclarationCheck = None): CjguiComposableUiLayoutResult {
        let nodes = ArrayList<CjguiComposableUiLayoutNode>()
        let work = CjguiComposableUiLayoutWorkCounter()
        work.scrollLayout = scrollLayout
        work.resourceGeneration = resourceGeneration
        work.reuseTranslatedScrollContent = reuseTranslatedScrollContent
        let layoutMeasurer = CjguiComposableUiLayoutMeasurer(measurer, reuseMeasurements: reuseMeasurements)
        let declarationIssue = if (let Some(check) <- declarationCheck && refEq(check.workingRoot, root)) {
            if (!check.completed) {
                check.issue = layoutDeclarationIssue(root)
                check.validationCount += 1
                check.completed = true
            }
            check.issue
        } else {
            layoutDeclarationIssue(root)
        }
        if (declarationIssue.size > 0) {
            let refused = CjguiComposableUiScene(version, viewport, nodes, valid: false,
                layoutError: declarationIssue)
            return CjguiComposableUiLayoutResult(refused, layoutMeasurer.metrics(work, reuseCache: reuseCache),
                viewports: work.stagedViewports, splitTracks: work.stagedSplitTracks)
        }
        if (let Some(cache) <- reuseCache) {
            cache.beginPass()
        }
        // A scoped composite is intentionally resolved by the per-window
        // candidate registry, never by traversal order in the layout solver.
        // Direct callers retain the explicit boundary for user-scoped trees.
        // Framework-only slider paint in a manual tree can use a local registry.
        let solverIdentities = if (identityRegistry.isSome()) { identityRegistry }
            else { cjguiStandaloneSliderRegistry(root) }
        let initialClipConstraints = ArrayList<CjguiComposableUiClipConstraint>(
            [CjguiComposableUiClipConstraint(viewport)])
        try {
        layoutNode(root, viewport, initialClipConstraints, nodes, layoutMeasurer, "", work, reuseCache: reuseCache,
            reuseDepth: 0, identityRegistry: solverIdentities)
        let unresolvedIdentityIssue = if (work.dynamicIdentityIssue.size > 0) {
            work.dynamicIdentityIssue
        } else {
            firstUnresolvedScopedIdentity(root)
        }
        var diagnostic = ""
        var error = if (unresolvedIdentityIssue.size > 0) {
            unresolvedIdentityIssue
        } else if (layoutMeasurer.styledIssue().size > 0) {
            layoutMeasurer.styledIssue()
        } else if (work.layoutIssue.size > 0) {
            work.layoutIssue
        } else {
            diagnostic = firstDuplicateNodeIdDiagnostic(nodes)
            if (diagnostic.isEmpty()) { "" } else { "duplicate_node_id" }
        }
        if (error.size == 0 && work.clipConstraintCapacityExceeded) {
            error = "clip_constraint_capacity"
            diagnostic = work.clipCapacityDiagnostic
        }
        if (let Some(cache) <- reuseCache) {
            if (error.size == 0) {
                if (commitReusePass) {
                    cache.commitPass()
                }
            } else {
                cache.discardPass()
            }
        }
        let scene = CjguiComposableUiScene(version, viewport, nodes, valid: error.size == 0, layoutError: error,
            layoutDiagnostic: diagnostic)
        return CjguiComposableUiLayoutResult(scene, layoutMeasurer.metrics(work, reuseCache: reuseCache),
            viewports: work.stagedViewports, splitTracks: work.stagedSplitTracks)
        } catch (failure: Exception) {
            // The engine, not the outer window, owns touched facts until a
            // complete result is returned. Static preparation can unwind at
            // any real measurement without leaving half-solved extents live.
            for (touched in work.stagedViewports) { touched.discardStagedExtents() }
            if (let Some(cache) <- reuseCache) { cache.discardPass() }
            throw failure
        }
    }

    /// Entry point for one subtree solve. A declared offset translates the
    /// rect the parent assigned before anything else happens, so the emitted
    /// bounds, the children flowing from `inner`, hit testing and clipping all
    /// observe one displacement, while siblings (positioned by the parent from
    /// measured sizes) are not reflowed.
    private static func layoutNode(node: CjguiComposableUiNode, bounds: CjguiComposableUiRect,
        parentClipConstraints: ArrayList<CjguiComposableUiClipConstraint>,
        output: ArrayList<CjguiComposableUiLayoutNode>, measurer: CjguiComposableUiTextMeasurer,
        inheritedInputScope: String, work: CjguiComposableUiLayoutWorkCounter,
        reuseCache!: ?CjguiComposableUiLayoutReuseCache = None, reuseDepth!: Int64 = 0,
        identityRegistry!: ?CjguiComposableUiIdentityRegistry = None): Unit {
        let style = node.style
        if (style.offsetX != 0 || style.offsetY != 0) {
            layoutNodeResolved(node,
                CjguiComposableUiRect(bounds.x + style.offsetX, bounds.y + style.offsetY, bounds.width,
                    bounds.height),
                parentClipConstraints, output, measurer, inheritedInputScope, work, reuseCache: reuseCache,
                reuseDepth: reuseDepth, identityRegistry: identityRegistry)
            return
        }
        layoutNodeResolved(node, bounds, parentClipConstraints, output, measurer, inheritedInputScope, work,
            reuseCache: reuseCache, reuseDepth: reuseDepth, identityRegistry: identityRegistry)
    }

    private static func layoutNodeResolved(node: CjguiComposableUiNode, bounds: CjguiComposableUiRect,
        parentClipConstraints: ArrayList<CjguiComposableUiClipConstraint>,
        output: ArrayList<CjguiComposableUiLayoutNode>, measurer: CjguiComposableUiTextMeasurer,
        inheritedInputScope: String, work: CjguiComposableUiLayoutWorkCounter,
        reuseCache!: ?CjguiComposableUiLayoutReuseCache = None, reuseDepth!: Int64 = 0,
        identityRegistry!: ?CjguiComposableUiIdentityRegistry = None): Unit {
        if (let Some(pacer) <- (measurer as CjguiComposableUiLayoutPacer)) { pacer.checkpointLayoutSlice() }
        if (let Some(inputs) <- node.preparedLayoutInputs && let Some(cursor) <- inputs.staticCursor()) {
            cursor.notePlacementAttempt()
        }
        let subtreeStartIndex = output.size
        work.recursiveNodeLayoutCount += 1
        let nodeClip = clipConstraintBounds(parentClipConstraints).intersect(bounds)
        let inputScope = if (node.layerId().size > 0) {
            node.layerId()
        } else if (node.explicitInputScopeId().size > 0) {
            node.explicitInputScopeId()
        } else {
            inheritedInputScope
        }
        let newestClipRadius = if (parentClipConstraints.size > 0) {
            parentClipConstraints[parentClipConstraints.size - 1].cornerRadius
        } else {
            0
        }
        output.add(
            CjguiComposableUiLayoutNode(node, bounds, nodeClip, inputScopeId: inputScope,
                clipCornerRadius: newestClipRadius, clipConstraints: parentClipConstraints))
        let padding = node.style.padding
        let inner = CjguiComposableUiRect(bounds.x + padding, bounds.y + padding, bounds.width - padding * 2,
            bounds.height - padding * 2)
        let clipsChildren = node.style.clipsContent || node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA
        let childClipConstraints = ArrayList<CjguiComposableUiClipConstraint>(parentClipConstraints)
        if (clipsChildren) {
            let interior = node.style.cornerRadius - padding
            let radius = if (interior < 0) {
                0
            } else {
                interior
            }
            // A clip whose rectangle and radius repeat the effective ancestor clip
            // changes neither paint nor hit testing. Skipping it keeps deeply
            // nested scroll areas (page scroll > inner scroll > collection rows)
            // inside the wire's fixed clip capacity instead of failing the scene
            // with clip_constraint_capacity. Any real (smaller or rounded) clip is
            // still appended, so the capacity gate still refuses genuine overflow.
            let redundant = if (childClipConstraints.size > 0) {
                let last = childClipConstraints[childClipConstraints.size - 1]
                last.rect.x == inner.x && last.rect.y == inner.y && last.rect.width == inner.width &&
                    last.rect.height == inner.height && last.cornerRadius == radius
            } else {
                false
            }
            if (!redundant) {
                if (childClipConstraints.size >= CJGUI_COMPOSABLE_UI_MAX_CLIP_CONSTRAINTS) {
                    work.clipConstraintCapacityExceeded = true
                    if (work.clipCapacityDiagnostic.isEmpty()) {
                        var chain = ""
                        for (constraint in childClipConstraints) {
                            if (chain.size > 0) { chain += " > " }
                            chain += constraint.ownerIdentity
                        }
                        work.clipCapacityDiagnostic = "node=${node.semanticId};depth=" +
                            "${childClipConstraints.size + 1};limit=${CJGUI_COMPOSABLE_UI_MAX_CLIP_CONSTRAINTS};chain=" +
                            (if (chain.size > 0) { "${chain} > " } else { "" }) + node.semanticId
                    }
                } else {
                    childClipConstraints.add(
                        CjguiComposableUiClipConstraint(inner, cornerRadius: radius,
                            ownerIdentity: CjguiComposableUiLayoutNode.identityKeyFor(node)))
                }
            }
        }
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_LAYER_HOST) {
            layoutLayerHost(node, bounds, childClipConstraints, output, measurer, work, reuseCache, reuseDepth,
                identityRegistry)
            finishSubtreeNode(output, subtreeStartIndex)
            return
        }
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
            // A virtual-list source may have built this node after the initial
            // declaration walk. Refuse before materialization can replace its
            // children and conceal an invalid multi-content declaration.
            if (node.children().size > 1) {
                work.layoutIssue = "scroll_area_requires_at_most_one_child"
                finishSubtreeNode(output, subtreeStartIndex)
                return
            }
            work.scrollAreaSolveCount += 1
            materializeVirtualList(node, inner, measurer, work, identityRegistry)
            if (work.dynamicIdentityIssue.size > 0) {
                finishSubtreeNode(output, subtreeStartIndex)
                return
            }
        }
        let children = node.children()
        let layoutIssue = node.layoutIssue()
        if (layoutIssue.size > 0) {
            work.layoutIssue = layoutIssue
            finishSubtreeNode(output, subtreeStartIndex)
            return
        }
        let layoutMode = node.layoutMode()
        if (layoutMode != CJGUI_COMPOSABLE_UI_LAYOUT_NORMAL && layoutMode != CJGUI_COMPOSABLE_UI_LAYOUT_ADAPTIVE_ROW) {
            if (layoutMode == CJGUI_COMPOSABLE_UI_LAYOUT_STACK) {
                layoutStack(children, inner, childClipConstraints, output, measurer, inputScope, work, reuseCache,
                    reuseDepth, identityRegistry)
            } else if (layoutMode == CJGUI_COMPOSABLE_UI_LAYOUT_WRAP) {
                layoutWrap(node, children, inner, childClipConstraints, output, measurer, inputScope, work, reuseCache,
                    reuseDepth, identityRegistry)
            } else if (layoutMode == CJGUI_COMPOSABLE_UI_LAYOUT_ASPECT_RATIO) {
                layoutAspectRatio(node, children, inner, childClipConstraints, output, measurer, inputScope, work,
                    reuseCache, reuseDepth, identityRegistry)
            }
            finishSubtreeNode(output, subtreeStartIndex)
            return
        }
        if (children.size == 0) {
            if (node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
                // An empty scroll area is a real viewport with no content: zero
                // content and zero offset, but its own geometry is preserved
                // instead of leaving a stale extent from an earlier solve.
                if (let Some(viewport) <- node.scrollViewport) {
                    if (viewport.originStageRefusal().size > 0 || viewport.pendingOriginAnchor().isSome()) {
                        work.dynamicIdentityIssue = if (viewport.originStageRefusal().size > 0) {
                            viewport.originStageRefusal()
                        } else { "scroll_origin_anchor_target_missing" }
                        finishSubtreeNode(output, subtreeStartIndex)
                        return
                    }
                    let origin = viewport.layoutOriginOffset()
                    viewport.stageResolvedOrigin(origin)
                    viewport.stageExtents(origin, inner.height, origin)
                    CjguiComposableUiLayoutEngine.recordStagedViewport(work, viewport)
                }
            }
            finishSubtreeNode(output, subtreeStartIndex)
            return
        }
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
            let content = children[0]
            var translatedSignature: ?CjguiComposableUiLayoutReuseSignature = None
            var translatedNodes: ?ArrayList<CjguiComposableUiLayoutNode> = None
            let measureStart: ?MonoTime = if (cjguiScrollContentLayoutTrace) { Some(MonoTime.now()) } else { None }
            if (let Some((scrollNode, revision)) <- work.scrollLayout) {
                if (work.reuseTranslatedScrollContent && scrollNode == node.nodeId && node.layoutVirtualListState().isNone() &&
                    node.layoutVariableHeightListSource().isNone() && node.layoutVirtualListSource().isNone()) {
                    if (let Some(cache) <- reuseCache) {
                        if (let Some(viewport) <- node.scrollViewport) {
                            let environment = match (measurer as CjguiComposableUiLayoutMeasurementEnvironment) {
                                case Some(value) => value.layoutMeasurementEnvironmentKey()
                                case None => ""
                            }
                            translatedSignature = cache.scrollContentSignature(content, inner, childClipConstraints,
                                inputScope, environment, viewport, revision,
                                work.resourceGeneration)
                            if (let Some(signature) <- translatedSignature) {
                                translatedNodes = cache.replay(signature)
                            }
                        }
                    }
                }
            }
            let natural = if (let Some(previous) <- translatedNodes) {
                previous[0].bounds.height
            } else if (content.virtualContentHeight() > 0) {
                content.virtualContentHeight()
            } else {
                naturalHeight(content, inner.width, measurer)
            }
            let maximumOffset = if (natural > inner.height) {
                natural - inner.height
            } else {
                0
            }
            var originOffset: Int64 = 0
            var offset = if (node.layoutVirtualListState().isSome() &&
                (node.layoutVariableHeightListSource().isSome() || node.layoutVirtualListSource().isSome())) {
                node.scrollOffset
            } else if (let Some(viewport) <- node.scrollViewport) {
                // A viewport-bound scroll area takes its offset from the PUBLIC
                // viewport: that ONE view state is shared by the author, the
                // wheel, the keyboard reveal and the accepted scene. The
                // declaration's `scrollOffset` only seeds a brand-new viewport, so
                // a window that clones its declared tree for a projection still
                // MOVES the content instead of publishing an offset the layout
                // never used.
                if (viewport.originStageRefusal().size > 0) {
                    work.dynamicIdentityIssue = viewport.originStageRefusal()
                    finishSubtreeNode(output, subtreeStartIndex)
                    return
                }
                viewport.beginCoordinateOriginSolve()
                originOffset = viewport.layoutOriginOffset()
                let requestBase = if (viewport.stagedOriginNavigation()) {
                    0
                } else {
                    viewport.acceptedOriginOffset()
                }
                let requestedLocal = node.layoutViewportOffset(viewport.offset()) - requestBase
                if (requestedLocal > maximumOffset) {
                    maximumOffset
                } else if (requestedLocal < 0) {
                    0
                } else {
                    requestedLocal
                }
            } else if (node.scrollOffset > maximumOffset) {
                maximumOffset
            } else if (node.scrollOffset < 0) {
                0
            } else {
                node.scrollOffset
            }
            let anchorShift = if (natural <= inner.height) {
                let spare = inner.height - natural
                if (node.style.scrollContentAlignY == CJGUI_COMPOSABLE_UI_ALIGN_CENTER) {
                    spare / 2
                } else if (node.style.scrollContentAlignY == CJGUI_COMPOSABLE_UI_ALIGN_END) {
                    spare
                } else {
                    0
                }
            } else {
                0
            }
            let contentBounds = CjguiComposableUiRect(inner.x, inner.y - offset + anchorShift, inner.width, natural)
            if (let Some(viewport) <- node.scrollViewport) {
                // CANDIDATE facts: they become accepted only when the window
                // accepts the scene that contains this viewport, so a wheel
                // request can never be read as accepted while the layer is still
                // a candidate.
                viewport.stageResolvedOrigin(originOffset)
                viewport.stageExtents(originOffset + natural, inner.height, originOffset + offset)
                CjguiComposableUiLayoutEngine.recordStagedViewport(work, viewport)
                let ticket = viewport.pendingOriginAnchor()
                if (let Some(anchor) <- ticket) {
                    // Resolve the anchor against the same canonical child solve
                    // that will be published. No current selection, cached
                    // scene, or post-layout product geometry is spliced in.
                    let temporary = ArrayList<CjguiComposableUiLayoutNode>()
                    let fixedClipCount = childClipConstraints.size
                    layoutNode(content, contentBounds, childClipConstraints, temporary, measurer, inputScope, work,
                        reuseCache: reuseCache, reuseDepth: reuseDepth + 1,
                        identityRegistry: identityRegistry)
                    if (!viewport.stagedOriginTicketIsCurrent(anchor)) {
                        work.dynamicIdentityIssue = "scroll_origin_anchor_stale"
                        finishSubtreeNode(output, subtreeStartIndex)
                        return
                    }
                    var anchorIndex: Int64 = -1
                    var searchIndex: Int64 = 0
                    while (searchIndex < temporary.size) {
                        if (temporary[searchIndex].nodeId == viewport.stagedOriginTargetNodeId()) {
                            anchorIndex = searchIndex
                            break
                        }
                        searchIndex += 1
                    }
                    if (work.dynamicIdentityIssue.size > 0) {
                        finishSubtreeNode(output, subtreeStartIndex)
                        return
                    }
                    if (anchorIndex < 0) {
                        work.dynamicIdentityIssue = "scroll_origin_anchor_target_missing"
                        finishSubtreeNode(output, subtreeStartIndex)
                        return
                    }
                    let candidateAnchor = temporary[anchorIndex]
                    if (candidateAnchor.value != anchor.body || candidateAnchor.bounds.width != anchor.oldWidth ||
                        !scrollOriginTextStyleMatches(anchor.acceptedNode, candidateAnchor)) {
                        work.dynamicIdentityIssue = "scroll_origin_anchor_geometry_incompatible"
                        finishSubtreeNode(output, subtreeStartIndex)
                        return
                    }
                    let unappliedRequestedDelta = anchor.requestedOffset - anchor.acceptedOffset
                    let nextOrigin = viewport.acceptedOriginOffset() + anchor.oldNodeRelativeViewportY -
                        unappliedRequestedDelta - (candidateAnchor.bounds.y - inner.y)
                    viewport.stageResolvedOrigin(nextOrigin)
                    translateScrollCandidate(temporary, nextOrigin - viewport.acceptedOriginOffset(), fixedClipCount)
                    output.add(all: temporary)
                    // Translation changed the local origin, not the logical
                    // request already consumed by this solve. Adding nextOrigin
                    // again would make the following ordinary solve jump.
                    viewport.refineStagedExtents(nextOrigin + natural, inner.height, originOffset + offset)
                    if (!viewport.freezeSolvedCoordinateOrigin(anchor)) {
                        work.dynamicIdentityIssue = "scroll_origin_anchor_stale"
                        finishSubtreeNode(output, subtreeStartIndex)
                        return
                    }
                } else if (let Some(previous) <- translatedNodes) {
                    let deltaY = contentBounds.y + content.style.offsetY - previous[0].bounds.y
                    translateScrollCandidate(previous, deltaY, childClipConstraints.size)
                    output.add(all: previous)
                } else {
                    let first = output.size
                    layoutNode(content, contentBounds, childClipConstraints, output, measurer, inputScope, work,
                        reuseCache: reuseCache, reuseDepth: reuseDepth + 1,
                        identityRegistry: identityRegistry)
                    if (let Some(signature) <- translatedSignature) {
                        if (let Some(cache) <- reuseCache) {
                            let retained = ArrayList<CjguiComposableUiLayoutNode>()
                            for (i in first..output.size) { retained.add(output[i]) }
                            cache.stage(signature, retained)
                        }
                    }
                }
            } else {
                layoutNode(content, contentBounds, childClipConstraints, output, measurer, inputScope, work,
                    reuseCache: reuseCache, reuseDepth: reuseDepth + 1,
                    identityRegistry: identityRegistry)
            }
            if (cjguiScrollContentLayoutTrace && work.scrollLayout.isSome()) {
                let (target, _) = work.scrollLayout.getOrThrow()
                if (target == node.nodeId) {
                    println("CJGUI_SCROLL_CONTENT_LAYOUT node=${node.nodeId} reused=${translatedNodes.isSome()} " +
                        "natural=${natural} ns=${(MonoTime.now() - measureStart.getOrThrow()).toNanoseconds()}")
                }
            }
            // Content placement: the scroll contract pins top-anchored content
            // minus the offset. Only when the whole content fits with room to
            // spare does the declared anchor resolve the spare space (a short
            // list centered in a tall viewport is the home-screen case).
            // The virtual content was just materialized from mutable source
            // state. It remains on the canonical path for this solve rather
            // than entering the stable-region cache.
            finishSubtreeNode(output, subtreeStartIndex)
            return
        }
        if (node.isTabsContainer()) {
            layoutTabs(node, children, inner, childClipConstraints, output, measurer, inputScope, work, reuseCache,
                reuseDepth, identityRegistry)
            finishSubtreeNode(output, subtreeStartIndex)
            return
        }
        if (node.isSplitView()) {
            layoutSplitView(node, children, inner, childClipConstraints, output, measurer, inputScope, work, reuseCache,
                reuseDepth, identityRegistry)
            finishSubtreeNode(output, subtreeStartIndex)
            return
        }
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_SLIDER && children.size == 3) {
            let parts = if (node.pointerControlRole == "scrollbar") {
                cjguiScrollbarPaintBounds(node, bounds)
            } else {
                cjguiSliderPaintBounds(node, bounds)
            }
            var index: Int64 = 0
            for (child in children) {
                layoutNode(child, parts[index], childClipConstraints, output, measurer, inputScope, work,
                    identityRegistry: identityRegistry)
                index += 1
            }
            finishSubtreeNode(output, subtreeStartIndex)
            return
        }
        if (CjguiComposableUiLayoutAllocation.usesHorizontalFlow(node, inner.width)) {
            layoutHorizontal(node, children, inner, childClipConstraints, node.style.gap, output, measurer, inputScope, work,
                reuseCache, reuseDepth, identityRegistry)
            finishSubtreeNode(output, subtreeStartIndex)
            return
        }
        layoutVertical(node, children, inner, childClipConstraints, node.style.gap, output, measurer, inputScope, work,
            reuseCache, reuseDepth, identityRegistry)
        finishSubtreeNode(output, subtreeStartIndex)
    }

    /// Backfills the preorder subtree extent after every child path has either
    /// returned or completed. Spans are local counts and therefore cache-slice
    /// independent; no parent offset is captured here.
    private static func finishSubtreeNode(output: ArrayList<CjguiComposableUiLayoutNode>, startIndex: Int64): Unit {
        output[startIndex].subtreeNodeCount = output.size - startIndex
    }

    /// Only direct regions below the declared root are independently cached.
    /// That keeps retained output bounded (at most eight regions) and avoids
    /// turning every nested component into an O(n²) cache. A hit appends the
    /// immutable canonical layout nodes in their original traversal order.
    private static func layoutNodeOrReuse(node: CjguiComposableUiNode, bounds: CjguiComposableUiRect,
        parentClipConstraints: ArrayList<CjguiComposableUiClipConstraint>,
        output: ArrayList<CjguiComposableUiLayoutNode>, measurer: CjguiComposableUiTextMeasurer,
        inheritedInputScope: String, work: CjguiComposableUiLayoutWorkCounter,
        reuseCache: ?CjguiComposableUiLayoutReuseCache, reuseDepth: Int64,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        if (reuseDepth == 1) {
            if (let Some(cache) <- reuseCache) {
                let measurementEnvironment = measurer as CjguiComposableUiLayoutMeasurementEnvironment
                let measurementEnvironmentKey = if (let Some(value) <- measurementEnvironment) {
                    value.layoutMeasurementEnvironmentKey()
                } else {
                    ""
                }
                // The signature must describe the geometry the region WOULD
                // emit, so the declared displacement is applied BEFORE the
                // lookup: replaying a region that was solved with another
                // offset (or a shorter-content alignment) would otherwise hand
                // back the previous picture under a new declaration
                // (B, 2026-09-28).
                let signatureBounds = if (node.style.offsetX != 0 || node.style.offsetY != 0) {
                    CjguiComposableUiRect(bounds.x + node.style.offsetX, bounds.y + node.style.offsetY,
                        bounds.width, bounds.height)
                } else {
                    bounds
                }
                let signature = cache.signatureFor(node, signatureBounds, parentClipConstraints, inheritedInputScope,
                    measurementEnvironmentKey)
                if (let Some(replayed) <- cache.replay(signature)) {
                    output.add(all: replayed)
                    return
                }
                let start = output.size
                layoutNode(node, bounds, parentClipConstraints, output, measurer, inheritedInputScope, work,
                    reuseCache: reuseCache, reuseDepth: reuseDepth, identityRegistry: identityRegistry)
                let captured = ArrayList<CjguiComposableUiLayoutNode>()
                var index = start
                while (index < output.size) {
                    captured.add(output[index])
                    index += 1
                }
                cache.stage(signature, captured)
                return
            }
        }
        layoutNode(node, bounds, parentClipConstraints, output, measurer, inheritedInputScope, work,
            reuseCache: reuseCache, reuseDepth: reuseDepth, identityRegistry: identityRegistry)
    }

    /// Resolve base content first, then layers in declaration order. The
    /// resulting array is the sole render, semantic and hit-test order.  A
    /// dialog inserts only a generic Cangjie backdrop; native does not know
    /// whether an application is confirming, editing, or invoking a command.
    private static func layoutLayerHost(host: CjguiComposableUiNode, bounds: CjguiComposableUiRect,
        clipConstraints: ArrayList<CjguiComposableUiClipConstraint>, output: ArrayList<CjguiComposableUiLayoutNode>,
        measurer: CjguiComposableUiTextMeasurer, work: CjguiComposableUiLayoutWorkCounter,
        reuseCache: ?CjguiComposableUiLayoutReuseCache, reuseDepth: Int64,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        work.layerHostSolveCount += 1
        let children = host.children()
        if (children.size == 0) {
            return
        }
        let base = children[0]
        // A layer host itself remains canonical: layer bounds depend on base
        // output. Its ordinary base receives the same depth so the base's
        // direct stable regions are eligible for the bounded cache.
        layoutNode(base, bounds, clipConstraints, output, measurer, "", work, reuseCache: reuseCache,
            reuseDepth: reuseDepth, identityRegistry: identityRegistry)
        var index: Int64 = 1
        var layerCount: Int64 = 0
        while (index < children.size && layerCount < 8) {
            let layer = children[index]
            if (layer.layerId().size > 0 && layer.layerKind().size > 0) {
                let modal = layer.layerIsModal()
                if (modal || cjguiLayerHasAnchoredMenuOutsideSurface(layer)) {
                    let backdrop = CjguiComposableUiNode(
                        nextGeneratedBackdropNodeId(output),
                        cjguiBoundedLayerBackdropSemanticId(host.semanticId, layer.layerId(), layerCount),
                        CJGUI_COMPOSABLE_UI_LAYER_BACKDROP,
                        "",
                        "",
                        if (modal) { "LAYER_OUTSIDE" } else { CJGUI_ANCHORED_MENU_OUTSIDE_ACTION },
                        -1,
                        CjguiComposableUiStyle(background: CjguiComposableUiColor(0.0, 0.0, 0.0,
                            if (modal) { 0.32 } else { 0.0 }))
                    )
                    layoutNode(backdrop, bounds, clipConstraints, output, measurer, layer.layerId(), work,
                        reuseCache: None, reuseDepth: reuseDepth + 1, identityRegistry: identityRegistry)
                }
                let layerBounds = resolvedLayerBounds(layer, bounds, output, measurer)
                layoutNode(layer, layerBounds, clipConstraints, output, measurer, layer.layerId(), work,
                    reuseCache: None, reuseDepth: reuseDepth + 1, identityRegistry: identityRegistry)
                layerCount += 1
            }
            index += 1
        }
    }

    /// Generated backdrop controls must still cross the existing UInt64 ABI
    /// as ordinary scene identities. Pick a high positive, currently unused
    /// ID instead of encoding the host as a negative implementation detail.
    private static func nextGeneratedBackdropNodeId(output: ArrayList<CjguiComposableUiLayoutNode>): Int64 {
        var candidate: Int64 = 9000000000000000000
        while (layoutNodeForId(output, candidate).nodeId >= 0) {
            candidate -= 1
        }
        return candidate
    }

    private static func resolvedLayerBounds(layer: CjguiComposableUiNode, hostBounds: CjguiComposableUiRect,
        output: ArrayList<CjguiComposableUiLayoutNode>, measurer: CjguiComposableUiTextMeasurer): CjguiComposableUiRect {
        let naturalWidth = preferredWidth(layer, measurer)
        let requestedWidth = if (layer.style.fixedWidth > 0) {
            layer.style.fixedWidth
        } else {
            naturalWidth
        }
        let width = if (requestedWidth > hostBounds.width) {
            hostBounds.width
        } else {
            requestedWidth
        }
        let naturalHeightValue = naturalHeight(layer, width, measurer)
        let requestedHeight = if (layer.style.fixedHeight > 0) {
            layer.style.fixedHeight
        } else {
            naturalHeightValue
        }
        let height = if (requestedHeight > hostBounds.height) {
            hostBounds.height
        } else {
            requestedHeight
        }
        if (layer.layerKind() == "dialog") {
            return CjguiComposableUiRect(hostBounds.x + (hostBounds.width - width) / 2,
                hostBounds.y + (hostBounds.height - height) / 2, width, height)
        }
        if (layer.layerAnchorAtPoint()) {
            return cjguiComposableContextMenuBounds(hostBounds, layer.layerAnchorPointX(),
                layer.layerAnchorPointY(), width, height)
        }
        let anchor = cjguiResolveLayerAnchor(layer, output)
        if (anchor.nodeId < 0) {
            // An anchor replaced by an external update closes at controller
            // level on its next declaration. Until then this layer is clipped
            // at a deterministic host corner rather than targeting a reused
            // node at the former index.
            return CjguiComposableUiRect(hostBounds.x, hostBounds.y, width, height)
        }
        var x = anchor.bounds.x
        if (x + width > hostBounds.x + hostBounds.width) {
            x = hostBounds.x + hostBounds.width - width
        }
        if (x < hostBounds.x) {
            x = hostBounds.x
        }
        var y = anchor.bounds.y + anchor.bounds.height
        if (y + height > hostBounds.y + hostBounds.height) {
            y = anchor.bounds.y - height
        }
        if (y < hostBounds.y) {
            y = hostBounds.y
        }
        return CjguiComposableUiRect(x, y, width, height)
    }

    private static func layoutNodeForId(nodes: ArrayList<CjguiComposableUiLayoutNode>, nodeId: Int64): CjguiComposableUiLayoutNode {
        var index = nodes.size - 1
        while (index >= 0) {
            if (nodes[index].nodeId == nodeId) {
                return nodes[index]
            }
            index -= 1
        }
        return CjguiComposableUiLayoutNode.missing()
    }

    /// Build only the current virtual range after actual scroll bounds are
    /// known. The logical content height remains the full collection, while
    /// the resolved scene contains solely visible rows and a bounded buffer.
    /// Records one staged viewport per solve, so the window promotes or discards
    /// exactly the viewports this candidate touched.
    private static func recordStagedViewport(work: CjguiComposableUiLayoutWorkCounter,
        viewport: CjguiComposableUiScrollViewport): Unit {
        // One entry per scroll-area node in this solve. Promoting or discarding a
        // viewport twice is a no-op, so no identity comparison is needed.
        work.stagedViewports.add(viewport)
    }

    /// Records one candidate track fact per split instance in this solve. The
    /// window promotes exactly these facts with the scene it accepts, so a trial
    /// layout of a rejected candidate can never widen the bounds of a real drag.
    private static func recordStagedSplitTrack(work: CjguiComposableUiLayoutWorkCounter,
        state: CjguiComposableUiSplitState, track: Int64, handleSize: Int64, firstSize: Int64): Unit {
        work.stagedSplitTracks.add(CjguiComposableUiSplitTrackFact(state, track, handleSize, firstSize))
    }

    private static func materializeVirtualList(node: CjguiComposableUiNode, inner: CjguiComposableUiRect,
        measurer: CjguiComposableUiTextMeasurer, work: CjguiComposableUiLayoutWorkCounter,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        if (let Some(variableSource) <- node.layoutVariableHeightListSource()) {
            if (let Some(state) <- node.layoutVirtualListState()) {
                materializeVariableHeightList(node, variableSource, state, inner, measurer, work, identityRegistry)
                return
            }
        }
        if (let Some(source) <- node.layoutVirtualListSource()) {
            if (let Some(state) <- node.layoutVirtualListState()) {
                if (let Some(viewport) <- node.scrollViewport) {
                    if (let Some(inputs) <- node.preparedLayoutInputs) {
                        state.adoptPreparedViewport(inputs.viewportIdentity, inputs.viewportGeneration, inputs.viewportOffset)
                    } else {
                        state.adoptSharedViewportRequest(viewport)
                    }
                }
                let totalHeight = state.updateMaterializedRange(source, node.virtualListRowHeight(),
                    node.virtualListRowGap(), inner.height, node.virtualListOverscan())
                node.scrollOffset = state.scrollOffset()
                let content = CjguiComposableUiNode(
                    node.layoutListContentId(),
                    "${node.semanticId}_materialized",
                    CJGUI_COMPOSABLE_UI_VERTICAL,
                    "",
                    "",
                    "",
                    -1,
                    CjguiComposableUiStyle(gap: node.virtualListRowGap()),
                    identity: if (node.layoutListContentId() < 0) {
                        match (node.scopedIdentity()) {
                            case Some(identity) => Some(identity.materializedContentIdentity())
                            case None => None
                        }
                    } else { None },
                    virtualContentHeight: totalHeight,
                    virtualVerticalOrigin: state
                        .materializedStart()
                        .saturatingMul(node.virtualListRowHeight().saturatingAdd(node.virtualListRowGap()))
                )
                content.preparedIdentityResolved = node.preparedLayoutInputs.isSome()
                let contentIdentityIssue = resolveMaterializedIdentity(content, identityRegistry)
                if (contentIdentityIssue.size > 0) {
                    work.dynamicIdentityIssue = contentIdentityIssue
                    return
                }
                var index = state.materializedStart()
                let seenKeys = ArrayList<String>()
                while (index < state.materializedEnd()) {
                    let item = source.itemAt(index)
                    let isDuplicateKey = containsString(seenKeys, item.key)
                    if (item.key.size > 0 && !isDuplicateKey) {
                        seenKeys.add(item.key)
                        let row = source.buildRow(item, item.key == state.selectedKey(), item.key == state.focusedKey())
                        let identityIssue = resolveMaterializedIdentity(row, identityRegistry)
                        if (identityIssue.size > 0) {
                            work.dynamicIdentityIssue = identityIssue
                            return
                        }
                        row.forceLayoutHeight(node.virtualListRowHeight())
                        content.add(row)
                    } else {
                        state.noteDataIssue(if (item.key.size == 0) {
                            "missing_key"
                        } else {
                            "duplicate_key"
                        })
                        content.add(
                            CjguiComposableUiNode(-1000000000 - index, "${node.semanticId}-placeholder-${index}",
                                CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1,
                                CjguiComposableUiStyle(fixedHeight: node.virtualListRowHeight()),
                                layoutHeightOverride: node.virtualListRowHeight()))
                    }
                    index += 1
                }
                node.replaceChildren(ArrayList<CjguiComposableUiNode>([content]))
                if (let Some(registry) <- identityRegistry) {
                    let referenceIssue = registry.resolveAvailableReferences()
                    if (referenceIssue.size > 0) {
                        work.dynamicIdentityIssue = referenceIssue
                    }
                }
            }
        }
    }

    /// Solve an estimated range, then consume the remaining bounded row
    /// budget only while ordinary measured rows fail to cover the viewport.
    /// A final range solve publishes the total/origin from that same measured
    /// snapshot; it is deliberately not a measure-refresh feedback loop.
    private static func materializeVariableHeightList(node: CjguiComposableUiNode,
        source: CjguiComposableUiVariableHeightListSource, state: CjguiComposableUiVirtualListState,
        inner: CjguiComposableUiRect, measurer: CjguiComposableUiTextMeasurer, work: CjguiComposableUiLayoutWorkCounter,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        if (let Some(viewport) <- node.scrollViewport) {
            if (let Some(inputs) <- node.preparedLayoutInputs) {
                state.adoptPreparedViewport(inputs.viewportIdentity, inputs.viewportGeneration, inputs.viewportOffset)
            } else { state.adoptSharedViewportRequest(viewport) }
        }
        state.prepareVariableMeasurementContext(source, inner.width)
        state.beginVariableMeasurementCandidate()
        let _ = state.updateVariableMaterializedRange(source, node.virtualListRowHeight(), node.virtualListRowGap(),
            inner.height, node.virtualListOverscan())
        let count = if (source.itemCount() > 0) {
            source.itemCount()
        } else {
            0
        }
        let builtStart = state.materializedStart()
        var builtEnd = state.materializedEnd()
        let measuredRows = buildVariableHeightRows(node, source, state, builtStart, builtEnd, inner.width, measurer,
            work, identityRegistry)
        if (work.dynamicIdentityIssue.size > 0) {
            state.endVariableMeasurementCandidate()
            return
        }
        let viewportEnd = state.scrollOffset().saturatingAdd(if (inner.height > 0) {
            inner.height
        } else {
            1
        })
        var measuredEnd = variableRowsPhysicalEnd(state.variableMaterializedOrigin(), measuredRows,
            node.virtualListRowGap())
        // An estimate may initially request only one row although that row is
        // genuinely short. Append and measure no more than the existing 128
        // row projection budget until the actual layout reaches the viewport.
        while (measuredEnd < viewportEnd && state.extendVariableMaterializedEnd(count)) {
            let nextEnd = state.materializedEnd()
            let appended = buildVariableHeightRows(node, source, state, builtEnd, nextEnd, inner.width, measurer, work,
                identityRegistry)
            measuredRows.add(all: appended)
            if (work.dynamicIdentityIssue.size > 0) {
                state.endVariableMeasurementCandidate()
                return
            }
            builtEnd = nextEnd
            measuredEnd = variableRowsPhysicalEnd(state.variableMaterializedOrigin(), measuredRows,
                node.virtualListRowGap())
        }
        // Keep the requested post-viewport row buffer when capacity remains.
        // The initial range already retained its permitted prefix buffer.
        var appendedBuffer: Int64 = 0
        while (appendedBuffer < node.virtualListOverscan() && state.extendVariableMaterializedEnd(count)) {
            let nextEnd = state.materializedEnd()
            measuredRows.add(
                all: buildVariableHeightRows(node, source, state, builtEnd, nextEnd, inner.width, measurer, work,
                    identityRegistry))
            if (work.dynamicIdentityIssue.size > 0) {
                state.endVariableMeasurementCandidate()
                return
            }
            builtEnd = nextEnd
            appendedBuffer += 1
        }
        // A structural fallback (for example, deleted anchor -> successor)
        // happens before this pass's measurements. Keep that diagnostic
        // through the final geometry solve rather than erasing it merely
        // because the successor is now live.
        let firstIssue = state.lastDataIssue()
        var totalHeight = state.updateVariableMaterializedRange(source, node.virtualListRowHeight(),
            node.virtualListRowGap(), inner.height, node.virtualListOverscan())
        if (firstIssue.size > 0) {
            state.noteDataIssue(firstIssue)
        }
        let finalStart = state.materializedStart();
        let finalEnd = state.materializedEnd()
        let finalRows = ArrayList<CjguiComposableUiNode>()
        if (finalStart >= builtStart && finalEnd <= builtEnd) {
            var index = finalStart
            while (index < finalEnd) {
                finalRows.add(measuredRows[index - builtStart])
                index += 1
            }
        } else {
            // A source that changes its order while a single layout is being
            // measured cannot share a snapshot with the first pass. Rebuild
            // just the current bounded range and publish its own final total;
            // normal stable sources always take the reuse branch above.
            state.noteDataIssue("range_changed_during_measurement")
            state.beginVariableMeasurementCandidate()
            finalRows.add(
                all: buildVariableHeightRows(node, source, state, finalStart, finalEnd, inner.width, measurer, work,
                    identityRegistry))
            if (work.dynamicIdentityIssue.size > 0) {
                state.endVariableMeasurementCandidate()
                return
            }
            totalHeight = state.updateVariableMaterializedRange(source, node.virtualListRowHeight(),
                node.virtualListRowGap(), inner.height, node.virtualListOverscan())
        }
        let ordinaryMeasurementIssue = state.retainVariableCandidateMeasurements(finalRows, source)
        if (ordinaryMeasurementIssue.size > 0) {
            work.dynamicIdentityIssue = ordinaryMeasurementIssue
            state.endVariableMeasurementCandidate()
            return
        }
        // Rebuild at most one captured row outside the visible interval. Keep
        // its stable identity through ordinary accepted layout, rather than
        // relaxing capture gates or replaying an old row/geometry snapshot.
        let retainedIndex = state.retainedVariableCaptureIndex(source)
        if (retainedIndex >= 0 && (retainedIndex < finalStart || retainedIndex >= finalEnd) &&
            finalRows.size < CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS) {
            let retained = buildVariableHeightRows(node, source, state, retainedIndex, retainedIndex + 1,
                inner.width, measurer, work, identityRegistry)
            if (work.dynamicIdentityIssue.size > 0) { state.endVariableMeasurementCandidate(); return }
            finalRows.add(all: retained)
        }
        let finalMeasurementIssue = state.retainVariableCandidateMeasurements(finalRows, source)
        if (finalMeasurementIssue.size > 0) {
            work.dynamicIdentityIssue = finalMeasurementIssue
            state.endVariableMeasurementCandidate()
            return
        }
        // Sparse rows retain their logical position; adding an offscreen row
        // cannot shift the visible range or create a huge spacer allocation.
        for (row in finalRows) {
            if (row.variableRowKey().size == 0) { continue }
            let index = source.indexForKey(row.variableRowKey())
            if (index >= 0 && index < count && source.itemAt(index).key == row.variableRowKey()) {
                row.setVariableRowOffset(state.variableRowOffset(index, count))
            }
        }
        totalHeight = state.updateVariableMaterializedRange(source, node.virtualListRowHeight(),
            node.virtualListRowGap(), inner.height, node.virtualListOverscan())
        node.scrollOffset = state.scrollOffset()
        let templates = node.children()
        let template: ?CjguiComposableUiNode = if (templates.size == 1 && templates[0].nodeId == node.layoutListContentId() &&
            templates[0].nodeKind == CJGUI_COMPOSABLE_UI_VERTICAL) { Some(templates[0]) } else { None }
        let content = if (let Some(value) <- template) {
            value.cloneForWindowCandidate(includeChildren: false, virtualContentHeightOverride: totalHeight,
                virtualVerticalOriginOverride: state.variableMaterializedOrigin(), preservePreparedLayout: true)
        } else {
            CjguiComposableUiNode(node.layoutListContentId(), "${node.semanticId}_materialized",
                CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, CjguiComposableUiStyle(gap: node.virtualListRowGap()),
                virtualContentHeight: totalHeight, virtualVerticalOrigin: state.variableMaterializedOrigin())
        }
        state.endVariableMeasurementCandidate()
        content.replaceChildren(finalRows)
        node.replaceChildren(ArrayList<CjguiComposableUiNode>([content]))
        if (let Some(registry) <- identityRegistry) {
            let referenceIssue = registry.resolveAvailableReferences()
            if (referenceIssue.size > 0) {
                work.dynamicIdentityIssue = referenceIssue
            }
        }
    }

    private static func variableRowsPhysicalEnd(origin: Int64, rows: ArrayList<CjguiComposableUiNode>, gap: Int64): Int64 {
        var end = origin
        let safeGap = if (gap > 0) {
            gap
        } else {
            0
        }
        for (row in rows) {
            end = end.saturatingAdd(row.layoutHeightOverride()).saturatingAdd(safeGap)
        }
        return end
    }

    private static func buildVariableHeightRows(node: CjguiComposableUiNode,
        source: CjguiComposableUiVariableHeightListSource, state: CjguiComposableUiVirtualListState, start: Int64,
        end: Int64, availableWidth: Int64, measurer: CjguiComposableUiTextMeasurer,
        work: CjguiComposableUiLayoutWorkCounter, identityRegistry: ?CjguiComposableUiIdentityRegistry): ArrayList<CjguiComposableUiNode> {
        let rows = ArrayList<CjguiComposableUiNode>()
        let seenKeys = ArrayList<String>()
        var index = start
        while (index < end) {
            let item = source.itemAt(index)
            let isDuplicateKey = containsString(seenKeys, item.key)
            if (item.key.size > 0 && !isDuplicateKey && source.indexForKey(item.key) == index) {
                seenKeys.add(item.key)
                let row = source.buildRow(item, item.key == state.selectedKey(), item.key == state.focusedKey())
                let identityIssue = resolveMaterializedIdentity(row, identityRegistry)
                if (identityIssue.size > 0) {
                    work.dynamicIdentityIssue = identityIssue
                    return rows
                }
                let measuredHeight = preferredHeight(row, availableWidth, measurer)
                row.forceLayoutHeight(measuredHeight)
                row.markVariableRow(item.key, item.title, item.layoutRevision)
                state.recordVariableMeasurement(item, measuredHeight, index)
                if (state.variableMeasurementCandidateIssue().size > 0) {
                    work.dynamicIdentityIssue = state.variableMeasurementCandidateIssue()
                    return rows
                }
                rows.add(row)
            } else {
                state.noteDataIssue(if (item.key.size == 0) {
                    "missing_key"
                } else {
                    "duplicate_key"
                })
                let estimate = if (item.estimatedHeight > 0) {
                    item.estimatedHeight
                } else {
                    node.virtualListRowHeight()
                }
                rows.add(
                    CjguiComposableUiNode(-1200000000 - index, "${node.semanticId}-placeholder-${index}",
                        CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, CjguiComposableUiStyle(fixedHeight: estimate),
                        layoutHeightOverride: estimate))
            }
            index += 1
        }
        return rows
    }

    private static func resolveMaterializedIdentity(node: CjguiComposableUiNode,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): String {
        if (node.preparedIdentityResolved) { return "" }
        if (let Some(registry) <- identityRegistry) {
            return registry.resolveDynamicNode(node)
        }
        return firstUnresolvedScopedIdentity(node)
    }

    private static func layoutVertical(owner: CjguiComposableUiNode, children: ArrayList<CjguiComposableUiNode>,
        inner: CjguiComposableUiRect, clipConstraints: ArrayList<CjguiComposableUiClipConstraint>, gap: Int64,
        output: ArrayList<CjguiComposableUiLayoutNode>, measurer: CjguiComposableUiTextMeasurer, inputScope: String,
        work: CjguiComposableUiLayoutWorkCounter, reuseCache: ?CjguiComposableUiLayoutReuseCache, reuseDepth: Int64,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        work.verticalContainerSolveCount += 1
        let plan = cjguiStaticLayoutFlowPlan(owner, inner, { =>
            verticalFlowPlan(owner, children, inner, gap, measurer)
        })
        cjguiPlaceLayoutSiblings(owner, children, inner, reuseDepth, output, { i, block =>
            layoutNodeOrReuse(children[i], plan[i], clipConstraints, block, measurer,
                inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
        })
    }

    private static func verticalFlowPlan(owner: CjguiComposableUiNode, children: ArrayList<CjguiComposableUiNode>,
        inner: CjguiComposableUiRect, gap: Int64, measurer: CjguiComposableUiTextMeasurer):
        ArrayList<CjguiComposableUiRect> {
        let widths = cjguiStaticLayoutSizes(owner, CJGUI_STATIC_VERTICAL_WIDTHS, inner.width, children.size, { i =>
            crossAxisLength(children[i], inner.width, inner.width, true, measurer)
        })
        let gaps = if (children.size > 1) { gap * (children.size - 1) } else { 0 }
        var flexibleIndex: Int64 = -1
        var definiteAllocation = children.size > 0
        for (index in 0..children.size) {
            let child = children[index]
            if (child.layoutHeightOverride() > 0) {
                definiteAllocation = false
                break
            }
            if (child.style.fixedHeight <= 0 && child.style.growY > 0) {
                if (flexibleIndex >= 0 || child.style.minHeight < 0 ||
                    (child.style.maxHeight > 0 && child.style.maxHeight < child.style.minHeight)) {
                    definiteAllocation = false
                    break
                }
                flexibleIndex = index
            }
        }
        let flexible = if (definiteAllocation) { flexibleIndex } else { -1 }
        let heights = cjguiStaticLayoutSizes(owner, CJGUI_STATIC_VERTICAL_HEIGHTS, inner.width, children.size, { i =>
            if (i == flexible) { 0 } else { preferredHeight(children[i], widths[i], measurer) }
        })
        var total = gaps
        for (height in heights) { total += height }
        if (flexible >= 0) {
            let style = children[flexible].style
            heights[flexible] = CjguiComposableUiLayoutAllocation.constrainedLength(
                inner.height - total, 0, style.minHeight, style.maxHeight, 0)
        } else {
            var grow: Int64 = 0
            for (child in children) { grow += child.style.growY }
            CjguiComposableUiLayoutAllocation.distributeGrowth(heights, children, maxValue(0, inner.height - total), grow, false)
            CjguiComposableUiLayoutAllocation.shrinkToFit(heights, children, maxValue(0, total - inner.height), false)
        }
        var y = inner.y + owner.virtualVerticalOrigin()
        let plan = ArrayList<CjguiComposableUiRect>()
        for (i in 0..children.size) {
            let child = children[i]
            let x = CjguiComposableUiLayoutAllocation.alignedOrigin(inner.x, inner.width, widths[i], child.style.alignX)
            let rowY = if (owner.virtualContentHeight() > 0 && child.variableRowOffset() >= 0) {
                inner.y + child.variableRowOffset()
            } else { y }
            plan.add(CjguiComposableUiRect(x, rowY, widths[i], heights[i]))
            y += heights[i] + gap
        }
        return plan
    }

    private static func layoutHorizontal(owner: CjguiComposableUiNode,
        children: ArrayList<CjguiComposableUiNode>, inner: CjguiComposableUiRect,
        clipConstraints: ArrayList<CjguiComposableUiClipConstraint>, gap: Int64,
        output: ArrayList<CjguiComposableUiLayoutNode>, measurer: CjguiComposableUiTextMeasurer, inputScope: String,
        work: CjguiComposableUiLayoutWorkCounter, reuseCache: ?CjguiComposableUiLayoutReuseCache, reuseDepth: Int64,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        work.horizontalContainerSolveCount += 1
        if (let Some(cursor) <- cjguiStaticCursorFor(owner)) {
            let plan = cursor.flowPlan(inner, { =>
                let widths = resolvedHorizontalWidths(children, inner.width, gap, measurer)
                let heights = cursor.solveSizes(CJGUI_STATIC_HORIZONTAL_HEIGHTS, inner.width, children.size, { i =>
                    crossAxisLength(children[i], inner.height, widths[i], false, measurer)
                })
                let plan = ArrayList<CjguiComposableUiRect>()
                var x = inner.x
                for (i in 0..children.size) {
                    plan.add(cjguiHorizontalChildBounds(children[i], inner, x, widths[i], heights[i]))
                    x += widths[i] + gap
                }
                plan
            })
            cjguiPlaceLayoutSiblings(owner, children, inner, reuseDepth, output, { i, block =>
                layoutNodeOrReuse(children[i], plan[i], clipConstraints, block, measurer,
                    inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
            })
            return
        }
        // An ordinary caller still measures and places each child in its
        // original order, including layouts that materialize dynamic rows.
        let widths = resolvedHorizontalWidths(children, inner.width, gap, measurer)
        let base = output.size
        let starts = ArrayList<Int64>()
        let z = ArrayList<Int64>()
        var x = inner.x
        for (i in 0..children.size) {
            let child = children[i]
            let width = widths[i]
            let height = crossAxisLength(child, inner.height, width, false, measurer)
            starts.add(output.size)
            z.add(child.style.zIndex)
            layoutNodeOrReuse(child, cjguiHorizontalChildBounds(child, inner, x, width, height), clipConstraints,
                output, measurer, inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
            x += width + gap
        }
        orderSiblingPaintBlocks(output, base, starts, z)
    }

    /// Ordinary stack: every child sees the same content rect. Alignment comes
    /// from the child's own alignX/alignY; zIndex reorders whole paint blocks.
    private static func layoutStack(children: ArrayList<CjguiComposableUiNode>, inner: CjguiComposableUiRect,
        clipConstraints: ArrayList<CjguiComposableUiClipConstraint>, output: ArrayList<CjguiComposableUiLayoutNode>,
        measurer: CjguiComposableUiTextMeasurer, inputScope: String, work: CjguiComposableUiLayoutWorkCounter,
        reuseCache: ?CjguiComposableUiLayoutReuseCache, reuseDepth: Int64,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        let paintBase = output.size
        let paintStarts = ArrayList<Int64>()
        let paintZIndexes = ArrayList<Int64>()
        for (child in children) {
            let preferredW = preferredWidth(child, measurer)
            // Resolve the width first, using the same stretch/parent-clamp/
            // preferred-size order as the natural-height Stack branch. Measuring
            // at preferredW here would disagree with that branch when stretch or
            // a parent clamp changes the width (for example wrapping text).
            let width = if (child.style.alignX == CJGUI_COMPOSABLE_UI_ALIGN_STRETCH) {
                inner.width
            } else if (inner.width > 0 && preferredW > inner.width) {
                inner.width
            } else if (preferredW > 0) {
                preferredW
            } else {
                0
            }
            let preferredH = preferredHeight(child, width, measurer)
            let height = if (child.style.alignY == CJGUI_COMPOSABLE_UI_ALIGN_STRETCH) {
                inner.height
            } else if (inner.height > 0 && preferredH > inner.height) {
                inner.height
            } else if (preferredH > 0) {
                preferredH
            } else {
                0
            }
            let x = CjguiComposableUiLayoutAllocation.alignedOrigin(inner.x, inner.width, width, child.style.alignX)
            let y = CjguiComposableUiLayoutAllocation.alignedOrigin(inner.y, inner.height, height, child.style.alignY)
            paintStarts.add(output.size)
            paintZIndexes.add(child.style.zIndex)
            layoutNodeOrReuse(child, CjguiComposableUiRect(x, y, width, height), clipConstraints, output, measurer,
                inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
        }
        orderSiblingPaintBlocks(output, paintBase, paintStarts, paintZIndexes)
    }

    private static func wrapPlan(children: ArrayList<CjguiComposableUiNode>, innerWidth: Int64, gap: Int64,
        rowGap: Int64, measurer: CjguiComposableUiTextMeasurer): CjguiComposableUiWrapPlan {
        let widths = ArrayList<Int64>()
        let heights = ArrayList<Int64>()
        let rowStarts = ArrayList<Int64>()
        let rowHeights = ArrayList<Int64>()
        if (children.size == 0) {
            return CjguiComposableUiWrapPlan(widths, heights, rowStarts, rowHeights, 0)
        }
        var rowStart: Int64 = 0
        var rowUsed: Int64 = 0
        var rowMaximum: Int64 = 0
        rowStarts.add(0)
        var index: Int64 = 0
        while (index < children.size) {
            let child = children[index]
            var width = preferredWidth(child, measurer)
            if (width < 0) {
                width = 0
            }
            if (innerWidth > 0 && width > innerWidth) {
                width = innerWidth
            }
            let startsNewRow = index > rowStart && (innerWidth <= 0 || rowUsed + gap + width > innerWidth)
            if (startsNewRow) {
                rowHeights.add(rowMaximum)
                rowStart = index
                rowStarts.add(index)
                rowUsed = 0
                rowMaximum = 0
            }
            widths.add(width)
            let height = preferredHeight(child, width, measurer)
            heights.add(height)
            rowMaximum = maxValue(rowMaximum, height)
            rowUsed += width
            if (index > rowStart) {
                rowUsed += gap
            }
            index += 1
        }
        rowHeights.add(rowMaximum)
        var total: Int64 = 0
        var rowIndex: Int64 = 0
        while (rowIndex < rowHeights.size) {
            total += rowHeights[rowIndex]
            if (rowIndex + 1 < rowHeights.size) {
                total += rowGap
            }
            rowIndex += 1
        }
        return CjguiComposableUiWrapPlan(widths, heights, rowStarts, rowHeights, total)
    }

    /// Horizontal wrap. Natural height and placement both call `wrapPlan` with
    /// the same inputs and algorithm; each pass computes its own transient plan,
    /// so the run-breaking rule cannot diverge between measurement and placement.
    private static func layoutWrap(owner: CjguiComposableUiNode, children: ArrayList<CjguiComposableUiNode>,
        inner: CjguiComposableUiRect, clipConstraints: ArrayList<CjguiComposableUiClipConstraint>,
        output: ArrayList<CjguiComposableUiLayoutNode>, measurer: CjguiComposableUiTextMeasurer, inputScope: String,
        work: CjguiComposableUiLayoutWorkCounter, reuseCache: ?CjguiComposableUiLayoutReuseCache, reuseDepth: Int64,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        let gap = owner.style.gap
        let rowGap = if (owner.layoutRowGap() > 0) { owner.layoutRowGap() } else { gap }
        let plan = wrapPlan(children, inner.width, gap, rowGap, measurer)
        let paintBase = output.size
        let paintStarts = ArrayList<Int64>()
        let paintZIndexes = ArrayList<Int64>()
        var rowIndex: Int64 = 0
        var cursorY = inner.y
        while (rowIndex < plan.rowStarts.size) {
            let start = plan.rowStarts[rowIndex]
            let end = if (rowIndex + 1 < plan.rowStarts.size) { plan.rowStarts[rowIndex + 1] } else { children.size }
            let rowHeight = plan.rowHeights[rowIndex]
            var cursorX = inner.x
            var index = start
            while (index < end) {
                let child = children[index]
                let width = plan.childWidths[index]
                let naturalHeight = plan.childHeights[index]
                let height = if (child.style.alignY == CJGUI_COMPOSABLE_UI_ALIGN_STRETCH) {
                    rowHeight
                } else if (naturalHeight > rowHeight) {
                    rowHeight
                } else {
                    naturalHeight
                }
                let y = CjguiComposableUiLayoutAllocation.alignedOrigin(cursorY, rowHeight, height, child.style.alignY)
                paintStarts.add(output.size)
                paintZIndexes.add(child.style.zIndex)
                layoutNodeOrReuse(child, CjguiComposableUiRect(cursorX, y, width, height), clipConstraints, output,
                    measurer, inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
                cursorX += width + gap
                index += 1
            }
            cursorY += rowHeight + rowGap
            rowIndex += 1
        }
        orderSiblingPaintBlocks(output, paintBase, paintStarts, paintZIndexes)
    }

    private static func aspectContentSize(node: CjguiComposableUiNode, width: Int64,
        height: Int64): (Int64, Int64) {
        let spec = match (node.layoutSpec) {
            case Some(value) => value
            case None => CjguiComposableUiLayoutSpec(CJGUI_COMPOSABLE_UI_LAYOUT_ASPECT_RATIO)
        }
        if (spec.aspectWidth <= 0 || spec.aspectHeight <= 0) {
            return (0, 0)
        }
        var contentWidth = if (width > 0) { width } else { 0 }
        var contentHeight = if (contentWidth > 0) {
            contentWidth.saturatingMul(spec.aspectHeight) / spec.aspectWidth
        } else {
            0
        }
        if (contentWidth <= 0 && height > 0) {
            contentHeight = height
            contentWidth = contentHeight.saturatingMul(spec.aspectWidth) / spec.aspectHeight
        }
        if (height > 0 && contentHeight > height) {
            contentHeight = height
            contentWidth = contentHeight.saturatingMul(spec.aspectWidth) / spec.aspectHeight
        }
        if (width > 0 && contentWidth > width) {
            contentWidth = width
            contentHeight = contentWidth.saturatingMul(spec.aspectHeight) / spec.aspectWidth
        }
        if (contentWidth < 0) { contentWidth = 0 }
        if (contentHeight < 0) { contentHeight = 0 }
        return (contentWidth, contentHeight)
    }

    /// One child constrained to the declared ratio. Width is primary when both
    /// parent extents exist; a smaller parent height then drives the width.
    private static func layoutAspectRatio(node: CjguiComposableUiNode,
        children: ArrayList<CjguiComposableUiNode>, inner: CjguiComposableUiRect,
        clipConstraints: ArrayList<CjguiComposableUiClipConstraint>, output: ArrayList<CjguiComposableUiLayoutNode>,
        measurer: CjguiComposableUiTextMeasurer, inputScope: String, work: CjguiComposableUiLayoutWorkCounter,
        reuseCache: ?CjguiComposableUiLayoutReuseCache, reuseDepth: Int64,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        if (children.size == 0) {
            return
        }
        let size = aspectContentSize(node, inner.width, inner.height)
        let x = CjguiComposableUiLayoutAllocation.alignedOrigin(inner.x, inner.width, size[0], node.style.alignX)
        let y = CjguiComposableUiLayoutAllocation.alignedOrigin(inner.y, inner.height, size[1], node.style.alignY)
        layoutNodeOrReuse(children[0], CjguiComposableUiRect(x, y, size[0], size[1]), clipConstraints, output, measurer,
            inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
    }

    /// Paint order only. Every sibling was emitted as one contiguous preorder
    /// subtree, so a stable insertion sort of those whole blocks reorders
    /// painting and hit routing without moving any geometry. Moving the block
    /// also moves an `effectGroup` node together with its subtree count, so an
    /// effect group's array interval is never split by zIndex. Equal values
    /// keep authored order; all-zero siblings are left untouched.
    static func orderSiblingPaintBlocks(output: ArrayList<CjguiComposableUiLayoutNode>, base: Int64,
        starts: ArrayList<Int64>, zIndexes: ArrayList<Int64>): Unit {
        if (starts.size < 2) {
            return
        }
        var sorted = true
        var index: Int64 = 1
        while (index < starts.size) {
            if (zIndexes[index] < zIndexes[index - 1]) {
                sorted = false
                break
            }
            index += 1
        }
        if (sorted) {
            return
        }
        let order = ArrayList<Int64>()
        index = 0
        while (index < starts.size) {
            order.add(index)
            index += 1
        }
        index = 1
        while (index < order.size) {
            let current = order[index]
            var position = index - 1
            while (position >= 0 && zIndexes[order[position]] > zIndexes[current]) {
                order[position + 1] = order[position]
                position -= 1
            }
            order[position + 1] = current
            index += 1
        }
        let staged = ArrayList<CjguiComposableUiLayoutNode>()
        for (position in order) {
            let start = starts[position]
            let end = if (position + 1 < starts.size) {
                starts[position + 1]
            } else {
                output.size
            }
            var cursor = start
            while (cursor < end) {
                staged.add(output[cursor])
                cursor += 1
            }
        }
        while (output.size > base) {
            let _ = output.remove(at: output.size - 1)
        }
        output.add(all: staged)
    }

    /// Allocate the two panes and handle from one bounded track. The handle
    /// receives the exact middle bounds even when the window is smaller than
    /// both requested minima; no negative or overflowing geometry escapes the
    /// canonical scene.
    private static func layoutSplitView(owner: CjguiComposableUiNode, children: ArrayList<CjguiComposableUiNode>,
        inner: CjguiComposableUiRect, clipConstraints: ArrayList<CjguiComposableUiClipConstraint>,
        output: ArrayList<CjguiComposableUiLayoutNode>, measurer: CjguiComposableUiTextMeasurer, inputScope: String,
        work: CjguiComposableUiLayoutWorkCounter, reuseCache: ?CjguiComposableUiLayoutReuseCache, reuseDepth: Int64,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        if (children.size < 3) {
            return
        }
        let handleSize = if (owner.splitHandleThickness() > 0) {
            owner.splitHandleThickness()
        } else {
            1
        }
        let track = if (owner.splitAxis() == CjguiComposableUiSplitAxis.VERTICAL) {
            inner.height
        } else {
            inner.width
        }
        // A split whose author bound shared view state takes its current size from
        // that state, so a divider drag changes geometry without rebuilding the
        // structure or inventing a business version.
        let requestedFirst = owner.layoutSplitFirstSize()
        let firstSize = CjguiComposableUiSplitGeometry.firstSizeForTrack(requestedFirst, track, handleSize,
            owner.splitMinFirst(), owner.splitMinSecond())
        let available = if (track > handleSize) {
            track - handleSize
        } else {
            0
        }
        let boundedFirst = if (firstSize > available) {
            available
        } else if (firstSize < 0) {
            0
        } else {
            firstSize
        }
        if (let Some(state) <- owner.splitState) {
            // The staged fact carries the width this solve REALLY allocated, so the
            // accepted geometry (drag origin, keyboard base) never has to be derived
            // from a request that may never have been solved.
            CjguiComposableUiLayoutEngine.recordStagedSplitTrack(work, state, track, handleSize, boundedFirst)
        }
        let secondSize = if (available > boundedFirst) {
            available - boundedFirst
        } else {
            0
        }
        if (owner.splitAxis() == CjguiComposableUiSplitAxis.VERTICAL) {
            layoutNodeOrReuse(children[0], CjguiComposableUiRect(inner.x, inner.y, inner.width, boundedFirst),
                clipConstraints, output, measurer, inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
            layoutNodeOrReuse(children[1], CjguiComposableUiRect(inner.x, inner.y + boundedFirst, inner.width,
                handleSize), clipConstraints, output, measurer, inputScope, work, reuseCache, reuseDepth + 1,
                identityRegistry)
            layoutNodeOrReuse(children[2],
                CjguiComposableUiRect(inner.x, inner.y + boundedFirst + handleSize, inner.width, secondSize),
                clipConstraints, output, measurer, inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
            return
        }
        layoutNodeOrReuse(children[0], CjguiComposableUiRect(inner.x, inner.y, boundedFirst, inner.height),
            clipConstraints, output, measurer, inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
        layoutNodeOrReuse(children[1], CjguiComposableUiRect(inner.x + boundedFirst, inner.y, handleSize, inner.height),
            clipConstraints, output, measurer, inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
        layoutNodeOrReuse(children[2],
            CjguiComposableUiRect(inner.x + boundedFirst + handleSize, inner.y, secondSize, inner.height),
            clipConstraints, output, measurer, inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
    }

    /// A tab container presents exactly ONE page: the title row on top and the
    /// ACTIVE page below it. Every other page is emitted as a ZERO-SIZE layout
    /// node that keeps its identity and its inactive marker, but its subtree is
    /// not measured, hit-tested or drawn — hiding is not deletion, and a hidden
    /// page never pays text measurement or paint cost.
    private static func tabsTitleBandHeight(owner: CjguiComposableUiNode): Int64 {
        return if (owner.tabsTitleHeight > 0) {
            owner.tabsTitleHeight
        } else {
            1
        }
    }

    private static func tabsPageGap(owner: CjguiComposableUiNode): Int64 {
        return if (owner.style.gap > 0) {
            owner.style.gap
        } else {
            0
        }
    }

    private static func tabsPageIsActive(owner: CjguiComposableUiNode, page: CjguiComposableUiNode): Bool {
        let activeKey = owner.layoutTabsActiveKey()
        return page.tabsPageActive || (activeKey.size > 0 && page.tabsPageKey == activeKey)
    }

    /// Intrinsic tabs height uses the same title, gap and active-page rules as
    /// layoutTabs. A hidden page cannot enlarge its parent scroll extent.
    private static func tabsNaturalHeight(owner: CjguiComposableUiNode, availableWidth: Int64,
        measurer: CjguiComposableUiTextMeasurer): Int64 {
        let children = owner.children()
        if (children.size == 0) {
            return owner.style.padding * 2
        }
        let innerWidth = maxValue(0, availableWidth - owner.style.padding * 2)
        var bodyHeight: Int64 = 0
        var hasActivePage = false
        var index = 1
        while (index < children.size) {
            if (tabsPageIsActive(owner, children[index])) {
                hasActivePage = true
                bodyHeight = maxValue(bodyHeight, preferredHeight(children[index], innerWidth, measurer))
            }
            index += 1
        }
        let activeContribution = if (hasActivePage) {
            tabsPageGap(owner) + bodyHeight
        } else {
            0
        }
        return owner.style.padding * 2 + tabsTitleBandHeight(owner) + activeContribution
    }

    private static func layoutTabs(owner: CjguiComposableUiNode, children: ArrayList<CjguiComposableUiNode>,
        inner: CjguiComposableUiRect, clipConstraints: ArrayList<CjguiComposableUiClipConstraint>,
        output: ArrayList<CjguiComposableUiLayoutNode>, measurer: CjguiComposableUiTextMeasurer, inputScope: String,
        work: CjguiComposableUiLayoutWorkCounter, reuseCache: ?CjguiComposableUiLayoutReuseCache, reuseDepth: Int64,
        identityRegistry: ?CjguiComposableUiIdentityRegistry): Unit {
        if (children.size == 0) {
            return
        }
        let titleHeight = tabsTitleBandHeight(owner)
        let boundedTitle = if (titleHeight > inner.height) {
            inner.height
        } else {
            titleHeight
        }
        layoutNodeOrReuse(children[0], CjguiComposableUiRect(inner.x, inner.y, inner.width, boundedTitle),
            clipConstraints, output, measurer, inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
        // The container's declared gap separates the title row from the page
        // body, so the property a declaration may carry is really consumed.
        let gap = tabsPageGap(owner)
        let bodyTop = inner.y + boundedTitle + gap
        let bodyHeight = if (inner.height > boundedTitle + gap) {
            inner.height - boundedTitle - gap
        } else {
            0
        }
        var index = 1
        while (index < children.size) {
            let page = children[index]
            if (tabsPageIsActive(owner, page)) {
                layoutNodeOrReuse(page, CjguiComposableUiRect(inner.x, bodyTop, inner.width, bodyHeight),
                    clipConstraints, output, measurer, inputScope, work, reuseCache, reuseDepth + 1, identityRegistry)
            } else {
                // A hidden page keeps its identity in the scene with an EMPTY rect:
                // the instance projection publishes it as inactive/invisible and
                // no text is measured for it.
                output.add(
                    CjguiComposableUiLayoutNode(page, CjguiComposableUiRect(inner.x, bodyTop, 0, 0),
                        CjguiComposableUiRect(inner.x, bodyTop, 0, 0), inputScopeId: inputScope))
                work.hiddenTabPageCount += 1
            }
            index += 1
        }
    }

    private static func preferredWidth(node: CjguiComposableUiNode, measurer: CjguiComposableUiTextMeasurer): Int64 {
        if (let Some(cursor) <- cjguiStaticCursorFor(node)) {
            if (let Some(width) <- cursor.preferredWidth) { return width }
            let width = preferredWidthUncached(node, measurer)
            cursor.preferredWidth = Some(width)
            return width
        }
        return preferredWidthUncached(node, measurer)
    }

    private static func preferredWidthUncached(node: CjguiComposableUiNode, measurer: CjguiComposableUiTextMeasurer): Int64 {
        if (node.style.fixedWidth > 0) {
            return node.style.fixedWidth
        }
        let mode = node.layoutMode()
        if (mode == CJGUI_COMPOSABLE_UI_LAYOUT_STACK || mode == CJGUI_COMPOSABLE_UI_LAYOUT_WRAP ||
            mode == CJGUI_COMPOSABLE_UI_LAYOUT_ASPECT_RATIO || node.nodeKind == CJGUI_COMPOSABLE_UI_VERTICAL) {
            var maximum: Int64 = 0
            for (child in node.children()) {
                maximum = maxValue(maximum, preferredWidth(child, measurer))
            }
            return CjguiComposableUiLayoutAllocation.constrainedLength(maximum + node.style.padding * 2, node.style.fixedWidth, node.style.minWidth,
                node.style.maxWidth, node.style.idealWidth)
        }
        // R5: a horizontal container's natural width is its children plus the
        // inter-child gaps and padding. Without this, an action row of
        // fixed-width buttons measured as a bare 24pt fallback and overflowed
        // the viewport. The same calculation serves handwritten and generated
        // trees because both go through this one measurement.
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_HORIZONTAL) {
            var total: Int64 = 0
            let children = node.children()
            for (child in children) {
                total += preferredWidth(child, measurer)
            }
            let gaps = if (children.size > 1) { (children.size - 1) * node.style.gap } else {
                0
            }
            return CjguiComposableUiLayoutAllocation.constrainedLength(total + gaps + node.style.padding * 2, node.style.fixedWidth,
                node.style.minWidth, node.style.maxWidth, node.style.idealWidth)
        }
        let labelWidth = measurer.measure(node.label, node.style, 0).width
        let valueWidth = measureNodeText(node, 0, measurer).width
        let textWidth = maxValue(labelWidth, valueWidth)
        let intrinsic = if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            // The draw path insets the glyph rect by
            // CJGUI_COMPOSABLE_UI_TEXT_HORIZONTAL_INSET on EACH side, so the
            // natural width must carry both insets. With a bare `+4` a text node
            // sized to its own text had ~10pt less drawable width than it needed
            // and clipped the trailing glyphs (visible in the editor's status
            // counters, where "行 21" lost its number).
            maxValue(16, valueWidth + CJGUI_COMPOSABLE_UI_TEXT_HORIZONTAL_INSET * 2)
        } else if (node.nodeKind == CJGUI_COMPOSABLE_UI_BUTTON) {
            maxValue(64, valueWidth + 20)
        } else if (node.nodeKind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT) {
            maxValue(96, labelWidth + 38)
        } else if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || node.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
            node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
            maxValue(140, textWidth + 36)
        } else if (node.nodeKind == CJGUI_COMPOSABLE_UI_IMAGE) {
            96
        } else {
            maxValue(24, textWidth + node.style.padding * 2)
        }
        return CjguiComposableUiLayoutAllocation.constrainedLength(intrinsic, node.style.fixedWidth, node.style.minWidth, node.style.maxWidth,
            node.style.idealWidth)
    }
    private static func preferredHeight(node: CjguiComposableUiNode, availableWidth: Int64,
        measurer: CjguiComposableUiTextMeasurer): Int64 {
        // A complete intrinsic calculation is reusable inside this one frozen
        // candidate. Budget/worker exceptions store nothing; a new candidate
        // gets a fresh input object, and mutable list heights stay uncached.
        if (let Some(pacer) <- (measurer as CjguiComposableUiLayoutPacer)) { pacer.checkpointLayoutSlice() }
        if (node.layoutHeightOverride() > 0 || node.style.fixedHeight > 0) {
            return preferredHeightUncached(node, availableWidth, measurer)
        }
        if (let Some(inputs) <- node.preparedLayoutInputs) {
            if (let Some(cursor) <- inputs.staticCursor()) { cursor.noteIntrinsicAttempt(availableWidth) }
            if (let Some(height) <- inputs.cachedIntrinsicHeight(availableWidth)) { return height }
            let height = preferredHeightUncached(node, availableWidth, measurer)
            inputs.rememberIntrinsicHeight(availableWidth, height)
            return height
        }
        return preferredHeightUncached(node, availableWidth, measurer)
    }

    private static func preferredHeightUncached(node: CjguiComposableUiNode, availableWidth: Int64,
        measurer: CjguiComposableUiTextMeasurer): Int64 {
        if (node.layoutHeightOverride() > 0) {
            return node.layoutHeightOverride()
        }
        if (node.style.fixedHeight > 0) {
            return node.style.fixedHeight
        }
        // Text receives a small, explicit vertical draw allowance. The
        // renderer uses the corresponding inset, so a measured line is never
        // clipped merely because the font's line box fills its node bounds.
        let intrinsic = if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            readonlyTextHeight(node, availableWidth, measurer) + 4
        } else if (node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
            120
        } else if (node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
            let contentWidth = CjguiComposableUiLayoutAllocation.textContentWidth(availableWidth)
            let multiline = measurer as CjguiComposableUiMultilineNaturalHeightMeasurer
            let contentHeight = if (let Some(capable) <- multiline) {
                if (let Some(height) <- capable.multilineNaturalContentHeight(node.value, node.style, contentWidth)) {
                    height
                } else {
                    measurer.measure(node.value, node.style, contentWidth).height
                }
            } else {
                measurer.measure(node.value, node.style, contentWidth).height
            }
            maxValue(72, contentHeight + 12)
        } else if (node.isTabsContainer()) {
            tabsNaturalHeight(node, availableWidth, measurer)
        } else if (node.nodeKind == CJGUI_COMPOSABLE_UI_VERTICAL || node.nodeKind == CJGUI_COMPOSABLE_UI_HORIZONTAL) {
            naturalHeight(node, availableWidth, measurer)
        } else if (node.nodeKind == CJGUI_COMPOSABLE_UI_IMAGE) {
            96
        } else {
            maxValue(30, measurer.measure(node.value, node.style, availableWidth).lineHeight + 12)
        }
        return CjguiComposableUiLayoutAllocation.constrainedLength(intrinsic, node.style.fixedHeight, node.style.minHeight, node.style.maxHeight,
            node.style.idealHeight)
    }
    private static func measureNodeText(node: CjguiComposableUiNode, width: Int64,
        measurer: CjguiComposableUiTextMeasurer): CjguiComposableUiTextMeasurement {
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && cjguiTextRunsAffectMetrics(node.style, node.textStyleRuns)) {
            if (let Some(styled) <- (measurer as CjguiComposableUiStyledTextMeasurer)) {
                return styled.measureStyled(node.value, node.style, node.textStyleRuns, width)
            }
        }
        return measurer.measure(node.value, node.style, width)
    }
    private static func readonlyTextHeight(node: CjguiComposableUiNode, width: Int64,
        measurer: CjguiComposableUiTextMeasurer): Int64 {
        let contentWidth = CjguiComposableUiLayoutAllocation.textContentWidth(width)
        let limit = if (node.style.textMaxLines > 0) { node.style.textMaxLines }
            else if (node.style.textOverflow == "ellipsis") { 1 } else { 0 }
        if (limit > 0 && !node.value.isEmpty() && cjguiMeasuresLimitedReadonlyText()) {
            if (let Some(layout) <- (measurer as CjguiComposableUiLayoutMeasurer)) {
                if (layout.hasStyledMeasurer()) {
                    // Fallback fonts can give the two retained fragments
                    // different heights. Ask the same TextKit layout used
                    // for styled runs, including the actual line limit.
                    return layout.measureStyled(node.value, node.style, node.textStyleRuns, contentWidth).height
                }
            }
        }
        let measured = measureNodeText(node, contentWidth, measurer)
        if (cjguiTextRunsAffectMetrics(node.style, node.textStyleRuns)) { return measured.height }
        return if (limit > 0 && measured.height > measured.lineHeight * limit) {
            measured.lineHeight * limit
        } else { measured.height }
    }
    private static func naturalHeight(node: CjguiComposableUiNode, availableWidth: Int64,
        measurer: CjguiComposableUiTextMeasurer): Int64 {
        if (node.virtualContentHeight() > 0) {
            return node.virtualContentHeight()
        }
        if (node.style.fixedHeight > 0) {
            return node.style.fixedHeight
        }
        let children = node.children()
        if (children.size == 0) {
            return node.style.padding * 2
        }
        let innerWidth = if (availableWidth > node.style.padding * 2) {
            availableWidth - node.style.padding * 2
        } else {
            0
        }
        let mode = node.layoutMode()
        if (mode == CJGUI_COMPOSABLE_UI_LAYOUT_STACK) {
            var maximum: Int64 = 0
            for (child in children) {
                let preferredW = preferredWidth(child, measurer)
                let childWidth = if (child.style.alignX == CJGUI_COMPOSABLE_UI_ALIGN_STRETCH) {
                    innerWidth
                } else if (innerWidth > 0 && preferredW > innerWidth) {
                    innerWidth
                } else {
                    preferredW
                }
                maximum = maxValue(maximum, preferredHeight(child, childWidth, measurer))
            }
            return maximum + node.style.padding * 2
        }
        if (mode == CJGUI_COMPOSABLE_UI_LAYOUT_WRAP) {
            let rowGap = if (node.layoutRowGap() > 0) { node.layoutRowGap() } else { node.style.gap }
            let plan = wrapPlan(children, innerWidth, node.style.gap, rowGap, measurer)
            return plan.totalHeight + node.style.padding * 2
        }
        if (mode == CJGUI_COMPOSABLE_UI_LAYOUT_ASPECT_RATIO) {
            if (let Some(spec) <- node.layoutSpec) {
                if (spec.aspectWidth > 0 && spec.aspectHeight > 0 && innerWidth > 0) {
                    return innerWidth.saturatingMul(spec.aspectHeight) / spec.aspectWidth + node.style.padding * 2
                }
            }
            return node.style.padding * 2
        }
        if (let Some(cursor) <- cjguiStaticCursorFor(node)) {
            let horizontal = CjguiComposableUiLayoutAllocation.usesHorizontalFlow(node, innerWidth)
            let widths = if (horizontal) {
                resolvedHorizontalWidths(children, innerWidth, node.style.gap, measurer)
            } else {
                cursor.solveSizes(CJGUI_STATIC_NATURAL_WIDTHS, innerWidth, children.size, { i =>
                    crossAxisLength(children[i], innerWidth, innerWidth, true, measurer)
                })
            }
            let heights = cursor.solveSizes(CJGUI_STATIC_NATURAL_HEIGHTS, innerWidth, children.size, { i =>
                preferredHeight(children[i], widths[i], measurer)
            })
            var height = if (horizontal) { 0 } else { (children.size - 1) * node.style.gap }
            for (childHeight in heights) {
                height = if (horizontal) { maxValue(height, childHeight) } else { height + childHeight }
            }
            return height + node.style.padding * 2
        }
        if (CjguiComposableUiLayoutAllocation.usesHorizontalFlow(node, innerWidth)) {
            var maximum: Int64 = 0
            let widths = resolvedHorizontalWidths(children, innerWidth, node.style.gap, measurer)
            var index: Int64 = 0
            while (index < children.size) {
                maximum = maxValue(maximum, preferredHeight(children[index], widths[index], measurer))
                index += 1
            }
            return maximum + node.style.padding * 2
        }
        var total = node.style.padding * 2;
        var index: Int64 = 0
        while (index < children.size) {
            let childWidth = crossAxisLength(children[index], innerWidth, innerWidth, true, measurer)
            total += preferredHeight(children[index], childWidth, measurer)
            if (index + 1 < children.size) {
                total += node.style.gap
            };
            index += 1
        }
        return total
    }
    /// The same primary-axis allocation must drive both `layoutHorizontal`
    /// and a horizontal container's natural height.  In particular, wrapped
    /// descendants receive their final row width before their height is read.
    private static func resolvedHorizontalWidths(children: ArrayList<CjguiComposableUiNode>, availableWidth: Int64,
        gap: Int64, measurer: CjguiComposableUiTextMeasurer): ArrayList<Int64> {
        let widths = ArrayList<Int64>()
        var total: Int64 = if (children.size > 1) {
            gap * (children.size - 1)
        } else {
            0
        }
        var grow: Int64 = 0
        for (child in children) {
            let width = preferredWidth(child, measurer)
            widths.add(width);
            total += width
            grow += child.style.growX
        }
        CjguiComposableUiLayoutAllocation.distributeGrowth(widths, children, if (availableWidth > total) {
            availableWidth - total
        } else {
            0
        }, grow, true)
        CjguiComposableUiLayoutAllocation.shrinkToFit(widths, children, if (total > availableWidth) {
            total - availableWidth
        } else {
            0
        }, true)
        return widths
    }
    /// `crossAxisAvailable` is the parent space a stretch child can fill.
    /// `textMeasurementWidth` is intentionally separate: a row child may
    /// have a narrow allocated width but live in a tall row, so natural text
    /// height must wrap by width while stretch resolves by row height.
    private static func crossAxisLength(node: CjguiComposableUiNode, crossAxisAvailable: Int64,
        textMeasurementWidth: Int64, horizontalAxis: Bool, measurer: CjguiComposableUiTextMeasurer): Int64 {
        let alignment = if (horizontalAxis) {
            node.style.alignX
        } else {
            node.style.alignY
        }
        if (alignment == CJGUI_COMPOSABLE_UI_ALIGN_STRETCH) {
            return if (horizontalAxis) {
                CjguiComposableUiLayoutAllocation.constrainedLength(crossAxisAvailable, node.style.fixedWidth, node.style.minWidth, node.style.maxWidth, 0)
            } else {
                CjguiComposableUiLayoutAllocation.constrainedLength(crossAxisAvailable, node.style.fixedHeight, node.style.minHeight, node
                    .style
                    .maxHeight, 0)
            }
        }
        return if (horizontalAxis) {
            let preferred = preferredWidth(node, measurer)
            // A natural width may wrap within its parent. Explicit fixed and
            // minimum widths remain authoritative even if they overflow.
            if (node.style.fixedWidth <= 0 && preferred > crossAxisAvailable) {
                maxValue(crossAxisAvailable, node.style.minWidth)
            } else {
                preferred
            }
        } else {
            preferredHeight(node, textMeasurementWidth, measurer)
        }
    }
    private static func maxValue(left: Int64, right: Int64): Int64 {
        return if (left > right) {
            left
        } else {
            right
        }
    }
    private static func clipConstraintBounds(constraints: ArrayList<CjguiComposableUiClipConstraint>): CjguiComposableUiRect {
        if (constraints.size == 0) {
            return CjguiComposableUiRect(0, 0, 0, 0)
        }
        var bounds = constraints[0].rect
        var index: Int64 = 1
        while (index < constraints.size) {
            bounds = bounds.intersect(constraints[index].rect)
            index += 1
        }
        return bounds
    }
    private static func containsString(values: ArrayList<String>, candidate: String): Bool {
        for (value in values) {
            if (value == candidate) {
                return true
            }
        }
        return false
    }
    private static func firstDuplicateNodeIdDiagnostic(nodes: ArrayList<CjguiComposableUiLayoutNode>): String {
        // Keep the normal identity check linear and allocate descriptions
        // only on the first collision.
        let seen = HashMap<Int64, Int64>()
        var index: Int64 = 0
        while (index < nodes.size) {
            let nodeId = nodes[index].nodeId
            if (let Some(firstIndex) <- seen.get(nodeId)) {
                let diagnostic = "id=${nodeId} first_index=${firstIndex} " +
                    duplicateNodeDeclaration(nodes[firstIndex]) +
                    " second_index=${index} " + duplicateNodeDeclaration(nodes[index])
                println("PHAROS_DUPLICATE_NODE_ID ${diagnostic}")
                return diagnostic
            }
            let _ = seen.add(nodeId, index)
            index += 1
        }
        return ""
    }

    private static func duplicateNodeDeclaration(node: CjguiComposableUiLayoutNode): String {
        let identity = if (node.identityKey.size <= 128) {
            node.identityKey.replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")
        } else { "unavailable" }
        return "kind=${node.nodeKind} identity=${identity}"
    }

    private static func firstUnresolvedScopedIdentity(node: CjguiComposableUiNode): String {
        if (node.hasUnresolvedScopedIdentity()) {
            if (let Some(identity) <- node.scopedIdentity()) {
                return "identity_resolution_required_scope_key_${identity.diagnosticKey()}"
            }
        }
        for (child in node.children()) {
            let childIssue = firstUnresolvedScopedIdentity(child)
            if (childIssue.size > 0) {
                return childIssue
            }
        }
        return ""
    }
}
