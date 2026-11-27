package __CJGUI_APP_NAME__

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*

/// Thin Windows host adapter for the shared rule-set consumer. The business
/// controller, generated region, public connection and UI tree are unchanged;
/// only the platform window loop is selected here.
public class CjguiWindowsApplicationHostCompat {
    private let inner: CjguiWindowsApplicationHost

    public init(controller: CjguiComposableUiController,
        configuration!: CjguiMacosApplicationWindowConfiguration =
            CjguiMacosApplicationWindowConfiguration.standard()) {
        inner = CjguiWindowsApplicationHost(controller, configuration: configuration)
    }

    public func window(): CjguiComposableUiWindow { return inner.window() }

    public func attachExternalConnection(connection: CjguiSharedOperationExternalConnection): Bool {
        return inner.attachExternalConnection(connection)
    }

    public func start(): Bool { return inner.start() }

    public func pumpOneTurn(): Bool { return inner.pumpOneTurn() }

    /// The Mac host's value-returning wait maps to one bounded normal turn on
    /// Windows; the caller's readiness loops keep the same convergence checks.
    public func pumpUntilWork(timeoutMs!: UInt32 = 0u32): Bool { return inner.pumpOneTurn() }

    public func isOpen(): Bool { return inner.isOpen() }

    public func requestClose(): Bool {
        return inner.window().requestCloseFromApplication()
    }

    public func close(): Unit { inner.close() }

    public static func stopApplicationLoop(): Unit {
        CjguiWindowsApplicationHost.stopApplicationLoop()
    }
}

/// Normal Windows entry envelope matching the shared consumer's existing
/// `cjguiRunMacosApplication({=> ...})` call site.
public func runWindowsApplication(body: () -> Int64): Int64 {
    return body()
}
