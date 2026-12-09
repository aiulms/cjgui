/* cjgui_windows_renderer_pointer_input.c -- Windows 渲染器指针输入单元。
   鼠标手势、滚轮转移、原始消息分发、键盘/焦点/激活路由、
   焦点实现与导出。 */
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

CjguiInternalRendererStatus cjgui_internal_renderer_focus_composable_node(
    uint64_t token, uint64_t nodeId); /* forward, L11205 */
static int windows_focus_move(CjguiWindowsRendererSession *s, int backwards); /* forward, L18108 */
static int windows_activate_focused(CjguiWindowsRendererSession *s, int64_t frozenModifiers); /* forward, L18171 */
static int windows_layer_escape(CjguiWindowsRendererSession *s, WPARAM key, int64_t frozenModifiers); /* forward, L18209 */
static int windows_next_cell_intent(CjguiWindowsRendererSession *s); /* forward, L18264 */
static int windows_enter_activate(CjguiWindowsRendererSession *s, int64_t frozenModifiers); /* forward, L18280 */
static int windows_text_control_char(CjguiWindowsRendererSession *s, WCHAR unit,
    int64_t frozenModifiers, uint32_t repeatCount); /* forward, L18294 */
static int handle_windows_text_character(CjguiWindowsRendererSession *s,
    const WCHAR *text, uint32_t units, int64_t frozenModifiers,
    uint32_t repeatCount); /* forward, L18334 */
static int handle_windows_key_down(CjguiWindowsRendererSession *s, WPARAM key,
    int64_t frozenModifiers); /* forward, L18594 */
CJGUI_WIN_WHITEBOX_LOCAL CjguiInternalRendererStatus cjgui_win_focus_composable_node_impl(
    uint64_t token, uint64_t nodeId); /* forward, L19234 */



void cjgui_win_free_mouse_target(CjguiWindowsRendererSession *s) {
    if (!s) return;
    free(s->mouseFrozenValue);
    s->mouseFrozenValue = NULL;
    memset(&s->mouseFrozenNode, 0, sizeof(s->mouseFrozenNode));
    memset(&s->mouseFrozenGeometry, 0, sizeof(s->mouseFrozenGeometry));
    s->mousePointerSequence = 0u;
    s->mouseNodeId = 0u;
    s->mouseProjectionVersion = 0u;
    s->mouseResourceId = -1;
    s->mouseNodeKind = 0u;
    s->mouseNodeIndex = UINT32_MAX;
    s->mousePressNodeIndex = UINT32_MAX;
    s->mouseLayoutLease = 0u;
    s->mouseCoordinateEpoch = 0u;
    s->mouseAnchor16 = 0u;
    s->mouseLastCaret16 = 0u;
    s->mouseLastX = 0.0;
    s->mouseLastY = 0.0;
    s->mouseCaptureActive = 0u;
    s->mouseSelectionActive = 0u;
    s->selectionGesturePhase=0u;
    s->mousePressActive = 0u;
    s->mousePressCancelled = 0u;
    s->mouseGestureEpoch = 0u;
}

static int windows_freeze_mouse_target(CjguiWindowsRendererSession *s, uint32_t index,
    const CjguiWindowsSceneNode *entry, double x, double y) {
    if (!s || !entry || !entry->hasNode || !entry->hasGeometry ||
        index >= s->acceptedScene.count) return 0;
    const char *value = entry->value ? entry->value : "";
    size_t valueBytes = strlen(value);
    char *copy = (char *)malloc(valueBytes + 1u);
    if (!copy) return 0;
    memcpy(copy, value, valueBytes + 1u);
    cjgui_win_free_mouse_target(s);
    s->mouseFrozenValue = copy;
    s->mouseFrozenNode = entry->node;
    s->mouseFrozenGeometry = entry->geometry;
    s->mouseNodeId = entry->node.nodeId;
    s->mouseResourceId = entry->node.resourceId;
    s->mouseNodeKind = entry->node.nodeKind;
    s->mouseNodeIndex = index;
    s->mousePressNodeIndex = index;
    s->mouseProjectionVersion = s->acceptedScene.version;
    s->mouseLayoutLease = entry->layoutLease;
    s->mouseCoordinateEpoch = s->coordinateEpoch;
    s->mouseLastX = x;
    s->mouseLastY = y;
    return 1;
}

static uint64_t windows_dbl_bits(double v) {
    uint64_t u = 0u;
    memcpy(&u, &v, sizeof(u));
    return u;
}

/* 鼠标目标门控：按冻结身份核对当前 accepted 条目。pressMode 只用于普通
   pressable 按压连续性：排版租约是纯绘制产物（按钮 label 重建即换 lease，
   框架 lease 与 macOS pressedRoutingNode 均不核它），按钮/标题值亦非动作
   身份，故跳过；BOOLEAN 值是开关状态本身，仍核。文字捕获/选择路径保持
   严格（排版/正文即 caret 依据）。首个失配字段码与前后值经 out 参数返回，
   供 UP 诊断一次定位实际失败分支。 */
static int windows_mouse_gate_check(const CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *entry, int pressMode, int ignoreLease,
    uint32_t *outReject, uint64_t *outOld, uint64_t *outNew) {
    uint32_t reject = 1u;
    uint64_t oldV = 0u, newV = 0u;
    int ok = 0;
    if (s && entry && entry->hasNode && entry->hasGeometry && s->mouseFrozenValue) {
        reject = 0u;
        const CjguiInternalRendererComposableNode *cur = &entry->node;
        const CjguiInternalRendererComposableNode *fro = &s->mouseFrozenNode;
        if (cur->nodeId != s->mouseNodeId) { reject = 2u; oldV = s->mouseNodeId; newV = cur->nodeId; }
        else if (cur->resourceId != s->mouseResourceId) { reject = 3u; oldV = (uint64_t)s->mouseResourceId; newV = (uint64_t)cur->resourceId; }
        else if (cur->nodeKind != s->mouseNodeKind) { reject = 4u; oldV = s->mouseNodeKind; newV = cur->nodeKind; }
        else if (cur->isInteractive != fro->isInteractive) { reject = 5u; oldV = fro->isInteractive; newV = cur->isInteractive; }
        else if (cur->isReadOnly != fro->isReadOnly) { reject = 6u; oldV = fro->isReadOnly; newV = cur->isReadOnly; }
        else if (cur->acceptedBindingEpoch != fro->acceptedBindingEpoch) { reject = 7u; oldV = fro->acceptedBindingEpoch; newV = cur->acceptedBindingEpoch; }
        else if (cur->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SPLIT_DIVIDER) {
            /* A split handle may move and change its accepted clip as its own
               drag resizes the panes. Identity/resource/kind/binding were
               checked above; a repaint's moved rectangle or fresh layout
               lease must not cancel this gesture. */
            ok = 1;
        }
        else if (cur->x != fro->x) { reject = 8u; oldV = windows_dbl_bits(fro->x); newV = windows_dbl_bits(cur->x); }
        else if (cur->y != fro->y) { reject = 8u; oldV = windows_dbl_bits(fro->y); newV = windows_dbl_bits(cur->y); }
        else if (cur->width != fro->width) { reject = 8u; oldV = windows_dbl_bits(fro->width); newV = windows_dbl_bits(cur->width); }
        else if (cur->height != fro->height) { reject = 8u; oldV = windows_dbl_bits(fro->height); newV = windows_dbl_bits(cur->height); }
        else if (cur->cornerRadius != fro->cornerRadius) { reject = 9u; oldV = windows_dbl_bits(fro->cornerRadius); newV = windows_dbl_bits(cur->cornerRadius); }
        else if (cur->clipX != fro->clipX) { reject = 10u; oldV = windows_dbl_bits(fro->clipX); newV = windows_dbl_bits(cur->clipX); }
        else if (cur->clipY != fro->clipY) { reject = 10u; oldV = windows_dbl_bits(fro->clipY); newV = windows_dbl_bits(cur->clipY); }
        else if (cur->clipWidth != fro->clipWidth) { reject = 10u; oldV = windows_dbl_bits(fro->clipWidth); newV = windows_dbl_bits(cur->clipWidth); }
        else if (cur->clipHeight != fro->clipHeight) { reject = 10u; oldV = windows_dbl_bits(fro->clipHeight); newV = windows_dbl_bits(cur->clipHeight); }
        else if (cur->clipCornerRadius != fro->clipCornerRadius) { reject = 10u; oldV = windows_dbl_bits(fro->clipCornerRadius); newV = windows_dbl_bits(cur->clipCornerRadius); }
        else if (cur->clipConstraintCount != fro->clipConstraintCount) { reject = 10u; oldV = fro->clipConstraintCount; newV = cur->clipConstraintCount; }
        else if (cur->clip0X != fro->clip0X) { reject = 10u; oldV = windows_dbl_bits(fro->clip0X); newV = windows_dbl_bits(cur->clip0X); }
        else if (cur->clip0Y != fro->clip0Y) { reject = 10u; oldV = windows_dbl_bits(fro->clip0Y); newV = windows_dbl_bits(cur->clip0Y); }
        else if (cur->clip0Width != fro->clip0Width) { reject = 10u; oldV = windows_dbl_bits(fro->clip0Width); newV = windows_dbl_bits(cur->clip0Width); }
        else if (cur->clip0Height != fro->clip0Height) { reject = 10u; oldV = windows_dbl_bits(fro->clip0Height); newV = windows_dbl_bits(cur->clip0Height); }
        else if (cur->clip0CornerRadius != fro->clip0CornerRadius) { reject = 10u; oldV = windows_dbl_bits(fro->clip0CornerRadius); newV = windows_dbl_bits(cur->clip0CornerRadius); }
        else if (cur->clip1X != fro->clip1X) { reject = 10u; oldV = windows_dbl_bits(fro->clip1X); newV = windows_dbl_bits(cur->clip1X); }
        else if (cur->clip1Y != fro->clip1Y) { reject = 10u; oldV = windows_dbl_bits(fro->clip1Y); newV = windows_dbl_bits(cur->clip1Y); }
        else if (cur->clip1Width != fro->clip1Width) { reject = 10u; oldV = windows_dbl_bits(fro->clip1Width); newV = windows_dbl_bits(cur->clip1Width); }
        else if (cur->clip1Height != fro->clip1Height) { reject = 10u; oldV = windows_dbl_bits(fro->clip1Height); newV = windows_dbl_bits(cur->clip1Height); }
        else if (cur->clip1CornerRadius != fro->clip1CornerRadius) { reject = 10u; oldV = windows_dbl_bits(fro->clip1CornerRadius); newV = windows_dbl_bits(cur->clip1CornerRadius); }
        else if (cur->clip2X != fro->clip2X) { reject = 10u; oldV = windows_dbl_bits(fro->clip2X); newV = windows_dbl_bits(cur->clip2X); }
        else if (cur->clip2Y != fro->clip2Y) { reject = 10u; oldV = windows_dbl_bits(fro->clip2Y); newV = windows_dbl_bits(cur->clip2Y); }
        else if (cur->clip2Width != fro->clip2Width) { reject = 10u; oldV = windows_dbl_bits(fro->clip2Width); newV = windows_dbl_bits(cur->clip2Width); }
        else if (cur->clip2Height != fro->clip2Height) { reject = 10u; oldV = windows_dbl_bits(fro->clip2Height); newV = windows_dbl_bits(cur->clip2Height); }
        else if (cur->clip2CornerRadius != fro->clip2CornerRadius) { reject = 10u; oldV = windows_dbl_bits(fro->clip2CornerRadius); newV = windows_dbl_bits(cur->clip2CornerRadius); }
        else if (cur->clip3X != fro->clip3X) { reject = 10u; oldV = windows_dbl_bits(fro->clip3X); newV = windows_dbl_bits(cur->clip3X); }
        else if (cur->clip3Y != fro->clip3Y) { reject = 10u; oldV = windows_dbl_bits(fro->clip3Y); newV = windows_dbl_bits(cur->clip3Y); }
        else if (cur->clip3Width != fro->clip3Width) { reject = 10u; oldV = windows_dbl_bits(fro->clip3Width); newV = windows_dbl_bits(cur->clip3Width); }
        else if (cur->clip3Height != fro->clip3Height) { reject = 10u; oldV = windows_dbl_bits(fro->clip3Height); newV = windows_dbl_bits(cur->clip3Height); }
        else if (cur->clip3CornerRadius != fro->clip3CornerRadius) { reject = 10u; oldV = windows_dbl_bits(fro->clip3CornerRadius); newV = windows_dbl_bits(cur->clip3CornerRadius); }
        else if (!pressMode && !ignoreLease && cur->nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER && entry->layoutLease != s->mouseLayoutLease) { reject = 11u; oldV = s->mouseLayoutLease; newV = entry->layoutLease; }
        /* Slider output is certified by the shared mapping/receipt contract.
           It can change its value while the captured identity and geometry stay. */
        else if (cur->nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER &&
            (!pressMode || cur->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) &&
            strcmp(entry->value ? entry->value : "", s->mouseFrozenValue) != 0) { reject = 12u; oldV = (uint64_t)strlen(s->mouseFrozenValue); newV = (uint64_t)strlen(entry->value ? entry->value : ""); }
        else if (entry->geometry.translateX != s->mouseFrozenGeometry.translateX) { reject = 13u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.translateX); newV = windows_dbl_bits(entry->geometry.translateX); }
        else if (entry->geometry.translateY != s->mouseFrozenGeometry.translateY) { reject = 13u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.translateY); newV = windows_dbl_bits(entry->geometry.translateY); }
        else if (entry->geometry.clip0X != s->mouseFrozenGeometry.clip0X) { reject = 14u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.clip0X); newV = windows_dbl_bits(entry->geometry.clip0X); }
        else if (entry->geometry.clip0Y != s->mouseFrozenGeometry.clip0Y) { reject = 14u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.clip0Y); newV = windows_dbl_bits(entry->geometry.clip0Y); }
        else if (entry->geometry.clip1X != s->mouseFrozenGeometry.clip1X) { reject = 14u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.clip1X); newV = windows_dbl_bits(entry->geometry.clip1X); }
        else if (entry->geometry.clip1Y != s->mouseFrozenGeometry.clip1Y) { reject = 14u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.clip1Y); newV = windows_dbl_bits(entry->geometry.clip1Y); }
        else if (entry->geometry.clip2X != s->mouseFrozenGeometry.clip2X) { reject = 14u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.clip2X); newV = windows_dbl_bits(entry->geometry.clip2X); }
        else if (entry->geometry.clip2Y != s->mouseFrozenGeometry.clip2Y) { reject = 14u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.clip2Y); newV = windows_dbl_bits(entry->geometry.clip2Y); }
        else if (entry->geometry.clip3X != s->mouseFrozenGeometry.clip3X) { reject = 14u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.clip3X); newV = windows_dbl_bits(entry->geometry.clip3X); }
        else if (entry->geometry.clip3Y != s->mouseFrozenGeometry.clip3Y) { reject = 14u; oldV = windows_dbl_bits(s->mouseFrozenGeometry.clip3Y); newV = windows_dbl_bits(entry->geometry.clip3Y); }
        else if (entry->geometry.clipCount != s->mouseFrozenGeometry.clipCount) { reject = 15u; oldV = s->mouseFrozenGeometry.clipCount; newV = entry->geometry.clipCount; }
        else { ok = 1; }
    }
    if (outReject) *outReject = reject;
    if (outOld) *outOld = oldV;
    if (outNew) *outNew = newV;
    return ok;
}

static int windows_mouse_geometry_still_matches(const CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *entry) {
    return windows_mouse_gate_check(s, entry, 0, 0, NULL, NULL, NULL);
}

static int windows_mouse_press_still_matches(const CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *entry,
    uint32_t *outReject, uint64_t *outOld, uint64_t *outNew) {
    return windows_mouse_gate_check(s, entry, 1, 0, outReject, outOld, outNew);
}

static CjguiWindowsSceneNode *windows_current_mouse_target(CjguiWindowsRendererSession *s,
    uint32_t *outIndex, int pressMode, int ignoreLease,
    uint32_t *outReject, uint64_t *outOld, uint64_t *outNew) {
    if (outIndex) *outIndex = UINT32_MAX;
    if (outReject) *outReject = 0u;
    if (outOld) *outOld = 0u;
    if (outNew) *outNew = 0u;
    if (!s || !s->mouseNodeId) {
        if (outReject) *outReject = 17u;
        return NULL;
    }
    if (s->mouseCoordinateEpoch != s->coordinateEpoch) {
        if (outReject) *outReject = 16u;
        if (outOld) *outOld = s->mouseCoordinateEpoch;
        if (outNew) *outNew = s->coordinateEpoch;
        return NULL;
    }
    uint32_t index = UINT32_MAX;
    CjguiWindowsSceneNode *entry = cjgui_win_scene_node_by_id(&s->acceptedScene, s->mouseNodeId);
    if (!entry) {
        if (outReject) *outReject = 17u;
        if (outOld) *outOld = s->mouseNodeId;
        return NULL;
    }
    uint32_t gateReject = 0u;
    uint64_t gateOld = 0u, gateNew = 0u;
    if (!windows_mouse_gate_check(s, entry, pressMode, ignoreLease, &gateReject, &gateOld, &gateNew)) {
        if (outReject) *outReject = gateReject;
        if (outOld) *outOld = gateOld;
        if (outNew) *outNew = gateNew;
        return NULL;
    }
    for (uint32_t i = 0; i < s->acceptedScene.count; ++i)
        if (&s->acceptedScene.nodes[i] == entry) { index = i; break; }
    if (index == UINT32_MAX) {
        if (outReject) *outReject = 17u;
        return NULL;
    }
    s->mouseNodeIndex = index;
    if (outIndex) *outIndex = index;
    return entry;
}

static int windows_text_position_at(CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *entry, double x, double y, uint32_t *outUtf16) {
    if (!s || !entry || !outUtf16) return 0;
    uint64_t meta[8] = {0};
    double rect[4] = {0};
    CjguiInternalRendererStatus status = cjgui_internal_renderer_text_position_v1(
        s->token, entry->node.nodeId, s->acceptedScene.version, 1u, 0, 1u,
        0u, 0u, 0u, x, y, meta, rect);
    if (status != CJGUI_INTERNAL_RENDERER_OK || meta[6] > UINT32_MAX) return 0;
    *outUtf16 = (uint32_t)meta[6];
    return 1;
}

static int windows_focus_and_select_at(CjguiWindowsRendererSession *s, uint32_t index,
    CjguiWindowsSceneNode *entry, double x, double y, uint32_t *outUtf16) {
    if (!s || !entry || !outUtf16 || !cjgui_win_is_text_input_node(entry->node.nodeKind)) return 0;
    uint64_t meta[8] = {0};
    double rect[4] = {0};
    CjguiInternalRendererStatus status = cjgui_internal_renderer_text_position_v1(
        s->token, entry->node.nodeId, s->acceptedScene.version, 1u, 0, 1u,
        0u, 0u, 0u, x, y, meta, rect);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    s->contractMouseDiag[7] = (int64_t)status;
    s->contractMouseDiag[8] = (int64_t)meta[6];
    s->contractMouseDiag[9] = (int64_t)s->eventCount;
#endif
    if (status != CJGUI_INTERNAL_RENDERER_OK || meta[6] > UINT32_MAX) return 0;
    size_t valueBytes = strlen(entry->value ? entry->value : "");
    int room = valueBytes <= UINT32_MAX && cjgui_win_event_room(s, 2u, (uint32_t)valueBytes);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    s->contractMouseDiag[10] = room;
#endif
    if (!room) return 0;
    status = cjgui_internal_renderer_focus_composable_node(s->token, entry->node.nodeId);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    s->contractMouseDiag[11] = (int64_t)status;
    s->contractMouseDiag[12] = s->hwnd && GetFocus() == s->hwnd ? 1 : 0;
#endif
    if (status != CJGUI_INTERNAL_RENDERER_OK) return 0;
    uint32_t caret = (uint32_t)meta[6];
    s->selectionStart16 = s->selectionEnd16 = caret;
    s->plainCaret16 = s->plainAnchor16 = caret;
    s->plainCaretValid = 1u;
    const char *value = s->proxyValueUtf8 ? (const char *)s->proxyValueUtf8 : "";
    int focusPushed = cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS, caret, caret,
        x, y, 0u, value);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    s->contractMouseDiag[13] = focusPushed;
#endif
    if (!focusPushed) return 0;
    int selectionPushed = cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED, caret, caret,
        x, y, 0u, NULL);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    s->contractMouseDiag[14] = selectionPushed;
    s->contractMouseDiag[15] = (int64_t)s->eventCount;
#endif
    cjgui_win_input_trace("focus_push node=%llu kind=%u res=%lld caret=%u focus=%llu hp=%d sp=%d",
        (unsigned long long)entry->node.nodeId, (unsigned)entry->node.nodeKind,
        (long long)entry->node.resourceId, caret, (unsigned long long)s->focusedNodeId,
        focusPushed, selectionPushed);
    if (!selectionPushed) return 0;
    *outUtf16 = caret;
    return 1;
}

void cjgui_win_cancel_mouse_gesture(CjguiWindowsRendererSession *s) {
    if (!s) return;
    if (s->mouseSelectionActive && s->selectionGestureCurrent[15] < 2u)
        s->selectionGestureCurrent[15]=5u;
    uint64_t binding = s->mouseGestureEpoch;
    CjguiWindowsSceneNode frozen;
    memset(&frozen, 0, sizeof(frozen));
    frozen.node = s->mouseFrozenNode;
    frozen.geometry = s->mouseFrozenGeometry;
    frozen.hasNode = s->mouseFrozenNode.nodeId != 0u;
    frozen.hasGeometry = frozen.hasNode;
    if (s->mouseCaptureActive) {
        if (!cjgui_win_push_node_event(s, s->mouseNodeIndex, &frozen,
            s->mouseProjectionVersion, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL,
            0u, 0u, s->mouseLastX, s->mouseLastY, binding, NULL)) return;
    } else if (s->mousePressActive && !s->mousePressCancelled) {
        if (!cjgui_win_push_node_event(s, s->mousePressNodeIndex, &frozen, s->mouseProjectionVersion,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL,
            0u, 0u, s->mouseLastX, s->mouseLastY, binding, NULL)) return;
    }
    cjgui_win_free_mouse_target(s);
    if (s->hwnd && GetCapture() == s->hwnd) ReleaseCapture();
}

static void windows_handle_mouse_down(CjguiWindowsRendererSession *s, LPARAM lParam) {
    if (s) cjgui_win_input_trace("mouse_down pt=%d,%d en=%u node=%llu focus=%p hwnd=%p",
        (int)(SHORT)LOWORD(lParam), (int)(SHORT)HIWORD(lParam), s->ownedTextSessionEnabled,
        (unsigned long long)s->ownedTextSessionNodeId, (void *)GetFocus(), (void *)s->hwnd);
    if (!s || !s->hwnd) return;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    s->contractMouseDiag[1] += 1;
    s->contractMouseDiag[2] = 1;
    s->contractMouseDiag[3] = s->acceptedScene.configured ? 1 : 0;
    s->contractMouseDiag[4] = (int64_t)s->acceptedScene.count;
    s->contractMouseDiag[5] = -1;
    s->contractMouseDiag[6] = 0;
    s->contractMouseDiag[7] = -999;
    s->contractMouseDiag[8] = -1;
    s->contractMouseDiag[9] = (int64_t)s->eventCount;
    s->contractMouseDiag[10] = -1;
    s->contractMouseDiag[11] = -999;
    s->contractMouseDiag[12] = s->hwnd && GetFocus() == s->hwnd ? 1 : 0;
    s->contractMouseDiag[13] = -1;
    s->contractMouseDiag[14] = -1;
    s->contractMouseDiag[15] = (int64_t)s->eventCount;
    s->contractMouseDiag[16] = -1;
    s->contractMouseDiag[17] = (int64_t)s->dpi;
    s->contractMouseDiag[18] = (int64_t)s->coordinateEpoch;
    s->contractMouseDiag[19] = (int64_t)s->acceptedScene.version;
    s->contractMouseCoordinates[0] = (double)GET_X_LPARAM(lParam);
    s->contractMouseCoordinates[1] = (double)GET_Y_LPARAM(lParam);
#endif
    if (s->mouseCaptureActive || s->mouseSelectionActive || s->mousePressActive)
        cjgui_win_cancel_mouse_gesture(s);
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    double x = (double)GET_X_LPARAM(lParam) / scale;
    double y = (double)GET_Y_LPARAM(lParam) / scale;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    s->contractMouseDiag[2] = 2;
    s->contractMouseCoordinates[2] = x;
    s->contractMouseCoordinates[3] = y;
#endif
    uint32_t index = UINT32_MAX;
    CjguiWindowsSceneNode *entry = cjgui_win_node_at_accepted_point(s, x, y, &index);
    cjgui_win_input_trace("hit pt=%.1f,%.1f node=%llu kind=%u res=%lld index=%u focused=%llu fkind=%u fres=%lld",
        x, y, entry ? (unsigned long long)entry->node.nodeId : 0ull,
        entry ? (unsigned)entry->node.nodeKind : 0u,
        entry ? (long long)entry->node.resourceId : -1ll, index,
        (unsigned long long)s->focusedNodeId, (unsigned)s->focusedNodeKind,
        (long long)s->focusedResourceId);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    s->contractMouseDiag[2] = 3;
    s->contractMouseDiag[5] = entry ? (int64_t)index : -1;
    s->contractMouseDiag[6] = entry ? (int64_t)entry->node.nodeId : 0;
#endif
    if (!entry) return;
    /* Generated single-line fields are plain accepted text controls, not the
       window-owned multiline document session. The Cangjie window still owns
       the document text session; the native bridge must not route WM_CHAR into
       that session when the pointer focuses a different plain input. Clicking
       the owned input again reactivates the same bound session. */
    if (s->ownedTextSessionNodeId &&
        (entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
         entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT) &&
        entry->node.nodeId != s->ownedTextSessionNodeId) {
        s->ownedTextSessionEnabled = 0u;
    } else if (s->ownedTextSessionNodeId &&
        entry->node.nodeId == s->ownedTextSessionNodeId) {
        s->ownedTextSessionEnabled = 1u;
    }
    s->dbgSceneDown = s->acceptedScene.version;
    s->dbgDownPushMark = s->dbgPushCount;
    s->dbgUpStage = 1u;
    s->dbgUpReject = 0u;
    s->dbgUpOld = 0u;
    s->dbgUpNew = 0u;
    s->dbgUpFreshHit = 0ull;
    s->dbgUpNode = 0ull;
    s->dbgUpHitIndex = UINT32_MAX;
    s->dbgUpFlags = 0u;
    s->dbgSceneUp = 0u;
    s->dbgUpEntryMark = 0u;
    if (entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER ||
        entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SPLIT_DIVIDER) {
        if (!cjgui_win_event_room(s, 2u, 0u) || s->mouseNextGestureEpoch == UINT64_MAX ||
            !windows_freeze_mouse_target(s, index, entry, x, y)) return;
        s->mouseGestureEpoch = ++s->mouseNextGestureEpoch;
        if (!s->mouseGestureEpoch || !cjgui_win_push_node_event(s, index, entry,
            s->acceptedScene.version, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN,
            0u, 0u, x, y, s->mouseGestureEpoch, NULL)) {
            cjgui_win_free_mouse_target(s);
            return;
        }
        s->pointerTerminalReservedSlots = 1u;
        s->mouseCaptureActive = 1u;
        SetCapture(s->hwnd);
        if (GetCapture() != s->hwnd) cjgui_win_cancel_mouse_gesture(s);
        return;
    }
    if (cjgui_win_is_text_input_node(entry->node.nodeKind)) {
        uint32_t caret = 0u;
        uint32_t requiredSlots = entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ? 4u : 2u;
        uint32_t payloadBytes = (uint32_t)strlen(entry->value ? entry->value : "");
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
        s->contractMouseDiag[2] = 4;
#endif
        int room = cjgui_win_event_room(s, requiredSlots, payloadBytes);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
        s->contractMouseDiag[16] = room;
#endif
        if (!room || !windows_freeze_mouse_target(s, index, entry, x, y)) return;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
        s->contractMouseDiag[2] = 5;
#endif
        if (entry->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
            if (s->selectionGestureNext==UINT64_MAX ||
                s->selectionGestureProductionNext==UINT64_MAX) {cjgui_win_free_mouse_target(s);return;}
            memset(s->selectionGestureCurrent,0,sizeof(s->selectionGestureCurrent));
            s->selectionGestureCurrent[0]=s->sessionGeneration;
            s->selectionGestureCurrent[1]=++s->selectionGestureNext;
            s->selectionGestureCurrent[4]=entry->node.nodeId;
            s->selectionGestureCurrent[5]=(uint64_t)entry->node.resourceId;
            s->selectionGestureCurrent[6]=entry->node.nodeKind;
            s->selectionGestureCurrent[15]=1u;
            s->selectionGestureCurrent[16]=s->acceptedScene.version;
            s->selectionGestureCurrent[17]=entry->layoutLease;
            s->selectionGestureCurrent[18]=s->coordinateEpoch;
            s->selectionGesturePhase=1u;
        }
        if (!windows_focus_and_select_at(s, index, entry, x, y, &caret)) {
            if (s->selectionGesturePhase) s->selectionGestureCurrent[15]=6u;
            cjgui_win_free_mouse_target(s);
            return;
        }
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
        s->contractMouseDiag[2] = 6;
#endif
        s->mouseAnchor16 = caret;
        s->mouseLastCaret16 = caret;
        if (entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
            if (s->mouseNextGestureEpoch == UINT64_MAX) {
                cjgui_win_free_mouse_target(s);
                return;
            }
            s->mouseGestureEpoch = ++s->mouseNextGestureEpoch;
            if (!s->mouseGestureEpoch || !cjgui_win_event_room(s, 2u, 0u) ||
                !cjgui_win_push_node_event(s, index, entry,
                s->acceptedScene.version, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN,
                0u, 0u, x, y, s->mouseGestureEpoch, NULL)) {
                cjgui_win_free_mouse_target(s);
                return;
            }
            s->pointerTerminalReservedSlots = 1u;
            s->mouseCaptureActive = 1u;
        } else {
            s->mouseSelectionActive = 1u;
        }
        SetCapture(s->hwnd);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
        s->contractMouseDiag[2] = 7;
#endif
        if (GetCapture() != s->hwnd) {
            if (s->mouseCaptureActive) cjgui_win_cancel_mouse_gesture(s);
            else {s->selectionGestureCurrent[15]=5u;cjgui_win_free_mouse_target(s);}
        }
        return;
    }
    if (!cjgui_win_is_pressable_node(entry->node.nodeKind)) return;
    if (!cjgui_win_event_room(s, 3u, 0u) || s->mouseNextGestureEpoch == UINT64_MAX ||
        !windows_freeze_mouse_target(s, index, entry, x, y)) return;
    s->mouseGestureEpoch = ++s->mouseNextGestureEpoch;
    // 顺序不变量：按压租约必须在任何可能触发重发布的焦点事件之前入队。
    // 焦点事件会使应用在下一轮重新发布场景并递增版本号；随后到达的按压
    // 事件（携带旧版本号）会被严格版本相等检查拒绝，租约无法建立。先推
    // PRESS_BEGIN（建立租约），再推 FOCUS；租约连续性只看绑定身份，不受
    // 版本推进影响。
    if (!s->mouseGestureEpoch || !cjgui_win_push_node_event(s, index, entry,
        s->acceptedScene.version, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN,
        0u, 0u, x, y, s->mouseGestureEpoch, NULL) ||
        !cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS,
            0u, 0u, x, y, 0u, NULL)) {
        cjgui_win_free_mouse_target(s);
        return;
    }
    s->pointerTerminalReservedSlots = 2u;
    s->mousePressActive = 1u;
    SetCapture(s->hwnd);
    if (GetCapture() != s->hwnd) cjgui_win_cancel_mouse_gesture(s);
}

static void windows_handle_mouse_move(CjguiWindowsRendererSession *s, LPARAM lParam) {
    if (!s || (!s->mouseCaptureActive && !s->mouseSelectionActive && !s->mousePressActive)) return;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    double x = (double)GET_X_LPARAM(lParam) / scale;
    double y = (double)GET_Y_LPARAM(lParam) / scale;
    s->mouseLastX = x; s->mouseLastY = y;
    int pressMode = (!s->mouseCaptureActive && !s->mouseSelectionActive && s->mousePressActive);
    uint32_t index = UINT32_MAX;
    uint32_t moveReject = 0u;
    uint64_t moveOld = 0ull, moveNew = 0ull;
    CjguiWindowsSceneNode *entry = windows_current_mouse_target(s, &index, pressMode, 0,
        &moveReject, &moveOld, &moveNew);
    if (!entry && moveReject == 11u) {
        /* The instance was re-published with the same identity, content and
           geometry but a fresh layout lease -- that is what a selection
           repaint does to a display text node. Cancel here would end the drag
           after the first move, so the gesture continues on the legal new
           geometry (the app keeps its own source anchor and gesture epoch);
           every other field is still checked strictly before this is allowed. */
        uint32_t rest = 0u;
        entry = windows_current_mouse_target(s, &index, pressMode, 1, &rest, &moveOld, &moveNew);
        if (entry) {
            s->mouseLayoutLease = entry->layoutLease;
            s->mouseProjectionVersion = s->acceptedScene.version;
            s->dbgMoveContinued += 1u;
            moveReject = 0u;
        } else {
            moveReject = rest;
        }
    }
    s->dbgMoveStage = entry ? 3u : 2u;
    s->dbgMoveReject = moveReject;
    s->dbgMoveOld = moveOld;
    s->dbgMoveNew = moveNew;
    if (!entry) { s->dbgMoveCancelled += 1u; cjgui_win_cancel_mouse_gesture(s); return; }
    if (s->mouseCaptureActive) {
        if (!cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE,
            0u, 0u, x, y, s->mouseGestureEpoch, NULL)) { s->dbgMoveReject = 20u; cjgui_win_cancel_mouse_gesture(s); }
        else s->dbgMoveUpdates += 1u;
        return;
    }
    if (s->mouseSelectionActive) {
        uint32_t caret = 0u;
        if (!windows_text_position_at(s, entry, x, y, &caret)) { cjgui_win_cancel_mouse_gesture(s); return; }
        s->mouseLastCaret16 = caret;
        s->selectionGesturePhase=2u;
        s->selectionStart16 = s->mouseAnchor16 < caret ? s->mouseAnchor16 : caret;
        s->selectionEnd16 = s->mouseAnchor16 < caret ? caret : s->mouseAnchor16;
        if (!cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED,
            s->selectionStart16, s->selectionEnd16, x, y, 0u, NULL)) cjgui_win_cancel_mouse_gesture(s);
        return;
    }
    uint32_t hitIndex = UINT32_MAX;
    CjguiWindowsSceneNode *hit = cjgui_win_node_at_accepted_point(s, x, y, &hitIndex);
    if (!hit || hit->node.nodeId != s->mouseNodeId || hit->node.resourceId != s->mouseResourceId ||
        hit->node.nodeKind != s->mouseNodeKind) {
        if (!s->mousePressCancelled) {
            s->mousePressCancelled = 1u;
            if (!cjgui_win_push_node_event(s, index, entry, s->mouseProjectionVersion,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL,
                0u, 0u, x, y, s->mouseGestureEpoch, NULL)) cjgui_win_cancel_mouse_gesture(s);
        }
    }
}

static void windows_handle_mouse_up(CjguiWindowsRendererSession *s, LPARAM lParam) {
    if (!s) return;
    s->dbgUpEntryMark = s->dbgPushCount;
    s->dbgSceneUp = s->acceptedScene.version;
    if ((!s->mouseCaptureActive && !s->mouseSelectionActive && !s->mousePressActive)) return;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    double x = (double)GET_X_LPARAM(lParam) / scale;
    double y = (double)GET_Y_LPARAM(lParam) / scale;
    s->mouseLastX = x; s->mouseLastY = y;
    int pressMode = (!s->mouseCaptureActive && !s->mouseSelectionActive && s->mousePressActive);
    uint32_t index = UINT32_MAX;
    uint32_t gateReject = 0u;
    uint64_t gateOld = 0u, gateNew = 0u;
    CjguiWindowsSceneNode *entry = windows_current_mouse_target(s, &index, pressMode, 0,
        &gateReject, &gateOld, &gateNew);
    if (!entry && gateReject == 11u) {
        /* Same repaint continuation as MOVE: the terminal must land on the
           instance the drag is actually on, or releasing the button would
           cancel a selection the held moves already established. */
        uint32_t rest = 0u;
        entry = windows_current_mouse_target(s, &index, pressMode, 1, &rest, &gateOld, &gateNew);
        if (entry) {
            s->mouseLayoutLease = entry->layoutLease;
            s->mouseProjectionVersion = s->acceptedScene.version;
            gateReject = 0u;
        } else {
            gateReject = rest;
        }
    }
    if (!entry) {
        s->dbgUpStage = 2u;
        s->dbgUpReject = gateReject;
        s->dbgUpOld = gateOld;
        s->dbgUpNew = gateNew;
        uint32_t freshIndex = UINT32_MAX;
        CjguiWindowsSceneNode *fresh = cjgui_win_node_at_accepted_point(s, x, y, &freshIndex);
        s->dbgUpFreshHit = fresh ? (uint64_t)fresh->node.nodeId : 0ull;
        s->dbgUpNode = 0ull;
        s->dbgUpHitIndex = UINT32_MAX;
        s->dbgUpFlags = 0u;
        cjgui_win_cancel_mouse_gesture(s);
        return;
    }
    s->dbgUpStage = 3u;
    s->dbgUpReject = 0u;
    s->dbgUpOld = 0u;
    s->dbgUpNew = 0u;
    if (s->mouseCaptureActive) {
        if (!cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END,
            0u, 0u, x, y, s->mouseGestureEpoch, NULL)) {
            cjgui_win_cancel_mouse_gesture(s);
            return;
        }
        cjgui_win_free_mouse_target(s);
        if (GetCapture() == s->hwnd) ReleaseCapture();
        return;
    }
    if (s->mouseSelectionActive) {
        uint32_t caret = 0u;
        if (windows_text_position_at(s, entry, x, y, &caret)) {
            s->mouseLastCaret16=caret;s->selectionGesturePhase=3u;
            s->selectionStart16 = s->mouseAnchor16 < caret ? s->mouseAnchor16 : caret;
            s->selectionEnd16 = s->mouseAnchor16 < caret ? caret : s->mouseAnchor16;
            if (!cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED,
                s->selectionStart16, s->selectionEnd16, x, y, 0u, NULL)) {
                s->selectionGestureCurrent[15]=6u;
            }
        } else {s->selectionGestureCurrent[15]=4u;}
        cjgui_win_free_mouse_target(s);
        if (GetCapture() == s->hwnd) ReleaseCapture();
        return;
    }
    uint32_t hitIndex = UINT32_MAX;
    CjguiWindowsSceneNode *hit = cjgui_win_node_at_accepted_point(s, x, y, &hitIndex);
    int activates = !s->mousePressCancelled && hit && hit->node.nodeId == s->mouseNodeId &&
        hit->node.resourceId == s->mouseResourceId && hit->node.nodeKind == s->mouseNodeKind;
    s->dbgUpNode = hit ? (uint64_t)hit->node.nodeId : 0ull;
    s->dbgUpHitIndex = hitIndex;
    s->dbgUpFlags = (hit ? 1u : 0u) | (activates ? 2u : 0u) | (s->mousePressCancelled ? 4u : 0u);
    s->dbgUpFreshHit = hit ? (uint64_t)hit->node.nodeId : 0ull;
    s->dbgUpStage = 4u;
    uint64_t binding = s->mouseGestureEpoch;
    uint32_t kind = entry->node.nodeKind;
    if (!s->mousePressCancelled && !cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
        activates ? CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_END :
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL,
        0u, 0u, x, y, binding, NULL)) {
        cjgui_win_cancel_mouse_gesture(s);
        return;
    }
    if (activates) {
        uint32_t activationKind = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT
            ? CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED
            : CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE;
        const char *nextValue = NULL;
        if (activationKind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED)
            nextValue = entry->value && strcmp(entry->value, "true") == 0 ? "false" : "true";
        (void)cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
            activationKind, 0u, 0u, x, y, binding, nextValue);
    }
    cjgui_win_free_mouse_target(s);
    if (GetCapture() == s->hwnd) ReleaseCapture();
}

void cjgui_win_cancel_mouse_on_coordinate_change(CjguiWindowsRendererSession *s) {
    if (s && (s->mouseCaptureActive || s->mouseSelectionActive || s->mousePressActive))
        cjgui_win_cancel_mouse_gesture(s);
}

/* UI 线程追加原始输入；wheel 同时冻结来源投影、坐标 epoch 与系统行单位。
   不修改 owner、选择或视口，所有 FIFO 转移仍由驱动消费边界完成。 */
/* Transfer the front wheel using its frozen projection and client coordinate.
   Return 0 if the record must wait, 1 if fully transferred, and 2 when an
   accepted native scroll leaves a remainder in the front record. */

int cjgui_win_transfer_windows_wheel(CjguiWindowsRendererSession *s,
    CjguiWindowsRawRecord *raw) {
    if (!s->acceptedScene.configured || raw->wheelSceneVersion != s->acceptedScene.version ||
        raw->wheelCoordinateEpoch != s->coordinateEpoch) return 1;
    int delta = (int)(SHORT)HIWORD((WPARAM)raw->wParam);
    if (!delta || !raw->wheelLines) return 1;
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    double x = (double)(SHORT)LOWORD((LPARAM)raw->lParam) / scale;
    double y = (double)(SHORT)HIWORD((LPARAM)raw->lParam) / scale;
    for (uint32_t cursor = s->acceptedScene.count; cursor > 0u; --cursor) {
        uint32_t index = cursor - 1u;
        CjguiWindowsSceneNode *entry = &s->acceptedScene.nodes[index];
        if (entry->hasNode && entry->hasGeometry &&
            entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            cjgui_win_entry_contains_point(s, entry, x, y)) {
            /* Do not turn a backed-up wheel burst into a succession of
               synchronous whole-viewport jumps. Keep the remaining notches
               in order for later accepted frames. */
            int limit = raw->wheelLines == WHEEL_PAGESCROLL ? WHEEL_DELTA : 2 * WHEEL_DELTA;
            int step = max(-limit, min(limit, delta));
            double previous = entry->multilineScrollY;
            if (!cjgui_win_scroll_windows_multiline_viewport(s, index, step, raw->wheelLines))
                return 0;
            if (step != delta && entry->multilineScrollY != previous) {
                raw->wParam = MAKEWPARAM(LOWORD(raw->wParam), (SHORT)(delta - step));
                return 2;
            }
            return 1;
        }
        if (!entry->hasNode || !entry->hasGeometry ||
            (entry->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA &&
                !entry->node.wheelScrollable) || !cjgui_win_entry_contains_point(s, entry, x, y)) continue;
        double lines = (double)delta / (double)WHEEL_DELTA *
            (double)(raw->wheelLines == WHEEL_PAGESCROLL ? 1u : raw->wheelLines);
        char payload[128];
        int n = snprintf(payload, sizeof(payload), "cjgui-wheel-v1|0|%.17g|0|0|0", lines);
        if (n <= 0 || n >= (int)sizeof(payload)) return 1;
        uint32_t slots = (s->compositionTerminalReserved ? 1u : 0u) + s->pointerTerminalReservedSlots;
        uint32_t bytes = s->compositionTerminalReserved ? CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY : 0u;
        /* A known full queue is backpressure, not an additional error event
           which would refill every just-freed slot and prevent convergence. */
        if (slots >= CJGUI_WINDOWS_EVENT_CAPACITY ||
            s->eventCount >= CJGUI_WINDOWS_EVENT_CAPACITY - slots ||
            bytes > CJGUI_WINDOWS_EVENT_TEXT_BUDGET ||
            (uint32_t)n > CJGUI_WINDOWS_EVENT_TEXT_BUDGET - bytes ||
            s->eventTextBytes > CJGUI_WINDOWS_EVENT_TEXT_BUDGET - bytes - (uint32_t)n) return 0;
        if (!cjgui_win_push_node_event(s, index, entry, raw->wheelSceneVersion,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL, 0, 0, x, y, 0, payload)) return 0;
        uint32_t slot = (s->eventTail + CJGUI_WINDOWS_EVENT_CAPACITY - 1u) % CJGUI_WINDOWS_EVENT_CAPACITY;
        s->events[slot].modifierFlags = raw->modifiers;
        return 1;
    }
    return 1;
}

void cjgui_win_enqueue_resize_event(CjguiWindowsRendererSession *s, uint32_t width, uint32_t height) {
    double scale = (double)(s->dpi ? s->dpi : 96u) / 96.0;
    CjguiInternalRendererEvent event;
    memset(&event, 0, sizeof(event));
    event.kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_RESIZED;
    event.resourceId = -1;
    event.gesturePointerId = -1;
    event.replacementStart16 = -1;
    event.markedStart16 = -1;
    event.selectionStart = (int32_t)floor((double)width / scale);
    event.selectionEnd = (int32_t)floor((double)height / scale);
    event.projectionVersion = s->sceneVersion;
    (void)cjgui_win_push_event(s, &event);
}

/* 驱动线程：把一条原始输入还原成原 WndProc 分支的完整处理。
   与旧 WndProc 的唯一区别：hwnd 取自会话；WM_DPICHANGED 的窗口重定位已在
   UI 线程同步完成，这里只做 DPI/尺寸逻辑。 */
void cjgui_win_dispatch_raw_message(CjguiWindowsRendererSession *s, uint32_t message,
    uint64_t wParam, int64_t lParam, int64_t frozenModifiers, int64_t imeSlot) {
    if (!s) return;
    HWND hwnd = s->hwnd;
    switch (message) {
        case WM_QUIT: {
            CjguiInternalRendererEvent event;
            memset(&event, 0, sizeof(event));
            event.kind = CJGUI_INTERNAL_RENDERER_EVENT_APPLICATION_EXIT_REQUESTED;
            event.projectionVersion = s->sceneVersion;
            (void)cjgui_win_push_event_payload(s, &event, "quit", 4u);
            break;
        }
        case WM_CLOSE:
            cjgui_win_cancel_mouse_on_coordinate_change(s);
            s->closeRequested = 1;
            cjgui_win_enqueue_window_event(s, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_CLOSE);
            break;
        case WM_SIZE: {
            cjgui_win_cancel_mouse_on_coordinate_change(s);
            uint32_t width = (uint32_t)((uint64_t)lParam & 0xffffu);
            uint32_t height = (uint32_t)(((uint64_t)lParam >> 16) & 0xffffu);
            s->minimized = ((uint32_t)wParam == SIZE_MINIMIZED);
            s->coordinateEpoch = cjgui_win_next_positive_counter(&cjgui_win_g_nextCoordinateEpoch);
            if (width && height && width == s->width && height == s->height) {
                s->pendingResizeWidth = 0u;
                s->pendingResizeHeight = 0u;
                s->pendingResizeNotifyNeeded = 0u;
            }
            CjguiInternalRendererStatus resizeStatus = CJGUI_INTERNAL_RENDERER_OK;
            if (width && height && s->swapChain &&
                (width != s->width || height != s->height || !s->renderTarget)) {
                resizeStatus = cjgui_win_resize_swap_chain(s, width, height);
            }
            cjgui_win_trace_startup_paint(s, "WM_SIZE", s->sceneVersion, width, height, (uint32_t)resizeStatus);
            if (width && height && (!s->swapChain || (width == s->width && height == s->height))) {
                s->pendingResizeNotifyNeeded = 0u;
                cjgui_win_enqueue_resize_event(s, width, height);
            } else if (width && height && s->swapChain) {
                s->pendingResizeNotifyNeeded = 1u;
            }
            break;
        }
        case WM_DPICHANGED: {
            cjgui_win_cancel_mouse_on_coordinate_change(s);
            uint32_t newDpi = (uint32_t)(wParam & 0xffffu);
            if (!newDpi) newDpi = GetDpiForWindow(hwnd);
            if (!newDpi) newDpi = 96u;
            if (newDpi != s->dpi) {
                s->dpi = newDpi;
                ++s->dpiEpoch;
                ++s->resizeVersion;
            }
            s->coordinateEpoch = cjgui_win_next_positive_counter(&cjgui_win_g_nextCoordinateEpoch);
            RECT client;
            if (GetClientRect(hwnd, &client)) {
                uint32_t width = (uint32_t)(client.right - client.left);
                uint32_t height = (uint32_t)(client.bottom - client.top);
                cjgui_win_trace_startup_paint(s, "WM_DPICHANGED", s->sceneVersion, width, height, 0u);
                if (width && height && s->swapChain) (void)cjgui_win_resize_swap_chain(s, width, height);
                if (width && height) {
                    s->pendingResizeNotifyNeeded = 0u;
                    cjgui_win_enqueue_resize_event(s, width, height);
                }
            }
            break;
        }
        case WM_KILLFOCUS:
            cjgui_win_cancel_mouse_on_coordinate_change(s);
            s->pendingHighSurrogate = 0u;
            s->pendingHighSurrogateBindingEpoch = 0u;
            if (s->compositionState == WINDOWS_COMPOSITION_MARKED)
                cjgui_win_end_windows_ime_composition(s);
            break;
        case WM_LBUTTONDOWN:
        case WM_LBUTTONDBLCLK:
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
            s->contractMouseDiag[0] += 1;
#endif
            windows_handle_mouse_down(s, lParam);
            break;
        case WM_MOUSEMOVE:
            windows_handle_mouse_move(s, lParam);
            break;
        case WM_LBUTTONUP:
            windows_handle_mouse_up(s, lParam);
            break;
        case WM_CAPTURECHANGED:
        case WM_CANCELMODE:
            cjgui_win_cancel_mouse_on_coordinate_change(s);
            break;
        case WM_KEYDOWN: {
            cjgui_win_input_trace("key vk=%u lp=%llx mods=%llx en=%u comp=%u:%u field=%llu kind=%u fres=%lld focus=%p hwnd=%p",
                (unsigned)wParam, (unsigned long long)lParam,
                (unsigned long long)frozenModifiers, s->ownedTextSessionEnabled,
                (unsigned)s->compositionState, (unsigned)s->compositionActive,
                (unsigned long long)s->focusedNodeId, (unsigned)s->focusedNodeKind,
                (long long)s->focusedResourceId, (void *)GetFocus(), (void *)hwnd);
            /* Escape aborts an in-flight captured pointer gesture before it
               can be reinterpreted as a layer/window command. The CANCEL event
               and ReleaseCapture go through the existing cancel path so a
               later MOVE/UP cannot keep resizing the binding. */
            if (wParam == VK_ESCAPE &&
                (s->mouseCaptureActive || s->mousePressActive || s->mouseSelectionActive)) {
                cjgui_win_cancel_mouse_gesture(s);
                break;
            }
            /* Tab/Shift+Tab 在系统组合之外走接受场景的焦点遍历；Space 激活
               已聚焦的按钮/开关/页签，文本输入仍落到整值编辑器。 */
            if (wParam == VK_TAB &&
                (frozenModifiers & (0x040000u | 0x080000u | 0x100000u)) == 0 &&
                s->compositionState == WINDOWS_COMPOSITION_IDLE && !s->compositionActive) {
                /* 无修饰 Tab 在展示文本节点上是产品 nextCell；其余（含 Shift+Tab）
                   走窗口焦点遍历。声明 tabInsertsText 的输入由 WM_CHAR 插入。
                   被遍历消费的 Tab 只吞掉它自己的 WM_CHAR 回显，否则 Shift+Tab
                   刚离开的正文还会收到一个字面 Tab。 */
                s->suppressNextTabChar = 0u;
                if ((frozenModifiers & 0x020000u) == 0 && windows_next_cell_intent(s)) {
                    s->suppressNextTabChar = 1u;
                    break;
                }
                if (windows_focus_move(s, (frozenModifiers & 0x020000u) != 0)) {
                    s->suppressNextTabChar = 1u;
                    break;
                }
            }
            if (wParam == VK_RETURN &&
                s->compositionState == WINDOWS_COMPOSITION_IDLE && !s->compositionActive &&
                windows_enter_activate(s, frozenModifiers)) break;
            if (wParam == VK_SPACE &&
                s->compositionState == WINDOWS_COMPOSITION_IDLE && !s->compositionActive &&
                windows_activate_focused(s, frozenModifiers)) break;
            /* 层内焦点上的 Escape 关闭该层（kind 36）；无层时保持原路由。 */
            if (windows_layer_escape(s, (WPARAM)wParam, frozenModifiers)) break;
            /* 光标/选区/Ctrl+A/C/X/V 由手写整值编辑器先行消费；其余按键进入
               同一 kind 34 窗口命令路由，未被消费的 Backspace/Delete 再回退整值删除。 */
            if (cjgui_win_plain_text_key(s, (WPARAM)wParam, frozenModifiers)) break;
            int handled = handle_windows_key_down(s, (WPARAM)wParam, frozenModifiers);
            if (!handled && !s->ownedTextSessionEnabled && !s->compositionActive &&
                s->compositionState == WINDOWS_COMPOSITION_IDLE) {
                if (wParam == VK_BACK) {
                    (void)cjgui_win_plain_text_delete(s, 0);
                } else if (wParam == VK_DELETE) {
                    (void)cjgui_win_plain_text_delete(s, 1);
                }
            }
            break;
        }
        case WM_CHAR: {
            WCHAR unit = (WCHAR)wParam;
            if (unit != L'\t') s->suppressNextTabChar = 0u;
            cjgui_win_input_trace("char en=%u node=%llu res=%lld epoch=%llu field=%llu kind=%u fres=%lld "
                "focus=%p hwnd=%p comp=%u:%u unit=%04x", s->ownedTextSessionEnabled,
                (unsigned long long)s->ownedTextSessionNodeId, (long long)s->ownedTextSessionResourceId,
                (unsigned long long)s->ownedTextSessionBindingEpoch,
                (unsigned long long)s->focusedNodeId, (unsigned)s->focusedNodeKind,
                (long long)s->focusedResourceId, (void *)GetFocus(), (void *)hwnd,
                (unsigned)s->compositionState, (unsigned)s->compositionActive, (unsigned)unit);
            if (s->compositionState != WINDOWS_COMPOSITION_IDLE || s->compositionActive)
                break; // IMM32 RESULTSTR is the single commit source while composing.
            if (windows_text_control_char(s, unit, frozenModifiers,
                (uint32_t)((uint64_t)lParam & 0xffffu))) break;
            if (s->ownedTextSessionEnabled) {
                (void)handle_windows_text_character(s, &unit, 1u, frozenModifiers,
                    (uint32_t)((uint64_t)lParam & 0xffffu));
            } else {
                (void)cjgui_win_plain_text_insert(s, &unit, 1u);
            }
            break;
        }
        case WM_UNICHAR: {
            if (wParam == (uint64_t)UNICODE_NOCHAR) break;
            uint32_t scalar = (uint32_t)wParam;
            WCHAR units[2];
            uint32_t count = 1u;
            if (scalar > 0x10ffffu || (scalar >= 0xd800u && scalar <= 0xdfffu))
                scalar = 0xfffdu;
            if (scalar > 0xffffu) {
                scalar -= 0x10000u;
                units[0] = (WCHAR)(0xd800u + (scalar >> 10));
                units[1] = (WCHAR)(0xdc00u + (scalar & 0x3ffu));
                count = 2u;
            } else {
                units[0] = (WCHAR)scalar;
            }
            if (s->compositionState != WINDOWS_COMPOSITION_IDLE || s->compositionActive)
                break;
            if (s->ownedTextSessionEnabled) {
                (void)handle_windows_text_character(s, units, count, frozenModifiers, 1u);
            } else {
                (void)cjgui_win_plain_text_insert(s, units, count);
            }
            break;
        }
        case WM_IME_STARTCOMPOSITION:
            cjgui_win_input_trace("ime_start en=%u field=%llu kind=%u comp=%u:%u focus=%p hwnd=%p",
                s->ownedTextSessionEnabled, (unsigned long long)s->focusedNodeId,
                (unsigned)s->focusedNodeKind, (unsigned)s->compositionState,
                (unsigned)s->compositionActive, (void *)GetFocus(), (void *)hwnd);
            s->compositionActive = 1;
            break;
        case WM_IME_ENDCOMPOSITION:
            cjgui_win_input_trace("ime_end en=%u field=%llu comp=%u:%u focus=%p hwnd=%p",
                s->ownedTextSessionEnabled, (unsigned long long)s->focusedNodeId,
                (unsigned)s->compositionState, (unsigned)s->compositionActive,
                (void *)GetFocus(), (void *)hwnd);
            s->compositionActive = 0;
            cjgui_win_end_windows_ime_composition(s);
            break;
        case WM_IME_COMPOSITION:
            cjgui_win_input_trace("ime_comp flags=%llx slot=%lld en=%u field=%llu comp=%u:%u",
                (unsigned long long)lParam, (long long)imeSlot, s->ownedTextSessionEnabled,
                (unsigned long long)s->focusedNodeId, (unsigned)s->compositionState,
                (unsigned)s->compositionActive);
            if (s->ownedTextSessionEnabled) {
                (void)cjgui_win_handle_windows_ime_composition(s, (LPARAM)lParam, imeSlot);
            } else {
                (void)cjgui_win_plain_text_composition(s, imeSlot);
            }
            break;
        default:
            break;
    }
}

static CjguiInternalRendererStatus cjgui_windows_focus_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsU64Ctx *c = (CjguiWindowsU64Ctx *)raw;
    return cjgui_win_focus_composable_node_impl(c->token, c->value);
}

CjguiInternalRendererStatus cjgui_internal_renderer_focus_composable_node(
    uint64_t token, uint64_t nodeId) {
    CjguiWindowsU64Ctx *ctx =
        (CjguiWindowsU64Ctx *)calloc(1u, sizeof(CjguiWindowsU64Ctx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->value = nodeId;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "focus_node",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_focus_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static void windows_drop_plain_text_adapter(CjguiWindowsRendererSession *s) {
    if (!s || s->ownedTextSessionEnabled) return;
    if (s->proxyValueUtf8) { free(s->proxyValueUtf8); s->proxyValueUtf8 = NULL; }
    s->focusedNodeId = 0u;
    s->focusedResourceId = -1;
    s->focusedNodeKind = 0u;
    s->plainCaretValid = 0u;
    s->selectionStart16 = 0u;
    s->selectionEnd16 = 0u;
    s->plainCaret16 = 0u;
    s->plainAnchor16 = 0u;
}

static int windows_focus_apply(CjguiWindowsRendererSession *s, uint32_t index,
    CjguiWindowsSceneNode *entry) {
    if (!cjgui_win_event_room(s, 1u, 0u)) return 0;
    uint32_t kind = entry->node.nodeKind;
    if (cjgui_win_focus_is_text_kind(kind)) {
        CjguiInternalRendererStatus status = cjgui_internal_renderer_focus_composable_node(
            s->token, entry->node.nodeId);
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            cjgui_win_input_trace("focus_move text_arm status=%lld node=%llu", (long long)status,
                (unsigned long long)entry->node.nodeId);
            return 0;
        }
        const char *value = s->proxyValueUtf8 ? (const char *)s->proxyValueUtf8 : "";
        int pushed = cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS,
            s->selectionStart16, s->selectionEnd16, 0.0, 0.0, 0u, value);
        cjgui_win_input_trace("focus_move text node=%llu caret=%u pushed=%d",
            (unsigned long long)entry->node.nodeId, s->selectionStart16, pushed);
        return pushed;
    }
    windows_drop_plain_text_adapter(s);
    int pushed = cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS, 0u, 0u, 0.0, 0.0, 0u, NULL);
    cjgui_win_input_trace("focus_move node=%llu kind=%u pushed=%d",
        (unsigned long long)entry->node.nodeId, (unsigned)kind, pushed);
    return pushed;
}

static int windows_focus_move(CjguiWindowsRendererSession *s, int backwards) {
    if (!s || s->acceptedScene.count == 0u) return 0;
    uint32_t count = s->acceptedScene.count;
    int64_t start = -1;
    uint64_t activeScope = 0u;
    uint64_t activeTabGroup = 0u;
    for (uint32_t i = 0; i < count; ++i) {
        CjguiWindowsSceneNode *entry = &s->acceptedScene.nodes[i];
        if (!entry->hasNode || !entry->node.nodeId || entry->node.nodeId != s->focusTraversalNodeId)
            continue;
        start = (int64_t)i;
        activeScope = entry->node.inputScope;
        if (entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE)
            activeTabGroup = entry->node.tabGroupId;
        if (entry->node.tabInsertsText != 0u && !backwards) {
            cjgui_win_input_trace("focus_move tab_inserts_text node=%llu",
                (unsigned long long)entry->node.nodeId);
            return 0;
        }
        break;
    }
    int64_t cursor = start >= 0 ? start + (backwards ? -1 : 1)
        : (backwards ? (int64_t)count - 1 : 0);
    for (uint32_t attempts = 0; attempts < count; ++attempts) {
        if (cursor < 0) cursor = (int64_t)count - 1;
        if (cursor >= (int64_t)count) cursor = 0;
        CjguiWindowsSceneNode *candidate = &s->acceptedScene.nodes[(uint32_t)cursor];
        if (candidate->hasNode) {
            uint32_t kind = candidate->node.nodeKind;
            int tabStop = 1;
            if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE &&
                candidate->node.tabGroupId != 0u) {
                if (candidate->node.tabGroupId == activeTabGroup) {
                    tabStop = 0; // Tab leaves the group even after arrow focus.
                } else {
                    CjguiWindowsSceneNode *first = NULL;
                    CjguiWindowsSceneNode *selected = NULL;
                    for (uint32_t k = 0; k < count; ++k) {
                        CjguiWindowsSceneNode *peer = &s->acceptedScene.nodes[k];
                        if (!peer->hasNode ||
                            peer->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
                            peer->node.tabGroupId != candidate->node.tabGroupId ||
                            peer->node.inputScope != activeScope || peer->node.isInteractive == 0u ||
                            peer->node.width <= 0 || peer->node.height <= 0 ||
                            peer->node.clipWidth <= 0 || peer->node.clipHeight <= 0) continue;
                        if (!first) first = peer;
                        if (peer->node.tabSelected != 0u) selected = peer;
                    }
                    tabStop = candidate == (selected ? selected : first);
                }
            }
            if (tabStop && candidate->node.inputScope == activeScope &&
                candidate->node.isInteractive != 0u && candidate->node.width > 0 &&
                candidate->node.height > 0 && cjgui_win_focus_kind_eligible(kind))
                return windows_focus_apply(s, (uint32_t)cursor, candidate);
        }
        cursor += backwards ? -1 : 1;
    }
    return 0;
}

/* Space on the focused non-text control uses the same ACTIVATE/BOOLEAN event
   a click-up emits; no press lease is invented for a keyboard activation. */
static int windows_activate_focused(CjguiWindowsRendererSession *s, int64_t frozenModifiers) {
    if (!s || (frozenModifiers & (0x020000u | 0x040000u | 0x080000u | 0x100000u)) != 0 ||
        !s->focusTraversalNodeId) return 0;
    uint32_t index = UINT32_MAX;
    CjguiWindowsSceneNode *entry = NULL;
    for (uint32_t i = 0; i < s->acceptedScene.count; ++i) {
        CjguiWindowsSceneNode *candidate = &s->acceptedScene.nodes[i];
        if (candidate->hasNode && candidate->node.nodeId == s->focusTraversalNodeId) {
            entry = candidate;
            index = i;
            break;
        }
    }
    if (!entry || entry->node.isInteractive == 0u || entry->node.isReadOnly != 0u) return 0;
    uint32_t kind = entry->node.nodeKind;
    if (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE) return 0;
    if (!cjgui_win_event_room(s, 1u, 0u)) return 0;
    uint32_t activationKind = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT
        ? CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED
        : CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE;
    const char *nextValue = NULL;
    if (activationKind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED)
        nextValue = entry->value && strcmp(entry->value, "true") == 0 ? "false" : "true";
    int pushed = cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
        activationKind, 0u, 0u, 0.0, 0.0, 0u, nextValue);
    cjgui_win_input_trace("focus_activate node=%llu kind=%u pushed=%d",
        (unsigned long long)entry->node.nodeId, (unsigned)kind, pushed);
    return pushed;
}

/* Escape closes the layer that owns the focus, using the same DISMISS_LAYER
   wire the macOS bridge emits (kind 36, text "escape"). Cangjie projects a
   layer's id onto its nodes' inputScope, so a non-zero scope means this focus
   belongs to a modal/menu layer; an ordinary focus keeps the previous command
   and navigation routes. A marked composition belongs to the input method and
   is never dismissed here. Modifier chords are not bare Escape. */
static int windows_layer_escape(CjguiWindowsRendererSession *s, WPARAM key, int64_t frozenModifiers) {
    if (!s || key != VK_ESCAPE) return 0;
    if (s->compositionState != WINDOWS_COMPOSITION_IDLE || s->compositionActive) return 0;
    if ((frozenModifiers & (0x020000u | 0x040000u | 0x080000u | 0x100000u)) != 0) return 0;
    uint64_t targetId = s->focusedNodeId ? s->focusedNodeId : s->focusTraversalNodeId;
    if (!targetId) return 0;
    uint32_t index = UINT32_MAX;
    CjguiWindowsSceneNode *entry = NULL;
    for (uint32_t i = 0; i < s->acceptedScene.count; ++i) {
        CjguiWindowsSceneNode *candidate = &s->acceptedScene.nodes[i];
        if (candidate->hasNode && candidate->node.nodeId == targetId) {
            entry = candidate;
            index = i;
            break;
        }
    }
    if (!entry || entry->node.inputScope == 0u) return 0;
    if (!cjgui_win_event_room(s, 1u, 6u)) return 0;
    int pushed = cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER,
        0u, 0u, 0.0, 0.0, 0u, "escape");
    cjgui_win_input_trace("layer_escape node=%llu scope=%llu pushed=%d",
        (unsigned long long)entry->node.nodeId, (unsigned long long)entry->node.inputScope, pushed);
    return pushed;
}

/* 接受场景中当前焦点节点；outIndex 返回其记录下标。focusedNodeId 是原生焦点，
   focusTraversalNodeId 是最近一次 FOCUS 目标，二者都只来自接受场景。 */

/* 可交互的展示文本节点把 Tab 当作产品自己的意图（如表格单元），沿用 macOS
   的 nextCell NAVIGATE wire；普通文本输入/按钮仍走焦点遍历。 */
static int windows_next_cell_intent(CjguiWindowsRendererSession *s) {
    uint32_t index = UINT32_MAX;
    if (!cjgui_win_focus_scene_entry_index(s, &index)) return 0;
    CjguiWindowsSceneNode *entry = &s->acceptedScene.nodes[index];
    if (entry->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        entry->node.isInteractive == 0u || entry->node.isReadOnly != 0u) return 0;
    if (!cjgui_win_event_room(s, 1u, 9u)) return 0;
    int pushed = cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE, 0u, 0u, 0.0, 0.0, 0u, "nextCell");
    cjgui_win_input_trace("focus_next_cell node=%llu pushed=%d",
        (unsigned long long)entry->node.nodeId, pushed);
    return pushed;
}

/* 非文本焦点上的 Enter 与 Space 同一激活 wire（macOS Return 相同）；文本
   编辑器保留自己的命令/换行路线，不在这里激活按钮。 */
static int windows_enter_activate(CjguiWindowsRendererSession *s, int64_t frozenModifiers) {
    if (!s || (frozenModifiers & (0x020000u | 0x040000u | 0x080000u | 0x100000u)) != 0) return 0;
    uint32_t index = UINT32_MAX;
    if (!cjgui_win_focus_scene_entry_index(s, &index)) return 0;
    uint32_t kind = s->acceptedScene.nodes[index].node.nodeKind;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return 0;
    return windows_activate_focused(s, frozenModifiers);
}

/* Tab/CR/LF 只在编辑器确实声明时成为正文：Tab 仅限 tabInsertsText 的多行输入，
   换行仅限多行输入；其余控制字符（含 Ctrl+A/C/X/V 的 WM_CHAR 回显）在此丢弃。
   返回 1 表示该字符已裁决，不再进入 owned/整值正文路径。 */
static int windows_text_control_char(CjguiWindowsRendererSession *s, WCHAR unit,
    int64_t frozenModifiers, uint32_t repeatCount) {
    if (!s || (unit != L'\t' && unit != L'\r' && unit != L'\n')) return 0;
    if (unit == L'\t') {
        if (s->suppressNextTabChar) {
            s->suppressNextTabChar = 0u;
            cjgui_win_input_trace("char_tab suppressed traversal=1");
            return 1;
        }
        if (!cjgui_win_focus_tab_inserts(s)) return 1;
        if (s->ownedTextSessionEnabled) {
            (void)cjgui_win_queue_owned_range_replace(s, "\t", 1u, frozenModifiers, repeatCount);
        } else {
            WCHAR tab = L'\t';
            (void)cjgui_win_plain_text_insert(s, &tab, 1u);
        }
        cjgui_win_input_trace("char_tab inserted owned=%u", s->ownedTextSessionEnabled);
        return 1;
    }
    uint32_t index = UINT32_MAX;
    int multiline = 0;
    if (cjgui_win_focus_scene_entry_index(s, &index)) {
        CjguiWindowsSceneNode *entry = &s->acceptedScene.nodes[index];
        multiline = entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            entry->node.isReadOnly == 0u;
    }
    if (!multiline) {
        cjgui_win_input_trace("char_drop break unit=%u", (unsigned)unit);
        return 1;
    }
    if (s->ownedTextSessionEnabled) {
        (void)cjgui_win_queue_owned_range_replace(s, "\n", 1u, frozenModifiers, repeatCount);
    } else {
        WCHAR nl = L'\n';
        (void)cjgui_win_plain_text_insert(s, &nl, 1u);
    }
    cjgui_win_input_trace("char_break inserted owned=%u", s->ownedTextSessionEnabled);
    return 1;
}

static int handle_windows_text_character(CjguiWindowsRendererSession *s,
    const WCHAR *text, uint32_t units, int64_t frozenModifiers,
    uint32_t repeatCount) {
    if (!s || !text || units == 0u || units > 2u || !s->ownedTextSessionEnabled) {
        cjgui_win_input_trace("hwtc_drop text=%p units=%u en=%u", (const void *)text, units,
            s ? s->ownedTextSessionEnabled : 0u);
        return 0;
    }
    WCHAR combined[2];
    uint32_t count = units;
    if (units == 1u && text[0] >= 0xd800u && text[0] <= 0xdbffu) {
        if (s->pendingHighSurrogate &&
            s->pendingHighSurrogateBindingEpoch == s->ownedTextSessionBindingEpoch) {
            WCHAR replacement = 0xfffdu;
            s->pendingHighSurrogate = 0u;
            s->pendingHighSurrogateBindingEpoch = 0u;
            if (!handle_windows_text_character(s, &replacement, 1u, frozenModifiers,
                repeatCount))
                return 0;
        }
        s->pendingHighSurrogate = text[0];
        s->pendingHighSurrogateBindingEpoch = s->ownedTextSessionBindingEpoch;
        return 1;
    }
    if (units == 1u && text[0] >= 0xdc00u && text[0] <= 0xdfffu) {
        if (s->pendingHighSurrogate &&
            s->pendingHighSurrogateBindingEpoch == s->ownedTextSessionBindingEpoch) {
            combined[0] = s->pendingHighSurrogate;
            combined[1] = text[0];
            count = 2u;
        } else {
            combined[0] = 0xfffdu;
            count = 1u;
        }
        s->pendingHighSurrogate = 0u;
        s->pendingHighSurrogateBindingEpoch = 0u;
        text = combined;
    } else if (units == 1u && s->pendingHighSurrogate) {
        WCHAR replacement = 0xfffdu;
        s->pendingHighSurrogate = 0u;
        s->pendingHighSurrogateBindingEpoch = 0u;
        if (!handle_windows_text_character(s, &replacement, 1u, frozenModifiers,
            repeatCount))
            return 0;
    }
    if (count == 1u && text[0] < 0x20u && text[0] != L'\r' && text[0] != L'\t')
        return 1;
    if (count == 1u && text[0] == L'\t') return 1;
    WCHAR normalized[2] = {text[0], count > 1u ? text[1] : 0u};
    if (count == 1u && normalized[0] == L'\r') normalized[0] = L'\n';
    int bytes = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, normalized,
        (int)count, NULL, 0, NULL, NULL);
    if (bytes <= 0 || bytes > 8) return 1;
    char utf8[9];
    if (WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, normalized,
        (int)count, utf8, bytes, NULL, NULL) != bytes) return 1;
    /* 终止符：下游 windows_utf16_length / 调试输出按 NUL 结尾读取。 */
    utf8[bytes] = '\0';
    (void)handle_windows_text_character;
    return cjgui_win_queue_owned_range_replace(s, utf8, (uint32_t)bytes, frozenModifiers,
        repeatCount);
}

/* 选区基准与 queue_owned_range_replace 一致：range 链体优先，其次是尚未
   ack 的本地输入值，最后是已受理场景里的 owner 正文。 */
static const char *owned_text_current_base(CjguiWindowsRendererSession *s) {
    if (s->rangeArmed && s->rangeChainBody &&
        s->rangeNodeId == s->ownedTextSessionNodeId &&
        s->rangeResourceId == s->ownedTextSessionResourceId &&
        s->rangeBindingEpoch == s->ownedTextSessionBindingEpoch) {
        return s->rangeChainBody;
    }
    if (s->pendingOwnedInputEventCount &&
        s->pendingOwnedInputBindingEpoch == s->ownedTextSessionBindingEpoch &&
        s->pendingOwnedInputNodeId == s->ownedTextSessionNodeId &&
        s->pendingOwnedInputResourceId == s->ownedTextSessionResourceId &&
        s->pendingOwnedInputValue) {
        return s->pendingOwnedInputValue;
    }
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, s->ownedTextSessionNodeId);
    if (node && node->node.resourceId == s->ownedTextSessionResourceId &&
        node->node.nodeKind == s->ownedTextSessionNodeKind)
        return node->value ? node->value : "";
    return NULL;
}

static int windows_handle_text_clipboard_key(CjguiWindowsRendererSession *s, WPARAM key,
    int64_t frozenModifiers) {
    const char *base = owned_text_current_base(s);
    if (!base) return 0;
    uint32_t baseLength16 = 0u;
    if (!cjgui_win_utf16_length(base, &baseLength16)) return 0;
    if (s->selectionEnd16 < s->selectionStart16 || s->selectionEnd16 > baseLength16) return 0;
    uint64_t startByte = 0u, endByte = 0u;
    uint64_t baseBytes = strlen(base);
    if (!cjgui_win_utf8_offset_for_utf16(base, s->selectionStart16, &startByte) ||
        !cjgui_win_utf8_offset_for_utf16(base, s->selectionEnd16, &endByte) ||
        startByte > endByte || endByte > baseBytes) return 0;
    if (key == 'V') {
        uint32_t pasteLength = 0u;
        char *paste = cjgui_win_clipboard_read_utf8(s->hwnd, &pasteLength);
        int consumed = 1;
        if (paste && pasteLength > 0u)
            consumed = cjgui_win_queue_owned_range_replace(s, paste, pasteLength,
                frozenModifiers, 1u) ? 1 : 0;
        free(paste);
        return consumed;
    }
    if (endByte <= startByte) return 0; /* 无选区：交回既有窗口快捷键路由 */
    if (!cjgui_win_clipboard_write_utf8(s->hwnd, base + startByte, (uint32_t)(endByte - startByte)))
        return 0;
    if (key == 'C') return 1;
    return cjgui_win_queue_owned_range_replace(s, "", 0u, frozenModifiers, 1u) ? 1 : 0;
}

int64_t cjgui_win_keyboard_modifiers(void) {
    /* 在 UI WndProc 冻结本消息的队列状态。连续 SendInput 可在处理 Home/Left
       前就释放 Ctrl/Shift；Async 此时只见最后物理状态，会篡改旧消息的意图。
       GetKeyState 随本线程取出键盘消息推进，消费 raw 时不再读取键盘。 */
    int64_t flags = 0;
    if (GetKeyState(VK_SHIFT) < 0) flags |= 0x020000;
    if (GetKeyState(VK_CONTROL) < 0) flags |= 0x040000;
    if (GetKeyState(VK_MENU) < 0) flags |= 0x080000;
    if (GetKeyState(VK_LWIN) < 0 || GetKeyState(VK_RWIN) < 0) flags |= 0x100000;
    return flags;
}

/* Window-level normalized command while no text session owns the keyboard.
   The wire is the one the macOS bridge already emits for Escape/Enter/arrows
   and Command chords; Cangjie still resolves the declaration, availability,
   target and focus scope from the accepted scene, so an undeclared or
   unavailable chord stays a no-op instead of becoming a native action. */
static int enqueue_windows_window_command(CjguiWindowsRendererSession *s, const char *command,
    int64_t frozenModifiers) {
    if (!s || !command || GetFocus() != s->hwnd) return 0;
    /* UINT64_MAX is the native "no focus" sentinel. The shared layer resolves
       every event node id as a signed value, so the sentinel must not cross the
       wire: a window command carries only its normalized text, and 0 is the
       value the shared contract already uses for an absent node. */
    uint64_t targetNodeId = s->focusedNodeId == UINT64_MAX ? 0u : s->focusedNodeId;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, targetNodeId);
    CjguiInternalRendererEvent event;
    memset(&event, 0, sizeof(event));
    event.kind = 34u;
    event.nodeId = targetNodeId;
    event.projectionVersion = s->sceneVersion;
    if (node) {
        event.resourceId = node->node.resourceId;
        event.nodeKind = node->node.nodeKind;
    }
    event.modifierFlags = frozenModifiers;
    return cjgui_win_push_event_payload(s, &event, command, (uint32_t)strlen(command));
}

/* The installed source range already has an ordered speculative caret. Use
   it for an ordinary Backspace rather than starting a navigation/install
   round trip for each deletion. At the slice boundary the owner still decides. */
static int windows_delete_installed_range_backward(CjguiWindowsRendererSession *s) {
    if (!s->rangeArmed || s->rangeClosed || s->sourceInstallPending || s->navBarrierArmed ||
        s->ownedTextSessionNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        s->rangeNodeId != s->ownedTextSessionNodeId ||
        s->rangeBindingEpoch != s->ownedTextSessionBindingEpoch ||
        !s->rangeChainBody || s->rangeClaimTail - s->rangeClaimHead >= CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY)
        return 0;
    uint32_t prior = s->selectionStart16;
    uint32_t end = s->selectionEnd16;
    if (prior == end) {
        uint64_t byte = 0u;
        if (!prior || !cjgui_win_utf8_offset_for_utf16(s->rangeChainBody, prior, &byte) || !byte)
            return 0;
        uint64_t clusterStart = 0u, clusterEnd = 0u;
        CjguiInternalRendererStatus status = cjgui_internal_renderer_grapheme_cluster_range(
            s->rangeChainBody, s->rangeChainBodyLength, byte - 1u, &clusterStart, &clusterEnd);
        if (status != CJGUI_INTERNAL_RENDERER_OK || clusterEnd != byte || clusterStart >= byte)
            return 0;
        uint32_t start = 0u;
        if (!cjgui_win_utf8_offset_to_utf16(s->rangeChainBody,
            s->rangeChainBodyLength, clusterStart, &start) || start >= prior) return 0;
        s->selectionStart16 = start;
    }
    uint32_t before = s->rangeClaimTail;
    (void)cjgui_win_queue_owned_range_replace(s, "", 0u, 0, 1u);
    if (s->rangeClaimTail != before) return 1;
    s->selectionStart16 = prior;
    s->selectionEnd16 = end;
    return 0;
}

/* Page keys scroll the focused owned multiline viewport. Ctrl+Home can
   reveal an already accepted document-origin caret without reinstalling it. */
static int windows_scroll_focused_page(CjguiWindowsRendererSession *s, WPARAM key) {
    if (s->sourceInstallPending || s->navBarrierArmed ||
        s->focusedNodeId != s->ownedTextSessionNodeId ||
        s->focusedResourceId != s->ownedTextSessionResourceId ||
        s->focusedNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        return 0;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, s->focusedNodeId);
    if (!node || !node->hasGeometry || !node->node.isInteractive || node->node.isReadOnly ||
        node->node.nodeKind != s->focusedNodeKind || node->node.resourceId != s->focusedResourceId)
        return 0;
    uint32_t index = (uint32_t)(node - s->acceptedScene.nodes);
    if (key == VK_HOME) {
        if (s->rangeGeneration != s->sessionGeneration || !s->ownedTextSessionBindingEpoch ||
            node->node.acceptedBindingEpoch != s->ownedTextSessionBindingEpoch ||
            !node->value || !s->rangeChainBody || strcmp(node->value, s->rangeChainBody) != 0)
            return 0;
        if (cjgui_win_replace_windows_multiline_viewport(s, index, 0.0) != CJGUI_INTERNAL_RENDERER_OK)
            return 0;
    } else {
        int delta = key == VK_NEXT ? -WHEEL_DELTA : WHEEL_DELTA;
        if (!cjgui_win_scroll_windows_multiline_viewport(s, index, delta, WHEEL_PAGESCROLL))
            return 0;
    }
    if (s->multilineViewportEpochPending) {
        s->coordinateEpoch = cjgui_win_next_positive_counter(&cjgui_win_g_nextCoordinateEpoch);
        s->multilineViewportEpochPending = 0u;
        cjgui_win_cancel_mouse_on_coordinate_change(s);
    }
    return 1;
}

static int handle_windows_key_down(CjguiWindowsRendererSession *s, WPARAM key,
    int64_t frozenModifiers) {
    if (!s || GetFocus() != s->hwnd) return 0;
    if (!s->ownedTextSessionEnabled) {
        /* 系统组合进行中，按键属于 IME（候选上下移、Esc 取消），不是窗口命令。 */
        if (s->compositionState != WINDOWS_COMPOSITION_IDLE || s->compositionActive) {
            if (key == VK_ESCAPE) {
                HIMC context = ImmGetContext(s->hwnd);
                if (context) {
                    (void)ImmNotifyIME(context, NI_COMPOSITIONSTR, CPS_CANCEL, 0u);
                    ImmReleaseContext(s->hwnd, context);
                }
                return 1;
            }
            return 0;
        }
        char shortcut[40];
        const char *windowCommand = NULL;
        if ((frozenModifiers & 0x040000) != 0 &&
            (frozenModifiers & (0x080000 | 0x100000)) == 0 && key >= 'A' && key <= 'Z') {
            snprintf(shortcut, sizeof(shortcut), "shortcut:%scommand+%c",
                (frozenModifiers & 0x020000) != 0 ? "shift+" : "", (char)(key - 'A' + 'a'));
            windowCommand = shortcut;
        } else if ((frozenModifiers & (0x020000 | 0x040000 | 0x080000 | 0x100000)) == 0) {
            switch (key) {
                case VK_ESCAPE: windowCommand = "shortcut:escape"; break;
                case VK_RETURN: windowCommand = "shortcut:enter"; break;
                case VK_UP: windowCommand = "shortcut:up"; break;
                case VK_DOWN: windowCommand = "shortcut:down"; break;
                default: break;
            }
        }
        return windowCommand ? enqueue_windows_window_command(s, windowCommand, frozenModifiers) : 0;
    }
    if (s->compositionState != WINDOWS_COMPOSITION_IDLE || s->compositionActive) {
        if (key == VK_ESCAPE) {
            cjgui_win_end_windows_ime_composition(s);
            return 1;
        }
        return 0;
    }
    if ((frozenModifiers & 0x040000) != 0 &&
        (frozenModifiers & (0x080000 | 0x100000 | 0x020000)) == 0 &&
        (key == 'C' || key == 'X' || key == 'V')) {
        if (windows_handle_text_clipboard_key(s, key, frozenModifiers)) return 1;
    }
    if ((frozenModifiers & 0x040000) != 0 &&
        (frozenModifiers & (0x080000 | 0x100000)) == 0 && key >= 'A' && key <= 'Z') {
        /* Ctrl is the Windows primary modifier. AltGr and Windows-key chords
           are distinct input, and cannot accidentally invoke this route. */
        char shortcut[40];
        snprintf(shortcut, sizeof(shortcut), "shortcut:%scommand+%c",
            (frozenModifiers & 0x020000) != 0 ? "shift+" : "", (char)(key - 'A' + 'a'));
        return cjgui_win_enqueue_windows_navigation(s, shortcut, frozenModifiers);
    }
    if (frozenModifiers == 0 && (key == VK_NEXT || key == VK_PRIOR))
        return windows_scroll_focused_page(s, key);
    if (key == VK_HOME && frozenModifiers == 0x040000 && s->rangeArmed && !s->rangeClosed &&
        s->rangeBindingEpoch == s->ownedTextSessionBindingEpoch &&
        s->rangeNodeId == s->ownedTextSessionNodeId && s->rangeResourceId == s->ownedTextSessionResourceId &&
        s->rangeAcceptedVersion > 0 && s->rangeSourceStart == 0u &&
        s->rangeAcceptedSeq == s->rangePrevSeq && !s->pendingOwnedInputEventCount &&
        s->selectionStart16 == 0u && s->selectionEnd16 == 0u &&
        windows_scroll_focused_page(s, key))
        return 1;
    if (key == VK_BACK && frozenModifiers == 0 && windows_delete_installed_range_backward(s)) return 1;
    const char *intent = NULL;
    switch (key) {
        case VK_BACK: intent = "deleteBackward"; break;
        case VK_DELETE: intent = "deleteForward"; break;
        case VK_LEFT: intent = "left"; break;
        case VK_RIGHT: intent = "right"; break;
        case VK_UP: intent = "up"; break;
        case VK_DOWN: intent = "down"; break;
        case VK_HOME: intent = "home"; break;
        case VK_END: intent = "end"; break;
        case VK_ESCAPE: intent = "escape"; break;
        default: break;
    }
    if (!intent) return 0;
    return cjgui_win_enqueue_windows_navigation(s, intent, frozenModifiers);
}

CJGUI_WIN_WHITEBOX_LOCAL CjguiInternalRendererStatus cjgui_win_focus_composable_node_impl(
    uint64_t token, uint64_t nodeId) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    if (!node) return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    /* The shared window re-arms focus after a layer closes; keep traversal there. */
    s->focusTraversalNodeId = nodeId;
    if (node->node.isReadOnly || !node->node.isInteractive)
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    /* 共享层经同一入口安装层的 initialFocus 并恢复层锚点。文本编辑器与
       可交互展示 TEXT 拥有原生适配器；其余 tab-stop 与 Tab 路径一致，
       只安装遍历焦点，这样 initialFocus 是按钮的对话框也能获得真实焦点，
       Esc 才能看到该层的 inputScope。 */
    if (!cjgui_win_focus_is_direct_text_kind(node->node.nodeKind)) {
        if (!cjgui_win_focus_kind_eligible(node->node.nodeKind))
            return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        windows_drop_plain_text_adapter(s);
        s->focusTraversalNodeId = nodeId;
        SetFocus(s->hwnd);
        cjgui_win_input_trace("focus_install node=%llu kind=%u focused=%d",
            (unsigned long long)nodeId, (unsigned)node->node.nodeKind,
            GetFocus() == s->hwnd ? 1 : 0);
        return GetFocus() == s->hwnd ? CJGUI_INTERNAL_RENDERER_OK :
            CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CjguiInternalRendererStatus copyStatus = CJGUI_INTERNAL_RENDERER_OK;
    uint8_t *next = (uint8_t *)cjgui_win_copy_valid_utf8(node->value ? node->value : "",
        CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, NULL, &copyStatus);
    if (!next) return copyStatus;
    uint32_t length16 = 0u;
    if (!cjgui_win_utf16_length((const char *)next, &length16)) { free(next); return CJGUI_INTERNAL_RENDERER_INVALID_UTF8; }
    /* Registering an already-focused adapter is not a new caret intent.
       A native pointer has selected its real position before the owner arms
       and confirms the range. Preserve only this exact node/resource/kind,
       body and valid range; another owner or changed body starts afresh. */
    if (s->focusedNodeId == nodeId && s->focusedResourceId == node->node.resourceId &&
        s->focusedNodeKind == node->node.nodeKind && s->proxyValueUtf8 &&
        strcmp((const char *)s->proxyValueUtf8, (const char *)next) == 0 &&
        s->selectionStart16 <= s->selectionEnd16 && s->selectionEnd16 <= length16) {
        free(next);
        SetFocus(s->hwnd);
        return GetFocus() == s->hwnd ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    free(s->proxyValueUtf8);
    s->proxyValueUtf8 = next;
    s->plainPendingHighSurrogate = 0u;
    s->focusedNodeId = nodeId;
    s->focusedResourceId = node->node.resourceId;
    s->focusedNodeKind = node->node.nodeKind;
    s->selectionStart16 = s->selectionEnd16 = length16;
    s->plainCaret16 = s->plainAnchor16 = length16;
    s->plainCaretValid = 1u;
    SetFocus(s->hwnd);
    return GetFocus() == s->hwnd ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}
