// Bounded response bodies and validation for the shared wire protocol.
package cjgui_shared_operation_core

import std.collection.*

const CJGUI_SHARED_OPERATION_PROTOCOL: String = "CJGUI_SHARED_OPERATION/2"
const CJGUI_SHARED_OPERATION_MAX_STRING_BYTES: Int64 = 64 * 1024
const CJGUI_SHARED_OPERATION_MAX_FRAME_BYTES: Int64 = 8 * 1024 * 1024
// Generated-UI payloads (capability descriptions, accepted structures and
// candidates) are bounded separately from the frame limit.
const CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES: Int64 = 256 * 1024

/// Snapshot serialization can legitimately contain a large, authorized
/// collection. Keep its wire-size guard while avoiding quadratic copies of
/// every already-emitted line.
class CjguiSharedOperationBoundedTextBuilder {
    private let builder: StringBuilder
    private var byteCount: Int64

    init() {
        this.builder = StringBuilder()
        this.byteCount = 0
    }

    func append(value: String): Bool {
        if (!canAppend(value.size)) {
            return false
        }
        builder.append(value)
        byteCount += value.size
        return true
    }

    func canAppend(size: Int64): Bool {
        return size >= 0 && byteCount <= CJGUI_SHARED_OPERATION_MAX_FRAME_BYTES - 512 - size
    }

    func toString(): String {
        return builder.toString()
    }
}

func sharedOperationTextPayload(kind: String, payload: String, endpointHeader!: String = ""): String {
    let body = CjguiSharedOperationBoundedTextBuilder()
    if (!body.append(
        "PROTOCOL ${CJGUI_SHARED_OPERATION_PROTOCOL}\nKIND ${kind}\n")) {
        return sharedOperationErrorPayload("response_too_large")
    }
    if (endpointHeader != "" && !body.append(endpointHeader)) {
        return sharedOperationErrorPayload("response_too_large")
    }
    if (!body.append("PAYLOAD_LENGTH ${payload.size}\n")) { return sharedOperationErrorPayload("response_too_large") }
    if (!body.append(payload)) {
        return sharedOperationErrorPayload("response_too_large")
    }
    if (!body.append("\nEND")) {
        return sharedOperationErrorPayload("response_too_large")
    }
    return body.toString()
}

/// A refusal keeps the original `ERROR <reason>` prefix for every existing
/// reader. Optional facts follow as key/value token pairs, so a typed
/// client can report the target and version involved without parsing the
/// human reason.
func sharedOperationErrorPayload(reason: String, detail!: String = "", requestVersion!: Int64 = -1,
    observedVersion!: Int64 = -1, targetResourceId!: Int64 = -1): String {
    let errorLine = StringBuilder()
    errorLine.append("ERROR ${reason}")
    if (detail.size > 0) {
        errorLine.append(" DETAIL_HEX ${encodeUtf8HexValue(detail)}")
    }
    // A refusal names the version the caller ASKED for separately from the
    // version the owner observed. A missing fact stays absent; neither is
    // relabelled as "the current version".
    if (requestVersion >= 0) {
        errorLine.append(" REQUEST_VERSION ${requestVersion}")
    }
    if (observedVersion >= 0) {
        errorLine.append(" OBSERVED_VERSION ${observedVersion}")
    }
    if (targetResourceId >= 0) {
        errorLine.append(" TARGET ${targetResourceId}")
    }
    return "PROTOCOL ${CJGUI_SHARED_OPERATION_PROTOCOL}\nKIND ERROR\n${errorLine.toString()}\nEND"
}

func encodeUtf8HexValue(value: String): String {
    let digits = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F"]
    let encoded = StringBuilder()
    for (byte in value) {
        let numeric = Int64(byte)
        encoded.append(digits[numeric / 16])
        encoded.append(digits[numeric % 16])
    }
    // Every line must retain its final field. `-` is the reserved explicit
    // representation of a zero-byte UTF-8 value; emitting an empty suffix
    // would be indistinguishable from a malformed protocol line.
    let result = encoded.toString()
    return if (result.size == 0) {
        "-"
    } else {
        result
    }
}

func decodeUtf8Hex(encoded: String, byteCount: Int64): ?String {
    if (byteCount == 0 && encoded == "-") {
        return Some("")
    }
    if (byteCount < 0 || byteCount > CJGUI_SHARED_OPERATION_MAX_STRING_BYTES || encoded.size != byteCount * 2) {
        return None
    }
    let encodedBytes = encoded.toArray()
    let bytes = ArrayList<Byte>()
    var index = 0
    while (index < encodedBytes.size) {
        if (let Some(high) <- hexValue(encodedBytes[index])) {
            if (let Some(low) <- hexValue(encodedBytes[index + 1])) {
                bytes.add(UInt8(high * 16 + low))
            } else {
                return None
            }
        } else {
            return None
        }
        index += 2
    }
    try {
        return Some(String.fromUtf8(bytes.toArray()))
    } catch (_) {
        return None
    }
}

func hexValue(value: Byte): ?Int64 {
    if (value >= b'0' && value <= b'9') {
        return Some(Int64(value) - Int64(b'0'))
    }
    if (value >= b'A' && value <= b'F') {
        return Some(Int64(value) - Int64(b'A') + 10)
    }
    if (value >= b'a' && value <= b'f') {
        return Some(Int64(value) - Int64(b'a') + 10)
    }
    return None
}

func isSafeCapability(capability: String): Bool {
    if (capability.size == 0 || capability.size > 256 || !capability.isAscii()) {
        return false
    }
    for (byte in capability) {
        let isLetter = (byte >= b'a' && byte <= b'z') || (byte >= b'A' && byte <= b'Z')
        let isDigit = byte >= b'0' && byte <= b'9'
        if (!isLetter && !isDigit && byte != b'-' && byte != b'_') {
            return false
        }
    }
    return true
}

func isSafeSelectionKey(value: String): Bool {
    if (value.size == 0 || value.size > 64 || !value.isAscii()) {
        return false
    }
    var index = 0
    for (byte in value) {
        let isLetter = (byte >= b'a' && byte <= b'z') || (byte >= b'A' && byte <= b'Z')
        let isDigit = byte >= b'0' && byte <= b'9'
        if ((!isLetter && byte != b'_') && index == 0) {
            return false
        }
        if (!isLetter && !isDigit && byte != b'_' && byte != b'-') {
            return false
        }
        index += 1
    }
    return true
}

func isSafeInteger(value: String): Bool {
    if (value.size == 0 || value.size > 20 || !value.isAscii()) {
        return false
    }
    var index = 0
    for (byte in value) {
        if (index == 0 && byte == b'-') {
            index += 1
            continue
        }
        if (byte < b'0' || byte > b'9') {
            return false
        }
        index += 1
    }
    return true
}

func parseInt64OrZero(value: String): Int64 {
    var result: Int64 = 0
    var negative = false
    var index = 0
    for (byte in value) {
        if (index == 0 && byte == b'-') {
            negative = true
            index += 1
            continue
        }
        result = result * 10 + Int64(byte - b'0')
        index += 1
    }
    return if (negative) { -result } else { result }
}

/// Opaque wire identities (endpoint instances, lease tokens, resource instance
/// ids) are only compared for equality and echoed back: the framing invariant
/// is "bounded ASCII with no whitespace or control bytes", nothing more.
/// Framework-generated endpoint instances are hex, so their first character
/// may be a digit -- isSafeIdentifier rejects those, and the endpoint then
/// refuses its own published identity as an invalid request.
func isSafeOpaqueIdentity(value: String, maxLength: Int64): Bool {
    if (value.size == 0 || value.size > maxLength || !value.isAscii()) {
        return false
    }
    for (byte in value) {
        let isLetter = (byte >= b'a' && byte <= b'z') || (byte >= b'A' && byte <= b'Z')
        let isDigit = byte >= b'0' && byte <= b'9'
        if (!isLetter && !isDigit && byte != b'_' && byte != b'-') {
            return false
        }
    }
    return true
}

func sharedOperationPositionFinite(value: Float64): Bool {
    return value - value == 0.0
}

func sharedOperationSafeOpaqueToken(value: String): Bool {
    if (value.size == 0 || value.size > 256 || !value.isAscii()) { return false }
    for (byte in value) {
        if (byte <= 32 || byte >= 127) { return false }
    }
    return true
}

func sharedOperationSafeMotionReference(value: String): Bool {
    if (value.size == 0 || value.size > 64 || !value.isAscii()) { return false }
    for (byte in value) {
        let isLetter = (byte >= b'a' && byte <= b'z') || (byte >= b'A' && byte <= b'Z')
        let isDigit = byte >= b'0' && byte <= b'9'
        if (!isLetter && !isDigit && byte != b'_' && byte != b'-' && byte != b'.') { return false }
    }
    return true
}

func isSafeIdentifier(value: String, allowFieldDots!: Bool = false): Bool {
    if (value.size == 0 || value.size > 64 || !value.isAscii()) {
        return false
    }
    var index = 0
    for (byte in value) {
        let isLetter = (byte >= b'a' && byte <= b'z') || (byte >= b'A' && byte <= b'Z')
        let isDigit = byte >= b'0' && byte <= b'9'
        if ((!isLetter && byte != b'_') && index == 0) {
            return false
        }
        // Semantic ids come directly from composable component declarations.
        // Hyphens are token-safe and are already accepted for capabilities;
        // rejecting them here made a valid live window look like an oversized
        // response instead of publishing its projection.
        if (!isLetter && !isDigit && byte != b'_' && byte != b'-' && !(allowFieldDots && byte == b'.')) {
            return false
        }
        index += 1
    }
    return true
}

/// Refresh diagnostics are read-only operational context, not caller supplied
/// protocol selectors. Scoped component failures include their public scope
/// and local key, so they need a larger bounded token than an action or
/// window-target identifier while retaining the same ASCII token grammar.
func isSafeWindowDiagnostic(value: String): Bool {
    if (value.size == 0 || value.size > 384 || !value.isAscii()) {
        return false
    }
    for (byte in value) {
        let isLetter = (byte >= b'a' && byte <= b'z') || (byte >= b'A' && byte <= b'Z')
        let isDigit = byte >= b'0' && byte <= b'9'
        if (!isLetter && !isDigit && byte != b'_' && byte != b'-') {
            return false
        }
    }
    return true
}

func isSupportedValueType(valueType: String): Bool {
    return valueType == "STRING" || valueType == "INTEGER" || valueType == "BOOLEAN" || valueType == "TEXT_REPLACEMENTS"
}

func containsId(ids: ArrayList<Int64>, value: Int64): Bool {
    for (candidate in ids) {
        if (candidate == value) {
            return true
        }
    }
    return false
}

func containsArgument(arguments: ArrayList<CjguiSharedOperationActionArgument>, name: String): Bool {
    for (argument in arguments) {
        if (argument.name == name) {
            return true
        }
    }
    return false
}

func containsString(values: ArrayList<String>, value: String): Bool {
    for (candidate in values) {
        if (candidate == value) {
            return true
        }
    }
    return false
}

func containsAction(actions: ArrayList<CjguiSharedOperationActionDescriptor>, actionName: String): Bool {
    for (action in actions) {
        if (action.name == actionName) {
            return true
        }
    }
    return false
}

func sharedReadErrorPayload(reason: String): String {
    return "PROTOCOL ${CJGUI_SHARED_OPERATION_PROTOCOL}\nKIND ERROR\nERROR ${reason}\nEND"
}
func validateSharedRangeRead(rangeRead: CjguiSharedOperationRangeRead,
    requestedResourceId: Int64, requestedStart: Int64, requestedEnd: Int64): ?String {
        if (rangeRead.resourceId != requestedResourceId || rangeRead.version < 0 || rangeRead.start < 0 ||
            rangeRead.end < rangeRead.start || rangeRead.reason.size > 64 || !isSafeIdentifier(rangeRead.reason)) {
            return Some("invalid_range")
        }
        if (rangeRead.isAvailable) {
            if (rangeRead.isVersionConflict || rangeRead.start != requestedStart || rangeRead.end != requestedEnd ||
                rangeRead.content.size != requestedEnd - requestedStart || rangeRead.content.size >
                CJGUI_SHARED_OPERATION_MAX_STRING_BYTES) {
                return Some("invalid_range")
            }
        } else if (rangeRead.content.size != 0) {
            return Some("invalid_range")
        }
    return None
}
func formatSharedRangeRead(rangeRead: CjguiSharedOperationRangeRead,
    requestedResourceId: Int64, requestedStart: Int64, requestedEnd: Int64,
    diagnosticRequest: ?CjguiSharedOperationPendingClientRequest): String {
        if (let Some(request) <- diagnosticRequest) { request.diagnosticMark(14) }
        if (let Some(error) <- validateSharedRangeRead(rangeRead, requestedResourceId, requestedStart, requestedEnd)) {
            return sharedReadErrorPayload(error)
        }
        if (let Some(request) <- diagnosticRequest) { request.diagnosticMark(15) }
        var payload = "PROTOCOL ${CJGUI_SHARED_OPERATION_PROTOCOL}\nKIND RANGE\nAVAILABLE ${rangeRead.isAvailable}\nCONFLICT ${rangeRead.isVersionConflict}\nRESOURCE ${rangeRead.resourceId}\nVERSION ${rangeRead.version}\nRANGE ${rangeRead.start} ${rangeRead.end}\nREASON ${rangeRead.reason}\n"
        if (rangeRead.isAvailable) {
            if (let Some(request) <- diagnosticRequest) { request.diagnosticMark(16) }
            if (let Some(request) <- diagnosticRequest) {
                if (let Some(probe) <- request.encodingProbe) { probe.beforeEncoding(request.leaseId) }
            }
            let hex = encodeUtf8HexValue(rangeRead.content)
            if (let Some(request) <- diagnosticRequest) { request.diagnosticMark(17) }
            payload = "${payload}CONTENT_UTF8_HEX ${rangeRead.content.size} ${hex}\n"
        }
        payload = "${payload}END"
        if (payload.size > CJGUI_SHARED_OPERATION_MAX_FRAME_BYTES - 512) {
            return sharedReadErrorPayload("response_too_large")
        }
        if (let Some(request) <- diagnosticRequest) { request.diagnosticMark(18) }
        return payload
 }
