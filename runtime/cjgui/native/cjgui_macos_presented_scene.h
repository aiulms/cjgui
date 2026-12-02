#pragma once

#import <Foundation/Foundation.h>
#import "cjgui_macos_native_private.h"
#import "cjgui_macos_scene_geometry.h"

typedef struct {
    uint64_t scene;
    uint64_t frame;
    uint64_t coordinate;
    uint64_t layer;
    uint64_t drawable;
    uint64_t nanoseconds;
} CjguiMacosPresentedScene;

// Captured at NSWindow ingress. This POD travels with one FIFO event.
typedef struct {
    uint64_t generation;
    uint64_t coordinate;
    uint64_t layer;
    uint64_t eventNanoseconds;
    // A text BEGIN binds the geometry that selected its target on Main.
    uint64_t primaryDownScene;
    uint32_t eventKind;
} CjguiMacPointerPresentationEvent;

@protocol CjguiMacPresentedHitSource <CjguiMacSceneGeometryNode>
@property(nonatomic, readonly) uint64_t presentedContentIdentity;
@end

// Captures the fields consumed by the ordinary hit test in painter order.
// The copy owns only scalar geometry and the parsed vector shape when present.
__attribute__((visibility("hidden")))
@interface CjguiMacPresentedHitScene : NSObject
- (instancetype)initWithNodes:(NSArray<id<CjguiMacPresentedHitSource>> *)nodes
    textBindingEpoch:(uint64_t)textBindingEpoch;
@end

CJGUI_MACOS_NATIVE_PRIVATE id<CjguiMacPresentedHitSource> CjguiMacResolvePresentedTextHit(
    CjguiMacPresentedHitScene *hitScene, uint64_t sceneVersion, uint64_t currentTextBindingEpoch,
    NSArray<id<CjguiMacPresentedHitSource>> *currentNodes,
    id<CjguiMacPresentedHitSource> currentHit, NSPoint point, BOOL *usedPresentedGeometry);

__attribute__((visibility("hidden")))
@interface CjguiMacosPresentedSceneHistory : NSObject
- (BOOL)record:(CjguiMacosPresentedScene)frame hitScene:(CjguiMacPresentedHitScene *)hitScene;
- (BOOL)sceneAtNanoseconds:(uint64_t)time coordinate:(uint64_t)coordinate layer:(uint64_t)layer
    result:(CjguiMacosPresentedScene *)result hitScene:(CjguiMacPresentedHitScene **)hitScene;
- (void)retire;
@end

CJGUI_MACOS_NATIVE_PRIVATE CjguiMacosPresentedSceneHistory *CjguiMacBeginPresentedSceneHistory(
    uint64_t session, uint64_t generation, uint64_t coordinate, uint64_t layer);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiMacRetirePresentedSceneHistory(uint64_t session, uint64_t generation);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiMacPresentedSceneForPointer(
    uint64_t session, CjguiMacPointerPresentationEvent event,
    CjguiMacosPresentedScene *outScene, CjguiMacPresentedHitScene **outHitScene);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiMacPublishOwnerConsumedPointerPresentation(
    uint64_t session, uint64_t gesture, CjguiMacPointerPresentationEvent event);

// 0 means legacy or unrelated to the requested consumed event. 1 means an
// observed presentation at the event's original time. 2 keeps the physical
// event time when display coverage is missing or disagrees with the DOWN target.
CJGUI_MACOS_NATIVE_PRIVATE uint32_t cjgui_internal_renderer_owner_consumed_pointer_presentation(
    uint64_t session, uint64_t gestureEpoch, uint32_t eventKind,
    uint64_t *outScene, uint64_t *outFrame, uint64_t *outEventNs);
CJGUI_MACOS_NATIVE_PRIVATE int cjgui_internal_renderer_current_presented_scene(
    uint64_t session, uint64_t *outScene, uint64_t *outFrame, uint64_t *outPresentedNs);
