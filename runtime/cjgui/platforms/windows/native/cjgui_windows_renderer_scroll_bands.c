/* Layout-relative, immutable RGBA bands for a scrolling multiline text node. */
#include "cjgui_windows_renderer_internal.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

int cjgui_win_retain_text_bands(CjguiWindowsTextBands *bands) {
    if (!bands || bands->refs == UINT32_MAX) return 0;
    ++bands->refs;
    return 1;
}

void cjgui_win_release_text_bands(CjguiWindowsTextBands **slot) {
    CjguiWindowsTextBands *bands = *slot;
    *slot = NULL;
    if (!bands || --bands->refs) return;
    for (uint32_t i = 0; i < bands->count; ++i)
        cjgui_win_release_text_texture_lease(&bands->bands[i].lease);
    free(bands);
}

static const CjguiWindowsTextBand *cached_text_band(const CjguiWindowsTextBands *bands,
    uint32_t index) {
    return bands && index >= bands->first && index - bands->first < bands->count ?
        &bands->bands[index - bands->first] : NULL;
}

CjguiInternalRendererStatus cjgui_win_prepare_text_bands(CjguiWindowsRendererSession *s,
    const CjguiWindowsScene *scene, uint32_t index, CjguiWindowsSceneNode *node,
    CjguiWindowsTextRasterRect rect, double contentHeight, int *handled) {
    *handled = 0;
    if ((!node->scrollRasterRequested && !node->textBands) ||
        node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        node->node.rotateDegrees != 0.0 ||
        (node->geometry.scaleX > 0.0 && node->geometry.scaleX != 1.0) ||
        (node->geometry.scaleY > 0.0 && node->geometry.scaleY != 1.0) ||
        !node->value || !node->value[0] || contentHeight <= node->node.height ||
        !(rect.width > 0.0 && rect.height > 0.0))
        return CJGUI_INTERNAL_RENDERER_OK;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    double bottom = ceil(contentHeight * scale);
    if (!isfinite(bottom) || bottom > UINT32_MAX - CJGUI_WINDOWS_TEXT_BAND_ROWS || rect.width * scale > 8192.0)
        return CJGUI_INTERNAL_RENDERER_OK;
    uint32_t width = (uint32_t)ceil(rect.width * scale - 1e-7);
    uint32_t fullRows = (uint32_t)bottom;
    uint32_t start = (uint32_t)llround(rect.y * scale) / CJGUI_WINDOWS_TEXT_BAND_ROWS;
    uint32_t end = ((uint32_t)ceil((rect.y + rect.height) * scale) + CJGUI_WINDOWS_TEXT_BAND_ROWS - 1) / CJGUI_WINDOWS_TEXT_BAND_ROWS;
    if (start) --start;
    if (end * CJGUI_WINDOWS_TEXT_BAND_ROWS < fullRows) ++end;
    if (!width || end <= start || end - start > CJGUI_WINDOWS_TEXT_BANDS_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_OK;

    uint64_t rows = min(end * CJGUI_WINDOWS_TEXT_BAND_ROWS, fullRows) - start * CJGUI_WINDOWS_TEXT_BAND_ROWS;
    uint64_t other = cjgui_win_scene_unique_text_texture_bytes(scene, index);
    uint64_t bytes = rows * width * 4u;
    if (other > CJGUI_WINDOWS_TEXT_SCENE_TEXTURE_CAPACITY ||
        bytes > CJGUI_WINDOWS_TEXT_SCENE_TEXTURE_CAPACITY - other)
        return CJGUI_INTERNAL_RENDERER_OK;

    /* The node's existing layout adoption gate covers body, font, width and
       DPI. Node tint changes release all textures before reaching this path.
       Caret and selection are separate draw-time layers on this layout. */
    CjguiWindowsTextBands *old = node->textBands;
    if (old && (old->width != width || old->x != rect.x || old->layout != node->layoutLease))
        old = NULL;
    if (old && old->first == start && old->count == end - start) {
        *handled = 1;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    CjguiWindowsTextBands *next = calloc(1, sizeof(*next));
    if (!next) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    next->refs = 1u;
    next->width = width;
    next->first = start;
    next->count = end - start;
    next->x = rect.x;
    next->layout = node->layoutLease;
    uint64_t ink = 0;
    for (uint32_t i = start; i < end;) {
        CjguiWindowsTextBand *band = &next->bands[i - start];
        const CjguiWindowsTextBand *cached = cached_text_band(old, i);
        if (cached && cjgui_win_retain_text_texture_lease(cached->lease)) {
            *band = *cached;
            ink += band->ink;
            ++i;
            continue;
        }

        const uint32_t bandRows = CJGUI_WINDOWS_TEXT_BAND_ROWS;
        const uint32_t availableRows = fullRows - i * bandRows;
        uint32_t sliceCount = 1u;
        uint32_t height = min(bandRows, availableRows);
        /* Raster adjacent cache misses together, then keep each immutable
           texture independently reusable in the next viewport. */
        while (sliceCount < CJGUI_WINDOWS_TEXT_RASTER_MAX_SLICES &&
            i + sliceCount < end && !cached_text_band(old, i + sliceCount)) {
            uint32_t groupedHeight = min((sliceCount + 1u) * bandRows, availableRows);
            if ((uint64_t)width * groupedHeight > CJGUI_WINDOWS_TEXT_RASTER_MAX_PIXELS) break;
            ++sliceCount;
            height = groupedHeight;
        }
        uint32_t rasterWidth = 0;
        CjguiInternalRendererStatus status = cjgui_win_rasterize_text_layout(s, node, node->value,
            node->textLayout, (width - 0.0001) / scale, (height - 0.0001) / scale, rect.x,
            (i * bandRows) / scale, 1, 1, sliceCount - 1u, sliceCount > 1u ? band + 1 : NULL,
            &band->lease, &rasterWidth, &band->height, &band->ink);
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            cjgui_win_release_text_bands(&next);
            return status;
        }
        for (uint32_t j = 0; j < sliceCount; ++j) ink += band[j].ink;
        i += sliceCount;
    }
    cjgui_win_release_node_textures_only(node);
    node->textBands = next;
    node->textMaskNonzeroPixels = ink;
    *handled = 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_draw_text_bands(CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *node, FLOAT x, FLOAT y, FLOAT scale, FLOAT opacity,
    const CjguiWindowsRotation *rotation, const D3D11_RECT *scissor) {
    CjguiWindowsTextBands *bands = node->textBands;
    FLOAT ink[4] = {1.0f, 1.0f, 1.0f, opacity};
    FLOAT top = roundf(y - (FLOAT)node->multilineScrollY * scale);
    FLOAT left = x + (FLOAT)(node->textLogicalOffsetX + bands->x) * scale;
    for (uint32_t i = 0; i < bands->count; ++i) {
        CjguiWindowsTextBand *band = &bands->bands[i];
        FLOAT bandY = top + (FLOAT)((bands->first + i) * CJGUI_WINDOWS_TEXT_BAND_ROWS);
        if (!band->ink) continue;
        if (!rotation || !rotation->active) {
            if (left >= scissor->right || left + bands->width <= scissor->left ||
                bandY >= scissor->bottom || bandY + band->height <= scissor->top) continue;
        } else if (bandY >= s->height || bandY + band->height <= 0.0f) continue;
        CjguiInternalRendererStatus status = cjgui_win_draw_scene_quad_rotated(s,
            left, bandY, (FLOAT)bands->width, (FLOAT)band->height, ink, band->lease->view, rotation);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}
