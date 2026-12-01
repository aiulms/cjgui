#import "cjgui_macos_effect_resources.h"

#include <pthread.h>
#include <stdatomic.h>

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiDiagnosticMonotonicNanoseconds(void);

static const uint64_t CjguiEffectTargetByteCapacity = 96u * 1024u * 1024u;
static _Atomic(uint64_t) gCjguiEffectTraceGeneration;
static pthread_mutex_t gCjguiEffectObservationLock = PTHREAD_MUTEX_INITIALIZER;
// This observer must leave the Metal submission's strong ownership intact.
static NSHashTable<CJGuiInternalComposableEffectTarget *> *gCjguiObservedEffectTargets;

@interface CJGuiInternalComposableEffectTarget () {
@public
    _Atomic(uint32_t) observationInFlightReferences;
}
@property(nonatomic, assign) uint64_t traceIdentity;
@property(nonatomic, assign) uint64_t traceSession;
@property(nonatomic, assign) uint64_t traceAllocatedBytes;
@end

@implementation CJGuiInternalComposableEffectTarget
- (void)dealloc {
    if (_traceIdentity) fprintf(stderr,
        "CJGUI_EFFECT_LIFETIME event=retired target=%llu session=%llu allocated_bytes=%llu completed=%d mono_ns=%llu\n",
        (unsigned long long)_traceIdentity, (unsigned long long)_traceSession,
        (unsigned long long)_traceAllocatedBytes, self.gpuCompleted,
        (unsigned long long)CjguiDiagnosticMonotonicNanoseconds());
}
@end

@interface CjguiEffectBackdropTargets ()
@property(nonatomic, strong) CJGuiInternalComposableEffectTarget *replay;
@property(nonatomic, strong) CJGuiInternalComposableEffectTarget *ping;
@property(nonatomic, strong) CJGuiInternalComposableEffectTarget *result;
@end

@implementation CjguiEffectBackdropTargets
@end

static uint64_t CjguiEffectSaturatingAdd(uint64_t value, uint64_t increment) {
    return increment > UINT64_MAX - value ? UINT64_MAX : value + increment;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiEffectFitsTargetBudget(uint64_t existingBytes, uint64_t additionalBytes) {
    return existingBytes <= CjguiEffectTargetByteCapacity &&
        additionalBytes <= CjguiEffectTargetByteCapacity - existingBytes;
}

@implementation CjguiEffectResources {
    NSMutableDictionary<NSNumber *, CJGuiInternalComposableEffectTarget *> *_acceptedGroups;
    NSMutableDictionary<NSNumber *, CJGuiInternalComposableEffectTarget *> *_acceptedBackdrops;
    NSHashTable<CJGuiInternalComposableEffectTarget *> *_targetLedger;
    NSMutableDictionary<NSString *, id<MTLRenderPipelineState>> *_compositePipelines;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _acceptedGroups = [NSMutableDictionary dictionary];
        _acceptedBackdrops = [NSMutableDictionary dictionary];
        _targetLedger = [NSHashTable weakObjectsHashTable];
        _compositePipelines = [NSMutableDictionary dictionary];
    }
    return self;
}

- (CJGuiInternalComposableEffectTarget *)cachedGroup:(uint64_t)node {
    return _acceptedGroups[@(node)];
}

- (CJGuiInternalComposableEffectTarget *)cachedBackdrop:(uint64_t)node {
    return _acceptedBackdrops[@(node)];
}

- (void)publishGroups:(NSMutableDictionary<NSNumber *, CJGuiInternalComposableEffectTarget *> *)groups
            backdrops:(NSMutableDictionary<NSNumber *, CJGuiInternalComposableEffectTarget *> *)backdrops {
    _acceptedGroups = groups;
    _acceptedBackdrops = backdrops;
    (void)[self liveBytes];
}

- (void)clearAcceptedTargets {
    [_acceptedGroups removeAllObjects];
    [_acceptedBackdrops removeAllObjects];
}

- (void)invalidateCompositePipelines {
    _compositePipelines = nil;
}

- (uint64_t)liveBytes {
    uint64_t bytes = 0;
    // allObjects would hold retired targets alive in the run-loop pool.
    for (CJGuiInternalComposableEffectTarget *target in _targetLedger) {
        if (target.byteCount > UINT64_MAX - bytes) return UINT64_MAX;
        bytes += target.byteCount;
    }
#ifdef CJGUI_INTERNAL_TESTING
    if (bytes > _targetPeakBytes) _targetPeakBytes = bytes;
#endif
    return bytes;
}

- (uint64_t)cachedBytes {
    NSMutableSet<CJGuiInternalComposableEffectTarget *> *cached = [NSMutableSet set];
    for (CJGuiInternalComposableEffectTarget *target in _acceptedGroups.allValues) [cached addObject:target];
    for (CJGuiInternalComposableEffectTarget *target in _acceptedBackdrops.allValues) [cached addObject:target];
    uint64_t bytes = 0;
    for (CJGuiInternalComposableEffectTarget *target in cached) bytes += target.byteCount;
    return bytes;
}

- (CJGuiInternalComposableEffectTarget *)newGroupTargetOnDevice:(id<MTLDevice>)device
    plan:(CjguiEffectGroupTargetPlan)plan signature:(NSString *)signature {
    uint32_t width = (uint32_t)plan.pixelRect.size.width;
    uint32_t height = (uint32_t)plan.pixelRect.size.height;
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
        width:width height:height mipmapped:NO];
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> resolved = [device newTextureWithDescriptor:descriptor];
    if (!resolved) return nil;
    id<MTLTexture> multisample = nil;
    if (plan.multisampled) {
        descriptor.textureType = MTLTextureType2DMultisample;
        descriptor.sampleCount = 4;
        descriptor.usage = MTLTextureUsageRenderTarget;
        multisample = [device newTextureWithDescriptor:descriptor];
        if (!multisample) return nil;
    }
    CJGuiInternalComposableEffectTarget *target = [[CJGuiInternalComposableEffectTarget alloc] init];
    target.resolvedTexture = resolved;
    target.multisampleTexture = multisample;
    target.contentSignature = signature;
    target.localForeground = plan.localForeground;
    target.localPhaseX = plan.localPhaseX;
    target.localPhaseY = plan.localPhaseY;
    target.pixelX = (uint32_t)plan.pixelRect.origin.x;
    target.pixelY = (uint32_t)plan.pixelRect.origin.y;
    target.pixelWidth = width;
    target.pixelHeight = height;
    target.byteCount = (uint64_t)width * height * (plan.multisampled ? 20u : 4u);
    if (getenv("CJGUI_EFFECT_LOCAL_TRACE")) {
        target.traceIdentity = atomic_fetch_add(&gCjguiEffectTraceGeneration, 1) + 1;
        target.traceSession = plan.session;
        target.traceAllocatedBytes = resolved.allocatedSize + multisample.allocatedSize;
        fprintf(stderr, "CJGUI_EFFECT_LIFETIME event=allocated target=%llu session=%llu node=%llu logical_bytes=%llu allocated_bytes=%llu mono_ns=%llu\n",
            (unsigned long long)target.traceIdentity, (unsigned long long)plan.session,
            (unsigned long long)plan.node, (unsigned long long)target.byteCount,
            (unsigned long long)target.traceAllocatedBytes, (unsigned long long)CjguiDiagnosticMonotonicNanoseconds());
    }
    target.needsRedraw = YES;
    [_targetLedger addObject:target];
#ifdef CJGUI_INTERNAL_TESTING
    _targetAllocations++;
#endif
    return target;
}

- (CjguiEffectBackdropTargets *)newBackdropTargetsOnDevice:(id<MTLDevice>)device
    plan:(CjguiEffectBackdropTargetPlan)plan signature:(NSString *)signature {
    NSUInteger width = (NSUInteger)plan.drawableSize.width, height = (NSUInteger)plan.drawableSize.height;
    uint32_t qw = (uint32_t)plan.pixelRect.size.width, qh = (uint32_t)plan.pixelRect.size.height;
    uint32_t sh = (uint32_t)plan.sampleRect.size.height;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
        width:width height:height mipmapped:NO];
    desc.storageMode = MTLStorageModePrivate;
    desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> replay = [device newTextureWithDescriptor:desc];
    id<MTLTexture> replayMSAA = nil;
    if (replay && plan.multisampled) {
        desc.textureType = MTLTextureType2DMultisample;
        desc.sampleCount = 4;
        desc.usage = MTLTextureUsageRenderTarget;
        replayMSAA = [device newTextureWithDescriptor:desc];
    }
    desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float
        width:qw height:sh mipmapped:NO];
    desc.storageMode = MTLStorageModePrivate;
    desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> ping = [device newTextureWithDescriptor:desc];
    desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
        width:qw height:qh mipmapped:NO];
    desc.storageMode = MTLStorageModePrivate;
    desc.usage = MTLTextureUsageShaderWrite | MTLTextureUsageShaderRead;
    id<MTLTexture> blurred = [device newTextureWithDescriptor:desc];
    if (!replay || (plan.multisampled && !replayMSAA) || !ping || !blurred) return nil;

    CJGuiInternalComposableEffectTarget *replayOwner = [[CJGuiInternalComposableEffectTarget alloc] init];
    replayOwner.resolvedTexture = replay;
    replayOwner.multisampleTexture = replayMSAA;
    replayOwner.byteCount = (uint64_t)width * height * (plan.multisampled ? 20u : 4u);
    CJGuiInternalComposableEffectTarget *pingOwner = [[CJGuiInternalComposableEffectTarget alloc] init];
    pingOwner.resolvedTexture = ping;
    pingOwner.byteCount = (uint64_t)qw * sh * 8u;
    CJGuiInternalComposableEffectTarget *result = [[CJGuiInternalComposableEffectTarget alloc] init];
    result.resolvedTexture = blurred;
    result.byteCount = (uint64_t)qw * qh * 4u;
    result.pixelX = (uint32_t)plan.pixelRect.origin.x;
    result.pixelY = (uint32_t)plan.pixelRect.origin.y;
    result.pixelWidth = qw;
    result.pixelHeight = qh;
    result.samplePixelX = (uint32_t)plan.sampleRect.origin.x;
    result.samplePixelY = (uint32_t)plan.sampleRect.origin.y;
    result.samplePixelWidth = (uint32_t)plan.sampleRect.size.width;
    result.samplePixelHeight = sh;
    result.contentSignature = signature;
    result.needsRedraw = YES;
    [_targetLedger addObject:replayOwner];
    [_targetLedger addObject:pingOwner];
    [_targetLedger addObject:result];

    CjguiEffectBackdropTargets *targets = [[CjguiEffectBackdropTargets alloc] init];
    targets.replay = replayOwner;
    targets.ping = pingOwner;
    targets.result = result;
    return targets;
}

#ifdef CJGUI_INTERNAL_TESTING
- (void)recordTargetReuse {
    _targetReuses++;
}
#endif

- (void)recordObservedPasses:(NSUInteger)passes {
    _observationCommittedPasses = CjguiEffectSaturatingAdd(_observationCommittedPasses, passes);
}

- (uint64_t)observedInFlightBytes {
    uint64_t bytes = 0;
    pthread_mutex_lock(&gCjguiEffectObservationLock);
    for (CJGuiInternalComposableEffectTarget *target in _targetLedger) {
        if (atomic_load_explicit(&target->observationInFlightReferences, memory_order_acquire) != 0)
            bytes = CjguiEffectSaturatingAdd(bytes, target.byteCount);
    }
    pthread_mutex_unlock(&gCjguiEffectObservationLock);
    return bytes;
}

- (id<MTLRenderPipelineState>)compositePipelineOnDevice:(id<MTLDevice>)device
    samples:(NSUInteger)samples phase:(uint32_t)phase didBuild:(BOOL *)didBuild {
    if (didBuild) *didBuild = NO;
    NSString *key = [NSString stringWithFormat:@"%lu-%u", (unsigned long)samples, phase];
    id<MTLRenderPipelineState> pipeline = _compositePipelines[key];
    if (pipeline) return pipeline;
    NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\n"
        "struct V { float2 position; float2 scenePoint; float2 uv; };\n"
        "struct U { float4 maskRect; float4 endpoints; float4 positions; float4 alphas; float opacity; uint maskPresent; uint stopCount; uint reserved; float4 foregroundPixels; float4 backdropPixels; float4 scaleAndBackdrop; float4 clips[4]; float4 clipRadii; float4 clipCount; };\n"
        "struct O { float4 position [[position]]; float2 point; float2 uv; };\n"
        "vertex O effect_vertex(uint i [[vertex_id]], const device V *v [[buffer(0)]]) { O o; o.position=float4(v[i].position,0,1); o.point=v[i].scenePoint; o.uv=v[i].uv; return o; }\n"
        "float roundedDistance(float2 point, float2 origin, float2 size, float radius) { float r=min(max(radius,0.0),min(size.x,size.y)*0.5); float2 q=abs((point-origin)-size*0.5)-(size*0.5-r); return length(max(q,float2(0.0)))+min(max(q.x,q.y),0.0)-r; }\n"
        "fragment float4 effect_fragment(O in [[stage_in]], constant U &u [[buffer(1)]], texture2d<float> image [[texture(0)]], texture2d<float> backdrop [[texture(1)]]) { constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::nearest); float4 c; if(u.scaleAndBackdrop.z>0.5) { float2 px=in.point*u.scaleAndBackdrop.xy; float4 f=float4(0); if(px.x>=u.foregroundPixels.x&&px.y>=u.foregroundPixels.y&&px.x<u.foregroundPixels.x+u.foregroundPixels.z&&px.y<u.foregroundPixels.y+u.foregroundPixels.w) f=image.sample(s,(px-u.foregroundPixels.xy)/u.foregroundPixels.zw); float4 b=float4(0); if(in.point.x>=u.maskRect.x&&in.point.y>=u.maskRect.y&&in.point.x<u.maskRect.x+u.maskRect.z&&in.point.y<u.maskRect.y+u.maskRect.w&&px.x>=u.backdropPixels.x&&px.y>=u.backdropPixels.y&&px.x<u.backdropPixels.x+u.backdropPixels.z&&px.y<u.backdropPixels.y+u.backdropPixels.w) { bool inside=true; for(uint j=0;j<uint(u.clipCount.x);j++) { if(roundedDistance(in.point,u.clips[j].xy,u.clips[j].zw,u.clipRadii[j])>0.0) { inside=false; break; } } if(inside) b=backdrop.sample(s,(px-u.backdropPixels.xy)/u.backdropPixels.zw); } c=f+(1.0-f.a)*b; } else c=image.sample(s,in.uv); float q=u.opacity; if(u.maskPresent!=0u) { float2 p=in.point; float4 r=u.maskRect; if(p.x<r.x||p.y<r.y||p.x>=r.x+r.z||p.y>=r.y+r.w) q=0.0; else { float2 local=(p-r.xy)/max(r.zw,float2(1e-6)); float2 axis=u.endpoints.zw-u.endpoints.xy; float t=clamp(dot(local-u.endpoints.xy,axis)/dot(axis,axis),0.0,1.0); float a=u.alphas[0]; for(uint i=1u;i<u.stopCount;i++) { if(t<u.positions[i]) { float d=u.positions[i]-u.positions[i-1u]; if(d>0.0) a=mix(u.alphas[i-1u],u.alphas[i],clamp((t-u.positions[i-1u])/d,0.0,1.0)); break; } a=u.alphas[i]; } q*=a; } } return c*q; }\n";
    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:source options:nil error:&error];
    if (!library) { NSLog(@"cjgui: effect metal library failed %@", error); return nil; }
    MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
    descriptor.vertexFunction = [library newFunctionWithName:@"effect_vertex"];
    descriptor.fragmentFunction = [library newFunctionWithName:@"effect_fragment"];
    descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    descriptor.sampleCount = samples;
    descriptor.colorAttachments[0].blendingEnabled = YES;
    descriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
    descriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
    if (phase == 0) {
        descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    } else if (phase == 1) {
        descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorDestinationColor;
        descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorZero;
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
    } else {
        descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorOneMinusDestinationAlpha;
        descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    }
    pipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];
    if (!pipeline) { NSLog(@"cjgui: effect pipeline failed %@", error); return nil; }
    _compositePipelines[key] = pipeline;
    if (didBuild) *didBuild = YES;
    return pipeline;
}

- (BOOL)prepareBackdropPipelinesOnDevice:(id<MTLDevice>)device {
    if (_horizontalPipeline && _verticalPipeline) return YES;
    NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\n"
        "kernel void backdrop_horizontal(texture2d<float,access::read> src [[texture(0)]], texture2d<float,access::write> dst [[texture(1)]], constant uint *p [[buffer(0)]], constant float *w [[buffer(1)]], uint2 id [[thread_position_in_grid]]) { if(id.x>=p[2]||id.y>=p[5]) return; int x=int(p[0]+id.x), y=int(p[4]+id.y); float4 c=float4(0); for(int k=-int(p[8]);k<=int(p[8]);k++) c+=src.read(uint2(uint(clamp(x+k,0,int(p[6])-1)),uint(y)))*w[k+int(p[8])]; dst.write(c,id); }\n"
        "kernel void backdrop_vertical(texture2d<float,access::read> src [[texture(0)]], texture2d<float,access::write> dst [[texture(1)]], constant uint *p [[buffer(0)]], constant float *w [[buffer(1)]], uint2 id [[thread_position_in_grid]]) { if(id.x>=p[2]||id.y>=p[3]) return; int y=int(p[1]+id.y); float4 c=float4(0); for(int k=-int(p[8]);k<=int(p[8]);k++) { int sourceY=clamp(y+k,0,int(p[7])-1)-int(p[4]); c+=src.read(uint2(id.x,uint(sourceY)))*w[k+int(p[8])]; } dst.write(c,id); }\n";
    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:source options:nil error:&error];
    if (!library) { NSLog(@"cjgui: backdrop metal library failed %@", error); return NO; }
    id<MTLFunction> horizontal = [library newFunctionWithName:@"backdrop_horizontal"];
    id<MTLFunction> vertical = [library newFunctionWithName:@"backdrop_vertical"];
    if (!horizontal || !vertical) return NO;
    _horizontalPipeline = [device newComputePipelineStateWithFunction:horizontal error:&error];
    _verticalPipeline = [device newComputePipelineStateWithFunction:vertical error:&error];
    if (!_horizontalPipeline || !_verticalPipeline) {
        NSLog(@"cjgui: backdrop compute pipeline failed %@", error);
        return NO;
    }
    return YES;
}

@end

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiEffectEnableObservation(void) {
    pthread_mutex_lock(&gCjguiEffectObservationLock);
    if (!gCjguiObservedEffectTargets) gCjguiObservedEffectTargets = [NSHashTable weakObjectsHashTable];
    BOOL enabled = gCjguiObservedEffectTargets != nil;
    pthread_mutex_unlock(&gCjguiEffectObservationLock);
    return enabled;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiEffectReadApplicationObservation(uint64_t *targetCount, uint64_t *targetBytes) {
    pthread_mutex_lock(&gCjguiEffectObservationLock);
    for (CJGuiInternalComposableEffectTarget *target in gCjguiObservedEffectTargets) {
        if (atomic_load_explicit(&target->observationInFlightReferences, memory_order_acquire) == 0) continue;
        *targetCount = CjguiEffectSaturatingAdd(*targetCount, 1);
        *targetBytes = CjguiEffectSaturatingAdd(*targetBytes, target.byteCount);
    }
    pthread_mutex_unlock(&gCjguiEffectObservationLock);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiEffectRecordFrameSubmitting(
    NSArray<CJGuiInternalComposableEffectTarget *> *targets, BOOL observe,
    uint64_t session, uint64_t generation, uint64_t frame) {
    for (CJGuiInternalComposableEffectTarget *target in targets) {
        if (target.traceIdentity) fprintf(stderr,
            "CJGUI_EFFECT_LIFETIME event=reference_submitting target=%llu session=%llu generation=%llu frame=%llu mono_ns=%llu\n",
            (unsigned long long)target.traceIdentity, (unsigned long long)session,
            (unsigned long long)generation, (unsigned long long)frame,
            (unsigned long long)CjguiDiagnosticMonotonicNanoseconds());
    }
    if (!observe) return;
    pthread_mutex_lock(&gCjguiEffectObservationLock);
    for (CJGuiInternalComposableEffectTarget *target in targets) {
        [gCjguiObservedEffectTargets addObject:target];
        atomic_fetch_add_explicit(&target->observationInFlightReferences, 1, memory_order_acq_rel);
    }
    pthread_mutex_unlock(&gCjguiEffectObservationLock);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiEffectRecordFrameFinished(
    NSArray<CJGuiInternalComposableEffectTarget *> *targets,
    NSArray<CJGuiInternalComposableEffectTarget *> *writtenTargets, BOOL observe,
    MTLCommandBufferStatus status, uint64_t session, uint64_t generation, uint64_t frame) {
    if (observe) {
        pthread_mutex_lock(&gCjguiEffectObservationLock);
        for (CJGuiInternalComposableEffectTarget *target in targets)
            atomic_fetch_sub_explicit(&target->observationInFlightReferences, 1, memory_order_acq_rel);
        pthread_mutex_unlock(&gCjguiEffectObservationLock);
    }
    if (status == MTLCommandBufferStatusCompleted) {
        for (CJGuiInternalComposableEffectTarget *target in writtenTargets) target.gpuCompleted = YES;
    }
    for (CJGuiInternalComposableEffectTarget *target in targets) {
        if (target.traceIdentity) fprintf(stderr,
            "CJGUI_EFFECT_LIFETIME event=reference_finished target=%llu session=%llu generation=%llu frame=%llu status=%ld mono_ns=%llu\n",
            (unsigned long long)target.traceIdentity, (unsigned long long)session,
            (unsigned long long)generation, (unsigned long long)frame,
            (long)status, (unsigned long long)CjguiDiagnosticMonotonicNanoseconds());
    }
}
