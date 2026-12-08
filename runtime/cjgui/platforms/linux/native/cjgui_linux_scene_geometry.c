#include "cjgui_linux_scene_geometry.h"

#include <math.h>
#include <string.h>

// One convex rounded-rectangle outline. Every corner always contributes
// CJGUI_LINUX_RADIUS_SEGMENTS points, including zero-radius corners where the
// points coincide; that keeps outer/inner border rings pairable and makes the
// zero-radius case a plain rectangle.
uint32_t cjgui_linux_rounded_outline(double x, double y, double width, double height,
                                            double topLeft, double topRight,
                                            double bottomRight, double bottomLeft,
                                            CjguiLinuxPoint2D *out, uint32_t capacity) {
    if (!(width > 0.0) || !(height > 0.0) || out == NULL) return 0u;
    double limit = fmin(width, height) * 0.5;
    double radii[4] = { topLeft, topRight, bottomRight, bottomLeft };
    for (uint32_t i = 0u; i < 4u; i += 1u) {
        if (!isfinite(radii[i]) || radii[i] < 0.0) radii[i] = 0.0;
        if (radii[i] > limit) radii[i] = limit;
    }
    int anyRadius = 0;
    for (uint32_t i = 0u; i < 4u; i += 1u) {
        if (radii[i] > 0.0) anyRadius = 1;
    }
    if (!anyRadius) {
        if (capacity < 4u) return 0u;
        out[0].x = x;           out[0].y = y;
        out[1].x = x + width;   out[1].y = y;
        out[2].x = x + width;   out[2].y = y + height;
        out[3].x = x;           out[3].y = y + height;
        return 4u;
    }
    if (capacity < 4u * CJGUI_LINUX_RADIUS_SEGMENTS) return 0u;
    // Clockwise in device coordinates (y grows down): TL 180→270, TR 270→360,
    // BR 0→90, BL 90→180. Straight edges connect consecutive arcs.
    const double centres[4][2] = {
        { x + radii[0], y + radii[0] },
        { x + width - radii[1], y + radii[1] },
        { x + width - radii[2], y + height - radii[2] },
        { x + radii[3], y + height - radii[3] },
    };
    const double starts[4] = { 180.0, 270.0, 0.0, 90.0 };
    uint32_t count = 0u;
    for (uint32_t corner = 0u; corner < 4u; corner += 1u) {
        for (uint32_t step = 0u; step < CJGUI_LINUX_RADIUS_SEGMENTS; step += 1u) {
            double degrees = starts[corner] +
                90.0 * (double)step / (double)CJGUI_LINUX_RADIUS_SEGMENTS;
            double radians = degrees * 3.14159265358979323846 / 180.0;
            out[count].x = centres[corner][0] + radii[corner] * cos(radians);
            out[count].y = centres[corner][1] + radii[corner] * sin(radians);
            count += 1u;
        }
    }
    return count;
}


void cjgui_linux_paint_transform_point(const CjguiLinuxPaintTransform *transform, double x, double y,
                                              double *outX, double *outY) {
    if (!transform || !transform->active) { *outX = x; *outY = y; return; }
    double dx = (x - transform->centerX) * transform->scaleX;
    double dy = (y - transform->centerY) * transform->scaleY;
    *outX = transform->centerX + dx * transform->cosValue - dy * transform->sinValue;
    *outY = transform->centerY + dx * transform->sinValue + dy * transform->cosValue;
}


// The second geometry channel is paint-only: layout (`node.x/y`) and the clip
// chain stay in layout space, while the visual rect is offset by the staged
// translate. Callers that route real input or report output bounds must use
// the visual origin, matching macOS/Windows; layout queries keep node.x/y.
double cjgui_linux_slot_translate_x(const CjguiLinuxNodeSlot *slot) {
    return slot->geometryPresent ? slot->geometry.translateX : 0.0;
}

double cjgui_linux_slot_translate_y(const CjguiLinuxNodeSlot *slot) {
    return slot->geometryPresent ? slot->geometry.translateY : 0.0;
}

// Per-node paint transform from `rotateDegrees` + the geometry sidecar's
// `scaleX/scaleY`. Non-finite or non-positive sidecar scales fall back to
// identity (macOS does the same); the shared packing already normalizes
// anything outside (0, 16] to 1.0. A node with angle 0 and scale 1/1 returns
// `active == 0`, which is the exact pre-existing paint path.
CjguiLinuxPaintTransform cjgui_linux_slot_paint_transform(const CjguiLinuxNodeSlot *slot,
                                                                 double deviceScale) {
    CjguiLinuxPaintTransform transform;
    memset(&transform, 0, sizeof(transform));
    transform.scaleX = 1.0;
    transform.scaleY = 1.0;
    transform.cosValue = 1.0;
    if (!slot || !(deviceScale > 0.0)) return transform;
    double sidecarScaleX = 1.0;
    double sidecarScaleY = 1.0;
    if (slot->geometryPresent) {
        if (isfinite(slot->geometry.scaleX) && slot->geometry.scaleX > 0.0) sidecarScaleX = slot->geometry.scaleX;
        if (isfinite(slot->geometry.scaleY) && slot->geometry.scaleY > 0.0) sidecarScaleY = slot->geometry.scaleY;
    }
    double degrees = slot->node.rotateDegrees;
    int rotates = isfinite(degrees) && degrees != 0.0;
    if (!rotates && sidecarScaleX == 1.0 && sidecarScaleY == 1.0) return transform;
    transform.active = 1;
    transform.centerX = ((double)slot->node.x + cjgui_linux_slot_translate_x(slot) +
                         (double)slot->node.width * 0.5) * deviceScale;
    transform.centerY = ((double)slot->node.y + cjgui_linux_slot_translate_y(slot) +
                         (double)slot->node.height * 0.5) * deviceScale;
    transform.scaleX = sidecarScaleX;
    transform.scaleY = sidecarScaleY;
    if (rotates) {
        double radians = degrees * 3.14159265358979323846 / 180.0;
        transform.cosValue = cos(radians);
        transform.sinValue = sin(radians);
    }
    return transform;
}

// Conservative visibility gate for a transformed node: the rotated/scaled
// content stays inside the circle around the visual centre with radius
// halfDiagonal * max(scale). Only used when the plain rect test already said
// "outside", so an unrotated node keeps the legacy early-out.
int cjgui_linux_slot_transform_reaches_clip(const CjguiLinuxPaintTransform *transform,
                                                   double width, double height,
                                                   double clipLeft, double clipTop,
                                                   double clipRight, double clipBottom) {
    if (!transform || !transform->active) return 0;
    double halfWidth = width * 0.5;
    double halfHeight = height * 0.5;
    double reach = sqrt(halfWidth * halfWidth + halfHeight * halfHeight);
    double maxScale = transform->scaleX > transform->scaleY ? transform->scaleX : transform->scaleY;
    reach *= maxScale;
    double nearestX = transform->centerX < clipLeft ? clipLeft
                     : (transform->centerX > clipRight ? clipRight : transform->centerX);
    double nearestY = transform->centerY < clipTop ? clipTop
                     : (transform->centerY > clipBottom ? clipBottom : transform->centerY);
    double dx = transform->centerX - nearestX;
    double dy = transform->centerY - nearestY;
    return (dx * dx + dy * dy) <= reach * reach;
}

// Rectangular clip chain in device pixels. The accepted node carries up to four
// ancestor apertures (`clipConstraintCount` 1..4, each translated by the owner
// offset mirrored in the geometry sidecar); count 0 falls back to the legacy
// single clip rect. A constraint with a non-positive size means "no
// constraint" (same as Windows' containment test), so it intersects with the
// full drawable instead of clipping everything away. Corner radii stay
// unpainted: the pipeline only has a scissor, see the TODO below.
int cjgui_linux_slot_clip_bounds(const CjguiLinuxNodeSlot *slot, double deviceScale,
                                        double drawableWidth, double drawableHeight,
                                        double *outLeft, double *outTop,
                                        double *outRight, double *outBottom) {
    if (!slot || !(deviceScale > 0.0)) return 0;
    const CjguiInternalRendererComposableNode *node = &slot->node;
    double left = 0.0, top = 0.0, right = drawableWidth, bottom = drawableHeight;
    uint32_t count = node->clipConstraintCount;
    if (count > 4u) count = 0u;  // the ABI caps the chain at four slots
    if (count == 0u) {
        if (node->clipWidth > 0 && node->clipHeight > 0) {
            left = (double)node->clipX * deviceScale;
            top = (double)node->clipY * deviceScale;
            right = left + (double)node->clipWidth * deviceScale;
            bottom = top + (double)node->clipHeight * deviceScale;
        }
    } else {
        for (uint32_t index = 0u; index < count; index += 1u) {
            double clipX = 0.0, clipY = 0.0, clipWidth = 0.0, clipHeight = 0.0;
            double ownerX = 0.0, ownerY = 0.0;
            switch (index) {
                case 0u:
                    clipX = (double)node->clip0X; clipY = (double)node->clip0Y;
                    clipWidth = (double)node->clip0Width; clipHeight = (double)node->clip0Height;
                    if (slot->geometryPresent) { ownerX = slot->geometry.clip0X; ownerY = slot->geometry.clip0Y; }
                    break;
                case 1u:
                    clipX = (double)node->clip1X; clipY = (double)node->clip1Y;
                    clipWidth = (double)node->clip1Width; clipHeight = (double)node->clip1Height;
                    if (slot->geometryPresent) { ownerX = slot->geometry.clip1X; ownerY = slot->geometry.clip1Y; }
                    break;
                case 2u:
                    clipX = (double)node->clip2X; clipY = (double)node->clip2Y;
                    clipWidth = (double)node->clip2Width; clipHeight = (double)node->clip2Height;
                    if (slot->geometryPresent) { ownerX = slot->geometry.clip2X; ownerY = slot->geometry.clip2Y; }
                    break;
                default:
                    clipX = (double)node->clip3X; clipY = (double)node->clip3Y;
                    clipWidth = (double)node->clip3Width; clipHeight = (double)node->clip3Height;
                    if (slot->geometryPresent) { ownerX = slot->geometry.clip3X; ownerY = slot->geometry.clip3Y; }
                    break;
            }
            if (!(clipWidth > 0.0) || !(clipHeight > 0.0)) continue;
            double constraintLeft = (clipX + ownerX) * deviceScale;
            double constraintTop = (clipY + ownerY) * deviceScale;
            double constraintRight = constraintLeft + clipWidth * deviceScale;
            double constraintBottom = constraintTop + clipHeight * deviceScale;
            if (constraintLeft > left) left = constraintLeft;
            if (constraintTop > top) top = constraintTop;
            if (constraintRight < right) right = constraintRight;
            if (constraintBottom < bottom) bottom = constraintBottom;
            if (right <= left || bottom <= top) return 0;
        }
    }
    if (outLeft) *outLeft = left;
    if (outTop) *outTop = top;
    if (outRight) *outRight = right;
    if (outBottom) *outBottom = bottom;
    return right > left && bottom > top;
}

// Convert a convex outline to inward half-planes. Orientation is derived from
// the centroid instead of assuming a winding, so either outline direction is
// accepted.
static uint32_t cjgui_linux_point_polygon_planes(const CjguiLinuxPoint2D *points, uint32_t count,
                                                 CjguiLinuxClipPlane *planes, uint32_t capacity) {
    if (points == NULL || planes == NULL || count < 3u) return 0u;
    double centroidX = 0.0, centroidY = 0.0;
    for (uint32_t i = 0u; i < count; i += 1u) {
        centroidX += points[i].x;
        centroidY += points[i].y;
    }
    centroidX /= (double)count;
    centroidY /= (double)count;
    uint32_t planeCount = 0u;
    for (uint32_t i = 0u; i < count; i += 1u) {
        const CjguiLinuxPoint2D *a = &points[i];
        const CjguiLinuxPoint2D *b = &points[(i + 1u) % count];
        double nx = -(b->y - a->y);
        double ny = b->x - a->x;
        double length = sqrt(nx * nx + ny * ny);
        if (length < 1e-9) continue;
        nx /= length;
        ny /= length;
        double d = nx * a->x + ny * a->y;
        if (nx * centroidX + ny * centroidY < d) {
            nx = -nx; ny = -ny; d = -d;
        }
        if (planeCount >= capacity) return 0u;
        planes[planeCount].nx = nx;
        planes[planeCount].ny = ny;
        planes[planeCount].d = d;
        planeCount += 1u;
    }
    return planeCount;
}

static uint32_t cjgui_linux_clip_point_polygon_plane(const CjguiLinuxPoint2D *input, uint32_t count,
                                                     CjguiLinuxPoint2D *output,
                                                     const CjguiLinuxClipPlane *plane) {
    if (input == NULL || output == NULL || plane == NULL || count == 0u) return 0u;
    uint32_t outCount = 0u;
    for (uint32_t i = 0u; i < count; i += 1u) {
        const CjguiLinuxPoint2D *current = &input[i];
        const CjguiLinuxPoint2D *next = &input[(i + 1u) % count];
        double currentValue = plane->nx * current->x + plane->ny * current->y - plane->d;
        double nextValue = plane->nx * next->x + plane->ny * next->y - plane->d;
        int currentInside = currentValue >= 0.0;
        int nextInside = nextValue >= 0.0;
        if (currentInside) {
            if (outCount >= CJGUI_LINUX_CLIP_POINT_CAPACITY) return 0u;
            output[outCount++] = *current;
        }
        if (currentInside == nextInside) continue;
        double delta = nextValue - currentValue;
        if (delta == 0.0) continue;
        double t = -currentValue / delta;
        if (t < 0.0) t = 0.0;
        if (t > 1.0) t = 1.0;
        if (outCount >= CJGUI_LINUX_CLIP_POINT_CAPACITY) return 0u;
        output[outCount].x = current->x + (next->x - current->x) * t;
        output[outCount].y = current->y + (next->y - current->y) * t;
        outCount += 1u;
    }
    return outCount;
}

// The accepted layout already carries every clipping ancestor's full rounded
// rectangle. Intersect those rounded rectangles with the conservative axis
// bounds and expose the result as one convex aperture for all node paint.
int cjgui_linux_slot_clip_aperture(const CjguiLinuxNodeSlot *slot, double deviceScale,
                                          double left, double top, double right, double bottom,
                                          CjguiLinuxClipAperture *out) {
    if (out == NULL) return 0;
    memset(out, 0, sizeof(*out));
    if (slot == NULL || !(deviceScale > 0.0)) return 0;
    if (!(right > left) || !(bottom > top)) return 0;
    const CjguiInternalRendererComposableNode *node = &slot->node;
    uint32_t count = node->clipConstraintCount;
    if (count > 4u) count = 0u;
    int hasRounded = 0;
    if (count == 0u) {
        if (node->clipWidth > 0 && node->clipHeight > 0 && node->clipCornerRadius > 0.0) {
            hasRounded = 1;
        }
    } else {
        for (uint32_t index = 0u; index < count; index += 1u) {
            double radius = 0.0;
            switch (index) {
                case 0u: radius = node->clip0CornerRadius; break;
                case 1u: radius = node->clip1CornerRadius; break;
                case 2u: radius = node->clip2CornerRadius; break;
                default: radius = node->clip3CornerRadius; break;
            }
            if (radius > 0.0) hasRounded = 1;
        }
    }
    if (!hasRounded) return 0;
    CjguiLinuxPoint2D polygonA[CJGUI_LINUX_CLIP_POINT_CAPACITY];
    CjguiLinuxPoint2D polygonB[CJGUI_LINUX_CLIP_POINT_CAPACITY];
    CjguiLinuxPoint2D *current = polygonA;
    CjguiLinuxPoint2D *next = polygonB;
    current[0].x = left;  current[0].y = top;
    current[1].x = right; current[1].y = top;
    current[2].x = right; current[2].y = bottom;
    current[3].x = left;  current[3].y = bottom;
    uint32_t currentCount = 4u;
    for (uint32_t index = 0u; index < (count == 0u ? 1u : count); index += 1u) {
        double clipX = 0.0, clipY = 0.0, clipWidth = 0.0, clipHeight = 0.0;
        double radius = 0.0;
        double ownerX = 0.0, ownerY = 0.0;
        if (count == 0u) {
            clipX = (double)node->clipX; clipY = (double)node->clipY;
            clipWidth = (double)node->clipWidth; clipHeight = (double)node->clipHeight;
            radius = node->clipCornerRadius;
        } else {
            switch (index) {
                case 0u:
                    clipX = (double)node->clip0X; clipY = (double)node->clip0Y;
                    clipWidth = (double)node->clip0Width; clipHeight = (double)node->clip0Height;
                    radius = node->clip0CornerRadius;
                    if (slot->geometryPresent) { ownerX = slot->geometry.clip0X; ownerY = slot->geometry.clip0Y; }
                    break;
                case 1u:
                    clipX = (double)node->clip1X; clipY = (double)node->clip1Y;
                    clipWidth = (double)node->clip1Width; clipHeight = (double)node->clip1Height;
                    radius = node->clip1CornerRadius;
                    if (slot->geometryPresent) { ownerX = slot->geometry.clip1X; ownerY = slot->geometry.clip1Y; }
                    break;
                case 2u:
                    clipX = (double)node->clip2X; clipY = (double)node->clip2Y;
                    clipWidth = (double)node->clip2Width; clipHeight = (double)node->clip2Height;
                    radius = node->clip2CornerRadius;
                    if (slot->geometryPresent) { ownerX = slot->geometry.clip2X; ownerY = slot->geometry.clip2Y; }
                    break;
                default:
                    clipX = (double)node->clip3X; clipY = (double)node->clip3Y;
                    clipWidth = (double)node->clip3Width; clipHeight = (double)node->clip3Height;
                    radius = node->clip3CornerRadius;
                    if (slot->geometryPresent) { ownerX = slot->geometry.clip3X; ownerY = slot->geometry.clip3Y; }
                    break;
            }
        }
        if (!(clipWidth > 0.0) || !(clipHeight > 0.0) || !(radius > 0.0)) continue;
        CjguiLinuxPoint2D outline[4u * CJGUI_LINUX_RADIUS_SEGMENTS];
        uint32_t outlineCount = cjgui_linux_rounded_outline(
            (clipX + ownerX) * deviceScale, (clipY + ownerY) * deviceScale,
            clipWidth * deviceScale, clipHeight * deviceScale,
            radius * deviceScale, radius * deviceScale, radius * deviceScale, radius * deviceScale,
            outline, (uint32_t)(sizeof(outline) / sizeof(outline[0])));
        CjguiLinuxClipPlane planes[4u * CJGUI_LINUX_RADIUS_SEGMENTS + 4u];
        uint32_t planeCount = cjgui_linux_point_polygon_planes(
            outline, outlineCount, planes, (uint32_t)(sizeof(planes) / sizeof(planes[0])));
        if (planeCount == 0u) continue;
        for (uint32_t plane = 0u; plane < planeCount; plane += 1u) {
            currentCount = cjgui_linux_clip_point_polygon_plane(current, currentCount, next,
                                                                &planes[plane]);
            if (currentCount < 3u) {
                memset(out, 0, sizeof(*out));
                out->empty = 1;
                return 0;
            }
            CjguiLinuxPoint2D *swap = current;
            current = next;
            next = swap;
        }
    }
    out->count = cjgui_linux_point_polygon_planes(current, currentCount, out->planes,
                                                  CJGUI_LINUX_CLIP_PLANE_CAPACITY);
    if (out->count == 0u) {
        out->empty = 1;
        return 0;
    }
    out->active = 1;
    return 1;
}
