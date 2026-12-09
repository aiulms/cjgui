/* cjgui_windows_renderer_kernel.c -- Windows 渲染器内核单元。
   会话表/锁/计数与查找、trace 环与 owner 时钟、事件环、命令环与 dispatcher、
   ctx 助手、孤儿命令取回。 */
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <windowsx.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <dwrite.h>
#include <dxgi.h>
#include <imm.h>
#include <errno.h>
#include <float.h>
#include <limits.h>
#include <math.h>
#include <winreg.h>
#include <stdint.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cjgui_windows_renderer_internal.h"

/* CJGUI_WIN_INPUT_TRACE=<path>：窄桥输入链路一次性诊断，默认关闭。
   只记录到达/丢弃/入队/清空与 owned 会话声明，不改变任何生产判定。 */
static FILE *g_winInputTrace;
static int g_winInputTraceInit;
void cjgui_win_input_trace(const char *fmt, ...) {
    va_list ap;
    if (!g_winInputTraceInit) {
        const char *path;
        g_winInputTraceInit = 1;
        path = getenv("CJGUI_WIN_INPUT_TRACE");
        if (path && path[0]) g_winInputTrace = fopen(path, "ab");
    }
    if (!g_winInputTrace) return;
    fprintf(g_winInputTrace, "T=%llu TH=%lu ",
        (unsigned long long)GetTickCount64(), (unsigned long)GetCurrentThreadId());
    va_start(ap, fmt);
    vfprintf(g_winInputTrace, fmt, ap);
    va_end(ap);
    fputc('\n', g_winInputTrace);
    fflush(g_winInputTrace);
}
#define CJGUI_WINDOWS_OWNER_TRACE_CAPACITY 8192u
typedef struct CjguiWindowsOwnerTraceRow {
    uint64_t clockNs,session,turn,request,dispatch,generation,span;
    uint32_t kind,phase,tid;
} CjguiWindowsOwnerTraceRow;
static CjguiWindowsOwnerTraceRow g_windowsOwnerTrace[CJGUI_WINDOWS_OWNER_TRACE_CAPACITY];
static SRWLOCK g_windowsOwnerTraceLock = SRWLOCK_INIT;
static INIT_ONCE g_windowsOwnerTraceOnce = INIT_ONCE_STATIC_INIT;
static uint64_t g_windowsOwnerTraceCount;
static int g_windowsOwnerTraceEnabled;
static BOOL CALLBACK windows_owner_trace_init(PINIT_ONCE once,PVOID parameter,PVOID *context) {
    (void)once;(void)parameter;(void)context;
    const char *value=getenv("CJGUI_WINDOWS_TRACE_TIMING");
    g_windowsOwnerTraceEnabled=value && !strcmp(value,"1");
    return TRUE;
}
int cjgui_win_owner_trace_enabled(void) {
    InitOnceExecuteOnce(&g_windowsOwnerTraceOnce,windows_owner_trace_init,NULL,NULL);
    return g_windowsOwnerTraceEnabled;
}

/* Optional bounded diagnostics: record on the UI owner, batch-write on TRACE
 * or once after the owned pump joins. No per-input I/O. */
void cjgui_win_trace(CjguiWindowsRendererSession *s,const char *stage,
    uint64_t a,uint64_t b,uint64_t c,uint64_t d,uint64_t e,uint64_t f) {
    if (!s || !s->traceEnabled) return;
    CjguiWindowsTraceRow *r=&s->traceRows[s->traceCount++ % CJGUI_WINDOWS_TRACE_CAPACITY];
    *r=(CjguiWindowsTraceRow){stage,cjgui_internal_renderer_owner_clock_ns(),
        s->candidateScene.configured?s->candidateScene.version:s->sceneVersion,
        s->rangePrevSeq,(uint64_t)s->rangeOwnerVersion,a,b,c,d,e,f};
}
void cjgui_win_trace_dump(CjguiWindowsRendererSession *s,FILE *out) {
    uint64_t first=s->traceCount>CJGUI_WINDOWS_TRACE_CAPACITY?s->traceCount-CJGUI_WINDOWS_TRACE_CAPACITY:0;
    fprintf(out,"TRACE enabled=%u total=%llu retained=%llu\n",s->traceEnabled,
        (unsigned long long)s->traceCount,(unsigned long long)(s->traceCount-first));
    for(uint64_t i=first;i<s->traceCount;i++) {
        CjguiWindowsTraceRow *r=&s->traceRows[i%CJGUI_WINDOWS_TRACE_CAPACITY];
        fprintf(out,"TRACE_ROW index=%llu t_ns=%llu stage=%s scene=%llu seq=%llu owner=%llu a=%llu b=%llu c=%llu d=%llu e=%llu f=%llu\n",
            (unsigned long long)i,(unsigned long long)r->clockNs,r->stage,
            (unsigned long long)r->scene,(unsigned long long)r->seq,(unsigned long long)r->ownerVersion,
            (unsigned long long)r->a,(unsigned long long)r->b,(unsigned long long)r->c,
            (unsigned long long)r->d,(unsigned long long)r->e,(unsigned long long)r->f);
    }
}

void cjgui_win_trace_startup_paint(CjguiWindowsRendererSession *s, const char *event,
    uint64_t scene, uint32_t width, uint32_t height, uint32_t result) {
    if (!s->startupPaintTrace) return;
    fprintf(stderr, "CJGUI_WIN_PAINT event=%s clock_ns=%llu hwnd=%p dpi=%u width=%u height=%u "
        "resize=%llu scene=%llu frame=%llu result=0x%08lx\n", event,
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns(), (void *)s->hwnd,
        s->dpi, width, height, (unsigned long long)s->resizeVersion,
        (unsigned long long)scene, (unsigned long long)s->frameIndex, (unsigned long)result);
    fflush(stderr);
}

CjguiInternalRendererStatus cjgui_win_finish_pump_work(
    CjguiWindowsRendererSession *s, uint64_t started,
    CjguiInternalRendererStatus status) {
    if (s->traceEnabled) {
        uint64_t elapsed = cjgui_internal_renderer_owner_clock_ns() - started;
        DWORD self = GetCurrentThreadId();
        cjgui_win_trace(s, "pump_work", s->traceCurrentCommandId, 0u, elapsed,
            status, self, self);
    }
    return status;
}
void cjgui_win_dispatch_observed_message(CjguiWindowsRendererSession *s, MSG *message) {
    uint64_t started = s->traceEnabled ? cjgui_internal_renderer_owner_clock_ns() : 0u;
    TranslateMessage(message);
    DispatchMessageW(message);
    if (s->traceEnabled) {
        uint64_t elapsed = cjgui_internal_renderer_owner_clock_ns() - started;
        DWORD self = GetCurrentThreadId();
        cjgui_win_trace(s, "ui_message", message->message, 0u, elapsed, 0u, self, self);
    }
}

CjguiWindowsRendererSession cjgui_win_g_sessions[CJGUI_WINDOWS_SESSION_CAPACITY];
CRITICAL_SECTION cjgui_win_g_sessionLock;
static INIT_ONCE g_sessionLockOnce = INIT_ONCE_STATIC_INIT;
volatile LONG64 cjgui_win_g_nextSessionToken = 0;
volatile LONG64 cjgui_win_g_nextSessionGeneration = 0;
volatile LONG64 cjgui_win_g_nextCoordinateEpoch = 0;
volatile LONG64 cjgui_win_g_nextCompositionId = 0;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
volatile LONG64 cjgui_win_g_contractLiveTextTextureBytes = 0;
volatile LONG cjgui_win_g_contractLiveTextTextureResources = 0;
#endif


uint64_t cjgui_win_next_positive_counter(volatile LONG64 *counter) {
    LONG64 current = InterlockedCompareExchange64(counter, 0, 0);
    for (;;) {
        if (current < 0 || current == INT64_MAX) return 0u;
        LONG64 next = current + 1;
        LONG64 observed = InterlockedCompareExchange64(counter, next, current);
        if (observed == current) return (uint64_t)next;
        current = observed;
    }
}

static BOOL CALLBACK init_session_lock_once(PINIT_ONCE once, PVOID param, PVOID *ctx) {
    (void)once;
    (void)param;
    (void)ctx;
    InitializeCriticalSection(&cjgui_win_g_sessionLock);
    return TRUE;
}

void cjgui_win_ensure_session_lock(void) {
    (void)InitOnceExecuteOnce(&g_sessionLockOnce, init_session_lock_once, NULL, NULL);
}

CjguiWindowsRendererSession *cjgui_win_find_session(uint64_t token) {
    if (token == 0) return NULL;
    cjgui_win_ensure_session_lock();
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    CjguiWindowsRendererSession *found = NULL;
    for (uint32_t i = 0; i < CJGUI_WINDOWS_SESSION_CAPACITY; ++i) {
        if (cjgui_win_g_sessions[i].occupied && cjgui_win_g_sessions[i].token == token) {
            found = &cjgui_win_g_sessions[i];
            break;
        }
    }
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    return found;
}

/* ä¼è¯æææ§æ¥ï¼çº¿ç¨æ¨¡åè§æä»¶å¤´ï¼ï¼çªå£ä¸æ¶æ¯æ³µå½èªæ UI çº¿ç¨ï¼é©±å¨çº¿ç¨å¯ä»¥æ¯ä»»æ OS çº¿ç¨ï¼æ­¤å¤åªç¡®è®¤ä¼è¯å­å¨ï¼ä¸åå OS çº¿ç¨äº²åæ­è¨ã */
CjguiInternalRendererStatus cjgui_win_require_session(const CjguiWindowsRendererSession *s) {
    if (!s) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    return CJGUI_INTERNAL_RENDERER_OK;
}

int cjgui_win_push_event_payload_internal(CjguiWindowsRendererSession *s,
    const CjguiInternalRendererEvent *event, const char *payload,
    uint32_t payloadLength, int terminal) {
    if (!s || !event) return 0;
    uint32_t terminalFlags = (uint32_t)terminal;
    uint32_t reserveBytes = s->compositionTerminalReserved && !(terminalFlags & 1u)
        ? CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY : 0u;
    uint32_t maxBytes = CJGUI_WINDOWS_EVENT_TEXT_BUDGET > reserveBytes
        ? CJGUI_WINDOWS_EVENT_TEXT_BUDGET - reserveBytes : 0u;
    uint32_t reserveSlots = (s->compositionTerminalReserved && !(terminalFlags & 1u) ? 1u : 0u) +
        (terminalFlags & 2u ? 0u : s->pointerTerminalReservedSlots);
    if (payloadLength > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY ||
        s->eventTextBytes > maxBytes || payloadLength > maxBytes - s->eventTextBytes) {
        s->eventQueueFull = 1;
        return 0;
    }
    if (s->eventCount >= CJGUI_WINDOWS_EVENT_CAPACITY - reserveSlots) {
        s->eventQueueFull = 1;
        return 0;
    }
    char *copy = NULL;
    if (payloadLength) {
        if (!payload) {
            s->eventQueueFull = 1;
            return 0;
        }
        copy = (char *)malloc((size_t)payloadLength + 1u);
        if (!copy) {
            s->eventQueueFull = 1;
            return 0;
        }
        memcpy(copy, payload, payloadLength);
        copy[payloadLength] = '\0';
    }
    uint32_t slot = s->eventTail;
    s->events[slot] = *event;
    memset(s->selectionGestureSlots[slot],0,sizeof(s->selectionGestureSlots[slot]));
    memset(&s->pointerGeometries[slot], 0, sizeof(s->pointerGeometries[slot]));
    s->pointerSessionGenerations[slot] = 0u;
    s->pointerCoordinateEpochs[slot] = 0u;
    s->pointerSequences[slot] = 0u;
    s->eventTextPayloads[slot] = copy;
    s->eventTextLengths[slot] = payloadLength;
    s->eventTail = (s->eventTail + 1) % CJGUI_WINDOWS_EVENT_CAPACITY;
    s->eventCount += 1;
    s->eventTextBytes += payloadLength;
    if ((terminalFlags & 1u) && s->compositionTerminalReserved)
        s->compositionTerminalReserved = 0u;
    if (terminalFlags & 2u) s->pointerTerminalReservedSlots = 0u;
    return 1;
}

int cjgui_win_push_event_payload(CjguiWindowsRendererSession *s,
    const CjguiInternalRendererEvent *event, const char *payload, uint32_t payloadLength) {
    return cjgui_win_push_event_payload_internal(s, event, payload, payloadLength, 0);
}

int cjgui_win_push_event(CjguiWindowsRendererSession *s,
    const CjguiInternalRendererEvent *event) {
    return cjgui_win_push_event_payload(s, event, NULL, 0u);
}

void cjgui_win_enqueue_window_event(CjguiWindowsRendererSession *s, uint32_t kind) {
    CjguiInternalRendererEvent event;
    memset(&event, 0, sizeof(event));
    event.kind = kind;
    event.resourceId = -1;
    event.gesturePointerId = -1;
    event.replacementStart16 = -1;
    event.markedStart16 = -1;
    event.projectionVersion = s->sceneVersion;
    (void)cjgui_win_push_event(s, &event);
}

static int64_t windows_pointer_integer(double coordinate) {
    if (!isfinite(coordinate)) return 0;
    if (coordinate >= (double)INT64_MAX) return INT64_MAX;
    if (coordinate <= (double)INT64_MIN) return INT64_MIN;
    return (int64_t)(coordinate >= 0.0 ? floor(coordinate + 0.5) : ceil(coordinate - 0.5));
}

int cjgui_win_event_room(CjguiWindowsRendererSession *s, uint32_t events,
    uint32_t payloadBytes) {
    if (!s) return 0;
    uint32_t reserveBytes = s->compositionTerminalReserved ? CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY : 0u;
    uint32_t maxBytes = CJGUI_WINDOWS_EVENT_TEXT_BUDGET > reserveBytes
        ? CJGUI_WINDOWS_EVENT_TEXT_BUDGET - reserveBytes : 0u;
    uint32_t reserveSlots = (s->compositionTerminalReserved ? 1u : 0u) +
        s->pointerTerminalReservedSlots;
    if (events > CJGUI_WINDOWS_EVENT_CAPACITY - reserveSlots ||
        s->eventCount > CJGUI_WINDOWS_EVENT_CAPACITY - reserveSlots - events ||
        payloadBytes > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY ||
        s->eventTextBytes > maxBytes || payloadBytes > maxBytes - s->eventTextBytes) {
        s->eventQueueFull = 1u;
        return 0;
    }
    return 1;
}

int cjgui_win_push_node_event(CjguiWindowsRendererSession *s, uint32_t index,
    const CjguiWindowsSceneNode *entry, uint64_t projectionVersion, uint32_t kind,
    uint32_t selectionStart, uint32_t selectionEnd, double x, double y,
    uint64_t bindingEpoch, const char *payload) {
    if (!s || !entry || !entry->hasNode) return 0;
    if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS && entry->node.nodeId)
        s->focusTraversalNodeId = entry->node.nodeId;
    int pointer = kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL;
    uint64_t sequence = 0u;
    if (pointer) {
        if (!bindingEpoch || bindingEpoch != s->mouseGestureEpoch) return 0;
        if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN) sequence = 1u;
        else {
            if (!s->mousePointerSequence || s->mousePointerSequence == UINT64_MAX) return 0;
            sequence = s->mousePointerSequence + 1u;
        }
    }
    uint32_t payloadBytes = payload ? (uint32_t)strlen(payload) : 0u;
    CjguiInternalRendererEvent event;
    memset(&event, 0, sizeof(event));
    event.kind = kind;
    event.recordIndex = index;
    event.selectionStart = selectionStart;
    event.selectionEnd = selectionEnd;
    event.nodeId = entry->node.nodeId;
    event.projectionVersion = projectionVersion;
    event.resourceId = entry->node.resourceId;
    event.nodeKind = entry->node.nodeKind;
    event.pointerX = windows_pointer_integer(x);
    event.pointerY = windows_pointer_integer(y);
    event.gesturePointerId = -1;
    event.replacementStart16 = -1;
    event.markedStart16 = -1;
    event.bindingEpoch = bindingEpoch;
    event.acceptedBindingEpoch = entry->node.acceptedBindingEpoch;
    uint32_t terminal = (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_END ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL) ? 2u : 0u;
    if (!cjgui_win_push_event_payload_internal(s, &event, payload, payloadBytes, (int)terminal)) return 0;
    uint32_t slot = (s->eventTail + CJGUI_WINDOWS_EVENT_CAPACITY - 1u) % CJGUI_WINDOWS_EVENT_CAPACITY;
    CjguiInternalRendererPointerEventGeometry *geometry = &s->pointerGeometries[slot];
    geometry->present = 1u;
    geometry->kind = kind;
    geometry->nodeId = entry->node.nodeId;
    geometry->projectionVersion = projectionVersion;
    geometry->resourceId = entry->node.resourceId;
    geometry->nodeKind = entry->node.nodeKind;
    geometry->x = x;
    geometry->y = y;
    geometry->translateX = entry->geometry.translateX;
    geometry->translateY = entry->geometry.translateY;
    s->pointerSessionGenerations[slot] = s->sessionGeneration;
    s->pointerCoordinateEpochs[slot] = s->coordinateEpoch;
    s->pointerSequences[slot] = sequence;
    if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED &&
        s->selectionGesturePhase && s->selectionGestureCurrent[1] &&
        s->selectionGestureCurrent[4] == entry->node.nodeId &&
        s->selectionGestureCurrent[5] == (uint64_t)entry->node.resourceId &&
        s->selectionGestureCurrent[6] == entry->node.nodeKind) {
        uint64_t *fact=s->selectionGestureSlots[slot];
        if(s->selectionGestureProductionNext==UINT64_MAX){
            s->selectionGestureCurrent[15]=6u;s->selectionGesturePhase=0u;
        }else{
        memcpy(fact,s->selectionGestureCurrent,sizeof(s->selectionGestureCurrent));
        fact[2]=++s->selectionGestureProductionNext;fact[3]=s->selectionGesturePhase;
        fact[7]=entry->node.acceptedBindingEpoch;fact[8]=projectionVersion;
        fact[9]=s->coordinateEpoch;fact[10]=entry->layoutLease;
        fact[11]=selectionStart;fact[12]=selectionEnd;
        fact[13]=s->selectionGesturePhase==1u?selectionStart:s->mouseAnchor16;
        fact[14]=s->selectionGesturePhase==1u?selectionEnd:s->mouseLastCaret16;
        fact[15]=s->selectionGesturePhase==3u?2u:1u;
        memcpy(s->selectionGestureCurrent,fact,sizeof(s->selectionGestureCurrent));
        s->selectionGesturePhase=0u;
        }
    }
    if (pointer) s->mousePointerSequence = sequence;
    s->dbgPushLog[s->dbgPushCount % 8u] = kind;
    s->dbgPushCount += 1u;
    return 1;
}

int cjgui_win_is_text_input_node(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
}

int cjgui_win_is_pressable_node(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE;
}

CjguiInternalRendererStatus cjgui_win_pop_event(CjguiWindowsRendererSession *s,
    CjguiInternalRendererEvent *outEvent) {
    s->lastPointerFifoGeneration = s->lastPointerFifoCoordinate = 0u;
    s->lastPointerFifoBinding = s->lastPointerFifoSequence = 0u;
    s->lastPointerFifoPhase = 0u;
    memset(s->selectionGesturePopped,0,sizeof(s->selectionGesturePopped));
    if (s->eventCount == 0) return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
    uint32_t slot = s->eventHead;
    *outEvent = s->events[slot];
    uint64_t *gesture=s->selectionGestureSlots[slot];
    if (outEvent->kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED &&
        gesture[0]==s->sessionGeneration && gesture[4]==outEvent->nodeId &&
        gesture[5]==(uint64_t)outEvent->resourceId && gesture[6]==outEvent->nodeKind &&
        gesture[8]==outEvent->projectionVersion && gesture[11]==outEvent->selectionStart &&
        gesture[12]==outEvent->selectionEnd) {
        memcpy(s->selectionGesturePopped,gesture,sizeof(s->selectionGesturePopped));
    }
    memset(gesture,0,sizeof(s->selectionGestureSlots[slot]));
    s->lastPointerGeometry = s->pointerGeometries[slot];
    uint64_t pointerSessionGeneration = s->pointerSessionGenerations[slot];
    uint64_t pointerCoordinateEpoch = s->pointerCoordinateEpochs[slot];
    memset(&s->pointerGeometries[slot], 0, sizeof(s->pointerGeometries[slot]));
    if (s->lastPointerGeometry.present &&
        s->lastPointerGeometry.kind == outEvent->kind &&
        s->lastPointerGeometry.nodeId == outEvent->nodeId &&
        s->lastPointerGeometry.projectionVersion == outEvent->projectionVersion &&
        pointerSessionGeneration == s->sessionGeneration && pointerCoordinateEpoch != 0u) {
        s->lastPumpedSessionGeneration = pointerSessionGeneration;
        s->lastPumpedCoordinateEpoch = pointerCoordinateEpoch;
        if (s->pointerSequences[slot] && outEvent->bindingEpoch) {
            s->lastPointerFifoGeneration = pointerSessionGeneration;
            s->lastPointerFifoCoordinate = pointerCoordinateEpoch;
            s->lastPointerFifoBinding = outEvent->bindingEpoch;
            s->lastPointerFifoSequence = s->pointerSequences[slot];
            s->lastPointerFifoPhase = outEvent->kind;
        }
    } else {
        s->lastPumpedSessionGeneration = 0u;
        s->lastPumpedCoordinateEpoch = 0u;
    }
    s->pointerSessionGenerations[slot] = 0u;
    s->pointerCoordinateEpochs[slot] = 0u;
    s->pointerSequences[slot] = 0u;
    free(s->formEventText);
    s->formEventText = s->eventTextPayloads[slot];
    if (s->eventTextBytes >= s->eventTextLengths[slot])
        s->eventTextBytes -= s->eventTextLengths[slot];
    else
        s->eventTextBytes = 0u;
    s->eventTextPayloads[slot] = NULL;
    s->eventTextLengths[slot] = 0u;
    s->eventHead = (s->eventHead + 1u) % CJGUI_WINDOWS_EVENT_CAPACITY;
    s->eventCount -= 1u;
    if (s->eventQueueFull) {
        s->eventQueueFull = 0;
        CjguiInternalRendererEvent full;
        memset(&full, 0, sizeof(full));
        full.kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_INPUT_QUEUE_FULL;
        full.resourceId = -1;
        full.gesturePointerId = -1;
        full.replacementStart16 = -1;
        full.markedStart16 = -1;
        full.projectionVersion = s->sceneVersion;
        (void)cjgui_win_push_event(s, &full);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

void cjgui_win_initialize_empty_event(CjguiInternalRendererEvent *event) {
    memset(event, 0, sizeof(*event));
    event->resourceId = -1;
    event->gesturePointerId = -1;
    event->replacementStart16 = -1;
    event->markedStart16 = -1;
}

/* ---- UI dispatcher 命令机制（phase 1：pump/destroy 封送） ----
   会话逻辑在 UI（泵）线程执行；C ABI 入口封送命令并等待完成。
   每条命令至多执行一次：started 由 UI 线程置位；cancelled 仅 destroy-A
   对尚未开始的排队命令置位。调用者无限等待 doneEvent；UI 线程以有界
   切片推进，保证完成；线程消亡只可能发生在 destroy 回收路径，其等待者
   均已先结算。栈上命令块依赖此等待不变式，禁止提前返回。 */
int cjgui_win_cmd_ring_full_locked(CjguiWindowsRendererSession *s) {
    return ((s->cmdHead + 1u) % CJGUI_WINDOWS_CMD_RING_CAPACITY) == s->cmdTail;
}
/* 调用时持有 cmdLock；返回后不再引用 session。phase-B 延期的唯一
   接收方是最后一个等待者，其命令 ctx/信封仍由自己的退出路径处理。 */
static void release_dispatcher_waiter_locked(CjguiWindowsRendererSession *s) {
    s->cmdWaiters -= 1u;
    int cleanup = !s->cmdWaiters && s->callerCleanupDeferred;
    if (cleanup) s->callerCleanupDeferred = 0u;
    LeaveCriticalSection(&s->cmdLock);
    if (cleanup) cjgui_win_destroy_caller_phase_b(s);
}

/* cmdLock 内完成通知、归属移交和可回收完成发布。离开锁后执行方不再
   访问信封；等待方也必须在同一锁内认领结果，通知唤醒不等于交接完成。 */
static void complete_dispatcher_command(CjguiWindowsRendererSession *s,
    CjguiWindowsCommand2 *cmd, CjguiInternalRendererStatus status) {
    if (status==CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR && s->failureDiagnosticCount<32u &&
        getenv("PHAROS_WINDOWS_TEST_PROBE_FILE")) {
        ++s->failureDiagnosticCount;
        fprintf(stderr,"CJGUI_WINDOWS_API_FAIL api=%s cmd=%llu scene=%llu candidate=%llu hr=%08lx\n",cmd->apiName,
            (unsigned long long)cmd->commandId,(unsigned long long)s->sceneVersion,
            (unsigned long long)s->candidateScene.version,(unsigned long)s->lastGraphicsFailure);
    }
    EnterCriticalSection(&s->cmdLock);
    cmd->status = status;
    if (cmd->fireAndForget) {
        if (cmd->ctxFree) cmd->ctxFree(cmd->ctx);
        if (cmd->doneEvent) CloseHandle(cmd->doneEvent);
        free(cmd);
    } else if (cmd->orphaned) {
        cmd->done = 1;
        if (s->cmdHoldCount < CJGUI_WINDOWS_CMD_HOLD_CAPACITY) {
            s->cmdHold[(s->cmdHoldHead + s->cmdHoldCount) %
                CJGUI_WINDOWS_CMD_HOLD_CAPACITY] = cmd;
            s->cmdHoldCount += 1u;
        } else {
            s->orphanedDropped += 1u;
            if (cmd->ctxFree) cmd->ctxFree(cmd->ctx);
            if (cmd->doneEvent) CloseHandle(cmd->doneEvent);
            free(cmd);
        }
    } else {
        if (cmd->doneEvent) SetEvent(cmd->doneEvent);
        cmd->done = 1;
    }
    LeaveCriticalSection(&s->cmdLock);
}

/* 通用命令执行（只在 UI 线程调用）：按 token 查找会话并核代次/退役，
   再运行 proc；记录调用/执行/HWND tid 身份。调用者栈永不被引用。 */
static void execute_dispatcher_command(CjguiWindowsRendererSession *hint,
    CjguiWindowsCommand2 *cmd) {
    DWORD self = GetCurrentThreadId();
    CjguiWindowsRendererSession *s = cjgui_win_find_session(cmd->token);
    if (!s || s->pumpThreadId == 0u || self != s->pumpThreadId) {
        complete_dispatcher_command(hint, cmd, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR);
        return;
    }
    if (cmd->cancelled || s->retiring ||
        (cmd->generation != 0u && cmd->generation != s->sessionGeneration)) {
        complete_dispatcher_command(s, cmd, CJGUI_INTERNAL_RENDERER_INVALID_SESSION);
        return;
    }
    cmd->started = 1;
    uint64_t executeAt=s->traceEnabled?cjgui_internal_renderer_owner_clock_ns():0;
    uint64_t previousTraceCommand = 0u;
    if (s->traceEnabled) {
        previousTraceCommand = s->traceCurrentCommandId;
        s->traceCurrentCommandId = cmd->commandId;
    }
    cmd->status = cmd->proc(s, cmd->ctx);
    if (s->traceEnabled) {
        const char *traceStage = !strcmp(cmd->apiName,"pump_event") ? "dispatch_pump" :
            !strcmp(cmd->apiName,"present") ? "dispatch" :
            !strcmp(cmd->apiName,"claim_range") ? "dispatch_range_claim" :
            !strcmp(cmd->apiName,"copy_bytes") ? "dispatch_range_copy" :
            !strcmp(cmd->apiName,"ack_range") ? "dispatch_range_ack" :
            !strcmp(cmd->apiName,"begin_prep") ? "dispatch_prep_begin" :
            !strcmp(cmd->apiName,"prepare_node") ? "dispatch_prep_prepare" :
            !strcmp(cmd->apiName,"prepare_node_batch") ? "dispatch_prep_prepare" :
            !strcmp(cmd->apiName,"reuse_node_batch") ? "dispatch_prep_reuse" :
            !strcmp(cmd->apiName,"advance_prep") ? "dispatch_prep_advance" :
            !strcmp(cmd->apiName,"promote_prep") ? "dispatch_prep_promote" :
            !strcmp(cmd->apiName,"cancel_prep") ? "dispatch_prep_cancel" :
            !strcmp(cmd->apiName,"drain_retirement") ? "dispatch_prep_drain" : "dispatch_other";
        if (traceStage)
            cjgui_win_trace(s,traceStage,cmd->commandId,executeAt-cmd->queuedNs,
                cjgui_internal_renderer_owner_clock_ns()-executeAt,cmd->status,cmd->callerTid,self);
    }
    if (s->traceEnabled) s->traceCurrentCommandId = previousTraceCommand;
    s->lastExecCallerTid = cmd->callerTid;
    s->lastExecTid = self;
    {
        DWORD hwndTid = 0u;
        if (s->hwnd) hwndTid = GetWindowThreadProcessId(s->hwnd, NULL);
        s->lastExecHwndTid = hwndTid ? hwndTid : self;
    }
    {
        size_t n = 0;
        while (n + 1u < sizeof(s->lastExecApi) && cmd->apiName[n]) {
            s->lastExecApi[n] = cmd->apiName[n];
            ++n;
        }
        s->lastExecApi[n] = '\0';
    }
    s->lastExecStatus = cmd->status;
    complete_dispatcher_command(s, cmd, cmd->status);
}

void cjgui_win_drain_dispatcher_commands(CjguiWindowsRendererSession *s, int skipPumpAndDestroy) {
    for (;;) {
        CjguiWindowsCommand2 *cmd = NULL;
        EnterCriticalSection(&s->cmdLock);
        if (s->cmdHead != s->cmdTail) {
            CjguiWindowsCommand2 *front = s->cmdRing[s->cmdTail % CJGUI_WINDOWS_CMD_RING_CAPACITY];
            if (skipPumpAndDestroy && front &&
                (front->kind == CJGUI_WINDOWS_CMD_PUMP || front->kind == CJGUI_WINDOWS_CMD_DESTROY)) {
                LeaveCriticalSection(&s->cmdLock);
                return;
            }
            cmd = front;
            s->cmdTail = (s->cmdTail + 1u) % CJGUI_WINDOWS_CMD_RING_CAPACITY;
            /* 出队即认领（锁内）：超时方看到 started 即不得释放，
               只能走 in-flight 移交；杜绝“已出队、未 started”窗口的释放竞态。 */
            cmd->started = 1;
        }
        LeaveCriticalSection(&s->cmdLock);
        if (!cmd) return;
        execute_dispatcher_command(s, cmd);
    }
}

/* 通用同步封送：调用者只给 token；路由快照读锁保护，会话解析与
   代次/退役检查在 UI 线程；堆信封，调用者栈返回后永不被引用。 */
/* outCommandId retains the legacy in-flight handoff meaning. completed is
   the terminal envelope claimed by this waiter, not operation/paint success.
   Both outputs are synchronous caller-stack values and are never retained. */
CjguiInternalRendererStatus cjgui_win_dispatch_sync_with_completed(uint64_t token,
    const char *apiName, uint32_t kind, CjguiWindowsUiProc proc, void *ctx,
    CjguiWindowsCtxFree ctxFree, uint32_t timeoutMs, uint64_t *outCommandId, uint64_t *outCompletedCommandId) {
    if (outCommandId) *outCommandId = 0u;
    if (outCompletedCommandId) *outCompletedCommandId = 0u;
    if (!proc) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    DWORD caller = GetCurrentThreadId();
    CjguiWindowsRendererSession *route = cjgui_win_find_session(token);
    if (!route) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    DWORD uiTid = route->pumpThreadId;
    uint64_t generation = route->sessionGeneration;
    int retiring = route->retiring;
    int running = route->pumpThreadRunning;
    if (retiring) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (uiTid != 0u && caller == uiTid) {
        CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
        if (!s || s->sessionGeneration != generation || s->retiring)
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        CjguiInternalRendererStatus st = proc(s, ctx);
        s->lastExecCallerTid = caller;
        s->lastExecTid = caller;
        {
            DWORD hwndTid = 0u;
            if (s->hwnd) hwndTid = GetWindowThreadProcessId(s->hwnd, NULL);
            s->lastExecHwndTid = hwndTid ? hwndTid : caller;
        }
        {
            size_t n = 0;
            if (apiName) while (n + 1u < sizeof(s->lastExecApi) && apiName[n]) {
                s->lastExecApi[n] = apiName[n];
                ++n;
            }
            s->lastExecApi[n] = '\0';
        }
        s->lastExecStatus = st;
        return st;
    }
    if (!running || uiTid == 0u) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CjguiWindowsCommand2 *cmd =
        (CjguiWindowsCommand2 *)calloc(1u, sizeof(CjguiWindowsCommand2));
    if (!cmd) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    HANDLE doneEvent = CreateEventW(NULL, FALSE, FALSE, NULL);
    if (!doneEvent) {
        free(cmd);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    cmd->token = token;
    cmd->generation = generation;
    cmd->kind = kind;
    cmd->queuedNs=route->traceEnabled?cjgui_internal_renderer_owner_clock_ns():0;
    if (apiName) {
        size_t n = 0;
        while (n + 1u < sizeof(cmd->apiName) && apiName[n]) {
            cmd->apiName[n] = apiName[n];
            ++n;
        }
    }
    cmd->proc = proc;
    cmd->ctx = ctx;
    cmd->ctxFree = ctxFree;
    cmd->callerTid = caller;
    cmd->status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    cmd->doneEvent = doneEvent;
    EnterCriticalSection(&route->cmdLock);
    if (route->retiring || route->sessionGeneration != generation) {
        LeaveCriticalSection(&route->cmdLock);
        CloseHandle(doneEvent);
        free(cmd);
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (cjgui_win_cmd_ring_full_locked(route)) {
        LeaveCriticalSection(&route->cmdLock);
        CloseHandle(doneEvent);
        free(cmd);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    EnterCriticalSection(&cjgui_win_g_sessionLock);
    cmd->commandId = ++route->cmdNextId;
    LeaveCriticalSection(&cjgui_win_g_sessionLock);
    if (cmd->commandId == 0u) cmd->commandId = 1u;
    route->cmdRing[route->cmdHead % CJGUI_WINDOWS_CMD_RING_CAPACITY] = cmd;
    route->cmdHead = (route->cmdHead + 1u) % CJGUI_WINDOWS_CMD_RING_CAPACITY;
    route->cmdWaiters += 1u;
    SetEvent(route->cmdWakeEvent);
    LeaveCriticalSection(&route->cmdLock);
    DWORD waited = WaitForSingleObject(doneEvent, timeoutMs);
    if (waited != WAIT_OBJECT_0) {
        /* 超时：出队认领与取消标记都在 cmdLock 内完成，此处锁内一次读完
           started/cancelled/done，再决定摘除、成功认领还是移交；杜绝释放竞态。
           done 置位意味着 UI 线程已完成本命令（F1 保证其通知/移交决定与
           orphaned 读取原子）：done 且未 orphaned 即正常完成，走成功认领，
           不得按超时释放或转 in-flight；done 且已 orphaned 说明信封已入 hold，
           只转 IN_FLIGHT 供 reap 取回。 */
        int wasStarted = 0;
        int wasCancelled = 0;
        int wasDone = 0;
        int wasOrphaned = 0;
        int removed = 0;
        CjguiInternalRendererStatus doneStatus = CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT;
        EnterCriticalSection(&route->cmdLock);
        wasStarted = cmd->started;
        wasCancelled = cmd->cancelled;
        wasDone = cmd->done;
        wasOrphaned = cmd->orphaned;
        if (wasDone && !wasOrphaned) {
            doneStatus = cmd->cancelled
                ? CJGUI_INTERNAL_RENDERER_INVALID_SESSION : cmd->status;
        }
        if (!wasStarted && !wasCancelled && !wasDone) {
            uint32_t w = route->cmdTail;
            while (w != route->cmdHead) {
                if (route->cmdRing[w % CJGUI_WINDOWS_CMD_RING_CAPACITY] == cmd) {
                    uint32_t v = w;
                    while (v != route->cmdHead) {
                        uint32_t nxt = (v + 1u) % CJGUI_WINDOWS_CMD_RING_CAPACITY;
                        if (nxt == route->cmdHead) break;
                        route->cmdRing[v % CJGUI_WINDOWS_CMD_RING_CAPACITY] =
                            route->cmdRing[nxt % CJGUI_WINDOWS_CMD_RING_CAPACITY];
                        v = nxt;
                    }
                    route->cmdHead = (route->cmdHead + CJGUI_WINDOWS_CMD_RING_CAPACITY - 1u) %
                        CJGUI_WINDOWS_CMD_RING_CAPACITY;
                    removed = 1;
                    break;
                }
                w = (w + 1u) % CJGUI_WINDOWS_CMD_RING_CAPACITY;
            }
            if (removed) {
                cmd->cancelled = 1;
                cmd->done = 1;
            }
        }
        if (!wasStarted && !removed) wasCancelled = cmd->cancelled;
        if (wasDone && !wasOrphaned) {
            if (outCompletedCommandId) *outCompletedCommandId = cmd->commandId;
            release_dispatcher_waiter_locked(route);
            CloseHandle(doneEvent);
            free(cmd);
            return doneStatus;
        }
        if (wasDone && wasOrphaned) {
            if (outCommandId) *outCommandId = cmd->commandId;
            release_dispatcher_waiter_locked(route);
            return CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT;
        }
        if (wasStarted && outCommandId) *outCommandId = cmd->commandId;
        if (wasStarted) {
            /* 已认领（出队）或正在执行：转 in-flight。信封/ctx/句柄一律移交
               hold，由 reap 或 teardown 单次回收；调用者不得释放、不得重发。 */
            cmd->orphaned = 1;
            route->orphanedCommands += 1u;
        }
        release_dispatcher_waiter_locked(route);
        if (wasStarted) {
            return CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT;
        }
        if (removed || wasCancelled) {
            /* 摘除成功或关闭已取消：ctx 按“除 IN_FLIGHT 外失败由 wrapper
               释放”约定归调用者；信封就地释放（此前漏 free）。 */
            if (ctxFree) ctxFree(ctx);
            CloseHandle(doneEvent);
            free(cmd);
            return wasCancelled ? CJGUI_INTERNAL_RENDERER_INVALID_SESSION
                                : CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT;
        }
        /* 防御：未认领、未取消、环中无此命令——正常不可能到达；
           按超时释放，避免泄漏（此时无另一方能拥有它）。 */
        if (ctxFree) ctxFree(ctx);
        CloseHandle(doneEvent);
        free(cmd);
        return CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT;
    }
    EnterCriticalSection(&route->cmdLock);
    CjguiInternalRendererStatus status = cmd->cancelled
        ? CJGUI_INTERNAL_RENDERER_INVALID_SESSION : cmd->status;
    if (outCompletedCommandId) *outCompletedCommandId = cmd->commandId;
    release_dispatcher_waiter_locked(route);
    CloseHandle(doneEvent);
    /* 成功/取消唤醒：信封由等待方一次释放（此前漏 free，常驻泄漏）；
       ctx 仍归调用者（各 wrapper 的非 TIMEOUT/IN_FLIGHT 分支释放）。 */
    free(cmd);
    return status;
}

CjguiInternalRendererStatus cjgui_win_dispatch_sync(uint64_t token,
    const char *apiName, uint32_t kind, CjguiWindowsUiProc proc, void *ctx,
    CjguiWindowsCtxFree ctxFree, uint32_t timeoutMs, uint64_t *outCommandId) {
    return cjgui_win_dispatch_sync_with_completed(token, apiName, kind, proc, ctx,
        ctxFree, timeoutMs, outCommandId, NULL);
}
void cjgui_win_free_ctx(void *ctx) {
    free(ctx);
}

char *cjgui_win_dup_string(const char *value) {
    if (!value) return NULL;
    size_t length = strlen(value) + 1u;
    char *copy = (char *)malloc(length);
    if (!copy) return NULL;
    memcpy(copy, value, length);
    return copy;
}

uint8_t *cjgui_win_dup_bytes(const void *bytes, uint32_t length) {
    if (!bytes) return NULL;
    uint8_t *copy = (uint8_t *)malloc(length ? length : 1u);
    if (!copy) return NULL;
    if (length) memcpy(copy, bytes, length);
    return copy;
}

void cjgui_win_fail_queued(CjguiWindowsRendererSession *s) {
    for (;;) {
        CjguiWindowsCommand2 *cmd = NULL;
        EnterCriticalSection(&s->cmdLock);
        if (s->cmdHead != s->cmdTail) {
            cmd = s->cmdRing[s->cmdTail % CJGUI_WINDOWS_CMD_RING_CAPACITY];
            s->cmdTail = (s->cmdTail + 1u) % CJGUI_WINDOWS_CMD_RING_CAPACITY;
            /* 摘除即认领执行责任。完成发布前的超时只能移交为 orphaned，
               不得释放已由关闭方持有的信封。 */
            cmd->started = 1;
            cmd->cancelled = 1;
        }
        LeaveCriticalSection(&s->cmdLock);
        if (!cmd) return;
        complete_dispatcher_command(s, cmd, CJGUI_INTERNAL_RENDERER_INVALID_SESSION);
    }
}

void cjgui_win_free_hold(CjguiWindowsRendererSession *s) {
    EnterCriticalSection(&s->cmdLock);
    while (s->cmdHoldCount > 0u) {
        CjguiWindowsCommand2 *cmd = s->cmdHold[s->cmdHoldHead %
            CJGUI_WINDOWS_CMD_HOLD_CAPACITY];
        s->cmdHoldHead = (s->cmdHoldHead + 1u) % CJGUI_WINDOWS_CMD_HOLD_CAPACITY;
        s->cmdHoldCount -= 1u;
        LeaveCriticalSection(&s->cmdLock);
        if (cmd->ctxFree) cmd->ctxFree(cmd->ctx);
        if (cmd->doneEvent) CloseHandle(cmd->doneEvent);
        free(cmd);
        EnterCriticalSection(&s->cmdLock);
    }
    LeaveCriticalSection(&s->cmdLock);
}

/* 取回保留的已完成孤儿命令（禁重发副作用后的状态查询）。 */
CjguiInternalRendererStatus cjgui_internal_renderer_reap_orphaned_command(
    uint64_t token, uint64_t *outCommandId,
    CjguiInternalRendererStatus *outStatus) {
    if (outCommandId) *outCommandId = 0u;
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    EnterCriticalSection(&s->cmdLock);
    CjguiWindowsCommand2 *cmd = NULL;
    if (s->cmdHoldCount > 0u) {
        cmd = s->cmdHold[s->cmdHoldHead % CJGUI_WINDOWS_CMD_HOLD_CAPACITY];
        s->cmdHoldHead = (s->cmdHoldHead + 1u) % CJGUI_WINDOWS_CMD_HOLD_CAPACITY;
        s->cmdHoldCount -= 1u;
    }
    LeaveCriticalSection(&s->cmdLock);
    if (!cmd) return CJGUI_INTERNAL_RENDERER_OK;
    if (outCommandId) *outCommandId = cmd->commandId;
    if (outStatus) *outStatus = cmd->status;
    if (cmd->ctxFree) cmd->ctxFree(cmd->ctx);
    if (cmd->doneEvent) CloseHandle(cmd->doneEvent);
    free(cmd);
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* 最近一次 UI 线程执行的命令身份：调用/执行/HWND tid＋API 名＋结果。 */
void cjgui_internal_renderer_debug_last_exec_identity(uint64_t token,
    uint64_t *outCallerTid, uint64_t *outExecTid, uint64_t *outHwndTid,
    char *outApi, uint64_t apiCapacity, int *outStatus) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s) return;
    EnterCriticalSection(&s->cmdLock);
    DWORD caller = s->lastExecCallerTid;
    DWORD exec = s->lastExecTid;
    DWORD hwnd = s->lastExecHwndTid;
    int st = (int)s->lastExecStatus;
    char api[64];
    memcpy(api, s->lastExecApi, sizeof(api));
    LeaveCriticalSection(&s->cmdLock);
    if (outCallerTid) *outCallerTid = (uint64_t)caller;
    if (outExecTid) *outExecTid = (uint64_t)exec;
    if (outHwndTid) *outHwndTid = (uint64_t)hwnd;
    if (outApi && apiCapacity) {
        uint64_t n = 0u;
        while (n + 1u < apiCapacity && n < sizeof(api) && api[n]) {
            outApi[n] = api[n];
            ++n;
        }
        outApi[n] = '\0';
    }
    if (outStatus) *outStatus = st;
}

/* Exact floor(remainder * 1e9 / frequency), without overflowing the
   intermediate product. Both inputs satisfy remainder < frequency. */
static uint64_t windows_qpc_fraction_ns(uint64_t remainder, uint64_t frequency) {
    uint64_t quotient = 0u, carry = 0u;
    for (int bit = 29; bit >= 0; --bit) {
        quotient *= 2u;
        if (carry >= frequency - carry) { carry -= frequency - carry; ++quotient; }
        else carry += carry;
        if ((1000000000u >> bit) & 1u) {
            if (carry >= frequency - remainder) { carry -= frequency - remainder; ++quotient; }
            else carry += remainder;
        }
    }
    return quotient;
}

uint64_t cjgui_internal_renderer_owner_clock_ns(void) {
    LARGE_INTEGER frequency, counter;
    if (!QueryPerformanceFrequency(&frequency) || !QueryPerformanceCounter(&counter) ||
        frequency.QuadPart <= 0 || counter.QuadPart < 0)
        return 0;
    uint64_t f = (uint64_t)frequency.QuadPart, c = (uint64_t)counter.QuadPart;
    uint64_t seconds = c / f;
    if (seconds > UINT64_MAX / 1000000000ull) return 0u;
    uint64_t whole = seconds * 1000000000ull;
    uint64_t fraction = windows_qpc_fraction_ns(c % f, f);
    if (fraction > UINT64_MAX - whole) return 0u;
    return whole + fraction;
}

uint64_t cjgui_internal_renderer_owner_trace_ns(void) {
    return cjgui_win_owner_trace_enabled() ? cjgui_internal_renderer_owner_clock_ns() : 0u;
}

uint64_t cjgui_internal_renderer_owner_trace_managed_record(uint32_t kind,uint64_t session,
    uint64_t turn,uint64_t request,uint64_t dispatch,uint64_t generation,
    uint32_t phase,uint64_t span,uint64_t managedId,uint8_t withWatch) {
    (void)managedId;(void)withWatch;
    if (!cjgui_win_owner_trace_enabled()) return 0u;
    CjguiWindowsOwnerTraceRow row={cjgui_internal_renderer_owner_clock_ns(),session,turn,request,
        dispatch,generation,span,kind,phase,GetCurrentThreadId()};
    AcquireSRWLockExclusive(&g_windowsOwnerTraceLock);
    uint64_t index=g_windowsOwnerTraceCount++;
    if (kind==1u || kind==3u || kind==19u) row.span=index+1u;
    g_windowsOwnerTrace[index%CJGUI_WINDOWS_OWNER_TRACE_CAPACITY]=row;
    ReleaseSRWLockExclusive(&g_windowsOwnerTraceLock);
    return row.span;
}

void cjgui_win_owner_trace_dump(FILE *out) {
    CjguiWindowsOwnerTraceRow *snapshot=malloc(sizeof(g_windowsOwnerTrace));
    if (!snapshot) {fprintf(out,"OWNER_TRACE snapshot_allocation_failed\n");return;}
    AcquireSRWLockShared(&g_windowsOwnerTraceLock);
    uint64_t total=g_windowsOwnerTraceCount;
    memcpy(snapshot,g_windowsOwnerTrace,sizeof(g_windowsOwnerTrace));
    ReleaseSRWLockShared(&g_windowsOwnerTraceLock);
    uint64_t first=total>CJGUI_WINDOWS_OWNER_TRACE_CAPACITY?total-CJGUI_WINDOWS_OWNER_TRACE_CAPACITY:0u;
    fprintf(out,"OWNER_TRACE enabled=%d total=%llu retained=%llu dropped=%llu\n",
        g_windowsOwnerTraceEnabled,(unsigned long long)total,(unsigned long long)(total-first),(unsigned long long)first);
    for(uint64_t i=first;i<total;++i) {
        CjguiWindowsOwnerTraceRow *r=&snapshot[i%CJGUI_WINDOWS_OWNER_TRACE_CAPACITY];
        fprintf(out,"OWNER_TRACE_ROW index=%llu t_ns=%llu kind=%u phase=%u session=%llu turn=%llu request=%llu dispatch=%llu generation=%llu span=%llu tid=%lu\n",
            (unsigned long long)i,(unsigned long long)r->clockNs,r->kind,r->phase,
            (unsigned long long)r->session,(unsigned long long)r->turn,(unsigned long long)r->request,
            (unsigned long long)r->dispatch,(unsigned long long)r->generation,(unsigned long long)r->span,(unsigned long)r->tid);
    }
    free(snapshot);
}

uint64_t cjgui_internal_renderer_owner_thread_cpu_ns(void) {
    FILETIME creation, exitTime, kernel, user;
    if (!GetThreadTimes(GetCurrentThread(), &creation, &exitTime, &kernel, &user)) return 0;
    ULARGE_INTEGER k, u;
    k.LowPart = kernel.dwLowDateTime; k.HighPart = kernel.dwHighDateTime;
    u.LowPart = user.dwLowDateTime; u.HighPart = user.dwHighDateTime;
    return (k.QuadPart + u.QuadPart) * 100ull;
}
