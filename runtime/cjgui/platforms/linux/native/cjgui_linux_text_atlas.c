// Per-text glyph cache, shelf allocator, FreeType raster copy, and dirty atlas
// region. Font/face ownership and size metrics remain in cjgui_linux_text.c.

#include "cjgui_linux_text_atlas.h"

#include <string.h>

static uint32_t lt_atlas_glyph_hash(uint32_t face, uint32_t gid, int32_t size26_6) {
    uint32_t h = 2166136261u;
    h = (h ^ face) * 16777619u;
    h = (h ^ gid) * 16777619u;
    h = (h ^ (uint32_t)size26_6) * 16777619u;
    return h;
}

static CjguiLinuxTextAtlasEntry *lt_atlas_cache_lookup(CjguiLinuxTextAtlas *atlas,
                                                       uint32_t face, uint32_t gid,
                                                       int32_t size26_6, int insert) {
    uint32_t h = lt_atlas_glyph_hash(face, gid, size26_6) &
                 (uint32_t)(CJGUI_LINUX_TEXT_ATLAS_HASH_CAP - 1);
    for (uint32_t probe = 0; probe < (uint32_t)CJGUI_LINUX_TEXT_ATLAS_HASH_CAP; probe++) {
        CjguiLinuxTextAtlasEntry *e = &atlas->hash[
            (h + probe) & (uint32_t)(CJGUI_LINUX_TEXT_ATLAS_HASH_CAP - 1)];
        if (!e->used) {
            if (!insert) return NULL;
            e->used = 1;
            e->face = face;
            e->gid = gid;
            e->size26_6 = size26_6;
            e->slot = CJGUI_LINUX_TEXT_ATLAS_SLOT_UNSET;
            return e;
        }
        if (e->face == face && e->gid == gid && e->size26_6 == size26_6) return e;
    }
    return NULL;
}

static const CjguiLinuxTextAtlasEntry *lt_atlas_cache_find(
    const CjguiLinuxTextAtlas *atlas, uint32_t face, uint32_t gid, int32_t size26_6) {
    uint32_t h = lt_atlas_glyph_hash(face, gid, size26_6) &
                 (uint32_t)(CJGUI_LINUX_TEXT_ATLAS_HASH_CAP - 1);
    for (uint32_t probe = 0; probe < (uint32_t)CJGUI_LINUX_TEXT_ATLAS_HASH_CAP; probe++) {
        const CjguiLinuxTextAtlasEntry *e = &atlas->hash[
            (h + probe) & (uint32_t)(CJGUI_LINUX_TEXT_ATLAS_HASH_CAP - 1)];
        if (!e->used) return NULL;
        if (e->face == face && e->gid == gid && e->size26_6 == size26_6) return e;
    }
    return NULL;
}

static int lt_atlas_is_dirty_empty(const CjguiLinuxTextAtlas *atlas) {
    return atlas->dirty_x1 <= atlas->dirty_x0 || atlas->dirty_y1 <= atlas->dirty_y0;
}

static void lt_atlas_dirty_add(CjguiLinuxTextAtlas *atlas, int x, int y, int w, int h) {
    if (w <= 0 || h <= 0) return;
    if (lt_atlas_is_dirty_empty(atlas)) {
        atlas->dirty_x0 = x;
        atlas->dirty_y0 = y;
        atlas->dirty_x1 = x + w;
        atlas->dirty_y1 = y + h;
        return;
    }
    if (x < atlas->dirty_x0) atlas->dirty_x0 = x;
    if (y < atlas->dirty_y0) atlas->dirty_y0 = y;
    if (x + w > atlas->dirty_x1) atlas->dirty_x1 = x + w;
    if (y + h > atlas->dirty_y1) atlas->dirty_y1 = y + h;
}

static int lt_atlas_alloc(CjguiLinuxTextAtlas *atlas, int w, int h, int *out_x, int *out_y) {
    if (w <= 0 || h <= 0) return 0;
    if (CJGUI_LINUX_TEXT_ATLAS_ORIGIN + w + CJGUI_LINUX_TEXT_ATLAS_FONT_PAD >
        CJGUI_LINUX_TEXT_ATLAS_SIDE) return 0;
    if (CJGUI_LINUX_TEXT_ATLAS_ORIGIN + h > CJGUI_LINUX_TEXT_ATLAS_SIDE) return 0;
    if (atlas->shelf_x + w + CJGUI_LINUX_TEXT_ATLAS_FONT_PAD > CJGUI_LINUX_TEXT_ATLAS_SIDE) {
        atlas->shelf_y += atlas->shelf_h + CJGUI_LINUX_TEXT_ATLAS_FONT_PAD;
        atlas->shelf_x = CJGUI_LINUX_TEXT_ATLAS_ORIGIN;
        atlas->shelf_h = 0;
    }
    if (atlas->shelf_y + h > CJGUI_LINUX_TEXT_ATLAS_SIDE) return 0;
    *out_x = atlas->shelf_x;
    *out_y = atlas->shelf_y;
    atlas->shelf_x += w + CJGUI_LINUX_TEXT_ATLAS_FONT_PAD;
    if (h > atlas->shelf_h) atlas->shelf_h = h;
    return 1;
}

static int lt_atlas_rasterize(CjguiLinuxTextAtlas *atlas, FT_Face face, uint32_t gid,
                              CjguiLinuxTextAtlasSlot *out) {
    if (FT_Load_Glyph(face, gid, FT_LOAD_DEFAULT | FT_LOAD_TARGET_NORMAL) != 0) return -1;
    FT_GlyphSlot g = face->glyph;
    if (!g) return -1;
    if (g->format != FT_GLYPH_FORMAT_BITMAP) {
        if (FT_Render_Glyph(g, FT_RENDER_MODE_NORMAL) != 0) return -1;
    }

    int w = (int)g->bitmap.width;
    int h = (int)g->bitmap.rows;
    out->bx = (int16_t)g->bitmap_left;
    out->by = (int16_t)g->bitmap_top;
    if (w <= 0 || h <= 0) {
        out->x = 0;
        out->y = 0;
        out->w = 0;
        out->h = 0;
        return 1;
    }
    if (atlas->slot_count >= (uint32_t)CJGUI_LINUX_TEXT_ATLAS_GLYPH_CAP) return 0;

    int x = 0, y = 0;
    if (!lt_atlas_alloc(atlas, w, h, &x, &y)) return 0;

    for (int row = 0; row < h; row++) {
        const uint8_t *src = (const uint8_t *)g->bitmap.buffer + (ptrdiff_t)row * g->bitmap.pitch;
        uint8_t *dst = atlas->pixels + ((size_t)(y + row) * CJGUI_LINUX_TEXT_ATLAS_SIDE +
                                        (size_t)x) * 4u;
        for (int col = 0; col < w; col++) {
            uint8_t a = src[col];
            dst[0] = a;
            dst[1] = a;
            dst[2] = a;
            dst[3] = a;
            dst += 4;
        }
    }
    out->x = (int16_t)x;
    out->y = (int16_t)y;
    out->w = (int16_t)w;
    out->h = (int16_t)h;
    lt_atlas_dirty_add(atlas, x, y, w, h);
    return 1;
}

void cjgui_linux_text_atlas_state_init(CjguiLinuxTextAtlas *atlas) {
    atlas->shelf_x = CJGUI_LINUX_TEXT_ATLAS_ORIGIN;
    atlas->shelf_y = CJGUI_LINUX_TEXT_ATLAS_ORIGIN;
    atlas->shelf_h = 0;
    for (int y = 0; y < CJGUI_LINUX_TEXT_ATLAS_ORIGIN; y++) {
        for (int x = 0; x < CJGUI_LINUX_TEXT_ATLAS_ORIGIN; x++) {
            uint8_t *p = atlas->pixels + ((size_t)y * CJGUI_LINUX_TEXT_ATLAS_SIDE +
                                          (size_t)x) * 4u;
            p[0] = 255;
            p[1] = 255;
            p[2] = 255;
            p[3] = 255;
        }
    }
    lt_atlas_dirty_add(atlas, 0, 0, CJGUI_LINUX_TEXT_ATLAS_ORIGIN,
                       CJGUI_LINUX_TEXT_ATLAS_ORIGIN);
}

int cjgui_linux_text_atlas_state_get_slot(CjguiLinuxTextAtlas *atlas, uint32_t face_id,
                                    uint32_t glyph_id, int32_t size26_6, FT_Face face,
                                    CjguiLinuxTextAtlasPrepareFace prepare_face, void *context,
                                    CjguiLinuxTextAtlasSlot *out_slot, int *out_cache_hit,
                                    int *out_rasterized) {
    if (out_cache_hit) *out_cache_hit = 0;
    if (out_rasterized) *out_rasterized = 0;
    CjguiLinuxTextAtlasEntry *e = lt_atlas_cache_lookup(atlas, face_id, glyph_id, size26_6, 1);
    if (!e) return 0;
    if (e->slot != CJGUI_LINUX_TEXT_ATLAS_SLOT_UNSET) {
        if (out_cache_hit) *out_cache_hit = 1;
        if (e->slot < 0) return -1;
        *out_slot = atlas->slots[e->slot];
        return 1;
    }

    if (prepare_face) prepare_face(context, face_id, size26_6);
    CjguiLinuxTextAtlasSlot slot;
    memset(&slot, 0, sizeof(slot));
    if (out_rasterized) *out_rasterized = 1;
    int rc = lt_atlas_rasterize(atlas, face, glyph_id, &slot);
    if (rc <= 0) {
        e->slot = CJGUI_LINUX_TEXT_ATLAS_SLOT_FAILED;
        return rc;
    }
    e->slot = (int32_t)atlas->slot_count;
    atlas->slots[atlas->slot_count] = slot;
    atlas->slot_count++;
    *out_slot = slot;
    return 1;
}

int cjgui_linux_text_atlas_state_cached_slot(const CjguiLinuxTextAtlas *atlas, uint32_t face_id,
                                       uint32_t glyph_id, int32_t size26_6,
                                       CjguiLinuxTextAtlasSlot *out_slot) {
    const CjguiLinuxTextAtlasEntry *e = lt_atlas_cache_find(atlas, face_id, glyph_id, size26_6);
    if (!e || e->slot < 0) return 0;
    *out_slot = atlas->slots[e->slot];
    return 1;
}

const uint8_t *cjgui_linux_text_atlas_state_pixels(const CjguiLinuxTextAtlas *atlas) {
    return atlas ? atlas->pixels : NULL;
}

int cjgui_linux_text_atlas_state_take_dirty(CjguiLinuxTextAtlas *atlas, int *x, int *y,
                                      int *width, int *height) {
    if (!atlas || lt_atlas_is_dirty_empty(atlas)) return 0;
    if (x) *x = atlas->dirty_x0;
    if (y) *y = atlas->dirty_y0;
    if (width) *width = atlas->dirty_x1 - atlas->dirty_x0;
    if (height) *height = atlas->dirty_y1 - atlas->dirty_y0;
    atlas->dirty_x0 = 0;
    atlas->dirty_y0 = 0;
    atlas->dirty_x1 = 0;
    atlas->dirty_y1 = 0;
    return 1;
}

void cjgui_linux_text_atlas_state_stats(const CjguiLinuxTextAtlas *atlas, uint32_t *out_glyph_count,
                                  uint32_t *out_atlas_bytes) {
    uint32_t bytes = 0;
    for (uint32_t i = 0; i < atlas->slot_count; i++) {
        bytes += (uint32_t)atlas->slots[i].w * (uint32_t)atlas->slots[i].h * 4u;
    }
    if (out_glyph_count) *out_glyph_count = atlas->slot_count;
    if (out_atlas_bytes) *out_atlas_bytes = bytes;
}
