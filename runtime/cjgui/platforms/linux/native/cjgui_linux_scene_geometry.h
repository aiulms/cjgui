#ifndef CJGUI_LINUX_SCENE_GEOMETRY_H
#define CJGUI_LINUX_SCENE_GEOMETRY_H

#include "cjgui_linux_scene.h"

// ---------------------------------------------------------------- paint transform
//
// `rotateDegrees` (ABI 5) and the geometry sidecar's `scaleX/scaleY` are
// paint-only: layout (`node.x/y`, `node.width/height`), ancestor clipping and
// hit testing keep the unrotated rectangle; only this node's own vertices move,
// around the centre of its own visual rect. Order matches macOS
// (`CjguiComposableMetalRotation`): scale first, then rotate, both about the
// same centre. Identity (angle 0, scale 1/1) leaves `active` at 0, which is the
// exact legacy path: no new arithmetic touches the vertex stream.
typedef struct CjguiLinuxPaintTransform {
    int active;
    double centerX;   // device pixels, visual-rect centre
    double centerY;
    double scaleX;
    double scaleY;
    double cosValue;
    double sinValue;
} CjguiLinuxPaintTransform;

// A rounded ancestor clip is an intersection of convex rounded rectangles.
// The intersection is clipped down to one convex aperture polygon and then
// applied as inward half-planes (`n·p >= d`) to every primitive of the node:
// backgrounds, glyph quads and image quads share the same aperture, so a
// rectangle can never stand in for a rounded clip.
#define CJGUI_LINUX_CLIP_POINT_CAPACITY 256u
#define CJGUI_LINUX_CLIP_PLANE_CAPACITY 192u
#define CJGUI_LINUX_RADIUS_SEGMENTS 8u

typedef struct CjguiLinuxPoint2D {
    double x;
    double y;
} CjguiLinuxPoint2D;

typedef struct CjguiLinuxClipPlane {
    double nx;
    double ny;
    double d;
} CjguiLinuxClipPlane;

typedef struct CjguiLinuxClipAperture {
    CjguiLinuxClipPlane planes[CJGUI_LINUX_CLIP_PLANE_CAPACITY];
    uint32_t count;
    int active;
    // active == 0 can mean "no rounded ancestor" or "rounded ancestors do not
    // intersect". The latter must paint nothing; callers use this bit instead
    // of treating the empty aperture as an absent clip.
    int empty;
} CjguiLinuxClipAperture;

__attribute__((visibility("hidden")))
uint32_t cjgui_linux_rounded_outline(double x, double y, double width, double height,
                                            double topLeft, double topRight,
                                            double bottomRight, double bottomLeft,
                                            CjguiLinuxPoint2D *out, uint32_t capacity);

__attribute__((visibility("hidden")))
void cjgui_linux_paint_transform_point(const CjguiLinuxPaintTransform *transform, double x, double y,
                                              double *outX, double *outY);

__attribute__((visibility("hidden")))
double cjgui_linux_slot_translate_x(const CjguiLinuxNodeSlot *slot);

__attribute__((visibility("hidden")))
double cjgui_linux_slot_translate_y(const CjguiLinuxNodeSlot *slot);

__attribute__((visibility("hidden")))
CjguiLinuxPaintTransform cjgui_linux_slot_paint_transform(const CjguiLinuxNodeSlot *slot,
                                                                 double deviceScale);

__attribute__((visibility("hidden")))
int cjgui_linux_slot_transform_reaches_clip(const CjguiLinuxPaintTransform *transform,
                                                   double width, double height,
                                                   double clipLeft, double clipTop,
                                                   double clipRight, double clipBottom);

__attribute__((visibility("hidden")))
int cjgui_linux_slot_clip_bounds(const CjguiLinuxNodeSlot *slot, double deviceScale,
                                        double drawableWidth, double drawableHeight,
                                        double *outLeft, double *outTop,
                                        double *outRight, double *outBottom);

__attribute__((visibility("hidden")))
int cjgui_linux_slot_clip_aperture(const CjguiLinuxNodeSlot *slot, double deviceScale,
                                          double left, double top, double right, double bottom,
                                          CjguiLinuxClipAperture *out);

#endif
