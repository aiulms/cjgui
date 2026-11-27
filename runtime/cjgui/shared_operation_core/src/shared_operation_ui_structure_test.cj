package cjgui_shared_operation_core

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class LegacyStructureProvider <: CjguiSharedOperationUiStructureProvider {
    private let dump: String
    init(dump: String) { this.dump = dump }
    public func uiStructureDump(): String { return dump }
}

private class AcceptedStructureProvider <: CjguiSharedOperationUiStructureProvider {
    private let snapshot: CjguiSharedOperationUiStructureSnapshot
    var requestedLimit: Int64 = -1

    init(snapshot: CjguiSharedOperationUiStructureSnapshot) { this.snapshot = snapshot }
    public func uiStructureDump(): String { return "old dump is not the accepted snapshot" }
    public func uiStructureSnapshot(maxNodes: Int64): ?CjguiSharedOperationUiStructureSnapshot {
        requestedLimit = maxNodes
        return Some(snapshot)
    }
}

private func uiStructureTestNode(semanticId: String, label!: String = "", value!: String = "",
    parentIndex!: Int64 = -1): CjguiSharedOperationUiStructureNode {
    return CjguiSharedOperationUiStructureNode(7, 1, parentIndex: parentIndex, semanticId: semanticId,
        label: label, value: value, fieldId: "", actionName: "", operationActionName: "",
        operationResourceId: 0, resourceId: 0, displayValueRole: "", gap: 0, padding: 0,
        x: 1, y: 2, width: 3, height: 4, enabled: true, readOnly: false)
}

private func uiStructureConnection(provider: ?CjguiSharedOperationUiStructureProvider,
    authorized!: Bool = true): CjguiSharedOperationExternalConnection {
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>([
        CjguiSharedOperationExternalActionScope("GET_CONTEXT", ArrayList<Int64>(), true)
    ])
    if (authorized) {
        scopes.add(CjguiSharedOperationExternalActionScope("GET_UI_STRUCTURE", ArrayList<Int64>(), true))
    }
    let connection = CjguiSharedOperationExternalConnection(
        CjguiSharedOperationList(ArrayList<CjguiSharedOperationRecord>()),
        CjguiSharedOperationExternalAuthorization("ui-structure-client", "ui-structure-capability", scopes))
    if (let Some(active) <- provider) {
        let _ = connection.enableUiStructureRead(active)
    }
    return connection
}

private func uiStructureRequest(connection: CjguiSharedOperationExternalConnection, command: String): String {
    return connection.dispatchPayload("PROTOCOL CJGUI_SHARED_OPERATION/2\nAUTH ui-structure-capability\n${command}")
}

@Test
func uiStructureVersionedReadChecksOptInAndAuthorization(): Unit {
    let missing = uiStructureConnection(None)
    @Assert(uiStructureRequest(missing, "GET_UI_STRUCTURE 1").contains("ERROR ui_structure_unavailable"), true)
    let denied = uiStructureConnection(Some(LegacyStructureProvider("")), authorized: false)
    @Assert(uiStructureRequest(denied, "GET_UI_STRUCTURE 1").contains("ERROR unauthorized_action"), true)
    @Assert(uiStructureRequest(denied, "GET_CONTEXT 0").contains("\nACTION GET_UI_STRUCTURE "), false)
    @Assert(uiStructureRequest(missing, "GET_CONTEXT 0").contains("\nACTION GET_UI_STRUCTURE "), false)
    let enabled = uiStructureConnection(Some(LegacyStructureProvider("")))
    @Assert(uiStructureRequest(enabled, "GET_CONTEXT 0").contains("\nACTION GET_UI_STRUCTURE "), true)
    @Assert(uiStructureRequest(enabled, "INVOKE 0 GET_UI_STRUCTURE 0 0").contains("ERROR unauthorized_action"), true)
    @Assert(uiStructureRequest(enabled, "GET_UI_STRUCTURE 2").contains("ERROR invalid_request"), true)
    @Assert(uiStructureRequest(enabled, "GET_UI_STRUCTURE 1\nID 1").contains("ERROR invalid_request"), true)
}

@Test
func uiStructureLegacyProviderUsesOnlyItsOriginalFormat(): Unit {
    let row = "7|1|node|A title|value||||0|0||0|0|1,2,3,4"
    let connection = uiStructureConnection(Some(LegacyStructureProvider("${row}\n")))
    @Assert(uiStructureRequest(connection, "GET_UI_STRUCTURE"),
        "PROTOCOL CJGUI_SHARED_OPERATION/2\nKIND UI_STRUCTURE\nCOUNT 1\nNODE ${row}\nEND")
    @Assert(uiStructureRequest(connection, "GET_UI_STRUCTURE 1").contains("ERROR ui_structure_format_unavailable"), true)
}

@Test
func uiStructureLegacyEmptySceneHasNoBlankProtocolLine(): Unit {
    let connection = uiStructureConnection(Some(LegacyStructureProvider("")))
    @Assert(uiStructureRequest(connection, "GET_UI_STRUCTURE"),
        "PROTOCOL CJGUI_SHARED_OPERATION/2\nKIND UI_STRUCTURE\nCOUNT 0\nEND")
}

@Test
func uiStructureTransmitsAcceptedFieldsWithIndependentByteBoundaries(): Unit {
    let nodes = ArrayList<CjguiSharedOperationUiStructureNode>([
        uiStructureTestNode("root"),
        CjguiSharedOperationUiStructureNode(8000000000000000123, 4, parentIndex: 0, semanticId: "node:混 😀",
            label: "  标签 | A\\B\nEND\n🙂  ", value: " 值  \r\nEND|尾 😀 ", fieldId: "field|jobName",
            actionName: "EDIT_DRAFT_TEXT", operationActionName: "APPLY_DRAFT", operationResourceId: 6301,
            resourceId: 6201, displayValueRole: "draft", gap: 5, padding: 7,
            x: -8, y: 3, width: 100, height: 21, enabled: false, readOnly: true)
    ])
    let connection = uiStructureConnection(Some(AcceptedStructureProvider(
        CjguiSharedOperationUiStructureSnapshot(7, true, 2, nodes))))
    let reply = uiStructureRequest(connection, "GET_UI_STRUCTURE 1")
    let expected = "PROTOCOL CJGUI_SHARED_OPERATION/2\nKIND UI_STRUCTURE\nFORMAT 1 UTF8_HEX\n" +
        "SCENE_VERSION 7\nSCENE_VALID 1\nCOUNT 2\nTOTAL_COUNT 2\n" +
        "NODE 7 1 -1 0 0 0 0 1 2 3 4 1 0 4 726F6F74 0 - 0 - 0 - 0 - 0 - 0 -\n" +
        "NODE 8000000000000000123 4 0 6301 6201 5 7 -8 3 100 21 0 1 13 6E6F64653AE6B7B720F09F9880 " +
        "25 2020E6A087E7ADBE207C20415C420A454E440AF09F99822020 21 20E580BC20200D0A454E447CE5B0BE20F09F988020 " +
        "13 6669656C647C6A6F624E616D65 15 454449545F44524146545F54455854 11 4150504C595F4452414654 5 6472616674\nEND"
    @Assert(reply, expected)
    @Assert(uiStructureRequest(connection, "GET_UI_STRUCTURE").contains("ERROR legacy_ui_structure_requires_format"),
        true)
}

@Test
func uiStructureVersionedEmptyAcceptedSceneIsDifferentFromUnavailable(): Unit {
    let snapshot = CjguiSharedOperationUiStructureSnapshot(9, true, 0,
        ArrayList<CjguiSharedOperationUiStructureNode>())
    let connection = uiStructureConnection(Some(AcceptedStructureProvider(snapshot)))
    @Assert(uiStructureRequest(connection, "GET_UI_STRUCTURE 1"),
        "PROTOCOL CJGUI_SHARED_OPERATION/2\nKIND UI_STRUCTURE\nFORMAT 1 UTF8_HEX\n" +
        "SCENE_VERSION 9\nSCENE_VALID 1\nCOUNT 0\nTOTAL_COUNT 0\nEND")
}

@Test
func uiStructureSafeTypedNodeStillSupportsTheBareRequest(): Unit {
    let snapshot = CjguiSharedOperationUiStructureSnapshot(1, true, 1,
        ArrayList<CjguiSharedOperationUiStructureNode>([uiStructureTestNode("node", label: "A title", value: "value")]))
    let connection = uiStructureConnection(Some(AcceptedStructureProvider(snapshot)))
    @Assert(uiStructureRequest(connection, "GET_UI_STRUCTURE"),
        "PROTOCOL CJGUI_SHARED_OPERATION/2\nKIND UI_STRUCTURE\nCOUNT 1\n" +
        "NODE 7|1|node|A title|value||||0|0||0|0|1,2,3,4\nEND")
}

@Test
func uiStructureRowAndFrameBudgetsOnlyTruncateOnNodeBoundaries(): Unit {
    let root = uiStructureTestNode("root")
    let nodes = ArrayList<CjguiSharedOperationUiStructureNode>()
    for (_ in 0..4097) { nodes.add(root) }
    let provider = AcceptedStructureProvider(CjguiSharedOperationUiStructureSnapshot(1, true, 4097, nodes))
    let reply = uiStructureRequest(uiStructureConnection(Some(provider)), "GET_UI_STRUCTURE 1")
    @Assert(provider.requestedLimit, 4096)
    @Assert(reply.contains("\nCOUNT 4096\nTOTAL_COUNT 4097\nTRUNCATED 1\n"), true)
    @Assert(reply.split("\n").size, 4105)

    let largeText = StringBuilder()
    let chunk = "xxxxxxxxxxxxxxxx"
    for (_ in 0..131072) { largeText.append(chunk) }
    let text = largeText.toString()
    let largeNode = uiStructureTestNode("large", label: text, value: text, parentIndex: 0)
    let huge = CjguiSharedOperationUiStructureSnapshot(1, true, 3,
        ArrayList<CjguiSharedOperationUiStructureNode>([root, largeNode, uiStructureTestNode("later")]))
    let bounded = uiStructureRequest(uiStructureConnection(Some(AcceptedStructureProvider(huge))), "GET_UI_STRUCTURE 1")
    @Assert(bounded.contains("\nCOUNT 1\nTOTAL_COUNT 3\nTRUNCATED 1\n"), true)
    @Assert(bounded.split("\n").size, 10)
    @Assert(bounded.endsWith("0 -\nEND"), true)
    @Assert(CjguiSharedOperationFrame.encode(bounded).size > bounded.size, true)
}
