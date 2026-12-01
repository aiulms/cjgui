package cjgui


public class CjguiComposableUiStyle {
    public let background: CjguiComposableUiColor
    public let border: CjguiComposableUiColor
    public let textColor: CjguiComposableUiColor
    public let padding: Int64
    public let gap: Int64
    public let fixedWidth: Int64
    public let fixedHeight: Int64
    public let growX: Int64
    public let growY: Int64
    public let borderWidth: Int64
    /// Rounded corners are declarative geometry in logical points.  The
    /// renderer clamps this to the resolved box; it is never an AppKit view
    /// property or a platform-specific control skin.
    public let cornerRadius: Int64
    /// Optional per-corner override of `cornerRadius`. `None` keeps the
    /// uniform declaration; when present the four values replace it for the
    /// box, its inherited clip and hit geometry alike. Experimental: main-tree
    /// backends currently carry the field without painting per-corner radii.
    public let cornerRadii: ?CjguiComposableUiCornerRadii
    /// When set, children inherit this component's padded content clip.  The
    /// scene carries both the rectangular bounds and its corner radius so
    /// Metal, hit testing and accessibility resolve one projection.
    public let clipsContent: Bool
    /// Opt a non-input node into pointer delivery. A read-only presentation
    /// surface (the editor's visual mode) needs click coordinates but must not be
    /// an editable text target; without this a plain TEXT node receives no
    /// pointer event at all.
    public let pointerInteractive: Bool
    /// Points, not device pixels. The same declared font is supplied to the
    /// production AppKit measurer and draw layer.
    public let fontSize: Float64
    public let fontWeight: Int64
    /// Read-only TEXT/button labels: 0 is unlimited, otherwise at most this many lines.
    /// `ellipsis` with zero lines means a single line. The full value and semantics stay intact.
    /// Experimental: macOS rendering; other backends retain legacy painting.
    public let textMaxLines: Int64
    public let textOverflow: String
    /// Extra advance between characters in logical points. The admitted range
    /// is (-1000, 1000); anything outside it normalizes to 0 (inherited
    /// default), matching the OHOS snapshot contract. Text shaping applies the
    /// advance; the business string is never padded or rewritten.
    public let letterSpacing: Float64
    /// Explicit line height in logical points. 0 keeps the font's natural
    /// line height; the admitted range is (0, 1000). Mac consumes absolute
    /// paragraph height. A backend needing a multiplier converts at its bridge.
    public let lineHeight: Float64
    /// Deliberately small cross-platform font descriptor. Unknown requested
    /// names are normalized to the system family before the native boundary.
    public let fontFamily: String
    public let minWidth: Int64
    public let maxWidth: Int64
    public let idealWidth: Int64
    public let minHeight: Int64
    public let maxHeight: Int64
    public let idealHeight: Int64
    public let alignX: Int64
    public let alignY: Int64
    /// Placement of a button's own text inside its content box. This is not
    /// the node's `alignX`/`alignY` (those place the node itself). Defaults
    /// keep the legacy top/start text position; action recipes opt in to
    /// centered content without moving the control or its hit area.
    public let contentAlignX: Int64
    public let contentAlignY: Int64
    /// Post-layout translation of this node's whole subtree, in logical
    /// points. Applied after the parent assigns the rect and before children
    /// are laid out, so descendants, hit testing and clipping follow the same
    /// displacement while sibling flow is unchanged (pure translation, no
    /// reflow). Granularity is the framework's integer geometry: fractional
    /// intent rounds at the same boundary as every other laid-out rect.
    public let offsetX: Int64
    public let offsetY: Int64
    /// Post-layout subtree translation in logical points. Unlike offsetX/Y,
    /// these values never enter integer layout or sibling flow.
    public let translateX: Float64
    public let translateY: Float64
    /// Paint-only scale around this node's own centre. Layout, ancestor
    /// clipping and hit testing keep the unscaled rectangle; only this node's
    /// own paint scales, never its children. Values must be finite and > 0;
    /// invalid declarations normalize to 1.0. The initial admitted range is
    /// (0, 16]. Backends that carry but do not paint this value stay unscaled.
    public let scaleX: Float64
    public let scaleY: Float64
    /// Declare that wheel gestures over this node (or any of its content) are
    /// routed to it even though it is not a SCROLL_AREA. A plain container
    /// with this flag receives the same SCROLL intent as a scroll area; when
    /// a scroll viewport is bound the framework applies the step itself, and
    /// the intent always reaches the controller either way.
    public let wheelScrollable: Bool
    /// Vertical placement of a scroll area's content when that content is
    /// SHORTER than the viewport: START keeps the legacy top anchoring,
    /// CENTER/END place the natural content block in the middle or at the
    /// bottom of the viewport. Taller-than-viewport content keeps the scroll
    /// contract (top anchoring minus offset); the anchor only resolves the
    /// "fits with room to spare" case.
    public let scrollContentAlignY: Int64
    /// Optional outer drop shadow. `None` and an invisible shadow both mean
    /// "draw nothing"; the constructor normalizes an invisible declaration to
    /// `None` so no accepted style carries a shadow that cannot be seen.
    public let shadow: ?CjguiComposableUiShadowStyle
    /// Optional linear gradient. When valid it replaces the flat `background`
    /// fill; an invalid declaration (fewer than two stops) is normalized to
    /// `None` rather than producing an illegal scene.
    public let gradient: ?CjguiComposableUiLinearGradient
    /// Optional isolated subtree effect. It is a declaration carried with this
    /// style; layout and input geometry remain unchanged.
    ///
    /// Stability: experimental.
    public let effectGroup: ?CjguiComposableUiEffectGroup
    /// A named rejection for an effect declaration that was refused by the
    /// shared contract. `None` means both declarations were legal (or absent),
    /// so the style is safe to accept. A non-None value lets the window refuse
    /// the WHOLE candidate before the accepted scene, instead of silently
    /// dropping the effect. Copied through by the style-composition helpers so
    /// the reason cannot be lost on the way to consumption.
    public let effectRejection: ?CjguiComposableUiEffectRejection
    /// Paint-order rank among siblings, resolved by the shared layout engine.
    /// It never changes geometry. Sibling subtrees are stable-sorted by this
    /// value before the scene is published; equal values keep authored order.
    /// An `effectGroup` subtree moves as one block, so its array interval is
    /// never split. Custom-layout containers (tabs, split view, layer host)
    /// keep their authored order. Experimental: experimental backends carry
    /// the resolved order through the scene array and do not re-sort.
    public let zIndex: Int64
    /// Paint-only rotation in degrees around this node's own centre. Positive
    /// values turn clockwise in screen space. Layout, ancestor clipping and
    /// hit testing keep the unrotated rectangle (the accepted approximation);
    /// only this node's own paint turns, never its children. Backends that
    /// carry the field without painting it leave the node axis-aligned.
    public let rotateDegrees: Float64
    /// Optional monochrome tint for image content. `None` keeps the source
    /// pixels untouched, which is also the default. When present, every
    /// sampled RGB channel is multiplied by the tint's RGB and the sampled
    /// alpha by the tint alpha. Every component must be finite; RGB must be
    /// inside [0, 1] and alpha inside (0, 1], otherwise the declaration
    /// normalizes to `None` instead of painting with an unbounded multiplier.
    /// Only image nodes consult this value; text and shapes ignore it. The
    /// source asset must be a transparent monochrome glyph, otherwise the
    /// tint also colours its opaque background.
    public let iconTint: ?CjguiComposableUiColor
    public init(
        background!: CjguiComposableUiColor = CjguiComposableUiColor(0.0, 0.0, 0.0, 0.0),
        border!: CjguiComposableUiColor = CjguiComposableUiColor(0.0, 0.0, 0.0, 0.0),
        textColor!: CjguiComposableUiColor = CjguiComposableUiColor(0.12, 0.13, 0.16, 1.0),
        padding!: Int64 = 0,
        gap!: Int64 = 0,
        fixedWidth!: Int64 = 0,
        fixedHeight!: Int64 = 0,
        growX!: Int64 = 0,
        growY!: Int64 = 0,
        borderWidth!: Int64 = 1,
        fontSize!: Float64 = 13.0,
        fontWeight!: Int64 = 0,
        fontFamily!: String = "system",
        textMaxLines!: Int64 = 0,
        textOverflow!: String = "clip",
        letterSpacing!: Float64 = 0.0,
        lineHeight!: Float64 = 0.0,
        minWidth!: Int64 = 0,
        maxWidth!: Int64 = 0,
        idealWidth!: Int64 = 0,
        minHeight!: Int64 = 0,
        maxHeight!: Int64 = 0,
        idealHeight!: Int64 = 0,
        alignX!: Int64 = CJGUI_COMPOSABLE_UI_ALIGN_STRETCH,
        alignY!: Int64 = CJGUI_COMPOSABLE_UI_ALIGN_START,
        contentAlignX!: Int64 = CJGUI_COMPOSABLE_UI_ALIGN_START,
        contentAlignY!: Int64 = CJGUI_COMPOSABLE_UI_ALIGN_START,
        offsetX!: Int64 = 0,
        offsetY!: Int64 = 0,
        translateX!: Float64 = 0.0,
        translateY!: Float64 = 0.0,
        scaleX!: Float64 = 1.0,
        scaleY!: Float64 = 1.0,
        wheelScrollable!: Bool = false,
        scrollContentAlignY!: Int64 = CJGUI_COMPOSABLE_UI_ALIGN_START,
        cornerRadius!: Int64 = 0,
        cornerRadii!: ?CjguiComposableUiCornerRadii = None,
        clipsContent!: Bool = false,
        pointerInteractive!: Bool = false,
        shadow!: ?CjguiComposableUiShadowStyle = None,
        gradient!: ?CjguiComposableUiLinearGradient = None,
        effectGroup!: ?CjguiComposableUiEffectGroup = None,
        effectRejection!: ?CjguiComposableUiEffectRejection = None,
        zIndex!: Int64 = 0,
        rotateDegrees!: Float64 = 0.0,
        iconTint!: ?CjguiComposableUiColor = None
    ) {
        this.background = background
        this.border = border
        this.textColor = textColor
        this.padding = if (padding < 0) {
            0
        } else {
            padding
        }
        this.gap = if (gap < 0) {
            0
        } else {
            gap
        }
        this.fixedWidth = if (fixedWidth < 0) {
            0
        } else {
            fixedWidth
        }
        this.fixedHeight = if (fixedHeight < 0) {
            0
        } else {
            fixedHeight
        }
        this.growX = if (growX < 0) {
            0
        } else {
            growX
        }
        this.growY = if (growY < 0) {
            0
        } else {
            growY
        }
        this.borderWidth = if (borderWidth < 0) {
            0
        } else {
            borderWidth
        }
        this.cornerRadius = if (cornerRadius < 0) {
            0
        } else if (cornerRadius > 4096) {
            4096
        } else {
            cornerRadius
        }
        this.cornerRadii = cornerRadii
        this.clipsContent = clipsContent
        this.pointerInteractive = pointerInteractive
        this.textMaxLines = if (textMaxLines < 0) { 0 } else if (textMaxLines > 1024) { 1024 } else { textMaxLines }
        this.textOverflow = if (textOverflow == "ellipsis") { "ellipsis" } else { "clip" }
        // Admitted ranges follow the OHOS snapshot: an out-of-range or
        // non-finite request normalizes to the inherited default instead of
        // being clamped into a value the author never asked for.
        this.letterSpacing = if (letterSpacing > -1000.0 && letterSpacing < 1000.0) { letterSpacing } else { 0.0 }
        this.lineHeight = if (lineHeight > 0.0 && lineHeight < 1000.0) { lineHeight } else { 0.0 }
        this.fontSize = if (fontSize < 6.0) {
            6.0
        } else if (fontSize > 144.0) {
            144.0
        } else {
            fontSize
        }
        // Font weight carries BOTH the legacy boolean form and the numeric
        // scale: 0 is regular and 1 still means bold, but values from 100 up are
        // preserved as weights (400 regular, 500 medium, 600 semibold, 700+ bold).
        // Collapsing anything above 1 to 1 silently turned body text bold.
        this.fontWeight = if (fontWeight < 0) {
            0
        } else if (fontWeight > 1 && fontWeight < 100) {
            1
        } else {
            fontWeight
        }
        // Legacy four modes plus an application-resolved immutable resource generation.
        this.fontFamily = cjguiNormalizeFontFamily(fontFamily)
        this.minWidth = if (minWidth < 0) {
            0
        } else {
            minWidth
        }
        this.maxWidth = if (maxWidth > 0 && maxWidth < this.minWidth) {
            this.minWidth
        } else {
            if (maxWidth < 0) {
                0
            } else {
                maxWidth
            }
        }
        this.idealWidth = if (idealWidth < 0) {
            0
        } else {
            idealWidth
        }
        this.minHeight = if (minHeight < 0) {
            0
        } else {
            minHeight
        }
        this.maxHeight = if (maxHeight > 0 && maxHeight < this.minHeight) {
            this.minHeight
        } else {
            if (maxHeight < 0) {
                0
            } else {
                maxHeight
            }
        }
        this.idealHeight = if (idealHeight < 0) {
            0
        } else {
            idealHeight
        }
        this.alignX = if (alignX == CJGUI_COMPOSABLE_UI_ALIGN_START || alignX == CJGUI_COMPOSABLE_UI_ALIGN_CENTER ||
            alignX == CJGUI_COMPOSABLE_UI_ALIGN_END || alignX == CJGUI_COMPOSABLE_UI_ALIGN_STRETCH) {
            alignX
        } else {
            CJGUI_COMPOSABLE_UI_ALIGN_START
        }
        this.alignY = if (alignY == CJGUI_COMPOSABLE_UI_ALIGN_START || alignY == CJGUI_COMPOSABLE_UI_ALIGN_CENTER ||
            alignY == CJGUI_COMPOSABLE_UI_ALIGN_END || alignY == CJGUI_COMPOSABLE_UI_ALIGN_STRETCH) {
            alignY
        } else {
            CJGUI_COMPOSABLE_UI_ALIGN_START
        }
        this.contentAlignX = if (contentAlignX == CJGUI_COMPOSABLE_UI_ALIGN_CENTER ||
            contentAlignX == CJGUI_COMPOSABLE_UI_ALIGN_END) {
            contentAlignX
        } else {
            CJGUI_COMPOSABLE_UI_ALIGN_START
        }
        this.contentAlignY = if (contentAlignY == CJGUI_COMPOSABLE_UI_ALIGN_CENTER ||
            contentAlignY == CJGUI_COMPOSABLE_UI_ALIGN_END) {
            contentAlignY
        } else {
            CJGUI_COMPOSABLE_UI_ALIGN_START
        }
        this.offsetX = offsetX
        this.offsetY = offsetY
        this.translateX = translateX
        this.translateY = translateY
        this.scaleX = if (scaleX.isNaN() || scaleX.isInf() || scaleX <= 0.0 || scaleX > 16.0) {
            1.0
        } else {
            scaleX
        }
        this.scaleY = if (scaleY.isNaN() || scaleY.isInf() || scaleY <= 0.0 || scaleY > 16.0) {
            1.0
        } else {
            scaleY
        }
        this.wheelScrollable = wheelScrollable
        this.scrollContentAlignY = if (scrollContentAlignY == CJGUI_COMPOSABLE_UI_ALIGN_CENTER ||
            scrollContentAlignY == CJGUI_COMPOSABLE_UI_ALIGN_END) {
            scrollContentAlignY
        } else {
            CJGUI_COMPOSABLE_UI_ALIGN_START
        }
        // A shadow is admitted only when every scalar passes the shared effect
        // contract AND it could actually be seen; an invisible or illegal
        // declaration is normalized to None so "declared but unusable" and "not
        // declared" are the same accepted state. Nothing is clamped into range
        // and then declared legal.
        this.shadow = if (let Some(value) <- shadow) {
            if (value.rejectionReason().isNone() && value.isVisible()) {
                Some(value)
            } else {
                None
            }
        } else {
            None
        }
        // An illegal gradient (wrong stop count, non-finite or out-of-range
        // coordinate/position, non-finite colour) is refused here, not at the
        // native boundary: a style either carries a legal gradient or none.
        this.gradient = if (let Some(value) <- gradient) {
            if (value.rejectionReason().isNone()) {
                Some(value)
            } else {
                None
            }
        } else {
            None
        }
        this.effectGroup = if (let Some(value) <- effectGroup) {
            if (value.rejectionReason().isNone()) {
                Some(value)
            } else {
                None
            }
        } else {
            None
        }
        // Preserve the FIRST refused declaration using the SAME vocabulary as
        // the generated token path, so a handwritten refusal is indistinguishable
        // from a generated one to an external operator. A style copied from
        // another style carries the existing rejection through the explicit
        // parameter; a fresh handwritten declaration is inspected here.
        this.effectRejection = if (let Some(value) <- effectRejection) {
            Some(value)
        } else {
            CjguiComposableUiStyle.declaredEffectRejection(shadow, gradient, effectGroup)
        }
        this.zIndex = zIndex
        this.rotateDegrees = if (rotateDegrees.isNaN() || rotateDegrees.isInf()) {
            0.0
        } else {
            rotateDegrees
        }
        // Tint is a multiplicative paint value, so an out-of-range component
        // has no clamped meaning: 0 alpha would paint nothing and >1 would
        // brighten past the source. Refuse instead of clamping; `None` is the
        // one accepted "do not tint" state.
        this.iconTint = if (let Some(value) <- iconTint) {
            if (value.rejectionReason().isNone() && value.alpha > 0.0 && value.alpha <= 1.0 &&
                value.red >= 0.0 && value.red <= 1.0 && value.green >= 0.0 && value.green <= 1.0 &&
                value.blue >= 0.0 && value.blue <= 1.0) {
                Some(value)
            } else {
                None
            }
        } else {
            None
        }
    }

    private static func declaredEffectRejection(shadow: ?CjguiComposableUiShadowStyle,
        gradient: ?CjguiComposableUiLinearGradient,
        effectGroup: ?CjguiComposableUiEffectGroup): ?CjguiComposableUiEffectRejection {
        if (let Some(value) <- shadow) {
            if (let Some(_) <- value.rejectionReason()) {
                return Some(CjguiComposableUiEffectRejection("shadow_value_invalid", "/shadow"))
            }
        }
        if (let Some(value) <- gradient) {
            if (let Some(_) <- value.rejectionReason()) {
                return Some(CjguiComposableUiEffectRejection("gradient_value_invalid", "/gradient"))
            }
        }
        if (let Some(value) <- effectGroup) {
            if (let Some(_) <- value.rejectionReason()) {
                return Some(CjguiComposableUiEffectRejection("effect_group_value_invalid", "/effectGroup"))
            }
        }
        return None
    }
}

/// True when a style declares behavior that a "visually neutral" transparent
/// layout group may NOT skip: wheel eligibility, pointer delivery or a
/// post-layout displacement. Such a group paints nothing but still owns region
/// and routing facts, so its bounds/clip/declaration changes must reach the
/// staged native node and the accepted input projection (B, 2026-09-28).
func cjguiComposableUiGroupCarriesInputOrDisplacement(style: CjguiComposableUiStyle): Bool {
    return style.wheelScrollable || style.pointerInteractive || style.offsetX != 0 || style.offsetY != 0 ||
        style.translateX != 0.0 || style.translateY != 0.0 || style.scaleX != 1.0 || style.scaleY != 1.0
}

/// A paint-only override for one interaction state.  The optional fields are
/// intentionally limited to the properties that can change without a layout
/// pass; geometry, typography and content metrics remain owned by the base
/// `CjguiComposableUiStyle`.
/// Paint-only overlay used by applications and composites: the BASE's geometry,
/// typography and layout are kept exactly as authored, while the OVERLAY's
/// background/border/textColor/borderWidth replace the paint. A named style can
/// therefore be a pure paint role whose switching never moves layout, re-measures
/// text or rebuilds identity.
public func cjguiComposableUiPaintOverlay(base: CjguiComposableUiStyle, paint: CjguiComposableUiStyle): CjguiComposableUiStyle {
    return cjguiComposableUiStyleWithPaint(base, paint.background, paint.border, paint.textColor,
        paint.borderWidth, base.shadow, base.gradient, base.effectGroup)
}

/// The ONE copy entry for any paint-only rebuild (named-style overlay,
/// interaction-state resolution, window opacity multiplier, resolved colour
/// transition). It replaces the paint values it is given and preserves EVERY
/// other declaration: geometry, typography, displacement (offsetX/Y), wheel
/// eligibility, content alignment and pointer delivery included. Rebuilding a
/// style field by field dropped the newer non-paint declarations, so a window
/// opacity/colour transition silently removed the home page's displacement and
/// wheel routing (B, 2026-09-28). Do not add a second field table here.
public func cjguiComposableUiStyleWithPaint(base: CjguiComposableUiStyle, background: CjguiComposableUiColor,
    border: CjguiComposableUiColor, textColor: CjguiComposableUiColor, borderWidth: Int64,
    shadow: ?CjguiComposableUiShadowStyle, gradient: ?CjguiComposableUiLinearGradient,
    effectGroup: ?CjguiComposableUiEffectGroup): CjguiComposableUiStyle {
    return CjguiComposableUiStyle(background: background, border: border, textColor: textColor,
        padding: base.padding, gap: base.gap, fixedWidth: base.fixedWidth, fixedHeight: base.fixedHeight,
        growX: base.growX, growY: base.growY, borderWidth: borderWidth,
        fontSize: base.fontSize, fontWeight: base.fontWeight, fontFamily: base.fontFamily, textMaxLines: base.textMaxLines, textOverflow: base.textOverflow, minWidth: base.minWidth,
        letterSpacing: base.letterSpacing, lineHeight: base.lineHeight,
        maxWidth: base.maxWidth, idealWidth: base.idealWidth, minHeight: base.minHeight, maxHeight: base.maxHeight,
        idealHeight: base.idealHeight, alignX: base.alignX, alignY: base.alignY,
        contentAlignX: base.contentAlignX, contentAlignY: base.contentAlignY,
        offsetX: base.offsetX, offsetY: base.offsetY, translateX: base.translateX, translateY: base.translateY,
        scaleX: base.scaleX, scaleY: base.scaleY,
        wheelScrollable: base.wheelScrollable,
        scrollContentAlignY: base.scrollContentAlignY, cornerRadius: base.cornerRadius,
        cornerRadii: base.cornerRadii,
        clipsContent: base.clipsContent, pointerInteractive: base.pointerInteractive,
        shadow: shadow, gradient: gradient, effectGroup: effectGroup,
        effectRejection: base.effectRejection, zIndex: base.zIndex, rotateDegrees: base.rotateDegrees,
        iconTint: base.iconTint)
}

/// Replace only the post-layout translation in an accepted presentation
/// style. Integer layout and all paint declarations remain owned by `base`.
public func cjguiComposableUiStyleWithTranslation(base: CjguiComposableUiStyle,
    translateX: Float64, translateY: Float64): CjguiComposableUiStyle {
    return CjguiComposableUiStyle(background: base.background, border: base.border, textColor: base.textColor,
        padding: base.padding, gap: base.gap, fixedWidth: base.fixedWidth, fixedHeight: base.fixedHeight,
        growX: base.growX, growY: base.growY, borderWidth: base.borderWidth,
        fontSize: base.fontSize, fontWeight: base.fontWeight, fontFamily: base.fontFamily, textMaxLines: base.textMaxLines, textOverflow: base.textOverflow,
        letterSpacing: base.letterSpacing, lineHeight: base.lineHeight,
        minWidth: base.minWidth, maxWidth: base.maxWidth, idealWidth: base.idealWidth,
        minHeight: base.minHeight, maxHeight: base.maxHeight, idealHeight: base.idealHeight,
        alignX: base.alignX, alignY: base.alignY,
        contentAlignX: base.contentAlignX, contentAlignY: base.contentAlignY,
        offsetX: base.offsetX, offsetY: base.offsetY,
        translateX: translateX, translateY: translateY, scaleX: base.scaleX, scaleY: base.scaleY,
        wheelScrollable: base.wheelScrollable,
        scrollContentAlignY: base.scrollContentAlignY, cornerRadius: base.cornerRadius,
        cornerRadii: base.cornerRadii,
        clipsContent: base.clipsContent, pointerInteractive: base.pointerInteractive,
        shadow: base.shadow, gradient: base.gradient, effectGroup: base.effectGroup,
        effectRejection: base.effectRejection, zIndex: base.zIndex, rotateDegrees: base.rotateDegrees,
        iconTint: base.iconTint)
}

/// 只替换最小高度（其余字段原样复制）。用于"没有声明高度、但必须有可见高度"的
/// 修正：布局在文本节点无高度声明时给出 0 高，文字不可见（鸿蒙实测）。
public func cjguiComposableUiStyleWithMinHeight(base: CjguiComposableUiStyle, minHeight: Int64): CjguiComposableUiStyle {
    return CjguiComposableUiStyle(background: base.background, border: base.border, textColor: base.textColor,
        padding: base.padding, gap: base.gap, fixedWidth: base.fixedWidth, fixedHeight: base.fixedHeight,
        growX: base.growX, growY: base.growY, borderWidth: base.borderWidth,
        fontSize: base.fontSize, fontWeight: base.fontWeight, fontFamily: base.fontFamily,
        textMaxLines: base.textMaxLines, textOverflow: base.textOverflow,
        letterSpacing: base.letterSpacing, lineHeight: base.lineHeight,
        minWidth: base.minWidth, maxWidth: base.maxWidth, idealWidth: base.idealWidth,
        minHeight: minHeight, maxHeight: base.maxHeight, idealHeight: base.idealHeight,
        alignX: base.alignX, alignY: base.alignY,
        contentAlignX: base.contentAlignX, contentAlignY: base.contentAlignY,
        offsetX: base.offsetX, offsetY: base.offsetY,
        translateX: base.translateX, translateY: base.translateY, scaleX: base.scaleX, scaleY: base.scaleY,
        wheelScrollable: base.wheelScrollable,
        scrollContentAlignY: base.scrollContentAlignY, cornerRadius: base.cornerRadius,
        cornerRadii: base.cornerRadii,
        clipsContent: base.clipsContent, pointerInteractive: base.pointerInteractive,
        shadow: base.shadow, gradient: base.gradient, effectGroup: base.effectGroup,
        effectRejection: base.effectRejection, zIndex: base.zIndex, rotateDegrees: base.rotateDegrees,
        iconTint: base.iconTint)
}

/// 系统文字缩放的**唯一**换算点（对标 Android sp / iOS Dynamic Type）：把文字
/// 字号与容纳它、必须同步让出空间的盒子度量按同一比例缩放；颜色、边框、圆角、
/// 对齐、标识与业务字段一律不动，因此它不是第二套主题，也不改变任何语义。
///
/// 只缩放正整数度量（0/负值代表"未声明"，保持原样）；`ratio` 非有限或出界时夹到
/// [0.8, 2.0]，与系统字体大小的可用范围一致。`ratio == 1.0` 直接返回入参实例，
/// 因此未接入系统字号的消费者在任何几何上都与之前完全相同。
public func cjguiComposableUiStyleWithTextScale(base: CjguiComposableUiStyle, ratio: Float64): CjguiComposableUiStyle {
    var scale = ratio
    if (scale.isNaN() || scale.isInf() || scale <= 0.0) {
        scale = 1.0
    } else if (scale < 0.8) {
        scale = 0.8
    } else if (scale > 2.0) {
        scale = 2.0
    }
    if (scale == 1.0) {
        return base
    }
    let scaledFontSize = if (base.fontSize > 0.0) { base.fontSize * scale } else { base.fontSize }
    let scaledLineHeight = if (base.lineHeight > 0.0) { base.lineHeight * scale } else { base.lineHeight }
    return CjguiComposableUiStyle(background: base.background, border: base.border, textColor: base.textColor,
        padding: cjguiComposableUiScaledPoints(base.padding, scale), gap: cjguiComposableUiScaledPoints(base.gap, scale),
        fixedWidth: base.fixedWidth,
        fixedHeight: cjguiComposableUiScaledPoints(base.fixedHeight, scale),
        growX: base.growX, growY: base.growY, borderWidth: base.borderWidth,
        fontSize: scaledFontSize, fontWeight: base.fontWeight, fontFamily: base.fontFamily,
        textMaxLines: base.textMaxLines, textOverflow: base.textOverflow,
        letterSpacing: base.letterSpacing, lineHeight: scaledLineHeight,
        minWidth: base.minWidth, maxWidth: base.maxWidth, idealWidth: base.idealWidth,
        minHeight: cjguiComposableUiScaledPoints(base.minHeight, scale),
        maxHeight: cjguiComposableUiScaledPoints(base.maxHeight, scale), idealHeight: base.idealHeight,
        alignX: base.alignX, alignY: base.alignY,
        contentAlignX: base.contentAlignX, contentAlignY: base.contentAlignY,
        offsetX: base.offsetX, offsetY: base.offsetY,
        translateX: base.translateX, translateY: base.translateY, scaleX: base.scaleX, scaleY: base.scaleY,
        wheelScrollable: base.wheelScrollable,
        scrollContentAlignY: base.scrollContentAlignY, cornerRadius: base.cornerRadius,
        cornerRadii: base.cornerRadii,
        clipsContent: base.clipsContent, pointerInteractive: base.pointerInteractive,
        shadow: base.shadow, gradient: base.gradient, effectGroup: base.effectGroup,
        effectRejection: base.effectRejection, zIndex: base.zIndex, rotateDegrees: base.rotateDegrees,
        iconTint: base.iconTint)
}

/// 文字缩放的整数度量换算：0/负值表示"未声明"，原样保留；其余按比例四舍五入到点，
/// 且永不缩到 0（0 在布局里会被读成"未声明"，放大后反而更小）。
func cjguiComposableUiScaledPoints(value: Int64, scale: Float64): Int64 {
    if (value <= 0) {
        return value
    }
    let rounded = Int64(Float64(value) * scale + 0.5)
    return if (rounded < 1) { 1 } else { rounded }
}

public class CjguiComposableUiPaintStyle {
    public let background: Option<CjguiComposableUiColor>
    public let border: Option<CjguiComposableUiColor>
    public let textColor: Option<CjguiComposableUiColor>
    public let borderWidth: Option<Int64>
    public init(
        background!: Option<CjguiComposableUiColor> = None,
        border!: Option<CjguiComposableUiColor> = None,
        textColor!: Option<CjguiComposableUiColor> = None,
        borderWidth!: Option<Int64> = None
    ) {
        this.background = background
        this.border = border
        this.textColor = textColor
        this.borderWidth = borderWidth
    }
}

/// Framework-owned interaction bits are projected from identity, hit
/// testing, focus and pointer capture.  Only SELECTED and CHECKED may be
/// supplied by an application owner; the other bits are filtered here so an
/// owner cannot create a second interaction state machine.
public class CjguiComposableUiInteractionState {
    public static let NONE: Int64 = 0
    public static let HOVER: Int64 = 1
    public static let PRESSED: Int64 = 2
    public static let FOCUSED: Int64 = 4
    public static let DISABLED: Int64 = 8
    public static let SELECTED: Int64 = 16
    public static let CHECKED: Int64 = 32
    /// 只读文本输入：值仍可读、但不可编辑（无焦点高亮、文字弱化）。
    /// 与 DISABLED 分开：只读字段不是"当前不可用"，不该整块压暗。
    public static let READ_ONLY: Int64 = 64
    private static let OWNER_MASK: Int64 = SELECTED | CHECKED

    public static func ownerBits(value: Int64): Int64 {
        return value & OWNER_MASK
    }
}

/// Paint state composition for a component.  Resolution is deterministic:
/// base -> normal -> selected -> checked -> focused -> hover -> pressed ->
/// disabled.  Each state only replaces fields it declares, so a component
/// can opt into one paint detail without disturbing another state or any
/// layout/typography field.
public class CjguiComposableUiInteractionStyle {
    public let normal: CjguiComposableUiPaintStyle
    public let hover: CjguiComposableUiPaintStyle
    public let pressed: CjguiComposableUiPaintStyle
    public let focused: CjguiComposableUiPaintStyle
    public let disabled: CjguiComposableUiPaintStyle
    public let selected: CjguiComposableUiPaintStyle
    public let checked: CjguiComposableUiPaintStyle

    public init(
        normal!: CjguiComposableUiPaintStyle = CjguiComposableUiPaintStyle(),
        hover!: CjguiComposableUiPaintStyle = CjguiComposableUiPaintStyle(),
        pressed!: CjguiComposableUiPaintStyle = CjguiComposableUiPaintStyle(),
        focused!: CjguiComposableUiPaintStyle = CjguiComposableUiPaintStyle(),
        disabled!: CjguiComposableUiPaintStyle = CjguiComposableUiPaintStyle(),
        selected!: CjguiComposableUiPaintStyle = CjguiComposableUiPaintStyle(),
        checked!: CjguiComposableUiPaintStyle = CjguiComposableUiPaintStyle()
    ) {
        this.normal = normal
        this.hover = hover
        this.pressed = pressed
        this.focused = focused
        this.disabled = disabled
        this.selected = selected
        this.checked = checked
    }

    private static func applyPaint(base: CjguiComposableUiStyle, paint: CjguiComposableUiPaintStyle): CjguiComposableUiStyle {
        let background = if (let Some(value) <- paint.background) {
            value
        } else {
            base.background
        }
        let border = if (let Some(value) <- paint.border) {
            value
        } else {
            base.border
        }
        let textColor = if (let Some(value) <- paint.textColor) {
            value
        } else {
            base.textColor
        }
        let borderWidth = if (let Some(value) <- paint.borderWidth) {
            value
        } else {
            base.borderWidth
        }
        return cjguiComposableUiStyleWithPaint(base, background, border, textColor, borderWidth, base.shadow,
            base.gradient, base.effectGroup)
    }

    public func resolve(base: CjguiComposableUiStyle, state: Int64): CjguiComposableUiStyle {
        var result = CjguiComposableUiInteractionStyle.applyPaint(base, normal)
        if ((state & CjguiComposableUiInteractionState.SELECTED) != 0) {
            result = CjguiComposableUiInteractionStyle.applyPaint(result, selected)
        }
        if ((state & CjguiComposableUiInteractionState.CHECKED) != 0) {
            result = CjguiComposableUiInteractionStyle.applyPaint(result, checked)
        }
        if ((state & CjguiComposableUiInteractionState.FOCUSED) != 0) {
            result = CjguiComposableUiInteractionStyle.applyPaint(result, focused)
        }
        if ((state & CjguiComposableUiInteractionState.HOVER) != 0) {
            result = CjguiComposableUiInteractionStyle.applyPaint(result, hover)
        }
        if ((state & CjguiComposableUiInteractionState.PRESSED) != 0) {
            result = CjguiComposableUiInteractionStyle.applyPaint(result, pressed)
        }
        if ((state & CjguiComposableUiInteractionState.DISABLED) != 0) {
            let before = result
            result = CjguiComposableUiInteractionStyle.applyPaint(result, disabled)
            // 未声明 disabled paint 的组件也要有**可见**的禁用反馈：把背景/边框/文字
            // 一起压暗，而不是"看起来能点、点了没反应"。声明了 disabled paint 的
            // 组件保持完全由应用控制（只在没有任何字段被替换时才走默认压暗）。
            if (CjguiComposableUiInteractionStyle.samePaint(before, result)) {
                result = CjguiComposableUiInteractionStyle.dimForDisabled(result)
            }
        } else if ((state & CjguiComposableUiInteractionState.READ_ONLY) != 0) {
            // 只读：只弱化文字（保持正文可读），并去掉阴影/渐变带来的"可操作"暗示。
            let text = result.textColor
            result = cjguiComposableUiStyleWithPaint(result, result.background, result.border,
                CjguiComposableUiColor(text.red, text.green, text.blue, text.alpha * 0.78),
                result.borderWidth, None, None, None)
        }
        return result
    }

    private static func samePaint(a: CjguiComposableUiStyle, b: CjguiComposableUiStyle): Bool {
        return sameColor(a.background, b.background) && sameColor(a.border, b.border) &&
            sameColor(a.textColor, b.textColor) && a.borderWidth == b.borderWidth
    }

    private static func sameColor(a: CjguiComposableUiColor, b: CjguiComposableUiColor): Bool {
        return a.red == b.red && a.green == b.green && a.blue == b.blue && a.alpha == b.alpha
    }

    /// 默认禁用外观：保持色相，把不透明度压到约 45%，并去掉阴影/渐变/动效，
    /// 让"禁用"一眼可辨且不会与选中/按下混淆。
    private static func dimForDisabled(style: CjguiComposableUiStyle): CjguiComposableUiStyle {
        return cjguiComposableUiStyleWithPaint(style,
            CjguiComposableUiInteractionStyle.dimColor(style.background),
            CjguiComposableUiInteractionStyle.dimColor(style.border),
            CjguiComposableUiInteractionStyle.dimColor(style.textColor),
            style.borderWidth, None, None, None)
    }

    private static func dimColor(color: CjguiComposableUiColor): CjguiComposableUiColor {
        return CjguiComposableUiColor(color.red, color.green, color.blue, color.alpha * 0.45)
    }
}

/// The application can reuse one of these immutable style collections across
/// windows. Theme selection changes data in the Cangjie tree; native receives
/// only the final, copied component style.
public class CjguiComposableUiTheme {
    public let page: CjguiComposableUiStyle
    public let card: CjguiComposableUiStyle
    public let heading: CjguiComposableUiStyle
    public let body: CjguiComposableUiStyle
    public let input: CjguiComposableUiStyle
    public let primaryAction: CjguiComposableUiStyle
    /// The secondary command role: neutral surface, readable foreground, the
    /// SAME full state coverage as the primary role. Consumers that used to
    /// pass a neutral base style together with `primaryActionInteraction`
    /// (whose `normal` repainted the base in the primary color) resolve here
    /// instead, so secondary commands keep hover/focus/pressed/disabled
    /// feedback without becoming solid primary buttons.
    public let secondaryAction: CjguiComposableUiStyle
    /// 校验/错误反馈的**主题角色**（2026-11-10）。此前只有固定的
    /// `cjguiComposableFormValidationStyle()`，一个红在浅色底上只有 3.96:1（不达 AA），
    /// 在深色底上 4.42:1。错误文字的可读性取决于背景，因此把它做成主题的一部分：
    /// 浅色主题给深红、深色主题给亮红，应用不需要自己调色。
    public let validation: CjguiComposableUiStyle
    public let pageInteraction: CjguiComposableUiInteractionStyle
    public let cardInteraction: CjguiComposableUiInteractionStyle
    public let headingInteraction: CjguiComposableUiInteractionStyle
    public let bodyInteraction: CjguiComposableUiInteractionStyle
    public let inputInteraction: CjguiComposableUiInteractionStyle
    public let primaryActionInteraction: CjguiComposableUiInteractionStyle
    public let secondaryActionInteraction: CjguiComposableUiInteractionStyle
    public init(page: CjguiComposableUiStyle, card: CjguiComposableUiStyle, heading: CjguiComposableUiStyle,
        body: CjguiComposableUiStyle, input: CjguiComposableUiStyle, primaryAction: CjguiComposableUiStyle,
        secondaryAction!: CjguiComposableUiStyle = CjguiComposableUiStyle(fixedHeight: 30),
        validation!: CjguiComposableUiStyle = CjguiComposableUiStyle(fixedHeight: 20, fontSize: 13.0,
            growX: 1, textColor: CjguiComposableUiColor(0.95, 0.45, 0.42, 1.0)),
        pageInteraction!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
        cardInteraction!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
        headingInteraction!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
        bodyInteraction!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
        inputInteraction!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
        primaryActionInteraction!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
        secondaryActionInteraction!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle()) {
        this.page = page
        this.card = card
        this.heading = heading
        this.body = body
        this.input = input
        this.primaryAction = primaryAction
        this.secondaryAction = secondaryAction
        this.validation = validation
        this.pageInteraction = pageInteraction
        this.cardInteraction = cardInteraction
        this.headingInteraction = headingInteraction
        this.bodyInteraction = bodyInteraction
        this.inputInteraction = inputInteraction
        this.primaryActionInteraction = primaryActionInteraction
        this.secondaryActionInteraction = secondaryActionInteraction
    }
    public static func beaconDark(): CjguiComposableUiTheme {
        return CjguiComposableUiTheme(
            CjguiComposableUiStyle(background: CjguiComposableUiColor(0.06, 0.10, 0.18, 1.0), padding: 20, gap: 14),
            CjguiComposableUiStyle(background: CjguiComposableUiColor(0.12, 0.18, 0.30, 1.0),
                border: CjguiComposableUiColor(0.25, 0.38, 0.60, 1.0), padding: 14, gap: 10),
            CjguiComposableUiStyle(textColor: CjguiComposableUiColor(0.92, 0.95, 1.0, 1.0), fontSize: 20.0,
                fontWeight: 1),
            CjguiComposableUiStyle(textColor: CjguiComposableUiColor(0.66, 0.74, 0.88, 1.0), fontSize: 13.0),
            CjguiComposableUiStyle(fixedHeight: 42, background: CjguiComposableUiColor(0.96, 0.98, 1.0, 1.0),
                border: CjguiComposableUiColor(0.42, 0.56, 0.80, 1.0)),
            // The base action style declares its own readable foreground. The
            // interaction states below keep it (they override background and
            // border only), so a consumer that passes the base style - or a
            // named style built from it - never falls back to the near-black
            // default text on this dark blue surface.
            CjguiComposableUiStyle(fixedHeight: 34, background: CjguiComposableUiColor(0.20, 0.45, 0.82, 1.0),
                border: CjguiComposableUiColor(0.36, 0.58, 0.96, 1.0),
                textColor: CjguiComposableUiColor(0.96, 0.98, 1.0, 1.0), fontWeight: 1),
            // 深色底上的校验红：亮红保证 ≥4.5:1（实测 (0.95,0.45,0.42) 在深色页 4.7:1）。
            validation: CjguiComposableUiStyle(fixedHeight: 20, fontSize: 13.0, growX: 1,
                textColor: CjguiComposableUiColor(0.95, 0.45, 0.42, 1.0)),
            secondaryAction: CjguiComposableUiStyle(fixedHeight: 34,
                background: CjguiComposableUiColor(0.14, 0.21, 0.34, 1.0),
                border: CjguiComposableUiColor(0.32, 0.44, 0.66, 1.0),
                textColor: CjguiComposableUiColor(0.88, 0.92, 0.98, 1.0)),
            inputInteraction: CjguiComposableUiInteractionStyle(
                normal: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.42, 0.56, 0.80, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.12, 0.16, 0.24, 1.0))),
                hover: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.90, 0.94, 1.0, 1.0)),
                    border: Some(CjguiComposableUiColor(0.36, 0.62, 0.96, 1.0))),
                pressed: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.84, 0.90, 1.0, 1.0))),
                focused: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.24, 0.72, 1.0, 1.0)),
                    borderWidth: Some(2)),
                disabled: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.34, 0.39, 0.48, 1.0)),
                    border: Some(CjguiComposableUiColor(0.28, 0.32, 0.40, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.60, 0.64, 0.72, 1.0))),
                selected: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.22, 0.36, 0.58, 1.0))),
                checked: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.32, 0.88, 0.68, 1.0)))),
            primaryActionInteraction: CjguiComposableUiInteractionStyle(
                normal: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.20, 0.45, 0.82, 1.0)),
                    border: Some(CjguiComposableUiColor(0.36, 0.58, 0.96, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.96, 0.98, 1.0, 1.0))),
                hover: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.28, 0.56, 0.94, 1.0)),
                    border: Some(CjguiComposableUiColor(0.52, 0.74, 1.0, 1.0))),
                pressed: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.12, 0.30, 0.68, 1.0))),
                focused: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.62, 0.86, 1.0, 1.0)),
                    borderWidth: Some(2)),
                disabled: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.24, 0.28, 0.36, 1.0)),
                    border: Some(CjguiComposableUiColor(0.28, 0.34, 0.44, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.56, 0.62, 0.72, 1.0))),
                selected: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.30, 0.60, 0.92, 1.0))),
                checked: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.44, 0.94, 0.78, 1.0)))),
            secondaryActionInteraction: CjguiComposableUiInteractionStyle(
                normal: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.14, 0.21, 0.34, 1.0)),
                    border: Some(CjguiComposableUiColor(0.32, 0.44, 0.66, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.88, 0.92, 0.98, 1.0))),
                hover: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.18, 0.26, 0.42, 1.0)),
                    border: Some(CjguiComposableUiColor(0.40, 0.54, 0.78, 1.0))),
                pressed: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.10, 0.16, 0.28, 1.0))),
                focused: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.52, 0.80, 1.0, 1.0)),
                    borderWidth: Some(2)),
                disabled: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.16, 0.19, 0.26, 1.0)),
                    border: Some(CjguiComposableUiColor(0.24, 0.28, 0.36, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.52, 0.56, 0.66, 1.0))),
                selected: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.20, 0.32, 0.52, 1.0))),
                checked: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.36, 0.80, 0.66, 1.0))))
        )
    }
    public static func paperLight(): CjguiComposableUiTheme {
        return CjguiComposableUiTheme(
            CjguiComposableUiStyle(background: CjguiComposableUiColor(0.94, 0.95, 0.97, 1.0), padding: 14, gap: 10),
            CjguiComposableUiStyle(background: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0),
                border: CjguiComposableUiColor(0.72, 0.74, 0.78, 1.0), padding: 10, gap: 8),
            CjguiComposableUiStyle(textColor: CjguiComposableUiColor(0.12, 0.16, 0.23, 1.0), fontSize: 18.0,
                fontWeight: 1),
            CjguiComposableUiStyle(textColor: CjguiComposableUiColor(0.30, 0.34, 0.40, 1.0), fontSize: 13.0),
            CjguiComposableUiStyle(fixedHeight: 38, background: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0),
                border: CjguiComposableUiColor(0.64, 0.68, 0.75, 1.0)),
            CjguiComposableUiStyle(fixedHeight: 30, background: CjguiComposableUiColor(0.20, 0.45, 0.82, 1.0),
                border: CjguiComposableUiColor(0.12, 0.32, 0.68, 1.0),
                textColor: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0), fontWeight: 1),
            // 浅色底上的校验红：深红保证 ≥4.5:1（实测 (0.72,0.14,0.12) 在白卡 6.42:1、
            // 页面底 5.68:1），与旧的固定红 (0.9,0.28,0.25)＝3.96:1 形成对照。
            validation: CjguiComposableUiStyle(fixedHeight: 20, fontSize: 13.0, growX: 1,
                textColor: CjguiComposableUiColor(0.72, 0.14, 0.12, 1.0)),
            secondaryAction: CjguiComposableUiStyle(fixedHeight: 30,
                background: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0),
                border: CjguiComposableUiColor(0.64, 0.68, 0.75, 1.0),
                textColor: CjguiComposableUiColor(0.18, 0.22, 0.30, 1.0)),
            inputInteraction: CjguiComposableUiInteractionStyle(
                normal: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.64, 0.68, 0.75, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.18, 0.22, 0.30, 1.0))),
                hover: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.96, 0.98, 1.0, 1.0)),
                    border: Some(CjguiComposableUiColor(0.38, 0.54, 0.86, 1.0))),
                pressed: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.90, 0.94, 1.0, 1.0))),
                focused: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.18, 0.42, 0.84, 1.0)),
                    borderWidth: Some(2)),
                disabled: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.88, 0.89, 0.92, 1.0)),
                    border: Some(CjguiComposableUiColor(0.76, 0.78, 0.82, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.52, 0.54, 0.60, 1.0))),
                selected: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.84, 0.90, 1.0, 1.0))),
                checked: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.12, 0.62, 0.38, 1.0)))),
            primaryActionInteraction: CjguiComposableUiInteractionStyle(
                normal: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.20, 0.45, 0.82, 1.0)),
                    border: Some(CjguiComposableUiColor(0.12, 0.32, 0.68, 1.0)),
                    textColor: Some(CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0))),
                hover: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.28, 0.56, 0.94, 1.0)),
                    border: Some(CjguiComposableUiColor(0.18, 0.40, 0.84, 1.0))),
                pressed: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.14, 0.34, 0.70, 1.0))),
                focused: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.10, 0.26, 0.62, 1.0)),
                    borderWidth: Some(2)),
                disabled: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.72, 0.74, 0.78, 1.0)),
                    border: Some(CjguiComposableUiColor(0.64, 0.66, 0.70, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.86, 0.87, 0.90, 1.0))),
                selected: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.34, 0.58, 0.92, 1.0))),
                checked: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.10, 0.52, 0.30, 1.0)))),
            secondaryActionInteraction: CjguiComposableUiInteractionStyle(
                normal: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0)),
                    border: Some(CjguiComposableUiColor(0.64, 0.68, 0.75, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.18, 0.22, 0.30, 1.0))),
                hover: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.96, 0.97, 1.0, 1.0)),
                    border: Some(CjguiComposableUiColor(0.38, 0.54, 0.86, 1.0))),
                pressed: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.90, 0.93, 0.99, 1.0))),
                focused: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.18, 0.42, 0.84, 1.0)),
                    borderWidth: Some(2)),
                disabled: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.88, 0.89, 0.92, 1.0)),
                    border: Some(CjguiComposableUiColor(0.76, 0.78, 0.82, 1.0)),
                    textColor: Some(CjguiComposableUiColor(0.52, 0.54, 0.60, 1.0))),
                selected: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.84, 0.90, 1.0, 1.0))),
                checked: CjguiComposableUiPaintStyle(border: Some(CjguiComposableUiColor(0.12, 0.62, 0.38, 1.0))))
        )
    }

    /// 按系统文字缩放返回同一主题的缩放副本（字号 + 随文字让出的盒子度量）。
    /// 主题是**声明**不是状态：调用方在构建场景时用它一次性取到缩放后的样式，
    /// 框架不保存"当前主题"，也不存在第二个可写主题来源。
    public func withTextScale(textScale: Float64): CjguiComposableUiTheme {
        return CjguiComposableUiTheme(
            cjguiComposableUiStyleWithTextScale(this.page, textScale),
            cjguiComposableUiStyleWithTextScale(this.card, textScale),
            cjguiComposableUiStyleWithTextScale(this.heading, textScale),
            cjguiComposableUiStyleWithTextScale(this.body, textScale),
            cjguiComposableUiStyleWithTextScale(this.input, textScale),
            cjguiComposableUiStyleWithTextScale(this.primaryAction, textScale),
            secondaryAction: cjguiComposableUiStyleWithTextScale(this.secondaryAction, textScale),
            validation: cjguiComposableUiStyleWithTextScale(this.validation, textScale),
            pageInteraction: this.pageInteraction, cardInteraction: this.cardInteraction,
            headingInteraction: this.headingInteraction, bodyInteraction: this.bodyInteraction,
            inputInteraction: this.inputInteraction, primaryActionInteraction: this.primaryActionInteraction,
            secondaryActionInteraction: this.secondaryActionInteraction)
    }
}
