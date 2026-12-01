package cjgui

/// Scene equality controls reuse and replacement of accepted native paint.
class CjguiComposableUiProjectionComparison {
    static func tabsBindingOwner(state: ?CjguiComposableUiTabsState): Int64 {
        return if (let Some(value) <- state) { value.viewStateIdentity() } else { 0 }
    }

    static func sameTabsBinding(left: ?CjguiComposableUiTabsState, leftPage: String,
        right: ?CjguiComposableUiTabsState, rightPage: String): Bool {
        return left.isSome() == right.isSome() && tabsBindingOwner(left) == tabsBindingOwner(right) &&
            leftPage == rightPage
    }

    /// Runs are part of the rendered scene. A run-only change (a caret mark, an inline
    /// tint, a new bold span) must count as a SCENE CHANGE: otherwise the refresh takes
    /// the "same scene, nothing to submit" branch, the native side never commits, and the
    /// change is never rasterized -- which is exactly why the caret was never painted
    /// (root cause confirmed against the commit numbers). Comparing the SAME encoding the
    /// renderer consumes keeps this comparison and the native texture key in step.
    private static func sameTextStyleRuns(left: Array<CjguiComposableUiTextStyleRun>,
        right: Array<CjguiComposableUiTextStyleRun>): Bool {
        if (left.size != right.size) {
            return false
        }
        var index: Int64 = 0
        while (index < left.size) {
            if (left[index].encoded() != right[index].encoded()) {
                return false
            }
            index += 1
        }
        return true
    }

    static func sameLayoutNode(left: CjguiComposableUiLayoutNode, right: CjguiComposableUiLayoutNode): Bool {
        // Both native packet paths may reuse a visually identical scroll
        // node. Its viewport binding must still be restaged so native receives
        // the new semantic binding key and retires the old animated AX proxy.
        let leftViewport = match (left.scrollViewport) {
            case Some(viewport) => viewport.viewStateIdentity()
            case None => 0
        }
        let rightViewport = match (right.scrollViewport) {
            case Some(viewport) => viewport.viewStateIdentity()
            case None => 0
        }
        if (leftViewport != rightViewport) { return false }
        let sameIdentity = left.nodeId == right.nodeId && left.semanticId == right.semanticId && left.nodeKind == right
            .nodeKind && left.label == right.label && left.value == right.value && left.actionName == right.actionName &&
            left.resourceId == right.resourceId && left.fieldId == right.fieldId && left.operationActionName == right
            .operationActionName && left.operationResourceId == right.operationResourceId && left.displayValueRole == right
            .displayValueRole && left.imageResourcePath == right.imageResourcePath && left.imageResourceId == right
            .imageResourceId && left.imageResourceVersion == right.imageResourceVersion && left.imageContentMode == right
            .imageContentMode && left.isEnabled == right.isEnabled && left.isReadOnly == right.isReadOnly &&
            left.tabInsertsText == right.tabInsertsText && left.inputScopeId == right.inputScopeId && left.layerId == right
            .layerId && left.layerKind == right.layerKind && left.semanticRole == right.semanticRole &&
            left.semanticLabel == right.semanticLabel && left.semanticHelp == right.semanticHelp && left.semanticSelected == right.semanticSelected &&
            left.semanticExpandable == right.semanticExpandable && left.semanticExpanded == right.semanticExpanded &&
            left.semanticLevel == right.semanticLevel && left.semanticKey == right.semanticKey &&
            left.semanticParentKey == right.semanticParentKey && left.semanticIncarnation == right.semanticIncarnation &&
            left.pointerControlMinimum == right.pointerControlMinimum &&
            left.pointerControlMaximum == right.pointerControlMaximum && left.pointerControlRole == right.pointerControlRole &&
            sameTabsBinding(left.tabsState, left.tabsPageKey, right.tabsState, right.tabsPageKey)
        if (!sameIdentity) {
            return false
        }
        // The effect owner's relative subtree span is part of its native
        // declaration. Retaining the same paint/rectangle does not retain the
        // span when children are added or removed from a full candidate.
        // Restage that owner before native validates the candidate topology.
        if (left.subtreeNodeCount != right.subtreeNodeCount &&
            (left.style.effectGroup.isSome() || right.style.effectGroup.isSome())) {
            return false
        }
        // A neutral group can skip paint updates, but the native POD still
        // owns its clipping chain. A page switch can change that chain while
        // leaving this group's visible fill and layout rectangle unchanged.
        // Reusing the old POD would disagree with the candidate's exact
        // geometry sidecar and, worse, retain the old accepted clip.
        let leftClips = left.clipConstraints()
        let rightClips = right.clipConstraints()
        if (leftClips.size != rightClips.size) { return false }
        var clipIndex: Int64 = 0
        while (clipIndex < leftClips.size) {
            let oldClip = leftClips[clipIndex]
            let newClip = rightClips[clipIndex]
            if (!sameRect(oldClip.rect, newClip.rect) || oldClip.cornerRadius != newClip.cornerRadius ||
                oldClip.ownerIdentity != newClip.ownerIdentity) {
                return false
            }
            clipIndex += 1
        }
        // Layout groups with neither fill nor visible border have no native
        // DRAW, so their bounds may differ solely because a child was
        // reparented; evaluate that relationship below, not as a fake visual
        // scene change. The shortcut is only valid while the group carries NO
        // input behavior and no displacement (B, 2026-09-28): a transparent
        // group that declares wheel eligibility or pointer delivery IS part of
        // the accepted input projection, and a displaced group's own bounds
        // decide where its content responds. Both cases must reach
        // sameRect/sameStyle so the staged native node (and the wheel region it
        // routes) follows the declaration instead of keeping the old facts.
        if (isVisuallyNeutralGroup(left) && isVisuallyNeutralGroup(right) &&
            !cjguiComposableUiGroupCarriesInputOrDisplacement(left.style) &&
            !cjguiComposableUiGroupCarriesInputOrDisplacement(right.style)) {
            return true
        }
        return sameRect(left.bounds, right.bounds) && sameRect(left.clip, right.clip) && sameStyle(left.style,
            right.style) && sameTextStyleRuns(left.textStyleRuns, right.textStyleRuns)
    }

    static func isVisuallyNeutralGroup(node: CjguiComposableUiLayoutNode): Bool {
        let isGroup = node.nodeKind == CJGUI_COMPOSABLE_UI_VERTICAL || node.nodeKind == CJGUI_COMPOSABLE_UI_HORIZONTAL
        if (!isGroup) {
            return false
        }
        // An effect group composites its descendants and may sample the
        // backdrop even when this node has no fill or border. It must reach
        // sameStyle so a declaration change restages the native group node.
        if (node.style.effectGroup.isSome()) {
            return false
        }
        // A visible shadow or valid gradient also makes this node paint.
        if (let Some(shadow) <- node.style.shadow) {
            if (shadow.isVisible()) {
                return false
            }
        }
        if (let Some(gradient) <- node.style.gradient) {
            if (gradient.isValid()) {
                return false
            }
        }
        return node.style.background.alpha <= 0.0 && (node.style.borderWidth <= 0 || node.style.border.alpha <= 0.0)
    }

    static func sameComponentTree(left: CjguiComposableUiNode, right: CjguiComposableUiNode): Bool {
        if (left.nodeId != right.nodeId || left.semanticId != right.semanticId || left.nodeKind != right.nodeKind ||
            left.label != right.label || left.value != right.value || left.actionName != right.actionName ||
            left.resourceId != right.resourceId || left.fieldId != right.fieldId || left.operationActionName != right
            .operationActionName || left.operationResourceId != right.operationResourceId || left.displayValueRole != right
            .displayValueRole || left.imageResourcePath != right.imageResourcePath || left.imageResourceId != right
            .imageResourceId || left.imageResourceVersion != right.imageResourceVersion || left.imageContentMode != right
            .imageContentMode || left.isEnabled != right.isEnabled || left.isReadOnly != right.isReadOnly ||
            left.tabInsertsText != right.tabInsertsText || left.scrollOffset != right.scrollOffset || left.layerId() !=
            right.layerId() || left.layerKind() != right.layerKind() || left.layerOwnerSemanticId() !=
            right.layerOwnerSemanticId() || left.layerAnchorNodeId() != right.layerAnchorNodeId() ||
            left.layerAnchorAtPoint() != right.layerAnchorAtPoint() ||
            left.layerAnchorPointX() != right.layerAnchorPointX() ||
            left.layerAnchorPointY() != right.layerAnchorPointY() ||
            left.layerIsModal() != right.layerIsModal() || left.layerInitialFocusNodeId() !=
            right.layerInitialFocusNodeId() || left.semanticRole != right.semanticRole ||
            left.semanticLabel != right.semanticLabel || left.semanticHelp != right.semanticHelp || left.semanticSelected != right.semanticSelected ||
            left.semanticExpandable != right.semanticExpandable || left.semanticExpanded != right.semanticExpanded ||
            left.semanticLevel != right.semanticLevel || left.semanticKey != right.semanticKey ||
            left.semanticParentKey != right.semanticParentKey ||
            left.semanticIncarnation != right.semanticIncarnation ||
            !sameTabsBinding(left.tabsState, left.tabsPageKey, right.tabsState, right.tabsPageKey) ||
            !sameStyle(left.style, right.style) ||
            !sameTextStyleRuns(left.textStyleRuns, right.textStyleRuns)) {
            return false
        }
        let leftChildren = left.children();
        let rightChildren = right.children()
        if (leftChildren.size != rightChildren.size) {
            return false
        }
        var index: Int64 = 0
        while (index < leftChildren.size) {
            if (!sameComponentTree(leftChildren[index], rightChildren[index])) {
                return false
            }
            index += 1
        }
        return true
    }

    static func sameStyle(left: CjguiComposableUiStyle, right: CjguiComposableUiStyle): Bool {
        return sameColor(left.background, right.background) && sameColor(left.border, right.border) && sameColor(
            left.textColor, right.textColor) && left.padding == right.padding && left.gap == right.gap &&
            left.fixedWidth == right.fixedWidth && left.fixedHeight == right.fixedHeight && left.growX == right.growX &&
            left.growY == right.growY && left.borderWidth == right.borderWidth && left.cornerRadius == right
            .cornerRadius && sameCornerRadii(left.cornerRadii, right.cornerRadii) && left.clipsContent == right.clipsContent && left.fontSize == right.fontSize &&
            left.fontWeight == right.fontWeight && left.fontFamily == right.fontFamily &&
            left.letterSpacing == right.letterSpacing && left.lineHeight == right.lineHeight &&
            left.textMaxLines == right.textMaxLines && left.textOverflow == right.textOverflow && left.minWidth == right
            .minWidth && left.maxWidth == right.maxWidth && left.idealWidth == right.idealWidth && left.minHeight == right
            .minHeight && left.maxHeight == right.maxHeight && left.idealHeight == right.idealHeight && left.alignX == right
            .alignX && left.alignY == right.alignY && left.contentAlignX == right.contentAlignX &&
            left.contentAlignY == right.contentAlignY && left.offsetX == right.offsetX && left.offsetY == right.offsetY &&
            // 绘制用 scale 是解析后视觉输出的一部分：只改 1.5x→1.0x 也必须进入 native，
            // 不能被当成语义等价刷新而保留上一张画面。
            left.scaleX == right.scaleX && left.scaleY == right.scaleY &&
            left.translateX == right.translateX && left.translateY == right.translateY &&
            left.wheelScrollable == right.wheelScrollable && left.scrollContentAlignY == right.scrollContentAlignY &&
            left.pointerInteractive == right.pointerInteractive && sameShadow(left.shadow, right.shadow) && sameGradient(
            left.gradient, right.gradient) && sameEffectGroup(left.effectGroup, right.effectGroup) &&
            left.zIndex == right.zIndex && left.rotateDegrees == right.rotateDegrees &&
            sameOptionalColor(left.iconTint, right.iconTint)
    }

    /// Effects must compare field by field: changing ONLY a shadow/gradient
    /// parameter has to invalidate the staged native node, otherwise the
    /// picture keeps the previous effect. None equals None, Some compares all
    /// declared values and a mixed pair is never equal.
    private static func sameCornerRadii(left: ?CjguiComposableUiCornerRadii, right: ?CjguiComposableUiCornerRadii): Bool {
        if (let Some(leftValue) <- left) {
            if (let Some(rightValue) <- right) {
                return leftValue.topLeft == rightValue.topLeft && leftValue.topRight == rightValue.topRight &&
                    leftValue.bottomRight == rightValue.bottomRight && leftValue.bottomLeft == rightValue.bottomLeft
            }
            return false
        }
        return right.isNone()
    }

    private static func sameShadow(left: ?CjguiComposableUiShadowStyle, right: ?CjguiComposableUiShadowStyle): Bool {
        if (let Some(leftValue) <- left) {
            if (let Some(rightValue) <- right) {
                return sameColor(leftValue.color, rightValue.color) && leftValue.offsetX == rightValue.offsetX &&
                    leftValue.offsetY == rightValue.offsetY && leftValue.blurRadius == rightValue.blurRadius &&
                    leftValue.spread == rightValue.spread
            }
            return false
        }
        if (let Some(_) <- right) {
            return false
        }
        return true
    }

    private static func sameGradient(left: ?CjguiComposableUiLinearGradient, right: ?CjguiComposableUiLinearGradient): Bool {
        if (let Some(leftValue) <- left) {
            if (let Some(rightValue) <- right) {
                if (leftValue.startX != rightValue.startX || leftValue.startY != rightValue.startY || leftValue.endX != rightValue
                    .endX || leftValue.endY != rightValue.endY) {
                    return false
                }
                if (leftValue.stops.size != rightValue.stops.size) {
                    return false
                }
                var index: Int64 = 0
                while (index < leftValue.stops.size) {
                    if (leftValue.stops[index].position != rightValue.stops[index].position ||
                        !sameColor(leftValue.stops[index].color, rightValue.stops[index].color)) {
                        return false
                    }
                    index += 1
                }
                return true
            }
            return false
        }
        if (let Some(_) <- right) {
            return false
        }
        return true
    }

    private static func sameEffectGroup(left: ?CjguiComposableUiEffectGroup, right: ?CjguiComposableUiEffectGroup): Bool {
        if (let Some(leftValue) <- left) {
            if (let Some(rightValue) <- right) {
                if (leftValue.opacity != rightValue.opacity || leftValue.blendMode != rightValue.blendMode ||
                    leftValue.backdropBlurRadiusPoints != rightValue.backdropBlurRadiusPoints ||
                    leftValue.backdropBlurFallback != rightValue.backdropBlurFallback) {
                    return false
                }
                if (let Some(leftMask) <- leftValue.mask) {
                    if (let Some(rightMask) <- rightValue.mask) {
                        if (leftMask.startX != rightMask.startX || leftMask.startY != rightMask.startY ||
                            leftMask.endX != rightMask.endX || leftMask.endY != rightMask.endY ||
                            leftMask.stops.size != rightMask.stops.size) {
                            return false
                        }
                        var index: Int64 = 0
                        while (index < leftMask.stops.size) {
                            if (leftMask.stops[index].position != rightMask.stops[index].position ||
                                leftMask.stops[index].alpha != rightMask.stops[index].alpha) {
                                return false
                            }
                            index += 1
                        }
                        return true
                    }
                    return false
                }
                return rightValue.mask.isNone()
            }
            return false
        }
        return right.isNone()
    }

    static func sameColor(left: CjguiComposableUiColor, right: CjguiComposableUiColor): Bool {
        return left.red == right.red && left.green == right.green && left.blue == right.blue && left.alpha == right
            .alpha
    }

    private static func sameOptionalColor(left: ?CjguiComposableUiColor, right: ?CjguiComposableUiColor): Bool {
        if (let Some(leftValue) <- left) {
            if (let Some(rightValue) <- right) {
                return sameColor(leftValue, rightValue)
            }
            return false
        }
        return right.isNone()
    }

    static func sameRect(left: CjguiComposableUiRect, right: CjguiComposableUiRect): Bool {
        return left.x == right.x && left.y == right.y && left.width == right.width && left.height == right.height
    }
}
