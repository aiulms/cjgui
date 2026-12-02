package __CJGUI_APP_NAME__

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.env.*

interface PrototypeWorkspacePlatform {
    func openWindow(key: String, controller: CjguiComposableUiController,
        configuration: CjguiMacosApplicationWindowConfiguration): ?String
    func window(key: String, identity: String): ?CjguiComposableUiWindow
    func attachExternalConnection(connection: CjguiSharedOperationExternalConnection): Bool
    func setThemePreference(token: String): Unit
    func pumpOneTurn(): Unit
    func isOpen(): Bool
    func close(): Bool
}

@When[os == "macOS"]
func prototypeCreateWorkspacePlatform(): PrototypeWorkspacePlatform {
    return PrototypeMacosWorkspacePlatform()
}

@When[os == "macOS"]
private class PrototypeMacosWorkspacePlatform <: PrototypeWorkspacePlatform {
    private let app = CjguiMacosApplication()

    public func openWindow(key: String, controller: CjguiComposableUiController,
        configuration: CjguiMacosApplicationWindowConfiguration): ?String {
        return app.openWindow(controller, configuration: configuration).identifier.map({ id => id.value })
    }

    public func window(key: String, identity: String): ?CjguiComposableUiWindow {
        for (identifier in app.windowIdentifiers()) {
            if (identifier.value == identity) { return app.window(identifier) }
        }
        return None
    }

    public func attachExternalConnection(connection: CjguiSharedOperationExternalConnection): Bool {
        return app.attachExternalConnection(connection)
    }
    public func setThemePreference(token: String): Unit { let _ = app.setThemePreference(token) }
    public func pumpOneTurn(): Unit { let _ = app.pumpOneTurn() }
    public func isOpen(): Bool { return app.isOpen() }
    public func close(): Bool {
        app.close()
        return !app.isOpen()
    }
}

@When[os == "Linux"]
func prototypeCreateWorkspacePlatform(): PrototypeWorkspacePlatform {
    return PrototypeLinuxWorkspacePlatform()
}

@When[os == "Linux"]
private class PrototypeLinuxWorkspacePlatform <: PrototypeWorkspacePlatform {
    private let group = CjguiLinuxApplicationHostGroup()

    public func openWindow(key: String, controller: CjguiComposableUiController,
        configuration: CjguiMacosApplicationWindowConfiguration): ?String {
        let request = group.requestOpen(key, { _ => CjguiLinuxApplicationHost(controller,
            configuration: configuration) })
        if (let CjguiLinuxWindowRequestStatus.Applied <- request.status()) {
            if (let Some(host) <- group.windowById(request.windowId)) {
                return host.window().liveWindowSessionIdentity()
            }
        }
        return None
    }

    public func window(key: String, identity: String): ?CjguiComposableUiWindow {
        if (let Some(host) <- group.window(key)) {
            let window = host.window()
            if (window.liveWindowSessionIdentity() == Some(identity)) { return Some(window) }
        }
        return None
    }

    public func attachExternalConnection(connection: CjguiSharedOperationExternalConnection): Bool {
        return group.attachExternalConnection(connection)
    }
    // The content theme is shared. Linux has no separate native window theme
    // preference in this host; the window manager themes its own decoration.
    public func setThemePreference(token: String): Unit { let _ = token }
    public func pumpOneTurn(): Unit { let _ = group.pumpOneTurn() }
    public func isOpen(): Bool { return group.isOpen() }
    public func close(): Bool { return group.closeAll() }
}

@When[os == "macOS"]
func prototypeCreateSingleHost(controller: CjguiComposableUiController,
    configuration: CjguiMacosApplicationWindowConfiguration): CjguiApplicationHost {
    return CjguiMacosApplicationHost(controller, configuration: configuration,
        exitDecisionProvider: controller as CjguiMacosApplicationExitDecisionProvider)
}

@When[os != "macOS"]
func prototypeCreateSingleHost(controller: CjguiComposableUiController,
    configuration: CjguiMacosApplicationWindowConfiguration): CjguiApplicationHost {
    return cjguiCreatePlatformApplicationHost(controller, configuration: configuration)
}


@When[os == "Windows"]
func prototypeCreateWorkspacePlatform(): PrototypeWorkspacePlatform {
    return PrototypeWindowsWorkspacePlatform()
}

// Windows v2 workspace platform: lifecycle wiring over the framework's
// `CjguiWindowsWorkspaceHost`. Business, owners, regions, the public target
// provider and the close policy stay in the shared `PrototypeWorkspaceMultiHost`
// and `PrototypeWorkspaceSession`; nothing here is a second owner or another
// input/selection state machine.
//
// `CjguiWindowsWorkspaceHost` takes every window before `start()` and its one
// public connection before the first window. The shared multi-host instead
// opens the declared windows one after another (each settles its own startup
// before the next opens) and attaches ONE connection after the last one. So
// each logical window owns a single-window host, and this platform starts the
// connection at that turn boundary and drives one fair turn over the hosts.
//
// The host's own `win-…` read-only tokens are never published: the prototype's
// window/region/owner targets stay authoritative, keyed by the real
// `liveWindowSessionIdentity()` of one window instance. A reopen is a new
// instance with a new identity, so the identity of the closed one resolves to
// none and an old request cannot fall into the reopened window.
@When[os == "Windows"]
private class PrototypeWindowsWindowSlot {
    let key: String
    let host: CjguiWindowsWorkspaceHost
    // The host calls the factory again for a reopen; `openWindow` installs the
    // freshly built controller of that generation first.
    var factoryController: CjguiComposableUiController
    var registered: Bool = false

    init(key: String, controller: CjguiComposableUiController) {
        this.key = key
        this.factoryController = controller
        this.host = CjguiWindowsWorkspaceHost(maximumWindowCount: 1)
    }
}

@When[os == "Windows"]
private class PrototypeWindowsWorkspacePlatform <: PrototypeWorkspacePlatform {
    // Each single-window host holds exactly one entry under this fixed id: the
    // declared window key stays with the slot, never with the host's own tokens.
    private static let HOST_WINDOW_ID: String = "window"
    private static let MAXIMUM_EXTERNAL_ACTIONS: UInt32 = 16u32
    private static let IDLE_WAIT_MS: UInt32 = 4u32

    private let slots: ArrayList<PrototypeWindowsWindowSlot> = ArrayList<PrototypeWindowsWindowSlot>()
    private var externalConnection: ?CjguiSharedOperationExternalConnection = None
    private var closed: Bool = false
    private var waitIndex: Int64 = 0

    private func trace(text: String): Unit {
        getStdErr().writeln("PROTOTYPE_TRACE ws_platform ${text}")
        getStdErr().flush()
    }

    /// A failed open is named and leaves no half-started window behind.
    private func fail(stage: String, key: String, reason: String): ?String {
        trace("window=${key} stage=${stage} failed reason=${reason}")
        return None
    }

    private func slotFor(key: String): ?PrototypeWindowsWindowSlot {
        for (slot in slots) {
            if (slot.key == key) { return Some(slot) }
        }
        return None
    }

    private func retire(slot: PrototypeWindowsWindowSlot): Unit {
        slot.host.close()
        var index: Int64 = 0
        while (index < slots.size) {
            if (refEq(slots[index], slot)) {
                let _ = slots.remove(at: index)
                return
            }
            index += 1
        }
    }

    private func openSlotCount(): Int64 {
        var count: Int64 = 0
        for (slot in slots) {
            if (slot.host.isOpen()) { count += 1 }
        }
        return count
    }

    /// The live identity of one window INSTANCE; none once it is closed.
    private func liveIdentity(window: CjguiComposableUiWindow): ?String {
        return window.liveWindowSessionIdentity()
    }

    public func openWindow(key: String, controller: CjguiComposableUiController,
        configuration: CjguiMacosApplicationWindowConfiguration): ?String {
        if (closed) { return fail("open", key, "platform_closed") }
        if (!configuration.isValid()) { return fail("open", key, "invalid_window_configuration") }
        if (slotFor(key).isNone()) {
            slots.add(PrototypeWindowsWindowSlot(key, controller))
        }
        let slot = slotFor(key).getOrThrow()
        // The host calls the factory again for a reopen: install this
        // generation's controller before any (re)start.
        slot.factoryController = controller
        if (slot.registered) {
            if (slot.host.isWindowOpen(PrototypeWindowsWorkspacePlatform.HOST_WINDOW_ID)) {
                return fail("open", key, "window_already_open")
            }
            if (!slot.host.reopenWindow(PrototypeWindowsWorkspacePlatform.HOST_WINDOW_ID)) {
                retire(slot)
                return fail("reopen", key, "host_reopen_refused")
            }
        } else {
            slot.registered = true
            let registered = slot.host.addWindow(PrototypeWindowsWorkspacePlatform.HOST_WINDOW_ID,
                configuration.title, configuration.width, configuration.height,
                { => slot.factoryController })
            if (!registered) {
                retire(slot)
                return fail("register", key, "host_add_window_refused")
            }
            if (!slot.host.start()) {
                let reason = slot.host.startFailureReason()
                retire(slot)
                return fail("start", key, "host_${reason}")
            }
        }
        if (let Some(window) <- slot.host.window(PrototypeWindowsWorkspacePlatform.HOST_WINDOW_ID)) {
            if (let Some(identity) <- liveIdentity(window)) {
                trace("window=${key} opened identity=${identity}")
                return Some(identity)
            }
        }
        retire(slot)
        return fail("open", key, "window_has_no_live_session_identity")
    }

    public func window(key: String, identity: String): ?CjguiComposableUiWindow {
        if (let Some(slot) <- slotFor(key)) {
            if (let Some(window) <- slot.host.window(PrototypeWindowsWorkspacePlatform.HOST_WINDOW_ID)) {
                if (liveIdentity(window) == Some(identity)) { return Some(window) }
            }
        }
        return None
    }

    public func attachExternalConnection(connection: CjguiSharedOperationExternalConnection): Bool {
        if (closed || externalConnection.isSome() || openSlotCount() == 0) { return false }
        // The shared multi-host attaches its one public endpoint after the
        // declared windows opened: start it at this turn boundary, before the
        // first ordinary turn serves an action.
        if (!connection.start()) { return false }
        externalConnection = Some(connection)
        return true
    }

    // The content theme is shared by the session. This Windows host has no
    // separate native window theme preference to install.
    public func setThemePreference(token: String): Unit { let _ = token }

    /// One bounded ordinary turn: at most `PrototypeWindowsWorkspacePlatform.MAXIMUM_EXTERNAL_ACTIONS`
    /// public actions, then every open window drains its own native and owner
    /// work once. Exactly one window gets the bounded idle wait (round robin),
    /// so an idle window does not spin the process and none starves another.
    public func pumpOneTurn(): Unit {
        if (closed) { return }
        if (let Some(connection) <- externalConnection) {
            var served: UInt32 = 0u32
            while (served < PrototypeWindowsWorkspacePlatform.MAXIMUM_EXTERNAL_ACTIONS) {
                if (!connection.pump(0u32)) { break }
                served += 1u32
            }
            if (connection.consumeWindowRefreshRequest()) {
                for (slot in slots) {
                    if (let Some(window) <- slot.host.window(PrototypeWindowsWorkspacePlatform.HOST_WINDOW_ID)) {
                        if (window.isOpen()) { window.requestRefresh() }
                    }
                }
            }
        }
        let openCount = openSlotCount()
        if (openCount == 0) { return }
        let waiting = waitIndex % openCount
        var index: Int64 = 0
        for (slot in slots) {
            if (!slot.host.isOpen()) { continue }
            let idleWait: UInt32 = if (index == waiting) { PrototypeWindowsWorkspacePlatform.IDLE_WAIT_MS } else { 0u32 }
            let _ = slot.host.pumpOneTurn(idleWaitMs: idleWait)
            index += 1
        }
        waitIndex = (waitIndex + 1) % openCount
    }

    public func isOpen(): Bool {
        return !closed && openSlotCount() > 0
    }

    /// Close every still-open window through the host's ordinary native
    /// shutdown, then retire the public endpoint.
    public func close(): Bool {
        if (closed) { return true }
        for (slot in slots) { slot.host.close() }
        slots.clear()
        if (let Some(connection) <- externalConnection) {
            connection.close()
            externalConnection = None
        }
        closed = true
        return true
    }
}
