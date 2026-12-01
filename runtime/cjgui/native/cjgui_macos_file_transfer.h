#pragma once

#import "cjgui_internal_renderer.h"
#import "cjgui_macos_native_private.h"
#import <AppKit/NSPasteboard.h>
#include <dispatch/dispatch.h>

@class CJGuiInternalTransferDeliveryIdentity;

@interface CJGuiInternalFileTransferOperation : NSObject
@property(nonatomic, strong) NSURL *url;
@property(nonatomic, copy) NSArray<NSURL *> *imageURLs;
@property(nonatomic, copy) NSData *clipboardImage;
@property(nonatomic, copy) NSString *transferFormat;
@property(nonatomic, assign) uint32_t dropTextOffset16;
@property(nonatomic, assign) uint64_t sessionToken;
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) uint64_t eventId;
@property(nonatomic, strong) CJGuiInternalTransferDeliveryIdentity *deliveryIdentity;
@property(nonatomic, assign) uint32_t eventKind;
@property(nonatomic, assign) CjguiInternalRendererComposableDataTransferItem target;
@property(atomic, assign) BOOL cancelled;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, strong) dispatch_semaphore_t testReadGate;
@property(nonatomic, strong) dispatch_semaphore_t testReadEntered;
@property(nonatomic, assign) BOOL testPauseAfterFirstRead;
#endif
@end
typedef void (*CjguiFileTransferCompletion)(CJGuiInternalFileTransferOperation *operation,
    BOOL batch, NSUInteger reservedBytes, NSData *bytes, NSString *reason, uint64_t readMicros, uint64_t copyMicros);

// Main owns the reservations. The reader holds the frozen operation only and
// returns it to the host for generation validation and terminal FIFO entry.
__attribute__((visibility("hidden")))
@interface CjguiFileTransferQueue : NSObject
@property(nonatomic, readonly) NSUInteger count;
- (NSUInteger)reservedBytesForImageBatch:(BOOL)batch;
- (void)startOperation:(CJGuiInternalFileTransferOperation *)operation reservedBytes:(NSUInteger)reservedBytes
             imageBatch:(BOOL)batch completion:(CjguiFileTransferCompletion)completion;
- (BOOL)consumeOperation:(CJGuiInternalFileTransferOperation *)operation reservedBytes:(NSUInteger)reservedBytes
               imageBatch:(BOOL)batch;
- (void)cancelAll;
#ifdef CJGUI_INTERNAL_TESTING
- (CJGuiInternalFileTransferOperation *)objectAtIndexedSubscript:(NSUInteger)index;
#endif
@end

CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiCaptureFileTransferSource(NSPasteboard *pasteboard, BOOL batch,
    NSUInteger reserved, NSUInteger limit, NSURL **outURL, NSArray<NSURL *> **outImageURLs, NSData **outClipboardImage);
