package cjgui

import std.collection.*
import std.time.*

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
    let measurement: CjguiComposableUiTextMeasurement
    init(value: String, fontSize: Float64, fontWeight: Int64, fontFamily: String, letterSpacing: Float64,
        lineHeight: Float64, maximumWidth: Int64, queryKind: Int64,
        measurement: CjguiComposableUiTextMeasurement, runsKey!: String = "") {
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
    }
    func matches(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64, queryKind: Int64, runsKey!: String = ""): Bool {
        return this.runsKey == runsKey && this.queryKind == queryKind && this.value == value && this.fontSize == style.fontSize &&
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
    private var cache: ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>
    // A complete static layout can have a working set larger than the short
    // LRU. Keep one finished pass of scalar facts for the next preparation.
    private var completedLayoutMeasurements = ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>()
    private var lastMeasurementStatus: Int32
    private var measurementPassNativeElapsedMsValue: Int64
    private var measurementPassNativeCallCountValue: Int64
    private var measurementPassCacheHitCountValue: Int64 = 0
    private var measurementPassCacheEvictionCountValue: Int64 = 0
    private var measurementEnvironmentResizeVersion: UInt64 = UInt64.Max
    init(session: UInt64) {
        this.session = session
        this.fallback = CjguiComposableUiFallbackTextMeasurer()
        this.cache = ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>()
        this.lastMeasurementStatus = CJGUI_INTERNAL_RENDERER_OK
        this.measurementPassNativeElapsedMsValue = 0
        this.measurementPassNativeCallCountValue = 0
    }
    /// Session identity binds cross-pass geometry to the native font service.
    /// `CjguiComposableUiWindow` drops its per-session cache before any
    /// viewport/backing-scale generation can reuse same-point measurements.
    public func layoutMeasurementEnvironmentKey(): String {
        return "cjgui-native-text-session-${session}-resize-${measurementEnvironmentResizeVersion}-multiline-natural-height-v1"
    }
    // Only the window passes the actual native viewport generation. Point
    // bounds can stay equal while a backing/font environment changes.
    func useMeasurementEnvironment(resizeVersion: UInt64): Unit {
        if (measurementEnvironmentResizeVersion != resizeVersion) {
            cache.clear()
            completedLayoutMeasurements.clear()
            measurementEnvironmentResizeVersion = resizeVersion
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
    func measurementCacheEntryCount(): Int64 { return cache.size }

    func completedLayoutMeasurement(value: String, style: CjguiComposableUiStyle,
        width: Int64, kind: Int64, runsKey!: String = ""): ?CjguiComposableUiTextMeasurement {
        for (entry in completedLayoutMeasurements) {
            if (entry.matches(value, style, width, kind, runsKey: runsKey)) {
                return Some(entry.measurement)
            }
        }
        return None
    }

    func retainCompletedLayoutMeasurements(entries: ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>,
        keyBytes: Int64, expectedEnvironment: String): Unit {
        if (expectedEnvironment == layoutMeasurementEnvironmentKey() &&
            entries.size <= CJGUI_STATIC_MEASUREMENT_ENTRY_LIMIT &&
            keyBytes <= CJGUI_STATIC_MEASUREMENT_KEY_BYTE_LIMIT) {
            completedLayoutMeasurements = ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>(entries)
        }
    }

    func cachedMeasurement(value: String, style: CjguiComposableUiStyle,
        width: Int64, kind: Int64, runsKey!: String = ""): ?CjguiComposableUiTextMeasurement {
        var index: Int64 = 0
        while (index < cache.size) {
            let entry = cache[index]
            if (entry.matches(value, style, width, kind, runsKey: runsKey)) {
                // A hit is actual reuse of a successful query from this
                // session/font environment. Retain its recent position so a
                // single changing status label cannot evict the whole pass.
                if (index != cache.size - 1) {
                    cache.remove(at: index)
                    cache.add(entry)
                }
                measurementPassCacheHitCountValue += 1
                return Some(entry.measurement)
            }
            index += 1
        }
        return None
    }

    private func retainMeasurement(entry: CjguiInternalRendererTextMeasurementCacheEntry): Unit {
        // Keep the same 128-entry bound; retire only the least recently used
        // successful scalar result. Window environment changes still replace
        // this entire session measurer through the existing invalidation path.
        if (cache.size >= 128) {
            cache.remove(at: 0)
            measurementPassCacheEvictionCountValue += 1
        }
        cache.add(entry)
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
                    style.letterSpacing, style.lineHeight, width, kind, measured, runsKey: runsKey))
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
                result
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
                result, runsKey: key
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
                style.letterSpacing, style.lineHeight, contentWidth, 1, result))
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
    init(capacity: Bool) {
        super(if (capacity) { "layout_measurement_worker_capacity" } else {
            "layout_measurement_worker_pending"
        })
        this.capacity = capacity
    }
}

class CjguiLayoutPreparationFailure <: Exception {
    init(reason: String) { super(reason) }
}

class CjguiPreparedStaticTextMeasurer <: CjguiComposableUiTextMeasurer & CjguiComposableUiStyledTextMeasurer & CjguiComposableUiMultilineNaturalHeightMeasurer & CjguiComposableUiLayoutMeasurementEnvironment & CjguiComposableUiLayoutPacer {
    private let base: CjguiInternalRendererTextMeasurer
    private let budget: CjguiOwnerTurnBudget
    private let environment: String
    private let pins = ArrayList<CjguiInternalRendererTextMeasurementCacheEntry>()
    private var keyBytes: Int64 = 0
    private var failure: String = "none"
    private let maximumEntries: Int64
    private let maximumBytes: Int64
    private var pendingMultiline: ?CjguiAsyncMultilineHeightJob = None
    private var pendingTextMetrics: ?CjguiAsyncTextMetricsJob = None
    private var multilineWorkerStartCount: Int64 = 0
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
    func rememberCompletedLayoutMeasurements(): Unit {
        base.retainCompletedLayoutMeasurements(pins, keyBytes, environment)
    }
    func release(): Unit {
        if (let Some(job) <- pendingMultiline) {
            job.release(false)
        }
        if (let Some(job) <- pendingTextMetrics) {
            job.release(false)
        }
        pendingMultiline = None
        pendingTextMetrics = None
        pins.clear()
        keyBytes = 0
    }
    /// Poll before a new clone/layout pass. A pending worker must not force
    /// repeated owner-side tree traversal, and cancellation releases its job.
    func pollPendingMultiline(): Bool {
        if (let Some(textJob) <- pendingTextMetrics) {
            let (status, measured, _) = textJob.poll()
            if (status == CJGUI_ASYNC_MEASURE_PENDING) {
                return false
            }
            pendingTextMetrics = None
            textJob.release(status == CJGUI_ASYNC_MEASURE_READY)
            if (status != CJGUI_ASYNC_MEASURE_READY || measured.lineHeight <= 0) {
                fail("layout_native_text_worker_failed")
            }
            if (!base.retainPreparedMeasurement(textJob.value, textJob.style, textJob.maximumWidth, if (textJob.runsKey.isEmpty()) { 0 } else { 2 }, measured,
                environment, runsKey: textJob.runsKey)) {
                fail("layout_measurement_environment_changed")
            }
            let _ = pin(textJob.value, textJob.style, textJob.maximumWidth, if (textJob.runsKey.isEmpty()) { 0 } else { 2 }, measured, runsKey: textJob.runsKey)
        }
        let job = match (pendingMultiline) {
            case Some(value) => value
            case None => return true
        }
        let (status, height, _) = job.poll()
        if (status == CJGUI_ASYNC_MEASURE_PENDING) {
            return false
        }
        pendingMultiline = None
        job.release(status == CJGUI_ASYNC_MEASURE_READY)
        if (status != CJGUI_ASYNC_MEASURE_READY || height <= 0) {
            fail("layout_native_multiline_worker_failed")
        }
        let measured = CjguiComposableUiTextMeasurement(0, height, 1, 0)
        if (!base.retainPreparedMeasurement(job.value, job.style, job.contentWidth, 1, measured, environment)) {
            fail("layout_measurement_environment_changed")
        }
        let _ = pin(job.value, job.style, job.contentWidth, 1, measured)
        return true
    }
    private func checkpoint(cold: Bool): Unit {
        if (failure != "none") {
            throw CjguiLayoutPreparationFailure(failure)
        }
        if (base.layoutMeasurementEnvironmentKey() != environment) {
            fail("layout_measurement_environment_changed")
        }
        // The native call is indivisible. Reserve includes return/cleanup and
        // other owner work; it is admission, not a worst-case timing claim.
        if (!budget.admits(if (cold) {
            4000
        } else {
            1000
        })) {
            throw CjguiLayoutMeasurementNeedBudget()
        }
    }
    private func fail(reason: String): Nothing {
        failure = reason
        throw CjguiLayoutPreparationFailure(reason)
    }
    private func lookup(value: String, style: CjguiComposableUiStyle, width: Int64, kind: Int64, runsKey!: String = ""): ?CjguiComposableUiTextMeasurement {
        checkpoint(false)
        for (entry in pins) {
            if (entry.matches(value, style, width, kind, runsKey: runsKey)) {
                return Some(entry.measurement)
            }
        }
        if (let Some(found) <- base.completedLayoutMeasurement(value, style, width, kind, runsKey: runsKey)) {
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
        pins.add(
            CjguiInternalRendererTextMeasurementCacheEntry(value, style.fontSize, style.fontWeight, style.fontFamily,
                style.letterSpacing, style.lineHeight, width, kind, measured, runsKey: runsKey))
        keyBytes += bytes
        return measured
    }
    public func measure(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        if (let Some(found) <- lookup(value, style, maximumWidth, 0)) {
            return found
        }
        if (let Some(found) <- base.cachedMeasurement(value, style, maximumWidth, 0)) {
            return pin(value, style, maximumWidth, 0, found)
        }
        // Every cold metrics miss uses the existing copied-font worker.
        // Short labels can also block indivisibly in native font fallback.
            if (let Some(job) <- pendingTextMetrics) {
                if (!job.matches(value, style, maximumWidth)) {
                    fail("layout_text_worker_identity_changed")
                }
                throw CjguiLayoutMeasurementNeedWorker(false)
            }
            if (pendingMultiline.isSome()) {
                fail("layout_worker_kind_changed")
            }
            checkpoint(true)
            let (status, started) = beginCjguiAsyncTextMetrics(value, style, maximumWidth)
            if (status == CJGUI_ASYNC_MEASURE_STARTED && started.isSome()) {
                pendingTextMetrics = started
                multilineWorkerStartCount += 1
                throw CjguiLayoutMeasurementNeedWorker(false)
            }
            if (status == CJGUI_ASYNC_MEASURE_DEFERRED_CAPACITY) {
                throw CjguiLayoutMeasurementNeedWorker(true)
            }
        fail("layout_native_text_worker_unavailable")
    }
    public func measureStyled(value: String, style: CjguiComposableUiStyle,
        runs: Array<CjguiComposableUiTextStyleRun>, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        let key = cjguiTextRunsGeometryKey(style, runs)
        if (let Some(found) <- lookup(value, style, maximumWidth, 2, runsKey: key)) { return found }
        if (let Some(found) <- base.cachedMeasurement(value, style, maximumWidth, 2, runsKey: key)) {
            return pin(value, style, maximumWidth, 2, found, runsKey: key)
        }
            if (let Some(job) <- pendingTextMetrics) {
                if (!job.matches(value, style, maximumWidth, runsKey: key)) { fail("layout_styled_worker_identity_changed") }
                throw CjguiLayoutMeasurementNeedWorker(false)
            }
            if (pendingMultiline.isSome()) { fail("layout_worker_kind_changed") }
            checkpoint(true)
            let (status, started) = beginCjguiAsyncStyledTextMetrics(value, style, runs, maximumWidth)
            if (status == CJGUI_ASYNC_MEASURE_STARTED && started.isSome()) {
                pendingTextMetrics = started
                multilineWorkerStartCount += 1
                throw CjguiLayoutMeasurementNeedWorker(false)
            }
            if (status == CJGUI_ASYNC_MEASURE_DEFERRED_CAPACITY) { throw CjguiLayoutMeasurementNeedWorker(true) }
        fail("layout_native_styled_worker_unavailable")
    }
    public func multilineNaturalContentHeight(value: String, style: CjguiComposableUiStyle, contentWidth: Int64): ?Int64 {
        if (let Some(found) <- lookup(value, style, contentWidth, 1)) {
            return Some(found.height)
        }
        if (let Some(found) <- base.cachedMeasurement(value, style, contentWidth, 1)) {
            return Some(pin(value, style, contentWidth, 1, found).height)
        }
        if (let Some(job) <- pendingMultiline) {
            if (!job.matches(value, style, contentWidth)) {
                fail("layout_multiline_worker_identity_changed")
            }
            throw CjguiLayoutMeasurementNeedWorker(false)
        }
        checkpoint(true)
        let (status, started) = beginCjguiAsyncMultilineHeight(value, style, contentWidth)
        if (status == CJGUI_ASYNC_MEASURE_STARTED && started.isSome()) {
            pendingMultiline = started
            multilineWorkerStartCount += 1
            throw CjguiLayoutMeasurementNeedWorker(false)
        }
        if (status == CJGUI_ASYNC_MEASURE_DEFERRED_CAPACITY) {
            throw CjguiLayoutMeasurementNeedWorker(true)
        }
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
