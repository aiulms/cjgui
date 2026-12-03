package cjgui

import std.collection.*
import std.convert.*
import std.math.*

/// A slider with this pointer-control role leaves keyboard focus with the
/// current editor when clicked or dragged. Explicit focus still uses the
/// ordinary keyboard and accessibility routes. Experimental on macOS.
public let CJGUI_COMPOSABLE_UI_READING_VIEWPORT_SLIDER_ROLE: String = "reading-viewport-slider"

// Package-internal formatter for the existing opt-in focus/scroll trace.
// Values are read from the target viewport without changing its state.
func cjguiFocusScrollViewportTargetFacts(viewport: CjguiComposableUiScrollViewport,
    sceneVersion: Int64, monotonicNs: UInt64): String {
    return "target_viewport_state=${viewport.viewStateIdentity()} scene=${sceneVersion} " +
        "monotonic_ns=${monotonicNs} owner_window=${viewport.ownerWindowToken()} " +
        "request_generation=${viewport.requestGeneration()} accepted_generation=${viewport.acceptedRequestGeneration()} " +
        "requested=${viewport.offset()} accepted=${viewport.acceptedOffset()} pending=${viewport.hasPendingRequest()}"
}

// The accessibility projection reads the scroll facts this candidate scene was
// laid out with. The native wrapper never stores a second offset: it only
// reports accepted geometry and enqueues the same bounded wheel intent a
// physical gesture uses.
func cjguiNativeScrollProjection(node: CjguiComposableUiLayoutNode,
    nativeNode: CjguiInternalRendererComposableNode): CjguiInternalRendererComposableNode {
    var projected = nativeNode
    if (let Some(viewport) <- node.scrollViewport) {
        let content = viewport.projectedContentExtent()
        let extent = viewport.projectedViewportExtent()
        let minimum = viewport.projectedMinimumOffset()
        let maximum = if (content - extent > minimum) { content - extent } else { minimum }
        projected.scrollProjectionPresent = 1u32
        projected.scrollRangePresent = if (maximum > minimum) { 1u32 } else { 0u32 }
        projected.scrollOffset = viewport.projectedOffset()
        projected.scrollMinimum = minimum
        projected.scrollMaximum = maximum
        projected.scrollContentExtent = content
        projected.scrollViewportExtent = extent
    }
    return projected
}

class CjguiStaticLayoutViewportBasis {
    let viewport: CjguiComposableUiScrollViewport
    let generation: Int64
    let offset: Int64
    init(viewport: CjguiComposableUiScrollViewport) {
        this.viewport = viewport
        this.generation = viewport.requestGeneration()
        this.offset = viewport.offset()
    }
    init(viewport: CjguiComposableUiScrollViewport, generation: Int64, offset: Int64) {
        this.viewport = viewport
        this.generation = generation
        this.offset = offset
    }
}

// A change observed around one admitted framework wheel, not a fresh reading
// substituted for the viewport facts that produced an older layout.
class CjguiWheelViewportRequest {
    let before: CjguiStaticLayoutViewportBasis
    let after: CjguiStaticLayoutViewportBasis
    init(viewport: CjguiComposableUiScrollViewport, beforeGeneration: Int64, beforeOffset: Int64,
        afterGeneration: Int64, afterOffset: Int64) {
        this.before = CjguiStaticLayoutViewportBasis(viewport, beforeGeneration, beforeOffset)
        this.after = CjguiStaticLayoutViewportBasis(viewport, afterGeneration, afterOffset)
    }
}

/// H2：窗口登记的一条 scroll 活动绑定事实。它把「活动属于谁」写成可比较的
/// 身份：同一对象留在树里、但 node/resource/kind/accepted 绑定代次已经改变时，
/// 旧活动必须失效；自身滚动接受新帧时代次不变，活动照常继续。
/// `viewportIdentity` 是 viewport 对象身份，用于按视口去重与拒绝歧义绑定。
class CjguiComposableUiScrollBindingRecord {
    let viewport: CjguiComposableUiScrollViewport
    let viewportIdentity: Int64
    let nodeId: Int64
    let resourceId: Int64
    let nodeKind: Int64
    let acceptedBindingEpoch: UInt64

    init(viewport: CjguiComposableUiScrollViewport, viewportIdentity: Int64, nodeId: Int64,
        resourceId: Int64, nodeKind: Int64, acceptedBindingEpoch: UInt64) {
        this.viewport = viewport
        this.viewportIdentity = viewportIdentity
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.nodeKind = nodeKind
        this.acceptedBindingEpoch = acceptedBindingEpoch
    }

    func sameBinding(other: CjguiComposableUiScrollBindingRecord): Bool {
        return other.viewportIdentity == viewportIdentity && other.nodeId == nodeId &&
            other.resourceId == resourceId && other.nodeKind == nodeKind &&
            other.acceptedBindingEpoch == acceptedBindingEpoch
    }
}

/// H2：滚动物理策略的**只读公布**。声明值与实际生效值分开：一个后端可以
/// 声明了策略但实际不支持（例如 macOS 的系统惯性已单次消费），这种状态必须
/// 能被消费方看见，而不是把声明当成功。
public struct CjguiComposableUiScrollPhysicsInfo {
    public let declared: String
    public let effective: String
    public let support: String
    public let specification: String
    public init(declared: String, effective: String, support: String, specification: String) {
        this.declared = declared
        this.effective = effective
        this.support = support
        this.specification = specification
    }
}

// One production application of a precise wheel packet. `remainderBefore`
// and `offsetDelta` are both in viewport-offset units; the handoff helper
// combines them so a pre-existing fraction is neither lost nor reversed when
// the viewport hits its edge.
struct CjguiPreciseWheelStep {
    let moved: Bool
    let offsetDelta: Int64
    let remainderBefore: Float64
    let atBoundary: Bool
    init(moved: Bool, offsetDelta: Int64, remainderBefore: Float64, atBoundary: Bool) {
        this.moved = moved
        this.offsetDelta = offsetDelta
        this.remainderBefore = remainderBefore
        this.atBoundary = atBoundary
    }
}

// Fractional ownership of one continuous accepted wheel binding. Extracted
// from the window-only binding so the same production calculation can be
// exercised without a drawable window.
class CjguiPreciseWheelState {
    private var remainder: Float64 = 0.0
    private var requestGeneration: Int64 = -1
    func clear(): Unit {
        remainder = 0.0
        requestGeneration = -1
    }
    func apply(viewport: CjguiComposableUiScrollViewport,
        delta: CjguiComposableUiWheelDelta): CjguiPreciseWheelStep {
        if (delta.beginsGesture() || requestGeneration != viewport.requestGeneration()) {
            remainder = 0.0
        }
        let beforeRemainder = remainder
        // AppKit precise deltas are logical points, including an aggregated
        // packet. Positive scrollingDeltaY moves toward the document head.
        let accumulated = remainder - delta.deltaY
        let whole = Int64(if (accumulated >= 0.0) { floor(accumulated) } else { ceil(accumulated) })
        remainder = accumulated - Float64(whole)
        let beforeOffset = viewport.offset()
        let changed = viewport.scrollBy(whole)
        let offsetDelta = viewport.offset() - beforeOffset
        requestGeneration = viewport.requestGeneration()
        let atBoundary = (accumulated < 0.0 && viewport.offset() == viewport.minimumOffset()) ||
            (accumulated > 0.0 && viewport.offset() == viewport.maximumOffset())
        if (delta.isTerminal() || atBoundary) {
            clear()
        }
        return CjguiPreciseWheelStep(changed, offsetDelta, beforeRemainder, atBoundary)
    }
}

// A window/session-private interval of uninterrupted accepted wheel ownership.
// It grants no authority to callers outside the native FIFO.
class CjguiAcceptedWheelBinding {
    let identity: String
    let bornProjectionVersion: Int64
    // Fractional displacement belongs to this continuous accepted binding.
    // It is not a second viewport offset and cannot survive a rebind.
    private let precise = CjguiPreciseWheelState()
    init(identity: String, bornProjectionVersion: Int64) {
        this.identity = identity
        this.bornProjectionVersion = bornProjectionVersion
    }
    func clearPreciseRemainder(): Unit {
        precise.clear()
    }
    func preciseState(): CjguiPreciseWheelState {
        return precise
    }
}

/// An immutable observation of one owned multiline control's reading position.
public class CjguiOwnedMultilineViewport {
    public let nodeId: Int64
    public let resourceId: Int64
    public let sceneVersion: Int64
    public let bindingEpoch: UInt64
    let windowIdentity: String
    let contentVersion: Int64
    public let offset: Float64
    public let extent: Float64
    public let contentExtent: Float64

    init(nodeId: Int64, resourceId: Int64, sceneVersion: Int64, bindingEpoch: UInt64, windowIdentity: String,
        contentVersion: Int64, offset: Float64, extent: Float64, contentExtent: Float64) {
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.sceneVersion = sceneVersion
        this.bindingEpoch = bindingEpoch
        this.windowIdentity = windowIdentity
        this.contentVersion = contentVersion
        this.offset = offset
        this.extent = extent
        this.contentExtent = contentExtent
    }
}

/// A current source mirror and the text it actually intersects in the viewport.
public class CjguiOwnedMultilineSourceViewport {
    public let nodeId: Int64
    public let resourceId: Int64
    public let sceneVersion: Int64
    public let bindingEpoch: UInt64
    public let contentVersion: Int64
    public let offset: Float64
    public let mirrorStartByte: Int64
    public let mirrorEndByte: Int64
    public let visibleStartByte: Int64
    public let visibleEndByte: Int64
    public let detached: Bool
    let detachedLease: UInt64
    let windowIdentity: String
    let contextEpoch: Int64
    let mirrorRevision: Int64

    init(nodeId: Int64, resourceId: Int64, sceneVersion: Int64, bindingEpoch: UInt64,
        identity: String, mirror: CjguiTextSessionMirrorSnapshot, offset: Float64, start: Int64, end: Int64,
        readingStart!: Int64 = -1, readingBytes!: Int64 = -1, detachedLease!: UInt64 = 0u64) {
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.sceneVersion = sceneVersion
        this.bindingEpoch = bindingEpoch
        this.contentVersion = mirror.contentVersion
        this.offset = offset
        this.detached = detachedLease != 0u64
        this.detachedLease = detachedLease
        let base = if (readingStart < 0) { mirror.startByte } else { readingStart }
        this.mirrorStartByte = base
        this.mirrorEndByte = base + (if (readingBytes < 0) { mirror.text.size } else { readingBytes })
        this.visibleStartByte = base + start
        this.visibleEndByte = base + end
        this.windowIdentity = identity
        this.contextEpoch = mirror.contextEpoch
        this.mirrorRevision = mirror.mirrorRevision
    }
}

class CjguiDetachedSourceReadingPane {
    let lease: UInt64
    let window: String
    let nodeId: Int64
    let resourceId: Int64
    let binding: UInt64
    let transfer: UInt64
    let selection: CjguiSourceSelectionSnapshot
    let slice: CjguiRangeTextSlice

    init(lease: UInt64, viewport: CjguiOwnedMultilineSourceViewport,
        installed: CjguiInstalledSelectionCompletion, slice: CjguiRangeTextSlice) {
        this.lease = lease
        this.window = viewport.windowIdentity
        this.nodeId = viewport.nodeId
        this.resourceId = viewport.resourceId
        this.binding = viewport.bindingEpoch
        this.transfer = installed.transferId
        this.selection = installed.sourceSelection
        this.slice = slice
    }
}

/// Owns the installed detached reading pane and its non-reusable lease.
class CjguiWindowDetachedSourceReading {
    private var pane: ?CjguiDetachedSourceReadingPane = None
    private var sequence: UInt64 = 0u64

    func current(): ?CjguiDetachedSourceReadingPane { return pane }
    func hasLeaseCapacity(): Bool { return sequence != UInt64.Max }
    func publish(reading: CjguiDetachedSourceReadingPane): Unit { pane = Some(reading) }

    func clear(lifetime: CjguiWindowNativeLifetime): Unit {
        if (let Some(reading) <- pane) {
            internalRendererClearDetachedSourceViewport(lifetime.sessionToken, reading.lease)
            pane = None
        }
    }

    func preparePresentation(viewport: CjguiOwnedMultilineSourceViewport, session: CjguiTextSession,
        installed: CjguiInstalledSelectionCompletion, slice: CjguiRangeTextSlice): ?CjguiDetachedSourceReadingPane {
        let mirror = session.mirrorSnapshot()
        if (installed.targetNodeId != viewport.nodeId || installed.targetResourceId != viewport.resourceId ||
            installed.targetNodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
            installed.targetBody != mirror.text || slice.byteLength != mirror.sourceByteLength ||
            slice.actualStart > slice.byteLength - slice.content.size) { return None }
        sequence += 1u64
        return Some(CjguiDetachedSourceReadingPane(sequence, viewport, installed, slice))
    }

    func measure(reading: CjguiDetachedSourceReadingPane, byte: Int64, present: Bool,
        installed: CjguiInstalledSelectionCompletion, lifetime: CjguiWindowNativeLifetime,
        scenes: CjguiWindowScenePublication, textBinding: CjguiWindowTextBinding): ?CjguiOwnedMultilineSourceViewport {
        if (installed.transferId != reading.transfer ||
            !cjguiSameSourceChoice(installed.sourceSelection, reading.selection)) { return None }
        let scene = scenes.input.version
        if (scene < 0) { return None }
        let content = reading.slice.content
        let reveal = if (byte < 0) { -1 } else {
            match (cjguiUtf8OffsetToUtf16(content, byte - reading.slice.actualStart)) {
                case Some(value) => value
                case None => return None
            }
        }
        let (offset, first16, last16) = match (internalRendererDetachedSourceViewport(lifetime.sessionToken, UInt64(scene),
            UInt64(reading.nodeId), reading.resourceId, reading.binding, reading.lease,
            if (present) { Some(content) } else { None }, reveal)) {
            case Some(value) => value
            case None => return None
        }
        let first = match (cjguiUtf16OffsetToUtf8(content, first16)) { case Some(value) => value; case None => return None }
        let last = match (cjguiUtf16OffsetToUtf8(content, last16)) { case Some(value) => value; case None => return None }
        return Some(CjguiOwnedMultilineSourceViewport(reading.nodeId, reading.resourceId, scene, reading.binding,
            reading.window, textBinding.session.getOrThrow().mirrorSnapshot(), offset, first, last,
            readingStart: reading.slice.actualStart, readingBytes: content.size, detachedLease: reading.lease))
    }

    func applyClickChoice(session: CjguiTextSession, version: Int64, sourceByte: Int64): Bool {
        let _ = session.revealByte(sourceByte)
        if (session.prepareSourceRange(version, sourceByte, sourceByte).isNone()) { return false }
        let mirror = session.mirrorSnapshot()
        let caret = match (cjguiUtf8OffsetToUtf16(mirror.text, sourceByte - mirror.startByte)) {
            case Some(value) => value; case None => return false
        }
        session.setSelection16(caret, caret)
        return true
    }

    func canRestoreInstalledViewport(viewport: CjguiOwnedMultilineSourceViewport, reading: CjguiDetachedSourceReadingPane,
        mirror: CjguiTextSessionMirrorSnapshot, sourceByte: Int64): Bool {
        return !(viewport.nodeId != reading.nodeId || viewport.resourceId != reading.resourceId ||
            viewport.contentVersion != mirror.contentVersion || viewport.contextEpoch != mirror.contextEpoch ||
            viewport.mirrorRevision != mirror.mirrorRevision || sourceByte < mirror.startByte ||
            sourceByte - mirror.startByte > mirror.text.size ||
            (sourceByte - mirror.startByte == mirror.text.size && sourceByte != mirror.sourceByteLength))
    }

    func viewportContainsSourceByte(view: CjguiOwnedMultilineSourceViewport, sourceByte: Int64, sourceLength: Int64): Bool {
        return view.visibleStartByte <= sourceByte &&
            (sourceByte < view.visibleEndByte ||
             (sourceByte == view.visibleEndByte && sourceByte == sourceLength))
    }
}

/// One production application of a wheel intent to the innermost viewport.
/// `routeRemainder` is what may still travel to enclosing viewports; a precise
/// fraction that the viewport itself still owns never leaves it.
struct CjguiWheelViewportStep {
    let moved: Bool
    let coarseDirection: String
    let remainingPrecise: Float64
    let remainingPixels: Int64
    let routeRemainder: Bool
    init(moved: Bool, coarseDirection: String, remainingPrecise: Float64,
        remainingPixels: Int64, routeRemainder: Bool) {
        this.moved = moved
        this.coarseDirection = coarseDirection
        this.remainingPrecise = remainingPrecise
        this.remainingPixels = remainingPixels
        this.routeRemainder = routeRemainder
    }
}

/// Spends whatever remainder a viewport released before merging the inner
/// result. An inner move must never short-circuit the handoff it owes to
/// enclosing viewports.
func cjguiRouteWheelStep(step: CjguiWheelViewportStep,
    routeAncestors: (String, Float64, Int64) -> Bool): Bool {
    if (!step.routeRemainder) {
        return step.moved
    }
    let ancestorMoved = routeAncestors(step.coarseDirection, step.remainingPrecise,
        step.remainingPixels)
    return step.moved || ancestorMoved
}

/// The unconsumed part of one precise packet, in deltaY units. `remainderBefore`
/// and `offsetDelta` are both in viewport-offset units: the prior fraction is
/// part of this packet's effective displacement, not a separate gesture.
func cjguiPreciseWheelHandoff(deltaY: Float64, remainderBefore: Float64, offsetDelta: Int64): Float64 {
    return deltaY + Float64(offsetDelta) - remainderBefore
}

/// `scrollBy` semantics: a negative request moves toward the minimum offset and
/// a positive request moves toward the maximum. Only the requested direction's
/// edge can stop it.
func cjguiScrollByAtBoundary(requested: Int64, offset: Int64, minimum: Int64, maximum: Int64): Bool {
    if (requested < 0) {
        return offset <= minimum
    }
    if (requested > 0) {
        return offset >= maximum
    }
    return false
}

/// A precise amount is exhausted only when nothing at all is left; an integer
/// amount is checked independently so a zero fraction cannot hide pixels.
func cjguiWheelPreciseExhausted(value: Float64): Bool {
    return value == 0.0
}

/// Applies one wheel/touch intent to a viewport through the same path the
/// window uses, so headless checks exercise production accounting.
func cjguiApplyWheelToViewport(viewport: CjguiComposableUiScrollViewport, direction: String,
    wheel: ?CjguiComposableUiWheelDelta,
    preciseState: ?CjguiPreciseWheelState): CjguiWheelViewportStep {
    // Explicit wheel/touch input takes over the viewport's own inertial motion.
    viewport.stopInertialScroll()
    if (let Some(delta) <- wheel) {
        if (delta.isPrecise) {
            if (let Some(state) <- preciseState) {
                let step = state.apply(viewport, delta)
                if (step.atBoundary) {
                    let forwarded = cjguiPreciseWheelHandoff(delta.deltaY, step.remainderBefore,
                        step.offsetDelta)
                    return CjguiWheelViewportStep(step.moved, "", forwarded, 0,
                        !cjguiWheelPreciseExhausted(forwarded))
                }
                return CjguiWheelViewportStep(step.moved, "", 0.0, 0, false)
            }
        }
    }
    if (let Some(state) <- preciseState) {
        state.clear()
    }
    if (direction.startsWith("by:")) {
        var requested: Int64 = 0
        // 解析失败或溢出都不是滚动：不把不可判读的意图当位移。
        try {
            requested = Int64.parse(direction[3..])
        } catch (_: IllegalArgumentException) {
            return CjguiWheelViewportStep(false, "", 0.0, 0, false)
        }
        let before = viewport.offset()
        let moved = viewport.scrollBy(requested)
        let offsetDelta = viewport.offset() - before
        let remaining = requested - offsetDelta
        let atBoundary = cjguiScrollByAtBoundary(requested, viewport.offset(),
            viewport.minimumOffset(), viewport.maximumOffset())
        return CjguiWheelViewportStep(moved, "", 0.0, remaining,
            atBoundary && remaining != 0)
    }
    if (direction != "next" && direction != "previous") {
        return CjguiWheelViewportStep(false, "", 0.0, 0, false)
    }
    let half = viewport.viewportExtent() / 2
    let unit = if (half > 24) { half } else { 24 }
    if (viewport.step(direction, unit)) {
        return CjguiWheelViewportStep(true, "", 0.0, 0, false)
    }
    // The inner viewport cannot move in a legal direction, so the same step
    // is released to the existing ancestor router.
    return CjguiWheelViewportStep(false, direction, 0.0, 0, true)
}

/// One ancestor's answer to a forwarded precise amount. `retainsPrecise` means
/// that ancestor still owns the fraction; `remainingPrecise` is what an edge
/// released for the next enclosing viewport.
struct CjguiWheelRemainderStep {
    let moved: Bool
    let remainingPrecise: Float64
    let retainsPrecise: Bool
    init(moved: Bool, remainingPrecise: Float64, retainsPrecise: Bool) {
        this.moved = moved
        this.remainingPrecise = remainingPrecise
        this.retainsPrecise = retainsPrecise
    }
}

/// Applies forwarded precise displacement to one enclosing viewport. An
/// accepted binding keeps its own fraction unless its edge releases it; an
/// unbound viewport spends whole points and forwards the rest untouched.
func cjguiPreciseWheelAncestorStep(viewport: CjguiComposableUiScrollViewport,
    forwarded: Float64, state: ?CjguiPreciseWheelState): CjguiWheelRemainderStep {
    if (let Some(preciseState) <- state) {
        let applied = preciseState.apply(viewport,
            CjguiComposableUiWheelDelta(0.0, forwarded, true, 0, 0))
        return CjguiWheelRemainderStep(applied.moved,
            cjguiPreciseWheelHandoff(forwarded, applied.remainderBefore,
                applied.offsetDelta),
            !applied.atBoundary)
    }
    let before = viewport.offset()
    let moved = viewport.scrollBy(-Int64(forwarded))
    return CjguiWheelRemainderStep(moved, forwarded + Float64(viewport.offset() - before),
        false)
}

/// Distributes a wheel displacement the inner viewport could not use across
/// enclosing viewports, innermost first. A viewport receives only what the
/// previous one left, so one delta is never applied twice; the walk stops as
/// soon as the displacement is exhausted. `applyPrecise` keeps fractional
/// wheel ownership with the accepted binding at that index. Returns whether
/// any viewport moved and the unconsumed remainder.
func cjguiApplyWheelRemainder(viewports: ArrayList<CjguiComposableUiScrollViewport>,
    coarseDirection: String, precise: Float64, pixels: Int64,
    applyPrecise: (Int64, CjguiComposableUiScrollViewport, Float64) -> CjguiWheelRemainderStep): (Bool, Float64, Int64) {
    var moved = false
    var remainingPrecise = precise
    var remainingPixels = pixels
    var index = 0
    while (index < viewports.size) {
        let viewport = viewports[index]
        if (coarseDirection.size > 0) {
            let before = viewport.offset()
            let half = viewport.viewportExtent() / 2
            let step = if (half > 24) { half } else { 24 }
            moved = viewport.step(coarseDirection, step) || moved
            if (viewport.offset() != before) { break }
        } else if (!cjguiWheelPreciseExhausted(remainingPrecise)) {
            let step = applyPrecise(index, viewport, remainingPrecise)
            moved = step.moved || moved
            remainingPrecise = step.remainingPrecise
            if (step.retainsPrecise || cjguiWheelPreciseExhausted(remainingPrecise)) { break }
        } else if (remainingPixels != 0) {
            let before = viewport.offset()
            moved = viewport.scrollBy(remainingPixels) || moved
            remainingPixels -= viewport.offset() - before
            if (remainingPixels == 0) { break }
        } else {
            break
        }
        index += 1
    }
    return (moved, remainingPrecise, remainingPixels)
}
