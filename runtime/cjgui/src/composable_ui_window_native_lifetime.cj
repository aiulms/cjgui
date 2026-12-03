package cjgui

import std.sync.*

/// The live renderer identity and the exact identity awaiting managed cleanup
/// after a successful atomic application exit.
class CjguiWindowNativeLifetime {
    // Mutable view state is owned by exactly one window instance in this process.
    private static let instanceAllocationLock = Mutex()
    private static var nextInstanceToken: Int64 = 1

    static func allocateInstance(): Int64 {
        return synchronized(CjguiWindowNativeLifetime.instanceAllocationLock) {
            let token = CjguiWindowNativeLifetime.nextInstanceToken
            CjguiWindowNativeLifetime.nextInstanceToken += 1
            return token
        }
    }

    private var nativeToken: UInt64 = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
    private var open = false
    private var publishedIdentity = ""
    private var closePending = false
    private var retryReason = ""
    private var retirementToken: UInt64 = 0u64
    private var committedApplicationExit = false

    prop sessionToken: UInt64 { get() { return nativeToken } }
    prop isOpen: Bool { get() { return open } }

    prop windowIdentity: String { get() { return publishedIdentity } }
    prop hasCloseIntent: Bool { get() { return closePending } }
    prop discardReason: String { get() { return retryReason } }

    func publishWindowIdentity(identity: String): Unit { publishedIdentity = identity }

    func liveWindowIdentity(): ?String {
        if (!open || publishedIdentity == "") { return None }
        return Some(publishedIdentity)
    }

    func closeStopsNewOwnerWork(): Bool {
        return internalRendererCloseStopsNewOwnerWork(closePending, retryReason.size > 0)
    }

    func deferDiscard(reason: String): Unit {
        retryReason = reason
        closePending = true
    }

    func takeDiscardRetry(): String {
        let reason = retryReason
        retryReason = ""
        return reason
    }

    func completeDiscard(): Unit {
        retryReason = ""
        closePending = false
    }

    func canStart(): Bool { return !committedApplicationExit && retirementToken == 0u64 }

    func publishCreated(token: UInt64): Unit {
        nativeToken = token
        open = true
    }

    func retireNativeIdentity(): Unit {
        nativeToken = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
        open = false
    }

    func markApplicationExit(token: UInt64): Bool {
        if (!open || token == 0u64 || token != nativeToken || retirementToken != 0u64) { return false }
        retirementToken = token
        committedApplicationExit = true
        retireNativeIdentity()
        return true
    }

    func matchesCommittedRetirement(token: UInt64): Bool {
        return token != 0u64 && retirementToken == token
    }

    func completeCommittedRetirement(): Unit { retirementToken = 0u64 }

    func windowNumber(): Int64 {
        var number: Int64 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_window_number(this.sessionToken, inout number)
        }
        return if (status == CJGUI_INTERNAL_RENDERER_OK) {
            number
        } else {
            0
        }
    }
}
