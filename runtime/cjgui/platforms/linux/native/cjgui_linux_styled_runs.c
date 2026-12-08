#include "cjgui_linux_styled_runs.h"
#include "cjgui_linux_util.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

// ---------------------------------------------------------------- 多样式文字
//
// The common layer already validated ranges, budget and UTF-8 boundaries.
// This parser is the platform's bounded transport onto the SAME declaration:
// Ordinary runs affect shaping and foreground. Explicit selection runs are
// validated here, then painted over that layout without entering its cache key.
static int lx_field_u32(const char *s, size_t n, uint32_t *out) {
    if (n == 0u) return 0;
    char *end = NULL;
    unsigned long v = strtoul(s, &end, 10);
    if (end != s + n || v > 0xFFFFFFFFul) return 0;
    *out = (uint32_t)v;
    return 1;
}

static int lx_field_f64(const char *s, size_t n, double *out) {
    if (n == 0u) return 0;
    char *end = NULL;
    double v = strtod(s, &end);
    if (end != s + n || !isfinite(v)) return 0;
    *out = v;
    return 1;
}

static int lx_field_color(const char *s, size_t n, float *out) {
    double v = 0.0;
    if (!lx_field_f64(s, n, &v) || v < 0.0 || v > 1.0) return 0;
    *out = (float)v;
    return 1;
}

typedef struct {
    const char *value[16];
    size_t length[16];
    unsigned count;
} LxRunFields;

static LxRunFields lx_next_run(const char **cursor) {
    LxRunFields fields = {0};
    const char *p = *cursor;
    const char *end = strchr(p, ';');
    if (!end) end = p + strlen(p);
    while (p < end && fields.count < 16u) {
        const char *separator = memchr(p, ':', (size_t)(end - p));
        if (!separator) separator = end;
        fields.value[fields.count] = p;
        fields.length[fields.count++] = (size_t)(separator - p);
        p = separator + 1;
    }
    if (p < end) fields.count = 0;
    *cursor = *end == ';' ? end + 1 : end;
    return fields;
}

static int lx_run_kind(const LxRunFields *fields) {
    unsigned count = fields->count;
    if (count == 14u) return 0;
    if ((count == 15u || count == 16u) && fields->length[count - 1u] == 1u) {
        char tag = fields->value[count - 1u][0];
        if (tag == '1' || tag == '2') return tag - '0';
    }
    return -1;
}

static int lx_selection_background(const LxRunFields *f, CjguiLinuxSelectionBackground *out) {
    return lx_field_u32(f->value[0], f->length[0], &out->start) &&
        lx_field_u32(f->value[1], f->length[1], &out->end) &&
        lx_field_color(f->value[10], f->length[10], &out->red) &&
        lx_field_color(f->value[11], f->length[11], &out->green) &&
        lx_field_color(f->value[12], f->length[12], &out->blue) &&
        lx_field_color(f->value[13], f->length[13], &out->alpha);
}

static int lx_valid_range(const char *value, size_t length, uint32_t start, uint32_t end) {
    const unsigned char *bytes = (const unsigned char *)value;
    return start < end && end <= length && (bytes[start] & 0xC0u) != 0x80u &&
        (end == length || (bytes[end] & 0xC0u) != 0x80u);
}

// The caller iterates an encoded body that already passed cjgui_linux_parse_runs.
int cjgui_linux_next_selection_background(const char **cursor, CjguiLinuxSelectionBackground *out) {
    while (**cursor) {
        LxRunFields fields = lx_next_run(cursor);
        if (lx_run_kind(&fields) == 1 && lx_selection_background(&fields, out) && out->alpha > 0.0f) return 1;
    }
    return 0;
}

int cjgui_linux_parse_runs(const char *encoded, const char *value, size_t textLength,
                           CjguiLinuxParsedRuns *out) {
    out->count = 0u;
    out->selectionCount = 0u;
    if (!encoded) return 1;
    const char *p = encoded;
    while (*p) {
        LxRunFields row = lx_next_run(&p);
        int kind = lx_run_kind(&row);
        if (kind == 2) continue; // Platform selection colors are version 2.
        if (kind == 1) {
            CjguiLinuxSelectionBackground selection;
            if (!lx_selection_background(&row, &selection) ||
                !lx_valid_range(value, textLength, selection.start, selection.end)) return 0;
            if (selection.alpha > 0.0f) out->selectionCount += 1u;
            continue;
        }
        if (kind != 0) return 0;
        const char *const *fields = row.value;
        const size_t *lengths = row.length;
        if (out->count >= CJGUI_LINUX_RUN_PARSE_CAP) return 0;

        CjguiLinuxTextStyleRun run;
        memset(&run, 0, sizeof(run));
        uint32_t weight = 0u, family = 0u, background = 0u;
        double size = 0.0;
        if (!lx_field_u32(fields[0], lengths[0], &run.start) ||
            !lx_field_u32(fields[1], lengths[1], &run.end) ||
            !lx_field_f64(fields[2], lengths[2], &size) ||
            !lx_field_u32(fields[3], lengths[3], &weight) ||
            !lx_field_u32(fields[4], lengths[4], &family) ||
            !lx_field_color(fields[5], lengths[5], &run.red) ||
            !lx_field_color(fields[6], lengths[6], &run.green) ||
            !lx_field_color(fields[7], lengths[7], &run.blue) ||
            !lx_field_color(fields[8], lengths[8], &run.alpha) ||
            !lx_field_u32(fields[9], lengths[9], &background) ||
            !lx_field_color(fields[10], lengths[10], &run.backgroundRed) ||
            !lx_field_color(fields[11], lengths[11], &run.backgroundGreen) ||
            !lx_field_color(fields[12], lengths[12], &run.backgroundBlue) ||
            !lx_field_color(fields[13], lengths[13], &run.backgroundAlpha)) {
            return 0;
        }
        if (!(size > 0.0) || size > 144.0 || weight > 1000u) return 0;
        if (!lx_valid_range(value, textLength, run.start, run.end)) return 0;
        run.fontSize = size;
        run.fontWeight = weight;
        run.fontFamily = family;
        run.hasBackground = (uint8_t)(background != 0u ? 1u : 0u);
        out->runs[out->count++] = run;
    }
    return 1;
}

// ---------------------------------------------------------------- 文字 run 声明

static const char *cjgui_linux_run_lookup(const CjguiLinuxRunDeclarations *declarations, uint64_t nodeId) {
    for (uint32_t i = 0u; i < declarations->count; i += 1u) {
        if (declarations->runs[i].nodeId == nodeId) return declarations->runs[i].encoded;
    }
    return NULL;
}

void cjgui_linux_run_apply(const CjguiLinuxRunDeclarations *declarations, CjguiLinuxNodeSlot *slot) {
    if (!declarations || !slot) return;
    const char *encoded = cjgui_linux_run_lookup(declarations, slot->node.nodeId);
    cjgui_linux_replace(&slot->encodedRuns, encoded ? encoded : "");
}

void cjgui_linux_clear_run_declarations(CjguiLinuxRunDeclarations *declarations) {
    for (uint32_t i = 0u; i < CJGUI_LINUX_MAX_RUN_DECLARATIONS; i += 1u) {
        cjgui_linux_strfree(&declarations->runs[i].encoded);
    }
    declarations->count = 0u;
}

// 场景提交后，声明表只保留仍在新已接受场景里的节点：被移除或换代的节点声明
// 不回收，长会话里 runCount 会随场景代数增长，最终把有效节点挤出容量。
void cjgui_linux_prune_run_declarations(CjguiLinuxRunDeclarations *declarations, const CjguiLinuxScene *accepted) {
    if (declarations == NULL || declarations->count == 0u) return;
    uint32_t kept = 0u;
    for (uint32_t i = 0u; i < declarations->count; i += 1u) {
        int present = 0;
        for (uint32_t n = 0u; n < accepted->nodeCount; n += 1u) {
            if (accepted->slots[n].node.nodeId == declarations->runs[i].nodeId) {
                present = 1;
                break;
            }
        }
        if (!present) {
            cjgui_linux_strfree(&declarations->runs[i].encoded);
            continue;
        }
        if (kept != i) declarations->runs[kept] = declarations->runs[i];
        kept += 1u;
    }
    for (uint32_t i = kept; i < declarations->count; i += 1u) {
        declarations->runs[i].nodeId = 0u;
        declarations->runs[i].encoded = NULL;
    }
    declarations->count = kept;
}

CjguiInternalRendererStatus cjgui_linux_set_run_declaration(
    CjguiLinuxRunDeclarations *declarations, CjguiLinuxScene *scene, uint64_t nodeId, const char *encoded) {
    // 声明按 nodeId 保存，**不要求该节点此刻已在候选/已接受场景里**：共同层在
    // configure 之后、节点入库之前安装 run 声明（S1 顺序）。声明在该节点入库时
    // 挂到槽位上；已入库的同 id 节点立即更新。
    uint32_t slotIndex = CJGUI_LINUX_MAX_RUN_DECLARATIONS;
    for (uint32_t i = 0u; i < declarations->count; i += 1u) {
        if (declarations->runs[i].nodeId == nodeId) { slotIndex = i; break; }
    }
    if (slotIndex == CJGUI_LINUX_MAX_RUN_DECLARATIONS) {
        if (declarations->count >= CJGUI_LINUX_MAX_RUN_DECLARATIONS) {
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        }
        slotIndex = declarations->count;
        declarations->runs[slotIndex].nodeId = nodeId;
        declarations->runs[slotIndex].encoded = NULL;
        declarations->count += 1u;
    }
    cjgui_linux_replace(&declarations->runs[slotIndex].encoded, encoded ? encoded : "");
    if (scene->valid) {
        for (uint32_t i = 0u; i < scene->nodeCount; i += 1u) {
            if (scene->slots[i].node.nodeId == nodeId) {
                cjgui_linux_replace(&scene->slots[i].encodedRuns, encoded ? encoded : "");
                break;
            }
        }
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}
