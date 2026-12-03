#pragma once

#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"
#import "cjgui_macos_vector_geometry.h"

#import <Foundation/Foundation.h>
#import <simd/simd.h>

// Pure value access from a caller-selected scene. A live node implements this
// directly; a historical frame can keep only the read-only facts, with no
// drawable, GPU resources, text layout, NSWindow or session.
@protocol CjguiMacSceneGeometryNode <NSObject>
@property(nonatomic, readonly) CjguiInternalRendererComposableNode node;
@property(nonatomic, readonly) CjguiInternalRendererComposableGeometry geometry;
@property(nonatomic, readonly) BOOL hasVectorGeometry;
@property(nonatomic, readonly) CjguiInternalComposableVectorGeometry vectorGeometry;
@end

typedef struct CJGuiInternalMetalVertex {
    vector_float2 position;
    vector_float2 scenePoint;
    vector_float2 localPoint;
    vector_float2 size;
    vector_float4 clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY];
    vector_float4 clipRadii;
    // Keep the count vector-aligned so the C and Metal layouts stay identical.
    vector_float4 clipCount;
    float cornerRadius;
    float borderWidth;
    // Shapes emitted for vector geometry already have exact triangle bounds;
    // the fragment still applies the shared rounded clip chain, but bypasses
    // the rectangle signed-distance/border calculation below.
    float isVectorShape;
    float vectorPadding;
    vector_float4 fill;
    vector_float4 border;
    // ---- P1 shape effects (vertex payload) ----
    // `passKind` selects the fragment path: 0 = ordinary fill/border quad,
    // 1 = outer shadow quad. A shadow vertex carries no gradient; it reuses
    // localPoint/size as the expanded shadow-shape SDF space and reads only
    // shadowBlurRadius/shadowColor. Gradient vertices carry the normalized
    // endpoints plus up to four stops (xyz = sRGB color, w of the parallel
    // alphas vector = stop alpha). Field order is mirrored verbatim in the
    // Metal struct inside `CjguiEncodeComposableNodes`.
    float passKind;
    float shadowBlurRadius;
    float gradientPresent;
    float gradientStopCount;
    vector_float2 gradientStart;
    vector_float2 gradientEnd;
    vector_float4 shadowColor;
    vector_float4 gradientStop0;
    vector_float4 gradientStop1;
    vector_float4 gradientStop2;
    vector_float4 gradientStop3;
    vector_float4 gradientStopAlphas;
} CJGuiInternalMetalVertex;

// Paint-only rotation around the node's visual centre. Layout, ancestor clip
// geometry and hit testing stay unrotated by contract; only the submitted
// vertices move. A zero or non-finite angle keeps the legacy axis-aligned
// submission (and therefore the historical bytes) untouched.
typedef struct CjguiMetalRotation {
    BOOL active;
    CGFloat centerX;
    CGFloat centerY;
    double cosValue;
    double sinValue;
    // Paint-only scale, applied before rotation around the same centre.
    // Identity is 1.0/1.0; non-finite or non-positive sidecar values fall back
    // to identity so a malformed FFI sidecar cannot erase the node.
    double scaleX;
    double scaleY;
} CjguiMetalRotation;

static inline void CjguiRotateMetalPoint(const CjguiMetalRotation *rotation, CGFloat x, CGFloat y,
                                        CGFloat *outX, CGFloat *outY) {
    if (!rotation || !rotation->active) { *outX = x; *outY = y; return; }
    CGFloat dx = (x - rotation->centerX) * rotation->scaleX;
    CGFloat dy = (y - rotation->centerY) * rotation->scaleY;
    *outX = rotation->centerX + dx * rotation->cosValue - dy * rotation->sinValue;
    *outY = rotation->centerY + dx * rotation->sinValue + dy * rotation->cosValue;
}

CJGUI_MACOS_NATIVE_PRIVATE uint32_t CjguiComposableClipConstraintCount(CjguiInternalRendererComposableNode value);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiComposableClipConstraintAt(
    CjguiInternalRendererComposableNode value, uint32_t index,
    CGFloat *x, CGFloat *y, CGFloat *width, CGFloat *height, CGFloat *radius);

CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableVisualNodeRect(id<CjguiMacSceneGeometryNode> node);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiComposableVisualClipConstraintAt(id<CjguiMacSceneGeometryNode> node,
    uint32_t index, CGFloat *x, CGFloat *y, CGFloat *width, CGFloat *height, CGFloat *radius);

CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableVisualClipBounds(id<CjguiMacSceneGeometryNode> node);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposablePointInClipChain(
    CGFloat pointX, CGFloat pointY, id<CjguiMacSceneGeometryNode> node);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPopulateMetalClipChain(
    vector_float4 clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY],
    vector_float4 *radii, vector_float4 *count, CjguiInternalRendererComposableNode value);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPopulateMetalVisualClipChain(
    vector_float4 clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY],
    vector_float4 *radii, vector_float4 *count, id<CjguiMacSceneGeometryNode> node);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableGeometryScalarValid(double value);

// Half-open rectangular membership over caller-supplied geometry.
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposablePointInInterval(CGFloat point, int64_t start, int64_t length);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableRectContainsPoint(NSRect rect, CGFloat pointX, CGFloat pointY);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiPreparationGeometryValid(const CjguiInternalRendererComposableNode *raw,
    const CjguiInternalRendererComposableGeometry *geometry);

CJGUI_MACOS_NATIVE_PRIVATE CjguiMetalRotation CjguiComposableMetalRotation(id<CjguiMacSceneGeometryNode> node);

CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableRotationBounds(CjguiMetalRotation rotation, NSRect rect);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalShape(
    NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
    id<CjguiMacSceneGeometryNode> node, CjguiInternalRendererComposableNode value,
    NSRect visualRect, vector_float4 fill, vector_float4 border, CjguiMetalRotation rotation);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalShadow(
    NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
    id<CjguiMacSceneGeometryNode> node, CjguiInternalRendererComposableNode value, CjguiMetalRotation rotation);

CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableShadowOutputRect(id<CjguiMacSceneGeometryNode> node);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableShadowOutputIntersectsAncestorClip(
    id<CjguiMacSceneGeometryNode> node, NSRect shadowOutput);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableShadowOutputIntersectsDrawable(
    NSRect shadowOutput, CGFloat scaleX, CGFloat scaleY, CGSize drawableSize);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableNodeAcceptsPointerCapture(uint32_t kind);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableNodeCanCapturePointer(id<CjguiMacSceneGeometryNode> node);

// Hit testing borrows one scene in painter order and returns a member of that
// scene. The caller pairs the point with the scene's coordinate space and
// supplies the actual scene version for the diagnostic record, including
// when the scene shares node contents with an earlier version.
CJGUI_MACOS_NATIVE_PRIVATE id<CjguiMacSceneGeometryNode> CjguiMacSceneNodeAtPoint(
    NSArray<id<CjguiMacSceneGeometryNode>> *nodes, NSPoint point);
CJGUI_MACOS_NATIVE_PRIVATE id<CjguiMacSceneGeometryNode> CjguiMacScenePrimaryDownNodeAtPoint(
    NSArray<id<CjguiMacSceneGeometryNode>> *nodes, NSPoint point,
    BOOL ownedTextSessionEnabled, BOOL keyWindow, uint64_t sceneVersion);
CJGUI_MACOS_NATIVE_PRIVATE id<CjguiMacSceneGeometryNode> CjguiMacSceneScrollNodeAtPoint(
    NSArray<id<CjguiMacSceneGeometryNode>> *nodes, NSPoint point);
