#define main CjguiPreparationReuseFixtureMain
#import "composable_preparation_reuse_test.m"
#undef main

static NSArray<id<MTLTexture>> *textures(CJGuiInternalComposableSceneNode *n) {
    return CjguiComposableTextTexturesInNodes(@[n]);
}
static NSArray<NSData *> *pixels(CJGuiInternalComposableSceneNode *n) {
    NSMutableArray *out=[NSMutableArray array];
    for(id<MTLTexture> t in textures(n)) {
        if(t.storageMode==MTLStorageModePrivate) return nil;
        NSUInteger row=t.width*4;
        NSMutableData *data=[NSMutableData dataWithLength:row*t.height];
        [t getBytes:data.mutableBytes bytesPerRow:row fromRegion:MTLRegionMake2D(0,0,t.width,t.height) mipmapLevel:0];
        [out addObject:data];
    }
    return out.count ? out : nil;
}
static BOOL beginText(CJGuiInternalSession *ctx,uint64_t request,uint64_t version,
    CjguiInternalRendererComposableGeometry geometry,NSString *body,BOOL full) {
    uint64_t token=ctx.rendererSessionToken;
    CJGuiInternalComposableSceneNode *a=ctx.composableNodes[0];
    CjguiInternalRendererComposableNode raw=a.node;
    raw.projectionVersion=version;
    if(full) {
        raw.nodeKind=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
        raw.x=24;raw.y=40;raw.width=420;raw.height=28;
        raw.clipX=0;raw.clipY=0;raw.clipWidth=480;raw.clipHeight=320;
        raw.fontSize=14;raw.textRed=.8;raw.textGreen=.8;raw.textBlue=.8;raw.textAlpha=1;
    }
    if(cjgui_internal_renderer_begin_composable_preparation(token,request,ctx.composableSceneVersion,version,1)!=0) return NO;
    if(full) return cjgui_internal_renderer_prepare_composable_node(token,request,0,&raw,&geometry,
        "",body.UTF8String,"row","binding-100","row","","row","")==0;
    uint32_t reused=0;
    return cjgui_internal_renderer_reuse_composable_node_batch(token,request,0,1,&raw,&geometry,0,&reused)==0 && reused==1;
}
static BOOL promoteWithoutCommit(CJGuiInternalSession *ctx, uint64_t request) {
    uint64_t token = ctx.rendererSessionToken;
    CjguiComposablePreparation *preparation = ctx.composablePreparation;
    if (preparation.preparationId != request || !preparation.frameResourceProof ||
        cjgui_internal_renderer_configure_composable_scene(
            token, preparation.projectionVersion, (uint32_t)preparation.nodes.count) != CJGUI_INTERNAL_RENDERER_OK)
        return NO;
    for (NSNumber *key in preparation.runs) {
        if (cjgui_internal_renderer_set_composable_text_runs(
            token, key.longLongValue, preparation.runs[key].UTF8String) != CJGUI_INTERNAL_RENDERER_OK)
            return NO;
    }
    return cjgui_internal_renderer_promote_composable_preparation(token, request) == CJGUI_INTERNAL_RENDERER_OK;
}

static BOOL matchesActualStagedProof(CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node) {
    CjguiPreparedStaticRasterValidation *validation = node.preparedStaticRasterValidation;
    NSString *text = CjguiComposableGpuTextValue(node);
    CGFloat scale = ctx.window.backingScaleFactor;
    NSRect coverage = CjguiComposableTextTextureRectForNodeWithText(node, text);
    uint64_t bytes = 0;
    NSArray *tiles = CjguiPlanComposableTextTiles(
        coverage, CjguiComposableTextNodeLayoutRect(node), scale, &bytes);
    return bytes > 0 && CjguiPreparedStaticRasterMatches(
        ctx, node, validation, scale, text, coverage, tiles, NSApp.effectiveAppearance.name ?: @"");
}

static NSString *const TestText = @"warm glyph fixture 中文 alpha beta   second line";
// Each arm has its own accepted TextKit graph because the native clone intentionally shares it.
static CJGuiInternalSession *makeWarmSession(uint64_t initialScene, uint64_t *token,
    CjguiInternalRendererComposableGeometry *geometry) {
    CJGuiInternalSession *ctx = nil;
    if (!makeSession(&ctx, token)) return nil;
    *geometry = (CjguiInternalRendererComposableGeometry){.nodeId = 100};
    if (beginText(ctx, initialScene, initialScene, *geometry, TestText, YES) &&
        frameWaitReady(*token, initialScene) && framePromote(ctx, *token, initialScene))
        return ctx;
    CjguiReleaseSession(*token);
    return nil;
}

static void testPositiveOnceAndCancellation(void) {
    uint64_t token = 0;
    CjguiInternalRendererComposableGeometry geometry;
    CJGuiInternalSession *ctx = makeWarmSession(100, &token, &geometry);
    CHECK(ctx != nil, "commit_probe_warm_fixture");
    if (!ctx) return;
    CJGuiInternalComposableSceneNode *accepted = ctx.composableNodes.firstObject;
    NSArray *originalTextures = textures(accepted);
    NSArray *originalPixels = pixels(accepted);
    geometry.translateY = -4;
    CHECK(originalPixels.count > 0, "warm_fixture_real_metal_bytes");
    CHECK(beginText(ctx, 101, 101, geometry, TestText, NO) && frameWaitReady(token, 101),
        "cancel_arm_reaches_ready");
    CJGuiInternalComposableSceneNode *cancelled = ctx.composablePreparation.nodes.firstObject;
    CHECK(cancelled.preparedStaticRasterValidation.preparation == 101,
        "cancel_arm_has_genuine_private_eligibility");
    CHECK(cjgui_internal_renderer_cancel_composable_preparation(token, 101) == CJGUI_INTERNAL_RENDERER_OK &&
        cjgui_internal_renderer_promote_composable_preparation(token, 101) != CJGUI_INTERNAL_RENDERER_OK &&
        ctx.composableSceneVersion == 100 && ctx.composableNodes.firstObject == accepted,
        "cancelled_ready_cannot_promote_or_change_accepted_scene");

    geometry.translateY = -8;
    CHECK(beginText(ctx, 102, 102, geometry, TestText, NO) && frameWaitReady(token, 102) &&
        promoteWithoutCommit(ctx, 102), "fresh_real_scene_promotes_after_cancel");
    CJGuiInternalComposableSceneNode *next = ctx.stagedComposableNodes.firstObject;
    CjguiPreparedStaticRasterValidation *fresh = next.preparedStaticRasterValidation;
    CHECK(fresh.preparation == 102 && ctx.stagedFrameResourceProof.preparationId == 102 &&
        matchesActualStagedProof(ctx, next), "fresh_own_proof_eligible_under_real_staged_scene");
    next.preparedStaticRasterValidation = cancelled.preparedStaticRasterValidation;
    CHECK(!matchesActualStagedProof(ctx, next), "cancelled_scene_proof_cannot_authorize_same_node");
    next.preparedStaticRasterValidation = fresh;
    CHECK(CjguiCommitComposableSceneOnMain(token) == CJGUI_INTERNAL_RENDERER_OK &&
        ctx.composableSceneVersion == 102 && ctx.composableNodes.firstObject == next,
        "actual_commit_publishes_fresh_scene");
    CHECK(next.preparedStaticRasterValidation == nil, "actual_commit_consumes_eligibility_once");
    CHECK([textures(next) isEqualToArray:originalTextures] &&
        [pixels(next) isEqualToArray:originalPixels], "actual_commit_retains_same_metal_pixels");
    CHECK(!matchesActualStagedProof(ctx, next), "accepted_node_cannot_repeat_consumed_eligibility");
    CjguiReleaseSession(token);
}

static void testBackingChangeAfterReady(BOOL temporaryAttribute) {
    uint64_t token = 0;
    const uint64_t scene = temporaryAttribute ? 110 : 120;
    CjguiInternalRendererComposableGeometry geometry;
    CJGuiInternalSession *ctx = makeWarmSession(scene, &token, &geometry);
    CHECK(ctx != nil, temporaryAttribute ? "transient_attr_warm_fixture" : "geometry_warm_fixture");
    if (!ctx) return;
    geometry.translateY = -6;
    CHECK(beginText(ctx, scene + 1, scene + 1, geometry, TestText, NO) &&
        frameWaitReady(token, scene + 1) && promoteWithoutCommit(ctx, scene + 1),
        temporaryAttribute ? "real_attr_arm_promotes" : "real_geometry_arm_promotes");
    CJGuiInternalComposableSceneNode *next = ctx.stagedComposableNodes.firstObject;
    CjguiPreparedTextNodeLayout *layout = next.preparedTextLayout;
    CHECK(layout && next.preparedStaticRasterValidation && matchesActualStagedProof(ctx, next),
        temporaryAttribute ? "pre_mutation_attr_arm_eligible" : "pre_mutation_geometry_arm_eligible");
    if (!layout || !next.preparedStaticRasterValidation) {
        CjguiReleaseSession(token);
        return;
    }

    CjguiTextRasterSourceCredential *ready = next.textTextureSourceCredential;
    NSArray *before = textures(next);
    if (temporaryAttribute) {
        [layout.layoutManager addTemporaryAttribute:NSForegroundColorAttributeName
            value:NSColor.systemRedColor forCharacterRange:NSMakeRange(0, 1)];
    } else {
        layout.container.lineFragmentPadding += 3.0;
    }
    CHECK(next.preparedTextLayout == layout && next.textTextureSourceCredential == ready &&
        !matchesActualStagedProof(ctx, next),
        temporaryAttribute ? "same_object_changed_temp_attr_refuses" : "same_object_changed_container_geometry_refuses");
    CHECK(CjguiCommitComposableSceneOnMain(token) == CJGUI_INTERNAL_RENDERER_OK &&
        ctx.composableSceneVersion == scene + 1 && ctx.composableNodes.firstObject == next,
        temporaryAttribute ? "actual_attr_commit_uses_fallback" : "actual_geometry_commit_uses_fallback");
    CHECK(next.preparedStaticRasterValidation == nil && ![textures(next) isEqualToArray:before],
        temporaryAttribute ? "actual_attr_fallback_replaces_stale_pixels" : "actual_geometry_fallback_replaces_stale_pixels");
    CjguiReleaseSession(token);
}

static BOOL beginClippedParagraph(CJGuiInternalSession *ctx, uint64_t request, uint64_t version,
    NSString *body, int64_t clipTop, int64_t clipHeight) {
    uint64_t token = ctx.rendererSessionToken;
    CjguiInternalRendererComposableNode raw = ctx.composableNodes.firstObject.node;
    raw.projectionVersion = version;
    raw.nodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    raw.x = 20; raw.y = 12; raw.width = 420; raw.height = 360;
    raw.clipX = 0; raw.clipY = clipTop; raw.clipWidth = 480; raw.clipHeight = clipHeight;
    raw.fontSize = 14; raw.textRed = .8; raw.textGreen = .8; raw.textBlue = .8; raw.textAlpha = 1;
    CjguiInternalRendererComposableGeometry geometry = { .nodeId = raw.nodeId };
    return cjgui_internal_renderer_begin_composable_preparation(token, request,
            ctx.composableSceneVersion, version, 1) == CJGUI_INTERNAL_RENDERER_OK &&
        cjgui_internal_renderer_prepare_composable_node(token, request, 0, &raw, &geometry,
            "", body.UTF8String, "row", "binding-100", "row", "", "row", "") ==
                CJGUI_INTERNAL_RENDERER_OK;
}

static void testCoveredTileSubset(void) {
    CJGuiInternalSession *ctx = nil;
    uint64_t token = 0;
    CHECK(makeSession(&ctx, &token), "subset_fixture");
    if (!ctx) return;
    NSMutableString *body = [NSMutableString string];
    for (NSUInteger i = 0; i < 23; i++)
        [body appendFormat:@"同一段正文 unchanged paragraph %lu\n", (unsigned long)i];
    CHECK(beginClippedParagraph(ctx, 130, 130, body, 0, 320) && frameWaitReady(token, 130) &&
        framePromote(ctx, token, 130), "subset_warm_two_tile_scene_accepted");
    CJGuiInternalComposableSceneNode *wide = ctx.composableNodes.firstObject;
    NSArray *fullTextures = textures(wide), *fullPixels = pixels(wide);
    CHECK(fullTextures.count == 2 && fullPixels.count == 2, "subset_two_real_metal_tiles");
    if (fullTextures.count != 2) { CjguiReleaseSession(token); return; }
    const uint64_t sealedBefore = atomic_load(&CjguiTestSealedRasterLayoutCreateCount);
    CHECK(beginClippedParagraph(ctx, 131, 131, body, 0, 225) && frameWaitReady(token, 131) &&
        promoteWithoutCommit(ctx, 131), "subset_private_narrower_clip_ready");
    CJGuiInternalComposableSceneNode *narrow = ctx.stagedComposableNodes.firstObject;
    NSArray *selected = textures(narrow);
    CHECK(selected.count == 1 && selected.firstObject == fullTextures.firstObject &&
        narrow.preparedTextLayout == wide.preparedTextLayout &&
        atomic_load(&CjguiTestSealedRasterLayoutCreateCount) == sealedBefore,
        "subset_no_raster_for_identical_covered_local_cell");
    CHECK(pixels(narrow).count == 1 && [pixels(narrow).firstObject isEqual:fullPixels.firstObject] &&
        narrow.textTextureByteCount < wide.textTextureByteCount && textures(wide).count == 2,
        "subset_pixels_retained_and_old_scene_still_owns_both");
    CHECK(!CjguiTextRasterSourceCredentialsEqual(narrow.textTextureSourceCredential,
        wide.textTextureSourceCredential), "subset_credential_tracks_current_clip_and_cells");
    CHECK(CjguiCommitComposableSceneOnMain(token) == CJGUI_INTERNAL_RENDERER_OK &&
        ctx.composableSceneVersion == 131 && ctx.composableNodes.firstObject == narrow &&
        [textures(narrow) isEqualToArray:selected] && narrow.preparedStaticRasterValidation == nil,
        "subset_actual_commit_and_one_time_ready");
    CHECK(beginClippedParagraph(ctx, 132, 132, body, 0, 225), "subset_cold_oracle_begins");
    CJGuiInternalComposableSceneNode *cold = ctx.composablePreparation.nodes.firstObject;
    CjguiReleaseComposableTextResource(cold);
    cold.preparedTextLayout = nil;
    CHECK(frameWaitReady(token, 132) && [pixels(narrow) isEqualToArray:pixels(cold)] &&
        ![textures(cold) isEqualToArray:selected], "subset_matches_independent_cold_raster");
    (void)cjgui_internal_renderer_cancel_composable_preparation(token, 132);
    CHECK(beginClippedParagraph(ctx, 133, 132, body, 0, 320) && frameWaitReady(token, 133) &&
        framePromote(ctx, token, 133), "subset_restore_two_cells");
    NSMutableString *changed = [body mutableCopy];
    [changed replaceCharactersInRange:NSMakeRange(0, 1) withString:@"异"];
    NSArray *oldTwo = textures(ctx.composableNodes.firstObject);
    CHECK(beginClippedParagraph(ctx, 135, 133, body, 285, 35) && frameWaitReady(token, 135),
        "subset_later_cell_prepares_at_original_local_position");
    CJGuiInternalComposableSceneNode *later = ctx.composablePreparation.nodes.firstObject;
    CHECK(textures(later).count == 1 && textures(later).firstObject == oldTwo.lastObject &&
        [pixels(later).firstObject isEqual:fullPixels.lastObject] &&
        NSEqualRects(later.textTextureRect,
            ctx.composableNodes.firstObject.textTileRects.lastObject.rectValue),
        "subset_second_cell_reuses_its_own_pixels_and_position");
    (void)cjgui_internal_renderer_cancel_composable_preparation(token, 135);
    CHECK(beginClippedParagraph(ctx, 134, 133, changed, 0, 225) && frameWaitReady(token, 134),
        "subset_changed_text_prepares_even_while_shrinking");
    CHECK(textures(ctx.composablePreparation.nodes.firstObject).count == 1 &&
        textures(ctx.composablePreparation.nodes.firstObject).firstObject != oldTwo.firstObject &&
        ![pixels(ctx.composablePreparation.nodes.firstObject).firstObject isEqual:fullPixels.firstObject],
        "subset_changed_text_never_reuses_old_cell");
    (void)cjgui_internal_renderer_cancel_composable_preparation(token, 134);
    CjguiReleaseSession(token);
}

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    CJGuiInternalSession *ctx=nil;uint64_t token=0;
    CHECK(makeSession(&ctx,&token),"scroll_raster_real_preparation_fixture");
    if(!ctx)return 1;
    CjguiInternalRendererComposableGeometry g={0};g.nodeId=100;
    NSString *body=@"row000017 alpha beta gamma delta 中🙂 normal continuous editing.";
    CHECK(beginText(ctx,80,2,g,body,YES) && frameWaitReady(token,80) && framePromote(ctx,token,80),
        "initial_static_TEXT_prepared_and_committed_through_real_owner_path");
    CJGuiInternalComposableSceneNode *accepted=ctx.composableNodes[0];
    NSArray *before=textures(accepted);NSArray *beforePixels=pixels(accepted);
    CjguiPreparedTextNodeLayout *layout=accepted.preparedTextLayout;
    uint64_t sealedBefore=atomic_load(&CjguiTestSealedRasterLayoutCreateCount);
    CHECK(before.count>0 && beforePixels.count==before.count && layout,
        "accepted_TEXT_has_actual_raster_and_query_layout");
    g.translateY=-24;
    CHECK(beginText(ctx,81,3,g,body,NO) && frameWaitReady(token,81),
        "scroll_translation_uses_existing_frozen_geometry_packet");
    CJGuiInternalComposableSceneNode *moved=ctx.composablePreparation.nodes[0];
    CHECK([textures(moved) isEqualToArray:before] && moved.preparedTextLayout==layout &&
        atomic_load(&CjguiTestSealedRasterLayoutCreateCount)==sealedBefore,
        "pure_shader_scroll_retains_actual_glyph_textures_and_layout");
    CHECK(CjguiTextRasterSourceCredentialsEqual(moved.textTextureSourceCredential,
        accepted.textTextureSourceCredential)==NO,
        "full_source_credentials_remain_strict_about_changed_geometry");
    CHECK(framePromote(ctx,token,81),"translated_static_TEXT_really_committed");
    // Ancestor clipping is shader state. These two clips both cover the SAME
    // planned local tile; keep strict source credentials and compare the actual
    // texture bytes against the independent cold oracle below.
    CHECK(beginText(ctx,84,4,g,body,NO),"clip_extent_candidate_begins");
    CJGuiInternalComposableSceneNode *clip=ctx.composablePreparation.nodes[0];
    CjguiInternalRendererComposableNode clipped=clip.node;
    clipped.clipWidth-=50; clipped.clipHeight-=8; clip.node=clipped;
    CHECK(frameWaitReady(token,84),"clip_extent_candidate_prepares");
    CHECK([textures(clip) isEqualToArray:before] && clip.preparedTextLayout==layout &&
        atomic_load(&CjguiTestSealedRasterLayoutCreateCount)==sealedBefore,
        "shader_clip_extent_preserves_covered_local_glyph_tiles");
    CHECK(!CjguiTextRasterSourceCredentialsEqual(clip.textTextureSourceCredential,
        ctx.composableNodes[0].textTextureSourceCredential),"clip_extent_full_proof_remains_strict");
    NSArray *clippedPixels=pixels(clip);
    (void)cjgui_internal_renderer_cancel_composable_preparation(token,84);
    CHECK(beginText(ctx,85,4,g,body,NO),"clip_cold_oracle_begins");
    CJGuiInternalComposableSceneNode *clipCold=ctx.composablePreparation.nodes[0];
    clipCold.node=clipped;CjguiReleaseComposableTextResource(clipCold);clipCold.preparedTextLayout=nil;
    CHECK(frameWaitReady(token,85) && [clippedPixels isEqualToArray:pixels(clipCold)],
        "changed_visible_coverage_retained_tile_bytes_equal_cold_oracle");
    (void)cjgui_internal_renderer_cancel_composable_preparation(token,85);
    NSArray *reusePixels=pixels(ctx.composableNodes[0]);
    CHECK(beginText(ctx,82,4,g,body,NO),"cold_oracle_same_final_declaration");
    CJGuiInternalComposableSceneNode *cold=ctx.composablePreparation.nodes[0];
    CjguiReleaseComposableTextResource(cold);cold.preparedTextLayout=nil;
    CHECK(frameWaitReady(token,82),"cold_oracle_prepared_by_real_raster_path");
    CHECK(reusePixels && [reusePixels isEqualToArray:pixels(cold)],
        "translated_retained_glyph_bytes_equal_independent_cold_raster");
    CHECK(![textures(cold) isEqualToArray:textures(ctx.composableNodes[0])],
        "cold_oracle_does_not_consume_the_retained_textures");
    (void)cjgui_internal_renderer_cancel_composable_preparation(token,82);
    CHECK(beginText(ctx,83,4,g,@"row000017 DIFFERENT CONTENT 中🙂",YES) && frameWaitReady(token,83),
        "changed_body_keeps_real_preparation_path");
    CHECK(![textures(ctx.composablePreparation.nodes[0]) isEqualToArray:textures(ctx.composableNodes[0])],
        "same_resource_with_changed_body_never_reuses_old_pixels");
    (void)cjgui_internal_renderer_cancel_composable_preparation(token,83);
    for (unsigned variant=0;variant<6;variant++) {
        uint64_t request=90+variant;
        CHECK(beginText(ctx,request,4,g,body,NO),"raster_dependency_negative_begins");
        CJGuiInternalComposableSceneNode *changed=ctx.composablePreparation.nodes[0];
        CjguiInternalRendererComposableNode raw=changed.node;
        if(variant==0)raw.width-=20;
        if(variant==1)raw.fontSize+=2;
        if(variant==2)raw.letterSpacing+=0.5;
        if(variant==3)raw.lineHeightPoints=20;
        if(variant==4)raw.resourceId+=7;
        if(variant==5)raw.textRed=0.1;
        changed.node=raw;
        CHECK(frameWaitReady(token,request),"changed_width_font_typography_identity_color_prepares");
        CHECK(![textures(changed) isEqualToArray:textures(ctx.composableNodes[0])],
            "changed_raster_dependency_does_not_retain_old_pixels");
        (void)cjgui_internal_renderer_cancel_composable_preparation(token,request);
    }
    CjguiReleaseSession(token);
    testCoveredTileSubset();
    testPositiveOnceAndCancellation();
    testBackingChangeAfterReady(YES);
    testBackingChangeAfterReady(NO);
    fprintf(stderr,"scroll_raster summary failures=%d\n",failures);
    return failures ? 1 : 0;
} }

