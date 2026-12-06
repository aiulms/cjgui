/* cjgui_windows_renderer_plain_engine.c -- PROTOTYPE generated from cjgui_windows_renderer.c
   plain 整值编辑器引擎（插入/删除/选择/按键/代理对/重设）、剪贴板 UTF-8 读写 */
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <windowsx.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <dwrite.h>
#include <dxgi.h>
#include <imm.h>
#include <errno.h>
#include <float.h>
#include <limits.h>
#include <math.h>
#include <winreg.h>
#include <stdint.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cjgui_windows_renderer_internal.h"

static CjguiWindowsSceneNode *windows_plain_text_entry(CjguiWindowsRendererSession *s,
    uint32_t *outIndex) {
    if (outIndex) *outIndex = UINT32_MAX;
    if (!s || s->ownedTextSessionEnabled || !s->focusedNodeId) {
        cjgui_win_input_trace("plain_entry skip en=%u field=%llu",
            s ? s->ownedTextSessionEnabled : 0u,
            s ? (unsigned long long)s->focusedNodeId : 0ull);
        return NULL;
    }
    if (!cjgui_win_is_text_input_node(s->focusedNodeKind)) {
        cjgui_win_input_trace("plain_entry skip kind=%u field=%llu",
            (unsigned)s->focusedNodeKind, (unsigned long long)s->focusedNodeId);
        return NULL;
    }
    for (uint32_t i = 0; i < s->acceptedScene.count; ++i) {
        CjguiWindowsSceneNode *entry = &s->acceptedScene.nodes[i];
        if (!entry->hasNode || entry->node.nodeId != s->focusedNodeId ||
            entry->node.resourceId != s->focusedResourceId ||
            entry->node.nodeKind != s->focusedNodeKind) continue;
        if (entry->node.isReadOnly) {
            cjgui_win_input_trace("plain_entry skip readonly field=%llu",
                (unsigned long long)s->focusedNodeId);
            return NULL;
        }
        if (outIndex) *outIndex = i;
        return entry;
    }
    cjgui_win_input_trace("plain_entry skip scene field=%llu fres=%lld kind=%u",
        (unsigned long long)s->focusedNodeId, (long long)s->focusedResourceId,
        (unsigned)s->focusedNodeKind);
    return NULL;
}

static WCHAR *windows_plain_text_wide(const uint8_t *value, uint32_t *outUnits) {
    const char *text = value ? (const char *)value : "";
    if (outUnits) *outUnits = 0u;
    int units = MultiByteToWideChar(CP_UTF8, 0, text, -1, NULL, 0);
    if (units <= 0) return NULL;
    WCHAR *wide = (WCHAR *)malloc(sizeof(WCHAR) * (size_t)units);
    if (!wide) return NULL;
    if (MultiByteToWideChar(CP_UTF8, 0, text, -1, wide, units) != units) {
        free(wide);
        return NULL;
    }
    if (outUnits) *outUnits = (uint32_t)(units - 1);
    return wide;
}

static int windows_plain_text_commit(CjguiWindowsRendererSession *s, uint32_t index,
    CjguiWindowsSceneNode *entry, uint32_t caret, const WCHAR *wide, int wideUnits) {
    if (!s || !entry || !wide || wideUnits < 0) return 0;
    int utf8Bytes = WideCharToMultiByte(CP_UTF8, 0, wide, wideUnits, NULL, 0, NULL, NULL);
    if (utf8Bytes < 0 || !cjgui_win_event_room(s, 1u, (uint32_t)utf8Bytes)) return 0;
    uint8_t *next = (uint8_t *)malloc((size_t)utf8Bytes + 1u);
    if (!next) return 0;
    if (utf8Bytes > 0 && WideCharToMultiByte(CP_UTF8, 0, wide, wideUnits,
            (char *)next, utf8Bytes, NULL, NULL) != utf8Bytes) {
        free(next);
        return 0;
    }
    next[utf8Bytes] = 0;
    free(s->proxyValueUtf8);
    s->proxyValueUtf8 = next;
    s->selectionStart16 = s->selectionEnd16 = caret;
    s->plainCaret16 = s->plainAnchor16 = caret;
    s->plainCaretValid = 1u;
    int pushed = cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED, caret, caret,
        0.0, 0.0, 0u, (const char *)next);
    cjgui_win_input_trace("plain_commit node=%llu caret=%u bytes=%d pushed=%d",
        (unsigned long long)entry->node.nodeId, caret, utf8Bytes, pushed);
    return pushed;
}

int cjgui_win_plain_text_insert(CjguiWindowsRendererSession *s, const WCHAR *units,
    uint32_t count) {
    uint32_t index = UINT32_MAX;
    CjguiWindowsSceneNode *entry = windows_plain_text_entry(s, &index);
    if (!entry || !units || count == 0u ||
        count > CJGUI_WINDOWS_PLAIN_TEXT_INSERT_UNITS) {
        cjgui_win_input_trace("plain_insert skip entry=%d units=%u count=%u",
            entry ? 1 : 0, units ? 1u : 0u, count);
        return 0;
    }
    /* A surrogate pair arrives as two WM_CHAR messages. Hold the high half
       until its low half arrives, join them into one scalar, and commit an
       isolated high half as U+FFFD when some other character interrupts it.
       Without this the plain editor renders one non-BMP character as two
       replacement characters, unlike the owned text session. */
    if (count == 1u) {
        WCHAR unit = units[0];
        int pending = s->plainPendingHighSurrogate != 0u &&
            s->plainPendingHighSurrogateGeneration == s->sessionGeneration;
        if (unit >= 0xd800u && unit <= 0xdbffu) {
            if (pending) {
                WCHAR replacement = 0xfffdu;
                s->plainPendingHighSurrogate = 0u;
                (void)cjgui_win_plain_text_insert(s, &replacement, 1u);
            }
            s->plainPendingHighSurrogate = unit;
            s->plainPendingHighSurrogateGeneration = s->sessionGeneration;
            cjgui_win_input_trace("plain_hold_high unit=%u", (unsigned)unit);
            return 1;
        }
        if (unit >= 0xdc00u && unit <= 0xdfffu) {
            WCHAR joined[2];
            if (pending) {
                joined[0] = (WCHAR)s->plainPendingHighSurrogate;
                joined[1] = unit;
                s->plainPendingHighSurrogate = 0u;
                cjgui_win_input_trace("plain_join_surrogate high=%u low=%u",
                    (unsigned)joined[0], (unsigned)unit);
                return cjgui_win_plain_text_insert(s, joined, 2u);
            }
            joined[0] = 0xfffdu;
            cjgui_win_input_trace("plain_lone_low unit=%u", (unsigned)unit);
            return cjgui_win_plain_text_insert(s, joined, 1u);
        }
        if (pending) {
            WCHAR replacement = 0xfffdu;
            s->plainPendingHighSurrogate = 0u;
            cjgui_win_input_trace("plain_flush_high next=%u", (unsigned)unit);
            (void)cjgui_win_plain_text_insert(s, &replacement, 1u);
        }
    }
    /* Ctrl+A/C/X/V are routed by windows_plain_text_key, but the system still
       posts their WM_CHAR echoes (0x01/0x16/0x03/0x18). A tab is a character
       only for the editor that declares tabInsertsText, and a line break only
       enters a multiline body (the character hook normalizes it); every other
       control unit never enters the value. */
    if (count == 1u && units[0] < 0x20u) {
        int declared_tab = units[0] == L'\t' && cjgui_win_focus_tab_inserts(s);
        int multiline_break = units[0] == L'\n';
        if (!declared_tab && !multiline_break) {
            cjgui_win_input_trace("plain_insert skip_control unit=%u", (unsigned)units[0]);
            return 1;
        }
    }
    uint32_t length = 0u;
    WCHAR *wide = windows_plain_text_wide(s->proxyValueUtf8, &length);
    if (!wide && length) return 0;
    uint32_t caret = s->selectionStart16;
    uint32_t anchor = s->selectionEnd16;
    if (caret > length) caret = length;
    if (anchor > length) anchor = length;
    uint32_t start = caret < anchor ? caret : anchor;
    uint32_t end = caret < anchor ? anchor : caret;
    uint32_t nextUnits = length - (end - start) + count;
    WCHAR *next = (WCHAR *)malloc(sizeof(WCHAR) * (size_t)(nextUnits + 1u));
    if (!next) { free(wide); return 0; }
    if (start > 0u) memcpy(next, wide, sizeof(WCHAR) * (size_t)start);
    for (uint32_t i = 0; i < count; ++i) next[start + i] = units[i];
    if (length > end)
        memcpy(next + start + count, wide + end, sizeof(WCHAR) * (size_t)(length - end));
    int ok = windows_plain_text_commit(s, index, entry, start + count, next, (int)nextUnits);
    free(next);
    free(wide);
    return ok;
}

int cjgui_win_plain_text_insert_utf8(CjguiWindowsRendererSession *s,
    const char *text, uint32_t bytes) {
    if (!s || !text || !bytes) return 0;
    int units = MultiByteToWideChar(CP_UTF8, 0, text, (int)bytes, NULL, 0);
    if (units <= 0) return 0;
    WCHAR *wide = (WCHAR *)malloc(sizeof(WCHAR) * (size_t)units);
    if (!wide) return 0;
    int converted = MultiByteToWideChar(CP_UTF8, 0, text, (int)bytes, wide, units);
    int ok = converted == units ? cjgui_win_plain_text_insert(s, wide, (uint32_t)units) : 0;
    free(wide);
    return ok;
}

int cjgui_win_plain_text_delete(CjguiWindowsRendererSession *s, int forward) {
    uint32_t index = UINT32_MAX;
    CjguiWindowsSceneNode *entry = windows_plain_text_entry(s, &index);
    if (!entry) return 0;
    if (s->plainPendingHighSurrogate) {
        WCHAR replacement = 0xfffdu;
        s->plainPendingHighSurrogate = 0u;
        (void)cjgui_win_plain_text_insert(s, &replacement, 1u);
    }

    uint32_t length = 0u;
    WCHAR *wide = windows_plain_text_wide(s->proxyValueUtf8, &length);
    if (!wide && length) return 0;
    uint32_t caret = s->selectionStart16;
    uint32_t anchor = s->selectionEnd16;
    if (caret > length) caret = length;
    if (anchor > length) anchor = length;
    uint32_t start = caret < anchor ? caret : anchor;
    uint32_t end = caret < anchor ? anchor : caret;
    if (start == end) {
        if (forward) {
            if (end >= length) { free(wide); return 0; }
            end += 1u;
            if (end < length && wide[end - 1u] >= 0xd800u && wide[end - 1u] <= 0xdbffu &&
                wide[end] >= 0xdc00u && wide[end] <= 0xdfffu) end += 1u;
        } else {
            if (start == 0u) { free(wide); return 0; }
            start -= 1u;
            if (start > 0u && wide[start] >= 0xdc00u && wide[start] <= 0xdfffu &&
                wide[start - 1u] >= 0xd800u && wide[start - 1u] <= 0xdbffu) start -= 1u;
        }
    }
    uint32_t nextUnits = length - (end - start);
    WCHAR *next = (WCHAR *)malloc(sizeof(WCHAR) * (size_t)(nextUnits + 1u));
    if (!next) { free(wide); return 0; }
    if (start > 0u) memcpy(next, wide, sizeof(WCHAR) * (size_t)start);
    if (length > end) memcpy(next + start, wide + end, sizeof(WCHAR) * (size_t)(length - end));
    int ok = windows_plain_text_commit(s, index, entry, start, next, (int)nextUnits);
    free(next);
    free(wide);
    return ok;
}

static uint32_t windows_plain_text_clamp(const WCHAR *wide, uint32_t length, uint32_t pos) {
    if (pos > length) pos = length;
    if (wide && pos > 0u && pos < length && wide[pos] >= 0xdc00u && wide[pos] <= 0xdfffu &&
        wide[pos - 1u] >= 0xd800u && wide[pos - 1u] <= 0xdbffu) pos -= 1u;
    return pos;
}

/* 一个字符按 UTF-16 单位移动：代理对在左右两个方向都算一个字符，方向键因此
   不会从代理对前“右移一格”又退回原地，也不会把光标停在代理对中间。 */
static uint32_t windows_plain_text_step(const WCHAR *wide, uint32_t length, uint32_t pos, int forward) {
    if (pos > length) pos = length;
    if (!wide) return pos;
    if (forward) {
        if (pos >= length) return length;
        if (wide[pos] >= 0xd800u && wide[pos] <= 0xdbffu && pos + 1u < length &&
            wide[pos + 1u] >= 0xdc00u && wide[pos + 1u] <= 0xdfffu) return pos + 2u;
        return pos + 1u;
    }
    if (pos == 0u) return 0u;
    if (wide[pos - 1u] >= 0xdc00u && wide[pos - 1u] <= 0xdfffu && pos >= 2u &&
        wide[pos - 2u] >= 0xd800u && wide[pos - 2u] <= 0xdbffu) return pos - 2u;
    return pos - 1u;
}

/* 手写整值编辑器的选区：光标/锚点用 UTF-16 单位，selectionStart/End 是有序
   投影；kind 33 只报告位置，不改正文、不建立 owner 或绑定。 */
static int windows_plain_text_select(CjguiWindowsRendererSession *s, uint32_t index,
    CjguiWindowsSceneNode *entry, uint32_t caret, uint32_t anchor) {
    if (!s || !entry) return 0;
    if (s->plainPendingHighSurrogate) {
        WCHAR replacement = 0xfffdu;
        s->plainPendingHighSurrogate = 0u;
        (void)cjgui_win_plain_text_insert(s, &replacement, 1u);
    }

    s->plainCaret16 = caret;
    s->plainAnchor16 = anchor;
    s->plainCaretValid = 1u;
    s->selectionStart16 = caret < anchor ? caret : anchor;
    s->selectionEnd16 = caret < anchor ? anchor : caret;
    int pushed = cjgui_win_push_node_event(s, index, entry, s->acceptedScene.version,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED, caret, anchor,
        0.0, 0.0, 0u, NULL);
    cjgui_win_input_trace("plain_select caret=%u anchor=%u pushed=%d", caret, anchor, pushed);
    return pushed;
}

/* 只有整值编辑器消费的按键才返回 1；其余（Escape/Enter/Up/Down、窗口快捷键）
   仍交给窗口级 kind 34 路由。组合态中的按键属系统 IME，不在这里截获。 */
int cjgui_win_plain_text_key(CjguiWindowsRendererSession *s, WPARAM key,
    int64_t frozenModifiers) {
    if (!s || s->ownedTextSessionEnabled) return 0;
    if (s->compositionState != WINDOWS_COMPOSITION_IDLE || s->compositionActive) return 0;
    int ctrl = (frozenModifiers & 0x040000) != 0;
    int alt = (frozenModifiers & 0x080000) != 0;
    int winKey = (frozenModifiers & 0x100000) != 0;
    int shift = (frozenModifiers & 0x020000) != 0;
    if (alt || winKey) return 0;
    uint32_t index = UINT32_MAX;
    CjguiWindowsSceneNode *entry = windows_plain_text_entry(s, &index);
    if (!entry) return 0;
    uint32_t length = 0u;
    WCHAR *wide = windows_plain_text_wide(s->proxyValueUtf8, &length);
    if (!wide && length) return 0;
    uint32_t caret = s->plainCaretValid ? s->plainCaret16 : s->selectionStart16;
    uint32_t anchor = s->plainCaretValid ? s->plainAnchor16 : s->selectionEnd16;
    if (caret > length) caret = length;
    if (anchor > length) anchor = length;
    if (ctrl) {
        if (key == 'A') {
            int ok = windows_plain_text_select(s, index, entry, length, 0u);
            cjgui_win_input_trace("plain_key ctrl+a len=%u ok=%d", length, ok);
            free(wide);
            return ok;
        }
        if (key == 'C' || key == 'X' || key == 'V') {
            uint32_t start = caret < anchor ? caret : anchor;
            uint32_t end = caret < anchor ? anchor : caret;
            const char *body = s->proxyValueUtf8 ? (const char *)s->proxyValueUtf8 : "";
            uint64_t totalBytes = (uint64_t)strlen(body);
            uint64_t startByte = 0u, endByte = 0u;
            if (!cjgui_win_utf8_offset_for_utf16(body, start, &startByte) ||
                !cjgui_win_utf8_offset_for_utf16(body, end, &endByte) ||
                startByte > endByte || endByte > totalBytes) {
                cjgui_win_input_trace("plain_clip offset_fail key=%u sel=%u..%u", (unsigned)key, start, end);
                free(wide);
                return 0;
            }
            if (key == 'C' || key == 'X') {
                if (endByte <= startByte) { free(wide); return 0; }
                int copied = cjgui_win_clipboard_write_utf8(s->hwnd, body + startByte,
                    (uint32_t)(endByte - startByte));
                cjgui_win_input_trace("plain_clip key=%u copy=%d bytes=%llu", (unsigned)key, copied,
                    (unsigned long long)(endByte - startByte));
                if (!copied || key == 'C') { free(wide); return copied; }
                int cut = cjgui_win_plain_text_delete(s, 0);
                free(wide);
                return cut;
            }
            uint32_t pasteBytes = 0u;
            char *paste = cjgui_win_clipboard_read_utf8(s->hwnd, &pasteBytes);
            int pasted = 0;
            if (paste && pasteBytes > 0u)
                pasted = cjgui_win_plain_text_insert_utf8(s, paste, pasteBytes);
            free(paste);
            cjgui_win_input_trace("plain_clip key=V paste=%d bytes=%u sel=%u..%u", pasted,
                pasteBytes, start, end);
            free(wide);
            return pasted;
        }
        free(wide);
        return 0;
    }
    if (key == VK_LEFT || key == VK_RIGHT || key == VK_HOME || key == VK_END) {
        uint32_t next = caret;
        if (key == VK_LEFT) {
            next = windows_plain_text_step(wide, length, caret, 0);
        } else if (key == VK_RIGHT) {
            next = windows_plain_text_step(wide, length, caret, 1);
        } else if (key == VK_HOME) {
            next = 0u;
        } else {
            next = length;
        }
        next = windows_plain_text_clamp(wide, length, next);
        int ok = windows_plain_text_select(s, index, entry, next, shift ? anchor : next);
        free(wide);
        return ok;
    }
    if (key == VK_BACK || key == VK_DELETE) {
        s->selectionStart16 = caret < anchor ? caret : anchor;
        s->selectionEnd16 = caret < anchor ? anchor : caret;
        int ok = cjgui_win_plain_text_delete(s, key == VK_DELETE);
        free(wide);
        return ok;
    }
    free(wide);
    return 0;
}

/* Rebase one UTF-16 offset across a programmatic body replacement. Offsets
   before the changed window stay, offsets after it shift by the length delta,
   and offsets inside the replaced window clamp to its start. */
static uint32_t windows_plain_rebase_offset(uint32_t offset, uint32_t oldLength,
    uint32_t newLength, uint32_t prefix, uint32_t oldChangedEnd) {
    if (offset <= prefix) return offset;
    if (offset >= oldChangedEnd) {
        int64_t shifted = (int64_t)offset + ((int64_t)newLength - (int64_t)oldLength);
        if (shifted < (int64_t)prefix) shifted = (int64_t)prefix;
        if (shifted > (int64_t)newLength) shifted = (int64_t)newLength;
        return (uint32_t)shifted;
    }
    return prefix;
}

static int windows_plain_is_high_surrogate(WCHAR unit) {
    return unit >= 0xD800 && unit <= 0xDBFF;
}

/* Shared prefix/suffix of two UTF-16 bodies, kept on surrogate boundaries so a
   rebased caret never lands inside a pair. */
static void windows_plain_changed_window(const WCHAR *oldWide, uint32_t oldLength,
    const WCHAR *newWide, uint32_t newLength, uint32_t *outPrefix, uint32_t *outSuffix) {
    uint32_t prefix = 0u;
    uint32_t limit = oldLength < newLength ? oldLength : newLength;
    while (prefix < limit && oldWide[prefix] == newWide[prefix]) prefix++;
    if (prefix > 0u && prefix < oldLength && prefix < newLength &&
        windows_plain_is_high_surrogate(oldWide[prefix - 1u])) {
        prefix--;
    }
    uint32_t suffix = 0u;
    uint32_t suffixLimit = limit - prefix;
    while (suffix < suffixLimit &&
        oldWide[oldLength - 1u - suffix] == newWide[newLength - 1u - suffix]) {
        suffix++;
    }
    if (suffix > 0u && suffix < oldLength - prefix &&
        oldWide[oldLength - suffix] >= 0xDC00 && oldWide[oldLength - suffix] <= 0xDFFF) {
        suffix--;
    }
    *outPrefix = prefix;
    *outSuffix = suffix;
}

/* An accepted scene is the authority for the body the bridge edits next. */
void cjgui_win_plain_text_refresh(CjguiWindowsRendererSession *s) {
    if (!s || s->ownedTextSessionEnabled || !s->focusedNodeId) return;
    CjguiWindowsSceneNode *entry = NULL;
    for (uint32_t i = 0; i < s->acceptedScene.count; ++i) {
        if (s->acceptedScene.nodes[i].hasNode &&
            s->acceptedScene.nodes[i].node.nodeId == s->focusedNodeId) {
            entry = &s->acceptedScene.nodes[i];
            break;
        }
    }
    if (!entry || entry->node.resourceId != s->focusedResourceId ||
        entry->node.nodeKind != s->focusedNodeKind) return;
    const char *value = entry->value ? entry->value : "";
    CjguiInternalRendererStatus copyStatus = CJGUI_INTERNAL_RENDERER_OK;
    s->plainPendingHighSurrogate = 0u;
    uint8_t *next = (uint8_t *)cjgui_win_copy_valid_utf8(value, strlen(value), NULL, &copyStatus);
    if (!next) return;
    WCHAR *oldWide = NULL;
    uint32_t oldLength16 = 0u;
    int bodyChanged = 0;
    if (s->proxyValueUtf8 && strcmp((const char *)s->proxyValueUtf8, (const char *)next) == 0) {
        free(next);
    } else {
        // The accepted body replaced what the human was editing (external
        // write, document switch or an owner-driven undo). The bridge owns its
        // UTF-16 caret/anchor, so rebase them onto the new body instead of
        // leaving a stale offset that the next keystroke would use.
        bodyChanged = 1;
        if (s->proxyValueUtf8) {
            oldWide = windows_plain_text_wide(s->proxyValueUtf8, &oldLength16);
        }
        free(s->proxyValueUtf8);
        s->proxyValueUtf8 = next;
    }
    uint32_t length16 = 0u;
    if (cjgui_win_utf16_length(value, &length16)) {
        if (bodyChanged && oldWide) {
            uint32_t newLength16 = 0u;
            WCHAR *newWide = windows_plain_text_wide((const uint8_t *)value, &newLength16);
            if (newWide) {
                uint32_t prefix = 0u;
                uint32_t suffix = 0u;
                windows_plain_changed_window(oldWide, oldLength16, newWide, newLength16, &prefix, &suffix);
                uint32_t oldChangedEnd = oldLength16 - suffix;
                s->plainCaret16 = windows_plain_rebase_offset(s->plainCaret16, oldLength16,
                    newLength16, prefix, oldChangedEnd);
                s->plainAnchor16 = windows_plain_rebase_offset(s->plainAnchor16, oldLength16,
                    newLength16, prefix, oldChangedEnd);
                s->selectionStart16 = windows_plain_rebase_offset(s->selectionStart16, oldLength16,
                    newLength16, prefix, oldChangedEnd);
                s->selectionEnd16 = windows_plain_rebase_offset(s->selectionEnd16, oldLength16,
                    newLength16, prefix, oldChangedEnd);
                free(newWide);
            }
        }
        if (s->selectionStart16 > length16) s->selectionStart16 = length16;
        if (s->selectionEnd16 > length16) s->selectionEnd16 = length16;
        if (s->plainCaret16 > length16) s->plainCaret16 = length16;
        if (s->plainAnchor16 > length16) s->plainAnchor16 = length16;
    }
    if (oldWide) free(oldWide);
}


/* Tab traversal follows the same accepted-scene rule the macOS bridge uses:
   one stop per interactive control in the current input scope, one stop per
   tab group, wraparound, and Tab keeps inserting text for nodes that opt in.
   The bridge only moves focus; the shared window still decides the owner. */
int cjgui_win_focus_kind_eligible(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SPLIT_DIVIDER ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER;
}

int cjgui_win_focus_is_text_kind(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
}

/* Direct focus also accepts a pointer-interactive presentation TEXT node: it
   owns a caret and product key intents (nextCell/selection). It stays out of
   windows_focus_kind_eligible so display labels never become tab stops. */
int cjgui_win_focus_is_direct_text_kind(uint32_t kind) {
    return cjgui_win_focus_is_text_kind(kind) ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
}
int cjgui_win_focus_scene_entry_index(CjguiWindowsRendererSession *s, uint32_t *outIndex) {
    if (outIndex) *outIndex = UINT32_MAX;
    if (!s) return 0;
    uint64_t target = s->focusedNodeId ? s->focusedNodeId : s->focusTraversalNodeId;
    if (!target) return 0;
    for (uint32_t i = 0; i < s->acceptedScene.count; ++i) {
        CjguiWindowsSceneNode *candidate = &s->acceptedScene.nodes[i];
        if (candidate->hasNode && candidate->node.nodeId == target) {
            if (outIndex) *outIndex = i;
            return 1;
        }
    }
    return 0;
}

/* 共同投影只允许多行输入声明 tabInsertsText：这里据此保留编辑器自己的
   Tab 字符语义，其余焦点仍按窗口遍历。 */
int cjgui_win_focus_tab_inserts(CjguiWindowsRendererSession *s) {
    uint32_t index = UINT32_MAX;
    if (!cjgui_win_focus_scene_entry_index(s, &index)) return 0;
    CjguiWindowsSceneNode *entry = &s->acceptedScene.nodes[index];
    return entry->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        entry->node.tabInsertsText != 0u && entry->node.isReadOnly == 0u;
}

/* 文本剪贴板属于窄平台桥：macOS 在桥内处理 Cmd+C/X/V，共同核心不定义文本剪贴板
   契约。Windows 直接读写 CF_UNICODETEXT，写回仍走既有 range-replace 输入链，
   选区、版本和绑定沿用核心回传的 owner 状态。 */
static int windows_clipboard_open(HWND owner) {
    for (int attempt = 0; attempt < 5; ++attempt) {
        if (attempt) Sleep(4u);
        if (OpenClipboard(owner)) return 1;
    }
    return 0;
}

int cjgui_win_clipboard_write_utf8(HWND owner, const char *utf8, uint32_t length) {
    if (!utf8 || length == 0u || length > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY) return 0;
    int units = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8, (int)length, NULL, 0);
    if (units <= 0) return 0;
    HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, ((SIZE_T)units + 1u) * sizeof(WCHAR));
    if (!memory) return 0;
    WCHAR *wide = (WCHAR *)GlobalLock(memory);
    if (!wide) { GlobalFree(memory); return 0; }
    if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8, (int)length,
        wide, units) != units) {
        GlobalUnlock(memory);
        GlobalFree(memory);
        return 0;
    }
    wide[units] = L'\0';
    GlobalUnlock(memory);
    if (!windows_clipboard_open(owner)) { GlobalFree(memory); return 0; }
    int written = 0;
    if (EmptyClipboard() && SetClipboardData(CF_UNICODETEXT, memory)) {
        written = 1;
        memory = NULL;
    }
    CloseClipboard();
    if (memory) GlobalFree(memory);
    return written;
}

char *cjgui_win_clipboard_read_utf8(HWND owner, uint32_t *outLength) {
    if (!outLength) return NULL;
    *outLength = 0u;
    if (!windows_clipboard_open(owner)) return NULL;
    HANDLE handle = GetClipboardData(CF_UNICODETEXT);
    const WCHAR *wide = handle ? (const WCHAR *)GlobalLock(handle) : NULL;
    char *utf8 = NULL;
    if (wide) {
        SIZE_T maxUnits = GlobalSize(handle) / sizeof(WCHAR);
        SIZE_T units = 0u;
        while (units < maxUnits && wide[units]) units += 1u;
        if (units <= CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY && units <= INT_MAX) {
            int bytes = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, wide,
                (int)units, NULL, 0, NULL, NULL);
            if (bytes >= 0 && (uint32_t)bytes <= CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY) {
                utf8 = (char *)malloc((size_t)bytes + 1u);
                if (utf8) {
                    if (bytes && WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, wide,
                        (int)units, utf8, bytes, NULL, NULL) != bytes) {
                        free(utf8);
                        utf8 = NULL;
                    } else {
                        utf8[bytes] = '\0';
                        *outLength = (uint32_t)bytes;
                    }
                }
            }
        }
        GlobalUnlock(handle);
    }
    CloseClipboard();
    return utf8;
}
