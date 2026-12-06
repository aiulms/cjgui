package cjgui

foreign {
    func cjgui_internal_renderer_test_hold_next_composable_present(session: UInt64): Int32
    func cjgui_internal_renderer_test_resolve_pending_composable_present(session: UInt64): Int32
}

func internalRendererTestHoldNextComposablePresent(session: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_test_hold_next_composable_present(session) }
}

func internalRendererTestResolvePendingComposablePresent(session: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_test_resolve_pending_composable_present(session) }
}

extend CjguiWindowProjectionProbe {
    func testHoldNextComposablePresent(): Bool {
        return nativeLifetime.isOpen &&
            internalRendererTestHoldNextComposablePresent(nativeLifetime.sessionToken) == CJGUI_INTERNAL_RENDERER_OK
    }

    func testResolvePendingComposablePresent(): Bool {
        return presentSettlement.hasPending() &&
            internalRendererTestResolvePendingComposablePresent(nativeLifetime.sessionToken) == CJGUI_INTERNAL_RENDERER_OK
    }
}
