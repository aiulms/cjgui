/* cjgui_windows_renderer_present.c -- PROTOTYPE generated from cjgui_windows_renderer.c
   选区绘制服务、预览批次、场景绘制与提交、帧证据/回执、呈现票据、设备恢复 */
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

CJGUI_WIN_WHITEBOX_LOCAL void cjgui_win_freeze_frame_evidence(CjguiWindowsRendererSession *s, struct CjguiWindowsScene *scene); /* forward, L8013 */
static void windows_emit_frame_receipt(CjguiWindowsRendererSession *s, const char *stage, HRESULT presentResult); /* forward, L8194 */
static CjguiInternalRendererStatus present_clear_impl(uint64_t token,
    const CjguiInternalRendererClearColor *color,
    CjguiInternalRendererFrameObservation *outObservation); /* forward, L19618 */


/* A failed synchronous frame has no outstanding presentation ticket. Retain
 * device recovery separately, and wake the existing UI message-pump owner. */
static void request_windows_graphics_recovery(CjguiWindowsRendererSession *s,int controlled) {
    s->graphicsRecoveryPending=1u;
    if (controlled) s->graphicsRecoveryControlled=1u;
    if (s->rawWakeEvent) SetEvent(s->rawWakeEvent);
}
static CjguiInternalRendererStatus windows_unsubmitted_present_status(
    CjguiWindowsRendererSession *s,CjguiInternalRendererStatus status) {
    if (status!=CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) return status;
    return s->graphicsRecoveryPending ? CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE :
        CJGUI_INTERNAL_RENDERER_METAL_COMMAND_BUFFER_UNAVAILABLE;
}
static CjguiInternalRendererStatus windows_finish_unsubmitted_gpu_failure(
    CjguiWindowsRendererSession *s, HRESULT priorFailure,
    CjguiInternalRendererStatus status, int forRefresh) {
    HRESULT freshHr = s->lastGraphicsFailure;
    if (freshHr == S_OK) s->lastGraphicsFailure = priorFailure;
    if (cjgui_win_hresult_is_device_lost(freshHr) && !s->graphicsRecoveryPending) {
        request_windows_graphics_recovery(s, 0);
        return forRefresh ? CJGUI_INTERNAL_RENDERER_PRESENT_PENDING :
            CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE;
    }
    return forRefresh ? status : windows_unsubmitted_present_status(s, status);
}
static CjguiInternalRendererStatus present_clear_color(
    CjguiWindowsRendererSession *s, double red, double green, double blue, double alpha) {
    if (!s || !s->device || !s->context || !s->swapChain || !s->renderTarget)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    ID3D11DeviceContext_OMSetRenderTargets(s->context, 1, &s->renderTarget, NULL);
    D3D11_VIEWPORT viewport;
    viewport.TopLeftX = 0.0f; viewport.TopLeftY = 0.0f;
    viewport.Width = (FLOAT)s->width; viewport.Height = (FLOAT)s->height;
    viewport.MinDepth = 0.0f; viewport.MaxDepth = 1.0f;
    ID3D11DeviceContext_RSSetViewports(s->context, 1, &viewport);
    FLOAT color[4] = {(FLOAT)red, (FLOAT)green, (FLOAT)blue, (FLOAT)alpha};
    ID3D11DeviceContext_ClearRenderTargetView(s->context, s->renderTarget, color);
    HRESULT hr = IDXGISwapChain_Present(s->swapChain, 1, 0);
    cjgui_win_trace_startup_paint(s, "present_clear", s->sceneVersion, s->width, s->height, (uint32_t)hr);
    if (hr != S_OK) {
        if (!FAILED(hr)) return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
        s->lastGraphicsFailure = hr;
        if (cjgui_win_hresult_is_device_lost(hr)) {
            request_windows_graphics_recovery(s,0);
            return CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE;
        }
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    s->frameIndex += 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_stage_window_background_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t mode, uint32_t colorScheme) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (mode > 1u || colorScheme > 2u || !projectionVersion)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    s->backgroundProjectionVersion = projectionVersion;
    s->backgroundMode = mode;
    s->backgroundColorScheme = colorScheme;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_window_background_snapshot_impl(
    uint64_t token, CjguiInternalRendererWindowBackgroundSnapshot *outSnapshot) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outSnapshot) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outSnapshot, 0, sizeof(*outSnapshot));
    outSnapshot->acceptedSceneVersion = s->sceneVersion;
    outSnapshot->frameIndex = s->frameIndex;
    outSnapshot->requestRevision = s->backgroundProjectionVersion;
    outSnapshot->requestedMode = s->backgroundMode;
    outSnapshot->backend = 0u;
    outSnapshot->actualMode = 0u;
    outSnapshot->fallbackReason = s->backgroundMode ? 3u : 1u;
    outSnapshot->completion = s->backgroundMode ? 2u : 1u;
    outSnapshot->windowActive = GetForegroundWindow() == s->hwnd ? 1u : 0u;
    outSnapshot->colorScheme = s->backgroundColorScheme;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_composable_viewport_impl(
    uint64_t token, CjguiInternalRendererViewport *outViewport) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outViewport) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    outViewport->width = (uint32_t)floor((double)s->width / scale);
    outViewport->height = (uint32_t)floor((double)s->height / scale);
    outViewport->resizeVersion = s->resizeVersion;
    outViewport->resourceCompletionVersion = 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus present_ticket_stats_impl(
    uint64_t token, CjguiInternalRendererPresentTicketStats *outStats) {
    if (!outStats) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outStats, 0, sizeof(*outStats));
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) { LeaveCriticalSection(&cjgui_win_g_sessionLock); return CJGUI_INTERNAL_RENDERER_INVALID_SESSION; }
    outStats->nextTicketId = (int64_t)(s->presentationTicketNext + 1u);
    outStats->unackedTicketId = s->presentReceiptPublished ? (int64_t)s->presentReceipt.ticketId : 0;
    outStats->acceptedCount = (int64_t)s->presentTicketAcceptedCount;
    outStats->rejectedCount = (int64_t)s->presentTicketRejectedCount;
    outStats->queryCount = (int64_t)s->presentationQueryCount;
    outStats->ackCount = (int64_t)s->presentationAckCount;
    outStats->destroyRefusedCount = (int64_t)s->presentTicketDestroyRefusedCount;
    outStats->available = 1u;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_acknowledge_present_impl(uint64_t token, uint64_t ticketId) {
    if (!ticketId) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus st = CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!s) st = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    else if (s->presentReceiptPublished && s->presentReceipt.ticketId == ticketId) {
        if (!s->presentReceipt.settled) st = CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        else {
            memset(&s->presentReceipt, 0, sizeof(s->presentReceipt));
            s->presentReceiptPublished = 0u;
            s->presentLastAckedTicket = ticketId;
            ++s->presentationAckCount;
            st = CJGUI_INTERNAL_RENDERER_OK;
        }
    } else if (s->presentLastAckedTicket == ticketId) st = CJGUI_INTERNAL_RENDERER_OK;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    return st;
}

/* Called while holding g_sessionLock. A synchronous result stays private;
   only an exposed unknown result contributes to public ticket statistics. */
static void publish_present_receipt_locked(CjguiWindowsRendererSession *s) {
    if (s->presentReceiptPublished) return;
    s->presentReceiptPublished = 1u;
    if (s->presentReceipt.settled) {
        if (s->presentReceipt.decision == CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_ACCEPTED)
            ++s->presentTicketAcceptedCount;
        else ++s->presentTicketRejectedCount;
    }
}


/* Device replacement is an explicit generation transition on the same UI
   thread/window. Document bytes, accepted bindings and DWrite geometry survive;
   GPU resources do not. No failed frame is promoted to accepted. */
CjguiInternalRendererStatus cjgui_win_recover_graphics(CjguiWindowsRendererSession *s,int controlled) {
    controlled=controlled || s->graphicsRecoveryControlled;
    if (controlled && s->context) {
        CjguiInternalRendererStatus drained=cjgui_win_drain_text_flights(s,1000u);
        if (drained!=CJGUI_INTERNAL_RENDERER_OK) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    s->graphicsRecoveryPending=1u;
    if (s->graphicsRecoveryAttempts>=3u) return CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE;
    ++s->graphicsRecoveryAttempts;
    cjgui_win_cancel_mouse_on_coordinate_change(s);
    s->coordinateEpoch=cjgui_win_next_positive_counter(&cjgui_win_g_nextCoordinateEpoch);
    if (s->context) { ID3D11DeviceContext_ClearState(s->context); ID3D11DeviceContext_Flush(s->context); }
    for (uint32_t i=0;i<CJGUI_WINDOWS_TEXT_FLIGHT_CAPACITY;++i)
        cjgui_win_release_text_flight_leases(s,&s->textFlights[i]);
    cjgui_win_release_text_flight_queries(s);
    CjguiWindowsScene *scenes[2]={&s->acceptedScene,&s->candidateScene};
    for (uint32_t a=0;a<2;++a) for (uint32_t i=0;i<scenes[a]->count;++i)
        cjgui_win_release_node_textures_only(&scenes[a]->nodes[i]);
    for (uint32_t i=0;i<CJGUI_WINDOWS_IMAGE_CACHE_CAPACITY;++i) {
        CjguiWindowsTextTextureLease *lease=s->images[i].lease;
        if (!lease) continue;
        if (lease->view) ID3D11ShaderResourceView_Release(lease->view);
        if (lease->texture) ID3D11Texture2D_Release(lease->texture);
        lease->view=NULL; lease->texture=NULL;
    }
    /* GPU resources and prior presentation state belong to the retired device.
       The accepted-source batch is revalidated against the new generation below.
       No receipt from the old swap chain may settle a native or auxiliary
       presentation on the new one, and no spent retry budget survives it. */
    s->selectionPaintDrawnKey=0u;
    s->selectionPaintDrawnVisible=0u;
    s->selectionPaintPresentedKey=0u;
    s->selectionPaintPresentedVisible=0u;
    s->selectionPaintHasPresentation=0u;
    s->selectionPaintServiceTurns=0u;
    s->selectionPaintUnpaintableKey=0u;
    s->selectionPaintUnpaintableTurns=0u;
    s->viewportPaintServiceTurns=0u;
    s->previewPaintServiceTurns=0u;
    s->previewPaintDrawnKey=0u;
    s->previewPaintDrawnScene=0u;
    s->previewPaintDrawnVisible=0u;
    s->previewPaintPresentedKey=0u;
    s->previewPaintPresentedScene=0u;
    s->previewPaintPresentedVisible=0u;
    s->previewPaintHasPresentation=0u;
    cjgui_win_release_graphics(s);
    RECT rect;
    if (!s->hwnd || !GetClientRect(s->hwnd,&rect) || rect.right<=0 || rect.bottom<=0)
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    CjguiInternalRendererStatus status=cjgui_win_create_device_for_window(s,(uint32_t)rect.right,(uint32_t)rect.bottom);
    if (status!=CJGUI_INTERNAL_RENDERER_OK) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    for (uint32_t i=0;i<CJGUI_WINDOWS_IMAGE_CACHE_CAPACITY;++i) {
        CjguiWindowsTextTextureLease *lease=s->images[i].lease;
        if (lease && cjgui_win_create_image_gpu(s,lease)!=CJGUI_INTERNAL_RENDERER_OK)
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    for (uint32_t a=0;a<2;++a) for (uint32_t i=0;i<scenes[a]->count;++i) {
        CjguiWindowsSceneNode *node=&scenes[a]->nodes[i];
        if (!cjgui_win_text_node_kind(node->node.nodeKind) || !node->textLayout || node->textDpi != s->dpi) continue;
        status=cjgui_win_prepare_scene_node_raster(s,scenes[a],i,node);
        if (status!=CJGUI_INTERNAL_RENDERER_OK) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    s->graphicsRecoveryPending=0u;s->graphicsRecoveryAttempts=0u;s->graphicsRecoveryControlled=0u;++s->deviceRecoveryCount;
    s->selectionPaintServiceTurns = 0u;
    s->previewPaintServiceTurns = 0u;
    if (s->acceptedScene.configured) s->resizePaintPending = 1u;
    if (s->pendingResizeWidth || s->pendingResizeHeight) {
        s->pendingResizeWidth = 0u;
        s->pendingResizeHeight = 0u;
        if (s->pendingResizeNotifyNeeded) {
            s->pendingResizeNotifyNeeded = 0u;
            cjgui_win_enqueue_resize_event(s, s->width, s->height);
        }
    }
    (void)cjgui_win_revalidate_preview_batch(s);
    cjgui_win_request_selection_paint_service(s);
    fprintf(stderr,"CJGUI_WINDOWS_DEVICE_RECOVERED token=%llu generation=%llu count=%llu hwnd=%p images=%llu\n",
        (unsigned long long)s->token,(unsigned long long)s->deviceGeneration,
        (unsigned long long)s->deviceRecoveryCount,(void*)s->hwnd,(unsigned long long)s->imageCountInUse);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus prepare_candidate_pending_runs(
    CjguiWindowsRendererSession *s, uint32_t index) {
    CjguiWindowsSceneNode *candidate = &s->candidateScene.nodes[index];
    if (!candidate->candidateValueStaged && !candidate->candidateRetainedBindingValid)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!candidate->candidateRunsPending) return CJGUI_INTERNAL_RENDERER_OK;
    CjguiWindowsTextRunDeclaration *entry = cjgui_win_text_runs_by_id(s, candidate->node.nodeId);
    if (!entry) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    const char *body = candidate->value ? candidate->value : "";
    if (candidate->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
        candidate->label && candidate->label[0]) body = candidate->label;
    CjguiWindowsTextStyleRun *runs = NULL;
    uint32_t count = 0u;
    CjguiInternalRendererStatus status = cjgui_win_parse_style_run_list(entry->encoded, body, &runs, &count);
    free(runs);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    CjguiWindowsSceneNode next;
    status = cjgui_win_clone_scene_node(&next, candidate);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    uint64_t oldRunsBytes = strlen(next.textRuns ? next.textRuns : "");
    uint64_t newRunsBytes = 0u;
    char *copy = cjgui_win_copy_valid_utf8(entry->encoded, CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY,
        &newRunsBytes, &status);
    if (!copy || status != CJGUI_INTERNAL_RENDERER_OK) {
        cjgui_win_release_scene_node(&next);
        return status;
    }
    free(next.textRuns);
    next.textRuns = copy;
    next.ownedBytes = next.ownedBytes - oldRunsBytes + newRunsBytes;
    uint64_t otherBytes = s->candidateScene.ownedBytes - candidate->ownedBytes;
    if (otherBytes > CJGUI_WINDOWS_TEXT_BYTE_CAPACITY ||
        next.ownedBytes > CJGUI_WINDOWS_TEXT_BYTE_CAPACITY - otherBytes) {
        cjgui_win_release_scene_node(&next);
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    /* clone deliberately drops last-generation geometry eligibility. Here
       geometry was supplied to this candidate before Present, so retain it. */
    next.hasGeometry = candidate->hasGeometry;
    next.candidateValueStaged = candidate->candidateValueStaged;
    status = cjgui_win_prepare_scene_node_text(s, &s->candidateScene, index, &next);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        cjgui_win_release_scene_node(&next);
        return status;
    }
    next.candidateRunsPending = 0u;
    cjgui_win_release_scene_node(candidate);
    *candidate = next;
    s->candidateScene.ownedBytes = otherBytes + next.ownedBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}


/* Geometry and color project the currently installed native choice. These
   helpers never create/finish a source install, write owner bytes, or move
   selection. They use the same body/layout/clip as the frame being drawn. */
uint64_t cjgui_win_preview_node_geometry_key(CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *node) {
    if (!s || !node) return 0u;
    uint64_t ids[] = {node->node.nodeId, (uint64_t)node->node.resourceId,
        node->node.nodeKind, node->node.projectionVersion, node->layoutLease,
        node->textLayoutInputKey, s->sessionGeneration, s->dpi};
    double geometry[] = {node->node.x, node->node.y, node->node.width,
        node->node.height, node->geometry.translateX, node->geometry.translateY,
        node->node.clipX, node->node.clipY, node->node.clipWidth,
        node->node.clipHeight, node->node.clipCornerRadius,
        node->textLogicalOffsetX, node->multilineScrollY};
    uint64_t key = cjgui_win_fnv1a64(1469598103934665603ull, ids, sizeof(ids));
    key = cjgui_win_fnv1a64(key, geometry, sizeof(geometry));
    return key ? key : 1u;
}

uint64_t cjgui_win_preview_batch_key(const CjguiWindowsPreviewPaintBatch *batch) {
    if (!batch || !batch->active || !batch->count ||
        batch->count > CJGUI_WINDOWS_PREVIEW_PAINT_FRAGMENT_CAPACITY) return 0u;
    uint64_t key = 1469598103934665603ull;
    key = cjgui_win_fnv1a64(key, &batch->publicationId, sizeof(batch->publicationId));
    key = cjgui_win_fnv1a64(key, &batch->rendererGeneration, sizeof(batch->rendererGeneration));
    key = cjgui_win_fnv1a64(key, &batch->bindingEpoch, sizeof(batch->bindingEpoch));
    key = cjgui_win_fnv1a64(key, &batch->ownerVersion, sizeof(batch->ownerVersion));
    key = cjgui_win_fnv1a64(key, &batch->ownerRevision, sizeof(batch->ownerRevision));
    key = cjgui_win_fnv1a64(key, &batch->projectionId, sizeof(batch->projectionId));
    key = cjgui_win_fnv1a64(key, &batch->sceneVersion, sizeof(batch->sceneVersion));
    key = cjgui_win_fnv1a64(key, &batch->deviceGeneration, sizeof(batch->deviceGeneration));
    key = cjgui_win_fnv1a64(key, &batch->red, sizeof(batch->red));
    key = cjgui_win_fnv1a64(key, &batch->green, sizeof(batch->green));
    key = cjgui_win_fnv1a64(key, &batch->blue, sizeof(batch->blue));
    key = cjgui_win_fnv1a64(key, &batch->alpha, sizeof(batch->alpha));
    key = cjgui_win_fnv1a64(key, batch->fragments,
        batch->count * sizeof(batch->fragments[0]));
    return key ? key : 1u;
}

static int windows_preview_batch_dependencies_match(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene) {
    if (!s || !scene || !scene->configured ||
        !s->previewPaintBatch.active || !s->previewPaintBatch.key ||
        !s->previewPaintBatch.count ||
        s->previewPaintBatch.count > CJGUI_WINDOWS_PREVIEW_PAINT_FRAGMENT_CAPACITY ||
        s->previewPaintBatch.rendererGeneration != s->sessionGeneration ||
        s->previewPaintBatch.bindingEpoch != s->ownedTextSessionBindingEpoch ||
        s->previewPaintBatch.sceneVersion != scene->version) return 0;
    for (uint32_t i = 0; i < s->previewPaintBatch.count; ++i) {
        const CjguiWindowsPreviewPaintFragment *fragment = &s->previewPaintBatch.fragments[i];
        CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(scene, fragment->nodeId);
        if (!node || !node->hasNode || !node->hasGeometry ||
            node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
            node->node.resourceId != fragment->resourceId ||
            node->node.projectionVersion != scene->version || !node->textLayout ||
            node->textDpi != s->dpi || node->layoutLease != fragment->layoutLease ||
            node->textLayoutInputKey != fragment->textLayoutInputKey ||
            cjgui_win_preview_node_geometry_key(s, node) != fragment->geometryKey) return 0;
    }
    return 1;
}

int cjgui_win_preview_batch_matches(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene) {
    return s && s->previewPaintBatch.deviceGeneration == s->deviceGeneration &&
        windows_preview_batch_dependencies_match(s, scene);
}

int cjgui_win_revalidate_preview_batch(CjguiWindowsRendererSession *s) {
    if (!s || !s->previewPaintBatch.active) return 0;
    if (!windows_preview_batch_dependencies_match(s, &s->acceptedScene)) {
        s->previewPaintBatch.active = 0u;
        s->previewPaintDrawnKey = 0u;
        s->previewPaintPresentedKey = 0u;
        s->previewPaintHasPresentation = 0u;
        return 0;
    }
    if (s->previewPaintBatch.deviceGeneration != s->deviceGeneration) {
        s->previewPaintBatch.deviceGeneration = s->deviceGeneration;
        s->previewPaintBatch.key = cjgui_win_preview_batch_key(&s->previewPaintBatch);
        s->previewPaintServiceTurns = 0u;
        s->previewPaintDrawnKey = 0u;
        s->previewPaintDrawnScene = 0u;
        s->previewPaintDrawnVisible = 0u;
        s->previewPaintPresentedKey = 0u;
        s->previewPaintPresentedScene = 0u;
        s->previewPaintPresentedVisible = 0u;
        s->previewPaintHasPresentation = 0u;
    }
    return 1;
}

static CjguiWindowsSceneNode *windows_selection_paint_node(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene) {
    if (!s || !s->hwnd || s->retiring || s->minimized || GetFocus()!=s->hwnd ||
        s->sourceInstallPending || s->pendingOwnedInputEventCount ||
        s->compositionState==WINDOWS_COMPOSITION_MARKED || !s->proxyValueUtf8) return NULL;
    CjguiWindowsSceneNode *n=cjgui_win_scene_node_by_id(scene,s->focusedNodeId);
    if (!n || !n->hasGeometry || !n->layoutLease || !n->textLayout || n->textDpi!=s->dpi ||
        !n->node.isInteractive || n->node.isReadOnly ||
        n->node.resourceId!=s->focusedResourceId || n->node.nodeKind!=s->focusedNodeKind ||
        (n->node.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
         n->node.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
         n->node.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)) return NULL;
    if (s->ownedTextSessionEnabled && (n->node.nodeId!=s->ownedTextSessionNodeId ||
        n->node.resourceId!=s->ownedTextSessionResourceId ||
        n->node.nodeKind!=s->ownedTextSessionNodeKind || !s->ownedTextSessionBindingEpoch)) return NULL;
    return n;
}
/* Focus-bound identity for the native input proxy only. Preview display fragments
   use windows_preview_batch_dependencies_match and must not pass through this
   focus/owned-node gate; their ranges are pinned to each accepted fragment layout. */
static uint64_t windows_selection_paint_identity(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene, CjguiWindowsSceneNode **outNode) {
    CjguiWindowsSceneNode *n=windows_selection_paint_node(s,scene);
    if (outNode) *outNode=n;
    if (!n) return 0;
    uint64_t ids[]={s->sessionGeneration,n->node.nodeId,(uint64_t)n->node.resourceId,
        n->node.nodeKind,n->layoutLease,n->textLayoutInputKey,s->dpi,
        s->selectionStart16,s->selectionEnd16,s->ownedTextSessionBindingEpoch,
        s->rangeProxyGeneration,s->rangeSelectionRevision,(uint64_t)s->rangeOwnerVersion};
    double geometry[]={n->node.x,n->node.y,n->node.width,n->node.height,
        n->geometry.translateX,n->geometry.translateY,n->node.clipX,n->node.clipY,
        n->node.clipWidth,n->node.clipHeight,n->textLogicalOffsetX,n->multilineScrollY};
    uint64_t key=cjgui_win_fnv1a64(1469598103934665603ull,ids,sizeof(ids));
    key=cjgui_win_fnv1a64(key,geometry,sizeof(geometry));
    if (!key) key=1;
    return key;
}
static uint64_t windows_selection_paint_key(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene) {
    CjguiWindowsSceneNode *n=NULL;
    uint64_t key=windows_selection_paint_identity(s,scene,&n);
    if (!key) return 0;
    /* A paint key is bookkeeping, never a substitute for full proxy bytes. */
    if (strcmp((const char*)s->proxyValueUtf8,n->value?n->value:"")!=0) return 0;
    return key;
}
/* True once three completed draws failed to carry this exact wanted caret.
   Deliberately independent of selectionPaintVisible: the history must cap an
   unpaintable key through both blink phases instead of re-arming it on the
   first hidden phase. */
static int windows_native_overlay_key_is_unpaintable_capped(const CjguiWindowsRendererSession *s) {
    return s && s->selectionPaintDesiredKey &&
        s->selectionPaintUnpaintableKey == s->selectionPaintDesiredKey &&
        s->selectionPaintUnpaintableTurns >= CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS;
}
static void update_windows_selection_paint(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene) {
    uint64_t key=windows_selection_paint_key(s,scene);
    uint64_t now=cjgui_internal_renderer_owner_clock_ns();
    UINT blink=GetCaretBlinkTime();
    int finiteBlink=key && s->selectionStart16==s->selectionEnd16 &&
        blink && blink!=INFINITE;
    if (key!=s->selectionPaintDesiredKey) {
        s->selectionPaintDesiredKey=key;s->selectionPaintStartedNs=now;
        s->selectionPaintBlinkPhase=(finiteBlink || key==0u)?0u:UINT64_MAX;
        s->selectionPaintServiceTurns=0u;
        s->selectionPaintUnpaintableKey=0u;
        s->selectionPaintUnpaintableTurns=0u;
    }
    s->selectionPaintVisible=key!=0;
    if (finiteBlink) {
        uint64_t elapsed=now>=s->selectionPaintStartedNs?now-s->selectionPaintStartedNs:0;
        uint64_t phase=elapsed/((uint64_t)blink*1000000ull);
        s->selectionPaintVisible=(phase&1u)==0u;
        /* R10/R14/R15: every blink edge re-arms a caret whose earlier service
           was refused transiently (draw errors, busy text flights, rejected
           Presents, skipped odd phases). A caret the draw never carried keeps
           its independent unpaintable history; that history alone caps it. */
        if (phase!=s->selectionPaintBlinkPhase) {
            s->selectionPaintBlinkPhase=phase;
            /* Only an exhausted budget needs re-arming; retracting a partly
               spent one would refund work already charged inside this blink. */
            if (s->selectionPaintServiceTurns>=CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS &&
                !windows_native_overlay_key_is_unpaintable_capped(s))
                s->selectionPaintServiceTurns=0u;
        }
    } else if (key!=0) {
        /* R18: zero/INFINITE blink or a non-empty range means continuous
           visibility. Leaving finite blink is itself a phase change, so one
           refused show may retry; staying continuous keeps the cap latched. */
        if (s->selectionPaintBlinkPhase!=UINT64_MAX) {
            s->selectionPaintBlinkPhase=UINT64_MAX;
            if (s->selectionPaintServiceTurns>=CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS &&
                !windows_native_overlay_key_is_unpaintable_capped(s))
                s->selectionPaintServiceTurns=0u;
        }
    } else if (s->selectionPaintHasPresentation && s->selectionPaintPresentedVisible) {
        /* R19: a focus-loss hide only fails on transient draw/Present errors.
           Re-arm once per blink cadence (default 500 ms) so a stale visible
           caret cannot stick forever without spinning inside one cadence. */
        uint64_t intervalMs = (blink && blink != INFINITE) ? (uint64_t)blink : 500ull;
        uint64_t elapsed = now >= s->selectionPaintStartedNs ? now - s->selectionPaintStartedNs : 0u;
        uint64_t phase = elapsed / (intervalMs * 1000000ull);
        if (phase != s->selectionPaintBlinkPhase) {
            s->selectionPaintBlinkPhase = phase;
            if (s->selectionPaintServiceTurns >= CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS)
                s->selectionPaintServiceTurns = 0u;
        }
    }
}
/* Record what a successfully submitted frame actually contained. Called only on a
   Present that did not fail: a rejected Present leaves the obligation intact so the
   next turn retries the same work instead of reporting a picture that never landed. */
static void windows_settle_selection_paint_presentation(
    CjguiWindowsRendererSession *s) {
    s->selectionPaintPresentedKey=s->selectionPaintDrawnKey;
    s->selectionPaintPresentedVisible=s->selectionPaintDrawnVisible;
    s->selectionPaintHasPresentation=1u;
}

CJGUI_WIN_WHITEBOX_LOCAL void cjgui_win_settle_preview_paint_presentation(CjguiWindowsRendererSession *s) {
    if (!s || !s->previewPaintBatch.active || !s->previewPaintDrawnKey ||
        s->previewPaintDrawnKey != s->previewPaintBatch.key ||
        s->previewPaintDrawnScene != s->previewPaintBatch.sceneVersion ||
        !s->previewPaintDrawnVisible) return;
    s->previewPaintPresentedKey = s->previewPaintDrawnKey;
    s->previewPaintPresentedScene = s->previewPaintDrawnScene;
    s->previewPaintPresentedVisible = 1u;
    s->previewPaintHasPresentation = 1u;
}

/* Credit a native-input selection only when its range overlay was part of the draw.
   Preview text fragments have their own batch identity and settlement path below. */
static void windows_record_selection_paint_drawn(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene) {
    CjguiWindowsSceneNode *node = NULL;
    uint64_t drawn = s && !cjgui_win_selection_paint_disabled() &&
        s->selectionPaintDesiredKey && s->selectionPaintVisible &&
        windows_selection_paint_identity(s, scene, &node) && node ?
        s->selectionPaintDesiredKey : 0u;
    s->selectionPaintDrawnKey = drawn;
    s->selectionPaintDrawnVisible = drawn ? s->selectionPaintVisible : 0u;
}

/* Consult what the completed draw actually carried. Called once per successful
   draw scene: a visible, wanted caret that is absent is unpaintable work; a
   frame that carried it proves the caret is paintable again. Hidden frames and
   resize snapshots never change this history. */
static void windows_record_selection_paint_unpaintable(CjguiWindowsRendererSession *s) {
    if (!s || !s->selectionPaintVisible || !s->selectionPaintDesiredKey) return;
    if (s->selectionPaintDrawnVisible &&
        s->selectionPaintDrawnKey == s->selectionPaintDesiredKey) {
        s->selectionPaintUnpaintableKey = 0u;
        s->selectionPaintUnpaintableTurns = 0u;
        return;
    }
    s->selectionPaintUnpaintableKey = s->selectionPaintDesiredKey;
    if (s->selectionPaintUnpaintableTurns < CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS)
        ++s->selectionPaintUnpaintableTurns;
}

static int windows_native_overlay_paint_pending(CjguiWindowsRendererSession *s) {
    if (!s) return 0;
    if (s->selectionPaintVisible)
        return !s->selectionPaintHasPresentation || !s->selectionPaintPresentedVisible ||
            s->selectionPaintDesiredKey != s->selectionPaintPresentedKey;
    return s->selectionPaintHasPresentation && s->selectionPaintPresentedVisible != 0u;
}

static int windows_viewport_paint_pending(CjguiWindowsRendererSession *s) {
    return s && s->multilineViewportPaintPending != 0u;
}

static int windows_native_selection_paint_pending(CjguiWindowsRendererSession *s) {
    return windows_viewport_paint_pending(s) || windows_native_overlay_paint_pending(s);
}

static int windows_preview_selection_paint_pending(CjguiWindowsRendererSession *s) {
    if (!s) return 0;
    return cjgui_win_preview_batch_matches(s, &s->acceptedScene) &&
        (!s->previewPaintHasPresentation ||
         s->previewPaintPresentedKey != s->previewPaintBatch.key ||
         s->previewPaintPresentedScene != s->previewPaintBatch.sceneVersion ||
         !s->previewPaintPresentedVisible);
}

static int windows_selection_paint_pending(CjguiWindowsRendererSession *s) {
    return windows_native_selection_paint_pending(s) ||
        windows_preview_selection_paint_pending(s);
}

/* An unchanged visible caret that three OK draws never carried is exhausted.
   The history is per desired key and survives blink phases and unrelated
   hidden full-scene accepts; only a frame that carried the caret clears it. */
static int windows_native_overlay_is_unpaintable_capped(const CjguiWindowsRendererSession *s) {
    return s && s->selectionPaintVisible && windows_native_overlay_key_is_unpaintable_capped(s);
}

static int windows_selection_paint_has_service_budget(CjguiWindowsRendererSession *s) {
    if (!s) return 0;
    return (windows_native_overlay_paint_pending(s) &&
            !windows_native_overlay_is_unpaintable_capped(s) &&
            s->selectionPaintServiceTurns < CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS) ||
        (windows_viewport_paint_pending(s) &&
         s->viewportPaintServiceTurns < CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS) ||
        (windows_preview_selection_paint_pending(s) &&
         s->previewPaintServiceTurns < CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS);
}

/* Hand an unmet selection-paint obligation to the pump wake the renderer already
   uses, so a publication that did not carry the staged decoration gets one service
   turn instead of waiting for the next pointer message. Signals only while a turn
   could actually make progress: it never re-arms once the picture is settled, and it
   stays silent while retired/minimized/recovering, where refresh_windows_selection_paint
   would return without doing the work. No timer, no poll shortening, no busy loop. */
void cjgui_win_request_selection_paint_service(CjguiWindowsRendererSession *s) {
    if (!s->rawWakeEvent || !s->acceptedScene.configured || s->retiring || s->minimized ||
        s->graphicsRecoveryPending || !s->renderTarget) return;
    if (!windows_selection_paint_pending(s)) return;
    /* Arm only while another draw turn could still change the picture. Once the
       bounded service is spent, re-signalling would keep the pump spinning on work
       that cannot produce the decoration. */
    if (!windows_selection_paint_has_service_budget(s)) return;
    SetEvent(s->rawWakeEvent);
}

/* Validate the bounded post-image against this candidate's immutable mirror.
   Version alone is insufficient when a mirror is stale or re-windowed. */
int cjgui_win_observation_body_matches(int64_t mirrorStart, const char *body,
    int64_t postStart, const char *postBody, int64_t editStart, int64_t editEnd) {
    if (!body || !postBody || mirrorStart < 0 || postStart < 0 || editStart < 0 || editEnd < editStart)
        return 0;
    size_t bn = strlen(body), pn = strlen(postBody);
    if (bn > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY || pn > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY ||
        bn > (uint64_t)INT64_MAX - (uint64_t)mirrorStart ||
        pn > (uint64_t)INT64_MAX - (uint64_t)postStart) return 0;
    int64_t be = mirrorStart + (int64_t)bn, pe = postStart + (int64_t)pn;
    if (editStart < mirrorStart || editEnd > be || editStart < postStart || editEnd > pe) return 0;
    int64_t lo = mirrorStart > postStart ? mirrorStart : postStart;
    int64_t hi = be < pe ? be : pe;
    return hi > lo && memcmp(body + (lo - mirrorStart), postBody + (lo - postStart),
        (size_t)(hi - lo)) == 0;
}

static int windows_observation_identity_matches(const CjguiWindowsInputObservation *o,
    uint64_t scene, uint64_t generation, uint64_t instance, uint64_t node,
    uint64_t resource, uint64_t binding, const char *body) {
    return o->valid && body && o->sceneVersion == scene && o->identity[0] == instance &&
        o->identity[1] == generation && o->identity[2] == node && o->identity[3] == resource &&
        o->identity[4] == binding && o->identity[5] && o->identity[6] && o->identity[9] &&
        o->bodyBytes == strlen(body) && o->bodyHash ==
        cjgui_win_fnv1a64(1469598103934665603ull, body, strlen(body));
}

static void windows_observation_present(CjguiWindowsRendererSession *s, uint64_t acceptedNs) {
    CjguiWindowsInputObservation *o = &s->acceptedScene.inputObservation;
    if (!o->valid || acceptedNs < o->identity[9] || !s->hwnd ||
        !IsWindowVisible(s->hwnd) || IsIconic(s->hwnd)) return;
    CjguiWindowsSceneNode *n = NULL;
    for (uint32_t i = 0; i < s->acceptedScene.count; ++i) {
        if (s->acceptedScene.nodes[i].node.nodeId == o->identity[2]) { n = &s->acceptedScene.nodes[i]; break; }
    }
    if (!n || !windows_observation_identity_matches(o, s->acceptedScene.version,
        s->sessionGeneration, s->rangeWindowToken, n->node.nodeId,
        (uint64_t)n->node.resourceId, s->ownedTextSessionBindingEpoch, n->value) || !n->textLayout || (!n->textView && !n->textBands) ||
        n->node.textAlpha <= 0.0 || n->textMaskNonzeroPixels == 0 ||
        o->editStart < o->mirrorStart || o->editEnd < o->editStart ||
        o->editEnd - o->mirrorStart > o->bodyBytes) return;
    uint32_t a = 0, z = 0;
    if (cjgui_win_validate_text_grapheme_boundary(n->value, o->bodyBytes,
        o->editStart - o->mirrorStart, &a) != CJGUI_INTERNAL_RENDERER_OK ||
        cjgui_win_validate_text_grapheme_boundary(n->value, o->bodyBytes,
        o->editEnd - o->mirrorStart, &z) != CJGUI_INTERNAL_RENDERER_OK) return;
    FLOAT x = (FLOAT)(n->node.x + n->geometry.translateX + n->textLogicalOffsetX);
    FLOAT y = (FLOAT)(n->node.y + n->geometry.translateY - n->multilineScrollY);
    DWRITE_HIT_TEST_METRICS metrics[32]; UINT32 count = 0;
    HRESULT hr;
    if (z > a) {
        hr = IDWriteTextLayout_HitTestTextRange(n->textLayout, a, z-a, x, y, metrics, 32, &count);
    } else {
        FLOAT lx = 0, ly = 0;
        hr = IDWriteTextLayout_HitTestTextPosition(n->textLayout, a, FALSE, &lx, &ly, metrics);
        metrics[0].left = x + lx; metrics[0].top = y + ly;
        metrics[0].width = 1.0f; count = 1;
    }
    if (FAILED(hr) || !count || count > 32) return;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    double left = fmax(0, fmax(n->node.clipX, n->node.x + n->geometry.translateX));
    double top = fmax(0, fmax(n->node.clipY, n->node.y + n->geometry.translateY));
    double right = fmin(s->width / scale, n->node.x + n->geometry.translateX + n->node.width);
    double bottom = fmin(s->height / scale, n->node.y + n->geometry.translateY + n->node.height);
    if (n->node.clipWidth > 0) right = fmin(right, n->node.clipX + n->node.clipWidth);
    if (n->node.clipHeight > 0) bottom = fmin(bottom, n->node.clipY + n->node.clipHeight);
    /* Conservative inner rectangle also excludes rounded corner cut-outs. */
    double radius = n->node.clipCornerRadius;
    if (radius > 0) { left += radius; top += radius; right -= radius; bottom -= radius; }
    for (UINT32 i = 0; i < count; ++i) {
        if (!(metrics[i].width > 0 && metrics[i].height > 0) || metrics[i].left < left ||
            metrics[i].top < top || metrics[i].left + metrics[i].width > right ||
            metrics[i].top + metrics[i].height > bottom) return;
    }
    fprintf(stderr, "R7_PRESENT instance=%llu generation=%llu node=%llu resource=%llu binding=%llu nonce=%llu seq=%llu ticket=%llu owner_version=%llu owner_ns=%llu context=%llu proxy=%llu scene=%llu preparation=%llu mirror_start=%llu body_bytes=%llu body_hash=%llu edit_start=%llu edit_end=%llu accepted_ns=%llu frame=%llu visible_rects=%u\n",
        (unsigned long long)o->identity[0], (unsigned long long)o->identity[1],
        (unsigned long long)o->identity[2], (unsigned long long)o->identity[3],
        (unsigned long long)o->identity[4], (unsigned long long)o->identity[5],
        (unsigned long long)o->identity[6], (unsigned long long)o->identity[7],
        (unsigned long long)o->identity[8], (unsigned long long)o->identity[9],
        (unsigned long long)o->identity[10], (unsigned long long)o->identity[11],
        (unsigned long long)o->sceneVersion, (unsigned long long)o->preparationId,
        (unsigned long long)o->mirrorStart, (unsigned long long)o->bodyBytes,
        (unsigned long long)o->bodyHash, (unsigned long long)o->editStart,
        (unsigned long long)o->editEnd, (unsigned long long)acceptedNs,
        (unsigned long long)s->frameIndex, count);
    fflush(stderr);
    o->valid = 0; /* Repainting the same accepted scene is not a new receipt. */
}

static CjguiInternalRendererStatus draw_windows_selection_paint(CjguiWindowsRendererSession *s,
    CjguiWindowsSceneNode *n,FLOAT scale,FLOAT opacity,int caret,
    const CjguiWindowsRotation *rotation) {
    if (cjgui_win_selection_paint_disabled() || !s->selectionPaintDesiredKey || !s->selectionPaintVisible ||
        n->node.nodeId!=s->focusedNodeId || !n->textLayout || n->textDpi!=s->dpi) return CJGUI_INTERNAL_RENDERER_OK;
    uint32_t a=s->selectionStart16,z=s->selectionEnd16;
    if (z<a) { uint32_t t=a;a=z;z=t; }
    if ((a==z)!=!!caret) return CJGUI_INTERNAL_RENDERER_OK;
    uint64_t bytes=0;uint32_t units=0;
    CjguiInternalRendererStatus st=cjgui_win_text_layout_units(n->value?n->value:"",&bytes,&units);
    if (st!=CJGUI_INTERNAL_RENDERER_OK || z>units) return CJGUI_INTERNAL_RENDERER_OK;
    FLOAT x=(FLOAT)(n->node.x+n->geometry.translateX+n->textLogicalOffsetX);
    FLOAT y=(FLOAT)(n->node.y+n->geometry.translateY-n->multilineScrollY);
    if (caret) {
        FLOAT localX=0,localY=0;DWRITE_HIT_TEST_METRICS hit={0};
        HRESULT hr=IDWriteTextLayout_HitTestTextPosition(n->textLayout,a,FALSE,&localX,&localY,&hit);
        if (FAILED(hr)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        FLOAT color[4]={(FLOAT)n->node.textRed,(FLOAT)n->node.textGreen,
            (FLOAT)n->node.textBlue,(FLOAT)n->node.textAlpha*opacity};
        return cjgui_win_draw_scene_quad_rotated(s,(x+localX)*scale,(y+localY)*scale,scale,
            (hit.height>0?hit.height:(FLOAT)(n->node.fontSize*1.25))*scale,color,NULL,rotation);
    }
    DWRITE_HIT_TEST_METRICS local[32],*rects=local;UINT32 count=0;
    HRESULT hr=IDWriteTextLayout_HitTestTextRange(n->textLayout,a,z-a,x,y,local,32,&count);
    uint64_t scratch=0;
    if (hr==HRESULT_FROM_WIN32(ERROR_INSUFFICIENT_BUFFER)) {
        if (!count || count>units+1u) return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        scratch=(uint64_t)count*sizeof(*rects);
        if (!cjgui_win_text_budget_reserve_scratch(s,scratch)) return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        rects=(DWRITE_HIT_TEST_METRICS*)malloc((size_t)scratch);
        if (!rects) { cjgui_win_text_budget_release_scratch(s,scratch);return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
        UINT32 capacity=count;
        hr=IDWriteTextLayout_HitTestTextRange(n->textLayout,a,z-a,x,y,rects,capacity,&count);
        if (count>capacity) hr=HRESULT_FROM_WIN32(ERROR_INSUFFICIENT_BUFFER);
    }
    st=FAILED(hr)?CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR:CJGUI_INTERNAL_RENDERER_OK;
    FLOAT color[4]={0.15f,0.45f,0.9f,0.28f*opacity};
    for (UINT32 i=0;i<count&&st==CJGUI_INTERNAL_RENDERER_OK;i++) {
        DWRITE_HIT_TEST_METRICS *r=&rects[i];
        if (r->width>0&&r->height>0) st=cjgui_win_draw_scene_quad_rotated(s,r->left*scale,r->top*scale,
            r->width*scale,r->height*scale,color,NULL,rotation);
    }
    if (scratch) { free(rects);cjgui_win_text_budget_release_scratch(s,scratch); }
    return st;
}

static int windows_selection_draw_observation_enabled(void) {
    return getenv("PHAROS_WINDOWS_FRAME_RECEIPT") != NULL;
}
static CjguiWindowsSelectionDrawRow *windows_observe_selection_node(
    CjguiWindowsRendererSession *s, CjguiWindowsSceneNode *n) {
    if (!windows_selection_draw_observation_enabled() || !n || !n->textLayout ||
        n->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) return NULL;
    CjguiWindowsSelectionDrawFacts *f=&s->selectionDrawFacts;
    for(uint32_t i=0;i<f->count;++i)if(f->rows[i].nodeId==n->node.nodeId)return &f->rows[i];
    if(f->count>=CJGUI_WINDOWS_ROI_NODE_CAPACITY){f->overflow=1;return NULL;}
    CjguiWindowsSelectionDrawRow *r=&f->rows[f->count++];memset(r,0,sizeof(*r));
    r->nodeId=n->node.nodeId;r->resourceId=n->node.resourceId;r->layoutLease=n->layoutLease;
    r->inputKey=n->textLayoutInputKey;r->geometryKey=cjgui_win_preview_node_geometry_key(s,n);
    const char *body=n->value?n->value:"";r->bodyBytes=strlen(body);
    r->bodyHash=cjgui_win_fnv1a64(1469598103934665603ull,body,(size_t)r->bodyBytes);
    r->originX=n->node.x+n->geometry.translateX+n->textLogicalOffsetX;
    r->originY=n->node.y+n->geometry.translateY-n->multilineScrollY;
    r->clipX=n->node.clipX;r->clipY=n->node.clipY;
    r->clipWidth=n->node.clipWidth;r->clipHeight=n->node.clipHeight;
    return r;
}
static void windows_observe_selection_range(CjguiWindowsRendererSession *s,
    CjguiWindowsSceneNode *n,uint32_t source,uint32_t start,uint32_t end,int painted) {
    CjguiWindowsSelectionDrawRow *r=windows_observe_selection_node(s,n);if(!r)return;
    r->source=source;
    if(r->rangeCount>=CJGUI_WINDOWS_ROI_RANGE_CAPACITY){r->overflow=1;s->selectionDrawFacts.overflow=1;return;}
    uint32_t i=r->rangeCount++;r->start16[i]=start;r->end16[i]=end;r->painted[i]=painted?1u:0u;
}

static CjguiInternalRendererStatus draw_windows_selection_range(
    CjguiWindowsRendererSession *s, CjguiWindowsSceneNode *node, FLOAT scale,
    FLOAT opacity, uint32_t start16, uint32_t end16, const FLOAT baseColor[4],
    int *outPainted, const CjguiWindowsRotation *rotation) {
    if (outPainted) *outPainted = 0;
    if (!s || !node || !node->textLayout || !node->value || !baseColor ||
        start16 > end16) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (cjgui_win_selection_paint_disabled() || start16 == end16) return CJGUI_INTERNAL_RENDERER_OK;
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    UINT32 metricCount = 0u;
    HRESULT hr = IDWriteTextLayout_HitTestTextRange(node->textLayout, start16,
        end16 - start16, 0.0f, 0.0f, NULL, 0u, &metricCount);
    if (!metricCount) return SUCCEEDED(hr) ? CJGUI_INTERNAL_RENDERER_OK :
        (hr == E_NOT_SUFFICIENT_BUFFER || hr == HRESULT_FROM_WIN32(ERROR_INSUFFICIENT_BUFFER)
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR);
    if (metricCount > 16384u)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    uint64_t scratchBytes = (uint64_t)metricCount * sizeof(DWRITE_HIT_TEST_METRICS);
    if (!cjgui_win_text_budget_reserve_scratch(s, scratchBytes))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    DWRITE_HIT_TEST_METRICS *metrics = (DWRITE_HIT_TEST_METRICS *)calloc(
        metricCount, sizeof(*metrics));
    if (!metrics) {
        cjgui_win_text_budget_release_scratch(s, scratchBytes);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    UINT32 actualCount = 0u;
    FLOAT originX = (FLOAT)(node->node.x + node->geometry.translateX + node->textLogicalOffsetX);
    FLOAT originY = (FLOAT)(node->node.y + node->geometry.translateY - node->multilineScrollY);
    hr = IDWriteTextLayout_HitTestTextRange(node->textLayout, start16,
        end16 - start16, originX, originY, metrics, metricCount, &actualCount);
    if (FAILED(hr) || actualCount > metricCount) status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    else status = CJGUI_INTERNAL_RENDERER_OK;
    FLOAT color[4] = {baseColor[0], baseColor[1], baseColor[2], baseColor[3] * opacity};
    double clipLeft = node->node.clipWidth > 0.0 ? node->node.clipX * scale : 0.0;
    double clipTop = node->node.clipHeight > 0.0 ? node->node.clipY * scale : 0.0;
    double clipRight = node->node.clipWidth > 0.0
        ? (node->node.clipX + node->node.clipWidth) * scale : (double)s->width;
    double clipBottom = node->node.clipHeight > 0.0
        ? (node->node.clipY + node->node.clipHeight) * scale : (double)s->height;
    int painted = 0;
    for (UINT32 i = 0; i < actualCount && status == CJGUI_INTERNAL_RENDERER_OK; ++i) {
        const DWRITE_HIT_TEST_METRICS *rect = &metrics[i];
        if (!(rect->width > 0.0f && rect->height > 0.0f)) continue;
        double left = (double)rect->left * scale, top = (double)rect->top * scale;
        double right = left + (double)rect->width * scale;
        double bottom = top + (double)rect->height * scale;
        if (right <= clipLeft || left >= clipRight || bottom <= clipTop || top >= clipBottom)
            continue;
        status = cjgui_win_draw_scene_quad_rotated(s, (FLOAT)left, (FLOAT)top,
            (FLOAT)(right - left), (FLOAT)(bottom - top), color, NULL, rotation);
        if (status == CJGUI_INTERNAL_RENDERER_OK) painted = 1;
    }
    free(metrics);
    cjgui_win_text_budget_release_scratch(s, scratchBytes);
    if (outPainted) *outPainted = painted;
    return status;
}

static const CjguiWindowsPreviewPaintFragment *windows_preview_fragment_for_node(
    const CjguiWindowsPreviewPaintBatch *batch, uint64_t nodeId) {
    if (!batch || !batch->active || !nodeId) return NULL;
    for (uint32_t i = 0; i < batch->count; ++i)
        if (batch->fragments[i].nodeId == nodeId) return &batch->fragments[i];
    return NULL;
}

static CjguiInternalRendererStatus draw_windows_selection_decoration(
    CjguiWindowsRendererSession *s, CjguiWindowsSceneNode *node, FLOAT scale,
    FLOAT opacity, int batchEligible, int *outBatchPainted,
    const CjguiWindowsRotation *rotation) {
    if (outBatchPainted) *outBatchPainted = 0;
    if (!s || !node || cjgui_win_selection_paint_disabled() || !node->textLayout || node->textDpi != s->dpi)
        return CJGUI_INTERNAL_RENDERER_OK;
    const CjguiWindowsPreviewPaintFragment *fragment = batchEligible
        ? windows_preview_fragment_for_node(&s->previewPaintBatch, node->node.nodeId) : NULL;
    (void)windows_observe_selection_node(s,node);
    if (fragment) {
        if (fragment->end16 == fragment->start16) {
            windows_observe_selection_range(s,node,1u,fragment->start16,fragment->end16,0);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        FLOAT color[4] = {s->previewPaintBatch.red, s->previewPaintBatch.green,
            s->previewPaintBatch.blue, s->previewPaintBatch.alpha};
        int painted = 0;
        CjguiInternalRendererStatus status = draw_windows_selection_range(s, node,
            scale, opacity, fragment->start16, fragment->end16, color, &painted, rotation);
        if (status==CJGUI_INTERNAL_RENDERER_OK)
            windows_observe_selection_range(s,node,1u,fragment->start16,fragment->end16,painted);
        if (outBatchPainted) *outBatchPainted = painted;
        return status;
    }
    if (!node->textRuns || !node->textRuns[0]) return CJGUI_INTERNAL_RENDERER_OK;
    CjguiWindowsTextStyleRun *runs = NULL;
    uint32_t count = 0u;
    CjguiInternalRendererStatus status = cjgui_win_parse_style_run_list(
        node->textRuns, node->value ? node->value : "", &runs, &count);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    for (uint32_t i = 0; i < count && status == CJGUI_INTERNAL_RENDERER_OK; ++i) {
        const CjguiWindowsTextStyleRun *run = &runs[i];
        if (!run->selectionBackgroundOnly || run->end16 <= run->start16) continue;
        FLOAT color[4] = {run->backgroundRed, run->backgroundGreen,
            run->backgroundBlue, run->backgroundAlpha};
        int painted=0;
        status = draw_windows_selection_range(s, node, scale, opacity,
            run->start16, run->end16, color, &painted, rotation);
        if(status==CJGUI_INTERNAL_RENDERER_OK)
            windows_observe_selection_range(s,node,2u,run->start16,run->end16,painted);
    }
    free(runs);
    return status;
}

static void windows_record_preview_paint_drawn(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene, int batchEligible, int batchPainted) {
    if (!s) return;
    s->previewPaintDrawnKey = 0u;
    s->previewPaintDrawnScene = 0u;
    s->previewPaintDrawnVisible = 0u;
    if (!batchEligible || !scene ||
        cjgui_win_selection_paint_disabled() || !cjgui_win_preview_batch_matches(s, scene)) return;
    int anyNonempty = 0;
    for (uint32_t i = 0; i < s->previewPaintBatch.count; ++i)
        if (s->previewPaintBatch.fragments[i].end16 > s->previewPaintBatch.fragments[i].start16)
            anyNonempty = 1;
    if (anyNonempty && !batchPainted) return;
    s->previewPaintDrawnKey = s->previewPaintBatch.key;
    s->previewPaintDrawnScene = scene->version;
    s->previewPaintDrawnVisible = 1u;
}

static CjguiInternalRendererStatus draw_windows_scene(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene, CjguiWindowsTextFlight **outFlight) {
    if (((s->pendingResizeWidth && s->pendingResizeHeight) || !s->renderTarget) &&
        s->swapChain && s->device && !s->graphicsRecoveryPending) {
        CjguiInternalRendererStatus status = cjgui_win_ensure_swap_chain_ready(s);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    }
    if (!s->sceneVertexShader || !s->sceneInputLayout || !s->renderTarget)
        return CJGUI_INTERNAL_RENDERER_METAL_LAYER_UNAVAILABLE;
    if (scene == &s->acceptedScene) (void)cjgui_win_revalidate_preview_batch(s);
    update_windows_selection_paint(s,scene);
    int batchEligible = cjgui_win_preview_batch_matches(s, scene);
    int batchPainted = 0;
    if(windows_selection_draw_observation_enabled()) {
        CjguiWindowsSelectionDrawFacts *f=&s->selectionDrawFacts;memset(f,0,sizeof(*f));
        f->scene=scene->version;f->renderer=s->sessionGeneration;f->device=s->deviceGeneration;
        f->binding=s->ownedTextSessionBindingEpoch;f->batchEligible=batchEligible?1u:0u;
        if(batchEligible)f->batch=s->previewPaintBatch;
    }
    s->previewPaintDrawnKey = 0u;
    s->previewPaintDrawnScene = 0u;
    s->previewPaintDrawnVisible = 0u;
    CjguiWindowsTextFlight *flight = NULL;
    CjguiInternalRendererStatus status = cjgui_win_begin_text_flight(s, scene, &flight);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    ID3D11DeviceContext_OMSetRenderTargets(s->context, 1, &s->renderTarget, NULL);
    D3D11_VIEWPORT viewport = {0.0f, 0.0f, (FLOAT)s->width, (FLOAT)s->height, 0.0f, 1.0f};
    ID3D11DeviceContext_RSSetViewports(s->context, 1, &viewport);
    FLOAT clear[4] = {(FLOAT)s->clearRed, (FLOAT)s->clearGreen,
        (FLOAT)s->clearBlue, (FLOAT)s->clearAlpha};
    ID3D11DeviceContext_ClearRenderTargetView(s->context, s->renderTarget, clear);
    cjgui_win_bind_scene_pipeline(s);
    FLOAT scale = (FLOAT)(s->dpi ? s->dpi : 96u) / 96.0f;
    status = CJGUI_INTERNAL_RENDERER_OK;
    for (uint32_t i = 0; i < scene->count && status == CJGUI_INTERNAL_RENDERER_OK; ++i) {
        CjguiWindowsSceneNode *entry = &scene->nodes[i];
        CjguiInternalRendererComposableNode *node = &entry->node;
        FLOAT x = ((FLOAT)node->x + (FLOAT)entry->geometry.translateX) * scale;
        FLOAT y = ((FLOAT)node->y + (FLOAT)entry->geometry.translateY) * scale;
        FLOAT width = (FLOAT)node->width * scale;
        FLOAT height = (FLOAT)node->height * scale;
        CjguiWindowsRotation rotation = cjgui_win_node_rotation(node, &entry->geometry, x, y, width, height);
        LONG clipLeft = 0, clipTop = 0, clipRight = (LONG)s->width, clipBottom = (LONG)s->height;
        if (!cjgui_win_node_clip_bounds(entry, (double)scale, (LONG)s->width, (LONG)s->height,
                                      &clipLeft, &clipTop, &clipRight, &clipBottom)) continue;
        D3D11_RECT scissor = {clipLeft, clipTop, clipRight, clipBottom};
        ID3D11DeviceContext_RSSetScissorRects(s->context, 1, &scissor);
        FLOAT opacity = (FLOAT)node->effectGroupOpacity;
        if (!(opacity > 0.0f && opacity <= 1.0f)) opacity = 1.0f;
        /* In-app backdrop sample: blur what is already painted under this
           node's rectangle before the node paints. radius 0 never enters the
           slow path, so the legacy submission stays byte-identical. */
        if (node->effectBackdropBlurRadiusPoints > 0u)
            cjgui_win_draw_windows_backdrop_blur(s, node, x, y, width, height, opacity, &rotation,
                &scissor);
        if (node->fillAlpha > 0.0) {
            FLOAT fill[4] = {(FLOAT)node->fillRed, (FLOAT)node->fillGreen,
                (FLOAT)node->fillBlue, (FLOAT)node->fillAlpha * opacity};
            status = cjgui_win_draw_scene_quad_rotated(s, x, y, width, height, fill, NULL, &rotation);
        }
        FLOAT borderWidth = (FLOAT)node->borderWidth * scale;
        if (status == CJGUI_INTERNAL_RENDERER_OK && borderWidth > 0.0f && node->borderAlpha > 0.0) {
            FLOAT border[4] = {(FLOAT)node->borderRed, (FLOAT)node->borderGreen,
                (FLOAT)node->borderBlue, (FLOAT)node->borderAlpha * opacity};
            if (borderWidth > width) borderWidth = width;
            if (borderWidth > height) borderWidth = height;
            status = cjgui_win_draw_scene_quad_rotated(s, x, y, width, borderWidth, border, NULL, &rotation);
            if (status == CJGUI_INTERNAL_RENDERER_OK && height > borderWidth)
                status = cjgui_win_draw_scene_quad_rotated(s, x, y + height - borderWidth, width, borderWidth, border, NULL, &rotation);
            if (status == CJGUI_INTERNAL_RENDERER_OK && height > 2.0f * borderWidth)
                status = cjgui_win_draw_scene_quad_rotated(s, x, y + borderWidth, borderWidth,
                    height - 2.0f * borderWidth, border, NULL, &rotation);
            if (status == CJGUI_INTERNAL_RENDERER_OK && height > 2.0f * borderWidth && width > borderWidth)
                status = cjgui_win_draw_scene_quad_rotated(s, x + width - borderWidth, y + borderWidth,
                    borderWidth, height - 2.0f * borderWidth, border, NULL, &rotation);
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK && entry->imageLease && entry->imageLease->view) {
            FLOAT ink[4]={1.0f,1.0f,1.0f,opacity};
            /* Monochrome image tint: the mask shader multiplies the sampled
               glyph by this colour, so alpha 0 keeps the source pixels. Only
               image nodes consult iconTint*. */
            if (node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE &&
                isfinite(entry->node.iconTintRed) && isfinite(entry->node.iconTintGreen) &&
                isfinite(entry->node.iconTintBlue) && isfinite(entry->node.iconTintAlpha) &&
                entry->node.iconTintAlpha > 0.0) {
                ink[0]=(FLOAT)entry->node.iconTintRed;
                ink[1]=(FLOAT)entry->node.iconTintGreen;
                ink[2]=(FLOAT)entry->node.iconTintBlue;
                ink[3]=(FLOAT)(opacity * entry->node.iconTintAlpha);
            }
            status=cjgui_win_draw_scene_quad_rotated(s,x,y,width,height,ink,entry->imageLease->view,&rotation);
        }
        if (node->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            scissor.left = (LONG)fmax(scissor.left, floor(x));
            scissor.top = (LONG)fmax(scissor.top, floor(y));
            scissor.right = (LONG)fmin(scissor.right, ceil(x + width));
            scissor.bottom = (LONG)fmin(scissor.bottom, ceil(y + height));
            if (scissor.right <= scissor.left || scissor.bottom <= scissor.top) continue;
            if (scissor.left != clipLeft || scissor.top != clipTop ||
                scissor.right != clipRight || scissor.bottom != clipBottom)
                ID3D11DeviceContext_RSSetScissorRects(s->context, 1, &scissor);
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            status=draw_windows_selection_paint(s,entry,scale,opacity,0,&rotation);
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            int rowPainted = 0;
            status = draw_windows_selection_decoration(s, entry, scale, opacity,
                batchEligible, &rowPainted, &rotation);
            if (rowPainted) batchPainted = 1;
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK && entry->labelTextView &&
            node->textAlpha > 0.0 && entry->labelTextureWidth && entry->labelTextureHeight) {
            FLOAT ink[4] = {1.0f, 1.0f, 1.0f, opacity};
            status = cjgui_win_draw_scene_quad_rotated(s, x + (FLOAT)entry->labelRasterRect.x * scale,
                y + (FLOAT)entry->labelRasterRect.y * scale,
                (FLOAT)entry->labelTextureWidth, (FLOAT)entry->labelTextureHeight, ink, entry->labelTextView,
                &rotation);
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK && entry->textBands && node->textAlpha > 0.0) {
            status = cjgui_win_draw_text_bands(s, entry, x, y, scale, opacity, &rotation, &scissor);
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK && entry->textView &&
            node->textAlpha > 0.0 && entry->textTextureWidth && entry->textTextureHeight) {
            FLOAT ink[4] = {1.0f, 1.0f, 1.0f, opacity};
            status = cjgui_win_draw_scene_quad_rotated(s, x + (FLOAT)(entry->textLogicalOffsetX + entry->textRasterRect.x) * scale,
                y + (FLOAT)(entry->textRasterRect.y - entry->multilineScrollY) * scale,
                (FLOAT)entry->textTextureWidth, (FLOAT)entry->textTextureHeight, ink, entry->textView,
                &rotation);
        }
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            status=draw_windows_selection_paint(s,entry,scale,opacity,1,&rotation);
        }
    }
    cjgui_win_end_text_flight(s, flight);
    if (outFlight) *outFlight = flight;
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    windows_record_selection_paint_drawn(s, scene);
    windows_record_preview_paint_drawn(s, scene, batchEligible, batchPainted);
    if(windows_selection_draw_observation_enabled())s->selectionDrawFacts.drawnKey=s->previewPaintDrawnKey;
    return CJGUI_INTERNAL_RENDERER_OK;
}
/* R17: drawing a speculative candidate feeds its key through the same paint
   bookkeeping as the accepted scene. Until Present accepts the candidate that
   bookkeeping is tentative, so every pre-acceptance exit must put the accepted
   scene's retry, history and last-draw evidence back exactly as it was. */
typedef struct CjguiWindowsSelectionPaintSnapshot {
    uint64_t selectionPaintDesiredKey, selectionPaintStartedNs, selectionPaintBlinkPhase;
    uint64_t selectionPaintUnpaintableKey, selectionPaintDrawnKey;
    uint64_t previewPaintDrawnKey, previewPaintDrawnScene;
    uint32_t selectionPaintServiceTurns, selectionPaintUnpaintableTurns;
    uint8_t selectionPaintVisible, selectionPaintDrawnVisible, previewPaintDrawnVisible;
} CjguiWindowsSelectionPaintSnapshot;
static void windows_save_selection_paint_snapshot(const CjguiWindowsRendererSession *s,
    CjguiWindowsSelectionPaintSnapshot *snap) {
    snap->selectionPaintDesiredKey=s->selectionPaintDesiredKey;
    snap->selectionPaintStartedNs=s->selectionPaintStartedNs;
    snap->selectionPaintBlinkPhase=s->selectionPaintBlinkPhase;
    snap->selectionPaintUnpaintableKey=s->selectionPaintUnpaintableKey;
    snap->selectionPaintDrawnKey=s->selectionPaintDrawnKey;
    snap->previewPaintDrawnKey=s->previewPaintDrawnKey;
    snap->previewPaintDrawnScene=s->previewPaintDrawnScene;
    snap->selectionPaintServiceTurns=s->selectionPaintServiceTurns;
    snap->selectionPaintUnpaintableTurns=s->selectionPaintUnpaintableTurns;
    snap->selectionPaintVisible=s->selectionPaintVisible;
    snap->selectionPaintDrawnVisible=s->selectionPaintDrawnVisible;
    snap->previewPaintDrawnVisible=s->previewPaintDrawnVisible;
}
static void windows_restore_selection_paint_snapshot(CjguiWindowsRendererSession *s,
    const CjguiWindowsSelectionPaintSnapshot *snap) {
    s->selectionPaintDesiredKey=snap->selectionPaintDesiredKey;
    s->selectionPaintStartedNs=snap->selectionPaintStartedNs;
    s->selectionPaintBlinkPhase=snap->selectionPaintBlinkPhase;
    s->selectionPaintUnpaintableKey=snap->selectionPaintUnpaintableKey;
    s->selectionPaintDrawnKey=snap->selectionPaintDrawnKey;
    s->previewPaintDrawnKey=snap->previewPaintDrawnKey;
    s->previewPaintDrawnScene=snap->previewPaintDrawnScene;
    s->selectionPaintServiceTurns=snap->selectionPaintServiceTurns;
    s->selectionPaintUnpaintableTurns=snap->selectionPaintUnpaintableTurns;
    s->selectionPaintVisible=snap->selectionPaintVisible;
    s->selectionPaintDrawnVisible=snap->selectionPaintDrawnVisible;
    s->previewPaintDrawnVisible=snap->previewPaintDrawnVisible;
}
CJGUI_WIN_WHITEBOX_LOCAL CjguiInternalRendererStatus cjgui_win_present_composable_scene_impl(
    uint64_t token, CjguiInternalRendererFrameObservation *outObservation) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outObservation || !s->candidateScene.configured)
        return CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED;
    if (s->graphicsRecoveryPending) {
        request_windows_graphics_recovery(s,0);
        return CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE;
    }
    memset(outObservation, 0, sizeof(*outObservation));
    HRESULT priorFailure = s->lastGraphicsFailure;
    s->lastGraphicsFailure = S_OK;
    uint64_t rasterAt = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
    for (uint32_t i = 0; i < s->candidateScene.count; ++i) {
        CjguiWindowsSceneNode *node = &s->candidateScene.nodes[i];
        s->lastGraphicsFailure = S_OK;
        if (!node->hasNode || !node->hasGeometry ||
            node->node.projectionVersion != s->candidateScene.version ||
            node->geometry.nodeId != node->node.nodeId ||
            node->geometry.clipCount != node->node.clipConstraintCount) {
            if (s->lastGraphicsFailure == S_OK) s->lastGraphicsFailure = priorFailure;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE; }
        CjguiInternalRendererStatus prepared = prepare_candidate_pending_runs(s, i);
        if (prepared != CJGUI_INTERNAL_RENDERER_OK) return windows_finish_unsubmitted_gpu_failure(s, priorFailure, prepared, 0);
        cjgui_win_preserve_accepted_multiline_viewport(s, node);
        s->lastGraphicsFailure = S_OK;
        prepared = cjgui_win_prepare_scene_node_raster(s, &s->candidateScene, i, node);
        if (prepared != CJGUI_INTERNAL_RENDERER_OK) return windows_finish_unsubmitted_gpu_failure(s, priorFailure, prepared, 0);
        if (cjgui_win_text_node_kind(node->node.nodeKind) &&
            (!node->textLayout || node->textDpi != s->dpi)) {
            if (s->lastGraphicsFailure == S_OK) s->lastGraphicsFailure = priorFailure;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE; }
    }
    if (rasterAt)
        cjgui_win_trace(s, "scene_raster", s->candidateScene.version, 0u,
            cjgui_internal_renderer_owner_clock_ns() - rasterAt, 0, 0, 0);
    uint64_t drawAt=s->traceEnabled?cjgui_internal_renderer_owner_clock_ns():0;
    s->lastGraphicsFailure = S_OK;
    CjguiWindowsSelectionPaintSnapshot snap;
    windows_save_selection_paint_snapshot(s,&snap);
    CjguiInternalRendererStatus status=draw_windows_scene(s, &s->candidateScene, NULL);
    cjgui_win_trace(s,"draw",s->candidateScene.count,s->candidateScene.ownedBytes,
        s->traceEnabled?cjgui_internal_renderer_owner_clock_ns()-drawAt:0,status,0,0);
    if (status!=CJGUI_INTERNAL_RENDERER_OK) {
        windows_restore_selection_paint_snapshot(s,&snap);
        return windows_finish_unsubmitted_gpu_failure(s, priorFailure, status, 0);
    }
    FLOAT scale=(FLOAT)(s->dpi?s->dpi:96u)/96.0f;
    if (s->frameIndex == 0u) {
        uint64_t nonClearPixels = 0u, darkPixels = 0u;
        s->lastGraphicsFailure = S_OK;
        status = cjgui_win_readback_scene_pixel_counts(s, &nonClearPixels, &darkPixels);
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            windows_restore_selection_paint_snapshot(s,&snap);
            return windows_finish_unsubmitted_gpu_failure(s, priorFailure, status, 0);
        }
        s->sceneReadbackNonClearPixelCount = nonClearPixels;
        s->sceneReadbackDarkPixelCount = darkPixels;
    }
    int controlled=s->controlledDeviceFault!=0u;
    s->controlledDeviceFault=0u;
    cjgui_win_freeze_frame_evidence(s,&s->candidateScene);
    uint64_t presentAt=s->traceEnabled?cjgui_internal_renderer_owner_clock_ns():0;
    s->lastGraphicsFailure = priorFailure;
    HRESULT hr = controlled ? DXGI_ERROR_DEVICE_RESET : IDXGISwapChain_Present(s->swapChain, 1, 0);
    cjgui_win_trace_startup_paint(s, "present_scene", s->candidateScene.version, s->width, s->height, (uint32_t)hr);
    windows_emit_frame_receipt(s,"scene",hr);
    cjgui_win_trace(s,"present",s->candidateScene.count,s->candidateScene.ownedBytes,
        s->traceEnabled?cjgui_internal_renderer_owner_clock_ns()-presentAt:0,(uint32_t)hr,
        s->deviceGeneration,controlled);
    if (hr != S_OK) {
        windows_restore_selection_paint_snapshot(s,&snap);
        ++s->presentationRejectedCount;
        if (!FAILED(hr)) return CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE;
        s->lastGraphicsFailure = hr;
        if (cjgui_win_hresult_is_device_lost(hr)) {
            request_windows_graphics_recovery(s,controlled);
            return CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE;
        }
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    cjgui_win_release_scene(&s->acceptedScene);
    s->acceptedScene = s->candidateScene;
    memset(&s->candidateScene, 0, sizeof(s->candidateScene));
    s->sceneVersion = s->acceptedScene.version;
    s->resizePaintPending = 0u;
    s->multilineViewportPaintPending = 0u;
    cjgui_win_plain_text_refresh(s);
    ++s->frameIndex;
    ++s->presentationAcceptedCount;
    if (cjgui_win_owner_trace_enabled()) {
        for (uint32_t i = 0; i < s->acceptedScene.count; ++i)
            cjgui_win_trace_small_display(s, "accepted", s->displayTracePreparationId,
                s->acceptedScene.version, &s->acceptedScene.nodes[i]);
    }
    windows_observation_present(s, cjgui_internal_renderer_owner_clock_ns());
    /* A successful scene may settle only the decoration that draw_windows_scene
       recorded for that exact candidate. */
    windows_settle_selection_paint_presentation(s);
    cjgui_win_settle_preview_paint_presentation(s);
    windows_record_selection_paint_unpaintable(s);
    update_windows_selection_paint(s,&s->acceptedScene);
    s->viewportPaintServiceTurns = 0u;
    if (!windows_native_overlay_paint_pending(s) && s->selectionPaintHasPresentation)
        s->selectionPaintServiceTurns = 0u;
    if (!windows_preview_selection_paint_pending(s)) s->previewPaintServiceTurns = 0u;
    cjgui_win_request_selection_paint_service(s);
    cjgui_win_synchronize_owned_proxy_after_presentation(s);
    cjgui_win_finish_windows_composition_after_presentation(s);
    outObservation->frameIndex = s->frameIndex;
    outObservation->drawableWidthPixels = s->width;
    outObservation->drawableHeightPixels = s->height;
    outObservation->contentsScale = scale;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_prepare_composable_image_resource_impl(
    uint64_t token, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    CjguiWindowsRendererSession *s=cjgui_win_find_session(token);
    if (cjgui_win_require_session(s)!=CJGUI_INTERNAL_RENDERER_OK) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!outState) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsImageResource *image=NULL;
    CjguiInternalRendererStatus status=cjgui_win_prepare_image(s,resourcePath,resourceId,resourceVersion,NULL,0,&image);
    *outState=status==CJGUI_INTERNAL_RENDERER_OK ? 2u : 3u;
    return status;
}

CjguiInternalRendererStatus cjgui_win_composable_image_resource_state_impl(
    uint64_t token, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    CjguiWindowsRendererSession *s=cjgui_win_find_session(token);
    if (cjgui_win_require_session(s)!=CJGUI_INTERNAL_RENDERER_OK) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!outState) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outState=cjgui_win_find_image_resource(s,resourcePath,resourceId,resourceVersion) ? 2u : 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}


/* This guest cannot photograph its own display: an animated GDI overlay stays
   byte-identical under both CopyFromScreen and PrintWindow, so neither the
   desktop nor a window DC ever shows what this swapchain handed over. The
   swap chain also discards its contents, so a GetBuffer AFTER Present no
   longer guarantees the presented pixels -- the previous post-Present receipt
   photographed an arbitrary buffer and is retired as an instrument. The honest
   order is reversed here: freeze this frame's pixels and identity BEFORE
   Present, then correlate the frozen copy with the actual Present result.
   Default off, one bounded stderr line per presented frame, cached staging
   texture, 4x4 subsampled so the receipt cannot inflate the latency it is
   measuring; freeze_ns in every line declares the diagnostic's own cost, and
   "receipt line" means "committed to the display pipeline", never "already
   visible on the desktop". */
static uint8_t windows_receipt_enabled(CjguiWindowsRendererSession *s) {
    if (!s || !s->swapChain || !s->device || !s->context) return 0u;
    if (!getenv("PHAROS_WINDOWS_FRAME_RECEIPT")) return 0u;
    return s->receiptFrames < 4000u ? 1u : 0u;
}

/* Read-only optional evidence, bounded independently of document length. */
CJGUI_WIN_WHITEBOX_LOCAL int cjgui_win_frame_sample_bounds(double left,double top,double right,double bottom,
    uint32_t width,uint32_t bandTop,uint32_t bandBottom,uint32_t out[4]) {
    if(!out || !width || bandBottom<=bandTop || !isfinite(left) || !isfinite(top) ||
       !isfinite(right) || !isfinite(bottom) || right<left || bottom<top)return -1;
    if(right==left || bottom==top || right<=0.0 || bottom<=(double)bandTop ||
       left>=(double)width || top>=(double)bandBottom)return 0;
    double l=fmax(0.0,left),t=fmax((double)bandTop,top);
    double r=fmin((double)width,right),b=fmin((double)bandBottom,bottom);
    if(r<=l || b<=t)return 0;
    out[0]=(uint32_t)l;out[1]=(uint32_t)t;out[2]=(uint32_t)r;out[3]=(uint32_t)b;
    return out[2]>out[0] && out[3]>out[1];
}
CJGUI_WIN_WHITEBOX_LOCAL int cjgui_win_frame_mapped_readable(const void *pixels,size_t pitch,size_t width,size_t height) {
    if(!pixels || !width || !height || width>SIZE_MAX/4u)return 0;
    size_t bytes=width*4u;
    if(pitch<bytes || (height-1u)>(SIZE_MAX-bytes)/pitch)return 0;
    return 1;
}
/* The real sparse scanner shares the checked domain with ROI capture. Legal
   inputs retain their original truncation, starting pixel and 4x4 sequence. */
CJGUI_WIN_WHITEBOX_LOCAL int cjgui_win_frame_sample_node_hash(const void *pixels,size_t pitch,
    uint32_t width,uint32_t top,uint32_t bottom,double left,double nodeTop,
    double right,double nodeBottom,uint64_t *outHash,uint32_t bounds[4]) {
    if(!outHash || bottom<=top || !cjgui_win_frame_mapped_readable(pixels,pitch,width,bottom-top))return -2;
    int status=cjgui_win_frame_sample_bounds(left,nodeTop,right,nodeBottom,width,top,bottom,bounds);
    if(status!=1)return status;
    uint32_t x0=bounds[0],y0=bounds[1],x1=bounds[2],y1=bounds[3];
    if(x1-x0<=4u || y1-y0<=4u)return 0;
    uint64_t hash=1469598103934665603ull;
    for(size_t y=(size_t)y0-top;y<(size_t)y1-top;y+=4u){
        const uint8_t *row=(const uint8_t*)pixels+y*pitch;
        for(size_t x=x0;x<x1;x+=4u){uint32_t pixel;memcpy(&pixel,row+x*4u,4u);pixel&=0x00ffffffu;hash=cjgui_win_fnv1a64(hash,&pixel,sizeof(pixel));}
    }
    *outHash=hash;return 1;
}

static int windows_roi_admit(CjguiWindowsRendererSession *s,uint64_t bytes) {
    if(bytes>CJGUI_WINDOWS_ROI_BYTE_LIMIT || s->selectionRoiBytes>CJGUI_WINDOWS_ROI_BYTE_LIMIT-bytes)return 0;
    s->selectionRoiBytes+=bytes;return 1;
}
static int windows_roi_path(char out[1024],const char *directory,const char *name) {
    int size=snprintf(out,1024,"%s/%s",directory,name);return size>0 && size<1024;
}
CJGUI_WIN_WHITEBOX_LOCAL int cjgui_win_roi_asset(CjguiWindowsRendererSession *s,CjguiWindowsSceneNode *n,
    const CjguiWindowsSelectionDrawRow *r,const char *directory,char inputName[128]) {
    snprintf(inputName,128,"i-%016llx-%016llx-%016llx.json",(unsigned long long)r->inputKey,
        (unsigned long long)r->geometryKey,(unsigned long long)r->bodyHash);
    char path[1024];if(!windows_roi_path(path,directory,inputName))return 0;
    FILE *existing=fopen(path,"rb");if(existing){fclose(existing);return 1;}
    const char *body=n->value?n->value:"",*runs=n->textRuns?n->textRuns:"";
    size_t bodyBytes=strlen(body),runBytes=strlen(runs);
    if(bodyBytes>262144u || runBytes>262144u || !windows_roi_admit(s,bodyBytes+runBytes+2048u))return 0;
    char bodyName[128],runName[128];snprintf(bodyName,sizeof(bodyName),"%s.utf8",inputName);
    snprintf(runName,sizeof(runName),"%s.runs",inputName);
    if(!windows_roi_path(path,directory,bodyName))return 0;FILE *f=fopen(path,"wb");if(!f)return 0;
    int ok=fwrite(body,1,bodyBytes,f)==bodyBytes;ok=fclose(f)==0 && ok;if(!ok)return 0;
    if(!windows_roi_path(path,directory,runName))return 0;f=fopen(path,"wb");if(!f)return 0;
    ok=fwrite(runs,1,runBytes,f)==runBytes;ok=fclose(f)==0 && ok;if(!ok)return 0;
    if(!windows_roi_path(path,directory,inputName))return 0;f=fopen(path,"wb");if(!f)return 0;
    double scale=(double)(s->dpi?s->dpi:96u)/96.0;
    double clipR=r->clipWidth>0?(r->clipX+r->clipWidth)*scale:(double)s->width;
    double clipB=r->clipHeight>0?(r->clipY+r->clipHeight)*scale:(double)s->height;
    int wrote=fprintf(f,"{\"bodyFile\":\"%s\",\"runsFile\":\"%s\",\"fontSize\":%.17g,\"fontWeight\":%u,\"fontFamily\":%u,"
        "\"width\":%.17g,\"height\":%.17g,\"dpi\":%llu,\"origin\":[%.17g,%.17g],\"clip\":[%.17g,%.17g,%.17g,%.17g],"
        "\"layoutLease\":\"%llu\",\"inputKey\":\"%llu\",\"geometryKey\":\"%llu\",\"bodyHash\":\"%llu\"}\n",
        bodyName,runName,n->node.fontSize,n->node.fontWeight,n->node.fontFamily,(double)n->node.width,(double)n->node.height,
        (unsigned long long)s->dpi,r->originX*scale,r->originY*scale,r->clipX*scale,r->clipY*scale,clipR,clipB,
        (unsigned long long)r->layoutLease,(unsigned long long)r->inputKey,(unsigned long long)r->geometryKey,(unsigned long long)r->bodyHash);
    return fclose(f)==0 && wrote>0;
}
CJGUI_WIN_WHITEBOX_LOCAL int cjgui_win_roi_bmp(CjguiWindowsRendererSession *s,const char *directory,const char *name,
    const D3D11_MAPPED_SUBRESOURCE *map,uint32_t bandTop,const uint32_t box[4],int bgra) {
    uint32_t width=box[2]-box[0],height=box[3]-box[1];uint64_t size=(uint64_t)width*height*4u;
    if(!width || !height || size>67108864u || !windows_roi_admit(s,size+54u))return 0;
    char path[1024];if(!windows_roi_path(path,directory,name))return 0;FILE *f=fopen(path,"wb");if(!f)return 0;
    BITMAPFILEHEADER file={0};file.bfType=0x4d42;file.bfOffBits=54;file.bfSize=(DWORD)(54+size);
    BITMAPINFOHEADER info={0};info.biSize=40;info.biWidth=(LONG)width;info.biHeight=-(LONG)height;
    info.biPlanes=1;info.biBitCount=32;info.biCompression=BI_RGB;info.biSizeImage=(DWORD)size;
    int ok=fwrite(&file,1,14,f)==14 && fwrite(&info,1,40,f)==40;
    for(uint32_t y=box[1];y<box[3] && ok;++y){
        const uint8_t *row=(const uint8_t*)map->pData+(size_t)(y-bandTop)*map->RowPitch+(size_t)box[0]*4u;
        if(bgra)ok=fwrite(row,4,width,f)==width;
        else for(uint32_t x=0;x<width && ok;++x){uint8_t pixel[4]={row[x*4+2],row[x*4+1],row[x*4],row[x*4+3]};ok=fwrite(pixel,1,4,f)==4;}
    }
    return fclose(f)==0 && ok;
}
static void windows_freeze_selection_rois(CjguiWindowsRendererSession *s,CjguiWindowsScene *scene,
    const D3D11_MAPPED_SUBRESOURCE *map,uint32_t docWidth,uint32_t bandTop,uint32_t bandBottom,int bgra) {
    CjguiWindowsFrameEvidence *e=&s->frameEvidence;
    if(!s->selectionRoiRemaining)return;
    const char *directory=getenv("PHAROS_WINDOWS_SELECTION_ROI_DIR");if(!directory || !directory[0])return;
    --s->selectionRoiRemaining;uint32_t ordinal=++s->selectionRoiOrdinal;
    if(e->selectionDraw.overflow || e->selectionDraw.scene!=scene->version){e->roiStatus=3u;return;}
    if(!windows_roi_admit(s,4096u+(uint64_t)e->selectionDraw.count*2048u)){e->roiStatus=2u;return;}
    char name[128];snprintf(name,sizeof(name),"f-%04u.json",ordinal);
    if(!windows_roi_path(e->roiMetaPath,directory,name)){e->roiStatus=1u;return;}
    FILE *f=fopen(e->roiMetaPath,"wb");if(!f){e->roiMetaPath[0]=0;e->roiStatus=1u;return;}
    const CjguiWindowsSelectionDrawFacts *facts=&e->selectionDraw;const CjguiWindowsPreviewPaintBatch *batch=&facts->batch;
    fprintf(f,"{\"scene\":%llu,\"renderer\":%llu,\"device\":%llu,\"binding\":%llu,\"ownerVersion\":%llu,\"ownerRevision\":%llu,"
        "\"projection\":%llu,\"publication\":\"%llu\",\"key\":\"%llu\",\"drawnKey\":\"%llu\",\"batchEligible\":%u,"
        "\"color\":[%.9g,%.9g,%.9g,%.9g],\"freezeClockNs\":%llu,\"rows\":[",
        (unsigned long long)facts->scene,(unsigned long long)facts->renderer,(unsigned long long)facts->device,
        (unsigned long long)facts->binding,(unsigned long long)batch->ownerVersion,(unsigned long long)batch->ownerRevision,
        (unsigned long long)batch->projectionId,(unsigned long long)batch->publicationId,(unsigned long long)batch->key,
        (unsigned long long)facts->drawnKey,facts->batchEligible,batch->red,batch->green,batch->blue,batch->alpha,
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns());
    uint32_t written=0;double scale=(double)(s->dpi?s->dpi:96u)/96.0;
    for(uint32_t i=0;i<facts->count;++i){
        const CjguiWindowsSelectionDrawRow *row=&facts->rows[i];CjguiWindowsSceneNode *n=cjgui_win_scene_node_by_id(scene,row->nodeId);
        if(!n){e->roiStatus=3u;continue;}
        if(!isfinite(scale) || scale<=0 || !isfinite(n->geometry.translateX) || !isfinite(n->geometry.translateY) ||
           n->node.width<0 || n->node.height<0){e->roiStatus=4u;continue;}
        if(!n->node.width || !n->node.height)continue;
        double left=(n->node.x+n->geometry.translateX)*scale,top=(n->node.y+n->geometry.translateY)*scale;
        uint32_t box[4];int visible=cjgui_win_frame_sample_bounds(left-2,top-2,left+n->node.width*scale+2,top+n->node.height*scale+2,
            docWidth,bandTop,bandBottom,box);
        if(visible!=1){if(visible<0)e->roiStatus=4u;continue;}
        char inputName[128],bmpName[128];snprintf(bmpName,sizeof(bmpName),"f-%04u-n%llu.bmp",ordinal,(unsigned long long)row->nodeId);
        if(!cjgui_win_roi_asset(s,n,row,directory,inputName) || !cjgui_win_roi_bmp(s,directory,bmpName,map,bandTop,box,bgra)){e->roiStatus=2u;continue;}
        double clipR=row->clipWidth>0?(row->clipX+row->clipWidth)*scale:(double)s->width;
        double clipB=row->clipHeight>0?(row->clipY+row->clipHeight)*scale:(double)s->height;
        fprintf(f,"%s{\"node\":%llu,\"resource\":%lld,\"input\":\"%s\",\"roi\":\"%s\",\"roiOrigin\":[%u,%u],"
            "\"origin\":[%.17g,%.17g],\"clip\":[%.17g,%.17g,%.17g,%.17g],\"source\":\"%s\",\"ranges\":[",
            written?",":"",(unsigned long long)row->nodeId,(long long)row->resourceId,inputName,bmpName,box[0],box[1],
            row->originX*scale,row->originY*scale,row->clipX*scale,row->clipY*scale,clipR,clipB,
            row->source==1u?"batch":row->source==2u?"style":"none");
        for(uint32_t r=0;r<row->rangeCount;++r)fprintf(f,"%s[%u,%u,%u]",r?",":"",row->start16[r],row->end16[r],row->painted[r]);
        fprintf(f,"]}");++written;
    }
    fprintf(f,"]");if(fclose(f)!=0)e->roiStatus=1u;
}
static void windows_finish_selection_roi(CjguiWindowsFrameEvidence *e,const char *stage,HRESULT result,uint64_t clock) {
    if(!e->roiMetaPath[0])return;FILE *f=fopen(e->roiMetaPath,"ab");if(!f)return;
    fprintf(f,",\"frame\":%llu,\"presentResult\":%lu,\"presentNs\":%llu,\"stage\":\"%s\",\"captureStatus\":%u}\n",
        (unsigned long long)e->frameIndexAtFreeze,(unsigned long)(uint32_t)result,(unsigned long long)clock,stage,e->roiStatus);
    fclose(f);
}

CJGUI_WIN_WHITEBOX_LOCAL void cjgui_win_freeze_frame_evidence(CjguiWindowsRendererSession *s, struct CjguiWindowsScene *scene) {
    if (s) s->frameEvidence.valid = 0u;
    if (!windows_receipt_enabled(s)) return;
    uint64_t freezeAt = cjgui_internal_renderer_owner_clock_ns();
    ID3D11Texture2D *back = NULL;
    if (FAILED(IDXGISwapChain_GetBuffer(s->swapChain, 0u, &IID_ID3D11Texture2D, (void **)&back)) || !back)
        return;
    D3D11_TEXTURE2D_DESC desc;
    ID3D11Texture2D_GetDesc(back, &desc);
    /* The scan assumes one 32-bit texel. Byte order decides which channel is
       which: this swapchain is B8G8R8A8, so a little-endian uint32 carries blue
       in the low byte. Reading it as RGBA would swap red and blue and make the
       blue-dominant selection tint invisible -- the mirror image of the
       'unsupported_format=87' blind spot this replaces. */
    int bgra = desc.Format == DXGI_FORMAT_B8G8R8A8_UNORM ||
        desc.Format == DXGI_FORMAT_B8G8R8A8_UNORM_SRGB ? 1 : 0;
    if (!bgra && desc.Format != DXGI_FORMAT_R8G8B8A8_UNORM && desc.Format != DXGI_FORMAT_R8G8B8A8_UNORM_SRGB) {
        s->frameEvidence.valid = 2u;
        s->frameEvidence.format = (uint32_t)desc.Format;
        ID3D11Texture2D_Release(back);
        return;
    }
    uint32_t top = desc.Height / 5u, bottom = desc.Height - desc.Height / 5u;
    if (bottom <= top + 8u || desc.Width < 16u) { ID3D11Texture2D_Release(back); return; }
    uint32_t bandHeight = bottom - top;
    /* Cache the staging texture per session; only a size change reallocates. */
    if (s->receiptStaging && (s->receiptStagingWidth != desc.Width ||
        s->receiptStagingHeight != bandHeight)) {
        ID3D11Texture2D_Release(s->receiptStaging);
        s->receiptStaging = NULL;
        s->receiptStagingWidth = s->receiptStagingHeight = 0u;
    }
    if (!s->receiptStaging) {
        D3D11_TEXTURE2D_DESC staged = desc;
        staged.Height = bandHeight; staged.ArraySize = 1u; staged.MipLevels = 1u;
        staged.SampleDesc.Count = 1u; staged.SampleDesc.Quality = 0u;
        staged.Usage = D3D11_USAGE_STAGING;
        staged.BindFlags = 0u; staged.CPUAccessFlags = D3D11_CPU_ACCESS_READ; staged.MiscFlags = 0u;
        if (FAILED(ID3D11Device_CreateTexture2D(s->device, &staged, NULL, &s->receiptStaging)) ||
            !s->receiptStaging) {
            s->receiptStaging = NULL;
            ID3D11Texture2D_Release(back); return;
        }
        s->receiptStagingWidth = desc.Width;
        s->receiptStagingHeight = bandHeight;
    }
    ID3D11Texture2D *staging = s->receiptStaging;
    D3D11_BOX box;
    box.left = 0u; box.top = top; box.front = 0u;
    box.right = desc.Width; box.bottom = bottom; box.back = 1u;
    D3D11_TEXTURE2D_DESC stagingDesc;ID3D11Texture2D_GetDesc(staging,&stagingDesc);
    if(stagingDesc.Width!=desc.Width || stagingDesc.Height!=bandHeight || stagingDesc.Format!=desc.Format ||
       top>=bottom || bottom>desc.Height) {
        memset(&s->frameEvidence,0,sizeof(s->frameEvidence));s->frameEvidence.valid=3u;
        s->frameEvidence.width=desc.Width;s->frameEvidence.roiStatus=6u;
        ID3D11Texture2D_Release(back);return;
    }
    ID3D11DeviceContext_CopySubresourceRegion(s->context, (ID3D11Resource *)staging, 0u, 0u, 0u, 0u,
        (ID3D11Resource *)back, 0u, &box);
    D3D11_MAPPED_SUBRESOURCE mapped;
    if (FAILED(ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)staging, 0u,
        D3D11_MAP_READ, 0u, &mapped))) {
        ID3D11Texture2D_Release(back); return;
    }
    if(!cjgui_win_frame_mapped_readable(mapped.pData,(size_t)mapped.RowPitch,(size_t)desc.Width,(size_t)bandHeight)) {
        CjguiWindowsFrameEvidence *bad=&s->frameEvidence;memset(bad,0,sizeof(*bad));
        bad->valid=3u;bad->width=desc.Width;bad->mappedRowPitch=mapped.RowPitch;
        bad->roiStatus=5u;
        ID3D11DeviceContext_Unmap(s->context,(ID3D11Resource*)staging,0u);
        ID3D11Texture2D_Release(back);return;
    }
    CjguiWindowsFrameEvidence *e = &s->frameEvidence;
    memset(e, 0, sizeof(*e));
    e->valid = 1u;
    e->frameIndexAtFreeze=s->frameIndex;
    e->selectionDraw=s->selectionDrawFacts;
    e->format = (uint32_t)desc.Format;
    e->width = desc.Width;
    e->bandTop = top;
    e->bandHeight = bandHeight;
    e->hash = 1469598103934665603ull;
    e->docHash = 1469598103934665603ull;
    e->railHash = 1469598103934665603ull;
    /* The scroll rail is a fixed, saturated column at the right edge, so a band-wide
       colour statistic measures the rail instead of the document. Hashing the rail
       separately lets a reader prove that a change happened in the document region and
       that a rail-only change is credited as no feedback at all. */
    uint32_t docWidth = desc.Width > 160u ? desc.Width - 64u : desc.Width;
    for (size_t y = 0u; y < bandHeight; y += 4u) {
        const uint8_t *row = (const uint8_t *)mapped.pData + y * mapped.RowPitch;
        uint32_t rowTint = 0u, rowRuns = 0u;
        int insideRun = 0;
        for (size_t x = 0u; x < desc.Width; x += 4u) {
            uint32_t pixel;memcpy(&pixel,row+x*4u,4u);pixel &= 0x00FFFFFFu;
            e->hash = cjgui_win_fnv1a64(e->hash, &pixel, sizeof(pixel));
            if (x < docWidth) e->docHash = cjgui_win_fnv1a64(e->docHash, &pixel, sizeof(pixel));
            else e->railHash = cjgui_win_fnv1a64(e->railHash, &pixel, sizeof(pixel));
            int green = (int)((pixel >> 8) & 255u);
            int red = bgra ? (int)((pixel >> 16) & 255u) : (int)(pixel & 255u);
            int blue = bgra ? (int)(pixel & 255u) : (int)((pixel >> 16) & 255u);
            if (x < docWidth) {
                int luma = (red * 77 + green * 151 + blue * 28) >> 12;
                e->lum[luma > 15 ? 15 : luma] += 16u;
            }
            int maxc = red > green ? (red > blue ? red : blue) : (green > blue ? green : blue);
            int minc = red < green ? (red < blue ? red : blue) : (green < blue ? green : blue);
            int isTint = 0;
            if (maxc - minc > 24) {
                e->colored += 16u;
                /* The selection decoration is the only blue-dominant tint the
                   document band carries; text and paper are neutral. */
                if (blue > red) { isTint = 1; e->tint += 16u; rowTint += 16u; }
            }
            if (isTint) {
                if (!e->firstX) e->firstX = x;
                e->lastX = x;
                if (!insideRun) { insideRun = 1; rowRuns += 1u; }
            } else insideRun = 0;
        }
        /* Vertical coverage is what distinguishes a two-fragment selection from
           one that lost a row: a missing middle row leaves rows < expected and a
           gap between runs. */
        if (rowTint) {
            e->rows += 1u; e->runs += rowRuns;
            if (!e->firstY) e->firstY = y + top;
            e->lastY = y + top;
        }
    }
    /* Per-text-node region hashes over the SAME frozen copy: each accepted text
       node's rect (logical coords, dpi-scaled like the draw path) intersected
       with the document region. This is what lets the gate prove the highlight
       moved in the pointer's node and that a cross-paragraph selection covers
       both fragments in one frame; the tint column cannot do that because the
       scroll rail is blue-dominant down the whole band. */
    {
        FLOAT nodeScale = (FLOAT)(s->dpi ? s->dpi : 96u) / 96.0f;
        uint32_t nodeBudget = 0u;
        for (uint32_t i = 0u; i < scene->count && nodeBudget < 8u; ++i) {
            CjguiWindowsSceneNode *n = &scene->nodes[i];
            if (!n->textLayout) continue;
            double nl = (n->node.x + n->geometry.translateX) * nodeScale;
            double nt = (n->node.y + n->geometry.translateY) * nodeScale;
            double nr = nl + n->node.width * nodeScale;
            double nb = nt + n->node.height * nodeScale;
            uint32_t bounds[4];uint64_t nh=0u;
            int rawValid=isfinite(nodeScale) && nodeScale>0 && isfinite(n->geometry.translateX) &&
                isfinite(n->geometry.translateY) && n->node.width>=0 && n->node.height>=0;
            int readable=rawValid?cjgui_win_frame_sample_node_hash(mapped.pData,(size_t)mapped.RowPitch,docWidth,top,bottom,
                nl,nt,nr,nb,&nh,bounds):-1;
            if(readable!=1) {
                if(readable<0) {
                    e->roiStatus=4u;
                    if(s->receiptRejectedRegions<16u) {
                        ++s->receiptRejectedRegions;
                        fprintf(stderr,"R7_READBACK_REGION_REJECT scene=%llu node=%llu left=%.17g top=%.17g right=%.17g bottom=%.17g width=%u band=%u:%u pitch=%u status=%d\n",
                            (unsigned long long)scene->version,(unsigned long long)n->node.nodeId,nl,nt,nr,nb,
                            docWidth,top,bottom,mapped.RowPitch,readable);
                    }
                }
                continue;
            }
            e->nodeId[nodeBudget] = n->node.nodeId;
            e->nodeHash[nodeBudget] = nh;
            nodeBudget += 1u;
        }
        e->nodeHashCount = nodeBudget;
    }
    windows_freeze_selection_rois(s,scene,&mapped,docWidth,top,bottom,bgra);
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)staging, 0u);
    /* Frame identity is frozen with the pixels: whatever the emitter prints was
       the state this buffer was drawn from, not the state after Present. */
    e->sceneVersion = scene->version;
    e->selDesiredKey = s->selectionPaintDesiredKey;
    e->selPresentedKey = s->selectionPaintPresentedKey;
    e->selVisible = (uint32_t)s->selectionPaintVisible;
    e->selPaintPending = (uint32_t)s->multilineViewportPaintPending;
    e->freezeNs = cjgui_internal_renderer_owner_clock_ns() >= freezeAt
        ? cjgui_internal_renderer_owner_clock_ns() - freezeAt : 0u;
    ID3D11Texture2D_Release(back);
}

static void windows_emit_frame_receipt(CjguiWindowsRendererSession *s, const char *stage, HRESULT presentResult) {
    if (!s || !s->frameEvidence.valid) return;
    if (!getenv("PHAROS_WINDOWS_FRAME_RECEIPT") || s->receiptFrames >= 4000u) return;
    ++s->receiptFrames;
    CjguiWindowsFrameEvidence *e = &s->frameEvidence;
    if(e->valid==3u) {
        fprintf(stderr,"R7_FRAME stage=%s frame=%llu present_hr=0x%08lX readback_unavailable=%s row_pitch=%u required_width=%u\n",
            stage,(unsigned long long)s->frameIndex,(unsigned long)presentResult,
            e->roiStatus==6u?"staging_extent_or_format":"mapped_storage",e->mappedRowPitch,e->width);
        fflush(stderr);return;
    }
    if (e->valid == 2u) {
        fprintf(stderr, "R7_FRAME stage=%s frame=%llu present_hr=0x%08lX unsupported_format=%u\n",
            stage, (unsigned long long)s->frameIndex, (unsigned long)presentResult, e->format);
        fflush(stderr);
        return;
    }
    uint64_t presentNs = cjgui_internal_renderer_owner_clock_ns();
    windows_finish_selection_roi(e,stage,presentResult,presentNs);
    char lumText[16 * 24];
    lumText[0] = '\0';
    for (int i = 0; i < 16; i++) {
        char item[24];
        sprintf(item, i + 1 == 16 ? "%llu" : "%llu,", (unsigned long long)e->lum[i]);
        strncat(lumText, item, sizeof(lumText) - strlen(lumText) - 1);
    }
    char nodeText[8 * 40];
    nodeText[0] = '\0';
    for (uint32_t i = 0; i < e->nodeHashCount && i < 8u; i++) {
        char item[48];
        sprintf(item, "nhash_%llu=%016llx ", (unsigned long long)e->nodeId[i],
            (unsigned long long)e->nodeHash[i]);
        strncat(nodeText, item, sizeof(nodeText) - strlen(nodeText) - 1);
    }
    fprintf(stderr, "R7_FRAME stage=%s frame=%llu present_ns=%llu present_hr=0x%08lX freeze_ns=%llu "
        "band_top=%llu band_h=%llu scene=%llu colored=%llu tint=%llu "
        "tint_first_x=%llu tint_last_x=%llu tint_rows=%llu tint_first_y=%llu tint_last_y=%llu "
        "tint_runs=%llu hash=%016llx doc_hash=%016llx rail_hash=%016llx lum=%s %s"
        "sel_desired=%llu sel_presented=%llu sel_visible=%llu sel_paint_pending=%llu "
        "preview_publication=%llu preview_key=%llu preview_renderer=%llu preview_device=%llu preview_binding=%llu "
        "preview_owner_version=%llu preview_owner_revision=%llu preview_projection=%llu preview_drawn_key=%llu "
        "preview_batch_eligible=%u roi_status=%u\n",
        stage, (unsigned long long)s->frameIndex, (unsigned long long)presentNs,
        (unsigned long)presentResult, (unsigned long long)e->freezeNs,
        (unsigned long long)e->bandTop, (unsigned long long)e->bandHeight,
        (unsigned long long)e->sceneVersion, (unsigned long long)e->colored,
        (unsigned long long)e->tint, (unsigned long long)e->firstX, (unsigned long long)e->lastX,
        (unsigned long long)e->rows, (unsigned long long)e->firstY, (unsigned long long)e->lastY,
        (unsigned long long)e->runs, (unsigned long long)e->hash, (unsigned long long)e->docHash,
        (unsigned long long)e->railHash, lumText, nodeText,
        (unsigned long long)e->selDesiredKey,
        (unsigned long long)e->selPresentedKey,
        (unsigned long long)e->selVisible,
        (unsigned long long)e->selPaintPending,
        (unsigned long long)e->selectionDraw.batch.publicationId,(unsigned long long)e->selectionDraw.batch.key,
        (unsigned long long)e->selectionDraw.renderer,(unsigned long long)e->selectionDraw.device,
        (unsigned long long)e->selectionDraw.binding,(unsigned long long)e->selectionDraw.batch.ownerVersion,
        (unsigned long long)e->selectionDraw.batch.ownerRevision,(unsigned long long)e->selectionDraw.batch.projectionId,
        (unsigned long long)e->selectionDraw.drawnKey,e->selectionDraw.batchEligible,e->roiStatus);
    fflush(stderr);
}

/* Credit a version only after proving which owner bytes the accepted layout
   presented. An armed range can outlive a projection or have unacknowledged edits. */
static uint64_t windows_selection_content_version(CjguiWindowsRendererSession *s) {
    if (s->previewPaintDrawnKey) return s->previewPaintBatch.ownerVersion;
    CjguiWindowsScene *scene = &s->acceptedScene;
    const CjguiWindowsInputObservation *o = &scene->inputObservation;
    if (o->valid && o->sceneVersion == scene->version && o->identity[8]) return o->identity[8];
    if (!s->rangeArmed || s->rangeClosed || s->sourceInstallPending ||
        !s->ownedTextSessionEnabled || !s->rangeBindingEpoch ||
        s->rangeBindingEpoch != s->ownedTextSessionBindingEpoch ||
        s->rangeGeneration != s->sessionGeneration ||
        s->rangeNodeId != s->ownedTextSessionNodeId || s->rangeResourceId != s->ownedTextSessionResourceId)
        return 0u;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(scene, s->rangeNodeId);
    if (!node || !node->hasGeometry || node->node.resourceId != s->rangeResourceId ||
        node->node.nodeKind != s->ownedTextSessionNodeKind ||
        node->node.acceptedBindingEpoch != s->rangeBindingEpoch || !node->value)
        return 0u;
    if (s->rangeAcceptedVersion > 0 && s->rangeAcceptedSeq == s->rangePrevSeq &&
        s->rangeChainBody && strcmp(node->value, s->rangeChainBody) == 0)
        return (uint64_t)s->rangeAcceptedVersion;
    if (s->rangeOwnerVersion > 0 && s->rangeBasisText && strcmp(node->value, s->rangeBasisText) == 0)
        return (uint64_t)s->rangeOwnerVersion;
    return 0u;
}

CjguiInternalRendererStatus cjgui_win_refresh_windows_selection_paint(CjguiWindowsRendererSession *s) {
    if (!s || !s->acceptedScene.configured || s->retiring || s->minimized ||
        s->graphicsRecoveryPending) return CJGUI_INTERNAL_RENDERER_OK;
    if ((s->pendingResizeWidth && s->pendingResizeHeight) || !s->renderTarget) {
        if (!s->swapChain || !s->device) return CJGUI_INTERNAL_RENDERER_OK;
        CjguiInternalRendererStatus readyStatus = cjgui_win_ensure_swap_chain_ready(s);
        if (readyStatus != CJGUI_INTERNAL_RENDERER_OK) return readyStatus;
    }
    (void)cjgui_win_revalidate_preview_batch(s);
    update_windows_selection_paint(s,&s->acceptedScene);
    const int resizeSnapshot = s->resizePaintPending != 0u;
    const int nativePending = windows_native_selection_paint_pending(s);
    const int overlayPending = windows_native_overlay_paint_pending(s);
    const int viewportPending = windows_viewport_paint_pending(s);
    const int previewPending = windows_preview_selection_paint_pending(s);
    /* R8/R11: when a genuinely presented visible caret returns to its visible
       phase, that state is already on screen so native turns reset cleanly even
       while an unrelated viewport is still pending. An unpaintable visible caret
       has selectionPaintPresentedVisible == 0 and stays capped across blink
       phases; the phase-change reset in update_windows_selection_paint charges
       only transiently rejected shows. */
    if (!overlayPending && s->selectionPaintPresentedVisible &&
        s->selectionPaintDesiredKey == s->selectionPaintPresentedKey) {
        s->selectionPaintServiceTurns = 0u;
    }
    if (!viewportPending) s->viewportPaintServiceTurns = 0u;
    if (!previewPending) s->previewPaintServiceTurns = 0u;
    if (!resizeSnapshot && !nativePending && !previewPending) return CJGUI_INTERNAL_RENDERER_OK;
    /* Bounded service: an obligation no available work can paint gets a few turns,
       not a Present on every pump turn. Each track owns its own budget. */
    if (!resizeSnapshot && !windows_selection_paint_has_service_budget(s))
        return CJGUI_INTERNAL_RENDERER_OK;
    const int chargeOverlay = overlayPending &&
        !windows_native_overlay_is_unpaintable_capped(s) &&
        s->selectionPaintServiceTurns < CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS;
    const int chargeViewport = viewportPending &&
        s->viewportPaintServiceTurns < CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS;
    const int chargePreview = previewPending &&
        s->previewPaintServiceTurns < CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS;
    if (!resizeSnapshot) {
        if (chargeOverlay) ++s->selectionPaintServiceTurns;
        if (chargeViewport) ++s->viewportPaintServiceTurns;
        if (chargePreview) ++s->previewPaintServiceTurns;
    }
    uint64_t drawAt = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
    HRESULT priorFailure = s->lastGraphicsFailure;
    s->lastGraphicsFailure = S_OK;
    CjguiWindowsTextFlight *flight = NULL;
    CjguiInternalRendererStatus st = draw_windows_scene(s, &s->acceptedScene, &flight);
    uint64_t drawEnd = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
    uint64_t version = s->traceEnabled ? windows_selection_content_version(s) : 0u;
    cjgui_win_trace(s, resizeSnapshot ? "resize_draw" : "selection_draw", s->sceneVersion, version, drawEnd - drawAt,
        st, s->frameIndex + 1u, s->deviceGeneration);
    if (st!=CJGUI_INTERNAL_RENDERER_OK) {
        if (resizeSnapshot && chargeOverlay) ++s->selectionPaintServiceTurns;
        if (resizeSnapshot && chargeViewport) ++s->viewportPaintServiceTurns;
        if (resizeSnapshot && chargePreview) ++s->previewPaintServiceTurns;
        CjguiInternalRendererStatus outStatus = windows_finish_unsubmitted_gpu_failure(s, priorFailure, st, 1);
        cjgui_win_request_selection_paint_service(s);
        return outStatus;
    }
    s->lastGraphicsFailure = priorFailure;
    if (!resizeSnapshot) windows_record_selection_paint_unpaintable(s);
    cjgui_win_freeze_frame_evidence(s,&s->acceptedScene);
    uint64_t presentAt = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
    /* A resize snapshot fills the new swap-chain extent with the last
       accepted scene. Only the normal scene submit can publish reflow. */
    HRESULT hr = IDXGISwapChain_Present(s->swapChain, 1, 0);
    cjgui_win_trace(s, resizeSnapshot ? "resize_present" : "selection_present", s->sceneVersion, version,
        s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() - presentAt : 0u,
        (uint32_t)hr, s->frameIndex + 1u, s->deviceGeneration);
    if (!resizeSnapshot && hr == S_OK && flight && flight->pending && drawEnd) {
        flight->selectionFrame = s->frameIndex + 1u;
        flight->selectionScene = s->sceneVersion;
        flight->selectionVersion = version;
        flight->selectionDrawEndNs = drawEnd;
    }
    cjgui_win_trace_startup_paint(s, resizeSnapshot ? "present_resize" : "present_selection",
        s->sceneVersion, s->width, s->height, (uint32_t)hr);
    windows_emit_frame_receipt(s, resizeSnapshot ? "resize" : "selection", hr);
    if (hr != S_OK) {
        ++s->presentationRejectedCount;
        if (!FAILED(hr)) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        s->lastGraphicsFailure = hr;
        if (resizeSnapshot && chargeOverlay) ++s->selectionPaintServiceTurns;
        if (resizeSnapshot && chargeViewport) ++s->viewportPaintServiceTurns;
        if (resizeSnapshot && chargePreview) ++s->previewPaintServiceTurns;
        if (cjgui_win_hresult_is_device_lost(hr)) {
            (void)cjgui_win_recover_graphics(s,0);
            cjgui_win_request_selection_paint_service(s);
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
        cjgui_win_request_selection_paint_service(s);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    s->resizePaintPending = 0u;
    ++s->frameIndex;++s->presentationAcceptedCount;
    s->multilineViewportPaintPending=0u;
    windows_settle_selection_paint_presentation(s);
    cjgui_win_settle_preview_paint_presentation(s);
    s->viewportPaintServiceTurns = 0u;
    if (!windows_native_overlay_paint_pending(s) && s->selectionPaintHasPresentation)
        s->selectionPaintServiceTurns = 0u;
    if (!windows_preview_selection_paint_pending(s)) s->previewPaintServiceTurns = 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}



typedef struct CjguiWindowsPresentCtx {
    uint64_t token, ticketId;
    CjguiInternalRendererFrameObservation obs;
    volatile LONG references, dispatchReferenceReleased;
} CjguiWindowsPresentCtx;

static void present_ctx_release(CjguiWindowsPresentCtx *ctx) {
    if (InterlockedDecrement(&ctx->references) == 0) free(ctx);
}
static void present_ctx_dispatch_release(void *raw) {
    CjguiWindowsPresentCtx *ctx = (CjguiWindowsPresentCtx *)raw;
    if (InterlockedCompareExchange(&ctx->dispatchReferenceReleased, 1, 0) == 0)
        present_ctx_release(ctx);
}
static CjguiInternalRendererStatus cjgui_windows_present_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    CjguiWindowsPresentCtx *c = (CjguiWindowsPresentCtx *)raw;
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    if (s->presentReceipt.ticketId != c->ticketId) {
        LeaveCriticalSection(&cjgui_win_g_sessionLock);
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    s->presentReceipt.projectionVersion = s->candidateScene.version;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    CjguiInternalRendererStatus st = cjgui_win_present_composable_scene_impl(c->token, &c->obs);
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    if (s->presentReceipt.ticketId == c->ticketId && !s->presentReceipt.settled) {
        CjguiInternalRendererPresentReceipt *r = &s->presentReceipt;
        r->decision = st == CJGUI_INTERNAL_RENDERER_OK ?
            CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_ACCEPTED : CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_REJECTED;
        r->terminalStatus = st;
        r->settled = 1u;
        r->resyncRequired = st != CJGUI_INTERNAL_RENDERER_OK;
        if (st == CJGUI_INTERNAL_RENDERER_OK) {
            r->observation = c->obs;
            r->observation.ticketId = c->ticketId;
        }
        if (s->presentReceiptPublished) {
            if (st == CJGUI_INTERNAL_RENDERER_OK) ++s->presentTicketAcceptedCount;
            else ++s->presentTicketRejectedCount;
        }
    }
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_present_composable_scene(
    uint64_t token, CjguiInternalRendererFrameObservation *outObservation) {
    if (!outObservation) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outObservation, 0, sizeof(*outObservation));
    CjguiWindowsPresentCtx *ctx = (CjguiWindowsPresentCtx *)calloc(1u, sizeof(*ctx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token; ctx->references = 2;
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || s->presentClosing) {
        LeaveCriticalSection(&cjgui_win_g_sessionLock);
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (s->presentReceipt.ticketId) {
        publish_present_receipt_locked(s);
        outObservation->ticketId = s->presentReceipt.ticketId;
        LeaveCriticalSection(&cjgui_win_g_sessionLock);
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    if (s->presentationTicketNext == UINT64_MAX) {
        LeaveCriticalSection(&cjgui_win_g_sessionLock); free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    ctx->ticketId = ++s->presentationTicketNext;
    s->presentReceipt.ticketId = ctx->ticketId;
    s->presentReceipt.decision = CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_PENDING;
    uint64_t ticket = ctx->ticketId;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "present",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_present_proc, ctx,
        present_ctx_dispatch_release, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    s = cjgui_win_find_session(token);
    if (s && s->presentReceipt.ticketId == ticket) {
        if (st == CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT || s->presentReceiptPublished) {
            publish_present_receipt_locked(s);
            outObservation->ticketId = ticket;
            st = CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        } else {
            if (st == CJGUI_INTERNAL_RENDERER_OK) *outObservation = ctx->obs;
            memset(&s->presentReceipt, 0, sizeof(s->presentReceipt));
        }
    }
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    // 38 transfers the dispatch reference to the existing orphan hold/reap.
    // The caller reference keeps ctx alive even when a queued timeout/cancel
    // already invoked its destructor; release each reference exactly once.
    if (cmdId == 0u || st != CJGUI_INTERNAL_RENDERER_PRESENT_PENDING)
        present_ctx_dispatch_release(ctx);
    present_ctx_release(ctx);
    return st;
}

typedef struct CjguiWindowsPresentClearCtx {
    uint64_t token;
    CjguiInternalRendererClearColor color;
    int hasColor;
    CjguiInternalRendererFrameObservation obs;
} CjguiWindowsPresentClearCtx;

static CjguiInternalRendererStatus cjgui_windows_present_clear_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsPresentClearCtx *c = (CjguiWindowsPresentClearCtx *)raw;
    return present_clear_impl(c->token, c->hasColor ? &c->color : NULL, &c->obs);
}

CjguiInternalRendererStatus cjgui_internal_renderer_present_clear(uint64_t token,
    const CjguiInternalRendererClearColor *color,
    CjguiInternalRendererFrameObservation *outObservation) {
    if (!outObservation) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsPresentClearCtx *ctx =
        (CjguiWindowsPresentClearCtx *)calloc(1u, sizeof(CjguiWindowsPresentClearCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    if (color) {
        ctx->color = *color;
        ctx->hasColor = 1;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "present_clear",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_present_clear_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outObservation = ctx->obs;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsQueryPresentCtx {
    uint64_t token;
    uint64_t ticketId;
    CjguiInternalRendererPresentReceipt receipt;
} CjguiWindowsQueryPresentCtx;

static CjguiInternalRendererStatus cjgui_windows_query_present_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsQueryPresentCtx *c = (CjguiWindowsQueryPresentCtx *)raw;
    return cjgui_win_query_present_impl(c->token, c->ticketId, &c->receipt);
}

CjguiInternalRendererStatus cjgui_internal_renderer_query_present(
    uint64_t token, uint64_t ticketId,
    CjguiInternalRendererPresentReceipt *outReceipt) {
    return cjgui_win_query_present_impl(token, ticketId, outReceipt);
}


typedef struct CjguiWindowsTicketStatsCtx {
    uint64_t token;
    CjguiInternalRendererPresentTicketStats stats;
} CjguiWindowsTicketStatsCtx;

static CjguiInternalRendererStatus cjgui_windows_ticket_stats_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTicketStatsCtx *c = (CjguiWindowsTicketStatsCtx *)raw;
    return present_ticket_stats_impl(c->token, &c->stats);
}

CjguiInternalRendererStatus cjgui_internal_renderer_present_ticket_stats(
    uint64_t token, CjguiInternalRendererPresentTicketStats *outStats) {
    return present_ticket_stats_impl(token, outStats);
}

static CjguiInternalRendererStatus present_clear_impl(uint64_t token,
    const CjguiInternalRendererClearColor *color,
    CjguiInternalRendererFrameObservation *outObservation) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !color || !outObservation) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    memset(outObservation, 0, sizeof(*outObservation));
    int32_t status = present_clear_color(s, color->red, color->green, color->blue, color->alpha);
    if (status == CJGUI_INTERNAL_RENDERER_OK) {
        outObservation->frameIndex = s->frameIndex;
        outObservation->drawableWidthPixels = s->width;
        outObservation->drawableHeightPixels = s->height;
        outObservation->contentsScale = (double)(s->dpi ? s->dpi : 96) / 96.0;
    }
    return status;
}
