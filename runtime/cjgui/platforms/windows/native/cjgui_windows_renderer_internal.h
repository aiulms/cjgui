/* cjgui_windows_renderer_internal.h -- private declarations shared by the
   Windows native renderer translation units.

   This header is private to runtime/cjgui/platforms/windows/native. It is not
   a public or stable ABI and must not be exported or consumed elsewhere.

   The Windows / D3D11 / D2D1 / DWrite / DXGI / IMM system preamble is owned
   here behind ifndef guards, so a translation unit may still set its own
   options first. This header must never acquire the GUID-definition macro or
   its initializing header: cjgui_windows_renderer_app.c is the single owner
   of that switch and of every emitted GUID definition. This header only
   declares cross-TU entities; every function body and every file-scope
   object definition belongs to exactly one unit. */
#ifndef CJGUI_WINDOWS_RENDERER_INTERNAL_H
#define CJGUI_WINDOWS_RENDERER_INTERNAL_H

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef COBJMACROS
#define COBJMACROS
#endif

#include <windows.h>
#include <d3d11.h>
#include <dwrite.h>
#include <dxgi.h>
#include <imm.h>

#include <stdint.h>
#include <stddef.h>
#include <stdio.h>

#include "cjgui_internal_renderer.h"

#define CJGUI_WINDOWS_SESSION_CAPACITY 2
#define CJGUI_WINDOWS_EVENT_CAPACITY 256
#define CJGUI_WINDOWS_EVENT_TEXT_BUDGET (4u * 1024u * 1024u)
#define CJGUI_WINDOWS_SCENE_NODE_CAPACITY 1024
#define CJGUI_WINDOWS_TEXT_BYTE_CAPACITY (24u * 1024u * 1024u)
#define CJGUI_WINDOWS_TEXT_SCENE_TEXTURE_CAPACITY (24u * 1024u * 1024u)
#define CJGUI_WINDOWS_TEXT_SESSION_TEXTURE_CAPACITY (64u * 1024u * 1024u)
#define CJGUI_WINDOWS_TEXT_SESSION_SCRATCH_CAPACITY (32u * 1024u * 1024u)
#define CJGUI_WINDOWS_TEXT_FLIGHT_CAPACITY 4u
#define CJGUI_WINDOWS_TEXT_FLIGHT_LEASE_CAPACITY (CJGUI_WINDOWS_SCENE_NODE_CAPACITY * 3u)
#define CJGUI_WINDOWS_IMAGE_CACHE_CAPACITY 16u
#define CJGUI_WINDOWS_IMAGE_ENCODED_CAPACITY (8u * 1024u * 1024u)
#define CJGUI_WINDOWS_IMAGE_DECODED_CAPACITY (16u * 1024u * 1024u)
#define CJGUI_WINDOWS_IMAGE_SESSION_CAPACITY (32u * 1024u * 1024u)
#define CJGUI_WINDOWS_TEXT_FLIGHT_HASH_CAPACITY 4096u
#define CJGUI_WINDOWS_TEXT_RUN_CAPACITY 1024u
#define CJGUI_WINDOWS_ONE_STRING_BYTE_CAPACITY (1024u * 1024u)
/* 通用有界准备（R7）。私有准备图不是 present 票据，也不随产品文件上限扩大：
   它拿一份独立的字节额度，节点数与已接受场景同界。退休队列给中途取消留下
   有界回收，容量不足时具名拒绝并保留旧 accepted。 */
#define CJGUI_WINDOWS_PREPARATION_BYTE_CAPACITY (8u * 1024u * 1024u)
/* 同时存活私有图上限：1 个正在准备 + 至多 3 个退休中。 */
#define CJGUI_WINDOWS_PREPARATION_GRAPH_CAPACITY 4u
/* 一次 advance 允许推进的最大单元数；退出条件还有绝对 deadline 与无进展。 */
#define CJGUI_WINDOWS_PREPARATION_UNIT_LIMIT 64u
/* 单个不可抢占排版/光栅单元预留的尾部额度（与共同 Mac 的 12ms 同口径）。 */
#define CJGUI_WINDOWS_PREPARATION_DEADLINE_RESERVE_NS 12000000ull
/* 一次退休持续回收的固定允许量；owner deadline 更早时以 deadline 为准。 */
#define CJGUI_WINDOWS_RETIREMENT_ALLOWANCE_NS 1000000ull

typedef struct CjguiWindowsRendererSession CjguiWindowsRendererSession;
typedef struct CjguiWindowsPreparedLayoutJob CjguiWindowsPreparedLayoutJob;

typedef struct CjguiWindowsTextTextureLease {
    uint32_t refs;
    uint64_t bytes;
    uint64_t *sessionBytesInUse;
    uint64_t *sessionCountInUse;
    uint64_t *sessionAllocationCount;
    uint64_t *sessionReleaseCount;
    ID3D11Texture2D *texture;
    ID3D11ShaderResourceView *view;
    /* Image CPU pixels are immutable and share exactly this lease lifetime.
       They let a replacement device restore a known-good image without reading
       a file that may now contain invalid bytes. Text leases leave these zero. */
    uint8_t *imagePixels, *imageEncoded;
    uint32_t imageEncodedLength;
    uint64_t imageStorageBytes;
    uint32_t imageWidth, imageHeight;
    uint64_t *imageCpuBytesInUse;
} CjguiWindowsTextTextureLease;

typedef struct CjguiWindowsImageResource {
    char *path, *identifier;
    uint64_t version, access;
    CjguiWindowsTextTextureLease *lease;
} CjguiWindowsImageResource;

typedef struct CjguiWindowsTextFlight {
    ID3D11Query *query;
    CjguiWindowsTextTextureLease *leases[CJGUI_WINDOWS_TEXT_FLIGHT_LEASE_CAPACITY];
    uint32_t leaseCount;
    uint64_t selectionFrame, selectionScene, selectionVersion, selectionDrawEndNs;
    uint8_t pending;
    uint8_t recording;
} CjguiWindowsTextFlight;

typedef struct CjguiWindowsTextRasterRect {
    double x, y, width, height;
} CjguiWindowsTextRasterRect;

#define CJGUI_WINDOWS_TEXT_BANDS_CAPACITY 36u
#define CJGUI_WINDOWS_TEXT_BAND_ROWS 128u
#define CJGUI_WINDOWS_TEXT_RASTER_MAX_SLICES 4u
#define CJGUI_WINDOWS_TEXT_RASTER_MAX_PIXELS (4u * 1024u * 1024u)
typedef struct CjguiWindowsTextBand {
    CjguiWindowsTextTextureLease *lease;
    uint64_t ink;
    uint32_t height;
} CjguiWindowsTextBand;

typedef struct CjguiWindowsTextBands {
    uint32_t refs, width, first, count;
    double x;
    uint64_t layout;
    CjguiWindowsTextBand bands[CJGUI_WINDOWS_TEXT_BANDS_CAPACITY];
} CjguiWindowsTextBands;

typedef struct CjguiWindowsSceneNode {
    CjguiInternalRendererComposableNode node;
    CjguiInternalRendererComposableGeometry geometry;
    char *label;
    char *value;
    char *imageResourcePath;
    char *imageResourceId;
    uint64_t imageResourceVersion;
    CjguiWindowsTextTextureLease *imageLease;
    char *semanticId;
    char *bindingKey;
    char *rowKey;
    char *parentRowKey;
    char *semanticLabel;
    char *textRuns;
    IDWriteTextLayout *textLayout;
    IDWriteTextLayout *labelTextLayout;
    CjguiWindowsTextTextureLease *textLease;
    CjguiWindowsTextBands *textBands;
    uint8_t scrollRasterRequested;
    CjguiWindowsTextTextureLease *labelTextLease;
    ID3D11Texture2D *textTexture;
    ID3D11ShaderResourceView *textView;
    ID3D11Texture2D *labelTextTexture;
    ID3D11ShaderResourceView *labelTextView;
    uint32_t textTextureWidth;
    uint32_t textTextureHeight;
    uint32_t labelTextureWidth;
    uint32_t labelTextureHeight;
    double textLogicalOffsetX;
    double textLogicalWidth;
    double labelLogicalWidth;
    /* Private accepted viewport, in DWrite logical coordinates. The document
       and layout lease remain unchanged when this value moves. */
    double multilineScrollY;
    CjguiWindowsTextRasterRect textRasterRect, labelRasterRect;
    uint64_t textDpi;
    uint64_t layoutLease;
    /* 排版输入指纹：正文/label/约束盒/字体/DPI/文本装饰串相同时复用已有
       排版与租约，不因纯重设换 lease 误杀进行中的按压/选择连续性；
       任一真实排版输入变化即重建并换 lease，严格门继续生效。0 表未知。 */
    uint64_t textLayoutInputKey;
    uint64_t textMaskNonzeroPixels;
    /* The range of selection decoration this node's live text bitmap actually
       carries. The fill is baked into the raster, so a frame may only be credited
       with this range, never with the session's latest desired selection. */
    uint32_t rasterSelectionStart16;
    uint32_t rasterSelectionEnd16;
    uint8_t rasterSelectionValid;
    uint64_t ownedBytes;
    uint8_t hasNode;
    uint8_t candidateValueStaged;
    uint8_t candidateRunsPending;
    /* configure retained this exact node/body/binding. Semantic identity
       setters may invalidate it; only an explicit node/body stage replaces it.
       nodeId/resourceId/kind/epoch have no independent mutating setter. */
    uint8_t candidateRetainedBindingValid;
    uint8_t hasGeometry;
} CjguiWindowsSceneNode;

/* Private, fixed-size diagnostic fact. No public Node/Event POD or native
   pointer crosses the ABI. Fresh scenes start empty; only their frozen receipt
   travels through preparation -> candidate -> successful Present. */
typedef struct CjguiWindowsInputObservation {
    uint64_t identity[12];
    uint64_t preparationId, sceneVersion, mirrorStart, bodyBytes, bodyHash;
    uint64_t editStart, editEnd;
    uint8_t valid;
} CjguiWindowsInputObservation;

typedef struct CjguiWindowsScene {
    uint64_t version;
    uint32_t count;
    uint64_t ownedBytes;
    CjguiWindowsSceneNode *nodes;
    uint8_t configured;
    CjguiWindowsInputObservation inputObservation;
} CjguiWindowsScene;

typedef struct CjguiWindowsTextRunDeclaration {
    uint64_t nodeId;
    char *encoded;
} CjguiWindowsTextRunDeclaration;

typedef struct CjguiWindowsTextStyleRun {
    uint32_t start16;
    uint32_t end16;
    FLOAT fontSize;
    uint32_t fontWeight;
    uint32_t fontFamily;
    FLOAT red, green, blue, alpha;
    FLOAT backgroundRed, backgroundGreen, backgroundBlue, backgroundAlpha;
    uint8_t hasBackground;
    uint8_t selectionBackgroundOnly;
} CjguiWindowsTextStyleRun;

#define CJGUI_WINDOWS_PREVIEW_PAINT_FRAGMENT_CAPACITY 64u
typedef struct CjguiWindowsPreviewPaintFragment {
    uint64_t nodeId;
    int64_t resourceId;
    uint64_t layoutLease;
    uint64_t textLayoutInputKey;
    uint64_t geometryKey;
    uint32_t start16;
    uint32_t end16;
} CjguiWindowsPreviewPaintFragment;

typedef struct CjguiWindowsPreviewPaintBatch {
    uint64_t key;
    uint64_t publicationId;
    uint64_t rendererGeneration;
    uint64_t bindingEpoch;
    uint64_t ownerVersion;
    uint64_t ownerRevision;
    uint64_t projectionId;
    uint64_t sceneVersion;
    uint64_t deviceGeneration;
    uint32_t count;
    FLOAT red, green, blue, alpha;
    uint8_t active;
    CjguiWindowsPreviewPaintFragment fragments[CJGUI_WINDOWS_PREVIEW_PAINT_FRAGMENT_CAPACITY];
} CjguiWindowsPreviewPaintBatch;



#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
typedef struct CjguiWindowsSceneContractTextDiagnostic {
    uint64_t glyphRunCalls;
    uint32_t glyphCount;
    uint32_t activeTextureType;
    FLOAT fontEmSize;
    int32_t analysisHr;
    int32_t boundsAliasHr;
    int32_t boundsClearTypeHr;
    int32_t alphaTextureHr;
    int32_t drawHr;
    int32_t rendererFailureHr;
    int32_t layoutMetricsHr;
    LONG aliasLeft, aliasTop, aliasRight, aliasBottom;
    LONG clearTypeLeft, clearTypeTop, clearTypeRight, clearTypeBottom;
    FLOAT layoutWidthIncludingTrailingWhitespace;
    FLOAT layoutHeight;
    uint32_t layoutLineCount;
    uint32_t reserved;
    uint64_t alphaTextureNonzero;
    uint64_t compositeWrites;
    uint64_t maskNonzero;
    uint64_t textureNonzero;
} CjguiWindowsSceneContractTextDiagnostic;
#endif

/* installed-range 旁带：每笔已捕获输入一条 claim 记录（环形，连发时多笔在途）。
   框架按“先结算上一笔再取下一笔事件”的次序 claim/copy/ack；环形保留队列语义，
   避免第二笔捕获释放第一笔尚未 ACK 的载荷。 */
#define CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY 32u

typedef struct CjguiWindowsRangeClaimEntry {
    uint64_t seq;
    uint64_t prevSeq;
    uint64_t observedAckSeq;
    int64_t observedAckVersion;
    uint64_t observedSourceStartByte;
    uint64_t observedSourceEndByte;
    uint32_t flags;
    uint32_t rangeStart16;
    uint32_t rangeLength16;
    uint32_t selectionStart16;
    uint32_t selectionEnd16;
    uint64_t sceneVersion;
    char *preBody;
    uint32_t preBodyLength;
    char *replacement;
    uint32_t replacementLength;
    char *postBody;
    uint32_t postBodyLength;
    int claimed;
} CjguiWindowsRangeClaimEntry;

/* UI 线程原始输入环：WndProc 只追加，不做会话逻辑。 */
#define CJGUI_WINDOWS_RAW_RING_CAPACITY 1024u

typedef struct CjguiWindowsRawRecord {
    uint32_t message;
    uint64_t wParam;
    int64_t lParam;
    int64_t modifiers;
    int64_t imeSlot;
    uint64_t wheelSceneVersion;
    uint64_t wheelCoordinateEpoch;
    uint32_t wheelLines;
} CjguiWindowsRawRecord;

/* IME 冻结槽：在 WndProc 回调当场拥有 RESULTSTR/COMPSTR，后续只消费冻结
   字节，不再读取当下 HIMC。slot=-1 表示无冻结内容（沿用既有实时读取）。 */
#define CJGUI_WINDOWS_IME_FROZEN_CAPACITY 16u

typedef struct CjguiWindowsImeFrozen {
    int used;
    uint32_t handledFlags;
    uint8_t readyForRetry;
    uint8_t retryablePressure;
    uint8_t needsResultUpdate;
    char *resultText;
    uint32_t resultBytes;
    char *markedText;
    uint32_t markedBytes;
    uint32_t cursor16;
    uint32_t flags;
    uint64_t compositionId;
    uint64_t bindingEpoch;
} CjguiWindowsImeFrozen;

/* UI dispatcher 命令环：C ABI 入口把会话逻辑封送到 UI 线程执行。
   phase 2 通用信封：堆分配，调用者栈在返回后永不被 UI 线程引用；
   会话只凭 token 在 UI 线程查找，代次与退役检查同在 UI 线程；
   等待一律有界：未开始超时为原子取消（COMMAND_TIMEOUT，可发新命令），
   已开始超时为保留结果（COMMAND_IN_FLIGHT，禁重发副作用，以 reap 取回）。
   UI 线程内重入直接执行，不向自己排队等待。 */
#define CJGUI_WINDOWS_CMD_RING_CAPACITY 64u
#define CJGUI_WINDOWS_CMD_HOLD_CAPACITY 4u
#define CJGUI_WINDOWS_CMD_TIMEOUT_MS 30000u

typedef enum CjguiWindowsCommandKind {
    CJGUI_WINDOWS_CMD_PUMP = 1,
    CJGUI_WINDOWS_CMD_DESTROY = 2,
    CJGUI_WINDOWS_CMD_STOP = 3,
    CJGUI_WINDOWS_CMD_GENERIC = 4
} CjguiWindowsCommandKind;

struct CjguiWindowsRendererSession;
typedef CjguiInternalRendererStatus (*CjguiWindowsUiProc)(
    struct CjguiWindowsRendererSession *s, void *ctx);
typedef void (*CjguiWindowsCtxFree)(void *ctx);

typedef struct CjguiWindowsCommand2 {
    uint64_t commandId;
    uint64_t token;
    uint64_t generation;
    uint32_t kind;
    char apiName[56];
    CjguiWindowsUiProc proc;
    void *ctx;
    CjguiWindowsCtxFree ctxFree;
    DWORD callerTid;
    CjguiInternalRendererStatus status;
    int started;
    int done;
    int cancelled;
    int orphaned;
    int fireAndForget;
    HANDLE doneEvent;
    uint64_t queuedNs;
} CjguiWindowsCommand2;

/* 门内待决输入：门保持期间捕获的原始意图，确认后按捕获顺序兑现；
   非确认结局（取消/取代/冲突/关闭）或满载时进入恢复槽具名保留。
   kind: 0 普通字符，1 导航/删除意图，2 组合更新，3 组合终态。 */
#define CJGUI_WINDOWS_DEFERRED_CAPACITY 32u
#define CJGUI_WINDOWS_DEFERRED_BYTES 262144u
#define CJGUI_WINDOWS_DEFERRED_IME_BYTES 65536u

typedef struct CjguiWindowsDeferredInput {
    uint64_t inputId;
    uint64_t bindingEpoch;
    uint64_t requestId;
    uint32_t kind;
    char *bytes;
    uint32_t length;
    char *extraBytes;
    uint32_t extraLength;
    int64_t modifiers;
    uint32_t repeatCount;
    uint64_t compositionId;
    uint32_t phase;
    uint32_t cursor16;
    uint8_t terminalQueued;
} CjguiWindowsDeferredInput;

#define CJGUI_WINDOWS_FINISH_CONFIRMED 1u
#define CJGUI_WINDOWS_FINISH_CANCELLED 2u
#define CJGUI_WINDOWS_FINISH_SUPERSEDED 3u
#define CJGUI_WINDOWS_FINISH_CONFLICT 4u
#define CJGUI_WINDOWS_FINISH_CLOSED 5u

/* Frozen pre-Present frame evidence. The swap chain uses discard semantics,
   so a buffer read AFTER Present no longer guarantees the presented pixels; the
   freeze happens before Present and the emitter correlates it with the actual
   Present result. valid: 0 = no attempt, 1 = frozen, 2 = unsupported format. */
/* Optional diagnostic observations only; no owner, scheduling or draw authority. */
#define CJGUI_WINDOWS_ROI_NODE_CAPACITY 64u
#define CJGUI_WINDOWS_ROI_RANGE_CAPACITY 8u
#define CJGUI_WINDOWS_ROI_BYTE_LIMIT (128u * 1024u * 1024u)
typedef struct CjguiWindowsSelectionDrawRow {
    uint64_t nodeId, inputKey, geometryKey, layoutLease, bodyHash, bodyBytes;
    int64_t resourceId;
    uint32_t source, rangeCount, overflow;
    uint32_t start16[8], end16[8], painted[8];
    double originX, originY, clipX, clipY, clipWidth, clipHeight;
} CjguiWindowsSelectionDrawRow;
typedef struct CjguiWindowsSelectionDrawFacts {
    uint64_t scene, renderer, device, binding, drawnKey;
    uint32_t count, overflow, batchEligible;
    CjguiWindowsPreviewPaintBatch batch;
    CjguiWindowsSelectionDrawRow rows[CJGUI_WINDOWS_ROI_NODE_CAPACITY];
} CjguiWindowsSelectionDrawFacts;

typedef struct CjguiWindowsFrameEvidence {
    uint8_t valid;
    uint32_t format;
    uint32_t width, bandTop, bandHeight, mappedRowPitch;
    uint64_t hash, docHash, railHash, tint, colored;
    uint64_t sceneVersion;
    uint64_t selDesiredKey, selPresentedKey;
    uint32_t selVisible, selPaintPending;
    uint32_t firstX, lastX, firstY, lastY, rows, runs;
    uint64_t lum[16];
    /* Per-text-node region hashes over the frozen frame: the acceptance gate can
       prove the highlight moved in the pointer's row and that a cross-paragraph
       selection covers BOTH fragments in one frame, instead of crediting "some
       picture changed somewhere". Bounded to the first 8 text nodes. */
    uint64_t nodeId[8];
    uint64_t nodeHash[8];
    uint32_t nodeHashCount;
    uint64_t freezeNs, frameIndexAtFreeze;
    CjguiWindowsSelectionDrawFacts selectionDraw;
    char roiMetaPath[1024];
    uint32_t roiStatus;
} CjguiWindowsFrameEvidence;

#define CJGUI_WINDOWS_RECOVERY_NONE 0u
#define CJGUI_WINDOWS_RECOVERY_GATE_OUTCOME 1u
#define CJGUI_WINDOWS_RECOVERY_OVERFLOW 2u

#define CJGUI_WINDOWS_TRACE_CAPACITY 4096u
typedef struct CjguiWindowsTraceRow {
    const char *stage;
    uint64_t clockNs,scene,seq,ownerVersion,a,b,c,d,e,f;
} CjguiWindowsTraceRow;

struct CjguiWindowsRendererSession {
    uint64_t token;
    HWND hwnd;
    ID3D11Device *device;
    ID3D11DeviceContext *context;
    IDXGISwapChain *swapChain;
    /* Pre-Present frozen frame evidence (PHAROS_WINDOWS_FRAME_RECEIPT). The
       staging texture is cached per session so the instrument never adds a
       GPU allocation to the frames whose latency it is measuring. */
    ID3D11Texture2D *receiptStaging;
    uint32_t receiptStagingWidth;
    uint32_t receiptStagingHeight;
    CjguiWindowsFrameEvidence frameEvidence;
    CjguiWindowsSelectionDrawFacts selectionDrawFacts;
    uint32_t selectionRoiRemaining, selectionRoiOrdinal;
    uint64_t selectionRoiBytes;
    uint64_t receiptFrames;
    uint32_t receiptRejectedRegions;
    ID3D11RenderTargetView *renderTarget;
    ID3D11VertexShader *sceneVertexShader;
    ID3D11PixelShader *sceneSolidPixelShader;
    ID3D11PixelShader *sceneMaskPixelShader;
    ID3D11InputLayout *sceneInputLayout;
    ID3D11Buffer *sceneVertexBuffer;
    ID3D11Buffer *sceneColorBuffer;
    FLOAT lastQuadColor[4];
    uint8_t quadColorValid;
    ID3D11BlendState *sceneBlendState;
    ID3D11RasterizerState *sceneRasterizer;
    ID3D11SamplerState *sceneSampler;
    /* Backdrop blur (effectBackdropBlurRadiusPoints in 1..16). A dedicated
       separable-Gaussian pixel shader and two target-sized ping-pong textures
       are created on the first blur frame and released with the render target.
       All pointers stay NULL until a scene actually declares a blur, so radius
       0 and resource failure keep the exact pre-blur path. */
    ID3D11PixelShader *backdropBlurPixelShader;
    ID3D11Texture2D *backdropTextureA;
    ID3D11ShaderResourceView *backdropViewA;
    ID3D11RenderTargetView *backdropTargetA;
    ID3D11Texture2D *backdropTextureB;
    ID3D11ShaderResourceView *backdropViewB;
    ID3D11RenderTargetView *backdropTargetB;
    uint32_t backdropWidth;
    uint32_t backdropHeight;
    DXGI_FORMAT backdropFormat;
    IDWriteFactory *writeFactory;
    struct IDWriteFactory2 *grayTextFactory;
    uint8_t grayTextFactoryQueried;
    uint8_t *textRasterScratch;
    size_t textRasterScratchCapacity;
    uint8_t *textGlyphScratch;
    size_t textGlyphScratchCapacity;
    /* 线程模型（完整 UI dispatcher，phase 1 覆盖 pump/destroy）：
       每个 session 由自持 UI（泵）线程拥有窗口、消息队列与全部会话逻辑；
       C ABI 入口把 pump/destroy 封送为命令并等待完成，其余导出函数按批
       次迁移中。命令在 UI 线程至多执行一次；调用者无限等待 doneEvent，
       UI 线程以有界切片推进。跨线程同步仅用小锁与事件，持有锁期间不做
       user32 调用与无限等待。 */
    CRITICAL_SECTION rawLock;
    CjguiWindowsRawRecord rawRing[CJGUI_WINDOWS_RAW_RING_CAPACITY];
    uint32_t rawHead;
    uint32_t rawTail;
    uint64_t rawDropped;
    uint8_t traceEnabled;
    uint64_t traceCount;
    uint64_t traceCurrentCommandId; /* UI-only diagnostic association, never authority. */
    CjguiWindowsTraceRow traceRows[CJGUI_WINDOWS_TRACE_CAPACITY];
    HANDLE rawWakeEvent;
    CRITICAL_SECTION cmdLock;
    CjguiWindowsCommand2 *cmdRing[CJGUI_WINDOWS_CMD_RING_CAPACITY];
    uint32_t cmdHead;
    uint32_t cmdTail;
    HANDLE cmdWakeEvent;
    int retiring;
    HANDLE pumpThread;
    DWORD pumpThreadId;
    DWORD ownerThreadId;
    int inputAttached;
    DWORD lastPumpTid;
    HANDLE pumpReadyEvent;
    HANDLE pumpStopEvent;
    CjguiInternalRendererStatus pumpThreadStatus;
    int pumpThreadRunning;
    uint32_t pendingCreateWidth;
    uint32_t pendingCreateHeight;
    CjguiInternalRendererEvent events[CJGUI_WINDOWS_EVENT_CAPACITY];
    CjguiInternalRendererPointerEventGeometry pointerGeometries[CJGUI_WINDOWS_EVENT_CAPACITY];
    uint64_t pointerSessionGenerations[CJGUI_WINDOWS_EVENT_CAPACITY];
    uint64_t pointerCoordinateEpochs[CJGUI_WINDOWS_EVENT_CAPACITY];
    uint64_t pointerSequences[CJGUI_WINDOWS_EVENT_CAPACITY];
    /* Private original-production identity, independent of pointer FIFO/POD.
       0 generation,1 gesture,2 production sequence,3 phase,4 node,5 resource,
       6 kind,7 binding,8 scene,9 coordinate,10 lease,11/12 sorted range,
       13/14 native directed anchor/focus,15 outcome,16/17/18 DOWN basis.
       Outcome:1 active,2 final queued,3 owner accepted,4 owner refused,
       5 capture cancelled,6 original production enqueue failed. */
    uint64_t selectionGestureSlots[CJGUI_WINDOWS_EVENT_CAPACITY][19];
    uint64_t selectionGesturePopped[19];
    uint64_t selectionGestureCurrent[19];
    uint64_t selectionGestureNext;
    uint64_t selectionGestureProductionNext;
    uint32_t selectionGesturePhase;

    char *eventTextPayloads[CJGUI_WINDOWS_EVENT_CAPACITY];
    uint32_t eventTextLengths[CJGUI_WINDOWS_EVENT_CAPACITY];
    uint32_t eventHead;
    uint32_t eventTail;
    uint32_t eventCount;
    uint32_t eventQueueFull;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    int64_t contractMouseDiag[20];
    double contractMouseCoordinates[4];
#endif
    uint32_t eventTextBytes;
    uint32_t width;
    uint32_t height;
    uint32_t dpi;
    uint64_t dpiEpoch;
    uint32_t diagnosticTimingEnabled, failureDiagnosticCount;
    uint32_t compositionActive;
    uint32_t closeRequested;
    uint32_t minimized;
    uint32_t sourceInstallPending;
    uint64_t sourceInstallBindingEpoch;
    uint64_t sourceInstallStartedTick;
    uint64_t sourceInstallRequestId;
    uint64_t sourceInstallGatedInputs;
    uint32_t sourceInstallProvisional;
    uint32_t sourceInstallOutcome;
    uint64_t sourceInstallProvisionalNonce;
    uint64_t sourceInstallNextNonce;
    uint64_t sourceInstallConfirmedBinding;
    uint64_t sourceInstallConfirmedRequest;
    CjguiWindowsDeferredInput deferredInputs[CJGUI_WINDOWS_DEFERRED_CAPACITY];
    uint32_t deferredHead;
    uint32_t deferredCount;
    uint64_t deferredBytes;
    uint64_t deferredNextId;
    uint64_t deferredDrops;
/* 恢复环必须一次装下结算瞬间全部待决：32 待决＋16 导航持留。
   耗尽即丢载荷，故容量按最坏同时结算证明为 48；drops 仅作防御计数。
   槽按完整输入记录转移责任：kind/修饰/重复/组字/相位/光标/额外载荷与
   主载荷一体保存，drain 经正常消费者取回时原样交还，不做无来源重放。 */
#define CJGUI_WINDOWS_RECOVERY_CAPACITY 48u
    struct {
        char *bytes;
        uint32_t length;
        char *extraBytes;
        uint32_t extraLength;
        uint32_t reason;
        uint32_t outcome;
        uint64_t inputId;
        uint64_t recordId;
        uint32_t handledParts;
        uint64_t bindingEpoch;
        uint64_t requestId;
        uint32_t kind;
        int64_t modifiers;
        uint32_t repeatCount;
        uint64_t compositionId;
        uint32_t phase;
        uint32_t cursor16;
    } recoverySlots[CJGUI_WINDOWS_RECOVERY_CAPACITY];
    uint32_t recoveryHead;
    uint32_t recoveryCount;
    uint64_t recoveryDrops;
    uint64_t recoveryNextId;
#define CJGUI_WINDOWS_INSTALL_OUTCOME_NONE 0u
#define CJGUI_WINDOWS_INSTALL_OUTCOME_INSTALLED 1u
#define CJGUI_WINDOWS_INSTALL_OUTCOME_OWNER_CONFIRMED 2u
#define CJGUI_WINDOWS_INSTALL_OUTCOME_OWNER_CANCELLED 3u
#define CJGUI_WINDOWS_INSTALL_OUTCOME_SUPERSEDED 4u
#define CJGUI_WINDOWS_INSTALL_OUTCOME_CONFLICT 5u
#define CJGUI_WINDOWS_INSTALL_OUTCOME_CLOSED 6u
    uint32_t navBarrierArmed;
    uint64_t navBarrierEpoch;
    uint32_t navReplayActive;
#define CJGUI_WINDOWS_NAV_HOLD_CAPACITY 16u
#define CJGUI_WINDOWS_NAV_HOLD_BYTES 65536u
    struct {
        uint32_t isDelete;
        char *bytes;
        uint32_t length;
        int64_t modifiers;
        uint64_t inputId;
        uint64_t bindingEpoch;
        uint64_t requestId;
    } navHold[CJGUI_WINDOWS_NAV_HOLD_CAPACITY];
    uint32_t navHoldHead;
    uint32_t navHoldCount;
    uint64_t navHoldBytes;
    // Windows 正常产品链的声明接受状态（无 OS 菜单栏 / 剪贴板投影）。
    uint64_t commandMenuProjectionVersion;
    uint32_t commandMenuPendingCount;
    uint32_t commandMenuAcceptedCount;
    uint64_t dataTransferProjectionVersion;
    uint32_t dataTransferPendingCount;
    uint64_t frameIndex;
    uint32_t startupPaintTrace;
    uint64_t sceneVersion;
    uint64_t resizeVersion;
    uint32_t resizePaintPending;
    uint32_t pendingResizeWidth;
    uint32_t pendingResizeHeight;
    uint8_t pendingResizeNotifyNeeded;
    uint64_t textLayoutPreparationCount;
    uint64_t textLayoutReuseCount;
    CjguiWindowsPreparedLayoutJob *preparedLayoutJob;
    uint64_t textRasterCount, textRasterBytes, textRasterMicros;
    uint64_t textUploadCount, textUploadBytes, textUploadMicros;
    uint64_t textTextureLeaseAllocationCount, textTextureLeaseReleaseCount;
    uint64_t textTexturePeakBytes;
    uint64_t textPositionQueryCount;
    uint64_t textPositionLineMetricsCount;
    uint64_t sceneReadbackNonClearPixelCount;
    uint64_t sceneReadbackDarkPixelCount;
    uint64_t imageDecodeStartCount;
    uint64_t nextTextLayoutLease;
    uint64_t textTextureBytesInUse;
    uint64_t textScratchBytesInUse;
    uint64_t textTextureResourceCount;
    CjguiWindowsTextFlight textFlights[CJGUI_WINDOWS_TEXT_FLIGHT_CAPACITY];
    uint32_t textFlightCount;
    uint64_t sessionGeneration;
    uint64_t coordinateEpoch;
    uint64_t lastPumpedCoordinateEpoch;
    uint8_t multilineViewportEpochPending, multilineViewportPaintPending;
    uint64_t lastPumpedSessionGeneration;
    uint64_t mousePointerSequence;
    uint64_t lastPointerFifoGeneration, lastPointerFifoCoordinate;
    uint64_t lastPointerFifoBinding, lastPointerFifoSequence;
    uint32_t lastPointerFifoPhase;
    uint64_t focusedNodeId;
    int64_t focusedResourceId;
    uint32_t focusedNodeKind;
    uint32_t selectionStart16;
    uint32_t selectionEnd16;
    /* 手写整值编辑器的本地光标/锚点（UTF-16）；selectionStart/End 是它们的
       有序投影，整值插入/删除仍只读这一对既有字段。 */
    uint32_t plainCaret16;
    uint32_t plainAnchor16;
    uint32_t plainCaretValid;
    /* A Tab consumed as focus traversal suppresses its own WM_CHAR echo; the
       echo would otherwise insert a literal tab into the editor just left. */
    uint32_t suppressNextTabChar;
    /* 最近一次 FOCUS 事件的目标；Tab/Shift+Tab 从它继续。 */
    uint64_t focusTraversalNodeId;
    uint8_t *proxyValueUtf8;
    /* 手写整值编辑器只从 WM_CHAR 收到单个 UTF-16 单元；代理对必须跨两条消息
       合并，否则每个半元都会被 WideCharToMultiByte 写成 U+FFFD。owned 会话已有
       同类缓冲，这里补上 plain 路径的同一语义。 */
    uint16_t plainPendingHighSurrogate;
    uint64_t plainPendingHighSurrogateGeneration;
    /* Pure paint state: no owner transaction, input ticket or binding mutation. */
    uint64_t selectionPaintDesiredKey;
    uint64_t selectionPaintStartedNs;
    uint64_t selectionPaintPresentedKey;
    uint8_t selectionPaintVisible;
    uint8_t selectionPaintPresentedVisible;
    uint8_t selectionPaintHasPresentation;
    /* Painting has three separate states and they must not share one slot:
       desired  = the choice that should be on screen right now,
       drawn    = the choice the frame currently being rendered actually carries,
       presented= the choice the last successfully submitted frame carried.
       Settling presented from desired lets a frame that never contained a staged
       preview decoration take that decoration's redraw obligation away. */
    uint64_t selectionPaintDrawnKey;
    uint8_t selectionPaintDrawnVisible;
    /* How many draw turns one outstanding decoration has been given. Bounds the
       service so an obligation nothing can paint never becomes a permanent
       double Present; any real change of the wanted decoration resets it. */
#define CJGUI_WINDOWS_SELECTION_PAINT_SERVICE_TURNS 3u
    uint32_t selectionPaintServiceTurns;
    /* The multiline viewport is an independent bounded service track. A pending
       unrelated viewport must neither spend nor mask the native caret's retry
       budget, and installing a viewport must never uncap an unpaintable caret. */
    uint32_t viewportPaintServiceTurns;
    /* The preview batch is a separate obligation with its own bounded service.
       Sharing the native caret's counter let an undrawn preview starve the next
       caret show, and let caret staging clear the preview's spent budget. */
    uint32_t previewPaintServiceTurns;
    /* Accepted-source selection paint is a bounded immutable batch. Each row
       is pinned to the accepted scene's body/layout lease and text key; new
       selections replace the whole desired batch atomically. */
    CjguiWindowsPreviewPaintBatch previewPaintBatch;
    uint64_t previewPaintDrawnKey;
    uint64_t previewPaintDrawnScene;
    uint64_t previewPaintPresentedKey;
    uint64_t previewPaintPresentedScene;
    uint8_t previewPaintDrawnVisible;
    uint8_t previewPaintPresentedVisible;
    uint8_t previewPaintHasPresentation;
    /* A visible caret whose frame returned OK without carrying it keeps this
       exhaustion across blink phases and unrelated hidden full-scene accepts.
       Only a frame that actually painted the wanted caret clears the history. */
    uint64_t selectionPaintUnpaintableKey;
    uint32_t selectionPaintUnpaintableTurns;
    /* The caret blink phase last observed by update_windows_selection_paint.
       A transiently rejected show retries when the phase next changes. */
    uint64_t selectionPaintBlinkPhase;

    uint32_t ownedTextSessionEnabled;
    uint64_t ownedTextSessionNodeId;
    int64_t ownedTextSessionResourceId;
    uint32_t ownedTextSessionNodeKind;
    uint64_t ownedTextSessionBindingEpoch;
    char *pendingOwnedInputBase;
    char *pendingOwnedInputValue;
    uint64_t pendingOwnedInputSceneVersion;
    uint64_t pendingOwnedInputBindingEpoch;
    uint64_t pendingOwnedInputNodeId;
    int64_t pendingOwnedInputResourceId;
    uint32_t pendingOwnedInputNodeKind;
    uint32_t pendingOwnedInputEventCount;
    /* ---- installed-range 旁带（Windows 生产者，喂给共享 CjguiInstalledRangeChain）---- */
    int rangeArmed;
    int rangeClosed;
    uint64_t rangeNonce;
    uint64_t rangeGeneration;
    uint64_t rangeWindowToken;
    uint64_t rangeBindingEpoch;
    uint64_t rangeContextEpoch;
    uint64_t rangeMirrorRevision;
    int64_t rangeOwnerVersion;
    uint64_t rangeSceneVersion;
    uint64_t rangeNodeId;
    int64_t rangeResourceId;
    uint64_t rangeSourceStart;
    uint64_t rangeSourceEnd;
    char *rangeBasisText;
    uint32_t rangeBasisTextLength;
    char *rangeChainBody;
    uint32_t rangeChainBodyLength;
    uint64_t rangeProxyGeneration;
    uint64_t rangeSelectionRevision;
    uint32_t rangeSelectionStart16;
    uint32_t rangeSelectionEnd16;
    uint64_t rangeAcceptedSeq;
    int64_t rangeAcceptedVersion;
    uint64_t rangeAcceptedSourceEnd;
    uint64_t rangeNextSeq;
    uint64_t rangePrevSeq;
    CjguiWindowsRangeClaimEntry rangeClaims[CJGUI_WINDOWS_RANGE_CLAIM_CAPACITY];
    uint32_t rangeClaimHead;
    uint32_t rangeClaimTail;
    uint16_t pendingHighSurrogate;
    uint64_t pendingHighSurrogateBindingEpoch;
    HIMC originalImeContext;
    HIMC ownedImeContext;
    uint64_t nextCompositionId;
    uint64_t activeCompositionId;
    uint64_t compositionBindingEpoch;
    uint64_t compositionSceneVersion;
    uint64_t compositionNodeId;
    int64_t compositionResourceId;
    uint32_t compositionNodeKind;
    uint32_t compositionReplacementStart16;
    uint32_t compositionReplacementLength16;
    uint32_t compositionState;
    uint32_t compositionTerminalReserved;
    uint32_t pointerTerminalReservedSlots;
    CjguiWindowsImeFrozen imeFrozen[CJGUI_WINDOWS_IME_FROZEN_CAPACITY];
    uint32_t imeFrozenCount;
    uint64_t imeFreezeMisses;
    uint32_t compositionGate;
    uint32_t compositionTerminalPhase;
    char *compositionBaseUtf8;
    char *compositionExpectedOwnerUtf8;
    char *pendingImeSuccessorUtf8;
    uint32_t pendingImeSuccessorBytes;
    uint32_t pendingImeSuccessorCursor16;
    uint32_t pendingImeSuccessorPresent;
    uint32_t pendingImeSuccessorReady;
    uint64_t pendingImeSuccessorInputId;
    uint64_t pendingImeSuccessorBindingEpoch;
    uint64_t pendingImeSuccessorRequestId;
    uint64_t pendingImeSuccessorCompositionId;
    uint64_t pendingImeSuccessorNodeId;
    int64_t pendingImeSuccessorResourceId;
    uint32_t pendingImeSuccessorNodeKind;
    uint64_t pendingImeSuccessorDeliveryCompositionId;
    char *pendingPngTransferIdentity;
    uint32_t pendingPngTransferCount;
    uint64_t presentationTicketNext;
    uint64_t presentationAcceptedCount;
    uint64_t presentationRejectedCount;
    uint64_t presentationQueryCount;
    uint64_t presentationAckCount;
    /* Only this POD receipt and these counters may cross the UI thread.
       g_sessionLock protects every access; GPU/scene objects remain UI owned. */
    CjguiInternalRendererPresentReceipt presentReceipt;
    uint64_t presentLastAckedTicket;
    uint64_t presentTicketAcceptedCount, presentTicketRejectedCount;
    uint64_t presentTicketDestroyRefusedCount;
    uint8_t presentReceiptPublished, presentClosing;
    uint64_t preparationId;
    uint64_t preparationProjectionVersion;
    /* Read-only display trace identity; never grants input or paint authority. */
    uint64_t displayTracePreparationId;
    /* ---- 通用有界场景准备（R7）----
       全部字段只由 UI（泵）线程的命令执行体访问；工作线程不读取后来变化的
       owner/Session，只消费 begin 时冻结的身份与 prepare 复制的不可变声明。
       私有图在 promote 之前对 accepted/present/输入完全不可见。 */
    uint8_t preparationActive;
    uint8_t preparationReady;
    uint32_t preparationNodeCount;
    uint32_t preparationStagedCount;
    uint32_t preparationPreparedCount;
    uint32_t preparationCursor;
    uint64_t preparationOwnedBytes;
    /* 活跃图 + 退休图的私有字节合计：取消/关闭后必须真实回落到 0，
       单元在飞期间不得虚减。 */
    uint64_t preparationLiveBytes;
    uint64_t preparationCopiedCount;
    uint64_t preparationUnitCount;
    uint64_t preparationDeadlineHits;
    uint64_t preparationStaleCount;
    uint64_t preparationBudgetRefusals;
    /* 冻结的准备对象身份：单元与提升只按这份副本判有效性。 */
    uint64_t preparationFrozenSessionGeneration;
    uint64_t preparationFrozenDeviceGeneration;
    uint64_t preparationFrozenDeviceRecoveryCount;
    uint64_t preparationFrozenResizeVersion;
    uint64_t preparationFrozenDpi;
    uint64_t preparationFrozenAcceptedVersion;
    uint64_t preparationFrozenBindingEpoch;
    uint64_t preparationFrozenFocusedNodeId;
    int64_t preparationFrozenFocusedResourceId;
    uint32_t preparationFrozenFocusedNodeKind;
    uint32_t preparationFrozenSelectionStart16;
    uint32_t preparationFrozenSelectionEnd16;
    uint64_t preparationFrozenPendingOwnedInputs;
    uint32_t preparationFrozenSourceInstallPending;
    char *preparationFrozenActiveBody;
    uint8_t *preparationState;
    CjguiWindowsSceneNode *preparationIncoming;
    CjguiWindowsScene preparationScene;
    /* 退休中的私有图：每个单元从尾部释放一个有界节点图（含纹理与排版）。
       单元在飞时槽位与字节都不假释放；回收延迟可单独测量。 */
    struct {
        CjguiWindowsScene scene;
        CjguiWindowsSceneNode *incoming;
        uint8_t *state;
        uint32_t nodeCount;
        uint32_t releaseCursor;
        uint64_t preparationId;
        uint64_t ownedBytes;
        /* 退休记录必须带原票身份：active 字段在取消时就归零，之后任何一行都不能
           再用当前 active 票回答“这张票回收了没有”。 */
        uint64_t cancelNs;
        uint64_t retiredNs;
        uint64_t sessionGeneration;
        uint64_t deviceGeneration;
        uint32_t releasedNodes;
        uint64_t releasedBytes;
    } preparationRetiring[CJGUI_WINDOWS_PREPARATION_GRAPH_CAPACITY];
    uint32_t preparationRetiringCount;
    uint64_t preparationRetiredGraphCount;
    uint64_t preparationRetiredNodeCount;
    uint64_t preparationRetiredBytes;
    uint64_t preparationCancelCount;
    /* 最近一次退休/回收的票（就地释放路径没有槽位，也必须有同票证据）。 */
    uint64_t preparationLastTicket;
    uint64_t preparationLastCancelNs;
    uint64_t preparationLastRetiredNs;
    uint64_t preparationLastReclaimNs;
    uint64_t preparationLastReleasedNodes;
    uint64_t preparationLastReleasedBytes;
    uint64_t preparationLastGraphNodes;
    uint64_t preparationLastGraphBytes;
    uint64_t preparationRetireAccountingErrors;
    uint64_t backgroundProjectionVersion;
    uint32_t backgroundMode;
    uint32_t backgroundColorScheme;
    CjguiWindowsScene candidateScene;
    CjguiWindowsScene acceptedScene;
    CjguiWindowsImageResource images[CJGUI_WINDOWS_IMAGE_CACHE_CAPACITY];
    uint64_t imageGpuBytesInUse, imageCpuBytesInUse, imageCountInUse, imageAccess;
    uint64_t deviceGeneration, deviceRecoveryCount;
    uint32_t graphicsRecoveryPending, graphicsRecoveryAttempts, controlledDeviceFault;
    uint32_t graphicsRecoveryControlled;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
    CjguiWindowsSceneContractTextDiagnostic sceneTextDiagnostic;
    uint32_t contractHoldTextFlights;
#endif
    CjguiWindowsTextRunDeclaration textRunDeclarations[CJGUI_WINDOWS_SCENE_NODE_CAPACITY];
    uint32_t textRunDeclarationCount;
    double clearRed;
    double clearGreen;
    double clearBlue;
    double clearAlpha;
    double caretX;
    double caretY;
    double caretWidth;
    double caretHeight;
    int64_t caretNodeId;
    CjguiInternalRendererPointerEventGeometry lastPointerGeometry;
    uint32_t mouseSelectionActive;
    uint32_t mouseCaptureActive;
    uint64_t mouseGestureEpoch;
    uint64_t mouseNodeId;
    uint64_t mouseProjectionVersion;
    int64_t mouseResourceId;
    uint32_t mouseNodeKind;
    uint32_t mouseNodeIndex;
    uint32_t mouseAnchor16;
    uint32_t mouseLastCaret16;
    uint32_t mousePressActive;
    uint32_t mousePressCancelled;
    uint32_t mousePressNodeIndex;
    uint32_t dbgPushLog[8];
    uint32_t dbgPushCount;
    uint64_t dbgUpNode;
    uint32_t dbgUpHitIndex;
    uint32_t dbgUpFlags;
    uint64_t dbgSceneDown;
    uint64_t dbgSceneUp;
    uint32_t dbgDownPushMark;
    uint32_t dbgUpEntryMark;
    /* UP 门控诊断（每次 DOWN 重置）：stage 记录本次 UP 走到的分支，
       reject 记录首个拒绝字段码，old/new 记录该字段冻结值/当前值
       （double 字段按位存 u64，探针按字段码解码），freshHit 记录与门控
       无关的 fresh hit-test 节点 id。upNode=0/upFlags=0 本身有两义性
       （门控早退与 fresh-hit 为空同形），必须与这组字段联判：
       0 none 1 down-reset 2 entry-gate-fail 3 gate-ok 4 terminal-pushed.
       reject: 0 none 1 gate-input-missing 2 nodeId 3 resourceId 4 nodeKind
       5 interactive 6 readOnly 7 bindingEpoch 8 frame-xywh 9 cornerRadius
       10 clip-rect-set 11 layoutLease 12 value 13 translate-xy
       14 geometry-clip-xy 15 geometry-clipCount 16 coordEpoch 17 entry-missing. */
    uint32_t dbgUpStage;
    uint32_t dbgUpReject;
    uint64_t dbgUpOld;
    uint64_t dbgUpNew;
    uint64_t dbgUpFreshHit;
    /* Same code table as upStage/upReject, for the MOVE path, plus a count of
       how many moves continued on a re-published instance. A held drag that
       stops producing POINTER_UPDATE is otherwise indistinguishable from a
       message pump that never received the move. */
    uint32_t dbgMoveStage;
    uint32_t dbgMoveReject;
    uint64_t dbgMoveOld;
    uint64_t dbgMoveNew;
    uint32_t dbgMoveUpdates;
    uint32_t dbgMoveContinued;
    uint32_t dbgMoveCancelled;
    uint32_t dbgRawLog[8];
    uint32_t dbgRawCount;
    uint64_t mouseCoordinateEpoch;
    uint64_t mouseLayoutLease;
    uint64_t mouseNextGestureEpoch;
    double mouseLastX;
    double mouseLastY;
    CjguiInternalRendererComposableNode mouseFrozenNode;
    CjguiInternalRendererComposableGeometry mouseFrozenGeometry;
    char *mouseFrozenValue;
    char *formEventText;
    /* form_event_text 租约双槽：调用者拿到的指针在随后两次租约更新前保持有效，
       不被另一次 pump/destroy 提前释放。 */
    char *formEventTextLease;
    char *formEventTextPrev;
    uint64_t formEventTextLeaseId;
    /* 通用 UI dispatcher 信封环（phase 2：全部会话 API 封送，堆分配，有界等待）。
       命令只携带 token；会话查找与代次/退役检查一律在 UI 线程执行。 */
    struct CjguiWindowsCommand2 *cmdHold[CJGUI_WINDOWS_CMD_HOLD_CAPACITY];
    uint32_t cmdHoldHead;
    uint32_t cmdHoldCount;
    uint64_t cmdNextId;
    uint64_t orphanedCommands;
    uint64_t orphanedDropped;
    /* 正在 dispatch_sync 内等待的调用者数：phase-B 销毁 cmdLock/清零会话前
       有界等待其归零，否则超时方可能在锁删除后仍触碰 route。重入快路不同步
       等待，不计数。 */
    uint32_t cmdWaiters;
    uint8_t callerCleanupDeferred;
    /* 最近一次 UI 线程执行的命令身份（调用/执行/HWND tid＋API 名＋结果），
       供反例探针核 caller/execution/HWND，不作行为判据。 */
    DWORD lastExecCallerTid;
    DWORD lastExecTid;
    DWORD lastExecHwndTid;
    char lastExecApi[64];
    CjguiInternalRendererStatus lastExecStatus;
    HRESULT lastGraphicsFailure;
    uint32_t occupied;
};
enum {
    WINDOWS_COMPOSITION_IDLE = 0u,
    WINDOWS_COMPOSITION_MARKED = 1u,
    WINDOWS_COMPOSITION_END_PENDING = 2u,
    WINDOWS_COMPOSITION_TERMINAL_QUEUED = 3u,
    WINDOWS_COMPOSITION_RETIRED = 4u,
    WINDOWS_COMPOSITION_GATE_OPEN = 0u,
    WINDOWS_COMPOSITION_GATE_RETIRING = 1u,
    WINDOWS_COMPOSITION_GATE_RECOVERING = 2u,
    WINDOWS_COMPOSITION_GATE_CLOSED = 3u,
};

/* moved from gfx: referenced by present */
typedef struct {
    int active;
    double cx, cy;
    double scaleX, scaleY;
    double cosValue, sinValue;
} CjguiWindowsRotation;

/* moved from present: referenced by api_scene_diagnostics, api_services, api_window_selection */
typedef struct CjguiWindowsTokenCtx {
    uint64_t token;
} CjguiWindowsTokenCtx;

/* moved from api_window_selection: referenced by api_scene_diagnostics, api_services, installed_range, pointer_input */
typedef struct CjguiWindowsU64Ctx {
    uint64_t token;
    uint64_t value;
} CjguiWindowsU64Ctx;

/* moved from api_window_selection: referenced by api_scene_diagnostics */
typedef struct CjguiWindowsNodeRectCtx {
    uint64_t token;
    uint64_t nodeId;
    int64_t x;
    int64_t y;
    int64_t width;
    int64_t height;
} CjguiWindowsNodeRectCtx;

/* moved from geometry: referenced by api_window_selection */
typedef struct CjguiWindowsSelectionPositionCtx {
    uint64_t token, identity[12], meta[21];
    int64_t byte;
    uint64_t retainedRevealLease;
    double rect[10];
    char body[];
} CjguiWindowsSelectionPositionCtx;

/* moved from api_window_selection: referenced by api_scene_diagnostics */
typedef struct CjguiWindowsCoordLifeCtx {
    uint64_t token;
    uint64_t epoch;
    uint64_t outSessionGeneration;
} CjguiWindowsCoordLifeCtx;

/* moved from api_scene_diagnostics: referenced by api_services */
typedef struct CjguiWindowsConfigSceneCtx {
    uint64_t token;
    uint64_t projectionVersion;
    uint32_t nodeCount;
} CjguiWindowsConfigSceneCtx;

/* moved from geometry: referenced by api_services */
typedef struct CjguiWindowsDiagNodeGeomCtx {
    uint64_t token;
    uint32_t nodeIndex;
    CjguiInternalRendererDiagnosticNodeGeometry geometry;
} CjguiWindowsDiagNodeGeomCtx;

/* moved from api_services: referenced by ownedtext_gate */
typedef struct CjguiWindowsFinishCtx {
    uint64_t token;
    uint64_t requestId;
    uint32_t outcome;
    uint64_t receiptNonce;
} CjguiWindowsFinishCtx;

/* moved from pointer_input (L2926) */
#define CJGUI_WINDOWS_PLAIN_TEXT_INSERT_UNITS 4096u

/* ---- file-scope state: exactly ONE definition, in the named owner unit ---- */
/* owner: kernel L1128 */
extern CjguiWindowsRendererSession cjgui_win_g_sessions [ CJGUI_WINDOWS_SESSION_CAPACITY ];
/* owner: kernel L1129 */
extern CRITICAL_SECTION cjgui_win_g_sessionLock;
/* owner: kernel L1131 */
extern volatile LONG64 cjgui_win_g_nextSessionToken;
/* owner: kernel L1132 */
extern volatile LONG64 cjgui_win_g_nextSessionGeneration;
/* owner: kernel L1133 */
extern volatile LONG64 cjgui_win_g_nextCoordinateEpoch;
/* owner: kernel L1134 */
extern volatile LONG64 cjgui_win_g_nextCompositionId;
#ifdef CJGUI_WINDOWS_SCENE_CONTRACT_TEST
/* owner: kernel L1138 */
extern volatile LONG64 cjgui_win_g_contractLiveTextTextureBytes;
/* owner: kernel L1139 */
extern volatile LONG cjgui_win_g_contractLiveTextTextureResources;
/* owner: probes_and_answers L20123 */
extern DWORD cjgui_win_g_testDestroyExecTid;
#endif

/* ---- defined in cjgui_windows_renderer_kernel.c ---- */
void cjgui_win_input_trace(const char *fmt, ...);
int cjgui_win_owner_trace_enabled(void);
void cjgui_win_trace(CjguiWindowsRendererSession *s,const char *stage,
    uint64_t a,uint64_t b,uint64_t c,uint64_t d,uint64_t e,uint64_t f);
void cjgui_win_trace_startup_paint(CjguiWindowsRendererSession *s, const char *event,
    uint64_t scene, uint32_t width, uint32_t height, uint32_t result);
void cjgui_win_trace_dump(CjguiWindowsRendererSession *s,FILE *out);
CjguiInternalRendererStatus cjgui_win_finish_pump_work(
    CjguiWindowsRendererSession *s, uint64_t started,
    CjguiInternalRendererStatus status);
void cjgui_win_dispatch_observed_message(CjguiWindowsRendererSession *s, MSG *message);
uint64_t cjgui_win_next_positive_counter(volatile LONG64 *counter);
void cjgui_win_ensure_session_lock(void);
CjguiWindowsRendererSession *cjgui_win_find_session(uint64_t token);
CjguiInternalRendererStatus cjgui_win_require_session(const CjguiWindowsRendererSession *s);
int cjgui_win_push_event_payload_internal(CjguiWindowsRendererSession *s,
    const CjguiInternalRendererEvent *event, const char *payload,
    uint32_t payloadLength, int terminal);
int cjgui_win_push_event_payload(CjguiWindowsRendererSession *s,
    const CjguiInternalRendererEvent *event, const char *payload, uint32_t payloadLength);
int cjgui_win_push_event(CjguiWindowsRendererSession *s,
    const CjguiInternalRendererEvent *event);
void cjgui_win_enqueue_window_event(CjguiWindowsRendererSession *s, uint32_t kind);
int cjgui_win_event_room(CjguiWindowsRendererSession *s, uint32_t events,
    uint32_t payloadBytes);
int cjgui_win_push_node_event(CjguiWindowsRendererSession *s, uint32_t index,
    const CjguiWindowsSceneNode *entry, uint64_t projectionVersion, uint32_t kind,
    uint32_t selectionStart, uint32_t selectionEnd, double x, double y,
    uint64_t bindingEpoch, const char *payload);
int cjgui_win_is_text_input_node(uint32_t kind);
int cjgui_win_is_pressable_node(uint32_t kind);
CjguiInternalRendererStatus cjgui_win_pop_event(CjguiWindowsRendererSession *s,
    CjguiInternalRendererEvent *outEvent);
void cjgui_win_initialize_empty_event(CjguiInternalRendererEvent *event);
int cjgui_win_cmd_ring_full_locked(CjguiWindowsRendererSession *s);
void cjgui_win_drain_dispatcher_commands(CjguiWindowsRendererSession *s, int skipPumpAndDestroy);
CjguiInternalRendererStatus cjgui_win_dispatch_sync_with_completed(uint64_t token,
    const char *apiName, uint32_t kind, CjguiWindowsUiProc proc, void *ctx,
    CjguiWindowsCtxFree ctxFree, uint32_t timeoutMs, uint64_t *outCommandId, uint64_t *outCompletedCommandId);
CjguiInternalRendererStatus cjgui_win_dispatch_sync(uint64_t token,
    const char *apiName, uint32_t kind, CjguiWindowsUiProc proc, void *ctx,
    CjguiWindowsCtxFree ctxFree, uint32_t timeoutMs, uint64_t *outCommandId);
void cjgui_win_free_ctx(void *ctx);
char *cjgui_win_dup_string(const char *value);
uint8_t *cjgui_win_dup_bytes(const void *bytes, uint32_t length);
void cjgui_win_fail_queued(CjguiWindowsRendererSession *s);
void cjgui_win_free_hold(CjguiWindowsRendererSession *s);
/* cjgui_internal_renderer_owner_clock_ns: already declared in cjgui_internal_renderer.h */
void cjgui_win_owner_trace_dump(FILE *out);

/* ---- defined in cjgui_windows_renderer_app.c ---- */
void cjgui_win_destroy_caller_phase_b(CjguiWindowsRendererSession *s);

/* ---- defined in cjgui_windows_renderer_gfx.c ---- */
void cjgui_win_release_graphics(CjguiWindowsRendererSession *s);
void cjgui_win_bind_scene_pipeline(CjguiWindowsRendererSession *s);
CjguiWindowsRotation cjgui_win_node_rotation(const CjguiInternalRendererComposableNode *node,
                                                   const CjguiInternalRendererComposableGeometry *geometry,
                                                   FLOAT x, FLOAT y, FLOAT width, FLOAT height);
CjguiInternalRendererStatus cjgui_win_draw_scene_quad_rotated(CjguiWindowsRendererSession *s,
    FLOAT x, FLOAT y, FLOAT width, FLOAT height, const FLOAT color[4],
    ID3D11ShaderResourceView *maskView, const CjguiWindowsRotation *rotation);
void cjgui_win_draw_windows_backdrop_blur(CjguiWindowsRendererSession *s,
    const CjguiInternalRendererComposableNode *node, FLOAT x, FLOAT y, FLOAT width,
    FLOAT height, FLOAT groupOpacity, const CjguiWindowsRotation *rotation,
    const D3D11_RECT *clip);
CjguiInternalRendererStatus cjgui_win_readback_scene_pixel_counts(CjguiWindowsRendererSession *s,
    uint64_t *outNonClear, uint64_t *outDark);
CjguiInternalRendererStatus cjgui_win_create_render_target(CjguiWindowsRendererSession *s);
void cjgui_win_enqueue_resize_event(CjguiWindowsRendererSession *s, uint32_t width, uint32_t height);
CjguiInternalRendererStatus cjgui_win_ensure_swap_chain_ready(CjguiWindowsRendererSession *s);
CjguiInternalRendererStatus cjgui_win_resize_swap_chain(CjguiWindowsRendererSession *s,
    uint32_t width, uint32_t height);
CjguiInternalRendererStatus cjgui_win_create_device_for_window(CjguiWindowsRendererSession *s,
    uint32_t clientWidth, uint32_t clientHeight);

/* ---- defined in cjgui_windows_renderer_textraster.c ---- */
int cjgui_win_text_budget_reserve_scratch(CjguiWindowsRendererSession *s, uint64_t bytes);
void cjgui_win_text_budget_release_scratch(CjguiWindowsRendererSession *s, uint64_t bytes);
void cjgui_win_release_text_raster_scratch(CjguiWindowsRendererSession *s);
int cjgui_win_retain_text_texture_lease(CjguiWindowsTextTextureLease *lease);
void cjgui_win_release_text_texture_lease(CjguiWindowsTextTextureLease **slot);
int cjgui_win_hresult_is_device_lost(HRESULT hr);
void cjgui_win_release_text_flight_leases(CjguiWindowsRendererSession *s,
    CjguiWindowsTextFlight *flight);
CjguiInternalRendererStatus cjgui_win_reap_text_flights(CjguiWindowsRendererSession *s);
CjguiInternalRendererStatus cjgui_win_begin_text_flight(CjguiWindowsRendererSession *s,
    const CjguiWindowsScene *scene, CjguiWindowsTextFlight **outFlight);
void cjgui_win_end_text_flight(CjguiWindowsRendererSession *s, CjguiWindowsTextFlight *flight);
CjguiInternalRendererStatus cjgui_win_drain_text_flights(CjguiWindowsRendererSession *s,
    uint32_t timeoutMs);
void cjgui_win_release_text_flight_queries(CjguiWindowsRendererSession *s);
int cjgui_win_utf8_offset_to_utf16(const char *value, uint64_t byteLength,
    uint64_t byteOffset, uint32_t *outUnits);
CjguiInternalRendererStatus cjgui_win_parse_style_run_list(const char *encoded,
    const char *value, CjguiWindowsTextStyleRun **outRuns, uint32_t *outCount);
uint64_t cjgui_win_scene_unique_text_texture_bytes(const CjguiWindowsScene *scene,
    uint32_t excludedNodeIndex);
CjguiInternalRendererStatus cjgui_win_poll_prepared_multiline_layout(
    CjguiWindowsRendererSession *s, uint32_t nodeIndex, uint64_t layoutKey,
    const CjguiWindowsSceneNode *node, const char *body, FLOAT maxWidth, FLOAT maxHeight,
    IDWriteTextLayout **outLayout);
void cjgui_win_release_prepared_layout_job(CjguiWindowsRendererSession *s);
CjguiInternalRendererStatus cjgui_win_create_measured_text_layout_for_factory(
    IDWriteFactory *factory, HRESULT *outFailure, const char *utf8, double fontSize,
    uint32_t fontWeight, uint32_t fontFamily, float maxWidth, float maxHeight,
    IDWriteTextLayout **outLayout, DWRITE_TEXT_METRICS *outMetrics,uint64_t *timings);
CjguiInternalRendererStatus cjgui_win_create_measured_text_layout(
    CjguiWindowsRendererSession *s, const char *utf8, double fontSize,
    uint32_t fontWeight, uint32_t fontFamily, float maxWidth, float maxHeight,
    IDWriteTextLayout **outLayout, DWRITE_TEXT_METRICS *outMetrics);
CjguiInternalRendererStatus cjgui_win_create_styled_text_layout(
    CjguiWindowsRendererSession *s, CjguiWindowsSceneNode *node, const char *text,
    float maxWidth, float maxHeight, IDWriteTextLayout **outLayout,
    DWRITE_TEXT_METRICS *outMetrics);
int cjgui_win_selection_paint_disabled(void);
CjguiInternalRendererStatus cjgui_win_rasterize_text_layout(CjguiWindowsRendererSession *s,
    CjguiWindowsSceneNode *node, const char *runText, IDWriteTextLayout *layout,
    double logicalWidth, double logicalHeight, double originX, double originY, int applyRuns,
    int scrollBand, uint32_t extraSliceCount, CjguiWindowsTextBand *extraSlices,
    CjguiWindowsTextTextureLease **outLease,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outNonzero);

/* ---- defined in cjgui_windows_renderer_geometry.c ---- */
void cjgui_win_clip_constraint(const CjguiWindowsSceneNode *entry, uint32_t index,
    double *x, double *y, double *width, double *height, double *radius);
int cjgui_win_node_clip_bounds(const CjguiWindowsSceneNode *entry, double scale,
    LONG width, LONG height, LONG *outLeft, LONG *outTop, LONG *outRight, LONG *outBottom);
int cjgui_win_entry_contains_point(const CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *entry, double x, double y);
CjguiWindowsSceneNode *cjgui_win_node_at_accepted_point(CjguiWindowsRendererSession *s,
    double x, double y, uint32_t *outIndex);
char *cjgui_win_copy_valid_utf8(const char *value, uint64_t maxBytes, uint64_t *outBytes,
    CjguiInternalRendererStatus *outStatus);
uint64_t cjgui_win_fnv1a64(uint64_t seed, const void *data, size_t length);
CjguiWindowsSceneNode *cjgui_win_scene_node_by_id(CjguiWindowsScene *scene, uint64_t nodeId);
CjguiInternalRendererStatus cjgui_win_node_rect_impl(uint64_t token,
    uint64_t nodeId, int64_t *outX, int64_t *outY, int64_t *outWidth, int64_t *outHeight);
CjguiInternalRendererStatus cjgui_win_validate_text_grapheme_boundary(
    const char *utf8, uint64_t length, uint64_t byteOffset, uint32_t *outUtf16);
const char *cjgui_win_text_layout_value(const CjguiWindowsSceneNode *node);
CjguiInternalRendererStatus cjgui_win_text_layout_units(
    const char *utf8, uint64_t *outBytes, uint32_t *outUnits);
void cjgui_win_position_windows_system_composition(CjguiWindowsRendererSession *s);
CjguiInternalRendererStatus cjgui_win_text_position_v1_impl(
    uint64_t token, uint64_t nodeId, uint64_t expectedSceneVersion, uint32_t op,
    int64_t displayByte, uint32_t renderSide, uint64_t layoutLease, uint64_t stopId,
    uint32_t direction, double x, double y, uint64_t *meta, double *rect);
CjguiInternalRendererStatus cjgui_win_query_present_impl(uint64_t token,
    uint64_t ticketId, CjguiInternalRendererPresentReceipt *outReceipt);
CjguiInternalRendererStatus cjgui_win_measure_composable_multiline_natural_height_impl(
    uint64_t token, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, uint32_t *outHeight);
CjguiInternalRendererStatus cjgui_win_measure_composable_text_impl(
    uint64_t token, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t maximumWidth,
    CjguiInternalRendererTextMeasurement *outMeasurement);
/* cjgui_internal_renderer_text_position_v1: already declared in cjgui_internal_renderer.h */
CjguiInternalRendererStatus cjgui_win_selection_position_readonly_proc(
    CjguiWindowsRendererSession *s, void *raw);
CjguiInternalRendererStatus cjgui_win_text_stop_resolve_impl(uint64_t token, uint64_t nodeId,
    int64_t displayByte, uint32_t branchIn, uint64_t expectedSceneVersion,
    uint32_t *outByte, uint32_t *outBranch, uint32_t *outLineFirstChar,
    uint32_t *outLineLength, double *outX);
CjguiInternalRendererStatus cjgui_win_text_stop_neighbor_impl(uint64_t token, uint64_t nodeId,
    int64_t displayByte, uint32_t branchIn, uint32_t left, uint64_t expectedSceneVersion,
    uint32_t *outByte, uint32_t *outBranch);
CjguiInternalRendererStatus cjgui_win_diagnostic_node_geometry_impl(uint64_t token, uint32_t nodeIndex,
    CjguiInternalRendererDiagnosticNodeGeometry *outGeometry);
int cjgui_win_utf16_length(const char *utf8, uint32_t *outLength);
int cjgui_win_utf8_offset_for_utf16(const char *utf8, uint32_t target,
    uint64_t *outByteOffset);
CjguiInternalRendererStatus cjgui_internal_renderer_grapheme_cluster_range(
    const char *utf8, uint64_t declaredLength, uint64_t offsetByte,
    uint64_t *outStartByte, uint64_t *outEndByte);
int cjgui_win_utf8_grapheme_boundary(const char *utf8, uint64_t length,
    uint64_t offset);

/* ---- defined in cjgui_windows_renderer_scroll_bands.c ---- */
int cjgui_win_retain_text_bands(CjguiWindowsTextBands *bands);
void cjgui_win_release_text_bands(CjguiWindowsTextBands **slot);
CjguiInternalRendererStatus cjgui_win_prepare_text_bands(CjguiWindowsRendererSession *s,
    const CjguiWindowsScene *scene, uint32_t index, CjguiWindowsSceneNode *node,
    CjguiWindowsTextRasterRect rect, double contentHeight, int *handled);
CjguiInternalRendererStatus cjgui_win_draw_text_bands(CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *node, FLOAT x, FLOAT y, FLOAT scale, FLOAT opacity,
    const CjguiWindowsRotation *rotation, const D3D11_RECT *scissor);

/* ---- defined in cjgui_windows_renderer_scene.c ---- */
void cjgui_win_release_scene_node(CjguiWindowsSceneNode *node);
void cjgui_win_release_scene(CjguiWindowsScene *scene);
int cjgui_win_text_node_kind(uint32_t kind);
CjguiInternalRendererStatus cjgui_win_clone_scene_node(CjguiWindowsSceneNode *out,
    const CjguiWindowsSceneNode *source);
void cjgui_win_trace_small_display(CjguiWindowsRendererSession *s, const char *stage,
    uint64_t preparation, uint64_t scene, const CjguiWindowsSceneNode *node);
void cjgui_win_release_node_textures_only(CjguiWindowsSceneNode *node);
CjguiInternalRendererStatus cjgui_win_prepare_scene_node_raster(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene, uint32_t index, CjguiWindowsSceneNode *node);
CjguiInternalRendererStatus cjgui_win_prepare_scene_node_text(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene, uint32_t nodeIndex, CjguiWindowsSceneNode *node);
CjguiInternalRendererStatus cjgui_win_replace_windows_multiline_viewport(
    CjguiWindowsRendererSession *s, uint32_t index, double offset);
int cjgui_win_scroll_windows_multiline_viewport(CjguiWindowsRendererSession *s,
    uint32_t index, int delta, UINT wheelLines);
void cjgui_win_preserve_accepted_multiline_viewport(CjguiWindowsRendererSession *s,
    CjguiWindowsSceneNode *candidate);
CjguiWindowsTextRunDeclaration *cjgui_win_text_runs_by_id(CjguiWindowsRendererSession *s,
    uint64_t nodeId);
uint64_t cjgui_win_prep_clock_ns(void);
void cjgui_win_prep_log(const char *event, CjguiWindowsRendererSession *s,
    uint64_t a, uint64_t b);
void cjgui_win_prep_release_scene_nodes(CjguiWindowsSceneNode *nodes, uint32_t count);
void cjgui_win_prep_clear_active_fields(CjguiWindowsRendererSession *s);
int cjgui_win_prep_retire_unit(CjguiWindowsRendererSession *s);
int cjgui_win_prep_drain(CjguiWindowsRendererSession *s, uint64_t ownerDeadline);
CjguiInternalRendererStatus cjgui_win_begin_composable_preparation_impl(
    uint64_t token, uint64_t preparationId, uint64_t baseSceneVersion,
    uint64_t projectionVersion, uint32_t nodeCount);
int cjgui_win_reuse_prepared_node(CjguiWindowsRendererSession *s, uint32_t index,
    const CjguiInternalRendererComposableNode *node, const CjguiInternalRendererComposableGeometry *geometry);
CjguiInternalRendererStatus cjgui_win_prepare_composable_node_impl(
    uint64_t token, uint64_t preparationId, uint32_t index,
    const CjguiInternalRendererComposableNode *node,
    const CjguiInternalRendererComposableGeometry *geometry,
    const char *label, const char *value, const char *semanticId,
    const char *bindingKey, const char *rowKey, const char *parentRowKey,
    const char *semanticLabel, const char *encodedRuns);
CjguiInternalRendererStatus cjgui_win_advance_composable_preparation_impl(
    uint64_t token, uint64_t preparationId, uint64_t deadlineNs, uint32_t *outReady);
CjguiInternalRendererStatus cjgui_win_promote_composable_preparation_impl(
    uint64_t token, uint64_t preparationId);
CjguiInternalRendererStatus cjgui_win_cancel_composable_preparation_impl(
    uint64_t token, uint64_t preparationId);
CjguiInternalRendererStatus cjgui_win_configure_composable_scene_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t nodeCount);
CjguiInternalRendererStatus cjgui_win_discard_composable_scene_candidate_impl(
    uint64_t token);
CjguiInternalRendererStatus cjgui_win_set_composable_scene_geometry_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t nodeIndex,
    const CjguiInternalRendererComposableGeometry *geometry);
void cjgui_win_release_image_resource(CjguiWindowsImageResource *r);
CjguiWindowsImageResource *cjgui_win_find_image_resource(CjguiWindowsRendererSession *s,
    const char *path, const char *identifier, uint64_t version);
CjguiInternalRendererStatus cjgui_win_create_image_gpu(CjguiWindowsRendererSession *s,
    CjguiWindowsTextTextureLease *lease);
CjguiInternalRendererStatus cjgui_win_prepare_image(CjguiWindowsRendererSession *s,
    const char *path,const char *identifier,uint64_t version,const uint8_t *encoded,uint32_t length,
    CjguiWindowsImageResource **out);
CjguiInternalRendererStatus cjgui_win_set_composable_scene_node_impl(
    uint64_t token, uint32_t nodeIndex, const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion);
CjguiInternalRendererStatus cjgui_win_set_composable_scene_node_bytes_impl(
    uint64_t token, uint32_t nodeIndex, const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion,
    const uint8_t *bytes, uint32_t length);
CjguiInternalRendererStatus cjgui_win_set_composable_node_semantic_identity_impl(
    uint64_t token, uint32_t nodeIndex, const char *semanticId);
CjguiInternalRendererStatus cjgui_win_set_composable_node_semantic_metadata_impl(
    uint64_t token, uint32_t nodeIndex, const char *bindingKey, const char *rowKey,
    const char *parentRowKey, const char *semanticLabel);
CjguiInternalRendererStatus cjgui_win_set_composable_text_runs_impl(
    uint64_t token, uint64_t nodeId, const char *encoded);

/* ---- defined in cjgui_windows_renderer_present.c ---- */
CjguiInternalRendererStatus cjgui_win_stage_window_background_impl(
    uint64_t token, uint64_t projectionVersion, uint32_t mode, uint32_t colorScheme);
CjguiInternalRendererStatus cjgui_win_window_background_snapshot_impl(
    uint64_t token, CjguiInternalRendererWindowBackgroundSnapshot *outSnapshot);
CjguiInternalRendererStatus cjgui_win_composable_viewport_impl(
    uint64_t token, CjguiInternalRendererViewport *outViewport);
CjguiInternalRendererStatus cjgui_win_acknowledge_present_impl(uint64_t token, uint64_t ticketId);
CjguiInternalRendererStatus cjgui_win_recover_graphics(CjguiWindowsRendererSession *s,int controlled);
uint64_t cjgui_win_preview_node_geometry_key(CjguiWindowsRendererSession *s,
    const CjguiWindowsSceneNode *node);
uint64_t cjgui_win_preview_batch_key(const CjguiWindowsPreviewPaintBatch *batch);
int cjgui_win_preview_batch_matches(CjguiWindowsRendererSession *s,
    CjguiWindowsScene *scene);
int cjgui_win_revalidate_preview_batch(CjguiWindowsRendererSession *s);
void cjgui_win_request_selection_paint_service(CjguiWindowsRendererSession *s);
int cjgui_win_observation_body_matches(int64_t mirrorStart, const char *body,
    int64_t postStart, const char *postBody, int64_t editStart, int64_t editEnd);
CjguiInternalRendererStatus cjgui_win_prepare_composable_image_resource_impl(
    uint64_t token, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState);
CjguiInternalRendererStatus cjgui_win_composable_image_resource_state_impl(
    uint64_t token, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState);
CjguiInternalRendererStatus cjgui_win_refresh_windows_selection_paint(CjguiWindowsRendererSession *s);

/* ---- defined in cjgui_windows_renderer_pointer_input.c ---- */
void cjgui_win_free_mouse_target(CjguiWindowsRendererSession *s);
void cjgui_win_cancel_mouse_gesture(CjguiWindowsRendererSession *s);
void cjgui_win_cancel_mouse_on_coordinate_change(CjguiWindowsRendererSession *s);
int cjgui_win_transfer_windows_wheel(CjguiWindowsRendererSession *s,
    CjguiWindowsRawRecord *raw);
void cjgui_win_dispatch_raw_message(CjguiWindowsRendererSession *s, uint32_t message,
    uint64_t wParam, int64_t lParam, int64_t frozenModifiers, int64_t imeSlot);
int64_t cjgui_win_keyboard_modifiers(void);

/* ---- defined in cjgui_windows_renderer_plain_engine.c ---- */
int cjgui_win_plain_text_insert(CjguiWindowsRendererSession *s, const WCHAR *units,
    uint32_t count);
int cjgui_win_plain_text_insert_utf8(CjguiWindowsRendererSession *s,
    const char *text, uint32_t bytes);
int cjgui_win_plain_text_delete(CjguiWindowsRendererSession *s, int forward);
int cjgui_win_plain_text_key(CjguiWindowsRendererSession *s, WPARAM key,
    int64_t frozenModifiers);
void cjgui_win_plain_text_refresh(CjguiWindowsRendererSession *s);
int cjgui_win_focus_kind_eligible(uint32_t kind);
int cjgui_win_focus_is_text_kind(uint32_t kind);
int cjgui_win_focus_is_direct_text_kind(uint32_t kind);
int cjgui_win_focus_scene_entry_index(CjguiWindowsRendererSession *s, uint32_t *outIndex);
int cjgui_win_focus_tab_inserts(CjguiWindowsRendererSession *s);
int cjgui_win_clipboard_write_utf8(HWND owner, const char *utf8, uint32_t length);
char *cjgui_win_clipboard_read_utf8(HWND owner, uint32_t *outLength);

/* ---- defined in cjgui_windows_renderer_ownedtext_gate.c ---- */
void cjgui_win_ime_frozen_free_slot(CjguiWindowsRendererSession *s, int64_t slot);
void cjgui_win_ime_frozen_free_all(CjguiWindowsRendererSession *s);
int64_t cjgui_win_freeze_ime_composition(CjguiWindowsRendererSession *s,
    LPARAM flags);
void cjgui_win_deferred_clear(CjguiWindowsRendererSession *s);
void cjgui_win_recovery_clear(CjguiWindowsRendererSession *s);
int cjgui_win_stash_recovery(CjguiWindowsRendererSession *s, uint32_t reason,
    uint32_t outcome, uint64_t inputId, uint64_t bindingEpoch,
    uint64_t requestId, uint32_t kind, const char *bytes, uint32_t length,
    const char *extraBytes, uint32_t extraLength, int64_t modifiers,
    uint32_t repeatCount, uint64_t compositionId, uint32_t phase,
    uint32_t cursor16);
int cjgui_win_nav_barrier_stash_to_recovery(CjguiWindowsRendererSession *s,
    uint32_t outcome);
CjguiInternalRendererStatus cjgui_win_finish_source_install_impl(uint64_t token,
    uint64_t requestId, uint32_t outcome, uint64_t receiptNonce);
int32_t cjgui_win_cancel_composition_impl(uint64_t token,
    int32_t *outHadMarked, int32_t *outCancelReturned);
void cjgui_win_clear_pending_owned_input(CjguiWindowsRendererSession *s);
int cjgui_win_queue_owned_range_replace(CjguiWindowsRendererSession *s,
    const char *insert, uint32_t insertLength, int64_t frozenModifiers,
    uint32_t repeatCount);
int cjgui_win_plain_text_composition(CjguiWindowsRendererSession *s, int64_t imeSlot);
int cjgui_win_enqueue_windows_navigation(CjguiWindowsRendererSession *s, const char *intent,
    int64_t frozenModifiers);
int cjgui_win_nav_barrier_release(CjguiWindowsRendererSession *s, int replay);
void cjgui_win_clear_pending_ime_successor(CjguiWindowsRendererSession *s);
int cjgui_win_recover_pending_ime_successor(CjguiWindowsRendererSession *s,
    uint32_t outcome);
int cjgui_win_handle_windows_ime_composition(CjguiWindowsRendererSession *s,
    LPARAM flags, int64_t imeSlot);
void cjgui_win_retry_kept_ime_frozen(CjguiWindowsRendererSession *s);
void cjgui_win_end_windows_ime_composition(CjguiWindowsRendererSession *s);
void cjgui_win_finish_windows_composition_after_presentation(CjguiWindowsRendererSession *s);
void cjgui_win_synchronize_owned_proxy_after_presentation(CjguiWindowsRendererSession *s);
void cjgui_win_start_pending_ime_successor(CjguiWindowsRendererSession *s);
CjguiInternalRendererStatus cjgui_win_restore_composable_selection_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *expectedValue, uint32_t selectionStart,
    uint32_t selectionEnd, uint32_t *outSelectionStart, uint32_t *outSelectionEnd);
CjguiInternalRendererStatus cjgui_win_install_owned_source_selection_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint64_t sceneVersion,
    uint64_t bindingEpoch, uint64_t requestId, uint64_t deadlineNs,
    const char *expectedValue, uint32_t selectionStart, uint32_t selectionEnd,
    uint32_t *outSelectionStart, uint32_t *outSelectionEnd, uint8_t *outDeferred);
CjguiInternalRendererStatus cjgui_win_read_composable_selection_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *expectedValue,
    uint32_t *outSelectionStart, uint32_t *outSelectionEnd);
CjguiInternalRendererStatus cjgui_win_recover_active_text_proxy_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    const char *acceptedValue, uint32_t *outSelectionStart, uint32_t *outSelectionEnd);
CjguiInternalRendererStatus cjgui_win_reanchor_composition_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t sceneVersion, const char *newBaseText, uint32_t replacementStart16,
    uint32_t replacementLength16, uint32_t *outMechanism, uint32_t *outMarkedStart16,
    uint32_t *outMarkedLength16, uint32_t *outInnerStart16, uint32_t *outInnerEnd16);
CjguiInternalRendererStatus cjgui_win_arm_composition_reanchor_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    const char *baseText, uint32_t replacementStart16, uint32_t replacementLength16);
CjguiInternalRendererStatus cjgui_win_set_composable_owned_text_session_impl(
    uint64_t token, uint64_t nodeId, int64_t resourceId, uint32_t nodeKind,
    uint64_t bindingEpoch, uint32_t enabled);

/* ---- defined in cjgui_windows_renderer_installed_range.c ---- */
char *cjgui_win_duplicate_utf8_bytes(const char *text, size_t length);
void cjgui_win_range_disarm(CjguiWindowsRendererSession *s);

/* ---- defined in cjgui_windows_renderer_probes_and_answers.c ---- */
void cjgui_win_test_probe_tick(CjguiWindowsRendererSession *s);

typedef struct CjguiWindowsPreviewDecorationCtx {
    uint64_t publicationId, rendererGeneration, bindingEpoch;
    uint64_t ownerVersion, ownerRevision, projectionId, sceneVersion;
    FLOAT red, green, blue, alpha;
    char *rows;
} CjguiWindowsPreviewDecorationCtx;


#ifdef CJGUI_WIN_WHITEBOX
#define CJGUI_WIN_WHITEBOX_LOCAL
CjguiInternalRendererStatus cjgui_win_set_scene_geometry(CjguiWindowsRendererSession *s,
    uint64_t projectionVersion, uint32_t index,
    const CjguiInternalRendererComposableGeometry *geometry);
CjguiInternalRendererStatus cjgui_win_present_composable_scene_impl(
    uint64_t token, CjguiInternalRendererFrameObservation *outObservation);
int cjgui_win_frame_mapped_readable(const void *pixels,size_t pitch,size_t width,size_t height);
int cjgui_win_frame_sample_bounds(double left,double top,double right,double bottom,
    uint32_t width,uint32_t bandTop,uint32_t bandBottom,uint32_t out[4]);
int cjgui_win_frame_sample_node_hash(const void *pixels,size_t pitch,
    uint32_t width,uint32_t top,uint32_t bottom,double left,double nodeTop,
    double right,double nodeBottom,uint64_t *outHash,uint32_t bounds[4]);
void cjgui_win_freeze_frame_evidence(CjguiWindowsRendererSession *s, struct CjguiWindowsScene *scene);
int cjgui_win_roi_asset(CjguiWindowsRendererSession *s,CjguiWindowsSceneNode *n,
    const CjguiWindowsSelectionDrawRow *r,const char *directory,char inputName[128]);
int cjgui_win_roi_bmp(CjguiWindowsRendererSession *s,const char *directory,const char *name,
    const D3D11_MAPPED_SUBRESOURCE *map,uint32_t bandTop,const uint32_t box[4],int bgra);
void cjgui_win_settle_preview_paint_presentation(CjguiWindowsRendererSession *s);
CjguiInternalRendererStatus cjgui_win_focus_composable_node_impl(
    uint64_t token, uint64_t nodeId);
CjguiInternalRendererStatus cjgui_win_clear_preview_decoration_proc(
    CjguiWindowsRendererSession *s, void *raw);
CjguiInternalRendererStatus cjgui_win_stage_preview_decoration_proc(
    CjguiWindowsRendererSession *s, void *raw);
CjguiInternalRendererStatus cjgui_internal_renderer_reap_orphaned_command(
    uint64_t token, uint64_t *outCommandId,
    CjguiInternalRendererStatus *outStatus);
#else
#define CJGUI_WIN_WHITEBOX_LOCAL static
#endif

#ifdef CJGUI_WIN_RESTORE_FIXTURE_HOOKS
#include "windows_ordinary_restore_fixture_hooks.h"
#endif
#ifdef CJGUI_WIN_PREP_CLOSE_FIXTURE_HOOKS
#include "windows_preparation_close_fixture_hooks.h"
#endif

#endif /* CJGUI_WINDOWS_RENDERER_INTERNAL_H */
