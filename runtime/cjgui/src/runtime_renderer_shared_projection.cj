package cjgui


func internalRendererConfigureSharedOperation(
    session: UInt64,
    visibleRecordCount: UInt32
): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_configure_shared_operation(session, visibleRecordCount)
    }
    return status
}

func internalRendererSetSharedOperationTitle(
    session: UInt64,
    recordIndex: UInt32,
    title: String
): Int32 {
    let cTitle = unsafe { LibC.mallocCString(title) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (titleResource = cTitle.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_set_shared_operation_title(
                session,
                recordIndex,
                titleResource.value
            )
        }
    }
    return status
}

func internalRendererSetSharedOperationState(
    session: UInt64,
    state: CjguiInternalRendererSharedOperationState
): Int32 {
    var mutableState = state
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_set_shared_operation_state(
            session,
            inout mutableState
        )
    }
    return status
}

func internalRendererConfigureSharedForm(session: UInt64, fieldCount: UInt32): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_configure_shared_form(session, fieldCount) }
    return status
}

func internalRendererConfigureSharedCollectionForm(
    session: UInt64,
    fieldCount: UInt32,
    visibleRecordCount: UInt32
): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_configure_shared_collection_form(
            session,
            fieldCount,
            visibleRecordCount
        )
    }
    return status
}

func internalRendererSetSharedCollectionRow(
    session: UInt64,
    rowIndex: UInt32,
    title: String,
    isSelected: Bool,
    viewportStart: UInt32,
    totalRecordCount: UInt32
): Int32 {
    let cTitle = unsafe { LibC.mallocCString(title) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (titleResource = cTitle.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_set_shared_collection_row(
                session,
                rowIndex,
                titleResource.value,
                if (isSelected) {
                    1u8
                } else {
                    0u8
                },
                viewportStart,
                totalRecordCount
            )
        }
    }
    return status
}

func internalRendererSetSharedCollectionFilter(session: UInt64, filterText: String): Int32 {
    let cFilter = unsafe { LibC.mallocCString(filterText) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (filterResource = cFilter.asResource()) {
        unsafe { status = cjgui_internal_renderer_set_shared_collection_filter(session, filterResource.value) }
    }
    return status
}

func internalRendererSetSharedFormField(
    session: UInt64,
    fieldIndex: UInt32,
    label: String,
    draftText: String,
    validationError: String,
    editorKind: UInt32,
    isFocused: Bool,
    selectionStart: UInt32,
    selectionEnd: UInt32
): Int32 {
    let cLabel = unsafe { LibC.mallocCString(label) }
    let cDraft = unsafe { LibC.mallocCString(draftText) }
    let cError = unsafe { LibC.mallocCString(validationError) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (labelResource = cLabel.asResource()) {
        try (draftResource = cDraft.asResource()) {
            try (errorResource = cError.asResource()) {
                unsafe {
                    status = cjgui_internal_renderer_set_shared_form_field(
                        session,
                        fieldIndex,
                        labelResource.value,
                        draftResource.value,
                        errorResource.value,
                        editorKind,
                        if (isFocused) {
                            1u8
                        } else {
                            0u8
                        },
                        selectionStart,
                        selectionEnd
                    )
                }
            }
        }
    }
    return status
}

func internalRendererSetSharedFormStatus(session: UInt64, statusText: String): Int32 {
    let cStatus = unsafe { LibC.mallocCString(statusText) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (statusResource = cStatus.asResource()) {
        unsafe { status = cjgui_internal_renderer_set_shared_form_status(session, statusResource.value) }
    }
    return status
}

/// Ask the native renderer to deliver explicit edit deltas for composable text
/// nodes on this session. Returns the native status.
func internalRendererSetComposableRangeEditDelta(session: UInt64, enabled: Bool): Int32 {
    let flag: Int32 = if (enabled) {
        1
    } else {
        0
    }
    return unsafe { cjgui_internal_renderer_set_composable_range_edit_delta(session, flag) }
}

/// 声明(或撤回)窗口拥有的那个文本节点:它的平台组字相位以 kind 52 送达该
/// 会话,对应整值/范围事件被抑制。`bindingEpoch` 原样回传,供窗口拒绝换绑前
/// 入队的旧回调;`enabled` 为 false 时撤回声明。
func internalRendererSetComposableOwnedTextSession(session: UInt64, nodeId: UInt64, resourceId: Int64,
    nodeKind: UInt32, bindingEpoch: UInt64, enabled: Bool): Int32 {
    let flag: Int32 = if (enabled) {
        1
    } else {
        0
    }
    return unsafe {
        cjgui_internal_renderer_set_composable_owned_text_session(session, nodeId, resourceId, nodeKind,
            bindingEpoch, flag)
    }
}

func internalRendererSetComposableContextMenuGuard(session: UInt64, sceneVersion: UInt64, layerScope: UInt64,
    requestId: UInt64, layerNodeId: UInt64, resourceId: Int64, nodeKind: UInt32,
    x: Int64, y: Int64, width: Int64, height: Int64, enabled: Bool): Int32 {
    let flag: UInt32 = if (enabled) { 1u32 } else { 0u32 }
    return unsafe {
        cjgui_internal_renderer_set_composable_context_menu_guard(session, sceneVersion, layerScope,
            requestId, layerNodeId, resourceId, nodeKind, x, y, width, height, flag)
    }
}
