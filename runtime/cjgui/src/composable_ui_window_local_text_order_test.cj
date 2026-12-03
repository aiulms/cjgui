package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private class LocalTextPublicationProbe <: CjguiComposableUiController & CjguiComposableUiBusinessOwnerRevisionProvider {
    private let textState: CjguiWindowLocalTextState
    var pendingDuringDeclaration = ""
    var continuationDuringDeclaration = ""
    var callbackOrder = ""
    var refuseDeclaration = false

    init(textState: CjguiWindowLocalTextState) { this.textState = textState }

    public func uiBusinessOwnerRevision(): Int64 {
        callbackOrder += "business "
        return 15
    }

    public func uiSceneVersion(): Int64 {
        callbackOrder += "declaration "
        pendingDuringDeclaration = textState.pending().value
        continuationDuringDeclaration = textState.continuation().value
        if (refuseDeclaration) { throw Exception("test_local_text_declaration_interrupted") }
        return 18
    }

    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableTextInput(454, "local-publication", "Local", "old",
            92, CjguiComposableUiStyle())
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

private func observeLocalTextPublication(referencePath: Bool, interrupted: Bool):
    (String, String, String, String, String, String) {
    let textState = CjguiWindowLocalTextState()
    let probe = LocalTextPublicationProbe(textState)
    let box = CjguiComposableUiRect(0, 0, 50, 50)
    let node = CjguiComposableUiLayoutNode(probe.buildUi(), box, box)
    textState.rememberHumanValue(node, "old", { => probe.uiBusinessOwnerRevision() }, { => probe.uiSceneVersion() })
    probe.callbackOrder = ""
    probe.refuseDeclaration = interrupted
    var thrown = ""
    try {
        if (referencePath) {
            // The original event-28 production path, still present as the legacy method.
            textState.rememberHumanValue(node, "new", { => probe.uiBusinessOwnerRevision() }, { => probe.uiSceneVersion() })
        } else {
            textState.rememberHumanValueFromController(node, "new", probe)
        }
    } catch (error: Exception) { thrown = error.message }
    return (probe.pendingDuringDeclaration, probe.continuationDuringDeclaration, textState.pending().value,
        textState.continuation().value, probe.callbackOrder, thrown)
}

@Test
func localTextPendingIsVisibleBeforeDeclarationReturnsWithoutWindow(): Unit {
    let original = observeLocalTextPublication(true, false)
    @Assert(original[0], "new")
    @Assert(original[1], "old")
    @Assert(original[2], "new")
    @Assert(original[3], "new")
    @Assert(original[4], "business declaration ")
    @Assert(original[5], "")
    let active = observeLocalTextPublication(false, false)
    println("CJGUI_LOCAL_TEXT_PUBLICATION old_path=${original[0]}:${original[1]} active_path=${active[0]}:${active[1]}")
    @Assert(active[0], original[0])
    @Assert(active[1], original[1])
    @Assert(active[2], original[2])
    @Assert(active[3], original[3])
    @Assert(active[4], original[4])
    @Assert(active[5], original[5])
}

@Test
func localTextKeepsPendingWhenDeclarationThrowsWithoutWindow(): Unit {
    let original = observeLocalTextPublication(true, true)
    @Assert(original[2], "new")
    @Assert(original[3], "old")
    @Assert(original[5], "test_local_text_declaration_interrupted")
    let active = observeLocalTextPublication(false, true)
    println("CJGUI_LOCAL_TEXT_INTERRUPT old_path=${original[2]}:${original[3]} active_path=${active[2]}:${active[3]}")
    @Assert(active[5], original[5])
    @Assert(active[2], original[2])
    @Assert(active[3], original[3])
    @Assert(active[0], original[0])
    @Assert(active[1], original[1])
    @Assert(active[4], original[4])
}
