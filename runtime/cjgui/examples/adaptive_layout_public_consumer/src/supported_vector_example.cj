package adaptive_layout_public_consumer

import cjgui.*
import cjgui_shared_operation_core.*
import std.math.*

// Worked visual_vector example (Wave 13B-D3).
//
// This file owns the supported-API-only geometry used by the normal
// adaptive_layout_public_consumer window:
//   * one open polyline with a visible stroke;
//   * one enlarged simplePolygon (fill + stroke) whose accepted geometry is
//     interactive and routes the real TOGGLE_RESOURCE business action;
//   * explicit invalid declarations that must return None; and
//   * the viewBox -> resolved-layout scaling rule plus the geometry-only hit
//     rule the framework applies inside the node's bounding box.
//
// The unlisted experimental geometry factories are not part of the supported
// group, so this worked example uses only the supported entries: polyline,
// simplePolygon, Point, Color, Paint, the cap/join constants and
// cjguiComposableVectorGraphic.

let SUPPORTED_VECTOR_POLYLINE_NODE: Int64 = 18
let SUPPORTED_VECTOR_POLYGON_NODE: Int64 = 19
let SUPPORTED_VECTOR_STATUS_NODE: Int64 = 20
let SUPPORTED_VECTOR_POLYLINE_SEMANTIC: String = "adaptive-supported-vector-polyline"
let SUPPORTED_VECTOR_POLYGON_SEMANTIC: String = "adaptive-vector-beacon"
let SUPPORTED_VECTOR_STATUS_SEMANTIC: String = "adaptive-supported-vector-status"

let SUPPORTED_VECTOR_VIEWBOX_WIDTH: Float64 = 160.0
let SUPPORTED_VECTOR_VIEWBOX_HEIGHT: Float64 = 100.0
/// The layout size the normal window gives the interactive polygon. The
/// startup probe uses the same constants, so it needs no unlisted
/// accepted-bounds query.
let SUPPORTED_VECTOR_POLYGON_LAYOUT_WIDTH: Int64 = 240
let SUPPORTED_VECTOR_POLYGON_LAYOUT_HEIGHT: Int64 = 150
let SUPPORTED_VECTOR_POLYLINE_VIEWBOX_WIDTH: Float64 = 120.0
let SUPPORTED_VECTOR_POLYLINE_VIEWBOX_HEIGHT: Float64 = 60.0
/// ViewBox coordinates of the polygon centre and of a point that is inside the
/// polygon's bounding box (12..148 x 8..92) but outside the polygon itself.
let SUPPORTED_VECTOR_POLYGON_CENTER_X: Float64 = 80.0
let SUPPORTED_VECTOR_POLYGON_CENTER_Y: Float64 = 50.0
let SUPPORTED_VECTOR_BLANK_X: Float64 = 20.0
let SUPPORTED_VECTOR_BLANK_Y: Float64 = 20.0
let SUPPORTED_VECTOR_EPSILON: Float64 = 1.0e-9

private func supportedVectorExampleFill(marked: Bool): CjguiComposableUiVectorColor {
    if (marked) {
        return CjguiComposableUiVectorColor(0.95, 0.30, 0.23, 0.86)
    }
    return CjguiComposableUiVectorColor(0.18, 0.52, 0.92, 0.86)
}

private func supportedVectorExamplePolygonPaint(marked: Bool): CjguiComposableUiVectorPaint {
    return CjguiComposableUiVectorPaint(Some(supportedVectorExampleFill(marked)),
        Some(CjguiComposableUiVectorColor(0.96, 0.86, 0.30, 1.0)), 4.0,
        CJGUI_COMPOSABLE_UI_VECTOR_CAP_BUTT, CJGUI_COMPOSABLE_UI_VECTOR_JOIN_MITER)
}

private func supportedVectorExampleStrokePaint(): CjguiComposableUiVectorPaint {
    return CjguiComposableUiVectorPaint(None,
        Some(CjguiComposableUiVectorColor(0.58, 0.86, 1.0, 1.0)), 3.0,
        CJGUI_COMPOSABLE_UI_VECTOR_CAP_ROUND, CJGUI_COMPOSABLE_UI_VECTOR_JOIN_ROUND)
}

/// Five finite points inside the 120x60 viewBox joined by a visible round
/// stroke. This is the non-interactive decoration half of the worked example.
public func supportedVectorExamplePolyline(): ?CjguiComposableUiVectorGeometry {
    let points: Array<CjguiComposableUiVectorPoint> = [
        CjguiComposableUiVectorPoint(8.0, 44.0),
        CjguiComposableUiVectorPoint(34.0, 16.0),
        CjguiComposableUiVectorPoint(58.0, 36.0),
        CjguiComposableUiVectorPoint(82.0, 12.0),
        CjguiComposableUiVectorPoint(112.0, 32.0)
    ]
    return CjguiComposableUiVectorGeometry.polyline(
        SUPPORTED_VECTOR_POLYLINE_VIEWBOX_WIDTH, SUPPORTED_VECTOR_POLYLINE_VIEWBOX_HEIGHT,
        points, supportedVectorExampleStrokePaint())
}

/// Five finite, distinct, non-self-intersecting points inside the 160x100
/// viewBox with nonzero area. The fill follows the durable owner state; the
/// visible stroke stays constant so the geometry boundary stays readable.
public func supportedVectorExamplePolygon(marked!: Bool = false): ?CjguiComposableUiVectorGeometry {
    let points: Array<CjguiComposableUiVectorPoint> = [
        CjguiComposableUiVectorPoint(80.0, 8.0),
        CjguiComposableUiVectorPoint(148.0, 42.0),
        CjguiComposableUiVectorPoint(122.0, 92.0),
        CjguiComposableUiVectorPoint(38.0, 92.0),
        CjguiComposableUiVectorPoint(12.0, 42.0)
    ]
    return CjguiComposableUiVectorGeometry.simplePolygon(
        SUPPORTED_VECTOR_VIEWBOX_WIDTH, SUPPORTED_VECTOR_VIEWBOX_HEIGHT, points,
        supportedVectorExamplePolygonPaint(marked))
}

// ---------------------------------------------------------------------------
// Invalid declarations. Each call goes through the same public factory as the
// valid shapes; the factory must return None rather than repairing the input.
// ---------------------------------------------------------------------------

public func supportedVectorExamplePolygonWithTooFewPointsIsNone(): Bool {
    let points: Array<CjguiComposableUiVectorPoint> = [
        CjguiComposableUiVectorPoint(10.0, 10.0),
        CjguiComposableUiVectorPoint(90.0, 10.0)
    ]
    return CjguiComposableUiVectorGeometry.simplePolygon(100.0, 100.0, points,
        supportedVectorExamplePolygonPaint(false)).isNone()
}

/// Five points with a nonzero signed area whose first and third edges cross:
/// the factory must reject it as a self-intersecting simple polygon.
public func supportedVectorExampleSelfIntersectingPolygonIsNone(): Bool {
    let points: Array<CjguiComposableUiVectorPoint> = [
        CjguiComposableUiVectorPoint(10.0, 10.0),
        CjguiComposableUiVectorPoint(90.0, 10.0),
        CjguiComposableUiVectorPoint(10.0, 90.0),
        CjguiComposableUiVectorPoint(90.0, 90.0),
        CjguiComposableUiVectorPoint(30.0, 50.0)
    ]
    return CjguiComposableUiVectorGeometry.simplePolygon(100.0, 100.0, points,
        supportedVectorExamplePolygonPaint(false)).isNone()
}

public func supportedVectorExampleOutOfViewBoxPolygonIsNone(): Bool {
    let points: Array<CjguiComposableUiVectorPoint> = [
        CjguiComposableUiVectorPoint(10.0, 10.0),
        CjguiComposableUiVectorPoint(200.0, 10.0),
        CjguiComposableUiVectorPoint(10.0, 20.0)
    ]
    return CjguiComposableUiVectorGeometry.simplePolygon(100.0, 100.0, points,
        supportedVectorExamplePolygonPaint(false)).isNone()
}

public func supportedVectorExampleNaNPointPolygonIsNone(): Bool {
    let points: Array<CjguiComposableUiVectorPoint> = [
        CjguiComposableUiVectorPoint(10.0, 10.0),
        CjguiComposableUiVectorPoint(Float64.NaN, 10.0),
        CjguiComposableUiVectorPoint(50.0, 90.0)
    ]
    return CjguiComposableUiVectorGeometry.simplePolygon(100.0, 100.0, points,
        supportedVectorExamplePolygonPaint(false)).isNone()
}

/// A polyline has no fill region, so a fill-only paint must be rejected even
/// though the colour itself is valid.
public func supportedVectorExampleInvisibleStrokePolylineIsNone(): Bool {
    let paint = CjguiComposableUiVectorPaint(
        Some(CjguiComposableUiVectorColor(0.20, 0.60, 0.90, 0.86)), None, 0.0,
        CJGUI_COMPOSABLE_UI_VECTOR_CAP_ROUND, CJGUI_COMPOSABLE_UI_VECTOR_JOIN_ROUND)
    let points: Array<CjguiComposableUiVectorPoint> = [
        CjguiComposableUiVectorPoint(10.0, 10.0),
        CjguiComposableUiVectorPoint(100.0, 40.0)
    ]
    return CjguiComposableUiVectorGeometry.polyline(120.0, 60.0, points, paint).isNone()
}

public func supportedVectorExampleInvalidCallsAllReturnNone(): Bool {
    return supportedVectorExamplePolygonWithTooFewPointsIsNone() &&
        supportedVectorExampleSelfIntersectingPolygonIsNone() &&
        supportedVectorExampleOutOfViewBoxPolygonIsNone() &&
        supportedVectorExampleNaNPointPolygonIsNone() &&
        supportedVectorExampleInvisibleStrokePolylineIsNone()
}

/// The same durable operation the ordinary TOGGLE_RESOURCE event reaches in
/// main.cj. The buttons and the worked polygon both run this function, so the
/// vector demonstration cannot drift into a private state copy.
public func supportedVectorExampleToggleResource(domain: CjguiSharedOperationList): Bool {
    let current = domain.snapshot().recordAt(0).isMarked
    return domain.setMarkedFromHuman(7101, !current).applied
}

/// One line of accepted owner state for the status text in the normal window.
public func supportedVectorExampleStatusLine(marked: Bool, version: Int64): String {
    return "矢量示例 polyline + simplePolygon · TOGGLE_RESOURCE owner=" +
        "${if (marked) { "选中" } else { "未选中" }} version=${version} · 非法几何=" +
        "${if (supportedVectorExampleInvalidCallsAllReturnNone()) { "None" } else { "FAIL" }}"
}

/// Map a viewBox coordinate into the node's resolved layout bounds. The
/// framework uses the same proportional scale when it paints and hit-tests.
public func supportedVectorExampleLayoutPoint(viewBoxX: Float64, viewBoxY: Float64,
    viewBoxWidth: Float64, viewBoxHeight: Float64,
    layoutWidth: Float64, layoutHeight: Float64): (Float64, Float64) {
    if (!(viewBoxWidth > 0.0) || !(viewBoxHeight > 0.0) ||
        !(layoutWidth > 0.0) || !(layoutHeight > 0.0)) {
        return (0.0, 0.0)
    }
    return (viewBoxX * layoutWidth / viewBoxWidth, viewBoxY * layoutHeight / viewBoxHeight)
}

/// Geometry-only hit rule for the worked simplePolygon. The layout-local point
/// is mapped back into viewBox coordinates, then the filled interior or the
/// stroke band is accepted. A point inside the node's bounding box but outside
/// the polygon is rejected, exactly like the framework's accepted-geometry hit.
public func supportedVectorExamplePolygonHitTest(geometry: CjguiComposableUiVectorGeometry,
    layoutWidth: Float64, layoutHeight: Float64, localX: Float64, localY: Float64): Bool {
    if (!(layoutWidth > 0.0) || !(layoutHeight > 0.0) ||
        !(geometry.viewBoxWidth > 0.0) || !(geometry.viewBoxHeight > 0.0)) {
        return false
    }
    let point = CjguiComposableUiVectorPoint(
        localX * geometry.viewBoxWidth / layoutWidth,
        localY * geometry.viewBoxHeight / layoutHeight)
    var fillVisible = false
    if (let Some(fill) <- geometry.paint.fill) {
        fillVisible = fill.alpha > 0.0
    }
    if (fillVisible && supportedVectorExamplePointInPolygon(point, geometry.points)) {
        return true
    }
    var strokeVisible = false
    if (let Some(stroke) <- geometry.paint.stroke) {
        strokeVisible = stroke.alpha > 0.0 && geometry.paint.strokeWidth > 0.0
    }
    if (strokeVisible && geometry.points.size >= 3) {
        let halfWidth = geometry.paint.strokeWidth / 2.0
        var index = 0
        while (index < geometry.points.size) {
            let next = if (index + 1 == geometry.points.size) { 0 } else { index + 1 }
            if (supportedVectorExamplePointNearSegment(point, geometry.points[index],
                geometry.points[next], halfWidth)) {
                return true
            }
            index += 1
        }
    }
    return false
}

// ---------------------------------------------------------------------------
// Pure geometry helpers (no framework state, no native seam).
// ---------------------------------------------------------------------------

private func supportedVectorExampleAbs(value: Float64): Float64 {
    return if (value < 0.0) { -value } else { value }
}

private func supportedVectorExampleCross(a: CjguiComposableUiVectorPoint,
    b: CjguiComposableUiVectorPoint, c: CjguiComposableUiVectorPoint): Float64 {
    return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
}

private func supportedVectorExampleBetween(value: Float64, first: Float64, second: Float64): Bool {
    let low = if (first < second) { first } else { second }
    let high = if (first > second) { first } else { second }
    return value >= low && value <= high
}

private func supportedVectorExamplePointInPolygon(point: CjguiComposableUiVectorPoint,
    points: Array<CjguiComposableUiVectorPoint>): Bool {
    if (points.size < 3) {
        return false
    }
    var inside = false
    var index = 0
    var previous = points.size - 1
    while (index < points.size) {
        let start = points[previous]
        let end = points[index]
        if (supportedVectorExampleAbs(supportedVectorExampleCross(start, end, point)) <=
            SUPPORTED_VECTOR_EPSILON && supportedVectorExampleBetween(point.x, start.x, end.x) &&
            supportedVectorExampleBetween(point.y, start.y, end.y)) {
            return true
        }
        let crosses = (start.y > point.y) != (end.y > point.y)
        if (crosses && point.x <
            (end.x - start.x) * (point.y - start.y) / (end.y - start.y) + start.x) {
            inside = !inside
        }
        previous = index
        index += 1
    }
    return inside
}

private func supportedVectorExamplePointNearSegment(point: CjguiComposableUiVectorPoint,
    start: CjguiComposableUiVectorPoint, end: CjguiComposableUiVectorPoint,
    halfWidth: Float64): Bool {
    if (halfWidth <= 0.0) {
        return false
    }
    let deltaX = end.x - start.x
    let deltaY = end.y - start.y
    let length = sqrt(deltaX * deltaX + deltaY * deltaY)
    if (!(length > 0.0)) {
        return false
    }
    let unitX = deltaX / length
    let unitY = deltaY / length
    let relativeX = point.x - start.x
    let relativeY = point.y - start.y
    let along = relativeX * unitX + relativeY * unitY
    let across = supportedVectorExampleAbs(relativeX * unitY - relativeY * unitX)
    return along >= 0.0 && along <= length && across <= halfWidth
}