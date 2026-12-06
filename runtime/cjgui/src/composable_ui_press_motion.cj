package cjgui

import std.collection.*
import std.math.*
import std.time.*

/// A press that docked a coasting translation may move at most this many
/// logical points between pointer-down and pointer-up. A larger movement is a
/// real drag and still cancels activation. The bound matches the native data
/// transfer drag threshold; ordinary presses keep their existing semantics.
let CJGUI_COMPOSABLE_UI_PRESS_MOTION_STATIONARY_TOLERANCE: Float64 = 3.0
/// Registration is deliberately small: a handoff is a narrow relationship
/// between one scrolling translation owner and the press that docks it.
let CJGUI_COMPOSABLE_UI_PRESS_MOTION_MAX_PARTICIPANTS: Int64 = 32
private let CJGUI_COMPOSABLE_UI_PRESS_MOTION_EPSILON: Float64 = 0.000001

func cjguiPressMotionSameScalar(left: Float64, right: Float64): Bool {
    return abs(left - right) <= CJGUI_COMPOSABLE_UI_PRESS_MOTION_EPSILON
}

/// The copied receipt of one press-dock. It names the exact animated owner,
/// the target that was under the pointer, the frozen displayed offset and the
/// accepted scene that produced the hit. It carries display and identity facts
/// only; authorization stays with the window's press lease.
public class CjguiComposableUiPressMotionDock {
    public let containerKey: String
    public let sequence: UInt64
    public let nodeId: Int64
    public let resourceId: Int64
    public let nodeKind: Int64
    public let semanticId: String
    public let identityKey: String
    public let semanticIncarnation: Int64
    public let actionName: String
    public let downX: Float64
    public let downY: Float64
    /// The animated owner's displayed local translation at the dock. A product
    /// policy can turn this back into its own scroll position without asking
    /// the animation driver for a newer sample.
    public let displayedTranslateX: Float64
    public let displayedTranslateY: Float64
    public let sceneVersion: Int64

    public init(containerKey: String, sequence: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        semanticId: String, identityKey: String, semanticIncarnation: Int64, actionName: String,
        downX: Float64, downY: Float64, displayedTranslateX: Float64, displayedTranslateY: Float64,
        sceneVersion: Int64) {
        this.containerKey = containerKey
        this.sequence = sequence
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.nodeKind = nodeKind
        this.semanticId = semanticId
        this.identityKey = identityKey
        this.semanticIncarnation = semanticIncarnation
        this.actionName = actionName
        this.downX = downX
        this.downY = downY
        this.displayedTranslateX = displayedTranslateX
        this.displayedTranslateY = displayedTranslateY
        this.sceneVersion = sceneVersion
    }
}

/// One expressly registered scrolling translation owner. Its target predicate
/// decides which descendants participate; the default accepts every resolved
/// press target inside the owner's subtree.
class CjguiComposableUiPressMotionParticipant {
    let containerKey: String
    let acceptsTarget: (CjguiComposableUiLayoutNode) -> Bool
    let onDock: (CjguiComposableUiPressMotionDock) -> Unit

    init(containerKey: String, acceptsTarget: (CjguiComposableUiLayoutNode) -> Bool,
        onDock: (CjguiComposableUiPressMotionDock) -> Unit) {
        this.containerKey = containerKey
        this.acceptsTarget = acceptsTarget
        this.onDock = onDock
    }
}

/// The live facts of one press that docked its translation owner. The press
/// lease keeps these facts so continuity can distinguish the bounded dock
/// correction from every unrelated geometry/identity change.
class CjguiComposableUiPressMotionHandoff {
    let sequence: UInt64
    let containerKey: String
    let containerNodeId: Int64
    let containerResourceId: Int64
    let containerNodeKind: Int64
    let containerIdentityKey: String
    let containerSemanticId: String
    let containerSemanticIncarnation: Int64
    let containerTranslateX: Float64
    let containerTranslateY: Float64
    let containerBounds: CjguiComposableUiRect
    let containerClip: CjguiComposableUiRect
    let containerClipConstraints: ArrayList<CjguiComposableUiClipConstraint>
    let targetNodeId: Int64
    let targetLocalTranslateX: Float64
    let targetLocalTranslateY: Float64
    let downX: Float64
    let downY: Float64
    private let dockedProbe: (Float64, Float64) -> Bool

    init(sequence: UInt64, containerKey: String, container: CjguiComposableUiLayoutNode,
        target: CjguiComposableUiLayoutNode, downX: Float64, downY: Float64,
        dockedProbe: (Float64, Float64) -> Bool) {
        this.sequence = sequence
        this.containerKey = containerKey
        this.containerNodeId = container.nodeId
        this.containerResourceId = container.resourceId
        this.containerNodeKind = container.nodeKind
        this.containerIdentityKey = container.identityKey
        this.containerSemanticId = container.semanticId
        this.containerSemanticIncarnation = container.semanticIncarnation
        this.containerTranslateX = container.style.translateX
        this.containerTranslateY = container.style.translateY
        this.containerBounds = container.bounds
        this.containerClip = container.clip
        this.containerClipConstraints = container.clipConstraints()
        this.targetNodeId = target.nodeId
        this.targetLocalTranslateX = target.style.translateX
        this.targetLocalTranslateY = target.style.translateY
        this.downX = downX
        this.downY = downY
        this.dockedProbe = dockedProbe
    }

    /// True while the owner's animation target is still the frozen dock offset.
    /// A new momentum retarget changes the target and ends the handoff, even if
    /// a later frame would coincidentally pass through the same pixels. If the
    /// channel disappeared entirely, only an unchanged displayed offset keeps
    /// the handoff live (a cancellation jump is not a dock correction).
    func isDocked(deltaX: Float64, deltaY: Float64): Bool { return dockedProbe(deltaX, deltaY) }
}

func cjguiPressMotionContainerMatches(handoff: CjguiComposableUiPressMotionHandoff,
    container: CjguiComposableUiLayoutNode): Bool {
    if (container.nodeId != handoff.containerNodeId || container.resourceId != handoff.containerResourceId ||
        container.nodeKind != handoff.containerNodeKind || container.identityKey != handoff.containerIdentityKey ||
        container.semanticId != handoff.containerSemanticId ||
        container.semanticIncarnation != handoff.containerSemanticIncarnation || !container.isEnabled ||
        !CjguiComposableUiProjectionComparison.sameRect(container.bounds, handoff.containerBounds) ||
        !CjguiComposableUiProjectionComparison.sameRect(container.clip, handoff.containerClip)) {
        return false
    }
    let clips = container.clipConstraints()
    if (clips.size != handoff.containerClipConstraints.size) { return false }
    var index: Int64 = 0
    while (index < clips.size) {
        let before = handoff.containerClipConstraints[index]
        let after = clips[index]
        if (!CjguiComposableUiProjectionComparison.sameRect(before.rect, after.rect) ||
            before.cornerRadius != after.cornerRadius || before.ownerIdentity != after.ownerIdentity) {
            return false
        }
        index += 1
    }
    return true
}

/// The owner's displayed local translation change since the dock, or `None`
/// when the owner no longer resolves to the accepted identity.
func cjguiPressMotionContainerDelta(scene: CjguiComposableUiScene,
    handoff: CjguiComposableUiPressMotionHandoff): ?(Float64, Float64) {
    let container = scene.nodeForId(handoff.containerNodeId)
    if (container.nodeId != handoff.containerNodeId || container.identityKey != handoff.containerIdentityKey ||
        container.semanticId != handoff.containerSemanticId ||
        container.semanticIncarnation != handoff.containerSemanticIncarnation) {
        return None
    }
    let deltaX = container.style.translateX - handoff.containerTranslateX
    let deltaY = container.style.translateY - handoff.containerTranslateY
    if (!cjguiAnimationIsFiniteScalar(deltaX) || !cjguiAnimationIsFiniteScalar(deltaY)) { return None }
    return Some((deltaX, deltaY))
}

/// True when `containerNodeId` is a strict ancestor of `targetNodeId` in this
/// accepted preorder scene. A recycled row or a replaced owner fails this.
func cjguiPressMotionNodeInside(scene: CjguiComposableUiScene, containerNodeId: Int64,
    targetNodeId: Int64): Bool {
    let nodes = scene.nodes()
    var containerIndex: Int64 = -1
    var targetIndex: Int64 = -1
    var index: Int64 = 0
    while (index < nodes.size) {
        let nodeId = nodes[index].nodeId
        if (nodeId == containerNodeId) { containerIndex = index }
        if (nodeId == targetNodeId) { targetIndex = index }
        index += 1
    }
    if (containerIndex < 0 || targetIndex <= containerIndex) { return false }
    return targetIndex < containerIndex + nodes[containerIndex].subtreeNodeCount
}

func cjguiPressMotionInsideViewport(viewport: CjguiComposableUiRect, x: Float64, y: Float64): Bool {
    return x >= Float64(viewport.x) && x < Float64(viewport.x + viewport.width) &&
        y >= Float64(viewport.y) && y < Float64(viewport.y + viewport.height)
}

/// Hit-test the exact press point against the displayed (docked) picture. The
/// owner's displayed delta is added to the point, so the same physical spot on
/// the same row must remain under the pointer after a bounded dock frame.
///
/// A dock correction can transiently move a row under a STATIONARY clip (for
/// example Home's list moving under its fixed aperture). The exact clip chain
/// is still compared by the continuity rule; here the same target must remain
/// under the compensated point. If clipping is the only reason the ordinary
/// hit missed, the target's own visual bounds and the accepted viewport decide.
/// Another interactive target at that point still rejects.
func cjguiPressMotionSceneHits(lease: CjguiComposableUiPressLease, scene: CjguiComposableUiScene,
    x: Float64, y: Float64): Bool {
    let hit = scene.hitTestVisual(x, y)
    if (cjguiSamePressActivationIdentity(hit, lease.node)) { return true }
    if (hit.nodeId >= 0) { return false }
    let current = scene.nodeForId(lease.node.nodeId)
    if (!cjguiSamePressActivationIdentity(current, lease.node) || !current.canReceiveInput()) { return false }
    let geometry = match (scene.visualGeometryForId(current.nodeId)) {
        case Some(value) => value
        case None => return false
    }
    return geometry.visualBounds(current.bounds).contains(x, y) &&
        cjguiPressMotionInsideViewport(lease.viewport, x, y)
}

func cjguiPressMotionPointHits(lease: CjguiComposableUiPressLease,
    handoff: ?CjguiComposableUiPressMotionHandoff, scene: CjguiComposableUiScene, x: Float64, y: Float64): Bool {
    if (let Some(value) <- handoff) {
        let delta = match (cjguiPressMotionContainerDelta(scene, value)) {
            case Some(data) => data
            case None => return false
        }
        let (deltaX, deltaY) = delta
        return cjguiPressMotionSceneHits(lease, scene, x + deltaX, y + deltaY)
    }
    return cjguiSamePressActivationIdentity(scene.hitTestVisual(x, y), lease.node)
}

func cjguiPressMotionStationary(handoff: ?CjguiComposableUiPressMotionHandoff, x: Float64, y: Float64): Bool {
    if (let Some(value) <- handoff) {
        return abs(x - value.downX) <= CJGUI_COMPOSABLE_UI_PRESS_MOTION_STATIONARY_TOLERANCE &&
            abs(y - value.downY) <= CJGUI_COMPOSABLE_UI_PRESS_MOTION_STATIONARY_TOLERANCE
    }
    return true
}

/// The window's press-motion owner. It stores the opt-in participants, starts
/// one handoff per admitted press, and tracks which docked gestures still owe
/// momentum suppression. It never authorizes a selection by itself: the
/// ordinary press lease remains the only activation authority.
class CjguiWindowPressMotionState {
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let participants = HashMap<String, CjguiComposableUiPressMotionParticipant>()
    private let suppressedContainers = HashSet<String>()
    private var lastDockValue: ?CjguiComposableUiPressMotionDock = None
    private var stopPositionHandler: (String, MonoTime) -> Bool = { _, _ => false }

    init(animationDriver: CjguiComposableUiAnimationDriver) {
        this.animationDriver = animationDriver
    }

    /// The window supplies the same validated stop used by its public
    /// animation API. It mutates the accepted animation checkpoint only; the
    /// displayed accepted scene is unchanged by the stop itself.
    func bindStopPositionHandler(handler: (String, MonoTime) -> Bool): Unit {
        stopPositionHandler = handler
    }

    func register(identityKey: String, acceptsTarget: (CjguiComposableUiLayoutNode) -> Bool,
        onDock: (CjguiComposableUiPressMotionDock) -> Unit): Bool {
        if (identityKey.size == 0 || identityKey.size > 128) { return false }
        if (!participants.contains(identityKey) && participants.size >= CJGUI_COMPOSABLE_UI_PRESS_MOTION_MAX_PARTICIPANTS) {
            return false
        }
        participants.add(identityKey, CjguiComposableUiPressMotionParticipant(identityKey, acceptsTarget, onDock))
        return true
    }

    func unregister(identityKey: String): Bool {
        if (!participants.contains(identityKey)) { return false }
        participants.remove(identityKey)
        if (suppressedContainers.contains(identityKey)) { suppressedContainers.remove(identityKey) }
        return true
    }

    func lastDock(): ?CjguiComposableUiPressMotionDock { return lastDockValue }

    /// Attempt the narrow handoff for one already-admitted press. The caller
    /// has created the lease and resumed the same pointer sequence; this method
    /// only decides whether an opted-in animated ancestor participates, stops
    /// that exact channel at its accepted picture, and records the handoff.
    func beginHandoff(sequence: UInt64, node: CjguiComposableUiLayoutNode, pointX: Float64, pointY: Float64,
        scene: CjguiComposableUiScene, atTime: MonoTime, pressState: CjguiWindowPressState): Bool {
        if (sequence == 0u64 || participants.size == 0 || !pressState.hasLease() || !scene.isValid()) { return false }
        if (!node.isEnabled || node.isReadOnly || !node.canReceiveInput()) { return false }
        let nodes = scene.nodes()
        var targetIndex: Int64 = -1
        var index: Int64 = 0
        while (index < nodes.size) {
            if (nodes[index].nodeId == node.nodeId) {
                targetIndex = index
                break
            }
            index += 1
        }
        if (targetIndex < 0) { return false }
        var chosen: ?CjguiComposableUiPressMotionParticipant = None
        var chosenContainerIndex: Int64 = -1
        for ((containerKey, participant) in participants) {
            // A channel can already be inactive while its final paint is still
            // queued. That finalize frame is exactly the animation-tail jump a
            // stationary press must survive, so channel presence is the gate,
            // not active motion.
            if (animationDriver.positionTargetFor(containerKey).isNone()) { continue }
            var containerIndex: Int64 = -1
            index = 0
            while (index < nodes.size) {
                if (nodes[index].identityKey == containerKey) {
                    containerIndex = index
                    break
                }
                index += 1
            }
            if (containerIndex < 0 || containerIndex >= targetIndex ||
                targetIndex >= containerIndex + nodes[containerIndex].subtreeNodeCount) { continue }
            if (!participant.acceptsTarget(node)) { continue }
            if (containerIndex > chosenContainerIndex) {
                chosen = participant
                chosenContainerIndex = containerIndex
            }
        }
        let participant = match (chosen) {
            case Some(value) => value
            case None => return false
        }
        let container = nodes[chosenContainerIndex]
        let displayedX = container.style.translateX
        let displayedY = container.style.translateY
        let accepted = animationDriver.positionAcceptedFor(participant.containerKey)
        let dockX = match (accepted) {
            case Some(value) => value.x
            case None => displayedX
        }
        let dockY = match (accepted) {
            case Some(value) => value.y
            case None => displayedY
        }
        let containerKey = participant.containerKey
        let handoff = CjguiComposableUiPressMotionHandoff(sequence, containerKey, container, node, pointX, pointY,
            { deltaX, deltaY => match (animationDriver.positionTargetFor(containerKey)) {
                case Some(target) => cjguiPressMotionSameScalar(target.x, dockX) &&
                    cjguiPressMotionSameScalar(target.y, dockY)
                case None => cjguiPressMotionSameScalar(deltaX, 0.0) && cjguiPressMotionSameScalar(deltaY, 0.0)
            } })
        if (!pressState.attachMotionHandoff(sequence, handoff)) { return false }
        if (!stopPositionHandler(containerKey, atTime)) {
            pressState.clearMotionHandoff(sequence)
            return false
        }
        let dock = CjguiComposableUiPressMotionDock(containerKey, sequence, node.nodeId, node.resourceId,
            node.nodeKind, node.semanticId, node.identityKey, node.semanticIncarnation, node.actionName,
            pointX, pointY, displayedX, displayedY, scene.version)
        lastDockValue = Some(dock)
        let _ = suppressedContainers.add(containerKey)
        participant.onDock(dock)
        return true
    }

    /// True when this wheel delta may move the registered owner. While the
    /// docked gesture still owns its momentum, deltas are consumed. A wheel
    /// that begins a new gesture (or a phase-less legacy wheel, which cannot
    /// distinguish gestures) resets the suppression and is admitted.
    func admitsWheel(identityKey: String, delta: CjguiComposableUiWheelDelta): Bool {
        if (!suppressedContainers.contains(identityKey)) { return true }
        if (delta.beginsGesture() || (delta.phase | delta.momentumPhase) == 0) {
            suppressedContainers.remove(identityKey)
            return true
        }
        return false
    }

    /// Explicit reset for a new drag/scroll gesture that the framework cannot
    /// infer from a wheel phase. Returns true when a suppression was cleared.
    func resetMomentum(identityKey: String): Bool {
        if (!suppressedContainers.contains(identityKey)) { return false }
        suppressedContainers.remove(identityKey)
        return true
    }

    /// A fresh window session ends gesture ownership but keeps registrations:
    /// the same product window will accept new presses against the same owners.
    func resetForOpen(): Unit {
        suppressedContainers.clear()
        lastDockValue = None
    }

    func retire(): Unit {
        suppressedContainers.clear()
        lastDockValue = None
        participants.clear()
        stopPositionHandler = { _, _ => false }
    }
}