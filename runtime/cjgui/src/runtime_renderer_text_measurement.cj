package cjgui

import std.collection.*
import std.time.*

/// Exact index key for one scalar measurement query. The key is deliberately
/// cheap: the mutable/table text is represented by its hash and length, while
/// the retained entry keeps the full source string. A bucket always re-checks
/// every field, so a hash collision can never return another query's metrics.
/// The session/font environment stays out of each key because the owning
/// measurer clears this whole index at the original environment invalidation
/// point and only accepts a completed pass for its own environment key.
func cjguiTextMeasurementIndexKey(value: String, fontSize: Float64, fontWeight: Int64, fontFamily: String,
    letterSpacing: Float64, lineHeight: Float64, maximumWidth: Int64, queryKind: Int64,
    runsKey: String, lineLimit: Int64, truncation: String): String {
    let builder = StringBuilder()
    builder.append("m1:${value.size}:${value.hashCode()}:${fontSize.hashCode()}:${fontWeight}:")
    builder.append("${fontFamily.size}:${fontFamily.hashCode()}:${letterSpacing.hashCode()}:")
    builder.append("${lineHeight.hashCode()}:${maximumWidth}:${queryKind}:${runsKey.size}:${runsKey.hashCode()}")
    builder.append(":${lineLimit}:${truncation}")
    return builder.toString()
}

func cjguiTextMeasurementQueryKey(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64,
    queryKind: Int64, runsKey!: String = ""): String {
    return cjguiTextMeasurementIndexKey(value, style.fontSize, style.fontWeight, style.fontFamily,
        style.letterSpacing, style.lineHeight, maximumWidth, queryKind, runsKey, style.textMaxLines, style.textOverflow)
}

/// Collision-safe bucket lookup. The index key is only a bucket selector; the
/// complete equality predicate below is the only source of a hit.
func cjguiTextMeasurementIndexFind(
    index: HashMap<String, ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>>, key: String,
    value: String, style: CjguiComposableUiStyle, maximumWidth: Int64, queryKind: Int64,
    runsKey!: String = ""): ?CjguiComposableUiTextMeasurement {
    if (let Some(bucket) <- index.get(key)) {
        for (entry in bucket) {
            if (entry.matches(value, style, maximumWidth, queryKind, runsKey: runsKey)) {
                return Some(entry.measurement)
            }
        }
    }
    return None
}

func cjguiTextMeasurementIndexAdd(
    index: HashMap<String, ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>>,
    entry: CjguiInternalRendererTextMeasurementCacheEntry): Unit {
    if (let Some(bucket) <- index.get(entry.indexKey)) {
        bucket.add(entry)
    } else {
        let bucket = ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>()
        bucket.add(entry)
        let _ = index.add(entry.indexKey, bucket)
    }
}

/// One bounded entry of the session-local production measurement cache. The
/// cache owns only Cangjie scalar data; native font and string objects remain
/// on the sidecar and are never retained across the ABI.
class CjguiInternalRendererTextMeasurementCacheEntry {
    let value: String
    let fontSize: Float64
    let fontWeight: Int64
    let fontFamily: String
    let letterSpacing: Float64
    let lineHeight: Float64
    let maximumWidth: Int64
    let queryKind: Int64
    let runsKey: String
    let lineLimit: Int64
    let truncation: String
    let measurement: CjguiComposableUiTextMeasurement
    let indexKey: String
    // Per-entry recency implements the original LRU without moving entries
    // inside the index. Only a cold insert scans the bounded cache to evict.
    var recency: Int64 = 0
    init(value: String, fontSize: Float64, fontWeight: Int64, fontFamily: String, letterSpacing: Float64,
        lineHeight: Float64, maximumWidth: Int64, queryKind: Int64,
        measurement: CjguiComposableUiTextMeasurement, runsKey!: String = "",
        lineLimit!: Int64 = 0, truncation!: String = "clip") {
        this.value = value
        this.fontSize = fontSize
        this.fontWeight = fontWeight
        this.fontFamily = fontFamily
        this.letterSpacing = letterSpacing
        this.lineHeight = lineHeight
        this.maximumWidth = maximumWidth
        this.queryKind = queryKind
        this.measurement = measurement
        this.runsKey = runsKey
        this.lineLimit = lineLimit
        this.truncation = truncation
        this.indexKey = cjguiTextMeasurementIndexKey(value, fontSize, fontWeight, fontFamily, letterSpacing,
            lineHeight, maximumWidth, queryKind, runsKey, lineLimit, truncation)
    }
    func matches(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64, queryKind: Int64, runsKey!: String = ""): Bool {
        return this.lineLimit == style.textMaxLines && this.truncation == style.textOverflow &&
            this.runsKey == runsKey && this.queryKind == queryKind && this.value == value && this.fontSize == style.fontSize &&
            this.fontWeight == style.fontWeight && this.fontFamily == style.fontFamily &&
            this.letterSpacing == style.letterSpacing && this.lineHeight == style.lineHeight && this.maximumWidth ==
            maximumWidth
    }
}

/// Production font measurer. It accepts only the opaque renderer session and
/// returns copied scalar metrics; NSFont/NSString/Metal objects remain owned
/// by the native sidecar. The fallback is used only to complete the current
/// local calculation safely: callers inspect `measurementStatus` and refuse
/// to publish the scene if any real AppKit query failed.
private const CJGUI_STATIC_MEASUREMENT_ENTRY_LIMIT: Int64 = 512

private const CJGUI_STATIC_MEASUREMENT_KEY_BYTE_LIMIT: Int64 = 1048576

class CjguiInternalRendererTextMeasurer <: CjguiComposableUiTextMeasurer & CjguiComposableUiStyledTextMeasurer & CjguiComposableUiMultilineNaturalHeightMeasurer & CjguiComposableUiLayoutMeasurementEnvironment {
    private let session: UInt64
    private let fallback: CjguiComposableUiFallbackTextMeasurer
    // Bounded exact index: one bucket per key, full equality inside a bucket.
    // Recency numbers reproduce the original LRU ordering without list moves.
    private var cache: HashMap<String, ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>>
    private var cacheEntryCount: Int64
    private var cacheRecency: Int64
    // A complete static layout can have a working set larger than the short
    // LRU. Keep one finished pass of scalar facts for the next preparation.
    private var completedLayoutMeasurements = ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>()
    private var completedLayoutMeasurementsIndex =
        HashMap<String, ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>>()
    private var lastMeasurementStatus: Int32
    private var measurementPassNativeElapsedMsValue: Int64
    private var measurementPassNativeCallCountValue: Int64
    private var measurementPassCacheHitCountValue: Int64 = 0
    private var measurementPassCacheEvictionCountValue: Int64 = 0
    private var measurementEnvironmentResizeVersion: UInt64 = UInt64.Max
    private var measurementEnvironmentKey: String
    init(session: UInt64) {
        this.session = session
        this.measurementEnvironmentKey = measurementKey(session, UInt64.Max)
        this.fallback = CjguiComposableUiFallbackTextMeasurer()
        this.cache = HashMap<String, ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>>()
        this.cacheEntryCount = 0
        this.cacheRecency = 0
        this.lastMeasurementStatus = CJGUI_INTERNAL_RENDERER_OK
        this.measurementPassNativeElapsedMsValue = 0
        this.measurementPassNativeCallCountValue = 0
    }
    /// Session identity binds cross-pass geometry to the native font service.
    /// `CjguiComposableUiWindow` drops its per-session cache before any
    /// viewport/backing-scale generation can reuse same-point measurements.
    public func layoutMeasurementEnvironmentKey(): String {
        return measurementEnvironmentKey
    }
    private static func measurementKey(session: UInt64, resize: UInt64): String {
        return "cjgui-native-text-session-${session}-resize-${resize}-multiline-natural-height-v1"
    }
    // Only the window passes the actual native viewport generation. Point
    // bounds can stay equal while a backing/font environment changes.
    func useMeasurementEnvironment(resizeVersion: UInt64): Unit {
        if (measurementEnvironmentResizeVersion != resizeVersion) {
            cache.clear()
            cacheEntryCount = 0
            cacheRecency = 0
            completedLayoutMeasurements.clear()
            completedLayoutMeasurementsIndex.clear()
            measurementEnvironmentResizeVersion = resizeVersion
            measurementEnvironmentKey = measurementKey(session, resizeVersion)
        }
    }
    /// A refresh may make many measurement calls. The cached successful
    /// entries are retained, while failure health applies only to this pass.
    public func beginMeasurementPass(): Unit {
        lastMeasurementStatus = CJGUI_INTERNAL_RENDERER_OK
        measurementPassNativeElapsedMsValue = 0
        measurementPassNativeCallCountValue = 0
        measurementPassCacheHitCountValue = 0
        measurementPassCacheEvictionCountValue = 0
    }
    public func measurementStatus(): Int32 {
        return lastMeasurementStatus
    }
    public func measurementPassNativeElapsedMs(): Int64 {
        return measurementPassNativeElapsedMsValue
    }
    public func measurementPassNativeCallCount(): Int64 {
        return measurementPassNativeCallCountValue
    }
    func measurementPassCacheHitCount(): Int64 { return measurementPassCacheHitCountValue }
    func measurementPassCacheEvictionCount(): Int64 { return measurementPassCacheEvictionCountValue }
    func measurementCacheEntryCount(): Int64 { return cacheEntryCount }

    func completedLayoutMeasurement(value: String, style: CjguiComposableUiStyle,
        width: Int64, kind: Int64, runsKey!: String = ""): ?CjguiComposableUiTextMeasurement {
        return cjguiTextMeasurementIndexFind(completedLayoutMeasurementsIndex,
            cjguiTextMeasurementQueryKey(value, style, width, kind, runsKey: runsKey), value, style, width, kind,
            runsKey: runsKey)
    }

    func retainCompletedLayoutMeasurements(entries: ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>,
        keyBytes: Int64, expectedEnvironment: String): Unit {
        if (expectedEnvironment == layoutMeasurementEnvironmentKey() &&
            entries.size <= CJGUI_STATIC_MEASUREMENT_ENTRY_LIMIT &&
            keyBytes <= CJGUI_STATIC_MEASUREMENT_KEY_BYTE_LIMIT) {
            completedLayoutMeasurements = ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>(entries)
            completedLayoutMeasurementsIndex =
                HashMap<String, ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>>()
            for (entry in completedLayoutMeasurements) {
                cjguiTextMeasurementIndexAdd(completedLayoutMeasurementsIndex, entry)
            }
        }
    }

    func cachedMeasurement(value: String, style: CjguiComposableUiStyle,
        width: Int64, kind: Int64, runsKey!: String = ""): ?CjguiComposableUiTextMeasurement {
        let key = cjguiTextMeasurementQueryKey(value, style, width, kind, runsKey: runsKey)
        if (let Some(bucket) <- cache.get(key)) {
            for (entry in bucket) {
                if (entry.matches(value, style, width, kind, runsKey: runsKey)) {
                    // A hit is actual reuse of a successful query from this
                    // session/font environment. Recency, not bucket position,
                    // preserves the original LRU retirement order.
                    cacheRecency += 1
                    entry.recency = cacheRecency
                    measurementPassCacheHitCountValue += 1
                    return Some(entry.measurement)
                }
            }
        }
        return None
    }

    private func evictLeastRecentlyUsedMeasurement(): Bool {
        var victimKey = ""
        var victimBucketIndex: Int64 = -1
        var victimRecency = Int64.Max
        for ((key, bucket) in cache) {
            var bucketIndex: Int64 = 0
            while (bucketIndex < bucket.size) {
                let entry = bucket[bucketIndex]
                if (entry.recency < victimRecency) {
                    victimRecency = entry.recency
                    victimKey = key
                    victimBucketIndex = bucketIndex
                }
                bucketIndex += 1
            }
        }
        if (victimBucketIndex < 0) { return false }
        if (let Some(bucket) <- cache.get(victimKey)) {
            let _ = bucket.remove(at: victimBucketIndex)
            if (bucket.isEmpty()) { let _ = cache.remove(victimKey) }
            return true
        }
        return false
    }

    private func retainMeasurement(entry: CjguiInternalRendererTextMeasurementCacheEntry): Unit {
        // Keep the same 128-entry bound; retire only the least recently used
        // successful scalar result. Window environment changes still replace
        // this entire session measurer through the existing invalidation path.
        if (cacheEntryCount >= 128) {
            if (evictLeastRecentlyUsedMeasurement()) {
                cacheEntryCount -= 1
                measurementPassCacheEvictionCountValue += 1
            }
        }
        cacheRecency += 1
        entry.recency = cacheRecency
        cjguiTextMeasurementIndexAdd(cache, entry)
        cacheEntryCount += 1
    }
    func retainPreparedMeasurement(value: String, style: CjguiComposableUiStyle, width: Int64, kind: Int64,
        measured: CjguiComposableUiTextMeasurement, expectedEnvironment: String, runsKey!: String = ""): Bool {
        if (layoutMeasurementEnvironmentKey() != expectedEnvironment) {
            return false
        }
        // Preparation is pure geometry. Keeping a successful result in the
        // same bounded cache lets a later selection-only scene reuse it.
        if (cachedMeasurement(value, style, width, kind, runsKey: runsKey).isNone()) {
            retainMeasurement(
                CjguiInternalRendererTextMeasurementCacheEntry(value, style.fontSize, style.fontWeight, style.fontFamily,
                    style.letterSpacing, style.lineHeight, width, kind, measured, runsKey: runsKey,
                    lineLimit: style.textMaxLines, truncation: style.textOverflow))
        }
        return true
    }
    public func measure(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        if (let Some(cached) <- cachedMeasurement(value, style, maximumWidth, 0)) { return cached }
        let cText = unsafe { LibC.mallocCString(value) }
        var native = CjguiInternalRendererTextMeasurement()
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        let boundedWidth = if (maximumWidth <= 0) {
            0u32
        } else if (maximumWidth > 4294967295) {
            4294967295u32
        } else {
            UInt32(maximumWidth)
        }
        let nativeStarted = MonoTime.now()
        try (textResource = cText.asResource()) {
            unsafe {
                let (typographyStatus, measuredWidth, measuredHeight, measuredLine, measuredBaseline) = cjguiMeasureTextTypography(
                    session,
                    textResource.value,
                    style.fontSize,
                    if (style.fontWeight <= 0) {
                        0u32
                    } else if (style.fontWeight > 1000) {
                        1000u32
                    } else {
                        UInt32(style.fontWeight)
                    },
                    composableFontFamilyCode(style.fontFamily),
                    boundedWidth,
                    style.letterSpacing,
                    style.lineHeight)
                status = typographyStatus
                native.width = measuredWidth
                native.height = measuredHeight
                native.lineHeight = measuredLine
                native.baseline = measuredBaseline
            }
        }
        measurementPassNativeCallCountValue += 1
        measurementPassNativeElapsedMsValue += (MonoTime.now() - nativeStarted).toMilliseconds()
        if (status != CJGUI_INTERNAL_RENDERER_OK || native.lineHeight == 0u32) {
            if (lastMeasurementStatus == CJGUI_INTERNAL_RENDERER_OK) {
                lastMeasurementStatus = if (status == CJGUI_INTERNAL_RENDERER_OK) {
                    CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
                } else {
                    status
                }
            }
            return fallback.measure(value, style, maximumWidth)
        }
        let result = CjguiComposableUiTextMeasurement(
            Int64(native.width),
            Int64(native.height),
            Int64(native.lineHeight),
            Int64(native.baseline)
        )
        retainMeasurement(
            CjguiInternalRendererTextMeasurementCacheEntry(
                value,
                style.fontSize,
                style.fontWeight,
                style.fontFamily,
                style.letterSpacing,
                style.lineHeight,
                maximumWidth,
                0,
                result, lineLimit: style.textMaxLines, truncation: style.textOverflow
            )
        )
        return result
    }
    public func measureStyled(value: String, style: CjguiComposableUiStyle, runs: Array<CjguiComposableUiTextStyleRun>, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        let key = cjguiTextRunsGeometryKey(style, runs)
        if (let Some(cached) <- cachedMeasurement(value, style, maximumWidth, 2, runsKey: key)) { return cached }
        let wire = cjguiTextRunsMeasurementWire(runs)
        if (wire.size > 65536) {
            lastMeasurementStatus = CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED
            return fallback.measure(value, style, maximumWidth)
        }
        let cRuns = unsafe { LibC.mallocCString(wire) }
        let cText = unsafe { LibC.mallocCString(value) }
        var native = CjguiInternalRendererTextMeasurement()
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        let boundedWidth = if (maximumWidth <= 0) {
            0u32
        } else if (maximumWidth > 4294967295) {
            4294967295u32
        } else {
            UInt32(maximumWidth)
        }
        let nativeStarted = MonoTime.now()
        try (textResource = cText.asResource()) {
            try (runResource = cRuns.asResource()) {
            unsafe {
                let (typographyStatus, measuredWidth, measuredHeight, measuredLine, measuredBaseline) = cjguiMeasureStyledTypography(session, textResource.value, runResource.value, style, boundedWidth)
                status = typographyStatus
                native.width = measuredWidth
                native.height = measuredHeight
                native.lineHeight = measuredLine
                native.baseline = measuredBaseline
            }
        }
        }
        measurementPassNativeCallCountValue += 1
        measurementPassNativeElapsedMsValue += (MonoTime.now() - nativeStarted).toMilliseconds()
        if (status != CJGUI_INTERNAL_RENDERER_OK || native.lineHeight == 0u32) {
            if (lastMeasurementStatus == CJGUI_INTERNAL_RENDERER_OK) {
                lastMeasurementStatus = if (status == CJGUI_INTERNAL_RENDERER_OK) {
                    CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
                } else {
                    status
                }
            }
            return fallback.measure(value, style, maximumWidth)
        }
        let result = CjguiComposableUiTextMeasurement(
            Int64(native.width),
            Int64(native.height),
            Int64(native.lineHeight),
            Int64(native.baseline)
        )
        retainMeasurement(
            CjguiInternalRendererTextMeasurementCacheEntry(
                value,
                style.fontSize,
                style.fontWeight,
                style.fontFamily,
                style.letterSpacing,
                style.lineHeight,
                maximumWidth,
                2,
                result, runsKey: key, lineLimit: style.textMaxLines, truncation: style.textOverflow
            )
        )
        return result
    }
    public func multilineNaturalContentHeight(value: String, style: CjguiComposableUiStyle, contentWidth: Int64): ?Int64 {
        if (let Some(cached) <- cachedMeasurement(value, style, contentWidth, 1)) { return Some(cached.height) }
        let cText = unsafe { LibC.mallocCString(value) }
        var nativeHeight: UInt32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        let boundedWidth = if (contentWidth <= 0) {
            1u32
        } else if (contentWidth > 4294967295) {
            4294967295u32
        } else {
            UInt32(contentWidth)
        }
        let nativeStarted = MonoTime.now()
        try (textResource = cText.asResource()) {
            unsafe {
                let (typographyStatus, typographyOutput) = cjguiMeasureMultilineTypography(session, textResource.value,
                    style.fontSize, if (style.fontWeight <= 0) {
                        0u32
                    } else if (style.fontWeight > 1000) {
                        1000u32
                    } else {
                        UInt32(style.fontWeight)
                    }, composableFontFamilyCode(style.fontFamily), boundedWidth, style.letterSpacing,
                    style.lineHeight)
                status = typographyStatus
                nativeHeight = typographyOutput
            }
        }
        measurementPassNativeCallCountValue += 1
        measurementPassNativeElapsedMsValue += (MonoTime.now() - nativeStarted).toMilliseconds()
        if (status != CJGUI_INTERNAL_RENDERER_OK || nativeHeight == 0u32) {
            if (lastMeasurementStatus == CJGUI_INTERNAL_RENDERER_OK) {
                lastMeasurementStatus = if (status == CJGUI_INTERNAL_RENDERER_OK) {
                    CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
                } else {
                    status
                }
            }
            return None
        }
        let result = CjguiComposableUiTextMeasurement(0, Int64(nativeHeight), 1, 0)
        retainMeasurement(
            CjguiInternalRendererTextMeasurementCacheEntry(value, style.fontSize, style.fontWeight, style.fontFamily,
                style.letterSpacing, style.lineHeight, contentWidth, 1, result, lineLimit: style.textMaxLines, truncation: style.textOverflow))
        return Some(Int64(nativeHeight))
    }
}

// These results belong to one frozen static candidate, never to a public
// text owner or native input ticket. A yield is distinct from failed geometry.
class CjguiLayoutMeasurementNeedBudget <: Exception {
    init() { super("layout_measurement_need_budget") }
}

// A private TextKit graph is still measuring an immutable candidate input.
// Capacity has no accepted job and is retried only for a bounded number of
// owner turns; an active job can wait without rebuilding the candidate tree.
class CjguiLayoutMeasurementNeedWorker <: Exception {
    let capacity: Bool
    let collectPeers: Bool
    init(capacity: Bool, collectPeers!: Bool = false) {
        super(if (capacity) { "layout_measurement_worker_capacity" } else {
            "layout_measurement_worker_pending"
        })
        this.capacity = capacity
        this.collectPeers = collectPeers
    }
}

class CjguiLayoutPreparationFailure <: Exception {
    init(reason: String) { super(reason) }
}

// Mirror the native lanes' capacities. The native worker still arbitrates
// cross-candidate capacity, input bytes and generation reuse.
private const CJGUI_STATIC_WORKER_SLOTS: Int64 = 4
private const CJGUI_STATIC_GENERIC_WORKER_SLOTS: Int64 = 3
private const CJGUI_STATIC_SHORT_TEXT_BYTES: Int64 = 4096

class CjguiPreparedStaticTextMeasurer <: CjguiComposableUiTextMeasurer & CjguiComposableUiStyledTextMeasurer & CjguiComposableUiMultilineNaturalHeightMeasurer & CjguiComposableUiLayoutMeasurementEnvironment & CjguiComposableUiLayoutPacer {
    private let base: CjguiInternalRendererTextMeasurer
    private let budget: CjguiOwnerTurnBudget
    private let environment: String
    private let pins = ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>()
    // Exact bucket index over the pins; every bucket still performs the full
    // equality check. The flat list above remains the bounded key-byte owner.
    private let pinIndex = HashMap<String, ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>>()
    private var keyBytes: Int64 = 0
    private var failure: String = "none"
    private let maximumEntries: Int64
    private let maximumBytes: Int64
    private let pendingMultiline = ArrayList<CjguiAsyncMultilineHeightJob>()
    private let pendingTextMetrics = ArrayList<CjguiAsyncTextMetricsJob>()
    private var retired: Bool = false
    private var batchSiblings: Bool = false
    private var genericJobs: Int64 = 0

    func enableSiblingWorkers(): Unit { batchSiblings = true }
    private func pendingCount(): Int64 { return pendingMultiline.size + pendingTextMetrics.size }
    private func workerPending(reason: String, collect: Bool): Nothing {
        yieldReasonValue = reason
        throw CjguiLayoutMeasurementNeedWorker(false, collectPeers: batchSiblings && collect)
    }
    private func admitWorker(generic: Bool): Unit {
        if ((!batchSiblings && pendingCount() > 0) || pendingCount() >= CJGUI_STATIC_WORKER_SLOTS || (generic && genericJobs >= CJGUI_STATIC_GENERIC_WORKER_SLOTS)) {
            workerPending("worker_pending", false)
        }
        checkpoint(true)
    }
    private func workerCapacity(): Nothing {
        if (pendingCount() > 0) { workerPending("worker_pending", false) }
        yieldReasonValue = "worker_capacity"
        throw CjguiLayoutMeasurementNeedWorker(true)
    }
    private var multilineWorkerStartCount: Int64 = 0
    private var exactWidthHitCountValue: Int64 = 0
    private var yieldReasonValue: String = "none"
    init(base: CjguiInternalRendererTextMeasurer, budget: CjguiOwnerTurnBudget,
        maximumEntries!: Int64 = CJGUI_STATIC_MEASUREMENT_ENTRY_LIMIT,
        maximumBytes!: Int64 = CJGUI_STATIC_MEASUREMENT_KEY_BYTE_LIMIT) {
        this.base = base
        this.budget = budget
        this.environment = base.layoutMeasurementEnvironmentKey()
        this.maximumEntries = maximumEntries
        this.maximumBytes = maximumBytes
    }
    public func layoutMeasurementEnvironmentKey(): String {
        return environment
    }
    public func checkpointLayoutSlice(): Unit {
        checkpoint(false)
    }
    func pinCount(): Int64 {
        return pins.size
    }
    func retainedKeyBytes(): Int64 {
        return keyBytes
    }
    func failureReason(): String {
        return failure
    }
    func workerStartCount(): Int64 {
        return multilineWorkerStartCount
    }
    /// Successful reuse of one exact key from this candidate's pins or from the
    /// previous completed pass. Every hit already carries the actual width, so
    /// a different viewport width cannot borrow another width's metrics.
    func exactWidthHitCount(): Int64 {
        return exactWidthHitCountValue
    }
    /// Read-only exact-index probe for tests and diagnostics. It performs the
    /// same lookup as a measurement request but never starts a native worker.
    func pinnedMeasurement(value: String, style: CjguiComposableUiStyle, width: Int64, kind: Int64,
        runsKey!: String = ""): ?CjguiComposableUiTextMeasurement {
        return if (retired) { None } else { lookup(value, style, width, kind, runsKey: runsKey) }
    }
    /// Last reason this candidate yielded to the owner turn/worker boundary.
    /// Kept as a diagnostic only; it never changes admission.
    func yieldReason(): String {
        return yieldReasonValue
    }
    func rememberCompletedLayoutMeasurements(): Unit {
        base.retainCompletedLayoutMeasurements(pins, keyBytes, environment)
    }
    func release(): Unit {
        retired = true
        for (job in pendingMultiline) { job.release(false) }
        for (job in pendingTextMetrics) { job.release(false) }
        pendingMultiline.clear()
        pendingTextMetrics.clear()
        genericJobs = 0
        pins.clear()
        pinIndex.clear()
        keyBytes = 0
    }

    /// Harvest every completed native generation before re-entering layout.
    /// The owner waits only on jobs retained by this frozen candidate.
    func pollPendingMultiline(): Bool {
        if (retired) { return true }
        ensureCurrentEnvironment()
        var index: Int64 = 0
        while (index < pendingTextMetrics.size) {
            let job = pendingTextMetrics[index]
            let (status, measured, _) = job.poll()
            if (status == CJGUI_ASYNC_MEASURE_PENDING) {
                index += 1
                continue
            }
            let _ = pendingTextMetrics.remove(at: index)
            let kind = if (job.runsKey.isEmpty()) { 0 } else { 2 }
            if (kind == 2 || job.value.size > CJGUI_STATIC_SHORT_TEXT_BYTES) { genericJobs -= 1 }
            job.release(status == CJGUI_ASYNC_MEASURE_READY)
            if (status != CJGUI_ASYNC_MEASURE_READY || measured.lineHeight <= 0) {
                fail("layout_native_text_worker_failed")
            }
            retainWorkerResult(job.value, job.style, job.maximumWidth, kind, measured, runsKey: job.runsKey)
        }
        index = 0
        while (index < pendingMultiline.size) {
            let job = pendingMultiline[index]
            let (status, height, _) = job.poll()
            if (status == CJGUI_ASYNC_MEASURE_PENDING) {
                index += 1
                continue
            }
            let _ = pendingMultiline.remove(at: index)
            genericJobs -= 1
            job.release(status == CJGUI_ASYNC_MEASURE_READY)
            if (status != CJGUI_ASYNC_MEASURE_READY || height <= 0) {
                fail("layout_native_multiline_worker_failed")
            }
            retainWorkerResult(job.value, job.style, job.contentWidth, 1, CjguiComposableUiTextMeasurement(0, height, 1, 0))
        }
        if (pendingCount() > 0) {
            yieldReasonValue = "worker_pending"
            return false
        }
        return true
    }

    private func retainWorkerResult(value: String, style: CjguiComposableUiStyle, width: Int64, kind: Int64,
        measured: CjguiComposableUiTextMeasurement, runsKey!: String = ""): Unit {
        if (!base.retainPreparedMeasurement(value, style, width, kind, measured, environment, runsKey: runsKey)) {
            fail("layout_measurement_environment_changed")
        }
        let _ = pin(value, style, width, kind, measured, runsKey: runsKey)
    }

    private func ensureCurrentEnvironment(): Unit {
        if (retired) { fail("layout_measurement_retired") }
        if (failure != "none") { throw CjguiLayoutPreparationFailure(failure) }
        if (base.layoutMeasurementEnvironmentKey() != environment) {
            fail("layout_measurement_environment_changed")
        }
    }
    private func checkpoint(cold: Bool): Unit {
        ensureCurrentEnvironment()
        // The native call is indivisible. Reserve includes return/cleanup and
        // other owner work; it is admission, not a worst-case timing claim.
        if (!budget.admits(if (cold) {
            4000
        } else {
            1000
        })) {
            yieldReasonValue = "budget"
            throw CjguiLayoutMeasurementNeedBudget()
        }
    }
    private func fail(reason: String): Nothing {
        failure = reason
        throw CjguiLayoutPreparationFailure(reason)
    }
    private func lookup(value: String, style: CjguiComposableUiStyle, width: Int64, kind: Int64, runsKey!: String = ""): ?CjguiComposableUiTextMeasurement {
        checkpoint(false)
        if (let Some(found) <- cjguiTextMeasurementIndexFind(pinIndex,
            cjguiTextMeasurementQueryKey(value, style, width, kind, runsKey: runsKey), value, style, width, kind,
            runsKey: runsKey)) {
            exactWidthHitCountValue += 1
            return Some(found)
        }
        if (let Some(found) <- base.completedLayoutMeasurement(value, style, width, kind, runsKey: runsKey)) {
            exactWidthHitCountValue += 1
            return Some(pin(value, style, width, kind, found, runsKey: runsKey))
        }
        return None
    }
    private func pin(value: String, style: CjguiComposableUiStyle, width: Int64, kind: Int64,
        measured: CjguiComposableUiTextMeasurement, runsKey!: String = ""): CjguiComposableUiTextMeasurement {
        let bytes = value.size + style.fontFamily.size + runsKey.size + 64
        if (pins.size >= maximumEntries || bytes > maximumBytes - keyBytes) {
            fail("layout_measurement_pin_capacity")
        }
        // Both old LRU hits and newly successful native results are pinned.
        // No metric is evicted before the candidate completes or is cancelled.
        let entry = CjguiInternalRendererTextMeasurementCacheEntry(value, style.fontSize, style.fontWeight,
            style.fontFamily, style.letterSpacing, style.lineHeight, width, kind, measured, runsKey: runsKey,
            lineLimit: style.textMaxLines, truncation: style.textOverflow)
        pins.add(entry)
        cjguiTextMeasurementIndexAdd(pinIndex, entry)
        keyBytes += bytes
        return measured
    }
    public func measure(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        return measureText(value, style, maximumWidth, 0, "", { =>
            beginCjguiAsyncTextMetrics(value, style, maximumWidth)
        })
    }

    public func measureStyled(value: String, style: CjguiComposableUiStyle,
        runs: Array<CjguiComposableUiTextStyleRun>, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        let key = cjguiTextRunsGeometryKey(style, runs)
        return measureText(value, style, maximumWidth, 2, key, { =>
            beginCjguiAsyncStyledTextMetrics(value, style, runs, maximumWidth)
        })
    }

    private func measureText(value: String, style: CjguiComposableUiStyle, width: Int64, kind: Int64, runsKey: String,
        begin: () -> (Int32, ?CjguiAsyncTextMetricsJob)): CjguiComposableUiTextMeasurement {
        if (let Some(found) <- lookup(value, style, width, kind, runsKey: runsKey)) { return found }
        if (let Some(found) <- base.cachedMeasurement(value, style, width, kind, runsKey: runsKey)) {
            exactWidthHitCountValue += 1
            return pin(value, style, width, kind, found, runsKey: runsKey)
        }
        for (job in pendingTextMetrics) {
            if (job.matches(value, style, width, runsKey: runsKey) &&
                job.style.textMaxLines == style.textMaxLines && job.style.textOverflow == style.textOverflow) { workerPending("worker_pending", true) }
        }
        // Prepared attributed work uses the native generic lane. Its three
        // slots can overlap owner planning without taking the short plain
        // text lane reserved by the native capacity policy.
        let generic = kind == 2 || value.size > CJGUI_STATIC_SHORT_TEXT_BYTES
        admitWorker(generic)
        let (status, started) = begin()
        if (status == CJGUI_ASYNC_MEASURE_STARTED && started.isSome()) {
            pendingTextMetrics.add(started.getOrThrow())
            if (generic) { genericJobs += 1 }
            multilineWorkerStartCount += 1
            workerPending("worker_started", genericJobs < CJGUI_STATIC_GENERIC_WORKER_SLOTS && pendingCount() < CJGUI_STATIC_WORKER_SLOTS)
        }
        if (status == CJGUI_ASYNC_MEASURE_DEFERRED_CAPACITY) { workerCapacity() }
        fail("layout_native_text_worker_unavailable")
    }

    public func multilineNaturalContentHeight(value: String, style: CjguiComposableUiStyle, contentWidth: Int64): ?Int64 {
        if (let Some(found) <- lookup(value, style, contentWidth, 1)) { return Some(found.height) }
        if (let Some(found) <- base.cachedMeasurement(value, style, contentWidth, 1)) {
            exactWidthHitCountValue += 1
            return Some(pin(value, style, contentWidth, 1, found).height)
        }
        for (job in pendingMultiline) {
            if (job.matches(value, style, contentWidth) &&
                job.style.textMaxLines == style.textMaxLines && job.style.textOverflow == style.textOverflow) { workerPending("worker_pending", true) }
        }
        admitWorker(true)
        let (status, started) = beginCjguiAsyncMultilineHeight(value, style, contentWidth)
        if (status == CJGUI_ASYNC_MEASURE_STARTED && started.isSome()) {
            pendingMultiline.add(started.getOrThrow())
            genericJobs += 1
            multilineWorkerStartCount += 1
            workerPending("worker_started", genericJobs < CJGUI_STATIC_GENERIC_WORKER_SLOTS && pendingCount() < CJGUI_STATIC_WORKER_SLOTS)
        }
        if (status == CJGUI_ASYNC_MEASURE_DEFERRED_CAPACITY) { workerCapacity() }
        fail("layout_native_multiline_worker_unavailable")
    }

}

/// Internal ABI enum only. Style construction already normalizes to this
/// legacy modes and immutable font-resource generations share this value-only field.
func composableFontFamilyCode(fontFamily: String): UInt32 {
    let resource = cjguiFontResourceCode(fontFamily)
    if (resource >= 4u32) { return resource }
    if (fontFamily == "monospaced") {
        return 1u32
    }
    if (fontFamily == "system-italic") {
        return 2u32
    }
    if (fontFamily == "monospaced-italic") {
        return 3u32
    }
    return 0u32
}
