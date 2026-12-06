/* cjgui_windows_renderer_installed_range.c -- PROTOTYPE generated from cjgui_windows_renderer.c
   Installed range dispatcher, claim/copy/ack/release */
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

static CjguiInternalRendererStatus installed_range_arm_impl(
    uint64_t token, const CjguiInternalInstalledRangeCandidate *candidate); /* forward, L17096 */
static CjguiInternalRendererStatus installed_range_receipt_impl(
    uint64_t token, uint64_t nonce, CjguiInternalInstalledRangeReceipt *receipt); /* forward, L17147 */
static CjguiInternalRendererStatus installed_range_active_receipt_impl(
    uint64_t token, uint64_t nonce, CjguiInternalInstalledRangeReceipt *receipt); /* forward, L17176 */
static CjguiInternalRendererStatus installed_range_activate_impl(
    uint64_t token, uint64_t nonce, uint64_t proxyGeneration, uint64_t selectionRevision); /* forward, L17181 */
static CjguiInternalRendererStatus installed_range_cancel_impl(
    uint64_t token, uint64_t nonce); /* forward, L17193 */
static CjguiInternalRendererStatus claim_last_pumped_range_impl(
    uint64_t token, uint64_t node, int64_t resource, uint64_t binding, uint64_t scene,
    CjguiInternalInstalledRangeIntent *intent); /* forward, L17203 */
static CjguiInternalRendererStatus copy_claimed_range_bytes_impl(
    uint64_t token, uint64_t seq,
    uint8_t *preBody, uint32_t preCapacity,
    uint8_t *replacement, uint32_t replacementCapacity,
    uint8_t *postBody, uint32_t postCapacity); /* forward, L17259 */
static CjguiInternalRendererStatus ack_installed_range_impl(
    uint64_t token, const CjguiInternalInstalledRangeIntent *intent,
    uint32_t accepted, int64_t versionAfter); /* forward, L17282 */
static CjguiInternalRendererStatus release_installed_range_impl(
    uint64_t token, uint64_t document, uint64_t binding); /* forward, L17312 */

typedef struct CjguiWindowsRangeArmCtx {
    uint64_t token;
    CjguiInternalInstalledRangeCandidate candidate;
    uint8_t *sourceText;
} CjguiWindowsRangeArmCtx;

static void cjgui_windows_range_arm_free(void *raw) {
    CjguiWindowsRangeArmCtx *c = (CjguiWindowsRangeArmCtx *)raw;
    if (!c) return;
    free(c->sourceText);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_range_arm_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsRangeArmCtx *c = (CjguiWindowsRangeArmCtx *)raw;
    c->candidate.sourceTextUtf8 = c->sourceText;
    return installed_range_arm_impl(c->token, &c->candidate);
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_arm(
    uint64_t token, const CjguiInternalInstalledRangeCandidate *candidate) {
    if (!candidate) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsRangeArmCtx *ctx =
        (CjguiWindowsRangeArmCtx *)calloc(1u, sizeof(CjguiWindowsRangeArmCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->candidate = *candidate;
    ctx->candidate.sourceTextUtf8 = NULL;
    ctx->sourceText = cjgui_win_dup_bytes(candidate->sourceTextUtf8,
        candidate->sourceTextUtf8Length);
    if (candidate->sourceTextUtf8Length && !ctx->sourceText) {
        free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "range_arm",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_range_arm_proc, ctx,
        cjgui_windows_range_arm_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_range_arm_free(ctx);
    return st;
}

typedef struct CjguiWindowsRangeReceiptCtx {
    uint64_t token;
    uint64_t nonce;
    CjguiInternalInstalledRangeReceipt receipt;
} CjguiWindowsRangeReceiptCtx;

static CjguiInternalRendererStatus cjgui_windows_range_receipt_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsRangeReceiptCtx *c = (CjguiWindowsRangeReceiptCtx *)raw;
    return installed_range_receipt_impl(c->token, c->nonce, &c->receipt);
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_receipt(
    uint64_t token, uint64_t nonce, CjguiInternalInstalledRangeReceipt *receipt) {
    if (!receipt) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsRangeReceiptCtx *ctx =
        (CjguiWindowsRangeReceiptCtx *)calloc(1u, sizeof(CjguiWindowsRangeReceiptCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nonce = nonce;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "range_receipt",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_range_receipt_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *receipt = ctx->receipt;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_range_active_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsRangeReceiptCtx *c = (CjguiWindowsRangeReceiptCtx *)raw;
    return installed_range_active_receipt_impl(c->token, c->nonce, &c->receipt);
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_active_receipt(
    uint64_t token, uint64_t nonce, CjguiInternalInstalledRangeReceipt *receipt) {
    if (!receipt) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsRangeReceiptCtx *ctx =
        (CjguiWindowsRangeReceiptCtx *)calloc(1u, sizeof(CjguiWindowsRangeReceiptCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nonce = nonce;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "range_active",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_range_active_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *receipt = ctx->receipt;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsRangeActivateCtx {
    uint64_t token;
    uint64_t nonce;
    uint64_t proxyGeneration;
    uint64_t selectionRevision;
} CjguiWindowsRangeActivateCtx;

static CjguiInternalRendererStatus cjgui_windows_range_activate_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsRangeActivateCtx *c = (CjguiWindowsRangeActivateCtx *)raw;
    return installed_range_activate_impl(c->token, c->nonce,
        c->proxyGeneration, c->selectionRevision);
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_activate(
    uint64_t token, uint64_t nonce, uint64_t proxyGeneration,
    uint64_t selectionRevision) {
    CjguiWindowsRangeActivateCtx *ctx =
        (CjguiWindowsRangeActivateCtx *)calloc(1u, sizeof(CjguiWindowsRangeActivateCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->nonce = nonce;
    ctx->proxyGeneration = proxyGeneration;
    ctx->selectionRevision = selectionRevision;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "range_activate",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_range_activate_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

static CjguiInternalRendererStatus cjgui_windows_range_cancel_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsU64Ctx *c = (CjguiWindowsU64Ctx *)raw;
    return installed_range_cancel_impl(c->token, c->value);
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_cancel(
    uint64_t token, uint64_t nonce) {
    CjguiWindowsU64Ctx *ctx =
        (CjguiWindowsU64Ctx *)calloc(1u, sizeof(CjguiWindowsU64Ctx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->value = nonce;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "range_cancel",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_range_cancel_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsClaimCtx {
    uint64_t token;
    uint64_t node;
    int64_t resource;
    uint64_t binding;
    uint64_t scene;
    CjguiInternalInstalledRangeIntent intent;
} CjguiWindowsClaimCtx;

static CjguiInternalRendererStatus cjgui_windows_claim_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsClaimCtx *c = (CjguiWindowsClaimCtx *)raw;
    return claim_last_pumped_range_impl(c->token, c->node, c->resource,
        c->binding, c->scene, &c->intent);
}

CjguiInternalRendererStatus cjgui_internal_renderer_claim_last_pumped_range(
    uint64_t token, uint64_t node, int64_t resource, uint64_t binding,
    uint64_t scene, CjguiInternalInstalledRangeIntent *intent) {
    if (!intent) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsClaimCtx *ctx =
        (CjguiWindowsClaimCtx *)calloc(1u, sizeof(CjguiWindowsClaimCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->node = node;
    ctx->resource = resource;
    ctx->binding = binding;
    ctx->scene = scene;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "claim_range",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_claim_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) *intent = ctx->intent;
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

typedef struct CjguiWindowsCopyBytesCtx {
    uint64_t token;
    uint64_t seq;
    uint8_t *preBody;
    uint32_t preCapacity;
    uint8_t *replacement;
    uint32_t replacementCapacity;
    uint8_t *postBody;
    uint32_t postCapacity;
} CjguiWindowsCopyBytesCtx;

static void cjgui_windows_copy_bytes_free(void *raw) {
    CjguiWindowsCopyBytesCtx *c = (CjguiWindowsCopyBytesCtx *)raw;
    if (!c) return;
    free(c->preBody);
    free(c->replacement);
    free(c->postBody);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_copy_bytes_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsCopyBytesCtx *c = (CjguiWindowsCopyBytesCtx *)raw;
    return copy_claimed_range_bytes_impl(c->token, c->seq, c->preBody,
        c->preCapacity, c->replacement, c->replacementCapacity, c->postBody,
        c->postCapacity);
}

CjguiInternalRendererStatus cjgui_internal_renderer_copy_claimed_range_bytes(
    uint64_t token, uint64_t seq,
    uint8_t *preBody, uint32_t preCapacity,
    uint8_t *replacement, uint32_t replacementCapacity,
    uint8_t *postBody, uint32_t postCapacity) {
    CjguiWindowsCopyBytesCtx *ctx =
        (CjguiWindowsCopyBytesCtx *)calloc(1u, sizeof(CjguiWindowsCopyBytesCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->seq = seq;
    ctx->preBody = (uint8_t *)calloc(preCapacity ? preCapacity : 1u, 1u);
    ctx->replacement = (uint8_t *)calloc(replacementCapacity ? replacementCapacity : 1u, 1u);
    ctx->postBody = (uint8_t *)calloc(postCapacity ? postCapacity : 1u, 1u);
    ctx->preCapacity = preCapacity;
    ctx->replacementCapacity = replacementCapacity;
    ctx->postCapacity = postCapacity;
    if (!ctx->preBody || !ctx->replacement || !ctx->postBody) {
        cjgui_windows_copy_bytes_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "copy_bytes",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_copy_bytes_proc, ctx,
        cjgui_windows_copy_bytes_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st == CJGUI_INTERNAL_RENDERER_OK) {
        if (preBody) memcpy(preBody, ctx->preBody, preCapacity);
        if (replacement) memcpy(replacement, ctx->replacement, replacementCapacity);
        if (postBody) memcpy(postBody, ctx->postBody, postCapacity);
    }
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_copy_bytes_free(ctx);
    return st;
}

typedef struct CjguiWindowsAckCtx {
    uint64_t token;
    CjguiInternalInstalledRangeIntent intent;
    uint8_t *preBody;
    uint8_t *replacement;
    uint8_t *postBody;
    uint32_t accepted;
    int64_t versionAfter;
} CjguiWindowsAckCtx;

static void cjgui_windows_ack_free(void *raw) {
    CjguiWindowsAckCtx *c = (CjguiWindowsAckCtx *)raw;
    if (!c) return;
    free(c->preBody);
    free(c->replacement);
    free(c->postBody);
    free(c);
}

static CjguiInternalRendererStatus cjgui_windows_ack_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsAckCtx *c = (CjguiWindowsAckCtx *)raw;
    c->intent.preBodyUtf8 = c->preBody;
    c->intent.replacementUtf8 = c->replacement;
    c->intent.postBodyUtf8 = c->postBody;
    return ack_installed_range_impl(c->token, &c->intent, c->accepted,
        c->versionAfter);
}

CjguiInternalRendererStatus cjgui_internal_renderer_ack_installed_range(
    uint64_t token, const CjguiInternalInstalledRangeIntent *intent,
    uint32_t accepted, int64_t versionAfter) {
    if (!intent) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiWindowsAckCtx *ctx =
        (CjguiWindowsAckCtx *)calloc(1u, sizeof(CjguiWindowsAckCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->intent = *intent;
    ctx->intent.preBodyUtf8 = NULL;
    ctx->intent.replacementUtf8 = NULL;
    ctx->intent.postBodyUtf8 = NULL;
    ctx->preBody = cjgui_win_dup_bytes(intent->preBodyUtf8,
        intent->preBodyUtf8Length);
    ctx->replacement = cjgui_win_dup_bytes(intent->replacementUtf8,
        intent->replacementUtf8Length);
    ctx->postBody = cjgui_win_dup_bytes(intent->postBodyUtf8,
        intent->postBodyUtf8Length);
    if ((intent->preBodyUtf8Length && !ctx->preBody) ||
        (intent->replacementUtf8Length && !ctx->replacement) ||
        (intent->postBodyUtf8Length && !ctx->postBody)) {
        cjgui_windows_ack_free(ctx);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    ctx->accepted = accepted;
    ctx->versionAfter = versionAfter;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "ack_range",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_ack_proc, ctx,
        cjgui_windows_ack_free, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT)
        cjgui_windows_ack_free(ctx);
    return st;
}

typedef struct CjguiWindowsReleaseRangeCtx {
    uint64_t token;
    uint64_t document;
    uint64_t binding;
} CjguiWindowsReleaseRangeCtx;

static CjguiInternalRendererStatus cjgui_windows_release_range_proc(
    CjguiWindowsRendererSession *s, void *raw) {
    (void)s;
    CjguiWindowsReleaseRangeCtx *c = (CjguiWindowsReleaseRangeCtx *)raw;
    return release_installed_range_impl(c->token, c->document, c->binding);
}

CjguiInternalRendererStatus cjgui_internal_renderer_release_installed_range(
    uint64_t token, uint64_t document, uint64_t binding) {
    CjguiWindowsReleaseRangeCtx *ctx =
        (CjguiWindowsReleaseRangeCtx *)calloc(1u, sizeof(CjguiWindowsReleaseRangeCtx));
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ctx->token = token;
    ctx->document = document;
    ctx->binding = binding;
    uint64_t cmdId = 0u;
    CjguiInternalRendererStatus st = cjgui_win_dispatch_sync(token, "release_range",
        CJGUI_WINDOWS_CMD_GENERIC, cjgui_windows_release_range_proc, ctx,
        cjgui_win_free_ctx, CJGUI_WINDOWS_CMD_TIMEOUT_MS, &cmdId);
    if (st != CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT &&
        st != CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT) free(ctx);
    return st;
}

char *cjgui_win_duplicate_utf8_bytes(const char *text, size_t length) {
    char *copy = (char *)malloc(length + 1u);
    if (!copy) return NULL;
    if (length) memcpy(copy, text, length);
    copy[length] = '\0';
    return copy;
}
static void range_claims_clear(CjguiWindowsRendererSession *s) {
    for (uint32_t i = s->rangeClaimHead; i != s->rangeClaimTail; ++i) {
        CjguiWindowsRangeClaimEntry *entry = &s->rangeClaims[i % CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY];
        free(entry->preBody);
        free(entry->replacement);
        free(entry->postBody);
        memset(entry, 0, sizeof(*entry));
    }
    s->rangeClaimHead = 0u;
    s->rangeClaimTail = 0u;
}

void cjgui_win_range_disarm(CjguiWindowsRendererSession *s) {
    range_claims_clear(s);
    free(s->rangeBasisText);
    free(s->rangeChainBody);
    s->rangeBasisText = NULL;
    s->rangeChainBody = NULL;
    s->rangeBasisTextLength = 0u;
    s->rangeChainBodyLength = 0u;
    s->rangeArmed = 0;
    s->rangeClosed = 0;
    s->rangeNonce = 0u;
    s->rangeNextSeq = 0u;
    s->rangePrevSeq = 0u;
    s->rangeAcceptedSeq = 0u;
    s->rangeAcceptedVersion = 0;
    s->rangeAcceptedSourceEnd = 0u;
}

static CjguiInternalRendererStatus installed_range_arm_impl(
    uint64_t token, const CjguiInternalInstalledRangeCandidate *candidate) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!candidate || candidate->nonce == 0u || candidate->bindingEpoch == 0u ||
        !candidate->sourceTextUtf8) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (candidate->sourceTextUtf8Length > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    cjgui_win_range_disarm(s);
    char *basisCopy = cjgui_win_duplicate_utf8_bytes((const char *)candidate->sourceTextUtf8,
        (size_t)candidate->sourceTextUtf8Length);
    char *bodyCopy = cjgui_win_duplicate_utf8_bytes((const char *)candidate->sourceTextUtf8,
        (size_t)candidate->sourceTextUtf8Length);
    if (!basisCopy || !bodyCopy) {
        free(basisCopy);
        free(bodyCopy);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    s->rangeArmed = 1;
    s->rangeClosed = 0;
    s->rangeNonce = candidate->nonce;
    s->rangeGeneration = candidate->rendererSessionGeneration
        ? candidate->rendererSessionGeneration : s->sessionGeneration;
    s->rangeWindowToken = candidate->windowInstanceToken;
    s->rangeBindingEpoch = candidate->bindingEpoch;
    s->rangeContextEpoch = candidate->contextEpoch;
    s->rangeMirrorRevision = candidate->mirrorRevision;
    s->rangeOwnerVersion = candidate->ownerVersion;
    s->rangeSceneVersion = candidate->installedSceneVersion;
    s->rangeNodeId = candidate->nodeId;
    s->rangeResourceId = candidate->resourceId;
    s->rangeSourceStart = candidate->sourceStartByte;
    s->rangeSourceEnd = candidate->sourceEndByte;
    s->rangeBasisText = basisCopy;
    s->rangeBasisTextLength = candidate->sourceTextUtf8Length;
    s->rangeChainBody = bodyCopy;
    s->rangeChainBodyLength = candidate->sourceTextUtf8Length;
    s->rangeProxyGeneration = s->rangeProxyGeneration + 1u;
    if (s->rangeProxyGeneration == 0u) s->rangeProxyGeneration = 1u;
    s->rangeSelectionRevision = s->rangeSelectionRevision + 1u;
    s->rangeSelectionStart16 = s->selectionStart16;
    s->rangeSelectionEnd16 = s->selectionEnd16;
    s->rangeAcceptedSeq = 0u;
    s->rangeAcceptedVersion = candidate->ownerVersion;
    s->rangeAcceptedSourceEnd = candidate->sourceEndByte;
    s->rangeNextSeq = 0u;
    s->rangePrevSeq = 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus installed_range_receipt_impl(
    uint64_t token, uint64_t nonce, CjguiInternalInstalledRangeReceipt *receipt) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!receipt) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!s->rangeArmed || s->rangeNonce != nonce) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    memset(receipt, 0, sizeof(*receipt));
    receipt->nonce = s->rangeNonce;
    receipt->rendererSessionGeneration = s->rangeGeneration;
    receipt->windowInstanceToken = s->rangeWindowToken;
    receipt->bindingEpoch = s->rangeBindingEpoch;
    receipt->contextEpoch = s->rangeContextEpoch;
    receipt->mirrorRevision = s->rangeMirrorRevision;
    receipt->ownerVersion = s->rangeOwnerVersion;
    receipt->installedSceneVersion = s->rangeSceneVersion;
    receipt->nodeId = s->rangeNodeId;
    receipt->resourceId = s->rangeResourceId;
    receipt->sourceStartByte = s->rangeSourceStart;
    receipt->sourceEndByte = s->rangeSourceEnd;
    receipt->proxyGeneration = s->rangeProxyGeneration;
    receipt->selectionRevision = s->rangeSelectionRevision;
    receipt->actualSelectionStart16 = s->selectionStart16;
    receipt->actualSelectionEnd16 = s->selectionEnd16;
    receipt->acceptedSequence = s->rangeAcceptedSeq;
    receipt->acceptedVersion = s->rangeAcceptedVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus installed_range_active_receipt_impl(
    uint64_t token, uint64_t nonce, CjguiInternalInstalledRangeReceipt *receipt) {
    return cjgui_internal_renderer_installed_range_receipt(token, nonce, receipt);
}

static CjguiInternalRendererStatus installed_range_activate_impl(
    uint64_t token, uint64_t nonce, uint64_t proxyGeneration, uint64_t selectionRevision) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!s->rangeArmed || s->rangeNonce != nonce) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (proxyGeneration != 0u && proxyGeneration != s->rangeProxyGeneration)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    (void)selectionRevision;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus installed_range_cancel_impl(
    uint64_t token, uint64_t nonce) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!s->rangeArmed || s->rangeNonce != nonce) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    cjgui_win_range_disarm(s);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus claim_last_pumped_range_impl(
    uint64_t token, uint64_t node, int64_t resource, uint64_t binding, uint64_t scene,
    CjguiInternalInstalledRangeIntent *intent) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!intent) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (s->rangeClaimHead == s->rangeClaimTail) return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    CjguiWindowsRangeClaimEntry *entry =
        &s->rangeClaims[s->rangeClaimHead % CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY];
    if (entry->claimed || node != s->rangeNodeId || resource != s->rangeResourceId ||
        binding != s->rangeBindingEpoch || scene != entry->sceneVersion) {
        /* 队首不是刚泵出的本链事件：不拥有，交回普通路由（不消费）。 */
        return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    }
    memset(intent, 0, sizeof(*intent));
    intent->nonce = s->rangeNonce;
    intent->rendererSessionGeneration = s->rangeGeneration;
    intent->windowInstanceToken = s->rangeWindowToken;
    intent->bindingEpoch = s->rangeBindingEpoch;
    intent->contextEpoch = s->rangeContextEpoch;
    intent->mirrorRevision = s->rangeMirrorRevision;
    intent->ownerVersion = s->rangeOwnerVersion;
    intent->installedSceneVersion = s->rangeSceneVersion;
    intent->nodeId = s->rangeNodeId;
    intent->resourceId = s->rangeResourceId;
    /* Source scope belongs to the ACK observed at capture. Speculative
       preBody may already contain later queued edits; a newer ACK cannot
       retroactively replace this input's provenance. */
    intent->sourceStartByte = entry->observedSourceStartByte;
    intent->sourceEndByte = entry->observedSourceEndByte;
    intent->proxyGeneration = s->rangeProxyGeneration;
    intent->selectionRevision = s->rangeSelectionRevision;
    intent->seq = entry->seq;
    intent->previousSeq = entry->prevSeq;
    intent->observedAckSeq = entry->observedAckSeq;
    intent->observedAckVersion = entry->observedAckVersion;
    intent->wholeChoiceNonce = 0u;
    intent->wholeChoicePreviousSeq = 0u;
    intent->flags = entry->flags;
    intent->rangeStart16 = entry->rangeStart16;
    intent->rangeLength16 = entry->rangeLength16;
    intent->selectionStart16 = entry->selectionStart16;
    intent->selectionEnd16 = entry->selectionEnd16;
    intent->preBodyUtf8 = (const uint8_t *)entry->preBody;
    intent->preBodyUtf8Length = entry->preBodyLength;
    intent->replacementUtf8 = (const uint8_t *)entry->replacement;
    intent->replacementUtf8Length = entry->replacementLength;
    intent->postBodyUtf8 = (const uint8_t *)entry->postBody;
    intent->postBodyUtf8Length = entry->postBodyLength;
    entry->claimed = 1;
    cjgui_win_trace(s,"range_claim",entry->seq,entry->preBodyLength,entry->postBodyLength,
        s->rangeNonce,s->rangeProxyGeneration,s->rangeOwnerVersion);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus copy_claimed_range_bytes_impl(
    uint64_t token, uint64_t seq,
    uint8_t *preBody, uint32_t preCapacity,
    uint8_t *replacement, uint32_t replacementCapacity,
    uint8_t *postBody, uint32_t postCapacity) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (s->rangeClaimHead == s->rangeClaimTail) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiWindowsRangeClaimEntry *entry =
        &s->rangeClaims[s->rangeClaimHead % CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY];
    if (seq != entry->seq) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (preCapacity < entry->preBodyLength ||
        replacementCapacity < entry->replacementLength ||
        postCapacity < entry->postBodyLength) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (entry->preBodyLength) memcpy(preBody, entry->preBody, entry->preBodyLength);
    if (entry->replacementLength) memcpy(replacement, entry->replacement, entry->replacementLength);
    if (entry->postBodyLength) memcpy(postBody, entry->postBody, entry->postBodyLength);
    cjgui_win_trace(s,"range_copy",entry->seq,entry->preBodyLength,entry->postBodyLength,
        entry->replacementLength,s->rangeNonce,entry->flags);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus ack_installed_range_impl(
    uint64_t token, const CjguiInternalInstalledRangeIntent *intent,
    uint32_t accepted, int64_t versionAfter) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!intent) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (s->rangeClaimHead == s->rangeClaimTail) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    CjguiWindowsRangeClaimEntry *entry =
        &s->rangeClaims[s->rangeClaimHead % CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY];
    if (intent->seq != entry->seq || intent->nonce != s->rangeNonce)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    cjgui_win_trace(s,"range_ack",entry->seq,accepted,(uint64_t)versionAfter,
        intent->nonce,intent->proxyGeneration,entry->observedAckSeq);
    if (accepted) {
        s->rangeAcceptedSeq = entry->seq;
        s->rangeAcceptedVersion = versionAfter;
        s->rangeAcceptedSourceEnd = s->rangeSourceStart + (uint64_t)entry->postBodyLength;
    } else {
        /* 拒绝的后缀：链按共享契约关闭，后续捕获带 closed 标记。 */
        s->rangeClosed = 1;
    }
    free(entry->preBody);
    free(entry->replacement);
    free(entry->postBody);
    memset(entry, 0, sizeof(*entry));
    s->rangeClaimHead += 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus release_installed_range_impl(
    uint64_t token, uint64_t document, uint64_t binding) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    CjguiInternalRendererStatus owner = cjgui_win_require_session(s);
    if (owner != CJGUI_INTERNAL_RENDERER_OK) return owner;
    if (!s->rangeArmed) return CJGUI_INTERNAL_RENDERER_OK;
    if (document != 0u && document != s->rangeWindowToken) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (binding != 0u && binding != s->rangeBindingEpoch) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    cjgui_win_range_disarm(s);
    return CJGUI_INTERNAL_RENDERER_OK;
}
