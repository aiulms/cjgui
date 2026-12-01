package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

struct InternalRendererPreparedPng {
    let status: Int32
    let width: UInt32
    let height: UInt32
    let decodeMicros: UInt64
    init(status: Int32, width: UInt32, height: UInt32, decodeMicros: UInt64) {
        this.status = status
        this.width = width
        this.height = height
        this.decodeMicros = decodeMicros
    }
}

func internalRendererPreparePngTransfer(session: UInt64,
    offer: CjguiSharedOperationTransferOffer): InternalRendererPreparedPng {
    let bytes = offer.binaryBytes()
    if (bytes.size <= 0 || bytes.size > 512 * 1024) {
        return InternalRendererPreparedPng(CJGUI_INTERNAL_RENDERER_PNG_INVALID, 0u32, 0u32, 0u64)
    }
    let identity = cjguiComposableTransferImageResourceIdentity(offer)
    let cIdentity = unsafe { LibC.mallocCString(identity) }
    var width: UInt32 = 0u32
    var height: UInt32 = 0u32
    var micros: UInt64 = 0u64
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (identityResource = cIdentity.asResource()) {
        unsafe {
            let handle = acquireArrayRawData(bytes)
            status = cjgui_internal_renderer_prepare_composable_png_transfer(
                session, identityResource.value, handle.pointer, UInt32(bytes.size),
                inout width, inout height, inout micros)
            releaseArrayRawData(handle)
        }
    }
    return InternalRendererPreparedPng(status, width, height, micros)
}

func internalRendererFinishPngTransfer(session: UInt64,
    offer: CjguiSharedOperationTransferOffer, accepted: Bool): Int32 {
    let identity = cjguiComposableTransferImageResourceIdentity(offer)
    let cIdentity = unsafe { LibC.mallocCString(identity) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (identityResource = cIdentity.asResource()) {
        status = unsafe { cjgui_internal_renderer_finish_composable_png_transfer(
            session, identityResource.value, if (accepted) { 1u8 } else { 0u8 }) }
    }
    return status
}

func internalRendererSetComposableSemanticMetadata(session: UInt64, nodeIndex: UInt32,
    bindingKey: String, rowKey: String, parentRowKey: String, semanticLabel: String): Int32 {
    let cBinding = unsafe { LibC.mallocCString(bindingKey) }
    let cRow = unsafe { LibC.mallocCString(rowKey) }
    let cParent = unsafe { LibC.mallocCString(parentRowKey) }
    let cLabel = unsafe { LibC.mallocCString(semanticLabel) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (bindingResource = cBinding.asResource()) {
        try (rowResource = cRow.asResource()) {
            try (parentResource = cParent.asResource()) {
                try (labelResource = cLabel.asResource()) {
                    unsafe {
                        status = cjgui_internal_renderer_set_composable_node_semantic_metadata(session, nodeIndex,
                            bindingResource.value, rowResource.value, parentResource.value, labelResource.value)
                    }
                }
            }
        }
    }
    return status
}

@When[os == "macOS"]
func internalRendererSetComposableSceneBatch(session: UInt64, projectionVersion: UInt64, firstIndex: UInt32,
    nodes: ArrayList<CjguiInternalRendererComposableNode>, nodeSlots: ArrayList<UInt32>,
    imageVersions: ArrayList<UInt64>, geometry: ArrayList<CjguiInternalRendererComposableGeometry>,
    flags: ArrayList<UInt32>, stringBases: ArrayList<UInt32>, strings: ArrayList<String>,
    byteOffsets: ArrayList<UInt32>, byteLengths: ArrayList<UInt32>, bytes: ArrayList<Byte>,
    deadlineNs: UInt64): Int32 {
    let count = geometry.size
    if (count <= 0) { return CJGUI_INTERNAL_RENDERER_OK }
    if (count > 4096 || nodes.size > count || nodeSlots.size != count || imageVersions.size != nodes.size ||
        flags.size != count || stringBases.size != count || byteOffsets.size != count ||
        byteLengths.size != count || strings.size > 40960 || bytes.size > 8 * 1024 * 1024) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    }
    let nativeNodes = unsafe {
        LibC.malloc<CjguiInternalRendererComposableNode>(count: max(1, nodes.size)) }
    let nativeSlots = unsafe { LibC.malloc<UInt32>(count: count) }
    let nativeVersions = unsafe { LibC.malloc<UInt64>(count: max(1, imageVersions.size)) }
    let nativeGeometry = unsafe { LibC.malloc<CjguiInternalRendererComposableGeometry>(count: count) }
    let nativeFlags = unsafe { LibC.malloc<UInt32>(count: count) }
    let nativeStringBases = unsafe { LibC.malloc<UInt32>(count: count) }
    let nativeByteOffsets = unsafe { LibC.malloc<UInt32>(count: count) }
    let nativeByteLengths = unsafe { LibC.malloc<UInt32>(count: count) }
    let nativeStrings = unsafe { LibC.malloc<CString>(count: max(1, strings.size)) }
    let nativeBytes = unsafe { LibC.malloc<UInt8>(count: max(1, bytes.size)) }
    var filledStrings: Int64 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try {
        for (i in 0..nodes.size) { unsafe { nativeNodes.write(i, nodes[i]) } }
        for (i in 0..imageVersions.size) { unsafe { nativeVersions.write(i, imageVersions[i]) } }
        for (i in 0..count) {
            unsafe {
                nativeSlots.write(i, nodeSlots[i])
                nativeGeometry.write(i, geometry[i])
                nativeFlags.write(i, flags[i])
                nativeStringBases.write(i, stringBases[i])
                nativeByteOffsets.write(i, byteOffsets[i])
                nativeByteLengths.write(i, byteLengths[i])
            }
        }
        for (i in 0..bytes.size) { unsafe { nativeBytes.write(i, bytes[i]) } }
        for (text in strings) {
            let value = unsafe { LibC.mallocCString(text) }
            unsafe { nativeStrings.write(filledStrings, value) }
            filledStrings += 1
        }
        status = unsafe {
            cjgui_internal_renderer_set_composable_scene_node_batch(session, projectionVersion, firstIndex,
                UInt32(count), nativeNodes, UInt32(nodes.size), nativeSlots, nativeVersions, nativeGeometry,
                nativeFlags, nativeStringBases, UInt32(strings.size), nativeStrings, nativeByteOffsets,
                nativeByteLengths, nativeBytes, UInt32(bytes.size), deadlineNs)
        }
    } finally {
        for (i in 0..filledStrings) { unsafe { LibC.free(nativeStrings.read(i)) } }
        unsafe {
            LibC.free(nativeNodes)
            LibC.free(nativeSlots)
            LibC.free(nativeVersions)
            LibC.free(nativeGeometry)
            LibC.free(nativeFlags)
            LibC.free(nativeStringBases)
            LibC.free(nativeByteOffsets)
            LibC.free(nativeByteLengths)
            LibC.free(nativeStrings)
            LibC.free(nativeBytes)
        }
    }
    return status
}

func internalRendererConfigureComposableDataTransfer(
    session: UInt64,
    projectionVersion: UInt64,
    itemCount: UInt32
): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_configure_composable_data_transfer(session, projectionVersion, itemCount)
    }
    return status
}

func internalRendererSetComposableDataTransferItem(
    session: UInt64,
    itemIndex: UInt32,
    item: CjguiInternalRendererComposableDataTransferItem,
    format: String,
    payload: String,
    sourceKind: String,
    sourceIdentity: String
): Int32 {
    var mutableItem = item
    let cFormat = unsafe { LibC.mallocCString(format) }
    let cPayload = unsafe { LibC.mallocCString(payload) }
    let cSourceKind = unsafe { LibC.mallocCString(sourceKind) }
    let cSourceIdentity = unsafe { LibC.mallocCString(sourceIdentity) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (formatResource = cFormat.asResource()) {
        try (payloadResource = cPayload.asResource()) {
            try (sourceKindResource = cSourceKind.asResource()) {
                try (sourceIdentityResource = cSourceIdentity.asResource()) {
                    unsafe {
                        status = cjgui_internal_renderer_set_composable_data_transfer_item(session, itemIndex,
                            inout mutableItem, formatResource.value, payloadResource.value, sourceKindResource.value,
                            sourceIdentityResource.value)
                    }
                }
            }
        }
    }
    return status
}

func internalRendererSetComposableDataTransferItemBytes(session: UInt64, itemIndex: UInt32,
    bytes: Array<Byte>): Int32 {
    if (bytes.size <= 0 || bytes.size > 512 * 1024) { return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let handle = acquireArrayRawData(bytes)
        status = cjgui_internal_renderer_set_composable_data_transfer_item_bytes(
            session, itemIndex, handle.pointer, UInt32(bytes.size))
        releaseArrayRawData(handle)
    }
    return status
}

private func internalRendererComposableImageResource(
    session: UInt64,
    resourcePath: String,
    resourceId: String,
    resourceVersion: Int64,
    prepares: Bool
): InternalRendererImageResourceResult {
    let cPath = unsafe { LibC.mallocCString(resourcePath) }
    let cId = unsafe { LibC.mallocCString(resourceId) }
    var state: UInt32 = 0u32
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    let boundedVersion = if (resourceVersion < 0) {
        0u64
    } else {
        UInt64(resourceVersion)
    }
    try (pathResource = cPath.asResource()) {
        try (idResource = cId.asResource()) {
            unsafe {
                status = if (prepares) {
                    cjgui_internal_renderer_prepare_composable_image_resource(session, pathResource.value,
                        idResource.value, boundedVersion, inout state)
                } else {
                    cjgui_internal_renderer_composable_image_resource_state(session, pathResource.value,
                        idResource.value, boundedVersion, inout state)
                }
            }
        }
    }
    return InternalRendererImageResourceResult(status, state)
}

func internalRendererPrepareComposableImageResource(
    session: UInt64,
    resourcePath: String,
    resourceId: String,
    resourceVersion: Int64
): InternalRendererImageResourceResult {
    return internalRendererComposableImageResource(session, resourcePath, resourceId, resourceVersion, true)
}

func internalRendererComposableImageResourceState(
    session: UInt64,
    resourcePath: String,
    resourceId: String,
    resourceVersion: Int64
): InternalRendererImageResourceResult {
    return internalRendererComposableImageResource(session, resourcePath, resourceId, resourceVersion, false)
}

func internalRendererFormEventText(session: UInt64): String {
    let borrowed = unsafe { cjgui_internal_renderer_form_event_text(session) }
    return borrowed.toString()
}

func internalRendererDataTransferEventFormat(session: UInt64): String {
    let borrowed = unsafe { cjgui_internal_renderer_data_transfer_event_format(session) }
    return borrowed.toString()
}

func internalRendererDataTransferEventSourceKind(session: UInt64): String {
    let borrowed = unsafe { cjgui_internal_renderer_data_transfer_event_source_kind(session) }
    return borrowed.toString()
}

func internalRendererDataTransferEventSourceIdentity(session: UInt64): String {
    let borrowed = unsafe { cjgui_internal_renderer_data_transfer_event_source_identity(session) }
    return borrowed.toString()
}

func internalRendererDataTransferEventSourceId(session: UInt64): Int64 {
    return unsafe { cjgui_internal_renderer_data_transfer_event_source_id(session) }
}

func internalRendererDataTransferEventExpectedOwnerVersion(session: UInt64): Int64 {
    return unsafe { cjgui_internal_renderer_data_transfer_event_expected_owner_version(session) }
}

func internalRendererDataTransferEventDeliveryOrdinal(session: UInt64): UInt64 {
    return unsafe { cjgui_internal_renderer_data_transfer_event_delivery_ordinal(session) }
}

@When[os == "Linux"]
func internalRendererDropCanDispatch(session: UInt64, eventId: UInt64, sourceKind: String): Bool {
    if (sourceKind != "external_drop" && sourceKind != "local_file_url") { return true }
    return unsafe { cjgui_internal_renderer_linux_drop_ready(session, eventId) != 0 }
}

@When[os != "Linux"]
func internalRendererDropCanDispatch(_session: UInt64, _eventId: UInt64, _sourceKind: String): Bool { return true }

@When[os == "Linux"]
func internalRendererFinishDrop(session: UInt64, eventId: UInt64, accepted: Bool): Unit {
    unsafe { cjgui_internal_renderer_linux_finish_drop(session, eventId, if (accepted) { 1u8 } else { 0u8 }) }
}

@When[os != "Linux"]
func internalRendererFinishDrop(_session: UInt64, _eventId: UInt64, _accepted: Bool): Unit {}

@When[os == "Linux"]
func internalRendererTextCopyUsesProvider(): Bool { return true }

@When[os != "Linux"]
func internalRendererTextCopyUsesProvider(): Bool { return false }

@When[os == "Linux"]
func internalRendererPublishTextCopy(session: UInt64, eventId: UInt64, text: String): Bool {
    let payload = unsafe { LibC.mallocCString(text) }
    var published = false
    try (resource = payload.asResource()) {
        published = unsafe {
            cjgui_internal_renderer_linux_publish_text_copy(session, eventId, resource.value, UInt32(text.size)) != 0
        }
    }
    return published
}

@When[os != "Linux"]
func internalRendererPublishTextCopy(_session: UInt64, _eventId: UInt64, _text: String): Bool { return false }

func internalRendererDataTransferEventBinary(session: UInt64, eventId: UInt64,
    maximumBytes!: UInt32 = 512u32 * 1024u32): ?Array<Byte> {
    if (eventId == 0u64) { return None }
    let length = unsafe { cjgui_internal_renderer_data_transfer_event_binary_size(session, eventId) }
    if (length == 0u32 || length > maximumBytes) { return None }
    let bytes = Array<Byte>(Int64(length), repeat: 0)
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let handle = acquireArrayRawData(bytes)
        status = cjgui_internal_renderer_copy_data_transfer_event_binary(
            session, eventId, handle.pointer, length)
        releaseArrayRawData(handle)
    }
    return if (status == CJGUI_INTERNAL_RENDERER_OK) { Some(bytes) } else { None }
}
