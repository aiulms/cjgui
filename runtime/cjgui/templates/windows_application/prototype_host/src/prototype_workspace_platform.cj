package __CJGUI_APP_NAME__

import cjgui.*
import cjgui_shared_operation_core.*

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

@When[os == "Windows"]
private class PrototypeWindowsWorkspacePlatform <: PrototypeWorkspacePlatform {
    public func openWindow(key: String, controller: CjguiComposableUiController,
        configuration: CjguiMacosApplicationWindowConfiguration): ?String { return None }
    public func window(key: String, identity: String): ?CjguiComposableUiWindow { return None }
    public func attachExternalConnection(connection: CjguiSharedOperationExternalConnection): Bool { return false }
    public func setThemePreference(token: String): Unit { let _ = token }
    public func pumpOneTurn(): Unit {}
    public func isOpen(): Bool { return false }
    public func close(): Bool { return true }
}
