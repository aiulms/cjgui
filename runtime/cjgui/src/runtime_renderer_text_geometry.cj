package cjgui


func internalRendererComposableViewport(session: UInt64): InternalRendererViewportResult {
    var viewport = CjguiInternalRendererViewport()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_composable_viewport(session, inout viewport) }
    return InternalRendererViewportResult(status, viewport.width, viewport.height, viewport.resizeVersion,
        viewport.resourceCompletionVersion)
}

@When[os == "macOS" || os == "Windows"]
foreign {
    func cjgui_internal_renderer_owned_multiline_viewport(session: UInt64, scene: UInt64,
        node: UInt64, resource: Int64, binding: UInt64, offset: CPointer<Float64>,
        extent: CPointer<Float64>, content: CPointer<Float64>): UInt8
}

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_scroll_owned_multiline_viewport(session: UInt64, scene: UInt64,
        node: UInt64, resource: Int64, binding: UInt64, offset: Float64): UInt8
    func cjgui_internal_renderer_owned_multiline_source_viewport(session: UInt64, scene: UInt64,
        node: UInt64, resource: Int64, binding: UInt64, reveal16: Int64, offset: CPointer<Float64>,
        start16: CPointer<Int64>, end16: CPointer<Int64>): UInt8
    func cjgui_internal_renderer_detached_source_viewport(session: UInt64, scene: UInt64,
        node: UInt64, resource: Int64, binding: UInt64, lease: UInt64, bytes: CPointer<UInt8>,
        count: UInt64, reveal16: Int64, offset: CPointer<Float64>, start16: CPointer<Int64>,
        end16: CPointer<Int64>): UInt8
    func cjgui_internal_renderer_clear_detached_source_viewport(session: UInt64, lease: UInt64): Unit
    func cjgui_internal_renderer_reveal_owned_multiline_selection(session: UInt64, scene: UInt64,
        node: UInt64, resource: Int64, binding: UInt64, transfer: UInt64, proxyGeneration: UInt64,
        selectionRevision: UInt64): Int32
}

@When[os == "macOS" || os == "Windows"]
func internalRendererOwnedMultilineViewport(session: UInt64, scene: UInt64, node: UInt64,
    resource: Int64, binding: UInt64): ?(Float64, Float64, Float64) {
    var offset = 0.0
    var extent = 0.0
    var content = 0.0
    let available = unsafe { cjgui_internal_renderer_owned_multiline_viewport(session, scene,
        node, resource, binding, inout offset, inout extent, inout content) }
    return if (available == 1u8) { Some((offset, extent, content)) } else { None }
}

@When[os != "macOS" && os != "Windows"]
func internalRendererOwnedMultilineViewport(_session: UInt64, _scene: UInt64, _node: UInt64,
    _resource: Int64, _binding: UInt64): ?(Float64, Float64, Float64) { None }

@When[os == "macOS"]
func internalRendererScrollOwnedMultilineViewport(session: UInt64, scene: UInt64, node: UInt64,
    resource: Int64, binding: UInt64, offset: Float64): Bool {
    return unsafe { cjgui_internal_renderer_scroll_owned_multiline_viewport(session, scene,
        node, resource, binding, offset) } == 1u8
}

@When[os != "macOS"]
func internalRendererScrollOwnedMultilineViewport(_session: UInt64, _scene: UInt64, _node: UInt64,
    _resource: Int64, _binding: UInt64, _offset: Float64): Bool { false }

@When[os == "macOS"]
func internalRendererOwnedMultilineSourceViewport(session: UInt64, scene: UInt64, node: UInt64,
    resource: Int64, binding: UInt64, reveal16: Int64): ?(Float64, Int64, Int64) {
    var offset = 0.0
    var start16: Int64 = -1
    var end16: Int64 = -1
    let available = unsafe { cjgui_internal_renderer_owned_multiline_source_viewport(session, scene,
        node, resource, binding, reveal16, inout offset, inout start16, inout end16) }
    return if (available == 1u8) { Some((offset, start16, end16)) } else { None }
}

@When[os != "macOS"]
func internalRendererOwnedMultilineSourceViewport(_session: UInt64, _scene: UInt64, _node: UInt64,
    _resource: Int64, _binding: UInt64, _reveal16: Int64): ?(Float64, Int64, Int64) { None }

@When[os == "macOS"]
func internalRendererDetachedSourceViewport(session: UInt64, scene: UInt64, node: UInt64,
    resource: Int64, binding: UInt64, lease: UInt64, text: ?String, reveal16: Int64): ?(Float64, Int64, Int64) {
    var offset = 0.0
    var start16: Int64 = -1
    var end16: Int64 = -1
    let available = if (let Some(body) <- text) {
        let bytes = body.toArray()
        unsafe {
            let data = acquireArrayRawData(bytes)
            let result = cjgui_internal_renderer_detached_source_viewport(session, scene, node, resource,
                binding, lease, data.pointer, UInt64(bytes.size), reveal16, inout offset, inout start16, inout end16)
            releaseArrayRawData(data)
            result
        }
    } else {
        unsafe { cjgui_internal_renderer_detached_source_viewport(session, scene, node, resource,
            binding, lease, CPointer<UInt8>(), 0u64, reveal16, inout offset, inout start16, inout end16) }
    }
    return if (available == 1u8) { Some((offset, start16, end16)) } else { None }
}

@When[os != "macOS"]
func internalRendererDetachedSourceViewport(_session: UInt64, _scene: UInt64, _node: UInt64,
    _resource: Int64, _binding: UInt64, _lease: UInt64, _text: ?String, _reveal16: Int64):
    ?(Float64, Int64, Int64) { None }

@When[os == "macOS"]
func internalRendererClearDetachedSourceViewport(session: UInt64, lease: UInt64): Unit {
    unsafe { cjgui_internal_renderer_clear_detached_source_viewport(session, lease) }
}

@When[os != "macOS"]
func internalRendererClearDetachedSourceViewport(_session: UInt64, _lease: UInt64): Unit {}

@When[os == "macOS"]
func internalRendererRevealOwnedMultilineSelection(scene: UInt64, completion: CjguiInstalledSelectionCompletion): Bool {
    return unsafe { cjgui_internal_renderer_reveal_owned_multiline_selection(completion.windowSession, scene,
        UInt64(completion.targetNodeId), completion.targetResourceId, completion.targetBindingEpoch,
        completion.transferId, completion.targetProxyGeneration, completion.targetSelectionRevision) } ==
        CJGUI_INTERNAL_RENDERER_OK
}

@When[os != "macOS"]
func internalRendererPublishedComposableDisplayProgress(session: UInt64, sceneVersion: UInt64):
    InternalRendererComposableDisplayProgressResult {
    return internalRendererComposableDisplayProgress(session)
}

func internalRendererFocusComposableNode(session: UInt64, nodeId: Int64): Int32 {
    if (nodeId < 0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_focus_composable_node(session, UInt64(nodeId)) }
    return status
}

@When[os == "macOS"]
func internalRendererLocateComposableMultiline(session: UInt64, nodeId: Int64, resourceId: Int64,
    sceneVersion: Int64, value: String, start16: Int64, end16: Int64, preserveViewport: Bool): Int32 {
    if (nodeId < 0 || sceneVersion <= 0 || start16 < 0 || end16 < start16 || end16 > 4294967295) {
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID
    }
    let text = unsafe { LibC.mallocCString(value) }
    var result = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (held = text.asResource()) {
        unsafe {
            let install = if (preserveViewport) { cjgui_internal_renderer_restore_composable_multiline } else {
                cjgui_internal_renderer_locate_composable_multiline
            }
            result = install(session, UInt64(nodeId), resourceId, UInt64(sceneVersion),
                held.value, UInt64(value.size), UInt32(start16), UInt32(end16))
        }
    }
    return result
}

@When[os != "macOS"]
func internalRendererLocateComposableMultiline(session: UInt64, nodeId: Int64, resourceId: Int64,
    sceneVersion: Int64, value: String, start16: Int64, end16: Int64, preserveViewport: Bool): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

// The positions and the returned range are UTF-16 code units. The native side
// validates the accepted scene, exact owner value and active input responder.
func internalRendererRestoreComposableSelection(session: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
    sceneVersion: Int64, value: String, start: Int64, end: Int64,
    preserveViewport!: Bool = false): (Int32, Int64, Int64) {
    if (nodeId < 0 || nodeKind < 0 || sceneVersion < 0 || start < 0 || end < start || end > 4294967295) {
        return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 0)
    }
    let cValue = unsafe { LibC.mallocCString(value) }
    var appliedStart: UInt32 = 0
    var appliedEnd: UInt32 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (valueResource = cValue.asResource()) {
        unsafe {
            let restore = internalRendererSelectionRestorer(preserveViewport)
            status = restore(session, UInt64(nodeId), resourceId,
                UInt32(nodeKind), UInt64(sceneVersion), valueResource.value, UInt32(start), UInt32(end),
                inout appliedStart, inout appliedEnd)
        }
    }
    return (status, Int64(appliedStart), Int64(appliedEnd))
}

@When[os == "macOS"]
private func internalRendererSelectionRestorer(preserveViewport: Bool):
    CFunc<(UInt64, UInt64, Int64, UInt32, UInt64, CString, UInt32, UInt32,
        CPointer<UInt32>, CPointer<UInt32>) -> Int32> {
    return if (preserveViewport) { cjgui_internal_renderer_restore_composable_page_selection } else {
        cjgui_internal_renderer_restore_composable_selection
    }
}

@When[os != "macOS"]
private func internalRendererSelectionRestorer(_: Bool):
    CFunc<(UInt64, UInt64, Int64, UInt32, UInt64, CString, UInt32, UInt32,
        CPointer<UInt32>, CPointer<UInt32>) -> Int32> {
    return cjgui_internal_renderer_restore_composable_selection
}

@When[os == "Windows"]
func internalRendererRestoreComposableSelectionForPaint(session: UInt64, nodeId: Int64,
    resourceId: Int64, nodeKind: Int64, scene: Int64, body: String,
    start: Int64, end: Int64, binding: UInt64, request: Int64):
    (Int32, Int64, Int64, ?CjguiSelectionPaintNativeRestore) {
    if (nodeId <= 0 || nodeKind < 0 || scene <= 0 || start < 0 || end < start ||
        end > 4294967295 || binding == 0u64 || request <= 0) {
        return (CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, 0, 0, None)
    }
    let facts = Array<UInt64>(10, repeat: 0u64)
    let wire = unsafe { LibC.mallocCString(body) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (resource = wire.asResource()) {
        unsafe {
            let data = acquireArrayRawData(facts)
            try {
                status = cjgui_internal_renderer_restore_composable_selection_paint_result(session,
                    UInt64(nodeId), resourceId, UInt32(nodeKind), UInt64(scene), resource.value,
                    UInt32(start), UInt32(end), binding, UInt64(request), data.pointer)
            } finally { releaseArrayRawData(data) }
        }
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) { return (status, 0, 0, None) }
    let result = CjguiSelectionPaintNativeRestore(facts)
    return (status, result.start16, result.end16, Some(result))
}

@When[os != "Windows"]
func internalRendererRestoreComposableSelectionForPaint(session: UInt64, nodeId: Int64,
    resourceId: Int64, nodeKind: Int64, scene: Int64, body: String,
    start: Int64, end: Int64, binding: UInt64, request: Int64):
    (Int32, Int64, Int64, ?CjguiSelectionPaintNativeRestore) {
    let result = internalRendererRestoreComposableSelection(session, nodeId, resourceId, nodeKind, scene, body, start, end)
    return (result[0], result[1], result[2], None)
}

func internalRendererInstallOwnedSourceSelection(session: UInt64, nodeId: Int64, resourceId: Int64,
    sceneVersion: Int64, bindingEpoch: UInt64, requestId: Int64, deadlineNs: UInt64,
    value: String, start: Int64, end: Int64): (Int32, Int64, Int64, Bool) {
    if (nodeId < 0 || sceneVersion < 0 || requestId <= 0 || start < 0 || end < start ||
        end > 4294967295 || value.size > 65536) {
        return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 0, false)
    }
    let cValue = unsafe { LibC.mallocCString(value) }
    var appliedStart: UInt32 = 0
    var appliedEnd: UInt32 = 0
    var deferred: UInt8 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (valueResource = cValue.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_install_owned_source_selection(session, UInt64(nodeId), resourceId,
                UInt64(sceneVersion), bindingEpoch, UInt64(requestId), deadlineNs, valueResource.value,
                UInt32(start), UInt32(end), inout appliedStart, inout appliedEnd, inout deferred)
        }
    }
    return (status, Int64(appliedStart), Int64(appliedEnd), deferred != 0u8)
}

func internalRendererReadComposableSelection(session: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
    sceneVersion: Int64, value: String): (Int32, Int64, Int64) {
    if (nodeId < 0 || nodeKind < 0 || sceneVersion < 0) {
        return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 0)
    }
    let cValue = unsafe { LibC.mallocCString(value) }
    var currentStart: UInt32 = 0
    var currentEnd: UInt32 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (valueResource = cValue.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_read_composable_selection(session, UInt64(nodeId), resourceId,
                UInt32(nodeKind), UInt64(sceneVersion), valueResource.value,
                inout currentStart, inout currentEnd)
        }
    }
    return (status, Int64(currentStart), Int64(currentEnd))
}

// Reanchor keeps the live platform composition while the owner projection
// advances. `newBaseText` is the new proxy base the owner projection maps to;
// the active preedit is re-installed at `[replacementStart16, +replacementLength16)`
// of that base. `replacementStart16 == -1` asks native to infer that range from
// the proxy (accepted only while the old head and tail survive verbatim). The
// returned tuple is (status, mechanism, markedStart16, markedLength16,
// innerStart16, innerEnd16); mechanism 1 means the platform marked run survived
// the storage update, 2 means it had to be re-installed. Any non-zero status
// changed nothing and the caller must cancel instead.
func internalRendererReanchorComposition(session: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
    sceneVersion: Int64, newBaseText: String, replacementStart16: Int64,
    replacementLength16: Int64): (Int32, Int64, Int64, Int64, Int64, Int64) {
    if (nodeId < 0 || nodeKind < 0 || sceneVersion < 0 || replacementStart16 < -1 ||
        replacementLength16 < 0 || (replacementStart16 > 0 && replacementStart16 + replacementLength16 > 4294967295)) {
        return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 0, 0, 0, 0)
    }
    let cValue = unsafe { LibC.mallocCString(newBaseText) }
    var mechanism: UInt32 = 0
    var markedStart: UInt32 = 0
    var markedLength: UInt32 = 0
    var innerStart: UInt32 = 0
    var innerEnd: UInt32 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    let nativeStart = if (replacementStart16 < 0) { UInt32(4294967295) } else { UInt32(replacementStart16) }
    try (valueResource = cValue.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_reanchor_composition(session, UInt64(nodeId), resourceId,
                UInt32(nodeKind), UInt64(sceneVersion), valueResource.value, nativeStart,
                UInt32(replacementLength16), inout mechanism, inout markedStart, inout markedLength,
                inout innerStart, inout innerEnd)
        }
    }
    return (status, Int64(mechanism), Int64(markedStart), Int64(markedLength), Int64(innerStart), Int64(innerEnd))
}

// Arm one reanchor request for the next accepted scene of this exact node.
// Native consults it only when the owner value change would otherwise cancel a
// live marked composition, and the install still has to succeed and read back
// at that accept. This call changes no proxy or owner state.
func internalRendererArmCompositionReanchor(session: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
    baseText: String, replacementStart16: Int64, replacementLength16: Int64): Int32 {
    if (nodeId < 0 || nodeKind < 0 || replacementStart16 < -2 || replacementLength16 < 0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    }
    let cValue = unsafe { LibC.mallocCString(baseText) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    let nativeStart = if (replacementStart16 == -1) {
        UInt32(4294967295)
    } else if (replacementStart16 == -2) {
        UInt32(4294967294)
    } else {
        UInt32(replacementStart16)
    }
    try (valueResource = cValue.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_arm_composition_reanchor(session, UInt64(nodeId), resourceId,
                UInt32(nodeKind), valueResource.value, nativeStart, UInt32(replacementLength16))
        }
    }
    return status
}

/// Roll back the hidden text proxy after the application refused a human range
/// edit: restore the value the owner already accepted, under projection
/// suppression, and report the installed grapheme-safe selection. It never
/// creates document truth and fails without changing anything when the target
/// is no longer the active node or the accepted value is stale.
func internalRendererRecoverActiveTextProxy(session: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
    acceptedValue: String): (Int32, Int64, Int64) {
    if (nodeId < 0 || nodeKind < 0) {
        return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 0)
    }
    let cValue = unsafe { LibC.mallocCString(acceptedValue) }
    var appliedStart: UInt32 = 0
    var appliedEnd: UInt32 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (valueResource = cValue.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_recover_active_text_proxy(session, UInt64(nodeId), resourceId,
                UInt32(nodeKind), valueResource.value, inout appliedStart, inout appliedEnd)
        }
    }
    return (status, Int64(appliedStart), Int64(appliedEnd))
}

func internalRendererCancelComposablePointerCapture(session: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_cancel_composable_pointer_capture(session) }
    return status
}

func internalRendererCancelComposablePointerCaptureEpoch(session: UInt64, gestureEpoch: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_cancel_composable_pointer_capture_epoch(session, gestureEpoch) }
    return status
}

func internalRendererCancelComposablePointerCaptureGestureKey(session: UInt64,
    appInstance: UInt64, componentInstance: UInt64, surfaceGeneration: UInt64,
    pointerId: Int64, gestureEpoch: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_cancel_composable_pointer_capture_gesture_key(
        session, appInstance, componentInstance, surfaceGeneration, pointerId, gestureEpoch) }
    return status
}
