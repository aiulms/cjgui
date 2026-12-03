#pragma once

#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <simd/simd.h>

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

// The bounded clip chain carried by one Metal vertex or one per-draw uniform.
// It lives with the vector payload because both layouts embed it, and the
// scene vertex/scene-uniform modules build on this header.
enum { CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY = 4 };

static const double CjguiComposableVectorEpsilon = 1.0e-9;
static const double CjguiComposableVectorMiterLimit = 4.0;

static inline double CjguiComposableVectorCross(CjguiInternalComposableVectorPoint a,
                                         CjguiInternalComposableVectorPoint b,
                                         CjguiInternalComposableVectorPoint c) {
    return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
}

static inline BOOL CjguiComposableVectorBetween(double value, double first, double second) {
    return value >= MIN(first, second) && value <= MAX(first, second);
}

static inline CjguiInternalComposableVectorPoint CjguiComposableVectorPoint(double x, double y) {
    return (CjguiInternalComposableVectorPoint){ x, y };
}

static inline CjguiInternalComposableVectorPoint CjguiComposableVectorAdd(CjguiInternalComposableVectorPoint left,
                                                                    CjguiInternalComposableVectorPoint right) {
    return CjguiComposableVectorPoint(left.x + right.x, left.y + right.y);
}

static inline CjguiInternalComposableVectorPoint CjguiComposableVectorSubtract(CjguiInternalComposableVectorPoint left,
                                                                         CjguiInternalComposableVectorPoint right) {
    return CjguiComposableVectorPoint(left.x - right.x, left.y - right.y);
}

static inline CjguiInternalComposableVectorPoint CjguiComposableVectorScale(CjguiInternalComposableVectorPoint point,
                                                                      double scalar) {
    return CjguiComposableVectorPoint(point.x * scalar, point.y * scalar);
}

static inline double CjguiComposableVectorLength(CjguiInternalComposableVectorPoint point) {
    return hypot(point.x, point.y);
}

static inline BOOL CjguiComposableVectorUnitDirection(CjguiInternalComposableVectorPoint start,
                                               CjguiInternalComposableVectorPoint end,
                                               CjguiInternalComposableVectorPoint *outDirection) {
    if (!outDirection) return NO;
    CjguiInternalComposableVectorPoint delta = CjguiComposableVectorSubtract(end, start);
    double length = CjguiComposableVectorLength(delta);
    if (!isfinite(length) || length <= CjguiComposableVectorEpsilon) return NO;
    *outDirection = CjguiComposableVectorScale(delta, 1.0 / length);
    return YES;
}

static inline BOOL CjguiComposableVectorLineIntersection(CjguiInternalComposableVectorPoint point,
                                                  CjguiInternalComposableVectorPoint direction,
                                                  CjguiInternalComposableVectorPoint otherPoint,
                                                  CjguiInternalComposableVectorPoint otherDirection,
                                                  CjguiInternalComposableVectorPoint *outIntersection) {
    if (!outIntersection) return NO;
    double denominator = direction.x * otherDirection.y - direction.y * otherDirection.x;
    if (fabs(denominator) <= CjguiComposableVectorEpsilon) return NO;
    CjguiInternalComposableVectorPoint difference = CjguiComposableVectorSubtract(otherPoint, point);
    double ratio = (difference.x * otherDirection.y - difference.y * otherDirection.x) / denominator;
    *outIntersection = CjguiComposableVectorAdd(point, CjguiComposableVectorScale(direction, ratio));
    return isfinite(outIntersection->x) && isfinite(outIntersection->y);
}

// Decode and triangulate a bounded, copied declaration for the native scene.
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiParseComposableVectorGeometry(NSString *payload,
    CjguiInternalComposableVectorGeometry *outGeometry);

@class NSColor;

// Paint-only conversion into the shared Metal vertex colour space. The caller
// keeps ownership of the AppKit colour value.
CJGUI_MACOS_NATIVE_PRIVATE vector_float4 CjguiMetalColorFromNSColor(NSColor *color);

typedef struct CJGuiInternalMetalVectorUniform {
    vector_float4 nodeRect;
    // x/y are the declared vector viewBox; z/w are the current point extent.
    vector_float4 viewBoxAndPointExtent;
    vector_float4 clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY];
    vector_float4 clipRadii;
    vector_float4 clipCount;
    vector_float4 fill;
    vector_float4 stroke;
    // xy = paint-only rotation pivot (node visual centre), z = cos, w = sin.
    // Identity is (0, 0, 1, 0) and leaves the vertex position untouched.
    vector_float4 rotation;
    // xy = paint-only scale around the same pivot. Identity (1, 1).
    vector_float4 scale;
} CJGuiInternalMetalVectorUniform;

// Append the clipped Metal vertices for one bounded vector declaration into a
// caller-owned batch. The caller keeps the layout extent, clip chain, material
// and submission order; these only triangulate the local geometry.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorTriangle(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                           CjguiInternalRendererComposableNode value,
                                           CjguiInternalComposableVectorGeometry geometry,
                                           CjguiInternalComposableVectorPoint first,
                                           CjguiInternalComposableVectorPoint second,
                                           CjguiInternalComposableVectorPoint third,
                                           vector_float4 fill);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorQuad(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                       CjguiInternalRendererComposableNode value,
                                       CjguiInternalComposableVectorGeometry geometry,
                                       CjguiInternalComposableVectorPoint first,
                                       CjguiInternalComposableVectorPoint second,
                                       CjguiInternalComposableVectorPoint third,
                                       CjguiInternalComposableVectorPoint fourth,
                                       vector_float4 fill);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorStrokeSegment(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                                CjguiInternalRendererComposableNode value,
                                                CjguiInternalComposableVectorGeometry geometry,
                                                CjguiInternalComposableVectorPoint start,
                                                CjguiInternalComposableVectorPoint end,
                                                double halfWidth, vector_float4 stroke);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorJoin(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                      CjguiInternalRendererComposableNode value,
                                      CjguiInternalComposableVectorGeometry geometry,
                                      CjguiInternalComposableVectorPoint previous,
                                      CjguiInternalComposableVectorPoint current,
                                      CjguiInternalComposableVectorPoint next,
                                      double halfWidth, vector_float4 stroke);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorCap(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                     CjguiInternalRendererComposableNode value,
                                     CjguiInternalComposableVectorGeometry geometry,
                                     CjguiInternalComposableVectorPoint center,
                                     CjguiInternalComposableVectorPoint direction,
                                     BOOL startCap, double halfWidth, vector_float4 stroke);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorOpenStroke(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                             CjguiInternalRendererComposableNode value,
                                             CjguiInternalComposableVectorGeometry geometry,
                                             vector_float4 stroke);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalVectorClosedStroke(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                               CjguiInternalRendererComposableNode value,
                                               CjguiInternalComposableVectorGeometry geometry,
                                               const CjguiInternalComposableVectorPoint *points,
                                               uint32_t pointCount, vector_float4 stroke);


// An immutable geometry generation. Paint, layout, clip and view ownership
// remain with the renderer. Uploading installs a successor value rather than
// modifying a CPU generation already shared by multiple scene nodes.
__attribute__((visibility("hidden")))
@interface CJGuiInternalVectorAsset : NSObject
- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
@property(nonatomic, readonly) NSUInteger triangleByteCount;
@property(nonatomic, readonly, strong) id<MTLBuffer> vertexBuffer;
@property(nonatomic, readonly) NSUInteger vertexCount;
@property(nonatomic, readonly) NSUInteger vertexByteCount;
@end

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableVectorAssetMatchesGeometry(
    CJGuiInternalVectorAsset *asset, CjguiInternalComposableVectorGeometry geometry);
CJGUI_MACOS_NATIVE_PRIVATE CJGuiInternalVectorAsset *CjguiPrepareComposableVectorAsset(
    CjguiInternalComposableVectorGeometry geometry);
CJGUI_MACOS_NATIVE_PRIVATE CJGuiInternalVectorAsset *CjguiUploadComposableVectorAsset(
    CJGuiInternalVectorAsset *asset, id<MTLDevice> device);
