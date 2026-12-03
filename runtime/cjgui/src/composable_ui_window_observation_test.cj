package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
func preparationCorrelationMergesOnlyLastSameThreadRowAndPreservesFinalCapacityMerge(): Unit {
    let trace = CjguiWindowPreparationCorrelation(enabled: true, endSemantic: "body", selection: false)
    @Assert(trace.prepareToAppend("same", 10u64, 2u64, 4u64, 7u64), true)
    trace.append("same", "first", 10u64, 2u64, 4u64, 7u64, 99u64)
    @Assert(trace.prepareToAppend("same", 11u64, 3u64, 5u64, 7u64), false)
    @Assert(trace.prepareToAppend("same", 12u64, 4u64, 6u64, 8u64), true)
    trace.append("same", "different_thread", 12u64, 4u64, 6u64, 8u64, 99u64)

    for (index in 2..1024) {
        let key = "row:${index}"
        @Assert(trace.prepareToAppend(key, UInt64(index), 1u64, UInt64(index), 3u64), true)
        trace.append(key, key, UInt64(index), 1u64, UInt64(index), 3u64, 0u64)
    }
    @Assert(trace.prepareToAppend("overflow", 2046u64, 5u64, 2047u64, 3u64), false)
    @Assert(trace.prepareToAppend("row:1023", 2048u64, 6u64, 2049u64, 3u64), false)
    trace.finish(17u64, 3, 4)
    trace.finish(18u64, 3, 5)
    @Assert(trace.shouldRecord(), false)
}

private func correlationBody(nodeId: Int64, semanticId: String, value: String): CjguiComposableUiScene {
    let bounds = CjguiComposableUiRect(0, 0, 80, 40)
    let node = cjguiComposableText(nodeId, semanticId, value, CjguiComposableUiStyle())
    return CjguiComposableUiScene(3, bounds,
        ArrayList<CjguiComposableUiLayoutNode>([CjguiComposableUiLayoutNode(node, bounds, bounds)]))
}

@Test
func preparationCorrelationMatchesOnlyAnArmedOrNamedNonemptyBody(): Unit {
    let body = correlationBody(7, "body/text", "content")
    let empty = correlationBody(7, "body/text", "")
    let other = correlationBody(8, "other/text", "content")
    let startup = CjguiWindowPreparationCorrelation(enabled: true, endSemantic: "body/", selection: false)
    @Assert(startup.shouldRecord(), true)
    @Assert(startup.matchesAcceptedBody(body), true)
    @Assert(startup.matchesAcceptedBody(empty), false)
    @Assert(startup.matchesAcceptedBody(other), false)
    let selection = CjguiWindowPreparationCorrelation(enabled: true, endSemantic: "other/", selection: true)
    @Assert(selection.shouldArmSelection(), true)
    @Assert(selection.matchesAcceptedBody(body), false)
    selection.armSelection(5u64, 7)
    @Assert(selection.shouldArmSelection(), false)
    @Assert(selection.matchesAcceptedBody(other), false)
    @Assert(selection.matchesAcceptedBody(empty), false)
    @Assert(selection.matchesAcceptedBody(body), true)
}
