// runtime/cjgui/platforms/linux/native/cjgui_linux_selection_receipt.h
//
// 会话层与"已安装选区回执"之间的唯一共享面。
//
// macOS 的已安装选区回执来自跨选择 transfer 的原生 verify。Linux 本阶段没有
// transfer：普通选区安装（restore_composable_selection）同步写入代理，返回值是
// 写入值的回显，不是独立读回。本模块把"活动代理此刻实际持有的一份选区"读回成
// 可核对的回执：节点身份、正文、绑定声明、场景版本、键盘焦点和选区范围全部与
// 调用方的预期一致时才回答 OK，并给出这次安装的原生序号。
//
// 本模块只通过下面的只读访问器取得事实，不触碰会话内部结构。

#ifndef CJGUI_LINUX_SELECTION_RECEIPT_H
#define CJGUI_LINUX_SELECTION_RECEIPT_H

#include <stdint.h>

#include "cjgui_internal_renderer.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct CjguiLinuxSelectionInstallView {
    int sessionLive;
    int proxyActive;
    // 代理是在当前的 owned 绑定声明下安装的（不是普通焦点代理，声明也没被撤回或换走）。
    int owned;
    uint64_t nodeId;
    int64_t resourceId;
    uint32_t nodeKind;
    uint64_t bindingEpoch;            // 代理安装时的绑定代
    uint64_t declaredBindingEpoch;    // 会话当前的 owned 绑定声明代
    uint64_t sceneVersion;
    const char *value;                // 借用的代理正文，到下一次代理变更
    uint32_t selectionStart16;        // 有序（起 <= 止）
    uint32_t selectionEnd16;
    int focused;                      // 会话的键盘焦点就是这个代理的节点
    uint64_t installSequence;         // 本会话第几次选区安装
    uint64_t proxyGeneration;         // 当前代理是本会话第几个代理
} CjguiLinuxSelectionInstallView;

// 由 cjgui_linux_session.c 实现；token 无效时只有 sessionLive = 0。
void cjgui_linux_session_selection_install_view(uint64_t token, CjguiLinuxSelectionInstallView *outView);

// 读回一份已安装选区。节点身份、正文、owned 绑定和选区范围每次都核；任一不符即具名拒绝，
// 输出全部置零：INVALID_SESSION / NODE_NOT_FOUND（身份或正文）/ TEXT_SERVICE_UNSUPPORTED（不是
// owned 代理、还没有安装过）/ SCENE_STALE（绑定代）/ TEXT_RANGE_INVALID（代理选区不是预期范围，
// 或预期自身无序）。
// 登记一次安装时调用方钉住它安装到的场景并要求键盘焦点：sceneVersion 非 0 时代理的场景版本必须
// 相等（不等报 SCENE_STALE），requireFocus 为 1 时代理节点必须持有键盘焦点（否则报
// TEXT_SERVICE_UNSUPPORTED）。之后每次读取都不钉：产品发布新场景会推进代理的场景版本，
// 窗口失活会清键盘焦点，这两种变化都不是选区变了。
CjguiInternalRendererStatus cjgui_internal_renderer_read_installed_selection(
    uint64_t sessionToken, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind, uint64_t bindingEpoch,
    uint64_t sceneVersion, const char *expectedValue, uint32_t expectedStart16, uint32_t expectedEnd16,
    uint8_t requireFocus, uint64_t *outInstallSequence, uint64_t *outProxyGeneration,
    uint32_t *outSelectionStart16, uint32_t *outSelectionEnd16);

#ifdef __cplusplus
}
#endif

#endif // CJGUI_LINUX_SELECTION_RECEIPT_H
