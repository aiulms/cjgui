#pragma once

#import "cjgui_macos_native_private.h"
#import <Foundation/Foundation.h>

// Opt-in, bounded scalar timeline. No per-frame I/O, domain mutation, GPU wait,
// or retained drawable/session enters this observation. Host presentation time
// is distinct from callback arrival and command-buffer completion.
typedef struct {
    const char *stage;
    uint64_t time, observed, session, generation, gesture, scene, frame, transfer;
    uint64_t drawableRequest, drawableLayer, drawableThread;
    uint64_t submittedDrawableID, callbackDrawableID, callbackDrawableLayer;
    double presentedTimeRaw;
    uint8_t submittedDrawableAvailable, callbackDrawableAvailable, callbackLayerAvailable, presentedRawAvailable;
    uint32_t drawableWidth, drawableHeight, drawableFormat, drawableMain;
    int64_t anchor, focus, revision, requested, accepted;
    uint64_t auxiliary, dueMicros, clockMicros;
    uint32_t phase;
    uint8_t choiceKnown, valid;
    // Main-thread facts frozen at the event/submission, never queried from a
    // Metal callback. Known bits distinguish unavailable state from false.
    uint64_t windowNumber, viewWindowNumber, windowOcclusion;
    uint32_t visibilityKnown, windowFlags, screenNumber, presentFlags, maximumDrawables;
    double layerOpacity, layerWidth, layerHeight;
    uint32_t commandBufferTerminalKnown, commandBufferStatus;
    int64_t commandBufferErrorCode;
} CjguiFrameCadenceRecord;

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiFrameCadenceEnabled(void);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiFlushFrameCadence(void);
CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiFrameCadenceHostNanoseconds(CFTimeInterval seconds);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiFrameCadenceStore(CjguiFrameCadenceRecord record,
    const char *stage, uint64_t actual, BOOL hostTime);

// Choice capture and session sampling retain their original AppKit-main
// ordering. Worker callbacks consume copies of already sampled rows.
CJGUI_MACOS_NATIVE_PRIVATE void CjguiFrameCadenceApplyCurrentChoice(CjguiFrameCadenceRecord *record);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiFrameCadenceRememberChoice(CjguiFrameCadenceRecord record);
