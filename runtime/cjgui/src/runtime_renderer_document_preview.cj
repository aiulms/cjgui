package cjgui


/// Immutable, value-only result for the experimental macOS document preview.
/// `preview` never contains an NSString or native pointer. The API is
/// intentionally platform-scoped: AppKit's composed-character ranges are the
/// boundary guarantee, not a claim of cross-platform Unicode grapheme
/// segmentation.
public class CjguiExperimentalDocumentPreviewResult {
    public let preview: String
    public let isAvailable: Bool
    public let isTruncated: Bool
    public let reason: String
    public let stability: String
    public let platform: String

    public init(preview: String, isAvailable: Bool, isTruncated: Bool, reason: String) {
        this.preview = preview
        this.isAvailable = isAvailable
        this.isTruncated = isTruncated
        this.reason = reason
        this.stability = "experimental"
        this.platform = "macOS"
    }
}

private const CJGUI_EXPERIMENTAL_DOCUMENT_PREVIEW_SCAN_BYTES: Int64 = 2048

private const CJGUI_EXPERIMENTAL_DOCUMENT_PREVIEW_DEFAULT_MAX_BYTES: Int64 = 512

private const CJGUI_EXPERIMENTAL_DOCUMENT_PREVIEW_DEFAULT_MAX_CLUSTERS: Int64 = 160

private class CjguiExperimentalDocumentPreviewInput {
    let value: String
    let inputComplete: UInt8
    init(value: String, inputComplete: UInt8) {
        this.value = value
        this.inputComplete = inputComplete
    }
}

/// Make only a scalar-safe window in Cangjie. AppKit, not this loop, decides
/// composed-character boundaries. A long composed sequence is still bounded
/// by the 2 KiB byte window because each scalar is appended at most once.
private func cjguiExperimentalDocumentPreviewInput(value: String): CjguiExperimentalDocumentPreviewInput {
    let window = StringBuilder()
    var complete = 1u8
    for (rune in value.runes()) {
        let scalar = rune.toString()
        if (window.size + scalar.size > CJGUI_EXPERIMENTAL_DOCUMENT_PREVIEW_SCAN_BYTES) {
            complete = 0u8
            break
        }
        window.append(scalar)
    }
    return CjguiExperimentalDocumentPreviewInput(window.toString(), complete)
}

// `prefixBytes` is produced by AppKit at a composed-character boundary. This
// loop merely reconstructs those exact UTF-8 bytes as Cangjie text; it never
// invents an independent truncation boundary.
private func cjguiExperimentalDocumentPreviewPrefix(value: String, prefixBytes: Int64): String {
    if (prefixBytes <= 0) {
        return ""
    }
    let output = StringBuilder()
    var bytes: Int64 = 0
    for (rune in value.runes()) {
        let scalar = rune.toString()
        if (bytes + scalar.size > prefixBytes) {
            break
        }
        output.append(scalar)
        bytes += scalar.size
        if (bytes == prefixBytes) {
            break
        }
    }
    return output.toString()
}

/// Return a bounded summary using AppKit composed-character semantics on
/// macOS. `maxBytes` is 4..512 and `maxClusters` is 1..160. Invalid arguments
/// fail as a value result; malformed UTF-8 from the internal bridge maps to
/// `invalid_utf8`. No repair loop or native object escapes this API.
public func cjguiExperimentalDocumentPreview(
    value: String,
    maxBytes!: Int64 = CJGUI_EXPERIMENTAL_DOCUMENT_PREVIEW_DEFAULT_MAX_BYTES,
    maxClusters!: Int64 = CJGUI_EXPERIMENTAL_DOCUMENT_PREVIEW_DEFAULT_MAX_CLUSTERS
): CjguiExperimentalDocumentPreviewResult {
    if (maxBytes < 4 || maxBytes > 512 || maxClusters < 1 || maxClusters > 160) {
        return CjguiExperimentalDocumentPreviewResult("", false, false, "invalid_argument")
    }
    if (value.size == 0) {
        return CjguiExperimentalDocumentPreviewResult("", true, false, "ok")
    }
    let input = cjguiExperimentalDocumentPreviewInput(value)
    // Reserve U+2026 before native composed-character selection.  Trimming a
    // complete native range later by scalar bytes can split a ZWJ sequence.
    // A complete source may therefore use at most `maxBytes - 3`; `maxBytes`
    // remains the strict result bound, including the truncation marker.
    let nativePrefixBudget = maxBytes - 3
    var prefixBytes: UInt64 = 0u64
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    let cInput = unsafe { LibC.mallocCString(input.value) }
    try (inputResource = cInput.asResource()) {
        unsafe {
            status = cjgui_internal_renderer_composed_prefix_utf8_length(
                inputResource.value,
                UInt64(input.value.size),
                UInt64(nativePrefixBudget),
                UInt64(maxClusters),
                input.inputComplete,
                inout prefixBytes
            )
        }
    }
    if (status == CJGUI_INTERNAL_RENDERER_INVALID_UTF8) {
        return CjguiExperimentalDocumentPreviewResult("", false, false, "invalid_utf8")
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        return CjguiExperimentalDocumentPreviewResult("", false, false, "native_unavailable")
    }
    let scanWasTruncated = input.inputComplete == 0u8
    let prefixWasBounded = prefixBytes < UInt64(input.value.size)
    let wasTruncated = scanWasTruncated || prefixWasBounded
    let prefix = cjguiExperimentalDocumentPreviewPrefix(input.value, Int64(prefixBytes))
    let preview = if (wasTruncated) {
        prefix + "…"
    } else {
        prefix
    }
    return CjguiExperimentalDocumentPreviewResult(preview, true, wasTruncated, "ok")
}
