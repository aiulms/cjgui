package cjgui


/// Normal macOS window consuming only Cangjie-computed generic scene nodes.
/// The native bridge sees neither consumer field names nor business command
/// branches; it receives copied geometry/style/semantics and returns a
/// bounded FIFO event with the rendered projection version.
/// Projects a style's optional paint effects onto the flat native node
/// contract. Both staging paths (normal and interaction-only) build this one
/// projection so they send identical bytes; a default style projects to
/// all-zero fields, which is exactly the native "no effect" path. This is a
/// pure projection of accepted style data and performs no layout or
/// measurement work.
class CjguiComposableUiNativeEffectProjection {
    let shadowPresent: UInt32
    let shadowOffsetX: Float64
    let shadowOffsetY: Float64
    let shadowBlurRadius: Float64
    let shadowSpread: Float64
    let shadowRed: Float64
    let shadowGreen: Float64
    let shadowBlue: Float64
    let shadowAlpha: Float64
    let gradientPresent: UInt32
    let gradientStopCount: UInt32
    let gradientStartX: Float64
    let gradientStartY: Float64
    let gradientEndX: Float64
    let gradientEndY: Float64
    let gradientStop0Position: Float64
    let gradientStop0Red: Float64
    let gradientStop0Green: Float64
    let gradientStop0Blue: Float64
    let gradientStop0Alpha: Float64
    let gradientStop1Position: Float64
    let gradientStop1Red: Float64
    let gradientStop1Green: Float64
    let gradientStop1Blue: Float64
    let gradientStop1Alpha: Float64
    let gradientStop2Position: Float64
    let gradientStop2Red: Float64
    let gradientStop2Green: Float64
    let gradientStop2Blue: Float64
    let gradientStop2Alpha: Float64
    let gradientStop3Position: Float64
    let gradientStop3Red: Float64
    let gradientStop3Green: Float64
    let gradientStop3Blue: Float64
    let gradientStop3Alpha: Float64
    let effectGroupPresent: UInt32
    let effectGroupOpacity: Float64
    let effectGroupBlendMode: UInt32
    let effectMaskPresent: UInt32
    let effectMaskStopCount: UInt32
    let effectMaskStartX: Float64
    let effectMaskStartY: Float64
    let effectMaskEndX: Float64
    let effectMaskEndY: Float64
    let effectMaskStop0Position: Float64
    let effectMaskStop0Alpha: Float64
    let effectMaskStop1Position: Float64
    let effectMaskStop1Alpha: Float64
    let effectMaskStop2Position: Float64
    let effectMaskStop2Alpha: Float64
    let effectMaskStop3Position: Float64
    let effectMaskStop3Alpha: Float64
    let effectBackdropBlurRadiusPoints: UInt32
    let effectBackdropBlurFallback: UInt32
    // Backfilled typography / per-corner ABI fields. The main-tree renderers
    // carry them without painting yet; keeping the projection in one place
    // prevents the three node-construction sites from drifting apart.
    let letterSpacing: Float64
    let lineHeightPoints: Float64
    let maxLines: UInt32
    let ellipsisEnabled: UInt32
    let cornerRadiiPresent: UInt32
    let cornerTopLeft: Float64
    let cornerTopRight: Float64
    let cornerBottomRight: Float64
    let cornerBottomLeft: Float64
    // Resolved sibling paint rank. The shared layout already emitted the
    // scene array in zIndex order; native draws and hit-tests in array order
    // and must not sort again (that would reorder effect-group intervals).
    let zIndex: Int64
    // Paint-only rotation around this node's own centre; layout and hit
    // testing stay on the unrotated rectangle.
    let rotateDegrees: Float64
    // Monochrome image tint. alpha 0 keeps the sampled pixels untouched
    // (the ABI's absent sentinel); only image nodes consult these values.
    let iconTintRed: Float64
    let iconTintGreen: Float64
    let iconTintBlue: Float64
    let iconTintAlpha: Float64
    init(style: CjguiComposableUiStyle) {
        var shadowPresentValue: UInt32 = 0u32
        var shadowOffsetXValue: Float64 = 0.0
        var shadowOffsetYValue: Float64 = 0.0
        var shadowBlurRadiusValue: Float64 = 0.0
        var shadowSpreadValue: Float64 = 0.0
        var shadowRedValue: Float64 = 0.0
        var shadowGreenValue: Float64 = 0.0
        var shadowBlueValue: Float64 = 0.0
        var shadowAlphaValue: Float64 = 0.0
        if (let Some(shadow) <- style.shadow) {
            if (shadow.isVisible()) {
                shadowPresentValue = 1u32
                shadowOffsetXValue = Float64(shadow.offsetX)
                shadowOffsetYValue = Float64(shadow.offsetY)
                shadowBlurRadiusValue = Float64(shadow.blurRadius)
                shadowSpreadValue = Float64(shadow.spread)
                shadowRedValue = shadow.color.red
                shadowGreenValue = shadow.color.green
                shadowBlueValue = shadow.color.blue
                shadowAlphaValue = shadow.color.alpha
            }
        }
        this.shadowPresent = shadowPresentValue
        this.shadowOffsetX = shadowOffsetXValue
        this.shadowOffsetY = shadowOffsetYValue
        this.shadowBlurRadius = shadowBlurRadiusValue
        this.shadowSpread = shadowSpreadValue
        this.shadowRed = shadowRedValue
        this.shadowGreen = shadowGreenValue
        this.shadowBlue = shadowBlueValue
        this.shadowAlpha = shadowAlphaValue
        var gradientPresentValue: UInt32 = 0u32
        var gradientStopCountValue: UInt32 = 0u32
        var gradientStartXValue: Float64 = 0.0
        var gradientStartYValue: Float64 = 0.0
        var gradientEndXValue: Float64 = 0.0
        var gradientEndYValue: Float64 = 0.0
        let stopPositions: Array<Float64> = [0.0, 0.0, 0.0, 0.0]
        let stopReds: Array<Float64> = [0.0, 0.0, 0.0, 0.0]
        let stopGreens: Array<Float64> = [0.0, 0.0, 0.0, 0.0]
        let stopBlues: Array<Float64> = [0.0, 0.0, 0.0, 0.0]
        let stopAlphas: Array<Float64> = [0.0, 0.0, 0.0, 0.0]
        if (let Some(gradient) <- style.gradient) {
            if (gradient.isValid()) {
                gradientPresentValue = 1u32
                gradientStopCountValue = UInt32(gradient.stops.size)
                gradientStartXValue = gradient.startX
                gradientStartYValue = gradient.startY
                gradientEndXValue = gradient.endX
                gradientEndYValue = gradient.endY
                var stopIndex: Int64 = 0
                while (stopIndex < gradient.stops.size && stopIndex < 4) {
                    stopPositions[stopIndex] = gradient.stops[stopIndex].position
                    stopReds[stopIndex] = gradient.stops[stopIndex].color.red
                    stopGreens[stopIndex] = gradient.stops[stopIndex].color.green
                    stopBlues[stopIndex] = gradient.stops[stopIndex].color.blue
                    stopAlphas[stopIndex] = gradient.stops[stopIndex].color.alpha
                    stopIndex += 1
                }
                // Unused slots repeat the last real stop, so a consumer that
                // ignores `gradientStopCount` still interpolates a stable end
                // instead of falling through to transparent black.
                var fillIndex = stopIndex
                while (fillIndex < 4 && stopIndex > 0) {
                    stopPositions[fillIndex] = stopPositions[stopIndex - 1]
                    stopReds[fillIndex] = stopReds[stopIndex - 1]
                    stopGreens[fillIndex] = stopGreens[stopIndex - 1]
                    stopBlues[fillIndex] = stopBlues[stopIndex - 1]
                    stopAlphas[fillIndex] = stopAlphas[stopIndex - 1]
                    fillIndex += 1
                }
            }
        }
        this.gradientPresent = gradientPresentValue
        this.gradientStopCount = gradientStopCountValue
        this.gradientStartX = gradientStartXValue
        this.gradientStartY = gradientStartYValue
        this.gradientEndX = gradientEndXValue
        this.gradientEndY = gradientEndYValue
        this.gradientStop0Position = stopPositions[0]
        this.gradientStop0Red = stopReds[0]
        this.gradientStop0Green = stopGreens[0]
        this.gradientStop0Blue = stopBlues[0]
        this.gradientStop0Alpha = stopAlphas[0]
        this.gradientStop1Position = stopPositions[1]
        this.gradientStop1Red = stopReds[1]
        this.gradientStop1Green = stopGreens[1]
        this.gradientStop1Blue = stopBlues[1]
        this.gradientStop1Alpha = stopAlphas[1]
        this.gradientStop2Position = stopPositions[2]
        this.gradientStop2Red = stopReds[2]
        this.gradientStop2Green = stopGreens[2]
        this.gradientStop2Blue = stopBlues[2]
        this.gradientStop2Alpha = stopAlphas[2]
        this.gradientStop3Position = stopPositions[3]
        this.gradientStop3Red = stopReds[3]
        this.gradientStop3Green = stopGreens[3]
        this.gradientStop3Blue = stopBlues[3]
        this.gradientStop3Alpha = stopAlphas[3]
        var groupPresent: UInt32 = 0u32
        var groupOpacity: Float64 = 1.0
        var groupBlendMode: UInt32 = 0u32
        var maskPresent: UInt32 = 0u32
        var maskStopCount: UInt32 = 0u32
        var maskStartX: Float64 = 0.0
        var maskStartY: Float64 = 0.0
        var maskEndX: Float64 = 0.0
        var maskEndY: Float64 = 0.0
        let maskPositions: Array<Float64> = [0.0, 0.0, 0.0, 0.0]
        let maskAlphas: Array<Float64> = [0.0, 0.0, 0.0, 0.0]
        var backdropBlurRadiusPoints: UInt32 = 0u32
        // Fallback code 0 represents the explicit public `unblurred` policy.
        let backdropBlurFallback: UInt32 = 0u32
        if (let Some(group) <- style.effectGroup) {
            groupPresent = 1u32
            groupOpacity = group.opacity
            groupBlendMode = if (group.blendMode == "multiply") { 1u32 } else { 0u32 }
            backdropBlurRadiusPoints = UInt32(group.backdropBlurRadiusPoints)
            if (let Some(mask) <- group.mask) {
                maskPresent = 1u32
                maskStopCount = UInt32(mask.stops.size)
                maskStartX = mask.startX
                maskStartY = mask.startY
                maskEndX = mask.endX
                maskEndY = mask.endY
                var maskIndex: Int64 = 0
                while (maskIndex < mask.stops.size && maskIndex < 4) {
                    maskPositions[maskIndex] = mask.stops[maskIndex].position
                    maskAlphas[maskIndex] = mask.stops[maskIndex].alpha
                    maskIndex += 1
                }
            }
        }
        this.effectGroupPresent = groupPresent
        this.effectGroupOpacity = groupOpacity
        this.effectGroupBlendMode = groupBlendMode
        this.effectMaskPresent = maskPresent
        this.effectMaskStopCount = maskStopCount
        this.effectMaskStartX = maskStartX
        this.effectMaskStartY = maskStartY
        this.effectMaskEndX = maskEndX
        this.effectMaskEndY = maskEndY
        this.effectMaskStop0Position = maskPositions[0]
        this.effectMaskStop0Alpha = maskAlphas[0]
        this.effectMaskStop1Position = maskPositions[1]
        this.effectMaskStop1Alpha = maskAlphas[1]
        this.effectMaskStop2Position = maskPositions[2]
        this.effectMaskStop2Alpha = maskAlphas[2]
        this.effectMaskStop3Position = maskPositions[3]
        this.effectMaskStop3Alpha = maskAlphas[3]
        this.effectBackdropBlurRadiusPoints = backdropBlurRadiusPoints
        this.effectBackdropBlurFallback = backdropBlurFallback
        this.letterSpacing = style.letterSpacing
        this.lineHeightPoints = style.lineHeight
        this.maxLines = UInt32(style.textMaxLines)
        this.ellipsisEnabled = if (style.textOverflow == "ellipsis") { 1u32 } else { 0u32 }
        let (radiiPresent, radiiTopLeft, radiiTopRight, radiiBottomRight, radiiBottomLeft) =
            match (style.cornerRadii) {
                case Some(value) => (1u32, value.topLeft, value.topRight, value.bottomRight, value.bottomLeft)
                case None => (0u32, style.cornerRadius, style.cornerRadius, style.cornerRadius, style.cornerRadius)
            }
        this.cornerRadiiPresent = radiiPresent
        this.cornerTopLeft = Float64(radiiTopLeft)
        this.cornerTopRight = Float64(radiiTopRight)
        this.cornerBottomRight = Float64(radiiBottomRight)
        this.cornerBottomLeft = Float64(radiiBottomLeft)
        this.zIndex = style.zIndex
        this.rotateDegrees = style.rotateDegrees
        var iconTintRedValue: Float64 = 0.0
        var iconTintGreenValue: Float64 = 0.0
        var iconTintBlueValue: Float64 = 0.0
        var iconTintAlphaValue: Float64 = 0.0
        if (let Some(tint) <- style.iconTint) {
            iconTintRedValue = tint.red
            iconTintGreenValue = tint.green
            iconTintBlueValue = tint.blue
            iconTintAlphaValue = tint.alpha
        }
        this.iconTintRed = iconTintRedValue
        this.iconTintGreen = iconTintGreenValue
        this.iconTintBlue = iconTintBlueValue
        this.iconTintAlpha = iconTintAlphaValue
    }
}

/// One post-layout translation target for a batched animation request.
/// Experimental: the geometry target picture is validated once for the whole
/// batch, while each key keeps its accepted binding identity.
public class CjguiComposableUiTranslationRequest {
    public let identityKey: String
    public let x: Float64
    public let y: Float64
    public init(identityKey: String, x: Float64, y: Float64) {
        this.identityKey = identityKey
        this.x = x
        this.y = y
    }
}
