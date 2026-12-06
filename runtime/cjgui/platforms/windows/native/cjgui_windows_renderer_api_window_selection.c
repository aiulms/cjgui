/* cjgui_windows_renderer_api_window_selection.c -- C ABI 封送层（Windows renderer 生产单元）
   窗口/激活/标题/关闭/捕获/视口/几何/恢复选区/pumped 指针/预览装饰/手势 */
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

static CjguiInternalRendererStatus activate_window_impl(uint64_t token); /* forward, L16302 */
static CjguiInternalRendererStatus set_window_title_impl(uint64_t token, const char *title); /* forward, L16330 */
static int32_t declare_input_caret_impl(uint64_t token, int64_t nodeId,
    double x, double y, double width, double height); /* forward, L16368 */
static CjguiInternalRendererStatus request_close_impl(uint64_t token); /* forward, L16784 */
static CjguiInternalRendererStatus cancel_composable_pointer_capture_impl(
    uint64_t token); /* forward, L19808 */
static CjguiInternalRendererStatus cancel_composable_pointer_capture_epoch_impl(
    uint64_t token, uint64_t gestureEpoch); /* forward, L19817 */
static CjguiInternalRendererStatus cancel_composable_pointer_capture_gesture_key_impl(
    uint64_t token, uint64_t appInstance, uint64_t componentInstance,
    uint64_t surfaceGeneration, int64_t pointerId, uint64_t gestureEpoch); /* forward, L20017 */


static CjguiInternalRendererStatus pumped_pointer_geometry_impl(
    uint64_t token, CjguiInternalRendererPointerEventGeometry *outGeometry) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outGeometry) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outGeometry = s->lastPointerGeometry;
    memset(&s->lastPointerGeometry, 0, sizeof(s->lastPointerGeometry));
    return CJGUI_INTERNAL_RENDERER_OK;
}

static int32_t owner_consumed_pointer_coordinate_lifetime_impl(
    uint64_t token, uint64_t *outSessionGeneration, uint64_t *outCoordinateEpoch) {
    if (outSessionGeneration) *outSessionGeneration = 0u;
    if (outCoordinateEpoch) *outCoordinateEpoch = 0u;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK ||
        !outSessionGeneration || !outCoordinateEpoch) return 0;
    if (s->lastPumpedSessionGeneration != s->sessionGeneration ||
        s->lastPumpedCoordinateEpoch != s->coordinateEpoch) {
        s->lastPumpedSessionGeneration = 0u;
        s->lastPumpedCoordinateEpoch = 0u;
        return 0;
    }
    *outSessionGeneration = s->lastPumpedSessionGeneration;
    *outCoordinateEpoch = s->lastPumpedCoordinateEpoch;
    s->lastPumpedSessionGeneration = 0u;
    s->lastPumpedCoordinateEpoch = 0u;
    return 1;
}

static const char *form_event_text_impl(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    return cjgui_win_require_session(s) == CJGUI_INTERNAL_RENDERER_OK && s->formEventText
        ? s->formEventText : "";
}


static CjguiInternalRendererStatus cjgui_windows_acknowledge_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsU64Ctx *c = (CjguiWindowsU64Ctx *)raw;
    return cjgui_win_acknowledge_present_impl(c->token, c->value);
}

CjguiInternalRendererStatus cjgui_internal_renderer_acknowledge_present(
    uint64_t token, uint64_t ticketId) {
    return cjgui_win_acknowledge_present_impl(token, ticketId);
}


static CjguiInternalRendererStatus cjgui_windows_activate_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTokenCtx *c = (CjguiWindowsTokenCtx *)raw;
    return activate_window_impl(c->token);
}

CjguiInternalRendererStatus cjgui_internal_renderer_activate_window(uint64_t token) {
    CjguiWindowsTokenCtx *ctx =
        (CjguiWindowsTokenCtx *)calloc(1u, sizeof(CjguiWindowsTokenCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "activate",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_activate_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsTitleCtx {
    uint64_t token;
    char *title;
} CjguiWindowsTitleCtx;

static void cjgui_windows_title_free(void *raw) {
    CjguiWindowsTitleCtx *c = (CjguiWindowsTitleCtx *)raw;
    if (!c) return;
    free(c->title);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_title_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTitleCtx *c = (CjguiWindowsTitleCtx *)raw;
    return set_window_title_impl(c->token, c->title);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_window_title(
    uint64_t token, const char *title) {
    CjguiWindowsTitleCtx *ctx =
        (CjguiWindowsTitleCtx *)calloc(1u, sizeof(CjguiWindowsTitleCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->title = cjgui_win_dup_string(title);
    if (title && !ctx->title) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "set_title",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_title_proc, ctx,
        cjgui_windows_title_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_title_free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_request_close_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTokenCtx *c = (CjguiWindowsTokenCtx *)raw;
    return request_close_impl(c->token);
}

CjguiInternalRendererStatus cjgui_internal_renderer_request_close(uint64_t token) {
    CjguiWindowsTokenCtx *ctx =
        (CjguiWindowsTokenCtx *)calloc(1u, sizeof(CjguiWindowsTokenCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "request_close",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_request_close_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_cancel_capture_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTokenCtx *c = (CjguiWindowsTokenCtx *)raw;
    return cancel_composable_pointer_capture_impl(c->token);
}

CjguiInternalRendererStatus cjgui_internal_renderer_cancel_composable_pointer_capture(
    uint64_t token) {
    CjguiWindowsTokenCtx *ctx =
        (CjguiWindowsTokenCtx *)calloc(1u, sizeof(CjguiWindowsTokenCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "cancel_capture",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_cancel_capture_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_cancel_epoch_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsU64Ctx *c = (CjguiWindowsU64Ctx *)raw;
    return cancel_composable_pointer_capture_epoch_impl(c->token, c->value);
}

CjguiInternalRendererStatus cjgui_internal_renderer_cancel_composable_pointer_capture_epoch(
    uint64_t token, uint64_t gestureEpoch) {
    CjguiWindowsU64Ctx *ctx =
        (CjguiWindowsU64Ctx *)calloc(1u, sizeof(CjguiWindowsU64Ctx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->value = gestureEpoch;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "cancel_epoch",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_cancel_epoch_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsGestureKeyCtx {
    uint64_t token;
    uint64_t appInstance;
    uint64_t componentInstance;
    uint64_t surfaceGeneration;
    int64_t pointerId;
    uint64_t gestureEpoch;
} CjguiWindowsGestureKeyCtx;

static CjguiInternalRendererStatus cjgui_windows_cancel_key_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsGestureKeyCtx *c = (CjguiWindowsGestureKeyCtx *)raw;
    return cancel_composable_pointer_capture_gesture_key_impl(c->token,
        c->appInstance, c->componentInstance, c->surfaceGeneration,
        c->pointerId, c->gestureEpoch);
}

CjguiInternalRendererStatus cjgui_internal_renderer_cancel_composable_pointer_capture_gesture_key(
    uint64_t token, uint64_t appInstance, uint64_t componentInstance,
    uint64_t surfaceGeneration, int64_t pointerId, uint64_t gestureEpoch) {
    CjguiWindowsGestureKeyCtx *ctx =
        (CjguiWindowsGestureKeyCtx *)calloc(1u, sizeof(CjguiWindowsGestureKeyCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->appInstance = appInstance;
    ctx->componentInstance = componentInstance;
    ctx->surfaceGeneration = surfaceGeneration;
    ctx->pointerId = pointerId;
    ctx->gestureEpoch = gestureEpoch;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "cancel_key",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_cancel_key_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsViewportCtx {
    uint64_t token;
    CjguiInternalRendererViewport viewport;
} CjguiWindowsViewportCtx;

static CjguiInternalRendererStatus cjgui_windows_viewport_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsViewportCtx *c = (CjguiWindowsViewportCtx *)raw;
    return cjgui_win_composable_viewport_impl(c->token, &c->viewport);
}

CjguiInternalRendererStatus cjgui_internal_renderer_composable_viewport(
    uint64_t token, CjguiInternalRendererViewport *outViewport) {
    if (!outViewport) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsViewportCtx *ctx =
        (CjguiWindowsViewportCtx *)calloc(1u, sizeof(CjguiWindowsViewportCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "viewport",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_viewport_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outViewport = ctx->viewport;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsGeometryCtx {
    uint64_t token;
    uint64_t projectionVersion;
    uint32_t nodeIndex;
    CjguiInternalRendererComposableGeometry geometry;
    int hasGeometry;
} CjguiWindowsGeometryCtx;

static CjguiInternalRendererStatus cjgui_windows_geometry_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsGeometryCtx *c = (CjguiWindowsGeometryCtx *)raw;
    return cjgui_win_set_composable_scene_geometry_impl(c->token, c->projectionVersion,
        c->nodeIndex, c->hasGeometry ? &c->geometry : NULL);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_scene_geometry(
    uint64_t token, uint64_t projectionVersion, uint32_t nodeIndex,
    const CjguiInternalRendererComposableGeometry *geometry) {
    CjguiWindowsGeometryCtx *ctx =
        (CjguiWindowsGeometryCtx *)calloc(1u, sizeof(CjguiWindowsGeometryCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->projectionVersion = projectionVersion;
    ctx->nodeIndex = nodeIndex;
    if (geometry) {
        ctx->geometry = *geometry;
        ctx->hasGeometry = 1;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "set_geometry",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_geometry_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}


typedef struct CjguiWindowsInstallCtx {
    uint64_t token;
    uint64_t nodeId;
    int64_t resourceId;
    uint64_t sceneVersion;
    uint64_t bindingEpoch;
    uint64_t requestId;
    uint64_t deadlineNs;
    char *expectedValue;
    uint32_t selectionStart;
    uint32_t selectionEnd;
    uint32_t outSelectionStart;
    uint32_t outSelectionEnd;
    uint8_t outDeferred;
} CjguiWindowsInstallCtx;

static void cjgui_windows_install_free(void *raw) {
    CjguiWindowsInstallCtx *c = (CjguiWindowsInstallCtx *)raw;
    if (!c) return;
    free(c->expectedValue);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_install_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsInstallCtx *c = (CjguiWindowsInstallCtx *)raw;
    return cjgui_win_install_owned_source_selection_impl(c->token, c->nodeId,
        c->resourceId, c->sceneVersion, c->bindingEpoch, c->requestId,
        c->deadlineNs, c->expectedValue, c->selectionStart, c->selectionEnd,
        &c->outSelectionStart, &c->outSelectionEnd, &c->outDeferred);
}

CjguiInternalRendererStatus cjgui_internal_renderer_install_owned_source_selection(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint64_t sceneVersion,
    uint64_t bindingEpoch, uint64_t requestId, uint64_t deadlineNs,
    const char *expectedValue, uint32_t selectionStart, uint32_t selectionEnd,
    uint32_t *outSelectionStart, uint32_t *outSelectionEnd, uint8_t *outDeferred) {
    if (!outSelectionStart || !outSelectionEnd || !outDeferred)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0u;
    *outSelectionEnd = 0u;
    *outDeferred = 0u;
    CjguiWindowsInstallCtx *ctx =
        (CjguiWindowsInstallCtx *)calloc(1u, sizeof(CjguiWindowsInstallCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->resourceId = resourceId;
    ctx->sceneVersion = sceneVersion;
    ctx->bindingEpoch = bindingEpoch;
    ctx->requestId = requestId;
    ctx->deadlineNs = deadlineNs;
    ctx->expectedValue = cjgui_win_dup_string(expectedValue);
    if (expectedValue && !ctx->expectedValue) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    ctx->selectionStart = selectionStart;
    ctx->selectionEnd = selectionEnd;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "install_owned",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_install_proc, ctx,
        cjgui_windows_install_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    // PRESENT_PENDING is a completed installation attempt whose outDeferred
    // fact keeps the same common request alive. It is not a dispatch timeout:
    // ctx is still caller-owned here, and no proxy/range was installed.
    if (st == CJGUI_INTERNAL_RENDERER_OK || st == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
        *outSelectionStart = ctx->outSelectionStart;
        *outSelectionEnd = ctx->outSelectionEnd;
        *outDeferred = ctx->outDeferred;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_install_free(ctx);
    return st;
}

typedef struct CjguiWindowsRestoreCtx {
    uint64_t token;
    uint64_t nodeId;
    int64_t resourceId;
    uint32_t nodeKind;
    uint64_t sceneVersion;
    char *expectedValue;
    uint32_t selectionStart;
    uint32_t selectionEnd;
    uint32_t outSelectionStart;
    uint32_t outSelectionEnd;
    uint64_t paintRequestId, paintBindingEpoch;
    uint8_t paintInline;
    uint64_t paintFacts[10];
} CjguiWindowsRestoreCtx;

static void cjgui_windows_restore_free(void *raw) {
    CjguiWindowsRestoreCtx *c = (CjguiWindowsRestoreCtx *)raw;
    if (!c) return;
    free(c->expectedValue);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_restore_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsRestoreCtx *c = (CjguiWindowsRestoreCtx *)raw;
    if (c->paintRequestId && (!s || !c->paintBindingEpoch ||
        c->paintBindingEpoch != s->ownedTextSessionBindingEpoch))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiInternalRendererStatus st = cjgui_win_restore_composable_selection_impl(c->token, c->nodeId,
        c->resourceId, c->nodeKind, c->sceneVersion, c->expectedValue,
        c->selectionStart, c->selectionEnd, &c->outSelectionStart,
        &c->outSelectionEnd);
    if (st == CJGUI_INTERNAL_RENDERER_OK && c->paintRequestId) {
        const uint64_t facts[10] = {c->paintRequestId, 0u, s->sessionGeneration,
            s->ownedTextSessionBindingEpoch, s->acceptedScene.version, s->focusedNodeId,
            (uint64_t)s->focusedResourceId, s->focusedNodeKind,
            c->outSelectionStart, c->outSelectionEnd};
        memcpy(c->paintFacts, facts, sizeof(facts));
        if (c->paintInline) {
            EnterCriticalSection(&cjgui_win_g_sessionLock);
            c->paintFacts[1] = ++s->cmdNextId;
            if (!c->paintFacts[1]) c->paintFacts[1] = ++s->cmdNextId;
            LeaveCriticalSection(&cjgui_win_g_sessionLock);
        }
    }
    return st;
}

static CjguiInternalRendererStatus windows_restore_dispatch(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *expectedValue, uint32_t selectionStart,
    uint32_t selectionEnd, uint32_t *outSelectionStart, uint32_t *outSelectionEnd,
    uint64_t paintBinding, uint64_t paintRequest, uint64_t *outFacts) {
    if (!outSelectionStart || !outSelectionEnd)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsRestoreCtx *ctx =
        (CjguiWindowsRestoreCtx *)calloc(1u, sizeof(CjguiWindowsRestoreCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->resourceId = resourceId;
    ctx->nodeKind = nodeKind;
    ctx->sceneVersion = sceneVersion;
    ctx->expectedValue = cjgui_win_dup_string(expectedValue);
    if (expectedValue && !ctx->expectedValue) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    ctx->selectionStart = selectionStart;
    ctx->selectionEnd = selectionEnd;
    ctx->paintBindingEpoch = paintBinding;
    ctx->paintRequestId = paintRequest;
    CjguiWindowsRendererSession *route = cjgui_win_find_session(token);
    ctx->paintInline = paintRequest && route && GetCurrentThreadId() == route->pumpThreadId;
    uint64_t cmdId = 0u, completedCommandId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync_with_completed(token, "restore_sel",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_restore_proc, ctx,
        cjgui_windows_restore_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId,
        paintRequest ? &completedCommandId : NULL);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outSelectionStart = ctx->outSelectionStart;
        *outSelectionEnd = ctx->outSelectionEnd;
        if (outFacts) {
            if (completedCommandId) ctx->paintFacts[1] = completedCommandId;
            memcpy(outFacts, ctx->paintFacts, sizeof(ctx->paintFacts));
        }
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_restore_free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_restore_composable_selection(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *expectedValue, uint32_t selectionStart,
    uint32_t selectionEnd, uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    return windows_restore_dispatch(token, nodeId, resourceId, nodeKind, sceneVersion,
        expectedValue, selectionStart, selectionEnd, outSelectionStart, outSelectionEnd, 0u, 0u, NULL);
}

CjguiInternalRendererStatus cjgui_internal_renderer_restore_composable_selection_paint_result(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *expectedValue, uint32_t selectionStart,
    uint32_t selectionEnd, uint64_t bindingEpoch, uint64_t requestId, uint64_t *outFacts) {
    if (!outFacts || !bindingEpoch || !requestId) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outFacts, 0, 10u * sizeof(*outFacts));
    uint32_t start = 0u, end = 0u;
    return windows_restore_dispatch(token, nodeId, resourceId, nodeKind, sceneVersion,
        expectedValue, selectionStart, selectionEnd, &start, &end, bindingEpoch, requestId, outFacts);
}

/* Context for reading the accepted owned multiline viewport on the window's
   own thread. Only scalars cross the dispatch boundary. */
typedef struct CjguiWindowsMultilineViewportCtx {
    uint64_t scene;
    uint64_t nodeId;
    int64_t resourceId;
    uint64_t bindingEpoch;
    uint8_t available;
    double offset;
    double extent;
    double content;
} CjguiWindowsMultilineViewportCtx;

static void cjgui_windows_multiline_viewport_free(void *raw) {
    free(raw);
}

static CjguiInternalRendererStatus cjgui_windows_multiline_viewport_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsMultilineViewportCtx *c = (CjguiWindowsMultilineViewportCtx *)raw;
    c->available = 0u;
    if (!s || s->retiring) return CJGUI_INTERNAL_RENDERER_OK;
    if (c->scene == 0u || s->acceptedScene.version != c->scene) return CJGUI_INTERNAL_RENDERER_OK;
    if (c->bindingEpoch == 0u || s->ownedTextSessionBindingEpoch != c->bindingEpoch)
        return CJGUI_INTERNAL_RENDERER_OK;
    if (s->ownedTextSessionNodeId != c->nodeId ||
        s->ownedTextSessionResourceId != c->resourceId ||
        s->ownedTextSessionNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        return CJGUI_INTERNAL_RENDERER_OK;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, c->nodeId);
    if (!node || node->node.resourceId != c->resourceId ||
        node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        return CJGUI_INTERNAL_RENDERER_OK;
    if (!node->textLayout || node->node.height <= 0.0) return CJGUI_INTERNAL_RENDERER_OK;
    DWRITE_TEXT_METRICS metrics = {0};
    if (FAILED(IDWriteTextLayout_GetMetrics(node->textLayout, &metrics)))
        return CJGUI_INTERNAL_RENDERER_OK;
    c->offset = node->multilineScrollY;
    c->extent = node->node.height;
    c->content = (double)metrics.height;
    c->available = 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* Read-only viewport of the accepted owned multiline node, marshalled onto the
   renderer's own window thread like every other scalar read: the caller never
   touches acceptedScene or DWrite state. A stale scene, binding, node or layout
   is "no observation"; a node at the top is a valid zero. */
uint8_t cjgui_internal_renderer_owned_multiline_viewport(uint64_t session, uint64_t scene,
    uint64_t nodeId, int64_t resource, uint64_t binding, double *offset, double *extent,
    double *content) {
    if (!offset || !extent || !content) return 0;
    CjguiWindowsMultilineViewportCtx *ctx =
        (CjguiWindowsMultilineViewportCtx *)calloc(1u, sizeof(CjguiWindowsMultilineViewportCtx));
    if (!ctx) return 0;
    ctx->scene = scene;
    ctx->nodeId = nodeId;
    ctx->resourceId = resource;
    ctx->bindingEpoch = binding;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(session, "read_multiline_viewport",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_multiline_viewport_proc, ctx,
        cjgui_windows_multiline_viewport_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    uint8_t available = 0u;
    if (st == CJGUI_INTERNAL_RENDERER_OK && ctx->available) {
        *offset = ctx->offset;
        *extent = ctx->extent;
        *content = ctx->content;
        available = 1u;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_multiline_viewport_free(ctx);
    return available;
}

static CjguiInternalRendererStatus cjgui_windows_read_sel_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsRestoreCtx *c = (CjguiWindowsRestoreCtx *)raw;
    return cjgui_win_read_composable_selection_impl(c->token, c->nodeId, c->resourceId,
        c->nodeKind, c->sceneVersion, c->expectedValue, &c->outSelectionStart,
        &c->outSelectionEnd);
}

CjguiInternalRendererStatus cjgui_internal_renderer_read_composable_selection(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *expectedValue, uint32_t *outSelectionStart,
    uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsRestoreCtx *ctx =
        (CjguiWindowsRestoreCtx *)calloc(1u, sizeof(CjguiWindowsRestoreCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->resourceId = resourceId;
    ctx->nodeKind = nodeKind;
    ctx->sceneVersion = sceneVersion;
    ctx->expectedValue = cjgui_win_dup_string(expectedValue);
    if (expectedValue && !ctx->expectedValue) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "read_sel",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_read_sel_proc, ctx,
        cjgui_windows_restore_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outSelectionStart = ctx->outSelectionStart;
        *outSelectionEnd = ctx->outSelectionEnd;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_restore_free(ctx);
    return st;
}

typedef struct CjguiWindowsOwnedSessionCtx {
    uint64_t token;
    uint64_t nodeId;
    int64_t resourceId;
    uint32_t nodeKind;
    uint64_t bindingEpoch;
    uint32_t enabled;
} CjguiWindowsOwnedSessionCtx;

static CjguiInternalRendererStatus cjgui_windows_owned_session_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsOwnedSessionCtx *c = (CjguiWindowsOwnedSessionCtx *)raw;
    return cjgui_win_set_composable_owned_text_session_impl(c->token, c->nodeId,
        c->resourceId, c->nodeKind, c->bindingEpoch, c->enabled);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_owned_text_session(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t bindingEpoch, uint32_t enabled) {
    CjguiWindowsOwnedSessionCtx *ctx =
        (CjguiWindowsOwnedSessionCtx *)calloc(1u, sizeof(CjguiWindowsOwnedSessionCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->resourceId = resourceId;
    ctx->nodeKind = nodeKind;
    ctx->bindingEpoch = bindingEpoch;
    ctx->enabled = enabled;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "owned_session",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_owned_session_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_recover_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsRestoreCtx *c = (CjguiWindowsRestoreCtx *)raw;
    return cjgui_win_recover_active_text_proxy_impl(c->token, c->nodeId, c->resourceId,
        c->nodeKind, c->expectedValue, &c->outSelectionStart,
        &c->outSelectionEnd);
}

CjguiInternalRendererStatus cjgui_internal_renderer_recover_active_text_proxy(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    const char *acceptedValue, uint32_t *outSelectionStart,
    uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsRestoreCtx *ctx =
        (CjguiWindowsRestoreCtx *)calloc(1u, sizeof(CjguiWindowsRestoreCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->resourceId = resourceId;
    ctx->nodeKind = nodeKind;
    ctx->expectedValue = cjgui_win_dup_string(acceptedValue);
    if (acceptedValue && !ctx->expectedValue) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "recover_proxy",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_recover_proc, ctx,
        cjgui_windows_restore_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outSelectionStart = ctx->outSelectionStart;
        *outSelectionEnd = ctx->outSelectionEnd;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_restore_free(ctx);
    return st;
}

typedef struct CjguiWindowsReanchorCtx {
    uint64_t token;
    uint64_t nodeId;
    int64_t resourceId;
    uint32_t nodeKind;
    uint64_t sceneVersion;
    char *baseText;
    uint32_t replacementStart16;
    uint32_t replacementLength16;
    uint32_t outMechanism;
    uint32_t outMarkedStart16;
    uint32_t outMarkedLength16;
    uint32_t outInnerStart16;
    uint32_t outInnerEnd16;
} CjguiWindowsReanchorCtx;

static void cjgui_windows_reanchor_free(void *raw) {
    CjguiWindowsReanchorCtx *c = (CjguiWindowsReanchorCtx *)raw;
    if (!c) return;
    free(c->baseText);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_reanchor_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsReanchorCtx *c = (CjguiWindowsReanchorCtx *)raw;
    return cjgui_win_reanchor_composition_impl(c->token, c->nodeId, c->resourceId,
        c->nodeKind, c->sceneVersion, c->baseText, c->replacementStart16,
        c->replacementLength16, &c->outMechanism, &c->outMarkedStart16,
        &c->outMarkedLength16, &c->outInnerStart16, &c->outInnerEnd16);
}

CjguiInternalRendererStatus cjgui_internal_renderer_reanchor_composition(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *newBaseText, uint32_t replacementStart16,
    uint32_t replacementLength16, uint32_t *outMechanism,
    uint32_t *outMarkedStart16, uint32_t *outMarkedLength16,
    uint32_t *outInnerStart16, uint32_t *outInnerEnd16) {
    if (!outMechanism || !outMarkedStart16 || !outMarkedLength16 ||
        !outInnerStart16 || !outInnerEnd16)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsReanchorCtx *ctx =
        (CjguiWindowsReanchorCtx *)calloc(1u, sizeof(CjguiWindowsReanchorCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->resourceId = resourceId;
    ctx->nodeKind = nodeKind;
    ctx->sceneVersion = sceneVersion;
    ctx->baseText = cjgui_win_dup_string(newBaseText);
    if (newBaseText && !ctx->baseText) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    ctx->replacementStart16 = replacementStart16;
    ctx->replacementLength16 = replacementLength16;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "reanchor",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_reanchor_proc, ctx,
        cjgui_windows_reanchor_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outMechanism = ctx->outMechanism;
        *outMarkedStart16 = ctx->outMarkedStart16;
        *outMarkedLength16 = ctx->outMarkedLength16;
        *outInnerStart16 = ctx->outInnerStart16;
        *outInnerEnd16 = ctx->outInnerEnd16;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_reanchor_free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_arm_reanchor_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsReanchorCtx *c = (CjguiWindowsReanchorCtx *)raw;
    return cjgui_win_arm_composition_reanchor_impl(c->token, c->nodeId, c->resourceId,
        c->nodeKind, c->baseText, c->replacementStart16,
        c->replacementLength16);
}

CjguiInternalRendererStatus cjgui_internal_renderer_arm_composition_reanchor(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    const char *baseText, uint32_t replacementStart16,
    uint32_t replacementLength16) {
    CjguiWindowsReanchorCtx *ctx =
        (CjguiWindowsReanchorCtx *)calloc(1u, sizeof(CjguiWindowsReanchorCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->resourceId = resourceId;
    ctx->nodeKind = nodeKind;
    ctx->baseText = cjgui_win_dup_string(baseText);
    if (baseText && !ctx->baseText) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    ctx->replacementStart16 = replacementStart16;
    ctx->replacementLength16 = replacementLength16;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "arm_reanchor",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_arm_reanchor_proc, ctx,
        cjgui_windows_reanchor_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_reanchor_free(ctx);
    return st;
}

typedef struct CjguiWindowsCancelCompCtx {
    uint64_t token;
    int32_t result;
    int32_t outHadMarked;
    int32_t outCancelReturned;
} CjguiWindowsCancelCompCtx;

static CjguiInternalRendererStatus cjgui_windows_cancel_comp_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsCancelCompCtx *c = (CjguiWindowsCancelCompCtx *)raw;
    c->result = cjgui_win_cancel_composition_impl(c->token, &c->outHadMarked,
        &c->outCancelReturned);
    return (CjguiInternalRendererStatus)c->result;
}

int32_t cjgui_internal_renderer_cancel_composition(uint64_t token,
    int32_t *outHadMarked, int32_t *outCancelReturned) {
    if (!outHadMarked || !outCancelReturned)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsCancelCompCtx *ctx =
        (CjguiWindowsCancelCompCtx *)calloc(1u, sizeof(CjguiWindowsCancelCompCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "cancel_comp",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_cancel_comp_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    int32_t result = (int32_t)st;
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outHadMarked = ctx->outHadMarked;
        *outCancelReturned = ctx->outCancelReturned;
        result = ctx->result;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return result;
}

typedef struct CjguiWindowsCaretCtx {
    uint64_t token;
    int64_t nodeId;
    double x;
    double y;
    double width;
    double height;
} CjguiWindowsCaretCtx;

static CjguiInternalRendererStatus cjgui_windows_caret_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsCaretCtx *c = (CjguiWindowsCaretCtx *)raw;
    return (CjguiInternalRendererStatus)declare_input_caret_impl(c->token,
        c->nodeId, c->x, c->y, c->width, c->height);
}

int32_t cjgui_internal_renderer_declare_input_caret(uint64_t token, int64_t nodeId,
    double x, double y, double width, double height) {
    CjguiWindowsCaretCtx *ctx =
        (CjguiWindowsCaretCtx *)calloc(1u, sizeof(CjguiWindowsCaretCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->x = x;
    ctx->y = y;
    ctx->width = width;
    ctx->height = height;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "declare_caret",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_caret_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return (int32_t)st;
}

typedef struct CjguiWindowsPumpedGeomCtx {
    uint64_t token;
    CjguiInternalRendererPointerEventGeometry geometry;
} CjguiWindowsPumpedGeomCtx;

static CjguiInternalRendererStatus cjgui_windows_pumped_geom_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsPumpedGeomCtx *c = (CjguiWindowsPumpedGeomCtx *)raw;
    return pumped_pointer_geometry_impl(c->token, &c->geometry);
}

CjguiInternalRendererStatus cjgui_internal_renderer_pumped_pointer_geometry(
    uint64_t token, CjguiInternalRendererPointerEventGeometry *outGeometry) {
    if (!outGeometry) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsPumpedGeomCtx *ctx =
        (CjguiWindowsPumpedGeomCtx *)calloc(1u, sizeof(CjguiWindowsPumpedGeomCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "pumped_geom",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_pumped_geom_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outGeometry = ctx->geometry;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsConsumedLifetimeCtx {
    uint64_t token;
    int32_t result;
    uint64_t outSessionGeneration;
    uint64_t outCoordinateEpoch;
} CjguiWindowsConsumedLifetimeCtx;

static CjguiInternalRendererStatus cjgui_windows_consumed_lifetime_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsConsumedLifetimeCtx *c = (CjguiWindowsConsumedLifetimeCtx *)raw;
    c->result = owner_consumed_pointer_coordinate_lifetime_impl(c->token,
        &c->outSessionGeneration, &c->outCoordinateEpoch);
    return CJGUI_INTERNAL_RENDERER_OK;
}

int32_t cjgui_internal_renderer_owner_consumed_pointer_coordinate_lifetime(
    uint64_t token, uint64_t *outSessionGeneration, uint64_t *outCoordinateEpoch) {
    if (!outSessionGeneration || !outCoordinateEpoch) return 0;
    CjguiWindowsConsumedLifetimeCtx *ctx =
        (CjguiWindowsConsumedLifetimeCtx *)calloc(1u, sizeof(CjguiWindowsConsumedLifetimeCtx));
    if (!ctx) return 0;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "consumed_life",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_consumed_lifetime_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    int32_t result = 0;
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outSessionGeneration = ctx->outSessionGeneration;
        *outCoordinateEpoch = ctx->outCoordinateEpoch;
        result = ctx->result;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return result;
}

typedef struct CjguiWindowsConsumedFifoCtx {
    uint64_t token, generation, binding, first, last, previous;
    uint32_t phase;
    int result;
} CjguiWindowsConsumedFifoCtx;

static CjguiInternalRendererStatus cjgui_windows_consumed_fifo_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsConsumedFifoCtx *c = (CjguiWindowsConsumedFifoCtx *)raw;
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK ||
        s->lastPointerFifoGeneration != s->sessionGeneration ||
        s->lastPointerFifoCoordinate != s->coordinateEpoch ||
        !s->lastPointerFifoBinding || !s->lastPointerFifoSequence ||
        (s->lastPointerFifoPhase != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN &&
         s->lastPointerFifoPhase != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE &&
         s->lastPointerFifoPhase != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END &&
         s->lastPointerFifoPhase != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL)) {
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    c->generation = s->lastPointerFifoGeneration;
    c->binding = s->lastPointerFifoBinding;
    c->first = c->last = s->lastPointerFifoSequence;
    c->previous = c->first - 1u;
    c->phase = s->lastPointerFifoPhase;
    c->result = 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* Existing private ABI: the tuple belongs to the event actually consumed,
   never to the latest raw mouse state. No public event/POD extension. */
int cjgui_internal_renderer_owner_consumed_pointer_fifo(uint64_t token,
    uint64_t *generation, uint64_t *binding, uint64_t *first, uint64_t *last,
    uint64_t *previous, uint32_t *phase) {
    if (generation) *generation = 0u;
    if (binding) *binding = 0u;
    if (first) *first = 0u;
    if (last) *last = 0u;
    if (previous) *previous = 0u;
    if (phase) *phase = 0u;
    if (!generation || !binding || !first || !last || !previous || !phase) return 0;
    CjguiWindowsConsumedFifoCtx *ctx = (CjguiWindowsConsumedFifoCtx *)calloc(1u, sizeof(*ctx));
    if (!ctx) return 0;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "consumed_fifo",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_consumed_fifo_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    int result = 0;
    if (st == CJGUI_INTERNAL_RENDERER_OK && ctx->result) {
        *generation = ctx->generation; *binding = ctx->binding;
        *first = ctx->first; *last = ctx->last; *previous = ctx->previous; *phase = ctx->phase;
        result = 1;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return result;
}

typedef struct CjguiWindowsFormTextCtx {
    uint64_t token;
    const char *leased;
} CjguiWindowsFormTextCtx;

static CjguiInternalRendererStatus cjgui_windows_form_text_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsFormTextCtx *c = (CjguiWindowsFormTextCtx *)raw;
    const char *live = form_event_text_impl(c->token);
    if (!live) live = "";
    free(s->formEventTextPrev);
    s->formEventTextPrev = s->formEventTextLease;
    s->formEventTextLease = cjgui_win_dup_string(live);
    if (!s->formEventTextLease) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    s->formEventTextLeaseId += 1u;
    c->leased = s->formEventTextLease;
    return CJGUI_INTERNAL_RENDERER_OK;
}

const char *cjgui_internal_renderer_form_event_text(uint64_t token) {
    CjguiWindowsFormTextCtx *ctx =
        (CjguiWindowsFormTextCtx *)calloc(1u, sizeof(CjguiWindowsFormTextCtx));
    if (!ctx) return "";
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "form_text",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_form_text_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    const char *result = "";
    if (st == CJGUI_INTERNAL_RENDERER_OK && ctx->leased) result = ctx->leased;
    free(ctx);
    return result;
}


static CjguiInternalRendererStatus cjgui_windows_node_rect_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsNodeRectCtx *c = (CjguiWindowsNodeRectCtx *)raw;
    return cjgui_win_node_rect_impl(c->token, c->nodeId, &c->x, &c->y, &c->width,
        &c->height);
}

CjguiInternalRendererStatus cjgui_internal_renderer_node_rect(uint64_t token,
    uint64_t nodeId, int64_t *outX, int64_t *outY, int64_t *outWidth,
    int64_t *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsNodeRectCtx *ctx =
        (CjguiWindowsNodeRectCtx *)calloc(1u, sizeof(CjguiWindowsNodeRectCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "node_rect",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_node_rect_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outX = ctx->x;
        *outY = ctx->y;
        *outWidth = ctx->width;
        *outHeight = ctx->height;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}


/* Acceptance completion, separate from the read-only query. The caller
   transports its original directed choice from the accepted candidate. */
static CjguiInternalRendererStatus windows_selection_reveal_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsSelectionPositionCtx *c = (CjguiWindowsSelectionPositionCtx *)raw;
    CjguiInternalRendererStatus st = cjgui_win_selection_position_readonly_proc(s,c);
    if (st != CJGUI_INTERNAL_RENDERER_OK) return st;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene,c->identity[1]);
    if (node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        return CJGUI_INTERNAL_RENDERER_OK;
    if (s->minimized || s->graphicsRecoveryPending || !s->renderTarget)
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    if (c->retainedRevealLease && c->retainedRevealLease == node->layoutLease) {
        st=cjgui_win_refresh_windows_selection_paint(s);
        c->meta[20]=0u;
        return st;
    }
    double before = node->multilineScrollY;
    double baseY = node->node.y + node->geometry.translateY;
    double top = c->rect[1] - baseY + before;
    double bottom = top + c->rect[3];
    double visibleTop=c->rect[7]-baseY;
    double visibleBottom=c->rect[7]+c->rect[9]-baseY;
    if(c->rect[8]<=0.0 || visibleBottom-visibleTop<c->rect[3]) return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
    double offset = before;
    if (top < offset + visibleTop) offset = top - visibleTop;
    if (bottom > offset + visibleBottom) offset = bottom - visibleBottom;
    DWRITE_TEXT_METRICS metrics={0};
    HRESULT hr=IDWriteTextLayout_GetMetrics(node->textLayout,&metrics);
    if (FAILED(hr) || !isfinite(metrics.height)) return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
    offset=fmin(fmax(0.0,offset),fmax(0.0,(double)metrics.height-node->node.height));
    uint32_t index=(uint32_t)(node-s->acceptedScene.nodes);
    st=cjgui_win_replace_windows_multiline_viewport(s,index,offset);
    if (st!=CJGUI_INTERNAL_RENDERER_OK) return st;
    if (offset!=before) {
        s->coordinateEpoch=cjgui_win_next_positive_counter(&cjgui_win_g_nextCoordinateEpoch);
        s->multilineViewportEpochPending=0u;
        cjgui_win_cancel_mouse_on_coordinate_change(s);
    }
    st=cjgui_win_refresh_windows_selection_paint(s);
    if (st!=CJGUI_INTERNAL_RENDERER_OK || s->multilineViewportPaintPending)
        return st==CJGUI_INTERNAL_RENDERER_OK ? CJGUI_INTERNAL_RENDERER_PRESENT_PENDING : st;
    cjgui_win_trace(s,"selection_reveal",c->identity[1],c->identity[0],c->byte,
        (uint64_t)lround(before*1000.0),(uint64_t)lround(offset*1000.0),c->meta[0]);
    c->meta[20]=offset!=before;
    return CJGUI_INTERNAL_RENDERER_OK;
}



static void windows_preview_decoration_ctx_free(void *raw) {
    CjguiWindowsPreviewDecorationCtx *c = raw;
    if (c) { free(c->rows); free(c); }
}

static int windows_preview_parse_u64(const char **cursor, char delimiter, uint64_t *out) {
    const char *p = cursor ? *cursor : NULL;
    if (!p || !out || *p < '0' || *p > '9') return 0;
    uint64_t value = 0u;
    do {
        uint64_t digit = (uint64_t)(*p - '0');
        if (value > (UINT64_MAX - digit) / 10u) return 0;
        value = value * 10u + digit;
        ++p;
    } while (*p >= '0' && *p <= '9');
    if (*p != delimiter) return 0;
    *cursor = p + 1;
    *out = value;
    return 1;
}

static int windows_preview_parse_rows_v1(CjguiWindowsRendererSession *s,
    const CjguiWindowsPreviewDecorationCtx *c, CjguiWindowsPreviewPaintBatch *out) {
    if (!s || !c || !c->rows || !out) return 0;
    size_t length = strlen(c->rows);
    if (!length || length > 8192u) return 0;
    const char *cursor = c->rows;
    uint32_t count = 0u;
    while (*cursor) {
        if (count >= CJGUI_WINDOWS_PREVIEW_PAINT_FRAGMENT_CAPACITY) return 0;
        uint64_t nodeId = 0u, start64 = 0u, end64 = 0u;
        if (!windows_preview_parse_u64(&cursor, ':', &nodeId) || !nodeId ||
            !windows_preview_parse_u64(&cursor, ':', &start64)) return 0;
        const char *endStart = cursor;
        while (*cursor >= '0' && *cursor <= '9') ++cursor;
        if (cursor == endStart || (uint64_t)(cursor - endStart) > 10u ||
            (start64 > UINT32_MAX)) return 0;
        char number[11] = {0};
        memcpy(number, endStart, (size_t)(cursor - endStart));
        char *parsedEnd = NULL;
        unsigned long long parsed = strtoull(number, &parsedEnd, 10);
        if (!parsedEnd || *parsedEnd || parsed > UINT32_MAX) return 0;
        end64 = (uint64_t)parsed;
        char separator = *cursor;
        if ((separator != ';' && separator != '\0') || start64 > end64) return 0;
        if (separator == ';') {
            ++cursor;
            if (!*cursor) return 0;
        }
        for (uint32_t i = 0; i < count; ++i)
            if (out->fragments[i].nodeId == nodeId) return 0;
        CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
        if (!node || !node->hasNode || !node->hasGeometry ||
            node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
            !node->value || !node->textLayout || node->textDpi != s->dpi ||
            !node->layoutLease || !node->textLayoutInputKey ||
            node->node.projectionVersion != s->acceptedScene.version) return 0;
        uint64_t bodyBytes = 0u;
        uint32_t bodyUnits = 0u;
        if (cjgui_win_text_layout_units(node->value, &bodyBytes, &bodyUnits) != CJGUI_INTERNAL_RENDERER_OK ||
            end64 > bodyUnits) return 0;
        (void)bodyBytes;
        out->fragments[count].nodeId = nodeId;
        out->fragments[count].resourceId = node->node.resourceId;
        out->fragments[count].layoutLease = node->layoutLease;
        out->fragments[count].textLayoutInputKey = node->textLayoutInputKey;
        out->fragments[count].geometryKey = cjgui_win_preview_node_geometry_key(s, node);
        if (!out->fragments[count].geometryKey) return 0;
        out->fragments[count].start16 = (uint32_t)start64;
        out->fragments[count].end16 = (uint32_t)end64;
        count += 1u;
    }
    out->count = count;
    return count > 0u;
}

CJGUI_WIN_WHITEBOX_LOCAL CjguiInternalRendererStatus cjgui_win_stage_preview_decoration_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsPreviewDecorationCtx *c = (CjguiWindowsPreviewDecorationCtx *)raw;
    if (!s || !c || !s->acceptedScene.configured || c->sceneVersion != s->acceptedScene.version ||
        c->rendererGeneration != s->sessionGeneration || !c->publicationId || !c->bindingEpoch ||
        c->bindingEpoch != s->ownedTextSessionBindingEpoch ||
        !c->ownerVersion || !c->ownerRevision || !c->projectionId ||
        !isfinite(c->red) || !isfinite(c->green) || !isfinite(c->blue) || !isfinite(c->alpha) ||
        c->red < 0.0f || c->red > 1.0f || c->green < 0.0f || c->green > 1.0f ||
        c->blue < 0.0f || c->blue > 1.0f || c->alpha < 0.0f || c->alpha > 1.0f)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiWindowsPreviewPaintBatch next = {0};
    next.publicationId = c->publicationId;
    next.rendererGeneration = c->rendererGeneration;
    next.bindingEpoch = c->bindingEpoch;
    next.ownerVersion = c->ownerVersion;
    next.ownerRevision = c->ownerRevision;
    next.projectionId = c->projectionId;
    next.sceneVersion = c->sceneVersion;
    next.deviceGeneration = s->deviceGeneration;
    next.red = c->red; next.green = c->green; next.blue = c->blue; next.alpha = c->alpha;
    next.active = 1u;
    if (!windows_preview_parse_rows_v1(s, c, &next)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    next.key = cjgui_win_preview_batch_key(&next);
    if (!next.key) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (!s->previewPaintBatch.active || s->previewPaintBatch.key != next.key) {
        s->selectionPaintServiceTurns = 0u;
        s->previewPaintDrawnKey = 0u;
        s->previewPaintDrawnScene = 0u;
        s->previewPaintDrawnVisible = 0u;
    }
    s->previewPaintBatch = next;
    cjgui_win_request_selection_paint_service(s);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_preview_selection_decoration(
    uint64_t token, uint64_t publication, uint64_t rendererGeneration, uint64_t bindingEpoch,
    int64_t ownerVersion, int64_t ownerRevision, int64_t projectionId, uint64_t sceneVersion,
    double red, double green, double blue, double alpha, const char *rows) {
    if (!publication || !rendererGeneration || !bindingEpoch || ownerVersion <= 0 ||
        ownerRevision <= 0 || projectionId <= 0 || !sceneVersion || !rows ||
        !isfinite(red) || !isfinite(green) || !isfinite(blue) || !isfinite(alpha) ||
        red < 0.0 || red > 1.0 || green < 0.0 || green > 1.0 || blue < 0.0 ||
        blue > 1.0 || alpha < 0.0 || alpha > 1.0) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    size_t length = strlen(rows);
    if (!length || length > 8192u) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsPreviewDecorationCtx *c = (CjguiWindowsPreviewDecorationCtx *)calloc(1u, sizeof(*c));
    if (!c) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    c->rows = (char *)malloc(length + 1u);
    if (!c->rows) { free(c); return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    memcpy(c->rows, rows, length + 1u);
    c->publicationId = publication; c->rendererGeneration = rendererGeneration;
    c->bindingEpoch = bindingEpoch; c->ownerVersion = (uint64_t)ownerVersion;
    c->ownerRevision = (uint64_t)ownerRevision; c->projectionId = (uint64_t)projectionId;
    c->sceneVersion = sceneVersion; c->red = (FLOAT)red; c->green = (FLOAT)green;
    c->blue = (FLOAT)blue; c->alpha = (FLOAT)alpha;
    uint64_t command = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "preview_decoration",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_win_stage_preview_decoration_proc, c,
        windows_preview_decoration_ctx_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &command);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) windows_preview_decoration_ctx_free(c);
    return st;
}

CJGUI_WIN_WHITEBOX_LOCAL CjguiInternalRendererStatus cjgui_win_clear_preview_decoration_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)raw;
    if (!s) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (cjgui_win_revalidate_preview_batch(s)) {
        // Reuse the same bounded batch/layout leases to erase the overlay.
        // Only a successfully presented empty draw settles this obligation.
        for (uint32_t i = 0; i < s->previewPaintBatch.count; ++i)
            s->previewPaintBatch.fragments[i].start16 = s->previewPaintBatch.fragments[i].end16 = 0u;
        s->previewPaintBatch.key = cjgui_win_preview_batch_key(&s->previewPaintBatch);
        s->previewPaintDrawnKey = 0u;
        s->previewPaintHasPresentation = 0u;
        s->selectionPaintServiceTurns = 0u;
        cjgui_win_request_selection_paint_service(s);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_clear_preview_selection_decoration(uint64_t token) {
    uint64_t command = 0u;
    return cjgui_win_dispatch_sync(token, "clear_preview_decoration", CJGUI_WINDOWS_CMD_GENERIC,
        cjgui_win_clear_preview_decoration_proc, NULL, NULL, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &command);
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_reveal_accepted(
    uint64_t token,const uint64_t *identity,const char *body,int64_t focusByte,uint64_t retainedLease,
    uint8_t *changed,uint64_t *actualLease) {
    if (!identity || !body || !changed || !actualLease || focusByte<0) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *changed=0u;*actualLease=0u;size_t bytes=strlen(body);
    if (bytes>65536u || (uint64_t)focusByte>bytes) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsSelectionPositionCtx *ctx=calloc(1u,sizeof(*ctx)+bytes+1u);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token=token;ctx->byte=focusByte;ctx->retainedRevealLease=retainedLease;
    memcpy(ctx->identity,identity,sizeof(ctx->identity));
    memcpy(ctx->body,body,bytes+1u);uint64_t command=0u;
    CjguiInternalRendererStatus st=cjgui_win_dispatch_sync(token,"selection_reveal",
        CJGUI_WINDOWS_CMD_GENERIC,windows_selection_reveal_proc,ctx,cjgui_win_free_ctx,
        CJGUI_WINDOWS_CMD_TIMEOUT_MS,&command);
    if (st==CJGUI_INTERNAL_RENDERER_OK) {*changed=(uint8_t)ctx->meta[20];*actualLease=ctx->meta[0];}
    if (st!=CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT && st!=CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsSelectionGestureCtx {
    uint32_t mode;uint8_t accepted;uint64_t identity[19];uint64_t meta[19];
} CjguiWindowsSelectionGestureCtx;
static CjguiInternalRendererStatus windows_selection_gesture_proc(CjguiWindowsRendererSession *s,void *raw) {
    CjguiWindowsSelectionGestureCtx *c=raw;
    if(c->mode==0u){memcpy(c->meta,s->selectionGestureCurrent,sizeof(c->meta));return CJGUI_INTERNAL_RENDERER_OK;}
    if(c->mode==1u){memcpy(c->meta,s->selectionGesturePopped,sizeof(c->meta));return CJGUI_INTERNAL_RENDERER_OK;}
    if(c->mode!=2u || c->identity[3]!=3u || c->identity[15]!=2u ||
       memcmp(c->identity,s->selectionGesturePopped,sizeof(c->identity)) ||
       memcmp(c->identity,s->selectionGestureCurrent,sizeof(c->identity)))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    s->selectionGestureCurrent[15]=c->accepted?3u:4u;
    memcpy(c->meta,s->selectionGestureCurrent,sizeof(c->meta));return CJGUI_INTERNAL_RENDERER_OK;
}
/* Private ABI only; public event POD and FIFO remain unchanged. */
CjguiInternalRendererStatus cjgui_windows_selection_gesture_v1(uint64_t token,uint32_t mode,
    const uint64_t *identity,uint8_t accepted,uint64_t *meta) {
    if(!meta || (mode==2u && !identity))return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsSelectionGestureCtx *ctx=calloc(1u,sizeof(*ctx));
    if(!ctx)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->mode=mode;ctx->accepted=accepted;if(identity)memcpy(ctx->identity,identity,sizeof(ctx->identity));
    uint64_t command=0u;
    CjguiInternalRendererStatus st=cjgui_win_dispatch_sync(token,"selection_gesture",
        CJGUI_WINDOWS_CMD_GENERIC,windows_selection_gesture_proc,ctx,cjgui_win_free_ctx,
        CJGUI_WINDOWS_CMD_TIMEOUT_MS,&command);
    if(st==CJGUI_INTERNAL_RENDERER_OK)memcpy(meta,ctx->meta,sizeof(ctx->meta));
    if(st!=CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT && st!=CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)free(ctx);
    return st;
}


static CjguiInternalRendererStatus activate_window_impl(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !s->hwnd) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (IsIconic(s->hwnd)) ShowWindow(s->hwnd, SW_RESTORE);
    BringWindowToTop(s->hwnd);
    return SetForegroundWindow(s->hwnd) ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

static CjguiInternalRendererStatus set_window_title_impl(uint64_t token, const char *title) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !s->hwnd) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!title) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    int byteCount = (int)strnlen(title, 16385);
    if (byteCount > 16384) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    int chars = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, title, byteCount, NULL, 0);
    if (chars <= 0 || chars > 4096) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    wchar_t *wide = (wchar_t *)calloc((size_t)chars + 1, sizeof(wchar_t));
    if (!wide) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    int converted = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, title, byteCount, wide, chars);
    BOOL ok = converted == chars && SetWindowTextW(s->hwnd, wide);
    free(wide);
    return ok ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

static int32_t declare_input_caret_impl(uint64_t token, int64_t nodeId,
    double x, double y, double width, double height) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !s->hwnd) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    s->caretNodeId = nodeId;
    s->caretX = x; s->caretY = y; s->caretWidth = width; s->caretHeight = height;
    if (nodeId < 0) return CJGUI_INTERNAL_RENDERER_OK;
    HIMC context = ImmGetContext(s->hwnd);
    if (context) {
        double scale = (double)(s->dpi ? s->dpi : 96) / 96.0;
        COMPOSITIONFORM composition;
        memset(&composition, 0, sizeof(composition));
        composition.dwStyle = CFS_POINT;
        composition.ptCurrentPos.x = (LONG)(x * scale);
        composition.ptCurrentPos.y = (LONG)(y * scale + height * scale);
        (void)ImmSetCompositionWindow(context, &composition);
        CANDIDATEFORM candidate;
        memset(&candidate, 0, sizeof(candidate));
        candidate.dwIndex = 0;
        candidate.dwStyle = CFS_CANDIDATEPOS;
        candidate.ptCurrentPos = composition.ptCurrentPos;
        (void)ImmSetCandidateWindow(context, &candidate);
        ImmReleaseContext(s->hwnd, context);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus request_close_impl(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !s->hwnd) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    return PostMessageW(s->hwnd, WM_CLOSE, 0, 0)
        ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

// ---- 正常产品链 Windows 平台服务补全（2026-10-06，20 个链接缺口） ----
// 三态纪律：进入产品链必经场景发布的“声明/准备”类 API 在 Windows 被接受并做
// 与 macOS 相同口径的有界校验（否则候选场景会被整体拒绝）；未在写作链中实现
// 的平台特性（OS 菜单栏投影、系统剪贴板/拖放、原生 context-menu 守卫、共享集合
// 表单）保留具名缺口；指针取消与几何诊断直接使用本文件已有的真实会话状态。

static CjguiInternalRendererStatus cancel_composable_pointer_capture_impl(
    uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (s->mouseCaptureActive || s->mousePressActive) cjgui_win_cancel_mouse_gesture(s);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus cancel_composable_pointer_capture_epoch_impl(
    uint64_t token, uint64_t gestureEpoch) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (gestureEpoch == 0u) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (s->mouseGestureEpoch != gestureEpoch) return CJGUI_INTERNAL_RENDERER_OK;
    if (s->mouseCaptureActive || s->mousePressActive) cjgui_win_cancel_mouse_gesture(s);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus cancel_composable_pointer_capture_gesture_key_impl(
    uint64_t token, uint64_t appInstance, uint64_t componentInstance,
    uint64_t surfaceGeneration, int64_t pointerId, uint64_t gestureEpoch) {
    (void)appInstance; (void)componentInstance; (void)surfaceGeneration;
    (void)pointerId; (void)gestureEpoch;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    // OHOS 全键变体：与 macOS 相同口径，本后端不适用该键控取消。
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}
