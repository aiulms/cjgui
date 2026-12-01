package cjgui

import std.env.*

/// A single pending request retains its original owner ticket across layout
/// retries. The window coordinates native focus, final owner adoption, and
/// callback order, while this slot owns the request and its installation debt.
class CjguiWindowSelectionRestoreState {
    private var request: ?CjguiPendingSelectionRestore = None
    private var transfer: UInt64 = 0u64
    private var attempts: Int64 = 0
    private var sceneVersion: Int64 = -1
    private var latestId: Int64 = 0
    private var lastTerminalId: Int64 = -1
    private var lastTerminalReason = "none"
    private var viewportRetryId: Int64 = -1

    func pending(): ?CjguiPendingSelectionRestore { return request }
    func transferId(): UInt64 { return transfer }
    func attemptCount(): Int64 { return attempts }
    func terminalId(): Int64 { return lastTerminalId }
    func terminalReason(): String { return lastTerminalReason }
    func latestRequestId(): Int64 { return latestId }
    func attemptLimitReached(): Bool { return attempts >= 8 }

    func allocateRequestId(): Int64 {
        latestId += 1
        return latestId
    }

    func start(value: CjguiPendingSelectionRestore): Unit {
        request = Some(value)
        attempts = 0
        sceneVersion = -1
    }

    func state(id: Int64): String {
        if (let Some(value) <- request) {
            if (value.id == id) {
                return if (attemptLimitReached()) { "need_prepare_installation" } else { "pending" }
            }
        }
        if (lastTerminalId == id) { return lastTerminalReason }
        return "superseded"
    }

    func observeAttemptScene(version: Int64): Unit {
        if (sceneVersion != version) {
            sceneVersion = version
            attempts = 0
        }
    }

    func recordAttempt(): Unit { attempts += 1 }
    func deferAttempt(): Unit { attempts -= 1 }
    func clearTransfer(): Unit { transfer = 0u64 }

    /// Detach the same request around capture or installation so that it
    /// cannot be seen as a competing choice by those existing entry points.
    func suspendForNativeCapture(): Unit { request = None }

    func resumeAfterNativeCapture(value: CjguiPendingSelectionRestore, nativeTransfer: ?UInt64): Unit {
        request = Some(value)
        if (let Some(id) <- nativeTransfer) { transfer = id }
    }

    func beginTransferInstall(): UInt64 {
        request = None
        attempts += 1
        return transfer
    }

    func resumeAfterTransferInstall(value: CjguiPendingSelectionRestore, nativeTransfer: UInt64): Unit {
        transfer = nativeTransfer
        request = Some(value)
    }

    func deferUntilViewport(id: Int64): Unit { viewportRetryId = id }
    func waitsForViewport(id: Int64): Bool { return viewportRetryId == id }
    func clearViewportRetry(): Unit { viewportRetryId = -1 }
    func removeSettledRequest(): Unit { request = None }

    func recordTerminal(id: Int64, reason: String): Unit {
        lastTerminalId = id
        lastTerminalReason = reason
    }

    func amendTerminalReason(reason: String): Unit { lastTerminalReason = reason }

    /// Retire the native gate for this exact request before publishing its
    /// terminal. A retained native ACK has no authority to repeat owner input.
    func settleNativeRequest(sessionToken: UInt64, request: CjguiPendingSelectionRestore, reason: String,
        drainRecovery: () -> Int64, recoverySettled: () -> Bool): Bool {
        if (internalRendererWindowsSourceSettlementSupported()) {
            let outcome: UInt32 = if (reason == "installed") {
                1u32
            } else if (reason == "binding_changed") {
                4u32
            } else if (reason == "superseded" ||
                reason == "human_selection_superseded" ||
                reason == "identity_superseded" ||
                reason == "input_superseded" ||
                reason == "source_mapping_superseded") {
                3u32
            } else {
                2u32
            }
            var nonce = 0u64
            if (outcome == 1u32) {
                let (readStatus, readNonce) = internalRendererSourceInstallReceipt(
                    sessionToken, UInt64(request.id))
                nonce = if (readStatus != 0) { 0u64 } else { readNonce }
            }
            let finishStatus = internalRendererFinishSourceInstall(
                sessionToken, UInt64(request.id), outcome, nonce)
            if (finishStatus != 0) {
                let _ = drainRecovery()
                getStdOut().writeln(
                    "CJGUI_SEL_RESTORE_SETTLE_RETAINED id=${request.id} reason=${reason} status=${finishStatus}")
                getStdOut().flush()
                // 安装尝试预算与已提交后的 ACK 责任分开：native 尚未明确
                // 受理时不清共享 pending、不记终态；重试只补结算，不重复
                // owner 写入。8 次预算只作热泵退避（同场景不再重复调
                // native），不作清除依据。
                if (attempts < 8) {
                    attempts += 1
                }
                if (finishStatus == CJGUI_INTERNAL_RENDERER_INVALID_SESSION) {
                    // 会话槽已释放：native 不再持有任何责任，可清。
                } else if (finishStatus != CJGUI_INTERNAL_RENDERER_SCENE_STALE) {
                    return false
                } else {
                    let gateState = internalRendererSourceInstallGateState(
                        sessionToken, UInt64(request.id))
                    if (!(gateState[0] == CJGUI_INTERNAL_RENDERER_OK && !gateState[1])) {
                        return false
                    }
                }
            }
            if (outcome != 1u32 && !recoverySettled()) { return false }
        } else {
            let _ = unsafe { cjgui_internal_renderer_set_source_install_gate(sessionToken,
                request.bindingEpoch, UInt64(request.id), 0u8) }
        }
        return true
    }
}
