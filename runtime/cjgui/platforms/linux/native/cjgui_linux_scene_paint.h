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
    int valid;
    uint64_t version;
    uint32_t mode;
    uint32_t colorScheme;
    double rgba[4];
} CjguiLinuxSceneBackground;

typedef struct {
    CjguiLinuxActiveTextProxy proxy;
    const CjguiLinuxCompositionPaint *composition;
    char *replacement;
} CjguiLinuxSceneTextPaint;

typedef struct {
    int valid;
    double x;
    double y;
    double height;
} CjguiLinuxPaintImeSpot;

typedef struct {
    CjguiLinuxWindow *window;
    CjguiLinuxGpu *gpu;
    CjguiLinuxText *text;
    CjguiLinuxImageDomain *image;
    const CjguiLinuxScene *scene;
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
    CjguiLinuxPaintImeSpot *imeSpot;
} CjguiLinuxScenePaintFrame;

// Build a candidate-only projection of the live editor. The caller transfers
// replacement on success or frees it on rejection. The live proxy stays valid
// throughout the draw and can still service input for the accepted scene.
__attribute__((visibility("hidden")))
int cjgui_linux_scene_prepare_text_paint(CjguiLinuxSceneTextPaint *paint,
    CjguiLinuxScene *scene, int snapshotLiveValue);

// Called synchronously after pumping image uploads. Only the owner publishes
// the scene and the resulting IME spot after a successful WSI result.
__attribute__((visibility("hidden")))
CjguiInternalRendererStatus cjgui_linux_scene_paint_frame(const CjguiLinuxScenePaintFrame *frame);

#endif
