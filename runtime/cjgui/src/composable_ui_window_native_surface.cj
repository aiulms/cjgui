package cjgui

import std.random.*
import std.sync.*
import std.env.*

// This identifier is deliberately separate from the renderer's session token:
// clients may compare it in a window projection, but it grants no native
// operation.  The process nonce prevents a restarted/rebound endpoint from
// reusing a prior window name, while the locked counter makes concurrent
// windows and reopened instances distinct in one process.
private class CjguiComposableUiWindowSessionIdentityAllocator {
    private static let allocationLock = Mutex()
    private static let processNonce = Random().nextUInt64()
    private static var nextWindowGeneration: Int64 = 1

    public static func allocate(): String {
        return synchronized(CjguiComposableUiWindowSessionIdentityAllocator.allocationLock) {
            let generation = CjguiComposableUiWindowSessionIdentityAllocator.nextWindowGeneration
            CjguiComposableUiWindowSessionIdentityAllocator.nextWindowGeneration += 1
            return "cjgui_window_${CjguiComposableUiWindowSessionIdentityAllocator.processNonce}_${generation}"
        }
    }
}

enum CjguiNativeSurfaceStart {
    | Created
    | Failed
    | Discard(String)
}

/// Owns the native surface configuration and publishes its session identity only after all required
/// native settings and the active source declaration have succeeded.
class CjguiWindowNativeSurface {
    private let configuration: CjguiMacosApplicationWindowConfiguration
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let textBinding: CjguiWindowTextBinding
    private let startup: CjguiWindowStartupProgress
    private var currentWindowTitle: String

    init(configuration: CjguiMacosApplicationWindowConfiguration, nativeLifetime: CjguiWindowNativeLifetime,
        nativeOutcome: CjguiWindowNativeOutcome, textBinding: CjguiWindowTextBinding, startup: CjguiWindowStartupProgress) {
        this.configuration = configuration
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.textBinding = textBinding
        this.startup = startup
        this.currentWindowTitle = configuration.title
    }

    func projectionViewport(ownerTurns: CjguiWindowOwnerTurns, candidateCancellation: CjguiWindowCandidateCancellation,
        projectionFailure: CjguiWindowProjectionFailure): ?InternalRendererViewportResult {
        startup.recordPhase("viewport")
        let viewportSpan = ownerTurns.beginOwnerTracePhase(3u32)
        let viewport = internalRendererComposableViewport(nativeLifetime.sessionToken)
        ownerTurns.endOwnerTracePhase(3u32, viewportSpan)
        if (viewport.status != CJGUI_INTERNAL_RENDERER_OK || viewport.width == 0u32 || viewport.height == 0u32) {
            candidateCancellation.cancel("viewport_unavailable")
            let _ = projectionFailure.noteRefreshFailure(if (viewport.status == CJGUI_INTERNAL_RENDERER_OK) {
                CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
            } else {
                viewport.status
            })
            return None
        }
        return Some(viewport)
    }

    func contentBounds(): ?CjguiComposableUiRect {
        if (!nativeLifetime.isOpen) { return None }
        let viewport = internalRendererComposableViewport(nativeLifetime.sessionToken)
        if (viewport.status != CJGUI_INTERNAL_RENDERER_OK || viewport.width == 0u32 || viewport.height == 0u32) {
            return None
        }
        return Some(CjguiComposableUiRect(0, 0, Int64(viewport.width), Int64(viewport.height)))
    }

    func validConfiguration(): Bool {
        if (!configuration.isValid()) {
            nativeOutcome.recordStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
            startup.recordStartFailure("invalid_configuration")
            return false
        }
        return true
    }

    func create(): CjguiNativeSurfaceStart {
        startup.recordPhase("renderer_create")
        let created = internalRendererCreate(
            CjguiInternalRendererConfig(
                windowWidth: configuration.width,
                windowHeight: configuration.height,
                clearColorRed: 0.08,
                clearColorGreen: 0.16,
                clearColorBlue: 0.20,
                clearColorAlpha: 1.0
            )
        )
        if (created.status != CJGUI_INTERNAL_RENDERER_OK || created.token ==
            CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            nativeOutcome.recordStatus(created.status)
            startup.recordStartFailure(if (created.status == CJGUI_INTERNAL_RENDERER_OK) {
                "renderer_create_invalid_token"
            } else {
                "renderer_create_${nativeStatusReason(created.status)}"
            })
            return CjguiNativeSurfaceStart.Failed
        }
        nativeLifetime.publishCreated(created.token)
        textBinding.recordRangeDeltaDeliveryEnabled(false)
        if (configuration.rangeTextEditDeltaDelivery) {
            let deltaStatus = internalRendererSetComposableRangeEditDelta(nativeLifetime.sessionToken, true)
            if (deltaStatus == CJGUI_INTERNAL_RENDERER_OK) {
                textBinding.recordRangeDeltaDeliveryEnabled(true)
            } else {
                nativeOutcome.recordStatus(deltaStatus)
                startup.recordStartFailure("renderer_range_edit_${nativeStatusReason(deltaStatus)}")
                return CjguiNativeSurfaceStart.Discard("start_range_edit_failed")
            }
        }
        nativeOutcome.recordStatus(internalRendererSetWindowTitle(nativeLifetime.sessionToken, configuration.title))
        if (nativeOutcome.status != CJGUI_INTERNAL_RENDERER_OK) {
            startup.recordStartFailure("renderer_title_${nativeStatusReason(nativeOutcome.status)}")
            return CjguiNativeSurfaceStart.Discard("start_title_failed")
        }
        // 新 native 会话不继承旧会话的任何声明：已绑定的正文会话在这里重新声明，
        // 否则该节点的组字相位不会以 kind 52 到达窗口。
        if (textBinding.session.isSome()) {
            let declarationStatus = textBinding.declareNative(nativeLifetime, nativeOutcome)
            if (declarationStatus != CJGUI_INTERNAL_RENDERER_OK) {
                nativeOutcome.recordStatus(declarationStatus)
                startup.recordStartFailure("renderer_owned_text_session_${nativeStatusReason(declarationStatus)}")
                return CjguiNativeSurfaceStart.Discard("start_owned_text_session_failed")
            }
        }
        nativeLifetime.publishWindowIdentity(CjguiComposableUiWindowSessionIdentityAllocator.allocate())
        return CjguiNativeSurfaceStart.Created
    }

    func setWindowTitle(title: String): Bool {
        if (!nativeLifetime.isOpen || nativeLifetime.sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN || title.isEmpty()) {
            return false
        }
        let status = internalRendererSetWindowTitle(nativeLifetime.sessionToken, title)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return false
        }
        currentWindowTitle = title
        return true
    }

    func windowTitle(): String {
        return currentWindowTitle
    }

    func macosSystemWindowState(): ?CjguiMacosApplicationWindowState {
        if (!nativeLifetime.isOpen) { return None }
        let (status, words) = internalRendererMacosWindowState(nativeLifetime.sessionToken)
        return if (status == CJGUI_INTERNAL_RENDERER_OK) { Some(CjguiMacosApplicationWindowState(words)) } else { None }
    }

    func requestMacosFullScreen(enabled: Bool): Bool {
        return nativeLifetime.isOpen && internalRendererRequestFullScreen(nativeLifetime.sessionToken, enabled) == CJGUI_INTERNAL_RENDERER_OK
    }

    private func imageResourceStatusFromNative(result: InternalRendererImageResourceResult): CjguiComposableUiImageResourceStatus {
        if (result.status != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiComposableUiImageResourceStatus("failed", result.status)
        }
        let state = if (result.stateCode == 2u32) {
            "ready"
        } else if (result.stateCode == 1u32) {
            "loading"
        } else if (result.stateCode == 3u32) {
            "failed"
        } else if (result.stateCode == 4u32) {
            "busy"
        } else {
            "unrequested"
        }
        return CjguiComposableUiImageResourceStatus(state, result.status)
    }

    func prepareImageResource(resourcePath: String, resourceId: String, resourceVersion: Int64): CjguiComposableUiImageResourceStatus {
        if (!nativeLifetime.isOpen) {
            return CjguiComposableUiImageResourceStatus("failed", CJGUI_INTERNAL_RENDERER_INVALID_SESSION)
        }
        return imageResourceStatusFromNative(
            internalRendererPrepareComposableImageResource(nativeLifetime.sessionToken, resourcePath, resourceId, resourceVersion))
    }

    func imageResourceStatus(resourcePath: String, resourceId: String, resourceVersion: Int64): CjguiComposableUiImageResourceStatus {
        if (!nativeLifetime.isOpen) {
            return CjguiComposableUiImageResourceStatus("failed", CJGUI_INTERNAL_RENDERER_INVALID_SESSION)
        }
        return imageResourceStatusFromNative(
            internalRendererComposableImageResourceState(nativeLifetime.sessionToken, resourcePath, resourceId, resourceVersion))
    }

    func probeImageTexture(nodeId: Int64): String {
        var found: Int32 = 0
        var hasTexture: Int32 = 0
        var keyLength: Int32 = 0
        var failed: Int32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_probe_image_texture(nativeLifetime.sessionToken, UInt64(nodeId), inout found,
                inout hasTexture, inout keyLength, inout failed)
        }
        return "status=${status} found=${found} texture=${hasTexture} key_len=${keyLength} failed=${failed}"
    }
}

/// Records this start attempt's trace identity while the live owner budget can change during callbacks.
class CjguiWindowStartupTurn {
    private let turns: CjguiWindowOwnerTurns
    private let diagnostics: CjguiWindowDiagnostics
    private var ownsStartupTurn = false
    private var startupTraceStarted = false
    private var startupTraceTurn: Int64 = 0
    private var startupTraceSpan: UInt64 = 0u64
    private var startupTraceSession: UInt64 = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
    private var canStart = true

    init(turns: CjguiWindowOwnerTurns, diagnostics: CjguiWindowDiagnostics) {
        this.turns = turns
        this.diagnostics = diagnostics
        if (let Some(budget) <- turns.budget) {
            if (!budget.isActive()) {
                ownsStartupTurn = budget.begin()
                canStart = ownsStartupTurn
                if (ownsStartupTurn) { startupTraceTurn = budget.turnIdentity() }
            }
        }
    }

    prop available: Bool { get() { return canStart } }

    func beginTrace(lifetime: CjguiWindowNativeLifetime): Unit {
        if (ownsStartupTurn) {
            // The bootstrap has no renderer token yet. Keep that same trace
            // identity through its end, so creation is included and pairing
            // cannot silently switch to the newly created session.
            startupTraceSession = lifetime.sessionToken
            startupTraceSpan = turns.beginOwnerTraceTurn(startupTraceTurn)
            startupTraceStarted = true
        }
    }

    func finish(): Unit {
        if (startupTraceStarted) {
            let _ = cjguiOwnerTraceRecord(2u32, startupTraceSession, UInt64(startupTraceTurn),
                0u64, 0u64, UInt64.Max, 0u32, startupTraceSpan)
        }
        if (ownsStartupTurn) {
            if (let Some(budget) <- turns.budget) {
                let elapsedUs = budget.elapsedWorkMicroseconds()
                if (diagnostics.timingEnabled() && elapsedUs > 16000) {
                    getStdOut().writeln("CJGUI_STARTUP_TURN_OVERRUN turn=${startupTraceTurn} " +
                        "elapsed_us=${elapsedUs} allowance_us=16000")
                    getStdOut().flush()
                }
                budget.end()
            }
        }
        if (startupTraceStarted) {
            cjguiOwnerTraceBoundary(startupTraceSession, UInt64(startupTraceTurn),
                145u32, 0u32, 0u32, 0u64, UInt64.Max)
        }
    }
}
