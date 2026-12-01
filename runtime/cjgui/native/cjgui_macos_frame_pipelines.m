#import "cjgui_macos_frame_pipelines.h"
#import "cjgui_macos_owner_trace.h"

CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableSceneShaderSource(void) {
        NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\n"
            "struct Vertex { float2 position; float2 scenePoint; float2 localPoint; float2 size; float4 clips[4]; float4 clipRadii; float4 clipCount; float cornerRadius; float borderWidth; float isVectorShape; float vectorPadding; float4 fill; float4 border; float passKind; float shadowBlurRadius; float gradientPresent; float gradientStopCount; float2 gradientStart; float2 gradientEnd; float4 shadowColor; float4 gradientStop0; float4 gradientStop1; float4 gradientStop2; float4 gradientStop3; float4 gradientStopAlphas; };\n"
            "struct Out { float4 position [[position]]; float2 scenePoint; float2 localPoint; float2 size; float4 clip0; float4 clip1; float4 clip2; float4 clip3; float4 clipRadii; float4 clipCount; float cornerRadius; float borderWidth; float isVectorShape; float4 fill; float4 border; float passKind; float shadowBlurRadius; float gradientPresent; float gradientStopCount; float2 gradientStart; float2 gradientEnd; float4 shadowColor; float4 gradientStop0; float4 gradientStop1; float4 gradientStop2; float4 gradientStop3; float4 gradientStopAlphas; };\n"
            "float roundedDistance(float2 point, float2 origin, float2 size, float radius) { float r=min(max(radius,0.0),min(size.x,size.y)*0.5); float2 q=abs((point-origin)-size*0.5)-(size*0.5-r); return length(max(q,float2(0.0)))+min(max(q.x,q.y),0.0)-r; }\n"
            // Linear gradient in normalized node-local space: P in [0,1]^2,
            // t projected on the start->end axis, then piecewise sRGB lerp.
            "float4 cjgui_gradient_color(Out in) { float2 P=in.localPoint/max(in.size,float2(1e-6)); float2 dir=in.gradientEnd-in.gradientStart; float denom=max(dot(dir,dir),1e-6); float t=clamp(dot(P-in.gradientStart,dir)/denom,0.0,1.0); float4 c0=float4(in.gradientStop0.yzw,in.gradientStopAlphas.x); float4 c1=float4(in.gradientStop1.yzw,in.gradientStopAlphas.y); float4 c2=float4(in.gradientStop2.yzw,in.gradientStopAlphas.z); float4 c3=float4(in.gradientStop3.yzw,in.gradientStopAlphas.w); float4 r=mix(c0,c1,clamp((t-in.gradientStop0.x)/max(in.gradientStop1.x-in.gradientStop0.x,1e-6),0.0,1.0)); if (in.gradientStopCount>2.5 && t>=in.gradientStop1.x) r=mix(c1,c2,clamp((t-in.gradientStop1.x)/max(in.gradientStop2.x-in.gradientStop1.x,1e-6),0.0,1.0)); if (in.gradientStopCount>3.5 && t>=in.gradientStop2.x) r=mix(c2,c3,clamp((t-in.gradientStop2.x)/max(in.gradientStop3.x-in.gradientStop2.x,1e-6),0.0,1.0)); return r; }\n"
            "vertex Out cjgui_scene_vertex(uint i [[vertex_id]], const device Vertex *v [[buffer(0)]]) { Out o; o.position=float4(v[i].position,0,1); o.scenePoint=v[i].scenePoint; o.localPoint=v[i].localPoint; o.size=v[i].size; o.clip0=v[i].clips[0]; o.clip1=v[i].clips[1]; o.clip2=v[i].clips[2]; o.clip3=v[i].clips[3]; o.clipRadii=v[i].clipRadii; o.clipCount=v[i].clipCount; o.cornerRadius=v[i].cornerRadius; o.borderWidth=v[i].borderWidth; o.isVectorShape=v[i].isVectorShape; o.fill=v[i].fill; o.border=v[i].border; o.passKind=v[i].passKind; o.shadowBlurRadius=v[i].shadowBlurRadius; o.gradientPresent=v[i].gradientPresent; o.gradientStopCount=v[i].gradientStopCount; o.gradientStart=v[i].gradientStart; o.gradientEnd=v[i].gradientEnd; o.shadowColor=v[i].shadowColor; o.gradientStop0=v[i].gradientStop0; o.gradientStop1=v[i].gradientStop1; o.gradientStop2=v[i].gradientStop2; o.gradientStop3=v[i].gradientStop3; o.gradientStopAlphas=v[i].gradientStopAlphas; return o; }\n"
            // Clip chain first (shadows obey ancestor clips, never the node's own
            // rect). Shadow quads then evaluate a rounded-rect SDF in the expanded
            // shadow-shape space: the signed distance is clamped at zero so the
            // shadow shape interior (including any spread/offset area exposed
            // outside the node) stays at full shadow alpha, while the exterior
            // falls off with a Gaussian tail. Samples past 3*blur are discarded
            // early. Ordinary quads keep the legacy rounded fill/border path,
            // with the fill optionally replaced by a gradient.
            "fragment float4 cjgui_scene_fragment(Out in [[stage_in]]) { for(uint j=0;j<uint(in.clipCount.x);j++) { float4 clip=j==0?in.clip0:(j==1?in.clip1:(j==2?in.clip2:in.clip3)); if (roundedDistance(in.scenePoint,clip.xy,clip.zw,in.clipRadii[j])>0.0) discard_fragment(); } if (in.passKind>0.5) { float d=roundedDistance(in.localPoint,float2(0.0),in.size,in.cornerRadius); float blur=max(in.shadowBlurRadius,0.0); if (d>blur*3.0) discard_fragment(); float sigma=max(blur*0.5,0.5); float dd=max(d,0.0); return float4(in.shadowColor.rgb,in.shadowColor.a*exp(-(dd*dd)/(2.0*sigma*sigma))); } if (in.isVectorShape>0.5) return in.fill; float outer=roundedDistance(in.localPoint,float2(0.0),in.size,in.cornerRadius); if (outer>0.0) discard_fragment(); if (in.borderWidth>0.0 && in.border.a>0.0) { float2 innerSize=max(in.size-float2(in.borderWidth*2.0),float2(0.0)); float innerRadius=max(0.0,in.cornerRadius-in.borderWidth); float inner=roundedDistance(in.localPoint-float2(in.borderWidth),float2(0.0),innerSize,innerRadius); if (inner>0.0) return in.border; } if (in.gradientPresent>0.5 && in.gradientStopCount>1.5) return cjgui_gradient_color(in); return in.fill; }\n";

    return source;
}
CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableImageShaderSource(void) {
    NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\n"
        "struct Vertex { float2 position; float2 texCoord; float2 scenePoint; float2 localPoint; float4 clips[4]; float4 clipRadii; float4 clipCount; float4 nodeRect; float nodeCornerRadius; float paintAlpha; float4 tint; };\n"
        "struct Out { float4 position [[position]]; float2 texCoord; float2 point; float2 localPoint; float4 clip0; float4 clip1; float4 clip2; float4 clip3; float4 clipRadii; float4 clipCount; float4 nodeRect; float nodeCornerRadius; float paintAlpha; float4 tint; };\n"
        "float roundedDistance(float2 point, float2 origin, float2 size, float radius) { float r=min(max(radius,0.0),min(size.x,size.y)*0.5); float2 q=abs((point-origin)-size*0.5)-(size*0.5-r); return length(max(q,float2(0.0)))+min(max(q.x,q.y),0.0)-r; }\n"
        "vertex Out cjgui_image_vertex(uint i [[vertex_id]], const device Vertex *v [[buffer(0)]]) { Out o; o.position=float4(v[i].position,0,1); o.texCoord=v[i].texCoord; o.point=v[i].scenePoint; o.localPoint=v[i].localPoint; o.clip0=v[i].clips[0]; o.clip1=v[i].clips[1]; o.clip2=v[i].clips[2]; o.clip3=v[i].clips[3]; o.clipRadii=v[i].clipRadii; o.clipCount=v[i].clipCount; o.nodeRect=v[i].nodeRect; o.nodeCornerRadius=v[i].nodeCornerRadius; o.paintAlpha=v[i].paintAlpha; o.tint=v[i].tint; return o; }\n"
        // Normalized (non-premultiplied) texels: scale only alpha, never RGB, so
        // the blended colour is exactly the declared colour at the animated
        // opacity. Image quads pass paintAlpha=1 and are unchanged.
        "fragment float4 cjgui_image_fragment(Out in [[stage_in]], texture2d<float> image [[texture(0)]]) { for(uint j=0;j<uint(in.clipCount.x);j++) { float4 clip=j==0?in.clip0:(j==1?in.clip1:(j==2?in.clip2:in.clip3)); if (roundedDistance(in.point,clip.xy,clip.zw,in.clipRadii[j])>0.0) discard_fragment(); } if (roundedDistance(in.localPoint,float2(0.0),in.nodeRect.zw,in.nodeCornerRadius)>0.0) discard_fragment(); constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear); float4 c=image.sample(s, in.texCoord); c.rgb*=in.tint.rgb; c.a*=in.paintAlpha*in.tint.a; return c; }\n";

    return source;
}

CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableVectorShaderSource(void) {
    NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\n"
        "struct VectorVertex { float2 localPoint; uint paint; uint padding; };\n"
        "struct VectorUniform { float4 nodeRect; float4 viewBoxAndPointExtent; float4 clips[4]; float4 clipRadii; float4 clipCount; float4 fill; float4 stroke; float4 rotation; float4 scale; };\n"
        "struct VectorOut { float4 position [[position]]; float2 point; float4 clip0; float4 clip1; float4 clip2; float4 clip3; float4 clipRadii; float4 clipCount; float4 color; };\n"
        "float roundedDistance(float2 point, float2 origin, float2 size, float radius) { float r=min(max(radius,0.0),min(size.x,size.y)*0.5); float2 q=abs((point-origin)-size*0.5)-(size*0.5-r); return length(max(q,float2(0.0)))+min(max(q.x,q.y),0.0)-r; }\n"
        "vertex VectorOut cjgui_vector_vertex(uint i [[vertex_id]], const device VectorVertex *v [[buffer(0)]], constant VectorUniform &u [[buffer(1)]]) { VectorOut o; float2 point=u.nodeRect.xy+(v[i].localPoint/u.viewBoxAndPointExtent.xy)*u.nodeRect.zw; float2 d=point-u.rotation.xy; d*=u.scale.xy; float c=u.rotation.z; float s=u.rotation.w; point=u.rotation.xy+float2(d.x*c-d.y*s,d.x*s+d.y*c); o.position=float4(-1.0+2.0*point.x/u.viewBoxAndPointExtent.z,1.0-2.0*point.y/u.viewBoxAndPointExtent.w,0,1); o.point=point; o.clip0=u.clips[0]; o.clip1=u.clips[1]; o.clip2=u.clips[2]; o.clip3=u.clips[3]; o.clipRadii=u.clipRadii; o.clipCount=u.clipCount; o.color=v[i].paint==1u?u.fill:u.stroke; return o; }\n"
        "fragment float4 cjgui_vector_fragment(VectorOut in [[stage_in]]) { for(uint j=0;j<uint(in.clipCount.x);j++) { float4 clip=j==0?in.clip0:(j==1?in.clip1:(j==2?in.clip2:in.clip3)); if (roundedDistance(in.point,clip.xy,clip.zw,in.clipRadii[j])>0.0) discard_fragment(); } return in.color; }\n";
    return source;
}

@interface CjguiPreparedFramePipelines ()
@property(nonatomic,strong) id<MTLDevice> device;
@property(nonatomic,assign) NSUInteger sampleCount;
@property(nonatomic,strong) id<MTLRenderPipelineState> scene;
@property(nonatomic,strong) id<MTLRenderPipelineState> image;
@property(nonatomic,strong) id<MTLRenderPipelineState> vector;
@property(nonatomic,assign) MTLPixelFormat pixelFormat;
@property(nonatomic,assign) uint32_t startedRoles;
@property(nonatomic,assign) uint32_t completedRoles;
@property(nonatomic,assign) uint32_t failedRoles;
@property(nonatomic,assign) NSUInteger completed;
@property(nonatomic,assign) BOOL failed;
@property(nonatomic,assign) uint64_t startedNs;
@property(nonatomic,assign) uint64_t readyNs;
@end
@implementation CjguiPreparedFramePipelines
@end
// Main owns this process-wide, four-key cache. A window or a cancelled
// preparation can release its own reference while an in-flight callback
// retains the original resource key. Later windows on the same device may
// reuse the completed PSOs. No entry retains a window, view, or preparation.
static NSMutableArray<CjguiPreparedFramePipelines *> *gCjguiPreparedFramePipelines;

#ifdef CJGUI_INTERNAL_TESTING
static uint32_t gCjguiTestFailNextFrameShaderRoles;
#endif

static void CjguiStartPreparedFramePipeline(CjguiPreparedFramePipelines *set, uint32_t role,
    uint64_t session, uint64_t generation, uint64_t request, uint64_t turn) {
    if (set.startedRoles & role) return;
    set.startedRoles |= role;
    id<MTLDevice> device = set.device;
    NSUInteger samples = set.sampleCount;
    MTLPixelFormat format = set.pixelFormat;
    BOOL image = role == CjguiFramePipelineImage, vector = role == CjguiFramePipelineVector;
    uint32_t libraryPhase = image ? 385 : (vector ? 401 : 383);
    uint32_t pipelinePhase = image ? 386 : (vector ? 402 : 384);
    NSString *source = image ? CjguiComposableImageShaderSource() :
        (vector ? CjguiComposableVectorShaderSource() : CjguiComposableSceneShaderSource());
#ifdef CJGUI_INTERNAL_TESTING
    // Negative control goes through an actual failed Metal compiler callback.
    // No success, pipeline object or ready bit is fabricated by the test.
    if (gCjguiTestFailNextFrameShaderRoles & role) {
        gCjguiTestFailNextFrameShaderRoles &= ~role;
        source = @"this is intentionally invalid Metal shader source";
    }
#endif
    uint64_t librarySpan = CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_BEGIN, session, turn,
        request, 0, generation, libraryPhase, 0);
    [device newLibraryWithSource:source options:nil completionHandler:^(id<MTLLibrary> library, NSError *error) {
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, session, turn, request, 0,
            generation, libraryPhase, librarySpan);
        if (!library || library.device != device) {
            dispatch_async(dispatch_get_main_queue(), ^{
                set.failedRoles |= role; set.completedRoles |= role; set.completed++;
                set.failed = (set.failedRoles & (CjguiFramePipelineScene | CjguiFramePipelineImage)) != 0;
                cjgui_internal_renderer_owner_notify_work();
            });
            return;
        }
        MTLRenderPipelineDescriptor *descriptor = [MTLRenderPipelineDescriptor new];
        descriptor.vertexFunction = [library newFunctionWithName:image ? @"cjgui_image_vertex" :
            (vector ? @"cjgui_vector_vertex" : @"cjgui_scene_vertex")];
        descriptor.fragmentFunction = [library newFunctionWithName:image ? @"cjgui_image_fragment" :
            (vector ? @"cjgui_vector_fragment" : @"cjgui_scene_fragment")];
        descriptor.colorAttachments[0].pixelFormat = format;
        descriptor.rasterSampleCount = samples;
        descriptor.colorAttachments[0].blendingEnabled = YES;
        descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        uint64_t pipelineSpan = CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_BEGIN, session, turn,
            request, 0, generation, pipelinePhase, 0);
        [device newRenderPipelineStateWithDescriptor:descriptor completionHandler:^(id<MTLRenderPipelineState> pipeline, NSError *pipelineError) {
            CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_PHASE_END, session, turn, request, 0,
                generation, pipelinePhase, pipelineSpan);
            dispatch_async(dispatch_get_main_queue(), ^{
                // Completion belongs to the submitted immutable resource key.
                // It never looks up or completes a current candidate/session.
                if (!pipeline || pipeline.device != device || set.device != device ||
                    set.sampleCount != samples || set.pixelFormat != format) set.failedRoles |= role;
                else if (image) set.image = pipeline;
                else if (vector) set.vector = pipeline;
                else set.scene = pipeline;
                set.completedRoles |= role; set.completed++;
                set.failed = (set.failedRoles & (CjguiFramePipelineScene | CjguiFramePipelineImage)) != 0;
                if ((set.completedRoles & set.startedRoles) == set.startedRoles) {
                    set.readyNs = cjgui_internal_renderer_owner_clock_ns();
                    fprintf(stderr, "CJGUI_FRAME_PIPELINES_TERMINAL device=%llu samples=%lu roles=%u failed_roles=%u wall_ns=%llu source=actual_async_metal\n",
                        (unsigned long long)device.registryID, (unsigned long)samples,
                        set.completedRoles, set.failedRoles,
                        (unsigned long long)(set.readyNs - set.startedNs));
                }
                cjgui_internal_renderer_owner_notify_work();
            });
        }];
    }];
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiPrepareFramePipelines(id<MTLDevice> device,
    NSUInteger samples, MTLPixelFormat format, uint32_t roles, uint64_t session, uint64_t generation,
    uint64_t request, uint64_t deadlineNs, CjguiFramePipelineProvider existingPipeline,
    CjguiPreparedFramePipelines **outSet, uint32_t *outReady) {
    CjguiPreparedFramePipelines *set = nil;
    for (CjguiPreparedFramePipelines *candidate in gCjguiPreparedFramePipelines)
        if (candidate.device == device && candidate.sampleCount == samples && candidate.pixelFormat == format) {
            set = candidate; break;
        }
    if (!set) {
        if (gCjguiPreparedFramePipelines.count >= 4) return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        if (!gCjguiPreparedFramePipelines) gCjguiPreparedFramePipelines = [NSMutableArray array];
        set = [CjguiPreparedFramePipelines new]; set.device = device;
        set.sampleCount = samples; set.pixelFormat = format;
        set.startedNs = cjgui_internal_renderer_owner_clock_ns();
        [gCjguiPreparedFramePipelines addObject:set];
    }
    *outSet = set;
    if (set.failedRoles & roles) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    for (uint32_t role = CjguiFramePipelineScene; role <= CjguiFramePipelineVector; role <<= 1) {
        if (!(roles & role) || (set.startedRoles & role)) continue;
        // These private view slots are populated only by the actual matching
        // shader compiler. Retain that real success; no guessed source receipt.
        id<MTLRenderPipelineState> existing = existingPipeline(role);
        if (existing && existing.device == set.device) {
            if (role == CjguiFramePipelineScene) set.scene = existing;
            else if (role == CjguiFramePipelineImage) set.image = existing;
            else set.vector = existing;
            set.startedRoles |= role; set.completedRoles |= role;
        } else if (!deadlineNs || cjgui_internal_renderer_owner_clock_ns() < deadlineNs) {
            CjguiStartPreparedFramePipeline(set, role, session, generation,
                request, CjguiOwnerTraceCurrentTurn());
        }
    }
    if ((set.completedRoles & roles) != roles) return CJGUI_INTERNAL_RENDERER_OK;
    if (!set.scene || set.scene.device != set.device ||
        ((roles & CjguiFramePipelineImage) && (!set.image || set.image.device != set.device)) ||
        ((roles & CjguiFramePipelineVector) && (!set.vector || set.vector.device != set.device)))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outReady = 1; return CJGUI_INTERNAL_RENDERER_OK;
}
