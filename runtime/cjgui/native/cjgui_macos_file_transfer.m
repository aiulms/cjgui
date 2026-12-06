#import "cjgui_macos_file_transfer.h"
#import "cjgui_macos_image_transfer_codec.h"
#import "cjgui_macos_interaction_queue.h"
#import <QuartzCore/QuartzCore.h>
#include <errno.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

@interface CJGuiInternalFileTransferOperation ()
@property(nonatomic, strong) NSURL *url;
@property(nonatomic, copy) NSArray<NSURL *> *imageURLs;
@property(nonatomic, copy) NSData *clipboardImage;
@property(nonatomic, copy) NSString *transferFormat;
@property(nonatomic, assign) uint32_t dropTextOffset16;
@property(nonatomic, assign, readwrite) uint64_t sessionToken;
@property(nonatomic, assign, readwrite) uint64_t sessionGeneration;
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

@implementation CJGuiInternalFileTransferOperation
@end

#ifdef CJGUI_INTERNAL_TESTING
static int32_t gCjguiOpenFileReadDescriptors = 0;
static int32_t gCjguiAcquiredFileReadScopes = 0;
#endif
static NSData *CjguiReadTransferFile(CJGuiInternalFileTransferOperation *operation, NSURL *url,
                                     NSUInteger limit, NSString **outFailure, uint64_t *copyMicros) {
    NSString *failure = nil;
    NSData *result = nil;
    BOOL scoped = !operation.cancelled && [url startAccessingSecurityScopedResource];
#ifdef CJGUI_INTERNAL_TESTING
    if (scoped) __sync_add_and_fetch(&gCjguiAcquiredFileReadScopes, 1);
#endif
    const char *path = url.fileSystemRepresentation;
    struct stat pathBefore = {0}, before = {0}, after = {0}, pathState = {0};
    // A FIFO without a writer blocks O_RDONLY before fstat can reject
    // it, occupying the process-wide reader queue. Preflight avoids
    // opening known special files; O_NONBLOCK closes the replacement
    // race between lstat and open. The fd is checked again below.
    int preflight = !operation.cancelled && path ? lstat(path, &pathBefore) : -1;
    int fd = preflight == 0 && S_ISREG(pathBefore.st_mode) ?
        open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK) : -1;
#ifdef CJGUI_INTERNAL_TESTING
    if (fd >= 0) __sync_add_and_fetch(&gCjguiOpenFileReadDescriptors, 1);
#endif
    struct statfs volume = {0};
    if (operation.cancelled) failure = @"file_cancelled";
    else if (preflight == 0 && !S_ISREG(pathBefore.st_mode)) failure = @"file_not_regular";
    else if (fd < 0) failure = @"file_open_failed";
    else if (fstat(fd, &before) != 0 || !S_ISREG(before.st_mode)) failure = @"file_not_regular";
    else if (before.st_dev != pathBefore.st_dev || before.st_ino != pathBefore.st_ino)
        failure = @"file_changed_during_read";
    else if (fstatfs(fd, &volume) != 0 || !(volume.f_flags & MNT_LOCAL)) failure = @"file_not_local";
    else if (before.st_size <= 0) failure = @"file_empty";
    else if ((uint64_t)before.st_size > limit) failure = @"file_payload_too_large";
    else if (operation.cancelled) failure = @"file_cancelled";
    else {
        const NSUInteger wanted = (NSUInteger)before.st_size;
        NSMutableData *buffer = [NSMutableData dataWithLength:wanted];
        if (!buffer) failure = @"file_read_allocation_failed";
        else {
            NSUInteger offset = 0;
            while (offset < wanted && !operation.cancelled) {
                ssize_t count = read(fd, (uint8_t *)buffer.mutableBytes + offset,
                                     MIN((NSUInteger)16384, wanted - offset));
                if (count < 0 && errno == EINTR) continue;
                if (count <= 0) { failure = count == 0 ? @"file_short_read" : @"file_read_failed"; break; }
                offset += (NSUInteger)count;
#ifdef CJGUI_INTERNAL_TESTING
                if (operation.testPauseAfterFirstRead && operation.testReadGate) {
                    operation.testPauseAfterFirstRead = NO;
                    dispatch_semaphore_signal(operation.testReadEntered);
                    dispatch_semaphore_wait(operation.testReadGate, DISPATCH_TIME_FOREVER);
                }
#endif
            }
            if (operation.cancelled) failure = @"file_cancelled";
            if (!failure && (offset != wanted || fstat(fd, &after) != 0 ||
                after.st_dev != before.st_dev || after.st_ino != before.st_ino ||
                after.st_size != before.st_size ||
                after.st_ctimespec.tv_sec != before.st_ctimespec.tv_sec ||
                after.st_ctimespec.tv_nsec != before.st_ctimespec.tv_nsec ||
                after.st_mtimespec.tv_sec != before.st_mtimespec.tv_sec ||
                after.st_mtimespec.tv_nsec != before.st_mtimespec.tv_nsec ||
                lstat(path, &pathState) != 0 || pathState.st_dev != before.st_dev ||
                pathState.st_ino != before.st_ino || pathState.st_size != before.st_size ||
                pathState.st_ctimespec.tv_sec != before.st_ctimespec.tv_sec ||
                pathState.st_ctimespec.tv_nsec != before.st_ctimespec.tv_nsec))
                failure = @"file_changed_during_read";
            if (!failure) {
                const uint64_t copyStartedMicros = (uint64_t)(CACurrentMediaTime() * 1000000.0);
                result = [buffer copy];
                *copyMicros = (uint64_t)(CACurrentMediaTime() * 1000000.0) - copyStartedMicros;
            }
        }
    }
    if (fd >= 0) {
        close(fd);
#ifdef CJGUI_INTERNAL_TESTING
        __sync_sub_and_fetch(&gCjguiOpenFileReadDescriptors, 1);
#endif
    }
    if (scoped) {
        [url stopAccessingSecurityScopedResource];
#ifdef CJGUI_INTERNAL_TESTING
        __sync_sub_and_fetch(&gCjguiAcquiredFileReadScopes, 1);
#endif
    }
    *outFailure = failure;
    return result;
}

static NSData *CjguiReadImageBatch(CJGuiInternalFileTransferOperation *operation, NSUInteger limit,
                                  NSString **failure, uint64_t *copyMicros) {
    uint8_t count = operation.imageURLs.count ? (uint8_t)operation.imageURLs.count : 1;
    NSMutableData *packet = [NSMutableData dataWithBytes:&count length:1];
    for (NSUInteger index = 0; index < count; index++) {
        if (operation.cancelled || limit - packet.length <= 5) { *failure = @"image_batch_stale_or_too_large"; return nil; }
        NSUInteger remaining = limit - packet.length - 5;
        NSData *bytes = operation.imageURLs.count
            ? CjguiReadTransferFile(operation, operation.imageURLs[index], remaining, failure, copyMicros)
            : operation.clipboardImage;
        if (*failure) return nil;
        uint8_t imageType = 0;
        NSData *normalized = CjguiNormalizeTransferImage(bytes, operation.imageURLs.count == 0,
            &imageType, remaining);
        if (!normalized) { *failure = @"image_data_invalid_or_too_large"; return nil; }
        uint32_t length = (uint32_t)normalized.length;
        uint8_t header[] = {imageType, (uint8_t)(length >> 24), (uint8_t)(length >> 16),
            (uint8_t)(length >> 8), (uint8_t)length};
        [packet appendBytes:header length:sizeof(header)];
        [packet appendData:normalized];
    }
    return [packet copy];
}

static void CjguiReadLocalFileAsync(CJGuiInternalFileTransferOperation *operation, BOOL batch,
    NSUInteger maximum, CjguiFileTransferCompletion completion) {
    static dispatch_queue_t fileQueue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ fileQueue = dispatch_queue_create("cjgui.local-png-read", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(fileQueue, ^{
        @autoreleasepool {
#ifdef CJGUI_INTERNAL_TESTING
            if (operation.testReadGate && !operation.testPauseAfterFirstRead) {
                dispatch_semaphore_signal(operation.testReadEntered);
                dispatch_semaphore_wait(operation.testReadGate, DISPATCH_TIME_FOREVER);
            }
#endif
            const uint64_t readStartedMicros = (uint64_t)(CACurrentMediaTime() * 1000000.0);
            uint64_t copyMicros = 0;
            NSString *failure = nil;
            NSData *result = batch ? CjguiReadImageBatch(operation, maximum, &failure, &copyMicros) :
                CjguiReadTransferFile(operation, operation.url, maximum, &failure, &copyMicros);
            const uint64_t readMicros = (uint64_t)(CACurrentMediaTime() * 1000000.0) - readStartedMicros;
            NSData *bytes = result;
            NSString *reason = failure;
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(operation, batch, maximum, bytes, reason, readMicros, copyMicros);
            });
        }
    });
}

static NSString *CjguiCaptureFileTransferSource(NSPasteboard *pasteboard, BOOL batch,
    NSUInteger reserved, NSUInteger limit, NSURL **outURL, NSArray<NSURL *> **outImageURLs, NSData **outClipboardImage) {
    NSString *reason = nil;
    NSURL *url = nil;
    NSArray<NSURL *> *imageURLs = nil;
    NSData *clipboardImage = nil;
    NSInteger changeCount = pasteboard.changeCount;
    if (batch && ![pasteboard availableTypeFromArray:@[NSPasteboardTypeFileURL]]) {
        NSPasteboardType type = [pasteboard availableTypeFromArray:@[
            NSPasteboardTypePNG, @"public.jpeg", NSPasteboardTypeTIFF]];
        if (type) clipboardImage = [pasteboard dataForType:type];
        if (!clipboardImage.length) reason = @"image_data_unavailable";
        else if (clipboardImage.length > reserved) reason = @"image_batch_too_large";
    } else {
        NSUInteger count = pasteboard.pasteboardItems.count;
        if (count == 0 || count > limit) reason = batch ? @"file_item_count_unsupported" : @"file_multiple_items_unsupported";
        else {
            NSArray<NSURL *> *urls = [pasteboard readObjectsForClasses:@[[NSURL class]]
                options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
            BOOL allFiles = urls.count == count;
            for (NSURL *candidate in urls) {
                if (![candidate isKindOfClass:[NSURL class]] || !candidate.isFileURL) { allFiles = NO; break; }
            }
            if (!allFiles) reason = @"file_url_unsupported";
            else if (batch) imageURLs = urls;
            else url = urls[0];
        }
    }
    if (pasteboard.changeCount != changeCount) reason = @"pasteboard_changed";
    *outURL = url;
    *outImageURLs = imageURLs;
    *outClipboardImage = clipboardImage;
    return reason;
}

@implementation CjguiFileTransferQueue {
    NSMutableArray<CJGuiInternalFileTransferOperation *> *_operations;
    NSUInteger _reservedPngBytes;
    NSUInteger _reservedImageBatchBytes;
}

- (instancetype)init {
    self = [super init];
    if (self) _operations = [NSMutableArray array];
    return self;
}

- (NSUInteger)count { return _operations.count; }

- (NSUInteger)reservedBytesForImageBatch:(BOOL)batch {
    return batch ? _reservedImageBatchBytes : _reservedPngBytes;
}

- (void)startOperation:(CJGuiInternalFileTransferOperation *)operation reservedBytes:(NSUInteger)reservedBytes
             imageBatch:(BOOL)batch completion:(CjguiFileTransferCompletion)completion {
    if (batch) _reservedImageBatchBytes += reservedBytes;
    else _reservedPngBytes += reservedBytes;
    [_operations addObject:operation];
    CjguiReadLocalFileAsync(operation, batch, reservedBytes, completion);
}

- (BOOL)consumeOperation:(CJGuiInternalFileTransferOperation *)operation reservedBytes:(NSUInteger)reservedBytes
               imageBatch:(BOOL)batch {
    NSUInteger index = [_operations indexOfObjectIdenticalTo:operation];
    if (index == NSNotFound) return NO;
    [_operations removeObjectAtIndex:index];
    if (batch) _reservedImageBatchBytes -= MIN(reservedBytes, _reservedImageBatchBytes);
    else _reservedPngBytes -= MIN(reservedBytes, _reservedPngBytes);
    return YES;
}

- (void)cancelAll {
    for (CJGuiInternalFileTransferOperation *operation in _operations) operation.cancelled = YES;
#ifdef CJGUI_INTERNAL_TESTING
    for (CJGuiInternalFileTransferOperation *operation in _operations)
        if (operation.testReadGate) dispatch_semaphore_signal(operation.testReadGate);
#endif
    [_operations removeAllObjects];
    _reservedPngBytes = 0;
    _reservedImageBatchBytes = 0;
}

#ifdef CJGUI_INTERNAL_TESTING
- (CJGuiInternalFileTransferOperation *)objectAtIndexedSubscript:(NSUInteger)index {
    return _operations[index];
}
#endif
@end

#ifdef CJGUI_INTERNAL_TESTING
CjguiInternalRendererStatus cjgui_internal_renderer_test_file_read_resources(
    uint32_t *outOpenDescriptors, uint32_t *outAcquiredScopes) {
    if (!outOpenDescriptors || !outAcquiredScopes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outOpenDescriptors = (uint32_t)__sync_add_and_fetch(&gCjguiOpenFileReadDescriptors, 0);
    *outAcquiredScopes = (uint32_t)__sync_add_and_fetch(&gCjguiAcquiredFileReadScopes, 0);
    return CJGUI_INTERNAL_RENDERER_OK;
}
#endif

@interface CJGuiInternalTransferDeliveryIdentity : NSObject
@property(nonatomic, assign) uint64_t firstDeliveryOrdinal;
@end
@implementation CJGuiInternalTransferDeliveryIdentity
@end

// A retained item is a native coordination record, never application state:
// its copied scalar identity must still resolve against the current committed
// scene before a paste/drop can enter the FIFO.
#ifdef CJGUI_INTERNAL_TESTING
#include <pthread.h>
// The ARC pool push/pop entry points live in libobjc but are not declared by
// the public SDK headers; test-only pool boundaries need them explicitly.
extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *pool);
// Transfer-object lifecycle ledger (test-only, C-style: the file is ObjC).
// observation ids are sequential from 1, so fixed arrays indexed by id
// represent the sets. R tracks filled-object releases only; placeholder
// releases are tracked separately so they can never mask a filled leak.
// Observation ids above the capacity invalidate the ledger explicitly.
#define CJGUI_TRANSFER_LEDGER_CAPACITY 4096
static pthread_mutex_t gTransferLedgerMutex = PTHREAD_MUTEX_INITIALIZER;
static BOOL gTransferLedgerA[CJGUI_TRANSFER_LEDGER_CAPACITY + 1];
static BOOL gTransferLedgerF[CJGUI_TRANSFER_LEDGER_CAPACITY + 1];
static BOOL gTransferLedgerR[CJGUI_TRANSFER_LEDGER_CAPACITY + 1];
static BOOL gTransferLedgerPlaceholderR[CJGUI_TRANSFER_LEDGER_CAPACITY + 1];
static unsigned gTransferLedgerReleaseCount[CJGUI_TRANSFER_LEDGER_CAPACITY + 1];
static BOOL gTransferLedgerOverflow = NO;
static id gTransferLedgerRetained = nil;
static unsigned long long gTransferLedgerRetainedId = 0;

static BOOL CjguiTransferLedgerIdInRange(unsigned long long observationId) {
    if (observationId >= 1 && observationId <= CJGUI_TRANSFER_LEDGER_CAPACITY) {
        return YES;
    }
    gTransferLedgerOverflow = YES;
    return NO;
}

void CjguiTransferLedgerMaybeRetainFilled(unsigned long long observationId, id object);

void CjguiTransferLedgerRecordInit(unsigned long long observationId) {
    pthread_mutex_lock(&gTransferLedgerMutex);
    if (CjguiTransferLedgerIdInRange(observationId)) {
        gTransferLedgerA[observationId] = YES;
    }
    pthread_mutex_unlock(&gTransferLedgerMutex);
}

void CjguiTransferLedgerRecordFill(unsigned long long observationId) {
    pthread_mutex_lock(&gTransferLedgerMutex);
    if (CjguiTransferLedgerIdInRange(observationId)) {
        gTransferLedgerF[observationId] = YES;
    }
    pthread_mutex_unlock(&gTransferLedgerMutex);
}

void CjguiTransferLedgerRecordRelease(unsigned long long observationId) {
    pthread_mutex_lock(&gTransferLedgerMutex);
    if (CjguiTransferLedgerIdInRange(observationId)) {
        gTransferLedgerReleaseCount[observationId] += 1;
        gTransferLedgerR[observationId] = YES;
    }
    pthread_mutex_unlock(&gTransferLedgerMutex);
}

void CjguiTransferLedgerRecordPlaceholderRelease(unsigned long long observationId) {
    pthread_mutex_lock(&gTransferLedgerMutex);
    if (CjguiTransferLedgerIdInRange(observationId)) {
        gTransferLedgerPlaceholderR[observationId] = YES;
    }
    pthread_mutex_unlock(&gTransferLedgerMutex);
}

// Negative-control target: parsed once from CJGUI_TRANSFER_LEAK_TEST=<N>.
// Unset disables the hook; a set-but-invalid value is a configuration error.
static long long gTransferLeakTarget = -2;  // -2 = unparsed
static unsigned long long gTransferFillCounter = 0;
static id gTransferLedgerRetainedObject = nil;  // the deliberate strong retain

long long CjguiTransferLedgerPrepareLeak(void) {
    pthread_mutex_lock(&gTransferLedgerMutex);
    if (gTransferLeakTarget != -2) {
        long long value = gTransferLeakTarget;
        pthread_mutex_unlock(&gTransferLedgerMutex);
        return value;
    }
    const char *raw = getenv("CJGUI_TRANSFER_LEAK_TEST");
    if (!raw) {
        gTransferLeakTarget = 0;
    } else {
        char *end = NULL;
        long long parsed = strtoll(raw, &end, 10);
        if (end == raw || *end != '\0' || parsed <= 0) {
            // 0, empty and malformed values are configuration errors, not a
            // silent disable.
            pthread_mutex_unlock(&gTransferLedgerMutex);
            return -1;
        }
        gTransferLeakTarget = parsed;
    }
    long long value = gTransferLeakTarget;
    pthread_mutex_unlock(&gTransferLedgerMutex);
    return value;
}

// Called by the item on its first fill. The Nth filled object is retained
// strongly for the negative control; no other object is ever retained.
void CjguiTransferLedgerMaybeRetainFilled(unsigned long long observationId, id object) {
    long long target = CjguiTransferLedgerPrepareLeak();
    if (target <= 0) {
        return;
    }
    pthread_mutex_lock(&gTransferLedgerMutex);
    gTransferFillCounter += 1;
    if (gTransferFillCounter == (unsigned long long)target) {
        gTransferLedgerRetainedObject = object;
        gTransferLedgerRetainedId = observationId;
    }
    pthread_mutex_unlock(&gTransferLedgerMutex);
}

// Drops the deliberate retain outside the ledger lock: the local strong
// reference keeps the object alive while the global is cleared, so ARC's
// release of the global cannot run dealloc (and re-enter the lock) here.
void CjguiTransferLedgerDropRetain(void) {
    id local = nil;
    pthread_mutex_lock(&gTransferLedgerMutex);
    local = gTransferLedgerRetainedObject;
    gTransferLedgerRetainedObject = nil;
    gTransferLedgerRetainedId = 0;
    pthread_mutex_unlock(&gTransferLedgerMutex);
    local = nil;  // the retained object's dealloc runs here, outside the lock
}

unsigned long long CjguiTransferLedgerRetainedId(void) {
    pthread_mutex_lock(&gTransferLedgerMutex);
    unsigned long long value = gTransferLedgerRetainedId;
    pthread_mutex_unlock(&gTransferLedgerMutex);
    return value;
}

// Verdict: 0 = pass; 1 = filled object(s) not released; 2 = double release;
// 3 = ledger capacity overflow (observation invalid).
int CjguiTransferLedgerJudge(void) {
    pthread_mutex_lock(&gTransferLedgerMutex);
    unsigned initialized = 0;
    unsigned filled = 0;
    unsigned released = 0;
    unsigned doubleReleased = 0;
    unsigned placeholdersAlive = 0;
    unsigned long long retainedId = gTransferLedgerRetainedId;
    BOOL overflow = gTransferLedgerOverflow;
    char filledNotReleased[768];
    char placeholderNotReleased[768];
    filledNotReleased[0] = '\0';
    placeholderNotReleased[0] = '\0';
    for (unsigned long long id = 1; id <= CJGUI_TRANSFER_LEDGER_CAPACITY; ++id) {
        if (gTransferLedgerA[id]) initialized += 1;
        if (gTransferLedgerF[id]) filled += 1;
        if (gTransferLedgerR[id]) released += 1;
        if (gTransferLedgerReleaseCount[id] > 1) doubleReleased += 1;
        if (gTransferLedgerF[id] && !gTransferLedgerR[id]) {
            char chunk[24];
            snprintf(chunk, sizeof(chunk), "%llu ", (unsigned long long)id);
            strncat(filledNotReleased, chunk, sizeof(filledNotReleased) - strlen(filledNotReleased) - 1);
        }
        if (gTransferLedgerA[id] && !gTransferLedgerF[id] && !gTransferLedgerPlaceholderR[id]) {
            placeholdersAlive += 1;
            char chunk[24];
            snprintf(chunk, sizeof(chunk), "%llu ", (unsigned long long)id);
            strncat(placeholderNotReleased, chunk,
                    sizeof(placeholderNotReleased) - strlen(placeholderNotReleased) - 1);
        }
    }
    pthread_mutex_unlock(&gTransferLedgerMutex);

    int verdict = 0;
    if (overflow) {
        verdict = 3;
    } else if (doubleReleased > 0) {
        verdict = 2;
    } else if (strlen(filledNotReleased) > 0) {
        verdict = 1;
    }
    // A dropped leak target is normal after the negative control releases it;
    // "the target was never hit" shows up as a balanced first judge in leak
    // mode, which the probe treats as a configuration/report failure.
    NSLog(@"cjgui: LEDGER initialized=%u filled=%u released=%u double=%u "
          @"filledNotReleased=[%s] placeholdersAlive=%u placeholderNotReleased=[%s] "
          @"retained=%llu leakTarget=%lld verdict=%d",
          initialized, filled, released, doubleReleased, filledNotReleased,
          placeholdersAlive, placeholderNotReleased,
          (unsigned long long)retainedId, gTransferLeakTarget, verdict);
    return verdict;
}

// Real autorelease-pool boundaries for the test probe. Push/pop must run on
// the same thread; popping from another thread is a test error, not a silent
// drain of an unknown pool.
static void *gTransferTestPool = NULL;
static pthread_t gTransferTestPoolThread;

int cjgui_internal_renderer_test_pool_begin(void) {
    if (gTransferTestPool != NULL) {
        return -1;  // already inside a test pool
    }
    gTransferTestPoolThread = pthread_self();
    gTransferTestPool = objc_autoreleasePoolPush();
    return 0;
}

int cjgui_internal_renderer_test_pool_end(void) {
    if (gTransferTestPool == NULL) {
        return -1;
    }
    if (!pthread_equal(gTransferTestPoolThread, pthread_self())) {
        return -2;  // wrong thread: never drain another thread's pool
    }
    void *pool = gTransferTestPool;
    gTransferTestPool = NULL;
    objc_autoreleasePoolPop(pool);
    return 0;
}

int cjgui_internal_renderer_test_transfer_lifecycle_prepare(void) {
    return (int)CjguiTransferLedgerPrepareLeak();
}

int cjgui_internal_renderer_test_transfer_lifecycle_verify(void) {
    return CjguiTransferLedgerJudge();
}

void cjgui_internal_renderer_test_transfer_lifecycle_release_leak(void) {
    CjguiTransferLedgerDropRetain();
}

// Test-only ledger boundary driver. It feeds the real ledger/judge with one
// observation at a time so the capacity edge, the placeholder-release case and
// double release can be judged by the same CjguiTransferLedgerJudge the
// production lifecycle uses. Returns 0 when the id was in range, 3 when the
// observation was out of range (the ledger marks the whole judge invalid).
void cjgui_internal_renderer_test_transfer_ledger_reset(void) {
    pthread_mutex_lock(&gTransferLedgerMutex);
    memset(gTransferLedgerA, 0, sizeof(gTransferLedgerA));
    memset(gTransferLedgerF, 0, sizeof(gTransferLedgerF));
    memset(gTransferLedgerR, 0, sizeof(gTransferLedgerR));
    memset(gTransferLedgerPlaceholderR, 0, sizeof(gTransferLedgerPlaceholderR));
    memset(gTransferLedgerReleaseCount, 0, sizeof(gTransferLedgerReleaseCount));
    gTransferLedgerOverflow = NO;
    gTransferLedgerRetainedObject = nil;
    gTransferLedgerRetainedId = 0;
    gTransferFillCounter = 0;
    pthread_mutex_unlock(&gTransferLedgerMutex);
}

int cjgui_internal_renderer_test_transfer_ledger_record(unsigned long long observationId, int operation) {
    int inRange = (observationId >= 1 && observationId <= CJGUI_TRANSFER_LEDGER_CAPACITY) ? 0 : 3;
    switch (operation) {
        case 0: CjguiTransferLedgerRecordInit(observationId); break;
        case 1: CjguiTransferLedgerRecordFill(observationId); break;
        case 2: CjguiTransferLedgerRecordRelease(observationId); break;
        case 3: CjguiTransferLedgerRecordPlaceholderRelease(observationId); break;
        default: return 2;
    }
    return inRange;
}

#endif  // CJGUI_INTERNAL_TESTING


@interface CJGuiInternalComposableDataTransferItem ()
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) unsigned long long observationId;
@property(nonatomic, assign) BOOL observationFilled;
- (void)markObservationFilled;
#endif
#if !defined(CJGUI_INTERNAL_TESTING) && !defined(CJGUI_MACOS_DIRECT_RENDERER_FIXTURE)
@property(nonatomic, assign, readwrite) CjguiInternalRendererComposableDataTransferItem item;
@property(nonatomic, copy, readwrite) NSString *format;
@property(nonatomic, copy, readwrite) NSString *payload;
@property(nonatomic, copy, readwrite) NSData *binaryPayload;
@property(nonatomic, copy, readwrite) NSString *sourceKind;
@property(nonatomic, copy, readwrite) NSString *sourceIdentity;
#endif
@end

@implementation CJGuiInternalComposableDataTransferItem
#ifdef CJGUI_INTERNAL_TESTING
- (instancetype)init {
    self = [super init];
    if (self) {
        static atomic_ullong observationSeq;
        _observationId = atomic_fetch_add(&observationSeq, 1) + 1;
        CjguiTransferLedgerRecordInit(_observationId);
    }
    return self;
}

// First fill of a placeholder: the tracked object now carries a real
// declaration and enters the filled set. The negative-control env may retain
// exactly this object; the strong reference is released on demand.
- (void)markObservationFilled {
    if (_observationFilled) return;
    _observationFilled = YES;
    CjguiTransferLedgerRecordFill(_observationId);
    CjguiTransferLedgerMaybeRetainFilled(_observationId, self);
}

- (void)dealloc {
    if (_observationFilled) {
        CjguiTransferLedgerRecordRelease(_observationId);
    } else {
        CjguiTransferLedgerRecordPlaceholderRelease(_observationId);
    }
}
#endif
@end

// This is an operator-controlled diagnostic only. It deliberately logs before
// destination filtering so a failed cross-window drag can distinguish "AppKit
// never dispatched to this view" from a type/hit/identity rejection without
// changing any drag, FIFO or owner behavior.
BOOL CjguiDataTransferTraceEnabled(void) {
    static int enabled = -1;
    if (enabled < 0) {
        const char *value = getenv("CJGUI_DATA_TRANSFER_TRACE");
        enabled = value && strcmp(value, "1") == 0 ? 1 : 0;
    }
    return enabled != 0;
}

NSPasteboardType CjguiPasteboardTypeForDataTransferFormat(NSString *format) {
    if ([format isEqualToString:@"text/plain"]) return NSPasteboardTypeString;
    if ([format isEqualToString:@"image/png"]) return NSPasteboardTypePNG;
    NSData *bytes = [format dataUsingEncoding:NSUTF8StringEncoding];
    if (!bytes || bytes.length == 0) return nil;
    // NSPasteboardType is a UTI, not an RFC 2046 MIME string.  Preserve the
    // complete declared identifier in a private, valid UTI rather than
    // casting `application/vnd…` directly (which AppKit rejects). Hex is
    // intentionally injective over the already bounded ASCII format value,
    // so two declared structured formats can never alias one pasteboard type.
    NSMutableString *type = [NSMutableString stringWithString:@"org.cangjie.cjgui.transfer.f"];
    const uint8_t *raw = bytes.bytes;
    for (NSUInteger index = 0; index < bytes.length; index++) {
        [type appendFormat:@"%02x", (unsigned int)raw[index]];
    }
    return (NSPasteboardType)type;
}


static const NSUInteger kCjguiComposableDataTransferItemCapacity = 128;
static const NSUInteger kCjguiComposableDataTransferPayloadByteCapacity = 512u * 1024u;

static BOOL CjguiComposableDataTransferFormatIsValid(NSString *format) {
    if (!format || format.length == 0 || format.length > 128) return NO;
    if ([format isEqualToString:@"text/plain"]) return YES;
    if ([format isEqualToString:@"image/png"]) return YES;
    if (![format hasPrefix:@"application/"] && ![format hasPrefix:@"cjgui."]) return NO;
    for (NSUInteger index = 0; index < format.length; index++) {
        unichar character = [format characterAtIndex:index];
        BOOL allowed = (character >= 'a' && character <= 'z') ||
            (character >= '0' && character <= '9') || character == '/' ||
            character == '.' || character == '-' || character == '+';
        if (!allowed) return NO;
    }
    return YES;
}

static const NSUInteger kCjguiLocalImageBatchMaximumItems = 8;

static NSData *CjguiStableTransferUtf8(NSString *text) {
    NSData *encoded = [(text ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *stable = [NSMutableData dataWithCapacity:encoded.length + 1];
    [stable appendData:encoded];
    const uint8_t terminator = 0;
    [stable appendBytes:&terminator length:1];
    return [stable copy];
}

// This opaque checkpoint keeps the accepted table alive across a present
// attempt. The host retains and restores it together with the scene.
__attribute__((visibility("hidden")))
@interface CjguiTransferDeclarations : NSObject
@property(nonatomic, assign) uint64_t version;
@property(nonatomic, copy) NSArray<CJGuiInternalComposableDataTransferItem *> *items;
@end

@implementation CjguiTransferDeclarations
@end

@implementation CjguiMacTransferOwner {
    __weak id<CjguiMacTransferHost> _host;
    NSMutableArray<CJGuiInternalComposableDataTransferItem *> *_acceptedItems;
    NSMutableArray<CJGuiInternalComposableDataTransferItem *> *_stagedItems;
    uint64_t _acceptedVersion;
    uint64_t _stagedVersion;
    CjguiFileTransferQueue *_fileReads;
    NSMutableArray<CJGuiInternalQueuedInteraction *> *_terminalFacts;
    uint64_t _nextEventId;
    uint64_t _nextDeliveryOrdinal;
    uint64_t _pumpedEventId;
    NSString *_pumpedFormatValue;
    NSData *_pumpedBytes;
    NSData *_pumpedFormatUtf8;
    NSData *_pumpedSourceKindUtf8;
    NSData *_pumpedSourceIdentityUtf8;
    int64_t _pumpedSourceId;
    int64_t _pumpedExpectedOwnerVersion;
    uint64_t _pumpedDeliveryOrdinal;
#ifdef CJGUI_INTERNAL_TESTING
    BOOL _holdNextRead;
    BOOL _holdAfterFirstChunk;
    dispatch_semaphore_t _nextReadGate;
    dispatch_semaphore_t _nextReadEntered;
#endif
}

- (instancetype)initWithHost:(id<CjguiMacTransferHost>)host {
    self = [super init];
    if (self) {
        _host = host;
        _acceptedItems = [NSMutableArray array];
        _stagedItems = [NSMutableArray array];
        _fileReads = [CjguiFileTransferQueue new];
        _terminalFacts = [NSMutableArray array];
        NSData *empty = [NSData dataWithBytes:"" length:1];
        _pumpedFormatValue = @"";
        _pumpedFormatUtf8 = empty;
        _pumpedSourceKindUtf8 = empty;
        _pumpedSourceIdentityUtf8 = empty;
        _pumpedSourceId = -1;
    }
    return self;
}

- (void)startScene:(uint64_t)version {
    _stagedItems = [NSMutableArray array];
    _stagedVersion = version;
}

- (CjguiInternalRendererStatus)configureScene:(uint64_t)projectionVersion count:(uint32_t)itemCount {
    if (itemCount > kCjguiComposableDataTransferItemCapacity) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    NSMutableArray<CJGuiInternalComposableDataTransferItem *> *items =
        [NSMutableArray arrayWithCapacity:itemCount];
    for (uint32_t index = 0; index < itemCount; index++) {
        CJGuiInternalComposableDataTransferItem *placeholder =
            [[CJGuiInternalComposableDataTransferItem alloc] init];
        if (!placeholder) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        placeholder.format = @"";
        placeholder.payload = @"";
        [items addObject:placeholder];
    }
    _stagedItems = items;
    _stagedVersion = projectionVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}

- (CjguiInternalRendererStatus)setStagedItem:(const CjguiInternalRendererComposableDataTransferItem *)item
    atIndex:(uint32_t)itemIndex scene:(uint64_t)sceneVersion format:(const char *)formatBytes
    payload:(const char *)payloadBytes sourceKind:(const char *)sourceKindBytes
    sourceIdentity:(const char *)sourceIdentityBytes {
    if (!item || itemIndex >= _stagedItems.count ||
        item->projectionVersion == 0 || item->projectionVersion != _stagedVersion ||
        item->projectionVersion != sceneVersion ||
        (item->role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE &&
         item->role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET) ||
        item->maximumPayloadBytes == 0 || item->maximumPayloadBytes > kCjguiLocalImageBatchMaximumBytes ||
        ![_host stagedNodeMatchesTransfer:item]) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    NSString *format = formatBytes ? [NSString stringWithUTF8String:formatBytes] : nil;
    NSString *payload = payloadBytes ? [NSString stringWithUTF8String:payloadBytes] : nil;
    NSString *sourceKind = sourceKindBytes ? [NSString stringWithUTF8String:sourceKindBytes] : nil;
    NSString *sourceIdentity = sourceIdentityBytes ? [NSString stringWithUTF8String:sourceIdentityBytes] : nil;
    if (!CjguiComposableDataTransferFormatIsValid(format) || !payload || !sourceKind || !sourceIdentity) {
        return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    }
    BOOL imageBatch = [format isEqualToString:kCjguiLocalImageBatchFormat];
    if ((imageBatch && (item->role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET ||
                        item->expectedOwnerVersion < 0)) ||
        (!imageBatch && item->maximumPayloadBytes > kCjguiComposableDataTransferPayloadByteCapacity)) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    if (item->localPngFileAllowed > 1 ||
        (item->localPngFileAllowed && (item->role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET ||
         ![format isEqualToString:@"image/png"] || item->expectedOwnerVersion < 0))) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    NSData *payloadData = [payload dataUsingEncoding:NSUTF8StringEncoding];
    if (!payloadData || payloadData.length > item->maximumPayloadBytes ||
        (item->role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET && (payloadData.length != 0 ||
         sourceKind.length != 0 || sourceIdentity.length != 0 || item->sourceId >= 0)) ||
        (item->role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE && (sourceKind.length == 0 ||
         sourceKind.length > 128 || sourceIdentity.length == 0 || sourceIdentity.length > 256 || item->sourceId < 0))) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    CJGuiInternalComposableDataTransferItem *copy =
        _stagedItems[itemIndex];
    copy.item = *item;
    copy.format = [format copy];
    copy.payload = [payload copy];
    copy.binaryPayload = nil;
    copy.sourceKind = [sourceKind copy];
    copy.sourceIdentity = [sourceIdentity copy];
#ifdef CJGUI_INTERNAL_TESTING
    [copy markObservationFilled];
#endif
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Copy the borrowed FFI bytes before returning on the main thread.
- (CjguiInternalRendererStatus)setStagedBytes:(const uint8_t *)bytes length:(uint32_t)length atIndex:(uint32_t)itemIndex {
    if (!bytes || length == 0 || length > kCjguiComposableDataTransferPayloadByteCapacity ||
        itemIndex >= _stagedItems.count) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    CJGuiInternalComposableDataTransferItem *item = _stagedItems[itemIndex];
    if (item.item.role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE ||
        item.item.bindingEpoch == 0 || ![item.format isEqualToString:@"image/png"] ||
        length > item.item.maximumPayloadBytes || item.payload.length != 0) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    NSUInteger retained = 0;
    for (CJGuiInternalComposableDataTransferItem *candidate in _stagedItems) {
        if (candidate == item) continue;
        retained += candidate.binaryPayload.length;
        if (retained > 2u * 1024u * 1024u) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    if (length > 2u * 1024u * 1024u - retained) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    item.binaryPayload = [NSData dataWithBytes:bytes length:length];
    return item.binaryPayload ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

- (BOOL)stagingIsCompleteForScene:(uint64_t)version {
    if (_stagedVersion != version) {
        return NO;
    }
    for (CJGuiInternalComposableDataTransferItem *item in _stagedItems) {
        CjguiInternalRendererComposableDataTransferItem itemValue = item.item;
        if (!CjguiComposableDataTransferFormatIsValid(item.format) ||
            itemValue.projectionVersion != version ||
            ![_host stagedNodeMatchesTransfer:&itemValue]) {
            return NO;
        }
        NSData *payload = [item.payload dataUsingEncoding:NSUTF8StringEncoding];
        BOOL png = [item.format isEqualToString:@"image/png"];
        if (!payload || payload.length > item.item.maximumPayloadBytes ||
            (png && item.item.bindingEpoch == 0) ||
            (png && item.item.role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE &&
             (item.binaryPayload.length == 0 || item.binaryPayload.length > item.item.maximumPayloadBytes)) ||
            (png && item.item.role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET && item.binaryPayload.length != 0) ||
            (item.item.role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET && (payload.length != 0 ||
             item.sourceKind.length != 0 || item.sourceIdentity.length != 0 || item.item.sourceId >= 0)) ||
            (item.item.role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE && (item.sourceKind.length == 0 ||
             item.sourceIdentity.length == 0 || item.item.sourceId < 0))) {
            return NO;
        }
    }
    return YES;
}

- (CjguiTransferDeclarations *)snapshotAcceptedDeclarations {
    CjguiTransferDeclarations *snapshot = [CjguiTransferDeclarations new];
    snapshot.version = _acceptedVersion;
    snapshot.items = _acceptedItems;
    return snapshot;
}

- (void)acceptStagedDeclarations {
    _acceptedItems = [_stagedItems mutableCopy];
    _acceptedVersion = _stagedVersion;
}

- (void)restoreAcceptedDeclarations:(CjguiTransferDeclarations *)snapshot {
    _acceptedItems = [snapshot.items mutableCopy] ?: [NSMutableArray array];
    _acceptedVersion = snapshot.version;
}

- (CJGuiInternalComposableDataTransferItem *)itemForNode:(uint64_t)nodeId resource:(int64_t)resourceId
    kind:(uint32_t)nodeKind role:(uint32_t)role scene:(uint64_t)sceneVersion {
    if (_acceptedVersion != sceneVersion) return nil;
    for (CJGuiInternalComposableDataTransferItem *candidate in _acceptedItems) {
        CjguiInternalRendererComposableDataTransferItem item = candidate.item;
        if (item.nodeId == nodeId && item.resourceId == resourceId && item.nodeKind == nodeKind &&
            item.projectionVersion == sceneVersion && item.role == role) {
            return candidate;
        }
    }
    return nil;
}

- (NSArray<NSPasteboardType> *)acceptedDragTypes {
    NSMutableArray<NSPasteboardType> *dragTypes = [NSMutableArray array];
    for (CJGuiInternalComposableDataTransferItem *item in _acceptedItems) {
        if (item.item.role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET) continue;
        NSPasteboardType type = CjguiPasteboardTypeForDataTransferFormat(item.format);
        if (type && ![dragTypes containsObject:type]) [dragTypes addObject:type];
        if ([item.format isEqualToString:kCjguiLocalImageBatchFormat]) {
            for (NSPasteboardType imageType in @[NSPasteboardTypeFileURL, NSPasteboardTypePNG,
                                                @"public.jpeg", NSPasteboardTypeTIFF]) {
                if (![dragTypes containsObject:imageType]) [dragTypes addObject:imageType];
            }
        }
        if (item.item.localPngFileAllowed && [item.format isEqualToString:@"image/png"] &&
            ![dragTypes containsObject:NSPasteboardTypeFileURL]) [dragTypes addObject:NSPasteboardTypeFileURL];
    }
    if (dragTypes.count == 0) [dragTypes addObject:NSPasteboardTypeString];
    return dragTypes;
}

- (void)retireDeclarations {
    [_acceptedItems removeAllObjects];
    [_stagedItems removeAllObjects];
    _stagedVersion = 0;
}

- (CJGuiInternalTransferDeliveryIdentity *)prepareDirectDelivery {
    if (_nextEventId == UINT64_MAX) return nil;
    return [[CJGuiInternalTransferDeliveryIdentity alloc] init];
}

- (void)stampDirectDelivery:(CJGuiInternalTransferDeliveryIdentity *)identity on:(CJGuiInternalQueuedInteraction *)interaction
    item:(CJGuiInternalComposableDataTransferItem *)item bytes:(NSData *)bytes
    sourceKind:(NSString *)sourceKind sourceIdentity:(NSString *)sourceIdentity sourceId:(int64_t)sourceId {
    interaction.dataTransferFormat = [item.format copy] ?: @"";
    interaction.dataTransferBytes = [bytes copy];
    interaction.bindingEpoch = item.item.bindingEpoch;
    interaction.dataTransferEventId = ++_nextEventId;
    interaction.transferDeliveryIdentity = identity;
    interaction.expectedOwnerVersion = item.item.expectedOwnerVersion;
    interaction.dataTransferSourceKind = [sourceKind copy] ?: @"external_pasteboard";
    interaction.dataTransferSourceIdentity = [sourceIdentity copy] ?: @"macos";
    interaction.dataTransferSourceId = sourceId >= 0 ? sourceId : 0;
}

- (BOOL)chargeRetainedBytesAgainst:(NSUInteger *)remaining forImageBatch:(BOOL)batch
                             queue:(id<NSFastEnumeration>)queue {
    NSUInteger available = *remaining;
    NSUInteger pumped = ([_pumpedFormatValue isEqualToString:kCjguiLocalImageBatchFormat] == batch)
        ? _pumpedBytes.length : 0;
    if (pumped > available) return NO;
    available -= pumped;
    NSUInteger reserved = [_fileReads reservedBytesForImageBatch:batch];
    if (reserved > available) return NO;
    available -= reserved;
    for (CJGuiInternalQueuedInteraction *entry in queue) {
        if ([entry.dataTransferFormat isEqualToString:kCjguiLocalImageBatchFormat] != batch) continue;
        NSUInteger bytes = entry.dataTransferBytes.length;
        if (bytes > available) return NO;
        available -= bytes;
    }
    *remaining = available;
    return YES;
}

- (BOOL)appendFrozenTransferOrRetainTerminal:(CJGuiInternalQueuedInteraction *)queued {
    if ([_host appendFrozenTransfer:queued]) {
        [_host noteTransferWork];
        return YES;
    }
    // Keep a fallback terminal slot for every admitted asynchronous read.
    // Immediate rejections may only consume the remaining slots, otherwise
    // a full interaction FIFO could strand a public reading receipt.
    NSUInteger reserved = MIN((NSUInteger)64, _fileReads.count);
    if (queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_REJECTED &&
        _terminalFacts.count < 64 - reserved) {
        [_terminalFacts addObject:queued];
        [_host noteTransferWork];
        return YES;
    }
    return NO;
}

// A frozen result refers to the original target, even if a new scene
// removed it. The Cangjie owner must settle that request as stale.
- (BOOL)enqueueFrozenTarget:(CjguiInternalRendererComposableDataTransferItem)target
    event:(uint64_t)eventId kind:(uint32_t)kind origin:(uint32_t)originKind reason:(NSString *)reason
    bytes:(NSData *)bytes identity:(CJGuiInternalTransferDeliveryIdentity *)identity format:(NSString *)format
    dropOffset:(uint32_t)dropTextOffset16 {
    if (!_host || eventId == 0) return NO;
    if (bytes && ![_host canRetainTransferBytes:bytes.length format:format]) return NO;
    CJGuiInternalQueuedInteraction *queued = [[CJGuiInternalQueuedInteraction alloc]
        initWithKind:kind recordIndex:originKind selectionStart:dropTextOffset16 selectionEnd:dropTextOffset16
        formText:reason ?: @"" nodeId:target.nodeId projectionVersion:target.projectionVersion
        resourceId:target.resourceId nodeKind:target.nodeKind];
    if (!queued) return NO;
    queued.bindingEpoch = target.bindingEpoch;
    queued.expectedOwnerVersion = target.expectedOwnerVersion;
    queued.dataTransferEventId = eventId;
    queued.transferDeliveryIdentity = identity;
    queued.dataTransferFormat = format;
    queued.dataTransferBytes = bytes;
    queued.dataTransferSourceKind = @"local_file_url";
    queued.dataTransferSourceIdentity = @"macos";
    queued.dataTransferSourceId = 0;
    return [self appendFrozenTransferOrRetainTerminal:queued];
}

- (BOOL)enqueueOwnedTextPasteCapacityRefusal:(CjguiInternalRendererComposableDataTransferItem)target
    sourceResourceId:(int64_t)sourceResourceId {
    if (!_host || target.nodeId == 0 || target.projectionVersion == 0 || target.bindingEpoch == 0 ||
        target.expectedOwnerVersion < 0 || sourceResourceId <= 0 ||
        (target.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
         target.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)) return NO;
    CJGuiInternalTransferDeliveryIdentity *identity = [self prepareDirectDelivery];
    if (!identity) return NO;
    CJGuiInternalQueuedInteraction *queued = [[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_REJECTED
        recordIndex:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_PASTE
        selectionStart:0 selectionEnd:0 formText:@"text_paste_resource_budget" nodeId:target.nodeId
        projectionVersion:target.projectionVersion resourceId:target.resourceId nodeKind:target.nodeKind];
    if (!queued) return NO;
    queued.bindingEpoch = target.bindingEpoch;
    queued.expectedOwnerVersion = target.expectedOwnerVersion;
    queued.dataTransferEventId = ++_nextEventId;
    queued.transferDeliveryIdentity = identity;
    queued.dataTransferFormat = @"cjgui.owned-text-paste-status";
    queued.dataTransferSourceKind = @"owned_text_paste";
    queued.dataTransferSourceIdentity = @"macos";
    queued.dataTransferSourceId = sourceResourceId;
    return [self appendFrozenTransferOrRetainTerminal:queued];
}

- (void)finishFileTransfer:(CJGuiInternalFileTransferOperation *)operation batch:(BOOL)batch
    reservedBytes:(NSUInteger)maximum bytes:(NSData *)bytes reason:(NSString *)reason
    readMicros:(uint64_t)readMicros copyMicros:(uint64_t)copyMicros {
    if (![_fileReads consumeOperation:operation reservedBytes:maximum imageBatch:batch]) return;
    NSString *terminalReason = operation.cancelled ? @"file_cancelled" : reason;
    if (CjguiDataTransferTraceEnabled()) {
        NSLog(@"cjgui: local png file event=%llu target=%llu epoch=%llu expected_owner=%lld bytes=%lu read_us=%llu copy_us=%llu result=%@",
            (unsigned long long)operation.eventId,
            (unsigned long long)operation.target.nodeId,
            (unsigned long long)operation.target.bindingEpoch,
            (long long)operation.target.expectedOwnerVersion,
            (unsigned long)bytes.length,
            (unsigned long long)readMicros,
            (unsigned long long)copyMicros,
            terminalReason ?: @"queued");
    }
    if (!terminalReason && ![_host canRetainTransferBytes:bytes.length format:operation.transferFormat]) {
        terminalReason = batch ? @"image_batch_queue_budget_exceeded" : @"png_queue_budget_exceeded";
    }
    if (terminalReason) {
        (void)[self enqueueFrozenTarget:operation.target event:operation.eventId
            kind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_REJECTED
            origin:operation.eventKind reason:terminalReason bytes:nil identity:operation.deliveryIdentity
            format:operation.transferFormat dropOffset:operation.dropTextOffset16];
    } else if (![self enqueueFrozenTarget:operation.target event:operation.eventId kind:operation.eventKind
        origin:operation.eventKind reason:@"" bytes:bytes identity:operation.deliveryIdentity
        format:operation.transferFormat dropOffset:operation.dropTextOffset16]) {
        (void)[self enqueueFrozenTarget:operation.target event:operation.eventId
            kind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_REJECTED
            origin:operation.eventKind reason:@"file_completion_queue_full" bytes:nil
            identity:operation.deliveryIdentity format:operation.transferFormat dropOffset:operation.dropTextOffset16];
    }
}

- (CjguiInternalRendererStatus)beginFileTransfer:(CJGuiInternalComposableDataTransferItem *)item
    pasteboard:(NSPasteboard *)pasteboard kind:(uint32_t)kind dropOffset:(uint32_t)dropTextOffset16
    session:(uint64_t)sessionToken generation:(uint64_t)generation completion:(CjguiFileTransferCompletion)completion {
    if (!item || _nextEventId == UINT64_MAX) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    const uint64_t eventId = ++_nextEventId;
    CJGuiInternalTransferDeliveryIdentity *identity = [[CJGuiInternalTransferDeliveryIdentity alloc] init];
    if (!identity) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiInternalRendererComposableDataTransferItem target = item.item;
    NSString *reason = nil;
    NSURL *url = nil;
    BOOL batch = [item.format isEqualToString:kCjguiLocalImageBatchFormat];
    NSUInteger reserved = MIN((NSUInteger)target.maximumPayloadBytes,
        batch ? kCjguiLocalImageBatchMaximumBytes : 512u * 1024u);
    NSArray<NSURL *> *imageURLs = nil;
    NSData *clipboardImage = nil;
    reason = CjguiCaptureFileTransferSource(pasteboard, batch, reserved,
        batch ? kCjguiLocalImageBatchMaximumItems : 1, &url, &imageURLs, &clipboardImage);
    if (!reason && (_fileReads.count >= 4 ||
        _terminalFacts.count + _fileReads.count >= 64 ||
        ![_host canRetainTransferBytes:reserved format:item.format])) {
        reason = @"file_read_budget_exceeded";
    }
    if (reason) {
        return [self enqueueFrozenTarget:target event:eventId kind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_REJECTED
            origin:kind reason:reason bytes:nil identity:identity format:item.format dropOffset:dropTextOffset16]
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    if (![self enqueueFrozenTarget:target event:eventId kind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_BEGIN
        origin:kind reason:@"" bytes:nil identity:identity format:item.format dropOffset:dropTextOffset16]) {
        return [self enqueueFrozenTarget:target event:eventId kind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_REJECTED
            origin:kind reason:@"file_begin_queue_full" bytes:nil identity:identity format:item.format dropOffset:dropTextOffset16] ? CJGUI_INTERNAL_RENDERER_OK :
            CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    CJGuiInternalFileTransferOperation *operation = [[CJGuiInternalFileTransferOperation alloc] init];
    if (!operation) {
        (void)[self enqueueFrozenTarget:target event:eventId kind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_REJECTED
            origin:kind reason:@"file_read_allocation_failed" bytes:nil identity:identity format:item.format dropOffset:dropTextOffset16];
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    operation.url = url;
    operation.imageURLs = imageURLs;
    operation.clipboardImage = clipboardImage;
    operation.transferFormat = item.format;
    operation.dropTextOffset16 = dropTextOffset16;
    operation.sessionToken = sessionToken;
    operation.sessionGeneration = generation;
    operation.eventId = eventId;
    operation.deliveryIdentity = identity;
    operation.eventKind = kind;
    operation.target = target;
#ifdef CJGUI_INTERNAL_TESTING
    if (_holdNextRead) {
        _holdNextRead = NO;
        operation.testReadGate = _nextReadGate;
        operation.testReadEntered = _nextReadEntered;
        operation.testPauseAfterFirstRead = _holdAfterFirstChunk;
        _holdAfterFirstChunk = NO;
        _nextReadGate = nil;
        _nextReadEntered = nil;
    }
#endif
    [_fileReads startOperation:operation reservedBytes:reserved imageBatch:batch
        completion:completion];
    return CJGUI_INTERNAL_RENDERER_OK;
}

- (NSUInteger)pendingFileReadCount { return _fileReads.count; }
- (NSUInteger)pendingTerminalCount { return _terminalFacts.count; }

- (CJGuiInternalQueuedInteraction *)takePendingTerminal {
    CJGuiInternalQueuedInteraction *first = _terminalFacts.firstObject;
    if (first) [_terminalFacts removeObjectAtIndex:0];
    return first;
}

- (void)cancelPendingTransfers {
    [_fileReads cancelAll];
    [_terminalFacts removeAllObjects];
}

- (void)recordPumpedInteraction:(CJGuiInternalQueuedInteraction *)interaction {
    CJGuiInternalTransferDeliveryIdentity *delivery = interaction.transferDeliveryIdentity;
    if (interaction.dataTransferEventId > 0 && delivery && delivery.firstDeliveryOrdinal == 0 &&
        _nextDeliveryOrdinal < UINT64_MAX) {
        delivery.firstDeliveryOrdinal = ++_nextDeliveryOrdinal;
    }
    _pumpedDeliveryOrdinal = delivery.firstDeliveryOrdinal;
    _pumpedFormatValue = [interaction.dataTransferFormat copy] ?: @"";
    _pumpedBytes = [interaction.dataTransferBytes copy];
    _pumpedEventId = interaction.dataTransferEventId;
    _pumpedFormatUtf8 = CjguiStableTransferUtf8(_pumpedFormatValue);
    _pumpedSourceKindUtf8 = CjguiStableTransferUtf8(interaction.dataTransferSourceKind);
    _pumpedSourceIdentityUtf8 = CjguiStableTransferUtf8(interaction.dataTransferSourceIdentity);
    _pumpedSourceId = interaction.dataTransferSourceId;
    _pumpedExpectedOwnerVersion = interaction.expectedOwnerVersion;
}

- (void)clearPumpedReceiptResettingOrdinal:(BOOL)resetOrdinal {
    if (resetOrdinal) _pumpedDeliveryOrdinal = 0;
    _pumpedBytes = nil;
    _pumpedEventId = 0;
    _pumpedFormatValue = @"";
    _pumpedFormatUtf8 = CjguiStableTransferUtf8(@"");
    _pumpedSourceKindUtf8 = CjguiStableTransferUtf8(@"");
    _pumpedSourceIdentityUtf8 = CjguiStableTransferUtf8(@"");
    _pumpedSourceId = -1;
}

- (const char *)pumpedFormat { return _pumpedFormatUtf8.length ? _pumpedFormatUtf8.bytes : ""; }
- (const char *)pumpedSourceKind { return _pumpedSourceKindUtf8.length ? _pumpedSourceKindUtf8.bytes : ""; }
- (const char *)pumpedSourceIdentity { return _pumpedSourceIdentityUtf8.length ? _pumpedSourceIdentityUtf8.bytes : ""; }
- (int64_t)pumpedSourceId { return _pumpedSourceId; }
- (int64_t)pumpedExpectedOwnerVersion { return _pumpedExpectedOwnerVersion; }
- (uint64_t)pumpedDeliveryOrdinal { return _pumpedDeliveryOrdinal; }

- (uint32_t)pumpedLengthForEvent:(uint64_t)eventId {
    if (eventId == 0 || _pumpedEventId != eventId ||
        _pumpedBytes.length > ([_pumpedFormatValue isEqualToString:kCjguiLocalImageBatchFormat]
            ? kCjguiLocalImageBatchMaximumBytes : kCjguiComposableDataTransferPayloadByteCapacity)) return 0;
    return (uint32_t)_pumpedBytes.length;
}

- (CjguiInternalRendererStatus)copyPumpedEvent:(uint64_t)eventId bytes:(uint8_t *)outBytes capacity:(uint32_t)capacity {
    uint32_t length = [self pumpedLengthForEvent:eventId];
    if (!outBytes || length == 0 || length != capacity) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    memcpy(outBytes, _pumpedBytes.bytes, length);
    return CJGUI_INTERNAL_RENDERER_OK;
}

#if defined(CJGUI_INTERNAL_TESTING) || defined(CJGUI_MACOS_DIRECT_RENDERER_FIXTURE)
- (NSMutableArray<CJGuiInternalComposableDataTransferItem *> *)testAcceptedItems { return _acceptedItems; }
- (void)setTestAcceptedItems:(NSMutableArray<CJGuiInternalComposableDataTransferItem *> *)items { _acceptedItems = items; }
- (NSMutableArray<CJGuiInternalComposableDataTransferItem *> *)testStagedItems { return _stagedItems; }
- (void)setTestStagedItems:(NSMutableArray<CJGuiInternalComposableDataTransferItem *> *)items { _stagedItems = items; }
- (uint64_t)testAcceptedVersion { return _acceptedVersion; }
- (void)setTestAcceptedVersion:(uint64_t)version { _acceptedVersion = version; }
- (uint64_t)testStagedVersion { return _stagedVersion; }
- (void)setTestStagedVersion:(uint64_t)version { _stagedVersion = version; }
#endif

#ifdef CJGUI_INTERNAL_TESTING
- (CjguiInternalRendererStatus)holdNextReadAfterFirstChunk:(BOOL)afterFirstChunk {
    if (_holdNextRead || _fileReads.count > 0) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    _nextReadGate = dispatch_semaphore_create(0);
    _nextReadEntered = dispatch_semaphore_create(0);
    _holdNextRead = YES;
    _holdAfterFirstChunk = afterFirstChunk;
    return CJGUI_INTERNAL_RENDERER_OK;
}

- (CjguiInternalRendererStatus)waitForHeldRead {
    if (_fileReads.count != 1) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalFileTransferOperation *operation = _fileReads[0];
    if (!operation.testReadEntered) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return dispatch_semaphore_wait(operation.testReadEntered,
        dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0 ?
        CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

- (CjguiInternalRendererStatus)releaseHeldRead {
    if (_fileReads.count != 1) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalFileTransferOperation *operation = _fileReads[0];
    if (!operation.testReadGate) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    dispatch_semaphore_signal(operation.testReadGate);
    return CJGUI_INTERNAL_RENDERER_OK;
}
#endif
@end
