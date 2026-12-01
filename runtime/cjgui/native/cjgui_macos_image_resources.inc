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
@interface CJGuiInternalComposableImageResourceDomain : NSObject
@property(nonatomic, strong) id<MTLDevice> device;
@property(nonatomic, strong) NSMutableDictionary<NSString *, id<MTLTexture>> *textureCache;
// Allocation ledger, deliberately weak: cache, scene and GPU submissions are
// the strong owners. Repeated references to one texture cost one allocation.
@property(nonatomic, strong) NSHashTable<id<MTLTexture>> *textureLedger;
@property(nonatomic, strong) NSMutableDictionary<NSString *, CJGuiInternalComposableImageResource *> *resources;
@property(nonatomic, strong) NSMutableDictionary<NSString *, MTKTextureLoader *> *loaders;
@property(nonatomic, strong) NSMutableArray<NSString *> *pendingKeys;
@property(nonatomic, assign) uint64_t accessClock;
@property(nonatomic, assign) NSUInteger sessionCount;
@property(nonatomic, assign) BOOL destroyed;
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
- (instancetype)initWithDevice:(id<MTLDevice>)device;
@end

@implementation CJGuiInternalComposableImageResourceDomain
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    self = [super init];
    if (!self || !device) return nil;
    self.device = device;
    self.textureCache = [NSMutableDictionary dictionary];
    self.textureLedger = [NSHashTable hashTableWithOptions:
        NSHashTableWeakMemory | NSHashTableObjectPointerPersonality];
    self.resources = [NSMutableDictionary dictionary];
    self.loaders = [NSMutableDictionary dictionary];
    self.pendingKeys = [NSMutableArray array];
    return self;
}
@end

static NSString *CjguiComposableImageResolvedPath(NSString *resourcePath) {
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

static NSString *CjguiComposableImageCacheKey(NSString *resourcePath, NSString *resourceId,
                                              uint64_t resourceVersion, NSString **outResolved) {
    if (outResolved) *outResolved = nil;
    NSString *resolved = CjguiComposableImageResolvedPath(resourcePath);
    if (!resolved) return nil;
    NSString *logicalId = resourceId.length > 0 ? resourceId : resolved;
    NSString *cacheKey = [NSString stringWithFormat:@"%@\n%llu\n%@", logicalId, resourceVersion, resolved];
    if (outResolved) *outResolved = resolved;
    return cacheKey;
}

// A committed/staged node owns its texture independently of the reusable
// cache. This is the only internal path that may reuse that strong reference;
// callers still receive only scalar resource states across the ABI.
static NSArray<CJGuiInternalComposableSceneNode *> *CjguiPreparationImageNodes(CJGuiInternalSession *session);
void cjgui_internal_renderer_owner_notify_work(void);
static id<MTLTexture> CjguiComposableImageBoundTexture(CJGuiInternalSession *session, NSString *cacheKey) {
    if (!session || cacheKey.length == 0) return nil;
    for (CJGuiInternalComposableSceneNode *node in CjguiPreparationImageNodes(session)) {
        if ([node.imageTextureContentKey isEqualToString:cacheKey] && node.imageTexture) return node.imageTexture;
    }
    for (CJGuiInternalComposableSceneNode *node in session.stagedComposableNodes) {
        if ([node.imageTextureContentKey isEqualToString:cacheKey] && node.imageTexture) return node.imageTexture;
    }
    for (CJGuiInternalComposableSceneNode *node in session.composableNodes) {
        if ([node.imageTextureContentKey isEqualToString:cacheKey] && node.imageTexture) return node.imageTexture;
    }
    return nil;
}

// Reusable-cache eviction removes only the cache's own strong reference. A
// texture retained by a committed/staged node is still a safe application
// domain source for another window on the same device; scanning the fixed
// session table avoids turning that eviction into a duplicate decode.
static id<MTLTexture> CjguiComposableImageDomainBoundTexture(
    CJGuiInternalComposableImageResourceDomain *domain, NSString *cacheKey) {
    if (!domain || cacheKey.length == 0) return nil;
    for (NSUInteger index = 0; index < kCjguiSessionCapacity; index++) {
        CJGuiInternalSession *session = gCjguiSessions[index];
        if (!session || session.destroyed || session.composableImageDomain != domain) continue;
        id<MTLTexture> texture = CjguiComposableImageBoundTexture(session, cacheKey);
        if (texture) return texture;
    }
    return nil;
}

static CJGuiInternalComposableImageResourceDomain *CjguiComposableImageDomainForSession(
    CJGuiInternalSession *session) {
    if (!session || session.destroyed) return nil;
    CJGuiInternalComposableImageResourceDomain *domain = session.composableImageDomain;
    if (!domain || domain.destroyed || domain.device != session.device) return nil;
    return domain;
}

static uint64_t CjguiComposableImageNextAccess(CJGuiInternalComposableImageResourceDomain *domain) {
    if (!domain) return 0;
    if (domain.accessClock < UINT64_MAX) domain.accessClock += 1;
    return domain.accessClock;
}

static void CjguiSubscribeComposableImageResource(CJGuiInternalSession *session,
                                                   CJGuiInternalComposableImageResource *resource) {
    if (!session || session.destroyed || !resource || session.rendererSessionToken == 0) return;
    for (CJGuiInternalComposableImageSubscription *subscriber in resource.subscribers) {
        if (subscriber.sessionToken == session.rendererSessionToken &&
            subscriber.sessionGeneration == session.sessionGeneration) return;
    }
    CJGuiInternalComposableImageSubscription *subscriber = [[CJGuiInternalComposableImageSubscription alloc] init];
    subscriber.sessionToken = session.rendererSessionToken;
    subscriber.sessionGeneration = session.sessionGeneration;
    [resource.subscribers addObject:subscriber];
}

static void CjguiRequestComposableImageResource(CJGuiInternalSession *session,
                                                 CJGuiInternalComposableImageResource *resource,
                                                 BOOL explicitPreload) {
    if (!session || session.destroyed || !resource || session.rendererSessionToken == 0) return;
    for (CJGuiInternalComposableImageSubscription *requester in resource.requesters) {
        if (requester.sessionToken == session.rendererSessionToken &&
            requester.sessionGeneration == session.sessionGeneration) {
            // A later scene request must not downgrade an explicit preload.
            requester.explicitPreload = requester.explicitPreload || explicitPreload;
            return;
        }
    }
    CJGuiInternalComposableImageSubscription *requester = [[CJGuiInternalComposableImageSubscription alloc] init];
    requester.sessionToken = session.rendererSessionToken;
    requester.sessionGeneration = session.sessionGeneration;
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

static BOOL CjguiComposableImageKeyIsReferenced(CJGuiInternalSession *session, NSString *cacheKey) {
    if (!session || cacheKey.length == 0) return NO;
    for (CJGuiInternalComposableSceneNode *node in session.composableNodes) {
        if ([node.imageTextureCacheKey isEqualToString:cacheKey]) return YES;
    }
    return NO;
}

// Does ANY live session on this domain already hold the decoded texture on a
// committed or staged node? Such a node is its own strong owner, so a
// candidate lease has nothing left to protect.
static CJGuiInternalComposableImageTransferHold *CjguiComposableTransferHold(
    CJGuiInternalComposableImageResource *resource, CJGuiInternalSession *session, BOOL create) {
    if (!resource || !session || session.rendererSessionToken == 0) return nil;
    for (CJGuiInternalComposableImageTransferHold *hold in resource.transferHolds) {
        if (hold.sessionToken == session.rendererSessionToken &&
            hold.sessionGeneration == session.sessionGeneration) return hold;
    }
    if (!create || resource.transferHolds.count >= kCjguiSessionCapacity) return nil;
    CJGuiInternalComposableImageTransferHold *hold = [[CJGuiInternalComposableImageTransferHold alloc] init];
    if (!hold) return nil;
    hold.sessionToken = session.rendererSessionToken;
    hold.sessionGeneration = session.sessionGeneration;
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
static void CjguiGrantComposableImageCandidateLease(CJGuiInternalSession *session,
                                                    CJGuiInternalComposableImageResource *resource) {
    CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, NO);
    if (!hold) return;
    hold.candidateLease = YES;
    hold.candidateVersion = 0; // the next configured candidate owns this offer
    CjguiUpdateComposableTransferHoldCounts(resource);
}

// Only the exact candidate's own staged node may take its lease. A second
// window's node, cancellation or close never settles this session's hold.
static void CjguiTakeComposableImageCandidateLease(
    CJGuiInternalComposableImageResourceDomain *domain, CJGuiInternalSession *session,
    NSString *key, id<MTLTexture> texture) {
    if (!domain || !session || !texture || key.length == 0) return;
    CJGuiInternalComposableImageResource *resource = domain.resources[key];
    CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, NO);
    if (!hold || !hold.candidateLease || !resource.texture || resource.texture != texture) return;
    if (hold.candidateVersion != 0 && hold.candidateVersion != session.stagedComposableSceneVersion) return;
    hold.candidateLease = NO;
    CjguiUpdateComposableTransferHoldCounts(resource);
}

static void CjguiAdvanceComposableImageCandidateLeases(
    CJGuiInternalComposableImageResourceDomain *domain, CJGuiInternalSession *session,
    uint64_t candidateVersion) {
    if (!domain || !session) return;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, NO);
        if (!hold || !hold.candidateLease) continue;
        if (hold.candidateVersion != 0) hold.candidateLease = NO;
        else hold.candidateVersion = candidateVersion;
        CjguiUpdateComposableTransferHoldCounts(resource);
    }
}

static void CjguiSettleComposableImageCandidateLeases(
    CJGuiInternalComposableImageResourceDomain *domain, CJGuiInternalSession *session,
    BOOL closing) {
    if (!domain || !session) return;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, NO);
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
        for (NSUInteger index = 0; index < kCjguiSessionCapacity; index++) {
            CJGuiInternalSession *session = gCjguiSessions[index];
            if (!session || session.destroyed || session.composableImageDomain != domain) continue;
            for (CJGuiInternalComposableSceneNode *node in session.composableNodes) {
                if (node.imageTextureCacheKey.length > 0) [keys addObject:node.imageTextureCacheKey];
            }
            for (CJGuiInternalComposableSceneNode *node in session.stagedComposableNodes) {
                if (node.imageTextureCacheKey.length > 0) [keys addObject:node.imageTextureCacheKey];
            }
        }
    }
    // Private preparations are strong resource owners, with the same domain
    // and generation as accepted/staged scenes; cache eviction cannot revoke them.
    if (preserveSceneReferences) for (NSUInteger i=0;i<kCjguiSessionCapacity;i++) {
        CJGuiInternalSession *session=gCjguiSessions[i];
        if (!session || session.destroyed || session.composableImageDomain!=domain) continue;
        for (CJGuiInternalComposableSceneNode *node in CjguiPreparationImageNodes(session))
            if (node.imageTextureCacheKey.length) [keys addObject:node.imageTextureCacheKey];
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

static void CjguiPruneComposableImageTextureCache(CJGuiInternalComposableImageResourceDomain *domain,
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

static void CjguiStartNextComposableImageLoads(CJGuiInternalComposableImageResourceDomain *domain);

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
    CJGuiInternalSession *session, CJGuiInternalComposableImageResource *resource) {
    if (!session || !resource) return NO;
    for (CJGuiInternalComposableImageSubscription *requester in resource.requesters) {
        if (requester.sessionToken == session.rendererSessionToken &&
            requester.sessionGeneration == session.sessionGeneration && requester.explicitPreload) {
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
    for (NSUInteger index = 0; index < kCjguiSessionCapacity; index++) {
        CJGuiInternalSession *session = gCjguiSessions[index];
        if (!session || session.destroyed || session.composableImageDomain != domain) continue;
        NSArray<NSArray<CJGuiInternalComposableSceneNode *> *> *nodeSets = @[
            session.stagedComposableNodes ?: @[], session.composableNodes ?: @[],
            CjguiPreparationImageNodes(session) ?: @[]
        ];
        for (NSArray<CJGuiInternalComposableSceneNode *> *nodes in nodeSets) {
            for (CJGuiInternalComposableSceneNode *node in nodes) {
                NSString *cacheKey = node.imageTextureCacheKey;
                if (cacheKey.length == 0 || [seen containsObject:cacheKey]) continue;
                [seen addObject:cacheKey];
                CJGuiInternalComposableImageResource *resource = domain.resources[cacheKey];
                if (!resource || resource.state != CjguiComposableImageResourceBusy) continue;
                resource.lastAccess = CjguiComposableImageNextAccess(domain);
                CjguiEnqueueComposableImageResource(domain, resource);
                if (domain.pendingKeys.count >= CjguiComposableImagePendingCapacity) return;
            }
        }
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

static void CjguiRemoveComposableImageSubscriptions(CJGuiInternalSession *session) {
    // Cleanup also runs after the batch has marked all sessions terminal.
    CJGuiInternalComposableImageResourceDomain *domain = session.composableImageDomain;
    if (!domain || session.rendererSessionToken == 0) return;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        [resource.subscribers removeObjectsAtIndexes:[resource.subscribers indexesOfObjectsPassingTest:
            ^BOOL(CJGuiInternalComposableImageSubscription *subscriber, NSUInteger index, BOOL *stop) {
                (void)index; (void)stop;
                return subscriber.sessionToken == session.rendererSessionToken &&
                    subscriber.sessionGeneration == session.sessionGeneration;
            }]];
        [resource.requesters removeObjectsAtIndexes:[resource.requesters indexesOfObjectsPassingTest:
            ^BOOL(CJGuiInternalComposableImageSubscription *requester, NSUInteger index, BOOL *stop) {
                (void)index; (void)stop;
                return requester.sessionToken == session.rendererSessionToken &&
                    requester.sessionGeneration == session.sessionGeneration;
            }]];
    }
}

// Rebuild one session's scene-owned demand from its accepted native scene.
// Candidate-scoped requesters are cleared with subscribers, but an explicit
// public preload remains live until its owning session closes.  Do not call
// this from configure/set, where staged candidate nodes have not yet crossed
// the native acceptance boundary.
static void CjguiRestoreAcceptedComposableImageDemand(CJGuiInternalSession *session) {
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(session);
    if (!domain || session.rendererSessionToken == 0) return;
    for (CJGuiInternalComposableImageResource *resource in domain.resources.allValues) {
        [resource.subscribers removeObjectsAtIndexes:[resource.subscribers indexesOfObjectsPassingTest:
            ^BOOL(CJGuiInternalComposableImageSubscription *subscriber, NSUInteger index, BOOL *stop) {
                (void)index; (void)stop;
                return subscriber.sessionToken == session.rendererSessionToken &&
                    subscriber.sessionGeneration == session.sessionGeneration;
            }]];
        [resource.requesters removeObjectsAtIndexes:[resource.requesters indexesOfObjectsPassingTest:
            ^BOOL(CJGuiInternalComposableImageSubscription *requester, NSUInteger index, BOOL *stop) {
                (void)index; (void)stop;
                return requester.sessionToken == session.rendererSessionToken &&
                    requester.sessionGeneration == session.sessionGeneration &&
                    !requester.explicitPreload;
            }]];
    }
    BOOL needsReadyTextureRebind = NO;
    for (CJGuiInternalComposableSceneNode *node in session.composableNodes) {
        if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE || node.imageTextureCacheKey.length == 0) continue;
        CJGuiInternalComposableImageResource *resource = domain.resources[node.imageTextureCacheKey];
        if (resource) {
            CjguiSubscribeComposableImageResource(session, resource);
            CjguiRequestComposableImageResource(session, resource, NO);
            // A load can finish between staging this scene and its commit. The
            // accepted node then holds no subscriber yet, so the completion
            // notification cannot advance the epoch that would rebind it.
            // Re-arm the same refresh only while the accepted projection still
            // lacks this exact texture, so a bound scene cannot loop.
            if (resource.state == CjguiComposableImageResourceReady &&
                ![node.imageTextureContentKey isEqualToString:node.imageTextureCacheKey]) {
                needsReadyTextureRebind = YES;
            }
        }
    }
    if (needsReadyTextureRebind && session.composableImageResourceCompletionVersion < UINT64_MAX) {
        session.composableImageResourceCompletionVersion += 1;
        CjguiPublishViewportSnapshot(session);
    }
    CjguiStartNextComposableImageLoads(domain);
}

// Called after a native scene replacement commits, and after native present
// rollback has restored the prior accepted scene.  Both paths have the same
// durable owner: `composableNodes`, never the staged candidate.
static void CjguiReconcileCommittedComposableImageSubscribers(CJGuiInternalSession *session) {
    CjguiRestoreAcceptedComposableImageDemand(session);
}

static void CjguiNotifyComposableImageSubscribers(CJGuiInternalComposableImageResourceDomain *domain,
                                                  CJGuiInternalComposableImageResource *resource) {
    if (!domain || !resource) return;
    BOOL pendingPreparation=NO;
    for (NSInteger index = (NSInteger)resource.subscribers.count - 1; index >= 0; index--) {
        CJGuiInternalComposableImageSubscription *subscriber = resource.subscribers[(NSUInteger)index];
        CJGuiInternalSession *session = CjguiLookupSession(subscriber.sessionToken);
        if (!session || session.destroyed || session.composableImageDomain != domain ||
            session.sessionGeneration != subscriber.sessionGeneration) {
            [resource.subscribers removeObjectAtIndex:(NSUInteger)index];
            continue;
        }
        if (CjguiComposableImageKeyIsReferenced(session, resource.cacheKey) &&
            session.composableImageResourceCompletionVersion < UINT64_MAX) {
            session.composableImageResourceCompletionVersion += 1;
            CjguiPublishViewportSnapshot(session);
        }
        for (CJGuiInternalComposableSceneNode *node in CjguiPreparationImageNodes(session))
            if ([node.imageTextureCacheKey isEqualToString:resource.cacheKey]) pendingPreparation=YES;
    }
    // A private-only demand has no accepted viewport epoch to change. Resume
    // its original bounded mailbox on real completion, not a polling timer.
    if (pendingPreparation) cjgui_internal_renderer_owner_notify_work();
}

static CJGuiInternalSession *CjguiComposableImageLiveLaunchSession(
    CJGuiInternalComposableImageResourceDomain *domain, CJGuiInternalComposableImageResource *resource) {
    if (!domain || !resource) return nil;
    for (NSInteger index = (NSInteger)resource.requesters.count - 1; index >= 0; index--) {
        CJGuiInternalComposableImageSubscription *requester = resource.requesters[(NSUInteger)index];
        CJGuiInternalSession *session = CjguiLookupSession(requester.sessionToken);
        if (!session || session.destroyed || session.composableImageDomain != domain ||
            session.sessionGeneration != requester.sessionGeneration) {
            [resource.requesters removeObjectAtIndex:(NSUInteger)index];
            continue;
        }
#ifdef CJGUI_INTERNAL_TESTING
        if (session.testComposableImageLaunchGateHeld) continue;
#endif
        return session;
    }
    return nil;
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
        CJGuiInternalSession *session = CjguiLookupSession(requester.sessionToken);
        if (!session || session.destroyed || session.composableImageDomain != domain ||
            session.sessionGeneration != requester.sessionGeneration) {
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
        !CjguiComposableImageDomainBoundTexture(domain, resource.cacheKey)) {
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
    CJGuiInternalSession *launchSession = CjguiLookupSession(resource.loadSessionToken);
    if (!launchSession || launchSession.destroyed || launchSession.composableImageDomain != domain ||
        launchSession.sessionGeneration != resource.loadSessionGeneration) launchSession = nil;
#ifdef CJGUI_INTERNAL_TESTING
    if (resource.launchMicros > 0 && CjguiMonotonicMicros() >= resource.launchMicros) {
        uint64_t elapsed = CjguiMonotonicMicros() - resource.launchMicros;
        if (launchSession) launchSession.testComposableImageAsyncTotalMicros += elapsed;
        domain.testAsyncTotalMicros += UINT64_MAX - domain.testAsyncTotalMicros < elapsed ? 0 : elapsed;
    }
#endif
    resource.lastAccess = CjguiComposableImageNextAccess(domain);
    if (texture) {
        [domain.textureLedger addObject:texture];
        resource.texture = texture;
        resource.state = CjguiComposableImageResourceReady;
        domain.textureCache[resource.cacheKey] = texture;
        if (launchSession && launchSession.composableImageDecodeCount < UINT32_MAX) {
            launchSession.composableImageDecodeCount += 1;
        }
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

static void CjguiStartNextComposableImageLoads(CJGuiInternalComposableImageResourceDomain *domain) {
    if (!domain || domain.destroyed || !domain.device) return;
    CjguiPromoteReferencedBusyImageResources(domain);
    while (domain.loaders.count < CjguiComposableImageInFlightCapacity && domain.pendingKeys.count > 0) {
        CJGuiInternalComposableImageResource *resource = nil;
        CJGuiInternalSession *launchSession = nil;
        NSUInteger pendingCount = domain.pendingKeys.count;
        while (pendingCount-- > 0) {
            NSString *cacheKey = domain.pendingKeys.firstObject;
            [domain.pendingKeys removeObjectAtIndex:0];
            CJGuiInternalComposableImageResource *candidate = domain.resources[cacheKey];
            if (!candidate || candidate.state != CjguiComposableImageResourceLoading || domain.loaders[cacheKey]) continue;
            CJGuiInternalSession *candidateSession = CjguiComposableImageLiveLaunchSession(domain, candidate);
            if (!candidateSession) {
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
        if (!resource || !launchSession) break;
        MTKTextureLoader *loader = [[MTKTextureLoader alloc] initWithDevice:domain.device];
        if (!loader) {
            resource.state = CjguiComposableImageResourceFailed;
            CjguiNotifyComposableImageSubscribers(domain, resource);
            continue;
        }
        if (resource.loadGeneration < UINT64_MAX) resource.loadGeneration += 1;
        if (resource.loadGeneration == 0) resource.loadGeneration = 1;
        const uint64_t loadGeneration = resource.loadGeneration;
        resource.loadSessionToken = launchSession.rendererSessionToken;
        resource.loadSessionGeneration = launchSession.sessionGeneration;
        domain.loaders[resource.cacheKey] = loader;
        if (domain.imageDecodeStartCount < UINT64_MAX) domain.imageDecodeStartCount += 1;
        if (launchSession.composableImageDecodeStartCount < UINT64_MAX) {
            launchSession.composableImageDecodeStartCount += 1;
        }
#ifdef CJGUI_INTERNAL_TESTING
        resource.launchMicros = CjguiMonotonicMicros();
        if (launchSession.testComposableImageAsyncLaunchCount < UINT64_MAX) {
            launchSession.testComposableImageAsyncLaunchCount += 1;
        }
        domain.testActualLoadCount += domain.testActualLoadCount < UINT64_MAX ? 1 : 0;
        domain.testPeakInFlight = (uint32_t)MIN(UINT32_MAX, MAX((NSUInteger)domain.testPeakInFlight, domain.loaders.count));
        launchSession.testComposableImagePeakInFlight = (uint32_t)MIN(
            UINT32_MAX, MAX((NSUInteger)launchSession.testComposableImagePeakInFlight, domain.loaders.count));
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

static uint32_t CjguiPrepareComposableImageResourceOnMain(CJGuiInternalSession *session, uint64_t sessionToken,
                                                          NSString *resourcePath, NSString *resourceId,
                                                          uint64_t resourceVersion, NSData *encodedData,
                                                          BOOL retriesFailed,
                                                          BOOL explicitPreload,
                                                          NSString **outCacheKey) {
    if (outCacheKey) *outCacheKey = nil;
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(session);
    if (!domain || session.rendererSessionToken != sessionToken) return CjguiComposableImageResourceFailed;
    NSString *resolved = nil;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t resolveStarted = CjguiMonotonicMicros();
#endif
    NSString *cacheKey = CjguiComposableImageCacheKey(resourcePath, resourceId, resourceVersion, &resolved);
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t resolveElapsed = CjguiMonotonicMicros() - resolveStarted;
    session.testComposableImagePathResolveMicros += resolveElapsed;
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
        if (session.testComposableImageCacheHitCount < UINT64_MAX) session.testComposableImageCacheHitCount += 1;
        if (domain.testCacheHitCount < UINT64_MAX) domain.testCacheHitCount += 1;
#endif
        return resource.state;
    }
    id<MTLTexture> boundTexture = CjguiComposableImageDomainBoundTexture(domain, cacheKey);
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

static id<MTLTexture> CjguiComposableImageTexture(CJGuiInternalSession *session, uint64_t sessionToken,
                                                  NSString *resourcePath, NSString *resourceId,
                                                  uint64_t resourceVersion, NSData *encodedData,
                                                  NSString **outCacheKey,
                                                  uint32_t *outState) {
    NSString *cacheKey = nil;
    uint32_t state = CjguiPrepareComposableImageResourceOnMain(session, sessionToken, resourcePath, resourceId,
                                                               resourceVersion, encodedData, NO, NO, &cacheKey);
    if (outState) *outState = state;
    if (outCacheKey) *outCacheKey = cacheKey;
    if (!cacheKey || state != CjguiComposableImageResourceReady) return nil;
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(session);
    return domain.textureCache[cacheKey] ?: domain.resources[cacheKey].texture ?:
        CjguiComposableImageDomainBoundTexture(domain, cacheKey);
}

static uint32_t CjguiPngBigEndian32(const uint8_t *bytes) {
    return ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) |
           ((uint32_t)bytes[2] << 8) | (uint32_t)bytes[3];
}

static uint32_t CjguiPngCrc32(const uint8_t *bytes, NSUInteger length) {
    uint32_t crc = UINT32_MAX;
    for (NSUInteger index = 0; index < length; index++) {
        crc ^= bytes[index];
        for (uint32_t bit = 0; bit < 8; bit++) {
            crc = (crc >> 1) ^ ((crc & 1u) ? 0xEDB88320u : 0u);
        }
    }
    return ~crc;
}

// This first PNG exchange supports static noninterlaced 8-bit RGB/RGBA images. A complete
// chunk/CRC walk runs before ImageKit's actual decode so a header-only or
// truncated source never reaches the owner. Dimensions use divide-before-
// multiply checks; the sync Metal decode below validates compressed pixels.
static CjguiInternalRendererStatus CjguiValidateComposableTransferPng(
    const uint8_t *bytes, NSUInteger length, uint32_t *outWidth, uint32_t *outHeight) {
    static const uint8_t signature[8] = {137, 80, 78, 71, 13, 10, 26, 10};
    if (!bytes || length < 8 + 25 + 12 || length > 512u * 1024u ||
        memcmp(bytes, signature, sizeof(signature)) != 0) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    NSUInteger offset = 8;
    BOOL sawIHDR = NO, sawIDAT = NO, sawIEND = NO, sawPLTE = NO, idatEnded = NO;
    BOOL unsupportedVariant = NO;
    uint32_t width = 0, height = 0;
    uint8_t colorType = 0;
    while (offset < length) {
        if (length - offset < 12) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        uint32_t chunkLength = CjguiPngBigEndian32(bytes + offset);
        if ((NSUInteger)chunkLength > length - offset - 12) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        const uint8_t *type = bytes + offset + 4;
        const uint8_t *payload = bytes + offset + 8;
        if (CjguiPngCrc32(type, (NSUInteger)chunkLength + 4) !=
            CjguiPngBigEndian32(payload + chunkLength)) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        if (!sawIHDR) {
            if (memcmp(type, "IHDR", 4) != 0 || chunkLength != 13) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            width = CjguiPngBigEndian32(payload);
            height = CjguiPngBigEndian32(payload + 4);
            if (width == 0 || height == 0 || width > 2048 || height > 2048 ||
                height > 1048576u / width) return CJGUI_INTERNAL_RENDERER_PNG_DIMENSION_EXCEEDED;
            uint8_t depth = payload[8], color = payload[9];
            colorType = color;
            BOOL legalDepthColor = (color == 0 && (depth == 1 || depth == 2 || depth == 4 ||
                depth == 8 || depth == 16)) || (color == 2 && (depth == 8 || depth == 16)) ||
                (color == 3 && (depth == 1 || depth == 2 || depth == 4 || depth == 8)) ||
                (color == 4 && (depth == 8 || depth == 16)) ||
                (color == 6 && (depth == 8 || depth == 16));
            if (!legalDepthColor || payload[10] != 0 || payload[11] != 0 || payload[12] > 1) {
                return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            }
            unsupportedVariant = depth != 8 || (color != 2 && color != 6) || payload[12] != 0;
            sawIHDR = YES;
        } else if (memcmp(type, "IHDR", 4) == 0) {
            return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        } else if (memcmp(type, "acTL", 4) == 0) {
            unsupportedVariant = YES;
            if (sawIDAT || chunkLength != 8) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        } else if (memcmp(type, "PLTE", 4) == 0) {
            if (sawPLTE || sawIDAT || chunkLength == 0 || chunkLength > 768 || chunkLength % 3 != 0 ||
                colorType == 0 || colorType == 4) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            sawPLTE = YES;
        } else if (memcmp(type, "IDAT", 4) == 0) {
            if (idatEnded || (colorType == 3 && !sawPLTE)) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            sawIDAT = sawIDAT || chunkLength > 0;
        } else if (memcmp(type, "IEND", 4) == 0) {
            if (chunkLength != 0 || !sawIDAT || offset + 12 != length) {
                return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
            }
            sawIEND = YES;
        } else if ((type[0] & 0x20u) == 0) {
            // Unknown critical chunks change pixel interpretation; the first
            // transfer subset cannot safely hand them to a permissive decoder.
            return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
        }
        if (sawIDAT && memcmp(type, "IDAT", 4) != 0 && memcmp(type, "IEND", 4) != 0) idatEnded = YES;
        offset += (NSUInteger)chunkLength + 12;
        if (sawIEND) break;
    }
    if (!sawIHDR || !sawIDAT || !sawIEND || offset != length) return CJGUI_INTERNAL_RENDERER_PNG_INVALID;
    if (unsupportedVariant) return CJGUI_INTERNAL_RENDERER_PNG_UNSUPPORTED;
    if (outWidth) *outWidth = width;
    if (outHeight) *outHeight = height;
    return CJGUI_INTERNAL_RENDERER_OK;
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

static CjguiInternalRendererStatus CjguiPrepareComposablePngTransferOnMain(
    uint64_t sessionToken, const char *resourceIdentity, const uint8_t *bytes, uint32_t length,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outDecodeMicros) {
    if (!outWidth || !outHeight || !outDecodeMicros) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outWidth = 0; *outHeight = 0; *outDecodeMicros = 0;
    CJGuiInternalSession *session = CjguiLookupSession(sessionToken);
    if (!session || session.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSString *identity = resourceIdentity ? [NSString stringWithUTF8String:resourceIdentity] : nil;
    if (!identity || ![identity hasPrefix:@"cjgui-transfer:"] || identity.length > 96) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    uint32_t width = 0, height = 0;
    CjguiInternalRendererStatus valid = CjguiValidateComposableTransferPng(bytes, length, &width, &height);
    if (valid != CJGUI_INTERNAL_RENDERER_OK) return valid;
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(session);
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
        CjguiComposableImageDomainBoundTexture(domain, key);
    BOOL cacheHit = texture && texture.width == width && texture.height == height;
    CjguiPruneComposableImageTextureCache(domain, YES);
    // Prune may have retired an evictable cache-hit record while this call
    // still holds its texture locally. Do not increment a detached record:
    // finish must find the exact newly admitted resource in this domain.
    if (existing && domain.resources[key] != existing) existing = nil;
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: PNG admission identity=%@ records=%lu textures=%lu encoded=%lu pixels=%ux%u",
              identity, (unsigned long)domain.resources.count,
              (unsigned long)domain.textureCache.count, (unsigned long)length, width, height);
    }
    NSUInteger budgetedTextureBytes = cacheHit ? 0 : (NSUInteger)width * (NSUInteger)height * 4u;
    if (!CjguiReclaimComposablePngHeadroom(domain, key, length, budgetedTextureBytes)) {
        return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED;
    }
    if (existing) {
        CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(existing, session, NO);
        if ((hold && hold.preparationCount >= 128) ||
            (!hold && existing.transferHolds.count >= kCjguiSessionCapacity)) {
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
        CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(existing, session, YES);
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
    if (session.composableImageDecodeStartCount < UINT64_MAX) session.composableImageDecodeStartCount += 1;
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
    CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, YES);
    if (!hold) return CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED;
    hold.preparationCount += 1;
    CjguiUpdateComposableTransferHoldCounts(resource);
    domain.textureCache[key] = texture;
    *outWidth = width; *outHeight = height;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_png_transfer(
    uint64_t session, const char *resourceIdentity, const uint8_t *bytes, uint32_t length,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outDecodeMicros) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiPrepareComposablePngTransferOnMain(session, resourceIdentity, bytes, length,
                outWidth, outHeight, outDecodeMicros);
        });
        return status;
    }
    return CjguiPrepareComposablePngTransferOnMain(session, resourceIdentity, bytes, length,
        outWidth, outHeight, outDecodeMicros);
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_composable_png_transfer(
    uint64_t sessionToken, const char *resourceIdentity, uint8_t accepted) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_finish_composable_png_transfer(sessionToken, resourceIdentity, accepted);
        });
        return status;
    }
    CJGuiInternalSession *session = CjguiLookupSession(sessionToken);
    if (!session) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(session);
    NSString *identity = resourceIdentity ? [NSString stringWithUTF8String:resourceIdentity] : nil;
    NSString *key = CjguiComposableImageCacheKey(identity, identity, 0, NULL);
    CJGuiInternalComposableImageResource *resource = domain.resources[key];
    CJGuiInternalComposableImageTransferHold *hold = CjguiComposableTransferHold(resource, session, NO);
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
        !CjguiComposableImageDomainBoundTexture(domain, key)) {
        [domain.textureCache removeObjectForKey:key];
        [domain.resources removeObjectForKey:key];
    }
    CjguiPruneComposableImageTextureCache(domain, YES);
    return CJGUI_INTERNAL_RENDERER_OK;
}
