package adaptive_layout_public_consumer

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

// Wave 13B-D3 tests for the packaged `polyline` + `simplePolygon` worked
// example. Every geometry here is built through the public, supported
// factories; the owner test drives the consumer's real TOGGLE_RESOURCE event
// entry with the accepted layout node, exactly as the window dispatches it.

private func wave13VectorPointInViewBox(point: CjguiComposableUiVectorPoint,
    viewBoxWidth: Float64, viewBoxHeight: Float64): Bool {
    return point.x == point.x && point.y == point.y && point.x >= 0.0 &&
        point.x <= viewBoxWidth && point.y >= 0.0 && point.y <= viewBoxHeight
}

private func wave13VectorSignedArea(points: Array<CjguiComposableUiVectorPoint>): Float64 {
    var area = 0.0
    var index = 0
    while (index < points.size) {
        let next = if (index + 1 == points.size) { 0 } else { index + 1 }
        area += points[index].x * points[next].y - points[next].x * points[index].y
        index += 1
    }
    return area
}

@Test
func Wave13VectorPolylineAndPolygonConstructValidGeometry(): Unit {
    let polylineOption = supportedVectorExamplePolyline()
    @Assert(polylineOption.isSome(), true)
    if (let Some(polyline) <- polylineOption) {
        @Assert(polyline.viewBoxWidth > 0.0 && polyline.viewBoxHeight > 0.0, true)
        @Assert(polyline.points.size >= 2 && polyline.points.size <= 12, true)
        var index = 0
        while (index < polyline.points.size) {
            @Assert(wave13VectorPointInViewBox(polyline.points[index],
                polyline.viewBoxWidth, polyline.viewBoxHeight), true)
            index += 1
        }
        let strokeVisible = match (polyline.paint.stroke) {
            case Some(stroke) => stroke.alpha > 0.0 && polyline.paint.strokeWidth > 0.0
            case None => false
        }
        @Assert(strokeVisible, true)
    } else {
        @Assert(false)
    }

    let polygonOption = supportedVectorExamplePolygon()
    @Assert(polygonOption.isSome(), true)
    if (let Some(polygon) <- polygonOption) {
        @Assert(polygon.viewBoxWidth > 0.0 && polygon.viewBoxHeight > 0.0, true)
        @Assert(polygon.points.size >= 3 && polygon.points.size <= 12, true)
        @Assert(polygon.points[0].x == polygon.points[polygon.points.size - 1].x &&
            polygon.points[0].y == polygon.points[polygon.points.size - 1].y, false)
        @Assert(wave13VectorSignedArea(polygon.points) != 0.0, true)
        var index = 0
        while (index < polygon.points.size) {
            @Assert(wave13VectorPointInViewBox(polygon.points[index],
                polygon.viewBoxWidth, polygon.viewBoxHeight), true)
            index += 1
        }
        let fillVisible = match (polygon.paint.fill) {
            case Some(fill) => fill.alpha > 0.0
            case None => false
        }
        let strokeVisible = match (polygon.paint.stroke) {
            case Some(stroke) => stroke.alpha > 0.0 && polygon.paint.strokeWidth > 0.0
            case None => false
        }
        @Assert(fillVisible && strokeVisible, true)
    } else {
        @Assert(false)
    }
}

@Test
func Wave13VectorInvalidGeometryCallsReturnNone(): Unit {
    @Assert(supportedVectorExamplePolygonWithTooFewPointsIsNone(), true)
    @Assert(supportedVectorExampleSelfIntersectingPolygonIsNone(), true)
    @Assert(supportedVectorExampleOutOfViewBoxPolygonIsNone(), true)
    @Assert(supportedVectorExampleNaNPointPolygonIsNone(), true)
    @Assert(supportedVectorExampleInvisibleStrokePolylineIsNone(), true)
    @Assert(supportedVectorExampleInvalidCallsAllReturnNone(), true)
}

@Test
func Wave13VectorViewBoxScalesWithLayoutBounds(): Unit {
    let polygonOption = supportedVectorExamplePolygon()
    @Assert(polygonOption.isSome(), true)
    if (let Some(polygon) <- polygonOption) {
        @Assert(polygon.viewBoxWidth, 160.0)
        @Assert(polygon.viewBoxHeight, 100.0)
        let (centerX, centerY) = supportedVectorExampleLayoutPoint(
            80.0, 50.0, polygon.viewBoxWidth, polygon.viewBoxHeight, 240.0, 150.0)
        @Assert(centerX, 120.0)
        @Assert(centerY, 75.0)
        let (largeX, largeY) = supportedVectorExampleLayoutPoint(
            80.0, 50.0, polygon.viewBoxWidth, polygon.viewBoxHeight, 480.0, 300.0)
        @Assert(largeX, 240.0)
        @Assert(largeY, 150.0)
        @Assert(supportedVectorExamplePolygonHitTest(polygon, 240.0, 150.0, centerX, centerY), true)
        @Assert(supportedVectorExamplePolygonHitTest(polygon, 480.0, 300.0, largeX, largeY), true)
        let (blankX, blankY) = supportedVectorExampleLayoutPoint(
            20.0, 20.0, polygon.viewBoxWidth, polygon.viewBoxHeight, 240.0, 150.0)
        @Assert(blankX, 30.0)
        @Assert(blankY, 30.0)
        @Assert(blankX > 0.0 && blankX < 240.0 && blankY > 0.0 && blankY < 150.0, true)
        @Assert(supportedVectorExamplePolygonHitTest(polygon, 240.0, 150.0, blankX, blankY), false)
        let (largeBlankX, largeBlankY) = supportedVectorExampleLayoutPoint(
            20.0, 20.0, polygon.viewBoxWidth, polygon.viewBoxHeight, 480.0, 300.0)
        @Assert(supportedVectorExamplePolygonHitTest(polygon, 480.0, 300.0,
            largeBlankX, largeBlankY), false)
    } else {
        @Assert(false)
    }
}

@Test
func Wave13VectorPolygonHitTogglesOwnerAndBlankKeepsIt(): Unit {
    let domain = CjguiSharedOperationList(
        ArrayList<CjguiSharedOperationRecord>([
            CjguiSharedOperationRecord(7101, "vector owner", false)
        ]))
    let controller = AdaptiveController(domain)
    let polygonOption = supportedVectorExamplePolygon()
    @Assert(polygonOption.isSome(), true)
    if (let Some(polygon) <- polygonOption) {
        let root = cjguiComposableVertical(9300, "wave13-vector-root",
            CjguiComposableUiStyle(fixedWidth: SUPPORTED_VECTOR_POLYGON_LAYOUT_WIDTH,
                fixedHeight: SUPPORTED_VECTOR_POLYGON_LAYOUT_HEIGHT))
        root.add(cjguiComposableVectorGraphic(9301, "adaptive-vector-beacon", polygon,
            CjguiComposableUiStyle(fixedWidth: SUPPORTED_VECTOR_POLYGON_LAYOUT_WIDTH,
                fixedHeight: SUPPORTED_VECTOR_POLYGON_LAYOUT_HEIGHT),
            interactive: true, actionName: "TOGGLE_RESOURCE", resourceId: 7101))
        let scene = CjguiComposableUiLayoutEngine.layout(root,
            CjguiComposableUiRect(0, 0, SUPPORTED_VECTOR_POLYGON_LAYOUT_WIDTH,
                SUPPORTED_VECTOR_POLYGON_LAYOUT_HEIGHT), 1)
        @Assert(scene.isValid(), true)
        let node = scene.nodeForId(9301)
        @Assert(node.actionName, "TOGGLE_RESOURCE")
        @Assert(node.resourceId, 7101)
        @Assert(node.canReceiveInput(), true)
        let width = Float64(node.bounds.width)
        let height = Float64(node.bounds.height)
        @Assert(width, Float64(SUPPORTED_VECTOR_POLYGON_LAYOUT_WIDTH))
        @Assert(height, Float64(SUPPORTED_VECTOR_POLYGON_LAYOUT_HEIGHT))

        let (centerX, centerY) = supportedVectorExampleLayoutPoint(
            SUPPORTED_VECTOR_POLYGON_CENTER_X, SUPPORTED_VECTOR_POLYGON_CENTER_Y,
            polygon.viewBoxWidth, polygon.viewBoxHeight, width, height)
        let centerHit = supportedVectorExamplePolygonHitTest(polygon, width, height,
            centerX, centerY)
        @Assert(centerHit, true)
        if (centerHit) {
            let result = controller.applyUiEvent(CjguiComposableUiEvent(node, 27, "", 0, 0, 1))
            @Assert(result.didApply, true)
        }
        @Assert(domain.snapshot().recordAt(0).isMarked, true)
        let ownerVersion = domain.version()

        let (blankX, blankY) = supportedVectorExampleLayoutPoint(
            SUPPORTED_VECTOR_BLANK_X, SUPPORTED_VECTOR_BLANK_Y,
            polygon.viewBoxWidth, polygon.viewBoxHeight, width, height)
        @Assert(blankX >= 0.0 && blankX <= width && blankY >= 0.0 && blankY <= height, true)
        let blankHit = supportedVectorExamplePolygonHitTest(polygon, width, height,
            blankX, blankY)
        @Assert(blankHit, false)
        if (blankHit) {
            let _ = controller.applyUiEvent(CjguiComposableUiEvent(node, 27, "", 0, 0, 1))
        }
        @Assert(domain.snapshot().recordAt(0).isMarked, true)
        @Assert(domain.version(), ownerVersion)

        if (centerHit) {
            let result = controller.applyUiEvent(CjguiComposableUiEvent(node, 27, "", 0, 0, 2))
            @Assert(result.didApply, true)
        }
        @Assert(domain.snapshot().recordAt(0).isMarked, false)
    } else {
        @Assert(false)
    }
}