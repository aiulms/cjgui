package cjgui

import std.collection.*

/// A measurement result is deliberately scalar and platform-neutral.  The
/// normal macOS window injects an AppKit implementation; tests and headless
/// component construction use the rune-aware fallback below.
public class CjguiComposableUiTextMeasurement {
    public let width: Int64
    public let height: Int64
    public let lineHeight: Int64
    public let baseline: Int64
    public init(width: Int64, height: Int64, lineHeight: Int64, baseline: Int64) {
        this.width = if (width < 0) {
            0
        } else {
            width
        }
        this.height = if (height < 0) {
            0
        } else {
            height
        }
        this.lineHeight = if (lineHeight < 1) {
            1
        } else {
            lineHeight
        }
        this.baseline = if (baseline < 0) {
            0
        } else {
            baseline
        }
    }
}

public interface CjguiComposableUiTextMeasurer {
    func measure(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64): CjguiComposableUiTextMeasurement
}

/// Preview opt-in for the content height of a multiline input at its resolved
/// content width. The four-metric text query retains its existing semantics.
/// `None` means this query failed; callers may calculate a temporary fallback,
/// but a production measurer must reject the candidate through its status.
public interface CjguiComposableUiMultilineNaturalHeightMeasurer {
    func multilineNaturalContentHeight(value: String, style: CjguiComposableUiStyle, contentWidth: Int64): ?Int64
}

/// An opt-in invalidation contract for a cross-pass layout cache. A text
/// measurer that cannot provide a stable value for its actual font/platform
/// environment remains fully usable, but its regions stay canonical across
/// passes. Implementors must advance this key when any measurement result can
/// change independently of the Cangjie component tree.
public interface CjguiComposableUiLayoutMeasurementEnvironment {
    func layoutMeasurementEnvironmentKey(): String
}

/// A deterministic fallback for non-AppKit execution.  It counts Unicode
/// runes (not UTF-8 bytes), joins combining marks with their base glyph, and
/// intentionally treats wide CJK ranges as two text units. Production layout
/// never relies on this estimate once a renderer session exists.
public class CjguiComposableUiFallbackTextMeasurer <: CjguiComposableUiTextMeasurer & CjguiComposableUiLayoutMeasurementEnvironment {
    public func layoutMeasurementEnvironmentKey(): String {
        return "cjgui-fallback-text-v1"
    }
    public func measure(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        let lineHeight = if (Int64(style.fontSize * 1.30) > 1) {
            Int64(style.fontSize * 1.30)
        } else {
            1
        }
        let baseline = if (Int64(style.fontSize * 0.98) > 0) {
            Int64(style.fontSize * 0.98)
        } else {
            0
        }
        var units: Int64 = 0
        for (rune in value.runes()) {
            let scalar = UInt32(rune)
            if (scalar >= 0x0300u32 && scalar <= 0x036Fu32) {
                continue
            }
            if ((scalar >= 0x1100u32 && scalar <= 0x115Fu32) || (scalar >= 0x2E80u32 && scalar <= 0xA4CFu32) || (scalar >=
                0xAC00u32 && scalar <= 0xD7A3u32) || (scalar >= 0xF900u32 && scalar <= 0xFAFFu32) || (scalar >= 0xFE10u32 &&
                scalar <= 0xFE6Fu32) || (scalar >= 0xFF01u32 && scalar <= 0xFF60u32)) {
                units += 2
            } else {
                units += 1
            }
        }
        let glyphUnit = if (Int64(style.fontSize * 0.55) > 1) {
            Int64(style.fontSize * 0.55)
        } else {
            1
        }
        let intrinsic = units * glyphUnit
        let constrained = if (maximumWidth > 0 && maximumWidth < intrinsic) {
            maximumWidth
        } else {
            intrinsic
        }
        let lines = if (maximumWidth > 0 && intrinsic > maximumWidth) {
            (intrinsic + maximumWidth - 1) / maximumWidth
        } else {
            1
        }
        return CjguiComposableUiTextMeasurement(constrained, lines * lineHeight, lineHeight, baseline)
    }
}

/// Bucket key for the one-solve layout measurement index. It carries exactly
/// the fields the original linear predicate compared: plain text/width/kind,
/// or the complete declared style plus the styled-runs key. A bucket hit is
/// always re-validated with the full predicate, so a hash collision cannot
/// reuse another node's geometry.
func cjguiLayoutMeasurementIndexKey(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64,
    queryKind: Int64, runsKey: String): String {
    let builder = StringBuilder()
    builder.append("l1:${value.size}:${value.hashCode()}:${maximumWidth}:${queryKind}:")
    builder.append("${runsKey.size}:${runsKey.hashCode()}")
    if (queryKind == 2) {
        builder.append(":s:${style.fontSize.hashCode()}:${style.fontWeight}:")
        builder.append("${style.fontFamily.size}:${style.fontFamily.hashCode()}:")
        builder.append("${style.letterSpacing.hashCode()}:${style.lineHeight.hashCode()}")
    } else {
        builder.append(":${style.background.red.hashCode()}:${style.background.green.hashCode()}")
        builder.append(":${style.background.blue.hashCode()}:${style.background.alpha.hashCode()}")
        builder.append(":${style.border.red.hashCode()}:${style.border.green.hashCode()}")
        builder.append(":${style.border.blue.hashCode()}:${style.border.alpha.hashCode()}")
        builder.append(":${style.textColor.red.hashCode()}:${style.textColor.green.hashCode()}")
        builder.append(":${style.textColor.blue.hashCode()}:${style.textColor.alpha.hashCode()}")
        builder.append(":${style.padding}:${style.gap}:${style.fixedWidth}:${style.fixedHeight}")
        builder.append(":${style.growX}:${style.growY}:${style.borderWidth}")
        builder.append(":${style.fontSize.hashCode()}:${style.fontWeight}")
        builder.append(":${style.fontFamily.size}:${style.fontFamily.hashCode()}")
        builder.append(":${style.textMaxLines}:${style.textOverflow.size}:${style.textOverflow.hashCode()}")
        builder.append(":${style.letterSpacing.hashCode()}:${style.lineHeight.hashCode()}")
        builder.append(":${style.minWidth}:${style.maxWidth}:${style.idealWidth}")
        builder.append(":${style.minHeight}:${style.maxHeight}:${style.idealHeight}")
        builder.append(":${style.alignX}:${style.alignY}")
    }
    return builder.toString()
}

/// A layout invocation is allowed to ask intrinsic and final-size questions
/// about the same leaf while resolving nested rows and columns. Keep that
/// reuse local to one solve: it is derived data, has no invalidation protocol,
/// and cannot become a second mutable component tree.
private class CjguiComposableUiLayoutMeasurementCacheEntry {
    let value: String
    let style: CjguiComposableUiStyle
    let maximumWidth: Int64
    let queryKind: Int64
    let runsKey: String
    let measurement: CjguiComposableUiTextMeasurement
    let indexKey: String
    init(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64, queryKind: Int64,
        measurement: CjguiComposableUiTextMeasurement, runsKey!: String = "") {
        this.value = value
        this.style = style
        this.maximumWidth = maximumWidth
        this.queryKind = queryKind
        this.measurement = measurement
        this.runsKey = runsKey
        this.indexKey = cjguiLayoutMeasurementIndexKey(value, style, maximumWidth, queryKind, runsKey)
    }
    func matches(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64, queryKind: Int64, runsKey!: String = ""): Bool {
        if (queryKind == 2) {
            return this.queryKind == 2 && this.value == value && this.maximumWidth == maximumWidth &&
                this.runsKey == runsKey && this.style.fontSize == style.fontSize &&
                this.style.fontWeight == style.fontWeight && this.style.fontFamily == style.fontFamily &&
                this.style.letterSpacing == style.letterSpacing && this.style.lineHeight == style.lineHeight
        }
        return this.queryKind == queryKind && this.value == value && this.maximumWidth == maximumWidth &&
            this.style.background.red == style.background.red && this.style.background.green == style.background.green &&
            this.style.background.blue == style.background.blue && this.style.background.alpha == style
            .background
            .alpha && this.style.border.red == style.border.red && this.style.border.green == style.border.green &&
            this.style.border.blue == style.border.blue && this.style.border.alpha == style.border.alpha &&
            this.style.textColor.red == style.textColor.red && this.style.textColor.green == style.textColor.green &&
            this.style.textColor.blue == style.textColor.blue && this.style.textColor.alpha == style.textColor.alpha &&
            this.style.padding == style.padding && this.style.gap == style.gap && this.style.fixedWidth == style
            .fixedWidth && this.style.fixedHeight == style.fixedHeight && this.style.growX == style.growX &&
            this.style.growY == style.growY && this.style.borderWidth == style.borderWidth && this.style.fontSize == style
            .fontSize && this.style.fontWeight == style.fontWeight && this.style.fontFamily == style.fontFamily && this.style.textMaxLines == style.textMaxLines &&
            this.style.textOverflow == style.textOverflow &&
            this.style.letterSpacing == style.letterSpacing && this.style.lineHeight == style.lineHeight &&
            this.style.minWidth == style.minWidth && this.style.maxWidth == style.maxWidth && this.style.idealWidth == style
            .idealWidth && this.style.minHeight == style.minHeight && this.style.maxHeight == style.maxHeight &&
            this.style.idealHeight == style.idealHeight && this.style.alignX == style.alignX && this.style.alignY == style
            .alignY
    }
}

interface CjguiComposableUiLayoutPacer {
    func checkpointLayoutSlice(): Unit
}

@When[os == "macOS" || os == "Linux"]
func cjguiMeasuresLimitedReadonlyText(): Bool { return true }

@When[os != "macOS" && os != "Linux"]
func cjguiMeasuresLimitedReadonlyText(): Bool { return false }

class CjguiComposableUiLayoutMeasurer <: CjguiComposableUiTextMeasurer & CjguiComposableUiStyledTextMeasurer & CjguiComposableUiMultilineNaturalHeightMeasurer & CjguiComposableUiLayoutMeasurementEnvironment & CjguiComposableUiLayoutPacer {
    // This bounded cache has one measurer identity because a wrapper belongs
    // to exactly one `layout` call. A later layout starts empty and asks the
    // supplied measurer again, so a changed font/session/generation cannot be
    // hidden by this local optimization.
    private var styledIssueValue: String = ""
    func styledIssue(): String { return styledIssueValue }
    func hasStyledMeasurer(): Bool {
        return (baseMeasurer as CjguiComposableUiStyledTextMeasurer).isSome()
    }
    private let baseMeasurer: CjguiComposableUiTextMeasurer
    private let reuseMeasurements: Bool
    // One solve's bounded exact index. The original 1,024-entry whole-cache
    // reset remains the capacity rule; hits now cost one bucket probe plus the
    // unchanged full equality predicate.
    private var cache: HashMap<String, ArrayList<CjguiComposableUiLayoutMeasurementCacheEntry>>
    private var cacheEntryCount: Int64
    private var measurementRequestCount: Int64
    private var measurerCallCount: Int64
    private var measurementReuseHitCount: Int64
    init(baseMeasurer: CjguiComposableUiTextMeasurer, reuseMeasurements!: Bool = true) {
        this.baseMeasurer = baseMeasurer
        this.reuseMeasurements = reuseMeasurements
        this.cache = HashMap<String, ArrayList<CjguiComposableUiLayoutMeasurementCacheEntry>>()
        this.cacheEntryCount = 0
        this.measurementRequestCount = 0
        this.measurerCallCount = 0
        this.measurementReuseHitCount = 0
    }
    private func cached(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64, queryKind: Int64,
        runsKey: String): ?CjguiComposableUiTextMeasurement {
        if (!reuseMeasurements) { return None }
        let key = cjguiLayoutMeasurementIndexKey(value, style, maximumWidth, queryKind, runsKey)
        if (let Some(bucket) <- cache.get(key)) {
            for (entry in bucket) {
                if (entry.matches(value, style, maximumWidth, queryKind, runsKey: runsKey)) {
                    measurementReuseHitCount += 1
                    return Some(entry.measurement)
                }
            }
        }
        return None
    }
    private func retain(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64, queryKind: Int64,
        measurement: CjguiComposableUiTextMeasurement, runsKey: String): Unit {
        if (!reuseMeasurements) { return }
        // Production submission already caps a scene at 1,024 nodes. The
        // standalone layout API has no such limit, so reset at the same fixed
        // bound instead of retaining arbitrary documents.
        if (cacheEntryCount >= 1024) {
            cache = HashMap<String, ArrayList<CjguiComposableUiLayoutMeasurementCacheEntry>>()
            cacheEntryCount = 0
        }
        let entry = CjguiComposableUiLayoutMeasurementCacheEntry(value, style, maximumWidth, queryKind,
            measurement, runsKey: runsKey)
        if (let Some(bucket) <- cache.get(entry.indexKey)) {
            bucket.add(entry)
        } else {
            let bucket = ArrayList<CjguiComposableUiLayoutMeasurementCacheEntry>()
            bucket.add(entry)
            let _ = cache.add(entry.indexKey, bucket)
        }
        cacheEntryCount += 1
    }
    public func layoutMeasurementEnvironmentKey(): String {
        let environment = baseMeasurer as CjguiComposableUiLayoutMeasurementEnvironment
        return if (let Some(value) <- environment) {
            value.layoutMeasurementEnvironmentKey()
        } else {
            ""
        }
    }
    public func checkpointLayoutSlice(): Unit {
        if (let Some(pacer) <- (baseMeasurer as CjguiComposableUiLayoutPacer)) { pacer.checkpointLayoutSlice() }
    }
    public func measure(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        checkpointLayoutSlice()
        measurementRequestCount += 1
        if (let Some(found) <- cached(value, style, maximumWidth, 0, "")) { return found }
        measurerCallCount += 1
        let measurement = baseMeasurer.measure(value, style, maximumWidth)
        retain(value, style, maximumWidth, 0, measurement, "")
        return measurement
    }
    public func measureStyled(value: String, style: CjguiComposableUiStyle,
        runs: Array<CjguiComposableUiTextStyleRun>, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        checkpointLayoutSlice()
        let capable = baseMeasurer as CjguiComposableUiStyledTextMeasurer
        if (capable.isNone()) {
            styledIssueValue = "styled_text_measurer_unsupported"
            return measure(value, style, maximumWidth)
        }
        measurementRequestCount += 1
        let key = cjguiTextRunsGeometryKey(style, runs)
        if (let Some(found) <- cached(value, style, maximumWidth, 2, key)) { return found }
        measurerCallCount += 1
        let actual = capable.getOrThrow().measureStyled(value, style, runs, maximumWidth)
        retain(value, style, maximumWidth, 2, actual, key)
        return actual
    }
    public func multilineNaturalContentHeight(value: String, style: CjguiComposableUiStyle, contentWidth: Int64): ?Int64 {
        let capable = baseMeasurer as CjguiComposableUiMultilineNaturalHeightMeasurer
        checkpointLayoutSlice()
        if (let Some(multiline) <- capable) {
            measurementRequestCount += 1
            if (let Some(found) <- cached(value, style, contentWidth, 1, "")) { return Some(found.height) }
            measurerCallCount += 1
            let height = multiline.multilineNaturalContentHeight(value, style, contentWidth)
            if (let Some(result) <- height) {
                retain(value, style, contentWidth, 1, CjguiComposableUiTextMeasurement(0, result, 1, 0), "")
            }
            return height
        }
        return Some(measure(value, style, contentWidth).height)
    }
    func metrics(work: CjguiComposableUiLayoutWorkCounter, reuseCache!: ?CjguiComposableUiLayoutReuseCache = None): CjguiComposableUiLayoutMetrics {
        let reuseHits = if (let Some(cache) <- reuseCache) {
            cache.passHitCount()
        } else {
            0
        }
        let reuseMisses = if (let Some(cache) <- reuseCache) {
            cache.passMissCount()
        } else {
            0
        }
        let reuseRevalidationNodes = if (let Some(cache) <- reuseCache) {
            cache.passRevalidationNodeCount()
        } else {
            0
        }
        let reuseReplayedNodes = if (let Some(cache) <- reuseCache) {
            cache.passReplayedNodeCount()
        } else {
            0
        }
        let reuseEntries = if (let Some(cache) <- reuseCache) {
            cache.entryCount()
        } else {
            0
        }
        let reuseRetainedNodes = if (let Some(cache) <- reuseCache) {
            cache.retainedNodeCount()
        } else {
            0
        }
        let reuseRetainedStringBytes = if (let Some(cache) <- reuseCache) {
            cache.retainedStringBytes()
        } else {
            0
        }
        let reuseRetainedBytes = if (let Some(cache) <- reuseCache) {
            cache.retainedBytes()
        } else {
            0
        }
        let reusePendingNodes = if (let Some(cache) <- reuseCache) {
            cache.pendingNodeCount()
        } else {
            0
        }
        let reusePendingStringBytes = if (let Some(cache) <- reuseCache) {
            cache.pendingStringBytes()
        } else {
            0
        }
        let reusePendingBytes = if (let Some(cache) <- reuseCache) {
            cache.pendingBytes()
        } else {
            0
        }
        let reuseBudgetSkips = if (let Some(cache) <- reuseCache) {
            cache.passBudgetSkipCount()
        } else {
            0
        }
        return CjguiComposableUiLayoutMetrics(
            measurementRequestCount,
            measurerCallCount,
            measurementReuseHitCount,
            work.recursiveNodeLayoutCount,
            work.verticalContainerSolveCount,
            work.horizontalContainerSolveCount,
            work.layerHostSolveCount,
            work.scrollAreaSolveCount,
            subtreeReuseHitCount: reuseHits,
            subtreeReuseMissCount: reuseMisses,
            subtreeReuseRevalidationNodeCount: reuseRevalidationNodes,
            subtreeReuseReplayedNodeCount: reuseReplayedNodes,
            subtreeReuseEntryCount: reuseEntries,
            subtreeReuseRetainedNodeCount: reuseRetainedNodes,
            subtreeReuseRetainedStringBytes: reuseRetainedStringBytes,
            subtreeReuseRetainedBytes: reuseRetainedBytes,
            subtreeReusePendingNodeCount: reusePendingNodes,
            subtreeReusePendingStringBytes: reusePendingStringBytes,
            subtreeReusePendingBytes: reusePendingBytes,
            subtreeReuseBudgetSkipCount: reuseBudgetSkips
        )
    }
}
