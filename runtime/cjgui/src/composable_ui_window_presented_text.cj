package cjgui

import std.collection.*

foreign {
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_consumed_pointer_presentation(session: UInt64,
        gesture: UInt64, kind: UInt32, scene: CPointer<UInt64>,
        frame: CPointer<UInt64>, eventTime: CPointer<UInt64>): UInt32

    @When[os == "macOS"]
    func cjgui_internal_renderer_current_presented_scene(session: UInt64,
        scene: CPointer<UInt64>, frame: CPointer<UInt64>, presentedTime: CPointer<UInt64>): Int32
}

@When[os == "macOS"]
func cjguiCurrentConfirmedPresentation(session: UInt64): ?(Int64, Int64, UInt64) {
    var scene: UInt64 = 0
    var frame: UInt64 = 0
    var presentedTime: UInt64 = 0
    let status = unsafe { cjgui_internal_renderer_current_presented_scene(session, inout scene, inout frame, inout presentedTime) }
    if (status != 1 || scene == 0 || frame == 0 || presentedTime == 0 ||
        scene > UInt64(Int64.Max) || frame > UInt64(Int64.Max)) { return None }
    return Some((Int64(scene), Int64(frame), presentedTime))
}

@When[os != "macOS"]
func cjguiCurrentConfirmedPresentation(session: UInt64): ?(Int64, Int64, UInt64) { return None }

func cjguiVisibleTextPoint(node: CjguiComposableUiLayoutNode,
    geometry: CjguiComposableUiVisualGeometry, x: Float64, y: Float64): ?(Float64, Float64) {
    let rect = geometry.visualBounds(node.bounds)
    var left = rect.x; var top = rect.y
    var right = rect.x + rect.width; var bottom = rect.y + rect.height
    let clips = node.clipConstraints()
    if (clips.size != geometry.clipCount()) { return None }
    for (i in 0..clips.size) {
        let clip = geometry.visualClipAt(clips, i)
        if (clip.x > left) { left = clip.x }
        if (clip.y > top) { top = clip.y }
        if (clip.x + clip.width < right) { right = clip.x + clip.width }
        if (clip.y + clip.height < bottom) { bottom = clip.y + clip.height }
    }
    if (right <= left || bottom <= top) { return None }
    let px = if (x < left) { left } else if (x >= right) { right - 0.000001 } else { x }
    let py = if (y < top) { top } else if (y >= bottom) { bottom - 0.000001 } else { y }
    return if (geometry.containsClips(clips, px, py)) { Some((px, py)) } else { None }
}

/// The scoped hit input and the publication that supplies its geometry. A
/// real event can have no surviving presentation evidence. That is distinct
/// from a synthetic or other-platform event that uses the accepted geometry.
class CjguiWindowPresentedTextEvent {
    let scene: Int64
    let frame: UInt64
    let eventTime: UInt64
    let publication: ?CjguiMacTextPointerBeginFrame
    private let inputX: Int64
    private let inputY: Int64
    private let visualX: Float64
    private let visualY: Float64

    init(scene: Int64, frame: UInt64, eventTime: UInt64,
        publication: ?CjguiMacTextPointerBeginFrame, input: InternalRendererPumpResult) {
        this.scene = scene
        this.frame = frame
        this.eventTime = eventTime
        this.publication = publication
        this.inputX = input.pointerX
        this.inputY = input.pointerY
        this.visualX = input.pointerVisualX
        this.visualY = input.pointerVisualY
    }

    func matches(x: Float64, y: Float64): Bool {
        return (x == Float64(inputX) && y == Float64(inputY)) || (x == visualX && y == visualY)
    }

    func point(): (Float64, Float64) { return (visualX, visualY) }

    func target(id: Int64): ?CjguiMacTextCaptureFacts {
        if (let Some(value) <- publication) {
            for (facts in value.targets) { if (facts.node.nodeId == id) { return Some(facts) } }
        }
        return None
    }

    func mapPoint(target: CjguiMacTextCaptureFacts, current: CjguiComposableUiLayoutNode,
        geometry: CjguiComposableUiVisualGeometry, clampToVisible: Bool): ?(Float64, Float64) {
        let (x, y) = point()
        let (oldX, oldY) = if (clampToVisible) {
            match (cjguiVisibleTextPoint(target.node, target.geometry, x, y)) {
                case Some(point) => point; case None => return None
            }
        } else { (x, y) }
        let before = target.geometry.visualBounds(target.node.bounds)
        let now = geometry.visualBounds(current.bounds)
        return Some((oldX + now.x - before.x, oldY + now.y - before.y))
    }
}

/// Store only the text facts already frozen at acceptance. The separately
/// bounded native presentation history tells a real event which scene was on
/// screen. This storage never pins a native candidate or a drawable.
class CjguiWindowPresentedText {
    private let frames = ArrayList<CjguiMacTextPointerBeginFrame>()
    private var dispatch: ?CjguiWindowPresentedTextEvent = None

    func remember(frame: CjguiMacTextPointerBeginFrame): Unit {
        if (frames.size > 0 && frames[frames.size - 1].scene == frame.scene) {
            // A semantic acceptance can republish the same native scene. The
            // first publication belongs to the frame that actually drew it.
            return
        }
        if (frames.size >= 16) { frames.remove(at: 0) }
        frames.add(frame)
    }

    func clear(): Unit {
        frames.clear()
        dispatch = None
    }

    func setDispatch(value: ?CjguiWindowPresentedTextEvent): ?CjguiWindowPresentedTextEvent {
        let previous = dispatch
        dispatch = value
        return previous
    }

    func forPoint(x: Float64, y: Float64, acceptedScene: Int64): ?CjguiWindowPresentedTextEvent {
        if (let Some(value) <- dispatch) {
            if (value.scene != acceptedScene && value.matches(x, y)) { return Some(value) }
        }
        return None
    }

    func nearestTextNode(scene: CjguiComposableUiScene, candidates: Array<Int64>, x: Float64, y: Float64): ?Int64 {
        if (candidates.size > 1024 || !CjguiComposableUiEffectValidation.isFinite(x) ||
            !CjguiComposableUiEffectValidation.isFinite(y)) { return None }
        let presented = forPoint(x, y, scene.version)
        let (pointX, pointY) = if (let Some(value) <- presented) { value.point() } else { (x, y) }
        var best: ?Int64 = None
        var bestDistance: Float64 = Float64.Max
        for (id in candidates) {
            let node = scene.nodeForId(id)
            if (node.nodeId != id || !node.isEnabled ||
                (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && !node.style.pointerInteractive) ||
                (node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT &&
                 node.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
                 node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT_INPUT)) { continue }
            let target: ?(CjguiComposableUiLayoutNode, CjguiComposableUiVisualGeometry) = if (let Some(value) <- presented) {
                match (value.target(id)) {
                    case Some(facts) => Some((facts.node, facts.geometry)); case None => None
                }
            } else {
                match (scene.visualGeometryForId(id)) {
                    case Some(geometry) => Some((node, geometry)); case None => None
                }
            }
            let (textNode, geometry) = match (target) { case Some(value) => value; case None => continue }
            let (px, py) = match (cjguiVisibleTextPoint(textNode, geometry, pointX, pointY)) {
                case Some(value) => value; case None => continue
            }
            let dx = pointX - px; let dy = pointY - py
            let distance = dx * dx + dy * dy
            if (distance < bestDistance) { best = Some(id); bestDistance = distance }
        }
        return best
    }

    @When[os == "macOS"]
    func read(session: UInt64, input: InternalRendererPumpResult): ?CjguiWindowPresentedTextEvent {
        if (input.bindingEpoch == 0u64 || input.gestureEpoch != 0u64 || !input.pointerGeometryAccepted) { return None }
        var scene: UInt64 = 0
        var frame: UInt64 = 0
        var time: UInt64 = 0
        let status = unsafe { cjgui_internal_renderer_owner_consumed_pointer_presentation(
            session, input.bindingEpoch, input.eventKind, inout scene, inout frame, inout time) }
        if (status == 0) { return None }
        if (status != 1 || scene == 0 || scene > UInt64(Int64.Max) || frame == 0) {
            return Some(CjguiWindowPresentedTextEvent(-1, frame, time, None, input))
        }
        let sceneVersion = Int64(scene)
        for (value in frames) {
            if (value.scene == sceneVersion) {
                return Some(CjguiWindowPresentedTextEvent(sceneVersion, frame, time, Some(value), input))
            }
        }
        return Some(CjguiWindowPresentedTextEvent(sceneVersion, frame, time, None, input))
    }

    @When[os != "macOS"]
    func read(session: UInt64, input: InternalRendererPumpResult): ?CjguiWindowPresentedTextEvent { return None }
}
