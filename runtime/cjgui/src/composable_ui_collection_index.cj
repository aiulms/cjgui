// Public bounded catalog projection for a collection surface.
//
// A consumer that already owns an ordered collection publishes ONE index text
// through an authorized, versioned range read. The encoding is deterministic
// and shared, so a model reads the same facts from any application: stable
// keys, understandable names, the association needed to act on a row, and the
// difference between the whole logical collection, the filtered projection and
// the interval currently materialized on screen.
//
// This module never resolves a resource id, never selects, never writes and
// never builds a UI row. The caller supplies its own order and its own names;
// reading the index therefore cannot move selection, draft, scroll or focus.
package cjgui

import std.collection.*

public let CJGUI_COMPOSABLE_UI_COLLECTION_INDEX_ENCODING = "CJGUI_COLLECTION_INDEX/1"

/// One catalog row. `association` is the caller's own acting identity for the
/// row (for example the form owner resource id); it is opaque text here and is
/// never interpreted as a selection command.
public class CjguiComposableUiCollectionIndexRow {
    public let key: String
    public let name: String
    public let association: String

    public init(key: String, name: String, association: String) {
        this.key = key
        this.name = name
        this.association = association
    }
}

/// The collection facts a reader needs before paging. `totalCount` is the whole
/// logical collection, `visibleCount` the current filtered projection, and
/// `[materializedStart, materializedEnd)` the rows a window currently renders.
/// `version` must be the catalog version issued by
/// CjguiComposableUiCollectionIndexProjection for this exact projection: it
/// covers every serialized fact (rows, names, order, materialized interval,
/// selection, focus), so one version names one immutable byte projection. It is
/// not the business owner/draft/applied revision and must never be used as an
/// invoke expected_version.
public class CjguiComposableUiCollectionIndexFacts {
    public let semanticId: String
    public let totalCount: Int64
    public let visibleCount: Int64
    public let materializedStart: Int64
    public let materializedEnd: Int64
    public let selectedKeys: ArrayList<String>
    public let focusedKey: String
    public let version: Int64

    public init(semanticId: String, totalCount: Int64, visibleCount: Int64,
        materializedStart: Int64, materializedEnd: Int64,
        selectedKeys: ArrayList<String>, focusedKey: String, version: Int64) {
        this.semanticId = semanticId
        this.totalCount = totalCount
        this.visibleCount = visibleCount
        this.materializedStart = materializedStart
        this.materializedEnd = materializedEnd
        this.selectedKeys = ArrayList<String>(selectedKeys)
        this.focusedKey = focusedKey
        this.version = version
    }
}

private let CJGUI_COLLECTION_INDEX_HEX = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F"]
// Printable ASCII minus '%'. Everything else, including every byte of a
// multi-byte name, is percent-escaped so the whole catalog is ASCII and any
// byte offset inside it is a legal range boundary.
private let CJGUI_COLLECTION_INDEX_LITERAL = " !\"#$&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"

/// Percent-escapes every byte that is not printable ASCII, so a name can never
/// break the line/field structure and a bounded byte range can never split a
/// character. Escaping is per byte and reversible in one pass.
public func cjguiComposableUiCollectionIndexEscape(value: String): String {
    let builder = StringBuilder()
    for (rune in value.runes()) {
        let text = rune.toString()
        if (CJGUI_COLLECTION_INDEX_LITERAL.contains(text)) {
            builder.append(text)
            continue
        }
        for (byte in text.toArray()) {
            let code = Int64(byte)
            builder.append("%")
            builder.append(CJGUI_COLLECTION_INDEX_HEX[code >> 4])
            builder.append(CJGUI_COLLECTION_INDEX_HEX[code & 0x0F])
        }
    }
    return builder.toString()
}

/// Builds the catalog rows from the caller's CURRENT order without touching a
/// single UI row. `nameOf` and `associationOf` answer from the same owner the
/// window renders; an empty key is skipped rather than published as an object.
public func cjguiComposableUiCollectionIndexRows(order: CjguiComposableUiCollectionOrder,
    nameOf: (String) -> String, associationOf: (String) -> String): ArrayList<CjguiComposableUiCollectionIndexRow> {
    let rows = ArrayList<CjguiComposableUiCollectionIndexRow>()
    var index: Int64 = 0
    while (index < order.count()) {
        let key = order.keyAt(index)
        if (key.size > 0) {
            rows.add(CjguiComposableUiCollectionIndexRow(key, nameOf(key), associationOf(key)))
        }
        index += 1
    }
    return rows
}

/// Deterministic index text. Absent SELECTED/FOCUS lines mean "none"; there is
/// no sentinel value that a real key could collide with. The text ends with END
/// so a reader can detect completion from bounded ranges alone.
public func cjguiComposableUiCollectionIndexText(facts: CjguiComposableUiCollectionIndexFacts,
    rows: ArrayList<CjguiComposableUiCollectionIndexRow>): String {
    let builder = StringBuilder()
    builder.append("${CJGUI_COMPOSABLE_UI_COLLECTION_INDEX_ENCODING}\n")
    builder.append("COLLECTION ${cjguiComposableUiCollectionIndexEscape(facts.semanticId)}\n")
    builder.append("TOTAL ${facts.totalCount}\n")
    builder.append("VISIBLE ${facts.visibleCount}\n")
    builder.append("MATERIALIZED ${facts.materializedStart} ${facts.materializedEnd}\n")
    for (key in facts.selectedKeys) {
        builder.append("SELECTED ${cjguiComposableUiCollectionIndexEscape(key)}\n")
    }
    if (facts.focusedKey.size > 0) {
        builder.append("FOCUS ${cjguiComposableUiCollectionIndexEscape(facts.focusedKey)}\n")
    }
    builder.append("VERSION ${facts.version}\n")
    builder.append("ROWS ${rows.size}\n")
    var index: Int64 = 0
    for (row in rows) {
        builder.append("ROW ${index}\t${cjguiComposableUiCollectionIndexEscape(row.key)}\t" +
            "${cjguiComposableUiCollectionIndexEscape(row.association)}\t" +
            "${cjguiComposableUiCollectionIndexEscape(row.name)}\n")
        index += 1
    }
    builder.append("END")
    return builder.toString()
}

/// Serves exactly the requested byte interval or names why it cannot. The
/// shared-operation transport only accepts a served interval equal to the
/// requested one, so this never shifts or shortens a range behind the caller:
/// reversed/out-of-bounds is `invalid_range`, a boundary inside a UTF-8 scalar
/// is `invalid_text_boundary` (the rule reader documents already use). An empty
/// interval and the interval at the end are normal empty results.
public func cjguiComposableUiCollectionIndexRange(text: String, version: Int64,
    startByte: Int64, endByte: Int64): CjguiRangeTextSlice {
    let bytes = text.toArray()
    let length = Int64(bytes.size)
    if (startByte < 0 || endByte < startByte || endByte > length) {
        return CjguiRangeTextSlice(startByte, startByte, "", version, length, false, "invalid_range")
    }
    if (!cjguiIsUtf8Boundary(bytes, startByte) || !cjguiIsUtf8Boundary(bytes, endByte)) {
        return CjguiRangeTextSlice(startByte, startByte, "", version, length, false, "invalid_text_boundary")
    }
    return CjguiRangeTextSlice(startByte, startByte,
        String.fromUtf8(bytes.slice(startByte, endByte - startByte)), version, length, true, "")
}

/// Tracks one immutable catalog projection per version for a single collection
/// surface. Whenever the rendered text would change — scrolling, filtering,
/// selection, content — a new catalog version is issued, so a continuation at
/// an older version can be refused by name instead of stitching two projections.
/// Pure reads only re-project the same authority; they never select, scroll or
/// write business state, and scrolling never bumps business revisions. The
/// tracker caches only the last probe of that authority, not a second copy of
/// business data. The catalog version is not an invoke expected_version.
public class CjguiComposableUiCollectionIndexProjection {
    private var lastProbe: String = ""
    private var revision: Int64 = 0
    private var started: Bool = false

    public init() {}

    /// `render(candidateVersion)` builds the deterministic catalog text with the
    /// candidate as its VERSION fact. Identical facts yield the same version and
    /// the same bytes; changed facts yield a strictly newer version.
    public func project(render: (Int64) -> String): String {
        let probe = render(0)
        if (!started || probe != lastProbe) {
            started = true
            lastProbe = probe
            revision += 1
        }
        return render(revision)
    }

    public func currentVersion(): Int64 {
        return revision
    }
}