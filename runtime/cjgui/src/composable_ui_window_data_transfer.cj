package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

/// Optional notification for a rejected installed-text paste. This callback
/// never carries a replacement and grants no edit authority.
public interface CjguiComposableUiTextPasteRejectionProvider {
    func rejectTextPasteCapacity(windowIdentity: String, ownerResourceId: Int64, ownerVersion: Int64): Bool
}

// Accepted transfer declarations follow the same scene lifecycle as
// input/command bindings. They are replaceable values, never an owner
// cache or a retained native pasteboard/drag object.
class CjguiWindowDataTransferState {
    private var dataTransferBindings: ArrayList<CjguiComposableUiDataTransferBinding>
    private var transferBindingHistory: ArrayList<CjguiComposableUiDataTransferBinding>
    private var lastTransferOfferDigest: String
    private var lastTransferRejectionReason: String
    private var nextDataTransferBindingEpoch: UInt64 = 0u64

    init() {
        this.dataTransferBindings = ArrayList<CjguiComposableUiDataTransferBinding>()
        this.transferBindingHistory = ArrayList<CjguiComposableUiDataTransferBinding>()
        this.lastTransferOfferDigest = ""
        this.lastTransferRejectionReason = ""
    }

    // Read points borrow the accepted arrays; they are the same values native
    // staging and equality checks already consumed every accepted frame.
    func acceptedBindings(): ArrayList<CjguiComposableUiDataTransferBinding> {
        return dataTransferBindings
    }
    func bindingHistory(): ArrayList<CjguiComposableUiDataTransferBinding> {
        return transferBindingHistory
    }
    func lastOfferDigest(): String {
        return lastTransferOfferDigest
    }
    func lastRejectionReason(): String {
        return lastTransferRejectionReason
    }
    func matchesAcceptedBindings(candidate: ArrayList<CjguiComposableUiDataTransferBinding>): Bool {
        return sameDataTransferBindings(candidate, dataTransferBindings)
    }
    private func dataTransferProvider(controller: CjguiComposableUiController): ?CjguiComposableUiDataTransferProvider {
        return controller as CjguiComposableUiDataTransferProvider
    }
    private func nativeDataTransferFormat(format: CjguiSharedOperationTransferFormat): String {
        return if (format.kind == "UTF8_TEXT") {
            "text/plain"
        } else {
            format.identifier
        }
    }
    private func dataTransferEpochFor(declaration: CjguiComposableUiDataTransferDeclaration,
        node: CjguiComposableUiLayoutNode, nativeFormat: String): UInt64 {
        for (accepted in dataTransferBindings) {
            if (accepted.declaration.semanticId == declaration.semanticId &&
                accepted.declaration.role == declaration.role &&
                accepted.declaration.receiverIncarnation == declaration.receiverIncarnation &&
                accepted.nativeFormat == nativeFormat && accepted.node.nodeId == node.nodeId &&
                accepted.node.resourceId == node.resourceId && accepted.node.nodeKind == node.nodeKind &&
                (nativeFormat != CJGUI_LOCAL_IMAGE_BATCH_FORMAT || accepted.node.value == node.value)) {
                return accepted.bindingEpoch
            }
        }
        if (nextDataTransferBindingEpoch >= 0xFFFFFFFFFFFFFFFEu64) { return 0u64 }
        nextDataTransferBindingEpoch += 1u64
        return nextDataTransferBindingEpoch
    }
    private func canReceiveDataTransfer(node: CjguiComposableUiLayoutNode,
        declaration: CjguiComposableUiDataTransferDeclaration): Bool {
        return node.canReceiveInput() || (declaration.format.identifier == CJGUI_LOCAL_IMAGE_BATCH_FORMAT &&
            node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && node.isEnabled && !node.isReadOnly &&
            node.style.pointerInteractive)
    }
    func bindingsFor(scene: CjguiComposableUiScene,
        controller: CjguiComposableUiController): ?ArrayList<CjguiComposableUiDataTransferBinding> {
        if (let Some(provider) <- dataTransferProvider(controller)) {
            let declarations = provider.dataTransferDeclarations()
            if (declarations.size > 128) {
                return None
            }
            let bindings = ArrayList<CjguiComposableUiDataTransferBinding>()
            if (declarations.isEmpty()) {
                return Some(bindings)
            }
            // nodes() is a detached scene snapshot. Keep one for this pure
            // binding scan; taking it for each loop bound and indexed read
            // would copy the whole scene twice for every visited node.
            let nodes = scene.nodes()
            var declarationIndex: Int64 = 0
            while (declarationIndex < declarations.size) {
                let declaration = declarations[declarationIndex]
                if (!declaration.isValid()) {
                    return None
                }
                let nativeFormat = nativeDataTransferFormat(declaration.format)
                if (declaration.matchesAllNodes) {
                    for (node in nodes) {
                        if (node.semanticId != declaration.semanticId ||
                            !canReceiveDataTransfer(node, declaration) || bindings.size >= 128) { continue }
                        let version = provider.dataTransferOwnerVersion(node)
                        let epoch = dataTransferEpochFor(declaration, node, nativeFormat)
                        if (version >= 0 && epoch != 0u64) {
                            bindings.add(CjguiComposableUiDataTransferBinding(declaration, node, nativeFormat,
                                epoch, version))
                        }
                    }
                    declarationIndex += 1
                    continue
                }
                if (nativeFormat != "text/plain" && nativeFormat != "image/png" &&
                    !nativeFormat.startsWith("application/") &&
                    !nativeFormat.startsWith("cjgui.")) {
                    return None
                }
                var matching = CjguiComposableUiLayoutNode.missing()
                var nodeIndex: Int64 = 0
                while (nodeIndex < nodes.size) {
                    let candidate = nodes[nodeIndex]
                    if (candidate.semanticId == declaration.semanticId) {
                        if (matching.nodeId >= 0) {
                            return None
                        }
                        matching = candidate
                    }
                    nodeIndex += 1
                }
                // A declaration stays part of its controller's stable offer
                // even while a control is disabled. That is an ordinary
                // unavailable endpoint, not a malformed candidate scene:
                // omit it from this native generation so neither paste nor
                // drop can reach its owner, while unrelated controls keep
                // their accepted projection.
                if (matching.nodeId < 0) {
                    return None
                }
                if (!matching.isEnabled) {
                    declarationIndex += 1
                    continue
                }
                if (!canReceiveDataTransfer(matching, declaration)) {
                    return None
                }
                var prior: Int64 = 0
                while (prior < bindings.size) {
                    let existing = bindings[prior]
                    if (existing.node.nodeId == matching.nodeId && existing.node.resourceId == matching.resourceId &&
                        existing.declaration.role == declaration.role && existing.nativeFormat == nativeFormat) {
                        return None
                    }
                    prior += 1
                }
                let epoch = dataTransferEpochFor(declaration, matching, nativeFormat)
                if (epoch == 0u64) { return None }
                let ownerVersion = if (declaration.role == "TARGET") {
                    provider.dataTransferOwnerVersion(matching)
                } else { -1 }
                if ((declaration.localPngFileAllowed || nativeFormat == CJGUI_LOCAL_IMAGE_BATCH_FORMAT) &&
                    ownerVersion < 0) { return None }
                bindings.add(CjguiComposableUiDataTransferBinding(declaration, matching, nativeFormat, epoch,
                    ownerVersion))
                declarationIndex += 1
            }
            return Some(bindings)
        }
        return Some(ArrayList<CjguiComposableUiDataTransferBinding>())
    }
    /// Interaction-only presentation changes may advance the native scene
    /// version without asking the application to build a new offer. Rebind the
    /// last accepted declarations to their new layout nodes so native never
    /// retains a pre-paint node identity or payload by accident.
    func bindingsForAcceptedScene(scene: CjguiComposableUiScene): ?ArrayList<CjguiComposableUiDataTransferBinding> {
        let bindings = ArrayList<CjguiComposableUiDataTransferBinding>()
        let nodes = scene.nodes()
        for (accepted in dataTransferBindings) {
            var matching = CjguiComposableUiLayoutNode.missing()
            for (candidate in nodes) {
                if (candidate.semanticId == accepted.declaration.semanticId &&
                    (!accepted.declaration.matchesAllNodes || candidate.nodeId == accepted.node.nodeId)) {
                    if (matching.nodeId >= 0) {
                        return None
                    }
                    matching = candidate
                }
            }
            // Interaction-only repaint may disable a previously staged
            // endpoint. Rebind the surviving declarations only; keeping the
            // old native item would turn a disabled target into a stale
            // receiver, while rejecting the entire repaint would make normal
            // availability state a window failure.
            if (matching.nodeId < 0 && accepted.declaration.matchesAllNodes) { continue }
            if (matching.nodeId < 0) { return None }
            if (!matching.isEnabled) {
                continue
            }
            if (!canReceiveDataTransfer(matching, accepted.declaration)) {
                return None
            }
            let epoch = if (matching.nodeId == accepted.node.nodeId &&
                matching.resourceId == accepted.node.resourceId && matching.nodeKind == accepted.node.nodeKind) {
                accepted.bindingEpoch
            } else {
                dataTransferEpochFor(accepted.declaration, matching, accepted.nativeFormat)
            }
            if (epoch == 0u64) { return None }
            bindings.add(CjguiComposableUiDataTransferBinding(accepted.declaration, matching,
                accepted.nativeFormat, epoch, accepted.expectedOwnerVersion))
        }
        return Some(bindings)
    }
    func sameDataTransferBindings(
        left: ArrayList<CjguiComposableUiDataTransferBinding>,
        right: ArrayList<CjguiComposableUiDataTransferBinding>
    ): Bool {
        if (left.size != right.size) {
            return false
        }
        var index: Int64 = 0
        while (index < left.size) {
            let lhs = left[index]
            let rhs = right[index]
            if (lhs.node.nodeId != rhs.node.nodeId || lhs.node.resourceId != rhs.node.resourceId || lhs.node.nodeKind != rhs
                .node
                .nodeKind || lhs.declaration.semanticId != rhs.declaration.semanticId || lhs.declaration.role != rhs
                .declaration
                .role || lhs.nativeFormat != rhs.nativeFormat || lhs.declaration.format.kind != rhs
                .declaration
                .format
                .kind || lhs.declaration.format.identifier != rhs.declaration.format.identifier ||
                lhs.declaration.format.version != rhs.declaration.format.version ||
                lhs.declaration.format.maximumBytes != rhs.declaration.format.maximumBytes ||
                lhs.declaration.receiverIncarnation != rhs.declaration.receiverIncarnation ||
                lhs.bindingEpoch != rhs.bindingEpoch ||
                lhs.expectedOwnerVersion != rhs.expectedOwnerVersion ||
                lhs.declaration.localPngFileAllowed != rhs.declaration.localPngFileAllowed) {
                return false
            }
            let leftPayload = if (let Some(offer) <- lhs.declaration.offer) {
                if (offer.format.kind == "BINARY") { "${offer.offerIdentity}" } else { offer.payload }
            } else {
                ""
            }
            let rightPayload = if (let Some(offer) <- rhs.declaration.offer) {
                if (offer.format.kind == "BINARY") { "${offer.offerIdentity}" } else { offer.payload }
            } else {
                ""
            }
            if (leftPayload != rightPayload) {
                return false
            }
            index += 1
        }
        return true
    }
    func replaceBindings(bindings: ArrayList<CjguiComposableUiDataTransferBinding>): Unit {
        dataTransferBindings.clear()
        for (binding in bindings) {
            dataTransferBindings.add(binding)
            var recorded = false
            for (prior in transferBindingHistory) {
                if (prior.bindingEpoch == binding.bindingEpoch) { recorded = true; break }
            }
            if (!recorded) {
                transferBindingHistory.add(binding)
                if (transferBindingHistory.size > 256) {
                    let _ = transferBindingHistory.remove(at: 0)
                }
            }
        }
    }
    func stageNative(sessionToken: UInt64,
        bindings: ArrayList<CjguiComposableUiDataTransferBinding>,
        projectionVersion: Int64
    ): Int32 {
        var status = internalRendererConfigureComposableDataTransfer(sessionToken, UInt64(projectionVersion),
            UInt32(bindings.size))
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return status
        }
        var index: Int64 = 0
        while (index < bindings.size) {
            let binding = bindings[index]
            let declaration = binding.declaration
            let node = binding.node
            let role: UInt32 = if (declaration.role == "SOURCE") {
                1u32
            } else {
                2u32
            }
            let payload = if (let Some(offer) <- declaration.offer) {
                offer.payload
            } else {
                ""
            }
            let sourceKind = if (let Some(offer) <- declaration.offer) {
                offer.sourceKind
            } else {
                ""
            }
            let sourceIdentity = if (let Some(offer) <- declaration.offer) {
                offer.sourceIdentity
            } else {
                ""
            }
            let sourceId = if (let Some(offer) <- declaration.offer) {
                offer.sourceId
            } else {
                -1
            }
            status = internalRendererSetComposableDataTransferItem(
                sessionToken,
                UInt32(index),
                CjguiInternalRendererComposableDataTransferItem(
                    nodeId: UInt64(node.nodeId),
                    projectionVersion: UInt64(projectionVersion),
                    resourceId: node.resourceId,
                    nodeKind: UInt32(node.nodeKind),
                    role: role,
                    maximumPayloadBytes: UInt32(declaration.format.maximumBytes),
                    sourceId: sourceId,
                    bindingEpoch: binding.bindingEpoch,
                    expectedOwnerVersion: binding.expectedOwnerVersion,
                    localPngFileAllowed: if (declaration.localPngFileAllowed) { 1u32 } else { 0u32 }
                ),
                binding.nativeFormat,
                payload,
                sourceKind,
                sourceIdentity
            )
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                return status
            }
            if (declaration.role == "SOURCE" && declaration.format.kind == "BINARY") {
                if (let Some(offer) <- declaration.offer) {
                    status = internalRendererSetComposableDataTransferItemBytes(
                        sessionToken, UInt32(index), offer.binaryBytes())
                    if (status != CJGUI_INTERNAL_RENDERER_OK) { return status }
                } else {
                    return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED
                }
            }
            index += 1
        }
        return CJGUI_INTERNAL_RENDERER_OK
    }
    func dataTransferBindingFor(
        node: CjguiComposableUiLayoutNode,
        eventKind: Int64,
        nativeFormat: String,
        bindingEpoch: UInt64
    ): ?CjguiComposableUiDataTransferBinding {
        let role = if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY) {
            "SOURCE"
        } else {
            "TARGET"
        }
        for (binding in dataTransferBindings) {
            if (binding.bindingEpoch == bindingEpoch && binding.declaration.role == role &&
                binding.nativeFormat == nativeFormat && binding.node.nodeId == node
                .nodeId && binding.node.resourceId == node.resourceId && binding.node.nodeKind == node.nodeKind) {
                return Some(binding)
            }
        }
        return None
    }
    // Keep the accepted declaration for this dispatch. Native work after an
    // application callback uses the session that is live at that boundary.
    func dispatch(
        lifetime: CjguiWindowNativeLifetime,
        controller: CjguiComposableUiController,
        node: CjguiComposableUiLayoutNode,
        eventKind: Int64,
        payload: String,
        binaryBytes: ?Array<Byte>,
        nativeFormat: String,
        sourceKind: String,
        sourceIdentity: String,
        sourceId: Int64,
        projectionVersion: Int64,
        bindingEpoch: UInt64,
        capturedOwnerVersion: Int64,
        eventId: UInt64,
        dropTextOffset16: Int64
    ): (CjguiComposableUiDispatchResult, Int32) {
        resetDispatchOutcome()
        if (let Some(provider) <- dataTransferProvider(controller)) {
            if (let Some(binding) <- dataTransferBindingFor(node, eventKind, nativeFormat, bindingEpoch)) {
                if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY) {
                    if (let Some(acceptedOffer) <- binding.declaration.offer) {
                        let offer = if (internalRendererTextCopyUsesProvider() && nativeFormat == "text/plain") {
                            provider.textTransferOffer(node, acceptedOffer)
                        } else { Some(acceptedOffer) }
                        if (let Some(value) <- offer) {
                            if (!value.fitsFormat(binding.declaration.format)) {
                                return (rejectTransfer(provider, node.nodeId, eventKind, "source_offer_invalid"), CJGUI_INTERNAL_RENDERER_OK)
                            }
                            if (internalRendererTextCopyUsesProvider() && nativeFormat == "text/plain" &&
                                !internalRendererPublishTextCopy(lifetime.sessionToken, eventId, value.payload)) {
                                return (rejectTransfer(provider, node.nodeId, eventKind, "clipboard_publish_failed"), CJGUI_INTERNAL_RENDERER_OK)
                            }
                            return (provider.applyDataTransfer(
                                CjguiComposableUiDataTransferEvent(node, eventKind, value, binding.declaration.format,
                                    projectionVersion, bindingEpoch: bindingEpoch, nativeEventId: eventId)), CJGUI_INTERNAL_RENDERER_OK)
                        }
                    }
                } else if (binding.declaration.format.kind == "BINARY") {
                    if (let Some(bytes) <- binaryBytes) {
                        if (let Some(value) <- CjguiSharedOperationTransferOffer.createBinary("COPY",
                            if (sourceKind.size > 0) { sourceKind } else { "external_pasteboard" },
                            if (sourceIdentity.size > 0) { sourceIdentity } else { "macos" },
                            if (sourceId >= 0) { sourceId } else { 0 }, binding.declaration.format, bytes)) {
                            recordOfferDigest(value.contentDigest)
                            if (binding.declaration.format.identifier == CJGUI_LOCAL_IMAGE_BATCH_FORMAT) {
                                if (capturedOwnerVersion < 0 || provider.dataTransferOwnerVersion(node) != capturedOwnerVersion) {
                                    return (rejectTransfer(provider, node.nodeId, eventKind, "owner_version_changed"), CJGUI_INTERNAL_RENDERER_OK)
                                }
                                return (provider.applyDataTransfer(CjguiComposableUiDataTransferEvent(
                                    node, eventKind, value, binding.declaration.format, projectionVersion,
                                    bindingEpoch: bindingEpoch, expectedOwnerVersion: capturedOwnerVersion,
                                    nativeEventId: eventId, dropTextOffset16: dropTextOffset16)), CJGUI_INTERNAL_RENDERER_OK)
                            }
                            if (binding.declaration.format.identifier != "image/png") {
                                return (rejectTransfer(provider, node.nodeId, eventKind, "binary_format_unsupported"), CJGUI_INTERNAL_RENDERER_OK)
                            }
                            let expectedOwnerVersion = if (capturedOwnerVersion >= 0) {
                                capturedOwnerVersion
                            } else { provider.dataTransferOwnerVersion(node) }
                            if (expectedOwnerVersion < 0) {
                                return (rejectTransfer(provider, node.nodeId, eventKind,
                                    "owner_version_unavailable"), CJGUI_INTERNAL_RENDERER_OK)
                            }
                            let prepared = internalRendererPreparePngTransfer(lifetime.sessionToken, value)
                            if (prepared.status != CJGUI_INTERNAL_RENDERER_OK) {
                                let reason = if (prepared.status == CJGUI_INTERNAL_RENDERER_PNG_DIMENSION_EXCEEDED) {
                                    "png_dimension_exceeded"
                                } else if (prepared.status == CJGUI_INTERNAL_RENDERER_PNG_UNSUPPORTED) {
                                    "png_unsupported"
                                } else if (prepared.status == CJGUI_INTERNAL_RENDERER_PNG_DECODE_FAILED) {
                                    "png_decode_failed"
                                } else if (prepared.status == CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED) {
                                    "png_resource_budget_exceeded"
                                } else { "png_invalid" }
                                return (rejectTransfer(provider, node.nodeId, eventKind, reason), CJGUI_INTERNAL_RENDERER_OK)
                            }
                            if (!lifetime.isOpen || dataTransferBindingFor(node, eventKind, nativeFormat,
                                bindingEpoch).isNone()) {
                                let _ = internalRendererFinishPngTransfer(lifetime.sessionToken, value, false)
                                return (rejectTransfer(provider, node.nodeId, eventKind, "stale_target"), CJGUI_INTERNAL_RENDERER_OK)
                            }
                            let dispatched = provider.applyDataTransfer(CjguiComposableUiDataTransferEvent(
                                node, eventKind, value, binding.declaration.format, projectionVersion,
                                imageWidth: Int64(prepared.width), imageHeight: Int64(prepared.height),
                                decodeMicros: Int64(prepared.decodeMicros), bindingEpoch: bindingEpoch,
                                expectedOwnerVersion: expectedOwnerVersion, nativeEventId: eventId))
                            let finishStatus = internalRendererFinishPngTransfer(lifetime.sessionToken, value,
                                dispatched.didApply)
                            return (dispatched, finishStatus)
                        }
                    }
                    return (rejectTransfer(provider, node.nodeId, eventKind, "binary_payload_unavailable"), CJGUI_INTERNAL_RENDERER_OK)
                } else if (let Some(value) <- CjguiSharedOperationTransferOffer.create("COPY",
                    if (sourceKind.size > 0) {
                        sourceKind
                    } else {
                        "external_pasteboard"
                    }, if (sourceIdentity.size > 0) {
                        sourceIdentity
                    } else {
                        "macos"
                    }, if (sourceId >= 0) {
                        sourceId
                    } else {
                        0
                    }, binding.declaration.format, payload)) {
                    let currentOwnerVersion = provider.dataTransferOwnerVersion(node)
                    if (capturedOwnerVersion >= 0 && currentOwnerVersion != capturedOwnerVersion) {
                        return (rejectTransfer(provider, node.nodeId, eventKind, "owner_version_changed"), CJGUI_INTERNAL_RENDERER_OK)
                    }
                    recordOfferDigest(value.contentDigest)
                    return (provider.applyDataTransfer(
                        CjguiComposableUiDataTransferEvent(node, eventKind, value, binding.declaration.format,
                            projectionVersion, bindingEpoch: bindingEpoch,
                            expectedOwnerVersion: if (capturedOwnerVersion >= 0) {
                                capturedOwnerVersion
                            } else { currentOwnerVersion },
                            nativeEventId: eventId, dropTextOffset16: dropTextOffset16)), CJGUI_INTERNAL_RENDERER_OK)
                }
            }
        }
        return (controller.rejectUiEvent(eventKind, node.nodeId), CJGUI_INTERNAL_RENDERER_OK)
    }

    /// Own the complete native transfer-event decision and receipt lifecycle.
    /// The host passes the already-polled event by reference; all callback and
    /// FFI reads still happen here at their original points in the sequence.
    func dispatchPumpEvent(nativeEvent: InternalRendererPumpResult,
        lifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome,
        controller: CjguiComposableUiController,
        transferLedger: CjguiComposableUiTransferLedger): CjguiPumpDataTransferOutcome {
        let eventSessionIdentity = lifetime.windowIdentity
        let deliveryOrdinal = internalRendererDataTransferEventDeliveryOrdinal(lifetime.sessionToken)
        let sourceKind = internalRendererDataTransferEventSourceKind(lifetime.sessionToken)
        if (nativeEvent.eventKind == 54u32 && sourceKind == "owned_text_paste" &&
            internalRendererDataTransferEventFormat(lifetime.sessionToken) == "cjgui.owned-text-paste-status") {
            return this.dispatchTextPasteRejection(nativeEvent, lifetime, controller, transferLedger,
                eventSessionIdentity, deliveryOrdinal, sourceKind)
        }
        let nodeId = Int64(nativeEvent.nodeId)
        let binding = cjguiPumpDataTransferBinding(nativeEvent, nodeId, this, lifetime)
        if (binding.node.nodeId == nodeId) {
            let eventKind = Int64(nativeEvent.eventKind)
            let eventId = nativeEvent.dataTransferEventId
            let dropCompletion = if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_DROP ||
                (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_BEGIN &&
                 Int64(nativeEvent.recordIndex) == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_DROP)) {
                eventId
            } else { 0u64 }
            let capturedOwnerVersion = internalRendererDataTransferEventExpectedOwnerVersion(lifetime.sessionToken)
            let admission = cjguiPumpDataTransferReceipt(nativeEvent, transferLedger, binding.node,
                binding.receiptFormat, eventKind, eventId, dropCompletion, sourceKind,
                capturedOwnerVersion, deliveryOrdinal, lifetime, eventSessionIdentity)
            match (admission) {
                case Consumed =>
                    return CjguiPumpDataTransferOutcome(continuePump: true)
                case NotifyRejection(reason) =>
                    if (let Some(provider) <- dataTransferProvider(controller)) {
                        let _ = provider.rejectDataTransfer(nodeId, eventKind, reason)
                    }
                    return CjguiPumpDataTransferOutcome(continuePump: true, requiresProjection: true)
                case Dispatch => ()
            }
            let binaryBytes: ?Array<Byte> = if ((binding.nativeFormat == "image/png" ||
                binding.nativeFormat == CJGUI_LOCAL_IMAGE_BATCH_FORMAT) && eventKind !=
                CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY) {
                internalRendererDataTransferEventBinary(lifetime.sessionToken, eventId,
                    maximumBytes: if (binding.nativeFormat == CJGUI_LOCAL_IMAGE_BATCH_FORMAT) {
                        UInt32(CJGUI_LOCAL_IMAGE_BATCH_MAX_BYTES)
                    } else { 512u32 * 1024u32 })
            } else { None }
            // 拖入落点：原生在拖放点命中正文并给出 UTF-16 插入偏移，图片批次与文本
            // 共用这一个字段；UInt32.Max 表示没有落点（退回光标/选区）。
            let dropOffset = if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_DROP &&
                (binding.nativeFormat == CJGUI_LOCAL_IMAGE_BATCH_FORMAT ||
                 binding.nativeFormat == "text/plain") &&
                nativeEvent.selectionStart != UInt32.Max) { Int64(nativeEvent.selectionStart) } else { -1 }
            let (dispatch, finishStatus) = try {
                this.dispatch(lifetime, controller, binding.node, eventKind,
                    internalRendererFormEventText(lifetime.sessionToken), binaryBytes, binding.nativeFormat,
                    sourceKind, internalRendererDataTransferEventSourceIdentity(lifetime.sessionToken),
                    internalRendererDataTransferEventSourceId(lifetime.sessionToken),
                    Int64(nativeEvent.projectionVersion), nativeEvent.bindingEpoch,
                    capturedOwnerVersion, eventId, dropOffset)
            } catch (error: Exception) {
                transferLedger.finishDispatch(eventSessionIdentity, eventId)
                transferLedger.settleTransferReceipt(lifetime.windowIdentity, lifetime.isOpen,
                    eventSessionIdentity, eventId, "rejected", "provider_exception", "", None)
                internalRendererFinishDrop(lifetime.sessionToken, dropCompletion, false)
                throw error
            }
            if (finishStatus != CJGUI_INTERNAL_RENDERER_OK) { nativeOutcome.recordStatus(finishStatus) }
            if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY) {
                transferLedger.finishDispatch(eventSessionIdentity, eventId)
                let digest = lastOfferDigest()
                if (let Some(result) <- dispatch.transferResult) {
                    transferLedger.settleTransferReceipt(lifetime.windowIdentity, lifetime.isOpen,
                        eventSessionIdentity, eventId,
                        if (result.applied) { "owner_accepted" } else { "rejected" },
                        result.reason, digest, Some(result))
                } else {
                    transferLedger.settleTransferReceipt(lifetime.windowIdentity, lifetime.isOpen,
                        eventSessionIdentity, eventId, if (dispatch.didApply) {
                            "owner_result_unavailable"
                        } else { "rejected" }, if (dispatch.didApply) {
                            "owner_result_unavailable"
                        } else if (lastRejectionReason().size > 0) {
                            lastRejectionReason()
                        } else { "provider_rejected" }, digest, None)
                }
                let accepted = if (let Some(result) <- dispatch.transferResult) { result.applied } else { false }
                internalRendererFinishDrop(lifetime.sessionToken, dropCompletion, accepted)
            }
            return CjguiPumpDataTransferOutcome(requiresProjection: true, dispatch: Some(dispatch))
        }
        if (nativeEvent.eventKind >= 49u32 && nativeEvent.eventKind <= 54u32 &&
            cjguiPumpDataTransferStaleDelivery(nativeEvent, nodeId, this, transferLedger,
                deliveryOrdinal, lifetime, eventSessionIdentity)) {
            return CjguiPumpDataTransferOutcome(continuePump: true)
        }
        return CjguiPumpDataTransferOutcome(requiresProjection: true,
            dispatch: Some(controller.rejectUiEvent(Int64(nativeEvent.eventKind), nodeId)))
    }

    // The native producer has already checked the exact installed text
    // responder and assigned a normal transfer event ID / delivery ordinal.
    // A rejected text paste has no declared data receiver or payload.
    private func dispatchTextPasteRejection(nativeEvent: InternalRendererPumpResult,
        lifetime: CjguiWindowNativeLifetime, controller: CjguiComposableUiController,
        ledger: CjguiComposableUiTransferLedger, windowIdentity: String, deliveryOrdinal: UInt64,
        sourceKind: String): CjguiPumpDataTransferOutcome {
        let token = lifetime.sessionToken
        let eventId = nativeEvent.dataTransferEventId
        let ownerResourceId = internalRendererDataTransferEventSourceId(token)
        let ownerVersion = internalRendererDataTransferEventExpectedOwnerVersion(token)
        let reason = internalRendererFormEventText(token)
        if (!lifetime.isOpen || nativeEvent.recordIndex != 49u32 || ownerResourceId <= 0 || ownerVersion < 0 ||
            nativeEvent.bindingEpoch == 0u64 || reason != "text_paste_resource_budget") {
            return CjguiPumpDataTransferOutcome(continuePump: true)
        }
        let admission = ledger.beginTransferReceipt(windowIdentity, windowIdentity, eventId, deliveryOrdinal,
            CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_PASTE, CjguiComposableUiLayoutNode.missing(),
            nativeEvent.bindingEpoch, sourceKind, ownerVersion, "queued", format: "cjgui.owned-text-paste-status")
        if (admission != "admitted") {
            return CjguiPumpDataTransferOutcome(continuePump: true)
        }
        ledger.settleTransferReceipt(windowIdentity, lifetime.isOpen, windowIdentity, eventId, "rejected",
            reason, "", None)
        if (let Some(provider) <- (controller as CjguiComposableUiTextPasteRejectionProvider)) {
            let displayed = provider.rejectTextPasteCapacity(windowIdentity, ownerResourceId, ownerVersion)
            return CjguiPumpDataTransferOutcome(continuePump: true, requiresProjection: displayed)
        }
        return CjguiPumpDataTransferOutcome(continuePump: true)
    }

    func resetDispatchOutcome(): Unit {
        lastTransferOfferDigest = ""
        lastTransferRejectionReason = ""
    }

    func recordOfferDigest(digest: String): Unit {
        lastTransferOfferDigest = digest
    }

    func rejectTransfer(provider: CjguiComposableUiDataTransferProvider, nodeId: Int64,
        eventKind: Int64, reason: String): CjguiComposableUiDispatchResult {
        lastTransferRejectionReason = reason
        return provider.rejectDataTransfer(nodeId, eventKind, reason)
    }
}
