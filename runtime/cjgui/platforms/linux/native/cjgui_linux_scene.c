#include "cjgui_linux_scene.h"
#include "cjgui_linux_util.h"

// 深拷贝一个槽位（含全部字符串）。共同层的直接路径只发**变化过的**节点，跳过的
// 索引必须由 native 从上一代已接受场景克隆，所以 configure 要能整槽复制。
void cjgui_linux_slot_copy(CjguiLinuxNodeSlot *dst, const CjguiLinuxNodeSlot *src) {
    if (!dst || !src) return;
    cjgui_linux_replace(&dst->label, src->label ? src->label : "");
    cjgui_linux_replace(&dst->value, src->value ? src->value : "");
    cjgui_linux_replace(&dst->imageResourcePath, src->imageResourcePath ? src->imageResourcePath : "");
    cjgui_linux_replace(&dst->imageResourceId, src->imageResourceId ? src->imageResourceId : "");
    cjgui_linux_replace(&dst->semanticId, src->semanticId ? src->semanticId : "");
    cjgui_linux_replace(&dst->bindingKey, src->bindingKey ? src->bindingKey : "");
    cjgui_linux_replace(&dst->rowKey, src->rowKey ? src->rowKey : "");
    cjgui_linux_replace(&dst->parentRowKey, src->parentRowKey ? src->parentRowKey : "");
    cjgui_linux_replace(&dst->semanticLabel, src->semanticLabel ? src->semanticLabel : "");
    cjgui_linux_replace(&dst->encodedRuns, src->encodedRuns ? src->encodedRuns : "");
    dst->node = src->node;
    dst->geometry = src->geometry;
    dst->geometryPresent = src->geometryPresent;
    dst->imageResourceVersion = src->imageResourceVersion;
}

void cjgui_linux_slot_clear(CjguiLinuxNodeSlot *slot) {
    if (!slot) return;
    cjgui_linux_strfree(&slot->label);
    cjgui_linux_strfree(&slot->value);
    cjgui_linux_strfree(&slot->imageResourcePath);
    cjgui_linux_strfree(&slot->imageResourceId);
    cjgui_linux_strfree(&slot->semanticId);
    cjgui_linux_strfree(&slot->bindingKey);
    cjgui_linux_strfree(&slot->rowKey);
    cjgui_linux_strfree(&slot->parentRowKey);
    cjgui_linux_strfree(&slot->semanticLabel);
    cjgui_linux_strfree(&slot->encodedRuns);
    memset(&slot->node, 0, sizeof(slot->node));
    memset(&slot->geometry, 0, sizeof(slot->geometry));
    slot->geometryPresent = 0;
    slot->imageResourceVersion = 0u;
}

void cjgui_linux_scene_reset(CjguiLinuxScene *scene) {
    if (!scene) return;
    for (uint32_t i = 0u; i < scene->capacity; i += 1u) {
        cjgui_linux_slot_clear(&scene->slots[i]);
    }
    free(scene->slots);
    scene->slots = NULL;
    scene->capacity = 0u;
    scene->nodeCount = 0u;
    scene->projectionVersion = 0u;
    scene->valid = 0;
}

int cjgui_linux_scene_reserve(CjguiLinuxScene *scene, uint32_t count) {
    if (count > CJGUI_LINUX_MAX_NODES) return 0;
    if (scene->capacity < count) {
        uint32_t next = scene->capacity ? scene->capacity : 16u;
        while (next < count) next *= 2u;
        CjguiLinuxNodeSlot *grown = (CjguiLinuxNodeSlot *)realloc(scene->slots, sizeof(CjguiLinuxNodeSlot) * next);
        if (!grown) return 0;
        memset(grown + scene->capacity, 0, sizeof(CjguiLinuxNodeSlot) * (next - scene->capacity));
        scene->slots = grown;
        scene->capacity = next;
    }
    return 1;
}

void cjgui_linux_scene_move(CjguiLinuxScene *destination, CjguiLinuxScene *source) {
    cjgui_linux_scene_reset(destination);
    *destination = *source;
    memset(source, 0, sizeof(*source));
}

const char *cjgui_linux_node_body(const CjguiLinuxNodeSlot *slot) {
    // A vector graphic carries its "cg1;..." geometry encoding in the value
    // field for transport only; painting it as text would show the payload.
    if (slot->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC) return "";
    if (slot->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON && slot->label && slot->label[0]) {
        return slot->label;
    }
    // Boolean inputs show their label beside the native checkbox; the value is
    // interaction state, not a caption.
    if (slot->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT &&
        slot->label && slot->label[0]) {
        return slot->label;
    }
    return slot->value ? slot->value : "";
}

CjguiInternalRendererStatus cjgui_linux_scene_configure(
    CjguiLinuxScene *candidate, const CjguiLinuxScene *accepted, int preparationActive,
    uint64_t projectionVersion, uint32_t nodeCount) {
    if (nodeCount == 0u || nodeCount > CJGUI_LINUX_MAX_NODES) {
        return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
    }
    // 共同层的私有准备顺序是 begin → prepare×N → advance → **configure** → promote：
    // 提交阶段会再用同一代重发一次 configure。此时进行中的准备已经写好这些槽位，
    // configure 必须只更新投影版本，**不能清空槽位、也不能清掉准备句柄**，
    // 否则 promote 会被判 SCENE_STALE（实测症状：窗口永远不出第一帧）。
    if (preparationActive && candidate->valid &&
        candidate->nodeCount == nodeCount) {
        candidate->projectionVersion = projectionVersion;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (!cjgui_linux_scene_reserve(candidate, nodeCount)) {
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    }
    // 直接路径的 COW 语义：共同层只为**变化过的**节点发 set_node，跳过的索引表示
    // "沿用上一代"。所以新事务必须从已接受场景克隆，而不是清空——清空会让这些索引
    // 变成空节点，实测症状是首帧正常（24 节点/1050 顶点）之后掉回只剩背景。
    uint32_t carried = (accepted->valid && accepted->nodeCount < nodeCount)
        ? accepted->nodeCount
        : (accepted->valid ? nodeCount : 0u);
    for (uint32_t i = 0u; i < candidate->capacity; i += 1u) {
        if (i < carried) {
            cjgui_linux_slot_copy(&candidate->slots[i], &accepted->slots[i]);
        } else {
            cjgui_linux_slot_clear(&candidate->slots[i]);
        }
    }
    candidate->valid = 1;
    candidate->projectionVersion = projectionVersion;
    candidate->nodeCount = nodeCount;
    return CJGUI_INTERNAL_RENDERER_OK;
}

void cjgui_linux_slot_store_strings(CjguiLinuxNodeSlot *slot, const char *label, const char *value,
                                           const char *semanticId, const char *bindingKey, const char *rowKey,
                                           const char *parentRowKey, const char *semanticLabel,
                                           const char *encodedRuns) {
    cjgui_linux_replace(&slot->label, label ? label : "");
    cjgui_linux_replace(&slot->value, value ? value : "");
    if (semanticId) cjgui_linux_replace(&slot->semanticId, semanticId);
    if (bindingKey) cjgui_linux_replace(&slot->bindingKey, bindingKey);
    if (rowKey) cjgui_linux_replace(&slot->rowKey, rowKey);
    if (parentRowKey) cjgui_linux_replace(&slot->parentRowKey, parentRowKey);
    if (semanticLabel) cjgui_linux_replace(&slot->semanticLabel, semanticLabel);
    if (encodedRuns) cjgui_linux_replace(&slot->encodedRuns, encodedRuns);
}
