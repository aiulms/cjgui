/* cjgui_windows_renderer_geometry.c -- PROTOTYPE generated from cjgui_windows_renderer.c
   UTF-8/16 与 ICU 分段工具、哈希、节点查找与命中几何、DWrite 文本几何查询及导出 */
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <windowsx.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <dwrite.h>
#include <dxgi.h>
#include <imm.h>
#include <errno.h>
#include <float.h>
#include <limits.h>
#include <math.h>
#include <winreg.h>
#include <stdint.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cjgui_windows_renderer_internal.h"

CjguiInternalRendererStatus cjgui_internal_renderer_grapheme_cluster_range(
    const char *utf8, uint64_t declaredLength, uint64_t offsetByte,
    uint64_t *outStartByte, uint64_t *outEndByte); /* forward, L9019 */
static CjguiInternalRendererStatus set_diagnostic_overlay_impl(uint64_t token, uint32_t flags,
    uint64_t selectedNodeId, uint8_t hasSelection); /* forward, L16521 */
static CjguiInternalRendererStatus hit_test_composable_text_impl(uint64_t token, uint64_t nodeId,
    double x, double y, uint64_t expectedSceneVersion, uint32_t *outByteOffset,
    uint32_t *outAffinity); /* forward, L16599 */
static int32_t text_line_rect_count_impl(uint64_t token, uint64_t nodeId,
    int64_t startByte, int64_t endByte, int32_t maxRects, uint64_t expectedSceneVersion); /* forward, L16672 */


static int windows_point_in_rounded_rect(double x, double y, double left, double top,
    double width, double height, double radius) {
    if (!isfinite(x) || !isfinite(y) || !isfinite(left) || !isfinite(top) ||
        !isfinite(width) || !isfinite(height) || width <= 0.0 || height <= 0.0)
        return 0;
    double right = left + width, bottom = top + height;
    if (x < left || x >= right || y < top || y >= bottom) return 0;
    if (!(radius > 0.0)) return 1;
    double limit = fmin(width, height) * 0.5;
    if (radius > limit) radius = limit;
    double nearestX = x < left + radius ? left + radius : x >= right - radius ? right - radius : x;
    double nearestY = y < top + radius ? top + radius : y >= bottom - radius ? bottom - radius : y;
    double dx = x - nearestX, dy = y - nearestY;
    return dx * dx + dy * dy <= radius * radius;
}

void cjgui_win_clip_constraint(const CjguiWindowsSceneNode *entry, uint32_t index,
    double *x, double *y, double *width, double *height, double *radius) {
    const CjguiInternalRendererComposableNode *node = &entry->node;
    const CjguiInternalRendererComposableGeometry *geometry = &entry->geometry;
    switch (index) {
        case 0:
            *x = (double)node->clip0X + geometry->clip0X;
            *y = (double)node->clip0Y + geometry->clip0Y;
            *radius = node->clip0CornerRadius;
            break;
        case 1:
            *x = (double)node->clip1X + geometry->clip1X;
            *y = (double)node->clip1Y + geometry->clip1Y;
            *radius = node->clip1CornerRadius;
            break;
        case 2:
            *x = (double)node->clip2X + geometry->clip2X;
            *y = (double)node->clip2Y + geometry->clip2Y;
            *radius = node->clip2CornerRadius;
            break;
        default:
            *x = (double)node->clip3X + geometry->clip3X;
            *y = (double)node->clip3Y + geometry->clip3Y;
            *radius = node->clip3CornerRadius;
            break;
    }
    if (node->clipConstraintCount == 0u) {
        *x = (double)node->clipX;
        *y = (double)node->clipY;
        *width = (double)node->clipWidth;
        *height = (double)node->clipHeight;
        *radius = node->clipCornerRadius;
    } else {
        switch (index) {
            case 0: *width = (double)node->clip0Width; *height = (double)node->clip0Height; break;
            case 1: *width = (double)node->clip1Width; *height = (double)node->clip1Height; break;
            case 2: *width = (double)node->clip2Width; *height = (double)node->clip2Height; break;
            default: *width = (double)node->clip3Width; *height = (double)node->clip3Height; break;
        }
    }
}

// Paint scissor for the rectangular clip chain: every ancestor aperture
// intersects, each shifted by the owner offset mirrored in the sidecar. This
// matches the hit-test chain; a non-positive constraint means "no constraint".
// Corner radii stay unpainted here (the scissor is the only clip primitive).
int cjgui_win_node_clip_bounds(const CjguiWindowsSceneNode *entry, double scale,
    LONG width, LONG height, LONG *outLeft, LONG *outTop, LONG *outRight, LONG *outBottom) {
    if (!entry || !(scale > 0.0)) return 0;
    const CjguiInternalRendererComposableNode *node = &entry->node;
    uint32_t count = node->clipConstraintCount;
    if (count > 4u) return 0;
    double left = 0.0, top = 0.0, right = (double)width, bottom = (double)height;
    if (count == 0u) {
        if (node->clipWidth > 0.0 && node->clipHeight > 0.0) {
            left = (double)node->clipX * scale;
            top = (double)node->clipY * scale;
            right = ((double)node->clipX + (double)node->clipWidth) * scale;
            bottom = ((double)node->clipY + (double)node->clipHeight) * scale;
        }
    } else {
        for (uint32_t index = 0u; index < count; index += 1u) {
            double clipX = 0.0, clipY = 0.0, clipWidth = 0.0, clipHeight = 0.0, radius = 0.0;
            cjgui_win_clip_constraint(entry, index, &clipX, &clipY, &clipWidth, &clipHeight, &radius);
            if (!(clipWidth > 0.0) || !(clipHeight > 0.0)) continue;
            double constraintLeft = clipX * scale;
            double constraintTop = clipY * scale;
            double constraintRight = (clipX + clipWidth) * scale;
            double constraintBottom = (clipY + clipHeight) * scale;
            if (constraintLeft > left) left = constraintLeft;
            if (constraintTop > top) top = constraintTop;
            if (constraintRight < right) right = constraintRight;
            if (constraintBottom < bottom) bottom = constraintBottom;
            if (right <= left || bottom <= top) return 0;
        }
    }
    LONG clipLeft = (LONG)floor(left);
    LONG clipTop = (LONG)floor(top);
    LONG clipRight = (LONG)ceil(right);
    LONG clipBottom = (LONG)ceil(bottom);
    if (clipLeft < 0) clipLeft = 0;
    if (clipTop < 0) clipTop = 0;
    if (clipRight > width) clipRight = width;
    if (clipBottom > height) clipBottom = height;
    if (clipRight <= clipLeft || clipBottom <= clipTop) return 0;
    if (outLeft) *outLeft = clipLeft;
    if (outTop) *outTop = clipTop;
    if (outRight) *outRight = clipRight;
    if (outBottom) *outBottom = clipBottom;
    return 1;
}

int cjgui_win_entry_contains_point(const CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *entry, double x, double y) {
    if (!s || !entry || !entry->hasNode || !entry->hasGeometry) return 0;
    const CjguiInternalRendererComposableNode *node = &entry->node;
    double nodeX = (double)node->x + entry->geometry.translateX;
    double nodeY = (double)node->y + entry->geometry.translateY;
    if (!windows_point_in_rounded_rect(x, y, nodeX, nodeY,
        (double)node->width, (double)node->height, node->cornerRadius)) return 0;
    uint32_t clipCount = node->clipConstraintCount ? node->clipConstraintCount : 1u;
    for (uint32_t i = 0; i < clipCount; ++i) {
        double clipX = 0.0, clipY = 0.0, clipWidth = 0.0, clipHeight = 0.0, radius = 0.0;
        cjgui_win_clip_constraint(entry, i, &clipX, &clipY, &clipWidth, &clipHeight, &radius);
        if (clipWidth <= 0.0 || clipHeight <= 0.0) {
            double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
            clipX = 0.0; clipY = 0.0;
            clipWidth = (double)s->width / scale;
            clipHeight = (double)s->height / scale;
            radius = 0.0;
        }
        if (!windows_point_in_rounded_rect(x, y, clipX, clipY, clipWidth, clipHeight, radius))
            return 0;
    }
    return 1;
}

CjguiWindowsSceneNode *cjgui_win_node_at_accepted_point(CjguiWindowsRendererSession *s,
    double x, double y, uint32_t *outIndex) {
    if (outIndex) *outIndex = UINT32_MAX;
    if (!s || !s->acceptedScene.configured) return NULL;
    for (uint32_t cursor = s->acceptedScene.count; cursor > 0u; --cursor) {
        uint32_t index = cursor - 1u;
        CjguiWindowsSceneNode *entry = &s->acceptedScene.nodes[index];
        if (!entry->hasNode || !entry->hasGeometry || !entry->node.isInteractive ||
            entry->node.isReadOnly || !cjgui_win_entry_contains_point(s, entry, x, y)) continue;
        if (outIndex) *outIndex = index;
        return entry;
    }
    return NULL;
}
char *cjgui_win_copy_valid_utf8(const char *value, uint64_t maxBytes, uint64_t *outBytes,
    CjguiInternalRendererStatus *outStatus) {
    if (outBytes) *outBytes = 0u;
    if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_OK;
    if (!value) value = "";
    size_t length = strnlen(value, (size_t)maxBytes + 1u);
    if (length > maxBytes || length > INT_MAX) {
        if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        return NULL;
    }
    if (length) {
        int units = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
            value, (int)length, NULL, 0);
        if (units <= 0) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
            return NULL;
        }
    }
    char *copy = (char *)malloc(length + 1u);
    if (!copy) {
        if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        return NULL;
    }
    memcpy(copy, value, length);
    copy[length] = '\0';
    if (outBytes) *outBytes = (uint64_t)length;
    return copy;
}
uint64_t cjgui_win_fnv1a64(uint64_t seed, const void *data, size_t length) {
    const unsigned char *bytes = (const unsigned char *)data;
    uint64_t hash = seed ? seed : 1469598103934665603ull;
    for (size_t i = 0u; i < length; ++i) {
        hash ^= (uint64_t)bytes[i];
        hash *= 1099511628211ull;
    }
    return hash;
}
CjguiWindowsSceneNode *cjgui_win_scene_node_by_id(CjguiWindowsScene *scene, uint64_t nodeId) {
    if (!scene || !scene->nodes || nodeId == 0u) return NULL;
    for (uint32_t i = 0; i < scene->count; ++i)
        if (scene->nodes[i].hasNode && scene->nodes[i].node.nodeId == nodeId) return &scene->nodes[i];
    return NULL;
}

CjguiInternalRendererStatus cjgui_win_node_rect_impl(uint64_t token,
    uint64_t nodeId, int64_t *outX, int64_t *outY, int64_t *outWidth, int64_t *outHeight) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (outX) *outX = 0;
    if (outY) *outY = 0;
    if (outWidth) *outWidth = 0;
    if (outHeight) *outHeight = 0;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    if (!node) return CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED;
    if (outX) *outX = node->node.x;
    if (outY) *outY = node->node.y;
    if (outWidth) *outWidth = node->node.width;
    if (outHeight) *outHeight = node->node.height;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_validate_text_grapheme_boundary(
    const char *utf8, uint64_t length, uint64_t byteOffset, uint32_t *outUtf16) {
    if (!utf8 || !outUtf16 || byteOffset > length ||
        !cjgui_win_utf8_offset_to_utf16(utf8, length, byteOffset, outUtf16))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (!length) return byteOffset == 0u ? CJGUI_INTERNAL_RENDERER_OK
        : CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    uint64_t probe = byteOffset == length ? byteOffset - 1u : byteOffset;
    uint64_t start = 0u, end = 0u;
    CjguiInternalRendererStatus status = cjgui_internal_renderer_grapheme_cluster_range(
        utf8, length, probe, &start, &end);
    if (status == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED)
        return CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED;
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    return (byteOffset == length ? end == length : start == byteOffset)
        ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
}

static CjguiInternalRendererStatus windows_accepted_text_node(
    CjguiWindowsRendererSession *s, uint64_t nodeId, uint64_t expectedSceneVersion,
    CjguiWindowsSceneNode **outNode) {
    if (!s || !outNode) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNode = NULL;
    if (expectedSceneVersion && expectedSceneVersion != s->sceneVersion)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!s->acceptedScene.configured || !s->acceptedScene.count)
        return CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    if (!node) return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    if (!node->textLayout || !node->layoutLease)
        return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
    if (node->textDpi != s->dpi) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    *outNode = node;
    return CJGUI_INTERNAL_RENDERER_OK;
}

const char *cjgui_win_text_layout_value(const CjguiWindowsSceneNode *node) {
    if (!node) return "";
    if (node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
        node->label && node->label[0]) return node->label;
    return node->value ? node->value : "";
}

CjguiInternalRendererStatus cjgui_win_text_layout_units(
    const char *utf8, uint64_t *outBytes, uint32_t *outUnits) {
    if (!utf8 || !outBytes || !outUnits) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t bytes = strnlen(utf8, CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY + 1u);
    if (bytes > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    int units = bytes ? MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
        utf8, (int)bytes, NULL, 0) : 0;
    if (bytes && units <= 0) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    *outBytes = bytes;
    *outUnits = (uint32_t)units;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus windows_get_line_metrics(
    CjguiWindowsRendererSession *s, IDWriteTextLayout *layout,
    DWRITE_LINE_METRICS **outLines, UINT32 *outCount, uint64_t *outReservedBytes) {
    if (!s || !layout || !outLines || !outCount || !outReservedBytes)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outLines = NULL; *outCount = 0u; *outReservedBytes = 0u;
    DWRITE_TEXT_METRICS metrics; memset(&metrics, 0, sizeof(metrics));
    HRESULT hr = IDWriteTextLayout_GetMetrics(layout, &metrics);
    if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    if (metrics.lineCount > 16384u)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    if (!metrics.lineCount) return CJGUI_INTERNAL_RENDERER_OK;
    uint64_t bytes = (uint64_t)metrics.lineCount * sizeof(DWRITE_LINE_METRICS);
    if (!cjgui_win_text_budget_reserve_scratch(s, bytes))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    DWRITE_LINE_METRICS *lines = (DWRITE_LINE_METRICS *)calloc(metrics.lineCount, sizeof(*lines));
    if (!lines) {
        cjgui_win_text_budget_release_scratch(s, bytes);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    UINT32 actual = 0u;
    hr = IDWriteTextLayout_GetLineMetrics(layout, lines, metrics.lineCount, &actual);
    if (FAILED(hr) || actual > metrics.lineCount) {
        free(lines);
        cjgui_win_text_budget_release_scratch(s, bytes);
        s->lastGraphicsFailure = hr;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outLines = lines;
    *outCount = actual;
    *outReservedBytes = bytes;
    ++s->textPositionLineMetricsCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void windows_release_line_metrics(CjguiWindowsRendererSession *s,
    DWRITE_LINE_METRICS **lines, uint64_t reservedBytes) {
    if (lines && *lines) { free(*lines); *lines = NULL; }
    if (reservedBytes) cjgui_win_text_budget_release_scratch(s, reservedBytes);
}

static UINT32 windows_line_for_top(const DWRITE_LINE_METRICS *lines, UINT32 count,
    FLOAT wantedTop, UINT32 *outStart, UINT32 *outLength) {
    UINT32 start = 0u, best = 0u, bestStart = 0u, bestLength = count ? lines[0].length : 0u;
    FLOAT top = 0.0f, bestDistance = FLT_MAX;
    for (UINT32 i = 0u; i < count; ++i) {
        FLOAT distance = fabsf(top - wantedTop);
        if (distance < bestDistance) {
            best = i; bestStart = start; bestLength = lines[i].length; bestDistance = distance;
        }
        start += lines[i].length;
        top += lines[i].height;
    }
    if (outStart) *outStart = bestStart;
    if (outLength) *outLength = bestLength;
    return best;
}

static int windows_previous_scalar_unit(const char *utf8, uint64_t byteOffset,
    uint32_t endUnit, uint32_t *outUnit) {
    if (!utf8 || !outUnit || !byteOffset || !endUnit) return 0;
    const uint8_t *bytes = (const uint8_t *)utf8;
    uint64_t start = byteOffset - 1u;
    while (start > 0u && (bytes[start] & 0xc0u) == 0x80u) --start;
    uint8_t lead = bytes[start];
    uint32_t units = (lead & 0xf8u) == 0xf0u ? 2u : 1u;
    if (endUnit < units) return 0;
    *outUnit = endUnit - units;
    return 1;
}

static uint64_t windows_position_stop_id(uint32_t unit, uint32_t side) {
    return ((uint64_t)unit << 2u) | ((uint64_t)(side & 1u) << 1u) | 1u;
}

static CjguiInternalRendererStatus windows_text_position_units(
    CjguiWindowsRendererSession *s, CjguiWindowsSceneNode *node, uint32_t units,
    uint32_t totalUnits, uint64_t byteLength, uint32_t side,
    DWRITE_HIT_TEST_METRICS *outHit, FLOAT *outX, FLOAT *outY) {
    if (!s || !node || !node->textLayout || !outHit || !outX || !outY || side > 1u ||
        units > totalUnits) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(outHit, 0, sizeof(*outHit));
    *outX = 0.0f; *outY = 0.0f;
    if (totalUnits == 0u || byteLength == 0u) {
        DWRITE_TEXT_METRICS metrics; memset(&metrics, 0, sizeof(metrics));
        HRESULT hr = IDWriteTextLayout_GetMetrics(node->textLayout, &metrics);
        if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
        outHit->textPosition = 0u; outHit->length = 0u; outHit->left = 0.0f;
        outHit->top = 0.0f; outHit->width = 1.0f; outHit->height = metrics.height;
        outHit->isText = TRUE;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    const char *text = cjgui_win_text_layout_value(node);
    UINT32 position = units;
    BOOL trailing = FALSE;
    if (side == 0u && units > 0u) {
        if (!windows_previous_scalar_unit(text, byteLength, units, &position))
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        trailing = TRUE;
    } else if (units >= totalUnits) {
        if (!windows_previous_scalar_unit(text, byteLength, totalUnits, &position))
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        trailing = TRUE;
    }
    HRESULT hr = IDWriteTextLayout_HitTestTextPosition(node->textLayout, position,
        trailing, outX, outY, outHit);
    if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus windows_position_from_units(
    CjguiWindowsRendererSession *s, CjguiWindowsSceneNode *node, uint32_t units,
    uint32_t totalUnits, uint64_t byteLength, uint32_t side, uint64_t *outMeta,
    double *outRect) {
    FLOAT localX = 0.0f, localY = 0.0f;
    DWRITE_HIT_TEST_METRICS hit; memset(&hit, 0, sizeof(hit));
    CjguiInternalRendererStatus status = windows_text_position_units(s, node, units,
        totalUnits, byteLength, side, &hit, &localX, &localY);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    DWRITE_LINE_METRICS *lines = NULL; UINT32 lineCount = 0u; uint64_t lineBytes = 0u;
    status = windows_get_line_metrics(s, node->textLayout, &lines, &lineCount, &lineBytes);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    UINT32 lineStart = 0u;
    (void)windows_line_for_top(lines, lineCount, hit.top, &lineStart, NULL);
    windows_release_line_metrics(s, &lines, lineBytes);
    if (outMeta) {
        memset(outMeta, 0, 8u * sizeof(uint64_t));
        outMeta[0] = node->layoutLease;
        outMeta[1] = windows_position_stop_id(units, side);
        uint64_t byte = 0u;
        if (!cjgui_win_utf8_offset_for_utf16(cjgui_win_text_layout_value(node), units, &byte) ||
            byte > UINT32_MAX) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        outMeta[2] = byte;
        outMeta[3] = side;
        outMeta[4] = side;
        outMeta[5] = lineStart;
        outMeta[6] = units;
    }
    if (outRect) {
        memset(outRect, 0, 4u * sizeof(double));
        outRect[0] = (double)node->node.x + node->geometry.translateX +
            node->textLogicalOffsetX + localX;
        outRect[1] = (double)node->node.y + node->geometry.translateY - node->multilineScrollY + localY;
        outRect[2] = 1.0;
        outRect[3] = hit.height > 0.0f ? hit.height :
            (node->node.fontSize > 0.0 ? node->node.fontSize * 1.25 : 18.0);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* A source input has no product-drawn caret declaration. Resolve its insertion
   point from the same accepted DWrite body and installed selection instead of
   leaving IMM32 at its default screen corner. This only positions system UI:
   it neither changes the selection nor authorizes an owner transaction. */
void cjgui_win_position_windows_system_composition(CjguiWindowsRendererSession *s) {
    if (!s || !s->hwnd || GetFocus() != s->hwnd || s->sourceInstallPending) return;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, s->focusedNodeId);
    if (!node || node->node.resourceId != s->focusedResourceId ||
        node->node.nodeKind != s->focusedNodeKind || !node->textLayout ||
        !node->hasGeometry || !node->layoutLease) return;
    uint64_t bytes = 0u; uint32_t units = 0u;
    if (cjgui_win_text_layout_units(cjgui_win_text_layout_value(node), &bytes, &units) !=
        CJGUI_INTERNAL_RENDERER_OK || s->selectionStart16 > units) return;
    double rect[4] = {0};
    if (windows_position_from_units(s, node, s->selectionStart16, units, bytes,
        1u, NULL, rect) != CJGUI_INTERNAL_RENDERER_OK) return;
    HIMC context = ImmGetContext(s->hwnd);
    if (!context) return;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    COMPOSITIONFORM composition; memset(&composition, 0, sizeof(composition));
    composition.dwStyle = CFS_POINT;
    composition.ptCurrentPos.x = (LONG)lround(rect[0] * scale);
    composition.ptCurrentPos.y = (LONG)lround(rect[1] * scale);
    (void)ImmSetCompositionWindow(context, &composition);
    CANDIDATEFORM candidate; memset(&candidate, 0, sizeof(candidate));
    candidate.dwStyle = CFS_CANDIDATEPOS;
    candidate.ptCurrentPos.x = composition.ptCurrentPos.x;
    candidate.ptCurrentPos.y = (LONG)lround((rect[1] + rect[3]) * scale);
    (void)ImmSetCandidateWindow(context, &candidate);
    ImmReleaseContext(s->hwnd, context);
}

static CjguiInternalRendererStatus windows_position_from_point(
    CjguiWindowsRendererSession *s, CjguiWindowsSceneNode *node, uint64_t byteLength,
    uint32_t totalUnits, double sceneX, double sceneY, uint64_t *outMeta, double *outRect) {
    if (!isfinite(sceneX) || !isfinite(sceneY)) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    FLOAT originX = (FLOAT)((double)node->node.x + node->geometry.translateX + node->textLogicalOffsetX);
    FLOAT originY = (FLOAT)((double)node->node.y + node->geometry.translateY - node->multilineScrollY);
    FLOAT localX = (FLOAT)(sceneX - originX), localY = (FLOAT)(sceneY - originY);
    BOOL trailing = FALSE, inside = FALSE;
    DWRITE_HIT_TEST_METRICS hit; memset(&hit, 0, sizeof(hit));
    HRESULT hr = IDWriteTextLayout_HitTestPoint(node->textLayout, localX, localY,
        &trailing, &inside, &hit);
    if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    (void)inside;
    uint64_t valueByteLength = 0u; uint32_t valueUnits = 0u;
    CjguiInternalRendererStatus status = cjgui_win_text_layout_units(
        cjgui_win_text_layout_value(node), &valueByteLength, &valueUnits);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    if (valueByteLength != byteLength || valueUnits != totalUnits)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    uint64_t candidateUnits64 = (uint64_t)hit.textPosition + (trailing ? hit.length : 0u);
    if (candidateUnits64 > totalUnits) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    uint64_t candidateByte = 0u;
    if (!cjgui_win_utf8_offset_for_utf16(cjgui_win_text_layout_value(node),
        (uint32_t)candidateUnits64, &candidateByte)) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    uint32_t candidateUnits = 0u;
    uint32_t side = trailing ? 0u : 1u;
    status = cjgui_win_validate_text_grapheme_boundary(cjgui_win_text_layout_value(node),
        byteLength, candidateByte, &candidateUnits);
    if (status == CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID && byteLength) {
        uint64_t clusterStart = 0u, clusterEnd = 0u;
        uint64_t probe = candidateByte < byteLength ? candidateByte : byteLength - 1u;
        status = cjgui_internal_renderer_grapheme_cluster_range(
            cjgui_win_text_layout_value(node), byteLength, probe, &clusterStart, &clusterEnd);
        if (status == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED)
            return CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED;
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        uint32_t startUnits = 0u, endUnits = 0u;
        if (!cjgui_win_utf8_offset_to_utf16(cjgui_win_text_layout_value(node), byteLength,
            clusterStart, &startUnits) || !cjgui_win_utf8_offset_to_utf16(cjgui_win_text_layout_value(node),
            byteLength, clusterEnd, &endUnits)) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        uint64_t startMeta[8] = {0}, endMeta[8] = {0}; double startRect[4] = {0}, endRect[4] = {0};
        CjguiInternalRendererStatus a = windows_position_from_units(s, node, startUnits,
            totalUnits, byteLength, 1u, startMeta, startRect);
        CjguiInternalRendererStatus b = windows_position_from_units(s, node, endUnits,
            totalUnits, byteLength, 0u, endMeta, endRect);
        if (a != CJGUI_INTERNAL_RENDERER_OK || b != CJGUI_INTERNAL_RENDERER_OK)
            return a != CJGUI_INTERNAL_RENDERER_OK ? a : b;
        double startDistance = fabs(startRect[0] - sceneX) + 2.0 * fabs(startRect[1] - sceneY);
        double endDistance = fabs(endRect[0] - sceneX) + 2.0 * fabs(endRect[1] - sceneY);
        if (startDistance <= endDistance) {
            if (outMeta) memcpy(outMeta, startMeta, sizeof(startMeta));
            if (outRect) memcpy(outRect, startRect, sizeof(startRect));
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (outMeta) memcpy(outMeta, endMeta, sizeof(endMeta));
        if (outRect) memcpy(outRect, endRect, sizeof(endRect));
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    return windows_position_from_units(s, node, candidateUnits, totalUnits,
        byteLength, side, outMeta, outRect);
}

CjguiInternalRendererStatus cjgui_win_text_position_v1_impl(
    uint64_t token, uint64_t nodeId, uint64_t expectedSceneVersion, uint32_t op,
    int64_t displayByte, uint32_t renderSide, uint64_t layoutLease, uint64_t stopId,
    uint32_t direction, double x, double y, uint64_t *meta, double *rect) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!meta || !rect) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(meta, 0, 8u * sizeof(uint64_t));
    memset(rect, 0, 4u * sizeof(double));
    if (op > 3u || direction > 1u || renderSide > 2u || !isfinite(x) || !isfinite(y))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsSceneNode *node = NULL;
    CjguiInternalRendererStatus status = windows_accepted_text_node(
        s, nodeId, expectedSceneVersion, &node);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    uint64_t byteLength = 0u; uint32_t totalUnits = 0u;
    status = cjgui_win_text_layout_units(cjgui_win_text_layout_value(node), &byteLength, &totalUnits);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    ++s->textPositionQueryCount;

    uint32_t resolvedSide = renderSide == 0u ? 0u : 1u;
    uint32_t units = 0u;
    if (op != 1u) {
        if (displayByte < 0) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        status = cjgui_win_validate_text_grapheme_boundary(cjgui_win_text_layout_value(node),
            byteLength, (uint64_t)displayByte, &units);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        if (layoutLease || stopId) {
            if (!layoutLease || !stopId || layoutLease != node->layoutLease ||
                (stopId & 1u) == 0u || (uint32_t)(stopId >> 2u) != units)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            resolvedSide = (uint32_t)((stopId >> 1u) & 1u);
        }
    }

    if (op == 0u)
        return windows_position_from_units(s, node, units, totalUnits, byteLength,
            resolvedSide, meta, rect);
    if (op == 1u)
        return windows_position_from_point(s, node, byteLength, totalUnits, x, y, meta, rect);

    FLOAT currentX = 0.0f, currentY = 0.0f;
    DWRITE_HIT_TEST_METRICS currentHit; memset(&currentHit, 0, sizeof(currentHit));
    status = windows_text_position_units(s, node, units, totalUnits, byteLength,
        resolvedSide, &currentHit, &currentX, &currentY);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;

    if (op == 2u) {
        if ((!direction && displayByte == 0) || (direction && (uint64_t)displayByte == byteLength)) {
            if (currentHit.bidiLevel & 1u) return CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED;
            status = windows_position_from_units(s, node, units, totalUnits, byteLength,
                resolvedSide, meta, rect);
            if (status == CJGUI_INTERNAL_RENDERER_OK) meta[7] = 1u;
            return status;
        }
        uint64_t clusterStart = 0u, clusterEnd = 0u;
        uint64_t probe = direction ? (uint64_t)displayByte : (uint64_t)displayByte - 1u;
        status = cjgui_internal_renderer_grapheme_cluster_range(
            cjgui_win_text_layout_value(node), byteLength, probe, &clusterStart, &clusterEnd);
        if (status == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED)
            return CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED;
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        uint64_t targetByte = direction ? clusterEnd : clusterStart;
        uint32_t targetUnits = 0u;
        status = cjgui_win_validate_text_grapheme_boundary(cjgui_win_text_layout_value(node),
            byteLength, targetByte, &targetUnits);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        DWRITE_HIT_TEST_METRICS targetHit; memset(&targetHit, 0, sizeof(targetHit));
        FLOAT targetX = 0.0f, targetY = 0.0f;
        status = windows_text_position_units(s, node, targetUnits, totalUnits,
            byteLength, 1u, &targetHit, &targetX, &targetY);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        if (fabsf(targetY - currentY) < 0.5f &&
            (direction ? targetX <= currentX + 0.01f : targetX >= currentX - 0.01f))
            return CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED;
        return windows_position_from_units(s, node, targetUnits, totalUnits,
            byteLength, 1u, meta, rect);
    }

    DWRITE_LINE_METRICS *lines = NULL; UINT32 lineCount = 0u; uint64_t lineBytes = 0u;
    status = windows_get_line_metrics(s, node->textLayout, &lines, &lineCount, &lineBytes);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    if (!lineCount) {
        windows_release_line_metrics(s, &lines, lineBytes);
        return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
    }
    UINT32 currentLine = windows_line_for_top(lines, lineCount, currentHit.top, NULL, NULL);
    if ((!direction && currentLine == 0u) ||
        (direction && currentLine + 1u >= lineCount)) {
        windows_release_line_metrics(s, &lines, lineBytes);
        status = windows_position_from_units(s, node, units, totalUnits, byteLength,
            resolvedSide, meta, rect);
        if (status == CJGUI_INTERNAL_RENDERER_OK) meta[7] = 1u;
        return status;
    }
    UINT32 targetLine = direction ? currentLine + 1u : currentLine - 1u;
    FLOAT targetTop = 0.0f;
    for (UINT32 i = 0u; i < targetLine; ++i) targetTop += lines[i].height;
    FLOAT targetY = targetTop + lines[targetLine].height * 0.5f;
    windows_release_line_metrics(s, &lines, lineBytes);
    double preferredX = x;
    if (preferredX == 0.0) {
        double currentRect[4] = {0}; uint64_t currentMeta[8] = {0};
        status = windows_position_from_units(s, node, units, totalUnits, byteLength,
            resolvedSide, currentMeta, currentRect);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        preferredX = currentRect[0];
    }
    double targetSceneY = (double)node->node.y + node->geometry.translateY - node->multilineScrollY + targetY;
    return windows_position_from_point(s, node, byteLength, totalUnits,
        preferredX, targetSceneY, meta, rect);
}

static CjguiInternalRendererStatus text_position_stats_v1_impl(
    uint64_t token, uint64_t *counts) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!counts) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    counts[0] = s->textLayoutPreparationCount;
    counts[1] = s->textPositionQueryCount;
    counts[2] = s->textPositionLineMetricsCount;
    counts[3] = 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus text_geometry_caret_impl(
    uint64_t token, int64_t nodeId, int64_t displayByte, double caretWidthPt,
    uint64_t expectedSceneVersion, uint32_t affinity, double *outX, double *outY,
    double *outWidth, double *outHeight) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (outX) *outX = 0.0; if (outY) *outY = 0.0;
    if (outWidth) *outWidth = 0.0; if (outHeight) *outHeight = 0.0;
    if (!outX || !outY || !outWidth || !outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (affinity > 2u || !isfinite(caretWidthPt) || caretWidthPt < 0.0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    uint64_t meta[8] = {0}; double rect[4] = {0};
    CjguiInternalRendererStatus status = cjgui_internal_renderer_text_position_v1(token,
        (uint64_t)nodeId, expectedSceneVersion, 0u, displayByte, affinity,
        0u, 0u, 0u, 0.0, 0.0, meta, rect);
    if (status == CJGUI_INTERNAL_RENDERER_OK) {
        *outX = rect[0]; *outY = rect[1];
        *outWidth = caretWidthPt > 0.0 ? caretWidthPt : 1.0;
        *outHeight = rect[3];
    }
    return status;
}

static CjguiInternalRendererStatus text_visual_neighbor_impl(
    uint64_t token, uint64_t nodeId, int64_t displayByte, uint32_t left,
    uint64_t expectedSceneVersion, uint32_t caretAffinity,
    uint32_t *outNeighborByte, uint32_t *outAffinity) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outNeighborByte || !outAffinity) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t meta[8] = {0}; double rect[4] = {0};
    CjguiInternalRendererStatus status = cjgui_internal_renderer_text_position_v1(token,
        nodeId, expectedSceneVersion, 2u, displayByte, caretAffinity, 0u, 0u,
        left ? 0u : 1u, 0.0, 0.0, meta, rect);
    if (status == CJGUI_INTERNAL_RENDERER_OK) {
        *outNeighborByte = (uint32_t)meta[2];
        *outAffinity = (uint32_t)meta[3];
    }
    return status;
}

CjguiInternalRendererStatus cjgui_win_query_present_impl(uint64_t token,
    uint64_t ticketId, CjguiInternalRendererPresentReceipt *outReceipt) {
    if (!outReceipt || !ticketId) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outReceipt, 0, sizeof(*outReceipt));
    outReceipt->ticketId = ticketId;
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) { LeaveCriticalSection(&cjgui_win_g_sessionLock); return CJGUI_INTERNAL_RENDERER_INVALID_SESSION; }
    ++s->presentationQueryCount;
    if (s->presentReceiptPublished && s->presentReceipt.ticketId == ticketId)
        *outReceipt = s->presentReceipt;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    return CJGUI_INTERNAL_RENDERER_OK;
}

typedef struct CjguiWindowsIcuBreakApi {
    HMODULE module;
    void *(__cdecl *open)(int32_t, const char *, const WCHAR *, int32_t, int32_t *);
    void (__cdecl *close)(void *);
    int32_t (__cdecl *isBoundary)(void *, int32_t);
    int32_t (__cdecl *preceding)(void *, int32_t);
    int32_t (__cdecl *following)(void *, int32_t);
} CjguiWindowsIcuBreakApi;

static CjguiWindowsIcuBreakApi g_icuBreakApi;
static INIT_ONCE g_icuBreakOnce = INIT_ONCE_STATIC_INIT;

static FARPROC icu_export(HMODULE module, const char *baseName) {
    FARPROC symbol = GetProcAddress(module, baseName);
    if (symbol) return symbol;
    char versioned[48];
    for (unsigned version = 3u; version <= 99u; ++version) {
        (void)snprintf(versioned, sizeof(versioned), "%s_%u", baseName, version);
        symbol = GetProcAddress(module, versioned);
        if (symbol) return symbol;
    }
    return NULL;
}

static BOOL CALLBACK initialize_icu_break_api(PINIT_ONCE once, PVOID parameter,
    PVOID *context) {
    (void)once; (void)parameter; (void)context;
    HMODULE module = LoadLibraryExW(L"icu.dll", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module) return TRUE;
    CjguiWindowsIcuBreakApi api; memset(&api, 0, sizeof(api));
    api.module = module;
    api.open = (void *(__cdecl *)(int32_t, const char *, const WCHAR *, int32_t, int32_t *))
        icu_export(module, "ubrk_open");
    api.close = (void (__cdecl *)(void *))icu_export(module, "ubrk_close");
    api.isBoundary = (int32_t (__cdecl *)(void *, int32_t))icu_export(module, "ubrk_isBoundary");
    api.preceding = (int32_t (__cdecl *)(void *, int32_t))icu_export(module, "ubrk_preceding");
    api.following = (int32_t (__cdecl *)(void *, int32_t))icu_export(module, "ubrk_following");
    if (api.open && api.close && api.isBoundary && api.preceding && api.following)
        g_icuBreakApi = api;
    else
        FreeLibrary(module);
    return TRUE;
}

static int utf8_utf16_boundary_map(const char *utf8, uint64_t byteCount,
    int32_t wideCount, uint64_t *unitToByte) {
    if (!utf8 || !unitToByte || wideCount < 0) return 0;
    for (int32_t i = 0; i <= wideCount; ++i) unitToByte[i] = UINT64_MAX;
    uint64_t byte = 0u; int32_t unit = 0;
    unitToByte[0] = 0u;
    while (byte < byteCount) {
        uint8_t lead = (uint8_t)utf8[byte];
        uint32_t byteLength = lead < 0x80u ? 1u :
            ((lead & 0xE0u) == 0xC0u ? 2u : ((lead & 0xF0u) == 0xE0u ? 3u : 4u));
        if (byte + byteLength > byteCount) return 0;
        uint32_t unitLength = byteLength == 4u ? 2u : 1u;
        if (unit + (int32_t)unitLength > wideCount) return 0;
        if (unitLength == 2u) unitToByte[unit + 1] = UINT64_MAX;
        unit += (int32_t)unitLength;
        byte += byteLength;
        unitToByte[unit] = byte;
    }
    return unit == wideCount;
}

CjguiInternalRendererStatus cjgui_internal_renderer_grapheme_cluster_range(
    const char *utf8, uint64_t declaredLength, uint64_t offsetByte,
    uint64_t *outStartByte, uint64_t *outEndByte) {
    if (!utf8 || !outStartByte || !outEndByte)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outStartByte = 0u; *outEndByte = 0u;
    if (strlen(utf8) != declaredLength) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    if (offsetByte >= declaredLength) return CJGUI_INTERNAL_RENDERER_GRAPHEME_BOUNDARY_INVALID;
    if (declaredLength > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    int wideCount = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8,
        (int)declaredLength, NULL, 0);
    if (wideCount <= 0) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    (void)InitOnceExecuteOnce(&g_icuBreakOnce, initialize_icu_break_api, NULL, NULL);
    if (!g_icuBreakApi.open || !g_icuBreakApi.close || !g_icuBreakApi.isBoundary ||
        !g_icuBreakApi.preceding || !g_icuBreakApi.following)
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    WCHAR *wide = (WCHAR *)calloc((size_t)wideCount, sizeof(WCHAR));
    uint64_t *unitToByte = (uint64_t *)malloc(((size_t)wideCount + 1u) * sizeof(uint64_t));
    if (!wide || !unitToByte) { free(wide); free(unitToByte); return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8,
        (int)declaredLength, wide, wideCount) != wideCount ||
        !utf8_utf16_boundary_map(utf8, declaredLength, wideCount, unitToByte)) {
        free(wide); free(unitToByte); return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    }
    uint64_t scalarByte = 0u; int32_t scalarUnit = 0;
    while (scalarByte < declaredLength) {
        uint8_t lead = (uint8_t)utf8[scalarByte];
        uint32_t byteLength = lead < 0x80u ? 1u :
            ((lead & 0xE0u) == 0xC0u ? 2u : ((lead & 0xF0u) == 0xE0u ? 3u : 4u));
        if (offsetByte < scalarByte + byteLength) break;
        scalarByte += byteLength;
        scalarUnit += byteLength == 4u ? 2 : 1;
    }
    int32_t icuError = 0;
    void *iterator = g_icuBreakApi.open(0, "root", wide, wideCount, &icuError);
    if (!iterator || icuError > 0) {
        if (iterator) g_icuBreakApi.close(iterator);
        free(wide); free(unitToByte); return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    }
    int32_t startUnit = g_icuBreakApi.isBoundary(iterator, scalarUnit)
        ? scalarUnit : g_icuBreakApi.preceding(iterator, scalarUnit);
    int32_t endUnit = g_icuBreakApi.following(iterator, scalarUnit);
    g_icuBreakApi.close(iterator);
    CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    if (startUnit >= 0 && endUnit > startUnit && endUnit <= wideCount &&
        unitToByte[startUnit] != UINT64_MAX && unitToByte[endUnit] != UINT64_MAX) {
        *outStartByte = unitToByte[startUnit];
        *outEndByte = unitToByte[endUnit];
        result = *outEndByte > *outStartByte ? CJGUI_INTERNAL_RENDERER_OK
            : CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    }
    free(wide); free(unitToByte);
    return result;
}

CjguiInternalRendererStatus cjgui_internal_renderer_composed_prefix_utf8_length(
    const char *utf8, uint64_t inputBytes, uint64_t maxOutputBytes,
    uint64_t maxClusters, uint8_t inputComplete, uint64_t *outPrefixBytes) {
    if (!outPrefixBytes || (!utf8 && inputBytes != 0u) || inputBytes > 2048u ||
        inputBytes > INT_MAX || inputComplete > 1u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outPrefixBytes = 0u;
    if (inputBytes == 0u) return CJGUI_INTERNAL_RENDERER_OK;
    if (strlen(utf8) != inputBytes) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    int wideCount = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8,
        (int)inputBytes, NULL, 0);
    if (wideCount <= 0) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    (void)InitOnceExecuteOnce(&g_icuBreakOnce, initialize_icu_break_api, NULL, NULL);
    if (!g_icuBreakApi.open || !g_icuBreakApi.close || !g_icuBreakApi.following)
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    WCHAR *wide = (WCHAR *)calloc((size_t)wideCount, sizeof(WCHAR));
    uint64_t *unitToByte = (uint64_t *)malloc(((size_t)wideCount + 1u) * sizeof(uint64_t));
    if (!wide || !unitToByte) { free(wide); free(unitToByte); return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8,
        (int)inputBytes, wide, wideCount) != wideCount ||
        !utf8_utf16_boundary_map(utf8, inputBytes, wideCount, unitToByte)) {
        free(wide); free(unitToByte); return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    }
    int32_t icuError = 0;
    void *iterator = g_icuBreakApi.open(0, "root", wide, wideCount, &icuError);
    if (!iterator || icuError > 0) {
        if (iterator) g_icuBreakApi.close(iterator);
        free(wide); free(unitToByte); return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    }
    int32_t unit = 0;
    uint64_t clusters = 0u;
    CjguiInternalRendererStatus result = CJGUI_INTERNAL_RENDERER_OK;
    while (unit < wideCount) {
        int32_t endUnit = g_icuBreakApi.following(iterator, unit);
        if (endUnit <= unit || endUnit > wideCount || unitToByte[endUnit] == UINT64_MAX) {
            result = CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
            break;
        }
        uint64_t endByte = unitToByte[endUnit];
        if ((!inputComplete && endByte == inputBytes) || endByte > maxOutputBytes ||
            clusters >= maxClusters) break;
        *outPrefixBytes = endByte;
        ++clusters;
        unit = endUnit;
    }
    g_icuBreakApi.close(iterator);
    free(wide); free(unitToByte);
    return result;
}

CjguiInternalRendererStatus cjgui_win_measure_composable_multiline_natural_height_impl(
    uint64_t token, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, uint32_t *outHeight) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!text || !outHeight || contentWidth == 0u) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outHeight = 0u;
    IDWriteTextLayout *layout = NULL;
    DWRITE_TEXT_METRICS metrics;
    CjguiInternalRendererStatus status = cjgui_win_create_measured_text_layout(s, text,
        fontSize, fontWeight, fontFamily, (FLOAT)contentWidth, 100000.0f, &layout, &metrics);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    double height = ceil((double)metrics.height);
    if (!isfinite(height) || height < 0.0 || height > 1000000.0) {
        IDWriteTextLayout_Release(layout);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    *outHeight = (uint32_t)height;
    IDWriteTextLayout_Release(layout);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_measure_composable_text_impl(
    uint64_t token, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t maximumWidth,
    CjguiInternalRendererTextMeasurement *outMeasurement) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!text || !outMeasurement) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(outMeasurement, 0, sizeof(*outMeasurement));
    float width = maximumWidth == 0u ? 100000.0f : (FLOAT)maximumWidth;
    IDWriteTextLayout *layout = NULL;
    DWRITE_TEXT_METRICS metrics;
    CjguiInternalRendererStatus status = cjgui_win_create_measured_text_layout(s, text,
        fontSize, fontWeight, fontFamily, width, 100000.0f, &layout, &metrics);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    if (metrics.lineCount > 65536u) {
        IDWriteTextLayout_Release(layout);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    DWRITE_LINE_METRICS *lines = metrics.lineCount
        ? (DWRITE_LINE_METRICS *)calloc(metrics.lineCount, sizeof(DWRITE_LINE_METRICS)) : NULL;
    UINT32 actualLines = 0u;
    HRESULT hr = metrics.lineCount && !lines ? E_OUTOFMEMORY
        : IDWriteTextLayout_GetLineMetrics(layout, lines, metrics.lineCount, &actualLines);
    double baseline = 0.0, lineHeight = 0.0;
    if (SUCCEEDED(hr) && actualLines) {
        baseline = lines[0].baseline;
        lineHeight = lines[0].height;
    }
    free(lines);
    if (FAILED(hr)) {
        IDWriteTextLayout_Release(layout);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    double measuredWidth = ceil((double)metrics.widthIncludingTrailingWhitespace);
    double measuredHeight = ceil((double)metrics.height);
    if (measuredWidth > UINT32_MAX || measuredHeight > UINT32_MAX ||
        baseline > UINT32_MAX || lineHeight > UINT32_MAX) {
        IDWriteTextLayout_Release(layout);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    outMeasurement->width = (uint32_t)measuredWidth;
    outMeasurement->height = (uint32_t)measuredHeight;
    outMeasurement->lineHeight = (uint32_t)ceil(lineHeight);
    outMeasurement->baseline = (uint32_t)ceil(baseline);
    IDWriteTextLayout_Release(layout);
    return CJGUI_INTERNAL_RENDERER_OK;
}


typedef struct CjguiWindowsHitTestCtx {
    uint64_t token;
    uint64_t nodeId;
    double x;
    double y;
    uint64_t expectedSceneVersion;
    uint32_t outByteOffset;
    uint32_t outAffinity;
} CjguiWindowsHitTestCtx;

static CjguiInternalRendererStatus cjgui_windows_hit_test_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsHitTestCtx *c = (CjguiWindowsHitTestCtx *)raw;
    return hit_test_composable_text_impl(c->token, c->nodeId, c->x, c->y,
        c->expectedSceneVersion, &c->outByteOffset, &c->outAffinity);
}

CjguiInternalRendererStatus cjgui_internal_renderer_hit_test_composable_text(
    uint64_t token, uint64_t nodeId, double x, double y,
    uint64_t expectedSceneVersion, uint32_t *outByteOffset,
    uint32_t *outAffinity) {
    if (!outByteOffset || !outAffinity)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsHitTestCtx *ctx =
        (CjguiWindowsHitTestCtx *)calloc(1u, sizeof(CjguiWindowsHitTestCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->x = x;
    ctx->y = y;
    ctx->expectedSceneVersion = expectedSceneVersion;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "hit_test",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_hit_test_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outByteOffset = ctx->outByteOffset;
        *outAffinity = ctx->outAffinity;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsTextPosCtx {
    uint64_t token;
    uint64_t nodeId;
    uint64_t expectedSceneVersion;
    uint32_t op;
    int64_t displayByte;
    uint32_t renderSide;
    uint64_t layoutLease;
    uint64_t stopId;
    uint32_t direction;
    double x;
    double y;
    uint64_t meta[8];
    double rect[4];
} CjguiWindowsTextPosCtx;

static CjguiInternalRendererStatus cjgui_windows_text_pos_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTextPosCtx *c = (CjguiWindowsTextPosCtx *)raw;
    return cjgui_win_text_position_v1_impl(c->token, c->nodeId, c->expectedSceneVersion,
        c->op, c->displayByte, c->renderSide, c->layoutLease, c->stopId,
        c->direction, c->x, c->y, c->meta, c->rect);
}

CjguiInternalRendererStatus cjgui_internal_renderer_text_position_v1(
    uint64_t token, uint64_t nodeId, uint64_t expectedSceneVersion, uint32_t op,
    int64_t displayByte, uint32_t renderSide, uint64_t layoutLease,
    uint64_t stopId, uint32_t direction, double x, double y, uint64_t *meta,
    double *rect) {
    if (!meta || !rect) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsTextPosCtx *ctx =
        (CjguiWindowsTextPosCtx *)calloc(1u, sizeof(CjguiWindowsTextPosCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->expectedSceneVersion = expectedSceneVersion;
    ctx->op = op;
    ctx->displayByte = displayByte;
    ctx->renderSide = renderSide;
    ctx->layoutLease = layoutLease;
    ctx->stopId = stopId;
    ctx->direction = direction;
    ctx->x = x;
    ctx->y = y;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "text_pos",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_text_pos_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        memcpy(meta, ctx->meta, sizeof(ctx->meta));
        memcpy(rect, ctx->rect, sizeof(ctx->rect));
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

/* Private read-only pairing: a bounded owner expectation and one immutable
   accepted scene are checked in the existing UI dispatcher execution. */

CjguiInternalRendererStatus cjgui_win_selection_position_readonly_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsSelectionPositionCtx *c = (CjguiWindowsSelectionPositionCtx *)raw;
    CjguiWindowsSceneNode *node = NULL;
    CjguiInternalRendererStatus st = windows_accepted_text_node(s,
        c->identity[1], c->identity[0], &node);
    if (st != CJGUI_INTERNAL_RENDERER_OK) return st;
    if ((uint64_t)node->node.resourceId != c->identity[2] ||
        (uint64_t)node->node.nodeKind != c->identity[3] ||
        node->node.acceptedBindingEpoch != c->identity[4] ||
        s->resizeVersion != c->identity[5] || !node->layoutLease ||
        !cjgui_win_text_layout_value(node) ||
        strcmp(cjgui_win_text_layout_value(node), c->body) != 0 ||
        (s->rangeArmed && (s->rangeSourceStart != c->identity[6] ||
            s->rangeSourceEnd != c->identity[7] || s->rangeContextEpoch != c->identity[8] ||
            s->rangeMirrorRevision != c->identity[9] ||
            (uint64_t)s->rangeAcceptedVersion != c->identity[10] || s->rangeWindowToken != c->identity[11])))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    st = cjgui_win_text_position_v1_impl(c->token, c->identity[1], c->identity[0],
        0u, c->byte, 1u, 0u, 0u, 0u, 0.0, 0.0, c->meta, c->rect);
    if (st != CJGUI_INTERNAL_RENDERER_OK) return st;
    if (c->meta[0] != node->layoutLease) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    POINT point;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    point.x = (LONG)lround(c->rect[0] * scale);
    point.y = (LONG)lround((c->rect[1] + c->rect[3] / 2.0) * scale);
    if (!ClientToScreen(s->hwnd, &point)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    c->rect[4] = (double)point.x; c->rect[5] = (double)point.y;
    c->meta[8] = s->dpi ? s->dpi : 96u;
    c->meta[9] = cjgui_win_fnv1a64(1469598103934665603ull, c->body, strlen(c->body));
    c->meta[10] = s->rangeNonce; c->meta[11] = s->rangeGeneration;
    c->meta[12] = s->rangeBindingEpoch; c->meta[13] = s->rangeContextEpoch;
    c->meta[14] = s->rangeMirrorRevision; c->meta[15] = s->rangeProxyGeneration;
    c->meta[16] = s->rangeSourceStart; c->meta[17] = s->rangeSourceEnd;
    c->meta[18] = (uint64_t)s->rangeAcceptedVersion; c->meta[19] = s->rangeWindowToken;
    c->meta[20] = (uint64_t)s->rangeResourceId;
    double scaleForClip=(double)(s->dpi?s->dpi:96u)/96.0;
    double left=fmax(0.0,node->node.x+node->geometry.translateX);
    double top=fmax(0.0,node->node.y+node->geometry.translateY);
    double right=fmin((double)s->width/scaleForClip,node->node.x+node->geometry.translateX+node->node.width);
    double bottom=fmin((double)s->height/scaleForClip,node->node.y+node->geometry.translateY+node->node.height);
    uint32_t clipCount=node->node.clipConstraintCount?node->node.clipConstraintCount:1u;
    for(uint32_t i=0;i<clipCount;i++) {
        double x,y,w,h,radius;cjgui_win_clip_constraint(node,i,&x,&y,&w,&h,&radius);
        if(w>0.0 && h>0.0){left=fmax(left,x);top=fmax(top,y);right=fmin(right,x+w);bottom=fmin(bottom,y+h);}
    }
    c->rect[6]=left;c->rect[7]=top;c->rect[8]=fmax(0.0,right-left);c->rect[9]=fmax(0.0,bottom-top);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_position_readonly(
    uint64_t token, const uint64_t *identity, const char *body, int64_t byte,
    uint64_t *meta, double *rect) {
    if (!identity || !body || !meta || !rect || byte < 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    size_t bytes = strlen(body);
    if (bytes > 65536u || (uint64_t)byte > bytes)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsSelectionPositionCtx *ctx =
        (CjguiWindowsSelectionPositionCtx *)calloc(1u, sizeof(*ctx) + bytes + 1u);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token; ctx->byte = byte;
    memcpy(ctx->identity, identity, sizeof(ctx->identity));
    memcpy(ctx->body, body, bytes + 1u);
    uint64_t command = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "selection_position",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_win_selection_position_readonly_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &command);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        memcpy(meta, ctx->meta, sizeof(ctx->meta));
        memcpy(rect, ctx->rect, 6u * sizeof(double));
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}


CjguiInternalRendererStatus cjgui_internal_renderer_selection_position_viewport_readonly(
    uint64_t token, const uint64_t *identity, const char *body, int64_t byte,
    uint64_t *meta, double *rect) {
    if (!identity || !body || !meta || !rect || byte < 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    size_t bytes = strlen(body);
    if (bytes > 65536u || (uint64_t)byte > bytes)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsSelectionPositionCtx *ctx =
        (CjguiWindowsSelectionPositionCtx *)calloc(1u, sizeof(*ctx) + bytes + 1u);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token; ctx->byte = byte;
    memcpy(ctx->identity, identity, sizeof(ctx->identity));
    memcpy(ctx->body, body, bytes + 1u);
    uint64_t command = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "selection_position",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_win_selection_position_readonly_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &command);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        memcpy(meta, ctx->meta, sizeof(ctx->meta));
        memcpy(rect, ctx->rect, sizeof(ctx->rect));
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsTextStatsCtx {
    uint64_t token;
    uint64_t counts[4];
} CjguiWindowsTextStatsCtx;

static CjguiInternalRendererStatus cjgui_windows_text_stats_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTextStatsCtx *c = (CjguiWindowsTextStatsCtx *)raw;
    return text_position_stats_v1_impl(c->token, c->counts);
}

CjguiInternalRendererStatus cjgui_internal_renderer_text_position_stats_v1(
    uint64_t token, uint64_t *counts) {
    if (!counts) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsTextStatsCtx *ctx =
        (CjguiWindowsTextStatsCtx *)calloc(1u, sizeof(CjguiWindowsTextStatsCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "text_stats",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_text_stats_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) memcpy(counts, ctx->counts,
        sizeof(ctx->counts));
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsCaretGeomCtx {
    uint64_t token;
    int64_t nodeId;
    int64_t displayByte;
    double caretWidthPt;
    uint64_t expectedSceneVersion;
    uint32_t affinity;
    double outX;
    double outY;
    double outWidth;
    double outHeight;
} CjguiWindowsCaretGeomCtx;

static CjguiInternalRendererStatus cjgui_windows_caret_geom_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsCaretGeomCtx *c = (CjguiWindowsCaretGeomCtx *)raw;
    return text_geometry_caret_impl(c->token, c->nodeId, c->displayByte,
        c->caretWidthPt, c->expectedSceneVersion, c->affinity, &c->outX,
        &c->outY, &c->outWidth, &c->outHeight);
}

CjguiInternalRendererStatus cjgui_internal_renderer_text_geometry_caret(
    uint64_t token, int64_t nodeId, int64_t displayByte, double caretWidthPt,
    uint64_t expectedSceneVersion, uint32_t affinity, double *outX,
    double *outY, double *outWidth, double *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsCaretGeomCtx *ctx =
        (CjguiWindowsCaretGeomCtx *)calloc(1u, sizeof(CjguiWindowsCaretGeomCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->displayByte = displayByte;
    ctx->caretWidthPt = caretWidthPt;
    ctx->expectedSceneVersion = expectedSceneVersion;
    ctx->affinity = affinity;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "caret_geom",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_caret_geom_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outX = ctx->outX;
        *outY = ctx->outY;
        *outWidth = ctx->outWidth;
        *outHeight = ctx->outHeight;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsVisualNeighborCtx {
    uint64_t token;
    uint64_t nodeId;
    int64_t displayByte;
    uint32_t left;
    uint64_t expectedSceneVersion;
    uint32_t caretAffinity;
    uint32_t outNeighborByte;
    uint32_t outAffinity;
} CjguiWindowsVisualNeighborCtx;

static CjguiInternalRendererStatus cjgui_windows_visual_neighbor_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsVisualNeighborCtx *c = (CjguiWindowsVisualNeighborCtx *)raw;
    return text_visual_neighbor_impl(c->token, c->nodeId, c->displayByte,
        c->left, c->expectedSceneVersion, c->caretAffinity,
        &c->outNeighborByte, &c->outAffinity);
}

CjguiInternalRendererStatus cjgui_internal_renderer_text_visual_neighbor(
    uint64_t token, uint64_t nodeId, int64_t displayByte, uint32_t left,
    uint64_t expectedSceneVersion, uint32_t caretAffinity,
    uint32_t *outNeighborByte, uint32_t *outAffinity) {
    if (!outNeighborByte || !outAffinity)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsVisualNeighborCtx *ctx =
        (CjguiWindowsVisualNeighborCtx *)calloc(1u, sizeof(CjguiWindowsVisualNeighborCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->displayByte = displayByte;
    ctx->left = left;
    ctx->expectedSceneVersion = expectedSceneVersion;
    ctx->caretAffinity = caretAffinity;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "vis_neighbor",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_visual_neighbor_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outNeighborByte = ctx->outNeighborByte;
        *outAffinity = ctx->outAffinity;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsDiagOverlayCtx {
    uint64_t token;
    uint32_t flags;
    uint64_t selectedNodeId;
    uint8_t hasSelection;
} CjguiWindowsDiagOverlayCtx;

static CjguiInternalRendererStatus cjgui_windows_diag_overlay_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsDiagOverlayCtx *c = (CjguiWindowsDiagOverlayCtx *)raw;
    return set_diagnostic_overlay_impl(c->token, c->flags, c->selectedNodeId,
        c->hasSelection);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_diagnostic_overlay(
    uint64_t token, uint32_t flags, uint64_t selectedNodeId,
    uint8_t hasSelection) {
    CjguiWindowsDiagOverlayCtx *ctx =
        (CjguiWindowsDiagOverlayCtx *)calloc(1u, sizeof(CjguiWindowsDiagOverlayCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->flags = flags;
    ctx->selectedNodeId = selectedNodeId;
    ctx->hasSelection = hasSelection;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "diag_overlay",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_diag_overlay_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsLineRectCtx {
    uint64_t token;
    uint64_t nodeId;
    int64_t startByte;
    int64_t endByte;
    int32_t maxRects;
    uint64_t expectedSceneVersion;
    int32_t result;
} CjguiWindowsLineRectCtx;

static CjguiInternalRendererStatus cjgui_windows_line_rect_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsLineRectCtx *c = (CjguiWindowsLineRectCtx *)raw;
    c->result = text_line_rect_count_impl(c->token, c->nodeId, c->startByte,
        c->endByte, c->maxRects, c->expectedSceneVersion);
    return CJGUI_INTERNAL_RENDERER_OK;
}

int32_t cjgui_internal_renderer_text_line_rect_count(uint64_t token,
    uint64_t nodeId, int64_t startByte, int64_t endByte, int32_t maxRects,
    uint64_t expectedSceneVersion) {
    CjguiWindowsLineRectCtx *ctx =
        (CjguiWindowsLineRectCtx *)calloc(1u, sizeof(CjguiWindowsLineRectCtx));
    if (!ctx) return 0;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->startByte = startByte;
    ctx->endByte = endByte;
    ctx->maxRects = maxRects;
    ctx->expectedSceneVersion = expectedSceneVersion;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "line_rects",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_line_rect_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    int32_t result = 0;
    if (st == CJGUI_INTERNAL_RENDERER_OK) result = ctx->result;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return result;
}

static CjguiInternalRendererStatus set_diagnostic_overlay_impl(uint64_t token, uint32_t flags,
    uint64_t selectedNodeId, uint8_t hasSelection) {
    (void)selectedNodeId; (void)hasSelection;
    if (!cjgui_win_find_session(token)) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    return flags == 0 ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

static CjguiInternalRendererStatus windows_text_line_rects(
    CjguiWindowsRendererSession *s, uint64_t nodeId, int64_t startByte, int64_t endByte,
    int32_t maxRects, uint64_t expectedSceneVersion, double *outRects, uint32_t *outCount) {
    if (!outCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCount = 0u;
    if (startByte < 0 || endByte < startByte || maxRects <= 0 || maxRects > 16384)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsSceneNode *node = NULL;
    CjguiInternalRendererStatus status = windows_accepted_text_node(
        s, nodeId, expectedSceneVersion, &node);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    const char *text = cjgui_win_text_layout_value(node);
    uint64_t byteLength = 0u; uint32_t totalUnits = 0u;
    status = cjgui_win_text_layout_units(text, &byteLength, &totalUnits);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    uint32_t startUnits = 0u, endUnits = 0u;
    status = cjgui_win_validate_text_grapheme_boundary(text, byteLength,
        (uint64_t)startByte, &startUnits);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    status = cjgui_win_validate_text_grapheme_boundary(text, byteLength,
        (uint64_t)endByte, &endUnits);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    if (endUnits < startUnits || endUnits > totalUnits)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (startUnits == endUnits) return CJGUI_INTERNAL_RENDERER_OK;

    UINT32 required = 0u;
    HRESULT hr = IDWriteTextLayout_HitTestTextRange(node->textLayout,
        startUnits, endUnits - startUnits, 0.0f, 0.0f, NULL, 0u, &required);
    if (required > 16384u || (FAILED(hr) && hr != E_NOT_SUFFICIENT_BUFFER)) {
        s->lastGraphicsFailure = hr;
        return required > 16384u ? CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED
            : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (!required) return CJGUI_INTERNAL_RENDERER_OK;
    uint64_t scratchBytes = (uint64_t)required * sizeof(DWRITE_HIT_TEST_METRICS);
    if (!cjgui_win_text_budget_reserve_scratch(s, scratchBytes))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    DWRITE_HIT_TEST_METRICS *metrics = (DWRITE_HIT_TEST_METRICS *)calloc(required, sizeof(*metrics));
    if (!metrics) {
        cjgui_win_text_budget_release_scratch(s, scratchBytes);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    UINT32 actual = 0u;
    hr = IDWriteTextLayout_HitTestTextRange(node->textLayout, startUnits,
        endUnits - startUnits, 0.0f, 0.0f, metrics, required, &actual);
    if (FAILED(hr) || actual > required) {
        free(metrics);
        cjgui_win_text_budget_release_scratch(s, scratchBytes);
        s->lastGraphicsFailure = hr;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    double originX = (double)node->node.x + node->geometry.translateX + node->textLogicalOffsetX;
    double originY = (double)node->node.y + node->geometry.translateY - node->multilineScrollY;
    uint32_t emitted = 0u;
    for (UINT32 i = 0u; i < actual && emitted < (uint32_t)maxRects; ++i) {
        if (!(metrics[i].width > 0.0f) || !(metrics[i].height > 0.0f)) continue;
        if (outRects) {
            outRects[emitted * 4u + 0u] = originX + metrics[i].left;
            outRects[emitted * 4u + 1u] = originY + metrics[i].top;
            outRects[emitted * 4u + 2u] = metrics[i].width;
            outRects[emitted * 4u + 3u] = metrics[i].height;
        }
        ++emitted;
    }
    free(metrics);
    cjgui_win_text_budget_release_scratch(s, scratchBytes);
    *outCount = emitted;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus hit_test_composable_text_impl(uint64_t token, uint64_t nodeId,
    double x, double y, uint64_t expectedSceneVersion, uint32_t *outByteOffset,
    uint32_t *outAffinity) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outByteOffset || !outAffinity) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t meta[8] = {0}; double rect[4] = {0};
    CjguiInternalRendererStatus status = cjgui_internal_renderer_text_position_v1(token,
        nodeId, expectedSceneVersion, 1u, 0, 2u, 0u, 0u, 0u, x, y, meta, rect);
    if (status == CJGUI_INTERNAL_RENDERER_OK) {
        *outByteOffset = (uint32_t)meta[2];
        *outAffinity = (uint32_t)meta[3];
    }
    return status;
}

CjguiInternalRendererStatus cjgui_win_text_stop_resolve_impl(uint64_t token, uint64_t nodeId,
    int64_t displayByte, uint32_t branchIn, uint64_t expectedSceneVersion,
    uint32_t *outByte, uint32_t *outBranch, uint32_t *outLineFirstChar,
    uint32_t *outLineLength, double *outX) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outByte || !outBranch || !outLineFirstChar || !outLineLength || !outX || branchIn > 2u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t meta[8] = {0}; double rect[4] = {0};
    CjguiInternalRendererStatus status = cjgui_internal_renderer_text_position_v1(token,
        nodeId, expectedSceneVersion, 0u, displayByte, branchIn, 0u, 0u,
        0u, 0.0, 0.0, meta, rect);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    CjguiWindowsSceneNode *node = NULL;
    status = windows_accepted_text_node(s, nodeId, expectedSceneVersion, &node);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    const char *text = cjgui_win_text_layout_value(node);
    uint64_t bytes = 0u; uint32_t totalUnits = 0u, units = 0u;
    status = cjgui_win_text_layout_units(text, &bytes, &totalUnits);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    status = cjgui_win_validate_text_grapheme_boundary(text, bytes, (uint64_t)displayByte, &units);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    DWRITE_HIT_TEST_METRICS hit; memset(&hit, 0, sizeof(hit)); FLOAT hx = 0.0f, hy = 0.0f;
    status = windows_text_position_units(s, node, units, totalUnits, bytes,
        (uint32_t)meta[3], &hit, &hx, &hy);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    DWRITE_LINE_METRICS *lines = NULL; UINT32 lineCount = 0u; uint64_t scratch = 0u;
    status = windows_get_line_metrics(s, node->textLayout, &lines, &lineCount, &scratch);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    UINT32 lineStart = 0u, lineLength = 0u;
    (void)windows_line_for_top(lines, lineCount, hit.top, &lineStart, &lineLength);
    windows_release_line_metrics(s, &lines, scratch);
    *outByte = (uint32_t)meta[2]; *outBranch = (uint32_t)meta[3];
    *outLineFirstChar = lineStart; *outLineLength = lineLength; *outX = rect[0];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_text_stop_neighbor_impl(uint64_t token, uint64_t nodeId,
    int64_t displayByte, uint32_t branchIn, uint32_t left, uint64_t expectedSceneVersion,
    uint32_t *outByte, uint32_t *outBranch) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outByte || !outBranch || branchIn > 2u || left > 1u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t meta[8] = {0}; double rect[4] = {0};
    CjguiInternalRendererStatus status = cjgui_internal_renderer_text_position_v1(token,
        nodeId, expectedSceneVersion, 2u, displayByte, branchIn, 0u, 0u,
        left ? 0u : 1u, 0.0, 0.0, meta, rect);
    if (status == CJGUI_INTERNAL_RENDERER_OK) {
        *outByte = (uint32_t)meta[2]; *outBranch = (uint32_t)meta[3];
    }
    return status;
}

static int32_t text_line_rect_count_impl(uint64_t token, uint64_t nodeId,
    int64_t startByte, int64_t endByte, int32_t maxRects, uint64_t expectedSceneVersion) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return -(int32_t)owner;
    uint32_t count = 0u;
    CjguiInternalRendererStatus status = windows_text_line_rects(s, nodeId, startByte,
        endByte, maxRects, expectedSceneVersion, NULL, &count);
    return status == CJGUI_INTERNAL_RENDERER_OK ? (int32_t)count : -(int32_t)status;
}

double cjgui_internal_renderer_text_line_rect_value(uint64_t token, uint64_t nodeId,
    int64_t startByte, int64_t endByte, int32_t maxRects, int32_t index,
    int32_t component, uint64_t expectedSceneVersion) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || index < 0 ||
        component < 0 || component > 3 || maxRects <= 0 || index >= maxRects) return 0.0;
    double *rects = (double *)calloc((size_t)maxRects * 4u, sizeof(double));
    if (!rects) return 0.0;
    uint32_t count = 0u;
    CjguiInternalRendererStatus status = windows_text_line_rects(s, nodeId, startByte,
        endByte, maxRects, expectedSceneVersion, rects, &count);
    double result = status == CJGUI_INTERNAL_RENDERER_OK && (uint32_t)index < count
        ? rects[(size_t)index * 4u + (uint32_t)component] : 0.0;
    free(rects);
    return result;
}

CjguiInternalRendererStatus cjgui_win_diagnostic_node_geometry_impl(uint64_t token, uint32_t nodeIndex,
    CjguiInternalRendererDiagnosticNodeGeometry *outGeometry) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outGeometry) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outGeometry, 0, sizeof(*outGeometry));
    outGeometry->sceneVersion = s->sceneVersion;
    outGeometry->frameIndex = s->frameIndex;
    if (!s->acceptedScene.configured || nodeIndex >= s->acceptedScene.count ||
        !s->acceptedScene.nodes[nodeIndex].hasNode)
        return CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED;
    CjguiInternalRendererComposableNode *node = &s->acceptedScene.nodes[nodeIndex].node;
    CjguiInternalRendererComposableGeometry *geometry = &s->acceptedScene.nodes[nodeIndex].geometry;
    outGeometry->outputX = (double)node->x + geometry->translateX;
    outGeometry->outputY = (double)node->y + geometry->translateY;
    outGeometry->outputWidth = (double)node->width;
    outGeometry->outputHeight = (double)node->height;
    outGeometry->flags = 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

int cjgui_win_utf16_length(const char *utf8, uint32_t *outLength) {
    if (!utf8 || !outLength) return 0;
    size_t bytes = strnlen(utf8, CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY + 1u);
    if (bytes > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY || bytes > INT_MAX) return 0;
    if (!bytes) { *outLength = 0u; return 1; }
    int units = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8,
        (int)bytes, NULL, 0);
    if (units <= 0) return 0;
    *outLength = (uint32_t)units;
    return 1;
}

int cjgui_win_utf8_offset_for_utf16(const char *utf8, uint32_t target,
    uint64_t *outByteOffset) {
    if (!utf8 || !outByteOffset) return 0;
    const uint8_t *bytes = (const uint8_t *)utf8;
    uint64_t length = strnlen(utf8, CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY + 1u);
    if (length > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY) return 0;
    uint64_t byte = 0u; uint32_t units = 0u;
    while (byte < length) {
        uint8_t first = bytes[byte];
        uint64_t scalarBytes = first < 0x80u ? 1u :
            (first & 0xe0u) == 0xc0u ? 2u : (first & 0xf0u) == 0xe0u ? 3u : 4u;
        uint32_t scalarUnits = scalarBytes == 4u ? 2u : 1u;
        if (units == target) { *outByteOffset = byte; return 1; }
        if (target > units && target < units + scalarUnits) return 0;
        units += scalarUnits;
        byte += scalarBytes;
    }
    if (units == target) { *outByteOffset = length; return 1; }
    return 0;
}

int cjgui_win_utf8_grapheme_boundary(const char *utf8, uint64_t length,
    uint64_t offset) {
    if (offset > length) return 0;
    if (length == 0u) return offset == 0u;
    uint64_t probe = offset;
    if (probe == length) {
        --probe;
        while (probe > 0u && (((const uint8_t *)utf8)[probe] & 0xc0u) == 0x80u) --probe;
    }
    uint64_t start = 0u, end = 0u;
    CjguiInternalRendererStatus status = cjgui_internal_renderer_grapheme_cluster_range(
        utf8, length, probe, &start, &end);
    return status == CJGUI_INTERNAL_RENDERER_OK &&
        ((offset == length && end == length) || (offset < length && start == offset));
}
