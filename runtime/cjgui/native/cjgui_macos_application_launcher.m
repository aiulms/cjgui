// Framework-owned macOS process host for a Cangjie GUI application.
//
// AppKit permanently owns the process main thread. The standard Cangjie entry
// instead runs on a worker attached to its runtime scheduler; the internal
// renderer synchronously marshals its narrow operations back to AppKit. This
// file owns no application state, controller, external authorization or UI
// layout, and exposes no lifecycle foreign function to application code.

#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cjgui_internal_renderer.h"
#include "cjgui_native_bridge.h"

// Opt-in, listen-only observations of this process's own synthetic test keys.
// userData narrows logging only; it is never an input authority or routing key.
static uint32_t gCjguiApplicationKeyTraceCount;
static uint32_t gCjguiQuartzKeyTraceCount;
static uint32_t gCjguiOwnedApplicationPointerCount;
static void CjguiTraceApplicationPointer(CGEventRef cg,const char *phase,NSEvent *event) {
    if (!getenv("CJGUI_OWNED_POINTER_TRACE") || gCjguiOwnedApplicationPointerCount>=24 || !cg) return;
    CGEventType type=CGEventGetType(cg);
    int64_t data=CGEventGetIntegerValueField(cg,kCGEventSourceUserData);
    if ((type!=kCGEventLeftMouseDown && type!=kCGEventLeftMouseDragged && type!=kCGEventLeftMouseUp) || data<0 || data>4096) return;
    CGPoint point=CGEventGetLocation(cg);NSPoint local=event ? event.locationInWindow : NSZeroPoint;
    fprintf(stderr,"CJGUI_OWNED_APPLICATION_POINTER pid=%d record=%u phase=%s type=%u userdata=%lld source_pid=%lld cg_time=%llu cg_x=%.3f cg_y=%.3f event_ptr=%p window=%ld local_x=%.3f local_y=%.3f mono_ns=%llu\n",
        getpid(),++gCjguiOwnedApplicationPointerCount,phase,type,(long long)data,
        (long long)CGEventGetIntegerValueField(cg,kCGEventSourceUnixProcessID),(unsigned long long)CGEventGetTimestamp(cg),
        point.x,point.y,(__bridge void *)event,(long)event.windowNumber,local.x,local.y,
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns());
}
static BOOL CjguiIsObservedTestKey(CGEventRef event) {
    if (!event) return NO;
    const char *filter=getenv("CJGUI_EARLY_KEY_FILTER");
    if (filter && *filter) {
        uint64_t key=(uint64_t)CGEventGetIntegerValueField(event,kCGKeyboardEventKeycode);
        BOOL matched=NO;
        for (const char *p=filter;*p;) {
            char *end=NULL;
            unsigned long wanted=strtoul(p,&end,10);
            if (end==p || wanted>255 || (*end && *end!=',')) return NO;
            matched |= key==wanted;
            if (!*end) break;
            p=end+1;
            if (!*p) return NO;
        }
        return matched;
    }
    int64_t userData = event ? CGEventGetIntegerValueField(event, kCGEventSourceUserData) : 0;
    return userData >= 1 && userData <= (getenv("CJGUI_OWNED_POINTER_TRACE") ? 16 : 6) &&
        CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode) == 0;
}
static void CjguiTraceApplicationTestKey(CGEventRef event, const char *phase, NSEvent *nativeEvent) {
    uint32_t *count = nativeEvent ? &gCjguiApplicationKeyTraceCount : &gCjguiQuartzKeyTraceCount;
    if (*count >= 512 || !CjguiIsObservedTestKey(event)) return;
    ++*count;
    UniChar units[16] = {0}; UniCharCount length = 0;
    CGEventKeyboardGetUnicodeString(event, 16, &length, units);
    char characters[65] = {0};
    for (NSUInteger i = 0; i < MIN((NSUInteger)length, (NSUInteger)16); ++i)
        snprintf(characters + i * 4, 5, "%04x", (unsigned)units[i]);
    fprintf(stderr, "CJGUI_APPLICATION_KEY pid=%d record=%u phase=%s mono_ns=%llu type=%u userdata=%lld "
        "source_pid=%lld target_pid=%lld cg_time=%llu chars16_len=%lu chars16=%s flags=%llu repeat=%lld "
        "event_ptr=%p window=%ld key_window=%ld first_class=%s\n",
        getpid(), *count, phase, (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
        (unsigned)CGEventGetType(event), (long long)CGEventGetIntegerValueField(event, kCGEventSourceUserData),
        (long long)CGEventGetIntegerValueField(event, kCGEventSourceUnixProcessID),
        (long long)CGEventGetIntegerValueField(event, kCGEventTargetUnixProcessID),
        (unsigned long long)CGEventGetTimestamp(event), (unsigned long)length, characters,
        (unsigned long long)CGEventGetFlags(event),
        (long long)CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat),
        (__bridge void *)nativeEvent, (long)nativeEvent.windowNumber, (long)NSApp.keyWindow.windowNumber,
        NSStringFromClass([NSApp.keyWindow.firstResponder class]).UTF8String ?: "nil");
}
static CGEventRef CjguiObserveProcessKey(CGEventTapProxy proxy, CGEventType type,
    CGEventRef event, void *context) {
    (void)proxy; (void)context;
    if (type == kCGEventKeyDown || type == kCGEventKeyUp)
        CjguiTraceApplicationTestKey(event, "process_listen", nil);
    CjguiTraceApplicationPointer(event,"process_listen",nil);
    return event;
}

extern int InitCJRuntime(const void *parameter);
typedef void (*CjguiRuntimeStart)(void *entry);

// Runtime parameter block, declared EXACTLY as the official open-source runtime
// publishes it (https://github.com/Cangjie-Pub/cangjie_runtime,
// runtime/src/Cangjie.h, struct RuntimeParam; the toolchain does not ship the
// header). InitCJRuntime's embedded defaults differ from the standard Cangjie
// entry: heapSize=0 selects 64 MiB, and logLevel=0 is VERBOSE. Keep the normal
// toolchain entry's finite 256 MiB heap and ERROR logging explicitly, alongside
// the larger stack required by the GUI layout solver.
struct CjguiHeapParam {
    size_t regionSize;
    size_t heapSize;
    double exemptionThreshold;
    double heapUtilization;
    double heapGrowth;
    double allocationRate;
    size_t allocationWaitTime;
};
struct CjguiGCParam {
    size_t gcThreshold;
    double garbageThreshold;
    uint64_t gcInterval;
    uint64_t backupGCInterval;
    int32_t gcThreads;
};
struct CjguiLogParam {
    int logLevel;
};
struct CjguiConcurrencyParam {
    size_t thStackSize;
    size_t coStackSize;
    uint32_t processorNum;
};
struct CjguiRuntimeParam {
    struct CjguiHeapParam heapParam;
    struct CjguiGCParam gcParam;
    struct CjguiLogParam logParam;
    struct CjguiConcurrencyParam coParam;
};

static pthread_mutex_t gCjguiRuntimeLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gCjguiRuntimeCondition = PTHREAD_COND_INITIALIZER;
static bool gCjguiRuntimeInitialized = false;
static bool gCjguiRuntimeReady = false;
static bool gCjguiCompilerEntryReady = false;
static void *gCjguiCompilerEntry = NULL;
static CjguiRuntimeStart gCjguiRuntimeStart = NULL;

static CjguiRuntimeStart CjguiResolveRuntimeStart(void) {
    CjguiRuntimeStart start = (CjguiRuntimeStart)dlsym(RTLD_NEXT, "CJ_MRT_CjRuntimeStart");
    if (!start) {
        fprintf(stderr, "cjgui macOS application host: cannot resolve Cangjie runtime start\n");
        abort();
    }
    return start;
}

static void *CjguiRuntimeWorker(void *unused) {
    (void)unused;
    // The layout engine recurses per container level (measured: a 7-level visual body
    // scene overflows the class-default cjthread stack before the scene is
    // ever accepted); 16 MiB is inside the runtime's documented [64KB, 1GB]
    // range and is only virtually reserved per cjthread.
    struct CjguiRuntimeParam runtimeParameter;
    memset(&runtimeParameter, 0, sizeof(runtimeParameter));
    runtimeParameter.heapParam.heapSize = 256ULL * 1024; /* KB, same as the standard 1.1.3 entry */
    runtimeParameter.logParam.logLevel = 5; /* RTLOG_ERROR; zero is not the default log level */
    runtimeParameter.coParam.coStackSize = 16ULL * 1024 * 1024 / 1024; /* KB */
    int initializationResult = InitCJRuntime(&runtimeParameter);

    pthread_mutex_lock(&gCjguiRuntimeLock);
    gCjguiRuntimeReady = initializationResult == 0;
    gCjguiRuntimeInitialized = true;
    pthread_cond_broadcast(&gCjguiRuntimeCondition);
    while (gCjguiRuntimeReady && !gCjguiCompilerEntryReady) {
        pthread_cond_wait(&gCjguiRuntimeCondition, &gCjguiRuntimeLock);
    }
    void *entry = gCjguiCompilerEntry;
    CjguiRuntimeStart start = gCjguiRuntimeStart;
    pthread_mutex_unlock(&gCjguiRuntimeLock);

    if (gCjguiRuntimeReady && entry && start) {
        start(entry);
    }
    const char *trace = getenv("CJGUI_OWNER_PHASE_TRACE");
    if (trace && strcmp(trace, "1") == 0) {
        uint64_t tid = 0;
        pthread_threadid_np(NULL, &tid);
        fprintf(stderr, "CJGUI_APPLICATION_RUNTIME_START_RETURN tid=%llu mono_ns=%llu managed_completion=unknown\n",
            (unsigned long long)tid, (unsigned long long)cjgui_internal_renderer_owner_clock_ns());
        fflush(stderr);
    }
    // Runtime start schedules managed work and may return before application
    // `main` completes. The framework host therefore requests AppKit stop
    // only after its actual close/failure cleanup path finishes.
    return NULL;
}

void CJ_MRT_CjRuntimeInit(void) {
    if (![NSThread isMainThread]) {
        fprintf(stderr, "cjgui macOS application host: runtime init was not on main thread\n");
        abort();
    }

    gCjguiRuntimeStart = CjguiResolveRuntimeStart();
    // 2026-09-26: the runtime worker MUST carry an explicit large stack. With
    // default attributes macOS gives a pthread only 512 KiB, and the Cangjie
    // `main` runs ON THIS THREAD: the layout solver recurses a few containers
    // deep (a visual body scene nests ~7 layout levels) and dies with
    // StackOverflowError before the scene is ever accepted -- measured with a
    // bounded visit log: 24 legal node visits, then overflow, on a 141-byte
    // document. 64 MiB is lazily committed by macOS, so reserving it is free.
    pthread_attr_t workerAttr;
    pthread_attr_init(&workerAttr);
    pthread_attr_setstacksize(&workerAttr, 64ULL * 1024 * 1024);
    pthread_t worker;
    if (pthread_create(&worker, &workerAttr, CjguiRuntimeWorker, NULL) != 0) {
        fprintf(stderr, "cjgui macOS application host: cannot create Cangjie runtime worker\n");
        abort();
    }
    pthread_attr_destroy(&workerAttr);
    pthread_detach(worker);

    pthread_mutex_lock(&gCjguiRuntimeLock);
    while (!gCjguiRuntimeInitialized) {
        pthread_cond_wait(&gCjguiRuntimeCondition, &gCjguiRuntimeLock);
    }
    bool ready = gCjguiRuntimeReady;
    pthread_mutex_unlock(&gCjguiRuntimeLock);
    if (!ready) {
        fprintf(stderr, "cjgui macOS application host: cannot initialize Cangjie runtime worker\n");
        abort();
    }
}

int CJ_MRT_CjRuntimeStart(void *entry) {
    if (![NSThread isMainThread]) {
        fprintf(stderr, "cjgui macOS application host: runtime start was not on main thread\n");
        abort();
    }

    cjgui_internal_renderer_enable_main_thread_dispatch();
    cjgui_macos_enable_accent_sampling();
    cjgui_internal_renderer_prepare_document_open_requests();
    pthread_mutex_lock(&gCjguiRuntimeLock);
    gCjguiCompilerEntry = entry;
    gCjguiCompilerEntryReady = true;
    pthread_cond_signal(&gCjguiRuntimeCondition);
    pthread_mutex_unlock(&gCjguiRuntimeLock);

    NSApplication *application = [NSApplication sharedApplication];
    [application setActivationPolicy:NSApplicationActivationPolicyRegular];
    id keyObserver = nil;
    CFMachPortRef processKeyTap = NULL;
    CFRunLoopSourceRef processKeySource = NULL;
    if (getenv("CJGUI_EARLY_KEY_TRACE") || getenv("CJGUI_OWNED_POINTER_TRACE")) {
        NSEventMask pointerMask=getenv("CJGUI_OWNED_POINTER_TRACE") ? (NSEventMaskLeftMouseDown | NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp) : 0;
        keyObserver = [NSEvent addLocalMonitorForEventsMatchingMask:(NSEventMaskKeyDown | NSEventMaskKeyUp | pointerMask)
            handler:^NSEvent *(NSEvent *event) {
                if (event.type==NSEventTypeKeyDown || event.type==NSEventTypeKeyUp) CjguiTraceApplicationTestKey(event.CGEvent, "app_local", event);
                CjguiTraceApplicationPointer(event.CGEvent,"app_local",event);
                return event;
            }];
        CGEventMask keys = CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp);
        if (pointerMask) keys |= CGEventMaskBit(kCGEventLeftMouseDown) | CGEventMaskBit(kCGEventLeftMouseDragged) | CGEventMaskBit(kCGEventLeftMouseUp);
        processKeyTap = CGEventTapCreateForPid(getpid(), kCGHeadInsertEventTap,
            kCGEventTapOptionListenOnly, keys, CjguiObserveProcessKey, NULL);
        if (processKeyTap) {
            processKeySource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, processKeyTap, 0);
            if (processKeySource) CFRunLoopAddSource(CFRunLoopGetMain(), processKeySource, kCFRunLoopCommonModes);
        }
        fprintf(stderr, "CJGUI_APPLICATION_KEY_OBSERVER pid=%d local=%d process_tap=%d source=%d "
            "listen_preflight=%d max_each=512 own_process_only=true modifies_event=false\n",
            getpid(), keyObserver != nil, processKeyTap != NULL, processKeySource != NULL,
            CGPreflightListenEventAccess());
    }
    if (getenv("CJGUI_OWNED_POINTER_TRACE")) fprintf(stderr,"CJGUI_OWNED_POINTER_OBSERVER pid=%d local=%d process_tap=%d source=%d listen_preflight=%d application_limit=24 renderer_limit=40 total_limit=64\n",getpid(),keyObserver!=nil,processKeyTap!=NULL,processKeySource!=NULL,CGPreflightListenEventAccess());
    [application run];
    if (getenv("CJGUI_OWNED_POINTER_TRACE")) fprintf(stderr,"CJGUI_OWNED_POINTER_OBSERVER_END pid=%d application_records=%u application_limit=24 exhausted=%d\n",getpid(),gCjguiOwnedApplicationPointerCount,gCjguiOwnedApplicationPointerCount>=24);
    if (keyObserver) [NSEvent removeMonitor:keyObserver];
    if (processKeySource) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), processKeySource, kCFRunLoopCommonModes);
        CFRelease(processKeySource);
    }
    if (processKeyTap) { CFMachPortInvalidate(processKeyTap); CFRelease(processKeyTap); }
    const char *trace = getenv("CJGUI_OWNER_PHASE_TRACE");
    if (trace && strcmp(trace, "1") == 0) {
        uint64_t tid = 0;
        pthread_threadid_np(NULL, &tid);
        fprintf(stderr, "CJGUI_APPLICATION_LAUNCHER_RETURN tid=%llu mono_ns=%llu\n",
            (unsigned long long)tid, (unsigned long long)cjgui_internal_renderer_owner_clock_ns());
        fflush(stderr);
    }
    return EXIT_SUCCESS;
}
