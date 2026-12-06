package cjgui

import std.collection.*
import std.env.*

/// Immutable accepted text and focus basis for a candidate's native wire row.
struct CjguiWindowNodeFacts {
    let window: Int64
    let acceptedScene: CjguiComposableUiScene
    let focusNode: Int64
    let focusResource: Int64
    let focusKind: Int64
    let acceptedOwnerRevision: Int64
    let pendingText: CjguiWindowLocalTextValue
    let textPointerRegions: ?CjguiComposableUiTextPointerRegionProvider

    init(window: Int64, acceptedScene: CjguiComposableUiScene, focusNode: Int64,
        focusResource: Int64, focusKind: Int64, acceptedOwnerRevision: Int64, pendingText: CjguiWindowLocalTextValue,
        textPointerRegions: ?CjguiComposableUiTextPointerRegionProvider) {
        this.window = window
        this.acceptedScene = acceptedScene
        this.focusNode = focusNode
        this.focusResource = focusResource
        this.focusKind = focusKind
        this.acceptedOwnerRevision = acceptedOwnerRevision
        this.pendingText = pendingText
        this.textPointerRegions = textPointerRegions
    }
}

/// Encodes both paced packet rows and synchronous writes from the same accepted
/// node facts. The caller retains the actual scene submission and rollback.
class CjguiWindowSceneNodeWriter {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let instanceToken: Int64
    private let scenes: CjguiWindowScenePublication
    private let projectedFocus: CjguiWindowFocusState
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let localText: CjguiWindowLocalTextState
    private let controller: CjguiComposableUiController
    private let textBinding: CjguiWindowTextBinding
    private let proxyRecovery: CjguiWindowProxyRecovery
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let composition: CjguiWindowComposition
    private let nativeOutcome: CjguiWindowNativeOutcome

    init(nativeLifetime: CjguiWindowNativeLifetime, instanceToken: Int64, scenes: CjguiWindowScenePublication,
        projectedFocus: CjguiWindowFocusState, projectionRevisions: CjguiWindowProjectionRevisions,
        localText: CjguiWindowLocalTextState, controller: CjguiComposableUiController,
        textBinding: CjguiWindowTextBinding, proxyRecovery: CjguiWindowProxyRecovery,
        acceptedSemanticBindings: CjguiWindowSemanticBindings, composition: CjguiWindowComposition,
        nativeOutcome: CjguiWindowNativeOutcome) {
        this.nativeLifetime = nativeLifetime
        this.instanceToken = instanceToken
        this.scenes = scenes
        this.projectedFocus = projectedFocus
        this.projectionRevisions = projectionRevisions
        this.localText = localText
        this.controller = controller
        this.textBinding = textBinding
        this.proxyRecovery = proxyRecovery
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.composition = composition
        this.nativeOutcome = nativeOutcome
    }

    func candidateOwnedTextBasis(): CjguiCandidateOwnedTextBasis {
        let awaitingCalibration = match (textBinding.session) {
            case Some(session) => session.awaitingCalibration()
            case None => false
        }
        return CjguiCandidateOwnedTextBasis(proxyRecovery, textBinding.surface.nodeId, textBinding.surface.resourceId,
            textBinding.surface.nodeKind, textBinding.session.isSome(), awaitingCalibration)
    }

    private func nodeStagingFacts(): CjguiWindowNodeFacts {
        return CjguiWindowNodeFacts(instanceToken, scenes.input,
            projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind, projectionRevisions.acceptedOwnerRevision, localText.pending(),
            controller as CjguiComposableUiTextPointerRegionProvider)
    }

    func prepareSynchronousNodeText(node: CjguiComposableUiLayoutNode,
        candidate: CjguiComposableUiPreparedCandidate, hasBusinessOwnerRevisionProvider: Bool): Bool {
        let preserves = cjguiCandidateSynchronousNodeTextPreserves(node, candidate,
            hasBusinessOwnerRevisionProvider, projectionRevisions.acceptedOwnerRevision, localText.pending(),
            projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind, candidateOwnedTextBasis())
        if (!preserves) {
            composition.prepareReplacement(node, nativeLifetime, scenes, textBinding)
        }
        return preserves
    }

    func preparedPreserveBasisStillMatches(candidate: CjguiComposableUiPreparedCandidate): Bool {
        return cjguiCandidatePreparedPreserveBasisStillMatches(candidate,
            (controller as CjguiComposableUiBusinessOwnerRevisionProvider).isSome(),
            projectionRevisions.acceptedOwnerRevision, localText.pending(), projectedFocus.nodeId, projectedFocus.resourceId,
            projectedFocus.nodeKind, candidateOwnedTextBasis())
    }

    @When[os == "Windows"]
    func traceSmallDisplayTransport(stage: String, preparation: UInt64, scene: Int64,
        owner: Int64, node: CjguiComposableUiLayoutNode, value: String, preserve: Bool, instanceToken: Int64, sessionToken: UInt64): Unit {
        if (!cjguiEditableTextFocusKind(node.nodeKind) || node.value.size > 32 || value.size > 32) { return }
        if (getVariable("CJGUI_WINDOWS_TRACE_TIMING") != Some("1")) { return }
        let digits = "0123456789abcdef".toArray()
        let layoutHex = ArrayList<UInt8>()
        for (byte in node.value.toArray()) {
            layoutHex.add(digits[Int64(byte / 16u8)]); layoutHex.add(digits[Int64(byte % 16u8)])
        }
        let valueHex = ArrayList<UInt8>()
        for (byte in value.toArray()) {
            valueHex.add(digits[Int64(byte / 16u8)]); valueHex.add(digits[Int64(byte % 16u8)])
        }
        getStdOut().writeln("CJGUI_WINDOWS_DISPLAY stage=${stage} instance=${instanceToken} session=${sessionToken} prep=${preparation} scene=${scene} owner=${owner} node=${node.nodeId} resource=${node.resourceId} layout_bytes=${node.value.size} value_bytes=${value.size} preserve=${preserve} layout_hex=${String.fromUtf8(layoutHex.toArray())} value_hex=${String.fromUtf8(valueHex.toArray())}")
        getStdOut().flush()
    }
    @When[os != "Windows"]
    func traceSmallDisplayTransport(stage: String, preparation: UInt64, scene: Int64,
        owner: Int64, node: CjguiComposableUiLayoutNode, value: String, preserve: Bool, instanceToken: Int64, sessionToken: UInt64): Unit {}


    func freezePreparedNode(candidate: CjguiComposableUiPreparedCandidate, index: Int64,
        hasBusinessOwnerRevisionProvider: Bool, resourceCompletionChanged: Bool): CjguiComposableUiPreparedNodePacket {
        let facts = nodeStagingFacts()
        let node = candidate.packet.sceneNodes[index]
        let previousNodes = candidate.packet.previousNodes
        let (scope, previousScope) = candidate.packet.scopesForNode(index, node)
        let completionNeedsImageRestage = resourceCompletionChanged &&
            node.nodeKind == CJGUI_COMPOSABLE_UI_IMAGE
        let style = node.style
        let preservesOwnerStableText = node.nodeId == facts.focusNode && cjguiPreservesOwnerStableText(
            candidate.previousScene.nodeForId(node.nodeId), node, facts.acceptedOwnerRevision,
            candidate.businessOwnerRevision, facts.focusNode, facts.focusResource, facts.focusKind)
        let preservesRecentLocalText = node.nodeId == facts.pendingText.nodeId &&
            node.resourceId == facts.pendingText.resourceId && node.nodeKind == facts.pendingText.nodeKind &&
            cjguiEditableTextFocusKind(node.nodeKind) && node.value == facts.pendingText.value &&
            facts.focusNode == node.nodeId && facts.focusResource == node.resourceId &&
            facts.focusKind == node.nodeKind && cjguiLocalTextOwnerRevisionMatches(
            hasBusinessOwnerRevisionProvider, facts.pendingText.revision, candidate.businessOwnerRevision) &&
            cjguiSameFocusedTextBinding(candidate.previousScene.nodeForId(node.nodeId), node,
                facts.focusNode, facts.focusResource, facts.focusKind)
        let preservesActiveLocalText = candidateOwnedTextBasis().mayPreserveActiveLocalText(node,
            preservesRecentLocalText, preservesOwnerStableText)
        let nativeNode = encodeNode(node, candidate.paintScene.version, scope, preservesActiveLocalText,
            composableNativeFontWeight(style.fontWeight), facts.textPointerRegions,
            { => acceptedSemanticBindings.candidateEpoch(node, candidate.paintScene.version) })
        let geometrySource = candidate.paintScene.visualGeometryAt(index)
        let clipCount = geometrySource.clipCount()
        var geometry = CjguiInternalRendererComposableGeometry()
        geometry.nodeId = UInt64(node.nodeId)
        geometry.clipCount = UInt32(clipCount)
        geometry.translateX = geometrySource.translateX
        geometry.translateY = geometrySource.translateY
        geometry.scaleX = geometrySource.scaleX
        geometry.scaleY = geometrySource.scaleY
        if (clipCount > 0) { geometry.clip0X = geometrySource.clipTranslateX(0); geometry.clip0Y = geometrySource.clipTranslateY(0) }
        if (clipCount > 1) { geometry.clip1X = geometrySource.clipTranslateX(1); geometry.clip1Y = geometrySource.clipTranslateY(1) }
        if (clipCount > 2) { geometry.clip2X = geometrySource.clipTranslateX(2); geometry.clip2Y = geometrySource.clipTranslateY(2) }
        if (clipCount > 3) { geometry.clip3X = geometrySource.clipTranslateX(3); geometry.clip3Y = geometrySource.clipTranslateY(3) }
        var encodedRuns = ""
        if (let Some(value) <- candidate.packet.encodedRuns(node.nodeId)) { encodedRuns = value }
        // R7: this packet feeds the native staging label (the VISIBLE text).
        // It must be only what the widget declares as visible text - never a
        // semanticId fallback, which would draw internal ids. The accessible
        // name is carried separately in the packet's semanticLabel field.
        let label = node.label
        let packetValue = internalRendererComposableDisplayValue(node.value, preservesActiveLocalText)
        this.traceSmallDisplayTransport("freeze", candidate.preparationId, candidate.paintScene.version,
            candidate.businessOwnerRevision, node, packetValue, preservesActiveLocalText, facts.window, nativeLifetime.sessionToken)
        let canReuse = !completionNeedsImageRestage && index < previousNodes.size &&
            CjguiComposableUiProjectionComparison.sameLayoutNode(previousNodes[index], node) && previousScope == scope &&
            !(node.nodeId == facts.focusNode && cjguiEditableTextFocusKind(node.nodeKind)) &&
            node.nodeId != facts.pendingText.nodeId && !preservesActiveLocalText &&
            cjguiPreparedStringsEqual(previousNodes[index], node, label, packetValue, encodedRuns)
        return CjguiComposableUiPreparedNodePacket(node, nativeNode, geometry, label,
            packetValue, node.semanticId,
            cjguiWindowNativeSemanticBindingKey(node), node.semanticKey, node.semanticParentKey, node.semanticLabel, node.semanticHelp,
            encodedRuns, preservesActiveLocalText, !preservesActiveLocalText, !canReuse,
            facts.acceptedOwnerRevision, hasBusinessOwnerRevisionProvider,
            facts.pendingText.nodeId, facts.pendingText.resourceId, facts.pendingText.nodeKind,
            facts.pendingText.value, facts.pendingText.revision)
    }

    /// Preserve the scalar caller's wire choice (including the legacy
    /// interaction font weight) while sharing geometry and semantic packing.
    func encodeNode(node: CjguiComposableUiLayoutNode, projectionVersion: Int64, nativeInputScope: UInt64,
        preservesActiveLocalText: Bool, fontWeight: UInt32,
        textPointerRegions: ?CjguiComposableUiTextPointerRegionProvider, acceptedBinding: () -> UInt64): CjguiInternalRendererComposableNode {
        let style = node.style
        let clipConstraints = node.clipConstraints()
        let clip0 = if (clipConstraints.size > 0) { clipConstraints[0] } else {
            CjguiComposableUiClipConstraint(node.clip)
        }
        let clip1 = if (clipConstraints.size > 1) { clipConstraints[1] } else { clip0 }
        let clip2 = if (clipConstraints.size > 2) { clipConstraints[2] } else { clip1 }
        let clip3 = if (clipConstraints.size > 3) { clipConstraints[3] } else { clip2 }
        let (tabGroupId, tabSelected) = cjguiNativeTabStopMetadata(node)
        let effect = CjguiComposableUiNativeEffectProjection(style)
        var nativeNode = CjguiInternalRendererComposableNode(
            nodeId: UInt64(node.nodeId), projectionVersion: UInt64(projectionVersion),
            resourceId: node.resourceId, x: node.bounds.x, y: node.bounds.y,
            width: node.bounds.width, height: node.bounds.height, clipX: node.clip.x,
            clipY: node.clip.y, clipWidth: node.clip.width, clipHeight: node.clip.height,
            nodeKind: UInt32(node.nodeKind),
            isInteractive: if (node.canReceiveInput() || node.canReceiveFocus() || style.pointerInteractive) { 1u32 } else { 0u32 },
            isReadOnly: if (node.isReadOnly) { 1u32 } else { 0u32 },
            tabInsertsText: if (node.tabInsertsText) { 1u32 } else { 0u32 },
            preservesActiveLocalText: if (preservesActiveLocalText) { 1u32 } else { 0u32 },
            borderWidth: cjguiWindowNonnegativeUInt32(style.borderWidth), cornerRadius: Float64(style.cornerRadius),
            clipCornerRadius: Float64(node.clipCornerRadius), clipConstraintCount: UInt32(clipConstraints.size),
            clip0X: clip0.rect.x, clip0Y: clip0.rect.y, clip0Width: clip0.rect.width,
            clip0Height: clip0.rect.height, clip0CornerRadius: Float64(clip0.cornerRadius),
            clip1X: clip1.rect.x, clip1Y: clip1.rect.y, clip1Width: clip1.rect.width,
            clip1Height: clip1.rect.height, clip1CornerRadius: Float64(clip1.cornerRadius),
            clip2X: clip2.rect.x, clip2Y: clip2.rect.y, clip2Width: clip2.rect.width,
            clip2Height: clip2.rect.height, clip2CornerRadius: Float64(clip2.cornerRadius),
            clip3X: clip3.rect.x, clip3Y: clip3.rect.y, clip3Width: clip3.rect.width,
            clip3Height: clip3.rect.height, clip3CornerRadius: Float64(clip3.cornerRadius),
            fontSize: style.fontSize, fontWeight: fontWeight,
            fontFamily: composableFontFamilyCode(style.fontFamily),
                    textMaxLines: cjguiWindowNonnegativeUInt32(style.textMaxLines),
                    textOverflow: if (style.textOverflow == "ellipsis") { 1u32 } else { 0u32 },
                    letterSpacing: effect.letterSpacing,
                    lineHeightPoints: effect.lineHeightPoints,
                    maxLines: effect.maxLines,
                    ellipsisEnabled: effect.ellipsisEnabled,
                    cornerRadiiPresent: effect.cornerRadiiPresent,
                    cornerTopLeft: effect.cornerTopLeft,
                    cornerTopRight: effect.cornerTopRight,
                    cornerBottomRight: effect.cornerBottomRight,
                    cornerBottomLeft: effect.cornerBottomLeft,
                    zIndex: effect.zIndex,
                    rotateDegrees: effect.rotateDegrees,
                    iconTintRed: effect.iconTintRed, iconTintGreen: effect.iconTintGreen,
                    iconTintBlue: effect.iconTintBlue, iconTintAlpha: effect.iconTintAlpha,
            imageContentMode: if (node.imageContentMode == 2) { 2u32 } else { 1u32 },
            fillRed: style.background.red, fillGreen: style.background.green,
            fillBlue: style.background.blue, fillAlpha: style.background.alpha,
            borderRed: style.border.red, borderGreen: style.border.green,
            borderBlue: style.border.blue, borderAlpha: style.border.alpha,
            textRed: style.textColor.red, textGreen: style.textColor.green,
            textBlue: style.textColor.blue, textAlpha: style.textColor.alpha,
            inputScope: nativeInputScope, tabGroupId: tabGroupId, tabSelected: tabSelected,
            semanticRole: cjguiNativeSemanticRole(node),
            semanticState: cjguiNativeSemanticState(node, textPointerRegions),
            semanticLevel: node.semanticLevel, semanticIncarnation: node.semanticIncarnation,
            pointerControlMinimum: node.pointerControlMinimum, pointerControlMaximum: node.pointerControlMaximum,
            contentAlignX: style.contentAlignX, contentAlignY: style.contentAlignY,
            shadowPresent: effect.shadowPresent, shadowOffsetX: effect.shadowOffsetX,
            shadowOffsetY: effect.shadowOffsetY, shadowBlurRadius: effect.shadowBlurRadius,
            shadowSpread: effect.shadowSpread, shadowRed: effect.shadowRed,
            shadowGreen: effect.shadowGreen, shadowBlue: effect.shadowBlue, shadowAlpha: effect.shadowAlpha,
            gradientPresent: effect.gradientPresent, gradientStopCount: effect.gradientStopCount,
            gradientStartX: effect.gradientStartX, gradientStartY: effect.gradientStartY,
            gradientEndX: effect.gradientEndX, gradientEndY: effect.gradientEndY,
            gradientStop0Position: effect.gradientStop0Position, gradientStop0Red: effect.gradientStop0Red,
            gradientStop0Green: effect.gradientStop0Green, gradientStop0Blue: effect.gradientStop0Blue,
            gradientStop0Alpha: effect.gradientStop0Alpha, gradientStop1Position: effect.gradientStop1Position,
            gradientStop1Red: effect.gradientStop1Red, gradientStop1Green: effect.gradientStop1Green,
            gradientStop1Blue: effect.gradientStop1Blue, gradientStop1Alpha: effect.gradientStop1Alpha,
            gradientStop2Position: effect.gradientStop2Position, gradientStop2Red: effect.gradientStop2Red,
            gradientStop2Green: effect.gradientStop2Green, gradientStop2Blue: effect.gradientStop2Blue,
            gradientStop2Alpha: effect.gradientStop2Alpha, gradientStop3Position: effect.gradientStop3Position,
            gradientStop3Red: effect.gradientStop3Red, gradientStop3Green: effect.gradientStop3Green,
            gradientStop3Blue: effect.gradientStop3Blue, gradientStop3Alpha: effect.gradientStop3Alpha,
            effectGroupPresent: effect.effectGroupPresent, effectGroupSubtreeCount: UInt32(node.subtreeNodeCount),
            effectGroupOpacity: effect.effectGroupOpacity, effectGroupBlendMode: effect.effectGroupBlendMode,
            effectMaskPresent: effect.effectMaskPresent, effectMaskStopCount: effect.effectMaskStopCount,
            effectMaskStartX: effect.effectMaskStartX, effectMaskStartY: effect.effectMaskStartY,
            effectMaskEndX: effect.effectMaskEndX, effectMaskEndY: effect.effectMaskEndY,
            effectMaskStop0Position: effect.effectMaskStop0Position, effectMaskStop0Alpha: effect.effectMaskStop0Alpha,
            effectMaskStop1Position: effect.effectMaskStop1Position, effectMaskStop1Alpha: effect.effectMaskStop1Alpha,
            effectMaskStop2Position: effect.effectMaskStop2Position, effectMaskStop2Alpha: effect.effectMaskStop2Alpha,
            effectMaskStop3Position: effect.effectMaskStop3Position, effectMaskStop3Alpha: effect.effectMaskStop3Alpha,
            effectBackdropBlurRadiusPoints: effect.effectBackdropBlurRadiusPoints,
            effectBackdropBlurFallback: effect.effectBackdropBlurFallback)
        nativeNode.wheelScrollable = if (style.wheelScrollable) { 1u32 } else { 0u32 }
        nativeNode = cjguiNativeScrollProjection(node, nativeNode)
        nativeNode.acceptedBindingEpoch = acceptedBinding()
        return nativeNode
    }

    func stageNode(node: CjguiComposableUiLayoutNode, projectionVersion: Int64, index: Int64,
        nativeInputScope: UInt64, candidateBusinessOwnerRevision: Int64, preservesOwnerStableText: Bool,
        batch: CjguiComposableUiNativeSceneBatch, geometry: CjguiInternalRendererComposableGeometry): Int32 {
        let hasBusinessOwnerRevisionProvider = (controller as CjguiComposableUiBusinessOwnerRevisionProvider).isSome()
        let facts = nodeStagingFacts()
        let style = node.style
        let preservesRecentLocalText = node.nodeId == facts.pendingText.nodeId && node.resourceId ==
            facts.pendingText.resourceId && node.nodeKind == facts.pendingText.nodeKind && cjguiEditableTextFocusKind(
            node.nodeKind) && node.value == facts.pendingText.value && facts.focusNode == node.nodeId &&
            facts.focusResource == node.resourceId && facts.focusKind == node.nodeKind &&
            cjguiLocalTextOwnerRevisionMatches(hasBusinessOwnerRevisionProvider,
            facts.pendingText.revision, candidateBusinessOwnerRevision) &&
            cjguiSameFocusedTextBinding(
            facts.acceptedScene.nodeForId(node.nodeId), node, facts.focusNode, facts.focusResource, facts.focusKind)
        let preservesActiveLocalText = candidateOwnedTextBasis().mayPreserveActiveLocalText(node,
            preservesRecentLocalText, preservesOwnerStableText)
        if (!preservesActiveLocalText) {
            composition.prepareReplacement(node, nativeLifetime, scenes, textBinding)
        }
        if (node.textStyleRuns.size > 0) {
            var encoded = ""
            var runIndex: Int64 = 0
            while (runIndex < node.textStyleRuns.size) {
                if (runIndex > 0) {
                    encoded += ";"
                }
                encoded += node.textStyleRuns[runIndex].encoded()
                runIndex += 1
            }
            let runStatus = internalRendererSetComposableTextRuns(nativeLifetime.sessionToken, UInt64(node.nodeId), encoded)
            if (runStatus != CJGUI_INTERNAL_RENDERER_OK) {
                nativeOutcome.recordStatus(runStatus)
            }
        }
        let nativeNode = encodeNode(node, projectionVersion, nativeInputScope, preservesActiveLocalText,
            if (style.fontWeight > 0) { 1u32 } else { 0u32 }, facts.textPointerRegions,
            { => acceptedSemanticBindings.candidateEpoch(node, projectionVersion) })
        // R7: same separation as the ordinary sync path - the native label is
        // only what the widget declares as visible text; the accessible name
        // stays in the semanticLabel metadata channel.
        let visibleLabel = node.label
        let transportValue = internalRendererComposableDisplayValue(node.value, preservesActiveLocalText)
        this.traceSmallDisplayTransport("interaction", 0u64, projectionVersion,
            candidateBusinessOwnerRevision, node, transportValue, preservesActiveLocalText, facts.window, nativeLifetime.sessionToken)
        let (metadataStatus, bindingKey, rowKey, parentRowKey, metadataLabel, semanticHelp) =
            cjguiNativeSemanticMetadataFields(node)
        if (metadataStatus != CJGUI_INTERNAL_RENDERER_OK) { return metadataStatus }
        let boundedImageVersion = if (node.imageResourceVersion < 0) {
            0u64
        } else {
            UInt64(node.imageResourceVersion)
        }
        return batch.addStagedNode(nativeNode, geometry, boundedImageVersion, visibleLabel, transportValue,
            node.imageResourcePath, node.imageResourceId, node.semanticId, bindingKey, rowKey, parentRowKey,
            metadataLabel, semanticHelp, node.imageTransferOffer)
    }

    func stageVisualGeometry(sessionToken: UInt64, scene: CjguiComposableUiScene): Int32 {
        let nodes = scene.nodes()
        var index: Int64 = 0
        while (index < nodes.size) {
            let value = scene.visualGeometryAt(index)
            let count = value.clipCount()
            // An ordinary unclipped scene node has no clip owner. The native
            // sidecar must match that POD count exactly; a one-clip minimum
            // would reject whole normal windows before their first present.
            if (count > 4) { return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR }
            var geometry = CjguiInternalRendererComposableGeometry()
            geometry.nodeId = UInt64(nodes[index].nodeId)
            geometry.clipCount = UInt32(count)
            geometry.translateX = value.translateX
            geometry.translateY = value.translateY
            geometry.scaleX = value.scaleX
            geometry.scaleY = value.scaleY
            if (count > 0) {
                geometry.clip0X = value.clipTranslateX(0)
                geometry.clip0Y = value.clipTranslateY(0)
            }
            if (count > 1) {
                geometry.clip1X = value.clipTranslateX(1)
                geometry.clip1Y = value.clipTranslateY(1)
            }
            if (count > 2) {
                geometry.clip2X = value.clipTranslateX(2)
                geometry.clip2Y = value.clipTranslateY(2)
            }
            if (count > 3) {
                geometry.clip3X = value.clipTranslateX(3)
                geometry.clip3Y = value.clipTranslateY(3)
            }
            let status = internalRendererSetComposableSceneGeometry(sessionToken, UInt64(scene.version),
                UInt32(index), geometry)
            if (status != CJGUI_INTERNAL_RENDERER_OK) { return status }
            index += 1
        }
        return CJGUI_INTERNAL_RENDERER_OK
    }

    func stageSemanticMetadata(sessionToken: UInt64, index: Int64, node: CjguiComposableUiLayoutNode): Int32 {
        if (node.semanticRole < CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO ||
            node.semanticRole > CJGUI_COMPOSABLE_UI_SEMANTIC_MAX_ROLE || node.semanticLevel < 0 ||
            node.semanticLevel > 64 || node.semanticIncarnation < 0 ||
            (node.semanticExpanded && !node.semanticExpandable) ||
            (node.semanticRole == CJGUI_COMPOSABLE_UI_SEMANTIC_TREE_ROW && node.semanticKey.isEmpty()) ||
            !cjguiComposableUiPopupRoleIssue(node.semanticRole, node.semanticKey, node.semanticLabel,
                node.semanticParentKey, node.semanticExpandable, node.semanticExpanded).isEmpty()) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        }
        let status = internalRendererSetComposableSemanticMetadata(sessionToken, UInt32(index),
            cjguiWindowNativeSemanticBindingKey(node), node.semanticKey, node.semanticParentKey, node.semanticLabel)
        if (status != CJGUI_INTERNAL_RENDERER_OK || node.semanticHelp.isEmpty()) { return status }
        return internalRendererSetComposableSemanticHelp(sessionToken, 0, UInt32(index), node.semanticHelp)
    }
}

func cjguiEncodePreparedLayoutRuns(node: CjguiComposableUiLayoutNode): String {
    var encoded = ""
    var index: Int64 = 0
    while (index < node.textStyleRuns.size) {
        if (index > 0) { encoded += ";" }
        encoded += node.textStyleRuns[index].encoded()
        index += 1
    }
    return encoded
}

func cjguiPreparedStringsEqual(previous: CjguiComposableUiLayoutNode,
    current: CjguiComposableUiLayoutNode, currentLabel: String, currentValue: String,
    currentRuns: String): Bool {
    let previousLabel = if (previous.label.size > 0 || previous.nodeKind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT) {
        previous.label
    } else { previous.semanticId }
    return previousLabel == currentLabel && previous.value == currentValue &&
        previous.semanticId == current.semanticId &&
        cjguiWindowNativeSemanticBindingKey(previous) == cjguiWindowNativeSemanticBindingKey(current) &&
        previous.semanticKey == current.semanticKey &&
        previous.semanticParentKey == current.semanticParentKey &&
        previous.semanticLabel == current.semanticLabel && previous.semanticHelp == current.semanticHelp &&
        cjguiEncodePreparedLayoutRuns(previous) == currentRuns
}

func cjguiNativeTabStopMetadata(node: CjguiComposableUiLayoutNode): (UInt64, UInt32) {
    if (!node.isTabTitle()) {
        return (0u64, 0u32)
    }
    let state = match (node.tabsState) {
        case Some(value) => value
        case None => return (0u64, 0u32)
    }
    let selected = node.isEnabled && state.activeKey() == node.tabsPageKey
    return (UInt64(state.viewStateIdentity()), if (selected) {
            1u32
        } else {
            0u32
        })
}

func cjguiNativeSemanticRole(node: CjguiComposableUiLayoutNode): UInt32 {
    return UInt32(if (node.semanticRole >= CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO &&
        node.semanticRole <= CJGUI_COMPOSABLE_UI_SEMANTIC_MAX_ROLE) { node.semanticRole } else { 0 })
}

private func cjguiNativeSemanticState(node: CjguiComposableUiLayoutNode,
    textPointerRegions: ?CjguiComposableUiTextPointerRegionProvider): UInt32 {
    let pointerInteractive = node.style.pointerInteractive
    let scrollFocusSurface = node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA && node.canReceiveFocus()
    let textPointerState: UInt32 = if (internalRendererSupportsPointerBeginOrigin() && node.isEnabled &&
        !node.isReadOnly && (pointerInteractive || scrollFocusSurface)) {
        match (textPointerRegions) {
            case Some(provider) => match (provider.textPointerRegion(node)) {
                case CjguiComposableUiTextPointerRegion.Background => if (pointerInteractive) { 64u32 } else { 256u32 }
                case CjguiComposableUiTextPointerRegion.Target => if (pointerInteractive) { 128u32 } else { 0u32 }
                case CjguiComposableUiTextPointerRegion.Outside => 0u32
            }
            case None => 0u32
        }
    } else { 0u32 }
    return (if (node.semanticSelected) { 1u32 } else { 0u32 }) +
        (if (node.semanticExpandable) { 2u32 } else { 0u32 }) +
        (if (node.semanticExpanded) { 4u32 } else { 0u32 }) +
        (if (!node.isEnabled) { 8u32 } else { 0u32 }) +
        (if ((node.ownerInteractionState & CjguiComposableUiInteractionState.CHECKED) != 0) { 16u32 } else { 0u32 }) +
        (if (node.nodeKind == CJGUI_COMPOSABLE_UI_SLIDER && node.pointerControlRole ==
            CJGUI_COMPOSABLE_UI_READING_VIEWPORT_SLIDER_ROLE) { 32u32 } else { 0u32 }) +
        textPointerState
}

func cjguiNativeSemanticMetadataFields(node: CjguiComposableUiLayoutNode):
    (Int32, String, String, String, String, String) {
    if (node.semanticRole < CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO ||
        node.semanticRole > CJGUI_COMPOSABLE_UI_SEMANTIC_MAX_ROLE || node.semanticLevel < 0 ||
        node.semanticLevel > 64 || node.semanticIncarnation < 0 ||
        (node.semanticExpanded && !node.semanticExpandable) ||
        (node.semanticRole == CJGUI_COMPOSABLE_UI_SEMANTIC_TREE_ROW && node.semanticKey.isEmpty()) ||
        !cjguiComposableUiPopupRoleIssue(node.semanticRole, node.semanticKey, node.semanticLabel,
            node.semanticParentKey, node.semanticExpandable, node.semanticExpanded).isEmpty()) {
        return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, "", "", "", "", "")
    }
    return (CJGUI_INTERNAL_RENDERER_OK, cjguiWindowNativeSemanticBindingKey(node), node.semanticKey,
        node.semanticParentKey, node.semanticLabel, node.semanticHelp)
}

func cjguiNativeSceneGeometry(nodeId: Int64, scene: CjguiComposableUiScene, index: Int64):
    CjguiComposableUiNativeSceneGeometry {
    let value = scene.visualGeometryAt(index)
    let count = value.clipCount()
    if (count > 4) {
        return CjguiComposableUiNativeSceneGeometry(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
            CjguiInternalRendererComposableGeometry())
    }
    var geometry = CjguiInternalRendererComposableGeometry()
    geometry.nodeId = UInt64(nodeId)
    geometry.clipCount = UInt32(count)
    geometry.translateX = value.translateX
    geometry.translateY = value.translateY
    geometry.scaleX = value.scaleX
    geometry.scaleY = value.scaleY
    if (count > 0) {
        geometry.clip0X = value.clipTranslateX(0)
        geometry.clip0Y = value.clipTranslateY(0)
    }
    if (count > 1) {
        geometry.clip1X = value.clipTranslateX(1)
        geometry.clip1Y = value.clipTranslateY(1)
    }
    if (count > 2) {
        geometry.clip2X = value.clipTranslateX(2)
        geometry.clip2Y = value.clipTranslateY(2)
    }
    if (count > 3) {
        geometry.clip3X = value.clipTranslateX(3)
        geometry.clip3Y = value.clipTranslateY(3)
    }
    return CjguiComposableUiNativeSceneGeometry(CJGUI_INTERNAL_RENDERER_OK, geometry)
}

/// Owns the cursor and staging milestones for one configured native generation.
/// Scene submission decides acceptance separately from this bounded transfer.
class CjguiWindowCandidateSceneStaging {
    private var configured = false
    private var staged = false
    private var nextIndex: Int64 = 0

    func isConfigured(): Bool { return configured }
    func isStaged(): Bool { return staged }
    func needsNodes(count: Int64): Bool { return nextIndex < count }
    func beginNodeWrites(index: Int64): Unit { nextIndex = index }
    func completeConfiguration(): Unit { configured = true }
    func completeStaging(): Unit { staged = true }

    func sendNext(candidate: CjguiComposableUiPreparedCandidate, writer: CjguiWindowSceneNodeWriter,
        chunkNodeLimit: Int64, resourceCompletionChanged: Bool, tracesWrites: Bool,
        instance: Int64, pointerRegions: ?CjguiComposableUiTextPointerRegionProvider,
        lifetime: CjguiWindowNativeLifetime, focus: CjguiWindowFocusState,
        bindings: CjguiWindowSemanticBindings, startup: CjguiWindowStartupProgress,
        outcome: CjguiWindowNativeOutcome, hasOwnerRevision: Bool): (Int32, String) {
        let nodes = candidate.packet.sceneNodes
        let paintScene = candidate.paintScene
        let batchIndex = nextIndex
        // Configure creates an isolated native generation whose unchanged
        // immutable nodes are shared COW references to the previous accepted
        // scene. Send an FFI node only when its rendered/input state has
        // actually changed; native then clones only that staged index. This
        // keeps the live scene atomic while avoiding repeated allocation,
        // string conversion and image lookup for a local text/resource change.
        let previousNativeNodes = candidate.previousScene.nodes()
        // The native transaction starts from the previous generation. Its
        // compact scope IDs were assigned from that generation's traversal,
        // which can differ even when a retained node keeps the same symbolic
        // scope name (for example, when an earlier modal/layer scope is
        // removed). Rebuild that table as well so reuse never preserves a
        // stale native focus domain.
        let previousInputScopes = CjguiComposableUiNativeInputScopeTable()
        for (scopeNode in previousNativeNodes) {
            let _ = previousInputScopes.codeFor(scopeNode.inputScopeId)
        }
        let nativeBatch = CjguiComposableUiNativeSceneBatch()
        nativeBatch.configureChunk(chunkNodeLimit,
            CJGUI_NATIVE_SCENE_BATCH_CHUNK_STRING_BYTES, CJGUI_NATIVE_SCENE_BATCH_CHUNK_PAYLOAD_BYTES)
        let chunkFirstIndex = batchIndex
        var index = batchIndex
        while (index < nodes.size) {
            let node = nodes[index]
            let nativeGeometry = cjguiNativeSceneGeometry(node.nodeId, paintScene, index)
            if (nativeGeometry.status != CJGUI_INTERNAL_RENDERER_OK) {
                return (nativeGeometry.status, "")
            }
            let nativeInputScope = candidate.packet.inputScopes.codeFor(node.inputScopeId)
            let previousNativeInputScope = if (index < previousNativeNodes.size) {
                previousInputScopes.codeFor(previousNativeNodes[index].inputScopeId)
            } else {
                0u64
            }
            let completionNeedsImageRestage = resourceCompletionChanged && node.nodeKind == CJGUI_COMPOSABLE_UI_IMAGE
            // The accepted COW node can carry an earlier preserve bit.
            // Restage the focused editor on every native generation so this
            // transaction explicitly sets or clears that one-shot hint.
            let canReuseStagedNativeNode = !completionNeedsImageRestage && index < previousNativeNodes.size &&
                CjguiComposableUiProjectionComparison.sameLayoutNode(previousNativeNodes[index], node) && previousNativeInputScope == nativeInputScope &&
                !(node.nodeId == focus.nodeId && cjguiEditableTextFocusKind(node.nodeKind))
            if (canReuseStagedNativeNode) {
                if (nativeBatch.chunkNodeFull()) { break }
                let _ = nativeBatch.addGeometryOnly(nativeGeometry.value)
                index += 1
                continue
            }
            if (tracesWrites) {
                // Discriminating record: name the node and the FIRST field
                // that disagreed, so a repeated rewrite of untouched
                // structure is attributable instead of being an aggregate.
                var reason = "new_index"
                var previousRect = ""
                var previousClip = ""
                if (index < previousNativeNodes.size) {
                    let previousNode = previousNativeNodes[index]
                    previousRect = "${previousNode.bounds.x},${previousNode.bounds.y}," +
                        "${previousNode.bounds.width},${previousNode.bounds.height}"
                    previousClip = "${previousNode.clip.x},${previousNode.clip.y}," +
                        "${previousNode.clip.width},${previousNode.clip.height}"
                    if (!CjguiComposableUiProjectionComparison.sameLayoutNode(previousNode, node)) {
                        if (CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(previousNode) && CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)) {
                            reason = "identity"
                        } else if (!CjguiComposableUiProjectionComparison.sameRect(previousNode.bounds, node.bounds)) {
                            reason = "rect"
                        } else if (!CjguiComposableUiProjectionComparison.sameRect(previousNode.clip, node.clip)) {
                            reason = "clip"
                        } else if (!CjguiComposableUiProjectionComparison.sameStyle(previousNode.style, node.style)) {
                            reason = "style"
                        } else {
                            reason = "runs"
                        }
                    } else if (previousNativeInputScope != nativeInputScope) {
                        reason = "scope"
                    } else {
                        reason = "focused_editor"
                    }
                }
                println("CJGUI_SCENE_WRITE index=${index} nodeId=${node.nodeId} kind=${node.nodeKind} " +
                    "layerKind=[${node.layerKind}] reason=${reason} " +
                    "prev=[${previousRect}] cur=[${node.bounds.x},${node.bounds.y},${node.bounds.width}," +
                    "${node.bounds.height}] prev_clip=[${previousClip}] cur_clip=[${node.clip.x}," +
                    "${node.clip.y},${node.clip.width},${node.clip.height}] neutral=${CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)} " +
                    "scope=${previousNativeInputScope}->${nativeInputScope} reuse_candidate=${canReuseStagedNativeNode}")
            }
            let style = node.style
            let preservesActiveLocalText = writer.prepareSynchronousNodeText(node, candidate, hasOwnerRevision)
            // Text runs have already been declared for the complete tree.
            let nativeNode = writer.encodeNode(node, paintScene.version, nativeInputScope,
                preservesActiveLocalText, composableNativeFontWeight(style.fontWeight),
                pointerRegions,
                { => bindings.candidateEpoch(node, paintScene.version) })
            // R7: the visible label and the accessible name are separate
            // native channels. A hidden label (an external label column
            // draws it) must leave the native label empty - never fall back
            // to semanticLabel/semanticId, which would draw internal IDs.
            // The accessible name travels in the semanticLabel metadata
            // parameter (`metadataLabel` below), not in the visible label.
            let visibleLabel = node.label
            startup.recordPhase("native_node_${index}")
            let transportValue = internalRendererComposableDisplayValue(node.value, preservesActiveLocalText)
            writer.traceSmallDisplayTransport("sync", 0u64, paintScene.version,
                candidate.businessOwnerRevision, node, transportValue, preservesActiveLocalText, instance, lifetime.sessionToken)
            let (metadataStatus, bindingKey, rowKey, parentRowKey, metadataLabel, semanticHelp) =
                cjguiNativeSemanticMetadataFields(node)
            if (metadataStatus != CJGUI_INTERNAL_RENDERER_OK) {
                return (metadataStatus, "")
            }
            let boundedImageVersion = if (node.imageResourceVersion < 0) {
                0u64
            } else {
                UInt64(node.imageResourceVersion)
            }
            let nodeStatus = nativeBatch.addStagedNode(nativeNode, nativeGeometry.value, boundedImageVersion,
                visibleLabel, transportValue, node.imageResourcePath, node.imageResourceId, node.semanticId,
                bindingKey, rowKey, parentRowKey, metadataLabel, semanticHelp, node.imageTransferOffer)
            outcome.recordStatus(nodeStatus)
            if (nodeStatus == CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL) {
                outcome.recordStatus(CJGUI_INTERNAL_RENDERER_OK)
                break
            }
            if (nodeStatus != CJGUI_INTERNAL_RENDERER_OK) { return (nodeStatus, "") }
            index += 1
        }
        if (index == chunkFirstIndex) {
            return (CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, "scene_batch_no_progress")
        }
        startup.recordPhase("native_scene_batch")
        let status = nativeBatch.flush(lifetime.sessionToken, paintScene.version, UInt32(chunkFirstIndex), 0u64)
        outcome.recordStatus(status)
        if (status != CJGUI_INTERNAL_RENDERER_OK) { return (status, "translation_native_stage_failed") }
        nextIndex = index
        return (CJGUI_INTERNAL_RENDERER_OK, "")
    }
}

func composableNativeFontWeight(fontWeight: Int64): UInt32 {
    if (fontWeight <= 0) {
        return 0
    }
    if (fontWeight > 1000) {
        return 1000
    }
    return UInt32(fontWeight)
}
