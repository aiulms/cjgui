package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*

/// 单窗口多区域的外部桥。生成 UI 命令始终作用于当前选中的区域；AI 通过
/// 每个区域一个公开动作显式选择区域，切换后版本带整体前进，旧区域的候选
/// 会以 stale_session_generation 被拒绝，不会误投到新区域。
func prototypeWorkspaceRegionActionName(regionId: String): String {
    return "WORKSPACE_SELECT_${regionId.replace("-", "_").replace(" ", "_").toAsciiUpper()}"
}

class PrototypeWorkspaceBridge <: CjguiSharedOperationDomain & CjguiSharedOperationGeneratedUiProvider {
    private let session: PrototypeWorkspaceSession
    private var activeRegionId: String
    private var regionVersionBase: Int64 = 0
    private var maxPublishedVersion: Int64 = 0
    private var controller: ?PrototypeWorkspaceController = None

    init(session: PrototypeWorkspaceSession) {
        this.session = session
        this.activeRegionId = if (session.regions.size > 0) {
            session.regions[0].declaration.id
        } else {
            ""
        }
    }

    func attachController(value: PrototypeWorkspaceController): Unit {
        controller = Some(value)
    }

    private func runtime(): PrototypeWorkspaceRegionRuntime {
        for (runtime in session.regions) {
            if (runtime.declaration.id == activeRegionId) {
                return runtime
            }
        }
        if (session.regions.size == 0) {
            throw Exception("prototype_workspace:no_regions")
        }
        return session.regions[0]
    }

    private func entityDomain(): PrototypeProjectDomain {
        let current = runtime()
        return session.domain.domain(current.declaration.entityId).getOrThrow()
    }

    private func publish(raw: Int64): Int64 {
        if (raw < 0) {
            return raw
        }
        let value = regionVersionBase + raw
        if (value > maxPublishedVersion) {
            maxPublishedVersion = value
        }
        return value
    }

    private func inbound(expected: Int64): ?Int64 {
        if (expected < regionVersionBase) {
            return None
        }
        return Some(expected - regionVersionBase)
    }

    private func bandSubmit(result: CjguiSharedOperationGeneratedUiSubmit):
        CjguiSharedOperationGeneratedUiSubmit {
        return CjguiSharedOperationGeneratedUiSubmit(result.accepted, result.reason, result.path,
            publish(result.versionBefore), publish(result.versionAfter), sceneAccepted: result.sceneAccepted,
            candidateVersion: publish(result.candidateVersion), candidateToken: result.candidateToken,
            receipt: result.receipt)
    }

    private func bandFirstStructLine(text: String): String {
        let marker = "STRUCTURE "
        if (!text.startsWith(marker)) {
            return text
        }
        let newline = match (text.indexOf("\n")) {
            case Some(value) => value
            case None => -1
        }
        let first = if (newline < 0) { text } else { text[0..newline] }
        let rest = if (newline < 0) { "" } else { text[newline..] }
        let raw = try { Int64.parse(first[marker.size..]) } catch (_: Exception) { -1 }
        if (raw < 0) {
            return text
        }
        return "${marker}${publish(raw)}${rest}"
    }

    private func regionActionName(regionId: String): String {
        return prototypeWorkspaceRegionActionName(regionId)
    }

    /// Point the ordinary context/action bridge at one live region. A targeted
    /// generated-UI request calls this before serving, so context, actions and
    /// the addressed UI all refer to the same target.
    public func activateRegion(regionId: String): Bool {
        for (runtime in session.regions) {
            if (runtime.declaration.id == regionId) {
                if (activeRegionId == regionId) {
                    return true
                }
                // 切换区域先推进版本带，让旧区域创建的计划在新带上永远失效。
                regionVersionBase = maxPublishedVersion + 1
                activeRegionId = regionId
                let _ = publish(runtime.region.acceptedStructureVersion())
                return true
            }
        }
        return false
    }

    private func selectRegion(actionName: String): Bool {
        for (runtime in session.regions) {
            if (regionActionName(runtime.declaration.id) == actionName) {
                return activateRegion(runtime.declaration.id)
            }
        }
        return false
    }

    // ——— domain ———

    public func resourceType(): String {
        return entityDomain().resourceType()
    }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        let raw = entityDomain().contextSnapshot()
        return CjguiSharedOperationContextSnapshot(publish(raw.version), raw.contextName, raw.resourceType,
            raw.resources, relations: raw.relations, streamIdentity: raw.streamIdentity,
            ownerState: raw.ownerState)
    }

    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let descriptors = ArrayList<CjguiSharedOperationActionDescriptor>()
        for (descriptor in entityDomain().actionDescriptors()) {
            descriptors.add(descriptor)
        }
        for (runtime in session.regions) {
            let suffix = if (runtime.declaration.id == activeRegionId) { "（当前）" } else { "" }
            descriptors.add(CjguiSharedOperationActionDescriptor(regionActionName(runtime.declaration.id),
                "区域：${runtime.declaration.title}（${runtime.declaration.id}）${suffix}",
                ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        }
        for (command in session.workspace.commands) {
            descriptors.add(CjguiSharedOperationActionDescriptor("WORKSPACE_COMMAND_${command.name}",
                "命令：${command.label}（${command.name} / ${command.kind}）",
                ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        }
        let importParameters = ArrayList<CjguiSharedOperationParameterDescriptor>()
        importParameters.add(CjguiSharedOperationParameterDescriptor("bundle", "STRING", true))
        importParameters.add(CjguiSharedOperationParameterDescriptor("name", "STRING", true))
        descriptors.add(CjguiSharedOperationActionDescriptor("WORKSPACE_IMPORT_PROJECT",
            "项目：导入通用项目包", importParameters, 0, 0))
        descriptors.add(CjguiSharedOperationActionDescriptor("WORKSPACE_EXPORT_PROJECT",
            "项目：导出当前项目包", ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        return descriptors
    }

    private func actionArgument(invocation: CjguiSharedOperationActionInvocation, name: String): String {
        for (argument in invocation.arguments) {
            if (argument.name == name) {
                return argument.value.displayText()
            }
        }
        return ""
    }

    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation):
        CjguiSharedOperationActionResult {
        if (selectRegion(invocation.actionName)) {
            return CjguiSharedOperationActionResult(true, false, 0, 0, "region_selected")
        }
        return entityDomain().executeFromHuman(invocation)
    }

    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation):
        CjguiSharedOperationActionResult {
        if (invocation.actionName.startsWith("WORKSPACE_SELECT_")) {
            if (selectRegion(invocation.actionName)) {
                return CjguiSharedOperationActionResult(true, false, 0, 0, "region_selected")
            }
            return CjguiSharedOperationActionResult(false, false, 0, 0, "unknown_region")
        }
        if (invocation.actionName == "WORKSPACE_IMPORT_PROJECT") {
            let outcome = match (controller) {
                case Some(owner) =>
                    owner.importProjectBundle(actionArgument(invocation, "bundle"),
                        actionArgument(invocation, "name"))
                case None => PrototypeProjectBundleResult(false, "project_host_unavailable")
            }
            return CjguiSharedOperationActionResult(outcome.ok, false, 0, 0,
                if (outcome.ok) { "project_imported:${outcome.reason}" } else {
                    "project_import_refused:${outcome.reason}"
                })
        }
        if (invocation.actionName == "WORKSPACE_EXPORT_PROJECT") {
            let outcome = match (controller) {
                case Some(owner) => owner.exportProjectBundle()
                case None => PrototypeProjectBundleResult(false, "project_host_unavailable")
            }
            return CjguiSharedOperationActionResult(outcome.ok, false, 0, 0,
                if (outcome.ok) { "project_exported:${outcome.reason}" } else {
                    "project_export_refused:${outcome.reason}"
                })
        }
        if (invocation.actionName.startsWith("WORKSPACE_COMMAND_")) {
            let commandName = invocation.actionName[18..]
            let outcome = prototypeExecuteWorkspaceCommand(session, commandName)
            if (outcome.applied) {
                if (let Some(owner) <- controller) {
                    owner.workspaceDidChange()
                }
                return CjguiSharedOperationActionResult(true, false, 0, 0, outcome.reason)
            }
            return CjguiSharedOperationActionResult(false, false, 0, 0, outcome.reason)
        }
        let translated = match (inbound(invocation.expectedVersion)) {
            case Some(raw) => raw
            case None => return CjguiSharedOperationActionResult(false, false, 0, 0,
                "stale_session_generation")
        }
        let result = entityDomain().executeFromExternal(CjguiSharedOperationActionInvocation(
            invocation.actionName, translated, invocation.targetResourceIds, invocation.arguments))
        return CjguiSharedOperationActionResult(result.applied, result.isVersionConflict,
            publish(result.versionBefore), publish(result.versionAfter), result.reason)
    }

    // ——— generated UI provider (active region) ———

    public func capabilitiesPayload(): String {
        return runtime().region.capabilitiesPayload()
    }

    public func fieldsPayload(): String {
        return runtime().region.fieldsPayload()
    }

    public func acceptedStructurePayload(): String {
        return prototypeBandFirstLine(runtime().region.acceptedStructurePayload(), "STRUCTURE ", regionVersionBase)
    }

    public func acceptedStructureVersion(): Int64 {
        return publish(runtime().region.acceptedStructureVersion())
    }

    public func submitStructure(candidatePayload: String,
        expectedVersion: Int64): CjguiSharedOperationGeneratedUiSubmit {
        let translated = match (inbound(expectedVersion)) {
            case Some(raw) => raw
            case None => return CjguiSharedOperationGeneratedUiSubmit(false, "stale_session_generation", "",
                publish(runtime().region.acceptedStructureVersion()), publish(runtime().region.acceptedStructureVersion()))
        }
        return bandSubmit(runtime().region.submitStructure(candidatePayload, translated))
    }

    public func candidateStructureVersion(): Int64 {
        return publish(runtime().region.candidateStructureVersion())
    }

    public func sceneState(): String {
        return runtime().region.sceneState()
    }

    public func snapshotPayload(): String {
        return prototypeBandSnapshotPayload(runtime().region.snapshotPayload(), regionVersionBase)
    }

    public func changesPayload(streamEpoch: Int64, cursor: Int64): String {
        return runtime().region.changesPayload(streamEpoch, cursor)
    }

    public func sectionPayload(section: String, expectedCursor: Int64): String {
        return runtime().region.sectionPayload(section, expectedCursor)
    }

    public func acceptedInstancesPayload(): String {
        return runtime().region.acceptedInstancesPayload()
    }

    public func candidateTicketPayload(token: Int64): String {
        return prototypeBandCandidatePayload(runtime().region.candidateTicketPayload(token), regionVersionBase)
    }

    public func uiDocumentHistoryPayload(): String {
        return runtime().region.uiDocumentHistoryPayload()
    }

    public func submitUiDocumentHistory(action: String, expectedVersion: Int64, expectedDigest: String,
        surfaceIdentity: Int64, historyEpoch: Int64): CjguiSharedOperationGeneratedUiSubmit {
        return runtime().region.submitUiDocumentHistory(action, expectedVersion, expectedDigest,
            surfaceIdentity, historyEpoch)
    }
}
