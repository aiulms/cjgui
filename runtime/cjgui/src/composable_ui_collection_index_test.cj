// Decisive tests for the public collection catalog projection
// (composable_ui_collection_index.cj). Pure standard Cangjie: no window, no
// native module and no application owner is needed.
package cjgui

import std.collection.*

class CollectionIndexTestOrder <: CjguiComposableUiCollectionOrder {
    var keys: ArrayList<String>
    var keyReads: Int64 = 0

    init(keys: ArrayList<String>) {
        this.keys = keys
    }

    public func count(): Int64 {
        return keys.size
    }

    public func keyAt(index: Int64): String {
        keyReads += 1
        if (index < 0 || index >= keys.size) {
            return ""
        }
        return keys[index]
    }

    public func indexOfKey(key: String): Int64 {
        var index: Int64 = 0
        while (index < keys.size) {
            if (keys[index] == key) {
                return index
            }
            index += 1
        }
        return -1
    }

    public func isSelectableAt(index: Int64): Bool {
        return index >= 0 && index < keys.size
    }
}

private func indexTestFacts(semanticId: String, total: Int64, visible: Int64,
    start: Int64, end: Int64, selected: ArrayList<String>, focus: String,
    version: Int64): CjguiComposableUiCollectionIndexFacts {
    return CjguiComposableUiCollectionIndexFacts(semanticId, total, visible, start, end,
        selected, focus, version)
}

private func indexTestRows(order: CjguiComposableUiCollectionOrder): ArrayList<CjguiComposableUiCollectionIndexRow> {
    return cjguiComposableUiCollectionIndexRows(order,
        { key: String => "Name ${key}" },
        { key: String => "owner:${key}" })
}

private func indexRowLines(text: String): ArrayList<String> {
    let result = ArrayList<String>()
    for (line in text.split("\n")) {
        if (line.startsWith("ROW ")) {
            result.add(line)
        }
    }
    return result
}

@Test
func collectionIndexFollowsCurrentOrderAndKeepsStableKeys(): Unit {
    // A sorted projection changes what a row index means, never which business
    // key it names. The association is the caller's own acting identity.
    let order = CollectionIndexTestOrder(ArrayList<String>(["asset-0003", "asset-0001", "asset-0002"]))
    let facts = indexTestFacts("prototype-record-list", 3, 3, 0, 2,
        ArrayList<String>(["asset-0001"]), "asset-0001", 7)
    let text = cjguiComposableUiCollectionIndexText(facts, indexTestRows(order))
    let lines = text.split("\n")
    @Assert(lines[0], CJGUI_COMPOSABLE_UI_COLLECTION_INDEX_ENCODING)
    @Assert(lines[1], "COLLECTION prototype-record-list")
    @Assert(lines[2], "TOTAL 3")
    @Assert(lines[3], "VISIBLE 3")
    @Assert(lines[4], "MATERIALIZED 0 2")
    @Assert(lines[5], "SELECTED asset-0001")
    @Assert(lines[6], "FOCUS asset-0001")
    @Assert(lines[7], "VERSION 7")
    @Assert(lines[8], "ROWS 3")
    let rows = indexRowLines(text)
    @Assert(rows.size, 3)
    @Assert(rows[0], "ROW 0\tasset-0003\towner:asset-0003\tName asset-0003")
    @Assert(rows[1], "ROW 1\tasset-0001\towner:asset-0001\tName asset-0001")
    @Assert(rows[2], "ROW 2\tasset-0002\towner:asset-0002\tName asset-0002")
    @Assert(lines[lines.size - 1], "END")
    // The same inputs always produce the same bytes, so a reader can page a
    // version without re-deriving offsets from a different encoding.
    @Assert(cjguiComposableUiCollectionIndexText(facts, indexTestRows(order)), text)
}

@Test
func collectionIndexEscapesNamesThatWouldBreakTheLineStructure(): Unit {
    let rows = ArrayList<CjguiComposableUiCollectionIndexRow>()
    rows.add(CjguiComposableUiCollectionIndexRow("k\t1", "100%\t纯\n标题\r", "owner:1"))
    let facts = indexTestFacts("c\t1", 1, 1, 0, 1, ArrayList<String>(), "", 1)
    let text = cjguiComposableUiCollectionIndexText(facts, rows)
    @Assert(text.contains("COLLECTION c%091"), true)
    let rowLines = indexRowLines(text)
    @Assert(rowLines.size, 1)
    @Assert(rowLines[0], "ROW 0\tk%091\towner:1\t100%25%09%E7%BA%AF%0A%E6%A0%87%E9%A2%98%0D")
    // Exactly four fields: an escaped tab inside a name must not invent a column.
    @Assert(rowLines[0].split("\t").size, 4)
    // A newline inside a name must not invent a line.
    @Assert(text.split("\n").size, 9)
    @Assert(cjguiComposableUiCollectionIndexEscape("%"), "%25")
    @Assert(cjguiComposableUiCollectionIndexEscape("a%09b"), "a%2509b")
    // The whole catalog is ASCII, so every byte offset in it is a legal range
    // boundary and no bounded read can split a character of a name.
    var ascii = true
    for (byte in text.toArray()) {
        if (byte >= 0x80) {
            ascii = false
        }
    }
    @Assert(ascii, true)
    @Assert(cjguiUtf8Length(text), Int64(text.toArray().size))
}

@Test
func collectionIndexEmptyCollectionIsANormalNamedResult(): Unit {
    let order = CollectionIndexTestOrder(ArrayList<String>())
    let facts = indexTestFacts("empty-list", 0, 0, 0, 0, ArrayList<String>(), "", 0)
    let text = cjguiComposableUiCollectionIndexText(facts, indexTestRows(order))
    @Assert(text.contains("TOTAL 0"), true)
    @Assert(text.contains("VISIBLE 0"), true)
    @Assert(text.contains("ROWS 0"), true)
    @Assert(text.contains("SELECTED"), false)
    @Assert(text.contains("FOCUS"), false)
    @Assert(text.endsWith("END"), true)
    @Assert(indexRowLines(text).size, 0)
}

@Test
func collectionIndexKeepsHiddenSelectionAndListsOnlyVisibleRows(): Unit {
    let full = CollectionIndexTestOrder(ArrayList<String>(["r0", "r1", "r2", "r3", "r4"]))
    let selection = CjguiComposableUiCollectionSelection()
    selection.click("r1", false, false, full)
    selection.click("r3", true, false, full)
    let versionBefore = selection.selectionVersion()
    // The filter hides r1; the selection still owns it. Publishing the catalog
    // must neither prune it nor list it as a visible row.
    let filtered = CollectionIndexTestOrder(ArrayList<String>(["r3", "r4"]))
    let facts = indexTestFacts("list", 5, 2, 0, 2, selection.selectedKeysInOrder(),
        selection.focus(), 11)
    let text = cjguiComposableUiCollectionIndexText(facts, indexTestRows(filtered))
    @Assert(text.contains("SELECTED r1\n"), true)
    @Assert(text.contains("SELECTED r3\n"), true)
    @Assert(text.contains("TOTAL 5"), true)
    @Assert(text.contains("VISIBLE 2"), true)
    @Assert(text.contains("ROWS 2"), true)
    let rows = indexRowLines(text)
    @Assert(rows[0], "ROW 0\tr3\towner:r3\tName r3")
    @Assert(rows[1], "ROW 1\tr4\towner:r4\tName r4")
    @Assert(selection.selectionVersion(), versionBefore)
    @Assert(selection.selectedKeysInOrder(), ArrayList<String>(["r1", "r3"]))
}

@Test
func collectionIndexReadTouchesEachLogicalRowOnceAndNoSelection(): Unit {
    let order = CollectionIndexTestOrder(ArrayList<String>(["r0", "r1", "r2", "r3"]))
    let selection = CjguiComposableUiCollectionSelection()
    selection.click("r2", false, false, order)
    order.keyReads = 0
    let versionBefore = selection.selectionVersion()
    let rows = indexTestRows(order)
    // One key read per logical row: no UI row is built and no extra pass over
    // the collection is hidden inside the projection.
    @Assert(order.keyReads, 4)
    @Assert(rows.size, 4)
    @Assert(selection.selectionVersion(), versionBefore)
    @Assert(selection.focus(), "r2")
    let facts = indexTestFacts("list", 4, 4, 0, 4, selection.selectedKeysInOrder(),
        selection.focus(), 3)
    let _ = cjguiComposableUiCollectionIndexText(facts, rows)
    @Assert(selection.selectionVersion(), versionBefore)
}

@Test
func collectionIndexSkipsEmptyKeysRatherThanPublishingThem(): Unit {
    let order = CollectionIndexTestOrder(ArrayList<String>(["r0", "", "r2"]))
    let rows = indexTestRows(order)
    @Assert(rows.size, 2)
    @Assert(rows[0].key, "r0")
    @Assert(rows[1].key, "r2")
    let facts = indexTestFacts("list", 3, 3, 0, 3, ArrayList<String>(), "", 1)
    let text = cjguiComposableUiCollectionIndexText(facts, rows)
    @Assert(indexRowLines(text)[1], "ROW 1\tr2\towner:r2\tName r2")
}

private func indexFirstContinuationByte(text: String): Int64 {
    let bytes = text.toArray()
    var index: Int64 = 0
    while (index < bytes.size) {
        if ((bytes[index] & 0xC0) == 0x80) {
            return index
        }
        index += 1
    }
    return -1
}

@Test
func collectionIndexRangePagesWholeTextAtExactIntervals(): Unit {
    let order = CollectionIndexTestOrder(ArrayList<String>(["r0", "r1", "r2"]))
    let facts = indexTestFacts("list", 3, 3, 0, 1, ArrayList<String>(["r1"]), "r1", 7)
    let text = cjguiComposableUiCollectionIndexText(facts, indexTestRows(order))
    let total = cjguiUtf8Length(text)
    let builder = StringBuilder()
    var cursor: Int64 = 0
    var segments: Int64 = 0
    // The transport only accepts a served interval equal to the requested one,
    // so paging must be exact: no shifted start, no shortened tail.
    while (cursor < total) {
        let limit = if (cursor + 7 > total) { total } else { cursor + 7 }
        let slice = cjguiComposableUiCollectionIndexRange(text, 7, cursor, limit)
        @Assert(slice.complete, true)
        @Assert(slice.contentVersion, 7)
        @Assert(slice.byteLength, total)
        @Assert(slice.requestedStart, cursor)
        @Assert(slice.actualStart, cursor)
        @Assert(slice.byteCount(), limit - cursor)
        builder.append(slice.content)
        cursor = limit
        segments += 1
    }
    @Assert(segments > 1, true)
    @Assert(cursor, total)
    @Assert(builder.toString(), text)
    // Every single byte offset of a catalog is a legal boundary, including the
    // offsets inside an escaped multi-byte name.
    var single = StringBuilder()
    var offset: Int64 = 0
    while (offset < total) {
        let slice = cjguiComposableUiCollectionIndexRange(text, 7, offset, offset + 1)
        @Assert(slice.complete, true)
        @Assert(slice.byteCount(), 1)
        single.append(slice.content)
        offset += 1
    }
    @Assert(single.toString(), text)
}

@Test
func collectionIndexRangeRefusesABoundaryInsideAScalar(): Unit {
    // The helper stays honest for UTF-8 text that is not a catalog: it names the
    // refusal instead of silently serving a different interval.
    let text = "名称资产"
    let bytes = text.toArray()
    let middle = indexFirstContinuationByte(text)
    @Assert(middle, 1)
    let insideStart = cjguiComposableUiCollectionIndexRange(text, 2, middle, middle + 3)
    @Assert(insideStart.complete, false)
    @Assert(insideStart.pendingReason, "invalid_text_boundary")
    @Assert(insideStart.content, "")
    let insideEnd = cjguiComposableUiCollectionIndexRange(text, 2, 0, 1)
    @Assert(insideEnd.complete, false)
    @Assert(insideEnd.pendingReason, "invalid_text_boundary")
    let aligned = cjguiComposableUiCollectionIndexRange(text, 2, 0, 3)
    @Assert(aligned.complete, true)
    @Assert(aligned.content, "名")
    @Assert(aligned.byteCount(), 3)
    @Assert(cjguiIsUtf8Boundary(bytes, aligned.actualStart), true)
    @Assert(cjguiIsUtf8Boundary(bytes, aligned.actualStart + aligned.byteCount()), true)
}

@Test
func collectionIndexRangeServesEmptyIntervalsNormally(): Unit {
    let order = CollectionIndexTestOrder(ArrayList<String>(["r0"]))
    let facts = indexTestFacts("list", 1, 1, 0, 1, ArrayList<String>(), "", 2)
    let text = cjguiComposableUiCollectionIndexText(facts, indexTestRows(order))
    let total = cjguiUtf8Length(text)
    let zero = cjguiComposableUiCollectionIndexRange(text, 2, 0, 0)
    @Assert(zero.complete, true)
    @Assert(zero.byteCount(), 0)
    @Assert(zero.content, "")
    let atEnd = cjguiComposableUiCollectionIndexRange(text, 2, total, total)
    @Assert(atEnd.complete, true)
    @Assert(atEnd.actualStart, total)
    @Assert(atEnd.byteCount(), 0)
    let empty = cjguiComposableUiCollectionIndexRange("", 2, 0, 0)
    @Assert(empty.complete, true)
    @Assert(empty.byteLength, 0)
    @Assert(empty.byteCount(), 0)
}

@Test
func collectionIndexProjectionVersionCoversEverySerializedFact(): Unit {
    let order = CollectionIndexTestOrder(ArrayList<String>(["r0", "r1", "r2"]))
    let projection = CjguiComposableUiCollectionIndexProjection()
    let initial = { v: Int64 => cjguiComposableUiCollectionIndexText(
        indexTestFacts("list", 3, 3, 0, 1, ArrayList<String>(), "", v), indexTestRows(order)) }
    let first = projection.project(initial)
    let firstVersion = projection.currentVersion()
    @Assert(firstVersion > 0, true)
    @Assert(first.contains("VERSION ${firstVersion}"), true)
    // Same facts: same version and same bytes, so a continuation stays on one
    // immutable projection.
    @Assert(projection.project(initial), first)
    @Assert(projection.currentVersion(), firstVersion)
    // A scroll-only change moves the materialized interval: the bytes differ and
    // the catalog version moves with them, while no business revision exists here
    // to bump. An old-version continuation must be refused by the app, never
    // served mixed bytes.
    let moved = { v: Int64 => cjguiComposableUiCollectionIndexText(
        indexTestFacts("list", 3, 3, 1, 2, ArrayList<String>(), "", v), indexTestRows(order)) }
    let scrolled = projection.project(moved)
    let scrolledVersion = projection.currentVersion()
    @Assert(scrolledVersion > firstVersion, true)
    @Assert(scrolled != first, true)
    @Assert(scrolled.contains("MATERIALIZED 1 2"), true)
    @Assert(first.contains("MATERIALIZED 0 1"), true)
    @Assert(scrolled.contains("VERSION ${scrolledVersion}"), true)
}

@Test
func collectionIndexRangeNamesMalformedRequests(): Unit {
    let order = CollectionIndexTestOrder(ArrayList<String>(["r0"]))
    let facts = indexTestFacts("list", 1, 1, 0, 1, ArrayList<String>(), "", 2)
    let text = cjguiComposableUiCollectionIndexText(facts, indexTestRows(order))
    let total = cjguiUtf8Length(text)
    let negative = cjguiComposableUiCollectionIndexRange(text, 2, -1, 4)
    @Assert(negative.complete, false)
    @Assert(negative.pendingReason, "invalid_range")
    @Assert(negative.content, "")
    let reversed = cjguiComposableUiCollectionIndexRange(text, 2, 8, 4)
    @Assert(reversed.complete, false)
    @Assert(reversed.pendingReason, "invalid_range")
    // Past the end is a malformed request, not a silently clamped shorter read:
    // the caller asked for bytes that do not exist at this version.
    let past = cjguiComposableUiCollectionIndexRange(text, 2, total, total + 64)
    @Assert(past.complete, false)
    @Assert(past.pendingReason, "invalid_range")
    let beyond = cjguiComposableUiCollectionIndexRange(text, 2, total + 1, total + 2)
    @Assert(beyond.complete, false)
    @Assert(beyond.pendingReason, "invalid_range")
    let whole = cjguiComposableUiCollectionIndexRange(text, 2, 0, total)
    @Assert(whole.complete, true)
    @Assert(whole.content, text)
}