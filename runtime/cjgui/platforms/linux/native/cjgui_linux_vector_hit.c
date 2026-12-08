// Vector-graphic activation geometry for the Linux bridge. The payload and the
// containment rules mirror native/cjgui_macos_vector_geometry.{h,m} and
// cjgui_macos_scene_geometry.m (CjguiComposableVectorContainsPoint): fill area
// for ellipses and simple polygons, stroke band otherwise, and never the node
// bounding box. Invalid payloads fail closed so a malformed declaration cannot
// widen the hit area.

#include "cjgui_linux_vector_hit.h"

#include <math.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

enum {
    CJGUI_LINUX_VECTOR_LINE = 1,
    CJGUI_LINUX_VECTOR_POLYLINE = 2,
    CJGUI_LINUX_VECTOR_ELLIPSE = 3,
    CJGUI_LINUX_VECTOR_SIMPLE_POLYGON = 4,
    CJGUI_LINUX_VECTOR_CAP_BUTT = 1,
    CJGUI_LINUX_VECTOR_CAP_ROUND = 2,
    CJGUI_LINUX_VECTOR_CAP_SQUARE = 3,
    CJGUI_LINUX_VECTOR_JOIN_MITER = 1,
    CJGUI_LINUX_VECTOR_JOIN_ROUND = 3,
};

static const double cjgui_linux_vector_epsilon = 1.0e-9;

static int cjgui_linux_vector_next(const char **cursor, double *out) {
    const char *text = *cursor;
    if (!text || text[0] == '\0') return 0;
    char *end = NULL;
    double value = strtod(text, &end);
    if (end == text || !isfinite(value)) return 0;
    if (*end == ';') {
        *cursor = end + 1;
    } else if (*end == '\0') {
        *cursor = end;
    } else {
        return 0;
    }
    *out = value;
    return 1;
}

static int cjgui_linux_vector_next_uint(const char **cursor, unsigned *out, unsigned limit) {
    double value = 0.0;
    if (!cjgui_linux_vector_next(cursor, &value)) return 0;
    if (value < 0.0 || value > (double)limit || value != floor(value)) return 0;
    *out = (unsigned)value;
    return 1;
}

static int cjgui_linux_vector_unit(double value) {
    return isfinite(value) && value >= 0.0 && value <= 1.0;
}

static int cjgui_linux_vector_parse(const char *payload, CjguiLinuxVectorGeometry *geometry) {
    if (!payload || strncmp(payload, "cg1;", 4) != 0) return 0;
    const char *cursor = payload + 4;
    unsigned count = 0u;
    if (!cjgui_linux_vector_next_uint(&cursor, &geometry->kind, 4u) ||
        !cjgui_linux_vector_next(&cursor, &geometry->viewBoxWidth) ||
        !cjgui_linux_vector_next(&cursor, &geometry->viewBoxHeight) ||
        !cjgui_linux_vector_next(&cursor, &geometry->strokeWidth) ||
        !cjgui_linux_vector_next_uint(&cursor, &geometry->cap, 3u) ||
        !cjgui_linux_vector_next_uint(&cursor, &geometry->join, 3u)) return 0;
    if (!cjgui_linux_vector_next(&cursor, &geometry->fillRed) ||
        !cjgui_linux_vector_next(&cursor, &geometry->fillGreen) ||
        !cjgui_linux_vector_next(&cursor, &geometry->fillBlue) ||
        !cjgui_linux_vector_next(&cursor, &geometry->fillAlpha) ||
        !cjgui_linux_vector_next(&cursor, &geometry->strokeRed) ||
        !cjgui_linux_vector_next(&cursor, &geometry->strokeGreen) ||
        !cjgui_linux_vector_next(&cursor, &geometry->strokeBlue) ||
        !cjgui_linux_vector_next(&cursor, &geometry->strokeAlpha) ||
        !cjgui_linux_vector_next(&cursor, &geometry->centerX) ||
        !cjgui_linux_vector_next(&cursor, &geometry->centerY) ||
        !cjgui_linux_vector_next(&cursor, &geometry->radiusX) ||
        !cjgui_linux_vector_next(&cursor, &geometry->radiusY) ||
        !cjgui_linux_vector_next_uint(&cursor, &count, CJGUI_LINUX_VECTOR_MAX_POINTS)) return 0;
    geometry->pointCount = count;
    if (geometry->kind < CJGUI_LINUX_VECTOR_LINE || geometry->kind > CJGUI_LINUX_VECTOR_SIMPLE_POLYGON ||
        geometry->join < CJGUI_LINUX_VECTOR_JOIN_MITER || geometry->join > CJGUI_LINUX_VECTOR_JOIN_ROUND ||
        geometry->viewBoxWidth <= 0.0 || geometry->viewBoxHeight <= 0.0 || geometry->strokeWidth < 0.0 ||
        !cjgui_linux_vector_unit(geometry->fillRed) || !cjgui_linux_vector_unit(geometry->fillGreen) ||
        !cjgui_linux_vector_unit(geometry->fillBlue) || !cjgui_linux_vector_unit(geometry->fillAlpha) ||
        !cjgui_linux_vector_unit(geometry->strokeRed) || !cjgui_linux_vector_unit(geometry->strokeGreen) ||
        !cjgui_linux_vector_unit(geometry->strokeBlue) || !cjgui_linux_vector_unit(geometry->strokeAlpha)) return 0;
    for (unsigned index = 0u; index < count; index += 1u) {
        CjguiLinuxVectorPoint point;
        if (!cjgui_linux_vector_next(&cursor, &point.x) ||
            !cjgui_linux_vector_next(&cursor, &point.y)) return 0;
        if (point.x < 0.0 || point.x > geometry->viewBoxWidth ||
            point.y < 0.0 || point.y > geometry->viewBoxHeight) return 0;
        geometry->points[index] = point;
    }
    if (cursor[0] != '\0') return 0;
    const int fillVisible = geometry->fillAlpha > 0.0;
    const int strokeVisible = geometry->strokeAlpha > 0.0;
    if ((strokeVisible && geometry->strokeWidth <= 0.0) || (!fillVisible && !strokeVisible)) return 0;
    if (geometry->kind == CJGUI_LINUX_VECTOR_ELLIPSE) {
        if (count != 1u || geometry->radiusX <= 0.0 || geometry->radiusY <= 0.0) return 0;
        if (geometry->centerX - geometry->radiusX < 0.0 || geometry->centerY - geometry->radiusY < 0.0 ||
            geometry->centerX + geometry->radiusX > geometry->viewBoxWidth ||
            geometry->centerY + geometry->radiusY > geometry->viewBoxHeight) return 0;
        return 1;
    }
    if ((geometry->kind == CJGUI_LINUX_VECTOR_SIMPLE_POLYGON) ? (count < 3u) : (count < 2u)) return 0;
    if (geometry->kind == CJGUI_LINUX_VECTOR_LINE && count != 2u) return 0;
    if ((geometry->kind == CJGUI_LINUX_VECTOR_LINE || geometry->kind == CJGUI_LINUX_VECTOR_POLYLINE) &&
        strokeVisible <= 0.0) return 0;
    return 1;
}

static double cjgui_linux_vector_cross(CjguiLinuxVectorPoint a, CjguiLinuxVectorPoint b,
                                       CjguiLinuxVectorPoint c) {
    return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
}

static int cjgui_linux_vector_between(double value, double first, double second) {
    const double low = first < second ? first : second;
    const double high = first < second ? second : first;
    return value >= low && value <= high;
}

static int cjgui_linux_vector_length(CjguiLinuxVectorPoint point, double *out) {
    *out = hypot(point.x, point.y);
    return isfinite(*out);
}

static int cjgui_linux_vector_near_segment(CjguiLinuxVectorPoint point, CjguiLinuxVectorPoint start,
                                           CjguiLinuxVectorPoint end, double halfWidth, unsigned cap,
                                           int startCap, int endCap) {
    if (!(halfWidth > 0.0)) return 0;
    CjguiLinuxVectorPoint direction = {end.x - start.x, end.y - start.y};
    double length = 0.0;
    if (!cjgui_linux_vector_length(direction, &length) || length <= cjgui_linux_vector_epsilon) return 0;
    direction.x /= length;
    direction.y /= length;
    const CjguiLinuxVectorPoint delta = {point.x - start.x, point.y - start.y};
    const double along = delta.x * direction.x + delta.y * direction.y;
    const double across = fabs(delta.x * -direction.y + delta.y * direction.x);
    if (along >= 0.0 && along <= length && across <= halfWidth) return 1;
    if (cap == CJGUI_LINUX_VECTOR_CAP_SQUARE) {
        if (startCap && along >= -halfWidth && along < 0.0 && across <= halfWidth) return 1;
        if (endCap && along > length && along <= length + halfWidth && across <= halfWidth) return 1;
    }
    if (cap == CJGUI_LINUX_VECTOR_CAP_ROUND) {
        double distance = 0.0;
        if (startCap && along < 0.0 && cjgui_linux_vector_length(delta, &distance) &&
            distance <= halfWidth) return 1;
        const CjguiLinuxVectorPoint endDelta = {point.x - end.x, point.y - end.y};
        if (endCap && along > length && cjgui_linux_vector_length(endDelta, &distance) &&
            distance <= halfWidth) return 1;
    }
    return 0;
}

static int cjgui_linux_vector_in_polygon(CjguiLinuxVectorPoint point,
                                         const CjguiLinuxVectorPoint *points, unsigned count) {
    if (count < 3u) return 0;
    int inside = 0;
    for (unsigned index = 0u, previous = count - 1u; index < count; previous = index, index += 1u) {
        const CjguiLinuxVectorPoint start = points[previous];
        const CjguiLinuxVectorPoint end = points[index];
        if (fabs(cjgui_linux_vector_cross(start, end, point)) <= cjgui_linux_vector_epsilon &&
            cjgui_linux_vector_between(point.x, start.x, end.x) &&
            cjgui_linux_vector_between(point.y, start.y, end.y)) return 1;
        const int crosses = (start.y > point.y) != (end.y > point.y);
        if (crosses && point.x < (end.x - start.x) * (point.y - start.y) / (end.y - start.y) + start.x) {
            inside = !inside;
        }
    }
    return inside;
}

int cjgui_linux_vector_parse_payload(const char *payload, CjguiLinuxVectorGeometry *out) {
    if (!out) return 0;
    return cjgui_linux_vector_parse(payload, out);
}

int cjgui_linux_vector_geometry_contains(const char *payload, double width, double height,
                                         double localX, double localY) {
    if (!(width > 0.0) || !(height > 0.0)) return 0;
    CjguiLinuxVectorGeometry geometry;
    if (!cjgui_linux_vector_parse(payload, &geometry)) return 0;
    const CjguiLinuxVectorPoint local = {
        localX * geometry.viewBoxWidth / width,
        localY * geometry.viewBoxHeight / height,
    };
    const int fillVisible = geometry.fillAlpha > 0.0;
    const int strokeVisible = geometry.strokeAlpha > 0.0 && geometry.strokeWidth > 0.0;
    if (geometry.kind == CJGUI_LINUX_VECTOR_ELLIPSE) {
        const double normalizedX = (local.x - geometry.centerX) / geometry.radiusX;
        const double normalizedY = (local.y - geometry.centerY) / geometry.radiusY;
        const double normalizedDistance = normalizedX * normalizedX + normalizedY * normalizedY;
        if (fillVisible && normalizedDistance <= 1.0) return 1;
        if (strokeVisible) {
            const double radial = sqrt(fmax(0.0, normalizedDistance));
            const double smallest = geometry.radiusX < geometry.radiusY ? geometry.radiusX : geometry.radiusY;
            return fabs(radial - 1.0) * smallest <= geometry.strokeWidth / 2.0;
        }
        return 0;
    }
    if (geometry.kind == CJGUI_LINUX_VECTOR_SIMPLE_POLYGON && fillVisible &&
        cjgui_linux_vector_in_polygon(local, geometry.points, geometry.pointCount)) return 1;
    if (!strokeVisible || geometry.pointCount < 2u) return 0;
    const double halfWidth = geometry.strokeWidth / 2.0;
    if (geometry.kind == CJGUI_LINUX_VECTOR_SIMPLE_POLYGON) {
        for (unsigned index = 0u; index < geometry.pointCount; index += 1u) {
            const unsigned next = index + 1u == geometry.pointCount ? 0u : index + 1u;
            if (cjgui_linux_vector_near_segment(local, geometry.points[index], geometry.points[next],
                                                halfWidth, CJGUI_LINUX_VECTOR_CAP_BUTT, 0, 0)) return 1;
        }
        return 0;
    }
    for (unsigned index = 0u; index + 1u < geometry.pointCount; index += 1u) {
        if (cjgui_linux_vector_near_segment(local, geometry.points[index], geometry.points[index + 1u],
                                            halfWidth, geometry.cap, index == 0u,
                                            index + 2u == geometry.pointCount)) return 1;
    }
    return 0;
}
