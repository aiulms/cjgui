package cjgui_prototype_host

import cjgui.*
import std.collection.*
import std.env.*
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
func prototypeWorkspaceParsesEntitiesRegionsRelationsAndCommands(): Unit {
    let declaration = """
{
  "schema": "cjgui.prototype-workspace.v2",
  "id": "workspace-test",
  "title": "工作区测试",
  "entities": [
    { "id": "projects", "title": "项目",
      "fields": [ { "id": "name", "label": "名称", "kind": "text", "sourceField": "title" } ],
      "records": { "file": "data/projects.json", "titleField": "title" } },
    { "id": "tasks", "title": "任务",
      "fields": [ { "id": "title", "label": "标题", "kind": "text", "sourceField": "title" },
                  { "id": "project", "label": "项目", "kind": "text", "sourceField": "projectId" } ],
      "records": { "file": "data/tasks.json", "titleField": "title" } }
  ],
  "relations": [ { "from": "tasks.project", "to": "projects.name", "kind": "reference" } ],
  "commands": [ { "name": "CREATE_TASK", "label": "新建任务", "kind": "create", "entity": "tasks" } ],
  "regions": [
    { "id": "navigation", "title": "项目导航", "entity": "projects", "view": "list",
      "layout": "left", "ui": "ui/navigation.json" },
    { "id": "detail", "title": "任务详情", "entity": "tasks", "view": "form",
      "layout": "right", "ui": "ui/detail.json" }
  ]
}
"""
    let projects = """
{ "records": [ { "id": "p1", "title": "项目一" } ] }
"""
    let tasks = """
{ "records": [ { "id": "t1", "title": "任务一", "projectId": "p1" } ] }
"""
    let root = prototypeTestTempProject(declaration)
    let dataDir = Path("${root}/data")
    if (!exists(dataDir)) {
        Directory.create(dataDir, recursive: false)
    }
    File.writeTo(Path("${root}/data/projects.json"), projects.toArray())
    File.writeTo(Path("${root}/data/tasks.json"), tasks.toArray())
    let workspace = PrototypeWorkspaceLoader.load(root)
    @Assert(workspace.id, "workspace-test")
    @Assert(workspace.entities.size, 2)
    @Assert(workspace.regions.size, 2)
    @Assert(workspace.relations.size, 1)
    @Assert(workspace.commands.size, 1)
    @Assert(workspace.entity("tasks").getOrThrow().fields.size, 2)
    @Assert(workspace.region("detail").getOrThrow().entityId, "tasks")
    let domain = PrototypeProjectDomain(workspace.entity("tasks").getOrThrow().asProject(workspace))
    @Assert(domain.objectCount(), 1)
    @Assert(domain.objectAt(0).draftText("project"), "p1")
}

@Test
func prototypeWorkspaceRejectsUnknownRegionEntityAndRelationField(): Unit {
    let badRegion = """
{ "schema": "cjgui.prototype-workspace.v2", "id": "bad", "entities": [
  { "id": "a", "fields": [ { "id": "name", "label": "名称", "kind": "text" } ] } ],
  "regions": [ { "id": "main", "entity": "missing" } ] }
"""
    var rejected = false
    try {
        let _ = PrototypeWorkspaceLoader.load(prototypeTestTempProject(badRegion))
    } catch (_: Exception) {
        rejected = true
    }
    @Assert(rejected, true)
    let badRelation = """
{ "schema": "cjgui.prototype-workspace.v2", "id": "bad2", "entities": [
  { "id": "a", "fields": [ { "id": "name", "label": "名称", "kind": "text" } ] } ],
  "regions": [ { "id": "main", "entity": "a" } ],
  "relations": [ { "from": "a.name", "to": "a.missing" } ] }
"""
    rejected = false
    try {
        let _ = PrototypeWorkspaceLoader.load(prototypeTestTempProject(badRelation))
    } catch (_: Exception) {
        rejected = true
    }
    @Assert(rejected, true)
}

@Test
func legacyProjectMapsToDefaultEntityAndMainRegion(): Unit {
    let declaration = """
{ "schema": "cgui.prototype-project.v1", "id": "legacy", "title": "旧项目", "view": "form",
  "fields": [ { "id": "name", "label": "名称", "kind": "text" } ] }
"""
    let root = prototypeTestTempProject(declaration)
    let legacy = PrototypeProjectLoader.load(root)
    let workspace = prototypeWorkspaceFromLegacy(legacy)
    @Assert(workspace.entities.size, 1)
    @Assert(workspace.entities[0].id, "default")
    @Assert(workspace.regions.size, 1)
    @Assert(workspace.regions[0].id, "main")
    @Assert(workspace.regions[0].entityId, "default")
    @Assert(workspace.id, "legacy")
}


@Test
func prototypeWorkspaceLoadsTaskWorkbenchFixture(): Unit {
    let root = match (getVariable("CJGUI_TASK_WORKSPACE_FIXTURE")) {
        case Some(value) => value
        case None => return
    }
    let workspace = PrototypeWorkspaceLoader.load(root)
    @Assert(workspace.entities.size, 3)
    @Assert(workspace.regions.size, 4)
    @Assert(workspace.relations.size, 2)
    @Assert(workspace.commands.size, 3)
    @Assert(workspace.region("detail").getOrThrow().entityId, "tasks")
    let tasks = PrototypeProjectDomain(workspace.entity("tasks").getOrThrow().asProject(workspace))
    @Assert(tasks.objectCount(), 12)
    let projects = PrototypeProjectDomain(workspace.entity("projects").getOrThrow().asProject(workspace))
    @Assert(projects.objectCount(), 3)
    let activity = PrototypeProjectDomain(workspace.entity("activities").getOrThrow().asProject(workspace))
    @Assert(activity.objectCount(), 6)
}

@Test
func prototypeWorkspaceLoadsLibraryFixture(): Unit {
    let root = match (getVariable("CJGUI_LIBRARY_WORKSPACE_FIXTURE")) {
        case Some(value) => value
        case None => return
    }
    let workspace = PrototypeWorkspaceLoader.load(root)
    @Assert(workspace.entities.size, 2)
    @Assert(workspace.regions.size, 2)
    @Assert(workspace.relations.size, 1)
    let books = PrototypeProjectDomain(workspace.entity("books").getOrThrow().asProject(workspace))
    @Assert(books.objectCount(), 3)
}


@Test
func prototypeWorkspaceRelationFiltersTasksBySelectedProject(): Unit {
    let root = match (getVariable("CJGUI_TASK_WORKSPACE_FIXTURE")) {
        case Some(value) => value
        case None => return
    }
    let workspace = PrototypeWorkspaceLoader.load(root)
    let domain = PrototypeWorkspaceDomain(workspace)
    let projects = domain.domain("projects").getOrThrow()
    @Assert(projects.selectKey("p2"), true)
    let related = domain.relatedIndices("tasks", "projectId", "projects", "id")
    @Assert(related.size, 4)
    let tasks = domain.domain("tasks").getOrThrow()
    @Assert(tasks.objectAt(related[0]).appliedText("projectId"), "p2")
    @Assert(tasks.objectAt(related[0]).appliedText("title"), "复核只读字段")
    @Assert(domain.hasRelation("tasks.projectId", "projects.id"), true)
    @Assert(domain.hasRelation("tasks.title", "projects.id"), false)
}


@Test
func prototypeWorkspaceSessionKeepsRegionDocumentsAndSharedEntityOwner(): Unit {
    let root = match (getVariable("CJGUI_TASK_WORKSPACE_FIXTURE")) {
        case Some(value) => value
        case None => return
    }
    let workspace = PrototypeWorkspaceLoader.load(root)
    let session = PrototypeWorkspaceSession(workspace, false)
    @Assert(session.regions.size, 4)
    @Assert(session.region("navigation").getOrThrow().declaration.id, "navigation")
    @Assert(session.region("tasks").getOrThrow().region.acceptedStructureVersion(), 0)
    @Assert(session.region("detail").getOrThrow().region.acceptedStructureVersion(), 0)
    let taskList = session.region("tasks").getOrThrow()
    let detail = session.region("detail").getOrThrow()
    @Assert(taskList.documentSession.path() != detail.documentSession.path(), true)
    let tasks = session.domain.domain("tasks").getOrThrow()
    @Assert(tasks.selectKey("t5"), true)
    @Assert(taskList.binding.currentOwner(), tasks.activeObject().ownerId)
    @Assert(detail.binding.currentOwner(), tasks.activeObject().ownerId)
    let navigation = session.region("navigation").getOrThrow()
    let projects = session.domain.domain("projects").getOrThrow()
    @Assert(projects.selectKey("p2"), true)
    @Assert(navigation.binding.currentOwner(), projects.activeObject().ownerId)
    session.close()
}


@Test
func workspaceCloseGuardChecksAllEntitiesAndAsksTwice(): Unit {
    let root = match (getVariable("CJGUI_TASK_WORKSPACE_FIXTURE")) {
        case Some(value) => value
        case None => return
    }
    let workspace = PrototypeWorkspaceLoader.load(root)
    let controller = PrototypeWorkspaceController(workspace)
    let tasks = controller.workspaceSession().domain.domain("tasks").getOrThrow()
    let _ = tasks.activeObject().setText("notes", "关闭保护反例")
    @Assert(controller.closeIsBlocked(), true)
    let first = controller.requestWindowClose()
    @Assert(first.shouldClose, false)
    let second = controller.requestWindowClose()
    @Assert(second.shouldClose, true)
}

@Test
func workspaceRestoreIsAtomicAcrossEntities(): Unit {
    let root = match (getVariable("CJGUI_TASK_WORKSPACE_FIXTURE")) {
        case Some(value) => value
        case None => return
    }
    let workspace = PrototypeWorkspaceLoader.load(root)
    let session = PrototypeWorkspaceSession(workspace, false)
    let payload = prototypeWorkspaceSessionPayload(session)
    let parsed = prototypeParseWorkspaceSession(workspace, payload)
    @Assert(parsed.ok, true)
    let state = parsed.state.getOrThrow()
    let projectsBefore = session.domain.domain("projects").getOrThrow()
    let selectedBefore = projectsBefore.selectedKey()
    let nameBefore = projectsBefore.activeObject().appliedText("name")
    let invalidEntities = ArrayList<PrototypeWorkspaceEntityState>()
    for (entity in state.entities) {
        if (entity.id == "tasks") {
            invalidEntities.add(PrototypeWorkspaceEntityState(entity.id, entity.records,
                "missing-selected-key", entity.query, entity.columns))
        } else {
            invalidEntities.add(entity)
        }
    }
    let invalid = PrototypeWorkspaceSessionState(state.workspaceId, state.dark, invalidEntities)
    let (restored, reason) = prototypeRestoreWorkspaceSessionState(session, invalid)
    @Assert(restored, false)
    @Assert(reason.contains("tasks"), true)
    @Assert(projectsBefore.selectedKey(), selectedBefore)
    @Assert(projectsBefore.activeObject().appliedText("name"), nameBefore)
}

@Test
func workspaceArchiveFailureDoesNotUpdateMainRecord(): Unit {
    let root = match (getVariable("CJGUI_TASK_WORKSPACE_FIXTURE")) {
        case Some(value) => value
        case None => return
    }
    let workspace = PrototypeWorkspaceLoader.load(root)
    let session = PrototypeWorkspaceSession(workspace, false)
    let projects = session.domain.domain("projects").getOrThrow()
    let statusBefore = projects.activeObject().appliedText("status")
    let activityCountBefore = session.domain.domain("activities").getOrThrow().recordCount()
    let bad = PrototypeWorkspaceCommand("INJECT_ARCHIVE", "inject", "archive", "projects",
        field: "status", value: "archived", activityEntity: "activities", activityField: "missing-field",
        activityMessage: "不应写入")
    let outcome = prototypeExecuteWorkspaceCommandObject(session, bad)
    @Assert(outcome.applied, false)
    @Assert(outcome.reason, "activity_field_invalid")
    @Assert(projects.activeObject().appliedText("status"), statusBefore)
    @Assert(session.domain.domain("activities").getOrThrow().recordCount(), activityCountBefore)
}


@Test
func workspaceArchiveSuccessWritesActivityAtomically(): Unit {
    let root = match (getVariable("CJGUI_TASK_WORKSPACE_FIXTURE")) {
        case Some(value) => value
        case None => return
    }
    let workspace = PrototypeWorkspaceLoader.load(root)
    let session = PrototypeWorkspaceSession(workspace, false)
    let projects = session.domain.domain("projects").getOrThrow()
    let activities = session.domain.domain("activities").getOrThrow()
    let before = activities.recordCount()
    let outcome = prototypeExecuteWorkspaceCommand(session, "ARCHIVE_PROJECT")
    @Assert(outcome.applied, true)
    @Assert(projects.activeObject().appliedText("status"), "archived")
    @Assert(activities.recordCount(), before + 1)
    let latest = activities.recordAt(before).getOrThrow()
    @Assert(latest.title, "项目已归档")
    @Assert(activities.objectAt(before).appliedText("projectId"), projects.activeObject().appliedText("id"))
}

@Test
func prototypeReadonlyRegionFeedbackVersionsStayConsistent(): Unit {
    let declaration = """
{ "schema": "cjgui.prototype-workspace.v2", "id": "ro-test", "title": "只读投影",
  "entities": [
    { "id": "notes", "title": "笔记",
      "fields": [ { "id": "title", "label": "标题", "kind": "text", "sourceField": "title" } ],
      "records": { "file": "data/notes.json", "titleField": "title" } } ],
  "regions": [
    { "id": "editable", "title": "A", "entity": "notes", "view": "form", "layout": "right",
      "record": "n1", "ui": "ui/a.json" },
    { "id": "readonly", "title": "B", "entity": "notes", "view": "form", "layout": "bottom",
      "record": "n1", "readonly": true, "ui": "ui/b.json" },
    { "id": "following", "title": "C", "entity": "notes", "view": "form", "layout": "left",
      "ui": "ui/c.json" } ] }
"""
    let root = prototypeTestTempProject(declaration)
    let dataDir = Path("${root}/data")
    if (!exists(dataDir)) {
        Directory.create(dataDir, recursive: false)
    }
    File.writeTo(Path("${root}/data/notes.json"),
        """
{ "records": [ { "id": "n1", "title": "共享标题" } ] }
""".toArray())
    let workspace = PrototypeWorkspaceLoader.load(root)
    let session = PrototypeWorkspaceSession(workspace, false)
    let preview = session.region("readonly").getOrThrow()
    let readonly = preview.binding.formFeedback().getOrThrow()
    let version = readonly.snapshot.contextVersion
    let title = readonly.fieldAvailability("title")
    @Assert(title.known, true)
    @Assert(title.isAvailable, false)
    @Assert(title.reason, "readonly_region")
    @Assert(title.stateVersion, version)
    let apply = readonly.actionAvailability("APPLY_DRAFT")
    @Assert(apply.isAvailable, false)
    @Assert(apply.reason, "readonly_region")
    @Assert(apply.stateVersion, version)
    let editor = session.region("editable").getOrThrow()
    let editable = editor.binding.formFeedback().getOrThrow()
    @Assert(editable.fieldAvailability("title").isAvailable, true)
    @Assert(readonly.descriptorFor("title").getOrThrow().readOnly, false)
    @Assert(readonly.ownerResourceId, editable.ownerResourceId)

    let previewField = workspaceTestBuildTitleField(preview)
    @Assert(previewField.isEnabled, true)
    @Assert(previewField.isReadOnly, true)
    @Assert(previewField.value, "共享标题")
    let editorField = workspaceTestBuildTitleField(editor)
    @Assert(editorField.isEnabled, true)
    @Assert(editorField.isReadOnly, false)

    let domain = session.domain.domain("notes").getOrThrow()
    let _ = domain.setQuery("没有匹配的标题")
    let following = session.region("following").getOrThrow()
    @Assert(following.binding.formFeedback().getOrThrow().fieldAvailability("title").reason, "record_not_in_filter")
    @Assert(workspaceTestBuildTitleField(following).isEnabled, false)
}

private func workspaceTestBuildTitleField(runtime: PrototypeWorkspaceRegionRuntime): CjguiComposableUiNode {
    let payload = "GENERATED_UI_STRUCTURE 1\nNODE 0 title-control textInput field=title\nEND"
    let region = runtime.region
    @Assert(region.submitStructure(payload, 0).candidateAccepted, true)
    @Assert(region.beginSceneRefresh(), true)
    let root = region.buildNode()
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    return workspaceTestFindFormField(root).getOrThrow()
}

private func workspaceTestFindFormField(node: CjguiComposableUiNode): ?CjguiComposableUiNode {
    if (node.fieldId == "title") { return Some(node) }
    for (child in node.children()) {
        if (let Some(field) <- workspaceTestFindFormField(child)) { return Some(field) }
    }
    return None
}
