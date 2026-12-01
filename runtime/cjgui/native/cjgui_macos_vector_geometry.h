#pragma once

#import "cjgui_macos_native_private.h"

#import <Foundation/Foundation.h>

enum { CJGUI_INTERNAL_COMPOSABLE_VECTOR_MAX_POINTS = 12 };

enum {
    CJGUI_INTERNAL_VECTOR_LINE = 1,
    CJGUI_INTERNAL_VECTOR_POLYLINE = 2,
    CJGUI_INTERNAL_VECTOR_ELLIPSE = 3,
    CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON = 4,
    CJGUI_INTERNAL_VECTOR_CAP_BUTT = 1,
    CJGUI_INTERNAL_VECTOR_CAP_ROUND = 2,
    CJGUI_INTERNAL_VECTOR_CAP_SQUARE = 3,
    CJGUI_INTERNAL_VECTOR_JOIN_MITER = 1,
    CJGUI_INTERNAL_VECTOR_JOIN_BEVEL = 2,
    CJGUI_INTERNAL_VECTOR_JOIN_ROUND = 3,
};

typedef struct CjguiInternalComposableVectorPoint {
    double x;
    double y;
} CjguiInternalComposableVectorPoint;

typedef struct CjguiInternalComposableVectorGeometry {
    uint32_t kind;
    uint32_t pointCount;
    uint32_t cap;
    uint32_t join;
    double viewBoxWidth;
    double viewBoxHeight;
    double strokeWidth;
    double fillRed, fillGreen, fillBlue, fillAlpha;
    double strokeRed, strokeGreen, strokeBlue, strokeAlpha;
    CjguiInternalComposableVectorPoint center;
    double radiusX;
    double radiusY;
    CjguiInternalComposableVectorPoint points[CJGUI_INTERNAL_COMPOSABLE_VECTOR_MAX_POINTS];
    // Ear clipping is performed once when the copied scene payload changes.
    // Each triplet indexes `points`; a 12-point simple polygon has at most
    // ten triangles, so this remains a fixed 30-byte bound.
    uint8_t triangleIndices[(CJGUI_INTERNAL_COMPOSABLE_VECTOR_MAX_POINTS - 2) * 3];
    uint32_t triangleIndexCount;
} CjguiInternalComposableVectorGeometry;

static const double CjguiComposableVectorEpsilon = 1.0e-9;

static inline double CjguiComposableVectorCross(CjguiInternalComposableVectorPoint a,
                                         CjguiInternalComposableVectorPoint b,
                                         CjguiInternalComposableVectorPoint c) {
    return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
}

static inline BOOL CjguiComposableVectorBetween(double value, double first, double second) {
    return value >= MIN(first, second) && value <= MAX(first, second);
}

// Decode and triangulate a bounded, copied declaration for the native scene.
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiParseComposableVectorGeometry(NSString *payload,
    CjguiInternalComposableVectorGeometry *outGeometry);
