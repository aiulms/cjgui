package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

public let CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY: Int64 = 48

public let CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_PASTE: Int64 = 49

public let CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_DROP: Int64 = 50

public let CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_BEGIN: Int64 = 53

public let CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_REJECTED: Int64 = 54

/// Experimental transfer declaration for one semantic composable node. The
/// node remains a normal control; the declaration merely lets the host copy a
/// bounded UTF-8 offer on an explicit shortcut or drag gesture. Native owns
/// no application handler, owner reference or durable transfer history.
/// Bounds of the first macOS standard PNG exchange. They describe CJGUI's
/// retained/decoded work after AppKit returns `dataForType`; the system fetch
/// itself may materialize the whole provider value before its size is known.
/// A backend that does not implement this exchange must not publish this
/// macOS capability as its own.
public class CjguiComposableUiPngTransferCapability {
    public let backend: String = "macos"
    public let systemFormat: String = "public.png"
    public let localFileSystemFormat: String = "public.file-url"
    public let localFileAllowedByDefault: Bool = false
    public let optInSourceOrder: String = "local_file_url,pasteboard_png"
    public let maximumLocalFilesPerOffer: Int64 = 1
    public let localFileReadMode: String = "bounded_async"
    public let mimeFormat: String = "image/png"
    public let imageClass: String = "static"
    public let supportedBitDepths: String = "8"
    public let supportedColorTypes: String = "rgb,rgba"
    public let supportedInterlaceModes: String = "none"
    public let maximumEncodedItemBytes: Int64 = 512 * 1024
    public let maximumWidth: Int64 = 2048
    public let maximumHeight: Int64 = 2048
    public let maximumPixels: Int64 = 1048576
    public let maximumQueuedBinaryBytes: Int64 = 2 * 1024 * 1024
    public let maximumDecodedTextureBytes: Int64 = 32 * 1024 * 1024
    public let maximumRetainedEncodedResourceBytes: Int64 = 8 * 1024 * 1024
    public let maximumResourceRecords: Int64 = 64
    public let maximumPendingEventsPerWindow: Int64 = 64
    public let systemFetchPreflightBounded: Bool = false
    public init() {}
}

public class CjguiComposableUiDataTransferDeclaration {
    public let semanticId: String
    public let role: String
    public let format: CjguiSharedOperationTransferFormat
    public let offer: ?CjguiSharedOperationTransferOffer
    /// Owner-supplied receiver incarnation. Preserve across ordinary redraws;
    /// advance when the same semantic target is rebound to a new owner slot.
    public let receiverIncarnation: Int64
    /// Opt in to one local regular PNG file URL. When both system
    /// representations exist, file URL wins and failure never falls back.
    public let localPngFileAllowed: Bool
    public let matchesAllNodes: Bool

    private init(
        semanticId: String,
        role: String,
        format: CjguiSharedOperationTransferFormat,
        offer: ?CjguiSharedOperationTransferOffer,
        receiverIncarnation: Int64,
        localPngFileAllowed: Bool, matchesAllNodes!: Bool = false
    ) {
        this.semanticId = semanticId
        this.role = role
        this.format = format
        this.offer = offer
        this.receiverIncarnation = receiverIncarnation
        this.localPngFileAllowed = localPngFileAllowed
        this.matchesAllNodes = matchesAllNodes
    }

    public static func source(
        semanticId: String,
        offer: CjguiSharedOperationTransferOffer
    ): CjguiComposableUiDataTransferDeclaration {
        return CjguiComposableUiDataTransferDeclaration(semanticId, "SOURCE", offer.format, Some(offer), 0,
            false)
    }

    public static func target(
        semanticId: String,
        format: CjguiSharedOperationTransferFormat,
        receiverIncarnation!: Int64 = 0,
        localPngFileAllowed!: Bool = false
    ): CjguiComposableUiDataTransferDeclaration {
        return CjguiComposableUiDataTransferDeclaration(semanticId, "TARGET", format, None,
            receiverIncarnation, localPngFileAllowed)
    }

    /// macOS target for ordered PNG/JPEG file drops or an image from the
    /// pasteboard. A repeated semantic ID may name the editable text runs
    /// of one document. Each hit still resolves to one accepted node.
    public static func localImages(semanticId: String, receiverIncarnation: Int64,
        matchesAllNodes!: Bool = false): CjguiComposableUiDataTransferDeclaration {
        let format = CjguiSharedOperationTransferFormat.binary(CJGUI_LOCAL_IMAGE_BATCH_FORMAT,
            maximumBytes: CJGUI_LOCAL_IMAGE_BATCH_MAX_BYTES)
        return CjguiComposableUiDataTransferDeclaration(semanticId, "TARGET", format, None,
            receiverIncarnation, false, matchesAllNodes: matchesAllNodes)
    }

    public func isValid(): Bool {
        if (semanticId.size == 0 || !format.isValid() || receiverIncarnation < 0 ||
            (matchesAllNodes && (role != "TARGET" || format.identifier != CJGUI_LOCAL_IMAGE_BATCH_FORMAT)) ||
            (localPngFileAllowed && (role != "TARGET" || format.kind != "BINARY" ||
                format.identifier != "image/png"))) {
            return false
        }
        if (role == "SOURCE") {
            if (let Some(value) <- offer) {
                return value.operation == "COPY" && value.format.kind == format.kind && value.format.identifier == format
                    .identifier && value.format.version == format.version && value.fitsFormat(format)
            }
            return false
        }
        return role == "TARGET" && offer.isNone()
    }
}

public class CjguiComposableUiLocalImage {
    public let fileExtension: String
    public let bytes: Array<Byte>

    public init(fileExtension: String, bytes: Array<Byte>) {
        this.fileExtension = fileExtension
        this.bytes = bytes
    }
}

/// Copied platform intent delivered only after the window has re-resolved the
/// native event against an accepted semantic node. A target event's offer is
/// an immutable external-pasteboard value; the application decides whether it
/// reaches an existing human owner operation.
public class CjguiComposableUiDataTransferEvent {
    public let node: CjguiComposableUiLayoutNode
    public let eventKind: Int64
    public let offer: CjguiSharedOperationTransferOffer
    public let format: CjguiSharedOperationTransferFormat
    public let projectionVersion: Int64
    public let imageWidth: Int64
    public let imageHeight: Int64
    public let decodeMicros: Int64
    public let bindingEpoch: UInt64
    public let expectedOwnerVersion: Int64
    public let nativeEventId: UInt64
    /// Accepted UTF-16 insertion point on a text node, supplied for a user
    /// drop. For paste and non-text receivers the owner's selection applies.
    public let dropTextOffset16: Int64

    public init(
        node: CjguiComposableUiLayoutNode,
        eventKind: Int64,
        offer: CjguiSharedOperationTransferOffer,
        format: CjguiSharedOperationTransferFormat,
        projectionVersion: Int64,
        imageWidth!: Int64 = 0, imageHeight!: Int64 = 0, decodeMicros!: Int64 = 0,
        bindingEpoch!: UInt64 = 0u64, expectedOwnerVersion!: Int64 = -1,
        nativeEventId!: UInt64 = 0u64, dropTextOffset16!: Int64 = -1
    ) {
        this.node = node
        this.eventKind = eventKind
        this.offer = offer
        this.format = format
        this.projectionVersion = projectionVersion
        this.imageWidth = imageWidth
        this.imageHeight = imageHeight
        this.decodeMicros = decodeMicros
        this.bindingEpoch = bindingEpoch
        this.expectedOwnerVersion = expectedOwnerVersion
        this.nativeEventId = nativeEventId
        this.dropTextOffset16 = dropTextOffset16
    }

    public func localImages(): ?Array<CjguiComposableUiLocalImage> {
        if (format.identifier != CJGUI_LOCAL_IMAGE_BATCH_FORMAT || format.version != 1) { return None }
        let raw = offer.binaryBytes()
        if (raw.size == 0 || raw[0] == 0 || raw[0] > 8u8) { return None }
        let images = ArrayList<CjguiComposableUiLocalImage>()
        var offset: Int64 = 1
        for (_ in 0..Int64(raw[0])) {
            if (raw.size - offset < 5) { return None }
            let extension = if (raw[offset] == 1) { "png" } else if (raw[offset] == 2) { "jpg" } else { return None }
            var length: Int64 = 0
            for (index in (offset + 1)..(offset + 5)) {
                length = length * 256 + Int64(raw[index])
            }
            offset += 5
            if (length == 0 || length > raw.size - offset) { return None }
            images.add(CjguiComposableUiLocalImage(extension, raw[offset..(offset + length)]))
            offset += length
        }
        return if (offset == raw.size) { Some(images.toArray()) } else { None }
    }
}

/// Optional public value boundary for a controller with normal transfer
/// consumers. An application keeps offer construction, validation and all
/// domain mutation behind this interface; the composable host only stages the
/// resulting bounded values and returns copied native intents.
public interface CjguiComposableUiDataTransferProvider {
    func dataTransferDeclarations(): ArrayList<CjguiComposableUiDataTransferDeclaration>
    func applyDataTransfer(event: CjguiComposableUiDataTransferEvent): CjguiComposableUiDispatchResult
    /// Resolve a text copy on the owner turn. Providers with live text can
    /// read the same business value that their accepted source represents.
    func textTransferOffer(node: CjguiComposableUiLayoutNode,
        acceptedOffer: CjguiSharedOperationTransferOffer): ?CjguiSharedOperationTransferOffer {
        return Some(acceptedOffer)
    }
    func dataTransferOwnerVersion(node: CjguiComposableUiLayoutNode): Int64 { return -1 }
    func rejectDataTransfer(nodeId: Int64, eventKind: Int64, reason: String): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
}

class CjguiComposableUiDataTransferBinding {
    let declaration: CjguiComposableUiDataTransferDeclaration
    let node: CjguiComposableUiLayoutNode
    let nativeFormat: String
    let bindingEpoch: UInt64
    let expectedOwnerVersion: Int64

    init(declaration: CjguiComposableUiDataTransferDeclaration, node: CjguiComposableUiLayoutNode,
        nativeFormat: String, bindingEpoch: UInt64, expectedOwnerVersion: Int64) {
        this.declaration = declaration
        this.node = node
        this.nativeFormat = nativeFormat
        this.bindingEpoch = bindingEpoch
        this.expectedOwnerVersion = expectedOwnerVersion
    }
}

/// Read-only projection of one input operation. A captured/queued receipt is
/// not an owner success, and a submitted frame is not a physical display fact.
public class CjguiComposableUiTransferReceipt {
    public let windowSessionIdentity: String
    public let eventId: UInt64
    public let eventKind: Int64
    public let semanticId: String
    public let nodeId: Int64
    public let bindingEpoch: UInt64
    public let sourceKind: String
    public let format: String
    public let contentDigest: String
    public let state: String
    public let reason: String
    public let expectedOwnerVersion: Int64
    public let ownerAttempted: Bool
    public let ownerVersionBefore: Int64
    public let ownerVersionAfter: Int64
    public let acceptedSceneVersion: Int64
    public let submittedFrameIndex: Int64
    public let revision: Int64

    public init(windowSessionIdentity: String, eventId: UInt64, eventKind: Int64,
        semanticId: String, nodeId: Int64, bindingEpoch: UInt64, sourceKind: String,
        format: String, contentDigest: String, state: String, reason: String,
        expectedOwnerVersion: Int64, ownerAttempted: Bool, ownerVersionBefore: Int64,
        ownerVersionAfter: Int64, acceptedSceneVersion: Int64, submittedFrameIndex: Int64,
        revision: Int64) {
        this.windowSessionIdentity = windowSessionIdentity
        this.eventId = eventId
        this.eventKind = eventKind
        this.semanticId = semanticId
        this.nodeId = nodeId
        this.bindingEpoch = bindingEpoch
        this.sourceKind = sourceKind
        this.format = format
        this.contentDigest = contentDigest
        this.state = state
        this.reason = reason
        this.expectedOwnerVersion = expectedOwnerVersion
        this.ownerAttempted = ownerAttempted
        this.ownerVersionBefore = ownerVersionBefore
        this.ownerVersionAfter = ownerVersionAfter
        this.acceptedSceneVersion = acceptedSceneVersion
        this.submittedFrameIndex = submittedFrameIndex
        this.revision = revision
    }
}

public class CjguiComposableUiTransferReceiptLookup {
    public let state: String
    public let receipt: ?CjguiComposableUiTransferReceipt
    public init(state: String, receipt: ?CjguiComposableUiTransferReceipt) {
        this.state = state
        this.receipt = receipt
    }
}

public class CjguiComposableUiTransferReceiptChanges {
    public let revision: Int64
    public let retentionFloor: Int64
    public let resyncRequired: Bool
    public let receipts: ArrayList<CjguiComposableUiTransferReceipt>
    public init(revision: Int64, retentionFloor: Int64, resyncRequired: Bool,
        receipts: ArrayList<CjguiComposableUiTransferReceipt>) {
        this.revision = revision
        this.retentionFloor = retentionFloor
        this.resyncRequired = resyncRequired
        this.receipts = receipts
    }
}

/// Scalar view of a renderer-owned image preparation. The Cangjie UI remains
/// the source of the requested path/id/version; this exposes only whether the
/// current session has an asynchronous resource ready, loading, busy, or failed.
public class CjguiComposableUiImageResourceStatus {
    public let state: String
    public let nativeStatus: Int32
    public init(state: String, nativeStatus: Int32) {
        this.state = state
        this.nativeStatus = nativeStatus
    }
}

/// The result of a window-owned system directory choice.
public enum CjguiDirectoryChoice {
    | Selected(String)
    | Cancelled
    | Failed
}

/// Admission of a window-owned macOS file sheet. Experimental.
public enum CjguiFileChoiceStart {
    | Pending
    | Failed(String)
}

/// Terminal outcome on the original owner turn. Selected carries an absolute
/// path only; the consumer opens and validates the file. Experimental.
public enum CjguiFileChoiceResult {
    | Selected(String)
    | Cancelled
    | Failed(String)
}
