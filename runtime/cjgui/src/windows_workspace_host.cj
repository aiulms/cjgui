// Framework-owned Windows multi-window workspace host (experimental).
//
// It owns only the ordinary application loop and window lifecycle for
// applications that project one shared owner into several real top-level
// windows in the SAME process. Every window is an independent
// CjguiComposableUiWindow with its own native session, event queue, input focus
// and D3D presentation; the shared document/business owner stays with the
// application (one owner, many views). The host exposes optional read-only
// window target discovery so a public client can address one exact live window
// instead of guessing from focus or array order.
//
// Boundary: the renderer still owns HWND creation, message dispatch and D3D
// presentation. This class adds no private protocol, no second owner and no
// substitute for the platform bridge.
package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.random.*

private class CjguiWindowsWorkspaceWindowEntry {
    let id: String
    let title: String
    let width: UInt32
    let height: UInt32
    let factory: () -> CjguiComposableUiController
    var window: ?CjguiComposableUiWindow = None
    var controller: ?CjguiComposableUiController = None
    var deferInitialProjection: Bool = false
    var initiallyOpen: Bool = true
    /// Monotonic logical generation of this window's live identity. A reopen
    /// gets a new generation, so an old read-only target token cannot resolve to
    /// the reopened window even when its scene/version value happens to match.
    var generation: Int64 = 0
    var wasOpen: Bool = false

    init(id: String, title: String, width: UInt32, height: UInt32,
        factory: () -> CjguiComposableUiController) {
        this.id = id
        this.title = title
        this.width = width
        this.height = height
        this.factory = factory
    }
}

/// Actual result of one reopen request that had to be queued because the host
/// was pumping a turn. The request's immediate `true` answer only means the
/// request was accepted; an application must persist an "open" layout only
/// after this outcome reports `opened`.
public class CjguiWindowsWorkspaceWindowReopenOutcome {
    /// The registered logical window id.
    public let id: String
    /// True only when a live window (newly created, or already open for a
    /// duplicate request) now answers this logical id.
    public let opened: Bool
    /// Generation of the live window when `opened`; 0 when creation failed.
    public let generation: Int64

    public init(id: String, opened: Bool, generation: Int64) {
        this.id = id
        this.opened = opened
        this.generation = generation
    }
}

@When[os == "Windows"]
public class CjguiWindowsWorkspaceHost <: CjguiSharedOperationWindowProjectionTargetProvider &
    CjguiSharedOperationWindowProgressTargetProvider {
    private let maximumWindowCountValue: Int64
    private var externalConnection: ?CjguiSharedOperationExternalConnection
    private let entries: ArrayList<CjguiWindowsWorkspaceWindowEntry> = ArrayList<CjguiWindowsWorkspaceWindowEntry>()
    private let deferredReopens: ArrayList<String> = ArrayList<String>()
    private let deferredReopenOutcomes: ArrayList<CjguiWindowsWorkspaceWindowReopenOutcome> =
        ArrayList<CjguiWindowsWorkspaceWindowReopenOutcome>()
    private let retiredWindowIdsValue: ArrayList<String> = ArrayList<String>()
    private var nextWindowGeneration: Int64 = 0
    private var prepared: Bool = false
    private var started: Bool = false
    private var closed: Bool = false
    private var preparedCallback: ?(String, CjguiComposableUiWindow) -> Unit = None
    private var pumping: Bool = false
    private var waitWindowIndex: Int64 = 0
    private var turnCountValue: Int64 = 0
    private var lastExternalActions: Int64 = 0
    private var lastWaitBudgetMs: UInt32 = 0u32
    private var targetReadsEnabled: Bool = false
    private var startFailureValue: String = ""
    private let incarnationValue: String = makeIncarnation()

    /// `maximumWindowCount` bounds one process's live windows. A negative value
    /// is rejected at `addWindow`, not clamped silently.
    public init(maximumWindowCount!: Int64 = 8,
        externalConnection!: ?CjguiSharedOperationExternalConnection = None) {
        this.maximumWindowCountValue = maximumWindowCount
        this.externalConnection = externalConnection
    }

    /// Register one logical window and its controller factory. Only valid before
    /// `start()`. `id` is an application-owned logical address: ASCII letters,
    /// digits, '-' and '_' (it becomes part of public window target tokens).
    public func addWindow(id: String, title: String, width: UInt32, height: UInt32,
        factory: () -> CjguiComposableUiController, initiallyOpen!: Bool = true): Bool {
        if (started || closed) { return false }
        if (!validWindowId(id) || title.size == 0 || width == 0u32 || height == 0u32) { return false }
        if (Int64(entries.size) >= maximumWindowCountValue) { return false }
        for (entry in entries) { if (entry.id == id) { return false } }
        let entry = CjguiWindowsWorkspaceWindowEntry(id, title, width, height, factory)
        entry.initiallyOpen = initiallyOpen
        entries.add(entry)
        return true
    }

    /// Per-application-run incarnation used in every public window target. It
    /// changes on every process start, so a target from a previous run cannot
    /// resolve in a new descriptor even when the logical id/generation and all
    /// numeric versions happen to be equal.
    public func incarnation(): String { return incarnationValue }

    /// 48 random bits in lowercase hex: identifier-safe and short enough to stay
    /// well inside the protocol's 64-byte window-target bound.
    private static func makeIncarnation(): String {
        let digits = "0123456789abcdef"
        let value = Random().nextUInt64()
        let builder = StringBuilder()
        var index = 0
        while (index < 12) {
            let shift = UInt64((11 - index) * 4)
            let nibble = Int64((value >> shift) & 0xF)
            builder.append(digits[nibble..nibble + 1])
            index += 1
        }
        return builder.toString()
    }

    /// Attach the one public endpoint this host pumps. Must be called before
    /// `start()`; the host starts and closes it together with the window set.
    public func attachExternalConnection(connection: CjguiSharedOperationExternalConnection): Bool {
        if (started || closed) { return false }
        if (let Some(_) <- this.externalConnection) { return false }
        this.externalConnection = Some(connection)
        return true
    }

    /// Register the application callback invoked after one window object (and
    /// its controller) was created but before the window starts its native
    /// session. The application binds the controller to the window and attaches
    /// its regions here; reopen uses the same callback with a NEW window.
    public func setPreparedCallback(callback: (String, CjguiComposableUiWindow) -> Unit): Unit {
        preparedCallback = Some(callback)
    }

    /// Create every registered window object and controller without starting
    /// native sessions yet. A consumer uses this to bind controllers/regions to
    /// their exact window before the first scene is built.
    public func prepare(): Bool {
        if (closed) { return false }
        if (prepared) { return true }
        if (entries.size == 0) { return false }
        var index = 0
        var created = 0
        for (entry in entries) {
            if (!entry.initiallyOpen) { continue }
            if (!createEntryWindow(entry, index > 0)) {
                close()
                return false
            }
            index += 1
            created += 1
        }
        if (created == 0) { return false }
        prepared = true
        return true
    }

    /// The controller created for one window (available after `prepare` or
    /// `start`; a reopen replaces it with a fresh instance from the factory).
    public func controller(id: String): ?CjguiComposableUiController {
        let entry = match (entryFor(id)) {
            case Some(value) => value
            case None => return None
        }
        return entry.controller
    }

    /// Create and start every registered window. Later windows start with a
    /// deferred initial projection so the first window's cold layout is not
    /// duplicated per sibling in the same turn.
    public func start(): Bool {
        if (closed) { return false }
        if (started) { return true }
        if (entries.size == 0) { return false }
        if (!prepare()) {
            startFailureValue = "prepare"
            return false
        }
        var openCount = 0
        for (entry in entries) {
            if (!entry.initiallyOpen) { continue }
            if (!startEntryWindow(entry, openCount > 0)) {
                startFailureValue = "window:${entry.id}"
                close()
                return false
            }
            openCount += 1
        }
        if (let Some(target) <- this.externalConnection) {
            if (!targetReadsEnabled) {
                let _ = target.enableWindowProjectionTargetReads(this)
                let _ = target.enableWindowProgressTargetReads(this)
                targetReadsEnabled = true
            }
            if (!target.start()) {
                startFailureValue = "connection"
                close()
                return false
            }
        }
        started = true
        return true
    }

    /// One bounded ordinary application turn: at most `maximumExternalActions`
    /// public actions are served, then each open window drains its own native
    /// and owner work once. Exactly one window gets a bounded idle wait per turn
    /// (round robin), so no single window starves the others and an idle window
    /// does not spin the process.
    public func pumpOneTurn(maximumExternalActions!: UInt32 = 16u32,
        idleWaitMs!: UInt32 = 4u32): Bool {
        if (!started || closed) { return false }
        pumping = true
        turnCountValue += 1
        var externalActions: Int64 = 0
        if (let Some(target) <- this.externalConnection) {
            var served = 0u32
            while (served < maximumExternalActions) {
                if (!target.pump(0u32)) { break }
                served += 1
                externalActions += 1
            }
            if (target.consumeWindowRefreshRequest()) {
                for (entry in entries) {
                    if (let Some(window) <- entry.window) {
                        if (window.isOpen()) { window.requestRefresh() }
                    }
                }
            }
        }
        // Reopens requested during a turn are deferred to a later turn boundary;
        // native window creation is never nested inside another window's turn.
        serviceDeferredReopens()
        var waitIndex: Int64 = 0
        let openCount = openWindowCount()
        if (openCount > 0) {
            waitIndex = waitWindowIndex % openCount
            waitWindowIndex = (waitWindowIndex + 1) % openCount
        }
        var index = 0
        var waitBudget: UInt32 = 0u32
        for (entry in entries) {
            let window = match (entry.window) {
                case Some(value) => value
                case None => continue
            }
            if (!window.isOpen()) { continue }
            let timeout: UInt32 = if (index == waitIndex && waitBudget == 0u32 && openCount > 0) {
                idleWaitMs
            } else { 0u32 }
            if (timeout != 0u32) { waitBudget = timeout }
            let _ = window.pump(timeout)
            let _ = window.refreshIfNeeded()
            index += 1
        }
        lastExternalActions = externalActions
        lastWaitBudgetMs = waitBudget
        reapClosedWindows()
        pumping = false
        return true
    }

    /// Start a closed, previously registered window again. Its new live identity
    /// gets a newer generation; callers may not reuse the old target token.
    public func reopenWindow(id: String): Bool {
        if (!started || closed) { return false }
        let entry = match (entryFor(id)) {
            case Some(value) => value
            case None => return false
        }
        if (let Some(window) <- entry.window) {
            if (window.isOpen()) { return false }
        }
        if (pumping) {
            // One logical request per window while a turn is running: native
            // window creation is never nested inside another window's turn.
            // The actual result is reported through `takeReopenOutcomes()`.
            var alreadyQueued = false
            for (queued in deferredReopens) {
                if (queued == id) { alreadyQueued = true; break }
            }
            if (!alreadyQueued) { deferredReopens.add(id) }
            return true
        }
        if (!entryExists(entry.id)) { return false }
        let created = createEntryWindow(entry, openWindowCount() > 0)
        if (!created) { return false }
        return startEntryWindow(entry, openWindowCount() > 0)
    }

    /// Ask the controller's own close decision (save/discard/cancel policy).
    /// A refusal leaves the window and every shared owner untouched.
    public func closeWindow(id: String): Bool {
        let entry = match (entryFor(id)) {
            case Some(value) => value
            case None => return false
        }
        let window = match (entry.window) {
            case Some(value) => value
            case None => return false
        }
        if (!window.isOpen()) { return false }
        return window.requestCloseFromApplication()
    }

    public func isOpen(): Bool {
        if (!started || closed) { return false }
        return openWindowCount() > 0
    }

    /// True once every registered live window has accepted at least one scene.
    public func allWindowsAccepted(): Bool {
        var any = false
        for (entry in entries) {
            if (let Some(window) <- entry.window) {
                if (!window.isOpen()) { continue }
                any = true
                if (window.acceptedNodeCount() <= 0) { return false }
            }
        }
        return any
    }

    public func openWindowCount(): Int64 {
        var count: Int64 = 0
        for (entry in entries) {
            if (let Some(window) <- entry.window) {
                if (window.isOpen()) { count += 1 }
            }
        }
        return count
    }

    public func windowCount(): Int64 { return Int64(entries.size) }

    /// Named reason of the last failed `start()` (empty on success).
    public func startFailureReason(): String { return startFailureValue }

    public func windowIds(): ArrayList<String> {
        let result = ArrayList<String>()
        for (entry in entries) { result.add(entry.id) }
        return result
    }

    public func window(id: String): ?CjguiComposableUiWindow {
        let entry = match (entryFor(id)) {
            case Some(value) => value
            case None => return None
        }
        return entry.window
    }

    public func isWindowOpen(id: String): Bool {
        return match (window(id)) {
            case Some(value) => value.isOpen()
            case None => false
        }
    }

    public func windowGeneration(id: String): Int64 {
        return match (entryFor(id)) {
            case Some(value) => value.generation
            case None => 0
        }
    }

    /// Current read-only target token for one live window, or "" when closed.
    public func windowTargetToken(id: String): String {
        if (!isWindowOpen(id)) { return "" }
        return "win-${incarnationValue}-${id}-${windowGeneration(id)}"
    }

    /// Consume the ids of windows that closed since the previous call, in close
    /// order. The application uses this to persist logical workspace changes.
    public func takeRetiredWindowIds(): ArrayList<String> {
        let result = ArrayList<String>(retiredWindowIdsValue)
        retiredWindowIdsValue.clear()
        return result
    }

    /// Consume the actual results of reopen requests that were queued during a
    /// turn, in request order. A queued `reopenWindow` only accepted the
    /// request; the application must read the outcome before recording the
    /// window as open in its own saved layout.
    public func takeReopenOutcomes(): ArrayList<CjguiWindowsWorkspaceWindowReopenOutcome> {
        let result = ArrayList<CjguiWindowsWorkspaceWindowReopenOutcome>(deferredReopenOutcomes)
        deferredReopenOutcomes.clear()
        return result
    }

    public func turns(): Int64 { return turnCountValue }

    public func lastTurnExternalActionCount(): Int64 { return lastExternalActions }

    public func lastTurnIdleWaitMs(): UInt32 { return lastWaitBudgetMs }

    /// Close the host: close every still-open window through the same native
    /// session shutdown as an ordinary close, then retire the external endpoint.
    public func close(): Unit {
        if (closed) { return }
        closed = true
        for (entry in entries) {
            if (let Some(window) <- entry.window) {
                if (window.isOpen()) { window.close() }
            }
            entry.window = None
        }
        if (let Some(target) <- this.externalConnection) { target.close() }
    }

    // ---- read-only window target discovery --------------------------------
    public func windowProjectionTargets(): ArrayList<String> {
        let result = ArrayList<String>()
        for (entry in entries) {
            if (isWindowOpen(entry.id)) {
                result.add("win-${incarnationValue}-${entry.id}-${entry.generation}")
            }
        }
        return result
    }

    public func windowProjectionForTarget(target: String): ?CjguiSharedOperationWindowProjection {
        let entry = match (entryForTarget(target)) {
            case Some(value) => value
            case None => return None
        }
        return match (entry.window) {
            case Some(window) => if (window.isOpen()) { Some(window.windowProjection()) } else { None }
            case None => None
        }
    }

    public func windowProgressForTarget(target: String): ?CjguiSharedOperationWindowProgress {
        let entry = match (entryForTarget(target)) {
            case Some(value) => value
            case None => return None
        }
        return match (entry.window) {
            case Some(window) => if (window.isOpen()) { Some(window.windowProgress()) } else { None }
            case None => None
        }
    }

    // ---- internals --------------------------------------------------------
    private func validWindowId(id: String): Bool {
        if (id.size == 0 || id.size > 64) { return false }
        for (byte in id.toArray()) {
            let ok = (byte >= 0x30u8 && byte <= 0x39u8) || (byte >= 0x41u8 && byte <= 0x5Au8) ||
                (byte >= 0x61u8 && byte <= 0x7Au8) || byte == 0x2Du8 || byte == 0x5Fu8
            if (!ok) { return false }
        }
        return true
    }

    private func entryFor(id: String): ?CjguiWindowsWorkspaceWindowEntry {
        for (entry in entries) {
            if (entry.id == id) { return Some(entry) }
        }
        return None
    }

    private func entryForTarget(target: String): ?CjguiWindowsWorkspaceWindowEntry {
        let prefix = "win-${incarnationValue}-"
        if (!target.startsWith(prefix)) { return None }
        let rest = target[prefix.size..]
        let bytes = rest.toArray()
        var separator: Int64 = -1
        var scan = bytes.size - 1
        while (scan >= 0) {
            if (bytes[scan] == b'-') { separator = scan; break }
            scan -= 1
        }
        if (separator < 0) { return None }
        let id = rest[..separator]
        let generationText = rest[separator + 1..]
        let generation = try { Int64.parse(generationText) } catch (_) { return None }
        let entry = match (entryFor(id)) {
            case Some(value) => value
            case None => return None
        }
        if (entry.generation != generation || !isWindowOpen(id)) { return None }
        return Some(entry)
    }

    private func entryExists(id: String): Bool {
        return match (entryFor(id)) {
            case Some(_) => true
            case None => false
        }
    }

    /// Create one window object + controller object. No native session starts
    /// here; `startEntryWindow` does that after the application had a chance to
    /// bind the controller/regions through the prepared callback.
    private func createEntryWindow(entry: CjguiWindowsWorkspaceWindowEntry,
        deferInitialProjection: Bool): Bool {
        if (closed) { return false }
        if (let Some(window) <- entry.window) {
            if (window.isOpen()) { return false }
        }
        nextWindowGeneration += 1
        let controller = entry.factory()
        // The workspace host is the ordinary multi-window consumer for owned
        // range-text documents. Enable the same range-edit delta delivery used
        // by the accepted-selection transaction so a restored initial caret can
        // be committed into the keyboard session instead of only painted on the
        // native proxy. Without this flag requestTextSelectionRestore can only
        // update the proxy and the first Shift+Left reports at_document_start.
        let window = CjguiComposableUiWindow(controller,
            configuration: CjguiMacosApplicationWindowConfiguration(entry.title,
                entry.width, entry.height, rangeTextEditDeltaDelivery: true))
        entry.window = Some(window)
        entry.controller = Some(controller)
        entry.deferInitialProjection = deferInitialProjection
        entry.generation = nextWindowGeneration
        if (let Some(callback) <- preparedCallback) {
            callback(entry.id, window)
        }
        return true
    }

    private func startEntryWindow(entry: CjguiWindowsWorkspaceWindowEntry,
        deferInitialProjection: Bool): Bool {
        let window = match (entry.window) {
            case Some(value) => value
            case None => return false
        }
        if (window.isOpen()) { return false }
        var failed = false
        match (window.startForApplicationWindow(deferInitialProjection)) {
            case StartFailed => failed = true
            case _ => failed = false
        }
        if (failed) {
            window.close()
            return false
        }
        entry.wasOpen = true
        return true
    }

    private func serviceDeferredReopens(): Unit {
        if (deferredReopens.size == 0) { return }
        let pending = ArrayList<String>(deferredReopens)
        deferredReopens.clear()
        for (id in pending) {
            let entry = match (entryFor(id)) {
                case Some(value) => value
                case None =>
                    deferredReopenOutcomes.add(
                        CjguiWindowsWorkspaceWindowReopenOutcome(id, false, 0))
                    continue
            }
            var open = false
            if (let Some(window) <- entry.window) {
                open = window.isOpen()
            }
            if (!open) {
                // A window registered with initiallyOpen=false (or one whose
                // last live window was retired in an earlier run) has no window
                // object yet. A deferred reopen must create and start it exactly
                // like the immediate path, not skip it because there is no
                // object to reuse.
                let deferInitialProjection = openWindowCount() > 0
                var started = false
                if (createEntryWindow(entry, deferInitialProjection)) {
                    started = startEntryWindow(entry, deferInitialProjection)
                }
                if (started) {
                    open = true
                } else {
                    // Named failure cleanup: leave no half-built window object
                    // behind, so a later reopen starts from a fresh generation
                    // and the application can record this window as closed.
                    entry.window = None
                    entry.controller = None
                }
            }
            let generation = if (open) { entry.generation } else { 0 }
            deferredReopenOutcomes.add(CjguiWindowsWorkspaceWindowReopenOutcome(id, open, generation))
        }
    }

    private func reapClosedWindows(): Unit {
        for (entry in entries) {
            if (let Some(window) <- entry.window) {
                if (!window.isOpen() && entry.wasOpen) {
                    entry.wasOpen = false
                    retiredWindowIdsValue.add(entry.id)
                }
            }
        }
    }
}
