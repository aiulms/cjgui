#import "cjgui_macos_image_domain.h"
#import "cjgui_macos_image_transfer_codec.h"
#import <MetalKit/MetalKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static const NSUInteger CjguiComposableImageTextureCacheCapacity = 8;
static const NSUInteger CjguiComposableImageTextureCacheByteCapacity = 32u * 1024u * 1024u;
static const NSUInteger CjguiComposableImageInFlightCapacity = 4;
static const NSUInteger CjguiComposableImagePendingCapacity = 16;
static const NSUInteger CjguiComposableImageRecordCapacity = 64;
// Production image cache, subscriptions and loader leases.

@interface CJGuiInternalComposableImageResource : NSObject
@property(nonatomic, copy) NSString *cacheKey;
@property(nonatomic, copy) NSString *resolvedPath;
@property(nonatomic, copy) NSData *encodedData;
@property(nonatomic, assign) NSUInteger transferPreparationCount;
@property(nonatomic, strong) NSMutableArray *transferHolds;
@property(nonatomic, assign) uint32_t state;
@property(nonatomic, assign) uint64_t lastAccess;
@property(nonatomic, strong) id<MTLTexture> texture;
// Every subscriber is only a slot token plus that session's non-reusable
// generation.  The application domain never retains an NSWindow/session, so
// a closed window cannot be revived by a late loader callback.
@property(nonatomic, strong) NSMutableArray *subscribers;
// Explicit preparation may start real work before a candidate scene is
// accepted. Requesters are therefore distinct from committed subscribers:
// they may lead a bounded load, but never receive a completion invalidation.
@property(nonatomic, strong) NSMutableArray *requesters;
@property(nonatomic, assign) uint64_t loadGeneration;
@property(nonatomic, assign) uint64_t loadSessionToken;
@property(nonatomic, assign) uint64_t loadSessionGeneration;
// Aggregate accounting for the exact per-session holds below. Kept as scalar
// diagnostics for the bounded native resource probe.
@property(nonatomic, assign) uint32_t candidateLeaseCount;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) uint64_t launchMicros;
#endif
@end

@implementation CJGuiInternalComposableImageResource
- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    self.subscribers = [NSMutableArray array];
    self.requesters = [NSMutableArray array];
    self.transferHolds = [NSMutableArray array];
    return self;
}
@end

@interface CJGuiInternalComposableImageTransferHold : NSObject
@property(nonatomic, assign) uint64_t sessionToken;
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) NSUInteger preparationCount;
@property(nonatomic, assign) BOOL candidateLease;
@property(nonatomic, assign) uint64_t candidateVersion;
@end

@implementation CJGuiInternalComposableImageTransferHold
@end

@interface CJGuiInternalComposableImageSubscription : NSObject
@property(nonatomic, assign) uint64_t sessionToken;
@property(nonatomic, assign) uint64_t sessionGeneration;
// A direct public prepare request is independent of a staged scene candidate.
// It is retained across a later scene commit and released with its session.
@property(nonatomic, assign) BOOL explicitPreload;
@end

@implementation CJGuiInternalComposableImageSubscription
@end

// This is deliberately a finite native application resource domain, not a
// process-wide cache keyed by application data. Domains are associated with
// NSApplication and partitioned by the exact MTLDevice. At most the existing
// fixed session capacity can be live, while per-domain cache/record/queue
// limits remain the established 8 / 32MiB / 4 / 16 / 64 limits.
@interface CJGuiInternalComposableImageResourceDomain () {
@package
    CjguiImageSceneHooks _scene;
    NSUInteger _capacity;
}
@property(nonatomic, strong, readwrite) id<MTLDevice> device;
@property(nonatomic, strong) NSMutableDictionary<NSString *, id<MTLTexture>> *textureCache;
// Allocation ledger, deliberately weak: cache, scene and GPU submissions are
// the strong owners. Repeated references to one texture cost one allocation.
@property(nonatomic, strong) NSHashTable<id<MTLTexture>> *textureLedger;
@property(nonatomic, strong) NSMutableDictionary<NSString *, CJGuiInternalComposableImageResource *> *resources;
@property(nonatomic, strong) NSMutableDictionary<NSString *, MTKTextureLoader *> *loaders;
@property(nonatomic, strong) NSMutableArray<NSString *> *pendingKeys;
@property(nonatomic, assign) uint64_t accessClock;
@property(nonatomic, assign) NSUInteger sessionCount;
@property(nonatomic, assign, readwrite) BOOL destroyed;
// Domain-wide decode starts (sync transfer admission + async loader launch).
// Read by the bounded workload diagnostic; it counts real decodes, never
// cache hits, reuse or a scene refresh that reuses an existing texture.
@property(nonatomic, assign) uint64_t imageDecodeStartCount;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) uint64_t testPathResolveMicros;
@property(nonatomic, assign) uint64_t testCacheHitCount;
@property(nonatomic, assign) uint64_t testActualLoadCount;
@property(nonatomic, assign) uint64_t testActualDecodeCount;
@property(nonatomic, assign) uint64_t testAsyncTotalMicros;
@property(nonatomic, assign) uint32_t testPeakInFlight;
@property(nonatomic, assign) uint32_t testPeakPending;
#endif
- (instancetype)initWithDevice:(id<MTLDevice>)device capacity:(NSUInteger)capacity scene:(CjguiImageSceneHooks)scene;
@end

@implementation CJGuiInternalComposableImageResourceDomain
- (instancetype)initWithDevice:(id<MTLDevice>)device capacity:(NSUInteger)capacity scene:(CjguiImageSceneHooks)scene {
    self = [super init];
    if (!self || !device) return nil;
    self.device = device;
    _scene = scene;
    _capacity = capacity;
    self.textureCache = [NSMutableDictionary dictionary];
    self.textureLedger = [NSHashTable hashTableWithOptions:
        NSHashTableWeakMemory | NSHashTableObjectPointerPersonality];
    self.resources = [NSMutableDictionary dictionary];
    self.loaders = [NSMutableDictionary dictionary];
    self.pendingKeys = [NSMutableArray array];
    return self;
}
@end

CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiMacResolveBundleResourcePath(NSString *resourcePath) {
    if (resourcePath.length == 0) return nil;
    if ([resourcePath hasPrefix:@"cjgui-transfer:"]) return resourcePath;
    NSString *resolved = resourcePath;
    if (![resolved isAbsolutePath]) {
        NSString *fromWorkingDirectory = [NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:resolved];
        if ([NSFileManager.defaultManager fileExistsAtPath:fromWorkingDirectory]) {
            resolved = fromWorkingDirectory;
        } else if (NSBundle.mainBundle.resourcePath.length > 0) {
            resolved = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:resolved];
        } else {
            resolved = fromWorkingDirectory;
        }
    }
    return resolved.stringByStandardizingPath;
}

CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiComposableImageCacheKey(NSString *resourcePath, NSString *resourceId,
                                              uint64_t resourceVersion, NSString **outResolved) {
    if (outResolved) *outResolved = nil;
    NSString *resolved = CjguiMacResolveBundleResourcePath(resourcePath);
    if (!resolved) return nil;
    NSString *logicalId = resourceId.length > 0 ? resourceId : resolved;
    NSString *cacheKey = [NSString stringWithFormat:@"%@\n%llu\n%@", logicalId, resourceVersion, resolved];
    if (outResolved) *outResolved = resolved;
    return cacheKey;
}

static uint64_t CjguiComposableImageNextAccess(CJGuiInternalComposableImageResourceDomain *domain) {
    if (!domain) return 0;
    if (domain.accessClock < UINT64_MAX) domain.accessClock += 1;
    return domain.accessClock;
}

static void CjguiSubscribeComposableImageResource(CjguiImageSession session,
                                                   CJGuiInternalComposableImageResource *resource) {
    if (session.token == 0 || !resource) return;
    for (CJGuiInternalComposableImageSubscription *subscriber in resource.subscribers) {
        if (subscriber.sessionToken == session.token &&
            subscriber.sessionGeneration == session.generation) return;
    }
    CJGuiInternalComposableImageSubscription *subscriber = [[CJGuiInternalComposableImageSubscription alloc] init];
    subscriber.sessionToken = session.token;
    subscriber.sessionGeneration = session.generation;
    [resource.subscribers addObject:subscriber];
}

static void CjguiRequestComposableImageResource(CjguiImageSession session,
                                                 CJGuiInternalComposableImageResource *resource,
                                                 BOOL explicitPreload) {
    if (session.token == 0 || !resource) return;
    for (CJGuiInternalComposableImageSubscription *requester in resource.requesters) {
        if (requester.sessionToken == session.token &&
            requester.sessionGeneration == session.generation) {
            // A later scene request must not downgrade an explicit preload.
            requester.explicitPreload = requester.explicitPreload || explicitPreload;
            return;
        }
    }
    CJGuiInternalComposableImageSubscription *requester = [[CJGuiInternalComposableImageSubscription alloc] init];
    requester.sessionToken = session.token;
    requester.sessionGeneration = session.generation;
    requester.explicitPreload = explicitPreload;
    [resource.requesters addObject:requester];
}

static NSUInteger CjguiComposableImageTextureBytes(id<MTLTexture> texture) {
    if (!texture) return 0;
    NSUInteger width = texture.width;
    NSUInteger height = texture.height;
    if (width == 0 || height == 0 || width > NSUIntegerMax / height) return NSUIntegerMax;
    NSUInteger pixels = width * height;
    return pixels > NSUIntegerMax / 4 ? NSUIntegerMax : pixels * 4;
}

// Does ANY live session on this domain already hold the decoded texture on a
// committed or staged node? Such a node is its own strong owner, so a
// candidate lease has nothing left to protect.
static CJGuiInternalComposableImageTransferHold *CjguiComposableTransferHold(
    CJGuiInternalComposableImageResource *resource, CjguiImageSession session, NSUInteger capacity, BOOL create) {
    if (!resource || session.token == 0) return nil;
    for (CJGuiInternalComposableImageTransferHold *hold in resource.transferHolds) {
        if (hold.sessionToken == session.token &&
            hold.sessionGeneration == session.generation) return hold;
    }
    if (!create || resource.transferHolds.count >= capacity) return nil;
    CJGuiInternalComposableImageTransferHold *hold = [[CJGuiInternalComposableImageTransferHold alloc] init];
    if (!hold) return nil;
    hold.sessionToken = session.token;
    hold.sessionGeneration = session.generation;
    [resource.transferHolds addObject:hold];
    return hold;
}

static void CjguiUpdateComposableTransferHoldCounts(CJGuiInternalComposableImageResource *resource) {
    if (!resource) return;
    NSUInteger preparations = 0;
    uint32_t leases = 0;
    for (CJGuiInternalComposableImageTransferHold *hold in [resource.transferHolds copy]) {
        if (hold.preparationCount == 0 && !hold.candidateLease) {
            [resource.transferHolds removeObject:hold];
            continue;
        }
        preparations = hold.preparationCount > NSUIntegerMax - preparations
            ? NSUIntegerMax : preparations + hold.preparationCount;
        if (hold.candidateLease && leases < UINT32_MAX) leases += 1;
    }
    resource.transferPreparationCount = preparations;
    resource.candidateLeaseCount = leases;
}

#ifdef CJGUI_INTERNAL_TESTING
// The pressure counterexample must be able to show BOTH branches of the
// handoff in one binary: with the lease suppressed the ninth image is evicted
// and re-decoded; with it the same scene reuses the prepared texture.
static BOOL gCjguiPngCandidateLeaseEnabled = YES;
void cjgui_internal_renderer_test_set_png_candidate_lease_enabled(uint8_t enabled) {
    gCjguiPngCandidateLeaseEnabled = enabled != 0;
}
#endif

// Hand the last preparation reference to a candidate lease. The accepted
// transfer's node does not exist yet, so dropping the reference here would let
// the next prune evict the only decoded copy and turn the scene that follows
// into a second, unadmitted decode.
static void CjguiGrantComposableImageCandidateLease(CjguiImageSession session,
                                                    CJGuiInternalComposableImageResource *resource) {
    CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, 0, NO);
    if (!hold) return;
    hold.candidateLease = YES;
    hold.candidateVersion = 0; // the next configured candidate owns this offer
    CjguiUpdateComposableTransferHoldCounts(resource);
}

// Only the exact candidate's own staged node may take its lease. A second
// window's node, cancellation or close never settles this session's hold.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainTakeCandidateLease(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    uint64_t stagedVersion, NSString *key, id<MTLTexture> texture) {
    if (!domain || session.token == 0 || !texture || key.length == 0) return;
    CJGuiInternalComposableImageResource *resource = domain.resources[key];
    CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, 0, NO);
    if (!hold || !hold.candidateLease || !resource.texture || resource.texture != texture) return;
    if (hold.candidateVersion != 0 && hold.candidateVersion != stagedVersion) return;
    hold.candidateLease = NO;
    CjguiUpdateComposableTransferHoldCounts(resource);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainAdvanceCandidateLeases(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    uint64_t candidateVersion) {
    if (!domain || session.token == 0) return;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, 0, NO);
        if (!hold || !hold.candidateLease) continue;
        if (hold.candidateVersion != 0) hold.candidateLease = NO;
        else hold.candidateVersion = candidateVersion;
        CjguiUpdateComposableTransferHoldCounts(resource);
    }
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainSettleCandidateLeases(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    BOOL closing) {
    if (!domain || session.token == 0) return;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, 0, NO);
        if (!hold) continue;
        hold.candidateLease = NO;
        if (closing) hold.preparationCount = 0;
        CjguiUpdateComposableTransferHoldCounts(resource);
    }
}

static NSMutableSet<NSString *> *CjguiComposableImageProtectedKeys(
    CJGuiInternalComposableImageResourceDomain *domain, BOOL preserveSceneReferences) {
    NSMutableSet<NSString *> *keys = [NSMutableSet set];
    if (!domain) return keys;
    if (preserveSceneReferences) {
        CjguiImageNodeVisitor addKey = ^BOOL(NSString *key, NSString *contentKey, BOOL isImage) {
            if (key.length) [keys addObject:key];
            return YES;
        };
        for (NSUInteger index = 0; index < domain->_capacity; index++) {
            CjguiImageSession session = domain->_scene.sessionAt(domain, index);
            if (!session.token) continue;
            domain->_scene.visitNodes(domain, session, CjguiImageNodesAccepted, addKey);
            domain->_scene.visitNodes(domain, session, CjguiImageNodesStaged, addKey);
        }
        // Private preparations have their own strong resource owners.
        for (NSUInteger index = 0; index < domain->_capacity; index++) {
            CjguiImageSession session = domain->_scene.sessionAt(domain, index);
            if (session.token) domain->_scene.visitNodes(domain, session, CjguiImageNodesPreparing, addKey);
        }
    }
    [keys addObjectsFromArray:domain.loaders.allKeys];
    [keys addObjectsFromArray:domain.pendingKeys];
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        if (resource.transferPreparationCount > 0 || resource.candidateLeaseCount > 0) {
            [keys addObject:resource.cacheKey];
        }
    }
    return keys;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPruneComposableImageTextureCache(CJGuiInternalComposableImageResourceDomain *domain,
                                                   BOOL preserveSceneReferences) {
    if (!domain || domain.destroyed) return;
    NSMutableSet<NSString *> *protectedKeys = CjguiComposableImageProtectedKeys(domain, preserveSceneReferences);
    NSUInteger totalBytes = 0;
    for (id<MTLTexture> texture in domain.textureCache.allValues) {
        NSUInteger bytes = CjguiComposableImageTextureBytes(texture);
        totalBytes = bytes > NSUIntegerMax - totalBytes ? NSUIntegerMax : totalBytes + bytes;
    }
    while (domain.textureCache.count > CjguiComposableImageTextureCacheCapacity ||
           totalBytes > CjguiComposableImageTextureCacheByteCapacity) {
        NSString *victim = nil;
        uint64_t oldest = UINT64_MAX;
        for (NSString *key in domain.textureCache) {
            if ([protectedKeys containsObject:key]) continue;
            CJGuiInternalComposableImageResource *resource = domain.resources[key];
            uint64_t access = resource ? resource.lastAccess : 0;
            if (!victim || access < oldest) { victim = key; oldest = access; }
        }
        if (!victim) break;
        id<MTLTexture> texture = domain.textureCache[victim];
        NSUInteger bytes = CjguiComposableImageTextureBytes(texture);
        [domain.textureCache removeObjectForKey:victim];
        CJGuiInternalComposableImageResource *resource = domain.resources[victim];
        if (resource) { resource.texture = nil; resource.state = CjguiComposableImageResourceUnrequested; }
        totalBytes = bytes > totalBytes ? 0 : totalBytes - bytes;
    }
    while (domain.resources.count > CjguiComposableImageRecordCapacity) {
        NSString *victim = nil;
        uint64_t oldest = UINT64_MAX;
        for (NSString *key in domain.resources) {
            if ([protectedKeys containsObject:key] || domain.textureCache[key]) continue;
            CJGuiInternalComposableImageResource *resource = domain.resources[key];
            if (!victim || resource.lastAccess < oldest) { victim = key; oldest = resource.lastAccess; }
        }
        if (!victim) break;
        [domain.resources removeObjectForKey:victim];
    }
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiStartNextComposableImageLoads(CJGuiInternalComposableImageResourceDomain *domain);

static void CjguiEnqueueComposableImageResource(CJGuiInternalComposableImageResourceDomain *domain,
                                                 CJGuiInternalComposableImageResource *resource) {
    if (!domain || !resource) return;
    if (domain.pendingKeys.count >= CjguiComposableImagePendingCapacity) {
        resource.state = CjguiComposableImageResourceBusy;
        return;
    }
    if (![domain.pendingKeys containsObject:resource.cacheKey]) [domain.pendingKeys addObject:resource.cacheKey];
    resource.state = CjguiComposableImageResourceLoading;
#ifdef CJGUI_INTERNAL_TESTING
    domain.testPeakPending = (uint32_t)MIN(UINT32_MAX, MAX((NSUInteger)domain.testPeakPending, domain.pendingKeys.count));
#endif
}

static BOOL CjguiComposableImageHasExplicitPreloadForSession(
    CjguiImageSession session, CJGuiInternalComposableImageResource *resource) {
    if (!session.token || !resource) return NO;
    for (CJGuiInternalComposableImageSubscription *requester in resource.requesters) {
        if (requester.sessionToken == session.token &&
            requester.sessionGeneration == session.generation && requester.explicitPreload) {
            return YES;
        }
    }
    return NO;
}

// Promote busy demand from a current/staged scene or an explicit public
// preload in this exact domain.  Scan fixed sessions rather than retaining a
// window from the resource domain; stable slot order bounds progression across
// windows.  Candidate-scoped requesters are reconciled separately at commit
// or rollback, while explicit preloads remain eligible until session close.
static void CjguiPromoteReferencedBusyImageResources(CJGuiInternalComposableImageResourceDomain *domain) {
    if (!domain || domain.pendingKeys.count >= CjguiComposableImagePendingCapacity) return;
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSUInteger index = 0; index < domain->_capacity; index++) {
        CjguiImageSession session = domain->_scene.sessionAt(domain, index);
        if (!session.token) continue;
        CjguiImageNodeVisitor promoteKey = ^BOOL(NSString *key, NSString *contentKey, BOOL isImage) {
            if (key.length == 0 || [seen containsObject:key]) return YES;
            [seen addObject:key];
            CJGuiInternalComposableImageResource *resource = domain.resources[key];
            if (!resource || resource.state != CjguiComposableImageResourceBusy) return YES;
            resource.lastAccess = CjguiComposableImageNextAccess(domain);
            CjguiEnqueueComposableImageResource(domain, resource);
            return domain.pendingKeys.count < CjguiComposableImagePendingCapacity;
        };
        if (!domain->_scene.visitNodes(domain, session, CjguiImageNodesStaged, promoteKey) ||
            !domain->_scene.visitNodes(domain, session, CjguiImageNodesAccepted, promoteKey) ||
            !domain->_scene.visitNodes(domain, session, CjguiImageNodesPreparing, promoteKey)) return;
        // A public prepare may intentionally run before there is a scene node.
        // Once a queued item starts, such overflow requests must not remain
        // permanently busy merely because no current/staged node references
        // them yet. Sort the bounded record keys for deterministic selection.
        NSArray<NSString *> *resourceKeys = [domain.resources.allKeys sortedArrayUsingSelector:@selector(compare:)];
        for (NSString *cacheKey in resourceKeys) {
            if ([seen containsObject:cacheKey]) continue;
            CJGuiInternalComposableImageResource *resource = domain.resources[cacheKey];
            if (!resource || resource.state != CjguiComposableImageResourceBusy ||
                !CjguiComposableImageHasExplicitPreloadForSession(session, resource)) continue;
            [seen addObject:cacheKey];
            resource.lastAccess = CjguiComposableImageNextAccess(domain);
            CjguiEnqueueComposableImageResource(domain, resource);
            if (domain.pendingKeys.count >= CjguiComposableImagePendingCapacity) return;
        }
    }
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainRemoveSubscriptions(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session) {
    // Cleanup also runs after the batch has marked all sessions terminal.
    if (!domain || session.token == 0) return;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        [resource.subscribers removeObjectsAtIndexes:[resource.subscribers indexesOfObjectsPassingTest:
            ^BOOL(CJGuiInternalComposableImageSubscription *subscriber, NSUInteger index, BOOL *stop) {
                (void)index; (void)stop;
                return subscriber.sessionToken == session.token &&
                    subscriber.sessionGeneration == session.generation;
            }]];
        [resource.requesters removeObjectsAtIndexes:[resource.requesters indexesOfObjectsPassingTest:
            ^BOOL(CJGuiInternalComposableImageSubscription *requester, NSUInteger index, BOOL *stop) {
                (void)index; (void)stop;
                return requester.sessionToken == session.token &&
                    requester.sessionGeneration == session.generation;
            }]];
    }
}

// Rebuild one session's scene-owned demand from its accepted native scene.
// Candidate-scoped requesters are cleared with subscribers, but an explicit
// public preload remains live until its owning session closes.  Do not call
// this from configure/set, where staged candidate nodes have not yet crossed
// the native acceptance boundary.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainRestoreAcceptedDemand(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session) {
    if (!domain || session.token == 0) return;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        [resource.subscribers removeObjectsAtIndexes:[resource.subscribers indexesOfObjectsPassingTest:
            ^BOOL(CJGuiInternalComposableImageSubscription *subscriber, NSUInteger index, BOOL *stop) {
                (void)index; (void)stop;
                return subscriber.sessionToken == session.token &&
                    subscriber.sessionGeneration == session.generation;
            }]];
        [resource.requesters removeObjectsAtIndexes:[resource.requesters indexesOfObjectsPassingTest:
            ^BOOL(CJGuiInternalComposableImageSubscription *requester, NSUInteger index, BOOL *stop) {
                (void)index; (void)stop;
                return requester.sessionToken == session.token &&
                    requester.sessionGeneration == session.generation &&
                    !requester.explicitPreload;
            }]];
    }
    __block BOOL needsReadyTextureRebind = NO;
    domain->_scene.visitNodes(domain, session, CjguiImageNodesAccepted,
        ^BOOL(NSString *key, NSString *contentKey, BOOL isImage) {
            if (!isImage || key.length == 0) return YES;
            CJGuiInternalComposableImageResource *resource = domain.resources[key];
            if (resource) {
                CjguiSubscribeComposableImageResource(session, resource);
                CjguiRequestComposableImageResource(session, resource, NO);
                // Completion can precede the accepted scene's subscription.
                // Signal once while the accepted image still lacks its texture.
                if (resource.state == CjguiComposableImageResourceReady &&
                    ![contentKey isEqualToString:key]) needsReadyTextureRebind = YES;
            }
            return YES;
        });
    if (needsReadyTextureRebind) domain->_scene.completed(domain, session, nil);
    CjguiStartNextComposableImageLoads(domain);
}

static void CjguiNotifyComposableImageSubscribers(CJGuiInternalComposableImageResourceDomain *domain,
                                                  CJGuiInternalComposableImageResource *resource) {
    if (!domain || !resource) return;
    BOOL pendingPreparation = NO;
    for (NSInteger index = (NSInteger)resource.subscribers.count - 1; index >= 0; index--) {
        CJGuiInternalComposableImageSubscription *subscriber = resource.subscribers[(NSUInteger)index];
        CjguiImageSession session = {subscriber.sessionToken, subscriber.sessionGeneration};
        if (!(domain->_scene.sessionState(domain, session) & CjguiImageSessionLive)) {
            [resource.subscribers removeObjectAtIndex:(NSUInteger)index];
            continue;
        }
        if (domain->_scene.completed(domain, session, resource.cacheKey)) pendingPreparation = YES;
    }
    if (pendingPreparation) domain->_scene.notifyWork();
}

static CjguiImageSession CjguiComposableImageLiveLaunchSession(
    CJGuiInternalComposableImageResourceDomain *domain, CJGuiInternalComposableImageResource *resource) {
    if (!domain || !resource) return (CjguiImageSession){0};
    for (NSInteger index = (NSInteger)resource.requesters.count - 1; index >= 0; index--) {
        CJGuiInternalComposableImageSubscription *requester = resource.requesters[(NSUInteger)index];
        CjguiImageSession session = {requester.sessionToken, requester.sessionGeneration};
        uint32_t state = domain->_scene.sessionState(domain, session);
        if (!(state & CjguiImageSessionLive)) {
            [resource.requesters removeObjectAtIndex:(NSUInteger)index];
            continue;
        }
        if (!(state & CjguiImageSessionLaunchHeld)) return session;
    }
    return (CjguiImageSession){0};
}

// A held test gate pauses an otherwise live requester; it is not equivalent to
// the requester having gone away.  Keep this check separate from launch
// selection so an unstarted orphan can be removed without cancelling a live,
// deliberately paused request.
static BOOL CjguiComposableImageHasLiveRequester(
    CJGuiInternalComposableImageResourceDomain *domain, CJGuiInternalComposableImageResource *resource) {
    if (!domain || !resource) return NO;
    BOOL hasLiveRequester = NO;
    for (NSInteger index = (NSInteger)resource.requesters.count - 1; index >= 0; index--) {
        CJGuiInternalComposableImageSubscription *requester = resource.requesters[(NSUInteger)index];
        CjguiImageSession session = {requester.sessionToken, requester.sessionGeneration};
        if (!(domain->_scene.sessionState(domain, session) & CjguiImageSessionLive)) {
            [resource.requesters removeObjectAtIndex:(NSUInteger)index];
            continue;
        }
        hasLiveRequester = YES;
    }
    return hasLiveRequester;
}

static void CjguiCompleteComposableImageLoad(CJGuiInternalComposableImageResourceDomain *domain,
                                             CJGuiInternalComposableImageResource *resource,
                                             uint64_t loadGeneration, id<MTLTexture> texture, NSError *error) {
    if (!domain || domain.destroyed || !resource || resource.loadGeneration != loadGeneration ||
        domain.resources[resource.cacheKey] != resource) return;
    [domain.loaders removeObjectForKey:resource.cacheKey];
    if (!CjguiComposableImageHasLiveRequester(domain, resource) &&
        !domain->_scene.boundTexture(domain, resource.cacheKey)) {
        // The owning candidate was cancelled after the loader started. Its
        // callback settles the attempt, but cannot publish an orphan texture
        // or advance any accepted window's completion epoch.
        resource.texture = nil;
        resource.encodedData = nil;
        [domain.textureCache removeObjectForKey:resource.cacheKey];
        [domain.resources removeObjectForKey:resource.cacheKey];
        CjguiStartNextComposableImageLoads(domain);
        return;
    }
    if (resource.state != CjguiComposableImageResourceLoading) {
        CjguiStartNextComposableImageLoads(domain);
        return;
    }
    CjguiImageSession launchSession = {resource.loadSessionToken, resource.loadSessionGeneration};
#ifdef CJGUI_INTERNAL_TESTING
    if (resource.launchMicros > 0 && domain->_scene.testClockMicros() >= resource.launchMicros) {
        uint64_t elapsed = domain->_scene.testClockMicros() - resource.launchMicros;
        domain->_scene.record(domain, launchSession, CjguiImageWorkAsyncTime, elapsed);
        domain.testAsyncTotalMicros += UINT64_MAX - domain.testAsyncTotalMicros < elapsed ? 0 : elapsed;
    }
#endif
    resource.lastAccess = CjguiComposableImageNextAccess(domain);
    if (texture) {
        [domain.textureLedger addObject:texture];
        resource.texture = texture;
        resource.state = CjguiComposableImageResourceReady;
        domain.textureCache[resource.cacheKey] = texture;
        domain->_scene.record(domain, launchSession, CjguiImageWorkDecoded, 0);
#ifdef CJGUI_INTERNAL_TESTING
        if (domain.testActualDecodeCount < UINT64_MAX) domain.testActualDecodeCount += 1;
#endif
        NSLog(@"cjgui: composable image preparation ready path=%@", resource.resolvedPath);
    } else {
        resource.texture = nil;
        resource.state = CjguiComposableImageResourceFailed;
        NSLog(@"cjgui: composable image texture load failed path=%@ error=%@", resource.resolvedPath, error);
    }
    CjguiNotifyComposableImageSubscribers(domain, resource);
    CjguiPruneComposableImageTextureCache(domain, YES);
    CjguiStartNextComposableImageLoads(domain);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiStartNextComposableImageLoads(CJGuiInternalComposableImageResourceDomain *domain) {
    if (!domain || domain.destroyed || !domain.device) return;
    CjguiPromoteReferencedBusyImageResources(domain);
    while (domain.loaders.count < CjguiComposableImageInFlightCapacity && domain.pendingKeys.count > 0) {
        CJGuiInternalComposableImageResource *resource = nil;
        CjguiImageSession launchSession = {0};
        NSUInteger pendingCount = domain.pendingKeys.count;
        while (pendingCount-- > 0) {
            NSString *cacheKey = domain.pendingKeys.firstObject;
            [domain.pendingKeys removeObjectAtIndex:0];
            CJGuiInternalComposableImageResource *candidate = domain.resources[cacheKey];
            if (!candidate || candidate.state != CjguiComposableImageResourceLoading || domain.loaders[cacheKey]) continue;
            CjguiImageSession candidateSession = CjguiComposableImageLiveLaunchSession(domain, candidate);
            if (!candidateSession.token) {
                if (!CjguiComposableImageHasLiveRequester(domain, candidate)) {
                    // No native loader has been started for this record.  Its
                    // owner closed before launch, so release the queue slot and
                    // record rather than treating a full queue as live demand.
                    candidate.state = CjguiComposableImageResourceUnrequested;
                    candidate.loadSessionToken = 0;
                    candidate.loadSessionGeneration = 0;
                    [domain.resources removeObjectForKey:cacheKey];
                    continue;
                }
                [domain.pendingKeys addObject:cacheKey];
                continue;
            }
            resource = candidate;
            launchSession = candidateSession;
            break;
        }
        if (!resource || !launchSession.token) break;
        MTKTextureLoader *loader = [[MTKTextureLoader alloc] initWithDevice:domain.device];
        if (!loader) {
            resource.state = CjguiComposableImageResourceFailed;
            CjguiNotifyComposableImageSubscribers(domain, resource);
            continue;
        }
        if (resource.loadGeneration < UINT64_MAX) resource.loadGeneration += 1;
        if (resource.loadGeneration == 0) resource.loadGeneration = 1;
        const uint64_t loadGeneration = resource.loadGeneration;
        resource.loadSessionToken = launchSession.token;
        resource.loadSessionGeneration = launchSession.generation;
        domain.loaders[resource.cacheKey] = loader;
        if (domain.imageDecodeStartCount < UINT64_MAX) domain.imageDecodeStartCount += 1;
        domain->_scene.record(domain, launchSession, CjguiImageWorkDecodeStart, 0);
#ifdef CJGUI_INTERNAL_TESTING
        resource.launchMicros = domain->_scene.testClockMicros();

        domain.testActualLoadCount += domain.testActualLoadCount < UINT64_MAX ? 1 : 0;
        domain.testPeakInFlight = (uint32_t)MIN(UINT32_MAX, MAX((NSUInteger)domain.testPeakInFlight, domain.loaders.count));
        domain->_scene.record(domain, launchSession, CjguiImageWorkAsyncLaunch, domain.loaders.count);
#endif
        NSLog(@"cjgui: composable image preparation started path=%@", resource.resolvedPath);
        void (^completed)(id<MTLTexture>, NSError *) = ^(id<MTLTexture> texture, NSError *error) {
            CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopDefaultMode, ^{
                CjguiCompleteComposableImageLoad(domain, resource, loadGeneration, texture, error);
            });
            CFRunLoopWakeUp(CFRunLoopGetMain());
        };
        NSDictionary *options = @{ MTKTextureLoaderOptionSRGB: @NO,
                                   MTKTextureLoaderOptionGenerateMipmaps: @NO };
        if (resource.encodedData) {
            // The resource and callback both retain the immutable encoded
            // bytes until this started load completes, including after close.
            [loader newTextureWithData:resource.encodedData options:options completionHandler:completed];
        } else {
            NSURL *url = [NSURL fileURLWithPath:resource.resolvedPath];
            [loader newTextureWithContentsOfURL:url options:options completionHandler:completed];
        }
    }
    CjguiPromoteReferencedBusyImageResources(domain);
}

CJGUI_MACOS_NATIVE_PRIVATE uint32_t CjguiImageDomainPrepareResource(CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
                                                          NSString *resourcePath, NSString *resourceId,
                                                          uint64_t resourceVersion, NSData *encodedData,
                                                          BOOL retriesFailed,
                                                          BOOL explicitPreload,
                                                          NSString **outCacheKey) {
    if (outCacheKey) *outCacheKey = nil;
    if (!domain || !session.token) return CjguiComposableImageResourceFailed;
    NSString *resolved = nil;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t resolveStarted = domain->_scene.testClockMicros();
#endif
    NSString *cacheKey = CjguiComposableImageCacheKey(resourcePath, resourceId, resourceVersion, &resolved);
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t resolveElapsed = domain->_scene.testClockMicros() - resolveStarted;
    domain->_scene.record(domain, session, CjguiImageWorkResolveTime, resolveElapsed);
    domain.testPathResolveMicros += UINT64_MAX - domain.testPathResolveMicros < resolveElapsed ? 0 : resolveElapsed;
#endif
    if (!cacheKey) return CjguiComposableImageResourceFailed;
    if (outCacheKey) *outCacheKey = cacheKey;
    CJGuiInternalComposableImageResource *resource = domain.resources[cacheKey];
    id<MTLTexture> cached = domain.textureCache[cacheKey] ?: resource.texture;
    if (!resource) {
        resource = [[CJGuiInternalComposableImageResource alloc] init];
        resource.cacheKey = cacheKey;
        resource.resolvedPath = resolved;
        resource.encodedData = [encodedData copy];
        domain.resources[cacheKey] = resource;
    } else if (encodedData && resource.encodedData && ![resource.encodedData isEqualToData:encodedData]) {
        return CjguiComposableImageResourceFailed;
    } else if (encodedData && !resource.encodedData) {
        resource.encodedData = [encodedData copy];
    }
    if ([resourcePath hasPrefix:@"cjgui-transfer:"] && !resource.encodedData) {
        return CjguiComposableImageResourceFailed;
    }
    CjguiRequestComposableImageResource(session, resource, explicitPreload);
    if (cached) {
        domain.textureCache[cacheKey] = cached;
        resource.texture = cached;
        resource.state = CjguiComposableImageResourceReady;
        resource.lastAccess = CjguiComposableImageNextAccess(domain);
#ifdef CJGUI_INTERNAL_TESTING
        domain->_scene.record(domain, session, CjguiImageWorkCacheHit, 0);
        if (domain.testCacheHitCount < UINT64_MAX) domain.testCacheHitCount += 1;
#endif
        return resource.state;
    }
    id<MTLTexture> boundTexture = domain->_scene.boundTexture(domain, cacheKey);
    if (boundTexture) {
        resource.texture = nil;
        resource.state = CjguiComposableImageResourceReady;
        resource.lastAccess = CjguiComposableImageNextAccess(domain);
        return resource.state;
    }
    // A transfer-origin image is only decoded by the synchronous bounded
    // admission path. The generic asynchronous loader has no PNG budget gate.
    if ([resourcePath hasPrefix:@"cjgui-transfer:"]) {
        resource.state = CjguiComposableImageResourceFailed;
        return resource.state;
    }
    // A resource marked Ready whose texture is no longer reachable (cache
    // eviction race, or the borrowing session that supplied the bound texture
    // was destroyed) must not keep answering Ready forever: the caller would
    // keep an empty accepted texture and re-arm a completion on every commit.
    // Re-request the exact same key instead of inventing a texture or state.
    if (resource.state == CjguiComposableImageResourceReady && !cached && !resource.texture &&
        !domain.textureCache[cacheKey]) {
        resource.state = CjguiComposableImageResourceUnrequested;
    }
    resource.lastAccess = CjguiComposableImageNextAccess(domain);
    if (resource.state == CjguiComposableImageResourceUnrequested ||
        resource.state == CjguiComposableImageResourceBusy ||
        (retriesFailed && resource.state == CjguiComposableImageResourceFailed)) {
        CjguiEnqueueComposableImageResource(domain, resource);
    }
    CjguiStartNextComposableImageLoads(domain);
    CjguiPruneComposableImageTextureCache(domain, NO);
    return resource.state;
}

CJGUI_MACOS_NATIVE_PRIVATE id<MTLTexture> CjguiImageDomainTexture(CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
                                                  NSString *resourcePath, NSString *resourceId,
                                                  uint64_t resourceVersion, NSData *encodedData,
                                                  NSString **outCacheKey,
                                                  uint32_t *outState) {
    NSString *cacheKey = nil;
    uint32_t state = CjguiImageDomainPrepareResource(domain, session, resourcePath, resourceId,
                                                               resourceVersion, encodedData, NO, NO, &cacheKey);
    if (outState) *outState = state;
    if (outCacheKey) *outCacheKey = cacheKey;
    if (!cacheKey || state != CjguiComposableImageResourceReady) return nil;
    return domain.textureCache[cacheKey] ?: domain.resources[cacheKey].texture ?:
        domain->_scene.boundTexture(domain, cacheKey);
}

// Count actual live allocations, not the number of strong references. The
// weak table does not itself extend a texture's lifetime. In particular, a
// texture in the cache, two scene nodes and an in-flight command is charged
// once; an evicted but still submitted generation remains charged.
static NSUInteger CjguiComposableImageConservativeLiveBytes(
    CJGuiInternalComposableImageResourceDomain *domain) {
    NSUInteger total = 0;
    for (id<MTLTexture> texture in domain.textureLedger) {
        NSUInteger bytes = CjguiComposableImageTextureBytes(texture);
        if (bytes > NSUIntegerMax - total) return NSUIntegerMax;
        total += bytes;
    }
    return total;
}

// Make room before allocating a PNG texture or record. Cache ownership is
// reclaimable; scene, preparation and GPU owners are not. Recount the weak
// allocation ledger after every actual eviction so a submitted old generation
// cannot be credited as free merely because its cache key was removed.
static BOOL CjguiReclaimComposablePngHeadroom(
    CJGuiInternalComposableImageResourceDomain *domain, NSString *incomingKey,
    NSUInteger incomingEncodedBytes, NSUInteger incomingTextureBytes) {
    if (!domain || incomingEncodedBytes > 8u * 1024u * 1024u ||
        incomingTextureBytes > CjguiComposableImageTextureCacheByteCapacity) return NO;
    NSMutableSet<NSString *> *protected = CjguiComposableImageProtectedKeys(domain, YES);
    if (incomingKey) [protected addObject:incomingKey];
    for (NSUInteger attempt = 0; attempt <= CjguiComposableImageRecordCapacity +
         CjguiComposableImageTextureCacheCapacity; attempt++) {
        NSUInteger encoded = 0;
        for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
            if ([resource.cacheKey isEqualToString:incomingKey]) continue;
            if (resource.encodedData.length > NSUIntegerMax - encoded) return NO;
            encoded += resource.encodedData.length;
        }
        NSUInteger live = CjguiComposableImageConservativeLiveBytes(domain);
        BOOL slotFits = domain.resources[incomingKey] != nil ||
            domain.resources.count < CjguiComposableImageRecordCapacity;
        if (slotFits && encoded <= 8u * 1024u * 1024u - incomingEncodedBytes &&
            live <= CjguiComposableImageTextureCacheByteCapacity - incomingTextureBytes) return YES;
        NSString *victim = nil;
        uint64_t oldest = UINT64_MAX;
        for (NSString *key in domain.resources) {
            if ([protected containsObject:key]) continue;
            CJGuiInternalComposableImageResource *candidate = domain.resources[key];
            if (!victim || candidate.lastAccess < oldest) {
                victim = key;
                oldest = candidate.lastAccess;
            }
        }
        if (!victim) {
            for (NSString *key in domain.textureCache) {
                if (![protected containsObject:key]) { victim = key; break; }
            }
        }
        if (!victim) return NO;
        CJGuiInternalComposableImageResource *retired = domain.resources[victim];
        retired.texture = nil;
        retired.encodedData = nil;
        [domain.textureCache removeObjectForKey:victim];
        [domain.resources removeObjectForKey:victim];
    }
    return NO;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiImageDomainPrepareTransfer(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    const char *resourceIdentity, const uint8_t *bytes, uint32_t length,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outDecodeMicros) {
    if (!outWidth || !outHeight || !outDecodeMicros) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outWidth = 0; *outHeight = 0; *outDecodeMicros = 0;
    if (!session.token) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSString *identity = resourceIdentity ? [NSString stringWithUTF8String:resourceIdentity] : nil;
    if (!identity || ![identity hasPrefix:@"cjgui-transfer:"] || identity.length > 96) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    uint32_t width = 0, height = 0;
    CjguiInternalRendererStatus valid = CjguiValidateComposableTransferPng(bytes, length, &width, &height);
    if (valid != CJGUI_INTERNAL_RENDERER_OK) return valid;
    if (!domain) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    NSString *resolved = nil;
    NSString *key = CjguiComposableImageCacheKey(identity, identity, 0, &resolved);
    if (!key) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    CJGuiInternalComposableImageResource *existing = domain.resources[key];
    if (existing && existing.encodedData &&
        (existing.encodedData.length != length ||
         memcmp(existing.encodedData.bytes, bytes, length) != 0)) {
        return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    }
    id<MTLTexture> texture = domain.textureCache[key] ?: existing.texture ?:
        domain->_scene.boundTexture(domain, key);
    BOOL cacheHit = texture && texture.width == width && texture.height == height;
    CjguiPruneComposableImageTextureCache(domain, YES);
    // Prune may have retired an evictable cache-hit record while this call
    // still holds its texture locally. Do not increment a detached record:
    // finish must find the exact newly admitted resource in this domain.
    if (existing && domain.resources[key] != existing) existing = nil;
    if (domain->_scene.traceEnabled()) {
        NSLog(@"cjgui: PNG admission identity=%@ records=%lu textures=%lu encoded=%lu pixels=%ux%u",
              identity, (unsigned long)domain.resources.count,
              (unsigned long)domain.textureCache.count, (unsigned long)length, width, height);
    }
    NSUInteger budgetedTextureBytes = cacheHit ? 0 : (NSUInteger)width * (NSUInteger)height * 4u;
    if (!CjguiReclaimComposablePngHeadroom(domain, key, length, budgetedTextureBytes)) {
        return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED;
    }
    if (existing) {
        CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(existing, session, 0, NO);
        if ((hold && hold.preparationCount >= 128) ||
            (!hold && existing.transferHolds.count >= domain->_capacity)) {
            return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED;
        }
    }
    // The queue owns the first bounded copy. Do not create the retained image
    // record's second copy until both its encoded and decoded budgets fit.
    NSData *data = [NSData dataWithBytes:bytes length:length];
    if (!data) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (cacheHit) {
        if (!existing) {
            existing = [[CJGuiInternalComposableImageResource alloc] init];
            if (!existing) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            existing.cacheKey = key;
            existing.resolvedPath = resolved;
            domain.resources[key] = existing;
        }
        existing.encodedData = data;
        existing.texture = texture;
        existing.state = CjguiComposableImageResourceReady;
        existing.lastAccess = CjguiComposableImageNextAccess(domain);
        CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(existing, session, domain->_capacity, YES);
        if (!hold) return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED;
        hold.preparationCount += 1;
        CjguiUpdateComposableTransferHoldCounts(existing);
        domain.textureCache[key] = texture;
        [domain.textureLedger addObject:texture];
        *outWidth = width; *outHeight = height;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    MTKTextureLoader *loader = [[MTKTextureLoader alloc] initWithDevice:domain.device];
    if (!loader) return CJGUI_INTERNAL_RENDERER_PNG_DECODE_FAILED;
    if (domain.imageDecodeStartCount < UINT64_MAX) domain.imageDecodeStartCount += 1;
    domain->_scene.record(domain, session, CjguiImageWorkDecodeStart, 0);
    NSError *error = nil;
    uint64_t started = (uint64_t)(CACurrentMediaTime() * 1000000.0);
    texture = [loader newTextureWithData:data options:@{ MTKTextureLoaderOptionSRGB: @NO,
        MTKTextureLoaderOptionGenerateMipmaps: @NO } error:&error];
    uint64_t ended = (uint64_t)(CACurrentMediaTime() * 1000000.0);
    *outDecodeMicros = ended >= started ? ended - started : 0;
    if (!texture || texture.width != width || texture.height != height ||
        (texture.pixelFormat != MTLPixelFormatRGBA8Unorm && texture.pixelFormat != MTLPixelFormatBGRA8Unorm)) {
        NSLog(@"cjgui: PNG transfer decode rejected error=%@", error);
        return CJGUI_INTERNAL_RENDERER_PNG_DECODE_FAILED;
    }
    [domain.textureLedger addObject:texture];
    CJGuiInternalComposableImageResource *resource = existing;
    if (!resource) {
        resource = [[CJGuiInternalComposableImageResource alloc] init];
        if (!resource) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        resource.cacheKey = key;
        resource.resolvedPath = resolved;
        domain.resources[key] = resource;
    }
    resource.encodedData = data;
    resource.texture = texture;
    resource.state = CjguiComposableImageResourceReady;
    resource.lastAccess = CjguiComposableImageNextAccess(domain);
    CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, domain->_capacity, YES);
    if (!hold) return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED;
    hold.preparationCount += 1;
    CjguiUpdateComposableTransferHoldCounts(resource);
    domain.textureCache[key] = texture;
    *outWidth = width; *outHeight = height;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiPruneUnreferencedComposableTransferResources(
    CJGuiInternalComposableImageResourceDomain *domain) {
    if (!domain || domain.destroyed) return;
    NSMutableSet<NSString *> *protected = CjguiComposableImageProtectedKeys(domain, YES);
    for (NSString *key in [domain.resources.allKeys copy]) {
        if (![key hasPrefix:@"cjgui-transfer:"] || [protected containsObject:key]) continue;
        CJGuiInternalComposableImageResource *resource = domain.resources[key];
        resource.texture = nil;
        resource.encodedData = nil;
        [domain.textureCache removeObjectForKey:key];
        [domain.resources removeObjectForKey:key];
    }
    CjguiPruneComposableImageTextureCache(domain, YES);
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiImageDomainFinishTransfer(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session,
    const char *resourceIdentity, uint8_t accepted) {
    NSString *identity = resourceIdentity ? [NSString stringWithUTF8String:resourceIdentity] : nil;
    NSString *key = CjguiComposableImageCacheKey(identity, identity, 0, NULL);
    CJGuiInternalComposableImageResource *resource = domain.resources[key];
    CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, 0, NO);
    if (!hold || hold.preparationCount == 0) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    hold.preparationCount -= 1;
    if (accepted) {
        // The accepted candidate's node is staged by the application's NEXT
        // scene, which does not exist yet. Keep the decoded texture alive
        // through that handoff instead of returning it to a cache that can
        // evict it immediately (the 9th image under a full 8-entry cache).
#ifdef CJGUI_INTERNAL_TESTING
        if (gCjguiPngCandidateLeaseEnabled)
#endif
        CjguiGrantComposableImageCandidateLease(session, resource);
    }
    CjguiUpdateComposableTransferHoldCounts(resource);
    if (!accepted && resource.transferPreparationCount == 0 && resource.candidateLeaseCount == 0 &&
        !domain->_scene.boundTexture(domain, key)) {
        [domain.textureCache removeObjectForKey:key];
        [domain.resources removeObjectForKey:key];
    }
    CjguiPruneComposableImageTextureCache(domain, YES);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CJGUI_MACOS_NATIVE_PRIVATE CJGuiInternalComposableImageResourceDomain *CjguiImageDomainCreate(
    id<MTLDevice> device, NSUInteger capacity, CjguiImageSceneHooks scene) {
    return [[CJGuiInternalComposableImageResourceDomain alloc] initWithDevice:device capacity:capacity scene:scene];
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainRetainSession(CJGuiInternalComposableImageResourceDomain *domain) {
    domain.sessionCount += 1;
}
static char CJGuiImageDomainsAssociationKey;

static NSMutableArray<CJGuiInternalComposableImageResourceDomain *> *CjguiComposableImageDomains(
    NSApplication *app, BOOL createIfMissing) {
    if (!app) return nil;
    NSMutableArray<CJGuiInternalComposableImageResourceDomain *> *domains =
        objc_getAssociatedObject(app, &CJGuiImageDomainsAssociationKey);
    if (!domains && createIfMissing) {
        domains = [NSMutableArray array];
        objc_setAssociatedObject(app, &CJGuiImageDomainsAssociationKey, domains, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return domains;
}

CJGUI_MACOS_NATIVE_PRIVATE CJGuiInternalComposableImageResourceDomain *CjguiImageDomainAcquire(
    NSApplication *app, id<MTLDevice> device, NSUInteger capacity, CjguiImageSceneHooks hooks) {
    if (!app || !device) return nil;
    NSMutableArray<CJGuiInternalComposableImageResourceDomain *> *domains = CjguiComposableImageDomains(app, YES);
    for (CJGuiInternalComposableImageResourceDomain *domain in domains) {
        if (!domain.destroyed && domain.device == device) return domain;
    }
    // Each domain needs at least one fixed table session, so this cannot grow
    // beyond the pre-existing native capacity even if a future host offers
    // multiple Metal devices.
    if (domains.count >= capacity) return nil;
    CJGuiInternalComposableImageResourceDomain *domain =
        CjguiImageDomainCreate(device, capacity, hooks);
    if (domain) [domains addObject:domain];
    return domain;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainReleaseSession(
    CJGuiInternalComposableImageResourceDomain *domain, NSApplication *app) {
    if (!domain || !app) return;
    if (domain.sessionCount > 0) domain.sessionCount -= 1;
    if (domain.sessionCount != 0) return;
    // Removing subscriptions is distinct from cancellation: MetalKit may
    // finish underlying work, but its captured domain sees `destroyed` and
    // cannot resurrect any closed session or publish a completion epoch.
    domain.destroyed = YES;
    [domain.textureCache removeAllObjects];
    [domain.resources removeAllObjects];
    [domain.loaders removeAllObjects];
    [domain.pendingKeys removeAllObjects];
    NSMutableArray<CJGuiInternalComposableImageResourceDomain *> *domains = CjguiComposableImageDomains(app, NO);
    [domains removeObjectIdenticalTo:domain];
    if (domains.count == 0) {
        objc_setAssociatedObject(app, &CJGuiImageDomainsAssociationKey, nil, OBJC_ASSOCIATION_ASSIGN);
    }
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiImageDomainSubscribe(
    CJGuiInternalComposableImageResourceDomain *domain, CjguiImageSession session, NSString *key) {
    CjguiSubscribeComposableImageResource(session, domain.resources[key]);
}

CJGUI_MACOS_NATIVE_PRIVATE uint32_t CjguiImageDomainState(
    CJGuiInternalComposableImageResourceDomain *domain, NSString *key) {
    CJGuiInternalComposableImageResource *resource = domain.resources[key];
    if (domain.textureCache[key] || domain->_scene.boundTexture(domain, key)) {
        if (resource) resource.lastAccess = CjguiComposableImageNextAccess(domain);
        return CjguiComposableImageResourceReady;
    }
    if (resource) resource.lastAccess = CjguiComposableImageNextAccess(domain);
    return resource.state;
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiImageDomainCacheBytes(CJGuiInternalComposableImageResourceDomain *domain) {
    uint64_t bytes = 0;
    for (id<MTLTexture> texture in domain.textureCache.allValues) {
        uint64_t length = CjguiComposableImageTextureBytes(texture);
        bytes = length > UINT64_MAX - bytes ? UINT64_MAX : bytes + length;
    }
    return bytes;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiImageDomainObservation CjguiImageDomainObserve(
    CJGuiInternalComposableImageResourceDomain *domain) {
    CjguiImageDomainObservation result = {
        .cacheEntries = domain.textureCache.count,
        .cacheBytes = CjguiImageDomainCacheBytes(domain),
        .cacheByteCapacity = CjguiComposableImageTextureCacheByteCapacity,
        .inFlight = domain.loaders.count,
        .pending = domain.pendingKeys.count,
        .sessionCount = domain.sessionCount,
        .resourceRecords = domain.resources.count,
        .decodeStarts = domain.imageDecodeStartCount,
    };
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        result.subscriberRecords += resource.subscribers.count;
        for (CJGuiInternalComposableImageSubscription *subscriber in resource.subscribers) {
            CjguiImageSession session = {subscriber.sessionToken, subscriber.sessionGeneration};
            if (domain->_scene.sessionState(domain, session) & CjguiImageSessionLive) result.liveSubscribers++;
        }
    }
    // The caller's observation pool bounds this snapshot of weak entries.
    NSArray<id<MTLTexture>> *allocations = domain.textureLedger.allObjects;
    result.liveAllocations = allocations.count;
    for (id<MTLTexture> texture in allocations)
        result.liveBytes += CjguiComposableImageTextureBytes(texture);
    return result;
}

#ifdef CJGUI_INTERNAL_TESTING
CJGUI_MACOS_NATIVE_PRIVATE CjguiImageDomainTestingObservation CjguiImageDomainObserveTesting(
    CJGuiInternalComposableImageResourceDomain *domain, BOOL pruneSubscribers) {
    CjguiImageDomainTestingObservation result = {
        .cacheEntries = domain.textureCache.count,
        .cacheBytes = CjguiImageDomainCacheBytes(domain),
        .pathResolveMicros = domain.testPathResolveMicros,
        .cacheHits = domain.testCacheHitCount,
        .asyncLaunches = domain.testActualLoadCount,
        .asyncMicros = domain.testAsyncTotalMicros,
        .peakInFlight = domain.testPeakInFlight,
        .peakPending = domain.testPeakPending,
        .decodeStarts = domain.imageDecodeStartCount,
        .inFlight = domain.loaders.count,
        .pending = domain.pendingKeys.count,
        .decodes = domain.testActualDecodeCount,
        .sessionCount = domain.sessionCount,
        .resourceRecords = domain.resources.count,
    };
    if (!pruneSubscribers) return result;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        for (NSInteger index = (NSInteger)resource.subscribers.count - 1; index >= 0; index--) {
            CJGuiInternalComposableImageSubscription *subscriber = resource.subscribers[(NSUInteger)index];
            CjguiImageSession session = {subscriber.sessionToken, subscriber.sessionGeneration};
            if (domain->_scene.sessionState(domain, session) & CjguiImageSessionLive)
                result.subscribers++;
            else
                [resource.subscribers removeObjectAtIndex:(NSUInteger)index];
        }
    }
    return result;
}
#endif
