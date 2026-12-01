package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererClaimInstalledRange(session: UInt64, node: UInt64, resource: Int64,
    binding: UInt64, scene: UInt64): (Bool, ?InternalRendererInstalledRangeClaim) { (false, None) }

func internalRendererConfigureComposableScene(session: UInt64, projectionVersion: UInt64, nodeCount: UInt32): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_configure_composable_scene(session, projectionVersion, nodeCount) }
    return status
}

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_prepare_frame_resources(session: UInt64, request: UInt64,
        deadlineNs: UInt64, outReady: CPointer<UInt32>): Int32
}

@When[os == "macOS"]
func internalRendererPrepareFrameResources(session: UInt64, request: UInt64,
    deadlineNs: UInt64): (Int32, Bool) {
    var ready = 0u32
    let status = unsafe { cjgui_internal_renderer_prepare_frame_resources(session, request, deadlineNs, inout ready) }
    return (status, ready == 1u32)
}

@When[os != "macOS"]
func internalRendererPrepareFrameResources(session: UInt64, request: UInt64,
    deadlineNs: UInt64): (Int32, Bool) { (CJGUI_INTERNAL_RENDERER_OK, true) }

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_reserve_composable_drawable(session: UInt64, preparationId: UInt64,
        projectionVersion: UInt64, outReady: CPointer<UInt32>): Int32
}

@When[os == "macOS"]
func internalRendererReserveComposableDrawable(session: UInt64, preparationId: UInt64,
    projectionVersion: UInt64): (Int32, Bool) {
    var ready = 0u32
    let status = unsafe { cjgui_internal_renderer_reserve_composable_drawable(
        session, preparationId, projectionVersion, inout ready) }
    return (status, ready == 1u32)
}

@When[os != "macOS"]
func internalRendererReserveComposableDrawable(session: UInt64, preparationId: UInt64,
    projectionVersion: UInt64): (Int32, Bool) { (CJGUI_INTERNAL_RENDERER_OK, true) }

// A promoted candidate no longer has nativeBegun, but can still own the
// drawable request/lease while staged. Native cancellation checks the exact
// preparation identity; other backends keep their existing resource contract.
@When[os == "macOS"]
func internalRendererCancelComposableDrawable(session: UInt64, preparationId: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_cancel_composable_preparation(session, preparationId) }
}

@When[os != "macOS"]
func internalRendererCancelComposableDrawable(session: UInt64, preparationId: UInt64): Int32 {
    return CJGUI_INTERNAL_RENDERER_OK
}

// Package-private owned scratch bridge; no native object escapes this module.
func internalRendererBeginComposablePreparation(session: UInt64, preparationId: UInt64,
    baseSceneVersion: UInt64, projectionVersion: UInt64, nodeCount: UInt32): Int32 {
    return unsafe { cjgui_internal_renderer_begin_composable_preparation(session, preparationId,
        baseSceneVersion, projectionVersion, nodeCount) }
}

func internalRendererAdvanceComposablePreparation(session: UInt64, preparationId: UInt64,
    deadlineNs: UInt64): (Int32, Bool) {
    var ready: UInt32 = 0u32
    let status = unsafe { cjgui_internal_renderer_advance_composable_preparation(
        session, preparationId, deadlineNs, inout ready) }
    return (status, ready == 1u32)
}

func internalRendererPromoteComposablePreparation(session: UInt64, preparationId: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_promote_composable_preparation(session, preparationId) }
}

func internalRendererCancelComposablePreparation(session: UInt64, preparationId: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_cancel_composable_preparation(session, preparationId) }
}

// 私有准备与有界退休的诊断标量。字段码与 Windows 侧调试入口一致；没有这份
// 计数的平台读回 0，不伪装成“已回收”。
@When[os == "Windows"]
func internalRendererPreparationDiagnosticScalar(session: UInt64, field: UInt32): UInt64 {
    return unsafe { cjgui_internal_renderer_debug_preparation_scalar(session, field) }
}

@When[os != "Windows"]
func internalRendererPreparationDiagnosticScalar(session: UInt64, field: UInt32): UInt64 {
    return 0u64
}

// Windows and Linux draw the frozen scene value without an AppKit text proxy.
// Preserve controls input continuity; it must not omit the displayed bytes.
@When[os == "Windows" || os == "Linux"]
func internalRendererComposableDisplayValue(value: String, preserve: Bool): String {
    // preserve 的连续性提示由 nativeNode.preservesActiveLocalText 承载，
    // 不靠"把正文变成空串"这种代理协议编码来表达。
    let _ = preserve
    return value
}

@When[os != "Windows" && os != "Linux"]
func internalRendererComposableDisplayValue(value: String, preserve: Bool): String {
    return if (preserve) { "" } else { value }
}

func internalRendererPrepareComposableNode(session: UInt64, preparationId: UInt64, nodeIndex: UInt32,
    node: CjguiInternalRendererComposableNode, geometry: CjguiInternalRendererComposableGeometry,
    label: String, value: String, semanticId: String, semanticBindingKey: String, semanticRowKey: String,
    semanticParentRowKey: String, semanticLabel: String, encodedRuns: String): Int32 {
    var mutableNode = node
    var mutableGeometry = geometry
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    let preparedCString0 = unsafe { LibC.mallocCString(label) }
    let preparedCString1 = unsafe { LibC.mallocCString(value) }
    let preparedCString2 = unsafe { LibC.mallocCString(semanticId) }
    let preparedCString3 = unsafe { LibC.mallocCString(semanticBindingKey) }
    let preparedCString4 = unsafe { LibC.mallocCString(semanticRowKey) }
    let preparedCString5 = unsafe { LibC.mallocCString(semanticParentRowKey) }
    let preparedCString6 = unsafe { LibC.mallocCString(semanticLabel) }
    let preparedCString7 = unsafe { LibC.mallocCString(encodedRuns) }
    try (preparedStringResource0 = preparedCString0.asResource()) {
        try (preparedStringResource1 = preparedCString1.asResource()) {
            try (preparedStringResource2 = preparedCString2.asResource()) {
                try (preparedStringResource3 = preparedCString3.asResource()) {
                    try (preparedStringResource4 = preparedCString4.asResource()) {
                        try (preparedStringResource5 = preparedCString5.asResource()) {
                            try (preparedStringResource6 = preparedCString6.asResource()) {
                                try (preparedStringResource7 = preparedCString7.asResource()) {
                                    unsafe { status = cjgui_internal_renderer_prepare_composable_node(session, preparationId, nodeIndex,
                                        inout mutableNode, inout mutableGeometry, preparedStringResource0.value, preparedStringResource1.value, preparedStringResource2.value, preparedStringResource3.value,
                                        preparedStringResource4.value, preparedStringResource5.value, preparedStringResource6.value, preparedStringResource7.value) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    return status
}

@When[os == "macOS"]
func internalRendererPreparedImagesSupported(): Bool { return true }

@When[os != "macOS"]
func internalRendererPreparedImagesSupported(): Bool { return false }

@When[os == "macOS"]
func internalRendererPrepareComposableImageResource(session: UInt64, preparation: UInt64, index: UInt32,
    path: String, identity: String, version: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    let p = unsafe { LibC.mallocCString(path) }
    try (pr = p.asResource()) {
        let i = unsafe { LibC.mallocCString(identity) }
        try (ir = i.asResource()) {
            status = unsafe { cjgui_internal_renderer_prepare_composable_image_node_resource(session, preparation,
                index, pr.value, ir.value, version) }
        }
    }
    return status
}

@When[os != "macOS"]
func internalRendererPrepareComposableImageResource(session: UInt64, preparation: UInt64, index: UInt32,
    path: String, identity: String, version: UInt64): Int32 { return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED }

@When[os == "macOS" || os == "Windows"]
func internalRendererPrepareComposableNodeBatch(session: UInt64, preparationId: UInt64, firstIndex: UInt32,
    nodes: Array<CjguiInternalRendererComposableNode>, geometry: Array<CjguiInternalRendererComposableGeometry>,
    strings: Array<String>, deadlineNs: UInt64): (Int32, UInt32) {
    if (nodes.size <= 0 || nodes.size > 8 || geometry.size != nodes.size || strings.size != nodes.size * 8) {
        return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0u32)
    }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    var copied: UInt32 = 0
    let nativeNodes = unsafe { LibC.malloc<CjguiInternalRendererComposableNode>(count: nodes.size) }
    try (nodeMemory = nativeNodes.asResource()) {
    let nativeGeometry = unsafe { LibC.malloc<CjguiInternalRendererComposableGeometry>(count: nodes.size) }
    try (geometryMemory = nativeGeometry.asResource()) {
    let nativeStrings = unsafe { LibC.malloc<CString>(count: strings.size) }
    try (stringMemory = nativeStrings.asResource()) {
    var filledStrings: Int64 = 0
    try {
        for (i in 0..nodes.size) {
            unsafe { nativeNodes.write(i, nodes[i]); nativeGeometry.write(i, geometry[i]) }
        }
        for (text in strings) {
            let value = unsafe { LibC.mallocCString(text) }
            unsafe { nativeStrings.write(filledStrings, value) }
            filledStrings += 1
        }
        status = unsafe { cjgui_internal_renderer_prepare_composable_node_batch(session, preparationId,
            firstIndex, UInt32(nodes.size), nativeNodes, nativeGeometry, nativeStrings, deadlineNs, inout copied) }
    } finally {
        for (i in 0..filledStrings) { unsafe { LibC.free(nativeStrings.read(i)) } }
    }
    }
    }
    }
    return (status, copied)
}

// Linux 与本阶段无私有准备图的平台共用这一份**真实实现**（逐节点 scalar 调用 +
// 同一个绝对 deadline 预算），不是空兜底。Linux 的落点是显式的：见审计文档 §3.3
// 对「足够 / 不足」的逐项核实结论。要拿到批量桥必须由 native 实现
// cjgui_internal_renderer_prepare_composable_node_batch。
func internalRendererPrepareComposableNodeBatchScalar(session: UInt64, preparationId: UInt64, firstIndex: UInt32,
    nodes: Array<CjguiInternalRendererComposableNode>, geometry: Array<CjguiInternalRendererComposableGeometry>,
    strings: Array<String>, deadlineNs: UInt64): (Int32, UInt32) {
    if (nodes.size <= 0 || nodes.size > 8 || geometry.size != nodes.size || strings.size != nodes.size * 8) {
        return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0u32)
    }
    var copied: UInt32 = 0
    for (i in 0..nodes.size) {
        if (deadlineNs != 0u64 &&
            unsafe { cjgui_internal_renderer_owner_clock_ns() } >= deadlineNs) { break }
        let s = i * 8
        let status = internalRendererPrepareComposableNode(session, preparationId, firstIndex + UInt32(i),
            nodes[i], geometry[i], strings[s], strings[s + 1], strings[s + 2], strings[s + 3], strings[s + 4],
            strings[s + 5], strings[s + 6], strings[s + 7])
        if (status != CJGUI_INTERNAL_RENDERER_OK) { return (status, copied) }
        copied += 1u32
    }
    return (CJGUI_INTERNAL_RENDERER_OK, copied)
}

@When[os == "Linux"]
func internalRendererPrepareComposableNodeBatch(session: UInt64, preparationId: UInt64, firstIndex: UInt32,
    nodes: Array<CjguiInternalRendererComposableNode>, geometry: Array<CjguiInternalRendererComposableGeometry>,
    strings: Array<String>, deadlineNs: UInt64): (Int32, UInt32) {
    return internalRendererPrepareComposableNodeBatchScalar(session, preparationId, firstIndex, nodes, geometry,
        strings, deadlineNs)
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererPrepareComposableNodeBatch(session: UInt64, preparationId: UInt64, firstIndex: UInt32,
    nodes: Array<CjguiInternalRendererComposableNode>, geometry: Array<CjguiInternalRendererComposableGeometry>,
    strings: Array<String>, deadlineNs: UInt64): (Int32, UInt32) {
    return internalRendererPrepareComposableNodeBatchScalar(session, preparationId, firstIndex, nodes, geometry,
        strings, deadlineNs)
}

@When[os == "macOS" || os == "Windows"]
func internalRendererReuseComposableNodeBatch(session: UInt64, preparationId: UInt64, firstIndex: UInt32,
    nodes: Array<CjguiInternalRendererComposableNode>, geometry: Array<CjguiInternalRendererComposableGeometry>,
    deadlineNs: UInt64): (Int32, UInt32) {
    if (nodes.size <= 0 || nodes.size > 8 || geometry.size != nodes.size) {
        return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0u32)
    }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    var reused: UInt32 = 0
    let nativeNodes = unsafe { LibC.malloc<CjguiInternalRendererComposableNode>(count: nodes.size) }
    try (nodeMemory = nativeNodes.asResource()) {
    let nativeGeometry = unsafe { LibC.malloc<CjguiInternalRendererComposableGeometry>(count: geometry.size) }
    try (geometryMemory = nativeGeometry.asResource()) {
        for (i in 0..nodes.size) {
            unsafe { nativeNodes.write(i, nodes[i]); nativeGeometry.write(i, geometry[i]) }
        }
        status = unsafe { cjgui_internal_renderer_reuse_composable_node_batch(session, preparationId,
            firstIndex, UInt32(nodes.size), nativeNodes, nativeGeometry, deadlineNs, inout reused) }
    }
    }
    return (status, reused)
}

// Linux 的显式落点：可接受的**安全 cache miss**（具名拒绝 + reused 恒 0，
// 不消耗 deadline），调用者回落到有界完整声明上传。见审计文档 §3.3。
@When[os == "Linux"]
func internalRendererReuseComposableNodeBatch(session: UInt64, preparationId: UInt64, firstIndex: UInt32,
    nodes: Array<CjguiInternalRendererComposableNode>, geometry: Array<CjguiInternalRendererComposableGeometry>,
    deadlineNs: UInt64): (Int32, UInt32) {
    (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, 0u32)
}

@When[os != "macOS" && os != "Windows" && os != "Linux"]
func internalRendererReuseComposableNodeBatch(session: UInt64, preparationId: UInt64, firstIndex: UInt32,
    nodes: Array<CjguiInternalRendererComposableNode>, geometry: Array<CjguiInternalRendererComposableGeometry>,
    deadlineNs: UInt64): (Int32, UInt32) {
    (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, 0u32)
}

func internalRendererSetComposableSceneGeometry(session: UInt64, projectionVersion: UInt64,
    nodeIndex: UInt32, geometry: CjguiInternalRendererComposableGeometry): Int32 {
    var mutableGeometry = geometry
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_set_composable_scene_geometry(session, projectionVersion,
            nodeIndex, inout mutableGeometry)
    }
    return status
}

func internalRendererDiscardComposableSceneCandidate(session: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_discard_composable_scene_candidate(session) }
    return status
}

func internalRendererConfigureComposableCommandMenu(session: UInt64, projectionVersion: UInt64, itemCount: UInt32): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_configure_composable_command_menu(session, projectionVersion, itemCount) }
    return status
}

func internalRendererSetComposableCommandMenuItem(
    session: UInt64,
    itemIndex: UInt32,
    commandId: String,
    title: String,
    menuGroup: String,
    shortcut: String,
    menuSection: UInt32,
    focusScope: UInt64,
    enabled: Bool,
    checked: Bool,
    presentationOnly: Bool
): Int32 {
    let cCommandId = unsafe { LibC.mallocCString(commandId) }
    let cTitle = unsafe { LibC.mallocCString(title) }
    let cMenuGroup = unsafe { LibC.mallocCString(menuGroup) }
    let cShortcut = unsafe { LibC.mallocCString(shortcut) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (commandIdResource = cCommandId.asResource()) {
        try (titleResource = cTitle.asResource()) {
            try (menuGroupResource = cMenuGroup.asResource()) {
                try (shortcutResource = cShortcut.asResource()) {
                    unsafe {
                        status = cjgui_internal_renderer_set_composable_command_menu_item(
                            session,
                            itemIndex,
                            commandIdResource.value,
                            titleResource.value,
                            menuGroupResource.value,
                            shortcutResource.value,
                            menuSection,
                            focusScope,
                            if (enabled) {
                                1u8
                            } else {
                                0u8
                            },
                            if (checked) {
                                1u8
                            } else {
                                0u8
                            },
                            if (presentationOnly) {
                                1u8
                            } else {
                                0u8
                            }
                        )
                    }
                }
            }
        }
    }
    return status
}

func internalRendererCommitComposableCommandMenu(session: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_commit_composable_command_menu(session) }
    return status
}

func internalRendererSetComposableSceneNode(
    session: UInt64,
    nodeIndex: UInt32,
    node: CjguiInternalRendererComposableNode,
    label: String,
    value: String,
    semanticId: String,
    imageResourcePath: String,
    imageResourceId: String,
    imageResourceVersion: Int64,
    imageTransferOffer!: ?CjguiSharedOperationTransferOffer = None
): Int32 {
    var mutableNode = node
    let cLabel = unsafe { LibC.mallocCString(label) }
    let cValue = unsafe { LibC.mallocCString(value) }
    let cSemanticId = unsafe { LibC.mallocCString(semanticId) }
    let cImageResourcePath = unsafe { LibC.mallocCString(imageResourcePath) }
    let cImageResourceId = unsafe { LibC.mallocCString(imageResourceId) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (labelResource = cLabel.asResource()) {
        try (valueResource = cValue.asResource()) {
            try (semanticIdResource = cSemanticId.asResource()) {
                try (imageResource = cImageResourcePath.asResource()) {
                    try (imageResourceIdResource = cImageResourceId.asResource()) {
                        let boundedVersion = if (imageResourceVersion < 0) {
                            0u64
                        } else {
                            UInt64(imageResourceVersion)
                        }
                        if (let Some(offer) <- imageTransferOffer) {
                            let bytes = offer.binaryBytes()
                            if (bytes.size <= 0 || bytes.size > 512 * 1024) {
                                status = CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED
                            } else {
                                unsafe {
                                    let handle = acquireArrayRawData(bytes)
                                    status = cjgui_internal_renderer_set_composable_scene_node_bytes(
                                        session, nodeIndex, inout mutableNode, labelResource.value,
                                        valueResource.value, imageResource.value, imageResourceIdResource.value,
                                        boundedVersion, handle.pointer, UInt32(bytes.size))
                                    releaseArrayRawData(handle)
                                }
                            }
                        } else {
                            unsafe {
                                status = cjgui_internal_renderer_set_composable_scene_node(
                                    session, nodeIndex, inout mutableNode, labelResource.value,
                                    valueResource.value, imageResource.value, imageResourceIdResource.value,
                                    boundedVersion)
                            }
                        }
                        unsafe {
                            // The accepted semantic identity is staged only with the
                            // node it addresses; a later AX read then has the exact
                            // instance address instead of a caption guess.
                            if (status == CJGUI_INTERNAL_RENDERER_OK) {
                                status = cjgui_internal_renderer_set_composable_node_semantic_identity(
                                    session,
                                    nodeIndex,
                                    semanticIdResource.value
                                )
                            }
                        }
                    }
                }
            }
        }
    }
    return status
}

@When[os != "macOS"]
func internalRendererSetComposableSceneBatch(session: UInt64, projectionVersion: UInt64, firstIndex: UInt32,
    nodes: ArrayList<CjguiInternalRendererComposableNode>, nodeSlots: ArrayList<UInt32>,
    imageVersions: ArrayList<UInt64>, geometry: ArrayList<CjguiInternalRendererComposableGeometry>,
    flags: ArrayList<UInt32>, stringBases: ArrayList<UInt32>, strings: ArrayList<String>,
    byteOffsets: ArrayList<UInt32>, byteLengths: ArrayList<UInt32>, bytes: ArrayList<Byte>,
    deadlineNs: UInt64): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererSceneTransferEntryCount(): UInt64 {
    return unsafe { cjgui_internal_renderer_scene_transfer_entry_count() }
}

@When[os != "macOS"]
func internalRendererSceneTransferEntryCount(): UInt64 { return 0u64 }

/// A1：查询一张已登记票据的终态。只读，不 configure/build/提交。
func internalRendererQueryPresent(session: UInt64, ticketId: UInt64): InternalRendererPresentReceipt {
    var receipt = CjguiInternalRendererPresentReceipt()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_query_present(session, ticketId, inout receipt) }
    return InternalRendererPresentReceipt(status, receipt.ticketId, receipt.projectionVersion, receipt.decision,
        receipt.terminalStatus, receipt.observation.frameIndex, receipt.observation.contentsScale,
        receipt.resyncRequired != 0u8, receipt.settled != 0u8)
}

/// A1：确认回执（幂等）。只回收回执并开放下一次提交，不推进帧号。
func internalRendererAcknowledgePresent(session: UInt64, ticketId: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_acknowledge_present(session, ticketId) }
    return status
}

// Package-only deterministic pending seam. The normal macOS sidecar returns
// INTERNAL_ERROR; only an explicitly compiled testing sidecar can defer a
// staged native commit and issue a real ticket.
func internalRendererTestHoldNextComposablePresent(session: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_test_hold_next_composable_present(session) }
    return status
}

func internalRendererTestResolvePendingComposablePresent(session: UInt64): Int32 {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_test_resolve_pending_composable_present(session) }
    return status
}

/// A1：票据取证计数（测试/验证用）。查询失败时 available=false，不伪造事实。
func internalRendererPresentTicketStats(session: UInt64): InternalRendererTicketStats {
    var stats = CjguiInternalRendererPresentTicketStats()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_present_ticket_stats(session, inout stats) }
    if (status != CJGUI_INTERNAL_RENDERER_OK || stats.available == 0u8) {
        return InternalRendererTicketStats(0, 0, 0, 0, 0, 0, 0, 0, false)
    }
    return InternalRendererTicketStats(stats.nextTicketId, stats.unackedTicketId, stats.acceptedCount,
        stats.rejectedCount, stats.queryCount, stats.ackCount, stats.duplicateSettlementCount, stats.destroyRefusedCount,
        true)
}

// Optional platform projection. Other platforms retain common semanticHelp but
// do not currently transport it to native accessibility services.
@When[os == "macOS"]
func internalRendererSetComposableSemanticHelp(session: UInt64, preparationId: UInt64,
    nodeIndex: UInt32, help: String): Int32 {
    let value = unsafe { LibC.mallocCString(help) }
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (resource = value.asResource()) {
        status = unsafe { cjgui_internal_renderer_set_composable_node_semantic_help(
            session, preparationId, nodeIndex, resource.value) }
    }
    return status
}

@When[os != "macOS"]
func internalRendererSetComposableSemanticHelp(session: UInt64, preparationId: UInt64,
    nodeIndex: UInt32, help: String): Int32 { return CJGUI_INTERNAL_RENDERER_OK }

// Borrowed synchronous transport, with one bounded scratch packet. The
// declaration visitor adds no managed object/array per source node.
@When[os == "macOS"]
func internalRendererSetComposableTextRunsBatch(session: UInt64, projectionVersion: UInt64,
    count: Int64, emitAll: ((UInt64, String) -> Unit) -> Unit): Int32 {
    if (count <= 0) { return CJGUI_INTERNAL_RENDERER_OK }
    let capacity = min(1024, count)
    let ids = unsafe { LibC.malloc<UInt64>(count: capacity) }
    var result = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    try (idMemory = ids.asResource()) {
    let strings = unsafe { LibC.malloc<CString>(count: capacity) }
    try (stringMemory = strings.asResource()) {
        // filled slots, first status, total emitted. One temporary cursor only;
        // Cangjie closures do not capture mutable local variables.
        let cursor: Array<Int64> = [0, 0, 0]
        try {
            emitAll({ id, encoded =>
                if (cursor[1] == 0) {
                    let pointer = unsafe { LibC.mallocCString(encoded) }
                    unsafe { ids.write(cursor[0], id); strings.write(cursor[0], pointer) }
                    cursor[0] += 1; cursor[2] += 1
                    if (cursor[0] == capacity) {
                        cursor[1] = Int64(unsafe { cjgui_internal_renderer_set_composable_text_runs_batch(
                            session, projectionVersion, UInt32(cursor[0]), ids, strings) })
                        for (i in 0..cursor[0]) { unsafe { LibC.free(strings.read(i)) } }
                        cursor[0] = 0
                    }
                }
            })
            result = Int32(cursor[1])
            if (result == CJGUI_INTERNAL_RENDERER_OK && cursor[2] != count) {
                result = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
            }
            if (result == CJGUI_INTERNAL_RENDERER_OK && cursor[0] > 0) {
                result = unsafe { cjgui_internal_renderer_set_composable_text_runs_batch(
                    session, projectionVersion, UInt32(cursor[0]), ids, strings) }
            }
        } finally {
            for (i in 0..cursor[0]) { unsafe { LibC.free(strings.read(i)) } }
        }
    }
    }
    return result
}

@When[os != "macOS"]
func internalRendererSetComposableTextRunsBatch(session: UInt64, projectionVersion: UInt64,
    count: Int64, emitAll: ((UInt64, String) -> Unit) -> Unit): Int32 {
    let result: Array<Int64> = [0, 0]
    emitAll({ id, encoded =>
        if (result[0] == 0) {
            result[0] = Int64(internalRendererSetComposableTextRuns(session, id, encoded))
            result[1] += 1
        }
    })
    if (result[0] == 0 && result[1] != count) { return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR }
    return Int32(result[0])
}
