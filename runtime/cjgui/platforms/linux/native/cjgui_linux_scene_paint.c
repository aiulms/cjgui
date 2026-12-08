#include "cjgui_linux_scene_paint.h"
#include "cjgui_linux_scene_geometry.h"
#include "cjgui_linux_styled_runs.h"
#include "cjgui_linux_util.h"
#include "cjgui_linux_vector_hit.h"
#include "cjgui_linux_vector_paint.h"

#include <math.h>
#include <stdio.h>

typedef struct CjguiLinuxPaintPoint CjguiLinuxPaintPoint;

// 场景分组（effectGroup 有效组不透明度）上限。超过上限的组按内联处理，
// 不做逐节点 alpha 近似。
#define CJGUI_LINUX_SCENE_GROUP_LEVELS 4u

// 字段顺序与 CjguiLinuxGpuSegment 一致：提交时按同布局直接转换。
typedef struct CjguiLinuxDrawSegment {
    uint32_t firstVertex;
    uint32_t vertexCount;
    uint32_t kind;        // 0 = 图集，1 = 图片槽，2 = 组合成
    uint32_t imageSlot;   // UINT32_MAX = 字形图集
    uint32_t passGroup;   // UINT32_MAX = 场景 pass，否则组索引
    uint32_t sourceGroup; // kind 2：被合成的组索引
} CjguiLinuxDrawSegment;


typedef struct CjguiLinuxDrawGroup {
    uint32_t parent;      // UINT32_MAX = 根级组
} CjguiLinuxDrawGroup;
_Static_assert(sizeof(CjguiLinuxDrawSegment) == sizeof(CjguiLinuxGpuSegment),
               "frame draw segment must match the GPU segment layout");
_Static_assert(sizeof(CjguiLinuxDrawGroup) == sizeof(CjguiLinuxGpuGroup),
               "frame draw group must match the GPU group layout");

typedef struct CjguiLinuxVertexBuilder {
    CjguiLinuxGpuVertex *vertices;
    uint32_t count;
    uint32_t capacity;
    int failed;
    // 一次绘制可能交替使用字形图集和多个图片纹理；按产生顺序分段，
    // 结算时逐段选择 draw_triangles / draw_image_triangles。分段表与字形
    // 结果缓冲都放在堆上：native 帧函数运行在共同层调用栈上，不能把
    // 几十 KB 的临时数组压进该栈。
    uint32_t desiredSlot;
    CjguiLinuxDrawSegment *segments;
    uint32_t segmentCount;
    uint32_t segmentCapacity;
    CjguiLinuxTextQuad *textQuads;
    CjguiLinuxStyledQuad *styledQuads;
    CjguiLinuxStyledSpan *styledSpans;
    // Heap-resident ping-pong buffers for plane clipping. They are reused by
    // every primitive in the frame and deliberately kept off the Cangjie
    // call stack (the same reason textQuads lives here).
    CjguiLinuxPaintPoint *clipA;
    CjguiLinuxPaintPoint *clipB;
    // 组结构：groups 按先序保存父索引；groupStack 是当前活跃组路径。
    CjguiLinuxDrawGroup *groups;
    uint32_t groupCount;
    uint32_t groupCapacity;
    uint32_t groupStack[CJGUI_LINUX_SCENE_GROUP_LEVELS];
    uint32_t groupDepth;
    uint32_t activeGroup;  // UINT32_MAX = 场景
    int groupFailed;
} CjguiLinuxVertexBuilder;

static void cjgui_linux_builder_release(CjguiLinuxVertexBuilder *builder) {
    free(builder->vertices);
    free(builder->segments);
    free(builder->groups);
    free(builder->textQuads);
    free(builder->styledQuads);
    free(builder->styledSpans);
    free(builder->clipA);
    free(builder->clipB);
    memset(builder, 0, sizeof(*builder));
}

static int cjgui_linux_builder_open_segment(CjguiLinuxVertexBuilder *builder, uint32_t kind,
                                           uint32_t imageSlot, uint32_t passGroup,
                                           uint32_t sourceGroup) {
    if (builder->failed) return 0;
    uint32_t last = builder->segmentCount;
    if (last >= builder->segmentCapacity) {
        uint32_t next = builder->segmentCapacity ? builder->segmentCapacity * 2u : 64u;
        CjguiLinuxDrawSegment *grown = (CjguiLinuxDrawSegment *)realloc(
            builder->segments, sizeof(CjguiLinuxDrawSegment) * (size_t)next);
        if (grown == NULL) {
            builder->failed = 1;
            return 0;
        }
        builder->segments = grown;
        builder->segmentCapacity = next;
    }
    builder->segments[last].firstVertex = builder->count;
    builder->segments[last].vertexCount = 0u;
    builder->segments[last].imageSlot = imageSlot;
    builder->segments[last].kind = kind;
    builder->segments[last].passGroup = passGroup;
    builder->segments[last].sourceGroup = sourceGroup;
    builder->segmentCount += 1u;
    return 1;
}

static int cjgui_linux_builder_touch(CjguiLinuxVertexBuilder *builder) {
    if (builder->failed) return 0;
    uint32_t last = builder->segmentCount;
    uint32_t kind = builder->desiredSlot != UINT32_MAX ? 1u : 0u;
    if (last > 0u && builder->segments[last - 1u].imageSlot == builder->desiredSlot &&
        builder->segments[last - 1u].kind == kind &&
        builder->segments[last - 1u].passGroup == builder->activeGroup &&
        builder->segments[last - 1u].sourceGroup == UINT32_MAX) {
        return 1;
    }
    return cjgui_linux_builder_open_segment(builder, kind, builder->desiredSlot,
                                            builder->activeGroup, UINT32_MAX);
}

// 打开一层组透明度。返回 1 表示已经开始隔离，0 表示按内联处理（深度上限或
// 分配失败），调用方据此决定是否在结束时合成。组内容仍照常绘制。
static int cjgui_linux_builder_begin_group(CjguiLinuxVertexBuilder *builder) {
    if (builder == NULL || builder->failed || builder->groupFailed) return 0;
    if (builder->groupDepth >= CJGUI_LINUX_SCENE_GROUP_LEVELS) return 0;
    if (builder->groupCount >= builder->groupCapacity) {
        uint32_t next = builder->groupCapacity ? builder->groupCapacity * 2u : 8u;
        CjguiLinuxDrawGroup *grown = (CjguiLinuxDrawGroup *)realloc(
            builder->groups, sizeof(CjguiLinuxDrawGroup) * (size_t)next);
        if (grown == NULL) {
            builder->groupFailed = 1;
            return 0;
        }
        builder->groups = grown;
        builder->groupCapacity = next;
    }
    uint32_t index = builder->groupCount;
    builder->groups[index].parent = builder->activeGroup;
    builder->groupCount += 1u;
    builder->groupStack[builder->groupDepth] = index;
    builder->groupDepth += 1u;
    builder->activeGroup = index;
    return 1;
}

// 结束一层组并用一个全屏合成四边形收尾：顶点色四通道都等于组不透明度，
// 预乘 over 混合下等价于"先把子树画进透明离屏，再整体按 alpha 合成一次"。
static void cjgui_linux_builder_end_group(CjguiLinuxVertexBuilder *builder, double opacity,
                                          double drawableWidth, double drawableHeight) {
    if (builder == NULL || builder->failed || builder->groupDepth == 0u) return;
    builder->groupDepth -= 1u;
    uint32_t index = builder->groupStack[builder->groupDepth];
    uint32_t parent = builder->groupDepth > 0u
                          ? builder->groupStack[builder->groupDepth - 1u]
                          : UINT32_MAX;
    builder->activeGroup = parent;
    if (!(drawableWidth > 0.0) || !(drawableHeight > 0.0)) return;
    if (builder->count + 6u > builder->capacity) {
        uint32_t next = builder->capacity ? builder->capacity : 4096u;
        while (next < builder->count + 6u) next *= 2u;
        CjguiLinuxGpuVertex *grown = (CjguiLinuxGpuVertex *)realloc(
            builder->vertices, sizeof(CjguiLinuxGpuVertex) * (size_t)next);
        if (grown == NULL) {
            builder->failed = 1;
            return;
        }
        builder->vertices = grown;
        builder->capacity = next;
    }
    if (!cjgui_linux_builder_open_segment(builder, 2u, UINT32_MAX, parent, index)) return;
    float o = (float)opacity;
    if (!(o >= 0.0f)) o = 0.0f;
    if (o > 1.0f) o = 1.0f;
    float w = (float)drawableWidth;
    float h = (float)drawableHeight;
    CjguiLinuxGpuVertex quad[6] = {
        { 0.0f, 0.0f, 0.0f, 0.0f, o, o, o, o },
        { w, 0.0f, 1.0f, 0.0f, o, o, o, o },
        { w, h, 1.0f, 1.0f, o, o, o, o },
        { 0.0f, 0.0f, 0.0f, 0.0f, o, o, o, o },
        { w, h, 1.0f, 1.0f, o, o, o, o },
        { 0.0f, h, 0.0f, 1.0f, o, o, o, o },
    };
    memcpy(builder->vertices + builder->count, quad, sizeof(quad));
    builder->count += 6u;
    builder->segments[builder->segmentCount - 1u].vertexCount += 6u;
}

static int cjgui_linux_builder_reserve(CjguiLinuxVertexBuilder *builder, uint32_t extra) {
    if (builder->failed) return 0;
    if (!cjgui_linux_builder_touch(builder)) return 0;
    if (builder->count + extra <= builder->capacity) {
        builder->segments[builder->segmentCount - 1u].vertexCount += extra;
        return 1;
    }
    uint32_t next = builder->capacity ? builder->capacity : 4096u;
    while (next < builder->count + extra) next *= 2u;
    CjguiLinuxGpuVertex *grown = (CjguiLinuxGpuVertex *)realloc(builder->vertices, sizeof(CjguiLinuxGpuVertex) * next);
    if (!grown) { builder->failed = 1; return 0; }
    builder->vertices = grown;
    builder->capacity = next;
    builder->segments[builder->segmentCount - 1u].vertexCount += extra;
    return 1;
}

static void cjgui_linux_builder_rect(CjguiLinuxVertexBuilder *builder, double x, double y, double width,
                                     double height, double r, double g, double b, double a) {
    if (width <= 0.0 || height <= 0.0 || builder->failed) return;
    if (!cjgui_linux_builder_reserve(builder, 6u)) return;
    // 实心几何统一取图集左上保留的白色纹素：0.5/1024 落在 2x2 白色区中心。
    const float u = 0.5f / (float)CJGUI_LINUX_TEXT_ATLAS_SIDE;
    const float v = 0.5f / (float)CJGUI_LINUX_TEXT_ATLAS_SIDE;
    float x0 = (float)x, y0 = (float)y;
    float x1 = (float)(x + width), y1 = (float)(y + height);
    float fr = (float)r, fg = (float)g, fb = (float)b, fa = (float)a;
    CjguiLinuxGpuVertex quad[6] = {
        { x0, y0, u, v, fr, fg, fb, fa },
        { x1, y0, u, v, fr, fg, fb, fa },
        { x1, y1, u, v, fr, fg, fb, fa },
        { x0, y0, u, v, fr, fg, fb, fa },
        { x1, y1, u, v, fr, fg, fb, fa },
        { x0, y1, u, v, fr, fg, fb, fa },
    };
    memcpy(builder->vertices + builder->count, quad, sizeof(quad));
    builder->count += 6u;
}

struct CjguiLinuxPaintPoint {
    double x;
    double y;
    double u;
    double v;
    double r;
    double g;
    double b;
    double a;
};

// A zero-radius inner ring takes the rectangle shortcut (four points) while a
// rounded outer ring always carries eight points per corner. Expand the inner
// rectangle to the same corner phase so the two rings stay pairable; this is
// the exact inset geometry when radius < stroke width, not a dropped border.
static uint32_t cjgui_linux_expand_rectangle_ring(const CjguiLinuxPoint2D rect[4],
                                                  CjguiLinuxPoint2D *out, uint32_t capacity) {
    if (rect == NULL || out == NULL || capacity < 4u * CJGUI_LINUX_RADIUS_SEGMENTS) return 0u;
    for (uint32_t corner = 0u; corner < 4u; corner += 1u) {
        for (uint32_t step = 0u; step < CJGUI_LINUX_RADIUS_SEGMENTS; step += 1u) {
            out[corner * CJGUI_LINUX_RADIUS_SEGMENTS + step] = rect[corner];
        }
    }
    return 4u * CJGUI_LINUX_RADIUS_SEGMENTS;
}

// Sutherland–Hodgman against one half-plane (`n·p >= d`). UVs and vertex
// colours interpolate with the same parameter as the position, so a clipped
// glyph keeps its atlas mapping and a clipped gradient keeps its ramp.
static uint32_t cjgui_linux_clip_polygon_plane(const CjguiLinuxPaintPoint *input, uint32_t count,
                                               CjguiLinuxPaintPoint *output,
                                               const CjguiLinuxClipPlane *plane) {
    if (count == 0u || count > CJGUI_LINUX_CLIP_POINT_CAPACITY || plane == NULL) return 0u;
    uint32_t outCount = 0u;
    for (uint32_t i = 0u; i < count; i += 1u) {
        const CjguiLinuxPaintPoint *current = &input[i];
        const CjguiLinuxPaintPoint *next = &input[(i + 1u) % count];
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
        CjguiLinuxPaintPoint clipped;
        clipped.x = current->x + (next->x - current->x) * t;
        clipped.y = current->y + (next->y - current->y) * t;
        clipped.u = current->u + (next->u - current->u) * t;
        clipped.v = current->v + (next->v - current->v) * t;
        clipped.r = current->r + (next->r - current->r) * t;
        clipped.g = current->g + (next->g - current->g) * t;
        clipped.b = current->b + (next->b - current->b) * t;
        clipped.a = current->a + (next->a - current->a) * t;
        output[outCount++] = clipped;
    }
    return outCount;
}

static int cjgui_linux_builder_ensure_clip_scratch(CjguiLinuxVertexBuilder *builder) {
    if (builder->clipA != NULL && builder->clipB != NULL) return 1;
    builder->clipA = (CjguiLinuxPaintPoint *)malloc(
        sizeof(CjguiLinuxPaintPoint) * CJGUI_LINUX_CLIP_POINT_CAPACITY);
    builder->clipB = (CjguiLinuxPaintPoint *)malloc(
        sizeof(CjguiLinuxPaintPoint) * CJGUI_LINUX_CLIP_POINT_CAPACITY);
    if (builder->clipA == NULL || builder->clipB == NULL) {
        builder->failed = 1;
        return 0;
    }
    return 1;
}

static void cjgui_linux_builder_append_fan(CjguiLinuxVertexBuilder *builder,
                                           const CjguiLinuxPaintPoint *points, uint32_t count) {
    if (count < 3u) return;
    uint32_t triangleCount = count - 2u;
    if (!cjgui_linux_builder_reserve(builder, triangleCount * 3u)) return;
    for (uint32_t i = 1u; i + 1u < count; i += 1u) {
        CjguiLinuxGpuVertex triangle[3] = {
            { (float)points[0].x, (float)points[0].y, (float)points[0].u, (float)points[0].v,
              (float)points[0].r, (float)points[0].g, (float)points[0].b, (float)points[0].a },
            { (float)points[i].x, (float)points[i].y, (float)points[i].u, (float)points[i].v,
              (float)points[i].r, (float)points[i].g, (float)points[i].b, (float)points[i].a },
            { (float)points[i + 1u].x, (float)points[i + 1u].y, (float)points[i + 1u].u,
              (float)points[i + 1u].v, (float)points[i + 1u].r, (float)points[i + 1u].g,
              (float)points[i + 1u].b, (float)points[i + 1u].a },
        };
        memcpy(builder->vertices + builder->count, triangle, sizeof(triangle));
        builder->count += 3u;
    }
}

// Clip one convex point list to the axis aperture and then to the rounded
// aperture shared by the whole node, then fan-triangulate it. Every painted
// primitive (shape, glyph, image) goes through this one function.
static void cjgui_linux_builder_emit_clipped_points(CjguiLinuxVertexBuilder *builder,
                                                    const CjguiLinuxPaintPoint *points, uint32_t count,
                                                    double clipLeft, double clipTop,
                                                    double clipRight, double clipBottom,
                                                    const CjguiLinuxClipAperture *aperture) {
    if (!builder || builder->failed || points == NULL || count < 3u) return;
    if (!(clipRight > clipLeft) || !(clipBottom > clipTop)) return;
    if (count > CJGUI_LINUX_CLIP_POINT_CAPACITY) return;
    if (!cjgui_linux_builder_ensure_clip_scratch(builder)) return;
    CjguiLinuxPaintPoint *current = builder->clipA;
    CjguiLinuxPaintPoint *next = builder->clipB;
    memcpy(current, points, sizeof(CjguiLinuxPaintPoint) * count);
    uint32_t currentCount = count;
    CjguiLinuxClipPlane axis[4] = {
        { 1.0, 0.0, clipLeft },
        { -1.0, 0.0, -clipRight },
        { 0.0, 1.0, clipTop },
        { 0.0, -1.0, -clipBottom },
    };
    for (uint32_t plane = 0u; plane < 4u; plane += 1u) {
        currentCount = cjgui_linux_clip_polygon_plane(current, currentCount, next, &axis[plane]);
        if (currentCount < 3u) return;
        CjguiLinuxPaintPoint *swap = current;
        current = next;
        next = swap;
    }
    if (aperture != NULL && aperture->active) {
        for (uint32_t plane = 0u; plane < aperture->count; plane += 1u) {
            currentCount = cjgui_linux_clip_polygon_plane(
                current, currentCount, next, &aperture->planes[plane]);
            if (currentCount < 3u) return;
            CjguiLinuxPaintPoint *swap = current;
            current = next;
            next = swap;
        }
    }
    cjgui_linux_builder_append_fan(builder, current, currentCount);
}

// Submit one quad of this node after the paint-only transform, clipped to the
// device-space clip rectangle and the node's rounded aperture. The unrotated
// ancestor aperture stays axis-aligned, matching macOS where the shader clips
// scene points.
static void cjgui_linux_builder_painted_quad(CjguiLinuxVertexBuilder *builder,
                                             const CjguiLinuxPaintTransform *transform,
                                             double x0, double y0, double x1, double y1,
                                             double u0, double v0, double u1, double v1,
                                             double clipLeft, double clipTop, double clipRight,
                                             double clipBottom, const CjguiLinuxClipAperture *aperture,
                                             double r, double g, double b, double a) {
    if (!builder || builder->failed) return;
    if (!(x1 > x0) || !(y1 > y0)) return;
    CjguiLinuxPaintPoint quad[4];
    double corners[4][2] = { { x0, y0 }, { x1, y0 }, { x1, y1 }, { x0, y1 } };
    for (uint32_t i = 0u; i < 4u; i += 1u) {
        cjgui_linux_paint_transform_point(transform, corners[i][0], corners[i][1], &quad[i].x, &quad[i].y);
        quad[i].r = r; quad[i].g = g; quad[i].b = b; quad[i].a = a;
    }
    quad[0].u = u0; quad[0].v = v0;
    quad[1].u = u1; quad[1].v = v0;
    quad[2].u = u1; quad[2].v = v1;
    quad[3].u = u0; quad[3].v = v1;
    cjgui_linux_builder_emit_clipped_points(builder, quad, 4u, clipLeft, clipTop,
                                            clipRight, clipBottom, aperture);
}

// Rect-shaped paint. An inactive transform keeps the historical geometry path;
// rounded apertures still trim the resulting triangles identically.
static void cjgui_linux_builder_rect_painted(CjguiLinuxVertexBuilder *builder,
                                             const CjguiLinuxPaintTransform *transform,
                                             double x, double y, double width, double height,
                                             double clipLeft, double clipTop, double clipRight,
                                             double clipBottom, const CjguiLinuxClipAperture *aperture,
                                             double r, double g, double b, double a) {
    if (width <= 0.0 || height <= 0.0) return;
    const float u = 0.5f / (float)CJGUI_LINUX_TEXT_ATLAS_SIDE;
    const float v = 0.5f / (float)CJGUI_LINUX_TEXT_ATLAS_SIDE;
    cjgui_linux_builder_painted_quad(builder, transform, x, y, x + width, y + height,
                                     (double)u, (double)v, (double)u, (double)v,
                                     clipLeft, clipTop, clipRight, clipBottom, aperture, r, g, b, a);
}

static void cjgui_linux_builder_rect_clipped(CjguiLinuxVertexBuilder *builder,
                                             double x, double y, double width, double height,
                                             double clipLeft, double clipTop, double clipRight,
                                             double clipBottom, const CjguiLinuxClipAperture *aperture,
                                             double r, double g, double b, double a) {
    const float u = 0.5f / (float)CJGUI_LINUX_TEXT_ATLAS_SIDE;
    const float v = 0.5f / (float)CJGUI_LINUX_TEXT_ATLAS_SIDE;
    cjgui_linux_builder_painted_quad(builder, NULL, x, y, x + width, y + height,
                                     (double)u, (double)v, (double)u, (double)v,
                                     clipLeft, clipTop, clipRight, clipBottom, aperture, r, g, b, a);
}

static void cjgui_linux_builder_text(CjguiLinuxVertexBuilder *builder, CjguiLinuxText *text,
                                     const char *value, double fontSize, uint32_t fontWeight,
                                     uint32_t fontFamily, double maxWidth, double originX, double originY,
                                     double clipX, double clipY, double clipRight, double clipBottom,
                                     const CjguiLinuxClipAperture *aperture,
                                     double r, double g, double b, double a,
                                     const CjguiLinuxPaintTransform *transform,
                                     uint32_t maxLines, int ellipsis, int singleLine) {
    if (!text || !value || !value[0] || builder->failed) return;
    if (builder->textQuads == NULL) {
        builder->textQuads = (CjguiLinuxTextQuad *)malloc(sizeof(CjguiLinuxTextQuad) * 1024u);
        if (builder->textQuads == NULL) {
            builder->failed = 1;
            return;
        }
    }
    CjguiLinuxTextQuad *quads = builder->textQuads;
    uint32_t quadCount = 0u;
    double width = 0.0, height = 0.0, ascent = 0.0;
    int status = singleLine
        ? cjgui_linux_text_single_line_quads(text, value, strlen(value), fontSize, fontWeight,
                                             fontFamily, originX, originY, clipX, clipRight,
                                             quads, 1024u, &quadCount)
        : cjgui_linux_text_layout_limited(text, value, strlen(value), fontSize, fontWeight,
                                                 fontFamily, maxWidth, maxLines, ellipsis, 0.0, 0.0, 1,
                                                 quads, 1024u, &quadCount, &width, &height, &ascent);
    if (status != CJGUI_LINUX_TEXT_OK && status != CJGUI_LINUX_TEXT_BUDGET_EXCEEDED) return;
    if (quadCount > 1024u) quadCount = 1024u;
    for (uint32_t i = 0u; i < quadCount; i += 1u) {
        CjguiLinuxTextQuad *quad = &quads[i];
        double qx = singleLine ? quad->x : originX + quad->x;
        double qy = singleLine ? quad->y : originY + quad->y;
        double qw = quad->width;
        double qh = quad->height;
        if (qw <= 0.0 || qh <= 0.0) continue;
        // Both the transformed and the axis-aligned path use the same
        // polygon aperture. A partially visible glyph is trimmed instead of
        // being dropped or allowed to escape a rounded corner.
        cjgui_linux_builder_painted_quad(builder, transform, qx, qy, qx + qw, qy + qh,
                                         quad->u0, quad->v0, quad->u1, quad->v1,
                                         clipX, clipY, clipRight, clipBottom, aperture, r, g, b, a);
    }
}

static void cjgui_linux_builder_styled_text(CjguiLinuxVertexBuilder *builder, CjguiLinuxText *text,
                                            const char *value, const char *encodedRuns,
                                            const CjguiLinuxParsedRuns *parsed,
                                            double fontSize, uint32_t fontWeight,
                                            uint32_t fontFamily, double maxWidth, double originX,
                                            double originY, double clipX, double clipY,
                                            double clipRight, double clipBottom,
                                            const CjguiLinuxClipAperture *aperture, double r,
                                            double g, double b, double a,
                                            const CjguiLinuxPaintTransform *transform,
                                            uint32_t maxLines, int ellipsis) {
    if (!text || !value || !value[0] || builder->failed) return;
    size_t textLength = strlen(value);
    if (builder->styledQuads == NULL) {
        builder->styledQuads = (CjguiLinuxStyledQuad *)malloc(
            sizeof(CjguiLinuxStyledQuad) * 2048u);
        if (builder->styledQuads == NULL) {
            builder->failed = 1;
            return;
        }
    }
    if (builder->styledSpans == NULL) {
        builder->styledSpans = (CjguiLinuxStyledSpan *)malloc(
            sizeof(CjguiLinuxStyledSpan) * 512u);
        if (builder->styledSpans == NULL) {
            builder->failed = 1;
            return;
        }
    }
    uint32_t quadCount = 0u, spanCount = 0u;
    double width = 0.0, height = 0.0, ascent = 0.0, lineHeight = 0.0;
    int status = cjgui_linux_text_styled_layout(
        text, value, textLength, fontSize, fontWeight, fontFamily, maxWidth, maxLines, ellipsis,
        parsed->runs, parsed->count, 0.0, 0.0, 0, NULL, 0u, NULL, 0u, &quadCount, &spanCount,
        &width, &height, &ascent, &lineHeight);
    if (status != CJGUI_LINUX_TEXT_OK) {
        cjgui_linux_builder_text(builder, text, value, fontSize, fontWeight, fontFamily, maxWidth,
                                 originX, originY, clipX, clipY, clipRight, clipBottom, aperture,
                                 r, g, b, a, transform, maxLines, ellipsis, 0);
        return;
    }
    // Emitted quad/span coordinates are already node-relative; the paint loop
    // below applies originX/originY exactly once, matching the plain path.
    status = cjgui_linux_text_styled_layout(
        text, value, textLength, fontSize, fontWeight, fontFamily, maxWidth, maxLines, ellipsis,
        parsed->runs, parsed->count, 0.0, 0.0, 1, builder->styledQuads, 2048u,
        builder->styledSpans, 512u, &quadCount, &spanCount, &width, &height, &ascent,
        &lineHeight);
    if (status != CJGUI_LINUX_TEXT_OK && status != CJGUI_LINUX_TEXT_BUDGET_EXCEEDED) {
        cjgui_linux_builder_text(builder, text, value, fontSize, fontWeight, fontFamily, maxWidth,
                                 originX, originY, clipX, clipY, clipRight, clipBottom, aperture,
                                 r, g, b, a, transform, maxLines, ellipsis, 0);
        return;
    }
    if (spanCount > 512u) spanCount = 512u;
    for (uint32_t i = 0u; i < spanCount; i += 1u) {
        const CjguiLinuxStyledSpan *span = &builder->styledSpans[i];
        if (span->runIndex >= parsed->count) continue;
        const CjguiLinuxTextStyleRun *run = &parsed->runs[span->runIndex];
        if (!run->hasBackground || run->backgroundAlpha <= 0.0f) continue;
        if (span->x1 <= span->x0 || span->height <= 0.0) continue;
        cjgui_linux_builder_rect_painted(builder, transform, originX + span->x0,
                                         originY + span->top, span->x1 - span->x0,
                                         span->height, clipX, clipY,
                                         clipRight, clipBottom, aperture,
                                         run->backgroundRed, run->backgroundGreen,
                                         run->backgroundBlue,
                                         run->backgroundAlpha * a);
    }
    if (parsed->selectionCount != 0u) {
        const char *cursor = encodedRuns;
        CjguiLinuxSelectionBackground selection;
        while (cjgui_linux_next_selection_background(&cursor, &selection)) {
            uint32_t count = cjgui_linux_text_prepared_selection_spans(text, selection.start,
                selection.end, builder->styledSpans, 512u);
            for (uint32_t i = 0u; i < count; ++i) {
                const CjguiLinuxStyledSpan *span = &builder->styledSpans[i];
                cjgui_linux_builder_rect_painted(builder, transform, originX + span->x0,
                    originY + span->top, span->x1 - span->x0, span->height,
                    clipX, clipY, clipRight, clipBottom, aperture,
                    selection.red, selection.green, selection.blue, selection.alpha * a);
            }
        }
    }
    if (quadCount > 2048u) quadCount = 2048u;
    for (uint32_t i = 0u; i < quadCount; i += 1u) {
        const CjguiLinuxStyledQuad *sq = &builder->styledQuads[i];
        const CjguiLinuxTextQuad *quad = &sq->glyph;
        double qx = originX + quad->x;
        double qy = originY + quad->y;
        double qw = quad->width;
        double qh = quad->height;
        if (qw <= 0.0 || qh <= 0.0) continue;
        double cr = r, cg = g, cb = b, ca = a;
        if (sq->runIndex < parsed->count) {
            const CjguiLinuxTextStyleRun *run = &parsed->runs[sq->runIndex];
            cr = run->red;
            cg = run->green;
            cb = run->blue;
            ca = run->alpha * a;
        }
        if (ca <= 0.0) continue;
        cjgui_linux_builder_painted_quad(builder, transform, qx, qy, qx + qw, qy + qh,
                                         quad->u0, quad->v0, quad->u1, quad->v1,
                                         clipX, clipY, clipRight, clipBottom, aperture, cr, cg,
                                         cb, ca);
    }
}

static int cjgui_linux_node_has_gradient(const CjguiInternalRendererComposableNode *node) {
    return node->gradientPresent != 0u && node->gradientStopCount >= 2u &&
           node->gradientStopCount <= 4u;
}

static void cjgui_linux_node_corner_radii(const CjguiInternalRendererComposableNode *node,
                                          double *topLeft, double *topRight,
                                          double *bottomRight, double *bottomLeft) {
    if (node->cornerRadiiPresent != 0u) {
        *topLeft = node->cornerTopLeft;
        *topRight = node->cornerTopRight;
        *bottomRight = node->cornerBottomRight;
        *bottomLeft = node->cornerBottomLeft;
    } else {
        *topLeft = node->cornerRadius;
        *topRight = node->cornerRadius;
        *bottomRight = node->cornerRadius;
        *bottomLeft = node->cornerRadius;
    }
    if (!isfinite(*topLeft) || *topLeft < 0.0) *topLeft = 0.0;
    if (!isfinite(*topRight) || *topRight < 0.0) *topRight = 0.0;
    if (!isfinite(*bottomRight) || *bottomRight < 0.0) *bottomRight = 0.0;
    if (!isfinite(*bottomLeft) || *bottomLeft < 0.0) *bottomLeft = 0.0;
}

// Node-local gradient parameter. localX/localY are device pixels in the same
// space as the node origin; ABI start/end are normalized against the node box.
// Subtracting the origin here is what makes a moved node keep the same ramp.
static double cjgui_linux_node_gradient_parameter(const CjguiInternalRendererComposableNode *node,
                                                  double localX, double localY,
                                                  double originX, double originY,
                                                  double width, double height) {
    double px = (localX - originX) / (width > 1e-6 ? width : 1e-6);
    double py = (localY - originY) / (height > 1e-6 ? height : 1e-6);
    double dx = node->gradientEndX - node->gradientStartX;
    double dy = node->gradientEndY - node->gradientStartY;
    double denominator = dx * dx + dy * dy;
    if (denominator < 1e-6) denominator = 1e-6;
    double t = ((px - node->gradientStartX) * dx + (py - node->gradientStartY) * dy) / denominator;
    if (!isfinite(t)) t = 0.0;
    // Keep the raw spatial parameter. Clamping here would move the real 0/1
    // boundaries to the triangle vertices and lose the flat end sections.
    return t;
}

// Same piecewise ramp as the macOS fragment shader: four stop positions and
// colours, sRGB channels mixed independently. A triangle only reproduces this
// exactly when it does not span a stop boundary, so the splitter below cuts at
// every interior stop instead of evaluating just the three corners.
static void cjgui_linux_node_gradient_color_at(const CjguiInternalRendererComposableNode *node,
                                               double t,
                                               double *outR, double *outG, double *outB, double *outA) {
    if (t < 0.0) t = 0.0;
    if (t > 1.0) t = 1.0;
    double colours[4][4] = {
        { node->gradientStop0Red, node->gradientStop0Green, node->gradientStop0Blue, node->gradientStop0Alpha },
        { node->gradientStop1Red, node->gradientStop1Green, node->gradientStop1Blue, node->gradientStop1Alpha },
        { node->gradientStop2Red, node->gradientStop2Green, node->gradientStop2Blue, node->gradientStop2Alpha },
        { node->gradientStop3Red, node->gradientStop3Green, node->gradientStop3Blue, node->gradientStop3Alpha },
    };
    double positions[4] = {
        node->gradientStop0Position, node->gradientStop1Position,
        node->gradientStop2Position, node->gradientStop3Position,
    };
    double step = positions[1] - positions[0];
    if (step < 1e-6) step = 1e-6;
    double mix = (t - positions[0]) / step;
    if (mix < 0.0) mix = 0.0;
    if (mix > 1.0) mix = 1.0;
    double result[4];
    for (uint32_t channel = 0u; channel < 4u; channel += 1u) {
        result[channel] = colours[0][channel] + (colours[1][channel] - colours[0][channel]) * mix;
    }
    if (node->gradientStopCount > 2u && t >= positions[1]) {
        step = positions[2] - positions[1];
        if (step < 1e-6) step = 1e-6;
        mix = (t - positions[1]) / step;
        if (mix < 0.0) mix = 0.0;
        if (mix > 1.0) mix = 1.0;
        for (uint32_t channel = 0u; channel < 4u; channel += 1u) {
            result[channel] = colours[1][channel] + (colours[2][channel] - colours[1][channel]) * mix;
        }
    }
    if (node->gradientStopCount > 3u && t >= positions[2]) {
        step = positions[3] - positions[2];
        if (step < 1e-6) step = 1e-6;
        mix = (t - positions[2]) / step;
        if (mix < 0.0) mix = 0.0;
        if (mix > 1.0) mix = 1.0;
        for (uint32_t channel = 0u; channel < 4u; channel += 1u) {
            result[channel] = colours[2][channel] + (colours[3][channel] - colours[2][channel]) * mix;
        }
    }
    *outR = result[0]; *outG = result[1]; *outB = result[2]; *outA = result[3];
}

// A gradient triangle may span several stop segments. Split it at every
// interior stop with an exact half-plane clip in parameter space; each piece
// then has a color that is affine in its three vertex colors. This is exact
// piecewise evaluation, not a denser approximation of the ramp.
#define CJGUI_LINUX_GRADIENT_POLYGON_CAPACITY 16u
typedef struct CjguiLinuxGradientPoint {
    CjguiLinuxPaintPoint point;
    double t;
} CjguiLinuxGradientPoint;

static uint32_t cjgui_linux_clip_gradient_parameter(const CjguiLinuxGradientPoint *input,
                                                    uint32_t count, CjguiLinuxGradientPoint *output,
                                                    double value, int keepAbove) {
    if (input == NULL || output == NULL || count > CJGUI_LINUX_GRADIENT_POLYGON_CAPACITY) return 0u;
    uint32_t outCount = 0u;
    for (uint32_t i = 0u; i < count; i += 1u) {
        const CjguiLinuxGradientPoint *current = &input[i];
        const CjguiLinuxGradientPoint *next = &input[(i + 1u) % count];
        int currentInside = keepAbove ? current->t >= value : current->t <= value;
        int nextInside = keepAbove ? next->t >= value : next->t <= value;
        if (currentInside) {
            if (outCount >= CJGUI_LINUX_GRADIENT_POLYGON_CAPACITY) return 0u;
            output[outCount++] = *current;
        }
        if (currentInside == nextInside) continue;
        double delta = next->t - current->t;
        if (fabs(delta) < 1e-12) continue;
        double alpha = (value - current->t) / delta;
        if (alpha < 0.0) alpha = 0.0;
        if (alpha > 1.0) alpha = 1.0;
        CjguiLinuxGradientPoint *cross = &output[outCount++];
        cross->point.x = current->point.x + (next->point.x - current->point.x) * alpha;
        cross->point.y = current->point.y + (next->point.y - current->point.y) * alpha;
        cross->point.u = current->point.u + (next->point.u - current->point.u) * alpha;
        cross->point.v = current->point.v + (next->point.v - current->point.v) * alpha;
        cross->point.r = current->point.r + (next->point.r - current->point.r) * alpha;
        cross->point.g = current->point.g + (next->point.g - current->point.g) * alpha;
        cross->point.b = current->point.b + (next->point.b - current->point.b) * alpha;
        cross->point.a = current->point.a + (next->point.a - current->point.a) * alpha;
        cross->t = value;
    }
    return outCount;
}

static void cjgui_linux_emit_gradient_triangle(CjguiLinuxVertexBuilder *builder,
                                               const CjguiInternalRendererComposableNode *node,
                                               const CjguiLinuxPaintPoint points[3],
                                               const double parameters[3],
                                               double clipLeft, double clipTop,
                                               double clipRight, double clipBottom,
                                               const CjguiLinuxClipAperture *aperture) {
    double low = parameters[0], high = parameters[0];
    for (uint32_t i = 1u; i < 3u; i += 1u) {
        if (parameters[i] < low) low = parameters[i];
        if (parameters[i] > high) high = parameters[i];
    }
    if (high - low < 1e-12) {
        double r = 0.0, g = 0.0, b = 0.0, a = 0.0;
        cjgui_linux_node_gradient_color_at(node, low, &r, &g, &b, &a);
        CjguiLinuxPaintPoint flat[3] = { points[0], points[1], points[2] };
        for (uint32_t i = 0u; i < 3u; i += 1u) {
            flat[i].r = r; flat[i].g = g; flat[i].b = b; flat[i].a = a;
        }
        cjgui_linux_builder_emit_clipped_points(builder, flat, 3u, clipLeft, clipTop,
                                                clipRight, clipBottom, aperture);
        return;
    }
    double cuts[8] = { low, high, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0 };
    uint32_t cutCount = 2u;
    // The raw parameter may run past both ends. Split at the real 0/1 bounds
    // and at every interior stop; color sampling clamps t inside the flat
    // end sections, so each remaining piece is still affine and exact.
    double bounds[2] = { 0.0, 1.0 };
    for (uint32_t b = 0u; b < 2u; b += 1u) {
        double bound = bounds[b];
        if (!(bound > low + 1e-9) || !(bound < high - 1e-9)) continue;
        cuts[cutCount++] = bound;
    }
    for (uint32_t i = 0u; i < node->gradientStopCount && i < 4u; i += 1u) {
        double stop = i == 0u ? node->gradientStop0Position :
                      (i == 1u ? node->gradientStop1Position :
                       (i == 2u ? node->gradientStop2Position : node->gradientStop3Position));
        if (!(stop > low + 1e-9) || !(stop < high - 1e-9)) continue;
        int duplicate = 0;
        for (uint32_t j = 0u; j < cutCount; j += 1u) {
            if (fabs(cuts[j] - stop) < 1e-9) { duplicate = 1; break; }
        }
        if (!duplicate) cuts[cutCount++] = stop;
    }
    for (uint32_t i = 1u; i < cutCount; i += 1u) {
        double value = cuts[i];
        uint32_t j = i;
        while (j > 0u && cuts[j - 1u] > value) { cuts[j] = cuts[j - 1u]; j -= 1u; }
        cuts[j] = value;
    }
    CjguiLinuxGradientPoint base[3];
    for (uint32_t i = 0u; i < 3u; i += 1u) {
        base[i].point = points[i];
        base[i].t = parameters[i];
    }
    CjguiLinuxGradientPoint lower[CJGUI_LINUX_GRADIENT_POLYGON_CAPACITY];
    CjguiLinuxGradientPoint upper[CJGUI_LINUX_GRADIENT_POLYGON_CAPACITY];
    for (uint32_t interval = 0u; interval + 1u < cutCount; interval += 1u) {
        uint32_t count = cjgui_linux_clip_gradient_parameter(base, 3u, lower,
                                                             cuts[interval], 1);
        if (count < 3u) continue;
        count = cjgui_linux_clip_gradient_parameter(lower, count, upper,
                                                    cuts[interval + 1u], 0);
        if (count < 3u) continue;
        for (uint32_t i = 0u; i < count; i += 1u) {
            cjgui_linux_node_gradient_color_at(node, upper[i].t, &upper[i].point.r,
                                               &upper[i].point.g, &upper[i].point.b,
                                               &upper[i].point.a);
        }
        for (uint32_t i = 1u; i + 1u < count; i += 1u) {
            CjguiLinuxPaintPoint triangle[3] = {
                upper[0].point, upper[i].point, upper[i + 1u].point
            };
            cjgui_linux_builder_emit_clipped_points(builder, triangle, 3u, clipLeft, clipTop,
                                                    clipRight, clipBottom, aperture);
        }
    }
}

static void cjgui_linux_builder_shape_triangle(CjguiLinuxVertexBuilder *builder,
                                               const CjguiInternalRendererComposableNode *node,
                                               const CjguiLinuxPaintTransform *transform,
                                               const CjguiLinuxPoint2D local[3],
                                               int gradient, double originX, double originY,
                                               double width, double height,
                                               double r, double g, double b, double a,
                                               double clipLeft, double clipTop,
                                               double clipRight, double clipBottom,
                                               const CjguiLinuxClipAperture *aperture) {
    CjguiLinuxPaintPoint points[3];
    double parameters[3] = { 0.0, 0.0, 0.0 };
    const float white = 0.5f / (float)CJGUI_LINUX_TEXT_ATLAS_SIDE;
    for (uint32_t i = 0u; i < 3u; i += 1u) {
        cjgui_linux_paint_transform_point(transform, local[i].x, local[i].y,
                                          &points[i].x, &points[i].y);
        points[i].u = (double)white;
        points[i].v = (double)white;
        if (gradient) {
            parameters[i] = cjgui_linux_node_gradient_parameter(node, local[i].x, local[i].y,
                                                                originX, originY, width, height);
        } else {
            points[i].r = r; points[i].g = g; points[i].b = b; points[i].a = a;
        }
    }
    if (gradient) {
        cjgui_linux_emit_gradient_triangle(builder, node, points, parameters,
                                           clipLeft, clipTop, clipRight, clipBottom, aperture);
        return;
    }
    cjgui_linux_builder_emit_clipped_points(builder, points, 3u, clipLeft, clipTop,
                                            clipRight, clipBottom, aperture);
}

typedef struct CjguiLinuxVectorSink {
    CjguiLinuxVertexBuilder *builder;
    const CjguiInternalRendererComposableNode *node;
    const CjguiLinuxPaintTransform *transform;
    double clipLeft;
    double clipTop;
    double clipRight;
    double clipBottom;
    const CjguiLinuxClipAperture *aperture;
} CjguiLinuxVectorSink;

static void cjgui_linux_vector_submit(void *context, const CjguiLinuxPoint2D local[3],
                                      double r, double g, double b, double a) {
    const CjguiLinuxVectorSink *sink = (const CjguiLinuxVectorSink *)context;
    cjgui_linux_builder_shape_triangle(sink->builder, sink->node, sink->transform, local, 0,
                                       0.0, 0.0, 1.0, 1.0, r, g, b, a,
                                       sink->clipLeft, sink->clipTop, sink->clipRight,
                                       sink->clipBottom, sink->aperture);
}

static void cjgui_linux_builder_shadow(CjguiLinuxVertexBuilder *builder,
                                       const CjguiInternalRendererComposableNode *node,
                                       const CjguiLinuxPaintTransform *transform, double scale,
                                       double x, double y, double width, double height,
                                       double clipLeft, double clipTop, double clipRight, double clipBottom,
                                       const CjguiLinuxClipAperture *aperture) {
    if (node->shadowPresent == 0u || !(node->shadowAlpha > 0.0)) return;
    const double spread = fmin(128.0, fmax(0.0, node->shadowSpread)) * scale;
    const double blur = fmin(256.0, fmax(0.0, node->shadowBlurRadius)) * scale;
    const double sigma = fmax(0.5, blur * 0.5);
    const double white = 0.5 / (double)CJGUI_LINUX_TEXT_ATLAS_SIDE;
    x += node->shadowOffsetX * scale - spread;
    y += node->shadowOffsetY * scale - spread;
    width += spread * 2.0;
    height += spread * 2.0;

    // Sample the same Gaussian falloff as the macOS shadow. Connect the
    // contours without overlapping layers so alpha is applied once per node.
    static const double distances[] = {0.0, 0.7, 1.3, 2.0, 3.6};
    static const double coverage[] = {1.0, 0.78270454, 0.42955736, 0.13533528, 0.0};
    const uint32_t contourCount = blur > 0.0 ? 5u : 1u;
    const double tail = distances[contourCount - 1u] * sigma;
    const CjguiLinuxPoint2D corners[] = {{x - tail, y - tail}, {x + width + tail, y - tail},
        {x + width + tail, y + height + tail}, {x - tail, y + height + tail}};
    double left = INFINITY, top = INFINITY, right = -INFINITY, bottom = -INFINITY;
    for (uint32_t i = 0u; i < 4u; ++i) {
        double px, py;
        cjgui_linux_paint_transform_point(transform, corners[i].x, corners[i].y, &px, &py);
        left = fmin(left, px); top = fmin(top, py);
        right = fmax(right, px); bottom = fmax(bottom, py);
    }
    if (right <= clipLeft || left >= clipRight || bottom <= clipTop || top >= clipBottom) return;
    int inside = left >= clipLeft && top >= clipTop && right <= clipRight && bottom <= clipBottom;
    for (uint32_t i = 0u; aperture->active && i < aperture->count; ++i) {
        const CjguiLinuxClipPlane *plane = &aperture->planes[i];
        const double minX = plane->nx >= 0.0 ? left : right;
        const double minY = plane->ny >= 0.0 ? top : bottom;
        const double maxX = plane->nx >= 0.0 ? right : left;
        const double maxY = plane->ny >= 0.0 ? bottom : top;
        if (plane->nx * maxX + plane->ny * maxY < plane->d) return;
        if (plane->nx * minX + plane->ny * minY < plane->d) inside = 0;
    }

    double radii[4];
    cjgui_linux_node_corner_radii(node, &radii[0], &radii[1], &radii[2], &radii[3]);
    for (uint32_t i = 0u; i < 4u; ++i) radii[i] = fmin(radii[i] * scale, fmin(width, height) * 0.5);
    const double centres[4][2] = {{x + radii[0], y + radii[0]},
        {x + width - radii[1], y + radii[1]}, {x + width - radii[2], y + height - radii[2]},
        {x + radii[3], y + height - radii[3]}};
    static const double cosine[] = {1.0, 0.8660254, 0.5, 0.0};
    static const double sine[] = {0.0, 0.5, 0.8660254, 1.0};
    const CjguiLinuxPoint2D normals[4][4] = {
        {{-1.0, 0.0}, {-cosine[1], -sine[1]}, {-cosine[2], -sine[2]}, {0.0, -1.0}},
        {{0.0, -1.0}, {sine[1], -cosine[1]}, {sine[2], -cosine[2]}, {1.0, 0.0}},
        {{1.0, 0.0}, {cosine[1], sine[1]}, {cosine[2], sine[2]}, {0.0, 1.0}},
        {{0.0, 1.0}, {-sine[1], cosine[1]}, {-sine[2], cosine[2]}, {-1.0, 0.0}},
    };
    CjguiLinuxPaintPoint contours[2][16];
    for (uint32_t contour = 0u; contour < contourCount; ++contour) {
        CjguiLinuxPaintPoint *points = contours[contour % 2u];
        const double distance = distances[contour] * sigma;
        for (uint32_t corner = 0u; corner < 4u; ++corner) {
            const double radius = radii[corner] + distance;
            for (uint32_t step = 0u; step < 4u; ++step) {
                CjguiLinuxPaintPoint *point = &points[corner * 4u + step];
                *point = (CjguiLinuxPaintPoint){.u = white, .v = white,
                    .r = node->shadowRed, .g = node->shadowGreen, .b = node->shadowBlue,
                    .a = node->shadowAlpha * coverage[contour]};
                cjgui_linux_paint_transform_point(transform,
                    centres[corner][0] + radius * normals[corner][step].x,
                    centres[corner][1] + radius * normals[corner][step].y, &point->x, &point->y);
            }
        }
        if (contour == 0u) {
            if (inside) cjgui_linux_builder_append_fan(builder, points, 16u);
            else cjgui_linux_builder_emit_clipped_points(builder, points, 16u,
                clipLeft, clipTop, clipRight, clipBottom, aperture);
            continue;
        }
        const CjguiLinuxPaintPoint *inner = contours[(contour - 1u) % 2u];
        for (uint32_t i = 0u; i < 16u; ++i) {
            const uint32_t next = (i + 1u) % 16u;
            const CjguiLinuxPaintPoint strip[4] = {points[i], points[next], inner[next], inner[i]};
            if (inside) cjgui_linux_builder_append_fan(builder, strip, 4u);
            else cjgui_linux_builder_emit_clipped_points(builder, strip, 4u,
                clipLeft, clipTop, clipRight, clipBottom, aperture);
        }
    }
}

static void cjgui_linux_builder_rounded_fill(CjguiLinuxVertexBuilder *builder,
                                             const CjguiInternalRendererComposableNode *node,
                                             const CjguiLinuxPaintTransform *transform,
                                             double x, double y, double width, double height,
                                             double clipLeft, double clipTop,
                                             double clipRight, double clipBottom,
                                             const CjguiLinuxClipAperture *aperture) {
    double topLeft = 0.0, topRight = 0.0, bottomRight = 0.0, bottomLeft = 0.0;
    cjgui_linux_node_corner_radii(node, &topLeft, &topRight, &bottomRight, &bottomLeft);
    CjguiLinuxPoint2D outline[4u * CJGUI_LINUX_RADIUS_SEGMENTS];
    uint32_t count = cjgui_linux_rounded_outline(x, y, width, height, topLeft, topRight,
                                                 bottomRight, bottomLeft, outline,
                                                 (uint32_t)(sizeof(outline) / sizeof(outline[0])));
    if (count < 3u) return;
    int gradient = cjgui_linux_node_has_gradient(node);
    if (count == 4u) {
        CjguiLinuxPoint2D triangle[3];
        triangle[0] = outline[0]; triangle[1] = outline[1]; triangle[2] = outline[2];
        cjgui_linux_builder_shape_triangle(builder, node, transform, triangle, gradient,
                                           x, y, width, height, node->fillRed, node->fillGreen,
                                           node->fillBlue, node->fillAlpha,
                                           clipLeft, clipTop, clipRight, clipBottom, aperture);
        triangle[0] = outline[0]; triangle[1] = outline[2]; triangle[2] = outline[3];
        cjgui_linux_builder_shape_triangle(builder, node, transform, triangle, gradient,
                                           x, y, width, height, node->fillRed, node->fillGreen,
                                           node->fillBlue, node->fillAlpha,
                                           clipLeft, clipTop, clipRight, clipBottom, aperture);
        return;
    }
    CjguiLinuxPoint2D centre = { x + width * 0.5, y + height * 0.5 };
    for (uint32_t i = 0u; i < count; i += 1u) {
        CjguiLinuxPoint2D triangle[3] = { centre, outline[i], outline[(i + 1u) % count] };
        cjgui_linux_builder_shape_triangle(builder, node, transform, triangle, gradient,
                                           x, y, width, height, node->fillRed, node->fillGreen,
                                           node->fillBlue, node->fillAlpha,
                                           clipLeft, clipTop, clipRight, clipBottom, aperture);
    }
}

static void cjgui_linux_builder_rounded_border(CjguiLinuxVertexBuilder *builder,
                                               const CjguiInternalRendererComposableNode *node,
                                               const CjguiLinuxPaintTransform *transform,
                                               double x, double y, double width, double height,
                                               double thickness,
                                               double clipLeft, double clipTop,
                                               double clipRight, double clipBottom,
                                               const CjguiLinuxClipAperture *aperture) {
    double topLeft = 0.0, topRight = 0.0, bottomRight = 0.0, bottomLeft = 0.0;
    cjgui_linux_node_corner_radii(node, &topLeft, &topRight, &bottomRight, &bottomLeft);
    CjguiLinuxPoint2D outer[4u * CJGUI_LINUX_RADIUS_SEGMENTS];
    uint32_t outerCount = cjgui_linux_rounded_outline(x, y, width, height, topLeft, topRight,
                                                      bottomRight, bottomLeft, outer,
                                                      (uint32_t)(sizeof(outer) / sizeof(outer[0])));
    if (outerCount < 3u) return;
    double innerX = x + thickness;
    double innerY = y + thickness;
    double innerWidth = width - thickness * 2.0;
    double innerHeight = height - thickness * 2.0;
    if (!(innerWidth > 0.0) || !(innerHeight > 0.0)) {
        CjguiLinuxPoint2D centre = { x + width * 0.5, y + height * 0.5 };
        for (uint32_t i = 0u; i < outerCount; i += 1u) {
            CjguiLinuxPoint2D triangle[3] = { centre, outer[i], outer[(i + 1u) % outerCount] };
            cjgui_linux_builder_shape_triangle(builder, node, transform, triangle, 0,
                                               0.0, 0.0, width, height, node->borderRed, node->borderGreen,
                                               node->borderBlue, node->borderAlpha,
                                               clipLeft, clipTop, clipRight, clipBottom, aperture);
        }
        return;
    }
    double innerRadii[4] = {
        topLeft - thickness > 0.0 ? topLeft - thickness : 0.0,
        topRight - thickness > 0.0 ? topRight - thickness : 0.0,
        bottomRight - thickness > 0.0 ? bottomRight - thickness : 0.0,
        bottomLeft - thickness > 0.0 ? bottomLeft - thickness : 0.0,
    };
    CjguiLinuxPoint2D inner[4u * CJGUI_LINUX_RADIUS_SEGMENTS];
    uint32_t innerCount = cjgui_linux_rounded_outline(innerX, innerY, innerWidth, innerHeight,
                                                      innerRadii[0], innerRadii[1],
                                                      innerRadii[2], innerRadii[3], inner,
                                                      (uint32_t)(sizeof(inner) / sizeof(inner[0])));
    if (innerCount != outerCount && innerCount == 4u && outerCount == 4u * CJGUI_LINUX_RADIUS_SEGMENTS) {
        CjguiLinuxPoint2D rectangle[4] = { inner[0], inner[1], inner[2], inner[3] };
        innerCount = cjgui_linux_expand_rectangle_ring(rectangle, inner,
                                                       (uint32_t)(sizeof(inner) / sizeof(inner[0])));
    }
    if (innerCount != outerCount) return;
    for (uint32_t i = 0u; i < outerCount; i += 1u) {
        uint32_t next = (i + 1u) % outerCount;
        CjguiLinuxPoint2D triangle[3] = { outer[i], outer[next], inner[next] };
        cjgui_linux_builder_shape_triangle(builder, node, transform, triangle, 0,
                                           0.0, 0.0, width, height, node->borderRed, node->borderGreen,
                                           node->borderBlue, node->borderAlpha,
                                           clipLeft, clipTop, clipRight, clipBottom, aperture);
        triangle[0] = outer[i]; triangle[1] = inner[next]; triangle[2] = inner[i];
        cjgui_linux_builder_shape_triangle(builder, node, transform, triangle, 0,
                                           0.0, 0.0, width, height, node->borderRed, node->borderGreen,
                                           node->borderBlue, node->borderAlpha,
                                           clipLeft, clipTop, clipRight, clipBottom, aperture);
    }
}


static int cjgui_linux_node_boolean_checked(const CjguiLinuxNodeSlot *slot) {
    return slot->value != NULL &&
           (strcmp(slot->value, "true") == 0 || strcmp(slot->value, "1") == 0);
}

// Native checkbox: square border from the node's own text colour, filled when
// checked, tick in a contrasting channel, plus a focus ring on the frame's
// focused node. Disabled/read-only only mutes the paint; routing stays on the
// existing interactive owner.
static void cjgui_linux_paint_boolean(const CjguiLinuxScenePaintFrame *frame, CjguiLinuxVertexBuilder *builder,
                                      const CjguiLinuxNodeSlot *slot,
                                      const CjguiLinuxPaintTransform *transform,
                                      double nodeLeft, double nodeTop, double nodeRight,
                                      double nodeBottom, double scale,
                                      double clipLeft, double clipTop, double clipRight,
                                      double clipBottom, const CjguiLinuxClipAperture *aperture,
                                      double *outTextLeft) {
    const CjguiInternalRendererComposableNode *node = &slot->node;
    double height = nodeBottom - nodeTop;
    if (!(height > 0.0)) return;
    double side = height - 6.0 * scale;
    if (side > 18.0 * scale) side = 18.0 * scale;
    if (side < 8.0 * scale) side = 8.0 * scale;
    if (side > height) side = height;
    double boxX = nodeLeft + 6.0 * scale;
    double boxY = nodeTop + (height - side) * 0.5;
    int checked = cjgui_linux_node_boolean_checked(slot);
    int disabled = node->isInteractive == 0u || node->isReadOnly != 0u;
    double accentR = node->textRed, accentG = node->textGreen, accentB = node->textBlue;
    double accentA = disabled ? 0.45 : 0.95;
    double border = 1.5 * scale > side * 0.12 ? side * 0.12 : 1.5 * scale;
    if (border < 1.0 * scale) border = 1.0 * scale;
    // Interior stays light so the box reads on the form's panel fill.
    cjgui_linux_builder_rect_painted(builder, transform, boxX, boxY, side, side,
                                     clipLeft, clipTop, clipRight, clipBottom, aperture,
                                     0.98, 0.98, 0.99, disabled ? 0.45 : 0.95);
    if (checked) {
        cjgui_linux_builder_rect_painted(builder, transform, boxX + border, boxY + border,
                                         side - border * 2.0, side - border * 2.0,
                                         clipLeft, clipTop, clipRight, clipBottom, aperture,
                                         accentR, accentG, accentB, accentA);
        double luma = 0.2126 * accentR + 0.7152 * accentG + 0.0722 * accentB;
        double tickR = luma > 0.62 ? 0.12 : 0.98;
        double tickG = luma > 0.62 ? 0.12 : 0.98;
        double tickB = luma > 0.62 ? 0.12 : 0.99;
        CjguiLinuxPoint2D p1 = { boxX + side * 0.22, boxY + side * 0.52 };
        CjguiLinuxPoint2D p2 = { boxX + side * 0.43, boxY + side * 0.73 };
        CjguiLinuxPoint2D p3 = { boxX + side * 0.80, boxY + side * 0.29 };
        double thickness = side * 0.14;
        CjguiLinuxPoint2D segments[2][2] = { { p1, p2 }, { p2, p3 } };
        for (uint32_t s = 0u; s < 2u; s += 1u) {
            double dx = segments[s][1].x - segments[s][0].x;
            double dy = segments[s][1].y - segments[s][0].y;
            double length = sqrt(dx * dx + dy * dy);
            if (length < 1e-6) continue;
            double nx = -dy / length * thickness * 0.5;
            double ny = dx / length * thickness * 0.5;
            CjguiLinuxPoint2D quad[4] = {
                { segments[s][0].x + nx, segments[s][0].y + ny },
                { segments[s][1].x + nx, segments[s][1].y + ny },
                { segments[s][1].x - nx, segments[s][1].y - ny },
                { segments[s][0].x - nx, segments[s][0].y - ny },
            };
            CjguiLinuxPoint2D quadA[3] = { quad[0], quad[1], quad[2] };
            CjguiLinuxPoint2D quadB[3] = { quad[0], quad[2], quad[3] };
            cjgui_linux_builder_shape_triangle(builder, node, transform, quadA, 0,
                                               0.0, 0.0, side, side, tickR, tickG, tickB, 0.98,
                                               clipLeft, clipTop, clipRight, clipBottom, aperture);
            cjgui_linux_builder_shape_triangle(builder, node, transform, quadB, 0,
                                               0.0, 0.0, side, side, tickR, tickG, tickB, 0.98,
                                               clipLeft, clipTop, clipRight, clipBottom, aperture);
        }
    } else {
        cjgui_linux_builder_rect_painted(builder, transform, boxX, boxY, side, border,
                                         clipLeft, clipTop, clipRight, clipBottom, aperture,
                                         accentR, accentG, accentB, accentA);
        cjgui_linux_builder_rect_painted(builder, transform, boxX, boxY + side - border,
                                         side, border,
                                         clipLeft, clipTop, clipRight, clipBottom, aperture,
                                         accentR, accentG, accentB, accentA);
        cjgui_linux_builder_rect_painted(builder, transform, boxX, boxY + border, border,
                                         side - border * 2.0,
                                         clipLeft, clipTop, clipRight, clipBottom, aperture,
                                         accentR, accentG, accentB, accentA);
        cjgui_linux_builder_rect_painted(builder, transform, boxX + side - border,
                                         boxY + border, border, side - border * 2.0,
                                         clipLeft, clipTop, clipRight, clipBottom, aperture,
                                         accentR, accentG, accentB, accentA);
    }
    if (frame->focusNodeId >= 0 && (uint64_t)frame->focusNodeId == node->nodeId &&
        frame->focusNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) {
        double ring = 2.0 * scale;
        double rx = boxX - 2.0 * scale, ry = boxY - 2.0 * scale;
        double rs = side + 4.0 * scale;
        double ringA = 0.85;
        cjgui_linux_builder_rect_painted(builder, transform, rx, ry, rs, ring,
                                         clipLeft, clipTop, clipRight, clipBottom, aperture,
                                         0.25, 0.50, 0.85, ringA);
        cjgui_linux_builder_rect_painted(builder, transform, rx, ry + rs - ring, rs, ring,
                                         clipLeft, clipTop, clipRight, clipBottom, aperture,
                                         0.25, 0.50, 0.85, ringA);
        cjgui_linux_builder_rect_painted(builder, transform, rx, ry + ring, ring, rs - ring * 2.0,
                                         clipLeft, clipTop, clipRight, clipBottom, aperture,
                                         0.25, 0.50, 0.85, ringA);
        cjgui_linux_builder_rect_painted(builder, transform, rx + rs - ring, ry + ring, ring,
                                         rs - ring * 2.0,
                                         clipLeft, clipTop, clipRight, clipBottom, aperture,
                                         0.25, 0.50, 0.85, ringA);
    }
    if (outTextLeft) *outTextLeft = boxX + side + 8.0 * scale;
}

// ---------------------------------------------------------------- 帧呈现

static void cjgui_linux_upload_atlas(const CjguiLinuxScenePaintFrame *frame) {
    if (!frame->gpu || !frame->text) return;
    int x = 0, y = 0, width = 0, height = 0;
    if (!cjgui_linux_text_take_atlas_dirty(frame->text, &x, &y, &width, &height)) return;
    if (width <= 0 || height <= 0) return;
    const uint8_t *pixels = cjgui_linux_text_atlas_pixels(frame->text);
    if (!pixels) return;
    int side = cjgui_linux_text_atlas_side(frame->text);
    if (x < 0) { width += x; x = 0; }
    if (y < 0) { height += y; y = 0; }
    if (x + width > side) width = side - x;
    if (y + height > side) height = side - y;
    if (width <= 0 || height <= 0) return;
    uint8_t *staging = (uint8_t *)malloc((size_t)width * (size_t)height * 4u);
    if (!staging) return;
    for (int row = 0; row < height; row += 1) {
        const uint8_t *source = pixels + (((size_t)(y + row) * (size_t)side) + (size_t)x) * 4u;
        memcpy(staging + (size_t)row * (size_t)width * 4u, source, (size_t)width * 4u);
    }
    (void)cjgui_linux_gpu_upload_atlas(frame->gpu, x, y, width, height, staging);
    frame->stats->textUploadCount += 1u;
    frame->stats->textUploadBytes += (uint64_t)width * (uint64_t)height * 4u;
    free(staging);
}

static void cjgui_linux_append_background(const CjguiLinuxScenePaintFrame *frame, CjguiLinuxVertexBuilder *builder) {
    uint32_t drawableWidth = cjgui_linux_gpu_drawable_width(frame->gpu);
    uint32_t drawableHeight = cjgui_linux_gpu_drawable_height(frame->gpu);
    double red = frame->background[0];
    double green = frame->background[1];
    double blue = frame->background[2];
    double alpha = frame->background[3];
    if (alpha <= 0.0) alpha = 1.0;
    cjgui_linux_builder_rect(builder, 0.0, 0.0, (double)drawableWidth, (double)drawableHeight,
                             red, green, blue, alpha);
}

static void cjgui_linux_paint_single_line(const CjguiLinuxScenePaintFrame *frame, CjguiLinuxVertexBuilder *builder,
                                          const CjguiLinuxNodeSlot *slot, const char *body, double scale,
                                          double x, double y, double clipLeft, double clipTop,
                                          double clipRight, double clipBottom,
                                          const CjguiLinuxPaintTransform *transform,
                                          const CjguiLinuxClipAperture *aperture) {
    const CjguiInternalRendererComposableNode *node = &slot->node;
    CjguiLinuxActiveTextProxy *proxy = frame->proxy;
    int editing = cjgui_linux_text_proxy_at(proxy, node);
    const double bar = 1.5 * scale;
    const double fontSize = (node->fontSize > 0.0 ? node->fontSize : 14.0) * scale;
    const double inset = 6.0 * scale;
    const double left = x + inset, right = x + (double)node->width * scale - inset;
    if (right <= left) return;
    clipLeft = fmax(clipLeft, left);
    clipRight = fmin(clipRight, right);
    clipTop = fmax(clipTop, y);
    clipBottom = fmin(clipBottom, y + (double)node->height * scale);
    if (clipRight <= clipLeft || clipBottom <= clipTop) return;

    if (editing && proxy->value) body = proxy->value;
    size_t length = strlen(body);
    size_t caretByte = editing ? cjgui_linux_byte_offset_for_utf16(body, length, proxy->selectionEnd16) : 0u;
    size_t markStart = 0u, markEnd = 0u;
    char *composed = NULL;
    if (editing && frame->composition->compositionActive && frame->composition->compositionTextLength > 0u) {
        markStart = cjgui_linux_byte_offset_for_utf16(body, length, frame->composition->compositionStart16);
        size_t oldEnd = cjgui_linux_byte_offset_for_utf16(body, length,
            frame->composition->compositionStart16 + frame->composition->compositionReplaceLength16);
        size_t preeditLength = frame->composition->compositionTextLength;
        markEnd = markStart + preeditLength;
        if (oldEnd >= markStart && markEnd + length - oldEnd < CJGUI_LINUX_FORM_TEXT_CAPACITY) {
            size_t composedLength = markEnd + length - oldEnd;
            composed = (char *)malloc(composedLength + 1u);
            if (composed) {
                memcpy(composed, body, markStart);
                memcpy(composed + markStart, frame->composition->compositionText, preeditLength);
                memcpy(composed + markEnd, body + oldEnd, length - oldEnd + 1u);
                caretByte = markStart + cjgui_linux_byte_offset_for_utf16(
                    frame->composition->compositionText, preeditLength, frame->composition->compositionCaret16);
                body = composed;
                length = composedLength;
            }
        }
    }

    double caret = 0.0, contentWidth = 0.0, lineHeight = 0.0;
    if (cjgui_linux_text_single_line_metrics(frame->text, body, length, fontSize,
            node->fontWeight, node->fontFamily, caretByte, &caret, &contentWidth,
            &lineHeight) != CJGUI_LINUX_TEXT_OK) {
        free(composed);
        return;
    }
    double available = fmax(0.0, right - left - bar);
    double offset = 0.0;
    if (editing) {
        offset = fmin(proxy->scrollLeft, fmax(0.0, contentWidth - available));
        double localLeft = clipLeft - left;
        double localRight = fmax(localLeft, clipRight - left - bar);
        if (caret - offset < localLeft) offset = fmax(0.0, caret - localLeft);
        if (caret - offset > localRight) offset = caret - localRight;
        proxy->scrollLeft = offset;
    }
    double originX = left - offset;
    double originY = y + fmax(0.0, ((double)node->height * scale - lineHeight) * 0.5);
    if (editing && !composed && proxy->selectionStart16 != proxy->selectionEnd16) {
        size_t anchor = cjgui_linux_byte_offset_for_utf16(body, length, proxy->selectionStart16);
        double start = 0.0;
        if (cjgui_linux_text_single_line_metrics(frame->text, body, length, fontSize,
                node->fontWeight, node->fontFamily, anchor, &start, NULL, NULL) == CJGUI_LINUX_TEXT_OK) {
            cjgui_linux_builder_rect_painted(builder, transform, originX + fmin(start, caret), originY,
                fabs(caret - start), lineHeight, clipLeft, clipTop, clipRight, clipBottom,
                aperture, 0.25, 0.50, 0.85, 0.42);
        }
    }
    cjgui_linux_builder_text(builder, frame->text, body, fontSize, node->fontWeight, node->fontFamily,
        0.0, originX, originY, clipLeft, clipTop, clipRight, clipBottom, aperture, node->textRed,
        node->textGreen, node->textBlue, node->textAlpha, transform, 0u, 0, 1);
    if (composed) {
        double start = 0.0, end = 0.0;
        if (cjgui_linux_text_single_line_metrics(frame->text, body, length, fontSize, node->fontWeight,
                node->fontFamily, markStart, &start, NULL, NULL) == CJGUI_LINUX_TEXT_OK &&
            cjgui_linux_text_single_line_metrics(frame->text, body, length, fontSize, node->fontWeight,
                node->fontFamily, markEnd, &end, NULL, NULL) == CJGUI_LINUX_TEXT_OK) {
            cjgui_linux_builder_rect_painted(builder, transform, originX + start,
                originY + lineHeight - 2.0 * scale, end - start, 2.0 * scale,
                clipLeft, clipTop, clipRight, clipBottom, aperture, 0.15, 0.35, 0.90, 1.0);
        }
    }
    if (editing && frame->windowKey) {
        double caretX = fmax(clipLeft, fmin(originX + caret, clipRight - bar));
        if (composed || proxy->selectionStart16 == proxy->selectionEnd16) {
            cjgui_linux_builder_rect_painted(builder, transform, caretX, originY, bar, lineHeight,
                clipLeft, clipTop, clipRight, clipBottom, aperture,
                node->textRed, node->textGreen, node->textBlue, node->textAlpha);
        }
        *frame->imeSpot = (CjguiLinuxPaintImeSpot){1, caretX / scale, originY / scale, lineHeight / scale};
        if (cjgui_linux_trace_flag("CJGUI_LINUX_CARET_TRACE")) {
            fprintf(stderr, "CJGUI_LINUX_SINGLELINE node=%llu caret16=%u anchor16=%u x=%.2f y=%.2f h=%.2f "
                            "viewport=%.2f:%.2f offset=%.2f bytes=%zu\n",
                    (unsigned long long)node->nodeId, proxy->selectionEnd16, proxy->selectionStart16, caretX / scale,
                    originY / scale, lineHeight / scale, clipLeft / scale, clipRight / scale,
                    offset / scale, length);
        }
    }
    free(composed);
}

// Clip the image to its own rounded node box in local coordinates first.
// UVs come from the original fitted/fill rectangle, so clipping crops rather
// than stretches; the same paint transform then applies to image and outline.
// The ordinary device-space ancestor clip runs afterwards.
static void cjgui_linux_builder_image(CjguiLinuxVertexBuilder *builder,
                                      const CjguiLinuxPaintTransform *transform,
                                      double x, double y, double width, double height,
                                      double drawX, double drawY, double drawWidth, double drawHeight,
                                      double topLeft, double topRight,
                                      double bottomRight, double bottomLeft,
                                      double clipLeft, double clipTop, double clipRight, double clipBottom,
                                      const CjguiLinuxClipAperture *aperture,
                                      double r, double g, double b, double a) {
    if (!(drawWidth > 0.0) || !(drawHeight > 0.0)) return;
    CjguiLinuxPoint2D outline[4u * CJGUI_LINUX_RADIUS_SEGMENTS];
    uint32_t count = cjgui_linux_rounded_outline(x, y, width, height, topLeft, topRight,
        bottomRight, bottomLeft, outline, (uint32_t)(sizeof(outline) / sizeof(outline[0])));
    if (count < 3u) return;
    if (!cjgui_linux_builder_ensure_clip_scratch(builder)) return;
    CjguiLinuxPaintPoint *current = builder->clipA, *next = builder->clipB;
    for (uint32_t i = 0u; i < count; i += 1u) {
        current[i].x = outline[i].x; current[i].y = outline[i].y;
        current[i].u = (outline[i].x - drawX) / drawWidth;
        current[i].v = (outline[i].y - drawY) / drawHeight;
        current[i].r = r; current[i].g = g; current[i].b = b; current[i].a = a;
    }
    CjguiLinuxClipPlane imageBounds[4] = {
        { 1.0, 0.0, drawX }, { -1.0, 0.0, -(drawX + drawWidth) },
        { 0.0, 1.0, drawY }, { 0.0, -1.0, -(drawY + drawHeight) },
    };
    for (uint32_t i = 0u; i < 4u; i += 1u) {
        count = cjgui_linux_clip_polygon_plane(current, count, next, &imageBounds[i]);
        if (count < 3u) return;
        CjguiLinuxPaintPoint *swap = current; current = next; next = swap;
    }
    for (uint32_t i = 0u; i < count; i += 1u) {
        double px, py;
        cjgui_linux_paint_transform_point(transform, current[i].x, current[i].y, &px, &py);
        current[i].x = px; current[i].y = py;
    }
    // Allow boundary-vertex duplicates as well as intersections while clipping
    // the convex outline. Copy before the emitter reuses the builder scratch.
    CjguiLinuxPaintPoint clipped[4u * CJGUI_LINUX_RADIUS_SEGMENTS + 8u];
    if (count > sizeof(clipped) / sizeof(clipped[0])) return;
    memcpy(clipped, current, sizeof(clipped[0]) * count);
    cjgui_linux_builder_emit_clipped_points(builder, clipped, count,
        clipLeft, clipTop, clipRight, clipBottom, aperture);
}

static void cjgui_linux_append_scene(const CjguiLinuxScenePaintFrame *frame, CjguiLinuxVertexBuilder *builder) {
    double scale = cjgui_linux_gpu_scale(frame->gpu);
    if (scale <= 0.0) scale = 1.0;
    double drawableWidth = (double)cjgui_linux_gpu_drawable_width(frame->gpu);
    double drawableHeight = (double)cjgui_linux_gpu_drawable_height(frame->gpu);
    const CjguiLinuxScene *scene = frame->scene;
    if (!scene->valid) return;
    // effectGroup 有效组不透明度：按已接受的先序区间开关隔离层。组区间必须落
    // 在父组区间内；只有 normal 混合、无 mask/backdrop、opacity<1 且嵌套未超限
    // 的组走离屏合成，其余按内联绘制（不逐节点乘 alpha）。
    uint32_t openLayers = 0u;
    uint64_t layerEnds[CJGUI_LINUX_SCENE_GROUP_LEVELS] = {0u};
    double layerOpacities[CJGUI_LINUX_SCENE_GROUP_LEVELS] = {0.0};
    for (uint32_t i = 0u; i < scene->nodeCount; i += 1u) {
        while (openLayers > 0u && (uint64_t)i >= layerEnds[openLayers - 1u]) {
            cjgui_linux_builder_end_group(builder, layerOpacities[openLayers - 1u],
                                          drawableWidth, drawableHeight);
            openLayers -= 1u;
        }
        const CjguiLinuxNodeSlot *slot = &scene->slots[i];
        const CjguiInternalRendererComposableNode *node = &slot->node;
        if (node->effectGroupPresent == 1u) {
            const double groupOpacity = node->effectGroupOpacity;
            const uint32_t groupCount = node->effectGroupSubtreeCount;
            const int blendNormal = node->effectGroupBlendMode == 0u;
            const int noMask = node->effectMaskPresent == 0u;
            const int noBackdrop = node->effectBackdropBlurRadiusPoints == 0u;
            const int contained = openLayers == 0u ||
                                  (uint64_t)i + groupCount <= layerEnds[openLayers - 1u];
            if (groupCount > 0u && (uint64_t)i + groupCount <= scene->nodeCount && contained &&
                blendNormal && noMask && noBackdrop && isfinite(groupOpacity) &&
                groupOpacity >= 0.0 && groupOpacity < 1.0 &&
                openLayers < CJGUI_LINUX_SCENE_GROUP_LEVELS &&
                cjgui_linux_builder_begin_group(builder)) {
                layerEnds[openLayers] = (uint64_t)i + groupCount;
                layerOpacities[openLayers] = groupOpacity;
                openLayers += 1u;
            }
        }
        if (node->nodeKind == 0u) continue;
        if (node->width <= 0 || node->height <= 0) continue;
        double x = ((double)node->x + cjgui_linux_slot_translate_x(slot)) * scale;
        double y = ((double)node->y + cjgui_linux_slot_translate_y(slot)) * scale;
        double width = (double)node->width * scale;
        double height = (double)node->height * scale;
        double clipX = 0.0, clipY = 0.0, clipRight = drawableWidth, clipBottom = drawableHeight;
        if (!cjgui_linux_slot_clip_bounds(slot, scale, drawableWidth, drawableHeight,
                                          &clipX, &clipY, &clipRight, &clipBottom)) continue;
        // ---- 效果字段现状（2026-11-16 更新；旧注释已过期） ----
        // iconTint*: 图片纹理路径已接通（image domain 解码/上传 + 按 tint 乘色），
        //   由本函数后面的 image 分支实际消费；iconTintAlpha == 0 时乘系数为 1。
        // effectGroupPresent/SubtreeCount/Opacity: 有效组不透明度走隔离合成——
        //   本函数按先序区间开关 builder 层，present 时由 GPU 把子树画进离屏目标
        //   再整体合成一次（见 cjgui_linux_vulkan.c 的 draw_segments）。仅当
        //   blendMode=normal、无 effectMask、无 backdrop、opacity < 1 且嵌套在
        //   CJGUI_LINUX_SCENE_GROUP_LEVELS 内时隔离；其它组合按内联绘制，
        //   不逐节点乘 alpha 冒充整组合成。
        // effectBackdropBlurRadiusPoints: 仍需采样已绘背景（framebuffer copy 或
        //   历史目标），本管线尚未实现；声明的 fallback 只有 unblurred，因此
        //   不画模糊，也不把未实现写成已支持。
        // Rounded fill/stroke, corner radii and the rounded ancestor aperture
        // are painted by the CPU geometry below; the triangle pipeline itself
        // stays unchanged and samples the same atlas.
        CjguiLinuxPaintTransform transform = cjgui_linux_slot_paint_transform(slot, scale);
        CjguiLinuxClipAperture aperture;
        (void)cjgui_linux_slot_clip_aperture(slot, scale, clipX, clipY, clipRight, clipBottom,
                                             &aperture);
        if (aperture.empty) continue;
        cjgui_linux_builder_shadow(builder, node, &transform, scale, x, y, width, height,
            clipX, clipY, clipRight, clipBottom, &aperture);
        double cornerTopLeft = 0.0, cornerTopRight = 0.0, cornerBottomRight = 0.0, cornerBottomLeft = 0.0;
        cjgui_linux_node_corner_radii(node, &cornerTopLeft, &cornerTopRight,
                                      &cornerBottomRight, &cornerBottomLeft);
        int roundedShape = cornerTopLeft > 0.0 || cornerTopRight > 0.0 ||
                           cornerBottomRight > 0.0 || cornerBottomLeft > 0.0;
        int hasGradient = cjgui_linux_node_has_gradient(node);
        double left = x < clipX ? clipX : x;
        double top = y < clipY ? clipY : y;
        double right = (x + width) > clipRight ? clipRight : (x + width);
        double bottom = (y + height) > clipBottom ? clipBottom : (y + height);
        if (right <= left || bottom <= top) {
            if (!cjgui_linux_slot_transform_reaches_clip(&transform, width, height,
                                                         clipX, clipY, clipRight, clipBottom)) continue;
        }
        // Paint-only transform: layout stays authoritative. A turned/scaled node
        // lays its text out on the whole visual rect and lets the polygon
        // clipper trim what leaves the ancestor aperture; the untransformed path
        // keeps the historical pre-clip intersection.
        double boxLeft = transform.active ? x : left;
        double boxTop = transform.active ? y : top;
        double boxRight = transform.active ? (x + width) : right;
        double boxBottom = transform.active ? (y + height) : bottom;
        double fillLeft = x > clipX ? x : clipX;
        double fillTop = y > clipY ? y : clipY;
        double fillRight = (x + width) < clipRight ? (x + width) : clipRight;
        double fillBottom = (y + height) < clipBottom ? (y + height) : clipBottom;
        if (roundedShape || hasGradient) {
            // The rounded outline carries both the shape and the gradient
            // ramp; gradient replaces the flat fill exactly as on macOS.
            if (node->fillAlpha > 0.0 || hasGradient) {
                cjgui_linux_builder_rounded_fill(builder, node, &transform, x, y, width, height,
                                                 clipX, clipY, clipRight, clipBottom, &aperture);
            }
        } else if (node->fillAlpha > 0.0) {
            if (transform.active) {
                // 旋转/缩放下的填充按整块四边形提交，再对设备像素 clip 做凸多边形
                // 裁剪；未旋转节点仍走原来的"先相交再画"路径，字节不变。
                cjgui_linux_builder_rect_painted(builder, &transform, x, y, width, height,
                                                 clipX, clipY, clipRight, clipBottom, &aperture,
                                                 node->fillRed, node->fillGreen, node->fillBlue, node->fillAlpha);
            } else if (fillRight > fillLeft && fillBottom > fillTop) {
                if (aperture.active) {
                    cjgui_linux_builder_rect_clipped(builder, fillLeft, fillTop,
                                                     fillRight - fillLeft, fillBottom - fillTop,
                                                     clipX, clipY, clipRight, clipBottom, &aperture,
                                                     node->fillRed, node->fillGreen,
                                                     node->fillBlue, node->fillAlpha);
                } else {
                    cjgui_linux_builder_rect(builder, fillLeft, fillTop, fillRight - fillLeft,
                                             fillBottom - fillTop,
                                             node->fillRed, node->fillGreen, node->fillBlue, node->fillAlpha);
                }
            }
        }
        if (node->borderWidth > 0u && node->borderAlpha > 0.0 && width > 0.0 && height > 0.0) {
            double thickness = (double)node->borderWidth * scale;
            if (thickness > width * 0.5) thickness = width * 0.5;
            if (thickness > height * 0.5) thickness = height * 0.5;
            double bx0 = x > clipX ? x : clipX;
            double by0 = y > clipY ? y : clipY;
            double bx1 = (x + width) < clipRight ? (x + width) : clipRight;
            double by1 = (y + height) < clipBottom ? (y + height) : clipBottom;
            if (roundedShape) {
                cjgui_linux_builder_rounded_border(builder, node, &transform, x, y, width, height,
                                                   thickness, clipX, clipY, clipRight, clipBottom,
                                                   &aperture);
            } else if (transform.active) {
                // 边框四条边同样按节点自己的变换提交，并由多边形裁剪收口。
                double tx0 = x, ty0 = y, tx1 = x + width, ty1 = y + height;
                cjgui_linux_builder_rect_painted(builder, &transform, tx0, ty0, tx1 - tx0, thickness,
                                                 clipX, clipY, clipRight, clipBottom, &aperture,
                                                 node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha);
                cjgui_linux_builder_rect_painted(builder, &transform, tx0, ty1 - thickness, tx1 - tx0, thickness,
                                                 clipX, clipY, clipRight, clipBottom, &aperture,
                                                 node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha);
                cjgui_linux_builder_rect_painted(builder, &transform, tx0, ty0 + thickness, thickness,
                                                 (ty1 - ty0) - 2.0 * thickness,
                                                 clipX, clipY, clipRight, clipBottom, &aperture,
                                                 node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha);
                cjgui_linux_builder_rect_painted(builder, &transform, tx1 - thickness, ty0 + thickness,
                                                 thickness, (ty1 - ty0) - 2.0 * thickness,
                                                 clipX, clipY, clipRight, clipBottom, &aperture,
                                                 node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha);
            } else if (bx1 > bx0 && by1 > by0) {
                cjgui_linux_builder_rect_clipped(builder, bx0, by0, bx1 - bx0, thickness,
                                                 clipX, clipY, clipRight, clipBottom, &aperture,
                                                 node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha);
                cjgui_linux_builder_rect_clipped(builder, bx0, by1 - thickness, bx1 - bx0, thickness,
                                                 clipX, clipY, clipRight, clipBottom, &aperture,
                                                 node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha);
                cjgui_linux_builder_rect_clipped(builder, bx0, by0 + thickness, thickness,
                                                 (by1 - by0) - 2.0 * thickness,
                                                 clipX, clipY, clipRight, clipBottom, &aperture,
                                                 node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha);
                cjgui_linux_builder_rect_clipped(builder, bx1 - thickness, by0 + thickness, thickness,
                                                 (by1 - by0) - 2.0 * thickness,
                                                 clipX, clipY, clipRight, clipBottom, &aperture,
                                                 node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha);
            }
        }
        if (node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE &&
            slot->imageResourcePath != NULL && slot->imageResourcePath[0] != '\0') {
            uint32_t sourceWidth = 0u, sourceHeight = 0u, imageSlot = UINT32_MAX;
            if (cjgui_linux_image_texture(frame->image, slot->imageResourcePath,
                                          slot->imageResourceId, slot->imageResourceVersion,
                                          &sourceWidth, &sourceHeight, &imageSlot) &&
                imageSlot != UINT32_MAX && sourceWidth > 0u && sourceHeight > 0u) {
                double sourceW = (double)sourceWidth;
                double sourceH = (double)sourceHeight;
                double fit = node->imageContentMode == 2u
                                 ? fmax(width / sourceW, height / sourceH)
                                 : fmin(width / sourceW, height / sourceH);
                double drawWidth = sourceW * fit;
                double drawHeight = sourceH * fit;
                double drawX = x + (width - drawWidth) * 0.5;
                double drawY = y + (height - drawHeight) * 0.5;
                double tintRed = node->iconTintAlpha > 0.0 ? node->iconTintRed : 1.0;
                double tintGreen = node->iconTintAlpha > 0.0 ? node->iconTintGreen : 1.0;
                double tintBlue = node->iconTintAlpha > 0.0 ? node->iconTintBlue : 1.0;
                double tintAlpha = node->iconTintAlpha > 0.0 ? node->iconTintAlpha : 1.0;
                builder->desiredSlot = imageSlot;
                cjgui_linux_builder_image(builder, &transform, x, y, width, height,
                                          drawX, drawY, drawWidth, drawHeight,
                                          cornerTopLeft * scale, cornerTopRight * scale,
                                          cornerBottomRight * scale, cornerBottomLeft * scale,
                                          clipX, clipY, clipRight, clipBottom, &aperture,
                                          tintRed, tintGreen, tintBlue, tintAlpha);
                builder->desiredSlot = UINT32_MAX;
                // 图像纹理已覆盖节点内容；文字字段对图片节点没有正文，继续
                // 走原有文字路径只会是空串。
            }
        }
        if (node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC) {
            CjguiLinuxVectorGeometry geometry;
            if (slot->value != NULL && cjgui_linux_vector_parse_payload(slot->value, &geometry)) {
                CjguiLinuxVectorSink vectorSink = {
                    builder, node, &transform, clipX, clipY, clipRight, clipBottom, &aperture,
                };
                cjgui_linux_vector_paint_graphic(&geometry, x, y, width, height,
                                                 cjgui_linux_vector_submit, &vectorSink);
            }
            continue;
        }
        int isBoolean = node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT;
        double booleanTextLeft = 0.0;
        if (isBoolean) {
            cjgui_linux_paint_boolean(frame, builder, slot, &transform, boxLeft, boxTop,
                                      boxRight, boxBottom, scale, clipX, clipY, clipRight,
                                      clipBottom, &aperture, &booleanTextLeft);
        }
        const char *body = cjgui_linux_node_body(slot);
        if (cjgui_linux_single_line_kind(node->nodeKind)) {
            cjgui_linux_paint_single_line(frame, builder, slot, body, scale, x, y, clipX, clipY,
                                          clipRight, clipBottom, &transform, &aperture);
            continue;
        }
        double textAlpha = node->textAlpha;
        if (isBoolean && (node->isInteractive == 0u || node->isReadOnly != 0u)) {
            textAlpha *= 0.55;
        }
        if (!body || !body[0] || textAlpha <= 0.0) continue;
        // 全部按设备像素做，避免逻辑/设备两套坐标混算：文字模块只把 fontSize 当
        // 像素尺寸用，所以这里直接传 scale 后的值，clip 与 maxWidth 也用设备像素。
        int multiline = node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
        int labelText = node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
        double deviceInset = 6.0 * scale;
        // The common label layout subtracts 7pt on each side and reserves
        // 2pt above and below the full wrapped block. Inputs keep their
        // own padding for the shared caret and selection geometry below.
        double textInset = labelText ? 7.0 * scale : deviceInset;
        double textLeft = isBoolean ? booleanTextLeft : (boxLeft + textInset);
        double textRight = boxRight - textInset;
        if (textRight <= textLeft) continue;
        // maxLines/textOverflow are real paint limits here: the layout prefix is
        // cut at line maxLines and an enabled ellipsis replaces the visible tail
        // with U+2026. The semantic node value stays the full original string.
        uint32_t lineLimit = node->maxLines;
        int ellipsis = node->ellipsisEnabled != 0u;
        if (lineLimit == 0u && ellipsis) lineLimit = 1u;
        double fontSizePoints = node->fontSize > 0.0 ? node->fontSize : 14.0;
        double fontSizeDevice = fontSizePoints * scale;
        double lineHeightDevice = cjgui_linux_text_line_height(frame->text, fontSizePoints,
                                                               node->fontWeight, node->fontFamily) * scale;
        if (lineHeightDevice <= 0.0) lineHeightDevice = fontSizeDevice * 1.2;
        double originY = labelText ? (boxTop + 2.0 * scale)
                                   : (multiline ? (boxTop + deviceInset * 0.5)
                                                : (boxTop + ((boxBottom - boxTop) - lineHeightDevice) * 0.5));
        if (originY < boxTop) originY = boxTop;
        // Multiline proxy scroll is view state shared by paint, caret, selection
        // and hit-test. It clips inside the node instead of moving the node.
        double textScrollTop = 0.0;
        if (multiline && frame->proxy->active && frame->proxy->nodeId == node->nodeId) {
            textScrollTop = frame->proxy->scrollTop;
        }
        double drawOriginY = originY - textScrollTop * scale;
        int clipTextToNode = multiline || labelText;
        double textClipTop = clipTextToNode && clipY < boxTop ? boxTop : clipY;
        double textClipBottom = clipTextToNode && clipBottom > boxBottom ? boxBottom : clipBottom;
        CjguiLinuxParsedRuns parsed;
        int styled = slot->encodedRuns && slot->encodedRuns[0] &&
            cjgui_linux_parse_runs(slot->encodedRuns, body, strlen(body), &parsed) &&
            (parsed.count != 0u || parsed.selectionCount != 0u);
        // An accepted explicit decoration already paints this fragment's
        // intersection. The native proxy remains the fallback for inputs.
        CjguiLinuxActiveTextProxy *proxy = frame->proxy;
        // The proxy keeps directional anchor/focus; painting and offsets use
        // the ordered span so a reverse selection is drawn as well.
        uint32_t selectionLow16 = proxy->selectionStart16 < proxy->selectionEnd16
                                      ? proxy->selectionStart16
                                      : proxy->selectionEnd16;
        uint32_t selectionHigh16 = proxy->selectionStart16 < proxy->selectionEnd16
                                       ? proxy->selectionEnd16
                                       : proxy->selectionStart16;
        if (proxy->active && proxy->nodeId == node->nodeId && proxy->value &&
            selectionHigh16 > selectionLow16 && !(styled && parsed.selectionCount != 0u)) {
            double x0 = 0.0, x1 = 0.0, top0 = 0.0, top1 = 0.0, lineHeight = 0.0;
            size_t lineStart = 0u, lineEnd = 0u;
            uint32_t lineIndex = 0u;
            size_t startByte = cjgui_linux_byte_offset_for_utf16(proxy->value, strlen(proxy->value),
                                                                selectionLow16);
            size_t endByte = cjgui_linux_byte_offset_for_utf16(proxy->value, strlen(proxy->value),
                                                              selectionHigh16);
            if (cjgui_linux_text_caret_position(frame->text, proxy->value, strlen(proxy->value),
                                                fontSizePoints, node->fontWeight, node->fontFamily,
                                                node->width - 12.0, startByte, &x0, &top0, &lineHeight,
                                                &lineIndex, &lineStart, &lineEnd) == CJGUI_LINUX_TEXT_OK &&
                cjgui_linux_text_caret_position(frame->text, proxy->value, strlen(proxy->value),
                                                fontSizePoints, node->fontWeight, node->fontFamily,
                                                node->width - 12.0, endByte, &x1, &top1, &lineHeight,
                                                &lineIndex, &lineStart, &lineEnd) == CJGUI_LINUX_TEXT_OK) {
                // Shift+End on a soft-wrapped line belongs to that visual
                // line's end, not the next line's zero column.
                if (proxy->lineAffinityPrevious && selectionHigh16 == proxy->selectionEnd16) {
                    uint32_t visualLines = 0u;
                    if (cjgui_linux_text_line_count(frame->text, proxy->value,
                                                    strlen(proxy->value), fontSizePoints,
                                                    node->fontWeight, node->fontFamily,
                                                    node->width - 12.0, &visualLines) ==
                        CJGUI_LINUX_TEXT_OK) {
                        for (uint32_t visual = 0u; visual < visualLines; visual += 1u) {
                            double rx = 0.0, ry = 0.0, rw = 0.0, rh = 0.0;
                            size_t rs = 0u, re = 0u;
                            if (cjgui_linux_text_line_rect(frame->text, proxy->value,
                                                           strlen(proxy->value), fontSizePoints,
                                                           node->fontWeight, node->fontFamily,
                                                           node->width - 12.0, visual, &rx, &ry,
                                                           &rw, &rh, &rs, &re) != CJGUI_LINUX_TEXT_OK) {
                                break;
                            }
                            if (re == endByte && rs < re) {
                                x1 = rw;
                                top1 = ry;
                                break;
                            }
                        }
                    }
                }
                double selectionTop = drawOriginY + top0 * scale;
                double selectionHeight = lineHeightDevice;
                double selectionLeft = textLeft + x0 * scale;
                double selectionRight = textLeft + x1 * scale;
                if (selectionRight > selectionLeft && selectionHeight > 0.0) {
                    cjgui_linux_builder_rect_painted(builder, &transform, selectionLeft, selectionTop,
                                                     selectionRight - selectionLeft, selectionHeight,
                                                     clipX, clipY, clipRight, clipBottom,
                                                     &aperture,
                                                     0.25, 0.50, 0.85, 0.42);
                }
            }
        }
        // 组合态投影：Linux 没有系统文本视图替我们画 preedit，所以在代理节点的
        // 已接受几何上把 draft 插进原来被替换的区间。只改这一帧的绘制串；
        // owner 正文和镜像都不提前写入。
        char *composed = NULL;
        const char *drawBody = body;
        if (proxy->active && proxy->nodeId == node->nodeId && frame->composition->compositionActive &&
            frame->composition->compositionTextLength > 0u) {
            const char *source = proxy->value ? proxy->value : "";
            size_t sourceLength = strlen(source);
            size_t startByte = cjgui_linux_byte_offset_for_utf16(source, sourceLength,
                                                                frame->composition->compositionStart16);
            size_t endByte = cjgui_linux_byte_offset_for_utf16(
                source, sourceLength,
                frame->composition->compositionStart16 + frame->composition->compositionReplaceLength16);
            if (endByte < startByte) endByte = startByte;
            size_t composedLength = startByte + frame->composition->compositionTextLength + (sourceLength - endByte);
            if (composedLength < CJGUI_LINUX_FORM_TEXT_CAPACITY) {
                composed = (char *)malloc(composedLength + 1u);
                if (composed != NULL) {
                    memcpy(composed, source, startByte);
                    memcpy(composed + startByte, frame->composition->compositionText,
                           frame->composition->compositionTextLength);
                    memcpy(composed + startByte + frame->composition->compositionTextLength,
                           source + endByte, sourceLength - endByte);
                    composed[composedLength] = '\0';
                    drawBody = composed;
                }
            }
        }
        if (composed == NULL && styled) {
            cjgui_linux_builder_styled_text(builder, frame->text, drawBody, slot->encodedRuns, &parsed,
                                            fontSizeDevice, node->fontWeight, node->fontFamily,
                                            textRight - textLeft, textLeft, drawOriginY, clipX,
                                            textClipTop, clipRight, textClipBottom, &aperture,
                                            node->textRed, node->textGreen, node->textBlue,
                                            textAlpha, transform.active ? &transform : NULL,
                                            lineLimit, ellipsis);
        } else {
            cjgui_linux_builder_text(builder, frame->text, drawBody, fontSizeDevice,
                                     node->fontWeight, node->fontFamily, textRight - textLeft,
                                     textLeft, drawOriginY, clipX, textClipTop, clipRight,
                                     textClipBottom, &aperture, node->textRed, node->textGreen,
                                     node->textBlue, textAlpha,
                                     transform.active ? &transform : NULL, lineLimit, ellipsis, 0);
        }
        if (composed != NULL) {
            // preedit 下划线：让用户看得到组合段（系统 IME 的候选窗另有定位）。
            double x0 = 0.0, x1 = 0.0, top0 = 0.0, top1 = 0.0, lineHeight = 0.0;
            size_t lineStart = 0u, lineEnd = 0u;
            uint32_t lineIndex = 0u;
            size_t drawLength = strlen(drawBody);
            size_t startByte = cjgui_linux_byte_offset_for_utf16(
                drawBody, drawLength, frame->composition->compositionStart16);
            size_t endByte = cjgui_linux_byte_offset_for_utf16(
                drawBody, drawLength,
                frame->composition->compositionStart16 +
                    cjgui_linux_utf16_length(frame->composition->compositionText,
                                             frame->composition->compositionTextLength));
            if (cjgui_linux_text_caret_position(frame->text, drawBody, drawLength, fontSizePoints,
                                                node->fontWeight, node->fontFamily,
                                                node->width - 12.0, startByte, &x0, &top0,
                                                &lineHeight, &lineIndex, &lineStart, &lineEnd) ==
                    CJGUI_LINUX_TEXT_OK &&
                cjgui_linux_text_caret_position(frame->text, drawBody, drawLength, fontSizePoints,
                                                node->fontWeight, node->fontFamily,
                                                node->width - 12.0, endByte, &x1, &top1,
                                                &lineHeight, &lineIndex, &lineStart, &lineEnd) ==
                    CJGUI_LINUX_TEXT_OK) {
                double underlineLeft = textLeft + x0 * scale;
                double underlineRight = textLeft + x1 * scale;
                if (underlineRight > underlineLeft) {
                    cjgui_linux_builder_rect_painted(builder, &transform, underlineLeft,
                                                     drawOriginY + top0 * scale + lineHeightDevice - 2.0 * scale,
                                                     underlineRight - underlineLeft, 2.0 * scale,
                                                     clipX, clipY, clipRight, clipBottom,
                                                     &aperture,
                                                     0.15, 0.35, 0.90, 1.0);
                }
                // The preedit caret is a character index inside the preedit,
                // not "the end of the string". Map it through UTF-16 to the
                // composed body and use the same layout position for both the
                // visible bar and the system candidate spot.
                uint32_t preeditUnits = cjgui_linux_utf16_length(
                    frame->composition->compositionText, frame->composition->compositionTextLength);
                uint32_t caret16 = frame->composition->compositionCaret16 > preeditUnits
                                       ? preeditUnits
                                       : frame->composition->compositionCaret16;
                uint32_t caretAbsolute16 = frame->composition->compositionStart16 + caret16;
                size_t caretByte = cjgui_linux_byte_offset_for_utf16(
                    drawBody, drawLength, caretAbsolute16);
                double xc = x1, topc = top1, lineHeightC = lineHeight;
                uint32_t lineIndexC = 0u;
                size_t lineStartC = 0u, lineEndC = 0u;
                int caretMapped =
                    cjgui_linux_text_caret_position(frame->text, drawBody, drawLength, fontSizePoints,
                                                    node->fontWeight, node->fontFamily,
                                                    node->width - 12.0, caretByte, &xc, &topc,
                                                    &lineHeightC, &lineIndexC, &lineStartC,
                                                    &lineEndC) == CJGUI_LINUX_TEXT_OK;
                if (caretMapped) {
                    double caretHeightDevice = lineHeightC * scale;
                    if (caretHeightDevice <= 0.0) caretHeightDevice = lineHeightDevice;
                    cjgui_linux_builder_rect_painted(builder, &transform,
                                                     textLeft + xc * scale,
                                                     drawOriginY + topc * scale,
                                                     1.5 * scale, caretHeightDevice,
                                                     clipX, clipY, clipRight, clipBottom,
                                                     &aperture,
                                                     0.10, 0.10, 0.10, 1.0);
                }
                // 候选窗定位消费同一份光标几何：使用真实 preedit caret 所在行，
                // 而不是把整个预编辑串的末尾当光标。绘制坐标是设备像素，
                // set_ime_spot 收窗口逻辑点（内部再乘 scale）。
                // 旋转/缩放节点的候选位置仍按未变换的光标几何上报（输入法定位不随
                // 旋转，和 macOS 一致；这里不作为已验证能力宣传）。
                if (scale > 0.0) {
                    double spotX = textLeft / scale + xc;
                    double spotY = (drawOriginY + topc * scale + lineHeightC * scale) / scale;
                    *frame->imeSpot = (CjguiLinuxPaintImeSpot){1, spotX, spotY, lineHeightC};
                }
            }
            free(composed);
        }
    }
    while (openLayers > 0u) {
        cjgui_linux_builder_end_group(builder, layerOpacities[openLayers - 1u],
                                      drawableWidth, drawableHeight);
        openLayers -= 1u;
    }
    // 输入光标条：由共同层每轮用已接受布局重新声明；nodeId<0 表示撤回。
    // 组合期间由 preedit caret 条接管，避免在替换段起点再画一条旧 caret，
    // 让用户误以为组合光标在那里。
    if (!frame->composition->compositionActive && frame->caret->caretNodeId >= 0 &&
        !(frame->proxy->active && cjgui_linux_single_line_kind(frame->proxy->nodeKind) &&
          frame->proxy->nodeId == (uint64_t)frame->caret->caretNodeId) &&
        frame->caret->caretWidth > 0.0 && frame->caret->caretHeight > 0.0) {
        cjgui_linux_builder_rect(builder, frame->caret->caretX * scale, frame->caret->caretY * scale,
                                 frame->caret->caretWidth * scale, frame->caret->caretHeight * scale,
                                 0.10, 0.10, 0.10, 1.0);
    }
}

int cjgui_linux_scene_prepare_text_paint(CjguiLinuxSceneTextPaint *paint,
                                        CjguiLinuxScene *scene, int snapshotLiveValue) {
    static const CjguiLinuxCompositionPaint emptyComposition;
    CjguiLinuxActiveTextProxy *proxy = &paint->proxy;
    if (!proxy->active) return 1;

    CjguiLinuxNodeSlot *slot = NULL;
    for (uint32_t i = 0; i < scene->nodeCount; ++i) {
        if (cjgui_linux_text_proxy_at(proxy, &scene->slots[i].node)) {
            slot = &scene->slots[i];
            break;
        }
    }
    if (!slot || (proxy->ordinary && (!slot->node.isInteractive || slot->node.isReadOnly))) {
        proxy->active = 0;
        paint->composition = &emptyComposition;
        return 1;
    }

    if (slot->node.preservesActiveLocalText) {
        if (snapshotLiveValue) {
            char *body = cjgui_linux_strdup(proxy->value ? proxy->value : "");
            if (!body) return 0;
            free(slot->value);
            slot->value = body;
        }
        return 1;
    }

    const char *body = slot->value ? slot->value : "";
    if (proxy->value && strcmp(proxy->value, body) == 0) return 1;
    if (proxy->ordinary) {
        paint->replacement = cjgui_linux_strdup(body);
        if (!paint->replacement) return 0;
        proxy->value = paint->replacement;
        const uint32_t units = cjgui_linux_utf16_length(body, strlen(body));
        if (paint->composition->compositionActive || proxy->selectionStart16 > units)
            proxy->selectionStart16 = units;
        if (paint->composition->compositionActive || proxy->selectionEnd16 > units)
            proxy->selectionEnd16 = units;
    } else {
        // The owner installs its new proxy from the accepted binding. The
        // candidate body already carries the declared styled selection.
        proxy->active = 0;
    }
    paint->composition = &emptyComposition;
    return 1;
}

static void cjgui_linux_scene_rebuild_drawable(const CjguiLinuxScenePaintFrame *frame) {
    uint32_t width = 0, height = 0;
    (void)cjgui_linux_window_size(frame->window, &width, &height, NULL);
    (void)cjgui_linux_gpu_resize(frame->gpu, width, height);
}

CjguiInternalRendererStatus cjgui_linux_scene_paint_frame(const CjguiLinuxScenePaintFrame *frame) {
    CjguiLinuxVertexBuilder builder;
    memset(&builder, 0, sizeof(builder));
    builder.desiredSlot = UINT32_MAX;
    builder.activeGroup = UINT32_MAX;
    cjgui_linux_append_background(frame, &builder);
    cjgui_linux_append_scene(frame, &builder);
    // 文本整形会在 append_scene 中把本帧首次出现的字形写进图集。上传必须在
    // 整形之后：否则本轮新增字形要等下一次 present 才进纹理，而外部 owner
    // 更新等一次性刷新之后窗口会静置，新正文就一直显示为空，直到下一次输入。
    cjgui_linux_upload_atlas(frame);
    if (builder.failed) {
        cjgui_linux_builder_release(&builder);
        return CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE;
    }

    float clear[4] = { (float)frame->clear[0], (float)frame->clear[1], (float)frame->clear[2],
                       (float)frame->clear[3] };
    int status = cjgui_linux_gpu_begin_frame(frame->gpu, clear);
    if (status == CJGUI_LINUX_GPU_OUT_OF_DATE) {
        cjgui_linux_scene_rebuild_drawable(frame);
        cjgui_linux_builder_release(&builder);
        return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
    }
    if (status != CJGUI_LINUX_GPU_OK) {
        cjgui_linux_builder_release(&builder);
        return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
    }
    if (cjgui_linux_trace_flag("CJGUI_LINUX_PRESENT_TRACE") && (frame->frameIndex % 600u) == 0u) {
        fprintf(stderr, "CJGUI_LINUX_PRESENT frame=%llu nodes=%u vertices=%u accepted=%d candidate=%d\n",
                (unsigned long long)frame->frameIndex, frame->scene->nodeCount, builder.count,
                frame->scene->valid, frame->candidateValid);
    }
    if (builder.count > 0u) {
        // 一次提交整帧：段表/组结构按同布局交给 GPU，分层绘制由后端完成。
        int drawStatus = cjgui_linux_gpu_draw_segments(
            frame->gpu, builder.vertices, builder.count,
            (const CjguiLinuxGpuSegment *)builder.segments, builder.segmentCount,
            (const CjguiLinuxGpuGroup *)builder.groups, builder.groupCount);
        if (drawStatus != CJGUI_LINUX_GPU_OK) {
            cjgui_linux_builder_release(&builder);
            return CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE;
        }
    }
    cjgui_linux_builder_release(&builder);
    int endStatus = cjgui_linux_gpu_end_frame(frame->gpu);
    if (endStatus == CJGUI_LINUX_GPU_OUT_OF_DATE) {
        cjgui_linux_scene_rebuild_drawable(frame);
        return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
    }
    return endStatus == CJGUI_LINUX_GPU_OK || endStatus == CJGUI_LINUX_GPU_SUBOPTIMAL
        ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE;
}
