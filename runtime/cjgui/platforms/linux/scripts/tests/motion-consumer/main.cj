package cjgui_ext_multiwindow

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*
import std.time.*

let stageKey = "stage"
let monitorKey = "monitor"

private class MotionMonitor <: CjguiComposableUiController {
    public func uiSceneVersion(): Int64 { return 1 }

    public func buildUi(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(1, "monitor-root", CjguiComposableUiStyle(padding: 16))
        root.add(cjguiComposableText(2, "monitor-description", "巡检连接保持运行，可重新打开动效窗口。",
            CjguiComposableUiStyle(fontSize: 14.0)))
        return root
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        let _ = event
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private class LinuxMotionDomain <: CjguiSharedOperationDomain & CjguiSharedOperationWindowProjectionTargetProvider &
    CjguiSharedOperationWindowProgressTargetProvider {
    private let owner: MotionOwner
    private let group = CjguiLinuxApplicationHostGroup()
    private var stage: ?MotionWindowController = None
    private var reopenRequested: Bool = false
    private let dark: Bool

    init(owner: MotionOwner, dark: Bool) {
        this.owner = owner
        this.dark = dark
    }

    func openStage(): Bool {
        if (group.isWindowOpen(stageKey)) { return false }
        let controller = MotionWindowController(owner, dark, false)
        let request = group.requestOpen(stageKey, { _ => CjguiLinuxApplicationHost(controller,
            configuration: CjguiMacosApplicationWindowConfiguration("CJGUI · 持续动效", 1230u32, 820u32)) })
        if (let CjguiLinuxWindowRequestStatus.Applied <- request.status()) {
            if (let Some(host) <- group.windowById(request.windowId)) {
                let window = host.window()
                controller.attachWindow(window)
                stage = Some(controller)
                window.requestRefresh()
                getStdOut().writeln("LINUX_MOTION_WINDOW generation=${request.windowId} " +
                    "target=${window.liveWindowSessionIdentity() ?? "none"}")
                getStdOut().flush()
                return true
            }
        }
        return false
    }

    func start(connection: CjguiSharedOperationExternalConnection): Bool {
        let monitor = group.requestOpen(monitorKey, { _ => CjguiLinuxApplicationHost(MotionMonitor(),
            configuration: CjguiMacosApplicationWindowConfiguration("CJGUI · 巡检连接", 330u32, 126u32)) })
        if (let CjguiLinuxWindowRequestStatus.Applied <- monitor.status()) {
            return openStage() && group.attachExternalConnection(connection)
        }
        return false
    }

    func run(): Unit {
        while (group.isOpen()) {
            let _ = group.pumpOneTurn()
            if (let Some(controller) <- stage) {
                if (group.isWindowOpen(stageKey)) {
                    controller.observe()
                } else {
                    controller.close()
                    stage = None
                    getStdOut().writeln("LINUX_MOTION_STAGE_RETIRED")
                    getStdOut().flush()
                }
            }
            if (reopenRequested) {
                reopenRequested = false
                if (!openStage()) {
                    getStdErr().writeln("LINUX_MOTION_REOPEN_FAILED")
                    getStdErr().flush()
                }
            }
        }
    }

    func close(): Bool { return group.closeAll() }

    // Use the same accepted surface as the interactive stage to exercise
    // the shared batch's atomic preflight with Linux-native paint attached.
    func verifyBatchRejections(): Bool {
        let window = match (group.window(stageKey)) {
            case Some(host) => host.window()
            case None => return false
        }
        let first = "semantic:motion-particle-0"
        let second = "semantic:motion-particle-1"
        let before = match (window.acceptedNodeVisualBounds("motion-particle-0")) {
            case Some(rect) => rect
            case None => return false
        }
        let version = owner.version()
        let spec = CjguiComposableUiAnimationSpec.tween(durationMs: 0)
        let invalid = window.animateNodeTranslations([CjguiComposableUiTranslationRequest(first, 16.0, 20.0),
            CjguiComposableUiTranslationRequest(second, Float64.NaN, 8.0)], spec: spec, atTime: MonoTime.now())
        let duplicate = window.animateNodeTranslations([CjguiComposableUiTranslationRequest(first, 20.0, 12.0),
            CjguiComposableUiTranslationRequest(first, 18.0, 8.0)], spec: spec, atTime: MonoTime.now())
        let missing = window.animateNodeTranslations([CjguiComposableUiTranslationRequest(first, 16.0, 20.0),
            CjguiComposableUiTranslationRequest("semantic:retired-motion-id", 0.0, 0.0)], spec: spec, atTime: MonoTime.now())
        let after = window.acceptedNodeVisualBounds("motion-particle-0") ?? before
        let kept = after.x == before.x && after.y == before.y && owner.version() == version
        getStdOut().writeln("LINUX_MOTION_BATCH_REJECTION invalid=${invalid} duplicate=${duplicate} missing=${missing} kept=${kept}")
        getStdOut().flush()
        return invalid == 0 && duplicate == 0 && missing == 0 && kept
    }

    public func resourceType(): String { return owner.resourceType() }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        return owner.contextSnapshot()
    }

    public func executeFromHuman(call: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return owner.executeFromHuman(call)
    }

    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let declarations = owner.actionDescriptors()
        declarations.add(CjguiSharedOperationActionDescriptor("MOTION_REOPEN", "重开动效窗口",
            ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        return declarations
    }

    public func executeFromExternal(call: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        if (call.actionName == "MOTION_REOPEN") {
            let version = owner.version()
            let admitted = !reopenRequested && !group.isWindowOpen(stageKey) && group.isWindowOpen(monitorKey)
            if (admitted) { reopenRequested = true }
            return CjguiSharedOperationActionResult(admitted, false, version, version,
                if (admitted) { "window_reopen_queued" } else { "window_reopen_refused" })
        }
        return owner.executeFromExternal(call)
    }

    public func windowProjectionTargets(): ArrayList<String> {
        let targets = ArrayList<String>()
        for (key in [stageKey, monitorKey]) {
            if (let Some(host) <- group.window(key)) {
                if (let Some(identity) <- host.window().liveWindowSessionIdentity()) {
                    targets.add(identity)
                }
            }
        }
        return targets
    }

    private func liveWindow(target: String): ?CjguiComposableUiWindow {
        for (key in [stageKey, monitorKey]) {
            if (let Some(host) <- group.window(key)) {
                if (host.window().liveWindowSessionIdentity() == Some(target)) { return Some(host.window()) }
            }
        }
        return None
    }

    public func windowProjectionForTarget(target: String): ?CjguiSharedOperationWindowProjection {
        return liveWindow(target).map({ window => window.windowProjection() })
    }

    public func windowProgressForTarget(target: String): ?CjguiSharedOperationWindowProgress {
        return liveWindow(target).map({ window => window.windowProgress() })
    }
}

private func authorization(owner: MotionOwner): CjguiSharedOperationExternalAuthorization {
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>()
    for (action in ["GET_CONTEXT", "GET_WINDOW_TARGETS", "GET_WINDOW_CONTEXT",
        "GET_WINDOW_PROGRESS", "GET_WINDOW_INTERACTION"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, ArrayList<Int64>(), true))
    }
    scopes.add(CjguiSharedOperationExternalActionScope("READ_RANGE", ArrayList<Int64>([MOTION_LANE_INDEX_RESOURCE]), false))
    scopes.add(CjguiSharedOperationExternalActionScope("MOTION_REOPEN", ArrayList<Int64>(), true))
    for (action in owner.actionDescriptors()) {
        scopes.add(CjguiSharedOperationExternalActionScope(action.name, ArrayList<Int64>([MOTION_RESOURCE]), false))
    }
    return CjguiSharedOperationExternalAuthorization("linux-motion-local", "linux-motion-local-consumer", scopes)
}

main(): Int64 {
    let args = getCommandLine()
    let owner = MotionOwner()
    var dark = false
    var checkBatch = false
    var particles: Int64 = 64
    var index: Int64 = 1
    while (index < args.size) {
        if (args[index] == "--dark") { dark = true }
        if (args[index] == "--check-batch") { checkBatch = true }
        if (args[index] == "--particles" && index + 1 < args.size) {
            index += 1
            particles = Int64.parse(args[index])
        }
        index += 1
    }
    owner.configureInitial(particles)
    let domain = LinuxMotionDomain(owner, dark)
    let connection = CjguiSharedOperationExternalConnection(domain, authorization(owner))
    let reads = connection.enableRangeReads(owner) && connection.enableWindowProjectionTargetReads(domain) &&
        connection.enableWindowProgressTargetReads(domain)
    try {
        if (!reads || !domain.start(connection)) { return 3 }
        if (checkBatch && !domain.verifyBatchRejections()) { return 5 }
        if (let Some(info) <- connection.connectionInfo()) {
            getStdOut().writeln("EXT_MOTION_READY DESCRIPTOR_PATH ${info.descriptorPath}")
            getStdOut().flush()
        } else {
            return 4
        }
        domain.run()
        return 0
    } finally {
        let _ = domain.close()
        connection.close()
    }
}
