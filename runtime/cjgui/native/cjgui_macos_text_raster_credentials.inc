// Immutable layout and resource credentials attached to text preparations.

@interface CjguiPreparedTextNodeLayout : NSObject
@property(nonatomic, strong) NSTextStorage *storage;
@property(nonatomic, strong) NSLayoutManager *layoutManager;
@property(nonatomic, strong) NSTextContainer *container;
@property(nonatomic, assign) NSRect textRect;
@property(nonatomic, assign) CjguiReadonlyTextPaintFacts readonlyTextPaintFacts;
// Content alignment is part of the layout identity: the same text/size with a
// different horizontal or vertical alignment is a different immutable layout.
@property(nonatomic, assign) int64_t contentAlignX;
@property(nonatomic, assign) int64_t contentAlignY;
// TextKit does not supply a truncation token when the last visible paragraph
// ends in a hard break. Shape that entire terminal paint line together, so
// contextual fallback, kerning and fractional glyph positions remain coherent.
// The original storage remains the full source; this is only a paint layout.
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *terminalEllipsis;
@property(nonatomic, assign) NSPoint terminalEllipsisOrigin;
@property(nonatomic, assign) NSRange overflowPaintGlyphs;
@property(nonatomic, assign) NSRange terminalSourceCharacters;
// Geometry is immutable after publication. A paint-only candidate may borrow it,
// with scoped temporary colours restored before returning to the owner.
@property(nonatomic, copy) NSString *metricSignature;
@property(nonatomic, copy) NSAttributedString *paintOverlay;
// Captured at prepare time because an empty value has no glyph to measure, and
// asking the storage for the attribute at index 0 throws on zero length.
@property(nonatomic, assign) CGFloat defaultLineHeight;
@property(nonatomic, assign) CGFloat sourceScroll;
// The lease follows the retained layout, not the scene or a borrowed pointer.
@property(nonatomic, assign) uint64_t positionLease;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, id> *positionLines;
@property(nonatomic, weak) CJGuiInternalSession *diagnosticSession;
@end
@implementation CjguiPreparedTextNodeLayout
@end
static uint64_t gCjguiNextPreparedTextPositionLease = 0;

@class CjguiTextRasterSourceCredential;

// The background owner receives only closed immutable inputs. In particular,
// it never sees a session, view, accepted node, or live NSTextView.
@interface CjguiTextPreparationWorkerInput : NSObject
@property(nonatomic,copy) NSArray *fontResourceLeases;
@property(nonatomic,copy) NSString *styleRunsSignature;
@property(nonatomic,copy) NSString *metricSignature;
@property(nonatomic, assign) uint64_t sessionToken;
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) uint64_t preparationId;
@property(nonatomic, assign) uint64_t baseSceneVersion;
@property(nonatomic, assign) uint64_t projectionVersion;
@property(nonatomic, assign) uint64_t bindingEpoch;
@property(nonatomic, assign) int64_t nodeId;
@property(nonatomic, assign) uint32_t nodeKind;
@property(nonatomic, assign) CjguiInternalRendererComposableNode node;
@property(nonatomic, assign) CjguiInternalRendererComposableGeometry geometry;
@property(nonatomic, copy) NSString *body;
@property(nonatomic, strong) NSFont *baseFont;
@property(nonatomic, copy) NSDictionary *extentAttributes;
@property(nonatomic, copy) NSAttributedString *sourceAttributedBody;
@property(nonatomic, copy) NSArray<NSDictionary *> *sourceTemporaryAttributeRuns;
@property(nonatomic, copy) NSArray<NSDictionary *> *sourceAttributeRuns;
@property(nonatomic, assign) NSRect textRect;
@property(nonatomic, assign) NSSize containerSize;
@property(nonatomic, assign) CGFloat containerPadding;
@property(nonatomic, assign) NSLineBreakMode containerLineBreakMode;
@property(nonatomic, assign) NSUInteger containerMaximumNumberOfLines;
@property(nonatomic, assign) BOOL containerHeightTracksTextView;
@property(nonatomic, assign) BOOL sourceGraphConfigurationPresent;
@property(nonatomic, assign) BOOL layoutAllowsNonContiguous;
@property(nonatomic, assign) BOOL layoutUsesFontLeading;
@property(nonatomic, assign) BOOL layoutShowsInvisibleCharacters;
@property(nonatomic, assign) BOOL layoutShowsControlCharacters;
@property(nonatomic, assign) CGFloat scale;
@property(nonatomic, copy) NSString *appearanceName;
@end
@implementation CjguiTextPreparationWorkerInput
@end

typedef NS_ENUM(uint32_t, CjguiTextPreparationWorkerState) {
    CjguiTextPreparationWorkerStateQueued = 0,
    CjguiTextPreparationWorkerStateRunning = 1,
    CjguiTextPreparationWorkerStateReady = 2,
    CjguiTextPreparationWorkerStateFailed = 3,
    CjguiTextPreparationWorkerStateCancelled = 4
};

@interface CjguiTextPreparationWorkerJob : NSObject
@property(nonatomic, assign) uint64_t generation;
@property(nonatomic, assign) uint64_t reservedBytes;
@property(nonatomic, assign) NSUInteger slotIndex;
@property(nonatomic, strong) CjguiTextPreparationWorkerInput *input;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *sourceLayout;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *painter;
@property(nonatomic, strong) CjguiTextRasterSourceCredential *sourceCredential;
@property(nonatomic, assign) NSRect coverage;
@property(nonatomic, copy) NSArray<NSValue *> *tiles;
@property(nonatomic, assign) NSSize measuredExtent;
@property(nonatomic, assign) uint64_t plannedBytes;
@property(nonatomic, assign) uint64_t workerStartedMicros;
@property(nonatomic, assign) uint64_t workerCompletedMicros;
// Diagnostic identity is copied at the actual B submission, never guessed
// from whichever candidate happens to be current when its worker completes.
@property(nonatomic, assign) uint64_t traceTransferId;
@property(nonatomic, assign) uint64_t traceOwnerTurn;
@property(nonatomic, assign) CjguiTextPreparationWorkerState state;
@property(nonatomic, assign) BOOL workerLive;
@property(nonatomic, assign) BOOL consumerLive;
@property(nonatomic, assign) BOOL cancelled;
@property(nonatomic, copy) NSString *failure;
@end
@implementation CjguiTextPreparationWorkerJob
@end

// A value owned by one candidate. Legacy pixel declarations are copied once;
// source-aware consumers supply a local byte and resolve it on B's own layout.
@interface CjguiCandidateCaretProjection : NSObject
@property(nonatomic) BOOL present;
@property(nonatomic) BOOL usesByteOffset;
@property(nonatomic) int64_t nodeId;
@property(nonatomic) int64_t localByte;
@property(nonatomic) uint32_t affinity;
@property(nonatomic) NSRect rect;
@property(nonatomic, copy) NSData *semanticIdentity; // frozen candidate scalars, never a live mirror
@property(nonatomic, strong) CjguiCaretInputSnapshot *originSnapshot;
@property(nonatomic, copy) NSData *originReceipt; // frozen real source completion, sixteen scalars
@property(nonatomic) uint64_t acceptedDragPaintGesture;
@property(nonatomic) uint64_t acceptedDragPaintScene;
@end
@implementation CjguiCandidateCaretProjection
@end
static CjguiCandidateCaretProjection *CjguiFreezeAcceptedCaret(CJGuiInternalSession *ctx) {
    id<CjguiDeclaredInputCaretForward> o = (id<CjguiDeclaredInputCaretForward>)ctx.composableSceneOverlay;
    CjguiCandidateCaretProjection *value = [CjguiCandidateCaretProjection new];
    value.present = o.hasDeclaredInputCaret; value.nodeId = o.declaredInputCaretNodeId;
    value.rect = o.declaredInputCaretRect;
    return value;
}
static void CjguiAssociateCommittedCaretOrigin(CJGuiInternalSession *ctx,
    CjguiCandidateCaretProjection *value, CjguiSelectionTransferCapsule *transfer);
static CjguiInternalRendererStatus CjguiCandidateCaretRect(
    CJGuiInternalComposableSceneNode *node, int64_t localByte, uint32_t affinity, NSRect *outRect);

// One independent, unpublished scene preparation per serialized window owner.
// The current node cursor uses the SAME full TextKit graph for all its tiles.
// No configure, style-run table write, proxy installation or present occurs.
@interface CjguiComposablePreparation : NSObject
@property(nonatomic, weak) CJGuiInternalMetalView *frameResourceView;
@property(nonatomic, strong) id<MTLDevice> frameResourceDevice;
@property(nonatomic, assign) MTLPixelFormat frameResourceFormat;
@property(nonatomic, assign) NSUInteger frameResourceSamples;
@property(nonatomic, assign) uint32_t frameResourceRoles;
@property(nonatomic, strong) CjguiPreparedFramePipelines *frameResourcePipelines;
@property(nonatomic, strong) CjguiPreparedFrameResourceProof *frameResourceProof;
@property(nonatomic, assign) BOOL nativeSourceRefusalRecorded;
@property(nonatomic, strong) CjguiCandidateCaretProjection *caretProjection;
@property(nonatomic, assign) uint64_t preparationId;
@property(nonatomic, assign) uint64_t sessionToken;
@property(nonatomic, assign) uint64_t baseSceneVersion;
@property(nonatomic, assign) uint64_t projectionVersion;
@property(nonatomic, assign) uint64_t bindingEpoch;
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) uint64_t activeBodyGeneration;
@property(nonatomic, assign) uint64_t activeAttributedGeneration;
@property(nonatomic, assign) NSRect coverage;
@property(nonatomic, assign) CGFloat scale;
@property(nonatomic, assign) NSSize viewport;
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableSceneNode *> *nodes;
@property(nonatomic, strong) NSMutableIndexSet *filled;
@property(nonatomic, strong) NSMutableIndexSet *declaredImages;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *runs;
@property(nonatomic, assign) NSUInteger ownedPacketBytes;
@property(nonatomic, assign) uint64_t declarationCopiedCount;
@property(nonatomic, assign) uint64_t declarationReusedCount;
@property(nonatomic, assign) uint64_t geometryWrittenCount;
@property(nonatomic, assign) NSUInteger nodeCursor;
@property(nonatomic, assign) NSUInteger tileCursor;
@property(nonatomic, assign) NSUInteger phase;
@property(nonatomic, assign) BOOL ready;
@property(nonatomic, assign) BOOL retiring;
@property(nonatomic, assign) BOOL requiresDrawableLease;
@property(nonatomic, strong) id activeSourceCredential;
@property(nonatomic, strong) CjguiResidentTextSource *residentTextSource;
@property(nonatomic, assign) NSRange activeSelection;
@property(nonatomic, assign) NSRange activeMarkedRange;
@property(nonatomic, assign) int64_t activeNodeId;
@property(nonatomic, assign) int64_t activeResourceId;
@property(nonatomic, assign) uint32_t activeNodeKind;
@property(nonatomic, strong) NSString *text;
@property(nonatomic, strong) NSString *key;
@property(nonatomic, strong) NSArray<NSValue *> *tiles;
@property(nonatomic, strong) NSMutableArray<id<MTLTexture>> *textures;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *sourceLayout;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *painter;
@property(nonatomic, strong) id sourceCredential;
@property(nonatomic, strong) CjguiTextPreparationWorkerJob *textLayoutJob;
@property(nonatomic, strong) CjguiTextPreparationWorkerInput *textLayoutPendingInput;
@property(nonatomic, assign) uint64_t textLayoutWaitTicket;
@property(nonatomic, assign) uint64_t textLayoutPendingBytes;
@property(nonatomic, assign) uint64_t textLayoutReservedBytes;
@property(nonatomic, assign) uint32_t textLayoutAdmissionState;
@property(nonatomic, assign) uint64_t plannedBytes;
@property(nonatomic, assign) uint64_t producedBytes;
@end
@implementation CjguiComposablePreparation
@end
static NSArray<CJGuiInternalComposableSceneNode *> *CjguiPreparationImageNodes(CJGuiInternalSession *session) {
    CjguiComposablePreparation *p=session.composablePreparation;
    return p && !p.retiring && p.sessionGeneration==session.sessionGeneration ? p.nodes : nil;
}

enum {
    CjguiTextPreparationWorkerSlotCount = 2,
    CjguiTextPreparationWorkerWaiterCapacity = 4,
    CjguiTextPreparationWorkerMaxUtf16Length = 32768,
    CjguiTextPreparationWorkerMaxBytesPerJob = 16 * 1024 * 1024,
    CjguiTextPreparationWorkerMaxReservedBytes = 32 * 1024 * 1024
};
static pthread_mutex_t gCjguiTextPreparationWorkerLock = PTHREAD_MUTEX_INITIALIZER;
static __strong CjguiTextPreparationWorkerJob *gCjguiTextPreparationWorkerSlots[
    CjguiTextPreparationWorkerSlotCount];
typedef struct {
    uint64_t sessionToken;
    uint64_t sessionGeneration;
    uint64_t preparationId;
    uint64_t ticket;
    uint64_t reservedBytes;
} CjguiTextPreparationWaiter;
static CjguiTextPreparationWaiter gCjguiTextPreparationWaiters[
    CjguiTextPreparationWorkerWaiterCapacity];
static NSUInteger gCjguiTextPreparationWaiterCount = 0;
static uint64_t gCjguiTextPreparationNextTicket = 1;
static uint64_t gCjguiTextPreparationNextGeneration = 1;
static uint64_t gCjguiTextPreparationReservedBytes = 0;
static dispatch_queue_t gCjguiTextPreparationQueue;
static dispatch_once_t gCjguiTextPreparationQueueOnce;
#ifdef CJGUI_INTERNAL_TESTING
static pthread_cond_t gCjguiTextPreparationTestGateCondition = PTHREAD_COND_INITIALIZER;
static BOOL gCjguiTextPreparationTestGateClosed = NO;
static BOOL gCjguiTextPreparationTestWorkerAtGate = NO;
static BOOL gCjguiTextPreparationTestPublicationGateClosed = NO;
static BOOL gCjguiTextPreparationTestWorkerAtPublicationGate = NO;
static __weak CjguiPreparedTextNodeLayout *gCjguiTextPreparationTestWeakSourceLayout;
static __weak CjguiPreparedTextNodeLayout *gCjguiTextPreparationTestWeakPainter;
static BOOL gCjguiTextPreparationTestDiscardedGraphsReleased = NO;
static uint64_t gCjguiTextPreparationTestJobsStarted = 0;
static uint64_t gCjguiTextPreparationTestJobsCompleted = 0;
#endif

@interface CjguiSourceProxyPreparation : NSObject
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) uint64_t bindingEpoch;
@property(nonatomic, assign) uint64_t requestId;
@property(nonatomic, assign) uint64_t sceneVersion;
@property(nonatomic, assign) NSSize viewport;
@property(nonatomic, assign) CGFloat scale;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *acceptedTarget;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *target;
@property(nonatomic, strong) CJGuiInternalComposableSceneOverlay *overlay;
@property(nonatomic, copy) NSString *runs;
@property(nonatomic, assign) NSRange wanted;
@property(nonatomic, strong) NSTextView *originalProxy;
@property(nonatomic, strong) NSAttributedString *originalBody;
@property(nonatomic, strong) NSArray<NSDictionary *> *originalTemporaryRuns;
@property(nonatomic, strong) NSDictionary *originalTypingAttributes;
@property(nonatomic, strong) id originalSourceCredential;
@property(nonatomic, weak) NSResponder *originalResponder;
@property(nonatomic, assign) NSRange originalSelection;
@property(nonatomic, assign) uint64_t originalBodyGeneration;
@property(nonatomic, assign) uint64_t originalAttributedGeneration;
@property(nonatomic, assign) uint64_t originalLocalEditGeneration;
@property(nonatomic, assign) uint64_t originalLocalEditSettledGeneration;
@property(nonatomic, assign) NSUInteger phase;
@property(nonatomic, assign) NSUInteger characterCursor;
@property(nonatomic, assign) NSUInteger tileCursor;
@property(nonatomic, assign) BOOL ready;
@property(nonatomic, strong) NSString *key;
@property(nonatomic, assign) NSRect coverage;
@property(nonatomic, strong) NSArray<NSValue *> *tiles;
@property(nonatomic, strong) NSMutableArray<id<MTLTexture>> *textures;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *painter;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *sourceLayout;
@property(nonatomic, strong) id sourceCredential;
@property(nonatomic, strong) CjguiComposablePreparation *workerAdmission;
@property(nonatomic, assign) uint64_t plannedBytes;
@property(nonatomic, assign) uint64_t producedBytes;
@end
@implementation CjguiSourceProxyPreparation
@end

// One detached, complete private TextKit graph per native window/session.
// Its full worker estimate remains charged in the shared text-preparation
// byte budget even though it no longer occupies a worker slot.
@interface CjguiSelectionTransferBSpare : NSObject
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *painter;
@property(nonatomic, strong) CjguiTextPreparationWorkerInput *identity;
@property(nonatomic, assign) NSSize measuredExtent;
@property(nonatomic, assign) uint64_t chargedBytes;
@property(nonatomic, assign) BOOL inUse;
@end
@implementation CjguiSelectionTransferBSpare
@end

// Independent private B graph preparation. `admission` owns the bounded
// worker ticket/job until the worker has stopped touching its TextKit graphs;
// the capsule owns the adopted graph only after that terminal publication.
@interface CjguiSelectionTransferBPreparation : NSObject
@property(nonatomic, strong) CjguiComposablePreparation *admission;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *acceptedTarget;
@property(nonatomic, strong) CJGuiInternalComposableSceneOverlay *preparedOverlay;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *sourceLayout;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *painter;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *previousTargetLayout;
@property(nonatomic, strong) CjguiSelectionTransferBSpare *reusedSpare;
@property(nonatomic, strong) CjguiTextPreparationWorkerInput *workerInput;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *retiredASpareCandidate;
@property(nonatomic, copy) NSString *encodedRuns;
@property(nonatomic, assign) NSRange selection;
@property(nonatomic, assign) NSSize measuredExtent;
@property(nonatomic, assign) uint64_t startedMonoNs;
@property(nonatomic, assign) uint64_t mainServiceNs;
@property(nonatomic, assign) uint64_t workerStartedMonoNs;
@property(nonatomic, assign) uint64_t workerCompletedMonoNs;
@property(nonatomic, assign) uint64_t transferId;
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) uint64_t sceneVersion;
@property(nonatomic, assign) BOOL ready;
@property(nonatomic, assign) BOOL cancelled;
@end
@implementation CjguiSelectionTransferBPreparation
@end

static BOOL CjguiSelectionBInputsShareLayoutIdentity(CjguiTextPreparationWorkerInput *a,
                                                       CjguiTextPreparationWorkerInput *b) {
    if (!a || !b) return NO;
    // This is a layout-cache key, not permission to adopt the cached graph.
    // The current transfer's owner/scene/binding/selection credential is
    // checked independently by CjguiSelectionTransferBStillMatches and the
    // commit precheck. Only fields that can change this immutable TextKit
    // layout belong in the cache key; projection version, binding epoch,
    // coordinates and unrelated node POD fields do not.
    BOOL sameSession = a.sessionToken == b.sessionToken && a.sessionGeneration == b.sessionGeneration;
    BOOL sameNode = a.nodeId == b.nodeId && a.nodeKind == b.nodeKind && a.node.resourceId == b.node.resourceId;
    BOOL sameBody = [a.body isEqualToString:b.body];
    BOOL sameAttributed = [a.sourceAttributedBody isEqualToAttributedString:b.sourceAttributedBody];
    BOOL sameTemporary = [(a.sourceTemporaryAttributeRuns ?: @[]) isEqualToArray:(b.sourceTemporaryAttributeRuns ?: @[])];
    BOOL sameRuns = [(a.sourceAttributeRuns ?: @[]) isEqualToArray:(b.sourceAttributeRuns ?: @[])];
    BOOL sameTextRect = NSEqualRects(a.textRect, b.textRect);
    BOOL sameContainer = NSEqualSizes(a.containerSize, b.containerSize) &&
        a.containerPadding == b.containerPadding && a.containerLineBreakMode == b.containerLineBreakMode &&
        a.containerMaximumNumberOfLines == b.containerMaximumNumberOfLines &&
        a.containerHeightTracksTextView == b.containerHeightTracksTextView &&
        a.sourceGraphConfigurationPresent == b.sourceGraphConfigurationPresent;
    BOOL sameLayoutFlags = a.layoutAllowsNonContiguous == b.layoutAllowsNonContiguous &&
        a.layoutUsesFontLeading == b.layoutUsesFontLeading &&
        a.layoutShowsInvisibleCharacters == b.layoutShowsInvisibleCharacters &&
        a.layoutShowsControlCharacters == b.layoutShowsControlCharacters;
    BOOL sameEnvironment = a.scale == b.scale && [a.appearanceName isEqualToString:b.appearanceName];
    BOOL sameStyle = [a.extentAttributes isEqualToDictionary:b.extentAttributes] && [a.baseFont isEqual:b.baseFont];
    BOOL matches = sameSession && sameNode && sameBody && sameAttributed && sameTemporary && sameRuns &&
        sameTextRect && sameContainer && sameLayoutFlags && sameEnvironment && sameStyle;
    if (!matches && getenv("CJGUI_TEXT_PREPARE_TRACE")) fprintf(stderr,
        "CJGUI_SELECTION_B_IDENTITY_DIFF session=%u node=%u body=%u attributed=%u temporary=%u runs=%u text_rect=%u container=%u layout_flags=%u environment=%u style=%u scene_ignored=%llu/%llu binding_ignored=%llu/%llu\n",
        (unsigned)sameSession,(unsigned)sameNode,(unsigned)sameBody,(unsigned)sameAttributed,
        (unsigned)sameTemporary,(unsigned)sameRuns,(unsigned)sameTextRect,(unsigned)sameContainer,
        (unsigned)sameLayoutFlags,(unsigned)sameEnvironment,(unsigned)sameStyle,
        (unsigned long long)a.baseSceneVersion,(unsigned long long)b.baseSceneVersion,
        (unsigned long long)a.bindingEpoch,(unsigned long long)b.bindingEpoch);
    return matches;
}

static BOOL CjguiSelectionBSpareLayoutMatches(CjguiPreparedTextNodeLayout *layout,
                                                CjguiTextPreparationWorkerInput *input) {
    return layout && input && layout.storage && layout.layoutManager && layout.container &&
        [layout.storage.string isEqualToString:input.body] &&
        [layout.storage isEqualToAttributedString:input.sourceAttributedBody] &&
        NSEqualRects(layout.textRect, input.textRect) &&
        NSEqualSizes(layout.container.containerSize, input.containerSize) &&
        layout.container.lineFragmentPadding == input.containerPadding &&
        layout.container.lineBreakMode == input.containerLineBreakMode &&
        layout.container.maximumNumberOfLines == input.containerMaximumNumberOfLines &&
        layout.container.heightTracksTextView == input.containerHeightTracksTextView &&
        layout.layoutManager.allowsNonContiguousLayout == input.layoutAllowsNonContiguous &&
        layout.layoutManager.usesFontLeading == input.layoutUsesFontLeading &&
        layout.layoutManager.firstUnlaidCharacterIndex >= layout.storage.length;
}

static void CjguiDiscardSelectionBSpare(CJGuiInternalSession *ctx) {
    CjguiSelectionTransferBSpare *spare = ctx.selectionBSpare;
    if (!spare || spare.inUse) return;
    ctx.selectionBSpare = nil;
    pthread_mutex_lock(&gCjguiTextPreparationWorkerLock);
    uint64_t charge = spare.chargedBytes;
    if (charge <= gCjguiTextPreparationReservedBytes) gCjguiTextPreparationReservedBytes -= charge;
    else gCjguiTextPreparationReservedBytes = 0;
    spare.chargedBytes = 0;
    pthread_mutex_unlock(&gCjguiTextPreparationWorkerLock);
    // Keep the detached graphs alive through the unlocked accounting update.
    (void)spare;
}

static void CjguiDiscardIdleSelectionBSpares(void) {
    for (NSUInteger index = 0; index < sizeof(gCjguiSessions) / sizeof(gCjguiSessions[0]); index++)
        CjguiDiscardSelectionBSpare(gCjguiSessions[index]);
}

@interface CjguiTextRasterSourceCredential : NSObject
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *readonlyGeometry;
@property(nonatomic, copy, readonly) NSString *body;
@property(nonatomic, copy, readonly) NSArray<NSDictionary *> *attributeRuns;
@property(nonatomic, copy, readonly) NSAttributedString *frozenAttributedBody;
@property(nonatomic, copy, readonly) NSArray<NSDictionary *> *temporaryAttributeRuns;
@property(nonatomic, copy, readonly) NSDictionary<NSString *, id> *layoutDescription;
@property(nonatomic, copy, readonly) NSArray<NSValue *> *tiles;
@property(nonatomic, assign, readonly) NSRect coverage;
@property(nonatomic, assign, readonly) NSPoint origin;
@property(nonatomic, assign, readonly) CGFloat scale;
@property(nonatomic, assign, readonly) uint64_t bodyGeneration;
@property(nonatomic, assign, readonly) uint64_t attributedGeneration;
@end

@implementation CjguiTextRasterSourceCredential
- (instancetype)initWithBody:(NSString *)body
                attributeRuns:(NSArray<NSDictionary *> *)attributeRuns
         frozenAttributedBody:(NSAttributedString *)frozenAttributedBody
      temporaryAttributeRuns:(NSArray<NSDictionary *> *)temporaryAttributeRuns
            layoutDescription:(NSDictionary<NSString *, id> *)layoutDescription
                         tiles:(NSArray<NSValue *> *)tiles
                      coverage:(NSRect)coverage
                        origin:(NSPoint)origin
                         scale:(CGFloat)scale
                 bodyGeneration:(uint64_t)bodyGeneration
          attributedGeneration:(uint64_t)attributedGeneration {
    self = [super init];
    if (!self) return nil;
    _body = [body copy];
    _attributeRuns = [attributeRuns copy];
    _frozenAttributedBody = [frozenAttributedBody copy];
    _temporaryAttributeRuns = [temporaryAttributeRuns copy];
    _layoutDescription = [layoutDescription copy];
    _tiles = [tiles copy];
    _coverage = coverage;
    _origin = origin;
    _scale = scale;
    _bodyGeneration = bodyGeneration;
    _attributedGeneration = attributedGeneration;
    return self;
}
@end

static id CjguiFreezeRasterAttributeValue(id value, NSUInteger depth) {
    if (!value || depth > 24) return nil;
    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class] ||
        [value isKindOfClass:NSData.class] || [value isKindOfClass:NSNull.class] ||
        [value isKindOfClass:NSFont.class] || [value isKindOfClass:NSColor.class] ||
        [value isKindOfClass:NSParagraphStyle.class] || [value isKindOfClass:NSValue.class])
        return [value copy];
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *items = [NSMutableArray arrayWithCapacity:[value count]];
        for (id item in value) {
            id frozen = CjguiFreezeRasterAttributeValue(item, depth + 1);
            if (!frozen) return nil;
            [items addObject:frozen];
        }
        return [items copy];
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *items = [NSMutableDictionary dictionaryWithCapacity:[value count]];
        for (id key in value) {
            if (![key isKindOfClass:NSString.class]) return nil;
            id frozenKey = [key copy];
            id frozenValue = CjguiFreezeRasterAttributeValue(value[key], depth + 1);
            if (!frozenValue) return nil;
            items[frozenKey] = frozenValue;
        }
        return [items copy];
    }
    // Custom attachments, delegates, mutable drawing objects and unknown
    // platform values have no closed immutable-copy contract here.
    return nil;
}

static NSArray<NSDictionary *> *CjguiFreezeRasterAttributeRuns(
    NSTextStorage *storage, NSAttributedString **outAttributedBody) {
    if (outAttributedBody) *outAttributedBody = nil;
    if (!storage) return nil;
    NSString *body = [storage.string copy] ?: @"";
    NSMutableArray<NSDictionary *> *runs = [NSMutableArray array];
    NSMutableAttributedString *frozenBody = [[NSMutableAttributedString alloc] initWithString:body];
    // Repeated fallback runs often carry the same attribute dictionary. Share
    // its deep copy within this synchronous capture only. The next capture
    // must still observe changes made to the same live object in TextKit.
    NSMapTable<NSDictionary *, NSDictionary *> *frozenDictionaries =
        [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
            valueOptions:NSPointerFunctionsStrongMemory capacity:0];
    NSUInteger cursor = 0;
    while (cursor < body.length) {
        NSRange range = NSMakeRange(0, 0);
        NSDictionary *attributes = [storage attributesAtIndex:cursor effectiveRange:&range] ?: @{};
        range = NSIntersectionRange(range, NSMakeRange(0, body.length));
        if (range.location != cursor || range.length == 0)
            return nil;
        NSDictionary *frozenValue = [frozenDictionaries objectForKey:attributes];
        if (!frozenValue) {
            frozenValue = CjguiFreezeRasterAttributeValue(attributes, 0);
            if (![frozenValue isKindOfClass:NSDictionary.class]) return nil;
            if (frozenDictionaries.count < 64)
                [frozenDictionaries setObject:frozenValue forKey:attributes];
        }
        NSDictionary *run = @{ @"range": [NSValue valueWithRange:range], @"attributes": frozenValue };
        [runs addObject:run];
        [frozenBody setAttributes:frozenValue range:range];
        cursor = NSMaxRange(range);
    }
    if (outAttributedBody) *outAttributedBody = [frozenBody copy];
    return [runs copy];
}

// Count the actual closed immutable input tree without archiving or copying it
// again on the main thread. Payload lengths and collection cardinalities are
// exact; fixed per-object/map costs are intentionally conservative. Unknown
// values fail admission instead of being charged as zero.
static BOOL CjguiFrozenRasterValueBytes(id value, NSUInteger depth,
    NSHashTable *seenSharedValues, uint64_t *outBytes, uint64_t *outContainerBytes) {
    if (outBytes) *outBytes = 0;
    if (outContainerBytes) *outContainerBytes = 0;
    if (!value || !seenSharedValues || !outBytes || !outContainerBytes || depth > 24) return NO;
    uint64_t bytes = 0, containerBytes = 0;
    BOOL shareableLeaf = [value isKindOfClass:NSString.class] || [value isKindOfClass:NSData.class] ||
        [value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSFont.class] ||
        [value isKindOfClass:NSColor.class] || [value isKindOfClass:NSParagraphStyle.class] ||
        [value isKindOfClass:NSNull.class];
    if (shareableLeaf && [seenSharedValues containsObject:value]) return YES;
    if (shareableLeaf) [seenSharedValues addObject:value];
    if ([value isKindOfClass:NSString.class]) {
        NSUInteger length = [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        bytes = CjguiSaturatingAddU64(32u, (uint64_t)length);
    } else if ([value isKindOfClass:NSData.class]) {
        bytes = CjguiSaturatingAddU64(32u, (uint64_t)[value length]);
    } else if ([value isKindOfClass:NSNumber.class]) {
        bytes = 32u;
    } else if ([value isKindOfClass:NSFont.class]) {
        NSFont *font = value;
        NSUInteger name = [font.fontName lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        NSUInteger family = [font.familyName lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        bytes = CjguiSaturatingAddU64(256u, CjguiSaturatingAddU64(name, family));
    } else if ([value isKindOfClass:NSColor.class]) {
        bytes = 256u;
    } else if ([value isKindOfClass:NSParagraphStyle.class]) {
        NSParagraphStyle *paragraph = value;
        bytes = CjguiSaturatingAddU64(256u, (uint64_t)paragraph.tabStops.count * 64u);
    } else if ([value isKindOfClass:NSValue.class]) {
        NSValue *boxed = value;
        const char *type = boxed.objCType;
        NSUInteger typeBytes = type ? strlen(type) : NSUIntegerMax;
        NSUInteger payloadBytes = 0;
        if (type) NSGetSizeAndAlignment(type, &payloadBytes, NULL);
        if (typeBytes == NSUIntegerMax || payloadBytes == NSUIntegerMax) return NO;
        bytes = CjguiSaturatingAddU64(48u, CjguiSaturatingAddU64(typeBytes, payloadBytes));
        containerBytes = bytes;
    } else if ([value isKindOfClass:NSArray.class]) {
        bytes = CjguiSaturatingAddU64(32u, (uint64_t)[value count] * 16u);
        containerBytes = bytes;
        for (id item in value) {
            uint64_t child = 0, childContainer = 0;
            if (!CjguiFrozenRasterValueBytes(item, depth + 1, seenSharedValues, &child, &childContainer)) return NO;
            bytes = CjguiSaturatingAddU64(bytes, child);
            containerBytes = CjguiSaturatingAddU64(containerBytes, childContainer);
        }
    } else if ([value isKindOfClass:NSDictionary.class]) {
        bytes = CjguiSaturatingAddU64(48u, (uint64_t)[value count] * 32u);
        containerBytes = bytes;
        for (id key in value) {
            if (![key isKindOfClass:NSString.class]) return NO;
            uint64_t keyBytes = 0, keyContainer = 0, child = 0, childContainer = 0;
            if (!CjguiFrozenRasterValueBytes(key, depth + 1, seenSharedValues, &keyBytes, &keyContainer) ||
                !CjguiFrozenRasterValueBytes(value[key], depth + 1, seenSharedValues, &child, &childContainer)) return NO;
            bytes = CjguiSaturatingAddU64(bytes, CjguiSaturatingAddU64(keyBytes, child));
            containerBytes = CjguiSaturatingAddU64(containerBytes,
                CjguiSaturatingAddU64(keyContainer, childContainer));
        }
    } else if ([value isKindOfClass:NSNull.class]) {
        bytes = 16u;
    } else {
        return NO;
    }
    if (bytes == UINT64_MAX) return NO;
    *outBytes = bytes;
    *outContainerBytes = containerBytes;
    return YES;
}

static NSArray<NSDictionary *> *CjguiFreezeTemporaryAttributeRuns(
    NSLayoutManager *layoutManager, NSUInteger length) {
    if (!layoutManager) return nil;
    NSMutableArray<NSDictionary *> *runs = [NSMutableArray array];
    NSUInteger cursor = 0;
    while (cursor < length) {
        NSRange range = NSMakeRange(0, 0);
        NSDictionary *attributes = [layoutManager temporaryAttributesAtCharacterIndex:cursor
            effectiveRange:&range];
        range = NSIntersectionRange(range, NSMakeRange(0, length));
        id frozenValue = CjguiFreezeRasterAttributeValue(attributes ?: @{}, 0);
        if (![frozenValue isKindOfClass:NSDictionary.class] || range.location != cursor || range.length == 0)
            return nil;
        [runs addObject:@{@"range": [NSValue valueWithRange:range], @"attributes": frozenValue}];
        cursor = NSMaxRange(range);
    }
    return [runs copy];
}

// Reuse only the already immutable attributed payload. Observe the current
// storage and temporary ranges on the layout's thread, including the exact
// effective range boundaries. The enclosing credential still describes the
// candidate's own container, appearance, clipping, scale and tile geometry.
static BOOL CjguiFrozenRasterAttributesMatch(NSTextStorage *storage,
    NSLayoutManager *manager, CjguiTextRasterSourceCredential *source) {
    if (!storage || !manager || !source.frozenAttributedBody ||
        ![storage.string isEqualToString:source.body]) return NO;
    NSRange body = NSMakeRange(0,storage.length);
    for (NSDictionary *run in source.attributeRuns) {
        NSRange expected = [run[@"range"] rangeValue], actual = {0};
        if (expected.location >= body.length) return NO;
        NSDictionary *attributes = [storage attributesAtIndex:expected.location effectiveRange:&actual];
        if (!NSEqualRanges(expected,NSIntersectionRange(body,actual)) ||
            ![(attributes ?: @{}) isEqualToDictionary:run[@"attributes"]]) return NO;
    }
    for (NSDictionary *run in source.temporaryAttributeRuns) {
        NSRange expected = [run[@"range"] rangeValue], actual = {0};
        if (expected.location >= body.length) return NO;
        NSDictionary *attributes = [manager temporaryAttributesAtCharacterIndex:expected.location effectiveRange:&actual];
        if (!NSEqualRanges(expected,NSIntersectionRange(body,actual)) ||
            ![(attributes ?: @{}) isEqualToDictionary:run[@"attributes"]]) return NO;
    }
    return YES;
}

static BOOL CjguiReuseFrozenStaticRasterAttributes(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{
        const char *setting = getenv("CJGUI_REUSE_FROZEN_STATIC_RASTER_ATTRIBUTES");
        enabled = !setting || strcmp(setting,"0")!=0;
    });
    return enabled;
}

static CjguiTextRasterSourceCredential *CjguiCreateTextRasterSourceCredentialWithAppearanceReason(
    CJGuiInternalComposableSceneNode *node, NSTextStorage *storage, NSLayoutManager *layoutManager,
    NSTextContainer *container, NSTextView *textView, NSString *expectedBody,
    CGFloat scale, NSRect coverage,
    NSArray<NSValue *> *tiles, NSPoint origin, CGFloat scroll,
    uint64_t bodyGeneration, uint64_t attributedGeneration, NSString *appearanceName,
    const char **refusal, CjguiTextRasterSourceCredential *retainedAttributes) {
    if (!node || !storage || !layoutManager || !container) { if (refusal) *refusal="textkit_missing"; return nil; }
    if (!isfinite(scale) || scale <= 0.0) { if (refusal) *refusal="scale"; return nil; }
    if (tiles.count == 0) { if (refusal) *refusal="tiles_empty"; return nil; }
    // The frozen painter below has no private copy contract for arbitrary
    // delegate callbacks. Keep drawing through the live path, but never issue
    // a reusable credential while either callback can affect rasterization.
    if (layoutManager.delegate || storage.delegate) { if (refusal) *refusal="delegate"; return nil; }
    NSAttributedString *frozenBody = nil;
    NSArray<NSDictionary *> *attributeRuns = nil, *temporaryRuns = nil;
    if (retainedAttributes && !textView &&
        CjguiFrozenRasterAttributesMatch(storage,layoutManager,retainedAttributes)) {
        attributeRuns = retainedAttributes.attributeRuns;
        temporaryRuns = retainedAttributes.temporaryAttributeRuns;
        frozenBody = retainedAttributes.frozenAttributedBody;
    } else {
        attributeRuns = CjguiFreezeRasterAttributeRuns(storage, &frozenBody);
        temporaryRuns = CjguiFreezeTemporaryAttributeRuns(layoutManager, storage.length);
    }
    NSString *body = expectedBody ?: node.value ?: @"";
    if (!attributeRuns || !frozenBody) { if (refusal) *refusal="attributes"; return nil; }
    if (!temporaryRuns) { if (refusal) *refusal="temporary_attributes"; return nil; }
    if (![frozenBody.string isEqualToString:body]) { if (refusal) *refusal="body_mismatch"; return nil; }
    NSRect bounds = NSMakeRect(0, 0, node.node.width, node.node.height);
    NSRect textRect = CjguiComposableContentTextRect(node);
    NSAppearance *appearance = textView.effectiveAppearance;
    NSString *resolvedAppearanceName = appearanceName;
    if (!resolvedAppearanceName && appearance) resolvedAppearanceName = appearance.name;
    if (!resolvedAppearanceName && CjguiIsMainThread()) {
        appearance = NSApp.effectiveAppearance;
        resolvedAppearanceName = appearance.name;
    }
    NSDictionary *viewTyping = textView ?
        CjguiFreezeRasterAttributeValue(textView.typingAttributes ?: @{}, 0) : @{};
    if (![viewTyping isKindOfClass:NSDictionary.class]) { if (refusal) *refusal="typing_attributes"; return nil; }
    NSDictionary *layout = @{
        @"node_id": @(node.node.nodeId), @"resource_id": @(node.node.resourceId),
        @"kind": @(node.node.nodeKind),
        @"body": body, @"bounds": [NSValue valueWithRect:bounds],
        @"text_rect": [NSValue valueWithRect:textRect],
        @"content_align_x": @(node.node.contentAlignX), @"content_align_y": @(node.node.contentAlignY),
        @"coverage": [NSValue valueWithRect:coverage],
        @"origin": [NSValue valueWithPoint:origin], @"tiles": [tiles copy], @"scale": @(scale),
        @"scroll": @(scroll), @"line_height_points": @(node.node.lineHeightPoints),
        @"node_x": @(node.node.x), @"node_y": @(node.node.y),
        @"clip_x": @(node.node.clipX), @"clip_y": @(node.node.clipY),
        @"clip_width": @(node.node.clipWidth), @"clip_height": @(node.node.clipHeight),
        @"translate_x": @(node.geometry.translateX), @"translate_y": @(node.geometry.translateY),
        @"font_size": @(node.node.fontSize), @"font_weight": @(node.node.fontWeight),
        @"font_family": @(node.node.fontFamily), @"text_rgb": @[@(node.node.textRed), @(node.node.textGreen), @(node.node.textBlue)],
        @"container_size": [NSValue valueWithSize:container.containerSize],
        @"container_padding": @(container.lineFragmentPadding),
        @"container_line_break": @(container.lineBreakMode),
        @"container_max_lines": @(container.maximumNumberOfLines),
        @"container_tracks_width": @(container.widthTracksTextView),
        @"container_tracks_height": @(container.heightTracksTextView),
        @"lm_noncontiguous": @(layoutManager.allowsNonContiguousLayout),
        // An editable input's frozen painter must answer scroll/visible-rect
        // mapping from exact prefix geometry. Non-contiguous layout only
        // estimates line origins ahead of the laid-out band, which made the
        // sealed draw map a mid-body scroll to a different character than the
        // live caret/selection (issue 04745be1). Detached (input == nil)
        // painters keep the historical flag; their worker lays the whole body
        // out incrementally before raster upload.
        @"sealed_contiguous_input": @(textView != nil),
        @"lm_background": @(layoutManager.backgroundLayoutEnabled),
        @"lm_font_leading": @(layoutManager.usesFontLeading),
        @"lm_invisible": @(layoutManager.showsInvisibleCharacters),
        @"lm_controls": @(layoutManager.showsControlCharacters),
        @"lm_delegate": @((uintptr_t)(__bridge void *)layoutManager.delegate),
        @"storage_delegate": @((uintptr_t)(__bridge void *)storage.delegate),
        @"container": @((uintptr_t)(__bridge void *)container),
        @"text_view": @((uintptr_t)(__bridge void *)textView),
        @"typing_attributes": viewTyping,
        @"text_container_inset": textView ? [NSValue valueWithSize:textView.textContainerInset] : [NSValue valueWithSize:NSZeroSize],
        @"appearance": resolvedAppearanceName ?: @"",
        @"bitmap_context": @"sRGB;BGRA-premultiplied-first;byte-order-little;flipped;glyph-background-then-glyph"
    };
    if (node.node.textOverflow == 1 &&
        (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
         node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON)) {
        // Transport only an immutable declaration. The sealed painter creates
        // its own terminal TextKit line on its existing owning thread.
        NSMutableDictionary *withOverflow = [layout mutableCopy];
        withOverflow[@"readonly_tail_ellipsis"] = @YES;
        layout = [withOverflow copy];
    }
    return [[CjguiTextRasterSourceCredential alloc] initWithBody:body
        attributeRuns:attributeRuns frozenAttributedBody:frozenBody temporaryAttributeRuns:temporaryRuns
        layoutDescription:layout tiles:tiles coverage:coverage origin:origin scale:scale
        bodyGeneration:bodyGeneration attributedGeneration:attributedGeneration];
}

static CjguiTextRasterSourceCredential *CjguiCreateTextRasterSourceCredentialWithAppearance(
    CJGuiInternalComposableSceneNode *node, NSTextStorage *storage, NSLayoutManager *layoutManager,
    NSTextContainer *container, NSTextView *textView, NSString *expectedBody, CGFloat scale, NSRect coverage,
    NSArray<NSValue *> *tiles, NSPoint origin, CGFloat scroll, uint64_t bodyGeneration,
    uint64_t attributedGeneration, NSString *appearanceName) {
    return CjguiCreateTextRasterSourceCredentialWithAppearanceReason(node,storage,layoutManager,container,
        textView,expectedBody,scale,coverage,tiles,origin,scroll,bodyGeneration,attributedGeneration,appearanceName,NULL,nil);
}

static CjguiTextRasterSourceCredential *CjguiCreateTextRasterSourceCredential(
    CJGuiInternalComposableSceneNode *node, NSTextStorage *storage, NSLayoutManager *layoutManager,
    NSTextContainer *container, NSTextView *textView, NSString *expectedBody,
    CGFloat scale, NSRect coverage,
    NSArray<NSValue *> *tiles, NSPoint origin, CGFloat scroll,
    uint64_t bodyGeneration, uint64_t attributedGeneration) {
    return CjguiCreateTextRasterSourceCredentialWithAppearance(node, storage, layoutManager,
        container, textView, expectedBody, scale, coverage, tiles, origin, scroll,
        bodyGeneration, attributedGeneration, nil);
}

static BOOL CjguiTextRasterSourceCredentialsEqual(CjguiTextRasterSourceCredential *left,
                                                   CjguiTextRasterSourceCredential *right) {
    if (!left || !right) return NO;
    return [left.body isEqualToString:right.body] &&
        [left.attributeRuns isEqualToArray:right.attributeRuns] &&
        [left.temporaryAttributeRuns isEqualToArray:right.temporaryAttributeRuns] &&
        [left.layoutDescription isEqualToDictionary:right.layoutDescription] &&
        [left.tiles isEqualToArray:right.tiles] && NSEqualRects(left.coverage, right.coverage) &&
        NSEqualPoints(left.origin, right.origin) && left.scale == right.scale;
}

// Static TEXT tiles contain node-local glyph pixels. The visual shader applies
// the current scroll translation after rasterization; it is not an input to
// the sealed TextKit painter. Keep the complete source/geometry credential for
// publication and input. Only immutable TEXT/button glyph pixels may be reused
// in local coordinates: moving origin/ancestor clips are applied by the visual
// shader, never baked into these tiles. All raster/layout dependencies and the
// existing texture key/coverage admission remain exact.
static BOOL CjguiComposableHasImmutableTextPixels(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON;
}

static BOOL CjguiStaticTextRasterBasisEqual(CjguiTextRasterSourceCredential *left,
    CjguiTextRasterSourceCredential *right) {
    uint32_t kind = [left.layoutDescription[@"kind"] unsignedIntValue];
    if (!left || !right ||
        !CjguiComposableHasImmutableTextPixels(kind) ||
        kind != [right.layoutDescription[@"kind"] unsignedIntValue] ||
        !isfinite(left.origin.x) || !isfinite(left.origin.y) ||
        !isfinite(right.origin.x) || !isfinite(right.origin.y)) return NO;
    if (![left.body isEqualToString:right.body] ||
        ![left.attributeRuns isEqualToArray:right.attributeRuns] ||
        ![left.temporaryAttributeRuns isEqualToArray:right.temporaryAttributeRuns] ||
        left.scale != right.scale || left.layoutDescription.count != right.layoutDescription.count) return NO;
    // The complete credentials still describe the current clip and tile set.
    // Check tile coordinates separately for each texture that will be drawn.
    for (NSString *key in left.layoutDescription) {
        id before = left.layoutDescription[key], after = right.layoutDescription[key];
        // These duplicate the local-coordinate proof above, not a new source
        // credential. The caller publishes the current complete credential.
        if ([key isEqualToString:@"origin"] || [key isEqualToString:@"coverage"] ||
            [key isEqualToString:@"tiles"]) continue;
        if ([key isEqualToString:@"node_x"] || [key isEqualToString:@"node_y"]) {
            BOOL x = [key isEqualToString:@"node_x"];
            if (![before isKindOfClass:NSNumber.class] || ![after isKindOfClass:NSNumber.class] ||
                [before doubleValue] != (x ? left.origin.x : left.origin.y) ||
                [after doubleValue] != (x ? right.origin.x : right.origin.y)) return NO;
        } else if ([key isEqualToString:@"translate_x"] || [key isEqualToString:@"translate_y"] ||
                   [key isEqualToString:@"clip_x"] || [key isEqualToString:@"clip_y"] ||
                   [key isEqualToString:@"clip_width"] || [key isEqualToString:@"clip_height"]) {
            if (![before isKindOfClass:NSNumber.class] || ![after isKindOfClass:NSNumber.class] ||
                !isfinite([before doubleValue]) || !isfinite([after doubleValue])) return NO;
        } else if (![before isEqual:after]) {
            return NO;
        }
    }
    return YES;
}

static BOOL CjguiStaticTextRasterPixelsEqual(CjguiTextRasterSourceCredential *left,
    CjguiTextRasterSourceCredential *right) {
    if (left.tiles.count != right.tiles.count || !CjguiStaticTextRasterBasisEqual(left, right)) return NO;
    for (NSUInteger i = 0; i < left.tiles.count; i++) {
        if (!NSEqualRects(NSOffsetRect(left.tiles[i].rectValue, -left.origin.x, -left.origin.y),
                         NSOffsetRect(right.tiles[i].rectValue, -right.origin.x, -right.origin.y))) return NO;
    }
    return YES;
}

// Shared by private preparation and ordinary synchronous scene preparation.
// A retained TextKit graph stays immutable; only the candidate gets a current
// complete source credential and placement after its glyph pixels qualify.
static BOOL CjguiTextRasterPixelsEqual(CjguiTextRasterSourceCredential *left,
    CjguiTextRasterSourceCredential *right) {
    return CjguiTextRasterSourceCredentialsEqual(left, right) || CjguiStaticTextRasterPixelsEqual(left, right);
}

static CjguiTextRasterSourceCredential *CjguiRetainedLayoutRasterSource(
    CJGuiInternalComposableSceneNode *node, CGFloat scale, NSString *text,
    NSRect coverage, NSArray<NSValue *> *tiles) {
    CjguiPreparedTextNodeLayout *layout = node.preparedTextLayout;
    CGFloat width = (CGFloat)node.node.width - 14.0;
    if (!layout.container || fabs(layout.container.size.width - width) >= 0.001) return nil;
    if (layout.contentAlignX != node.node.contentAlignX ||
        layout.contentAlignY != node.node.contentAlignY) return nil;
    // Width alone does not describe the text box: CENTER/END change the
    // vertical origin/height at the same width. A retained layout whose text
    // rect no longer matches the current declaration must not source pixels.
    NSRect expectedTextRect = CjguiComposableContentTextRect(node);
    if (fabs(layout.textRect.origin.x - expectedTextRect.origin.x) >= 0.001 ||
        fabs(layout.textRect.origin.y - expectedTextRect.origin.y) >= 0.001 ||
        fabs(layout.textRect.size.width - expectedTextRect.size.width) >= 0.001 ||
        fabs(layout.textRect.size.height - expectedTextRect.size.height) >= 0.001) return nil;
    CGFloat scroll = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        isfinite(node.multilineTextureScroll) ? MAX(0.0, node.multilineTextureScroll) : 0.0;
    CjguiTextRasterSourceCredential *retained = nil;
    if (CjguiReuseFrozenStaticRasterAttributes() && !layout.paintOverlay &&
        CjguiComposableHasImmutableTextPixels(node.node.nodeKind)) {
        CjguiTextRasterSourceCredential *cached = node.textTextureSourceCredential;
        if ([cached.layoutDescription[@"container"] unsignedLongLongValue] ==
            (uintptr_t)(__bridge void *)layout.container) retained = cached;
    }
    return CjguiCreateTextRasterSourceCredentialWithAppearanceReason(node, layout.storage, layout.layoutManager,
        layout.container, nil, text, scale, coverage, tiles, NSMakePoint(node.node.x, node.node.y),
        scroll, 0, 0, nil, NULL, retained);
}

static void CjguiAdoptRetainedTextRasterSource(CJGuiInternalComposableSceneNode *candidate,
    CjguiTextRasterSourceCredential *source, NSArray<NSValue *> *tiles) {
    candidate.textTileRects = tiles.count > 1 ? tiles : nil;
    candidate.textTextureRect = tiles.count == 1 ? tiles.firstObject.rectValue : CjguiComposableTextTileUnion(tiles);
    candidate.textTileLayoutOrigin = NSMakePoint(candidate.node.x, candidate.node.y);
    candidate.textTextureSourceCredential = source;
}

static BOOL CjguiAdoptCoveredStaticTextSubset(CJGuiInternalComposableSceneNode *node,
    CjguiTextRasterSourceCredential *current, NSString *key, uint64_t plannedBytes) {
    CjguiTextRasterSourceCredential *previous = node.textTextureSourceCredential;
    NSArray<NSValue *> *tiles = current.tiles;
    if (!tiles.count || tiles.count >= previous.tiles.count ||
        previous.tiles.count > 64 || previous.tiles.count != node.textTileTextures.count) return NO;
    static dispatch_once_t once;
    static BOOL enabled = YES;
    dispatch_once(&once, ^{
        const char *setting = getenv("CJGUI_STATIC_TEXT_SUBSET_REUSE");
        enabled = !setting || strcmp(setting, "0") != 0;
    });
    if (!enabled || ![previous.tiles isEqualToArray:node.textTileRects] ||
        !NSEqualPoints(previous.origin, node.textTileLayoutOrigin) || node.preparedTextLayout.paintOverlay ||
        !CjguiStaticTextRasterBasisEqual(previous, current)) return NO;
    NSMutableArray<id<MTLTexture>> *textures = [NSMutableArray arrayWithCapacity:tiles.count];
    uint64_t bytes = 0;
    for (NSValue *tile in tiles) {
        id<MTLTexture> texture = CjguiComposableRetainedTextTile(node, key, tile.rectValue, current.scale);
        if (!texture) return NO;
        bytes += (uint64_t)texture.width * (uint64_t)texture.height * 4u;
        [textures addObject:texture];
    }
    if (bytes != plannedBytes) return NO;
    // The candidate drops its extra holds. The previous accepted scene and
    // already submitted GPU frames retain all their own textures.
    node.textTexture = textures.count == 1 ? textures.firstObject : nil;
    node.textTileTextures = textures.count > 1 ? [textures copy] : nil;
    node.textTextureByteCount = bytes;
    CjguiAdoptRetainedTextRasterSource(node, current, tiles);
    return YES;
}

static BOOL CjguiTextRasterSourceCanSeal(CjguiTextRasterSourceCredential *source) {
    if (!source || !source.frozenAttributedBody || !source.layoutDescription) return NO;
    NSDictionary *description = source.layoutDescription;
    return [description[@"container_size"] isKindOfClass:NSValue.class] &&
        [description[@"container_line_break"] isKindOfClass:NSNumber.class] &&
        [description[@"container_max_lines"] isKindOfClass:NSNumber.class] &&
        [description[@"container_padding"] isKindOfClass:NSNumber.class] &&
        [description[@"container_tracks_width"] isKindOfClass:NSNumber.class] &&
        [description[@"container_tracks_height"] isKindOfClass:NSNumber.class] &&
        [description[@"text_rect"] isKindOfClass:NSValue.class] &&
