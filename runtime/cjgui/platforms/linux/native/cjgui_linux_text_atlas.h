#ifndef CJGUI_LINUX_TEXT_ATLAS_H
#define CJGUI_LINUX_TEXT_ATLAS_H

#include "cjgui_linux_text.h"

#include <ft2build.h>
#include FT_FREETYPE_H

#if defined(__GNUC__)
#define CJGUI_LINUX_TEXT_ATLAS_PRIVATE __attribute__((visibility("hidden")))
#else
#define CJGUI_LINUX_TEXT_ATLAS_PRIVATE
#endif

enum {
    CJGUI_LINUX_TEXT_ATLAS_GLYPH_CAP = 4096,
    CJGUI_LINUX_TEXT_ATLAS_HASH_CAP = 8192,
    CJGUI_LINUX_TEXT_ATLAS_SLOT_UNSET = -2,
    CJGUI_LINUX_TEXT_ATLAS_SLOT_FAILED = -1,
    CJGUI_LINUX_TEXT_ATLAS_FONT_PAD = 1
};

typedef struct CjguiLinuxTextAtlasEntry {
    uint32_t face;
    uint32_t gid;
    int32_t size26_6;
    int32_t slot;
    uint8_t used;
} CjguiLinuxTextAtlasEntry;

typedef struct CjguiLinuxTextAtlasSlot {
    int16_t x, y, w, h;
    int16_t bx, by;
} CjguiLinuxTextAtlasSlot;

/* The text instance embeds one atlas so text creation remains a single
 * allocation. Only the atlas module writes these owned arrays and cursors. */
typedef struct CjguiLinuxTextAtlas {
    CjguiLinuxTextAtlasEntry hash[CJGUI_LINUX_TEXT_ATLAS_HASH_CAP];
    CjguiLinuxTextAtlasSlot slots[CJGUI_LINUX_TEXT_ATLAS_GLYPH_CAP];
    uint32_t slot_count;
    uint8_t pixels[CJGUI_LINUX_TEXT_ATLAS_SIDE * CJGUI_LINUX_TEXT_ATLAS_SIDE * 4];
    int shelf_x, shelf_y, shelf_h;
    int dirty_x0, dirty_y0, dirty_x1, dirty_y1;
} CjguiLinuxTextAtlas;

/* Called synchronously during the current text-layout request on its owning
 * thread. It updates only the referenced face's size/metrics. It must not
 * re-enter text layout, retain context, or call back into the atlas. */
typedef void (*CjguiLinuxTextAtlasPrepareFace)(void *context, uint32_t face, int32_t size26_6);

CJGUI_LINUX_TEXT_ATLAS_PRIVATE void cjgui_linux_text_atlas_state_init(CjguiLinuxTextAtlas *atlas);
CJGUI_LINUX_TEXT_ATLAS_PRIVATE int cjgui_linux_text_atlas_state_get_slot(
    CjguiLinuxTextAtlas *atlas, uint32_t face_id, uint32_t glyph_id, int32_t size26_6,
    FT_Face face, CjguiLinuxTextAtlasPrepareFace prepare_face, void *context,
    CjguiLinuxTextAtlasSlot *out_slot, int *out_cache_hit, int *out_rasterized);
CJGUI_LINUX_TEXT_ATLAS_PRIVATE int cjgui_linux_text_atlas_state_cached_slot(
    const CjguiLinuxTextAtlas *atlas, uint32_t face_id, uint32_t glyph_id, int32_t size26_6,
    CjguiLinuxTextAtlasSlot *out_slot);
CJGUI_LINUX_TEXT_ATLAS_PRIVATE const uint8_t *cjgui_linux_text_atlas_state_pixels(
    const CjguiLinuxTextAtlas *atlas);
CJGUI_LINUX_TEXT_ATLAS_PRIVATE int cjgui_linux_text_atlas_state_take_dirty(
    CjguiLinuxTextAtlas *atlas, int *x, int *y, int *width, int *height);
CJGUI_LINUX_TEXT_ATLAS_PRIVATE void cjgui_linux_text_atlas_state_stats(
    const CjguiLinuxTextAtlas *atlas, uint32_t *out_glyph_count, uint32_t *out_atlas_bytes);

#undef CJGUI_LINUX_TEXT_ATLAS_PRIVATE

#endif
