#import "cjgui_macos_scene_geometry.h"

#include <stdio.h>
#include <stdlib.h>

CJGUI_MACOS_NATIVE_PRIVATE uint32_t CjguiComposableClipConstraintCount(CjguiInternalRendererComposableNode value) {
    if (value.clipConstraintCount > 0 &&
        value.clipConstraintCount <= CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY) return value.clipConstraintCount;
    return 1;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiComposableClipConstraintAt(CjguiInternalRendererComposableNode value, uint32_t index,
                                             CGFloat *x, CGFloat *y, CGFloat *width, CGFloat *height, CGFloat *radius) {
    if (value.clipConstraintCount == 0 || value.clipConstraintCount > CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY) {
        *x = value.clipX; *y = value.clipY; *width = value.clipWidth; *height = value.clipHeight;
        *radius = value.clipCornerRadius;
        return;
    }
    switch (index) {
        case 0: *x = value.clip0X; *y = value.clip0Y; *width = value.clip0Width; *height = value.clip0Height; *radius = value.clip0CornerRadius; break;
        case 1: *x = value.clip1X; *y = value.clip1Y; *width = value.clip1Width; *height = value.clip1Height; *radius = value.clip1CornerRadius; break;
        case 2: *x = value.clip2X; *y = value.clip2Y; *width = value.clip2Width; *height = value.clip2Height; *radius = value.clip2CornerRadius; break;
        default: *x = value.clip3X; *y = value.clip3Y; *width = value.clip3Width; *height = value.clip3Height; *radius = value.clip3CornerRadius; break;
    }
}


CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableVisualNodeRect(id<CjguiMacSceneGeometryNode> node) {
    CjguiInternalRendererComposableNode value = node.node;
    CjguiInternalRendererComposableGeometry geometry = node.geometry;
    return NSMakeRect((CGFloat)value.x + (CGFloat)geometry.translateX,
                      (CGFloat)value.y + (CGFloat)geometry.translateY,
                      MAX(0.0, (CGFloat)value.width), MAX(0.0, (CGFloat)value.height));
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiComposableVisualClipConstraintAt(id<CjguiMacSceneGeometryNode> node,
    uint32_t index, CGFloat *x, CGFloat *y, CGFloat *width, CGFloat *height, CGFloat *radius) {
    CjguiComposableClipConstraintAt(node.node, index, x, y, width, height, radius);
    CjguiInternalRendererComposableGeometry g = node.geometry;
    if (index >= g.clipCount) return;
    switch (index) {
        case 0: *x += (CGFloat)g.clip0X; *y += (CGFloat)g.clip0Y; break;
        case 1: *x += (CGFloat)g.clip1X; *y += (CGFloat)g.clip1Y; break;
        case 2: *x += (CGFloat)g.clip2X; *y += (CGFloat)g.clip2Y; break;
        default: *x += (CGFloat)g.clip3X; *y += (CGFloat)g.clip3Y; break;
    }
}

CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableVisualClipBounds(id<CjguiMacSceneGeometryNode> node) {
    if (!node) return NSZeroRect;
    uint32_t count = CjguiComposableClipConstraintCount(node.node);
    NSRect result = NSZeroRect;
    for (uint32_t index = 0; index < count; index++) {
        CGFloat x = 0, y = 0, width = 0, height = 0, radius = 0;
        CjguiComposableVisualClipConstraintAt(node, index, &x, &y, &width, &height, &radius);
        NSRect clip = NSMakeRect(x, y, MAX(0.0, width), MAX(0.0, height));
        result = index == 0 ? clip : NSIntersectionRect(result, clip);
        if (NSIsEmptyRect(result)) break;
    }
    return result;
}

static BOOL CjguiComposablePointInRoundedComponents(CGFloat pointX, CGFloat pointY,
                                                     CGFloat x, CGFloat y, CGFloat width, CGFloat height,
                                                     CGFloat cornerRadius) {
    if (width <= 0.0 || height <= 0.0 || pointX < x || pointY < y || pointX >= x + width || pointY >= y + height) return NO;
    CGFloat radius = MIN(MAX(0.0, cornerRadius), MIN(width, height) / 2.0);
    if (radius <= 0.0 || (pointX >= x + radius && pointX < x + width - radius) ||
        (pointY >= y + radius && pointY < y + height - radius)) return YES;
    CGFloat centreX = pointX < x + radius ? x + radius : x + width - radius;
    CGFloat centreY = pointY < y + radius ? y + radius : y + height - radius;
    CGFloat dx = pointX - centreX, dy = pointY - centreY;
    return dx * dx + dy * dy <= radius * radius;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposablePointInClipChain(CGFloat pointX, CGFloat pointY,
                                             id<CjguiMacSceneGeometryNode> node) {
    uint32_t count = CjguiComposableClipConstraintCount(node.node);
    for (uint32_t i = 0; i < count; i++) {
        CGFloat x = 0, y = 0, width = 0, height = 0, radius = 0;
        CjguiComposableVisualClipConstraintAt(node, i, &x, &y, &width, &height, &radius);
        if (!CjguiComposablePointInRoundedComponents(pointX, pointY, x, y, width, height, radius)) return NO;
    }
    return YES;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPopulateMetalClipChain(vector_float4 clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY],
                                        vector_float4 *radii, vector_float4 *count,
                                        CjguiInternalRendererComposableNode value) {
    uint32_t clipCount = CjguiComposableClipConstraintCount(value);
    *radii = (vector_float4){ 0, 0, 0, 0 };
    *count = (vector_float4){ (float)clipCount, 0, 0, 0 };
    for (uint32_t i = 0; i < CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY; i++) {
        CGFloat x = 0, y = 0, width = 0, height = 0, radius = 0;
        if (i < clipCount) CjguiComposableClipConstraintAt(value, i, &x, &y, &width, &height, &radius);
        clips[i] = (vector_float4){ (float)x, (float)y, (float)MAX(0.0, width), (float)MAX(0.0, height) };
        if (i < clipCount) (*radii)[i] = (float)MIN(MAX(0.0, radius), MIN(MAX(0.0, width), MAX(0.0, height)) / 2.0);
    }
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPopulateMetalVisualClipChain(vector_float4 clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY],
                                              vector_float4 *radii, vector_float4 *count,
                                              id<CjguiMacSceneGeometryNode> node) {
    uint32_t clipCount = CjguiComposableClipConstraintCount(node.node);
    *radii = (vector_float4){ 0, 0, 0, 0 };
    *count = (vector_float4){ (float)clipCount, 0, 0, 0 };
    for (uint32_t i = 0; i < CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY; i++) {
        CGFloat x = 0, y = 0, width = 0, height = 0, radius = 0;
        if (i < clipCount) CjguiComposableVisualClipConstraintAt(node, i, &x, &y, &width, &height, &radius);
        clips[i] = (vector_float4){ (float)x, (float)y, (float)MAX(0.0, width), (float)MAX(0.0, height) };
        if (i < clipCount) (*radii)[i] = (float)MIN(MAX(0.0, radius), MIN(MAX(0.0, width), MAX(0.0, height)) / 2.0);
    }
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableGeometryScalarValid(double value) {
    return isfinite(value) && value >= -4096.0 && value <= 4096.0;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiPreparationGeometryValid(const CjguiInternalRendererComposableNode *raw,
    const CjguiInternalRendererComposableGeometry *geometry) {
    if (!raw || !geometry || raw->width < 0 || raw->height < 0 || raw->clipWidth < 0 || raw->clipHeight < 0 ||
        raw->clipConstraintCount > 4 || geometry->nodeId != raw->nodeId ||
        geometry->clipCount != raw->clipConstraintCount || geometry->reserved) return NO;
    // Appended scale fields must keep zero-initialized sidecars valid: paint
    // normalizes any non-positive scale to identity, so preparation only
    // rejects non-finite values here.
    return CjguiComposableGeometryScalarValid(geometry->translateX) &&
        CjguiComposableGeometryScalarValid(geometry->translateY) &&
        CjguiComposableGeometryScalarValid(geometry->scaleX) &&
        CjguiComposableGeometryScalarValid(geometry->scaleY) &&
        CjguiComposableGeometryScalarValid(geometry->clip0X) &&
        CjguiComposableGeometryScalarValid(geometry->clip0Y) &&
        CjguiComposableGeometryScalarValid(geometry->clip1X) &&
        CjguiComposableGeometryScalarValid(geometry->clip1Y) &&
        CjguiComposableGeometryScalarValid(geometry->clip2X) &&
        CjguiComposableGeometryScalarValid(geometry->clip2Y) &&
        CjguiComposableGeometryScalarValid(geometry->clip3X) &&
        CjguiComposableGeometryScalarValid(geometry->clip3Y);
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiMetalRotation CjguiComposableMetalRotation(id<CjguiMacSceneGeometryNode> node) {
    CjguiMetalRotation rotation = { NO, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0 };
    if (!node) return rotation;
    CjguiInternalRendererComposableNode value = node.node;
    double scaleX = isfinite(node.geometry.scaleX) && node.geometry.scaleX > 0.0 ? node.geometry.scaleX : 1.0;
    double scaleY = isfinite(node.geometry.scaleY) && node.geometry.scaleY > 0.0 ? node.geometry.scaleY : 1.0;
    BOOL hasScale = scaleX != 1.0 || scaleY != 1.0;
    BOOL hasRotation = isfinite(value.rotateDegrees) && value.rotateDegrees != 0.0;
    if (!hasScale && !hasRotation) return rotation;
    NSRect visual = CjguiComposableVisualNodeRect(node);
    double radians = hasRotation ? value.rotateDegrees * 3.14159265358979323846 / 180.0 : 0.0;
    rotation.active = YES;
    rotation.centerX = NSMidX(visual);
    rotation.centerY = NSMidY(visual);
    rotation.cosValue = cos(radians);
    rotation.sinValue = sin(radians);
    rotation.scaleX = scaleX;
    rotation.scaleY = scaleY;
    return rotation;
}

// Conservative bounds of a rect after rotation/scale. Used only by paint
// gates, so an over-estimate merely submits a quad the fragment discards.
CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableRotationBounds(CjguiMetalRotation rotation, NSRect rect) {
    if (!rotation.active) return rect;
    CGFloat dx = MAX(fabs(NSMinX(rect) - rotation.centerX), fabs(NSMaxX(rect) - rotation.centerX)) * rotation.scaleX;
    CGFloat dy = MAX(fabs(NSMinY(rect) - rotation.centerY), fabs(NSMaxY(rect) - rotation.centerY)) * rotation.scaleY;
    CGFloat radius = hypot(dx, dy);
    return NSMakeRect(rotation.centerX - radius, rotation.centerY - radius, 2.0 * radius, 2.0 * radius);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalShape(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                  id<CjguiMacSceneGeometryNode> node,
                                  CjguiInternalRendererComposableNode value, NSRect visualRect,
                                  vector_float4 fill, vector_float4 border,
                                  CjguiMetalRotation rotation) {
    CGFloat x = NSMinX(visualRect), y = NSMinY(visualRect);
    CGFloat width = NSWidth(visualRect), height = NSHeight(visualRect);
    // A linear gradient replaces the fill even when the flat fill color is
    // fully transparent, so it participates in the emptiness test. With
    // gradientPresent == 0 this reduces exactly to the legacy condition.
    BOOL hasGradient = value.gradientPresent != 0 && value.gradientStopCount >= 2;
    if (!batch || width <= 0.0 || height <= 0.0 ||
        (fill.w <= 0.0 && border.w <= 0.0 && !hasGradient)) return;
    float left = -1.0f + (float)(2.0 * x / pointWidth);
    float right = -1.0f + (float)(2.0 * (x + width) / pointWidth);
    float top = 1.0f - (float)(2.0 * y / pointHeight);
    float bottom = 1.0f - (float)(2.0 * (y + height) / pointHeight);
    float radius = (float)MIN(MAX(0.0, value.cornerRadius), MIN(width, height) / 2.0);
    float stroke = (float)MIN(MAX(0.0, (CGFloat)value.borderWidth), MIN(width, height) / 2.0);
    vector_float2 gradientStart = { (float)value.gradientStartX, (float)value.gradientStartY };
    vector_float2 gradientEnd = { (float)value.gradientEndX, (float)value.gradientEndY };
    // Stop xyz is the sRGB color; a parallel vector carries the four alphas so
    // the payload stays vector-aligned with the Metal struct.
    vector_float4 gradientStop0 = { (float)value.gradientStop0Position, (float)value.gradientStop0Red,
        (float)value.gradientStop0Green, (float)value.gradientStop0Blue };
    vector_float4 gradientStop1 = { (float)value.gradientStop1Position, (float)value.gradientStop1Red,
        (float)value.gradientStop1Green, (float)value.gradientStop1Blue };
    vector_float4 gradientStop2 = { (float)value.gradientStop2Position, (float)value.gradientStop2Red,
        (float)value.gradientStop2Green, (float)value.gradientStop2Blue };
    vector_float4 gradientStop3 = { (float)value.gradientStop3Position, (float)value.gradientStop3Red,
        (float)value.gradientStop3Green, (float)value.gradientStop3Blue };
    vector_float4 gradientStopAlphas = { (float)value.gradientStop0Alpha, (float)value.gradientStop1Alpha,
        (float)value.gradientStop2Alpha, (float)value.gradientStop3Alpha };
    float gradientPresent = hasGradient ? 1.0f : 0.0f;
    float gradientStopCount = hasGradient ? (float)value.gradientStopCount : 0.0f;
    CJGuiInternalMetalVertex vertices[6] = {0};
    vector_float2 positions[6] = { { left, top }, { right, top }, { left, bottom }, { right, top }, { right, bottom }, { left, bottom } };
    vector_float2 scenePoints[6] = { { (float)x, (float)y }, { (float)(x + width), (float)y }, { (float)x, (float)(y + height) }, { (float)(x + width), (float)y }, { (float)(x + width), (float)(y + height) }, { (float)x, (float)(y + height) } };
    float localScaleX = (float)rotation.scaleX;
    float localScaleY = (float)rotation.scaleY;
    float localMinScale = fminf(localScaleX, localScaleY);
    float scaledWidth = (float)width * localScaleX;
    float scaledHeight = (float)height * localScaleY;
    vector_float2 localPoints[6] = { { 0, 0 }, { scaledWidth, 0 }, { 0, scaledHeight },
        { scaledWidth, 0 }, { scaledWidth, scaledHeight }, { 0, scaledHeight } };
    for (uint32_t i = 0; i < 6; i++) {
        if (rotation.active) {
            CGFloat rotatedX = 0.0, rotatedY = 0.0;
            CjguiRotateMetalPoint(&rotation, scenePoints[i].x, scenePoints[i].y, &rotatedX, &rotatedY);
            // scenePoint tracks the real scene position so an ancestor clip
            // stays an axis-aligned aperture; localPoint stays unrotated so
            // the rounded-rect SDF (and gradient) turns with the node.
            vertices[i].position = (vector_float2){ -1.0f + (float)(2.0 * rotatedX / pointWidth),
                1.0f - (float)(2.0 * rotatedY / pointHeight) };
            vertices[i].scenePoint = (vector_float2){ (float)rotatedX, (float)rotatedY };
        } else {
            vertices[i].position = positions[i]; vertices[i].scenePoint = scenePoints[i];
        }
        vertices[i].localPoint = localPoints[i];
        vertices[i].size = (vector_float2){ scaledWidth, scaledHeight };
        CjguiPopulateMetalVisualClipChain(vertices[i].clips, &vertices[i].clipRadii, &vertices[i].clipCount, node);
        vertices[i].cornerRadius = fminf(radius * localMinScale, fminf(scaledWidth, scaledHeight) / 2.0f);
        vertices[i].borderWidth = fminf(stroke * localMinScale, fminf(scaledWidth, scaledHeight) / 2.0f);
        vertices[i].fill = fill; vertices[i].border = border;
        vertices[i].passKind = 0.0f;
        vertices[i].gradientPresent = gradientPresent;
        vertices[i].gradientStopCount = gradientStopCount;
        vertices[i].gradientStart = gradientStart;
        vertices[i].gradientEnd = gradientEnd;
        vertices[i].gradientStop0 = gradientStop0;
        vertices[i].gradientStop1 = gradientStop1;
        vertices[i].gradientStop2 = gradientStop2;
        vertices[i].gradientStop3 = gradientStop3;
        vertices[i].gradientStopAlphas = gradientStopAlphas;
    }
    [batch appendBytes:vertices length:sizeof(vertices)];
}

// Appends one outer-shadow quad for a node that requested `shadowPresent`.
// The quad spans the union of the node bounds and the offset/expanded shadow
// shape pushed out by three blur radii, so the soft falloff is never clipped
// by the node's own rectangle. Only the inherited ancestor clip chain is
// applied: the fragment evaluates the clip SDF against `scenePoint` exactly
// like an ordinary shape. The shadow shape itself is expressed in local SDF
// space (`localPoint` relative to the expanded shape origin, `size` its
// extent), which keeps the fragment free of an extra origin uniform.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiAppendMetalShadow(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                   id<CjguiMacSceneGeometryNode> node,
                                   CjguiInternalRendererComposableNode value,
                                   CjguiMetalRotation rotation) {
    if (!batch || value.shadowPresent == 0 || !(value.shadowAlpha > 0.0)) return;
    CGFloat width = value.width, height = value.height;
    if (width <= 0.0 || height <= 0.0) return;
    // A paint-only scale shrinks/grows the shadow with the node. The quad is
    // built in already-scaled scene space and then only rotated, so the vertex
    // extent and the local SDF agree; the point transform must therefore not
    // scale a second time.
    CjguiMetalRotation shadowRotation = rotation;
    shadowRotation.scaleX = 1.0;
    shadowRotation.scaleY = 1.0;
    CGFloat scaleX = rotation.active ? (CGFloat)rotation.scaleX : 1.0;
    CGFloat scaleY = rotation.active ? (CGFloat)rotation.scaleY : 1.0;
    CGFloat shapeScale = MIN(scaleX, scaleY);
    NSRect visualRect = CjguiComposableVisualNodeRect(node);
    NSRect scaledRect = visualRect;
    if (rotation.active) {
        scaledRect = NSMakeRect(rotation.centerX + (NSMinX(visualRect) - rotation.centerX) * scaleX,
                                rotation.centerY + (NSMinY(visualRect) - rotation.centerY) * scaleY,
                                NSWidth(visualRect) * scaleX, NSHeight(visualRect) * scaleY);
    }
    CGFloat blur = MIN(MAX(0.0, (CGFloat)value.shadowBlurRadius), 256.0) * shapeScale;
    CGFloat spread = MIN(MAX(0.0, (CGFloat)value.shadowSpread), 128.0) * shapeScale;
    // Shadow shape = scaled node bounds translated by the scaled offset,
    // expanded by spread. All in the node's local (pre-rotation) space.
    CGFloat shapeX = NSMinX(scaledRect) + (CGFloat)value.shadowOffsetX * scaleX - spread;
    CGFloat shapeY = NSMinY(scaledRect) + (CGFloat)value.shadowOffsetY * scaleY - spread;
    CGFloat shapeW = NSWidth(scaledRect) + 2.0 * spread;
    CGFloat shapeH = NSHeight(scaledRect) + 2.0 * spread;
    // Output range = shadow shape expanded by 3*blur, unioned with the node
    // bounds so the node's own pixels are always covered by the shadow quad
    // and the following fill can overwrite the shadow center.
    CGFloat expand = 3.0 * blur;
    CGFloat outX = MIN(NSMinX(scaledRect), shapeX - expand);
    CGFloat outY = MIN(NSMinY(scaledRect), shapeY - expand);
    CGFloat outRight = MAX(NSMaxX(scaledRect), shapeX + shapeW + expand);
    CGFloat outBottom = MAX(NSMaxY(scaledRect), shapeY + shapeH + expand);
    CGFloat outW = outRight - outX;
    CGFloat outH = outBottom - outY;
    if (outW <= 0.0 || outH <= 0.0) return;
    float radius = (float)MIN(MAX(0.0, (CGFloat)value.cornerRadius * shapeScale), MIN(shapeW, shapeH) / 2.0);
    float left = -1.0f + (float)(2.0 * outX / pointWidth);
    float right = -1.0f + (float)(2.0 * (outX + outW) / pointWidth);
    float top = 1.0f - (float)(2.0 * outY / pointHeight);
    float bottom = 1.0f - (float)(2.0 * (outY + outH) / pointHeight);
    vector_float4 shadowColor = { (float)value.shadowRed, (float)value.shadowGreen,
        (float)value.shadowBlue, (float)value.shadowAlpha };
    CJGuiInternalMetalVertex vertices[6] = {0};
    vector_float2 positions[6] = { { left, top }, { right, top }, { left, bottom }, { right, top }, { right, bottom }, { left, bottom } };
    vector_float2 scenePoints[6] = { { (float)outX, (float)outY }, { (float)(outX + outW), (float)outY }, { (float)outX, (float)(outY + outH) },
        { (float)(outX + outW), (float)outY }, { (float)(outX + outW), (float)(outY + outH) }, { (float)outX, (float)(outY + outH) } };
    for (uint32_t i = 0; i < 6; i++) {
        if (rotation.active) {
            CGFloat rotatedX = 0.0, rotatedY = 0.0;
            CjguiRotateMetalPoint(&shadowRotation, scenePoints[i].x, scenePoints[i].y, &rotatedX, &rotatedY);
            vertices[i].position = (vector_float2){ -1.0f + (float)(2.0 * rotatedX / pointWidth),
                1.0f - (float)(2.0 * rotatedY / pointHeight) };
            vertices[i].scenePoint = (vector_float2){ (float)rotatedX, (float)rotatedY };
        } else {
            vertices[i].position = positions[i]; vertices[i].scenePoint = scenePoints[i];
        }
        // localPoint is relative to the shadow shape origin and size spans the
        // expanded (already scaled) shape, so the fragment SDF has no separate
        // origin field. It stays in unrotated shape space so the shadow turns
        // with the node.
        vertices[i].localPoint = (vector_float2){ scenePoints[i].x - (float)shapeX, scenePoints[i].y - (float)shapeY };
        vertices[i].size = (vector_float2){ (float)shapeW, (float)shapeH };
        CjguiPopulateMetalVisualClipChain(vertices[i].clips, &vertices[i].clipRadii, &vertices[i].clipCount, node);
        vertices[i].cornerRadius = radius;
        vertices[i].borderWidth = 0.0f;
        vertices[i].passKind = 1.0f;
        vertices[i].shadowBlurRadius = (float)blur;
        vertices[i].shadowColor = shadowColor;
    }
    [batch appendBytes:vertices length:sizeof(vertices)];
}

// Output range of one node's outer shadow in scene (flipped, top-left origin)
// coordinates: the node bounds unioned with the offset/spread shadow shape
// pushed out by three blur radii. This mirrors the quad extent built inside
// CjguiAppendMetalShadow so the paint gate below can never disagree with the
// geometry actually submitted. A shadow may extend past the node's own bounds;
// only the inherited ancestor clip chain limits it.
CJGUI_MACOS_NATIVE_PRIVATE NSRect CjguiComposableShadowOutputRect(id<CjguiMacSceneGeometryNode> node) {
    CjguiInternalRendererComposableNode value = node.node;
    CjguiMetalRotation rotation = CjguiComposableMetalRotation(node);
    CGFloat scaleX = rotation.active ? (CGFloat)rotation.scaleX : 1.0;
    CGFloat scaleY = rotation.active ? (CGFloat)rotation.scaleY : 1.0;
    CGFloat shapeScale = MIN(scaleX, scaleY);
    NSRect visualRect = CjguiComposableVisualNodeRect(node);
    if (rotation.active) {
        visualRect = NSMakeRect(rotation.centerX + (NSMinX(visualRect) - rotation.centerX) * scaleX,
                                rotation.centerY + (NSMinY(visualRect) - rotation.centerY) * scaleY,
                                NSWidth(visualRect) * scaleX, NSHeight(visualRect) * scaleY);
    }
    CGFloat blur = MIN(MAX(0.0, (CGFloat)value.shadowBlurRadius), 256.0) * shapeScale;
    CGFloat spread = MIN(MAX(0.0, (CGFloat)value.shadowSpread), 128.0) * shapeScale;
    CGFloat shapeX = NSMinX(visualRect) + (CGFloat)value.shadowOffsetX * scaleX - spread;
    CGFloat shapeY = NSMinY(visualRect) + (CGFloat)value.shadowOffsetY * scaleY - spread;
    CGFloat shapeW = NSWidth(visualRect) + 2.0 * spread;
    CGFloat shapeH = NSHeight(visualRect) + 2.0 * spread;
    CGFloat expand = 3.0 * blur;
    CGFloat outX = MIN(NSMinX(visualRect), shapeX - expand);
    CGFloat outY = MIN(NSMinY(visualRect), shapeY - expand);
    CGFloat outRight = MAX(NSMaxX(visualRect), shapeX + shapeW + expand);
    CGFloat outBottom = MAX(NSMaxY(visualRect), shapeY + shapeH + expand);
    return NSMakeRect(outX, outY, MAX(0.0, outRight - outX), MAX(0.0, outBottom - outY));
}

// Decides whether the shadow output range can survive the inherited ancestor
// clip chain. The chain INTERSECTS, so the visible region is the common
// intersection of every non-empty constraint and the shadow is submitted only
// when its range meets that common region. Requiring each constraint to meet
// the range individually is NOT equivalent: two disjoint clips can both meet a
// wide output while their common region does not, which would submit a quad the
// fragment then discards for every pixel. Rounded corners are ignored on
// purpose - this only decides whether to submit the quad, so a false positive
// merely adds a quad the fragment SDF discards, while a false negative would
// drop a genuinely visible shadow. The node's own bounds are never consulted,
// which is what lets a fully clipped-out body still paint its shadow.
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableShadowOutputIntersectsAncestorClip(id<CjguiMacSceneGeometryNode> node,
                                                              NSRect shadowOutput) {
    if (NSIsEmptyRect(shadowOutput)) return NO;
    uint32_t clipCount = CjguiComposableClipConstraintCount(node.node);
    if (clipCount == 0) return NO;
    NSRect visibleRegion = NSMakeRect(0.0, 0.0, 0.0, 0.0);
    BOOL haveRegion = NO;
    for (uint32_t index = 0; index < clipCount; index++) {
        CGFloat x = 0, y = 0, width = 0, height = 0, radius = 0;
        CjguiComposableVisualClipConstraintAt(node, index, &x, &y, &width, &height, &radius);
        NSRect clipRect = NSMakeRect(x, y, MAX(0.0, width), MAX(0.0, height));
        if (NSIsEmptyRect(clipRect)) return NO;
        visibleRegion = haveRegion ? NSIntersectionRect(visibleRegion, clipRect) : clipRect;
        haveRegion = YES;
        if (NSIsEmptyRect(visibleRegion)) return NO;
    }
    return NSIntersectsRect(visibleRegion, shadowOutput);
}

// Final drawable cull for the shadow-only path: map the logical output range
// into drawable pixels with the same scale used by the body path and require a
// non-empty intersection with the render target.
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableShadowOutputIntersectsDrawable(NSRect shadowOutput,
                                                          CGFloat scaleX, CGFloat scaleY,
                                                          CGSize drawableSize) {
    if (NSIsEmptyRect(shadowOutput) || scaleX <= 0.0 || scaleY <= 0.0) return NO;
    CGFloat left = MAX(0.0, NSMinX(shadowOutput) * scaleX);
    CGFloat top = MAX(0.0, NSMinY(shadowOutput) * scaleY);
    CGFloat right = MIN((CGFloat)drawableSize.width, NSMaxX(shadowOutput) * scaleX);
    CGFloat bottom = MIN((CGFloat)drawableSize.height, NSMaxY(shadowOutput) * scaleY);
    return right > left && bottom > top;
}

static BOOL CjguiComposableVectorPointInSimplePolygon(CjguiInternalComposableVectorPoint point,
                                                      const CjguiInternalComposableVectorPoint *points,
                                                      uint32_t pointCount) {
    if (!points || pointCount < 3) return NO;
    BOOL inside = NO;
    for (uint32_t index = 0, previous = pointCount - 1; index < pointCount; previous = index++) {
        CjguiInternalComposableVectorPoint start = points[previous];
        CjguiInternalComposableVectorPoint end = points[index];
        if (fabs(CjguiComposableVectorCross(start, end, point)) <= CjguiComposableVectorEpsilon &&
            CjguiComposableVectorBetween(point.x, start.x, end.x) &&
            CjguiComposableVectorBetween(point.y, start.y, end.y)) return YES;
        BOOL crosses = ((start.y > point.y) != (end.y > point.y));
        if (crosses && point.x < (end.x - start.x) * (point.y - start.y) / (end.y - start.y) + start.x) {
            inside = !inside;
        }
    }
    return inside;
}

static BOOL CjguiComposableVectorPointNearSegment(CjguiInternalComposableVectorPoint point,
                                                  CjguiInternalComposableVectorPoint start,
                                                  CjguiInternalComposableVectorPoint end,
                                                  double halfWidth, uint32_t cap,
                                                  BOOL startCap, BOOL endCap) {
    if (halfWidth <= 0.0) return NO;
    CjguiInternalComposableVectorPoint direction = {0};
    if (!CjguiComposableVectorUnitDirection(start, end, &direction)) return NO;
    CjguiInternalComposableVectorPoint delta = CjguiComposableVectorSubtract(point, start);
    double length = CjguiComposableVectorLength(CjguiComposableVectorSubtract(end, start));
    double along = delta.x * direction.x + delta.y * direction.y;
    double across = fabs(delta.x * -direction.y + delta.y * direction.x);
    if (along >= 0.0 && along <= length && across <= halfWidth) return YES;
    if (cap == CJGUI_INTERNAL_VECTOR_CAP_SQUARE) {
        if (startCap && along >= -halfWidth && along < 0.0 && across <= halfWidth) return YES;
        if (endCap && along > length && along <= length + halfWidth && across <= halfWidth) return YES;
    }
    if (cap == CJGUI_INTERNAL_VECTOR_CAP_ROUND) {
        if (startCap && along < 0.0 && CjguiComposableVectorLength(delta) <= halfWidth) return YES;
        CjguiInternalComposableVectorPoint endDelta = CjguiComposableVectorSubtract(point, end);
        if (endCap && along > length && CjguiComposableVectorLength(endDelta) <= halfWidth) return YES;
    }
    return NO;
}

static BOOL CjguiComposableVectorContainsPoint(id<CjguiMacSceneGeometryNode> node, NSPoint point) {
    if (!node || !node.hasVectorGeometry) return NO;
    CjguiInternalRendererComposableNode value = node.node;
    CjguiInternalComposableVectorGeometry geometry = node.vectorGeometry;
    if (value.width <= 0 || value.height <= 0 || geometry.viewBoxWidth <= 0.0 || geometry.viewBoxHeight <= 0.0) return NO;
    CjguiInternalComposableVectorPoint local = CjguiComposableVectorPoint(
        ((double)point.x - ((double)value.x + node.geometry.translateX)) * geometry.viewBoxWidth / (double)value.width,
        ((double)point.y - ((double)value.y + node.geometry.translateY)) * geometry.viewBoxHeight / (double)value.height);
    BOOL fillVisible = geometry.fillAlpha > 0.0;
    BOOL strokeVisible = geometry.strokeAlpha > 0.0 && geometry.strokeWidth > 0.0;
    if (geometry.kind == CJGUI_INTERNAL_VECTOR_ELLIPSE) {
        double normalizedX = (local.x - geometry.center.x) / geometry.radiusX;
        double normalizedY = (local.y - geometry.center.y) / geometry.radiusY;
        double normalizedDistance = normalizedX * normalizedX + normalizedY * normalizedY;
        if (fillVisible && normalizedDistance <= 1.0) return YES;
        if (strokeVisible) {
            double radial = sqrt(MAX(0.0, normalizedDistance));
            return fabs(radial - 1.0) * MIN(geometry.radiusX, geometry.radiusY) <= geometry.strokeWidth / 2.0;
        }
        return NO;
    }
    if (geometry.kind == CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON && fillVisible &&
        CjguiComposableVectorPointInSimplePolygon(local, geometry.points, geometry.pointCount)) return YES;
    if (!strokeVisible || geometry.pointCount < 2) return NO;
    double halfWidth = geometry.strokeWidth / 2.0;
    if (geometry.kind == CJGUI_INTERNAL_VECTOR_SIMPLE_POLYGON) {
        for (uint32_t index = 0; index < geometry.pointCount; index++) {
            uint32_t next = index + 1 == geometry.pointCount ? 0 : index + 1;
            if (CjguiComposableVectorPointNearSegment(local, geometry.points[index], geometry.points[next],
                                                       halfWidth, CJGUI_INTERNAL_VECTOR_CAP_BUTT, NO, NO)) return YES;
        }
        return NO;
    }
    for (uint32_t index = 0; index + 1 < geometry.pointCount; index++) {
        if (CjguiComposableVectorPointNearSegment(local, geometry.points[index], geometry.points[index + 1], halfWidth,
                                                   geometry.cap, index == 0, index + 2 == geometry.pointCount)) return YES;
    }
    return NO;
}

static BOOL CjguiComposableNodeContainsPoint(id<CjguiMacSceneGeometryNode> node, NSPoint point) {
    if (!node || !NSPointInRect(point, CjguiComposableVisualNodeRect(node))) return NO;
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC) {
        return CjguiComposableVectorContainsPoint(node, point);
    }
    return YES;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableNodeAcceptsPointerCapture(uint32_t kind) {
    // 2026-09-26: TEXT 必须能开始指针捕获。此前白名单只有分隔条/滑块,文本节点在
    // beginPointerCaptureForNode 的第三条件被拒 ⇒ 从不产出 POINTER_* ⇒ 点击不落光标、
    // 无法拖选(用户实机反馈 + tools/check-hit-routing.sh FAIL:caretNode=-1)。
    // 文本输入类(MULTILINE/INTEGER)已有各自的输入处理,不在此纳入,避免双重捕获。
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SPLIT_DIVIDER ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
}

// Selection/focus may survive a temporary write restriction. Controls still
// require write permission for captured activation/value changes.
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableNodeCanCapturePointer(id<CjguiMacSceneGeometryNode> node) {
    return node && node.node.isInteractive != 0 &&
        CjguiComposableNodeAcceptsPointerCapture(node.node.nodeKind) &&
        (node.node.isReadOnly == 0 || node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT);
}

CJGUI_MACOS_NATIVE_PRIVATE id<CjguiMacSceneGeometryNode> CjguiMacSceneNodeAtPoint(
    NSArray<id<CjguiMacSceneGeometryNode>> *nodes, NSPoint point) {
    // Scan from the topmost interactive node. A containing scroll area can
    // yield to its interactive body, while an overlapping sibling below it
    // must fit inside the current hit to take over.
    id<CjguiMacSceneGeometryNode> best = nil;
    if (getenv("CJGUI_HIT_TRACE")) {
        fprintf(stderr, "CJGUI_HIT point=(%.1f,%.1f) nodes=%lu\n", point.x, point.y,
            (unsigned long)nodes.count);
        for (id<CjguiMacSceneGeometryNode> any in nodes) {
            NSRect anyRect = CjguiComposableVisualNodeRect(any);
            fprintf(stderr, "CJGUI_HIT node=%llu kind=%u interactive=%u readonly=%u contains=%d clip=%d rect=(%.1f,%.1f,%.1f,%.1f)\n",
                (unsigned long long)any.node.nodeId, (unsigned)any.node.nodeKind,
                (unsigned)any.node.isInteractive, (unsigned)any.node.isReadOnly,
                (int)CjguiComposableNodeContainsPoint(any, point),
                (int)CjguiComposablePointInClipChain(point.x, point.y, any),
                anyRect.origin.x, anyRect.origin.y, anyRect.size.width, anyRect.size.height);
        }
    }
    for (id<CjguiMacSceneGeometryNode> node in [nodes reverseObjectEnumerator]) {
        if (node.node.isInteractive && CjguiComposableNodeContainsPoint(node, point) &&
            CjguiComposablePointInClipChain(point.x, point.y, node)) {
            // The accepted backdrop is a barrier even when a higher modal
            // child already matched. Otherwise a smaller background control
            // contained by that child's rect can steal the hit below it.
            if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_LAYER_BACKDROP) {
                if (!best) best = node;
                break;
            }
            NSRect nodeRect = CjguiComposableVisualNodeRect(node);
            // Use containment so a smaller, partly overlapping control does
            // not outrank a node painted above it.
            BOOL insideBest = NO;
            if (best != nil) {
                NSRect bestRect = CjguiComposableVisualNodeRect(best);
                insideBest = nodeRect.origin.x >= bestRect.origin.x && nodeRect.origin.y >= bestRect.origin.y &&
                    NSMaxX(nodeRect) <= NSMaxX(bestRect) && NSMaxY(nodeRect) <= NSMaxY(bestRect);
            }
            if (getenv("CJGUI_HIT_TRACE"))
                fprintf(stderr, "CJGUI_HIT candidate node=%llu kind=%u rect=(%.1f,%.1f,%.1f,%.1f) insideBest=%d best=%llu\n",
                    (unsigned long long)node.node.nodeId, (unsigned)node.node.nodeKind,
                    nodeRect.origin.x, nodeRect.origin.y, nodeRect.size.width, nodeRect.size.height,
                    (int)insideBest, (unsigned long long)(best ? best.node.nodeId : 0));
            if (best == nil || insideBest) best = node;
        }
    }
    if (getenv("CJGUI_HIT_TRACE"))
        fprintf(stderr, "CJGUI_HIT result node=%llu kind=%u\n",
            (unsigned long long)(best ? best.node.nodeId : 0), (unsigned)(best ? best.node.nodeKind : 0));
    return best;
}

CJGUI_MACOS_NATIVE_PRIVATE id<CjguiMacSceneGeometryNode> CjguiMacScenePrimaryDownNodeAtPoint(
    NSArray<id<CjguiMacSceneGeometryNode>> *nodes, NSPoint point,
    BOOL ownedTextSessionEnabled, BOOL keyWindow, uint64_t sceneVersion) {
    id<CjguiMacSceneGeometryNode> hit = CjguiMacSceneNodeAtPoint(nodes, point);
    if (!hit || !(hit.node.semanticState & CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_BACKGROUND) ||
        !ownedTextSessionEnabled || !keyWindow) return hit;

    // Only an actual background hit opts into the owner's accepted text
    // targets. A button, image, scrollbar or another input scope keeps the
    // hit it already won. Keep the original point for the ordinary gesture.
    id<CjguiMacSceneGeometryNode> nearest = nil;
    CGFloat bestDistance = CGFLOAT_MAX;
    for (id<CjguiMacSceneGeometryNode> node in nodes) {
        if (!(node.node.semanticState & CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_TARGET) ||
            node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
            node.node.inputScope != hit.node.inputScope || node.node.isReadOnly ||
            !CjguiComposableNodeCanCapturePointer(node)) continue;
        NSRect visible = NSIntersectionRect(CjguiComposableVisualNodeRect(node), CjguiComposableVisualClipBounds(node));
        if (NSIsEmptyRect(visible)) continue;
        NSPoint clamped = NSMakePoint(MAX(NSMinX(visible), MIN(point.x, NSMaxX(visible) - 0.000001)),
                                     MAX(NSMinY(visible), MIN(point.y, NSMaxY(visible) - 0.000001)));
        if (!CjguiComposablePointInClipChain(clamped.x, clamped.y, node)) continue;
        CGFloat dx = clamped.x - point.x, dy = clamped.y - point.y;
        CGFloat distance = dx * dx + dy * dy;
        if (distance < bestDistance) { nearest = node; bestDistance = distance; }
    }
    if (nearest && getenv("CJGUI_DRAG_ROUTE_TRACE")) {
        fprintf(stderr, "CJGUI_TEXT_POINTER_BACKGROUND scene=%llu node=%llu target=%llu\n",
            (unsigned long long)sceneVersion,
            (unsigned long long)hit.node.nodeId, (unsigned long long)nearest.node.nodeId);
    }
    return nearest ?: hit;
}

CJGUI_MACOS_NATIVE_PRIVATE id<CjguiMacSceneGeometryNode> CjguiMacSceneScrollNodeAtPoint(
    NSArray<id<CjguiMacSceneGeometryNode>> *nodes, NSPoint point) {
    // A list row is normally painted above its scroll container.  Mouse
    // target lookup may therefore find the row, while scroll ownership still
    // belongs to the containing scroll region from the same scene snapshot.
    // Since 2026-09-28 a plain container may declare wheelScrollable and
    // receives the same routing without being a scroll area.
    for (id<CjguiMacSceneGeometryNode> node in [nodes reverseObjectEnumerator]) {
        if ((node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA ||
             node.node.wheelScrollable != 0) &&
            NSPointInRect(point, CjguiComposableVisualNodeRect(node)) &&
            CjguiComposablePointInClipChain(point.x, point.y, node)) return node;
    }
    return nil;
}

// Rectangular membership predicates over caller-supplied geometry.
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposablePointInInterval(CGFloat point, int64_t start, int64_t length) {
    return length > 0 && point >= (CGFloat)start && point < (CGFloat)start + (CGFloat)length;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiComposableRectContainsPoint(NSRect rect, CGFloat pointX, CGFloat pointY) {
    return !NSIsEmptyRect(rect) && pointX >= NSMinX(rect) && pointX < NSMaxX(rect) &&
        pointY >= NSMinY(rect) && pointY < NSMaxY(rect);
}
