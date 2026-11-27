package __CJGUI_APP_NAME__

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.fs.*

/// 宿主对外连接与“当前原型会话”之间的稳定桥。一个运行中的宿主只创建一个外部连接；
/// 切换项目时只把桥的目标 session 换掉，descriptor/连接不变。
///
/// 为什么需要桥：外部连接在 start 前一次性绑定 domain/provider，且宿主已启动后不能改绑。
/// 若切换项目只替换控制器里的 session，连接仍会指向旧 owner/旧区域——模型看到的还是旧项目。
/// 桥把两者解耦后：可见窗口与外部连接都通过 `currentSession()` 取同一个新会话。
///
/// R1 跨会话隔离：写请求绑定其创建依据所属的会话版本带。桥向客户端发布的每一个
/// 版本号都加上当前会话的 `sessionVersionBase`，而新会话的 base 被设置为**严格大于**
/// 本桥历史上发布过的最大版本号。于是：
/// - 旧会话产生的请求携带的版本永远低于新 base，无论客户端读没读过新会话，
///   都以 `stale_session_generation` 拒绝，读取不能替旧请求“补上新身份”；
/// - 基于新会话读取创建的合法请求天然落在新版本带内，正常完成；
/// - 同一 descriptor 下发现新项目、创建新请求和继续操作的能力保持不变。
/// 该机制只重用既有版本检查，不新增 RPC 或通用会话框架；数值带单调、不复用。
///
/// 无参启动（欢迎页）时桥先于任何会话存在：外部连接在宿主 start 前一次创建并绑定本桥，
/// 项目打开前读写都以 `no_project_open` 具名拒绝（版本读取为无身份 -1/空载荷），
/// 打开项目后 `adopt` 收养会话，外部能力与窗口指向同一个 owner。
class PrototypeHostBridge <: CjguiSharedOperationDomain & CjguiSharedOperationGeneratedUiProvider &
    CjguiSharedOperationRangeReadDomain {
    private var session: ?PrototypeSession
    private var generationValue: Int64 = 1
    /// 当前会话版本带的基址；首个会话为 0（发布的版本与区域原始值一致）。
    private var sessionVersionBase: Int64 = 0
    /// 本桥向客户端发布过的最大版本号（跨所有历史会话）。
    private var maxPublishedVersion: Int64 = 0
    private var measurementRecorder: ?PrototypeMeasurementRecorder = None
    private let collectionIndexProjection = CjguiComposableUiCollectionIndexProjection()

    func setMeasurementRecorder(recorder: PrototypeMeasurementRecorder): Unit {
        measurementRecorder = Some(recorder)
    }

    init(session!: ?PrototypeSession = None) {
        this.session = session
    }

    /// 新会话完全准备好后调用；这是桥唯一的目标替换点。
    func adopt(next: PrototypeSession): Unit {
        this.session = Some(next)
        this.generationValue += 1
        // 新版本带严格高于历史发布过的任何版本，旧请求的数字永远进不了新带。
        this.sessionVersionBase = this.maxPublishedVersion + 1
    }

    func generation(): Int64 {
        return generationValue
    }

    func currentSession(): PrototypeSession {
        if (let Some(value) <- session) {
            return value
        }
        throw Exception("no_project_open")
    }

    /// 对外业务权威：reader 会话指向共享文本文档工作区（唯一正文权威），
    /// 其余会话指向表单 owner。两者都实现 CjguiSharedOperationDomain，版本带
    /// 与授权门对它们一视同仁；公开 AI 与人类输入因此进入同一个正文权威。
    private func operationDomain(): CjguiSharedOperationDomain {
        if (let Some(value) <- session) {
            if (let Some(workspace) <- value.readerWorkspace) {
                return workspace
            }
            return value.domain
        }
        throw Exception("no_project_open")
    }

    private func isReaderSession(): Bool {
        if (let Some(value) <- session) {
            return value.readerWorkspace.isSome()
        }
        return false
    }

    private let formActionNames = ["EDIT_DRAFT_TEXT", "EDIT_DRAFT_BOOLEAN", "APPLY_DRAFT", "CANCEL_DRAFT"]

    private func isFormSession(): Bool {
        if (let Some(value) <- session) {
            return value.readerWorkspace.isNone()
        }
        return false
    }

    private func formActionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let none = ArrayList<CjguiSharedOperationParameterDescriptor>()
        let textParameters = ArrayList<CjguiSharedOperationParameterDescriptor>([
            CjguiSharedOperationParameterDescriptor("field", "STRING", true),
            CjguiSharedOperationParameterDescriptor("text", "STRING", true)])
        let booleanParameters = ArrayList<CjguiSharedOperationParameterDescriptor>([
            CjguiSharedOperationParameterDescriptor("field", "STRING", true),
            CjguiSharedOperationParameterDescriptor("value", "BOOLEAN", true)])
        let result = ArrayList<CjguiSharedOperationActionDescriptor>()
        result.add(CjguiSharedOperationActionDescriptor("EDIT_DRAFT_TEXT", "编辑文本草稿", textParameters, 1, 1))
        result.add(CjguiSharedOperationActionDescriptor("EDIT_DRAFT_BOOLEAN", "编辑开关草稿", booleanParameters, 1, 1))
        result.add(CjguiSharedOperationActionDescriptor("APPLY_DRAFT", "应用草稿", none, 1, 1))
        result.add(CjguiSharedOperationActionDescriptor("CANCEL_DRAFT", "取消草稿", none, 1, 1))
        return result
    }

    private func isFormActionName(name: String): Bool {
        for (candidate in formActionNames) {
            if (candidate == name) { return true }
        }
        return false
    }

    private func actionArgument(invocation: CjguiSharedOperationActionInvocation,
        name: String): ?CjguiSharedOperationValue {
        for (item in invocation.arguments) {
            if (item.name == name) { return Some(item.value) }
        }
        return None
    }

    private func formRefused(reason: String): CjguiSharedOperationActionResult {
        let version = if (hasSession()) { publishVersion(operationDomain().contextSnapshot().version) } else { 0 }
        return CjguiSharedOperationActionResult(false, false, version, version, reason)
    }

    private func formActionVersion(): Int64 {
        return publishVersion(operationDomain().contextSnapshot().version)
    }

    private func executeFormAction(invocation: CjguiSharedOperationActionInvocation):
        CjguiSharedOperationActionResult {
        if (!isFormSession()) { return formRefused("form_action_unavailable") }
        let currentVersion = formActionVersion()
        if (invocation.expectedVersion >= 0 && invocation.expectedVersion != currentVersion) {
            return CjguiSharedOperationActionResult(false, true, currentVersion, currentVersion, "stale_version")
        }
        if (invocation.targetResourceIds.size != 1) { return formRefused("unexpected_target") }
        let target = invocation.targetResourceIds[0]
        if (target != currentSession().binding.currentOwner()) { return formRefused("unknown_target") }
        if (invocation.actionName == "APPLY_DRAFT" || invocation.actionName == "CANCEL_DRAFT") {
            let result = currentSession().binding.executeExternalFormAction(invocation.actionName)
            let versionAfter = formActionVersion()
            let reason = if (result.applied) { "none" } else {
                if (result.reason.size == 0) { "form_action_refused" } else { result.reason } }
            return CjguiSharedOperationActionResult(result.applied, false, currentVersion, versionAfter, reason)
        }
        let field = actionArgument(invocation, "field")
        if (field.isNone() || field.getOrThrow().valueType != "STRING") { return formRefused("missing_field") }
        let intent = if (invocation.actionName == "EDIT_DRAFT_TEXT") {
            let text = actionArgument(invocation, "text")
            if (text.isNone() || text.getOrThrow().valueType != "STRING") { return formRefused("missing_text") }
            CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, "", "external",
                fieldId: field.getOrThrow().stringValue, writerOperation: "EDIT_DRAFT_TEXT",
                ownerTargetResourceId: target, argumentName: "text",
                value: CjguiSharedOperationValue.string(text.getOrThrow().stringValue))
        } else if (invocation.actionName == "EDIT_DRAFT_BOOLEAN") {
            let value = actionArgument(invocation, "value")
            if (value.isNone() || value.getOrThrow().valueType != "BOOLEAN") { return formRefused("missing_value") }
            CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, "", "external",
                fieldId: field.getOrThrow().stringValue, writerOperation: "EDIT_DRAFT_BOOLEAN",
                ownerTargetResourceId: target, argumentName: "value",
                value: CjguiSharedOperationValue.boolean(value.getOrThrow().booleanValue))
        } else {
            return formRefused("unknown_action")
        }
        let applied = currentSession().binding.applyExternalFieldIntent(intent)
        let versionAfter = formActionVersion()
        return CjguiSharedOperationActionResult(applied, false, currentVersion, versionAfter,
            if (applied) { "none" } else { "form_edit_refused" })
    }

    private func region(): CjguiGeneratedUiWindowRegion {
        if (let Some(value) <- session) {
            return value.region
        }
        throw Exception("no_project_open")
    }

    /// 把区域/领域的原始版本号发布到客户端版本带，并推进历史最大发布值。
    private func publishVersion(raw: Int64): Int64 {
        if (raw < 0) {
            return raw
        }
        let published = sessionVersionBase + raw
        if (published > maxPublishedVersion) {
            maxPublishedVersion = published
        }
        return published
    }

    /// 客户端提交的版本必须落在本会话版本带内；低于当前 base 的数字只能来自
    /// 之前的会话（或凭空捏造），按陈旧会话拒绝。
    private func inboundVersion(expectedVersion: Int64): ?Int64 {
        if (expectedVersion < sessionVersionBase) {
            return None
        }
        return Some(expectedVersion - sessionVersionBase)
    }

    private func staleGenerationSubmit(): CjguiSharedOperationGeneratedUiSubmit {
        let current = publishVersion(region().acceptedStructureVersion())
        return CjguiSharedOperationGeneratedUiSubmit(false, "stale_session_generation", "", current, current)
    }

    private func staleGenerationAction(): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(false, false, 0, 0, "stale_session_generation")
    }

    private func bandedSubmit(result: CjguiSharedOperationGeneratedUiSubmit): CjguiSharedOperationGeneratedUiSubmit {
        return CjguiSharedOperationGeneratedUiSubmit(result.accepted, result.reason, result.path,
            publishVersion(result.versionBefore), publishVersion(result.versionAfter),
            sceneAccepted: result.sceneAccepted, candidateVersion: publishVersion(result.candidateVersion),
            candidateToken: result.candidateToken, receipt: result.receipt)
    }

    /// R1: the atomic snapshot's structure version (and the structure line
    /// embedded in its SNAPSHOT_STRUCTURE section) must be published in the
    /// SAME band as `acceptedStructureVersion()`. Otherwise the public client
    /// builds a plan base from a raw local version and the bridge rejects it
    /// after a session switch even though the client did the documented reads.
    private func bridgeParseInt(token: String): Int64 {
        return try {
            Int64.parse(token)
        } catch (_: Exception) {
            -1
        }
    }

    private func bandSnapshotPayload(text: String): String {
        return prototypeBandSnapshotPayload(text, sessionVersionBase)
    }

    /// R1: the accepted structure readback starts with `STRUCTURE <version>`;
    /// band that structure-scope number only (owner revisions, cursors and
    /// history versions keep their own scopes and are NOT rewritten).
    private func bandAcceptedStructurePayload(text: String): String {
        return prototypeBandFirstLine(text, "STRUCTURE ", sessionVersionBase)
    }

    /// R1: candidate state/ticket `ACCEPTED_VERSION` is the accepted structure
    /// version of its session; publish it in the same band so a candidate
    /// terminal check and the following snapshot agree.
    private func bandCandidatePayload(text: String): String {
        return prototypeBandCandidatePayload(text, sessionVersionBase)
    }

    /// R1: after a session switch an identity-free (negative version) external
    /// write cannot be attributed to the current session. It is refused with a
    /// named reason instead of being forwarded to the new owner. Versioned
    /// writes stay available and are checked against the version band.
    private func sessionIdentityRequiredAction(): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(false, false, 0, 0, "session_identity_required")
    }

    // ——— CjguiSharedOperationDomain ———

    private func hasSession(): Bool {
        return session.isSome()
    }

    private func noProjectOpenAction(): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(false, false, 0, 0, "no_project_open")
    }

    private func noProjectOpenSubmit(): CjguiSharedOperationGeneratedUiSubmit {
        return CjguiSharedOperationGeneratedUiSubmit(false, "no_project_open", "", -1, -1)
    }

    public func resourceType(): String {
        if (hasSession()) {
            return operationDomain().resourceType()
        }
        return "prototype-host"
    }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        if (!hasSession()) {
            return CjguiSharedOperationContextSnapshot(0, "welcome", "prototype-host",
                ArrayList<CjguiSharedOperationResource>(), ownerState: "NO_PROJECT_OPEN")
        }
        let raw = operationDomain().contextSnapshot()
        // reader 的文档版本字段也要落在同一会话版本带，客户端从快照读到的
        // documentVersion 才能原样作为 READ_RANGE/REPLACE_RANGE 的 expectedVersion。
        let resources = if (isReaderSession()) {
            bandReaderResources(raw.resources)
        } else {
            ArrayList<CjguiSharedOperationResource>(raw.resources)
        }
        if (let Some(index) <- collectionIndexResource()) {
            resources.add(index)
        }
        return CjguiSharedOperationContextSnapshot(publishVersion(raw.version), raw.contextName,
            raw.resourceType, resources, relations: raw.relations, streamIdentity: raw.streamIdentity,
            ownerState: raw.ownerState)
    }

    /// 公开集合目录资源：让调用者从概览就发现"有一个集合、共多少条、当前物化
    /// 哪一段、选中谁、去哪里读全部身份"。字段全部来自窗口消费的同一个 owner
    /// 投影；version 是目录版本（共同投影跟踪器发布，覆盖全部序列化事实），
    /// 只作 READ_RANGE 的 expectedVersion，不是业务版本带里的 invoke 前提。
    private func collectionIndexResource(): ?CjguiSharedOperationResource {
        if (!isFormSession()) {
            return None
        }
        let domain = currentSession().domain
        if (domain.recordCount() == 0) {
            return None
        }
        let listState = currentSession().listState
        let indexText = collectionIndexText()
        let fields = ArrayList<CjguiSharedOperationField>()
        fields.add(CjguiSharedOperationField("collection",
            CjguiSharedOperationValue.string(domain.collectionSemanticId())))
        fields.add(CjguiSharedOperationField("encoding",
            CjguiSharedOperationValue.string(CJGUI_COMPOSABLE_UI_COLLECTION_INDEX_ENCODING)))
        fields.add(CjguiSharedOperationField("total", CjguiSharedOperationValue.integer(domain.recordCount())))
        fields.add(CjguiSharedOperationField("visible",
            CjguiSharedOperationValue.integer(domain.visibleIndices().size)))
        fields.add(CjguiSharedOperationField("materializedStart",
            CjguiSharedOperationValue.integer(listState.materializedStart())))
        fields.add(CjguiSharedOperationField("materializedEnd",
            CjguiSharedOperationValue.integer(listState.materializedEnd())))
        fields.add(CjguiSharedOperationField("selectedKey",
            CjguiSharedOperationValue.string(domain.selectedKey())))
        fields.add(CjguiSharedOperationField("indexBytes",
            CjguiSharedOperationValue.integer(cjguiUtf8Length(indexText))))
        fields.add(CjguiSharedOperationField("version",
            CjguiSharedOperationValue.integer(collectionIndexProjection.currentVersion())))
        return Some(CjguiSharedOperationResource(PROTOTYPE_COLLECTION_INDEX_RESOURCE_ID,
            "${domain.collectionSemanticId()}-index", fields))
    }

    /// 目录正文：目录版本由共同投影跟踪器发布——滚动/筛选/选择/内容使序列化
    /// 字节变化即换新目录版本；物化区间取自窗口正在用的虚拟列表状态。
    /// 业务 revision 不参与目录版本，滚动也不抬升业务版本。
    private func collectionIndexText(): String {
        let session = currentSession()
        let start = session.listState.materializedStart()
        let end = session.listState.materializedEnd()
        return collectionIndexProjection.project({ v: Int64 =>
            session.domain.collectionIndexText(v, start, end) })
    }

    /// reader 资源投影里的文档版本字段按会话版本带发布；其余字段（字节长度、
    /// 选区字节位置、预览上限等）不是会话版本号，原样保留。
    private func bandReaderResources(
        resources: ArrayList<CjguiSharedOperationResource>
    ): ArrayList<CjguiSharedOperationResource> {
        let result = ArrayList<CjguiSharedOperationResource>()
        for (resource in resources) {
            let fields = ArrayList<CjguiSharedOperationField>()
            for (field in resource.fields) {
                if (field.value.valueType == "INTEGER" &&
                    (field.name == "documentVersion" || field.name == "selectionDocumentVersion")) {
                    fields.add(CjguiSharedOperationField(field.name,
                        CjguiSharedOperationValue.integer(publishVersion(field.value.integerValue))))
                } else {
                    fields.add(field)
                }
            }
            result.add(CjguiSharedOperationResource(resource.id, resource.name, fields))
        }
        return result
    }

    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        // 连接的授权作用域同时含宿主 chrome 动作与 reader 文档动作，且授权在
        // 连接创建时一次性固定。无论当前是欢迎态、表单项目还是 reader 项目，
        // 每个作用域动作都必须有描述符，否则 hasSafeAuthorization 判整份授权
        // 不安全。真实能力来自当前权威；另一类动作给同名占位（调用会被具名拒绝）。
        let real = if (hasSession()) {
            operationDomain().actionDescriptors()
        } else {
            ArrayList<CjguiSharedOperationActionDescriptor>()
        }
        if (isFormSession()) {
            for (descriptor in formActionDescriptors()) {
                var present = false
                for (existing in real) {
                    if (existing.name == descriptor.name) { present = true }
                }
                if (!present) { real.add(descriptor) }
            }
        }
        return withHostPlaceholders(real)
    }

    private func withHostPlaceholders(
        real: ArrayList<CjguiSharedOperationActionDescriptor>
    ): ArrayList<CjguiSharedOperationActionDescriptor> {
        let result = ArrayList<CjguiSharedOperationActionDescriptor>()
        let presentNames = ArrayList<String>()
        for (descriptor in real) {
            result.add(descriptor)
            presentNames.add(descriptor.name)
        }
        for (descriptor in hostPlaceholderDescriptors()) {
            var found = false
            for (name in presentNames) {
                if (name == descriptor.name) {
                    found = true
                }
            }
            if (!found) {
                result.add(descriptor)
            }
        }
        return result
    }

    private func hostPlaceholderDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let empty = ArrayList<CjguiSharedOperationParameterDescriptor>()
        let result = ArrayList<CjguiSharedOperationActionDescriptor>()
        result.add(CjguiSharedOperationActionDescriptor("SELECT_RECORD", "选择记录（先打开项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("FILTER_RECORDS", "筛选记录（先打开项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("RESTORE_DEFAULTS", "恢复默认（先打开项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("SELECT_DOCUMENT", "选择文档（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("INSERT_TEXT", "插入文本（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("DELETE_RANGE", "删除片段（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("REPLACE_RANGE", "替换片段（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("REPLACE_RANGES", "多段替换（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("UNDO", "撤销（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("REDO", "重做（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("SET_PREVIEW_LIMIT", "设置预览上限（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("OPEN_DOCUMENT", "打开文档（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("CLOSE_DOCUMENT", "关闭文档（先打开阅读项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("EDIT_DRAFT_TEXT", "编辑文本草稿（先打开表单项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("EDIT_DRAFT_BOOLEAN", "编辑开关草稿（先打开表单项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("APPLY_DRAFT", "应用草稿（先打开表单项目）", empty, 0, 0))
        result.add(CjguiSharedOperationActionDescriptor("CANCEL_DRAFT", "取消草稿（先打开表单项目）", empty, 0, 0))
        return result
    }

    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation):
        CjguiSharedOperationActionResult {
        if (!hasSession()) {
            return noProjectOpenAction()
        }
        let result = operationDomain().executeFromHuman(invocation)
        rebindAfterSelectionAction(invocation.actionName, result.applied)
        return result
    }

    /// 公开选择/筛选与窗口点击复用同一换绑入口：详情 owner 必须跟随选中对象，
    /// 否则调用者刚选中的记录不会成为后续字段写入的 target（unknown_target）。
    private func rebindAfterSelectionAction(actionName: String, applied: Bool): Unit {
        if (!applied || !isFormSession()) {
            return
        }
        if (actionName == "SELECT_RECORD" || actionName == "FILTER_RECORDS") {
            currentSession().binding.rebind()
        }
    }

    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation):
        CjguiSharedOperationActionResult {
        if (!hasSession()) {
            return noProjectOpenAction()
        }
        // 版本化的调用必须携带本会话版本带内的数字。负版本按既有契约表示
        // “不校验版本”，属无版本请求，不因会话切换而改变语义。
        let translated = match (inboundVersion(invocation.expectedVersion)) {
            case Some(raw) => raw
            case None =>
                if (invocation.expectedVersion >= 0) {
                    return staleGenerationAction()
                }
                // R1: identity-free business write after a session switch.
                if (generationValue > 1) {
                    return sessionIdentityRequiredAction()
                }
                invocation.expectedVersion
        }
        if (isFormActionName(invocation.actionName)) {
            return executeFormAction(invocation)
        }
        let result = operationDomain().executeFromExternal(CjguiSharedOperationActionInvocation(
            invocation.actionName, translated, invocation.targetResourceIds, invocation.arguments))
        rebindAfterSelectionAction(invocation.actionName, result.applied)
        return CjguiSharedOperationActionResult(result.applied, result.isVersionConflict,
            publishVersion(result.versionBefore), publishVersion(result.versionAfter), result.reason)
    }

    // ——— CjguiSharedOperationRangeReadDomain ———

    /// 有界正文范围读取：reader 会话委托给共享文本文档工作区（唯一正文权威），
    /// 版本按会话版本带换算后发布。非 reader/欢迎态具名不可用，不伪造正文。
    public func readRangeFromExternal(
        resourceId: Int64,
        start: Int64,
        end: Int64,
        expectedVersion: Int64
    ): CjguiSharedOperationRangeRead {
        if (!hasSession()) {
            return CjguiSharedOperationRangeRead(false, false, resourceId, 0, start, end, "", "no_project_open")
        }
        if (resourceId == PROTOTYPE_COLLECTION_INDEX_RESOURCE_ID) {
            return readCollectionIndexRange(start, end, expectedVersion)
        }
        if (let Some(workspace) <- currentSession().readerWorkspace) {
            let translated = match (inboundVersion(expectedVersion)) {
                case Some(raw) => raw
                case None =>
                    if (expectedVersion >= 0) {
                        return CjguiSharedOperationRangeRead(false, true, resourceId, 0, start, end, "",
                            "stale_session_generation")
                    }
                    expectedVersion
            }
            let read = workspace.readRangeFromExternal(resourceId, start, end, translated)
            return CjguiSharedOperationRangeRead(read.isAvailable, read.isVersionConflict, read.resourceId,
                publishVersion(read.version), read.start, read.end, read.content, read.reason)
        }
        return CjguiSharedOperationRangeRead(false, false, resourceId, 0, start, end, "", "range_reads_unavailable")
    }

    /// 集合目录的有界读取：与 reader 正文同一套区间/边界规则，严格服务
    /// 请求区间（transport 只接受回显等于请求的区间）。读取只投影 owner 现值，
    /// 不选择、不写草稿、不滚动，也不为屏外行构造 UI 节点。expectedVersion 是
    /// 目录版本（覆盖全部序列化事实，不走会话版本带）：滚动等使字节变化后旧版本
    /// 续段具名冲突并给出当前目录版本，调用者从 0 重新发现，不混用两段投影。
    private func readCollectionIndexRange(start: Int64, end: Int64,
        expectedVersion: Int64): CjguiSharedOperationRangeRead {
        let resourceId = PROTOTYPE_COLLECTION_INDEX_RESOURCE_ID
        if (!isFormSession() || currentSession().domain.recordCount() == 0) {
            return CjguiSharedOperationRangeRead(false, false, resourceId, 0, start, end, "",
                "collection_unavailable")
        }
        let indexText = collectionIndexText()
        let current = collectionIndexProjection.currentVersion()
        if (expectedVersion >= 0 && expectedVersion != current) {
            return CjguiSharedOperationRangeRead(false, true, resourceId, current,
                start, end, "", "version_conflict")
        }
        let slice = cjguiComposableUiCollectionIndexRange(indexText, current, start, end)
        if (!slice.complete) {
            return CjguiSharedOperationRangeRead(false, false, resourceId, current,
                start, end, "", slice.pendingReason)
        }
        return CjguiSharedOperationRangeRead(true, false, resourceId, current,
            slice.actualStart, slice.actualStart + slice.byteCount(), slice.content, "available")
    }

    // ——— CjguiSharedOperationGeneratedUiProvider ———

    public func capabilitiesPayload(): String {
        if (!hasSession()) {
            return ""
        }
        return region().capabilitiesPayload()
    }

    public func fieldsPayload(): String {
        if (!hasSession()) {
            return ""
        }
        return region().fieldsPayload()
    }

    public func fieldsPayload(instanceKey: String): String {
        if (!hasSession()) {
            return ""
        }
        return region().fieldsPayload(instanceKey)
    }

    public func fieldsPayloadForOwner(ownerResourceId: Int64): String {
        if (!hasSession()) {
            return ""
        }
        return region().fieldsPayloadForOwner(ownerResourceId)
    }

    public func instanceOwnerResourceId(instanceKey: String): Int64 {
        if (!hasSession()) {
            return -1
        }
        return region().instanceOwnerResourceId(instanceKey)
    }

    public func acceptedStructurePayload(): String {
        if (!hasSession()) {
            return ""
        }
        return bandAcceptedStructurePayload(region().acceptedStructurePayload())
    }

    public func acceptedStructureVersion(): Int64 {
        if (!hasSession()) {
            return -1
        }
        return publishVersion(region().acceptedStructureVersion())
    }

    public func submitStructure(candidatePayload: String,
        expectedVersion: Int64): CjguiSharedOperationGeneratedUiSubmit {
        if (!hasSession()) {
            return noProjectOpenSubmit()
        }
        // R1：请求的数值版本必须属于当前会话的版本带。
        let translated = match (inboundVersion(expectedVersion)) {
            case Some(raw) => raw
            case None => return staleGenerationSubmit()
        }
        var observation: ?PrototypeMeasurementRecord = None
        if (let Some(recorder) <- measurementRecorder) {
            observation = recorder.begin("public_submit", "generated_structure", 0u64)
        }
        let result = region().submitStructure(candidatePayload, translated)
        if (let Some(recorder) <- measurementRecorder) {
            recorder.complete(observation, result.accepted, "public_submit_${result.reason}")
        }
        return bandedSubmit(result)
    }

    public func candidateStructureVersion(): Int64 {
        if (!hasSession()) {
            return -1
        }
        return publishVersion(region().candidateStructureVersion())
    }

    public func sceneState(): String {
        if (!hasSession()) {
            return "no_project_open"
        }
        return region().sceneState()
    }

    public func acceptedInstancesPayload(): String {
        if (!hasSession()) {
            return ""
        }
        return region().acceptedInstancesPayload()
    }

    public func candidateTicketPayload(token: Int64): String {
        if (!hasSession()) {
            return ""
        }
        return bandCandidatePayload(region().candidateTicketPayload(token))
    }

    public func snapshotPayload(): String {
        if (!hasSession()) {
            return ""
        }
        return withDocumentReadiness(bandSnapshotPayload(region().snapshotPayload()))
    }

    /// S1：把宿主界面文档层的就绪事实并入同一份原子快照。客户端一次读取就同时拿到
    /// 合法基线和「现在能不能提交」，不必靠私有日志或额外往返猜启动是否落定。
    /// 插在区域自己的 END 之前，保持快照以 END 收尾的既有约定；区域载荷本身不变。
    private func withDocumentReadiness(payload: String): String {
        let lines = documentReadinessLines()
        if (payload.endsWith("END")) {
            return payload[0..payload.size - 3] + lines + "END"
        }
        return payload + "\n" + lines
    }

    private func documentReadinessLines(): String {
        let current = currentSession()
        let present = exists(Path(current.project.uiDocumentPath))
        let idle = current.region.sceneTransactionIdle()
        let builder = StringBuilder()
        builder.append("UI_DOCUMENT_STATE ${current.documentPhase}\n")
        builder.append("UI_DOCUMENT_REASON ${readinessToken(current.documentPhaseReason)}\n")
        builder.append("UI_DOCUMENT_PRESENT ${if (present) { 1 } else { 0 }}\n")
        builder.append("REGION_SCENE_IDLE ${if (idle) { 1 } else { 0 }}\n")
        builder.append("SESSION_PROJECT_ID ${readinessToken(current.project.id)}\n")
        builder.append("SESSION_GENERATION ${generationValue}\n")
        return builder.toString()
    }

    /// 快照的标量行按单 token 解析；项目 id 与原因来自声明/框架文本，可能含空白。
    private func readinessToken(text: String): String {
        if (text.size == 0) {
            return "none"
        }
        let builder = StringBuilder()
        for (unit in text.toRuneArray()) {
            if (unit == r' ' || unit == r'\n' || unit == r'\r' || unit == r'\t') {
                builder.append("_")
            } else {
                builder.append(unit)
            }
        }
        return builder.toString()
    }

    public func changesPayload(streamEpoch: Int64, cursor: Int64): String {
        if (!hasSession()) {
            return ""
        }
        return region().changesPayload(streamEpoch, cursor)
    }

    public func sectionPayload(section: String, expectedCursor: Int64): String {
        if (!hasSession()) {
            return ""
        }
        return region().sectionPayload(section, expectedCursor)
    }

    public func uiDocumentHistoryPayload(): String {
        if (!hasSession()) {
            return ""
        }
        // 界面历史以自身每会话唯一的 surface 身份/epoch 隔离旧请求（见
        // CjguiUiDocumentHistory），其版本随 payload 原样发布、原样回读，
        // 不与结构/业务版本带混用。
        return region().uiDocumentHistoryPayload()
    }

    public func submitUiDocumentHistory(action: String, expectedVersion: Int64, expectedDigest: String,
        surfaceIdentity: Int64, historyEpoch: Int64): CjguiSharedOperationGeneratedUiSubmit {
        if (!hasSession()) {
            return noProjectOpenSubmit()
        }
        // 界面历史写请求的身份由文档会话的 surface/epoch 承担：新会话的
        // epoch 由进程级分配器新发，旧请求携带的旧身份在新会话上必然失配。
        return region().submitUiDocumentHistory(action, expectedVersion, expectedDigest, surfaceIdentity,
            historyEpoch)
    }
}
