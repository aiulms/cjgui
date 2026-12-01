package cjgui

import std.collection.*
import std.overflow.*

/// One logical fixed-row collection item. The framework treats `key` as the
/// item's durable UI identity; `resourceId` remains application-owned data
/// used by a row's ordinary action binding.
public class CjguiComposableUiVirtualListItem {
    public let key: String
    public let resourceId: Int64
    public let title: String
    public init(key: String, resourceId: Int64, title: String) {
        this.key = key
        this.resourceId = resourceId
        this.title = title
    }
    public static func missing(): CjguiComposableUiVirtualListItem {
        return CjguiComposableUiVirtualListItem("", -1, "")
    }
}

/// Range-addressable data and row construction for a fixed-row virtual list.
/// Implementors must return stable keys and node identities for live items;
/// this interface intentionally has no business fields or native handles.
public interface CjguiComposableUiVirtualListSource {
    func itemCount(): Int64
    func itemAt(index: Int64): CjguiComposableUiVirtualListItem
    func indexForKey(key: String): Int64
    func buildRow(item: CjguiComposableUiVirtualListItem, isSelected: Bool, isFocused: Bool): CjguiComposableUiNode
}

/// One logical row for the experimental variable-height collection API.
/// `layoutRevision` is owned by the source and must advance when this row's
/// ordinary subtree can measure differently. `estimatedHeight` is only the
/// bounded index's fallback until the row is revealed and measured; it is not
/// a native layout command or business-state field.
public class CjguiComposableUiVariableHeightListItem {
    public let key: String
    public let resourceId: Int64
    public let title: String
    public let layoutRevision: Int64
    public let estimatedHeight: Int64
    public init(key: String, resourceId: Int64, title: String, layoutRevision: Int64, estimatedHeight!: Int64 = 0) {
        this.key = key
        this.resourceId = resourceId
        this.title = title
        this.layoutRevision = if (layoutRevision >= 0) {
            layoutRevision
        } else {
            0
        }
        this.estimatedHeight = if (estimatedHeight > 0) {
            estimatedHeight
        } else {
            0
        }
    }
    public static func missing(): CjguiComposableUiVariableHeightListItem {
        return CjguiComposableUiVariableHeightListItem("", -1, "", 0)
    }
}

/// Experimental range source for rows whose final height is derived by the
/// regular Cangjie layout solver. The source owns key lookup, item revisions
/// and typography generation; the framework owns only a bounded derived
/// measurement cache. `measurementGeneration` changes when a shared layout
/// constraint such as font metrics changes, while a single content mutation
/// advances only that item's `layoutRevision`.
public interface CjguiComposableUiVariableHeightListSource {
    func itemCount(): Int64
    func itemAt(index: Int64): CjguiComposableUiVariableHeightListItem
    func indexForKey(key: String): Int64
    func measurementGeneration(): Int64
    func buildRow(item: CjguiComposableUiVariableHeightListItem, isSelected: Bool, isFocused: Bool): CjguiComposableUiNode
}

/// A sparse measured-height entry. It never retains a row subtree or source
/// content; at most the current materialization budget is retained and the
/// stable key is re-resolved once per layout pass.
private class CjguiComposableUiVariableHeightCacheEntry {
    let key: String
    var title: String
    var layoutRevision: Int64
    var resolvedHeight: Int64
    var measured: Bool
    var liveIndex: Int64
    init(key: String, title: String, layoutRevision: Int64, resolvedHeight: Int64, measured: Bool, liveIndex: Int64) {
        this.key = key
        this.title = title
        this.layoutRevision = layoutRevision
        this.resolvedHeight = if (resolvedHeight > 0) {
            resolvedHeight
        } else {
            1
        }
        this.measured = measured
        this.liveIndex = liveIndex
    }
}

/// Cangjie-owned view state for one virtual list. Selection, focus and anchor
/// are stable keys, never currently materialized row indexes. The application
/// remains responsible for applying a selected row to its domain truth.
public class CjguiComposableUiVirtualListState {
    private var scrollOffsetValue: Int64
    private var selectedKeyValue: String
    private var focusedKeyValue: String
    private var anchorKeyValue: String
    private var materializedStartValue: Int64
    private var materializedEndValue: Int64
    private var lastViewportHeight: Int64
    private var lastRowStride: Int64
    // The last solved range belongs to the same staged/accepted layout state.
    // -1 means no layout has established a range yet.
    private var lastMaximumScrollOffset: Int64 = -1
    private var anchorIntraRowOffsetValue: Int64
    // One framework capture lease, never an unbounded keep-alive cache.
    private var variableCaptureSerial: Int64 = 0
    private var variableCaptureToken: Int64 = 0
    private var variableCaptureKey: String = ""
    private var variableCaptureTitle: String = ""
    private var variableCaptureRevision: Int64 = -1
    private var variableCaptureGeneration: Int64 = -1
    private var hasPendingUserScroll: Bool
    private var lastDataIssueValue: String
    // Variable-height entries are a sparse, bounded correction index over a
    // uniform unseen-row estimate. They contain no component tree or domain
    // content, so a 10,000-row source never becomes a 10,000-row UI cache.
    private var variableHeightCache: ArrayList<CjguiComposableUiVariableHeightCacheEntry>
    private var variableMeasurementCandidateActive: Bool = false
    private var variableCandidateMeasurementKeys = ArrayList<String>()
    private var variableCandidateMeasurementIssue: String = ""
    private var variableMeasurementWidth: Int64
    private var variableMeasurementGeneration: Int64
    private var variableAnchorIndexValue: Int64
    private var variableMaterializedOriginValue: Int64
    private var variableEstimatedHeightValue: Int64
    private var variableRowGapValue: Int64
    private var sharedViewportIdentityValue: Int64 = -1
    private var sharedViewportRequestGenerationValue: Int64 = -1

    // Candidate-only derivative copy; never another domain or input owner.
    func preparedLayoutCopy(): CjguiComposableUiVirtualListState {
        let copy = CjguiComposableUiVirtualListState()
        copy.acceptPreparedLayout(this)
        return copy
    }
    func acceptPreparedLayout(source: CjguiComposableUiVirtualListState): Unit {
        this.scrollOffsetValue = source.scrollOffsetValue
        this.selectedKeyValue = source.selectedKeyValue
        this.focusedKeyValue = source.focusedKeyValue
        this.anchorKeyValue = source.anchorKeyValue
        this.materializedStartValue = source.materializedStartValue
        this.materializedEndValue = source.materializedEndValue
        this.lastViewportHeight = source.lastViewportHeight
        this.lastRowStride = source.lastRowStride
        this.lastMaximumScrollOffset = source.lastMaximumScrollOffset
        this.anchorIntraRowOffsetValue = source.anchorIntraRowOffsetValue
        this.variableCaptureSerial = source.variableCaptureSerial
        this.variableCaptureToken = source.variableCaptureToken
        this.variableCaptureKey = source.variableCaptureKey
        this.variableCaptureTitle = source.variableCaptureTitle
        this.variableCaptureRevision = source.variableCaptureRevision
        this.variableCaptureGeneration = source.variableCaptureGeneration
        this.hasPendingUserScroll = source.hasPendingUserScroll
        this.lastDataIssueValue = source.lastDataIssueValue
        this.variableHeightCache = ArrayList<CjguiComposableUiVariableHeightCacheEntry>()
        for (entry in source.variableHeightCache) {
            this.variableHeightCache.add(CjguiComposableUiVariableHeightCacheEntry(entry.key, entry.title,
                entry.layoutRevision, entry.resolvedHeight, entry.measured, entry.liveIndex))
        }
        this.variableMeasurementCandidateActive = source.variableMeasurementCandidateActive
        this.variableCandidateMeasurementKeys = ArrayList<String>(source.variableCandidateMeasurementKeys)
        this.variableCandidateMeasurementIssue = source.variableCandidateMeasurementIssue
        this.variableMeasurementWidth = source.variableMeasurementWidth
        this.variableMeasurementGeneration = source.variableMeasurementGeneration
        this.variableAnchorIndexValue = source.variableAnchorIndexValue
        this.variableMaterializedOriginValue = source.variableMaterializedOriginValue
        this.variableEstimatedHeightValue = source.variableEstimatedHeightValue
        this.variableRowGapValue = source.variableRowGapValue
        this.sharedViewportIdentityValue = source.sharedViewportIdentityValue
        this.sharedViewportRequestGenerationValue = source.sharedViewportRequestGenerationValue
    }
    func preparedLayoutBasisMatches(other: CjguiComposableUiVirtualListState): Bool {
        if (scrollOffsetValue != other.scrollOffsetValue) { return false }
        if (selectedKeyValue != other.selectedKeyValue) { return false }
        if (focusedKeyValue != other.focusedKeyValue) { return false }
        if (anchorKeyValue != other.anchorKeyValue) { return false }
        if (materializedStartValue != other.materializedStartValue) { return false }
        if (materializedEndValue != other.materializedEndValue) { return false }
        if (lastViewportHeight != other.lastViewportHeight) { return false }
        if (lastRowStride != other.lastRowStride) { return false }
        if (lastMaximumScrollOffset != other.lastMaximumScrollOffset) { return false }
        if (anchorIntraRowOffsetValue != other.anchorIntraRowOffsetValue) { return false }
        if (variableCaptureSerial != other.variableCaptureSerial) { return false }
        if (variableCaptureToken != other.variableCaptureToken) { return false }
        if (variableCaptureKey != other.variableCaptureKey) { return false }
        if (variableCaptureTitle != other.variableCaptureTitle) { return false }
        if (variableCaptureRevision != other.variableCaptureRevision) { return false }
        if (variableCaptureGeneration != other.variableCaptureGeneration) { return false }
        if (hasPendingUserScroll != other.hasPendingUserScroll) { return false }
        if (lastDataIssueValue != other.lastDataIssueValue) { return false }
        if (variableHeightCache.size != other.variableHeightCache.size) { return false }
        for (i in 0..variableHeightCache.size) {
            let a = variableHeightCache[i]; let b = other.variableHeightCache[i]
            if (a.key != b.key || a.title != b.title || a.layoutRevision != b.layoutRevision ||
                a.resolvedHeight != b.resolvedHeight || a.measured != b.measured || a.liveIndex != b.liveIndex) { return false }
        }
        if (variableMeasurementCandidateActive != other.variableMeasurementCandidateActive) { return false }
        if (variableCandidateMeasurementKeys.size != other.variableCandidateMeasurementKeys.size) { return false }
        for (i in 0..variableCandidateMeasurementKeys.size) {
            if (variableCandidateMeasurementKeys[i] != other.variableCandidateMeasurementKeys[i]) { return false }
        }
        if (variableCandidateMeasurementIssue != other.variableCandidateMeasurementIssue) { return false }
        if (variableMeasurementWidth != other.variableMeasurementWidth) { return false }
        if (variableMeasurementGeneration != other.variableMeasurementGeneration) { return false }
        if (variableAnchorIndexValue != other.variableAnchorIndexValue) { return false }
        if (variableMaterializedOriginValue != other.variableMaterializedOriginValue) { return false }
        if (variableEstimatedHeightValue != other.variableEstimatedHeightValue) { return false }
        if (variableRowGapValue != other.variableRowGapValue) { return false }
        if (sharedViewportIdentityValue != other.sharedViewportIdentityValue) { return false }
        if (sharedViewportRequestGenerationValue != other.sharedViewportRequestGenerationValue) { return false }
        return true
    }
    func preparedLayoutCacheKeys(): ArrayList<String> {
        let keys = ArrayList<String>()
        for (entry in variableHeightCache) { keys.add(entry.key) }
        return keys
    }
    func adoptPreparedViewport(identity: Int64, generation: Int64, offset: Int64): Unit {
        if (identity == sharedViewportIdentityValue && generation == sharedViewportRequestGenerationValue) { return }
        sharedViewportIdentityValue = identity; sharedViewportRequestGenerationValue = generation
        scrollOffsetValue = offset; hasPendingUserScroll = true
    }

    public init() {
        this.scrollOffsetValue = 0
        this.selectedKeyValue = ""
        this.focusedKeyValue = ""
        this.anchorKeyValue = ""
        this.materializedStartValue = 0
        this.materializedEndValue = 0
        this.lastViewportHeight = 0
        this.lastRowStride = 1
        this.anchorIntraRowOffsetValue = 0
        this.hasPendingUserScroll = false
        this.lastDataIssueValue = ""
        this.variableHeightCache = ArrayList<CjguiComposableUiVariableHeightCacheEntry>()
        this.variableMeasurementWidth = -1
        this.variableMeasurementGeneration = -1
        this.variableAnchorIndexValue = 0
        this.variableMaterializedOriginValue = 0
        this.variableEstimatedHeightValue = 1
        this.variableRowGapValue = 0
    }

    // A collection derives its materialized rows from the same window viewport
    // that owns wheel, reveal and edge activity. Consume only a new request or
    // a different viewport identity; an unchanged request keeps the collection's
    // stable-key adjustment when row geometry/content changes.
    func adoptSharedViewportRequest(viewport: CjguiComposableUiScrollViewport): Unit {
        let identity = viewport.viewStateIdentity()
        let generation = viewport.requestGeneration()
        if (identity == sharedViewportIdentityValue && generation == sharedViewportRequestGenerationValue) {
            return
        }
        sharedViewportIdentityValue = identity
        sharedViewportRequestGenerationValue = generation
        scrollOffsetValue = viewport.offset()
        hasPendingUserScroll = true
    }

    // A successful key reveal owns the viewport request it just issued. Keep
    // its semantic anchor even if the previous accepted extent clamped that
    // request; a later wheel/request generation still follows the user path.
    func completeRevealViewportRequest(viewport: CjguiComposableUiScrollViewport): Unit {
        sharedViewportIdentityValue = viewport.viewStateIdentity()
        sharedViewportRequestGenerationValue = viewport.requestGeneration()
    }

    public func scrollOffset(): Int64 {
        return scrollOffsetValue
    }
    // Compare actual movement using the last solved range, without committing
    // the candidate or turning an out-of-range request into accepted geometry.
    func boundedWheelOffset(): Int64 {
        if (lastMaximumScrollOffset < 0) { return scrollOffsetValue }
        let nonnegative = maxValue(0, scrollOffsetValue)
        return if (nonnegative > lastMaximumScrollOffset) { lastMaximumScrollOffset } else { nonnegative }
    }
    public func selectedKey(): String {
        return selectedKeyValue
    }
    public func focusedKey(): String {
        return focusedKeyValue
    }
    public func anchorKey(): String {
        return anchorKeyValue
    }
    public func materializedStart(): Int64 {
        return materializedStartValue
    }
    /// Exclusive end index of the current component range.
    public func materializedEnd(): Int64 {
        return materializedEndValue
    }
    /// Logical y coordinate of the first materialized variable row. Fixed
    /// lists continue to derive the same value from their constant stride.
    func variableMaterializedOrigin(): Int64 {
        return variableMaterializedOriginValue
    }
    /// Empty means every materialized identity was usable.  Invalid source
    /// rows reserve their fixed stride rather than being rebound to a sibling.
    public func lastDataIssue(): String {
        return lastDataIssueValue
    }
    public func setSelectedKey(key: String) {
        selectedKeyValue = key
    }
    public func setFocusedKey(key: String) {
        focusedKeyValue = key
    }

    /// A user scroll changes only local viewport state. It does not claim a
    /// content/domain version and is clamped on the next layout against the
    /// then-current logical collection size.
    public func scrollByViewport(direction: String) {
        let delta = if (lastViewportHeight > 0) {
            lastViewportHeight
        } else {
            lastRowStride
        }
        if (direction == "next") {
            scrollOffsetValue = scrollOffsetValue.saturatingAdd(delta)
        } else if (direction == "previous") {
            scrollOffsetValue = if (scrollOffsetValue > delta) {
                scrollOffsetValue - delta
            } else {
                0
            }
        }
        hasPendingUserScroll = true
    }

    public func scrollToIndex(index: Int64) {
        if (index <= 0) {
            scrollOffsetValue = 0
            hasPendingUserScroll = true
            return
        }
        scrollOffsetValue = index.saturatingMul(if (lastRowStride > 0) {
            lastRowStride
        } else {
            1
        })
        hasPendingUserScroll = true
    }

    // A rejected reveal must not retire the window's unrelated prepared
    // candidate. Resolve against the current live source before cancellation.
    func hasRevealKey(source: CjguiComposableUiVirtualListSource, key: String): Bool {
        return liveIndexForKey(source, normalizedCount(source.itemCount()), key) >= 0
    }
    func hasRevealKey(source: CjguiComposableUiVariableHeightListSource, key: String): Bool {
        return liveVariableIndexForKey(source, normalizedCount(source.itemCount()), key) >= 0
    }

    public func revealKey(source: CjguiComposableUiVirtualListSource, key: String): Bool {
        let index = liveIndexForKey(source, normalizedCount(source.itemCount()), key)
        if (index < 0) {
            return false
        }
        anchorKeyValue = key
        scrollToIndex(index)
        hasPendingUserScroll = false
        anchorIntraRowOffsetValue = 0
        return true
    }

    /// Resolve one collection navigation command without relying on a row's
    /// transient materialized index. The caller turns the returned item into
    /// its ordinary select/action operation.
    public func moveFocus(source: CjguiComposableUiVirtualListSource, command: String): CjguiComposableUiVirtualListItem {
        let count = normalizedCount(source.itemCount())
        if (count == 0) {
            focusedKeyValue = ""
            anchorKeyValue = ""
            return CjguiComposableUiVirtualListItem.missing()
        }
        var current = source.indexForKey(focusedKeyValue)
        if (current < 0 || current >= count) {
            current = source.indexForKey(selectedKeyValue)
        }
        if (current < 0 || current >= count) {
            current = 0
        }
        let page = if (lastViewportHeight > 0 && lastRowStride > 0) {
            maxValue(1, (lastViewportHeight + lastRowStride - 1) / lastRowStride)
        } else {
            1
        }
        if (command == "up") {
            current = if (current > 0) {
                current - 1
            } else {
                0
            }
        } else if (command == "down") {
            current = if (current + 1 < count) {
                current + 1
            } else {
                count - 1
            }
        } else if (command == "page_up") {
            current = if (current > page) {
                current - page
            } else {
                0
            }
        } else if (command == "page_down") {
            current = if (current.saturatingAdd(page) < count) {
                current + page
            } else {
                count - 1
            }
        } else if (command == "home") {
            current = 0
        } else if (command == "end") {
            current = count - 1
        }
        let item = source.itemAt(current)
        if (item.key.size == 0) {
            return CjguiComposableUiVirtualListItem.missing()
        }
        focusedKeyValue = item.key
        anchorKeyValue = item.key
        scrollToIndex(current)
        hasPendingUserScroll = false
        anchorIntraRowOffsetValue = 0
        return item
    }

    /// Called by the layout owner with actual viewport geometry. It clamps a
    /// large offset safely, calculates the logical total height, and records
    /// only the inclusive visible range plus a small caller-chosen buffer.
    func updateMaterializedRange(source: CjguiComposableUiVirtualListSource, rowHeight: Int64, rowGap: Int64,
        viewportHeight: Int64, overscan: Int64): Int64 {
        let count = normalizedCount(source.itemCount())
        let height = if (rowHeight > 0) {
            rowHeight
        } else {
            1
        }
        let gap = if (rowGap > 0) {
            rowGap
        } else {
            0
        }
        let stride = height.saturatingAdd(gap)
        let viewport = if (viewportHeight > 0) {
            viewportHeight
        } else {
            1
        }
        let buffer = if (overscan > 0) {
            overscan
        } else {
            0
        }
        let totalHeight = if (count == 0) {
            0
        } else {
            height.saturatingMul(count).saturatingAdd(gap.saturatingMul(count - 1))
        }
        let maximumOffset = if (totalHeight > viewport) {
            totalHeight - viewport
        } else {
            0
        }
        lastMaximumScrollOffset = maximumOffset
        if (scrollOffsetValue > maximumOffset) {
            scrollOffsetValue = maximumOffset
        }
        if (scrollOffsetValue < 0) {
            scrollOffsetValue = 0
        }
        lastDataIssueValue = ""
        // A scroll gesture deliberately chooses a new anchor on this pass.
        // Otherwise preserve the existing stable key across insertion,
        // deletion-before, reordering and filtering without translating it
        // through the old materialized index.
        if (!hasPendingUserScroll && anchorKeyValue.size > 0) {
            let anchorIndex = liveIndexForKey(source, count, anchorKeyValue)
            if (anchorIndex >= 0) {
                scrollOffsetValue = anchorIndex.saturatingMul(stride).saturatingAdd(anchorIntraRowOffsetValue)
            } else {
                anchorKeyValue = ""
                anchorIntraRowOffsetValue = 0
                lastDataIssueValue = "anchor_missing"
            }
        }
        // Selection and focus are independent stable identities. A refresh
        // may remove either while preserving the viewport anchor, so never
        // carry it to whatever row inherited the prior materialized index.
        if (selectedKeyValue.size > 0 && liveIndexForKey(source, count, selectedKeyValue) < 0) {
            selectedKeyValue = ""
            noteDataIssue("selected_missing")
        }
        if (focusedKeyValue.size > 0 && liveIndexForKey(source, count, focusedKeyValue) < 0) {
            focusedKeyValue = ""
            noteDataIssue("focused_missing")
        }
        if (scrollOffsetValue > maximumOffset) {
            scrollOffsetValue = maximumOffset
        }
        if (scrollOffsetValue < 0) {
            scrollOffsetValue = 0
        }
        lastViewportHeight = viewport
        lastRowStride = if (stride > 0) {
            stride
        } else {
            1
        }
        if (count == 0) {
            materializedStartValue = 0
            materializedEndValue = 0
            return totalHeight
        }
        let firstVisible = if (stride > 0) {
            scrollOffsetValue / stride
        } else {
            0
        }
        let firstItem = source.itemAt(firstVisible)
        if (hasPendingUserScroll || anchorKeyValue.size == 0) {
            if (firstItem.key.size > 0 && source.indexForKey(firstItem.key) == firstVisible) {
                anchorKeyValue = firstItem.key
                anchorIntraRowOffsetValue = scrollOffsetValue % stride
            } else {
                anchorKeyValue = ""
                anchorIntraRowOffsetValue = 0
                // An empty item is directly identifiable here. A non-empty
                // key with a contradictory reverse lookup may instead be a
                // duplicate, which materialization diagnoses precisely.
                if (firstItem.key.size == 0 && lastDataIssueValue.size == 0) {
                    lastDataIssueValue = "missing_key"
                }
            }
        } else {
            anchorIntraRowOffsetValue = scrollOffsetValue % stride
        }
        hasPendingUserScroll = false
        let visibleRows = maxValue(1, (viewport.saturatingAdd(stride - 1)) / stride)
        materializedStartValue = if (firstVisible > buffer) {
            firstVisible - buffer
        } else {
            0
        }
        // `overscan` is the total bounded allowance: earlier rows consume it
        // first around a scrolled anchor, with the remainder extending after
        // the visible range. This retains the historical seven-row first
        // viewport for a five-row list with an allowance of two.
        let requestedRows = visibleRows.saturatingAdd(buffer)
        let boundedRows = if (requestedRows < CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS) {
            requestedRows
        } else {
            CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS
        }
        let afterVisible = materializedStartValue.saturatingAdd(boundedRows)
        materializedEndValue = if (afterVisible < count) {
            afterVisible
        } else {
            count
        }
        return totalHeight
    }

    /// Variable-height reveal follows the same stable-key contract as the
    /// fixed-row overload, but resolves the key through the sparse cumulative
    /// index rather than multiplying a fixed stride.
    public func revealKey(source: CjguiComposableUiVariableHeightListSource, key: String): Bool {
        let count = normalizedCount(source.itemCount())
        let index = liveVariableIndexForKey(source, count, key)
        if (index < 0) {
            return false
        }
        anchorKeyValue = key
        variableAnchorIndexValue = index
        anchorIntraRowOffsetValue = 0
        scrollOffsetValue = variableOffsetForIndex(count, index, variableEstimatedHeightValue, variableRowGapValue)
        hasPendingUserScroll = false
        return true
    }

    /// Keyboard navigation retains source-owned identity. Page commands use
    /// the last actual/estimated geometry rather than a fixed row count.
    public func moveFocus(source: CjguiComposableUiVariableHeightListSource, command: String): CjguiComposableUiVariableHeightListItem {
        let count = normalizedCount(source.itemCount())
        if (count == 0) {
            focusedKeyValue = ""
            anchorKeyValue = ""
            return CjguiComposableUiVariableHeightListItem.missing()
        }
        var current = liveVariableIndexForKey(source, count, focusedKeyValue)
        if (current < 0) {
            current = liveVariableIndexForKey(source, count, selectedKeyValue)
        }
        if (current < 0) {
            current = 0
        }
        if (command == "up") {
            current = if (current > 0) {
                current - 1
            } else {
                0
            }
        } else if (command == "down") {
            current = if (current + 1 < count) {
                current + 1
            } else {
                count - 1
            }
        } else if (command == "page_up") {
            let target = if (scrollOffsetValue > lastViewportHeight) {
                scrollOffsetValue - lastViewportHeight
            } else {
                0
            }
            current = variableIndexForOffset(count, target, variableEstimatedHeightValue, variableRowGapValue)
        } else if (command == "page_down") {
            current = variableIndexForOffset(count, scrollOffsetValue.saturatingAdd(lastViewportHeight),
                variableEstimatedHeightValue, variableRowGapValue)
        } else if (command == "home") {
            current = 0
        } else if (command == "end") {
            current = count - 1
        }
        let item = source.itemAt(current)
        if (item.key.size == 0 || source.indexForKey(item.key) != current) {
            return CjguiComposableUiVariableHeightListItem.missing()
        }
        focusedKeyValue = item.key
        anchorKeyValue = item.key
        variableAnchorIndexValue = current
        anchorIntraRowOffsetValue = 0
        scrollOffsetValue = variableOffsetForIndex(count, current, variableEstimatedHeightValue, variableRowGapValue)
        hasPendingUserScroll = false
        return item
    }

    /// Width and shared typography generation are real measurement inputs.
    /// A change clears only this derived sparse cache; item-specific changes
    /// below retain all unaffected entries and are refreshed lazily.
    func prepareVariableMeasurementContext(source: CjguiComposableUiVariableHeightListSource, width: Int64): Unit {
        let safeWidth = if (width > 0) {
            width
        } else {
            1
        }
        let generation = source.measurementGeneration()
        if (safeWidth != variableMeasurementWidth || generation != variableMeasurementGeneration) {
            variableHeightCache = ArrayList<CjguiComposableUiVariableHeightCacheEntry>()
            variableMeasurementWidth = safeWidth
            variableMeasurementGeneration = generation
            return
        }
        var index: Int64 = 0
        while (index < variableHeightCache.size) {
            let entry = variableHeightCache[index]
            let live = source.indexForKey(entry.key)
            if (live < 0 || live >= normalizedCount(source.itemCount())) {
                entry.liveIndex = -1
            } else {
                let item = source.itemAt(live)
                if (item.key != entry.key) {
                    entry.liveIndex = -1
                } else {
                    entry.liveIndex = live
                    if (item.layoutRevision != entry.layoutRevision || item.title != entry.title) {
                        entry.title = item.title
                        entry.layoutRevision = item.layoutRevision
                        entry.resolvedHeight = variableEstimateForItem(item, variableEstimatedHeightValue)
                        entry.measured = false
                    }
                }
            }
            index += 1
        }
    }

    /// Resolve logical total height and the one bounded materialized range.
    /// The offset locator uses a binary search over the uniform estimate plus
    /// at most 128 sparse corrections; it never asks for every source item.
    func updateVariableMaterializedRange(source: CjguiComposableUiVariableHeightListSource, estimatedHeight: Int64,
        rowGap: Int64, viewportHeight: Int64, overscan: Int64): Int64 {
        let count = normalizedCount(source.itemCount())
        let estimate = if (estimatedHeight > 0) {
            estimatedHeight
        } else {
            1
        }
        let gap = if (rowGap > 0) {
            rowGap
        } else {
            0
        }
        let viewport = if (viewportHeight > 0) {
            viewportHeight
        } else {
            1
        }
        let buffer = if (overscan > 0) {
            overscan
        } else {
            0
        }
        variableEstimatedHeightValue = estimate
        variableRowGapValue = gap
        lastDataIssueValue = ""
        let totalHeight = variableTotalHeight(count, estimate, gap)
        let maximumOffset = if (totalHeight > viewport) {
            totalHeight - viewport
        } else {
            0
        }
        lastMaximumScrollOffset = maximumOffset
        if (!hasPendingUserScroll && anchorKeyValue.size > 0) {
            let anchorIndex = liveVariableIndexForKey(source, count, anchorKeyValue)
            if (anchorIndex >= 0) {
                variableAnchorIndexValue = anchorIndex
                // The offset locator assigns the trailing gap to this row.
                // Preserve that same stride on the next layout; comparing only
                // its painted height resets accepted offsets inside the gap.
                let rowStride = variableHeightAtIndex(anchorIndex, estimate).saturatingAdd(gap)
                let intra = if (anchorIntraRowOffsetValue < rowStride) {
                    anchorIntraRowOffsetValue
                } else {
                    0
                }
                anchorIntraRowOffsetValue = intra
                scrollOffsetValue = variableOffsetForIndex(count, anchorIndex, estimate, gap).saturatingAdd(intra)
            } else {
                // Deletion selects the successor at the previous logical
                // position; when the tail was deleted it selects its prior
                // neighbour. The fallback remains a viewport identity only,
                // never a replacement selection/focus decision.
                let fallback = if (count > 0) {
                    if (variableAnchorIndexValue < count) {
                        variableAnchorIndexValue
                    } else {
                        count - 1
                    }
                } else {
                    -1
                }
                let candidate = if (fallback >= 0) {
                    source.itemAt(fallback)
                } else {
                    CjguiComposableUiVariableHeightListItem.missing()
                }
                if (candidate.key.size > 0 && source.indexForKey(candidate.key) == fallback) {
                    anchorKeyValue = candidate.key
                    variableAnchorIndexValue = fallback
                    anchorIntraRowOffsetValue = 0
                    scrollOffsetValue = variableOffsetForIndex(count, fallback, estimate, gap)
                    lastDataIssueValue = "anchor_deleted_next"
                } else {
                    anchorKeyValue = ""
                    anchorIntraRowOffsetValue = 0
                    variableAnchorIndexValue = 0
                    lastDataIssueValue = "anchor_missing"
                }
            }
        }
        if (selectedKeyValue.size > 0 && liveVariableIndexForKey(source, count, selectedKeyValue) < 0) {
            selectedKeyValue = ""
            noteDataIssue("selected_missing")
        }
        if (focusedKeyValue.size > 0 && liveVariableIndexForKey(source, count, focusedKeyValue) < 0) {
            focusedKeyValue = ""
            noteDataIssue("focused_missing")
        }
        if (scrollOffsetValue > maximumOffset) {
            scrollOffsetValue = maximumOffset
        }
        if (scrollOffsetValue < 0) {
            scrollOffsetValue = 0
        }
        lastViewportHeight = viewport
        lastRowStride = estimate.saturatingAdd(gap)
        if (count == 0) {
            materializedStartValue = 0
            materializedEndValue = 0
            variableMaterializedOriginValue = 0
            return totalHeight
        }
        let firstVisible = variableIndexForOffset(count, scrollOffsetValue, estimate, gap)
        let firstItem = source.itemAt(firstVisible)
        if (hasPendingUserScroll || anchorKeyValue.size == 0) {
            if (firstItem.key.size > 0 && source.indexForKey(firstItem.key) == firstVisible) {
                anchorKeyValue = firstItem.key
                variableAnchorIndexValue = firstVisible
                let firstOffset = variableOffsetForIndex(count, firstVisible, estimate, gap)
                anchorIntraRowOffsetValue = if (scrollOffsetValue > firstOffset) {
                    scrollOffsetValue - firstOffset
                } else {
                    0
                }
            } else {
                anchorKeyValue = ""
                anchorIntraRowOffsetValue = 0
                if (firstItem.key.size == 0 && lastDataIssueValue.size == 0) {
                    lastDataIssueValue = "missing_key"
                }
            }
        }
        hasPendingUserScroll = false
        // Reserve the visible interval before accepting any overscan. A large
        // caller request must never let a prefix buffer consume the row cap
        // or be appended after the cap was already enforced.
        var visibleEnd = firstVisible
        let visibleEndOffset = scrollOffsetValue.saturatingAdd(viewport)
        while (visibleEnd < count && visibleEnd - firstVisible < CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS &&
                variableOffsetForIndex(count, visibleEnd, estimate, gap) < visibleEndOffset) {
            visibleEnd += 1
        }
        if (visibleEnd <= firstVisible) {
            visibleEnd = firstVisible + 1
        }
        let visibleRows = visibleEnd - firstVisible
        let remainingBudget = if (CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS > visibleRows) {
            CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS - visibleRows
        } else {
            0
        }
        // The variable path deliberately keeps the bounded buffer after the
        // visible interval. Before-viewport estimates may collapse after
        // measurement; reserving them would force a second, different range
        // in the same pass and defeat row reuse. Fixed-height lists preserve
        // their historical symmetric buffer independently.
        let afterBuffer = if (buffer < remainingBudget) {
            buffer
        } else {
            remainingBudget
        }
        materializedStartValue = firstVisible
        let endWithBuffer = visibleEnd.saturatingAdd(afterBuffer)
        materializedEndValue = if (endWithBuffer < count) {
            endWithBuffer
        } else {
            count
        }
        variableMaterializedOriginValue = variableOffsetForIndex(count, materializedStartValue, estimate, gap)
        return totalHeight
    }

    /// The variable materializer may add one ordinary row at a time when a
    /// tall estimate turns out to be short. This is a fixed projection
    /// budget, not another source traversal or an unbounded layout loop.
    func extendVariableMaterializedEnd(count: Int64): Bool {
        let safeCount = normalizedCount(count)
        if (materializedEndValue < materializedStartValue) {
            materializedEndValue = materializedStartValue
        }
        if (materializedEndValue >= safeCount || materializedEndValue - materializedStartValue >=
            CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS) {
            return false
        }
        materializedEndValue += 1
        return true
    }

    // Candidate pins are identities only, within the existing 128-entry
    // measurement cache. A newly measured overscan/capture row cannot evict
    // a row whose actual height this candidate will use for geometry.
    func beginVariableMeasurementCandidate(): Unit {
        variableCandidateMeasurementKeys = ArrayList<String>()
        variableCandidateMeasurementIssue = ""
        variableMeasurementCandidateActive = true
    }
    func endVariableMeasurementCandidate(): Unit {
        variableCandidateMeasurementKeys = ArrayList<String>()
        variableMeasurementCandidateActive = false
    }
    func variableMeasurementCandidateIssue(): String { return variableCandidateMeasurementIssue }
    private func isVariableCandidateMeasurementKey(key: String): Bool {
        for (candidate in variableCandidateMeasurementKeys) {
            if (candidate == key) { return true }
        }
        return false
    }
    private func variableMeasurementEvictionIndex(): Int64 {
        var index: Int64 = 0
        while (index < variableHeightCache.size) {
            if (!variableMeasurementCandidateActive ||
                !isVariableCandidateMeasurementKey(variableHeightCache[index].key)) { return index }
            index += 1
        }
        return -1
    }
    // Narrow the pins to the exact final ordinary rows before adding capture.
    // Validate their frozen item and actual height before solving positions,
    // source anchor and extents from the same remaining correction set.
    func retainVariableCandidateMeasurements(rows: ArrayList<CjguiComposableUiNode>,
        source: CjguiComposableUiVariableHeightListSource): String {
        if (variableCandidateMeasurementIssue.size > 0) { return variableCandidateMeasurementIssue }
        if (rows.size > CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS) {
            return "variable_candidate_measurement_budget"
        }
        if (source.measurementGeneration() != variableMeasurementGeneration) {
            return "variable_candidate_measurement_generation"
        }
        let keys = ArrayList<String>()
        for (row in rows) {
            let key = row.variableRowKey()
            if (key.size == 0) { continue }
            for (prior in keys) {
                if (prior == key) { return "variable_candidate_measurement_duplicate" }
            }
            let index = source.indexForKey(key)
            if (index < 0 || index >= normalizedCount(source.itemCount())) {
                return "variable_candidate_measurement_source"
            }
            let item = source.itemAt(index)
            let cacheIndex = variableCacheIndexForKey(key)
            if (item.key != key || item.title != row.variableRowTitle() ||
                item.layoutRevision != row.variableRowRevision() || cacheIndex < 0) {
                return "variable_candidate_measurement_identity"
            }
            let entry = variableHeightCache[cacheIndex]
            if (!entry.measured || entry.liveIndex != index || entry.title != item.title ||
                entry.layoutRevision != item.layoutRevision || entry.resolvedHeight != row.layoutHeightOverride()) {
                return "variable_candidate_measurement_geometry"
            }
            keys.add(key)
        }
        variableCandidateMeasurementKeys = keys
        return ""
    }

    /// The materializer calls this only after building an ordinary visible
    /// subtree and asking the existing text/layout measurer for its height.
    func recordVariableMeasurement(item: CjguiComposableUiVariableHeightListItem, height: Int64, index: Int64): Unit {
        if (item.key.size == 0) {
            return
        }
        let resolved = if (height > 0) {
            height
        } else {
            variableEstimateForItem(item, variableEstimatedHeightValue)
        }
        if (variableMeasurementCandidateActive && !isVariableCandidateMeasurementKey(item.key)) {
            if (variableCandidateMeasurementKeys.size >= CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS) {
                variableCandidateMeasurementIssue = "variable_candidate_measurement_budget"
                return
            }
            variableCandidateMeasurementKeys.add(item.key)
        }
        let cacheIndex = variableCacheIndexForKey(item.key)
        let evictionIndex = if (cacheIndex < 0 && variableHeightCache.size >= 128) {
            variableMeasurementEvictionIndex()
        } else { -1 }
        if (cacheIndex < 0 && variableHeightCache.size >= 128 && evictionIndex < 0) {
            variableCandidateMeasurementIssue = "variable_candidate_measurement_budget"
            return
        }
        if (cacheIndex >= 0) {
            let entry = variableHeightCache[cacheIndex]
            entry.title = item.title
            entry.layoutRevision = item.layoutRevision
            entry.resolvedHeight = resolved
            entry.measured = true
            entry.liveIndex = index
            return
        }
        if (variableHeightCache.size >= 128) {
            let _ = variableHeightCache.remove(at: evictionIndex)
        }
        variableHeightCache.add(
            CjguiComposableUiVariableHeightCacheEntry(
                item.key,
                item.title,
                item.layoutRevision,
                resolved,
                true,
                index
            )
        )
    }

    func retainVariableCapture(key: String, title: String, revision: Int64, generation: Int64): Int64 {
        if (key.size == 0 || variableCaptureToken != 0 || variableCaptureSerial == Int64.Max) { return 0 }
        variableCaptureSerial += 1
        variableCaptureToken = variableCaptureSerial
        variableCaptureKey = key; variableCaptureTitle = title
        variableCaptureRevision = revision; variableCaptureGeneration = generation
        return variableCaptureToken
    }
    func releaseVariableCapture(token: Int64): Bool {
        if (token <= 0 || token != variableCaptureToken) { return false }
        variableCaptureToken = 0; variableCaptureKey = ""; variableCaptureTitle = ""
        variableCaptureRevision = -1; variableCaptureGeneration = -1
        return true
    }
    func retainedVariableCaptureIndex(source: CjguiComposableUiVariableHeightListSource): Int64 {
        if (variableCaptureToken <= 0 || source.measurementGeneration() != variableCaptureGeneration) { return -1 }
        let index = source.indexForKey(variableCaptureKey)
        if (index < 0 || index >= normalizedCount(source.itemCount())) { return -1 }
        let item = source.itemAt(index)
        return if (item.key == variableCaptureKey && item.title == variableCaptureTitle &&
            item.layoutRevision == variableCaptureRevision) { index } else { -1 }
    }
    func variableRowOffset(index: Int64, count: Int64): Int64 {
        return variableOffsetForIndex(count, index, variableEstimatedHeightValue, variableRowGapValue)
    }

    private func variableTotalHeight(count: Int64, estimate: Int64, gap: Int64): Int64 {
        if (count <= 0) {
            return 0
        }
        var total = estimate.saturatingMul(count).saturatingAdd(gap.saturatingMul(count - 1))
        for (entry in variableHeightCache) {
            if (entry.liveIndex >= 0 && entry.liveIndex < count) {
                total = total.saturatingAdd(entry.resolvedHeight - estimate)
            }
        }
        return if (total > 0) {
            total
        } else {
            0
        }
    }

    private func variableOffsetForIndex(count: Int64, requestedIndex: Int64, estimate: Int64, gap: Int64): Int64 {
        let index = if (requestedIndex < 0) {
            0
        } else if (requestedIndex > count) {
            count
        } else {
            requestedIndex
        }
        var offset = index.saturatingMul(estimate.saturatingAdd(gap))
        for (entry in variableHeightCache) {
            if (entry.liveIndex >= 0 && entry.liveIndex < index) {
                offset = offset.saturatingAdd(entry.resolvedHeight - estimate)
            }
        }
        return if (offset > 0) {
            offset
        } else {
            0
        }
    }

    private func variableIndexForOffset(count: Int64, requestedOffset: Int64, estimate: Int64, gap: Int64): Int64 {
        if (count <= 1 || requestedOffset <= 0) {
            return 0
        }
        var low: Int64 = 0;
        var high = count
        while (low + 1 < high) {
            let middle = low + (high - low) / 2
            if (variableOffsetForIndex(count, middle, estimate, gap) <= requestedOffset) {
                low = middle
            } else {
                high = middle
            }
        }
        return low
    }

    private func variableHeightAtIndex(index: Int64, estimate: Int64): Int64 {
        for (entry in variableHeightCache) {
            if (entry.liveIndex == index) {
                return entry.resolvedHeight
            }
        }
        return estimate
    }

    private func variableEstimateForItem(item: CjguiComposableUiVariableHeightListItem, fallback: Int64): Int64 {
        return if (item.estimatedHeight > 0) {
            item.estimatedHeight
        } else {
            if (fallback > 0) {
                fallback
            } else {
                1
            }
        }
    }

    private func variableCacheIndexForKey(key: String): Int64 {
        var index: Int64 = 0
        while (index < variableHeightCache.size) {
            if (variableHeightCache[index].key == key) {
                return index
            }
            index += 1
        }
        return -1
    }

    private func liveVariableIndexForKey(source: CjguiComposableUiVariableHeightListSource, count: Int64, key: String): Int64 {
        let index = source.indexForKey(key)
        if (index < 0 || index >= count) {
            return -1
        }
        return if (source.itemAt(index).key == key) {
            index
        } else {
            -1
        }
    }

    private func normalizedCount(value: Int64): Int64 {
        return if (value > 0) {
            value
        } else {
            0
        }
    }
    private func liveIndexForKey(source: CjguiComposableUiVirtualListSource, count: Int64, key: String): Int64 {
        let index = source.indexForKey(key)
        if (index < 0 || index >= count) {
            return -1
        }
        return if (source.itemAt(index).key == key) {
            index
        } else {
            -1
        }
    }
    private func maxValue(left: Int64, right: Int64): Int64 {
        return if (left > right) {
            left
        } else {
            right
        }
    }
    func noteDataIssue(issue: String): Unit {
        if (lastDataIssueValue.size == 0) {
            lastDataIssueValue = issue
        }
    }
}
