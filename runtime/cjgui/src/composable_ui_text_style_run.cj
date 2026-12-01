package cjgui


/// One presentation style run of a text node: a UTF-8 display byte range plus the
/// attributes the renderer applies over it. Ordinary runs are composed by the
/// product. Explicit selection backgrounds may overlap them and affect only
/// the background attribute; they never replace font or foreground attributes.
public class CjguiComposableUiTextStyleRun {
    public let start: Int64
    public let end: Int64
    public let fontSize: Float64
    public let fontWeight: Int64
    public let fontFamily: String
    public let red: Float64
    public let green: Float64
    public let blue: Float64
    public let alpha: Float64
    /// Optional background for this run (inline code). `hasBackground` separates
    /// "no background" from "fully transparent".
    public let hasBackground: Bool
    public let backgroundRed: Float64
    public let backgroundGreen: Float64
    public let backgroundBlue: Float64
    public let backgroundAlpha: Float64
    /// Paint a line through these glyphs on renderers that support text decoration.
    public let strikethrough: Bool
    private let selectionBackgroundOnly: Bool
    private let selectionBackgroundPlatformColor: Bool

    public init(start: Int64, end: Int64, fontSize: Float64, fontWeight: Int64, fontFamily: String, red: Float64,
        green: Float64, blue: Float64, alpha: Float64, hasBackground!: Bool = false, backgroundRed!: Float64 = 0.0,
        backgroundGreen!: Float64 = 0.0, backgroundBlue!: Float64 = 0.0, backgroundAlpha!: Float64 = 1.0,
        strikethrough!: Bool = false) {
        this.start = start
        this.end = end
        this.fontSize = fontSize
        this.fontWeight = fontWeight
        this.fontFamily = fontFamily
        this.red = red
        this.green = green
        this.blue = blue
        this.alpha = alpha
        this.hasBackground = hasBackground
        this.backgroundRed = backgroundRed
        this.backgroundGreen = backgroundGreen
        this.backgroundBlue = backgroundBlue
        this.backgroundAlpha = backgroundAlpha
        this.strikethrough = strikethrough
        this.selectionBackgroundOnly = false
        this.selectionBackgroundPlatformColor = false
    }

    private init(start: Int64, end: Int64, color: CjguiComposableUiColor,
        platformColor!: Bool = false) {
        this.start = start
        this.end = end
        this.fontSize = 0.0
        this.fontWeight = 0
        this.fontFamily = "system"
        this.red = 0.0
        this.green = 0.0
        this.blue = 0.0
        this.alpha = 0.0
        this.hasBackground = true
        this.backgroundRed = color.red
        this.backgroundGreen = color.green
        this.backgroundBlue = color.blue
        this.backgroundAlpha = color.alpha
        this.strikethrough = false
        this.selectionBackgroundOnly = true
        this.selectionBackgroundPlatformColor = platformColor
    }

    /// Experimental: a macOS selection decoration applied over ordinary runs.
    /// Admission validates the range against the actual UTF-8 display value.
    /// Requires a native renderer advertising selection-background version 1.
    public static func selectionBackground(start: Int64, end: Int64,
        color: CjguiComposableUiColor): CjguiComposableUiTextStyleRun {
        return CjguiComposableUiTextStyleRun(start, end, color)
    }

    /// Experimental: use the same platform selection colour as the focused
    /// text proxy, including its alpha and effective appearance. Range and
    /// UTF-8 admission are identical to an explicit selection background.
    /// Requires selection-background backend version 2; no font or foreground
    /// attribute is granted by this declaration.
    public static func platformSelectionBackground(start: Int64, end: Int64): CjguiComposableUiTextStyleRun {
        return CjguiComposableUiTextStyleRun(start, end, CjguiComposableUiColor(0.0, 0.0, 0.0, 0.0),
            platformColor: true)
    }

    func isSelectionBackground(): Bool { return selectionBackgroundOnly }
    func usesPlatformSelectionBackground(): Bool { return selectionBackgroundPlatformColor }

    /// The wire form the renderer accepts: one run per `;`, fields separated by
    /// `:` as start:end:fontSize:weight:family:r:g:b:a.
    public func encoded(): String {
        let family = composableFontFamilyCode(this.fontFamily)
        let background = if (this.hasBackground) {
            1
        } else {
            0
        }
        let ordinary = "${this.start}:${this.end}:${this.fontSize}:${this.fontWeight}:${family}:" +
            "${this.red}:${this.green}:${this.blue}:${this.alpha}:${background}:" +
            "${this.backgroundRed}:${this.backgroundGreen}:${this.backgroundBlue}:${this.backgroundAlpha}"
        return if (selectionBackgroundOnly) {
            ordinary + if (selectionBackgroundPlatformColor) { ":2" } else { ":1" }
        } else if (this.strikethrough) { ordinary + ":3" } else { ordinary }
    }
}

// Validate only the new additive decoration contract. The existing ordinary
// run constructor and its fourteen-field wire form retain their semantics.
func cjguiSelectionBackgroundRunsRejection(value: String,
    runs: Array<CjguiComposableUiTextStyleRun>): ?String {
    var decorations: Int64 = 0
    var bytes: ?Array<UInt8> = None
    for (run in runs) {
        if (!run.isSelectionBackground()) { continue }
        decorations += 1
        if (decorations > 1024 || runs.size > 2048 || value.size > 65536) {
            return Some("selection_background_budget_exceeded")
        }
        if (run.start < 0 || run.end <= run.start || run.end > Int64(value.size) ||
            run.end > Int64(UInt32.Max)) { return Some("selection_background_range_invalid") }
        if (bytes.isNone()) { bytes = Some(value.toArray()) }
        let actual = bytes.getOrThrow()
        if ((run.start < actual.size && (actual[run.start] & 0xC0) == 0x80) ||
            (run.end < actual.size && (actual[run.end] & 0xC0) == 0x80)) {
            return Some("selection_background_utf8_boundary_invalid")
        }
        for (component in [run.backgroundRed, run.backgroundGreen, run.backgroundBlue, run.backgroundAlpha]) {
            if (!CjguiComposableUiEffectValidation.isFinite(component) || component < 0.0 || component > 1.0) {
                return Some("selection_background_color_invalid")
            }
        }
    }
    return None
}
