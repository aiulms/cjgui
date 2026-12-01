#pragma once

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"

typedef NS_ENUM(uint32_t, CjguiComposableImageResourceState) {
    CjguiComposableImageResourceUnrequested = 0,
    CjguiComposableImageResourceLoading = 1,
    CjguiComposableImageResourceReady = 2,
    CjguiComposableImageResourceFailed = 3,
    // Admission is temporarily full. This is not a file/decode failure;
    // visible scene references are promoted fairly by the next completion.
    CjguiComposableImageResourceBusy = 4,
};

typedef struct {
    uint64_t token;
    uint64_t generation;
} CjguiImageSession;

typedef NS_ENUM(uint32_t, CjguiImageNodeSet) {
    CjguiImageNodesAccepted,
    CjguiImageNodesStaged,
    CjguiImageNodesPreparing,
};
enum { CjguiImageSessionLive = 1u, CjguiImageSessionLaunchHeld = 2u };

typedef NS_ENUM(uint32_t, CjguiImageWork) {
    CjguiImageWorkDecodeStart,
    CjguiImageWorkDecoded,
#ifdef CJGUI_INTERNAL_TESTING
    CjguiImageWorkAsyncTime,
    CjguiImageWorkAsyncLaunch,
    CjguiImageWorkCacheHit,
    CjguiImageWorkResolveTime,
#endif
};

@interface CJGuiInternalComposableImageResourceDomain : NSObject
@property(nonatomic, strong, readonly) id<MTLDevice> device;
@property(nonatomic, readonly) BOOL destroyed;
@end

typedef BOOL (^CjguiImageNodeVisitor)(NSString *key, NSString *contentKey, BOOL isImage);

// Queried on AppKit's main thread. The domain stores the function table and
// generation tokens. Accepted node arrays and viewport publication remain in
// the window owner. A nil completion key requests an accepted-scene rebind.
typedef struct {
    CjguiImageSession (*sessionAt)(CJGuiInternalComposableImageResourceDomain *, NSUInteger);
    uint32_t (*sessionState)(CJGuiInternalComposableImageResourceDomain *, CjguiImageSession);
    BOOL (*visitNodes)(CJGuiInternalComposableImageResourceDomain *, CjguiImageSession,
                       CjguiImageNodeSet, CjguiImageNodeVisitor);
    id<MTLTexture> (*boundTexture)(CJGuiInternalComposableImageResourceDomain *, NSString *);
    BOOL (*completed)(CJGuiInternalComposableImageResourceDomain *, CjguiImageSession, NSString *);
    void (*record)(CJGuiInternalComposableImageResourceDomain *, CjguiImageSession, CjguiImageWork, uint64_t);
    void (*notifyWork)(void);
    BOOL (*traceEnabled)(void);
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t (*testClockMicros)(void);
#endif
} CjguiImageSceneHooks;

typedef struct {
    uint64_t cacheEntries, cacheBytes, cacheByteCapacity;
    uint64_t inFlight, pending, sessionCount, resourceRecords, decodeStarts;
    uint64_t subscriberRecords, liveSubscribers, liveAllocations, liveBytes;
} CjguiImageDomainObservation;

#ifdef CJGUI_INTERNAL_TESTING
typedef struct {
    uint64_t cacheEntries, cacheBytes, pathResolveMicros, cacheHits, asyncLaunches, asyncMicros;
    uint64_t peakInFlight, peakPending, decodeStarts, inFlight, pending, decodes;
    uint64_t sessionCount, resourceRecords, subscribers;
} CjguiImageDomainTestingObservation;
#endif

CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiMacResolveBundleResourcePath(NSString *resourcePath);

CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableImageCacheKey(NSString *resourcePath, NSString *resourceId,
                                              uint64_t resourceVersion, NSString **outResolved);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainTakeCandidateLease(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    uint64_t stagedVersion, NSString *key, id<MTLTexture> texture);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainAdvanceCandidateLeases(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    uint64_t candidateVersion);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainSettleCandidateLeases(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    BOOL closing);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPruneComposableImageTextureCache(CJGuiInternalComposableImageResourceDomain *domain,
                                                   BOOL preserveSceneReferences);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiStartNextComposableImageLoads(CJGuiInternalComposableImageResourceDomain *domain);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainRemoveSubscriptions(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainRestoreAcceptedDemand(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session);

CJGUI_MACOS_NATIVE_PRIVATE uint32_t CjguiImageDomainPrepareResource(CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
                                                          NSString *resourcePath, NSString *resourceId,
                                                          uint64_t resourceVersion, NSData *encodedData,
                                                          BOOL retriesFailed,
                                                          BOOL explicitPreload,
                                                          NSString **outCacheKey);

CJGUI_MACOS_NATIVE_PRIVATE id<MTLTexture> CjguiImageDomainTexture(CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
                                                  NSString *resourcePath, NSString *resourceId,
                                                  uint64_t resourceVersion, NSData *encodedData,
                                                  NSString **outCacheKey,
                                                  uint32_t *outState);

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiImageDomainPrepareTransfer(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    const char *resourceIdentity, const uint8_t *bytes, uint32_t length,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outDecodeMicros);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPruneUnreferencedComposableTransferResources(
    CJGuiInternalComposableImageResourceDomain *domain);

CJGUI_MACOS_NATIVE_PRIVATE CJGuiInternalComposableImageResourceDomain *CjguiImageDomainCreate(
    id<MTLDevice> device, NSUInteger capacity, CjguiImageSceneHooks scene);

CJGUI_MACOS_NATIVE_PRIVATE CJGuiInternalComposableImageResourceDomain *CjguiImageDomainAcquire(
    NSApplication *app, id<MTLDevice> device, NSUInteger capacity, CjguiImageSceneHooks hooks);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainRetainSession(CJGuiInternalComposableImageResourceDomain *domain);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainReleaseSession(
    CJGuiInternalComposableImageResourceDomain *domain, NSApplication *app);

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiImageDomainFinishTransfer(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    const char *resourceIdentity, uint8_t accepted);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainSubscribe(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session, NSString *key);

CJGUI_MACOS_NATIVE_PRIVATE uint32_t CjguiImageDomainState(
    CJGuiInternalComposableImageResourceDomain *domain, NSString *key);

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiImageDomainCacheBytes(CJGuiInternalComposableImageResourceDomain *domain);

CJGUI_MACOS_NATIVE_PRIVATE CjguiImageDomainObservation CjguiImageDomainObserve(
    CJGuiInternalComposableImageResourceDomain *domain);

#ifdef CJGUI_INTERNAL_TESTING
CJGUI_MACOS_NATIVE_PRIVATE CjguiImageDomainTestingObservation CjguiImageDomainObserveTesting(
    CJGuiInternalComposableImageResourceDomain *domain, BOOL pruneSubscribers);
#endif
