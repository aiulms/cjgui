#ifndef CJGUI_LINUX_TEXT_PROXY_H
#define CJGUI_LINUX_TEXT_PROXY_H

#include "cjgui_internal_renderer.h"

typedef struct CjguiLinuxActiveTextProxy {
    int active;
    // 1 = installed by ordinary focus from the accepted scene; 0 = owned/range
    // session. Ordinary proxies follow focus/accept reconciliation; owned
    // proxies keep their existing source/recovery contract and are never
    // downgraded or retired by that reconciliation.
    int ordinary;
    uint64_t nodeId;
    int64_t resourceId;
    uint32_t nodeKind;
    uint64_t sceneVersion;
    // set_composable_owned_text_session 声明的绑定代。共同层用它在
    // composable_ui_window.cj:5087 判定一条 51 号范围意图是否属于当前窗口文本会话；
    // 事件不带这个代就不会被路由给会话，只会落到控制器并被当成"泄漏"。
    uint64_t bindingEpoch;
    char *value;
    uint32_t selectionStart16;
    uint32_t selectionEnd16;
    // View-only scroll of a multiline proxy. The authoritative body stays in
    // value; paint/hit-test/caret all share this one offset so they cannot
    // disagree about which visual line is visible.
    double scrollTop;
    uint64_t scrollNodeId;
    double scrollLeft;  // Device pixels from the same shaping as the drawn single line.
    uint64_t acceptedBindingEpoch;
    // A run of Up/Down keeps the caret's original visual column even when a
    // short line clamps the actual x. The focus offset is the validity token:
    // any click/edit/horizontal move changes it and starts a new column.
    double preferredColumnX;
    uint32_t preferredColumnFocus16;
    int preferredColumnValid;
    uint64_t preferredColumnNodeId;
    // 1 when the caret sits at a soft-wrap boundary and belongs visually to the
    // line before it (End). Other moves clear it.
    int lineAffinityPrevious;
} CjguiLinuxActiveTextProxy;

static inline int cjgui_linux_single_line_kind(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
           kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT;
}

static inline int cjgui_linux_text_proxy_at(const CjguiLinuxActiveTextProxy *proxy,
                                     const CjguiInternalRendererComposableNode *node) {
    return proxy->active && proxy->nodeId == node->nodeId && proxy->resourceId == node->resourceId &&
           proxy->nodeKind == node->nodeKind &&
           (!cjgui_linux_single_line_kind(node->nodeKind) || proxy->acceptedBindingEpoch == node->acceptedBindingEpoch);
}

#endif
