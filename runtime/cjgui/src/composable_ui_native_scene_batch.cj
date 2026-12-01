package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*

// Bounds for one owner-thread scene transfer chunk. Defined here because the
// candidate submit path precedes the native batch class.
private const CJGUI_NATIVE_SCENE_BATCH_CHUNK_NODES: Int64 = 512

const CJGUI_NATIVE_SCENE_BATCH_CHUNK_STRING_BYTES: Int64 = 2 * 1024 * 1024

const CJGUI_NATIVE_SCENE_BATCH_CHUNK_PAYLOAD_BYTES: Int64 = 2 * 1024 * 1024

const CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL: Int32 = 1000

func sceneBatchChunkNodeLimit(): Int64 {
    let raw = getVariable("CJGUI_SCENE_BATCH_CHUNK_NODES")
    if (let Some(value) <- raw) {
        let parsed = Int64.tryParse(value)
        if (let Some(limit) <- parsed) {
            if (limit > 0 && limit <= 4096) { return limit }
        }
    }
    return CJGUI_NATIVE_SCENE_BATCH_CHUNK_NODES
}

class CjguiComposableUiNativeSceneGeometry {
    let status: Int32
    let value: CjguiInternalRendererComposableGeometry
    init(status: Int32, value: CjguiInternalRendererComposableGeometry) {
        this.status = status
        this.value = value
    }
}

private const CJGUI_NATIVE_SCENE_BATCH_NODE_FLAG: UInt32 = 1u32

private const CJGUI_NATIVE_SCENE_BATCH_BYTES_FLAG: UInt32 = 2u32

private const CJGUI_NATIVE_SCENE_BATCH_HELP_FLAG: UInt32 = 4u32

private const CJGUI_NATIVE_SCENE_BATCH_NODE_LIMIT: Int64 = 4096

private const CJGUI_NATIVE_SCENE_BATCH_STRING_LIMIT: Int64 = 40960

private const CJGUI_NATIVE_SCENE_BATCH_BYTE_LIMIT: Int64 = 8 * 1024 * 1024

private const CJGUI_NATIVE_SCENE_BATCH_STRING_BYTES_LIMIT: Int64 = 8 * 1024 * 1024

private const CJGUI_NATIVE_SCENE_BATCH_STRING_FIELD_LIMIT: Int64 = 2 * 1024 * 1024

private const CJGUI_NATIVE_SCENE_BATCH_HELP_FIELD_LIMIT: Int64 = 8 * 1024

// The chunk bounds themselves live near the top of this file; the native
// per-generation limits above are unchanged.

/// One candidate-scoped transfer packet. Every scene index has exactly one
/// geometry entry; changed nodes additionally carry the complete node POD,
/// UTF8/bytes and semantic fields. The packet is bounded and synchronous; the
/// native side still performs its per-slot validation, COW and rejection.
class CjguiComposableUiNativeSceneBatch {
    private let nodes = ArrayList<CjguiInternalRendererComposableNode>()
    private let offers = ArrayList<?CjguiSharedOperationTransferOffer>()
    private let nodeSlots = ArrayList<UInt32>()
    private let imageVersions = ArrayList<UInt64>()
    private let geometry = ArrayList<CjguiInternalRendererComposableGeometry>()
    private let flags = ArrayList<UInt32>()
    private let stringBases = ArrayList<UInt32>()
    private let strings = ArrayList<String>()
    private let byteOffsets = ArrayList<UInt32>()
    private let byteLengths = ArrayList<UInt32>()
    private let bytes = ArrayList<Byte>()
    private var stringBytes: Int64 = 0
    // The native batch totals may not admit one entry that the scalar path
    // still can. That chunk falls back to the existing scalar transfer instead
    // of being refused as a whole scene.
    private var forceScalar: Bool = false
    private var chunkNodeLimit: Int64 = 0
    private var chunkStringByteLimit: Int64 = 0
    private var chunkPayloadByteLimit: Int64 = 0

    func configureChunk(nodeLimit: Int64, stringByteLimit: Int64, payloadByteLimit: Int64): Unit {
        chunkNodeLimit = nodeLimit
        chunkStringByteLimit = stringByteLimit
        chunkPayloadByteLimit = payloadByteLimit
    }

    func chunkNodeFull(): Bool {
        return chunkNodeLimit > 0 && geometry.size > 0 && geometry.size >= chunkNodeLimit
    }

    func addGeometryOnly(value: CjguiInternalRendererComposableGeometry): Int32 {
        if (chunkNodeFull()) {
            return CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL
        }
        nodeSlots.add(UInt32.Max)
        flags.add(0u32)
        stringBases.add(UInt32.Max)
        byteOffsets.add(0u32)
        byteLengths.add(0u32)
        geometry.add(value)
        return CJGUI_INTERNAL_RENDERER_OK
    }

    func addStagedNode(node: CjguiInternalRendererComposableNode,
        value: CjguiInternalRendererComposableGeometry, imageVersion: UInt64,
        label: String, displayValue: String, imagePath: String, imageId: String, semanticId: String,
        bindingKey: String, rowKey: String, parentRowKey: String, semanticLabel: String,
        semanticHelp: String, offer: ?CjguiSharedOperationTransferOffer): Int32 {
        let fields = [label, displayValue, imagePath, imageId, semanticId, bindingKey, rowKey, parentRowKey,
            semanticLabel, semanticHelp]
        var entryStringBytes: Int64 = 0
        var field: Int64 = 0
        while (field < fields.size) {
            let length = fields[field].size
            let limit = if (field == fields.size - 1) {
                CJGUI_NATIVE_SCENE_BATCH_HELP_FIELD_LIMIT
            } else {
                CJGUI_NATIVE_SCENE_BATCH_STRING_FIELD_LIMIT
            }
            if (length > limit) { return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED }
            entryStringBytes += length
            field += 1
        }
        let imageBytes = match (offer) {
            case Some(offerValue) => offerValue.binaryBytes()
            case None => Array<Byte>(0, repeat: 0u8)
        }
        let imageLength = imageBytes.size
        if (offer.isSome() && (imageLength <= 0 || imageLength > 512 * 1024)) {
            return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED
        }
        if (imageLength > 0 && bytes.size > Int64(UInt32.Max) - imageLength) {
            return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED
        }
        // These totals are the native batch contract. Oversized content keeps
        // the scalar fallback rather than being copied and rejected later.
        if (nodes.size >= CJGUI_NATIVE_SCENE_BATCH_NODE_LIMIT ||
            strings.size > CJGUI_NATIVE_SCENE_BATCH_STRING_LIMIT - fields.size ||
            stringBytes > CJGUI_NATIVE_SCENE_BATCH_STRING_BYTES_LIMIT - entryStringBytes ||
            bytes.size > CJGUI_NATIVE_SCENE_BATCH_BYTE_LIMIT - imageLength) {
            forceScalar = true
        }
        // Count every transfer slot, including geometry-only reuse entries:
        // the native batch indexes all of them in one firstIndex/count range.
        if (chunkNodeLimit > 0 && geometry.size > 0 &&
            (geometry.size + 1 > chunkNodeLimit ||
             stringBytes + entryStringBytes > chunkStringByteLimit ||
             bytes.size + imageLength > chunkPayloadByteLimit)) {
            return CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL
        }
        var entryFlags = CJGUI_NATIVE_SCENE_BATCH_NODE_FLAG
        var byteOffset = 0u32
        var byteLength = 0u32
        if (imageLength > 0) {
            byteOffset = UInt32(bytes.size)
            byteLength = UInt32(imageLength)
            for (byte in imageBytes) { bytes.add(byte) }
            entryFlags = entryFlags | CJGUI_NATIVE_SCENE_BATCH_BYTES_FLAG
        }
        if (!semanticHelp.isEmpty()) { entryFlags = entryFlags | CJGUI_NATIVE_SCENE_BATCH_HELP_FLAG }
        nodeSlots.add(UInt32(nodes.size))
        nodes.add(node)
        offers.add(offer)
        imageVersions.add(imageVersion)
        geometry.add(value)
        flags.add(entryFlags)
        stringBases.add(UInt32(strings.size))
        strings.add(label)
        strings.add(displayValue)
        strings.add(imagePath)
        strings.add(imageId)
        strings.add(semanticId)
        strings.add(bindingKey)
        strings.add(rowKey)
        strings.add(parentRowKey)
        strings.add(semanticLabel)
        strings.add(semanticHelp)
        stringBytes += entryStringBytes
        byteOffsets.add(byteOffset)
        byteLengths.add(byteLength)
        return CJGUI_INTERNAL_RENDERER_OK
    }

    func flush(session: UInt64, projectionVersion: Int64, firstIndex: UInt32, deadlineNs: UInt64): Int32 {
        let count = geometry.size
        if (count <= 0) { return CJGUI_INTERNAL_RENDERER_OK }
        let diag = getVariable("CJGUI_SCENE_BATCH_DIAG") == Some("1")
        let began = if (diag) { internalRendererSceneTransferEntryCount() } else { 0u64 }
        let useBatch = !forceScalar && getVariable("CJGUI_SCENE_BATCH") != Some("0") &&
            count <= CJGUI_NATIVE_SCENE_BATCH_NODE_LIMIT &&
            strings.size <= CJGUI_NATIVE_SCENE_BATCH_STRING_LIMIT &&
            bytes.size <= CJGUI_NATIVE_SCENE_BATCH_BYTE_LIMIT &&
            firstIndex <= UInt32.Max - UInt32(count)
        let status = if (useBatch) {
            let batchStatus = internalRendererSetComposableSceneBatch(session, UInt64(projectionVersion), firstIndex,
                nodes, nodeSlots, imageVersions, geometry, flags, stringBases, strings, byteOffsets,
                byteLengths, bytes, deadlineNs)
            if (batchStatus == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED) {
                flushScalar(session, projectionVersion, firstIndex)
            } else {
                batchStatus
            }
        } else {
            flushScalar(session, projectionVersion, firstIndex)
        }
        if (diag) {
            let ended = internalRendererSceneTransferEntryCount()
            let mode = if (useBatch) { "batch" } else { "scalar" }
            println("CJGUI_SCENE_BATCH_DIAG mode=${mode} first_index=${firstIndex} nodes=${nodes.size} " +
                "geometry=${count} strings=${strings.size} string_bytes=${stringBytes} " +
                "payload_bytes=${bytes.size} entries=${ended - began}")
        }
        return status
    }

    private func flushScalar(session: UInt64, projectionVersion: Int64, firstIndex: UInt32): Int32 {
        var index: Int64 = 0
        while (index < geometry.size) {
            let sceneIndex = UInt32(Int64(firstIndex) + index)
            if ((flags[index] & CJGUI_NATIVE_SCENE_BATCH_NODE_FLAG) != 0) {
                let slot = Int64(nodeSlots[index])
                let base = Int64(stringBases[index])
                let nodeStatus = internalRendererSetComposableSceneNode(session, sceneIndex,
                    nodes[slot], strings[base], strings[base + 1], strings[base + 4], strings[base + 2],
                    strings[base + 3], Int64(imageVersions[slot]), imageTransferOffer: offers[slot])
                if (nodeStatus != CJGUI_INTERNAL_RENDERER_OK) { return nodeStatus }
                let metadataStatus = internalRendererSetComposableSemanticMetadata(session, sceneIndex,
                    strings[base + 5], strings[base + 6], strings[base + 7], strings[base + 8])
                if (metadataStatus != CJGUI_INTERNAL_RENDERER_OK) { return metadataStatus }
                if ((flags[index] & CJGUI_NATIVE_SCENE_BATCH_HELP_FLAG) != 0) {
                    let helpStatus = internalRendererSetComposableSemanticHelp(session, 0, sceneIndex,
                        strings[base + 9])
                    if (helpStatus != CJGUI_INTERNAL_RENDERER_OK) { return helpStatus }
                }
            }
            index += 1
        }
        index = 0
        while (index < geometry.size) {
            let geometryStatus = internalRendererSetComposableSceneGeometry(session, UInt64(projectionVersion),
                UInt32(Int64(firstIndex) + index), geometry[index])
            if (geometryStatus != CJGUI_INTERNAL_RENDERER_OK) { return geometryStatus }
            index += 1
        }
        return CJGUI_INTERNAL_RENDERER_OK
    }
}
