/* cjgui_windows_renderer_ownedtext_gate.c -- PROTOTYPE generated from cjgui_windows_renderer.c
   owned 文本编辑与范围替换、IME 合成、安装门、延迟输入/恢复槽、导航屏障、源安装结算 */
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

static int nav_intent_is_movement(const char *intent); /* forward, L18666 */
static int nav_intent_is_delete(const char *intent); /* forward, L18673 */
static int nav_barrier_hold_char(CjguiWindowsRendererSession *s,
    const char *insert, uint32_t insertLength, int64_t frozenModifiers); /* forward, L18678 */
static int nav_barrier_hold_delete(CjguiWindowsRendererSession *s,
    const char *intent, int64_t frozenModifiers); /* forward, L18714 */
static int read_imm_utf8(HIMC context, DWORD index, char **outText,
    uint32_t *outBytes, uint32_t *outUnits); /* forward, L18777 */
static int begin_windows_composition(CjguiWindowsRendererSession *s); /* forward, L18819 */
static int queue_windows_composition_update(CjguiWindowsRendererSession *s,
    const char *text, uint32_t textBytes, uint32_t cursor16); /* forward, L18867 */
static int queue_windows_composition_terminal(CjguiWindowsRendererSession *s,
    uint32_t phase, const char *text, uint32_t textBytes); /* forward, L18898 */
static int remember_ime_successor(CjguiWindowsRendererSession *s,
    const char *text, uint32_t textBytes, uint32_t cursor16,
    uint64_t inputId, uint64_t bindingEpoch, uint64_t requestId,
    uint64_t compositionId); /* forward, L18976 */
static int handle_ime_core(CjguiWindowsRendererSession *s, LPARAM flags,
    int hasResult, char *resultText, uint32_t resultBytes, uint32_t resultUnits,
    int hasMarked, char *markedText, uint32_t markedBytes, uint32_t cursor16,
    CjguiWindowsImeFrozen *progress); /* forward, L19060 */



void cjgui_win_ime_frozen_free_slot(CjguiWindowsRendererSession *s, int64_t slot) {
    if (!s || slot < 0 ||
        slot >= (int64_t)CJGUI_WINDOWS_IME_FROZEN_CAPACITY) return;
    CjguiWindowsImeFrozen *frozen =
        &s->imeFrozen[(uint32_t)slot];
    if (!frozen->used) return;
    free(frozen->resultText);
    free(frozen->markedText);
    memset(frozen, 0, sizeof(*frozen));
    if (s->imeFrozenCount) s->imeFrozenCount -= 1u;
}

void cjgui_win_ime_frozen_free_all(CjguiWindowsRendererSession *s) {
    if (!s) return;
    for (uint32_t i = 0u; i < CJGUI_WINDOWS_IME_FROZEN_CAPACITY; ++i) {
        CjguiWindowsImeFrozen *frozen = &s->imeFrozen[i];
        free(frozen->resultText);
        free(frozen->markedText);
        memset(frozen, 0, sizeof(*frozen));
    }
    s->imeFrozenCount = 0u;
}

int64_t cjgui_win_freeze_ime_composition(CjguiWindowsRendererSession *s,
    LPARAM flags) {
    if (!s) return -1;
    HIMC context = ImmGetContext(s->hwnd);
    if (!context) return -1;
    char *resultText = NULL, *markedText = NULL;
    uint32_t resultBytes = 0u, resultUnits = 0u;
    uint32_t markedBytes = 0u, markedUnits = 0u;
    int hasResult = ((uint64_t)flags & (uint64_t)GCS_RESULTSTR) != 0u;
    int hasMarked = ((uint64_t)flags & (uint64_t)GCS_COMPSTR) != 0u;
    int resultOk = !hasResult || read_imm_utf8(context, GCS_RESULTSTR,
        &resultText, &resultBytes, &resultUnits);
    int markedOk = !hasMarked || read_imm_utf8(context, GCS_COMPSTR,
        &markedText, &markedBytes, &markedUnits);
    LONG cursorValue = hasMarked ? ImmGetCompositionStringW(context,
        GCS_CURSORPOS, NULL, 0u) : 0;
    ImmReleaseContext(s->hwnd, context);
    if (!resultOk || !markedOk) {
        free(resultText);
        free(markedText);
        s->imeFreezeMisses += 1u;
        return -1;
    }
    if (resultBytes > CJGUI_WINDOWS_DEFERRED_IME_BYTES ||
        markedBytes > CJGUI_WINDOWS_DEFERRED_IME_BYTES) {
        free(resultText);
        free(markedText);
        s->imeFreezeMisses += 1u;
        return -1;
    }
    for (uint32_t i = 0u; i < CJGUI_WINDOWS_IME_FROZEN_CAPACITY; ++i) {
        CjguiWindowsImeFrozen *frozen = &s->imeFrozen[i];
        if (frozen->used) continue;
        frozen->used = 1;
        frozen->resultText = resultText;
        frozen->resultBytes = resultBytes;
        frozen->markedText = markedText;
        frozen->markedBytes = markedBytes;
        frozen->cursor16 = cursorValue < 0 ? markedUnits : (uint32_t)cursorValue;
        frozen->flags = (uint32_t)flags;
        frozen->compositionId = s->activeCompositionId;
        frozen->bindingEpoch = s->ownedTextSessionBindingEpoch;
        s->imeFrozenCount += 1u;
        cjgui_win_input_trace("ime_freeze flags=%llx res=%u mark=%u cursor=%ld en=%u slot=%u",
            (unsigned long long)flags, resultBytes, markedBytes, (long)cursorValue,
            s->ownedTextSessionEnabled, i);
        return (int64_t)i;
    }
    free(resultText);
    free(markedText);
    s->imeFreezeMisses += 1u;
    return -1;
}



static CjguiInternalRendererStatus set_source_install_gate_impl(
    uint64_t token, uint64_t bindingEpoch, uint64_t requestId, uint8_t pending) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (pending > 1u) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (pending) {
        if (bindingEpoch == 0u || requestId == 0u)
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        if (s->sourceInstallPending &&
            (s->sourceInstallBindingEpoch != bindingEpoch ||
             s->sourceInstallRequestId != requestId)) {
            CjguiInternalRendererStatus settled = cjgui_win_finish_source_install_impl(token,
                s->sourceInstallRequestId, CJGUI_WINDOWS_FINISH_SUPERSEDED, 0u);
            if (settled != CJGUI_INTERNAL_RENDERER_OK) return settled;
        } else {
            s->sourceInstallOutcome = CJGUI_WINDOWS_INSTALL_OUTCOME_NONE;
        }
        s->sourceInstallBindingEpoch = bindingEpoch;
        s->sourceInstallRequestId = requestId;
        if (!s->sourceInstallPending) s->sourceInstallStartedTick = GetTickCount64();
        s->sourceInstallPending = 1u;
        s->sourceInstallProvisional = 0u;
        /* 新门 armed 不得重放导航屏障：屏障只由其导航裁决后的新安装确认
           释放（或取消类结算具名回收）；此处提前重放会把持留输入投到
           尚未安装的新选区之前。超期屏障随下一次确认或销毁闭合。 */
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (!s->sourceInstallPending) return CJGUI_INTERNAL_RENDERER_OK;
    if (s->sourceInstallBindingEpoch != bindingEpoch || s->sourceInstallRequestId != requestId)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    return cjgui_win_finish_source_install_impl(token, requestId,
        s->sourceInstallProvisional ? CJGUI_WINDOWS_FINISH_CONFIRMED :
        CJGUI_WINDOWS_FINISH_CANCELLED, s->sourceInstallProvisionalNonce);
}

/* ---- phase-2 导出封送层：C ABI 不变，执行一律进 UI 线程 ----
   约定：ctx 首字段恒为 token；IN 字符串/字节深拷贝；OUT 一律进 ctx 值域，
   OK 才回拷调用者指针；TIMEOUT 已由核心释放 ctx，IN_FLIGHT 归 hold 所有，
   其余失败由 wrapper 释放。 */

static int replay_deferred_composition(CjguiWindowsRendererSession *s,
    CjguiWindowsDeferredInput *entry) {
    if (!s || !entry || (entry->kind != 2u && entry->kind != 3u)) return 0;
    if (entry->terminalQueued) {
        return !entry->extraBytes || remember_ime_successor(s,
            entry->extraBytes, entry->extraLength, entry->cursor16,
            entry->inputId, entry->bindingEpoch, entry->requestId,
            entry->compositionId);
    }
    if (s->compositionState == WINDOWS_COMPOSITION_IDLE) {
        if (!begin_windows_composition(s)) return 0;
    }
    if (s->compositionState != WINDOWS_COMPOSITION_MARKED) return 0;
    if (entry->compositionId != 0u &&
        entry->compositionId != s->activeCompositionId) return 0;
    if (s->compositionBindingEpoch != entry->bindingEpoch) return 0;
    if (entry->kind == 2u) {
        return queue_windows_composition_update(s,
            entry->bytes ? entry->bytes : "", entry->length, entry->cursor16);
    }
    int done = queue_windows_composition_terminal(s, entry->phase,
        entry->bytes ? entry->bytes : "", entry->length);
    if (!done) return 0;
    entry->terminalQueued = 1u;
    return !entry->extraBytes || remember_ime_successor(s,
        entry->extraBytes, entry->extraLength, entry->cursor16,
        entry->inputId, entry->bindingEpoch, entry->requestId,
        entry->compositionId);
}

static void deferred_free_entry(CjguiWindowsDeferredInput *entry) {
    if (!entry) return;
    free(entry->bytes);
    free(entry->extraBytes);
    memset(entry, 0, sizeof(*entry));
}

void cjgui_win_deferred_clear(CjguiWindowsRendererSession *s) {
    if (!s) return;
    for (uint32_t i = 0u; i < s->deferredCount; ++i) {
        uint32_t slot = (s->deferredHead + i) % CJGUI_WINDOWS_DEFERRED_CAPACITY;
        deferred_free_entry(&s->deferredInputs[slot]);
    }
    s->deferredHead = 0u;
    s->deferredCount = 0u;
    s->deferredBytes = 0u;
}

void cjgui_win_recovery_clear(CjguiWindowsRendererSession *s) {
    if (!s) return;
    for (uint32_t i = 0u; i < CJGUI_WINDOWS_RECOVERY_CAPACITY; ++i) {
        free(s->recoverySlots[i].bytes);
        free(s->recoverySlots[i].extraBytes);
        memset(&s->recoverySlots[i], 0, sizeof(s->recoverySlots[i]));
    }
    s->recoveryHead = 0u;
    s->recoveryCount = 0u;
}

int cjgui_win_stash_recovery(CjguiWindowsRendererSession *s, uint32_t reason,
    uint32_t outcome, uint64_t inputId, uint64_t bindingEpoch,
    uint64_t requestId, uint32_t kind, const char *bytes, uint32_t length,
    const char *extraBytes, uint32_t extraLength, int64_t modifiers,
    uint32_t repeatCount, uint64_t compositionId, uint32_t phase,
    uint32_t cursor16) {
    if (!s) return 0;
    if (s->recoveryCount >= CJGUI_WINDOWS_RECOVERY_CAPACITY) {
        s->recoveryDrops += 1u;
        return 0;
    }
    char *copy = NULL;
    if (length && bytes) {
        copy = (char *)malloc((size_t)length + 1u);
        if (!copy) {
            s->recoveryDrops += 1u;
            return 0;
        }
        memcpy(copy, bytes, length);
        copy[length] = '\0';
    }
    char *extraCopy = NULL;
    if (extraLength && extraBytes) {
        extraCopy = (char *)malloc((size_t)extraLength + 1u);
        if (!extraCopy) {
            free(copy);
            s->recoveryDrops += 1u;
            return 0;
        }
        memcpy(extraCopy, extraBytes, extraLength);
        extraCopy[extraLength] = '\0';
    }
    uint32_t slot = (s->recoveryHead + s->recoveryCount) %
        CJGUI_WINDOWS_RECOVERY_CAPACITY;
    s->recoverySlots[slot].bytes = copy;
    s->recoverySlots[slot].length = length;
    s->recoverySlots[slot].extraBytes = extraCopy;
    s->recoverySlots[slot].extraLength = extraLength;
    s->recoverySlots[slot].reason = reason;
    s->recoverySlots[slot].outcome = outcome;
    s->recoverySlots[slot].inputId = inputId;
    s->recoverySlots[slot].recordId = ++s->recoveryNextId;
    s->recoverySlots[slot].bindingEpoch = bindingEpoch;
    s->recoverySlots[slot].requestId = requestId;
    s->recoverySlots[slot].kind = kind;
    s->recoverySlots[slot].modifiers = modifiers;
    s->recoverySlots[slot].repeatCount = repeatCount;
    s->recoverySlots[slot].compositionId = compositionId;
    s->recoverySlots[slot].phase = phase;
    s->recoverySlots[slot].cursor16 = cursor16;
    s->recoveryCount += 1u;
    return 1;
}

/* 待决条目整记录转恢复：调用者在 stash 失败时不得弹出/释放原件。 */
static int stash_recovery_entry(CjguiWindowsRendererSession *s, uint32_t reason,
    uint32_t outcome, const CjguiWindowsDeferredInput *entry) {
    if (!entry) return 0;
    int accepted = cjgui_win_stash_recovery(s, reason, outcome, entry->inputId,
        entry->bindingEpoch, entry->requestId, entry->kind,
        entry->bytes, entry->length, entry->extraBytes, entry->extraLength,
        entry->modifiers, entry->repeatCount, entry->compositionId,
        entry->phase, entry->cursor16);
    if (accepted) {
        uint32_t slot = (s->recoveryHead + s->recoveryCount - 1u) % CJGUI_WINDOWS_RECOVERY_CAPACITY;
        s->recoverySlots[slot].handledParts = entry->terminalQueued ? GCS_RESULTSTR : 0u;
    }
    return accepted;
}

static int defer_input(CjguiWindowsRendererSession *s, uint32_t kind,
    const char *bytes, uint32_t length, const char *extraBytes,
    uint32_t extraLength, int64_t modifiers, uint32_t repeatCount,
    uint64_t compositionId, uint32_t phase, uint32_t cursor16) {
    if (!s || !s->sourceInstallPending) return 0;
    uint64_t total = (uint64_t)length + (uint64_t)extraLength;
    uint64_t backlog = (uint64_t)s->deferredCount + (uint64_t)s->recoveryCount +
        (uint64_t)s->navHoldCount;
    if (s->deferredCount >= CJGUI_WINDOWS_DEFERRED_CAPACITY ||
        s->deferredBytes + total > CJGUI_WINDOWS_DEFERRED_BYTES ||
        length > CJGUI_WINDOWS_DEFERRED_IME_BYTES ||
        extraLength > CJGUI_WINDOWS_DEFERRED_IME_BYTES ||
        backlog + 1u > (uint64_t)CJGUI_WINDOWS_RECOVERY_CAPACITY +
            (uint64_t)CJGUI_WINDOWS_DEFERRED_CAPACITY +
            (uint64_t)CJGUI_WINDOWS_NAV_HOLD_CAPACITY) {
        s->deferredDrops += 1u;
        if (!cjgui_win_stash_recovery(s, CJGUI_WINDOWS_RECOVERY_OVERFLOW,
                s->sourceInstallOutcome, s->deferredNextId,
                s->sourceInstallBindingEpoch, s->sourceInstallRequestId,
                kind, bytes, length, extraBytes, extraLength, modifiers,
                repeatCount, compositionId, phase, cursor16)) {
            s->eventQueueFull = 1u;
            return 0;
        }
        return 1;
    }
    uint32_t slot = (s->deferredHead + s->deferredCount) %
        CJGUI_WINDOWS_DEFERRED_CAPACITY;
    CjguiWindowsDeferredInput *entry = &s->deferredInputs[slot];
    memset(entry, 0, sizeof(*entry));
    if (length && bytes) {
        entry->bytes = (char *)malloc((size_t)length + 1u);
        if (!entry->bytes) {
            s->deferredDrops += 1u;
            s->eventQueueFull = 1u;
            return 0;
        }
        memcpy(entry->bytes, bytes, length);
        entry->bytes[length] = '\0';
    }
    if (extraLength && extraBytes) {
        entry->extraBytes = (char *)malloc((size_t)extraLength + 1u);
        if (!entry->extraBytes) {
            deferred_free_entry(entry);
            s->deferredDrops += 1u;
            s->eventQueueFull = 1u;
            return 0;
        }
        memcpy(entry->extraBytes, extraBytes, extraLength);
        entry->extraBytes[extraLength] = '\0';
    }
    entry->inputId = s->deferredNextId ? s->deferredNextId : 1u;
    s->deferredNextId = entry->inputId + 1u;
    if (s->deferredNextId == 0u) s->deferredNextId = 1u;
    entry->bindingEpoch = s->sourceInstallBindingEpoch;
    entry->requestId = s->sourceInstallRequestId;
    entry->kind = kind;
    entry->length = length;
    entry->extraLength = extraLength;
    entry->modifiers = modifiers;
    entry->repeatCount = repeatCount;
    entry->compositionId = compositionId;
    entry->phase = phase;
    entry->cursor16 = cursor16;
    s->deferredCount += 1u;
    s->deferredBytes += total;
    return 1;
}

int cjgui_win_nav_barrier_stash_to_recovery(CjguiWindowsRendererSession *s,
    uint32_t outcome) {
    if (!s || !s->navBarrierArmed) return 1;
    while (s->navHoldCount) {
        uint32_t slot = s->navHoldHead % CJGUI_WINDOWS_NAV_HOLD_CAPACITY;
        if (!cjgui_win_stash_recovery(s, CJGUI_WINDOWS_RECOVERY_GATE_OUTCOME, outcome,
                s->navHold[slot].inputId, s->navHold[slot].bindingEpoch,
                s->navHold[slot].requestId,
                s->navHold[slot].isDelete ? 1u : 0u,
                s->navHold[slot].bytes, s->navHold[slot].length,
                NULL, 0u, s->navHold[slot].modifiers, 1u, 0u, 0u, 0u)) {
            s->eventQueueFull = 1u;
            return 0;
        }
        s->navHoldBytes -= s->navHold[slot].length;
        free(s->navHold[slot].bytes);
        memset(&s->navHold[slot], 0, sizeof(s->navHold[slot]));
        s->navHoldHead = (s->navHoldHead + 1u) % CJGUI_WINDOWS_NAV_HOLD_CAPACITY;
        s->navHoldCount -= 1u;
    }
    s->navBarrierArmed = 0u;
    return 1;
}

static void drain_deferred_inputs(CjguiWindowsRendererSession *s) {
    if (!s) return;
    uint64_t binding = s->sourceInstallConfirmedBinding;
    uint64_t request = s->sourceInstallConfirmedRequest;
    while (s->deferredCount > 0u) {
        CjguiWindowsDeferredInput *slot = &s->deferredInputs[s->deferredHead];
        int mismatched = (slot->bindingEpoch != binding || slot->requestId != request);
        int stashed = 0;
        int delivered = 0;
        if (mismatched) {
            stashed = stash_recovery_entry(s, CJGUI_WINDOWS_RECOVERY_GATE_OUTCOME,
                CJGUI_WINDOWS_INSTALL_OUTCOME_CONFLICT, slot);
        } else if (slot->kind == 0u) {
            if (s->rangeArmed && s->rangeClaimTail - s->rangeClaimHead >= CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY)
                break;
            delivered = cjgui_win_queue_owned_range_replace(s,
                slot->bytes ? slot->bytes : "", slot->length, slot->modifiers,
                slot->repeatCount ? slot->repeatCount : 1u);
        } else if (slot->kind == 1u) {
            delivered = cjgui_win_enqueue_windows_navigation(s,
                slot->bytes ? slot->bytes : "", slot->modifiers);
        } else {
            delivered = replay_deferred_composition(s, slot);
        }
        if (!mismatched && !delivered) {
            /* 队列压力不是来源冲突；原记录（含已交付分段进度）仍由本门
               持有，恢复容量后只继续尚未交付部分。 */
            s->eventQueueFull = 1u;
            break;
        }
        if (!stashed && !delivered) {
            s->eventQueueFull = 1u;
            break;
        }
        s->deferredBytes -= (uint64_t)slot->length + (uint64_t)slot->extraLength;
        deferred_free_entry(slot);
        s->deferredHead = (s->deferredHead + 1u) % CJGUI_WINDOWS_DEFERRED_CAPACITY;
        s->deferredCount -= 1u;
    }
}

static void settle_gate_locked(CjguiWindowsRendererSession *s, uint32_t outcome) {
    s->sourceInstallOutcome = outcome;
    s->sourceInstallPending = 0u;
    s->sourceInstallBindingEpoch = 0u;
    s->sourceInstallRequestId = 0u;
    s->sourceInstallProvisional = 0u;
    s->sourceInstallProvisionalNonce = 0u;
}

CjguiInternalRendererStatus cjgui_win_finish_source_install_impl(uint64_t token,
    uint64_t requestId, uint32_t outcome, uint64_t receiptNonce) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (outcome < CJGUI_WINDOWS_FINISH_CONFIRMED ||
        outcome > CJGUI_WINDOWS_FINISH_CLOSED || requestId == 0u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!s->sourceInstallPending ||
        s->sourceInstallRequestId != requestId) {
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (outcome == CJGUI_WINDOWS_FINISH_CONFIRMED) {
        if (!s->sourceInstallProvisional || s->sourceInstallProvisionalNonce == 0u ||
            receiptNonce != s->sourceInstallProvisionalNonce) {
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        s->sourceInstallConfirmedBinding = s->sourceInstallBindingEpoch;
        s->sourceInstallConfirmedRequest = s->sourceInstallRequestId;
        s->sourceInstallPending = 0u;
        s->sourceInstallOutcome = CJGUI_WINDOWS_INSTALL_OUTCOME_OWNER_CONFIRMED;
        {
            /* drain 可能送达新的导航并立起新屏障（epoch 推进）；旧确认只结清
               原请求，新屏障须等其导航裁决与新选区安装确认，不得在此放行。
               新屏障由随后的新安装入口释放并重放。 */
            uint64_t barrierBefore = s->navBarrierEpoch;
            drain_deferred_inputs(s);
            int navDelivered = s->navBarrierEpoch != barrierBefore || cjgui_win_nav_barrier_release(s, 1);
            if (s->deferredCount || !navDelivered) {
                s->sourceInstallPending = 1u;
                return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
            }
        }
        settle_gate_locked(s, CJGUI_WINDOWS_INSTALL_OUTCOME_OWNER_CONFIRMED);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    uint32_t nativeOutcome = CJGUI_WINDOWS_INSTALL_OUTCOME_OWNER_CANCELLED;
    if (outcome == CJGUI_WINDOWS_FINISH_SUPERSEDED)
        nativeOutcome = CJGUI_WINDOWS_INSTALL_OUTCOME_SUPERSEDED;
    else if (outcome == CJGUI_WINDOWS_FINISH_CONFLICT)
        nativeOutcome = CJGUI_WINDOWS_INSTALL_OUTCOME_CONFLICT;
    else if (outcome == CJGUI_WINDOWS_FINISH_CLOSED)
        nativeOutcome = CJGUI_WINDOWS_INSTALL_OUTCOME_CLOSED;
    while (s->deferredCount > 0u) {
        CjguiWindowsDeferredInput *entry =
            &s->deferredInputs[s->deferredHead];
        if (!stash_recovery_entry(s, CJGUI_WINDOWS_RECOVERY_GATE_OUTCOME,
                nativeOutcome, entry)) {
            s->eventQueueFull = 1u;
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
        s->deferredBytes -= (uint64_t)entry->length + (uint64_t)entry->extraLength;
        deferred_free_entry(entry);
        s->deferredHead = (s->deferredHead + 1u) % CJGUI_WINDOWS_DEFERRED_CAPACITY;
        s->deferredCount -= 1u;
    }
    if (!cjgui_win_nav_barrier_stash_to_recovery(s, nativeOutcome))
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    settle_gate_locked(s, nativeOutcome);
    return CJGUI_INTERNAL_RENDERER_OK;
}
typedef struct CjguiWindowsInstallGateCtx {
    uint64_t token;
    uint64_t bindingEpoch;
    uint64_t requestId;
    uint8_t pending;
} CjguiWindowsInstallGateCtx;

static CjguiInternalRendererStatus cjgui_windows_install_gate_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsInstallGateCtx *c = (CjguiWindowsInstallGateCtx *)raw;
    return set_source_install_gate_impl(c->token, c->bindingEpoch,
        c->requestId, c->pending);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_source_install_gate(
    uint64_t token, uint64_t bindingEpoch, uint64_t requestId, uint8_t pending) {
    CjguiWindowsInstallGateCtx *ctx =
        (CjguiWindowsInstallGateCtx *)calloc(1u, sizeof(CjguiWindowsInstallGateCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->bindingEpoch = bindingEpoch;
    ctx->requestId = requestId;
    ctx->pending = pending;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "install_gate",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_install_gate_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_finish_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsFinishCtx *c = (CjguiWindowsFinishCtx *)raw;
    return cjgui_win_finish_source_install_impl(c->token, c->requestId, c->outcome,
        c->receiptNonce);
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_source_install(
    uint64_t token, uint64_t requestId, uint32_t outcome,
    uint64_t receiptNonce) {
    CjguiWindowsFinishCtx *ctx =
        (CjguiWindowsFinishCtx *)calloc(1u, sizeof(CjguiWindowsFinishCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->requestId = requestId;
    ctx->outcome = outcome;
    ctx->receiptNonce = receiptNonce;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "finish_install",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_finish_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsReceiptCtx {
    uint64_t token;
    uint64_t requestId;
    uint64_t outNonce;
} CjguiWindowsReceiptCtx;

static CjguiInternalRendererStatus cjgui_windows_receipt_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsReceiptCtx *c = (CjguiWindowsReceiptCtx *)raw;
    CjguiWindowsRendererSession *live = cjgui_win_find_session(c->token);
    if (!live) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    c->outNonce = 0u;
    if (live->sourceInstallPending &&
        live->sourceInstallRequestId == c->requestId &&
        live->sourceInstallProvisional) {
        c->outNonce = live->sourceInstallProvisionalNonce;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

typedef struct CjguiWindowsGateStateCtx {
    uint64_t token;
    uint64_t requestId;
    uint8_t outPending;
    uint8_t outProvisional;
} CjguiWindowsGateStateCtx;

static CjguiInternalRendererStatus cjgui_windows_gate_state_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsGateStateCtx *c = (CjguiWindowsGateStateCtx *)raw;
    CjguiWindowsRendererSession *live = cjgui_win_find_session(c->token);
    if (!live) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    c->outPending = (live->sourceInstallPending &&
        live->sourceInstallRequestId == c->requestId) ? 1u : 0u;
    c->outProvisional = (c->outPending && live->sourceInstallProvisional) ? 1u : 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_source_install_gate_state(
    uint64_t token, uint64_t requestId, uint8_t *outPending,
    uint8_t *outProvisional) {
    if (!outPending || !outProvisional)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsGateStateCtx *ctx =
        (CjguiWindowsGateStateCtx *)calloc(1u, sizeof(CjguiWindowsGateStateCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->requestId = requestId;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "install_gate",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_gate_state_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        *outPending = ctx->outPending;
        *outProvisional = ctx->outProvisional;
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

CjguiInternalRendererStatus cjgui_internal_renderer_source_install_receipt(
    uint64_t token, uint64_t requestId, uint64_t *outNonce) {    if (!outNonce) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsReceiptCtx *ctx =
        (CjguiWindowsReceiptCtx *)calloc(1u, sizeof(CjguiWindowsReceiptCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->requestId = requestId;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "install_rcpt",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_receipt_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *outNonce = ctx->outNonce;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

int32_t cjgui_win_cancel_composition_impl(uint64_t token,
    int32_t *outHadMarked, int32_t *outCancelReturned) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (!s || !s->hwnd) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (outHadMarked) *outHadMarked = s->compositionActive ? 1 : 0;
    BOOL cancelled = FALSE;
    HIMC context = ImmGetContext(s->hwnd);
    if (context) {
        cancelled = ImmNotifyIME(context, NI_COMPOSITIONSTR, CPS_CANCEL, 0);
        ImmReleaseContext(s->hwnd, context);
    }
    if (cancelled) s->compositionActive = 0;
    if (outCancelReturned) *outCancelReturned = cancelled ? 1 : 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus windows_validate_active_text(
    CjguiWindowsRendererSession *s, uint64_t nodeId, int64_t resourceId,
    uint32_t nodeKind, uint64_t sceneVersion, const char *expectedValue,
    CjguiWindowsSceneNode **outNode) {
    if (!s || !expectedValue) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (sceneVersion != s->sceneVersion) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    if (!node || node->node.resourceId != resourceId || node->node.nodeKind != nodeKind ||
        strcmp(node->value ? node->value : "", expectedValue) != 0)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (s->focusedNodeId != nodeId || s->focusedResourceId != resourceId ||
        s->focusedNodeKind != nodeKind || !s->proxyValueUtf8 ||
        strcmp((const char *)s->proxyValueUtf8, expectedValue) != 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (outNode) *outNode = node;
    return CJGUI_INTERNAL_RENDERER_OK;
}


void cjgui_win_clear_pending_owned_input(CjguiWindowsRendererSession *s) {
    if (!s) return;
    cjgui_win_input_trace("pending_clear count=%u epoch=%llu node=%llu value=%.24s",
        s->pendingOwnedInputEventCount, (unsigned long long)s->pendingOwnedInputBindingEpoch,
        (unsigned long long)s->pendingOwnedInputNodeId,
        s->pendingOwnedInputValue ? s->pendingOwnedInputValue : "");
    free(s->pendingOwnedInputBase);
    free(s->pendingOwnedInputValue);
    s->pendingOwnedInputBase = NULL;
    s->pendingOwnedInputValue = NULL;
    s->pendingOwnedInputSceneVersion = 0u;
    s->pendingOwnedInputBindingEpoch = 0u;
    s->pendingOwnedInputNodeId = 0u;
    s->pendingOwnedInputResourceId = -1;
    s->pendingOwnedInputNodeKind = 0u;
    s->pendingOwnedInputEventCount = 0u;
}

static int replace_utf8_range16(const char *base, uint32_t start16, uint32_t end16,
    const char *insert, uint32_t insertLength, char **outValue, uint32_t *outLength) {
    if (!base || (!insert && insertLength) || !outValue || !outLength || end16 < start16)
        return 0;
    *outValue = NULL;
    *outLength = 0u;
    uint64_t startByte = 0u, endByte = 0u;
    if (!cjgui_win_utf8_offset_for_utf16(base, start16, &startByte) ||
        !cjgui_win_utf8_offset_for_utf16(base, end16, &endByte)) return 0;
    uint64_t baseLength = strlen(base);
    if (endByte > baseLength) return 0;
    uint64_t nextLength = startByte + insertLength + baseLength - endByte;
    if (nextLength > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY || nextLength > UINT32_MAX)
        return 0;
    char *next = (char *)malloc((size_t)nextLength + 1u);
    if (!next) return 0;
    memcpy(next, base, (size_t)startByte);
    if (insertLength) memcpy(next + startByte, insert, insertLength);
    memcpy(next + startByte + insertLength, base + endByte, (size_t)(baseLength - endByte));
    next[nextLength] = '\0';
    *outValue = next;
    *outLength = (uint32_t)nextLength;
    return 1;
}

// 安装待决期间约束普通输入/导航/组合开始：不按旧选区产生事务，
// 调用方按未消费处理（交还消息系统，不静默吞键），计数供探针核对。
// 门只约束与其同代 owner 会话的票据，避免旧票阻塞新会话。
static int source_install_gate_holds_input(CjguiWindowsRendererSession *s) {
    if (!s || !s->sourceInstallPending) return 0;
    if (s->navReplayActive) return 0;
    if (!s->ownedTextSessionEnabled || !s->ownedTextSessionBindingEpoch ||
        s->sourceInstallBindingEpoch != s->ownedTextSessionBindingEpoch) return 0;
    if (s->sourceInstallGatedInputs != UINT64_MAX) ++s->sourceInstallGatedInputs;
    return 1;
}

// 只校验 accepted 目标（场景代次/节点身份/正文），不要求焦点与代理，
// 供原子安装在 SetFocus 之前使用；焦点与代理在安装后复核。
static CjguiWindowsSceneNode *windows_find_accepted_text(CjguiWindowsRendererSession *s,
    uint64_t nodeId, int64_t resourceId, uint32_t nodeKind, uint64_t sceneVersion,
    const char *expectedValue) {
    if (!s || !expectedValue || s->sceneVersion != sceneVersion) return NULL;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    if (!node || node->node.resourceId != resourceId || node->node.nodeKind != nodeKind ||
        strcmp(node->value ? node->value : "", expectedValue) != 0) return NULL;
    return node;
}

static void qorr_debug_log(const char *tag, CjguiWindowsRendererSession *s,
    const char *detail, int status) {
    if (!s) {
        cjgui_win_input_trace("qorr tag=%s status=%d session=null", tag ? tag : "-", status);
        return;
    }
    cjgui_win_input_trace("qorr tag=%s status=%d en=%u node=%llu res=%lld epoch=%llu "
        "focus=%p hwnd=%p pend=%u sel=%u:%u bytes=%u detail=%.48s",
        tag ? tag : "-", status, s->ownedTextSessionEnabled,
        (unsigned long long)s->ownedTextSessionNodeId, (long long)s->ownedTextSessionResourceId,
        (unsigned long long)s->ownedTextSessionBindingEpoch, (void *)GetFocus(), (void *)s->hwnd,
        s->pendingOwnedInputEventCount, s->selectionStart16, s->selectionEnd16,
        detail ? (unsigned)strlen(detail) : 0u, detail ? detail : "");
}

int cjgui_win_queue_owned_range_replace(CjguiWindowsRendererSession *s,
    const char *insert, uint32_t insertLength, int64_t frozenModifiers,
    uint32_t repeatCount) {
    if (!s || !s->ownedTextSessionEnabled || !s->ownedTextSessionBindingEpoch ||
        !s->hwnd || GetFocus() != s->hwnd || !s->acceptedScene.configured) {
        if (s) qorr_debug_log("drop_early", s, insert, 0);
        return 0;
    }
    if (source_install_gate_holds_input(s)) {
        qorr_debug_log("drop_gate", s, insert, 0);
        return defer_input(s, 0u, insert ? insert : "", insertLength, NULL, 0u,
            frozenModifiers, repeatCount ? repeatCount : 1u, 0u, 0u, 0u);
    }
    if (s->navBarrierArmed && !s->navReplayActive) {
        return nav_barrier_hold_char(s, insert, insertLength, frozenModifiers);
    }
    if (s->compositionState != WINDOWS_COMPOSITION_IDLE || s->compositionActive) { qorr_debug_log("drop_comp", s, insert, 0); return 1; }
    uint64_t bindingEpoch = s->ownedTextSessionBindingEpoch;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, s->ownedTextSessionNodeId);
    if (!node || node->node.resourceId != s->ownedTextSessionResourceId ||
        node->node.nodeKind != s->ownedTextSessionNodeKind ||
        (node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
         node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
         node->node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
         !(node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
           node->node.isInteractive)) ||
        s->focusedNodeId != s->ownedTextSessionNodeId ||
        s->focusedResourceId != s->ownedTextSessionResourceId ||
        s->focusedNodeKind != s->ownedTextSessionNodeKind) {
        qorr_debug_log("drop_node", s, insert, 0);
        return 0;
    }

    const char *base = NULL;
    int chainMode = 0;
    if (s->rangeArmed && s->rangeChainBody &&
        s->rangeNodeId == s->ownedTextSessionNodeId &&
        s->rangeResourceId == s->ownedTextSessionResourceId &&
        s->rangeBindingEpoch == bindingEpoch) {
        chainMode = 1;
        base = s->rangeChainBody;
    } else if (s->pendingOwnedInputEventCount) {
        if (s->pendingOwnedInputBindingEpoch != bindingEpoch ||
            s->pendingOwnedInputNodeId != s->ownedTextSessionNodeId ||
            s->pendingOwnedInputResourceId != s->ownedTextSessionResourceId ||
            s->pendingOwnedInputNodeKind != s->ownedTextSessionNodeKind ||
            s->pendingOwnedInputSceneVersion != s->sceneVersion ||
            !s->pendingOwnedInputBase || !s->pendingOwnedInputValue ||
            strcmp(node->value ? node->value : "", s->pendingOwnedInputBase) != 0) {
            qorr_debug_log("drop_pending", s, insert, 0);
            return 0;
        }
        base = s->pendingOwnedInputValue;
    } else {
        CjguiInternalRendererStatus vstatus = windows_validate_active_text(s, s->ownedTextSessionNodeId,
            s->ownedTextSessionResourceId, s->ownedTextSessionNodeKind,
            s->sceneVersion, node->value ? node->value : "", NULL);
        if (vstatus != CJGUI_INTERNAL_RENDERER_OK) {
            qorr_debug_log("drop_validate", s, insert, (int)vstatus);
            return 0;
        }
        base = node->value ? node->value : "";
    }

    uint32_t baseLength16 = 0u, insertLength16 = 0u;
    if (!cjgui_win_utf16_length(base, &baseLength16) ||
        !cjgui_win_utf16_length(insert ? insert : "", &insertLength16) ||
        s->selectionEnd16 < s->selectionStart16 || s->selectionEnd16 > baseLength16)
        return 0;
    uint64_t startByte = 0u, endByte = 0u;
    uint64_t baseBytes = strlen(base);
    if (!cjgui_win_utf8_offset_for_utf16(base, s->selectionStart16, &startByte) ||
        !cjgui_win_utf8_offset_for_utf16(base, s->selectionEnd16, &endByte) ||
        !cjgui_win_utf8_grapheme_boundary(base, baseBytes, startByte) ||
        !cjgui_win_utf8_grapheme_boundary(base, baseBytes, endByte)) return 0;

    char *nextValue = NULL;
    uint32_t nextLength = 0u;
    if (!replace_utf8_range16(base, s->selectionStart16, s->selectionEnd16,
        insert, insertLength, &nextValue, &nextLength)) return 0;
    uint32_t nextLength16 = 0u;
    if (!cjgui_win_utf16_length(nextValue, &nextLength16) ||
        s->selectionStart16 + insertLength16 > nextLength16) {
        free(nextValue);
        return 0;
    }

    if (chainMode) {
        /* installed-range 旁带生产：每笔输入一条 claim 记录（环形），事件携带
           真实捕获 scene（不再有 present 后重盖）。 */
        if (s->rangeClaimTail - s->rangeClaimHead >= CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY) {
            /* 队列满载：保全已准入项，明确消费并拒绝这一笔（不写 owner）。 */
            free(nextValue);
            s->eventQueueFull = 1u;
            qorr_debug_log("chain_full", s, insert, 0);
            return 1;
        }
        uint64_t seq = s->rangeNextSeq + 1u;
        if (seq == 0u) { free(nextValue); return 0; }
        CjguiWindowsRangeClaimEntry *entry =
            &s->rangeClaims[s->rangeClaimTail % CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY];
        memset(entry, 0, sizeof(*entry));
        char *preCopy = cjgui_win_duplicate_utf8_bytes(base, strlen(base));
        char *replCopy = cjgui_win_duplicate_utf8_bytes(insert ? insert : "", insertLength);
        char *postCopy = cjgui_win_duplicate_utf8_bytes(nextValue, strlen(nextValue));
        if (!preCopy || !replCopy || !postCopy) {
            free(preCopy);
            free(replCopy);
            free(postCopy);
            free(nextValue);
            s->eventQueueFull = 1u;
            return 1;
        }
        entry->seq = seq;
        entry->prevSeq = s->rangePrevSeq;
        entry->observedAckSeq = s->rangeAcceptedSeq;
        entry->observedAckVersion = s->rangeAcceptedVersion;
        entry->observedSourceStartByte = s->rangeSourceStart;
        entry->observedSourceEndByte = s->rangeAcceptedSourceEnd;
        entry->flags = s->rangeClosed ? 1u : 0u;
        entry->rangeStart16 = s->selectionStart16;
        entry->rangeLength16 = s->selectionEnd16 - s->selectionStart16;
        entry->selectionStart16 = s->selectionStart16 + insertLength16;
        entry->selectionEnd16 = s->selectionStart16 + insertLength16;
        entry->sceneVersion = s->sceneVersion;
        entry->preBody = preCopy;
        entry->preBodyLength = (uint32_t)strlen(preCopy);
        entry->replacement = replCopy;
        entry->replacementLength = insertLength;
        entry->postBody = postCopy;
        entry->postBodyLength = (uint32_t)strlen(postCopy);
        entry->claimed = 0;
        s->rangeClaimTail += 1u;
        CjguiInternalRendererEvent chainEvent;
        memset(&chainEvent, 0, sizeof(chainEvent));
        chainEvent.kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED;
        chainEvent.nodeId = s->ownedTextSessionNodeId;
        chainEvent.projectionVersion = s->sceneVersion;
        chainEvent.resourceId = s->ownedTextSessionResourceId;
        chainEvent.nodeKind = s->ownedTextSessionNodeKind;
        chainEvent.selectionStart = s->selectionStart16;
        chainEvent.selectionEnd = s->selectionEnd16;
        chainEvent.replacementStart16 = s->selectionStart16;
        chainEvent.replacementLength16 = (int64_t)s->selectionEnd16 - (int64_t)s->selectionStart16;
        chainEvent.bindingEpoch = bindingEpoch;
        if (!cjgui_win_push_event_payload(s, &chainEvent, insert, insertLength)) {
            s->rangeClaimTail -= 1u;
            free(entry->preBody);
            free(entry->replacement);
            free(entry->postBody);
            memset(entry, 0, sizeof(*entry));
            free(nextValue);
            return 1;
        }
        s->rangeNextSeq = seq;
        s->rangePrevSeq = seq;
        free(s->rangeChainBody);
        s->rangeChainBody = nextValue;
        s->rangeChainBodyLength = (uint32_t)strlen(nextValue);
        s->rangeSelectionRevision += 1u;
        s->selectionStart16 = s->selectionEnd16 = s->selectionStart16 + insertLength16;
        qorr_debug_log("push_chain", s, insert, (int)seq);
        return 1;
    }

    char *nextBase = NULL;
    if (!s->pendingOwnedInputEventCount) {
        nextBase = cjgui_win_duplicate_utf8_bytes(base, strlen(base));
        if (!nextBase) {
            free(nextValue);
            s->eventQueueFull = 1u;
            return 1;
        }
    }

    CjguiInternalRendererEvent event;
    memset(&event, 0, sizeof(event));
    event.kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED;
    event.nodeId = s->ownedTextSessionNodeId;
    event.projectionVersion = s->pendingOwnedInputEventCount
        ? s->pendingOwnedInputSceneVersion : s->sceneVersion;
    event.resourceId = s->ownedTextSessionResourceId;
    event.nodeKind = s->ownedTextSessionNodeKind;
    event.selectionStart = s->selectionStart16;
    event.selectionEnd = s->selectionEnd16;
    event.replacementStart16 = s->selectionStart16;
    event.replacementLength16 = (int64_t)s->selectionEnd16 - (int64_t)s->selectionStart16;
    event.bindingEpoch = bindingEpoch;
    if (!cjgui_win_push_event_payload(s, &event, insert, insertLength)) {
        free(nextValue);
        free(nextBase);
        return 1; // Refuse further local input; the existing queue-full event is explicit.
    }

    if (!s->pendingOwnedInputEventCount) {
        s->pendingOwnedInputBase = nextBase;
        s->pendingOwnedInputSceneVersion = s->sceneVersion;
        s->pendingOwnedInputBindingEpoch = bindingEpoch;
        s->pendingOwnedInputNodeId = s->ownedTextSessionNodeId;
        s->pendingOwnedInputResourceId = s->ownedTextSessionResourceId;
        s->pendingOwnedInputNodeKind = s->ownedTextSessionNodeKind;
    }
    free(s->pendingOwnedInputValue);
    s->pendingOwnedInputValue = nextValue;
    ++s->pendingOwnedInputEventCount;
    qorr_debug_log("push", s, insert, (int)s->pendingOwnedInputEventCount);
    s->selectionStart16 = s->selectionEnd16 = s->selectionStart16 + insertLength16;
    return 1;
}

/* A framework-focused whole-value editor without an owned range session still
   edits its accepted body here; TEXT_CHANGED carries the complete new body so
   the shared window can route it through the ordinary writer. */

/* The system IME translates hardware keys before WM_CHAR, so a plain
   whole-value editor only receives its committed RESULTSTR. Marked text has no
   inline presentation in this bridge and is not invented as owner text; the
   slot is released either way, and a full event queue keeps it for retry. */
int cjgui_win_plain_text_composition(CjguiWindowsRendererSession *s, int64_t imeSlot) {
    if (!s || s->ownedTextSessionEnabled) return 0;
    if (imeSlot < 0 || imeSlot >= (int64_t)CJGUI_WINDOWS_IME_FROZEN_CAPACITY) {
        cjgui_win_input_trace("plain_comp skip slot=%lld", (long long)imeSlot);
        return 0;
    }
    CjguiWindowsImeFrozen *frozen = &s->imeFrozen[(uint32_t)imeSlot];
    if (!frozen->used) {
        cjgui_win_input_trace("plain_comp unused slot=%lld", (long long)imeSlot);
        return 0;
    }
    if (!(frozen->flags & GCS_RESULTSTR) || !frozen->resultText || !frozen->resultBytes) {
        cjgui_win_input_trace("plain_comp preedit flags=%llx mark=%u cursor=%u slot=%lld",
            (unsigned long long)frozen->flags, frozen->markedBytes, frozen->cursor16,
            (long long)imeSlot);
        frozen->readyForRetry = 0u;
        cjgui_win_ime_frozen_free_slot(s, imeSlot);
        return 0;
    }
    int inserted = cjgui_win_plain_text_insert_utf8(s, frozen->resultText, frozen->resultBytes);
    cjgui_win_input_trace("plain_comp result bytes=%u inserted=%d slot=%lld",
        frozen->resultBytes, inserted, (long long)imeSlot);
    if (!inserted) {
        frozen->readyForRetry = 1u;
        s->eventQueueFull = 1u;
        return 0;
    }
    frozen->readyForRetry = 0u;
    cjgui_win_ime_frozen_free_slot(s, imeSlot);
    return 1;
}

int cjgui_win_enqueue_windows_navigation(CjguiWindowsRendererSession *s, const char *intent,
    int64_t frozenModifiers) {
    if (!s || !intent || !s->ownedTextSessionEnabled || !s->ownedTextSessionBindingEpoch ||
        GetFocus() != s->hwnd) return 0;
    if (source_install_gate_holds_input(s)) {
        return defer_input(s, 1u, intent, (uint32_t)strlen(intent), NULL, 0u,
            frozenModifiers, 1u, 0u, 0u, 0u);
    }
    if (s->navBarrierArmed && !s->navReplayActive && nav_intent_is_delete(intent)) {
        return nav_barrier_hold_delete(s, intent, frozenModifiers);
    }
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, s->ownedTextSessionNodeId);
    if (!node || node->node.resourceId != s->ownedTextSessionResourceId ||
        node->node.nodeKind != s->ownedTextSessionNodeKind) return 0;
    CjguiInternalRendererEvent event;
    memset(&event, 0, sizeof(event));
    /* Primary Windows chords use the existing normalized command wire.
       The Cangjie declaration still resolves target, availability and scope;
       native never performs undo/save or stores an application command table. */
    event.kind = strncmp(intent, "shortcut:", 9u) == 0 ? 34u : 35u;
    event.nodeId = s->ownedTextSessionNodeId;
    event.projectionVersion = s->sceneVersion;
    event.resourceId = s->ownedTextSessionResourceId;
    event.nodeKind = s->ownedTextSessionNodeKind;
    event.bindingEpoch = s->ownedTextSessionBindingEpoch;
    event.modifierFlags = frozenModifiers;
    if (!cjgui_win_push_event_payload(s, &event, intent, (uint32_t)strlen(intent))) return 0;
    if (nav_intent_is_movement(intent)) {
        s->navBarrierArmed = 1u;
        s->navBarrierEpoch += 1u;
    }
    return 1;
}

static int nav_intent_is_movement(const char *intent) {
    if (!intent) return 0;
    return strcmp(intent, "left") == 0 || strcmp(intent, "right") == 0 ||
        strcmp(intent, "up") == 0 || strcmp(intent, "down") == 0 ||
        strcmp(intent, "home") == 0 || strcmp(intent, "end") == 0;
}

static int nav_intent_is_delete(const char *intent) {
    if (!intent) return 0;
    return strcmp(intent, "deleteBackward") == 0 || strcmp(intent, "deleteForward") == 0;
}

static int nav_barrier_hold_char(CjguiWindowsRendererSession *s,
    const char *insert, uint32_t insertLength, int64_t frozenModifiers) {
    if (!s || !insert) return 0;
    if (s->navHoldCount >= CJGUI_WINDOWS_NAV_HOLD_CAPACITY ||
        s->navHoldBytes + insertLength > CJGUI_WINDOWS_NAV_HOLD_BYTES) {
        s->deferredDrops += 1u;
        if (!cjgui_win_stash_recovery(s, CJGUI_WINDOWS_RECOVERY_OVERFLOW,
                CJGUI_WINDOWS_INSTALL_OUTCOME_NONE, s->deferredNextId,
                s->ownedTextSessionBindingEpoch, 0u, 0u, insert, insertLength,
                NULL, 0u, frozenModifiers, 1u, 0u, 0u, 0u)) {
            s->eventQueueFull = 1u;
            return 0;
        }
        return 1;
    }
    char *copy = cjgui_win_duplicate_utf8_bytes(insert, insertLength);
    if (!copy) {
        s->deferredDrops += 1u;
        s->eventQueueFull = 1u;
        return 0;
    }
    uint32_t slot = (s->navHoldHead + s->navHoldCount) % CJGUI_WINDOWS_NAV_HOLD_CAPACITY;
    s->navHold[slot].isDelete = 0u;
    s->navHold[slot].bytes = copy;
    s->navHold[slot].length = insertLength;
    s->navHold[slot].modifiers = frozenModifiers;
    s->navHold[slot].inputId = s->deferredNextId ? s->deferredNextId : 1u;
    s->deferredNextId = s->navHold[slot].inputId + 1u;
    if (!s->deferredNextId) s->deferredNextId = 1u;
    s->navHold[slot].bindingEpoch = s->ownedTextSessionBindingEpoch;
    s->navHold[slot].requestId = s->sourceInstallRequestId;
    s->navHoldCount += 1u;
    s->navHoldBytes += insertLength;
    return 1;
}

static int nav_barrier_hold_delete(CjguiWindowsRendererSession *s,
    const char *intent, int64_t frozenModifiers) {
    if (!s || !intent) return 0;
    uint32_t intentLength = (uint32_t)strlen(intent);
    if (s->navHoldCount >= CJGUI_WINDOWS_NAV_HOLD_CAPACITY ||
        s->navHoldBytes + intentLength > CJGUI_WINDOWS_NAV_HOLD_BYTES) {
        s->deferredDrops += 1u;
        if (!cjgui_win_stash_recovery(s, CJGUI_WINDOWS_RECOVERY_OVERFLOW,
                CJGUI_WINDOWS_INSTALL_OUTCOME_NONE, s->deferredNextId,
                s->ownedTextSessionBindingEpoch, 0u, 1u, intent, intentLength,
                NULL, 0u, frozenModifiers, 1u, 0u, 0u, 0u)) {
            s->eventQueueFull = 1u;
            return 0;
        }
        return 1;
    }
    char *copy = cjgui_win_duplicate_utf8_bytes(intent, intentLength);
    if (!copy) {
        s->deferredDrops += 1u;
        s->eventQueueFull = 1u;
        return 0;
    }
    uint32_t slot = (s->navHoldHead + s->navHoldCount) % CJGUI_WINDOWS_NAV_HOLD_CAPACITY;
    s->navHold[slot].isDelete = 1u;
    s->navHold[slot].bytes = copy;
    s->navHold[slot].length = intentLength;
    s->navHold[slot].modifiers = frozenModifiers;
    s->navHold[slot].inputId = s->deferredNextId ? s->deferredNextId : 1u;
    s->deferredNextId = s->navHold[slot].inputId + 1u;
    if (!s->deferredNextId) s->deferredNextId = 1u;
    s->navHold[slot].bindingEpoch = s->ownedTextSessionBindingEpoch;
    s->navHold[slot].requestId = s->sourceInstallRequestId;
    s->navHoldCount += 1u;
    s->navHoldBytes += intentLength;
    return 1;
}

int cjgui_win_nav_barrier_release(CjguiWindowsRendererSession *s, int replay) {
    if (!s || !s->navBarrierArmed) return 1;
    uint64_t barrier = s->navBarrierEpoch;
    while (s->navHoldCount) {
        uint32_t slot = s->navHoldHead % CJGUI_WINDOWS_NAV_HOLD_CAPACITY;
        if (replay) {
            s->navReplayActive = 1u;
            int delivered = s->navHold[slot].isDelete
                ? cjgui_win_enqueue_windows_navigation(s, s->navHold[slot].bytes,
                    s->navHold[slot].modifiers)
                : cjgui_win_queue_owned_range_replace(s, s->navHold[slot].bytes,
                    s->navHold[slot].length, s->navHold[slot].modifiers, 1u);
            s->navReplayActive = 0u;
            if (!delivered) { s->eventQueueFull = 1u; return 0; }
        }
        s->navHoldBytes -= s->navHold[slot].length;
        free(s->navHold[slot].bytes);
        memset(&s->navHold[slot], 0, sizeof(s->navHold[slot]));
        s->navHoldHead = (s->navHoldHead + 1u) % CJGUI_WINDOWS_NAV_HOLD_CAPACITY;
        s->navHoldCount -= 1u;
        if (replay && s->navBarrierEpoch != barrier) return 1;
    }
    s->navBarrierArmed = 0u;
    return 1;
}

static int read_imm_utf8(HIMC context, DWORD index, char **outText,
    uint32_t *outBytes, uint32_t *outUnits) {
    if (!context || !outText || !outBytes || !outUnits) return 0;
    *outText = NULL;
    *outBytes = 0u;
    *outUnits = 0u;
    LONG wideBytes = ImmGetCompositionStringW(context, index, NULL, 0u);
    if (wideBytes < 0 || (wideBytes % (LONG)sizeof(WCHAR)) != 0 ||
        (uint64_t)wideBytes > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY * sizeof(WCHAR))
        return 0;
    uint32_t units = (uint32_t)(wideBytes / (LONG)sizeof(WCHAR));
    WCHAR *wide = units ? (WCHAR *)malloc((size_t)wideBytes) : NULL;
    if (units && !wide) return 0;
    if (units && ImmGetCompositionStringW(context, index, wide, (DWORD)wideBytes) != wideBytes) {
        free(wide);
        return 0;
    }
    int bytes = units ? WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS,
        wide, (int)units, NULL, 0, NULL, NULL) : 0;
    if (bytes < 0 || (uint32_t)bytes > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY) {
        free(wide);
        return 0;
    }
    char *utf8 = (char *)malloc((size_t)bytes + 1u);
    if (!utf8) {
        free(wide);
        return 0;
    }
    if (bytes && WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS,
        wide, (int)units, utf8, bytes, NULL, NULL) != bytes) {
        free(wide);
        free(utf8);
        return 0;
    }
    utf8[bytes] = '\0';
    free(wide);
    *outText = utf8;
    *outBytes = (uint32_t)bytes;
    *outUnits = units;
    return 1;
}

static int begin_windows_composition(CjguiWindowsRendererSession *s) {
    if (!s || !s->ownedTextSessionEnabled || !s->ownedTextSessionBindingEpoch ||
        s->compositionState != WINDOWS_COMPOSITION_IDLE || s->compositionGate != WINDOWS_COMPOSITION_GATE_OPEN)
        return 0;
    if (source_install_gate_holds_input(s)) return 0;
    if (s->eventCount >= CJGUI_WINDOWS_EVENT_CAPACITY - 1u ||
        s->eventTextBytes > CJGUI_WINDOWS_EVENT_TEXT_BUDGET - CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY) {
        s->eventQueueFull = 1u;
        return 0;
    }
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, s->ownedTextSessionNodeId);
    if (!node || node->node.resourceId != s->ownedTextSessionResourceId ||
        node->node.nodeKind != s->ownedTextSessionNodeKind ||
        windows_validate_active_text(s, s->ownedTextSessionNodeId,
            s->ownedTextSessionResourceId, s->ownedTextSessionNodeKind,
            s->sceneVersion, node->value ? node->value : "", NULL) != CJGUI_INTERNAL_RENDERER_OK)
        return 0;
    size_t length = strlen(node->value ? node->value : "");
    char *base = cjgui_win_duplicate_utf8_bytes(node->value ? node->value : "", length);
    uint64_t compositionId = cjgui_win_next_positive_counter(&cjgui_win_g_nextCompositionId);
    if (!base || !compositionId) {
        free(base);
        return 0;
    }
    if (s->selectionEnd16 < s->selectionStart16) {
        free(base);
        return 0;
    }
    s->compositionBaseUtf8 = base;
    s->compositionExpectedOwnerUtf8 = NULL;
    s->activeCompositionId = compositionId;
    s->compositionBindingEpoch = s->ownedTextSessionBindingEpoch;
    s->compositionSceneVersion = s->sceneVersion;
    s->compositionNodeId = s->ownedTextSessionNodeId;
    s->compositionResourceId = s->ownedTextSessionResourceId;
    s->compositionNodeKind = s->ownedTextSessionNodeKind;
    s->compositionReplacementStart16 = s->selectionStart16;
    s->compositionReplacementLength16 = s->selectionEnd16 - s->selectionStart16;
    s->compositionState = WINDOWS_COMPOSITION_MARKED;
    s->compositionGate = WINDOWS_COMPOSITION_GATE_OPEN;
    s->compositionTerminalReserved = 1u;
    s->compositionTerminalPhase = 0u;
    s->compositionActive = 1u;
    s->pendingHighSurrogate = 0u;
    s->pendingHighSurrogateBindingEpoch = 0u;
    return 1;
}

static int queue_windows_composition_update(CjguiWindowsRendererSession *s,
    const char *text, uint32_t textBytes, uint32_t cursor16) {
    if (!s || !text || s->compositionGate != WINDOWS_COMPOSITION_GATE_OPEN) return 0;
    if (s->compositionState == WINDOWS_COMPOSITION_IDLE && !begin_windows_composition(s)) return 0;
    if (s->compositionState != WINDOWS_COMPOSITION_MARKED) return 0;
    uint32_t markedLength16 = 0u;
    if (!cjgui_win_utf16_length(text, &markedLength16)) return 0;
    if (cursor16 > markedLength16) cursor16 = markedLength16;
    CjguiInternalRendererEvent event;
    memset(&event, 0, sizeof(event));
    event.kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION;
    event.nodeId = s->compositionNodeId;
    event.projectionVersion = s->compositionSceneVersion;
    event.resourceId = s->compositionResourceId;
    event.nodeKind = s->compositionNodeKind;
    event.compositionPhase = CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_UPDATE;
    event.compositionId = s->activeCompositionId;
    event.bindingEpoch = s->compositionBindingEpoch;
    event.replacementStart16 = s->compositionReplacementStart16;
    event.replacementLength16 = s->compositionReplacementLength16;
    event.markedStart16 = s->compositionReplacementStart16;
    event.markedLength16 = markedLength16;
    event.selectionStart = cursor16;
    event.selectionEnd = cursor16;
    if (!cjgui_win_push_event_payload_internal(s, &event, text, textBytes, 0)) {
        s->compositionGate = WINDOWS_COMPOSITION_GATE_RECOVERING;
        return 0;
    }
    return 1;
}

static int queue_windows_composition_terminal(CjguiWindowsRendererSession *s,
    uint32_t phase, const char *text, uint32_t textBytes) {
    if (!s || s->compositionState != WINDOWS_COMPOSITION_MARKED ||
        (phase != CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT &&
         phase != CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_CANCEL)) return 0;
    CjguiInternalRendererEvent event;
    memset(&event, 0, sizeof(event));
    event.kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION;
    event.nodeId = s->compositionNodeId;
    event.projectionVersion = s->compositionSceneVersion;
    event.resourceId = s->compositionResourceId;
    event.nodeKind = s->compositionNodeKind;
    event.compositionPhase = phase;
    event.compositionId = s->activeCompositionId;
    event.bindingEpoch = s->compositionBindingEpoch;
    event.replacementStart16 = s->compositionReplacementStart16;
    event.replacementLength16 = s->compositionReplacementLength16;
    event.markedStart16 = -1;
    event.markedLength16 = 0;
    if (phase == CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT && text) {
        uint32_t expectedLength = 0u;
        if (!replace_utf8_range16(s->compositionBaseUtf8,
            s->compositionReplacementStart16,
            s->compositionReplacementStart16 + s->compositionReplacementLength16,
            text, textBytes, &s->compositionExpectedOwnerUtf8, &expectedLength))
            return 0;
    } else if (phase == CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_CANCEL) {
        s->compositionExpectedOwnerUtf8 = cjgui_win_duplicate_utf8_bytes(s->compositionBaseUtf8,
            strlen(s->compositionBaseUtf8));
        if (!s->compositionExpectedOwnerUtf8) return 0;
    }
    if (!cjgui_win_push_event_payload_internal(s, &event, text, textBytes, 1)) {
        free(s->compositionExpectedOwnerUtf8);
        s->compositionExpectedOwnerUtf8 = NULL;
        s->compositionGate = WINDOWS_COMPOSITION_GATE_RECOVERING;
        s->eventQueueFull = 1u;
        return 0;
    }
    s->compositionTerminalPhase = phase;
    s->compositionState = WINDOWS_COMPOSITION_TERMINAL_QUEUED;
    s->compositionGate = WINDOWS_COMPOSITION_GATE_RETIRING;
    return 1;
}

void cjgui_win_clear_pending_ime_successor(CjguiWindowsRendererSession *s) {
    free(s->pendingImeSuccessorUtf8);
    s->pendingImeSuccessorUtf8 = NULL;
    s->pendingImeSuccessorBytes = 0u;
    s->pendingImeSuccessorCursor16 = 0u;
    s->pendingImeSuccessorPresent = 0u;
    s->pendingImeSuccessorReady = 0u;
    s->pendingImeSuccessorInputId = 0u;
    s->pendingImeSuccessorBindingEpoch = 0u;
    s->pendingImeSuccessorRequestId = 0u;
    s->pendingImeSuccessorCompositionId = 0u;
    s->pendingImeSuccessorNodeId = 0u;
    s->pendingImeSuccessorResourceId = -1;
    s->pendingImeSuccessorNodeKind = 0u;
    s->pendingImeSuccessorDeliveryCompositionId = 0u;
}

int cjgui_win_recover_pending_ime_successor(CjguiWindowsRendererSession *s,
    uint32_t outcome) {
    if (!s->pendingImeSuccessorPresent) return 1;
    /* Only the not-yet-delivered marked update transfers here. Its preceding
       commit is already queued; never package that commit for replay again.
       kind 2 / UPDATE is the existing captured composition-update record. */
    if (!cjgui_win_stash_recovery(s, CJGUI_WINDOWS_RECOVERY_GATE_OUTCOME, outcome,
        s->pendingImeSuccessorInputId, s->pendingImeSuccessorBindingEpoch,
        s->pendingImeSuccessorRequestId, 2u, s->pendingImeSuccessorUtf8,
        s->pendingImeSuccessorBytes, NULL, 0u, 0, 1u,
        s->pendingImeSuccessorCompositionId,
        CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_UPDATE,
        s->pendingImeSuccessorCursor16)) return 0;
    cjgui_win_clear_pending_ime_successor(s);
    return 1;
}

static int remember_ime_successor(CjguiWindowsRendererSession *s,
    const char *text, uint32_t textBytes, uint32_t cursor16,
    uint64_t inputId, uint64_t bindingEpoch, uint64_t requestId,
    uint64_t compositionId) {
    if (!s || !text) return 0;
    char *copy = cjgui_win_duplicate_utf8_bytes(text, textBytes);
    if (!copy) { s->eventQueueFull = 1u; return 0; }
    free(s->pendingImeSuccessorUtf8);
    s->pendingImeSuccessorUtf8 = copy;
    s->pendingImeSuccessorBytes = textBytes;
    s->pendingImeSuccessorCursor16 = cursor16;
    s->pendingImeSuccessorPresent = 1u;
    s->pendingImeSuccessorInputId = inputId ? inputId : s->deferredNextId++;
    s->pendingImeSuccessorBindingEpoch = bindingEpoch;
    s->pendingImeSuccessorRequestId = requestId;
    s->pendingImeSuccessorCompositionId = compositionId;
    s->pendingImeSuccessorNodeId = s->compositionNodeId;
    s->pendingImeSuccessorResourceId = s->compositionResourceId;
    s->pendingImeSuccessorNodeKind = s->compositionNodeKind;
    s->pendingImeSuccessorDeliveryCompositionId = 0u;
    return 1;
}

int cjgui_win_handle_windows_ime_composition(CjguiWindowsRendererSession *s,
    LPARAM flags, int64_t imeSlot) {
    if (!s || !s->ownedTextSessionEnabled) return 0;
    if (imeSlot < 0 || imeSlot >= (int64_t)CJGUI_WINDOWS_IME_FROZEN_CAPACITY)
        { s->eventQueueFull = 1u; return 0; }
    CjguiWindowsImeFrozen *frozen = &s->imeFrozen[(uint32_t)imeSlot];
    if (!frozen->used || frozen->bindingEpoch != s->ownedTextSessionBindingEpoch)
        { s->eventQueueFull = 1u; return 0; }
    frozen->readyForRetry = 1u;
    int hasResult = (frozen->flags & GCS_RESULTSTR) && !(frozen->handledFlags & GCS_RESULTSTR);
    int hasMarked = (frozen->flags & GCS_COMPSTR) && !(frozen->handledFlags & GCS_COMPSTR);
    if (!source_install_gate_holds_input(s) &&
        s->compositionGate != WINDOWS_COMPOSITION_GATE_OPEN) {
        if (frozen->retryablePressure && s->compositionState == WINDOWS_COMPOSITION_MARKED &&
            frozen->compositionId == s->activeCompositionId &&
            frozen->bindingEpoch == s->compositionBindingEpoch) {
            s->compositionGate = WINDOWS_COMPOSITION_GATE_OPEN;
        } else if (!(s->compositionState == WINDOWS_COMPOSITION_TERMINAL_QUEUED && !hasResult)) {
            return 0;
        }
    }
    int handled = handle_ime_core(s, flags, hasResult, frozen->resultText,
        frozen->resultBytes, 0u, hasMarked, frozen->markedText,
        frozen->markedBytes, frozen->cursor16, frozen);
    if (!handled) {
        frozen->retryablePressure = 1u;
        s->eventQueueFull = 1u;
        return 0;
    }
    cjgui_win_ime_frozen_free_slot(s, imeSlot);
    return 1;
}

void cjgui_win_retry_kept_ime_frozen(CjguiWindowsRendererSession *s) {
    if (!s || !s->imeFrozenCount) return;
    for (uint32_t i = 0u; i < CJGUI_WINDOWS_IME_FROZEN_CAPACITY; ++i) {
        CjguiWindowsImeFrozen *frozen = &s->imeFrozen[i];
        if (!frozen->used || !frozen->readyForRetry) continue;
        if (!s->ownedTextSessionEnabled) {
            if (!cjgui_win_plain_text_composition(s, (int64_t)i)) break;
            continue;
        }
        if (frozen->bindingEpoch != s->ownedTextSessionBindingEpoch) {
            s->imeFreezeMisses += 1u;
            /* 旧来源走恢复接收方，转移失败仍保原件，不给新绑定重放。 */
            if (!cjgui_win_stash_recovery(s, CJGUI_WINDOWS_RECOVERY_GATE_OUTCOME,
                CJGUI_WINDOWS_INSTALL_OUTCOME_CONFLICT, s->deferredNextId,
                frozen->bindingEpoch, 0u, 3u,
                frozen->resultText, frozen->resultBytes,
                frozen->markedText, frozen->markedBytes, 0, 1u,
                frozen->compositionId, 0u, frozen->cursor16)) break;
            s->deferredNextId += 1u;
            uint32_t slot = (s->recoveryHead + s->recoveryCount - 1u) % CJGUI_WINDOWS_RECOVERY_CAPACITY;
            s->recoverySlots[slot].handledParts = (uint32_t)frozen->handledFlags;
            cjgui_win_ime_frozen_free_slot(s, (int64_t)i);
            continue;
        }
        if (!cjgui_win_handle_windows_ime_composition(s, (LPARAM)frozen->flags, (int64_t)i)) break;
    }
}

static int handle_ime_core(CjguiWindowsRendererSession *s, LPARAM flags,
    int hasResult, char *resultText, uint32_t resultBytes, uint32_t resultUnits,
    int hasMarked, char *markedText, uint32_t markedBytes, uint32_t cursor16,
    CjguiWindowsImeFrozen *progress) {
    (void)flags;
    if (source_install_gate_holds_input(s)) {
        uint32_t kind = hasResult ? 3u : 2u;
        const char *bytes = hasResult ? resultText : markedText;
        uint32_t length = hasResult ? resultBytes : markedBytes;
        const char *extra = (hasResult && hasMarked) ? markedText : NULL;
        uint32_t extraLength = (hasResult && hasMarked) ? markedBytes : 0u;
        if (!defer_input(s, kind, bytes ? bytes : "", length, extra,
            extraLength, 0, 1u, s->activeCompositionId,
            hasResult ? CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT
                      : CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_UPDATE,
            cursor16)) return 0;
        if (hasResult) progress->handledFlags |= GCS_RESULTSTR;
        if (hasMarked) progress->handledFlags |= GCS_COMPSTR;
        return 1;
    }
    if (hasResult) {
        if (s->compositionState == WINDOWS_COMPOSITION_IDLE) {
            if (!begin_windows_composition(s)) return 0;
            progress->needsResultUpdate = 1u;
            progress->compositionId = s->activeCompositionId;
        }
        if (progress->needsResultUpdate) {
            if (!queue_windows_composition_update(s, resultText, resultBytes, resultUnits)) return 0;
            progress->needsResultUpdate = 0u;
        }
        if (s->compositionState != WINDOWS_COMPOSITION_MARKED ||
            !queue_windows_composition_terminal(s,
                CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT, resultText, resultBytes))
            return 0;
        progress->handledFlags |= GCS_RESULTSTR;
    }
    if (hasMarked) {
        int accepted = s->compositionState == WINDOWS_COMPOSITION_TERMINAL_QUEUED
            ? remember_ime_successor(s, markedText, markedBytes, cursor16,
                0u, progress->bindingEpoch, s->sourceInstallRequestId,
                progress->compositionId)
            : queue_windows_composition_update(s, markedText, markedBytes, cursor16);
        if (!accepted) return 0;
        progress->handledFlags |= GCS_COMPSTR;
    }
    return 1;
}

void cjgui_win_end_windows_ime_composition(CjguiWindowsRendererSession *s) {
    if (!s || s->compositionState != WINDOWS_COMPOSITION_MARKED) return;
    s->compositionGate = WINDOWS_COMPOSITION_GATE_RETIRING;
    if (!queue_windows_composition_terminal(s,
        CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_CANCEL, "", 0u)) {
        s->compositionGate = WINDOWS_COMPOSITION_GATE_RECOVERING;
        s->eventQueueFull = 1u;
    }
}

void cjgui_win_finish_windows_composition_after_presentation(CjguiWindowsRendererSession *s) {
    if (!s || s->compositionState != WINDOWS_COMPOSITION_TERMINAL_QUEUED ||
        !s->compositionExpectedOwnerUtf8) return;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, s->compositionNodeId);
    if (!node || node->node.resourceId != s->compositionResourceId ||
        node->node.nodeKind != s->compositionNodeKind ||
        strcmp(node->value ? node->value : "", s->compositionExpectedOwnerUtf8) != 0) {
        s->compositionGate = WINDOWS_COMPOSITION_GATE_RECOVERING;
        (void)cjgui_win_recover_pending_ime_successor(s, CJGUI_WINDOWS_INSTALL_OUTCOME_CONFLICT);
        return;
    }
    s->pendingImeSuccessorReady = s->compositionTerminalPhase ==
        CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT && s->pendingImeSuccessorPresent;
    s->compositionActive = 0u;
    s->compositionState = WINDOWS_COMPOSITION_IDLE;
    s->compositionGate = WINDOWS_COMPOSITION_GATE_OPEN;
    s->activeCompositionId = 0u;
    s->compositionBindingEpoch = 0u;
    s->compositionSceneVersion = 0u;
    s->compositionNodeId = 0u;
    s->compositionResourceId = -1;
    s->compositionNodeKind = 0u;
    s->compositionReplacementStart16 = 0u;
    s->compositionReplacementLength16 = 0u;
    s->compositionTerminalPhase = 0u;
    free(s->compositionBaseUtf8);
    s->compositionBaseUtf8 = NULL;
    free(s->compositionExpectedOwnerUtf8);
    s->compositionExpectedOwnerUtf8 = NULL;
}

void cjgui_win_synchronize_owned_proxy_after_presentation(CjguiWindowsRendererSession *s) {
    if (!s || !s->ownedTextSessionEnabled || !s->hwnd ||
        s->compositionState == WINDOWS_COMPOSITION_MARKED) return;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, s->ownedTextSessionNodeId);
    if (!node || node->node.resourceId != s->ownedTextSessionResourceId ||
        node->node.nodeKind != s->ownedTextSessionNodeKind ||
        s->focusedNodeId != s->ownedTextSessionNodeId ||
        s->focusedResourceId != s->ownedTextSessionResourceId ||
        s->focusedNodeKind != s->ownedTextSessionNodeKind) return;
    const char *accepted = node->value ? node->value : "";
    CjguiInternalRendererStatus copyStatus = CJGUI_INTERNAL_RENDERER_OK;
    uint8_t *copy = (uint8_t *)cjgui_win_copy_valid_utf8(accepted,
        CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, NULL, &copyStatus);
    if (!copy) return;
    uint32_t acceptedLength16 = 0u;
    if (!cjgui_win_utf16_length(accepted, &acceptedLength16)) {
        free(copy);
        return;
    }
    if (s->pendingOwnedInputEventCount) {
        /* The local shadow is admitted only if the exact resulting owner bytes
         * were presented. A refusal or external write retires every dependent
         * coordinate before another character can enter the owner session. */
        if (node->node.resourceId != s->pendingOwnedInputResourceId ||
            node->node.nodeKind != s->pendingOwnedInputNodeKind ||
            strcmp(accepted, s->pendingOwnedInputValue ? s->pendingOwnedInputValue : "") != 0)
            s->selectionStart16 = s->selectionEnd16 = acceptedLength16;
        cjgui_win_input_trace("proxy_sync accepted=%.24s pending=%.24s",
            accepted, s->pendingOwnedInputValue ? s->pendingOwnedInputValue : "");
        cjgui_win_clear_pending_owned_input(s);
    }
    if (!s->proxyValueUtf8 || strcmp((const char *)s->proxyValueUtf8, accepted) != 0) {
        free(s->proxyValueUtf8);
        s->proxyValueUtf8 = copy;
        copy = NULL;
    }
    free(copy);
    if (s->selectionEnd16 > acceptedLength16)
        s->selectionStart16 = s->selectionEnd16 = acceptedLength16;
}

void cjgui_win_start_pending_ime_successor(CjguiWindowsRendererSession *s) {
    if (!s || !s->pendingImeSuccessorReady || !s->pendingImeSuccessorPresent) return;
    /* The copied marked update belongs to the captured producer. A later
       valid focus/binding must not lend it authority over another owner. */
    if (!s->ownedTextSessionEnabled ||
        s->ownedTextSessionBindingEpoch != s->pendingImeSuccessorBindingEpoch ||
        s->ownedTextSessionNodeId != s->pendingImeSuccessorNodeId ||
        s->ownedTextSessionResourceId != s->pendingImeSuccessorResourceId ||
        s->ownedTextSessionNodeKind != s->pendingImeSuccessorNodeKind) {
        (void)cjgui_win_recover_pending_ime_successor(s, CJGUI_WINDOWS_INSTALL_OUTCOME_CONFLICT);
        return;
    }
    if (source_install_gate_holds_input(s)) return;
    if (GetFocus() != s->hwnd) return;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, s->ownedTextSessionNodeId);
    if (!node || node->node.resourceId != s->ownedTextSessionResourceId ||
        node->node.nodeKind != s->ownedTextSessionNodeKind ||
        windows_validate_active_text(s, s->ownedTextSessionNodeId,
            s->ownedTextSessionResourceId, s->ownedTextSessionNodeKind,
            s->sceneVersion, node->value ? node->value : "", NULL) != CJGUI_INTERNAL_RENDERER_OK)
        return;
    if (s->compositionState == WINDOWS_COMPOSITION_IDLE) {
        if (!begin_windows_composition(s)) return;
        s->pendingImeSuccessorDeliveryCompositionId = s->activeCompositionId;
    } else if (s->compositionState != WINDOWS_COMPOSITION_MARKED ||
        s->pendingImeSuccessorDeliveryCompositionId == 0u ||
        s->pendingImeSuccessorDeliveryCompositionId != s->activeCompositionId ||
        s->compositionBindingEpoch != s->pendingImeSuccessorBindingEpoch ||
        s->compositionNodeId != s->pendingImeSuccessorNodeId ||
        s->compositionResourceId != s->pendingImeSuccessorResourceId ||
        s->compositionNodeKind != s->pendingImeSuccessorNodeKind) {
        return;
    }
    /* Only this retained delivery may reopen its pressure gate. Do not queue
       a cancel or begin another composition to retry the failed update. */
    if (s->compositionGate == WINDOWS_COMPOSITION_GATE_RECOVERING)
        s->compositionGate = WINDOWS_COMPOSITION_GATE_OPEN;
    if (!queue_windows_composition_update(s, s->pendingImeSuccessorUtf8,
        s->pendingImeSuccessorBytes, s->pendingImeSuccessorCursor16)) {
        return;
    }
    cjgui_win_clear_pending_ime_successor(s);
}

CjguiInternalRendererStatus cjgui_win_restore_composable_selection_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *expectedValue, uint32_t selectionStart,
    uint32_t selectionEnd, uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outSelectionStart || !outSelectionEnd || !expectedValue || selectionEnd < selectionStart)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0u; *outSelectionEnd = 0u;
    CjguiInternalRendererStatus status = windows_validate_active_text(s, nodeId,
        resourceId, nodeKind, sceneVersion, expectedValue, NULL);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    uint32_t length16 = 0u;
    if (!cjgui_win_utf16_length(expectedValue, &length16)) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    if (selectionEnd > length16) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    uint64_t startByte = 0u, endByte = 0u;
    if (!cjgui_win_utf8_offset_for_utf16(expectedValue, selectionStart, &startByte) ||
        !cjgui_win_utf8_offset_for_utf16(expectedValue, selectionEnd, &endByte))
        return CJGUI_INTERNAL_RENDERER_GRAPHEME_BOUNDARY_INVALID;
    uint64_t length = strlen(expectedValue);
    if (!cjgui_win_utf8_grapheme_boundary(expectedValue, length, startByte) ||
        !cjgui_win_utf8_grapheme_boundary(expectedValue, length, endByte))
        return CJGUI_INTERNAL_RENDERER_GRAPHEME_BOUNDARY_INVALID;
    s->selectionStart16 = selectionStart; s->selectionEnd16 = selectionEnd;
    *outSelectionStart = selectionStart; *outSelectionEnd = selectionEnd;
    cjgui_win_nav_barrier_release(s, 1);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_install_owned_source_selection_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint64_t sceneVersion,
    uint64_t bindingEpoch, uint64_t requestId, uint64_t deadlineNs,
    const char *expectedValue, uint32_t selectionStart, uint32_t selectionEnd,
    uint32_t *outSelectionStart, uint32_t *outSelectionEnd, uint8_t *outDeferred) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!expectedValue || !outSelectionStart || !outSelectionEnd || !outDeferred ||
        selectionEnd < selectionStart || !bindingEpoch || !requestId || !deadlineNs)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0u;
    *outSelectionEnd = 0u;
    *outDeferred = 0u;
    cjgui_win_trace(s,"install_check",requestId,sceneVersion,nodeId,bindingEpoch,
        s->sourceInstallPending,s->sceneVersion);
    cjgui_win_trace(s,"install_gate",s->sourceInstallRequestId,s->sourceInstallBindingEpoch,
        s->ownedTextSessionBindingEpoch,s->ownedTextSessionNodeId,s->ownedTextSessionEnabled,
        (uint64_t)s->ownedTextSessionResourceId);

    // A budget that expired while the owner was preparing its accepted turn
    // does not consume the request or touch focus/selection. The same ticket
    // can be retried by the next owner turn.
    uint64_t now = cjgui_internal_renderer_owner_clock_ns();
    if (now >= deadlineNs) {
        *outDeferred = 1u;
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }

    if (!s->sourceInstallPending || s->sourceInstallBindingEpoch != bindingEpoch ||
        s->sourceInstallRequestId != requestId || !s->ownedTextSessionEnabled ||
        s->ownedTextSessionBindingEpoch != bindingEpoch ||
        s->ownedTextSessionNodeId != nodeId || s->ownedTextSessionResourceId != resourceId ||
        s->ownedTextSessionNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;

    CjguiWindowsSceneNode *node = windows_find_accepted_text(s, nodeId, resourceId,
        CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT, sceneVersion, expectedValue);
    if (s->traceEnabled) {
        CjguiWindowsSceneNode *actual=cjgui_win_scene_node_by_id(&s->acceptedScene,nodeId);
        cjgui_win_trace(s,"install_node",actual?(uint64_t)actual->node.resourceId:UINT64_MAX,
            actual?actual->node.nodeKind:UINT32_MAX,actual && actual->value?strlen(actual->value):0u,
            strlen(expectedValue),actual && actual->value?strcmp(actual->value,expectedValue)==0:0u,
            (uint64_t)resourceId);
    }
    if (!node) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (strlen(expectedValue) > 65536u) return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;

    uint32_t length16 = 0u;
    if (!cjgui_win_utf16_length(expectedValue, &length16)) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    if (selectionEnd > length16) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    uint64_t startByte = 0u, endByte = 0u;
    if (!cjgui_win_utf8_offset_for_utf16(expectedValue, selectionStart, &startByte) ||
        !cjgui_win_utf8_offset_for_utf16(expectedValue, selectionEnd, &endByte))
        return CJGUI_INTERNAL_RENDERER_GRAPHEME_BOUNDARY_INVALID;
    uint64_t textBytes = strlen(expectedValue);
    if (!cjgui_win_utf8_grapheme_boundary(expectedValue, textBytes, startByte) ||
        !cjgui_win_utf8_grapheme_boundary(expectedValue, textBytes, endByte))
        return CJGUI_INTERNAL_RENDERER_GRAPHEME_BOUNDARY_INVALID;

    // A minimized or hidden HWND has no usable keyboard focus. The accepted
    // source and ticket are still valid; preserve them for a later owner turn
    // instead of consuming the stale-source attempt budget.
    if (IsIconic(s->hwnd) || !IsWindowVisible(s->hwnd)) {
        *outDeferred = 1u;
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }

    // Focus and proxy are part of this atomic installation. Keep the old range
    // and proxy until SetFocus has succeeded and the exact owner-projected
    // node is still live; install the ticket's proxy together with focus and
    // the non-empty range, restoring everything on any mismatch.
    uint32_t oldStart = s->selectionStart16;
    uint32_t oldEnd = s->selectionEnd16;
    uint8_t *nextProxy = NULL;
    {
        CjguiInternalRendererStatus copyStatus = CJGUI_INTERNAL_RENDERER_OK;
        nextProxy = (uint8_t *)cjgui_win_copy_valid_utf8(expectedValue,
            CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, NULL, &copyStatus);
        if (!nextProxy) return copyStatus;
    }
    SetFocus(s->hwnd);
    if (cjgui_win_find_session(token) != s || s->sceneVersion != sceneVersion ||
        s->ownedTextSessionBindingEpoch != bindingEpoch ||
        !s->sourceInstallPending || s->sourceInstallRequestId != requestId ||
        strcmp(node->value ? node->value : "", expectedValue) != 0) {
        free(nextProxy);
        s->selectionStart16 = oldStart;
        s->selectionEnd16 = oldEnd;
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }

    if (GetFocus() != s->hwnd) {
        free(nextProxy);
        s->selectionStart16 = oldStart;
        s->selectionEnd16 = oldEnd;
        *outDeferred = 1u;
        return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }

    free(s->proxyValueUtf8);
    s->proxyValueUtf8 = nextProxy;
    s->focusedNodeId = nodeId;
    s->focusedResourceId = resourceId;
    s->focusedNodeKind = CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    s->selectionStart16 = selectionStart;
    s->selectionEnd16 = selectionEnd;
    *outSelectionStart = selectionStart;
    *outSelectionEnd = selectionEnd;
    // 同票成功安装进入 provisional：门继续约束后续输入直到 owner 显式结算，
    // 新票由 owner 另行下发。outcome 区分 native 安装成功与 owner 最终结论。
    // 票据 nonce 随成功安装签发，owner 须凭票据结算，防取消与成功混同。
    s->sourceInstallProvisional = 1u;
    s->sourceInstallOutcome = CJGUI_WINDOWS_INSTALL_OUTCOME_INSTALLED;
    s->sourceInstallProvisionalNonce = s->sourceInstallNextNonce + 1u;
    if (s->sourceInstallProvisionalNonce == 0u)
        s->sourceInstallProvisionalNonce = 1u;
    s->sourceInstallNextNonce = s->sourceInstallProvisionalNonce;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_read_composable_selection_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *expectedValue,
    uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!outSelectionStart || !outSelectionEnd) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0u; *outSelectionEnd = 0u;
    CjguiInternalRendererStatus status = windows_validate_active_text(s, nodeId,
        resourceId, nodeKind, sceneVersion, expectedValue, NULL);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    *outSelectionStart = s->selectionStart16; *outSelectionEnd = s->selectionEnd16;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_recover_active_text_proxy_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    const char *acceptedValue, uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!acceptedValue || !outSelectionStart || !outSelectionEnd)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0u; *outSelectionEnd = 0u;
    if (s->compositionActive) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    // 非活跃目标拒绝且不变：恢复只针对当前焦点文本，不碰他人代理与选区。
    if (s->focusedNodeId != nodeId || s->focusedResourceId != resourceId ||
        s->focusedNodeKind != nodeKind)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    if (!node || node->node.resourceId != resourceId || node->node.nodeKind != nodeKind ||
        strcmp(node->value ? node->value : "", acceptedValue) != 0)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiInternalRendererStatus copyStatus = CJGUI_INTERNAL_RENDERER_OK;
    uint8_t *next = (uint8_t *)cjgui_win_copy_valid_utf8(acceptedValue,
        CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY, NULL, &copyStatus);
    if (!next) return copyStatus;
    uint32_t length16 = 0u;
    if (!cjgui_win_utf16_length((const char *)next, &length16)) { free(next); return CJGUI_INTERNAL_RENDERER_INVALID_UTF8; }
    free(s->proxyValueUtf8); s->proxyValueUtf8 = next;
    s->selectionStart16 = s->selectionEnd16 = length16;
    *outSelectionStart = length16; *outSelectionEnd = length16;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_reanchor_composition_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *newBaseText, uint32_t replacementStart16,
    uint32_t replacementLength16, uint32_t *outMechanism, uint32_t *outMarkedStart16,
    uint32_t *outMarkedLength16, uint32_t *outInnerStart16, uint32_t *outInnerEnd16) {
    (void)token; (void)nodeId; (void)resourceId; (void)nodeKind; (void)sceneVersion;
    (void)newBaseText; (void)replacementStart16; (void)replacementLength16;
    if (!outMechanism || !outMarkedStart16 || !outMarkedLength16 || !outInnerStart16 || !outInnerEnd16)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outMechanism = 0u; *outMarkedStart16 = 0u; *outMarkedLength16 = 0u;
    *outInnerStart16 = 0u; *outInnerEnd16 = 0u;
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}

CjguiInternalRendererStatus cjgui_win_arm_composition_reanchor_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    const char *baseText, uint32_t replacementStart16, uint32_t replacementLength16) {
    (void)token; (void)nodeId; (void)resourceId; (void)nodeKind;
    (void)baseText; (void)replacementStart16; (void)replacementLength16;
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}

CjguiInternalRendererStatus cjgui_win_set_composable_owned_text_session_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t bindingEpoch, uint32_t enabled) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (enabled > 1u) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (enabled) {
        if (nodeId == 0u) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        if (bindingEpoch == s->ownedTextSessionBindingEpoch && s->ownedTextSessionEnabled &&
            s->ownedTextSessionNodeId == nodeId &&
            s->ownedTextSessionResourceId == resourceId &&
            s->ownedTextSessionNodeKind == nodeKind)
            return CJGUI_INTERNAL_RENDERER_OK;
        // 与 macOS 同语义：声明只接受并存储，不要求目标已聚焦（焦点在真实输入
        // 路径上另行校验）；旧实现的先决焦点要求会挡住启动期声明。
        if (bindingEpoch < s->ownedTextSessionBindingEpoch)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (s->compositionState == WINDOWS_COMPOSITION_MARKED)
            cjgui_win_end_windows_ime_composition(s);
        cjgui_win_clear_pending_owned_input(s);
        s->pendingHighSurrogate = 0u;
        s->pendingHighSurrogateBindingEpoch = 0u;
        s->ownedTextSessionEnabled = 1u; s->ownedTextSessionNodeId = nodeId;
        s->ownedTextSessionResourceId = resourceId; s->ownedTextSessionNodeKind = nodeKind;
        s->ownedTextSessionBindingEpoch = bindingEpoch;
        cjgui_win_input_trace("session_enable node=%llu res=%lld kind=%u epoch=%llu thread=%lu",
            (unsigned long long)nodeId, (long long)resourceId, nodeKind,
            (unsigned long long)bindingEpoch, (unsigned long)GetCurrentThreadId());
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    // 撤回：同代次或更新的声明生效；旧代次撤回不触碰当前绑定。
    if (bindingEpoch < s->ownedTextSessionBindingEpoch)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (s->compositionState == WINDOWS_COMPOSITION_MARKED)
        cjgui_win_end_windows_ime_composition(s);
    cjgui_win_clear_pending_owned_input(s);
    s->pendingHighSurrogate = 0u;
    s->pendingHighSurrogateBindingEpoch = 0u;
    cjgui_win_input_trace("session_disable epoch=%llu thread=%lu pend=%u",
        (unsigned long long)bindingEpoch, (unsigned long)GetCurrentThreadId(),
        s->pendingOwnedInputEventCount);
    s->ownedTextSessionEnabled = 0u; s->ownedTextSessionNodeId = 0u;
    s->ownedTextSessionResourceId = -1; s->ownedTextSessionNodeKind = 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}
