#define _POSIX_C_SOURCE 200809L

#include "cjgui_linux_file_read.h"
#include "cjgui_linux_owner_wake.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// 本地 PNG 文件：单次有界读取，拒绝非普通文件/超限/短读。失败时只发
// FILE_TRANSFER_REJECTED，不尝试从剪贴板或其他类型回退。
static int cjgui_linux_read_local_png(const char *path, uint32_t limit, uint8_t **outBytes,
                                      uint32_t *outLength, const char **outReason) {
    *outBytes = NULL;
    *outLength = 0u;
    *outReason = NULL;
    if (path == NULL || path[0] == '\0') { *outReason = "file_path_unavailable"; return 0; }
    struct stat pathState;
    if (lstat(path, &pathState) != 0) { *outReason = "file_open_failed"; return 0; }
    if (!S_ISREG(pathState.st_mode)) { *outReason = "file_not_regular"; return 0; }
    if (pathState.st_size <= 0) { *outReason = "file_empty"; return 0; }
    if ((uint64_t)pathState.st_size > limit) { *outReason = "file_payload_too_large"; return 0; }
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) { *outReason = "file_open_failed"; return 0; }
    struct stat before;
    if (fstat(fd, &before) != 0 || !S_ISREG(before.st_mode) ||
        before.st_dev != pathState.st_dev || before.st_ino != pathState.st_ino ||
        before.st_size <= 0 || (uint64_t)before.st_size > limit) {
        close(fd);
        *outReason = "file_changed_during_read";
        return 0;
    }
    size_t wanted = (size_t)before.st_size;
    uint8_t *buffer = (uint8_t *)malloc(wanted);
    if (buffer == NULL) { close(fd); *outReason = "file_read_allocation_failed"; return 0; }
    size_t offset = 0u;
    while (offset < wanted) {
        ssize_t count = read(fd, buffer + offset, wanted - offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) break;
        offset += (size_t)count;
    }
    struct stat after;
    int stable = offset == wanted && fstat(fd, &after) == 0 &&
                 after.st_dev == before.st_dev && after.st_ino == before.st_ino &&
                 after.st_size == before.st_size;
    close(fd);
    if (!stable) {
        free(buffer);
        *outReason = "file_changed_during_read";
        return 0;
    }
    *outBytes = buffer;
    *outLength = (uint32_t)wanted;
    return 1;
}

// Single bounded read job. The worker only reads the frozen path; target
// identity is settled on the owner thread when the result is consumed.
static void *cjgui_linux_file_read_worker(void *user) {
    CjguiLinuxFileRead *reader = (CjguiLinuxFileRead *)user;
    for (;;) {
        char path[CJGUI_LINUX_WINDOW_EVENT_TEXT_CAPACITY];
        uint32_t limit = 0u;
        pthread_mutex_lock(&reader->lock);
        while (!reader->shutdown && !reader->jobPending) {
            pthread_cond_wait(&reader->cond, &reader->lock);
        }
        if (reader->shutdown) {
            pthread_mutex_unlock(&reader->lock);
            break;
        }
        reader->jobPending = 0;
        reader->jobActive = 1;
        memcpy(path, reader->path, sizeof(path));
        limit = reader->limit;
        pthread_mutex_unlock(&reader->lock);

        uint8_t *bytes = NULL;
        uint32_t length = 0u;
        const char *reason = NULL;
        int ok = cjgui_linux_read_local_png(path, limit, &bytes, &length, &reason);

        pthread_mutex_lock(&reader->lock);
        reader->result.bytes = ok ? bytes : NULL;
        reader->result.length = ok ? length : 0u;
        snprintf(reader->result.reason, sizeof(reader->result.reason), "%s",
                 ok ? "" : (reason != NULL ? reason : "file_read_failed"));
        reader->resultReady = 1;
        reader->jobActive = 0;
        pthread_mutex_unlock(&reader->lock);
        // Wake the serialized owner loop; it consumes the result in its pump.
        cjgui_internal_renderer_owner_notify_work_linux();
    }
    return NULL;
}

int cjgui_linux_file_read_submit(CjguiLinuxFileRead *reader, const char *path,
                                        const CjguiLinuxDropTarget *target) {
    if (path[0] == '\0' || strlen(path) >= sizeof(reader->path)) return 0;
    int submitted = 0;
    pthread_mutex_lock(&reader->lock);
    if (!reader->jobActive && !reader->jobPending &&
        !reader->resultReady) {
        if (!reader->threadStarted &&
            pthread_create(&reader->thread, NULL, cjgui_linux_file_read_worker, reader) == 0) {
            reader->threadStarted = 1;
        }
        if (reader->threadStarted) {
            memcpy(reader->path, path, strlen(path) + 1u);
            reader->limit = target->maximumBytes > 512u * 1024u
                                         ? 512u * 1024u : target->maximumBytes;
            reader->result.target = *target;
            reader->jobPending = 1;
            pthread_cond_signal(&reader->cond);
            submitted = 1;
        }
    }
    pthread_mutex_unlock(&reader->lock);
    return submitted;
}

void cjgui_linux_file_read_init(CjguiLinuxFileRead *reader) {
    pthread_mutex_init(&reader->lock, NULL);
    pthread_cond_init(&reader->cond, NULL);
}

void cjgui_linux_file_read_destroy(CjguiLinuxFileRead *reader) {
    if (reader->threadStarted) {
        pthread_mutex_lock(&reader->lock);
        reader->shutdown = 1;
        pthread_cond_signal(&reader->cond);
        pthread_mutex_unlock(&reader->lock);
        pthread_join(reader->thread, NULL);
        reader->threadStarted = 0;
        free(reader->result.bytes);
        reader->result.bytes = NULL;
        reader->result.length = 0u;
    }
    pthread_cond_destroy(&reader->cond);
    pthread_mutex_destroy(&reader->lock);
}

int cjgui_linux_file_read_take(CjguiLinuxFileRead *reader, CjguiLinuxFileReadResult *out) {
    pthread_mutex_lock(&reader->lock);
    if (!reader->resultReady) {
        pthread_mutex_unlock(&reader->lock);
        return 0;
    }
    *out = reader->result;
    reader->result.bytes = NULL;
    reader->resultReady = 0;
    pthread_mutex_unlock(&reader->lock);
    return 1;
}
