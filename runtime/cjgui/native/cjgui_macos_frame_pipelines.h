#pragma once

#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"
#import <Metal/Metal.h>

enum { CjguiFramePipelineScene = 1, CjguiFramePipelineImage = 2, CjguiFramePipelineVector = 4 };

// The owner may complete more roles on main. Consumers can retain this key
// or adopt its pipelines, but cannot write completion state.
@interface CjguiPreparedFramePipelines : NSObject
@property(nonatomic,readonly,strong) id<MTLDevice> device;
@property(nonatomic,readonly,assign) NSUInteger sampleCount;
@property(nonatomic,readonly,strong) id<MTLRenderPipelineState> scene;
@property(nonatomic,readonly,strong) id<MTLRenderPipelineState> image;
@property(nonatomic,readonly,strong) id<MTLRenderPipelineState> vector;
@property(nonatomic,readonly,assign) MTLPixelFormat pixelFormat;
@property(nonatomic,readonly,assign) uint32_t startedRoles;
@property(nonatomic,readonly,assign) uint32_t completedRoles;
@property(nonatomic,readonly,assign) uint32_t failedRoles;
@property(nonatomic,readonly,assign) NSUInteger completed;
@property(nonatomic,readonly,assign) BOOL failed;
@property(nonatomic,readonly,assign) uint64_t startedNs;
@property(nonatomic,readonly,assign) uint64_t readyNs;
@end

// The legacy synchronous render paths use these same shader sources.
CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableSceneShaderSource(void);
CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableImageShaderSource(void);
CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableVectorShaderSource(void);

typedef id<MTLRenderPipelineState> (^CjguiFramePipelineProvider)(uint32_t role);

// Main-thread only. The caller verifies the live drawable layer's device,
// format and sample count. The provider is called inline only for fresh roles.
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiPrepareFramePipelines(id<MTLDevice> device,
    NSUInteger samples, MTLPixelFormat format, uint32_t roles, uint64_t session, uint64_t generation,
    uint64_t request, uint64_t deadlineNs, CjguiFramePipelineProvider existingPipeline,
    CjguiPreparedFramePipelines **outSet, uint32_t *outReady);
