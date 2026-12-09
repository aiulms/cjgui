/* cjgui_windows_renderer_api_scene_diagnostics.c -- C ABI 封送层（Windows renderer 生产单元）
   坐标系/激活/帧/诊断/显示进度/图片状态/场景准备/节点声明 */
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

static CjguiInternalRendererStatus window_activation_state_impl(uint64_t token,
    int32_t *outKey, int32_t *outMain, int32_t *outAppActive); /* forward, L16286 */
static CjguiInternalRendererStatus window_frame_impl(uint64_t token, int64_t *outX,
    int64_t *outY, int64_t *outWidth, int64_t *outHeight); /* forward, L16310 */
static CjguiInternalRendererStatus diagnostic_workload_impl(uint64_t token,
    CjguiInternalRendererDiagnosticWorkload *outWorkload); /* forward, L16495 */
static uint64_t coordinate_lifetime_impl(uint64_t token,
    uint64_t *outSessionGeneration); /* forward, L16800 */
static CjguiInternalRendererStatus composable_display_progress_impl(
    uint64_t token, CjguiInternalRendererComposableDisplayProgress *outProgress); /* forward, L19950 */


static CjguiInternalRendererStatus diagnostic_resources_impl(
    uint64_t token, CjguiInternalRendererDiagnosticResources *outResources) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outResources) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outResources, 0, sizeof(*outResources));
    outResources->sceneVersion = s->sceneVersion;
    outResources->frameIndex = s->frameIndex;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus diagnostic_timing_impl(
    uint64_t token, CjguiInternalRendererDiagnosticTiming *outTiming) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outTiming) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outTiming, 0, sizeof(*outTiming));
    LARGE_INTEGER frequency;
    outTiming->sceneVersion = s->sceneVersion;
    outTiming->frameIndex = s->frameIndex;
    outTiming->enabled = s->diagnosticTimingEnabled;
    outTiming->clockAvailable = QueryPerformanceFrequency(&frequency) && frequency.QuadPart > 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus cjgui_windows_coord_life_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsCoordLifeCtx *c = (CjguiWindowsCoordLifeCtx *)raw;
    c->epoch = coordinate_lifetime_impl(c->token, &c->outSessionGeneration);
    return CJGUI_INTERNAL_RENDERER_OK;
}

uint64_t cjgui_internal_renderer_coordinate_lifetime(uint64_t token,
    uint64_t *outSessionGeneration) {
    if (outSessionGeneration) *outSessionGeneration = 0u;
    CjguiWindowsCoordLifeCtx *ctx =
        (CjguiWindowsCoordLifeCtx *)calloc(1u, sizeof(CjguiWindowsCoordLifeCtx));
    if (!ctx) return 0u;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "coord_life",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_coord_life_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    uint64_t epoch = 0u;
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        epoch = ctx->epoch;
        if (outSessionGeneration)
            *outSessionGeneration = ctx->outSessionGeneration;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return epoch;
}

typedef struct CjguiWindowsActivationCtx {
    uint64_t token;
    int32_t outKey;
    int32_t outMain;
    int32_t outAppActive;
} CjguiWindowsActivationCtx;

static CjguiInternalRendererStatus cjgui_windows_activation_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsActivationCtx *c = (CjguiWindowsActivationCtx *)raw;
    return window_activation_state_impl(c->token, &c->outKey, &c->outMain,
        &c->outAppActive);
}

CjguiInternalRendererStatus cjgui_internal_renderer_window_activation_state(
    uint64_t token, int32_t *outKey, int32_t *outMain, int32_t *outAppActive) {
    if (!outKey || !outMain || !outAppActive)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsActivationCtx *ctx =
        (CjguiWindowsActivationCtx *)calloc(1u, sizeof(CjguiWindowsActivationCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "activation",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_activation_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outKey = ctx->outKey;
        *outMain = ctx->outMain;
        *outAppActive = ctx->outAppActive;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_window_frame_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsNodeRectCtx *c = (CjguiWindowsNodeRectCtx *)raw;
    return window_frame_impl(c->token, &c->x, &c->y, &c->width, &c->height);
}

CjguiInternalRendererStatus cjgui_internal_renderer_window_frame(uint64_t token,
    int64_t *outX, int64_t *outY, int64_t *outWidth, int64_t *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsNodeRectCtx *ctx =
        (CjguiWindowsNodeRectCtx *)calloc(1u, sizeof(CjguiWindowsNodeRectCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "window_frame",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_window_frame_proc, ctx,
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

typedef struct CjguiWindowsDiagResCtx {
    uint64_t token;
    CjguiInternalRendererDiagnosticResources resources;
} CjguiWindowsDiagResCtx;

static CjguiInternalRendererStatus cjgui_windows_diag_res_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsDiagResCtx *c = (CjguiWindowsDiagResCtx *)raw;
    return diagnostic_resources_impl(c->token, &c->resources);
}

CjguiInternalRendererStatus cjgui_internal_renderer_diagnostic_resources(
    uint64_t token, CjguiInternalRendererDiagnosticResources *outResources) {
    if (!outResources) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsDiagResCtx *ctx =
        (CjguiWindowsDiagResCtx *)calloc(1u, sizeof(CjguiWindowsDiagResCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "diag_res",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_diag_res_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outResources = ctx->resources;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsDiagTimingCtx {
    uint64_t token;
    CjguiInternalRendererDiagnosticTiming timing;
} CjguiWindowsDiagTimingCtx;

static CjguiInternalRendererStatus cjgui_windows_diag_timing_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsDiagTimingCtx *c = (CjguiWindowsDiagTimingCtx *)raw;
    return diagnostic_timing_impl(c->token, &c->timing);
}

CjguiInternalRendererStatus cjgui_internal_renderer_diagnostic_timing(
    uint64_t token, CjguiInternalRendererDiagnosticTiming *outTiming) {
    if (!outTiming) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsDiagTimingCtx *ctx =
        (CjguiWindowsDiagTimingCtx *)calloc(1u, sizeof(CjguiWindowsDiagTimingCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "diag_timing",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_diag_timing_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outTiming = ctx->timing;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsDiagWorkCtx {
    uint64_t token;
    CjguiInternalRendererDiagnosticWorkload workload;
} CjguiWindowsDiagWorkCtx;

static CjguiInternalRendererStatus cjgui_windows_diag_work_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsDiagWorkCtx *c = (CjguiWindowsDiagWorkCtx *)raw;
    return diagnostic_workload_impl(c->token, &c->workload);
}

CjguiInternalRendererStatus cjgui_internal_renderer_diagnostic_workload(
    uint64_t token, CjguiInternalRendererDiagnosticWorkload *outWorkload) {
    if (!outWorkload) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsDiagWorkCtx *ctx =
        (CjguiWindowsDiagWorkCtx *)calloc(1u, sizeof(CjguiWindowsDiagWorkCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "diag_work",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_diag_work_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outWorkload = ctx->workload;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsDisplayProgressCtx {
    uint64_t token;
    CjguiInternalRendererComposableDisplayProgress progress;
} CjguiWindowsDisplayProgressCtx;

static CjguiInternalRendererStatus cjgui_windows_display_progress_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsDisplayProgressCtx *c = (CjguiWindowsDisplayProgressCtx *)raw;
    return composable_display_progress_impl(c->token, &c->progress);
}

CjguiInternalRendererStatus cjgui_internal_renderer_composable_display_progress(
    uint64_t token, CjguiInternalRendererComposableDisplayProgress *outProgress) {
    if (!outProgress) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsDisplayProgressCtx *ctx =
        (CjguiWindowsDisplayProgressCtx *)calloc(1u, sizeof(CjguiWindowsDisplayProgressCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "disp_progress",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_display_progress_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outProgress = ctx->progress;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsImageStateCtx {
    uint64_t token;
    char *resourcePath;
    char *resourceId;
    uint64_t resourceVersion;
    uint32_t outState;
} CjguiWindowsImageStateCtx;

static void cjgui_windows_image_state_free(void *raw) {
    CjguiWindowsImageStateCtx *c = (CjguiWindowsImageStateCtx *)raw;
    if (!c) return;
    free(c->resourcePath);
    free(c->resourceId);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_image_state_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsImageStateCtx *c = (CjguiWindowsImageStateCtx *)raw;
    return cjgui_win_composable_image_resource_state_impl(c->token, c->resourcePath,
        c->resourceId, c->resourceVersion, &c->outState);
}

CjguiInternalRendererStatus cjgui_internal_renderer_composable_image_resource_state(
    uint64_t token, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!outState) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsImageStateCtx *ctx =
        (CjguiWindowsImageStateCtx *)calloc(1u, sizeof(CjguiWindowsImageStateCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->resourcePath = cjgui_win_dup_string(resourcePath);
    ctx->resourceId = cjgui_win_dup_string(resourceId);
    if ((resourcePath && !ctx->resourcePath) ||
        (resourceId && !ctx->resourceId)) {
        cjgui_windows_image_state_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    ctx->resourceVersion = resourceVersion;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "image_state",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_image_state_proc, ctx,
        cjgui_windows_image_state_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outState = ctx->outState;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_image_state_free(ctx);
    return st;
}

typedef struct CjguiWindowsObservationCtx {
    uint64_t token, preparationId, scene, identity[12];
    int64_t mirrorStart, postStart, editStart, editEnd;
    char *body, *postBody;
} CjguiWindowsObservationCtx;

static void windows_observation_ctx_free(void *raw) {
    CjguiWindowsObservationCtx *c = raw;
    if (c) { free(c->body); free(c->postBody); free(c); }
}

static CjguiInternalRendererStatus windows_observation_attach_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsObservationCtx *c = raw;
    CjguiWindowsScene *scene = c->preparationId ? &s->preparationScene : &s->candidateScene;
    if (!scene->configured || scene->version != c->scene ||
        (c->preparationId && (!s->preparationActive || s->preparationId != c->preparationId)) ||
        c->identity[1] != s->sessionGeneration || c->identity[0] != s->rangeWindowToken ||
        c->identity[4] != s->ownedTextSessionBindingEpoch || !c->identity[5] || !c->identity[6] ||
        !c->identity[9] || !cjgui_win_observation_body_matches(c->mirrorStart, c->body,
            c->postStart, c->postBody, c->editStart, c->editEnd))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiWindowsInputObservation o = {0};
    memcpy(o.identity, c->identity, sizeof(o.identity));
    o.preparationId = c->preparationId; o.sceneVersion = c->scene;
    o.mirrorStart = (uint64_t)c->mirrorStart;
    o.bodyBytes = strlen(c->body);
    o.bodyHash = cjgui_win_fnv1a64(1469598103934665603ull, c->body, (size_t)o.bodyBytes);
    o.editStart = (uint64_t)c->editStart; o.editEnd = (uint64_t)c->editEnd;
    o.valid = 1;
    scene->inputObservation = o;
    return CJGUI_INTERNAL_RENDERER_OK;
}

void cjgui_internal_renderer_windows_observe_candidate(uint64_t token, uint64_t preparationId,
    uint64_t projectionVersion, const uint64_t *identity, uint32_t count,
    int64_t mirrorStart, const char *body, int64_t postStart, const char *postBody,
    int64_t editStart, int64_t editEnd) {
    if (!identity || count != 12 || !body || !postBody ||
        !cjgui_win_observation_body_matches(mirrorStart, body, postStart, postBody, editStart, editEnd)) return;
    CjguiWindowsObservationCtx *c = calloc(1, sizeof(*c));
    if (!c) return;
    c->body = cjgui_win_dup_string(body); c->postBody = cjgui_win_dup_string(postBody);
    if (!c->body || !c->postBody) { windows_observation_ctx_free(c); return; }
    c->token = token; c->preparationId = preparationId; c->scene = projectionVersion;
    memcpy(c->identity, identity, sizeof(c->identity));
    c->mirrorStart = mirrorStart; c->postStart = postStart; c->editStart = editStart; c->editEnd = editEnd;
    uint64_t cmdId = 0;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "observe_candidate",
        CJGUI_WINDOWS_CMD_GENERIC, windows_observation_attach_proc, c,
        windows_observation_ctx_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT && st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        windows_observation_ctx_free(c);
}

typedef struct CjguiWindowsPrepCtx {
    uint64_t token;
    uint64_t preparationId;
    uint64_t baseSceneVersion;
    uint64_t projectionVersion;
    uint32_t nodeCount;
    uint64_t deadlineNs;
    uint32_t outReady;
} CjguiWindowsPrepCtx;

static CjguiInternalRendererStatus cjgui_windows_begin_prep_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsPrepCtx *c = (CjguiWindowsPrepCtx *)raw;
    return cjgui_win_begin_composable_preparation_impl(c->token, c->preparationId,
        c->baseSceneVersion, c->projectionVersion, c->nodeCount);
}

CjguiInternalRendererStatus cjgui_internal_renderer_begin_composable_preparation(
    uint64_t token, uint64_t preparationId, uint64_t baseSceneVersion,
    uint64_t projectionVersion, uint32_t nodeCount) {
    CjguiWindowsPrepCtx *ctx =
        (CjguiWindowsPrepCtx *)calloc(1u, sizeof(CjguiWindowsPrepCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->preparationId = preparationId;
    ctx->baseSceneVersion = baseSceneVersion;
    ctx->projectionVersion = projectionVersion;
    ctx->nodeCount = nodeCount;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "begin_prep",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_begin_prep_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsPrepareNodeCtx {
    uint64_t token;
    uint64_t preparationId;
    uint32_t index;
    CjguiInternalRendererComposableNode node;
    int hasNode;
    CjguiInternalRendererComposableGeometry geometry;
    int hasGeometry;
    char *label;
    char *value;
    char *semanticId;
    char *bindingKey;
    char *rowKey;
    char *parentRowKey;
    char *semanticLabel;
    char *encodedRuns;
} CjguiWindowsPrepareNodeCtx;

static void cjgui_windows_prepare_node_free(void *raw) {
    CjguiWindowsPrepareNodeCtx *c = (CjguiWindowsPrepareNodeCtx *)raw;
    if (!c) return;
    free(c->label);
    free(c->value);
    free(c->semanticId);
    free(c->bindingKey);
    free(c->rowKey);
    free(c->parentRowKey);
    free(c->semanticLabel);
    free(c->encodedRuns);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_prepare_node_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsPrepareNodeCtx *c = (CjguiWindowsPrepareNodeCtx *)raw;
    return cjgui_win_prepare_composable_node_impl(c->token, c->preparationId, c->index,
        c->hasNode ? &c->node : NULL, c->hasGeometry ? &c->geometry : NULL,
        c->label, c->value, c->semanticId, c->bindingKey, c->rowKey,
        c->parentRowKey, c->semanticLabel, c->encodedRuns);
}

CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_node(
    uint64_t token, uint64_t preparationId, uint32_t index,
    const CjguiInternalRendererComposableNode *node,
    const CjguiInternalRendererComposableGeometry *geometry,
    const char *label, const char *value, const char *semanticId,
    const char *bindingKey, const char *rowKey, const char *parentRowKey,
    const char *semanticLabel, const char *encodedRuns) {
    CjguiWindowsPrepareNodeCtx *ctx =
        (CjguiWindowsPrepareNodeCtx *)calloc(1u, sizeof(CjguiWindowsPrepareNodeCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->preparationId = preparationId;
    ctx->index = index;
    if (node) {
        ctx->node = *node;
        ctx->hasNode = 1;
    }
    if (geometry) {
        ctx->geometry = *geometry;
        ctx->hasGeometry = 1;
    }
    ctx->label = cjgui_win_dup_string(label);
    ctx->value = cjgui_win_dup_string(value);
    ctx->semanticId = cjgui_win_dup_string(semanticId);
    ctx->bindingKey = cjgui_win_dup_string(bindingKey);
    ctx->rowKey = cjgui_win_dup_string(rowKey);
    ctx->parentRowKey = cjgui_win_dup_string(parentRowKey);
    ctx->semanticLabel = cjgui_win_dup_string(semanticLabel);
    ctx->encodedRuns = cjgui_win_dup_string(encodedRuns);
    if ((label && !ctx->label) || (value && !ctx->value) ||
        (semanticId && !ctx->semanticId) || (bindingKey && !ctx->bindingKey) ||
        (rowKey && !ctx->rowKey) || (parentRowKey && !ctx->parentRowKey) ||
        (semanticLabel && !ctx->semanticLabel) ||
        (encodedRuns && !ctx->encodedRuns)) {
        cjgui_windows_prepare_node_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "prepare_node",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_prepare_node_proc, ctx,
        cjgui_windows_prepare_node_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_prepare_node_free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_advance_prep_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsPrepCtx *c = (CjguiWindowsPrepCtx *)raw;
    return cjgui_win_advance_composable_preparation_impl(c->token, c->preparationId,
        c->deadlineNs, &c->outReady);
}

CjguiInternalRendererStatus cjgui_internal_renderer_advance_composable_preparation(
    uint64_t token, uint64_t preparationId, uint64_t deadlineNs,
    uint32_t *outReady) {
    if (!outReady) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsPrepCtx *ctx =
        (CjguiWindowsPrepCtx *)calloc(1u, sizeof(CjguiWindowsPrepCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->preparationId = preparationId;
    ctx->deadlineNs = deadlineNs;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "advance_prep",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_advance_prep_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outReady = ctx->outReady;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_promote_prep_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsU64Ctx *c = (CjguiWindowsU64Ctx *)raw;
    return cjgui_win_promote_composable_preparation_impl(c->token, c->value);
}

CjguiInternalRendererStatus cjgui_internal_renderer_promote_composable_preparation(
    uint64_t token, uint64_t preparationId) {
    CjguiWindowsU64Ctx *ctx =
        (CjguiWindowsU64Ctx *)calloc(1u, sizeof(CjguiWindowsU64Ctx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->value = preparationId;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "promote_prep",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_promote_prep_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_cancel_prep_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsU64Ctx *c = (CjguiWindowsU64Ctx *)raw;
    return cjgui_win_cancel_composable_preparation_impl(c->token, c->value);
}

CjguiInternalRendererStatus cjgui_internal_renderer_cancel_composable_preparation(
    uint64_t token, uint64_t preparationId) {
    CjguiWindowsU64Ctx *ctx =
        (CjguiWindowsU64Ctx *)calloc(1u, sizeof(CjguiWindowsU64Ctx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->value = preparationId;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "cancel_prep",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_cancel_prep_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

/* ---- R7：共用准备协议在 Windows 的真实实现 ----
   批量 prepare / 具名 reuse / 有界退休三个入口与 macOS 同名同签名；都进 UI
   线程执行，且统一消费同一个绝对 deadline。 */

typedef struct CjguiWindowsPrepBatchCtx {
    uint64_t token;
    uint64_t preparationId;
    uint32_t firstIndex;
    uint32_t count;
    uint64_t deadlineNs;
    uint32_t outCopied;
    CjguiInternalRendererComposableNode nodes[CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY];
    CjguiInternalRendererComposableGeometry geometry[CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY];
    char *strings[CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY * 8u];
} CjguiWindowsPrepBatchCtx;

static void cjgui_windows_prep_batch_free(void *raw) {
    CjguiWindowsPrepBatchCtx *c = (CjguiWindowsPrepBatchCtx *)raw;
    if (!c) return;
    for (size_t i = 0u; i < sizeof(c->strings) / sizeof(c->strings[0]); ++i) free(c->strings[i]);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_prep_batch_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsPrepBatchCtx *c = (CjguiWindowsPrepBatchCtx *)raw;
    c->outCopied = 0u;
    for (uint32_t i = 0u; i < c->count; ++i) {
        /* 派发与已完成前缀已经消耗同一绝对预算：到点即返回真实成功前缀。 */
        if (c->deadlineNs != 0u && cjgui_internal_renderer_owner_clock_ns() >= c->deadlineNs) break;
        char **texts = &c->strings[(size_t)i * 8u];
        CjguiInternalRendererStatus status = cjgui_win_prepare_composable_node_impl(c->token,
            c->preparationId, c->firstIndex + i, &c->nodes[i], &c->geometry[i],
            texts[0], texts[1], texts[2], texts[3], texts[4], texts[5], texts[6], texts[7]);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        c->outCopied += 1u;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_node_batch(
    uint64_t token, uint64_t preparationId, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes,
    const CjguiInternalRendererComposableGeometry *geometry,
    const char *const *strings, uint64_t deadlineNs, uint32_t *outCopied) {
    if (outCopied) *outCopied = 0u;
    if (!nodes || !geometry || !strings || count == 0u ||
        count > CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsPrepBatchCtx *ctx =
        (CjguiWindowsPrepBatchCtx *)calloc(1u, sizeof(CjguiWindowsPrepBatchCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->preparationId = preparationId;
    ctx->firstIndex = firstIndex;
    ctx->count = count;
    ctx->deadlineNs = deadlineNs;
    /* IN 字符串按包装层约定深拷贝：命令超时/移交后调用者内存不再被引用。 */
    for (uint32_t i = 0u; i < count; ++i) {
        ctx->nodes[i] = nodes[i];
        ctx->geometry[i] = geometry[i];
        for (uint32_t k = 0u; k < 8u; ++k) {
            const char *value = strings[(size_t)i * 8u + k];
            if (!value) continue;
            ctx->strings[(size_t)i * 8u + k] = cjgui_win_dup_string(value);
            if (!ctx->strings[(size_t)i * 8u + k]) {
                cjgui_windows_prep_batch_free(ctx);
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
        }
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "prepare_node_batch",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_prep_batch_proc, ctx,
        cjgui_windows_prep_batch_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK && outCopied) *outCopied = ctx->outCopied;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_prep_batch_free(ctx);
    return st;
}

typedef struct CjguiWindowsPrepReuseCtx {
    uint64_t token;
    uint64_t preparationId;
    uint32_t firstIndex;
    uint32_t count;
    uint64_t deadlineNs;
    uint32_t reused;
    CjguiInternalRendererComposableNode nodes[CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY];
    CjguiInternalRendererComposableGeometry geometry[CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY];
} CjguiWindowsPrepReuseCtx;

static CjguiInternalRendererStatus cjgui_windows_prep_reuse_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsPrepReuseCtx *c = (CjguiWindowsPrepReuseCtx *)raw;
    if (!s || !s->preparationActive || s->preparationId != c->preparationId ||
        s->preparationReady || c->count == 0u || c->firstIndex >= s->preparationNodeCount ||
        c->count > s->preparationNodeCount - c->firstIndex)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    for (uint32_t i = 0u; i < c->count; ++i) {
        uint32_t index = c->firstIndex + i;
        if ((c->deadlineNs && cjgui_internal_renderer_owner_clock_ns() >= c->deadlineNs) ||
            s->preparationState[index] != 0u ||
            !cjgui_win_reuse_prepared_node(s, index, &c->nodes[i], &c->geometry[i])) break;
        ++c->reused;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_reuse_composable_node_batch(
    uint64_t token, uint64_t preparationId, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes,
    const CjguiInternalRendererComposableGeometry *geometry, uint64_t deadlineNs,
    uint32_t *outReused) {
    if (outReused) *outReused = 0u;
    if (!nodes || !geometry || count == 0u || count > CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsPrepReuseCtx *ctx =
        (CjguiWindowsPrepReuseCtx *)calloc(1u, sizeof(CjguiWindowsPrepReuseCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->preparationId = preparationId;
    ctx->firstIndex = firstIndex;
    ctx->count = count;
    ctx->deadlineNs = deadlineNs;
    memcpy(ctx->nodes, nodes, count * sizeof(*nodes));
    memcpy(ctx->geometry, geometry, count * sizeof(*geometry));
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "reuse_node_batch",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_prep_reuse_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        if (outReused) *outReused = ctx->reused;
        free(ctx);
    } else if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) {
        free(ctx);
    }
    return st;
}

typedef struct CjguiWindowsPrepDrainCtx {
    uint64_t token;
    uint64_t deadline;
    uint32_t mayBegin;
} CjguiWindowsPrepDrainCtx;

static CjguiInternalRendererStatus cjgui_windows_drain_retirement_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsPrepDrainCtx *c = (CjguiWindowsPrepDrainCtx *)raw;
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    c->mayBegin = cjgui_win_prep_drain(s, c->deadline) ? 1u : 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_drain_composable_retirement(
    uint64_t token, uint64_t ownerDeadline, uint8_t *outMayBegin) {
    if (!outMayBegin) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outMayBegin = 0u;
    CjguiWindowsPrepDrainCtx *ctx =
        (CjguiWindowsPrepDrainCtx *)calloc(1u, sizeof(CjguiWindowsPrepDrainCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->deadline = ownerDeadline;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "drain_retirement",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_drain_retirement_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outMayBegin = ctx->mayBegin ? 1u : 0u;
        free(ctx);
    } else if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) {
        free(ctx);
    }
    return st;
}


static CjguiInternalRendererStatus cjgui_windows_config_scene_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsConfigSceneCtx *c = (CjguiWindowsConfigSceneCtx *)raw;
    return cjgui_win_configure_composable_scene_impl(c->token, c->projectionVersion,
        c->nodeCount);
}

CjguiInternalRendererStatus cjgui_internal_renderer_configure_composable_scene(
    uint64_t token, uint64_t projectionVersion, uint32_t nodeCount) {
    CjguiWindowsConfigSceneCtx *ctx =
        (CjguiWindowsConfigSceneCtx *)calloc(1u, sizeof(CjguiWindowsConfigSceneCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->projectionVersion = projectionVersion;
    ctx->nodeCount = nodeCount;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "config_scene",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_config_scene_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_discard_candidate_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTokenCtx *c = (CjguiWindowsTokenCtx *)raw;
    return cjgui_win_discard_composable_scene_candidate_impl(c->token);
}

CjguiInternalRendererStatus cjgui_internal_renderer_discard_composable_scene_candidate(
    uint64_t token) {
    CjguiWindowsTokenCtx *ctx =
        (CjguiWindowsTokenCtx *)calloc(1u, sizeof(CjguiWindowsTokenCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "discard_cand",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_discard_candidate_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsSetNodeCtx {
    uint64_t token;
    uint32_t nodeIndex;
    CjguiInternalRendererComposableNode node;
    int hasNode;
    char *label;
    char *value;
    char *imageResourcePath;
    char *imageResourceId;
    uint64_t imageResourceVersion;
    uint8_t *bytes;
    uint32_t length;
    int hasBytes;
} CjguiWindowsSetNodeCtx;

static void cjgui_windows_set_node_free(void *raw) {
    CjguiWindowsSetNodeCtx *c = (CjguiWindowsSetNodeCtx *)raw;
    if (!c) return;
    free(c->label);
    free(c->value);
    free(c->imageResourcePath);
    free(c->imageResourceId);
    free(c->bytes);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_set_node_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsSetNodeCtx *c = (CjguiWindowsSetNodeCtx *)raw;
    if (c->hasBytes) {
        return cjgui_win_set_composable_scene_node_bytes_impl(c->token, c->nodeIndex,
            c->hasNode ? &c->node : NULL, c->label, c->value,
            c->imageResourcePath, c->imageResourceId, c->imageResourceVersion,
            c->bytes, c->length);
    }
    return cjgui_win_set_composable_scene_node_impl(c->token, c->nodeIndex,
        c->hasNode ? &c->node : NULL, c->label, c->value, c->imageResourcePath,
        c->imageResourceId, c->imageResourceVersion);
}

static CjguiInternalRendererStatus cjgui_windows_set_node_entry(uint64_t token,
    uint32_t nodeIndex, const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion,
    const uint8_t *bytes, uint32_t length, int hasBytes, const char *apiName) {
    CjguiWindowsSetNodeCtx *ctx =
        (CjguiWindowsSetNodeCtx *)calloc(1u, sizeof(CjguiWindowsSetNodeCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeIndex = nodeIndex;
    if (node) {
        ctx->node = *node;
        ctx->hasNode = 1;
    }
    ctx->label = cjgui_win_dup_string(label);
    ctx->value = cjgui_win_dup_string(value);
    ctx->imageResourcePath = cjgui_win_dup_string(imageResourcePath);
    ctx->imageResourceId = cjgui_win_dup_string(imageResourceId);
    ctx->imageResourceVersion = imageResourceVersion;
    if (hasBytes) {
        ctx->bytes = cjgui_win_dup_bytes(bytes, length);
        ctx->length = length;
        ctx->hasBytes = 1;
        if (length && !ctx->bytes) {
            cjgui_windows_set_node_free(ctx);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
    }
    if ((label && !ctx->label) || (value && !ctx->value) ||
        (imageResourcePath && !ctx->imageResourcePath) ||
        (imageResourceId && !ctx->imageResourceId)) {
        cjgui_windows_set_node_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, apiName,
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_set_node_proc, ctx,
        cjgui_windows_set_node_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_set_node_free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_scene_node(
    uint64_t token, uint32_t nodeIndex,
    const CjguiInternalRendererComposableNode *node, const char *label,
    const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion) {
    return cjgui_windows_set_node_entry(token, nodeIndex, node, label, value,
        imageResourcePath, imageResourceId, imageResourceVersion, NULL, 0u, 0,
        "set_node");
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_scene_node_bytes(
    uint64_t token, uint32_t nodeIndex,
    const CjguiInternalRendererComposableNode *node, const char *label,
    const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion,
    const uint8_t *bytes, uint32_t length) {
    return cjgui_windows_set_node_entry(token, nodeIndex, node, label, value,
        imageResourcePath, imageResourceId, imageResourceVersion, bytes, length,
        1, "set_node_bytes");
}

typedef struct CjguiWindowsSemanticCtx {
    uint64_t token;
    uint32_t nodeIndex;
    char *semanticId;
    char *bindingKey;
    char *rowKey;
    char *parentRowKey;
    char *semanticLabel;
    int isMetadata;
} CjguiWindowsSemanticCtx;

static void cjgui_windows_semantic_free(void *raw) {
    CjguiWindowsSemanticCtx *c = (CjguiWindowsSemanticCtx *)raw;
    if (!c) return;
    free(c->semanticId);
    free(c->bindingKey);
    free(c->rowKey);
    free(c->parentRowKey);
    free(c->semanticLabel);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_semantic_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsSemanticCtx *c = (CjguiWindowsSemanticCtx *)raw;
    if (c->isMetadata) {
        return cjgui_win_set_composable_node_semantic_metadata_impl(c->token, c->nodeIndex,
            c->bindingKey, c->rowKey, c->parentRowKey, c->semanticLabel);
    }
    return cjgui_win_set_composable_node_semantic_identity_impl(c->token, c->nodeIndex,
        c->semanticId);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_node_semantic_identity(
    uint64_t token, uint32_t nodeIndex, const char *semanticId) {
    CjguiWindowsSemanticCtx *ctx =
        (CjguiWindowsSemanticCtx *)calloc(1u, sizeof(CjguiWindowsSemanticCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeIndex = nodeIndex;
    ctx->semanticId = cjgui_win_dup_string(semanticId);
    if (semanticId && !ctx->semanticId) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "semantic_id",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_semantic_proc, ctx,
        cjgui_windows_semantic_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_semantic_free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_node_semantic_metadata(
    uint64_t token, uint32_t nodeIndex, const char *bindingKey,
    const char *rowKey, const char *parentRowKey, const char *semanticLabel) {
    CjguiWindowsSemanticCtx *ctx =
        (CjguiWindowsSemanticCtx *)calloc(1u, sizeof(CjguiWindowsSemanticCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeIndex = nodeIndex;
    ctx->bindingKey = cjgui_win_dup_string(bindingKey);
    ctx->rowKey = cjgui_win_dup_string(rowKey);
    ctx->parentRowKey = cjgui_win_dup_string(parentRowKey);
    ctx->semanticLabel = cjgui_win_dup_string(semanticLabel);
    ctx->isMetadata = 1;
    if ((bindingKey && !ctx->bindingKey) || (rowKey && !ctx->rowKey) ||
        (parentRowKey && !ctx->parentRowKey) ||
        (semanticLabel && !ctx->semanticLabel)) {
        cjgui_windows_semantic_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "semantic_meta",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_semantic_proc, ctx,
        cjgui_windows_semantic_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_semantic_free(ctx);
    return st;
}

/* The paired backend already parses and paints explicit selection-only runs.
 * Platform selection colours (wire tag 2) remain unsupported. */
uint32_t cjgui_internal_renderer_selection_background_version(void) {
    return 1u;
}

typedef struct CjguiWindowsTextRunsCtx {
    uint64_t token;
    uint64_t nodeId;
    char *encoded;
} CjguiWindowsTextRunsCtx;

static void cjgui_windows_text_runs_free(void *raw) {
    CjguiWindowsTextRunsCtx *c = (CjguiWindowsTextRunsCtx *)raw;
    if (!c) return;
    free(c->encoded);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_text_runs_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTextRunsCtx *c = (CjguiWindowsTextRunsCtx *)raw;
    return cjgui_win_set_composable_text_runs_impl(c->token, c->nodeId, c->encoded);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_text_runs(
    uint64_t token, uint64_t nodeId, const char *encoded) {
    CjguiWindowsTextRunsCtx *ctx =
        (CjguiWindowsTextRunsCtx *)calloc(1u, sizeof(CjguiWindowsTextRunsCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nodeId = nodeId;
    ctx->encoded = cjgui_win_dup_string(encoded);
    if (encoded && !ctx->encoded) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "text_runs",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_text_runs_proc, ctx,
        cjgui_windows_text_runs_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_text_runs_free(ctx);
    return st;
}

typedef struct CjguiWindowsStageBgCtx {
    uint64_t token;
    uint64_t projectionVersion;
    uint32_t mode;
    uint32_t colorScheme;
} CjguiWindowsStageBgCtx;

static CjguiInternalRendererStatus cjgui_windows_stage_bg_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsStageBgCtx *c = (CjguiWindowsStageBgCtx *)raw;
    return cjgui_win_stage_window_background_impl(c->token, c->projectionVersion, c->mode,
        c->colorScheme);
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_window_background(
    uint64_t token, uint64_t projectionVersion, uint32_t mode,
    uint32_t colorScheme) {
    CjguiWindowsStageBgCtx *ctx =
        (CjguiWindowsStageBgCtx *)calloc(1u, sizeof(CjguiWindowsStageBgCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->projectionVersion = projectionVersion;
    ctx->mode = mode;
    ctx->colorScheme = colorScheme;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "stage_bg",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_stage_bg_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsBgSnapshotCtx {
    uint64_t token;
    CjguiInternalRendererWindowBackgroundSnapshot snapshot;
} CjguiWindowsBgSnapshotCtx;

static CjguiInternalRendererStatus cjgui_windows_bg_snapshot_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsBgSnapshotCtx *c = (CjguiWindowsBgSnapshotCtx *)raw;
    return cjgui_win_window_background_snapshot_impl(c->token, &c->snapshot);
}

CjguiInternalRendererStatus cjgui_internal_renderer_window_background_snapshot(
    uint64_t token,
    CjguiInternalRendererWindowBackgroundSnapshot *outSnapshot) {
    if (!outSnapshot) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsBgSnapshotCtx *ctx =
        (CjguiWindowsBgSnapshotCtx *)calloc(1u, sizeof(CjguiWindowsBgSnapshotCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "bg_snapshot",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_bg_snapshot_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outSnapshot = ctx->snapshot;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus window_activation_state_impl(uint64_t token,
    int32_t *outKey, int32_t *outMain, int32_t *outAppActive) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !s->hwnd) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    HWND foreground = GetForegroundWindow();
    HWND active = GetActiveWindow();
    if (outKey) *outKey = foreground == s->hwnd;
    if (outMain) *outMain = active == s->hwnd;
    if (outAppActive) {
        DWORD foregroundProcess = 0;
        if (foreground) GetWindowThreadProcessId(foreground, &foregroundProcess);
        *outAppActive = foregroundProcess == GetCurrentProcessId();
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus window_frame_impl(uint64_t token, int64_t *outX,
    int64_t *outY, int64_t *outWidth, int64_t *outHeight) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !s->hwnd) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    RECT rect;
    if (!GetWindowRect(s->hwnd, &rect)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (outX) *outX = rect.left;
    if (outY) *outY = rect.top;
    if (outWidth) *outWidth = rect.right - rect.left;
    if (outHeight) *outHeight = rect.bottom - rect.top;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus diagnostic_workload_impl(uint64_t token,
    CjguiInternalRendererDiagnosticWorkload *outWorkload) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !outWorkload) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    memset(outWorkload, 0, sizeof(*outWorkload));
    outWorkload->sceneVersion = s->sceneVersion;
    outWorkload->frameIndex = s->frameIndex;
    outWorkload->textLayoutPreparationCount = s->textLayoutPreparationCount;
    outWorkload->imageDecodeStartCount = s->imageDecodeStartCount;
    outWorkload->textRasterCount = s->textRasterCount;
    outWorkload->textRasterBytes = s->textRasterBytes;
    outWorkload->textRasterMicros = s->textRasterMicros;
    outWorkload->textUploadCount = s->textUploadCount;
    outWorkload->textUploadBytes = s->textUploadBytes;
    outWorkload->textUploadMicros = s->textUploadMicros;
    outWorkload->textTextureLiveBytes = s->textTextureBytesInUse;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static uint64_t coordinate_lifetime_impl(uint64_t token,
    uint64_t *outSessionGeneration) {
    if (outSessionGeneration) *outSessionGeneration = 0u;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !s->hwnd || !s->sessionGeneration || !s->coordinateEpoch) return 0u;
    if (outSessionGeneration) *outSessionGeneration = s->sessionGeneration;
    return s->coordinateEpoch;
}

static CjguiInternalRendererStatus composable_display_progress_impl(
    uint64_t token, CjguiInternalRendererComposableDisplayProgress *outProgress) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outProgress) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outProgress, 0, sizeof(*outProgress));
    outProgress->submittedFrameIndex = s->frameIndex;
    outProgress->submittedSceneVersion = s->sceneVersion;
    outProgress->currentPointWidth = (double)s->width * 96.0 / (double)(s->dpi ? s->dpi : 96u);
    outProgress->currentPointHeight = (double)s->height * 96.0 / (double)(s->dpi ? s->dpi : 96u);
    outProgress->currentBackingScale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    outProgress->currentDrawableWidthPixels = s->width;
    outProgress->currentDrawableHeightPixels = s->height;
    outProgress->currentGeometryRevision = s->resizeVersion;
    outProgress->submittedPointWidth = outProgress->currentPointWidth;
    outProgress->submittedPointHeight = outProgress->currentPointHeight;
    outProgress->submittedBackingScale = outProgress->currentBackingScale;
    outProgress->submittedDrawableWidthPixels = s->width;
    outProgress->submittedDrawableHeightPixels = s->height;
    outProgress->submittedGeometryRevision = s->resizeVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}
