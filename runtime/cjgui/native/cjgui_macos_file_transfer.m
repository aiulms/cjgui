#import "cjgui_macos_file_transfer.h"
#import "cjgui_macos_image_transfer_codec.h"
#import <QuartzCore/QuartzCore.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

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

CJGUI_MACOS_NATIVE_PRIVATE NSString *CjguiCaptureFileTransferSource(NSPasteboard *pasteboard, BOOL batch,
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
