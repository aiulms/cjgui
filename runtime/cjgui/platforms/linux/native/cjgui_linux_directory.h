#ifndef CJGUI_LINUX_DIRECTORY_H
#define CJGUI_LINUX_DIRECTORY_H
#include <stdint.h>

typedef enum CjguiLinuxDirectoryResult {
    CJGUI_LINUX_DIRECTORY_FAILED = -1,
    CJGUI_LINUX_DIRECTORY_CANCELLED = 0,
    CJGUI_LINUX_DIRECTORY_SELECTED = 1
} CjguiLinuxDirectoryResult;

// Poll the bus fd alongside the owning window and its wake source. Return a
// negative value when the owner has closed/cancelled; nonnegative continues.
// timeout_ms == -1 permits an unlimited user interaction; 0 is a final check.
typedef int (*CjguiLinuxDirectoryWait)(void *context, int bus_fd,
                                       int bus_write_pending, int timeout_ms);
CjguiLinuxDirectoryResult cjgui_linux_directory_choose(unsigned long parent_xid,
    char *out_path, uint32_t capacity, CjguiLinuxDirectoryWait wait, void *context);
#endif
