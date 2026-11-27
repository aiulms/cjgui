/* Windows platform answer for the common user-assistance/observed-input
 * bridge. The asset consumer links the common framework; these entry points
 * are deliberately narrow platform seams, not a second GUI abstraction. */
#include "cjgui_internal_renderer.h"

#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Common source observes this FFI; Windows exposes the client-area animation
 * system preference as the reduce-motion answer. */
int32_t cjgui_internal_renderer_observed_reduce_motion(uint64_t *out_seq,
                                                        int32_t *out_value) {
    BOOL animations = TRUE;
    if (!SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &animations, 0)) {
        animations = TRUE;
    }
    if (out_seq != NULL) *out_seq = (uint64_t)GetTickCount64();
    if (out_value != NULL) *out_value = animations ? 0 : 1;
    return 1;
}

/* The directory chooser is a platform-assisted service. This development
 * preview reports the capability as unavailable instead of a fake selection;
 * the common caller keeps its existing cancel/unavailable path. */
CjguiInternalRendererStatus cjgui_internal_renderer_choose_directory(
    uint64_t session, char *out_path, uint32_t capacity, uint8_t *out_chosen) {
    (void)session;
    if (out_chosen != NULL) *out_chosen = 0u;
    if (out_path != NULL && capacity > 0u) out_path[0] = '\0';
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

/* Copy a UTF-8 string to the Windows clipboard. The common API clears the
 * clipboard first, never reads it, and retains no Cangjie pointer. */
CjguiInternalRendererStatus cjgui_internal_renderer_copy_to_pasteboard(const char *text) {
    if (text == NULL) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    int wide_len = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, NULL, 0);
    if (wide_len <= 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, (SIZE_T)wide_len * sizeof(WCHAR));
    if (memory == NULL) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    WCHAR *wide = (WCHAR *)GlobalLock(memory);
    if (wide == NULL) {
        GlobalFree(memory);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, wide, wide_len) <= 0) {
        GlobalUnlock(memory);
        GlobalFree(memory);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    GlobalUnlock(memory);
    if (!OpenClipboard(NULL)) {
        GlobalFree(memory);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (!EmptyClipboard() || SetClipboardData(CF_UNICODETEXT, memory) == NULL) {
        CloseClipboard();
        GlobalFree(memory);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CloseClipboard();
    return CJGUI_INTERNAL_RENDERER_OK;
}

#ifdef __cplusplus
}
#endif
