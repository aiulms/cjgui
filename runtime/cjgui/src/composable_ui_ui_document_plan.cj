package cjgui

import std.collection.*

class CjguiUiDocumentPlan {
    let preview: CjguiUiDocumentPreview

    init(preview: CjguiUiDocumentPreview) {
        this.preview = preview
    }
}

func uiDocBuildPlan(accepted: CjguiGeneratedUiAcceptedDocument, fileText: String, fileDigest: String,
    policy: String): CjguiUiDocumentPlan {
    let acceptedDecoded = CjguiGeneratedUiEncoding.decode(accepted.text)
    let fileDecoded = CjguiGeneratedUiEncoding.decode(fileText)
    if (!acceptedDecoded.ok || !fileDecoded.ok) {
        return CjguiUiDocumentPlan(
            CjguiUiDocumentPreview(accepted.version, accepted.digest, fileDigest, policy, "", "", "", "",
                accepted.version + 1, ArrayList<String>(),
                ArrayList<String>(["结构无法解析：accepted=${acceptedDecoded.reason} file=${fileDecoded.reason}"]),
                false))
    }
    let acceptedDefinitions = ArrayList<CjguiRuntimeCompositionDefinition>()
    for (payload in acceptedDecoded.definitions) {
        acceptedDefinitions.add(payload.definition)
    }
    let fileDefinitions = ArrayList<CjguiRuntimeCompositionDefinition>()
    for (payload in fileDecoded.definitions) {
        fileDefinitions.add(payload.definition)
    }
    let fileNames = HashSet<String>()
    for (definition in fileDefinitions) {
        fileNames.add(definition.name)
    }
    let acceptedNames = HashSet<String>()
    for (definition in acceptedDefinitions) {
        acceptedNames.add(definition.name)
    }
    let expectedDefinitions = ArrayList<CjguiRuntimeCompositionDefinition>()
    let removals = ArrayList<String>()
    if (policy == CJGUI_UI_DOCUMENT_POLICY_REPLACE) {
        for (definition in fileDefinitions) {
            expectedDefinitions.add(definition)
        }
        for (definition in acceptedDefinitions) {
            if (!fileNames.contains(definition.name)) {
                removals.add(definition.name)
            }
        }
    } else {
        let fileByName = HashMap<String, CjguiRuntimeCompositionDefinition>()
        for (definition in fileDefinitions) {
            fileByName.add(definition.name, definition)
        }
        for (definition in acceptedDefinitions) {
            if (let Some(replacement) <- fileByName.get(definition.name)) {
                expectedDefinitions.add(replacement)
            } else {
                expectedDefinitions.add(definition)
            }
        }
        for (definition in fileDefinitions) {
            if (!acceptedNames.contains(definition.name)) {
                expectedDefinitions.add(definition)
            }
        }
    }
    let definitionsText = StringBuilder()
    for (definition in expectedDefinitions) {
        definitionsText.append(cjguiCompositionDefinitionPayload(definition))
    }
    let formatVersion = if (expectedDefinitions.size > 0) {
        2
    } else {
        1
    }
    let expectedText = CjguiGeneratedUiEncoding.encodeCandidate(fileDecoded.root, formatVersion,
        definitions: definitionsText.toString())
    let expectedDigest = cjguiUiDocumentDigest(expectedText)
    let diff = cjguiUiDocumentDiffLines(accepted.text, expectedText)
    let changed = uiDocDiffHasChanges(diff)
    let candidateText = if (policy == CJGUI_UI_DOCUMENT_POLICY_REPLACE && removals.size > 0) {
        let builder = StringBuilder()
        builder.append("GENERATED_UI_STRUCTURE ${formatVersion}\n")
        for (name in removals) {
            builder.append("COMPOSITION_REMOVE ${name}\n")
        }
        // Re-emit from the file body, not the old header, so the candidate is
        // exactly the file plus the explicit removals.
        var bodyStart = 0
        while (bodyStart < fileText.size && fileText[bodyStart] != UInt8(10)) {
            bodyStart += 1
        }
        if (bodyStart < fileText.size) {
            builder.append(fileText[bodyStart + 1..fileText.size])
        }
        builder.toString()
    } else {
        fileText
    }
    let candidateDigest = cjguiUiDocumentDigest(candidateText)
    return CjguiUiDocumentPlan(
        CjguiUiDocumentPreview(accepted.version, accepted.digest, fileDigest, policy, candidateText, candidateDigest,
            expectedText, expectedDigest, accepted.version + 1, removals, diff, changed))
}

func uiDocSamePreview(left: CjguiUiDocumentPreview, right: CjguiUiDocumentPreview): Bool {
    if (left.acceptedVersion != right.acceptedVersion || left.acceptedDigest != right.acceptedDigest || left.policy != right
        .policy || left.candidateDigest != right.candidateDigest || left.expectedDigest != right.expectedDigest ||
        left.removals.size != right.removals.size) {
        return false
    }
    var index: Int64 = 0
    while (index < left.removals.size) {
        if (left.removals[index] != right.removals[index]) {
            return false
        }
        index += 1
    }
    return true
}
