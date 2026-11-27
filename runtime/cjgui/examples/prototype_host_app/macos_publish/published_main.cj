package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.env.*
import std.fs.*

main(args: Array<String>): Int64 {
    let executable = prototypeCommandLinePath()
    let resources = prototypeParentDirectory(prototypeParentDirectory(executable)) + "/Resources"
    let publication = Path(resources).join("published-project")
    try {
        if (exists(publication) || !exists(Path(resources).join("prototype-templates"))) {
            if (args.size != 0 && (args.size != 1 || args[0] != "--self-check")) {
                throw Exception("用 Finder 打开本应用，在「交给 AI」中选择是否开启本地协作")
            }
            let project = publishedProjectDirectory(publication)
            let source: ?PrototypePublishedLayout = if (args.size == 0) {
                publishedLayoutOffer(publication.join("seed").toString(), project)
            } else { None }
            let controller = PrototypeHostController(project, publishedProject: true, publishedLayout: source)
            if (args.size == 1) {
                let _ = controller.buildUi()
                let spec = controller.sessionProject()
                println("CJGUI_PUBLISHED_PROJECT_CHECK id=${spec.id} title=${spec.title} root=${spec.root} " +
                    "records=${spec.recordSet.records.size} session=${controller.sessionStartupStatus()}")
                return 0
            }
            return runPublishedProject(controller)
        }
        if (args.size == 4 && args[0] == "--create-project") {
            let created = prototypeCreateProject(args[1], args[2], args[3])
            println(created.reason)
            return if (created.ok) { 0 } else { 2 }
        }
        if (args.size == 2 && args[0] == "--validate-publication") {
            let project = validatePublishedSeed(args[1])
            println("CJGUI_PUBLISHED_SEED_VALID id=${project.id} records=${project.recordSet.records.size}")
            return 0
        }
        return prototypeHostMain(args)
    } catch (error: Exception) {
        getStdErr().writeln("CJGUI_PUBLISHED_PROJECT_REFUSED reason=${error.message}")
        getStdErr().flush()
        if (args.size == 0 && exists(publication) && error.message.startsWith("prototype_declaration:reader_save_")) {
            showPublishedReaderOpenRefusal(error.message)
        }
        return 2
    }
}

private func publishedLayoutOffer(seedRoot: String, storageRoot: String): ?PrototypePublishedLayout {
    try {
        let seed = PrototypeProjectLoader.load(seedRoot, readerStorageRoot: Some(storageRoot))
        let doc = cjguiReadUiDocument(seed.uiDocumentPath)
        if (!doc.ok) { return None }
        return Some(PrototypePublishedLayout(seed.uiDocumentPath, doc.structureSha256, { current =>
            try {
                let installed = PrototypeProjectLoader.load(current.root)
                let issue = publishedLayoutContractIssue(seed, current)
                if (issue.size > 0) { issue } else { publishedLayoutContractIssue(seed, installed) }
            } catch (error: Exception) {
                prototypeBriefError(error)
            }
        }))
    } catch (_) {
        return None
    }
}

private func publishedLayoutContractIssue(seed: PrototypeProject, current: PrototypeProject): String {
    let declaration = prototypeDeclarationAdoptionIssue(current, seed)
    if (declaration.size > 0) { return declaration }
    if (seed.title != current.title || seed.fields.size != current.fields.size) { return "declaration_changed" }
    for (index in 0..seed.fields.size) {
        if (seed.fields[index].id != current.fields[index].id) { return "field_order_changed" }
    }
    if (seed.recordSet.bodyProperty != current.recordSet.bodyProperty) { return "record_body_property_changed" }
    for (index in 0..seed.recordSet.records.size) {
        let a = seed.recordSet.records[index]
        let b = current.recordSet.records[index]
        if (!publishedRecordMatches(a, b)) { return "record_changed:${b.key}" }
    }
    if (seed.assetDeclarations.size != current.assetDeclarations.size) { return "asset_set_changed" }
    for (index in 0..seed.assetDeclarations.size) {
        let a = seed.assetDeclarations[index]
        let b = current.assetDeclarations[index]
        if (a[0] != b[0] || a[1] != b[1] || !publishedAssetMatches(a[2], b[2])) {
            return "asset_changed:${b[0]}"
        }
    }
    return ""
}

private func publishedRecordMatches(a: PrototypeRecordDeclaration, b: PrototypeRecordDeclaration): Bool {
    if (a.key != b.key || a.title != b.title || a.image != b.image || a.status != b.status || a.body != b.body ||
        a.values.size != b.values.size || a.tags.size != b.tags.size) { return false }
    for (index in 0..a.values.size) {
        if (a.values[index] != b.values[index]) { return false }
    }
    for (index in 0..a.tags.size) {
        if (a.tags[index] != b.tags[index]) { return false }
    }
    return true
}

private func publishedAssetMatches(left: String, right: String): Bool {
    let leftPath = Path(left)
    let rightPath = Path(right)
    let leftExists = exists(leftPath)
    let rightExists = exists(rightPath)
    if (!leftExists || !rightExists) { return leftExists == rightExists }
    if (FileInfo(leftPath).size != FileInfo(rightPath).size) { return false }
    let a = Array<UInt8>(65536, repeat: 0)
    let b = Array<UInt8>(65536, repeat: 0)
    try (first = File(leftPath, OpenMode.Read)) {
        try (second = File(rightPath, OpenMode.Read)) {
            while (true) {
                let count = first.read(a)
                if (count != second.read(b)) { return false }
                if (count == 0) { return true }
                for (index in 0..count) {
                    if (a[index] != b[index]) { return false }
                }
            }
        }
    }
    return false
}

private class PublishedReaderOpenRefusal <: CjguiComposableUiController {
    let reason: String

    init(reason: String) { this.reason = reason }

    public func uiSceneVersion(): Int64 { return 1 }

    public func buildUi(): CjguiComposableUiNode {
        let theme = CjguiComposableUiTheme.higLight()
        let root = cjguiComposableVertical(1, "reader-open-refusal", CjguiComposableUiStyle(
            growX: 1, growY: 1, gap: 12, padding: 20, background: theme.page.background))
        root.add(cjguiComposableText(2, "reader-open-refusal-reason", reason, theme.body))
        root.add(cjguiComposableText(3, "reader-open-refusal-next",
            "原正文文件已保留。请联系项目作者确认两章的正文归属，再更正记录 ID。", theme.body))
        return root
    }

    public func applyUiEvent(_: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(_: Int64, _: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func showPublishedReaderOpenRefusal(reason: String): Unit {
    let application = CjguiMacosApplication(maximumWindowCount: 1)
    try {
        let opened = application.openWindow(PublishedReaderOpenRefusal(reason),
            configuration: CjguiMacosApplicationWindowConfiguration("阅读项目无法打开", 650, 200))
        if (!opened.didOpen) { return }
        let window = application.window(opened.identifier.getOrThrow()).getOrThrow()
        while (window.isOpen()) { let _ = application.pumpOneTurn() }
    } catch (_) {
        // The caller has already emitted the precise refusal on stderr.
    } finally {
        application.close()
    }
}

// Validate through the same project loader, UI-document reader and catalog as
// ordinary startup. Acceptance in a native window remains the startup ticket's job.
private func validatePublishedSeed(root: String): PrototypeProject {
    let project = PrototypeProjectLoader.load(root)
    let document = cjguiReadUiDocument(project.uiDocumentPath)
    if (!document.ok) { throw Exception(document.issue) }
    let structure = CjguiGeneratedUiEncoding.decode(document.structureText)
    if (!structure.ok) { throw Exception(structure.reason) }
    let layout = structure.root.getOrThrow { => Exception("published_empty_layout") }
    let session = PrototypeSession(project, false)
    let validation = CjguiGeneratedUiValidator(session.catalog).validate(layout)
    if (!validation.accepted) {
        throw Exception("published_layout:${validation.reason} at ${validation.path}")
    }
    return project
}

private func publishedIdentifierSafe(identifier: String): Bool {
    if (identifier.size == 0 || !identifier.contains(".") || identifier.contains("..") ||
        identifier.startsWith(".") || identifier.endsWith(".")) {
        return false
    }
    for (byte in identifier.toArray()) {
        if (!(byte >= 0x61u8 && byte <= 0x7Au8) && !(byte >= 0x30u8 && byte <= 0x39u8) &&
            byte != 0x2Du8 && byte != 0x2Eu8) {
            return false
        }
    }
    return true
}

private func requirePublishedProjectIdentity(root: String, expected: String): Unit {
    let project = PrototypeProjectLoader.load(root)
    if (project.id != expected) {
        throw Exception("existing_project_identity_mismatch; 文件保留在 ${root}")
    }
}

private func publishedProjectDirectory(publication: Path): String {
    let manifest = PrototypeJsonParser.parse(prototypeReadFile(publication.join("manifest.json").toString(),
        64 * 1024, "published_manifest"))
    let bundleId = prototypeFieldText(manifest, "bundle_id")
    let projectId = prototypeFieldText(manifest, "project_id")
    if (prototypeFieldText(manifest, "format") != "cjgui.prototype-published-project.v1" ||
        !publishedIdentifierSafe(bundleId) || projectId.size == 0) {
        throw Exception("invalid_published_manifest")
    }
    let home = getVariable("HOME") ?? ""
    if (!home.startsWith("/") || !prototypeIsExistingDirectory(home)) {
        throw Exception("unavailable_user_home")
    }
    let projects = Path("${home}/Library/Application Support/${bundleId}/projects")
    let target = projects.join(cjguiUiDocumentDigest(projectId))
    if (exists(target)) {
        // The user owns an existing project. Never merge or reapply bundled files.
        requirePublishedProjectIdentity(target.toString(), projectId)
        return target.toString()
    }
    if (!exists(projects)) {
        try {
            Directory.create(projects, recursive: true)
        } catch (error: Exception) {
            // A concurrent first launch can create the parent between our check and mkdir.
            if (!exists(projects)) { throw error }
        }
    }

    let staging = Directory.createTemp(projects)
    try {
        let candidate = staging.join("project")
        copy(publication.join("seed"), to: candidate, overwrite: false)
        let checked = validatePublishedSeed(candidate.toString())
        if (checked.id != projectId) { throw Exception("published_seed_identity_mismatch") }
        try {
            // The shared Darwin no-overwrite primitive applies to the staged
            // directory too, so two initializers cannot replace each other.
            cjguiPublishNewFile(candidate, target)
        } catch (error: Exception) {
            if (!exists(target)) { throw error }
            requirePublishedProjectIdentity(target.toString(), projectId)
        }
        return target.toString()
    } finally {
        let _ = removeIfExists(staging, recursive: true)
    }
}

private func runPublishedProject(controller: PrototypeHostController): Int64 {
    let project = controller.sessionProject()
    let application = CjguiMacosApplication(maximumWindowCount: 1, exitDecisionProvider: controller)
    try {
        let opened = application.openWindow(controller,
            configuration: CjguiMacosApplicationWindowConfiguration(
                project.title, UInt32(project.windowWidth), UInt32(project.windowHeight)))
        if (!opened.didOpen) { throw Exception(opened.reason) }
        let window = application.window(opened.identifier.getOrThrow()).getOrThrow()
        controller.attachWindow(window)
        getStdOut().writeln("CJGUI_PROTOTYPE_HOST_READY project=${project.id} root=${project.root} " +
            "fields=${project.fields.size} records=${project.recordSet.records.size} view=${project.viewKind} " +
            "session=${controller.sessionStartupStatus()}")
        getStdOut().flush()
        var reported = false
        while (window.isOpen()) {
            let _ = application.pumpOneTurn()
            if (!window.isOpen()) { break }
            let _ = controller.settleDocument()
            let startup = controller.startupDocument()
            if (!reported && controller.regionForConnection().acceptedStructureVersion() > 0) {
                reported = true
                getStdOut().writeln("CJGUI_PROTOTYPE_HOST_STRUCTURE_ACCEPTED version=" +
                    "${controller.regionForConnection().acceptedStructureVersion()} document=${startup}")
                getStdOut().flush()
            }
            if (controller.takeCollaborationRequest()) {
                let connection = prototypeStartHostConnection(controller, window,
                    { candidate => application.attachExternalConnection(candidate) })
                controller.reportCollaborationOpened(connection.isSome())
                if (let Some(value) <- connection) {
                    if (let Some(info) <- value.connectionInfo()) {
                        getStdOut().writeln("CJGUI_PROTOTYPE_HOST_DESCRIPTOR ${info.descriptorPath}")
                        getStdOut().flush()
                    }
                }
            }
        }
    } finally {
        application.close()
    }
    getStdOut().writeln("CJGUI_PROTOTYPE_HOST_CLOSED endpoint=cleared")
    getStdOut().flush()
    return 0
}
