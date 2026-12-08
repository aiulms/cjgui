#ifndef CJGUI_LINUX_SCENE_PAINT_H
#define CJGUI_LINUX_SCENE_PAINT_H

#include "cjgui_linux_image.h"
#include "cjgui_linux_scene.h"
#include "cjgui_linux_text.h"
#include "cjgui_linux_text_proxy.h"
#include "cjgui_linux_vulkan.h"
#include "cjgui_linux_window.h"

// 剪贴板和组合提交共用的整值载荷。超限在修改代理前具名拒绝，绝不截断。
#define CJGUI_LINUX_FORM_TEXT_CAPACITY 65536u


// Live editor inputs shared with the synchronous paint path. The session owns
// caret and composition writes. Paint may reveal the caret in the live proxy.
typedef struct {
    int compositionActive;
    uint32_t compositionStart16;
    uint32_t compositionReplaceLength16;
    char compositionText[CJGUI_LINUX_WINDOW_EVENT_TEXT_CAPACITY];
    size_t compositionTextLength;
    uint32_t compositionCaret16;
} CjguiLinuxCompositionPaint;

typedef struct {
    int64_t caretNodeId;
    double caretX;
    double caretY;
    double caretWidth;
    double caretHeight;
} CjguiLinuxCaretPaint;

typedef struct {
    uint64_t textUploadCount;
    uint64_t textUploadBytes;
} CjguiLinuxPaintStats;

typedef struct {
    CjguiLinuxWindow *window;
    CjguiLinuxGpu *gpu;
    CjguiLinuxText *text;
    CjguiLinuxImageDomain *image;
    const CjguiLinuxScene *accepted;
    CjguiLinuxActiveTextProxy *proxy;
    const CjguiLinuxCompositionPaint *composition;
    const CjguiLinuxCaretPaint *caret;
    CjguiLinuxPaintStats *stats;
    const double *clear;
    double background[4];
    uint64_t frameIndex;
    uint64_t focusNodeId;
    uint32_t focusNodeKind;
    int windowKey;
    int candidateValid;
} CjguiLinuxScenePaintFrame;

// Called synchronously once the session has settled menu/scene acceptance and
// pumped image uploads. This call does not perform owner event dispatch.
__attribute__((visibility("hidden")))
CjguiInternalRendererStatus cjgui_linux_scene_paint_frame(const CjguiLinuxScenePaintFrame *frame);

#endif
