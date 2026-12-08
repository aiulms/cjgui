// runtime/cjgui/native/cjgui_internal_renderer.h
//
// INTERNAL / UNSTABLE C ABI.
//
// This header declares the runtime-owned internal renderer sidecar ABI.
// It is NOT a public, stable, or installable header. Symbols are prefixed
// with `cjgui_internal_renderer_` to keep them visibly internal. No
// compatibility is promised across versions.
//
// The Cangjie runtime owns the session lifecycle and the bounded event pump.
// The C side never calls [NSApplication run]; it submits at most one private,
// generation-bound AppKit pump ticket per session. The Cangjie owner polls and
// consumes the POD result on a later turn.
//
// Principles enforced here and in the .m:
//  - AppKit work runs only on the main thread. A native macOS application
//    launcher can opt in to asynchronous main-queue dispatch from its Cangjie
//    worker; without that opt-in, off-main calls fail closed with NOT_MAIN_THREAD.
//  - No Objective-C / Metal pointer is ever returned to Cangjie. Only a
//    uint64_t session token and POD result/event structs cross the boundary.
//  - The C side never stores addresses of Cangjie-provided inout parameters.
//  - Session capacity is intentionally tiny (e.g. 2).
//  - pumpEvent is bounded: it never waits longer than the caller's timeout
//    (<= 16 ms).

#ifndef CJGUI_INTERNAL_RENDERER_H
#define CJGUI_INTERNAL_RENDERER_H

#include <stdint.h>
#define CJGUI_INTERNAL_RENDERER_WINDOW_STATE_VERSION 1
// Private scalar transport, tied to a live renderer-session generation.
// [fullscreen,transition,revision,minimized,visible,pointWidth,pointHeight,
//  failure,generation,drawableWidth,drawableHeight]. Request success is not
// an entered/exited receipt; only actual AppKit state is reported.
#include <stddef.h>

// Bumped whenever the node POD changes. The OHOS fork header carries the same
// constant and the session handshake rejects a mismatch.
#define CJGUI_INTERNAL_RENDERER_ABI_VERSION 8u

#ifdef __cplusplus
extern "C" {
#endif

// Internal status enum. Values are stable within R1 but the enum as a whole
// is internal/unstable.
typedef enum CjguiInternalRendererStatus {
    CJGUI_INTERNAL_RENDERER_OK = 0,
    CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD = 1,
    CJGUI_INTERNAL_RENDERER_APP_INIT_FAILED = 2,
    CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED = 3,
    CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE = 4,
    CJGUI_INTERNAL_RENDERER_METAL_COMMAND_QUEUE_UNAVAILABLE = 5,
    CJGUI_INTERNAL_RENDERER_METAL_LAYER_UNAVAILABLE = 6,
    CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE = 7,
    CJGUI_INTERNAL_RENDERER_METAL_COMMAND_BUFFER_UNAVAILABLE = 8,
    CJGUI_INTERNAL_RENDERER_METAL_ENCODER_UNAVAILABLE = 9,
    CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED = 10,
    CJGUI_INTERNAL_RENDERER_INVALID_SESSION = 11,
    CJGUI_INTERNAL_RENDERER_SESSION_TABLE_FULL = 12,
    CJGUI_INTERNAL_RENDERER_READBACK_FAILED = 13,
    // The caller supplied bytes that are not a complete UTF-8 string. This
    // remains an internal status; the Cangjie wrapper maps it to a value-only
    // experimental API reason and never exposes the native enum.
    CJGUI_INTERNAL_RENDERER_INVALID_UTF8 = 14,
    // A platform transfer offer or payload did not match the currently
    // accepted Cangjie declaration or its explicit byte bound.
    CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED = 15,
    // The candidate's visible text tiles exceeded a bounded allocation or
    // the 24 MiB accepted-scene text budget. The old scene stays accepted.
    CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED = 16,
    // Hit testing needs the node to be present in the currently accepted scene;
    // a miss is reported distinctly so a caller can tell "not staged yet" from a
    // programming error instead of silently receiving offset 0.
    CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND = 17,
    CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY = 18,
    // No accepted scene nodes are staged at all, as opposed to the requested id
    // being absent from a staged scene.
    CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED = 19,
    // A native ticket owns the staged candidate until its terminal decision.
    CJGUI_INTERNAL_RENDERER_PRESENT_PENDING = 20,
    // A staged effect group failed bounded target admission. The previous
    // accepted scene and every texture generation it uses remain untouched.
    CJGUI_INTERNAL_RENDERER_EFFECT_RESOURCE_BUDGET_EXCEEDED = 22,
    CJGUI_INTERNAL_RENDERER_EFFECT_DECLARATION_REJECTED = 23,
    CJGUI_INTERNAL_RENDERER_PNG_INVALID = 25,
    CJGUI_INTERNAL_RENDERER_PNG_DIMENSION_EXCEEDED = 26,
    CJGUI_INTERNAL_RENDERER_PNG_DECODE_FAILED = 27,
    CJGUI_INTERNAL_RENDERER_PNG_RESOURCE_BUDGET_EXCEEDED = 28,
    CJGUI_INTERNAL_RENDERER_PNG_PAYLOAD_TOO_LARGE = 29,
    CJGUI_INTERNAL_RENDERER_PNG_QUEUE_BUDGET_EXCEEDED = 30,
    CJGUI_INTERNAL_RENDERER_PNG_UNSUPPORTED = 31,
    // A1 票据协议：会话仍有未确认（未 ACK）的提交票据，销毁被拒绝。
    // 依据 Astra pending-transaction/answer.md 第 4 点：destroy 直接清 g_pending
    // 只能阻止槽位误认领，不能证明原事务结算完成；旧实例身份也不得在资源仍
    // 存活时被复用。
    CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED = 21,
    // The requested byte offset does not name a grapheme cluster boundary
    // candidate (it splits a UTF-8 scalar, or sits past the buffer end), so no
    // cluster range can be proven for it. Distinct from INVALID_UTF8: the
    // buffer itself decoded fine.
    CJGUI_INTERNAL_RENDERER_GRAPHEME_BOUNDARY_INVALID = 24,
    // The platform text service cannot answer grapheme-cluster queries on this backend, so NO
    // cluster can be named. A named refusal, never a scalar fallback: the caller keeps the
    // original text and reports this state (OHOS text-service bridging is not wired yet).
    CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED = 32,
    // The caller's expected accepted-scene version no longer matches the
    // staged scene: the query's position identity is stale, the caller must
    // re-resolve against the current scene instead of using mixed facts.
    CJGUI_INTERNAL_RENDERER_SCENE_STALE = 33,
    // A display-range query named a byte that is not a strict UTF-8 boundary
    // (mid-scalar) or lies past the staged text: the caller keeps the text and
    // the original selection, never a clamped stand-in (M1 contract).
    CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID = 34,
    // The visual-navigation query could not enumerate the caret line's
    // insertion points within the bounded budget: no neighbor is named, the
    // caller keeps caret and selection (M2 contract; never a half-line scan).
    CJGUI_INTERNAL_RENDERER_VISUAL_NAV_UNSUPPORTED = 35,
    // A marshaled UI-thread command waited out its bounded watchdog before it
    // started: it was atomically cancelled and never executed. The caller may
    // submit a fresh command but must not assume any effect happened.
    CJGUI_INTERNAL_RENDERER_COMMAND_TIMEOUT = 37,
    // A marshaled UI-thread command was already running when its wait expired:
    // it ran exactly once and its result is retained for reap. The caller must
    // NOT resubmit the side effect; reap the outcome, then re-read state.
    CJGUI_INTERNAL_RENDERER_COMMAND_IN_FLIGHT = 38,
    // No frame/ticket was submitted. An actual A input must be dispatched
    // before this candidate; a Pending pump request alone never returns it.
    CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING = 39,
    // The scene committed and the original selection installed. A later
    // physical focus now owns this same scene, so the old owner receipt may
    // not be published as current.
    CJGUI_INTERNAL_RENDERER_INSTALLED_OWNER_FOCUS_SUPERSEDED = 40,
    // An extended private style run has an unknown tag or malformed fields.
    // No candidate using it may become accepted or fall back to ordinary runs.
    CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID = 36,
    CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR = 99,
    // The caller-supplied output buffer was too small for the chosen path.
    CJGUI_INTERNAL_RENDERER_BUFFER_TOO_SMALL = 100,
    // A user-assistance bridge call received a null/empty required argument.
    CJGUI_INTERNAL_RENDERER_INVALID_ARGUMENT = 101
} CjguiInternalRendererStatus;

// Lifecycle / event kinds returned by pumpEvent.
typedef enum CjguiInternalRendererEventKind {
    CJGUI_INTERNAL_RENDERER_EVENT_NONE = 0,
    CJGUI_INTERNAL_RENDERER_EVENT_CLOSE_REQUESTED = 1,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_SELECT_RECORD = 2,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_TOGGLE_RECORD = 3,
    // These change only the renderer viewport. Cangjie consumes them to
    // select a different bounded projection; they never mutate list truth.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_VIEWPORT_PREVIOUS = 4,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_VIEWPORT_NEXT = 5,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_FOCUS = 6,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_TEXT_CHANGED = 7,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_BOOLEAN_CHANGED = 8,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_APPLY = 9,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_FORM_CANCEL = 10,
    // A bounded native input queue refused a new interaction after preserving
    // every interaction already accepted. Cangjie surfaces a retry message;
    // it must never reinterpret this as a successful domain edit.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_INPUT_QUEUE_FULL = 11,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_SELECT = 12,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_PREVIOUS_PAGE = 13,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_NEXT_PAGE = 14,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_CREATE = 15,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_DELETE = 16,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_UNDO = 17,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_REDO = 18,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_SAVE = 19,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_COPY = 20,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_NEW = 21,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_OPEN = 22,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_SAVE_AS = 23,
    // A native window close is not permission to discard application state.
    // The collection domain receives this request and explicitly chooses to
    // keep the window open or call request_close after save/discard.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_CLOSE = 24,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_DISCARD = 25,
    // The native view only owns this transient query text. Cangjie applies it
    // to its projection; it never becomes collection or rule-set state.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_FILTER_CHANGED = 26,
    // Generic composable-scene intents. Their recordIndex is the current
    // scene-node array index; projectionVersion prevents Cangjie from mapping
    // a queued intent onto a replacement node after a rebuild.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE = 27,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED = 28,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED = 29,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL = 30,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS = 31,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_RESIZED = 32,
    // Selection is platform-owned query state. It never invokes a domain
    // action, but lets the live window projection answer a later read.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED = 33,
    // Native emits only a normalized command name. Cangjie resolves it
    // through an application-provided binding to an ordinary control action.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND = 34,
    // A focused button inside a composable scroll area can delegate list
    // navigation to its Cangjie-owned range state. Text controls keep their
    // normal AppKit editing commands and never enter this route.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE = 35,
    // Escape is a generic layer-dismiss request against the currently
    // rendered node identity. Cangjie decides whether that layer can close.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER = 36,
    // Continuous pointer phases remain separate so a bounded FIFO may merge
    // only same-target updates and can never lose a terminal end/cancel.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN = 37,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE = 38,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END = 39,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL = 40,
    // An AppKit NSMenuItem never owns an application callback.  Its action
    // only carries the stable command id into the same bounded Cangjie FIFO
    // as the keyboard route, where the accepted scene revalidates it.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_MENU_COMMAND = 41,
    // Standard AppKit Quit is only a process-level intent.  It is delivered
    // to the current Cangjie application turn, whose existing exit-decision
    // provider may reject it without closing any projection.
    CJGUI_INTERNAL_RENDERER_EVENT_APPLICATION_EXIT_REQUESTED = 42,
    // These are framework-owned visual interaction phases. They carry the
    // same copied scene identity as every other composable event; Cangjie
    // resolves paint from it, while native retains only short-lived mouse
    // routing needed to decide whether release may activate.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_ENTER = 43,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_LEAVE = 44,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN = 45,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_END = 46,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL = 47,
    // Native copies a bounded declared value and stable scene identity only.
    // Cangjie revalidates the target and invokes the established owner.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_COPY = 48,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_PASTE = 49,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_DROP = 50,
    // A file read is asynchronous: BEGIN reserves one receipt identity;
    // REJECTED settles it without invoking the image owner.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_BEGIN = 53,
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FILE_TRANSFER_REJECTED = 54,
    // A human edit delivered as an edit DELTA instead of the whole value.
    // `selectionStart`/`selectionEnd` are the replaced UTF-16 range in the
    // version the value was projected from, and the form text is the inserted
    // replacement string. Consumers that need the resulting value keep the
    // existing TEXT_CHANGED event; a range-text consumer uses this one and never
    // has to diff the full text.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED = 51,
    // A secondary pointer press is a context-menu request against the exact
    // accepted scene target. It never changes focus, selection or activation.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_CONTEXT_MENU_REQUEST = 56,
    // A small clipboard token for one explicitly enabled installed text owner.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_OWNED_TEXT_CLIPBOARD_PASTE = 57,
    // One platform composition phase (IME marked text) routed to the single
    // window-owned Cangjie text session bound to this node. `formText` carries
    // the preedit on update (phase 1) or the final text on commit (phase 2);
    // cancel (phase 3) carries no text. Emitted ONLY while the window's
    // `set_composable_owned_text_session` declaration names this node with a
    // matching binding epoch; every other node keeps the ordinary text events
    // above and never receives this kind.
    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION = 52
} CjguiInternalRendererEventKind;

typedef enum CjguiInternalRendererTextCompositionPhase {
    CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_UPDATE = 1,
    CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT = 2,
    CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_CANCEL = 3
} CjguiInternalRendererTextCompositionPhase;

typedef enum CjguiInternalRendererDataTransferRole {
    CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE = 1,
    CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET = 2
} CjguiInternalRendererDataTransferRole;

typedef enum CjguiInternalRendererComposableNodeKind {
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_VERTICAL = 1,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_HORIZONTAL = 2,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT = 3,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON = 4,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT = 5,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT = 6,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT = 7,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA = 8,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE = 9,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT = 10,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_LAYER_BACKDROP = 12,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_SPLIT_DIVIDER = 13,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER = 14,
    // Bounded, Cangjie-described geometry. The payload is copied into the
    // existing generic scene-node value; this enum carries no GPU object or
    // public native rendering API.
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC = 15,
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_TABS = 16,
    // One tab TITLE inside a tab container's title row. It is an ordinary
    // focusable/actionable composable node: activation and AX press enqueue the
    // SAME generic ACTIVATE interaction a button uses, and Cangjie resolves it
    // against the accepted tab state. No tab-specific native routing exists.
    CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE = 17
} CjguiInternalRendererComposableNodeKind;

// Config POD. Window geometry + clear color baseline. Layout matches the
// Cangjie @C struct.
typedef struct CjguiInternalRendererConfig {
    uint32_t windowWidth;
    uint32_t windowHeight;
    double clearColorRed;
    double clearColorGreen;
    double clearColorBlue;
    double clearColorAlpha;
} CjguiInternalRendererConfig;

// Clear color POD used by presentClear.
typedef struct CjguiInternalRendererClearColor {
    double red;
    double green;
    double blue;
    double alpha;
} CjguiInternalRendererClearColor;

// Frame observation POD returned by presentClear. Only POD scalars.
typedef struct CjguiInternalRendererFrameObservation {
    uint64_t frameIndex;            // 1-based frame index for this session
    uint32_t drawableWidthPixels;   // drawable pixel width
    uint32_t drawableHeightPixels;  // drawable pixel height
    double contentsScale;           // backing scale factor
    uint8_t readbackAttempted;      // 1 if readback was attempted this frame
    uint8_t readbackCompleted;      // command buffer completed (when attempted)
    uint8_t readbackColorMatched;   // sampled clear color matched (when attempted)
    // A1 票据协议：本次提交的票据编号。非 0 表示这张票据已登记在 native 的
    // 结算槽里，调用方必须经 query_present 取得终态并 acknowledge_present 确认。
    // 0 表示本次调用没有登记任何票据（同步成功即已接受/已拒绝，或未进入提交）。
    // 不能用 frameIndex 代替：frameIndex 只在接受后才推进，且不是每次提交唯一。
    uint64_t ticketId;
} CjguiInternalRendererFrameObservation;

// A0 ABI canary：布局漂移必须在编译期暴露（8+4+4+8+1+1+1+pad7+8 = 40 字节）。
// 仓颉 @C 镜像与全部调用方依赖此布局；改动本结构必须同步三处镜像并重跑 canary。
_Static_assert(sizeof(CjguiInternalRendererFrameObservation) == 40,
               "CjguiInternalRendererFrameObservation layout drifted");

// 一张提交票据的结算裁决（A1）。native 是唯一裁决点，核心只读它。
typedef enum CjguiInternalRendererPresentDecision {
    // 该会话没有这张票据（已确认过、从未登记、或身份不符）。核心本地仍持有
    // 该 ticket 时这是协议缺口，不得当成拒绝或重新开始的许可。
    CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_NONE = 0,
    // 仍未落定（native 已取得提交许可但结果未回）。候选与 accepted 都保留。
    CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_PENDING = 1,
    // 已接受：native accepted 与命中已切到该候选，帧号已推进一次。
    CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_ACCEPTED = 2,
    // 已拒绝：候选丢弃、旧 accepted 保留，画面可能与候选分离。
    CJGUI_INTERNAL_RENDERER_PRESENT_DECISION_REJECTED = 3
} CjguiInternalRendererPresentDecision;

// query_present 的回执 POD。终态一旦写入保持不变，重复查询返回相同结果。
typedef struct CjguiInternalRendererPresentReceipt {
    uint64_t ticketId;
    uint64_t projectionVersion;
    uint32_t decision;                      // CjguiInternalRendererPresentDecision
    int32_t terminalStatus;                 // 原生终态 status（Pending 时为 0）
    CjguiInternalRendererFrameObservation observation;  // Accepted 时的帧观察
    // 画面可能与刚提交的候选分离（Rejected），核心需要安排一次重新同步。
    uint8_t resyncRequired;
    // 终态已定（decision != PENDING）。ACK 之前该票据一直可查。
    uint8_t settled;
} CjguiInternalRendererPresentReceipt;

// Read-only progress observed from the live composable session. These scalar
// facts intentionally stop before a claim that a person has seen the window:
// Metal completion is recorded from an asynchronously completed command
// buffer, GPU duration is -1 when Metal did not make timing available, and
// overlay progress is known only after its AppKit drawRect ran.
// One committed backdrop submission. Mode describes encoded work; completion
// describes only that exact GPU submission, never physical window display.
typedef enum CjguiInternalRendererBackdropMode {
    CJGUI_INTERNAL_BACKDROP_UNAVAILABLE = 0,
    CJGUI_INTERNAL_BACKDROP_NONE = 1,
    CJGUI_INTERNAL_BACKDROP_BLURRED = 2,
    CJGUI_INTERNAL_BACKDROP_UNBLURRED = 3,
} CjguiInternalRendererBackdropMode;

typedef enum CjguiInternalRendererBackdropReason {
    CJGUI_INTERNAL_BACKDROP_REASON_NONE = 0,
    CJGUI_INTERNAL_BACKDROP_REASON_NOT_REQUESTED = 1,
    CJGUI_INTERNAL_BACKDROP_REASON_EMPTY_ROI = 2,
    CJGUI_INTERNAL_BACKDROP_REASON_NON_OPAQUE_CLEAR = 3,
    CJGUI_INTERNAL_BACKDROP_REASON_KERNEL_LIMIT = 4,
    CJGUI_INTERNAL_BACKDROP_REASON_RESOURCE_BUDGET = 5,
    CJGUI_INTERNAL_BACKDROP_REASON_ALLOCATION_FAILED = 6,
    CJGUI_INTERNAL_BACKDROP_REASON_PIPELINE_UNAVAILABLE = 7,
    CJGUI_INTERNAL_BACKDROP_REASON_ENCODE_FAILED = 8,
} CjguiInternalRendererBackdropReason;

typedef enum CjguiInternalRendererBackdropCompletion {
    CJGUI_INTERNAL_BACKDROP_COMPLETION_UNAVAILABLE = 0,
    CJGUI_INTERNAL_BACKDROP_COMPLETION_PENDING = 1,
    CJGUI_INTERNAL_BACKDROP_COMPLETION_SUCCEEDED = 2,
    CJGUI_INTERNAL_BACKDROP_COMPLETION_FAILED = 3,
} CjguiInternalRendererBackdropCompletion;

typedef struct CjguiInternalRendererComposableDisplayProgress {
    uint64_t submittedFrameIndex;
    uint64_t observedMetalCompletionFrameIndex;
    uint64_t observedMetalFailureFrameIndex;
    int64_t observedMetalGpuDurationMicros;
    uint64_t overlayDrawnProjectionVersion;
    uint64_t effectSubmittedSceneVersion;
    uint64_t effectSubmittedFrameIndex;
    uint32_t effectRequestedRadiusPoints;
    uint32_t effectMode;
    uint32_t effectFallbackReason;
    uint32_t effectCompletion;
    // One main-thread sample of current platform geometry. Point coordinates
    // retain subpoint precision; drawable dimensions are actual layer pixels.
    double currentPointWidth;
    double currentPointHeight;
    double currentBackingScale;
    uint32_t currentDrawableWidthPixels;
    uint32_t currentDrawableHeightPixels;
    uint64_t currentGeometryRevision;
    // These describe the latest successfully committed command, and may lag
    // current geometry after resize or a failed redraw.
    double submittedPointWidth;
    double submittedPointHeight;
    double submittedBackingScale;
    uint32_t submittedDrawableWidthPixels;
    uint32_t submittedDrawableHeightPixels;
    uint64_t submittedGeometryRevision;
    uint64_t submittedSceneVersion;
} CjguiInternalRendererComposableDisplayProgress;

// Experimental read-only developer geometry. Every range is from the last
// accepted native scene and last submitted drawable, in window points. Flags:
// 1 output, 2 actual backdrop sample, 4 sample target redrawn in this frame.
typedef struct CjguiInternalRendererDiagnosticNodeGeometry {
    uint64_t sceneVersion;
    uint64_t frameIndex;
    double outputX, outputY, outputWidth, outputHeight;
    double sampleX, sampleY, sampleWidth, sampleHeight;
    uint32_t flags;
    uint32_t reserved;
} CjguiInternalRendererDiagnosticNodeGeometry;

typedef struct CjguiInternalRendererDiagnosticTextLayout {
    uint64_t sceneVersion;
    uint64_t frameIndex;
    double contentX, contentY, contentWidth, contentHeight;
    uint32_t lineCount;
    uint32_t ellipsized;
} CjguiInternalRendererDiagnosticTextLayout;

typedef struct CjguiInternalRendererDiagnosticResources {
    uint64_t sceneVersion;
    uint64_t frameIndex;
    uint64_t liveEffectBytes;
    uint64_t cachedEffectBytes;
    uint64_t overlayDrawCount;
} CjguiInternalRendererDiagnosticResources;

// Bounded workload scalars behind the diagnostics snapshot. The counters are
// saturating uint64 totals of real work points in this session (node writes,
// COW clones, node allocations, scene text-layout preparations, image decode
// starts); reusableResourceBytes is a current sum, not a total. They are
// counted in normal builds; no text, image or per-node record crosses here.
typedef struct CjguiInternalRendererDiagnosticWorkload {
    uint64_t sceneVersion;
    uint64_t frameIndex;
    uint64_t nodeWriteCount;
    uint64_t nodeCloneCount;
    uint64_t nodeAllocationCount;
    uint64_t textLayoutPreparationCount;
    uint64_t imageDecodeStartCount;
    uint64_t reusableResourceBytes;
    uint64_t textRasterCount;
    uint64_t textRasterBytes;
    uint64_t textRasterMicros;
    uint64_t textUploadCount;
    uint64_t textUploadBytes;
    uint64_t textUploadMicros;
    uint64_t textTextureLiveBytes;
    uint64_t textCandidatePeakBytes;
} CjguiInternalRendererDiagnosticWorkload;

// Current cumulative work counters, independent of accepted-scene snapshots.
// A refresh binds its first read's generation and must use it at completion.
typedef struct CjguiInternalRendererWorkloadAttemptCounts {
    uint64_t sessionGeneration;
    uint64_t nodeWriteCount;
    uint64_t nodeCloneCount;
    uint64_t nodeAllocationCount;
    uint64_t textLayoutPreparationCount;
    uint64_t imageDecodeStartCount;
} CjguiInternalRendererWorkloadAttemptCounts;

// Fixed-size opt-in per-session timing totals. Durations are nanoseconds from
// mach_continuous_time; counts retain one window's position work only.
typedef struct CjguiInternalRendererDiagnosticTiming {
    uint64_t sceneVersion;
    uint64_t frameIndex;
    uint32_t enabled;
    uint32_t clockAvailable;
    uint64_t positionPrepareCount;
    uint64_t positionQueryCount;
    uint64_t positionLineBuildCount;
    uint64_t positionCacheHitCount;
    uint64_t positionPrepareNanoseconds;
    uint64_t positionQueryNanoseconds;
    uint64_t positionLineBuildNanoseconds;
    uint64_t encodeNanoseconds;
    uint64_t submitNanoseconds;
    uint64_t rasterNanoseconds;
    uint64_t uploadNanoseconds;
    uint64_t readCount;
    uint64_t readNanoseconds;
} CjguiInternalRendererDiagnosticTiming;

// P4 system window background projection. This is an internal POD mirror;
// AppKit host installation is not a claim that physical pixels were observed.
typedef struct CjguiInternalRendererWindowBackgroundSnapshot {
    uint64_t acceptedSceneVersion;
    uint64_t frameIndex;
    uint64_t requestRevision;
    uint64_t environmentRevision;
    uint64_t observationRevision;
    uint32_t requestedMode;       // 0=opaque, 1=system_content_area
    uint32_t backend;             // 0=unavailable, 1=appkit_behind_window
    uint32_t actualMode;          // 0=opaque, 1=system_host_installed, 2=opaque_fallback
    uint32_t fallbackReason;      // 0=not_requested,1=none,2=reduce_transparency,3=unsupported,4=material_prepare_failed,5=host_apply_failed,6=render_failed
    uint32_t completion;          // 0=pending, 1=succeeded, 2=failed
    uint32_t reduceTransparency;  // 0/1
    uint32_t windowActive;        // 0/1
    uint32_t colorScheme;         // 1=light, 2=dark
} CjguiInternalRendererWindowBackgroundSnapshot;

typedef enum CjguiInternalRendererWindowBackgroundMode {
    CJGUI_INTERNAL_WINDOW_BACKGROUND_OPAQUE = 0,
    CJGUI_INTERNAL_WINDOW_BACKGROUND_SYSTEM_CONTENT_AREA = 1,
} CjguiInternalRendererWindowBackgroundMode;

typedef enum CjguiInternalRendererWindowColorScheme {
    CJGUI_INTERNAL_WINDOW_COLOR_SCHEME_LIGHT = 1,
    CJGUI_INTERNAL_WINDOW_COLOR_SCHEME_DARK = 2,
} CjguiInternalRendererWindowColorScheme;

// Event POD returned by pumpEvent.
typedef struct CjguiInternalRendererEvent {
    uint32_t kind;   // CjguiInternalRendererEventKind
    uint32_t recordIndex;
    uint32_t selectionStart;
    uint32_t selectionEnd;
    // The rendered node identity is authoritative for composable intents.
    // recordIndex is retained only as local diagnostic/projection metadata.
    uint64_t nodeId;
    uint64_t projectionVersion;
    // A node ID alone is not a durable target: a dynamic scene may rebind
    // that slot to another resource or component type between queue and pump.
    int64_t resourceId;
    uint32_t nodeKind;
    // Ordinary single-line whole/range notifications from one native edit.
    uint32_t textNotificationPair;
    // Logical points in the same top-left coordinate system as the Cangjie
    // layout and native hit test.  They are meaningful only for pointer
    // phases; selection fields retain their existing text-only meaning.
    int64_t pointerX;
    int64_t pointerY;
    // Keyboard modifier flags of the pointer event that produced this intent
    // (AppKit NSEventModifierFlag* bits). Non-pointer intents leave it 0.
    int64_t modifierFlags;
    // TEXT_COMPOSITION (kind 52) record. Zero for every other kind, so a
    // consumer that does not know this kind still reads a valid event.
    // `compositionPhase` is CjguiInternalRendererTextCompositionPhase;
    // `compositionId` is monotonic per native session and identifies one
    // composition across its update/terminal phases; `bindingEpoch` is the
    // window's binding generation at capture time, so an event queued before a
    // rebind is refused instead of editing the new session.
    uint32_t compositionPhase;
    // `replacementStart16`/`replacementLength16` describe the platform's
    // intended replacement in UTF-16 units of the node's CURRENT proxy text
    // (-1 location = the protocol's NSNotFound, i.e. "not specified").
    // `markedStart16`/`markedLength16` are the actual marked range read after
    // the platform mutation; a terminal phase may report -1/0 (no marked text).
    // The inner selection of an update reuses selectionStart/selectionEnd.
    int64_t replacementStart16;
    int64_t replacementLength16;
    int64_t markedStart16;
    int64_t markedLength16;
    uint64_t compositionId;
    uint64_t bindingEpoch;
    // Transfer events only: a one-shot FIFO identity for the binary byte
    // getter. It prevents a later pump from supplying another event's data.
    uint64_t dataTransferEventId;
    // Pointer identity and core-issued accepted binding are independent of
    // kind-52 composition bindingEpoch. Zero is never a pointer wildcard.
    uint64_t gestureAppInstance;
    uint64_t gestureComponentInstance;
    uint64_t gestureSurfaceGeneration;
    int64_t gesturePointerId;
    uint64_t gestureEpoch;
    uint64_t acceptedBindingEpoch;
} CjguiInternalRendererEvent;

// Layout: kind + recordIndex + selection pair (4x uint32), nodeId +
// projectionVersion + resourceId (3x 64), nodeKind and text pair (2x uint32),
// pointer pair + modifiers (3x 64), then the kind-52 record as
// The existing 136-byte prefix plus six independent gesture/binding fields.
_Static_assert(sizeof(CjguiInternalRendererEvent) == 184,
               "CjguiInternalRendererEvent layout drifted");
_Static_assert(offsetof(CjguiInternalRendererEvent, textNotificationPair) == 44 &&
               offsetof(CjguiInternalRendererEvent, pointerX) == 48,
               "CjguiInternalRendererEvent text notification pair layout drifted");
_Static_assert(offsetof(CjguiInternalRendererEvent, gestureAppInstance) == 136 &&
               offsetof(CjguiInternalRendererEvent, acceptedBindingEpoch) == 176,
               "CjguiInternalRendererEvent gesture offsets drifted");

// Read immediately after pump_event. The exact point and the accepted node
// translation were captured together when this event entered the FIFO. This
// sidecar leaves the established event POD (including HarmonyOS mirrors) intact.
typedef struct CjguiInternalRendererPointerEventGeometry {
    uint32_t present;
    uint32_t kind;
    uint64_t nodeId;
    uint64_t projectionVersion;
    int64_t resourceId;
    uint32_t nodeKind;
    uint32_t reserved;
    double x;
    double y;
    double translateX;
    double translateY;
} CjguiInternalRendererPointerEventGeometry;

// Private captured producer prefix. It is separate from the stable Event POD.
typedef struct CjguiInternalActivationPrefix {
    uint64_t sessionGeneration;
    uint64_t nonce;
    uint64_t sceneVersion;
    uint64_t nodeId;
    int64_t resourceId;
    uint64_t bindingEpoch;
    uint32_t nodeKind;
    uint32_t ordinal;
    uint32_t secondKind;
    uint32_t memberCount;
    uint32_t memberKind;
} CjguiInternalActivationPrefix;

CjguiInternalRendererStatus cjgui_internal_renderer_consumed_activation_prefix(
    uint64_t session, CjguiInternalActivationPrefix *outPrefix);

// One native coordination declaration for one format on an already-staged
// composable node. Format and UTF-8 payload are copied during the setter;
// Cangjie objects, business callbacks and pasteboard objects never enter this
// ABI. A source supplies payload; a target supplies an empty payload.
typedef struct CjguiInternalRendererComposableDataTransferItem {
    uint64_t nodeId;
    uint64_t projectionVersion;
    int64_t resourceId;
    uint32_t nodeKind;
    uint32_t role; // CjguiInternalRendererDataTransferRole
    uint32_t maximumPayloadBytes;
    int64_t sourceId;
    uint64_t bindingEpoch;
    int64_t expectedOwnerVersion;
    uint32_t localPngFileAllowed;
} CjguiInternalRendererComposableDataTransferItem;

// Generic scene node. Geometry uses top-left point coordinates supplied by
// the Cangjie layout engine. The C side copies labels/values immediately and
// never stores a Cangjie pointer. This remains an internal ABI.
typedef struct CjguiInternalRendererComposableNode {
    uint64_t nodeId;
    uint64_t projectionVersion;
    int64_t resourceId;
    int64_t x;
    int64_t y;
    int64_t width;
    int64_t height;
    int64_t clipX;
    int64_t clipY;
    int64_t clipWidth;
    int64_t clipHeight;
    uint32_t nodeKind;
    uint32_t isInteractive;
    // Text fields retain their visible value but never become a native edit
    // target when this is set. Disabled controls use isInteractive = 0.
    uint32_t isReadOnly;
    // Only multi-line inputs may opt in to literal Tab insertion. All other
    // controls retain window focus navigation behavior.
    uint32_t tabInsertsText;
    // The Cangjie owner has just accepted an edit originating from the active
    // native input proxy. The next projection may retain that proxy's text
    // rather than serializing the same complete value back through the ABI.
    // This is a one-shot transport hint, never a request to ignore an
    // external replacement.
    uint32_t preservesActiveLocalText;
    uint32_t borderWidth;
    // Logical corner geometry supplied by the Cangjie layout projection.
    // `clipCornerRadius` belongs to the inherited `clip*` rectangle.
    double cornerRadius;
    double clipCornerRadius;
    // The resolved layout carries the original geometry of every clipping
    // ancestor.  `clip*` above remains the conservative bounding rectangle
    // for old internal callers and scissor setup; these fixed slots are the
    // authoritative rounded-clip chain.  A zero count means one legacy slot.
    uint32_t clipConstraintCount;
    int64_t clip0X, clip0Y, clip0Width, clip0Height;
    double clip0CornerRadius;
    int64_t clip1X, clip1Y, clip1Width, clip1Height;
    double clip1CornerRadius;
    int64_t clip2X, clip2Y, clip2Width, clip2Height;
    double clip2CornerRadius;
    int64_t clip3X, clip3Y, clip3Width, clip3Height;
    double clip3CornerRadius;
    double fontSize;
    uint32_t fontWeight;
    // 0=system (including invalid/fallback requests), 1=monospaced system.
    uint32_t fontFamily;
    uint32_t imageContentMode;
    double fillRed;
    double fillGreen;
    double fillBlue;
    double fillAlpha;
    double borderRed;
    double borderGreen;
    double borderBlue;
    double borderAlpha;
    double textRed;
    double textGreen;
    double textBlue;
    double textAlpha;
    // Cangjie computes a bounded identity for the currently active layer
    // scope. It is only a focus-navigation partition, never authorization or
    // a native menu/dialog type.
    uint64_t inputScope;
    // The accepted tabs view-state identity and its selected title. Native Tab
    // traversal uses this projection to expose exactly one stop per group;
    // Cangjie remains the sole selection/focus owner.
    uint64_t tabGroupId;
    uint32_t tabSelected;
    // Platform-neutral accepted semantics. Selected and expanded are separate
    // from focus and paint; bit 0=selected, bit 1=expandable, bit 2=expanded,
    // bit 3=disabled, bit 4=checked (owner-declared checkable state),
    // bit 5=preserve keyboard focus on pointer capture of a reading slider. A
    // semantic row may be an inert layout node containing
    // a separate actionable child, so disabled cannot be inferred from kind.
    uint32_t semanticRole;
    uint32_t semanticState;
    int64_t semanticLevel;
    int64_t semanticIncarnation;
    // ---- P1 shape effects (Cangjie @C mirror must match exactly) ----
    // These fields describe a single outer shadow and/or a single linear
    // gradient for this node. They never widen hit testing and never become a
    // native retained object: the renderer only copies scalars per frame.
    uint32_t shadowPresent;     // 1 = 绘制外阴影；0 = 无
    double shadowOffsetX;       // 逻辑点，+x 右
    double shadowOffsetY;       // 逻辑点，+y 下
    double shadowBlurRadius;    // 逻辑点，>=0，<=256；sigma = blur/2
    double shadowSpread;        // 逻辑点，>=0，<=128
    double shadowRed;
    double shadowGreen;
    double shadowBlue;
    double shadowAlpha;
    uint32_t gradientPresent;   // 1 = 线性渐变填充；0 = 纯色 fill*
    uint32_t gradientStopCount; // 2..4，按 position 升序
    double gradientStartX;      // 归一化 [0,1]，相对节点自身 box
    double gradientStartY;
    double gradientEndX;
    double gradientEndY;
    double gradientStop0Position;
    double gradientStop0Red;
    double gradientStop0Green;
    double gradientStop0Blue;
    double gradientStop0Alpha;
    double gradientStop1Position;
    double gradientStop1Red;
    double gradientStop1Green;
    double gradientStop1Blue;
    double gradientStop1Alpha;
    double gradientStop2Position;
    double gradientStop2Red;
    double gradientStop2Green;
    double gradientStop2Blue;
    double gradientStop2Alpha;
    double gradientStop3Position;
    double gradientStop3Red;
    double gradientStop3Green;
    double gradientStop3Blue;
    double gradientStop3Alpha;
    // ---- P4 isolated effect group (Cangjie @C mirror must match exactly) ----
    // The group begins at this node (including its own background/shadow) and
    // covers the relative preorder span [index, index + subtreeCount). A zero
    // present flag leaves the existing direct painter path unchanged.
    uint32_t effectGroupPresent;
    uint32_t effectGroupSubtreeCount;
    double effectGroupOpacity;
    uint32_t effectGroupBlendMode; // 0=normal, 1=multiply
    uint32_t effectMaskPresent;
    uint32_t effectMaskStopCount;
    double effectMaskStartX, effectMaskStartY, effectMaskEndX, effectMaskEndY;
    double effectMaskStop0Position, effectMaskStop0Alpha;
    double effectMaskStop1Position, effectMaskStop1Alpha;
    double effectMaskStop2Position, effectMaskStop2Alpha;
    double effectMaskStop3Position, effectMaskStop3Alpha;
    // ---- P4 in-app backdrop sample (Cangjie @C mirror must match exactly) ----
    uint32_t effectBackdropBlurRadiusPoints; // 0 disables; admitted range 1..16
    uint32_t effectBackdropBlurFallback; // 0=unblurred on resource/encode failure
    // ---- Wheel routing declaration ----
    // 1 = this node receives wheel gestures like a scroll area even though it
    // is not one (container-level wheel opt-in). The Cangjie side fills it
    // from style.wheelScrollable; hit routing matches it alongside
    // COMPOSABLE_SCROLL_AREA.
    uint32_t wheelScrollable;
    // Read-only label overflow, 0 keeps legacy wrapping. Native mirrors must match.
    uint32_t textMaxLines;
    uint32_t textOverflow; // 0=clip, 1=tail ellipsis
    uint64_t acceptedBindingEpoch;
    // ---- Typography / per-corner backfill (ABI 5, append-only) ----
    // These five groups existed only in the OHOS snapshot before ABI 5. They
    // are appended here so the shared style model can declare them on every
    // platform. Semantics and admission ranges match the OHOS fork:
    //   letterSpacing: logical points, (-1000, 1000), 0 = inherited default
    //   lineHeightPoints: logical points, (0, 1000), 0 = natural line height;
    //     Mac consumes absolute paragraph height; a backend needing a ratio
    //     converts lineHeightPoints / fontSize at its platform boundary.
    //   maxLines: 0 = unlimited; mirrors the shared textMaxLines declaration
    //   ellipsisEnabled: 1 = tail ellipsis; mirrors textOverflow = "ellipsis"
    //   cornerRadii*: present=1 replaces the uniform cornerRadius
    // macOS / Windows / Linux currently CARRY these fields WITHOUT painting
    // them; OHOS paints them. Do not insert fields above this block.
    double letterSpacing;
    double lineHeightPoints;
    uint32_t maxLines;
    uint32_t ellipsisEnabled;
    uint32_t cornerRadiiPresent;
    double cornerTopLeft;
    double cornerTopRight;
    double cornerBottomRight;
    double cornerBottomLeft;
    // Resolved sibling paint rank. The shared layout engine emits the scene
    // array in this order; every backend paints and hit-tests in array order
    // and must NOT sort again. An effectGroup subtree moves as one block, so
    // the group's interval stays contiguous. 0 is the authored order.
    int64_t zIndex;
    // Paint-only rotation around the node's own centre, in degrees. Layout,
    // ancestor clipping and hit testing keep the unrotated rectangle; only
    // this node's own paint turns, never its children. 0 = axis aligned.
    // Backends that carry but do not paint this field stay axis aligned.
    double rotateDegrees;
    // Monochrome image tint. Sampled RGB is multiplied by (r,g,b) and sampled
    // alpha by a; a == 0 keeps the source pixels untouched, which is also the
    // default. Only image nodes consult these fields; text and shapes ignore
    // them. The source asset must be a transparent monochrome glyph, otherwise
    // the tint colours the opaque background too.
    double iconTintRed;
    double iconTintGreen;
    double iconTintBlue;
    double iconTintAlpha;
    // Accepted declaration facts for AX range readback. Changes still travel
    // as NAVIGATE; native neither owns the slider value nor applies its step.
    int64_t pointerControlMinimum;
    int64_t pointerControlMaximum;
    // ---- Accepted scroll-area projection (ABI 6, append-only) ----
    // Present only when this node owns a Cangjie ScrollViewport. These are the
    // candidate facts the accepted scene was laid out with; the accessibility
    // layer reads them but never stores a second offset. AX scrolling enters
    // the same bounded wheel FIFO a physical gesture uses, and the Cangjie
    // viewport remains the sole owner of offset/extents.
    uint32_t scrollProjectionPresent;
    uint32_t scrollRangePresent; // 1 = maximum > minimum
    int64_t scrollOffset;
    int64_t scrollMinimum;
    int64_t scrollMaximum;
    int64_t scrollContentExtent;
    int64_t scrollViewportExtent;
    // Button-only text placement inside the content box (0/1=start, 2=center,
    // 3=end). Node alignX/alignY place the node itself; these place its text.
    int64_t contentAlignX;
    int64_t contentAlignY;
} CjguiInternalRendererComposableNode;
#define CJGUI_INTERNAL_COMPOSABLE_PRESERVE_POINTER_FOCUS 32u
#define CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_BACKGROUND 64u
#define CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_TARGET 128u
// A scroll focus surface explicitly belongs to the text pointer region. It
// can yield to text proven visible at the original event time.
#define CJGUI_INTERNAL_COMPOSABLE_TEXT_POINTER_VIEWPORT 256u
_Static_assert(offsetof(CjguiInternalRendererComposableNode, pointerControlMinimum) ==
               offsetof(CjguiInternalRendererComposableNode, iconTintAlpha) + 8 &&
               offsetof(CjguiInternalRendererComposableNode, scrollOffset) ==
               offsetof(CjguiInternalRendererComposableNode, pointerControlMaximum) + 16 &&
               offsetof(CjguiInternalRendererComposableNode, contentAlignY) + 8 ==
               sizeof(CjguiInternalRendererComposableNode),
               "CjguiInternalRendererComposableNode scroll/content projection tail drifted");

typedef struct CjguiInternalRendererViewport {
    uint32_t width;
    uint32_t height;
    uint64_t resizeVersion;
    // Monotonic only after an asynchronous image request reaches ready or
    // failed on the main thread. It is a refresh invalidation, not a frame
    // completion or visual-presentation claim.
    uint64_t resourceCompletionVersion;
} CjguiInternalRendererViewport;

// AppKit-shaped text metrics returned as scalars. This is an internal layout
// query only: Cangjie never receives NSFont/NSString pointers, and the native
// side does not retain the supplied text pointer after the call returns.
typedef struct CjguiInternalRendererTextMeasurement {
    uint32_t width;
    uint32_t height;
    uint32_t lineHeight;
    uint32_t baseline;
} CjguiInternalRendererTextMeasurement;

// Shared-operation window projection. This POD is a renderer input only: the
// Cangjie CjguiSharedOperationList remains the truth owner and pushes a fresh
// projection after every accepted or rejected action.
typedef struct CjguiInternalRendererSharedOperationState {
    int64_t selectedRecordId;
    uint64_t markedRecordMask;
    uint64_t version;
    uint32_t selectedRecordIndex;
    uint32_t recordCount;       // rows currently projected into the viewport
    uint32_t viewportStart;     // stable-list index of projected row zero
    uint32_t totalRecordCount;  // application record count; never truncated
} CjguiInternalRendererSharedOperationState;

// Returns the UTF-8 byte length of a prefix ending only at AppKit's composed
// character boundaries. The input is a caller-owned, scalar-safe scan window;
// native code copies it into NSString only for this call and returns no native
// object. When inputComplete is zero, a composed range touching the window's
// end is discarded because the caller may have clipped a longer source.
CjguiInternalRendererStatus
cjgui_internal_renderer_composed_prefix_utf8_length(
    const char *utf8, uint64_t inputBytes, uint64_t maxOutputBytes,
    uint64_t maxClusters, uint8_t inputComplete, uint64_t *outPrefixBytes);

// Invalid session token sentinel. Keep it distinct from the status enum's
// INVALID_SESSION=11; a macro with that enum name silently turned failed
// native calls into OK=0 after preprocessing.
#define CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN ((uint64_t)0)

// Enables the internal asynchronous dispatch path from Cangjie scheduler
// workers to an already-running AppKit process main thread. Only the native
// macOS launcher may call this while on that main thread; it is not exposed to
// Cangjie and does not weaken AppKit's main-thread ownership.
void cjgui_internal_renderer_enable_main_thread_dispatch(void);

// Paired internal scheduling ABI. Revision is observed BEFORE draining work.
// Notify is a thread-safe, coalescible hint over static scalar state: it holds
// no window, callback or managed pointer. UINT64_MAX means no idle deadline.
// Unregister the connection notifier on close; a copied late hint is harmless.
#define CJGUI_OWNER_IDLE_WAIT_VERSION 1
uint64_t cjgui_internal_renderer_owner_work_revision(void);
void cjgui_internal_renderer_owner_notify_work(void);
uint32_t cjgui_internal_renderer_owner_idle_wait_support_version(void);
int32_t cjgui_internal_renderer_owner_wait_idle_work(uint64_t observedRevision,
    uint64_t absoluteDeadlineNs, uint64_t *outIdleWaitNs);

#ifdef CJGUI_INTERNAL_TESTING
// Isolated lifecycle probe: temporarily refuse worker calls, then restore the
// original AppKit dispatch route on the same live application instance.
CjguiInternalRendererStatus cjgui_internal_renderer_test_set_main_thread_dispatch_enabled(int enabled);
#endif

// Requests normal AppKit-loop termination after framework-owned application
// cleanup. It transfers no application state and retains no Cangjie object.
void cjgui_internal_renderer_request_application_stop(void);

// Clears the coalesced standard-Quit intent after its Cangjie application
// owner has made a decision. This carries no Cangjie object or decision value;
// the owner itself owns the resulting close or rejection.
void cjgui_internal_renderer_complete_application_exit_request(void);

// Application-owned multi-window hosts retain one scalar lifecycle reference
// while they have a live process-loop owner. It lets a standard Quit with no
// key window remain an application decision, without selecting an arbitrary
// renderer session. Legacy single-window hosts retain no reference and keep
// AppKit's explicit normal no-owner behavior.
void cjgui_internal_renderer_retain_application_exit_lifecycle_owner(void);
void cjgui_internal_renderer_release_application_exit_lifecycle_owner(void);

// Private macOS pointer-coordinate lifetime snapshot. Pure atomic scalar read:
// returns a nonzero coordinate epoch and writes the matching native renderer
// session generation; returns zero (and writes zero) for a stale/closed slot
// or a counter that has exhausted its non-wrapping range. No AppKit dispatch.
uint64_t cjgui_internal_renderer_coordinate_lifetime(uint64_t session,
                                                      uint64_t *outSessionGeneration);

// Private pointer-event coordinate provenance sidebands. The main slot is
// published from the exact dequeued FIFO item and is read immediately by the
// native pump handoff before copying into its private async ticket. The owner
// slot is then published from that ticket only when READY is consumed; idle,
// pending, and invalid paths must publish (0,0). These scalars do not alter
// CjguiInternalRendererEvent or any platform POD.
int cjgui_internal_renderer_main_pumped_pointer_coordinate_lifetime(
    uint64_t session, uint64_t *outSessionGeneration, uint64_t *outCoordinateEpoch);
int cjgui_internal_renderer_owner_consumed_pointer_coordinate_lifetime(
    uint64_t session, uint64_t *outSessionGeneration, uint64_t *outCoordinateEpoch);
void cjgui_internal_renderer_publish_owner_consumed_pointer_coordinate_lifetime(
    uint64_t session, uint64_t sessionGeneration, uint64_t coordinateEpoch);

// Private legacy pointer FIFO stream coverage. This is copied from the exact
// dequeued pointer interaction into the asynchronous ticket, then published
// only when that READY event is consumed by its owner. phase is the legacy
// pointer event kind (BEGIN/UPDATE/END/CANCEL); a zero return writes unknown
// zeroes to every output. The gesture binding epoch is the overlay's existing
// non-reused epoch, not a second native-generated identity.
int cjgui_internal_renderer_main_pumped_pointer_fifo(uint64_t session,
    uint64_t *outSessionGeneration, uint64_t *outBindingEpoch,
    uint64_t *outFirstSequence, uint64_t *outLastSequence,
    uint64_t *outPreviousSequence, uint32_t *outPhase);
int cjgui_internal_renderer_owner_consumed_pointer_fifo(uint64_t session,
    uint64_t *outSessionGeneration, uint64_t *outBindingEpoch,
    uint64_t *outFirstSequence, uint64_t *outLastSequence,
    uint64_t *outPreviousSequence, uint32_t *outPhase);
void cjgui_internal_renderer_publish_owner_consumed_pointer_fifo(uint64_t session,
    uint64_t sessionGeneration, uint64_t bindingEpoch, uint64_t firstSequence,
    uint64_t lastSequence, uint64_t previousSequence, uint32_t phase);

// Private BEGIN receipt. The native hit's scene/epoch/coordinate identity is
// retained until its exact FIFO BEGIN is claimed. No current mirror is sampled.
typedef struct CjguiInternalRendererPointerBeginOrigin {
    uint64_t sessionGeneration;
    uint64_t coordinateEpoch;
    uint64_t gestureEpoch;
    uint64_t sceneVersion;
    uint64_t nodeId;
    int64_t resourceId;
    uint32_t nodeKind;
    uint32_t reserved;
    uint64_t acceptedBindingEpoch;
    uint64_t sourcePublication;
} CjguiInternalRendererPointerBeginOrigin;
// Scalar source publication: native DOWN captures this exact accepted owner
// fact identity even when a semantic acceptance reuses the same native scene.
CjguiInternalRendererStatus cjgui_internal_renderer_publish_pointer_begin_source(uint64_t session,
    uint64_t generation, uint64_t publication, uint64_t sceneVersion);
int cjgui_internal_renderer_pointer_begin_frame_retained(uint64_t session, uint64_t publication);
CjguiInternalRendererStatus cjgui_internal_renderer_consume_pointer_begin_origin(uint64_t session,
    uint64_t gestureEpoch, CjguiInternalRendererPointerBeginOrigin *outOrigin);

// Physical Up/Down key provenance captured at the native FIFO enqueue. The
// main snapshot is copied into the async pump ticket; only the owner-consumed
// snapshot may be read by Cangjie after a successful event pump. Zero means
// idle, programmatic input, stale generation, or invalid provenance.
int cjgui_internal_renderer_main_pumped_input_provenance(uint64_t session,
    uint64_t *outSessionGeneration, uint64_t *outSequence,
    uint64_t *outPreviousSequence, uint32_t *outEventKind);
int cjgui_internal_renderer_owner_consumed_input_provenance(uint64_t session,
    uint64_t *outSessionGeneration, uint64_t *outSequence,
    uint64_t *outPreviousSequence, uint32_t *outEventKind);
void cjgui_internal_renderer_publish_owner_consumed_input_provenance(uint64_t session,
    uint64_t sessionGeneration, uint64_t sequence, uint64_t previousSequence,
    uint32_t eventKind);

// Private command origin. Published declarations carry managed identity tokens;
// actual producers freeze those tokens and focus before deferred FIFO dispatch.
// This POD is a pump sideband, never a replacement Event or a new source receipt.
#define CJGUI_INTERNAL_COMMAND_SOURCE_ABI 2
#define CJGUI_INTERNAL_COMMAND_SOURCE_DOCUMENT_BINDING_CHANGED 1u
typedef struct CjguiInternalCommandSource {
    uint64_t originSerial;
    uint64_t sessionGeneration;
    uint64_t capturedScene;
    uint64_t declarationToken;
    uint64_t targetNodeId;
    int64_t targetResourceId;
    uint32_t targetNodeKind;
    uint32_t isValid;
    uint64_t focusedNodeId;
    int64_t focusedResourceId;
    uint32_t focusedNodeKind;
    uint32_t originEventKind;
    uint64_t bindingEpoch;
    int64_t ownerVersion;
    uint32_t completionPolicy;
    uint32_t retirementReason;
} CjguiInternalCommandSource;
CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_command_completion_policy(
    uint64_t session, uint32_t itemIndex, uint32_t completionPolicy);
CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_command_identity(
    uint64_t session, uint32_t itemIndex, uint64_t declarationToken,
    uint64_t targetNodeId, int64_t targetResourceId, uint32_t targetNodeKind);
// An invalid origin can include a retirement reason verified at consumption.
CjguiInternalRendererStatus cjgui_internal_renderer_owner_consumed_command_source(
    uint64_t session, CjguiInternalCommandSource *outSource);
#define CJGUI_INTERNAL_COMMAND_TEXT_CONTEXT_ABI 1
// Only an actual declared, activated press and its validated managed PressLease
// can admit the pre-DOWN text context. A receipt alone cannot create this right.
CjguiInternalRendererStatus cjgui_internal_renderer_admit_command_text_context(
    uint64_t session, uint64_t originSerial, uint64_t declarationToken, uint64_t pressSequence,
    uint64_t targetNodeId, int64_t targetResourceId, uint32_t targetNodeKind,
    uint64_t bindingEpoch, int64_t ownerVersion, uint64_t ownerHandoffId);
// Private macOS dispatch completion; refusal retires only the exact original
// ACTIVATE. It never interprets an event or grants editing authority.
CjguiInternalRendererStatus cjgui_internal_renderer_finish_command_text_context_admission(
    uint64_t session, uint64_t actionSequence, uint64_t nodeId, int64_t resourceId,
    uint32_t nodeKind, uint64_t admittedOriginSerial);
CjguiInternalRendererStatus cjgui_internal_renderer_commit_installed_selection_command_menu(
    uint64_t session, uint64_t transferId, uint64_t generation, uint64_t bindingEpoch,
    int64_t ownerVersion, int64_t ownerSelectionRevision);
// Private managed declaration equivalence for this stage and exact transfer.
// Only a successful installed-selection menu commit can consume it.
CjguiInternalRendererStatus cjgui_internal_renderer_stage_installed_history_continuity(
    uint64_t session, uint32_t itemIndex, uint64_t transferId, uint64_t previousToken,
    uint64_t stagedToken);
#define CJGUI_INTERNAL_OWNER_COMMAND_RECEIPT_ABI 1
// Exact original FIFO input plus one sealed actual owner result. No presentation ACK.
CjguiInternalRendererStatus cjgui_internal_renderer_accept_owner_command_receipt(
    uint64_t session, uint64_t identity, uint64_t generation, uint64_t sequence, uint64_t previous,
    int64_t beforeVersion, int64_t afterVersion, int64_t revision, int64_t anchor, int64_t focus, uint32_t applied);
CjguiInternalRendererStatus cjgui_internal_renderer_retire_owner_command_presentation(
    uint64_t session, uint64_t identity);
// Private macOS caret-prefix settlement. It does not change Event/Node PODs.
// 1=actual owner/native selection commit, 2=unchanged proven boundary, 3=abort.
CjguiInternalRendererStatus cjgui_internal_renderer_finish_caret_input(uint64_t session,
    uint64_t generation, uint64_t sequence, uint64_t previous, uint32_t outcome,
    uint64_t nonce, uint64_t proxyGeneration, uint64_t selectionRevision,
    int64_t ownerVersion, uint64_t contextEpoch, uint64_t windowToken);

// Exact producer cancellation fact; never reports a successful settlement.
CjguiInternalRendererStatus cjgui_internal_renderer_caret_input_terminal(uint64_t session,
    uint64_t generation, uint64_t sequence, uint64_t previous, uint8_t *outRetired);

// Private association of a real dequeued caret owner with its selection
// candidate. A pointer selection never acquires this causal input prefix.
CjguiInternalRendererStatus cjgui_internal_renderer_bind_caret_selection_transfer(
    uint64_t session, uint64_t transferId, uint64_t generation,
    uint64_t sequence, uint64_t previousSequence);

// Same-choice projection migration only. It retains the exact A association
// until COMMITTED and never acknowledges or consumes the original selector.
CjguiInternalRendererStatus cjgui_internal_renderer_bind_caret_projection_transfer(
    uint64_t session, uint64_t transferId, uint64_t generation,
    uint64_t sequence, uint64_t previousSequence);

// Private owner-to-input boundary; actual A and future owner authority remain
// separate. The public Event/Node ABI carries no new native object.
// Private purpose: same-version choice is never an owner-command receipt.
#define CJGUI_SELECTION_ONLY_HANDOFF_SUPPORTED 1
typedef enum CjguiOwnerHandoffPurpose {
    CJGUI_OWNER_HANDOFF_BODY_MUTATION = 0,
    CJGUI_OWNER_HANDOFF_SELECTION_ONLY = 1,
} CjguiOwnerHandoffPurpose;
CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_begin_with_purpose(uint64_t session,
    const char *document, int64_t documentEpoch, uint64_t window, uint64_t context,
    uint64_t binding, int64_t beforeVersion, uint64_t rangeNonce, uint64_t rangeSequence,
    CjguiOwnerHandoffPurpose purpose, uint64_t *outId);
CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_begin(uint64_t session,
    const char *document, int64_t documentEpoch, uint64_t window, uint64_t context,
    uint64_t binding, int64_t beforeVersion, uint64_t rangeNonce, uint64_t rangeSequence,
    uint64_t *outId);
CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_seal(uint64_t session,
    uint64_t id, int64_t afterVersion, int64_t selectionRevision, int64_t anchorByte,
    int64_t focusByte, int64_t editTicket);
CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_bind(uint64_t session,
    uint64_t id, uint64_t transfer);
CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_complete(uint64_t session,
    uint64_t id, uint64_t transfer, int64_t version, int64_t selectionRevision,
    int64_t anchorByte, int64_t focusByte);
CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_abort(uint64_t session, uint64_t id);
CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_state(uint64_t session, uint64_t id);
CjguiInternalRendererStatus cjgui_internal_renderer_parked_text_input_focus(uint64_t session,
    uint64_t window, uint64_t context, uint64_t node, int64_t resource, uint32_t kind);

// Returns non-zero only for a pending standard Quit that had no key CJGUI
// window and has at least one application-lifecycle owner. The Cangjie
// application layer must establish that it is the unique active owner before
// claiming delivery, then acknowledge through complete_application_exit_request.
uint8_t cjgui_internal_renderer_has_unkeyed_application_exit_request(void);

// macOS only. Takes delivery of the unkeyed intent once while keeping standard
// Quit coalesced until its Cangjie consumer acknowledges it.
uint8_t cjgui_internal_renderer_take_unkeyed_application_exit_request(void);

// create(config) -> session token.
// Returns CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN on failure; status is
// written to *outStatus (which may be NULL only when a caller is fine
// ignoring it, but the bounded probe always passes a non-NULL pointer).
uint64_t cjgui_internal_renderer_create(const CjguiInternalRendererConfig *config,
                                        CjguiInternalRendererStatus *outStatus);

// Copies an application-provided title into an already-created native window.
// The string is consumed during the call; no Cangjie pointer is retained.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_window_title(uint64_t session, const char *title);

// Narrow user-assistance bridge (experimental, macOS-only).
// choose_directory runs a directory NSOpenPanel on the main thread and copies the
// chosen absolute path (UTF-8, NUL-terminated) into out_path. *out_chosen is 1 when
// the user confirmed a directory, 0 on cancel. The session argument only gates the
// call to an alive window's session; no project or model state is touched.
CjguiInternalRendererStatus
cjgui_internal_renderer_choose_directory(uint64_t session,
                                         char *out_path,
                                         uint32_t capacity,
                                         uint8_t *out_chosen);

#if defined(__APPLE__) || defined(_WIN32)
// Read the actual active owned multiline viewport in logical points. The entry
// point requires the accepted scene and native text binding.
uint8_t cjgui_internal_renderer_owned_multiline_viewport(uint64_t session, uint64_t scene,
    uint64_t node, int64_t resource, uint64_t binding, double *offset, double *extent, double *content);
#endif

#if defined(__APPLE__)
// Mac AppKit sheet. Admission and take never wait for the main queue.
// A live request stays exclusive until taken or retired with its session.
typedef enum {
    CJGUI_FILE_CHOICE_NONE = 0,
    CJGUI_FILE_CHOICE_PENDING = 1,
    CJGUI_FILE_CHOICE_SELECTED = 2,
    CJGUI_FILE_CHOICE_CANCELLED = 3,
    CJGUI_FILE_CHOICE_BUSY = 4,
    CJGUI_FILE_CHOICE_WINDOW_NOT_READY = 5,
    CJGUI_FILE_CHOICE_PANEL_FAILED = 6,
    CJGUI_FILE_CHOICE_INVALID_SELECTION = 7,
    CJGUI_FILE_CHOICE_PATH_TOO_LONG = 8,
    CJGUI_FILE_CHOICE_INVALID_SUGGESTED_NAME = 9,
    CJGUI_FILE_CHOICE_INVALID_INITIAL_DIRECTORY = 10,
} CjguiInternalFileChoiceStatus;

#define CJGUI_FILE_CHOICE_PATH_CAPACITY 4096u
// Move the actual active owned multiline viewport in logical points. The entry
// point requires the accepted scene and native text binding.
uint8_t cjgui_internal_renderer_scroll_owned_multiline_viewport(uint64_t session, uint64_t scene,
    uint64_t node, int64_t resource, uint64_t binding, double offset);
// Observe the visible UTF-16 span in the accepted input layout. A nonnegative
// reveal location scrolls the same viewport first. Neither path selects text.
uint8_t cjgui_internal_renderer_owned_multiline_source_viewport(uint64_t session, uint64_t scene,
    uint64_t node, int64_t resource, uint64_t binding, int64_t reveal_utf16,
    double *offset, int64_t *start_utf16, int64_t *end_utf16);
// With a supplied bounded string, display a read-only slice over the same
// owned control. Otherwise observe or scroll the exact existing reading lease.
uint8_t cjgui_internal_renderer_detached_source_viewport(uint64_t session, uint64_t scene,
    uint64_t node, int64_t resource, uint64_t binding, uint64_t lease,
    const uint8_t *utf8, uint64_t byte_count, int64_t reveal_utf16,
    double *offset, int64_t *start_utf16, int64_t *end_utf16);
void cjgui_internal_renderer_clear_detached_source_viewport(uint64_t session, uint64_t lease);
// Reveal the current installed selection in the same viewport. No text, focus,
// or selection is installed by this operation.
CjguiInternalRendererStatus cjgui_internal_renderer_reveal_owned_multiline_selection(uint64_t session,
    uint64_t scene, uint64_t node, int64_t resource, uint64_t binding,
    uint64_t transfer, uint64_t proxy_generation, uint64_t selection_revision);

CjguiInternalFileChoiceStatus
cjgui_internal_renderer_begin_file_choice(uint64_t session, uint64_t *out_request);
// Shares the Open slot. Copies up to 255 UTF-8 bytes of a basename before
// returning. Zero bytes let the system provide its default name.
CjguiInternalFileChoiceStatus
cjgui_internal_renderer_begin_save_file_choice(uint64_t session, const char *suggested_name,
                                               uint32_t length, uint64_t *out_request);
CjguiInternalFileChoiceStatus
cjgui_internal_renderer_begin_save_file_choice_at(uint64_t session, const char *suggested_name,
    uint32_t length, const char *directory, uint32_t directory_length, uint64_t *out_request);
// A selected path is copied as out_length UTF-8 bytes, without a terminator.
// Terminal states consume this exact request. NONE and PENDING carry no bytes.
CjguiInternalFileChoiceStatus
cjgui_internal_renderer_take_file_choice(uint64_t session, uint64_t request,
                                         char *out_path, uint32_t capacity, uint32_t *out_length);

// The bundled launcher calls this on the main thread before starting AppKit's
// event loop, when document types were declared by the application.
void cjgui_internal_renderer_prepare_document_open_requests(void);
// Cheap, nonconsuming presence check from the application owner.
uint8_t cjgui_internal_renderer_has_document_open_requests(void);
// Process-level requests in AppKit delivery order. A positive value copies
// exactly that many UTF-8 bytes. Zero leaves an empty queue or an undersized
// caller buffer untouched. Negative values pop a refusal: -1 invalid or
// nonlocal URL, -2 queue full, -3 path exceeds CJGUI_FILE_CHOICE_PATH_CAPACITY.
int32_t cjgui_internal_renderer_take_document_open_request(uint8_t *path, uint32_t capacity);
#endif

// copy_to_pasteboard writes one UTF-8 string to the general pasteboard (cleared
// first). It is a convenience for handing the generated connection document path
// to another app; it never reads the pasteboard.
CjguiInternalRendererStatus
cjgui_internal_renderer_copy_to_pasteboard(const char *text);
CjguiInternalRendererStatus cjgui_internal_renderer_enable_owned_text_clipboard(
    uint64_t session, uint64_t generation, uint64_t transfer);
CjguiInternalRendererStatus cjgui_internal_renderer_publish_owned_text_clipboard(
    const uint8_t *token, uint32_t length, const uint8_t *plain, uint32_t plainLength);
CjguiInternalRendererStatus cjgui_internal_renderer_owns_text_clipboard_token(
    const uint8_t *token, uint32_t length);

// Opt in to explicit text edit deltas for composable text nodes. When
// enabled, each human edit is additionally delivered as
// CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED, whose
// selection fields are the replaced UTF-16 range and whose form text is the
// inserted replacement string. Disabled by default.
int32_t
cjgui_internal_renderer_set_composable_range_edit_delta(uint64_t session, int32_t enabled);

// Declare (or withdraw) the single composable text node whose platform
// composition phases belong to the window-owned text session. While the
// declaration names an ACTIVE node, its IME marked-text lifecycle is delivered
// as CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION (kind 52)
// and the corresponding ordinary text events are suppressed for that intent.
// Every other node and every non-composition edit keeps the ordinary events.
// `bindingEpoch` is echoed back on each phase so a queued event from before a
// rebind can be refused by the window; `enabled = 0` withdraws the declaration.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_owned_text_session(uint64_t session, uint64_t nodeId,
                                                          int64_t resourceId, uint32_t nodeKind,
                                                          uint64_t bindingEpoch, uint32_t enabled);

// Install or withdraw one accepted Cangjie context-menu outside-click guard.
// The guard is session-scoped and identifies the layer through its accepted
// focus scope and root target; it does not extend the scene/event POD layout.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_context_menu_guard(uint64_t session, uint64_t sceneVersion,
    uint64_t layerScope, uint64_t requestId, uint64_t layerNodeId, int64_t resourceId,
    uint32_t nodeKind, int64_t x, int64_t y, int64_t width, int64_t height, uint32_t enabled);

// Roll back the hidden text proxy after the application refused a human range
// edit. Only restores text the owner already accepted; fails (and changes
// nothing) when the target is not the active node, the accepted value no longer
// matches the committed node, or a composition is in flight. Returns the
// installed UTF-16 selection through the out parameters.
CjguiInternalRendererStatus
cjgui_internal_renderer_recover_active_text_proxy(uint64_t session, uint64_t nodeId,
                                                  int64_t resourceId, uint32_t nodeKind,
                                                  const char *acceptedValue,
                                                  uint32_t *outSelectionStart, uint32_t *outSelectionEnd);

// presentClear(session, color) -> frame observation.
// Writes the frame observation into *outObservation and the status into
// *outStatus. Performs a real Metal clear, present and commit, and (on the
// first frame of a session) a readback probe.
CjguiInternalRendererStatus
cjgui_internal_renderer_present_clear(uint64_t session,
                                      const CjguiInternalRendererClearColor *color,
                                      CjguiInternalRendererFrameObservation *outObservation);

// Installs an entirely generic Cangjie-built scene. Existing legacy overlays
// are not consulted by this path. Initial frames and image-content changes
// run a focused non-clear diagnostic; text-only refreshes do not force a
// synchronous GPU readback.
CjguiInternalRendererStatus
cjgui_internal_renderer_configure_composable_scene(uint64_t session,
                                                    uint64_t projectionVersion,
                                                    uint32_t nodeCount);
// Versioned, value-only post-layout geometry sidecar. The existing integer
// composable node POD and its HarmonyOS snapshot ABI remain unchanged.
typedef struct {
    uint64_t nodeId;
    uint32_t clipCount;
    uint32_t reserved;
    double translateX;
    double translateY;
    double clip0X, clip0Y;
    double clip1X, clip1Y;
    double clip2X, clip2Y;
    double clip3X, clip3Y;
    // Paint-only per-node scale around the node's own centre. Values are
    // finite and > 0; the shared packing normalizes anything outside (0, 16]
    // to 1.0. Descendants do not inherit it. Appended after the stable clip
    // slots so older sidecar consumers keep their offsets.
    double scaleX;
    double scaleY;
} CjguiInternalRendererComposableGeometry;

// Positive-deadline declaration transport. Admit copies all borrowed bytes;
// pending has no completed prefix. Poll consumes a completed nonce at most once.
// Scalar arguments have 32 uint64 and 32 int64 words; node strings have nine
// entries per node: the existing eight declaration strings, then semantic help.
enum {
    CJGUI_PREPARATION_OPERATION_BEGIN = 1,
    CJGUI_PREPARATION_OPERATION_DECLARE = 2,
    CJGUI_PREPARATION_OPERATION_REUSE = 3,
    CJGUI_PREPARATION_OPERATION_RESIDENT = 4,
    CJGUI_PREPARATION_OPERATION_CARET = 5,
    CJGUI_PREPARATION_OPERATION_IMAGE = 6,
    CJGUI_PREPARATION_OPERATION_COMMAND_BEGIN = 7,
    CJGUI_PREPARATION_OPERATION_COMMAND_ITEM = 8,
    // At most8 nodes; values32[0] bit n forces declaration. Other nodes try
    // reuse and resolve only an explicit cache miss within this same packet.
    CJGUI_PREPARATION_OPERATION_MIXED_NODES = 9,
    CJGUI_PREPARATION_OPERATION_DRAWABLE = 10,
    // Copies count command rows and four strings per row in order.
    // values32[30:31] identify the accepted scene and the candidate.
    CJGUI_PREPARATION_OPERATION_COMMAND_BATCH = 11,
    CJGUI_PREPARATION_COMMAND_BATCH_CAPACITY = 64,
    CJGUI_PREPARATION_OPERATION_PENDING = 1,
    CJGUI_PREPARATION_OPERATION_COMPLETED = 2,
    CJGUI_PREPARATION_OPERATION_CAPACITY = 3,
    CJGUI_PREPARATION_OPERATION_STALE = 4,
    CJGUI_PREPARATION_STOP_COMPLETE = 0,
    CJGUI_PREPARATION_STOP_CACHE_MISS = 1,
    CJGUI_PREPARATION_STOP_DEADLINE = 2,
    CJGUI_PREPARATION_STOP_FAILED = 3,
};
typedef struct CjguiInternalRendererPreparedCommandRow {
    uint64_t focusScope, declarationToken, targetNodeId;
    int64_t targetResourceId;
    uint32_t menuSection, targetNodeKind, completionPolicy;
    uint32_t enabled, checked, presentationOnly;
} CjguiInternalRendererPreparedCommandRow;
typedef struct CjguiInternalRendererPreparationOperation {
    uint32_t kind, firstIndex, count, stringCount;
    const uint64_t *values32;
    const int64_t *signedValues32;
    const CjguiInternalRendererComposableNode *nodes;
    const CjguiInternalRendererComposableGeometry *geometry;
    const char *const *strings;
    const CjguiInternalRendererPreparedCommandRow *commandRows;
} CjguiInternalRendererPreparationOperation;
typedef struct CjguiInternalRendererPreparationOperationResult {
    uint32_t state, stop;
    CjguiInternalRendererStatus status;
    uint32_t prefix;
    uint64_t nonce, requiredBytes, generation;
} CjguiInternalRendererPreparationOperationResult;
CjguiInternalRendererStatus cjgui_internal_renderer_preparation_operation_admit(
    uint64_t session, uint64_t preparationId, uint64_t deadlineNs,
    const CjguiInternalRendererPreparationOperation *operation,
    CjguiInternalRendererPreparationOperationResult *outResult);
CjguiInternalRendererStatus cjgui_internal_renderer_preparation_operation_poll(
    uint64_t session, uint64_t preparationId, uint64_t nonce, uint8_t consume,
    CjguiInternalRendererPreparationOperationResult *outResult);
uint8_t cjgui_internal_renderer_preparation_operation_waiting(uint64_t session);
void cjgui_internal_renderer_preparation_operation_retire(uint64_t session, uint64_t preparationId);

// Private budgeted preparation. Handles own unpublished nodes and are never
// present tickets or public object identities. Borrowed pointers are copied
// before return; no live proxy or staged scene is changed until promote.
CjguiInternalRendererStatus cjgui_internal_renderer_begin_composable_preparation(uint64_t session, uint64_t preparationId,
    uint64_t baseSceneVersion, uint64_t projectionVersion, uint32_t nodeCount);
CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_node(uint64_t session, uint64_t preparationId,
    uint32_t index, const CjguiInternalRendererComposableNode *node, const CjguiInternalRendererComposableGeometry *geometry,
    const char *label, const char *value, const char *semanticId, const char *bindingKey, const char *rowKey,
    const char *parentRowKey, const char *semanticLabel, const char *encodedRuns);
// Ordinary image declaration belonging to the exact unpublished preparation.
CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_image_node_resource(
    uint64_t session,uint64_t preparationId,uint32_t index,const char *path,const char *identity,uint64_t version);
// Synchronous bounded upload, with the same per-node validator and ownership.
// strings contains count*8 borrowed UTF-8 pointers in the scalar call's order.
// outCopied is the actual successful prefix, including on validation failure.
#define CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY 8u
CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_node_batch(uint64_t session,
    uint64_t preparationId, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes, const CjguiInternalRendererComposableGeometry *geometry,
    const char *const *strings, uint64_t deadlineNs, uint32_t *outCopied);
// Reuses declarations already cloned from the accepted scene while writing
// this candidate's current geometry. Cangjie proves all eight UTF-8 string
// values equal before calling; native independently checks the complete POD
// (except candidate projectionVersion) and the preparation's live source
// basis. outReused is the valid successful prefix; zero is a safe cache miss.
CjguiInternalRendererStatus cjgui_internal_renderer_reuse_composable_node_batch(uint64_t session,
    uint64_t preparationId, uint32_t firstIndex, uint32_t count,
    const CjguiInternalRendererComposableNode *nodes, const CjguiInternalRendererComposableGeometry *geometry,
    uint64_t deadlineNs, uint32_t *outReused);
CjguiInternalRendererStatus cjgui_internal_renderer_advance_composable_preparation(uint64_t session, uint64_t preparationId,
    uint64_t deadlineNs, uint32_t *outReady);
// Private macOS resource preparation, after selection preparation and before
// Present: OK/0 retains the SAME staged candidate; OK/1 owns its exact drawable
// lease. No native object, acceptance receipt or Present ticket crosses FFI.
CjguiInternalRendererStatus cjgui_internal_renderer_reserve_composable_drawable(uint64_t session,
    uint64_t preparationId, uint64_t projectionVersion, uint32_t *outReady);
CjguiInternalRendererStatus cjgui_internal_renderer_promote_composable_preparation(uint64_t session, uint64_t preparationId);
CjguiInternalRendererStatus cjgui_internal_renderer_cancel_composable_preparation(uint64_t session, uint64_t preparationId);

// Exact "this retained candidate already owns the Ready drawable" read.
// It never requests, consumes or retires a lease; the owner uses it to drive
// its normal refresh in the turn a resource completion woke, without first
// servicing unrelated input or external work.
uint32_t cjgui_internal_renderer_retained_candidate_drawable_ready(uint64_t session,
    uint64_t preparationId, uint64_t projectionVersion);
// The newest consumed candidate/interaction drawable request and its terminal
// presentation fact. Terminal is 0 while awaiting presentation, 1 when Metal
// presented it, 2 on GPU failure or a callback without usable presented time.
// Request is 0 when no candidate/interaction lease owns the newest frame.
uint32_t cjgui_internal_renderer_first_frame_presentation(uint64_t session,
    uint64_t *outDrawableRequest, uint32_t *outTerminal);


CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_scene_geometry(
    uint64_t session, uint64_t projectionVersion, uint32_t nodeIndex,
    const CjguiInternalRendererComposableGeometry *geometry);
// Release a rejected/uncommitted candidate's staged image holds. The accepted
// scene, GPU submissions and another window's domain references stay intact.
CjguiInternalRendererStatus cjgui_internal_renderer_discard_composable_scene_candidate(uint64_t session);

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_scene_node(
    uint64_t session, uint32_t nodeIndex,
    const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion);
CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_scene_node_bytes(
    uint64_t session, uint32_t nodeIndex, const CjguiInternalRendererComposableNode *node,
    const char *label, const char *value, const char *imageResourcePath,
    const char *imageResourceId, uint64_t imageResourceVersion,
    const uint8_t *bytes, uint32_t length);
CjguiInternalRendererStatus cjgui_internal_renderer_prepare_composable_png_transfer(
    uint64_t session, const char *resourceIdentity, const uint8_t *bytes, uint32_t length,
    uint32_t *outWidth, uint32_t *outHeight, uint64_t *outDecodeMicros);
CjguiInternalRendererStatus cjgui_internal_renderer_finish_composable_png_transfer(
    uint64_t session, const char *resourceIdentity, uint8_t accepted);

// Records the accepted public semantic identity of one staged composable node.
// Kept separate from the node setter so existing native callers and probes keep
// their signature; the runtime calls it right after a successful node set.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_node_semantic_identity(uint64_t session,
                                                              uint32_t nodeIndex,
                                                              const char *semanticId);

// Value-only sidecar staged with the same scene node. The binding key changes
// when a local address targets a different owner/field/action; the row keys
// describe logical outline ancestry without materializing hidden rows.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_node_semantic_metadata(uint64_t session,
    uint32_t nodeIndex, const char *bindingKey, const char *rowKey, const char *parentRowKey,
    const char *semanticLabel);

// Auxiliary explanation for a staged node, or a filled node in preparationId.
// Copied UTF-8; publication, rejection and retirement follow that same scene.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_node_semantic_help(uint64_t session,
    uint64_t preparationId, uint32_t nodeIndex, const char *help);

// Replaces the complete native coordination declaration set (including an
// empty set) for this staged composable scene. Promotion is atomic with the
// scene presented by `present_composable_scene`.
CjguiInternalRendererStatus
cjgui_internal_renderer_configure_composable_data_transfer(uint64_t session,
                                                            uint64_t projectionVersion,
                                                            uint32_t itemCount);
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_data_transfer_item(
    uint64_t session, uint32_t itemIndex,
    const CjguiInternalRendererComposableDataTransferItem *item,
    const char *format, const char *payload,
    const char *sourceKind, const char *sourceIdentity);
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_data_transfer_item_bytes(
    uint64_t session, uint32_t itemIndex, const uint8_t *bytes, uint32_t length);

CjguiInternalRendererStatus
cjgui_internal_renderer_present_composable_scene(
    uint64_t session, CjguiInternalRendererFrameObservation *outObservation);

// macOS-only, candidate-owned ordinary modal return. The 16 scalar words are
// request, scene, base scene, binding, node, resource, kind, start16, end16,
// owned-session flag, owner version, context, mirror revision, selection
// revision, semantic incarnation, preparation. Body is copied during staging.
// Receipt echoes these words, then install status, actual-host-installed,
// renderer generation. An accepted frame with a failed OS install stays an
// accepted frame; callers consume the distinct installation result once.
CjguiInternalRendererStatus cjgui_internal_renderer_stage_modal_return(
    uint64_t session, const uint64_t *request, const char *body);
CjguiInternalRendererStatus cjgui_internal_renderer_modal_return_receipt(
    uint64_t session, uint64_t scene, uint64_t request, uint64_t *receipt);
// Private original-Escape dependency. Identity comes only from the dequeued
// native interaction; decisions do not execute a command or write a value.
CjguiInternalRendererStatus cjgui_internal_renderer_modal_exit_interaction(uint64_t session,uint64_t *identity);
CjguiInternalRendererStatus cjgui_internal_renderer_settle_modal_exit(uint64_t session,uint64_t identity,
    uint32_t decision,uint64_t request,const char *reason);

CjguiInternalRendererStatus
cjgui_internal_renderer_stage_window_background(uint64_t session,
                                                uint64_t projectionVersion,
                                                uint32_t mode,
                                                uint32_t colorScheme);
CjguiInternalRendererStatus
cjgui_internal_renderer_window_background_snapshot(
    uint64_t session, CjguiInternalRendererWindowBackgroundSnapshot *outSnapshot);

// A1 票据协议：把“提交新候选”和“查询原提交”拆成两个入口。
// `present_composable_scene` 仍然负责投递新候选（并在投递时登记票据），但它
// 不再承担“顺便结算上一张票据并可能提交新候选”的双重职责：只要该会话还有
// 未确认票据，它直接返回 PENDING 且不做任何结算、不投递新候选。
//
// query_present：只读终态。不得 configure、build、创建新 job 或再次 Flush。
// 终态一旦写入保持不变，重复查询返回相同结果。
CjguiInternalRendererStatus
cjgui_internal_renderer_query_present(
    uint64_t session, uint64_t ticketId, CjguiInternalRendererPresentReceipt *outReceipt);

// acknowledge_present：幂等。只回收回执并开放下一次提交，不再推进帧号，
// 不改变已接受的场景。ACK 之后同一 ticketId 的查询返回 decision=NONE。
CjguiInternalRendererStatus
cjgui_internal_renderer_acknowledge_present(uint64_t session, uint64_t ticketId);

#ifdef CJGUI_INTERNAL_TESTING
// Deterministic pending presentation for native regression tests.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_hold_next_composable_present(uint64_t session);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_resolve_pending_composable_present(uint64_t session);
#endif

// 票据取证计数（测试/验证用，只读）。available=0 表示该平台没有实现计数，
// 此时其余字段都不得被当作事实使用。
typedef struct CjguiInternalRendererPresentTicketStats {
    int64_t nextTicketId;                // session 下一个将分配的 ticketId
    int64_t unackedTicketId;             // 当前未 ACK 的 ticketId（0 = 无）
    int64_t acceptedCount;               // 已接受结算次数（唯一的 commit 次数）
    int64_t rejectedCount;               // 已拒绝结算次数（唯一的 rollback 次数）
    int64_t queryCount;                  // query_present 调用次数
    int64_t ackCount;                    // acknowledge_present 调用次数
    int64_t duplicateSettlementCount;    // 重复结算尝试（本应恒为 0；>0 即缺陷证据）
    int64_t destroyRefusedCount;         // 被 destroy 拒绝的次数（未结算）
    uint8_t available;                   // 1 = 本平台实现了计数
} CjguiInternalRendererPresentTicketStats;

CjguiInternalRendererStatus
cjgui_internal_renderer_present_ticket_stats(uint64_t session,
                                             CjguiInternalRendererPresentTicketStats *out);

// Stage one bounded, scalar command-menu projection alongside a composable
// scene candidate. Strings are copied during each setter; no Cangjie pointer
// or AppKit object crosses this internal ABI. The scene commit promotes it
// atomically with the input scene, while the explicit commit supports a
// command-state-only refresh against an already accepted scene version.
CjguiInternalRendererStatus
cjgui_internal_renderer_configure_composable_command_menu(
    uint64_t session, uint64_t projectionVersion, uint32_t itemCount);

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_command_menu_item(
    uint64_t session, uint32_t itemIndex, const char *commandId,
    const char *title, const char *menuGroup, const char *shortcut,
    uint32_t menuSection, uint64_t focusScope, uint8_t enabled, uint8_t checked,
    uint8_t presentationOnly);

CjguiInternalRendererStatus
cjgui_internal_renderer_commit_composable_command_menu(uint64_t session);

// Starts or observes a bounded asynchronous image preparation owned by this
// renderer session. `outState` is one of 0=unrequested, 1=loading, 2=ready,
// 3=failed. Paths are copied during the call; native objects never cross this
// internal ABI. outState is unrequested(0), loading(1), ready(2), failed(3),
// or bounded-admission busy(4). Completion causes the viewport
// resourceCompletionVersion to advance, so normal Cangjie scheduling decides
// when to submit the next scene.
CjguiInternalRendererStatus
cjgui_internal_renderer_prepare_composable_image_resource(
    uint64_t session, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState);

CjguiInternalRendererStatus
cjgui_internal_renderer_composable_image_resource_state(
    uint64_t session, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState);

CjguiInternalRendererStatus
cjgui_internal_renderer_composable_viewport(uint64_t session,
                                             CjguiInternalRendererViewport *outViewport);

// Pure observation: this does not redraw, re-stage, or create an input event.
CjguiInternalRendererStatus
cjgui_internal_renderer_composable_display_progress(
    uint64_t session, CjguiInternalRendererComposableDisplayProgress *outProgress);

// Bounded, non-mutating reads; neither entry requests a scene refresh or GPU
// wait. The overlay is an AppKit view above the business drawing layers.
CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_node_geometry(
    uint64_t session, uint32_t nodeIndex, CjguiInternalRendererDiagnosticNodeGeometry *outGeometry);
// The exact limited-label painter's node-local point geometry. No TextKit
// access or additional graph retention at query time.
CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_text_layout(uint64_t session, uint64_t sceneVersion,
    uint32_t nodeIndex, uint64_t nodeId, CjguiInternalRendererDiagnosticTextLayout *outLayout);
CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_resources(
    uint64_t session, CjguiInternalRendererDiagnosticResources *outResources);
// Private macOS workload observation: availability, unique in-flight effect
// bytes, and committed offscreen group passes, for this session only.
CjguiInternalRendererStatus cjgui_internal_renderer_set_effect_observation(uint64_t session, uint32_t enabled);
CjguiInternalRendererStatus cjgui_internal_renderer_effect_observation(
    uint64_t session, uint64_t scene, uint64_t frame, uint64_t *values, uint32_t capacity);
// Private diagnostic ABI, schema 1, fourteen UInt64 slots. Main-thread read
// only: schema, live sessions, cache entries/bytes/byte budget, in-flight,
// pending, committed image-node refs, valid subscribers, resource records,
// cumulative decode starts, raw subscribers, live allocation count/bytes.
// Weak allocation-ledger enumeration holds objects only for this call. This
// neither prunes stale subscribers nor refreshes/waits for a frame. A caller
// with capacity 16 also receives observed in-flight effect target count and
// unique bytes, including targets from closed sessions, in slots 14 and 15.
CjguiInternalRendererStatus
cjgui_internal_renderer_application_image_lifecycle_snapshot(uint64_t *values, uint32_t capacity);
CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_workload(
    uint64_t session, CjguiInternalRendererDiagnosticWorkload *outWorkload);

CjguiInternalRendererStatus
cjgui_internal_renderer_workload_attempt_counts(uint64_t session,
    uint64_t expectedGeneration, CjguiInternalRendererWorkloadAttemptCounts *outCounts);
CjguiInternalRendererStatus
cjgui_internal_renderer_set_diagnostic_timing(uint64_t session, uint32_t enabled);
CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_timing(
    uint64_t session, CjguiInternalRendererDiagnosticTiming *outTiming);
CjguiInternalRendererStatus
cjgui_internal_renderer_set_diagnostic_overlay(
    uint64_t session, uint32_t flags, uint64_t selectedNodeId, uint8_t hasSelection);

// The accepted rect (x, y, width, height) of one scene node.
CjguiInternalRendererStatus
cjgui_internal_renderer_node_rect(uint64_t session, uint64_t nodeId,
                                  int64_t *outX, int64_t *outY, int64_t *outWidth, int64_t *outHeight);

// Key/main/app-active state of the window, and an explicit activation entry point.
CjguiInternalRendererStatus
cjgui_internal_renderer_window_activation_state(uint64_t session, int32_t *outKey,
                                                int32_t *outMain, int32_t *outAppActive);
CjguiInternalRendererStatus
cjgui_internal_renderer_activate_window(uint64_t session);

// The window's on-screen frame in top-left origin coordinates, for a caller that
// must place a synthetic pointer or an overlay without guessing the position.
CjguiInternalRendererStatus
cjgui_internal_renderer_window_frame(uint64_t session, int64_t *outX, int64_t *outY,
                                     int64_t *outWidth, int64_t *outHeight);

// Read-only hit test for a composable text node: point in scene coordinates in,
// UTF-8 display byte offset plus caret affinity out.
CjguiInternalRendererStatus
cjgui_internal_renderer_hit_test_composable_text(uint64_t session, uint64_t nodeId,
                                                 double x, double y,
                                                 uint64_t expectedSceneVersion,
                                                 uint32_t *outByteOffset, uint32_t *outAffinity);

// ---- 版本化停靠点查询（Astra 正式裁决；旧 byte+affinity 查询为兼容投影） ----
// 把 (displayByte, branchIn[0=Upstream,1=Downstream,2=AUTO→primary 优先]) 解析为
// accepted 排版内的停靠点；输出停靠点字节/分支/所在行首字符与行长/显示 x。
// 软折行边界的 Upstream 分支按上一折出行解析；请求分支不可得具名拒绝。
CjguiInternalRendererStatus
cjgui_internal_renderer_text_position_v1(uint64_t session, uint64_t nodeId,
    uint64_t expectedSceneVersion, uint32_t op, int64_t displayByte, uint32_t renderSide,
    uint64_t layoutLease, uint64_t stopId, uint32_t direction,
    double x, double y, uint64_t *meta, double *rect);
// v1 operations: 0 resolve, 1 hit, 2 horizontal, 3 vertical; direction=0 left/up.
// meta[8]: lease, stop, byte, renderSide, platformBranch, lineGlyphStart,
// UTF-16 boundary, provedBoundary. rect[4]: scene x,y,width,height.
// These integers are identities, never native pointers. Layout ownership stays
// with the accepted node; a relayout invalidates its lease and stop table.
CjguiInternalRendererStatus
cjgui_internal_renderer_text_position_stats_v1(uint64_t session, uint64_t *counts);
// counts[4]: process-local prepares, queries, line builds, cache hits. Normal
// builds expose counts; durations are explicitly unavailable.
CjguiInternalRendererStatus
cjgui_internal_renderer_text_stop_resolve(uint64_t session, uint64_t nodeId,
                                           int64_t displayByte, uint32_t branchIn,
                                           uint64_t expectedSceneVersion,
                                           uint32_t *outByte, uint32_t *outBranch,
                                           uint32_t *outLineFirstChar,
                                           uint32_t *outLineLength, double *outX);

// 停靠点视觉邻位：从当前停靠点出发，同行按 primary+alternate 合并显示序取相邻
// 条目（alternate 独有条目是一次合法停靠），行端按硬/软换行规则跨行；已证实
// 排版边缘透传 (原字节, 原分支)。
CjguiInternalRendererStatus
cjgui_internal_renderer_text_stop_neighbor(uint64_t session, uint64_t nodeId,
                                            int64_t displayByte, uint32_t branchIn,
                                            uint32_t left, uint64_t expectedSceneVersion,
                                            uint32_t *outByte, uint32_t *outBranch);

// Version 1 understands the paired sender's exact fifteenth-field tag=1:
// background-only selection decoration. An older sidecar must not consume it.
uint32_t cjgui_internal_renderer_selection_background_version(void);

// Install the style runs of one scene node. Legacy nine-field and ordinary
// fourteen-field runs retain their interpretation and UTF-8 display offsets.
// Malformed extended syntax is rejected here; exact ranges are admitted with the final
// candidate value during private preparation / staged resource admission.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_text_runs(uint64_t session, uint64_t nodeId, const char *encoded);
// Private synchronous snapshot transport. 1..1024 declarations per call;
// all borrowed pointers expire on return. Uses the scalar main-thread writer,
// including explicit empty clears, accepted/candidate COW and glyph invalidation.
CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_text_runs_batch(uint64_t session,
    uint64_t projectionVersion, uint32_t count, const uint64_t *nodeIds, const char *const *encoded);


CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_text(uint64_t session,
                                                const char *text,
                                                double fontSize,
                                                uint32_t fontWeight,
                                                uint32_t fontFamily,
                                                uint32_t maximumWidth,
                                                CjguiInternalRendererTextMeasurement *outMeasurement);

// Mac typography extension. Existing entry points retain zero/natural defaults.
CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_text_typography(uint64_t session, const char *text,
    double fontSize, uint32_t fontWeight, uint32_t fontFamily, uint32_t maximumWidth,
    double letterSpacing, double lineHeightPoints, CjguiInternalRendererTextMeasurement *outMeasurement);
#define CJGUI_STYLED_TEXT_MEASUREMENT_VERSION 1
CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_styled_text(uint64_t session, const char *text,
    double fontSize, uint32_t fontWeight, uint32_t fontFamily, uint32_t maximumWidth,
    double letterSpacing, double lineHeightPoints, uint32_t maximumLines, uint32_t overflow,
    const char *runs, CjguiInternalRendererTextMeasurement *outMeasurement);
int32_t cjgui_async_composable_styled_text_begin(const char *text, uint64_t byteLength,
    double fontSize, uint32_t fontWeight, uint32_t fontFamily, uint32_t maximumWidth,
    double letterSpacing, double lineHeightPoints, uint32_t maximumLines, uint32_t overflow,
    const char *runs, uint64_t *outHandle);
CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_multiline_natural_height_typography(uint64_t session, const char *text,
    double fontSize, uint32_t fontWeight, uint32_t fontFamily, uint32_t contentWidth,
    double letterSpacing, double lineHeightPoints, uint32_t *outHeight);

// Preview: exact multiline input content height at its resolved content width.
// Uses the same TextKit line-breaking rules as the multiline scene/input path.
CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_multiline_natural_height(
    uint64_t session, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, uint32_t *outHeight);

// Probe-only queue injection. It is compiled only when
// CJGUI_INTERNAL_TESTING is defined; normal consumers have no test ABI.
#ifdef CJGUI_INTERNAL_TESTING
// One actual Metal submission, sampled on the same mach continuous clock as
// the two-window producer. Callback times are host observations, not GPU clock
// timestamps or proof that the drawable reached a physical display.
typedef struct CjguiInternalRendererSubmissionTimeline {
    uint64_t sessionGeneration;
    uint64_t sceneVersion;
    uint64_t frameIndex;
    uint64_t stageBeginMicros;
    uint64_t encodeEndMicros;
    uint64_t presentCallMicros;
    uint64_t commitCallBeginMicros;
    // Retained name for probe compatibility: sampled after commit returns.
    uint64_t commitCallMicros;
    uint64_t scheduledMicros;
    uint64_t completedMicros;
    int32_t completionStatus;
} CjguiInternalRendererSubmissionTimeline;
CjguiInternalRendererStatus cjgui_internal_renderer_test_submission_timeline(
    uint64_t session, uint64_t frameIndex, CjguiInternalRendererSubmissionTimeline *outTimeline);
CjguiInternalRendererStatus cjgui_internal_renderer_test_composable_file_transfer(
    uint64_t session, uint64_t targetNodeId, const char *path, uint8_t asDrop);
CjguiInternalRendererStatus cjgui_internal_renderer_test_hold_next_file_read(uint64_t session);
CjguiInternalRendererStatus cjgui_internal_renderer_test_hold_next_file_after_first_read(uint64_t session);
CjguiInternalRendererStatus cjgui_internal_renderer_test_file_read_resources(
    uint32_t *outOpenDescriptors, uint32_t *outAcquiredScopes);
CjguiInternalRendererStatus cjgui_internal_renderer_test_wait_file_read_entered(uint64_t session);
CjguiInternalRendererStatus cjgui_internal_renderer_test_release_file_read(uint64_t session);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_enqueue_composable_event(uint64_t session,
                                                       uint32_t nodeIndex,
                                                       uint32_t eventKind,
                                                       const char *text);

// Arms an independent TESTING producer on source A. The producer posts an
// ordinary event for B after A enters focused multiline preparation. Its
// timestamps include the interval blocked on A before main-thread FIFO
// admission, so a probe cannot move latency start to the next host turn.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_arm_midwork_composable_event(uint64_t sourceSession,
                                                           uint64_t targetSession,
                                                           uint32_t targetNodeIndex,
                                                           uint32_t eventKind,
                                                           const char *text,
                                                           uint32_t delayMicros);
// Test-only producer for non-text A work. It releases a previously armed
// identity-carrying B event on a background queue without holding A's stage.
CjguiInternalRendererStatus cjgui_internal_renderer_test_release_midwork_composable_event(
    uint64_t sourceSession);
// A bounded TESTING-only pause between presentDrawable and commit. The armed
// independent producer posts B during this exact CPU submit interval; the
// main-thread FIFO receives it after A returns. Never used for natural costs.
CjguiInternalRendererStatus cjgui_internal_renderer_test_arm_submit_gate(
    uint64_t sourceSession, uint32_t holdMicros);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_midwork_composable_event_timing(uint64_t sourceSession,
                                                              uint64_t *outAStartMicros,
                                                              uint64_t *outAEndMicros,
                                                              uint64_t *outProducerReadyMicros,
                                                              uint64_t *outProducerPostMicros,
                                                              uint64_t *outNativeEnqueueMicros,
                                                              int32_t *outEnqueueStatus);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_monotonic_micros(uint64_t *outMicros);

// Locates the actual NSMenuItem installed from an accepted command menu
// projection and performs its AppKit action. It is a test-only native seam,
// never a public Cangjie menu handle or direct FIFO injector.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_prepare_composable_command_menu(uint64_t session,
                                                              uint32_t *outReadinessFlags);

// Observes the normal application's current key window without selecting a
// session, changing activation, or mutating focus. Bits report main-thread,
// regular policy, running, active, visible, can-become-key, is-key and
// key-window-has-a-live-CJGUI-session respectively.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_observe_current_composable_command_menu(uint32_t *outReadinessFlags);

// Test-only focus-preparation request by the ordinary window title. It is
// separate from item selection and has no production analogue. The caller
// must subsequently let the normal application scheduler run and use the
// observation function above to prove that this window actually became key.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_prepare_composable_command_menu_window(const char *title,
                                                                     uint32_t *outReadinessFlags);

// Selects an already-installed menu item only when its session is the
// application's current key window. Frontmost/key preparation is deliberately
// a separate test step so this helper cannot conceal cross-window routing
// mistakes by changing focus for its session argument.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_composable_menu_item(uint64_t session,
                                                          const char *commandId);

// Selects the installed item for the current key window only. This keeps a
// normal consumer probe independent of the package-private session token.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_current_composable_menu_item(const char *commandId);

// Sends one command-key shortcut through NSApplication while the current
// key-window menu projection is live. This is test-only; it does not call the
// Cangjie command API or enqueue a FIFO record directly.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_dispatch_current_composable_command_shortcut(uint16_t keyCode,
                                                                            uint64_t modifiers,
                                                                            const char *characters);

// Sends one ordinary key event (for example an arrow or Home/End, with or
// without modifiers) through NSApplication into the production keyDown path of
// the key window. Test-only: the NSEvent is built here, while the routing,
// queue and FFI below it stay production code. It returns OK only when the
// event produced exactly one queued interaction, so a swallowed event is
// distinguishable from a delivered one.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_dispatch_current_composable_key(uint16_t keyCode, uint64_t modifiers,
                                                             const char *characters);

// Captures an actual NSMenuItem while one window is key, then later invokes
// that retained item's AppKit action without changing the current key window.
// It verifies stale native callbacks still resolve their target at execution.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_capture_current_composable_menu_item(const char *commandId);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_captured_composable_menu_item(void);

// Reads only normal AppKit projection facts for the command-menu integration
// probe: the process-local rebuild count and presence of the standard app/text
// responder entries. It cannot select a command or change window focus.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_observe_composable_command_menu_projection(uint64_t *outRebuildCount,
                                                                          uint32_t *outStandardMenuFlags);

// Observes one item in the current AppKit menu without selecting it. Bits are
// enabled, checked and has-key-equivalent; this is test-only state evidence
// for an accepted external owner update.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_observe_current_composable_menu_item(const char *commandId,
                                                                    uint32_t *outStateFlags);

// Executes the installed standard Quit NSMenuItem through AppKit.  This is
// intentionally test-only: the normal application bridge must still decide
// process exit from its Cangjie-owned lifecycle turn.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_standard_quit_menu_item(void);

// Makes the process application hidden or visible through the ordinary AppKit
// path and reports whether a CJGUI key window remains.  It exists only to
// exercise an application-owned standard-Quit decision when no window is key;
// it never chooses a renderer session as an application owner.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_application_hidden(uint8_t hidden,
                                                     uint32_t *outNoKeyWindow);

// Reads whether the standard Edit responder items currently retain their
// Cmd-Z / Cmd-Shift-Z key equivalents (bits 0 and 1).  It does not select an
// item or mutate focus, and lets the normal-app probe distinguish owner
// command priority from a responder-chain fallback.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_observe_standard_edit_shortcuts(uint32_t *outShortcutFlags);

// Programmatic native event seam for the pointer-capture probe. It exercises
// the production overlay hit-test/capture route and does not enter the
// normal-consumer ABI.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_send_composable_pointer(uint64_t session,
                                                      uint32_t phase,
                                                      float pointX,
                                                      float pointY);

// Test-only one-shot press through the same overlay hit-test and ordinary
// activation route used by mouseDown. It is intentionally separate from the
// capture-only seam above so non-capturing interactive geometry can prove its
// exact hit shape without becoming a second pointer-control contract.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_activate_composable_point(uint64_t session,
                                                        float pointX,
                                                        float pointY);

// Drives one press lifecycle through the same production overlay branches as
// mouseDown/mouseDragged/mouseUp. Phase 1 is down, 2 is drag/move, 3 is up,
// and 4 is cancellation. It remains test-only so no platform event object is
// exposed through the Cangjie consumer ABI.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_send_composable_mouse(uint64_t session,
                                                    uint32_t phase,
                                                    float pointX,
                                                    float pointY);

// Arms a test-only one-shot real captured mouseDragged update at the next
// Pending selection-transfer B install for this session. Returns the normal
// renderer status; no production ABI or runtime branch is added.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_arm_pending_selection_pointer_update(
    uint64_t session, float pointX, float pointY);
// Returns 1 only after the armed event traversed the overlay's mouseDragged
// route while the selection-transfer decision was Pending.
int32_t
cjgui_internal_renderer_test_pending_selection_pointer_update_consumed(uint64_t session);
// Arms a one-shot TESTING-only TEXT_SERVICE_UNSUPPORTED result at the source
// selection geometry boundary; used to prove submission does not retain
// ordinary unsupported failures.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_arm_selection_geometry_rejection(uint64_t session);
int32_t
cjgui_internal_renderer_test_selection_geometry_rejection_consumed(uint64_t session);

// Invokes the same press/pointer cancellation path as a native key-window
// resignation. It is test-only: normal consumers never receive a platform
// object or an imperative focus-loss API.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_cancel_composable_platform_interaction(uint64_t session);

// Test-only scalar observability for the normal-window text-measurement
// cache. It is absent from the production sidecar ABI.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_measurement_count(uint64_t session,
                                                           uint32_t *outMeasurementCount);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_measurement_failures(uint64_t session,
                                                                  uint32_t failureCount);

// Probe-only candidate transaction seams.  They are omitted from normal
// sidecar builds, and only reject the next staged node write or presentation.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_scene_node_failures(uint64_t session,
                                                                 uint32_t failureCount);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_present_failures(uint64_t session,
                                                              uint32_t failureCount);


CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_window_background_environment(uint64_t session,
                                                                uint8_t reduceTransparency);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_window_background_failures(uint64_t session,
                                                             uint32_t prepareFailures,
                                                             uint32_t hostApplyFailures);

// Rejects the next derived text-texture admission before allocation.  This is
// a test-only substitute for an allocator/device failure and must leave the
// previous committed scene/input projection intact.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_text_preparation_failures(uint64_t session,
                                                                       uint32_t failureCount);

// Reads only the test seam's remaining injected failures.  It lets a probe
// distinguish a real rejected active-text admission plus retry from a path
// that silently skipped the failure boundary.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_preparation_failures_remaining(uint64_t session,
                                                                             uint32_t *outFailureCount);

// Holds only loader launch for the normal-window probe. It neither changes
// image state nor installs a fake completion, and is absent from normal ABI.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_image_launch_gate(uint64_t session,
                                                               uint8_t held);

// Narrow timing/accounting split for the resource probe. `asyncTotalMicros`
// is the complete MetalKit URL-loader interval; Apple's API does not expose
// separate file/decode/texture-upload subintervals, so callers must not
// relabel it as any one of those costs.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_image_pipeline_stats(
    uint64_t session, uint64_t *outPathResolveMicros, uint64_t *outCacheHitCount,
    uint64_t *outAsyncLaunchCount, uint64_t *outAsyncTotalMicros,
    uint32_t *outPeakInFlight, uint32_t *outPeakPending,
    uint64_t *outCacheBytes, uint64_t *outResourceCompletionVersion);

// Test-only scalar inspection of the bounded application+MTLDevice image
// domain. Reusable-cache bytes/entries are intentionally separate from
// committed scene texture references; neither pointer nor native object crosses
// the ABI. `subscriberCount` includes only live token+generation subscribers.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_application_image_domain_stats(
    uint64_t session, uint32_t *outReusableCacheEntries, uint64_t *outReusableCacheBytes,
    uint32_t *outInFlight, uint32_t *outPending, uint64_t *outActualLoadCount,
    uint64_t *outActualDecodeCount, uint32_t *outCommittedTextureRefs,
    uint32_t *outSubscriberCount, uint32_t *outActiveSessionCount,
    uint32_t *outResourceRecordCount);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_scene_version(uint64_t session,
                                                       uint64_t *outSceneVersion);

// Scalar proof of the admitted text tile. It deliberately exposes neither a
// Metal texture nor its pixels; tests use it to distinguish a visible-range
// allocation from the old full-node backing store.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_resource_stats(uint64_t session,
                                                             uint32_t nodeIndex,
                                                             uint64_t *outByteCount,
                                                             float *outX, float *outY,
                                                             float *outWidth, float *outHeight);

// Per-allocation accounting for the actual accepted text textures. The union
// rectangle above cannot by itself prove that a large body was split.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_tile_stats(uint64_t session,
                                                         uint32_t nodeIndex, uint32_t tileIndex,
                                                         uint32_t *outTileCount, uint64_t *outTileBytes,
                                                         float *outX, float *outY,
                                                         float *outWidth, float *outHeight);

// Probe-only read of the accepted Metal texture, after raster/upload. A
// positive alpha count shows that a planned tile contains actual glyph pixels.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_tile_alpha_pixels(uint64_t session,
                                                                uint32_t nodeIndex, uint32_t tileIndex,
                                                                uint64_t *outNonzeroAlphaPixels);

// Selection decorations are scene geometry, independent of body textures.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_selection_rect_stats(uint64_t session,
                                                                  uint32_t nodeIndex,
                                                                  uint32_t *outRectCount,
                                                                  float *outMinY, float *outMaxY);

// Programmatic viewport geometry for controlled large-window probes. The
// returned size is AppKit's actual content view, never the requested size.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_content_size(uint64_t session,
                                                         uint32_t width, uint32_t height,
                                                         uint32_t *outActualWidth,
                                                         uint32_t *outActualHeight);

// Test-only oversized logical viewport. The actual NSWindow remains bounded
// by the display; only its owned content view/drawable is enlarged for a
// controlled raster and submit check.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_viewport_size(uint64_t session,
                                                          uint32_t width, uint32_t height,
                                                          uint32_t *outViewWidth,
                                                          uint32_t *outViewHeight);

// Reports the bounded retry state for an active multiline derived texture.
// This is probe-only observability for transient allocation recovery.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_active_text_resource_state(uint64_t session,
                                                                    uint8_t *outFailed,
                                                                    uint32_t *outRetryCount);

// Test-only count of committed generic nodes and actual Cangjie-to-native
// node writes. It proves staged-node reuse without exposing an Objective-C or
// Metal object through the production ABI.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_scene_update_stats(uint64_t session,
                                                            uint32_t *outCommittedNodeCount,
                                                            uint64_t *outNodeUpdateCount);

#ifdef CJGUI_INTERNAL_TESTING
// Test-only wheel-region query: which scene node owns a scroll gesture at a
// point in SCENE coordinates, and how it earned that ownership (scroll area, or
// a container that declared wheelScrollable). It answers the production
// `scrollNodeContainingPoint` rule without posting a platform event, so a probe
// can assert that a container's NEW bounds respond and its OLD bounds no
// longer do. No native object crosses the boundary: node id and two flags out.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_scroll_owner_at_point(uint64_t session, double x, double y,
                                                              uint64_t *outNodeId,
                                                              uint32_t *outIsScrollArea,
                                                              uint32_t *outWheelScrollable);
#endif

// Test-only native submission counters. The values are cumulative scalar
// observations for one process; callers take deltas around a declared sample
// and keep them separate from Cangjie build/layout and Metal completion.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_scene_submission_stats(
    uint64_t session,
    uint64_t *outCloneCount,
    uint64_t *outNodeAllocationCount,
    uint64_t *outConfigureMicros,
    uint64_t *outSetMicros,
    uint64_t *outCommitMicros);

// Cost observability for the normal composable interaction path. These are
// process-local counters compiled only into probes; they neither expose a
// native object nor add a production renderer ABI.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_interaction_stats(uint64_t session,
                                                           uint32_t *outPendingInteractionCount,
                                                           uint32_t *outMaxPendingInteractionCount,
                                                           uint64_t *outAccessibilityNotificationCount);
// Test-only causal trace for a failed layer/key regression. It exposes scalar
// FIFO provenance only; no native object, text content, or business callback
// crosses the framework boundary.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_interaction_trace(uint64_t session,
                                                           uint32_t *outPendingInteractionCount,
                                                           uint32_t *outLastEnqueuedKind,
                                                           uint64_t *outLastEnqueuedNodeId,
                                                           uint64_t *outLastEnqueuedProjectionVersion,
                                                           uint32_t *outLastPumpedKind,
                                                           uint64_t *outLastPumpedNodeId,
                                                           uint64_t *outLastPumpedProjectionVersion);
// Test-only process snapshot used to compare an active workload with a later
// idle turn. Values are diagnostics, not a release-performance claim.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_process_resource_stats(uint64_t session,
                                                     uint64_t *outResidentBytes,
                                                     uint64_t *outUserMicros,
                                                     uint64_t *outSystemMicros);

// Test-only equivalent of a platform-invalidated Metal view. A following
// presentation must fail before command-buffer submission; this lets the
// normal window regression prove it does not invent a GPU completion for a
// no-drawable/view-invalidated path.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_invalidate_composable_drawable(uint64_t session);

// Test-only exact drawable-pixel capture. The caller supplies a logical
// point in the current composable viewport before presenting; the native
// renderer copies that actual BGRA drawable pixel after its normal encoder
// finishes. It exposes neither an image nor a native handle.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_request_composable_drawable_pixel(uint64_t session,
                                                                uint32_t pointX,
                                                                uint32_t pointY);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_request_composable_drawable_pixel_precise(uint64_t session,
                                                                       double pointX,
                                                                       double pointY);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_drawable_pixel(uint64_t session,
                                                        uint8_t *outBlue, uint8_t *outGreen,
                                                        uint8_t *outRed, uint8_t *outAlpha);

// Cumulative per-session facts for the P4 offscreen targets. current/peak
// account for all live accepted, candidate and in-flight target generations;
// no retired target pool is kept. A pass is one target content encode and a
// composite draw is one fixed-function blend draw (multiply needs two).
typedef struct CjguiInternalRendererEffectStats {
    uint64_t targetAllocations;
    uint64_t targetReuses;
    uint64_t targetCurrentBytes;
    uint64_t targetPeakBytes;
    uint64_t contentRedraws;
    uint64_t offscreenPasses;
    uint64_t compositeDraws;
    uint64_t backdropPrefixPasses;
    uint64_t backdropHorizontalPasses;
    uint64_t backdropVerticalPasses;
    uint64_t backdropCacheHits;
    uint64_t backdropFallbacks;
} CjguiInternalRendererEffectStats;

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_effect_stats(uint64_t session,
                                                      CjguiInternalRendererEffectStats *outStats);

// Probe-only one-shot failure after a normal accepted redraw encoded at least
// one effect target, before the main drawable encoder or command-buffer commit.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_fail_next_composable_main_encoder_after_effects(uint64_t session);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_fail_next_composable_backdrop_encode(uint64_t session);

// Creates a small opaque local PNG fixture only for native renderer probes.
// The test still exercises normal file URL decode, texture creation, draw and
// drawable readback; this avoids embedding user assets or a second decoder.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_write_solid_image_fixture(const char *path,
                                                        uint8_t red, uint8_t green,
                                                        uint8_t blue, uint8_t alpha);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_write_solid_image_fixture_sized(const char *path,
                                                              uint32_t width, uint32_t height,
                                                              uint8_t red, uint8_t green,
                                                              uint8_t blue, uint8_t alpha);

// Encoder-work scalars for the latest composable Metal frame. Consecutive
// shape nodes may share one vertex upload/draw; image and text textures stay
// explicit painter-order boundaries. This is test-only and never exports a
// Metal object or production renderer capability.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_encoder_stats(uint64_t session,
                                                       uint32_t *outShapeNodeCount,
                                                       uint32_t *outShapeBatchCount,
                                                       uint32_t *outTextureDrawCount,
                                                       uint64_t *outShapeVertexBytes);

// Actual stride and largest single `setVertexBytes` submission from the
// latest composable frame. This is test-only scalar observability for the
// documented Metal 4 KiB input ceiling; total shapeVertexBytes may span
// multiple ordered submissions.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_encoder_batch_stats(uint64_t session,
                                                             uint32_t *outVertexStride,
                                                             uint64_t *outMaxShapeBatchVertexBytes);

// CPU wall interval inside CjguiEncodeComposableNodes for the latest
// submitted frame. It excludes Metal completion/presentation and is exposed
// only to compare equivalent test scenes.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_encoder_cpu_stats(uint64_t session,
                                                           uint64_t *outEncodeMicros);

// Latest composable frame's native call spans. `nextDrawable` is measured
// directly rather than inferred from a larger stage interval; command-buffer,
// present and commit calls are separate CPU spans. `readbackWait` is non-zero
// only when that frame synchronously waited for a diagnostic/readback. These
// test-only scalars do not report GPU completion or physical presentation.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_present_timing_stats(
    uint64_t session,
    uint64_t *outNextDrawableMicros,
    uint64_t *outCommandBufferMicros,
    uint64_t *outPresentMicros,
    uint64_t *outCommitMicros,
    uint64_t *outReadbackWaitMicros,
    uint8_t *outReadbackWaited);

// Latest-frame facts for compact vector-buffer submission. `outBufferUploads`
// and `outBufferUploadBytes` describe topology allocations made by that frame;
// `outBufferReuses` describes already accepted per-node buffers bound again for
// paint/layout/clip changes. Resident bytes remain owned by accepted native
// nodes and are retained through in-flight command-buffer completion.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_vector_submission_stats(uint64_t session,
                                                                 uint32_t *outDrawCount,
                                                                 uint32_t *outBufferUploads,
                                                                 uint32_t *outBufferReuses,
                                                                 uint64_t *outBufferUploadBytes,
                                                                 uint64_t *outResidentBytes);

// Test-only scalar ownership/preparation facts for vector render-path probes.
// `outMultisampleAttachmentBytes` is the declared private 4x color attachment
// byte cost for the latest submitted frame (0 on the ordinary drawable path),
// not total GPU process memory or completion timing.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_vector_render_stats(
    uint64_t session,
    uint8_t *outSampleCount,
    uint64_t *outMultisampleAttachmentBytes,
    uint64_t *outPipelineBuildCount,
    uint64_t *outGeometryPreparationCount,
    uint64_t *outGeometryPreparedBytes);

// Test-only selector for comparing two legal shape submission strategies on
// the same scene: one complete rectangle per setVertexBytes call versus
// capacity-bounded consecutive rectangles. This never crosses the shipped
// renderer ABI.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_shape_submission_mode(uint64_t session,
                                                                    uint8_t mode);

// Test-only state of the deferred active-text resource continuation. This
// distinguishes a scheduled retry from a completed derived texture without
// exposing the overlay, AppKit view, or Metal resource.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_active_text_resource_preparation_state(uint64_t session,
                                                                                 uint8_t *outScheduled,
                                                                                 uint8_t *outFailed,
                                                                                 uint32_t *outRetryCount);

// Test-only read-only snapshot of the private source-proxy preparation for one
// exact live request. Exactness includes session generation, binding epoch,
// request ID, accepted scene/target, wanted selection, and the canonical
// current proxy/source-credential predicate. State values: 0 absent,
// 1 preparing and exact, 2 ready and exact, 3 present but mismatched. No
// resource is retained, advanced, or adopted by this getter.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_source_proxy_preparation_state(
    uint64_t session, uint64_t requestId, uint64_t nodeId, uint32_t resourceId,
    uint32_t nodeKind, const char *expectedValue, uint32_t selectionStart,
    uint32_t selectionEnd, uint8_t *outState, uint64_t *outSessionGeneration,
    uint64_t *outBindingEpoch, uint64_t *outSceneVersion,
    uint64_t *outActualRequestId, uint32_t *outActualSelectionStart,
    uint32_t *outActualSelectionEnd, uint32_t *outPhase,
    uint32_t *outCharacterCursor, uint32_t *outTileCursor);

// Cumulative actual text-work counters for one isolated native session.
// Raster is the offscreen AppKit bitmap + normalization interval; upload is
// the subsequent texture `replaceRegion` interval. They do not imply that a
// frame reached the GPU or display and are test-only scalar observability.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_work_stats(uint64_t session,
                                                         uint64_t *outRasterCount,
                                                         uint64_t *outRasterBytes,
                                                         uint64_t *outRasterMicros,
                                                         uint64_t *outUploadCount,
                                                         uint64_t *outUploadBytes,
                                                         uint64_t *outUploadMicros);

// Per-reason cumulative raster/upload counts for the continuous-editing
// baseline. Reason slots are fixed and ordered: unknown, static_candidate,
// active_content, selection_caret, visible_tile_scroll, retry,
// projection_geometry, external_projection_content. The last two scalars bind
// the most recently admitted work to an owner projection and UTF-8 content
// size without exporting document text.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_work_reason_stats(
    uint64_t session,
    uint64_t *outUnknownRaster, uint64_t *outStaticCandidateRaster,
    uint64_t *outActiveContentRaster, uint64_t *outSelectionCaretRaster,
    uint64_t *outVisibleTileScrollRaster, uint64_t *outRetryRaster,
    uint64_t *outProjectionGeometryRaster, uint64_t *outExternalProjectionContentRaster,
    uint64_t *outUnknownUpload, uint64_t *outStaticCandidateUpload,
    uint64_t *outActiveContentUpload, uint64_t *outSelectionCaretUpload,
    uint64_t *outVisibleTileScrollUpload, uint64_t *outRetryUpload,
    uint64_t *outProjectionGeometryUpload, uint64_t *outExternalProjectionContentUpload,
    uint64_t *outLastProjectionVersion, uint64_t *outLastContentUtf8Bytes);

// Classifies staged-reachable text textures against committed-reachable ones
// (TESTING only). `candidate_only` counts staged textures absent from the
// committed set; `shared` counts staged textures the committed scene also
// holds; `candidate_only_node_bytes` sums the derived byte counts of
// staged-only nodes that show no accepted texture object. A rejected
// candidate must leave candidate_only == 0 while committed sets stay intact.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_candidate_stats(
    uint64_t session,
    uint64_t *outCommittedUniqueTextureCount, uint64_t *outStagedUniqueTextureCount,
    uint64_t *outCandidateOnlyTextureCount, uint64_t *outSharedTextureCount,
    uint64_t *outCandidateOnlyNodeBytes);

// Cumulative setNodesFromProjection phase wall times (TESTING only): the
// accessibility rebuild, the focused-input reconciliation, and the active
// refresh. Callers take deltas around a declared sample.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_projection_timing_stats(
    uint64_t session, uint64_t *outAccessibilityMicros, uint64_t *outInputMicros,
    uint64_t *outRefreshMicros);

// CPU staging (the shared BGRA raster bitmap) current and peak bytes. Current
// must return to zero outside an active raster; peak is reported separately
// from Metal texture bytes and is not a whole-process figure.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_cpu_scratch_stats(
    uint64_t session, uint64_t *outCurrentBytes, uint64_t *outPeakBytes);

// Sub-interval attribution inside text rasters. These cover distinct steps
// (draw-with-layout, premultiplication normalize, texture creation) and MUST
// NOT be summed with the outer per-reason raster wall time into a total.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_interval_stats(
    uint64_t session, uint64_t *outStaticDrawWithLayoutMicros, uint64_t *outNormalizeMicros,
    uint64_t *outTextureCreateMicros);

// Test-only observability for the active multiline AppKit input adapter. The
// values prove it remains nearly transparent while the composable overlay,
// not NSTextView/NSScrollView, owns the visible document viewport.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_multiline_proxy_opacity(uint64_t session,
                                                                 float *outScrollAlpha,
                                                                 float *outTextAlpha);

// Drives the production multiline viewport scroll path and exposes the
// resulting local offset plus the number of glyphs in its visible fragment.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_scroll_composable_multiline(uint64_t session,
                                                          float deltaY,
                                                          float *outScrollOffset,
                                                          uint32_t *outVisibleGlyphCount);

// TESTING-only view of the active, accepted multiline viewport. A negative
// maximum means its exact content extent has not been established yet.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_multiline_viewport(uint64_t session, const char *marker,
                                                            float *outScrollOffset, float *outMaximumOffset,
                                                            uint32_t *outVisibleCharacterStart,
                                                            uint32_t *outVisibleCharacterLength,
                                                            uint64_t *outProjectionVersion,
                                                            int *outMarkerFullyVisible);

// Drives the overlay's normal down/drag/up event methods with AppKit mouse
// events expressed in composable-view coordinates. It is test-only so the
// public framework never exposes native event or text-view objects.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_drag_composable_text_selection(uint64_t session,
                                                             uint32_t nodeIndex,
                                                             float startX, float startY,
                                                             float endX, float endY,
                                                             uint32_t *outSelectionStart,
                                                             uint32_t *outSelectionEnd);

// Assigns a UTF-16 range through the actual TextKit adapter. The production
// bridge clamps it to composed-character boundaries before any selection
// event is published.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_selection(uint64_t session,
                                                       uint32_t nodeIndex,
                                                       uint32_t selectionStart,
                                                       uint32_t selectionEnd);

// Reads the focused TextKit adapter's UTF-16 selection after a projection.
// Test-only scalar evidence for edit-range remapping; no native object escapes.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_selection(uint64_t session,
                                                  uint32_t *outSelectionStart,
                                                  uint32_t *outSelectionEnd);

// Compares the focused TextKit adapter value with an expected UTF-8 string.
// Test-only scalar predicate; it never exposes an NSTextView or its content
// through the public framework surface.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_matches(uint64_t session,
                                                      const char *expected);

// Verifies, as scalar test evidence, that the active multiline adapter still
// holds the CTFont fallback selected for each composed character.  It does
// not expose an NSTextView, storage, font, or rendered pixels to Cangjie.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_multiline_fallback_runs(uint64_t session,
                                                                 uint32_t *outExpectedFallbackRuns,
                                                                 uint32_t *outMismatchedRuns);

// Changes the focused TextKit selection and queues its normal selection
// interaction. Used to verify receipt revision refresh after source focus.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_queue_composable_selection(uint64_t session,
                                                         uint32_t nodeIndex,
                                                         uint32_t selectionStart,
                                                         uint32_t selectionEnd);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_confirm_source_handoff_selection(uint64_t session,
                                                               uint32_t selectionStart,
                                                               uint32_t selectionEnd);

// Inserts through the currently selected range of the real focused TextKit
// adapter. Unlike the replacement helper, this preserves the user's local
// caret/selection and is used by long-document position regressions only.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_insert_composable_text(uint64_t session,
                                                     uint32_t nodeIndex,
                                                     const char *text);

// Mirrors a user deleteBackward through the same hidden NSTextView adapter.
// Test-only and used to keep long-text insert/delete measurements symmetric.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_delete_composable_text(uint64_t session,
                                                     uint32_t nodeIndex);

// Direct responder control used only to compare against the real
// NSApplication dispatch seam below. It never appears in the framework API.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_send_composable_key(uint64_t session,
                                                  uint16_t keyCode,
                                                  uint64_t modifiers,
                                                  uint64_t *outFocusedNodeId);

// Dispatches a synthetic key through NSApplication to its NSWindow responder
// chain. routeFlags are test-only scalar facts: application, target-is-key,
// app-key-window-is-target, overlay-is-first-responder, overlay-received.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_dispatch_composable_key_through_application(
    uint64_t session, uint16_t keyCode, uint64_t modifiers, uint64_t *outFocusedNodeId,
    uint32_t *outRouteFlags);

// Retains one AX element across controlled scene replacement so the window
// probe can prove that a removed/rebound element cannot act on a new object.
// Test-only; it does not expose an accessibility object to Cangjie.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_capture_composable_accessibility_action(uint64_t session,
                                                                       uint32_t nodeIndex);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_invoke_captured_composable_accessibility_action(uint64_t session);

// Same retention as above, but the element is addressed by its stable nodeId
// instead of a positional index. The desktop chain's Accessibility press is
// resolved by the element's identity, and a probe that guessed an index would
// silently press a different control. Test-only; no accessibility object is
// exposed to Cangjie.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_capture_composable_accessibility_action_for_node(uint64_t session,
                                                                             uint64_t nodeId);

// Resolves a point through the production composable z-order and invokes the
// same mouse target router as an AppKit mouse-down.  It exists only to prove
// that a modal backdrop blocks the base scene; it exposes no native view.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_click_composable_point(uint64_t session,
                                                     float pointX,
                                                     float pointY);

// Causes an actual AppKit content-size transition for a composable test
// window and returns the renderer's resulting resize revision. This exists
// solely to exercise the production resize invalidation path.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_resize_composable_window(uint64_t session,
                                                       uint64_t *outResizeVersion);

// Test-only controlled backing-scale transition. The helper changes no point
// bounds and drives the normal NSWindow backing-properties notification; it
// returns scalar drawable facts only and is absent from production sidecars.
#ifdef CJGUI_INTERNAL_TESTING
// For an isolated test process with exactly one live window. Returns zero if
// there are none or several, so a consumer probe cannot select another owner.
uint64_t cjgui_internal_renderer_test_sole_live_session_token(void);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_toggle_composable_backing_scale(
    uint64_t session, uint64_t *outResizeVersion,
    double *outBeforeScale, double *outAfterScale,
    uint32_t *outDrawableWidth, uint32_t *outDrawableHeight);

// Probe the native painter dependency after accepted text preparation without
// changing scene bytes, texture, or caret geometry. This is test-only because
// production derives the flag from its text/caret preparation path.
CjguiInternalRendererStatus cjgui_internal_renderer_test_set_composable_caret_color_source(
    uint64_t session, uint64_t nodeId, double x, double y, double width, double height,
    uint32_t declared);
// action: 0 installs a manual monotonic clock and resets visible; 1 advances
// it to nowMicros; 2 returns to the platform clock; 3 stops the blink. The
// accepted caret rectangle is never removed by a phase change.
CjguiInternalRendererStatus cjgui_internal_renderer_test_caret_blink_clock(
    uint64_t session, uint32_t action, uint64_t nowMicros,
    int32_t *outVisible, int32_t *outHasCaretRect, uint64_t *outDeadlineMicros);
#endif

// Drives Cmd-C/X/V through the actual composable NSTextView first responder.
// The test saves and restores every general-pasteboard item; it never returns
// clipboard contents to Cangjie or to a test log.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_standard_editing_commands(uint64_t session);

// Verifies that an IME candidate rect comes from the self-drawn composable
// text viewport rather than the off-canvas NSTextView adapter.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_candidate_rect(uint64_t session,
                                                        uint32_t location,
                                                        uint32_t length,
                                                        float *outX,
                                                        float *outY,
                                                        float *outWidth,
                                                        float *outHeight);

// Forces two normal display passes after a multiline editor is inactive.
// GPU-derived text owns those inactive pixels, so the only TextKit graph must
// remain the active input adapter: no inactive layout cache may be built.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_multiline_layout_ownership(uint64_t session,
                                                                     uint32_t *outInactiveCacheEntries,
                                                                     uint32_t *outInactiveCacheHighWater,
                                                                     uint64_t *outBuildsAfterFirstPass,
                                                                     uint64_t *outBuildsAfterSecondPass);

// Splits the synchronous cost of one real AppKit text insertion so the probe
// can distinguish TextKit mutation from the renderer's delegates and
// accessibility projection. Test-only observability; no native object or
// callback crosses the framework boundary.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_input_timing(uint64_t session,
                                                      uint64_t *outMutationMicros,
                                                      uint64_t *outTextDelegateMicros,
                                                      uint64_t *outSelectionDelegateMicros,
                                                      uint64_t *outEventEnqueueMicros,
                                                      uint64_t *outAccessibilityMicros);

// Test-only scalar trace for a real input-proxy insertion. The mode switch
// controls an existing adapter setting only in testing; it neither changes
// the normal default nor exposes an AppKit object through the framework.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_bounded_input_layout(uint64_t session, uint8_t enabled);

// Test-only one-shot selection A/B: 0 reuses the accepted body resource; 1
// forces the existing full body rasterize/upload path for the next selection.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_selection_body_preparation_mode(uint64_t session, uint8_t mode);

#ifdef CJGUI_INTERNAL_TESTING
// Bounded, read-only observations of actual mixed-packet admission/service.
// Rows: preparation, nonce, count, event(1 rejected/2 serviced), status,
// prefix, original deadline, generation, reserved bytes (zero if rejected).
CjguiInternalRendererStatus cjgui_internal_renderer_test_mixed_packet_records(
    uint64_t session, int64_t *outRows, uint32_t capacityRows, uint32_t *outCount);
// Pause the genuinely admitted kind-7 replacement for a captured A -> B selection.
// Opening schedules that same mailbox ticket; it never invents completion.
CjguiInternalRendererStatus cjgui_internal_renderer_test_menu_preparation_gate(
    uint64_t session, uint8_t held);
CjguiInternalRendererStatus cjgui_internal_renderer_test_menu_preparation_order(
    uint64_t session, uint64_t *outMenuConsumed, uint64_t *outDrawableAdmitted,
    uint64_t *outPreparation);
// Selects the complete replacement algorithm for exactly one projection;
// content, style and viewport remain unchanged for a paired A/B probe.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_force_full_projection_replacement_once(uint64_t session);
#endif

CjguiInternalRendererStatus
cjgui_internal_renderer_test_reset_composable_input_callback_trace(uint64_t session);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_input_callback_trace(
    uint64_t session,
    uint64_t *outSuperInsertMicros, uint64_t *outModeChangeCount,
    uint64_t *outModeChangeMicros, uint64_t *outTextCallbackCount,
    uint64_t *outTextCallbackMicros, uint64_t *outSelectionCallbackCount,
    uint64_t *outPendingEditSelectionCount, uint64_t *outSelectionCallbackMicros,
    uint64_t *outSelectionRevealMicros, uint64_t *outSelectionQueueMicros,
    uint64_t *outSelectionAccessibilityMicros, uint64_t *outRefreshMicros,
    uint64_t *outPreparationMicros, uint64_t *outWholeAttributeWriteCount,
    uint64_t *outWholeAttributeCharacters, uint64_t *outFallbackApplyCount,
    uint64_t *outFallbackCharacters, uint64_t *outFallbackMicros);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_text_substage_stats(uint64_t session,
    uint64_t *outDecorationsMicros, uint64_t *outKeyConstructionMicros,
    uint64_t *outPreparationMicros, uint64_t *outFallbackMicros,
    uint64_t *outFallbackApplyCount, uint64_t *outFallbackCharacters);

// Counts the overlay's explicit, range-scoped TextKit layout requests and
// deliberate whole-container requests. It lets the normal-window probe prove
// that a draw/selection/scroll sequence did not silently fall back to a full
// document layout. Test-only scalar observability.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_active_layout_work_counts(uint64_t session,
                                                                   uint64_t *outRangeLayoutCount,
                                                                   uint64_t *outFullLayoutCount);

// Resets/reads scalar timing and SDK-visible invalidation state for active
// TextKit range requests. Test-only observability; this does not expose a
// native object or add a public framework contract.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_reset_composable_active_layout_trace(uint64_t session);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_active_layout_trace(
    uint64_t session,
    uint64_t *outCharacterEnsureCount, uint64_t *outCharacterEnsureMicros,
    uint64_t *outBoundingEnsureCount, uint64_t *outBoundingEnsureMicros,
    uint64_t *outGlyphIndexCount, uint64_t *outGlyphIndexMicros,
    uint64_t *outLineFragmentCount, uint64_t *outLineFragmentMicros,
    uint64_t *outGlyphLocationCount, uint64_t *outGlyphLocationMicros,
    uint64_t *outPositionProxyMicros, uint64_t *outPositionNoopWrites,
    uint64_t *outPositionChangedWrites, uint64_t *outFirstUnlaidBefore,
    uint64_t *outFirstUnlaidAfter, uint64_t *outInvalidatedLocation,
    uint64_t *outInvalidatedLength, uint64_t *outRevealMicros,
    uint64_t *outCandidateMicros, uint64_t *outPositionFirstUnlaidBefore,
    uint64_t *outPositionFirstUnlaidAfter, uint64_t *outPositionChangedMask);

// Historical standalone NSTextView insertion sample. It pre-lays the whole
// container before mutation, so it is reported separately and must not be
// subtracted from an active CJGUI edit with a different warm-layout state.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_nstextview_insert_baseline(const char *text,
                                                         uint32_t selectionLocation,
                                                         float contentWidth,
                                                         uint64_t *outMutationMicros);

// Standalone native TextKit control with CJGUI's content width, wrapping and
// post-insert caret geometry query, but without the CJGUI delegate/owner
// lifecycle. It is a target-shape cross-check, never an additive baseline.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_nstextview_insert_visible_layout_baseline(
    const char *text, uint32_t selectionLocation, float contentWidth,
    uint64_t *outMutationMicros, uint64_t *outSelectionLayoutMicros);

// Drives the ordinary NSTextInputClient marked-text lifecycle for a focused
// composable text input. Test-only: no native text object or composition
// state crosses the framework boundary.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_marked_text(uint64_t session,
                                                         uint32_t nodeIndex,
                                                         const char *text);

CjguiInternalRendererStatus
cjgui_internal_renderer_test_commit_composable_marked_text(uint64_t session,
                                                            const char *text);

// Drives one marked-text update with an EXPLICIT replacement range and inner
// selection, so the range seam can be exercised without a system input source.
// replacementStart < 0 means NSNotFound (protocol default: the platform
// resolves it against the current marked range or selection).
CjguiInternalRendererStatus
cjgui_internal_renderer_test_set_composable_marked_text_ex(uint64_t session,
                                                            uint32_t nodeIndex,
                                                            const char *text,
                                                            uint32_t innerStart,
                                                            uint32_t innerEnd,
                                                            int64_t replacementStart,
                                                            int64_t replacementLength);

// Drives `unmarkText` alone, which AppKit defines as accepting the preedit as
// ordinary text (a COMMIT, never a cancel).
CjguiInternalRendererStatus
cjgui_internal_renderer_test_unmark_composable_marked_text(uint64_t session);

// Drives the input source's cancellation shape: setMarkedText with an empty
// string removes the preedit without inserting anything.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_cancel_composable_marked_text(uint64_t session);

#endif

// Experimental private scalar-only diagnostic read. Requires the caller's
// live renderer generation and accepted scene version; no AppKit dispatch.
// Resources and per-node geometry are intentionally absent. Missing publication
// is INTERNAL_ERROR, scene mismatch SCENE_STALE, generation mismatch INVALID_SESSION.
CjguiInternalRendererStatus cjgui_internal_renderer_diagnostic_scalar_snapshot(
    uint64_t session, uint64_t expectedGeneration, uint64_t expectedSceneVersion,
    CjguiInternalRendererComposableDisplayProgress *outProgress,
    CjguiInternalRendererDiagnosticWorkload *outWorkload,
    CjguiInternalRendererDiagnosticTiming *outTiming);

// Owner trace event and phase tags are private to this diagnostic schema.
enum {
    CJGUI_OWNER_TRACE_TURN_BEGIN = 1,
    CJGUI_OWNER_TRACE_TURN_END = 2,
    CJGUI_OWNER_TRACE_PHASE_BEGIN = 3,
    CJGUI_OWNER_TRACE_PHASE_END = 4,
    CJGUI_OWNER_TRACE_DISPATCH_SUBMIT = 5,
    CJGUI_OWNER_TRACE_MAIN_ENTER = 6,
    CJGUI_OWNER_TRACE_MAIN_EXIT = 7,
    CJGUI_OWNER_TRACE_OWNER_RETURN = 8,
    CJGUI_OWNER_TRACE_OBSERVER_READ_BEGIN = 9,
    CJGUI_OWNER_TRACE_OBSERVER_READ_END = 10,
    CJGUI_OWNER_TRACE_OBSERVER_FORMAT_BEGIN = 11,
    CJGUI_OWNER_TRACE_OBSERVER_FORMAT_END = 12,
    CJGUI_OWNER_TRACE_OBSERVER_WRITE_BEGIN = 13,
    CJGUI_OWNER_TRACE_OBSERVER_WRITE_END = 14,
    CJGUI_OWNER_TRACE_OBSERVER_FLUSH_BEGIN = 15,
    CJGUI_OWNER_TRACE_OBSERVER_FLUSH_END = 16,
    CJGUI_OWNER_TRACE_LEGACY_SPAN = 17,
    CJGUI_OWNER_TRACE_EXPORT = 18,
    CJGUI_OWNER_TRACE_IDLE_BEGIN = 19,
    CJGUI_OWNER_TRACE_IDLE_END = 20,
    CJGUI_OWNER_TRACE_OBSERVATION_SCALAR = 21,
    CJGUI_OWNER_TRACE_BOUNDARY = 22,
    CJGUI_OWNER_TRACE_DISPATCH_SYNC_CALL = 23,
    CJGUI_OWNER_TRACE_DISPATCH_SYNC_RETURN = 24
};
enum {
    CJGUI_OWNER_PHASE_UNKNOWN = 0,
    CJGUI_OWNER_PHASE_REFRESH_SETTLEMENT = 1,
    CJGUI_OWNER_PHASE_REFRESH_NATIVE_STATE = 2,
    CJGUI_OWNER_PHASE_REFRESH_VIEWPORT = 3,
    CJGUI_OWNER_PHASE_REFRESH_PROJECTION = 4,
    CJGUI_OWNER_PHASE_OBSERVER_READ = 5,
    CJGUI_OWNER_PHASE_OBSERVER_FORMAT = 6,
    CJGUI_OWNER_PHASE_OBSERVER_WRITE = 7,
    CJGUI_OWNER_PHASE_OBSERVER_FLUSH = 8,
    CJGUI_OWNER_PHASE_PUMP_BEFORE_IDLE = 9,
    CJGUI_OWNER_PHASE_PUMP_AFTER_IDLE = 10,
    CJGUI_OWNER_PHASE_INSTALL_DISPATCH = 11,
    CJGUI_OWNER_PHASE_IDLE_WAIT = 12,
    CJGUI_OWNER_PHASE_ATTACH_WINDOW = 13,
    CJGUI_OWNER_PHASE_TEXT_SESSION_OBSERVER = 14,
    CJGUI_OWNER_PHASE_HOME_WHEEL = 15,
    CJGUI_OWNER_PHASE_HOME_VIEWPORT = 16,
    CJGUI_OWNER_PHASE_HOME_OBSERVER = 17,
    CJGUI_OWNER_PHASE_COST_OBSERVER = 18,
    CJGUI_OWNER_PHASE_REFRESH_TOTAL = 19,
    CJGUI_OWNER_PHASE_ACTIVATION_PREFIX_FIRST = 33,
    CJGUI_OWNER_PHASE_ACTIVATION_PREFIX_PENDING_NONE = 34,
    CJGUI_OWNER_PHASE_ACTIVATION_PREFIX_SETTLED = 35,
    CJGUI_OWNER_PHASE_ACTIVATION_PREFIX_REJECTED = 36,
    CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_WORKLOAD = 37,
    CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_TIMING = 38,
    CJGUI_OWNER_PHASE_NATIVE_TEXT_MEASURE = 39,
    CJGUI_OWNER_PHASE_NATIVE_MULTILINE_MEASURE = 40,
    CJGUI_OWNER_PHASE_NATIVE_PREPARATION_BEGIN = 41,
    CJGUI_OWNER_PHASE_NATIVE_PREPARATION_NODE = 42,
    CJGUI_OWNER_PHASE_NATIVE_PREPARATION_ADVANCE = 43,
    CJGUI_OWNER_PHASE_NATIVE_PREPARATION_PROMOTE = 44,
    CJGUI_OWNER_PHASE_NATIVE_PREPARATION_CANCEL = 45,
    CJGUI_OWNER_PHASE_NATIVE_SCENE_CONFIGURE = 46,
    CJGUI_OWNER_PHASE_NATIVE_SCENE_NODE = 47,
    CJGUI_OWNER_PHASE_NATIVE_SCENE_GEOMETRY = 48,
    CJGUI_OWNER_PHASE_NATIVE_SCENE_DISCARD = 49,
    CJGUI_OWNER_PHASE_NATIVE_TEXT_RUNS = 50,
    CJGUI_OWNER_PHASE_NATIVE_SEMANTIC_IDENTITY = 51,
    CJGUI_OWNER_PHASE_NATIVE_SEMANTIC_METADATA = 52,
    CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_CONFIGURE = 53,
    CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_ITEM = 54,
    CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_COMMIT = 55,
    CJGUI_OWNER_PHASE_NATIVE_DATA_TRANSFER_CONFIGURE = 56,
    CJGUI_OWNER_PHASE_NATIVE_DATA_TRANSFER_ITEM = 57,
    CJGUI_OWNER_PHASE_NATIVE_DATA_TRANSFER_BYTES = 58,
    CJGUI_OWNER_PHASE_NATIVE_BACKGROUND_STAGE = 59,
    CJGUI_OWNER_PHASE_REFRESH_BUILD = 60,
    CJGUI_OWNER_PHASE_REFRESH_IDENTITY = 61,
    CJGUI_OWNER_PHASE_REFRESH_CLONE = 62,
    CJGUI_OWNER_PHASE_REFRESH_LAYOUT = 63,
    CJGUI_OWNER_PHASE_REFRESH_PREPARE_PACKET = 64,
    CJGUI_OWNER_PHASE_PLATFORM_STATE_OBSERVE = 65,
    CJGUI_OWNER_PHASE_WORKLOAD_DIAGNOSTIC_BEGIN = 66,
    CJGUI_OWNER_PHASE_WORKLOAD_DIAGNOSTIC_FINALIZE = 67,
    CJGUI_OWNER_PHASE_DIAGNOSTIC_ENABLE = 68,
    CJGUI_OWNER_PHASE_NATIVE_MEASUREMENT_CALLS = 69,
    CJGUI_OWNER_PHASE_NATIVE_MEASUREMENT_ELAPSED_MS = 70,
    CJGUI_OWNER_PHASE_PLATFORM_REDUCE_MOTION_QUERY = 71,
    CJGUI_OWNER_PHASE_PLATFORM_COLOR_SCHEME_QUERY = 72,
    CJGUI_OWNER_PHASE_PLATFORM_VISIBILITY_QUERY = 73,
    CJGUI_OWNER_PHASE_PLATFORM_ACCENT_QUERY = 74,
    CJGUI_OWNER_PHASE_NATIVE_DISPLAY_PROGRESS = 75,
    CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_RESOURCES = 76,
    CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_NODE_GEOMETRY = 77,
    CJGUI_OWNER_PHASE_PREPARED_SUBMIT = 78,
    CJGUI_OWNER_PHASE_NATIVE_PREPARATION_UNIT = 79,
    CJGUI_OWNER_PHASE_NATIVE_PREPARATION_NODE_CURSOR = 80,
    CJGUI_OWNER_PHASE_NATIVE_PREPARATION_SUBPHASE = 81,
    CJGUI_OWNER_PHASE_NATIVE_PREPARATION_TILE_CURSOR = 82,
    CJGUI_OWNER_PHASE_BUILD_DIAG_FORMAT = 83,
    CJGUI_OWNER_PHASE_BUILD_DIAG_WRITE = 84,
    CJGUI_OWNER_PHASE_BUILD_DIAG_FLUSH = 85,
    CJGUI_OWNER_PHASE_CANDIDATE_BUILD_TIMING = 86,
    CJGUI_OWNER_PHASE_CANDIDATE_EFFECT_SCAN = 87,
    CJGUI_OWNER_PHASE_HOST_OWNER_PUMP = 88,
    CJGUI_OWNER_PHASE_FINALIZE_WORKLOAD_TOTAL = 89,
    CJGUI_OWNER_PHASE_TRACE_WATCH_RECLAIM = 90,
    CJGUI_OWNER_PHASE_MEASUREMENT_CACHE_HITS = 91,
    CJGUI_OWNER_PHASE_MEASUREMENT_CACHE_EVICTIONS = 92,
    CJGUI_OWNER_PHASE_MEASUREMENT_CACHE_ENTRIES = 93,
    CJGUI_OWNER_PHASE_STATIC_LAYOUT_ADVANCE = 94,
    CJGUI_OWNER_PHASE_STATIC_LAYOUT_PINS = 95,
    CJGUI_OWNER_PHASE_STATIC_LAYOUT_PIN_BYTES = 96,
    CJGUI_OWNER_PHASE_PACKET_RUN_ENCODING = 97,
    CJGUI_OWNER_PHASE_PACKET_NODE_FREEZE = 98,
    CJGUI_OWNER_PHASE_PACKET_BEGIN_BRIDGE = 99,
    CJGUI_OWNER_PHASE_TRACE_WATCH_REGISTER = 100,
    CJGUI_OWNER_PHASE_TRACE_WATCH_CLEANUP = 101,
    CJGUI_OWNER_PHASE_ACCEPTED_BINDING_PUBLICATION = 102,
    CJGUI_OWNER_PHASE_ACCEPTED_PENDING_FOCUS = 103,
    CJGUI_OWNER_PHASE_ACCEPTED_PARTICIPANT_COMMIT = 104,
    CJGUI_OWNER_PHASE_ACCEPTED_FOCUS_SELECTION = 105,
    CJGUI_OWNER_PHASE_ACCEPTED_TOTAL = 106,
    CJGUI_OWNER_PHASE_ACCEPTED_VIEW_PUBLICATION = 107,
    CJGUI_OWNER_PHASE_PREPARED_RUN_INSTALL = 108,
    CJGUI_OWNER_PHASE_NATIVE_SCENE_COMMIT = 109,
    CJGUI_OWNER_PHASE_NATIVE_SCENE_RESOURCES = 110,
    CJGUI_OWNER_PHASE_NATIVE_FRAME_PRESENT = 111,
    CJGUI_OWNER_PHASE_NATIVE_INPUT_PUBLICATION = 112,
    CJGUI_OWNER_PHASE_NATIVE_FOCUS_NODE = 113,
    CJGUI_OWNER_PHASE_NATIVE_RESTORE_SELECTION = 114,
    CJGUI_OWNER_PHASE_NATIVE_READ_SELECTION = 115,
    CJGUI_OWNER_PHASE_NATIVE_RECOVER_TEXT_PROXY = 116,
    CJGUI_OWNER_PHASE_NATIVE_FORM_EVENT_TEXT = 117,
    CJGUI_OWNER_PHASE_FOCUS_INACTIVE_TEXT = 118,
    CJGUI_OWNER_PHASE_FOCUS_PROXY_FLAGS = 119,
    CJGUI_OWNER_PHASE_FOCUS_PROXY_COLOR = 120,
    CJGUI_OWNER_PHASE_FOCUS_PROXY_BODY = 121,
    CJGUI_OWNER_PHASE_FOCUS_PROXY_SELECTION = 122,
    CJGUI_OWNER_PHASE_FOCUS_PROXY_POSITION = 123,
    CJGUI_OWNER_PHASE_FOCUS_FIRST_RESPONDER = 124,
    CJGUI_OWNER_PHASE_FOCUS_COMMAND_MENU = 125,
    CJGUI_OWNER_PHASE_FOCUS_ACCESSIBILITY = 126,
    CJGUI_OWNER_PHASE_FOCUS_GPU_TEXT = 127,
    CJGUI_OWNER_PHASE_FOCUS_CARET_DISPLAY = 128,
    CJGUI_OWNER_PHASE_FOCUS_TOTAL = 129,
    CJGUI_OWNER_PHASE_PROJECTION_INPUT_ADMISSION = 130,
    CJGUI_OWNER_PHASE_ACTIVE_GPU_TEXT = 131,
    CJGUI_OWNER_PHASE_TRACE_CALL_ENTRY = 132,
    CJGUI_OWNER_PHASE_TRACE_CLOCK_BEFORE = 133,
    CJGUI_OWNER_PHASE_TRACE_CLOCK_AFTER = 134,
    CJGUI_OWNER_PHASE_TRACE_MANAGED_ID_BEFORE = 135,
    CJGUI_OWNER_PHASE_TRACE_MANAGED_ID_AFTER = 136,
    CJGUI_OWNER_PHASE_TRACE_FFI_BEFORE = 137,
    CJGUI_OWNER_PHASE_TRACE_NATIVE_ENTRY = 138,
    CJGUI_OWNER_PHASE_TRACE_FFI_RETURN = 139,
    CJGUI_OWNER_PHASE_TRACE_WATCH_ENTRY = 140,
    CJGUI_OWNER_PHASE_DISPLAY_NATIVE_RETURN = 141,
    CJGUI_OWNER_PHASE_DISPLAY_CJ_RETURN = 142,
    CJGUI_OWNER_PHASE_OWNER_FINALLY_ENTRY = 143,
    CJGUI_OWNER_PHASE_OWNER_OUTER_BEGIN = 144,
    CJGUI_OWNER_PHASE_OWNER_OUTER_END = 145,
    CJGUI_OWNER_PHASE_TRACE_SAMPLER_SNAPSHOT = 146,
    CJGUI_OWNER_PHASE_TRACE_WATCH_RETIRE = 147,
    CJGUI_OWNER_PHASE_TRACE_WATCH_TAIL = 148,
    CJGUI_OWNER_PHASE_CARET_BLOCK_BEGIN = 150,
    CJGUI_OWNER_PHASE_CARET_BLOCK_END = 151,
    CJGUI_OWNER_PHASE_WINDOW_PROGRESS_ENTRY = 152,
    CJGUI_OWNER_PHASE_DISPLAY_DIAGNOSTIC_CALLER = 153,
    CJGUI_OWNER_PHASE_DISPLAY_PROJECTION_CALLER = 154,
    CJGUI_OWNER_PHASE_DISPLAY_PROGRESS_CALLER = 155,
    CJGUI_OWNER_PHASE_NATIVE_TEXT_POSITION = 156,
    CJGUI_OWNER_PHASE_DIAGNOSTIC_PUBLISH_BEGIN = 159,
    CJGUI_OWNER_PHASE_DIAGNOSTIC_PUBLISH_END = 160,
    CJGUI_OWNER_PHASE_DIAGNOSTIC_SCALAR_READ_BEGIN = 161,
    CJGUI_OWNER_PHASE_DIAGNOSTIC_SCALAR_READ_END = 162,
    CJGUI_OWNER_PHASE_NATIVE_SESSION_DESTROY = 163,
    CJGUI_OWNER_PHASE_SESSION_DESTROY_CJ_BEGIN = 164,
    CJGUI_OWNER_PHASE_SESSION_DESTROY_CJ_END = 165,
    CJGUI_OWNER_PHASE_NATIVE_REQUEST_CLOSE = 166,
    CJGUI_OWNER_PHASE_REQUEST_CLOSE_CJ_BEGIN = 167,
    CJGUI_OWNER_PHASE_REQUEST_CLOSE_CJ_END = 168,
    CJGUI_OWNER_PHASE_CANCEL_PREPARED_CANDIDATE_BEGIN = 169,
    CJGUI_OWNER_PHASE_PREPARATION_DECLARATIONS_COPIED = 182,
    CJGUI_OWNER_PHASE_PREPARATION_DECLARATIONS_REUSED = 183,
    CJGUI_OWNER_PHASE_PREPARATION_GEOMETRY_WRITTEN = 184
};
uint64_t cjgui_internal_renderer_owner_trace_record(uint32_t kind, uint64_t session,
    uint64_t turn, uint64_t request, uint64_t dispatch, uint64_t generation,
    uint32_t phase, uint64_t span);
uint64_t cjgui_internal_renderer_owner_trace_managed_record(uint32_t kind, uint64_t session,
    uint64_t turn, uint64_t request, uint64_t dispatch, uint64_t generation,
    uint32_t phase, uint64_t span, uint64_t managed_id, uint8_t withWatch);
// Fixed-capacity synchronous boundary; no sampler watch, managed-ID lookup,
// CPU query, allocation or output. value is a Cj-local elapsed duration only;
// mono_ns is always the native clock and tid is the actual calling OS thread.
void cjgui_internal_renderer_owner_trace_boundary(uint64_t session, uint64_t turn,
    uint32_t stage, uint32_t relatedKind, uint32_t relatedPhase, uint64_t value,
    uint64_t managedId);
void cjgui_internal_renderer_owner_trace_legacy_span(uint64_t session, uint64_t turn,
    uint64_t request, uint64_t generation, uint32_t phase, uint64_t started_ns);
uint64_t cjgui_internal_renderer_owner_trace_dispatch_begin(uint64_t session, uint64_t turn,
    uint64_t request, uint64_t generation, uint32_t phase, uint64_t span);
void cjgui_internal_renderer_owner_trace_set_turn(uint64_t turn);
void cjgui_internal_renderer_owner_trace_dispatch_event(uint32_t kind, uint64_t session,
    uint64_t turn, uint64_t request, uint64_t dispatch, uint64_t generation,
    uint32_t phase, uint64_t span);
void cjgui_internal_renderer_owner_trace_export(void);
// Private, opt-in diagnostics; these do not confer input or renderer authority.
void cjgui_internal_renderer_owner_trace_target_begin(uint64_t session, uint64_t generation,
    uint64_t raw, uint64_t receipt_ns);
void cjgui_internal_renderer_owner_trace_target_bind(uint64_t session, uint64_t generation, uint64_t request);
void cjgui_internal_renderer_owner_trace_target_accepted(uint64_t session, uint64_t generation,
    uint64_t request, uint64_t scene, uint64_t frame);
uint64_t cjgui_internal_renderer_owner_trace_target_selected_raw(uint64_t session, uint64_t generation);
// Explicit final cleanup only. Stops sampling, checks final export/flush and
// returns 2=completed or 3=named failure; never used by an ordinary owner turn.
uint8_t cjgui_internal_renderer_finalize_owner_trace(void);
uint64_t cjgui_internal_renderer_acquire_application_cleanup(void);
uint8_t cjgui_internal_renderer_complete_application_cleanup(uint64_t ticket);
// pumpEvent(session, timeoutMs) -> event. timeoutMs is clamped to 16 ms and
// performs one bounded AppKit event acquisition; it never calls NSApplication run.
uint64_t cjgui_internal_renderer_owner_trace_ns(void);
// Scheduling clock is always available and is independent of diagnostics.
uint64_t cjgui_internal_renderer_owner_clock_ns(void);
// Opt-in trace correlation only; returns zero for an absent/retired session.
uint64_t cjgui_internal_renderer_trace_session_generation(uint64_t session);
// Private bounded diagnostics; scalar identities are observations, not handles.
void cjgui_internal_renderer_fallback_trace(uint64_t session,uint64_t generation,uint64_t handoff,
    uint64_t preparation,uint32_t stage,int32_t status,uint64_t base,uint64_t target,
    uint64_t request,uint64_t binding,uint64_t transfer,int64_t owner,int64_t context,
    uint64_t nonce,uint64_t sequence,uint64_t sourceStart,uint64_t sourceEnd,uint64_t flags);
// Internal observation only. CPU is reported separately, never credited as idle.
uint64_t cjgui_internal_renderer_owner_thread_cpu_ns(void);
// Internal correlation only: actual calling OS thread, unknown on failure.
uint64_t cjgui_internal_renderer_owner_thread_id(void);
uint8_t cjgui_internal_renderer_source_install_pending_scalar(uint64_t session);
// Windows-only: saturating count of ordinary/nav/composition inputs held while
// a source-install gate was pending (never emitted as owner transactions).
uint64_t cjgui_internal_renderer_source_install_gated_inputs(uint64_t session);
// Serialized owner-only source admission; clearing cannot retire a newer id.
CjguiInternalRendererStatus cjgui_internal_renderer_set_source_install_gate(
    uint64_t session, uint64_t bindingEpoch, uint64_t requestId, uint8_t pending);

// Opt-in scratch input for an installed, temporarily read-only text receiver.
// The draft is separate from the document and ordinary read-only nodes never opt in.
// Operations: 0 begin, 1 read, 2 submit, 3 detach, 4 clear after transfer to consumer.
// Read/detach fill {id, flags (detached/marked/full), length}; text is a UTF-8 byte copy.
CjguiInternalRendererStatus cjgui_internal_renderer_deferred_text_draft(
    uint64_t session, uint64_t bindingEpoch, uint32_t operation, uint64_t draftId,
    uint64_t successorTransfer, uint64_t *metadata, uint8_t *text, uint32_t capacity);
// Associate a still-focussed opening draft with the actual predecessor of an owner handoff.
CjguiInternalRendererStatus cjgui_internal_renderer_associate_opening_text_draft(
    uint64_t session, uint64_t draftId, uint64_t handoffId, int64_t anchor, int64_t focus);

// Private provenance for ordinary, non-composition edits made through the
// actual installed multiline NSTextView. These records are deliberately
// sideband to CjguiInternalRendererEvent: no public/event POD layout changes.
// Pointers in the candidate are copied before this call returns. Pointers in
// a claimed intent are borrowed from native-owned storage and stay valid until
// the matching ACK, explicit release, or session close.
typedef struct CjguiInternalInstalledRangeCandidate {
    uint64_t nonce;
    uint64_t rendererSessionGeneration; // zero asks native to bind current generation
    uint64_t windowInstanceToken;
    uint64_t bindingEpoch;
    uint64_t contextEpoch;
    uint64_t mirrorRevision;
    int64_t ownerVersion;
    uint64_t installedSceneVersion;
    uint64_t nodeId;
    int64_t resourceId;
    uint64_t sourceStartByte;
    uint64_t sourceEndByte;
    const uint8_t *sourceTextUtf8;
    uint32_t sourceTextUtf8Length;
} CjguiInternalInstalledRangeCandidate;

typedef struct CjguiInternalInstalledRangeReceipt {
    uint64_t nonce;
    uint64_t rendererSessionGeneration;
    uint64_t windowInstanceToken;
    uint64_t bindingEpoch;
    uint64_t contextEpoch;
    uint64_t mirrorRevision;
    int64_t ownerVersion;
    uint64_t installedSceneVersion;
    uint64_t nodeId;
    int64_t resourceId;
    uint64_t sourceStartByte;
    uint64_t sourceEndByte;
    uint64_t proxyGeneration;
    uint64_t selectionRevision;
    uint32_t actualSelectionStart16;
    uint32_t actualSelectionEnd16;
    uint64_t acceptedSequence;
    int64_t acceptedVersion;
} CjguiInternalInstalledRangeReceipt;

typedef struct CjguiInternalInstalledRangeIntent {
    uint64_t nonce;
    uint64_t rendererSessionGeneration;
    uint64_t windowInstanceToken;
    uint64_t bindingEpoch;
    uint64_t contextEpoch;
    uint64_t mirrorRevision;
    int64_t ownerVersion;
    uint64_t installedSceneVersion;
    uint64_t nodeId;
    int64_t resourceId;
    uint64_t sourceStartByte;
    uint64_t sourceEndByte;
    uint64_t proxyGeneration;
    uint64_t selectionRevision;
    uint64_t seq;
    uint64_t previousSeq;
    uint64_t observedAckSeq;
    int64_t observedAckVersion;
    uint64_t wholeChoiceNonce; // exact Cmd+A choice; never inferred from a local full range
    uint64_t wholeChoicePreviousSeq;
    uint32_t flags; // bit 0: chain was closed before this queued suffix reached the owner
    uint32_t rangeStart16;
    uint32_t rangeLength16;
    uint32_t selectionStart16;
    uint32_t selectionEnd16;
    const uint8_t *preBodyUtf8;
    uint32_t preBodyUtf8Length;
    const uint8_t *replacementUtf8;
    uint32_t replacementUtf8Length;
    const uint8_t *postBodyUtf8;
    uint32_t postBodyUtf8Length;
} CjguiInternalInstalledRangeIntent;

// Private cross-owner selection-transfer arbitration.  The owner stores its
// immutable A/B descriptor separately; this fixed native cell is the single
// atomic decision read by both the owner adapter and native input admission.
// IDs are process-monotonic and never identify an AppKit or Cangjie pointer.
typedef enum CjguiInternalSelectionTransferState {
    CJGUI_SELECTION_TRANSFER_EMPTY = 0,
    CJGUI_SELECTION_TRANSFER_PREPARING = 1,
    CJGUI_SELECTION_TRANSFER_PENDING = 2,
    CJGUI_SELECTION_TRANSFER_FINALIZING = 3,
    CJGUI_SELECTION_TRANSFER_COMMITTED = 4,
    CJGUI_SELECTION_TRANSFER_ABORTED = 5,
    CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED = 6
} CjguiInternalSelectionTransferState;
typedef enum CjguiInternalSelectionTransferAdmission {
    CJGUI_SELECTION_INPUT_ALLOW = 0,
    CJGUI_SELECTION_INPUT_RETAINED_CANCEL = 1,
    CJGUI_SELECTION_INPUT_RECOVERY_BLOCKED = 2,
    CJGUI_SELECTION_INPUT_STALE = 3
} CjguiInternalSelectionTransferAdmission;
// Frozen candidate-local caret. preparationId=0 names the staged transaction;
// nonzero names its private preparation. Absence is an explicit declaration.
// Internal, copied scalars only. No query-side AppKit dispatch or layout.
CjguiInternalRendererStatus cjgui_internal_renderer_accepted_caret_value(
    uint64_t session, uint64_t generation, uint64_t scene, int64_t node, int64_t byte,
    uint32_t affinity, const uint64_t *semantic12, uint64_t *meta16, double *rect8);
CjguiInternalRendererStatus cjgui_internal_renderer_stage_accepted_selection_decoration(
    uint64_t session, uint64_t transfer, uint64_t generation, uint64_t binding,
    int64_t ownerVersion, int64_t ownerRevision, int64_t projectionId, uint64_t scene,
    double red, double green, double blue, double alpha, const char *rows, const uint64_t *semantic);
CjguiInternalRendererStatus cjgui_internal_renderer_stage_candidate_caret_identity(
    uint64_t session, uint64_t preparationId, uint64_t sceneVersion, uint8_t present,
    int64_t nodeId, int64_t localByte, uint32_t affinity, const uint64_t *semantic12, const int64_t *origin16);
CjguiInternalRendererStatus cjgui_internal_renderer_stage_candidate_caret(uint64_t session,
    uint64_t preparationId, uint64_t sceneVersion, uint8_t present,
    int64_t nodeId, int64_t localByte, uint32_t affinity);
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_create(
    uint64_t session, uint64_t *outTransferId);
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_publish_pending(
    uint64_t session, uint64_t transferId);
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_begin_finalizing(
    uint64_t session, uint64_t transferId);
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_request_cancel(
    uint64_t session, uint64_t transferId);
// Commit is the sole irreversible terminal and fails if cancellation won.
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_commit(
    uint64_t session, uint64_t transferId);
// The caller may finish an abort only after it has read back A's full capsule.
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_finish_abort(
    uint64_t session, uint64_t transferId);
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_recovery_blocked(
    uint64_t session, uint64_t transferId);
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_state(
    uint64_t session, uint64_t transferId, uint32_t *outState, uint8_t *outCancelled,
    uint32_t *outReferences);
// Input admission atomically aborts a still-Pending choice, or requests cancel
// and returns RETAINED_CANCEL while Finalizing. The producer must retain its
// original intent before returning from the native callback.
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_admit_input(
    uint64_t session, uint64_t transferId, uint32_t *outAdmission);
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_retain(
    uint64_t session, uint64_t transferId);
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_release(
    uint64_t session, uint64_t transferId);
typedef struct CjguiInternalSelectionTransferCandidate {
    uint64_t transferId;
    uint64_t sourceInstalledNonce;
    uint64_t sourceRendererSessionGeneration;
    uint64_t sourceWindowInstanceToken;
    uint64_t sourceBindingEpoch;
    uint64_t sourceContextEpoch;
    uint64_t sourceMirrorRevision;
    int64_t sourceOwnerVersion;
    int64_t sourceAcceptedVersion;
    uint64_t sourceAcceptedSequence;
    uint64_t sourceStartByte;
    uint64_t sourceEndByte;
    uint64_t sourceProxyGeneration;
    uint64_t sourceSelectionRevision;
    uint64_t sourceNodeId;
    uint64_t sourceProjectionVersion;
    int64_t sourceResourceId;
    uint32_t sourceNodeKind;
    uint64_t sourceSceneVersion;
    uint32_t sourceSelectionStart16;
    uint32_t sourceSelectionEnd16;
    const uint8_t *sourceBodyUtf8;
    uint32_t sourceBodyUtf8Length;
    uint64_t targetNodeId;
    uint64_t targetProjectionVersion;
    int64_t targetResourceId;
    uint32_t targetNodeKind;
    uint64_t targetSceneVersion;
    uint32_t targetAnchor16;
    uint32_t targetFocus16;
    const uint8_t *targetBodyUtf8;
    uint32_t targetBodyUtf8Length;
} CjguiInternalSelectionTransferCandidate;
typedef struct CjguiInternalSelectionTransferReceipt {
    uint64_t transferId;
    uint64_t sceneVersion;
    uint64_t bindingEpoch;
    uint64_t nodeId;
    uint64_t projectionVersion;
    int64_t resourceId;
    uint32_t nodeKind;
    uint32_t selectionStart16;
    uint32_t selectionEnd16;
    uint64_t selectionRevision;
    uint64_t proxyGeneration;
    uint8_t firstResponder;
} CjguiInternalSelectionTransferReceipt;
// Capture A before any native mutation. B is only a frozen expected identity;
// verify_b succeeds after the actual target proxy and selection are installed.
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_capture_a(
    uint64_t session, const CjguiInternalSelectionTransferCandidate *candidate);
// Bounded actual-A snapshot; supplied owner context does not stand in for A's body.
// targetProjectionVersion=0 resolves the actual immutable node projection in
// targetSceneVersion, requiring node/resource/kind and complete B body equality.
// The returned candidate freezes that projection; later preparation/install
// retain exact projection checks. A nonzero requested projection stays strict.
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_capture_current(
    uint64_t session, CjguiInternalSelectionTransferCandidate *candidate, uint8_t *aBytes, uint32_t capacity);
// Actual A receipt -> private target from this staged scene. No install occurs.
CjguiInternalRendererStatus cjgui_internal_renderer_capture_candidate_selection(uint64_t session,
    CjguiInternalSelectionTransferCandidate *candidate, const CjguiInternalSelectionTransferReceipt *sourceReceipt,
    uint8_t *aBytes, uint32_t capacity, uint64_t targetContextEpoch, uint64_t targetMirrorRevision,
    int64_t ownerRevision, uint64_t gestureEpoch);
CjguiInternalRendererStatus cjgui_internal_renderer_prepare_candidate_selection(uint64_t session,
    uint64_t transferId, uint64_t deadlineNs, uint8_t *outReady);
CjguiInternalRendererStatus cjgui_internal_renderer_candidate_selection_receipt(uint64_t session,
    uint64_t sceneVersion, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt);
// Incrementally prepare a private B TextKit graph while the existing transfer
// remains Pending. ready is 1 only after worker retirement and graph adoption.
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_prepare_b(
    uint64_t session, uint64_t transferId, uint64_t deadlineNs, uint8_t *outReady);
// The only production commit path: install/readback/decision in one main operation.
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_install_b(
    uint64_t session, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt);
#if defined(__APPLE__)
// Internal macOS resource completion, separate from installation/owner decision.
// The owner descriptor remains live until the common reservation has settled.
#define CJGUI_INTERNAL_SELECTION_INSTALL_RETIREMENT 1
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_install_b_retiring(
    uint64_t session, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt,
    uint8_t *outNativeCapsuleRetired);
#endif
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_verify_b(
    uint64_t session, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt);
// Restore A and verify body, selection, active identity and first responder.
// Internal paint publication uses the actual immutable B receipt. It never
// authorizes input or edits the owner. Full candidates must be built after the
// callback and carry that publication; stale paints return SCENE_STALE.
CjguiInternalRendererStatus cjgui_internal_renderer_finish_selection_paint_publication(
    uint64_t session, uint64_t transferId, uint64_t generation, uint64_t binding,
    uint64_t proxyGeneration, uint64_t nativeRevision, int64_t ownerVersion,
    int64_t ownerRevision, uint8_t proxyOnly, uint8_t *outNeedsProjection);
#if defined(__APPLE__)
typedef struct CjguiInternalPointerSelectionOrigin {
    uint64_t generation, gesture, first, last, previous, coordinate;
    uint64_t scene, nodeId;
    int64_t resourceId;
    uint32_t nodeKind, phase;
} CjguiInternalPointerSelectionOrigin;
// Private transport of the actually dequeued pointer record. A local UI
// dispatch sequence is never a native FIFO sequence or a new input producer.
CjguiInternalRendererStatus cjgui_internal_renderer_freeze_pointer_selection_dispatch(
    uint64_t session, const CjguiInternalPointerSelectionOrigin *origin,
    int64_t ownerVersion, int64_t ownerRevision, int64_t anchor, int64_t focus, uint64_t *outIdentity);
CjguiInternalRendererStatus cjgui_internal_renderer_bind_pointer_selection_dispatch(
    uint64_t session, uint64_t identity, uint64_t transfer);
CjguiInternalRendererStatus cjgui_internal_renderer_complete_pointer_selection_dispatch(
    uint64_t session, uint64_t identity, uint64_t generation, uint64_t window, uint64_t context,
    const CjguiInternalSelectionTransferReceipt *receipt, int64_t version, int64_t revision,
    int64_t anchor, int64_t focus, uint8_t coversEnd);
CjguiInternalRendererStatus cjgui_internal_renderer_refuse_pointer_selection_dispatch(
    uint64_t session, uint64_t identity);
// Terminal refusal of the exact consumed UPDATE, including an absent freeze.
CjguiInternalRendererStatus cjgui_internal_renderer_refuse_pointer_selection_update_origin(
    uint64_t session, const CjguiInternalPointerSelectionOrigin *origin);
// A presentation composition remains tied to its actual terminal and owner
// transaction; it is unrelated to the multiline source-composition contract.
CjguiInternalRendererStatus cjgui_internal_renderer_accept_pointer_presentation_commit(
    uint64_t session, uint64_t window, uint64_t composition, uint64_t oldBinding,
    uint64_t nodeId, int64_t resourceId, uint32_t nodeKind, int64_t seq, int64_t ticket,
    int64_t context, int64_t version, int64_t mirror, int64_t sourceRevision,
    int64_t anchorByte, int64_t focusByte);
// Allows this prepared projection to publish while its own original keys wait.
// The projection itself never installs a selection or authorizes input.
CjguiInternalRendererStatus cjgui_internal_renderer_stage_pointer_presentation_projection(
    uint64_t session, uint64_t window, uint64_t composition, uint64_t oldBinding,
    uint64_t nodeId, int64_t resourceId, uint32_t nodeKind, int64_t seq, int64_t ticket,
    int64_t context, int64_t version, int64_t mirror, int64_t sourceRevision,
    int64_t anchorByte, int64_t focusByte, uint64_t terminalScene, uint64_t preparation,
    uint64_t baseScene, uint64_t scene);
CjguiInternalRendererStatus cjgui_internal_renderer_complete_pointer_presentation_commit(
    uint64_t session, uint64_t window, uint64_t composition, uint64_t oldBinding,
    uint64_t nodeId, int64_t resourceId, uint32_t nodeKind, int64_t seq, int64_t ticket,
    int64_t context, int64_t version, int64_t mirror, int64_t sourceRevision,
    int64_t anchorByte, int64_t focusByte, const CjguiInternalSelectionTransferReceipt *receipt,
    int64_t installedOwnerRevision);
CjguiInternalRendererStatus cjgui_internal_renderer_refuse_pointer_presentation_commit(
    uint64_t session, uint64_t window, uint64_t composition, uint64_t oldBinding,
    uint64_t nodeId, int64_t resourceId, uint32_t nodeKind);
// Same installed receipt plus the common owner's adopted choice. This only
// publishes metadata; it does not satisfy a paint obligation or run providers.
CjguiInternalRendererStatus cjgui_internal_renderer_publish_installed_selection_owner(
    uint64_t session, uint64_t generation, uint64_t window, uint64_t context,
    const CjguiInternalSelectionTransferReceipt *receipt, int64_t ownerVersion, int64_t ownerRevision);
#endif
CjguiInternalRendererStatus cjgui_internal_renderer_stage_selection_paint_publication(
    uint64_t session, uint64_t transferId, uint64_t generation, uint64_t binding,
    int64_t ownerVersion, int64_t ownerRevision, uint64_t sceneVersion);

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_restore_a(
    uint64_t session, uint64_t transferId);
// Replay retained original AppKit input only after the caller has published
// ABORTED following successful A readback.
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_replay_input(
    uint64_t session, uint64_t transferId);
CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_discard_capsule(
    uint64_t session, uint64_t transferId);

// Arm a source basis candidate before any native installation. Native copies
// the complete candidate and does not activate it from text equality alone.
CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_arm(
    uint64_t session, const CjguiInternalInstalledRangeCandidate *candidate);
// Read only a receipt produced by an actual successful proxy install/readback.
CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_receipt(
    uint64_t session, uint64_t nonce, CjguiInternalInstalledRangeReceipt *outReceipt);
// Read back the currently active source adapter after all local edits are
// ACKed. This is a pure provenance snapshot for selection transfer; it does
// not arm, activate, or authorize input.
CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_active_receipt(
    uint64_t session, uint64_t nonce, CjguiInternalInstalledRangeReceipt *outReceipt);
// Pure Mac capture-currentness plus resident-receipt observation; no renewal.
CjguiInternalRendererStatus cjgui_internal_renderer_unchanged_capture_receipt(
    uint64_t session, uint64_t nonce, uint64_t acceptedScene, uint64_t gesture,
    uint64_t nodeId, int64_t resourceId, uint64_t captureBinding,
    CjguiInternalInstalledRangeReceipt *outReceipt);
// Activate only the exact provisional receipt after the owner postcheck.
CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_activate(
    uint64_t session, uint64_t nonce, uint64_t proxyGeneration, uint64_t selectionRevision);
CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_cancel(
    uint64_t session, uint64_t nonce);
// Stage a different native declaration as the next source-range owner. The
// expected identity is the currently published presentation declaration;
// candidate bytes and source identity are frozen independently until the
// actual proxy receipt is confirmed.
CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_arm(
    uint64_t session, const CjguiInternalInstalledRangeCandidate *candidate,
    uint64_t expectedBindingEpoch, uint64_t expectedNodeId,
    int64_t expectedResourceId, uint32_t expectedNodeKind);
// Refresh the provisional receipt only after the owner accepted and read back
// a real source selection. This does not create an installation receipt.
CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_confirm_selection(
    uint64_t session, uint64_t nonce, uint32_t selectionStart16, uint32_t selectionEnd16);
CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_activate(
    uint64_t session, uint64_t nonce, uint64_t proxyGeneration,
    uint64_t selectionRevision);
CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_finish(
    uint64_t session, uint64_t nonce);
CjguiInternalRendererStatus cjgui_internal_renderer_source_handoff_cancel(
    uint64_t session, uint64_t nonce);
// Claim at most once the sideband belonging to the exact most-recently pumped
// kind-51 queue object. Out pointers remain valid until ACK/release/close.
CjguiInternalRendererStatus cjgui_internal_renderer_claim_last_pumped_range(
    uint64_t session, uint64_t nodeId, int64_t resourceId, uint64_t bindingEpoch,
    uint64_t sceneVersion, CjguiInternalInstalledRangeIntent *outIntent);
// Copy the three bodies for an already claimed sequence into caller-owned
// buffers. Capacities must exactly match the lengths returned by claim.
CjguiInternalRendererStatus cjgui_internal_renderer_copy_claimed_range_bytes(
    uint64_t session, uint64_t seq,
    uint8_t *preBody, uint32_t preBodyCapacity,
    uint8_t *replacement, uint32_t replacementCapacity,
    uint8_t *postBody, uint32_t postBodyCapacity);
CjguiInternalRendererStatus cjgui_internal_renderer_ack_installed_range(
    uint64_t session, const CjguiInternalInstalledRangeIntent *intent,
    uint32_t accepted, int64_t receiptVersionAfter);
CjguiInternalRendererStatus cjgui_internal_renderer_release_installed_range(
    uint64_t session, uint64_t windowInstanceToken, uint64_t bindingEpoch);

// Private macOS diagnostic sideband; zero means unknown. pumpPath is set only
// on a successful event return: 1 main-thread direct, 2 READY before request,
// 3 READY after request/progress. It is not the input-origin field.
typedef struct CjguiInternalInputTrace {
    uint64_t rawId, receivedNs, dequeueSerial, origin, dequeueNs, sourceSession, sourceGeneration, pumpPath;
} CjguiInternalInputTrace;
_Static_assert(sizeof(CjguiInternalInputTrace) == 64,
               "CjguiInternalInputTrace private sideband layout drifted");
CjguiInternalRendererStatus cjgui_internal_renderer_pump_event_with_input_trace(
    uint64_t session, uint32_t timeoutMs, CjguiInternalRendererEvent *outEvent,
    uint64_t *outIdleWaitNs, CjguiInternalInputTrace *outTrace);

CjguiInternalRendererStatus
cjgui_internal_renderer_pump_event_measured(uint64_t session, uint32_t timeoutMs,
    CjguiInternalRendererEvent *outEvent, uint64_t *outIdleWaitNs);

// Only a READY actual event owns input removed from the FIFO. Pending is an
// acquisition request, and READY NONE is a terminal without an event. The
// main-thread Present seam separately checks the FIFO and exact B dependency.
uint32_t cjgui_internal_renderer_owner_pump_has_unconsumed_input(uint64_t session);

// Records that the same pending acquisition request is holding a demanded
// refresh. Its eventual empty completion enters the existing global work
// revision/shared-wait wake exactly once. Idle polls do not record demand.
// Atomic refresh-gate claim: 0 open, 1 pending acquisition (demand recorded
// when demanded), 2 ready real event, 3 ready empty completion. The query and
// demand record share one ticket lock so a publication cannot add a second
// wake for the same completion.
uint32_t cjgui_internal_renderer_owner_pump_claim_refresh_demand(uint64_t session,
                                                                uint32_t demanded);

CjguiInternalRendererStatus
cjgui_internal_renderer_pump_event(uint64_t session,
                                   uint32_t timeoutMs,
                                   CjguiInternalRendererEvent *outEvent);
CjguiInternalRendererStatus
cjgui_internal_renderer_pumped_pointer_geometry(uint64_t session,
    CjguiInternalRendererPointerEventGeometry *outGeometry);

// Moves native first-responder state to an already committed composable node
// without enqueuing an interaction. The caller supplies only Cangjie node
// identity; this function has no business-action behavior.
CjguiInternalRendererStatus
cjgui_internal_renderer_focus_composable_node(uint64_t session, uint64_t nodeId);

// macOS ordinary editor selection on an exact accepted node and body.
// Positions are UTF-16. Success means the proxy read back the requested range.
CjguiInternalRendererStatus
cjgui_internal_renderer_locate_composable_multiline(uint64_t session, uint64_t nodeId,
    int64_t resourceId, uint64_t sceneVersion, const char *expectedValue, uint64_t expectedBytes,
    uint32_t selectionStart, uint32_t selectionEnd);

// Restores a UTF-16 selection only on the already focused, committed text node
// and exact current owner value. Returns the composed-character-safe range
// actually installed in the input proxy; it never changes focus or text.
CjguiInternalRendererStatus
cjgui_internal_renderer_restore_composable_selection(uint64_t session, uint64_t nodeId,
                                                     int64_t resourceId, uint32_t nodeKind,
                                                     uint64_t sceneVersion, const char *expectedValue,
                                                     uint32_t selectionStart, uint32_t selectionEnd,
                                                     uint32_t *outSelectionStart, uint32_t *outSelectionEnd);

#if defined(__APPLE__)
// The macOS page return paths preserve the target document's reading viewport.
// The first installs an explicit opening selection. The second restores a
// page bookmark on a proxy that already received focus.
CjguiInternalRendererStatus
cjgui_internal_renderer_restore_composable_multiline(uint64_t session, uint64_t nodeId,
    int64_t resourceId, uint64_t sceneVersion, const char *expectedValue, uint64_t expectedBytes,
    uint32_t selectionStart, uint32_t selectionEnd);
CjguiInternalRendererStatus
cjgui_internal_renderer_restore_composable_page_selection(uint64_t session, uint64_t nodeId,
    int64_t resourceId, uint32_t nodeKind, uint64_t sceneVersion, const char *expectedValue,
    uint32_t selectionStart, uint32_t selectionEnd, uint32_t *outSelectionStart, uint32_t *outSelectionEnd);
#endif

// Windows ordinary-restore paint observation, frozen by the same dispatcher
// command. facts[10]: request, command, renderer generation, native binding,
// scene, node, resource, kind, ordered UTF-16 start/end. This is NOT a transfer
// or source-install receipt. Outputs are published only on exact success.
CjguiInternalRendererStatus
cjgui_internal_renderer_restore_composable_selection_paint_result(uint64_t session,
    uint64_t nodeId, int64_t resourceId, uint32_t nodeKind, uint64_t sceneVersion,
    const char *expectedValue, uint32_t selectionStart, uint32_t selectionEnd,
    uint64_t bindingEpoch, uint64_t requestId, uint64_t *outFacts);

// Source-only atomic focus/selection installation for an already bound owner.
// Requires the exact live owner-issued install gate, accepted scene and value;
// at most 64KiB proxy checkpoint. Failure restores proxy/resources; a main-queue
// deadline deferral performs no mutation and does not consume an attempt.
CjguiInternalRendererStatus cjgui_internal_renderer_install_owned_source_selection(
    uint64_t session, uint64_t nodeId, int64_t resourceId, uint64_t sceneVersion,
    uint64_t bindingEpoch, uint64_t requestId, uint64_t deadlineNs,
    const char *expectedValue, uint32_t selectionStart, uint32_t selectionEnd,
    uint32_t *outSelectionStart, uint32_t *outSelectionEnd, uint8_t *outDeferred);

// REANCHOR: keep a live session-owned marked composition on this node while the
// surrounding projection moves to a new owner version. `newBaseText` is the new
// proxy text WITHOUT the preedit; the preedit replaces
// [replacementStart16, replacementStart16 + replacementLength16) of it. On
// success the marked run and its inner selection are preserved (or reinstalled,
// reported through `outMechanism`: 1=preserved, 2=reinstalled) and the actual
// proxy state is read back before this call reports OK. On any identity, state
// or readback mismatch it returns a failure WITHOUT modifying the proxy, so the
// caller can fall back to cancelling the composition. With
// `replacementStart16 == UINT32_MAX` the replacement range is inferred from the
// proxy: the text before the marked run must survive verbatim at the front of
// `newBaseText`, and the preedit is installed at that same offset.
CjguiInternalRendererStatus
cjgui_internal_renderer_reanchor_composition(uint64_t session, uint64_t nodeId,
                                             int64_t resourceId, uint32_t nodeKind,
                                             uint64_t sceneVersion, const char *newBaseText,
                                             uint32_t replacementStart16, uint32_t replacementLength16,
                                             uint32_t *outMechanism,
                                             uint32_t *outMarkedStart16, uint32_t *outMarkedLength16,
                                             uint32_t *outInnerStart16, uint32_t *outInnerEnd16);

// REANCHOR: arm one reanchor request for the NEXT accepted scene of this exact
// node, so the accept path preserves the live marked composition instead of
// cancelling it when the owner value advanced. `baseText == NULL` clears the
// pending request. Arming changes neither proxy nor owner state; it only records
// intent, and the install still has to succeed and read back at the accept.
CjguiInternalRendererStatus
cjgui_internal_renderer_arm_composition_reanchor(uint64_t session, uint64_t nodeId,
                                                 int64_t resourceId, uint32_t nodeKind,
                                                 const char *baseText,
                                                 uint32_t replacementStart16,
                                                 uint32_t replacementLength16);

// Read the active proxy's CURRENT UTF-16 selection under the same committed
// text identity. A queued selection notification is only current if it still
// equals this proxy state when Cangjie consumes it.
CjguiInternalRendererStatus
cjgui_internal_renderer_read_composable_selection(uint64_t session, uint64_t nodeId,
                                                  int64_t resourceId, uint32_t nodeKind,
                                                  uint64_t sceneVersion, const char *expectedValue,
                                                  uint32_t *outSelectionStart, uint32_t *outSelectionEnd);

// Internal session-bound cancellation for a Cangjie-owned pointer revocation
// such as an accepted external owner write or modal transition. The Cangjie
// window emits the corresponding owner-visible POINTER_CANCEL separately.
CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composable_pointer_capture(uint64_t session);

// Cancel only the native gesture that Cangjie actually revoked. A queued
// terminal for an older capture cannot clear a newer press on the same window.
CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composable_pointer_capture_epoch(uint64_t session,
                                                                 uint64_t gestureEpoch);
// OHOS full-key variant. macOS supplies a no-op implementation for the
// unrelated backend; it never treats a zero field as a wildcard.
CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composable_pointer_capture_gesture_key(
    uint64_t session, uint64_t appInstance, uint64_t componentInstance,
    uint64_t surfaceGeneration, int64_t pointerId, uint64_t gestureEpoch);

// configureSharedOperation(session, visibleRecordCount) installs a
// text-and-input overlay above the existing Metal surface. This is the
// currently projected viewport, not the application-list length. Title
// strings are copied by the C side; callers retain ownership of the passed C
// strings. The renderer intentionally draws at most eight rows, while the
// Cangjie truth owner may contain more records.
CjguiInternalRendererStatus
cjgui_internal_renderer_configure_shared_operation(uint64_t session,
                                                    uint32_t visibleRecordCount);

// setSharedOperationTitle copies one UTF-8 title into the overlay. Index must
// be smaller than the configured visible-record count.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_operation_title(uint64_t session,
                                                    uint32_t recordIndex,
                                                    const char *title);

// setSharedOperationState updates the visible selection, marks and version.
// It never mutates application data and stores no Cangjie pointer.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_operation_state(
    uint64_t session,
    const CjguiInternalRendererSharedOperationState *state);

// Shared-editing form projection. The visible form is self-drawn; an
// off-canvas AppKit text-input proxy supplies IME, selection, paste and
// deletion services only. It enqueues intents, while Cangjie owns every
// applied/draft/validation value and pushes a new projection after each pump.
CjguiInternalRendererStatus
cjgui_internal_renderer_configure_shared_form(uint64_t session, uint32_t fieldCount);

// Generic collection + detail composition. `visibleRecordCount` is only a
// renderer viewport (<= 8), never an application collection limit.
CjguiInternalRendererStatus
cjgui_internal_renderer_configure_shared_collection_form(
    uint64_t session, uint32_t fieldCount, uint32_t visibleRecordCount);

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_collection_row(
    uint64_t session, uint32_t rowIndex, const char *title, uint8_t isSelected,
    uint32_t viewportStart, uint32_t totalRecordCount);

// Copies the Cangjie-owned filter projection into the self-drawn query field.
// The native view may emit an intent while the user types, but does not retain
// it as application state across the next Cangjie projection.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_collection_filter(uint64_t session,
                                                      const char *filterText);

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_form_field(
    uint64_t session, uint32_t fieldIndex, const char *label, const char *draftText,
    const char *validationError, uint32_t editorKind, uint8_t isFocused,
    uint32_t selectionStart, uint32_t selectionEnd);

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_form_status(uint64_t session, const char *status);

// Returns a borrowed UTF-8 string valid until the next form interaction or
// form update for this session. It is consumed immediately inside the
// internal Cangjie bridge and is never part of a public API.
const char *cjgui_internal_renderer_form_event_text(uint64_t session);
int32_t cjgui_internal_renderer_visual_text_drag_cross_fragment(uint64_t session);

// Borrowed until the next event pump for this session. It contains the
// declared format for a copy/paste/drop event and is empty for other events.
const char *cjgui_internal_renderer_data_transfer_event_format(uint64_t session);
const char *cjgui_internal_renderer_data_transfer_event_source_kind(uint64_t session);
const char *cjgui_internal_renderer_data_transfer_event_source_identity(uint64_t session);
int64_t cjgui_internal_renderer_data_transfer_event_source_id(uint64_t session);
int64_t cjgui_internal_renderer_data_transfer_event_expected_owner_version(uint64_t session);
uint64_t cjgui_internal_renderer_data_transfer_event_delivery_ordinal(uint64_t session);
uint32_t cjgui_internal_renderer_data_transfer_event_binary_size(uint64_t session, uint64_t eventId);
CjguiInternalRendererStatus cjgui_internal_renderer_copy_data_transfer_event_binary(
    uint64_t session, uint64_t eventId, uint8_t *outBytes, uint32_t capacity);

#ifdef CJGUI_INTERNAL_TESTING
// Test-only normal-pasteboard exercises. They conditionally restore the
// saved pasteboard and still call the production bounded helpers.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_copy(uint64_t session, uint64_t sourceNodeId);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_paste(uint64_t session, uint64_t targetNodeId,
                                                             const char *externalPayload);
// Drives the production destination callbacks with a test-owned dragging
// info/pasteboard. It proves target callback -> FIFO boundaries only, never
// cross-window AppKit dispatch.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_drop(uint64_t session, uint64_t targetNodeId,
                                                            const char *externalPayload);
// Drives the production mouse-down/mouse-dragged source path and reports
// hit/press/threshold/dragging-session bits (1/2/4/8). It does not fabricate
// a target drop or expose an AppKit object to framework consumers.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_trace_composable_data_transfer_drag(
    uint64_t session, float sourceX, float sourceY, float dragX, float dragY, uint32_t *outTrace);
// Enters the first declared target through the production hover helper. The
// paired cancel helper below then calls the production draggingExited method.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_hover_target(uint64_t session);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_hover_cleared(uint64_t session);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_cancel(uint64_t session);

// Test-only transfer-retention observability. All byte values are bounded
// UTF-8 copies already owned by the normal native scene/FIFO: these are not
// allocator totals or application-domain payload retention. `read`/`parse`
// are cumulative callback observations with a largest single payload; source,
// accepted and candidate report current/peak declaration copies; FIFO reports
// only copy/paste/drop events (not unrelated pointer input).
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_data_transfer_stats(
    uint64_t session,
    uint64_t *outReadCount, uint64_t *outReadBytes, uint64_t *outReadPeakBytes,
    uint64_t *outParseCount, uint64_t *outParseBytes, uint64_t *outParsePeakBytes,
    uint64_t *outSourceWriteCount, uint64_t *outSourceWriteBytes, uint64_t *outSourceWritePeakBytes,
    uint64_t *outSourceCurrentBytes, uint64_t *outSourcePeakBytes,
    uint64_t *outAcceptedCurrentBytes, uint64_t *outAcceptedPeakBytes,
    uint64_t *outCandidateCurrentBytes, uint64_t *outCandidatePeakBytes,
    uint32_t *outFifoCurrentEvents, uint32_t *outFifoPeakEvents,
    uint64_t *outFifoCurrentBytes, uint64_t *outFifoPeakBytes);
#endif

// requestClose(session) -> status. Marks close requested and closes the
// window. Does not destroy the session.
CjguiInternalRendererStatus
cjgui_internal_renderer_request_close(uint64_t session);

// destroy(session) -> status. Tears down view/window resources and frees the
// session slot. Double destroy returns CJGUI_INTERNAL_RENDERER_INVALID_SESSION.
CjguiInternalRendererStatus
cjgui_internal_renderer_destroy(uint64_t session);

// Internal application exit: pure per-session preflight records generation;
// the batch rechecks every member and commits all logical closes on main
// before any AppKit close notification. Arrays are borrowed for this call.
CjguiInternalRendererStatus
cjgui_internal_renderer_exit_preflight(uint64_t session, uint64_t *generation);
CjguiInternalRendererStatus
cjgui_internal_renderer_exit_commit(const uint64_t *sessions, const uint64_t *generations,
                                     uint32_t count);

#ifdef CJGUI_INTERNAL_TESTING
CjguiInternalRendererStatus
cjgui_internal_renderer_test_arm_exit_close_reentry(uint64_t first, uint64_t sibling,
                                                    uint32_t siblingNodeIndex);
CjguiInternalRendererStatus
cjgui_internal_renderer_test_read_exit_close_reentry(uint32_t *observed, uint32_t *allTerminal,
                                                      uint32_t *accepted);
#endif

// occupiedSessionCount() -> number of currently occupied session slots.
uint32_t cjgui_internal_renderer_occupied_session_count(void);

// Distinct owner-edit settlement: never relaxes navigation's zero-write rule.
CjguiInternalRendererStatus cjgui_internal_renderer_mark_caret_edit_applied(
    uint64_t session, uint64_t generation, uint64_t sequence, uint64_t previous,
    int64_t beforeVersion, int64_t afterVersion, uint64_t contextEpoch, uint64_t windowToken);

// Internal acceptance receipt for stationary pointer residence.
CjguiInternalRendererStatus cjgui_internal_renderer_ack_drag_edge_viewport(
    uint64_t session, uint64_t gesture, uint64_t node, int64_t resource,
    uint64_t binding, uint64_t identity, int64_t requestGeneration,
    int64_t requested, int64_t accepted, uint64_t scene, uint32_t phase);

// Private: retire this still-unpresented request only for the original admitted
// UPDATE whose real edge resolver proves the opposite direction. Scalars are
// copied before main dispatch; no native object or new Event POD is exposed.
CjguiInternalRendererStatus cjgui_internal_renderer_retire_reversed_drag_edge_request(
    uint64_t session, uint64_t gesture, uint64_t node, int64_t resource,
    uint64_t binding, uint64_t identity, int64_t requestGeneration,
    int64_t requested, int64_t accepted, uint64_t scene,
    uint64_t pointerGeneration, uint64_t pointerSequence, double pointX, double pointY);

// Private, candidate-scoped continuation for a captured text drag whose
// original rendered fragment is being windowed out. The offer contains only
// copied numeric identities; native freezes the accepted focus node's exact
// semantic key/value and compares them against the staged successor scene.
// It never retargets queued input. Complete is called only after Cangjie has
// accepted the candidate and revalidated its owner/source proof.
typedef struct CjguiInternalPointerCaptureContinuationOffer {
    uint64_t gestureEpoch;
    uint64_t sessionGeneration;
    uint64_t windowInstanceToken;
    uint64_t coordinateGeneration;
    uint64_t originNodeId;
    int64_t originResourceId;
    uint32_t originNodeKind;
    uint64_t originProjectionVersion;
    uint64_t candidateSceneVersion;
    uint64_t viewportNodeId;
    int64_t viewportResourceId;
    uint32_t viewportNodeKind;
    uint64_t viewportBindingEpoch;
    uint64_t viewportIdentity;
    int64_t requestGeneration;
    int64_t requestedOffset;
    int64_t acceptedOffset;
    uint64_t selectionTransferId;
    uint64_t selectionReceiptSceneVersion;
    uint64_t selectionBindingEpoch;
    uint64_t proxyGeneration;
    uint64_t nativeSelectionRevision;
    int64_t ownerVersion;
    int64_t ownerRevision;
    uint64_t focusNodeId;
    int64_t focusResourceId;
    uint32_t focusNodeKind;
    int64_t focusSemanticIncarnation;
} CjguiInternalPointerCaptureContinuationOffer;
CjguiInternalRendererStatus cjgui_internal_renderer_offer_pointer_capture_continuation(
    uint64_t session, const CjguiInternalPointerCaptureContinuationOffer *offer);
CjguiInternalRendererStatus cjgui_internal_renderer_complete_pointer_capture_continuation(
    uint64_t session, uint64_t gestureEpoch, uint64_t candidateSceneVersion,
    uint64_t selectionTransferId, int64_t ownerVersion, int64_t ownerRevision);
CjguiInternalRendererStatus cjgui_internal_renderer_discard_pointer_capture_continuation(
    uint64_t session, uint64_t gestureEpoch, uint64_t candidateSceneVersion);

// Internal owner-budget retirement continuation; quota unchanged.
CjguiInternalRendererStatus cjgui_internal_renderer_window_state(uint64_t session, uint64_t *words);
CjguiInternalRendererStatus cjgui_internal_renderer_request_full_screen(uint64_t session, uint32_t enabled);
CjguiInternalRendererStatus cjgui_internal_renderer_drain_composable_retirement(
    uint64_t session, uint64_t ownerDeadline, uint8_t *outMayBegin);

#ifdef __cplusplus
}
#endif

#endif // CJGUI_INTERNAL_RENDERER_H
