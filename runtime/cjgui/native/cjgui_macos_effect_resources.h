#pragma once

#import "cjgui_macos_native_private.h"
#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>

// A submitted generation's textures and content identity are stable. The
// frame owner keeps exactly the targets it encoded until GPU completion.
@interface CJGuiInternalComposableEffectTarget : NSObject
@property(nonatomic, strong) id<MTLTexture> resolvedTexture;
@property(nonatomic, strong) id<MTLTexture> multisampleTexture;
@property(nonatomic, copy) NSString *contentSignature;
@property(nonatomic, assign) uint32_t pixelX;
@property(nonatomic, assign) uint32_t pixelY;
@property(nonatomic, assign) uint32_t pixelWidth;
@property(nonatomic, assign) uint32_t pixelHeight;
// Retained facts about the exact approximation used for a backdrop.
@property(nonatomic, assign) uint32_t samplePixelX;
@property(nonatomic, assign) uint32_t samplePixelY;
@property(nonatomic, assign) uint32_t samplePixelWidth;
@property(nonatomic, assign) uint32_t samplePixelHeight;
@property(nonatomic, assign) uint64_t lastRedrawnFrameIndex;
@property(nonatomic, assign) uint64_t byteCount;
@property(nonatomic, assign) BOOL needsRedraw;
@property(nonatomic, assign) BOOL invalidatedByGpuFailure;
// A following frame may use completion before the main-queue callback.
@property(atomic, assign) BOOL gpuCompleted;
@property(nonatomic, assign) BOOL localForeground;
@property(nonatomic, assign) double localPhaseX;
@property(nonatomic, assign) double localPhaseY;
@end

typedef struct {
    NSRect pixelRect;
    BOOL multisampled;
    BOOL localForeground;
    double localPhaseX;
    double localPhaseY;
    uint64_t session;
    uint64_t node;
} CjguiEffectGroupTargetPlan;

typedef struct {
    CGSize drawableSize;
    BOOL multisampled;
    NSRect pixelRect;
    NSRect sampleRect;
} CjguiEffectBackdropTargetPlan;

__attribute__((visibility("hidden")))
@interface CjguiEffectBackdropTargets : NSObject
@property(nonatomic, readonly, strong) CJGuiInternalComposableEffectTarget *replay;
@property(nonatomic, readonly, strong) CJGuiInternalComposableEffectTarget *ping;
@property(nonatomic, readonly, strong) CJGuiInternalComposableEffectTarget *result;
@end

// One view keeps this state on AppKit main. Accepted targets, allocations
// still charged to its budget, and compiled effect pipelines are private.
__attribute__((visibility("hidden")))
@interface CjguiEffectResources : NSObject
- (CJGuiInternalComposableEffectTarget *)cachedGroup:(uint64_t)node;
- (CJGuiInternalComposableEffectTarget *)cachedBackdrop:(uint64_t)node;
- (void)publishGroups:(NSMutableDictionary<NSNumber *, CJGuiInternalComposableEffectTarget *> *)groups
            backdrops:(NSMutableDictionary<NSNumber *, CJGuiInternalComposableEffectTarget *> *)backdrops;
- (void)clearAcceptedTargets;
- (void)invalidateCompositePipelines;
- (uint64_t)liveBytes;
- (uint64_t)cachedBytes;
- (CJGuiInternalComposableEffectTarget *)newGroupTargetOnDevice:(id<MTLDevice>)device
    plan:(CjguiEffectGroupTargetPlan)plan signature:(NSString *)signature;
- (CjguiEffectBackdropTargets *)newBackdropTargetsOnDevice:(id<MTLDevice>)device
    plan:(CjguiEffectBackdropTargetPlan)plan signature:(NSString *)signature;
- (id<MTLRenderPipelineState>)compositePipelineOnDevice:(id<MTLDevice>)device
    samples:(NSUInteger)samples phase:(uint32_t)phase didBuild:(BOOL *)didBuild;
- (BOOL)prepareBackdropPipelinesOnDevice:(id<MTLDevice>)device;
@property(nonatomic, readonly, strong) id<MTLComputePipelineState> horizontalPipeline;
@property(nonatomic, readonly, strong) id<MTLComputePipelineState> verticalPipeline;
- (uint64_t)observedInFlightBytes;
- (void)recordObservedPasses:(NSUInteger)passes;
@property(nonatomic, readonly, assign) uint64_t observationCommittedPasses;
#ifdef CJGUI_INTERNAL_TESTING
- (void)recordTargetReuse;
@property(nonatomic, readonly, assign) uint64_t targetAllocations;
@property(nonatomic, readonly, assign) uint64_t targetReuses;
@property(nonatomic, readonly, assign) uint64_t targetPeakBytes;
#endif
@end

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiEffectFitsTargetBudget(uint64_t existingBytes, uint64_t additionalBytes);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiEffectEnableObservation(void);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiEffectReadApplicationObservation(uint64_t *targetCount, uint64_t *targetBytes);
// These do not retain a view or a session. Only the submission already
// keeping the arrays alive may call either stage.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiEffectRecordFrameSubmitting(
    NSArray<CJGuiInternalComposableEffectTarget *> *targets, BOOL observe,
    uint64_t session, uint64_t generation, uint64_t frame);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiEffectRecordFrameFinished(
    NSArray<CJGuiInternalComposableEffectTarget *> *targets,
    NSArray<CJGuiInternalComposableEffectTarget *> *writtenTargets, BOOL observe,
    MTLCommandBufferStatus status, uint64_t session, uint64_t generation, uint64_t frame);
