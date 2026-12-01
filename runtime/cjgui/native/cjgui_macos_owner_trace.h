#pragma once

#import "cjgui_macos_native_private.h"

#import <Foundation/Foundation.h>
#import <mach/mach_time.h>
#include <stdlib.h>
#include <string.h>

enum {
    CJGUI_OWNER_PHASE_SELECTION_INSTALLED = 200,
    CJGUI_OWNER_PHASE_SELECTION_DRAW_ENCODED = 201,
    CJGUI_OWNER_PHASE_SELECTION_BINDING_EPOCH = 202,
    CJGUI_OWNER_PHASE_SELECTION_NODE_ID = 203,
    CJGUI_OWNER_PHASE_SELECTION_RESOURCE_ID = 204,
    CJGUI_OWNER_PHASE_SELECTION_PROJECTION_VERSION = 205,
    CJGUI_OWNER_PHASE_SELECTION_PROXY_GENERATION = 206,
    CJGUI_OWNER_PHASE_SELECTION_REVISION = 207,
    CJGUI_OWNER_PHASE_SELECTION_START16 = 208,
    CJGUI_OWNER_PHASE_SELECTION_END16 = 209,
    CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_COUNT = 210,
    CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_X_MILLI = 211,
    CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_Y_MILLI = 212,
    CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_WIDTH_MILLI = 213,
    CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_HEIGHT_MILLI = 214,
    CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_X_MILLI = 215,
    CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_Y_MILLI = 216,
    CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_WIDTH_MILLI = 217,
    CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_HEIGHT_MILLI = 218,
    CJGUI_OWNER_PHASE_SELECTION_CARET_HIDDEN = 219,
    CJGUI_OWNER_PHASE_SELECTION_FRAME_INDEX = 220,
    CJGUI_OWNER_PHASE_SELECTION_DRAW_OWNER_TURN = 221,
    CJGUI_OWNER_PHASE_INSTALLED_RANGE_MAIN = 222,
    CJGUI_OWNER_PHASE_DESTROY_CALLEE = 223,
    CJGUI_OWNER_PHASE_RANGE_CALLER = 224,
    CJGUI_OWNER_PHASE_OWNER_WAIT_ABSOLUTE_DEADLINE = 400,
    CJGUI_OWNER_PHASE_OWNER_WAIT_EFFECTIVE_DEADLINE = 401,
    CJGUI_OWNER_PHASE_OWNER_WAIT_OBSERVED_REVISION = 402,
    CJGUI_OWNER_PHASE_OWNER_WAIT_ENTRY_STATE = 403,
    CJGUI_OWNER_PHASE_OWNER_WAIT_ENTRY_READY = 404,
    CJGUI_OWNER_PHASE_OWNER_WAIT_COND_BEGIN = 405,
    CJGUI_OWNER_PHASE_OWNER_WAIT_COND_RETURN = 406,
    CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_REVISION_CHANGED = 407,
    CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_READY_EVENT = 408,
    CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_DEADLINE = 409,
    CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_ERROR = 410,
    CJGUI_OWNER_PHASE_OWNER_WAIT_EXIT_MAIN_THREAD = 411,
    CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_TICKET_REVISION = 412,
    CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_GLOBAL_REVISION = 413,
    CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_READY_REVISION = 414,
    CJGUI_OWNER_PHASE_OWNER_WAIT_NOTIFY_REFRESH_DEMAND_REVISION = 415,
};
enum { CjguiOwnerWaitNotifyTicketWork = 1, CjguiOwnerWaitNotifyGlobalWork = 2,
       CjguiOwnerWaitNotifyReadyEvent = 3, CjguiOwnerWaitNotifyRefreshDemand = 4 };
typedef struct CjguiOwnerWaitNotifyFact {
    uint64_t revision;
    uint64_t monoNs;
    uint64_t waitId;
    uint64_t ownerSession;
    uint64_t ownerTurn;
    uint64_t ownerGeneration;
    uint64_t sourceSession;
    uint32_t category;
} CjguiOwnerWaitNotifyFact;

enum { CjguiOwnerWaitExitRevisionChanged = 1, CjguiOwnerWaitExitReadyEvent = 2,
       CjguiOwnerWaitExitDeadline = 3, CjguiOwnerWaitExitError = 4,
       CjguiOwnerWaitExitMainThread = 5 };


// Opt-in owner pacing observations share Python/macOS's mach_absolute_time
// origin. They measure only the actual idle wait, never main-queue dispatch
// or event delivery. Keep those costs in the caller's full turn interval.
static inline uint64_t CjguiOwnerTraceNanoseconds(void) {
    mach_timebase_info_data_t timebase;
    mach_timebase_info(&timebase);
    return (uint64_t)(((__uint128_t)mach_absolute_time() * timebase.numer) /
                      MAX((uint32_t)1, timebase.denom));
}
static inline BOOL CjguiOwnerPhaseTraceEnabled(void) {
    const char *value = getenv("CJGUI_OWNER_PHASE_TRACE");
    return value && strcmp(value, "1") == 0;
}
static inline BOOL CjguiOwnerFormattedProjectionEnabled(void) {
    const char *light=getenv("CJGUI_OWNER_TRACE_LIGHT");
    return CjguiOwnerPhaseTraceEnabled() && !(light && strcmp(light,"1")==0);
}
static inline void CjguiTraceOwnerCpuSpan(uint64_t session, const char *name,
                                  uint64_t started, uint64_t cpuStarted) {
    (void)session; (void)name; (void)started; (void)cpuStarted;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceObserveTargetRaw(uint64_t session, uint64_t generation,
    uint64_t raw, uint64_t receipt, uint64_t eventType, BOOL cgAvailable, uint64_t userdata, int64_t sourcePid);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceRememberMainThread(void);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceEndWatch(uint8_t kind, uint64_t key, uint64_t managedThreadId,
    uint64_t session, uint64_t turn, uint64_t request, uint64_t dispatch, uint64_t generation);

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerTraceAppendAtWithOwnerIdentity(uint32_t kind, uint64_t session, uint64_t turn,
    uint64_t request, uint64_t dispatch, uint64_t generation, uint32_t phase, uint64_t span,
    uint64_t timestampOverride, uint64_t threadIdOverride, uint64_t ownerConsumeTurn,
    uint64_t ownerConsumeGeneration, BOOL ownerConsume, uint64_t managedThreadId);

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerTraceAppend(uint32_t kind, uint64_t session, uint64_t turn,
    uint64_t request, uint64_t dispatch, uint64_t generation, uint32_t phase, uint64_t span);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTraceDestroyCallee(uint64_t token,uint64_t generation,uint64_t step);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceDispatchSync(uint64_t session, uint64_t request,
    uint32_t phase, dispatch_block_t operation);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerTraceTextPositionDispatchSync(uint64_t session, uint64_t request,
    dispatch_block_t operation);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTraceOwnerPhase(uint64_t session, const char *name, uint64_t started);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiTraceOwnerIdleWait(uint64_t session, uint64_t started, uint64_t ended);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiOwnerWaitTraceEnabled(void);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerWaitTraceEmit(uint32_t phase, uint64_t waitId, uint32_t auxiliary,
    uint64_t value, uint64_t monoNs, uint64_t session, uint64_t turn, uint64_t generation,
    uint64_t threadId);

CJGUI_MACOS_NATIVE_PRIVATE CjguiOwnerWaitNotifyFact CjguiOwnerWaitTraceNotification(
    uint32_t category, uint64_t sourceSession);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerWaitTraceEmitNotify(const CjguiOwnerWaitNotifyFact *fact, uint64_t sessionCapacity);

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerWaitTraceBegin(uint64_t absoluteDeadlineNs,
    uint64_t effectiveDeadlineNs, uint64_t observedRevision, uint64_t entryMonoNs,
    uint64_t *outSession, uint64_t *outTurn, uint64_t *outGeneration, uint64_t *outThreadId,
    BOOL *outTracked);

CJGUI_MACOS_NATIVE_PRIVATE void CjguiOwnerWaitTraceFinish(uint64_t waitId, BOOL tracked, uint32_t reason,
    int32_t nativeStatus, uint64_t currentRevision, uint64_t exitMonoNs,
    uint64_t session, uint64_t turn, uint64_t generation, uint64_t threadId);

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerTraceCurrentTurn(void);

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiOwnerTraceCurrentTurnSequential(void);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiOwnerTraceWasObserved(void);

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiOwnerTraceMayCompleteCleanup(void);

CJGUI_MACOS_NATIVE_PRIVATE uint8_t CjguiOwnerTraceExportState(void);
