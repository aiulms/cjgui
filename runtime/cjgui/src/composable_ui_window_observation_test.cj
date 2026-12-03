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

@Test
func layoutSliceObservationRequiresBeginAndKeepsInvalidCpuUnknown(): Unit {
    let trace = CjguiWindowLayoutSliceTrace(true)
    @Assert(trace.mayBegin(), true)
    @Assert(trace.mayEnd(), false)

    trace.begin(7u64, 100u64, 1000u64)
    @Assert(trace.mayEnd(), true)
    let valid = trace.measure(2000u64, 150u64, 7u64)
    @Assert(valid.cpuValid, true)
    @Assert(valid.cpuText, "50")
    @Assert(trace.timingDetails(valid),
        "begin_ns=1000 end_ns=2000 wall_ns=1000 cpu_ns=50 cpu_valid=true begin_tid=7 end_tid=7")
    @Assert(trace.nextRecordIndex(), 1)
    trace.finishRow("layout_slice_probe=valid")
    @Assert(trace.mayEnd(), false)

    trace.begin(7u64, 150u64, 3000u64)
    let changedThread = trace.measure(5000u64, 200u64, 8u64)
    @Assert(changedThread.cpuValid, false)
    @Assert(changedThread.cpuText, "unknown")
    trace.begin(7u64, UInt64.Max, 6000u64)
    let missingCpu = trace.measure(7000u64, UInt64.Max, 7u64)
    @Assert(missingCpu.cpuValid, false)
    @Assert(missingCpu.cpuText, "unknown")
}

@Test
func layoutSliceObservationStopsSamplingAt1024Records(): Unit {
    let trace = CjguiWindowLayoutSliceTrace(true)
    var index: Int64 = 0
    while (index < 1024) {
        @Assert(trace.mayBegin(), true)
        trace.begin(3u64, UInt64(index + 1), UInt64(index + 10))
        @Assert(trace.mayEnd(), true)
        let measurement = trace.measure(UInt64(index + 20), UInt64(index + 2), 3u64)
        @Assert(measurement.cpuValid, true)
        @Assert(trace.nextRecordIndex(), index + 1)
        index += 1
    }
    trace.finishRow("layout_slice_probe=full")
    @Assert(trace.mayBegin(), false)
    @Assert(trace.mayEnd(), false)
    let disabled = CjguiWindowLayoutSliceTrace(false)
    @Assert(disabled.mayBegin(), false)
    @Assert(disabled.mayEnd(), false)
}
