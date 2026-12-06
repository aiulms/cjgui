package cjgui

import std.collection.*

const CJGUI_STATIC_VERTICAL_WIDTHS: Int64 = 0
const CJGUI_STATIC_VERTICAL_HEIGHTS: Int64 = 1
const CJGUI_STATIC_HORIZONTAL_HEIGHTS: Int64 = 2
const CJGUI_STATIC_NATURAL_WIDTHS: Int64 = 3
const CJGUI_STATIC_NATURAL_HEIGHTS: Int64 = 4

/// One ordered group of independent sibling calculations. A blocked slot
/// keeps its place and successful siblings keep their exact values. The
/// measurer decides whether another worker may be offered in this slice.
class CjguiStaticLayoutSiblings<T> {
    private let values: Array<?T>
    private var firstUnresolved: Int64 = 0
    init(count: Int64) { values = Array<?T>(count, { _ => None }) }

    func advance(solve: (Int64) -> T, progress: CjguiStaticLayoutProgress): Unit {
        var blocked: ?CjguiLayoutMeasurementNeedWorker = None
        var i = firstUnresolved
        while (i < values.size) {
            if (values[i].isNone()) {
                try {
                    values[i] = Some(solve(i))
                    progress.completed += 1
                } catch (pending: CjguiLayoutMeasurementNeedWorker) {
                    if (!pending.collectPeers) { throw pending }
                    blocked = Some(pending)
                }
            }
            if (i == firstUnresolved && values[i].isSome()) { firstUnresolved += 1 }
            i += 1
        }
        if (let Some(pending) <- blocked) { throw pending }
    }

    func result(index: Int64): T { return values[index].getOrThrow() }
}

/// Shared only by the cloned working tree of one frozen generation. The
/// scene transaction still owns acceptance and rollback of viewport facts.
class CjguiStaticLayoutProgress {
    let resume: Bool
    init(resume: Bool) { this.resume = resume }
    var completed: Int64 = 0
    var intrinsicRevisits: Int64 = 0
    var placementRevisits: Int64 = 0

    func attach(node: CjguiComposableUiNode): Unit {
        if (let Some(inputs) <- node.preparedLayoutInputs) { inputs.staticProgress = Some(this) }
        for (child in node.children()) { attach(child) }
    }
}

private class CjguiStaticLayoutSizedGroup {
    let width: Int64
    let siblings: CjguiStaticLayoutSiblings<Int64>
    init(width: Int64, count: Int64) {
        this.width = width
        siblings = CjguiStaticLayoutSiblings<Int64>(count)
    }
}

/// A cursor belongs to one working declaration node. Each phase sees the
/// widths assigned by the canonical solver. Only fully solved scalar or
/// placed sibling blocks are retained across a worker/budget yield.
class CjguiStaticLayoutCursor {
    private let progress: CjguiStaticLayoutProgress
    private let sizes = HashMap<Int64, CjguiStaticLayoutSizedGroup>()
    private var placement: ?CjguiStaticLayoutSiblings<ArrayList<CjguiComposableUiLayoutNode>> = None
    private var placementBounds: ?CjguiComposableUiRect = None
    private let intrinsicAttempts = HashSet<Int64>()
    private var flow: ?(CjguiComposableUiRect, ArrayList<CjguiComposableUiRect>) = None
    private var placedBefore = false
    var preferredWidth: ?Int64 = None

    init(progress: CjguiStaticLayoutProgress) { this.progress = progress }

    func noteIntrinsicAttempt(width: Int64): Unit {
        if (intrinsicAttempts.contains(width)) {
            progress.intrinsicRevisits += 1
        } else if (intrinsicAttempts.size < 8) {
            intrinsicAttempts.add(width)
        }
    }

    func notePlacementAttempt(): Unit {
        if (placedBefore) { progress.placementRevisits += 1 }
        placedBefore = true
    }

    func solveSizes(phase: Int64, width: Int64, count: Int64, solve: (Int64) -> Int64): ArrayList<Int64> {
        let plan = if (let Some(prior) <- sizes.get(phase) && prior.width == width) {
            prior
        } else {
            let fresh = CjguiStaticLayoutSizedGroup(width, count)
            let _ = sizes.add(phase, fresh)
            fresh
        }
        plan.siblings.advance(solve, progress)
        let result = ArrayList<Int64>()
        for (i in 0..count) { result.add(plan.siblings.result(i)) }
        return result
    }

    func flowPlan(bounds: CjguiComposableUiRect,
        solve: () -> ArrayList<CjguiComposableUiRect>): ArrayList<CjguiComposableUiRect> {
        if (let Some(prior) <- flow && CjguiComposableUiProjectionComparison.sameRect(prior[0], bounds)) {
            return prior[1]
        }
        let plan = solve()
        flow = Some((bounds, plan))
        return plan
    }

    func place(bounds: CjguiComposableUiRect, count: Int64,
        solve: (Int64, ArrayList<CjguiComposableUiLayoutNode>) -> Unit,
        append: (Int64, ArrayList<CjguiComposableUiLayoutNode>) -> Unit): Unit {
        if (placementBounds.isNone() ||
            !CjguiComposableUiProjectionComparison.sameRect(placementBounds.getOrThrow(), bounds)) {
            placementBounds = Some(bounds)
            placement = Some(CjguiStaticLayoutSiblings<ArrayList<CjguiComposableUiLayoutNode>>(count))
        }
        let siblings = placement.getOrThrow()
        siblings.advance({ i =>
            let block = ArrayList<CjguiComposableUiLayoutNode>()
            solve(i, block)
            block
        }, progress)
        for (i in 0..count) { append(i, siblings.result(i)) }
        // The enclosing sibling block now owns these references. Keeping
        // completed blocks at every ancestor would multiply retained output.
        placement = None
        placementBounds = None
    }
}

func cjguiStaticCursorFor(node: CjguiComposableUiNode): ?CjguiStaticLayoutCursor {
    if (let Some(inputs) <- node.preparedLayoutInputs &&
        let Some(progress) <- inputs.staticProgress && progress.resume) {
        return inputs.staticCursor()
    }
    return None
}

func cjguiStaticLayoutSizes(owner: CjguiComposableUiNode, phase: Int64, width: Int64,
    count: Int64, solve: (Int64) -> Int64): ArrayList<Int64> {
    if (let Some(cursor) <- cjguiStaticCursorFor(owner)) {
        return cursor.solveSizes(phase, width, count, solve)
    }
    let result = ArrayList<Int64>()
    for (i in 0..count) { result.add(solve(i)) }
    return result
}

func cjguiStaticLayoutFlowPlan(owner: CjguiComposableUiNode, bounds: CjguiComposableUiRect,
    solve: () -> ArrayList<CjguiComposableUiRect>): ArrayList<CjguiComposableUiRect> {
    if (let Some(cursor) <- cjguiStaticCursorFor(owner)) {
        return cursor.flowPlan(bounds, solve)
    }
    return solve()
}

func cjguiHorizontalChildBounds(child: CjguiComposableUiNode, inner: CjguiComposableUiRect,
    x: Int64, width: Int64, height: Int64): CjguiComposableUiRect {
    let y = CjguiComposableUiLayoutAllocation.alignedOrigin(inner.y, inner.height, height, child.style.alignY)
    return CjguiComposableUiRect(x, y, width, height)
}

/// Only deeper, immutable flow subtrees can retain placed nodes. Root
/// regions still stage the regular cross-pass cache. Scroll, tabs, split
/// tracks and layered children still follow their existing transaction.
func cjguiPlaceLayoutSiblings(owner: CjguiComposableUiNode, children: ArrayList<CjguiComposableUiNode>,
    bounds: CjguiComposableUiRect, depth: Int64, output: ArrayList<CjguiComposableUiLayoutNode>,
    solve: (Int64, ArrayList<CjguiComposableUiLayoutNode>) -> Unit): Unit {
    let base = output.size
    let starts = ArrayList<Int64>()
    let z = ArrayList<Int64>()
    if (let Some(inputs) <- owner.preparedLayoutInputs && depth > 0 && inputs.staticPlacementPure) {
        if (let Some(cursor) <- cjguiStaticCursorFor(owner)) {
            cursor.place(bounds, children.size, solve, { i, block =>
                starts.add(output.size)
                z.add(children[i].style.zIndex)
                output.add(all: block)
            })
            CjguiComposableUiLayoutEngine.orderSiblingPaintBlocks(output, base, starts, z)
            return
        }
    }
    for (i in 0..children.size) {
        starts.add(output.size)
        z.add(children[i].style.zIndex)
        solve(i, output)
    }
    CjguiComposableUiLayoutEngine.orderSiblingPaintBlocks(output, base, starts, z)
}
