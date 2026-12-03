// Host adoption of the cache results and frame/drawable credentials.

@interface CjguiPreparedFrameResourceProof : NSObject
@property(nonatomic, weak) CJGuiInternalMetalView *view;
@property(nonatomic, strong) id<MTLDevice> device;
@property(nonatomic, assign) MTLPixelFormat pixelFormat;
@property(nonatomic, assign) NSUInteger sampleCount;
@property(nonatomic, assign) uint32_t roles;
@property(nonatomic, assign) uint64_t sessionToken;
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) uint64_t preparationId;
@property(nonatomic, assign) uint64_t sceneVersion;
@property(nonatomic, weak) CjguiPointerPresentationEpisode *pointerPresentationCommit;
@property(nonatomic, assign) uint64_t pointerPresentationBaseScene;
@property(nonatomic, strong) id<MTLRenderPipelineState> scene;
@property(nonatomic, strong) id<MTLRenderPipelineState> image;
@property(nonatomic, strong) id<MTLRenderPipelineState> vector;
@property(nonatomic, strong) id drawableLease;
@property(nonatomic, assign) BOOL requiresDrawableLease;
@end
@implementation CjguiPreparedFrameResourceProof
@end

static BOOL CjguiPreparedFrameProofMatches(CJGuiInternalSession *ctx,
    CjguiPreparedFrameResourceProof *proof, NSArray<CJGuiInternalComposableSceneNode *> *nodes,
    uint64_t sceneVersion);
static BOOL CjguiPreparedFrameProofInstalled(CJGuiInternalMetalView *view);
static CjguiPresentInputDisposition CjguiPresentInputDispositionForProjectionOnMain(
    CJGuiInternalSession *ctx, CjguiSelectionTransferCapsule *candidate,
    CjguiPreparedFrameResourceProof *proof);

static CjguiInternalRendererStatus CjguiGetPreparedFramePipelinesOnMain(CJGuiInternalSession *ctx,
    NSUInteger samples, MTLPixelFormat format, uint32_t roles, uint64_t request, uint64_t deadlineNs,
    CjguiPreparedFramePipelines **outSet, uint32_t *outReady) {
    *outReady = 0; *outSet = nil;
    CJGuiInternalMetalView *view = ctx.view;
    if (!view || view.invalidated || !view.device || view.metalLayer.device != view.device)
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    // The original renderer's shader/pass format is BGRA8. A changed layer
    // cannot qualify with old pipelines or silently fall through to compilation.
    if (format != MTLPixelFormatBGRA8Unorm || view.metalLayer.pixelFormat != format ||
        (samples != 1 && samples != 4)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    return CjguiPrepareFramePipelines(view.device, samples, format, roles,
        ctx.rendererSessionToken, ctx.sessionGeneration, request, deadlineNs,
        ^id<MTLRenderPipelineState>(uint32_t role) {
            if (role == CjguiFramePipelineScene)
                return samples == 4 ? view.composableMultisamplePipeline : view.composablePipeline;
            if (role == CjguiFramePipelineImage)
                return samples == 4 ? view.composableMultisampleImagePipeline : view.composableImagePipeline;
            return samples == 4 ? view.composableMultisampleVectorPipeline : view.composableVectorPipeline;
        }, outSet, outReady);
}

CjguiInternalRendererStatus cjgui_internal_renderer_prepare_frame_resources(uint64_t session,
    uint64_t request, uint64_t deadlineNs, uint32_t *outReady) {
    if (!outReady) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outReady = 0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
#ifdef CJGUI_INTERNAL_TESTING
        if (ctx.testLegacyFrameResourceCheckCount < UINT64_MAX) ctx.testLegacyFrameResourceCheckCount++;
#endif
        CjguiPreparedFramePipelines *set = nil;
        NSUInteger samples = ctx.view.composableUsesMultisampling ? 4 : 1;
        CjguiInternalRendererStatus status = CjguiGetPreparedFramePipelinesOnMain(ctx, samples,
            ctx.view.metalLayer.pixelFormat, CjguiFramePipelineScene | CjguiFramePipelineImage,
            request, deadlineNs, &set, outReady);
        if (status == CJGUI_INTERNAL_RENDERER_OK && *outReady) {
            if (samples == 4) { ctx.view.composableMultisamplePipeline = set.scene; ctx.view.composableMultisampleImagePipeline = set.image; }
            else { ctx.view.composablePipeline = set.scene; ctx.view.composableImagePipeline = set.image; }
        }
        return status;
    });
}

#ifdef CJGUI_INTERNAL_TESTING
CjguiInternalRendererStatus cjgui_internal_renderer_test_frame_resource_check_count(uint64_t session, uint64_t *outCount) {
    if (!outCount) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCount = 0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        *outCount = ctx.testLegacyFrameResourceCheckCount;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
#endif

static BOOL CjguiEnsureComposableImagePipeline(CJGuiInternalMetalView *metalView) {
    BOOL usesMultisampling = metalView.composableUsesMultisampling;
    id<MTLRenderPipelineState> existing = usesMultisampling
        ? metalView.composableMultisampleImagePipeline : metalView.composableImagePipeline;
    if (existing) return YES;
    NSError *error = nil;
    NSString *source = CjguiComposableImageShaderSource();
    id<MTLLibrary> library = [metalView.device newLibraryWithSource:source options:nil error:&error];
    if (!library) { NSLog(@"cjgui: composable image metal library failed %@", error); return NO; }
    MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
    descriptor.vertexFunction = [library newFunctionWithName:@"cjgui_image_vertex"];
    descriptor.fragmentFunction = [library newFunctionWithName:@"cjgui_image_fragment"];
    descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    descriptor.sampleCount = usesMultisampling ? 4 : 1;
    descriptor.colorAttachments[0].blendingEnabled = YES;
    descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    id<MTLRenderPipelineState> pipeline = [metalView.device newRenderPipelineStateWithDescriptor:descriptor error:&error];
    if (!pipeline) { NSLog(@"cjgui: composable image pipeline failed %@", error); return NO; }
    if (usesMultisampling) metalView.composableMultisampleImagePipeline = pipeline;
    else metalView.composableImagePipeline = pipeline;
#ifdef CJGUI_INTERNAL_TESTING
    if (metalView.testComposablePipelineBuildCount < UINT64_MAX) metalView.testComposablePipelineBuildCount += 1;
#endif
    return YES;
}

static BOOL CjguiEnsureComposableVectorPipeline(CJGuiInternalMetalView *metalView) {
    if (!metalView || !metalView.device) return NO;
    BOOL usesMultisampling = metalView.composableUsesMultisampling;
    id<MTLRenderPipelineState> existing = usesMultisampling
        ? metalView.composableMultisampleVectorPipeline : metalView.composableVectorPipeline;
    if (existing) return YES;
    NSError *error = nil;
    NSString *source = CjguiComposableVectorShaderSource();
    id<MTLLibrary> library = [metalView.device newLibraryWithSource:source options:nil error:&error];
    if (!library) { NSLog(@"cjgui: composable vector metal library failed %@", error); return NO; }
    MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
    descriptor.vertexFunction = [library newFunctionWithName:@"cjgui_vector_vertex"];
    descriptor.fragmentFunction = [library newFunctionWithName:@"cjgui_vector_fragment"];
    descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    descriptor.sampleCount = usesMultisampling ? 4 : 1;
    descriptor.colorAttachments[0].blendingEnabled = YES;
    descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    id<MTLRenderPipelineState> pipeline = [metalView.device newRenderPipelineStateWithDescriptor:descriptor error:&error];
    if (!pipeline) { NSLog(@"cjgui: composable vector metal pipeline failed %@", error); return NO; }
    if (usesMultisampling) metalView.composableMultisampleVectorPipeline = pipeline;
    else metalView.composableVectorPipeline = pipeline;
#ifdef CJGUI_INTERNAL_TESTING
    if (metalView.testComposablePipelineBuildCount < UINT64_MAX) metalView.testComposablePipelineBuildCount += 1;
#endif
    return YES;
}
