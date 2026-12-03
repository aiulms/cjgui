#import "cjgui_macos_vector_geometry.h"

// The vertex payload and the bounded clip chain it embeds are declared by the
// scene-geometry module, which builds on this header.
#import "cjgui_macos_scene_geometry.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>
#import <AppKit/AppKit.h>
#import <simd/simd.h>

static BOOL CjguiComposableVectorFiniteUnit(double value) {
    return isfinite(value) && value >= 0.0 && value <= 1.0;
}

static BOOL CjguiComposableVectorParseDouble(NSString *token, double *outValue) {
    if (!token || !outValue) return NO;
    const char *bytes = token.UTF8String;
    if (!bytes || bytes[0] == '\0') return NO;
    char *end = NULL;
    double value = strtod(bytes, &end);
    if (!end || end == bytes || *end != '\0' || !isfinite(value)) return NO;
    *outValue = value;
    return YES;
}

static BOOL CjguiComposableVectorParseUInt(NSString *token, uint32_t *outValue) {
    double value = 0.0;
    if (!outValue || !CjguiComposableVectorParseDouble(token, &value) || value < 0.0 ||
        value > (double)UINT32_MAX || floor(value) != value) return NO;
    *outValue = (uint32_t)value;
    return YES;
}

static BOOL CjguiComposableVectorSamePoint(CjguiInternalComposableVectorPoint a,
                                           CjguiInternalComposableVectorPoint b) {
    return a.x == b.x && a.y == b.y;
}

static BOOL CjguiComposableVectorPointInViewBox(CjguiInternalComposableVectorPoint point,
                                                CjguiInternalComposableVectorGeometry geometry) {
    return isfinite(point.x) && isfinite(point.y) && point.x >= 0.0 && point.y >= 0.0 &&
        point.x <= geometry.viewBoxWidth && point.y <= geometry.viewBoxHeight;
}

static BOOL CjguiComposableVectorSegmentsIntersect(CjguiInternalComposableVectorPoint a,
                                                   CjguiInternalComposableVectorPoint b,
                                                   CjguiInternalComposableVectorPoint c,
                                                   CjguiInternalComposableVectorPoint d) {
    double abC = CjguiComposableVectorCross(a, b, c);
    double abD = CjguiComposableVectorCross(a, b, d);
    double cdA = CjguiComposableVectorCross(c, d, a);
    double cdB = CjguiComposableVectorCross(c, d, b);
    if (fabs(abC) <= CjguiComposableVectorEpsilon && CjguiComposableVectorBetween(c.x, a.x, b.x) &&
        CjguiComposableVectorBetween(c.y, a.y, b.y)) return YES;
    if (fabs(abD) <= CjguiComposableVectorEpsilon && CjguiComposableVectorBetween(d.x, a.x, b.x) &&
        CjguiComposableVectorBetween(d.y, a.y, b.y)) return YES;
    if (fabs(cdA) <= CjguiComposableVectorEpsilon && CjguiComposableVectorBetween(a.x, c.x, d.x) &&
        CjguiComposableVectorBetween(a.y, c.y, d.y)) return YES;
    if (fabs(cdB) <= CjguiComposableVectorEpsilon && CjguiComposableVectorBetween(b.x, c.x, d.x) &&
        CjguiComposableVectorBetween(b.y, c.y, d.y)) return YES;
    return ((abC > 0.0 && abD < 0.0) || (abC < 0.0 && abD > 0.0)) &&
        ((cdA > 0.0 && cdB < 0.0) || (cdA < 0.0 && cdB > 0.0));
}

static BOOL CjguiComposableVectorPointInTriangle(CjguiInternalComposableVectorPoint point,
                                                 CjguiInternalComposableVectorPoint a,
                                                 CjguiInternalComposableVectorPoint b,
                                                 CjguiInternalComposableVectorPoint c,
                                                 double winding) {
    double first = CjguiComposableVectorCross(a, b, point) * winding;
    double second = CjguiComposableVectorCross(b, c, point) * winding;
    double third = CjguiComposableVectorCross(c, a, point) * winding;
    return first >= -CjguiComposableVectorEpsilon && second >= -CjguiComposableVectorEpsilon &&
        third >= -CjguiComposableVectorEpsilon;
}

static BOOL CjguiComposableVectorTriangulate(CjguiInternalComposableVectorGeometry *geometry) {
    if (!geometry || geometry->kind != CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON ||
        geometry->pointCount < 3 || geometry->pointCount > CJGUI_INTERNAL_COMPOSABLE_VECTOR_MAX_POINTS) return NO;
    double signedArea = 0.0;
    for (uint32_t index = 0; index < geometry->pointCount; index++) {
        uint32_t next = index + 1 == geometry->pointCount ? 0 : index + 1;
        signedArea += geometry->points[index].x * geometry->points[next].y -
            geometry->points[next].x * geometry->points[index].y;
    }
    if (fabs(signedArea) <= CjguiComposableVectorEpsilon) return NO;
    double winding = signedArea > 0.0 ? 1.0 : -1.0;
    uint8_t remaining[CJGUI_INTERNAL_COMPOSABLE_VECTOR_MAX_POINTS] = {0};
    uint32_t remainingCount = geometry->pointCount;
    for (uint32_t index = 0; index < remainingCount; index++) remaining[index] = (uint8_t)index;
    geometry->triangleIndexCount = 0;
    while (remainingCount > 3) {
        BOOL foundEar = NO;
        for (uint32_t position = 0; position < remainingCount; position++) {
            uint32_t before = position == 0 ? remainingCount - 1 : position - 1;
            uint32_t after = position + 1 == remainingCount ? 0 : position + 1;
            uint8_t first = remaining[before];
            uint8_t middle = remaining[position];
            uint8_t last = remaining[after];
            CjguiInternalComposableVectorPoint a = geometry->points[first];
            CjguiInternalComposableVectorPoint b = geometry->points[middle];
            CjguiInternalComposableVectorPoint c = geometry->points[last];
            if (CjguiComposableVectorCross(a, b, c) * winding <= CjguiComposableVectorEpsilon) continue;
            BOOL containsOther = NO;
            for (uint32_t candidate = 0; candidate < remainingCount; candidate++) {
                uint8_t candidateIndex = remaining[candidate];
                if (candidateIndex == first || candidateIndex == middle || candidateIndex == last) continue;
                if (CjguiComposableVectorPointInTriangle(geometry->points[candidateIndex], a, b, c, winding)) {
                    containsOther = YES;
                    break;
                }
            }
            if (containsOther) continue;
            if (geometry->triangleIndexCount + 3 > sizeof(geometry->triangleIndices)) return NO;
            geometry->triangleIndices[geometry->triangleIndexCount++] = first;
            geometry->triangleIndices[geometry->triangleIndexCount++] = middle;
            geometry->triangleIndices[geometry->triangleIndexCount++] = last;
            for (uint32_t shift = position; shift + 1 < remainingCount; shift++) remaining[shift] = remaining[shift + 1];
            remainingCount -= 1;
            foundEar = YES;
            break;
        }
        if (!foundEar) return NO;
    }
    if (geometry->triangleIndexCount + 3 > sizeof(geometry->triangleIndices)) return NO;
    geometry->triangleIndices[geometry->triangleIndexCount++] = remaining[0];
    geometry->triangleIndices[geometry->triangleIndexCount++] = remaining[1];
    geometry->triangleIndices[geometry->triangleIndexCount++] = remaining[2];
    return YES;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiParseComposableVectorGeometry(NSString *payload,
                                               CjguiInternalComposableVectorGeometry *outGeometry) {
    if (!payload || !outGeometry) return NO;
    NSArray<NSString *> *parts = [payload componentsSeparatedByString:@";"];
    if (parts.count < 20 || ![parts[0] isEqualToString:@"cg1"]) return NO;
    CjguiInternalComposableVectorGeometry geometry = {0};
    if (!CjguiComposableVectorParseUInt(parts[1], &geometry.kind) ||
        !CjguiComposableVectorParseDouble(parts[2], &geometry.viewBoxWidth) ||
        !CjguiComposableVectorParseDouble(parts[3], &geometry.viewBoxHeight) ||
        !CjguiComposableVectorParseDouble(parts[4], &geometry.strokeWidth) ||
        !CjguiComposableVectorParseUInt(parts[5], &geometry.cap) ||
        !CjguiComposableVectorParseUInt(parts[6], &geometry.join) ||
        !CjguiComposableVectorParseDouble(parts[7], &geometry.fillRed) ||
        !CjguiComposableVectorParseDouble(parts[8], &geometry.fillGreen) ||
        !CjguiComposableVectorParseDouble(parts[9], &geometry.fillBlue) ||
        !CjguiComposableVectorParseDouble(parts[10], &geometry.fillAlpha) ||
        !CjguiComposableVectorParseDouble(parts[11], &geometry.strokeRed) ||
        !CjguiComposableVectorParseDouble(parts[12], &geometry.strokeGreen) ||
        !CjguiComposableVectorParseDouble(parts[13], &geometry.strokeBlue) ||
        !CjguiComposableVectorParseDouble(parts[14], &geometry.strokeAlpha) ||
        !CjguiComposableVectorParseDouble(parts[15], &geometry.center.x) ||
        !CjguiComposableVectorParseDouble(parts[16], &geometry.center.y) ||
        !CjguiComposableVectorParseDouble(parts[17], &geometry.radiusX) ||
        !CjguiComposableVectorParseDouble(parts[18], &geometry.radiusY) ||
        !CjguiComposableVectorParseUInt(parts[19], &geometry.pointCount)) return NO;
    if (geometry.kind < CJGUI_INTERNAL_VECTOR_LINE || geometry.kind > CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON ||
        geometry.viewBoxWidth <= 0.0 || geometry.viewBoxHeight <= 0.0 || geometry.strokeWidth < 0.0 ||
        geometry.cap < CJGUI_INTERNAL_VECTOR_CAP_BUTT || geometry.cap > CJGUI_INTERNAL_VECTOR_CAP_SQUARE ||
        geometry.join < CJGUI_INTERNAL_VECTOR_JOIN_MITER || geometry.join > CJGUI_INTERNAL_VECTOR_JOIN_ROUND ||
        !CjguiComposableVectorFiniteUnit(geometry.fillRed) || !CjguiComposableVectorFiniteUnit(geometry.fillGreen) ||
        !CjguiComposableVectorFiniteUnit(geometry.fillBlue) || !CjguiComposableVectorFiniteUnit(geometry.fillAlpha) ||
        !CjguiComposableVectorFiniteUnit(geometry.strokeRed) || !CjguiComposableVectorFiniteUnit(geometry.strokeGreen) ||
        !CjguiComposableVectorFiniteUnit(geometry.strokeBlue) || !CjguiComposableVectorFiniteUnit(geometry.strokeAlpha)) return NO;
    if (geometry.pointCount > CJGUI_INTERNAL_COMPOSABLE_VECTOR_MAX_POINTS ||
        parts.count != 20 + geometry.pointCount * 2) return NO;
    for (uint32_t index = 0; index < geometry.pointCount; index++) {
        if (!CjguiComposableVectorParseDouble(parts[20 + index * 2], &geometry.points[index].x) ||
            !CjguiComposableVectorParseDouble(parts[21 + index * 2], &geometry.points[index].y) ||
            !CjguiComposableVectorPointInViewBox(geometry.points[index], geometry)) return NO;
        if (index > 0 && CjguiComposableVectorSamePoint(geometry.points[index - 1], geometry.points[index])) return NO;
    }
    BOOL fillVisible = geometry.fillAlpha > 0.0;
    BOOL strokeVisible = geometry.strokeAlpha > 0.0;
    if ((strokeVisible && geometry.strokeWidth <= 0.0) || (!fillVisible && !strokeVisible)) return NO;
    if (geometry.kind == CJGUI_INTERNAL_VECTOR_ELLIPSE) {
        if (geometry.pointCount != 1 || !CjguiComposableVectorPointInViewBox(geometry.center, geometry) ||
            geometry.radiusX <= 0.0 || geometry.radiusY <= 0.0 || geometry.center.x - geometry.radiusX < 0.0 ||
            geometry.center.y - geometry.radiusY < 0.0 || geometry.center.x + geometry.radiusX > geometry.viewBoxWidth ||
            geometry.center.y + geometry.radiusY > geometry.viewBoxHeight) return NO;
    } else {
        uint32_t minimum = geometry.kind == CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON ? 3u : 2u;
        if (geometry.pointCount < minimum || (geometry.kind == CJGUI_INTERNAL_VECTOR_LINE && geometry.pointCount != 2)) return NO;
        if ((geometry.kind == CJGUI_INTERNAL_VECTOR_LINE || geometry.kind == CJGUI_INTERNAL_VECTOR_POLYLINE) &&
            !strokeVisible) return NO;
        if (geometry.kind == CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON) {
            if (CjguiComposableVectorSamePoint(geometry.points[0], geometry.points[geometry.pointCount - 1])) return NO;
            for (uint32_t index = 0; index < geometry.pointCount; index++) {
                uint32_t next = index + 1 == geometry.pointCount ? 0 : index + 1;
                for (uint32_t other = index + 1; other < geometry.pointCount; other++) {
                    if (other == index + 1 || (index == 0 && other == geometry.pointCount - 1)) continue;
                    uint32_t nextOther = other + 1 == geometry.pointCount ? 0 : other + 1;
                    if (CjguiComposableVectorSegmentsIntersect(geometry.points[index], geometry.points[next],
                                                               geometry.points[other], geometry.points[nextOther])) return NO;
                }
            }
            if (!CjguiComposableVectorTriangulate(&geometry)) return NO;
        }
    }
    *outGeometry = geometry;
    return YES;
}


enum { CJGUI_INTERNAL_COMPOSABLE_VECTOR_ELLIPSE_SEGMENTS = 32 };

enum { CjguiPreparedVectorPaintFill = 1, CjguiPreparedVectorPaintStroke = 2 };

typedef struct CjguiInternalPreparedVectorTriangle {
    CjguiInternalComposableVectorPoint first;
    CjguiInternalComposableVectorPoint second;
    CjguiInternalComposableVectorPoint third;
    uint8_t paint;
} CjguiInternalPreparedVectorTriangle;

// Local vector topology is immutable between geometry changes. Store only a
// point and paint selector in the resident GPU buffer; layout, clip and paint
// values stay in a small per-draw uniform so a local paint/layout update does
// not rewrite every expanded triangle vertex.
typedef struct CJGuiInternalMetalVectorVertex {
    vector_float2 localPoint;
    uint32_t paint;
    uint32_t padding;
} CJGuiInternalMetalVectorVertex;

@interface CJGuiInternalVectorAsset ()
@property(nonatomic, readonly) CjguiInternalComposableVectorGeometry geometry;
@property(nonatomic, readonly, copy) NSData *triangles;
- (instancetype)initWithGeometry:(CjguiInternalComposableVectorGeometry)geometry
    triangles:(NSData *)triangles vertexBuffer:(id<MTLBuffer>)vertexBuffer
    vertexCount:(NSUInteger)vertexCount;
@end

@implementation CJGuiInternalVectorAsset
- (instancetype)initWithGeometry:(CjguiInternalComposableVectorGeometry)geometry
    triangles:(NSData *)triangles vertexBuffer:(id<MTLBuffer>)vertexBuffer
    vertexCount:(NSUInteger)vertexCount {
    self = [super init];
    if (self) {
        _geometry = geometry;
        _triangles = [triangles copy];
        _vertexBuffer = vertexBuffer;
        _vertexCount = vertexCount;
    }
    return self;
}
- (NSUInteger)triangleByteCount { return _triangles.length; }
- (NSUInteger)vertexByteCount { return _vertexBuffer.length; }
@end

static void CjguiAppendPreparedVectorTriangle(NSMutableData *triangles,
                                              CjguiInternalComposableVectorPoint first,
                                              CjguiInternalComposableVectorPoint second,
                                              CjguiInternalComposableVectorPoint third,
                                              uint8_t paint) {
    if (!triangles) return;
    CjguiInternalPreparedVectorTriangle triangle = { first, second, third, paint };
    [triangles appendBytes:&triangle length:sizeof(triangle)];
}

static void CjguiAppendPreparedVectorQuad(NSMutableData *triangles,
                                          CjguiInternalComposableVectorPoint first,
                                          CjguiInternalComposableVectorPoint second,
                                          CjguiInternalComposableVectorPoint third,
                                          CjguiInternalComposableVectorPoint fourth,
                                          uint8_t paint) {
    CjguiAppendPreparedVectorTriangle(triangles, first, second, third, paint);
    CjguiAppendPreparedVectorTriangle(triangles, third, second, fourth, paint);
}

static void CjguiAppendPreparedVectorStrokeSegment(NSMutableData *triangles,
                                                    CjguiInternalComposableVectorPoint start,
                                                    CjguiInternalComposableVectorPoint end,
                                                    double halfWidth) {
    CjguiInternalComposableVectorPoint direction = {0};
    if (halfWidth <= 0.0 || !CjguiComposableVectorUnitDirection(start, end, &direction)) return;
    CjguiInternalComposableVectorPoint normal = CjguiComposableVectorPoint(-direction.y * halfWidth,
                                                                             direction.x * halfWidth);
    CjguiAppendPreparedVectorQuad(triangles, CjguiComposableVectorAdd(start, normal),
                                  CjguiComposableVectorSubtract(start, normal),
                                  CjguiComposableVectorAdd(end, normal),
                                  CjguiComposableVectorSubtract(end, normal), CjguiPreparedVectorPaintStroke);
}

static void CjguiAppendPreparedVectorJoin(NSMutableData *triangles,
                                          CjguiInternalComposableVectorGeometry geometry,
                                          CjguiInternalComposableVectorPoint previous,
                                          CjguiInternalComposableVectorPoint current,
                                          CjguiInternalComposableVectorPoint next,
                                          double halfWidth) {
    CjguiInternalComposableVectorPoint beforeDirection = {0}, afterDirection = {0};
    if (halfWidth <= 0.0 || !CjguiComposableVectorUnitDirection(previous, current, &beforeDirection) ||
        !CjguiComposableVectorUnitDirection(current, next, &afterDirection)) return;
    double turn = beforeDirection.x * afterDirection.y - beforeDirection.y * afterDirection.x;
    if (fabs(turn) <= CjguiComposableVectorEpsilon) return;
    CjguiInternalComposableVectorPoint beforeNormal = CjguiComposableVectorPoint(-beforeDirection.y * halfWidth,
                                                                                   beforeDirection.x * halfWidth);
    CjguiInternalComposableVectorPoint afterNormal = CjguiComposableVectorPoint(-afterDirection.y * halfWidth,
                                                                                  afterDirection.x * halfWidth);
    CjguiInternalComposableVectorPoint outerBefore = turn > 0.0
        ? CjguiComposableVectorSubtract(current, beforeNormal) : CjguiComposableVectorAdd(current, beforeNormal);
    CjguiInternalComposableVectorPoint outerAfter = turn > 0.0
        ? CjguiComposableVectorSubtract(current, afterNormal) : CjguiComposableVectorAdd(current, afterNormal);
    if (geometry.join == CJGUI_INTERNAL_VECTOR_JOIN_ROUND) {
        double startAngle = atan2(outerBefore.y - current.y, outerBefore.x - current.x);
        double endAngle = atan2(outerAfter.y - current.y, outerAfter.x - current.x);
        double delta = endAngle - startAngle;
        if (turn > 0.0) while (delta < 0.0) delta += 2.0 * M_PI;
        else while (delta > 0.0) delta -= 2.0 * M_PI;
        uint32_t segments = (uint32_t)MIN(8.0, MAX(1.0, ceil(fabs(delta) / (M_PI / 6.0))));
        CjguiInternalComposableVectorPoint previousArc = outerBefore;
        for (uint32_t index = 1; index <= segments; index++) {
            double angle = startAngle + delta * (double)index / (double)segments;
            CjguiInternalComposableVectorPoint currentArc = CjguiComposableVectorPoint(
                current.x + cos(angle) * halfWidth, current.y + sin(angle) * halfWidth);
            CjguiAppendPreparedVectorTriangle(triangles, current, previousArc, currentArc, CjguiPreparedVectorPaintStroke);
            previousArc = currentArc;
        }
        return;
    }
    if (geometry.join == CJGUI_INTERNAL_VECTOR_JOIN_MITER) {
        CjguiInternalComposableVectorPoint miter = {0};
        if (CjguiComposableVectorLineIntersection(outerBefore, beforeDirection, outerAfter, afterDirection, &miter) &&
            CjguiComposableVectorLength(CjguiComposableVectorSubtract(miter, current)) <= halfWidth * CjguiComposableVectorMiterLimit) {
            CjguiAppendPreparedVectorTriangle(triangles, outerBefore, miter, outerAfter, CjguiPreparedVectorPaintStroke);
            return;
        }
    }
    CjguiAppendPreparedVectorTriangle(triangles, current, outerBefore, outerAfter, CjguiPreparedVectorPaintStroke);
}

static void CjguiAppendPreparedVectorCap(NSMutableData *triangles,
                                         CjguiInternalComposableVectorGeometry geometry,
                                         CjguiInternalComposableVectorPoint center,
                                         CjguiInternalComposableVectorPoint direction,
                                         BOOL startCap, double halfWidth) {
    if (halfWidth <= 0.0 || geometry.cap == CJGUI_INTERNAL_VECTOR_CAP_BUTT) return;
    CjguiInternalComposableVectorPoint outward = startCap ? CjguiComposableVectorScale(direction, -1.0) : direction;
    if (geometry.cap == CJGUI_INTERNAL_VECTOR_CAP_SQUARE) {
        CjguiAppendPreparedVectorStrokeSegment(triangles,
            CjguiComposableVectorAdd(center, CjguiComposableVectorScale(outward, halfWidth)), center, halfWidth);
        return;
    }
    double base = atan2(outward.y, outward.x);
    CjguiInternalComposableVectorPoint prior = CjguiComposableVectorPoint(
        center.x + cos(base - M_PI / 2.0) * halfWidth, center.y + sin(base - M_PI / 2.0) * halfWidth);
    for (uint32_t index = 1; index <= 8; index++) {
        double angle = base - M_PI / 2.0 + M_PI * (double)index / 8.0;
        CjguiInternalComposableVectorPoint next = CjguiComposableVectorPoint(
            center.x + cos(angle) * halfWidth, center.y + sin(angle) * halfWidth);
        CjguiAppendPreparedVectorTriangle(triangles, center, prior, next, CjguiPreparedVectorPaintStroke);
        prior = next;
    }
}

static void CjguiAppendPreparedVectorOpenStroke(NSMutableData *triangles,
                                                CjguiInternalComposableVectorGeometry geometry) {
    if (geometry.pointCount < 2 || geometry.strokeWidth <= 0.0) return;
    double halfWidth = geometry.strokeWidth / 2.0;
    for (uint32_t index = 0; index + 1 < geometry.pointCount; index++)
        CjguiAppendPreparedVectorStrokeSegment(triangles, geometry.points[index], geometry.points[index + 1], halfWidth);
    for (uint32_t index = 1; index + 1 < geometry.pointCount; index++)
        CjguiAppendPreparedVectorJoin(triangles, geometry, geometry.points[index - 1], geometry.points[index], geometry.points[index + 1], halfWidth);
    CjguiInternalComposableVectorPoint firstDirection = {0}, lastDirection = {0};
    if (CjguiComposableVectorUnitDirection(geometry.points[0], geometry.points[1], &firstDirection))
        CjguiAppendPreparedVectorCap(triangles, geometry, geometry.points[0], firstDirection, YES, halfWidth);
    if (CjguiComposableVectorUnitDirection(geometry.points[geometry.pointCount - 2], geometry.points[geometry.pointCount - 1], &lastDirection))
        CjguiAppendPreparedVectorCap(triangles, geometry, geometry.points[geometry.pointCount - 1], lastDirection, NO, halfWidth);
}

static void CjguiAppendPreparedVectorClosedStroke(NSMutableData *triangles,
                                                  CjguiInternalComposableVectorGeometry geometry,
                                                  const CjguiInternalComposableVectorPoint *points,
                                                  uint32_t pointCount) {
    if (!points || pointCount < 3 || geometry.strokeWidth <= 0.0) return;
    double halfWidth = geometry.strokeWidth / 2.0;
    for (uint32_t index = 0; index < pointCount; index++) {
        uint32_t next = index + 1 == pointCount ? 0 : index + 1;
        CjguiAppendPreparedVectorStrokeSegment(triangles, points[index], points[next], halfWidth);
    }
    for (uint32_t index = 0; index < pointCount; index++) {
        uint32_t previous = index == 0 ? pointCount - 1 : index - 1;
        uint32_t next = index + 1 == pointCount ? 0 : index + 1;
        CjguiAppendPreparedVectorJoin(triangles, geometry, points[previous], points[index], points[next], halfWidth);
    }
}

static BOOL CjguiComposableVectorPreparationGeometryEquals(CjguiInternalComposableVectorGeometry first,
                                                            CjguiInternalComposableVectorGeometry second) {
    if (first.kind != second.kind || first.pointCount != second.pointCount || first.cap != second.cap || first.join != second.join ||
        first.viewBoxWidth != second.viewBoxWidth || first.viewBoxHeight != second.viewBoxHeight ||
        first.strokeWidth != second.strokeWidth || first.center.x != second.center.x || first.center.y != second.center.y ||
        first.radiusX != second.radiusX || first.radiusY != second.radiusY ||
        first.triangleIndexCount != second.triangleIndexCount) return NO;
    return memcmp(first.points, second.points, sizeof(CjguiInternalComposableVectorPoint) * first.pointCount) == 0 &&
        memcmp(first.triangleIndices, second.triangleIndices, first.triangleIndexCount) == 0;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableVectorAssetMatchesGeometry(
    CJGuiInternalVectorAsset *asset, CjguiInternalComposableVectorGeometry geometry) {
    return asset && CjguiComposableVectorPreparationGeometryEquals(asset.geometry, geometry);
}

CJGUI_MACOS_NATIVE_PRIVATE CJGuiInternalVectorAsset *CjguiPrepareComposableVectorAsset(
    CjguiInternalComposableVectorGeometry geometry) {
    NSMutableData *triangles = [NSMutableData data];
    if (!triangles) return nil;
    if (geometry.kind == CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON) {
        for (uint32_t index = 0; index + 2 < geometry.triangleIndexCount; index += 3) {
            uint8_t first = geometry.triangleIndices[index], second = geometry.triangleIndices[index + 1], third = geometry.triangleIndices[index + 2];
            if (first < geometry.pointCount && second < geometry.pointCount && third < geometry.pointCount)
                CjguiAppendPreparedVectorTriangle(triangles, geometry.points[first], geometry.points[second], geometry.points[third], CjguiPreparedVectorPaintFill);
        }
    } else if (geometry.kind == CJGUI_INTERNAL_VECTOR_ELLIPSE) {
        CjguiInternalComposableVectorPoint ring[CJGUI_INTERNAL_COMPOSABLE_VECTOR_ELLIPSE_SEGMENTS] = {0};
        for (uint32_t index = 0; index < CJGUI_INTERNAL_COMPOSABLE_VECTOR_ELLIPSE_SEGMENTS; index++) {
            double angle = 2.0 * M_PI * (double)index / (double)CJGUI_INTERNAL_COMPOSABLE_VECTOR_ELLIPSE_SEGMENTS;
            ring[index] = CjguiComposableVectorPoint(geometry.center.x + cos(angle) * geometry.radiusX,
                                                      geometry.center.y + sin(angle) * geometry.radiusY);
        }
        for (uint32_t index = 0; index < CJGUI_INTERNAL_COMPOSABLE_VECTOR_ELLIPSE_SEGMENTS; index++) {
            uint32_t next = index + 1 == CJGUI_INTERNAL_COMPOSABLE_VECTOR_ELLIPSE_SEGMENTS ? 0 : index + 1;
            CjguiAppendPreparedVectorTriangle(triangles, geometry.center, ring[index], ring[next], CjguiPreparedVectorPaintFill);
        }
        CjguiAppendPreparedVectorClosedStroke(triangles, geometry, ring, CJGUI_INTERNAL_COMPOSABLE_VECTOR_ELLIPSE_SEGMENTS);
    }
    if (geometry.kind == CJGUI_INTERNAL_VECTOR_LINE || geometry.kind == CJGUI_INTERNAL_VECTOR_POLYLINE)
        CjguiAppendPreparedVectorOpenStroke(triangles, geometry);
    else if (geometry.kind == CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON)
        CjguiAppendPreparedVectorClosedStroke(triangles, geometry, geometry.points, geometry.pointCount);
    return [[CJGuiInternalVectorAsset alloc] initWithGeometry:geometry triangles:triangles
        vertexBuffer:nil vertexCount:0];
}

CJGUI_MACOS_NATIVE_PRIVATE CJGuiInternalVectorAsset *CjguiUploadComposableVectorAsset(
    CJGuiInternalVectorAsset *asset, id<MTLDevice> device) {
    if (!asset || !device) return nil;
    NSData *prepared = asset.triangles;
    if (!prepared || prepared.length % sizeof(CjguiInternalPreparedVectorTriangle) != 0) return nil;
    NSUInteger triangleCount = prepared.length / sizeof(CjguiInternalPreparedVectorTriangle);
    if (triangleCount == 0 || triangleCount > NSUIntegerMax / 3u) return nil;
    NSUInteger vertexCount = triangleCount * 3u;
    if (vertexCount > NSUIntegerMax / sizeof(CJGuiInternalMetalVectorVertex)) return nil;
    NSUInteger byteCount = vertexCount * sizeof(CJGuiInternalMetalVectorVertex);
    // Every currently supported geometry is bounded to twelve logical points
    // and 32 ellipse segments. Keep the native allocation cap explicit even
    // if future parser limits drift; the 1,024-node scene limit then bounds a
    // whole accepted scene to at most 16 MiB of resident vector buffers.
    if (byteCount == 0 || byteCount > 16u * 1024u) return nil;
    if (asset.vertexBuffer && asset.vertexCount == vertexCount && asset.vertexByteCount == byteCount) return asset;
    NSMutableData *vertices = [NSMutableData dataWithLength:byteCount];
    if (!vertices) return nil;
    const CjguiInternalPreparedVectorTriangle *triangles = prepared.bytes;
    CJGuiInternalMetalVectorVertex *target = vertices.mutableBytes;
    for (NSUInteger index = 0; index < triangleCount; index++) {
        const CjguiInternalPreparedVectorTriangle triangle = triangles[index];
        const NSUInteger base = index * 3u;
        target[base] = (CJGuiInternalMetalVectorVertex){
            { (float)triangle.first.x, (float)triangle.first.y }, triangle.paint, 0 };
        target[base + 1u] = (CJGuiInternalMetalVectorVertex){
            { (float)triangle.second.x, (float)triangle.second.y }, triangle.paint, 0 };
        target[base + 2u] = (CJGuiInternalMetalVectorVertex){
            { (float)triangle.third.x, (float)triangle.third.y }, triangle.paint, 0 };
    }
    id<MTLBuffer> buffer = [device newBufferWithBytes:vertices.bytes length:byteCount
                                                         options:MTLResourceStorageModeShared];
    if (!buffer) return nil;
    return [[CJGuiInternalVectorAsset alloc] initWithGeometry:asset.geometry triangles:prepared
        vertexBuffer:buffer vertexCount:vertexCount];
}

CJGUI_MACOS_NATIVE_PRIVATE vector_float4 CjguiMetalColorFromNSColor(NSColor *color) {
    NSColor *srgb = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    if (!srgb) return (vector_float4){ 0, 0, 0, 0 };
    return (vector_float4){ (float)srgb.redComponent, (float)srgb.greenComponent,
                             (float)srgb.blueComponent, (float)srgb.alphaComponent };
}

// Metal vertex submission for composable vector declarations. Bodies are
CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorTriangle(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                           CjguiInternalRendererComposableNode value,
                                           CjguiInternalComposableVectorGeometry geometry,
                                           CjguiInternalComposableVectorPoint first,
                                           CjguiInternalComposableVectorPoint second,
                                           CjguiInternalComposableVectorPoint third,
                                           vector_float4 fill) {
    if (!batch || fill.w <= 0.0 || geometry.viewBoxWidth <= 0.0 || geometry.viewBoxHeight <= 0.0 ||
        pointWidth <= 0.0 || pointHeight <= 0.0) return;
    CjguiInternalComposableVectorPoint local[3] = { first, second, third };
    CJGuiInternalMetalVertex vertices[3] = {0};
    for (uint32_t index = 0; index < 3; index++) {
        double sceneX = (double)value.x + local[index].x * (double)value.width / geometry.viewBoxWidth;
        double sceneY = (double)value.y + local[index].y * (double)value.height / geometry.viewBoxHeight;
        vertices[index].position = (vector_float2){ -1.0f + (float)(2.0 * sceneX / pointWidth),
            1.0f - (float)(2.0 * sceneY / pointHeight) };
        vertices[index].scenePoint = (vector_float2){ (float)sceneX, (float)sceneY };
        vertices[index].localPoint = (vector_float2){ (float)(sceneX - (double)value.x),
            (float)(sceneY - (double)value.y) };
        vertices[index].size = (vector_float2){ (float)value.width, (float)value.height };
        CjguiPopulateMetalClipChain(vertices[index].clips, &vertices[index].clipRadii, &vertices[index].clipCount, value);
        vertices[index].cornerRadius = 0.0f;
        vertices[index].borderWidth = 0.0f;
        vertices[index].isVectorShape = 1.0f;
        vertices[index].vectorPadding = 0.0f;
        vertices[index].fill = fill;
        vertices[index].border = (vector_float4){ 0, 0, 0, 0 };
    }
    [batch appendBytes:vertices length:sizeof(vertices)];
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorQuad(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                       CjguiInternalRendererComposableNode value,
                                       CjguiInternalComposableVectorGeometry geometry,
                                       CjguiInternalComposableVectorPoint first,
                                       CjguiInternalComposableVectorPoint second,
                                       CjguiInternalComposableVectorPoint third,
                                       CjguiInternalComposableVectorPoint fourth,
                                       vector_float4 fill) {
    CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry, first, second, third, fill);
    CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry, second, fourth, third, fill);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorStrokeSegment(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                                CjguiInternalRendererComposableNode value,
                                                CjguiInternalComposableVectorGeometry geometry,
                                                CjguiInternalComposableVectorPoint start,
                                                CjguiInternalComposableVectorPoint end,
                                                double halfWidth, vector_float4 stroke) {
    CjguiInternalComposableVectorPoint direction = {0};
    if (stroke.w <= 0.0 || halfWidth <= 0.0 ||
        !CjguiComposableVectorUnitDirection(start, end, &direction)) return;
    CjguiInternalComposableVectorPoint normal = CjguiComposableVectorPoint(-direction.y * halfWidth,
                                                                             direction.x * halfWidth);
    CjguiAppendMetalVectorQuad(batch, pointWidth, pointHeight, value, geometry,
        CjguiComposableVectorAdd(start, normal), CjguiComposableVectorSubtract(start, normal),
        CjguiComposableVectorAdd(end, normal), CjguiComposableVectorSubtract(end, normal), stroke);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorJoin(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                      CjguiInternalRendererComposableNode value,
                                      CjguiInternalComposableVectorGeometry geometry,
                                      CjguiInternalComposableVectorPoint previous,
                                      CjguiInternalComposableVectorPoint current,
                                      CjguiInternalComposableVectorPoint next,
                                      double halfWidth, vector_float4 stroke) {
    CjguiInternalComposableVectorPoint beforeDirection = {0};
    CjguiInternalComposableVectorPoint afterDirection = {0};
    if (stroke.w <= 0.0 || halfWidth <= 0.0 ||
        !CjguiComposableVectorUnitDirection(previous, current, &beforeDirection) ||
        !CjguiComposableVectorUnitDirection(current, next, &afterDirection)) return;
    double turn = beforeDirection.x * afterDirection.y - beforeDirection.y * afterDirection.x;
    if (fabs(turn) <= CjguiComposableVectorEpsilon) return;
    CjguiInternalComposableVectorPoint beforeNormal = CjguiComposableVectorPoint(-beforeDirection.y * halfWidth,
                                                                                   beforeDirection.x * halfWidth);
    CjguiInternalComposableVectorPoint afterNormal = CjguiComposableVectorPoint(-afterDirection.y * halfWidth,
                                                                                  afterDirection.x * halfWidth);
    CjguiInternalComposableVectorPoint outerBefore = turn > 0.0
        ? CjguiComposableVectorSubtract(current, beforeNormal) : CjguiComposableVectorAdd(current, beforeNormal);
    CjguiInternalComposableVectorPoint outerAfter = turn > 0.0
        ? CjguiComposableVectorSubtract(current, afterNormal) : CjguiComposableVectorAdd(current, afterNormal);
    if (geometry.join == CJGUI_INTERNAL_VECTOR_JOIN_ROUND) {
        double startAngle = atan2(outerBefore.y - current.y, outerBefore.x - current.x);
        double endAngle = atan2(outerAfter.y - current.y, outerAfter.x - current.x);
        double delta = endAngle - startAngle;
        if (turn > 0.0) {
            while (delta < 0.0) delta += 2.0 * M_PI;
        } else {
            while (delta > 0.0) delta -= 2.0 * M_PI;
        }
        uint32_t segments = (uint32_t)MIN(8.0, MAX(1.0, ceil(fabs(delta) / (M_PI / 6.0))));
        CjguiInternalComposableVectorPoint previousArc = outerBefore;
        for (uint32_t index = 1; index <= segments; index++) {
            double angle = startAngle + delta * (double)index / (double)segments;
            CjguiInternalComposableVectorPoint currentArc = CjguiComposableVectorPoint(
                current.x + cos(angle) * halfWidth, current.y + sin(angle) * halfWidth);
            CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry,
                                            current, previousArc, currentArc, stroke);
            previousArc = currentArc;
        }
        return;
    }
    if (geometry.join == CJGUI_INTERNAL_VECTOR_JOIN_MITER) {
        CjguiInternalComposableVectorPoint miter = {0};
        if (CjguiComposableVectorLineIntersection(outerBefore, beforeDirection, outerAfter, afterDirection, &miter) &&
            CjguiComposableVectorLength(CjguiComposableVectorSubtract(miter, current)) <=
                halfWidth * CjguiComposableVectorMiterLimit) {
            CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry,
                                            outerBefore, miter, outerAfter, stroke);
            return;
        }
    }
    CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry,
                                    current, outerBefore, outerAfter, stroke);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorCap(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                     CjguiInternalRendererComposableNode value,
                                     CjguiInternalComposableVectorGeometry geometry,
                                     CjguiInternalComposableVectorPoint center,
                                     CjguiInternalComposableVectorPoint direction,
                                     BOOL startCap, double halfWidth, vector_float4 stroke) {
    if (stroke.w <= 0.0 || halfWidth <= 0.0 || geometry.cap == CJGUI_INTERNAL_VECTOR_CAP_BUTT) return;
    CjguiInternalComposableVectorPoint outward = startCap ? CjguiComposableVectorScale(direction, -1.0) : direction;
    if (geometry.cap == CJGUI_INTERNAL_VECTOR_CAP_SQUARE) {
        CjguiAppendMetalVectorStrokeSegment(batch, pointWidth, pointHeight, value, geometry,
            CjguiComposableVectorAdd(center, CjguiComposableVectorScale(outward, halfWidth)), center, halfWidth, stroke);
        return;
    }
    double base = atan2(outward.y, outward.x);
    CjguiInternalComposableVectorPoint prior = CjguiComposableVectorPoint(
        center.x + cos(base - M_PI / 2.0) * halfWidth, center.y + sin(base - M_PI / 2.0) * halfWidth);
    for (uint32_t index = 1; index <= 8; index++) {
        double angle = base - M_PI / 2.0 + M_PI * (double)index / 8.0;
        CjguiInternalComposableVectorPoint next = CjguiComposableVectorPoint(
            center.x + cos(angle) * halfWidth, center.y + sin(angle) * halfWidth);
        CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry, center, prior, next, stroke);
        prior = next;
    }
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorOpenStroke(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                             CjguiInternalRendererComposableNode value,
                                             CjguiInternalComposableVectorGeometry geometry,
                                             vector_float4 stroke) {
    if (geometry.pointCount < 2 || stroke.w <= 0.0 || geometry.strokeWidth <= 0.0) return;
    double halfWidth = geometry.strokeWidth / 2.0;
    for (uint32_t index = 0; index + 1 < geometry.pointCount; index++) {
        CjguiAppendMetalVectorStrokeSegment(batch, pointWidth, pointHeight, value, geometry,
            geometry.points[index], geometry.points[index + 1], halfWidth, stroke);
    }
    for (uint32_t index = 1; index + 1 < geometry.pointCount; index++) {
        CjguiAppendMetalVectorJoin(batch, pointWidth, pointHeight, value, geometry,
            geometry.points[index - 1], geometry.points[index], geometry.points[index + 1], halfWidth, stroke);
    }
    CjguiInternalComposableVectorPoint firstDirection = {0};
    CjguiInternalComposableVectorPoint lastDirection = {0};
    if (CjguiComposableVectorUnitDirection(geometry.points[0], geometry.points[1], &firstDirection)) {
        CjguiAppendMetalVectorCap(batch, pointWidth, pointHeight, value, geometry,
            geometry.points[0], firstDirection, YES, halfWidth, stroke);
    }
    if (CjguiComposableVectorUnitDirection(geometry.points[geometry.pointCount - 2],
                                           geometry.points[geometry.pointCount - 1], &lastDirection)) {
        CjguiAppendMetalVectorCap(batch, pointWidth, pointHeight, value, geometry,
            geometry.points[geometry.pointCount - 1], lastDirection, NO, halfWidth, stroke);
    }
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorClosedStroke(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                               CjguiInternalRendererComposableNode value,
                                               CjguiInternalComposableVectorGeometry geometry,
                                               const CjguiInternalComposableVectorPoint *points,
                                               uint32_t pointCount, vector_float4 stroke) {
    if (!points || pointCount < 3 || stroke.w <= 0.0 || geometry.strokeWidth <= 0.0) return;
    double halfWidth = geometry.strokeWidth / 2.0;
    for (uint32_t index = 0; index < pointCount; index++) {
        uint32_t next = index + 1 == pointCount ? 0 : index + 1;
        CjguiAppendMetalVectorStrokeSegment(batch, pointWidth, pointHeight, value, geometry,
            points[index], points[next], halfWidth, stroke);
    }
    for (uint32_t index = 0; index < pointCount; index++) {
        uint32_t previous = index == 0 ? pointCount - 1 : index - 1;
        uint32_t next = index + 1 == pointCount ? 0 : index + 1;
        CjguiAppendMetalVectorJoin(batch, pointWidth, pointHeight, value, geometry,
            points[previous], points[index], points[next], halfWidth, stroke);
    }
}
