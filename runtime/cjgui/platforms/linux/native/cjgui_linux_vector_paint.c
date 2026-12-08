// CPU tessellation for composable vector graphics, mirroring
// native/cjgui_macos_vector_geometry.m: fill triangles plus stroke segments,
// joins and caps are prepared in viewBox space and then mapped by the accepted
// node rect, so a non-uniform node scale stretches the stroke exactly like the
// macOS vertex shader does. The scene painter supplies the triangle sink and
// keeps vertex submission and clipping.

#include "cjgui_linux_vector_paint.h"

#include <math.h>
#include <stddef.h>

static const double cjgui_linux_vector_pi = 3.14159265358979323846;
// 与 macOS CjguiComposableVectorMiterLimit 相同：斜接外伸超过 4 倍半线宽时
// 回退为与 BEVEL 相同的三角形。
static const double cjgui_linux_vector_miter_limit = 4.0;

typedef struct CjguiLinuxVectorPaint {
    const CjguiLinuxVectorGeometry *geometry;
    CjguiLinuxVectorTriangleSink sink;
    void *context;
    double left;
    double top;
    double width;
    double height;
    int fill;
} CjguiLinuxVectorPaint;

static CjguiLinuxPoint2D cjgui_linux_vector_map(const CjguiLinuxVectorPaint *paint, double x, double y) {
    CjguiLinuxPoint2D point;
    point.x = paint->left + x * paint->width / paint->geometry->viewBoxWidth;
    point.y = paint->top + y * paint->height / paint->geometry->viewBoxHeight;
    return point;
}

static void cjgui_linux_vector_local_points(const CjguiLinuxVectorGeometry *geometry,
                                            CjguiLinuxPoint2D *out) {
    for (unsigned index = 0u; index < geometry->pointCount; index += 1u) {
        out[index].x = geometry->points[index].x;
        out[index].y = geometry->points[index].y;
    }
}

static CjguiLinuxPoint2D cjgui_linux_vector_sub(CjguiLinuxPoint2D a, CjguiLinuxPoint2D b) {
    CjguiLinuxPoint2D out = { a.x - b.x, a.y - b.y };
    return out;
}

static CjguiLinuxPoint2D cjgui_linux_vector_add(CjguiLinuxPoint2D a, CjguiLinuxPoint2D b) {
    CjguiLinuxPoint2D out = { a.x + b.x, a.y + b.y };
    return out;
}

static CjguiLinuxPoint2D cjgui_linux_vector_scaled(CjguiLinuxPoint2D a, double k) {
    CjguiLinuxPoint2D out = { a.x * k, a.y * k };
    return out;
}

static int cjgui_linux_vector_direction(CjguiLinuxPoint2D start, CjguiLinuxPoint2D end,
                                        CjguiLinuxPoint2D *out) {
    double dx = end.x - start.x;
    double dy = end.y - start.y;
    double length = sqrt(dx * dx + dy * dy);
    if (!(length > 1e-9)) return 0;
    out->x = dx / length;
    out->y = dy / length;
    return 1;
}

// macOS CjguiComposableVectorLineIntersection 的同一算式。
static int cjgui_linux_vector_line_intersection(CjguiLinuxPoint2D point, CjguiLinuxPoint2D direction,
                                                CjguiLinuxPoint2D otherPoint,
                                                CjguiLinuxPoint2D otherDirection,
                                                CjguiLinuxPoint2D *out) {
    if (out == NULL) return 0;
    double denominator = direction.x * otherDirection.y - direction.y * otherDirection.x;
    if (fabs(denominator) <= 1e-9) return 0;
    CjguiLinuxPoint2D difference = cjgui_linux_vector_sub(otherPoint, point);
    double ratio = (difference.x * otherDirection.y - difference.y * otherDirection.x) / denominator;
    *out = cjgui_linux_vector_add(point, cjgui_linux_vector_scaled(direction, ratio));
    return isfinite(out->x) && isfinite(out->y);
}

static double cjgui_linux_vector_length(CjguiLinuxPoint2D point) {
    return sqrt(point.x * point.x + point.y * point.y);
}

static void cjgui_linux_vector_triangle(CjguiLinuxVectorPaint *paint,
                                        CjguiLinuxPoint2D a, CjguiLinuxPoint2D b, CjguiLinuxPoint2D c) {
    CjguiLinuxPoint2D local[3] = {
        cjgui_linux_vector_map(paint, a.x, a.y),
        cjgui_linux_vector_map(paint, b.x, b.y),
        cjgui_linux_vector_map(paint, c.x, c.y),
    };
    const CjguiLinuxVectorGeometry *geometry = paint->geometry;
    double red = paint->fill ? geometry->fillRed : geometry->strokeRed;
    double green = paint->fill ? geometry->fillGreen : geometry->strokeGreen;
    double blue = paint->fill ? geometry->fillBlue : geometry->strokeBlue;
    double alpha = paint->fill ? geometry->fillAlpha : geometry->strokeAlpha;
    paint->sink(paint->context, local, red, green, blue, alpha);
}

static void cjgui_linux_vector_quad(CjguiLinuxVectorPaint *paint,
                                    CjguiLinuxPoint2D a, CjguiLinuxPoint2D b,
                                    CjguiLinuxPoint2D c, CjguiLinuxPoint2D d) {
    cjgui_linux_vector_triangle(paint, a, b, c);
    cjgui_linux_vector_triangle(paint, c, b, d);
}

static void cjgui_linux_vector_stroke_segment(CjguiLinuxVectorPaint *paint,
                                              CjguiLinuxPoint2D start, CjguiLinuxPoint2D end,
                                              double halfWidth) {
    CjguiLinuxPoint2D direction;
    if (!(halfWidth > 0.0) || !cjgui_linux_vector_direction(start, end, &direction)) return;
    CjguiLinuxPoint2D normal = { -direction.y * halfWidth, direction.x * halfWidth };
    cjgui_linux_vector_quad(paint, cjgui_linux_vector_add(start, normal),
                            cjgui_linux_vector_sub(start, normal),
                            cjgui_linux_vector_add(end, normal),
                            cjgui_linux_vector_sub(end, normal));
}

static void cjgui_linux_vector_stroke_join(CjguiLinuxVectorPaint *paint,
                                           CjguiLinuxPoint2D previous, CjguiLinuxPoint2D current,
                                           CjguiLinuxPoint2D next, double halfWidth) {
    CjguiLinuxPoint2D beforeDirection, afterDirection;
    if (!(halfWidth > 0.0) ||
        !cjgui_linux_vector_direction(previous, current, &beforeDirection) ||
        !cjgui_linux_vector_direction(current, next, &afterDirection)) return;
    double turn = beforeDirection.x * afterDirection.y - beforeDirection.y * afterDirection.x;
    if (fabs(turn) <= 1e-9) return;
    CjguiLinuxPoint2D beforeNormal = { -beforeDirection.y * halfWidth, beforeDirection.x * halfWidth };
    CjguiLinuxPoint2D afterNormal = { -afterDirection.y * halfWidth, afterDirection.x * halfWidth };
    CjguiLinuxPoint2D outerBefore = turn > 0.0 ? cjgui_linux_vector_sub(current, beforeNormal)
                                               : cjgui_linux_vector_add(current, beforeNormal);
    CjguiLinuxPoint2D outerAfter = turn > 0.0 ? cjgui_linux_vector_sub(current, afterNormal)
                                              : cjgui_linux_vector_add(current, afterNormal);
    if (paint->geometry->join == 3u) {
        double startAngle = atan2(outerBefore.y - current.y, outerBefore.x - current.x);
        double endAngle = atan2(outerAfter.y - current.y, outerAfter.x - current.x);
        double delta = endAngle - startAngle;
        if (turn > 0.0) {
            while (delta < 0.0) delta += 2.0 * cjgui_linux_vector_pi;
        } else {
            while (delta > 0.0) delta -= 2.0 * cjgui_linux_vector_pi;
        }
        double segments = ceil(fabs(delta) / (cjgui_linux_vector_pi / 6.0));
        if (segments < 1.0) segments = 1.0;
        if (segments > 8.0) segments = 8.0;
        CjguiLinuxPoint2D previousArc = outerBefore;
        for (int index = 1; index <= (int)segments; index += 1) {
            double angle = startAngle + delta * (double)index / segments;
            CjguiLinuxPoint2D currentArc = { current.x + cos(angle) * halfWidth,
                                            current.y + sin(angle) * halfWidth };
            cjgui_linux_vector_triangle(paint, current, previousArc, currentArc);
            previousArc = currentArc;
        }
        return;
    }
    if (paint->geometry->join == 1u) {
        CjguiLinuxPoint2D miter;
        if (cjgui_linux_vector_line_intersection(outerBefore, beforeDirection, outerAfter,
                                                 afterDirection, &miter) &&
            cjgui_linux_vector_length(cjgui_linux_vector_sub(miter, current)) <=
                halfWidth * cjgui_linux_vector_miter_limit) {
            cjgui_linux_vector_triangle(paint, outerBefore, miter, outerAfter);
            return;
        }
    }
    cjgui_linux_vector_triangle(paint, current, outerBefore, outerAfter);
}

static void cjgui_linux_vector_stroke_cap(CjguiLinuxVectorPaint *paint,
                                          CjguiLinuxPoint2D center, CjguiLinuxPoint2D direction,
                                          int startCap, double halfWidth) {
    if (!(halfWidth > 0.0) || paint->geometry->cap == 1u) return;
    CjguiLinuxPoint2D outward = startCap ? cjgui_linux_vector_scaled(direction, -1.0) : direction;
    if (paint->geometry->cap == 3u) {
        CjguiLinuxPoint2D pushed = cjgui_linux_vector_add(center, cjgui_linux_vector_scaled(outward, halfWidth));
        cjgui_linux_vector_stroke_segment(paint, pushed, center, halfWidth);
        return;
    }
    double base = atan2(outward.y, outward.x);
    CjguiLinuxPoint2D prior = { center.x + cos(base - cjgui_linux_vector_pi / 2.0) * halfWidth,
                               center.y + sin(base - cjgui_linux_vector_pi / 2.0) * halfWidth };
    for (int index = 1; index <= 8; index += 1) {
        double angle = base - cjgui_linux_vector_pi / 2.0 + cjgui_linux_vector_pi * (double)index / 8.0;
        CjguiLinuxPoint2D next = { center.x + cos(angle) * halfWidth,
                                  center.y + sin(angle) * halfWidth };
        cjgui_linux_vector_triangle(paint, center, prior, next);
        prior = next;
    }
}

static void cjgui_linux_vector_open_stroke(CjguiLinuxVectorPaint *paint) {
    const CjguiLinuxVectorGeometry *geometry = paint->geometry;
    if (geometry->pointCount < 2u || geometry->strokeWidth <= 0.0) return;
    CjguiLinuxPoint2D points[CJGUI_LINUX_VECTOR_MAX_POINTS];
    cjgui_linux_vector_local_points(geometry, points);
    double halfWidth = geometry->strokeWidth / 2.0;
    for (unsigned index = 0u; index + 1u < geometry->pointCount; index += 1u) {
        cjgui_linux_vector_stroke_segment(paint, points[index], points[index + 1u], halfWidth);
    }
    for (unsigned index = 1u; index + 1u < geometry->pointCount; index += 1u) {
        cjgui_linux_vector_stroke_join(paint, points[index - 1u], points[index],
                                       points[index + 1u], halfWidth);
    }
    CjguiLinuxPoint2D firstDirection, lastDirection;
    if (cjgui_linux_vector_direction(points[0], points[1], &firstDirection)) {
        cjgui_linux_vector_stroke_cap(paint, points[0], firstDirection, 1, halfWidth);
    }
    if (cjgui_linux_vector_direction(points[geometry->pointCount - 2u],
                                     points[geometry->pointCount - 1u], &lastDirection)) {
        cjgui_linux_vector_stroke_cap(paint, points[geometry->pointCount - 1u],
                                      lastDirection, 0, halfWidth);
    }
}

static void cjgui_linux_vector_closed_stroke(CjguiLinuxVectorPaint *paint,
                                             const CjguiLinuxPoint2D *points, unsigned count) {
    if (points == NULL || count < 3u || paint->geometry->strokeWidth <= 0.0) return;
    double halfWidth = paint->geometry->strokeWidth / 2.0;
    for (unsigned index = 0u; index < count; index += 1u) {
        unsigned next = index + 1u == count ? 0u : index + 1u;
        cjgui_linux_vector_stroke_segment(paint, points[index], points[next], halfWidth);
    }
    for (unsigned index = 0u; index < count; index += 1u) {
        unsigned previous = index == 0u ? count - 1u : index - 1u;
        unsigned next = index + 1u == count ? 0u : index + 1u;
        cjgui_linux_vector_stroke_join(paint, points[previous], points[index], points[next], halfWidth);
    }
}

static double cjgui_linux_vector_cross3(CjguiLinuxPoint2D a, CjguiLinuxPoint2D b, CjguiLinuxPoint2D c) {
    return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
}

static int cjgui_linux_vector_point_in_triangle(CjguiLinuxPoint2D point, CjguiLinuxPoint2D a,
                                                CjguiLinuxPoint2D b, CjguiLinuxPoint2D c, double winding) {
    double first = cjgui_linux_vector_cross3(a, b, point) * winding;
    double second = cjgui_linux_vector_cross3(b, c, point) * winding;
    double third = cjgui_linux_vector_cross3(c, a, point) * winding;
    return first >= -1e-9 && second >= -1e-9 && third >= -1e-9;
}

// Ear clipping for the same bounded simple polygons the macOS preparation
// triangulates; fill triangles take the polygon winding.
static void cjgui_linux_vector_fill_polygon(CjguiLinuxVectorPaint *paint,
                                            const CjguiLinuxPoint2D *points, unsigned count) {
    if (points == NULL || count < 3u || count > CJGUI_LINUX_VECTOR_MAX_POINTS) return;
    double signedArea = 0.0;
    for (unsigned index = 0u; index < count; index += 1u) {
        unsigned next = index + 1u == count ? 0u : index + 1u;
        signedArea += points[index].x * points[next].y - points[next].x * points[index].y;
    }
    if (fabs(signedArea) <= 1e-9) return;
    double winding = signedArea > 0.0 ? 1.0 : -1.0;
    unsigned remaining[CJGUI_LINUX_VECTOR_MAX_POINTS];
    unsigned remainingCount = count;
    for (unsigned index = 0u; index < count; index += 1u) remaining[index] = index;
    while (remainingCount > 3u) {
        int found = 0;
        for (unsigned position = 0u; position < remainingCount; position += 1u) {
            unsigned before = position == 0u ? remainingCount - 1u : position - 1u;
            unsigned after = position + 1u == remainingCount ? 0u : position + 1u;
            CjguiLinuxPoint2D a = points[remaining[before]];
            CjguiLinuxPoint2D b = points[remaining[position]];
            CjguiLinuxPoint2D c = points[remaining[after]];
            if (cjgui_linux_vector_cross3(a, b, c) * winding <= 1e-9) continue;
            int contains = 0;
            for (unsigned candidate = 0u; candidate < remainingCount; candidate += 1u) {
                unsigned index = remaining[candidate];
                if (index == remaining[before] || index == remaining[position] || index == remaining[after]) continue;
                if (cjgui_linux_vector_point_in_triangle(points[index], a, b, c, winding)) {
                    contains = 1;
                    break;
                }
            }
            if (contains) continue;
            cjgui_linux_vector_triangle(paint, a, b, c);
            for (unsigned shift = position; shift + 1u < remainingCount; shift += 1u) {
                remaining[shift] = remaining[shift + 1u];
            }
            remainingCount -= 1u;
            found = 1;
            break;
        }
        if (!found) return;
    }
    cjgui_linux_vector_triangle(paint, points[remaining[0]], points[remaining[1]], points[remaining[2]]);
}

void cjgui_linux_vector_paint_graphic(const CjguiLinuxVectorGeometry *geometry,
                                      double left, double top, double width, double height,
                                      CjguiLinuxVectorTriangleSink sink, void *context) {
    if (geometry == NULL || sink == NULL || !(width > 0.0) || !(height > 0.0)) return;
    CjguiLinuxVectorPaint paint;
    paint.geometry = geometry;
    paint.sink = sink;
    paint.context = context;
    paint.left = left;
    paint.top = top;
    paint.width = width;
    paint.height = height;
    paint.fill = 1;
    if (geometry->kind == 3u) {
        CjguiLinuxPoint2D ring[32];
        CjguiLinuxPoint2D center = { geometry->centerX, geometry->centerY };
        for (unsigned index = 0u; index < 32u; index += 1u) {
            double angle = 2.0 * cjgui_linux_vector_pi * (double)index / 32.0;
            ring[index].x = geometry->centerX + cos(angle) * geometry->radiusX;
            ring[index].y = geometry->centerY + sin(angle) * geometry->radiusY;
        }
        if (geometry->fillAlpha > 0.0) {
            for (unsigned index = 0u; index < 32u; index += 1u) {
                unsigned next = index + 1u == 32u ? 0u : index + 1u;
                cjgui_linux_vector_triangle(&paint, center, ring[index], ring[next]);
            }
        }
        paint.fill = 0;
        if (geometry->strokeAlpha > 0.0) cjgui_linux_vector_closed_stroke(&paint, ring, 32u);
        return;
    }
    if (geometry->kind == 4u) {
        CjguiLinuxPoint2D points[CJGUI_LINUX_VECTOR_MAX_POINTS];
        cjgui_linux_vector_local_points(geometry, points);
        if (geometry->fillAlpha > 0.0) {
            cjgui_linux_vector_fill_polygon(&paint, points, geometry->pointCount);
        }
        paint.fill = 0;
        if (geometry->strokeAlpha > 0.0) {
            cjgui_linux_vector_closed_stroke(&paint, points, geometry->pointCount);
        }
        return;
    }
    paint.fill = 0;
    if (geometry->strokeAlpha > 0.0) cjgui_linux_vector_open_stroke(&paint);
}
