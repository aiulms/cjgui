#ifndef CJGUI_LINUX_STYLED_RUNS_H
#define CJGUI_LINUX_STYLED_RUNS_H

#include "cjgui_linux_text.h"
#include "cjgui_linux_scene.h"

#define CJGUI_LINUX_RUN_PARSE_CAP 128u

typedef struct CjguiLinuxParsedRuns {
    CjguiLinuxTextStyleRun runs[CJGUI_LINUX_RUN_PARSE_CAP];
    uint32_t count;
    uint32_t selectionCount;
} CjguiLinuxParsedRuns;

typedef struct {
    uint32_t start, end;
    float red, green, blue, alpha;
} CjguiLinuxSelectionBackground;

__attribute__((visibility("hidden")))
int cjgui_linux_next_selection_background(const char **cursor, CjguiLinuxSelectionBackground *out);

__attribute__((visibility("hidden")))
int cjgui_linux_parse_runs(const char *encoded, const char *value, size_t textLength,
                                  CjguiLinuxParsedRuns *out);

#define CJGUI_LINUX_MAX_RUN_DECLARATIONS (CJGUI_LINUX_MAX_NODES * 2u)

typedef struct {
    struct {
        uint64_t nodeId;
        char *encoded;
    } runs[CJGUI_LINUX_MAX_RUN_DECLARATIONS];
    uint32_t count;
} CjguiLinuxRunDeclarations;

__attribute__((visibility("hidden")))
void cjgui_linux_clear_run_declarations(CjguiLinuxRunDeclarations *declarations);

__attribute__((visibility("hidden")))
void cjgui_linux_run_apply(const CjguiLinuxRunDeclarations *declarations, CjguiLinuxNodeSlot *slot);

__attribute__((visibility("hidden")))
void cjgui_linux_prune_run_declarations(CjguiLinuxRunDeclarations *declarations, const CjguiLinuxScene *accepted);

__attribute__((visibility("hidden")))
CjguiInternalRendererStatus cjgui_linux_set_run_declaration(
    CjguiLinuxRunDeclarations *declarations, CjguiLinuxScene *scene, uint64_t nodeId, const char *encoded);

#endif
