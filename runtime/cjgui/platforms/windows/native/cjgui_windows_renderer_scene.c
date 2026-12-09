/* cjgui_windows_renderer_scene.c -- PROTOTYPE generated from cjgui_windows_renderer.c
   场景节点克隆/释放、文本准备、多行视口、图片资源、节点设置器、有界场景准备状态机 */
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
#include "cjgui_windows_wic.h"


void cjgui_win_release_scene_node(CjguiWindowsSceneNode *node) {
    if (!node) return;
    free(node->label); free(node->value); free(node->imageResourcePath); free(node->imageResourceId);
    free(node->semanticId); free(node->bindingKey); free(node->rowKey);
    free(node->parentRowKey); free(node->semanticLabel); free(node->textRuns);
    cjgui_win_release_text_texture_lease(&node->imageLease);
    cjgui_win_release_node_textures_only(node);
    if (node->textLayout) IDWriteTextLayout_Release(node->textLayout);
    if (node->labelTextLayout) IDWriteTextLayout_Release(node->labelTextLayout);
    memset(node, 0, sizeof(*node));
}

void cjgui_win_release_scene(CjguiWindowsScene *scene) {
    if (!scene) return;
    for (uint32_t i = 0; i < scene->count; ++i) cjgui_win_release_scene_node(&scene->nodes[i]);
    free(scene->nodes);
    memset(scene, 0, sizeof(*scene));
}


int cjgui_win_text_node_kind(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE;
}

CjguiInternalRendererStatus cjgui_win_clone_scene_node(CjguiWindowsSceneNode *out,
    const CjguiWindowsSceneNode *source) {
    if (!out || !source || !source->hasNode) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(out, 0, sizeof(*out));
    out->imageResourceVersion = source->imageResourceVersion;
    if (source->imageLease) {
        if (!cjgui_win_retain_text_texture_lease(source->imageLease)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        out->imageLease = source->imageLease;
    }
    out->node = source->node;
    out->geometry = source->geometry;
    out->textTextureWidth = source->textTextureWidth;
    out->textTextureHeight = source->textTextureHeight;
    out->labelTextureWidth = source->labelTextureWidth;
    out->labelTextureHeight = source->labelTextureHeight;
    out->textLogicalOffsetX = source->textLogicalOffsetX;
    out->textLogicalWidth = source->textLogicalWidth;
    out->labelLogicalWidth = source->labelLogicalWidth;
    out->multilineScrollY = source->multilineScrollY;
    out->textRasterRect = source->textRasterRect;
    out->labelRasterRect = source->labelRasterRect;
    out->textDpi = source->textDpi;
    out->layoutLease = source->layoutLease;
    out->textLayoutInputKey = source->textLayoutInputKey;
    out->textMaskNonzeroPixels = source->textMaskNonzeroPixels;
    out->hasNode = source->hasNode;
    out->candidateRetainedBindingValid = source->candidateRetainedBindingValid;
    out->hasGeometry = 0u;
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    uint64_t length = 0u;
#define CJGUI_WINDOWS_CLONE_STRING(field) \
    do { \
        out->field = cjgui_win_copy_valid_utf8(source->field ? source->field : "", \
            CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, &length, &status); \
        if (!out->field || status != CJGUI_INTERNAL_RENDERER_OK) goto failed; \
        out->ownedBytes += length; \
    } while (0)
    CJGUI_WINDOWS_CLONE_STRING(label);
    CJGUI_WINDOWS_CLONE_STRING(value);
    CJGUI_WINDOWS_CLONE_STRING(imageResourcePath);
    CJGUI_WINDOWS_CLONE_STRING(imageResourceId);
    CJGUI_WINDOWS_CLONE_STRING(semanticId);
    CJGUI_WINDOWS_CLONE_STRING(bindingKey);
    CJGUI_WINDOWS_CLONE_STRING(rowKey);
    CJGUI_WINDOWS_CLONE_STRING(parentRowKey);
    CJGUI_WINDOWS_CLONE_STRING(semanticLabel);
    CJGUI_WINDOWS_CLONE_STRING(textRuns);
#undef CJGUI_WINDOWS_CLONE_STRING
    out->textLayout = source->textLayout;
    if (out->textLayout) IDWriteTextLayout_AddRef(out->textLayout);
    out->labelTextLayout = source->labelTextLayout;
    if (out->labelTextLayout) IDWriteTextLayout_AddRef(out->labelTextLayout);
    if (source->textBands) {
        if (!cjgui_win_retain_text_bands(source->textBands)) { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; goto failed; }
        out->textBands = source->textBands;
    }
    if (source->textLease) {
        if (!cjgui_win_retain_text_texture_lease(source->textLease)) { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; goto failed; }
        out->textLease = source->textLease;
        out->textTexture = source->textLease->texture;
        out->textView = source->textLease->view;
    } else {
        out->textTexture = source->textTexture;
        if (out->textTexture) ID3D11Texture2D_AddRef(out->textTexture);
        out->textView = source->textView;
        if (out->textView) ID3D11ShaderResourceView_AddRef(out->textView);
    }
    if (source->labelTextLease) {
        if (!cjgui_win_retain_text_texture_lease(source->labelTextLease)) { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; goto failed; }
        out->labelTextLease = source->labelTextLease;
        out->labelTextTexture = source->labelTextLease->texture;
        out->labelTextView = source->labelTextLease->view;
    } else {
        out->labelTextTexture = source->labelTextTexture;
        if (out->labelTextTexture) ID3D11Texture2D_AddRef(out->labelTextTexture);
        out->labelTextView = source->labelTextView;
        if (out->labelTextView) ID3D11ShaderResourceView_AddRef(out->labelTextView);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
failed:
    cjgui_win_release_scene_node(out);
    return status;
}

static CjguiInternalRendererStatus copy_node_strings(CjguiWindowsSceneNode *out,
    const CjguiInternalRendererComposableNode *node, const char *label, const char *value,
    const char *imagePath, const char *imageId, const char *runs) {
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    uint64_t length = 0u;
#define CJGUI_WINDOWS_COPY_STRING(field, input) \
    do { \
        out->field = cjgui_win_copy_valid_utf8((input), CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, \
            &length, &status); \
        if (!out->field || status != CJGUI_INTERNAL_RENDERER_OK) return status; \
        if (length > CJGUI_WINDOWS_TEXT_BYTE_CAPACITY - out->ownedBytes) \
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED; \
        out->ownedBytes += length; \
    } while (0)
    CJGUI_WINDOWS_COPY_STRING(label, label);
    CJGUI_WINDOWS_COPY_STRING(value, value);
    CJGUI_WINDOWS_COPY_STRING(imageResourcePath, imagePath);
    CJGUI_WINDOWS_COPY_STRING(imageResourceId, imageId);
    CJGUI_WINDOWS_COPY_STRING(semanticId, "");
    CJGUI_WINDOWS_COPY_STRING(bindingKey, "");
    CJGUI_WINDOWS_COPY_STRING(rowKey, "");
    CJGUI_WINDOWS_COPY_STRING(parentRowKey, "");
    CJGUI_WINDOWS_COPY_STRING(semanticLabel, "");
    CJGUI_WINDOWS_COPY_STRING(textRuns, runs);
#undef CJGUI_WINDOWS_COPY_STRING
    out->node = *node;
    out->geometry.nodeId = node->nodeId;
    out->geometry.clipCount = node->clipConstraintCount;
    out->hasNode = 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static int text_texture_bytes_for_box(CjguiWindowsRendererSession *s, double width,
    double height, uint64_t *outBytes) {
    if (!s || !outBytes || !isfinite(width) || !isfinite(height) || width <= 0.0 || height <= 0.0)
        return 0;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    double pixelWidth = ceil(width * scale), pixelHeight = ceil(height * scale);
    if (!isfinite(pixelWidth) || !isfinite(pixelHeight) || pixelWidth < 1.0 || pixelHeight < 1.0 ||
        pixelWidth > 8192.0 || pixelHeight > 8192.0 || pixelWidth * pixelHeight > 4.0 * 1024.0 * 1024.0)
        return 0;
    uint64_t pixels = (uint64_t)pixelWidth * (uint64_t)pixelHeight;
    if (pixels > UINT64_MAX / 4u) return 0;
    *outBytes = pixels * 4u;
    return 1;
}

static uint64_t next_text_layout_lease(CjguiWindowsRendererSession *s) {
    if (!s) return 0u;
    ++s->nextTextLayoutLease;
    if (!s->nextTextLayoutLease) ++s->nextTextLayoutLease;
    return s->nextTextLayoutLease;
}


void cjgui_win_trace_small_display(CjguiWindowsRendererSession *s, const char *stage,
    uint64_t preparation, uint64_t scene, const CjguiWindowsSceneNode *node) {
    if (!cjgui_win_owner_trace_enabled() || !node || !node->hasNode ||
        (node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
         node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT)) return;
    const char *value = node->value ? node->value : "";
    size_t bytes = strlen(value);
    if (bytes > 32u) return;
    fprintf(stderr, "CJGUI_WINDOWS_DISPLAY_NATIVE stage=%s session=%llu generation=%llu prep=%llu scene=%llu node=%llu resource=%lld bytes=%llu preserve=%u value_hex=",
        stage, (unsigned long long)s->token, (unsigned long long)s->sessionGeneration,
        (unsigned long long)preparation, (unsigned long long)scene,
        (unsigned long long)node->node.nodeId, (long long)node->node.resourceId,
        (unsigned long long)bytes, node->node.preservesActiveLocalText);
    for (size_t i = 0; i < bytes; ++i) fprintf(stderr, "%02x", (unsigned char)value[i]);
    fprintf(stderr, "\n"); fflush(stderr);
}

static uint64_t windows_text_layout_input_key(CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *node, const char *bodyText) {
    uint64_t key = 1469598103934665603ull;
    const CjguiInternalRendererComposableNode *n = node ? &node->node : NULL;
    uint32_t kind = n ? n->nodeKind : 0u;
    key = cjgui_win_fnv1a64(key, &kind, sizeof(kind));
    double fontSize = (n && n->fontSize > 0.0) ? n->fontSize : 14.0;
    key = cjgui_win_fnv1a64(key, &fontSize, sizeof(fontSize));
    uint32_t weight = n ? n->fontWeight : 0u;
    uint32_t family = n ? n->fontFamily : 0u;
    key = cjgui_win_fnv1a64(key, &weight, sizeof(weight));
    key = cjgui_win_fnv1a64(key, &family, sizeof(family));
    double width = n ? (double)n->width : 0.0;
    double height = n ? (double)n->height : 0.0;
    key = cjgui_win_fnv1a64(key, &width, sizeof(width));
    key = cjgui_win_fnv1a64(key, &height, sizeof(height));
    uint64_t dpi = s ? (uint64_t)s->dpi : 0u;
    key = cjgui_win_fnv1a64(key, &dpi, sizeof(dpi));
    uint32_t editable = (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) ? 1u : 0u;
    key = cjgui_win_fnv1a64(key, &editable, sizeof(editable));
    const char *body = bodyText ? bodyText : "";
    key = cjgui_win_fnv1a64(key, body, strlen(body) + 1u);
    const char *label = (node && node->label) ? node->label : "";
    key = cjgui_win_fnv1a64(key, label, strlen(label) + 1u);
    const char *runs = (node && node->textRuns) ? node->textRuns : "";
    CjguiWindowsTextStyleRun *parsed = NULL;
    uint32_t runCount = 0u;
    CjguiInternalRendererStatus parsedStatus = cjgui_win_parse_style_run_list(runs, body, &parsed, &runCount);
    if (parsedStatus == CJGUI_INTERNAL_RENDERER_OK) {
        for (uint32_t i = 0; i < runCount; ++i) {
            const CjguiWindowsTextStyleRun *run = &parsed[i];
            if (run->selectionBackgroundOnly) continue;
            key = cjgui_win_fnv1a64(key, &run->start16, sizeof(run->start16));
            key = cjgui_win_fnv1a64(key, &run->end16, sizeof(run->end16));
            key = cjgui_win_fnv1a64(key, &run->fontSize, sizeof(run->fontSize));
            key = cjgui_win_fnv1a64(key, &run->fontWeight, sizeof(run->fontWeight));
            key = cjgui_win_fnv1a64(key, &run->fontFamily, sizeof(run->fontFamily));
            key = cjgui_win_fnv1a64(key, &run->red, sizeof(run->red));
            key = cjgui_win_fnv1a64(key, &run->green, sizeof(run->green));
            key = cjgui_win_fnv1a64(key, &run->blue, sizeof(run->blue));
            key = cjgui_win_fnv1a64(key, &run->alpha, sizeof(run->alpha));
            key = cjgui_win_fnv1a64(key, &run->hasBackground, sizeof(run->hasBackground));
            key = cjgui_win_fnv1a64(key, &run->backgroundRed, sizeof(run->backgroundRed));
            key = cjgui_win_fnv1a64(key, &run->backgroundGreen, sizeof(run->backgroundGreen));
            key = cjgui_win_fnv1a64(key, &run->backgroundBlue, sizeof(run->backgroundBlue));
            key = cjgui_win_fnv1a64(key, &run->backgroundAlpha, sizeof(run->backgroundAlpha));
        }
        free(parsed);
    } else {
        /* Invalid runs fail preparation later; keep them distinct so no stale
           valid layout can be adopted while that rejection is in flight. */
        key = cjgui_win_fnv1a64(key, runs, strlen(runs) + 1u);
        free(parsed);
    }
    if (!key) key = 1u;
    return key;
}

void cjgui_win_release_node_textures_only(CjguiWindowsSceneNode *node) {
    if (!node) return;
    cjgui_win_release_text_bands(&node->textBands);
    if (node->textLease) cjgui_win_release_text_texture_lease(&node->textLease);
    else {
        if (node->textView) ID3D11ShaderResourceView_Release(node->textView);
        if (node->textTexture) ID3D11Texture2D_Release(node->textTexture);
    }
    if (node->labelTextLease) cjgui_win_release_text_texture_lease(&node->labelTextLease);
    else {
        if (node->labelTextView) ID3D11ShaderResourceView_Release(node->labelTextView);
        if (node->labelTextTexture) ID3D11Texture2D_Release(node->labelTextTexture);
    }
    node->textLease = NULL;
    node->labelTextLease = NULL;
    node->textTexture = NULL;
    node->textView = NULL;
    node->labelTextTexture = NULL;
    node->labelTextView = NULL;
    node->textTextureWidth = 0u;
    node->textTextureHeight = 0u;
    node->labelTextureWidth = 0u;
    node->labelTextureHeight = 0u;
    node->textMaskNonzeroPixels = 0u;
    /* No bitmap, no painted decoration: the record describes pixels that are gone. */
    node->rasterSelectionStart16 = 0u;
    node->rasterSelectionEnd16 = 0u;
    node->rasterSelectionValid = 0u;
}

static int adopt_old_text_layout(CjguiWindowsSceneNode *next,
    const CjguiWindowsSceneNode *old) {
    if (!next || !old || !old->textLayout) return 0;
    if (next == old) return 1;
    CjguiWindowsTextBands *bands = NULL;
    CjguiWindowsTextTextureLease *body = NULL, *label = NULL;
    if (old->textBands && !cjgui_win_retain_text_bands(old->textBands)) return 0;
    bands = old->textBands;
    if (old->textLease && !cjgui_win_retain_text_texture_lease(old->textLease)) goto failed;
    body = old->textLease;
    if (old->labelTextLease && !cjgui_win_retain_text_texture_lease(old->labelTextLease)) goto failed;
    label = old->labelTextLease;

    IDWriteTextLayout_AddRef(old->textLayout);
    if (old->labelTextLayout) IDWriteTextLayout_AddRef(old->labelTextLayout);
    if (!body && old->textTexture) ID3D11Texture2D_AddRef(old->textTexture);
    if (!body && old->textView) ID3D11ShaderResourceView_AddRef(old->textView);
    if (!label && old->labelTextTexture) ID3D11Texture2D_AddRef(old->labelTextTexture);
    if (!label && old->labelTextView) ID3D11ShaderResourceView_AddRef(old->labelTextView);
    if (next->textLayout) IDWriteTextLayout_Release(next->textLayout);
    if (next->labelTextLayout) IDWriteTextLayout_Release(next->labelTextLayout);
    cjgui_win_release_node_textures_only(next);
    next->textLayout = old->textLayout;
    next->labelTextLayout = old->labelTextLayout;
    next->textBands = bands;
    next->textLease = body;
    next->labelTextLease = label;
    next->textTexture = old->textTexture;
    next->textView = old->textView;
    next->labelTextTexture = old->labelTextTexture;
    next->labelTextView = old->labelTextView;
    next->textTextureWidth = old->textTextureWidth;
    next->textTextureHeight = old->textTextureHeight;
    next->labelTextureWidth = old->labelTextureWidth;
    next->labelTextureHeight = old->labelTextureHeight;
    next->textLogicalOffsetX = old->textLogicalOffsetX;
    next->textLogicalWidth = old->textLogicalWidth;
    next->labelLogicalWidth = old->labelLogicalWidth;
    next->textRasterRect = old->textRasterRect;
    next->labelRasterRect = old->labelRasterRect;
    next->textDpi = old->textDpi;
    next->layoutLease = old->layoutLease;
    next->textLayoutInputKey = old->textLayoutInputKey;
    next->textMaskNonzeroPixels = old->textMaskNonzeroPixels;
    /* The adopted bitmap is the old one, byte for byte, so it carries exactly the
       decoration the old node was credited with painting. */
    next->rasterSelectionStart16 = old->rasterSelectionStart16;
    next->rasterSelectionEnd16 = old->rasterSelectionEnd16;
    next->rasterSelectionValid = old->rasterSelectionValid;
    return 1;
failed:
    cjgui_win_release_text_texture_lease(&body);
    cjgui_win_release_text_bands(&bands);
    return 0;
}


/* DWrite layout remains in the original node-local box. Only its visible
   raster coverage changes; scrolling never grants input authority or changes
   a layout lease. Geometry must be supplied by this same candidate first. */
static CjguiWindowsTextRasterRect windows_text_raster_rect(
    CjguiWindowsRendererSession *s, const CjguiWindowsSceneNode *node,
    double bodyOffset, double boxWidth) {
    CjguiWindowsTextRasterRect result = {0};
    if (!s || !node->hasGeometry || !(boxWidth > 0.0) || node->node.height <= 0) return result;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    double left = 0.0, top = 0.0, right = (double)s->width / scale, bottom = (double)s->height / scale;
    uint32_t count = node->node.clipConstraintCount ? node->node.clipConstraintCount : 1u;
    for (uint32_t i = 0; i < count; ++i) {
        double x, y, width, height, radius;
        cjgui_win_clip_constraint(node, i, &x, &y, &width, &height, &radius);
        if (width > 0.0 && height > 0.0) {
            left = fmax(left, x); top = fmax(top, y);
            right = fmin(right, x + width); bottom = fmin(bottom, y + height);
        }
    }
    double originX = node->node.x + node->geometry.translateX + bodyOffset;
    double contentHeight = (double)node->node.height;
    double originY = node->node.y + node->geometry.translateY;
    if (node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        DWRITE_TEXT_METRICS metrics = {0};
        if (!node->textLayout || FAILED(IDWriteTextLayout_GetMetrics(node->textLayout, &metrics))) return result;
        contentHeight = fmax(contentHeight, (double)metrics.height);
        left = fmax(left, node->node.x + node->geometry.translateX);
        right = fmin(right, node->node.x + node->geometry.translateX + node->node.width);
        top = fmax(top, originY);
        bottom = fmin(bottom, originY + node->node.height);
        originY -= node->multilineScrollY;
    }
    left = fmax(0.0, left - originX); top = fmax(0.0, top - originY);
    right = fmin(boxWidth, right - originX);
    bottom = fmin(contentHeight, bottom - originY);
    if (!(right > left && bottom > top)) return result;
    /* A finite AA guard snapped to the unchanged layout's pixel grid. Exact
       visual clipping still happens at draw; no viewport constraint reflows text. */
    result.x = fmax(0.0, floor((left - 2.0) * scale) / scale);
    result.y = fmax(0.0, floor((top - 2.0) * scale) / scale);
    result.width = fmin(boxWidth, ceil((right + 2.0) * scale) / scale) - result.x;
    result.height = fmin(contentHeight, ceil((bottom + 2.0) * scale) / scale) - result.y;
    return result;
}

static int text_raster_contains(CjguiWindowsTextRasterRect old,
    CjguiWindowsTextRasterRect wanted) {
    return old.width > 0.0 && old.height > 0.0 &&
        old.x <= wanted.x && old.y <= wanted.y &&
        old.x + old.width >= wanted.x + wanted.width &&
        old.y + old.height >= wanted.y + wanted.height;
}

CjguiInternalRendererStatus cjgui_win_prepare_scene_node_raster(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene, uint32_t index, CjguiWindowsSceneNode *node) {
    if (!cjgui_win_text_node_kind(node->node.nodeKind) || !node->hasGeometry)
        return CJGUI_INTERNAL_RENDERER_OK;
    if (!node->textLayout || node->textDpi != s->dpi) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    double contentHeight = node->node.height;
    if (node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        DWRITE_TEXT_METRICS metrics = {0};
        HRESULT hr = IDWriteTextLayout_GetMetrics(node->textLayout, &metrics);
        if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
        contentHeight = fmax(contentHeight, metrics.height);
        node->multilineScrollY = fmin(fmax(0.0, node->multilineScrollY),
            fmax(0.0, (double)metrics.height - node->node.height));
    }
    const char *body = node->value ? node->value : "";
    if (node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON && node->label && node->label[0])
        body = node->label;
    CjguiWindowsTextRasterRect bodyRect = {0}, labelRect = {0};
    if (body[0]) bodyRect = windows_text_raster_rect(s, node, node->textLogicalOffsetX, node->textLogicalWidth);
    if (node->labelTextLayout && node->label && node->label[0])
        labelRect = windows_text_raster_rect(s, node, 0.0, node->labelLogicalWidth);
    int banded = 0;
    CjguiInternalRendererStatus bandStatus = cjgui_win_prepare_text_bands(
        s, scene, index, node, bodyRect, contentHeight, &banded);
    if (banded || (bandStatus != CJGUI_INTERNAL_RENDERER_OK &&
        bandStatus != CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED))
        return bandStatus;
    int bodyVisible = bodyRect.width > 0.0 && bodyRect.height > 0.0;
    int labelVisible = labelRect.width > 0.0 && labelRect.height > 0.0;
    if (!bodyVisible && !labelVisible) {
        cjgui_win_release_node_textures_only(node);
        node->textRasterRect = bodyRect; node->labelRasterRect = labelRect;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if ((!bodyVisible || (node->textView && text_raster_contains(node->textRasterRect, bodyRect))) &&
        (!labelVisible || (node->labelTextView && text_raster_contains(node->labelRasterRect, labelRect))))
        return CJGUI_INTERNAL_RENDERER_OK;
    uint64_t bodyBytes = 0u, labelBytes = 0u;
    if ((bodyVisible && !text_texture_bytes_for_box(s, bodyRect.width, bodyRect.height, &bodyBytes)) ||
        (labelVisible && !text_texture_bytes_for_box(s, labelRect.width, labelRect.height, &labelBytes)))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    uint64_t other = cjgui_win_scene_unique_text_texture_bytes(scene, index);
    if (other > CJGUI_WINDOWS_TEXT_SCENE_TEXTURE_CAPACITY ||
        labelBytes > CJGUI_WINDOWS_TEXT_SCENE_TEXTURE_CAPACITY - other ||
        bodyBytes > CJGUI_WINDOWS_TEXT_SCENE_TEXTURE_CAPACITY - other - labelBytes)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    CjguiWindowsTextTextureLease *bodyLease = NULL, *labelLease = NULL;
    uint32_t bw = 0, bh = 0, lw = 0, lh = 0; uint64_t bi = 0, li = 0;
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    if (labelVisible)
        status = cjgui_win_rasterize_text_layout(s, node, node->label, node->labelTextLayout,
            labelRect.width, labelRect.height, labelRect.x, labelRect.y, 0, 0, 0, NULL, &labelLease, &lw, &lh, &li);
    if (status == CJGUI_INTERNAL_RENDERER_OK && bodyVisible)
        status = cjgui_win_rasterize_text_layout(s, node, body, node->textLayout,
            bodyRect.width, bodyRect.height, bodyRect.x, bodyRect.y, 1, 0, 0, NULL, &bodyLease, &bw, &bh, &bi);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        if (labelLease) cjgui_win_release_text_texture_lease(&labelLease);
        if (bodyLease) cjgui_win_release_text_texture_lease(&bodyLease);
        return status;
    }
    /* Allocate both replacements before dropping this candidate's old refs.
       Accepted and in-flight scenes keep their own immutable leases on failure. */
    cjgui_win_release_node_textures_only(node);
    node->textLease = bodyLease; node->labelTextLease = labelLease;
    node->textTexture = bodyLease ? bodyLease->texture : NULL;
    node->textView = bodyLease ? bodyLease->view : NULL;
    node->labelTextTexture = labelLease ? labelLease->texture : NULL;
    node->labelTextView = labelLease ? labelLease->view : NULL;
    node->textTextureWidth = bw; node->textTextureHeight = bh;
    node->labelTextureWidth = lw; node->labelTextureHeight = lh;
    node->textRasterRect = bodyRect; node->labelRasterRect = labelRect;
    node->textMaskNonzeroPixels = bi + li;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiWindowsSceneNode *windows_accepted_multiline_match(
    CjguiWindowsRendererSession *s, const CjguiWindowsSceneNode *node, uint64_t layoutKey) {
    if (node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        return NULL;
    CjguiWindowsSceneNode *live = cjgui_win_scene_node_by_id(&s->acceptedScene, node->node.nodeId);
    if (!live || live->node.nodeKind != node->node.nodeKind ||
        live->node.resourceId != node->node.resourceId ||
        live->node.acceptedBindingEpoch != node->node.acceptedBindingEpoch ||
        !live->textLayout || live->textDpi != s->dpi || live->textLayoutInputKey != layoutKey ||
        strcmp(live->value ? live->value : "", node->value ? node->value : "") ||
        strcmp(live->semanticId ? live->semanticId : "", node->semanticId ? node->semanticId : "") ||
        strcmp(live->bindingKey ? live->bindingKey : "", node->bindingKey ? node->bindingKey : ""))
        return NULL;
    return live;
}

static int windows_node_text_color_matches(const CjguiWindowsSceneNode *a,
    const CjguiWindowsSceneNode *b) {
    return a->node.textRed == b->node.textRed && a->node.textGreen == b->node.textGreen &&
        a->node.textBlue == b->node.textBlue && a->node.textAlpha == b->node.textAlpha;
}

// ABI 5 adds letterSpacing / lineHeightPoints / maxLines / ellipsisEnabled /
// cornerRadii* to the node POD. Windows currently CARRIES these fields WITHOUT
// painting them: DWrite keeps natural tracking and line height, overflow stays
// on the legacy textMaxLines/textOverflow path, and corners stay uniform.
// Implement them here and in the rounded-rect helpers before claiming support.
CjguiInternalRendererStatus cjgui_win_prepare_scene_node_text(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene, uint32_t nodeIndex, CjguiWindowsSceneNode *node) {
    if (!cjgui_win_text_node_kind(node->node.nodeKind)) return CJGUI_INTERNAL_RENDERER_OK;
    if (s->graphicsRecoveryPending || !s->device || !s->context) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    CjguiInternalRendererStatus status = cjgui_win_reap_text_flights(s);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    double nodeWidth = node->node.width, nodeHeight = node->node.height;
    double fontSize = node->node.fontSize > 0.0 ? node->node.fontSize : 14.0;
    const int editable = node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
        node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    const char *body = node->value ? node->value : "";
    if ((node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
         node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE) && node->label && node->label[0])
        body = node->label;
    uint64_t prepareAt=s->traceEnabled?cjgui_internal_renderer_owner_clock_ns():0;
    uint64_t layoutKey = windows_text_layout_input_key(s, node, body);
    CjguiWindowsSceneNode *live = windows_accepted_multiline_match(s, node, layoutKey);
    if (live) node->multilineScrollY = live->multilineScrollY;
    CjguiWindowsSceneNode *old = live ? live :
        (nodeIndex < scene->count ? &scene->nodes[nodeIndex] : NULL);
    if (old && old->hasNode && old->node.nodeId == node->node.nodeId &&
        old->textLayoutInputKey == layoutKey && old->textLayout && adopt_old_text_layout(node, old)) {
        ++s->textLayoutReuseCount;
        if (!windows_node_text_color_matches(node, old)) cjgui_win_release_node_textures_only(node);
        CjguiInternalRendererStatus reused = cjgui_win_prepare_scene_node_raster(s, scene, nodeIndex, node);
        if (s->traceEnabled && node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
            cjgui_win_trace(s, "layout_reuse", node->node.nodeId, strlen(body),
                cjgui_internal_renderer_owner_clock_ns() - prepareAt, 0, 0, reused);
        return reused;
    }
    IDWriteTextLayout *labelLayout = NULL, *bodyLayout = NULL;
    DWRITE_TEXT_METRICS labelMetrics = {0}, bodyMetrics = {0};
    double labelWidth = 0.0, bodyOffset = 0.0, bodyWidth = nodeWidth;
    /* Multiline body is value-only, as on the common macOS path. Its
       semantic fallback label remains identity metadata, not inline content. */
    if (editable && node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        node->label && node->label[0]) {
        float constraint = (FLOAT)fmax(1.0, fmin(nodeWidth * 0.5, nodeWidth - 1.0));
        status = cjgui_win_create_measured_text_layout(s, node->label, fontSize, node->node.fontWeight,
            node->node.fontFamily, constraint, (FLOAT)nodeHeight, &labelLayout, &labelMetrics);
        if (status != CJGUI_INTERNAL_RENDERER_OK) goto failed;
        labelWidth = fmin(constraint, fmax(0.0, labelMetrics.widthIncludingTrailingWhitespace));
        if (labelWidth <= 0.0) labelWidth = fmin(constraint, fontSize * 0.5);
        bodyOffset = fmin(nodeWidth, labelWidth + 8.0);
        bodyWidth = fmax(1.0, nodeWidth - bodyOffset);
    }
    uint64_t layoutAt=s->traceEnabled?cjgui_internal_renderer_owner_clock_ns():0;
    if (scene == &s->preparationScene && s->writeFactory &&
        node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        (!node->textRuns || !node->textRuns[0]) && strlen(body) >= 8192u) {
        status = cjgui_win_poll_prepared_multiline_layout(s, nodeIndex, layoutKey, node,
            body, (FLOAT)bodyWidth, (FLOAT)nodeHeight, &bodyLayout);
        if (status == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) return status;
        if (status != CJGUI_INTERNAL_RENDERER_OK &&
            status != CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED) goto failed;
    }
    if (!bodyLayout)
        status = cjgui_win_create_styled_text_layout(s, node, body, (FLOAT)bodyWidth,
            (FLOAT)nodeHeight, &bodyLayout, &bodyMetrics);
    uint64_t layoutNs=s->traceEnabled?cjgui_internal_renderer_owner_clock_ns()-layoutAt:0;
    if (status != CJGUI_INTERNAL_RENDERER_OK) goto failed;
    cjgui_win_release_node_textures_only(node);
    if (node->textLayout) IDWriteTextLayout_Release(node->textLayout);
    if (node->labelTextLayout) IDWriteTextLayout_Release(node->labelTextLayout);
    node->textLayout = bodyLayout; node->labelTextLayout = labelLayout;
    node->textLogicalOffsetX = bodyOffset; node->textLogicalWidth = bodyWidth;
    node->labelLogicalWidth = labelWidth; node->textDpi = s->dpi;
    node->layoutLease = next_text_layout_lease(s); node->textLayoutInputKey = layoutKey;
    uint64_t rasterAt=s->traceEnabled?cjgui_internal_renderer_owner_clock_ns():0;
    status=cjgui_win_prepare_scene_node_raster(s, scene, nodeIndex, node);
    if (s->traceEnabled && node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        cjgui_win_trace(s,"layout_new",node->node.nodeId,strlen(body),layoutNs,
            cjgui_internal_renderer_owner_clock_ns()-rasterAt,
            cjgui_internal_renderer_owner_clock_ns()-prepareAt,status);
    return status;
failed:
    if (labelLayout) IDWriteTextLayout_Release(labelLayout);
    if (bodyLayout) IDWriteTextLayout_Release(bodyLayout);
    return status;
}

/* Build replacement raster coverage before changing the accepted viewport.
   Allocation/GPU refusal preserves the entire raw wheel and old pixels. */
static CjguiInternalRendererStatus replace_windows_multiline_viewport(
    CjguiWindowsRendererSession *s, uint32_t index, double offset, int wheel) {
    CjguiWindowsSceneNode *node = &s->acceptedScene.nodes[index];
    if (!isfinite(offset) || offset < 0.0 || !node->textLayout || !node->layoutLease ||
        node->textDpi != s->dpi || node->node.height <= 0 || s->graphicsRecoveryPending)
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    if (offset == node->multilineScrollY) return CJGUI_INTERNAL_RENDERER_OK;
    CjguiWindowsSceneNode next;
    CjguiInternalRendererStatus st = cjgui_win_clone_scene_node(&next, node);
    if (st != CJGUI_INTERNAL_RENDERER_OK) return st;
    next.hasGeometry = node->hasGeometry;
    next.multilineScrollY = offset;
    next.scrollRasterRequested = wheel != 0;
    HRESULT priorFailure = s->lastGraphicsFailure;
    s->lastGraphicsFailure = S_OK;
    st = cjgui_win_prepare_scene_node_raster(s, &s->acceptedScene, index, &next);
    if (st != CJGUI_INTERNAL_RENDERER_OK) {
        HRESULT freshHr = s->lastGraphicsFailure;
        if (freshHr == S_OK) s->lastGraphicsFailure = priorFailure;
        cjgui_win_release_scene_node(&next);
        if (cjgui_win_hresult_is_device_lost(freshHr) && !s->graphicsRecoveryPending) {
            s->graphicsRecoveryPending = 1u;
            if (s->rawWakeEvent) SetEvent(s->rawWakeEvent);
            return CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE;
        }
        return st;
    }
    s->lastGraphicsFailure = priorFailure;
    cjgui_win_release_scene_node(node);
    *node = next;
    node->scrollRasterRequested = 0u;
    s->multilineViewportEpochPending = 1u;
    s->multilineViewportPaintPending = 1u;
    /* A newly installed viewport can make progress after an earlier retry cap. */
    s->viewportPaintServiceTurns = 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_replace_windows_multiline_viewport(
    CjguiWindowsRendererSession *s, uint32_t index, double offset) {
    return replace_windows_multiline_viewport(s, index, offset, 0);
}

int cjgui_win_scroll_windows_multiline_viewport(CjguiWindowsRendererSession *s,
    uint32_t index, int delta, UINT wheelLines) {
    CjguiWindowsSceneNode *node = &s->acceptedScene.nodes[index];
    if (!node->textLayout || !node->layoutLease || node->textDpi != s->dpi ||
        node->node.height <= 0 || s->graphicsRecoveryPending) return 0;
    DWRITE_TEXT_METRICS metrics = {0};
    HRESULT hr = IDWriteTextLayout_GetMetrics(node->textLayout, &metrics);
    if (FAILED(hr) || !isfinite(metrics.height)) { s->lastGraphicsFailure = hr; return 0; }
    double lineHeight = metrics.lineCount ? (double)metrics.height / metrics.lineCount : node->node.fontSize * 1.25;
    double step = wheelLines == WHEEL_PAGESCROLL ? node->node.height : wheelLines * lineHeight;
    double previous = node->multilineScrollY;
    double offset = fmin(fmax(0.0, previous - (double)delta / WHEEL_DELTA * step),
        fmax(0.0, (double)metrics.height - node->node.height));
    uint64_t started = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
    uint64_t rasterCount = s->textRasterCount;
    CjguiInternalRendererStatus result = replace_windows_multiline_viewport(s, index, offset, 1);
    if (started && result == CJGUI_INTERNAL_RENDERER_OK)
        cjgui_win_trace(s, "viewport_work", s->acceptedScene.version, index,
            cjgui_internal_renderer_owner_clock_ns() - started, s->textRasterCount - rasterCount,
            (uint64_t)llround(previous * 1000.0), (uint64_t)llround(offset * 1000.0));
    return result == CJGUI_INTERNAL_RENDERER_OK;
}

/* A pending candidate may have copied the viewport before a selection reveal
   or a wheel was accepted. Reconcile at the original final raster boundary,
   only for the identical body, owner, layout and binding. */
void cjgui_win_preserve_accepted_multiline_viewport(CjguiWindowsRendererSession *s,
    CjguiWindowsSceneNode *candidate) {
    CjguiWindowsSceneNode *live = windows_accepted_multiline_match(s, candidate,
        candidate->textLayoutInputKey);
    if (!live || live->multilineScrollY == candidate->multilineScrollY) return;
    candidate->multilineScrollY = live->multilineScrollY;
    /* Pixels may have advanced since preparation cloned the old viewport.
       Keep the existing layout identity and recheck coverage at raster time. */
    if (live->layoutLease == candidate->layoutLease &&
        windows_node_text_color_matches(live, candidate))
        (void)adopt_old_text_layout(candidate, live);
}

static CjguiInternalRendererStatus validate_composable_node(
    const CjguiInternalRendererComposableNode *node, uint64_t version) {
    if (!node || !node->nodeId || node->projectionVersion != version ||
        node->nodeKind < CJGUI_INTERNAL_RENDERER_COMPOSABLE_VERTICAL ||
        node->nodeKind > CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
        node->width < 0 || node->height < 0 || node->width > 1000000 || node->height > 1000000 ||
        node->x < -1000000 || node->x > 1000000 || node->y < -1000000 || node->y > 1000000 ||
        node->clipWidth < 0 || node->clipHeight < 0 || node->clipConstraintCount > 4u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    const double scalars[] = {node->cornerRadius, node->clipCornerRadius, node->fontSize,
        node->fillRed, node->fillGreen, node->fillBlue, node->fillAlpha,
        node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha,
        node->textRed, node->textGreen, node->textBlue, node->textAlpha,
        node->shadowOffsetX, node->shadowOffsetY, node->shadowBlurRadius, node->shadowSpread,
        node->shadowRed, node->shadowGreen, node->shadowBlue, node->shadowAlpha,
        node->gradientStartX, node->gradientStartY, node->gradientEndX, node->gradientEndY,
        node->gradientStop0Position, node->gradientStop0Red, node->gradientStop0Green,
        node->gradientStop0Blue, node->gradientStop0Alpha, node->gradientStop1Position,
        node->gradientStop1Red, node->gradientStop1Green, node->gradientStop1Blue,
        node->gradientStop1Alpha, node->gradientStop2Position, node->gradientStop2Red,
        node->gradientStop2Green, node->gradientStop2Blue, node->gradientStop2Alpha,
        node->gradientStop3Position, node->gradientStop3Red, node->gradientStop3Green,
        node->gradientStop3Blue, node->gradientStop3Alpha, node->effectGroupOpacity};
    for (size_t i = 0; i < sizeof(scalars) / sizeof(scalars[0]); ++i)
        if (!isfinite(scalars[i])) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    const double colors[] = {node->fillRed, node->fillGreen, node->fillBlue, node->fillAlpha,
        node->borderRed, node->borderGreen, node->borderBlue, node->borderAlpha,
        node->textRed, node->textGreen, node->textBlue, node->textAlpha};
    for (size_t i = 0; i < sizeof(colors) / sizeof(colors[0]); ++i)
        if (colors[i] < 0.0 || colors[i] > 1.0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CJGUI_INTERNAL_RENDERER_OK;
}



CjguiWindowsTextRunDeclaration *cjgui_win_text_runs_by_id(CjguiWindowsRendererSession *s,
    uint64_t nodeId) {
    for (uint32_t i = 0; s && i < s->textRunDeclarationCount; ++i)
        if (s->textRunDeclarations[i].nodeId == nodeId) return &s->textRunDeclarations[i];
    return NULL;
}

static CjguiInternalRendererStatus scene_configure(CjguiWindowsRendererSession *s,
    uint64_t projectionVersion, uint32_t nodeCount) {
    if (!s || !projectionVersion || !nodeCount || nodeCount > CJGUI_WINDOWS_SCENE_NODE_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsScene next;
    memset(&next, 0, sizeof(next));
    next.nodes = (CjguiWindowsSceneNode *)calloc(nodeCount, sizeof(CjguiWindowsSceneNode));
    if (!next.nodes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    next.version = projectionVersion;
    next.count = nodeCount;
    next.configured = 1u;
    uint32_t copied = s->acceptedScene.count < nodeCount ? s->acceptedScene.count : nodeCount;
    for (uint32_t i = 0; i < copied; ++i) {
        CjguiInternalRendererStatus status = cjgui_win_clone_scene_node(&next.nodes[i], &s->acceptedScene.nodes[i]);
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            cjgui_win_release_scene(&next);
            return status;
        }
        next.nodes[i].node.projectionVersion = projectionVersion;
        next.nodes[i].candidateValueStaged = 0u;
        next.nodes[i].candidateRunsPending = 0u;
        next.nodes[i].candidateRetainedBindingValid = 1u;
        next.ownedBytes += next.nodes[i].ownedBytes;
    }
    cjgui_win_release_scene(&s->candidateScene);
    for (uint32_t i = 0u; i < s->textRunDeclarationCount; ++i)
        free(s->textRunDeclarations[i].encoded);
    s->textRunDeclarationCount = 0u;
    s->candidateScene = next;
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* ---- 通用有界场景准备（R7）----
   begin 冻结本票身份并从 accepted 克隆一份私有图；prepare 只复制声明、几何与
   八个字符串（独立字节额度、同票不重复、越界即具名拒绝）；advance 在同一个
   绝对 deadline 内推进不可抢占的排版/光栅单元，未完成即让出；promote 先重核
   来源，再把同一份已准备资源交给 configure 建立的候选，由既有 Present 发布
   accepted；cancel 把私有图转入有界退休队列并按单元真实回收。ready 不是画面
   提交，也不是输入授权。私有图及其字段全部只由 UI（泵）线程的命令体访问。 */

uint64_t cjgui_win_prep_clock_ns(void) {
    return cjgui_internal_renderer_owner_clock_ns();
}

static void windows_prep_log_ticket(const char *event, CjguiWindowsRendererSession *s,
    uint64_t a, uint64_t b, uint64_t ticket, uint64_t cancelNs, uint64_t retiredNs,
    uint64_t releasedNodes, uint64_t releasedBytes, uint64_t graphNodes, uint64_t graphBytes) {
    if (!getenv("PHAROS_WINDOWS_TEST_PROBE_FILE") || !s) return;
    fprintf(stderr,
        "CJGUI_WINDOWS_PREP event=%s clock_ns=%llu session=%llu prep=%llu a=%llu b=%llu "
        "active=%u ready=%u nodes=%u staged=%u prepared=%u cursors=%u units=%llu "
        "live=%llu retiring=%u retired_nodes=%llu retired_bytes=%llu "
        "deadline_hits=%llu stale=%llu budget_refusals=%llu cancels=%llu "
        "ticket=%llu cancel_ns=%llu retired_ns=%llu released_nodes=%llu released_bytes=%llu "
        "graph_nodes=%llu graph_bytes=%llu accounting_errors=%llu\n",
        event ? event : "?", (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
        (unsigned long long)s->token,
        (unsigned long long)s->preparationId, (unsigned long long)a, (unsigned long long)b,
        (unsigned)s->preparationActive, (unsigned)s->preparationReady,
        (unsigned)s->preparationNodeCount, (unsigned)s->preparationStagedCount,
        (unsigned)s->preparationPreparedCount, (unsigned)s->preparationCursor,
        (unsigned long long)s->preparationUnitCount,
        (unsigned long long)s->preparationLiveBytes, (unsigned)s->preparationRetiringCount,
        (unsigned long long)s->preparationRetiredNodeCount,
        (unsigned long long)s->preparationRetiredBytes,
        (unsigned long long)s->preparationDeadlineHits,
        (unsigned long long)s->preparationStaleCount,
        (unsigned long long)s->preparationBudgetRefusals,
        (unsigned long long)s->preparationCancelCount,
        (unsigned long long)ticket, (unsigned long long)cancelNs,
        (unsigned long long)retiredNs, (unsigned long long)releasedNodes,
        (unsigned long long)releasedBytes, (unsigned long long)graphNodes,
        (unsigned long long)graphBytes,
        (unsigned long long)s->preparationRetireAccountingErrors);
    fflush(stderr);
}

/* 具名证据行：只在探针环境变量存在时输出。反例按这些行判定“冻结副本、
   未 ready 拒提升、过期票、取消晚到、容量、batch deadline、退休责任”，
   不复制影子状态机。票身份取队首退休图；队列空时取最近一次退休/回收的票，
   因此取消之后仍然能回答“这张票回收完了没有”，而不是归零后的 active 票号。 */
void cjgui_win_prep_log(const char *event, CjguiWindowsRendererSession *s,
    uint64_t a, uint64_t b) {
    if (!s) return;
    if (s->preparationRetiringCount > 0u) {
        windows_prep_log_ticket(event, s, a, b,
            s->preparationRetiring[0].preparationId,
            s->preparationRetiring[0].cancelNs,
            s->preparationRetiring[0].retiredNs,
            s->preparationRetiring[0].releasedNodes,
            s->preparationRetiring[0].releasedBytes,
            s->preparationRetiring[0].nodeCount,
            s->preparationRetiring[0].ownedBytes);
        return;
    }
    windows_prep_log_ticket(event, s, a, b, s->preparationLastTicket,
        s->preparationLastCancelNs, s->preparationLastRetiredNs,
        s->preparationLastReleasedNodes, s->preparationLastReleasedBytes,
        s->preparationLastGraphNodes, s->preparationLastGraphBytes);
}

void cjgui_win_prep_release_scene_nodes(CjguiWindowsSceneNode *nodes, uint32_t count) {
    if (!nodes) return;
    for (uint32_t i = 0u; i < count; ++i) cjgui_win_release_scene_node(&nodes[i]);
    free(nodes);
}

void cjgui_win_prep_clear_active_fields(CjguiWindowsRendererSession *s) {
    s->preparationActive = 0u;
    s->preparationReady = 0u;
    s->preparationNodeCount = 0u;
    s->preparationStagedCount = 0u;
    s->preparationPreparedCount = 0u;
    s->preparationCursor = 0u;
    s->preparationOwnedBytes = 0u;
    s->preparationId = 0u;
    s->preparationProjectionVersion = 0u;
}

/* 一个声明单元的全部字符串；与 Mac 同口径，语义/绑定/行键也属于私有图。 */
static CjguiInternalRendererStatus windows_prep_copy_strings(CjguiWindowsSceneNode *out,
    const CjguiInternalRendererComposableNode *node, const char *label, const char *value,
    const char *semanticId, const char *bindingKey, const char *rowKey, const char *parentRowKey,
    const char *semanticLabel, const char *encodedRuns) {
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    uint64_t length = 0u;
#define CJGUI_WIN_PREP_COPY(field, input) \
    do { \
        out->field = cjgui_win_copy_valid_utf8((input), CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, \
            &length, &status); \
        if (!out->field || status != CJGUI_INTERNAL_RENDERER_OK) return status; \
        out->ownedBytes += length; \
    } while (0)
    CJGUI_WIN_PREP_COPY(label, label);
    CJGUI_WIN_PREP_COPY(value, value);
    CJGUI_WIN_PREP_COPY(semanticId, semanticId);
    CJGUI_WIN_PREP_COPY(bindingKey, bindingKey);
    CJGUI_WIN_PREP_COPY(rowKey, rowKey);
    CJGUI_WIN_PREP_COPY(parentRowKey, parentRowKey);
    CJGUI_WIN_PREP_COPY(semanticLabel, semanticLabel);
    CJGUI_WIN_PREP_COPY(textRuns, encodedRuns);
#undef CJGUI_WIN_PREP_COPY
    out->node = *node;
    out->geometry.nodeId = node->nodeId;
    out->geometry.clipCount = node->clipConstraintCount;
    out->hasNode = 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* 回收一个有界单元：从队首尾部释放同一下标的已准备节点与在途声明。
   返回 1 表示本单元确实回收了资源；队列为空返回 0。 */

/* Bounded diagnostic of the actual reclaim primitive. The executor may be
   the UI pump or, after join, the last dispatcher waiter; never infer its TID. */
static void windows_prep_retire_unit_observe(CjguiWindowsRendererSession *s,
    uint64_t ticket,uint64_t start,uint64_t nodes,uint64_t bytes,uint64_t complete) {
    if (!s->traceEnabled) return;
    uint64_t end=cjgui_win_prep_clock_ns(),index=s->traceCount;
    DWORD executing=GetCurrentThreadId();
    cjgui_win_trace(s,"prep_retire_unit",ticket,complete,end-start,
        CJGUI_INTERNAL_RENDERER_OK,executing,s->pumpThreadId);
    fprintf(stderr,"CJGUI_WINDOWS_RETIRE_UNIT pid=%lu session=%llu generation=%llu index=%llu ticket=%llu start_ns=%llu end_ns=%llu executing_tid=%lu ui_tid=%lu pump_running=%u released_nodes=%llu released_bytes=%llu graph_complete=%llu retiring=%u live=%llu accounting_errors=%llu\n",
        (unsigned long)GetCurrentProcessId(),(unsigned long long)s->token,(unsigned long long)s->sessionGeneration,
        (unsigned long long)index,(unsigned long long)ticket,
        (unsigned long long)start,(unsigned long long)end,(unsigned long)executing,
        (unsigned long)s->pumpThreadId,(unsigned)s->pumpThreadRunning,
        (unsigned long long)nodes,(unsigned long long)bytes,(unsigned long long)complete,
        s->preparationRetiringCount,(unsigned long long)s->preparationLiveBytes,
        (unsigned long long)s->preparationRetireAccountingErrors);
}

int cjgui_win_prep_retire_unit(CjguiWindowsRendererSession *s) {
    if (!s || s->preparationRetiringCount == 0u) return 0;
    uint64_t unitStarted=s->traceEnabled?cjgui_win_prep_clock_ns():0u;
    uint64_t unitTicket=s->preparationRetiring[0].preparationId;
    if (s->preparationRetiring[0].releaseCursor > 0u) {
        uint32_t cursor = s->preparationRetiring[0].releaseCursor - 1u;
        CjguiWindowsSceneNode *sceneNode = &s->preparationRetiring[0].scene.nodes[cursor];
        CjguiWindowsSceneNode *incoming = s->preparationRetiring[0].incoming
            ? &s->preparationRetiring[0].incoming[cursor] : NULL;
        uint64_t bytes = sceneNode->ownedBytes + (incoming ? incoming->ownedBytes : 0u);
        cjgui_win_release_scene_node(sceneNode);
        if (incoming) cjgui_win_release_scene_node(incoming);
        s->preparationRetiring[0].releaseCursor = cursor;
        s->preparationRetiring[0].releasedNodes += 1u;
        s->preparationRetiring[0].releasedBytes += bytes;
        if (bytes > s->preparationLiveBytes) {
            /* 记账本身就错了：不能靠夹到 0 掩盖，必须留下可数的误差。 */
            s->preparationLiveBytes = 0u;
            s->preparationRetireAccountingErrors += 1u;
        } else {
            s->preparationLiveBytes -= bytes;
        }
        s->preparationRetiredNodeCount += 1u;
        s->preparationRetiredBytes += bytes;
        windows_prep_retire_unit_observe(s,unitTicket,unitStarted,1u,bytes,0u);
        return 1;
    }
    /* 节点已全部释放：此时才交还数组与槽位——这才是这张票真实回收完成的时刻。
       部分 drain 不能冒充完成，所以 reclaim_complete 只在槽位归还时发一次。 */
    uint64_t ticket = s->preparationRetiring[0].preparationId;
    uint64_t cancelNs = s->preparationRetiring[0].cancelNs;
    uint64_t retiredNs = s->preparationRetiring[0].retiredNs;
    uint64_t graphNodes = s->preparationRetiring[0].nodeCount;
    uint64_t graphBytes = s->preparationRetiring[0].ownedBytes;
    uint64_t releasedNodes = s->preparationRetiring[0].releasedNodes;
    uint64_t releasedBytes = s->preparationRetiring[0].releasedBytes;
    free(s->preparationRetiring[0].scene.nodes);
    free(s->preparationRetiring[0].incoming);
    free(s->preparationRetiring[0].state);
    memset(&s->preparationRetiring[0], 0, sizeof(s->preparationRetiring[0]));
    for (uint32_t i = 1u; i < s->preparationRetiringCount; ++i)
        s->preparationRetiring[i - 1u] = s->preparationRetiring[i];
    if (s->preparationRetiringCount > 0u)
        memset(&s->preparationRetiring[s->preparationRetiringCount - 1u], 0,
            sizeof(s->preparationRetiring[0]));
    s->preparationRetiringCount -= 1u;
    s->preparationRetiredGraphCount += 1u;
    if (releasedNodes != graphNodes) s->preparationRetireAccountingErrors += 1u;
    s->preparationLiveBytes = 0u;
    for (uint32_t i = 0u; i < s->preparationRetiringCount; ++i)
        s->preparationLiveBytes += s->preparationRetiring[i].ownedBytes;
    if (s->preparationActive) s->preparationLiveBytes += s->preparationOwnedBytes;
    uint64_t reclaimNs = cjgui_win_prep_clock_ns();
    s->preparationLastTicket = ticket;
    s->preparationLastCancelNs = cancelNs;
    s->preparationLastRetiredNs = retiredNs;
    s->preparationLastReclaimNs = reclaimNs;
    s->preparationLastReleasedNodes = releasedNodes;
    s->preparationLastReleasedBytes = releasedBytes;
    s->preparationLastGraphNodes = graphNodes;
    s->preparationLastGraphBytes = graphBytes;
    windows_prep_log_ticket("reclaim_complete", s, graphNodes, graphBytes, ticket,
        cancelNs, retiredNs, releasedNodes, releasedBytes, graphNodes, graphBytes);
    windows_prep_retire_unit_observe(s,unitTicket,unitStarted,0u,0u,1u);
    return 1;
}

/* 退休回收：一次最多一个固定允许量（1ms）或 owner deadline，二者取早。
   返回“是否可以开始新的准备”：两个以上退休图未回收时不接受新票。 */
int cjgui_win_prep_drain(CjguiWindowsRendererSession *s, uint64_t ownerDeadline) {
    if (!s) return 0;
    uint64_t now = cjgui_win_prep_clock_ns();
    uint64_t limit = now + CJGUI_WINDOWS_RETIREMENT_ALLOWANCE_NS;
    if (ownerDeadline != 0u && ownerDeadline < limit) limit = ownerDeadline;
    uint32_t reclaimed = 0u;
    for (uint32_t unit = 0u; unit < 256u && s->preparationRetiringCount > 0u; ++unit) {
        if (cjgui_win_prep_clock_ns() >= limit) break;
        if (!cjgui_win_prep_retire_unit(s)) break;
        reclaimed += 1u;
    }
    if (reclaimed != 0u) {
        cjgui_win_prep_log("drain", s, reclaimed, s->preparationRetiringCount < 2u ? 1u : 0u);
        if (s->traceEnabled)
            cjgui_win_trace(s, "prep_drain", reclaimed, s->preparationLastTicket,
                cjgui_win_prep_clock_ns() - now, CJGUI_INTERNAL_RENDERER_OK,
                GetCurrentThreadId(), s->pumpThreadId);
    }
    return s->preparationRetiringCount < 2u;
}

/* 取消/关闭把活跃私有图转入退休队列；队列满时就地全部释放，绝不悬挂。
   enteredNs 是调用方进入本次操作的时刻（取消即为 cancel 进入时刻）。就地释放也算
   真实回收：那一分支原先既不计数也不发事件，会让“回收完成”只覆盖队列路径。 */
static void windows_prep_retire_active(CjguiWindowsRendererSession *s, uint64_t enteredNs) {
    if (!s || !s->preparationActive) return;
    uint64_t retiredNs = cjgui_win_prep_clock_ns();
    uint64_t ticket = s->preparationId;
    if (s->preparationRetiringCount >= CJGUI_WINDOWS_PREPARATION_GRAPH_CAPACITY) {
        uint64_t graphNodes = s->preparationNodeCount;
        uint64_t graphBytes = s->preparationOwnedBytes;
        cjgui_win_release_scene(&s->preparationScene);
        cjgui_win_prep_release_scene_nodes(s->preparationIncoming, s->preparationNodeCount);
        free(s->preparationState);
        s->preparationIncoming = NULL;
        s->preparationState = NULL;
        s->preparationRetiredNodeCount += graphNodes;
        s->preparationRetiredBytes += graphBytes;
        s->preparationRetiredGraphCount += 1u;
        s->preparationLastTicket = ticket;
        s->preparationLastCancelNs = enteredNs;
        s->preparationLastRetiredNs = retiredNs;
        s->preparationLastReclaimNs = cjgui_win_prep_clock_ns();
        s->preparationLastReleasedNodes = graphNodes;
        s->preparationLastReleasedBytes = graphBytes;
        s->preparationLastGraphNodes = graphNodes;
        s->preparationLastGraphBytes = graphBytes;
        windows_prep_log_ticket("retire", s, ticket, graphNodes, ticket, enteredNs, retiredNs,
            0u, 0u, graphNodes, graphBytes);
        windows_prep_log_ticket("reclaim_complete", s, graphNodes, graphBytes, ticket,
            enteredNs, retiredNs, graphNodes, graphBytes, graphNodes, graphBytes);
    } else {
        uint32_t slot = s->preparationRetiringCount++;
        s->preparationRetiring[slot].scene = s->preparationScene;
        s->preparationRetiring[slot].incoming = s->preparationIncoming;
        s->preparationRetiring[slot].state = s->preparationState;
        s->preparationRetiring[slot].nodeCount = s->preparationNodeCount;
        s->preparationRetiring[slot].releaseCursor = s->preparationNodeCount;
        s->preparationRetiring[slot].preparationId = s->preparationId;
        s->preparationRetiring[slot].ownedBytes = s->preparationOwnedBytes;
        s->preparationRetiring[slot].cancelNs = enteredNs;
        s->preparationRetiring[slot].retiredNs = retiredNs;
        s->preparationRetiring[slot].sessionGeneration = s->sessionGeneration;
        s->preparationRetiring[slot].deviceGeneration = s->deviceGeneration;
        memset(&s->preparationScene, 0, sizeof(s->preparationScene));
        s->preparationIncoming = NULL;
        s->preparationState = NULL;
        s->preparationLastTicket = ticket;
        s->preparationLastCancelNs = enteredNs;
        s->preparationLastRetiredNs = retiredNs;
        s->preparationLastReleasedNodes = 0u;
        s->preparationLastReleasedBytes = 0u;
        s->preparationLastGraphNodes = s->preparationRetiring[slot].nodeCount;
        s->preparationLastGraphBytes = s->preparationRetiring[slot].ownedBytes;
        windows_prep_log_ticket("retire", s, ticket, s->preparationRetiring[slot].nodeCount,
            ticket, enteredNs, retiredNs, 0u, 0u,
            s->preparationRetiring[slot].nodeCount, s->preparationRetiring[slot].ownedBytes);
    }
    free(s->preparationFrozenActiveBody);
    s->preparationFrozenActiveBody = NULL;
    cjgui_win_prep_clear_active_fields(s);
}

/* 冻结来源是否仍是本票的来源：任何输入/选择/绑定/几何/设备代/正文变化都拒旧。
   只读本会话已接受事实，不用后来镜像补旧票。 */
static int windows_prep_source_matches(CjguiWindowsRendererSession *s) {
    if (!s || !s->preparationActive) return 0;
    if (s->sessionGeneration != s->preparationFrozenSessionGeneration) return 0;
    if (s->deviceGeneration != s->preparationFrozenDeviceGeneration) return 0;
    if (s->deviceRecoveryCount != s->preparationFrozenDeviceRecoveryCount) return 0;
    if (s->resizeVersion != s->preparationFrozenResizeVersion) return 0;
    if ((uint64_t)s->dpi != s->preparationFrozenDpi) return 0;
    if (s->acceptedScene.configured) {
        if (s->acceptedScene.version != s->preparationFrozenAcceptedVersion) return 0;
    } else if (s->preparationFrozenAcceptedVersion != 0u) {
        return 0;
    }
    if (s->ownedTextSessionBindingEpoch != s->preparationFrozenBindingEpoch) return 0;
    if (s->focusedNodeId != s->preparationFrozenFocusedNodeId ||
        s->focusedResourceId != s->preparationFrozenFocusedResourceId ||
        s->focusedNodeKind != s->preparationFrozenFocusedNodeKind) return 0;
    if (s->selectionStart16 != s->preparationFrozenSelectionStart16 ||
        s->selectionEnd16 != s->preparationFrozenSelectionEnd16) return 0;
    if (s->pendingOwnedInputEventCount != s->preparationFrozenPendingOwnedInputs) return 0;
    if (s->sourceInstallPending != s->preparationFrozenSourceInstallPending) return 0;
    if (s->preparationFrozenActiveBody) {
        const char *live = s->proxyValueUtf8 ? (const char *)s->proxyValueUtf8 : "";
        if (strcmp(live, s->preparationFrozenActiveBody) != 0) return 0;
    }
    return 1;
}

static void windows_prep_freeze_identity(CjguiWindowsRendererSession *s, uint64_t baseSceneVersion) {
    s->preparationFrozenSessionGeneration = s->sessionGeneration;
    s->preparationFrozenDeviceGeneration = s->deviceGeneration;
    s->preparationFrozenDeviceRecoveryCount = s->deviceRecoveryCount;
    s->preparationFrozenResizeVersion = s->resizeVersion;
    s->preparationFrozenDpi = (uint64_t)s->dpi;
    s->preparationFrozenAcceptedVersion = s->acceptedScene.configured ? s->acceptedScene.version
        : baseSceneVersion;
    s->preparationFrozenBindingEpoch = s->ownedTextSessionBindingEpoch;
    s->preparationFrozenFocusedNodeId = s->focusedNodeId;
    s->preparationFrozenFocusedResourceId = s->focusedResourceId;
    s->preparationFrozenFocusedNodeKind = s->focusedNodeKind;
    s->preparationFrozenSelectionStart16 = s->selectionStart16;
    s->preparationFrozenSelectionEnd16 = s->selectionEnd16;
    s->preparationFrozenPendingOwnedInputs = s->pendingOwnedInputEventCount;
    s->preparationFrozenSourceInstallPending = s->sourceInstallPending;
    free(s->preparationFrozenActiveBody);
    s->preparationFrozenActiveBody = NULL;
    if (s->proxyValueUtf8) {
        CjguiInternalRendererStatus copyStatus = CJGUI_INTERNAL_RENDERER_OK;
        s->preparationFrozenActiveBody = cjgui_win_copy_valid_utf8((const char *)s->proxyValueUtf8,
            CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, NULL, &copyStatus);
    }
}

CjguiInternalRendererStatus cjgui_win_begin_composable_preparation_impl(
    uint64_t token, uint64_t preparationId, uint64_t baseSceneVersion,
    uint64_t projectionVersion, uint32_t nodeCount) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!preparationId || !projectionVersion || !nodeCount ||
        nodeCount > CJGUI_WINDOWS_SCENE_NODE_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (s->acceptedScene.configured && baseSceneVersion != s->acceptedScene.version) {
        cjgui_win_prep_log("begin_stale", s, baseSceneVersion, s->acceptedScene.version);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (s->preparationActive) {
        cjgui_win_prep_log("begin_refused", s, 1u, s->preparationId);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    /* 退休有界且保持记账：没有真实回收完的旧图不接受新私有图额度。 */
    if (!cjgui_win_prep_drain(s, 0u) ||
        s->preparationRetiringCount + 1u >= CJGUI_WINDOWS_PREPARATION_GRAPH_CAPACITY) {
        ++s->preparationBudgetRefusals;
        cjgui_win_prep_log("begin_refused", s, 2u, s->preparationRetiringCount);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    CjguiWindowsScene prepSceneLocal;
    memset(&prepSceneLocal, 0, sizeof(prepSceneLocal));
    prepSceneLocal.nodes = (CjguiWindowsSceneNode *)calloc(nodeCount, sizeof(CjguiWindowsSceneNode));
    if (!prepSceneLocal.nodes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    prepSceneLocal.version = projectionVersion;
    prepSceneLocal.count = nodeCount;
    prepSceneLocal.configured = 1u;
    CjguiWindowsSceneNode *incoming =
        (CjguiWindowsSceneNode *)calloc(nodeCount, sizeof(CjguiWindowsSceneNode));
    uint8_t *state = (uint8_t *)calloc(nodeCount, 1u);
    if (!incoming || !state) {
        free(prepSceneLocal.nodes); free(incoming); free(state);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint32_t copied = s->acceptedScene.count < nodeCount ? s->acceptedScene.count : nodeCount;
    for (uint32_t i = 0u; i < copied; ++i) {
        CjguiInternalRendererStatus status = cjgui_win_clone_scene_node(&prepSceneLocal.nodes[i], &s->acceptedScene.nodes[i]);
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            cjgui_win_release_scene(&prepSceneLocal);
            free(incoming); free(state);
            return status;
        }
        prepSceneLocal.nodes[i].node.projectionVersion = projectionVersion;
        prepSceneLocal.nodes[i].candidateValueStaged = 0u;
        prepSceneLocal.nodes[i].candidateRunsPending = 0u;
        prepSceneLocal.nodes[i].candidateRetainedBindingValid = 1u;
        prepSceneLocal.ownedBytes += prepSceneLocal.nodes[i].ownedBytes;
    }
    /* 冻结副本自身也吃这份私有额度：私有图总量有界，容量不足具名保旧。 */
    if (prepSceneLocal.ownedBytes > CJGUI_WINDOWS_PREPARATION_BYTE_CAPACITY) {
        uint64_t refusedBytes = prepSceneLocal.ownedBytes;
        cjgui_win_release_scene(&prepSceneLocal);
        free(incoming); free(state);
        ++s->preparationBudgetRefusals;
        cjgui_win_prep_log("begin_refused", s, 3u, refusedBytes);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    s->preparationScene = prepSceneLocal;
    s->preparationIncoming = incoming;
    s->preparationState = state;
    s->preparationId = preparationId;
    s->preparationProjectionVersion = projectionVersion;
    s->preparationNodeCount = nodeCount;
    s->preparationStagedCount = 0u;
    s->preparationPreparedCount = 0u;
    s->preparationCursor = 0u;
    s->preparationOwnedBytes = prepSceneLocal.ownedBytes;
    s->preparationReady = 0u;
    s->preparationActive = 1u;
    s->preparationLiveBytes += prepSceneLocal.ownedBytes;
    windows_prep_freeze_identity(s, baseSceneVersion);
    cjgui_win_prep_log("begin", s, prepSceneLocal.version, prepSceneLocal.ownedBytes);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static int windows_preparation_geometry_valid(const CjguiInternalRendererComposableNode *node,
    const CjguiInternalRendererComposableGeometry *geometry) {
    if (geometry->nodeId != node->nodeId || geometry->clipCount != node->clipConstraintCount ||
        geometry->reserved != 0u || geometry->clipCount > 4u)
        return 0;
    const double values[] = {geometry->translateX, geometry->translateY, geometry->clip0X,
        geometry->clip0Y, geometry->clip1X, geometry->clip1Y, geometry->clip2X, geometry->clip2Y,
        geometry->clip3X, geometry->clip3Y};
    for (size_t i = 0; i < sizeof(values) / sizeof(values[0]); ++i)
        if (!isfinite(values[i]) || values[i] < -1000000.0 || values[i] > 1000000.0)
            return 0;
    return 1;
}

int cjgui_win_reuse_prepared_node(CjguiWindowsRendererSession *s, uint32_t index,
    const CjguiInternalRendererComposableNode *node,
    const CjguiInternalRendererComposableGeometry *geometry) {
    CjguiWindowsSceneNode *entry = &s->preparationScene.nodes[index];
    const CjguiInternalRendererComposableNode *old = &entry->node;
    if (!entry->hasNode || old->nodeId != node->nodeId || old->nodeKind != node->nodeKind ||
        old->resourceId != node->resourceId || old->width != node->width || old->height != node->height ||
        old->fontFamily != node->fontFamily || old->fontSize != node->fontSize ||
        old->fontWeight != node->fontWeight || old->textRed != node->textRed ||
        old->textGreen != node->textGreen || old->textBlue != node->textBlue ||
        old->textAlpha != node->textAlpha ||
        validate_composable_node(node, s->preparationProjectionVersion) != CJGUI_INTERNAL_RENDERER_OK ||
        !windows_preparation_geometry_valid(node, geometry))
        return 0;
    if (cjgui_win_text_node_kind(node->nodeKind) && (!entry->textLayout || entry->textDpi != s->dpi))
        return 0;
    if (node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE &&
        (!entry->imageLease || !entry->imageLease->view)) return 0;
    entry->node = *node;
    entry->geometry = *geometry;
    entry->hasGeometry = 1u;
    entry->candidateValueStaged = 1u;
    s->preparationState[index] = 3u; /* retained declaration, new geometry */
    ++s->preparationStagedCount;
    return 1;
}

CjguiInternalRendererStatus cjgui_win_prepare_composable_node_impl(
    uint64_t token, uint64_t preparationId, uint32_t index,
    const CjguiInternalRendererComposableNode *node,
    const CjguiInternalRendererComposableGeometry *geometry,
    const char *label, const char *value, const char *semanticId,
    const char *bindingKey, const char *rowKey, const char *parentRowKey,
    const char *semanticLabel, const char *encodedRuns) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!s->preparationActive) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (s->preparationId != preparationId) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (s->preparationReady || index >= s->preparationNodeCount || !node || !geometry ||
        s->preparationState[index] != 0u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiInternalRendererStatus status = validate_composable_node(node, s->preparationProjectionVersion);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    if (!windows_preparation_geometry_valid(node, geometry))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    /* 图像候选不进私有准备：声明在本平台不明，退回具名完整声明回退。 */
    if (node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE)
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    CjguiWindowsSceneNode next;
    memset(&next, 0, sizeof(next));
    status = windows_prep_copy_strings(&next, node, label, value, semanticId, bindingKey,
        rowKey, parentRowKey, semanticLabel, encodedRuns);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        cjgui_win_release_scene_node(&next);
        return status;
    }
    next.geometry = *geometry;
    next.hasGeometry = 1u;
    next.candidateValueStaged = 1u;
    next.candidateRunsPending = 0u;
    /* run/正文配对与 UTF-8 校验先过，未通过不占私有额度。 */
    CjguiWindowsTextStyleRun *runs = NULL;
    uint32_t runCount = 0u;
    status = cjgui_win_parse_style_run_list(next.textRuns ? next.textRuns : "", next.value ? next.value : "",
        &runs, &runCount);
    free(runs);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        cjgui_win_release_scene_node(&next);
        return status;
    }
    if (next.ownedBytes > CJGUI_WINDOWS_PREPARATION_BYTE_CAPACITY ||
        s->preparationOwnedBytes > CJGUI_WINDOWS_PREPARATION_BYTE_CAPACITY - next.ownedBytes) {
        uint64_t refusedBytes = next.ownedBytes;
        cjgui_win_release_scene_node(&next);
        ++s->preparationBudgetRefusals;
        cjgui_win_prep_log("prepare_refused", s, index, refusedBytes);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    s->preparationIncoming[index] = next;
    cjgui_win_trace_small_display(s, "prepared", preparationId,
        s->preparationProjectionVersion, &s->preparationIncoming[index]);
    s->preparationState[index] = 1u;
    s->preparationOwnedBytes += next.ownedBytes;
    s->preparationLiveBytes += next.ownedBytes;
    s->preparationStagedCount += 1u;
    s->preparationCopiedCount += 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* 推进一个不可抢占的排版/光栅单元。旧代（begin 克隆来的 accepted 同下标）
   只作为同一布局来源的复用来源；本平台不从别的图/容器借纹理。 */
static CjguiInternalRendererStatus windows_prep_advance_unit(CjguiWindowsRendererSession *s) {
    if (s->preparationPreparedCount >= s->preparationNodeCount) {
        s->preparationReady = 1u;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    uint32_t index = s->preparationNodeCount;
    for (uint32_t i = s->preparationCursor; i < s->preparationNodeCount; ++i) {
        if (s->preparationState[i] == 2u) continue;
        /* 0 = 该笔声明尚未收到：让出，不在一次 advance 里轮询等待。 */
        if (s->preparationState[i] != 0u) index = i;
        break;
    }
    if (index >= s->preparationNodeCount) return CJGUI_INTERNAL_RENDERER_OK;
    if (s->preparationState[index] == 3u) {
        cjgui_win_preserve_accepted_multiline_viewport(s, &s->preparationScene.nodes[index]);
        CjguiInternalRendererStatus status = cjgui_win_prepare_scene_node_raster(
            s, &s->preparationScene, index, &s->preparationScene.nodes[index]);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        s->preparationState[index] = 2u;
        ++s->preparationPreparedCount;
        s->preparationCursor = index + 1u;
        ++s->preparationUnitCount;
        s->preparationReady = s->preparationPreparedCount == s->preparationNodeCount;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    CjguiWindowsSceneNode next = s->preparationIncoming[index];
    memset(&s->preparationIncoming[index], 0, sizeof(CjguiWindowsSceneNode));
    uint64_t incomingBytes = next.ownedBytes;
    uint64_t oldBytes = s->preparationScene.nodes[index].ownedBytes;
    next.hasGeometry = 1u;
    next.candidateValueStaged = 1u;
    next.candidateRunsPending = 0u;
    next.candidateRetainedBindingValid = 1u;
    CjguiInternalRendererStatus status =
        cjgui_win_prepare_scene_node_text(s, &s->preparationScene, index, &next);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        if (status == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING ||
            status == CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE) {
            /* 设备丢失/恢复中：本笔声明不消费，旧 accepted 继续服务，下一轮重试。 */
            s->preparationIncoming[index] = next;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        /* 本单元失败即整票失败（调用者会取消）；在途声明已释放，不重放同一票。 */
        cjgui_win_release_scene_node(&next);
        s->preparationState[index] = 0u;
        if (s->preparationStagedCount > 0u) s->preparationStagedCount -= 1u;
        if (incomingBytes > s->preparationOwnedBytes) s->preparationOwnedBytes = 0u;
        else s->preparationOwnedBytes -= incomingBytes;
        if (incomingBytes > s->preparationLiveBytes) s->preparationLiveBytes = 0u;
        else s->preparationLiveBytes -= incomingBytes;
        return status;
    }
    cjgui_win_release_scene_node(&s->preparationScene.nodes[index]);
    s->preparationScene.nodes[index] = next;
    s->preparationScene.ownedBytes = s->preparationScene.ownedBytes - oldBytes + incomingBytes;
    if (s->preparationOwnedBytes >= oldBytes) s->preparationOwnedBytes -= oldBytes;
    else s->preparationOwnedBytes = 0u;
    if (s->preparationLiveBytes >= oldBytes) s->preparationLiveBytes -= oldBytes;
    else s->preparationLiveBytes = 0u;
    s->preparationState[index] = 2u;
    s->preparationPreparedCount += 1u;
    s->preparationCursor = index + 1u;
    s->preparationUnitCount += 1u;
    if (s->preparationPreparedCount >= s->preparationNodeCount) s->preparationReady = 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* 一次 advance 调用里真正做完的准备批次。此前只有 prepare_refused 会留下事件，
   健康运行中"准备"这一步完全没有可归因的同步成本；这里让它与 begin/advance/
   promote/drain 分别计时，advance_yield 仍只表示"为什么提前返回"。 */
static void windows_prep_log_batch(CjguiWindowsRendererSession *s, uint32_t batchStart) {
    if (s->preparationPreparedCount == batchStart) return;
    cjgui_win_prep_log("prepare", s, s->preparationPreparedCount - batchStart,
        s->preparationLiveBytes);
}

CjguiInternalRendererStatus cjgui_win_advance_composable_preparation_impl(
    uint64_t token, uint64_t preparationId, uint64_t deadlineNs, uint32_t *outReady) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outReady) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outReady = 0u;
    if (!s->preparationActive) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (s->preparationId != preparationId) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!windows_prep_source_matches(s)) {
        ++s->preparationStaleCount;
        cjgui_win_prep_log("advance_stale", s, deadlineNs, 0u);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (s->preparationReady) {
        *outReady = 1u;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    /* 图形设备不可用时让出而不是假完成；旧 accepted 继续服务输入。 */
    if (s->graphicsRecoveryPending || !s->device || !s->context) {
        cjgui_win_prep_log("advance_yield", s, 1u, 0u);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    /* 同一绝对预算：deadline 为 0 的调用者保留原来的一个单元契约。 */
    const uint32_t unitLimit = deadlineNs ? CJGUI_WINDOWS_PREPARATION_UNIT_LIMIT : 1u;
    const uint32_t batchStart = s->preparationPreparedCount;
    for (uint32_t unit = 0u; unit < unitLimit; ++unit) {
        if (!windows_prep_source_matches(s)) {
            ++s->preparationStaleCount;
            cjgui_win_prep_log("advance_stale", s, deadlineNs, 1u);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        uint64_t now = cjgui_win_prep_clock_ns();
        if (deadlineNs != 0u &&
            (now >= deadlineNs || deadlineNs - now < CJGUI_WINDOWS_PREPARATION_DEADLINE_RESERVE_NS)) {
            ++s->preparationDeadlineHits;
            windows_prep_log_batch(s, batchStart);
            cjgui_win_prep_log("advance_yield", s, 2u, deadlineNs);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        uint32_t preparedBefore = s->preparationPreparedCount;
        uint64_t unitStartedNs = s->traceEnabled ? cjgui_win_prep_clock_ns() : 0u;
        CjguiInternalRendererStatus status = windows_prep_advance_unit(s);
        if (s->traceEnabled)
            cjgui_win_trace(s, "prep_work", s->preparationPreparedCount - preparedBefore,
                preparationId, cjgui_win_prep_clock_ns() - unitStartedNs,
                status, GetCurrentThreadId(), s->pumpThreadId);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        *outReady = s->preparationReady ? 1u : 0u;
        if (*outReady) {
            windows_prep_log_batch(s, batchStart);
            cjgui_win_prep_log("ready", s, s->preparationUnitCount, s->preparationLiveBytes);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        /* 声明尚未收齐或本单元没有推进：立刻让出。 */
        if (s->preparationPreparedCount == preparedBefore) {
            windows_prep_log_batch(s, batchStart);
            cjgui_win_prep_log("advance_yield", s, 3u, preparedBefore);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
    }
    windows_prep_log_batch(s, batchStart);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_promote_composable_preparation_impl(
    uint64_t token, uint64_t preparationId) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!s->preparationActive || s->preparationId != preparationId ||
        !s->preparationReady ||
        s->preparationPreparedCount != s->preparationNodeCount ||
        !s->candidateScene.configured ||
        s->candidateScene.version != s->preparationProjectionVersion ||
        s->candidateScene.count != s->preparationNodeCount) {
        cjgui_win_prep_log("promote_refused", s, s->preparationReady ? 1u : 0u,
            s->candidateScene.configured ? s->candidateScene.version : 0u);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    /* 最后一笔输入可能在本票最后单元之后到达：来源不再匹配就不发布。 */
    if (!windows_prep_source_matches(s)) {
        ++s->preparationStaleCount;
        cjgui_win_prep_log("promote_stale", s, preparationId, 0u);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    /* 同一份已准备资源转交候选：不重排、不重栅格化。 */
    for (uint32_t i = 0u; i < s->preparationNodeCount; ++i) {
        CjguiWindowsSceneNode *target = &s->candidateScene.nodes[i];
        CjguiWindowsSceneNode *source = &s->preparationScene.nodes[i];
        if (s->preparationState[i] != 2u || !source->hasNode || !source->hasGeometry)
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        uint64_t oldBytes = target->ownedBytes;
        cjgui_win_release_scene_node(target);
        *target = *source;
        memset(source, 0, sizeof(*source));
        s->candidateScene.ownedBytes = s->candidateScene.ownedBytes - oldBytes + target->ownedBytes;
        target->candidateValueStaged = 1u;
        target->candidateRunsPending = 0u;
        target->candidateRetainedBindingValid = 1u;
        if (target->ownedBytes <= s->preparationLiveBytes) {
            s->preparationLiveBytes -= target->ownedBytes;
        } else {
            s->preparationLiveBytes = 0u;
        }
    }
    s->candidateScene.inputObservation = s->preparationScene.inputObservation;
    s->displayTracePreparationId = preparationId;
    cjgui_win_release_scene(&s->preparationScene);
    cjgui_win_prep_release_scene_nodes(s->preparationIncoming, s->preparationNodeCount);
    free(s->preparationState);
    free(s->preparationFrozenActiveBody);
    s->preparationIncoming = NULL;
    s->preparationState = NULL;
    s->preparationFrozenActiveBody = NULL;
    /* 活跃图字节全部转交给候选；存活记账只余退休图。 */
    uint64_t retiredLive = 0u;
    for (uint32_t i = 0u; i < s->preparationRetiringCount; ++i)
        retiredLive += s->preparationRetiring[i].ownedBytes;
    s->preparationLiveBytes = retiredLive;
    cjgui_win_prep_clear_active_fields(s);
    cjgui_win_prep_log("promote", s, s->candidateScene.count, s->candidateScene.ownedBytes);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_cancel_composable_preparation_impl(
    uint64_t token, uint64_t preparationId) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!s->preparationActive) return CJGUI_INTERNAL_RENDERER_OK;
    if (s->preparationId != preparationId) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ++s->preparationCancelCount;
    uint64_t liveBefore = s->preparationLiveBytes;
    /* 取消只做“逻辑退休”：私有图转入退休队列、槽位与字节保持记账。真实回收由
       drain/下一次 begin 的有界允许量推进（与共同 Mac 同责任划分），所以取消始终
       有界响应，而“回收完成”只能由真实释放证明，不能在这里假称。
       cancel 进入时刻与票身份写进退休记录：active 票号从这里开始就是 0，之后
       任何一行都只能按 ticket= 追这张票，不能拿归零后的 active 算回收。 */
    uint64_t cancelEnteredNs = cjgui_win_prep_clock_ns();
    windows_prep_retire_active(s, cancelEnteredNs);
    windows_prep_log_ticket("cancel", s, liveBefore, s->preparationLiveBytes,
        s->preparationLastTicket, cancelEnteredNs, s->preparationLastRetiredNs,
        s->preparationLastReleasedNodes, s->preparationLastReleasedBytes,
        s->preparationLastGraphNodes, s->preparationLastGraphBytes);
    if (s->traceEnabled)
        cjgui_win_trace(s, "prep_cancel", preparationId, 0u,
            cjgui_win_prep_clock_ns() - cancelEnteredNs, CJGUI_INTERNAL_RENDERER_OK,
            GetCurrentThreadId(), s->pumpThreadId);
    return CJGUI_INTERNAL_RENDERER_OK;
}


CjguiInternalRendererStatus cjgui_win_configure_composable_scene_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t nodeCount) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    CjguiInternalRendererStatus configured = scene_configure(s, projectionVersion, nodeCount);
    if (configured == CJGUI_INTERNAL_RENDERER_OK) s->displayTracePreparationId = 0u;
    return configured;
}

CjguiInternalRendererStatus cjgui_win_discard_composable_scene_candidate_impl(
    uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    cjgui_win_release_scene(&s->candidateScene);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_WIN_WHITEBOX_LOCAL CjguiInternalRendererStatus cjgui_win_set_scene_geometry(CjguiWindowsRendererSession *s,
    uint64_t projectionVersion, uint32_t index,
    const CjguiInternalRendererComposableGeometry *geometry) {
    if (!s || !geometry || !s->candidateScene.configured ||
        projectionVersion != s->candidateScene.version || index >= s->candidateScene.count)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiWindowsSceneNode *target = &s->candidateScene.nodes[index];
    if (!target->hasNode || target->node.nodeId != geometry->nodeId ||
        target->hasGeometry || geometry->clipCount != target->node.clipConstraintCount ||
        geometry->clipCount > 4u || geometry->reserved != 0u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    const double values[] = {geometry->translateX, geometry->translateY,
        geometry->clip0X, geometry->clip0Y, geometry->clip1X, geometry->clip1Y,
        geometry->clip2X, geometry->clip2Y, geometry->clip3X, geometry->clip3Y};
    for (size_t i = 0; i < sizeof(values) / sizeof(values[0]); ++i)
        if (!isfinite(values[i]) || values[i] < -1000000.0 || values[i] > 1000000.0)
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    target->geometry = *geometry;
    target->hasGeometry = 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_set_composable_scene_geometry_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t nodeIndex,
    const CjguiInternalRendererComposableGeometry *geometry) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    return cjgui_win_set_scene_geometry(s, projectionVersion, nodeIndex, geometry);
}


void cjgui_win_release_image_resource(CjguiWindowsImageResource *r) {
    free(r->path); free(r->identifier); cjgui_win_release_text_texture_lease(&r->lease);
    memset(r, 0, sizeof(*r));
}

CjguiWindowsImageResource *cjgui_win_find_image_resource(CjguiWindowsRendererSession *s,
    const char *path, const char *identifier, uint64_t version) {
    if (!path || !identifier) return NULL;
    for (uint32_t i=0; i<CJGUI_WINDOWS_IMAGE_CACHE_CAPACITY; ++i) {
        CjguiWindowsImageResource *r=&s->images[i];
        if (r->lease && r->version==version && !strcmp(r->path,path) && !strcmp(r->identifier,identifier))
            return r;
    }
    return NULL;
}

CjguiInternalRendererStatus cjgui_win_create_image_gpu(CjguiWindowsRendererSession *s,
    CjguiWindowsTextTextureLease *lease) {
    D3D11_TEXTURE2D_DESC d; memset(&d,0,sizeof(d));
    d.Width=lease->imageWidth; d.Height=lease->imageHeight;
    d.MipLevels=1; d.ArraySize=1; d.Format=DXGI_FORMAT_R8G8B8A8_UNORM;
    d.SampleDesc.Count=1; d.Usage=D3D11_USAGE_IMMUTABLE; d.BindFlags=D3D11_BIND_SHADER_RESOURCE;
    D3D11_SUBRESOURCE_DATA data={lease->imagePixels,d.Width*4u,0};
    HRESULT hr=ID3D11Device_CreateTexture2D(s->device,&d,&data,&lease->texture);
    if (SUCCEEDED(hr)) hr=ID3D11Device_CreateShaderResourceView(s->device,
        (ID3D11Resource*)lease->texture,NULL,&lease->view);
    if (FAILED(hr)) {
        if (lease->view) ID3D11ShaderResourceView_Release(lease->view);
        if (lease->texture) ID3D11Texture2D_Release(lease->texture);
        lease->view=NULL; lease->texture=NULL; s->lastGraphicsFailure=hr;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_prepare_image(CjguiWindowsRendererSession *s,
    const char *path,const char *identifier,uint64_t version,const uint8_t *encoded,uint32_t length,
    CjguiWindowsImageResource **out) {
    *out=NULL;
    if (s->graphicsRecoveryPending || !s->device || !s->context) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    CjguiWindowsImageResource *cached=cjgui_win_find_image_resource(s,path,identifier,version);
    if (cached) {
        if (encoded && (length!=cached->lease->imageEncodedLength ||
            memcmp(encoded,cached->lease->imageEncoded,length)!=0)) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        cached->access=++s->imageAccess; *out=cached; return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (!path || !identifier || strnlen(path,32768u)>=32768u || strnlen(identifier,32768u)>=32768u)
        return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    uint8_t *fileBytes=NULL;
    if (!encoded) {
        int units=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,NULL,0);
        if (units<=0) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
        WCHAR *wide=(WCHAR*)malloc((size_t)units*sizeof(WCHAR));
        if (!wide) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,wide,units);
        HANDLE file=CreateFileW(wide,GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,
            NULL,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,NULL); free(wide);
        if (file==INVALID_HANDLE_VALUE) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        LARGE_INTEGER size; DWORD read=0;
        if (!GetFileSizeEx(file,&size) || size.QuadPart<=0 || size.QuadPart>CJGUI_WINDOWS_IMAGE_ENCODED_CAPACITY) {
            CloseHandle(file); return CJGUI_INTERNAL_RENDERER_PNG_PAYLOAD_TOO_LARGE;
        }
        length=(uint32_t)size.QuadPart; fileBytes=(uint8_t*)malloc(length);
        if (!fileBytes) { CloseHandle(file); return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
        int ok=ReadFile(file,fileBytes,length,&read,NULL) && read==length;
        CloseHandle(file);
        if (!ok) { free(fileBytes); return CJGUI_INTERNAL_RENDERER_PNG_INVALID; }
        encoded=fileBytes;
    }
    uint32_t width=0,height=0; uint64_t bytes=0;
    int decoded=cjgui_windows_wic_decode_png_rgba8(encoded,length,CJGUI_WINDOWS_IMAGE_ENCODED_CAPACITY,
        4096,4096,CJGUI_WINDOWS_IMAGE_DECODED_CAPACITY,NULL,0,&width,&height,&bytes);
    if (decoded!=CJGUI_WINDOWS_WIC_OUTPUT_TOO_SMALL) {
        free(fileBytes);
        return decoded==CJGUI_WINDOWS_WIC_DIMENSION_EXCEEDED ? CJGUI_INTERNAL_RENDERER_PNG_DIMENSION_EXCEEDED :
            decoded==CJGUI_WINDOWS_WIC_BUDGET_EXCEEDED ? CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED :
            CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    }
    bytes=(uint64_t)width*height*4u;
    /* Admit CPU+GPU storage before allocating; no eviction of live scenes or flights. */
    uint64_t storageBytes=bytes+(uint64_t)length;
    if (s->imageCpuBytesInUse>CJGUI_WINDOWS_IMAGE_SESSION_CAPACITY || s->imageGpuBytesInUse>CJGUI_WINDOWS_IMAGE_SESSION_CAPACITY ||
        storageBytes>CJGUI_WINDOWS_IMAGE_SESSION_CAPACITY-s->imageCpuBytesInUse ||
        bytes>CJGUI_WINDOWS_IMAGE_SESSION_CAPACITY-s->imageGpuBytesInUse) {
        free(fileBytes); return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED;
    }
    CjguiWindowsImageResource *slot=NULL;
    for (uint32_t i=0;i<CJGUI_WINDOWS_IMAGE_CACHE_CAPACITY;++i) {
        CjguiWindowsImageResource *r=&s->images[i];
        if (!r->lease) { slot=r; break; }
        if (r->lease->refs==1 && (!slot || r->access<slot->access)) slot=r;
    }
    if (!slot) { free(fileBytes); return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED; }
    CjguiWindowsTextTextureLease *lease=(CjguiWindowsTextTextureLease*)calloc(1,sizeof(*lease));
    char *copyPath=_strdup(path),*copyId=_strdup(identifier);
    uint8_t *pixels=(uint8_t*)malloc((size_t)bytes),*encodedCopy=(uint8_t*)malloc(length);
    if (!lease || !copyPath || !copyId || !pixels || !encodedCopy) {
        free(lease);free(copyPath);free(copyId);free(pixels);free(encodedCopy);free(fileBytes);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    memcpy(encodedCopy,encoded,length);
    decoded=cjgui_windows_wic_decode_png_rgba8(encoded,length,CJGUI_WINDOWS_IMAGE_ENCODED_CAPACITY,
        4096,4096,CJGUI_WINDOWS_IMAGE_DECODED_CAPACITY,pixels,bytes,&width,&height,&bytes);
    free(fileBytes);
    if (decoded!=CJGUI_WINDOWS_WIC_OK) {
        free(lease);free(copyPath);free(copyId);free(pixels);free(encodedCopy);return CJGUI_INTERNAL_RENDERER_PNG_DECODE_FAILED;
    }
    lease->refs=1;lease->bytes=bytes;lease->imagePixels=pixels;
    lease->imageWidth=width;lease->imageHeight=height;lease->imageEncoded=encodedCopy;
    lease->imageEncodedLength=length;lease->imageStorageBytes=storageBytes;
    CjguiInternalRendererStatus status=cjgui_win_create_image_gpu(s,lease);
    if (status!=CJGUI_INTERNAL_RENDERER_OK) {
        free(lease);free(copyPath);free(copyId);free(pixels);free(encodedCopy);return status;
    }
    lease->sessionBytesInUse=&s->imageGpuBytesInUse;lease->sessionCountInUse=&s->imageCountInUse;
    lease->imageCpuBytesInUse=&s->imageCpuBytesInUse;
    s->imageGpuBytesInUse+=bytes;s->imageCpuBytesInUse+=storageBytes;++s->imageCountInUse;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    InterlockedExchangeAdd64(&cjgui_win_g_contractLiveTextTextureBytes,(LONG64)bytes);
    InterlockedIncrement(&cjgui_win_g_contractLiveTextTextureResources);
#endif
    cjgui_win_release_image_resource(slot);
    slot->path=copyPath;slot->identifier=copyId;slot->version=version;
    slot->access=++s->imageAccess;slot->lease=lease;*out=slot;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_set_composable_scene_node_impl(
    uint64_t token, uint32_t nodeIndex, const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!s->candidateScene.configured || nodeIndex >= s->candidateScene.count)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiInternalRendererStatus status = validate_composable_node(node, s->candidateScene.version);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        if (getenv("PHAROS_WINDOWS_TEST_PROBE_FILE"))
            fprintf(stderr,"CJGUI_WINDOWS_NODE_VALIDATE_FAIL node=%llu kind=%u version=%llu target=%llu xywh=%lld,%lld,%lld,%lld clips=%u\n",
                (unsigned long long)node->nodeId,node->nodeKind,(unsigned long long)node->projectionVersion,
                (unsigned long long)s->candidateScene.version,(long long)node->x,(long long)node->y,
                (long long)node->width,(long long)node->height,node->clipConstraintCount);
        return status;
    }
    CjguiWindowsSceneNode next;
    memset(&next, 0, sizeof(next));
    CjguiWindowsTextRunDeclaration *declaration = cjgui_win_text_runs_by_id(s, node->nodeId);
    uint64_t copiedAt=s->traceEnabled?cjgui_internal_renderer_owner_clock_ns():0;
    status = copy_node_strings(&next, node, label, value, imageResourcePath,
        imageResourceId, declaration ? declaration->encoded : "");
    if (s->traceEnabled && value && strlen(value)>8192u)
        cjgui_win_trace(s,"copy",node->nodeId,strlen(value),
            cjgui_internal_renderer_owner_clock_ns()-copiedAt,nodeIndex,s->candidateScene.count,status);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        cjgui_win_release_scene_node(&next);
        return status;
    }
    if (next.ownedBytes > CJGUI_WINDOWS_TEXT_BYTE_CAPACITY -
        (s->candidateScene.ownedBytes - s->candidateScene.nodes[nodeIndex].ownedBytes)) {
        cjgui_win_release_scene_node(&next);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    CjguiWindowsSceneNode *viewportOwner = cjgui_win_scene_node_by_id(&s->acceptedScene, node->nodeId);
    if (node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT && viewportOwner &&
        viewportOwner->node.nodeKind == node->nodeKind && viewportOwner->node.resourceId == node->resourceId)
        next.multilineScrollY = viewportOwner->multilineScrollY;
    if (node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) {
        CjguiWindowsImageResource *image=NULL;
        status=cjgui_win_prepare_image(s,imageResourcePath,imageResourceId,imageResourceVersion,NULL,0,&image);
        if (status==CJGUI_INTERNAL_RENDERER_OK && cjgui_win_retain_text_texture_lease(image->lease)) {
            next.imageLease=image->lease; next.imageResourceVersion=imageResourceVersion;
        } else if (status==CJGUI_INTERNAL_RENDERER_OK) status=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    } else status = cjgui_win_prepare_scene_node_text(s, &s->candidateScene, nodeIndex, &next);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        if (getenv("PHAROS_WINDOWS_TEST_PROBE_FILE"))
            fprintf(stderr,"CJGUI_WINDOWS_NODE_PREPARE_FAIL node=%llu kind=%u size=%lldx%lld font=%.2f dpi=%u body=%llu status=%d hr=%08lx\n",
                (unsigned long long)node->nodeId,node->nodeKind,(long long)node->width,(long long)node->height,
                node->fontSize,s->dpi,(unsigned long long)strlen(value?value:""),status,(unsigned long)s->lastGraphicsFailure);
        cjgui_win_release_scene_node(&next);
        return status;
    }
    uint64_t oldOwnedBytes = s->candidateScene.nodes[nodeIndex].ownedBytes;
    cjgui_win_release_scene_node(&s->candidateScene.nodes[nodeIndex]);
    s->candidateScene.ownedBytes -= oldOwnedBytes;
    next.candidateValueStaged = 1u;
    next.candidateRunsPending = 0u;
    s->candidateScene.nodes[nodeIndex] = next;
    cjgui_win_trace_small_display(s, "staged", 0u, s->candidateScene.version,
        &s->candidateScene.nodes[nodeIndex]);
    s->candidateScene.ownedBytes += next.ownedBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_set_composable_scene_node_bytes_impl(
    uint64_t token, uint32_t nodeIndex, const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion,
    const uint8_t *bytes, uint32_t length) {
    CjguiWindowsRendererSession *s=cjgui_win_find_session(token);
    if (cjgui_win_require_session(s)!=CJGUI_INTERNAL_RENDERER_OK) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!node || node->nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE || !bytes || !length)
        return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    CjguiWindowsImageResource *image=NULL;
    CjguiInternalRendererStatus status=cjgui_win_prepare_image(s,imageResourcePath,imageResourceId,imageResourceVersion,bytes,length,&image);
    if (status!=CJGUI_INTERNAL_RENDERER_OK) return status;
    return cjgui_win_set_composable_scene_node_impl(token,nodeIndex,node,label,value,imageResourcePath,imageResourceId,imageResourceVersion);
}

CjguiInternalRendererStatus cjgui_win_set_composable_node_semantic_identity_impl(
    uint64_t token, uint32_t nodeIndex, const char *semanticId) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!s->candidateScene.configured || nodeIndex >= s->candidateScene.count ||
        !s->candidateScene.nodes[nodeIndex].hasNode) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    uint64_t length = 0u;
    char *copy = cjgui_win_copy_valid_utf8(semanticId, CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, &length, &status);
    if (!copy || status != CJGUI_INTERNAL_RENDERER_OK) return status;
    CjguiWindowsSceneNode *target = &s->candidateScene.nodes[nodeIndex];
    CjguiWindowsSceneNode *oldViewport = cjgui_win_scene_node_by_id(&s->acceptedScene, target->node.nodeId);
    if (!oldViewport || strcmp(oldViewport->semanticId ? oldViewport->semanticId : "", copy) != 0)
        target->multilineScrollY = 0.0;
    if (length > CJGUI_WINDOWS_TEXT_BYTE_CAPACITY -
        (s->candidateScene.ownedBytes - strlen(target->semanticId ? target->semanticId : ""))) {
        free(copy);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    s->candidateScene.ownedBytes -= strlen(target->semanticId ? target->semanticId : "");
    target->ownedBytes -= strlen(target->semanticId ? target->semanticId : "");
    if (strcmp(target->semanticId ? target->semanticId : "", copy) != 0)
        target->candidateRetainedBindingValid = 0u;
    free(target->semanticId);
    target->semanticId = copy;
    target->ownedBytes += length;
    s->candidateScene.ownedBytes += length;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_set_composable_node_semantic_metadata_impl(
    uint64_t token, uint32_t nodeIndex, const char *bindingKey, const char *rowKey,
    const char *parentRowKey, const char *semanticLabel) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!s->candidateScene.configured || nodeIndex >= s->candidateScene.count ||
        !s->candidateScene.nodes[nodeIndex].hasNode) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    const char *inputs[4] = {bindingKey, rowKey, parentRowKey, semanticLabel};
    char **fields[4] = {&s->candidateScene.nodes[nodeIndex].bindingKey,
        &s->candidateScene.nodes[nodeIndex].rowKey,
        &s->candidateScene.nodes[nodeIndex].parentRowKey,
        &s->candidateScene.nodes[nodeIndex].semanticLabel};
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    char *copies[4] = {NULL, NULL, NULL, NULL};
    uint64_t lengths[4] = {0u, 0u, 0u, 0u};
    for (size_t i = 0; i < 4u; ++i) {
        copies[i] = cjgui_win_copy_valid_utf8(inputs[i], CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY,
            &lengths[i], &status);
        if (!copies[i] || status != CJGUI_INTERNAL_RENDERER_OK) {
            for (size_t j = 0; j < 4u; ++j) free(copies[j]);
            return status;
        }
    }
    CjguiWindowsSceneNode *target = &s->candidateScene.nodes[nodeIndex];
    uint64_t oldBytes = 0u, newBytes = 0u;
    for (size_t i = 0; i < 4u; ++i) {
        oldBytes += strlen(*fields[i] ? *fields[i] : "");
        newBytes += lengths[i];
    }
    if (newBytes > oldBytes && newBytes - oldBytes >
        CJGUI_WINDOWS_TEXT_BYTE_CAPACITY - (s->candidateScene.ownedBytes - oldBytes)) {
        for (size_t i = 0; i < 4u; ++i) free(copies[i]);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    CjguiWindowsSceneNode *oldViewport = cjgui_win_scene_node_by_id(&s->acceptedScene, target->node.nodeId);
    if (!oldViewport || strcmp(oldViewport->bindingKey ? oldViewport->bindingKey : "", copies[0]) != 0)
        target->multilineScrollY = 0.0;
    /* bindingKey encodes the shared window's full operation/field identity.
       Display label and hierarchy metadata do not change body ownership. */
    if (strcmp(target->bindingKey ? target->bindingKey : "", copies[0]) != 0)
        target->candidateRetainedBindingValid = 0u;
    for (size_t i = 0; i < 4u; ++i) { free(*fields[i]); *fields[i] = copies[i]; }
    target->ownedBytes = target->ownedBytes - oldBytes + newBytes;
    s->candidateScene.ownedBytes = s->candidateScene.ownedBytes - oldBytes + newBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_set_composable_text_runs_impl(
    uint64_t token, uint64_t nodeId, const char *encoded) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    uint64_t length = 0u;
    char *copy = cjgui_win_copy_valid_utf8(encoded, CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, &length, &status);
    if (!copy || status != CJGUI_INTERNAL_RENDERER_OK) return status;
    CjguiWindowsTextRunDeclaration *entry = cjgui_win_text_runs_by_id(s, nodeId);
    CjguiWindowsSceneNode *candidate = cjgui_win_scene_node_by_id(&s->candidateScene, nodeId);
    CjguiWindowsTextStyleRun *validatedRuns = NULL;
    uint32_t validatedCount = 0u;
    int candidateReady = candidate && candidate->candidateValueStaged;
    status = cjgui_win_parse_style_run_list(copy, candidateReady ? candidate->value : NULL,
        &validatedRuns, &validatedCount);
    free(validatedRuns);
    if (status != CJGUI_INTERNAL_RENDERER_OK) { free(copy); return status; }
    char *candidateCopy = NULL;
    CjguiWindowsSceneNode next;
    memset(&next, 0, sizeof(next));
    uint32_t candidateIndex = 0u;
    uint64_t old = 0u;
    if (candidateReady) {
        candidateIndex = (uint32_t)(candidate - s->candidateScene.nodes);
        old = strlen(candidate->textRuns ? candidate->textRuns : "");
        if (length > old && length - old >
            CJGUI_WINDOWS_TEXT_BYTE_CAPACITY - (s->candidateScene.ownedBytes - old)) {
            free(copy);
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        }
        candidateCopy = cjgui_win_copy_valid_utf8(copy, CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, NULL, &status);
        if (!candidateCopy || status != CJGUI_INTERNAL_RENDERER_OK) { free(copy); return status; }
        status = cjgui_win_clone_scene_node(&next, candidate);
        if (status != CJGUI_INTERNAL_RENDERER_OK) { free(copy); free(candidateCopy); return status; }
        free(next.textRuns);
        next.textRuns = candidateCopy;
        candidateCopy = NULL;
        next.ownedBytes = next.ownedBytes - old + length;
        next.candidateValueStaged = 1u;
        next.candidateRunsPending = 0u;
        next.hasGeometry = candidate->hasGeometry;
        status = cjgui_win_prepare_scene_node_text(s, &s->candidateScene, candidateIndex, &next);
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            cjgui_win_release_scene_node(&next);
            free(copy);
            return status;
        }
    }
    if (!entry && s->textRunDeclarationCount >= CJGUI_WINDOWS_SCENE_NODE_CAPACITY) {
        free(copy); free(candidateCopy); cjgui_win_release_scene_node(&next);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    if (candidateReady) {
        uint64_t oldOwnedBytes = candidate->ownedBytes;
        cjgui_win_release_scene_node(candidate);
        s->candidateScene.nodes[candidateIndex] = next;
        s->candidateScene.ownedBytes = s->candidateScene.ownedBytes - oldOwnedBytes + next.ownedBytes;
    }
    if (!entry) {
        entry = &s->textRunDeclarations[s->textRunDeclarationCount++];
        entry->nodeId = nodeId;
        entry->encoded = NULL;
    }
    free(entry->encoded);
    entry->encoded = copy;
    if (candidate && !candidateReady) candidate->candidateRunsPending = 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}
