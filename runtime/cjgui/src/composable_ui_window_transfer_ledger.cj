package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

// Bounded transfer receipts survive native reopen. Dispatch claims protect the
// synchronous owner call, including when it reenters window teardown.
class CjguiComposableUiTransferLedger {
    private var transferReceipts: ArrayList<CjguiComposableUiTransferReceipt>
    private var transferReceiptTombstones: ArrayList<CjguiComposableUiTransferReceipt>
    private var transferReceiptDispatchClaims: HashMap<String, Bool>
    private var transferReceiptRevision: Int64
    private var transferReceiptRetentionFloor: Int64
    private var transferReceiptLastDeliveryOrdinal: UInt64

    init() {
        this.transferReceipts = ArrayList<CjguiComposableUiTransferReceipt>()
        this.transferReceiptTombstones = ArrayList<CjguiComposableUiTransferReceipt>()
        this.transferReceiptDispatchClaims = HashMap<String, Bool>()
        this.transferReceiptRevision = 0
        this.transferReceiptRetentionFloor = 0
        this.transferReceiptLastDeliveryOrdinal = 0u64
    }

    // Native delivery ordinals start fresh whenever the native session reopens.
    func resetDeliveryOrdinal(): Unit {
        transferReceiptLastDeliveryOrdinal = 0u64
    }

    func beginDispatch(sessionIdentity: String, eventId: UInt64): Bool {
        let dispatchKey = "${sessionIdentity}:${eventId}"
        if (transferReceiptDispatchClaims.get(dispatchKey).isSome()) { return false }
        let _ = transferReceiptDispatchClaims.add(dispatchKey, true)
        return true
    }

    func finishDispatch(sessionIdentity: String, eventId: UInt64): Unit {
        let _ = transferReceiptDispatchClaims.remove("${sessionIdentity}:${eventId}")
    }

    func transferReceipt(sessionIdentity: String, eventId: UInt64): CjguiComposableUiTransferReceiptLookup {
        for (receipt in transferReceipts) {
            if (receipt.windowSessionIdentity == sessionIdentity && receipt.eventId == eventId) {
                return CjguiComposableUiTransferReceiptLookup("found", Some(receipt))
            }
        }
        for (retired in transferReceiptTombstones) {
            if (retired.windowSessionIdentity == sessionIdentity && retired.eventId == eventId) {
                return CjguiComposableUiTransferReceiptLookup("expired", None)
            }
        }
        return CjguiComposableUiTransferReceiptLookup("unknown", None)
    }

    func transferReceiptChanges(sessionIdentity: String, afterRevision: Int64,
        maximum: Int64): CjguiComposableUiTransferReceiptChanges {
        let values = ArrayList<CjguiComposableUiTransferReceipt>()
        let limit = if (maximum < 0) { 0 } else if (maximum > 64) { 64 } else { maximum }
        var cursor = afterRevision
        while (values.size < limit) {
            var next: ?CjguiComposableUiTransferReceipt = None
            for (receipt in transferReceipts) {
                if (receipt.windowSessionIdentity != sessionIdentity || receipt.revision <= cursor) {
                    continue
                }
                if (let Some(prior) <- next) {
                    if (receipt.revision < prior.revision) { next = Some(receipt) }
                } else {
                    next = Some(receipt)
                }
            }
            if (let Some(receipt) <- next) {
                values.add(receipt)
                cursor = receipt.revision
            } else { break }
        }
        let pageRevision = if (values.size >= limit && limit > 0) { cursor } else { transferReceiptRevision }
        return CjguiComposableUiTransferReceiptChanges(pageRevision,
            transferReceiptRetentionFloor, afterRevision < transferReceiptRetentionFloor, values)
    }

    private func sharedTransferReceipt(value: CjguiComposableUiTransferReceipt):
        CjguiSharedOperationTransferReceiptFact {
        return CjguiSharedOperationTransferReceiptFact(value.windowSessionIdentity, value.eventId,
            value.eventKind, value.semanticId, value.nodeId, value.bindingEpoch, value.sourceKind,
            value.format, value.contentDigest, value.state, value.reason,
            value.expectedOwnerVersion, value.ownerAttempted, value.ownerVersionBefore,
            value.ownerVersionAfter, value.acceptedSceneVersion, value.submittedFrameIndex,
            value.revision)
    }

    func transferReceiptPage(sessionIdentity: String, eventId: UInt64):
        CjguiSharedOperationTransferReceiptPage {
        let lookup = transferReceipt(sessionIdentity, eventId)
        let facts = ArrayList<CjguiSharedOperationTransferReceiptFact>()
        if (let Some(value) <- lookup.receipt) { facts.add(sharedTransferReceipt(value)) }
        return CjguiSharedOperationTransferReceiptPage(lookup.state, transferReceiptRevision,
            transferReceiptRetentionFloor, false, facts)
    }

    func transferReceiptChangesPage(sessionIdentity: String, afterRevision: Int64,
        maximum: Int64): CjguiSharedOperationTransferReceiptPage {
        let changes = transferReceiptChanges(sessionIdentity, afterRevision, maximum)
        let facts = ArrayList<CjguiSharedOperationTransferReceiptFact>()
        for (receipt in changes.receipts) { facts.add(sharedTransferReceipt(receipt)) }
        return CjguiSharedOperationTransferReceiptPage("changes", changes.revision,
            changes.retentionFloor, changes.resyncRequired, facts)
    }

    private func receiptIndex(sessionIdentity: String, eventId: UInt64): Int64 {
        var index: Int64 = 0
        while (index < transferReceipts.size) {
            if (transferReceipts[index].windowSessionIdentity == sessionIdentity &&
                transferReceipts[index].eventId == eventId) { return index }
            index += 1
        }
        return -1
    }

    static func isFinal(receipt: CjguiComposableUiTransferReceipt): Bool {
        return receipt.state == "scene_accepted" || receipt.state == "rejected" ||
            receipt.state == "cancelled" || receipt.state == "owner_result_unavailable" ||
            (receipt.state == "owner_accepted" &&
                (receipt.reason == "superseded_before_scene" ||
                 receipt.reason == "target_retired_before_scene" ||
                 receipt.reason == "window_closed_before_scene"))
    }

    private func retireOneFinalTransferReceipt(): Bool {
        var oldestIndex: Int64 = -1
        var oldestRevision: Int64 = 0
        var index: Int64 = 0
        while (index < transferReceipts.size) {
            let value = transferReceipts[index]
            if (isFinal(value) &&
                (oldestIndex < 0 || value.revision < oldestRevision)) {
                oldestIndex = index
                oldestRevision = value.revision
            }
            index += 1
        }
        if (oldestIndex < 0) { return false }
        let retired = transferReceipts.remove(at: oldestIndex)
        transferReceiptTombstones.add(retired)
        if (transferReceiptTombstones.size > 64) { let _ = transferReceiptTombstones.remove(at: 0) }
        if (retired.revision > transferReceiptRetentionFloor) {
            transferReceiptRetentionFloor = retired.revision
        }
        return true
    }

    func beginTransferReceipt(windowSessionIdentity: String, sessionIdentity: String, eventId: UInt64,
        deliveryOrdinal: UInt64, eventKind: Int64,
        node: CjguiComposableUiLayoutNode, bindingEpoch: UInt64, sourceKind: String,
        expectedOwnerVersion: Int64, state: String, format!: String = "image/png"): String {
        if (eventId == 0u64 || sessionIdentity != windowSessionIdentity || deliveryOrdinal == 0u64) {
            return "invalid_delivery"
        }
        if (receiptIndex(sessionIdentity, eventId) >= 0) { return "existing" }
        // The native ordinal is assigned at FIRST dequeue, not at capture:
        // a low eventId can first arrive late from the terminal fallback FIFO.
        if (deliveryOrdinal <= transferReceiptLastDeliveryOrdinal) { return "replayed" }
        transferReceiptLastDeliveryOrdinal = deliveryOrdinal
        var unfinished: Int64 = 0
        for (receipt in transferReceipts) {
            if (!isFinal(receipt)) { unfinished += 1 }
        }
        let refused = unfinished >= 63
        if (transferReceipts.size >= 64 && !retireOneFinalTransferReceipt()) {
            return "capacity_unobservable"
        }
        transferReceiptRevision += 1
        transferReceipts.add(CjguiComposableUiTransferReceipt(sessionIdentity, eventId, eventKind,
            node.semanticId, node.nodeId, bindingEpoch, sourceKind, format, "",
            if (refused) { "rejected" } else { state },
            if (refused) { "receipt_capacity_exceeded" } else { "" },
            expectedOwnerVersion, false, -1, -1, -1, -1, transferReceiptRevision))
        return if (refused) { "capacity_rejected" } else { "admitted" }
    }

    func settleTransferReceipt(windowSessionIdentity: String, isWindowOpen: Bool, sessionIdentity: String, eventId: UInt64,
        state: String, reason: String,
        digest: String, ownerResult: ?CjguiSharedOperationTransferResult): Unit {
        let index = receiptIndex(sessionIdentity, eventId)
        if (index < 0) { return }
        let old = transferReceipts[index]
        if (isFinal(old) || old.state == "owner_accepted") { return }
        let ownerBefore = if (let Some(value) <- ownerResult) { value.versionBefore } else { -1 }
        let ownerAfter = if (let Some(value) <- ownerResult) { value.versionAfter } else { -1 }
        let settledReason = if (state == "owner_accepted" &&
            (sessionIdentity != windowSessionIdentity || !isWindowOpen)) {
            "window_closed_before_scene"
        } else { reason }
        transferReceiptRevision += 1
        transferReceipts[index] = CjguiComposableUiTransferReceipt(old.windowSessionIdentity,
            old.eventId, old.eventKind, old.semanticId, old.nodeId, old.bindingEpoch, old.sourceKind,
            old.format, digest, state, settledReason, old.expectedOwnerVersion, ownerResult.isSome(),
            ownerBefore, ownerAfter, old.acceptedSceneVersion, old.submittedFrameIndex,
            transferReceiptRevision)
    }

    func settleTransferSceneReceipts(windowSessionIdentity: String, bindings: ArrayList<CjguiComposableUiDataTransferBinding>,
        sceneVersion: Int64, frameIndex: Int64): Unit {
        var index: Int64 = 0
        while (index < transferReceipts.size) {
            let old = transferReceipts[index]
            if (old.windowSessionIdentity == windowSessionIdentity && old.state == "owner_accepted" &&
                !isFinal(old)) {
                var matched = false
                for (binding in bindings) {
                    if (binding.declaration.role != "TARGET" ||
                        binding.declaration.semanticId != old.semanticId ||
                        binding.declaration.format.identifier != old.format ||
                        binding.bindingEpoch != old.bindingEpoch) { continue }
                    matched = true
                    if (binding.expectedOwnerVersion == old.ownerVersionAfter) {
                        transferReceiptRevision += 1
                        transferReceipts[index] = CjguiComposableUiTransferReceipt(old.windowSessionIdentity,
                            old.eventId, old.eventKind, old.semanticId, old.nodeId, old.bindingEpoch,
                            old.sourceKind, old.format, old.contentDigest, "scene_accepted", "",
                            old.expectedOwnerVersion, true, old.ownerVersionBefore, old.ownerVersionAfter,
                            sceneVersion, frameIndex, transferReceiptRevision)
                    } else if (binding.expectedOwnerVersion > old.ownerVersionAfter) {
                        transferReceiptRevision += 1
                        transferReceipts[index] = CjguiComposableUiTransferReceipt(old.windowSessionIdentity,
                            old.eventId, old.eventKind, old.semanticId, old.nodeId, old.bindingEpoch,
                            old.sourceKind, old.format, old.contentDigest, "owner_accepted",
                            "superseded_before_scene", old.expectedOwnerVersion, true,
                            old.ownerVersionBefore, old.ownerVersionAfter, -1, -1,
                            transferReceiptRevision)
                    }
                    break
                }
                if (!matched) {
                    transferReceiptRevision += 1
                    transferReceipts[index] = CjguiComposableUiTransferReceipt(old.windowSessionIdentity,
                        old.eventId, old.eventKind, old.semanticId, old.nodeId, old.bindingEpoch,
                        old.sourceKind, old.format, old.contentDigest, "owner_accepted",
                        "target_retired_before_scene", old.expectedOwnerVersion, true,
                        old.ownerVersionBefore, old.ownerVersionAfter, -1, -1,
                        transferReceiptRevision)
                }
            }
            index += 1
        }
    }
    func closeSession(windowSessionIdentity: String, isWindowOpen: Bool): Unit {
        for (receipt in transferReceipts) {
            if (receipt.windowSessionIdentity != windowSessionIdentity) { continue }
            let claim = "${receipt.windowSessionIdentity}:${receipt.eventId}"
            if ((receipt.state == "reading" || receipt.state == "queued") &&
                transferReceiptDispatchClaims.get(claim).isNone()) {
                settleTransferReceipt(windowSessionIdentity, isWindowOpen, receipt.windowSessionIdentity, receipt.eventId,
                    "cancelled", "window_closed", "", None)
            } else if (receipt.state == "owner_accepted" && !isFinal(receipt)) {
                transferReceiptRevision += 1
                let index = receiptIndex(receipt.windowSessionIdentity, receipt.eventId)
                if (index >= 0) {
                    transferReceipts[index] = CjguiComposableUiTransferReceipt(receipt.windowSessionIdentity,
                        receipt.eventId, receipt.eventKind, receipt.semanticId, receipt.nodeId,
                        receipt.bindingEpoch, receipt.sourceKind, receipt.format, receipt.contentDigest,
                        "owner_accepted", "window_closed_before_scene", receipt.expectedOwnerVersion,
                        true, receipt.ownerVersionBefore, receipt.ownerVersionAfter, -1, -1,
                        transferReceiptRevision)
                }
            }
        }
    }
}
