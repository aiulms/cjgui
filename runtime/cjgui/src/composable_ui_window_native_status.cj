package cjgui

/// A renderer return code and its last reported failure change independently.
/// Focus retry and reentrant application callbacks consult the live values.
class CjguiWindowNativeOutcome {
    private var lastStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    private var lastFailure = "none"

    prop status: Int32 { get() { return lastStatus } }
    prop failure: String { get() { return lastFailure } }

    func recordStatus(value: Int32): Unit { lastStatus = value }
    func recordFailure(reason: String): Unit { lastFailure = reason }
}

func isRecoverableNativeStatus(status: Int32): Bool {
        return status == CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE || status ==
            CJGUI_INTERNAL_RENDERER_METAL_COMMAND_BUFFER_UNAVAILABLE || status ==
            CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE || status == CJGUI_INTERNAL_RENDERER_READBACK_FAILED ||
            status == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR || status ==
            CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED || status ==
            CJGUI_INTERNAL_RENDERER_EFFECT_RESOURCE_BUDGET_EXCEEDED || status ==
            CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED
    }

func nativeStatusReason(status: Int32): String {
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            return "none"
        }
        if (status == CJGUI_INTERNAL_RENDERER_SCENE_STALE) {
            return "scene_stale"
        }
        if (status == CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD) {
            return "not_main_thread"
        }
        if (status == CJGUI_INTERNAL_RENDERER_APP_INIT_FAILED) {
            return "app_init_failed"
        }
        if (status == CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED) {
            return "window_create_failed"
        }
        if (status == CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE) {
            return "metal_device_unavailable"
        }
        if (status == CJGUI_INTERNAL_RENDERER_METAL_COMMAND_QUEUE_UNAVAILABLE) {
            return "metal_command_queue_unavailable"
        }
        if (status == CJGUI_INTERNAL_RENDERER_METAL_LAYER_UNAVAILABLE) {
            return "metal_layer_unavailable"
        }
        if (status == CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE) {
            return "metal_drawable_unavailable"
        }
        if (status == CJGUI_INTERNAL_RENDERER_METAL_COMMAND_BUFFER_UNAVAILABLE) {
            return "metal_command_buffer_unavailable"
        }
        if (status == CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE) {
            return "metal_encoder_unavailable"
        }
        if (status == CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED) {
            return "view_invalidated"
        }
        if (status == CJGUI_INTERNAL_RENDERER_INVALID_SESSION) {
            return "invalid_session"
        }
        if (status == CJGUI_INTERNAL_RENDERER_SESSION_TABLE_FULL) {
            return "session_table_full"
        }
        if (status == CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
            return "readback_failed"
        }
        if (status == CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED) {
            return "text_resource_budget_exceeded"
        }
        if (status == CJGUI_INTERNAL_RENDERER_EFFECT_RESOURCE_BUDGET_EXCEEDED) {
            return "effect_resource_budget_exceeded"
        }
        if (status == CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED) {
            return "effect_declaration_rejected"
        }
        if (status == CJGUI_INTERNAL_RENDERER_PNG_UNSUPPORTED) { return "png_unsupported" }
        if (status == CJGUI_INTERNAL_RENDERER_PNG_INVALID) { return "png_invalid" }
        if (status == CJGUI_INTERNAL_RENDERER_PNG_DIMENSION_EXCEEDED) { return "png_dimension_exceeded" }
        if (status == CJGUI_INTERNAL_RENDERER_PNG_DECODE_FAILED) { return "png_decode_failed" }
        if (status == CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED) {
            return "png_resource_budget_exceeded"
        }
        if (status == CJGUI_INTERNAL_RENDERER_PNG_PAYLOAD_TOO_LARGE) {
            return "png_payload_too_large"
        }
        if (status == CJGUI_INTERNAL_RENDERER_PNG_QUEUE_BUDGET_EXCEEDED) {
            return "png_queue_budget_exceeded"
        }
        return "internal_error"
    }

    /// 递归查找候选树中第一个被共享效果契约拒绝的样式。手写非法效果不再被静默
    /// 归一为 None：拒绝原因随样式保留，窗口据此在接受 scene 前拒绝整个候选。
func candidateEffectRejection(node: CjguiComposableUiNode): ?CjguiComposableUiEffectRejection {
        if (let Some(value) <- node.style.effectRejection) {
            return Some(value)
        }
        for (child in node.children()) {
            if (let Some(value) <- candidateEffectRejection(child)) {
                return Some(value)
            }
        }
        return None
    }
