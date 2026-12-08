#define _POSIX_C_SOURCE 200809L

#include "cjgui_linux_owner_wake.h"

#include <pthread.h>
#include <stdatomic.h>
#include <time.h>

uint64_t cjgui_linux_now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;
}

// A process-wide set of windows served by the serialized owner loop. Every
// window opened by this process registers here, so one owner wait covers all
// of them instead of pinning the last window created. notify may run on the
// transport thread, so both the list and the wake calls are serialized by the
// same lock that guards unbind-before-destroy.
#define CJGUI_LINUX_OWNER_WAKE_WINDOW_CAP 8u
static CjguiLinuxWindow *g_ownerWakeWindows[CJGUI_LINUX_OWNER_WAKE_WINDOW_CAP];
static uint32_t g_ownerWakeWindowCount = 0u;
static _Atomic uint64_t g_ownerWorkRevision = 0u;
static pthread_mutex_t g_ownerWakeLock = PTHREAD_MUTEX_INITIALIZER;

void cjgui_linux_owner_bind_window(CjguiLinuxWindow *window) {
    if (window == NULL) return;
    pthread_mutex_lock(&g_ownerWakeLock);
    for (uint32_t i = 0u; i < g_ownerWakeWindowCount; i += 1u) {
        if (g_ownerWakeWindows[i] == window) {
            pthread_mutex_unlock(&g_ownerWakeLock);
            return;
        }
    }
    if (g_ownerWakeWindowCount < CJGUI_LINUX_OWNER_WAKE_WINDOW_CAP) {
        g_ownerWakeWindows[g_ownerWakeWindowCount] = window;
        g_ownerWakeWindowCount += 1u;
    }
    pthread_mutex_unlock(&g_ownerWakeLock);
}

void cjgui_linux_owner_unbind_window(CjguiLinuxWindow *window) {
    if (window == NULL) return;
    pthread_mutex_lock(&g_ownerWakeLock);
    for (uint32_t i = 0u; i < g_ownerWakeWindowCount; i += 1u) {
        if (g_ownerWakeWindows[i] == window) {
            for (uint32_t j = i + 1u; j < g_ownerWakeWindowCount; j += 1u) {
                g_ownerWakeWindows[j - 1u] = g_ownerWakeWindows[j];
            }
            g_ownerWakeWindowCount -= 1u;
            g_ownerWakeWindows[g_ownerWakeWindowCount] = NULL;
            break;
        }
    }
    pthread_mutex_unlock(&g_ownerWakeLock);
}

uint64_t cjgui_internal_renderer_owner_work_revision_linux(void) {
    return atomic_load_explicit(&g_ownerWorkRevision, memory_order_acquire);
}

void cjgui_internal_renderer_owner_notify_work_linux(void) {
    atomic_fetch_add_explicit(&g_ownerWorkRevision, 1u, memory_order_acq_rel);
    pthread_mutex_lock(&g_ownerWakeLock);
    for (uint32_t i = 0u; i < g_ownerWakeWindowCount; i += 1u) {
        cjgui_linux_window_wake(g_ownerWakeWindows[i]);
    }
    pthread_mutex_unlock(&g_ownerWakeLock);
}

int cjgui_linux_owner_wait(uint64_t observedRevision, uint64_t absoluteDeadlineNs,
                                  uint64_t *outIdleWaitNs,
                           void (*pumpServices)(int), uint32_t (*waitFds)(struct pollfd *, int *)) {
    const uint64_t started = cjgui_linux_now_ns();
    if (outIdleWaitNs != NULL) *outIdleWaitNs = 0u;
    for (;;) {
        pumpServices(0);
        if (atomic_load_explicit(&g_ownerWorkRevision, memory_order_acquire) != observedRevision) break;
        if (cjgui_linux_now_ns() >= absoluteDeadlineNs) break;
        // Snapshot under the lock, wait outside it: notify must never block on
        // poll, and bind/unbind only happen on the owner thread.
        CjguiLinuxWindow *windows[CJGUI_LINUX_OWNER_WAKE_WINDOW_CAP];
        uint32_t count = 0u;
        pthread_mutex_lock(&g_ownerWakeLock);
        for (uint32_t i = 0u; i < g_ownerWakeWindowCount; i += 1u) {
            windows[count] = g_ownerWakeWindows[i];
            count += 1u;
        }
        pthread_mutex_unlock(&g_ownerWakeLock);
        if (count == 0u) break;
        uint64_t idle = 0u;
        struct pollfd services[2];
        int serviceDelay = -1;
        uint32_t serviceCount = waitFds(services, &serviceDelay);
        uint64_t deadline = absoluteDeadlineNs;
        if (serviceDelay >= 0) {
            uint64_t serviceDeadline = cjgui_linux_now_ns() + (uint64_t)serviceDelay * 1000000u;
            if (serviceDeadline < deadline) deadline = serviceDeadline;
        }
        (void)cjgui_linux_window_wait_ready_multi(windows, count, deadline, &idle, services, serviceCount);
        // Any readiness (X11, owner notify, or image completion) returns to the
        // caller. The next turn pumps events/refresh; sleeping through an image
        // wake would otherwise add a full idle interval to the frame.
        break;
    }
    if (outIdleWaitNs != NULL) *outIdleWaitNs = cjgui_linux_now_ns() - started;
    return 0;
}
