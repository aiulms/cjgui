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
