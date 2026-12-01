package cjgui

import std.collection.*

/// Shared size constraints and integer distribution for layout containers.
class CjguiComposableUiLayoutAllocation {
    static func distributeGrowth(values: ArrayList<Int64>, children: ArrayList<CjguiComposableUiNode>,
        surplus: Int64, totalGrow: Int64, horizontal: Bool): Unit {
        if (surplus <= 0 || totalGrow <= 0) {
            return
        }
        var remaining = surplus
        while (remaining > 0) {
            // Recompute the denominator after each capped allocation.  A
            // child that has reached its maximum can no longer consume a
            // share, so its leftover belongs to the still-flexible siblings.
            var activeGrow: Int64 = 0
            var index: Int64 = 0
            while (index < values.size) {
                let child = children[index]
                let grow = if (horizontal) {
                    child.style.growX
                } else {
                    child.style.growY
                }
                let maximum = if (horizontal) {
                    maximumWidth(child)
                } else {
                    maximumHeight(child)
                }
                if (grow > 0 && (maximum <= 0 || values[index] < maximum)) {
                    activeGrow += grow
                }
                index += 1
            }
            if (activeGrow <= 0) {
                return
            }

            let roundSurplus = remaining
            var accepted: Int64 = 0
            index = 0
            while (index < values.size) {
                let child = children[index]
                let grow = if (horizontal) {
                    child.style.growX
                } else {
                    child.style.growY
                }
                let maximum = if (horizontal) {
                    maximumWidth(child)
                } else {
                    maximumHeight(child)
                }
                if (grow > 0 && (maximum <= 0 || values[index] < maximum)) {
                    let requested = roundSurplus * grow / activeGrow
                    let capacity = if (maximum > 0) {
                        maximum - values[index]
                    } else {
                        requested
                    }
                    let allocation = if (capacity < requested) {
                        capacity
                    } else {
                        requested
                    }
                    values[index] += allocation
                    accepted += allocation
                }
                index += 1
            }
            if (accepted > 0) {
                remaining -= accepted
            } else {
                // Integer division may leave fewer pixels than any weighted
                // share. Assign those one at a time in child order so a
                // layout is stable across frames while still consuming space.
                index = 0
                while (remaining > 0 && index < values.size) {
                    let child = children[index]
                    let grow = if (horizontal) {
                        child.style.growX
                    } else {
                        child.style.growY
                    }
                    let maximum = if (horizontal) {
                        maximumWidth(child)
                    } else {
                        maximumHeight(child)
                    }
                    if (grow > 0 && (maximum <= 0 || values[index] < maximum)) {
                        values[index] += 1
                        remaining -= 1
                    }
                    index += 1
                }
            }
        }
    }

    static func shrinkToFit(values: ArrayList<Int64>, children: ArrayList<CjguiComposableUiNode>,
        overflow: Int64, horizontal: Bool): Unit {
        var remaining = overflow;
        var index: Int64 = 0
        while (remaining > 0 && index < values.size) {
            let minimum = if (horizontal) {
                minimumWidth(children[index])
            } else {
                minimumHeight(children[index])
            }
            let reducible = if (values[index] > minimum) {
                values[index] - minimum
            } else {
                0
            }
            let reduction = if (reducible < remaining) {
                reducible
            } else {
                remaining
            }
            values[index] -= reduction
            remaining -= reduction
            index += 1
        }
    }

    static func usesHorizontalFlow(node: CjguiComposableUiNode, innerWidth: Int64): Bool {
        if (node.nodeKind != CJGUI_COMPOSABLE_UI_HORIZONTAL) { return false }
        if (let Some(spec) <- node.layoutSpec) {
            if (spec.mode == CJGUI_COMPOSABLE_UI_LAYOUT_ADAPTIVE_ROW) {
                return innerWidth >= spec.stackBelow
            }
        }
        return true
    }

    static func textContentWidth(outerWidth: Int64): Int64 {
        let inset = CJGUI_COMPOSABLE_UI_TEXT_HORIZONTAL_INSET * 2
        return if (outerWidth > inset) {
            outerWidth - inset
        } else {
            1
        }
    }

    static func alignedOrigin(origin: Int64, available: Int64, size: Int64, alignment: Int64): Int64 {
        if (alignment == CJGUI_COMPOSABLE_UI_ALIGN_CENTER) {
            return origin + (available - size) / 2
        }
        if (alignment == CJGUI_COMPOSABLE_UI_ALIGN_END) {
            return origin + available - size
        }
        return origin
    }

    static func constrainedLength(intrinsic: Int64, fixed: Int64, minimum: Int64, maximum: Int64, ideal: Int64): Int64 {
        var value = if (fixed > 0) {
            fixed
        } else if (ideal > 0) {
            ideal
        } else {
            intrinsic
        }
        if (value < minimum) {
            value = minimum
        }
        if (maximum > 0 && value > maximum) {
            value = maximum
        }
        return value
    }

    private static func minimumWidth(node: CjguiComposableUiNode): Int64 {
        return if (node.style.fixedWidth > 0) {
            node.style.fixedWidth
        } else {
            node.style.minWidth
        }
    }

    private static func maximumWidth(node: CjguiComposableUiNode): Int64 {
        return if (node.style.fixedWidth > 0) {
            node.style.fixedWidth
        } else {
            node.style.maxWidth
        }
    }

    private static func minimumHeight(node: CjguiComposableUiNode): Int64 {
        return if (node.style.fixedHeight > 0) {
            node.style.fixedHeight
        } else {
            node.style.minHeight
        }
    }

    private static func maximumHeight(node: CjguiComposableUiNode): Int64 {
        return if (node.style.fixedHeight > 0) {
            node.style.fixedHeight
        } else {
            node.style.maxHeight
        }
    }
}
