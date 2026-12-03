package cjgui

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
    let tracer = CjguiWindowInputLinkTracer()
    @Expect(tracer.nextPumpOrdinal(0u32), 0u64)
    let first = tracer.nextPumpOrdinal(35u32)
    if (!tracer.isEnabled()) {
        @Expect(first, 0u64)
        @Expect(tracer.canRecordPumpRow(first), false)
        @Expect(tracer.canRecordPumpTruncation(first), false)
        return
    }
    @Expect(first, 1u64)
    @Expect(tracer.canRecordPumpRow(first), true)
    var rows = CjguiInputLinkTraceRows()
    for (_ in 0..4096) { rows = rows.advance() }
    let boundary = tracer.nextPumpOrdinal(35u32)
    @Expect(boundary, 2u64)
    @Expect(rows.canWriteRecord(), false)
    @Expect(rows.needsTruncation(), true)
    rows = rows.write("pump", "", 0u64)
    let after = tracer.nextPumpOrdinal(35u32)
    @Expect(after, 3u64)
    @Expect(rows.canWriteRecord(), false)
    @Expect(rows.needsTruncation(), false)
}
