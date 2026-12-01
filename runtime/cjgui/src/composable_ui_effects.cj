package cjgui

import std.collection.*

/// One colour stop of a linear gradient. `position` is normalized to the
/// node's own box: 0 is the start edge along the gradient axis and 1 is the end
/// edge. The value is stored exactly as declared: a finite position outside
/// [0,1] is NOT clamped and a NaN/Infinity is NOT folded to 0. Either one is
/// refused by name through `rejectionReason`, and the owning style normalizes
/// the illegal gradient away instead of staging a rewritten declaration.
///
/// Stability: experimental.
public class CjguiComposableUiGradientStop {
    public let position: Float64
    public let color: CjguiComposableUiColor
    public init(position!: Float64, color!: CjguiComposableUiColor) {
        this.position = position
        this.color = color
    }
    /// `None` when the stop is legal; otherwise a stable, readable reason. The
    /// decision is the shared effect contract, so the generated token path and
    /// the handwritten constructor accept exactly the same values.
    public func rejectionReason(): ?String {
        return CjguiComposableUiEffectValidation.stopRejectionReason(this)
    }
}

/// A linear gradient declared in the node's own normalized box. Coordinates
/// are fractions in [0,1] (0,0 is the top-left and 1,1 the bottom-right), so
/// the effect is resolution independent and never a device-pixel value. A legal
/// gradient carries two to four stops; the count is admitted BEFORE the list is
/// sorted, so an over-long declaration is refused in O(n) and never truncated.
/// Only an admitted list is ordered (stable by position, equal positions keep
/// declaration order). Coordinates and positions are NOT clamped: an
/// out-of-range or non-finite value has a named rejection reason, and the
/// owning style normalizes it away rather than staging a rewritten declaration.
///
/// Stability: experimental.
public class CjguiComposableUiLinearGradient {
    public let startX: Float64
    public let startY: Float64
    public let endX: Float64
    public let endY: Float64
    public let stops: Array<CjguiComposableUiGradientStop>
    public init(startX!: Float64 = 0.0, startY!: Float64 = 0.5, endX!: Float64 = 1.0, endY!: Float64 = 0.5,
        stops!: Array<CjguiComposableUiGradientStop> = Array<CjguiComposableUiGradientStop>()) {
        this.startX = startX
        this.startY = startY
        this.endX = endX
        this.endY = endY
        // Admission first: the shared predicate checks the stop count and every
        // scalar before any ordering happens, so a declaration with more than
        // four stops is refused instead of sorted and truncated. An illegal
        // list is kept in declaration order for inspection; the style layer
        // normalizes it to None so the accepted scene never carries it.
        this.stops = if (CjguiComposableUiEffectValidation
            .gradientRejectionReason(startX, startY, endX, endY, stops)
            .isNone()) {
            CjguiComposableUiEffectValidation.orderAdmittedStops(stops)
        } else {
            stops
        }
    }
    /// `None` when the declaration is legal; otherwise a stable, readable
    /// reason naming the first failed admission rule.
    public func rejectionReason(): ?String {
        return CjguiComposableUiEffectValidation.gradientRejectionReason(this.startX, this.startY, this.endX, this.endY,
            this.stops)
    }
    public func isValid(): Bool {
        return rejectionReason().isNone()
    }
}

/// One stop of the P4 group's linear alpha mask. Position and alpha are both
/// normalized [0,1] values. Equal positions are retained in declaration order;
/// sampling exactly at a repeated position uses the final stop in that run.
///
/// Stability: experimental.
public class CjguiComposableUiAlphaMaskStop {
    public let position: Float64
    public let alpha: Float64

    public init(position!: Float64, alpha!: Float64) {
        this.position = position
        this.alpha = alpha
    }

    public func rejectionReason(): ?String {
        return CjguiComposableUiEffectValidation.alphaMaskStopRejectionReason(this)
    }
}

/// Group-local linear alpha mask. The normalized coordinates are measured in
/// the group's layout rectangle. Samples outside that rectangle are fully
/// transparent; inside it, the projected stop value holds the first/last alpha
/// beyond the stop range. Repeated positions are stable and exact samples use
/// the last declared stop at that position.
///
/// Stability: experimental.
public class CjguiComposableUiLinearAlphaMask {
    public let startX: Float64
    public let startY: Float64
    public let endX: Float64
    public let endY: Float64
    public let stops: Array<CjguiComposableUiAlphaMaskStop>

    public init(startX!: Float64 = 0.0, startY!: Float64 = 0.5, endX!: Float64 = 1.0, endY!: Float64 = 0.5,
        stops!: Array<CjguiComposableUiAlphaMaskStop> = Array<CjguiComposableUiAlphaMaskStop>()) {
        this.startX = startX
        this.startY = startY
        this.endX = endX
        this.endY = endY
        this.stops = if (CjguiComposableUiEffectValidation
            .alphaMaskRejectionReason(startX, startY, endX, endY, stops)
            .isNone()) {
            CjguiComposableUiEffectValidation.orderAdmittedAlphaMaskStops(stops)
        } else {
            stops
        }
    }

    public func rejectionReason(): ?String {
        return CjguiComposableUiEffectValidation.alphaMaskRejectionReason(this.startX, this.startY, this.endX,
            this.endY, this.stops)
    }

    public func isValid(): Bool {
        return rejectionReason().isNone()
    }

    /// Returns the mask alpha at a point in normalized group-local coordinates.
    /// The point is first projected onto the start/end vector, then interpolated
    /// between the admitted stops. A degenerate/invalid declaration is fail-closed.
    public func alphaAt(x: Float64, y: Float64): Float64 {
        if (rejectionReason().isSome() || !CjguiComposableUiEffectValidation.isFinite(x) ||
            !CjguiComposableUiEffectValidation.isFinite(y) || x < 0.0 || x > 1.0 || y < 0.0 || y > 1.0) {
            return 0.0
        }
        let dx = endX - startX
        let dy = endY - startY
        let projected = ((x - startX) * dx + (y - startY) * dy) / (dx * dx + dy * dy)
        var rightIndex: Int64 = 0
        while (rightIndex < stops.size && stops[rightIndex].position <= projected) {
            rightIndex += 1
        }
        if (rightIndex == 0) {
            return stops[0].alpha
        }
        if (rightIndex >= stops.size) {
            return stops[stops.size - 1].alpha
        }
        let left = stops[rightIndex - 1]
        let right = stops[rightIndex]
        let amount = (projected - left.position) / (right.position - left.position)
        return left.alpha + (right.alpha - left.alpha) * amount
    }
}

/// The public P4 effect declaration for one isolated UI subtree. Opacity is
/// applied once to the flattened subtree; blendMode is `normal` or `multiply`;
/// mask is an optional group-local linear alpha mask.
///
/// Stability: experimental.
public class CjguiComposableUiEffectGroup {
    public let opacity: Float64
    public let blendMode: String
    public let mask: ?CjguiComposableUiLinearAlphaMask
    /// Backdrop blur radius in logical points. Zero disables backdrop blur.
    /// The first experimental contract admits only 0..16 points.
    public let backdropBlurRadiusPoints: Int64
    /// Explicit behavior when blur cannot fit the backend resource budget.
    /// The initial contract supports only `unblurred`.
    public let backdropBlurFallback: String

    public init(opacity!: Float64 = 1.0, blendMode!: String = "normal",
        mask!: ?CjguiComposableUiLinearAlphaMask = None, backdropBlurRadiusPoints!: Int64 = 0,
        backdropBlurFallback!: String = "unblurred") {
        this.opacity = opacity
        this.blendMode = blendMode
        this.mask = mask
        this.backdropBlurRadiusPoints = backdropBlurRadiusPoints
        this.backdropBlurFallback = backdropBlurFallback
    }

    public func rejectionReason(): ?String {
        return CjguiComposableUiEffectValidation.effectGroupRejectionReason(this.opacity, this.blendMode, this.mask,
            this.backdropBlurRadiusPoints, this.backdropBlurFallback)
    }

    public func isValid(): Bool {
        return rejectionReason().isNone()
    }
}

/// A rectangular outer drop shadow, declared in logical points. It is a
/// paint-only effect: it never participates in layout, measurement or hit
/// testing, and its support domain is reported separately by
/// `CjguiComposableUiLayoutNode.effectOutputBounds`. Every scalar is stored as
/// declared and admitted against the published bounds (offset [-4096,4096],
/// blur [0,256], spread [0,128]); an out-of-range or non-finite value is refused
/// by name instead of being clamped and then declared legal.
///
/// Stability: experimental.
public class CjguiComposableUiShadowStyle {
    public let color: CjguiComposableUiColor
    public let offsetX: Int64
    public let offsetY: Int64
    public let blurRadius: Int64
    public let spread: Int64
    public init(color!: CjguiComposableUiColor = CjguiComposableUiColor(0.0, 0.0, 0.0, 0.35), offsetX!: Int64 = 0,
        offsetY!: Int64 = 2, blurRadius!: Int64 = 8, spread!: Int64 = 0) {
        this.color = color
        this.offsetX = offsetX
        this.offsetY = offsetY
        this.blurRadius = blurRadius
        this.spread = spread
    }
    /// `None` when the shadow is legal; otherwise a stable, readable reason.
    public func rejectionReason(): ?String {
        return CjguiComposableUiEffectValidation.shadowRejectionReason(this.color, this.offsetX, this.offsetY,
            this.blurRadius, this.spread)
    }
    public func isVisible(): Bool {
        return color.alpha > 0.0
    }
}

/// ONE shared admission contract for encoded effects. Handwritten construction,
/// generated tokens and discovery all consult these predicates and constants.
///
/// Admission rules (identical for handwritten values and generated tokens):
///  - a gradient carries 2..4 stops. Fewer than two or more than four is
///    refused by name; the list is NEVER truncated and is never sorted before
///    the count is admitted, so a 10,000-stop declaration costs one count check
///    and no per-stop rebuild.
///  - every coordinate (`startX/startY/endX/endY`) and every stop `position`
///    must be FINITE and inside [0,1]. Finite out-of-range values are NOT
///    clamped and NOT accepted: clamping would silently rewrite the author's
///    declaration. NaN and +/-Infinity are refused with a dedicated reason.
///  - a colour's four components must be finite (NaN/+/-Infinity refused);
///    finite values are stored exactly as declared. Alpha 0 is a legal fully
///    transparent colour and a legal invisible shadow.
///  - shadow scalars are logical points: offset in [-4096,4096], blur in
///    [0,256], spread in [0,128]. Out-of-range values are refused by name.
///  - a group mask carries 2..4 finite normalized positions/alpha stops, with
///    finite normalized coordinates and distinct start/end points. Count is
///    checked before stable ordering.
///  - `none` and the empty string mean "clear the effect"; an ABSENT property
///    means "inherit the base". The generated side applies that mapping before
///    it builds the style.
///
/// Stability: experimental.
public class CjguiComposableUiEffectValidation {
    public static let MIN_GRADIENT_STOPS: Int64 = 2
    public static let MAX_GRADIENT_STOPS: Int64 = 4
    public static let SHADOW_OFFSET_MIN: Int64 = -4096
    public static let SHADOW_OFFSET_MAX: Int64 = 4096
    public static let SHADOW_BLUR_MIN: Int64 = 0
    public static let SHADOW_BLUR_MAX: Int64 = 256
    public static let SHADOW_SPREAD_MIN: Int64 = 0
    public static let SHADOW_SPREAD_MAX: Int64 = 128
    public static let MIN_ALPHA_MASK_STOPS: Int64 = 2
    public static let MAX_ALPHA_MASK_STOPS: Int64 = 4

    // Published discovery vocabulary. Every string is space-free so it can ride
    // the one-line `PROPERTY` protocol unchanged; the encoder in the named-style
    // module produces exactly the grammar named here.
    public static let SHADOW_ENCODING: String = "offX,offY,blur,spread,#RRGGBBAA"
    public static let SHADOW_UNIT: String = "logical_points"
    public static let SHADOW_RANGE: String = "offset:-4096..4096,blur:0..256,spread:0..128"
    public static let GRADIENT_ENCODING: String = "sx,sy,ex,ey,pos:color|pos:color"
    // The normalized [0,1] value is the accepted semantic domain (what the
    // handwritten constructor and `rejectionReason` enforce); the wire token
    // carries the same value as an integer percent in 0..100.
    public static let GRADIENT_UNIT: String = "wire_percent_0..100,normalized_0..1"
    public static let GRADIENT_RANGE: String = "coordinate:0..1,position:0..1,stops:2..4"
    public static let EFFECT_GROUP_ENCODING: String = "opacityPercent,mode,maskOrNone(sx,sy,ex,ey,pos:alpha|...);blur=radiusPoints,unblurred"
    public static let EFFECT_GROUP_UNIT: String = "wire_percent_0..100,normalized_0..1,blur_radius_logical_points"
    public static let EFFECT_GROUP_RANGE: String = "opacity:0..1,blend:normal|multiply,mask_coordinate:0..1,mask_position:0..1,mask_alpha:0..1,mask_stops:2..4,target_edge:4096,target_pixels:4194304,total_budget_bytes:100663296,groups:16,depth:4,backdrop_blur_radius_points:0..16,backdrop_blur_fallback:unblurred"
    public static let EFFECT_NONE_SEMANTICS: String = "none_or_empty=clear,absent=inherit"
    public static let EFFECT_STABILITY: String = "experimental"
    public static let EFFECT_BACKEND_SUPPORT: String = "macos:supported,ohos:unpublished_snapshot"
    public static let EFFECT_GROUP_BACKEND_SUPPORT: String = "macos:supported,ohos:unpublished_snapshot;backdrop_blur=macos:experimental_supported,ohos:unpublished_snapshot"

    /// A finite float satisfies `value - value == 0`; NaN and both infinities
    /// produce NaN here, which is never equal to zero.
    public static func isFinite(value: Float64): Bool {
        return value - value == 0.0
    }

    public static func colorRejectionReason(color: CjguiComposableUiColor): ?String {
        if (!isFinite(color.red) || !isFinite(color.green) || !isFinite(color.blue) || !isFinite(color.alpha)) {
            return Some("color_component_not_finite")
        }
        return None
    }

    public static func stopRejectionReason(stop: CjguiComposableUiGradientStop): ?String {
        if (!isFinite(stop.position)) {
            return Some("gradient_stop_position_not_finite")
        }
        if (stop.position < 0.0 || stop.position > 1.0) {
            return Some("gradient_stop_position_out_of_range")
        }
        if (let Some(reason) <- colorRejectionReason(stop.color)) {
            return Some(reason)
        }
        return None
    }

    public static func gradientRejectionReason(startX: Float64, startY: Float64, endX: Float64, endY: Float64,
        stops: Array<CjguiComposableUiGradientStop>): ?String {
        // Count admission runs first and walks nothing: an over-long list is
        // refused before any ordering or allocation.
        if (stops.size < MIN_GRADIENT_STOPS) {
            return Some("gradient_stop_count_below_minimum")
        }
        if (stops.size > MAX_GRADIENT_STOPS) {
            return Some("gradient_stop_count_above_maximum")
        }
        for (coordinate in [startX, startY, endX, endY]) {
            if (!isFinite(coordinate)) {
                return Some("gradient_coordinate_not_finite")
            }
            if (coordinate < 0.0 || coordinate > 1.0) {
                return Some("gradient_coordinate_out_of_range")
            }
        }
        for (stop in stops) {
            if (let Some(reason) <- stopRejectionReason(stop)) {
                return Some(reason)
            }
        }
        return None
    }

    public static func alphaMaskStopRejectionReason(stop: CjguiComposableUiAlphaMaskStop): ?String {
        if (!isFinite(stop.position)) {
            return Some("effect_mask_stop_position_not_finite")
        }
        if (stop.position < 0.0 || stop.position > 1.0) {
            return Some("effect_mask_stop_position_out_of_range")
        }
        if (!isFinite(stop.alpha)) {
            return Some("effect_mask_stop_alpha_not_finite")
        }
        if (stop.alpha < 0.0 || stop.alpha > 1.0) {
            return Some("effect_mask_stop_alpha_out_of_range")
        }
        return None
    }

    public static func alphaMaskRejectionReason(startX: Float64, startY: Float64, endX: Float64, endY: Float64,
        stops: Array<CjguiComposableUiAlphaMaskStop>): ?String {
        // Bound work before scalar iteration and, in the constructor, before sorting.
        if (stops.size < MIN_ALPHA_MASK_STOPS) {
            return Some("effect_mask_stop_count_below_minimum")
        }
        if (stops.size > MAX_ALPHA_MASK_STOPS) {
            return Some("effect_mask_stop_count_above_maximum")
        }
        for (coordinate in [startX, startY, endX, endY]) {
            if (!isFinite(coordinate)) {
                return Some("effect_mask_coordinate_not_finite")
            }
            if (coordinate < 0.0 || coordinate > 1.0) {
                return Some("effect_mask_coordinate_out_of_range")
            }
        }
        if (startX == endX && startY == endY) {
            return Some("effect_mask_endpoints_coincident")
        }
        for (stop in stops) {
            if (let Some(reason) <- alphaMaskStopRejectionReason(stop)) {
                return Some(reason)
            }
        }
        return None
    }

    /// Stable insertion sort, called only after the 2..4 stop admission check.
    /// Equal positions keep declaration order so exact sampling can choose the
    /// final stop at that position deterministically.
    public static func orderAdmittedAlphaMaskStops(
        stops: Array<CjguiComposableUiAlphaMaskStop>): Array<CjguiComposableUiAlphaMaskStop> {
        var ordered = ArrayList<CjguiComposableUiAlphaMaskStop>()
        for (stop in stops) {
            let next = ArrayList<CjguiComposableUiAlphaMaskStop>()
            var inserted = false
            for (existing in ordered) {
                if (!inserted && stop.position < existing.position) {
                    next.add(stop)
                    inserted = true
                }
                next.add(existing)
            }
            if (!inserted) {
                next.add(stop)
            }
            ordered = next
        }
        return ordered.toArray()
    }

    public static func effectGroupRejectionReason(opacity: Float64, blendMode: String,
        mask: ?CjguiComposableUiLinearAlphaMask, backdropBlurRadiusPoints: Int64,
        backdropBlurFallback: String): ?String {
        if (!isFinite(opacity)) {
            return Some("effect_group_opacity_not_finite")
        }
        if (opacity < 0.0 || opacity > 1.0) {
            return Some("effect_group_opacity_out_of_range")
        }
        if (blendMode != "normal" && blendMode != "multiply") {
            return Some("effect_group_blend_mode_unsupported")
        }
        if (backdropBlurRadiusPoints < 0 || backdropBlurRadiusPoints > 16) {
            return Some("effect_group_backdrop_blur_radius_out_of_range")
        }
        if (backdropBlurFallback != "unblurred") {
            return Some("effect_group_backdrop_blur_fallback_unsupported")
        }
        if (let Some(value) <- mask) {
            if (let Some(reason) <- value.rejectionReason()) {
                return Some(reason)
            }
        }
        return None
    }

    public static func shadowRejectionReason(color: CjguiComposableUiColor, offsetX: Int64, offsetY: Int64,
        blurRadius: Int64, spread: Int64): ?String {
        if (let Some(reason) <- colorRejectionReason(color)) {
            return Some(reason)
        }
        if (offsetX < SHADOW_OFFSET_MIN || offsetX > SHADOW_OFFSET_MAX || offsetY < SHADOW_OFFSET_MIN || offsetY >
            SHADOW_OFFSET_MAX) {
            return Some("shadow_offset_out_of_range")
        }
        if (blurRadius < SHADOW_BLUR_MIN || blurRadius > SHADOW_BLUR_MAX) {
            return Some("shadow_blur_out_of_range")
        }
        if (spread < SHADOW_SPREAD_MIN || spread > SHADOW_SPREAD_MAX) {
            return Some("shadow_spread_out_of_range")
        }
        return None
    }

    /// Stable insertion sort by ascending position, applied ONLY after the stop
    /// count has been admitted. Equal positions keep declaration order so a
    /// sharp colour break is deterministic. The list is at most four entries
    /// here, so both the rebuild count and the total allocation are bounded.
    public static func orderAdmittedStops(stops: Array<CjguiComposableUiGradientStop>): Array<CjguiComposableUiGradientStop> {
        var ordered = ArrayList<CjguiComposableUiGradientStop>()
        for (stop in stops) {
            let next = ArrayList<CjguiComposableUiGradientStop>()
            var inserted = false
            var index: Int64 = 0
            while (index < ordered.size) {
                if (!inserted && stop.position < ordered[index].position) {
                    next.add(stop)
                    inserted = true
                }
                next.add(ordered[index])
                index += 1
            }
            if (!inserted) {
                next.add(stop)
            }
            ordered = next
        }
        return ordered.toArray()
    }
}

/// Window content background is a window-scoped declaration, never a node
/// effect. The system may vary its appearance with the environment. The
/// supported request is deliberately about purpose, not an AppKit material
/// enum or a blur radius; an unsupported backend keeps an opaque background.
public class CjguiWindowBackgroundPolicy {
    public static let OPAQUE: String = "opaque"
    public static let SYSTEM_CONTENT_AREA: String = "system_content_area"
    public static let STABILITY: String = "experimental"
    public static let BACKEND_SUPPORT: String = "macos:experimental_supported,ohos:unpublished_snapshot"

    public static func isValidToken(token: String): Bool {
        return token == OPAQUE || token == SYSTEM_CONTENT_AREA
    }
}

/// A named, stable reason for an effect declaration that the shared contract
/// refused. It is carried by the style itself so a handwritten candidate is
/// rejected BEFORE the accepted scene, with the same vocabulary the generated
/// token path uses (`shadow_value_invalid` / `gradient_value_invalid`) and a
/// protocol path pointing at the refused property (`/shadow` or `/gradient`).
/// Stability: experimental.
public class CjguiComposableUiEffectRejection {
    public let reason: String
    public let path: String

    public init(reason: String, path: String) {
        this.reason = reason
        this.path = path
    }
}

/// Per-corner radii in logical points. A corner is either declared or absent;
/// `None` on the style keeps the uniform `cornerRadius` declaration. Negative
/// input is clamped to zero, matching the uniform radius contract.
/// Stability: experimental.
public class CjguiComposableUiCornerRadii {
    public let topLeft: Int64
    public let topRight: Int64
    public let bottomRight: Int64
    public let bottomLeft: Int64

    public init(topLeft!: Int64 = 0, topRight!: Int64 = 0, bottomRight!: Int64 = 0, bottomLeft!: Int64 = 0) {
        this.topLeft = if (topLeft < 0) { 0 } else { topLeft }
        this.topRight = if (topRight < 0) { 0 } else { topRight }
        this.bottomRight = if (bottomRight < 0) { 0 } else { bottomRight }
        this.bottomLeft = if (bottomLeft < 0) { 0 } else { bottomLeft }
    }
}
