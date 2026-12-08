#ifndef CJGUI_LINUX_FILE_READ_H
#define CJGUI_LINUX_FILE_READ_H

#include "cjgui_linux_window.h"

#include <pthread.h>

typedef struct {
    CjguiLinuxDropTarget target;
    uint8_t *bytes;
    uint32_t length;
    char reason[64];
} CjguiLinuxFileReadResult;

// Embedded in the session to keep its address stable until the worker exits.
// Only this module accesses the state. The X11 target is checked by the
// session on the owner thread after taking the result.
typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t cond;
    pthread_t thread;
    int threadStarted;
    int shutdown;
    int jobPending;
    int jobActive;
    int resultReady;
    char path[CJGUI_LINUX_WINDOW_EVENT_TEXT_CAPACITY];
    uint32_t limit;
    CjguiLinuxFileReadResult result;
} CjguiLinuxFileRead;

__attribute__((visibility("hidden")))
void cjgui_linux_file_read_init(CjguiLinuxFileRead *reader);

__attribute__((visibility("hidden")))
void cjgui_linux_file_read_destroy(CjguiLinuxFileRead *reader);

__attribute__((visibility("hidden")))
int cjgui_linux_file_read_submit(CjguiLinuxFileRead *reader, const char *path,
                                 const CjguiLinuxDropTarget *target);

__attribute__((visibility("hidden")))
int cjgui_linux_file_read_take(CjguiLinuxFileRead *reader, CjguiLinuxFileReadResult *out);

#endif
