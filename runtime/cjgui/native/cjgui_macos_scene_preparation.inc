// Bounded staged scene preparations and retirement; separate from accepted publication.

// E private scene preparation. These functions deliberately do not create a
// staged generation or change the accepted proxy, run table, geometry or FIFO.
static CjguiTextRasterSourceCredential *CjguiPreparationCurrentActiveSource(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale, const char **refusal) {
    CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
    if (!o || !node || !o.inputProxy || !CjguiStagedNodeIsFocusedInput(ctx, node)) {
        if (refusal) *refusal="active_target"; return nil;
    }
    NSString *text = o.inputProxy.string ?: @"";
    NSRect coverage = CjguiComposableTextTextureRectForNodeWithText(node, text);
    uint64_t bytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(coverage, CjguiComposableTextNodeLayoutRect(node), scale, &bytes);
    return CjguiCreateTextRasterSourceCredentialWithAppearanceReason(node, o.inputProxy.textStorage, o.inputProxy.layoutManager,
        o.inputProxy.textContainer, o.inputProxy, text, scale, coverage, tiles,
        NSMakePoint(node.node.x, node.node.y), [o multilineScrollOffsetForNode:node],
        o.activeTextBodyGeneration, o.activeTextAttributedGeneration, nil, refusal, nil);
}

static CJGuiInternalComposableSceneNode *CjguiPreparationLiveActiveNode(CJGuiInternalSession *ctx) {
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes)
        if (CjguiStagedNodeIsFocusedInput(ctx, node)) return node;
    return nil;
}

static BOOL CjguiPreparationSourceRefused(CJGuiInternalSession *ctx,
    CjguiComposablePreparation *p, const char *reason) {
    const char *enabled = getenv("CJGUI_PREPARATION_SOURCE_FIRST_REFUSAL");
    if (p && !p.nativeSourceRefusalRecorded && enabled && strcmp(enabled,"1")==0) {
        p.nativeSourceRefusalRecorded = YES;
        CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
        fprintf(stdout,"CJGUI_PREPARATION_SOURCE_FIRST_REFUSAL mono_ns=%llu session=%llu preparation=%llu reason=%s "
            "status=33 base_scene=%llu actual_scene=%llu binding=%llu actual_binding=%llu "
            "node=%lld actual_node=%lld body_generation=%llu actual_body_generation=%llu "
            "attributes_generation=%llu actual_attributes_generation=%llu selection=%lu:%lu actual_selection=%lu:%lu "
            "resource=%lld actual_resource=%lld marked=%lu:%lu actual_marked=%lu:%lu has_marked=%u\n",
            (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
            (unsigned long long)p.sessionToken,(unsigned long long)p.preparationId,reason,
            (unsigned long long)p.baseSceneVersion,(unsigned long long)ctx.composableSceneVersion,
            (unsigned long long)p.bindingEpoch,(unsigned long long)ctx.ownedTextSessionBindingEpoch,
            (long long)p.activeNodeId,(long long)o.activeNodeId,
            (unsigned long long)p.activeBodyGeneration,(unsigned long long)o.activeTextBodyGeneration,
            (unsigned long long)p.activeAttributedGeneration,(unsigned long long)o.activeTextAttributedGeneration,
            (unsigned long)p.activeSelection.location,(unsigned long)p.activeSelection.length,
            (unsigned long)o.inputProxy.selectedRange.location,(unsigned long)o.inputProxy.selectedRange.length,
            (long long)p.activeResourceId,(long long)o.activeNodeResourceId,
            (unsigned long)p.activeMarkedRange.location,(unsigned long)p.activeMarkedRange.length,
            (unsigned long)o.inputProxy.markedRange.location,(unsigned long)o.inputProxy.markedRange.length,
            (unsigned)o.inputProxy.hasMarkedText);
    }
    return NO;
}

static BOOL CjguiPreparationNativeSourceBasisMatches(CJGuiInternalSession *ctx, CjguiComposablePreparation *p) {
    if (!ctx || ctx.destroyed || !p || p.retiring) return CjguiPreparationSourceRefused(ctx,p,"lifetime");
    if (ctx.sessionGeneration != p.sessionGeneration) return CjguiPreparationSourceRefused(ctx,p,"session_generation");
    if (ctx.rendererSessionToken != p.sessionToken) return CjguiPreparationSourceRefused(ctx,p,"renderer_token");
    if (ctx.composableSceneVersion != p.baseSceneVersion) return CjguiPreparationSourceRefused(ctx,p,"base_scene");
    if (ctx.ownedTextSessionBindingEpoch != p.bindingEpoch) return CjguiPreparationSourceRefused(ctx,p,"binding_epoch");
    if (!NSEqualSizes(ctx.view.bounds.size,p.viewport)) return CjguiPreparationSourceRefused(ctx,p,"viewport");
    if ([ctx.view currentBackingScale] != p.scale) return CjguiPreparationSourceRefused(ctx,p,"scale");
    CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
    if (o.activeNodeId != p.activeNodeId) return CjguiPreparationSourceRefused(ctx,p,"active_node");
    if ((o ? o.activeNodeResourceId : -1) != p.activeResourceId)
        return CjguiPreparationSourceRefused(ctx,p,"active_resource");
    if (o.activeNodeKind != p.activeNodeKind) return CjguiPreparationSourceRefused(ctx,p,"active_kind");
    if (o.activeTextBodyGeneration != p.activeBodyGeneration) return CjguiPreparationSourceRefused(ctx,p,"body_generation");
    if (o.activeTextAttributedGeneration != p.activeAttributedGeneration) return CjguiPreparationSourceRefused(ctx,p,"attributes_generation");
    if (!NSEqualRanges(o.inputProxy.selectedRange,p.activeSelection)) return CjguiPreparationSourceRefused(ctx,p,"selection");
    if (!NSEqualRanges(o.inputProxy.markedRange,p.activeMarkedRange)) return CjguiPreparationSourceRefused(ctx,p,"marked");
    return YES;
}

#ifdef CJGUI_INTERNAL_TESTING
static NSUInteger gCjguiTestPreparationFullSourceChecks;
#endif

static BOOL CjguiPreparationNativeSourceMatches(CJGuiInternalSession *ctx, CjguiComposablePreparation *p) {
#ifdef CJGUI_INTERNAL_TESTING
    gCjguiTestPreparationFullSourceChecks++;
#endif
    if (!CjguiPreparationNativeSourceBasisMatches(ctx, p)) return NO;
    CJGuiInternalComposableSceneNode *active = CjguiPreparationLiveActiveNode(ctx);
    if (p.activeSourceCredential) {
        CjguiTextRasterSourceCredential *before=p.activeSourceCredential;
        CjguiTextRasterSourceCredential *now=CjguiPreparationCurrentActiveSource(ctx,active,p.scale,NULL);
        if (CjguiTextRasterSourceCredentialsEqual(before,now)) return YES;
        const char *reason = !now ? "source_missing" :
            ![before.body isEqualToString:now.body] ? "source_body" :
            ![before.attributeRuns isEqualToArray:now.attributeRuns] ? "source_attributes" :
            ![before.temporaryAttributeRuns isEqualToArray:now.temporaryAttributeRuns] ? "source_temporary_attributes" :
            ![before.layoutDescription isEqualToDictionary:now.layoutDescription] ? "source_layout" :
            ![before.tiles isEqualToArray:now.tiles] ? "source_tiles" :
            !NSEqualRects(before.coverage,now.coverage) ? "source_coverage" :
            !NSEqualPoints(before.origin,now.origin) ? "source_origin" : "source_scale";
        return CjguiPreparationSourceRefused(ctx,p,reason);
    }
    return active==nil ? YES : CjguiPreparationSourceRefused(ctx,p,"source_became_active");
}

static const char *CjguiPreparationActiveNodeReuseRefusal(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, NSString *desiredRuns, CGFloat scale) {
    CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
    if (![(ctx.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"") isEqualToString:desiredRuns]) return "active_runs_changed";
    if (!(node.node.preservesActiveLocalText && node.value.length == 0) &&
        ![node.value isEqualToString:o.inputProxy.string ?: @""]) return "active_body_changed";
    CjguiTextRasterSourceCredential *source = CjguiPreparationCurrentActiveSource(ctx, node, scale, NULL);
    if (!CjguiTextRasterSourceCredentialsEqual(node.textTextureSourceCredential, source))
        return source ? "active_raster_source_changed" : "active_source_unavailable";
    NSString *key = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
        ? [o activeMultilineTileKeyForNode:node scale:scale] : CjguiComposableTextTextureKey(node, scale, scale,
            CjguiComposableGpuTextValueWithActiveValue(node, o.inputProxy.string ?: @""), source.coverage);
    return CjguiComposableTextTilesAlreadyCovered(node, key, source.tiles, scale) ? NULL : "active_coverage_missing";
}

static CjguiInternalRendererStatus CjguiBeginComposablePreparationOnMain(uint64_t session,
    uint64_t preparationId, uint64_t baseSceneVersion, uint64_t projectionVersion, uint32_t nodeCount) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!preparationId || !projectionVersion || !nodeCount || nodeCount > 1024 ||
        !ctx.view || ctx.view.invalidated || ctx.composablePreparation ||
        baseSceneVersion != ctx.composableSceneVersion)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // Retirement is bounded and remains accounted. No unbounded chain of old
    // unpublished graphs can accumulate under repeated cancellation.
    CjguiDrainComposableRetirement(ctx, 0);
    if (ctx.retiringComposablePreparations.count >= 2) return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
    CjguiComposablePreparation *p = [CjguiComposablePreparation new];
    p.preparationId = preparationId; p.sessionToken = session; p.sessionGeneration = ctx.sessionGeneration;
    p.baseSceneVersion = baseSceneVersion; p.projectionVersion = projectionVersion;
    p.bindingEpoch = ctx.ownedTextSessionBindingEpoch; p.scale = MAX(1.0, [ctx.view currentBackingScale]);
    p.viewport = ctx.view.bounds.size;
    CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
    p.caretProjection = CjguiFreezeAcceptedCaret(ctx);
    // The first preparation can precede overlay creation. Objective-C nil
    // messages return zero, while a new idle overlay uses resource -1. Freeze
    // that same empty resource so creating the overlay does not falsely
    // supersede the unchanged startup candidate.
    p.activeNodeId = o.activeNodeId;
    p.activeResourceId = o ? o.activeNodeResourceId : -1; p.activeNodeKind = o.activeNodeKind;
    p.activeBodyGeneration = o.activeTextBodyGeneration; p.activeAttributedGeneration = o.activeTextAttributedGeneration;
    p.activeSelection = o.inputProxy.selectedRange; p.activeMarkedRange = o.inputProxy.markedRange;
    CJGuiInternalComposableSceneNode *active = CjguiPreparationLiveActiveNode(ctx);
    if (active) {
        const char *refusal=NULL;
        p.activeSourceCredential = CjguiPreparationCurrentActiveSource(ctx, active, p.scale, &refusal);
        if (!p.activeSourceCredential) {
            if (CjguiFallbackTraceEnabled()) {
                const char *names[]={"active_target","textkit_missing","scale","tiles_empty","delegate",
                    "attributes","temporary_attributes","body_mismatch","typing_attributes"};
                uint64_t code=0;
                for (uint64_t i=0;i<9;i++) if (refusal && strcmp(refusal,names[i])==0) { code=i+1; break; }
                CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
                cjgui_internal_renderer_fallback_trace(session,ctx.sessionGeneration,h.identity,preparationId,
                    1,CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED,baseSceneVersion,projectionVersion,0,
                    h.bindingEpoch,h.transferId,h.afterVersion,(int64_t)h.contextEpoch,h.rangeNonce,h.cutoffRange,0,0,code);
            }
            return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        }
    }
    p.nodes = [NSMutableArray arrayWithCapacity:nodeCount]; p.filled = [NSMutableIndexSet indexSet];
    p.runs = [NSMutableDictionary dictionary];
    for (uint32_t i = 0; i < nodeCount; i++) {
        CJGuiInternalComposableSceneNode *source = i < ctx.composableNodes.count ? ctx.composableNodes[i] : nil;
        CJGuiInternalComposableSceneNode *node = source
            ? CjguiCloneComposableSceneNode(ctx, source, i, projectionVersion) : [CJGuiInternalComposableSceneNode new];
        if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        [p.nodes addObject:node];
    }
    ctx.composablePreparation = p;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_drain_composable_retirement(
    uint64_t session, uint64_t ownerDeadline, uint8_t *outMayBegin) {
    if (!outMayBegin) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outMayBegin = 0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        *outMayBegin = CjguiDrainComposableRetirement(ctx, ownerDeadline) ? 1 : 0;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static BOOL CjguiComposableGeometryScalarValid(double value);
static BOOL CjguiPreparationGeometryValid(const CjguiInternalRendererComposableNode *raw,
    const CjguiInternalRendererComposableGeometry *geometry) {
    if (!raw || !geometry || raw->width < 0 || raw->height < 0 || raw->clipWidth < 0 || raw->clipHeight < 0 ||
        raw->clipConstraintCount > 4 || geometry->nodeId != raw->nodeId ||
        geometry->clipCount != raw->clipConstraintCount || geometry->reserved) return NO;
    // Appended scale fields must keep zero-initialized sidecars valid: paint
    // normalizes any non-positive scale to identity, so preparation only
    // rejects non-finite values here.
    return CjguiComposableGeometryScalarValid(geometry->translateX) &&
        CjguiComposableGeometryScalarValid(geometry->translateY) &&
        CjguiComposableGeometryScalarValid(geometry->scaleX) &&
        CjguiComposableGeometryScalarValid(geometry->scaleY) &&
        CjguiComposableGeometryScalarValid(geometry->clip0X) &&
        CjguiComposableGeometryScalarValid(geometry->clip0Y) &&
        CjguiComposableGeometryScalarValid(geometry->clip1X) &&
        CjguiComposableGeometryScalarValid(geometry->clip1Y) &&
        CjguiComposableGeometryScalarValid(geometry->clip2X) &&
        CjguiComposableGeometryScalarValid(geometry->clip2Y) &&
        CjguiComposableGeometryScalarValid(geometry->clip3X) &&
        CjguiComposableGeometryScalarValid(geometry->clip3Y);
}

// This compares the full native declaration. The scene version is the only
// permitted difference: begin already proved baseSceneVersion against the
// accepted scene and cloned that exact generation into this candidate.
static BOOL CjguiPreparationDeclarationEquals(const CjguiInternalRendererComposableNode *acceptedClone,
    const CjguiInternalRendererComposableNode *candidate, uint64_t candidateProjectionVersion) {
    if (!acceptedClone || !candidate || candidate->projectionVersion != candidateProjectionVersion) return NO;
#define CJGUI_PREP_DECL_EQ(field) if (acceptedClone->field != candidate->field) return NO
    CJGUI_PREP_DECL_EQ(nodeId); CJGUI_PREP_DECL_EQ(resourceId);
    CJGUI_PREP_DECL_EQ(x); CJGUI_PREP_DECL_EQ(y); CJGUI_PREP_DECL_EQ(width); CJGUI_PREP_DECL_EQ(height);
    CJGUI_PREP_DECL_EQ(clipX); CJGUI_PREP_DECL_EQ(clipY); CJGUI_PREP_DECL_EQ(clipWidth); CJGUI_PREP_DECL_EQ(clipHeight);
    CJGUI_PREP_DECL_EQ(nodeKind); CJGUI_PREP_DECL_EQ(isInteractive); CJGUI_PREP_DECL_EQ(isReadOnly);
    CJGUI_PREP_DECL_EQ(tabInsertsText); CJGUI_PREP_DECL_EQ(preservesActiveLocalText); CJGUI_PREP_DECL_EQ(borderWidth);
    CJGUI_PREP_DECL_EQ(cornerRadius); CJGUI_PREP_DECL_EQ(clipCornerRadius); CJGUI_PREP_DECL_EQ(clipConstraintCount);
    CJGUI_PREP_DECL_EQ(clip0X); CJGUI_PREP_DECL_EQ(clip0Y); CJGUI_PREP_DECL_EQ(clip0Width); CJGUI_PREP_DECL_EQ(clip0Height);
    CJGUI_PREP_DECL_EQ(clip0CornerRadius); CJGUI_PREP_DECL_EQ(clip1X); CJGUI_PREP_DECL_EQ(clip1Y);
    CJGUI_PREP_DECL_EQ(clip1Width); CJGUI_PREP_DECL_EQ(clip1Height); CJGUI_PREP_DECL_EQ(clip1CornerRadius);
    CJGUI_PREP_DECL_EQ(clip2X); CJGUI_PREP_DECL_EQ(clip2Y); CJGUI_PREP_DECL_EQ(clip2Width); CJGUI_PREP_DECL_EQ(clip2Height);
    CJGUI_PREP_DECL_EQ(clip2CornerRadius); CJGUI_PREP_DECL_EQ(clip3X); CJGUI_PREP_DECL_EQ(clip3Y);
    CJGUI_PREP_DECL_EQ(clip3Width); CJGUI_PREP_DECL_EQ(clip3Height); CJGUI_PREP_DECL_EQ(clip3CornerRadius);
    CJGUI_PREP_DECL_EQ(fontSize); CJGUI_PREP_DECL_EQ(fontWeight); CJGUI_PREP_DECL_EQ(fontFamily);
    CJGUI_PREP_DECL_EQ(textMaxLines); CJGUI_PREP_DECL_EQ(textOverflow);
    CJGUI_PREP_DECL_EQ(imageContentMode); CJGUI_PREP_DECL_EQ(fillRed); CJGUI_PREP_DECL_EQ(fillGreen);
    CJGUI_PREP_DECL_EQ(fillBlue); CJGUI_PREP_DECL_EQ(fillAlpha); CJGUI_PREP_DECL_EQ(borderRed);
    CJGUI_PREP_DECL_EQ(borderGreen); CJGUI_PREP_DECL_EQ(borderBlue); CJGUI_PREP_DECL_EQ(borderAlpha);
    CJGUI_PREP_DECL_EQ(textRed); CJGUI_PREP_DECL_EQ(textGreen); CJGUI_PREP_DECL_EQ(textBlue); CJGUI_PREP_DECL_EQ(textAlpha);
    CJGUI_PREP_DECL_EQ(inputScope); CJGUI_PREP_DECL_EQ(tabGroupId); CJGUI_PREP_DECL_EQ(tabSelected);
    CJGUI_PREP_DECL_EQ(semanticRole); CJGUI_PREP_DECL_EQ(semanticState); CJGUI_PREP_DECL_EQ(semanticLevel);
    CJGUI_PREP_DECL_EQ(semanticIncarnation); CJGUI_PREP_DECL_EQ(shadowPresent); CJGUI_PREP_DECL_EQ(shadowOffsetX);
    CJGUI_PREP_DECL_EQ(shadowOffsetY); CJGUI_PREP_DECL_EQ(shadowBlurRadius); CJGUI_PREP_DECL_EQ(shadowSpread);
    CJGUI_PREP_DECL_EQ(shadowRed); CJGUI_PREP_DECL_EQ(shadowGreen); CJGUI_PREP_DECL_EQ(shadowBlue);
    CJGUI_PREP_DECL_EQ(shadowAlpha); CJGUI_PREP_DECL_EQ(gradientPresent); CJGUI_PREP_DECL_EQ(gradientStopCount);
    CJGUI_PREP_DECL_EQ(gradientStartX); CJGUI_PREP_DECL_EQ(gradientStartY); CJGUI_PREP_DECL_EQ(gradientEndX);
    CJGUI_PREP_DECL_EQ(gradientEndY); CJGUI_PREP_DECL_EQ(gradientStop0Position); CJGUI_PREP_DECL_EQ(gradientStop0Red);
    CJGUI_PREP_DECL_EQ(gradientStop0Green); CJGUI_PREP_DECL_EQ(gradientStop0Blue); CJGUI_PREP_DECL_EQ(gradientStop0Alpha);
    CJGUI_PREP_DECL_EQ(gradientStop1Position); CJGUI_PREP_DECL_EQ(gradientStop1Red); CJGUI_PREP_DECL_EQ(gradientStop1Green);
    CJGUI_PREP_DECL_EQ(gradientStop1Blue); CJGUI_PREP_DECL_EQ(gradientStop1Alpha); CJGUI_PREP_DECL_EQ(gradientStop2Position);
    CJGUI_PREP_DECL_EQ(gradientStop2Red); CJGUI_PREP_DECL_EQ(gradientStop2Green); CJGUI_PREP_DECL_EQ(gradientStop2Blue);
    CJGUI_PREP_DECL_EQ(gradientStop2Alpha); CJGUI_PREP_DECL_EQ(gradientStop3Position); CJGUI_PREP_DECL_EQ(gradientStop3Red);
    CJGUI_PREP_DECL_EQ(gradientStop3Green); CJGUI_PREP_DECL_EQ(gradientStop3Blue); CJGUI_PREP_DECL_EQ(gradientStop3Alpha);
    CJGUI_PREP_DECL_EQ(effectGroupPresent); CJGUI_PREP_DECL_EQ(effectGroupSubtreeCount); CJGUI_PREP_DECL_EQ(effectGroupOpacity);
    CJGUI_PREP_DECL_EQ(effectGroupBlendMode); CJGUI_PREP_DECL_EQ(effectMaskPresent); CJGUI_PREP_DECL_EQ(effectMaskStopCount);
    CJGUI_PREP_DECL_EQ(effectMaskStartX); CJGUI_PREP_DECL_EQ(effectMaskStartY); CJGUI_PREP_DECL_EQ(effectMaskEndX);
    CJGUI_PREP_DECL_EQ(effectMaskEndY); CJGUI_PREP_DECL_EQ(effectMaskStop0Position); CJGUI_PREP_DECL_EQ(effectMaskStop0Alpha);
    CJGUI_PREP_DECL_EQ(effectMaskStop1Position); CJGUI_PREP_DECL_EQ(effectMaskStop1Alpha);
    CJGUI_PREP_DECL_EQ(effectMaskStop2Position); CJGUI_PREP_DECL_EQ(effectMaskStop2Alpha);
    CJGUI_PREP_DECL_EQ(effectMaskStop3Position); CJGUI_PREP_DECL_EQ(effectMaskStop3Alpha);
    CJGUI_PREP_DECL_EQ(effectBackdropBlurRadiusPoints); CJGUI_PREP_DECL_EQ(effectBackdropBlurFallback);
    CJGUI_PREP_DECL_EQ(wheelScrollable); CJGUI_PREP_DECL_EQ(acceptedBindingEpoch);
    // ABI 5+ paint fields. They do not affect the owner protocol, but two
    // declarations that paint differently must not reuse one prepared entry.
    CJGUI_PREP_DECL_EQ(letterSpacing); CJGUI_PREP_DECL_EQ(lineHeightPoints);
    CJGUI_PREP_DECL_EQ(maxLines); CJGUI_PREP_DECL_EQ(ellipsisEnabled);
    CJGUI_PREP_DECL_EQ(cornerRadiiPresent); CJGUI_PREP_DECL_EQ(cornerTopLeft);
    CJGUI_PREP_DECL_EQ(cornerTopRight); CJGUI_PREP_DECL_EQ(cornerBottomRight);
    CJGUI_PREP_DECL_EQ(cornerBottomLeft); CJGUI_PREP_DECL_EQ(zIndex);
    CJGUI_PREP_DECL_EQ(rotateDegrees); CJGUI_PREP_DECL_EQ(iconTintRed);
    CJGUI_PREP_DECL_EQ(iconTintGreen); CJGUI_PREP_DECL_EQ(iconTintBlue);
    CJGUI_PREP_DECL_EQ(iconTintAlpha);
#undef CJGUI_PREP_DECL_EQ
    return YES;
}

static void CjguiPreparationTraceReuseCounters(CJGuiInternalSession *ctx, CjguiComposablePreparation *p) {
    if (!ctx || !p || !CjguiOwnerTraceWasObserved()) return;
    uint64_t turn = CjguiOwnerTraceCurrentTurn();
    (void)cjgui_internal_renderer_owner_trace_record(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
        p.sessionToken, turn, p.preparationId, 0, p.sessionGeneration,
        CJGUI_OWNER_PHASE_PREPARATION_DECLARATIONS_COPIED, p.declarationCopiedCount);
    (void)cjgui_internal_renderer_owner_trace_record(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
        p.sessionToken, turn, p.preparationId, 0, p.sessionGeneration,
        CJGUI_OWNER_PHASE_PREPARATION_DECLARATIONS_REUSED, p.declarationReusedCount);
    (void)cjgui_internal_renderer_owner_trace_record(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
        p.sessionToken, turn, p.preparationId, 0, p.sessionGeneration,
        CJGUI_OWNER_PHASE_PREPARATION_GEOMETRY_WRITTEN, p.geometryWrittenCount);
}

// Resolve omission at the private packet boundary, before any text/layout work.
// The body comes from begin's closed source credential, never from the layout
// being checked or a new read of the current proxy. NativeSourceMatches keeps
// binding/generation/attributes/selection/geometry live through promotion.
static CjguiInternalRendererStatus CjguiResolvePreparationPreservedValue(
    CJGuiInternalSession *ctx, CjguiComposablePreparation *p,
    CJGuiInternalComposableSceneNode *node, BOOL omitted) {
    node.preservedValueIsFrozen=NO;
    if(!node.node.preservesActiveLocalText || !omitted) return CJGUI_INTERNAL_RENDERER_OK;
    CjguiTextRasterSourceCredential *source=p.activeSourceCredential;
    if(!CjguiComposableNodeIsTextInput(node.node.nodeKind) || !source ||
        p.activeNodeId!=(int64_t)node.node.nodeId || p.activeResourceId!=node.node.resourceId ||
        p.activeNodeKind!=node.node.nodeKind || !CjguiPreparationNativeSourceMatches(ctx,p))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if(!CjguiComposableTextWithinLayoutBudget(source.body.UTF8String))
        return CjguiTextPreparationBudgetRefusal(__func__,__LINE__);
    node.value=source.body;node.preservedValueIsFrozen=YES;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiPrepareComposableNodeOnMain(uint64_t session, uint64_t preparationId,
    uint32_t index, const CjguiInternalRendererComposableNode *raw,
    const CjguiInternalRendererComposableGeometry *geometry, const char *label, const char *value,
    const char *semanticId, const char *bindingKey, const char *rowKey, const char *parentRowKey,
    const char *semanticLabel, const char *encodedRuns) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiComposablePreparation *p = ctx.composablePreparation;
    if (!p || p.preparationId != preparationId || p.phase != 0 || p.nodeCursor || p.ready ||
        index >= p.nodes.count || [p.filled containsIndex:index] || !raw || !geometry ||
        raw->projectionVersion != p.projectionVersion ||
        !CjguiPreparationGeometryValid(raw, geometry))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;

    if (CjguiComposableNodeHasGpuText(raw->nodeKind) && !CjguiComposableTextWithinLayoutBudget(value))
        return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
    const char *strings[] = { label, value, semanticId, bindingKey, rowKey, parentRowKey, semanticLabel, encodedRuns };
    NSString *copied[8]; NSUInteger bytes = 0;
    for (NSUInteger i = 0; i < 8; i++) {
        size_t length = strings[i] ? strnlen(strings[i], 2u * 1024u * 1024u + 1u) : 0;
        if (length > 2u * 1024u * 1024u - bytes) return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
        bytes += length;
        copied[i] = strings[i] ? [[NSString alloc] initWithBytes:strings[i] length:length encoding:NSUTF8StringEncoding] : @"";
        if (!copied[i]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (bytes > 2u * 1024u * 1024u - p.ownedPacketBytes) return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
    CjguiInternalRendererStatus runStatus =
        CjguiComposableValidateSelectionBackgroundRuns(copied[7], nil);
    if (runStatus != CJGUI_INTERNAL_RENDERER_OK) return runStatus;
    CJGuiInternalComposableSceneNode *node = p.nodes[index];
    node = CjguiCandidateWithStaticTextSource(ctx, node, raw, index, p.projectionVersion);
    if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    p.nodes[index] = node;
    if (raw->fontFamily >= 4 && !CjguiFontResourceLease(raw->fontFamily)) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    node.node = *raw; node.geometry = *geometry; node.index = index;
    node.label = copied[0]; node.value = copied[1]; node.semanticId = copied[2];
    CjguiInternalRendererStatus preserved=CjguiResolvePreparationPreservedValue(ctx,p,node,copied[1].length==0);
    if(preserved!=CJGUI_INTERNAL_RENDERER_OK)return preserved;
    // Omitted transport is not an empty body: range admission uses the same
    // frozen effective value that this candidate will lay out and publish.
    runStatus=CjguiComposableValidateSelectionBackgroundRuns(copied[7],node.value);
    if(runStatus!=CJGUI_INTERNAL_RENDERER_OK)return runStatus;
    node.semanticBindingKey = copied[3]; node.semanticRowKey = copied[4]; node.semanticParentRowKey = copied[5];
    node.semanticLabel = copied[6]; node.semanticHelp = @""; node.styleRunsSignature = copied[7];
    if (raw->nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) {
        node.imageResourcePath=@""; node.imageResourceId=@""; node.imageTexture=nil;
        node.imageTextureCacheKey=@""; node.imageTextureContentKey=@"";
    }
    if (raw->nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC) {
        CjguiInternalComposableVectorGeometry vector = {0};
        if (!CjguiParseComposableVectorGeometry(node.value, &vector)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        if (!node.hasVectorPreparedGeometry || !CjguiComposableVectorPreparationGeometryEquals(node.vectorPreparedGeometry, vector)) {
            node.vectorPreparedTriangles = nil; node.vectorPreparedVertexBuffer = nil;
            node.vectorPreparedVertexCount = 0; node.vectorPreparedVertexBytes = 0; node.hasVectorPreparedGeometry = NO;
        }
        node.vectorGeometry = vector; node.hasVectorGeometry = YES;
    } else {
        node.hasVectorGeometry = NO; node.hasVectorPreparedGeometry = NO;
        node.vectorPreparedTriangles = nil; node.vectorPreparedVertexBuffer = nil;
        node.vectorPreparedVertexCount = 0; node.vectorPreparedVertexBytes = 0;
    }
    p.runs[@(raw->nodeId)] = copied[7]; p.ownedPacketBytes += bytes;
    [p.filled addIndex:index];
    if (p.declarationCopiedCount < UINT64_MAX) p.declarationCopiedCount++;
    if (p.geometryWrittenCount < UINT64_MAX) p.geometryWrittenCount++;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static uint32_t CjguiPreparedFrameRequiredRoles(NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    uint32_t roles = CjguiFramePipelineScene;
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (CjguiComposableNodeHasGpuText(node.node.nodeKind) ||
            node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) roles |= CjguiFramePipelineImage;
        if (node.hasVectorGeometry && (node.vectorGeometry.fillAlpha > 0 || node.vectorGeometry.strokeAlpha > 0))
            roles |= CjguiFramePipelineVector;
    }
    // A declared effect group composites its content texture through image
    // sampling. Other effect/backdrop shaders remain their original boundary.
    if (CjguiComposableSceneHasEffectGroups(nodes)) roles |= CjguiFramePipelineImage;
    return roles;
}

static BOOL CjguiPreparedFrameProofMatchesDescriptorReason(CJGuiInternalSession *ctx,
    CjguiPreparedFrameResourceProof *proof, uint64_t sceneVersion,
    NSUInteger samples, uint32_t roles, uint32_t *reason) {
    CJGuiInternalMetalView *view = ctx.view;
#define CJGUI_FRAME_PROOF_REFUSE(test, code) do { if (test) { if (reason) *reason=(code); return NO; } } while (0)
    CJGUI_FRAME_PROOF_REFUSE(!ctx || ctx.destroyed,1);
    CJGUI_FRAME_PROOF_REFUSE(!proof,2);
    CJGUI_FRAME_PROOF_REFUSE(!view || view.invalidated,3);
    CJGUI_FRAME_PROOF_REFUSE(proof.view != view,4);
    CJGUI_FRAME_PROOF_REFUSE(proof.sessionToken != ctx.rendererSessionToken,5);
    CJGUI_FRAME_PROOF_REFUSE(proof.sessionGeneration != ctx.sessionGeneration,6);
    CJGUI_FRAME_PROOF_REFUSE(proof.sceneVersion != sceneVersion,7);
    CJGUI_FRAME_PROOF_REFUSE(!proof.preparationId,8);
    CJGUI_FRAME_PROOF_REFUSE(proof.device != view.device,9);
    CJGUI_FRAME_PROOF_REFUSE(view.metalLayer.device != proof.device,10);
    CJGUI_FRAME_PROOF_REFUSE(proof.pixelFormat != view.metalLayer.pixelFormat,11);
    CJGUI_FRAME_PROOF_REFUSE(proof.pixelFormat != MTLPixelFormatBGRA8Unorm,12);
    CJGUI_FRAME_PROOF_REFUSE(proof.sampleCount != samples,13);
    CJGUI_FRAME_PROOF_REFUSE(proof.roles != roles,14);
    CJGUI_FRAME_PROOF_REFUSE(!proof.scene,15);
    CJGUI_FRAME_PROOF_REFUSE(proof.scene.device != proof.device,16);
    if (proof.roles & CjguiFramePipelineImage) {
        CJGUI_FRAME_PROOF_REFUSE(!proof.image,17);
        CJGUI_FRAME_PROOF_REFUSE(proof.image.device != proof.device,18);
    }
    if (proof.roles & CjguiFramePipelineVector) {
        CJGUI_FRAME_PROOF_REFUSE(!proof.vector,19);
        CJGUI_FRAME_PROOF_REFUSE(proof.vector.device != proof.device,20);
    }
#undef CJGUI_FRAME_PROOF_REFUSE
    return YES;
}

static BOOL CjguiPreparedFrameProofMatchesDescriptor(CJGuiInternalSession *ctx,
    CjguiPreparedFrameResourceProof *proof, uint64_t sceneVersion,
    NSUInteger samples, uint32_t roles) {
    return CjguiPreparedFrameProofMatchesDescriptorReason(ctx,proof,sceneVersion,samples,roles,NULL);
}

static BOOL CjguiPreparedFrameProofMatchesReason(CJGuiInternalSession *ctx,
    CjguiPreparedFrameResourceProof *proof, NSArray<CJGuiInternalComposableSceneNode *> *nodes,
    uint64_t sceneVersion, uint32_t *reason) {
    return CjguiPreparedFrameProofMatchesDescriptorReason(ctx, proof, sceneVersion,
        CjguiComposableSceneNeedsMultisampling(nodes) ? 4u : 1u,
        CjguiPreparedFrameRequiredRoles(nodes), reason);
}

static BOOL CjguiPreparedFrameProofMatches(CJGuiInternalSession *ctx,
    CjguiPreparedFrameResourceProof *proof, NSArray<CJGuiInternalComposableSceneNode *> *nodes,
    uint64_t sceneVersion) {
    return CjguiPreparedFrameProofMatchesReason(ctx,proof,nodes,sceneVersion,NULL);
}

static void CjguiInstallPreparedFramePipelines(CJGuiInternalMetalView *view,
    CjguiPreparedFrameResourceProof *proof) {
    if (proof.sampleCount == 4) {
        view.composableMultisamplePipeline = proof.scene;
        if (proof.roles & CjguiFramePipelineImage) view.composableMultisampleImagePipeline = proof.image;
        if (proof.roles & CjguiFramePipelineVector) view.composableMultisampleVectorPipeline = proof.vector;
    } else {
        view.composablePipeline = proof.scene;
        if (proof.roles & CjguiFramePipelineImage) view.composableImagePipeline = proof.image;
        if (proof.roles & CjguiFramePipelineVector) view.composableVectorPipeline = proof.vector;
    }
}

static BOOL CjguiPreparedFrameProofInstalled(CJGuiInternalMetalView *view) {
    CjguiPreparedFrameResourceProof *proof = view.preparedFrameResourceProof;
    if (!proof) return YES; // Original nonprepared path retains its own contract.
    CJGuiInternalSession *ctx = CjguiLookupSession(view.sessionToken);
    if (!CjguiPreparedFrameProofMatches(ctx, proof, view.composableNodes, ctx.composableSceneVersion)) return NO;
    BOOL multi = view.composableUsesMultisampling;
    if ((multi ? 4u : 1u) != proof.sampleCount) return NO;
    return (multi ? view.composableMultisamplePipeline : view.composablePipeline) == proof.scene &&
        (!(proof.roles & CjguiFramePipelineImage) ||
            (multi ? view.composableMultisampleImagePipeline : view.composableImagePipeline) == proof.image) &&
        (!(proof.roles & CjguiFramePipelineVector) ||
            (multi ? view.composableMultisampleVectorPipeline : view.composableVectorPipeline) == proof.vector);
}

static CjguiInternalRendererStatus CjguiPrepareCandidateFrameResourcesOnMain(CJGuiInternalSession *ctx,
    CjguiComposablePreparation *p, uint64_t deadlineNs, uint32_t *outReady) {
    *outReady = 0;
    if (p.filled.count != p.nodes.count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalMetalView *view = ctx.view;
    MTLPixelFormat format = view.metalLayer.pixelFormat;
    if (!view || view.invalidated || p.sessionToken != ctx.rendererSessionToken ||
        p.sessionGeneration != ctx.sessionGeneration) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (p.frameResourceView) {
        if (p.frameResourceView != view || p.frameResourceDevice != view.device ||
            p.frameResourceFormat != format)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    } else if (p.frameResourceDevice) {
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE; // Weak view disappeared; never rebind the old fact.
    } else {
        p.frameResourceView = view; p.frameResourceDevice = view.device;
        // Every declaration has been filled exactly once before advance;
        // later units only prepare private text/layout resources. Freeze the
        // scene descriptor here rather than rescanning the whole graph per
        // tile. Adoption and actual presentation still validate real nodes.
        p.frameResourceFormat = format;
        p.frameResourceSamples = CjguiComposableSceneNeedsMultisampling(p.nodes) ? 4u : 1u;
        p.frameResourceRoles = CjguiPreparedFrameRequiredRoles(p.nodes);
    }
    NSUInteger samples = p.frameResourceSamples;
    uint32_t roles = p.frameResourceRoles;
    if (p.frameResourceProof) {
        if (!CjguiPreparedFrameProofMatchesDescriptor(ctx, p.frameResourceProof,
            p.projectionVersion, samples, roles))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        *outReady=1;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    CjguiPreparedFramePipelines *set = nil;
    CjguiInternalRendererStatus status = CjguiGetPreparedFramePipelinesOnMain(ctx, samples, format,
        roles, p.preparationId, deadlineNs, &set, outReady);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    p.frameResourcePipelines = set;
    if (!*outReady) return status;
    CjguiPreparedFrameResourceProof *proof = [CjguiPreparedFrameResourceProof new];
    proof.view = view; proof.device = set.device; proof.pixelFormat = format;
    proof.sampleCount = samples; proof.roles = roles;
    proof.sessionToken = p.sessionToken; proof.sessionGeneration = p.sessionGeneration;
    proof.preparationId = p.preparationId; proof.sceneVersion = p.projectionVersion;
    proof.scene = set.scene; proof.image = set.image; proof.vector = set.vector;
    proof.requiresDrawableLease = p.requiresDrawableLease;
    p.frameResourceProof = proof;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// A bounded scalar mailbox for the positive-deadline owner advance. AppKit
// remains the only owner of the private graph; no caller pointer escapes.
// One service wake per session slot survives cancellation without accumulating
// one dispatch block for every retired candidate.
// Owned declaration bytes share the existing preparation slot and main wake.
// A valid private graph already caps declaration bytes at 2MiB and semantic
// help at 8KiB/node. 4MiB admits that full payload plus eight PODs/metadata;
// 16MiB globally bounds simultaneous transport without changing node limits.
static const uint64_t kCjguiPreparationOwnedSlotBytes = 4u*1024u*1024u;
static const uint64_t kCjguiPreparationOwnedGlobalBytes = 16u*1024u*1024u;
enum { CjguiOwnedMixedNodeCapacity = 32, CjguiOwnedMixedStringCapacity = 9 * CjguiOwnedMixedNodeCapacity };
static _Atomic(uint64_t) gCjguiPreparationOwnedBytes;
static _Atomic(uint64_t) gCjguiPreparationOwnedSlotBytes[kCjguiSessionCapacity];
static _Atomic(uint64_t) gCjguiPreparationOwnedCapacityNeed[kCjguiSessionCapacity];
void cjgui_internal_renderer_owner_notify_work(void);
@interface CjguiOwnedPreparationOperation : NSObject {
@public
    CjguiInternalRendererPreparationOperation operation;
    uint64_t words[32]; int64_t signedWords[32];
    uint64_t reservedBytes; NSUInteger slotIndex;
}
@end
@implementation CjguiOwnedPreparationOperation
- (void)dealloc {
    if(operation.strings) {
        for(uint32_t i=0;i<operation.stringCount;i++) free((void *)operation.strings[i]);
        free((void *)operation.strings);
    }
    free((void *)operation.nodes); free((void *)operation.geometry);
    free((void *)operation.commandRows);
    if(reservedBytes) {
        atomic_fetch_sub_explicit(&gCjguiPreparationOwnedSlotBytes[slotIndex],reservedBytes,memory_order_acq_rel);
        atomic_fetch_sub_explicit(&gCjguiPreparationOwnedBytes,reservedBytes,memory_order_acq_rel);
        // A capacity waiter is an actual wake subscriber, not a polling loop.
        cjgui_internal_renderer_owner_notify_work();
    }
}
@end
static CjguiOwnedPreparationOperation *gCjguiPreparationOwnedOperations[kCjguiSessionCapacity];
#ifdef CJGUI_INTERNAL_TESTING
static void (*gCjguiOwnedPreparationNodeCompletedTestHook)(uint64_t,uint64_t,uint32_t,uint64_t);
static BOOL gCjguiOwnedPreparationAllocationFailureTest;
#endif

static CjguiInternalRendererStatus CjguiSetComposableSemanticHelpOnMain(uint64_t session,
    uint64_t preparationId,uint32_t index,const char *help);
typedef struct CjguiPreparationAdvanceTicket {
    uint32_t state; // 0 empty, 1 pending, 2 completed
    uint64_t session, generation, preparationId, nonce, deadlineNs;
    uint64_t traceTurn, traceDispatch;
    CjguiInternalRendererStatus status;
    uint32_t ready, advanced;
    uint32_t operationKind, prefix, stop; // kind0 is the existing scalar advance
} CjguiPreparationAdvanceTicket;
typedef struct CjguiPreparationAdvanceSlot {
    BOOL serviceScheduled;
    uint64_t wakeRevision;
    uint64_t retirePreparationId, retireGeneration, retireExecutingId;
    CjguiPreparationAdvanceTicket ticket;
} CjguiPreparationAdvanceSlot;
static void CjguiServicePreparationAdvance(NSUInteger index);
static void CjguiServiceOwnedPreparation(NSUInteger index,CjguiPreparationAdvanceTicket captured,
    CjguiOwnedPreparationOperation *owned,uint64_t wakeRevision);
static void CjguiServiceOwnedPreparationRetirement(NSUInteger index);
static CjguiInternalRendererStatus CjguiTraceDrawableRefusal(CJGuiInternalSession *ctx,
    uint64_t preparationId,uint64_t projectionVersion,uint64_t reason) {
    if (ctx && CjguiFallbackTraceEnabled()) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        cjgui_internal_renderer_fallback_trace(ctx.rendererSessionToken,ctx.sessionGeneration,h.identity,
            preparationId,25,CJGUI_INTERNAL_RENDERER_SCENE_STALE,ctx.composableSceneVersion,projectionVersion,
            0,h.bindingEpoch,h.transferId,h.afterVersion,(int64_t)h.contextEpoch,
            h.rangeNonce,h.cutoffRange,UINT64_MAX,UINT64_MAX,reason);
    }
    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
}

static CjguiInternalRendererStatus CjguiReserveComposableDrawableOnMain(uint64_t session,
    uint64_t preparationId,uint64_t projectionVersion,uint32_t *outReady);

// Private, bounded observation only. OFF caches the setting and formats no row.
static void CjguiTracePreparationPacket(uint32_t event,uint64_t session,uint64_t generation,
    uint64_t preparation,uint64_t nonce,const CjguiInternalRendererPreparationOperation *operation,
    int32_t status,uint32_t prefix,uint64_t deadline,uint64_t bytes) {
    static dispatch_once_t once;
    static BOOL enabled;
    static _Atomic(uint32_t) rows;
    dispatch_once(&once,^{const char *setting=getenv("CJGUI_PREPARATION_PACKET_TRACE");
        enabled=setting && strcmp(setting,"1")==0;});
    if(!enabled || !operation || operation->kind!=CJGUI_PREPARATION_OPERATION_MIXED_NODES ||
        atomic_fetch_add_explicit(&rows,1,memory_order_relaxed)>=1024) return;
    fprintf(stderr,"CJGUI_PREPARATION_PACKET event=%u session=%llu generation=%llu preparation=%llu "
        "nonce=%llu kind=%u first=%u count=%u status=%d prefix=%u deadline_ns=%llu bytes=%llu mono_ns=%llu\n",
        event,(unsigned long long)session,(unsigned long long)generation,(unsigned long long)preparation,
        (unsigned long long)nonce,operation->kind,operation->firstIndex,operation->count,status,prefix,
        (unsigned long long)deadline,(unsigned long long)bytes,
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns());
}

static pthread_mutex_t gCjguiPreparationAdvanceLock = PTHREAD_MUTEX_INITIALIZER;
static CjguiPreparationAdvanceSlot gCjguiPreparationAdvanceSlots[
    sizeof(gCjguiCoordinateSessionGeneration) / sizeof(gCjguiCoordinateSessionGeneration[0])];
static uint64_t gCjguiPreparationAdvanceNextNonce = 1;
#ifdef CJGUI_INTERNAL_TESTING
enum { kCjguiMixedTestRows = 64, kCjguiMixedTestFields = 9 };
static pthread_mutex_t gCjguiPreparationTestLock = PTHREAD_MUTEX_INITIALIZER;
static struct {
    uint64_t generation, writes;
    int64_t rows[kCjguiMixedTestRows][kCjguiMixedTestFields];
    uint64_t orderGeneration, orderSerial, orderPreparation, menuConsumed, drawableAdmitted;
    BOOL observeOrder;
} gCjguiPreparationTestFacts[kCjguiSessionCapacity];
static _Atomic(uint8_t) gCjguiMenuPreparationTestHeld[kCjguiSessionCapacity];
static void CjguiRecordMixedTest(NSUInteger index, uint64_t preparation, uint64_t nonce,
    uint32_t count, uint32_t event, int32_t status, uint32_t prefix,
    uint64_t deadline, uint64_t generation, uint64_t bytes) {
    pthread_mutex_lock(&gCjguiPreparationTestLock);
    if (gCjguiPreparationTestFacts[index].generation != generation) {
        gCjguiPreparationTestFacts[index].generation = generation;
        gCjguiPreparationTestFacts[index].writes = 0;
    }
    uint64_t sequence = gCjguiPreparationTestFacts[index].writes++;
    int64_t row[kCjguiMixedTestFields] = {(int64_t)preparation,(int64_t)nonce,count,event,
        status,prefix,(int64_t)deadline,(int64_t)generation,(int64_t)bytes};
    memcpy(gCjguiPreparationTestFacts[index].rows[sequence % kCjguiMixedTestRows],row,sizeof(row));
    pthread_mutex_unlock(&gCjguiPreparationTestLock);
}
CjguiInternalRendererStatus cjgui_internal_renderer_test_mixed_packet_records(
    uint64_t session, int64_t *outRows, uint32_t capacityRows, uint32_t *outCount) {
    if (!session || session > kCjguiSessionCapacity || !outRows || !outCount ||
        !capacityRows || capacityRows > kCjguiMixedTestRows) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSUInteger index = session-1;
    uint64_t generation = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],memory_order_acquire);
    if (!generation) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    pthread_mutex_lock(&gCjguiPreparationTestLock);
    uint64_t writes = gCjguiPreparationTestFacts[index].generation == generation ?
        gCjguiPreparationTestFacts[index].writes : 0;
    *outCount = (uint32_t)MIN(writes,capacityRows);
    for (uint32_t i=0;i<*outCount;i++) memcpy(outRows+i*kCjguiMixedTestFields,
        gCjguiPreparationTestFacts[index].rows[(writes-*outCount+i)%kCjguiMixedTestRows],
        kCjguiMixedTestFields*sizeof(int64_t));
    pthread_mutex_unlock(&gCjguiPreparationTestLock);
    return CJGUI_INTERNAL_RENDERER_OK;
}
static void CjguiRecordPreparationOrderTest(NSUInteger index, uint64_t generation,
    uint64_t preparation, uint32_t kind, BOOL consumed) {
    pthread_mutex_lock(&gCjguiPreparationTestLock);
    if (gCjguiPreparationTestFacts[index].observeOrder &&
        gCjguiPreparationTestFacts[index].orderGeneration == generation) {
        uint64_t serial = ++gCjguiPreparationTestFacts[index].orderSerial;
        if (kind == CJGUI_PREPARATION_OPERATION_COMMAND_BEGIN) {
            if (!gCjguiPreparationTestFacts[index].orderPreparation)
                gCjguiPreparationTestFacts[index].orderPreparation = preparation;
            if (consumed && preparation == gCjguiPreparationTestFacts[index].orderPreparation)
                gCjguiPreparationTestFacts[index].menuConsumed = serial;
        } else if (kind == CJGUI_PREPARATION_OPERATION_DRAWABLE && !consumed &&
            preparation == gCjguiPreparationTestFacts[index].orderPreparation &&
            !gCjguiPreparationTestFacts[index].drawableAdmitted)
            gCjguiPreparationTestFacts[index].drawableAdmitted = serial;
    }
    pthread_mutex_unlock(&gCjguiPreparationTestLock);
}
CjguiInternalRendererStatus cjgui_internal_renderer_test_menu_preparation_gate(
    uint64_t session, uint8_t held) {
    if (!session || session > kCjguiSessionCapacity || held > 1) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSUInteger index=session-1;
    uint64_t generation=atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],memory_order_acquire);
    if (!generation) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (held) {
        pthread_mutex_lock(&gCjguiPreparationTestLock);
        gCjguiPreparationTestFacts[index].orderGeneration=generation;
        gCjguiPreparationTestFacts[index].orderSerial=0;
        gCjguiPreparationTestFacts[index].orderPreparation=0;
        gCjguiPreparationTestFacts[index].menuConsumed=0;
        gCjguiPreparationTestFacts[index].drawableAdmitted=0;
        gCjguiPreparationTestFacts[index].observeOrder=YES;
        pthread_mutex_unlock(&gCjguiPreparationTestLock);
    }
    atomic_store_explicit(&gCjguiMenuPreparationTestHeld[index],held,memory_order_release);
    if (!held) dispatch_async(dispatch_get_main_queue(),^{ CjguiServicePreparationAdvance(index); });
    return CJGUI_INTERNAL_RENDERER_OK;
}
CjguiInternalRendererStatus cjgui_internal_renderer_test_menu_preparation_order(
    uint64_t session,uint64_t *outMenuConsumed,uint64_t *outDrawableAdmitted,uint64_t *outPreparation) {
    if (!session || session>kCjguiSessionCapacity || !outMenuConsumed || !outDrawableAdmitted || !outPreparation)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSUInteger index=session-1;
    pthread_mutex_lock(&gCjguiPreparationTestLock);
    *outMenuConsumed=gCjguiPreparationTestFacts[index].menuConsumed;
    *outDrawableAdmitted=gCjguiPreparationTestFacts[index].drawableAdmitted;
    *outPreparation=gCjguiPreparationTestFacts[index].orderPreparation;
    pthread_mutex_unlock(&gCjguiPreparationTestLock);
    return CJGUI_INTERNAL_RENDERER_OK;
}
#endif
void cjgui_internal_renderer_owner_notify_work(void);
// Resource completions reuse the existing bounded mailbox/main service.
// A pending resource is not itself a completed owner step. A revision also
// preserves a completion that races an already scheduled/running main service.
static void CjguiWakePendingPreparationAdvances(void) {
    NSUInteger scheduled[kCjguiSessionCapacity]; NSUInteger count=0;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    for (NSUInteger index=0;index<kCjguiSessionCapacity;index++) {
        CjguiPreparationAdvanceSlot *slot=&gCjguiPreparationAdvanceSlots[index];
        if (slot->ticket.state!=1 || slot->ticket.generation==0 ||
            slot->ticket.generation!=atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],memory_order_acquire)) continue;
        slot->wakeRevision++;
        if (!slot->serviceScheduled) { slot->serviceScheduled=YES;scheduled[count++]=index; }
    }
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    for (NSUInteger i=0;i<count;i++) {
        NSUInteger index=scheduled[i];
        dispatch_async(dispatch_get_main_queue(),^{ CjguiServicePreparationAdvance(index); });
    }
}

static void CjguiRetirePreparationAdvance(uint64_t session, uint64_t preparationId) {
    if (!session || session > kCjguiSessionCapacity) return;
    CjguiPreparationAdvanceTicket retired = {0};
    CjguiPreparationAdvanceTicket observed = {0};
    __attribute__((objc_precise_lifetime)) CjguiOwnedPreparationOperation *retiredOwned=nil;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *slot = &gCjguiPreparationAdvanceSlots[session - 1];
    observed=slot->ticket;
    if (!preparationId || slot->ticket.preparationId == preparationId) {
        retired = slot->ticket;
        retiredOwned=gCjguiPreparationOwnedOperations[session-1];
        gCjguiPreparationOwnedOperations[session-1]=nil;
        memset(&slot->ticket, 0, sizeof(slot->ticket));
    }
    // A queued/running service still owns its single wake. It will either
    // observe empty or service a newly admitted, independently frozen ticket.
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if (CjguiFallbackTraceEnabled()) {
        uint64_t generation=atomic_load_explicit(&gCjguiCoordinateSessionGeneration[session-1],memory_order_acquire);
        CjguiFallbackTicketTrace(session,generation,preparationId,3,0,observed.nonce,observed.generation,
            observed.preparationId,observed.operationKind,observed.state);
    }
    retiredOwned=nil;
    if (retired.nonce) cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
        retired.session, retired.traceTurn, retired.preparationId, retired.traceDispatch,
        retired.generation, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_CANCEL, 0);
}

static CjguiInternalRendererStatus CjguiAdvanceComposablePreparationOnMain(uint64_t session, uint64_t preparationId,
    uint64_t deadlineNs, uint32_t *outReady) {
    if (outReady) *outReady = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiComposablePreparation *p = ctx.composablePreparation;
    if (!p || p.preparationId != preparationId || !outReady)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (deadlineNs) p.requiresDrawableLease=YES;
    // Each main-queue entry fully verifies the live TextKit source, including
    // attributes that can change without an owner generation. Resuming worker
    // work follows this same entry before adopting it into the private graph.
    if (!CjguiPreparationNativeSourceMatches(ctx, p))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    // Batch private progress within the SAME absolute owner allowance. The
    // zero-deadline caller retains its original one-unit contract.
    const NSUInteger maximumUnits = deadlineNs ? 256u : 1u;
    for (NSUInteger unit = 0; unit < maximumUnits; ++unit) {
        // These synchronous units work on private resources. Keep the scalar
        // source gate per unit without recopying the accepted attributed body.
        if (unit > 0 && !CjguiPreparationNativeSourceBasisMatches(ctx, p))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint64_t now = cjgui_internal_renderer_owner_clock_ns();
        // Main queue latency and prior units consume this original deadline.
        // Retain the 12ms admission for the real TextKit/raster unit and tail.
        if (deadlineNs && (now >= deadlineNs || deadlineNs - now < 12000000u))
            return CJGUI_INTERNAL_RENDERER_OK;
        uint32_t pipelinesReady = 0;
        CjguiInternalRendererStatus frameStatus = CjguiPrepareCandidateFrameResourcesOnMain(ctx, p, deadlineNs, &pipelinesReady);
        if (frameStatus != CJGUI_INTERNAL_RENDERER_OK) return frameStatus;
        // All declarations are filled and the original source/deadline/frame
        // gates above still run first. A known unsupported focused source
        // would reject this same frozen candidate when its node is reached;
        // discover that before preparing unrelated private prefix resources.
        // The zero-deadline API retains its original one-unit behavior.
        if (deadlineNs && p.nodeCursor == 0 && p.phase == 0) {
            for (CJGuiInternalComposableSceneNode *candidate in p.nodes) {
                if ((int64_t)candidate.node.nodeId != p.activeNodeId ||
                    candidate.node.resourceId != p.activeResourceId ||
                    candidate.node.nodeKind != p.activeNodeKind ||
                    !CjguiStagedNodeIsFocusedInput(ctx, candidate)) continue;
                NSString *runs = p.runs[@(candidate.node.nodeId)] ?: @"";
                const char *refusal = CjguiPreparationActiveNodeReuseRefusal(ctx, candidate, runs, p.scale);
                if (refusal) return CjguiPreparationUnsupported(ctx, p, candidate, refusal);
                break;
            }
        }
        NSUInteger nodeBefore = p.nodeCursor;
        NSUInteger phaseBefore = p.phase;
        NSUInteger tileBefore = p.tileCursor;
        uint64_t turn = CjguiOwnerTraceCurrentTurn();
        uint64_t unitSpan = cjgui_internal_renderer_owner_trace_record(CJGUI_OWNER_TRACE_PHASE_BEGIN,
            session, turn, preparationId, 0, ctx.sessionGeneration, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_UNIT, 0);
        CjguiRetireComposablePreparationUnit(ctx);
        CjguiInternalRendererStatus status = CjguiAdvanceComposablePreparationUnit(ctx, p);
        cjgui_internal_renderer_owner_trace_record(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
            session, turn, preparationId, 0, ctx.sessionGeneration,
            CJGUI_OWNER_PHASE_NATIVE_PREPARATION_NODE_CURSOR, p.nodeCursor);
        cjgui_internal_renderer_owner_trace_record(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
            session, turn, preparationId, 0, ctx.sessionGeneration,
            CJGUI_OWNER_PHASE_NATIVE_PREPARATION_SUBPHASE, p.phase);
        cjgui_internal_renderer_owner_trace_record(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
            session, turn, preparationId, 0, ctx.sessionGeneration,
            CJGUI_OWNER_PHASE_NATIVE_PREPARATION_TILE_CURSOR, p.tileCursor);
        cjgui_internal_renderer_owner_trace_record(CJGUI_OWNER_TRACE_PHASE_END,
            session, turn, preparationId, 0, ctx.sessionGeneration, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_UNIT, unitSpan);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        if (p.ready && pipelinesReady) {
            // Recheck the complete source before exposing a batched result.
            // Promotion independently repeats this check on its own entry.
            if (deadlineNs && !CjguiPreparationNativeSourceMatches(ctx, p))
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            *outReady = 1;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        // A worker admission/wait is a yield, never 256 polls in this main
        // dispatch. Likewise stop on a successful unit with no actual progress.
        if (p.textLayoutJob || p.textLayoutWaitTicket ||
            (p.nodeCursor == nodeBefore && p.phase == phaseBefore && p.tileCursor == tileBefore))
            return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiCancelComposablePreparationOnMain(uint64_t session, uint64_t preparationId) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!preparationId) {
        CjguiDrawableAcquireSlot *slot=ctx.view.drawableAcquireSlot;
        if (slot.preparationId==0 && slot.projectionVersion!=0) {
            CjguiCancelDrawableSlot(ctx);
            CjguiScheduleAcceptedTextPaintWake(ctx);
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (ctx.stagedModalReturn && ctx.stagedModalReturn->words[15] == preparationId)
        ctx.stagedModalReturn = nil;
    BOOL retiredStaged=NO;
    CjguiComposablePreparation *p = ctx.composablePreparation;
    if (ctx.stagedFrameResourceProof.preparationId == preparationId &&
        ctx.stagedFrameResourceProof.sessionGeneration == ctx.sessionGeneration) {
        CjguiRetireStagedDrawableLease(ctx);
        ctx.stagedFrameResourceProof = nil;
        retiredStaged=YES;
    }
    if (!p) { CjguiRetirePreparationAdvance(session, preparationId); return CJGUI_INTERNAL_RENDERER_OK; }
    if (p.preparationId != preparationId)
        return retiredStaged ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiRetirePreparationAdvance(session, preparationId);
    CjguiRetirePreparationDrawableLease(ctx,p);
    p.frameResourceProof = nil; p.frameResourcePipelines = nil;
    CjguiPreparationTraceReuseCounters(ctx, p);
    p.retiring = YES; ctx.composablePreparation = nil;
    CjguiRestoreAcceptedComposableImageDemand(ctx);
    CjguiCancelTextPreparationWorker(p);
    if (!ctx.retiringComposablePreparations) ctx.retiringComposablePreparations = [NSMutableArray array];
    [ctx.retiringComposablePreparations addObject:p];
    CjguiOwnerPumpTicketNoteWork(ctx);
    CjguiRetireComposablePreparationUnit(ctx);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void CjguiPreparationPromoteFirstRefusal(CJGuiInternalSession *ctx,
    CjguiComposablePreparation *p, uint64_t requested, const char *field,
    CjguiInternalRendererStatus status, uint64_t frozen, uint64_t actual) {
    const char *enabled=getenv("CJGUI_PREPARATION_SOURCE_FIRST_REFUSAL");
    if (!enabled || strcmp(enabled,"1") || (p && p.nativeSourceRefusalRecorded)) return;
    if (p) p.nativeSourceRefusalRecorded=YES;
    fprintf(stdout,"CJGUI_PREPARATION_PROMOTE_FIRST_REFUSAL mono_ns=%llu session=%llu generation=%llu "
        "preparation=%llu status=%u field=%s frozen=%llu actual=%llu\n",
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),(unsigned long long)ctx.rendererSessionToken,
        (unsigned long long)ctx.sessionGeneration,(unsigned long long)requested,status,field,
        (unsigned long long)frozen,(unsigned long long)actual);
}

static CjguiInternalRendererStatus CjguiPromoteComposablePreparationOnMain(uint64_t session, uint64_t preparationId) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiComposablePreparation *p = ctx.composablePreparation;
    const char *precondition = NULL; uint64_t frozen = 0, actual = 0;
    if (!p) { precondition="preparation.missing"; frozen=preparationId; }
    else if (p.preparationId!=preparationId) { precondition="preparation.identity"; frozen=preparationId; actual=p.preparationId; }
    else if (!p.ready) { precondition="preparation.ready"; frozen=1; }
    else if (p.filled.count!=p.nodes.count) { precondition="preparation.filled"; frozen=p.nodes.count; actual=p.filled.count; }
    else if (ctx.stagedComposableSceneVersion!=p.projectionVersion) { precondition="staged.scene"; frozen=p.projectionVersion; actual=ctx.stagedComposableSceneVersion; }
    else if (ctx.stagedComposableNodes.count!=p.nodes.count) { precondition="staged.nodes"; frozen=p.nodes.count; actual=ctx.stagedComposableNodes.count; }
    if (precondition) {
        CjguiPreparationPromoteFirstRefusal(ctx,p,preparationId,precondition,CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,frozen,actual);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    // Input may change after the last preparation unit and before promotion.
    // The accepted A scene remains live; B's detached resources are obsolete.
    if (!CjguiPreparationNativeSourceMatches(ctx, p))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!CjguiPreparedFrameProofMatches(ctx, p.frameResourceProof, p.nodes, p.projectionVersion)) {
        const char *diagnostic=getenv("CJGUI_PREPARATION_SOURCE_FIRST_REFUSAL");
        if (diagnostic && strcmp(diagnostic,"1")==0) {
        CjguiPreparedFrameResourceProof *proof=p.frameResourceProof;
        CJGuiInternalMetalView *view=ctx.view;
        const char *field="frame.pipeline";uint64_t before=1,after=0;
        if (!proof) { field="frame.proof_missing"; }
        else if (!view || view.invalidated || proof.view!=view) { field="frame.view"; }
        else if (proof.sessionToken!=ctx.rendererSessionToken) {
            field="frame.session";before=proof.sessionToken;after=ctx.rendererSessionToken;
        } else if (proof.sessionGeneration!=ctx.sessionGeneration) {
            field="frame.generation";before=proof.sessionGeneration;after=ctx.sessionGeneration;
        } else if (proof.sceneVersion!=p.projectionVersion) {
            field="frame.scene";before=proof.sceneVersion;after=p.projectionVersion;
        } else if (!proof.preparationId) { field="frame.preparation"; }
        else if (proof.device!=view.device || view.metalLayer.device!=proof.device) { field="frame.device"; }
        else if (proof.pixelFormat!=view.metalLayer.pixelFormat || proof.pixelFormat!=MTLPixelFormatBGRA8Unorm) {
            field="frame.format";before=proof.pixelFormat;after=view.metalLayer.pixelFormat;
        } else if (proof.sampleCount!=(CjguiComposableSceneNeedsMultisampling(p.nodes)?4u:1u)) {
            field="frame.samples";before=proof.sampleCount;after=CjguiComposableSceneNeedsMultisampling(p.nodes)?4u:1u;
        } else if (proof.roles!=CjguiPreparedFrameRequiredRoles(p.nodes)) {
            field="frame.roles";before=proof.roles;after=CjguiPreparedFrameRequiredRoles(p.nodes);
        } else if (!proof.scene) { field="frame.scene_pipeline_missing"; }
        else if (proof.scene.device!=proof.device) { field="frame.scene_pipeline_device"; }
        else if ((proof.roles&CjguiFramePipelineImage) && !proof.image) { field="frame.image_pipeline_missing"; }
        else if ((proof.roles&CjguiFramePipelineImage) && proof.image.device!=proof.device) { field="frame.image_pipeline_device"; }
        else if ((proof.roles&CjguiFramePipelineVector) && !proof.vector) { field="frame.vector_pipeline_missing"; }
        else if ((proof.roles&CjguiFramePipelineVector) && proof.vector.device!=proof.device) { field="frame.vector_pipeline_device"; }
        CjguiPreparationPromoteFirstRefusal(ctx,p,preparationId,field,CJGUI_INTERNAL_RENDERER_SCENE_STALE,before,after);
        }
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    for (NSNumber *key in p.runs)
        if (![(ctx.composableTextStyleRunsRaw[key] ?: @"") isEqualToString:p.runs[key]]) {
            const char *diagnostic=getenv("CJGUI_PREPARATION_SOURCE_FIRST_REFUSAL");
            if (diagnostic && !strcmp(diagnostic,"1") && !p.nativeSourceRefusalRecorded) {
                NSString *before=p.runs[key] ?: @"", *after=ctx.composableTextStyleRunsRaw[key] ?: @"";
                fprintf(stdout,"CJGUI_PREPARATION_RUN_FIRST_REFUSAL node=%llu frozen_base64=%s actual_base64=%s\n",
                    (unsigned long long)key.unsignedLongLongValue,
                    [[before dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0].UTF8String,
                    [[after dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0].UTF8String);
            }
            CjguiPreparationPromoteFirstRefusal(ctx,p,preparationId,"runs",CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                [p.runs[key] length],[(ctx.composableTextStyleRunsRaw[key] ?: @"") length]);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
    CjguiPreparationTraceReuseCounters(ctx, p);
    // Transfer the SAME prepared native nodes/layouts/textures. The original
    // staging / present / H settle chain alone publishes them after this.
    ctx.stagedNativeTextSourcePreparation=p.residentTextSource ? p : nil;
    for(CJGuiInternalComposableSceneNode *node in p.nodes)
        if(node.preservedValueIsFrozen) { ctx.stagedNativeTextSourcePreparation=p;break; }
    ctx.stagedComposableNodes = p.nodes;
    ctx.stagedFrameResourceProof = p.frameResourceProof;
    ctx.stagedCaretProjection = p.caretProjection;
    ctx.stagedComposableGeometryIndices = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, p.nodes.count)];
    ctx.composableSceneNodeUpdateCount = CjguiSaturatingAddU64(ctx.composableSceneNodeUpdateCount, p.nodes.count);
    ctx.composablePreparation = nil;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_resident_text_source(
    uint64_t session, uint64_t preparationId, uint64_t transferId, uint64_t proxyGeneration,
    uint64_t window, uint64_t context, uint64_t binding, uint64_t nativeRevision,
    int64_t ownerVersion, uint32_t selectionStart, uint32_t selectionEnd,
    uint64_t viewportNode, int64_t viewportResource, uint32_t viewportKind) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiComposablePreparation *p=ctx.composablePreparation;
        CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
        if (!p || p.preparationId!=preparationId || p.baseSceneVersion!=ctx.composableSceneVersion ||
            p.sessionGeneration!=ctx.sessionGeneration || !transferId ||
            ctx.installedRangeBasis.selectionTransferId!=transferId ||
            !CjguiInstalledRangeBasisMatchesActual(ctx,o) ||
            viewportKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiResidentTextSource *resident=ctx.residentTextSource;
        if (!resident || !CjguiResidentTextSourceMatchesActual(ctx,resident)) {
            CjguiCaretInputSnapshot *a=CjguiCaptureCaretInputSnapshot(ctx);
            if (!a || !CjguiFrozenCaretSourceMatchesActual(ctx,a) ||
                a.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            CJGuiInternalComposableSceneNode *container=nil,*source=nil;
            for (CJGuiInternalComposableSceneNode *node in o.nodes) {
                if (node.node.nodeId==viewportNode) container=node;
                if (node.node.nodeId==a.candidate.nodeId) source=node;
            }
            if (!container || !source || container.node.resourceId!=viewportResource ||
                container.node.nodeKind!=viewportKind || source.index<=container.index ||
                source.index>=container.index+container.node.effectGroupSubtreeCount)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            // Retain the existing immutable installed bytes, not another body
            // copy for each wheel/candidate. Actual equality was checked above.
            if (![a.body isEqualToData:ctx.installedRangeBasis.sourceUtf8])
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            a.body=ctx.installedRangeBasis.sourceUtf8;
            resident=[CjguiResidentTextSource new];resident.source=a;resident.transferId=transferId;
            resident.viewportNode=viewportNode;resident.viewportResource=viewportResource;resident.viewportKind=viewportKind;
        }
        CjguiCaretInputSnapshot *a=resident.source;
        if (resident.viewportNode!=viewportNode || resident.viewportResource!=viewportResource ||
            resident.viewportKind!=viewportKind || a.proxyGeneration!=proxyGeneration ||
            a.candidate.windowInstanceToken!=window || a.candidate.contextEpoch!=context ||
            a.candidate.bindingEpoch!=binding || a.selectionRevision!=nativeRevision ||
            a.acceptedVersion!=ownerVersion || selectionEnd<selectionStart ||
            !NSEqualRanges(a.selection,NSMakeRange(selectionStart,selectionEnd-selectionStart)) ||
            !CjguiFrozenCaretSourceMatchesActual(ctx,a)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        p.residentTextSource=resident;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_begin_composable_preparation(uint64_t session, uint64_t preparationId,
    uint64_t baseSceneVersion, uint64_t projectionVersion, uint32_t nodeCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, preparationId, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_BEGIN, ^{ status = CjguiBeginComposablePreparationOnMain(session,
            preparationId, baseSceneVersion, projectionVersion, nodeCount); }); return status;
    }
    return CjguiBeginComposablePreparationOnMain(session, preparationId, baseSceneVersion, projectionVersion, nodeCount);
}
CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_node(uint64_t session, uint64_t preparationId,
    uint32_t index, const CjguiInternalRendererComposableNode *node, const CjguiInternalRendererComposableGeometry *geometry,
    const char *label, const char *value, const char *semanticId, const char *bindingKey, const char *rowKey,
    const char *parentRowKey, const char *semanticLabel, const char *encodedRuns) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, preparationId, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_NODE, ^{ status = CjguiPrepareComposableNodeOnMain(session, preparationId,
            index, node, geometry, label, value, semanticId, bindingKey, rowKey, parentRowKey, semanticLabel, encodedRuns); }); return status;
    }
    return CjguiPrepareComposableNodeOnMain(session, preparationId, index, node, geometry,
        label, value, semanticId, bindingKey, rowKey, parentRowKey, semanticLabel, encodedRuns);
}
// The frozen path/id/version use the existing bounded image domain. Borrowed
// UTF-8 is consumed on the synchronous main hop; no business value is stored here.
CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_image_node_resource(
    uint64_t session,uint64_t preparationId,uint32_t index,const char *path,const char *identity,uint64_t version) {
    if (!path || !identity || strnlen(path,1048577)>1048576 || strnlen(identity,1048577)>1048576)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        CjguiOwnerTraceDispatchSync(session,index,CJGUI_OWNER_PHASE_NATIVE_SCENE_NODE,^{
            status=cjgui_internal_renderer_prepare_composable_image_node_resource(session,preparationId,index,path,identity,version);
        }); return status;
    }
    CJGuiInternalSession *ctx=CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiComposablePreparation *p=ctx.composablePreparation;
    if (!p || p.preparationId!=preparationId || p.phase || p.nodeCursor || p.ready ||
        index>=p.nodes.count || ![p.filled containsIndex:index] || [p.declaredImages containsIndex:index])
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneNode *node=p.nodes[index];
    if (node.node.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSString *resourcePath=[NSString stringWithUTF8String:path], *resourceId=[NSString stringWithUTF8String:identity];
    if (!resourcePath || !resourceId) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // Transfer payloads retain their original admission/lease path; they are
    // deliberately not admitted through the ordinary async asset loader.
    if ([resourcePath hasPrefix:@"cjgui-transfer:"]) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    NSUInteger bytes=strlen(path)+strlen(identity);
    if (bytes>2u*1024u*1024u-p.ownedPacketBytes) return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    node.imageResourcePath=resourcePath;node.imageResourceId=resourceId;node.imageResourceVersion=version;
    node.imageEncodedData=nil;
    NSString *key=nil;uint32_t state=0;
    id<MTLTexture> texture=CjguiComposableImageTexture(ctx,session,resourcePath,resourceId,version,nil,&key,&state);
    node.imageTextureCacheKey=key ?: @"";
    if (key.length) CjguiSubscribeComposableImageResource(ctx, CjguiComposableImageDomainForSession(ctx).resources[key]);
    if (texture) {node.imageTexture=texture;node.imageTextureContentKey=key ?: @"";}
    else if (!node.imageTexture) node.imageTextureContentKey=@"";
    if (!p.declaredImages) p.declaredImages=[NSMutableIndexSet indexSet];
    [p.declaredImages addIndex:index];p.ownedPacketBytes+=bytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiPrepareComposableNodeBatchOnMain(uint64_t session,
    uint64_t preparationId, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes, const CjguiInternalRendererComposableGeometry *geometry,
    const char *const *strings, uint64_t deadlineNs, uint32_t *outCopied) {
    if (!outCopied) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCopied = 0;
    if (!count || count > CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY || !nodes || !geometry || !strings ||
        firstIndex > UINT32_MAX - count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiComposablePreparation *p = ctx.composablePreparation;
    if (!p || p.preparationId != preparationId || p.phase != 0 || p.nodeCursor || p.ready ||
        firstIndex + count > p.nodes.count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    for (uint32_t i = 0; i < count; i++) {
        // The retained normal RED used the complete owner allowance uploading
        // 100 scalar nodes, leaving 0.5ms for >1ms of real sibling/observer work.
        // Keep that work inside the original turn and leave its measured tail.
        // Recheck on actual main entry and before each copied node, so queue
        // latency cannot admit a whole stale batch. Zero is the old unpaced ABI.
        uint64_t now = cjgui_internal_renderer_owner_clock_ns();
        if (deadlineNs && (now >= deadlineNs || deadlineNs - now < 2000000u)) return CJGUI_INTERNAL_RENDERER_OK;
        const char *const *s = strings + i * 8u;
        CjguiInternalRendererStatus status = CjguiPrepareComposableNodeOnMain(session, preparationId,
            firstIndex + i, nodes + i, geometry + i, s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7]);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        *outCopied += 1;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiReuseComposableNodeBatchWithStopOnMain(uint64_t session,
    uint64_t preparationId, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes,
    const CjguiInternalRendererComposableGeometry *geometry, uint64_t deadlineNs, uint32_t *outReused,
    uint32_t *outStop, BOOL sourceCheckedInMainEntry) {
    if (!outReused) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outReused = 0;
    if(outStop)*outStop=CJGUI_PREPARATION_STOP_COMPLETE;
    if (!count || count > CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY || !nodes || !geometry ||
        firstIndex > UINT32_MAX - count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiComposablePreparation *p = ctx.composablePreparation;
    if (!p || p.preparationId != preparationId || p.sessionToken != session || p.phase != 0 ||
        p.nodeCursor || p.ready || firstIndex + count > p.nodes.count)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    for (uint32_t offset = 0; offset < count; ++offset) {
        uint64_t now = cjgui_internal_renderer_owner_clock_ns();
        if (deadlineNs && (now >= deadlineNs || deadlineNs - now < 2000000u)) break;
        // Each main-queue batch begins by reading the actual attributed
        // source, including temporary changes not covered by generations.
        // The remaining slots only modify private clones on this same
        // synchronous entry. Keep checking the scalar basis and deadline.
        BOOL sourceMatches = offset == 0 && !sourceCheckedInMainEntry
            ? CjguiPreparationNativeSourceMatches(ctx, p) : CjguiPreparationNativeSourceBasisMatches(ctx, p);
        if (!sourceMatches) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint32_t index = firstIndex + offset;
        const CjguiInternalRendererComposableNode *raw = nodes + offset;
        const CjguiInternalRendererComposableGeometry *sidecar = geometry + offset;
        if (raw->projectionVersion != p.projectionVersion ||
            !CjguiPreparationGeometryValid(raw, sidecar) || [p.filled containsIndex:index])
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        CJGuiInternalComposableSceneNode *clone = p.nodes[index];
        if (!clone) { if(outStop)*outStop=CJGUI_PREPARATION_STOP_CACHE_MISS; break; }
        CjguiInternalRendererComposableNode cloneDeclaration = clone.node;
        if (!CjguiPreparationDeclarationEquals(&cloneDeclaration, raw, p.projectionVersion)) {
            if(outStop)*outStop=CJGUI_PREPARATION_STOP_CACHE_MISS;break;
        }
        // The clone is private to this preparation. Only its scene version and
        // current geometry are refreshed; accepted strings/semantics/paint
        // resources remain shared.
        clone.node = *raw;
        clone.geometry = *sidecar;
        CjguiInternalRendererStatus preserved=CjguiResolvePreparationPreservedValue(ctx,p,clone,
            raw->preservesActiveLocalText!=0);
        if(preserved!=CJGUI_INTERNAL_RENDERER_OK)return preserved;
        // Reuse is qualified against the accepted declaration, not the paint
        // cache signature (which may outlive a text-to-nontext slot change).
        // Cangjie's packet has already proved its new declaration equal to A.
        NSString *declaredRuns=ctx.composableTextStyleRunsRaw[@(raw->nodeId)] ?: @"";
        CjguiInternalRendererStatus runStatus=CjguiComposableValidateSelectionBackgroundRuns(declaredRuns,clone.value);
        if(runStatus!=CJGUI_INTERNAL_RENDERER_OK)return runStatus;
        clone.index = index;
        p.runs[@(raw->nodeId)] = declaredRuns;
        [p.filled addIndex:index];
        if (p.declarationReusedCount < UINT64_MAX) p.declarationReusedCount++;
        if (p.geometryWrittenCount < UINT64_MAX) p.geometryWrittenCount++;
        *outReused += 1;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiReuseComposableNodeBatchOnMain(uint64_t session,
    uint64_t preparationId,uint32_t firstIndex,uint32_t count,
    const CjguiInternalRendererComposableNode *nodes,const CjguiInternalRendererComposableGeometry *geometry,
    uint64_t deadlineNs,uint32_t *outReused) {
    return CjguiReuseComposableNodeBatchWithStopOnMain(session,preparationId,firstIndex,count,
        nodes,geometry,deadlineNs,outReused,NULL,NO);
}
CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_node_batch(uint64_t session,
    uint64_t preparationId, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes, const CjguiInternalRendererComposableGeometry *geometry,
    const char *const *strings, uint64_t deadlineNs, uint32_t *outCopied) {
    if (outCopied) *outCopied = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        // Borrowed packet memory is owned by the caller until this synchronous
        // block returns. No pointer is retained or handed to an async callback.
        CjguiOwnerTraceDispatchSync(session, preparationId, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_NODE, ^{
            status = CjguiPrepareComposableNodeBatchOnMain(session, preparationId, firstIndex, count,
                nodes, geometry, strings, deadlineNs, outCopied);
        });
        return status;
    }
    return CjguiPrepareComposableNodeBatchOnMain(session, preparationId, firstIndex, count,
        nodes, geometry, strings, deadlineNs, outCopied);
}
CjguiInternalRendererStatus cjgui_internal_renderer_reuse_composable_node_batch(uint64_t session,
    uint64_t preparationId, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes,
    const CjguiInternalRendererComposableGeometry *geometry, uint64_t deadlineNs, uint32_t *outReused) {
    if (outReused) *outReused = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, preparationId, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_NODE, ^{
            status = CjguiReuseComposableNodeBatchOnMain(session, preparationId, firstIndex, count,
                nodes, geometry, deadlineNs, outReused);
        });
        return status;
    }
    return CjguiReuseComposableNodeBatchOnMain(session, preparationId, firstIndex, count,
        nodes, geometry, deadlineNs, outReused);
}
static uint32_t CjguiOwnedPreparationPhase(uint32_t kind) {
    if(kind==CJGUI_PREPARATION_OPERATION_BEGIN)return CJGUI_OWNER_PHASE_NATIVE_PREPARATION_BEGIN;
    if(kind==CJGUI_PREPARATION_OPERATION_COMMAND_BEGIN)return CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_CONFIGURE;
    if(kind==CJGUI_PREPARATION_OPERATION_COMMAND_ITEM || kind==CJGUI_PREPARATION_OPERATION_COMMAND_BATCH)
        return CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_ITEM;
    if(kind==CJGUI_PREPARATION_OPERATION_DRAWABLE)return CJGUI_OWNER_PHASE_NATIVE_FRAME_PRESENT;
    return CJGUI_OWNER_PHASE_NATIVE_PREPARATION_NODE;
}
static BOOL CjguiOwnedPreparationCapacity(NSUInteger index,uint64_t bytes) {
    uint64_t local=atomic_load_explicit(&gCjguiPreparationOwnedSlotBytes[index],memory_order_acquire);
    uint64_t global=atomic_load_explicit(&gCjguiPreparationOwnedBytes,memory_order_acquire);
    return bytes<=kCjguiPreparationOwnedSlotBytes && local<=kCjguiPreparationOwnedSlotBytes-bytes &&
        bytes<=kCjguiPreparationOwnedGlobalBytes && global<=kCjguiPreparationOwnedGlobalBytes-bytes;
}
static BOOL CjguiOwnedPreparationReserve(NSUInteger index,uint64_t bytes) {
    uint64_t value=atomic_load_explicit(&gCjguiPreparationOwnedSlotBytes[index],memory_order_acquire);
    do {
        if(bytes>kCjguiPreparationOwnedSlotBytes || value>kCjguiPreparationOwnedSlotBytes-bytes)return NO;
    }while(!atomic_compare_exchange_weak(&gCjguiPreparationOwnedSlotBytes[index],&value,value+bytes));
    value=atomic_load_explicit(&gCjguiPreparationOwnedBytes,memory_order_acquire);
    do {
        if(bytes>kCjguiPreparationOwnedGlobalBytes || value>kCjguiPreparationOwnedGlobalBytes-bytes) {
            atomic_fetch_sub(&gCjguiPreparationOwnedSlotBytes[index],bytes);return NO;
        }
    }while(!atomic_compare_exchange_weak(&gCjguiPreparationOwnedBytes,&value,value+bytes));
    return YES;
}
enum { CjguiPreparedMenuItemStrings = 4 };
_Static_assert(CJGUI_PREPARATION_COMMAND_BATCH_CAPACITY * CjguiPreparedMenuItemStrings <= CjguiOwnedMixedStringCapacity,
    "owned command strings must fit the admission scratch buffer");

static CjguiInternalRendererStatus CjguiOwnedPreparationSize(
    const CjguiInternalRendererPreparationOperation *r,uint64_t *bytes,
    size_t lengths[CjguiOwnedMixedStringCapacity]) {
    if(!r || r->kind<1 || r->kind>CJGUI_PREPARATION_OPERATION_COMMAND_BATCH || !bytes)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    BOOL node=r->kind==CJGUI_PREPARATION_OPERATION_DECLARE || r->kind==CJGUI_PREPARATION_OPERATION_REUSE ||
        r->kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES;
    uint32_t nodeLimit=r->kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES
        ? CjguiOwnedMixedNodeCapacity : CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY;
    if(node && (!r->count || r->count>nodeLimit || !r->nodes || !r->geometry ||
        r->firstIndex>UINT32_MAX-r->count || r->stringCount!=r->count*9u))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if(r->kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES && r->values32 &&
        (r->values32[0] >> r->count))return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint32_t expectedStrings=r->kind==CJGUI_PREPARATION_OPERATION_IMAGE?2u:
        (r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_ITEM?4u:0u);
    BOOL commands=r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_BATCH;
    if(commands) {
        if(!r->count || r->count>CJGUI_PREPARATION_COMMAND_BATCH_CAPACITY || !r->commandRows ||
            r->stringCount!=r->count*CjguiPreparedMenuItemStrings || r->firstIndex>UINT32_MAX-r->count)
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    } else if(!node && (r->count || r->stringCount!=expectedStrings))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if(r->stringCount && !r->strings)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    size_t rowBytes=commands?sizeof(*r->commandRows):sizeof(*r->nodes)+sizeof(*r->geometry);
    uint64_t total=class_getInstanceSize([CjguiOwnedPreparationOperation class])+
        (uint64_t)r->count*rowBytes+
        (uint64_t)r->stringCount*sizeof(char *);
    for(uint32_t i=0;i<r->stringCount;i++) {
        size_t limit=node && i%9u==8u ? 8192u : 2u*1024u*1024u;
        lengths[i]=r->strings[i]?strnlen(r->strings[i],limit+1u):0;
        if(lengths[i]>limit || total>kCjguiPreparationOwnedSlotBytes-lengths[i]-1u)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        total+=lengths[i]+1u;
    }
    *bytes=total;return CJGUI_INTERNAL_RENDERER_OK;
}
static CjguiOwnedPreparationOperation *CjguiCopyOwnedPreparation(NSUInteger index,
    const CjguiInternalRendererPreparationOperation *r,uint64_t bytes,
    const size_t lengths[CjguiOwnedMixedStringCapacity]) {
    CjguiOwnedPreparationOperation *p;
#ifdef CJGUI_INTERNAL_TESTING
    p=gCjguiOwnedPreparationAllocationFailureTest?nil:[CjguiOwnedPreparationOperation new];
#else
    p=[CjguiOwnedPreparationOperation new];
#endif
    if(!p) {
        atomic_fetch_sub_explicit(&gCjguiPreparationOwnedSlotBytes[index],bytes,memory_order_acq_rel);
        atomic_fetch_sub_explicit(&gCjguiPreparationOwnedBytes,bytes,memory_order_acq_rel);
        cjgui_internal_renderer_owner_notify_work();
        return nil;
    }
    p->reservedBytes=bytes;p->slotIndex=index;
    p->operation.kind=r->kind;p->operation.firstIndex=r->firstIndex;p->operation.count=r->count;
    p->operation.stringCount=r->stringCount;
    if(r->values32)memcpy(p->words,r->values32,sizeof(p->words));
    if(r->signedValues32)memcpy(p->signedWords,r->signedValues32,sizeof(p->signedWords));
    p->operation.values32=p->words;p->operation.signedValues32=p->signedWords;
    if(r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_BATCH) {
        size_t size=(size_t)r->count*sizeof(*r->commandRows);
        void *commands=malloc(size);
        if(!commands)return nil;
        memcpy(commands,r->commandRows,size);
        p->operation.commandRows=commands;
    } else if(r->count) {
        void *nodes=malloc((size_t)r->count*sizeof(*r->nodes));p->operation.nodes=nodes;
        void *geometry=malloc((size_t)r->count*sizeof(*r->geometry));p->operation.geometry=geometry;
        if(!nodes || !geometry)return nil;
        memcpy(nodes,r->nodes,(size_t)r->count*sizeof(*r->nodes));
        memcpy(geometry,r->geometry,(size_t)r->count*sizeof(*r->geometry));
    }
    if(r->stringCount) {
        char **strings=calloc(r->stringCount,sizeof(char *));p->operation.strings=(const char *const *)strings;
        if(!strings)return nil;
        for(uint32_t i=0;i<r->stringCount;i++) {
            strings[i]=malloc(lengths[i]+1u);if(!strings[i])return nil;
            if(lengths[i])memcpy(strings[i],r->strings[i],lengths[i]);strings[i][lengths[i]]=0;
        }
    }
    return p;
}
CjguiInternalRendererStatus cjgui_internal_renderer_preparation_operation_admit(
    uint64_t session,uint64_t preparationId,uint64_t deadlineNs,
    const CjguiInternalRendererPreparationOperation *operation,
    CjguiInternalRendererPreparationOperationResult *out) {
    if(!out)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *out=(CjguiInternalRendererPreparationOperationResult){0};
    if(!session || session>kCjguiSessionCapacity || !preparationId || !deadlineNs || !operation)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if(!gCjguiMainThreadDispatchEnabled)return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    NSUInteger index=session-1;
    uint64_t generation=atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],memory_order_acquire);
    if(!generation)return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    out->generation=generation;
    // No copied bytes, changed deadline or additional wake for an occupied slot.
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *initial=&gCjguiPreparationAdvanceSlots[index];
    BOOL busy=initial->ticket.state!=0 || initial->retirePreparationId==preparationId ||
        initial->retireExecutingId==preparationId;
    uint64_t busyReasons=0;
    if (busy && operation->kind==CJGUI_PREPARATION_OPERATION_DRAWABLE) {
        if (initial->ticket.state) busyReasons|=1u;
        if (initial->retirePreparationId==preparationId) busyReasons|=2u;
        if (initial->retireExecutingId==preparationId) busyReasons|=4u;
    }
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if(busy) {
        if (busyReasons) cjgui_internal_renderer_fallback_trace(session,generation,0,preparationId,
            23,CJGUI_PREPARATION_OPERATION_CAPACITY,0,0,0,0,0,-1,-1,0,0,UINT64_MAX,UINT64_MAX,busyReasons);
        out->state=CJGUI_PREPARATION_OPERATION_CAPACITY;return CJGUI_INTERNAL_RENDERER_OK;
    }
    if(cjgui_internal_renderer_owner_clock_ns()>=deadlineNs) {
        out->state=CJGUI_PREPARATION_OPERATION_COMPLETED;out->stop=CJGUI_PREPARATION_STOP_DEADLINE;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    size_t lengths[CjguiOwnedMixedStringCapacity]={0};uint64_t bytes=0;
    CjguiInternalRendererStatus valid=CjguiOwnedPreparationSize(operation,&bytes,lengths);
    if(valid!=CJGUI_INTERNAL_RENDERER_OK) {
        CjguiTracePreparationPacket(1,session,generation,preparationId,0,operation,valid,0,deadlineNs,0);
#ifdef CJGUI_INTERNAL_TESTING
        if(operation->kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES)
            CjguiRecordMixedTest(index,preparationId,0,operation->count,1,valid,0,deadlineNs,generation,0);
#endif
        return valid;
    }
    if(!CjguiOwnedPreparationReserve(index,bytes)) {
        atomic_store_explicit(&gCjguiPreparationOwnedCapacityNeed[index],bytes,memory_order_release);
        if(operation->kind==CJGUI_PREPARATION_OPERATION_DRAWABLE)
            cjgui_internal_renderer_fallback_trace(session,generation,0,preparationId,23,
                CJGUI_PREPARATION_OPERATION_CAPACITY,0,0,0,0,0,-1,-1,0,0,UINT64_MAX,UINT64_MAX,32u);
        out->state=CJGUI_PREPARATION_OPERATION_CAPACITY;out->requiredBytes=bytes;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    __attribute__((objc_precise_lifetime)) CjguiOwnedPreparationOperation *owned=CjguiCopyOwnedPreparation(index,operation,bytes,lengths);
    if(!owned)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    BOOL submit=NO;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *slot=&gCjguiPreparationAdvanceSlots[index];
    if(generation!=atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],memory_order_acquire)) {
        pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
        if(operation->kind==CJGUI_PREPARATION_OPERATION_DRAWABLE)
            cjgui_internal_renderer_fallback_trace(session,generation,0,preparationId,23,
                CJGUI_PREPARATION_OPERATION_STALE,0,0,0,0,0,-1,-1,0,0,UINT64_MAX,UINT64_MAX,8u);
        out->state=CJGUI_PREPARATION_OPERATION_STALE;return CJGUI_INTERNAL_RENDERER_OK;
    }
    if(slot->ticket.state || slot->retirePreparationId==preparationId || slot->retireExecutingId==preparationId) {
        uint64_t reasons=16u;
        if(slot->ticket.state)reasons|=1u;
        if(slot->retirePreparationId==preparationId)reasons|=2u;
        if(slot->retireExecutingId==preparationId)reasons|=4u;
        pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
        if(operation->kind==CJGUI_PREPARATION_OPERATION_DRAWABLE)
            cjgui_internal_renderer_fallback_trace(session,generation,0,preparationId,23,
                CJGUI_PREPARATION_OPERATION_CAPACITY,0,0,0,0,0,-1,-1,0,0,UINT64_MAX,UINT64_MAX,reasons);
        out->state=CJGUI_PREPARATION_OPERATION_CAPACITY;return CJGUI_INTERNAL_RENDERER_OK;
    }
    if(gCjguiPreparationAdvanceNextNonce==UINT64_MAX) {
        pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    slot->ticket=(CjguiPreparationAdvanceTicket){.state=1,.session=session,.generation=generation,
        .preparationId=preparationId,.nonce=gCjguiPreparationAdvanceNextNonce++,
        .deadlineNs=deadlineNs,.operationKind=operation->kind,
        .traceTurn=CjguiOwnerTraceCurrentTurn()};
    uint32_t phase=CjguiOwnedPreparationPhase(operation->kind);
    slot->ticket.traceDispatch=cjgui_internal_renderer_owner_trace_dispatch_begin(session,
        slot->ticket.traceTurn,preparationId,generation,phase,0);
    gCjguiPreparationOwnedOperations[index]=owned;
    atomic_store_explicit(&gCjguiPreparationOwnedCapacityNeed[index],0,memory_order_release);
    out->state=CJGUI_PREPARATION_OPERATION_PENDING;out->nonce=slot->ticket.nonce;
#ifdef CJGUI_INTERNAL_TESTING
    CjguiRecordPreparationOrderTest(index,generation,preparationId,operation->kind,NO);
#endif
    if(!slot->serviceScheduled){slot->serviceScheduled=YES;submit=YES;}
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    CjguiTracePreparationPacket(2,session,generation,preparationId,out->nonce,operation,0,0,deadlineNs,bytes);
    if(operation->kind==CJGUI_PREPARATION_OPERATION_DRAWABLE)
        CjguiFallbackTicketTrace(session,generation,preparationId,1,0,out->nonce,generation,
            preparationId,operation->kind,CJGUI_PREPARATION_OPERATION_PENDING);
    if(submit)dispatch_async(dispatch_get_main_queue(),^{CjguiServicePreparationAdvance(index);});
    return CJGUI_INTERNAL_RENDERER_OK;
}
CjguiInternalRendererStatus cjgui_internal_renderer_preparation_operation_poll(
    uint64_t session,uint64_t preparationId,uint64_t nonce,uint8_t consume,
    CjguiInternalRendererPreparationOperationResult *out) {
    if(!out || !session || session>kCjguiSessionCapacity || !nonce || consume>1)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *out=(CjguiInternalRendererPreparationOperationResult){.state=CJGUI_PREPARATION_OPERATION_STALE};
    NSUInteger index=session-1;CjguiPreparationAdvanceTicket result={0};
    CjguiPreparationAdvanceTicket staleObserved={0}; BOOL traceStale=NO;
    __attribute__((objc_precise_lifetime)) CjguiOwnedPreparationOperation *released=nil;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *slot=&gCjguiPreparationAdvanceSlots[index];
    uint64_t generation=atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],memory_order_acquire);
    if(slot->ticket.nonce==nonce && slot->ticket.preparationId==preparationId &&
        slot->ticket.generation==generation && slot->ticket.operationKind) {
        result=slot->ticket;
        *out=(CjguiInternalRendererPreparationOperationResult){.state=result.state,.stop=result.stop,
            .status=result.status,.prefix=result.prefix,.nonce=result.nonce,.generation=generation};
        if(consume && result.state==2) {
#ifdef CJGUI_INTERNAL_TESTING
            if(result.status==CJGUI_INTERNAL_RENDERER_OK && result.stop==CJGUI_PREPARATION_STOP_COMPLETE)
                CjguiRecordPreparationOrderTest(index,generation,preparationId,result.operationKind,YES);
#endif
            released=gCjguiPreparationOwnedOperations[index];gCjguiPreparationOwnedOperations[index]=nil;
            memset(&slot->ticket,0,sizeof(slot->ticket));
        }
    } else { staleObserved=slot->ticket; traceStale=YES; }
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if (traceStale) {
        CjguiFallbackTicketTrace(session,generation,preparationId,2,nonce,staleObserved.nonce,
            staleObserved.generation,staleObserved.preparationId,staleObserved.operationKind,staleObserved.state);
    } else if (result.operationKind==CJGUI_PREPARATION_OPERATION_DRAWABLE) {
        CjguiFallbackTicketTrace(session,generation,preparationId,2,nonce,result.nonce,
            result.generation,result.preparationId,result.operationKind,result.state);
    }
    if (traceStale && CjguiFallbackTraceEnabled()) {
        uint64_t mismatch=0;
        if (staleObserved.nonce!=nonce) mismatch|=1u;
        if (staleObserved.preparationId!=preparationId) mismatch|=2u;
        if (staleObserved.generation!=generation) mismatch|=4u;
        if (!staleObserved.operationKind) mismatch|=8u;
        cjgui_internal_renderer_fallback_trace(session,generation,0,preparationId,24,
            CJGUI_PREPARATION_OPERATION_STALE,0,0,0,0,0,-1,-1,
            0,0,UINT64_MAX,UINT64_MAX,mismatch);
    }
    released=nil;
    if(consume && result.state==2)cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
        session,result.traceTurn,preparationId,result.traceDispatch,result.generation,
        CjguiOwnedPreparationPhase(result.operationKind),0);
    return CJGUI_INTERNAL_RENDERER_OK;
}
uint8_t cjgui_internal_renderer_preparation_operation_waiting(uint64_t session) {
    if(!session || session>kCjguiSessionCapacity)return 0;
    NSUInteger index=session-1;pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *slot=&gCjguiPreparationAdvanceSlots[index];
    BOOL pending=slot->ticket.state==1 || slot->retirePreparationId!=0 || slot->retireExecutingId!=0;
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    uint64_t needed=atomic_load_explicit(&gCjguiPreparationOwnedCapacityNeed[index],memory_order_acquire);
    return pending || (needed && !CjguiOwnedPreparationCapacity(index,needed));
}
void cjgui_internal_renderer_preparation_operation_retire(uint64_t session,uint64_t preparationId) {
    if(!session || session>kCjguiSessionCapacity || !preparationId)return;
    CjguiRetirePreparationAdvance(session,preparationId);
    NSUInteger index=session-1;BOOL submit=NO;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *slot=&gCjguiPreparationAdvanceSlots[index];
    // There is one actual private graph; a queued never-started replacement
    // cannot displace the earlier retirement it is still ordered behind.
    if(!slot->retirePreparationId || slot->retirePreparationId==preparationId) {
        slot->retirePreparationId=preparationId;
        slot->retireGeneration=atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],memory_order_acquire);
    }
    atomic_store_explicit(&gCjguiPreparationOwnedCapacityNeed[index],0,memory_order_release);
    if(!slot->serviceScheduled){slot->serviceScheduled=YES;submit=YES;}
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if(submit)dispatch_async(dispatch_get_main_queue(),^{CjguiServicePreparationAdvance(index);});
}
static void CjguiServiceOwnedPreparationRetirement(NSUInteger index) {
    uint64_t preparation=0,generation=0;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *slot=&gCjguiPreparationAdvanceSlots[index];
    preparation=slot->retirePreparationId;generation=slot->retireGeneration;
    slot->retirePreparationId=0;slot->retireGeneration=0;
    if(preparation)slot->retireExecutingId=preparation;
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if(!preparation)return;
    CJGuiInternalSession *ctx=CjguiLookupSession(index+1);
    if(ctx && !ctx.destroyed && ctx.sessionGeneration==generation)
        (void)CjguiCancelComposablePreparationOnMain(index+1,preparation);
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    gCjguiPreparationAdvanceSlots[index].retireExecutingId=0;
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    cjgui_internal_renderer_owner_notify_work();
}
static CjguiInternalRendererStatus CjguiStagePreparedCommandItem(uint64_t session, uint32_t index,
    const char *const *strings, uint64_t section, uint64_t scope, uint64_t token, uint64_t node,
    uint64_t kind, int64_t resource, uint64_t enabled, uint64_t checked, uint64_t presentationOnly,
    uint64_t completionPolicy) {
    if(section>UINT32_MAX || enabled>1 || checked>1 || presentationOnly>1 || kind>UINT32_MAX ||
        completionPolicy>UINT32_MAX) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiInternalRendererStatus status=CjguiSetComposableCommandMenuItemOnMain(session,index,
        strings[0],strings[1],strings[2],strings[3],(uint32_t)section,scope,
        (uint8_t)enabled,(uint8_t)checked,(uint8_t)presentationOnly);
    if(status!=0)return status;
    status=cjgui_internal_renderer_set_composable_command_identity(session,index,token,node,resource,(uint32_t)kind);
    if(status!=0)return status;
    return cjgui_internal_renderer_set_composable_command_completion_policy(session,index,(uint32_t)completionPolicy);
}

static CjguiInternalRendererStatus CjguiStagePreparedCommandBatch(CJGuiInternalSession *ctx,
    const CjguiInternalRendererPreparationOperation *r, uint64_t deadline, uint32_t *prefix, uint32_t *stop) {
    const uint64_t *u=r->values32;
    if(ctx.composableSceneVersion!=u[30] || !u[31] || ctx.stagedComposableCommandMenuVersion!=u[31])
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    for(uint32_t n=0;n<r->count;n++) {
        uint64_t now=cjgui_internal_renderer_owner_clock_ns();
        if(now>=deadline || deadline-now<2000000u){*stop=CJGUI_PREPARATION_STOP_DEADLINE;break;}
        const CjguiInternalRendererPreparedCommandRow *row=r->commandRows+n;
        CjguiInternalRendererStatus status=CjguiStagePreparedCommandItem(ctx.rendererSessionToken,
            r->firstIndex+n,r->strings+n*CjguiPreparedMenuItemStrings,row->menuSection,row->focusScope,
            row->declarationToken,row->targetNodeId,row->targetNodeKind,row->targetResourceId,
            row->enabled,row->checked,row->presentationOnly,row->completionPolicy);
        if(status!=0)return status;
        (*prefix)++;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static BOOL CjguiMixedSourceCheckOnceEnabled(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{
        const char *setting=getenv("CJGUI_MIXED_SOURCE_CHECK_ONCE");
        enabled=!setting || strcmp(setting,"0")!=0;
    });
    return enabled;
}

static void CjguiServiceOwnedPreparation(NSUInteger index,CjguiPreparationAdvanceTicket captured,
    CjguiOwnedPreparationOperation *owned,uint64_t wakeRevision) {
    CjguiInternalRendererStatus status=CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    uint32_t prefix=0,stop=CJGUI_PREPARATION_STOP_COMPLETE;
    BOOL resourceWait=NO;
    uint32_t phase=CjguiOwnedPreparationPhase(captured.operationKind);
    cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,captured.session,
        captured.traceTurn,captured.preparationId,captured.traceDispatch,captured.generation,phase,0);
    CJGuiInternalSession *ctx=CjguiLookupSession(captured.session);
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    BOOL stillCurrent=gCjguiPreparationAdvanceSlots[index].ticket.nonce==captured.nonce;
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if(owned && stillCurrent && ctx && !ctx.destroyed && ctx.sessionGeneration==captured.generation &&
        atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],memory_order_acquire)==captured.generation) {
        uint64_t now=cjgui_internal_renderer_owner_clock_ns();
        const CjguiInternalRendererPreparationOperation *r=&owned->operation;
        const uint64_t *u=owned->words;const int64_t *i=owned->signedWords;
        status=CJGUI_INTERNAL_RENDERER_OK;
        if(now>=captured.deadlineNs || captured.deadlineNs-now<2000000u)stop=CJGUI_PREPARATION_STOP_DEADLINE;
        else if(r->kind==CJGUI_PREPARATION_OPERATION_BEGIN) {
            if(!CjguiDrainComposableRetirement(ctx,captured.deadlineNs))resourceWait=YES;
            else status=CjguiBeginComposablePreparationOnMain(captured.session,captured.preparationId,u[0],u[1],(uint32_t)u[2]);
        } else if(r->kind==CJGUI_PREPARATION_OPERATION_DRAWABLE) {
            // The candidate has already promoted. Keep its original request
            // pending until the actual drawable/resource completion wakes this
            // same mailbox; no synchronous reserve/poll on every owner turn.
            status=CjguiReserveComposableDrawableOnMain(captured.session,captured.preparationId,u[0],&prefix);
            resourceWait=status==CJGUI_INTERNAL_RENDERER_OK && !prefix;
        } else if(r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_BATCH) {
            status=CjguiStagePreparedCommandBatch(ctx,r,captured.deadlineNs,&prefix,&stop);
        } else if(r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_BEGIN || r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_ITEM) {
            if(ctx.composableSceneVersion!=u[16] || !u[17])status=CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            else if(r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_BEGIN) {
                if(u[0]!=u[17] || u[1]>128)status=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                else status=CjguiConfigureComposableCommandMenuOnMain(captured.session,u[0],(uint32_t)u[1]);
            } else if(ctx.stagedComposableCommandMenuVersion!=u[17])
                status=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            else status=CjguiStagePreparedCommandItem(captured.session,r->firstIndex,r->strings,
                u[0],u[1],u[5],u[6],u[7],i[0],u[2],u[3],u[4],u[8]);
        } else if(!ctx.composablePreparation || ctx.composablePreparation.preparationId!=captured.preparationId ||
            ctx.composablePreparation.sessionGeneration!=captured.generation ||
            ctx.composablePreparation.baseSceneVersion!=ctx.composableSceneVersion)status=CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        else if(r->kind==CJGUI_PREPARATION_OPERATION_DECLARE || r->kind==CJGUI_PREPARATION_OPERATION_REUSE ||
            r->kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES) {
            BOOL mixed=r->kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES;
            BOOL checkSourceOnce=mixed && CjguiMixedSourceCheckOnceEnabled();
            BOOL sourceCheckedInMainEntry=NO;
            for(uint32_t n=0;n<r->count;n++) {
                now=cjgui_internal_renderer_owner_clock_ns();
                if(now>=captured.deadlineNs || captured.deadlineNs-now<2000000u){stop=CJGUI_PREPARATION_STOP_DEADLINE;break;}
                uint32_t copied=0;const char *const *strings=r->strings+n*9u;
                if(r->kind==CJGUI_PREPARATION_OPERATION_DECLARE || (mixed && (u[0] & (UINT64_C(1)<<n))))
                    status=CjguiPrepareComposableNodeBatchOnMain(captured.session,captured.preparationId,
                        r->firstIndex+n,1,r->nodes+n,r->geometry+n,strings,captured.deadlineNs,&copied);
                else {
                    status=CjguiReuseComposableNodeBatchWithStopOnMain(captured.session,captured.preparationId,
                        r->firstIndex+n,1,r->nodes+n,r->geometry+n,captured.deadlineNs,&copied,&stop,
                        sourceCheckedInMainEntry);
                    // Both a completed reuse and an actual cache miss have
                    // checked the live source. In this serialized main entry
                    // declaration, fallback and help only write private nodes.
                    if(checkSourceOnce && status==0 && (copied || stop==CJGUI_PREPARATION_STOP_CACHE_MISS))
                        sourceCheckedInMainEntry=YES;
                }
                if(mixed && status==0 && !copied && stop==CJGUI_PREPARATION_STOP_CACHE_MISS) {
                    // A real miss has no side effect. The packet already owns
                    // the full declaration; reuse the SAME absolute allowance.
                    stop=CJGUI_PREPARATION_STOP_COMPLETE;
                    status=CjguiPrepareComposableNodeBatchOnMain(captured.session,captured.preparationId,
                        r->firstIndex+n,1,r->nodes+n,r->geometry+n,strings,captured.deadlineNs,&copied);
                }
                if(status!=0)break;
                if(!copied){if(stop==CJGUI_PREPARATION_STOP_COMPLETE)stop=CJGUI_PREPARATION_STOP_DEADLINE;break;}
                if(strings[8][0])status=CjguiSetComposableSemanticHelpOnMain(captured.session,captured.preparationId,r->firstIndex+n,strings[8]);
                if(status!=0)break;
                prefix++;
#ifdef CJGUI_INTERNAL_TESTING
                if(gCjguiOwnedPreparationNodeCompletedTestHook) {
                    gCjguiOwnedPreparationNodeCompletedTestHook(captured.session,captured.preparationId,prefix,captured.deadlineNs);
                    sourceCheckedInMainEntry=NO;
                }
#endif
            }
        } else if(r->kind==CJGUI_PREPARATION_OPERATION_RESIDENT)
            status=cjgui_internal_renderer_stage_resident_text_source(captured.session,captured.preparationId,
                u[0],u[1],u[2],u[3],u[4],u[5],i[0],(uint32_t)u[6],(uint32_t)u[7],u[8],i[1],(uint32_t)u[9]);
        else if(r->kind==CJGUI_PREPARATION_OPERATION_CARET)
            status=cjgui_internal_renderer_stage_candidate_caret_identity(captured.session,captured.preparationId,
                u[0],(uint8_t)u[1],i[0],i[1],(uint32_t)u[2],u+8,i+8);
        else if(r->kind==CJGUI_PREPARATION_OPERATION_IMAGE)
            status=cjgui_internal_renderer_prepare_composable_image_node_resource(captured.session,captured.preparationId,
                r->firstIndex,r->strings[0],r->strings[1],u[0]);
    }
    if(status!=0)stop=CJGUI_PREPARATION_STOP_FAILED;
    CjguiTracePreparationPacket(3,captured.session,captured.generation,captured.preparationId,
        captured.nonce,&owned->operation,status,prefix,captured.deadlineNs,owned->reservedBytes);
#ifdef CJGUI_INTERNAL_TESTING
    if(owned->operation.kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES)
        CjguiRecordMixedTest(index,captured.preparationId,captured.nonce,owned->operation.count,
            2,status,prefix,captured.deadlineNs,captured.generation,owned->reservedBytes);
#endif
    cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,captured.session,
        captured.traceTurn,captured.preparationId,captured.traceDispatch,captured.generation,phase,0);
    BOOL published=NO,next=NO,stale=NO;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *slot=&gCjguiPreparationAdvanceSlots[index];slot->serviceScheduled=NO;
    if(slot->ticket.state==1 && slot->ticket.nonce==captured.nonce && slot->ticket.generation==captured.generation &&
        atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index],memory_order_acquire)==captured.generation) {
        slot->ticket.status=status;slot->ticket.prefix=prefix;slot->ticket.stop=stop;
        if(resourceWait) {
            if(slot->wakeRevision!=wakeRevision){slot->serviceScheduled=YES;next=YES;}
        }else{slot->ticket.state=2;published=YES;}
    }else{stale=YES;if(slot->ticket.state==1){slot->serviceScheduled=YES;next=YES;}}
    if(slot->retirePreparationId && !slot->serviceScheduled){slot->serviceScheduled=YES;next=YES;}
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if(stale && ctx && !ctx.destroyed && ctx.sessionGeneration==captured.generation &&
        ctx.composablePreparation.preparationId==captured.preparationId)
        (void)CjguiCancelComposablePreparationOnMain(captured.session,captured.preparationId);
    if(published)cjgui_internal_renderer_owner_notify_work();
    if(next)dispatch_async(dispatch_get_main_queue(),^{CjguiServicePreparationAdvance(index);});
}

static void CjguiServicePreparationAdvance(NSUInteger index) {
    CjguiServiceOwnedPreparationRetirement(index);
    CjguiOwnedPreparationOperation *owned=nil;
    CjguiPreparationAdvanceTicket captured = {0};
    uint64_t capturedWakeRevision=0;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *slot = &gCjguiPreparationAdvanceSlots[index];
#ifdef CJGUI_INTERNAL_TESTING
    // The first menu configures the ordinary A binding. Only pause the
    // replacement after an actual A -> B selection capsule has been captured;
    // holding the earlier menu would prevent that capsule from ever existing.
    CJGuiInternalSession *testContext = CjguiLookupSession(index + 1);
    CjguiSelectionTransferCapsule *testSelection = testContext.selectionTransferCapsule;
    if(slot->ticket.state==1 && slot->ticket.operationKind==CJGUI_PREPARATION_OPERATION_COMMAND_BEGIN &&
        atomic_load_explicit(&gCjguiMenuPreparationTestHeld[index],memory_order_acquire) &&
        testSelection.candidateSceneTransfer && testSelection.transferId == testContext.selectionTransferId &&
        gCjguiPreparationOwnedOperations[index] &&
        gCjguiPreparationOwnedOperations[index]->words[0] == testSelection.bSceneVersion) {
        pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
        return;
    }
#endif
    if (slot->ticket.state == 1) {
        captured = slot->ticket;capturedWakeRevision=slot->wakeRevision;
        owned=gCjguiPreparationOwnedOperations[index];
    }
    else slot->serviceScheduled = NO;
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if (!captured.nonce) {
        BOOL repeat=NO;
        pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
        slot=&gCjguiPreparationAdvanceSlots[index];
        if(slot->retirePreparationId && !slot->serviceScheduled){slot->serviceScheduled=YES;repeat=YES;}
        pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
        if(repeat)dispatch_async(dispatch_get_main_queue(),^{CjguiServicePreparationAdvance(index);});
        return;
    }
    if(captured.operationKind) {
        CjguiServiceOwnedPreparation(index,captured,owned,capturedWakeRevision);
        return;
    }

    uint32_t ready = 0;
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,
        captured.session, captured.traceTurn, captured.preparationId, captured.traceDispatch,
        captured.generation, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_ADVANCE, 0);
    CJGuiInternalSession *ctx = CjguiLookupSession(captured.session);
    const char *progressTrace=getenv("CJGUI_PREPARATION_PROGRESS_TRACE");
    BOOL traceProgress=progressTrace && strcmp(progressTrace,"1")==0;
    uint64_t serviceBegin=traceProgress?cjgui_internal_renderer_owner_clock_ns():0;
    NSUInteger nodeBefore=ctx.composablePreparation.nodeCursor;
    NSUInteger phaseBefore=ctx.composablePreparation.phase;
    NSUInteger tileBefore=ctx.composablePreparation.tileCursor;
    if (ctx && !ctx.destroyed && ctx.sessionGeneration == captured.generation &&
        atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire) == captured.generation)
        status = CjguiAdvanceComposablePreparationOnMain(captured.session,
            captured.preparationId, captured.deadlineNs, &ready);
    BOOL advanced=status==CJGUI_INTERNAL_RENDERER_OK && ctx.composablePreparation &&
        ctx.composablePreparation.preparationId==captured.preparationId &&
        (nodeBefore!=ctx.composablePreparation.nodeCursor || phaseBefore!=ctx.composablePreparation.phase ||
         tileBefore!=ctx.composablePreparation.tileCursor);
    if (traceProgress) {
        uint64_t serviceEnd=cjgui_internal_renderer_owner_clock_ns();
        fprintf(stderr,"CJGUI_PREPARATION_ADVANCE_PROGRESS session=%llu generation=%llu preparation=%llu nonce=%llu "
            "dispatch=%llu begin_ns=%llu end_ns=%llu deadline_ns=%llu node_before=%lu node_after=%lu "
            "phase_before=%lu phase_after=%lu tile_before=%lu tile_after=%lu status=%d ready=%u advanced=%u\n",
            (unsigned long long)captured.session,(unsigned long long)captured.generation,
            (unsigned long long)captured.preparationId,(unsigned long long)captured.nonce,
            (unsigned long long)captured.traceDispatch,(unsigned long long)serviceBegin,
            (unsigned long long)serviceEnd,(unsigned long long)captured.deadlineNs,
            (unsigned long)nodeBefore,(unsigned long)ctx.composablePreparation.nodeCursor,
            (unsigned long)phaseBefore,(unsigned long)ctx.composablePreparation.phase,
            (unsigned long)tileBefore,(unsigned long)ctx.composablePreparation.tileCursor,status,ready,advanced);
    }
    cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,
        captured.session, captured.traceTurn, captured.preparationId, captured.traceDispatch,
        captured.generation, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_ADVANCE, 0);

    uint64_t serviceFinished=cjgui_internal_renderer_owner_clock_ns();
    BOOL allowanceSpent=captured.deadlineNs && (serviceFinished>=captured.deadlineNs ||
        captured.deadlineNs-serviceFinished<12000000u);
    BOOL waitingForResource=status==CJGUI_INTERNAL_RENDERER_OK && !ready && !advanced && !allowanceSpent;
    BOOL published = NO, serviceNext = NO;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    slot = &gCjguiPreparationAdvanceSlots[index];
    slot->serviceScheduled = NO;
    if (slot->ticket.state == 1 && slot->ticket.nonce == captured.nonce &&
        slot->ticket.generation == captured.generation &&
        atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire) == captured.generation) {
        slot->ticket.status = status;
        slot->ticket.ready = status == CJGUI_INTERNAL_RENDERER_OK ? ready : 0;
        slot->ticket.advanced = advanced;
        if (waitingForResource) {
            // Keep this exact pending ticket/absolute allowance. The actual
            // worker, pipeline, drawable or capacity completion will wake it.
            if (slot->wakeRevision!=capturedWakeRevision) {
                slot->serviceScheduled=YES;serviceNext=YES;
            }
        } else {
            slot->ticket.state = 2;
            published = YES;
        }
    } else if (slot->ticket.state == 1) {
        slot->serviceScheduled = YES;
        serviceNext = YES;
    }
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if (published) cjgui_internal_renderer_owner_notify_work();
    if (serviceNext) dispatch_async(dispatch_get_main_queue(), ^{ CjguiServicePreparationAdvance(index); });
}

static CjguiInternalRendererStatus CjguiAdvancePreparationFromOwner(uint64_t session,
    uint64_t preparationId, uint64_t deadlineNs, uint32_t *outReady) {
    if (!outReady || !preparationId) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outReady = 0;
    if (!session || session > kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
    uint64_t generation = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire);
    if (!generation) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    BOOL submit = NO, consumed = NO;
    CjguiPreparationAdvanceTicket result = {0};
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    pthread_mutex_lock(&gCjguiPreparationAdvanceLock);
    CjguiPreparationAdvanceSlot *slot = &gCjguiPreparationAdvanceSlots[index];
    if (slot->ticket.state && slot->ticket.generation != generation)
        memset(&slot->ticket, 0, sizeof(slot->ticket));
    if (slot->ticket.state && (slot->ticket.preparationId != preparationId || slot->ticket.operationKind)) {
        status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    } else if (slot->ticket.state == 2) {
        result = slot->ticket;
        memset(&slot->ticket, 0, sizeof(slot->ticket));
        consumed = YES;
    }
    // Taking a completed, productive step must not consume an otherwise
    // empty owner round before queuing the next step. This call owns a new
    // allowance and a new nonce; the completed ticket is consumed once, and
    // a still-pending ticket above is never renewed or resubmitted. Expiry,
    // worker/pipeline waits and failures cannot create an empty-work chain.
    uint64_t now=cjgui_internal_renderer_owner_clock_ns();
    BOOL continueProgress=consumed && result.status==CJGUI_INTERNAL_RENDERER_OK &&
        !result.ready && result.advanced && deadlineNs>now && deadlineNs-now>=12000000u;
    if (!slot->ticket.state && (!consumed || continueProgress) && status==CJGUI_INTERNAL_RENDERER_OK) {
        if (gCjguiPreparationAdvanceNextNonce == UINT64_MAX) status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        else {
            slot->ticket = (CjguiPreparationAdvanceTicket){ .state = 1, .session = session,
                .generation = generation, .preparationId = preparationId,
                .nonce = gCjguiPreparationAdvanceNextNonce++, .deadlineNs = deadlineNs,
                .traceTurn = CjguiOwnerTraceCurrentTurn() };
            slot->ticket.traceDispatch = cjgui_internal_renderer_owner_trace_dispatch_begin(session,
                slot->ticket.traceTurn, preparationId, generation, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_ADVANCE, 0);
            if (!slot->serviceScheduled) { slot->serviceScheduled = YES; submit = YES; }
        }
    }
    pthread_mutex_unlock(&gCjguiPreparationAdvanceLock);
    if (submit) dispatch_async(dispatch_get_main_queue(), ^{ CjguiServicePreparationAdvance(index); });
    if (consumed) {
        // Expiry is returned once, without renewing or resubmitting its nonce.
        // A fresh caller allowance is runnable owner work; do not sleep over
        // that opportunity after consuming an expired no-progress result.
        if (result.status==CJGUI_INTERNAL_RENDERER_OK && !result.ready && !result.advanced &&
            deadlineNs>now && deadlineNs-now>=12000000u)
            cjgui_internal_renderer_owner_notify_work();
        if (atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire) != generation)
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        *outReady = result.ready;
        cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
            session, result.traceTurn, preparationId, result.traceDispatch, generation,
            CJGUI_OWNER_PHASE_NATIVE_PREPARATION_ADVANCE, 0);
        return status==CJGUI_INTERNAL_RENDERER_OK ? result.status : status;
    }
    return status;
}

CjguiInternalRendererStatus cjgui_internal_renderer_advance_composable_preparation(uint64_t session, uint64_t preparationId,
    uint64_t deadlineNs, uint32_t *outReady) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        if (deadlineNs) return CjguiAdvancePreparationFromOwner(session, preparationId, deadlineNs, outReady);
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, preparationId, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_ADVANCE, ^{ status = CjguiAdvanceComposablePreparationOnMain(session, preparationId, deadlineNs, outReady); }); return status;
    }
    return CjguiAdvanceComposablePreparationOnMain(session, preparationId, deadlineNs, outReady);
}
CjguiInternalRendererStatus cjgui_internal_renderer_promote_composable_preparation(uint64_t session, uint64_t preparationId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, preparationId, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_PROMOTE, ^{ status = CjguiPromoteComposablePreparationOnMain(session, preparationId); }); return status;
    }
    return CjguiPromoteComposablePreparationOnMain(session, preparationId);
}
static CjguiInternalRendererStatus CjguiReserveComposableDrawableOnMain(uint64_t session,
    uint64_t preparationId,uint64_t projectionVersion,uint32_t *outReady) {
    if (!outReady || !projectionVersion)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outReady=0;
    CJGuiInternalSession *ctx=CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.closeRequested || !ctx.view || ctx.view.invalidated)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!preparationId) {
        // An ordinary interaction paint has no prepared business candidate.
        // Preflight the existing window resource slot before any staging;
        // it is consumed only by the eventual normal Present, once.
        if (projectionVersion<=ctx.composableSceneVersion) return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,11);
        *outReady=CjguiRequestDrawableLease(ctx,0,projectionVersion)!=nil;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (ctx.stagedComposableSceneVersion!=projectionVersion) return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,1);
    if (!ctx.stagedComposableNodes.count) return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,2);
    if (!ctx.hasStagedWindowBackground) return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,3);
    if (ctx.stagedWindowBackgroundVersion!=projectionVersion) return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,4);

    CjguiPreparedFrameResourceProof *proof=ctx.stagedFrameResourceProof;
    if (proof) {
        if (proof.sessionToken!=ctx.rendererSessionToken) return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,5);
        if (proof.sessionGeneration!=ctx.sessionGeneration) return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,6);
        if (proof.preparationId!=preparationId) return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,7);
        if (proof.sceneVersion!=projectionVersion) return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,8);
        uint32_t proofReason=0;
        if (!CjguiPreparedFrameProofMatchesReason(ctx,proof,ctx.stagedComposableNodes,projectionVersion,&proofReason))
            return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,9u | ((uint64_t)proofReason<<8));
    } else {
        // Synchronous-fallback candidates use the existing private frame
        // resource preparation seam. Bind its actual pipeline objects to the
        // staged candidate before requesting the drawable; never fall back to
        // main-thread nextDrawable during Present.
        CJGuiInternalMetalView *view=ctx.view;
        NSUInteger samples=CjguiComposableSceneNeedsMultisampling(ctx.stagedComposableNodes)?4u:1u;
        uint32_t roles=CjguiPreparedFrameRequiredRoles(ctx.stagedComposableNodes);
        CjguiPreparedFramePipelines *set=nil;uint32_t pipelinesReady=0;
        uint64_t deadline=cjgui_internal_renderer_owner_clock_ns()+UINT64_C(1000000);
        CjguiInternalRendererStatus status=CjguiGetPreparedFramePipelinesOnMain(ctx,samples,
            view.metalLayer.pixelFormat,roles,preparationId,deadline,&set,&pipelinesReady);
        if (status!=CJGUI_INTERNAL_RENDERER_OK) return status;
        if (!pipelinesReady || !set) return CJGUI_INTERNAL_RENDERER_OK;
        proof=[CjguiPreparedFrameResourceProof new];
        proof.view=view;proof.device=set.device;proof.pixelFormat=view.metalLayer.pixelFormat;
        proof.sampleCount=samples;proof.roles=roles;proof.sessionToken=ctx.rendererSessionToken;
        proof.sessionGeneration=ctx.sessionGeneration;proof.preparationId=preparationId;
        proof.sceneVersion=projectionVersion;proof.scene=set.scene;proof.image=set.image;proof.vector=set.vector;
        ctx.stagedFrameResourceProof=proof;
        uint32_t proofReason=0;
        if (!CjguiPreparedFrameProofMatchesReason(ctx,proof,ctx.stagedComposableNodes,projectionVersion,&proofReason)) {
            ctx.stagedFrameResourceProof=nil;
            return CjguiTraceDrawableRefusal(ctx,preparationId,projectionVersion,10u | ((uint64_t)proofReason<<8));
        }
    }
    proof.requiresDrawableLease=YES;
    CjguiDrawableLease *lease=(CjguiDrawableLease *)proof.drawableLease;
    if (!CjguiStagedDrawableLeaseIsCurrent(ctx,proof)) {
        lease=CjguiRequestDrawableLease(ctx,preparationId,projectionVersion);
        proof.drawableLease=lease;
    }
    *outReady=CjguiStagedDrawableLeaseIsCurrent(ctx,proof)?1u:0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}
CjguiInternalRendererStatus cjgui_internal_renderer_reserve_composable_drawable(uint64_t session,
    uint64_t preparationId,uint64_t projectionVersion,uint32_t *outReady) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session,preparationId,CJGUI_OWNER_PHASE_NATIVE_FRAME_PRESENT,^{
            status=CjguiReserveComposableDrawableOnMain(session,preparationId,projectionVersion,outReady);
        });
        return status;
    }
    return CjguiReserveComposableDrawableOnMain(session,preparationId,projectionVersion,outReady);
}
CjguiInternalRendererStatus cjgui_internal_renderer_cancel_composable_preparation(uint64_t session, uint64_t preparationId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, preparationId, CJGUI_OWNER_PHASE_NATIVE_PREPARATION_CANCEL, ^{ status = CjguiCancelComposablePreparationOnMain(session, preparationId); }); return status;
    }
    return CjguiCancelComposablePreparationOnMain(session, preparationId);
}
