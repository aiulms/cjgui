#ifndef CJGUI_LINUX_SCENE_H
#define CJGUI_LINUX_SCENE_H

#include "cjgui_internal_renderer.h"

#define CJGUI_LINUX_MAX_NODES 1024u

typedef struct CjguiLinuxNodeSlot {
    CjguiInternalRendererComposableNode node;
    CjguiInternalRendererComposableGeometry geometry;
    int geometryPresent;
    char *label;
    char *value;
    char *imageResourcePath;
    char *imageResourceId;
    uint64_t imageResourceVersion;
    char *semanticId;
    char *bindingKey;
    char *rowKey;
    char *parentRowKey;
    char *semanticLabel;
    char *encodedRuns;
} CjguiLinuxNodeSlot;

typedef struct CjguiLinuxScene {
    int valid;
    uint64_t projectionVersion;
    uint32_t nodeCount;
    uint32_t capacity;
    CjguiLinuxNodeSlot *slots;
} CjguiLinuxScene;

__attribute__((visibility("hidden")))
void cjgui_linux_slot_copy(CjguiLinuxNodeSlot *dst, const CjguiLinuxNodeSlot *src);

__attribute__((visibility("hidden")))
void cjgui_linux_slot_clear(CjguiLinuxNodeSlot *slot);

__attribute__((visibility("hidden")))
int cjgui_linux_scene_reserve(CjguiLinuxScene *scene, uint32_t count);

__attribute__((visibility("hidden")))
void cjgui_linux_scene_reset(CjguiLinuxScene *scene);

__attribute__((visibility("hidden")))
void cjgui_linux_scene_move(CjguiLinuxScene *destination, CjguiLinuxScene *source);

__attribute__((visibility("hidden")))
const char *cjgui_linux_node_body(const CjguiLinuxNodeSlot *slot);

__attribute__((visibility("hidden")))
CjguiInternalRendererStatus cjgui_linux_scene_configure(
    CjguiLinuxScene *candidate, const CjguiLinuxScene *accepted, int preparationActive,
    uint64_t projectionVersion, uint32_t nodeCount);

__attribute__((visibility("hidden")))
void cjgui_linux_slot_store_strings(CjguiLinuxNodeSlot *slot, const char *label, const char *value,
                                           const char *semanticId, const char *bindingKey, const char *rowKey,
                                           const char *parentRowKey, const char *semanticLabel,
                                           const char *encodedRuns);

#endif
