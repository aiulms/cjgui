package cjgui

import std.io.*
import std.unittest.*
import std.unittest.testmacro.*

// Fill the cursor without printing thousands of identical records.
@Test
func inputLinkTraceRowsAdmitOrdinaryRowsThenOneTruncation(): Unit {
    var rows = CjguiInputLinkTraceRows()
    @Expect(rows.usedRows(), 0u64)
    for (_ in 0..4095) { rows = rows.advance() }
    @Expect(rows.usedRows(), 4095u64)
    rows = rows.write("input_link", "probe=last_ordinary", 0u64)
    @Expect(rows.usedRows(), 4096u64)
    rows = rows.write("input_link", "", 0u64)
    @Expect(rows.usedRows(), 4097u64)
    rows = rows.write("input_link", "", 0u64)
    @Expect(rows.usedRows(), 4097u64)
    rows = rows.advance()
    @Expect(rows.usedRows(), 4097u64)
}

@Test
func inputLinkTraceRowsAreIndependentValues(): Unit {
    var first = CjguiInputLinkTraceRows()
    let second = first
    first = first.advance()
    @Expect(first.usedRows(), 1u64)
    @Expect(second.usedRows(), 0u64)
    let third = first.write("input_link", "", 0u64)
    @Expect(third.usedRows(), 2u64)
    @Expect(first.usedRows(), 1u64)
}

@Test
func inputLinkTracePumpOrdinalContinuesAfterTruncation(): Unit {
    let output = ByteBuffer()
    let tracer = CjguiWindowInputLinkTracer(enabled: true, output: Some(output))
    let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, 35u32, 0u32, 0u32, 0u32,
        5u64, 1u64, 2, 5u32, 0, 0, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, 0, 0,
        0u64, 0u64, 0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
    @Assert(tracer.isEnabled(), true)
    @Assert(tracer.nextPumpOrdinal(0u32), 0u64)
    for (index in 0..4096) {
        let ordinal = tracer.nextPumpOrdinal(event.eventKind)
        @Assert(ordinal, UInt64(index + 1))
        @Assert(tracer.canRecordPumpRow(ordinal), true)
        @Assert(tracer.canRecordPumpTruncation(ordinal), false)
        tracer.recordPumpEvent(event, ordinal, 0u64)
    }
    @Assert(tracer.isActive(), false)
    let boundary = tracer.nextPumpOrdinal(event.eventKind)
    @Assert(boundary, 4097u64)
    @Assert(tracer.canRecordPumpRow(boundary), false)
    @Assert(tracer.canRecordPumpTruncation(boundary), true)
    tracer.recordPumpTruncation(0u64)
    @Assert(tracer.nextPumpOrdinal(0u32), 0u64)
    for (index in 4098..4102) {
        let ordinal = tracer.nextPumpOrdinal(event.eventKind)
        @Assert(ordinal, UInt64(index))
        @Assert(tracer.canRecordPumpRow(ordinal), false)
        @Assert(tracer.canRecordPumpTruncation(ordinal), false)
    }
    tracer.recordPumpTruncation(0u64)
    tracer.trace("pump", "unexpected_after_truncation", 0u64)

    var ordinary: Int64 = 0
    var truncation: Int64 = 0
    for (line in String.fromUtf8(output.bytes()).split("\n")) {
        if (line.isEmpty()) { continue }
        if (line == "CJGUI_INPUT_LINK stage=truncated source=owner") {
            truncation += 1
            continue
        }
        ordinary += 1
        @Assert(truncation, 0)
        @Assert(line.startsWith("CJGUI_INPUT_LINK session=0 "), true)
        @Assert(line.contains(" ordinal=${ordinary} available="), true)
    }
    @Assert(ordinary, 4096)
    @Assert(truncation, 1)
}

@Test
func inputLinkTraceDisabledDoesNotAdvanceOrWrite(): Unit {
    let output = ByteBuffer()
    let tracer = CjguiWindowInputLinkTracer(enabled: false, output: Some(output))
    let ordinal = tracer.nextPumpOrdinal(35u32)
    @Assert(ordinal, 0u64)
    @Assert(tracer.canRecordPumpRow(ordinal), false)
    @Assert(tracer.canRecordPumpTruncation(ordinal), false)
    tracer.recordPumpTruncation(0u64)
    tracer.trace("pump", "unexpected_disabled_record", 0u64)
    @Assert(output.bytes().size, 0)
}

@Test
func inputLinkPumpBatchKeepsItsOwnOrdinalRangeAndTailFacts(): Unit {
    let output = ByteBuffer()
    let tracer = CjguiWindowInputLinkTracer(enabled: true, output: Some(output))
    let refresh = CjguiWindowRefreshState()
    refresh.requestRefresh()
    var outer = tracer.beginPumpBatch(refresh)
    outer = outer.recording(2u64).recording(4u64)

    // A nested drain gets a separate stack value and cannot overwrite the
    // outer drain's first/last ordinals or count.
    var nested = tracer.beginPumpBatch(refresh)
    nested = nested.recording(5u64)
    @Assert(nested.eventCount(), 1u64)
    @Assert(outer.eventCount(), 2u64)
    @Assert(outer.firstEventOrdinal(), 2u64)
    @Assert(outer.lastEventOrdinal(), 4u64)

    refresh.requestRefresh()
    tracer.tracePumpBatchTail(outer, refresh, CjguiWindowNativeLifetime(),
        CjguiWindowWheelBatch((0, 0, 0u64, 0)),
        projectionRequired: true, interactionPaint: false, refreshNow: false)
    let line = String.fromUtf8(output.bytes())
    @Assert(line.contains("first_ordinal=2 last_ordinal=4 input_count=2"), true)
    @Assert(line.contains("request_before=1 request_after=2"), true)
    @Assert(line.contains("projection_required=true projection_requested=true route=refresh"), true)
    @Assert(line.contains("wheel_count=0 viewport_requests=0"), true)
}

@Test
func inputLinkPumpBatchDoesNotEmitWhenTracingIsDisabled(): Unit {
    let output = ByteBuffer()
    let tracer = CjguiWindowInputLinkTracer(enabled: false, output: Some(output))
    let batch = tracer.beginPumpBatch(CjguiWindowRefreshState()).recording(1u64)
    tracer.tracePumpBatchTail(batch, CjguiWindowRefreshState(), CjguiWindowNativeLifetime(),
        CjguiWindowWheelBatch((0, 0, 0u64, 0)),
        projectionRequired: false, interactionPaint: false, refreshNow: false)
    @Assert(batch.eventCount(), 0u64)
    @Assert(output.bytes().size, 0)
}
