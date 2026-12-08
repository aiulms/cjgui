package cjgui_mixed_form_starter

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.env.*

/// Routes the public target protocol to the two existing document surfaces.
/// The endpoint nonce keeps a saved target from addressing a later process.
@When[os == "Linux"]
private class MixedLinuxTargets <: CjguiSharedOperationTargetedGeneratedUiProvider &
    CjguiSharedOperationWindowProjectionTargetProvider & CjguiSharedOperationWindowProgressTargetProvider {
    private let window: CjguiComposableUiWindow
    private let windowId: String
    private let details: CjguiGeneratedUiWindowRegion
    private let summary: CjguiGeneratedUiWindowRegion

    init(window: CjguiComposableUiWindow, endpoint: String, controller: MixedFormController) {
        this.window = window
        this.windowId = "preset-" + endpoint
        this.details = controller.region
        this.summary = controller.summarySurface()
    }

    private func surface(target: String): ?CjguiGeneratedUiWindowRegion {
        if (!window.isOpen()) { return None }
        if (target == windowId + "-main") { return Some(details) }
        if (target == windowId + "-summary") { return Some(summary) }
        return None
    }

    public func uiTargetsPayload(): String {
        if (!window.isOpen()) { return "" }
        return "TARGET ${windowId}-main ${windowId}/main window=${windowId} region=main window_generation=1 binding=1\n" +
            "TARGET ${windowId}-summary ${windowId}/summary window=${windowId} region=summary window_generation=1 binding=1"
    }

    public func targetedCapabilitiesPayload(target: String): String {
        if (let Some(region) <- surface(target)) {
            let key = if (target.endsWith("-main")) { "main" } else { "summary" }
            return "TARGET ${target}\nWINDOW ${windowId}\nWINDOW_GENERATION 1\nREGION ${key}\n" +
                "BINDING_GENERATION 1\n" + region.capabilitiesPayload()
        }
        return ""
    }

    public func targetedStructurePayload(target: String): String {
        if (let Some(region) <- surface(target)) {
            let state = region.sceneState()
            return "TARGET ${target}\nSTRUCTURE_VERSION ${region.acceptedStructureVersion()}\n" +
                "CANDIDATE_VERSION ${region.candidateStructureVersion()}\n" +
                "SCENE_STATE ${if (state.size > 0) { state } else { "none" }}\n" +
                region.acceptedStructurePayload()
        }
        return ""
    }

    public func targetedSubmitStructure(target: String, candidatePayload: String,
        expectedVersion: Int64): CjguiSharedOperationGeneratedUiSubmit {
        if (let Some(region) <- surface(target)) {
            let result = region.submitStructure(candidatePayload, expectedVersion)
            if (result.accepted) { window.requestRefresh() }
            return result
        }
        return CjguiSharedOperationGeneratedUiSubmit(false, "unknown_target", "", 0, 0)
    }

    public func targetedCandidateTicketPayload(target: String, token: Int64): String {
        if (let Some(region) <- surface(target)) {
            return "TARGET ${target}\n" + region.candidateTicketPayload(token)
        }
        return ""
    }

    public func targetedResolve(target: String): ?CjguiSharedOperationGeneratedUiProvider {
        if (let Some(region) <- surface(target)) { return Some(region) }
        return None
    }

    public func windowProjectionTargets(): ArrayList<String> {
        return if (window.isOpen()) { ArrayList<String>([windowId]) } else { ArrayList<String>() }
    }

    public func windowProjectionForTarget(target: String): ?CjguiSharedOperationWindowProjection {
        if (target == windowId && window.isOpen()) { return Some(window.windowProjection()) }
        return None
    }

    public func windowProgressForTarget(target: String): ?CjguiSharedOperationWindowProgress {
        if (target == windowId && window.isOpen()) { return Some(window.windowProgress()) }
        return None
    }
}

@When[os == "Linux"]
main(args: Array<String>): Int64 {
    var collaboration = false
    var commands = false
    var uiDocument = ""
    var workSession = ""
    var index: Int64 = 0
    while (index < args.size) {
        let arg = args[index]
        if (arg == "--collaboration" && !collaboration) {
            collaboration = true
        } else if (arg == "--commands" && !commands) {
            commands = true
        } else if (arg == "--ui-document" && index + 1 < args.size && uiDocument.size == 0 &&
            args[index + 1].startsWith("/")) {
            index += 1
            uiDocument = args[index]
        } else if (arg == "--work-session" && index + 1 < args.size && workSession.size == 0 &&
            args[index + 1].startsWith("/")) {
            index += 1
            workSession = args[index]
        } else {
            getStdErr().writeln("用法：./run.sh run -- [--collaboration] [--commands] [--ui-document 绝对路径] [--work-session 绝对路径]")
            return 2
        }
        index += 1
    }
    let domain = PrintPresetDomain()
    let controller = MixedFormController(domain, commandSurfaces: commands || workSession.size > 0,
        uiDocument: uiDocument, workSessionPath: workSession, inspectorAvailable: false)
    let host = cjguiCreatePlatformApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("打印预设 · 混合表单", 1000u32, 680u32,
            rangeTextEditDeltaDelivery: true))
    let window = host.window()
    controller.attachWindow(window)
    domain.attachCollectionViewportActionHost(controller)
    var connection: ?CjguiSharedOperationExternalConnection = None
    var pendingUiDocument = uiDocument
    try {
        if (!host.start()) { return 1 }
        if (collaboration || uiDocument.size > 0 || workSession.size > 0) {
            controller.requestCollaboration()
        }
        // The connection starts on the loop's first turn; this line only reports
        // what was requested. The real state is printed as DESCRIPTOR_PATH when
        // the endpoint exists, so it must not claim collaboration is off.
        println(if (collaboration || uiDocument.size > 0 || workSession.size > 0) {
            "CJGUI_MIXED_FORM_READY collaboration=requested"
        } else {
            "CJGUI_MIXED_FORM_READY collaboration=off"
        })
        getStdOut().flush()
        while (host.isOpen()) {
            if (connection.isNone() && controller.takeCollaborationRequest()) {
                let candidate = CjguiSharedOperationExternalConnection(domain, mixedFormLocalAuthorization(), window)
                let targets = MixedLinuxTargets(window, candidate.endpointInstance(), controller)
                let enabled = candidate.enableWindowProgressReads(window) &&
                    candidate.enableWindowProjectionTargetReads(targets) &&
                    candidate.enableWindowProgressTargetReads(targets) &&
                    candidate.enableGeneratedUiProvider(controller.region) &&
                    candidate.enableTargetedGeneratedUiProvider(targets) &&
                    host.attachExternalConnection(candidate)
                if (enabled) {
                    connection = Some(candidate)
                    if (let Some(info) <- candidate.connectionInfo()) {
                        println("CJGUI_MIXED_FORM_READY DESCRIPTOR_PATH ${info.descriptorPath}")
                        getStdOut().flush()
                    }
                } else {
                    candidate.close()
                }
                controller.collaborationOpened(enabled)
                window.requestRefresh()
            }
            if (pendingUiDocument.size > 0 && window.windowProjection().acceptedSceneVersion > 0 &&
                controller.region.sceneTransactionIdle()) {
                let path = pendingUiDocument
                pendingUiDocument = ""
                controller.openStartupUiDocument(path, window)
            }
            let _ = host.pumpOneTurn()
            if (host.isOpen()) {
                controller.finishCommandAction(window)
                controller.finishUiDocumentAction(window)
            }
        }
    } finally {
        host.close()
        controller.closeResources()
    }
    if (let Some(value) <- connection) {
        if (value.connectionInfo().isSome()) { return 3 }
    }
    println("CJGUI_MIXED_FORM_CLOSED endpoint=cleared")
    getStdOut().flush()
    return 0
}
