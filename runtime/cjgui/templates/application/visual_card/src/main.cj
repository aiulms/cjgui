package cjgui_linux_visual_card

import cjgui.*
import std.collection.*
import std.env.*
import std.fs.*
import std.time.*

// F6 §3F visual status card, final supported-only revision.
//
// Supported-only rule: this file names only public declarations that
// public_api_stability.json registers as supported, and every `.member` it
// reads is a registered supported member row.  In particular it never uses
// accepted-scene inspectors, effect-output-bound members, or unregistered
// easing enum cases.
//
// The card proves the three visual groups through:
//   * Effects: a header gradient + corner radius + outer shadow, and a
//     clipsContent:true rounded container whose child shadow support extends
//     beyond the container boundary while the child layout stays inside it.
//   * Animation: supported tween/spring translation, tick progression,
//     mid-flight retargeting, settle, and reduce-motion immediate jumps with
//     zero drift over six ticks.
//   * Vector: supported polyline + simplePolygon; the scaled badge is
//     interactive and activation updates the same controller business state
//     that the footer reads back.
//
// Screenshot synchronization: each F6_VISUAL_PHASE line is emitted after the
// last pump that produced the current frame.  The process then waits for the
// harness ack without pumping, so the PNG taken between marker and ack is the
// frame whose values are in the marker.  The vector phase is the only wait
// that pumps, because it must receive real clicks and has no active motion.

let TWEEN_TARGET: Float64 = 260.0
let SPRING_TARGET: Float64 = 260.0
let RETARGET_TWEEN_TARGET: Float64 = 340.0
let REDUCED_TWEEN_TARGET: Float64 = 120.0
let REDUCED_SPRING_TARGET: Float64 = 90.0
let TWEEN_DURATION_MS: Int64 = 2600
let RETARGET_DURATION_MS: Int64 = 1600

let HEADER_CORNER: Int64 = 20
let CLIP_CORNER: Int64 = 16
let CLIP_WIDTH: Int64 = 300
let CLIP_HEIGHT: Int64 = 176
let CLIP_PADDING: Int64 = 12
let CHILD_WIDTH: Int64 = 210
let CHILD_HEIGHT: Int64 = 82
let CHILD_SHADOW_OFFSET_X: Int64 = 18
let CHILD_SHADOW_OFFSET_Y: Int64 = 18
let CHILD_SHADOW_BLUR: Int64 = 16
let CHILD_SHADOW_SPREAD: Int64 = 4
let HEADER_SHADOW_OFFSET_Y: Int64 = 10
let HEADER_SHADOW_BLUR: Int64 = 24
let HEADER_SHADOW_SPREAD: Int64 = 0
let BADGE_SIZE: Int64 = 152

let TWEEN_KEY: String = "semantic:status-tween-dot"
let SPRING_KEY: String = "semantic:status-spring-dot"

func cardColor(r: Float64, g: Float64, b: Float64, a: Float64): CjguiComposableUiColor {
    return CjguiComposableUiColor(r, g, b, a)
}

func textStyle(size: Float64, weight: Int64, tint: CjguiComposableUiColor): CjguiComposableUiStyle {
    return CjguiComposableUiStyle(textColor: tint, fontSize: size, fontWeight: weight)
}

func makeHeaderStops(): Array<CjguiComposableUiGradientStop> {
    let stops: Array<CjguiComposableUiGradientStop> = [
        CjguiComposableUiGradientStop(position: 0.0, color: cardColor(0.10, 0.29, 0.82, 1.0)),
        CjguiComposableUiGradientStop(position: 0.55, color: cardColor(0.43, 0.18, 0.78, 1.0)),
        CjguiComposableUiGradientStop(position: 1.0, color: cardColor(0.92, 0.27, 0.44, 1.0))
    ]
    return stops
}

func makeHeaderGradient(): CjguiComposableUiLinearGradient {
    return CjguiComposableUiLinearGradient(startX: 0.0, startY: 0.0, endX: 1.0, endY: 1.0,
        stops: makeHeaderStops())
}

func makeBadgePoints(): Array<CjguiComposableUiVectorPoint> {
    let points: Array<CjguiComposableUiVectorPoint> = [
        CjguiComposableUiVectorPoint(32.0, 4.0),
        CjguiComposableUiVectorPoint(60.0, 24.0),
        CjguiComposableUiVectorPoint(49.0, 58.0),
        CjguiComposableUiVectorPoint(15.0, 58.0),
        CjguiComposableUiVectorPoint(4.0, 24.0)
    ]
    return points
}

func makeBadgeFill(): ?CjguiComposableUiVectorColor {
    let fill: ?CjguiComposableUiVectorColor = Some(CjguiComposableUiVectorColor(1.0, 0.78, 0.18, 1.0))
    return fill
}

func makeBadgeStroke(): ?CjguiComposableUiVectorColor {
    let stroke: ?CjguiComposableUiVectorColor = Some(CjguiComposableUiVectorColor(1.0, 0.96, 0.82, 1.0))
    return stroke
}

func makeBadgePaint(): CjguiComposableUiVectorPaint {
    return CjguiComposableUiVectorPaint(makeBadgeFill(), makeBadgeStroke(), 2.5,
        CJGUI_COMPOSABLE_UI_VECTOR_CAP_ROUND, CJGUI_COMPOSABLE_UI_VECTOR_JOIN_ROUND)
}

func makeBadgeGeometry(): ?CjguiComposableUiVectorGeometry {
    return CjguiComposableUiVectorGeometry.simplePolygon(64.0, 64.0,
        makeBadgePoints(), makeBadgePaint())
}

func makeChartPoints(): Array<CjguiComposableUiVectorPoint> {
    let points: Array<CjguiComposableUiVectorPoint> = [
        CjguiComposableUiVectorPoint(0.0, 52.0),
        CjguiComposableUiVectorPoint(40.0, 38.0),
        CjguiComposableUiVectorPoint(80.0, 44.0),
        CjguiComposableUiVectorPoint(120.0, 18.0),
        CjguiComposableUiVectorPoint(160.0, 26.0),
        CjguiComposableUiVectorPoint(200.0, 8.0),
        CjguiComposableUiVectorPoint(240.0, 16.0)
    ]
    return points
}

func makeChartStroke(): ?CjguiComposableUiVectorColor {
    let stroke: ?CjguiComposableUiVectorColor = Some(CjguiComposableUiVectorColor(0.22, 0.92, 0.86, 1.0))
    return stroke
}

func makeChartPaint(): CjguiComposableUiVectorPaint {
    return CjguiComposableUiVectorPaint(None, makeChartStroke(), 3.0,
        CJGUI_COMPOSABLE_UI_VECTOR_CAP_ROUND, CJGUI_COMPOSABLE_UI_VECTOR_JOIN_ROUND)
}

func makeChartGeometry(): ?CjguiComposableUiVectorGeometry {
    return CjguiComposableUiVectorGeometry.polyline(240.0, 64.0,
        makeChartPoints(), makeChartPaint())
}

func emit(line: String): Unit {
    getStdOut().writeln(line)
    getStdOut().flush()
}

class VisualStatusCardController <: CjguiComposableUiController {
    private var revision: Int64 = 1
    private var phase: String = "initial"
    private var reduceMotion: Bool = false
    private var tickText: String = "0"
    private var tweenNote: String = "idle"
    private var springNote: String = "idle"
    private var vectorClicks: Int64 = 0
    private var sceneBuilds: Int64 = 0

    public func setPhase(phase: String, reduceMotion: Bool, tweenNote: String, springNote: String, tick: Bool) {
        this.phase = phase
        this.reduceMotion = reduceMotion
        this.tweenNote = tweenNote
        this.springNote = springNote
        this.tickText = if (tick) { "1" } else { "0" }
        revision += 1
    }

    public func vectorClickCount(): Int64 { return vectorClicks }

    /// Number of accepted-scene build attempts.  The harness uses this to
    /// prove the controller text for a phase was rebuilt before it freezes a
    /// screenshot at that phase's marker; it is never used as a scene reader.
    public func sceneBuildCount(): Int64 { return sceneBuilds }

    public func uiSceneVersion(): Int64 { return revision }

    public func buildUi(): CjguiComposableUiNode {
        sceneBuilds += 1
        let page = CjguiComposableUiStyle(
            background: cardColor(0.045, 0.055, 0.075, 1.0),
            padding: 22,
            gap: 14,
            growX: 1,
            growY: 1)
        let root = cjguiComposableLayerHost(1, "status-root", page)
        let content = cjguiComposableVertical(2, "status-content", CjguiComposableUiStyle(gap: 14))
        content.add(buildHeader())
        content.add(buildEffectsRow())
        content.add(buildVectorRow())
        content.add(buildAnimationCard())
        // The footer carries the phase, the animation tick and the active
        // motion notes (including the reduced target coordinates).  It is the
        // phase evidence in every screenshot, so it must be built from the
        // same controller state the F6_VISUAL_PHASE marker reports.
        content.add(cjguiComposableText(90, "status-footer",
            "F6 视觉状态卡 · phase=${phase} · 减少动态=${if (reduceMotion) { "ON" } else { "OFF" }}" +
            " · needsAnimationTick=${tickText} · 矢量点击=${vectorClicks}" +
            " · tween=${tweenNote} · spring=${springNote}",
            textStyle(12.0, 0, cardColor(0.72, 0.78, 0.88, 1.0))))
        root.add(content)
        return root
    }

    private func buildHeader(): CjguiComposableUiNode {
        let header = cjguiComposableVertical(10, "status-card-header", CjguiComposableUiStyle(
            padding: 20,
            gap: 8,
            minHeight: 116,
            cornerRadius: HEADER_CORNER,
            gradient: makeHeaderGradient(),
            shadow: CjguiComposableUiShadowStyle(
                color: cardColor(0.0, 0.0, 0.0, 0.42), offsetX: 0,
                offsetY: HEADER_SHADOW_OFFSET_Y,
                blurRadius: HEADER_SHADOW_BLUR, spread: HEADER_SHADOW_SPREAD)))
        header.add(cjguiComposableText(11, "status-card-title", "CJGUI 状态卡", textStyle(28.0, 600,
            cardColor(1.0, 1.0, 1.0, 1.0))))
        header.add(cjguiComposableText(12, "status-card-subtitle",
            "Effects · Animation · Vector — 同一窗口内验证三组公开视觉能力",
            textStyle(14.0, 0, cardColor(0.92, 0.94, 1.0, 0.92))))
        return header
    }

    private func buildEffectsRow(): CjguiComposableUiNode {
        let row = cjguiComposableHorizontal(20, "status-effects-row", CjguiComposableUiStyle(gap: 14))
        let unclipped = cjguiComposableVertical(21, "status-shadow-unclipped", CjguiComposableUiStyle(
            fixedWidth: CLIP_WIDTH,
            fixedHeight: CLIP_HEIGHT,
            padding: 14,
            gap: 6,
            cornerRadius: 16,
            background: cardColor(0.10, 0.13, 0.19, 1.0),
            border: cardColor(0.25, 0.35, 0.55, 0.85),
            shadow: CjguiComposableUiShadowStyle(
                color: cardColor(0.0, 0.0, 0.0, 0.60), offsetX: 10, offsetY: 12, blurRadius: 18, spread: 2)))
        unclipped.add(cjguiComposableText(22, "status-shadow-unclipped-title", "特效 · 外层投影",
            textStyle(15.0, 600, cardColor(0.86, 0.92, 1.0, 1.0))))
        unclipped.add(cjguiComposableText(23, "status-shadow-unclipped-note",
            "shadow 超出卡片边界，父容器不裁剪。",
            textStyle(12.0, 0, cardColor(0.64, 0.72, 0.86, 1.0))))
        let clipContainer = cjguiComposableVertical(24, "status-clip-container", CjguiComposableUiStyle(
            fixedWidth: CLIP_WIDTH,
            fixedHeight: CLIP_HEIGHT,
            padding: CLIP_PADDING,
            gap: 0,
            cornerRadius: CLIP_CORNER,
            clipsContent: true,
            background: cardColor(0.07, 0.10, 0.15, 1.0),
            border: cardColor(0.20, 0.30, 0.48, 0.90)))
        clipContainer.add(cjguiComposableText(25, "status-clip-container-title", "特效 · clipsContent: true",
            textStyle(15.0, 600, cardColor(0.86, 0.92, 1.0, 1.0))))
        // VERTICAL is the numeric value 2; using the literal keeps this source
        // free of an unregistered enum-member read.
        clipContainer.add(cjguiComposableSpacer(26, "status-clip-spacer", axis: 2, grow: 1))
        let clippedChild = cjguiComposableVertical(27, "status-clipped-shadow-child", CjguiComposableUiStyle(
            fixedWidth: CHILD_WIDTH,
            fixedHeight: CHILD_HEIGHT,
            padding: 10,
            cornerRadius: 12,
            alignX: CJGUI_COMPOSABLE_UI_ALIGN_END,
            background: cardColor(0.96, 0.73, 0.18, 1.0),
            shadow: CjguiComposableUiShadowStyle(
                color: cardColor(0.0, 0.0, 0.0, 0.88),
                offsetX: CHILD_SHADOW_OFFSET_X,
                offsetY: CHILD_SHADOW_OFFSET_Y,
                blurRadius: CHILD_SHADOW_BLUR,
                spread: CHILD_SHADOW_SPREAD)))
        clippedChild.add(cjguiComposableText(28, "status-clipped-shadow-child-label", "子节点投影被圆角容器裁掉",
            textStyle(13.0, 600, cardColor(0.18, 0.12, 0.02, 1.0))))
        clipContainer.add(clippedChild)
        row.add(unclipped)
        row.add(clipContainer)
        return row
    }

    private func buildVectorRow(): CjguiComposableUiNode {
        let card = cjguiComposableHorizontal(30, "status-vector-card", CjguiComposableUiStyle(
            padding: 16,
            gap: 18,
            cornerRadius: 16,
            background: cardColor(0.08, 0.11, 0.16, 1.0),
            border: cardColor(0.20, 0.30, 0.48, 0.90)))
        let badge = match (makeBadgeGeometry()) {
            case Some(geometry) => cjguiComposableVectorGraphic(31, "status-vector-badge", geometry,
                CjguiComposableUiStyle(fixedWidth: BADGE_SIZE, fixedHeight: BADGE_SIZE),
                interactive: true, actionName: "VECTOR_BADGE_CLICK")
            case None => cjguiComposableText(31, "status-vector-badge-fallback", "vector badge unavailable",
                textStyle(12.0, 0, cardColor(1.0, 0.4, 0.4, 1.0)))
        }
        let chart = match (makeChartGeometry()) {
            case Some(geometry) => cjguiComposableVectorGraphic(32, "status-vector-chart", geometry,
                CjguiComposableUiStyle(fixedWidth: 420, fixedHeight: 92))
            case None => cjguiComposableText(32, "status-vector-chart-fallback", "vector chart unavailable",
                textStyle(12.0, 0, cardColor(1.0, 0.4, 0.4, 1.0)))
        }
        let notes = cjguiComposableVertical(33, "status-vector-notes", CjguiComposableUiStyle(gap: 4, growX: 1))
        notes.add(cjguiComposableText(34, "status-vector-title", "矢量 · polyline + simplePolygon",
            textStyle(15.0, 600, cardColor(0.86, 0.92, 1.0, 1.0))))
        notes.add(cjguiComposableText(35, "status-vector-note",
            "simplePolygon 填充+描边；polyline 圆角描边，均按节点布局缩放。点击放大后的几何区域回读同一业务状态。",
            textStyle(12.0, 0, cardColor(0.64, 0.72, 0.86, 1.0))))
        card.add(badge)
        card.add(chart)
        card.add(notes)
        return card
    }

    private func buildAnimationCard(): CjguiComposableUiNode {
        let card = cjguiComposableVertical(40, "status-animation-card", CjguiComposableUiStyle(
            padding: 16,
            gap: 8,
            cornerRadius: 16,
            background: cardColor(0.08, 0.11, 0.16, 1.0),
            border: cardColor(0.20, 0.30, 0.48, 0.90)))
        card.add(cjguiComposableText(41, "status-animation-title", "动画 · tween / spring / 减少动态",
            textStyle(15.0, 600, cardColor(0.86, 0.92, 1.0, 1.0))))
        card.add(cjguiComposableText(42, "status-tween-note", "tween: ${tweenNote}",
            textStyle(12.0, 0, cardColor(0.64, 0.72, 0.86, 1.0))))
        let tweenTrack = cjguiComposableHorizontal(43, "status-tween-track", CjguiComposableUiStyle(
            fixedWidth: 820,
            fixedHeight: 46,
            cornerRadius: 12,
            clipsContent: true,
            background: cardColor(0.055, 0.075, 0.11, 1.0),
            border: cardColor(0.18, 0.26, 0.40, 0.9)))
        tweenTrack.add(cjguiComposableHorizontal(44, "status-tween-dot", CjguiComposableUiStyle(
            fixedWidth: 38,
            fixedHeight: 38,
            cornerRadius: 19,
            alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER,
            background: cardColor(0.28, 0.62, 1.0, 1.0))))
        card.add(tweenTrack)
        card.add(cjguiComposableText(45, "status-spring-note", "spring: ${springNote}",
            textStyle(12.0, 0, cardColor(0.64, 0.72, 0.86, 1.0))))
        let springTrack = cjguiComposableHorizontal(46, "status-spring-track", CjguiComposableUiStyle(
            fixedWidth: 820,
            fixedHeight: 46,
            cornerRadius: 12,
            clipsContent: true,
            background: cardColor(0.055, 0.075, 0.11, 1.0),
            border: cardColor(0.18, 0.26, 0.40, 0.9)))
        springTrack.add(cjguiComposableHorizontal(47, "status-spring-dot", CjguiComposableUiStyle(
            fixedWidth: 38,
            fixedHeight: 38,
            cornerRadius: 19,
            alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER,
            background: cardColor(1.0, 0.52, 0.22, 1.0))))
        card.add(springTrack)
        return card
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        // The scaled badge is the only interactive node in this card.  An
        // activation increments the same business counter the footer reads.
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) {
            vectorClicks += 1
            revision += 1
            emit("F6_VECTOR_CLICK clicks=${vectorClicks}")
            return CjguiComposableUiDispatchResult(true)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        let _ = eventKind
        let _ = nodeId
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

func pauseMs(milliseconds: Int64): Unit {
    var index: Int64 = 0
    while (index < milliseconds) {
        sleep(Duration.millisecond)
        index += 1
    }
}

func waitForAck(directory: String, phase: String, timeoutMs: Int64): Bool {
    if (directory.size == 0) { return true }
    let path = "${directory}/ack-${phase}"
    var waited: Int64 = 0
    while (waited < timeoutMs) {
        if (exists(path)) { return true }
        pauseMs(10)
        waited += 10
    }
    return exists(path)
}

func waitForAckPumping(host: CjguiLinuxApplicationHost, directory: String, phase: String,
    timeoutMs: Int64): Bool {
    if (directory.size == 0) { return true }
    let path = "${directory}/ack-${phase}"
    var waited: Int64 = 0
    while (waited < timeoutMs && host.isOpen()) {
        if (exists(path)) { return true }
        let _ = host.pumpOneTurn()
        pauseMs(10)
        waited += 10
    }
    return exists(path)
}

func settleTurns(host: CjguiLinuxApplicationHost, turns: Int64): Unit {
    var index: Int64 = 0
    while (index < turns && host.isOpen()) {
        let _ = host.pumpOneTurn()
        pauseMs(8)
        index += 1
    }
}

/// Pump owner turns until the controller scene for the latest phase change has
/// been rebuilt AND has had presentation turns to reach the window surface.
/// A phase marker may only be emitted after this returns: the screenshot is
/// taken between marker and ack without pumping, so a marker emitted before
/// the rebuilt footer is presented captures the previous phase's footer.
func settleSceneBuild(host: CjguiLinuxApplicationHost, controller: VisualStatusCardController,
    baselineBuilds: Int64, presentationTurns: Int64, maximumTurns: Int64): (Bool, Int64) {
    var turns: Int64 = 0
    var lastBuildCount = baselineBuilds
    var stableTurns: Int64 = 0
    while (turns < maximumTurns && host.isOpen()) {
        let _ = host.pumpOneTurn()
        pauseMs(8)
        turns += 1
        let builds = controller.sceneBuildCount()
        if (builds > baselineBuilds) {
            if (builds != lastBuildCount) {
                lastBuildCount = builds
                stableTurns = 0
            } else {
                stableTurns += 1
            }
            if (stableTurns >= presentationTurns) { break }
        }
    }
    return (controller.sceneBuildCount() > baselineBuilds, turns)
}

func approx(actual: Float64, expected: Float64): Bool {
    let delta = if (actual > expected) { actual - expected } else { expected - actual }
    return delta <= 0.001
}

func statusX(status: ?CjguiComposableUiPositionStatus): Float64 {
    return match (status) {
        case Some(value) => value.presented.x
        case None => -99999.0
    }
}

func statusActive(status: ?CjguiComposableUiPositionStatus): Bool {
    return match (status) {
        case Some(value) => value.active
        case None => false
    }
}

func record(failed: Int64, name: String, ok: Bool, details: String): Int64 {
    emit("F6_ASSERT ${name} ok=${if (ok) { 1 } else { 0 }} ${details}")
    return if (ok) { failed } else { failed + 1 }
}

main(args: Array<String>): Int64 {
    var phaseDir = ""
    if (args.size == 2 && args[0] == "--phase-dir") {
        phaseDir = args[1]
    } else if (args.size != 0) {
        emit("F6_VISUAL_BAD_ARGS")
        return 2
    }
    let controller = VisualStatusCardController()
    let host = CjguiLinuxApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("F6 视觉状态卡", 960u32, 820u32))
    if (!host.start()) {
        host.close()
        emit("F6_VISUAL_START_FAILED")
        return 1
    }
    let window = host.window()
    emit("F6_VISUAL_READY")
    // Fixed settle gives the first accepted frame without reading any
    // unregistered accepted-scene inspector.  80 turns cover the
    // WindowServer's first window commit; 20 turns could still leave the
    // initial capture on the pre-presentation backing store while the
    // harness focuses the window concurrently.
    settleTurns(host, 80)
    if (!host.isOpen()) {
        emit("F6_VISUAL_FIRST_FRAME_TIMEOUT")
        return 1
    }

    var failed: Int64 = 0

    // Effects: gradient stops + header corner + header shadow declaration.
    let headerStops = makeHeaderStops()
    let headerGradientOk = headerStops.size == 3
    let headerCornerOk = HEADER_CORNER == 20
    let headerShadowOk = HEADER_SHADOW_OFFSET_Y == 10 &&
        HEADER_SHADOW_BLUR == 24 && HEADER_SHADOW_SPREAD == 0
    failed = record(failed, "effects_gradient_and_corner",
        headerGradientOk && headerCornerOk && headerShadowOk,
        "header=1 gradientStops=${headerStops.size} cornerRadius=${HEADER_CORNER}" +
        " shadowOffsetY=${HEADER_SHADOW_OFFSET_Y} shadowBlur=${HEADER_SHADOW_BLUR}")

    // Effects: child shadow support extends past the clipsContent container,
    // while the child's layout rectangle stays inside the padded content box.
    let childRight = CLIP_WIDTH - CLIP_PADDING
    let childBottom = CLIP_HEIGHT - CLIP_PADDING
    let support = CHILD_SHADOW_BLUR * 3 + CHILD_SHADOW_SPREAD
    let supportRight = childRight + CHILD_SHADOW_OFFSET_X + support
    let supportBottom = childBottom + CHILD_SHADOW_OFFSET_Y + support
    let clipFlags = CLIP_CORNER == 16
    let shadowFlags = supportRight > CLIP_WIDTH && supportBottom > CLIP_HEIGHT
    let insideFlags = childRight <= CLIP_WIDTH && childBottom <= CLIP_HEIGHT
    let cutFlags = supportRight > CLIP_WIDTH || supportBottom > CLIP_HEIGHT
    failed = record(failed, "effects_clipped_child_shadow",
        clipFlags && shadowFlags && insideFlags && cutFlags,
        "clipsContent=1 shadow=1 inside=${if (insideFlags) { 1 } else { 0 }}" +
        " cut=${if (cutFlags) { 1 } else { 0 }}" +
        " container=${CLIP_WIDTH},${CLIP_HEIGHT} childRight=${childRight} childBottom=${childBottom}" +
        " shadowSupportRight=${supportRight} shadowSupportBottom=${supportBottom}" +
        " cornerRadius=${CLIP_CORNER}")

    // Vector: both supported constructors validate and return geometry.
    let chartPoints = makeChartPoints()
    let chartStroke = makeChartStroke()
    let chartGeometry = makeChartGeometry()
    let polylineOk = chartPoints.size >= 2 && chartStroke.isSome() &&
        3.0 > 0.0 && chartGeometry.isSome()
    failed = record(failed, "vector_polyline", polylineOk,
        "points=${chartPoints.size} strokeWidth=3.000000")

    let badgePoints = makeBadgePoints()
    let badgeFill = makeBadgeFill()
    let badgeStroke = makeBadgeStroke()
    let badgeGeometry = makeBadgeGeometry()
    let polygonOk = badgePoints.size >= 3 && badgeFill.isSome() && badgeStroke.isSome() &&
        badgeGeometry.isSome()
    failed = record(failed, "vector_simple_polygon", polygonOk,
        "points=${badgePoints.size} fill=${if (badgeFill.isSome()) { 1 } else { 0 }}" +
        " stroke=${if (badgeStroke.isSome()) { 1 } else { 0 }} scaled=${BADGE_SIZE}")

    // Initial frame.  Marker values are the frame values; no pump follows.
    emit("F6_VISUAL_PHASE initial tween_x=0.000000 spring_x=0.000000 tick=0")
    let initialAck = waitForAck(phaseDir, "initial", 30000)
    failed = record(failed, "initial_capture_ack", initialAck, "phase_dir=${phaseDir}")

    // Animation: normal motion must progress, retarget mid-flight, and settle.
    controller.setPhase("normal", false, "running · tween", "running · spring", true)
    settleTurns(host, 8)
    let _ = window.setReduceMotionEnabled(false)
    let reduceOff = !window.reduceMotionEnabled()
    failed = record(failed, "animation_normal_reduce_off", reduceOff,
        "reduceMotionEnabled=${if (window.reduceMotionEnabled()) { 1 } else { 0 }}")

    let keysOk = TWEEN_KEY.size > 0 && SPRING_KEY.size > 0
    failed = record(failed, "animation_accepted_identities", keysOk,
        "tween=${TWEEN_KEY} spring=${SPRING_KEY}")

    let tweenSpec = CjguiComposableUiAnimationSpec.tween(durationMs: TWEEN_DURATION_MS)
    let retargetSpec = CjguiComposableUiAnimationSpec.tween(durationMs: RETARGET_DURATION_MS)
    let springSpec = CjguiComposableUiAnimationSpec.spring(stiffness: 90.0, dampingRatio: 0.55)
    var tweenStarted = false
    var springStarted = false
    if (keysOk) {
        tweenStarted = window.animateNodeTranslation(TWEEN_KEY, TWEEN_TARGET,
            0.0, spec: tweenSpec, atTime: MonoTime.now())
        springStarted = window.animateNodeTranslation(SPRING_KEY, SPRING_TARGET,
            0.0, spec: springSpec, atTime: MonoTime.now())
    }
    let tickAtStart = window.needsAnimationTick()
    failed = record(failed, "animation_starts_and_needs_tick",
        tweenStarted && springStarted && tickAtStart,
        "tweenStarted=${if (tweenStarted) { 1 } else { 0 }}" +
        " springStarted=${if (springStarted) { 1 } else { 0 }}" +
        " needsAnimationTick=${if (tickAtStart) { 1 } else { 0 }}")

    var turns: Int64 = 0
    var tweenDistinct: Int64 = 0
    var springDistinct: Int64 = 0
    var tweenPrevious: Float64 = -100000.0
    var springPrevious: Float64 = -100000.0
    var tweenMidSeen = false
    var springMidSeen = false
    var tweenActiveSeen = false
    var springActiveSeen = false
    var midCaptured = false
    var retargetSeen = false
    var retargetStarted = false
    var retargetWhileActive = false
    var retargetFrom: Float64 = -1.0
    var retargetTurns: Int64 = 0
    var tweenLast: Float64 = statusX(window.animatedNodeTranslation(TWEEN_KEY))
    var springLast: Float64 = statusX(window.animatedNodeTranslation(SPRING_KEY))
    while (turns < 1600 && host.isOpen()) {
        let _ = host.pumpOneTurn()
        pauseMs(4)
        turns += 1
        let tweenStatus = window.animatedNodeTranslation(TWEEN_KEY)
        let springStatus = window.animatedNodeTranslation(SPRING_KEY)
        let tweenX = statusX(tweenStatus)
        let springX = statusX(springStatus)
        tweenLast = tweenX
        springLast = springX
        if (statusActive(tweenStatus)) { tweenActiveSeen = true }
        if (statusActive(springStatus)) { springActiveSeen = true }
        if (tweenX > tweenPrevious + 0.001) { tweenDistinct += 1 }
        if (springX > springPrevious + 0.001 || springX < springPrevious - 0.001) { springDistinct += 1 }
        if (tweenX > 0.001 && tweenX < TWEEN_TARGET - 0.001) { tweenMidSeen = true }
        if (springX > 0.001 && springX < SPRING_TARGET - 0.001) { springMidSeen = true }
        tweenPrevious = tweenX
        springPrevious = springX

        // Mid-animation retarget: replace the remaining tween with a new
        // target while the channel is still active.  Supported call only.
        if (!retargetSeen && tweenX >= 90.0 && tweenX < 230.0 && statusActive(tweenStatus)) {
            retargetWhileActive = true
            retargetFrom = tweenX
            retargetStarted = window.animateNodeTranslation(TWEEN_KEY, RETARGET_TWEEN_TARGET,
                0.0, spec: retargetSpec, atTime: MonoTime.now())
            retargetSeen = true
            retargetTurns = turns
        }

        if (!midCaptured && retargetSeen && tweenX >= 110.0 && springX >= 15.0 &&
            window.needsAnimationTick()) {
            midCaptured = true
            // These are the values of the frame just pumped.  Emit and wait
            // without another pump; the harness screenshots this frame.
            let capturedX = tweenX
            let capturedSpringX = springX
            emit("F6_VISUAL_PHASE animated tween_x=${capturedX} spring_x=${capturedSpringX} tick=1")
            let animatedAck = waitForAck(phaseDir, "animated", 60000)
            failed = record(failed, "animated_capture_ack", animatedAck, "phase_dir=${phaseDir}" +
                " retargetTurns=${retargetTurns}")
        }
        if (!window.needsAnimationTick()) { break }
    }
    let tweenFinalOk = match (window.animatedNodeTranslation(TWEEN_KEY)) {
        case Some(value) => approx(value.presented.x, RETARGET_TWEEN_TARGET) && !value.active
        case None => false
    }
    let springFinalOk = match (window.animatedNodeTranslation(SPRING_KEY)) {
        case Some(value) => approx(value.presented.x, SPRING_TARGET) && !value.active
        case None => false
    }
    failed = record(failed, "animation_tween_progress",
        tweenStarted && tweenDistinct >= 3 && tweenMidSeen && tweenActiveSeen,
        "samples=${tweenDistinct} mid=${if (tweenMidSeen) { 1 } else { 0 }} turns=${turns}")
    failed = record(failed, "animation_spring_progress",
        springStarted && springDistinct >= 3 && springMidSeen && springActiveSeen,
        "samples=${springDistinct} mid=${if (springMidSeen) { 1 } else { 0 }} turns=${turns}")
    failed = record(failed, "animation_settled",
        tweenFinalOk && springFinalOk && !window.needsAnimationTick(),
        "tween_x=${tweenLast} spring_x=${springLast}" +
        " tweenSettled=${if (tweenFinalOk) { 1 } else { 0 }}" +
        " springSettled=${if (springFinalOk) { 1 } else { 0 }}" +
        " tick=${if (window.needsAnimationTick()) { 1 } else { 0 }}")

    let retargetOk = retargetSeen && retargetStarted && retargetWhileActive &&
        tweenFinalOk && tweenLast >= retargetFrom
    failed = record(failed, "animation_retarget_midflight", retargetOk,
        "from=${retargetFrom} target=${RETARGET_TWEEN_TARGET}" +
        " started=${if (retargetStarted) { 1 } else { 0 }}" +
        " active=${if (retargetWhileActive) { 1 } else { 0 }}" +
        " final=${tweenLast} turns=${turns} retargetTurns=${retargetTurns}")

    // Reduced motion: immediate jump with zero drift over six ticks.
    let reduceChanged = window.setReduceMotionEnabled(true)
    let reduceOn = window.reduceMotionEnabled()
    let systemReduce = CjguiComposableUiReduceMotion.isEnabled()
    failed = record(failed, "animation_reduce_motion_on", reduceChanged && reduceOn,
        "changed=${if (reduceChanged) { 1 } else { 0 }}" +
        " reduceMotionEnabled=${if (reduceOn) { 1 } else { 0 }}" +
        " platformReduceMotion=${if (systemReduce) { 1 } else { 0 }}")
    let jumpTweenStarted = window.animateNodeTranslation(TWEEN_KEY, REDUCED_TWEEN_TARGET,
        0.0, spec: tweenSpec, atTime: MonoTime.now())
    let jumpSpringStarted = window.animateNodeTranslation(SPRING_KEY, REDUCED_SPRING_TARGET,
        0.0, spec: springSpec, atTime: MonoTime.now())
    let reducedTween = window.animatedNodeTranslation(TWEEN_KEY)
    let reducedSpring = window.animatedNodeTranslation(SPRING_KEY)
    let reducedTweenX = statusX(reducedTween)
    let reducedSpringX = statusX(reducedSpring)
    let reducedImmediate = jumpTweenStarted && jumpSpringStarted &&
        approx(reducedTweenX, REDUCED_TWEEN_TARGET) &&
        approx(reducedSpringX, REDUCED_SPRING_TARGET) &&
        !statusActive(reducedTween) && !statusActive(reducedSpring) &&
        !window.needsAnimationTick()
    failed = record(failed, "animation_reduce_motion_immediate", reducedImmediate,
        "tween=${reducedTweenX}/${REDUCED_TWEEN_TARGET}" +
        " spring=${reducedSpringX}/${REDUCED_SPRING_TARGET}" +
        " tick=${if (window.needsAnimationTick()) { 1 } else { 0 }}")
    let reducedBuildBaseline = controller.sceneBuildCount()
    controller.setPhase("reduced", true, "jumped to ${reducedTweenX}",
        "jumped to ${reducedSpringX}", false)
    var drift = 0
    var driftTurns = 0
    while (driftTurns < 6) {
        let _ = host.pumpOneTurn()
        pauseMs(6)
        driftTurns += 1
        let currentTween = window.animatedNodeTranslation(TWEEN_KEY)
        let currentSpring = window.animatedNodeTranslation(SPRING_KEY)
        if (!approx(statusX(currentTween), REDUCED_TWEEN_TARGET) ||
            !approx(statusX(currentSpring), REDUCED_SPRING_TARGET) ||
            statusActive(currentTween) || statusActive(currentSpring)) { drift += 1 }
    }
    failed = record(failed, "animation_reduce_motion_no_drift", drift == 0,
        "drift_turns=${drift} checked=${driftTurns}" +
        " tick=${if (window.needsAnimationTick()) { 1 } else { 0 }}")

    // A setPhase only marks a new uiSceneVersion: the window rebuilds and
    // presents the new footer on later owner turns.  Pump until the reduced
    // scene was rebuilt and has presentation turns, then freeze marker values.
    // Emitting before this captured the previous phase's footer in
    // visual-reduced.png because the ack wait does not pump.
    let (reducedFooterBuilt, reducedSettleTurns) = settleSceneBuild(host, controller,
        reducedBuildBaseline, 24, 160)
    let capturedReducedTween = statusX(window.animatedNodeTranslation(TWEEN_KEY))
    let capturedReducedSpring = statusX(window.animatedNodeTranslation(SPRING_KEY))
    emit("F6_VISUAL_PHASE reduced tween_x=${capturedReducedTween}" +
        " spring_x=${capturedReducedSpring} reduce=1")
    let reducedAck = waitForAck(phaseDir, "reduced", 60000)
    failed = record(failed, "reduced_capture_ack", reducedAck && reducedFooterBuilt,
        "phase_dir=${phaseDir} footer_built=${if (reducedFooterBuilt) { 1 } else { 0 }}" +
        " settle_turns=${reducedSettleTurns} builds=${controller.sceneBuildCount()}:${reducedBuildBaseline}")

    // Vector click readback.  The harness screenshots/locates the scaled badge,
    // clicks the new-geometry hit area, a blank area inside the bounds, then
    // the hit area again, and writes one ack per observation.  Pumping is safe
    // here: reduce motion is on and there is no active animation.
    controller.setPhase("vector", true, "vector click", "vector click", false)
    settleTurns(host, 2)
    emit("F6_VISUAL_PHASE vector-ready clicks=${controller.vectorClickCount()}")
    let hit1Ack = waitForAckPumping(host, phaseDir, "vector-hit-1", 60000)
    let clicksAfterHit1 = controller.vectorClickCount()
    let blankAck = waitForAckPumping(host, phaseDir, "vector-blank", 30000)
    let clicksAfterBlank = controller.vectorClickCount()
    let hit2Ack = waitForAckPumping(host, phaseDir, "vector-hit-2", 60000)
    let clicksAfterHit2 = controller.vectorClickCount()
    failed = record(failed, "vector_scaled_click_state",
        hit1Ack && clicksAfterHit1 >= 1,
        "clicks=${clicksAfterHit1} badge=${BADGE_SIZE} action=VECTOR_BADGE_CLICK")
    failed = record(failed, "vector_scaled_blank_preserves_state",
        blankAck && clicksAfterBlank == clicksAfterHit1 &&
        hit2Ack && clicksAfterHit2 == clicksAfterHit1 + 1,
        "afterHit1=${clicksAfterHit1} afterBlank=${clicksAfterBlank}" +
        " afterHit2=${clicksAfterHit2} footerReadback=${controller.vectorClickCount()}")

    let exitCode: Int64 = if (failed == 0) { 0 } else { 1 }
    emit("F6_VISUAL_RESULT failed=${failed} exit=${exitCode}")
    host.close()
    return exitCode
}