#pragma once

#define CJGUI_LINUX_VECTOR_MAX_POINTS 12u

typedef struct CjguiLinuxVectorPoint {
    double x;
    double y;
} CjguiLinuxVectorPoint;

// Parsed "cg1;..." transport geometry. Coordinates stay in the payload's
// viewBox space; painters scale them by the node's accepted width/height.
typedef struct CjguiLinuxVectorGeometry {
    unsigned kind;
    unsigned pointCount;
    unsigned cap;
    unsigned join;
    double viewBoxWidth;
    double viewBoxHeight;
    double strokeWidth;
    double fillRed;
    double fillGreen;
    double fillBlue;
    double fillAlpha;
    double strokeRed;
    double strokeGreen;
    double strokeBlue;
    double strokeAlpha;
    double centerX;
    double centerY;
    double radiusX;
    double radiusY;
    CjguiLinuxVectorPoint points[CJGUI_LINUX_VECTOR_MAX_POINTS];
} CjguiLinuxVectorGeometry;

// Point containment for one composable vector-graphic node in the node's
// logical local coordinates. `payload` is the bounded "cg1;..." transport
// string carried by the node value (composable_vector_graphics.cj). Returns 1
// only when the point lies inside the accepted geometry (fill area or stroke
// band), mirroring the macOS activation contract that ignores the bounding
// box; a missing or invalid payload fails closed.
int cjgui_linux_vector_geometry_contains(const char *payload, double width, double height,
                                         double localX, double localY);

// Same bounded parser used by containment and painting. Returns 1 only for a
// valid payload accepted by the shared declaration rules (kinds, point counts,
// unit colors and visible paint).
int cjgui_linux_vector_parse_payload(const char *payload, CjguiLinuxVectorGeometry *out);
