package cjgui

import std.collection.*
import std.math.*
import std.overflow.*

/// Exact accepted presentation rectangle. Integer layout remains the public
/// `bounds` contract; this value includes only the post-layout translation.
public class CjguiComposableUiVisualRect {
    public let x: Float64
    public let y: Float64
    public let width: Float64
    public let height: Float64
    public init(x: Float64, y: Float64, width: Float64, height: Float64) {
        this.x = x
        this.y = y
        this.width = width
        this.height = height
    }
    public func contains(x: Float64, y: Float64): Bool {
        return x >= this.x && y >= this.y && x < this.x + width && y < this.y + height
    }
}

/// One node's immutable resolved translation and the translation of each
/// original clip owner. The latter must not follow a translated child when
/// its clipping ancestor stayed still.
public class CjguiComposableUiVisualGeometry {
    public let translateX: Float64
    public let translateY: Float64
    /// Paint-only per-node scale resolved by the shared style. Descendants do
    /// not inherit it; each node's own paint scales around its own centre.
    public let scaleX: Float64
    public let scaleY: Float64
    private let clipOwnerXs: ArrayList<Float64>
    private let clipOwnerYs: ArrayList<Float64>
    public init(translateX: Float64, translateY: Float64, clipOwnerXs: ArrayList<Float64>,
        clipOwnerYs: ArrayList<Float64>, scaleX!: Float64 = 1.0, scaleY!: Float64 = 1.0) {
        this.translateX = translateX
        this.translateY = translateY
        this.scaleX = scaleX
        this.scaleY = scaleY
        this.clipOwnerXs = ArrayList<Float64>(clipOwnerXs)
        this.clipOwnerYs = ArrayList<Float64>(clipOwnerYs)
    }
    public func clipCount(): Int64 { return clipOwnerXs.size }
    public func clipTranslateX(index: Int64): Float64 { return clipOwnerXs[index] }
    public func clipTranslateY(index: Int64): Float64 { return clipOwnerYs[index] }
    public func visualBounds(bounds: CjguiComposableUiRect): CjguiComposableUiVisualRect {
        return CjguiComposableUiVisualRect(Float64(bounds.x) + translateX,
            Float64(bounds.y) + translateY, Float64(bounds.width), Float64(bounds.height))
    }
    /// Undo this accepted node's cumulative translation before applying a
    /// layout-space control rule. The caller keeps the exact point until its
    /// existing integer rule makes one final quantization.
    public func windowToLayoutX(windowX: Float64): Float64 { return windowX - translateX }
    public func windowToLayoutY(windowY: Float64): Float64 { return windowY - translateY }
    public func layoutToWindowX(layoutX: Float64): Float64 { return layoutX + translateX }
    public func layoutToWindowY(layoutY: Float64): Float64 { return layoutY + translateY }
    /// The divider's accepted bounds begin at the accepted first pane's end.
    /// A drag uses track-local distance, with the original grab point removed.
    /// Native's compatibility integer point uses half-away rounding; perform
    /// that rounding ONCE after inverse mapping rather than before it.
    public func windowToSplitTrackPointX(divider: CjguiComposableUiRect, acceptedFirst: Int64,
        windowX: Float64, grabOffset: Float64): Int64 {
        let local = windowToLayoutX(windowX) - Float64(divider.x) + Float64(acceptedFirst) - grabOffset
        if (local <= -1000000000.0) { return -1000000000 }
        if (local >= 1000000000.0) { return 1000000000 }
        return Int64(if (local >= 0.0) { floor(local + 0.5) } else { ceil(local - 0.5) })
    }
    /// The vertical split's counterpart on the main-axis Y: the same accepted
    /// track-local rule, the same single quantization, so a vertical divider
    /// drag maps through the geometry exactly like the horizontal one.
    public func windowToSplitTrackPointY(divider: CjguiComposableUiRect, acceptedFirst: Int64,
        windowY: Float64, grabOffset: Float64): Int64 {
        let local = windowToLayoutY(windowY) - Float64(divider.y) + Float64(acceptedFirst) - grabOffset
        if (local <= -1000000000.0) { return -1000000000 }
        if (local >= 1000000000.0) { return 1000000000 }
        return Int64(if (local >= 0.0) { floor(local + 0.5) } else { ceil(local - 0.5) })
    }
    /// Each clip retains the translation of its creator, independently of a
    /// descendant node's own translation.
    public func visualClipAt(constraints: ArrayList<CjguiComposableUiClipConstraint>,
        index: Int64): CjguiComposableUiVisualRect {
        let rect = constraints[index].rect
        return CjguiComposableUiVisualRect(Float64(rect.x) + clipOwnerXs[index],
            Float64(rect.y) + clipOwnerYs[index], Float64(rect.width), Float64(rect.height))
    }
    public func containsClips(constraints: ArrayList<CjguiComposableUiClipConstraint>,
        x: Float64, y: Float64): Bool {
        if (constraints.size != clipOwnerXs.size) { return false }
        var index: Int64 = 0
        while (index < constraints.size) {
            let clip = constraints[index]
            let rect = clip.rect
            let left = Float64(rect.x) + clipOwnerXs[index]
            let top = Float64(rect.y) + clipOwnerYs[index]
            let width = Float64(rect.width)
            let height = Float64(rect.height)
            if (x < left || y < top || x >= left + width || y >= top + height) { return false }
            let radius = Float64(clip.cornerRadius)
            if (radius > 0.0) {
                let centreX = if (x < left + radius) { left + radius } else if (x > left + width - radius) {
                    left + width - radius
                } else { x }
                let centreY = if (y < top + radius) { top + radius } else if (y > top + height - radius) {
                    top + height - radius
                } else { y }
                let dx = x - centreX
                let dy = y - centreY
                if (dx * dx + dy * dy > radius * radius) { return false }
            }
            index += 1
        }
        return true
    }
}

/// One accepted visual clip and the innermost-to-outermost scroll prefix that
/// can move the target relative to its owner. -1 means target and clip move
/// together, so scrolling cannot repair a missing intersection.
class CjguiComposableUiRevealClip {
    let rect: CjguiComposableUiVisualRect
    let scrollPrefix: Int64
    init(rect: CjguiComposableUiVisualRect, scrollPrefix: Int64) {
        this.rect = rect
        this.scrollPrefix = scrollPrefix
    }
}

class CjguiComposableUiRevealPlan {
    let reason: String
    let offsets: ArrayList<Int64>
    init(reason: String, offsets: ArrayList<Int64>) {
        this.reason = reason
        this.offsets = offsets
    }
    func isReachable(): Bool { return reason != "reveal_unreachable" && reason != "reveal_geometry_invalid" }
}

/// Solve a chain of integer scroll offsets against the *visual* target and
/// every real clip owner. Prefix sums capture that an inner scroll moves the
/// target under an outer clip while the outer clip itself stays put. Resolve
/// the entire chain before changing any viewport request: an unreachable outer
/// clip cannot leave a stray pending inner request or an endless refresh.
class CjguiComposableUiRevealPlanner {
    private static func bounded(value: Int64, lower: Int64, upper: Int64): Int64 {
        if (value < lower) { return lower }
        if (value > upper) { return upper }
        return value
    }
    static func plan(target: CjguiComposableUiVisualRect, clips: ArrayList<CjguiComposableUiRevealClip>,
        acceptedOffsets: ArrayList<Int64>, maximumOffsets: ArrayList<Int64>,
        preferredOffsets!: ?ArrayList<Int64> = None): CjguiComposableUiRevealPlan {
        let count = acceptedOffsets.size
        let empty = ArrayList<Int64>()
        if (count != maximumOffsets.size || target.height <= 0.0) {
            return CjguiComposableUiRevealPlan("reveal_geometry_invalid", empty)
        }
        let preferences = match (preferredOffsets) {
            case Some(value) => value
            case None => ArrayList<Int64>(acceptedOffsets)
        }
        if (preferences.size != count) {
            return CjguiComposableUiRevealPlan("reveal_geometry_invalid", empty)
        }
        let allowedLow = ArrayList<Int64>()
        let allowedHigh = ArrayList<Int64>()
        var index: Int64 = 0
        while (index < count) {
            allowedLow.add(-2000000000)
            allowedHigh.add(2000000000)
            index += 1
        }
        for (clip in clips) {
            if (clip.rect.height <= 0.0 || clip.scrollPrefix < -1 || clip.scrollPrefix >= count) {
                return CjguiComposableUiRevealPlan("reveal_geometry_invalid", empty)
            }
            let lower = Int64(ceil(target.y + target.height - clip.rect.y - clip.rect.height))
            let upper = Int64(floor(target.y - clip.rect.y))
            if (clip.scrollPrefix < 0) {
                if (lower > 0 || upper < 0) { return CjguiComposableUiRevealPlan("reveal_unreachable", empty) }
            } else {
                let slot = clip.scrollPrefix
                if (lower > allowedLow[slot]) { allowedLow[slot] = lower }
                if (upper < allowedHigh[slot]) { allowedHigh[slot] = upper }
            }
        }
        let reachLow = ArrayList<Int64>()
        let reachHigh = ArrayList<Int64>()
        var previousLow: Int64 = 0
        var previousHigh: Int64 = 0
        index = 0
        while (index < count) {
            let accepted = acceptedOffsets[index]
            let maximum = maximumOffsets[index]
            let preferred = preferences[index]
            if (accepted < 0 || maximum < accepted || preferred < 0 || preferred > maximum) {
                return CjguiComposableUiRevealPlan("reveal_geometry_invalid", empty)
            }
            let deltaMin = -accepted
            let deltaMax = maximum - accepted
            let fromLower = previousLow.saturatingAdd(deltaMin)
            let fromUpper = previousHigh.saturatingAdd(deltaMax)
            let lower = if (allowedLow[index] > fromLower) { allowedLow[index] } else { fromLower }
            let upper = if (allowedHigh[index] < fromUpper) { allowedHigh[index] } else { fromUpper }
            if (lower > upper) { return CjguiComposableUiRevealPlan("reveal_unreachable", empty) }
            reachLow.add(lower)
            reachHigh.add(upper)
            previousLow = lower
            previousHigh = upper
            index += 1
        }
        let desired = ArrayList<Int64>()
        index = 0
        while (index < count) { desired.add(preferences[index]); index += 1 }
        if (count > 0) {
            var preferredTotalDelta: Int64 = 0
            index = 0
            while (index < count) {
                preferredTotalDelta = preferredTotalDelta.saturatingAdd(
                    preferences[index] - acceptedOffsets[index])
                index += 1
            }
            var sum = bounded(preferredTotalDelta, reachLow[count - 1], reachHigh[count - 1])
            index = count - 1
            while (index >= 0) {
                let priorLow = if (index > 0) { reachLow[index - 1] } else { 0 }
                let priorHigh = if (index > 0) { reachHigh[index - 1] } else { 0 }
                let deltaMin = -acceptedOffsets[index]
                let deltaMax = maximumOffsets[index] - acceptedOffsets[index]
                let feasibleLow = if (priorLow > sum - deltaMax) { priorLow } else { sum - deltaMax }
                let feasibleHigh = if (priorHigh < sum - deltaMin) { priorHigh } else { sum - deltaMin }
                if (feasibleLow > feasibleHigh) {
                    return CjguiComposableUiRevealPlan("reveal_unreachable", empty)
                }
                let preferredPrior = sum - (preferences[index] - acceptedOffsets[index])
                let prior = bounded(preferredPrior, feasibleLow, feasibleHigh)
                desired[index] = acceptedOffsets[index] + sum - prior
                sum = prior
                index -= 1
            }
        }
        var changed = false
        index = 0
        while (index < count) {
            if (desired[index] != acceptedOffsets[index]) { changed = true }
            index += 1
        }
        return CjguiComposableUiRevealPlan(if (changed) { "reveal_requested" } else { "reveal_visible" }, desired)
    }
}
