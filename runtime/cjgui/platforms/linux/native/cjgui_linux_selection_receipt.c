// runtime/cjgui/platforms/linux/native/cjgui_linux_selection_receipt.c
//
// Linux 的"已安装选区回执"读回。
//
// 共同层在普通选区安装成功后调用这里，并且之后每次读取回执都再调用一次。这里
// 不保存任何状态：答案只由活动代理此刻的事实和调用方的预期比较得出。安装函数
// 的返回值是请求值的回显，不能证明代理真的持有这份选区；这里的读回才能。
//
// 拒绝顺序固定为：会话 -> 身份与正文 -> owned 绑定 -> 绑定代 -> 场景版本（调用方钉住时）
// -> 键盘焦点（调用方要求时）-> 选区范围。共同层只需区分 OK 与非 OK；细分状态只用于追踪。

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "cjgui_linux_selection_receipt.h"

static int cjgui_linux_selection_receipt_trace(void) {
    static int cached = -1;
    const char *value;
    if (cached < 0) {
        value = getenv("CJGUI_LINUX_PUMP_TRACE");
        cached = value && *value ? 1 : 0;
    }
    return cached;
}

CjguiInternalRendererStatus cjgui_internal_renderer_read_installed_selection(
    uint64_t sessionToken, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind, uint64_t bindingEpoch,
    uint64_t sceneVersion, const char *expectedValue, uint32_t expectedStart16, uint32_t expectedEnd16,
    uint8_t requireFocus, uint64_t *outInstallSequence, uint64_t *outProxyGeneration, uint32_t *outSelectionStart16,
    uint32_t *outSelectionEnd16) {
    CjguiLinuxSelectionInstallView view;
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    const char *refusal = "";
    if (outInstallSequence) *outInstallSequence = 0u;
    if (outProxyGeneration) *outProxyGeneration = 0u;
    if (outSelectionStart16) *outSelectionStart16 = 0u;
    if (outSelectionEnd16) *outSelectionEnd16 = 0u;
    memset(&view, 0, sizeof(view));
    cjgui_linux_session_selection_install_view(sessionToken, &view);
    if (!view.sessionLive) {
        status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        refusal = "session";
    } else if (!view.proxyActive || view.nodeId != nodeId || view.resourceId != resourceId ||
               view.nodeKind != nodeKind || !expectedValue) {
        status = CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
        refusal = "identity";
    } else if (!view.value || strcmp(view.value, expectedValue) != 0) {
        status = CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
        refusal = "body";
    } else if (!view.owned || view.bindingEpoch == 0u || view.bindingEpoch != view.declaredBindingEpoch) {
        status = CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        refusal = "owned_binding";
    } else if (view.bindingEpoch != bindingEpoch) {
        status = CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        refusal = "binding_epoch";
    } else if (sceneVersion != 0u && view.sceneVersion != sceneVersion) {
        status = CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        refusal = "scene";
    } else if (requireFocus && !view.focused) {
        status = CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        refusal = "focus";
    } else if (expectedStart16 > expectedEnd16) {
        status = CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        refusal = "expected_unordered";
    } else if (view.selectionStart16 != expectedStart16 || view.selectionEnd16 != expectedEnd16) {
        status = CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        refusal = "selection";
    } else if (view.installSequence == 0u || view.proxyGeneration == 0u) {
        status = CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        refusal = "never_installed";
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        if (cjgui_linux_selection_receipt_trace()) {
            fprintf(stderr, "CJGUI_LINUX_SELECTION_RECEIPT node=%llu status=%d refusal=%s want=%u:%u have=%u:%u "
                            "epoch=%llu declared=%llu scene=%llu owned=%d focused=%d install=%llu proxy=%llu\n",
                    (unsigned long long)nodeId, (int)status, refusal, expectedStart16, expectedEnd16,
                    view.selectionStart16, view.selectionEnd16, (unsigned long long)view.bindingEpoch,
                    (unsigned long long)view.declaredBindingEpoch, (unsigned long long)view.sceneVersion,
                    view.owned, view.focused, (unsigned long long)view.installSequence,
                    (unsigned long long)view.proxyGeneration);
        }
        return status;
    }
    if (outInstallSequence) *outInstallSequence = view.installSequence;
    if (outProxyGeneration) *outProxyGeneration = view.proxyGeneration;
    if (outSelectionStart16) *outSelectionStart16 = view.selectionStart16;
    if (outSelectionEnd16) *outSelectionEnd16 = view.selectionEnd16;
    return CJGUI_INTERNAL_RENDERER_OK;
}
