#import "cjgui_macos_presented_scene.h"

#import "cjgui_internal_renderer.h"
#import "cjgui_macos_input_observations.h"
#import "cjgui_macos_session_snapshots.h"

#include <os/lock.h>
#include <stdio.h>
#include <stdlib.h>

// The unrounded, integer clip constraints are copied verbatim. The shared
// hit-testing code applies the same translation and rounded edge rules when
// a pointer later needs them.
typedef struct {
    int64_t x, y, width, height;
    double radius;
} CjguiMacPresentedClip;

typedef struct {
    uint64_t nodeId, acceptedBindingEpoch, inputScope;
    int64_t resourceId;
    int64_t x, y, width, height;
    uint32_t kind, interactive, readOnly, semanticState, clipCount;
    CjguiMacPresentedClip clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY];
} CjguiMacPresentedHitDeclaration;

_Static_assert(offsetof(CjguiInternalRendererComposableNode, clip3CornerRadius) + sizeof(double) -
    offsetof(CjguiInternalRendererComposableNode, clip0X) ==
        CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY * sizeof(CjguiMacPresentedClip),
    "presented clip fields must match the node's four declared ancestors");

__attribute__((visibility("hidden")))
@interface CjguiMacPresentedHitNode : NSObject <CjguiMacPresentedHitSource>
- (instancetype)initWithSource:(id<CjguiMacPresentedHitSource>)source
    declaration:(CjguiInternalRendererComposableNode)value;
@end

@implementation CjguiMacPresentedHitNode {
    CjguiMacPresentedHitDeclaration _value;
    CjguiInternalRendererComposableGeometry _geometry;
    uint64_t _presentedContentIdentity;
    NSData *_vector;
}

- (instancetype)initWithSource:(id<CjguiMacPresentedHitSource>)source
    declaration:(CjguiInternalRendererComposableNode)value {
    if (!(self = [super init])) return nil;
    _value = (CjguiMacPresentedHitDeclaration){
        .nodeId = value.nodeId, .acceptedBindingEpoch = value.acceptedBindingEpoch,
        .inputScope = value.inputScope, .resourceId = value.resourceId,
        .x = value.x, .y = value.y, .width = value.width, .height = value.height,
        .kind = value.nodeKind, .interactive = value.isInteractive, .readOnly = value.isReadOnly,
        .semanticState = value.semanticState, .clipCount = value.clipConstraintCount,
    };
    if (_value.clipCount && _value.clipCount <= CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY) {
        memcpy(_value.clips, &value.clip0X, sizeof(_value.clips));
    } else {
        _value.clipCount = 0;
        _value.clips[0] = (CjguiMacPresentedClip){
            value.clipX, value.clipY, value.clipWidth, value.clipHeight, value.clipCornerRadius,
        };
    }
    _geometry = source.geometry;
    _presentedContentIdentity = source.presentedContentIdentity;
    if (source.hasVectorGeometry) {
        CjguiInternalComposableVectorGeometry vector = source.vectorGeometry;
        _vector = [NSData dataWithBytes:&vector length:sizeof(vector)];
    }
    return self;
}

- (CjguiInternalRendererComposableNode)node {
    CjguiInternalRendererComposableNode value = {
        .nodeId = _value.nodeId, .acceptedBindingEpoch = _value.acceptedBindingEpoch,
        .inputScope = _value.inputScope, .resourceId = _value.resourceId,
        .x = _value.x, .y = _value.y, .width = _value.width, .height = _value.height,
        .nodeKind = _value.kind, .isInteractive = _value.interactive, .isReadOnly = _value.readOnly,
        .semanticState = _value.semanticState, .clipConstraintCount = _value.clipCount,
    };
    if (_value.clipCount) {
        memcpy(&value.clip0X, _value.clips, sizeof(_value.clips));
    } else {
        CjguiMacPresentedClip clip = _value.clips[0];
        value.clipX = clip.x; value.clipY = clip.y;
        value.clipWidth = clip.width; value.clipHeight = clip.height;
        value.clipCornerRadius = clip.radius;
    }
    return value;
}

- (CjguiInternalRendererComposableGeometry)geometry { return _geometry; }
- (uint64_t)presentedContentIdentity { return _presentedContentIdentity; }
- (BOOL)hasVectorGeometry { return _vector != nil; }
- (CjguiInternalComposableVectorGeometry)vectorGeometry {
    CjguiInternalComposableVectorGeometry vector = {0};
    [_vector getBytes:&vector length:sizeof(vector)];
    return vector;
}
@end

@interface CjguiMacPresentedHitScene ()
@property(nonatomic, readonly) NSArray<id<CjguiMacSceneGeometryNode>> *nodes;
@property(nonatomic, readonly) uint64_t textBindingEpoch;
@end

@implementation CjguiMacPresentedHitScene
- (instancetype)initWithNodes:(NSArray<id<CjguiMacPresentedHitSource>> *)nodes
    textBindingEpoch:(uint64_t)textBindingEpoch {
    if (!(self = [super init])) return nil;
    NSMutableArray<id<CjguiMacSceneGeometryNode>> *copies = [NSMutableArray arrayWithCapacity:nodes.count];
    for (id<CjguiMacPresentedHitSource> node in nodes) {
        CjguiInternalRendererComposableNode raw = node.node;
        if (raw.isInteractive) [copies addObject:[[CjguiMacPresentedHitNode alloc] initWithSource:node declaration:raw]];
    }
    _nodes = [copies copy];
    _textBindingEpoch = textBindingEpoch;
    return self;
}
@end

static BOOL CjguiMacWritableTextHit(CjguiInternalRendererComposableNode value) {
    return value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        value.isInteractive && !value.isReadOnly;
}

static BOOL CjguiMacSameTextPointerViewport(NSArray<id<CjguiMacSceneGeometryNode>> *shownNodes,
    CjguiInternalRendererComposableNode accepted, NSPoint point) {
    id<CjguiMacSceneGeometryNode> previous = CjguiMacSceneScrollNodeAtPoint(shownNodes, point);
    if (!previous) return NO;
    CjguiInternalRendererComposableNode shown = previous.node;
    return shown.nodeId == accepted.nodeId && shown.resourceId == accepted.resourceId &&
        shown.inputScope == accepted.inputScope && shown.acceptedBindingEpoch == accepted.acceptedBindingEpoch &&
        (shown.semanticState & CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_VIEWPORT) != 0;
}

CJGUI_MACOS_NATIVE_PRIVATE id<CjguiMacPresentedHitSource> CjguiMacResolvePresentedTextHit(
    CjguiMacPresentedHitScene *hitScene, uint64_t sceneVersion, uint64_t currentTextBindingEpoch,
    NSArray<id<CjguiMacPresentedHitSource>> *currentNodes,
    id<CjguiMacPresentedHitSource> currentHit, NSPoint point, BOOL *usedPresentedGeometry) {
    if (usedPresentedGeometry) *usedPresentedGeometry = NO;
    if (!hitScene || !currentHit) return currentHit;
    CjguiInternalRendererComposableNode active = currentHit.node;
    BOOL textBackground = active.isInteractive && !active.isReadOnly &&
        (active.semanticState & CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_BACKGROUND) != 0;
    BOOL textViewport = active.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA &&
        active.isInteractive && !active.isReadOnly &&
        (active.semanticState & CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_VIEWPORT) != 0 &&
        CjguiMacSameTextPointerViewport(hitScene.nodes, active, point);
    if (!CjguiMacWritableTextHit(active) && !textBackground && !textViewport) return currentHit;

    id<CjguiMacPresentedHitSource> previous = (id)CjguiMacScenePrimaryDownNodeAtPoint(
        hitScene.nodes, point, YES, YES, sceneVersion);
    if (!previous) return currentHit;
    CjguiInternalRendererComposableNode past = previous.node;
    uint64_t oldContent = previous.presentedContentIdentity;
    if (getenv("CJGUI_OWNED_POINTER_TRACE")) {
        fprintf(stderr, "CJGUI_PRESENTED_POINTER_SHOWN scene=%llu node=%llu kind=%u semantic=%u "
            "writable=%d scope=%llu accepted_scope=%llu content=%llu\n",
            (unsigned long long)sceneVersion, (unsigned long long)past.nodeId, past.nodeKind,
            past.semanticState, (int)CjguiMacWritableTextHit(past), (unsigned long long)past.inputScope,
            (unsigned long long)active.inputScope, (unsigned long long)oldContent);
    }
    if (!CjguiMacWritableTextHit(past) || past.inputScope != active.inputScope ||
        ((textBackground || textViewport) &&
         !(past.semanticState & CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_TARGET))) return currentHit;

    // An identified historical text hit may only use its matching live target.
    if (!oldContent || hitScene.textBindingEpoch != currentTextBindingEpoch) return nil;
    for (id<CjguiMacPresentedHitSource> candidate in currentNodes) {
        CjguiInternalRendererComposableNode now = candidate.node;
        if (now.nodeId != past.nodeId || now.resourceId != past.resourceId || now.inputScope != past.inputScope ||
            now.acceptedBindingEpoch != past.acceptedBindingEpoch || !CjguiMacWritableTextHit(now)) continue;
        uint64_t liveContent = candidate.presentedContentIdentity;
        if (getenv("CJGUI_OWNED_POINTER_TRACE")) {
            fprintf(stderr, "CJGUI_PRESENTED_POINTER_CANDIDATE scene=%llu node=%llu live_content=%llu old_content=%llu\n",
                (unsigned long long)sceneVersion, (unsigned long long)now.nodeId,
                (unsigned long long)liveContent, (unsigned long long)oldContent);
        }
        if (liveContent != oldContent) return nil;
        if (usedPresentedGeometry) *usedPresentedGeometry = YES;
        return candidate;
    }
    return nil;
}

// A short bracket covers AppKit and owner queue delays at display cadence.
// Slot retirement closes the old bracket before a new layer can publish.
enum { CjguiPresentedHistoryCapacity = 16 };

@implementation CjguiMacosPresentedSceneHistory {
    os_unfair_lock _lock;
    CjguiMacosPresentedScene _frames[CjguiPresentedHistoryCapacity];
    CjguiMacPresentedHitScene *_hitScenes[CjguiPresentedHistoryCapacity];
    NSUInteger _count;
    BOOL _retired;
}

- (instancetype)init {
    if ((self = [super init])) _lock = OS_UNFAIR_LOCK_INIT;
    return self;
}

static BOOL CjguiComparePresentation(CjguiMacosPresentedScene earlier, CjguiMacosPresentedScene later) {
    return earlier.nanoseconds < later.nanoseconds ||
        (earlier.nanoseconds == later.nanoseconds && earlier.frame < later.frame);
}

- (BOOL)record:(CjguiMacosPresentedScene)frame hitScene:(CjguiMacPresentedHitScene *)hitScene {
    if (!frame.scene || !frame.frame || !frame.coordinate || !frame.layer ||
        !frame.drawable || !frame.nanoseconds) return NO;
    os_unfair_lock_lock(&_lock);
    if (_retired) {
        os_unfair_lock_unlock(&_lock);
        return NO;
    }
    for (NSUInteger index = 0; index < _count; ++index) {
        if (_frames[index].frame == frame.frame) {
            os_unfair_lock_unlock(&_lock);
            return NO;
        }
    }
    if (_count == CjguiPresentedHistoryCapacity) {
        if (CjguiComparePresentation(frame, _frames[0])) {
            os_unfair_lock_unlock(&_lock);
            return NO;
        }
        --_count;
        memmove(_frames, _frames + 1, _count * sizeof(*_frames));
        for (NSUInteger index = 0; index < _count; ++index) {
            _hitScenes[index] = _hitScenes[index + 1];
        }
    }
    NSUInteger insertion = _count;
    while (insertion > 0 && CjguiComparePresentation(frame, _frames[insertion - 1])) {
        _frames[insertion] = _frames[insertion - 1];
        _hitScenes[insertion] = _hitScenes[insertion - 1];
        --insertion;
    }
    _frames[insertion] = frame;
    _hitScenes[insertion] = hitScene;
    ++_count;
    os_unfair_lock_unlock(&_lock);
    return YES;
}

- (BOOL)sceneAtNanoseconds:(uint64_t)time coordinate:(uint64_t)coordinate layer:(uint64_t)layer
    result:(CjguiMacosPresentedScene *)result hitScene:(CjguiMacPresentedHitScene **)hitScene {
    if (hitScene) *hitScene = nil;
    if (!result) return NO;
    *result = (CjguiMacosPresentedScene){0};
    if (!time || !coordinate || !layer) return NO;
    os_unfair_lock_lock(&_lock);
    for (NSUInteger remaining = _count; remaining > 0; --remaining) {
        const NSUInteger index = remaining - 1;
        CjguiMacosPresentedScene frame = _frames[index];
        if (frame.nanoseconds > time) continue;
        if (frame.coordinate == coordinate && frame.layer == layer) {
            *result = frame;
            if (hitScene) *hitScene = _hitScenes[index];
        }
        break;
    }
    os_unfair_lock_unlock(&_lock);
    return result->scene != 0;
}

- (void)retire {
    os_unfair_lock_lock(&_lock);
    for (NSUInteger index = 0; index < _count; ++index) _hitScenes[index] = nil;
    _count = 0;
    _retired = YES;
    os_unfair_lock_unlock(&_lock);
}
@end

typedef struct {
    uint64_t generation;
    uint64_t coordinate;
    uint64_t layer;
} CjguiMacPresentedWindowIdentity;

typedef struct {
    uint64_t gesture;
    uint64_t ownerThread;
    CjguiMacPointerPresentationEvent event;
} CjguiMacConsumedPresentation;

static os_unfair_lock gPresentedWindowLock = OS_UNFAIR_LOCK_INIT;
static CjguiMacPresentedWindowIdentity gPresentedWindowIdentities[CjguiMacNativeSessionCapacity];
static CjguiMacosPresentedSceneHistory *gPresentedWindowHistories[CjguiMacNativeSessionCapacity];
static CjguiMacConsumedPresentation gConsumedPresentations[CjguiMacNativeSessionCapacity];

static BOOL CjguiMacPresentationSessionValid(uint64_t session) {
    return session > 0 && session <= CjguiMacNativeSessionCapacity;
}

static BOOL CjguiMacPresentationMatchesLifetime(uint64_t session, uint64_t generation, uint64_t coordinate) {
    uint64_t liveGeneration = 0;
    uint64_t liveCoordinate = cjgui_internal_renderer_coordinate_lifetime(session, &liveGeneration);
    return liveGeneration && liveGeneration == generation && liveCoordinate == coordinate;
}

static BOOL CjguiMacSamePresentedWindow(CjguiMacPresentedWindowIdentity lhs, CjguiMacPresentedWindowIdentity rhs) {
    return lhs.generation == rhs.generation && lhs.coordinate == rhs.coordinate && lhs.layer == rhs.layer;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiMacosPresentedSceneHistory *CjguiMacBeginPresentedSceneHistory(
    uint64_t session, uint64_t generation, uint64_t coordinate, uint64_t layer) {
    if (!layer || !CjguiMacPresentationMatchesLifetime(session, generation, coordinate)) return nil;
    const NSUInteger slot = (NSUInteger)(session - 1);
    const CjguiMacPresentedWindowIdentity identity = {generation, coordinate, layer};
    os_unfair_lock_lock(&gPresentedWindowLock);
    if (!CjguiMacSamePresentedWindow(gPresentedWindowIdentities[slot], identity)) {
        [gPresentedWindowHistories[slot] retire];
        gPresentedWindowHistories[slot] = [CjguiMacosPresentedSceneHistory new];
        gPresentedWindowIdentities[slot] = identity;
    }
    CjguiMacosPresentedSceneHistory *history = gPresentedWindowHistories[slot];
    os_unfair_lock_unlock(&gPresentedWindowLock);
    return history;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiMacRetirePresentedSceneHistory(uint64_t session, uint64_t generation) {
    if (!CjguiMacPresentationSessionValid(session)) return;
    const NSUInteger slot = (NSUInteger)(session - 1);
    os_unfair_lock_lock(&gPresentedWindowLock);
    if (gPresentedWindowIdentities[slot].generation == generation) {
        [gPresentedWindowHistories[slot] retire];
        gPresentedWindowHistories[slot] = nil;
        gPresentedWindowIdentities[slot] = (CjguiMacPresentedWindowIdentity){0};
    }
    if (gConsumedPresentations[slot].event.generation == generation)
        gConsumedPresentations[slot] = (CjguiMacConsumedPresentation){0};
    os_unfair_lock_unlock(&gPresentedWindowLock);
}

static BOOL CjguiMacReadPresentedWindow(uint64_t session, CjguiMacPresentedWindowIdentity identity, uint64_t at,
    CjguiMacosPresentedScene *outScene, CjguiMacPresentedHitScene **outHitScene) {
    if (outHitScene) *outHitScene = nil;
    *outScene = (CjguiMacosPresentedScene){0};
    if (!identity.layer || !at ||
        !CjguiMacPresentationMatchesLifetime(session, identity.generation, identity.coordinate)) return NO;

    const NSUInteger slot = (NSUInteger)(session - 1);
    os_unfair_lock_lock(&gPresentedWindowLock);
    CjguiMacosPresentedSceneHistory *history =
        CjguiMacSamePresentedWindow(gPresentedWindowIdentities[slot], identity) ? gPresentedWindowHistories[slot] : nil;
    os_unfair_lock_unlock(&gPresentedWindowLock);
    if (![history sceneAtNanoseconds:at coordinate:identity.coordinate
        layer:identity.layer result:outScene hitScene:outHitScene]) return NO;

    os_unfair_lock_lock(&gPresentedWindowLock);
    BOOL sameWindow = gPresentedWindowHistories[slot] == history &&
        CjguiMacSamePresentedWindow(gPresentedWindowIdentities[slot], identity);
    os_unfair_lock_unlock(&gPresentedWindowLock);
    if (sameWindow && CjguiMacPresentationMatchesLifetime(session, identity.generation, identity.coordinate)) return YES;
    *outScene = (CjguiMacosPresentedScene){0};
    if (outHitScene) *outHitScene = nil;
    return NO;
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiMacPresentedSceneForPointer(
    uint64_t session, CjguiMacPointerPresentationEvent event,
    CjguiMacosPresentedScene *outScene, CjguiMacPresentedHitScene **outHitScene) {
    CjguiMacPresentedWindowIdentity identity = {event.generation, event.coordinate, event.layer};
    return CjguiMacReadPresentedWindow(session, identity, event.eventNanoseconds, outScene, outHitScene);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiMacPublishOwnerConsumedPointerPresentation(
    uint64_t session, uint64_t gesture, CjguiMacPointerPresentationEvent event) {
    if (!CjguiMacPresentationSessionValid(session)) return;
    const NSUInteger slot = (NSUInteger)(session - 1);
    const CjguiMacConsumedPresentation stamp = gesture && event.eventKind && event.generation
        ? (CjguiMacConsumedPresentation){gesture, CjguiCurrentNativeThreadId(), event}
        : (CjguiMacConsumedPresentation){0};
    os_unfair_lock_lock(&gPresentedWindowLock);
    gConsumedPresentations[slot] = stamp;
    os_unfair_lock_unlock(&gPresentedWindowLock);
}

CJGUI_MACOS_NATIVE_PRIVATE uint32_t cjgui_internal_renderer_owner_consumed_pointer_presentation(
    uint64_t session, uint64_t gestureEpoch, uint32_t eventKind,
    uint64_t *outScene, uint64_t *outFrame, uint64_t *outEventNs) {
    if (outScene) *outScene = 0;
    if (outFrame) *outFrame = 0;
    if (outEventNs) *outEventNs = 0;
    if (!gestureEpoch || !eventKind || !CjguiMacPresentationSessionValid(session)) return 0;
    const NSUInteger slot = (NSUInteger)(session - 1);
    os_unfair_lock_lock(&gPresentedWindowLock);
    CjguiMacConsumedPresentation stamp = gConsumedPresentations[slot];
    os_unfair_lock_unlock(&gPresentedWindowLock);
    if (stamp.gesture != gestureEpoch || stamp.event.eventKind != eventKind ||
        stamp.ownerThread != CjguiCurrentNativeThreadId() ||
        stamp.event.generation != CjguiReadLiveSessionGeneration(slot)) return 0;
    if (outEventNs) *outEventNs = stamp.event.eventNanoseconds;

    CjguiMacosPresentedScene presented = {0};
    BOOL covered = CjguiMacPresentedSceneForPointer(session, stamp.event, &presented, NULL);
    uint64_t observedScene = presented.scene;
    BOOL sceneChanged = covered && stamp.event.primaryDownScene && observedScene != stamp.event.primaryDownScene;
    uint32_t receipt = covered && !sceneChanged ? 1 : 2;
    if (sceneChanged) presented = (CjguiMacosPresentedScene){0};
    if (getenv("CJGUI_OWNED_POINTER_TRACE")) {
        fprintf(stderr, "CJGUI_POINTER_PRESENTATION session=%llu gesture=%llu kind=%u status=%u "
            "event_ns=%llu scene=%llu frame=%llu drawable=%llu presented_ns=%llu "
            "target_scene=%llu observed_scene=%llu reason=%s\n",
            (unsigned long long)session, (unsigned long long)gestureEpoch, eventKind, receipt,
            (unsigned long long)stamp.event.eventNanoseconds, (unsigned long long)presented.scene,
            (unsigned long long)presented.frame, (unsigned long long)presented.drawable,
            (unsigned long long)presented.nanoseconds,
            (unsigned long long)stamp.event.primaryDownScene, (unsigned long long)observedScene,
            sceneChanged ? "down_target_scene_changed" : (covered ? "confirmed" : "no_display_coverage"));
    }
    if (receipt == 1) {
        if (outScene) *outScene = presented.scene;
        if (outFrame) *outFrame = presented.frame;
    }
    return receipt;
}

CJGUI_MACOS_NATIVE_PRIVATE int cjgui_internal_renderer_current_presented_scene(
    uint64_t session, uint64_t *outScene, uint64_t *outFrame, uint64_t *outPresentedNs) {
    if (outScene) *outScene = 0;
    if (outFrame) *outFrame = 0;
    if (outPresentedNs) *outPresentedNs = 0;
    if (!CjguiMacPresentationSessionValid(session)) return 0;
    const NSUInteger slot = (NSUInteger)(session - 1);
    os_unfair_lock_lock(&gPresentedWindowLock);
    CjguiMacPresentedWindowIdentity identity = gPresentedWindowIdentities[slot];
    os_unfair_lock_unlock(&gPresentedWindowLock);
    CjguiMacosPresentedScene frame = {0};
    if (!CjguiMacReadPresentedWindow(session, identity, UINT64_MAX, &frame, NULL)) return 0;
    if (outScene) *outScene = frame.scene;
    if (outFrame) *outFrame = frame.frame;
    if (outPresentedNs) *outPresentedNs = frame.nanoseconds;
    return 1;
}
