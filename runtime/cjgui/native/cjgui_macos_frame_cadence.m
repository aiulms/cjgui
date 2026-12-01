#import "cjgui_macos_frame_cadence.h"
#import "cjgui_macos_owner_trace.h"

#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

enum { CjguiFrameCadenceCapacity = 65536 };
static CjguiFrameCadenceRecord *gCjguiFrameCadence;
static size_t gCjguiFrameCadenceCount, gCjguiFrameCadenceFlushed;
static uint64_t gCjguiFrameCadenceDropped;
static int gCjguiFrameCadenceFd = -1;
static pthread_mutex_t gCjguiFrameCadenceLock = PTHREAD_MUTEX_INITIALIZER;
static CjguiFrameCadenceRecord gCjguiFrameCadenceChoices[4]; // main-thread only

CJGUI_MACOS_NATIVE_PRIVATE void CjguiFlushFrameCadence(void) {
    if (gCjguiFrameCadenceFd < 0) return;
    pthread_mutex_lock(&gCjguiFrameCadenceLock);
    for (size_t i=gCjguiFrameCadenceFlushed; i<gCjguiFrameCadenceCount; ++i) {
        CjguiFrameCadenceRecord r=gCjguiFrameCadence[i];
        dprintf(gCjguiFrameCadenceFd,
            "CJGUI_CADENCE stage=%s time_ns=%llu observed_ns=%llu valid=%u seq=%zu session=%llu generation=%llu gesture=%llu scene=%llu frame=%llu transfer=%llu drawable_request=%llu drawable_layer=%llu drawable_thread=%llu drawable_size=%ux%u drawable_format=%u drawable_main=%u submit_drawable_available=%u submit_drawable_id=%llu callback_drawable_available=%u callback_drawable_id=%llu callback_layer_available=%u callback_drawable_layer=%llu presented_raw_available=%u presented_raw_seconds=%.17g choice_known=%u anchor=%lld focus=%lld revision=%lld requested=%lld accepted=%lld phase=%u auxiliary=%llu due_us=%llu snapshot_clock_us=%llu visibility_known=%u window=%llu view_window=%llu window_flags=%u occlusion=%llu screen=%u layer_opacity=%.6g layer_size=%.6gx%.6g present_flags=%u maximum_drawables=%u cb_terminal_known=%u cb_status=%u cb_error=%lld\n",
            r.stage,(unsigned long long)r.time,(unsigned long long)r.observed,r.valid,i,
            (unsigned long long)r.session,(unsigned long long)r.generation,
            (unsigned long long)r.gesture,(unsigned long long)r.scene,
            (unsigned long long)r.frame,(unsigned long long)r.transfer,
            (unsigned long long)r.drawableRequest,(unsigned long long)r.drawableLayer,
            (unsigned long long)r.drawableThread,r.drawableWidth,r.drawableHeight,
            r.drawableFormat,r.drawableMain,r.submittedDrawableAvailable,
            (unsigned long long)r.submittedDrawableID,r.callbackDrawableAvailable,
            (unsigned long long)r.callbackDrawableID,r.callbackLayerAvailable,
            (unsigned long long)r.callbackDrawableLayer,r.presentedRawAvailable,r.presentedTimeRaw,r.choiceKnown,
            (long long)r.anchor,(long long)r.focus,(long long)r.revision,
            (long long)r.requested,(long long)r.accepted,r.phase,(unsigned long long)r.auxiliary,
            (unsigned long long)r.dueMicros,(unsigned long long)r.clockMicros,
            r.visibilityKnown,(unsigned long long)r.windowNumber,
            (unsigned long long)r.viewWindowNumber,r.windowFlags,
            (unsigned long long)r.windowOcclusion,r.screenNumber,r.layerOpacity,r.layerWidth,r.layerHeight,
            r.presentFlags,r.maximumDrawables,r.commandBufferTerminalKnown,r.commandBufferStatus,
            (long long)r.commandBufferErrorCode);
    }
    gCjguiFrameCadenceFlushed=gCjguiFrameCadenceCount;
    dprintf(gCjguiFrameCadenceFd,"CJGUI_CADENCE_END count=%zu dropped=%llu capacity=%u\n",
        gCjguiFrameCadenceCount,(unsigned long long)gCjguiFrameCadenceDropped,CjguiFrameCadenceCapacity);
    pthread_mutex_unlock(&gCjguiFrameCadenceLock);
}
CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiFrameCadenceEnabled(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const char *path=getenv("CJGUI_FRAME_CADENCE_TRACE_PATH");
        if (!path || path[0]!='/') return;
        int fd=open(path,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW,0600);
        if(fd<0) return;
        gCjguiFrameCadence=calloc(CjguiFrameCadenceCapacity,sizeof(CjguiFrameCadenceRecord));
        if(!gCjguiFrameCadence) { close(fd); return; }
        gCjguiFrameCadenceFd=fd;
        atexit(CjguiFlushFrameCadence);
    });
    return gCjguiFrameCadenceFd>=0;
}

CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiFrameCadenceHostNanoseconds(CFTimeInterval seconds) {
    double ns=seconds*1e9;
    return isfinite(ns) && ns>0 && ns<(double)UINT64_MAX ? (uint64_t)llround(ns) : 0;
}
CJGUI_MACOS_NATIVE_PRIVATE void CjguiFrameCadenceStore(CjguiFrameCadenceRecord r,const char *stage,uint64_t actual,BOOL hostTime) {
    // Metal host times use mach_absolute_time, as do original input and owner
    // trace timestamps. The continuous diagnostic clock includes sleep time.
    r.stage=stage;r.observed=CjguiOwnerTraceNanoseconds();
    r.time=hostTime ? actual : r.observed;r.valid=r.time>0;
    pthread_mutex_lock(&gCjguiFrameCadenceLock);
    if(gCjguiFrameCadenceCount<CjguiFrameCadenceCapacity)
        gCjguiFrameCadence[gCjguiFrameCadenceCount++]=r;
    else gCjguiFrameCadenceDropped++;
    pthread_mutex_unlock(&gCjguiFrameCadenceLock);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiFrameCadenceApplyCurrentChoice(CjguiFrameCadenceRecord *record) {
    if (!record->session || record->session > 4) return;
    CjguiFrameCadenceRecord choice = gCjguiFrameCadenceChoices[record->session - 1];
    if (choice.generation != record->generation) return;
    record->anchor = choice.anchor;
    record->focus = choice.focus;
    record->revision = choice.revision;
    record->choiceKnown = choice.choiceKnown;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiFrameCadenceRememberChoice(CjguiFrameCadenceRecord record) {
    gCjguiFrameCadenceChoices[record.session - 1] = record;
    CjguiFrameCadenceStore(record, "choice", 0, NO);
}
