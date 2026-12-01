#pragma once

#import <AppKit/AppKit.h>
#import "cjgui_macos_native_private.h"
#import "cjgui_macos_textkit_layout.h"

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
typedef NS_ENUM(uint32_t, CjguiTextPreparationWorkerState) {
    CjguiTextPreparationWorkerStateQueued = 0,
    CjguiTextPreparationWorkerStateRunning = 1,
    CjguiTextPreparationWorkerStateReady = 2,
    CjguiTextPreparationWorkerStateFailed = 3,
    CjguiTextPreparationWorkerStateCancelled = 4
};

@interface CjguiTextPreparationWorkerJob : NSObject
@property(nonatomic, readonly, assign) uint64_t generation;
@property(nonatomic, readonly, assign) uint64_t reservedBytes;
@property(nonatomic, readonly, assign) NSUInteger slotIndex;
@property(nonatomic, readonly, strong) CjguiTextPreparationWorkerInput *input;
@property(nonatomic, readonly, strong) CjguiPreparedTextNodeLayout *sourceLayout;
@property(nonatomic, readonly, strong) CjguiPreparedTextNodeLayout *painter;
@property(nonatomic, readonly, strong) CjguiTextRasterSourceCredential *sourceCredential;
@property(nonatomic, readonly, assign) NSRect coverage;
@property(nonatomic, readonly, copy) NSArray<NSValue *> *tiles;
@property(nonatomic, readonly, assign) NSSize measuredExtent;
@property(nonatomic, readonly, assign) uint64_t plannedBytes;
@property(nonatomic, readonly, assign) uint64_t workerStartedMicros;
@property(nonatomic, readonly, assign) uint64_t workerCompletedMicros;
// Diagnostic identity is copied at the actual B submission, never guessed
// from whichever candidate happens to be current when its worker completes.
@property(nonatomic, readonly, assign) uint64_t traceTransferId;
@property(nonatomic, readonly, assign) uint64_t traceOwnerTurn;
@property(nonatomic, readonly, assign) CjguiTextPreparationWorkerState state;
@property(nonatomic, readonly, assign) BOOL workerLive;
@property(nonatomic, readonly, assign) BOOL consumerLive;
@property(nonatomic, readonly, assign) BOOL cancelled;
@property(nonatomic, readonly, copy) NSString *failure;
@end

// The main-thread consumer retains its bounded wait identity and job here.
// The scheduler owns admission, cancellation and retirement of each lease.
__attribute__((visibility("hidden")))
@interface CjguiTextWorkReservation : NSObject
@property(nonatomic, readonly) CjguiTextPreparationWorkerJob *job;
@property(nonatomic, readonly) CjguiTextPreparationWorkerInput *pendingInput;
@property(nonatomic, readonly) uint64_t pendingBytes;
@property(nonatomic, readonly) uint64_t waitingTicket;
@property(nonatomic, readonly) uint64_t reservedBytes;
- (instancetype)initWithSession:(uint64_t)token generation:(uint64_t)generation
                    preparation:(uint64_t)preparation;
@end

enum {
    CjguiTextPreparationWorkerSlotCount = 2,
    CjguiTextPreparationWorkerWaiterCapacity = 4,
    CjguiTextPreparationWorkerMaxUtf16Length = 32768,
    CjguiTextPreparationWorkerMaxBytesPerJob = 16 * 1024 * 1024,
    CjguiTextPreparationWorkerMaxReservedBytes = 32 * 1024 * 1024
};
typedef NS_ENUM(uint32_t, CjguiTextPreparationAdmission) {
    CjguiTextPreparationAdmissionStarted = 1,
    CjguiTextPreparationAdmissionWaiting = 2,
    CjguiTextPreparationAdmissionNotAdmitted = 3
};

typedef struct {
    __strong CjguiTextPreparationWorkerInput *input;
    __strong CjguiPreparedTextNodeLayout *source;
    __strong CjguiPreparedTextNodeLayout *painter;
    __strong CjguiTextRasterSourceCredential *credential;
    __strong NSArray<NSValue *> *tiles;
    __strong NSString *failure;
    NSRect coverage;
    NSSize extent;
    uint64_t plannedBytes;
    CjguiTextPreparationWorkerState state;
} CjguiTextWorkResult;

// The worker receives a frozen input and publishes a product without a
// session or an accepted scene. The main-thread caller adopts after proof.
typedef void (*CjguiTextWorkCompute)(CjguiTextPreparationWorkerJob *,
    CjguiTextPreparationWorkerInput *, CjguiTextWorkResult *);

CJGUI_MACOS_NATIVE_PRIVATE CjguiTextPreparationAdmission CjguiTextWorkStart(
    CjguiTextWorkReservation *reservation, CjguiTextPreparationWorkerInput *input,
    uint64_t reservedBytes, uint64_t transferId, uint64_t ownerTurn, BOOL traceLaunch,
    CjguiTextWorkCompute compute);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkClearPendingInput(CjguiTextWorkReservation *reservation);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkCancel(CjguiTextWorkReservation *reservation);
CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiTextWorkFinish(CjguiTextWorkReservation *reservation,
    BOOL keepCharge);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkReleaseDetachedCharge(uint64_t charge);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiTextWorkReadResult(CjguiTextPreparationWorkerJob *job,
    CjguiTextWorkResult *out);
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiTextWorkIsLive(CjguiTextPreparationWorkerJob *job);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkTimes(CjguiTextPreparationWorkerJob *job,
    uint64_t *startedMicros, uint64_t *completedMicros);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiTextWorkVisitJobs(
    NS_NOESCAPE void (^visit)(CjguiTextPreparationWorkerJob *));

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiSelectionBWorkerTrace(CjguiTextPreparationWorkerJob *job,
    CjguiTextPreparationWorkerInput *input, uint32_t kind, uint32_t phase, uint64_t span);
