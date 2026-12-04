package cjgui


@When[os == "macOS"]
func internalRendererAtomicModalReturnSupported(): Bool { return true }

@When[os != "macOS"]
func internalRendererAtomicModalReturnSupported(): Bool { return false }

@When[os == "macOS"]
func internalRendererStageModalReturn(session: UInt64, words: Array<UInt64>, body: String): Int32 {
    if (words.size != 16) { return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR }
    let wire = unsafe { LibC.mallocCString(body) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (resource = wire.asResource()) {
        unsafe {
            let data = acquireArrayRawData(words)
            try { status = cjgui_internal_renderer_stage_modal_return(session, data.pointer, resource.value) }
            finally { releaseArrayRawData(data) }
        }
    }
    return status
}

@When[os != "macOS"]
func internalRendererStageModalReturn(session: UInt64, words: Array<UInt64>, body: String): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererModalReturnReceipt(session: UInt64, scene: UInt64, request: UInt64): (Int32, Array<UInt64>) {
    let receipt = Array<UInt64>(19, repeat: 0u64)
    let status = unsafe {
        let data = acquireArrayRawData(receipt)
        try { cjgui_internal_renderer_modal_return_receipt(session, scene, request, data.pointer) }
        finally { releaseArrayRawData(data) }
    }
    return (status, receipt)
}

@When[os != "macOS"]
func internalRendererModalReturnReceipt(session: UInt64, scene: UInt64, request: UInt64): (Int32, Array<UInt64>) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, Array<UInt64>(19, repeat: 0u64))
}

@When[os == "macOS"]
func internalRendererMacosWindowState(session: UInt64): (Int32, Array<UInt64>) {
    let words = Array<UInt64>(11, repeat: 0u64)
    let status = unsafe {
        let data = acquireArrayRawData(words)
        try { cjgui_internal_renderer_window_state(session, data.pointer) }
        finally { releaseArrayRawData(data) }
    }
    return (status, words)
}

@When[os != "macOS"]
func internalRendererMacosWindowState(session: UInt64): (Int32, Array<UInt64>) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, Array<UInt64>(11, repeat: 0u64))
}

@When[os == "macOS"]
func internalRendererRequestFullScreen(session: UInt64, enabled: Bool): Int32 {
    return unsafe { cjgui_internal_renderer_request_full_screen(session, if (enabled) { 1u32 } else { 0u32 }) }
}

@When[os != "macOS"]
func internalRendererRequestFullScreen(session: UInt64, enabled: Bool): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererModalExitInteraction(session: UInt64): UInt64 {
    let words = Array<UInt64>(1, repeat: 0u64)
    let status = unsafe {
        let data = acquireArrayRawData(words)
        try { cjgui_internal_renderer_modal_exit_interaction(session, data.pointer) }
        finally { releaseArrayRawData(data) }
    }
    return if (status == CJGUI_INTERNAL_RENDERER_OK) { words[0] } else { 0u64 }
}

@When[os != "macOS"]
func internalRendererModalExitInteraction(session: UInt64): UInt64 { return 0u64 }

@When[os == "macOS"]
func internalRendererSettleModalExit(session: UInt64, identity: UInt64,
    decision: UInt32, request: UInt64, reason: String): Int32 {
    var status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    let wire = unsafe { LibC.mallocCString(reason) }
    try (resource = wire.asResource()) {
        unsafe { status = cjgui_internal_renderer_settle_modal_exit(session, identity, decision, request, resource.value) }
    }
    return status
}

@When[os != "macOS"]
func internalRendererSettleModalExit(session: UInt64, identity: UInt64,
    decision: UInt32, request: UInt64, reason: String): Int32 { return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererSetContextMenuReturnRows(session: UInt64, scene: UInt64,
    request: UInt64, nodes: Array<UInt64>): Int32 {
    return unsafe {
        let data = acquireArrayRawData(nodes)
        try { cjgui_internal_renderer_set_context_menu_return_rows(session, scene, request,
            data.pointer, UInt32(nodes.size)) }
        finally { releaseArrayRawData(data) }
    }
}

@When[os != "macOS"]
func internalRendererSetContextMenuReturnRows(session: UInt64, scene: UInt64,
    request: UInt64, nodes: Array<UInt64>): Int32 { return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererBindContextMenuReturnHandoff(session: UInt64, interaction: UInt64,
    request: UInt64, handoff: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_bind_context_menu_return_handoff(session, interaction, request, handoff) }
}

@When[os != "macOS"]
func internalRendererBindContextMenuReturnHandoff(session: UInt64, interaction: UInt64,
    request: UInt64, handoff: UInt64): Int32 { return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS"]
func internalRendererCancelContextMenuReturn(session: UInt64, interaction: UInt64,
    request: UInt64, reason: String): Unit {
    let wire = unsafe { LibC.mallocCString(reason) }
    try (resource = wire.asResource()) {
        unsafe { let _ = cjgui_internal_renderer_finish_context_menu_return(session, interaction, request, 0u64, resource.value) }
    }
}

@When[os != "macOS"]
func internalRendererCancelContextMenuReturn(session: UInt64, interaction: UInt64,
    request: UInt64, reason: String): Unit {}

@When[os == "macOS"]
func internalRendererFinishContextMenuSelection(session: UInt64, interaction: UInt64,
    request: UInt64, transfer: UInt64): Int32 {
    var status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    let wire = unsafe { LibC.mallocCString("context_menu_selection_installed") }
    try (resource = wire.asResource()) {
        unsafe { status = cjgui_internal_renderer_finish_context_menu_return(session, interaction, request, transfer, resource.value) }
    }
    return status
}

@When[os != "macOS"]
func internalRendererFinishContextMenuSelection(session: UInt64, interaction: UInt64,
    request: UInt64, transfer: UInt64): Int32 { return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

func internalRendererPresentComposableScene(session: UInt64): InternalRendererFrameResult {
    var observation = CjguiInternalRendererFrameObservation()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_present_composable_scene(session, inout observation) }
    return InternalRendererFrameResult(status, observation.frameIndex, observation.drawableWidthPixels,
        observation.drawableHeightPixels, observation.contentsScale, observation.readbackAttempted,
        observation.readbackCompleted, observation.readbackColorMatched, ticketId: observation.ticketId)
}
