/* cjgui_windows_renderer_gfx.c -- PROTOTYPE generated from cjgui_windows_renderer.c
   D3D11/DXGI 设备、交换链、管线、四边形与旋转、背景模糊、读回、场景契约测试入口（ifdef） */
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

typedef struct CjguiWindowsVertex {
    FLOAT x, y, u, v;
} CjguiWindowsVertex;

static void release_backdrop_resources(CjguiWindowsRendererSession *s) {
    if (s->backdropTargetA) { ID3D11RenderTargetView_Release(s->backdropTargetA); s->backdropTargetA = NULL; }
    if (s->backdropViewA) { ID3D11ShaderResourceView_Release(s->backdropViewA); s->backdropViewA = NULL; }
    if (s->backdropTextureA) { ID3D11Texture2D_Release(s->backdropTextureA); s->backdropTextureA = NULL; }
    if (s->backdropTargetB) { ID3D11RenderTargetView_Release(s->backdropTargetB); s->backdropTargetB = NULL; }
    if (s->backdropViewB) { ID3D11ShaderResourceView_Release(s->backdropViewB); s->backdropViewB = NULL; }
    if (s->backdropTextureB) { ID3D11Texture2D_Release(s->backdropTextureB); s->backdropTextureB = NULL; }
    s->backdropWidth = 0u;
    s->backdropHeight = 0u;
    s->backdropFormat = DXGI_FORMAT_UNKNOWN;
}

static void release_render_target(CjguiWindowsRendererSession *s) {
    release_backdrop_resources(s);
    if (s->renderTarget) {
        ID3D11RenderTargetView_Release(s->renderTarget);
        s->renderTarget = NULL;
    }
}

static void release_scene_pipeline(CjguiWindowsRendererSession *s) {
    if (s->backdropBlurPixelShader) { ID3D11PixelShader_Release(s->backdropBlurPixelShader); s->backdropBlurPixelShader = NULL; }
    if (s->sceneSampler) { ID3D11SamplerState_Release(s->sceneSampler); s->sceneSampler = NULL; }
    if (s->sceneRasterizer) { ID3D11RasterizerState_Release(s->sceneRasterizer); s->sceneRasterizer = NULL; }
    if (s->sceneBlendState) { ID3D11BlendState_Release(s->sceneBlendState); s->sceneBlendState = NULL; }
    s->quadColorValid = 0u;
    if (s->sceneColorBuffer) { ID3D11Buffer_Release(s->sceneColorBuffer); s->sceneColorBuffer = NULL; }
    if (s->sceneVertexBuffer) { ID3D11Buffer_Release(s->sceneVertexBuffer); s->sceneVertexBuffer = NULL; }
    if (s->sceneInputLayout) { ID3D11InputLayout_Release(s->sceneInputLayout); s->sceneInputLayout = NULL; }
    if (s->sceneMaskPixelShader) { ID3D11PixelShader_Release(s->sceneMaskPixelShader); s->sceneMaskPixelShader = NULL; }
    if (s->sceneSolidPixelShader) { ID3D11PixelShader_Release(s->sceneSolidPixelShader); s->sceneSolidPixelShader = NULL; }
    if (s->sceneVertexShader) { ID3D11VertexShader_Release(s->sceneVertexShader); s->sceneVertexShader = NULL; }
}

void cjgui_win_release_graphics(CjguiWindowsRendererSession *s) {
    release_render_target(s);
    release_scene_pipeline(s);
    cjgui_win_release_text_flight_queries(s);
    if (s->receiptStaging) { ID3D11Texture2D_Release(s->receiptStaging); s->receiptStaging = NULL; }
    s->receiptStagingWidth = s->receiptStagingHeight = 0u;
    if (s->swapChain) { IDXGISwapChain_Release(s->swapChain); s->swapChain = NULL; }
    if (s->context) {
        /* D3D11 defers flip-chain destruction. Release it before device
           recovery creates another chain for this same HWND. */
        ID3D11DeviceContext_ClearState(s->context);
        ID3D11DeviceContext_Flush(s->context);
    }
    if (s->context) { ID3D11DeviceContext_Release(s->context); s->context = NULL; }
    if (s->device) { ID3D11Device_Release(s->device); s->device = NULL; }
    cjgui_win_release_text_raster_scratch(s);
    if (s->writeFactory) { IDWriteFactory_Release(s->writeFactory); s->writeFactory = NULL; }
}

CjguiInternalRendererStatus cjgui_win_create_render_target(CjguiWindowsRendererSession *s) {
    if (!s || !s->device || !s->swapChain) return CJGUI_INTERNAL_RENDERER_METAL_LAYER_UNAVAILABLE;
    if (s->renderTarget) return CJGUI_INTERNAL_RENDERER_OK;
    ID3D11Texture2D *backBuffer = NULL;
    HRESULT hr = IDXGISwapChain_GetBuffer(s->swapChain, 0, &IID_ID3D11Texture2D,
        (void **)&backBuffer);
    if (FAILED(hr)) {
        s->lastGraphicsFailure = hr;
        if (cjgui_win_hresult_is_device_lost(hr)) {
            if (!s->graphicsRecoveryPending) {
                s->graphicsRecoveryPending = 1u;
                if (s->rawWakeEvent) SetEvent(s->rawWakeEvent);
            }
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    hr = ID3D11Device_CreateRenderTargetView(s->device, (ID3D11Resource *)backBuffer,
        NULL, &s->renderTarget);
    ID3D11Texture2D_Release(backBuffer);
    if (FAILED(hr) || !s->renderTarget) {
        if (FAILED(hr)) s->lastGraphicsFailure = hr;
        if (cjgui_win_hresult_is_device_lost(hr)) {
            if (!s->graphicsRecoveryPending) {
                s->graphicsRecoveryPending = 1u;
                if (s->rawWakeEvent) SetEvent(s->rawWakeEvent);
            }
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
        return CJGUI_INTERNAL_RENDERER_METAL_LAYER_UNAVAILABLE;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* The two separable blur passes reuse the scene vertex shader/input layout and
   the 16-byte scene constant buffer: color.xy is the per-tap UV step, color.z
   the Gaussian sigma and color.w the integer kernel radius. Compilation is
   optional: a scene whose blur cannot run falls back to the ABI's unblurred
   result instead of taking the whole renderer down. */
static void create_backdrop_pixel_shader(CjguiWindowsRendererSession *s) {
    static const char source[] =
        "cbuffer BlurBuffer : register(b0) { float4 color; };\n"
        "struct VSOut { float4 pos : SV_POSITION; float2 uv : TEXCOORD0; };\n"
        "Texture2D blurTexture : register(t0); SamplerState blurSampler : register(s0);\n"
        "float4 ps_blur(VSOut i) : SV_TARGET {\n"
        "  int radius = max(0, (int)color.w);\n"
        "  float4 sum = float4(0.0, 0.0, 0.0, 0.0);\n"
        "  float weightSum = 0.0;\n"
        "  [loop] for (int k = -radius; k <= radius; ++k) {\n"
        "    float w = exp(-0.5 * (float)(k * k) / (color.z * color.z));\n"
        "    sum += blurTexture.SampleLevel(blurSampler, i.uv + color.xy * (float)k, 0.0) * w;\n"
        "    weightSum += w;\n"
        "  }\n"
        "  return sum / weightSum;\n"
        "}\n";
    ID3DBlob *blur = NULL, *errors = NULL;
    HRESULT hr = D3DCompile(source, sizeof(source) - 1u, "cjgui-windows-backdrop.hlsl",
        NULL, NULL, "ps_blur", "ps_4_0", D3DCOMPILE_ENABLE_STRICTNESS, 0, &blur, &errors);
    if (SUCCEEDED(hr) && blur) {
        hr = ID3D11Device_CreatePixelShader(s->device, ID3D10Blob_GetBufferPointer(blur),
            ID3D10Blob_GetBufferSize(blur), NULL, &s->backdropBlurPixelShader);
        if (FAILED(hr)) s->backdropBlurPixelShader = NULL;
    }
    if (blur) ID3D10Blob_Release(blur);
    if (errors) ID3D10Blob_Release(errors);
}

static HRESULT create_backdrop_texture(CjguiWindowsRendererSession *s,
    const D3D11_TEXTURE2D_DESC *desc, ID3D11Texture2D **texture,
    ID3D11ShaderResourceView **view, ID3D11RenderTargetView **target) {
    HRESULT hr = ID3D11Device_CreateTexture2D(s->device, desc, NULL, texture);
    if (SUCCEEDED(hr)) hr = ID3D11Device_CreateShaderResourceView(s->device,
        (ID3D11Resource *)*texture, NULL, view);
    if (SUCCEEDED(hr)) hr = ID3D11Device_CreateRenderTargetView(s->device,
        (ID3D11Resource *)*texture, NULL, target);
    return hr;
}

/* Lazily allocate the full-target ping-pong textures. Full-target storage keeps
   the final composite a plain 1:1 textured quad over the node rectangle, the
   same coordinate model as images, and only the requested sub-rectangles are
   copied/blurred each frame. */
static CjguiInternalRendererStatus ensure_backdrop_resources(CjguiWindowsRendererSession *s) {
    if (!s || !s->device || !s->renderTarget) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ID3D11Resource *resource = NULL;
    ID3D11Texture2D *backbuffer = NULL;
    ID3D11RenderTargetView_GetResource(s->renderTarget, &resource);
    if (resource) {
        (void)ID3D11Resource_QueryInterface(resource, &IID_ID3D11Texture2D, (void **)&backbuffer);
        ID3D11Resource_Release(resource);
    }
    if (!backbuffer) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    D3D11_TEXTURE2D_DESC source;
    memset(&source, 0, sizeof(source));
    ID3D11Texture2D_GetDesc(backbuffer, &source);
    ID3D11Texture2D_Release(backbuffer);
    if (!source.Width || !source.Height || source.Format == DXGI_FORMAT_UNKNOWN ||
        source.SampleDesc.Count != 1u) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (s->backdropTextureA && s->backdropTextureB &&
        s->backdropWidth == source.Width && s->backdropHeight == source.Height &&
        s->backdropFormat == source.Format) return CJGUI_INTERNAL_RENDERER_OK;
    release_backdrop_resources(s);
    D3D11_TEXTURE2D_DESC desc;
    memset(&desc, 0, sizeof(desc));
    desc.Width = source.Width;
    desc.Height = source.Height;
    desc.MipLevels = 1u;
    desc.ArraySize = 1u;
    desc.Format = source.Format;
    desc.SampleDesc.Count = 1u;
    desc.SampleDesc.Quality = 0u;
    desc.Usage = D3D11_USAGE_DEFAULT;
    desc.BindFlags = D3D11_BIND_SHADER_RESOURCE | D3D11_BIND_RENDER_TARGET;
    HRESULT hr = create_backdrop_texture(s, &desc, &s->backdropTextureA,
        &s->backdropViewA, &s->backdropTargetA);
    if (SUCCEEDED(hr)) hr = create_backdrop_texture(s, &desc, &s->backdropTextureB,
        &s->backdropViewB, &s->backdropTargetB);
    if (FAILED(hr)) {
        s->lastGraphicsFailure = hr;
        release_backdrop_resources(s);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    s->backdropWidth = source.Width;
    s->backdropHeight = source.Height;
    s->backdropFormat = source.Format;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus create_scene_pipeline(CjguiWindowsRendererSession *s) {
    static const char source[] =
        "cbuffer ColorBuffer : register(b0) { float4 color; };\n"
        "struct VSIn { float2 pos : POSITION; float2 uv : TEXCOORD0; };\n"
        "struct VSOut { float4 pos : SV_POSITION; float2 uv : TEXCOORD0; };\n"
        "VSOut vs_main(VSIn i) { VSOut o; o.pos=float4(i.pos,0,1); o.uv=i.uv; return o; }\n"
        "float4 ps_solid(VSOut i) : SV_TARGET { return color; }\n"
        "Texture2D maskTexture : register(t0); SamplerState maskSampler : register(s0);\n"
        "float4 ps_mask(VSOut i) : SV_TARGET { float4 t=maskTexture.Sample(maskSampler,i.uv); return float4(t.rgb*color.rgb,t.a*color.a); }\n";
    ID3DBlob *vs = NULL, *solid = NULL, *mask = NULL, *errors = NULL;
    HRESULT hr = D3DCompile(source, sizeof(source) - 1u, "cjgui-windows-scene.hlsl",
        NULL, NULL, "vs_main", "vs_4_0", D3DCOMPILE_ENABLE_STRICTNESS, 0, &vs, &errors);
    if (FAILED(hr)) goto failed;
    if (errors) { ID3D10Blob_Release(errors); errors = NULL; }
    hr = D3DCompile(source, sizeof(source) - 1u, "cjgui-windows-scene.hlsl",
        NULL, NULL, "ps_solid", "ps_4_0", D3DCOMPILE_ENABLE_STRICTNESS, 0, &solid, &errors);
    if (FAILED(hr)) goto failed;
    if (errors) { ID3D10Blob_Release(errors); errors = NULL; }
    hr = D3DCompile(source, sizeof(source) - 1u, "cjgui-windows-scene.hlsl",
        NULL, NULL, "ps_mask", "ps_4_0", D3DCOMPILE_ENABLE_STRICTNESS, 0, &mask, &errors);
    if (FAILED(hr)) goto failed;
    hr = ID3D11Device_CreateVertexShader(s->device, ID3D10Blob_GetBufferPointer(vs),
        ID3D10Blob_GetBufferSize(vs), NULL, &s->sceneVertexShader);
    if (SUCCEEDED(hr)) hr = ID3D11Device_CreatePixelShader(s->device,
        ID3D10Blob_GetBufferPointer(solid), ID3D10Blob_GetBufferSize(solid), NULL,
        &s->sceneSolidPixelShader);
    if (SUCCEEDED(hr)) hr = ID3D11Device_CreatePixelShader(s->device,
        ID3D10Blob_GetBufferPointer(mask), ID3D10Blob_GetBufferSize(mask), NULL,
        &s->sceneMaskPixelShader);
    if (SUCCEEDED(hr)) {
        const D3D11_INPUT_ELEMENT_DESC elements[] = {
            {"POSITION", 0, DXGI_FORMAT_R32G32_FLOAT, 0, 0, D3D11_INPUT_PER_VERTEX_DATA, 0},
            {"TEXCOORD", 0, DXGI_FORMAT_R32G32_FLOAT, 0, 8, D3D11_INPUT_PER_VERTEX_DATA, 0}
        };
        hr = ID3D11Device_CreateInputLayout(s->device, elements, 2,
            ID3D10Blob_GetBufferPointer(vs), ID3D10Blob_GetBufferSize(vs), &s->sceneInputLayout);
    }
    if (SUCCEEDED(hr)) {
        D3D11_BUFFER_DESC desc; memset(&desc, 0, sizeof(desc));
        desc.ByteWidth = sizeof(CjguiWindowsVertex) * 4u;
        desc.Usage = D3D11_USAGE_DYNAMIC; desc.BindFlags = D3D11_BIND_VERTEX_BUFFER;
        desc.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
        hr = ID3D11Device_CreateBuffer(s->device, &desc, NULL, &s->sceneVertexBuffer);
    }
    if (SUCCEEDED(hr)) {
        D3D11_BUFFER_DESC desc; memset(&desc, 0, sizeof(desc));
        desc.ByteWidth = 16u; desc.Usage = D3D11_USAGE_DYNAMIC;
        desc.BindFlags = D3D11_BIND_CONSTANT_BUFFER; desc.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
        hr = ID3D11Device_CreateBuffer(s->device, &desc, NULL, &s->sceneColorBuffer);
    }
    if (SUCCEEDED(hr)) {
        D3D11_BLEND_DESC desc; memset(&desc, 0, sizeof(desc));
        desc.RenderTarget[0].BlendEnable = TRUE;
        desc.RenderTarget[0].SrcBlend = D3D11_BLEND_SRC_ALPHA;
        desc.RenderTarget[0].DestBlend = D3D11_BLEND_INV_SRC_ALPHA;
        desc.RenderTarget[0].BlendOp = D3D11_BLEND_OP_ADD;
        desc.RenderTarget[0].SrcBlendAlpha = D3D11_BLEND_ONE;
        desc.RenderTarget[0].DestBlendAlpha = D3D11_BLEND_INV_SRC_ALPHA;
        desc.RenderTarget[0].BlendOpAlpha = D3D11_BLEND_OP_ADD;
        desc.RenderTarget[0].RenderTargetWriteMask = D3D11_COLOR_WRITE_ENABLE_ALL;
        hr = ID3D11Device_CreateBlendState(s->device, &desc, &s->sceneBlendState);
    }
    if (SUCCEEDED(hr)) {
        D3D11_RASTERIZER_DESC desc; memset(&desc, 0, sizeof(desc));
        desc.FillMode = D3D11_FILL_SOLID; desc.CullMode = D3D11_CULL_NONE;
        desc.DepthClipEnable = TRUE; desc.ScissorEnable = TRUE;
        hr = ID3D11Device_CreateRasterizerState(s->device, &desc, &s->sceneRasterizer);
    }
    if (SUCCEEDED(hr)) {
        D3D11_SAMPLER_DESC desc; memset(&desc, 0, sizeof(desc));
        desc.Filter = D3D11_FILTER_MIN_MAG_LINEAR_MIP_POINT;
        desc.AddressU = D3D11_TEXTURE_ADDRESS_CLAMP; desc.AddressV = D3D11_TEXTURE_ADDRESS_CLAMP;
        desc.AddressW = D3D11_TEXTURE_ADDRESS_CLAMP; desc.ComparisonFunc = D3D11_COMPARISON_NEVER;
        desc.MaxLOD = D3D11_FLOAT32_MAX;
        hr = ID3D11Device_CreateSamplerState(s->device, &desc, &s->sceneSampler);
    }
    if (vs) ID3D10Blob_Release(vs); if (solid) ID3D10Blob_Release(solid);
    if (mask) ID3D10Blob_Release(mask); if (errors) ID3D10Blob_Release(errors);
    if (FAILED(hr)) {
        s->lastGraphicsFailure = hr;
        release_scene_pipeline(s);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    create_backdrop_pixel_shader(s);
    return CJGUI_INTERNAL_RENDERER_OK;
failed:
    s->lastGraphicsFailure = hr;
    if (vs) ID3D10Blob_Release(vs); if (solid) ID3D10Blob_Release(solid);
    if (mask) ID3D10Blob_Release(mask); if (errors) ID3D10Blob_Release(errors);
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

void cjgui_win_bind_scene_pipeline(CjguiWindowsRendererSession *s) {
    s->quadColorValid = 0u;
    UINT stride = sizeof(CjguiWindowsVertex), offset = 0;
    FLOAT factors[4] = {0, 0, 0, 0};
    ID3D11DeviceContext_IASetInputLayout(s->context, s->sceneInputLayout);
    ID3D11DeviceContext_IASetVertexBuffers(s->context, 0, 1, &s->sceneVertexBuffer, &stride, &offset);
    ID3D11DeviceContext_IASetPrimitiveTopology(s->context, D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP);
    ID3D11DeviceContext_VSSetShader(s->context, s->sceneVertexShader, NULL, 0);
    ID3D11DeviceContext_RSSetState(s->context, s->sceneRasterizer);
    ID3D11DeviceContext_OMSetBlendState(s->context, s->sceneBlendState, factors, 0xffffffffu);
    ID3D11DeviceContext_PSSetSamplers(s->context, 0, 1, &s->sceneSampler);
}

static CjguiInternalRendererStatus bind_quad_color(CjguiWindowsRendererSession *s,
    const FLOAT color[4]) {
    if (s->quadColorValid && memcmp(s->lastQuadColor, color, sizeof(s->lastQuadColor)) == 0)
        return CJGUI_INTERNAL_RENDERER_OK;
    D3D11_MAPPED_SUBRESOURCE mapped;
    HRESULT hr = ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)s->sceneColorBuffer,
        0, D3D11_MAP_WRITE_DISCARD, 0, &mapped);
    if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    memcpy(mapped.pData, color, sizeof(s->lastQuadColor));
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)s->sceneColorBuffer, 0);
    ID3D11DeviceContext_PSSetConstantBuffers(s->context, 0, 1, &s->sceneColorBuffer);
    memcpy(s->lastQuadColor, color, sizeof(s->lastQuadColor));
    s->quadColorValid = 1u;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus draw_scene_quad(CjguiWindowsRendererSession *s,
    FLOAT x, FLOAT y, FLOAT width, FLOAT height, const FLOAT color[4],
    ID3D11ShaderResourceView *maskView) {
    if (!s || !s->context || !s->width || !s->height || width <= 0.0f || height <= 0.0f)
        return CJGUI_INTERNAL_RENDERER_OK;
    FLOAT left = 2.0f * x / (FLOAT)s->width - 1.0f;
    FLOAT right = 2.0f * (x + width) / (FLOAT)s->width - 1.0f;
    FLOAT top = 1.0f - 2.0f * y / (FLOAT)s->height;
    FLOAT bottom = 1.0f - 2.0f * (y + height) / (FLOAT)s->height;
    const CjguiWindowsVertex vertices[4] = {
        {left, top, 0.0f, 0.0f}, {right, top, 1.0f, 0.0f},
        {left, bottom, 0.0f, 1.0f}, {right, bottom, 1.0f, 1.0f}
    };
    D3D11_MAPPED_SUBRESOURCE mapped;
    HRESULT hr = ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)s->sceneVertexBuffer,
        0, D3D11_MAP_WRITE_DISCARD, 0, &mapped);
    if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    memcpy(mapped.pData, vertices, sizeof(vertices));
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)s->sceneVertexBuffer, 0);
    CjguiInternalRendererStatus colorStatus = bind_quad_color(s, color);
    if (colorStatus != CJGUI_INTERNAL_RENDERER_OK) return colorStatus;
    ID3D11DeviceContext_PSSetShader(s->context,
        maskView ? s->sceneMaskPixelShader : s->sceneSolidPixelShader, NULL, 0);
    ID3D11DeviceContext_PSSetShaderResources(s->context, 0, 1, &maskView);
    ID3D11DeviceContext_Draw(s->context, 4, 0);
    if (maskView) {
        ID3D11ShaderResourceView *none = NULL;
        ID3D11DeviceContext_PSSetShaderResources(s->context, 0, 1, &none);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Paint-only rotation and geometry-sidecar scale around the node centre. A
// zero angle with scale 1/1 keeps the legacy axis-aligned submission
// byte-identical; any finite rotation or non-identity scale takes the corner
// path. Order matches macOS/Linux: scale first, then rotate, both about the
// same visual centre. Clipping and hit testing stay unrotated by contract.

CjguiWindowsRotation cjgui_win_node_rotation(const CjguiInternalRendererComposableNode *node,
                                                   const CjguiInternalRendererComposableGeometry *geometry,
                                                   FLOAT x, FLOAT y, FLOAT width, FLOAT height) {
    CjguiWindowsRotation r = {0, 0.0, 0.0, 1.0, 1.0, 1.0, 0.0};
    double scaleX = 1.0, scaleY = 1.0;
    if (geometry) {
        if (isfinite(geometry->scaleX) && geometry->scaleX > 0.0) scaleX = geometry->scaleX;
        if (isfinite(geometry->scaleY) && geometry->scaleY > 0.0) scaleY = geometry->scaleY;
    }
    int rotates = node && isfinite(node->rotateDegrees) && node->rotateDegrees != 0.0;
    if (!rotates && scaleX == 1.0 && scaleY == 1.0) return r;
    r.active = 1;
    r.cx = (double)x + (double)width / 2.0;
    r.cy = (double)y + (double)height / 2.0;
    r.scaleX = scaleX;
    r.scaleY = scaleY;
    if (rotates) {
        const double radians = node->rotateDegrees * 3.14159265358979323846 / 180.0;
        r.cosValue = cos(radians);
        r.sinValue = sin(radians);
    }
    return r;
}

static void windows_rotate_point(const CjguiWindowsRotation *r, double x, double y,
                                 FLOAT *outX, FLOAT *outY) {
    if (!r || !r->active) { *outX = (FLOAT)x; *outY = (FLOAT)y; return; }
    const double dx = (x - r->cx) * r->scaleX, dy = (y - r->cy) * r->scaleY;
    *outX = (FLOAT)(r->cx + dx * r->cosValue - dy * r->sinValue);
    *outY = (FLOAT)(r->cy + dx * r->sinValue + dy * r->cosValue);
}

CjguiInternalRendererStatus cjgui_win_draw_scene_quad_rotated(CjguiWindowsRendererSession *s,
    FLOAT x, FLOAT y, FLOAT width, FLOAT height, const FLOAT color[4],
    ID3D11ShaderResourceView *maskView, const CjguiWindowsRotation *rotation) {
    if (!rotation || !rotation->active)
        return draw_scene_quad(s, x, y, width, height, color, maskView);
    if (!s || !s->context || !s->width || !s->height || width <= 0.0f || height <= 0.0f)
        return CJGUI_INTERNAL_RENDERER_OK;
    FLOAT x0, y0, x1, y1, x2, y2, x3, y3;
    windows_rotate_point(rotation, x, y, &x0, &y0);
    windows_rotate_point(rotation, x + width, y, &x1, &y1);
    windows_rotate_point(rotation, x, y + height, &x2, &y2);
    windows_rotate_point(rotation, x + width, y + height, &x3, &y3);
    const CjguiWindowsVertex vertices[4] = {
        {2.0f * x0 / (FLOAT)s->width - 1.0f, 1.0f - 2.0f * y0 / (FLOAT)s->height, 0.0f, 0.0f},
        {2.0f * x1 / (FLOAT)s->width - 1.0f, 1.0f - 2.0f * y1 / (FLOAT)s->height, 1.0f, 0.0f},
        {2.0f * x2 / (FLOAT)s->width - 1.0f, 1.0f - 2.0f * y2 / (FLOAT)s->height, 0.0f, 1.0f},
        {2.0f * x3 / (FLOAT)s->width - 1.0f, 1.0f - 2.0f * y3 / (FLOAT)s->height, 1.0f, 1.0f}
    };
    D3D11_MAPPED_SUBRESOURCE mapped;
    HRESULT hr = ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)s->sceneVertexBuffer,
        0, D3D11_MAP_WRITE_DISCARD, 0, &mapped);
    if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    memcpy(mapped.pData, vertices, sizeof(vertices));
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)s->sceneVertexBuffer, 0);
    CjguiInternalRendererStatus colorStatus = bind_quad_color(s, color);
    if (colorStatus != CJGUI_INTERNAL_RENDERER_OK) return colorStatus;
    ID3D11DeviceContext_PSSetShader(s->context,
        maskView ? s->sceneMaskPixelShader : s->sceneSolidPixelShader, NULL, 0);
    ID3D11DeviceContext_PSSetShaderResources(s->context, 0, 1, &maskView);
    ID3D11DeviceContext_Draw(s->context, 4, 0);
    if (maskView) {
        ID3D11ShaderResourceView *none = NULL;
        ID3D11DeviceContext_PSSetShaderResources(s->context, 0, 1, &none);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* One separable Gaussian pass. The destination is a target-sized texture, so
   the quad covers the pixel rectangle 1:1 and UVs equal pixel/size; only the
   requested rectangle is written (scissor + geometry). */
static CjguiInternalRendererStatus draw_windows_blur_pass(CjguiWindowsRendererSession *s,
    ID3D11RenderTargetView *target, ID3D11ShaderResourceView *source,
    LONG left, LONG top, LONG right, LONG bottom,
    FLOAT stepU, FLOAT stepV, FLOAT sigma, FLOAT radius) {
    if (!s || !s->context || !target || !source || !s->sceneVertexBuffer ||
        !s->sceneColorBuffer || s->width == 0u || s->height == 0u)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ID3D11DeviceContext_OMSetRenderTargets(s->context, 1, &target, NULL);
    D3D11_VIEWPORT viewport = {0.0f, 0.0f, (FLOAT)s->width, (FLOAT)s->height, 0.0f, 1.0f};
    ID3D11DeviceContext_RSSetViewports(s->context, 1, &viewport);
    D3D11_RECT scissor = {left, top, right, bottom};
    ID3D11DeviceContext_RSSetScissorRects(s->context, 1, &scissor);
    const FLOAT uvLeft = (FLOAT)left / (FLOAT)s->width;
    const FLOAT uvTop = (FLOAT)top / (FLOAT)s->height;
    const FLOAT uvRight = (FLOAT)right / (FLOAT)s->width;
    const FLOAT uvBottom = (FLOAT)bottom / (FLOAT)s->height;
    const CjguiWindowsVertex vertices[4] = {
        {2.0f * (FLOAT)left / (FLOAT)s->width - 1.0f,
            1.0f - 2.0f * (FLOAT)top / (FLOAT)s->height, uvLeft, uvTop},
        {2.0f * (FLOAT)right / (FLOAT)s->width - 1.0f,
            1.0f - 2.0f * (FLOAT)top / (FLOAT)s->height, uvRight, uvTop},
        {2.0f * (FLOAT)left / (FLOAT)s->width - 1.0f,
            1.0f - 2.0f * (FLOAT)bottom / (FLOAT)s->height, uvLeft, uvBottom},
        {2.0f * (FLOAT)right / (FLOAT)s->width - 1.0f,
            1.0f - 2.0f * (FLOAT)bottom / (FLOAT)s->height, uvRight, uvBottom}
    };
    D3D11_MAPPED_SUBRESOURCE mapped;
    HRESULT hr = ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)s->sceneVertexBuffer,
        0, D3D11_MAP_WRITE_DISCARD, 0, &mapped);
    if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    memcpy(mapped.pData, vertices, sizeof(vertices));
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)s->sceneVertexBuffer, 0);
    FLOAT constants[4] = {stepU, stepV, sigma, radius};
    hr = ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)s->sceneColorBuffer,
        0, D3D11_MAP_WRITE_DISCARD, 0, &mapped);
    if (FAILED(hr)) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    s->quadColorValid = 0u;
    memcpy(mapped.pData, constants, sizeof(constants));
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)s->sceneColorBuffer, 0);
    ID3D11DeviceContext_PSSetConstantBuffers(s->context, 0, 1, &s->sceneColorBuffer);
    ID3D11DeviceContext_PSSetShader(s->context, s->backdropBlurPixelShader, NULL, 0);
    ID3D11DeviceContext_PSSetShaderResources(s->context, 0, 1, &source);
    ID3D11DeviceContext_Draw(s->context, 4, 0);
    ID3D11ShaderResourceView *none = NULL;
    ID3D11DeviceContext_PSSetShaderResources(s->context, 0, 1, &none);
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* Slow path for effectBackdropBlurRadiusPoints in 1..16. The already-painted
   frame is sampled from the back buffer, Gaussian-blurred horizontally then
   vertically in the node's expanded pixel rect (sigma = radius*scale/2,
   halo = ceil(3*sigma), exactly the shared desktop contract), and composited
   under the node rectangle before the node's own fill/border/image/text draw.
   Every failure (non-opaque clear, kernel limit, allocation, map) leaves the
   frame unblurred and keeps the node painting, matching the ABI's unblurred
   fallback instead of inventing an approximate effect. */
void cjgui_win_draw_windows_backdrop_blur(CjguiWindowsRendererSession *s,
    const CjguiInternalRendererComposableNode *node, FLOAT x, FLOAT y, FLOAT width,
    FLOAT height, FLOAT groupOpacity, const CjguiWindowsRotation *rotation,
    const D3D11_RECT *clip) {
    if (!s || !node || !clip || width <= 0.0f || height <= 0.0f) return;
    const uint32_t requested = node->effectBackdropBlurRadiusPoints;
    if (requested == 0u || requested > 16u) return;
    /* A translucent clear has no stable backdrop; the reference implementation
       deliberately keeps the unblurred path here. */
    if (!(s->clearAlpha >= 1.0)) return;
    if (!s->backdropBlurPixelShader || !s->sceneVertexShader || !s->sceneInputLayout ||
        !s->sceneVertexBuffer || !s->sceneColorBuffer || !s->sceneSampler ||
        !s->sceneRasterizer || !s->sceneBlendState || !s->renderTarget) return;
    if (ensure_backdrop_resources(s) != CJGUI_INTERNAL_RENDERER_OK) return;
    const FLOAT scale = (FLOAT)(s->dpi ? s->dpi : 96u) / 96.0f;
    const FLOAT sigma = (FLOAT)requested * scale / 2.0f;
    if (!isfinite((double)sigma) || sigma <= 0.0f) return;
    const FLOAT haloValue = ceilf(3.0f * sigma);
    if (!(haloValue >= 1.0f) || haloValue > 48.0f) return;
    const LONG halo = (LONG)haloValue;
    double minX = (double)x, minY = (double)y;
    double maxX = (double)x + (double)width, maxY = (double)y + (double)height;
    if (rotation && rotation->active) {
        const double corners[4][2] = {
            {(double)x, (double)y},
            {(double)x + (double)width, (double)y},
            {(double)x, (double)y + (double)height},
            {(double)x + (double)width, (double)y + (double)height}
        };
        minX = minY = DBL_MAX;
        maxX = maxY = -DBL_MAX;
        for (uint32_t corner = 0u; corner < 4u; ++corner) {
            FLOAT rotatedX = 0.0f, rotatedY = 0.0f;
            windows_rotate_point(rotation, corners[corner][0], corners[corner][1],
                &rotatedX, &rotatedY);
            if ((double)rotatedX < minX) minX = (double)rotatedX;
            if ((double)rotatedY < minY) minY = (double)rotatedY;
            if ((double)rotatedX > maxX) maxX = (double)rotatedX;
            if ((double)rotatedY > maxY) maxY = (double)rotatedY;
        }
    }
    LONG qx = (LONG)floor(minX), qy = (LONG)floor(minY);
    LONG right = (LONG)ceil(maxX), bottom = (LONG)ceil(maxY);
    if (qx < 0) qx = 0;
    if (qy < 0) qy = 0;
    if (qx < clip->left) qx = clip->left;
    if (qy < clip->top) qy = clip->top;
    if (right > (LONG)s->width) right = (LONG)s->width;
    if (bottom > (LONG)s->height) bottom = (LONG)s->height;
    if (right > clip->right) right = clip->right;
    if (bottom > clip->bottom) bottom = clip->bottom;
    if (right <= qx || bottom <= qy) return;
    LONG expLeft = qx > halo ? qx - halo : 0;
    LONG expTop = qy > halo ? qy - halo : 0;
    LONG expRight = right + halo < (LONG)s->width ? right + halo : (LONG)s->width;
    LONG expBottom = bottom + halo < (LONG)s->height ? bottom + halo : (LONG)s->height;
    ID3D11Resource *resource = NULL;
    ID3D11Texture2D *backbuffer = NULL;
    ID3D11RenderTargetView_GetResource(s->renderTarget, &resource);
    if (resource) {
        (void)ID3D11Resource_QueryInterface(resource, &IID_ID3D11Texture2D, (void **)&backbuffer);
        ID3D11Resource_Release(resource);
    }
    if (!backbuffer) return;
    /* Copy only the expanded ROI. The sampler clamps at texture edges, and both
       passes read only pixels inside this box (the halo is carried explicitly),
       so untouched texels are never sampled. */
    ID3D11ShaderResourceView *noSource = NULL;
    ID3D11DeviceContext_PSSetShaderResources(s->context, 0, 1, &noSource);
    ID3D11DeviceContext_OMSetRenderTargets(s->context, 0, NULL, NULL);
    const D3D11_BOX box = {(UINT)expLeft, (UINT)expTop, 0u,
                           (UINT)expRight, (UINT)expBottom, 1u};
    ID3D11DeviceContext_CopySubresourceRegion(s->context,
        (ID3D11Resource *)s->backdropTextureA, 0u, (UINT)expLeft, (UINT)expTop, 0u,
        (ID3D11Resource *)backbuffer, 0u, &box);
    ID3D11Texture2D_Release(backbuffer);
    UINT stride = sizeof(CjguiWindowsVertex), offset = 0u;
    FLOAT factors[4] = {0.0f, 0.0f, 0.0f, 0.0f};
    ID3D11DeviceContext_IASetInputLayout(s->context, s->sceneInputLayout);
    ID3D11DeviceContext_IASetVertexBuffers(s->context, 0, 1, &s->sceneVertexBuffer,
        &stride, &offset);
    ID3D11DeviceContext_IASetPrimitiveTopology(s->context,
        D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP);
    ID3D11DeviceContext_VSSetShader(s->context, s->sceneVertexShader, NULL, 0);
    ID3D11DeviceContext_RSSetState(s->context, s->sceneRasterizer);
    ID3D11DeviceContext_OMSetBlendState(s->context, NULL, factors, 0xffffffffu);
    ID3D11DeviceContext_PSSetSamplers(s->context, 0, 1, &s->sceneSampler);
    CjguiInternalRendererStatus status = draw_windows_blur_pass(s, s->backdropTargetB,
        s->backdropViewA, qx, expTop, right, expBottom,
        1.0f / (FLOAT)s->width, 0.0f, sigma, (FLOAT)halo);
    if (status == CJGUI_INTERNAL_RENDERER_OK)
        status = draw_windows_blur_pass(s, s->backdropTargetA, s->backdropViewB,
            qx, qy, right, bottom, 0.0f, 1.0f / (FLOAT)s->height, sigma, (FLOAT)halo);
    ID3D11DeviceContext_OMSetRenderTargets(s->context, 1, &s->renderTarget, NULL);
    D3D11_VIEWPORT viewport = {0.0f, 0.0f, (FLOAT)s->width, (FLOAT)s->height, 0.0f, 1.0f};
    ID3D11DeviceContext_RSSetViewports(s->context, 1, &viewport);
    ID3D11DeviceContext_RSSetScissorRects(s->context, 1, clip);
    ID3D11DeviceContext_OMSetBlendState(s->context, s->sceneBlendState, factors, 0xffffffffu);
    if (status == CJGUI_INTERNAL_RENDERER_OK) {
        /* Group opacity fades the sampled backdrop into the original backdrop
           (the reference multiplies its whole composite by the group alpha). A
           radius-only effect group passes 1 and replaces the rect exactly. */
        FLOAT white[4] = {1.0f, 1.0f, 1.0f, groupOpacity};
        (void)cjgui_win_draw_scene_quad_rotated(s, x, y, width, height, white, s->backdropViewA,
            rotation);
    }
}

CjguiInternalRendererStatus cjgui_win_readback_scene_pixel_counts(CjguiWindowsRendererSession *s,
    uint64_t *outNonClear, uint64_t *outDark) {
    if (!s || !outNonClear || !outDark || !s->renderTarget || !s->device || !s->context)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNonClear = 0u; *outDark = 0u;
    ID3D11Resource *resource = NULL;
    ID3D11RenderTargetView_GetResource(s->renderTarget, &resource);
    if (!resource) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    ID3D11Texture2D *source = NULL;
    HRESULT hr = ID3D11Resource_QueryInterface(resource, &IID_ID3D11Texture2D, (void **)&source);
    ID3D11Resource_Release(resource);
    if (FAILED(hr) || !source) { s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; }
    D3D11_TEXTURE2D_DESC desc; memset(&desc, 0, sizeof(desc));
    ID3D11Texture2D_GetDesc(source, &desc);
    desc.Usage = D3D11_USAGE_STAGING; desc.BindFlags = 0u;
    desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ; desc.MiscFlags = 0u;
    ID3D11Texture2D *staging = NULL;
    hr = ID3D11Device_CreateTexture2D(s->device, &desc, NULL, &staging);
    if (FAILED(hr) || !staging) {
        ID3D11Texture2D_Release(source); s->lastGraphicsFailure = hr;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    ID3D11DeviceContext_CopyResource(s->context, (ID3D11Resource *)staging,
        (ID3D11Resource *)source);
    D3D11_MAPPED_SUBRESOURCE mapped; memset(&mapped, 0, sizeof(mapped));
    hr = ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)staging, 0,
        D3D11_MAP_READ, 0u, &mapped);
    if (FAILED(hr)) {
        ID3D11Texture2D_Release(staging); ID3D11Texture2D_Release(source);
        s->lastGraphicsFailure = hr; return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    uint8_t expected[3] = {
        (uint8_t)lrint(fmax(0.0, fmin(1.0, s->clearBlue)) * 255.0),
        (uint8_t)lrint(fmax(0.0, fmin(1.0, s->clearGreen)) * 255.0),
        (uint8_t)lrint(fmax(0.0, fmin(1.0, s->clearRed)) * 255.0)
    };
    const uint8_t *base = (const uint8_t *)mapped.pData;
    for (UINT y = 0; y < desc.Height; ++y) {
        const uint8_t *row = base + (size_t)y * mapped.RowPitch;
        for (UINT x = 0; x < desc.Width; ++x) {
            const uint8_t *pixel = row + (size_t)x * 4u;
            int deltaB = abs((int)pixel[0] - expected[0]);
            int deltaG = abs((int)pixel[1] - expected[1]);
            int deltaR = abs((int)pixel[2] - expected[2]);
            if (deltaB > 4 || deltaG > 4 || deltaR > 4) ++*outNonClear;
            if (pixel[0] < 150u && pixel[1] < 150u && pixel[2] < 150u) ++*outDark;
        }
    }
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)staging, 0);
    ID3D11Texture2D_Release(staging); ID3D11Texture2D_Release(source);
    return CJGUI_INTERNAL_RENDERER_OK;
}

#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
int cjgui_windows_scene_contract_readback_counts(uint64_t token,
    uint64_t *outNonClear, uint64_t *outDark, uint64_t *outMaskPixels) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK ||
        !outNonClear || !outDark || !outMaskPixels || !s->frameIndex) return 0;
    *outNonClear = s->sceneReadbackNonClearPixelCount;
    *outDark = s->sceneReadbackDarkPixelCount;
    *outMaskPixels = s->acceptedScene.count && s->acceptedScene.nodes[0].hasNode
        ? s->acceptedScene.nodes[0].textMaskNonzeroPixels : 0u;
    return 1;
}

int cjgui_windows_scene_contract_text_diagnostic(uint64_t token,
    CjguiWindowsSceneContractTextDiagnostic *outDiagnostic) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !outDiagnostic) return 0;
    *outDiagnostic = s->sceneTextDiagnostic;
    return 1;
}

int cjgui_windows_scene_contract_readback_text_texture(uint64_t token, uint64_t *outNonzero) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !outNonzero ||
        !s->acceptedScene.count || !s->acceptedScene.nodes[0].textTexture) return 0;
    *outNonzero = 0u;
    ID3D11Texture2D *source = s->acceptedScene.nodes[0].textTexture;
    D3D11_TEXTURE2D_DESC desc; memset(&desc, 0, sizeof(desc));
    ID3D11Texture2D_GetDesc(source, &desc);
    desc.Usage = D3D11_USAGE_STAGING; desc.BindFlags = 0u;
    desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ; desc.MiscFlags = 0u;
    ID3D11Texture2D *staging = NULL;
    HRESULT hr = ID3D11Device_CreateTexture2D(s->device, &desc, NULL, &staging);
    if (FAILED(hr) || !staging) return 0;
    ID3D11DeviceContext_CopyResource(s->context, (ID3D11Resource *)staging,
        (ID3D11Resource *)source);
    D3D11_MAPPED_SUBRESOURCE mapped; memset(&mapped, 0, sizeof(mapped));
    hr = ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)staging, 0,
        D3D11_MAP_READ, 0u, &mapped);
    if (FAILED(hr)) { ID3D11Texture2D_Release(staging); return 0; }
    const uint8_t *base = (const uint8_t *)mapped.pData;
    for (UINT y = 0; y < desc.Height; ++y) {
        const uint8_t *row = base + (size_t)y * mapped.RowPitch;
        for (UINT x = 0; x < desc.Width; ++x) if (row[x] != 0u) ++*outNonzero;
    }
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)staging, 0);
    ID3D11Texture2D_Release(staging);
    s->sceneTextDiagnostic.textureNonzero = *outNonzero;
    return 1;
}

int cjgui_windows_scene_contract_readback_color_counts(uint64_t token,
    uint64_t *outRedPixels, uint64_t *outGreenPixels) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !outRedPixels ||
        !outGreenPixels || !s->renderTarget) return 0;
    *outRedPixels = 0u;
    *outGreenPixels = 0u;
    ID3D11Resource *resource = NULL;
    ID3D11RenderTargetView_GetResource(s->renderTarget, &resource);
    if (!resource) return 0;
    ID3D11Texture2D *source = NULL;
    HRESULT hr = ID3D11Resource_QueryInterface(resource, &IID_ID3D11Texture2D,
        (void **)&source);
    ID3D11Resource_Release(resource);
    if (FAILED(hr) || !source) return 0;
    D3D11_TEXTURE2D_DESC desc; memset(&desc, 0, sizeof(desc));
    ID3D11Texture2D_GetDesc(source, &desc);
    desc.Usage = D3D11_USAGE_STAGING;
    desc.BindFlags = 0u;
    desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    desc.MiscFlags = 0u;
    ID3D11Texture2D *staging = NULL;
    hr = ID3D11Device_CreateTexture2D(s->device, &desc, NULL, &staging);
    if (FAILED(hr) || !staging) { ID3D11Texture2D_Release(source); return 0; }
    ID3D11DeviceContext_CopyResource(s->context, (ID3D11Resource *)staging,
        (ID3D11Resource *)source);
    ID3D11Texture2D_Release(source);
    D3D11_MAPPED_SUBRESOURCE mapped; memset(&mapped, 0, sizeof(mapped));
    hr = ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)staging, 0,
        D3D11_MAP_READ, 0u, &mapped);
    if (FAILED(hr)) { ID3D11Texture2D_Release(staging); return 0; }
    const uint8_t *base = (const uint8_t *)mapped.pData;
    for (UINT y = 0; y < desc.Height; ++y) {
        const uint8_t *row = base + (size_t)y * mapped.RowPitch;
        for (UINT x = 0; x < desc.Width; ++x) {
            const uint8_t *pixel = row + (size_t)x * 4u; // swapchain BGRA8
            if (pixel[2] >= 160u && pixel[1] <= 110u && pixel[0] <= 110u)
                ++*outRedPixels;
            if (pixel[1] >= 160u && pixel[2] <= 110u && pixel[0] <= 110u)
                ++*outGreenPixels;
        }
    }
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)staging, 0);
    ID3D11Texture2D_Release(staging);
    return 1;
}

int cjgui_windows_scene_contract_input_layout_widths(uint64_t token, uint64_t nodeId,
    FLOAT *outActualWidth, FLOAT *outValueOnlyWidth) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !outActualWidth ||
        !outValueOnlyWidth) return 0;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    if (!node || !node->textLayout || !node->value) return 0;
    DWRITE_TEXT_METRICS actual; memset(&actual, 0, sizeof(actual));
    HRESULT hr = IDWriteTextLayout_GetMetrics(node->textLayout, &actual);
    if (FAILED(hr)) return 0;
    IDWriteTextLayout *valueLayout = NULL;
    DWRITE_TEXT_METRICS valueMetrics; memset(&valueMetrics, 0, sizeof(valueMetrics));
    CjguiInternalRendererStatus status = cjgui_win_create_measured_text_layout(s, node->value,
        node->node.fontSize > 0.0 ? node->node.fontSize : 14.0,
        node->node.fontWeight, node->node.fontFamily, (FLOAT)node->node.width,
        (FLOAT)node->node.height, &valueLayout, &valueMetrics);
    if (status != CJGUI_INTERNAL_RENDERER_OK || !valueLayout) return 0;
    *outActualWidth = actual.widthIncludingTrailingWhitespace;
    *outValueOnlyWidth = valueMetrics.widthIncludingTrailingWhitespace;
    IDWriteTextLayout_Release(valueLayout);
    return 1;
}
#endif

#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
int cjgui_windows_contract_send_dpi_change(uint64_t token, uint32_t dpi) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !s->hwnd || dpi < 48u || dpi > 960u)
        return 0;
    (void)SendMessageW(s->hwnd, WM_DPICHANGED, MAKEWPARAM(dpi, dpi), 0);
    return s->dpi == dpi;
}

int cjgui_windows_contract_session_state(uint64_t token, uint32_t *outDpi,
    uint32_t *outPixelWidth, uint32_t *outPixelHeight, uint64_t *outTextureBytes,
    uint64_t *outTextureResources, uint64_t *outScratchBytes) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !outDpi ||
        !outPixelWidth || !outPixelHeight || !outTextureBytes ||
        !outTextureResources || !outScratchBytes) return 0;
    *outDpi = s->dpi;
    *outPixelWidth = s->width;
    *outPixelHeight = s->height;
    *outTextureBytes = s->textTextureBytesInUse;
    *outTextureResources = s->textTextureResourceCount;
    *outScratchBytes = s->textScratchBytesInUse;
    return 1;
}

int cjgui_windows_contract_node_text_state(uint64_t token, uint64_t nodeId,
    uint64_t *outLayoutLease, uint64_t *outTextDpi, uint32_t *outTextureWidth,
    uint32_t *outTextureHeight, uint64_t *outInkPixels) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !outLayoutLease ||
        !outTextDpi || !outTextureWidth || !outTextureHeight || !outInkPixels) return 0;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    if (!node || !node->textLayout) return 0;
    *outLayoutLease = node->layoutLease;
    *outTextDpi = node->textDpi;
    *outTextureWidth = node->textTextureWidth;
    *outTextureHeight = node->textTextureHeight;
    *outInkPixels = node->textMaskNonzeroPixels;
    return 1;
}

int cjgui_windows_contract_live_text_texture_usage(uint64_t *outBytes, uint32_t *outResources) {
    if (!outBytes || !outResources) return 0;
    LONG64 bytes = InterlockedCompareExchange64(&cjgui_win_g_contractLiveTextTextureBytes, 0, 0);
    LONG resources = InterlockedCompareExchange(&cjgui_win_g_contractLiveTextTextureResources, 0, 0);
    if (bytes < 0 || resources < 0) return 0;
    *outBytes = (uint64_t)bytes;
    *outResources = (uint32_t)resources;
    return 1;
}

int cjgui_windows_contract_set_hold_text_flights(uint64_t token, uint32_t hold) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || hold > 1u) return 0;
    s->contractHoldTextFlights = hold;
    return 1;
}

int cjgui_windows_contract_text_flight_state(uint64_t token, uint32_t *outPendingFlights,
    uint32_t *outLeaseReferences, uint64_t *outReferencedBytes) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !outPendingFlights ||
        !outLeaseReferences || !outReferencedBytes) return 0;
    uint32_t pending = 0u, references = 0u;
    uint64_t bytes = 0u;
    for (uint32_t i = 0; i < CJGUI_WINDOWS_TEXT_FLIGHT_CAPACITY; ++i) {
        CjguiWindowsTextFlight *flight = &s->textFlights[i];
        if (!flight->pending) continue;
        ++pending;
        for (uint32_t j = 0; j < flight->leaseCount; ++j) {
            CjguiWindowsTextTextureLease *lease = flight->leases[j];
            if (!lease) continue;
            if (references == UINT32_MAX || UINT64_MAX - bytes < lease->bytes) return 0;
            ++references;
            bytes += lease->bytes;
        }
    }
    *outPendingFlights = pending;
    *outLeaseReferences = references;
    *outReferencedBytes = bytes;
    return 1;
}

int cjgui_windows_contract_drain_text_flights(uint64_t token, uint32_t timeoutMs) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK) return 0;
    return cjgui_win_drain_text_flights(s, timeoutMs) == CJGUI_INTERNAL_RENDERER_OK;
}

int cjgui_windows_contract_mouse_diagnostic(uint64_t token, int64_t *outValues,
    double *outCoordinates) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !outValues || !outCoordinates)
        return 0;
    memcpy(outValues, s->contractMouseDiag, sizeof(s->contractMouseDiag));
    memcpy(outCoordinates, s->contractMouseCoordinates, sizeof(s->contractMouseCoordinates));
    return 1;
}

int cjgui_windows_contract_readback_node_text_alpha(uint64_t token, uint64_t nodeId,
    uint64_t *outNonzero) {
    CjguiWindowsRendererSession *s = cjgui_win_find_session(token);
    if (cjgui_win_require_session(s) != CJGUI_INTERNAL_RENDERER_OK || !outNonzero) return 0;
    CjguiWindowsSceneNode *node = cjgui_win_scene_node_by_id(&s->acceptedScene, nodeId);
    if (!node || !node->textTexture) return 0;
    *outNonzero = 0u;
    D3D11_TEXTURE2D_DESC desc; memset(&desc, 0, sizeof(desc));
    ID3D11Texture2D_GetDesc(node->textTexture, &desc);
    desc.Usage = D3D11_USAGE_STAGING; desc.BindFlags = 0u;
    desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ; desc.MiscFlags = 0u;
    ID3D11Texture2D *staging = NULL;
    HRESULT hr = ID3D11Device_CreateTexture2D(s->device, &desc, NULL, &staging);
    if (FAILED(hr) || !staging) return 0;
    ID3D11DeviceContext_CopyResource(s->context, (ID3D11Resource *)staging,
        (ID3D11Resource *)node->textTexture);
    D3D11_MAPPED_SUBRESOURCE mapped; memset(&mapped, 0, sizeof(mapped));
    hr = ID3D11DeviceContext_Map(s->context, (ID3D11Resource *)staging, 0,
        D3D11_MAP_READ, 0u, &mapped);
    if (FAILED(hr)) { ID3D11Texture2D_Release(staging); return 0; }
    const uint8_t *pixels = (const uint8_t *)mapped.pData;
    for (UINT y = 0; y < desc.Height; ++y) {
        const uint8_t *row = pixels + (size_t)y * mapped.RowPitch;
        for (UINT x = 0; x < desc.Width; ++x)
            if (row[(size_t)x * 4u + 3u] != 0u) ++*outNonzero;
    }
    ID3D11DeviceContext_Unmap(s->context, (ID3D11Resource *)staging, 0);
    ID3D11Texture2D_Release(staging);
    return 1;
}
#endif

CjguiInternalRendererStatus cjgui_win_resize_swap_chain(CjguiWindowsRendererSession *s,
    uint32_t width, uint32_t height) {
    if (!s || !s->swapChain || width == 0 || height == 0) return CJGUI_INTERNAL_RENDERER_OK;
    if (width == s->width && height == s->height) {
        s->pendingResizeWidth = 0u;
        s->pendingResizeHeight = 0u;
        s->pendingResizeNotifyNeeded = 0u;
        return s->renderTarget ? CJGUI_INTERNAL_RENDERER_OK : cjgui_win_create_render_target(s);
    }
    s->pendingResizeWidth = width;
    s->pendingResizeHeight = height;
    ID3D11DeviceContext_OMSetRenderTargets(s->context, 0u, NULL, NULL);
    release_render_target(s);
    /* A zero count retains the three buffers from chain creation. */
    HRESULT hr = IDXGISwapChain_ResizeBuffers(s->swapChain, 0, width, height,
        DXGI_FORMAT_UNKNOWN, 0);
    cjgui_win_trace_startup_paint(s, "ResizeBuffers", s->sceneVersion, width, height, (uint32_t)hr);
    if (FAILED(hr)) {
        s->lastGraphicsFailure = hr;
        if (cjgui_win_hresult_is_device_lost(hr)) {
            if (!s->graphicsRecoveryPending) {
                s->graphicsRecoveryPending = 1u;
                if (s->rawWakeEvent) SetEvent(s->rawWakeEvent);
            }
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    s->width = width;
    s->height = height;
    s->pendingResizeWidth = 0u;
    s->pendingResizeHeight = 0u;
    s->resizeVersion += 1;
    if (s->acceptedScene.configured) s->resizePaintPending = 1u;
    return cjgui_win_create_render_target(s);
}

CjguiInternalRendererStatus cjgui_win_ensure_swap_chain_ready(CjguiWindowsRendererSession *s) {
    if (!s || !s->device || !s->swapChain) return CJGUI_INTERNAL_RENDERER_METAL_LAYER_UNAVAILABLE;
    if (s->pendingResizeWidth && s->pendingResizeHeight) {
        uint32_t reqW = s->pendingResizeWidth, reqH = s->pendingResizeHeight;
        CjguiInternalRendererStatus status = cjgui_win_resize_swap_chain(s, reqW, reqH);
        /* The buffer extent commits even if allocating its view fails. */
        if (s->pendingResizeNotifyNeeded && s->width == reqW && s->height == reqH) {
            s->pendingResizeNotifyNeeded = 0u;
            cjgui_win_enqueue_resize_event(s, reqW, reqH);
        }
        return status;
    }
    if (!s->renderTarget) return cjgui_win_create_render_target(s);
    return CJGUI_INTERNAL_RENDERER_OK;
}

/* Diagnostic only: query the actual device's adapter, never select a backend.
   Each successful COM query owns one reference; all paths release it here. */
static void windows_trace_device_identity(CjguiWindowsRendererSession *s, D3D_FEATURE_LEVEL actual) {
    IDXGIDevice *dxgiDevice = NULL;
    IDXGIAdapter *adapter = NULL;
    DXGI_ADAPTER_DESC desc;
    HRESULT queryHr, adapterHr = E_PENDING, descHr = E_PENDING;
    DWORD descriptionError = 0;
    char description[512] = "unavailable";
    memset(&desc, 0, sizeof(desc));
    queryHr = ID3D11Device_QueryInterface(s->device, &IID_IDXGIDevice, (void **)&dxgiDevice);
    if (SUCCEEDED(queryHr) && !dxgiDevice) queryHr = E_UNEXPECTED;
    if (SUCCEEDED(queryHr)) {
        adapterHr = IDXGIDevice_GetAdapter(dxgiDevice, &adapter);
        if (SUCCEEDED(adapterHr) && !adapter) adapterHr = E_UNEXPECTED;
        if (SUCCEEDED(adapterHr)) {
            descHr = IDXGIAdapter_GetDesc(adapter, &desc);
            if (SUCCEEDED(descHr)) {
                if (!WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, desc.Description, -1,
                                         description, (int)sizeof(description), NULL, NULL)) {
                    descriptionError = GetLastError();
                    strcpy(description, "unavailable");
                }
                for (char *p = description; *p; ++p) {
                    if (*p == '\r' || *p == '\n' || *p == '"') *p = ' ';
                }
            }
        }
    }
    fprintf(stderr, "CJGUI_WINDOWS_DEVICE_ID pid=%lu tid=%lu session=%llu generation=%llu "
            "dpi=%u feature_level=0x%04x query_hr=0x%08lx adapter_hr=0x%08lx desc_hr=0x%08lx "
            "description_error=%lu description=\"%s\"",
            (unsigned long)GetCurrentProcessId(), (unsigned long)GetCurrentThreadId(),
            (unsigned long long)s->token, (unsigned long long)s->deviceGeneration,
            (unsigned)GetDpiForWindow(s->hwnd), (unsigned)actual,
            (unsigned long)(uint32_t)queryHr, (unsigned long)(uint32_t)adapterHr,
            (unsigned long)(uint32_t)descHr, (unsigned long)descriptionError, description);
    if (SUCCEEDED(descHr)) {
        fprintf(stderr, " vendor_id=0x%04x device_id=0x%04x luid=0x%08lx%08lx\n",
                (unsigned)desc.VendorId, (unsigned)desc.DeviceId,
                (unsigned long)(uint32_t)desc.AdapterLuid.HighPart,
                (unsigned long)desc.AdapterLuid.LowPart);
    } else {
        fprintf(stderr, " vendor_id=unavailable device_id=unavailable luid=unavailable\n");
    }
    fflush(stderr);
    if (adapter) IDXGIAdapter_Release(adapter);
    if (dxgiDevice) IDXGIDevice_Release(dxgiDevice);
}

CjguiInternalRendererStatus cjgui_win_create_device_for_window(CjguiWindowsRendererSession *s,
    uint32_t clientWidth, uint32_t clientHeight) {
    DXGI_SWAP_CHAIN_DESC scd;
    memset(&scd, 0, sizeof(scd));
    scd.BufferDesc.Width = clientWidth;
    scd.BufferDesc.Height = clientHeight;
    scd.BufferDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    scd.BufferDesc.RefreshRate.Numerator = 60;
    scd.BufferDesc.RefreshRate.Denominator = 1;
    scd.SampleDesc.Count = 1;
    scd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    scd.BufferCount = 3;
    scd.OutputWindow = s->hwnd;
    scd.Windowed = TRUE;
    /* The legacy blt chain can keep returning DXGI_STATUS_OCCLUDED after the
       startup HWND becomes foreground. Use the Win10+ compositor flip path;
       all draws already fully clear and rebind buffer 0 before Present. */
    scd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    D3D_FEATURE_LEVEL requested[] = {
        D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0,
        D3D_FEATURE_LEVEL_10_1, D3D_FEATURE_LEVEL_10_0
    };
    D3D_FEATURE_LEVEL actual;
    HRESULT hr = D3D11CreateDeviceAndSwapChain(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL,
        D3D11_CREATE_DEVICE_BGRA_SUPPORT, requested,
        (UINT)(sizeof(requested) / sizeof(requested[0])), D3D11_SDK_VERSION,
        &scd, &s->swapChain, &s->device, &actual, &s->context);
    if (hr == E_INVALIDARG) {
        hr = D3D11CreateDeviceAndSwapChain(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL,
            D3D11_CREATE_DEVICE_BGRA_SUPPORT, requested + 1,
            (UINT)(sizeof(requested) / sizeof(requested[0]) - 1), D3D11_SDK_VERSION,
            &scd, &s->swapChain, &s->device, &actual, &s->context);
    }
    if (FAILED(hr)) {
        s->lastGraphicsFailure = hr;
        cjgui_win_release_graphics(s);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    hr = DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, &IID_IDWriteFactory,
        (IUnknown **)&s->writeFactory);
    if (FAILED(hr) || !s->writeFactory) {
        s->lastGraphicsFailure = hr;
        cjgui_win_release_graphics(s);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    s->width = clientWidth;
    s->height = clientHeight;
    CjguiInternalRendererStatus status = cjgui_win_create_render_target(s);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        cjgui_win_release_graphics(s);
        return status;
    }
    status = create_scene_pipeline(s);
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        cjgui_win_release_graphics(s);
        return status;
    }
    ++s->deviceGeneration;
    cjgui_win_trace_startup_paint(s, "swap_chain_created", s->sceneVersion,
        clientWidth, clientHeight, (uint32_t)scd.SwapEffect);
    if (s->traceEnabled) windows_trace_device_identity(s, actual);
    return CJGUI_INTERNAL_RENDERER_OK;
}
