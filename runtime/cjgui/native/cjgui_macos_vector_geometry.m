#import "cjgui_macos_vector_geometry.h"

#include <math.h>
#include <stdlib.h>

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
