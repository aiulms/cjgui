package cjgui

import std.overflow.*

/// Horizontal inset shared by the component layout content width and the
/// native AppKit text drawing rectangle. The native bridge applies 7pt on
/// each side, so text measurement must reserve 14pt before wrapping.
public let CJGUI_COMPOSABLE_UI_TEXT_HORIZONTAL_INSET: Int64 = 7

/// Shared layout roles carried by ordinary VERTICAL/HORIZONTAL container
/// kinds. They change measurement/placement only; the resolved scene still
/// carries existing node kinds and final geometry, so no platform node type or
/// ABI is added.
public let CJGUI_COMPOSABLE_UI_LAYOUT_NORMAL: Int64 = 0

public let CJGUI_COMPOSABLE_UI_LAYOUT_STACK: Int64 = 1

public let CJGUI_COMPOSABLE_UI_LAYOUT_WRAP: Int64 = 2

public let CJGUI_COMPOSABLE_UI_LAYOUT_ASPECT_RATIO: Int64 = 3

public let CJGUI_COMPOSABLE_UI_MAX_ASPECT_TERM: Int64 = 1000000

let CJGUI_COMPOSABLE_UI_LAYOUT_ADAPTIVE_ROW: Int64 = 4

let CJGUI_COMPOSABLE_UI_MAX_STACK_BELOW: Int64 = 4096

/// Optional layout metadata for one ordinary container. A missing spec keeps
/// the pre-existing vertical/horizontal behavior exactly. This is declaration
/// data only; scroll offsets, selection and business values never live here.
public class CjguiComposableUiLayoutSpec {
    public let mode: Int64
    public let aspectWidth: Int64
    public let aspectHeight: Int64
    /// Space between wrapped rows. 0 means "use the container's gap".
    public let rowGap: Int64
    let stackBelow: Int64

    public init(mode: Int64, aspectWidth!: Int64 = 0, aspectHeight!: Int64 = 0, rowGap!: Int64 = 0) {
        this.mode = if (mode == CJGUI_COMPOSABLE_UI_LAYOUT_STACK || mode == CJGUI_COMPOSABLE_UI_LAYOUT_WRAP ||
            mode == CJGUI_COMPOSABLE_UI_LAYOUT_ASPECT_RATIO) {
            mode
        } else {
            CJGUI_COMPOSABLE_UI_LAYOUT_NORMAL
        }
        this.aspectWidth = if (aspectWidth > 0) { aspectWidth } else { 0 }
        this.aspectHeight = if (aspectHeight > 0) { aspectHeight } else { 0 }
        this.rowGap = if (rowGap < 0) {
            0
        } else if (rowGap > 4096) {
            4096
        } else {
            rowGap
        }
        this.stackBelow = 0
    }

    init(stackBelow!: Int64) {
        this.mode = CJGUI_COMPOSABLE_UI_LAYOUT_ADAPTIVE_ROW
        this.aspectWidth = 0
        this.aspectHeight = 0
        this.rowGap = 0
        this.stackBelow = stackBelow
    }

    /// Named rejection for a declaration that cannot be solved.
    public func issue(): String {
        if (mode == CJGUI_COMPOSABLE_UI_LAYOUT_ADAPTIVE_ROW &&
            (stackBelow < 1 || stackBelow > CJGUI_COMPOSABLE_UI_MAX_STACK_BELOW)) {
            return "invalid_adaptive_row_threshold"
        }
        if (mode != CJGUI_COMPOSABLE_UI_LAYOUT_ASPECT_RATIO) {
            return ""
        }
        if (aspectWidth <= 0 || aspectHeight <= 0 || aspectWidth > CJGUI_COMPOSABLE_UI_MAX_ASPECT_TERM ||
            aspectHeight > CJGUI_COMPOSABLE_UI_MAX_ASPECT_TERM) {
            return "invalid_aspect_ratio"
        }
        return ""
    }
}

public class CjguiComposableUiSplitAxis {
    public static let HORIZONTAL: Int64 = 1
    public static let VERTICAL: Int64 = 2
}

/// Stateless split geometry. Keeping this math separate from a controller
/// makes bounds behavior testable and prevents the UI framework from owning a
/// pane-size value that belongs to an application or shared-operation owner.
public class CjguiComposableUiSplitGeometry {
    public static func firstSizeForPointer(pointer: Int64, trackOrigin: Int64, trackLength: Int64,
        handleThickness: Int64, minFirst: Int64, minSecond: Int64): Int64 {
        let safeTrack = if (trackLength > 0) {
            trackLength
        } else {
            0
        }
        let safeHandle = if (handleThickness > 0) {
            handleThickness
        } else {
            1
        }
        let available = if (safeTrack > safeHandle) {
            safeTrack - safeHandle
        } else {
            0
        }
        let lower = if (minFirst > 0) {
            minFirst
        } else {
            0
        }
        let requestedUpper = if (available <= 0) {
            0
        } else if (minSecond > 0) {
            // The second pane keeps ITS declared minimum, so the first pane stops
            // that much before the end of the track.
            if (available > minSecond) {
                available - minSecond
            } else {
                0
            }
        } else {
            // No second minimum declared: the whole available track is legal. A
            // missing bound must not collapse the first pane to zero.
            available
        }
        let upper = if (requestedUpper >= lower) {
            requestedUpper
        } else {
            lower
        }
        let requested = pointer - trackOrigin
        if (requested < lower) {
            return lower
        }
        if (requested > upper) {
            return upper
        }
        return requested
    }

    public static func firstSizeForTrack(requested: Int64, trackLength: Int64, handleThickness: Int64, minFirst: Int64,
        minSecond: Int64): Int64 {
        return firstSizeForPointer(requested, 0, trackLength, handleThickness, minFirst, minSecond)
    }
}

/// Stateless slider geometry shared by pointer and keyboard consumers.
public class CjguiComposableUiSliderGeometry {
    public static func clampValue(value: Int64, minimum: Int64, maximum: Int64): Int64 {
        let upper = if (maximum >= minimum) {
            maximum
        } else {
            minimum
        }
        if (value < minimum) {
            return minimum
        }
        if (value > upper) {
            return upper
        }
        return value
    }

    public static func adjustValue(value: Int64, direction: Int64, minimum: Int64, maximum: Int64, step: Int64): Int64 {
        let safeStep = if (step > 0) {
            step
        } else {
            1
        }
        return clampValue(value.saturatingAdd(direction.saturatingMul(safeStep)), minimum, maximum)
    }

    public static func valueForPointer(pointer: Int64, trackOrigin: Int64, trackLength: Int64, minimum: Int64,
        maximum: Int64, step: Int64): Int64 {
        let upper = if (maximum >= minimum) {
            maximum
        } else {
            minimum
        }
        let span = if (trackLength > 0) {
            trackLength
        } else {
            1
        }
        let offset = if (pointer <= trackOrigin) {
            0
        } else if (pointer >= trackOrigin + span) {
            span
        } else {
            pointer - trackOrigin
        }
        let raw = minimum.saturatingAdd((upper - minimum).saturatingMul(offset).saturatingAdd(span / 2) / span)
        let safeStep = if (step > 0) {
            step
        } else {
            1
        }
        let stepped = minimum + ((raw - minimum) / safeStep) * safeStep
        return clampValue(stepped, minimum, upper)
    }
}

/// Cross-axis alignment for row/column children.  Start is the historical
/// default, stretch uses the available cross-axis size, and center/end leave
/// deliberate breathing room without changing node identity.
public let CJGUI_COMPOSABLE_UI_ALIGN_START: Int64 = 1

public let CJGUI_COMPOSABLE_UI_ALIGN_CENTER: Int64 = 2

public let CJGUI_COMPOSABLE_UI_ALIGN_END: Int64 = 3

public let CJGUI_COMPOSABLE_UI_ALIGN_STRETCH: Int64 = 4

// The native composable-scene ABI has a fixed 1,024-node ceiling. A virtual
// list therefore keeps a substantially smaller hard cap for its own rows,
// leaving room for the surrounding application tree and for a row to contain
// more than one node. This is a projection bound only; it never truncates the
// logical source count or changes its selection/scroll truth.
public let CJGUI_COMPOSABLE_UI_MAX_VIRTUAL_MATERIALIZED_ROWS: Int64 = 128

/// Platform-independent roles carried by an accepted control scene. These
/// numbers are transport values, never AppKit roles or business permissions.
public let CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO: Int64 = 0

public let CJGUI_COMPOSABLE_UI_SEMANTIC_TAB_GROUP: Int64 = 1

public let CJGUI_COMPOSABLE_UI_SEMANTIC_TAB: Int64 = 2

public let CJGUI_COMPOSABLE_UI_SEMANTIC_SCROLL_AREA: Int64 = 3

public let CJGUI_COMPOSABLE_UI_SEMANTIC_TREE: Int64 = 4

public let CJGUI_COMPOSABLE_UI_SEMANTIC_TREE_ROW: Int64 = 5

public let CJGUI_COMPOSABLE_UI_SEMANTIC_BUTTON: Int64 = 6

public let CJGUI_COMPOSABLE_UI_SEMANTIC_CHECKBOX: Int64 = 7

/// Popup/menu semantic roles added by Wave 14 U2. These are transport values
/// in the same stable numbering space as 0..7; native AppKit role mapping is a
/// separate projection. `8`/`9` are generic triggers that expose the accepted
/// expanded state, `10`/`11` name an owned menu and its items, and `12` names a
/// dialog so assistive technology can announce a destination instead of an
/// unqualified focus change.
public let CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON: Int64 = 8

public let CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON: Int64 = 9

public let CJGUI_COMPOSABLE_UI_SEMANTIC_MENU: Int64 = 10

public let CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM: Int64 = 11

public let CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG: Int64 = 12

/// Highest role the declaration, preparation and scene validators accept. It is
/// a transport bound only; it is never an AppKit enum or business permission.
public let CJGUI_COMPOSABLE_UI_SEMANTIC_MAX_ROLE: Int64 = 12

/// Stability: experimental.
public class CjguiComposableUiColor {
    public let red: Float64
    public let green: Float64
    public let blue: Float64
    public let alpha: Float64
    public init(red: Float64, green: Float64, blue: Float64, alpha: Float64) {
        this.red = red
        this.green = green
        this.blue = blue
        this.alpha = alpha
    }
    /// `None` when every component is finite; otherwise a stable, readable
    /// reason. Finite components are stored exactly as declared (alpha 0 is a
    /// legal fully transparent colour); only NaN and +/-Infinity are refused.
    /// The decision is the shared effect contract, so the handwritten and the
    /// generated token paths agree.
    public func rejectionReason(): ?String {
        return CjguiComposableUiEffectValidation.colorRejectionReason(this)
    }
}

public class CjguiComposableUiRect {
    public let x: Int64
    public let y: Int64
    public let width: Int64
    public let height: Int64
    public init(x: Int64, y: Int64, width: Int64, height: Int64) {
        this.x = x
        this.y = y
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
    }
    public func contains(x: Int64, y: Int64): Bool {
        return x >= this.x && y >= this.y && x < this.x + width && y < this.y + height
    }
    public func intersect(other: CjguiComposableUiRect): CjguiComposableUiRect {
        let left = if (x > other.x) {
            x
        } else {
            other.x
        }
        let top = if (y > other.y) {
            y
        } else {
            other.y
        }
        let rightValue = if (x + width < other.x + other.width) {
            x + width
        } else {
            other.x + other.width
        }
        let bottomValue = if (y + height < other.y + other.height) {
            y + height
        } else {
            other.y + other.height
        }
        return CjguiComposableUiRect(left, top, rightValue - left, bottomValue - top)
    }
}

/// One original clipping shape in the resolved scene.  Keeping this separate
/// from the intersection bounding box avoids changing a rounded ancestor into
/// a smaller, incorrectly rounded rectangle when descendants are offset.
/// The native bridge carries the same bounded sequence; it never recreates an
/// AppKit containment tree.
///
/// `ownerIdentity` names the node that CREATED this clip, so a consumer can
/// resolve the real ancestor chain by identity instead of guessing it from equal
/// rectangles. Two siblings can overlap exactly, and equal geometry is not
/// evidence of containment.
public class CjguiComposableUiClipConstraint {
    public let rect: CjguiComposableUiRect
    public let cornerRadius: Int64
    /// Stable identity of the clipping node (`CjguiComposableUiLayoutNode.identityKey`),
    /// empty only for a constraint built by hand outside the layout engine.
    public let ownerIdentity: String
    public init(rect: CjguiComposableUiRect, cornerRadius!: Int64 = 0, ownerIdentity!: String = "") {
        this.rect = rect
        this.ownerIdentity = ownerIdentity
        let limit = if (rect.width < rect.height) {
            rect.width / 2
        } else {
            rect.height / 2
        }
        let nonnegative = if (cornerRadius < 0) {
            0
        } else {
            cornerRadius
        }
        this.cornerRadius = if (nonnegative > limit) {
            limit
        } else {
            nonnegative
        }
    }
    public func contains(x: Int64, y: Int64): Bool {
        if (!rect.contains(x, y) || cornerRadius <= 0) {
            return rect.contains(x, y)
        }
        let left = rect.x;
        let top = rect.y
        let right = rect.x + rect.width;
        let bottom = rect.y + rect.height
        let centreX = if (x < left + cornerRadius) {
            left + cornerRadius
        } else if (x >= right - cornerRadius) {
            right - cornerRadius - 1
        } else {
            x
        }
        let centreY = if (y < top + cornerRadius) {
            top + cornerRadius
        } else if (y >= bottom - cornerRadius) {
            bottom - cornerRadius - 1
        } else {
            y
        }
        let dx = x - centreX;
        let dy = y - centreY
        return dx * dx + dy * dy <= cornerRadius * cornerRadius
    }
}

let CJGUI_COMPOSABLE_UI_MAX_CLIP_CONSTRAINTS: Int64 = 4
