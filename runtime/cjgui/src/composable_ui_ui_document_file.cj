package cjgui

import std.fs.*
import cjgui_shared_operation_core.cjguiPublishNewFile

/// Writes through a sibling temporary file. Existing-file replacement relies
/// on the caller's cooperative digest check. A new target uses shared
/// publication, including Darwin's exclusive rename on macOS.
func uiDocumentAtomicWrite(path: String, text: String, overwrite!: Bool = true): String {
    if (path.size == 0) {
        return "ui_document_path_empty"
    }
    var temporary: ?Path = None
    try {
        let target = Path(path)
        let parent = target.parent
        let directory = if (parent.toString().size == 0) { Path(".") } else { parent }
        if (!exists(directory)) { return "ui_document_path" }
        let created = Directory.createTemp(directory)
        temporary = Some(created)
        let temporaryPath = created.join("cjgui-ui-document")
        File.writeTo(temporaryPath, text.toArray())
        if (overwrite) {
            rename(temporaryPath, to: target, overwrite: true)
        } else {
            cjguiPublishNewFile(temporaryPath, target)
        }
        return ""
    } catch (_) {
        if (!overwrite) {
            if (let Some(issue) <- uiDocumentUnusedTargetIssue(path, "ui_document_write_failed_target_busy")) {
                return issue
            }
        }
        return "ui_document_write_failed"
    } finally {
        if (let Some(created) <- temporary) {
            try {
                let _ = removeIfExists(created, recursive: true)
            } catch (_) {}
        }
    }
}

func uiDocumentUnusedTargetIssue(path: String, occupied: String): ?String {
    try {
        return if (exists(Path(path))) { Some(occupied) } else { None }
    } catch (_) {
        return Some("ui_document_path")
    }
}

func uiDocumentSourcePath(path: String): Path {
    let value = Path(path)
    try {
        return canonicalize(value)
    } catch (_) {
        let directory = value.parent
        let parent = if (directory.toString().size == 0) { Path(".") } else { directory }
        try {
            return canonicalize(parent).join(value.fileName)
        } catch (_) {
            return value.normalize()
        }
    }
}
