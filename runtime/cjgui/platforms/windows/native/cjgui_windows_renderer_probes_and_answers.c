/* cjgui_windows_renderer_probes_and_answers.c -- 探针与平台回答生产单元
   测试探针通道、调试标量、平台回答桩、异步文本测量、native bridge 回答 */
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


// 环境变量门控的 Windows 测试探针：把 accepted 场景节点的几何换算为屏幕坐标，
// 供 guest 侧用真实 SendInput 点击（导航与输入同走系统队列）。默认关闭；
// 产品正常运行不受影响（未设置 PHAROS_WINDOWS_TEST_PROBE_FILE 时零开销）。
/* Read the actual accepted source node before measuring its click geometry.
   A mode action can precede candidate publication; this never publishes it. */
static void windows_accepted_node_observation(CjguiWindowsRendererSession *s,
    uint64_t nodeId,FILE *output) {
    CjguiWindowsSceneNode *node=cjgui_win_scene_node_by_id(&s->acceptedScene,nodeId);
    uint64_t bytes=node&&node->value?strlen(node->value):0u;
    fprintf(output,"NODE_ACCEPTANCE node=%llu ready=%u accepted_scene=%llu candidate_scene=%llu generation=%llu lease=%llu kind=%u body_bytes=%llu body_hash=%llu source_start=%llu source_end=%llu owner_version=%lld\n",
        (unsigned long long)nodeId,(unsigned)(node&&node->hasNode&&node->hasGeometry),
        (unsigned long long)s->acceptedScene.version,(unsigned long long)s->candidateScene.version,
        (unsigned long long)s->sessionGeneration,(unsigned long long)(node?node->layoutLease:0u),
        (unsigned)(node?node->node.nodeKind:0u),(unsigned long long)bytes,
        (unsigned long long)(node&&node->value?cjgui_win_fnv1a64(1469598103934665603ull,node->value,(size_t)bytes):0u),
        (unsigned long long)s->rangeSourceStart,(unsigned long long)s->rangeSourceEnd,
        (long long)s->rangeAcceptedVersion);
}

static void windows_test_probe_tick_locked(CjguiWindowsRendererSession *s) {
    const char *path = getenv("PHAROS_WINDOWS_TEST_PROBE_FILE");
    if (!path || !path[0] || !s || !s->hwnd) return;
    FILE *fp = fopen(path, "rb");
    if (!fp) return;
    char request[64];
    memset(request, 0, sizeof(request));
    size_t got = fread(request, 1u, sizeof(request) - 1u, fp);
    fclose(fp);
    if (got == 0u) return;
    // 单次语义：请求处理前先清空文件，避免每个 pump 重复执行同一请求。
    {
        FILE *clear = fopen(path, "wb");
        if (clear) fclose(clear);
    }
    unsigned int roiCount=0u;
    if(sscanf(request,"ROI_ARM %u",&roiCount)==1) {
        const char *directory=getenv("PHAROS_WINDOWS_SELECTION_ROI_DIR");
        int armed=directory && directory[0] && roiCount>0u && roiCount<=16u &&
            s->selectionRoiBytes<CJGUI_WINDOWS_ROI_BYTE_LIMIT;
        if(armed)s->selectionRoiRemaining=roiCount;
        char outputPath[1024];snprintf(outputPath,sizeof(outputPath),"%s.out",path);
        FILE *output=fopen(outputPath,"wb");if(output){fprintf(output,"ROI_ARM_RESULT armed=%d count=%u bytes=%llu\n",armed,
            armed?roiCount:0u,(unsigned long long)s->selectionRoiBytes);fclose(output);}return;
    }
    unsigned long long positionNode = 0ull;
    unsigned int positionUnits = 0u;
    if (sscanf(request, "TEXT_POSITION %llu %u", &positionNode, &positionUnits) == 2) {
        char outputPath[1024]; snprintf(outputPath, sizeof(outputPath), "%s.out", path);
        FILE *output = fopen(outputPath, "wb");
        CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, (uint64_t)positionNode);
        const char *body = node ? cjgui_win_text_layout_value(node) : NULL;
        uint64_t byte = 0u, totalBytes = 0u; uint32_t totalUnits = 0u;
        uint64_t meta[8] = {0}; double rect[4] = {0};
        CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        if (body && cjgui_win_text_layout_units(body, &totalBytes, &totalUnits) == CJGUI_INTERNAL_RENDERER_OK &&
            totalBytes <= 262144u && cjgui_win_utf8_offset_for_utf16(body, positionUnits, &byte)) {
            status = cjgui_win_text_position_v1_impl(s->token, positionNode, s->acceptedScene.version,
                0u, (int64_t)byte, 1u, 0u, 0u, 0u, 0.0, 0.0, meta, rect);
        }
        if (output) {
            POINT point = {0, 0};
            double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
            if (status == CJGUI_INTERNAL_RENDERER_OK) {
                point.x = (LONG)lround(rect[0] * scale);
                point.y = (LONG)lround((rect[1] + rect[3] / 2.0) * scale);
                if (!ClientToScreen(s->hwnd, &point)) status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            fprintf(output, "TEXT_POSITION_RESULT node=%llu units=%u status=%d scene=%llu lease=%llu screen=%ld,%ld rect=%.6f,%.6f,%.6f,%.6f body_bytes=%llu body_hash=%llu\n",
                positionNode, positionUnits, (int)status,
                (unsigned long long)s->acceptedScene.version, (unsigned long long)meta[0],
                point.x, point.y, rect[0], rect[1], rect[2], rect[3],
                (unsigned long long)totalBytes,
                (unsigned long long)(body ? cjgui_win_fnv1a64(1469598103934665603ull, body, (size_t)totalBytes) : 0u));
            fclose(output);
        }
        return;
    }
    unsigned long long acceptanceNode=0ull;
    if (sscanf(request,"ACCEPTED_NODE %llu",&acceptanceNode)==1) {
        char outputPath[1024];_snprintf(outputPath,sizeof(outputPath),"%s.out",path);
        FILE *output=fopen(outputPath,"wb");
        if(output){windows_accepted_node_observation(s,acceptanceNode,output);fclose(output);}
        return;
    }
    unsigned long long nodeId = 0ull;
    int matchedRect = sscanf(request, "NODE_RECT %llu", &nodeId);
    unsigned long long clickId = 0ull;
    int matchedClick = sscanf(request, "CLICK_NODE %llu", &clickId);
    int matchedMouseDiag = (strcmp(request, "MOUSE_DIAG") == 0);
    unsigned long long wheelNode = 0ull;
    int wheelDeltaArgument = 0;
    int matchedWheelNode = sscanf(request, "WHEEL_NODE %llu %d", &wheelNode, &wheelDeltaArgument);
    double wheelCssX = 0.0, wheelCssY = 0.0;
    int wheelAtDelta = 0;
    int matchedWheelAt = sscanf(request, "WHEEL_AT %lf %lf %d", &wheelCssX, &wheelCssY, &wheelAtDelta);
    unsigned long long stateNode = 0ull;
    int matchedScrollState = sscanf(request, "SCROLL_STATE %llu", &stateNode);
    if (strcmp(request, "TRACE") == 0) {
        char outputPath[1024];_snprintf(outputPath,sizeof(outputPath),"%s.out",path);
        FILE *output=fopen(outputPath,"wb");
        if(output){cjgui_win_trace_dump(s,output);fclose(output);}
        return;
    }
    if (strcmp(request, "INPUT_STATE") == 0) {
        char outputPath[1024];_snprintf(outputPath,sizeof(outputPath),"%s.out",path);
        FILE *output=fopen(outputPath,"wb");
        if(output) {
            fprintf(output,"INPUT_STATE scene=%llu node=%llu selection=%u:%u gate_pending=%u gate_request=%llu gate_binding=%llu provisional=%u outcome=%u receipt=%llu armed=%d closed=%d nonce=%llu generation=%llu binding=%llu context=%llu mirror=%llu owner=%lld proxy=%llu range_scene=%llu previous=%llu accepted=%llu accepted_version=%lld range_selection=%u:%u head=%u tail=%u window=%llu source_start=%llu source_end=%llu resource=%lld\n",
                (unsigned long long)s->sceneVersion,(unsigned long long)s->focusedNodeId,
                s->selectionStart16,s->selectionEnd16,s->sourceInstallPending,
                (unsigned long long)s->sourceInstallRequestId,(unsigned long long)s->sourceInstallBindingEpoch,
                s->sourceInstallProvisional,s->sourceInstallOutcome,(unsigned long long)s->sourceInstallProvisionalNonce,
                s->rangeArmed,s->rangeClosed,(unsigned long long)s->rangeNonce,(unsigned long long)s->rangeGeneration,
                (unsigned long long)s->rangeBindingEpoch,(unsigned long long)s->rangeContextEpoch,
                (unsigned long long)s->rangeMirrorRevision,(long long)s->rangeOwnerVersion,
                (unsigned long long)s->rangeProxyGeneration,(unsigned long long)s->rangeSceneVersion,
                (unsigned long long)s->rangePrevSeq,(unsigned long long)s->rangeAcceptedSeq,
                (long long)s->rangeAcceptedVersion,s->rangeSelectionStart16,s->rangeSelectionEnd16,
                s->rangeClaimHead,s->rangeClaimTail,(unsigned long long)s->rangeWindowToken,
                (unsigned long long)s->rangeSourceStart,(unsigned long long)s->rangeSourceEnd,
                (long long)s->rangeResourceId);
            fclose(output);
        }
        return;
    }
    if (strcmp(request, "OWNER_TRACE") == 0) {
        char outputPath[1024];_snprintf(outputPath,sizeof(outputPath),"%s.out",path);
        FILE *output=fopen(outputPath,"wb");
        if(output){cjgui_win_owner_trace_dump(output);fclose(output);}
        return;
    }
    if (strcmp(request, "WORKLOAD") == 0) {
        char outputPath[1024];
        _snprintf(outputPath, sizeof(outputPath), "%s.out", path);
        FILE *output = fopen(outputPath, "wb");
        if (output) {
            int previewPending = s->previewPaintBatch.active &&
                cjgui_win_preview_batch_matches(s, &s->acceptedScene) &&
                (!s->previewPaintHasPresentation ||
                 s->previewPaintPresentedKey != s->previewPaintBatch.key ||
                 s->previewPaintPresentedScene != s->previewPaintBatch.sceneVersion ||
                 !s->previewPaintPresentedVisible);
            fprintf(output, "WORKLOAD scene=%llu frame=%llu clock_ns=%llu layouts=%llu layout_reuse=%llu raster_count=%llu raster_bytes=%llu raster_us=%llu upload_count=%llu upload_bytes=%llu upload_us=%llu texture_lease_allocs=%llu texture_lease_releases=%llu live_bytes=%llu peak_live_bytes=%llu resources=%llu scratch_bytes=%llu prep_units=%llu prep_deadline_hits=%llu preview_active=%u preview_key=%llu preview_scene=%llu preview_owner_version=%llu preview_owner_revision=%llu preview_projection=%llu preview_device_generation=%llu preview_drawn_key=%llu preview_drawn_scene=%llu preview_presented_key=%llu preview_presented_scene=%llu preview_pending=%u selection_service_turns=%u device_generation=%llu recovery_count=%llu recovery_pending=%u recovery_attempts=%u last_hr=%08lx controlled_pending=%u\n",
                (unsigned long long)s->sceneVersion, (unsigned long long)s->frameIndex,
                (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
                (unsigned long long)s->textLayoutPreparationCount,
                (unsigned long long)s->textLayoutReuseCount,
                (unsigned long long)s->textRasterCount, (unsigned long long)s->textRasterBytes,
                (unsigned long long)s->textRasterMicros,
                (unsigned long long)s->textUploadCount, (unsigned long long)s->textUploadBytes,
                (unsigned long long)s->textUploadMicros,
                (unsigned long long)s->textTextureLeaseAllocationCount,
                (unsigned long long)s->textTextureLeaseReleaseCount,
                (unsigned long long)s->textTextureBytesInUse,
                (unsigned long long)s->textTexturePeakBytes,
                (unsigned long long)s->textTextureResourceCount,
                (unsigned long long)s->textScratchBytesInUse,
                (unsigned long long)s->preparationUnitCount,
                (unsigned long long)s->preparationDeadlineHits,
                (unsigned)s->previewPaintBatch.active,
                (unsigned long long)s->previewPaintBatch.key,
                (unsigned long long)s->previewPaintBatch.sceneVersion,
                (unsigned long long)s->previewPaintBatch.ownerVersion,
                (unsigned long long)s->previewPaintBatch.ownerRevision,
                (unsigned long long)s->previewPaintBatch.projectionId,
                (unsigned long long)s->previewPaintBatch.deviceGeneration,
                (unsigned long long)s->previewPaintDrawnKey,
                (unsigned long long)s->previewPaintDrawnScene,
                (unsigned long long)s->previewPaintPresentedKey,
                (unsigned long long)s->previewPaintPresentedScene,
                (unsigned)previewPending, s->selectionPaintServiceTurns,
                (unsigned long long)s->deviceGeneration,
                (unsigned long long)s->deviceRecoveryCount,
                s->graphicsRecoveryPending, s->graphicsRecoveryAttempts,
                (unsigned long)s->lastGraphicsFailure, s->controlledDeviceFault);
            fclose(output);
        }
        return;
    }
    double hitX = 0.0, hitY = 0.0;
    int matchedHittest = (sscanf(request, "HITTEST %lf %lf", &hitX, &hitY) == 2);
    unsigned long long downId = 0ull;
    int matchedDown = sscanf(request, "DOWN_NODE %llu", &downId);
    unsigned long long upId = 0ull;
    int matchedUp = sscanf(request, "UP_NODE %llu", &upId);
    if (matchedRect != 1 && matchedClick != 1 && !matchedMouseDiag && !matchedHittest &&
        matchedDown != 1 && matchedUp != 1 && matchedWheelNode != 2 && matchedWheelAt != 3 &&
        matchedScrollState != 1) return;
    if (matchedScrollState == 1) {
        /* 测试探针：报告一条已接受节点的正文内部滚动状态（多行正文的私有视口）。
           仅诊断用，不修改 owner、选区或布局。 */
        CjguiWindowsSceneNode *stateEntry = cjgui_win_scene_node_by_id(&s->acceptedScene, stateNode);
        char statePath[1024];
        _snprintf(statePath, sizeof(statePath), "%s.out", path);
        FILE *stateOut = fopen(statePath, "wb");
        if (!stateOut) return;
        if (!stateEntry || !stateEntry->hasNode) {
            fprintf(stateOut, "SCROLL_STATE node=%llu missing scene=%llu\n",
                stateNode, (unsigned long long)s->acceptedScene.version);
            fclose(stateOut);
            return;
        }
        double layoutHeight = -1.0;
        if (stateEntry->textLayout) {
            DWRITE_TEXT_METRICS metrics = {0};
            if (SUCCEEDED(IDWriteTextLayout_GetMetrics(stateEntry->textLayout, &metrics)))
                layoutHeight = metrics.height;
        }
        fprintf(stateOut,
            "SCROLL_STATE node=%llu hwnd=%llu kind=%d scene=%llu height=%.2f scrollY=%.2f layoutHeight=%.2f canvas=%.2f top=%.2f\n",
            (unsigned long long)stateEntry->node.nodeId, (unsigned long long)(uintptr_t)s->hwnd,
            (int)stateEntry->node.nodeKind,
            (unsigned long long)s->acceptedScene.version, (double)stateEntry->node.height,
            stateEntry->multilineScrollY, layoutHeight,
            (double)stateEntry->node.height + stateEntry->multilineScrollY,
            (double)stateEntry->node.y + stateEntry->geometry.translateY - stateEntry->multilineScrollY);
        fclose(stateOut);
        return;
    }
    if (matchedWheelNode == 2 || matchedWheelAt == 3) {
        /* 测试探针：以真实 WM_MOUSEWHEEL 消息（同名 WndProc 路径）注入滚轮。
           与物理滚轮的区别仅在来源；命中、路由、滚动状态和投影仍走同一条链路。 */
        double cssX = wheelCssX;
        double cssY = wheelCssY;
        int delta = (matchedWheelNode == 2) ? wheelDeltaArgument : wheelAtDelta;
        unsigned long long resolvedNode = 0ull;
        int resolvedKind = -1;
        if (matchedWheelNode == 2) {
            CjguiWindowsSceneNode *wheelEntry = cjgui_win_scene_node_by_id(&s->acceptedScene, wheelNode);
            if (!wheelEntry || !wheelEntry->hasNode) {
                char missPath[1024];
                _snprintf(missPath, sizeof(missPath), "%s.out", path);
                FILE *missOut = fopen(missPath, "wb");
                if (missOut) {
                    fprintf(missOut, "WHEEL_RESULT node=%llu missing\n", wheelNode);
                    fclose(missOut);
                }
                return;
            }
            cssX = (double)wheelEntry->node.x + (double)wheelEntry->node.width / 2.0;
            cssY = (double)wheelEntry->node.y + (double)wheelEntry->node.height / 2.0;
            resolvedNode = (unsigned long long)wheelEntry->node.nodeId;
            resolvedKind = (int)wheelEntry->node.nodeKind;
        } else {
            resolvedNode = 0ull;
            resolvedKind = -1;
        }
        if (!delta) delta = -WHEEL_DELTA;
        double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
        POINT wheelPoint = {(LONG)(cssX * scale), (LONG)(cssY * scale)};
        if (!ClientToScreen(s->hwnd, &wheelPoint)) {
            char failPath[1024];
            _snprintf(failPath, sizeof(failPath), "%s.out", path);
            FILE *failOut = fopen(failPath, "wb");
            if (failOut) {
                fprintf(failOut, "WHEEL_RESULT client_to_screen_failed css=%.1f,%.1f\n", cssX, cssY);
                fclose(failOut);
            }
            return;
        }
        WPARAM wheelWParam = MAKEWPARAM(0, (WORD)(SHORT)delta);
        LPARAM wheelLParam = MAKELPARAM(wheelPoint.x, wheelPoint.y);
        SendMessageW(s->hwnd, WM_MOUSEWHEEL, wheelWParam, wheelLParam);
        char wheelPath[1024];
        _snprintf(wheelPath, sizeof(wheelPath), "%s.out", path);
        FILE *wheelOut = fopen(wheelPath, "wb");
        if (wheelOut) {
            fprintf(wheelOut,
                "WHEEL_RESULT node=%llu kind=%d css=%.1f,%.1f screen=%ld,%ld delta=%d scene=%llu\n",
                resolvedNode, resolvedKind, cssX, cssY, (long)wheelPoint.x, (long)wheelPoint.y, delta,
                (unsigned long long)s->acceptedScene.version);
            fclose(wheelOut);
        }
        return;
    }
    if (matchedClick == 1 && clickId != 0ull) {
        // 进程内测试点击：owner 线程直接向自己的窗口发送真实鼠标消息，
        // 复用与物理点击相同的 WndProc/命中/事件路径；仅测试探针门控。
        CjguiWindowsSceneNode *clickNode = cjgui_win_scene_node_by_id(&s->acceptedScene, clickId);
        char clickPath[1024];
        _snprintf(clickPath, sizeof(clickPath), "%s.out", path);
        FILE *clickOut = fopen(clickPath, "wb");
        if (!clickOut) return;
        if (!clickNode || !clickNode->hasNode) {
            fprintf(clickOut, "CLICK_RESULT %llu missing\n", clickId);
            fclose(clickOut);
            return;
        }
        double clickScale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
        int clickCx = (int)(((double)clickNode->node.x + (double)clickNode->node.width / 2.0) * clickScale);
        int clickCy = (int)(((double)clickNode->node.y + (double)clickNode->node.height / 2.0) * clickScale);
        if (clickCx < 1) clickCx = 1;
        if (clickCy < 1) clickCy = 1;
        LPARAM clickPoint = MAKELPARAM(clickCx, clickCy);
        SendMessageW(s->hwnd, WM_LBUTTONDOWN, MK_LBUTTON, clickPoint);
        SendMessageW(s->hwnd, WM_LBUTTONUP, 0u, clickPoint);
        fprintf(clickOut, "CLICK_RESULT %llu at=%d,%d\n", clickId, clickCx, clickCy);
        fclose(clickOut);
        return;
    }
    if (matchedDown == 1 && downId != 0ull) {
        /* 分步定位：只发 DOWN 不发 UP，区分 dispatch 直接失败与 UP 配对假象。 */
        CjguiWindowsSceneNode *downNode = cjgui_win_scene_node_by_id(&s->acceptedScene, downId);
        char downPath[1024];
        _snprintf(downPath, sizeof(downPath), "%s.out", path);
        FILE *downOut = fopen(downPath, "wb");
        if (!downOut) return;
        if (!downNode || !downNode->hasNode) {
            fprintf(downOut, "DOWN_RESULT %llu missing\n", downId);
            fclose(downOut);
            return;
        }
        double downScale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
        int downCx = (int)(((double)downNode->node.x + (double)downNode->node.width / 2.0) * downScale);
        int downCy = (int)(((double)downNode->node.y + (double)downNode->node.height / 2.0) * downScale);
        if (downCx < 1) downCx = 1;
        if (downCy < 1) downCy = 1;
        SendMessageW(s->hwnd, WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(downCx, downCy));
        fprintf(downOut, "DOWN_RESULT %llu at=%d,%d\n", downId, downCx, downCy);
        fclose(downOut);
        return;
    }
    if (matchedUp == 1 && upId != 0ull) {
        /* 分步定位：只发 UP 不发 DOWN，与 DOWN_NODE 配对使用。 */
        CjguiWindowsSceneNode *upNode = cjgui_win_scene_node_by_id(&s->acceptedScene, upId);
        char upPath[1024];
        _snprintf(upPath, sizeof(upPath), "%s.out", path);
        FILE *upOut = fopen(upPath, "wb");
        if (!upOut) return;
        if (!upNode || !upNode->hasNode) {
            fprintf(upOut, "UP_RESULT %llu missing\n", upId);
            fclose(upOut);
            return;
        }
        double upScale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
        int upCx = (int)(((double)upNode->node.x + (double)upNode->node.width / 2.0) * upScale);
        int upCy = (int)(((double)upNode->node.y + (double)upNode->node.height / 2.0) * upScale);
        if (upCx < 1) upCx = 1;
        if (upCy < 1) upCy = 1;
        SendMessageW(s->hwnd, WM_LBUTTONUP, 0u, MAKELPARAM(upCx, upCy));
        fprintf(upOut, "UP_RESULT %llu at=%d,%d\n", upId, upCx, upCy);
        fclose(upOut);
        return;
    }
    if (matchedMouseDiag) {
        /* posted 鼠标管线可见性：raw 环深度、事件数、按压/选择/捕获标志、
           焦点归属。零开销门控（同文件探针），供 posted-click 定层。 */
        char diagPath[1024];
        _snprintf(diagPath, sizeof(diagPath), "%s.out", path);
        FILE *diagOut = fopen(diagPath, "wb");
        if (!diagOut) return;
        uint32_t rawDepth = (s->rawHead + CJGUI_WINDOWS_RAW_RING_CAPACITY -
            s->rawTail) % CJGUI_WINDOWS_RAW_RING_CAPACITY;
        int focused = s->hwnd && GetFocus() == s->hwnd ? 1 : 0;
        int pl0 = -1, pl1 = -1, pl2 = -1, pl3 = -1;
        if (s->dbgPushCount >= 1u) pl3 = (int)s->dbgPushLog[(s->dbgPushCount - 1u) % 8u];
        if (s->dbgPushCount >= 2u) pl2 = (int)s->dbgPushLog[(s->dbgPushCount - 2u) % 8u];
        if (s->dbgPushCount >= 3u) pl1 = (int)s->dbgPushLog[(s->dbgPushCount - 3u) % 8u];
        if (s->dbgPushCount >= 4u) pl0 = (int)s->dbgPushLog[(s->dbgPushCount - 4u) % 8u];
        int r0 = -1, r1 = -1, r2 = -1, r3 = -1;
        if (s->dbgRawCount >= 1u) r3 = (int)s->dbgRawLog[(s->dbgRawCount - 1u) % 8u];
        if (s->dbgRawCount >= 2u) r2 = (int)s->dbgRawLog[(s->dbgRawCount - 2u) % 8u];
        if (s->dbgRawCount >= 3u) r1 = (int)s->dbgRawLog[(s->dbgRawCount - 3u) % 8u];
        if (s->dbgRawCount >= 4u) r0 = (int)s->dbgRawLog[(s->dbgRawCount - 4u) % 8u];
        fprintf(diagOut, "MOUSE_DIAG rawDepth=%u eventCount=%u press=%u sel=%u cap=%u focused=%d pushTotal=%u last4=%d,%d,%d,%d upNode=%llu upFlags=%u sceneDown=%llu sceneUp=%llu downMark=%u upMark=%u rawTotal=%u rawLast4=%d,%d,%d,%d upStage=%u upReject=%u upOld=%llu upNew=%llu upFresh=%llu moveStage=%u moveReject=%u moveOld=%llu moveNew=%llu moveUpdates=%u moveContinued=%u moveCancelled=%u\n",
            rawDepth, s->eventCount, s->mousePressActive, s->mouseSelectionActive,
            s->mouseCaptureActive, focused, s->dbgPushCount, pl0, pl1, pl2, pl3,
            (unsigned long long)s->dbgUpNode, s->dbgUpFlags,
            (unsigned long long)s->dbgSceneDown, (unsigned long long)s->dbgSceneUp,
            s->dbgDownPushMark, s->dbgUpEntryMark, s->dbgRawCount, r0, r1, r2, r3,
            s->dbgUpStage, s->dbgUpReject,
            (unsigned long long)s->dbgUpOld, (unsigned long long)s->dbgUpNew,
            (unsigned long long)s->dbgUpFreshHit,
            s->dbgMoveStage, s->dbgMoveReject,
            (unsigned long long)s->dbgMoveOld, (unsigned long long)s->dbgMoveNew,
            s->dbgMoveUpdates, s->dbgMoveContinued, s->dbgMoveCancelled);
        fclose(diagOut);
        return;
    }
    if (matchedHittest) {
        /* 分层定位：与 mouse_down 完全相同的命中路径（/scale + acceptedScene
           逆序 + interactive/readonly + contains），报告实际命中的条目。 */
        char hitPath[1024];
        _snprintf(hitPath, sizeof(hitPath), "%s.out", path);
        FILE *hitOut = fopen(hitPath, "wb");
        if (!hitOut) return;
        double hitScale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
        double cssX = hitX / hitScale, cssY = hitY / hitScale;
        uint32_t hitIndex = UINT32_MAX;
        CjguiWindowsSceneNode *hit = cjgui_win_node_at_accepted_point(s, cssX, cssY, &hitIndex);
        if (!hit) {
            fprintf(hitOut, "HITTEST none css=%.1f,%.1f configured=%d count=%u\n",
                cssX, cssY, s->acceptedScene.configured ? 1 : 0, s->acceptedScene.count);
        } else {
            fprintf(hitOut, "HITTEST index=%u nodeId=%llu kind=%d interactive=%d readonly=%d css=%.1f,%.1f\n",
                hitIndex, (unsigned long long)hit->node.nodeId, (int)hit->node.nodeKind,
                hit->node.isInteractive ? 1 : 0, hit->node.isReadOnly ? 1 : 0, cssX, cssY);
        }
        fclose(hitOut);
        return;
    }
    nodeId = nodeId;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    char outPath[1024];
    _snprintf(outPath, sizeof(outPath), "%s.out", path);
    FILE *out = fopen(outPath, "wb");
    if (!out) return;
    if (!node) {
        fprintf(out, "NODE_RECT_RESULT %llu missing\n", nodeId);
    } else {
        double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
        int cw = (int)((double)node->node.width * scale);
        int ch = (int)((double)node->node.height * scale);
        POINT center;
        center.x = (LONG)((double)node->node.x * scale) + cw / 2;
        center.y = (LONG)((double)node->node.y * scale) + ch / 2;
        ClientToScreen(s->hwnd, &center);
        RECT client;
        RECT windowRect;
        memset(&client, 0, sizeof(client));
        memset(&windowRect, 0, sizeof(windowRect));
        GetClientRect(s->hwnd, &client);
        GetWindowRect(s->hwnd, &windowRect);
        POINT clickPoint;
        long long clientClickX = 0;
        long long clientClickY = 0;
        {
            long long innerX = (long long)node->node.x +
                ((long long)node->node.width > 24 ? 12 : (long long)node->node.width / 2);
            clientClickX = (long long)((double)innerX * scale);
            clientClickY = (long long)(((double)node->node.y + (double)node->node.height / 2.0) * scale);
            clickPoint.x = (LONG)clientClickX;
            clickPoint.y = (LONG)clientClickY;
            ClientToScreen(s->hwnd, &clickPoint);
        }
        double layoutWidth = 0.0;
        double layoutHeight = 0.0;
        CjguiWindowsSceneNode *root = cjgui_win_scene_node_by_id(&s->acceptedScene, 100ull);
        if (root && root->node.width > 0 && root->node.height > 0) {
            layoutWidth = (double)root->node.width;
            layoutHeight = (double)root->node.height;
        }
        fprintf(out, "NODE_RECT_RESULT %llu screen=%ld,%ld click=%ld,%ld client_click=%lld,%lld size=%dx%d client=%ldx%ld dpi=%u node_rect=%lld,%lld,%lld,%lld frac=%.6f,%.6f winrect=%ld,%ld,%ld,%ld layout=%.1fx%.1f kind=%d interactive=%d readonly=%d hasNode=%d hasGeom=%d tr=%.1f,%.1f\n",
            nodeId, (long)center.x, (long)center.y, (long)clickPoint.x, (long)clickPoint.y,
            clientClickX, clientClickY, cw, ch,
            (long)(client.right - client.left), (long)(client.bottom - client.top),
            (unsigned)s->dpi,
            (long long)node->node.x, (long long)node->node.y,
            (long long)node->node.width, (long long)node->node.height,
            layoutWidth > 0.0 ? ((double)node->node.x + (double)node->node.width / 2.0) / layoutWidth : 0.0,
            layoutHeight > 0.0 ? ((double)node->node.y + (double)node->node.height / 2.0) / layoutHeight : 0.0,
            (long)windowRect.left, (long)windowRect.top, (long)windowRect.right, (long)windowRect.bottom,
            layoutWidth, layoutHeight,
            (int)node->node.nodeKind,
            node->node.isInteractive ? 1 : 0, node->node.isReadOnly ? 1 : 0,
            node->hasNode ? 1 : 0, node->hasGeometry ? 1 : 0,
            node->geometry.translateX, node->geometry.translateY);
    }
    fclose(out);
}

/* Test-only probe channel. Two threads can reach it -- the owner-driven pump and
   the window thread message loop -- and the protocol is read-then-clear, so without
   a claimer the two consumers could interleave and the gate would read a stale or
   missing reply. One claimer wins; the loser does nothing and the caller next poll
   retries. Not per-session on purpose: the channel is a single test file. */
void cjgui_win_test_probe_tick(CjguiWindowsRendererSession *s) {
    static volatile LONG probeBusy = 0;

    if (InterlockedCompareExchange(&probeBusy, 1l, 0l) != 0l) return;
    windows_test_probe_tick_locked(s);
    InterlockedExchange(&probeBusy, 0l);
}

int32_t cjgui_macos_reduce_motion_enabled(void) {
    BOOL clientAnimations = TRUE;
    return SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &clientAnimations, 0)
        ? (clientAnimations ? 0 : 1) : 0;
}

int32_t cjgui_macos_effective_dark_mode(void) {
    DWORD light = 1u, bytes = sizeof(light);
    LONG result = RegGetValueW(HKEY_CURRENT_USER,
        L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
        L"AppsUseLightTheme", RRF_RT_REG_DWORD, NULL, &light, &bytes);
    return result == ERROR_SUCCESS && light == 0u ? 1 : 0;
}

int32_t cjgui_macos_window_visible(int64_t windowNumber) {
    HWND hwnd = (HWND)(intptr_t)windowNumber;
    return hwnd && IsWindow(hwnd) && IsWindowVisible(hwnd) ? 1 : 0;
}

int32_t cjgui_macos_window_minimized(int64_t windowNumber) {
    HWND hwnd = (HWND)(intptr_t)windowNumber;
    return hwnd && IsWindow(hwnd) && IsIconic(hwnd) ? 1 : 0;
}

int64_t cjgui_macos_control_accent_srgb8(void) {
    COLORREF color = GetSysColor(COLOR_HIGHLIGHT);
    uint32_t rgb = ((uint32_t)GetRValue(color) << 16) |
        ((uint32_t)GetGValue(color) << 8) | (uint32_t)GetBValue(color);
    return (int64_t)(0x01000000u | rgb);
}

/* Windows private text-measure tickets. A candidate owns the consumer;
   the system callback owns execution. No HWND, session or GPU object crosses
   into the worker. A slot and its reservation retire only after both leave. */
#define CJGUI_WINDOWS_ASYNC_MEASURE_SLOTS 4u
#define CJGUI_WINDOWS_ASYNC_MEASURE_MAX_BYTES 131072u
#define CJGUI_WINDOWS_ASYNC_MEASURE_RESERVED_BYTES 262144u

typedef struct CjguiWindowsAsyncMeasureJob {
    uint64_t handle;
    char *text;
    size_t bytes;
    double fontSize;
    uint32_t fontWeight, fontFamily, width, slot;
    uint8_t textMetrics, consumerLive, completed;
    int32_t status, failure;
    CjguiInternalRendererTextMeasurement metrics;
} CjguiWindowsAsyncMeasureJob;
static SRWLOCK g_windowsAsyncMeasureLock=SRWLOCK_INIT;
static CjguiWindowsAsyncMeasureJob *g_windowsAsyncMeasureJobs[CJGUI_WINDOWS_ASYNC_MEASURE_SLOTS];
static uint64_t g_windowsAsyncMeasureNextHandle=1u;
static size_t g_windowsAsyncMeasureReservedBytes=0u;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
static HANDLE g_windowsAsyncMeasureTestGate=NULL;
static volatile LONG g_windowsAsyncMeasureTestAtGate=0;
static DWORD g_windowsAsyncMeasureTestWorkerTid=0;
#endif

static CjguiWindowsAsyncMeasureJob *windows_async_measure_find(uint64_t handle) {
    if (!handle) return NULL;
    for (uint32_t i=0;i<CJGUI_WINDOWS_ASYNC_MEASURE_SLOTS;i++) {
        CjguiWindowsAsyncMeasureJob *j=g_windowsAsyncMeasureJobs[i];
        if (j && j->handle==handle) return j;
    }
    return NULL;
}
static void windows_async_measure_retire_locked(CjguiWindowsAsyncMeasureJob *j) {
    g_windowsAsyncMeasureJobs[j->slot]=NULL;
    g_windowsAsyncMeasureReservedBytes-=j->bytes;
    free(j->text);free(j);
}
static void CALLBACK windows_async_measure_worker(PTP_CALLBACK_INSTANCE instance,void *raw) {
    (void)instance;
    CjguiWindowsAsyncMeasureJob *j=(CjguiWindowsAsyncMeasureJob *)raw;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    g_windowsAsyncMeasureTestWorkerTid=GetCurrentThreadId();
    if (g_windowsAsyncMeasureTestGate) {
        InterlockedIncrement(&g_windowsAsyncMeasureTestAtGate);
        WaitForSingleObject(g_windowsAsyncMeasureTestGate,INFINITE);
        InterlockedDecrement(&g_windowsAsyncMeasureTestAtGate);
    }
#endif
    AcquireSRWLockExclusive(&g_windowsAsyncMeasureLock);
    uint8_t live=j->consumerLive;
    ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);
    int32_t failure=CJGUI_INTERNAL_RENDERER_OK;
    CjguiInternalRendererTextMeasurement result={0};
    if (live) {
        HRESULT com=CoInitializeEx(NULL,COINIT_MULTITHREADED);
        IDWriteFactory *factory=NULL;IDWriteTextLayout *layout=NULL;
        DWRITE_TEXT_METRICS metrics={0};HRESULT hr=S_OK;
        if (FAILED(com)) failure=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        if (failure==CJGUI_INTERNAL_RENDERER_OK) {
            hr=DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED,&IID_IDWriteFactory,(IUnknown **)&factory);
            if (FAILED(hr)||!factory) failure=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        if (failure==CJGUI_INTERNAL_RENDERER_OK) failure=cjgui_win_create_measured_text_layout_for_factory(
            factory,&hr,j->text,j->fontSize,j->fontWeight,j->fontFamily,
            j->width?(FLOAT)j->width:100000.0f,100000.0f,&layout,&metrics,NULL);
        if (failure==CJGUI_INTERNAL_RENDERER_OK) {
            double width=ceil((double)metrics.widthIncludingTrailingWhitespace),height=ceil((double)metrics.height);
            if (!isfinite(width)||!isfinite(height)||width<0||height<0||width>UINT32_MAX||height>UINT32_MAX||(!j->textMetrics&&height>1000000.0)||metrics.lineCount>65536u)
                failure=CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
            else {
                result.width=(uint32_t)width;result.height=(uint32_t)height;
                if (j->textMetrics) {
                    UINT32 count=metrics.lineCount,actual=0;
                    DWRITE_LINE_METRICS *lines=count?(DWRITE_LINE_METRICS *)calloc(count,sizeof(*lines)):NULL;
                    HRESULT lineHr=count&&!lines?E_OUTOFMEMORY:IDWriteTextLayout_GetLineMetrics(layout,lines,count,&actual);
                    if (FAILED(lineHr)) failure=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    else if (actual) {result.lineHeight=(uint32_t)ceil(lines[0].height);result.baseline=(uint32_t)ceil(lines[0].baseline);}
                    free(lines);
                }
            }
        }
        if (layout) IDWriteTextLayout_Release(layout);
        if (factory) IDWriteFactory_Release(factory);
        if (SUCCEEDED(com)) CoUninitialize();
    }
    AcquireSRWLockExclusive(&g_windowsAsyncMeasureLock);
    j->metrics=result;j->failure=failure;j->completed=1;
    j->status=!j->consumerLive?5:failure==CJGUI_INTERNAL_RENDERER_OK?3:4;
    if (!j->consumerLive) windows_async_measure_retire_locked(j);
    ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);
    /* No access to the ticket after the completed/retired publication. */
}
static int32_t windows_async_measure_begin(const char *text,uint64_t byteLength,
    double fontSize,uint32_t fontWeight,uint32_t fontFamily,uint32_t width,
    uint8_t textMetrics,uint64_t *outHandle) {
    if (outHandle) *outHandle=0;
    if (!outHandle||!text||byteLength>CJGUI_WINDOWS_ASYNC_MEASURE_MAX_BYTES||
        !isfinite(fontSize)||fontSize<=0||fontSize>512||fontFamily>3||
        !(fontWeight==0||fontWeight==1||(fontWeight>=100&&fontWeight<=900&&fontWeight%100==0))||
        (!textMetrics&&!width)||strnlen(text,(size_t)byteLength+1u)!=byteLength) return 7;
    if (byteLength && MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,(int)byteLength,NULL,0)<=0) return 7;
    AcquireSRWLockExclusive(&g_windowsAsyncMeasureLock);
    uint32_t slot=0;while(slot<CJGUI_WINDOWS_ASYNC_MEASURE_SLOTS&&g_windowsAsyncMeasureJobs[slot]) slot++;
    if (slot==CJGUI_WINDOWS_ASYNC_MEASURE_SLOTS||byteLength>CJGUI_WINDOWS_ASYNC_MEASURE_RESERVED_BYTES-g_windowsAsyncMeasureReservedBytes) {
        ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);return 1;
    }
    if (!g_windowsAsyncMeasureNextHandle) {ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);return 4;}
    CjguiWindowsAsyncMeasureJob *j=(CjguiWindowsAsyncMeasureJob *)calloc(1,sizeof(*j));
    if (!j) {ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);return 4;}
    j->text=(char *)malloc((size_t)byteLength+1u);
    if (!j->text) {free(j);ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);return 4;}
    memcpy(j->text,text,(size_t)byteLength);j->text[byteLength]=0;
    j->bytes=(size_t)byteLength;j->handle=g_windowsAsyncMeasureNextHandle++;j->slot=slot;
    j->fontSize=fontSize;j->fontWeight=fontWeight;j->fontFamily=fontFamily;j->width=width;
    j->textMetrics=textMetrics;j->consumerLive=1;j->status=2;
    g_windowsAsyncMeasureJobs[slot]=j;g_windowsAsyncMeasureReservedBytes+=j->bytes;
    uint64_t handle=j->handle;
    /* Keep admission locked until submission returns; an early callback cannot
       retire this ticket before begin publishes the copied scalar handle. */
    if (!TrySubmitThreadpoolCallback(windows_async_measure_worker,j,NULL)) {
        windows_async_measure_retire_locked(j);ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);return 4;
    }
    *outHandle=handle;ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);return 0;
}
int32_t cjgui_async_composable_multiline_begin(const char *text,uint64_t byteLength,
    double fontSize,uint32_t fontWeight,uint32_t fontFamily,uint32_t contentWidth,uint64_t *outHandle) {
    return windows_async_measure_begin(text,byteLength,fontSize,fontWeight,fontFamily,contentWidth,0,outHandle);
}
int32_t cjgui_async_composable_text_metrics_begin(const char *text,uint64_t byteLength,
    double fontSize,uint32_t fontWeight,uint32_t fontFamily,uint32_t maximumWidth,uint64_t *outHandle) {
    return windows_async_measure_begin(text,byteLength,fontSize,fontWeight,fontFamily,maximumWidth,1,outHandle);
}
int32_t CjguiAsyncMultilineMeasurePoll(uint64_t handle,uint32_t *outHeight,int32_t *outFailure) {
    if (!outHeight||!outFailure) return 7;
    *outHeight=0;*outFailure=0;
    AcquireSRWLockShared(&g_windowsAsyncMeasureLock);
    CjguiWindowsAsyncMeasureJob *j=windows_async_measure_find(handle);
    int32_t status=!j||!j->consumerLive?6:j->textMetrics?7:j->status;
    if (status==3) *outHeight=j->metrics.height;
    if (status==4) *outFailure=j->failure;
    ReleaseSRWLockShared(&g_windowsAsyncMeasureLock);return status;
}
int32_t CjguiAsyncTextMetricsPoll(uint64_t handle,CjguiInternalRendererTextMeasurement *outMetrics,int32_t *outFailure) {
    if (!outMetrics||!outFailure) return 7;
    memset(outMetrics,0,sizeof(*outMetrics));*outFailure=0;
    AcquireSRWLockShared(&g_windowsAsyncMeasureLock);
    CjguiWindowsAsyncMeasureJob *j=windows_async_measure_find(handle);
    int32_t status=!j||!j->consumerLive?6:!j->textMetrics?7:j->status;
    if (status==3) *outMetrics=j->metrics;
    if (status==4) *outFailure=j->failure;
    ReleaseSRWLockShared(&g_windowsAsyncMeasureLock);return status;
}
int32_t CjguiAsyncMultilineMeasureRelease(uint64_t handle,int32_t disposition) {
    if (disposition!=0&&disposition!=1) return 7;
    AcquireSRWLockExclusive(&g_windowsAsyncMeasureLock);
    CjguiWindowsAsyncMeasureJob *j=windows_async_measure_find(handle);
    if (!j||!j->consumerLive) {ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);return 6;}
    if (disposition==0&&(!j->completed||j->status!=3)) {
        ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);return 7;
    }
    j->consumerLive=0;
    if (j->completed) windows_async_measure_retire_locked(j);
    ReleaseSRWLockExclusive(&g_windowsAsyncMeasureLock);return 0;
}

uint64_t cjgui_internal_renderer_data_transfer_event_delivery_ordinal(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return 0u;
    return 0u; // 未接入系统剪贴板/拖放：无待决数据转移事件。
}

int64_t cjgui_internal_renderer_data_transfer_event_source_id(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return -1;
    return -1;
}

const char *cjgui_internal_renderer_data_transfer_event_source_kind(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return "";
    return "";
}

const char *cjgui_internal_renderer_data_transfer_event_source_identity(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return "";
    return "";
}

uint8_t cjgui_internal_renderer_has_unkeyed_application_exit_request(void) {
    // Windows 的退出来自显式窗口关闭，不存在 macOS “无键窗口标准 Quit”语义。
    return 0u;
}

static uint32_t gApplicationExitLifecycleOwners = 0u;

void cjgui_internal_renderer_retain_application_exit_lifecycle_owner(void) {
    if (gApplicationExitLifecycleOwners != UINT32_MAX) ++gApplicationExitLifecycleOwners;
}

void cjgui_internal_renderer_release_application_exit_lifecycle_owner(void) {
    if (gApplicationExitLifecycleOwners > 0u) --gApplicationExitLifecycleOwners;
}

void cjgui_internal_renderer_complete_application_exit_request(void) {
    // 无待决无键退出请求可清；保留符号与 macOS 相同语义。
}

/* 诊断观测：最近一次 pump 调用实际执行的 OS 线程 id。
   供 A/B 线程反例判定“同一 session 是否恒由同一 UI 线程执行”。
   完整 dispatcher 落地后，此值应恒等于泵线程 id；当前实现随调用线程变化。 */
uint32_t cjgui_internal_renderer_debug_last_pump_tid(uint64_t token) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return 0u;
    return (uint32_t)s->lastPumpTid;
}

/* 诊断观测：私有准备图与有界退休的真实计数/字节。只读标量，不改变任何状态，
   供反例判定“取消后是否真实回收、容量不足是否具名保旧”。 */
#define CJGUI_WINDOWS_PREP_DEBUG_ACTIVE 0u
#define CJGUI_WINDOWS_PREP_DEBUG_READY 1u
#define CJGUI_WINDOWS_PREP_DEBUG_NODES 2u
#define CJGUI_WINDOWS_PREP_DEBUG_PREPARED 3u
#define CJGUI_WINDOWS_PREP_DEBUG_STAGED 4u
#define CJGUI_WINDOWS_PREP_DEBUG_LIVE_BYTES 5u
#define CJGUI_WINDOWS_PREP_DEBUG_RETIRING 6u
#define CJGUI_WINDOWS_PREP_DEBUG_RETIRED_NODES 7u
#define CJGUI_WINDOWS_PREP_DEBUG_RETIRED_BYTES 8u
#define CJGUI_WINDOWS_PREP_DEBUG_UNITS 9u
#define CJGUI_WINDOWS_PREP_DEBUG_DEADLINE_HITS 10u
#define CJGUI_WINDOWS_PREP_DEBUG_STALE 11u
#define CJGUI_WINDOWS_PREP_DEBUG_BUDGET_REFUSALS 12u
#define CJGUI_WINDOWS_PREP_DEBUG_CANCELS 13u
#define CJGUI_WINDOWS_PREP_DEBUG_COPIED 14u
#define CJGUI_WINDOWS_PREP_DEBUG_RETIRED_GRAPHS 15u
/* 票身份记账（16 起，只增不改旧编号）：取消把 active 字段归零，之后每一行都只能
   按这张票回答“资源到底什么时候真正释放了”。16..24 是最近一次退休/回收的票事实
   （就地释放分支没有槽位也写这份事实），25 是当前队首退休槽的票，队列为空读 0。 */
#define CJGUI_WINDOWS_PREP_DEBUG_LAST_TICKET 16u
#define CJGUI_WINDOWS_PREP_DEBUG_LAST_CANCEL_NS 17u
#define CJGUI_WINDOWS_PREP_DEBUG_LAST_RETIRED_NS 18u
#define CJGUI_WINDOWS_PREP_DEBUG_LAST_RECLAIM_NS 19u
#define CJGUI_WINDOWS_PREP_DEBUG_LAST_RELEASED_NODES 20u
#define CJGUI_WINDOWS_PREP_DEBUG_LAST_RELEASED_BYTES 21u
#define CJGUI_WINDOWS_PREP_DEBUG_LAST_GRAPH_NODES 22u
#define CJGUI_WINDOWS_PREP_DEBUG_LAST_GRAPH_BYTES 23u
#define CJGUI_WINDOWS_PREP_DEBUG_RETIRE_ACCOUNTING_ERRORS 24u
#define CJGUI_WINDOWS_PREP_DEBUG_RETIRING_HEAD_TICKET 25u
uint64_t cjgui_internal_renderer_debug_preparation_scalar(uint64_t token, uint32_t field) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return 0u;
    switch (field) {
    case CJGUI_WINDOWS_PREP_DEBUG_ACTIVE: return s->preparationActive ? 1u : 0u;
    case CJGUI_WINDOWS_PREP_DEBUG_READY: return s->preparationReady ? 1u : 0u;
    case CJGUI_WINDOWS_PREP_DEBUG_NODES: return (uint64_t)s->preparationNodeCount;
    case CJGUI_WINDOWS_PREP_DEBUG_PREPARED: return (uint64_t)s->preparationPreparedCount;
    case CJGUI_WINDOWS_PREP_DEBUG_STAGED: return (uint64_t)s->preparationStagedCount;
    case CJGUI_WINDOWS_PREP_DEBUG_LIVE_BYTES: return s->preparationLiveBytes;
    case CJGUI_WINDOWS_PREP_DEBUG_RETIRING: return (uint64_t)s->preparationRetiringCount;
    case CJGUI_WINDOWS_PREP_DEBUG_RETIRED_NODES: return s->preparationRetiredNodeCount;
    case CJGUI_WINDOWS_PREP_DEBUG_RETIRED_BYTES: return s->preparationRetiredBytes;
    case CJGUI_WINDOWS_PREP_DEBUG_UNITS: return s->preparationUnitCount;
    case CJGUI_WINDOWS_PREP_DEBUG_DEADLINE_HITS: return s->preparationDeadlineHits;
    case CJGUI_WINDOWS_PREP_DEBUG_STALE: return s->preparationStaleCount;
    case CJGUI_WINDOWS_PREP_DEBUG_BUDGET_REFUSALS: return s->preparationBudgetRefusals;
    case CJGUI_WINDOWS_PREP_DEBUG_CANCELS: return s->preparationCancelCount;
    case CJGUI_WINDOWS_PREP_DEBUG_COPIED: return s->preparationCopiedCount;
    case CJGUI_WINDOWS_PREP_DEBUG_RETIRED_GRAPHS: return s->preparationRetiredGraphCount;
    /* 票身份与真实回收时刻：取消从这里开始 active 票号就是 0，反例不能拿归零后的
       active 字段回答“这张票回收完了没有”，只能读最近一次退休/回收的票与队首槽。 */
    case CJGUI_WINDOWS_PREP_DEBUG_LAST_TICKET: return s->preparationLastTicket;
    case CJGUI_WINDOWS_PREP_DEBUG_LAST_CANCEL_NS: return s->preparationLastCancelNs;
    case CJGUI_WINDOWS_PREP_DEBUG_LAST_RETIRED_NS: return s->preparationLastRetiredNs;
    case CJGUI_WINDOWS_PREP_DEBUG_LAST_RECLAIM_NS: return s->preparationLastReclaimNs;
    case CJGUI_WINDOWS_PREP_DEBUG_LAST_RELEASED_NODES: return s->preparationLastReleasedNodes;
    case CJGUI_WINDOWS_PREP_DEBUG_LAST_RELEASED_BYTES: return s->preparationLastReleasedBytes;
    case CJGUI_WINDOWS_PREP_DEBUG_LAST_GRAPH_NODES: return s->preparationLastGraphNodes;
    case CJGUI_WINDOWS_PREP_DEBUG_LAST_GRAPH_BYTES: return s->preparationLastGraphBytes;
    case CJGUI_WINDOWS_PREP_DEBUG_RETIRE_ACCOUNTING_ERRORS:
        return s->preparationRetireAccountingErrors;
    case CJGUI_WINDOWS_PREP_DEBUG_RETIRING_HEAD_TICKET:
        return s->preparationRetiringCount > 0u ? s->preparationRetiring[0].preparationId : 0u;
    default: return 0u;
    }
}

#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
DWORD cjgui_win_g_testDestroyExecTid = 0u;

DWORD cjgui_windows_test_destroy_exec_tid(void) {
    return cjgui_win_g_testDestroyExecTid;
}

typedef struct CjguiWindowsTestSleepCtx {
    uint64_t token;
    uint32_t sleepMs;
} CjguiWindowsTestSleepCtx;

static CjguiInternalRendererStatus cjgui_windows_test_sleep_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsTestSleepCtx *c = (CjguiWindowsTestSleepCtx *)raw;
    Sleep(c->sleepMs);
    return CJGUI_INTERNAL_RENDERER_OK;
}

uint64_t cjgui_windows_test_sleep_command(uint64_t token, uint32_t sleepMs) {
    CjguiWindowsTestSleepCtx *ctx =
        (CjguiWindowsTestSleepCtx *)calloc(1u, sizeof(CjguiWindowsTestSleepCtx));
    if (!ctx) return 0u;
    ctx->token = token;
    ctx->sleepMs = sleepMs;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "test_sleep",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_test_sleep_proc, ctx,
        cjgui_win_free_ctx, 5000u, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) return cmdId;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT) free(ctx);
    return 0u;
}
#endif

uint32_t cjgui_internal_renderer_debug_source_install_state(uint64_t token,
    uint32_t *outProvisional, uint32_t *outOutcome) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return 0u;
    if (outProvisional) *outProvisional = s->sourceInstallProvisional;
    if (outOutcome) *outOutcome = s->sourceInstallOutcome;
    return s->sourceInstallPending;
}

/* 冻结共同核心新增的 macOS 桥观察符号在 Windows 侧的回答。
 *
 * 这些函数只报告“平台桥事实”，没有行为消费者，也不改变渲染路径。Windows
 * 没有 AppKit 单例访问器与 Metal 着色器库，因此：
 *   - AppKit 访问器/副作用类限制：在 Windows 同样不允许（返回 1）；
 *   - 线程/有界循环约束：Windows 渲染会话同样只由主线程有界泵驱动（返回 1）；
 *   - 仅属 AppKit 生命周期的义务（自动关闭、先销毁后可见、非用户可见）：
 *     在 Windows 不适用（返回 0）；
 *   - 着色器源契约不可用、管线状态创建仍受阻：如实报告（0 / 1）。
 * 不返回任何伪装成功的值。 */
#define CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE 1
#define CJGUI_WINDOWS_BRIDGE_NOT_APPLICABLE 0

int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_accessor_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_no_singleton_accessor_call(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_singleton_creation_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_main_thread_required(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_bounded_run_loop_required(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_auto_close_required(void) {
    return CJGUI_WINDOWS_BRIDGE_NOT_APPLICABLE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_teardown_before_visible_required(void) {
    return CJGUI_WINDOWS_BRIDGE_NOT_APPLICABLE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_non_user_visible_required(void) {
    return CJGUI_WINDOWS_BRIDGE_NOT_APPLICABLE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_application_side_effect_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_activation_policy_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_activation_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_event_loop_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_visible_order_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_drawable_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_render_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
int32_t cjgui_native_bridge_nsapplication_shared_application_accessor_call_containment_backend_ready_truth_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}

/* D3D11 后端没有 Metal 着色器源契约，也没有可用的管线状态创建路径。 */
int32_t cjgui_native_bridge_shader_source_contract_available(void) {
    return CJGUI_WINDOWS_BRIDGE_NOT_APPLICABLE;
}
int32_t cjgui_native_bridge_shader_pipeline_state_creation_still_blocked(void) {
    return CJGUI_WINDOWS_BRIDGE_LIMIT_ACTIVE;
}
