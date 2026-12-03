package cjgui

/// The live renderer identity and the exact identity awaiting managed cleanup
/// after a successful atomic application exit.
class CjguiWindowNativeLifetime {
    private var nativeToken: UInt64 = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
    private var open = false
    private var retirementToken: UInt64 = 0u64
    private var committedApplicationExit = false

    prop sessionToken: UInt64 { get() { return nativeToken } }
    prop isOpen: Bool { get() { return open } }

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
}
