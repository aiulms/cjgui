CjguiInternalRendererStatus
cjgui_internal_renderer_test_enqueue_composable_wheel(uint64_t session, uint64_t nodeId,
                                                       double deltaY, uint32_t phase,
                                                       uint32_t momentum) {
    if (!isfinite(deltaY) || fabs(deltaY) > 1000000.0 || phase > 63 || momentum > 63) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
        for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
            if (node.node.nodeId != nodeId) continue;
            NSString *payload = [NSString stringWithFormat:@"cjgui-wheel-v1|0|%.17f|1|%u|%u",
                deltaY, phase, momentum];
            status = CjguiEnqueueComposableInteraction(ctx,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL, node.index, payload,
                NSMakeRange(0, 0)) ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            break;
        }
    });
    return status;
}

// Test seam enters the real native BEGIN producer, never a fabricated owner event.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_begin_composable_pointer(uint64_t session, uint64_t nodeId,
                                                       double x, double y) {
    if (!isfinite(x) || !isfinite(y)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
        NSPoint point = NSMakePoint(x, y);
        CJGuiInternalComposableSceneNode *node = [ctx.composableSceneOverlay nodeAtPoint:point];
        if (!node || node.node.nodeId != nodeId) return;
        status = [ctx.composableSceneOverlay beginPointerCaptureForNode:node atPoint:point]
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    });
    return status;
}
uint64_t cjgui_internal_renderer_test_active_pointer_epoch(uint64_t session) {
    __block uint64_t epoch = 0;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (ctx && ctx.composableSceneOverlay.pointerCaptureActive)
            epoch = ctx.composableSceneOverlay.pointerCaptureGestureEpoch;
    });
    return epoch;
}
// All calls use the production captured-pointer producer on the AppKit owner.
CjguiInternalRendererStatus cjgui_internal_renderer_test_captured_pointer_phase(
    uint64_t session, uint32_t phase, double x, double y) {
    if (!isfinite(x) || !isfinite(y)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        if (!overlay.pointerCaptureActive) return;
        NSPoint point = NSMakePoint(x, y);
        if (phase == 2) {
            status = [overlay updatePointerCaptureAtPoint:point]
                ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        } else if (phase == 3 || phase == 4) {
            [overlay endPointerCaptureAtPoint:point cancelled:phase == 4];
            status = CJGUI_INTERNAL_RENDERER_OK;
        }
    });
    return status;
}
int cjgui_internal_renderer_test_pointer_edge_active(uint64_t session) {
    __block int active = 0;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (ctx) active = ctx.composableSceneOverlay.dragEdgeScrollActive ? 1 : 0;
    });
    return active;
}

// Envelope corruption is intentionally separate from the real enqueue seam:
// tests can reject zero/future versions, foreign targets and malformed payloads
// without claiming those envelopes were emitted by a platform gesture.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_enqueue_composable_wheel_override(
    uint64_t session, uint64_t nodeId, uint64_t projectionVersion, int64_t resourceId,
    uint32_t nodeKind, const char *payload) {
    if (!payload || strnlen(payload, 256) >= 256) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSString *text = [NSString stringWithUTF8String:payload];
    if (!text) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
        for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
            if (node.node.nodeId != nodeId) continue;
            if (!CjguiEnqueueComposableInteraction(ctx,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL, node.index, text,
                NSMakeRange(0, 0))) { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; break; }
            CJGuiInternalQueuedInteraction *interaction = ctx.pendingInteractions.lastObject;
            interaction.projectionVersion = projectionVersion;
            interaction.resourceId = resourceId;
            interaction.nodeKind = nodeKind;
            status = CJGUI_INTERNAL_RENDERER_OK;
            break;
        }
    });
    return status;
}
