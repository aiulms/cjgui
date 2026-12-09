/* cjgui_windows_renderer_textraster.c -- PROTOTYPE generated from cjgui_windows_renderer.c
   文本预算/租约/航班、样式串解析、DWrite 排版创建、自定义文本渲染器 COM、光栅化 */
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <windowsx.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <dwrite_2.h>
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
#if defined(__SSE2__)
#include <emmintrin.h>
#endif
#include "cjgui_windows_renderer_internal.h"

typedef struct CjguiWindowsTextColorEffect {
    const IUnknownVtbl *lpVtbl;
    volatile LONG refs;
    FLOAT red, green, blue, alpha;
} CjguiWindowsTextColorEffect;
static CjguiWindowsTextColorEffect *create_text_color_effect(const FLOAT color[4]); /* forward, L4579 */
typedef struct CjguiWindowsTextRenderer CjguiWindowsTextRenderer;
typedef struct CjguiWindowsTextRendererVtbl {
    HRESULT (STDMETHODCALLTYPE *QueryInterface)(CjguiWindowsTextRenderer *, REFIID, void **);
    ULONG (STDMETHODCALLTYPE *AddRef)(CjguiWindowsTextRenderer *);
    ULONG (STDMETHODCALLTYPE *Release)(CjguiWindowsTextRenderer *);
    HRESULT (STDMETHODCALLTYPE *IsPixelSnappingDisabled)(CjguiWindowsTextRenderer *, void *, BOOL *);
    HRESULT (STDMETHODCALLTYPE *GetCurrentTransform)(CjguiWindowsTextRenderer *, void *, DWRITE_MATRIX *);
    HRESULT (STDMETHODCALLTYPE *GetPixelsPerDip)(CjguiWindowsTextRenderer *, void *, FLOAT *);
    HRESULT (STDMETHODCALLTYPE *DrawGlyphRun)(CjguiWindowsTextRenderer *, void *, FLOAT, FLOAT,
        DWRITE_MEASURING_MODE, const DWRITE_GLYPH_RUN *, const DWRITE_GLYPH_RUN_DESCRIPTION *, IUnknown *);
    HRESULT (STDMETHODCALLTYPE *DrawUnderline)(CjguiWindowsTextRenderer *, void *, FLOAT, FLOAT,
        const DWRITE_UNDERLINE *, IUnknown *);
    HRESULT (STDMETHODCALLTYPE *DrawStrikethrough)(CjguiWindowsTextRenderer *, void *, FLOAT, FLOAT,
        const DWRITE_STRIKETHROUGH *, IUnknown *);
    HRESULT (STDMETHODCALLTYPE *DrawInlineObject)(CjguiWindowsTextRenderer *, void *, FLOAT, FLOAT,
        IDWriteInlineObject *, BOOL, BOOL, IUnknown *);
} CjguiWindowsTextRendererVtbl;

struct CjguiWindowsTextRenderer {
    const CjguiWindowsTextRendererVtbl *lpVtbl;
    ULONG refs;
    uint8_t *pixels;
    CjguiWindowsRendererSession *session;
    IDWriteFactory *factory;
    IDWriteFactory2 *grayFactory;
    UINT width;
    UINT height;
    uint64_t nonzero[CJGUI_WINDOWS_TEXT_RASTER_MAX_SLICES];
    uint8_t sliced;
    FLOAT pixelsPerDip;
    FLOAT rasterOriginX, rasterOriginY;
    FLOAT defaultRed, defaultGreen, defaultBlue, defaultAlpha;
    HRESULT failure;
    int budgetRejected;
    uint8_t clipGlyphRuns;
    uint8_t stopBelowBand;
    uint8_t stoppedBelowBand;
    struct {
        IDWriteFontFace *face;
        DWRITE_FONT_METRICS1 metrics;
    } fontBounds[8];
    UINT fontBoundsCount;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    CjguiWindowsSceneContractTextDiagnostic diagnostic;
#endif
};


int cjgui_win_text_budget_reserve_scratch(CjguiWindowsRendererSession *s, uint64_t bytes) {
    if (!s || bytes > CJGUI_WINDOWS_TEXT_SESSION_SCRATCH_CAPACITY ||
        s->textScratchBytesInUse > CJGUI_WINDOWS_TEXT_SESSION_SCRATCH_CAPACITY - bytes ||
        s->textTextureBytesInUse > CJGUI_WINDOWS_TEXT_SESSION_TEXTURE_CAPACITY ||
        s->textTextureBytesInUse + s->textScratchBytesInUse >
            CJGUI_WINDOWS_TEXT_SESSION_TEXTURE_CAPACITY + CJGUI_WINDOWS_TEXT_SESSION_SCRATCH_CAPACITY - bytes)
        return 0;
    s->textScratchBytesInUse += bytes;
    return 1;
}

void cjgui_win_text_budget_release_scratch(CjguiWindowsRendererSession *s, uint64_t bytes) {
    if (!s) return;
    s->textScratchBytesInUse = s->textScratchBytesInUse >= bytes
        ? s->textScratchBytesInUse - bytes : 0u;
}

/* Only the render owner borrows these buffers. They are distinct so a
   synchronous DWrite glyph callback can run while the raster is borrowed. */
static uint8_t *grow_text_scratch(CjguiWindowsRendererSession *s, uint8_t **buffer,
    size_t *capacity, size_t bytes, int *outBudgetRejected) {
    if (bytes <= *capacity) return *buffer;
    uint64_t delta = (uint64_t)(bytes - *capacity);
    if (!cjgui_win_text_budget_reserve_scratch(s, delta)) {
        *outBudgetRejected = 1;
        return NULL;
    }
    uint8_t *grown = (uint8_t *)realloc(*buffer, bytes);
    if (!grown) {
        cjgui_win_text_budget_release_scratch(s, delta);
        return NULL;
    }
    *buffer = grown;
    *capacity = bytes;
    return grown;
}

void cjgui_win_release_text_raster_scratch(CjguiWindowsRendererSession *s) {
    if (s->grayTextFactory) IDWriteFactory2_Release(s->grayTextFactory);
    s->grayTextFactory = NULL;
    s->grayTextFactoryQueried = 0u;
    cjgui_win_text_budget_release_scratch(s, (uint64_t)s->textRasterScratchCapacity);
    cjgui_win_text_budget_release_scratch(s, (uint64_t)s->textGlyphScratchCapacity);
    free(s->textRasterScratch);
    s->textRasterScratch = NULL;
    s->textRasterScratchCapacity = 0u;
    free(s->textGlyphScratch);
    s->textGlyphScratch = NULL;
    s->textGlyphScratchCapacity = 0u;
}

static int text_budget_reserve_texture(CjguiWindowsRendererSession *s, uint64_t bytes) {
    if (!s || bytes > CJGUI_WINDOWS_TEXT_SESSION_TEXTURE_CAPACITY ||
        s->textTextureBytesInUse > CJGUI_WINDOWS_TEXT_SESSION_TEXTURE_CAPACITY - bytes ||
        s->textScratchBytesInUse > CJGUI_WINDOWS_TEXT_SESSION_SCRATCH_CAPACITY ||
        s->textTextureBytesInUse + s->textScratchBytesInUse >
            CJGUI_WINDOWS_TEXT_SESSION_TEXTURE_CAPACITY + CJGUI_WINDOWS_TEXT_SESSION_SCRATCH_CAPACITY - bytes)
        return 0;
    s->textTextureBytesInUse += bytes;
    if (s->textTextureBytesInUse > s->textTexturePeakBytes)
        s->textTexturePeakBytes = s->textTextureBytesInUse;
    return 1;
}

static void text_budget_release_texture(CjguiWindowsRendererSession *s, uint64_t bytes) {
    if (!s) return;
    s->textTextureBytesInUse = s->textTextureBytesInUse >= bytes
        ? s->textTextureBytesInUse - bytes : 0u;
}

int cjgui_win_retain_text_texture_lease(CjguiWindowsTextTextureLease *lease) {
    if (!lease || lease->refs == UINT32_MAX) return 0;
    ++lease->refs;
    return 1;
}

void cjgui_win_release_text_texture_lease(CjguiWindowsTextTextureLease **slot) {
    if (!slot || !*slot) return;
    CjguiWindowsTextTextureLease *lease = *slot;
    *slot = NULL;
    if (lease->refs > 1u) { --lease->refs; return; }
    if (lease->view) ID3D11ShaderResourceView_Release(lease->view);
    if (lease->texture) ID3D11Texture2D_Release(lease->texture);
    if (lease->sessionBytesInUse && *lease->sessionBytesInUse >= lease->bytes)
        *lease->sessionBytesInUse -= lease->bytes;
    if (lease->imageCpuBytesInUse && *lease->imageCpuBytesInUse >= lease->imageStorageBytes)
        *lease->imageCpuBytesInUse -= lease->imageStorageBytes;
    free(lease->imagePixels);
    free(lease->imageEncoded);
    if (lease->sessionCountInUse && *lease->sessionCountInUse)
        --*lease->sessionCountInUse;
    if (lease->sessionReleaseCount) ++*lease->sessionReleaseCount;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    (void)InterlockedExchangeAdd64(&cjgui_win_g_contractLiveTextTextureBytes, -(LONG64)lease->bytes);
    (void)InterlockedDecrement(&cjgui_win_g_contractLiveTextTextureResources);
#endif
    free(lease);
}

int cjgui_win_hresult_is_device_lost(HRESULT hr) {
    return hr == DXGI_ERROR_DEVICE_REMOVED || hr == DXGI_ERROR_DEVICE_RESET ||
        hr == DXGI_ERROR_DEVICE_HUNG;
}

void cjgui_win_release_text_flight_leases(CjguiWindowsRendererSession *s,
    CjguiWindowsTextFlight *flight) {
    if (!s || !flight) return;
    for (uint32_t i = 0; i < flight->leaseCount; ++i) {
        CjguiWindowsTextTextureLease *lease = flight->leases[i];
        if (lease) {
            cjgui_win_release_text_texture_lease(&flight->leases[i]);
        }
    }
    flight->leaseCount = 0u;
    flight->recording = 0u;
    flight->selectionDrawEndNs = 0u;
    if (flight->pending && s->textFlightCount) --s->textFlightCount;
    flight->pending = 0u;
}

CjguiInternalRendererStatus cjgui_win_reap_text_flights(CjguiWindowsRendererSession *s) {
    if (!s) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    if (s->contractHoldTextFlights) return CJGUI_INTERNAL_RENDERER_OK;
#endif
    for (uint32_t i = 0; i < CJGUI_WINDOWS_TEXT_FLIGHT_CAPACITY; ++i) {
        CjguiWindowsTextFlight *flight = &s->textFlights[i];
        if (!flight->pending) continue;
        BOOL complete = FALSE;
        HRESULT hr = ID3D11DeviceContext_GetData(s->context,
            (ID3D11Asynchronous *)flight->query, &complete, sizeof(complete),
            D3D11_ASYNC_GETDATA_DONOTFLUSH);
        if (hr == S_OK && complete) {
            if (flight->selectionDrawEndNs) {
                uint64_t now = cjgui_internal_renderer_owner_clock_ns();
                cjgui_win_trace(s, "selection_gpu_observed", flight->selectionScene,
                    flight->selectionVersion, now - flight->selectionDrawEndNs,
                    flight->selectionFrame, s->deviceGeneration, 0u);
            }
            cjgui_win_release_text_flight_leases(s, flight);
            continue;
        }
        if (hr == S_FALSE || (hr == S_OK && !complete)) continue;
        s->lastGraphicsFailure = hr;
        if (cjgui_win_hresult_is_device_lost(hr)) {
            // The device has declared every command on this generation dead;
            // no query can complete afterward, so retire its leases as one
            // terminal device-loss transition rather than pinning them forever.
            cjgui_win_release_text_flight_leases(s, flight);
            continue;
        }
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_begin_text_flight(CjguiWindowsRendererSession *s,
    const CjguiWindowsScene *scene, CjguiWindowsTextFlight **outFlight) {
    if (!s || !scene || !outFlight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outFlight = NULL;
    CjguiInternalRendererStatus status = cjgui_win_reap_text_flights(s);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    CjguiWindowsTextFlight *flight = NULL;
    for (uint32_t i = 0; i < CJGUI_WINDOWS_TEXT_FLIGHT_CAPACITY; ++i) {
        if (!s->textFlights[i].pending && !s->textFlights[i].recording) {
            flight = &s->textFlights[i];
            break;
        }
    }
    if (!flight) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    if (!flight->query) {
        D3D11_QUERY_DESC desc;
        memset(&desc, 0, sizeof(desc));
        desc.Query = D3D11_QUERY_EVENT;
        HRESULT hr = ID3D11Device_CreateQuery(s->device, &desc, &flight->query);
        if (FAILED(hr) || !flight->query) {
            s->lastGraphicsFailure = FAILED(hr) ? hr : E_OUTOFMEMORY;
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
    }

    CjguiWindowsTextTextureLease *seen[CJGUI_WINDOWS_TEXT_FLIGHT_HASH_CAPACITY];
    memset(seen, 0, sizeof(seen));
    for (uint32_t i = 0; i < scene->count; ++i) {
        const CjguiWindowsSceneNode *node = &scene->nodes[i];
        CjguiWindowsTextTextureLease *leases[3] = {node->textLease, node->labelTextLease, node->imageLease};
        uint32_t count = node->textBands ? node->textBands->count : 0u;
        for (uint32_t which = 0; which < 3u + count; ++which) {
            CjguiWindowsTextTextureLease *lease = which < 3u ? leases[which] :
                node->textBands->bands[which - 3u].lease;
            if (!lease) continue;
            uintptr_t key = (uintptr_t)lease;
            uint32_t slot = (uint32_t)((key >> 4u) & (CJGUI_WINDOWS_TEXT_FLIGHT_HASH_CAPACITY - 1u));
            uint32_t probes = 0u;
            while (seen[slot] && seen[slot] != lease && probes < CJGUI_WINDOWS_TEXT_FLIGHT_HASH_CAPACITY) {
                slot = (slot + 1u) & (CJGUI_WINDOWS_TEXT_FLIGHT_HASH_CAPACITY - 1u);
                ++probes;
            }
            if (probes == CJGUI_WINDOWS_TEXT_FLIGHT_HASH_CAPACITY) {
                cjgui_win_release_text_flight_leases(s, flight);
                return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
            }
            if (seen[slot] == lease) continue;
            if (flight->leaseCount >= CJGUI_WINDOWS_TEXT_FLIGHT_LEASE_CAPACITY ||
                !cjgui_win_retain_text_texture_lease(lease)) {
                cjgui_win_release_text_flight_leases(s, flight);
                return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
            }
            seen[slot] = lease;
            flight->leases[flight->leaseCount++] = lease;
        }
    }
    flight->recording = 1u;
    *outFlight = flight;
    return CJGUI_INTERNAL_RENDERER_OK;
}

void cjgui_win_end_text_flight(CjguiWindowsRendererSession *s, CjguiWindowsTextFlight *flight) {
    if (!s || !flight || !flight->recording) return;
    ID3D11DeviceContext_End(s->context, (ID3D11Asynchronous *)flight->query);
    flight->recording = 0u;
    flight->pending = 1u;
    ++s->textFlightCount;
}

CjguiInternalRendererStatus cjgui_win_drain_text_flights(CjguiWindowsRendererSession *s,
    uint32_t timeoutMs) {
    if (!s) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!s->textFlightCount) return CJGUI_INTERNAL_RENDERER_OK;
    ID3D11DeviceContext_Flush(s->context);
    ULONGLONG deadline = GetTickCount64() + timeoutMs;
    while (s->textFlightCount) {
        CjguiInternalRendererStatus status = cjgui_win_reap_text_flights(s);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        if (!s->textFlightCount) return CJGUI_INTERNAL_RENDERER_OK;
        if (GetTickCount64() >= deadline) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        Sleep(1u);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

void cjgui_win_release_text_flight_queries(CjguiWindowsRendererSession *s) {
    if (!s) return;
    for (uint32_t i = 0; i < CJGUI_WINDOWS_TEXT_FLIGHT_CAPACITY; ++i) {
        CjguiWindowsTextFlight *flight = &s->textFlights[i];
        if (flight->query && !flight->pending && !flight->recording) {
            ID3D11Query_Release(flight->query);
            flight->query = NULL;
        }
    }
}

int cjgui_win_utf8_offset_to_utf16(const char *value, uint64_t byteLength,
    uint64_t byteOffset, uint32_t *outUnits) {
    if (!value || !outUnits || byteOffset > byteLength) return 0;
    const uint8_t *bytes = (const uint8_t *)value;
    uint64_t byte = 0u;
    uint64_t units = 0u;
    while (byte < byteOffset) {
        uint8_t first = bytes[byte];
        uint64_t width = first < 0x80u ? 1u : (first & 0xe0u) == 0xc0u ? 2u :
            (first & 0xf0u) == 0xe0u ? 3u : (first & 0xf8u) == 0xf0u ? 4u : 0u;
        if (!width || width > byteOffset - byte || width > byteLength - byte) return 0;
        units += width == 4u ? 2u : 1u;
        byte += width;
    }
    if (byte != byteOffset || units > UINT32_MAX) return 0;
    *outUnits = (uint32_t)units;
    return 1;
}

static int parse_style_uint(char *field, uint32_t *out) {
    if (!field || !field[0] || !out) return 0;
    for (const unsigned char *p = (const unsigned char *)field; *p; ++p)
        if (*p < '0' || *p > '9') return 0;
    errno = 0;
    unsigned long long value = strtoull(field, NULL, 10);
    if (errno || value > UINT32_MAX) return 0;
    *out = (uint32_t)value;
    return 1;
}

static int parse_style_float(char *field, FLOAT *out) {
    if (!field || !field[0] || !out) return 0;
    char *end = NULL;
    errno = 0;
    double value = strtod(field, &end);
    if (errno || end == field || *end || !isfinite(value) || value < 0.0 || value > 512.0)
        return 0;
    *out = (FLOAT)value;
    return 1;
}

CjguiInternalRendererStatus cjgui_win_parse_style_run_list(const char *encoded,
    const char *value, CjguiWindowsTextStyleRun **outRuns, uint32_t *outCount) {
    if (!outRuns || !outCount) return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
    *outRuns = NULL;
    *outCount = 0u;
    size_t length = strnlen(encoded ? encoded : "", CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY + 1u);
    if (length > CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    if (!length) return CJGUI_INTERNAL_RENDERER_OK;
    uint32_t count = 1u;
    for (size_t i = 0; i < length; ++i) if (encoded[i] == ';') {
        if (count == CJGUI_WINDOWS_TEXT_RUN_CAPACITY)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        ++count;
    }
    char *copy = (char *)malloc(length + 1u);
    CjguiWindowsTextStyleRun *runs = (CjguiWindowsTextStyleRun *)calloc(count, sizeof(*runs));
    if (!copy || !runs) { free(copy); free(runs); return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    memcpy(copy, encoded, length + 1u);
    uint64_t valueBytes = value ? (uint64_t)strlen(value) : 0u;
    char *cursor = copy;
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    for (uint32_t index = 0; index < count; ++index) {
        char *next = strchr(cursor, ';');
        if (next) *next = '\0';
        if (!cursor[0]) { status = CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID; break; }
        char *fields[15] = {0};
        uint32_t fieldCount = 1u;
        fields[0] = cursor;
        for (char *p = cursor; *p; ++p) if (*p == ':') {
            *p = '\0';
            if (fieldCount >= 15u) { fieldCount = 16u; break; }
            fields[fieldCount++] = p + 1;
        }
        if (fieldCount != 9u && fieldCount != 14u && fieldCount != 15u) {
            status = CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID; break;
        }
        CjguiWindowsTextStyleRun *run = &runs[index];
        uint32_t startByte = 0u, endByte = 0u, family = 0u, hasBackground = 0u;
        if (!parse_style_uint(fields[0], &startByte) || !parse_style_uint(fields[1], &endByte) ||
            !parse_style_float(fields[2], &run->fontSize) ||
            !parse_style_uint(fields[3], &run->fontWeight) ||
            !parse_style_uint(fields[4], &family) || family > 3u ||
            !parse_style_float(fields[5], &run->red) || !parse_style_float(fields[6], &run->green) ||
            !parse_style_float(fields[7], &run->blue) || !parse_style_float(fields[8], &run->alpha)) {
            status = CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID; break;
        }
        run->fontFamily = family;
        if (fieldCount >= 14u) {
            if (!parse_style_uint(fields[9], &hasBackground) || hasBackground > 1u ||
                !parse_style_float(fields[10], &run->backgroundRed) ||
                !parse_style_float(fields[11], &run->backgroundGreen) ||
                !parse_style_float(fields[12], &run->backgroundBlue) ||
                !parse_style_float(fields[13], &run->backgroundAlpha)) {
                status = CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID; break;
            }
        }
        run->hasBackground = (uint8_t)hasBackground;
        if (fieldCount == 15u) {
            uint32_t tag = 0u;
            if (!parse_style_uint(fields[14], &tag) || tag != 1u || !run->hasBackground) {
                status = CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID; break;
            }
            run->selectionBackgroundOnly = 1u;
        }
        if (!run->selectionBackgroundOnly) {
            if (!(run->fontSize > 0.0f) || run->fontSize > 512.0f ||
                !(run->fontWeight == 0u || run->fontWeight == 1u ||
                  (run->fontWeight >= 100u && run->fontWeight <= 900u && run->fontWeight % 100u == 0u)) ||
                run->red > 1.0f || run->green > 1.0f || run->blue > 1.0f || run->alpha > 1.0f ||
                run->backgroundRed > 1.0f || run->backgroundGreen > 1.0f ||
                run->backgroundBlue > 1.0f || run->backgroundAlpha > 1.0f) {
                status = CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID; break;
            }
        } else if (run->backgroundRed > 1.0f || run->backgroundGreen > 1.0f ||
            run->backgroundBlue > 1.0f || run->backgroundAlpha > 1.0f) {
            status = CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID; break;
        }
        if (endByte <= startByte || (value && endByte > valueBytes)) {
            status = CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID; break;
        }
        if (value && (!cjgui_win_utf8_offset_to_utf16(value, valueBytes, startByte, &run->start16) ||
            !cjgui_win_utf8_offset_to_utf16(value, valueBytes, endByte, &run->end16) || run->end16 <= run->start16)) {
            status = CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID; break;
        }
        cursor = next ? next + 1 : cursor + strlen(cursor);
    }
    free(copy);
    if (status != CJGUI_INTERNAL_RENDERER_OK) { free(runs); return status; }
    *outRuns = runs;
    *outCount = count;
    return CJGUI_INTERNAL_RENDERER_OK;
}

uint64_t cjgui_win_scene_unique_text_texture_bytes(const CjguiWindowsScene *scene,
    uint32_t excludedNodeIndex) {
    if (!scene || !scene->nodes) return 0u;
    uint64_t total = 0u;
    for (uint32_t i = 0; i < scene->count; ++i) {
        if (i == excludedNodeIndex) continue;
        CjguiWindowsTextBands *bands = scene->nodes[i].textBands;
        if (bands) for (uint32_t j = 0; j < bands->count; ++j) {
            /* Bands are shared across snapshots of one node, never across nodes. */
            uint64_t bytes = bands->bands[j].lease->bytes;
            if (UINT64_MAX - total < bytes) return UINT64_MAX;
            total += bytes;
        }
        CjguiWindowsTextTextureLease *leases[2] = {
            scene->nodes[i].textLease, scene->nodes[i].labelTextLease};
        for (uint32_t which = 0; which < 2u; ++which) {
            CjguiWindowsTextTextureLease *lease = leases[which];
            if (!lease) continue;
            int seen = 0;
            for (uint32_t prior = 0; prior <= i && !seen; ++prior) {
                if (prior == excludedNodeIndex) continue;
                uint32_t limit = prior == i ? which : 2u;
                for (uint32_t field = 0; field < limit; ++field) {
                    CjguiWindowsTextTextureLease *other = field == 0u
                        ? scene->nodes[prior].textLease : scene->nodes[prior].labelTextLease;
                    if (other == lease) { seen = 1; break; }
                }
            }
            if (!seen) {
                if (UINT64_MAX - total < lease->bytes) return UINT64_MAX;
                total += lease->bytes;
            }
        }
    }
    return total;
}

CjguiInternalRendererStatus cjgui_win_create_measured_text_layout_for_factory(
    IDWriteFactory *factory, HRESULT *outFailure, const char *utf8, double fontSize,
    uint32_t fontWeight, uint32_t fontFamily, float maxWidth, float maxHeight,
    IDWriteTextLayout **outLayout, DWRITE_TEXT_METRICS *outMetrics,uint64_t *timings) {
    uint64_t utfAt=timings?cjgui_internal_renderer_owner_clock_ns():0;
    if (!(fontWeight == 0u || fontWeight == 1u ||
          (fontWeight >= 100u && fontWeight <= 900u && fontWeight % 100u == 0u)) ||
        fontFamily > 3u) return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
    if (!factory || !utf8 || !outLayout || !outMetrics ||
        !isfinite(fontSize) || fontSize <= 0.0 || fontSize > 512.0 ||
        !isfinite(maxWidth) || maxWidth <= 0.0f || !isfinite(maxHeight) || maxHeight <= 0.0f)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outLayout = NULL;
    memset(outMetrics, 0, sizeof(*outMetrics));
    size_t byteCount = strnlen(utf8, 1024u * 1024u + 1u);
    if (byteCount > 1024u * 1024u || byteCount > INT_MAX)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    int wideCount = byteCount == 0 ? 0 : MultiByteToWideChar(CP_UTF8,
        MB_ERR_INVALID_CHARS, utf8, (int)byteCount, NULL, 0);
    if (byteCount != 0 && wideCount <= 0) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    WCHAR *wide = (WCHAR *)calloc((size_t)wideCount + 1u, sizeof(WCHAR));
    if (!wide) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (wideCount && MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8,
        (int)byteCount, wide, wideCount) != wideCount) {
        free(wide);
        return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    }
    const WCHAR *family = (fontFamily & 1u) ? L"Consolas" : L"Segoe UI";
    uint64_t writeAt=timings?cjgui_internal_renderer_owner_clock_ns():0;
    if(timings)timings[0]=writeAt-utfAt;
    DWRITE_FONT_STYLE style = fontFamily >= 2u ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL;
    uint32_t weightValue = fontWeight == 0u ? 400u : fontWeight == 1u ? 700u : fontWeight;
    IDWriteTextFormat *format = NULL;
    IDWriteTextLayout *layout = NULL;
    HRESULT hr = IDWriteFactory_CreateTextFormat(factory, family, NULL,
        (DWRITE_FONT_WEIGHT)weightValue, style,
        DWRITE_FONT_STRETCH_NORMAL, (FLOAT)fontSize, L"en-us", &format);
    if (SUCCEEDED(hr)) hr = IDWriteTextFormat_SetWordWrapping(format, DWRITE_WORD_WRAPPING_WRAP);
    if (SUCCEEDED(hr)) hr = IDWriteFactory_CreateTextLayout(factory, wide,
        (UINT32)wideCount, format, maxWidth, maxHeight, &layout);
    if (SUCCEEDED(hr)) hr = IDWriteTextLayout_GetMetrics(layout, outMetrics);
    if(timings)timings[1]=cjgui_internal_renderer_owner_clock_ns()-writeAt;
    free(wide);
    if (format) IDWriteTextFormat_Release(format);
    if (FAILED(hr) || !layout) {
        if (layout) IDWriteTextLayout_Release(layout);
        if (outFailure) *outFailure = hr;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outLayout = layout;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_create_measured_text_layout(
    CjguiWindowsRendererSession *s, const char *utf8, double fontSize,
    uint32_t fontWeight, uint32_t fontFamily, float maxWidth, float maxHeight,
    IDWriteTextLayout **outLayout, DWRITE_TEXT_METRICS *outMetrics) {
    if (!s) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    uint64_t timings[2]={0};
    CjguiInternalRendererStatus result=cjgui_win_create_measured_text_layout_for_factory(
        s->writeFactory,&s->lastGraphicsFailure,utf8,fontSize,fontWeight,fontFamily,
        maxWidth,maxHeight,outLayout,outMetrics,s->traceEnabled?timings:NULL);
    if(s->traceEnabled && utf8 && strlen(utf8)>8192u)
        cjgui_win_trace(s,"dwrite",strlen(utf8),timings[0],timings[1],(uint64_t)maxWidth,(uint64_t)maxHeight,result);
    if (result==CJGUI_INTERNAL_RENDERER_OK) s->textLayoutPreparationCount+=1u;
    return result;
}

/* A long plain multiline layout can monopolize the dispatcher for more
   than one owner turn. The existing Windows measurement worker has the same
   DirectWrite boundary: shape immutable UTF-8 off-thread, then let the scene
   owner alone install the result and create its GPU resources. */
struct CjguiWindowsPreparedLayoutJob {
    LONG refs, complete;
    uint64_t preparationId, layoutKey, elapsedNs, completedNs;
    uint32_t nodeIndex, fontWeight, fontFamily;
    FLOAT maxWidth, maxHeight;
    double fontSize;
    IDWriteFactory *factory;
    IDWriteTextLayout *layout;
    HANDLE wake;
    HRESULT failure;
    CjguiInternalRendererStatus status;
    char *body;
};

static volatile LONG g_preparedLayoutWorkers;

static void prepared_layout_job_release(CjguiWindowsPreparedLayoutJob *job) {
    if (!job || InterlockedDecrement(&job->refs)) return;
    if (job->layout) IDWriteTextLayout_Release(job->layout);
    if (job->factory) IDWriteFactory_Release(job->factory);
    if (job->wake) CloseHandle(job->wake);
    free(job->body);
    free(job);
}

void cjgui_win_release_prepared_layout_job(CjguiWindowsRendererSession *s) {
    CjguiWindowsPreparedLayoutJob *job = s->preparedLayoutJob;
    s->preparedLayoutJob = NULL;
    prepared_layout_job_release(job);
}

static void CALLBACK prepared_layout_worker(PTP_CALLBACK_INSTANCE instance, void *raw) {
    (void)instance;
    CjguiWindowsPreparedLayoutJob *job = raw;
    DWRITE_TEXT_METRICS metrics;
    uint64_t started = cjgui_internal_renderer_owner_clock_ns();
    job->status = cjgui_win_create_measured_text_layout_for_factory(job->factory,
        &job->failure, job->body, job->fontSize, job->fontWeight, job->fontFamily,
        job->maxWidth, job->maxHeight, &job->layout, &metrics, NULL);
    job->completedNs = cjgui_internal_renderer_owner_clock_ns();
    job->elapsedNs = job->completedNs - started;
    InterlockedDecrement(&g_preparedLayoutWorkers);
    InterlockedExchange(&job->complete, 1);
    SetEvent(job->wake);
    prepared_layout_job_release(job);
}

CjguiInternalRendererStatus cjgui_win_poll_prepared_multiline_layout(
    CjguiWindowsRendererSession *s, uint32_t nodeIndex, uint64_t layoutKey,
    const CjguiWindowsSceneNode *node, const char *body, FLOAT maxWidth, FLOAT maxHeight,
    IDWriteTextLayout **outLayout) {
    *outLayout = NULL;
    CjguiWindowsPreparedLayoutJob *job = s->preparedLayoutJob;
    if (job) {
        if (!InterlockedCompareExchange(&job->complete, 0, 0))
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        if (job->preparationId == s->preparationId && job->nodeIndex == nodeIndex &&
            job->layoutKey == layoutKey && strcmp(body, job->body) == 0) {
            CjguiInternalRendererStatus status = job->status;
            if (status == CJGUI_INTERNAL_RENDERER_OK) {
                *outLayout = job->layout;
                job->layout = NULL;
                ++s->textLayoutPreparationCount;
            } else if (FAILED(job->failure)) {
                s->lastGraphicsFailure = job->failure;
            }
            cjgui_win_trace(s, "layout_worker", s->preparationId, nodeIndex,
                job->elapsedNs, status, job->completedNs, 0);
            cjgui_win_release_prepared_layout_job(s);
            return status;
        }
        cjgui_win_release_prepared_layout_job(s);
    }
    if (InterlockedIncrement(&g_preparedLayoutWorkers) > CJGUI_WINDOWS_SESSION_CAPACITY) {
        InterlockedDecrement(&g_preparedLayoutWorkers);
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    }
    job = calloc(1, sizeof(*job));
    if (!job) goto cannot_submit;
    job->refs = 1;
    job->body = cjgui_win_duplicate_utf8_bytes(body, strlen(body));
    if (!job->body || !DuplicateHandle(GetCurrentProcess(), s->rawWakeEvent,
        GetCurrentProcess(), &job->wake, EVENT_MODIFY_STATE, FALSE, 0)) goto cannot_submit;
    job->preparationId = s->preparationId;
    job->nodeIndex = nodeIndex;
    job->layoutKey = layoutKey;
    job->fontSize = node->node.fontSize > 0.0 ? node->node.fontSize : 14.0;
    job->fontWeight = node->node.fontWeight;
    job->fontFamily = node->node.fontFamily;
    job->maxWidth = maxWidth;
    job->maxHeight = maxHeight;
    job->factory = s->writeFactory;
    IDWriteFactory_AddRef(job->factory);
    job->refs = 2;
    if (!TrySubmitThreadpoolCallback(prepared_layout_worker, job, NULL)) {
        job->refs = 1;
        goto cannot_submit;
    }
    s->preparedLayoutJob = job;
    return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;

cannot_submit:
    prepared_layout_job_release(job);
    InterlockedDecrement(&g_preparedLayoutWorkers);
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}

CjguiInternalRendererStatus cjgui_win_create_styled_text_layout(
    CjguiWindowsRendererSession *s, CjguiWindowsSceneNode *node, const char *text,
    float maxWidth, float maxHeight, IDWriteTextLayout **outLayout,
    DWRITE_TEXT_METRICS *outMetrics) {
    CjguiInternalRendererStatus status = cjgui_win_create_measured_text_layout(s, text,
        node->node.fontSize > 0.0 ? node->node.fontSize : 14.0,
        node->node.fontWeight, node->node.fontFamily, maxWidth, maxHeight,
        outLayout, outMetrics);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    CjguiWindowsTextStyleRun *runs = NULL;
    uint32_t count = 0u;
    status = cjgui_win_parse_style_run_list(node->textRuns ? node->textRuns : "", text, &runs, &count);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        IDWriteTextLayout_Release(*outLayout);
        *outLayout = NULL;
        return status;
    }
    for (uint32_t i = 0; i < count && status == CJGUI_INTERNAL_RENDERER_OK; ++i) {
        CjguiWindowsTextStyleRun *run = &runs[i];
        if (run->selectionBackgroundOnly) continue;
        DWRITE_TEXT_RANGE range = {run->start16, run->end16 - run->start16};
        uint32_t weight = run->fontWeight == 0u ? 400u : run->fontWeight == 1u ? 700u : run->fontWeight;
        const WCHAR *family = (run->fontFamily & 1u) ? L"Consolas" : L"Segoe UI";
        DWRITE_FONT_STYLE style = run->fontFamily >= 2u
            ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL;
        HRESULT hr = IDWriteTextLayout_SetFontSize(*outLayout, run->fontSize, range);
        if (SUCCEEDED(hr)) hr = IDWriteTextLayout_SetFontWeight(*outLayout,
            (DWRITE_FONT_WEIGHT)weight, range);
        if (SUCCEEDED(hr)) hr = IDWriteTextLayout_SetFontFamilyName(*outLayout, family, range);
        if (SUCCEEDED(hr)) hr = IDWriteTextLayout_SetFontStyle(*outLayout, style, range);
        FLOAT color[4] = {run->red, run->green, run->blue, run->alpha};
        CjguiWindowsTextColorEffect *effect = SUCCEEDED(hr) ? create_text_color_effect(color) : NULL;
        if (SUCCEEDED(hr) && !effect) hr = E_OUTOFMEMORY;
        if (SUCCEEDED(hr)) hr = IDWriteTextLayout_SetDrawingEffect(*outLayout,
            (IUnknown *)effect, range);
        if (effect) ((IUnknown *)effect)->lpVtbl->Release((IUnknown *)effect);
        if (FAILED(hr)) {
            s->lastGraphicsFailure = hr;
            status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
    }
    free(runs);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        IDWriteTextLayout_Release(*outLayout);
        *outLayout = NULL;
        return status;
    }
    HRESULT hr = IDWriteTextLayout_GetMetrics(*outLayout, outMetrics);
    if (FAILED(hr)) {
        s->lastGraphicsFailure = hr;
        IDWriteTextLayout_Release(*outLayout);
        *outLayout = NULL;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void text_renderer_composite(CjguiWindowsTextRenderer *r, RECT bounds,
    const uint8_t *mask, UINT maskWidth, UINT maskHeight, const FLOAT color[4]) {
    const uint8_t red = (uint8_t)lroundf(fminf(1.0f, fmaxf(0.0f, color[0])) * 255.0f);
    const uint8_t green = (uint8_t)lroundf(fminf(1.0f, fmaxf(0.0f, color[1])) * 255.0f);
    const uint8_t blue = (uint8_t)lroundf(fminf(1.0f, fmaxf(0.0f, color[2])) * 255.0f);
    if (color[3] <= 0.0f) return;
    const int opaque = color[3] == 1.0f;
    const LONG left = max(0, bounds.left);
    const LONG right = min((LONG)r->width, bounds.left + (LONG)maskWidth);
    const LONG top = max(0, bounds.top);
    const LONG bottom = min((LONG)r->height, bounds.top + (LONG)maskHeight);
    if (right <= left || bottom <= top) return;
#if defined(__SSE2__) && !defined(CJGUI_WINDOWS_SCENE_CONTRACT_TEST)
    const __m128i zero = _mm_setzero_si128();
    const __m128i rgb = _mm_set1_epi32((int)red | ((int)green << 8) | ((int)blue << 16));
#endif
    for (LONG y = top; y < bottom; ++y) {
        const uint8_t *source = mask + (size_t)(y - bounds.top) * maskWidth + (left - bounds.left);
        uint8_t *target = r->pixels + ((size_t)y * r->width + (UINT)left) * 4u;
        uint64_t rowInk = 0u;
#if defined(__SSE2__) && !defined(CJGUI_WINDOWS_SCENE_CONTRACT_TEST)
        LONG scalarUntil = left;
#endif
        for (LONG x = left; x < right; ++x, ++source, target += 4u) {
#if defined(__SSE2__) && !defined(CJGUI_WINDOWS_SCENE_CONTRACT_TEST)
            if (opaque && x >= scalarUntil && right - x >= 4) {
                int coverageBytes;
                memcpy(&coverageBytes, source, sizeof coverageBytes);
                if (coverageBytes) {
                    const __m128i bytes = _mm_cvtsi32_si128(coverageBytes);
                    const __m128i coverage32 = _mm_unpacklo_epi16(_mm_unpacklo_epi8(bytes, zero), zero);
                    const __m128i absent = _mm_cmpeq_epi32(coverage32, zero);
                    const __m128i old = _mm_loadu_si128((const __m128i *)target);
                    const __m128i empty = _mm_cmpeq_epi32(_mm_srli_epi32(old, 24), zero);
                    if (_mm_movemask_epi8(_mm_or_si128(absent, empty)) != 0xffff) {
                        /* Overlap keeps the exact scalar straight-alpha calculation. */
                        scalarUntil = x + 4;
                    } else {
                        const __m128i rgba = _mm_or_si128(rgb, _mm_slli_epi32(coverage32, 24));
                        _mm_storeu_si128((__m128i *)target,
                            _mm_or_si128(_mm_and_si128(absent, old), _mm_andnot_si128(absent, rgba)));
                        const unsigned blank = (unsigned)_mm_movemask_ps(_mm_castsi128_ps(absent));
                        rowInk += 4u - ((blank & 1u) + ((blank >> 1) & 1u) +
                            ((blank >> 2) & 1u) + (blank >> 3));
                    }
                }
                if (x >= scalarUntil) {
                    x += 3;
                    source += 3;
                    target += 12u;
                    continue;
                }
            }
#endif
            const uint8_t coverage = *source;
            if (!coverage) continue;
            /* A glyph normally lands on a transparent texel. Its straight RGB
               is already known there. Only overlapping coverage needs blending. */
            if (!target[3]) {
                target[0] = red; target[1] = green; target[2] = blue;
                target[3] = opaque ? coverage :
                    (uint8_t)lroundf(fminf(1.0f, ((FLOAT)coverage / 255.0f) * color[3]) * 255.0f);
                rowInk += target[3] != 0u;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
                if (target[3]) ++r->diagnostic.compositeWrites;
#endif
                continue;
            }
            FLOAT sourceAlpha = ((FLOAT)coverage / 255.0f) * color[3];
            FLOAT targetAlpha = (FLOAT)target[3] / 255.0f;
            FLOAT resultAlpha = sourceAlpha + targetAlpha * (1.0f - sourceAlpha);
            if (resultAlpha <= 0.0f) continue;
            const FLOAT components[3] = {color[0], color[1], color[2]};
            for (UINT component = 0; component < 3u; ++component) {
                FLOAT old = (FLOAT)target[component] / 255.0f;
                FLOAT blended = (components[component] * sourceAlpha +
                    old * targetAlpha * (1.0f - sourceAlpha)) / resultAlpha;
                target[component] = (uint8_t)lroundf(fminf(1.0f, fmaxf(0.0f, blended)) * 255.0f);
            }
            uint8_t alpha = (uint8_t)lroundf(fminf(1.0f, resultAlpha) * 255.0f);
            if (alpha > target[3]) {
                target[3] = alpha;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
                ++r->diagnostic.compositeWrites;
#endif
            }
        }
        r->nonzero[r->sliced ? (UINT)y / CJGUI_WINDOWS_TEXT_BAND_ROWS : 0u] += rowInk;
    }
}

static void text_renderer_fill_rectangle(CjguiWindowsTextRenderer *r, FLOAT x, FLOAT y,
    FLOAT width, FLOAT height, const FLOAT color[4]) {
    if (!r || !r->pixels || !isfinite(x) || !isfinite(y) || !isfinite(width) ||
        !isfinite(height) || width <= 0.0f || height <= 0.0f) return;
    FLOAT scale = r->pixelsPerDip;
    LONG left = (LONG)floorf(x * scale);
    LONG top = (LONG)floorf(y * scale);
    LONG right = (LONG)ceilf((x + width) * scale);
    LONG bottom = (LONG)ceilf((y + height) * scale);
    if (left < 0) left = 0;
    if (top < 0) top = 0;
    if (right > (LONG)r->width) right = (LONG)r->width;
    if (bottom > (LONG)r->height) bottom = (LONG)r->height;
    if (right <= left || bottom <= top) return;
    const uint8_t rgba[4] = {(uint8_t)lroundf(color[0] * 255.0f),
        (uint8_t)lroundf(color[1] * 255.0f), (uint8_t)lroundf(color[2] * 255.0f),
        (uint8_t)lroundf(color[3] * 255.0f)};
    const uint64_t replacementInk = rgba[3] ? (uint64_t)(right - left) : 0u;
    for (LONG py = top; py < bottom; ++py) {
        uint64_t oldInk = 0u;
        for (LONG px = left; px < right; ++px) {
            uint8_t *pixel = &r->pixels[((size_t)py * r->width + (UINT)px) * 4u];
            oldInk += pixel[3] != 0u;
            memcpy(pixel, rgba, sizeof rgba);
        }
        uint64_t *ink = &r->nonzero[r->sliced ? (UINT)py / CJGUI_WINDOWS_TEXT_BAND_ROWS : 0u];
        *ink = *ink - oldInk + replacementInk;
    }
}

static HRESULT STDMETHODCALLTYPE text_renderer_query_interface(CjguiWindowsTextRenderer *r,
    REFIID iid, void **out) {
    if (!out) return E_POINTER;
    *out = NULL;
    if (IsEqualIID(iid, &IID_IUnknown) || IsEqualIID(iid, &IID_IDWritePixelSnapping) ||
        IsEqualIID(iid, &IID_IDWriteTextRenderer)) {
        *out = r;
        ++r->refs;
        return S_OK;
    }
    return E_NOINTERFACE;
}

static ULONG STDMETHODCALLTYPE text_renderer_add_ref(CjguiWindowsTextRenderer *r) {
    return ++r->refs;
}

static ULONG STDMETHODCALLTYPE text_renderer_release(CjguiWindowsTextRenderer *r) {
    if (r->refs) --r->refs;
    return r->refs;
}

static HRESULT STDMETHODCALLTYPE text_renderer_is_pixel_snapping_disabled(
    CjguiWindowsTextRenderer *r, void *context, BOOL *out) {
    (void)context;
    if (!r || !out) return E_POINTER;
    *out = FALSE;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE text_renderer_get_transform(CjguiWindowsTextRenderer *r,
    void *context, DWRITE_MATRIX *out) {
    (void)context;
    if (!r || !out) return E_POINTER;
    out->m11 = 1.0f; out->m12 = 0.0f; out->m21 = 0.0f; out->m22 = 1.0f;
    out->dx = 0.0f; out->dy = 0.0f;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE text_renderer_get_pixels_per_dip(CjguiWindowsTextRenderer *r,
    void *context, FLOAT *out) {
    (void)context;
    if (!r || !out) return E_POINTER;
    *out = r->pixelsPerDip;
    return S_OK;
}

static const IID IID_CJGUI_WINDOWS_TEXT_COLOR_EFFECT = {
    0x79b81e41, 0xe6af, 0x4e1d, {0x9b, 0x3d, 0x6d, 0x3d, 0xb2, 0x87, 0x82, 0x11}
};

static HRESULT STDMETHODCALLTYPE text_color_effect_query_interface(IUnknown *unknown,
    REFIID iid, void **out) {
    if (!out) return E_POINTER;
    *out = NULL;
    if (IsEqualIID(iid, &IID_IUnknown) || IsEqualIID(iid, &IID_CJGUI_WINDOWS_TEXT_COLOR_EFFECT)) {
        *out = unknown;
        unknown->lpVtbl->AddRef(unknown);
        return S_OK;
    }
    return E_NOINTERFACE;
}

static ULONG STDMETHODCALLTYPE text_color_effect_add_ref(IUnknown *unknown) {
    CjguiWindowsTextColorEffect *effect = (CjguiWindowsTextColorEffect *)unknown;
    return (ULONG)InterlockedIncrement(&effect->refs);
}

static ULONG STDMETHODCALLTYPE text_color_effect_release(IUnknown *unknown) {
    CjguiWindowsTextColorEffect *effect = (CjguiWindowsTextColorEffect *)unknown;
    LONG refs = InterlockedDecrement(&effect->refs);
    if (refs == 0) free(effect);
    return (ULONG)(refs < 0 ? 0 : refs);
}

static const IUnknownVtbl g_textColorEffectVtbl = {
    text_color_effect_query_interface,
    text_color_effect_add_ref,
    text_color_effect_release
};

static CjguiWindowsTextColorEffect *create_text_color_effect(const FLOAT color[4]) {
    if (!color) return NULL;
    CjguiWindowsTextColorEffect *effect = (CjguiWindowsTextColorEffect *)calloc(1u, sizeof(*effect));
    if (!effect) return NULL;
    effect->lpVtbl = &g_textColorEffectVtbl;
    effect->refs = 1;
    effect->red = color[0]; effect->green = color[1];
    effect->blue = color[2]; effect->alpha = color[3];
    return effect;
}

static void read_font_bounds(IDWriteFontFace *font, DWRITE_FONT_METRICS1 *bounds) {
    memset(bounds, 0, sizeof(*bounds));
    const GUID iid = {0xa71efdb4, 0x9fdb, 0x4838, {0xad,0x90,0xcf,0xc3,0xbe,0x8c,0x3d,0xaf}};
    IDWriteFontFace1 *face = NULL;
    if (SUCCEEDED(IDWriteFontFace_QueryInterface(font, &iid, (void **)&face))) {
        IDWriteFontFace1_GetMetrics(face, bounds);
        IDWriteFontFace1_Release(face);
    }
}

static const DWRITE_FONT_METRICS1 *glyph_font_bounds(CjguiWindowsTextRenderer *r,
    IDWriteFontFace *face, DWRITE_FONT_METRICS1 *scratch) {
    for (UINT i = 0; i < r->fontBoundsCount; ++i)
        if (r->fontBounds[i].face == face) return &r->fontBounds[i].metrics;
    if (r->fontBoundsCount == sizeof(r->fontBounds) / sizeof(r->fontBounds[0])) {
        read_font_bounds(face, scratch);
        return scratch;
    }
    UINT i = r->fontBoundsCount++;
    r->fontBounds[i].face = face;
    IDWriteFontFace_AddRef(face);
    read_font_bounds(face, &r->fontBounds[i].metrics);
    return &r->fontBounds[i].metrics;
}

/* Skip offscreen runs before DirectWrite builds their alpha masks. The font
   glyph box includes character overhang; per-glyph offsets move that box.
   Sideways runs and fonts without this metric take the original raster path. */
static HRESULT glyph_run_raster_visibility(CjguiWindowsTextRenderer *r,
    const DWRITE_GLYPH_RUN *run, FLOAT baseline) {
    if (!r->clipGlyphRuns || run->isSideways || !run->fontFace) return S_OK;
    DWRITE_FONT_METRICS1 scratch;
    const DWRITE_FONT_METRICS1 *bounds = glyph_font_bounds(r, run->fontFace, &scratch);
    if (!bounds->designUnitsPerEm || bounds->glyphBoxTop <= bounds->glyphBoxBottom)
        return S_OK;
    FLOAT low = 0.0f, high = 0.0f;
    const DWRITE_GLYPH_OFFSET *offsets = run->glyphOffsets;
    if (offsets) {
        for (uint32_t i = 0; i < run->glyphCount; ++i) {
            FLOAT shift = offsets[i].ascenderOffset;
            if (shift < low) low = shift;
            if (shift > high) high = shift;
        }
    }
    FLOAT em = run->fontEmSize / bounds->designUnitsPerEm;
    FLOAT top = (baseline - high - bounds->glyphBoxTop * em) * r->pixelsPerDip;
    FLOAT bottom = (baseline - low - bounds->glyphBoxBottom * em) * r->pixelsPerDip;
    if (r->stopBelowBand && top >= (FLOAT)r->height + 64.0f) {
        r->stoppedBelowBand = 1u;
        return E_ABORT;
    }
    return top >= (FLOAT)r->height + 4.0f || bottom <= -4.0f ? S_FALSE : S_OK;
}

static HRESULT STDMETHODCALLTYPE text_renderer_draw_glyph_run(CjguiWindowsTextRenderer *r,
    void *context, FLOAT originX, FLOAT originY, DWRITE_MEASURING_MODE measuringMode,
    const DWRITE_GLYPH_RUN *glyphRun, const DWRITE_GLYPH_RUN_DESCRIPTION *description,
    IUnknown *drawingEffect) {
    (void)context; (void)description;
    if (!r || !glyphRun) return E_POINTER;
    /* Some DirectWrite versions keep dispatching after a callback failure. */
    if (r->stoppedBelowBand) return E_ABORT;
    HRESULT visibility = glyph_run_raster_visibility(r, glyphRun, originY);
    if (visibility != S_OK) return FAILED(visibility) ? visibility : S_OK;
    FLOAT color[4] = {r->defaultRed, r->defaultGreen, r->defaultBlue, r->defaultAlpha};
    if (drawingEffect) {
        void *rawEffect = NULL;
        HRESULT effectHr = drawingEffect->lpVtbl->QueryInterface(drawingEffect,
            &IID_CJGUI_WINDOWS_TEXT_COLOR_EFFECT, &rawEffect);
        if (SUCCEEDED(effectHr) && rawEffect) {
            CjguiWindowsTextColorEffect *effect = (CjguiWindowsTextColorEffect *)rawEffect;
            color[0] = effect->red; color[1] = effect->green;
            color[2] = effect->blue; color[3] = effect->alpha * r->defaultAlpha;
            ((IUnknown *)rawEffect)->lpVtbl->Release((IUnknown *)rawEffect);
        }
    }
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    ++r->diagnostic.glyphRunCalls;
    r->diagnostic.glyphCount = glyphRun->glyphCount;
    r->diagnostic.fontEmSize = glyphRun->fontEmSize;
    r->diagnostic.activeTextureType = DWRITE_TEXTURE_CLEARTYPE_3x1;
    r->diagnostic.alphaTextureHr = E_PENDING;
#endif
    IDWriteFactory *factory = r->factory;
    if (!factory) return E_FAIL;
    IDWriteGlyphRunAnalysis *analysis = NULL;
    DWRITE_TEXTURE_TYPE textureType = DWRITE_TEXTURE_CLEARTYPE_3x1;
    HRESULT hr = E_NOTIMPL;
    if (r->grayFactory) {
        const DWRITE_MATRIX transform = {r->pixelsPerDip, 0, 0, r->pixelsPerDip, 0, 0};
        hr = IDWriteFactory2_CreateGlyphRunAnalysis(r->grayFactory, glyphRun, &transform,
            DWRITE_RENDERING_MODE_NATURAL, measuringMode, DWRITE_GRID_FIT_MODE_ENABLED,
            DWRITE_TEXT_ANTIALIAS_MODE_GRAYSCALE, originX, originY, &analysis);
        if (SUCCEEDED(hr) && analysis) textureType = DWRITE_TEXTURE_ALIASED_1x1;
    }
    if (!analysis) hr = IDWriteFactory_CreateGlyphRunAnalysis(factory, glyphRun, r->pixelsPerDip, NULL,
        DWRITE_RENDERING_MODE_NATURAL, measuringMode, originX, originY, &analysis);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    r->diagnostic.analysisHr = (int32_t)hr;
#endif
    if (FAILED(hr) || !analysis) return FAILED(hr) ? hr : E_FAIL;
    RECT bounds; memset(&bounds, 0, sizeof(bounds));
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    RECT aliasBounds; memset(&aliasBounds, 0, sizeof(aliasBounds));
    HRESULT aliasHr = IDWriteGlyphRunAnalysis_GetAlphaTextureBounds(analysis,
        DWRITE_TEXTURE_ALIASED_1x1, &aliasBounds);
    r->diagnostic.boundsAliasHr = (int32_t)aliasHr;
    r->diagnostic.aliasLeft = aliasBounds.left; r->diagnostic.aliasTop = aliasBounds.top;
    r->diagnostic.aliasRight = aliasBounds.right; r->diagnostic.aliasBottom = aliasBounds.bottom;
#endif
    hr = IDWriteGlyphRunAnalysis_GetAlphaTextureBounds(analysis, textureType, &bounds);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    r->diagnostic.boundsClearTypeHr = (int32_t)hr;
    r->diagnostic.clearTypeLeft = bounds.left; r->diagnostic.clearTypeTop = bounds.top;
    r->diagnostic.clearTypeRight = bounds.right; r->diagnostic.clearTypeBottom = bounds.bottom;
#endif
    if (FAILED(hr)) { IDWriteGlyphRunAnalysis_Release(analysis); return hr; }
    if (r->clipGlyphRuns) {
        bounds.left = max(0, bounds.left);
        bounds.top = max(0, bounds.top);
        bounds.right = min((LONG)r->width, bounds.right);
        bounds.bottom = min((LONG)r->height, bounds.bottom);
    }
    LONG width = bounds.right - bounds.left, height = bounds.bottom - bounds.top;
    if (width <= 0 || height <= 0) { IDWriteGlyphRunAnalysis_Release(analysis); return S_OK; }
    if (width > 8192 || height > 8192 || (uint64_t)width * (uint64_t)height > 4u * 1024u * 1024u) {
        IDWriteGlyphRunAnalysis_Release(analysis);
        return E_OUTOFMEMORY;
    }
    size_t pixelCount = (size_t)width * (size_t)height;
    if (pixelCount > (size_t)UINT32_MAX / 3u || pixelCount > SIZE_MAX / 4u) {
        IDWriteGlyphRunAnalysis_Release(analysis);
        return E_OUTOFMEMORY;
    }
    int singleCoverage = textureType == DWRITE_TEXTURE_ALIASED_1x1;
    size_t alphaBytes = pixelCount * (singleCoverage ? 1u : 3u);
    size_t maskBytes = singleCoverage ? 0u : pixelCount;
    size_t callbackScratchBytes = alphaBytes + maskBytes;
    CjguiWindowsRendererSession *s = r->session;
    uint8_t *alpha = grow_text_scratch(s, &s->textGlyphScratch,
        &s->textGlyphScratchCapacity, callbackScratchBytes, &r->budgetRejected);
    if (!alpha) {
        IDWriteGlyphRunAnalysis_Release(analysis);
        return E_OUTOFMEMORY;
    }
    uint8_t *mask = singleCoverage ? alpha : alpha + alphaBytes;
    hr = IDWriteGlyphRunAnalysis_CreateAlphaTexture(analysis, textureType,
        &bounds, alpha, (UINT32)alphaBytes);
    IDWriteGlyphRunAnalysis_Release(analysis);
    if (SUCCEEDED(hr)) {
        for (size_t i = 0; !singleCoverage && i < pixelCount; ++i) {
            unsigned int red = alpha[i * 3u];
            unsigned int green = alpha[i * 3u + 1u];
            unsigned int blue = alpha[i * 3u + 2u];
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
            if (red) ++r->diagnostic.alphaTextureNonzero;
            if (green) ++r->diagnostic.alphaTextureNonzero;
            if (blue) ++r->diagnostic.alphaTextureNonzero;
#endif
            mask[i] = (uint8_t)((red + green + blue + 1u) / 3u);
        }
        text_renderer_composite(r, bounds, mask, (UINT)width, (UINT)height, color);
    } else r->failure = hr;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    r->diagnostic.alphaTextureHr = (int32_t)hr;
#endif
    return hr;
}

static HRESULT STDMETHODCALLTYPE text_renderer_draw_decoration(CjguiWindowsTextRenderer *r,
    FLOAT originX, FLOAT originY, FLOAT width, FLOAT offset, FLOAT thickness) {
    if (!r || !r->pixels || !isfinite(originX) || !isfinite(originY) ||
        !isfinite(width) || !isfinite(offset) || !isfinite(thickness)) return E_INVALIDARG;
    FLOAT color[4] = {r->defaultRed, r->defaultGreen, r->defaultBlue, r->defaultAlpha};
    text_renderer_fill_rectangle(r, originX, originY + offset - thickness * 0.5f,
        width, fmaxf(1.0f, thickness), color);
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE text_renderer_draw_underline(CjguiWindowsTextRenderer *r,
    void *context, FLOAT x, FLOAT y, const DWRITE_UNDERLINE *u, IUnknown *effect) {
    (void)context; (void)effect;
    return u ? text_renderer_draw_decoration(r, x, y, u->width, u->offset, u->thickness) : E_POINTER;
}

static HRESULT STDMETHODCALLTYPE text_renderer_draw_strikethrough(CjguiWindowsTextRenderer *r,
    void *context, FLOAT x, FLOAT y, const DWRITE_STRIKETHROUGH *strike, IUnknown *effect) {
    (void)context; (void)effect;
    return strike ? text_renderer_draw_decoration(r, x, y, strike->width,
        strike->offset, strike->thickness) : E_POINTER;
}

static HRESULT STDMETHODCALLTYPE text_renderer_draw_inline_object(CjguiWindowsTextRenderer *r,
    void *context, FLOAT x, FLOAT y, IDWriteInlineObject *object, BOOL sideways,
    BOOL rightToLeft, IUnknown *effect) {
    if (!object) return S_OK;
    return IDWriteInlineObject_Draw(object, context, (IDWriteTextRenderer *)r,
        x, y, sideways, rightToLeft, effect);
}

static const CjguiWindowsTextRendererVtbl g_textRendererVtbl = {
    text_renderer_query_interface, text_renderer_add_ref, text_renderer_release,
    text_renderer_is_pixel_snapping_disabled, text_renderer_get_transform,
    text_renderer_get_pixels_per_dip, text_renderer_draw_glyph_run,
    text_renderer_draw_underline, text_renderer_draw_strikethrough,
    text_renderer_draw_inline_object
};

int cjgui_win_selection_paint_disabled(void) {
    static int disabled = -1;
    if (disabled < 0) disabled = getenv("PHAROS_TEST_DISABLE_SELECTION_PAINT") ? 1 : 0;
    return disabled;
}

/* Leave at least 1.5 em of headroom in the 64-pixel cutoff margin.
   Larger styled glyphs can overhang a later line across that margin. */
#define CJGUI_WINDOWS_TEXT_EARLY_STOP_MAX_EM_PIXELS 42.0f

static CjguiInternalRendererStatus apply_text_run_backgrounds(CjguiWindowsRendererSession *s,
    CjguiWindowsSceneNode *node, const char *runText, IDWriteTextLayout *layout,
    CjguiWindowsTextRenderer *renderer, uint32_t *outDecorStart16, uint32_t *outDecorEnd16) {
    CjguiWindowsTextStyleRun *runs = NULL;
    uint32_t count = 0u;
    if (outDecorStart16) *outDecorStart16 = 0u;
    if (outDecorEnd16) *outDecorEnd16 = 0u;
    CjguiInternalRendererStatus status = cjgui_win_parse_style_run_list(
        node->textRuns ? node->textRuns : "", runText ? runText : "", &runs, &count);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    for (uint32_t i = 0; i < count; ++i) {
        CjguiWindowsTextStyleRun *run = &runs[i];
        /* Selection is a paint-time decoration over the accepted layout. It is
           never baked into the body bitmap or allowed to invalidate geometry. */
        if (run->selectionBackgroundOnly) continue;
        if (run->fontSize * renderer->pixelsPerDip > CJGUI_WINDOWS_TEXT_EARLY_STOP_MAX_EM_PIXELS)
            renderer->stopBelowBand = 0u;
        if (!run->hasBackground) continue;
        UINT32 metricCount = 0u;
        DWRITE_TEXT_RANGE range = {run->start16, run->end16 - run->start16};
        HRESULT hr = IDWriteTextLayout_HitTestTextRange(layout, range.startPosition,
            range.length, 0.0f, 0.0f, NULL, 0u, &metricCount);
        if (metricCount > 16384u || (FAILED(hr) && hr != E_NOT_SUFFICIENT_BUFFER)) {
            free(runs);
            s->lastGraphicsFailure = hr;
            return metricCount > 16384u ? CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED
                : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        if (!metricCount) continue;
        uint64_t bytes = (uint64_t)metricCount * sizeof(DWRITE_HIT_TEST_METRICS);
        if (!cjgui_win_text_budget_reserve_scratch(s, bytes)) {
            free(runs);
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        }
        DWRITE_HIT_TEST_METRICS *metrics = (DWRITE_HIT_TEST_METRICS *)calloc(metricCount, sizeof(*metrics));
        if (!metrics) {
            cjgui_win_text_budget_release_scratch(s, bytes);
            free(runs);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        UINT32 actualCount = 0u;
        hr = IDWriteTextLayout_HitTestTextRange(layout, range.startPosition,
            range.length, 0.0f, 0.0f, metrics, metricCount, &actualCount);
        if (FAILED(hr) || actualCount > metricCount) {
            free(metrics);
            cjgui_win_text_budget_release_scratch(s, bytes);
            free(runs);
            s->lastGraphicsFailure = hr;
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        FLOAT color[4] = {run->backgroundRed, run->backgroundGreen,
            run->backgroundBlue, run->backgroundAlpha};
        for (UINT32 rect = 0; rect < actualCount; ++rect) {
            if (metrics[rect].width > 0.0f && metrics[rect].height > 0.0f)
                text_renderer_fill_rectangle(renderer,
                    metrics[rect].left - renderer->rasterOriginX,
                    metrics[rect].top - renderer->rasterOriginY,
                    metrics[rect].width, metrics[rect].height, color);
        }
        free(metrics);
        cjgui_win_text_budget_release_scratch(s, bytes);
    }
    free(runs);
    if (outDecorStart16) *outDecorStart16 = 0u;
    if (outDecorEnd16) *outDecorEnd16 = 0u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus upload_text_texture(CjguiWindowsRendererSession *s,
    const uint8_t *rgba, UINT width, UINT height, CjguiWindowsTextTextureLease **outLease) {
    uint64_t textureBytes = (uint64_t)width * height * 4u;
    D3D11_TEXTURE2D_DESC desc; memset(&desc, 0, sizeof(desc));
    desc.Width = width; desc.Height = height; desc.MipLevels = 1; desc.ArraySize = 1;
    desc.Format = DXGI_FORMAT_R8G8B8A8_UNORM; desc.SampleDesc.Count = 1;
    desc.Usage = D3D11_USAGE_IMMUTABLE; desc.BindFlags = D3D11_BIND_SHADER_RESOURCE;
    D3D11_SUBRESOURCE_DATA initial; memset(&initial, 0, sizeof(initial));
    initial.pSysMem = rgba; initial.SysMemPitch = width * 4u;
    initial.SysMemSlicePitch = (UINT)textureBytes;
    if (!text_budget_reserve_texture(s, textureBytes))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    ID3D11Texture2D *texture = NULL;
    ID3D11ShaderResourceView *view = NULL;
    uint64_t uploadStarted = cjgui_internal_renderer_owner_clock_ns();
    HRESULT hr = ID3D11Device_CreateTexture2D(s->device, &desc, &initial, &texture);
    if (SUCCEEDED(hr)) hr = ID3D11Device_CreateShaderResourceView(s->device,
        (ID3D11Resource *)texture, NULL, &view);
    CjguiWindowsTextTextureLease *lease = SUCCEEDED(hr)
        ? (CjguiWindowsTextTextureLease *)calloc(1u, sizeof(*lease)) : NULL;
    if (FAILED(hr) || !texture || !view || !lease) {
        if (lease) free(lease);
        if (view) ID3D11ShaderResourceView_Release(view);
        if (texture) ID3D11Texture2D_Release(texture);
        text_budget_release_texture(s, textureBytes);
        s->lastGraphicsFailure = FAILED(hr) ? hr : E_OUTOFMEMORY;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint64_t uploadFinished = cjgui_internal_renderer_owner_clock_ns();
    ++s->textUploadCount;
    s->textUploadBytes += textureBytes;
    if (uploadStarted && uploadFinished >= uploadStarted)
        s->textUploadMicros += (uploadFinished - uploadStarted) / 1000u;
    lease->refs = 1u; lease->bytes = textureBytes;
    lease->sessionBytesInUse = &s->textTextureBytesInUse;
    lease->sessionCountInUse = &s->textTextureResourceCount;
    lease->sessionAllocationCount = &s->textTextureLeaseAllocationCount;
    lease->sessionReleaseCount = &s->textTextureLeaseReleaseCount;
    lease->texture = texture; lease->view = view;
    s->textTextureResourceCount += 1u;
    s->textTextureLeaseAllocationCount += 1u;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    (void)InterlockedExchangeAdd64(&cjgui_win_g_contractLiveTextTextureBytes, (LONG64)textureBytes);
    (void)InterlockedIncrement(&cjgui_win_g_contractLiveTextTextureResources);
#endif
    *outLease = lease;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_win_rasterize_text_layout(CjguiWindowsRendererSession *s,
    CjguiWindowsSceneNode *node, const char *runText, IDWriteTextLayout *layout,
    double logicalWidth, double logicalHeight, double originX, double originY, int applyRuns,
    int scrollBand, uint32_t extraSliceCount, CjguiWindowsTextBand *extraSlices,
    CjguiWindowsTextTextureLease **outLease,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outNonzero) {
    if (outLease) *outLease = NULL;
    if (outWidth) *outWidth = 0u;
    if (outHeight) *outHeight = 0u;
    if (outNonzero) *outNonzero = 0u;
    if (!s || !node || !layout || !outLease || !outWidth || !outHeight || !outNonzero)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (extraSliceCount >= CJGUI_WINDOWS_TEXT_RASTER_MAX_SLICES ||
        (extraSliceCount && (!scrollBand || !extraSlices)))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    for (uint32_t i = 0; i < extraSliceCount; ++i)
        extraSlices[i] = (CjguiWindowsTextBand){0};
    FLOAT scale = (FLOAT)(s->dpi ? s->dpi : 96u) / 96.0f;
    double pixelWidth = ceil(logicalWidth * scale);
    double pixelHeight = ceil(logicalHeight * scale);
    if (!isfinite(pixelWidth) || !isfinite(pixelHeight) || pixelWidth < 1.0 || pixelHeight < 1.0 ||
        pixelWidth > 8192.0 || pixelHeight > 8192.0 || pixelWidth * pixelHeight > CJGUI_WINDOWS_TEXT_RASTER_MAX_PIXELS)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    UINT width = (UINT)pixelWidth, height = (UINT)pixelHeight;
    const uint32_t bandRows = CJGUI_WINDOWS_TEXT_BAND_ROWS;
    if (extraSliceCount && (height <= extraSliceCount * bandRows ||
        height > (extraSliceCount + 1u) * bandRows))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    uint32_t firstHeight = extraSliceCount ? bandRows : height;
    uint64_t pixels = (uint64_t)width * (uint64_t)height;
    if (pixels > UINT64_MAX / 4u) return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    uint64_t textureBytes = pixels * 4u;
    uint64_t rasterStarted = cjgui_internal_renderer_owner_clock_ns();
    int budgetRejected = 0;
    uint8_t *rgba = grow_text_scratch(s, &s->textRasterScratch,
        &s->textRasterScratchCapacity, (size_t)textureBytes, &budgetRejected);
    if (!rgba)
        return budgetRejected ? CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED
            : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(rgba, 0, (size_t)textureBytes);
    CjguiWindowsTextRenderer renderer;
    memset(&renderer, 0, sizeof(renderer));
    renderer.lpVtbl = &g_textRendererVtbl; renderer.refs = 1u;
    renderer.pixels = rgba; renderer.width = width; renderer.height = height;
    renderer.sliced = extraSliceCount != 0u;
    renderer.session = s; renderer.factory = s->writeFactory;
    renderer.pixelsPerDip = scale; renderer.failure = S_OK;
#ifndef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    renderer.clipGlyphRuns = node->node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    if (scrollBand) {
        double fontSize = node->node.fontSize > 0.0 ? node->node.fontSize : 14.0;
        /* Only this renderer's normal top-to-bottom multiline body layouts
           use the stop. Large base or styled em sizes keep full traversal. */
        renderer.stopBelowBand = renderer.clipGlyphRuns && layout == node->textLayout &&
            fontSize * scale <= CJGUI_WINDOWS_TEXT_EARLY_STOP_MAX_EM_PIXELS;
        /* A band is a transparent intermediate: request one actual alpha
           coverage per texel instead of averaging three ClearType channels. */
        if (!s->grayTextFactoryQueried) {
            const GUID iid = {0x0439fc60,0xca44,0x4994,{0x8d,0xee,0x3a,0x9a,0xf7,0xb7,0x32,0xec}};
            (void)IDWriteFactory_QueryInterface(s->writeFactory, &iid, (void **)&s->grayTextFactory);
            s->grayTextFactoryQueried = 1u;
        }
        renderer.grayFactory = s->grayTextFactory;
    }
#else
    (void)scrollBand;
#endif
    renderer.rasterOriginX = (FLOAT)originX;
    renderer.rasterOriginY = (FLOAT)originY;
    renderer.defaultRed = (FLOAT)node->node.textRed;
    renderer.defaultGreen = (FLOAT)node->node.textGreen;
    renderer.defaultBlue = (FLOAT)node->node.textBlue;
    renderer.defaultAlpha = (FLOAT)node->node.textAlpha;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    DWRITE_TEXT_METRICS diagnosticMetrics; memset(&diagnosticMetrics, 0, sizeof(diagnosticMetrics));
    HRESULT metricsHr = IDWriteTextLayout_GetMetrics(layout, &diagnosticMetrics);
    renderer.diagnostic.layoutMetricsHr = (int32_t)metricsHr;
    renderer.diagnostic.layoutWidthIncludingTrailingWhitespace = diagnosticMetrics.widthIncludingTrailingWhitespace;
    renderer.diagnostic.layoutHeight = diagnosticMetrics.height;
    renderer.diagnostic.layoutLineCount = diagnosticMetrics.lineCount;
#endif
    CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_OK;
    uint32_t decorStart = 0u, decorEnd = 0u;
    if (applyRuns && node->textRuns && node->textRuns[0])
        status = apply_text_run_backgrounds(s, node, runText, layout, &renderer,
            &decorStart, &decorEnd);
    HRESULT hr = status == CJGUI_INTERNAL_RENDERER_OK
        ? IDWriteTextLayout_Draw(layout, NULL, (IDWriteTextRenderer *)&renderer,
            -(FLOAT)originX, -(FLOAT)originY) : E_FAIL;
    if (hr == E_ABORT && renderer.stoppedBelowBand && SUCCEEDED(renderer.failure)) hr = S_OK;
    for (UINT i = 0; i < renderer.fontBoundsCount; ++i)
        IDWriteFontFace_Release(renderer.fontBounds[i].face);
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    renderer.diagnostic.drawHr = (int32_t)hr;
    renderer.diagnostic.rendererFailureHr = (int32_t)renderer.failure;
    s->sceneTextDiagnostic = renderer.diagnostic;
#endif
    if (status != CJGUI_INTERNAL_RENDERER_OK || FAILED(hr) || FAILED(renderer.failure)) {
        /* This bitmap is discarded, so it carries no decoration: an older record must
           not survive the failure and credit a frame that never painted the range. */
        if (layout == node->textLayout) {
            node->rasterSelectionStart16 = 0u; node->rasterSelectionEnd16 = 0u;
            node->rasterSelectionValid = 0u;
        }
        if (renderer.budgetRejected) return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        s->lastGraphicsFailure = FAILED(renderer.failure) ? renderer.failure : hr;
        if (getenv("PHAROS_WINDOWS_TEST_PROBE_FILE"))
            fprintf(stderr,"CJGUI_WINDOWS_RASTER_FAIL node=%llu draw=%08lx renderer=%08lx runs=%d size=%ux%u\n",
                (unsigned long long)node->node.nodeId,(unsigned long)hr,(unsigned long)renderer.failure,applyRuns,width,height);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (layout == node->textLayout) {
        node->rasterSelectionStart16 = decorStart;
        node->rasterSelectionEnd16 = decorEnd;
        node->rasterSelectionValid = decorEnd > decorStart ? 1u : 0u;
    }
    uint64_t maskNonzero = renderer.nonzero[0];
    uint64_t rasterFinished = cjgui_internal_renderer_owner_clock_ns();
    ++s->textRasterCount;
    s->textRasterBytes += textureBytes;
    if (rasterStarted && rasterFinished >= rasterStarted)
        s->textRasterMicros += (rasterFinished - rasterStarted) / 1000u;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    renderer.diagnostic.maskNonzero = maskNonzero;
    s->sceneTextDiagnostic = renderer.diagnostic;
#endif
    status = upload_text_texture(s, rgba, width, firstHeight, outLease);
    for (uint32_t i = 0; status == CJGUI_INTERNAL_RENDERER_OK && i < extraSliceCount; ++i) {
        CjguiWindowsTextBand *slice = &extraSlices[i];
        uint32_t row = (i + 1u) * bandRows;
        uint32_t sliceHeight = min(bandRows, height - row);
        status = upload_text_texture(s, rgba + (size_t)row * width * 4u,
            width, sliceHeight, &slice->lease);
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            slice->height = sliceHeight;
            slice->ink = renderer.nonzero[i + 1u];
        }
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        cjgui_win_release_text_texture_lease(outLease);
        for (uint32_t i = 0; i < extraSliceCount; ++i) {
            cjgui_win_release_text_texture_lease(&extraSlices[i].lease);
            extraSlices[i] = (CjguiWindowsTextBand){0};
        }
    }
    if (status == CJGUI_INTERNAL_RENDERER_OK) {
        *outWidth = width;
        *outHeight = firstHeight;
        *outNonzero = maskNonzero;
    }
    return status;
}
