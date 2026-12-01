// UTF-8 frame encoding and bounded incremental assembly.
package cjgui_shared_operation_core

import std.collection.*

private const CJGUI_SHARED_OPERATION_MAX_HEADER_BYTES: Int64 = 12

/// Experimental bounded UTF-8 frame used by the local transport. A frame is
/// one decimal byte length, a newline and exactly that many UTF-8 bytes.
public class CjguiSharedOperationFrame {
    public static func encode(payload: String): Array<Byte> {
        if (payload.size <= 0 || payload.size > CJGUI_SHARED_OPERATION_MAX_FRAME_BYTES) {
            throw IllegalArgumentException("invalid_frame_payload_size")
        }
        return "${payload.size}\n${payload}".toArray()
    }

    public static func encodeUtf8Hex(value: String): String {
        return encodeUtf8HexValue(value)
    }
}

/// Experimental bounded incremental frame parser. Socket fragmentation cannot
/// split or reinterpret a Unicode payload because conversion happens only when
/// the complete declared byte sequence has arrived.
public class CjguiSharedOperationFrameRead {
    public let isComplete: Bool
    public let isMalformed: Bool
    public let payload: String
    public let reason: String

    public init(isComplete: Bool, isMalformed: Bool, payload: String, reason: String) {
        this.isComplete = isComplete
        this.isMalformed = isMalformed
        this.payload = payload
        this.reason = reason
    }
}

/// Read-only, process-local transport counters for bounded-load diagnosis.
/// They are deliberately not part of the private descriptor or application
/// snapshot: callers cannot use them to infer domain truth or control I/O.
public class CjguiSharedOperationFrameAccumulator {
    private let bytes: ArrayList<Byte>
    private var terminalRead: ?CjguiSharedOperationFrameRead

    public init() {
        this.bytes = ArrayList<Byte>()
        this.terminalRead = None
    }

    public func append(chunk: Array<Byte>, size: Int64): CjguiSharedOperationFrameRead {
        if (let Some(previous) <- terminalRead) {
            if (size == 0) {
                return previous
            }
            return malformed("trailing_data")
        }
        if (size < 0 || size > chunk.size) {
            return malformed("invalid_chunk")
        }
        if (size > 0) {
            bytes.add(all: chunk.slice(0, size))
        }
        if (bytes.size > CJGUI_SHARED_OPERATION_MAX_FRAME_BYTES + CJGUI_SHARED_OPERATION_MAX_HEADER_BYTES) {
            return malformed("frame_too_large")
        }
        let headerEnd = findHeaderEnd()
        if (headerEnd < 0) {
            if (bytes.size > CJGUI_SHARED_OPERATION_MAX_HEADER_BYTES) {
                return malformed("invalid_frame_header")
            }
            return waiting()
        }
        if (headerEnd == 0 || headerEnd > CJGUI_SHARED_OPERATION_MAX_HEADER_BYTES) {
            return malformed("invalid_frame_header")
        }
        if (let Some(payloadSize) <- parsePayloadSize(headerEnd)) {
            let frameSize = headerEnd + 1 + payloadSize
            if (bytes.size < frameSize) {
                return waiting()
            }
            if (bytes.size > frameSize) {
                return malformed("trailing_data")
            }
            try {
                let payload = String.fromUtf8(bytes.toArray().slice(headerEnd + 1, payloadSize))
                let result = CjguiSharedOperationFrameRead(true, false, payload, "")
                terminalRead = Some(result)
                return result
            } catch (_) {
                return malformed("invalid_utf8")
            }
        }
        return malformed("invalid_frame_header")
    }

    private func findHeaderEnd(): Int64 {
        var index = 0
        while (index < bytes.size) {
            if (bytes[index] == b'\n') {
                return index
            }
            index += 1
        }
        return -1
    }

    private func parsePayloadSize(headerEnd: Int64): ?Int64 {
        var value = 0
        var index = 0
        while (index < headerEnd) {
            let valueByte = bytes[index]
            if (valueByte < b'0' || valueByte > b'9') {
                return None
            }
            let digit = Int64(valueByte) - Int64(b'0')
            if (value > (CJGUI_SHARED_OPERATION_MAX_FRAME_BYTES - digit) / 10) {
                return None
            }
            value = value * 10 + digit
            index += 1
        }
        if (value <= 0 || value > CJGUI_SHARED_OPERATION_MAX_FRAME_BYTES) {
            return None
        }
        return Some(value)
    }

    private func waiting(): CjguiSharedOperationFrameRead {
        return CjguiSharedOperationFrameRead(false, false, "", "")
    }

    private func malformed(reason: String): CjguiSharedOperationFrameRead {
        let result = CjguiSharedOperationFrameRead(false, true, "", reason)
        terminalRead = Some(result)
        return result
    }
}
