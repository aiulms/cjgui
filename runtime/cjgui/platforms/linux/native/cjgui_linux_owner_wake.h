#ifndef CJGUI_LINUX_OWNER_WAKE_H
#define CJGUI_LINUX_OWNER_WAKE_H

#include "cjgui_linux_window.h"

__attribute__((visibility("hidden")))
uint64_t cjgui_linux_now_ns(void);

// Window registration and waits belong to the serialized owner thread.
// Work notifications may originate on other threads.
__attribute__((visibility("hidden")))
void cjgui_linux_owner_bind_window(CjguiLinuxWindow *window);

__attribute__((visibility("hidden")))
void cjgui_linux_owner_unbind_window(CjguiLinuxWindow *window);

__attribute__((visibility("hidden")))
int cjgui_linux_owner_wait(uint64_t observedRevision, uint64_t absoluteDeadlineNs,
                          uint64_t *outIdleWaitNs, void (*pumpServices)(int),
                          uint32_t (*waitFds)(struct pollfd *, int *));

// Existing Linux owner-loop FFI hooks.
uint64_t cjgui_internal_renderer_owner_work_revision_linux(void);
void cjgui_internal_renderer_owner_notify_work_linux(void);

#endif
