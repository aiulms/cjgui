#pragma once

#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"
#import <AppKit/NSPasteboard.h>
#include <dispatch/dispatch.h>

@class CJGuiInternalTransferDeliveryIdentity, CJGuiInternalQueuedInteraction;
@class CjguiTransferDeclarations;

@interface CJGuiInternalComposableDataTransferItem : NSObject
#if defined(CJGUI_INTERNAL_TESTING) || defined(CJGUI_MACOS_DIRECT_RENDERER_FIXTURE)
@property(nonatomic, assign) CjguiInternalRendererComposableDataTransferItem item;
@property(nonatomic, copy) NSString *format;
@property(nonatomic, copy) NSString *payload;
@property(nonatomic, copy) NSData *binaryPayload;
@property(nonatomic, copy) NSString *sourceKind;
@property(nonatomic, copy) NSString *sourceIdentity;
#else
@property(nonatomic, readonly) CjguiInternalRendererComposableDataTransferItem item;
@property(nonatomic, copy, readonly) NSString *format;
@property(nonatomic, copy, readonly) NSString *payload;
@property(nonatomic, copy, readonly) NSData *binaryPayload;
@property(nonatomic, copy, readonly) NSString *sourceKind;
@property(nonatomic, copy, readonly) NSString *sourceIdentity;
#endif
@end

@interface CJGuiInternalFileTransferOperation : NSObject
@property(nonatomic, readonly) uint64_t sessionToken;
@property(nonatomic, readonly) uint64_t sessionGeneration;
@end
typedef void (*CjguiFileTransferCompletion)(CJGuiInternalFileTransferOperation *operation,
    BOOL batch, NSUInteger reservedBytes, NSData *bytes, NSString *reason, uint64_t readMicros, uint64_t copyMicros);

// Only the session owning the ordinary input FIFO can admit a frozen transfer
// into it. Registry-wide accounting still uses the live sessions and queues.
@protocol CjguiMacTransferHost <NSObject>
- (BOOL)stagedNodeMatchesTransfer:(const CjguiInternalRendererComposableDataTransferItem *)item;
- (BOOL)canRetainTransferBytes:(NSUInteger)bytes format:(NSString *)format;
- (BOOL)appendFrozenTransfer:(CJGuiInternalQueuedInteraction *)interaction;
- (void)noteTransferWork;
@end

// Main-thread owner of transfer declarations, read reservations, terminal
// facts and the payload held until the next owner pump.
__attribute__((visibility("hidden")))
@interface CjguiMacTransferOwner : NSObject
- (instancetype)initWithHost:(id<CjguiMacTransferHost>)host;
- (void)startScene:(uint64_t)version;
- (CjguiInternalRendererStatus)configureScene:(uint64_t)version count:(uint32_t)count;
- (CjguiInternalRendererStatus)setStagedItem:(const CjguiInternalRendererComposableDataTransferItem *)item
    atIndex:(uint32_t)index scene:(uint64_t)version format:(const char *)format payload:(const char *)payload
    sourceKind:(const char *)sourceKind sourceIdentity:(const char *)sourceIdentity;
- (CjguiInternalRendererStatus)setStagedBytes:(const uint8_t *)bytes length:(uint32_t)length atIndex:(uint32_t)index;
- (BOOL)stagingIsCompleteForScene:(uint64_t)version;
- (CjguiTransferDeclarations *)snapshotAcceptedDeclarations;
- (void)acceptStagedDeclarations;
- (void)restoreAcceptedDeclarations:(CjguiTransferDeclarations *)snapshot;
@property(nonatomic, readonly) uint64_t acceptedVersion;
- (NSArray<NSPasteboardType> *)acceptedDragTypes;
- (void)retireDeclarations;
- (CJGuiInternalComposableDataTransferItem *)itemForNode:(uint64_t)nodeId resource:(int64_t)resourceId
    kind:(uint32_t)nodeKind role:(uint32_t)role scene:(uint64_t)sceneVersion;

- (CJGuiInternalTransferDeliveryIdentity *)prepareDirectDelivery;
- (void)stampDirectDelivery:(CJGuiInternalTransferDeliveryIdentity *)identity on:(CJGuiInternalQueuedInteraction *)interaction
    item:(CJGuiInternalComposableDataTransferItem *)item bytes:(NSData *)bytes
    sourceKind:(NSString *)sourceKind sourceIdentity:(NSString *)sourceIdentity sourceId:(int64_t)sourceId;
- (BOOL)enqueueOwnedTextPasteCapacityRefusal:(CjguiInternalRendererComposableDataTransferItem)target
    sourceResourceId:(int64_t)sourceResourceId;
- (BOOL)chargeRetainedBytesAgainst:(NSUInteger *)remaining forImageBatch:(BOOL)batch
                             queue:(id<NSFastEnumeration>)queue;
- (CjguiInternalRendererStatus)beginFileTransfer:(CJGuiInternalComposableDataTransferItem *)item
    pasteboard:(NSPasteboard *)pasteboard kind:(uint32_t)kind dropOffset:(uint32_t)dropOffset
    session:(uint64_t)session generation:(uint64_t)generation completion:(CjguiFileTransferCompletion)completion;
- (void)finishFileTransfer:(CJGuiInternalFileTransferOperation *)operation batch:(BOOL)batch
    reservedBytes:(NSUInteger)reservedBytes bytes:(NSData *)bytes reason:(NSString *)reason
    readMicros:(uint64_t)readMicros copyMicros:(uint64_t)copyMicros;
@property(nonatomic, readonly) NSUInteger pendingFileReadCount;
@property(nonatomic, readonly) NSUInteger pendingTerminalCount;
- (CJGuiInternalQueuedInteraction *)takePendingTerminal;
- (void)cancelPendingTransfers;

- (void)recordPumpedInteraction:(CJGuiInternalQueuedInteraction *)interaction;
- (void)clearPumpedReceiptResettingOrdinal:(BOOL)resetOrdinal;
@property(nonatomic, readonly) const char *pumpedFormat;
@property(nonatomic, readonly) const char *pumpedSourceKind;
@property(nonatomic, readonly) const char *pumpedSourceIdentity;
@property(nonatomic, readonly) int64_t pumpedSourceId;
@property(nonatomic, readonly) int64_t pumpedExpectedOwnerVersion;
@property(nonatomic, readonly) uint64_t pumpedDeliveryOrdinal;
- (uint32_t)pumpedLengthForEvent:(uint64_t)eventId;
- (CjguiInternalRendererStatus)copyPumpedEvent:(uint64_t)eventId bytes:(uint8_t *)outBytes capacity:(uint32_t)capacity;

#if defined(CJGUI_INTERNAL_TESTING) || defined(CJGUI_MACOS_DIRECT_RENDERER_FIXTURE)
// Legacy white-box fixtures stage raw projections directly. These methods
// adapt those test writes to the same owner without exposing production setters.
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableDataTransferItem *> *testAcceptedItems;
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableDataTransferItem *> *testStagedItems;
@property(nonatomic, assign) uint64_t testAcceptedVersion;
@property(nonatomic, assign) uint64_t testStagedVersion;
#endif
#ifdef CJGUI_INTERNAL_TESTING
- (CjguiInternalRendererStatus)holdNextReadAfterFirstChunk:(BOOL)afterFirstChunk;
- (CjguiInternalRendererStatus)waitForHeldRead;
- (CjguiInternalRendererStatus)releaseHeldRead;
#endif
@end

static NSString * const kCjguiLocalImageBatchFormat = @"application/vnd.cjgui.local-image-batch";
static const NSUInteger kCjguiLocalImageBatchMaximumBytes = 16u * 1024u * 1024u;
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDataTransferTraceEnabled(void);

CJGUI_MACOS_NATIVE_PRIVATE NSPasteboardType CjguiPasteboardTypeForDataTransferFormat(NSString *format);
