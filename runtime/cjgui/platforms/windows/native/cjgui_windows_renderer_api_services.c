/* cjgui_windows_renderer_api_services.c -- C ABI 封送层（Windows renderer 生产单元）
   图片传输/文本几何查询/数据转移/共享表单/菜单/测量/门标量/恢复/诊断 */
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

static int32_t window_number_impl(uint64_t token, int64_t *outNumber); /* forward, L16323 */
static int32_t set_composable_range_edit_delta_impl(uint64_t token, int32_t enabled); /* forward, L16346 */
static uint8_t source_install_pending_scalar_impl(uint64_t token); /* forward, L16395 */
static uint64_t source_install_gated_inputs_impl(uint64_t token); /* forward, L16400 */
static int32_t probe_image_texture_impl(uint64_t token, uint64_t nodeId,
    int32_t *outFound, int32_t *outHasTexture, int32_t *outCacheKeyLength, int32_t *outFailed); /* forward, L16405 */
static CjguiInternalRendererStatus set_diagnostic_timing_impl(uint64_t token, uint32_t enabled); /* forward, L16514 */
static const char *data_transfer_event_format_impl(uint64_t token); /* forward, L16832 */
static uint32_t data_transfer_event_binary_size_impl(uint64_t token,
    uint64_t eventId); /* forward, L16837 */
static CjguiInternalRendererStatus copy_data_transfer_event_binary_impl(
    uint64_t token, uint64_t eventId, uint8_t *outBytes, uint32_t capacity); /* forward, L16844 */
static CjguiInternalRendererStatus prepare_composable_png_transfer_impl(
    uint64_t token, const char *resourceIdentity, const uint8_t *bytes, uint32_t length,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outDecodeMicros); /* forward, L16853 */
static CjguiInternalRendererStatus finish_composable_png_transfer_impl(
    uint64_t token, const char *resourceIdentity, uint8_t accepted); /* forward, L16895 */
static CjguiInternalRendererStatus configure_shared_operation_impl(
    uint64_t token, uint32_t visibleRecordCount); /* forward, L19558 */
static CjguiInternalRendererStatus set_shared_operation_title_impl(
    uint64_t token, uint32_t recordIndex, const char *title); /* forward, L19566 */
static CjguiInternalRendererStatus set_shared_operation_state_impl(
    uint64_t token, const CjguiInternalRendererSharedOperationState *state); /* forward, L19574 */
static CjguiInternalRendererStatus configure_shared_form_impl(
    uint64_t token, uint32_t fieldCount); /* forward, L19582 */
static CjguiInternalRendererStatus set_shared_collection_row_impl(
    uint64_t token, uint32_t rowIndex, const char *title, uint8_t isSelected,
    uint32_t viewportStart, uint32_t totalRecordCount); /* forward, L19590 */
static CjguiInternalRendererStatus set_shared_form_field_impl(
    uint64_t token, uint32_t fieldIndex, const char *label, const char *draftText,
    const char *validationError, uint32_t editorKind, uint8_t isFocused,
    uint32_t selectionStart, uint32_t selectionEnd); /* forward, L19599 */
static CjguiInternalRendererStatus set_shared_form_status_impl(
    uint64_t token, const char *statusText); /* forward, L19610 */
static CjguiInternalRendererStatus configure_composable_command_menu_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t itemCount); /* forward, L19828 */
static CjguiInternalRendererStatus set_composable_command_menu_item_impl(
    uint64_t token, uint32_t itemIndex, const char *commandId, const char *title,
    const char *menuGroup, const char *shortcut, uint32_t menuSection, uint64_t focusScope,
    uint8_t enabled, uint8_t checked); /* forward, L19840 */
static CjguiInternalRendererStatus commit_composable_command_menu_impl(
    uint64_t token); /* forward, L19859 */
static CjguiInternalRendererStatus configure_composable_data_transfer_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t itemCount); /* forward, L19869 */
static CjguiInternalRendererStatus set_composable_data_transfer_item_impl(
    uint64_t token, uint32_t itemIndex, const CjguiInternalRendererComposableDataTransferItem *item,
    const char *format, const char *payload, const char *sourceKind, const char *sourceIdentity); /* forward, L19881 */
static CjguiInternalRendererStatus set_composable_data_transfer_item_bytes_impl(
    uint64_t token, uint32_t itemIndex, const uint8_t *bytes, uint32_t length); /* forward, L19897 */
static CjguiInternalRendererStatus set_composable_context_menu_guard_impl(
    uint64_t token, uint64_t sceneVersion, uint64_t layerScope, uint64_t requestId,
    uint64_t layerNodeId, int64_t resourceId, uint32_t nodeKind, int64_t x, int64_t y,
    int64_t width, int64_t height, uint32_t enabled); /* forward, L19974 */
static CjguiInternalRendererStatus configure_shared_collection_form_impl(
    uint64_t token, uint32_t fieldCount, uint32_t visibleRecordCount); /* forward, L19988 */
static CjguiInternalRendererStatus set_shared_collection_filter_impl(
    uint64_t token, const char *filterText); /* forward, L19997 */



typedef struct CjguiWindowsImageStateCtx2 {
    uint64_t token;
    char *resourcePath;
    char *resourceId;
    uint64_t resourceVersion;
    uint32_t outState;
} CjguiWindowsImageStateCtx2;

static void cjgui_windows_prepare_image_free(void *raw) {
    CjguiWindowsImageStateCtx2 *c = (CjguiWindowsImageStateCtx2 *)raw;
    if (!c) return;
    free(c->resourcePath);
    free(c->resourceId);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_prepare_image_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsImageStateCtx2 *c = (CjguiWindowsImageStateCtx2 *)raw;
    return cjgui_win_prepare_composable_image_resource_impl(c->token, c->resourcePath,
        c->resourceId, c->resourceVersion, &c->outState);
}

CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_image_resource(
    uint64_t token, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!outState) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsImageStateCtx2 *ctx =
        (CjguiWindowsImageStateCtx2 *)calloc(1u, sizeof(CjguiWindowsImageStateCtx2));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->resourcePath = cjgui_win_dup_string(resourcePath);
    ctx->resourceId = cjgui_win_dup_string(resourceId);
    if ((resourcePath && !ctx->resourcePath) ||
        (resourceId && !ctx->resourceId)) {
        cjgui_windows_prepare_image_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    ctx->resourceVersion = resourceVersion;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "prepare_image",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_prepare_image_proc, ctx,
        cjgui_windows_prepare_image_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outState = ctx->outState;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_prepare_image_free(ctx);
    return st;
}

typedef struct CjguiWindowsPngCtx {
    uint64_t token;
    char *resourceIdentity;
    uint8_t *bytes;
    uint32_t length;
    uint8_t accepted;
    uint32_t outWidth;
    uint32_t outHeight;
    uint64_t outDecodeMicros;
    int isPrepare;
} CjguiWindowsPngCtx;

static void cjgui_windows_png_free(void *raw) {
    CjguiWindowsPngCtx *c = (CjguiWindowsPngCtx *)raw;
    if (!c) return;
    free(c->resourceIdentity);
    free(c->bytes);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_png_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsPngCtx *c = (CjguiWindowsPngCtx *)raw;
    if (c->isPrepare) {
        return prepare_composable_png_transfer_impl(c->token,
            c->resourceIdentity, c->bytes, c->length, &c->outWidth,
            &c->outHeight, &c->outDecodeMicros);
    }
    return finish_composable_png_transfer_impl(c->token, c->resourceIdentity,
        c->accepted);
}

CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_png_transfer(
    uint64_t token, const char *resourceIdentity, const uint8_t *bytes,
    uint32_t length, uint32_t *outWidth, uint32_t *outHeight,
    uint64_t *outDecodeMicros) {
    if (!outWidth || !outHeight || !outDecodeMicros)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsPngCtx *ctx =
        (CjguiWindowsPngCtx *)calloc(1u, sizeof(CjguiWindowsPngCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->resourceIdentity = cjgui_win_dup_string(resourceIdentity);
    ctx->bytes = cjgui_win_dup_bytes(bytes, length);
    ctx->length = length;
    ctx->isPrepare = 1;
    if ((resourceIdentity && !ctx->resourceIdentity) ||
        (length && !ctx->bytes)) {
        cjgui_windows_png_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "prepare_png",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_png_proc, ctx,
        cjgui_windows_png_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outWidth = ctx->outWidth;
        *outHeight = ctx->outHeight;
        *outDecodeMicros = ctx->outDecodeMicros;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_png_free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_composable_png_transfer(
    uint64_t token, const char *resourceIdentity, uint8_t accepted) {
    CjguiWindowsPngCtx *ctx =
        (CjguiWindowsPngCtx *)calloc(1u, sizeof(CjguiWindowsPngCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->resourceIdentity = cjgui_win_dup_string(resourceIdentity);
    ctx->accepted = accepted;
    if (resourceIdentity && !ctx->resourceIdentity) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "finish_png",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_png_proc, ctx,
        cjgui_windows_png_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_png_free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_diag_node_geom_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsDiagNodeGeomCtx *c = (CjguiWindowsDiagNodeGeomCtx *)raw;
    return cjgui_win_diagnostic_node_geometry_impl(c->token, c->nodeIndex, &c->geometry);
}

CjguiInternalRendererStatus cjgui_internal_renderer_diagnostic_node_geometry(
    uint64_t token, uint32_t nodeIndex,
    CjguiInternalRendererDiagnosticNodeGeometry *outGeometry) {
    if (!outGeometry) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsDiagNodeGeomCtx *ctx =
        (CjguiWindowsDiagNodeGeomCtx *)calloc(1u, sizeof(CjguiWindowsDiagNodeGeomCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeIndex = nodeIndex;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "diag_node",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_diag_node_geom_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outGeometry = ctx->geometry;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsStopResolveCtx {
    uint64_t token;
    uint64_t nodeId;
    int64_t displayByte;
    uint32_t branchIn;
    uint64_t expectedSceneVersion;
    uint32_t left;
    uint32_t outByte;
    uint32_t outBranch;
    uint32_t outLineFirstChar;
    uint32_t outLineLength;
    double outX;
    int isNeighbor;
} CjguiWindowsStopResolveCtx;

static CjguiInternalRendererStatus cjgui_windows_stop_resolve_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsStopResolveCtx *c = (CjguiWindowsStopResolveCtx *)raw;
    if (c->isNeighbor) {
        return cjgui_win_text_stop_neighbor_impl(c->token, c->nodeId, c->displayByte,
            c->branchIn, c->left, c->expectedSceneVersion, &c->outByte,
            &c->outBranch);
    }
    return cjgui_win_text_stop_resolve_impl(c->token, c->nodeId, c->displayByte,
        c->branchIn, c->expectedSceneVersion, &c->outByte, &c->outBranch,
        &c->outLineFirstChar, &c->outLineLength, &c->outX);
}

CjguiInternalRendererStatus cjgui_internal_renderer_text_stop_resolve(
    uint64_t token, uint64_t nodeId, int64_t displayByte, uint32_t branchIn,
    uint64_t expectedSceneVersion, uint32_t *outByte, uint32_t *outBranch,
    uint32_t *outLineFirstChar, uint32_t *outLineLength, double *outX) {
    if (!outByte || !outBranch || !outLineFirstChar || !outLineLength || !outX)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsStopResolveCtx *ctx =
        (CjguiWindowsStopResolveCtx *)calloc(1u, sizeof(CjguiWindowsStopResolveCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->displayByte = displayByte;
    ctx->branchIn = branchIn;
    ctx->expectedSceneVersion = expectedSceneVersion;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "stop_resolve",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_stop_resolve_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outByte = ctx->outByte;
        *outBranch = ctx->outBranch;
        *outLineFirstChar = ctx->outLineFirstChar;
        *outLineLength = ctx->outLineLength;
        *outX = ctx->outX;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_text_stop_neighbor(
    uint64_t token, uint64_t nodeId, int64_t displayByte, uint32_t branchIn,
    uint32_t left, uint64_t expectedSceneVersion, uint32_t *outByte,
    uint32_t *outBranch) {
    if (!outByte || !outBranch) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsStopResolveCtx *ctx =
        (CjguiWindowsStopResolveCtx *)calloc(1u, sizeof(CjguiWindowsStopResolveCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->displayByte = displayByte;
    ctx->branchIn = branchIn;
    ctx->left = left;
    ctx->expectedSceneVersion = expectedSceneVersion;
    ctx->isNeighbor = 1;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "stop_neighbor",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_stop_resolve_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outByte = ctx->outByte;
        *outBranch = ctx->outBranch;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsDeltaCtx {
    uint64_t token;
    int32_t enabled;
    int32_t result;
} CjguiWindowsDeltaCtx;

static CjguiInternalRendererStatus cjgui_windows_delta_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsDeltaCtx *c = (CjguiWindowsDeltaCtx *)raw;
    c->result = set_composable_range_edit_delta_impl(c->token, c->enabled);
    return (CjguiInternalRendererStatus)c->result;
}

int32_t cjgui_internal_renderer_set_composable_range_edit_delta(uint64_t token,
    int32_t enabled) {
    CjguiWindowsDeltaCtx *ctx =
        (CjguiWindowsDeltaCtx *)calloc(1u, sizeof(CjguiWindowsDeltaCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->enabled = enabled;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "range_delta",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_delta_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    int32_t result = (int32_t)st;
    if (st == CJGUI_INTERNAL_RENDERER_OK) result = ctx->result;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return result;
}

typedef struct CjguiWindowsMenuGuardCtx {
    uint64_t token;
    uint64_t sceneVersion;
    uint64_t layerScope;
    uint64_t requestId;
    uint64_t layerNodeId;
    int64_t resourceId;
    uint32_t nodeKind;
    int64_t x;
    int64_t y;
    int64_t width;
    int64_t height;
    uint32_t enabled;
} CjguiWindowsMenuGuardCtx;

static CjguiInternalRendererStatus cjgui_windows_menu_guard_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsMenuGuardCtx *c = (CjguiWindowsMenuGuardCtx *)raw;
    return set_composable_context_menu_guard_impl(c->token, c->sceneVersion,
        c->layerScope, c->requestId, c->layerNodeId, c->resourceId,
        c->nodeKind, c->x, c->y, c->width, c->height, c->enabled);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_context_menu_guard(
    uint64_t token, uint64_t sceneVersion, uint64_t layerScope,
    uint64_t requestId, uint64_t layerNodeId, int64_t resourceId,
    uint32_t nodeKind, int64_t x, int64_t y, int64_t width, int64_t height,
    uint32_t enabled) {
    CjguiWindowsMenuGuardCtx *ctx =
        (CjguiWindowsMenuGuardCtx *)calloc(1u, sizeof(CjguiWindowsMenuGuardCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->sceneVersion = sceneVersion;
    ctx->layerScope = layerScope;
    ctx->requestId = requestId;
    ctx->layerNodeId = layerNodeId;
    ctx->resourceId = resourceId;
    ctx->nodeKind = nodeKind;
    ctx->x = x;
    ctx->y = y;
    ctx->width = width;
    ctx->height = height;
    ctx->enabled = enabled;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "menu_guard",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_menu_guard_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsTransferItemCtx {
    uint64_t token;
    uint32_t itemIndex;
    CjguiInternalRendererComposableDataTransferItem item;
    int hasItem;
    char *format;
    char *payload;
    char *sourceKind;
    char *sourceIdentity;
    uint8_t *bytes;
    uint32_t length;
    int hasBytes;
} CjguiWindowsTransferItemCtx;

static void cjgui_windows_transfer_item_free(void *raw) {
    CjguiWindowsTransferItemCtx *c = (CjguiWindowsTransferItemCtx *)raw;
    if (!c) return;
    free(c->format);
    free(c->payload);
    free(c->sourceKind);
    free(c->sourceIdentity);
    free(c->bytes);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_transfer_item_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTransferItemCtx *c = (CjguiWindowsTransferItemCtx *)raw;
    if (c->hasBytes) {
        return set_composable_data_transfer_item_bytes_impl(c->token,
            c->itemIndex, c->bytes, c->length);
    }
    return set_composable_data_transfer_item_impl(c->token, c->itemIndex,
        c->hasItem ? &c->item : NULL, c->format, c->payload, c->sourceKind,
        c->sourceIdentity);
}

static CjguiInternalRendererStatus cjgui_windows_config_xfer_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsConfigSceneCtx *c = (CjguiWindowsConfigSceneCtx *)raw;
    return configure_composable_data_transfer_impl(c->token,
        c->projectionVersion, c->nodeCount);
}

CjguiInternalRendererStatus cjgui_internal_renderer_configure_composable_data_transfer(
    uint64_t token, uint64_t projectionVersion, uint32_t itemCount) {
    CjguiWindowsConfigSceneCtx *ctx =
        (CjguiWindowsConfigSceneCtx *)calloc(1u, sizeof(CjguiWindowsConfigSceneCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->projectionVersion = projectionVersion;
    ctx->nodeCount = itemCount;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "config_xfer",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_config_xfer_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_data_transfer_item(
    uint64_t token, uint32_t itemIndex,
    const CjguiInternalRendererComposableDataTransferItem *item,
    const char *format, const char *payload, const char *sourceKind,
    const char *sourceIdentity) {
    CjguiWindowsTransferItemCtx *ctx =
        (CjguiWindowsTransferItemCtx *)calloc(1u, sizeof(CjguiWindowsTransferItemCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->itemIndex = itemIndex;
    if (item) {
        ctx->item = *item;
        ctx->hasItem = 1;
    }
    ctx->format = cjgui_win_dup_string(format);
    ctx->payload = cjgui_win_dup_string(payload);
    ctx->sourceKind = cjgui_win_dup_string(sourceKind);
    ctx->sourceIdentity = cjgui_win_dup_string(sourceIdentity);
    if ((format && !ctx->format) || (payload && !ctx->payload) ||
        (sourceKind && !ctx->sourceKind) ||
        (sourceIdentity && !ctx->sourceIdentity)) {
        cjgui_windows_transfer_item_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "xfer_item",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_transfer_item_proc, ctx,
        cjgui_windows_transfer_item_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_transfer_item_free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_data_transfer_item_bytes(
    uint64_t token, uint32_t itemIndex, const uint8_t *bytes, uint32_t length) {
    CjguiWindowsTransferItemCtx *ctx =
        (CjguiWindowsTransferItemCtx *)calloc(1u, sizeof(CjguiWindowsTransferItemCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->itemIndex = itemIndex;
    ctx->bytes = cjgui_win_dup_bytes(bytes, length);
    ctx->length = length;
    ctx->hasBytes = 1;
    if (length && !ctx->bytes) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "xfer_bytes",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_transfer_item_proc, ctx,
        cjgui_windows_transfer_item_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_transfer_item_free(ctx);
    return st;
}

typedef struct CjguiWindowsXferCopyCtx {
    uint64_t token;
    uint64_t eventId;
    uint32_t capacity;
} CjguiWindowsXferCopyCtx;

static CjguiInternalRendererStatus cjgui_windows_xfer_copy_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsXferCopyCtx *c = (CjguiWindowsXferCopyCtx *)raw;
    return copy_data_transfer_event_binary_impl(c->token, c->eventId, NULL,
        c->capacity);
}

CjguiInternalRendererStatus cjgui_internal_renderer_copy_data_transfer_event_binary(
    uint64_t token, uint64_t eventId, uint8_t *outBytes, uint32_t capacity) {
    (void)outBytes;
    CjguiWindowsXferCopyCtx *ctx =
        (CjguiWindowsXferCopyCtx *)calloc(1u, sizeof(CjguiWindowsXferCopyCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->eventId = eventId;
    ctx->capacity = capacity;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "xfer_copy",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_xfer_copy_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_config_shared_op_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsConfigSceneCtx *c = (CjguiWindowsConfigSceneCtx *)raw;
    return configure_shared_operation_impl(c->token, c->nodeCount);
}

CjguiInternalRendererStatus cjgui_internal_renderer_configure_shared_operation(
    uint64_t token, uint32_t visibleRecordCount) {
    CjguiWindowsConfigSceneCtx *ctx =
        (CjguiWindowsConfigSceneCtx *)calloc(1u, sizeof(CjguiWindowsConfigSceneCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeCount = visibleRecordCount;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "config_shared",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_config_shared_op_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsSharedTitleCtx {
    uint64_t token;
    uint32_t recordIndex;
    char *title;
} CjguiWindowsSharedTitleCtx;

static void cjgui_windows_shared_title_free(void *raw) {
    CjguiWindowsSharedTitleCtx *c = (CjguiWindowsSharedTitleCtx *)raw;
    if (!c) return;
    free(c->title);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_shared_title_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsSharedTitleCtx *c = (CjguiWindowsSharedTitleCtx *)raw;
    return set_shared_operation_title_impl(c->token, c->recordIndex, c->title);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_shared_operation_title(
    uint64_t token, uint32_t recordIndex, const char *title) {
    CjguiWindowsSharedTitleCtx *ctx =
        (CjguiWindowsSharedTitleCtx *)calloc(1u, sizeof(CjguiWindowsSharedTitleCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->recordIndex = recordIndex;
    ctx->title = cjgui_win_dup_string(title);
    if (title && !ctx->title) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "shared_title",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_shared_title_proc, ctx,
        cjgui_windows_shared_title_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_shared_title_free(ctx);
    return st;
}

typedef struct CjguiWindowsSharedStateCtx {
    uint64_t token;
    CjguiInternalRendererSharedOperationState state;
    int hasState;
} CjguiWindowsSharedStateCtx;

static CjguiInternalRendererStatus cjgui_windows_shared_state_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsSharedStateCtx *c = (CjguiWindowsSharedStateCtx *)raw;
    return set_shared_operation_state_impl(c->token,
        c->hasState ? &c->state : NULL);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_shared_operation_state(
    uint64_t token, const CjguiInternalRendererSharedOperationState *state) {
    CjguiWindowsSharedStateCtx *ctx =
        (CjguiWindowsSharedStateCtx *)calloc(1u, sizeof(CjguiWindowsSharedStateCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    if (state) {
        ctx->state = *state;
        ctx->hasState = 1;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "shared_state",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_shared_state_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_config_form_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsConfigSceneCtx *c = (CjguiWindowsConfigSceneCtx *)raw;
    return configure_shared_form_impl(c->token, c->nodeCount);
}

CjguiInternalRendererStatus cjgui_internal_renderer_configure_shared_form(
    uint64_t token, uint32_t fieldCount) {
    CjguiWindowsConfigSceneCtx *ctx =
        (CjguiWindowsConfigSceneCtx *)calloc(1u, sizeof(CjguiWindowsConfigSceneCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeCount = fieldCount;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "config_form",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_config_form_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsCollectionRowCtx {
    uint64_t token;
    uint32_t rowIndex;
    char *title;
    uint8_t isSelected;
    uint32_t viewportStart;
    uint32_t totalRecordCount;
} CjguiWindowsCollectionRowCtx;

static void cjgui_windows_collection_row_free(void *raw) {
    CjguiWindowsCollectionRowCtx *c = (CjguiWindowsCollectionRowCtx *)raw;
    if (!c) return;
    free(c->title);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_collection_row_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsCollectionRowCtx *c = (CjguiWindowsCollectionRowCtx *)raw;
    return set_shared_collection_row_impl(c->token, c->rowIndex, c->title,
        c->isSelected, c->viewportStart, c->totalRecordCount);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_shared_collection_row(
    uint64_t token, uint32_t rowIndex, const char *title, uint8_t isSelected,
    uint32_t viewportStart, uint32_t totalRecordCount) {
    CjguiWindowsCollectionRowCtx *ctx =
        (CjguiWindowsCollectionRowCtx *)calloc(1u, sizeof(CjguiWindowsCollectionRowCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->rowIndex = rowIndex;
    ctx->title = cjgui_win_dup_string(title);
    ctx->isSelected = isSelected;
    ctx->viewportStart = viewportStart;
    ctx->totalRecordCount = totalRecordCount;
    if (title && !ctx->title) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "coll_row",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_collection_row_proc, ctx,
        cjgui_windows_collection_row_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_collection_row_free(ctx);
    return st;
}

typedef struct CjguiWindowsFormFieldCtx {
    uint64_t token;
    uint32_t fieldIndex;
    char *label;
    char *draftText;
    char *validationError;
    uint32_t editorKind;
    uint8_t isFocused;
    uint32_t selectionStart;
    uint32_t selectionEnd;
} CjguiWindowsFormFieldCtx;

static void cjgui_windows_form_field_free(void *raw) {
    CjguiWindowsFormFieldCtx *c = (CjguiWindowsFormFieldCtx *)raw;
    if (!c) return;
    free(c->label);
    free(c->draftText);
    free(c->validationError);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_form_field_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsFormFieldCtx *c = (CjguiWindowsFormFieldCtx *)raw;
    return set_shared_form_field_impl(c->token, c->fieldIndex, c->label,
        c->draftText, c->validationError, c->editorKind, c->isFocused,
        c->selectionStart, c->selectionEnd);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_shared_form_field(
    uint64_t token, uint32_t fieldIndex, const char *label,
    const char *draftText, const char *validationError, uint32_t editorKind,
    uint8_t isFocused, uint32_t selectionStart, uint32_t selectionEnd) {
    CjguiWindowsFormFieldCtx *ctx =
        (CjguiWindowsFormFieldCtx *)calloc(1u, sizeof(CjguiWindowsFormFieldCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->fieldIndex = fieldIndex;
    ctx->label = cjgui_win_dup_string(label);
    ctx->draftText = cjgui_win_dup_string(draftText);
    ctx->validationError = cjgui_win_dup_string(validationError);
    ctx->editorKind = editorKind;
    ctx->isFocused = isFocused;
    ctx->selectionStart = selectionStart;
    ctx->selectionEnd = selectionEnd;
    if ((label && !ctx->label) || (draftText && !ctx->draftText) ||
        (validationError && !ctx->validationError)) {
        cjgui_windows_form_field_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "form_field",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_form_field_proc, ctx,
        cjgui_windows_form_field_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_form_field_free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_form_status_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsSharedTitleCtx *c = (CjguiWindowsSharedTitleCtx *)raw;
    return set_shared_form_status_impl(c->token, c->title);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_shared_form_status(
    uint64_t token, const char *statusText) {
    CjguiWindowsSharedTitleCtx *ctx =
        (CjguiWindowsSharedTitleCtx *)calloc(1u, sizeof(CjguiWindowsSharedTitleCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->title = cjgui_win_dup_string(statusText);
    if (statusText && !ctx->title) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "form_status",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_form_status_proc, ctx,
        cjgui_windows_shared_title_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_shared_title_free(ctx);
    return st;
}

typedef struct CjguiWindowsMenuCtx {
    uint64_t token;
    uint64_t projectionVersion;
    uint32_t itemCount;
    uint32_t itemIndex;
    char *commandId;
    char *title;
    char *menuGroup;
    char *shortcut;
    uint32_t menuSection;
    uint64_t focusScope;
    uint8_t enabled;
    uint8_t checked;
    int isItem;
} CjguiWindowsMenuCtx;

static void cjgui_windows_menu_free(void *raw) {
    CjguiWindowsMenuCtx *c = (CjguiWindowsMenuCtx *)raw;
    if (!c) return;
    free(c->commandId);
    free(c->title);
    free(c->menuGroup);
    free(c->shortcut);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_menu_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsMenuCtx *c = (CjguiWindowsMenuCtx *)raw;
    if (c->isItem) {
        return set_composable_command_menu_item_impl(c->token, c->itemIndex,
            c->commandId, c->title, c->menuGroup, c->shortcut, c->menuSection,
            c->focusScope, c->enabled, c->checked);
    }
    return configure_composable_command_menu_impl(c->token,
        c->projectionVersion, c->itemCount);
}

CjguiInternalRendererStatus cjgui_internal_renderer_configure_composable_command_menu(
    uint64_t token, uint64_t projectionVersion, uint32_t itemCount) {
    CjguiWindowsMenuCtx *ctx =
        (CjguiWindowsMenuCtx *)calloc(1u, sizeof(CjguiWindowsMenuCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->projectionVersion = projectionVersion;
    ctx->itemCount = itemCount;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "config_menu",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_menu_proc, ctx,
        cjgui_windows_menu_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_menu_free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_command_menu_item(
    uint64_t token, uint32_t itemIndex, const char *commandId,
    const char *title, const char *menuGroup, const char *shortcut,
    uint32_t menuSection, uint64_t focusScope, uint8_t enabled,
    uint8_t checked, uint8_t presentationOnly) {
    (void)presentationOnly;
    CjguiWindowsMenuCtx *ctx =
        (CjguiWindowsMenuCtx *)calloc(1u, sizeof(CjguiWindowsMenuCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->itemIndex = itemIndex;
    ctx->commandId = cjgui_win_dup_string(commandId);
    ctx->title = cjgui_win_dup_string(title);
    ctx->menuGroup = cjgui_win_dup_string(menuGroup);
    ctx->shortcut = cjgui_win_dup_string(shortcut);
    ctx->menuSection = menuSection;
    ctx->focusScope = focusScope;
    ctx->enabled = enabled;
    ctx->checked = checked;
    ctx->isItem = 1;
    if ((commandId && !ctx->commandId) || (title && !ctx->title) ||
        (menuGroup && !ctx->menuGroup) || (shortcut && !ctx->shortcut)) {
        cjgui_windows_menu_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "menu_item",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_menu_proc, ctx,
        cjgui_windows_menu_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_menu_free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_commit_menu_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTokenCtx *c = (CjguiWindowsTokenCtx *)raw;
    return commit_composable_command_menu_impl(c->token);
}

CjguiInternalRendererStatus cjgui_internal_renderer_commit_composable_command_menu(
    uint64_t token) {
    CjguiWindowsTokenCtx *ctx =
        (CjguiWindowsTokenCtx *)calloc(1u, sizeof(CjguiWindowsTokenCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "commit_menu",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_commit_menu_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_config_coll_form_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsConfigSceneCtx *c = (CjguiWindowsConfigSceneCtx *)raw;
    return configure_shared_collection_form_impl(c->token, c->nodeCount,
        (uint32_t)c->projectionVersion);
}

CjguiInternalRendererStatus cjgui_internal_renderer_configure_shared_collection_form(
    uint64_t token, uint32_t fieldCount, uint32_t visibleRecordCount) {
    CjguiWindowsConfigSceneCtx *ctx =
        (CjguiWindowsConfigSceneCtx *)calloc(1u, sizeof(CjguiWindowsConfigSceneCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeCount = fieldCount;
    ctx->projectionVersion = visibleRecordCount;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "config_coll",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_config_coll_form_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_coll_filter_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsSharedTitleCtx *c = (CjguiWindowsSharedTitleCtx *)raw;
    return set_shared_collection_filter_impl(c->token, c->title);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_shared_collection_filter(
    uint64_t token, const char *filterText) {
    CjguiWindowsSharedTitleCtx *ctx =
        (CjguiWindowsSharedTitleCtx *)calloc(1u, sizeof(CjguiWindowsSharedTitleCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->title = cjgui_win_dup_string(filterText);
    if (filterText && !ctx->title) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "coll_filter",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_coll_filter_proc, ctx,
        cjgui_windows_shared_title_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_shared_title_free(ctx);
    return st;
}

typedef struct CjguiWindowsMeasureCtx {
    uint64_t token;
    char *text;
    double fontSize;
    uint32_t fontWeight;
    uint32_t fontFamily;
    uint32_t width;
    uint32_t outHeight;
    CjguiInternalRendererTextMeasurement measurement;
    int isMultiline;
} CjguiWindowsMeasureCtx;

static void cjgui_windows_measure_free(void *raw) {
    CjguiWindowsMeasureCtx *c = (CjguiWindowsMeasureCtx *)raw;
    if (!c) return;
    free(c->text);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_measure_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsMeasureCtx *c = (CjguiWindowsMeasureCtx *)raw;
    if (c->isMultiline) {
        return cjgui_win_measure_composable_multiline_natural_height_impl(c->token,
            c->text, c->fontSize, c->fontWeight, c->fontFamily, c->width,
            &c->outHeight);
    }
    return cjgui_win_measure_composable_text_impl(c->token, c->text, c->fontSize,
        c->fontWeight, c->fontFamily, c->width, &c->measurement);
}

CjguiInternalRendererStatus cjgui_internal_renderer_measure_composable_multiline_natural_height(
    uint64_t token, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, uint32_t *outHeight) {
    if (!outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsMeasureCtx *ctx =
        (CjguiWindowsMeasureCtx *)calloc(1u, sizeof(CjguiWindowsMeasureCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->text = cjgui_win_dup_string(text);
    ctx->fontSize = fontSize;
    ctx->fontWeight = fontWeight;
    ctx->fontFamily = fontFamily;
    ctx->width = contentWidth;
    ctx->isMultiline = 1;
    if (text && !ctx->text) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "measure_multi",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_measure_proc, ctx,
        cjgui_windows_measure_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outHeight = ctx->outHeight;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_measure_free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_measure_composable_text(
    uint64_t token, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t maximumWidth,
    CjguiInternalRendererTextMeasurement *outMeasurement) {
    if (!outMeasurement) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsMeasureCtx *ctx =
        (CjguiWindowsMeasureCtx *)calloc(1u, sizeof(CjguiWindowsMeasureCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->text = cjgui_win_dup_string(text);
    ctx->fontSize = fontSize;
    ctx->fontWeight = fontWeight;
    ctx->fontFamily = fontFamily;
    ctx->width = maximumWidth;
    if (text && !ctx->text) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "measure_text",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_measure_proc, ctx,
        cjgui_windows_measure_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outMeasurement = ctx->measurement;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_measure_free(ctx);
    return st;
}


typedef struct CjguiWindowsGateScalarCtx {
    uint64_t token;
    uint64_t value;
} CjguiWindowsGateScalarCtx;

static CjguiInternalRendererStatus cjgui_windows_gate_inputs_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsGateScalarCtx *c = (CjguiWindowsGateScalarCtx *)raw;
    c->value = source_install_gated_inputs_impl(c->token);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus cjgui_windows_gate_pending_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsGateScalarCtx *c = (CjguiWindowsGateScalarCtx *)raw;
    c->value = source_install_pending_scalar_impl(c->token);
    return CJGUI_INTERNAL_RENDERER_OK;
}

uint8_t cjgui_internal_renderer_source_install_pending_scalar(uint64_t token) {
    CjguiWindowsGateScalarCtx *ctx =
        (CjguiWindowsGateScalarCtx *)calloc(1u, sizeof(CjguiWindowsGateScalarCtx));
    if (!ctx) return 0u;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "gate_pending",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_gate_pending_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    uint8_t value = 0u;
    if (st == CJGUI_INTERNAL_RENDERER_OK) value = (uint8_t)ctx->value;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return value;
}

uint64_t cjgui_internal_renderer_source_install_gated_inputs(uint64_t token) {
    CjguiWindowsGateScalarCtx *ctx =
        (CjguiWindowsGateScalarCtx *)calloc(1u, sizeof(CjguiWindowsGateScalarCtx));
    if (!ctx) return 0u;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "gate_inputs",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_gate_inputs_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    uint64_t value = 0u;
    if (st == CJGUI_INTERNAL_RENDERER_OK) value = ctx->value;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return value;
}

typedef struct CjguiWindowsImageProbeCtx {
    uint64_t token;
    uint64_t nodeId;
    int32_t result;
    int32_t outFound;
    int32_t outHasTexture;
    int32_t outCacheKeyLength;
    int32_t outFailed;
} CjguiWindowsImageProbeCtx;

static CjguiInternalRendererStatus cjgui_windows_image_probe_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsImageProbeCtx *c = (CjguiWindowsImageProbeCtx *)raw;
    c->result = probe_image_texture_impl(c->token, c->nodeId, &c->outFound,
        &c->outHasTexture, &c->outCacheKeyLength, &c->outFailed);
    return CJGUI_INTERNAL_RENDERER_OK;
}

int32_t cjgui_internal_renderer_probe_image_texture(uint64_t token,
    uint64_t nodeId, int32_t *outFound, int32_t *outHasTexture,
    int32_t *outCacheKeyLength, int32_t *outFailed) {
    if (!outFound || !outHasTexture || !outCacheKeyLength || !outFailed) return 0;
    CjguiWindowsImageProbeCtx *ctx =
        (CjguiWindowsImageProbeCtx *)calloc(1u, sizeof(CjguiWindowsImageProbeCtx));
    if (!ctx) return 0;
    ctx->token = token;
    ctx->nodeId = nodeId;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "image_probe",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_image_probe_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    int32_t result = 0;
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outFound = ctx->outFound;
        *outHasTexture = ctx->outHasTexture;
        *outCacheKeyLength = ctx->outCacheKeyLength;
        *outFailed = ctx->outFailed;
        result = ctx->result;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return result;
}

static CjguiInternalRendererStatus cjgui_windows_set_diag_timing_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsU64Ctx *c = (CjguiWindowsU64Ctx *)raw;
    return set_diagnostic_timing_impl(c->token, (uint32_t)c->value);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_diagnostic_timing(
    uint64_t token, uint32_t enabled) {
    CjguiWindowsU64Ctx *ctx =
        (CjguiWindowsU64Ctx *)calloc(1u, sizeof(CjguiWindowsU64Ctx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->value = enabled;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "diag_timing",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_set_diag_timing_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}


typedef struct CjguiWindowsNumberCtx {
    uint64_t token;
    int32_t result;
    int64_t outNumber;
} CjguiWindowsNumberCtx;

static CjguiInternalRendererStatus cjgui_windows_number_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsNumberCtx *c = (CjguiWindowsNumberCtx *)raw;
    c->result = window_number_impl(c->token, &c->outNumber);
    return CJGUI_INTERNAL_RENDERER_OK;
}

int32_t cjgui_internal_renderer_window_number(uint64_t token,
    int64_t *outNumber) {
    if (!outNumber) return 0;
    CjguiWindowsNumberCtx *ctx =
        (CjguiWindowsNumberCtx *)calloc(1u, sizeof(CjguiWindowsNumberCtx));
    if (!ctx) return 0;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "window_number",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_number_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    int32_t result = 0;
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outNumber = ctx->outNumber;
        result = ctx->result;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return result;
}

typedef struct CjguiWindowsXferStubCtx {
    uint64_t token;
    uint64_t eventId;
    const char *format;
    uint32_t size;
} CjguiWindowsXferStubCtx;

static CjguiInternalRendererStatus cjgui_windows_xfer_format_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsXferStubCtx *c = (CjguiWindowsXferStubCtx *)raw;
    c->format = data_transfer_event_format_impl(c->token);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus cjgui_windows_xfer_size_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsXferStubCtx *c = (CjguiWindowsXferStubCtx *)raw;
    c->size = data_transfer_event_binary_size_impl(c->token, c->eventId);
    return CJGUI_INTERNAL_RENDERER_OK;
}

const char *cjgui_internal_renderer_data_transfer_event_format(uint64_t token) {
    CjguiWindowsXferStubCtx *ctx =
        (CjguiWindowsXferStubCtx *)calloc(1u, sizeof(CjguiWindowsXferStubCtx));
    if (!ctx) return "";
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "xfer_format",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_xfer_format_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    const char *result = "";
    if (st == CJGUI_INTERNAL_RENDERER_OK && ctx->format) result = ctx->format;
    free(ctx);
    return result;
}

uint32_t cjgui_internal_renderer_data_transfer_event_binary_size(uint64_t token,
    uint64_t eventId) {
    CjguiWindowsXferStubCtx *ctx =
        (CjguiWindowsXferStubCtx *)calloc(1u, sizeof(CjguiWindowsXferStubCtx));
    if (!ctx) return 0u;
    ctx->token = token;
    ctx->eventId = eventId;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "xfer_size",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_xfer_size_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    uint32_t size = 0u;
    if (st == CJGUI_INTERNAL_RENDERER_OK) size = ctx->size;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return size;
}


typedef struct CjguiWindowsRecoveryCtx {
    uint64_t token;
    uint32_t outReason;
    uint32_t outOutcome;
    uint64_t outInputId;
    uint8_t *outBytes;
    uint32_t capacity;
    uint32_t outLength;
    uint32_t outKind;
    int64_t outModifiers;
    uint32_t outRepeat;
    uint64_t outCompositionId;
    uint32_t outPhase;
    uint32_t outCursor16;
    uint8_t *outExtraBytes;
    uint32_t extraCapacity;
    uint32_t outExtraLength;
    uint32_t hasFullOut;
} CjguiWindowsRecoveryCtx;

static void cjgui_windows_recovery_free(void *raw) {
    CjguiWindowsRecoveryCtx *c = (CjguiWindowsRecoveryCtx *)raw;
    if (!c) return;
    free(c->outBytes);
    free(c->outExtraBytes);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_recovery_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsRecoveryCtx *c = (CjguiWindowsRecoveryCtx *)raw;
    CjguiWindowsRendererSession *live = cjgui_win_find_session(c->token);
    if (!live) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    c->outReason = CJGUI_WINDOWS_RECOVERY_NONE;
    c->outOutcome = CJGUI_WINDOWS_INSTALL_OUTCOME_NONE;
    c->outInputId = 0u;
    c->outLength = 0u;
    c->outKind = 0u;
    c->outModifiers = 0;
    c->outRepeat = 0u;
    c->outCompositionId = 0u;
    c->outPhase = 0u;
    c->outCursor16 = 0u;
    c->outExtraLength = 0u;
    if (!live->recoveryCount) return CJGUI_INTERNAL_RENDERER_OK;
    uint32_t slot = live->recoveryHead % CJGUI_WINDOWS_RECOVERY_CAPACITY;
    uint32_t length = live->recoverySlots[slot].length;
    uint32_t extraLength = live->recoverySlots[slot].extraLength;
    int hasMain = (live->recoverySlots[slot].bytes && length) ? 1 : 0;
    int hasExtra = (live->recoverySlots[slot].extraBytes && extraLength) ? 1 : 0;
    if (!hasMain && !hasExtra) {
        c->outReason = live->recoverySlots[slot].reason;
        c->outOutcome = live->recoverySlots[slot].outcome;
        c->outInputId = live->recoverySlots[slot].inputId;
        goto pop_record;
    }
    if (!c->outBytes || !c->capacity) {
        c->outReason = live->recoverySlots[slot].reason;
        c->outOutcome = live->recoverySlots[slot].outcome;
        c->outInputId = live->recoverySlots[slot].inputId;
        c->outLength = length;
        c->outExtraLength = extraLength;
        c->outKind = live->recoverySlots[slot].kind;
        c->outModifiers = live->recoverySlots[slot].modifiers;
        c->outRepeat = live->recoverySlots[slot].repeatCount;
        c->outCompositionId = live->recoverySlots[slot].compositionId;
        c->outPhase = live->recoverySlots[slot].phase;
        c->outCursor16 = live->recoverySlots[slot].cursor16;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (hasExtra && !c->hasFullOut) {
        c->outReason = live->recoverySlots[slot].reason;
        c->outOutcome = live->recoverySlots[slot].outcome;
        c->outInputId = live->recoverySlots[slot].inputId;
        c->outLength = length;
        c->outExtraLength = extraLength;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    {
        uint32_t take = length < c->capacity ? length : c->capacity;
        if (hasMain) memcpy(c->outBytes, live->recoverySlots[slot].bytes, take);
        c->outLength = take;
        if (take < length) {
            memmove(live->recoverySlots[slot].bytes,
                live->recoverySlots[slot].bytes + take, length - take);
            live->recoverySlots[slot].length = length - take;
            live->recoverySlots[slot].bytes[length - take] = '\0';
            c->outReason = live->recoverySlots[slot].reason;
            c->outOutcome = live->recoverySlots[slot].outcome;
            c->outInputId = live->recoverySlots[slot].inputId;
            c->outKind = live->recoverySlots[slot].kind;
            c->outModifiers = live->recoverySlots[slot].modifiers;
            c->outRepeat = live->recoverySlots[slot].repeatCount;
            c->outCompositionId = live->recoverySlots[slot].compositionId;
            c->outPhase = live->recoverySlots[slot].phase;
            c->outCursor16 = live->recoverySlots[slot].cursor16;
            c->outExtraLength = extraLength;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
    }
    if (hasExtra) {
        uint32_t extraTake = extraLength < c->extraCapacity ? extraLength : c->extraCapacity;
        if (c->outExtraBytes && extraTake) {
            memcpy(c->outExtraBytes, live->recoverySlots[slot].extraBytes, extraTake);
        }
        c->outExtraLength = extraTake;
        if (extraTake < extraLength) {
            memmove(live->recoverySlots[slot].extraBytes,
                live->recoverySlots[slot].extraBytes + extraTake, extraLength - extraTake);
            live->recoverySlots[slot].extraLength = extraLength - extraTake;
            live->recoverySlots[slot].extraBytes[extraLength - extraTake] = '\0';
            free(live->recoverySlots[slot].bytes);
            live->recoverySlots[slot].bytes = NULL;
            live->recoverySlots[slot].length = 0u;
            c->outReason = live->recoverySlots[slot].reason;
            c->outOutcome = live->recoverySlots[slot].outcome;
            c->outInputId = live->recoverySlots[slot].inputId;
            c->outKind = live->recoverySlots[slot].kind;
            c->outModifiers = live->recoverySlots[slot].modifiers;
            c->outRepeat = live->recoverySlots[slot].repeatCount;
            c->outCompositionId = live->recoverySlots[slot].compositionId;
            c->outPhase = live->recoverySlots[slot].phase;
            c->outCursor16 = live->recoverySlots[slot].cursor16;
            c->outLength = length;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
    }
    c->outReason = live->recoverySlots[slot].reason;
    c->outOutcome = live->recoverySlots[slot].outcome;
    c->outInputId = live->recoverySlots[slot].inputId;
    c->outKind = live->recoverySlots[slot].kind;
    c->outModifiers = live->recoverySlots[slot].modifiers;
    c->outRepeat = live->recoverySlots[slot].repeatCount;
    c->outCompositionId = live->recoverySlots[slot].compositionId;
    c->outPhase = live->recoverySlots[slot].phase;
    c->outCursor16 = live->recoverySlots[slot].cursor16;
pop_record:
    free(live->recoverySlots[slot].bytes);
    free(live->recoverySlots[slot].extraBytes);
    memset(&live->recoverySlots[slot], 0, sizeof(live->recoverySlots[slot]));
    live->recoveryHead = (live->recoveryHead + 1u) %
        CJGUI_WINDOWS_RECOVERY_CAPACITY;
    live->recoveryCount -= 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_install_recovery(
    uint64_t token, uint32_t *outReason, uint32_t *outOutcome,
    uint64_t *outInputId, uint8_t *outBytes, uint32_t capacity,
    uint32_t *outLength, uint32_t *outKind, int64_t *outModifiers,
    uint32_t *outRepeat, uint64_t *outCompositionId, uint32_t *outPhase,
    uint32_t *outCursor16, uint8_t *outExtraBytes, uint32_t extraCapacity,
    uint32_t *outExtraLength) {
    if (!outReason || !outOutcome || !outInputId || !outLength)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsRecoveryCtx *ctx =
        (CjguiWindowsRecoveryCtx *)calloc(1u, sizeof(CjguiWindowsRecoveryCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->outBytes = (uint8_t *)calloc(capacity ? capacity : 1u, 1u);
    ctx->extraCapacity = extraCapacity;
    ctx->hasFullOut = (outKind && outModifiers && outRepeat && outCompositionId &&
        outPhase && outCursor16 && outExtraLength) ? 1u : 0u;
    if (ctx->hasFullOut) {
        ctx->outExtraBytes = (uint8_t *)calloc(extraCapacity ? extraCapacity : 1u, 1u);
        if (!ctx->outExtraBytes) {
            free(ctx->outBytes);
            free(ctx);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
    }
    ctx->capacity = capacity;
    if (!ctx->outBytes) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "install_rcv",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_recovery_proc, ctx,
        cjgui_windows_recovery_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outReason = ctx->outReason;
        *outOutcome = ctx->outOutcome;
        *outInputId = ctx->outInputId;
        *outLength = ctx->outLength;
        if (outKind) *outKind = ctx->outKind;
        if (outModifiers) *outModifiers = ctx->outModifiers;
        if (outRepeat) *outRepeat = ctx->outRepeat;
        if (outCompositionId) *outCompositionId = ctx->outCompositionId;
        if (outPhase) *outPhase = ctx->outPhase;
        if (outCursor16) *outCursor16 = ctx->outCursor16;
        if (outExtraLength) *outExtraLength = ctx->outExtraLength;
        if (outBytes && capacity && ctx->outLength)
            memcpy(outBytes, ctx->outBytes,
                ctx->outLength < capacity ? ctx->outLength : capacity);
        if (outExtraBytes && extraCapacity && ctx->outExtraLength)
            memcpy(outExtraBytes, ctx->outExtraBytes,
                ctx->outExtraLength < extraCapacity ? ctx->outExtraLength : extraCapacity);
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_recovery_free(ctx);
    return st;
}

/* v1 metadata: record, reason, outcome, input, binding, request, kind,
   modifiers, repeat, composition, phase, cursor16, main length, extra length,
   completed IME flags, session generation. ACK is idempotent after completion. */
typedef struct CjguiWindowsRecoveryV1Ctx {
    uint64_t meta[16];
    uint64_t ackId;
    uint8_t *bytes, *extra;
    uint32_t capacity, extraCapacity;
} CjguiWindowsRecoveryV1Ctx;
static void recovery_v1_free(void *raw) {
    CjguiWindowsRecoveryV1Ctx *c = raw;
    free(c->bytes); free(c->extra); free(c);
}
static CjguiInternalRendererStatus recovery_v1_proc(CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsRecoveryV1Ctx *c = raw;
    if (!s->recoveryCount) return CJGUI_INTERNAL_RENDERER_OK;
    uint32_t i = s->recoveryHead;
    if (c->ackId) {
        if (c->ackId < s->recoverySlots[i].recordId) return CJGUI_INTERNAL_RENDERER_OK;
        if (c->ackId != s->recoverySlots[i].recordId) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        free(s->recoverySlots[i].bytes); free(s->recoverySlots[i].extraBytes);
        memset(&s->recoverySlots[i], 0, sizeof(s->recoverySlots[i]));
        s->recoveryHead = (i + 1u) % CJGUI_WINDOWS_RECOVERY_CAPACITY;
        s->recoveryCount -= 1u;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (s->recoverySlots[i].length > c->capacity ||
        s->recoverySlots[i].extraLength > c->extraCapacity)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    c->meta[0] = s->recoverySlots[i].recordId;
    c->meta[1] = s->recoverySlots[i].reason; c->meta[2] = s->recoverySlots[i].outcome;
    c->meta[3] = s->recoverySlots[i].inputId; c->meta[4] = s->recoverySlots[i].bindingEpoch;
    c->meta[5] = s->recoverySlots[i].requestId; c->meta[6] = s->recoverySlots[i].kind;
    c->meta[7] = (uint64_t)s->recoverySlots[i].modifiers;
    c->meta[8] = s->recoverySlots[i].repeatCount; c->meta[9] = s->recoverySlots[i].compositionId;
    c->meta[10] = s->recoverySlots[i].phase; c->meta[11] = s->recoverySlots[i].cursor16;
    c->meta[12] = s->recoverySlots[i].length; c->meta[13] = s->recoverySlots[i].extraLength;
    c->meta[14] = s->recoverySlots[i].handledParts; c->meta[15] = s->sessionGeneration;
    if (c->meta[12]) memcpy(c->bytes, s->recoverySlots[i].bytes, (size_t)c->meta[12]);
    if (c->meta[13]) memcpy(c->extra, s->recoverySlots[i].extraBytes, (size_t)c->meta[13]);
    return CJGUI_INTERNAL_RENDERER_OK;
}
CjguiInternalRendererStatus cjgui_internal_renderer_peek_install_recovery_v1(
    uint64_t token, uint64_t *meta, uint8_t *bytes, uint32_t capacity,
    uint8_t *extra, uint32_t extraCapacity) {
    if (!meta || !bytes || !extra || capacity > 262144u || extraCapacity > 65536u)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsRecoveryV1Ctx *c = calloc(1u, sizeof(*c));
    if (!c) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    c->bytes = calloc(capacity ? capacity : 1u, 1u);
    c->extra = calloc(extraCapacity ? extraCapacity : 1u, 1u);
    c->capacity = capacity; c->extraCapacity = extraCapacity;
    if (!c->bytes || !c->extra) { recovery_v1_free(c); return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    uint64_t command = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "recovery_peek_v1",
        CJGUI_WINDOWS_CMD_GENERIC, recovery_v1_proc, c, recovery_v1_free,
        CJGUI_WINDOWS_CMD_TIMEOUT_MS, &command);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        memcpy(meta, c->meta, sizeof(c->meta));
        if (c->meta[12]) memcpy(bytes, c->bytes, (size_t)c->meta[12]);
        if (c->meta[13]) memcpy(extra, c->extra, (size_t)c->meta[13]);
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT && st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        recovery_v1_free(c);
    return st;
}
CjguiInternalRendererStatus cjgui_internal_renderer_ack_install_recovery_v1(uint64_t token, uint64_t recordId) {
    if (!recordId) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsRecoveryV1Ctx *c = calloc(1u, sizeof(*c));
    if (!c) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    c->ackId = recordId;
    uint64_t command = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "recovery_ack_v1",
        CJGUI_WINDOWS_CMD_GENERIC, recovery_v1_proc, c, recovery_v1_free,
        CJGUI_WINDOWS_CMD_TIMEOUT_MS, &command);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT && st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        recovery_v1_free(c);
    return st;
}

static int32_t window_number_impl(uint64_t token, int64_t *outNumber) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !s->hwnd) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (outNumber) *outNumber = (int64_t)(intptr_t)s->hwnd;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static int32_t set_composable_range_edit_delta_impl(uint64_t token, int32_t enabled) {
    return cjgui_win_find_session(token) ? (enabled == 0 || enabled == 1
        ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
}

static uint8_t source_install_pending_scalar_impl(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    return s ? (s->sourceInstallPending ? 1 : 0) : 0;
}

static uint64_t source_install_gated_inputs_impl(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    return s ? s->sourceInstallGatedInputs : 0u;
}

static int32_t probe_image_texture_impl(uint64_t token, uint64_t nodeId,
    int32_t *outFound, int32_t *outHasTexture, int32_t *outCacheKeyLength, int32_t *outFailed) {
    (void)nodeId;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (outFound) *outFound = 0;
    if (outHasTexture) *outHasTexture = 0;
    if (outCacheKeyLength) *outCacheKeyLength = 0;
    if (outFailed) *outFailed = 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus set_diagnostic_timing_impl(uint64_t token, uint32_t enabled) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    s->diagnosticTimingEnabled = enabled ? 1u : 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static const char *data_transfer_event_format_impl(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    return cjgui_win_require_session(s) == CJGUI_INTERNAL_RENDERER_OK ? "" : "";
}

static uint32_t data_transfer_event_binary_size_impl(uint64_t token,
    uint64_t eventId) {
    (void)eventId;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    return cjgui_win_require_session(s) == CJGUI_INTERNAL_RENDERER_OK ? 0u : 0u;
}

static CjguiInternalRendererStatus copy_data_transfer_event_binary_impl(
    uint64_t token, uint64_t eventId, uint8_t *outBytes, uint32_t capacity) {
    (void)eventId; (void)outBytes; (void)capacity;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    return owner == CJGUI_INTERNAL_RENDERER_OK
        ? CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED : owner;
}

static CjguiInternalRendererStatus prepare_composable_png_transfer_impl(
    uint64_t token, const char *resourceIdentity, const uint8_t *bytes, uint32_t length,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outDecodeMicros) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!resourceIdentity || !bytes || !outWidth || !outHeight || !outDecodeMicros)
        return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    *outWidth = 0u; *outHeight = 0u; *outDecodeMicros = 0u;
    size_t identityBytes = strnlen(resourceIdentity, 1025u);
    if (identityBytes == 0u || identityBytes > 1024u || length == 0u || length > 512u * 1024u)
        return length > 512u * 1024u ? CJGUI_INTERNAL_RENDERER_PNG_PAYLOAD_TOO_LARGE
            : CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    if (s->pendingPngTransferCount != 0u) return CJGUI_INTERNAL_RENDERER_PNG_QUEUE_BUDGET_EXCEEDED;
    uint8_t *decoded = (uint8_t *)malloc(1024u * 1024u);
    if (!decoded) return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED;
    uint64_t decodedBytes = 0u;
    LARGE_INTEGER start, finish, frequency;
    QueryPerformanceCounter(&start); QueryPerformanceFrequency(&frequency);
    int32_t decode = cjgui_windows_wic_decode_png_rgba8(bytes, length, 512u * 1024u,
        2048u, 2048u, 1024u * 1024u, decoded, 1024u * 1024u,
        outWidth, outHeight, &decodedBytes);
    QueryPerformanceCounter(&finish);
    if (frequency.QuadPart > 0 && finish.QuadPart >= start.QuadPart) {
        *outDecodeMicros = (uint64_t)((finish.QuadPart - start.QuadPart) * 1000000u /
            (uint64_t)frequency.QuadPart);
    }
    free(decoded);
    if (decode != CJGUI_WINDOWS_WIC_OK) {
        if (decode == CJGUI_WINDOWS_WIC_INVALID_PNG) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        if (decode == CJGUI_WINDOWS_WIC_DIMENSION_EXCEEDED) return CJGUI_INTERNAL_RENDERER_PNG_DIMENSION_EXCEEDED;
        if (decode == CJGUI_WINDOWS_WIC_BUDGET_EXCEEDED) return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED;
        return CJGUI_INTERNAL_RENDERER_PNG_DECODE_FAILED;
    }
    s->pendingPngTransferIdentity = cjgui_win_copy_valid_utf8(resourceIdentity, 1024u,
        NULL, &owner);
    if (!s->pendingPngTransferIdentity) return owner == CJGUI_INTERNAL_RENDERER_OK
        ? CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR : owner;
    s->pendingPngTransferCount = 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus finish_composable_png_transfer_impl(
    uint64_t token, const char *resourceIdentity, uint8_t accepted) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (accepted > 1u || !resourceIdentity || !s->pendingPngTransferCount ||
        !s->pendingPngTransferIdentity || strcmp(resourceIdentity, s->pendingPngTransferIdentity) != 0)
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    free(s->pendingPngTransferIdentity);
    s->pendingPngTransferIdentity = NULL;
    s->pendingPngTransferCount = 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus configure_shared_operation_impl(
    uint64_t token, uint32_t visibleRecordCount) {
    (void)visibleRecordCount;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    return owner == CJGUI_INTERNAL_RENDERER_OK ? CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED : owner;
}

static CjguiInternalRendererStatus set_shared_operation_title_impl(
    uint64_t token, uint32_t recordIndex, const char *title) {
    (void)recordIndex; (void)title;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    return owner == CJGUI_INTERNAL_RENDERER_OK ? CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED : owner;
}

static CjguiInternalRendererStatus set_shared_operation_state_impl(
    uint64_t token, const CjguiInternalRendererSharedOperationState *state) {
    (void)state;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    return owner == CJGUI_INTERNAL_RENDERER_OK ? CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED : owner;
}

static CjguiInternalRendererStatus configure_shared_form_impl(
    uint64_t token, uint32_t fieldCount) {
    (void)fieldCount;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    return owner == CJGUI_INTERNAL_RENDERER_OK ? CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED : owner;
}

static CjguiInternalRendererStatus set_shared_collection_row_impl(
    uint64_t token, uint32_t rowIndex, const char *title, uint8_t isSelected,
    uint32_t viewportStart, uint32_t totalRecordCount) {
    (void)rowIndex; (void)title; (void)isSelected; (void)viewportStart; (void)totalRecordCount;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    return owner == CJGUI_INTERNAL_RENDERER_OK ? CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED : owner;
}

static CjguiInternalRendererStatus set_shared_form_field_impl(
    uint64_t token, uint32_t fieldIndex, const char *label, const char *draftText,
    const char *validationError, uint32_t editorKind, uint8_t isFocused,
    uint32_t selectionStart, uint32_t selectionEnd) {
    (void)fieldIndex; (void)label; (void)draftText; (void)validationError;
    (void)editorKind; (void)isFocused; (void)selectionStart; (void)selectionEnd;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    return owner == CJGUI_INTERNAL_RENDERER_OK ? CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED : owner;
}

static CjguiInternalRendererStatus set_shared_form_status_impl(
    uint64_t token, const char *statusText) {
    (void)statusText;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    return owner == CJGUI_INTERNAL_RENDERER_OK ? CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED : owner;
}

static CjguiInternalRendererStatus configure_composable_command_menu_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t itemCount) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (projectionVersion == 0u || itemCount > 128u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    s->commandMenuProjectionVersion = projectionVersion;
    s->commandMenuPendingCount = itemCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus set_composable_command_menu_item_impl(
    uint64_t token, uint32_t itemIndex, const char *commandId, const char *title,
    const char *menuGroup, const char *shortcut, uint32_t menuSection, uint64_t focusScope,
    uint8_t enabled, uint8_t checked) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!commandId || !title || !menuGroup || !shortcut) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (itemIndex >= s->commandMenuPendingCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (strlen(commandId) == 0u || strlen(commandId) > 256u || strlen(title) > 1024u ||
        strlen(menuGroup) > 256u || strlen(shortcut) > 64u || enabled > 1u || checked > 1u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // 声明语义与 macOS 相同（校验后接受）；Windows 暂不投影到系统菜单栏，
    // 快捷键/命令调用沿用仓颉侧声明，此处不保存第二份业务真相。
    (void)menuSection;
    (void)focusScope;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus commit_composable_command_menu_impl(
    uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    s->commandMenuAcceptedCount = s->commandMenuPendingCount;
    s->commandMenuPendingCount = 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus configure_composable_data_transfer_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t itemCount) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (projectionVersion == 0u || itemCount > 256u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    s->dataTransferProjectionVersion = projectionVersion;
    s->dataTransferPendingCount = itemCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus set_composable_data_transfer_item_impl(
    uint64_t token, uint32_t itemIndex, const CjguiInternalRendererComposableDataTransferItem *item,
    const char *format, const char *payload, const char *sourceKind, const char *sourceIdentity) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!item || !format || !payload || !sourceKind || !sourceIdentity)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (itemIndex >= s->dataTransferPendingCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (strlen(format) == 0u || strlen(format) > 64u || strlen(payload) > 524288u ||
        strlen(sourceKind) > 64u || strlen(sourceIdentity) > 256u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // 与 macOS 相同口径校验后接受；Windows 尚未接入系统剪贴板/拖放事件。
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus set_composable_data_transfer_item_bytes_impl(
    uint64_t token, uint32_t itemIndex, const uint8_t *bytes, uint32_t length) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!bytes || length == 0u || length > 524288u) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (itemIndex >= s->dataTransferPendingCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus set_composable_context_menu_guard_impl(
    uint64_t token, uint64_t sceneVersion, uint64_t layerScope, uint64_t requestId,
    uint64_t layerNodeId, int64_t resourceId, uint32_t nodeKind, int64_t x, int64_t y,
    int64_t width, int64_t height, uint32_t enabled) {
    (void)sceneVersion; (void)layerScope; (void)requestId; (void)layerNodeId; (void)resourceId;
    (void)nodeKind; (void)x; (void)y; (void)width; (void)height; (void)enabled;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    // 具名缺口：Windows 尚未实现原生 context-menu 外部点击守卫；仓颉侧
    // 按设计在失败时结束该次右键请求（native_guard_install_failed），不误报已安装。
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}

static CjguiInternalRendererStatus configure_shared_collection_form_impl(
    uint64_t token, uint32_t fieldCount, uint32_t visibleRecordCount) {
    (void)fieldCount; (void)visibleRecordCount;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}

static CjguiInternalRendererStatus set_shared_collection_filter_impl(
    uint64_t token, const char *filterText) {
    (void)filterText;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_hold_next_composable_present(
    uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    // 内部测试缝：Windows 正常侧车不编译测试门，明确拒绝而非伪装已挂起。
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}

// ---- 链接缺口收尾（第 2 轮：3 个漏网符号） ----

int64_t cjgui_internal_renderer_data_transfer_event_expected_owner_version(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return -1;
    return -1; // 未接入系统剪贴板/拖放：无待决数据转移的期望版本。
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_resolve_pending_composable_present(
    uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    // 内部测试缝：正常侧车不含测试门，明确拒绝而非伪装已解决挂起。
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}
