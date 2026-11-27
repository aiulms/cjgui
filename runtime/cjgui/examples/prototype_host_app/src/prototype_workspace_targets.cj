package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*

/// One live generated-UI target. The token is opaque to transport; the
/// application owns its window/region/binding identity and lifetime.
class PrototypeWorkspaceTargetEntry {
    let token: String
    let windowId: String
    let windowTitle: String
    let identifierValue: String
    let regionId: String
    let bindingGeneration: Int64
    let runtime: PrototypeWorkspaceRegionRuntime
    init(token: String, windowId: String, windowTitle: String, identifierValue: String,
        regionId: String, bindingGeneration: Int64, runtime: PrototypeWorkspaceRegionRuntime) {
        this.token = token
        this.windowId = windowId
        this.windowTitle = windowTitle
        this.identifierValue = identifierValue
        this.regionId = regionId
        this.bindingGeneration = bindingGeneration
        this.runtime = runtime
    }
}

/// Shared target provider for applications that expose more than one live
/// generated-UI region. Tokens are never reused by a retired binding; the
/// caller supplies the window/process scope and per-region generation.
class PrototypeWorkspaceTargetProvider <: CjguiSharedOperationTargetedGeneratedUiProvider {
    private let entries: ArrayList<PrototypeWorkspaceTargetEntry> = ArrayList<PrototypeWorkspaceTargetEntry>()
    private let workspaceDomain: ?PrototypeWorkspaceDomain
    private var activation: ?(String) -> Unit = None
    private var controller: ?PrototypeWorkspaceController = None

    init(workspaceDomain!: ?PrototypeWorkspaceDomain = None) {
        this.workspaceDomain = workspaceDomain
    }

    func attachController(value: PrototypeWorkspaceController): Unit {
        controller = Some(value)
    }

    /// Optional callback before a targeted request is served. A single-window
    /// host uses it to point its ordinary context/action bridge at the same
    /// region whose generated UI is being addressed.
    func attachActivation(callback: (String) -> Unit): Unit {
        activation = Some(callback)
    }

    func register(windowId: String, windowTitle: String, identifierValue: String,
        windowGeneration: Int64, generationList: ArrayList<Int64>,
        regions: ArrayList<PrototypeWorkspaceRegionRuntime>): Unit {
        var index = 0
        for (runtime in regions) {
            let generation = if (index < generationList.size) { generationList[index] } else { windowGeneration }
            let token = "${identifierValue}:${runtime.declaration.id}:${generation}"
            entries.add(PrototypeWorkspaceTargetEntry(token, windowId, windowTitle, identifierValue,
                runtime.declaration.id, generation, runtime))
            index += 1
        }
    }

    func registerRegion(windowId: String, windowTitle: String, identifierValue: String,
        runtime: PrototypeWorkspaceRegionRuntime, generation: Int64): Unit {
        let token = "${identifierValue}:${runtime.declaration.id}:${generation}"
        entries.add(PrototypeWorkspaceTargetEntry(token, windowId, windowTitle, identifierValue,
            runtime.declaration.id, generation, runtime))
    }

    func retireRegion(windowId: String, regionId: String): Unit {
        var index: Int64 = 0
        while (index < entries.size) {
            if (entries[index].windowId == windowId && entries[index].regionId == regionId) {
                entries.remove(at: index)
            } else {
                index += 1
            }
        }
    }

    func retire(windowId: String): Unit {
        var index: Int64 = 0
        while (index < entries.size) {
            if (entries[index].windowId == windowId) {
                entries.remove(at: index)
            } else {
                index += 1
            }
        }
    }

    private func entryFor(target: String): ?PrototypeWorkspaceTargetEntry {
        for (entry in entries) {
            if (entry.token == target) {
                return Some(entry)
            }
        }
        return None
    }

    private func activeRuntime(target: String): ?PrototypeWorkspaceRegionRuntime {
        let entry = match (entryFor(target)) {
            case Some(value) => value
            case None => return None
        }
        if (let Some(callback) <- activation) {
            callback(entry.regionId)
        }
        return Some(entry.runtime)
    }

    public func uiTargetsPayload(): String {
        let builder = StringBuilder()
        var first = true
        for (entry in entries) {
            if (!first) {
                builder.append("\n")
            }
            first = false
            builder.append("TARGET ${entry.token} ${entry.windowTitle}/${entry.regionId} " +
                "window=${entry.windowId} region=${entry.regionId} binding=${entry.bindingGeneration}")
            if (let Some(domain) <- workspaceDomain) {
                let declaration = entry.runtime.declaration
                let entity = declaration.entityId
                let fixed = declaration.recordKey.size > 0
                let key = if (fixed) {
                    declaration.recordKey
                } else {
                    domain.domain(entity).map({ value => value.selectedKey() }) ?? ""
                }
                let recordHex = if (key.isEmpty()) { "-" } else { CjguiSharedOperationFrame.encodeUtf8Hex(key) }
                builder.append(" windowTarget=${entry.identifierValue} entityHex=${CjguiSharedOperationFrame.encodeUtf8Hex(entity)}" +
                    " recordMode=${if (fixed) { "fixed" } else { "selection" }} recordHex=${recordHex}" +
                    " owner=${entry.runtime.binding.boundOwnerId()} view=${declaration.viewKind}" +
                    " readonly=${if (declaration.readOnly) { "1" } else { "0" }}")
            }
        }
        return builder.toString()
    }

    public func targetedCapabilitiesPayload(target: String): String {
        let entry = match (entryFor(target)) {
            case Some(value) => value
            case None => return ""
        }
        if (let Some(callback) <- activation) {
            callback(entry.regionId)
        }
        return "TARGET ${entry.token}\nWINDOW ${entry.windowId}\nWINDOW_GENERATION ${entry.identifierValue}\n" +
            "REGION ${entry.regionId}\nBINDING_GENERATION ${entry.bindingGeneration}\n" +
            entry.runtime.region.capabilitiesPayload()
    }

    public func targetedStructurePayload(target: String): String {
        let entry = match (entryFor(target)) {
            case Some(value) => value
            case None => return ""
        }
        if (let Some(callback) <- activation) {
            callback(entry.regionId)
        }
        let region = entry.runtime.region
        return "TARGET ${entry.token}\nSTRUCTURE_VERSION ${region.acceptedStructureVersion()}\n" +
            "CANDIDATE_VERSION ${region.candidateStructureVersion()}\n" +
            "SCENE_STATE ${if (region.sceneState().size > 0) { region.sceneState() } else { "none" }}\n" +
            "SCENE_IDLE ${if (region.sceneTransactionIdle()) { "1" } else { "0" }}\n" +
            "WINDOW ${match (controller) { case Some(value) => value.refreshDiagnostics(); case None => "no-controller" }}\n" +
            region.acceptedStructurePayload()
    }

    public func targetedSubmitStructure(target: String, candidatePayload: String,
        expectedVersion: Int64): CjguiSharedOperationGeneratedUiSubmit {
        let runtime = match (activeRuntime(target)) {
            case Some(value) => value
            case None => return CjguiSharedOperationGeneratedUiSubmit(false, "unknown_target", "", 0, 0)
        }
        return runtime.region.submitStructure(candidatePayload, expectedVersion)
    }

    public func targetedCandidateTicketPayload(target: String, token: Int64): String {
        let runtime = match (activeRuntime(target)) {
            case Some(value) => value
            case None => return ""
        }
        return runtime.region.candidateTicketPayload(token)
    }

    public func targetedResolve(target: String): ?CjguiSharedOperationGeneratedUiProvider {
        return activeRuntime(target).map({ runtime => runtime.region })
    }
}
