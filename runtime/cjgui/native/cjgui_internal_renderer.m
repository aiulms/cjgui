// runtime/cjgui/native/cjgui_internal_renderer.m
//
// Runtime-owned internal renderer sidecar. This is the SINGLE real
// Objective-C / Metal renderer implementation for the project. The macOS
// smoke (labs/macos_bridge_smoke) is migrated to consume this via a thin
// cjgui_app_run() shim; it no longer carries a second renderer copy.
//
// INTERNAL / UNSTABLE. Not a public C ABI.

#if !defined(CJGUI_MACOS_SEPARATE_NATIVE_MODULES) && __INCLUDE_LEVEL__ > 0
// Some existing white-box fixtures include this implementation while
// deliberately keeping the production feature flags.
#define CJGUI_MACOS_DIRECT_RENDERER_FIXTURE 1
#endif

#import "cjgui_internal_renderer.h"
#import "cjgui_async_multiline_measure.h"
#import "cjgui_macos_native_private.h"
#import "cjgui_macos_image_domain.h"
#import "cjgui_macos_accessibility_state.h"
#import "cjgui_macos_text_tiles.h"
#import "cjgui_macos_textkit_layout.h"
#import "cjgui_macos_text_work.h"
#define CJGUI_FONT_RESOURCE_IMPLEMENTATION 1
#import "cjgui_composable_font_snapshot.h"

#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_text_tiles.m"
#import "cjgui_macos_textkit_layout.m"
#endif

#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>

/// 50ms is the distance curve's reference step, not a guarantee of20Hz wake/acceptance.
/// The bounded demand integrates real elapsed time when those opportunities are late.
static uint64_t CjguiDragEdgeScrollPeriodMicros(void) {
    const char *value = getenv("CJGUI_DRAG_EDGE_PERIOD_MS");
    if (value) {
        long parsed = strtol(value, NULL, 10);
        if (parsed > 0 && parsed <= 1000) return (uint64_t)parsed * 1000ull;
    }
    return 50000ull;
}

#define CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE 1u
#define CJGUI_DRAG_EDGE_SOURCE_TEXT_DRAG 2u

#import <MetalKit/MetalKit.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/CADisplayLink.h>
#import <mach/mach_time.h>
#import <mach/mach.h>
#import <mach/thread_info.h>
#import <mach/mach_vm.h>
#if defined(__arm64__)
#import <mach/arm/thread_status.h>
#elif defined(__x86_64__)
#import <mach/i386/thread_status.h>
#endif
#import <objc/runtime.h>
#import <simd/simd.h>
#include <dlfcn.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include <math.h>
#include <sys/resource.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <time.h>
#include <pthread.h>

#import "cjgui_macos_vector_geometry.h"
#import "cjgui_macos_scene_geometry.h"
#import "cjgui_macos_text_style_wire.h"
#import "cjgui_macos_window_placement.h"
#import "cjgui_macos_pasteboard.h"
#import "cjgui_macos_selection_geometry.h"
#import "cjgui_macos_system_menu.h"
#import "cjgui_macos_text_input_transactions.h"
#import "cjgui_macos_image_transfer_codec.h"
#import "cjgui_macos_frame_cadence.h"
#import "cjgui_macos_presented_scene.h"
#import "cjgui_macos_session_snapshots.h"
#import "cjgui_macos_frame_pipelines.h"
#import "cjgui_macos_interaction_queue.h"
#import "cjgui_macos_selection_transfer_ledger.h"
#import "cjgui_macos_drawable_owner.h"
#import "cjgui_macos_input_observations.h"
#import "cjgui_macos_file_transfer.h"

#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_vector_geometry.m"
#import "cjgui_macos_scene_geometry.m"
#import "cjgui_macos_text_style_wire.m"
#import "cjgui_macos_window_placement.m"
#import "cjgui_macos_pasteboard.m"
#import "cjgui_macos_selection_geometry.m"
#import "cjgui_macos_system_menu.m"
#import "cjgui_macos_text_input_transactions.m"
#import "cjgui_macos_image_transfer_codec.m"
#import "cjgui_macos_frame_cadence.m"
#import "cjgui_macos_session_snapshots.m"
#import "cjgui_macos_frame_pipelines.m"
#import "cjgui_macos_interaction_queue.m"
#import "cjgui_macos_selection_transfer_ledger.m"
#import "cjgui_macos_drawable_owner.m"
#import "cjgui_macos_input_observations.m"
#import "cjgui_macos_presented_scene.m"
#import "cjgui_macos_file_transfer.m"
#endif

// ---- helpers reused by both runtime probe and smoke shim ----

static const NSTimeInterval kCjguiPumpTimeoutMaxSeconds = 0.016; // 16 ms bound
@class CJGuiInternalSession;
CJGUI_MACOS_NATIVE_PRIVATE void CjguiBumpCoordinateLifetimeForIdentity(uint64_t sessionToken,uint64_t sessionGeneration);
static void CjguiBumpCoordinateLifetimeForSession(CJGuiInternalSession *session);
CJGUI_MACOS_NATIVE_PRIVATE void CjguiInvalidateCoordinateLifetimeForIdentity(uint64_t sessionToken,uint64_t sessionGeneration);

// The caretaker clock is required by the normal renderer. Keep it separate
// from the TESTING-only interval probes below, whose production call sites
// deliberately compile to zero to avoid reads in hot drawing paths.
static uint64_t CjguiCaretBlinkClockMicros(void) {
    static mach_timebase_info_data_t timebase;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ mach_timebase_info(&timebase); });
    uint64_t ticks = mach_continuous_time();
    // Convert before dividing to microseconds. Dividing ticks by 1000 first
    // quantized the clock in timebase.numer/denom-sized steps (41 us here),
    // hiding the actual bracket width of cross-clock test observations.
    return (uint64_t)(((__uint128_t)ticks * timebase.numer) /
                      ((__uint128_t)MAX((uint32_t)1, timebase.denom) * 1000u));
}

#import "cjgui_macos_owner_trace.h"
#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_owner_trace.m"
#endif

#ifdef CJGUI_OWNER_PUMP_TESTING
// Test-only observation that the owner reached the real cond wait seam.
static _Atomic(uint64_t) gCjguiOwnerPumpTestWaitEntries = 0;
static void CjguiOwnerPumpTestWaitEntryPoint(void) {
    atomic_fetch_add_explicit(&gCjguiOwnerPumpTestWaitEntries, 1, memory_order_acq_rel);
}
#endif

#ifdef CJGUI_INTERNAL_TESTING
static uint64_t CjguiMonotonicMicros(void) {
    return CjguiCaretBlinkClockMicros();
}
#else
// Interval probes are TESTING-only. Keep their call sites compile-time inert
// in the exported renderer rather than adding clock reads to production draw.
#define CjguiMonotonicMicros() 0ULL
#endif

// Pure arithmetic, no clock: the production workload counters (raster/upload
// counts and bytes) accumulate through this in every build, so it must NOT
// live behind CJGUI_INTERNAL_TESTING like the interval probes do.
static uint64_t CjguiSaturatingAddU64(uint64_t value, uint64_t delta) {
    return delta > UINT64_MAX - value ? UINT64_MAX : value + delta;
}

// Normal-build diagnostics clock. Call sites guard this read with the owning
// session's explicit timing switch; it is intentionally independent of caret,
// animation and scroll scheduling clocks.
CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiDiagnosticMonotonicNanoseconds(void) {
    static mach_timebase_info_data_t timebase;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ mach_timebase_info(&timebase); });
    uint64_t ticks = mach_continuous_time();
    return (uint64_t)(((__uint128_t)ticks * timebase.numer) /
                      ((__uint128_t)MAX((uint32_t)1, timebase.denom)));
}


@class CJGuiInternalComposableSceneNode;

// Apple documents a 4 KiB upper bound for setVertexBytes. This renderer uses
// it only for short-lived shape data, so split consecutive shape commands at
// that byte boundary rather than retaining a Metal buffer across frames. A
// triangle batches must remain whole to preserve painter ordering. Ordinary
// rectangles contribute six vertices; bounded vector geometry may contribute
// more but still splits only at complete-triangle boundaries.
enum {
    CJGUI_INTERNAL_METAL_SET_VERTEX_BYTES_CAPACITY = 4 * 1024,
};

#import "cjgui_macos_metal_view.h"
#import "cjgui_macos_effect_resources.h"
#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_effect_resources.m"
#endif

typedef struct CJGuiInternalMetalTextureVertex {
    vector_float2 position;
    vector_float2 texCoord;
    vector_float2 scenePoint;
    // Unrotated node-local position. Rotation moves scenePoint/position only,
    // so the node-rounded-corner test keeps turning with the node while the
    // ancestor clip chain still sees the real scene position.
    vector_float2 localPoint;
    vector_float4 clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY];
    vector_float4 clipRadii;
    vector_float4 clipCount;
    vector_float4 nodeRect;
    float nodeCornerRadius;
    // Per-draw alpha multiplier applied to the sampled texel. Text glyph
    // textures are rasterized with an opaque colour so a dynamic opacity
    // animation changes this multiplier, not the cached texture; image quads
    // pass 1.0 and keep their texel alpha untouched.
    float paintAlpha;
    // Monochrome image tint (r, g, b, a). (1, 1, 1, 1) leaves the texel
    // untouched; image nodes pass their declared tint, every other texture
    // pass (text glyphs included) stays white. The source asset must be a
    // transparent monochrome glyph, or the tint also colours its background.
    vector_float4 tint;
} CJGuiInternalMetalTextureVertex;

@class CJGuiInternalComposableEffectTarget;

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiEncodeComposableNodes(id view, id<MTLRenderCommandEncoder> encoder, CGSize drawableSize);

static uint8_t CjguiColorChannelToByte(double value) {
    if (value <= 0.0) return 0;
    if (value >= 1.0) return 255;
    return (uint8_t)(value * 255.0 + 0.5);
}

static BOOL CjguiColorByteMatches(uint8_t actual, uint8_t expected) {
    const int tolerance = 3;
    int delta = (int)actual - (int)expected;
    if (delta < 0) delta = -delta;
    return delta <= tolerance;
}

// ---- Metal view ----


#ifdef CJGUI_INTERNAL_TESTING
// Detailed glyph dumps are useful only when diagnosing text geometry. Keep
// default probe stderr scalar-friendly so concurrent runner output cannot
// corrupt performance samples. The opt-in is process-scoped and test-only.
static BOOL CjguiTestVerboseGlyphDiagnosticsEnabled(void) {
    return [NSProcessInfo.processInfo.environment[@"CJGUI_INTERNAL_VERBOSE_GLYPH_DIAGNOSTICS"] boolValue];
}
static BOOL CjguiTestTileCostDiagnosticsEnabled(void) {
    return [NSProcessInfo.processInfo.environment[@"CJGUI_INTERNAL_TRACE_TILE_COST"] boolValue];
}

static void CjguiRecordTextWork(CJGuiInternalMetalView *metalView,
                                uint64_t projectionVersion,
                                uint64_t contentUtf8Bytes,
                                CjguiInternalTextWorkReason reason) {
    if (!metalView) return;
    if (reason >= CjguiInternalTextWorkReasonCount) reason = CjguiInternalTextWorkReasonUnknown;
    // Objective-C struct properties are returned by value. Mutate a local
    // copy, then assign it back, so attribution is retained across events.
    CjguiInternalTextWorkReasonCounters counters = metalView.testComposableTextWorkReasonCounters;
    counters.raster[reason] = CjguiSaturatingAddU64(counters.raster[reason], 1);
    counters.upload[reason] = CjguiSaturatingAddU64(counters.upload[reason], 1);
    metalView.testComposableTextWorkReasonCounters = counters;
    metalView.testComposableTextLastProjectionVersion = projectionVersion;
    metalView.testComposableTextLastContentUtf8Bytes = contentUtf8Bytes;
}

// The shared BGRA bitmap is the only CPU staging a text raster owns. Bump on
// allocation and drop on every exit so `current` honestly returns to zero;
// `peak` records the high-water mark separately from Metal texture bytes.
static void CjguiAddTextCpuScratch(CJGuiInternalMetalView *metalView, uint64_t byteCount) {
    if (!metalView || byteCount == 0) return;
    metalView.testComposableTextCpuScratchCurrentBytes = CjguiSaturatingAddU64(
        metalView.testComposableTextCpuScratchCurrentBytes, byteCount);
    if (metalView.testComposableTextCpuScratchCurrentBytes > metalView.testComposableTextCpuScratchPeakBytes) {
        metalView.testComposableTextCpuScratchPeakBytes = metalView.testComposableTextCpuScratchCurrentBytes;
    }
}

static void CjguiDropTextCpuScratch(CJGuiInternalMetalView *metalView, uint64_t byteCount) {
    if (!metalView || byteCount == 0) return;
    if (metalView.testComposableTextCpuScratchCurrentBytes >= byteCount) {
        metalView.testComposableTextCpuScratchCurrentBytes -= byteCount;
    } else {
        metalView.testComposableTextCpuScratchCurrentBytes = 0;
    }
}
#else
__attribute__((unused)) static void CjguiAddTextCpuScratch(CJGuiInternalMetalView *metalView, uint64_t byteCount) { (void)metalView; (void)byteCount; }
__attribute__((unused)) static void CjguiDropTextCpuScratch(CJGuiInternalMetalView *metalView, uint64_t byteCount) { (void)metalView; (void)byteCount; }
#endif

#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_metal_view.m"
#endif

// ---- session context ----

@class CJGuiInternalSharedOperationOverlay;
@class CJGuiInternalSharedEditingFormOverlay;
@class CJGuiInternalComposableSceneOverlay;
@class CJGuiInternalDiagnosticOverlay;

// The declared-input-caret accessors live on CJGuiInternalComposableSceneOverlay
// whose @interface appears later in this file. Call sites earlier than that
// @interface (the prepared-text caret draw) reach them through this forward
// protocol instead of the not-yet-visible concrete type.
@protocol CjguiDeclaredInputCaretForward <NSObject>
@property(nonatomic, readonly) int64_t declaredInputCaretNodeId;
@property(nonatomic, readonly) NSRect declaredInputCaretRect;
@property(nonatomic, readonly) BOOL hasDeclaredInputCaret;
@end

// AppKit asks its first responder for this rectangle when positioning an IME
// candidate window. The actual editor surface is self-drawn by the overlay,
// so the normal NSTextView implementation would incorrectly return the
// deliberately off-canvas proxy frame.
@class CjguiButtonKeyInterpretation;
@class CjguiInstalledRangeState;
@class CjguiCaretInputSnapshot;
@class CJGuiInternalComposableInputHost;
@class CJGuiInternalComposableInputProxy;
@interface CJGuiInternalComposableInputHost : NSView <NSTextInputClient>
@property(nonatomic, weak) CJGuiInternalComposableSceneOverlay *composableOverlay;
@property(nonatomic, strong) NSTextInputContext *ownedInputContext;
@property(nonatomic, strong) CjguiButtonKeyInterpretation *buttonKeyInterpretation;
- (CJGuiInternalComposableInputProxy *)inputProxyForCurrentInterpretation;
@end

@class CjguiButtonKeyInterpretation;
// TextKit's attached viewport is private layout/input state. Pointer input
// belongs to the self-drawn overlay, even when a prepared viewport is large.
@interface CJGuiInternalTextInputScrollHost : NSScrollView
@end

@implementation CJGuiInternalTextInputScrollHost
- (NSView *)hitTest:(NSPoint)point { (void)point; return nil; }
@end

@class CjguiCaretInputSnapshot;
@class CjguiSourceCompositionCommit;
@class CjguiPresentationCompositionSource;
@interface CJGuiInternalComposableInputProxy : NSTextView
@property(nonatomic, strong) CjguiButtonKeyInterpretation *buttonKeyInterpretation;
- (BOOL)interpretInputEvent:(NSEvent *)event commandSource:(CjguiButtonKeyInterpretation *)source;
// Diagnostic-only association, set only while the existing trace flag is enabled.
@property(nonatomic, strong) NSEvent *keyDeliveryTraceEvent;
@property(nonatomic, weak) CJGuiInternalComposableSceneOverlay *composableOverlay;
// TextKit owns the platform composition, while the overlay retains only the
// committed projection. Keep the pre-composition adapter state long enough to
// make Escape/focus loss a genuine cancellation rather than an implicit
// commit of marked text.
@property(nonatomic, copy) NSString *compositionBaseString;
@property(nonatomic, assign) NSRange compositionBaseSelection;
// Kind-52 session composition state, snapshotted when the preedit starts on a
// node the window currently owns. Keeping the snapshot on the PROXY (not the
// overlay's active identity) makes the terminal and cancel phases survive the
// focus change that triggered them, so a cancel can never be silently dropped.
@property(nonatomic, assign) BOOL compositionSessionOwned;
@property(nonatomic, assign) uint64_t compositionSessionId;
@property(nonatomic, assign) uint64_t compositionSessionEpoch;
@property(nonatomic, weak) CjguiInstalledRangeState *compositionSourceBasis;
@property(nonatomic, strong) CjguiCaretInputSnapshot *compositionSourceBefore;
@property(nonatomic, strong) CjguiPresentationCompositionSource *presentationCompositionSource;
@property(nonatomic, assign) uint64_t compositionSourceChoiceEpoch;
@property(nonatomic, weak) CjguiSourceCompositionCommit *compositionPredecessor;
@property(nonatomic, assign) BOOL compositionSourceMutation;
@property(nonatomic, assign) NSRange compositionSourceMutationRange;
// The node identity the composition belongs to, captured when it started: a
// terminal (or a cancel caused by focus loss) is still addressed to the same
// node even though the overlay's active identity has already moved on.
@property(nonatomic, assign) uint64_t compositionSessionNodeId;
@property(nonatomic, assign) int64_t compositionSessionResourceId;
@property(nonatomic, assign) uint32_t compositionSessionNodeKind;
- (void)cancelMarkedText;
@end
@class CJGuiInternalSession;
@class CJGuiInternalComposableImageResourceDomain;
@class CjguiPreparedTextNodeLayout;
static CJGuiInternalSession *CjguiLookupSession(uint64_t token);
static BOOL CjguiWindowReduceTransparency(CJGuiInternalSession *session);

// Includes bounded document-id storage and both native/managed receipt metadata.
static const uint64_t kCjguiOwnerCommandMetadataBytes = 16384;
@class CJGuiInternalQueuedInteraction;
@class CjguiOwnerSelectionHandoff;
@class CjguiOriginalCommandKey;
static BOOL CjguiOwnerCommandSourceMatches(CJGuiInternalSession *,CJGuiInternalQueuedInteraction *);
static BOOL CjguiOwnerHandoffContainsReceipt(CjguiOwnerSelectionHandoff *,CjguiOwnerSelectionHandoff *);
static BOOL CjguiOwnerHandoffPresentationPending(CjguiOwnerSelectionHandoff *);
static BOOL CjguiOwnerHandoffHasPresentationSource(CjguiOwnerSelectionHandoff *);
static uint64_t CjguiFrameCallBegin(CJGuiInternalSession *ctx, uint32_t phase);
static void CjguiFrameCallEnd(CJGuiInternalSession *ctx, uint32_t phase, uint64_t span);

static void CjguiStampActualActivationPair(CJGuiInternalSession *session, NSUInteger firstIndex);

static BOOL CjguiEnqueueInteraction(CJGuiInternalSession *ctx, uint32_t kind,
                                    uint32_t recordIndex, NSString *text,
                                    uint32_t selectionStart, uint32_t selectionEnd);
static _Atomic(uint64_t) gCjguiObservedReduceMotionFact = 0;
static void CjguiOwnerPumpTicketNoteWork(CJGuiInternalSession *session);
static void CjguiDetachDeferredTextDraft(CJGuiInternalSession *session);
static void CjguiRetireFileChoice(CJGuiInternalSession *session);
static void CjguiPublishConsumedCommandSource(uint64_t session, CjguiInternalCommandSource source);
static BOOL CjguiEnqueueComposableInteraction(CJGuiInternalSession *session,
                                              uint32_t kind, uint32_t nodeIndex,
                                              NSString *text, NSRange selection);
static BOOL CjguiEnqueueComposablePointerInteraction(CJGuiInternalSession *session,
                                                     uint32_t kind,
                                                     CJGuiInternalComposableSceneNode *node,
                                                     NSPoint point);
static BOOL CjguiRefuseSourceSelectionInput(CJGuiInternalSession *session, NSString *intent);
static BOOL CjguiExternalReplacementRange(NSString *baseline, NSString *replacement,
                                          NSRange *outRemoved, NSRange *outInserted);

static BOOL CjguiEnqueueComposableCapturedPointerInteraction(CJGuiInternalSession *session,
                                                             uint32_t kind,
                                                             CJGuiInternalComposableSceneNode *node,
                                                             NSPoint point,
                                                             uint64_t gestureEpoch);
// One kind-52 composition phase against the node the session declaration
// names. Returns NO (and raises the queue-full notice) when the intent cannot
// enter the FIFO, so a terminal can never be reported as delivered when it was
// dropped.
static CJGuiInternalQueuedInteraction *CjguiEnqueueCompositionPhase(CJGuiInternalSession *session, uint32_t phase,
                                         uint32_t nodeIndex, NSString *text, NSRange inner,
                                         int64_t replacementStart, int64_t replacementLength,
                                         int64_t markedStart, int64_t markedLength,
                                         uint64_t compositionId, uint64_t bindingEpoch);
static void CjguiRebuildComposableCommandMenuForKeyWindow(void);
static CJGuiInternalSession *CjguiComposableCommandMenuKeySession(void);
static BOOL CjguiComposableActiveScopeDeclaresShortcut(CJGuiInternalSession *session, NSString *shortcut);
static NSString *CjguiComposableShortcutForEvent(NSEvent *event);
#ifdef CJGUI_INTERNAL_TESTING
static uint64_t gCjguiComposableCommandMenuRebuildCount;
#endif
static uint64_t CjguiComposableNodeIdAtIndex(CJGuiInternalSession *session, uint32_t nodeIndex);
static int64_t CjguiComposableNodeResourceIdAtIndex(CJGuiInternalSession *session, uint32_t nodeIndex);
static uint32_t CjguiComposableNodeKindAtIndex(CJGuiInternalSession *session, uint32_t nodeIndex);
static NSRange CjguiComposedSelection(NSString *text, NSUInteger start, NSUInteger end);
static NSArray<NSDictionary *> *CjguiEffectiveDeclaredSelectionDecorations(
    CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node);
static NSArray<NSValue *> *CjguiEffectiveTransferTextSelectionRects(
    CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node);
static NSRect CjguiEffectiveTransferTextCaretRect(
    CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node);
static BOOL CjguiBuildAcceptedTextSelectionGeometry(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node,
    CjguiPreparedTextNodeLayout *layout, NSTextView *proxy, NSRange selection,
    NSArray<NSValue *> **outRects, NSRect *outCaret, BOOL keepSourceCaret);

@interface CjguiInstalledRangeState : NSObject
@property(nonatomic, assign) CjguiInternalInstalledRangeCandidate candidate;
@property(nonatomic, copy) NSData *sourceUtf8;
@property(nonatomic, weak) NSTextView *proxy;
@property(nonatomic, assign) uint64_t proxyGeneration;
@property(nonatomic, assign) uint64_t selectionRevision;
@property(nonatomic, assign) uint32_t actualSelectionStart16;
@property(nonatomic, assign) uint32_t actualSelectionEnd16;
@property(nonatomic, assign) BOOL hasReceipt;
@property(nonatomic, assign) uint64_t installedProjectionVersion; // actual immutable B receipt
@property(nonatomic, assign) BOOL active;
@property(nonatomic, assign) BOOL chainClosed;
@property(nonatomic, assign) uint64_t selectionTransferId; // nonzero: proxy evidence, never a source range
@property(nonatomic, assign) uint32_t proxyNodeKind;
@property(nonatomic, assign) uint64_t handoffExpectedBindingEpoch;
@property(nonatomic, assign) uint64_t handoffExpectedNodeId;
@property(nonatomic, assign) int64_t handoffExpectedResourceId;
@property(nonatomic, assign) uint32_t handoffExpectedNodeKind;
@property(nonatomic, assign) uint64_t handoffOldActiveNodeId;
@property(nonatomic, assign) int64_t handoffOldActiveResourceId;
@property(nonatomic, assign) uint32_t handoffOldActiveNodeKind;
@property(nonatomic, assign) NSRange handoffOldSelection;
@end
@implementation CjguiInstalledRangeState
@end

@interface CjguiNativePointerCaptureContinuation : NSObject
@property(nonatomic, assign) CjguiInternalPointerCaptureContinuationOffer offer;
@property(nonatomic, copy) NSString *focusSemanticId;
@property(nonatomic, copy) NSString *focusBindingKey;
@property(nonatomic, copy) NSString *focusValue;
@property(nonatomic, copy) NSString *viewportSemanticId;
@property(nonatomic, copy) NSString *viewportBindingKey;
@property(nonatomic, copy) NSString *viewportValue;
@property(nonatomic, assign) BOOL acceptedSceneInstalled;
@property(nonatomic, assign) BOOL paused;
@property(nonatomic, assign) BOOL boundaryStopped;
@property(nonatomic, assign) uint64_t residenceDeadlineMicros;
@end
@implementation CjguiNativePointerCaptureContinuation
@end

// A caret key and implicit text following it form a causal input prefix. These
// are private immutable origin snapshots, not replacement Event/Node PODs and
// not a second keyboard source. No old NSRange is interpreted at a new mirror.
@interface CjguiCaretInputSnapshot : NSObject
@property(nonatomic, assign) CjguiInternalInstalledRangeCandidate candidate;
@property(nonatomic, copy) NSData *body;
@property(nonatomic, weak) NSTextView *proxy;
@property(nonatomic, assign) uint64_t proxyGeneration;
@property(nonatomic, assign) uint64_t selectionRevision;
@property(nonatomic, assign) NSRange selection;
@property(nonatomic, assign) uint64_t acceptedSequence;
@property(nonatomic, assign) uint32_t nodeKind;
@property(nonatomic, assign) int64_t acceptedVersion;
@end
@implementation CjguiCaretInputSnapshot
@end

// One terminal from the native source input client. The FIFO event and its
// original producer are the only ways to attach this proof to an owner edit.
@interface CjguiSourceCompositionCommit : NSObject
@property(nonatomic, weak) CJGuiInternalQueuedInteraction *terminal;
@property(nonatomic, weak) CjguiOriginalCommandKey *producer;
@property(nonatomic, weak) CJGuiInternalComposableInputHost *host;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic, weak) CjguiOwnerSelectionHandoff *handoff;
@property(nonatomic, strong) CjguiCaretInputSnapshot *before;
@property(nonatomic, copy) NSString *postBody;
@property(nonatomic) NSRange postSelection;
@property(nonatomic) uint64_t composition, choiceEpoch, receiptNativeRevision, postNativeRevision, chargedBytes;
@property(nonatomic) int64_t receiptOwnerRevision;
@property(nonatomic) BOOL valid, ready;
@end
@implementation CjguiSourceCompositionCommit
@end

// One resident installed input source. This is custody of the existing
// proxy/basis, not an owner operation, pending selector, or another input FIFO.
@interface CjguiResidentTextSource : NSObject
@property(nonatomic, strong) CjguiCaretInputSnapshot *source;
@property(nonatomic, assign) uint64_t transferId;
@property(nonatomic, assign) uint64_t viewportNode;
@property(nonatomic, assign) int64_t viewportResource;
@property(nonatomic, assign) uint32_t viewportKind;
@end
@implementation CjguiResidentTextSource
@end

@class CjguiOwnerSelectionHandoff;
@interface CjguiCaretInputBranch : NSObject
@property(nonatomic, strong) CjguiCaretInputSnapshot *origin;
@property(nonatomic, strong) CjguiCaretInputSnapshot *result;
@property(nonatomic, assign) uint64_t lastProducedSequence;
@property(nonatomic, assign) uint64_t settledSequence;
@property(nonatomic, assign) BOOL valid;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *ownerHandoff;
@end
@implementation CjguiCaretInputBranch
@end

// One bounded root in the existing input FIFO. Seal cannot relabel an old
// producer: each admitted successor already carries this root and actual A.
@interface CjguiOwnerSelectionHandoff : NSObject
@property(nonatomic, assign) CjguiOwnerHandoffPurpose purpose;
@property(nonatomic, assign) uint64_t identity;
@property(nonatomic, copy) NSString *document;
@property(nonatomic, assign) int64_t documentEpoch;
@property(nonatomic, assign) uint64_t generation;
@property(nonatomic, assign) uint64_t windowToken;
@property(nonatomic, assign) uint64_t contextEpoch;
@property(nonatomic, assign) uint64_t bindingEpoch;
@property(nonatomic, assign) uint64_t cutoffCaret;
@property(nonatomic, assign) uint64_t cutoffRange;
@property(nonatomic, assign) uint64_t rangeNonce;
// Original dequeued selector for a non-range edit or a source reading click.
@property(nonatomic, assign) uint64_t caretInputSequence;
@property(nonatomic, assign) uint32_t completionPolicy;
@property(nonatomic, assign) BOOL ownerReceiptAccepted;
@property(nonatomic, assign) uint64_t ownerInputPrevious;
@property(nonatomic, assign) CjguiInternalCommandSource ownerCommandOrigin;
@property(nonatomic, assign) int64_t presentationBeforeVersion;
@property(nonatomic, assign) int64_t lineageOwnerBefore;
@property(nonatomic, assign) NSUInteger ownerReceiptDepth;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *ownerCommandPredecessor;
// A real newer installation covers the prefix; it never means this old B installed.
@property(nonatomic, assign) uint64_t presentationCoveredBySuccessor;
@property(nonatomic, assign) uint64_t transferId;
@property(nonatomic, assign) int64_t beforeVersion;
@property(nonatomic, assign) int64_t afterVersion;
@property(nonatomic, assign) int64_t choiceRevision;
@property(nonatomic, assign) int64_t anchorByte;
@property(nonatomic, assign) int64_t focusByte;
@property(nonatomic, assign) int64_t editTicket;
@property(nonatomic, assign) int64_t sourceReceiptOwnerVersion;
@property(nonatomic, assign) int64_t sourceReceiptOwnerRevision;
@property(nonatomic, assign) BOOL valid;
@property(nonatomic, assign) BOOL sealed;
@property(nonatomic, assign) BOOL completed;
@property(nonatomic, assign) BOOL inputWaitRefusalRecorded;
@property(nonatomic, assign) uint8_t producerPhaseRecorded;
@property(nonatomic, assign) uint64_t chargedBytes;
@property(nonatomic, strong) CjguiCaretInputSnapshot *initialA;
@property(nonatomic, strong) CjguiSourceCompositionCommit *sourceCompositionCommit;
// Real install and atomic terminal facts survive capsule/cell retirement.
@property(nonatomic, strong) CjguiCaretInputSnapshot *installedB;
@property(nonatomic, assign) BOOL installedBCommitted;
@property(nonatomic, assign) uint64_t installedBRootIdentity;
@property(nonatomic, assign) int64_t installedBRequestedChoiceRevision;
@property(nonatomic, assign) int64_t installedBPublishedRevision;
@property(nonatomic, assign) uint64_t installedBSourceNonce;
@property(nonatomic, assign) uint64_t installedBSourceAckSequence;
@property(nonatomic, assign) int64_t installedBSourceAckVersion;

@property(nonatomic, weak) CjguiCaretInputBranch *branch;
@end
@implementation CjguiOwnerSelectionHandoff
@end

@interface CjguiAfterCaretTextInput : NSObject
@property(nonatomic, strong) CjguiCaretInputBranch *branch;
@property(nonatomic, strong) CjguiCaretInputSnapshot *origin;
@property(nonatomic, copy) NSString *payload;
@property(nonatomic, assign) NSRange replacementRange;
@property(nonatomic, assign) uint64_t previousSequence;
@property(nonatomic, assign) uint64_t chargedBytes;
@property(nonatomic, assign) uint32_t kind;
@property(nonatomic, assign) uint64_t recoveryId;
@property(nonatomic, copy) NSString *refusalReason;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *ownerHandoff;
@end
@implementation CjguiAfterCaretTextInput
@end

@class CjguiOriginalCommandKey, CjguiCaretInputSnapshot, CjguiPointerSelectionDispatchProof;
@interface CjguiInstalledRangeIntentState : NSObject
@property(nonatomic, strong) CjguiCaretInputBranch *caretInputBranch;
@property(nonatomic, assign) CjguiInternalInstalledRangeIntent value;
@property(nonatomic, copy) NSData *preBody;
@property(nonatomic, copy) NSData *replacement;
@property(nonatomic, copy) NSData *postBody;
@property(nonatomic, assign) uint64_t chargedBytes;
@property(nonatomic, assign) uint32_t reservedSlots;
@property(nonatomic, assign) BOOL claimed;
@property(nonatomic, assign) BOOL settled;
@property(nonatomic, weak) NSTextView *localEditProxy;
@property(nonatomic, assign) uint64_t localEditGeneration;
@property(nonatomic, assign) uint64_t localEditBindingEpoch;
@property(nonatomic, assign) uint64_t localEditNodeId;
@property(nonatomic, assign) int64_t localEditResourceId;
@property(nonatomic, assign) uint32_t localEditNodeKind;
@property(nonatomic, assign) BOOL localEditRecorded;
@property(nonatomic, strong) CjguiOriginalCommandKey *custodyProducer;
@property(nonatomic, strong) CjguiCaretInputSnapshot *custodySource;
@property(nonatomic, strong) CjguiCaretInputSnapshot *custodyAck;
@end
@implementation CjguiInstalledRangeIntentState
@end

@interface CjguiSelectionTransferRetainedInput : NSObject
@property(nonatomic, assign) uint32_t kind; // 1=AppKit event, 2=insertText, 3=setMarkedText, 4=range edit, 5=selectAll
@property(nonatomic, strong) id payload;
@property(nonatomic, assign) NSRange selectedRange;
@property(nonatomic, assign) NSRange replacementRange;
@property(nonatomic, assign) NSRange baseSelection;
@end
@implementation CjguiSelectionTransferRetainedInput
@end

// A short-lived native rollback capsule. The owner descriptor remains the
// authority for source bytes and choice identity; this capsule retains only
// exact AppKit A state and the proposed accepted-scene B identity/readback.
@class CjguiSelectionTransferBPreparation;
@class CjguiSelectionTransferBSpare;
@class CjguiCommandTextContext;
@interface CjguiSelectionTransferCapsule : NSObject
@property(nonatomic, assign) uint64_t transferId;
@property(nonatomic) BOOL candidateSceneTransfer;
@property(nonatomic) BOOL candidateInstallReady;
@property(nonatomic) uint64_t sourceGestureEpoch;
@property(nonatomic) uint64_t residenceDeadlineMicros;
@property(nonatomic) int64_t ownerSelectionRevision;
@property(nonatomic) CjguiInternalSelectionTransferReceipt candidateReceipt;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *supersedingPointerFocus;
@property(nonatomic, copy) NSArray<NSValue *> *candidateSelectionRects;
@property(nonatomic) NSRect candidateSelectionCaret;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *candidateSelectionLayout;
@property(nonatomic, strong) CjguiCaretInputBranch *caretInputBranch;
@property(nonatomic, assign) uint64_t caretInputSequence;
@property(nonatomic, strong) CjguiCaretInputSnapshot *caretProjectionSource;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *ownerHandoff;
@property(nonatomic, weak) CJGuiInternalComposableSceneOverlay *overlay;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic, strong) CJGuiInternalComposableInputProxy *proxy;
@property(nonatomic, strong) NSResponder *firstResponder;
// Original rollback responder and the later controlled A-host activation are distinct.
@property(nonatomic, strong) NSResponder *preparedSourceResponder;
@property(nonatomic, copy) NSAttributedString *aBody;
@property(nonatomic, assign) NSRange aSelection;
@property(nonatomic, assign) uint64_t aNodeId;
@property(nonatomic, assign) uint64_t aProjectionVersion;
@property(nonatomic, assign) int64_t aResourceId;
@property(nonatomic, assign) uint32_t aNodeKind;
@property(nonatomic, assign) uint64_t aSceneVersion;
@property(nonatomic, strong) CjguiInstalledRangeState *aInstalledRangeBasis;
@property(nonatomic, strong) CjguiInstalledRangeState *aInstalledRangeProvisional;
@property(nonatomic, strong) CjguiInstalledRangeState *aInstalledRangeRecoveryBlock;
@property(nonatomic, assign) uint64_t aProxyGeneration;
@property(nonatomic, assign) uint64_t aSelectionRevision;
@property(nonatomic, assign) uint64_t aBytesUsed;
@property(nonatomic, strong) CjguiInstalledRangeState *bInputBasis;
@property(nonatomic, strong) CJGuiInternalComposableSceneOverlay *preparedOverlay;
@property(nonatomic, strong) CjguiSelectionTransferBPreparation *bPreparation;
@property(nonatomic, strong) CjguiCommandTextContext *commandTextContext;
@property(nonatomic, strong) CjguiPointerSelectionDispatchProof *pointerSelectionDispatch;
@property(nonatomic, assign) uint64_t bBindingEpoch;
@property(nonatomic, copy) NSDictionary *aOverlayFields;
@property(nonatomic, copy) NSDictionary *aProxyFields;
@property(nonatomic, copy) NSDictionary *aContainerFields;
@property(nonatomic, copy) NSDictionary *aScrollFields;
@property(nonatomic, strong) NSMutableDictionary *aOffsets;
@property(nonatomic, strong) NSMutableDictionary *aLayoutCache;
@property(nonatomic, strong) NSMutableArray *aLayoutOrder;

@property(nonatomic, assign) uint64_t aNextSequence;
@property(nonatomic, assign) uint64_t aLocalTailSequence;
@property(nonatomic, assign) uint64_t aObservedAckSequence;
@property(nonatomic, assign) int64_t aObservedAckVersion;
@property(nonatomic, assign) uint64_t aOwnedTextSessionBindingEpoch;
@property(nonatomic, assign) uint64_t aOwnedTextSessionNodeId;
@property(nonatomic, assign) int64_t aOwnedTextSessionResourceId;
@property(nonatomic, assign) uint32_t aOwnedTextSessionNodeKind;
@property(nonatomic, assign) BOOL aSourceInputParked;
@property(nonatomic, assign) BOOL aSourceHandoffInputBlocked;
@property(nonatomic, assign) uint64_t bNodeId;
@property(nonatomic, assign) uint64_t bProjectionVersion;
@property(nonatomic, assign) int64_t bResourceId;
@property(nonatomic, assign) uint32_t bNodeKind;
@property(nonatomic, assign) uint64_t bSceneVersion;
@property(nonatomic, copy) NSString *bBody;
@property(nonatomic, copy) NSString *bRuns;
@property(nonatomic, assign) CjguiInternalRendererComposableNode bLayoutNode;
@property(nonatomic, assign) CGFloat bLayoutScale;
@property(nonatomic, assign) NSSize bLayoutViewport;
@property(nonatomic, assign) NSRange bSelection;
@property(nonatomic, assign) uint32_t bAnchor16;
@property(nonatomic, assign) uint32_t bFocus16;
@property(nonatomic, assign) uint64_t retainedInputBytes;
@property(nonatomic, strong) NSMutableArray<CjguiSelectionTransferRetainedInput *> *retainedInputs;
@property(nonatomic, assign) BOOL recoveryFailed;
@end
@implementation CjguiSelectionTransferCapsule
@end

// A command menu is a native projection of one accepted Cangjie command
// declaration.  It intentionally owns only copied presentation scalars; the
// semantic target, availability recheck and controller event remain in the
// Cangjie window.
@interface CJGuiInternalComposableCommandMenuItem : NSObject
@property(nonatomic, assign) uint32_t completionPolicy;
@property(nonatomic, copy) NSString *commandId;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy) NSString *menuGroup;
@property(nonatomic, copy) NSString *shortcut;
@property(nonatomic, assign) uint32_t menuSection;
@property(nonatomic, assign) uint64_t focusScope;
@property(nonatomic, assign) BOOL enabled;
@property(nonatomic, assign) BOOL checked;
@property(nonatomic, assign) BOOL presentationOnly;
@property(nonatomic, assign) uint64_t declarationToken;
@property(nonatomic, assign) uint64_t historyContinuityTransfer;
@property(nonatomic, assign) uint64_t historyContinuityPreviousToken;
@property(nonatomic, assign) uint64_t targetNodeId;
@property(nonatomic, assign) int64_t targetResourceId;
@property(nonatomic, assign) uint32_t targetNodeKind;
@end

@implementation CJGuiInternalComposableCommandMenuItem
@end

typedef NS_ENUM(uint8_t,CjguiCommandProducerDomain) {
    CjguiCommandProducerPhysicalPress = 1,
    CjguiCommandProducerActualAXPair = 2,
};
@interface CjguiCommandTextContext : NSObject
@property(nonatomic, assign) CjguiInternalCommandSource origin;
@property(nonatomic, strong) CjguiCaretInputSnapshot *source;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic, assign) uint64_t sourceProjectionVersion;
@property(nonatomic, assign) uint64_t focusScope;
@property(nonatomic, assign) uint64_t pressSequence;
@property(nonatomic, assign) CjguiCommandProducerDomain producerDomain;
@property(nonatomic, assign) CjguiInternalActivationPrefix actualActivationPrefix;
@property(nonatomic, assign) uint64_t cutoffCaret;
@property(nonatomic, assign) uint64_t cutoffRange;
@property(nonatomic, assign) BOOL wasKeyWindow;
@property(nonatomic, assign) BOOL valid;
@property(nonatomic, assign) BOOL capturingFocus;
@property(nonatomic, assign) BOOL activated;
@property(nonatomic, assign) BOOL admitted;
@property(nonatomic, assign) uint64_t transferId;
@property(nonatomic, assign) uint64_t admittedHandoffId;
@property(nonatomic, weak) CJGuiInternalQueuedInteraction *originalActivation;
@property(nonatomic) BOOL admissionDecided;
@property(nonatomic) BOOL admissionAccepted;
@property(nonatomic) BOOL retiredByInstallation;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *selectionHandoff;
@end
@implementation CjguiCommandTextContext
@end

typedef NS_ENUM(uint8_t,CjguiOriginalKeyDependency) {
    CjguiOriginalKeyCommand=1,CjguiOriginalKeyPointerEnd=2,CjguiOriginalKeyModalExit=3,
    CjguiOriginalKeyOwnerEdit=4,CjguiOriginalKeySourceComposition=5,CjguiOriginalKeyPointerMove=6,
    CjguiOriginalKeyPointerPresentation=7
};
// An original, successfully queued Escape owns only an input dependency.
// Cangjie decides whether the layer exits; the existing modal return owns
// target/selection installation. No business value or alternate queue lives here.
@interface CjguiModalExitInput : NSObject
@property(nonatomic) uint64_t identity,generation,binding,scope,request,chargedBytes,dequeueSerial;
@property(nonatomic) uint64_t inlineOwnedTransfer;
@property(nonatomic) uint64_t bodyGeneration,proxyGeneration,selectionRevision;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *interaction;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *target;
@property(nonatomic, strong) NSTextView *proxy;
@property(nonatomic, copy) NSString *body;
@property(nonatomic) NSRange selection;
@property(nonatomic) BOOL dequeued,decided,exits,ready,expectsTextClient;
@property(nonatomic, weak) NSResponder *responder;
@property(nonatomic, copy) NSString *refusalReason;
@end
@implementation CjguiModalExitInput
@end
@interface CjguiPointerSelectionDispatchProof : NSObject
@property(nonatomic) uint64_t identity;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *original;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic) uint64_t generation;
@property(nonatomic) uint64_t chargedBytes;
@property(nonatomic) int64_t ownerVersion,ownerRevision,anchor,focus;
@property(nonatomic) uint64_t acquisitionBinding,acquisitionPrecedingTransfer;
@property(nonatomic) BOOL acquisitionAfterRetiredSelection;
@property(nonatomic) BOOL acquisitionFromPendingBegin;
@property(nonatomic, strong) CjguiCaretInputSnapshot *source;
@property(nonatomic, strong) CjguiCaretInputSnapshot *actualB;
@end
@implementation CjguiPointerSelectionDispatchProof
@end
@interface CjguiPointerTerminalCustody : NSObject
@property(nonatomic, strong) NSEvent *originalDown;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *downTarget;
@property(nonatomic) uint64_t downGesture;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *originalBegin;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *originalEnd;
// The last admitted UPDATE is the only pointer predecessor for a new key.
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *lastMove;
@property(nonatomic) uint64_t lastMoveSequence;
@property(nonatomic) uint8_t lastMoveDisposition; // 0=pending, 1=actual B, 2=refused
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic) uint64_t generation;
@property(nonatomic) uint64_t chargedBytes;
@property(nonatomic, copy) NSString *refusalReason;
@property(nonatomic) BOOL completed;
@property(nonatomic, strong) CjguiCaretInputSnapshot *actualB;
@property(nonatomic, strong) CjguiCaretInputBranch *branch;
@property(nonatomic, strong) CjguiCaretInputSnapshot *originalA;
@property(nonatomic, strong) CjguiCaretInputSnapshot *acquiredAtBegin;
@property(nonatomic) uint64_t beginInstalledTransfer;
// A marked run produced while interpreting an original key from this END.
@property(nonatomic) uint64_t markedCompositionId;
@property(nonatomic) BOOL markedFromDirectInstalledMove;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *markedMove;
@property(nonatomic) uint64_t markedMoveSequence;
@property(nonatomic, weak) CjguiCaretInputSnapshot *markedSource;
@property(nonatomic, weak) CJGuiInternalComposableInputHost *markedHost;
@property(nonatomic, weak) NSString *markedBase;
@end
@implementation CjguiPointerTerminalCustody
@end

@interface CjguiPresentationCompositionSource : NSObject
@property(nonatomic, strong) CjguiCaretInputSnapshot *selection;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic, weak) CJGuiInternalComposableInputHost *host;
@end
@implementation CjguiPresentationCompositionSource
@end

// One immutable terminal identity and its own settlement. Kept independently
// of pointer-capture lifetime; original events remain in the existing FIFO.
@interface CjguiPointerPresentationEpisode : NSObject
@property(nonatomic, strong) CjguiPointerTerminalCustody *pointer;
@property(nonatomic, strong) CjguiPresentationCompositionSource *directSource;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *presentationTerminal;
@property(nonatomic) uint64_t presentationWindow;
@property(nonatomic) int64_t presentationSeq, presentationTicket, presentationContext;
@property(nonatomic) int64_t presentationVersion, presentationMirror, presentationRevision;
@property(nonatomic) int64_t presentationAnchor, presentationFocus;
@property(nonatomic) BOOL presentationAccepted, presentationReady, presentationRefused, presentationCancelling;
@property(nonatomic, strong) CjguiCaretInputSnapshot *presentationActual;
@property(nonatomic, strong) CjguiCaretInputBranch *presentationBranch;
@end
@implementation CjguiPointerPresentationEpisode
@end

#define CJGUI_INTERNAL_ORIGINAL_COMMAND_KEY_CUSTODY 1
// Private EVENT_NONE payload. The phase describes system interpretation, not
// a second business transaction. All original keys occupy the existing FIFO.
@interface CjguiOriginalCommandKey : NSObject
@property(nonatomic, strong) NSEvent *event;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic, strong) CjguiCommandTextContext *command;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *activation;
@property(nonatomic, strong) CjguiCaretInputSnapshot *originalA;
@property(nonatomic, strong) CJGuiInternalComposableCommandMenuItem *declaration;
@property(nonatomic) CjguiInternalCommandSource origin;
@property(nonatomic) CjguiCommandProducerDomain domain;
@property(nonatomic) uint64_t actionSequence;
@property(nonatomic) uint64_t chargedBytes;
@property(nonatomic) uint8_t phase; // 0=waiting, 1=interpreting, 2=terminal
@property(nonatomic, copy) NSString *refusalReason;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *handoff;
@property(nonatomic, strong) CjguiCaretInputBranch *branch;
@property(nonatomic, strong) CjguiCaretInputSnapshot *completedB;
@property(nonatomic, strong) CjguiCaretInputSnapshot *publicationB;
@property(nonatomic) uint64_t declarationAtCompletedB;
// Original root is immutable; only a certified actual predecessor can advance
// the current completion. At most one unresolved range/installation hop.
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *completedHandoff;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *waitingHandoff;
@property(nonatomic, strong) CjguiInstalledRangeIntentState *waitingRange;
@property(nonatomic) BOOL originalDefaultDispatched;
@property(nonatomic) BOOL capturedKeyEquivalent;
@property(nonatomic) CjguiOriginalKeyDependency dependency;
@property(nonatomic, strong) CjguiPointerTerminalCustody *pointerTerminal;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *pointerPredecessor;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *presentationPredecessor;
@property(nonatomic, strong) CjguiPointerPresentationEpisode *presentationEpisode;
@property(nonatomic) uint64_t pointerPredecessorSequence;
@property(nonatomic) BOOL retainedBeforePointerEnd;
@property(nonatomic, strong) CjguiCaretInputSnapshot *pointerHistorySource;
@property(nonatomic, strong) CjguiModalExitInput *modalExit;
@property(nonatomic, strong) CjguiSourceCompositionCommit *sourceCompositionCommit;
@end
@implementation CjguiOriginalCommandKey
@end

// Invocation-scoped evidence for one original system interpretation. It is
// cleared in finally, never used as a second input queue or fabricated focus.
@interface CjguiButtonKeyInterpretation : NSObject
@property(nonatomic, strong) CJGuiInternalSession *session;
@property(nonatomic, strong) NSEvent *event;
@property(nonatomic, strong) CjguiCommandTextContext *command;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *handoff;
@property(nonatomic, strong) CjguiCaretInputSnapshot *source;
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, assign) CjguiInternalCommandSource origin;
@property(nonatomic, assign) uint64_t pressSequence;
@property(nonatomic, assign) uint64_t previousSequence;
@property(nonatomic, assign) uint32_t callbacks;
@property(nonatomic, strong) CjguiOriginalCommandKey *completedOriginalKey;
@end
@implementation CjguiButtonKeyInterpretation
@end

@interface CjguiComposableMenuCommandOrigin : NSObject
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *interaction;
@property(nonatomic, strong) NSEvent *triggerEvent;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic, assign) BOOL valid;
@end
@implementation CjguiComposableMenuCommandOrigin
@end

@interface CJGuiInternalComposableCommandMenuDispatcher : NSObject <NSMenuDelegate>
@property(nonatomic, copy) NSDictionary<NSString *,CjguiComposableMenuCommandOrigin *> *menuOrigins;
@property(nonatomic, weak) NSMenu *menuOriginRoot;
@property(nonatomic, assign) uint64_t menuOriginGeneration;
+ (instancetype)sharedDispatcher;
- (void)invokeComposableCommand:(id)sender;
@end

// These are concrete macOS accessibility elements, not a parallel data model.
// Pressing one only queues an intent, which the Cangjie state owner consumes on
// the next bounded pump. Values and labels are always read from the current
// projection that Cangjie supplied.
@interface CJGuiInternalSharedOperationAccessibilityAction : NSAccessibilityElement
@property(nonatomic, weak) CJGuiInternalSharedOperationOverlay *overlay;
@property(nonatomic, assign) uint32_t recordIndex;
@property(nonatomic, assign) BOOL marksRecord;
- (instancetype)initWithOverlay:(CJGuiInternalSharedOperationOverlay *)overlay
                     recordIndex:(uint32_t)recordIndex
                     marksRecord:(BOOL)marksRecord;
@end

@class CjguiComposablePreparation;
@class CjguiCandidateCaretProjection;
@interface CjguiCandidateModalReturn : NSObject {
@public uint64_t words[16];
}
@property(nonatomic, copy) NSString *body;
@property(nonatomic) uint64_t generation;
@property(nonatomic) CjguiInternalRendererStatus installStatus;
@property(nonatomic) BOOL installed;
@end
@implementation CjguiCandidateModalReturn
@end
@class CjguiSourceProxyPreparation;
static BOOL CjguiComposableStagedNodeMatchesDataTransferItem(CJGuiInternalSession *session,
    const CjguiInternalRendererComposableDataTransferItem *item);
static BOOL CjguiTransferQueueCanRetainForFormat(NSUInteger incoming, NSString *format);
static NSUInteger CjguiPendingInteractionOccupancy(CJGuiInternalSession *session);

#include "cjgui_macos_window_session.inc"

// The fixed session table is also the only application-domain membership
// index. Resource helpers use it for bounded, non-retaining inspection of
// live sessions; no process-global application-data dictionary is created.
static CJGuiInternalSession *gCjguiSessions[4];
static BOOL gCjguiSessionOccupied[4];
static _Atomic(uint64_t) gCjguiCoordinateSessionGeneration[kCjguiSessionCapacity];
CJGUI_MACOS_NATIVE_PRIVATE uint64_t CjguiReadLiveSessionGeneration(NSUInteger index) {
    return atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire);
}
// Diagnostic-only, one bounded stream per actual session generation/handoff.
// The mutex covers a single write so owner/main lines cannot interleave.
typedef struct { uint64_t generation, handoff, count; } CjguiFallbackTraceBudget;
static pthread_mutex_t gCjguiFallbackTraceLock=PTHREAD_MUTEX_INITIALIZER;
static CjguiFallbackTraceBudget gCjguiFallbackTraceBudget[4];
static BOOL CjguiFallbackTraceEnabled(void) {
    static dispatch_once_t once; static BOOL enabled=NO;
    dispatch_once(&once, ^{ const char *v=getenv("CJGUI_PREPARATION_SOURCE_FIRST_REFUSAL");
        enabled=v && strcmp(v,"1")==0; });
    return enabled;
}
void cjgui_internal_renderer_fallback_trace(uint64_t session,uint64_t generation,uint64_t handoff,
    uint64_t preparation,uint32_t stage,int32_t status,uint64_t base,uint64_t target,
    uint64_t request,uint64_t binding,uint64_t transfer,int64_t owner,int64_t context,
    uint64_t nonce,uint64_t sequence,uint64_t sourceStart,uint64_t sourceEnd,uint64_t flags) {
    if (!CjguiFallbackTraceEnabled() || !session || session>4 || !generation) return;
    pthread_mutex_lock(&gCjguiFallbackTraceLock);
    CjguiFallbackTraceBudget *b=&gCjguiFallbackTraceBudget[session-1];
    if (b->generation!=generation || (handoff && b->handoff!=handoff))
        *b=(CjguiFallbackTraceBudget){.generation=generation,.handoff=handoff};
    if (b->count<128) {
        char line[768];
        int n=snprintf(line,sizeof(line),"CJGUI_FALLBACK_DIAG session=%llu generation=%llu handoff=%llu preparation=%llu stage=%u status=%d base=%llu target=%llu request=%llu binding=%llu transfer=%llu owner=%lld context=%lld nonce=%llu sequence=%llu source=%llu:%llu flags=%llu row=%llu\n",
            (unsigned long long)session,(unsigned long long)generation,(unsigned long long)handoff,
            (unsigned long long)preparation,stage,status,(unsigned long long)base,(unsigned long long)target,
            (unsigned long long)request,(unsigned long long)binding,(unsigned long long)transfer,
            (long long)owner,(long long)context,(unsigned long long)nonce,(unsigned long long)sequence,
            (unsigned long long)sourceStart,(unsigned long long)sourceEnd,(unsigned long long)flags,
            (unsigned long long)(b->count+1));
        if (n>0 && (size_t)n<sizeof(line)) (void)write(STDERR_FILENO,line,(size_t)n);
    } else if (b->count==128) {
        char line[256];
        int n=snprintf(line,sizeof(line),"CJGUI_FALLBACK_DIAG session=%llu generation=%llu handoff=%llu total_at_truncation=129 truncated=true\n",
            (unsigned long long)session,(unsigned long long)generation,(unsigned long long)b->handoff);
        if (n>0 && (size_t)n<sizeof(line)) (void)write(STDERR_FILENO,line,(size_t)n);
    }
    if (b->count<129) b->count++;
    pthread_mutex_unlock(&gCjguiFallbackTraceLock);
}
static void CjguiFallbackTicketTrace(uint64_t session,uint64_t generation,uint64_t preparation,
    uint32_t phase,uint64_t requestedNonce,uint64_t ticketNonce,uint64_t ticketGeneration,
    uint64_t ticketPreparation,uint32_t ticketKind,uint32_t ticketState) {
    if (!CjguiFallbackTraceEnabled() || !session || session>4 || !generation) return;
    pthread_mutex_lock(&gCjguiFallbackTraceLock);
    CjguiFallbackTraceBudget *b=&gCjguiFallbackTraceBudget[session-1];
    if (b->generation!=generation) *b=(CjguiFallbackTraceBudget){.generation=generation};
    if (b->count<128) {
        char line[512];
        int n=snprintf(line,sizeof(line),"CJGUI_FALLBACK_TICKET session=%llu generation=%llu handoff=0 preparation=%llu phase=%u requested_nonce=%llu ticket_nonce=%llu ticket_generation=%llu ticket_preparation=%llu ticket_kind=%u ticket_state=%u row=%llu\n",
            (unsigned long long)session,(unsigned long long)generation,(unsigned long long)preparation,phase,
            (unsigned long long)requestedNonce,(unsigned long long)ticketNonce,(unsigned long long)ticketGeneration,
            (unsigned long long)ticketPreparation,ticketKind,ticketState,(unsigned long long)(b->count+1));
        if (n>0 && (size_t)n<sizeof(line)) (void)write(STDERR_FILENO,line,(size_t)n);
    } else if (b->count==128) {
        char line[256];
        int n=snprintf(line,sizeof(line),"CJGUI_FALLBACK_DIAG session=%llu generation=%llu handoff=%llu total_at_truncation=129 truncated=true\n",
            (unsigned long long)session,(unsigned long long)generation,(unsigned long long)b->handoff);
        if (n>0 && (size_t)n<sizeof(line)) (void)write(STDERR_FILENO,line,(size_t)n);
    }
    if (b->count<129) b->count++;
    pthread_mutex_unlock(&gCjguiFallbackTraceLock);
}
// One immutable, NUL-terminated payload from the actual native dequeue per
// session. Reading it has no AppKit work and must not queue behind drawing.
// The slot and the calling thread each retain the same NSData, without a
// second body copy. A thread borrow lasts until its next getter or teardown.
static pthread_mutex_t gCjguiFormTextSnapshotLock = PTHREAD_MUTEX_INITIALIZER;
static NSData *gCjguiFormTextSnapshots[4];
static uint64_t gCjguiFormTextSnapshotGenerations[4];
static pthread_once_t gCjguiFormTextBorrowOnce = PTHREAD_ONCE_INIT;
static pthread_key_t gCjguiFormTextBorrowKey;
static BOOL gCjguiFormTextBorrowKeyValid;

static void CjguiReleaseFormTextBorrow(void *bytes) {
    if (bytes) CFRelease((CFDataRef)bytes);
}

static void CjguiCreateFormTextBorrowKey(void) {
    gCjguiFormTextBorrowKeyValid = pthread_key_create(&gCjguiFormTextBorrowKey,
        CjguiReleaseFormTextBorrow) == 0;
}

static void CjguiPublishPumpedFormText(CJGuiInternalSession *ctx) {
    if (!ctx || !ctx.rendererSessionToken || ctx.rendererSessionToken > kCjguiSessionCapacity) return;
    NSUInteger index = (NSUInteger)(ctx.rendererSessionToken - 1);
    pthread_mutex_lock(&gCjguiFormTextSnapshotLock);
    gCjguiFormTextSnapshots[index] = ctx.pumpedFormTextUtf8;
    gCjguiFormTextSnapshotGenerations[index] = ctx.sessionGeneration;
    pthread_mutex_unlock(&gCjguiFormTextSnapshotLock);
}

static void CjguiClearFormTextSnapshot(NSUInteger index) {
    if (index >= kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiFormTextSnapshotLock);
    gCjguiFormTextSnapshots[index] = nil;
    gCjguiFormTextSnapshotGenerations[index] = 0;
    pthread_mutex_unlock(&gCjguiFormTextSnapshotLock);
}
// Accepted main-thread publication. No pointer, TextKit object, or session
// lookup is reachable from the read side. Four generation-protected slots.
typedef struct {
    BOOL valid;
    uint64_t generation, scene, resize, node, byte, affinity;
    uint64_t semantic[12], meta[16];
    BOOL hasSemantic;
    double rect[8];
} CjguiAcceptedCaretValue;
static CjguiAcceptedCaretValue gCjguiAcceptedCaretValues[4];
static pthread_mutex_t gCjguiAcceptedCaretValueLock = PTHREAD_MUTEX_INITIALIZER;
static void CjguiPublishAcceptedCaretValue(CJGuiInternalSession *ctx);
static void CjguiInvalidateAcceptedCaretValue(uint64_t session) {
    if (!session || session > kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiAcceptedCaretValueLock);
    gCjguiAcceptedCaretValues[session-1].valid=NO;
    pthread_mutex_unlock(&gCjguiAcceptedCaretValueLock);
}

typedef struct CjguiWorkloadAttemptCountsEntry {
    BOOL valid;
    CjguiInternalRendererWorkloadAttemptCounts counts;
} CjguiWorkloadAttemptCountsEntry;
static CjguiWorkloadAttemptCountsEntry gCjguiWorkloadAttemptCounts[4];
static pthread_mutex_t gCjguiWorkloadAttemptCountsLock = PTHREAD_MUTEX_INITIALIZER;

static void CjguiPublishWorkloadAttemptCounts(CJGuiInternalSession *ctx) {
    if (!ctx || ctx.destroyed || !ctx.rendererSessionToken ||
        ctx.rendererSessionToken > kCjguiSessionCapacity || !ctx.sessionGeneration) return;
    NSUInteger index = (NSUInteger)(ctx.rendererSessionToken - 1);
    CjguiInternalRendererWorkloadAttemptCounts counts = {
        ctx.sessionGeneration, ctx.composableSceneNodeUpdateCount,
        ctx.composableSceneCloneCount, ctx.composableSceneNodeAllocationCount,
        ctx.composableTextLayoutPreparationCount, ctx.composableImageDecodeStartCount
    };
    pthread_mutex_lock(&gCjguiWorkloadAttemptCountsLock);
    if (atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire) ==
        counts.sessionGeneration)
        gCjguiWorkloadAttemptCounts[index] = (CjguiWorkloadAttemptCountsEntry){YES, counts};
    pthread_mutex_unlock(&gCjguiWorkloadAttemptCountsLock);
}

static void CjguiClearWorkloadAttemptCounts(NSUInteger index, uint64_t expectedGeneration) {
    if (index >= kCjguiSessionCapacity) return;
    pthread_mutex_lock(&gCjguiWorkloadAttemptCountsLock);
    CjguiWorkloadAttemptCountsEntry *entry = &gCjguiWorkloadAttemptCounts[index];
    if (!expectedGeneration || entry->counts.sessionGeneration == expectedGeneration)
        *entry = (CjguiWorkloadAttemptCountsEntry){0};
    pthread_mutex_unlock(&gCjguiWorkloadAttemptCountsLock);
}

CjguiInternalRendererStatus cjgui_internal_renderer_workload_attempt_counts(uint64_t session,
    uint64_t expectedGeneration, CjguiInternalRendererWorkloadAttemptCounts *outCounts) {
    if (!outCounts) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCounts = (CjguiInternalRendererWorkloadAttemptCounts){0};
    if (!session || session > kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
    pthread_mutex_lock(&gCjguiWorkloadAttemptCountsLock);
    uint64_t live = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire);
    CjguiWorkloadAttemptCountsEntry entry = gCjguiWorkloadAttemptCounts[index];
    pthread_mutex_unlock(&gCjguiWorkloadAttemptCountsLock);
    if (!live || (expectedGeneration && expectedGeneration != live))
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!entry.valid || entry.counts.sessionGeneration != live)
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    if (atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire) != live)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    *outCounts = entry.counts;
    return CJGUI_INTERNAL_RENDERER_OK;
}
static _Atomic(uint64_t) gCjguiSourceInstallRequest[4];
static _Atomic(uint64_t) gCjguiSourceInstallEpoch[4];
static _Atomic(bool) gCjguiMainThreadDispatchEnabled;

static CjguiInternalRendererStatus CjguiSelectionTransferBeginFinalizingWithPrecheck(
    uint64_t session, uint64_t transferId, BOOL independentInstall);

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_begin_finalizing(
    uint64_t session, uint64_t transferId) {
#ifdef CJGUI_INTERNAL_TESTING
    // Split finalization is retained only as a state-machine test seam.
    // Production must use install_b so FINALIZING cannot span an event turn.
    return CjguiSelectionTransferBeginFinalizingWithPrecheck(session, transferId, NO);
#else
    (void)session;
    (void)transferId;
    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#endif
}

#include "cjgui_macos_session_snapshots.inc"
static void CjguiClearMainPumpedPointerStream(CJGuiInternalSession *session) {
    if (!session) return;
    CjguiResetMainPumpedPointerStream(session.rendererSessionToken);
}

static void CjguiPublishMainPumpedPointerStream(CJGuiInternalSession *session,
    CJGuiInternalQueuedInteraction *interaction) {
    if (!session || !interaction) return;
    CjguiStoreMainPumpedPointerStream(session.rendererSessionToken, session.sessionGeneration, interaction);
}

static void CjguiClearMainPumpedInputProvenance(CJGuiInternalSession *session) {
    if (!session) return;
    CjguiResetMainPumpedInputProvenance(session.rendererSessionToken);
}

static void CjguiPublishMainPumpedInputProvenance(CJGuiInternalSession *session,
    CJGuiInternalQueuedInteraction *interaction) {
    if (!session || !interaction) return;
    CjguiStoreMainPumpedInputProvenance(session.rendererSessionToken, session.sessionGeneration, interaction,
        interaction.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND && interaction.caretInputBranch.valid);
}

static void CjguiClearMainPumpedPointerCoordinateLifetime(CJGuiInternalSession *session) {
    if (!session) return;
    CjguiResetMainPumpedPointerCoordinateLifetime(session.rendererSessionToken, session.sessionGeneration);
}

static void CjguiPublishMainPumpedPointerCoordinateLifetime(CJGuiInternalSession *session,
    CJGuiInternalQueuedInteraction *interaction) {
    if (!session || !interaction) return;
    CjguiStoreMainPumpedPointerCoordinateLifetime(session.rendererSessionToken, session.sessionGeneration, interaction);
}

CjguiInternalRendererStatus cjgui_internal_renderer_consumed_activation_prefix(
    uint64_t session, CjguiInternalActivationPrefix *outPrefix) {
    if (!outPrefix) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outPrefix = (CjguiInternalActivationPrefix){0};
    if (!session || session > kCjguiSessionCapacity) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (CjguiIsMainThread()) {
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        *outPrefix = ctx.pumpedActivationPrefix;
        ctx.pumpedActivationPrefix = (CjguiInternalActivationPrefix){0};
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CjguiTakeOwnerConsumedActivationPrefix(session, outPrefix);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiBumpCoordinateLifetimeForIdentity(uint64_t sessionToken,
    uint64_t sessionGeneration) {
    uint64_t next = 0;
    if (!CjguiAdvanceCoordinateLifetimeEpoch(sessionToken, sessionGeneration, &next)) return;
    CJGuiInternalSession *live = gCjguiSessions[sessionToken - 1];
    if (live && live.sessionGeneration == sessionGeneration) live.coordinateLifetimeGeneration = next;
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiInvalidateCoordinateLifetimeForIdentity(uint64_t sessionToken,
    uint64_t sessionGeneration) {
    if (!CjguiInvalidateCoordinateLifetimeEpoch(sessionToken, sessionGeneration)) return;
    CjguiMacRetirePresentedSceneHistory(sessionToken, sessionGeneration);
    CJGuiInternalSession *live = gCjguiSessions[sessionToken - 1];
    if (live && live.sessionGeneration == sessionGeneration) live.coordinateLifetimeGeneration = 0;
}

static void CjguiBumpCoordinateLifetimeForSession(CJGuiInternalSession *session) {
    if(!session || session.destroyed) return;
    CjguiBumpCoordinateLifetimeForIdentity(session.rendererSessionToken,session.sessionGeneration);
}

uint8_t cjgui_internal_renderer_source_install_pending_scalar(uint64_t session) {
    if (!session || session > kCjguiSessionCapacity) return 0;
    return atomic_load_explicit(&gCjguiSourceInstallRequest[session-1], memory_order_acquire) != 0;
}
#ifdef CJGUI_INTERNAL_TESTING
static _Atomic(uint64_t) gCjguiSourceInstallGateTestCalls[kCjguiSessionCapacity];
#endif
CjguiInternalRendererStatus cjgui_internal_renderer_set_source_install_gate(
    uint64_t session, uint64_t bindingEpoch, uint64_t requestId, uint8_t pending) {
    if (session == 0 || session > kCjguiSessionCapacity || requestId == 0)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSUInteger index = (NSUInteger)(session - 1);
#ifdef CJGUI_INTERNAL_TESTING
    atomic_fetch_add_explicit(&gCjguiSourceInstallGateTestCalls[index],1,memory_order_relaxed);
#endif
    if (pending) {
        atomic_store_explicit(&gCjguiSourceInstallEpoch[index], bindingEpoch, memory_order_relaxed);
        atomic_store_explicit(&gCjguiSourceInstallRequest[index], requestId, memory_order_release);
    } else {
        uint64_t expected = requestId;
        if (atomic_load_explicit(&gCjguiSourceInstallEpoch[index], memory_order_acquire) == bindingEpoch)
            (void)atomic_compare_exchange_strong_explicit(&gCjguiSourceInstallRequest[index],
                &expected, 0, memory_order_acq_rel, memory_order_acquire);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}
static BOOL CjguiSourceInstallPending(CJGuiInternalSession *session) {
    uint64_t token = session.rendererSessionToken;
    if (!session || session.destroyed || token == 0 || token > kCjguiSessionCapacity ||
        !session.ownedTextSessionEnabled ||
        session.ownedTextSessionNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return NO;
    NSUInteger index = (NSUInteger)(token - 1);
    return atomic_load_explicit(&gCjguiSourceInstallRequest[index], memory_order_acquire) != 0 &&
        atomic_load_explicit(&gCjguiSourceInstallEpoch[index], memory_order_acquire) == session.ownedTextSessionBindingEpoch;
}
static BOOL CjguiInstalledRangeActivationMatches(CJGuiInternalSession *ctx,
    CjguiInstalledRangeState *state, uint64_t proxyGeneration, uint64_t selectionRevision);
static BOOL CjguiInstalledRangeBasisMatchesActual(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay);
static CjguiCaretInputSnapshot *CjguiCaptureCaretInputSnapshot(CJGuiInternalSession *ctx);
static BOOL CjguiCommandContextOwnsResidentSource(CJGuiInternalSession *ctx,BOOL admitted);
static BOOL CjguiOriginalKeyWaitsForB(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued,CjguiSelectionTransferCapsule *capsule);
static BOOL CjguiMaterializeOriginalCommandKeyAtHead(CJGuiInternalSession *ctx);
static void CjguiRecordPointerTerminalCustody(CJGuiInternalSession *ctx,CJGuiInternalQueuedInteraction *event);
static void CjguiSetPointerMoveDisposition(CjguiPointerTerminalCustody *terminal,
    CJGuiInternalQueuedInteraction *move,uint8_t disposition);
static void CjguiCancelPointerTerminalCustody(CJGuiInternalSession *ctx,const char *reason);
static int CjguiRetainOriginalPointerKey(CJGuiInternalSession *ctx,NSEvent *event,CjguiOriginalCommandKey *first);
static BOOL CjguiPointerOriginalKeyWaitsForB(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,CjguiSelectionTransferCapsule *c);

static void CjguiEnrolOriginalKeysAfterProducts(CJGuiInternalSession *ctx,
    NSArray<CJGuiInternalQueuedInteraction *> *produced,CjguiOriginalCommandKey *producer);
static void CjguiRetireSourceCompositionCommit(CJGuiInternalSession *ctx,
    CjguiSourceCompositionCommit *commit,const char *reason);
static BOOL CjguiSourceCompositionPostIsCurrent(CJGuiInternalSession *ctx,CjguiSourceCompositionCommit *commit);
static BOOL CjguiSourceCompositionTransferMatches(CJGuiInternalSession *ctx,CjguiOwnerSelectionHandoff *h,
    CjguiSelectionTransferCapsule *c);
static BOOL CjguiSourceCompositionKeyOwnsActualSource(CJGuiInternalSession *ctx,
    CjguiOriginalCommandKey *input,CjguiCaretInputSnapshot *source);
static BOOL CjguiDispatchRetainedOriginalKeyUp(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input);
static void CjguiTerminateModalExitInput(CJGuiInternalSession *ctx,const char *reason);
static int CjguiRetainOriginalModalKey(CJGuiInternalSession *ctx,NSEvent *event);
static BOOL CjguiDispatchRetainedOriginalModalEvent(CJGuiInternalSession *ctx,NSEvent *event);

static BOOL CjguiCommandContextMatchesCandidate(CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *capsule);
static void CjguiRetireCommandTextContext(CJGuiInternalSession *ctx,const char *reason);
static CjguiCaretInputSnapshot *CjguiPendingOwnerCaretSource(CJGuiInternalSession *ctx);
static BOOL CjguiButtonKeySourceIsCurrent(CJGuiInternalSession *ctx,CjguiButtonKeyInterpretation *scope);
static BOOL CjguiCompletedOriginalCommandKeySourceIsCurrent(CJGuiInternalSession *ctx,CjguiButtonKeyInterpretation *scope);
static BOOL CjguiCompletedOriginalPointerSourceIsCurrent(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    NSEvent *event,CjguiOwnerSelectionHandoff *handoff,CjguiCaretInputSnapshot *source);
static BOOL CjguiFrozenCaretSourceMatchesActual(CJGuiInternalSession *ctx,
    CjguiCaretInputSnapshot *snapshot);
static BOOL CjguiCaretSnapshotMatchesActual(CJGuiInternalSession *ctx,
    CjguiCaretInputSnapshot *snapshot);
static BOOL CjguiCaretSnapshotAuthorityMatchesActual(CJGuiInternalSession *ctx,
    CjguiCaretInputSnapshot *snapshot);
static void CjguiTraceOwnerHandoffProducerIdentity(CJGuiInternalSession *ctx,
    CjguiOwnerSelectionHandoff *h,CjguiCaretInputSnapshot *actual);
static BOOL CjguiQueuedCaretSuccessorOfInflight(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued);
static void CjguiRetireOwnerHandoff(CJGuiInternalSession *ctx, CjguiOwnerSelectionHandoff *h,
    const char *reason);
static void CjguiRejectCaretInputBranch(CJGuiInternalSession *ctx,
    CjguiCaretInputBranch *branch, const char *reason);
static BOOL CjguiRetainAfterCaretText(CJGuiInternalComposableInputProxy *proxy,
    id payload, NSRange replacementRange, uint32_t kind);
static void CjguiAdvanceCaretInputFromOwnerRangeAck(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *state, CjguiInternalInstalledRangeIntent value);
static BOOL CjguiInstalledRangeScopeMatchesCurrent(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, CjguiInstalledRangeState *state);
static void CjguiSettleInstalledRangeLocalEditForAck(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *state, CjguiInternalInstalledRangeIntent intent);
static void CjguiMarkInstalledRangeSourceParked(CJGuiInternalSession *ctx, BOOL parked);
static void CjguiRetireInstalledRangeReservation(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *reservation);

static BOOL CjguiInstalledRangeQueuedLegacyRangeMatches(CJGuiInternalQueuedInteraction *queued,
    CjguiInternalInstalledRangeCandidate candidate) {
    return queued && queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED &&
        queued.nodeId == candidate.nodeId && queued.resourceId == candidate.resourceId &&
        queued.projectionVersion == candidate.installedSceneVersion &&
        !queued.installedRangeIntent && !queued.installedRangeOwnedInvalid;
}

// The successor relationship alone is not permission to publish a different
// B. Both Present and Finalizing use this exact candidate/prefix proof.
static BOOL CjguiQueuedInputWaitsForThisB(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued, CjguiSelectionTransferCapsule *c) {
    if (!ctx || !queued || !c || !c.bInputBasis || c.transferId!=ctx.selectionTransferId)
        return NO;
    if (queued.originalCommandKey) return CjguiOriginalKeyWaitsForB(ctx,queued,c);
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    CjguiCaretInputBranch *branch=queued.caretInputBranch ?: queued.afterCaretTextInput.branch;
    CjguiInternalInstalledRangeCandidate b=c.bInputBasis.candidate;
    if (h && (CjguiOwnerHandoffContainsReceipt(h,queued.ownerHandoff) ||
        CjguiOwnerHandoffContainsReceipt(h,queued.afterCaretTextInput.ownerHandoff))) {
        BOOL successor=CjguiQueuedCaretSuccessorOfInflight(ctx,queued) ||
            (queued.afterCaretTextInput && queued.afterCaretTextInput.branch==h.branch &&
             queued.afterCaretTextInput.previousSequence>=h.branch.settledSequence &&
             queued.afterCaretTextInput.origin);
        BOOL matches=successor && h.valid && h.sealed && !h.completed && h.document.length>0 &&
            h.documentEpoch>=0 && h.generation==ctx.sessionGeneration && h.branch.valid &&
            branch==h.branch && ctx.caretInputBranch==h.branch && c.ownerHandoff==h &&
            h.transferId==c.transferId && h.bindingEpoch==ctx.ownedTextSessionBindingEpoch &&
            h.initialA.candidate.bindingEpoch==h.bindingEpoch &&
            h.initialA.candidate.contextEpoch==h.contextEpoch &&
            h.initialA.candidate.windowInstanceToken==h.windowToken &&
            // A continued FIFO keeps its immutable original origin. This
            // root's predecessor is the actual A frozen at its own begin.
            h.initialA.acceptedVersion==h.presentationBeforeVersion && CjguiOwnerHandoffHasPresentationSource(h) &&
            b.ownerVersion==h.afterVersion && b.contextEpoch==h.contextEpoch &&
            b.windowInstanceToken==h.windowToken &&
            (!c.candidateSceneTransfer || c.ownerSelectionRevision==h.choiceRevision) &&
            (!h.rangeNonce || (ctx.installedRangeBasis.candidate.nonce==h.rangeNonce &&
                ctx.installedRangeObservedAckSequence>=h.cutoffRange &&
                ctx.installedRangeObservedAckVersion==h.afterVersion));
        if (!matches && !h.inputWaitRefusalRecorded && getenv("CJGUI_TRACE_IME_PUMP")) {
            h.inputWaitRefusalRecorded=YES;
            const char *first=!successor ? "successor" : !h.valid ? "handoff_valid" :
                !h.sealed ? "handoff_sealed" : h.completed ? "handoff_completed" :
                !h.document.length ? "document" : h.documentEpoch<0 ? "document_epoch" :
                h.generation!=ctx.sessionGeneration ? "generation" : !h.branch.valid ? "branch_valid" :
                branch!=h.branch ? "queued_branch" : ctx.caretInputBranch!=h.branch ? "current_branch" :
                c.ownerHandoff!=h ? "candidate_handoff" : h.transferId!=c.transferId ? "transfer" :
                h.bindingEpoch!=ctx.ownedTextSessionBindingEpoch ? "binding" :
                h.initialA.candidate.bindingEpoch!=h.bindingEpoch ? "initial_A_binding" :
                h.initialA.candidate.contextEpoch!=h.contextEpoch ? "initial_A_context" :
                h.initialA.candidate.windowInstanceToken!=h.windowToken ? "initial_A_window" :
                h.initialA.acceptedVersion!=h.presentationBeforeVersion ? "initial_A_before_version" :
                b.ownerVersion!=h.afterVersion ? "B_version" : b.contextEpoch!=h.contextEpoch ? "B_context" :
                b.windowInstanceToken!=h.windowToken ? "B_window" :
                c.candidateSceneTransfer && c.ownerSelectionRevision!=h.choiceRevision ? "B_choice_revision" :
                "range_cutoff_ACK";
            fprintf(stderr,"CJGUI_OWNER_INPUT_WAIT_FIRST id=%llu branch=%s origin_owner=%lld initial_A_owner=%lld before=%lld after=%lld transfer=%llu target_owner=%lld settled=%llu previous=%llu sequence=%llu text=%d wrote_owner=false\n",
                (unsigned long long)h.identity,first,(long long)h.branch.origin.acceptedVersion,
                (long long)h.initialA.acceptedVersion,(long long)h.beforeVersion,(long long)h.afterVersion,
                (unsigned long long)c.transferId,(long long)b.ownerVersion,
                (unsigned long long)h.branch.settledSequence,
                (unsigned long long)(queued.afterCaretTextInput ? queued.afterCaretTextInput.previousSequence : queued.inputPreviousSequence),
                (unsigned long long)queued.inputSequence,queued.afterCaretTextInput!=nil);
        }
        return matches;
    }
    CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
    BOOL successor=CjguiQueuedCaretSuccessorOfInflight(ctx,queued) ||
        (queued.afterCaretTextInput && branch==active.caretInputBranch &&
         queued.afterCaretTextInput.previousSequence>=active.inputSequence &&
         queued.afterCaretTextInput.origin);
    BOOL samePrefix=successor && active && branch.valid &&
        ctx.caretInputBranch==branch && c.caretInputBranch==branch &&
        c.caretInputSequence==active.inputSequence &&
        active.inputPreviousSequence==branch.settledSequence &&
        active.inputPreviousSequence!=UINT64_MAX &&
        active.inputPreviousSequence+1==active.inputSequence &&
        active.inputSessionGeneration==ctx.sessionGeneration &&
        b.contextEpoch==branch.result.candidate.contextEpoch &&
        b.windowInstanceToken==branch.result.candidate.windowInstanceToken &&
        branch.result.candidate.bindingEpoch==ctx.ownedTextSessionBindingEpoch;
    if (!samePrefix) return NO;
    if (active.caretEditApplied)
        return active.caretEditBeforeVersion==branch.result.acceptedVersion &&
            active.caretEditAfterVersion==b.ownerVersion;
    // A pure selection predecessor must install its bound B before its actual
    // FIFO successor can run. An uncommitted Delete/history is not this class.
    BOOL pureSelection=active.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE &&
        ([active.formText isEqualToString:@"select_all"] || [active.formText isEqualToString:@"up"] ||
         [active.formText isEqualToString:@"down"] || [active.formText isEqualToString:@"left"] ||
         [active.formText isEqualToString:@"right"]);
    CjguiCaretInputSnapshot *a=branch.result;
    if (!pureSelection || b.ownerVersion!=a.acceptedVersion ||
        !CjguiCaretSnapshotMatchesActual(ctx,a) || c.proxy!=a.proxy ||
        c.aInstalledRangeBasis!=ctx.installedRangeBasis ||
        c.aProxyGeneration!=a.proxyGeneration || c.aSelectionRevision!=a.selectionRevision ||
        c.aOwnedTextSessionBindingEpoch!=a.candidate.bindingEpoch ||
        c.aObservedAckSequence!=a.acceptedSequence || c.aObservedAckVersion!=a.acceptedVersion ||
        c.aNodeId!=a.candidate.nodeId || c.aResourceId!=a.candidate.resourceId ||
        !NSEqualRanges(c.aSelection,a.selection)) return NO;
    // Verify the original produced sequence up to this particular successor.
    // A later sequence cannot hide a missing predecessor behind >=.
    uint64_t previous=active.inputSequence;
    for (CJGuiInternalQueuedInteraction *item in ctx.pendingInteractions) {
        if (item.afterCaretTextInput.branch==branch) {
            if (!item.afterCaretTextInput.origin || item.afterCaretTextInput.previousSequence!=previous)
                return NO;
            if (item==queued) return YES;
        } else if (item.caretInputBranch==branch) {
            if (previous==UINT64_MAX || item.inputSessionGeneration!=ctx.sessionGeneration ||
                item.inputPreviousSequence!=previous || item.inputSequence!=previous+1 ||
                !item.caretInputOrigin) return NO;
            if (item==queued) return YES;
            previous=item.inputSequence;
        }
    }
    return NO;
}

typedef enum CjguiPresentInputDisposition {
    CjguiPresentNoActualInput=0,
    CjguiPresentDispatchOriginalA=1,
    CjguiPresentSuccessorWaitingThisB=2,
    CjguiPresentConflictedInput=3,
} CjguiPresentInputDisposition;
static CjguiPresentInputDisposition CjguiPresentInputDispositionOnMain(
    CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *candidate);
static BOOL CjguiOriginalActivationPrecedesIndependentSelection(
    CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *candidate);
static void CjguiTraceSelectionActivationOrdering(CJGuiInternalSession *ctx,uint64_t transferId);

static BOOL CjguiPreparedHandoffHasOriginalACustody(CJGuiInternalSession *ctx,CjguiOwnerSelectionHandoff *h,CjguiSelectionTransferCapsule *c);
static BOOL CjguiOwnerHandoffAuthorizesCandidateSourceWithCustody(CJGuiInternalSession *ctx,
    int64_t targetOwnerVersion,int64_t targetSelectionRevision,CjguiSelectionTransferCapsule *candidate) {
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    return h.valid && h.sealed && !h.completed && h.document.length>0 &&
        h.generation==ctx.sessionGeneration && h.branch.valid && ctx.caretInputBranch==h.branch &&
        h.afterVersion==targetOwnerVersion && h.choiceRevision==targetSelectionRevision &&
        h.presentationBeforeVersion==h.sourceReceiptOwnerVersion && CjguiOwnerHandoffHasPresentationSource(h) && h.sourceReceiptOwnerRevision>=0 &&
        ctx.selectionReceiptOwnerVersion==h.sourceReceiptOwnerVersion &&
        ctx.selectionReceiptOwnerRevision==h.sourceReceiptOwnerRevision &&
        ctx.selectionReceiptTransferId==h.initialA.candidate.nonce &&
        h.contextEpoch==h.initialA.candidate.contextEpoch &&
        h.windowToken==h.initialA.candidate.windowInstanceToken &&
        h.bindingEpoch==ctx.ownedTextSessionBindingEpoch &&
        (CjguiFrozenCaretSourceMatchesActual(ctx,h.branch.result) ||
         (candidate && CjguiPreparedHandoffHasOriginalACustody(ctx,h,candidate))) &&
        (!h.rangeNonce || (ctx.installedRangeBasis.candidate.nonce==h.rangeNonce &&
            ctx.installedRangeObservedAckSequence>=h.cutoffRange &&
            ctx.installedRangeObservedAckVersion==h.afterVersion &&
            h.branch.result.acceptedVersion==h.afterVersion));
}
static BOOL CjguiOwnerHandoffAuthorizesCandidateSource(CJGuiInternalSession *ctx,
    int64_t targetOwnerVersion,int64_t targetSelectionRevision) {
    return CjguiOwnerHandoffAuthorizesCandidateSourceWithCustody(ctx,targetOwnerVersion,targetSelectionRevision,nil);
}

// Preparation still requires original A. Producers arriving after the real
// commit instead prove the B saved by that very selector's installation.
typedef enum CjguiOwnerProducerPhase {
    CjguiOwnerProducerInvalid=0,
    CjguiOwnerProducerOriginalA=1,
    CjguiOwnerProducerInstalledOwnB=2,
} CjguiOwnerProducerPhase;
static BOOL CjguiInputProxyIsFirstResponder(CJGuiInternalComposableSceneOverlay *overlay);
static BOOL CjguiOriginalCommandSnapshotsEqual(CjguiCaretInputSnapshot *a,CjguiCaretInputSnapshot *b);

static BOOL CjguiIsSourcePointerSelection(CJGuiInternalQueuedInteraction *event) {
    return event.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE &&
        (event.installedSourcePointerSelection || [event.formText hasPrefix:@"source_reading_click:"]);
}

#include "cjgui_macos_owner_handoff_admission.inc"

// AppKit owns the event queue from beginDraggingSession through the source's
// ended callback. A CJGUI window pump in the same process must not dequeue
// the mouse-up (including when it belongs to a different CJGUI window).
// All mutations and the pump below run on the process main thread.
static NSUInteger gCjguiActiveDataTransferDragSessions = 0;
static uint64_t gCjguiNextSessionGeneration = 1;
static char CJGuiSessionWindowAssociationKey;
static char CJGuiMenuCommandOriginAssociationKey;
// The launcher installs NSApplication.run for this process. Permission to
// marshal work may be gated by tests; ownership of NSEvent never changes.
static _Atomic(bool) gCjguiLauncherOwnsEventLoop;
// Standard Quit may reach AppKit several times before the Cangjie application
// worker gets its next bounded turn. Retain only one process-level intent;
// completion is acknowledged by that owner after it accepts or rejects.
static _Atomic(bool) gCjguiApplicationExitRequestPending;
static _Atomic(bool) gCjguiApplicationExitRequestWasUnkeyed;
static _Atomic(uint32_t) gCjguiApplicationExitLifecycleOwnerCount;

// Modifier state belongs to the pointer gesture that produced an intent, not
// to the session. An activation queued by a mouse press/complete carries the
// modifiers observed for that gesture; a keyboard or accessibility activation
// carries none, so it can never inherit the Command/Shift of an earlier mouse
// click. `session.pointerModifierFlags` is still refreshed by every pointer
// event, and only pointer-originated enqueues copy it onto their own intent.
static void CjguiStampPointerModifiersOnQueuedInteraction(CJGuiInternalSession *session,
                                                          uint32_t kind, uint32_t nodeIndex) {
    if (!session || session.destroyed) return;
    CJGuiInternalQueuedInteraction *last = session.pendingInteractions.lastObject;
    if (!last || last.kind != kind || last.recordIndex != nodeIndex) return;
    last.modifierFlags = session.pointerModifierFlags;
}

// The same rule for keyboard-produced intents: a navigation/select-all queued
// by a keyDown carries the modifiers observed on THAT key event (Shift extends
// a range, Command selects all), while a programmatic or accessibility enqueue
// keeps zero and can never inherit an earlier gesture's state.
// A mouse-down on a pointer-reporting, non-input node must carry WHERE it
// happened: the controller resolves the display offset from that point through
// the framework's hit test, so an ACTIVATE without coordinates is useless.
static void CjguiCapturePrecisePointer(CJGuiInternalQueuedInteraction *interaction,
                                       CJGuiInternalComposableSceneNode *node, NSPoint point);

static void CjguiStampPointerPositionOnQueuedInteraction(CJGuiInternalSession *session,
                                                         uint32_t kind, uint32_t nodeIndex,
                                                         NSPoint point) {
    if (!session || session.destroyed) return;
    CJGuiInternalQueuedInteraction *last = session.pendingInteractions.lastObject;
    if (!last || last.kind != kind || last.recordIndex != nodeIndex) return;
    if (nodeIndex >= session.composableNodes.count) return;
    CjguiCapturePrecisePointer(last, session.composableNodes[nodeIndex], point);
}

// Focus is enqueued before the paired selection/activation record, so stamp
// the most recent matching focus record rather than assuming it is still the
// FIFO tail. Used only by the overlay's physical mouse-down path.
static void CjguiStampPointerPositionOnRecentQueuedInteraction(CJGuiInternalSession *session,
                                                               uint32_t kind, uint32_t nodeIndex,
                                                               NSPoint point, NSUInteger firstPendingIndex) {
    if (!session || session.destroyed || nodeIndex >= session.composableNodes.count) return;
    for (NSInteger index = (NSInteger)session.pendingInteractions.count - 1;
         index >= (NSInteger)firstPendingIndex; index--) {
        CJGuiInternalQueuedInteraction *interaction = session.pendingInteractions[(NSUInteger)index];
        if (interaction.kind == kind && interaction.recordIndex == nodeIndex &&
            interaction.projectionVersion == session.composableSceneVersion) {
            CjguiCapturePrecisePointer(interaction, session.composableNodes[nodeIndex], point);
            return;
        }
    }
}

static BOOL CjguiInteractionHasOwnerReceiptPolicy(CJGuiInternalQueuedInteraction *input) {
    return input.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
        input.commandSource.isValid && input.commandSource.completionPolicy==1;
}

static BOOL CjguiIsTextHistoryShortcut(NSString *shortcut) {
    return [shortcut isEqualToString:@"shortcut:command+z"] ||
        [shortcut isEqualToString:@"shortcut:shift+command+z"];
}

static BOOL CjguiInteractionIsTextHistory(CJGuiInternalQueuedInteraction *interaction) {
    return interaction.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
        CjguiIsTextHistoryShortcut(interaction.formText);
}

static void CjguiStampKeyboardModifiersOnQueuedInteraction(CJGuiInternalSession *session,
                                                           uint32_t kind, uint32_t nodeIndex,
                                                           NSEventModifierFlags flags) {
    if (!session || session.destroyed) return;
    CJGuiInternalQueuedInteraction *last = session.pendingInteractions.lastObject;
    if (!last || last.kind != kind || last.recordIndex != nodeIndex) return;
    last.modifierFlags = (int64_t)flags;
    // Physical caret keys and text history commands share the same owner
    // prefix. A window command without an actual text installation retains
    // its strict captured-scene route and has no text provenance.
    BOOL history = CjguiInteractionIsTextHistory(last) || CjguiInteractionHasOwnerReceiptPolicy(last);
    BOOL caret = kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE &&
        ([last.formText isEqualToString:@"up"] || [last.formText isEqualToString:@"down"] ||
         [last.formText isEqualToString:@"left"] || [last.formText isEqualToString:@"right"] ||
         [last.formText isEqualToString:@"deleteBackward"] || [last.formText isEqualToString:@"deleteForward"] ||
         [last.formText isEqualToString:@"select_all"] ||
         CjguiIsSourcePointerSelection(last));
    if (!caret && !history) return;
    // Ordinary single-line range sessions use the existing plain-intent
    // route. They have no installed source-selection receipt from which an
    // owner caret handoff could be certified. Decide before allocating any
    // provenance: an invented caret sequence makes a legitimate delete fail
    // at the common owner handoff gate. An installed/pending source or live
    // prefix must keep its strict completion contract, even on this node kind.
    if (caret && last.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
        session.ownedTextSessionEnabled &&
        last.nodeId == session.ownedTextSessionNodeId &&
        last.resourceId == session.ownedTextSessionResourceId &&
        last.nodeKind == session.ownedTextSessionNodeKind &&
        !session.installedRangeBasis && !session.installedRangeCandidate &&
        !session.installedRangeProvisional && !session.activeCaretNavigation &&
        !session.ownerSelectionHandoff.valid && !session.caretInputBranch.valid) return;
    if (history && !(session.ownerSelectionHandoff.valid && !session.ownerSelectionHandoff.completed) &&
        !CjguiInstalledRangeBasisMatchesActual(session,session.composableSceneOverlay) &&
        !session.activeCaretNavigation.caretInputBranch.valid) return;
    if (session.lastVerticalInputSequence == UINT64_MAX || !session.sessionGeneration) {
        // The key has not yet escaped the FIFO. Remove this exact tail item
        // rather than deliver an unidentifiable event after sequence exhaustion.
        [session.pendingInteractions removeLastObject];
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return;
    }
    last.inputSessionGeneration = session.sessionGeneration;
    last.inputPreviousSequence = session.lastVerticalInputSequence;
    last.inputSequence = session.lastVerticalInputSequence + 1;
    last.caretInputOriginalSceneVersion = last.projectionVersion;
    last.caretInputOriginalNodeId = last.nodeId;
    last.caretInputOriginalResourceId = last.resourceId;
    last.caretInputOriginalNodeKind = last.nodeKind;
    session.lastVerticalInputSequence = last.inputSequence;
    CjguiOwnerSelectionHandoff *ownerH=session.ownerSelectionHandoff;
    if(ownerH.valid && !ownerH.completed) {
        CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(session);
        const char *reason="none";
        CjguiOwnerProducerPhase phase=CjguiOwnerHandoffProducerPhase(session,ownerH,&reason);
        CjguiTraceOwnerProducerPhaseOnce(session,ownerH,phase,reason,2);
        if(!actual || phase==CjguiOwnerProducerInvalid) {
            CjguiTraceOwnerHandoffProducerIdentity(session,ownerH,actual);
            CjguiRetireOwnerHandoff(session,ownerH,"producer_binding_changed");
            [session.pendingInteractions removeObject:last];return;
        }
        last.ownerHandoff=ownerH;last.caretInputOrigin=actual;last.caretInputBranch=ownerH.branch;
        last.originalOwnerHandoffIdentity=ownerH.identity;
        ownerH.branch.lastProducedSequence=last.inputSequence;
        fprintf(stderr,"CJGUI_OWNER_HANDOFF_INPUT id=%llu kind=caret seq=%llu previous=%llu original_A=%lld\n",
            (unsigned long long)ownerH.identity,(unsigned long long)last.inputSequence,
            (unsigned long long)last.inputPreviousSequence,(long long)actual.acceptedVersion);
    } else if (CjguiPendingOwnerCaretSource(session)) {
        // The owner already accepted the predecessor, but its target scene
        // may omit this still-installed responder while B prepares. Capture
        // this producer's actual A and keep it behind that same prefix.
        CjguiCaretInputSnapshot *a=CjguiPendingOwnerCaretSource(session);
        CjguiCaretInputBranch *branch=session.activeCaretNavigation.caretInputBranch;
        if(!branch.valid || branch!=session.caretInputBranch ||
            !CjguiFrozenCaretSourceMatchesActual(session,a)) {
            CjguiRejectCaretInputBranch(session,branch,"parked_selector_origin_changed");
            [session.pendingInteractions removeObject:last];return;
        }
        last.caretInputBranch=branch;last.caretInputOrigin=CjguiCaptureCaretInputSnapshot(session);
        branch.lastProducedSequence=last.inputSequence;
    } else if (CjguiInstalledRangeBasisMatchesActual(session,session.composableSceneOverlay)) {
        CjguiCaretInputBranch *branch=session.caretInputBranch;
        BOOL hasHeldText=NO;
        for(CJGuiInternalQueuedInteraction *item in session.pendingInteractions)
            if(item.afterCaretTextInput.branch==branch && branch) { hasHeldText=YES; break; }
        // A history command made by an already-certified original key keeps
        // that branch so its waiting raw successors can follow the receipt.
        CjguiOriginalCommandKey *original=session.interpretingOriginalCommandKey;
        BOOL interpretingOwnerEdit=original.dependency==CjguiOriginalKeyOwnerEdit &&
            session.materializingAfterCaretBranch==branch;
        BOOL interpretingPointerKey=NO;
        NSString *pointerArrow=caret && original.dependency==CjguiOriginalKeyPointerEnd ?
            CjguiPlainCaretArrowIntent(original.event) : nil;
        if(original.dependency==CjguiOriginalKeyPointerEnd &&
            (history || (pointerArrow && [last.formText isEqualToString:pointerArrow]))) {
            BOOL producedHere=last.inputProductionInvocation &&
                last.inputProductionInvocation==session.materializationInvocation &&
                last.inputProductionInvocation==session.callbackProductionInvocation;
            BOOL sameBranch=branch && original.branch==branch && session.materializingAfterCaretBranch==branch;
            BOOL currentSource=sameBranch && (!history || original.publicationB==branch.result) &&
                CjguiCompletedOriginalPointerSourceIsCurrent(session,original,original.event,
                    original.completedHandoff,branch.result);
            interpretingPointerKey=producedHere && currentSource && original.event.type==NSEventTypeKeyDown;
            if(history && getenv("CJGUI_COMMAND_ORIGIN_TRACE"))fprintf(stderr,
                "CJGUI_POINTER_HISTORY_BRANCH mono_ns=%llu key=%u event_time=%.9f scene=%llu "
                "sequence=%llu previous=%llu producer=%d same_branch=%d actual_source=%d "
                "initial_owner=%lld current_owner=%lld installation=%llu continued=%d\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(),original.event.keyCode,original.event.timestamp,
                (unsigned long long)session.composableSceneVersion,(unsigned long long)last.inputSequence,
                (unsigned long long)last.inputPreviousSequence,producedHere,sameBranch,currentSource,
                (long long)branch.origin.acceptedVersion,(long long)branch.result.acceptedVersion,
                (unsigned long long)branch.result.candidate.nonce,interpretingPointerKey);
        }
        if(!branch || !branch.valid ||
            (branch.lastProducedSequence==branch.settledSequence && !hasHeldText &&
             !interpretingOwnerEdit && !interpretingPointerKey)) {
            CjguiCaretInputSnapshot *origin=CjguiCaptureCaretInputSnapshot(session);
            if(origin) {
                branch=[CjguiCaretInputBranch new];
                branch.origin=origin;branch.result=origin;branch.valid=YES;
                branch.settledSequence=last.inputPreviousSequence;
                session.caretInputBranch=branch;
            }
        }
        if(branch && branch.valid) {
            last.caretInputBranch=branch;
            last.caretInputOrigin=CjguiCaptureCaretInputSnapshot(session);
            branch.lastProducedSequence=last.inputSequence;
        }
    }
    if(CjguiInteractionHasOwnerReceiptPolicy(last))
        fprintf(stderr,"CJGUI_OWNER_COMMAND_CAPTURE mono_ns=%llu generation=%llu sequence=%llu previous=%llu scene=%llu origin_owner=%lld policy=1\n",
            (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)last.inputSessionGeneration,
            (unsigned long long)last.inputSequence,(unsigned long long)last.inputPreviousSequence,
            (unsigned long long)last.projectionVersion,(long long)last.commandSource.ownerVersion);
    if (getenv("CJGUI_CARET_FINISH_TRACE")) {
        CjguiCaretInputSnapshot *origin = last.caretInputOrigin ?: last.caretInputBranch.origin;
        fprintf(stderr, "CJGUI_CARET_INPUT_ORIGIN sequence=%llu previous=%llu intent=%s "
            "generation=%llu origin_present=%d origin_version=%lld ack_version=%lld "
            "nonce=%llu context=%llu binding=%llu scene=%llu node=%llu\n",
            (unsigned long long)last.inputSequence, (unsigned long long)last.inputPreviousSequence,
            last.formText.UTF8String ?: "", (unsigned long long)last.inputSessionGeneration,
            origin != nil, (long long)(origin ? origin.acceptedVersion : -1),
            (long long)session.installedRangeObservedAckVersion,
            (unsigned long long)origin.candidate.nonce,
            (unsigned long long)origin.candidate.contextEpoch,
            (unsigned long long)origin.candidate.bindingEpoch,
            (unsigned long long)last.projectionVersion, (unsigned long long)last.nodeId);
    }
}

// The source-input transaction still owns its externally retained slots.
static NSUInteger CjguiReservedInteractionSlots(CJGuiInternalSession *session) {
    return session.installedRangeSlotsReserved + session.rejectedAfterCaretInputs.count +
        session.exportedCaretRecoveryBytes.count +
        (session.ownerSelectionHandoff.valid && !session.ownerSelectionHandoff.completed
            ? MAX((NSUInteger)1, session.ownerSelectionHandoff.ownerReceiptDepth) : 0) +
        (session.activeCaretNavigation.ownerCommandReservedBytes ? 1 : 0);
}

static NSUInteger CjguiPendingInteractionOccupancy(CJGuiInternalSession *session) {
    return [session.pendingInteractions occupancyIncludingReservedSlots:CjguiReservedInteractionSlots(session)];
}

static BOOL CjguiEnqueueInteraction(CJGuiInternalSession *session,
    uint32_t kind, uint32_t recordIndex, NSString *formText,
    uint32_t selectionStart, uint32_t selectionEnd) {
    if (!session || session.destroyed) return NO;
    BOOL accepted = [session.pendingInteractions enqueueFormKind:kind recordIndex:recordIndex text:formText
        selectionStart:selectionStart selectionEnd:selectionEnd reservedSlots:CjguiReservedInteractionSlots(session)];
    CjguiOwnerPumpTicketNoteWork(session);
    return accepted;
}

// Diagnostic scope is synchronous on the native callback thread only.
static _Atomic uint64_t gCjguiInputTraceNext = 1;
static _Atomic uint32_t gCjguiCloseDelegateTraceRows;
static BOOL CjguiCloseLifecycleTraceEnabled(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{ const char *value = getenv("CJGUI_CLOSE_LIFECYCLE_TRACE"); enabled = value && strcmp(value, "1") == 0; });
    return enabled;
}
static void CjguiCloseDelegateTrace(const char *stage, uint64_t session) {
    if (!CjguiCloseLifecycleTraceEnabled()) return;
    if (atomic_fetch_add_explicit(&gCjguiCloseDelegateTraceRows, 1, memory_order_relaxed) >= 64) return;
    fprintf(stderr, "CJGUI_CLOSE_LIFECYCLE scope=delegate stage=%s session=%llu\n", stage, (unsigned long long)session);
}
static _Thread_local CjguiInternalInputTrace gCjguiInputTraceScope;
static _Thread_local unsigned gCjguiInputTraceDepth;
static char gCjguiInputTraceEventKey;
static BOOL CjguiInputTraceEnabled(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{ enabled = getenv("CJGUI_INPUT_LINK_TRACE") != NULL; });
    return enabled;
}
static CjguiInternalInputTrace CjguiInputTraceNew(CJGuiInternalSession *ctx, uint64_t origin) {
    CjguiInternalInputTrace t = {0};
    if (!CjguiInputTraceEnabled() || !ctx || !ctx.sessionGeneration) return t;
    uint64_t id = atomic_fetch_add(&gCjguiInputTraceNext, 1);
    if (id == 4097) fprintf(stderr, "CJGUI_INPUT_LINK stage=truncated source=raw\n");
    if (!id || id > 4096) return t;
    t.rawId = id; t.receivedNs = CjguiOwnerTraceNanoseconds(); t.origin = origin; t.sourceSession = ctx.rendererSessionToken; t.sourceGeneration = ctx.sessionGeneration;
    fprintf(stderr, "CJGUI_INPUT_LINK stage=raw session=%llu raw=%llu ns=%llu origin=%llu\n",
        (unsigned long long)t.sourceSession, (unsigned long long)t.rawId,
        (unsigned long long)t.receivedNs, (unsigned long long)t.origin);
    return t;
}
static CjguiInternalInputTrace CjguiInputTraceEvent(CJGuiInternalSession *ctx, NSEvent *event, uint64_t origin) {
    CjguiInternalInputTrace t = {0};
    if (!CjguiInputTraceEnabled() || !ctx || !event) return t;
    NSValue *saved = objc_getAssociatedObject(event, &gCjguiInputTraceEventKey);
    // A repeated delivery may be a replay; do not attribute it to the original raw event.
    if (saved) return t;
    t = CjguiInputTraceNew(ctx, origin);
    if (t.rawId) {
        CGEventRef cg = event.CGEvent;
        uint64_t userdata = cg ? (uint64_t)CGEventGetIntegerValueField(cg, kCGEventSourceUserData) : 0;
        int64_t sourcePid = cg ? CGEventGetIntegerValueField(cg, kCGEventSourceUnixProcessID) : -1;
        BOOL scrollKnown=event.type==NSEventTypeScrollWheel;
        fprintf(stderr, "CJGUI_INPUT_LINK stage=raw_detail session=%llu raw=%llu event_type=%llu key_code=%u userdata_available=%u event_userdata=%llu source_pid=%lld scroll_known=%u scroll_delta_y=%.17g line_delta_y=%.17g scroll_precise=%u\n",
            (unsigned long long)t.sourceSession, (unsigned long long)t.rawId, (unsigned long long)event.type,
            (unsigned)((event.type == NSEventTypeKeyDown || event.type == NSEventTypeKeyUp) ? event.keyCode : 0),
            cg ? 1u : 0u, (unsigned long long)userdata, (long long)sourcePid,scrollKnown?1u:0u,
            scrollKnown?(double)event.scrollingDeltaY:0.0,scrollKnown?(double)event.deltaY:0.0,
            scrollKnown && event.hasPreciseScrollingDeltas?1u:0u);
        CjguiOwnerTraceObserveTargetRaw(t.sourceSession, t.sourceGeneration, t.rawId, t.receivedNs,
            event.type, cg != NULL, userdata, sourcePid);
    }
    if (t.rawId) objc_setAssociatedObject(event, &gCjguiInputTraceEventKey,
        [NSValue valueWithBytes:&t objCType:@encode(CjguiInternalInputTrace)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return t;
}
static CjguiInternalInputTrace CjguiInputTraceEnter(CjguiInternalInputTrace incoming) {
    CjguiInternalInputTrace previous = gCjguiInputTraceScope;
    gCjguiInputTraceScope = gCjguiInputTraceDepth++ ? (CjguiInternalInputTrace){0} : incoming;
    return previous;
}
static void CjguiInputTraceLeave(CjguiInternalInputTrace previous) {
    if (gCjguiInputTraceDepth) --gCjguiInputTraceDepth;
    gCjguiInputTraceScope = previous;
}

static BOOL CjguiEnqueueComposableInteraction(CJGuiInternalSession *session,
                                              uint32_t kind, uint32_t nodeIndex,
                                              NSString *text, NSRange selection) {
    if (!session || session.destroyed) return NO;
    uint64_t nodeId = 0;
    int64_t resourceId = -1;
    uint32_t nodeKind = 0;
    if (kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_RESIZED) {
        if (nodeIndex >= session.composableNodes.count) return NO;
        nodeId = CjguiComposableNodeIdAtIndex(session, nodeIndex);
        resourceId = CjguiComposableNodeResourceIdAtIndex(session, nodeIndex);
        nodeKind = CjguiComposableNodeKindAtIndex(session, nodeIndex);
        if (nodeId == 0) return NO;
    }
    if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
        (nodeId == session.ownedTextSessionNodeId && resourceId == session.ownedTextSessionResourceId &&
         (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
          kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED ||
          kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
          kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
          kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION))) {
        // Retire only private preparation. The original event, FIFO prefix
        // and public restore request are still consumed by their owners.
        CjguiCancelSourceProxyPreparation(session);
    }
    id productionInvocation=nil;
    CjguiOriginalCommandKey *original = session.interpretingOriginalCommandKey;
    CjguiCaretInputSnapshot *originalSource = original.branch.result;
    // AppKit emits the resulting selection synchronously from the retained
    // TEXT key, before its composition terminal is enqueued. Both observations
    // belong ahead of that key's original successors.
    BOOL pointerTextSelection = kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED &&
        nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && original.phase == 1 &&
        (original.dependency == CjguiOriginalKeyPointerMove ||
         original.dependency == CjguiOriginalKeyPointerPresentation) &&
        originalSource.nodeKind == nodeKind && originalSource.candidate.nodeId == nodeId &&
        originalSource.candidate.resourceId == resourceId;
    if(pointerTextSelection || kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
        (kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND &&
         (session.interpretingOriginalCommandKey.dependency==CjguiOriginalKeyOwnerEdit ||
          (session.interpretingOriginalCommandKey.dependency==CjguiOriginalKeyPointerEnd &&
           session.interpretingOriginalCommandKey.completedB)) &&
         session.interpretingOriginalCommandKey.phase==1) ||
        (session.interpretingOriginalCommandKey.dependency==CjguiOriginalKeyModalExit &&
         session.interpretingOriginalCommandKey.phase==1 && session.callbackProductionInvocation &&
         session.callbackProductionInvocation==session.materializationInvocation &&
         (kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
          kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED)))
        productionInvocation=session.callbackProductionInvocation;
    CjguiInteractionIdentity identity = {nodeId, session.composableSceneVersion, resourceId, nodeKind};
    CJGuiInternalQueuedInteraction *coalesced = [session.pendingInteractions coalesceTextKind:kind
        recordIndex:nodeIndex identity:identity invocation:productionInvocation text:text selection:selection];
    if (coalesced) {
        if (CjguiInputTraceEnabled()) coalesced.inputTrace = (CjguiInternalInputTrace){0};
        CjguiOwnerPumpTicketNoteWork(session);
        return YES;
    }
    if (CjguiPendingInteractionOccupancy(session) >= kCjguiPendingInteractionCapacity) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return NO;
    }
    CJGuiInternalQueuedInteraction *interaction =
        [[CJGuiInternalQueuedInteraction alloc] initWithKind:kind recordIndex:nodeIndex
                                               selectionStart:(uint32_t)MIN(selection.location, UINT32_MAX)
                                                 selectionEnd:(uint32_t)MIN(NSMaxRange(selection), UINT32_MAX)
                                                     formText:text nodeId:nodeId projectionVersion:session.composableSceneVersion
                                                   resourceId:resourceId nodeKind:nodeKind];
    if (!interaction) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return NO;
    }
    // Non-pointer enqueue: a keyboard/AX activation, focus transfer or
    // declared shortcut must not inherit an earlier mouse gesture's modifiers.
    // Pointer-originated intents are stamped by their own handler.
    interaction.modifierFlags = 0;
    interaction.physicalProducerNonce=session.physicalProducerDepth ? session.physicalProducerNonce : 0;
    if (CjguiInputTraceEnabled() && gCjguiInputTraceScope.sourceSession == session.rendererSessionToken &&
        gCjguiInputTraceScope.sourceGeneration == session.sessionGeneration)
        interaction.inputTrace = gCjguiInputTraceScope;
    // A retained ordinary insert can emit selection, whole-text and range
    // notifications. They all belong before the next original key/command;
    // none may be overtaken merely because it uses the legacy range seam.
    interaction.inputProductionInvocation=productionInvocation;
    [session.pendingInteractions addObject:interaction];
    CjguiOwnerPumpTicketNoteWork(session);
#ifdef CJGUI_INTERNAL_TESTING
    session.testComposableLastEnqueuedKind = kind;
    session.testComposableLastEnqueuedNodeId = nodeId;
    session.testComposableLastEnqueuedProjectionVersion = session.composableSceneVersion;
    session.testComposableMaxPendingInteractionCount = (uint32_t)MIN(
        UINT32_MAX, MAX((NSUInteger)session.testComposableMaxPendingInteractionCount, session.pendingInteractions.count));
#endif
    return YES;
}

static BOOL CjguiRefuseSourceSelectionInput(CJGuiInternalSession *session, NSString *intent) {
    if (!CjguiSourceInstallPending(session)) return NO;
    for (uint32_t index = 0; index < session.composableNodes.count; ++index) {
        if (CjguiComposableNodeIdAtIndex(session, index) == session.ownedTextSessionNodeId &&
            CjguiComposableNodeResourceIdAtIndex(session, index) == session.ownedTextSessionResourceId &&
            CjguiComposableNodeKindAtIndex(session, index) == session.ownedTextSessionNodeKind) {
            (void)CjguiEnqueueComposableInteraction(session,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE, index,
                [@"selection_install_pending:" stringByAppendingString:intent ?: @"text"], NSMakeRange(0, 0));
            return YES;
        }
    }
    // The new source can be absent from the old accepted scene. Refusal is
    // still an observable FIFO outcome; it cannot address or modify that scene.
    if (CjguiPendingInteractionOccupancy(session) < kCjguiPendingInteractionCapacity) {
        CJGuiInternalQueuedInteraction *notice = [[CJGuiInternalQueuedInteraction alloc]
            initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE
            recordIndex:0 selectionStart:0 selectionEnd:0
            formText:[@"selection_install_pending:" stringByAppendingString:intent ?: @"text"]
            nodeId:session.ownedTextSessionNodeId projectionVersion:session.composableSceneVersion
            resourceId:session.ownedTextSessionResourceId nodeKind:session.ownedTextSessionNodeKind];
        if (notice) {
            [session.pendingInteractions addObject:notice];
            CjguiOwnerPumpTicketNoteWork(session);
        } else {
            session.pendingInputQueueFullNotice = YES;
            CjguiOwnerPumpTicketNoteWork(session);
        }
    } else {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
    }
    return YES;
}


static void CjguiStampActualActivationPair(CJGuiInternalSession *session, NSUInteger firstIndex) {
    if (!session || session.destroyed || session.pendingInteractions.count != firstIndex + 2 ||
        session.nextActivationPairNonce == UINT64_MAX) return;
    CJGuiInternalQueuedInteraction *first = session.pendingInteractions[firstIndex];
    CJGuiInternalQueuedInteraction *second = session.pendingInteractions[firstIndex + 1];
    if (first.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
        (second.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE &&
         second.kind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED) ||
        first.nodeId != second.nodeId || first.resourceId != second.resourceId ||
        first.nodeKind != second.nodeKind || first.projectionVersion != second.projectionVersion) return;
    CjguiInternalActivationPrefix prefix = {
        .sessionGeneration = session.sessionGeneration, .nonce = ++session.nextActivationPairNonce,
        .sceneVersion = first.projectionVersion, .nodeId = first.nodeId, .resourceId = first.resourceId,
        .bindingEpoch = session.ownedTextSessionBindingEpoch, .nodeKind = first.nodeKind,
        .ordinal = 1, .secondKind = second.kind, .memberCount = 2, .memberKind = first.kind,
    };
    first.activationPrefix = prefix;
    prefix.ordinal = 2;
    prefix.memberKind = second.kind;
    second.activationPrefix = prefix;
}

// Preflight this callback's actual bounded tail before assigning any prefix.
static void CjguiSealPhysicalPressPrefix(CJGuiInternalSession *ctx, NSUInteger first,
    uint64_t nonce, uint64_t generation, uint64_t scene, uint64_t binding, uint64_t dequeue) {
    if (!ctx) return;
    NSUInteger count=ctx.pendingInteractions.count;
    CJGuiInternalQueuedInteraction *terminal=ctx.physicalProducerTerminal;
    if (ctx.destroyed || ctx.physicalProducerContaminated || !nonce ||
        ctx.sessionGeneration!=generation || ctx.composableSceneVersion!=scene ||
        ctx.ownedTextSessionBindingEpoch!=binding || ctx.inputDequeueSerial!=dequeue ||
        dequeue==UINT64_MAX || first>=count || count-first>kCjguiPendingInteractionCapacity ||
        !terminal || terminal!=ctx.pendingInteractions.lastObject ||
        terminal.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN) return;
    for (NSUInteger i=first; i<count; ++i) {
        CJGuiInternalQueuedInteraction *member=ctx.pendingInteractions[i];
        BOOL last=i+1==count;
        BOOL allowed=last ? member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN :
            (member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_ENTER ||
             member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_HOVER_LEAVE ||
             member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
             member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL);
        if (!allowed || member.physicalProducerNonce!=nonce || member.activationPrefix.nonce ||
            member.projectionVersion!=scene || !member.nodeId ||
            (member.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL && !member.bindingEpoch)) return;
    }
    for (NSUInteger i=first; i<count; ++i) {
        CJGuiInternalQueuedInteraction *member=ctx.pendingInteractions[i];
        member.activationPrefix=(CjguiInternalActivationPrefix){
            .sessionGeneration=generation,.nonce=nonce,.sceneVersion=member.projectionVersion,
            .nodeId=member.nodeId,.resourceId=member.resourceId,.bindingEpoch=binding,
            .nodeKind=member.nodeKind,.ordinal=(uint32_t)(i-first+1),
            .secondKind=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_BEGIN,
            .memberCount=(uint32_t)(count-first),.memberKind=member.kind };
    }
}

static CJGuiInternalQueuedInteraction *CjguiEnqueueCompositionPhase(CJGuiInternalSession *session, uint32_t phase,
                                         uint32_t nodeIndex, NSString *text, NSRange inner,
                                         int64_t replacementStart, int64_t replacementLength,
                                         int64_t markedStart, int64_t markedLength,
                                         uint64_t compositionId, uint64_t bindingEpoch) {
    if (!session || session.destroyed) return nil;
    if (CjguiPendingInteractionOccupancy(session) >= kCjguiPendingInteractionCapacity) {
        // A dropped terminal is never treated as delivered: the same notice the
        // ordinary path raises tells the owner the edit did not reach it.
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return nil;
    }
    CJGuiInternalQueuedInteraction *interaction =
        [[CJGuiInternalQueuedInteraction alloc] initWithKind:
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION
            recordIndex:nodeIndex
            selectionStart:(uint32_t)MIN(inner.location, UINT32_MAX)
            selectionEnd:(uint32_t)MIN(NSMaxRange(inner), UINT32_MAX)
            formText:text
            nodeId:CjguiComposableNodeIdAtIndex(session, nodeIndex)
            projectionVersion:session.composableSceneVersion
            resourceId:CjguiComposableNodeResourceIdAtIndex(session, nodeIndex)
            nodeKind:CjguiComposableNodeKindAtIndex(session, nodeIndex)];
    if (!interaction) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        return nil;
    }
    interaction.modifierFlags = 0;
    interaction.compositionPhase = phase;
    interaction.replacementStart16 = replacementStart;
    interaction.replacementLength16 = replacementLength;
    interaction.markedStart16 = markedStart;
    interaction.markedLength16 = markedLength;
    interaction.compositionId = compositionId;
    interaction.bindingEpoch = bindingEpoch;
    interaction.inputProductionInvocation=session.callbackProductionInvocation;
    [session.pendingInteractions addObject:interaction];
    CjguiOwnerPumpTicketNoteWork(session);
#ifdef CJGUI_INTERNAL_TESTING
    session.testComposableLastEnqueuedKind = interaction.kind;
    session.testComposableLastEnqueuedNodeId = interaction.nodeId;
    session.testComposableLastEnqueuedProjectionVersion = session.composableSceneVersion;
    session.testComposableMaxPendingInteractionCount = (uint32_t)MIN(
        UINT32_MAX, MAX((NSUInteger)session.testComposableMaxPendingInteractionCount, session.pendingInteractions.count));
#endif
    return interaction;
}

// Bodies live after the overlay/scene-node interfaces; these forward
// declarations keep the enqueue helpers in their existing section.
static NSInteger CjguiIndexOfComposableNodeIdentity(CJGuiInternalComposableSceneOverlay *overlay,
                                                    uint64_t nodeId, int64_t resourceId,
                                                    uint32_t nodeKind);
static BOOL CjguiEmitProxyCompositionPhase(CJGuiInternalComposableInputProxy *proxy, uint32_t phase,
                                           NSString *text, NSRange inner, NSRange replacement,
                                           NSRange marked);

// The text an NSTextInputClient argument carries. The protocol declares `id`
// because an attributed string is allowed for richer input; the composition
// record always needs its plain string.
static NSString *CjguiInputArgumentText(id string) {
    if ([string isKindOfClass:[NSAttributedString class]]) return [(NSAttributedString *)string string];
    if ([string isKindOfClass:[NSString class]]) return (NSString *)string;
    return nil;
}

// AppKit resolves a not-specified replacement range BEFORE mutating: the
// current marked range while composing, otherwise the selection. Recording the
// resolution keeps the session's frozen owner range comparable with what the
// platform actually replaces.
static NSRange CjguiResolvedPlatformReplacement(NSTextView *proxy, NSRange replacementRange) {
    if (replacementRange.location != NSNotFound) return replacementRange;
    if (proxy.hasMarkedText) return proxy.markedRange;
    return proxy.selectedRange;
}

#ifdef CJGUI_INTERNAL_TESTING
static uint64_t CjguiTestUtf8ByteCount(NSString *value) {
    NSData *bytes = [(value ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
    return bytes ? (uint64_t)bytes.length : 0;
}

static BOOL CjguiTestIsDataTransferKind(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_COPY ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_PASTE ||
        kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_DROP;
}

static uint64_t CjguiTestTransferItemRetainedBytes(CJGuiInternalComposableDataTransferItem *item) {
    if (!item) return 0;
    return CjguiTestUtf8ByteCount(item.format) + CjguiTestUtf8ByteCount(item.payload) +
        item.binaryPayload.length +
        CjguiTestUtf8ByteCount(item.sourceKind) + CjguiTestUtf8ByteCount(item.sourceIdentity);
}

static uint64_t CjguiTestTransferSourcePayloadBytes(NSArray<CJGuiInternalComposableDataTransferItem *> *items) {
    uint64_t total = 0;
    for (CJGuiInternalComposableDataTransferItem *item in items) {
        if (item.item.role == CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE) {
            total += CjguiTestUtf8ByteCount(item.payload) + item.binaryPayload.length;
        }
    }
    return total;
}

static uint64_t CjguiTestTransferDeclarationBytes(NSArray<CJGuiInternalComposableDataTransferItem *> *items) {
    uint64_t total = 0;
    for (CJGuiInternalComposableDataTransferItem *item in items) {
        total += CjguiTestTransferItemRetainedBytes(item);
    }
    return total;
}

static uint64_t CjguiTestTransferFifoBytes(CJGuiInternalSession *session, uint32_t *outEvents) {
    uint64_t total = 0;
    uint32_t events = 0;
    if (session) {
        for (CJGuiInternalQueuedInteraction *interaction in session.pendingInteractions) {
            if (!CjguiTestIsDataTransferKind(interaction.kind)) continue;
            events += 1;
            total += CjguiTestUtf8ByteCount(interaction.formText) + interaction.dataTransferBytes.length +
                CjguiTestUtf8ByteCount(interaction.dataTransferFormat) +
                CjguiTestUtf8ByteCount(interaction.dataTransferSourceKind) +
                CjguiTestUtf8ByteCount(interaction.dataTransferSourceIdentity);
        }
    }
    if (outEvents) *outEvents = events;
    return total;
}

static void CjguiUpdateTestDataTransferRetentionPeaks(CJGuiInternalSession *session) {
    if (!session) return;
    uint64_t source = CjguiTestTransferSourcePayloadBytes(session.composableDataTransferItems);
    uint64_t accepted = CjguiTestTransferDeclarationBytes(session.composableDataTransferItems);
    uint64_t candidate = CjguiTestTransferDeclarationBytes(session.stagedComposableDataTransferItems);
    uint32_t fifoEvents = 0;
    uint64_t fifoBytes = CjguiTestTransferFifoBytes(session, &fifoEvents);
    session.testDataTransferSourcePeakBytes = MAX(session.testDataTransferSourcePeakBytes, source);
    session.testDataTransferAcceptedPeakBytes = MAX(session.testDataTransferAcceptedPeakBytes, accepted);
    session.testDataTransferCandidatePeakBytes = MAX(session.testDataTransferCandidatePeakBytes, candidate);
    session.testDataTransferFifoPeakEvents = (uint32_t)MIN(UINT32_MAX,
        MAX((NSUInteger)session.testDataTransferFifoPeakEvents, (NSUInteger)fifoEvents));
    session.testDataTransferFifoPeakBytes = MAX(session.testDataTransferFifoPeakBytes, fifoBytes);
}
#endif

// ---- generic composable-scene data and native projection ----

// Error-only attribution for the existing bounded preparation paths. The
// status and admission limits stay unchanged; a refusal needs its actual
// producer location before it can be classified as capacity or retirement.
static CjguiInternalRendererStatus CjguiTextPreparationBudgetRefusal(
    const char *site, unsigned line) {
    if (getenv("CJGUI_TEXT_PREPARE_TRACE")) {
        uint64_t tid = 0;
        int identityStatus = pthread_threadid_np(NULL, &tid);
        fprintf(stderr, "CJGUI_TEXT_BUDGET_REFUSED mono_ns=%llu turn=%llu "
            "thread=%llu identity_status=%d site=%s line=%u\n",
            (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
            (unsigned long long)CjguiOwnerTraceCurrentTurn(),
            (unsigned long long)tid, identityStatus, site, line);
    }
    return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
}

@class CjguiPreparedTextNodeLayout;   // 2026-09-26 B2:accepted 文本几何索引(前置声明)

@class CjguiPreparedStaticRasterValidation;

@interface CJGuiInternalComposableSceneNode : NSObject <CjguiMacAccessibilityNode, CjguiMacPresentedHitSource>
@property(nonatomic, strong) CjguiPreparedStaticRasterValidation *preparedStaticRasterValidation;
@property(nonatomic,strong) id baseFontLease;
@property(nonatomic,copy) NSArray *runFontLeases;
// The style-run string this node was last staged with. It belongs in the text
// texture key, otherwise a run-only change reuses the previous texture.
@property(nonatomic, copy) NSString *styleRunsSignature;
@property(nonatomic, assign) CjguiInternalRendererComposableNode node;
@property(nonatomic, assign) CjguiInternalRendererComposableGeometry geometry;
@property(nonatomic, copy) NSString *label;
@property(nonatomic, copy) NSString *value;
@property(nonatomic, assign) uint64_t presentedContentIdentity;
// The accepted public semantic identity of this node. It is the exact address a
// human-facing driver or assistant uses to target one instance; the rendered
// label is a projection and two instances can share a caption.
@property(nonatomic, copy) NSString *semanticId;
@property(nonatomic, copy) NSString *semanticBindingKey;
@property(nonatomic, copy) NSString *semanticRowKey;
@property(nonatomic, copy) NSString *semanticParentRowKey;
@property(nonatomic, copy) NSString *semanticLabel;
@property(nonatomic, copy) NSString *semanticHelp;
@property(nonatomic, copy) NSString *imageResourcePath;
@property(nonatomic, copy) NSData *imageEncodedData;
@property(nonatomic, copy) NSString *imageResourceId;
@property(nonatomic, assign) uint64_t imageResourceVersion;
// The declared key can advance while an old texture is intentionally retained
// as a loading fallback. Keep the actual texture provenance separate so a
// cache eviction never relabels that old texture as the new declaration.
@property(nonatomic, copy) NSString *imageTextureCacheKey;
@property(nonatomic, copy) NSString *imageTextureContentKey;
@property(nonatomic, strong) id<MTLTexture> imageTexture;
// Raster text is an implementation-local GPU resource.  It contains no
// writable document state: the composable overlay retains the sole TextKit
// input proxy and redraws this immutable projection when content/style/scale
// changes.
@property(nonatomic, copy) NSString *textTextureCacheKey;
// The per-document multiline viewport is native interaction state, not the
// Cangjie scroll-area projection. Keep it on the scene node so the cached
// text texture key can distinguish equal bodies at different reading offsets.
@property(nonatomic, assign) CGFloat multilineTextureScroll;
// Immutable description of the exact attributed/layout source that produced
// the currently accepted text tiles. It is assigned only after a complete
// raster/upload succeeds and travels with COW clones and rollback snapshots.
@property(nonatomic, strong) id textTextureSourceCredential;
// An omitted transport value was resolved from this preparation's frozen native source.
@property(nonatomic) BOOL preservedValueIsFrozen;
// Observation retains the immutable graph that actually painted the accepted
// textures. The editable source graph can legitimately remain lazy.
@property(nonatomic, strong) id textVisibilityRasterLayout;
@property(nonatomic, assign) CjguiReadonlyTextPaintFacts readonlyTextPaintFacts;
@property(nonatomic, strong) id<MTLTexture> textTexture;
// A large visible text area is split into independently bounded texture
// allocations. Small controls continue to use textTexture directly.
@property(nonatomic, copy) NSArray<id<MTLTexture>> *textTileTextures;
@property(nonatomic, copy) NSArray<NSValue *> *textTileRects;
@property(nonatomic, assign) uint64_t textTextureByteCount;
// Logical scene rectangle represented by textTexture. It may be a clipped
// tile of the node rather than the whole node bounds.
@property(nonatomic, assign) NSRect textTextureRect;
// The rects above are scene coordinates. This accepted origin lets a COW
// candidate match immutable tiles after its integer layout position changes.
@property(nonatomic, assign) NSPoint textTileLayoutOrigin;
// Only the intrinsic typographic extent is memoized. Clip/translation never
// enters this key and remains an accepted-scene calculation on every frame.
@property(nonatomic, copy) NSString *textMeasuredSource;
@property(nonatomic, assign) CGFloat textMeasuredWidth;
@property(nonatomic, assign) double textMeasuredFontSize;
@property(nonatomic, assign) double textMeasuredLetterSpacing;
@property(nonatomic, assign) double textMeasuredLineHeight;
@property(nonatomic, assign) uint32_t textMeasuredFontWeight;
@property(nonatomic, assign) uint32_t textMeasuredFontFamily;
@property(nonatomic, assign) uint32_t textMeasuredNodeKind;
@property(nonatomic, assign) NSSize textMeasuredExtent;
@property(nonatomic, assign) BOOL textMeasureValid;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) uint64_t testTextExtentMeasurementCount;
#endif
// Selection, marked-range and caret pixels are presentation-only geometry.
// They stay in the scene node's existing clip chain and sandwich the immutable
// body texture in painter order, so a caret move never allocates/reuploads the
// body tile or adds a second text/layout owner.
@property(nonatomic, copy) NSArray<NSValue *> *textSelectionRects;
// Nonzero only when these rectangles were precomputed for one accepted
// source-selection transfer. It prevents stale transfer geometry from being
// mistaken for later owner or local-input geometry after a scene change.
@property(nonatomic, assign) uint64_t textSelectionTransferId;
// Selection-background style runs on ordinary TEXT nodes are accepted paint
// decorations. Each item contains an NSValue rect and its explicit NSColor.
@property(nonatomic, copy) NSArray<NSDictionary *> *textDeclaredSelectionDecorations;
@property(nonatomic, copy) NSArray<NSValue *> *textMarkedRects;
@property(nonatomic, assign) NSRect textCaretRect;
// Distinguishes the caret the OWNER declared (accepted-layout geometry, drawn in the
// node's own text colour) from the one the hidden proxy derived for itself (accent
// colour). Both live in `textCaretRect`; only their presentation differs.
@property(nonatomic, assign) BOOL textCaretIsDeclared;
// Blink only gates paint. Keep the accepted rect for hit/IME geometry.
@property(nonatomic, assign) BOOL textCaretHidden;
@property(nonatomic, assign) NSRect textScrollbarRect;
@property(nonatomic, assign) uint32_t index;
@property(nonatomic, strong) CJGuiInternalComposableEffectTarget *effectTarget;
@property(nonatomic, assign) uint32_t effectPlacementPixelX;
@property(nonatomic, assign) uint32_t effectPlacementPixelY;
@property(nonatomic, assign) double effectPlacementExactPixelX;
@property(nonatomic, assign) double effectPlacementExactPixelY;
@property(nonatomic, copy) NSArray<CJGuiInternalComposableSceneNode *> *effectLocalNodes;
@property(nonatomic, copy) NSString *effectLocalPaintInputSignature;
@property(nonatomic, strong) CJGuiInternalComposableEffectTarget *backdropTarget;
// Parsed once from the existing copied `value` string. The retained struct is
// pure scalar geometry, not a Cangjie pointer, Metal buffer or AppKit object.
@property(nonatomic, assign) BOOL hasVectorGeometry;
@property(nonatomic, assign) CjguiInternalComposableVectorGeometry vectorGeometry;
// Shared by unchanged COW nodes. Creating GPU residency or replacing topology
// creates a new private asset, so a submitted node retains exactly what it encoded.
@property(nonatomic, strong) CJGuiInternalVectorAsset *vectorAsset;

// 2026-09-26(B2):把**候选准备期的排版产物**持留在节点上,使其在 accept 后仍可被**只读查询**
// (契约 implementation order 1–2:随 accept 发布不可变几何索引;查询不得新建临时布局)。
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *preparedTextLayout;
@end

@implementation CJGuiInternalComposableSceneNode
@synthesize node=_node,styleRunsSignature=_styleRunsSignature,value=_value;
@synthesize presentedContentIdentity=_presentedContentIdentity;

- (void)setValue:(NSString *)value {
    if (_presentedContentIdentity && _value != value && ![_value isEqualToString:value])
        _presentedContentIdentity = 0;
    _value = [value copy];
}

- (uint64_t)presentedContentIdentity {
    // Candidate clone and presented hit reads are both on AppKit's thread.
    // An unchanged COW node carries the token without retaining its body in
    // the display history.
    if (_node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || !_node.isInteractive || !_value) return 0;
    static uint64_t nextIdentity;
    if (!_presentedContentIdentity && nextIdentity != UINT64_MAX)
        _presentedContentIdentity = ++nextIdentity;
    return _presentedContentIdentity;
}
- (void)setNode:(CjguiInternalRendererComposableNode)value {
    self.baseFontLease=CjguiFontResourceLease(value.fontFamily);
    _node=value;
    if(CjguiFontLifetimeDebugEnabled() && (self.baseFontLease || self.runFontLeases.count))CjguiFontLifetimeDebugTrack(self,0);
}
- (void)setStyleRunsSignature:(NSString *)value {
    NSMutableArray *leases=[NSMutableArray new];
    for(NSString *run in [value componentsSeparatedByString:@";"]){
        NSArray *fields=[run componentsSeparatedByString:@":"];
        if(fields.count<5)continue;
        id lease=CjguiFontResourceLease((uint32_t)[fields[4] longLongValue]);
        if(lease && ![leases containsObject:lease])[leases addObject:lease];
    }
    self.runFontLeases=leases;_styleRunsSignature=[value copy];
    if(CjguiFontLifetimeDebugEnabled() && (self.baseFontLease || self.runFontLeases.count))CjguiFontLifetimeDebugTrack(self,0);
}
@end

static void CjguiTraceSelectionTransferScalar(CJGuiInternalSession *ctx,
    uint64_t transferId, uint64_t ownerTurn, uint64_t sceneVersion,
    uint32_t phase, uint64_t value) {
    if (!ctx || !CjguiOwnerPhaseTraceEnabled()) return;
    (void)CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR,
        ctx.rendererSessionToken, ownerTurn, transferId, value,
        ctx.sessionGeneration, phase, sceneVersion);
}

static void CjguiTraceSelectionTransferInstalled(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *capsule, CjguiInstalledRangeState *basis,
    uint64_t proxyGeneration, uint64_t selectionRevision) {
    if (!ctx || !capsule || !basis || !CjguiOwnerPhaseTraceEnabled()) return;
    uint64_t ownerTurn = CjguiOwnerTraceCurrentTurn();
    uint64_t transferId = capsule.transferId;
    uint64_t sceneVersion = capsule.bSceneVersion;
    ctx.selectionTraceTransferId = transferId;
    ctx.selectionTraceSessionGeneration = ctx.sessionGeneration;
    ctx.selectionTraceOwnerTurn = ownerTurn;
    ctx.selectionTraceSceneVersion = sceneVersion;
    ctx.selectionTraceBindingEpoch = capsule.bBindingEpoch;
    ctx.selectionTraceNodeId = capsule.bNodeId;
    ctx.selectionTraceResourceId = capsule.bResourceId;
    ctx.selectionTraceProjectionVersion = capsule.bProjectionVersion;
    ctx.selectionTraceProxyGeneration = proxyGeneration;
    ctx.selectionTraceSelectionRevision = selectionRevision;
    ctx.selectionTraceStart16 = basis.actualSelectionStart16;
    ctx.selectionTraceEnd16 = basis.actualSelectionEnd16;
    ctx.selectionTraceDrawEncoded = NO;

    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_INSTALLED, 1);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_BINDING_EPOCH, capsule.bBindingEpoch);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_NODE_ID, capsule.bNodeId);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RESOURCE_ID, (uint64_t)capsule.bResourceId);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_PROJECTION_VERSION, capsule.bProjectionVersion);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_PROXY_GENERATION, proxyGeneration);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_REVISION, selectionRevision);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_START16, basis.actualSelectionStart16);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_END16, basis.actualSelectionEnd16);
}

static uint64_t CjguiSelectionTraceMilliPoints(CGFloat value) {
    if (!isfinite(value) || value > (CGFloat)LLONG_MAX / 1000.0 ||
        value < (CGFloat)LLONG_MIN / 1000.0) return UINT64_MAX;
    return (uint64_t)(int64_t)llround(value * 1000.0);
}


static void CjguiCapturePrecisePointer(CJGuiInternalQueuedInteraction *interaction,
                                       CJGuiInternalComposableSceneNode *node, NSPoint point) {
    if (!interaction || !node || !isfinite(point.x) || !isfinite(point.y)) return;
    interaction.pointerX = (int64_t)llround(point.x);
    interaction.pointerY = (int64_t)llround(point.y);
    interaction.precisePointerX = (double)point.x;
    interaction.precisePointerY = (double)point.y;
    interaction.pointerTranslateX = node.geometry.translateX;
    interaction.pointerTranslateY = node.geometry.translateY;
    interaction.hasPrecisePointer = YES;
}

// The retained NSEvent carries its original coordinate lifetime through an
// AppKit responder change or an existing deferred delivery.
static char kCjguiPointerPresentationEventKey;
typedef struct {
    CjguiMacPointerPresentationEvent event;
    NSPoint point;
} CjguiMacPointerPresentationScope;
static _Thread_local CjguiMacPointerPresentationScope gCjguiPointerPresentationScope;

static void CjguiTrackPointerPresentationEvent(CJGuiInternalSession *ctx, NSWindow *window, NSEvent *event) {
    uint32_t kind;
    switch (event.type) {
        case NSEventTypeLeftMouseDown: kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN; break;
        case NSEventTypeLeftMouseDragged: kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE; break;
        case NSEventTypeLeftMouseUp: kind = CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END; break;
        default: return;
    }
    if (!ctx || ctx.destroyed || !ctx.sessionGeneration || event.window != window ||
        objc_getAssociatedObject(event, &kCjguiPointerPresentationEventKey)) return;
    uint64_t generation = 0;
    uint64_t coordinate = cjgui_internal_renderer_coordinate_lifetime(ctx.rendererSessionToken, &generation);
    CjguiMacPointerPresentationEvent origin = {
        .generation = ctx.sessionGeneration,
        .coordinate = generation == ctx.sessionGeneration ? coordinate : 0,
        .layer = (uint64_t)(uintptr_t)(__bridge void *)ctx.view.metalLayer,
        .eventNanoseconds = CjguiFrameCadenceHostNanoseconds(event.timestamp),
        .eventKind = kind,
    };
    NSValue *fact = [NSValue valueWithBytes:&origin objCType:@encode(CjguiMacPointerPresentationEvent)];
    objc_setAssociatedObject(event, &kCjguiPointerPresentationEventKey, fact, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static CjguiMacPointerPresentationEvent CjguiReadPointerPresentationEvent(NSEvent *event) {
    CjguiMacPointerPresentationEvent result = {0};
    NSValue *fact = objc_getAssociatedObject(event, &kCjguiPointerPresentationEventKey);
    [fact getValue:&result size:sizeof(result)];
    return result;
}

static CjguiMacPointerPresentationScope CjguiEnterPointerPresentationScope(NSEvent *event, NSPoint point) {
    CjguiMacPointerPresentationScope previous = gCjguiPointerPresentationScope;
    gCjguiPointerPresentationScope = (CjguiMacPointerPresentationScope){CjguiReadPointerPresentationEvent(event), point};
    return previous;
}

static CjguiMacPointerPresentationEvent CjguiPointerPresentationForQueuedPoint(
    CJGuiInternalSession *session, uint32_t kind, NSPoint point) {
    CjguiMacPointerPresentationScope capture = gCjguiPointerPresentationScope;
    if (capture.event.eventKind == kind && capture.event.generation == session.sessionGeneration &&
        NSEqualPoints(capture.point, point)) return capture.event;
    return (CjguiMacPointerPresentationEvent){0};
}

// Join the existing admitted FIFO identity to the product's consumed event.
// This diagnostic neither allocates an input identity nor changes admission.
static void CjguiTraceAdmittedPointer(CJGuiInternalSession *session,
                                      CJGuiInternalQueuedInteraction *interaction) {
    if (!session || !interaction || interaction.pointerStreamSessionGeneration == 0) return;
    if (CjguiOwnerPhaseTraceEnabled()) {
        uint64_t turn = CjguiOwnerTraceCurrentTurn();
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, session.rendererSessionToken, turn,
            interaction.pointerStreamFirstSequence, interaction.pointerStreamLastSequence,
            interaction.pointerStreamSessionGeneration, 327, interaction.pointerStreamBindingEpoch);
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, session.rendererSessionToken, turn,
            interaction.pointerStreamFirstSequence, interaction.pointerStreamPreviousSequence,
            interaction.pointerStreamSessionGeneration, 328, interaction.pointerStreamPhase);
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, session.rendererSessionToken, turn,
            interaction.pointerStreamFirstSequence, interaction.nodeId,
            interaction.pointerStreamSessionGeneration, 329, interaction.projectionVersion);
        CjguiOwnerTraceAppend(CJGUI_OWNER_TRACE_OBSERVATION_SCALAR, session.rendererSessionToken, turn,
            interaction.pointerStreamFirstSequence, interaction.kind,
            interaction.pointerStreamSessionGeneration, 330, interaction.pointerStreamLastSequence);
    }
    if (getenv("CJGUI_TRACE_POINTER_GEOMETRY") == NULL) return;
    static uint32_t count = 0;
    if (count >= 1024) return;
    count += 1;
    fprintf(stderr, "CJGUI_POINTER_ADMITTED mono_ns=%llu input_key=%llu:%llu:%llu:%llu:%llu "
        "phase=%u node=%llu scene=%llu previous=%llu sample=%u\n",
        (unsigned long long)CjguiOwnerTraceNanoseconds(),
        (unsigned long long)session.rendererSessionToken,
        (unsigned long long)interaction.pointerStreamSessionGeneration,
        (unsigned long long)interaction.pointerStreamBindingEpoch,
        (unsigned long long)interaction.pointerStreamFirstSequence,
        (unsigned long long)interaction.pointerStreamLastSequence,
        interaction.pointerStreamPhase, (unsigned long long)interaction.nodeId,
        (unsigned long long)interaction.projectionVersion,
        (unsigned long long)interaction.pointerStreamPreviousSequence, count);
}

static BOOL CjguiEnqueueComposableCapturedPointerInteraction(CJGuiInternalSession *session,
                                                             uint32_t kind,
                                                             CJGuiInternalComposableSceneNode *node,
                                                             NSPoint point,
                                                             uint64_t gestureEpoch) {
    if (!session || session.destroyed || !node || !isfinite(point.x) || !isfinite(point.y)) return NO;
    BOOL pointerStreamKind = kind >= CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN &&
        kind <= CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL;
    BOOL pointerStreamKnown = pointerStreamKind && gestureEpoch != 0;
    uint64_t streamSequence = 0;
    uint64_t streamPreviousSequence = 0;
    if (pointerStreamKind && !pointerStreamKnown) {
        // An unidentifiable legacy pointer event breaks any active coverage
        // claim. Keep delivering the event through the established FIFO, but
        // require a fresh BEGIN before sequence metadata can become known.
        session.activePointerStreamBindingEpoch = 0;
        session.nextPointerStreamSequence = 0;
    }
    if (pointerStreamKnown) {
        if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN) {
            // The overlay supplies its existing, monotonically allocated
            // gesture binding epoch. Never create a second identity here.
            if (gestureEpoch <= session.lastPointerStreamBindingEpoch) return NO;
            streamSequence = 1;
        } else {
            // An update/terminal can only advance the stream opened by the
            // exact BEGIN epoch. Late callbacks from a prior capture are not
            // admitted into a later stream's sequence.
            if (session.activePointerStreamBindingEpoch != gestureEpoch ||
                session.nextPointerStreamSequence == 0 ||
                session.nextPointerStreamSequence == UINT64_MAX) return NO;
            streamSequence = session.nextPointerStreamSequence;
            streamPreviousSequence = streamSequence - 1;
        }
    }
    uint64_t coordinateSessionGeneration=0;
    uint64_t coordinateEpoch=cjgui_internal_renderer_coordinate_lifetime(
        session.rendererSessionToken,&coordinateSessionGeneration);
    if(!coordinateEpoch) coordinateSessionGeneration=0;
    uint32_t nodeIndex = node.index;
    uint64_t nodeId = node.node.nodeId;
    int64_t resourceId = node.node.resourceId;
    uint32_t nodeKind = node.node.nodeKind;
    // Sparse COW nodes retain the projection version of their first accepted
    // payload. The input FIFO belongs to the currently committed scene,
    // including when it reuses that payload; never stamp the stale node POD.
    uint64_t acceptedVersion = session.composableSceneVersion;
    // A cancelled press names its retained original node even after removal.
    // It terminates routing only and cannot authorize a replacement target.
    BOOL retainedPressTerminal = gestureEpoch != 0 &&
        (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_CANCEL ||
         kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_PRESS_END);
    if (nodeId == 0 || (!retainedPressTerminal && nodeIndex >= session.composableNodes.count)) return NO;
    CJGuiInternalQueuedInteraction *last = session.pendingInteractions.lastObject;
    // Only adjacent updates for exactly one captured identity can merge. A
    // terminal end/cancel is deliberately never coalesced behind a move.
    if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE && last &&
        pointerStreamKnown &&
        last.kind == kind && last.nodeId == nodeId && last.resourceId == resourceId &&
        last.nodeKind == nodeKind && last.projectionVersion == acceptedVersion &&
        last.bindingEpoch == gestureEpoch &&
        last.pointerStreamSessionGeneration == session.sessionGeneration &&
        last.pointerStreamBindingEpoch == gestureEpoch &&
        last.pointerStreamPhase == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE &&
        last.coordinateSessionGeneration == coordinateSessionGeneration &&
        last.coordinateEpoch == coordinateEpoch) {
        CjguiCapturePrecisePointer(last, node, point);
        last.pointerPresentationEvent = CjguiPointerPresentationForQueuedPoint(session, kind, point);
        if (CjguiInputTraceEnabled()) last.inputTrace = (CjguiInternalInputTrace){0};
        last.modifierFlags = session.pointerModifierFlags;
        last.pointerStreamLastSequence = streamSequence;
        if (session.pointerTerminalCustody.lastMove == last)
            CjguiSetPointerMoveDisposition(session.pointerTerminalCustody,last,0);
        session.nextPointerStreamSequence = streamSequence + 1;
        CjguiTraceAdmittedPointer(session, last);
        CjguiOwnerPumpTicketNoteWork(session);
        return YES;
    }
    if (CjguiPendingInteractionOccupancy(session) >= kCjguiPendingInteractionCapacity) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        if (pointerStreamKnown &&
            (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
             kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL)) {
            session.activePointerStreamBindingEpoch = 0;
            session.nextPointerStreamSequence = 0;
        }
        return NO;
    }
    CJGuiInternalQueuedInteraction *interaction =
        [[CJGuiInternalQueuedInteraction alloc] initWithKind:kind recordIndex:nodeIndex
                                               selectionStart:0 selectionEnd:0 formText:@""
                                               nodeId:nodeId projectionVersion:acceptedVersion
                                                   resourceId:resourceId nodeKind:nodeKind];
    if (!interaction) {
        session.pendingInputQueueFullNotice = YES;
        CjguiOwnerPumpTicketNoteWork(session);
        if (pointerStreamKnown &&
            (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
             kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL)) {
            session.activePointerStreamBindingEpoch = 0;
            session.nextPointerStreamSequence = 0;
        }
        return NO;
    }
    CjguiCapturePrecisePointer(interaction, node, point);
    interaction.pointerPresentationEvent = CjguiPointerPresentationForQueuedPoint(session, kind, point);
    interaction.modifierFlags = session.pointerModifierFlags;
    interaction.bindingEpoch = gestureEpoch;
    interaction.coordinateSessionGeneration=coordinateSessionGeneration;
    interaction.coordinateEpoch=coordinateEpoch;
    if (pointerStreamKnown) {
        interaction.pointerStreamSessionGeneration = session.sessionGeneration;
        interaction.pointerStreamBindingEpoch = gestureEpoch;
        interaction.pointerStreamFirstSequence = streamSequence;
        interaction.pointerStreamLastSequence = streamSequence;
        interaction.pointerStreamPreviousSequence = streamPreviousSequence;
        interaction.pointerStreamPhase = kind;
    }
    if (pointerStreamKnown && kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN) {
        CjguiInternalRendererPointerBeginOrigin origin = {
            .sessionGeneration = session.sessionGeneration,
            .coordinateEpoch = coordinateEpoch, .gestureEpoch = gestureEpoch,
            .sceneVersion = acceptedVersion, .nodeId = nodeId, .resourceId = resourceId,
            .nodeKind = nodeKind, .acceptedBindingEpoch = node.node.acceptedBindingEpoch,
        };
        if (!CjguiRetainPointerBeginOrigin(session.rendererSessionToken, origin)) return NO;
    }
    interaction.physicalProducerNonce=session.physicalProducerDepth ? session.physicalProducerNonce : 0;
    if (CjguiInputTraceEnabled() && gCjguiInputTraceScope.sourceSession == session.rendererSessionToken &&
        gCjguiInputTraceScope.sourceGeneration == session.sessionGeneration)
        interaction.inputTrace = gCjguiInputTraceScope;
    [session.pendingInteractions addObject:interaction];
    CjguiRecordPointerTerminalCustody(session,interaction);
    CjguiOwnerPumpTicketNoteWork(session);
    CjguiTraceAdmittedPointer(session, interaction);
    if (pointerStreamKnown) {
        if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN) {
            session.lastPointerStreamBindingEpoch = gestureEpoch;
            session.activePointerStreamBindingEpoch = gestureEpoch;
            session.nextPointerStreamSequence = 2;
        } else if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ||
                   kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_CANCEL) {
            session.activePointerStreamBindingEpoch = 0;
            session.nextPointerStreamSequence = 0;
        } else {
            session.nextPointerStreamSequence = streamSequence + 1;
        }
    }
#ifdef CJGUI_INTERNAL_TESTING
    session.testComposableLastEnqueuedKind = kind;
    session.testComposableLastEnqueuedNodeId = nodeId;
    session.testComposableLastEnqueuedProjectionVersion = acceptedVersion;
    session.testComposableMaxPendingInteractionCount = (uint32_t)MIN(
        UINT32_MAX, MAX((NSUInteger)session.testComposableMaxPendingInteractionCount, session.pendingInteractions.count));
#endif
    return YES;
}

static BOOL CjguiEnqueueComposablePointerInteraction(CJGuiInternalSession *session,
                                                     uint32_t kind,
                                                     CJGuiInternalComposableSceneNode *node,
                                                     NSPoint point) {
    return CjguiEnqueueComposableCapturedPointerInteraction(session, kind, node, point, 0);
}

static void CjguiClearComposableTextDecorations(CJGuiInternalComposableSceneNode *node) {
    if (!node) return;
    node.textSelectionRects = @[];
    node.textSelectionTransferId = 0;
    node.textDeclaredSelectionDecorations = @[];
    node.textMarkedRects = @[];
    node.textCaretRect = NSZeroRect;
    node.textCaretIsDeclared = NO;
    node.textScrollbarRect = NSZeroRect;
}

#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_image_domain.m"
#endif
#include "cjgui_macos_image_resources.inc"

// A source-verified image frame is useful after a dynamic resource or
// fit/fill change, but forcing a synchronous readback for unrelated text
// edits would make ordinary refreshes unnecessarily expensive.
static BOOL CjguiScrollKeepsImageProbe(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{
        const char *setting = getenv("CJGUI_SCROLL_KEEP_IMAGE_PROBE");
        enabled = !setting || strcmp(setting, "0") != 0;
    });
    return enabled;
}

static CJGuiInternalComposableSceneNode *CjguiImageScrollAncestor(
    NSArray<CJGuiInternalComposableSceneNode *> *nodes, CJGuiInternalComposableSceneNode *image) {
    if (image.index >= nodes.count || nodes[image.index] != image) return nil;
    for (NSUInteger i = image.index; i > 0; --i) {
        CJGuiInternalComposableSceneNode *ancestor = nodes[i - 1];
        CjguiInternalRendererComposableNode value = ancestor.node;
        if (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA &&
            value.effectGroupSubtreeCount > image.index - (i - 1)) {
            return value.scrollProjectionPresent ? ancestor : nil;
        }
    }
    return nil;
}

static BOOL CjguiImageClipFollowsScroll(CJGuiInternalComposableSceneNode *previous,
    CJGuiInternalComposableSceneNode *current, int64_t shift) {
    CjguiInternalRendererComposableNode a = previous.node, b = current.node;
    if (a.clipConstraintCount == 0 || a.clipConstraintCount != b.clipConstraintCount) return NO;
    for (uint32_t i = 0; i < a.clipConstraintCount; ++i) {
        CGFloat ax, ay, aw, ah, ar, bx, by, bw, bh, br;
        CjguiComposableVisualClipConstraintAt(previous, i, &ax, &ay, &aw, &ah, &ar);
        CjguiComposableVisualClipConstraintAt(current, i, &bx, &by, &bw, &bh, &br);
        if (ax != bx || aw != bw || ah != bh || ar != br ||
            (ay != by && ay + (CGFloat)shift != by)) return NO;
    }
    return YES;
}

// Match the scene's actual displaced image against its accepted viewport.
// This proof only suppresses a diagnostic blit. Paint, clipping, texture
// ownership and the input scene still use the new candidate's geometry.
static BOOL CjguiImageMovedWithSameScroll(NSArray<CJGuiInternalComposableSceneNode *> *before,
    NSArray<CJGuiInternalComposableSceneNode *> *after, CJGuiInternalComposableSceneNode *previous,
    CJGuiInternalComposableSceneNode *current) {
    if (previous.index != current.index || previous.node.resourceId != current.node.resourceId ||
        previous.node.acceptedBindingEpoch != current.node.acceptedBindingEpoch ||
        ![(previous.semanticBindingKey ?: @"") isEqualToString:(current.semanticBindingKey ?: @"")]) return NO;
    CJGuiInternalComposableSceneNode *oldViewport = CjguiImageScrollAncestor(before, previous);
    CJGuiInternalComposableSceneNode *newViewport = CjguiImageScrollAncestor(after, current);
    if (!oldViewport || !newViewport) return NO;
    CjguiInternalRendererComposableNode a = oldViewport.node, b = newViewport.node;
    if (a.nodeId != b.nodeId || a.resourceId != b.resourceId || a.acceptedBindingEpoch != b.acceptedBindingEpoch ||
        ![(oldViewport.semanticBindingKey ?: @"") isEqualToString:(newViewport.semanticBindingKey ?: @"")] ||
        a.x != b.x || a.y != b.y || a.width != b.width || a.height != b.height ||
        a.clipX != b.clipX || a.clipY != b.clipY || a.clipWidth != b.clipWidth || a.clipHeight != b.clipHeight ||
        a.scrollMinimum != b.scrollMinimum || a.scrollMaximum != b.scrollMaximum ||
        a.scrollViewportExtent != b.scrollViewportExtent || a.scrollContentExtent != b.scrollContentExtent) return NO;
    int64_t scrollShift, imageShift;
    if (__builtin_sub_overflow(a.scrollOffset, b.scrollOffset, &scrollShift) || scrollShift == 0 ||
        __builtin_sub_overflow(current.node.y, previous.node.y, &imageShift) || imageShift != scrollShift) return NO;
    CjguiInternalRendererComposableGeometry oldGeometry = previous.geometry, newGeometry = current.geometry;
    return oldGeometry.translateX == newGeometry.translateX && oldGeometry.translateY == newGeometry.translateY &&
        oldGeometry.scaleX == newGeometry.scaleX && oldGeometry.scaleY == newGeometry.scaleY &&
        CjguiImageClipFollowsScroll(previous, current, scrollShift);
}

static BOOL CjguiComposableImageContentChanged(NSArray<CJGuiInternalComposableSceneNode *> *before,
                                               NSArray<CJGuiInternalComposableSceneNode *> *after) {
    NSMutableDictionary<NSNumber *, CJGuiInternalComposableSceneNode *> *oldByNodeId = [NSMutableDictionary dictionary];
    for (CJGuiInternalComposableSceneNode *node in before) {
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) oldByNodeId[@(node.node.nodeId)] = node;
    }
    NSUInteger oldImageCount = oldByNodeId.count;
    NSUInteger newImageCount = 0;
    BOOL retainForScroll = CjguiScrollKeepsImageProbe();
    for (CJGuiInternalComposableSceneNode *node in after) {
        if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) continue;
        newImageCount += 1;
        CJGuiInternalComposableSceneNode *previous = oldByNodeId[@(node.node.nodeId)];
        if (!previous || ![(previous.imageTextureCacheKey ?: @"") isEqualToString:(node.imageTextureCacheKey ?: @"")] ||
            previous.node.imageContentMode != node.node.imageContentMode ||
            previous.node.x != node.node.x || previous.node.width != node.node.width ||
            previous.node.height != node.node.height || previous.node.clipX != node.node.clipX ||
            previous.node.clipWidth != node.node.clipWidth) return YES;
        if (retainForScroll && (previous.imageTexture != node.imageTexture ||
            previous.imageResourceVersion != node.imageResourceVersion ||
            ![(previous.imageResourcePath ?: @"") isEqualToString:(node.imageResourcePath ?: @"")] ||
            ![(previous.imageResourceId ?: @"") isEqualToString:(node.imageResourceId ?: @"")] ||
            ![(previous.imageTextureContentKey ?: @"") isEqualToString:(node.imageTextureContentKey ?: @"")])) return YES;
        if ((previous.node.y != node.node.y || previous.node.clipY != node.node.clipY ||
            previous.node.clipHeight != node.node.clipHeight) &&
            !(retainForScroll && CjguiImageMovedWithSameScroll(before, after, previous, node))) return YES;
    }
    return oldImageCount != newImageCount;
}

// A generic first-frame readback is intentionally much narrower than the
// renderer: it may only compare a pixel when the final Metal value is fully
// determined by an opaque, unclipped rectangle.  In particular, never clamp
// a centre outside a scroll clip, and never infer an alpha/image result from
// a lower layer.  Exact transparent and image pixels use the testing asset
// path below instead of making this diagnostic guess.
typedef struct {
    // This is the logical centre of the exact drawable texel that the blit
    // will read. It is deliberately not the mathematical centre of a node:
    // at an odd width or non-integral scale those can select different pixels.
    CGFloat logicalX;
    CGFloat logicalY;
    NSUInteger sampleX;
    NSUInteger sampleY;
} CjguiComposableReadbackProbePoint;

static BOOL CjguiComposablePointInInterval(CGFloat point, int64_t start, int64_t length) {
    return length > 0 && point >= (CGFloat)start && point < (CGFloat)start + (CGFloat)length;
}

static BOOL CjguiComposableNodeContainsVisiblePoint(CJGuiInternalComposableSceneNode *node,
                                                     CGFloat pointX, CGFloat pointY, NSSize viewSize) {
    if (!node || viewSize.width <= 0.0 || viewSize.height <= 0.0) return NO;
    NSRect visual = CjguiComposableVisualNodeRect(node);
    return NSPointInRect(NSMakePoint(pointX, pointY), visual) &&
        CjguiComposablePointInClipChain(pointX, pointY, node) &&
        pointX >= 0 && pointY >= 0 &&
        pointX < viewSize.width && pointY < viewSize.height;
}

static BOOL CjguiComposableRectContainsPoint(NSRect rect, CGFloat pointX, CGFloat pointY) {
    return !NSIsEmptyRect(rect) && pointX >= NSMinX(rect) && pointX < NSMaxX(rect) &&
        pointY >= NSMinY(rect) && pointY < NSMaxY(rect);
}

// The text body and its active decorations are ordinary Metal commands in a
// node's resolved clip chain. They do not identify a predictable colour from
// the public scene scalar, so they must make the generic opaque probe decline
// that texel. This is intentionally a bounds-only rejection: the exact glyph
// alpha belongs to the immutable native texture and is verified through the
// explicit testing readback path rather than guessed here.
static BOOL CjguiComposableTextPresentationMayAffectVisiblePoint(CJGuiInternalSession *ctx,
                                                                 CJGuiInternalComposableSceneNode *node,
                                                                 CGFloat pointX, CGFloat pointY,
                                                                 NSSize viewSize) {
    if (!CjguiComposableNodeContainsVisiblePoint(node, pointX, pointY, viewSize)) return NO;
    if ((node.textTexture || node.textTileTextures.count > 0) &&
        CjguiComposableRectContainsPoint(NSOffsetRect(node.textTextureRect,
            node.geometry.translateX, node.geometry.translateY), pointX, pointY)) return YES;
    for (NSValue *valueRect in CjguiEffectiveTransferTextSelectionRects(ctx, node)) {
        if (CjguiComposableRectContainsPoint(valueRect.rectValue, pointX, pointY)) return YES;
    }
    for (NSDictionary *decoration in CjguiEffectiveDeclaredSelectionDecorations(ctx, node)) {
        NSValue *valueRect = decoration[@"rect"];
        if ([valueRect isKindOfClass:NSValue.class] &&
            CjguiComposableRectContainsPoint(valueRect.rectValue, pointX, pointY)) return YES;
    }
    for (NSValue *valueRect in node.textMarkedRects) {
        if (CjguiComposableRectContainsPoint(valueRect.rectValue, pointX, pointY)) return YES;
    }
    return CjguiComposableRectContainsPoint(CjguiEffectiveTransferTextCaretRect(ctx, node), pointX, pointY);
}

static BOOL CjguiComposableBorderMayAffectVisiblePoint(CJGuiInternalComposableSceneNode *node,
                                                        CGFloat pointX, CGFloat pointY) {
    CjguiInternalRendererComposableNode value = node.node;
    if (value.borderWidth == 0 || value.borderAlpha <= 0.0) return NO;
    int64_t border = MIN((int64_t)value.borderWidth, MIN(value.width / 2, value.height / 2));
    NSRect rect = CjguiComposableVisualNodeRect(node);
    return pointX < NSMinX(rect) + border || pointX >= NSMaxX(rect) - border ||
        pointY < NSMinY(rect) + border || pointY >= NSMaxY(rect) - border;
}

static BOOL CjguiComposableNodeMayAffectVisiblePoint(CJGuiInternalSession *ctx,
                                                      CJGuiInternalComposableSceneNode *node,
                                                      CGFloat pointX, CGFloat pointY, NSSize viewSize) {
    if (!CjguiComposableNodeContainsVisiblePoint(node, pointX, pointY, viewSize)) return NO;
    CjguiInternalRendererComposableNode value = node.node;
    if (value.fillAlpha > 0.0 ||
        (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && node.imageTexture)) return YES;
    if (CjguiComposableTextPresentationMayAffectVisiblePoint(ctx, node, pointX, pointY, viewSize)) return YES;
    return CjguiComposableBorderMayAffectVisiblePoint(node, pointX, pointY);
}

static BOOL CjguiComposableSceneHasPotentialMetalDraw(CJGuiInternalSession *ctx,
    NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        CjguiInternalRendererComposableNode value = node.node;
        if (value.width <= 0 || value.height <= 0 ||
            NSIsEmptyRect(NSIntersectionRect(CjguiComposableVisualNodeRect(node),
                                              CjguiComposableVisualClipBounds(node)))) continue;
        if (value.fillAlpha > 0.0 || (value.borderWidth > 0 && value.borderAlpha > 0.0) ||
            (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && node.imageTexture) ||
            ((node.textTexture || node.textTileTextures.count > 0) && !NSIsEmptyRect(node.textTextureRect)) ||
            CjguiEffectiveTransferTextSelectionRects(ctx, node).count > 0 ||
            CjguiEffectiveDeclaredSelectionDecorations(ctx, node).count > 0 ||
            node.textMarkedRects.count > 0 ||
            !NSIsEmptyRect(CjguiEffectiveTransferTextCaretRect(ctx, node))) return YES;
    }
    return NO;
}

static BOOL CjguiComposableReadbackProbePointForNode(CJGuiInternalComposableSceneNode *node,
                                                      NSSize viewSize, CGSize drawableSize,
                                                      CjguiComposableReadbackProbePoint *outPoint) {
    if (!outPoint || viewSize.width <= 0.0 || viewSize.height <= 0.0 ||
        drawableSize.width < 1.0 || drawableSize.height < 1.0) return NO;
    CGFloat scaleX = drawableSize.width / viewSize.width;
    CGFloat scaleY = drawableSize.height / viewSize.height;
    if (!isfinite(scaleX) || !isfinite(scaleY) || scaleX <= 0.0 || scaleY <= 0.0) return NO;
    NSRect visual = CjguiComposableVisualNodeRect(node);
    CGFloat centreX = NSMidX(visual);
    CGFloat centreY = NSMidY(visual);
    NSInteger pixelX = (NSInteger)floor(centreX * scaleX);
    NSInteger pixelY = (NSInteger)floor(centreY * scaleY);
    if (pixelX < 0 || pixelY < 0 || pixelX >= (NSInteger)drawableSize.width || pixelY >= (NSInteger)drawableSize.height) return NO;
    outPoint->sampleX = (NSUInteger)pixelX;
    outPoint->sampleY = (NSUInteger)pixelY;
    outPoint->logicalX = ((CGFloat)pixelX + 0.5) / scaleX;
    outPoint->logicalY = ((CGFloat)pixelY + 0.5) / scaleY;
    return isfinite(outPoint->logicalX) && isfinite(outPoint->logicalY);
}

static CJGuiInternalComposableSceneNode *CjguiComposableSafeOpaqueProbeNode(CJGuiInternalSession *ctx,
    NSArray<CJGuiInternalComposableSceneNode *> *nodes, NSSize viewSize, CGSize drawableSize,
    CjguiComposableReadbackProbePoint *outPoint) {
    // Walk from the top of z order. A later transparent/image/border draw can
    // still change a lower opaque centre, so reject that lower candidate
    // rather than reporting a false colour mismatch.
    for (NSInteger candidateIndex = (NSInteger)nodes.count - 1; candidateIndex >= 0; candidateIndex--) {
        CJGuiInternalComposableSceneNode *candidate = nodes[(NSUInteger)candidateIndex];
        CjguiInternalRendererComposableNode value = candidate.node;
        // An image node first paints its declared fill and then samples an
        // arbitrary (possibly transparent) texture. Its centre is therefore
        // never a generic colour oracle even when the fill itself is opaque.
        if (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE ||
            value.fillAlpha < 1.0 || value.width <= 0 || value.height <= 0) continue;
        CjguiComposableReadbackProbePoint point = {0};
        if (!CjguiComposableReadbackProbePointForNode(candidate, viewSize, drawableSize, &point) ||
            !CjguiComposableNodeContainsVisiblePoint(candidate, point.logicalX, point.logicalY, viewSize) ||
            CjguiComposableTextPresentationMayAffectVisiblePoint(ctx, candidate, point.logicalX, point.logicalY, viewSize) ||
            CjguiComposableBorderMayAffectVisiblePoint(candidate, point.logicalX, point.logicalY)) continue;
        BOOL covered = NO;
        for (NSUInteger upperIndex = (NSUInteger)candidateIndex + 1; upperIndex < nodes.count; upperIndex++) {
            if (CjguiComposableNodeMayAffectVisiblePoint(ctx, nodes[upperIndex], point.logicalX, point.logicalY, viewSize)) {
                covered = YES;
                break;
            }
        }
        if (!covered) {
            *outPoint = point;
            return candidate;
        }
    }
    return nil;
}

// A staged replacement must never mutate the live input/overlay snapshot.
// COW callers retain an immutable current node until a Cangjie setter changes
// that index, at which point this copies native-owned scalar/string/texture
// references into one staged node. The texture remains a normal strong
// Objective-C reference and no native handle crosses the ABI.
#ifdef CJGUI_INTERNAL_TESTING
// Bounded distinct-label record of clones: "index:nodeId:kind" plus a count.
// A per-refresh rewrite of untouched nodes shows up as one label whose count
// grows with the sample count, which is the discriminating fact a plain total
// (570 clones) cannot show.
static void CjguiRecordComposableSceneCloneLabel(CJGuiInternalSession *session,
                                                 CJGuiInternalComposableSceneNode *source, uint32_t index) {
    if (!session || !source) return;
    if (!session.testCloneLabels) {
        session.testCloneLabels = [NSMutableArray array];
        session.testCloneLabelCounts = [NSMutableArray array];
    }
    NSString *label = [NSString stringWithFormat:@"%u:%llu:%u", index,
        (unsigned long long)source.node.nodeId, source.node.nodeKind];
    NSUInteger position = [session.testCloneLabels indexOfObject:label];
    if (position == NSNotFound) {
        if (session.testCloneLabels.count >= 64) return;
        [session.testCloneLabels addObject:label];
        [session.testCloneLabelCounts addObject:@1];
        return;
    }
    NSNumber *count = session.testCloneLabelCounts[position];
    session.testCloneLabelCounts[position] = @(count.unsignedLongLongValue + 1);
}
#endif

static CJGuiInternalComposableSceneNode *CjguiCloneComposableSceneNode(
    CJGuiInternalSession *session, CJGuiInternalComposableSceneNode *source, uint32_t index, uint64_t projectionVersion) {
    if (!source) return nil;
    CJGuiInternalComposableSceneNode *copy = [[CJGuiInternalComposableSceneNode alloc] init];
    if (!copy) return nil;
    CjguiInternalRendererComposableNode copiedValue = source.node;
    copiedValue.projectionVersion = projectionVersion;
    copy.node = copiedValue;
    copy.geometry = source.geometry;
    copy.index = index;
    copy.label = [source.label copy] ?: @"";
    copy.value = [source.value copy] ?: @"";
    copy.presentedContentIdentity = source.presentedContentIdentity;
    copy.semanticId = [source.semanticId copy] ?: @"";
    copy.semanticBindingKey = [source.semanticBindingKey copy] ?: @"";
    copy.semanticRowKey = [source.semanticRowKey copy] ?: @"";
    copy.semanticParentRowKey = [source.semanticParentRowKey copy] ?: @"";
    copy.semanticLabel = [source.semanticLabel copy] ?: @"";
    copy.semanticHelp = [source.semanticHelp copy] ?: @"";
    copy.imageResourcePath = [source.imageResourcePath copy] ?: @"";
    copy.imageEncodedData = [source.imageEncodedData copy];
    copy.imageResourceId = [source.imageResourceId copy] ?: @"";
    copy.imageResourceVersion = source.imageResourceVersion;
    copy.imageTextureCacheKey = [source.imageTextureCacheKey copy] ?: @"";
    copy.imageTextureContentKey = [source.imageTextureContentKey copy] ?: @"";
    copy.imageTexture = source.imageTexture;
    copy.styleRunsSignature = [source.styleRunsSignature copy];
    copy.textTextureCacheKey = [source.textTextureCacheKey copy] ?: @"";
    copy.textTextureSourceCredential = source.textTextureSourceCredential;
    copy.preservedValueIsFrozen = source.preservedValueIsFrozen;
    copy.textVisibilityRasterLayout = source.textVisibilityRasterLayout;
    copy.readonlyTextPaintFacts = source.readonlyTextPaintFacts;
    copy.textTexture = source.textTexture;
    copy.textTileTextures = source.textTileTextures;
    copy.textTileRects = source.textTileRects;
    copy.textTextureByteCount = source.textTextureByteCount;
    copy.textTextureRect = source.textTextureRect;
    copy.textTileLayoutOrigin = source.textTileLayoutOrigin;
    copy.textMeasuredSource = source.textMeasuredSource;
    copy.textMeasuredWidth = source.textMeasuredWidth;
    copy.textMeasuredFontSize = source.textMeasuredFontSize;
    copy.textMeasuredLetterSpacing = source.textMeasuredLetterSpacing;
    copy.textMeasuredLineHeight = source.textMeasuredLineHeight;
    copy.textMeasuredFontWeight = source.textMeasuredFontWeight;
    copy.textMeasuredFontFamily = source.textMeasuredFontFamily;
    copy.textMeasuredNodeKind = source.textMeasuredNodeKind;
    copy.textMeasuredExtent = source.textMeasuredExtent;
    copy.textMeasureValid = source.textMeasureValid;
#ifdef CJGUI_INTERNAL_TESTING
    copy.testTextExtentMeasurementCount = source.testTextExtentMeasurementCount;
#endif
    // Geometry-only COW can run after text preparation. The accepted layout
    // belongs to this immutable node generation too; dropping it makes a
    // pure translation turn a previously available caret/IME query into
    // GEOMETRY_EMPTY even though the raster texture was reused.
    copy.preparedTextLayout = source.preparedTextLayout;
    copy.hasVectorGeometry = source.hasVectorGeometry;
    copy.vectorGeometry = source.vectorGeometry;
    copy.vectorAsset = source.vectorAsset;
    copy.textSelectionRects = [source.textSelectionRects copy] ?: @[];
    copy.textSelectionTransferId = source.textSelectionTransferId;
    copy.textDeclaredSelectionDecorations = [source.textDeclaredSelectionDecorations copy] ?: @[];
    copy.textMarkedRects = [source.textMarkedRects copy] ?: @[];
    copy.textCaretRect = source.textCaretRect;
    copy.textCaretIsDeclared = source.textCaretIsDeclared;
    copy.textCaretHidden = source.textCaretHidden;
    copy.textScrollbarRect = source.textScrollbarRect;
    copy.effectTarget = source.effectTarget;
    copy.effectPlacementPixelX = source.effectPlacementPixelX;
    copy.effectPlacementPixelY = source.effectPlacementPixelY;
    copy.effectPlacementExactPixelX = source.effectPlacementExactPixelX;
    copy.effectPlacementExactPixelY = source.effectPlacementExactPixelY;
    // Normalized nodes belong to a single paint preparation, never the input
    // or owner scene. Rebuild them from this candidate's accepted resources.
    copy.effectLocalNodes = nil;
    copy.backdropTarget = source.backdropTarget;
    if (session) {
        if (session.composableSceneCloneCount < UINT64_MAX) session.composableSceneCloneCount += 1;
        if (session.composableSceneNodeAllocationCount < UINT64_MAX) session.composableSceneNodeAllocationCount += 1;
    }
#ifdef CJGUI_INTERNAL_TESTING
    if (session) {
        CjguiRecordComposableSceneCloneLabel(session, source, index);
    }
#endif
    return copy;
}

static uint64_t CjguiComposableNodeIdAtIndex(CJGuiInternalSession *session, uint32_t nodeIndex) {
    if (!session || nodeIndex >= session.composableNodes.count) return 0;
    return session.composableNodes[nodeIndex].node.nodeId;
}

static int64_t CjguiComposableNodeResourceIdAtIndex(CJGuiInternalSession *session, uint32_t nodeIndex) {
    if (!session || nodeIndex >= session.composableNodes.count) return -1;
    return session.composableNodes[nodeIndex].node.resourceId;
}

static uint32_t CjguiComposableNodeKindAtIndex(CJGuiInternalSession *session, uint32_t nodeIndex) {
    if (!session || nodeIndex >= session.composableNodes.count) return 0;
    return session.composableNodes[nodeIndex].node.nodeKind;
}

static CJGuiInternalComposableDataTransferItem *CjguiComposableDataTransferItemForNode(
    CJGuiInternalSession *session, uint64_t nodeId, int64_t resourceId,
    uint32_t nodeKind, uint32_t role) {
    if (!session || session.destroyed) return nil;
    return [session.transfers itemForNode:nodeId resource:resourceId kind:nodeKind
                                   role:role scene:session.composableSceneVersion];
}

// This private type carries only copied source provenance alongside the
// declared public payload type. It is never decoded as a command, used as an
// authorization token, or retained past the FIFO event; the receiving owner
// still validates the immutable offer and its own CAS boundary.
static NSPasteboardType const kCjguiDataTransferSourceMetadataType = @"org.cangjie.cjgui.transfer-source";

static NSData *CjguiDataTransferSourceMetadata(CJGuiInternalComposableDataTransferItem *item) {
    if (!item || item.sourceKind.length == 0 || item.sourceIdentity.length == 0 || item.item.sourceId < 0) return nil;
    NSDictionary *metadata = @{ @"kind": item.sourceKind, @"identity": item.sourceIdentity,
                                @"id": @(item.item.sourceId), @"format": item.format ?: @"" };
    NSError *error = nil;
    return [NSPropertyListSerialization dataWithPropertyList:metadata format:NSPropertyListBinaryFormat_v1_0
                                                      options:0 error:&error];
}

static void CjguiReadDataTransferSourceMetadata(NSPasteboard *pasteboard, NSString *format,
                                                NSString **outKind, NSString **outIdentity, int64_t *outId) {
    if (outKind) *outKind = @"external_pasteboard";
    if (outIdentity) *outIdentity = @"macos";
    if (outId) *outId = 0;
    NSData *data = [pasteboard dataForType:kCjguiDataTransferSourceMetadataType];
    if (!data || data.length > 1024) return;
    NSError *error = nil;
    id value = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nil error:&error];
    if (![value isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *metadata = (NSDictionary *)value;
    NSString *kind = metadata[@"kind"];
    NSString *identity = metadata[@"identity"];
    NSNumber *identifier = metadata[@"id"];
    NSString *metadataFormat = metadata[@"format"];
    if (![kind isKindOfClass:[NSString class]] || ![identity isKindOfClass:[NSString class]] ||
        ![identifier isKindOfClass:[NSNumber class]] || ![metadataFormat isEqualToString:format] ||
        kind.length == 0 || kind.length > 128 || identity.length == 0 || identity.length > 256 ||
        identifier.longLongValue < 0) return;
    if (outKind) *outKind = [kind copy];
    if (outIdentity) *outIdentity = [identity copy];
    if (outId) *outId = identifier.longLongValue;
}

static BOOL CjguiTransferQueueCanRetainForFormat(NSUInteger incoming, NSString *format) {
    BOOL batch = [format isEqualToString:kCjguiLocalImageBatchFormat];
    const NSUInteger budget = batch ? 2 * kCjguiLocalImageBatchMaximumBytes : 2u * 1024u * 1024u;
    if (incoming > budget) return NO;
    NSUInteger remaining = budget - incoming;
    for (NSUInteger index = 0; index < kCjguiSessionCapacity; index++) {
        CJGuiInternalSession *live = gCjguiSessions[index];
        if (!live || live.destroyed) continue;
        if (![live.transfers chargeRetainedBytesAgainst:&remaining forImageBatch:batch
                                                  queue:live.pendingInteractions]) return NO;
    }
    return YES;
}

static BOOL CjguiTransferQueueCanRetain(NSUInteger incoming) {
    return CjguiTransferQueueCanRetainForFormat(incoming, nil);
}

static BOOL CjguiEnqueueComposableDataTransferInteraction(
    CJGuiInternalSession *session, uint32_t kind,
    CJGuiInternalComposableDataTransferItem *item, NSString *payload, NSData *binaryData,
    NSString *sourceKind, NSString *sourceIdentity, int64_t sourceId) {
    if (!session || !item || !payload) return NO;
    if (binaryData && !CjguiTransferQueueCanRetain(binaryData.length)) return NO;
    CJGuiInternalTransferDeliveryIdentity *deliveryIdentity = [session.transfers prepareDirectDelivery];
    if (!deliveryIdentity) return NO;
    for (CJGuiInternalComposableSceneNode *node in session.composableNodes) {
        if (node.node.nodeId != item.item.nodeId || node.node.resourceId != item.item.resourceId ||
            node.node.nodeKind != item.item.nodeKind) continue;
        if (!CjguiEnqueueComposableInteraction(session, kind, node.index, payload, NSMakeRange(0, 0))) return NO;
        CJGuiInternalQueuedInteraction *queued = session.pendingInteractions.lastObject;
        if (!queued || queued.kind != kind || queued.nodeId != item.item.nodeId ||
            queued.projectionVersion != session.composableSceneVersion) return NO;
        [session.transfers stampDirectDelivery:deliveryIdentity on:queued item:item bytes:binaryData
            sourceKind:sourceKind sourceIdentity:sourceIdentity sourceId:sourceId];
#ifdef CJGUI_INTERNAL_TESTING
        CjguiUpdateTestDataTransferRetentionPeaks(session);
#endif
        return YES;
    }
    return NO;
}

static CjguiInternalRendererStatus CjguiCopyComposableDataTransferItem(
    CJGuiInternalSession *session, CJGuiInternalComposableDataTransferItem *item) {
    if (!session || !item || item.item.role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    BOOL png = [item.format isEqualToString:@"image/png"];
    NSData *payload = png ? item.binaryPayload : [item.payload dataUsingEncoding:NSUTF8StringEncoding];
    if (!payload || payload.length > item.item.maximumPayloadBytes) {
        return png && payload ? CJGUI_INTERNAL_RENDERER_PNG_PAYLOAD_TOO_LARGE :
            CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
#ifdef CJGUI_INTERNAL_TESTING
    session.testDataTransferSourceWriteCount += 1;
    session.testDataTransferSourceWriteBytes += (uint64_t)payload.length;
    session.testDataTransferSourceWritePeakBytes = MAX(session.testDataTransferSourceWritePeakBytes,
        (uint64_t)payload.length);
#endif
    NSPasteboardItem *pasteboardItem = [[NSPasteboardItem alloc] init];
    NSPasteboardType type = CjguiPasteboardTypeForDataTransferFormat(item.format);
    if (!pasteboardItem || !type) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    [pasteboardItem setData:payload forType:type];
    NSData *metadata = CjguiDataTransferSourceMetadata(item);
    if (metadata) [pasteboardItem setData:metadata forType:kCjguiDataTransferSourceMetadataType];
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    if (![pasteboard clearContents] || ![pasteboard writeObjects:@[pasteboardItem]]) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    return CjguiEnqueueComposableDataTransferInteraction(session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_COPY, item, item.payload, nil,
        item.sourceKind, item.sourceIdentity, item.item.sourceId)
        ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
}

static void CjguiReceiveFileTransfer(CJGuiInternalFileTransferOperation *operation,
    BOOL batch, NSUInteger maximum, NSData *bytes, NSString *reason, uint64_t readMicros, uint64_t copyMicros) {
    CJGuiInternalSession *live = CjguiLookupSession(operation.sessionToken);
    if (!live || live.destroyed || live.sessionGeneration != operation.sessionGeneration) return;
    [live.transfers finishFileTransfer:operation batch:batch reservedBytes:maximum
        bytes:bytes reason:reason readMicros:readMicros copyMicros:copyMicros];
}

static CjguiInternalRendererStatus CjguiBeginLocalFileTransfer(
    CJGuiInternalSession *session, CJGuiInternalComposableDataTransferItem *item,
    NSPasteboard *pasteboard, uint32_t kind, uint32_t dropTextOffset16) {
    if (!session || session.destroyed) return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    return [session.transfers beginFileTransfer:item pasteboard:pasteboard kind:kind dropOffset:dropTextOffset16
        session:session.rendererSessionToken generation:session.sessionGeneration completion:CjguiReceiveFileTransfer];
}

static NSPasteboardType CjguiLocalImagePasteboardType(NSPasteboard *pasteboard) {
    return [pasteboard availableTypeFromArray:@[NSPasteboardTypeFileURL,
        NSPasteboardTypePNG, @"public.jpeg", NSPasteboardTypeTIFF]];
}

static CjguiInternalRendererStatus CjguiReadComposableDataTransferItemAtPoint(
    CJGuiInternalSession *session, CJGuiInternalComposableDataTransferItem *item,
    NSPasteboard *pasteboard, uint32_t kind, uint32_t dropTextOffset16) {
    if (!session || !item || !pasteboard || item.item.role != CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET) {
        return CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
    if ([item.format isEqualToString:kCjguiLocalImageBatchFormat] && CjguiLocalImagePasteboardType(pasteboard)) {
        return CjguiBeginLocalFileTransfer(session, item, pasteboard, kind, dropTextOffset16);
    }
    NSPasteboardType type = CjguiPasteboardTypeForDataTransferFormat(item.format);
    BOOL png = [item.format isEqualToString:@"image/png"];
    if (png && item.item.localPngFileAllowed &&
        [pasteboard availableTypeFromArray:@[NSPasteboardTypeFileURL]]) {
        return CjguiBeginLocalFileTransfer(session, item, pasteboard, kind, 0);
    }
    if (png && !CjguiTransferQueueCanRetain(item.item.maximumPayloadBytes)) {
        if (CjguiDataTransferTraceEnabled()) NSLog(@"cjgui: transfer read rejected reason=png_queue_budget_exceeded");
        return CJGUI_INTERNAL_RENDERER_PNG_QUEUE_BUDGET_EXCEEDED;
    }
    uint64_t fetchStarted = (uint64_t)(CACurrentMediaTime() * 1000000.0);
    NSData *data = [pasteboard dataForType:type];
    uint64_t fetchEnded = (uint64_t)(CACurrentMediaTime() * 1000000.0);
    if (!data || data.length > item.item.maximumPayloadBytes) {
        if (png && CjguiDataTransferTraceEnabled()) {
            NSLog(@"cjgui: transfer read rejected reason=%@ materialized_bytes=%lu fetch_us=%llu",
                  data ? @"png_payload_too_large" : @"png_unavailable", (unsigned long)data.length,
                  (unsigned long long)(fetchEnded >= fetchStarted ? fetchEnded - fetchStarted : 0));
        }
        return png && data ? CJGUI_INTERNAL_RENDERER_PNG_PAYLOAD_TOO_LARGE :
            CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
    }
#ifdef CJGUI_INTERNAL_TESTING
    session.testDataTransferReadCount += 1;
    session.testDataTransferReadBytes += (uint64_t)data.length;
    session.testDataTransferReadPeakBytes = MAX(session.testDataTransferReadPeakBytes, (uint64_t)data.length);
#endif
    NSString *payload = png ? @"" : [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!payload) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
#ifdef CJGUI_INTERNAL_TESTING
    session.testDataTransferParseCount += 1;
    session.testDataTransferParseBytes += (uint64_t)data.length;
    session.testDataTransferParsePeakBytes = MAX(session.testDataTransferParsePeakBytes, (uint64_t)data.length);
#endif
    NSString *sourceKind = nil;
    NSString *sourceIdentity = nil;
    int64_t sourceId = 0;
    CjguiReadDataTransferSourceMetadata(pasteboard, item.format, &sourceKind, &sourceIdentity, &sourceId);
    BOOL queued = CjguiEnqueueComposableDataTransferInteraction(session, kind, item, payload,
                                                                 png ? data : nil,
                                                                 sourceKind, sourceIdentity, sourceId);
    if (png && CjguiDataTransferTraceEnabled()) {
        uint64_t copiedAt = (uint64_t)(CACurrentMediaTime() * 1000000.0);
        NSLog(@"cjgui: transfer read bytes=%lu fetch_us=%llu queue_copy_us=%llu queued=%@",
              (unsigned long)data.length,
              (unsigned long long)(fetchEnded >= fetchStarted ? fetchEnded - fetchStarted : 0),
              (unsigned long long)(copiedAt >= fetchEnded ? copiedAt - fetchEnded : 0),
              queued ? @"true" : @"false");
    }
    return queued ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
}

static CjguiInternalRendererStatus CjguiReadComposableDataTransferItem(
    CJGuiInternalSession *session, CJGuiInternalComposableDataTransferItem *item,
    NSPasteboard *pasteboard, uint32_t kind) {
    return CjguiReadComposableDataTransferItemAtPoint(session, item, pasteboard, kind, UINT32_MAX);
}

static NSFont *CjguiComposableFont(CJGuiInternalComposableSceneNode *node);
static NSFont *CjguiComposableFontForStyle(double requested, uint32_t fontWeight, uint32_t fontFamily);

static void CjguiAppendMetalVectorTriangle(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                           CjguiInternalRendererComposableNode value,
                                           CjguiInternalComposableVectorGeometry geometry,
                                           CjguiInternalComposableVectorPoint first,
                                           CjguiInternalComposableVectorPoint second,
                                           CjguiInternalComposableVectorPoint third,
                                           vector_float4 fill) {
    if (!batch || fill.w <= 0.0 || geometry.viewBoxWidth <= 0.0 || geometry.viewBoxHeight <= 0.0 ||
        pointWidth <= 0.0 || pointHeight <= 0.0) return;
    CjguiInternalComposableVectorPoint local[3] = { first, second, third };
    CJGuiInternalMetalVertex vertices[3] = {0};
    for (uint32_t index = 0; index < 3; index++) {
        double sceneX = (double)value.x + local[index].x * (double)value.width / geometry.viewBoxWidth;
        double sceneY = (double)value.y + local[index].y * (double)value.height / geometry.viewBoxHeight;
        vertices[index].position = (vector_float2){ -1.0f + (float)(2.0 * sceneX / pointWidth),
            1.0f - (float)(2.0 * sceneY / pointHeight) };
        vertices[index].scenePoint = (vector_float2){ (float)sceneX, (float)sceneY };
        vertices[index].localPoint = (vector_float2){ (float)(sceneX - (double)value.x),
            (float)(sceneY - (double)value.y) };
        vertices[index].size = (vector_float2){ (float)value.width, (float)value.height };
        CjguiPopulateMetalClipChain(vertices[index].clips, &vertices[index].clipRadii, &vertices[index].clipCount, value);
        vertices[index].cornerRadius = 0.0f;
        vertices[index].borderWidth = 0.0f;
        vertices[index].isVectorShape = 1.0f;
        vertices[index].vectorPadding = 0.0f;
        vertices[index].fill = fill;
        vertices[index].border = (vector_float4){ 0, 0, 0, 0 };
    }
    [batch appendBytes:vertices length:sizeof(vertices)];
}

static void CjguiAppendMetalVectorQuad(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                       CjguiInternalRendererComposableNode value,
                                       CjguiInternalComposableVectorGeometry geometry,
                                       CjguiInternalComposableVectorPoint first,
                                       CjguiInternalComposableVectorPoint second,
                                       CjguiInternalComposableVectorPoint third,
                                       CjguiInternalComposableVectorPoint fourth,
                                       vector_float4 fill) {
    CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry, first, second, third, fill);
    CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry, second, fourth, third, fill);
}

static void CjguiAppendMetalVectorStrokeSegment(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                                CjguiInternalRendererComposableNode value,
                                                CjguiInternalComposableVectorGeometry geometry,
                                                CjguiInternalComposableVectorPoint start,
                                                CjguiInternalComposableVectorPoint end,
                                                double halfWidth, vector_float4 stroke) {
    CjguiInternalComposableVectorPoint direction = {0};
    if (stroke.w <= 0.0 || halfWidth <= 0.0 ||
        !CjguiComposableVectorUnitDirection(start, end, &direction)) return;
    CjguiInternalComposableVectorPoint normal = CjguiComposableVectorPoint(-direction.y * halfWidth,
                                                                             direction.x * halfWidth);
    CjguiAppendMetalVectorQuad(batch, pointWidth, pointHeight, value, geometry,
        CjguiComposableVectorAdd(start, normal), CjguiComposableVectorSubtract(start, normal),
        CjguiComposableVectorAdd(end, normal), CjguiComposableVectorSubtract(end, normal), stroke);
}

static void CjguiAppendMetalVectorJoin(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                      CjguiInternalRendererComposableNode value,
                                      CjguiInternalComposableVectorGeometry geometry,
                                      CjguiInternalComposableVectorPoint previous,
                                      CjguiInternalComposableVectorPoint current,
                                      CjguiInternalComposableVectorPoint next,
                                      double halfWidth, vector_float4 stroke) {
    CjguiInternalComposableVectorPoint beforeDirection = {0};
    CjguiInternalComposableVectorPoint afterDirection = {0};
    if (stroke.w <= 0.0 || halfWidth <= 0.0 ||
        !CjguiComposableVectorUnitDirection(previous, current, &beforeDirection) ||
        !CjguiComposableVectorUnitDirection(current, next, &afterDirection)) return;
    double turn = beforeDirection.x * afterDirection.y - beforeDirection.y * afterDirection.x;
    if (fabs(turn) <= CjguiComposableVectorEpsilon) return;
    CjguiInternalComposableVectorPoint beforeNormal = CjguiComposableVectorPoint(-beforeDirection.y * halfWidth,
                                                                                   beforeDirection.x * halfWidth);
    CjguiInternalComposableVectorPoint afterNormal = CjguiComposableVectorPoint(-afterDirection.y * halfWidth,
                                                                                  afterDirection.x * halfWidth);
    CjguiInternalComposableVectorPoint outerBefore = turn > 0.0
        ? CjguiComposableVectorSubtract(current, beforeNormal) : CjguiComposableVectorAdd(current, beforeNormal);
    CjguiInternalComposableVectorPoint outerAfter = turn > 0.0
        ? CjguiComposableVectorSubtract(current, afterNormal) : CjguiComposableVectorAdd(current, afterNormal);
    if (geometry.join == CJGUI_INTERNAL_VECTOR_JOIN_ROUND) {
        double startAngle = atan2(outerBefore.y - current.y, outerBefore.x - current.x);
        double endAngle = atan2(outerAfter.y - current.y, outerAfter.x - current.x);
        double delta = endAngle - startAngle;
        if (turn > 0.0) {
            while (delta < 0.0) delta += 2.0 * M_PI;
        } else {
            while (delta > 0.0) delta -= 2.0 * M_PI;
        }
        uint32_t segments = (uint32_t)MIN(8.0, MAX(1.0, ceil(fabs(delta) / (M_PI / 6.0))));
        CjguiInternalComposableVectorPoint previousArc = outerBefore;
        for (uint32_t index = 1; index <= segments; index++) {
            double angle = startAngle + delta * (double)index / (double)segments;
            CjguiInternalComposableVectorPoint currentArc = CjguiComposableVectorPoint(
                current.x + cos(angle) * halfWidth, current.y + sin(angle) * halfWidth);
            CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry,
                                            current, previousArc, currentArc, stroke);
            previousArc = currentArc;
        }
        return;
    }
    if (geometry.join == CJGUI_INTERNAL_VECTOR_JOIN_MITER) {
        CjguiInternalComposableVectorPoint miter = {0};
        if (CjguiComposableVectorLineIntersection(outerBefore, beforeDirection, outerAfter, afterDirection, &miter) &&
            CjguiComposableVectorLength(CjguiComposableVectorSubtract(miter, current)) <=
                halfWidth * CjguiComposableVectorMiterLimit) {
            CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry,
                                            outerBefore, miter, outerAfter, stroke);
            return;
        }
    }
    CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry,
                                    current, outerBefore, outerAfter, stroke);
}

static void CjguiAppendMetalVectorCap(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                     CjguiInternalRendererComposableNode value,
                                     CjguiInternalComposableVectorGeometry geometry,
                                     CjguiInternalComposableVectorPoint center,
                                     CjguiInternalComposableVectorPoint direction,
                                     BOOL startCap, double halfWidth, vector_float4 stroke) {
    if (stroke.w <= 0.0 || halfWidth <= 0.0 || geometry.cap == CJGUI_INTERNAL_VECTOR_CAP_BUTT) return;
    CjguiInternalComposableVectorPoint outward = startCap ? CjguiComposableVectorScale(direction, -1.0) : direction;
    if (geometry.cap == CJGUI_INTERNAL_VECTOR_CAP_SQUARE) {
        CjguiAppendMetalVectorStrokeSegment(batch, pointWidth, pointHeight, value, geometry,
            CjguiComposableVectorAdd(center, CjguiComposableVectorScale(outward, halfWidth)), center, halfWidth, stroke);
        return;
    }
    double base = atan2(outward.y, outward.x);
    CjguiInternalComposableVectorPoint prior = CjguiComposableVectorPoint(
        center.x + cos(base - M_PI / 2.0) * halfWidth, center.y + sin(base - M_PI / 2.0) * halfWidth);
    for (uint32_t index = 1; index <= 8; index++) {
        double angle = base - M_PI / 2.0 + M_PI * (double)index / 8.0;
        CjguiInternalComposableVectorPoint next = CjguiComposableVectorPoint(
            center.x + cos(angle) * halfWidth, center.y + sin(angle) * halfWidth);
        CjguiAppendMetalVectorTriangle(batch, pointWidth, pointHeight, value, geometry, center, prior, next, stroke);
        prior = next;
    }
}

static void CjguiAppendMetalVectorOpenStroke(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                             CjguiInternalRendererComposableNode value,
                                             CjguiInternalComposableVectorGeometry geometry,
                                             vector_float4 stroke) {
    if (geometry.pointCount < 2 || stroke.w <= 0.0 || geometry.strokeWidth <= 0.0) return;
    double halfWidth = geometry.strokeWidth / 2.0;
    for (uint32_t index = 0; index + 1 < geometry.pointCount; index++) {
        CjguiAppendMetalVectorStrokeSegment(batch, pointWidth, pointHeight, value, geometry,
            geometry.points[index], geometry.points[index + 1], halfWidth, stroke);
    }
    for (uint32_t index = 1; index + 1 < geometry.pointCount; index++) {
        CjguiAppendMetalVectorJoin(batch, pointWidth, pointHeight, value, geometry,
            geometry.points[index - 1], geometry.points[index], geometry.points[index + 1], halfWidth, stroke);
    }
    CjguiInternalComposableVectorPoint firstDirection = {0};
    CjguiInternalComposableVectorPoint lastDirection = {0};
    if (CjguiComposableVectorUnitDirection(geometry.points[0], geometry.points[1], &firstDirection)) {
        CjguiAppendMetalVectorCap(batch, pointWidth, pointHeight, value, geometry,
            geometry.points[0], firstDirection, YES, halfWidth, stroke);
    }
    if (CjguiComposableVectorUnitDirection(geometry.points[geometry.pointCount - 2],
                                           geometry.points[geometry.pointCount - 1], &lastDirection)) {
        CjguiAppendMetalVectorCap(batch, pointWidth, pointHeight, value, geometry,
            geometry.points[geometry.pointCount - 1], lastDirection, NO, halfWidth, stroke);
    }
}

static void CjguiAppendMetalVectorClosedStroke(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                               CjguiInternalRendererComposableNode value,
                                               CjguiInternalComposableVectorGeometry geometry,
                                               const CjguiInternalComposableVectorPoint *points,
                                               uint32_t pointCount, vector_float4 stroke) {
    if (!points || pointCount < 3 || stroke.w <= 0.0 || geometry.strokeWidth <= 0.0) return;
    double halfWidth = geometry.strokeWidth / 2.0;
    for (uint32_t index = 0; index < pointCount; index++) {
        uint32_t next = index + 1 == pointCount ? 0 : index + 1;
        CjguiAppendMetalVectorStrokeSegment(batch, pointWidth, pointHeight, value, geometry,
            points[index], points[next], halfWidth, stroke);
    }
    for (uint32_t index = 0; index < pointCount; index++) {
        uint32_t previous = index == 0 ? pointCount - 1 : index - 1;
        uint32_t next = index + 1 == pointCount ? 0 : index + 1;
        CjguiAppendMetalVectorJoin(batch, pointWidth, pointHeight, value, geometry,
            points[previous], points[index], points[next], halfWidth, stroke);
    }
}

typedef struct CJGuiInternalMetalVectorUniform {
    vector_float4 nodeRect;
    // x/y are the declared vector viewBox; z/w are the current point extent.
    vector_float4 viewBoxAndPointExtent;
    vector_float4 clips[CJGUI_INTERNAL_COMPOSABLE_CLIP_CONSTRAINT_CAPACITY];
    vector_float4 clipRadii;
    vector_float4 clipCount;
    vector_float4 fill;
    vector_float4 stroke;
    // xy = paint-only rotation pivot (node visual centre), z = cos, w = sin.
    // Identity is (0, 0, 1, 0) and leaves the vertex position untouched.
    vector_float4 rotation;
    // xy = paint-only scale around the same pivot. Identity (1, 1).
    vector_float4 scale;
} CJGuiInternalMetalVectorUniform;

// Scene-node publication and per-view counters stay on the renderer's owner.
static CJGuiInternalVectorAsset *CjguiResidentVectorAssetForNode(CJGuiInternalMetalView *metalView,
                                                                CJGuiInternalComposableSceneNode *node) {
    if (!metalView.device || !node.hasVectorGeometry) return nil;
    CJGuiInternalVectorAsset *prepared = node.vectorAsset;
    if (!CjguiComposableVectorAssetMatchesGeometry(prepared, node.vectorGeometry)) {
        prepared = CjguiPrepareComposableVectorAsset(node.vectorGeometry);
        if (!prepared) return nil;
        node.vectorAsset = prepared;
#ifdef CJGUI_INTERNAL_TESTING
        if (metalView.testComposableVectorGeometryPreparationCount < UINT64_MAX)
            metalView.testComposableVectorGeometryPreparationCount += 1;
        if (prepared.triangleByteCount <= UINT64_MAX - metalView.testComposableVectorGeometryPreparedBytes)
            metalView.testComposableVectorGeometryPreparedBytes += prepared.triangleByteCount;
#endif
    }
    CJGuiInternalVectorAsset *resident = CjguiUploadComposableVectorAsset(prepared, metalView.device);
    if (!resident) return nil;
    if (resident != prepared) node.vectorAsset = resident;
#ifdef CJGUI_INTERNAL_TESTING
    if (resident == prepared) {
        if (metalView.testComposableVectorBufferReuseCount < UINT32_MAX)
            metalView.testComposableVectorBufferReuseCount += 1;
    } else {
        if (metalView.testComposableVectorBufferUploadCount < UINT32_MAX)
            metalView.testComposableVectorBufferUploadCount += 1;
        NSUInteger bytes = resident.vertexByteCount;
        metalView.testComposableVectorBufferUploadBytes = bytes > UINT64_MAX - metalView.testComposableVectorBufferUploadBytes
            ? UINT64_MAX : metalView.testComposableVectorBufferUploadBytes + bytes;
    }
#endif
    return resident;
}

// Decorations are regular scene rectangles with the text node's resolved
// clip chain. They deliberately do not become public nodes or textures:
// their sole owner is the active native input projection.
static void CjguiAppendMetalTextDecoration(NSMutableData *batch, CGFloat pointWidth, CGFloat pointHeight,
                                           CJGuiInternalComposableSceneNode *node, NSRect rect,
                                           vector_float4 fill) {
    if (NSIsEmptyRect(rect) || fill.w <= 0.0) return;
    CjguiInternalRendererComposableNode owner = node.node;
    CjguiInternalRendererComposableNode decoration = owner;
    decoration.x = (int64_t)floor(NSMinX(rect));
    decoration.y = (int64_t)floor(NSMinY(rect));
    decoration.width = (int64_t)ceil(NSWidth(rect));
    decoration.height = (int64_t)ceil(NSHeight(rect));
    decoration.cornerRadius = 0.0;
    decoration.borderWidth = 0.0;
    // Text decorations (selection, caret, scrollbar) are flat overlays and
    // must never inherit the owner's shadow or gradient.
    decoration.shadowPresent = 0;
    decoration.gradientPresent = 0;
    decoration.fillAlpha = fill.w;
    decoration.borderAlpha = 0.0;
    CjguiAppendMetalShape(batch, pointWidth, pointHeight, node, decoration, rect,
                          fill, (vector_float4){ 0, 0, 0, 0 },
                          CjguiComposableMetalRotation(node));
}

static vector_float4 CjguiMetalColorFromNSColor(NSColor *color) {
    NSColor *srgb = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    if (!srgb) return (vector_float4){ 0, 0, 0, 0 };
    return (vector_float4){ (float)srgb.redComponent, (float)srgb.greenComponent,
                             (float)srgb.blueComponent, (float)srgb.alphaComponent };
}

#include "cjgui_macos_frame_pipelines.inc"

static BOOL CjguiEncodeMetalVectorShape(id<MTLRenderCommandEncoder> encoder,
                                        CGFloat pointWidth, CGFloat pointHeight,
                                        CJGuiInternalMetalView *metalView,
                                        CJGuiInternalComposableSceneNode *node) {
    if (!encoder || !metalView || !node || !node.hasVectorGeometry || pointWidth <= 0.0 || pointHeight <= 0.0) return NO;
    CjguiInternalComposableVectorGeometry geometry = node.vectorGeometry;
    if (geometry.viewBoxWidth <= 0.0 || geometry.viewBoxHeight <= 0.0) return NO;
    if (geometry.fillAlpha <= 0.0 && geometry.strokeAlpha <= 0.0) return YES;
    if (!CjguiEnsureComposableVectorPipeline(metalView)) return NO;
    CJGuiInternalVectorAsset *asset = CjguiResidentVectorAssetForNode(metalView, node);
    if (!asset.vertexBuffer || asset.vertexCount == 0) return NO;
    CjguiInternalRendererComposableNode value = node.node;
    CJGuiInternalMetalVectorUniform uniform = {0};
    NSRect visualRect = CjguiComposableVisualNodeRect(node);
    uniform.nodeRect = (vector_float4){ (float)NSMinX(visualRect), (float)NSMinY(visualRect),
                                        (float)value.width, (float)value.height };
    uniform.viewBoxAndPointExtent = (vector_float4){ (float)geometry.viewBoxWidth, (float)geometry.viewBoxHeight,
                                                      (float)pointWidth, (float)pointHeight };
    CjguiMetalRotation rotation = CjguiComposableMetalRotation(node);
    uniform.rotation = (vector_float4){ (float)rotation.centerX, (float)rotation.centerY,
                                        (float)rotation.cosValue, (float)rotation.sinValue };
    uniform.scale = (vector_float4){ (float)rotation.scaleX, (float)rotation.scaleY, 0.0f, 0.0f };
    CjguiPopulateMetalVisualClipChain(uniform.clips, &uniform.clipRadii, &uniform.clipCount, node);
    uniform.fill = (vector_float4){ (float)geometry.fillRed, (float)geometry.fillGreen,
                                    (float)geometry.fillBlue, (float)geometry.fillAlpha };
    uniform.stroke = (vector_float4){ (float)geometry.strokeRed, (float)geometry.strokeGreen,
                                      (float)geometry.strokeBlue, (float)geometry.strokeAlpha };
    id<MTLRenderPipelineState> pipeline = metalView.composableUsesMultisampling
        ? metalView.composableMultisampleVectorPipeline : metalView.composableVectorPipeline;
    if (!pipeline) return NO;
    [encoder setRenderPipelineState:pipeline];
    [encoder setVertexBuffer:asset.vertexBuffer offset:0 atIndex:0];
    [encoder setVertexBytes:&uniform length:sizeof(uniform) atIndex:1];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:asset.vertexCount];
#ifdef CJGUI_INTERNAL_TESTING
    if (metalView.testComposableVectorDrawCount < UINT32_MAX)
        metalView.testComposableVectorDrawCount += 1;
#endif
    return YES;
}

static void CjguiEncodeMetalTexture(id<MTLRenderCommandEncoder> encoder, CGFloat pointWidth, CGFloat pointHeight,
                                    CGFloat x, CGFloat y, CGFloat width, CGFloat height, id<MTLTexture> texture,
                                    CJGuiInternalComposableSceneNode *node, BOOL appKitBitmapRows,
                                    float paintAlpha) {
    if (!texture || width <= 0.0 || height <= 0.0) return;
    CjguiInternalRendererComposableNode value = node.node;
    CjguiMetalRotation rotation = CjguiComposableMetalRotation(node);
    NSRect visual = CjguiComposableVisualNodeRect(node);
    x += (CGFloat)node.geometry.translateX;
    y += (CGFloat)node.geometry.translateY;
    float left = -1.0f + (float)(2.0 * x / pointWidth);
    float right = -1.0f + (float)(2.0 * (x + width) / pointWidth);
    float top = 1.0f - (float)(2.0 * y / pointHeight);
    float bottom = 1.0f - (float)(2.0 * (y + height) / pointHeight);
    CJGuiInternalMetalTextureVertex vertices[6] = {0};
    vector_float2 positions[6] = { { left, top }, { right, top }, { left, bottom }, { right, top }, { right, bottom }, { left, bottom } };
    // CGBitmapContext's first byte row is the opposite vertical origin from
    // the normalized rows consumed by this Metal texture sampler. AppKit text
    // is rasterized into that raw BGRA memory, while decoded image resources
    // already use Metal's expected row orientation. Keep the distinction at
    // the sole texture-encoding boundary so neither TextKit nor image loading
    // gains a second coordinate model.
    float textureTop = appKitBitmapRows ? 1.0f : 0.0f;
    float textureBottom = appKitBitmapRows ? 0.0f : 1.0f;
    vector_float2 texCoords[6] = { { 0, textureTop }, { 1, textureTop }, { 0, textureBottom },
                                   { 1, textureTop }, { 1, textureBottom }, { 0, textureBottom } };
    vector_float2 scenePoints[6] = { { (float)x, (float)y }, { (float)(x + width), (float)y }, { (float)x, (float)(y + height) }, { (float)(x + width), (float)y }, { (float)(x + width), (float)(y + height) }, { (float)x, (float)(y + height) } };
    // alpha == 0 is the ABI's "no tint" sentinel. The gate also keeps text
    // glyph textures (opaque rasterized colour) and shape fills out of the
    // multiply, so only image content can ever be recoloured.
    vector_float4 tint = (vector_float4){ 1.0f, 1.0f, 1.0f, 1.0f };
    if (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && value.iconTintAlpha > 0.0) {
        tint = (vector_float4){ (float)value.iconTintRed, (float)value.iconTintGreen,
                                (float)value.iconTintBlue, (float)value.iconTintAlpha };
    }
    for (uint32_t i = 0; i < 6; i++) {
        if (rotation.active) {
            CGFloat rotatedX = 0.0, rotatedY = 0.0;
            CjguiRotateMetalPoint(&rotation, scenePoints[i].x, scenePoints[i].y, &rotatedX, &rotatedY);
            vertices[i].position = (vector_float2){ -1.0f + (float)(2.0 * rotatedX / pointWidth),
                1.0f - (float)(2.0 * rotatedY / pointHeight) };
            vertices[i].scenePoint = (vector_float2){ (float)rotatedX, (float)rotatedY };
        } else {
            vertices[i].position = positions[i]; vertices[i].scenePoint = scenePoints[i];
        }
        vertices[i].texCoord = texCoords[i];
        vertices[i].localPoint = (vector_float2){
            (float)((scenePoints[i].x - (float)NSMinX(visual)) * rotation.scaleX),
            (float)((scenePoints[i].y - (float)NSMinY(visual)) * rotation.scaleY) };
        CjguiPopulateMetalVisualClipChain(vertices[i].clips, &vertices[i].clipRadii, &vertices[i].clipCount, node);
        CGFloat scaledWidth = (CGFloat)value.width * rotation.scaleX;
        CGFloat scaledHeight = (CGFloat)value.height * rotation.scaleY;
        vertices[i].nodeRect = (vector_float4){ (float)NSMinX(visual), (float)NSMinY(visual),
                                                (float)scaledWidth, (float)scaledHeight };
        vertices[i].nodeCornerRadius = (float)MIN(MAX(0.0, (CGFloat)value.cornerRadius * MIN(rotation.scaleX, rotation.scaleY)),
                                                 MIN(scaledWidth, scaledHeight) / 2.0);
        vertices[i].paintAlpha = paintAlpha;
        vertices[i].tint = tint;
    }
    [encoder setVertexBytes:vertices length:sizeof(vertices) atIndex:0];
    [encoder setFragmentTexture:texture atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
}

static NSString *CjguiComposableGpuTextValueWithActiveValue(CJGuiInternalComposableSceneNode *node,
                                                             NSString *activeValue) {
    if (!node) return @"";
    NSString *value = activeValue ?: node.value ?: @"";
    uint32_t kind = node.node.nodeKind;
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return value;
    // A tab page title is a LABEL. Its value carries the page key that Cangjie
    // resolves the activation against, so painting "label value" would put a
    // machine key on screen next to the human title.
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE) return node.label ?: @"";
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) {
        NSString *mark = [value isEqualToString:@"true"] ? @"☑" : @"☐";
        return node.label.length > 0 ? [NSString stringWithFormat:@"%@ %@", mark, node.label] : mark;
    }
    // Buttons carry their visible action in both projection fields: label is
    // the semantic name and value remains the ordinary display value.  Paint
    // it once when those fields agree, without changing either the accessible
    // label/value pair or distinct form-control label/value rendering.
    if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON && node.label.length > 0 &&
        [node.label isEqualToString:value]) return value;
    return node.label.length > 0 ? [NSString stringWithFormat:@"%@ %@", node.label, value] : value;
}

static NSString *CjguiComposableGpuTextValue(CJGuiInternalComposableSceneNode *node) {
    return CjguiComposableGpuTextValueWithActiveValue(node, nil);
}

// The composable node kinds whose visible text is owned by the framework:
// admission, scene text-resource accounting, encoding, CPU-overlay exclusion and
// readback classification all ask THIS predicate. A tab page title belongs here
// with the buttons: it is an actionable control that carries a scoped identity
// and an accessible label, so leaving it out made the title reachable by
// pointer/AX/keyboard while never painting its own text.
//
// The active-TextKit paths (active-input refresh, decoration restore and
// focus-loss preparation) must NOT ask this predicate: those paths need a caret,
// selection and marked text, and a title has none. They ask
// `CjguiComposableNodeIsTextInput` instead, so a focused title cannot reach a
// focus-loss reraster that is charged outside the scene text-budget check.
static BOOL CjguiComposableNodeHasGpuText(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT;
}

// Bound an ordinary composable text candidate before full TextKit shaping,
// focused layout or raster preparation. A range-backed editor normally sends
// a smaller viewport, but direct consumers must receive the same refusal.
enum { CjguiComposableLayoutMaxUtf8Bytes = 262144, CjguiComposableLayoutMaxParagraphBytes = 131072 };
static BOOL CjguiComposableTextWithinLayoutBudget(const char *value) {
    if (!value) return YES;
    size_t length = strnlen(value, CjguiComposableLayoutMaxUtf8Bytes + 1u);
    if (length > CjguiComposableLayoutMaxUtf8Bytes) return NO;
    size_t paragraphBytes = 0;
    for (size_t index = 0; index < length; index++) {
        if (value[index] == '\n' || value[index] == '\r') {
            paragraphBytes = 0;
        } else if (++paragraphBytes > CjguiComposableLayoutMaxParagraphBytes) {
            return NO;
        }
    }
    return YES;
}

// A plain text label and a tab page title draw their own single line inside the
// declared rect, so both use the tight label inset. Inputs and buttons keep the
// larger control-chrome inset. Measurement and both raster paths must agree.
static BOOL CjguiComposableNodeUsesLabelTextInset(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE;
}

// Buttons may opt into content alignment through the public style fact.
// Node alignX/alignY place the node; these values place its text only.
static BOOL CjguiComposableNodeAlignsContentVertically(CJGuiInternalComposableSceneNode *node) {
    return node && node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
        (node.node.contentAlignY == 2 || node.node.contentAlignY == 3);
}

static NSTextAlignment CjguiComposableContentTextAlignment(CJGuiInternalComposableSceneNode *node) {
    if (!node || node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON) return NSTextAlignmentLeft;
    if (node.node.contentAlignX == 2) return NSTextAlignmentCenter;
    if (node.node.contentAlignX == 3) return NSTextAlignmentRight;
    return NSTextAlignmentLeft;
}

static CGFloat CjguiComposableContentLineHeight(CJGuiInternalComposableSceneNode *node) {
    if (node.node.lineHeightPoints > 0.0) return (CGFloat)CjguiComposableLineHeight(node.node.lineHeightPoints);
    NSFont *font = CjguiComposableFont(node);
    return ceil([font ascender] - [font descender] + [font leading]);
}

// The ONE content rect consumed by prepared layout, the drawWithRect fallback
// and the raster credential. START keeps the whole inset; CENTER and END place
// a single-line button's line box inside it. END is the bottom of the content
// box in the flipped scene space.
static NSRect CjguiComposableContentTextRect(CJGuiInternalComposableSceneNode *node) {
    NSRect bounds = NSMakeRect(0.0, 0.0, (CGFloat)node.node.width, (CGFloat)node.node.height);
    CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
    NSRect textRect = NSInsetRect(bounds, 7.0, verticalInset);
    NSUInteger lineLimit = node.node.textMaxLines ?: (node.node.textOverflow == 1 ? 1 : 0);
    if (CjguiComposableNodeAlignsContentVertically(node) && lineLimit <= 1) {
        CGFloat lineHeight = CjguiComposableContentLineHeight(node);
        if (lineHeight > 0.0 && lineHeight < textRect.size.height) {
            if (node.node.contentAlignY == 2) {
                textRect.origin.y += (textRect.size.height - lineHeight) / 2.0;
            } else {
                textRect.origin.y += textRect.size.height - lineHeight;
            }
            textRect.size.height = lineHeight;
        }
    }
    return textRect;
}

// The rect the empty-text layout preparation would use. An empty result is the
// named "no preparable geometry" state for a text node (zero-sized or thinner
// than the text inset): it is NOT a change, so the caller must not clone and
// retry next refresh.
static BOOL CjguiComposableEmptyTextLayoutRect(CJGuiInternalComposableSceneNode *node, NSRect *outRect) {
    if (!node) return NO;
    NSRect bounds = NSMakeRect(0.0, 0.0, (CGFloat)node.node.width, (CGFloat)node.node.height);
    CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
    NSRect textRect = NSInsetRect(bounds, 7.0, verticalInset);
    if (outRect) *outRect = textRect;
    return !NSIsEmptyRect(textRect) && textRect.size.width > 0 && textRect.size.height > 0;
}

// A text texture is only a projection of the pixels that can reach the
// drawable in this scene.  Keep its logical rectangle in scene coordinates:
// the encoder can then place the tile without changing TextKit/NSString
// layout coordinates, while the allocation is bounded by the resolved clip.
static NSDictionary *CjguiComposableTypographyAttributesForNode(NSDictionary *base,
    CJGuiInternalComposableSceneNode *node) {
    NSMutableDictionary *attributes = [base mutableCopy];
    CjguiApplyComposableTypography(attributes, node.node.letterSpacing, node.node.lineHeightPoints);
    return attributes;
}

static BOOL CjguiComposableRunsChangeMetrics(CJGuiInternalComposableSceneNode *node);

static NSRect CjguiComposableTextTextureRectForNodeWithText(CJGuiInternalComposableSceneNode *node,
                                                             NSString *displayText) {
    if (!node) return NSZeroRect;
    CjguiInternalRendererComposableNode value = node.node;
    NSRect nodeRect = NSMakeRect((CGFloat)value.x, (CGFloat)value.y,
                                 MAX(0.0, (CGFloat)value.width), MAX(0.0, (CGFloat)value.height));
    NSRect clipRect = NSMakeRect((CGFloat)value.clipX, (CGFloat)value.clipY,
                                 MAX(0.0, (CGFloat)value.clipWidth), MAX(0.0, (CGFloat)value.clipHeight));
    // Extent measurement can only shrink this raw node rectangle. If the raw
    // translated bounds cannot reach the visual clip, skip the expensive
    // measurement and return the same empty GPU coverage immediately.
    NSRect visualClip = CjguiComposableVisualClipBounds(node);
    if (node.geometry.clipCount == 0) visualClip = clipRect;
    NSRect rawVisualBody = NSOffsetRect(nodeRect, (CGFloat)node.geometry.translateX,
                                       (CGFloat)node.geometry.translateY);
    if (NSIsEmptyRect(NSIntersectionRect(rawVisualBody, visualClip))) return NSZeroRect;
    if (value.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        value.textMaxLines == 0 && value.textOverflow == 0 && !CjguiComposableRunsChangeMetrics(node) &&
        NSWidth(nodeRect) > 14.0 && NSHeight(nodeRect) > 4.0) {
        NSString *text = displayText ?: CjguiComposableGpuTextValue(node);
        if (text.length == 0) return NSZeroRect;
        CGFloat insetY = CjguiComposableNodeUsesLabelTextInset(value.nodeKind) ? 2.0 : 6.0;
        NSRect drawRect = NSInsetRect(nodeRect, 7.0, insetY);
        BOOL sameMeasure = node.textMeasureValid &&
            node.textMeasuredWidth == NSWidth(drawRect) &&
            node.textMeasuredFontSize == value.fontSize &&
        node.textMeasuredLetterSpacing == value.letterSpacing &&
        node.textMeasuredLineHeight == value.lineHeightPoints &&
            node.textMeasuredFontWeight == value.fontWeight &&
            node.textMeasuredFontFamily == value.fontFamily &&
            node.textMeasuredNodeKind == value.nodeKind &&
            [node.textMeasuredSource isEqualToString:text];
        NSSize measuredExtent = node.textMeasuredExtent;
        if (!sameMeasure) {
            NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
            paragraph.lineBreakStrategy = NSLineBreakStrategyPushOut;
            // Prose wraps by word on both pixel and extent paths. Ideographs
            // still break per character; translation never changes this rule.
            paragraph.lineBreakMode = value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT
                ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail;
            NSDictionary *attributes = CjguiComposableTypographyAttributesForNode(@{NSFontAttributeName: CjguiComposableFont(node),
                                         NSParagraphStyleAttributeName: paragraph}, node);
            NSRect measured = [text boundingRectWithSize:NSMakeSize(NSWidth(drawRect), CGFLOAT_MAX / 4.0)
                                                 options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                              attributes:attributes];
#ifdef CJGUI_INTERNAL_TESTING
            node.testTextExtentMeasurementCount += 1;
#endif
            measuredExtent = measured.size;
            // This memo is derived, never a text owner or GPU resource. A
            // failed candidate may leave it on a shared accepted node without
            // changing pixels, geometry, focus, or any accepted version.
            node.textMeasuredSource = text;
            node.textMeasuredWidth = NSWidth(drawRect);
            node.textMeasuredFontSize = value.fontSize;
    node.textMeasuredLetterSpacing = value.letterSpacing;
    node.textMeasuredLineHeight = value.lineHeightPoints;
            node.textMeasuredFontWeight = value.fontWeight;
            node.textMeasuredFontFamily = value.fontFamily;
            node.textMeasuredNodeKind = value.nodeKind;
            node.textMeasuredExtent = measuredExtent;
            node.textMeasureValid = YES;
        }
        // Glyph antialiasing and fallback font overhang need a small guard band.
        // The measurement uses precisely the same font, paragraph rule and
        // original draw width as the raster path; it never changes wrapping.
        CGFloat drawnWidth = MIN(NSWidth(drawRect), MAX(1.0, ceil(measuredExtent.width) + 2.0));
        CGFloat drawnHeight = MIN(NSHeight(drawRect), MAX(1.0, ceil(measuredExtent.height) + 2.0));
        nodeRect = NSIntersectionRect(nodeRect,
            NSMakeRect(NSMinX(drawRect) - 1.0, NSMinY(drawRect) - 1.0,
                       drawnWidth + 2.0, drawnHeight + 2.0));
    }
    // Coverage is a projection of the accepted visual clip into the node's
    // unchanged layout space. A moving clip owner and a moving node are
    // separate transforms; subtract only the node's cumulative translation.
    // Recompute after extent measurement has shrunk nodeRect so clips outside
    // the measured coverage cannot become a guard-only raster sliver.
    NSRect visualBody = NSOffsetRect(nodeRect, (CGFloat)node.geometry.translateX,
                                    (CGFloat)node.geometry.translateY);
    NSRect visible = NSIntersectionRect(visualBody, visualClip);
    if (NSIsEmptyRect(visible)) return NSZeroRect;
    NSRect layoutVisible = NSOffsetRect(visible, -(CGFloat)node.geometry.translateX,
                                       -(CGFloat)node.geometry.translateY);
    // Finite glyph/AA guard around the visible region. Tile selection snaps
    // this range to a stable node-local grid; the Metal clip stays exact.
    return NSIntersectionRect(nodeRect, NSInsetRect(layoutVisible, -2.0, -2.0));
}

static NSRect CjguiComposableTextTextureRectForNode(CJGuiInternalComposableSceneNode *node) {
    return CjguiComposableTextTextureRectForNodeWithText(node, nil);
}

// Coverage conservatively selects local glyph tiles. Rectangular and rounded
// ancestor clips are applied by the visual shader, never baked into glyph
// pixels; changing only that clip must not change the raster cache key.
static NSString *CjguiComposableTextClipSignature(CJGuiInternalComposableSceneNode *node) {
    (void)node;
    // Ancestor clips, including rounded corners, are applied by the visual
    // shader. No moving ancestor clip is baked into a body tile.
    return @"visual_shader_clip_tile_v2";
}

static NSString *CjguiComposableTextTextureKey(CJGuiInternalComposableSceneNode *node, CGFloat scaleX, CGFloat scaleY,
                                               NSString *displayText, NSRect textureRect) {
    if (!node) return @"";
    (void)textureRect;
    CjguiInternalRendererComposableNode value = node.node;
    // The node's dynamic text alpha is deliberately NOT part of the key: it is
    // applied as a per-draw multiplier on the cached glyph texture, so an
    // opacity animation never re-prepares TextKit or re-rasterizes. The static
    // colour channels DO participate, so a real colour change still invalidates.
    NSString *key = [NSString stringWithFormat:@"tile_v2:%u:%lld:%lld:%0.3f:%0.3f:%0.3f:%u:%u:%0.4f:%0.4f:%0.4f:%@:%@:%@",
            value.nodeKind, value.width, value.height,
            scaleX, scaleY, value.fontSize, value.fontWeight, value.fontFamily,
            value.textRed, value.textGreen, value.textBlue,
            displayText ?: @"", CjguiComposableTextClipSignature(node),
            value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT
                ? CjguiComposableRasterStyleSignature(node.styleRunsSignature) : (node.styleRunsSignature ?: @"")];
    key = [key stringByAppendingFormat:@":overflow:%u:%u:content:%lld:%lld:typography:%.17g:%.17g:font:%.17g",
        value.textMaxLines, value.textOverflow, value.contentAlignX, value.contentAlignY,
        CjguiComposableLetterSpacing(value.letterSpacing), CjguiComposableLineHeight(value.lineHeightPoints), value.fontSize];
    if (value.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT)
        key = [key stringByAppendingFormat:@":mlscroll:%.3f", node.multilineTextureScroll];
    return key;
}

static BOOL CjguiAttributedTextRasterAttributesEqual(NSAttributedString *left,
                                                       NSAttributedString *right) {
    if (!left || !right || left.length != right.length || ![left.string isEqualToString:right.string]) return NO;
    NSUInteger cursor = 0;
    while (cursor < left.length) {
        NSRange leftRange = NSMakeRange(0, 0), rightRange = NSMakeRange(0, 0);
        NSDictionary *leftAttributes = [left attributesAtIndex:cursor effectiveRange:&leftRange];
        NSDictionary *rightAttributes = [right attributesAtIndex:cursor effectiveRange:&rightRange];
        if (![leftAttributes isEqualToDictionary:rightAttributes]) return NO;
        NSUInteger next = MIN(NSMaxRange(leftRange), NSMaxRange(rightRange));
        if (next <= cursor) return NO;
        // Attribute values alone are insufficient: the drawing source also
        // records the effective run boundaries, including NSOriginalFont.
        if (NSMaxRange(leftRange) != NSMaxRange(rightRange)) return NO;
        cursor = next;
    }
    return YES;
}

// Work in integer logical points so adjacent tiles share an exact edge at
// both supported display scales. The last tile may be smaller. Each returned
// rect is independently admitted by the old 8 MiB allocation check; the sum
// is charged to the 24 MiB accepted scene before any texture is created.
static NSRect CjguiComposableTextNodeLayoutRect(CJGuiInternalComposableSceneNode *node) {
    CjguiInternalRendererComposableNode value = node.node;
    return NSMakeRect((CGFloat)value.x, (CGFloat)value.y,
                      MAX(0.0, (CGFloat)value.width), MAX(0.0, (CGFloat)value.height));
}

static id<MTLTexture> CjguiComposableFindTextTileByLocalRect(CJGuiInternalComposableSceneNode *node,
    NSRect requested, CGFloat scale) {
    if (!node) return nil;
    NSRect localRequested = NSOffsetRect(requested, -(CGFloat)node.node.x, -(CGFloat)node.node.y);
    NSUInteger count = node.textTileTextures.count > 0 ? node.textTileTextures.count : (node.textTexture ? 1 : 0);
    for (NSUInteger index = 0; index < count; index++) {
        NSRect oldRect = node.textTileRects.count > 0 ? node.textTileRects[index].rectValue : node.textTextureRect;
        if (!NSEqualRects(localRequested, NSOffsetRect(oldRect,
                -node.textTileLayoutOrigin.x, -node.textTileLayoutOrigin.y))) continue;
        id<MTLTexture> retained = node.textTileTextures.count > 0 ? node.textTileTextures[index] : node.textTexture;
        NSUInteger width = 0, height = 0, rowBytes = 0;
        uint64_t bytes = 0;
        if (retained && CjguiCheckedComposableTextTextureBytes(NSWidth(requested), NSHeight(requested),
                scale, scale, &width, &height, &rowBytes, &bytes) &&
            retained.width == width && retained.height == height) return retained;
    }
    return nil;
}

static id<MTLTexture> CjguiComposableRetainedTextTile(CJGuiInternalComposableSceneNode *node,
    NSString *key, NSRect requested, CGFloat scale) {
    return [node.textTextureCacheKey isEqualToString:key]
        ? CjguiComposableFindTextTileByLocalRect(node, requested, scale) : nil;
}

static BOOL CjguiComposableTextTilesAlreadyCovered(CJGuiInternalComposableSceneNode *node,
    NSString *key, NSArray<NSValue *> *tiles, CGFloat scale) {
    NSUInteger oldCount = node.textTileTextures.count > 0 ? node.textTileTextures.count : (node.textTexture ? 1 : 0);
    if (oldCount != tiles.count || oldCount == 0) return NO;
    for (NSValue *tile in tiles)
        if (!CjguiComposableRetainedTextTile(node, key, tile.rectValue, scale)) return NO;
    return YES;
}

// Coverage is compared in node-local coordinates. Reusing immutable pixels
// still requires adopting their current scene destinations; raster provenance
// and the texture objects remain exactly the original accepted source.
static void CjguiAdoptComposableTextTilePlacement(CJGuiInternalComposableSceneNode *node,
    NSArray<NSValue *> *tiles) {
    if (!node || tiles.count == 0) return;
    node.textTileRects = tiles.count > 1 ? tiles : nil;
    node.textTextureRect = tiles.count == 1 ? tiles.firstObject.rectValue : CjguiComposableTextTileUnion(tiles);
    node.textTileLayoutOrigin = NSMakePoint((CGFloat)node.node.x, (CGFloat)node.node.y);
}

static uint64_t CjguiComposableFreshTextTileBytes(CJGuiInternalComposableSceneNode *node,
    NSString *key, NSArray<NSValue *> *tiles, CGFloat scale) {
    uint64_t missing = 0;
    for (NSValue *tile in tiles) {
        if (CjguiComposableRetainedTextTile(node, key, tile.rectValue, scale)) continue;
        NSUInteger width = 0, height = 0, row = 0;
        uint64_t bytes = 0;
        if (!CjguiCheckedComposableTextTextureBytes(NSWidth(tile.rectValue), NSHeight(tile.rectValue),
            scale, scale, &width, &height, &row, &bytes) || UINT64_MAX - missing < bytes) return UINT64_MAX;
        missing += bytes;
    }
    return missing;
}

// One candidate-scoped AppKit TextKit stack for a text node. Prepared once
// before the tile loop, consumed by every tile's glyph-range draw, and
// released with the candidate — it is never retained past the prepare call,
// so ownership stays with the candidate transaction that created it.
#include "cjgui_macos_text_raster_credentials.inc"
        [description[@"scroll"] isKindOfClass:NSNumber.class];
}

#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_text_work.m"
#endif
#include "cjgui_macos_text_preparation_worker.inc"
    preparation.sourceCredential = credential;
    preparation.textures = [NSMutableArray arrayWithCapacity:tiles.count];
    preparation.phase = 2;

    CjguiTextWorkFinish(preparation.textWork, NO);
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Forward declaration: the UTF-8 byte -> UTF-16 offset helper is defined below
// its first use in the accepted-caret query, so it must be declared before that
// caller (C99 forbids implicit function declarations).
static NSUInteger CjguiComposableUtf16OffsetForByte(const char *utf8, NSUInteger utf8Length, NSUInteger byteOffset);

// Accepted caret geometry is resolved by text_position_v1 below, using the
// same canonical stop records as hit and visual navigation.

static NSColor *CjguiComposablePlatformSelectionColor(void) {
    return NSColor.selectedTextBackgroundColor;
}

static NSColor *CjguiSelectionBackgroundColorForRun(const CjguiInternalTextStyleRun *run) {
    if (run->selectionBackground == 2) return CjguiComposablePlatformSelectionColor();
    return [NSColor colorWithSRGBRed:run->backgroundRed green:run->backgroundGreen
                              blue:run->backgroundBlue alpha:run->backgroundAlpha];
}

static NSAttributedString *CjguiComposableAttributedText(CJGuiInternalComposableSceneNode *node,
    NSString *displayText, NSDictionary *baseAttributes, const CjguiInternalTextStyleRun *runs,
    uint32_t runCount);
static NSData *CjguiComposableRasterStyleRunData(CJGuiInternalComposableSceneNode *node,
                                                  NSData *decoded) {
    if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        decoded.length < sizeof(CjguiInternalTextStyleRun)) return decoded;
    const CjguiInternalTextStyleRun *runs = decoded.bytes;
    NSUInteger count = decoded.length / sizeof(CjguiInternalTextStyleRun);
    NSMutableData *raster = [NSMutableData dataWithCapacity:decoded.length];
    for (NSUInteger index = 0; index < count; index++) {
        if (!runs[index].selectionBackground) [raster appendBytes:&runs[index] length:sizeof(runs[index])];
    }
    return raster;
}
static BOOL CjguiComposableRunsChangeMetrics(CJGuiInternalComposableSceneNode *node){
    if(!node.styleRunsSignature.length)return NO;
    NSData *data=CjguiComposableDecodeStyleRuns(node.styleRunsSignature);
    const CjguiInternalTextStyleRun *runs=data.bytes;
    for(NSUInteger i=0;i<data.length/sizeof(*runs);i++){
        if(!runs[i].selectionBackground && (runs[i].fontSize!=node.node.fontSize ||
            runs[i].fontWeight!=node.node.fontWeight || runs[i].fontFamily!=node.node.fontFamily))return YES;
    }
    return NO;
}
static CjguiPreparedTextNodeLayout *CjguiBuildPreparedAttributedLayout(
    CJGuiInternalComposableSceneNode *node, NSAttributedString *frozenText, NSFont *baseFont,
    CJGuiInternalSession *diagnosticSession, uint64_t positionLease) {
    BOOL timing = diagnosticSession && diagnosticSession.diagnosticTimingEnabled;
    uint64_t timingStarted = timing ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    NSRect textRect = CjguiComposableContentTextRect(node);
    return CjguiTextLayoutCreateForNode(node.node, textRect, frozenText, baseFont, diagnosticSession,
        positionLease, diagnosticSession ? ^{
            diagnosticSession.positionPrepareCount = CjguiSaturatingAddU64(
                diagnosticSession.positionPrepareCount, 1);
            if (timing) diagnosticSession.positionPrepareNanoseconds = CjguiSaturatingAddU64(
                diagnosticSession.positionPrepareNanoseconds,
                CjguiDiagnosticMonotonicNanoseconds() - timingStarted);
        } : (void (^)(void))nil);
}

static NSAttributedString *CjguiFreezeTextAttributes(CJGuiInternalComposableSceneNode *node,
    NSString *displayText, NSData *styleRunData, NSFont **resolvedFont) {
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.alignment = CjguiComposableContentTextAlignment(node);
    paragraph.lineBreakMode = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT
        ? NSLineBreakByWordWrapping : (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
            ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail);
    paragraph.lineBreakStrategy = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
        ? NSLineBreakStrategyNone : NSLineBreakStrategyPushOut;
    // Glyph textures are rasterized with an OPAQUE colour and the node's text
    // alpha is re-applied as a per-draw multiplier (CjguiEncodeMetalTexture).
    // This keeps the cached texture and the prepared layout valid across an
    // opacity animation instead of rebuilding TextKit and re-rasterizing every
    // frame; a static colour change still invalidates through the texture key.
    NSColor *textColor = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
                                               blue:node.node.textBlue alpha:1.0];
    NSFont *baseFont = CjguiComposableFont(node);
    NSMutableDictionary *attributes = [@{ NSFontAttributeName: baseFont,
                                  NSForegroundColorAttributeName: textColor,
                                  NSParagraphStyleAttributeName: paragraph } mutableCopy];
    CjguiApplyComposableTypography(attributes, node.node.letterSpacing, node.node.lineHeightPoints);
    if (node.node.textOverflow == 1) attributes[CjguiDeclaredPaintFontAttribute] = baseFont;
    // B4(2026-09-26): the shared prepared layout must carry the node's style
// runs. Since B2 made EVERY text node draw through this prepared TextKit
// stack, run-based paint (selection background, caret tint, inline code)
// was silently dropped here while the non-prepared path still applied it.
// Apply the SAME decoded runs the drawWithRect path uses.
    NSAttributedString *preparedAttributed = nil;
    if (getenv("PHAROS_TRACE_RUNS")) {
        fprintf(stderr, "PHAROS_PREP_RUNS node=%llu rawDataLen=%lu\n",
                (unsigned long long)node.node.nodeId,
                (unsigned long)styleRunData.length);
    }
    styleRunData = CjguiComposableRasterStyleRunData(node, styleRunData);
    if (styleRunData.length >= (NSUInteger)sizeof(CjguiInternalTextStyleRun)) {
        preparedAttributed = CjguiComposableAttributedText(node, displayText ?: @"", attributes,
            (const CjguiInternalTextStyleRun *)styleRunData.bytes,
            (uint32_t)(styleRunData.length / sizeof(CjguiInternalTextStyleRun)));
    }
    if (!preparedAttributed) preparedAttributed=[[NSAttributedString alloc] initWithString:displayText ?: @"" attributes:attributes];
    if (resolvedFont) *resolvedFont=baseFont;
    return preparedAttributed;
}

// The node's family codes identify immutable font generations. This key excludes
// paint, clipping and translation; width, paragraph and font facts remain exact.
static NSString *CjguiReadonlyMetricSignature(CJGuiInternalComposableSceneNode *node,NSString *body,CGFloat scale){
    if(node.node.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || node.node.isInteractive) return nil;
    NSMutableString *key=[NSMutableString stringWithFormat:@"%@|%lld:%lld|%.17g:%u:%u|%.17g:%.17g|%u:%u|%.17g|%@",
        body,(long long)node.node.width,(long long)node.node.height,node.node.fontSize,node.node.fontWeight,node.node.fontFamily,
        node.node.letterSpacing,node.node.lineHeightPoints,node.node.textMaxLines,node.node.textOverflow,scale,NSApp.effectiveAppearance.name?:@""];
    NSData *data=CjguiComposableDecodeStyleRuns(node.styleRunsSignature);
    const CjguiInternalTextStyleRun *runs=data.bytes;
    for(NSUInteger i=0;i<data.length/sizeof(*runs);i++){
        if(runs[i].selectionBackground)continue;
        [key appendFormat:@"|%lld:%lld:%.17g:%u:%u",(long long)runs[i].start,(long long)runs[i].end,
            runs[i].fontSize,runs[i].fontWeight,runs[i].fontFamily];
    }
    return key;
}
static CjguiPreparedTextNodeLayout *CjguiReusableReadonlyGeometry(
    CJGuiInternalComposableSceneNode *node,NSString *text,CGFloat scale){
    CjguiPreparedTextNodeLayout *old=node.preparedTextLayout;
    NSString *key=CjguiReadonlyMetricSignature(node,text,scale);
    if(!old || !key || ![key isEqualToString:old.metricSignature])return nil;
    return old;
}
static CjguiPreparedTextNodeLayout *CjguiReadonlyPaintLayout(
    CJGuiInternalComposableSceneNode *node,CjguiPreparedTextNodeLayout *geometry,NSString *text){
    if(!geometry)return nil;
    NSFont *font=nil;
    NSAttributedString *paint=CjguiFreezeTextAttributes(node,text,CjguiComposableDecodeStyleRuns(node.styleRunsSignature),&font);
    return paint ? CjguiPaintLayout(geometry,paint) : nil;
}
static CjguiPreparedTextNodeLayout *CjguiReusableReadonlyLayout(
    CJGuiInternalComposableSceneNode *node,NSString *text,CGFloat scale){
    CjguiPreparedTextNodeLayout *geometry=CjguiReusableReadonlyGeometry(node,text,scale);
    return CjguiReadonlyPaintLayout(node,geometry,text);
}
static CjguiTextRasterSourceCredential *CjguiReadonlyRasterCredential(CJGuiInternalComposableSceneNode *node,
    CjguiPreparedTextNodeLayout *layout,NSString *text,CGFloat scale,NSRect coverage,NSArray *tiles){
    // The retained reading viewport is part of the raster source. An unfocused
    // editor must paint the lines the focused view last presented, not the
    // document head, so the sealed static layout carries the native scroll.
    CGFloat scroll = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        isfinite(node.multilineTextureScroll) ? MAX(0.0, node.multilineTextureScroll) : 0.0;
    CjguiTextRasterSourceCredential *source=CjguiCreateTextRasterSourceCredential(node,layout.storage,layout.layoutManager,
        layout.container,nil,text,scale,coverage,tiles,NSMakePoint(node.node.x,node.node.y),scroll,0,0);
    if(!source || !layout.metricSignature)return source;
    if(layout.paintOverlay){
        NSAttributedString *frozen=nil;
        NSTextStorage *snapshot=[[NSTextStorage alloc] initWithAttributedString:layout.paintOverlay];
        NSArray *runs=CjguiFreezeRasterAttributeRuns(snapshot,&frozen);
        if(!runs || !frozen)return nil;
        source=[[CjguiTextRasterSourceCredential alloc] initWithBody:source.body attributeRuns:runs frozenAttributedBody:frozen
            temporaryAttributeRuns:source.temporaryAttributeRuns layoutDescription:source.layoutDescription tiles:source.tiles
            coverage:source.coverage origin:source.origin scale:source.scale bodyGeneration:source.bodyGeneration
            attributedGeneration:source.attributedGeneration];
    }
    source.readonlyGeometry=layout;
    return source;
}
static CjguiPreparedTextNodeLayout *CjguiPrepareTextNodeLayout(
    CJGuiInternalComposableSceneNode *node, NSString *displayText, CGFloat scaleX,
    NSData *styleRunData, CJGuiInternalSession *diagnosticSession) {
    NSFont *baseFont=nil;
    NSAttributedString *attributes=CjguiFreezeTextAttributes(node,displayText,styleRunData,&baseFont);
    CjguiPreparedTextNodeLayout *p=CjguiBuildPreparedAttributedLayout(node,attributes,baseFont,diagnosticSession,
        CjguiNextPreparedTextPositionLease());
    CjguiTextLayoutRecordMetricSignature(p, CjguiReadonlyMetricSignature(node,displayText,scaleX));
    return p;
}

static BOOL CjguiObserveAllTextSurfaceFrames(void) {
    const char *value = getenv("CJGUI_TEXT_SURFACE_TRACE_ALL_FRAMES");
    if (value && strcmp(value, "1") == 0) return YES;
    // The owned acceptance gesture enables paired range/layout facts before
    // its first layout and removes this marker at its terminal boundary.
    // No file contents or commands are read; the ordinary path stays off.
    const char *scope = getenv("CJGUI_TEXT_SURFACE_TRACE_SCOPE_FILE");
    return scope && scope[0] == '/' && access(scope, F_OK) == 0;
}

static BOOL CjguiKeepMultilineSourcePaintLayout(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node) {
    return ctx && ctx.ownedTextSessionBindingEpoch && ctx.ownedTextSessionNodeId == node.node.nodeId &&
        ctx.ownedTextSessionResourceId == node.node.resourceId &&
        ctx.ownedTextSessionNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
}

// The wire run type comes from the private paired source header.
// CjguiPrepareTextNodeLayout, which takes sizeof of the complete struct; a
// forward declaration alone left it incomplete at the use site.

// Build the attributed string for a node: base attributes plus every run. With
// runCount == 0 this yields exactly the base attributes the single-style path
// uses, which is what makes the "one run covering the whole text" comparison a
// real equivalence check rather than a tautology.
// The product speaks UTF-8 byte offsets (that is what the SourceMap is built
// on), but NSRange is measured in UTF-16 code units. Treating bytes as units
// shifted every run after the first non-ASCII character, so a link or an inline
// code span was coloured in the wrong place (or not visibly at all).
static NSUInteger CjguiComposableUtf16OffsetForByte(const char *utf8, NSUInteger utf8Length,
                                                    NSUInteger byteOffset) {
    if (!utf8) return 0;
    NSUInteger clamped = MIN(byteOffset, utf8Length);
    while (clamped > 0) {
        NSString *prefix = [[NSString alloc] initWithBytes:utf8 length:clamped encoding:NSUTF8StringEncoding];
        if (prefix) return prefix.length;
        // A mid-scalar offset cannot be honoured: walk back to a boundary.
        clamped--;
    }
    return 0;
}

static NSAttributedString *CjguiComposableAttributedText(CJGuiInternalComposableSceneNode *node,
                                                         NSString *displayText,
                                                         NSDictionary *baseAttributes,
                                                         const CjguiInternalTextStyleRun *runs,
                                                         uint32_t runCount) {
    NSMutableDictionary *typographicBase = [baseAttributes mutableCopy];
    CjguiApplyComposableTypography(typographicBase, node.node.letterSpacing, node.node.lineHeightPoints);
    NSMutableAttributedString *attributed = [[NSMutableAttributedString alloc]
        initWithString:displayText attributes:typographicBase];
    if (!attributed || runCount == 0 || !runs) return attributed;
    NSUInteger length = attributed.length;
    const char *utf8 = displayText.UTF8String;
    NSUInteger utf8Length = utf8 ? strlen(utf8) : 0;
    for (uint32_t i = 0; i < runCount; i++) {
        const CjguiInternalTextStyleRun *run = &runs[i];
        NSUInteger start = MIN(CjguiComposableUtf16OffsetForByte(utf8, utf8Length, run->start), length);
        NSUInteger end = MIN(CjguiComposableUtf16OffsetForByte(utf8, utf8Length, run->end), length);
        if (end <= start) continue;
        NSRange range = NSMakeRange(start, end - start);
        if (run->selectionBackground) {
            // Admission has already proved the exact scalar boundaries and
            // color. This branch precedes every font, foreground, paragraph,
            // and obliqueness write; none of the placeholders has authority.
            NSColor *background = CjguiSelectionBackgroundColorForRun(run);
            [attributed addAttribute:NSBackgroundColorAttributeName value:background range:range];
            continue;
        }
        // Runs may replace fonts/paint, never the node's paragraph facts.
        // This preserves fixed line height and the same wrap strategy used
        // by the prepared layout and the active text proxy.
        NSParagraphStyle *paragraph = typographicBase[NSParagraphStyleAttributeName];
        NSFont *font = CjguiComposableFontForStyle(run->fontSize, run->fontWeight, run->fontFamily);
        NSColor *color = [NSColor colorWithSRGBRed:run->red green:run->green blue:run->blue alpha:run->alpha];
        NSFont *effectiveFont = font ?: [NSFont systemFontOfSize:13.0];
        [attributed addAttribute:NSFontAttributeName value:effectiveFont range:range];
        if (baseAttributes[CjguiDeclaredPaintFontAttribute])
            [attributed addAttribute:CjguiDeclaredPaintFontAttribute value:effectiveFont range:range];
        [attributed addAttribute:NSForegroundColorAttributeName value:color range:range];
        [attributed addAttribute:NSParagraphStyleAttributeName value:paragraph range:range];
        if (run->strikethrough) {
            [attributed addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleSingle) range:range];
        } else {
            [attributed removeAttribute:NSStrikethroughStyleAttributeName range:range];
        }
        if (run->fontFamily == 2 || run->fontFamily == 3) {
            // Synthetic oblique. Asking NSFontManager for an italic face returns
            // the upright system font for San Francisco, so emphasis had no
            // visible slant; NSObliqueness always produces one.
            [attributed addAttribute:NSObliquenessAttributeName value:@0.20 range:range];
        }
        if (run->hasBackground) {
            NSColor *background = [NSColor colorWithSRGBRed:run->backgroundRed
                                                       green:run->backgroundGreen
                                                        blue:run->backgroundBlue
                                                       alpha:run->backgroundAlpha];
            if (background) {
                [attributed addAttribute:NSBackgroundColorAttributeName value:background range:range];
            }
        }
    }
    return attributed;
}

static CjguiTextPreparationWorkerInput *CjguiCreateTextPreparationWorkerInput(
    CJGuiInternalSession *ctx, CjguiComposablePreparation *preparation,
    CJGuiInternalComposableSceneNode *node, NSString *body, NSString *encodedRuns,
    uint64_t *outReservedBytes) {
    if (outReservedBytes) *outReservedBytes = 0;
    if (!ctx || !preparation || !node || !body || body.length < 1024 ||
        body.length > CjguiTextPreparationWorkerMaxUtf16Length ||
        (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
         node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) ||
        !CjguiTextPreparationRawGeometryVisible(node)) return nil;
    const char *utf8 = body.UTF8String;
    NSUInteger utf8Length = utf8 ? strlen(utf8) : NSUIntegerMax;
    if (!utf8 || utf8Length > 65536) return nil;
    NSData *decoded = CjguiComposableDecodeStyleRuns(encodedRuns ?: @"");
    uint64_t styleRunCount = decoded.length / sizeof(CjguiInternalTextStyleRun);
    uint64_t estimate = (uint64_t)body.length * 256u + (uint64_t)utf8Length +
        styleRunCount * 2048u + 262144u + [encodedRuns lengthOfBytesUsingEncoding:NSUTF8StringEncoding] +
        [CjguiReadonlyMetricSignature(node,body,preparation.scale) lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (estimate > CjguiTextPreparationWorkerMaxBytesPerJob) return nil;

    NSRect bounds = NSMakeRect(0.0, 0.0, node.node.width, node.node.height);
    CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
    NSRect textRect = NSInsetRect(bounds, 7.0, verticalInset);
    if (NSIsEmptyRect(textRect) || NSWidth(textRect) <= 0 || NSHeight(textRect) <= 0) return nil;
    NSFont *font = CjguiComposableFont(node);
    if (!font) return nil;
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    paragraph.lineBreakStrategy = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
        ? NSLineBreakStrategyNone : NSLineBreakStrategyPushOut;
    NSColor *color = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
        blue:node.node.textBlue alpha:1.0];
    NSMutableDictionary *attributes = [@{NSFontAttributeName: font,
        NSForegroundColorAttributeName: color,
        NSParagraphStyleAttributeName: paragraph} mutableCopy];
    CjguiApplyComposableTypography(attributes, node.node.letterSpacing, node.node.lineHeightPoints);
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && node.node.textOverflow == 1)
        attributes[CjguiDeclaredPaintFontAttribute] = font;
    NSData *rasterRuns = CjguiComposableRasterStyleRunData(node, decoded);
    NSAttributedString *attributed = nil;
    if (rasterRuns.length >= sizeof(CjguiInternalTextStyleRun)) {
        attributed = CjguiComposableAttributedText(node, body, attributes,
            (const CjguiInternalTextStyleRun *)rasterRuns.bytes,
            (uint32_t)(rasterRuns.length / sizeof(CjguiInternalTextStyleRun)));
    } else {
        attributed = [[NSAttributedString alloc] initWithString:body attributes:attributes];
    }
    if (!attributed || ![attributed.string isEqualToString:body]) return nil;

    CjguiTextPreparationWorkerInput *input = [CjguiTextPreparationWorkerInput new];
    input.sessionToken = preparation.sessionToken;
    input.sessionGeneration = preparation.sessionGeneration;
    input.preparationId = preparation.preparationId;
    input.baseSceneVersion = preparation.baseSceneVersion;
    input.projectionVersion = preparation.projectionVersion;
    input.bindingEpoch = preparation.bindingEpoch;
    input.nodeId = node.node.nodeId;
    input.nodeKind = node.node.nodeKind;
    input.node = node.node;
    input.geometry = node.geometry;
    input.body = body;
    input.baseFont = font;
    input.fontResourceLeases = node.baseFontLease ?
        [(node.runFontLeases ?: @[]) arrayByAddingObject:node.baseFontLease] : (node.runFontLeases ?: @[]);
    input.extentAttributes = attributes;
    input.sourceAttributedBody = attributed;
    input.styleRunsSignature = encodedRuns;
    input.metricSignature = CjguiReadonlyMetricSignature(node,body,preparation.scale);
    input.textRect = textRect;
    NSSize containerSize = textRect.size;
    // Freeze the same readonly overflow declaration used by the foreground
    // layout. Defaults and editable multiline input keep their original
    // wrapping/unbounded configuration. These values also belong to the
    // existing immutable worker identity, so changed limits cannot reuse it.
    input.sourceGraphConfigurationPresent = YES;
    input.containerPadding = 0.0;
    input.containerLineBreakMode = NSLineBreakByWordWrapping;
    input.containerMaximumNumberOfLines = CjguiReadonlyTextLineLimit(node.node);
    if (input.containerMaximumNumberOfLines > 0)
        input.containerLineBreakMode = node.node.textOverflow == 1
            ? NSLineBreakByTruncatingTail : NSLineBreakByClipping;
    input.containerHeightTracksTextView = NO;
    input.layoutAllowsNonContiguous = NO;
    input.layoutUsesFontLeading = YES;
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        containerSize.height = CGFLOAT_MAX;
    }
    input.containerSize = containerSize;
    input.scale = preparation.scale;
    input.appearanceName = NSApp.effectiveAppearance.name ?: @"";
    if (outReservedBytes) *outReservedBytes = estimate;
    return input;
}

// Selection-only runs are painted from the candidate's own immutable TextKit
// layout. A nil result means that visible geometry could not be proved; the
// candidate must fail rather than display stale or partly updated selection.
static _Atomic(uint32_t) gCjguiSelectionDecorationNilTraceCount = 0;
static BOOL CjguiSelectionDecorationNilTraceHasCapacity(void) {
    const uint32_t capacity = 128;
    uint32_t current = atomic_load_explicit(&gCjguiSelectionDecorationNilTraceCount,
        memory_order_relaxed);
    while (current < capacity) {
        if (atomic_compare_exchange_weak_explicit(&gCjguiSelectionDecorationNilTraceCount,
            &current, current + 1, memory_order_relaxed, memory_order_relaxed)) return YES;
    }
    return NO;
}
static inline NSRect CjguiPreparedTextDecorationLine(CjguiPreparedTextNodeLayout *prepared,
    NSRange lineGlyphs, NSRect line) {
    return CjguiTextSelectionLineRect(prepared.storage, prepared.layoutManager, lineGlyphs, line);
}

static inline CjguiSelectionPaintGeometry *CjguiPreparedSelectionPaintGeometry(
    CjguiPreparedTextNodeLayout *prepared, NSRange characters, NSRect textRect,
    NSRect visible, BOOL alignToTextLine) {
    return CjguiTextSelectionGeometry(prepared.storage, prepared.layoutManager,
        prepared.container, characters, textRect, visible, alignToTextLine);
}

static NSArray<NSValue *> *CjguiPreparedSelectionPaintRects(
    CjguiPreparedTextNodeLayout *prepared, NSRange characters,
    NSRect textRect, NSRect visible) {
    return CjguiPreparedSelectionPaintGeometry(prepared, characters, textRect, visible, YES).rects;
}

static NSArray<NSDictionary *> *CjguiComposableDeclaredSelectionDecorations(
    CJGuiInternalComposableSceneNode *node, NSData *decoded) {
#define CJGUI_TRACE_DECLARED_SELECTION_NIL(branchName, actualValue, expectedValue, detailA, detailB) do { \
    if ((getenv("CJGUI_CANDIDATE_FIRST_FAILURE") || getenv("CJGUI_TEXT_PREPARE_TRACE")) && \
        CjguiSelectionDecorationNilTraceHasCapacity()) \
        fprintf(stderr, "CJGUI_SELECTION_DECORATION_NIL branch=%s node=%llu actual=%llu expected=%llu " \
            "decoded_bytes=%lu run_count=%lu storage_chars=%lu glyphs=%lu container=%d " \
            "geometry=%lldx%lld detail_a=%llu detail_b=%llu\n", (branchName), \
            (unsigned long long)(node ? node.node.nodeId : 0), \
            (unsigned long long)(actualValue), (unsigned long long)(expectedValue), \
            (unsigned long)(decoded.length), \
            (unsigned long)(decoded.length / sizeof(CjguiInternalTextStyleRun)), \
            (unsigned long)node.preparedTextLayout.storage.string.length, \
            (unsigned long)node.preparedTextLayout.layoutManager.numberOfGlyphs, \
            node.preparedTextLayout.container != nil, (long long)node.node.width, \
            (long long)node.node.height, (unsigned long long)(detailA), \
            (unsigned long long)(detailB)); \
} while (0)
    if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT || !decoded.length) return @[];
    const CjguiInternalTextStyleRun *runs = decoded.bytes;
    NSUInteger count = decoded.length / sizeof(CjguiInternalTextStyleRun);
    BOOL hasSelection = NO;
    for (NSUInteger index = 0; index < count; index++) hasSelection |= runs[index].selectionBackground != 0;
    if (!hasSelection) return @[];
    // Clipped text deliberately owns no prepared glyph graph. A document-wide
    // source choice can still include it; only visible fragments need paint
    // geometry. This test uses accepted node/clip geometry and cannot trigger
    // measurement or borrow another fragment's layout.
    if (NSIsEmptyRect(CjguiComposableTextTextureRectForNodeWithText(node, node.value))) return @[];
    CjguiPreparedTextNodeLayout *prepared = node.preparedTextLayout;
    if (!prepared.storage || !prepared.layoutManager || !prepared.container ||
        ![prepared.storage.string isEqualToString:node.value ?: @""]) {
        CJGUI_TRACE_DECLARED_SELECTION_NIL("layout_identity", prepared.storage != nil, 1,
            prepared.layoutManager != nil, prepared.container != nil);
        return nil;
    }
    NSString *body = prepared.storage.string;
    if (body.length == 0) return @[];
    NSMutableAttributedString *colors = [[NSMutableAttributedString alloc] initWithString:body];
    const char *utf8 = body.UTF8String;
    NSUInteger utf8Length = utf8 ? strlen(utf8) : 0;
    for (NSUInteger index = 0; index < count; index++) {
        const CjguiInternalTextStyleRun *run = &runs[index];
        if (!run->selectionBackground) continue;
        NSUInteger start = MIN(CjguiComposableUtf16OffsetForByte(utf8, utf8Length, run->start), body.length);
        NSUInteger end = MIN(CjguiComposableUtf16OffsetForByte(utf8, utf8Length, run->end), body.length);
        if (end <= start) {
            CJGUI_TRACE_DECLARED_SELECTION_NIL("empty_span", end, start + 1, start, end);
            return nil;
        }
        NSColor *color = CjguiSelectionBackgroundColorForRun(run);
        if (!color) {
            CJGUI_TRACE_DECLARED_SELECTION_NIL("color_creation", 0, 1, index,
                (uint64_t)llround(run->backgroundAlpha * 1000000.0));
            if (getenv("CJGUI_CANDIDATE_FIRST_FAILURE") || getenv("CJGUI_TEXT_PREPARE_TRACE"))
                fprintf(stderr, "CJGUI_SELECTION_DECORATION_COLOR node=%llu run=%lu rgba=%.6f,%.6f,%.6f,%.6f\n",
                    (unsigned long long)node.node.nodeId, (unsigned long)index,
                    run->backgroundRed, run->backgroundGreen, run->backgroundBlue, run->backgroundAlpha);
            return nil;
        }
        [colors addAttribute:NSBackgroundColorAttributeName value:color range:NSMakeRange(start, end - start)];
    }
    NSRect nodeRect = CjguiComposableVisualNodeRect(node);
    NSRect textRect = NSOffsetRect(prepared.textRect, NSMinX(nodeRect), NSMinY(nodeRect));
    NSRect visible = NSIntersectionRect(textRect, CjguiComposableVisualClipBounds(node));
    if (NSIsEmptyRect(visible)) return @[];
    NSRect visibleLocal = NSOffsetRect(visible, -NSMinX(textRect), -NSMinY(textRect));
    NSLayoutManager *layout = prepared.layoutManager;
    NSRange visibleGlyphs = [layout glyphRangeForBoundingRect:visibleLocal inTextContainer:prepared.container];
    if (visibleGlyphs.length == 0) return @[];
    NSRange visibleCharacters = [layout characterRangeForGlyphRange:visibleGlyphs actualGlyphRange:NULL];
    visibleCharacters = NSIntersectionRange(visibleCharacters, NSMakeRange(0, body.length));
    NSMutableArray<NSDictionary *> *decorations = [NSMutableArray array];
    __block BOOL geometryFailed = NO;
    [colors enumerateAttribute:NSBackgroundColorAttributeName inRange:NSMakeRange(0, body.length) options:0
                    usingBlock:^(id color, NSRange characters, BOOL *stop) {
        if (!color || ![color isKindOfClass:NSColor.class] || *stop) return;
        CjguiSelectionPaintGeometry *geometry =
            CjguiPreparedSelectionPaintGeometry(prepared, characters, textRect, visible, YES);
        if (!geometry) { geometryFailed = YES; *stop = YES; return; }
        for (NSValue *rect in geometry.rects) {
            [decorations addObject:@{@"rect":rect, @"color":color}];
            if (decorations.count > 1024) { *stop = YES; break; }
        }
    }];
    if (geometryFailed || decorations.count > 1024)
        CJGUI_TRACE_DECLARED_SELECTION_NIL("rect_budget", decorations.count, 1024,
            visibleGlyphs.length, visibleCharacters.length);
#undef CJGUI_TRACE_DECLARED_SELECTION_NIL
    return geometryFailed || decorations.count > 1024 ? nil : [decorations copy];
}

static id<MTLTexture> CjguiRasterComposableTextTexture(CJGuiInternalMetalView *metalView,
                                                        CJGuiInternalComposableSceneNode *node,
                                                        CGFloat scaleX, CGFloat scaleY,
                                                        NSString *displayText,
                                                        NSRect textureRect,
                                                        uint64_t *outByteCount,
                                                        CjguiPreparedTextNodeLayout *prepared
#ifdef CJGUI_INTERNAL_TESTING
                                                        , CjguiInternalTextWorkReason reason
#endif
                                                        , const CjguiInternalTextStyleRun *styleRuns
                                                        , uint32_t styleRunCount
                                                        ) {
    if (outByteCount) *outByteCount = 0;
    uint64_t rasterStarted = CjguiMonotonicMicros();
    CJGuiInternalSession *diagnosticSession = CjguiLookupSession(metalView.sessionToken);
    BOOL diagnosticTiming = diagnosticSession && diagnosticSession.diagnosticTimingEnabled;
    uint64_t diagnosticRasterStarted = diagnosticTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    if (!metalView.device || !node || node.node.width <= 0 || node.node.height <= 0) return nil;
    NSString *text = displayText ?: @"";
    if (text.length == 0 || node.node.textAlpha <= 0.0) return nil;
    NSUInteger width = 0, height = 0, bytesPerRow = 0;
    uint64_t byteCount = 0;
    if (NSIsEmptyRect(textureRect)) return nil;
    if (!CjguiCheckedComposableTextTextureBytes(NSWidth(textureRect), NSHeight(textureRect),
                                                scaleX, scaleY, &width, &height, &bytesPerRow, &byteCount)) return nil;
    // The AppKit bitmap and Metal upload share one bounded BGRA allocation.
    // Normalize premultiplied components in place before upload instead of
    // retaining a second full-sized conversion buffer.
    NSMutableData *bgra = [NSMutableData dataWithLength:(NSUInteger)byteCount];
    CjguiAddTextCpuScratch(metalView, bgra ? byteCount : 0);
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmapContext = colorSpace ? CGBitmapContextCreate(bgra.mutableBytes, width, height, 8, bytesPerRow,
        colorSpace, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little) : NULL;
    if (colorSpace) CGColorSpaceRelease(colorSpace);
    NSGraphicsContext *context = bitmapContext ? [NSGraphicsContext graphicsContextWithCGContext:bitmapContext flipped:YES] : nil;
    if (!bgra || !bitmapContext || !context) {
        if (bitmapContext) CGContextRelease(bitmapContext);
        CjguiDropTextCpuScratch(metalView, byteCount);
        return nil;
    }
    // A prepared painter already owns its immutable font and paint attributes.
    // Resolve the live-node fallback only when that path will actually draw.
    NSDictionary *attributes = nil;
    if (!prepared) {
        NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
        paragraph.lineBreakMode = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT
            ? NSLineBreakByWordWrapping : (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
                ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail);
        paragraph.lineBreakStrategy = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT
            ? NSLineBreakStrategyNone : NSLineBreakStrategyPushOut;
        paragraph.alignment = CjguiComposableContentTextAlignment(node);
        // Glyph textures are rasterized with an OPAQUE colour and the node's text
        // alpha is re-applied as a per-draw multiplier (CjguiEncodeMetalTexture).
        // This keeps the cached texture and the prepared layout valid across an
        // opacity animation instead of rebuilding TextKit and re-rasterizing every
        // frame; a static colour change still invalidates through the texture key.
        NSColor *textColor = [NSColor colorWithSRGBRed:node.node.textRed green:node.node.textGreen
                                                   blue:node.node.textBlue alpha:1.0];
        NSFont *baseFont = CjguiComposableFont(node);
        attributes = CjguiComposableTypographyAttributesForNode(@{ NSFontAttributeName: baseFont,
                                      NSForegroundColorAttributeName: textColor,
                                      NSParagraphStyleAttributeName: paragraph }, node);
    }
    NSGraphicsContext *previousContext = NSGraphicsContext.currentContext;
    [NSGraphicsContext setCurrentContext:context];
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform scaleXBy:scaleX yBy:scaleY];
    // Keep the original node-local layout width.  Only the backing bitmap is
    // translated to the resolved visible tile, so line wrapping and selection
    // geometry do not reflow when an ancestor clip moves.
    [transform translateXBy:(NSMinX(textureRect) - (CGFloat)node.node.x) * -1.0
                       yBy:(NSMinY(textureRect) - (CGFloat)node.node.y) * -1.0];
    [transform concat];
    NSRect textRect = CjguiComposableContentTextRect(node);
#ifdef CJGUI_INTERNAL_TESTING
    // `drawWithRect` fuses layout and glyph drawing in one AppKit API, so this
    // interval is honest "draw-with-layout" work only. Splitting layout from
    // drawing requires the explicit TextKit path and is NOT claimed here.
    uint64_t drawStarted = CjguiMonotonicMicros();
#endif
    if (prepared) {
        // Shared-layout tile draw: the candidate prepared this node's TextKit
        // stack once, so this tile only draws the glyphs whose bounding rect
        // intersects it — no per-tile full-string layout.
        // textureRect is in scene coordinates; TextKit's container begins at
        // the node-local inset. Subtract both origins before selecting glyphs.
        // A sealed multiline layout may also carry a retained reading scroll:
        // the visible tile then starts that far into the container, and glyphs
        // paint shifted up by the same amount so the same lines stay visible.
        CGFloat paintScroll = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            isfinite(prepared.sourceScroll) ? MAX(0.0, prepared.sourceScroll) : 0.0;
        NSRect tileInContainer = NSMakeRect(textureRect.origin.x - (CGFloat)node.node.x - prepared.textRect.origin.x,
                                            textureRect.origin.y - (CGFloat)node.node.y - prepared.textRect.origin.y +
                                                paintScroll,
                                            textureRect.size.width, textureRect.size.height);
        NSRange glyphRange = [prepared.layoutManager
            glyphRangeForBoundingRect:tileInContainer inTextContainer:prepared.container];
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            // Match the focused tile path: glyphs may contribute only inside
            // the node's inset text area and this tile. Bitmap bounds alone
            // also admit antialias fringe outside the textRect.
            NSRect tileInNode = NSOffsetRect(textureRect,
                -(CGFloat)node.node.x, -(CGFloat)node.node.y);
            NSRect visibleTextRect = NSIntersectionRect(prepared.textRect, tileInNode);
            if (!NSIsEmptyRect(visibleTextRect)) NSRectClip(visibleTextRect);
        }
        // B4(2026-09-26, Sol consult): AppKit splits run backgrounds and glyphs into
        // TWO draw calls on NSLayoutManager. Drawing glyphs only silently dropped every
        // run-based paint on this shared-layout path -- selection background, caret tint,
        // inline-code background (pixel-identical screenshots even with an opaque red
        // selection run). Background first, then glyphs, same range and origin.
        CjguiDrawPreparedGlyphs(prepared,glyphRange,
            NSMakePoint(prepared.textRect.origin.x, prepared.textRect.origin.y - paintScroll));
    } else {
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t drawStarted = CjguiMonotonicMicros();
#endif
    if (styleRunCount == 0) {
        // A scene node may carry its runs through the session table instead.
        CJGuiInternalSession *sessionContext = CjguiLookupSession(metalView.sessionToken);
        NSString *declaredRuns=node.styleRunsSignature ?: sessionContext.composableTextStyleRunsRaw[@(node.node.nodeId)];
        NSData *decoded = CjguiComposableDecodeStyleRuns(declaredRuns);
        if (getenv("PHAROS_TRACE_RUNS")) {
            fprintf(stderr, "PHAROS_RUNS_CONSUME node=%llu token=%llu bytes=%lu\n",
                    (unsigned long long)node.node.nodeId,
                    (unsigned long long)metalView.sessionToken, (unsigned long)decoded.length);
        }
        if (decoded.length > 0) {
            styleRuns = (const CjguiInternalTextStyleRun *)decoded.bytes;
            styleRunCount = (uint32_t)(decoded.length / sizeof(CjguiInternalTextStyleRun));
            // The runs are part of the texture key. Stamp them on the very node
            // being rasterized, so a run-only change (a caret mark, a tint, a new
            // bold span) invalidates the cached texture on the next frame.
            node.styleRunsSignature = declaredRuns;
        }
    }
    if (styleRunCount > 0) {
        NSData *rasterRuns = CjguiComposableRasterStyleRunData(node,
            [NSData dataWithBytes:styleRuns length:(NSUInteger)styleRunCount * sizeof(CjguiInternalTextStyleRun)]);
        NSAttributedString *attributed = CjguiComposableAttributedText(node, text, attributes,
            rasterRuns.bytes, (uint32_t)(rasterRuns.length / sizeof(CjguiInternalTextStyleRun)));
        [attributed drawWithRect:textRect
                         options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading];
    } else {
        // Unchanged single-style path: no attributed string is built at all.
        [text drawWithRect:textRect
                   options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                attributes:attributes];
    }
#ifdef CJGUI_INTERNAL_TESTING
    metalView.testComposableTextStaticDrawWithLayoutMicros = CjguiSaturatingAddU64(
        metalView.testComposableTextStaticDrawWithLayoutMicros, CjguiMonotonicMicros() - drawStarted);
#endif
    }
    [NSGraphicsContext restoreGraphicsState];
    [NSGraphicsContext setCurrentContext:previousContext];

    uint8_t *pixels = bgra.mutableBytes;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t normalizeStarted = CjguiMonotonicMicros();
#endif
    CjguiNormalizeTextBitmapBGRA(pixels, width, height, bytesPerRow);
#ifdef CJGUI_INTERNAL_TESTING
    metalView.testComposableTextNormalizeMicros = CjguiSaturatingAddU64(
        metalView.testComposableTextNormalizeMicros, CjguiMonotonicMicros() - normalizeStarted);
#endif
    CGContextRelease(bitmapContext);
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                            width:width height:height mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModeShared;
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t textureCreateStarted = CjguiMonotonicMicros();
#endif
    id<MTLTexture> texture = [metalView.device newTextureWithDescriptor:descriptor];
#ifdef CJGUI_INTERNAL_TESTING
    metalView.testComposableTextTextureCreateMicros = CjguiSaturatingAddU64(
        metalView.testComposableTextTextureCreateMicros, CjguiMonotonicMicros() - textureCreateStarted);
#endif
    if (!texture) {
        CjguiDropTextCpuScratch(metalView, byteCount);
        return nil;
    }
    uint64_t workloadUploadStarted = CjguiMonotonicMicros();
    uint64_t diagnosticUploadStarted = diagnosticTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    if (diagnosticTiming) diagnosticSession.diagnosticRasterNanoseconds = CjguiSaturatingAddU64(
        diagnosticSession.diagnosticRasterNanoseconds, diagnosticUploadStarted - diagnosticRasterStarted);
    metalView.textRasterCount = CjguiSaturatingAddU64(metalView.textRasterCount, 1);
    metalView.textRasterBytes = CjguiSaturatingAddU64(metalView.textRasterBytes, byteCount);
    metalView.textRasterMicros = CjguiSaturatingAddU64(metalView.textRasterMicros,
                                                        workloadUploadStarted - rasterStarted);
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t uploadStarted = workloadUploadStarted;
    CjguiRecordTextWork(metalView, node.node.projectionVersion,
                        [displayText lengthOfBytesUsingEncoding:NSUTF8StringEncoding], reason);
    metalView.testComposableTextRasterCount = CjguiSaturatingAddU64(metalView.testComposableTextRasterCount, 1);
    metalView.testComposableTextRasterBytes = CjguiSaturatingAddU64(metalView.testComposableTextRasterBytes, byteCount);
    metalView.testComposableTextRasterMicros = CjguiSaturatingAddU64(metalView.testComposableTextRasterMicros,
                                                                       uploadStarted - rasterStarted);
#endif
    [texture replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0 withBytes:bgra.bytes bytesPerRow:bytesPerRow];
    uint64_t diagnosticUploadEnded = diagnosticTiming ? CjguiDiagnosticMonotonicNanoseconds() : 0;
    if (diagnosticTiming) diagnosticSession.diagnosticUploadNanoseconds = CjguiSaturatingAddU64(
        diagnosticSession.diagnosticUploadNanoseconds, diagnosticUploadEnded - diagnosticUploadStarted);
    uint64_t workloadUploadEnded = CjguiMonotonicMicros();
    metalView.textUploadCount = CjguiSaturatingAddU64(metalView.textUploadCount, 1);
    metalView.textUploadBytes = CjguiSaturatingAddU64(metalView.textUploadBytes, byteCount);
    metalView.textUploadMicros = CjguiSaturatingAddU64(metalView.textUploadMicros,
                                                        workloadUploadEnded - workloadUploadStarted);
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t uploadEnded = workloadUploadEnded;
    metalView.testComposableTextUploadCount = CjguiSaturatingAddU64(metalView.testComposableTextUploadCount, 1);
    metalView.testComposableTextUploadBytes = CjguiSaturatingAddU64(metalView.testComposableTextUploadBytes, byteCount);
    metalView.testComposableTextUploadMicros = CjguiSaturatingAddU64(metalView.testComposableTextUploadMicros,
                                                                       uploadEnded - uploadStarted);
#endif
    CjguiDropTextCpuScratch(metalView, byteCount);
    if (outByteCount) *outByteCount = byteCount;
    return texture;
}

static CjguiInternalRendererStatus CjguiCandidateFailure(CJGuiInternalSession *ctx,
    CjguiInternalRendererStatus status, const char *branch, uint64_t actual, uint64_t expected);

static id<MTLTexture> CjguiComposableTextTexture(CJGuiInternalMetalView *metalView,
                                                  CJGuiInternalComposableSceneNode *node,
                                                  CGFloat scaleX, CGFloat scaleY,
                                                  NSString *displayText
#ifdef CJGUI_INTERNAL_TESTING
                                                  , CjguiInternalTextWorkReason reason
#endif
                                                  ) {
    CJGuiInternalSession *candidateCtx = metalView
        ? CjguiLookupSession(metalView.sessionToken) : nil;
#define CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE(name, actualValue, expectedValue) do { \
    char candidateFailureBranch[128]; \
    snprintf(candidateFailureBranch, sizeof(candidateFailureBranch), "%s/node=%llu", (name), \
        (unsigned long long)(node ? node.node.nodeId : 0)); \
    (void)CjguiCandidateFailure(candidateCtx, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, \
        candidateFailureBranch, (uint64_t)(actualValue), (uint64_t)(expectedValue)); \
} while (0)
    NSRect textureRect = CjguiComposableTextTextureRectForNodeWithText(node, displayText);
    if (NSIsEmptyRect(textureRect)) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.empty_rect", 0, 1);
        return nil;
    }
    NSString *key = CjguiComposableTextTextureKey(node, scaleX, scaleY, displayText, textureRect);
    if (key.length == 0) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.empty_key", key.length, 1);
        return nil;
    }
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(textureRect,
        CjguiComposableTextNodeLayoutRect(node), scaleX, &plannedBytes);
    if (tiles.count == 0 || plannedBytes == 0) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.no_tiles", tiles.count, plannedBytes);
        return nil;
    }
    // M1（resize 层失效）：tile 覆盖提前复用同样要求**容器宽度未变**——同文字
    // 改宽时 tile 纹理可逐像素复用，但持留排版必须按新宽度重排，否则几何查询
    // 以旧宽度排版作答。
    CjguiTextRasterSourceCredential *retainedSource =
        CjguiRetainedLayoutRasterSource(node, scaleX, displayText, textureRect, tiles);
    BOOL retainedSourceMatches = CjguiTextRasterPixelsEqual(node.textTextureSourceCredential, retainedSource);
    if (retainedSourceMatches && CjguiComposableTextTilesAlreadyCovered(node, key, tiles, scaleX)) {
        CjguiAdoptRetainedTextRasterSource(node, retainedSource, tiles);
        id<MTLTexture> retainedTexture = node.textTexture ?: node.textTileTextures.firstObject;
        if (!retainedTexture) {
            CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.covered_resource_nil",
                node.textTileTextures.count, 1);
            return nil;
        }
        return retainedTexture;
    }
    NSMutableArray<id<MTLTexture>> *prepared = [NSMutableArray arrayWithCapacity:tiles.count];
    uint64_t actualBytes = 0;
    // Multiline text uses one candidate-scoped TextKit layout regardless of
    // tile count. Otherwise a narrow single tile takes drawWithRect's full
    // document layout while the same node split into two tiles stays bounded.
    // Small single-tile controls retain their fused drawWithRect path.
    // 2026-09-26(B2):**所有文本节点一律准备并持留排版产物** —— 契约要求几何查询
    // "取自绘制实际使用的 accepted 排版、且查询不重排",故每个文本节点都必须有可查索引;
    // 原先只覆盖多行 / 多 tile,导致单 tile 文本走 drawWithRect、查询恒得 GEOMETRY_EMPTY(实测 2 MiB 夹具)。
    BOOL needsSharedLayout = YES;
    // M1（resize 层失效）：持留排版只在**容器宽度未变**时复用——缓存键含文字/
    // 样式/缩放但不含节点宽度，同文字改宽（resize）会把旧宽度排的版当当前事实
    // 回答（native 反例：宽 160→320 后同字节区段行数不变）。
    CGFloat reusedContentWidth = 0.0;
    if (node.preparedTextLayout.container) {
        NSRect reuseBounds = NSMakeRect(0.0, 0.0, (CGFloat)node.node.width, (CGFloat)node.node.height);
        CGFloat reuseInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
        reusedContentWidth = NSWidth(NSInsetRect(reuseBounds, 7.0, reuseInset));
    }
    CjguiPreparedTextNodeLayout *sharedLayout =
        ([node.textTextureCacheKey isEqualToString:key] && node.preparedTextLayout.container &&
         fabs(node.preparedTextLayout.container.size.width - reusedContentWidth) < 0.001)
        ? node.preparedTextLayout : nil;
    if (!sharedLayout) sharedLayout=CjguiReusableReadonlyLayout(node,displayText,scaleX);
    if (!sharedLayout) sharedLayout = needsSharedLayout ?
        CjguiPrepareTextNodeLayout(node, displayText, scaleX,
            CjguiComposableDecodeStyleRuns(
                [CjguiLookupSession(metalView.sessionToken) composableTextStyleRunsRaw][@(node.node.nodeId)]),
            CjguiLookupSession(metalView.sessionToken)) : nil;
#ifdef CJGUI_INTERNAL_TESTING
    if (needsSharedLayout && metalView.testForceSharedTextLayoutNilOnce) {
        metalView.testForceSharedTextLayoutNilOnce = NO;
        sharedLayout = nil;
    }
#endif
    if (needsSharedLayout && !sharedLayout) {
        NSRect bounds = NSMakeRect(0.0, 0.0, (CGFloat)node.node.width, (CGFloat)node.node.height);
        CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
        NSRect textRect = NSInsetRect(bounds, 7.0, verticalInset);
        // An empty inset has no glyphs to prepare. For a drawable text area,
        // nil means preparation failed: reject the candidate instead of
        // silently switching the multiline node to per-tile drawWithRect.
        if (!NSIsEmptyRect(textRect) && textRect.size.width > 0 && textRect.size.height > 0) {
            CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.layout_prepare_nil",
                (uint64_t)node.node.width, (uint64_t)node.node.height);
            return nil;
        }
    }
    CjguiTextRasterSourceCredential *candidateSource = sharedLayout
        ? CjguiReadonlyRasterCredential(node,sharedLayout,displayText,scaleX,textureRect,tiles) : nil;
    CjguiPreparedTextNodeLayout *sealedRasterLayout = candidateSource
        ? CjguiCreateSealedRasterLayout(candidateSource) : nil;
    if (candidateSource && !sealedRasterLayout) candidateSource = nil;
    CjguiPreparedTextNodeLayout *painterLayout = sealedRasterLayout ?: sharedLayout;
    BOOL sourceMatchesRetainedTiles = CjguiTextRasterPixelsEqual(
        node.textTextureSourceCredential, candidateSource);
    for (NSValue *rectValue in tiles) {
        @autoreleasepool {
            id<MTLTexture> retained = sourceMatchesRetainedTiles
                ? CjguiComposableRetainedTextTile(node, key, rectValue.rectValue, scaleX) : nil;
            if (retained) {
                uint64_t retainedBytes = (uint64_t)retained.width * (uint64_t)retained.height * 4u;
                [prepared addObject:retained];
                actualBytes += retainedBytes;
                continue;
            }
            uint64_t tileBytes = 0;
            id<MTLTexture> texture = CjguiRasterComposableTextTexture(metalView, node, scaleX, scaleY, displayText,
                                                               rectValue.rectValue, &tileBytes,
                                                               painterLayout
#ifdef CJGUI_INTERNAL_TESTING
                                                               , reason
#endif
                                                               , NULL, 0);
            if (!texture || tileBytes == 0) {
                CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE(
                    texture ? "text_texture.tile_raster_zero_bytes" : "text_texture.tile_raster_nil",
                    texture ? tileBytes : 0, 1);
                return nil;
            }
            [prepared addObject:texture];
            actualBytes += tileBytes;
        }
    }
    if (actualBytes != plannedBytes) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.actual_planned_mismatch",
            actualBytes, plannedBytes);
        return nil;
    }
    node.textTexture = prepared.count == 1 ? prepared.firstObject : nil;
    node.textTileTextures = prepared.count > 1 ? [prepared copy] : nil;
    node.textTileRects = prepared.count > 1 ? tiles : nil;
    node.textTextureByteCount = actualBytes; node.textTextureCacheKey = key;
    node.textTextureRect = prepared.count == 1 ? tiles.firstObject.rectValue : CjguiComposableTextTileUnion(tiles);
    node.textTileLayoutOrigin = NSMakePoint((CGFloat)node.node.x, (CGFloat)node.node.y);
    node.preparedTextLayout = sharedLayout;
    // The credential becomes the texture's provenance only after every tile
    // has completed rasterization and upload.
    node.textTextureSourceCredential = candidateSource;
    node.textVisibilityRasterLayout = (CjguiKeepMultilineSourcePaintLayout(candidateCtx, node) ||
        CjguiObserveAllTextSurfaceFrames()) ? sealedRasterLayout : nil;
    node.readonlyTextPaintFacts = painterLayout
        ? painterLayout.readonlyTextPaintFacts : (CjguiReadonlyTextPaintFacts){0};
    id<MTLTexture> firstPreparedTexture = prepared.firstObject;
    if (!firstPreparedTexture) {
        CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE("text_texture.prepared_array_empty", prepared.count, 1);
        return nil;
    }
#undef CJGUI_RECORD_COMPOSABLE_TEXTURE_FAILURE
    return firstPreparedTexture;
}

// An owner acknowledgement for the still-focused, same-identity input is not
// a new visual candidate.  The Cangjie bridge deliberately omits its value so
// setNodesFromProjection can retain the already accepted NSTextView value;
// replacing the retained active texture here would rasterize and upload that
// exact text/caret state again immediately afterwards.  Keep the existing
// scene-owned resource through this narrow hand-off. Any identity, kind,
// style, scale, tile, external-value, or retry difference still reaches
// refreshGpuTextForActiveInput and gets its normal body-cache-key check;
// selection, marked ranges and the caret are direct scene geometry.
static BOOL CjguiComposableTextResourceAcknowledgesActiveLocalInput(
    CJGuiInternalComposableSceneNode *node, CJGuiInternalComposableSceneNode *live) {
    if (!node || !live || node.node.preservesActiveLocalText == 0) return NO;
    // `preservesActiveLocalText` is the one-shot transport hint, while an
    // empty staged value is its concrete Cangjie-to-NSString hand-off form.
    // A non-empty value remains a visual candidate (including geometry or
    // tile changes in native scene probes) and must prepare normally.
    if (node.value.length != 0) return NO;
    uint32_t kind = node.node.nodeKind;
    if (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
        kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) return NO;
    return node.node.nodeId == live.node.nodeId &&
        node.node.resourceId == live.node.resourceId && kind == live.node.nodeKind;
}

static void CjguiTraceSingleLinePlacement(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, unsigned phase);

// Clears ONE node's derived text resource fields. Semantic content (value,
// label, geometry, identity) is untouched, so the node can be re-prepared
// verbatim. ARC releases only this holder's strong references; a texture
// object shared with another node stays alive through that other holder.
static void CjguiReleaseComposableTextResource(CJGuiInternalComposableSceneNode *node) {
    if (!node) return;
    node.textTexture = nil;
    node.textTileTextures = nil;
    node.textTileRects = nil;
    node.textTextureCacheKey = @"";
    node.textTextureSourceCredential = nil; node.textVisibilityRasterLayout = nil;
    node.readonlyTextPaintFacts = (CjguiReadonlyTextPaintFacts){0};
    node.textTextureByteCount = 0;
    node.textTextureRect = NSZeroRect;
}

// The unchanged-slot fast path does no scene search. Only a changed static
// identity searches the bounded accepted scene; no global cache or input proxy
// migration is introduced. Slot aliasing remains a separate COW decision.
static CJGuiInternalComposableSceneNode *CjguiCandidateWithStaticTextSource(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *candidate, const CjguiInternalRendererComposableNode *raw,
    uint32_t index, uint64_t version) {
    if (!CjguiComposableHasImmutableTextPixels(raw->nodeKind) ||
        (candidate.node.nodeId == raw->nodeId && candidate.node.resourceId == raw->resourceId &&
         candidate.node.nodeKind == raw->nodeKind)) return candidate;
    for (CJGuiInternalComposableSceneNode *source in ctx.composableNodes) {
        if (source.node.nodeId == raw->nodeId && source.node.resourceId == raw->resourceId &&
            source.node.nodeKind == raw->nodeKind)
            return CjguiCloneComposableSceneNode(ctx, source, index, version);
    }
    CJGuiInternalComposableSceneNode *slot = index < ctx.composableNodes.count ? ctx.composableNodes[index] : nil;
    if (candidate == slot) candidate = CjguiCloneComposableSceneNode(ctx, slot, index, version);
    if (candidate) {
        CjguiReleaseComposableTextResource(candidate);
        candidate.preparedTextLayout = nil;
        candidate.textMeasureValid = NO;
    }
    return candidate;
}

// A rejected scene transaction must not keep candidate-unique derived text
// resources alive until the next configure or close. Only staged entries that
// are NOT the committed node at the same index are cleared: a COW-shared
// entry IS the accepted scene's own holder and is never touched. Clearing
// derived fields only (never semantic content) keeps even a direct same-
// candidate retry correct, because empty derived state is simply re-prepared.
// When a staged clone still shares the accepted texture object, the committed
// node's own strong reference keeps that texture alive; this helper releases
// the candidate's hold, never the accepted scene's.
static void CjguiReleaseFailedCandidateTextResources(CJGuiInternalSession *ctx) {
    if (!ctx) return;
    for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; index++) {
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
        CJGuiInternalComposableSceneNode *live = index < ctx.composableNodes.count ? ctx.composableNodes[index] : nil;
        if (!node || node == live) continue;
        CjguiReleaseComposableTextResource(node);
    }
}

// Defined after the overlay @interface (it reads the active-input identity
// properties); declared here because the prepare pass runs earlier in file.
static BOOL CjguiStagedNodeIsFocusedInput(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node);
static BOOL CjguiStagedFocusedMultilineTilesNeedPreparation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale);
static CjguiInternalRendererStatus CjguiPrepareStagedFocusedMultilineTiles(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale, uint64_t retainedAcceptedBytes,
    uint64_t alreadyFreshBytes, uint64_t *outFreshBytes);
static BOOL CjguiStagedFocusedSingleLineTilesNeedPreparation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale);
static CjguiInternalRendererStatus CjguiPrepareStagedFocusedSingleLineTiles(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale, uint64_t retainedAcceptedBytes,
    uint64_t alreadyFreshBytes, uint64_t *outFreshBytes);

// Defined later in the file but needed by the prepare pass, which converts a
// node-local declared caret into the view-space rect decorations are stored in.
static NSRect CjguiComposableRect(CJGuiInternalComposableSceneNode *node, NSView *view);

static NSArray<id<MTLTexture>> *CjguiComposableTextTexturesInNodes(
    NSArray<CJGuiInternalComposableSceneNode *> *nodes) {
    NSMutableArray<id<MTLTexture>> *textures = [NSMutableArray array];
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (node.textTexture) [textures addObject:node.textTexture];
        for (id<MTLTexture> texture in node.textTileTextures)
            if (texture) [textures addObject:texture];
    }
    return [textures copy];
}

// Count physical texture generations exactly once across the accepted scene
// and all GPU submissions. An old generation can outlive its scene node; a
// shared tile or cache hit must not be charged twice. Candidate fresh bytes
// are added by the caller before any allocation.
static uint64_t CjguiComposableRetainedTextTextureBytes(CJGuiInternalSession *ctx) {
    NSHashTable<id<MTLTexture>> *unique = [NSHashTable hashTableWithOptions:
        NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
    for (id<MTLTexture> texture in CjguiComposableTextTexturesInNodes(ctx.composableNodes))
        [unique addObject:texture];
    [ctx.submittedTextLedger addUnfinishedTexturesTo:unique];
    NSMutableArray<CjguiComposablePreparation *> *preparations =
        [ctx.retiringComposablePreparations mutableCopy] ?: [NSMutableArray array];
    if (ctx.composablePreparation) [preparations addObject:ctx.composablePreparation];
    for (CjguiComposablePreparation *preparation in preparations) {
        for (id<MTLTexture> texture in CjguiComposableTextTexturesInNodes(preparation.nodes))
            [unique addObject:texture];
        for (id<MTLTexture> texture in preparation.textures) [unique addObject:texture];
    }
    NSMutableArray<CjguiSourceProxyPreparation *> *sourcePreparations =
        [ctx.retiringSourceProxyPreparations mutableCopy] ?: [NSMutableArray array];
    if (ctx.sourceProxyPreparation) [sourcePreparations addObject:ctx.sourceProxyPreparation];
    for (CjguiSourceProxyPreparation *preparation in sourcePreparations) {
        if (preparation.target)
            for (id<MTLTexture> texture in CjguiComposableTextTexturesInNodes(@[preparation.target]))
                [unique addObject:texture];
        for (id<MTLTexture> texture in preparation.textures) [unique addObject:texture];
    }
    return CjguiCountRetainedTextTextureBytes(unique);
}

// Defined after the concrete overlay interface. These are read-only source
// proofs; unlike focused staging helpers they never configure a live proxy.
static BOOL CjguiPreparationNativeSourceMatches(CJGuiInternalSession *ctx,
    CjguiComposablePreparation *preparation);
static const char *CjguiPreparationActiveNodeReuseRefusal(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, NSString *desiredRuns, CGFloat scale);

static CjguiInternalRendererStatus CjguiPreparationUnsupported(CJGuiInternalSession *ctx,
    CjguiComposablePreparation *p,CJGuiInternalComposableSceneNode *node,const char *reason) {
    // Optional, bounded attribution at the actual refusing branch. No body or
    // business value is logged, and the default path adds no sample storage.
    if(getenv("CJGUI_PREPARATION_UNSUPPORTED_TRACE") && ctx.preparationFallbackTraceCount<32) {
        fprintf(stderr,"CJGUI_PREPARATION_UNSUPPORTED sample=%u mono_ns=%llu session=%llu generation=%llu preparation=%llu scene=%llu node=%llu kind=%u phase=%u reason=%s\n",
            ++ctx.preparationFallbackTraceCount,(unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
            (unsigned long long)ctx.rendererSessionToken,(unsigned long long)ctx.sessionGeneration,
            (unsigned long long)p.preparationId,(unsigned long long)p.projectionVersion,
            (unsigned long long)node.node.nodeId,node.node.nodeKind,(unsigned)p.phase,reason);
    }
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
}

static void CjguiResetPreparationNodeCursor(CjguiComposablePreparation *p) {
    p.phase = 0; p.tileCursor = 0; p.text = nil; p.key = nil; p.tiles = nil;
    p.textures = nil; p.sourceLayout = nil; p.painter = nil; p.sourceCredential = nil;
    p.plannedBytes = 0; p.producedBytes = 0;
}

static BOOL CjguiRetireComposablePreparationUnit(CJGuiInternalSession *ctx) {
    CjguiComposablePreparation *p = ctx.retiringComposablePreparations.firstObject;
    if (!p) return NO;
    if (p.textWork.job || p.textWork.waitingTicket) {
        CjguiCancelTextPreparationWorker(p);
        if (p.textWork.job) {
            if (CjguiTextWorkIsLive(p.textWork.job)) return NO;
            CjguiTextWorkFinish(p.textWork, NO);
        }
    }
    if (p.textures.count) { [p.textures removeLastObject]; return YES; }
    // Release at most one bounded node/layout graph per unit, including its
    // textures. An accepted/GPU-shared resource retains its independent hold.
    if (p.nodes.count) { [p.nodes removeLastObject]; return YES; }
    CjguiResetPreparationNodeCursor(p);
    [ctx.retiringComposablePreparations removeObjectAtIndex:0];
    return YES;
}

// Reclamation owns a bounded allowance as well as the unchanged two-graph
// quota. A live worker yields immediately; retirement is never busy-waited.
static BOOL CjguiDrainComposableRetirement(CJGuiInternalSession *ctx, uint64_t ownerDeadline) {
    uint64_t now = cjgui_internal_renderer_owner_clock_ns();
    uint64_t limit = now + 1000000ull;
    if (ownerDeadline && ownerDeadline < limit) limit = ownerDeadline;
    for (NSUInteger unit = 0; unit < 256 && ctx.retiringComposablePreparations.count; ++unit) {
        if (cjgui_internal_renderer_owner_clock_ns() >= limit ||
            !CjguiRetireComposablePreparationUnit(ctx)) break;
    }
    return ctx.retiringComposablePreparations.count < 2;
}

// Reading viewport belongs to the overlay's retained identity map. Staged
// candidate preparation must stamp it before computing a static multiline
// texture key or raster source, so the declared value and pixels agree.
@protocol CjguiReadingViewportLookup <NSObject>
- (CGFloat)multilineScrollOffsetForNode:(CJGuiInternalComposableSceneNode *)node;
@end

static CGFloat CjguiStagedReadingScrollForNode(CJGuiInternalSession *ctx,
                                               CJGuiInternalComposableSceneNode *node) {
    id<CjguiReadingViewportLookup> overlay = (id<CjguiReadingViewportLookup>)ctx.composableSceneOverlay;
    return overlay ? [overlay multilineScrollOffsetForNode:node] : 0.0;
}

// A warm static tile can be recognized twice before the same candidate
// reaches the screen. The first check proves that the private node already
// holds complete pixels for its current declarations and detached TextKit
// layout. Carry that fact only to this preparation's own commit.
@interface CjguiPreparedStaticRasterValidation : NSObject {
@public
    CjguiInternalRendererComposableNode declaration;
    CjguiInternalRendererComposableGeometry geometry;
}
@property(nonatomic, assign) uint64_t preparation;
@property(nonatomic, assign) uint64_t generation;
@property(nonatomic, assign) uint64_t scene;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *layout;
@property(nonatomic, strong) CjguiTextRasterSourceCredential *source;
@property(nonatomic, copy) NSString *styleRuns;
@end
@implementation CjguiPreparedStaticRasterValidation
@end

static BOOL CjguiUsePreparedStaticRasterValidation(void) {
    static dispatch_once_t once;
    static BOOL enabled;
    dispatch_once(&once, ^{
        const char *setting = getenv("CJGUI_PREPARED_STATIC_RASTER_VALIDATION");
        enabled = !setting || strcmp(setting, "0") != 0;
    });
    return enabled;
}

static void CjguiRememberPreparedStaticRaster(CjguiComposablePreparation *p,
    CJGuiInternalComposableSceneNode *node, CjguiTextRasterSourceCredential *source) {
    CjguiPreparedTextNodeLayout *layout = node.preparedTextLayout;
    // Paint overlays may borrow a layout with scoped temporary attributes.
    // A live or paint-overlaid TextKit graph still uses the full check.
    if (!CjguiUsePreparedStaticRasterValidation() || !source ||
        !CjguiComposableHasImmutableTextPixels(node.node.nodeKind) ||
        !layout || layout.paintOverlay || layout.layoutManager.delegate ||
        layout.storage.delegate) return;
    for (NSDictionary *run in source.temporaryAttributeRuns)
        if ([run[@"attributes"] count]) return;
    CjguiPreparedStaticRasterValidation *validation = [CjguiPreparedStaticRasterValidation new];
    validation->declaration = node.node;
    validation->geometry = node.geometry;
    validation.preparation = p.preparationId;
    validation.generation = p.sessionGeneration;
    validation.scene = p.projectionVersion;
    validation.layout = layout;
    validation.source = source;
    validation.styleRuns = node.styleRunsSignature;
    node.preparedStaticRasterValidation = validation;
}

static BOOL CjguiReadStaticRasterAttributesMatch(CjguiPreparedTextNodeLayout *layout,
    CjguiTextRasterSourceCredential *source) {
    NSTextStorage *storage = layout.storage;
    NSLayoutManager *manager = layout.layoutManager;
    NSTextContainer *container = layout.container;
    NSDictionary *frozen = source.layoutDescription;
    if (!storage || !manager || !container || ![storage.string isEqualToString:source.body] ||
        [frozen[@"container"] unsignedLongLongValue] != (uintptr_t)(__bridge void *)container ||
        !NSEqualSizes(container.containerSize,[frozen[@"container_size"] sizeValue]) ||
        !NSEqualRects(layout.textRect,[frozen[@"text_rect"] rectValue]) ||
        container.lineBreakMode != [frozen[@"container_line_break"] integerValue] ||
        container.lineFragmentPadding != [frozen[@"container_padding"] doubleValue] ||
        container.maximumNumberOfLines != [frozen[@"container_max_lines"] unsignedIntegerValue] ||
        container.widthTracksTextView != [frozen[@"container_tracks_width"] boolValue] ||
        container.heightTracksTextView != [frozen[@"container_tracks_height"] boolValue] ||
        manager.allowsNonContiguousLayout != [frozen[@"lm_noncontiguous"] boolValue] ||
        manager.backgroundLayoutEnabled != [frozen[@"lm_background"] boolValue] ||
        manager.usesFontLeading != [frozen[@"lm_font_leading"] boolValue] ||
        manager.showsInvisibleCharacters != [frozen[@"lm_invisible"] boolValue] ||
        manager.showsControlCharacters != [frozen[@"lm_controls"] boolValue]) return NO;
    return CjguiFrozenRasterAttributesMatch(storage,manager,source);
}

static BOOL CjguiPreparedStaticRasterMatches(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CjguiPreparedStaticRasterValidation *validation,
    CGFloat scale, NSString *text, NSRect coverage, NSArray<NSValue *> *tiles, NSString *appearanceName) {
    if (!validation) return NO;
    CjguiPreparedFrameResourceProof *proof = ctx.stagedFrameResourceProof;
    CjguiPreparedTextNodeLayout *layout = node.preparedTextLayout;
    CjguiTextRasterSourceCredential *source = validation.source;
    if (!proof || proof.preparationId != validation.preparation ||
        proof.sessionGeneration != validation.generation ||
        proof.sceneVersion != validation.scene ||
        ctx.stagedComposableSceneVersion != validation.scene ||
        layout != validation.layout || layout.paintOverlay ||
        layout.contentAlignX != node.node.contentAlignX || layout.contentAlignY != node.node.contentAlignY ||
        layout.layoutManager.delegate || layout.storage.delegate ||
        node.textTextureSourceCredential != source || scale != source.scale ||
        ![node.styleRunsSignature isEqualToString:validation.styleRuns] ||
        ![text isEqualToString:source.body] ||
        ![appearanceName isEqualToString:source.layoutDescription[@"appearance"]] ||
        !NSEqualRects(coverage,source.coverage) || ![tiles isEqualToArray:source.tiles] ||
        CjguiStagedNodeIsFocusedInput(ctx,node)) return NO;
    CjguiInternalRendererComposableNode declaration = node.node;
    CjguiInternalRendererComposableGeometry geometry = node.geometry;
    return memcmp(&declaration,&validation->declaration,sizeof(declaration)) == 0 &&
        memcmp(&geometry,&validation->geometry,sizeof(geometry)) == 0 &&
        CjguiReadStaticRasterAttributesMatch(layout,source);
}

static CjguiInternalRendererStatus CjguiAdvanceComposablePreparationUnit(
    CJGuiInternalSession *ctx, CjguiComposablePreparation *p) {
    if (p.ready) return CJGUI_INTERNAL_RENDERER_OK;
    if (p.filled.count != p.nodes.count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (p.nodeCursor >= p.nodes.count) { p.ready = YES; return CJGUI_INTERNAL_RENDERER_OK; }
    CJGuiInternalComposableSceneNode *node = p.nodes[p.nodeCursor];
    if (p.phase == 0) {
        if (node.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) {
            if (![p.declaredImages containsIndex:p.nodeCursor]) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            NSString *key=nil;uint32_t state=0;
            id<MTLTexture> texture=CjguiComposableImageTexture(ctx,p.sessionToken,node.imageResourcePath,
                node.imageResourceId,node.imageResourceVersion,nil,&key,&state);
            if (state==CjguiComposableImageResourceLoading || state==CjguiComposableImageResourceBusy)
                return CJGUI_INTERNAL_RENDERER_OK;
            if (texture) {node.imageTexture=texture;node.imageTextureContentKey=key ?: @"";}
            // Failed/empty ordinary assets preserve the established placeholder
            // contract. They cannot leave an action permanently pending.
            CjguiReleaseComposableTextResource(node);node.preparedTextLayout=nil;
            p.nodeCursor++;return CJGUI_INTERNAL_RENDERER_OK;
        }
        NSString *desiredRuns = p.runs[@(node.node.nodeId)] ?: @"";
        if (CjguiStagedNodeIsFocusedInput(ctx, node)) {
            const char *refusal=CjguiPreparationActiveNodeReuseRefusal(ctx,node,desiredRuns,p.scale);
            if(refusal)return CjguiPreparationUnsupported(ctx,p,node,refusal);
            // This is the SAME actual live source and coverage, never a
            // texture transferred from another view/container/layout graph.
            p.nodeCursor++; return CJGUI_INTERNAL_RENDERER_OK;
        }
        CjguiClearComposableTextDecorations(node);
        node.styleRunsSignature = desiredRuns;
        if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) {
            CjguiReleaseComposableTextResource(node); node.preparedTextLayout = nil;
            p.nodeCursor++; return CJGUI_INTERNAL_RENDERER_OK;
        }
        NSString *text = CjguiComposableGpuTextValue(node);
        CjguiPreparedTextNodeLayout *geometryReuse=CjguiReusableReadonlyGeometry(node,text,p.scale);
        BOOL longColdText = !geometryReuse && node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
            text.length >= 1024;
        if (longColdText && !CjguiTextPreparationExtentMemoMatches(node, text)) {
            BOOL handled = NO;
            CjguiInternalRendererStatus workerStatus = CjguiStartOrAdoptColdTextLayout(
                ctx, p, node, text, desiredRuns, &handled);
            if (handled) return workerStatus;
        }
        NSRect coverage = CjguiComposableTextTextureRectForNodeWithText(node, text);
        if (!text.length || node.node.textAlpha <= 0.0 || NSIsEmptyRect(coverage)) {
            CjguiReleaseComposableTextResource(node);
            if (!text.length && CjguiComposableEmptyTextLayoutRect(node, NULL))
                node.preparedTextLayout = CjguiPrepareTextNodeLayout(node, @"", p.scale, nil, ctx);
            p.nodeCursor++; return CJGUI_INTERNAL_RENDERER_OK;
        }
        // The original renderer accepts a nonempty semantic text node whose
        // inset has no preparable geometry. Keep that original path intact;
        // only this known geometry is unsupported by the private TextKit
        // preparation. A nil layout with drawable geometry remains an error.
        if (!CjguiComposableEmptyTextLayoutRect(node, NULL))
            return CjguiPreparationUnsupported(ctx,p,node,"empty_layout_geometry");
        p.text = text; p.coverage = coverage;
        p.key = CjguiComposableTextTextureKey(node, p.scale, p.scale, text, coverage);
        uint64_t plannedBytes = 0;
        p.tiles = CjguiPlanComposableTextTiles(coverage, CjguiComposableTextNodeLayoutRect(node),
            p.scale, &plannedBytes);
        p.plannedBytes = plannedBytes;
        if (!p.tiles.count || !p.plannedBytes)
            return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
        CjguiTextRasterSourceCredential *retained =
            CjguiRetainedLayoutRasterSource(node, p.scale, text, coverage, p.tiles);
        BOOL wholeTileSetRetained = CjguiTextRasterPixelsEqual(node.textTextureSourceCredential, retained) &&
            CjguiComposableTextTilesAlreadyCovered(node, p.key, p.tiles, p.scale);
        if (wholeTileSetRetained || CjguiAdoptCoveredStaticTextSubset(node, retained, p.key, plannedBytes)) {
            if (wholeTileSetRetained) CjguiAdoptRetainedTextRasterSource(node, retained, p.tiles);
            CjguiRememberPreparedStaticRaster(p, node, retained);
            CjguiResetPreparationNodeCursor(p); p.nodeCursor++; return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (longColdText) {
            BOOL handled = NO;
            CjguiInternalRendererStatus workerStatus = CjguiStartOrAdoptColdTextLayout(
                ctx, p, node, text, desiredRuns, &handled);
            if (handled) return workerStatus;
        }
        // A changed source gets its OWN TextKit stack. Never mutate the
        // accepted COW layout or rely on the session's mutable run table.
        p.sourceLayout = geometryReuse ? CjguiReadonlyPaintLayout(node,geometryReuse,text) : nil;
        if (!p.sourceLayout) p.sourceLayout = CjguiPrepareTextNodeLayout(node, text, p.scale,
            CjguiComposableDecodeStyleRuns(desiredRuns), ctx);
        if (!p.sourceLayout) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        p.phase = 1;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (p.phase == 1) {
        NSRect coverage = p.coverage;
        p.sourceCredential = CjguiReadonlyRasterCredential(node,p.sourceLayout,p.text,p.scale,coverage,p.tiles);
        if (!p.sourceCredential) return CjguiPreparationUnsupported(ctx,p,node,"raster_source_unavailable");
        p.painter = CjguiCreateSealedRasterLayout(p.sourceCredential);
        if (!p.painter) return CjguiPreparationUnsupported(ctx,p,node,"sealed_painter_unavailable");
        p.textures = [NSMutableArray arrayWithCapacity:p.tiles.count];
        p.phase = 2; return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (p.phase == 2) {
        // One real tile per unit. Pixel normalization and upload stay inside
        // that unit and are counted; they cannot disguise an oversized draw.
        if (p.tileCursor < p.tiles.count) {
            NSRect rect = p.tiles[p.tileCursor].rectValue;
            NSUInteger width = 0, height = 0, rowBytes = 0; uint64_t tileBytes = 0;
            if (!CjguiCheckedComposableTextTextureBytes(NSWidth(rect), NSHeight(rect), p.scale, p.scale,
                &width, &height, &rowBytes, &tileBytes))
                return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
            uint64_t retained = CjguiComposableRetainedTextTextureBytes(ctx);
            if (retained > CjguiComposableTextTextureByteCapacity ||
                tileBytes > CjguiComposableTextTextureByteCapacity - retained)
                return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
            uint64_t actualBytes = 0;
#ifdef CJGUI_INTERNAL_TESTING
            if (ctx.forcedComposableTextPreparationFailures > 0) {
                ctx.forcedComposableTextPreparationFailures--;
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
#endif
            id<MTLTexture> texture = CjguiRasterComposableTextTexture(ctx.view, node, p.scale, p.scale,
                p.text, rect, &actualBytes, p.painter
#ifdef CJGUI_INTERNAL_TESTING
                , CjguiInternalTextWorkReasonStaticCandidate
#endif
                , NULL, 0);
            if (!texture || !actualBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            [p.textures addObject:texture]; p.producedBytes += actualBytes; p.tileCursor++;
            ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
                CjguiComposableRetainedTextTextureBytes(ctx));
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (p.producedBytes != p.plannedBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        node.textTexture = p.textures.count == 1 ? p.textures.firstObject : nil;
        node.textTileTextures = p.textures.count > 1 ? [p.textures copy] : nil;
        node.textTileRects = p.tiles.count > 1 ? p.tiles : nil;
        node.textTextureCacheKey = p.key; node.textTextureByteCount = p.producedBytes;
        node.textTextureRect = p.tiles.count == 1 ? p.tiles.firstObject.rectValue : CjguiComposableTextTileUnion(p.tiles);
        node.textTileLayoutOrigin = NSMakePoint(node.node.x, node.node.y);
        node.preparedTextLayout = p.sourceLayout;
        // Publish the provenance to this PRIVATE node only after all tiles.
        node.textTextureSourceCredential = p.sourceCredential;
        node.textVisibilityRasterLayout = (CjguiKeepMultilineSourcePaintLayout(ctx, node) ||
            CjguiObserveAllTextSurfaceFrames()) ? p.painter : nil;
        node.readonlyTextPaintFacts = p.painter.readonlyTextPaintFacts;
        ctx.composableTextLayoutPreparationCount = CjguiSaturatingAddU64(ctx.composableTextLayoutPreparationCount, 1);
        CjguiResetPreparationNodeCursor(p); p.nodeCursor++;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

static CjguiInternalRendererStatus CjguiPrepareComposableTextResources(CJGuiInternalSession *ctx) {
    if (!ctx || !ctx.view) {
        if (ctx) (void)CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
            "text_prepare.missing_view/node=0", ctx.view != nil, 1);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#define CJGUI_RECORD_TEXT_PREP_FAILURE(name, nodeIdValue, statusValue, actualValue, expectedValue) do { \
    char candidateFailureBranch[128]; \
    snprintf(candidateFailureBranch, sizeof(candidateFailureBranch), "%s:line=%d/node=%llu", (name), \
        __LINE__, (unsigned long long)(nodeIdValue)); \
    (void)CjguiCandidateFailure(ctx, (statusValue), candidateFailureBranch, \
        (uint64_t)(actualValue), (uint64_t)(expectedValue)); \
} while (0)
    // Run declarations are sent before new node values. Prove all new tagged
    // ranges against the final staged values before any TextKit/texture work,
    // including sparse/empty/transparent nodes that later take a fast path.
    for (CJGuiInternalComposableSceneNode *candidate in ctx.stagedComposableNodes) {
        CjguiInternalRendererStatus runStatus = CjguiComposableValidateSelectionBackgroundRuns(
            ctx.composableTextStyleRunsRaw[@(candidate.node.nodeId)] ?: @"", candidate.value ?: @"");
        if (runStatus != CJGUI_INTERNAL_RENDERER_OK) {
            char candidateFailureBranch[128];
            snprintf(candidateFailureBranch, sizeof(candidateFailureBranch),
                "text_prepare.selection_run_validation/node=%llu", (unsigned long long)candidate.node.nodeId);
            (void)CjguiCandidateFailure(ctx, runStatus, candidateFailureBranch,
                (uint64_t)runStatus, (uint64_t)CJGUI_INTERNAL_RENDERER_OK);
            return runStatus;
        }
    }
    CJGuiInternalMetalView *metalView = ctx.view;
    CGFloat scale = [metalView currentBackingScale];
    scale = MAX(1.0, scale);
    uint64_t sceneBytes = 0, candidateFreshBytes = 0;
    uint64_t retainedAcceptedBytes = CjguiComposableRetainedTextTextureBytes(ctx);
    if (retainedAcceptedBytes > CjguiComposableTextTextureByteCapacity) {
        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_retained_accepted_total", 0,
            CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
            retainedAcceptedBytes, CjguiComposableTextTextureByteCapacity);
        return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
    }
    static NSUInteger tracePreparedRasterRows = 0;
    const BOOL tracePreparedRaster = tracePreparedRasterRows < 512 &&
        getenv("CJGUI_PRIVATE_RASTER_COMMIT_TRACE") != NULL;
    uint64_t preparedRasterStart = tracePreparedRaster ? cjgui_internal_renderer_owner_clock_ns() : 0;
    NSUInteger preparedRasterReused = 0, preparedRasterFullCheck = 0, preparedRasterMismatch = 0;
    const BOOL shadowPreparedRaster = tracePreparedRaster &&
        getenv("CJGUI_PRIVATE_RASTER_COMMIT_SHADOW") != NULL;
    NSString *currentAppearance = CjguiUsePreparedStaticRasterValidation()
        ? (NSApp.effectiveAppearance.name ?: @"") : nil;
    for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; index++) {
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
        CJGuiInternalComposableSceneNode *live = index < ctx.composableNodes.count ? ctx.composableNodes[index] : nil;
        CjguiPreparedStaticRasterValidation *readyRaster = node.preparedStaticRasterValidation;
        if (readyRaster) node.preparedStaticRasterValidation = nil;
        if (CjguiComposableTextResourceAcknowledgesActiveLocalInput(node, live)) {
            // The empty value acknowledges the native draft, not the old
            // texture coverage. Admit any newly visible multiline cells from
            // that same draft before accepting the candidate geometry.
            BOOL focusedMultiline = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
            BOOL focusedSingleLine = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
                node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT;
            if ((focusedMultiline || focusedSingleLine) && CjguiStagedNodeIsFocusedInput(ctx, node) &&
                (focusedMultiline ? CjguiStagedFocusedMultilineTilesNeedPreparation(ctx, node, scale)
                                  : CjguiStagedFocusedSingleLineTilesNeedPreparation(ctx, node, scale))) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                          ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_focused_ack",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                uint64_t freshBytes = 0;
                CjguiInternalRendererStatus focusedStatus = focusedMultiline
                    ? CjguiPrepareStagedFocusedMultilineTiles(ctx, node, scale, retainedAcceptedBytes,
                        candidateFreshBytes, &freshBytes)
                    : CjguiPrepareStagedFocusedSingleLineTiles(ctx, node, scale, retainedAcceptedBytes,
                        candidateFreshBytes, &freshBytes);
                if (focusedStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    if (focusedStatus == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.focused_ack_status", node.node.nodeId,
                            focusedStatus, focusedStatus, CJGUI_INTERNAL_RENDERER_OK);
                    return focusedStatus;
                }
                if (node.textTextureByteCount > CjguiComposableTextTextureByteCapacity - sceneBytes) {
                    CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_ack_scene_sum", node.node.nodeId,
                        CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                        sceneBytes, node.textTextureByteCount <= CjguiComposableTextTextureByteCapacity
                            ? CjguiComposableTextTextureByteCapacity - node.textTextureByteCount : 0);
                    return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
                }
                sceneBytes += node.textTextureByteCount;
                candidateFreshBytes += freshBytes;
                ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
                    retainedAcceptedBytes + candidateFreshBytes);
                continue;
            }
            // The staged COW node already retains the last active resource.
            // Count it like every other scene-owned texture so this reuse
            // cannot evade the accepted-scene resource cap.
            uint64_t retainedBytes = node.textTextureByteCount;
            if (retainedBytes > 0) {
                if (retainedBytes > CjguiComposableTextTextureByteCapacity ||
                    sceneBytes > CjguiComposableTextTextureByteCapacity - retainedBytes) {
                    CJGUI_RECORD_TEXT_PREP_FAILURE(
                        retainedBytes > CjguiComposableTextTextureByteCapacity
                            ? "text_prepare.budget_ack_retained_bytes" : "text_prepare.budget_ack_retained_scene_sum",
                        node.node.nodeId,
                        CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                        retainedBytes > CjguiComposableTextTextureByteCapacity ? retainedBytes : sceneBytes,
                        retainedBytes > CjguiComposableTextTextureByteCapacity
                            ? CjguiComposableTextTextureByteCapacity
                            : CjguiComposableTextTextureByteCapacity - retainedBytes);
                    return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
                }
                sceneBytes += retainedBytes;
            }
            continue;
        }
        // Decorations are meaningful only while the native TextKit proxy is
        // focused. A sparse staged candidate can still share an accepted
        // active-input node. Copy it before clearing presentation geometry so
        // a failed candidate cannot mutate the accepted selection/caret.
        BOOL hasDecorations = node.textSelectionRects.count > 0 ||
            node.textDeclaredSelectionDecorations.count > 0 ||
            node.textMarkedRects.count > 0 || !NSIsEmptyRect(node.textCaretRect);
        if (node == live && hasDecorations) {
            node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                  ctx.stagedComposableSceneVersion);
            if (!node) {
                CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_decorated_live_node",
                    live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            ctx.stagedComposableNodes[index] = node;
        }
        CjguiClearComposableTextDecorations(node);
        // Candidate caret is applied after all private layouts are ready. No
        // live overlay declaration is consulted during candidate preparation.
        // Focused single-line and integer bodies use the same preaccept tile
        // admission as multiline. Their native draft can differ from the
        // staged owner value, including the empty preserve acknowledgement.
        if ((node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
             node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT) &&
            CjguiStagedNodeIsFocusedInput(ctx, node)) {
            if (CjguiStagedFocusedSingleLineTilesNeedPreparation(ctx, node, scale)) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                          ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_focused_single_line",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                uint64_t freshBytes = 0;
                CjguiInternalRendererStatus focusedStatus = CjguiPrepareStagedFocusedSingleLineTiles(
                    ctx, node, scale, retainedAcceptedBytes, candidateFreshBytes, &freshBytes);
                if (focusedStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    if (focusedStatus == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.focused_single_line_status", node.node.nodeId,
                            focusedStatus, focusedStatus, CJGUI_INTERNAL_RENDERER_OK);
                    return focusedStatus;
                }
                candidateFreshBytes += freshBytes;
            }
            if (node.textTextureByteCount > CjguiComposableTextTextureByteCapacity - sceneBytes) {
                CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_focused_single_scene_sum", node.node.nodeId,
                    CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                    sceneBytes, node.textTextureByteCount <= CjguiComposableTextTextureByteCapacity
                        ? CjguiComposableTextTextureByteCapacity - node.textTextureByteCount : 0);
                return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
            }
            sceneBytes += node.textTextureByteCount;
            ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
                retainedAcceptedBytes + candidateFreshBytes);
            continue;
        }
        BOOL hasGpuText = CjguiComposableNodeHasGpuText(node.node.nodeKind);
        if (hasGpuText) {
            // Run metrics can change the measured clip intersection. Stamp
            // the candidate declaration before deciding whether it has
            // pixels, or the allocation and raster paths can disagree.
            NSString *desiredRuns = ctx.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"";
            if (![(node.styleRunsSignature ?: @"") isEqualToString:desiredRuns]) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                          ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_style_signature",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                node.styleRunsSignature = desiredRuns;
            }
        }
        NSString *text = hasGpuText ? CjguiComposableGpuTextValue(node) : @"";
        NSRect textureRect = text.length > 0 && node.node.textAlpha > 0.0
            ? CjguiComposableTextTextureRectForNodeWithText(node, text) : NSZeroRect;
        // A fully clipped node contributes no text pixels. The candidate
        // retains the declared text for the next time the node is visible.
        BOOL shouldClear = NSIsEmptyRect(textureRect);
        if (shouldClear) {
            if (node.textTexture || node.textTileTextures.count > 0 ||
                node.textTextureCacheKey.length > 0 || node.textTextureSourceCredential || node.textTextureByteCount > 0) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index, ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_clear_stale_resources",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                node.textTexture = nil; node.textTileTextures = nil; node.textTileRects = nil;
                node.textTextureCacheKey = @""; node.textTextureByteCount = 0;
                node.textTextureSourceCredential = nil; node.textVisibilityRasterLayout = nil;
                node.textTextureRect = NSZeroRect;
            }
            // An EMPTY value that is still inside its clip owns a caret, and the B2
            // invariant says every text node keeps a queryable accepted layout. The
            // pixel path cannot supply one (no tiles, so it never prepares), which
            // left the first empty paragraph answering `pending` forever: no caret on
            // click. Retain the same prepared layout the raster path would have used —
            // zero glyphs, so no texture bytes and no raster work.
            if (text.length > 0) continue;
            // Pixel clipping changes coverage, not this node's source body.
            // A real B selection can already own its exact short layout here;
            // retain that geometry instead of replacing it with an empty body.
            if (node.value.length > 0) continue;
            // Only a node that can own a caret/paragraph belongs in this path. A
            // structure, layer, vector or image node has no text at all; entering it
            // anyway clones the node, and when the rect is thinner than the text
            // inset the preparation returns nil, so the guard below never holds and
            // EVERY refresh clones it again (measured: 18 such nodes x 30 refreshes
            // produced 540 of 570 reported clones).
            if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) {
                // A same-slot kind replacement may inherit accepted text
                // layout state through COW. Retire it once on the candidate;
                // ordinary non-text nodes stay shared verbatim.
                if (node.preparedTextLayout || node.styleRunsSignature.length > 0) {
                    if (node == live) {
                        node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                              ctx.stagedComposableSceneVersion);
                        if (!node) {
                            CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_clear_nontext_state",
                                live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                        }
                        ctx.stagedComposableNodes[index] = node;
                    }
                    node.preparedTextLayout = nil;
                    node.styleRunsSignature = @"";
                }
                continue;
            }
            // A text node whose rect cannot hold the inset has a named "no
            // preparable geometry" state: assigning nil is not a change, so do not
            // pay a COW clone for it on every refresh either.
            if (!CjguiComposableEmptyTextLayoutRect(node, NULL)) continue;
            if (node.preparedTextLayout && node.preparedTextLayout.storage.length == 0) continue;
            if (node == live) {
                node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index, ctx.stagedComposableSceneVersion);
                if (!node) {
                    CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_empty_layout",
                        live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                }
                ctx.stagedComposableNodes[index] = node;
            }
            node.preparedTextLayout = CjguiPrepareTextNodeLayout(node, @"", scale, nil, ctx);
            if (ctx.composableTextLayoutPreparationCount < UINT64_MAX) {
                ctx.composableTextLayoutPreparationCount += 1;
            }
            continue;
        }
        // A static multiline texture is a reading viewport, not always the
        // document head. Staged nodes are new objects at this point, so the
        // retained overlay scroll must be stamped before the key and sealed
        // raster source are computed; the later committed-node loop alone is
        // too late for this candidate.
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT && ctx.composableSceneOverlay)
            node.multilineTextureScroll = CjguiStagedReadingScrollForNode(ctx, node);
        // The declared caret deliberately does NOT participate in the key: caret arrival,
        // move and leave must not invalidate body pixels. It is drawn as a decoration after
        // the texture (see the shape batch), so only the caret's own rect changes.
        NSString *key = CjguiComposableTextTextureKey(node, scale, scale, text, textureRect);
        uint64_t nodeBytes = 0;
        NSArray<NSValue *> *plannedTiles = CjguiPlanComposableTextTiles(textureRect,
            CjguiComposableTextNodeLayoutRect(node), scale, &nodeBytes);
        if (plannedTiles.count == 0 || nodeBytes == 0) {
            CJGUI_RECORD_TEXT_PREP_FAILURE(plannedTiles.count == 0
                    ? "text_prepare.budget_plan_has_no_tiles" : "text_prepare.budget_plan_has_zero_bytes",
                node.node.nodeId,
                CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                plannedTiles.count == 0 ? plannedTiles.count : nodeBytes, 1);
            return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
        }
        BOOL covered = CjguiComposableTextTilesAlreadyCovered(node, key, plannedTiles, scale);
        // An untouched accepted object already carries its current proof. A
        // private declaration, including a reordered clone, must qualify and
        // publish a proof for THIS geometry even when every tile is covered.
        CjguiTextRasterSourceCredential *currentSource = nil;
        BOOL alreadyValidated = covered && node != live &&
            CjguiPreparedStaticRasterMatches(ctx,node,readyRaster,scale,text,textureRect,plannedTiles,currentAppearance);
        if (alreadyValidated && shadowPreparedRaster) {
            CjguiTextRasterSourceCredential *shadow = CjguiRetainedLayoutRasterSource(node,
                scale,text,textureRect,plannedTiles);
            if (!CjguiTextRasterSourceCredentialsEqual(node.textTextureSourceCredential,shadow)) {
                alreadyValidated = NO;
                preparedRasterMismatch++;
            }
        }
        BOOL pixelsMatch = covered && (node == live || alreadyValidated);
        if (alreadyValidated) {
            currentSource = readyRaster.source;
            preparedRasterReused++;
        } else if (node != live || !covered) {
            preparedRasterFullCheck++;
            currentSource = CjguiRetainedLayoutRasterSource(node, scale, text, textureRect, plannedTiles);
            pixelsMatch = CjguiTextRasterPixelsEqual(node.textTextureSourceCredential, currentSource);
        }
        BOOL needsPreparation = !covered || !pixelsMatch;
        if (needsPreparation && getenv("CJGUI_TEXT_PREPARE_TRACE")) {
            fprintf(stderr, "CJGUI_TEXT_PREPARE node=%llu kind=%u size=%lldx%lld tiles=%lu "
                "text_chars=%lu key_same=%d retained_tiles=%lu width_match=%d\n",
                (unsigned long long)node.node.nodeId, node.node.nodeKind,
                (long long)node.node.width, (long long)node.node.height,
                (unsigned long)plannedTiles.count, (unsigned long)text.length,
                [node.textTextureCacheKey isEqualToString:key],
                (unsigned long)(node.textTileTextures.count ?: (node.textTexture ? 1 : 0)),
                node.preparedTextLayout && fabs(node.preparedTextLayout.container.size.width -
                    ((CGFloat)node.node.width - 14.0)) < 0.001);
        }
        if (getenv("PHAROS_TRACE_RUNS") && node.node.nodeId == 200) {
            fprintf(stderr, "PHAROS_TEXTURE node=200 prep=%d sig=%s cached=%s keyLen=%lu\n",
                    (int)needsPreparation,
                    node.styleRunsSignature ? node.styleRunsSignature.UTF8String : "(nil)",
                    node.textTextureCacheKey ? node.textTextureCacheKey.UTF8String : "(nil)",
                    (unsigned long)key.length);
        }
        // The focused input's visible body comes from the active TextKit
        // refresh that the same commit triggers right after this loop; its
        // static candidate form is never drawn this turn. Keep the previous
        // resource (the safe fallback if focus moves first) and charge its
        // retained bytes like the acknowledge path instead of rasterizing the
        // same body twice per geometry or content turn. The active refresh
        // re-admits its own body against the scene budget afterwards.
        if (needsPreparation && CjguiStagedNodeIsFocusedInput(ctx, node)) {
            if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                if (node == live) {
                    node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                          ctx.stagedComposableSceneVersion);
                    if (!node) {
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_focused_multiline",
                            live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                    }
                    ctx.stagedComposableNodes[index] = node;
                }
                uint64_t focusedFreshBytes = 0;
                CjguiInternalRendererStatus focusedStatus = CjguiPrepareStagedFocusedMultilineTiles(
                    ctx, node, scale, retainedAcceptedBytes, candidateFreshBytes, &focusedFreshBytes);
                if (focusedStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    if (focusedStatus == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                        CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.focused_multiline_status", node.node.nodeId,
                            focusedStatus, focusedStatus, CJGUI_INTERNAL_RENDERER_OK);
                    return focusedStatus;
                }
                if (node.textTextureByteCount > CjguiComposableTextTextureByteCapacity - sceneBytes) {
                    CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_focused_multiline_scene_sum", node.node.nodeId,
                        CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                        sceneBytes, node.textTextureByteCount <= CjguiComposableTextTextureByteCapacity
                            ? CjguiComposableTextTextureByteCapacity - node.textTextureByteCount : 0);
                    return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
                }
                sceneBytes += node.textTextureByteCount;
                candidateFreshBytes += focusedFreshBytes;
                ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
                    retainedAcceptedBytes + candidateFreshBytes);
                continue;
            }
            uint64_t retainedBytes = node.textTextureByteCount;
                if (retainedBytes > CjguiComposableTextTextureByteCapacity ||
                    sceneBytes > CjguiComposableTextTextureByteCapacity - retainedBytes) {
                CJGUI_RECORD_TEXT_PREP_FAILURE(
                    retainedBytes > CjguiComposableTextTextureByteCapacity
                        ? "text_prepare.budget_focused_retained_bytes"
                        : "text_prepare.budget_focused_retained_scene_sum", node.node.nodeId,
                    CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                    retainedBytes > CjguiComposableTextTextureByteCapacity ? retainedBytes : sceneBytes,
                    retainedBytes > CjguiComposableTextTextureByteCapacity
                        ? CjguiComposableTextTextureByteCapacity
                        : CjguiComposableTextTextureByteCapacity - retainedBytes);
                return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
            }
            sceneBytes += retainedBytes;
            continue;
        }
        if (nodeBytes == 0 || sceneBytes > CjguiComposableTextTextureByteCapacity - nodeBytes) {
            fprintf(stderr, "PHAROS_BUDGET_REJECT node=%llu nodeBytes=%lu sceneBytes=%lu capacity=%lu "
                    "rectW=%.1f rectH=%.1f textUtf16=%lu kind=%u\n",
                    (unsigned long long)node.node.nodeId, (unsigned long)nodeBytes,
                    (unsigned long)sceneBytes, (unsigned long)CjguiComposableTextTextureByteCapacity,
                    (double)NSWidth(textureRect), (double)NSHeight(textureRect),
                    (unsigned long)(text ? text.length : 0), (unsigned)node.node.nodeKind);
            CJGUI_RECORD_TEXT_PREP_FAILURE(nodeBytes == 0
                    ? "text_prepare.budget_scene_node_plan_zero" : "text_prepare.budget_scene_plus_node_plan",
                node.node.nodeId, CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                nodeBytes == 0 ? nodeBytes : sceneBytes,
                nodeBytes == 0 ? 1 : nodeBytes <= CjguiComposableTextTextureByteCapacity
                    ? CjguiComposableTextTextureByteCapacity - nodeBytes : 0);
            return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
        }
        sceneBytes += nodeBytes;
        if (!needsPreparation) {
            NSRect tileUnion = plannedTiles.count == 1 ? plannedTiles.firstObject.rectValue :
                CjguiComposableTextTileUnion(plannedTiles);
            BOOL moved = !NSEqualRects(node.textTextureRect, tileUnion) ||
                !NSEqualPoints(node.textTileLayoutOrigin, NSMakePoint(node.node.x, node.node.y));
            if (node == live && moved) {
                node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index, ctx.stagedComposableSceneVersion);
                if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
                ctx.stagedComposableNodes[index] = node;
                currentSource = CjguiRetainedLayoutRasterSource(node, scale, text, textureRect, plannedTiles);
                pixelsMatch = CjguiTextRasterPixelsEqual(node.textTextureSourceCredential, currentSource);
                needsPreparation = !pixelsMatch;
            }
            if (!needsPreparation) {
                if (node != live) CjguiAdoptRetainedTextRasterSource(node, currentSource, plannedTiles);
                continue;
            }
        }
        if (node == live) {
            node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index, ctx.stagedComposableSceneVersion);
            if (!node) {
                CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_candidate_resources",
                    live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            ctx.stagedComposableNodes[index] = node;
        }
        uint64_t freshBytes = pixelsMatch
            ? CjguiComposableFreshTextTileBytes(node, key, plannedTiles, scale) : nodeBytes;
        if (freshBytes > CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes - candidateFreshBytes) {
            CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.budget_fresh_candidate_bytes", node.node.nodeId,
                CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED,
                freshBytes, CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes - candidateFreshBytes);
            return CjguiTextPreparationBudgetRefusal(__func__, __LINE__);
        }
        candidateFreshBytes += freshBytes;
#ifdef CJGUI_INTERNAL_TESTING
        if (ctx.forcedComposableTextPreparationFailures > 0) {
            ctx.forcedComposableTextPreparationFailures -= 1;
            CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.forced_test_failure", node.node.nodeId,
                CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 1, 0);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
#endif
        if (!CjguiComposableTextTexture(metalView, node, scale, scale, text
#ifdef CJGUI_INTERNAL_TESTING
                                        , CjguiInternalTextWorkReasonStaticCandidate
#endif
                                        )) {
            CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.texture_returned_nil", node.node.nodeId,
                CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        ctx.composableTextCandidatePeakBytes = MAX(ctx.composableTextCandidatePeakBytes,
            retainedAcceptedBytes + candidateFreshBytes);
        if (ctx.composableTextLayoutPreparationCount < UINT64_MAX) {
            ctx.composableTextLayoutPreparationCount += 1;
        }
    }
    if (tracePreparedRaster) {
        tracePreparedRasterRows++;
        fprintf(stderr,"CJGUI_PRIVATE_RASTER_COMMIT session=%llu generation=%llu scene=%llu "
            "reused=%lu checked=%lu mismatch=%lu started=%llu ended=%llu\n",
            (unsigned long long)ctx.rendererSessionToken, (unsigned long long)ctx.sessionGeneration,
            (unsigned long long)ctx.stagedComposableSceneVersion, (unsigned long)preparedRasterReused,
            (unsigned long)preparedRasterFullCheck, (unsigned long)preparedRasterMismatch,
            (unsigned long long)preparedRasterStart,
            (unsigned long long)cjgui_internal_renderer_owner_clock_ns());
    }
    // A selection-only candidate reuses body tiles and the accepted TextKit
    // layout. Derive paint rectangles only after every node has passed resource
    // admission, then publish all of them with this one scene transaction.
    for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; index++) {
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
        if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) continue;
        NSData *decoded = CjguiComposableDecodeStyleRuns(
            ctx.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"");
        NSArray<NSDictionary *> *decorations = CjguiComposableDeclaredSelectionDecorations(node, decoded);
        if (!decorations) {
            char candidateFailureBranch[96];
            snprintf(candidateFailureBranch, sizeof(candidateFailureBranch),
                "declared_selection_decorations/node=%llu", (unsigned long long)node.node.nodeId);
            (void)CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED,
                candidateFailureBranch,
                decoded.length / sizeof(CjguiInternalTextStyleRun),
                node.preparedTextLayout.layoutManager.numberOfGlyphs);
            return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
        }
        if ([(node.textDeclaredSelectionDecorations ?: @[]) isEqualToArray:decorations]) continue;
        CJGuiInternalComposableSceneNode *live = index < ctx.composableNodes.count ? ctx.composableNodes[index] : nil;
        if (node == live) {
            node = CjguiCloneComposableSceneNode(ctx, live, (uint32_t)index,
                                                  ctx.stagedComposableSceneVersion);
            if (!node) {
                CJGUI_RECORD_TEXT_PREP_FAILURE("text_prepare.clone_selection_decorations",
                    live ? live.node.nodeId : 0, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, 0, 1);
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            ctx.stagedComposableNodes[index] = node;
        }
        node.textDeclaredSelectionDecorations = decorations;
    }
#undef CJGUI_RECORD_TEXT_PREP_FAILURE
    CjguiCandidateCaretProjection *caret = ctx.stagedCaretProjection;
    for (NSUInteger index = 0; index < ctx.stagedComposableNodes.count; ++index) {
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[index];
        BOOL target = caret.present && caret.nodeId == (int64_t)node.node.nodeId &&
            CjguiComposableNodeHasGpuText(node.node.nodeKind);
        if (!target && !node.textCaretIsDeclared) continue;
        if ([ctx.composableNodes containsObject:node]) {
            node = CjguiCloneComposableSceneNode(ctx, node, (uint32_t)index, ctx.stagedComposableSceneVersion);
            if (!node) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            ctx.stagedComposableNodes[index] = node;
        }
        if (node.textCaretIsDeclared) { node.textCaretRect = NSZeroRect; node.textCaretIsDeclared = NO; }
        if (!target) continue;
        NSRect local = caret.rect;
        if (caret.usesByteOffset) {
            CjguiInternalRendererStatus status = CjguiCandidateCaretRect(node, caret.localByte, caret.affinity, &local);
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                char candidateFailureBranch[96];
                snprintf(candidateFailureBranch, sizeof(candidateFailureBranch),
                    "text_prepare.candidate_caret/node=%llu", (unsigned long long)node.node.nodeId);
                (void)CjguiCandidateFailure(ctx, status, candidateFailureBranch,
                    caret.localByte, [node.preparedTextLayout.storage.string lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
                return status;
            }
        }
        NSRect nodeRect = CjguiComposableVisualNodeRect(node);
        caret.rect = local;
        // Preserve position geometry even when the focus line is outside the
        // viewport. The normal GPU decoration path applies the node's clip;
        // clipping must not turn a proved layout position into unknown input.
        node.textCaretRect = NSOffsetRect(local, NSMinX(nodeRect), NSMinY(nodeRect));
        node.textCaretIsDeclared = !NSIsEmptyRect(node.textCaretRect);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Active TextKit updates bypass a Cangjie scene transaction, but they still
// replace a scene-owned derived texture. Apply the same accepted-scene budget
// before swapping it so a focused field cannot evade the admission limit.
static BOOL CjguiComposableTextTextureFitsSceneBudget(CJGuiInternalSession *ctx,
                                                       NSArray<CJGuiInternalComposableSceneNode *> *nodes,
                                                       CJGuiInternalComposableSceneNode *replacing,
                                                       uint64_t candidateBytes,
                                                       uint64_t reusableBytes) {
    if (candidateBytes == 0 || candidateBytes > CjguiComposableTextTextureByteCapacity) return NO;
    if (reusableBytes > candidateBytes) return NO;
    uint64_t retained = CjguiComposableRetainedTextTextureBytes(ctx), finalTotal = candidateBytes;
    if (retained > CjguiComposableTextTextureByteCapacity) return NO;
    for (CJGuiInternalComposableSceneNode *node in nodes) {
        if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) continue;
        uint64_t bytes = node.textTextureByteCount;
        if (node == replacing) continue;
        if (bytes > CjguiComposableTextTextureByteCapacity - finalTotal) return NO;
        finalTotal += bytes;
    }
    return finalTotal <= CjguiComposableTextTextureByteCapacity &&
        candidateBytes - reusableBytes <= CjguiComposableTextTextureByteCapacity - retained;
}

static const uint32_t CjguiEffectGroupCapacity = 16;
enum { CjguiEffectGroupDepthCapacity = 4 };
static const uint32_t CjguiEffectTargetDimensionCapacity = 4096;
static const uint64_t CjguiEffectTargetPixelCapacity = 4u * 1024u * 1024u;

static NSRect CjguiComposableRect(CJGuiInternalComposableSceneNode *node, NSView *view) {
    (void)view;
    // The composable overlay is flipped, as is the Cangjie layout space: both
    // start at the window's top-left.  Do not invert here; doing so made text,
    // hit testing and AX frames disagree with the Metal scene.
    return CjguiComposableVisualNodeRect(node);
}

static NSRect CjguiComposableClipConstraintRect(CJGuiInternalComposableSceneNode *node, uint32_t index) {
    CGFloat x = 0, y = 0, width = 0, height = 0, radius = 0;
    CjguiComposableVisualClipConstraintAt(node, index, &x, &y, &width, &height, &radius);
    return NSMakeRect(x, y, MAX(0.0, width), MAX(0.0, height));
}

// The layout projection also supplies this rectangle intersection for cheap
// culling and AX bounds.  It is never used as the final rounded clip: every
// draw and hit test below evaluates the complete ancestor chain.
static NSRect CjguiComposableClipBounds(CJGuiInternalComposableSceneNode *node) {
    return CjguiComposableVisualClipBounds(node);
}

static BOOL CjguiPointInComposableNodeClip(NSPoint point, CJGuiInternalComposableSceneNode *node, NSView *view) {
    (void)view;
    return node && CjguiComposablePointInClipChain(point.x, point.y, node);
}

#include "cjgui_macos_effects.inc"

static void CjguiClipComposableNode(CJGuiInternalComposableSceneNode *node, NSView *view) {
    if (!node) return;
    (void)view;
    uint32_t count = CjguiComposableClipConstraintCount(node.node);
    for (uint32_t i = 0; i < count; i++) {
        NSRect rect = CjguiComposableClipConstraintRect(node, i);
        CGFloat x = 0, y = 0, width = 0, height = 0, radius = 0;
        CjguiComposableVisualClipConstraintAt(node, i, &x, &y, &width, &height, &radius);
        radius = MIN(MAX(0.0, radius), MIN(NSWidth(rect), NSHeight(rect)) / 2.0);
        if (radius <= 0.0) {
            NSRectClip(rect);
        } else {
            [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] addClip];
        }
    }
}

// ABI 5 adds letterSpacing / lineHeightPoints / maxLines / ellipsisEnabled /
// cornerRadii* to the node POD. macOS currently CARRIES these fields WITHOUT
// painting them: text keeps natural tracking and line height, overflow uses the
// legacy textMaxLines/textOverflow path, and corners stay uniformly rounded.
// Implement them here and in the draw/layout helpers before claiming support.
// Font family codes: 0 system, 1 monospaced, 2 system italic, 3 monospaced
// italic. Italic rides the family field so no native node field has to change.
static NSFont *CjguiComposableFontForStyle(double requested, uint32_t fontWeight, uint32_t fontFamily) {
    return CjguiComposableFontSnapshotForStyle(requested, fontWeight, fontFamily);
}

#ifdef CJGUI_INTERNAL_TESTING
// Counts real node-font resolution, independent of which raster path called it.
static uint64_t gCjguiComposableFontResolutionTestCount;
#endif
static NSFont *CjguiComposableFont(CJGuiInternalComposableSceneNode *node) {
#ifdef CJGUI_INTERNAL_TESTING
    gCjguiComposableFontResolutionTestCount++;
#endif
    return CjguiComposableFontForStyle(
        node ? node.node.fontSize : 13.0,
        node ? node.node.fontWeight : 0,
        node ? node.node.fontFamily : 0
    );
}

#ifdef CJGUI_INTERNAL_TESTING
static CGRect CjguiMapMultilineDiagnosticRect(CGRect rect, CGAffineTransform transform) {
    CGPoint corners[4] = {
        CGPointApplyAffineTransform(CGPointMake(CGRectGetMinX(rect), CGRectGetMinY(rect)), transform),
        CGPointApplyAffineTransform(CGPointMake(CGRectGetMaxX(rect), CGRectGetMinY(rect)), transform),
        CGPointApplyAffineTransform(CGPointMake(CGRectGetMinX(rect), CGRectGetMaxY(rect)), transform),
        CGPointApplyAffineTransform(CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect)), transform),
    };
    CGFloat minX = corners[0].x, maxX = corners[0].x, minY = corners[0].y, maxY = corners[0].y;
    for (NSUInteger index = 1; index < 4; index++) {
        minX = MIN(minX, corners[index].x); maxX = MAX(maxX, corners[index].x);
        minY = MIN(minY, corners[index].y); maxY = MAX(maxY, corners[index].y);
    }
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}

static void CjguiLogMultilineGlyphDrawingState(uint64_t nodeId, NSLayoutManager *layoutManager,
                                                NSTextContainer *container, NSRange visibleGlyphs,
                                                NSPoint origin, NSString *value) {
    // All diagnostics below include whole-document UTF-16 formatting, font
    // enumeration and CoreText fallback lookup. The opt-in must guard the
    // work itself, not just the final NSLog, or TESTING builds distort raster
    // latency by tens of milliseconds per tile.
    if (!CjguiTestVerboseGlyphDiagnosticsEnabled()) return;
    CGContextRef context = NSGraphicsContext.currentContext.CGContext;
    if (!context || !layoutManager || !container || visibleGlyphs.location == NSNotFound || visibleGlyphs.length == 0) return;
    CGAffineTransform ctm = CGContextGetCTM(context);
    CGAffineTransform textMatrix = CGContextGetTextMatrix(context);
    CGPoint textPosition = CGContextGetTextPosition(context);
    NSRange containerGlyphs = [layoutManager glyphRangeForTextContainer:container];
    NSGlyph glyph = [layoutManager glyphAtIndex:visibleGlyphs.location];
    NSGlyphProperty property = [layoutManager propertyForGlyphAtIndex:visibleGlyphs.location];
    NSRect line = [layoutManager lineFragmentRectForGlyphAtIndex:visibleGlyphs.location effectiveRange:NULL];
    NSRect used = [layoutManager lineFragmentUsedRectForGlyphAtIndex:visibleGlyphs.location effectiveRange:NULL];
    NSPoint glyphLocation = [layoutManager locationForGlyphAtIndex:visibleGlyphs.location];
    NSRect glyphBounds = [layoutManager boundingRectForGlyphRange:NSMakeRange(visibleGlyphs.location, 1)
                                                   inTextContainer:container];
    NSRect glyphUserBounds = NSOffsetRect(glyphBounds, origin.x, origin.y);
    CGRect glyphDeviceBounds = CjguiMapMultilineDiagnosticRect(NSRectToCGRect(glyphUserBounds), ctm);
    CGRect clipUserBounds = CGContextGetClipBoundingBox(context);
    NSMutableString *utf16 = [NSMutableString string];
    for (NSUInteger index = 0; index < value.length; index++) [utf16 appendFormat:@"%04X", [value characterAtIndex:index]];
    NSDictionary *attributes = value.length > 0 ? [layoutManager.textStorage attributesAtIndex:0 effectiveRange:NULL] : @{};
    NSMutableString *fontRuns = [NSMutableString string];
    [layoutManager.textStorage enumerateAttributesInRange:NSMakeRange(0, value.length) options:0
                                               usingBlock:^(NSDictionary<NSAttributedStringKey, id> *runAttributes,
                                                            NSRange range, BOOL *stop) {
        (void)stop;
        NSFont *runFont = runAttributes[NSFontAttributeName];
        [fontRuns appendFormat:@"%lu:%lu=%@;", (unsigned long)range.location, (unsigned long)range.length,
         runFont.fontName ?: @"(none)"];
    }];
    NSMutableString *glyphs = [NSMutableString string];
    NSUInteger glyphEnd = MIN(NSMaxRange(visibleGlyphs), visibleGlyphs.location + 8);
    for (NSUInteger index = visibleGlyphs.location; index < glyphEnd; index++) {
        [glyphs appendFormat:@"%lu:%u/%lu;", (unsigned long)index, [layoutManager glyphAtIndex:index],
         (unsigned long)[layoutManager propertyForGlyphAtIndex:index]];
    }
    NSFont *font = attributes[NSFontAttributeName];
    CGGlyph directGlyph = 0;
    BOOL hasDirectGlyph = NO;
    CTFontRef fallback = NULL;
    if (font && value.length > 0) {
        CTFontRef baseFont = (__bridge CTFontRef)font;
        UniChar firstCharacter = [value characterAtIndex:0];
        hasDirectGlyph = CTFontGetGlyphsForCharacters(baseFont, &firstCharacter, &directGlyph, 1);
        fallback = CTFontCreateForString(baseFont, (__bridge CFStringRef)value, CFRangeMake(0, value.length));
    }
    NSString *fallbackName = fallback ? CFBridgingRelease(CTFontCopyPostScriptName(fallback)) : @"(none)";
    if (fallback) CFRelease(fallback);
    if (CjguiTestVerboseGlyphDiagnosticsEnabled()) NSLog(@"cjgui: multiline glyph-draw node=%llu context=%p flipped=%d ctm=(%.3f,%.3f,%.3f,%.3f,%.3f,%.3f) textMatrix=(%.3f,%.3f,%.3f,%.3f,%.3f,%.3f) textPosition=(%.3f,%.3f) clipUser=%@ origin=%@ value=%@ utf16=%@ font=%@ fontRuns=%@ directGlyph=%u direct=%d cascadeCandidate=%@ containerGlyphs=%lu:%lu visible=%lu:%lu glyphs=%@ glyph0=%u property=%lu line=%@ used=%@ location=%@ glyphBounds=%@ glyphUser=%@ glyphDevice=%@",
          nodeId, context, NSGraphicsContext.currentContext.isFlipped,
          ctm.a, ctm.b, ctm.c, ctm.d, ctm.tx, ctm.ty,
          textMatrix.a, textMatrix.b, textMatrix.c, textMatrix.d, textMatrix.tx, textMatrix.ty,
          textPosition.x, textPosition.y, NSStringFromRect(NSRectFromCGRect(clipUserBounds)), NSStringFromPoint(origin),
          value ?: @"", utf16, font, fontRuns, directGlyph, hasDirectGlyph, fallbackName,
          (unsigned long)containerGlyphs.location, (unsigned long)containerGlyphs.length,
          (unsigned long)visibleGlyphs.location, (unsigned long)visibleGlyphs.length, glyphs,
          glyph, (unsigned long)property, NSStringFromRect(line), NSStringFromRect(used),
          NSStringFromPoint(glyphLocation), NSStringFromRect(glyphBounds), NSStringFromRect(glyphUserBounds),
          NSStringFromRect(NSRectFromCGRect(glyphDeviceBounds)));
}
#endif

@class CJGuiInternalComposableSceneOverlay;

// A self-drawn multiline node needs TextKit for exactly the same glyph and
// line-fragment geometry used by input hit testing.  Keep that layout bounded
// and projection-owned rather than allocating a second TextKit graph on every
// display pass.  The current projection version is part of the cache key, so
// a changed projection cannot reuse an older semantic snapshot.
@interface CJGuiInternalComposableMultilineLayoutCacheEntry : NSObject
@property(nonatomic, strong) NSTextStorage *storage;
@property(nonatomic, strong) NSLayoutManager *layoutManager;
@property(nonatomic, strong) NSTextContainer *container;
@property(nonatomic, strong) NSString *value;
@property(nonatomic, assign) CGFloat contentWidth;
@property(nonatomic, assign) CGFloat maximumScroll;
@end

@implementation CJGuiInternalComposableMultilineLayoutCacheEntry
@end

static BOOL CjguiComposableNodeIsTextInput(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
}

static BOOL CjguiComposableNodeIsPressable(uint32_t kind) {
    return kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC;
}

#ifdef CJGUI_INTERNAL_TESTING
// This test-only accumulator keeps scalar timings on the existing TextKit
// graph. It never becomes a text-system delegate or content owner.
@interface CJGuiInternalComposableActiveLayoutTrace : NSObject
@property(nonatomic, assign) uint64_t characterEnsureCount;
@property(nonatomic, assign) uint64_t characterEnsureMicros;
@property(nonatomic, assign) uint64_t boundingEnsureCount;
@property(nonatomic, assign) uint64_t boundingEnsureMicros;
@property(nonatomic, assign) uint64_t glyphIndexCount;
@property(nonatomic, assign) uint64_t glyphIndexMicros;
@property(nonatomic, assign) uint64_t lineFragmentCount;
@property(nonatomic, assign) uint64_t lineFragmentMicros;
@property(nonatomic, assign) uint64_t glyphLocationCount;
@property(nonatomic, assign) uint64_t glyphLocationMicros;
@property(nonatomic, assign) uint64_t positionProxyMicros;
@property(nonatomic, assign) uint64_t positionNoopWrites;
@property(nonatomic, assign) uint64_t positionChangedWrites;
@property(nonatomic, assign) uint64_t firstUnlaidBefore;
@property(nonatomic, assign) uint64_t firstUnlaidAfter;
@property(nonatomic, assign) uint64_t invalidatedLocation;
@property(nonatomic, assign) uint64_t invalidatedLength;
@property(nonatomic, assign) uint64_t revealMicros;
@property(nonatomic, assign) uint64_t candidateMicros;
@property(nonatomic, assign) uint64_t positionFirstUnlaidBefore;
@property(nonatomic, assign) uint64_t positionFirstUnlaidAfter;
@property(nonatomic, assign) uint64_t positionChangedMask;
- (void)reset;
@end

@implementation CJGuiInternalComposableActiveLayoutTrace
- (instancetype)init {
    self = [super init];
    if (self) [self reset];
    return self;
}
- (void)reset {
    self.characterEnsureCount = 0; self.characterEnsureMicros = 0;
    self.boundingEnsureCount = 0; self.boundingEnsureMicros = 0;
    self.glyphIndexCount = 0; self.glyphIndexMicros = 0;
    self.lineFragmentCount = 0; self.lineFragmentMicros = 0;
    self.glyphLocationCount = 0; self.glyphLocationMicros = 0;
    self.positionProxyMicros = 0; self.positionNoopWrites = 0; self.positionChangedWrites = 0;
    self.firstUnlaidBefore = UINT64_MAX; self.firstUnlaidAfter = UINT64_MAX;
    self.invalidatedLocation = UINT64_MAX; self.invalidatedLength = 0;
    self.revealMicros = 0; self.candidateMicros = 0;
    self.positionFirstUnlaidBefore = UINT64_MAX; self.positionFirstUnlaidAfter = UINT64_MAX;
    self.positionChangedMask = 0;
}
@end

// This trace is intentionally scoped to one test-driven normal insertion.
// It records nested timing separately from the enclosing NSTextView call, so
// consumers do not add the fields together as an E2E duration.
@interface CJGuiInternalComposableInputCallbackTrace : NSObject
@property(nonatomic, assign) uint64_t superInsertMicros;
@property(nonatomic, assign) uint64_t modeChangeCount;
@property(nonatomic, assign) uint64_t modeChangeMicros;
@property(nonatomic, assign) uint64_t textCallbackCount;
@property(nonatomic, assign) uint64_t textCallbackMicros;
@property(nonatomic, assign) uint64_t selectionCallbackCount;
@property(nonatomic, assign) uint64_t pendingEditSelectionCount;
@property(nonatomic, assign) uint64_t selectionCallbackMicros;
@property(nonatomic, assign) uint64_t selectionRevealMicros;
@property(nonatomic, assign) uint64_t selectionQueueMicros;
@property(nonatomic, assign) uint64_t selectionAccessibilityMicros;
@property(nonatomic, assign) uint64_t refreshMicros;
@property(nonatomic, assign) uint64_t preparationMicros;
@property(nonatomic, assign) uint64_t wholeAttributeWriteCount;
@property(nonatomic, assign) uint64_t wholeAttributeCharacters;
@property(nonatomic, assign) uint64_t fallbackApplyCount;
@property(nonatomic, assign) uint64_t fallbackCharacters;
@property(nonatomic, assign) uint64_t fallbackMicros;
@property(nonatomic, assign) uint64_t decorationsMicros;
@property(nonatomic, assign) uint64_t keyConstructionMicros;
- (void)reset;
@end

@implementation CJGuiInternalComposableInputCallbackTrace
- (instancetype)init {
    self = [super init];
    if (self) [self reset];
    return self;
}
- (void)reset {
    self.superInsertMicros = 0; self.modeChangeCount = 0; self.modeChangeMicros = 0;
    self.textCallbackCount = 0; self.textCallbackMicros = 0;
    self.selectionCallbackCount = 0; self.pendingEditSelectionCount = 0;
    self.selectionCallbackMicros = 0; self.selectionRevealMicros = 0;
    self.selectionQueueMicros = 0; self.selectionAccessibilityMicros = 0;
    self.refreshMicros = 0; self.preparationMicros = 0;
    self.wholeAttributeWriteCount = 0; self.wholeAttributeCharacters = 0;
    self.fallbackApplyCount = 0; self.fallbackCharacters = 0; self.fallbackMicros = 0;
    self.decorationsMicros = 0; self.keyConstructionMicros = 0;
}
@end
#endif

// Bounded latest target for the existing viewport request, in precise wheel
// points. One reference step is the existing distance curve at 50ms. This is
// demand, not a queue of missed ticks or permission to skip an accepted frame.
typedef struct {
    uint64_t lastMicros;
    double velocity, desired, sent;
    BOOL initialized;
} CjguiDragEdgeDemand;
static void CjguiAdvanceDragEdgeDemand(CjguiDragEdgeDemand *d,uint64_t now,
    double referenceStep,double acceptedWheelOffset) {
    double velocity=referenceStep*1000000.0/50000.0;
    if (!d->initialized) {
        *d=(CjguiDragEdgeDemand){.lastMicros=now,.velocity=velocity,
            .desired=acceptedWheelOffset+referenceStep,.sent=acceptedWheelOffset,.initialized=YES};
        return;
    }
    uint64_t elapsed=now>=d->lastMicros ? now-d->lastMicros : 0;
    if (now<d->lastMicros || elapsed>250000) {
        // Rebase after suspension. At most one fresh reference step, never a
        // catch-up jump through seconds of old demand.
        d->desired=d->sent;elapsed=50000;
    }
    if (d->velocity*velocity<0) {
        // MOVE is a segment boundary. No unsent old-direction displacement
        // survives reversal; an already issued request keeps its original ACK.
        d->desired=d->sent;elapsed=0;
    }
    d->desired+=d->velocity*(double)elapsed/1000000.0;
    d->velocity=velocity;d->lastMicros=now;
    // One latest absolute target and a fractional remainder; cap unsent demand
    // to 200ms of the current curve while the one real request is in flight.
    double limit=4.0*fabs(referenceStep);
    d->desired=MIN(d->sent+limit,MAX(d->sent-limit,d->desired));
}

// A bounded presentation of source glyphs. The owned text input beneath it
// keeps the actual responder, body, and selection for the whole reading visit.
@interface CjguiDetachedSourceReading : NSScrollView
@property(nonatomic) uint64_t lease;
@property(nonatomic) uint64_t binding;
@property(nonatomic) uint64_t transfer;
@property(nonatomic) uint64_t nodeId;
@property(nonatomic) int64_t resource;
@property(nonatomic) NSPoint pressPoint;
@property(nonatomic) CGFloat pressOffset;
@property(nonatomic) BOOL pressed;
@property(nonatomic) BOOL pressMoved;
@property(nonatomic) uint64_t clickSequence;
- (void)scrollToReadingOffset:(CGFloat)offset;
@end

@implementation CjguiDetachedSourceReading
- (NSView *)hitTest:(NSPoint)point { (void)point; return nil; }
- (BOOL)isAccessibilityElement { return NO; }
- (void)scrollToReadingOffset:(CGFloat)offset {
    CGFloat limit = MAX(0.0, NSHeight(self.documentView.frame) - NSHeight(self.contentView.bounds));
    [self.contentView scrollToPoint:NSMakePoint(0.0, MIN(MAX(0.0, offset), limit))];
    [self reflectScrolledClipView:self.contentView];
}
@end

#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_accessibility_state.m"
#endif

@interface CJGuiInternalComposableSceneOverlay : NSView
    <NSTextViewDelegate, NSDraggingSource, NSDraggingDestination, CjguiMacAccessibilityHost>
// B4(2026-09-26, Sol consult): YES when the ACTIVE composable target is a
// read-only interactive presentation TEXT node (the visual body). The hidden
// input proxy forwards navigation keys to the overlay only in that state, so
// arrow/delete keys move the PRODUCT caret instead of the proxy's invisible
// selection; the source editor's own proxy navigation is unchanged.
- (BOOL)composableActiveNodeIsPresentationText;
// The point of the mouse-down currently being routed, so a queued interaction
// that reports a pointer position can be stamped with it.
@property(nonatomic, assign) NSPoint lastPointerDownPoint;
@property(nonatomic, assign) NSUInteger lastMouseDownClickCount;
@property(nonatomic, weak) CJGuiInternalSession *session;
@property(nonatomic, strong) NSArray<CJGuiInternalComposableSceneNode *> *nodes;
@property(nonatomic, strong) CjguiDetachedSourceReading *detachedSourceReading;
- (CjguiDetachedSourceReading *)currentDetachedSourceReading;
- (void)dismissDetachedSourceReading;
- (void)resumeDetachedSourceReadingForKey:(NSEvent *)event;
- (BOOL)routeDetachedSourcePointerEvent:(NSEvent *)event;
// M8/IME: the caret the PRODUCT drew, declared explicitly (never inferred from a run style).
// The input client answers IME geometry from this rect instead of falling back to the hidden
// proxy, which is the only fallback a self-drawn editor would otherwise have.
@property(nonatomic) int64_t declaredInputCaretNodeId;
@property(nonatomic) NSRect declaredInputCaretRect;
@property(nonatomic) BOOL hasDeclaredInputCaret;
@property(nonatomic, assign) BOOL caretBlinkVisible;
@property(nonatomic, assign) BOOL caretBlinkScheduled;
@property(nonatomic, assign) uint64_t caretBlinkGeneration;
@property(nonatomic, assign) NSRange caretBlinkSelection;
@property(nonatomic, assign) uint64_t caretBlinkDeadlineMicros;
@property(nonatomic, assign) uint64_t caretBlinkBindingEpoch;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) BOOL testCaretBlinkClockActive;
@property(nonatomic, assign) uint64_t testCaretBlinkNowMicros;
#endif
@property(nonatomic, strong) CjguiMacAccessibilityProjection *accessibilityProjection;
@property(nonatomic, readonly) NSArray<CJGuiInternalComposableAccessibilityAction *> *accessibilityActions;
@property(nonatomic, readonly) NSArray<CJGuiInternalComposableAccessibilityAction *> *accessibilityRoots;
// Owns the mouse-moved tracking area. A tracking area delivers `mouseMoved:`
// directly to its owner, independent of hitTest/first-responder state, which
// the window-level `acceptsMouseMovedEvents` opt-in alone did not achieve for
// this self-drawn overlay (hover was only ever observed on the mouseDown path).
@property(nonatomic, strong) NSTrackingArea *hoverTrackingArea;
@property(nonatomic, strong) NSTextView *inputProxy;
@property(nonatomic, strong) NSScrollView *inputScrollProxy;
@property(nonatomic, strong) CJGuiInternalComposableInputHost *inputHost;
- (void)swapPrivateInputGraphWith:(CJGuiInternalComposableSceneOverlay *)other;
- (BOOL)activateInputHost;
@property(nonatomic, assign) NSInteger activeNodeIndex;
@property(nonatomic, assign) uint64_t activeNodeId;
@property(nonatomic, assign) uint64_t activeProjectionVersion;
@property(nonatomic, assign) uint64_t installedRangeSelectionRevision;
@property(nonatomic, assign) BOOL installedRangeSuppressSelectionPending;
@property(nonatomic, assign) int64_t activeNodeResourceId;
@property(nonatomic, assign) uint32_t activeNodeKind;
@property(nonatomic, assign) BOOL applyingProjection;
// True only while a kind-52 TERMINAL phase (commit/cancel) is inside its
// synchronous `super` call. The platform's own text callbacks fire with
// `hasMarkedText` already false at that point, so without this flag the commit
// would ALSO enqueue an ordinary TEXT_CHANGED/RANGE_CHANGED pair and the
// session-owned node would have a second, out-of-session writer.
@property(nonatomic, assign) BOOL compositionTerminalInFlight;
// The ACTIVE node is the node the window declared through
// `set_composable_owned_text_session`, so its composition belongs to the
// window-owned session.
- (BOOL)activeNodeOwnsCompositionSession;
- (BOOL)canRouteOwnedSourceArrowDuringInstall:(NSEvent *)event;
// REANCHOR: one pending request armed by the window for the NEXT accepted scene.
// The accept path consults it only when this exact node's new owner value would
// otherwise cancel a live marked run; on success the composition continues on
// the new base instead of being cancelled. `armedReanchorStart16` is
// UINT32_MAX when the install must infer the replacement range from the
// preserved head/tail of the proxy ("change landed outside the marked run").
@property(nonatomic, assign) uint64_t armedReanchorNodeId;
@property(nonatomic, assign) int64_t armedReanchorResourceId;
@property(nonatomic, assign) uint32_t armedReanchorNodeKind;
@property(nonatomic, assign) uint32_t armedReanchorStart16;
@property(nonatomic, assign) uint32_t armedReanchorLength16;
@property(nonatomic, copy) NSString *armedReanchorBase;
@property(nonatomic, assign) BOOL armedReanchorActive;
#ifdef CJGUI_INTERNAL_TESTING
// Test-only receipt counter. It establishes whether an NSEvent dispatched by
// NSApplication reached this production responder; it is never projected or
// exposed through the framework API.
@property(nonatomic, assign) uint64_t testKeyDownReceiptCount;
// This is set only around the production source-drag handoff so the native
// trace can distinguish an actual AppKit session from a press cancellation.
@property(nonatomic, assign) BOOL testDataTransferDragSessionBegan;
#endif
// The platform text service remains the input/IME adapter. Its visible
// viewport is never the document surface; this offset belongs to the
// self-drawn composable multiline viewport.
@property(nonatomic, assign) CGFloat multilineScrollOffset;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *multilineScrollOffsets;
@property(nonatomic, strong) NSMutableDictionary<NSString *, CJGuiInternalComposableMultilineLayoutCacheEntry *> *multilineLayoutCache;
@property(nonatomic, strong) NSMutableArray<NSString *> *multilineLayoutCacheOrder;
@property(nonatomic, assign) uint32_t multilineLayoutCacheHighWater;
@property(nonatomic, copy) NSString *activeTextLayoutSignature;
// Attribute-affecting fields only (font/color). A width-only change must not
// rewrite attributes over the whole document.
@property(nonatomic, copy) NSString *activeTextAttributeSignature;
// Projection-phase wall times (setNodesFromProjection), cumulative. Callers
// take deltas around a declared sample; they never merge with stage/commit.
@property(nonatomic, assign) uint64_t testProjectionAccessibilityMicros;
@property(nonatomic, assign) uint64_t testProjectionInputMicros;
@property(nonatomic, assign) uint64_t testProjectionRefreshMicros;
// Fallback fonts are a derived presentation property of the one active
// TextKit graph. They are prepared after an edit transaction, never by a
// second text owner or during the synchronous text-change callback.
@property(nonatomic, assign) BOOL activeTextFallbackRunsDirty;
@property(nonatomic, assign) BOOL activeTextFallbackNeedsFullRefresh;
@property(nonatomic, assign) BOOL activeTextFallbackHasDirtyRange;
@property(nonatomic, assign) NSRange activeTextFallbackDirtyRange;
@property(nonatomic, assign) BOOL activeTextFallbackHasPendingEdit;
@property(nonatomic, assign) NSRange activeTextFallbackPendingEditRange;
// Last NSTextView range mutation observed for the active proxy. It is the
// framework's own edit delta: `shouldChangeTextInRange` fills it and
// `textDidChange` forwards it as a range event. It is cleared as soon as it is
// consumed and whenever the projection or focus changes.
@property(nonatomic, copy) NSString *activeTextRangeEditReplacement;
@property(nonatomic, assign) NSRange activeTextRangeEditRange;
@property(nonatomic, assign) BOOL activeTextRangeEditPending;
// The projection the unacknowledged edit was made against. The edit only outranks
// the owner's text while that projection is still current; once a newer projection
// arrives the owner's value already carries (or deliberately drops) the edit.
@property(nonatomic, assign) uint64_t activeTextRangeEditProjectionVersion;
// The same outranking rule, but durable across the delta's single use. The delta
// above is consumed by `textDidChange` whether or not it can be delivered, so it
// cannot also guard the proxy text: a query path (scroll, candidate rect, hit
// test) that runs after the enqueue and before the owner republishes still sees
// the stale committed value and writes it over the edit the human just made.
// Measured: `editWithAppKit(LONG_MULTILINE_TEXT)` left 319 units in the proxy,
// then the multiline-scroll test repositioned the same node at the same
// projection and reverted it to the 37-unit baseline, so the visible glyph range
// came from two lines instead of sixteen and the scroll assertion failed.
@property(nonatomic, assign) BOOL activeLocalEditAwaitingOwner;
@property(nonatomic, assign) uint64_t activeLocalEditProjectionVersion;
// Installation eligibility is stronger than the version-scoped text guard
// above. Only a same-proxy, same-binding accepted body before synchronization
// can prove this particular edit generation settled. A later input gets a
// fresh generation even when its text or selection happens to be unchanged.
@property(nonatomic, assign) uint64_t activeLocalEditGeneration;
@property(nonatomic, assign) uint64_t activeLocalEditSettledGeneration;
@property(nonatomic, weak) NSTextView *activeLocalEditProxy;
@property(nonatomic, assign) uint64_t activeLocalEditBindingEpoch;
@property(nonatomic, assign) uint64_t activeLocalEditNodeId;
@property(nonatomic, assign) int64_t activeLocalEditResourceId;
@property(nonatomic, assign) uint32_t activeLocalEditNodeKind;
@property(nonatomic, copy) NSString *sourceInstallGuardTraceSignature;
// This is the style-owned base, never a font inferred from the currently
// selected fallback run in NSTextStorage.
@property(nonatomic, strong) NSFont *activeTextBaseFont;
// The last base font deliberately assigned through NSTextView.font.  It is
// distinct from `activeTextBaseFont`: preparation may already have adopted a
// new node style before positioning decides whether the global setter is
// required.  Never derive this from NSTextView.font, whose getter can expose
// a character's fallback run.
@property(nonatomic, strong) NSFont *inputProxyAssignedBaseFont;
@property(nonatomic, assign) BOOL activeTextResourcePreparationScheduled;
// A source installation is one synchronous unit. Failure cannot enqueue an
// asynchronous texture retry and then report the installation as accepted.
@property(nonatomic, assign) BOOL sourceSelectionInstallActive;
// A detached preparation reads frozen runs and cannot schedule/publish live UI.
@property(nonatomic, assign) BOOL detachedSourcePreparation;
@property(nonatomic, strong) NSDictionary<NSNumber *, NSString *> *detachedSourceRuns;
// Accepted static source and the still-installed adapter are different sources.
// Only the original recovery ticket may make the new adapter current.
@property(nonatomic, assign) BOOL sourceInputParked;
@property(nonatomic, copy) NSString *activeTextTextureRetryKey;
@property(nonatomic, assign) uint32_t activeTextTextureRetryCount;
@property(nonatomic, assign) BOOL activeTextTexturePreparationFailed;
// Test-only cause supplied by the production event boundary immediately
// before an active refresh. It is consumed only when a key change causes real
// raster/upload; otherwise the bucket stays explicit unknown.
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) uint32_t testActiveTextWorkReason;
#endif
// These values intentionally describe separate facts.  A text mutation can
// need visible glyphs while the total document height is unknown; neither
// fact authorizes a full-container layout on the next selection callback.
@property(nonatomic, assign) BOOL activeTextLayoutNeedsVisibleGlyphs;
@property(nonatomic, assign) BOOL activeTextHasExactContentHeight;
@property(nonatomic, assign) CGFloat activeTextKnownContentHeight;
@property(nonatomic, assign) BOOL activeTextHasScrollAnchor;
@property(nonatomic, assign) NSUInteger activeTextScrollAnchorCharacter;
@property(nonatomic, assign) CGFloat activeTextScrollAnchorViewportOffset;
// Increment only when the visible body may have changed. A local edit beyond
// the last visible paragraph can retain the accepted glyph texture.
@property(nonatomic, assign) uint64_t activeTextBodyGeneration;
// Bumped whenever the framework re-derives the active input's attributed
// storage content: a font/static-colour rewrite, a caller-owned style-run
// update, or a composition (preedit) mutation. It is part of the active
// multiline texture key so a run-only or composition change invalidates the
// cached texture, while a pure dynamic alpha change does not.
@property(nonatomic, assign) uint64_t activeTextAttributedGeneration;
// Last style-runs signature the framework consumed into the active storage.
// Compared before applying runs so a run-only update is re-derived while an
// unchanged body is left alone.
@property(nonatomic, copy) NSString *activeTextRunsSignature;
@property(nonatomic, assign) NSUInteger activeTextVisibleParagraphEnd;
// A native-only viewport change needs a Metal submission of the accepted
// scene; invalidating the CAMetalLayer-backed view does not submit one.
@property(nonatomic, assign) BOOL acceptedScenePresentScheduled;
@property(nonatomic, assign) BOOL acceptedPaintAcquisitionMode;
@property(nonatomic, assign) BOOL acceptedPaintBeforeTick;
@property(nonatomic, assign) BOOL acceptedTextPaintWakeScheduled;
@property(nonatomic, assign) uint64_t paintedInstalledRangeEditGeneration;
@property(nonatomic, strong) CADisplayLink *acceptedPaintDisplayLink API_AVAILABLE(macos(14.0));
@property(nonatomic, assign) BOOL acceptedPaintFallbackScheduled;
// When a local ASCII edit keeps one visible paragraph's vertical geometry,
// only tiles intersecting this paragraph's old/new ink need replacement.
// Any uncertain reflow, style, viewport or failed preparation drops the hint.
@property(nonatomic, assign) BOOL activeTextDirtyVisibleRectValid;
@property(nonatomic, assign) NSRect activeTextDirtyVisibleRect;
@property(nonatomic, assign) uint64_t activeTextRangeLayoutCount;
@property(nonatomic, assign) uint64_t activeTextFullLayoutCount;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, strong) CJGuiInternalComposableActiveLayoutTrace *activeTextLayoutTrace;
@property(nonatomic, strong) CJGuiInternalComposableInputCallbackTrace *testInputCallbackTrace;
@property(nonatomic, assign) BOOL testUsesBoundedInputLayout;
// Test-only one-shot control for the selection A/B probe.  It is armed by the
// selection callback and consumed by the next refresh, so normal production
// selection remains body-cache reuse unless the probe explicitly asks for the
// real full preparation path.
@property(nonatomic, assign) BOOL testForceFullBodyPreparationOnSelection;
@property(nonatomic, assign) BOOL testForceFullProjectionReplacementOnce;
#endif
@property(nonatomic, assign) uint64_t multilineLayoutBuildCount;
@property(nonatomic, assign) uint64_t multilineLayoutFullLayoutCount;
@property(nonatomic, assign) uint64_t draggingNodeId;
@property(nonatomic, strong) CjguiCaretInputSnapshot *installedSourcePointerDown;
@property(nonatomic, assign) int64_t draggingNodeResourceId;
@property(nonatomic, assign) uint64_t draggingProjectionVersion;
// The selection drag outlives the projection it causes: a drag update publishes
// a new scene, so the node identity that must survive is id/resource/kind, not
// the projection version captured at mouseDown.
@property(nonatomic, assign) uint32_t draggingNodeKind;
@property(nonatomic, assign) NSUInteger draggingAnchor;
// Pointer capture is a narrow native routing state only.  It retains stable
// copied scalars, never a Cangjie callback or application value.
@property(nonatomic, assign) BOOL pointerCaptureActive;
@property(nonatomic, weak) NSEvent *pressPreservingTextFocus;
@property(nonatomic, assign) uint64_t pointerCaptureNodeId;
@property(nonatomic, assign) int64_t pointerCaptureResourceId;
@property(nonatomic, assign) uint32_t pointerCaptureNodeKind;
@property(nonatomic, assign) uint64_t pointerCaptureGestureEpoch;
@property(nonatomic, assign) uint64_t pointerCaptureOriginMouseButtons;
@property(nonatomic, assign) CGFloat pointerCaptureX;
@property(nonatomic, assign) CGFloat pointerCaptureY;
// The logical gesture origin survives only a proof-backed continuation. The
// current routing target below may advance to a new accepted fragment.
@property(nonatomic, assign) uint64_t pointerCaptureOriginNodeId;
@property(nonatomic, assign) int64_t pointerCaptureOriginResourceId;
@property(nonatomic, assign) uint32_t pointerCaptureOriginNodeKind;
@property(nonatomic, assign) uint64_t pointerCaptureOriginProjectionVersion;
@property(nonatomic, assign) BOOL pointerCaptureHasContinued;
@property(nonatomic, strong) CjguiNativePointerCaptureContinuation *pointerCaptureContinuation;
// A real phase-1 clamped viewport acknowledgement stops only the residence
// driver. Preserve this accepted viewport tuple while the physical capture
// remains down so an accepted windowed scene can continue the same gesture.
@property(nonatomic, assign) BOOL pointerCaptureBoundaryStopped;
@property(nonatomic, assign) uint64_t pointerCaptureBoundaryGestureEpoch;
@property(nonatomic, assign) uint64_t pointerCaptureBoundaryViewportIdentity;
@property(nonatomic, assign) uint64_t pointerCaptureBoundaryViewportBinding;
@property(nonatomic, assign) uint64_t pointerCaptureBoundaryViewportNode;
@property(nonatomic, assign) int64_t pointerCaptureBoundaryViewportResource;
@property(nonatomic, assign) int64_t pointerCaptureBoundaryRequestGeneration;
@property(nonatomic, assign) int64_t pointerCaptureBoundaryAcceptedOffset;
@property(nonatomic, assign) uint64_t pointerCaptureBoundaryResidenceDeadlineMicros;
// Edge auto-scroll residence. A drag that leaves the visible band must keep scrolling while the
// pointer HOLDS STILL: drag events stop arriving, so an event-driven-only edge scroll stops at the
// boundary and the selection only jumps when the pointer finally moves or is released (measured:
// the user's "out-of-band drag does not keep scrolling, jumps on release"). The overlay therefore
// holds the active gesture itself and advances the SAME scroll channel on a bounded period, with no
// backlog: each tick recomputes the delta from the live accepted geometry, and release/cancel/
// defocus/close stops it.
@property(nonatomic, assign) BOOL dragEdgeScrollActive;
@property(nonatomic, assign) uint32_t dragEdgeScrollSource;
@property(nonatomic, assign) uint64_t dragEdgeScrollNodeId;
@property(nonatomic, assign) int64_t dragEdgeScrollResourceId;
@property(nonatomic, assign) uint32_t dragEdgeScrollNodeKind;
@property(nonatomic, assign) CGFloat dragEdgeScrollPointX;
@property(nonatomic, assign) CGFloat dragEdgeScrollPointY;
@property(nonatomic, assign) BOOL dragEdgeScrollScheduled;
@property(nonatomic, assign) uint64_t dragEdgeScrollDeadlineMicros;
@property(nonatomic, assign) uint64_t dragEdgeScrollGeneration;
// 0 ready, 1 wheel queued, 2 requested viewport waiting acceptance,
// 3 live pointer sent waiting same selection's submitted frame.
@property(nonatomic, assign) uint32_t dragEdgeScrollPhase;
@property(nonatomic, assign) CjguiDragEdgeDemand dragEdgeDemand;
@property(nonatomic, assign) int64_t dragEdgeLastAcceptedOffset;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) uint64_t testDragEdgeScrollNowMicros;
#endif
@property(nonatomic, assign) uint64_t dragEdgeViewportIdentity;
@property(nonatomic, assign) uint64_t dragEdgeViewportBinding;
@property(nonatomic, assign) uint64_t dragEdgeScrollOwnerNode;
@property(nonatomic, assign) int64_t dragEdgeScrollOwnerResource;
@property(nonatomic, assign) int64_t dragEdgeScrollRequestGeneration;
@property(nonatomic, assign) int64_t dragEdgeScrollExpectedOffset;
@property(nonatomic, assign) int64_t dragEdgeScrollRequestAcceptedOffset;
@property(nonatomic, assign) uint64_t dragEdgeScrollRequestSceneVersion;
@property(nonatomic, assign) uint64_t dragEdgeSelectionTransfer;
@property(nonatomic, assign) uint64_t dragEdgeSelectionAfterFrame;

#ifdef CJGUI_INTERNAL_TESTING
// Deterministic clock for the residence period, mirroring the caret blink clock: the test advances
// time explicitly instead of waiting on the main queue.
@property(nonatomic, assign) BOOL testDragEdgeScrollClockActive;
#endif
// Press/hover identities are native routing facts only. They decide which
// copied event identity reaches Cangjie; visual state is recomputed in the
// Cangjie window projection and never owned by this overlay.
@property(nonatomic, assign) uint64_t hoveredNodeId;
@property(nonatomic, assign) int64_t hoveredResourceId;
@property(nonatomic, assign) uint32_t hoveredNodeKind;
@property(nonatomic, assign) uint64_t pressedNodeId;
@property(nonatomic, assign) int64_t pressedResourceId;
@property(nonatomic, assign) uint32_t pressedNodeKind;
@property(nonatomic, assign) uint64_t pressedSequence;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *pressedRoutingNode;
@property(nonatomic, assign) BOOL pressedCancelled;
@property(nonatomic, assign) CGFloat pressedX;
@property(nonatomic, assign) CGFloat pressedY;
// Drag destination preview uses the existing hover interaction route. These
// copied ids are only enough to issue a paired leave when the AppKit session
// exits, cancels or the accepted scene replaces the target.
@property(nonatomic, assign) uint64_t dataTransferHoverNodeId;
@property(nonatomic, assign) int64_t dataTransferHoverResourceId;
@property(nonatomic, assign) uint32_t dataTransferHoverNodeKind;
@property(nonatomic, assign) BOOL dataTransferDragSessionActive;
// AppKit requires the initiating mouse-down event when starting a dragging
// session. The moved event only decides when our 3-point threshold is met.
@property(nonatomic, strong) NSEvent *dataTransferSourceMouseDownEvent;
// Draw progress is recorded by the self-drawn AppKit overlay itself. It does
// not imply Metal completion or that a human has visually perceived a frame.
@property(nonatomic, assign) uint64_t lastDrawnProjectionVersion;
@property(nonatomic, assign) uint64_t installedSourceSelectionGeometryTransferId;
- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session;
- (void)setNodesFromProjection:(NSArray<CJGuiInternalComposableSceneNode *> *)nodes;
- (CJGuiInternalComposableSceneNode *)nextFocusableNodeFrom:(NSInteger)index backwards:(BOOL)backwards;
- (CJGuiInternalComposableSceneNode *)nextFocusableNodeBackwards:(BOOL)backwards;
- (BOOL)routePendingSourceTab:(NSEvent *)event fromResponder:(NSResponder *)responder;
- (void)recordActiveLocalEdit;
- (void)settleActiveLocalEditForAcceptedNode:(CJGuiInternalComposableSceneNode *)node;
- (BOOL)activeLocalEditNeedsOwnerSettlement;
- (void)refreshGpuTextForActiveInput;
- (NSString *)activeMultilineTileKeyForNode:(CJGuiInternalComposableSceneNode *)node scale:(CGFloat)scale;
- (BOOL)provesAcceptedStaticMultilineTilesForActiveNode:(CJGuiInternalComposableSceneNode *)node
                                               textureRect:(NSRect)textureRect
                                                     tiles:(NSArray<NSValue *> *)tiles
                                                     scale:(CGFloat)scale;
- (void)prepareInactiveTextResourceForFocusChange:(CJGuiInternalComposableSceneNode *)node;
- (void)prepareActiveMultilineFallbackRunsForNode:(CJGuiInternalComposableSceneNode *)node;
- (NSString *)activeTextLayoutSignatureForNode:(CJGuiInternalComposableSceneNode *)node contentWidth:(CGFloat)contentWidth;
- (NSString *)activeTextAttributeSignatureForNode:(CJGuiInternalComposableSceneNode *)node;
- (NSString *)activeTextRunsSignatureForNode:(CJGuiInternalComposableSceneNode *)node;
- (void)updateActiveSingleLineTextDecorationsForNode:(CJGuiInternalComposableSceneNode *)node
                                           displayText:(NSString *)displayText
                                             selection:(NSRange)selection
                                           markedRange:(NSRange)markedRange
                                           drawsCaret:(BOOL)drawsCaret;
- (BOOL)refreshInstalledSourceSelectionDecorationsForCurrentNode;
- (BOOL)prepareSourceSelectionGeometryForNode:(CJGuiInternalComposableSceneNode *)node
                                          layout:(CjguiPreparedTextNodeLayout *)layout
                                           proxy:(NSTextView *)proxy
                                    selection:(NSRange)selection
                                selectionRects:(NSArray<NSValue *> **)outRects
                                         caret:(NSRect *)outCaret;
- (void)updateActiveMultilineTextDecorationsForNode:(CJGuiInternalComposableSceneNode *)node;
// The owner's declared caret outranks the proxy-derived one: it is computed from the
// accepted layout the owner actually acknowledged, so it is the position the owner
// believes the caret is at. Applied last, after the decoration pass that would
// otherwise replace it.
- (void)applyDeclaredInputCaretToNode:(CJGuiInternalComposableSceneNode *)node;
- (void)withdrawDeclaredInputCaret;
- (void)resetCaretBlink;
- (void)stopCaretBlink;
- (void)scheduleCaretBlink;
- (void)applyCaretBlinkPaintState;
- (void)advanceCaretBlinkAtMicros:(uint64_t)now;
- (CJGuiInternalComposableSceneNode *)caretBlinkTarget;
- (uint64_t)caretBlinkNowMicros;
- (void)applySystemFallbackRunsToActiveInput;
- (void)markActiveTextFallbackRunsDirtyForRange:(NSRange)range;
- (void)markActiveTextFallbackRunsDirtyForWholeValue;
- (void)remapActiveTextFallbackDirtyRangeForEditRange:(NSRange)range replacementLength:(NSUInteger)replacementLength;
- (NSRange)fallbackAffectedRangeAfterEditAt:(NSUInteger)location replacementLength:(NSUInteger)replacementLength value:(NSString *)value;
- (void)scheduleActiveTextResourcePreparation;
- (void)scheduleAcceptedScenePresent;
- (void)armAcceptedScenePresent;
- (void)presentAcceptedSceneIfNeeded;
- (void)stopAcceptedScenePresent;
- (BOOL)focusCommittedNodeId:(uint64_t)nodeId;
- (instancetype)initForSelectionBPreparationWithFrame:(NSRect)frame
    session:(CJGuiInternalSession *)session sourceLayout:(CjguiPreparedTextNodeLayout *)source
    targetNode:(CJGuiInternalComposableSceneNode *)node typingAttributes:(NSDictionary *)typingAttributes;
- (BOOL)installInputProxyForNode:(CJGuiInternalComposableSceneNode *)node sameNode:(BOOL)sameNode selection:(NSRange)selection;
- (BOOL)installInputProxyForNode:(CJGuiInternalComposableSceneNode *)node sameNode:(BOOL)sameNode
    selection:(NSRange)selection preservingCurrentFirstResponder:(BOOL)preserve;
- (void)recordInstalledRangeReceiptForNode:(CJGuiInternalComposableSceneNode *)node;
- (void)focusNode:(CJGuiInternalComposableSceneNode *)node enqueue:(BOOL)enqueue;
- (BOOL)focusNode:(CJGuiInternalComposableSceneNode *)node enqueue:(BOOL)enqueue selection:(NSRange)selection;
- (BOOL)focusNode:(CJGuiInternalComposableSceneNode *)node enqueue:(BOOL)enqueue
    selection:(NSRange)selection revealSelection:(BOOL)revealSelection;
- (CJGuiInternalComposableSceneNode *)activeFocusableNode;
- (BOOL)readOwnedMultilineViewportForNode:(CJGuiInternalComposableSceneNode *)node
    offset:(double *)offset extent:(double *)extent content:(double *)content;
- (void)mouseDownForNode:(CJGuiInternalComposableSceneNode *)node;
- (void)mouseDownAtPoint:(NSPoint)point;
- (BOOL)beginPointerCaptureForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point;
- (BOOL)updatePointerCaptureAtPoint:(NSPoint)point;
- (void)endPointerCaptureAtPoint:(NSPoint)point cancelled:(BOOL)cancelled;
- (void)cancelPointerCapture;
- (void)tracePointerCaptureCancellation:(NSString *)origin;
- (void)cancelPointerCaptureForPlatformLoss;
- (CJGuiInternalComposableSceneNode *)capturedPointerNode;
- (CjguiInternalRendererStatus)offerPointerCaptureContinuation:(const CjguiInternalPointerCaptureContinuationOffer *)offer;
- (CjguiInternalRendererStatus)completePointerCaptureContinuation:(uint64_t)gesture
    scene:(uint64_t)scene transfer:(uint64_t)transfer ownerVersion:(int64_t)ownerVersion
    ownerRevision:(int64_t)ownerRevision;
- (CjguiInternalRendererStatus)discardPointerCaptureContinuation:(uint64_t)gesture scene:(uint64_t)scene;
- (CJGuiInternalComposableSceneNode *)hoveredPressableNode;
- (CJGuiInternalComposableSceneNode *)pressedPressableNode;
- (void)clearPressRouting;
- (void)applyPointerCaptureEdgeScrollForNode:(CJGuiInternalComposableSceneNode *)node
                                     atPoint:(NSPoint)point;
- (BOOL)pointerCaptureEdgeScrollTargetForNode:(CJGuiInternalComposableSceneNode *)node
                                      atPoint:(NSPoint)point
                               outScrollIndex:(NSUInteger *)outScrollIndex
                                     outDelta:(CGFloat *)outDelta;
- (void)armDragEdgeScrollForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point
                          source:(uint32_t)source;
- (void)armDragEdgeScrollForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point
                          source:(uint32_t)source residenceDeadline:(uint64_t)deadline;
- (void)scheduleDragEdgeScroll;
- (void)advanceDragEdgeScrollAtMicros:(uint64_t)now;
- (void)stopDragEdgeScroll;
- (BOOL)continueActiveTextDragForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point;
- (void)updateHoverAtPoint:(NSPoint)point;
- (void)clearHoverAtPoint:(NSPoint)point;
- (void)beginPressForNode:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point;
- (void)cancelPressAtPoint:(NSPoint)point;
- (void)completePressAtPoint:(NSPoint)point;
- (void)cancelPressForPlatformLoss;
- (BOOL)beginDataTransferDragForNode:(CJGuiInternalComposableSceneNode *)node event:(NSEvent *)event;
- (CJGuiInternalComposableDataTransferItem *)dataTransferItemForNode:(CJGuiInternalComposableSceneNode *)node
                                                                 role:(uint32_t)role;
- (CJGuiInternalComposableSceneNode *)dataTransferTargetAtPoint:(NSPoint)point
                                                       pasteboard:(NSPasteboard *)pasteboard;
- (void)setDataTransferHoverTarget:(CJGuiInternalComposableSceneNode *)node atPoint:(NSPoint)point;
- (BOOL)tryPasteLocalImages;
- (void)clearDataTransferHoverAtPoint:(NSPoint)point;
- (CJGuiInternalComposableSceneNode *)nodeAtPoint:(NSPoint)point;
- (CJGuiInternalComposableSceneNode *)primaryDownNodeAtPoint:(NSPoint)point;
- (CJGuiInternalComposableSceneNode *)primaryDownNodeAtPoint:(NSPoint)point
    presentation:(CjguiMacPointerPresentationEvent *)origin;
- (void)setText:(NSString *)text forNode:(CJGuiInternalComposableSceneNode *)node;
- (void)positionInputProxyForNode:(CJGuiInternalComposableSceneNode *)node;
- (void)ensureActiveLayoutForCharacterRange:(NSRange)range layoutManager:(NSLayoutManager *)layoutManager;
- (void)ensureActiveLayoutForBoundingRect:(NSRect)rect container:(NSTextContainer *)container layoutManager:(NSLayoutManager *)layoutManager;
- (void)ensureActiveFullLayoutForContainer:(NSTextContainer *)container layoutManager:(NSLayoutManager *)layoutManager;
- (NSUInteger)activeGlyphIndexForCharacter:(NSUInteger)character layoutManager:(NSLayoutManager *)layoutManager;
- (NSRect)activeLineFragmentForGlyph:(NSUInteger)glyph layoutManager:(NSLayoutManager *)layoutManager;
- (NSPoint)activeGlyphLocation:(NSUInteger)glyph layoutManager:(NSLayoutManager *)layoutManager;
- (void)revealActiveMultilineCharacterAtLocation:(NSUInteger)location forNode:(CJGuiInternalComposableSceneNode *)node;
- (NSRect)candidateRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actualRange;
// Same computation, but reports whether the DRAWN layout could answer at all. The
// difference matters: a zero-width insertion rect is a legitimate answer for a zero-length
// request, while "no active drawn text node" means the question cannot be answered from the
// drawn layout. Conflating them made `firstRectForCharacterRange:` fall back to the hidden
// input proxy for legal zero-width answers.
//
// Contract: the returned rect is in the OVERLAY'S scene space, never window or screen space.
// `firstRectForCharacterRange:` owns the single scene -> window -> screen conversion AppKit
// requires; returning screen coordinates from here made it convert twice (measured: a caret
// at screen y=770 was reported to the input method at y=18, so the candidate rect no longer
// intersected its own node and the query was rejected as an internal error).
- (NSRect)candidateRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actualRange answered:(BOOL *)answered;
- (BOOL)handleWindowCommandKeyDown:(NSEvent *)event;
- (void)cancelActiveComposition;
- (void)reconcileAccessibilityActions;
- (BOOL)accessibilityScrollNode:(id<CjguiMacAccessibilityNode>)node direction:(NSInteger)direction page:(BOOL)page;
- (CJGuiInternalComposableAccessibilityAction *)accessibilityActionForNode:(CJGuiInternalComposableSceneNode *)node;
- (void)postAccessibilityValueChangedForNode:(CJGuiInternalComposableSceneNode *)node;
- (void)postAccessibilitySelectionChangedForNode:(CJGuiInternalComposableSceneNode *)node;
- (void)postAccessibilityFocusChangedForNode:(CJGuiInternalComposableSceneNode *)node;

@end

#include "cjgui_macos_frame_cadence_trace.inc"

#include "cjgui_macos_drawable_acquisition.inc"

// CADisplayLink retains its target. The target must not retain the view whose
// dirty state owns the link; detach/close and dealloc can retire it normally.
API_AVAILABLE(macos(14.0))
@interface CjguiAcceptedPaintDisplayTarget : NSObject
@property(nonatomic, weak) CJGuiInternalComposableSceneOverlay *overlay;
- (void)displayTick:(CADisplayLink *)link;
@end
@implementation CjguiAcceptedPaintDisplayTarget
- (void)displayTick:(CADisplayLink *)link {
    CJGuiInternalComposableSceneOverlay *overlay = self.overlay;
    if (!overlay) { [link invalidate]; return; }
    if (overlay.acceptedPaintDisplayLink != link) return;
    overlay.acceptedPaintBeforeTick = NO;
    CjguiFrameCadenceEvent(overlay.session,"display_tick",overlay.session.view.frameIndex,0);
    [overlay presentAcceptedSceneIfNeeded];
}
@end

static BOOL CjguiInputProxyIsFirstResponder(CJGuiInternalComposableSceneOverlay *overlay) {
    NSWindow *window = overlay.window;
    return window && overlay.inputHost && window.firstResponder == overlay.inputHost &&
        overlay.inputHost.composableOverlay == overlay && overlay.inputProxy != nil;
}

// Narrow opt-in observation for the responder-chain Select All investigation.
// This reports routing scalars only; it never includes text or changes the
// action's admission, scope, queue, or selection behavior.
static BOOL CjguiSelectAllTraceEnabled(void) {
    const char *enabled = getenv("CJGUI_TRACE_IME_PUMP");
    return enabled && strcmp(enabled, "1") == 0;
}
static void CjguiTraceSelectAllDecision(const char *stage,
    CJGuiInternalComposableSceneOverlay *overlay, const char *reason,
    CJGuiInternalComposableSceneNode *scopeNode, BOOL hasEnqueueResult,
    BOOL enqueueResult, NSUInteger queueBefore) {
    if (!CjguiSelectAllTraceEnabled()) return;
    CJGuiInternalSession *session = overlay.session;
    NSWindow *window = overlay.window;
    NSResponder *first = window.firstResponder;
    NSString *firstClass = first ? NSStringFromClass([first class]) : @"none";
    BOOL activeValid = NO;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.index == overlay.activeNodeIndex && node.node.nodeId == overlay.activeNodeId &&
            node.node.resourceId == overlay.activeNodeResourceId &&
            node.node.nodeKind == overlay.activeNodeKind &&
            node.node.projectionVersion == overlay.activeProjectionVersion) {
            activeValid = YES;
            break;
        }
    }
    fprintf(stderr,
        "CJGUI_SELECT_ALL_TRACE stage=%s reason=%s session=%llu scene=%llu responder=%s "
        "host_first=%d proxy_first=%d active_valid=%d active_kind=%u active_id=%llu active_index=%ld "
        "active_resource=%lld active_projection=%llu scope_kind=%u scope_id=%llu scope_index=%ld "
        "enqueue_known=%d enqueue=%d queue_before=%lu queue_after=%lu\n",
        stage ?: "unknown", reason ?: "unknown",
        (unsigned long long)(session ? session.rendererSessionToken : 0),
        (unsigned long long)(session ? session.composableSceneVersion : 0),
        firstClass.UTF8String ?: "none",
        window && first == (NSResponder *)overlay.inputHost,
        CjguiInputProxyIsFirstResponder(overlay), activeValid, overlay.activeNodeKind,
        (unsigned long long)overlay.activeNodeId, (long)overlay.activeNodeIndex,
        (long long)overlay.activeNodeResourceId, (unsigned long long)overlay.activeProjectionVersion,
        scopeNode ? scopeNode.node.nodeKind : 0,
        (unsigned long long)(scopeNode ? scopeNode.node.nodeId : 0),
        (long)(scopeNode ? scopeNode.index : NSNotFound), hasEnqueueResult,
        enqueueResult, (unsigned long)queueBefore,
        (unsigned long)(session.pendingInteractions.count));
}

// Only the genuine proxy/selector callback may replace its FIFO placeholder.
// Independent reentrant Window events suspend these private credentials.
static void CjguiWithInputProduction(CJGuiInternalSession *ctx,void (^callback)(void)) {
    id previous=ctx.callbackProductionInvocation;
    ctx.callbackProductionInvocation=ctx.materializationInvocation;
    @try { callback(); } @finally {ctx.callbackProductionInvocation=previous;}
}
static NSUInteger CjguiMoveInputProductionToHead(CJGuiInternalSession *ctx,id invocation,
    CjguiOriginalCommandKey *producer) {
    NSArray<CJGuiInternalQueuedInteraction *> *produced =
        [ctx.pendingInteractions promoteProducedForInvocation:invocation];
    CjguiEnrolOriginalKeysAfterProducts(ctx,produced,producer);
    return produced.count;
}

static BOOL CjguiAcceptedTextWriteIsReadOnly(CJGuiInternalSession *ctx);

static void CjguiDetachDeferredTextDraft(CJGuiInternalSession *ctx) {
    if ([ctx.inputTransactions detachOpeningDraft]) {
        CjguiOwnerPumpTicketNoteWork(ctx);
    }
}

static BOOL CjguiDeferredDraftSourceMatches(CJGuiInternalSession *ctx, CjguiDeferredTextDraft *draft,
    CjguiCaretInputSnapshot *source) {
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    return source && draft.host && overlay.inputHost == draft.host && overlay.window == ctx.window &&
        [ctx.window isKeyWindow] && CjguiInstalledRangeBasisMatchesActual(ctx, overlay) &&
        basis.candidate.nonce == source.candidate.nonce && basis.candidate.bindingEpoch == source.candidate.bindingEpoch &&
        basis.candidate.ownerVersion == source.candidate.ownerVersion &&
        basis.candidate.contextEpoch == source.candidate.contextEpoch &&
        basis.candidate.windowInstanceToken == source.candidate.windowInstanceToken &&
        ctx.sessionGeneration == source.candidate.rendererSessionGeneration &&
        overlay.activeNodeKind == source.nodeKind && overlay.inputProxy == source.proxy &&
        ctx.installedRangeProxyGeneration == source.proxyGeneration &&
        overlay.installedRangeSelectionRevision == source.selectionRevision &&
        ctx.installedRangeObservedAckSequence == source.acceptedSequence &&
        ctx.installedRangeObservedAckVersion == source.acceptedVersion &&
        NSEqualRanges(overlay.inputProxy.selectedRange, source.selection);
}

// From native commit up to owner completion, the same draft still owns the
// input host. Only its specific handoff can supply a different receiver.
static CjguiCaretInputSnapshot *CjguiDeferredDraftInstalledSuccessor(CJGuiInternalSession *ctx,
    CjguiDeferredTextDraft *draft, CjguiOwnerSelectionHandoff *h) {
    CjguiCaretInputSnapshot *a = draft.origin;
    CjguiCaretInputSnapshot *b = h.installedB;
    if (!draft || draft.detached || !draft.handoffIdentity || h.identity != draft.handoffIdentity ||
        !h.valid || !h.sealed || h.completed || !h.branch.valid || h.branch != ctx.caretInputBranch ||
        h.initialA != a || !h.installedBCommitted || h.installedBRootIdentity != h.identity ||
        h.installedBSourceNonce != a.candidate.nonce || h.installedBSourceAckSequence != a.acceptedSequence ||
        h.installedBSourceAckVersion != a.acceptedVersion || h.beforeVersion != a.acceptedVersion ||
        h.afterVersion != b.acceptedVersion || h.installedBRequestedChoiceRevision != draft.ownerSelectionRevision ||
        h.choiceRevision != draft.ownerSelectionRevision || h.anchorByte != draft.anchorByte ||
        h.focusByte != draft.focusByte || !CjguiDeferredDraftSourceMatches(ctx, draft, b)) return nil;
    return b;
}

static CjguiDeferredTextDraft *CjguiCurrentDeferredTextDraft(CJGuiInternalComposableSceneOverlay *overlay) {
    CJGuiInternalSession *ctx = overlay.session;
    CjguiDeferredTextDraft *draft = ctx.deferredTextDraft;
    if (!draft || draft.detached) return nil;
    if (CjguiDeferredDraftSourceMatches(ctx, draft, draft.successor ?: draft.origin) ||
        CjguiDeferredDraftInstalledSuccessor(ctx, draft, ctx.ownerSelectionHandoff)) return draft;
    CjguiDetachDeferredTextDraft(ctx);
    return nil;
}

CjguiInternalRendererStatus cjgui_internal_renderer_associate_opening_text_draft(
    uint64_t session, uint64_t draftId, uint64_t handoffId, int64_t anchor, int64_t focus) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiDeferredTextDraft *draft = ctx.deferredTextDraft;
        CjguiOwnerSelectionHandoff *h = ctx.ownerSelectionHandoff;
        CjguiCaretInputSnapshot *a = h.initialA;
        if (!draftId || draft.identity != draftId || draft.detached || draft.handoffIdentity ||
            !handoffId || h.identity != handoffId || !h.valid || h.sealed || h.completed ||
            h.purpose != CJGUI_OWNER_HANDOFF_BODY_MUTATION || h.rangeNonce || h.caretInputSequence ||
            !h.branch.valid || h.branch != ctx.caretInputBranch ||
            h.sourceReceiptOwnerRevision != draft.ownerSelectionRevision || h.sourceReceiptOwnerVersion != a.acceptedVersion ||
            !CjguiDeferredDraftSourceMatches(ctx, draft, a) ||
            !CjguiOriginalCommandSnapshotsEqual(a, draft.origin) ||
            a.acceptedSequence != draft.origin.acceptedSequence ||
            !CjguiCaretSnapshotMatchesActual(ctx, a)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        [draft bindAuthorizedHandoff:handoffId origin:a anchor:anchor focus:focus];
        if (getenv("CJGUI_KEY_ENTRY_TRACE")) {
            fprintf(stderr, "CJGUI_OPENING_DRAFT_HANDOFF phase=associated draft=%llu id=%llu transfer=%llu mono_ns=%llu\n",
                (unsigned long long)draftId, (unsigned long long)handoffId, (unsigned long long)a.candidate.nonce,
                (unsigned long long)CjguiOwnerTraceNanoseconds());
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_deferred_text_draft(
    uint64_t session, uint64_t bindingEpoch, uint32_t operation, uint64_t draftId,
    uint64_t successorTransfer, uint64_t *metadata, uint8_t *text, uint32_t capacity) {
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        CjguiDeferredTextDraft *draft = ctx.deferredTextDraft;
        if (operation == 0) {
            if (!overlay || !metadata || draft || !CjguiInputProxyIsFirstResponder(overlay) ||
                !CjguiAcceptedTextWriteIsReadOnly(ctx) || ctx.ownedTextSessionBindingEpoch != bindingEpoch ||
                !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) || !ctx.inputTransactions.canOpenDraft)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            CjguiCaretInputSnapshot *origin = CjguiCaptureCaretInputSnapshot(ctx);
            if (!CjguiCaretSnapshotMatchesActual(ctx, origin) || !ctx.installedRangeBasis.selectionTransferId ||
                origin.candidate.nonce != ctx.selectionReceiptTransferId || ctx.selectionReceiptOwnerRevision < 0)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            draft = [ctx.inputTransactions openAuthorizedDraftForHost:overlay.inputHost
                origin:origin ownerSelectionRevision:ctx.selectionReceiptOwnerRevision];
            metadata[0] = draft.identity;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (!draft || (draftId && draft.identity != draftId)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (operation == 4 && draft.detached) {
            [ctx.inputTransactions releaseOpeningDraft:draft];
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (operation == 3) CjguiDetachDeferredTextDraft(ctx);
        CjguiDeferredTextDraft *current = CjguiCurrentDeferredTextDraft(overlay);
        if (operation == 1 || operation == 3) {
            return CjguiCopyDeferredDraftState(draft, metadata, text, capacity);
        }
        if (operation != 2 || !current || bindingEpoch != ctx.ownedTextSessionBindingEpoch)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (draft.editor.hasMarkedText || !overlay.window.isKeyWindow || !overlay.inputProxy.editable ||
            CjguiAcceptedTextWriteIsReadOnly(ctx) || !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) ||
            ctx.selectionTransferId || ctx.installedRangeReservation || ctx.installedRangeProvisional)
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        if (draft.handoffIdentity && !draft.successor) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        CjguiCaretInputSnapshot *target = successorTransfer ? draft.successor : draft.origin;
        if ((!successorTransfer && draft.successor) ||
            (successorTransfer && target.candidate.nonce != successorTransfer) ||
            !CjguiCaretSnapshotMatchesActual(ctx, target))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSString *inserted = [draft.editor.string copy];
        if (inserted.length) {
            // The real proxy produces its normal installed-range intent before
            // the next AppKit key can run. Retirement of that intent retains
            // the ordinary framework recovery payload under its owner.
            uint64_t tail = ctx.installedRangeLocalTailSequence;
            [overlay.inputProxy insertText:inserted replacementRange:NSMakeRange(NSNotFound, 0)];
            if (ctx.installedRangeLocalTailSequence == tail) return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
        [ctx.inputTransactions releaseOpeningDraft:draft];
        if (getenv("CJGUI_KEY_ENTRY_TRACE"))
            fprintf(stderr, "CJGUI_DEFERRED_TEXT_SUBMITTED id=%llu length16=%lu sequence=%llu successor=%llu\n",
                (unsigned long long)draft.identity, (unsigned long)inserted.length,
                (unsigned long long)ctx.installedRangeLocalTailSequence, (unsigned long long)successorTransfer);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

#include "cjgui_macos_text_input_host.inc"

#include "cjgui_macos_source_handoff_activation.inc"

#include "cjgui_macos_original_text_command.inc"

#include "cjgui_macos_resident_caret_source.inc"

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_seal(uint64_t session,uint64_t id,
    int64_t afterVersion,int64_t revision,int64_t anchor,int64_t focus,int64_t editTicket) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        if(!h.valid || h.identity!=id || h.generation!=ctx.sessionGeneration ||
            afterVersion<h.beforeVersion ||
            (h.purpose==CJGUI_OWNER_HANDOFF_SELECTION_ONLY ?
                (afterVersion!=h.beforeVersion || revision<=h.sourceReceiptOwnerRevision || editTicket!=-1 || h.completionPolicy!=0) :
                (afterVersion==h.beforeVersion && h.completionPolicy!=1)) || revision<0 || anchor<0 || focus<0)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.sealed)return h.afterVersion==afterVersion && h.choiceRevision==revision &&
            h.anchorByte==anchor && h.focusByte==focus && h.editTicket==editTicket
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.sourceCompositionCommit && (editTicket<0 || h.beforeVersion==INT64_MAX ||
        afterVersion!=h.beforeVersion+1 || !CjguiSourceCompositionPostIsCurrent(ctx,h.sourceCompositionCommit)))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if(h.rangeNonce && ctx.installedRangeObservedAckSequence<h.cutoffRange)
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        if(h.rangeNonce && (ctx.installedRangeBasis.candidate.nonce!=h.rangeNonce ||
            ctx.installedRangeObservedAckVersion!=afterVersion))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        h.afterVersion=afterVersion;h.choiceRevision=revision;h.anchorByte=anchor;h.focusByte=focus;
        CjguiFrameCadenceChoice(ctx,anchor,focus,revision);
        h.editTicket=editTicket;h.sealed=YES;
        fprintf(stderr,"CJGUI_OWNER_HANDOFF_SEAL id=%llu after=%lld revision=%lld source=%lld:%lld receipt=%lld\n",
            (unsigned long long)id,(long long)afterVersion,(long long)revision,
            (long long)anchor,(long long)focus,(long long)editTicket);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_accept_owner_command_receipt(uint64_t session,uint64_t id,
    uint64_t generation,uint64_t sequence,uint64_t previous,int64_t beforeVersion,int64_t afterVersion,
    int64_t revision,int64_t anchor,int64_t focus,uint32_t applied) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        if(!h.valid || !h.sealed || h.completed || h.identity!=id || h.generation!=generation ||
            generation!=ctx.sessionGeneration || h.completionPolicy!=1 || h.caretInputSequence!=sequence ||
            h.ownerInputPrevious!=previous || previous==UINT64_MAX || previous+1!=sequence ||
            h.beforeVersion!=beforeVersion || h.afterVersion!=afterVersion || h.choiceRevision!=revision ||
            h.anchorByte!=anchor || h.focusByte!=focus || applied>1 ||
            (applied ? (beforeVersion==INT64_MAX || afterVersion!=beforeVersion+1) : afterVersion!=beforeVersion))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.ownerReceiptAccepted)return CJGUI_INTERNAL_RENDERER_OK;
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        if(!CjguiInteractionHasOwnerReceiptPolicy(active) || active.caretInputBranch!=h.branch ||
            active.inputSessionGeneration!=generation || active.inputSequence!=sequence ||
            active.inputPreviousSequence!=previous || active.commandSource.originSerial!=h.ownerCommandOrigin.originSerial ||
            active.commandSource.declarationToken!=h.ownerCommandOrigin.declarationToken ||
            ctx.ownedTextSessionBindingEpoch!=h.bindingEpoch)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        h.ownerReceiptAccepted=YES;
        ctx.activeCaretNavigation=nil;
        fprintf(stderr,"CJGUI_OWNER_COMMAND_RECEIPT mono_ns=%llu id=%llu sequence=%llu previous=%llu before=%lld after=%lld applied=%u settled=%llu depth=%lu once=true\n",
            (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)id,(unsigned long long)sequence,
            (unsigned long long)previous,(long long)beforeVersion,(long long)afterVersion,applied,
            (unsigned long long)h.branch.settledSequence,(unsigned long)h.ownerReceiptDepth);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_retire_owner_command_presentation(uint64_t session,uint64_t id) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        if(!h.valid || !h.sealed || h.completed || h.identity!=id || h.completionPolicy!=1 || !h.ownerReceiptAccepted)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.installedBCommitted)return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        // Normal transfer cancellation owns its buffers/callbacks. Detach only
        // this obsolete display target, preserving every sealed owner result.
        h.transferId=0;h.installedB=nil;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_abort(uint64_t session,uint64_t id) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        if(!h || h.identity!=id)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiRetireOwnerHandoff(ctx,h,"owner_authority_superseded");return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_state(uint64_t session,uint64_t id) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        return h.valid && !h.completed && h.identity==id && h.generation==ctx.sessionGeneration
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_bind(uint64_t session,uint64_t id,uint64_t transfer) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
        if(!h.valid || !h.sealed || h.completed || h.identity!=id || !h.branch.valid ||
            ctx.caretInputBranch!=h.branch || h.generation!=ctx.sessionGeneration ||
            !c || c.transferId!=transfer || !c.bInputBasis ||
            c.bInputBasis.candidate.ownerVersion!=h.afterVersion ||
            c.bInputBasis.candidate.contextEpoch!=h.contextEpoch ||
            c.bInputBasis.candidate.windowInstanceToken!=h.windowToken ||
            (c.candidateSceneTransfer && c.ownerSelectionRevision!=h.choiceRevision) ||
            c.proxy!=h.initialA.proxy || c.aProxyGeneration!=h.initialA.proxyGeneration ||
            ![[c.aBody.string dataUsingEncoding:NSUTF8StringEncoding] isEqualToData:h.initialA.body])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.sourceCompositionCommit && !CjguiSourceCompositionTransferMatches(ctx,h,c))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint32_t state=0,refs=0;uint8_t cancelled=0;
        if(cjgui_internal_renderer_selection_transfer_state(session,transfer,&state,&cancelled,&refs)!=0 ||
            cancelled || state!=CJGUI_SELECTION_TRANSFER_PREPARING)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        c.ownerHandoff=h;h.transferId=transfer;
        if(h.completionPolicy==1 && getenv("CJGUI_EARLY_KEY_TRACE"))
            fprintf(stderr,"CJGUI_OWNER_HISTORY_INSTALL_BOUND mono_ns=%llu id=%llu transfer=%llu owner=%lld\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)h.identity,
                (unsigned long long)transfer,(long long)h.afterVersion);
        if (CjguiFallbackTraceEnabled()) cjgui_internal_renderer_fallback_trace(session,ctx.sessionGeneration,id,
            0,11,0,ctx.composableSceneVersion,0,0,h.bindingEpoch,transfer,c.aObservedAckVersion,
            (int64_t)h.contextEpoch,h.rangeNonce,h.cutoffRange,0,0,0);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_owner_handoff_complete(uint64_t session,uint64_t id,
    uint64_t transfer,int64_t version,int64_t revision,int64_t anchor,int64_t focus) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
        CjguiInstalledRangeState *b=ctx.installedRangeBasis;
        // A genuinely unchanged callback can settle against its still-real A.
        // This does not create an installed B for a changed owner/version.
        if(h.valid && h.sealed && !h.completed && h.identity==id && h.completionPolicy==1 &&
            h.ownerReceiptAccepted && h.beforeVersion==h.afterVersion && h.afterVersion==version &&
            h.presentationBeforeVersion==version && h.choiceRevision==revision &&
            h.anchorByte==anchor && h.focusByte==focus && h.sourceReceiptOwnerVersion==version &&
            h.sourceReceiptOwnerRevision==revision && ctx.selectionReceiptOwnerVersion==version &&
            ctx.selectionReceiptOwnerRevision==revision && ctx.selectionReceiptTransferId==transfer &&
            h.generation==ctx.sessionGeneration && h.bindingEpoch==ctx.ownedTextSessionBindingEpoch &&
            h.branch.valid && ctx.caretInputBranch==h.branch &&
            h.initialA.candidate.nonce==transfer && CjguiCaretSnapshotMatchesActual(ctx,h.initialA)) {
            CjguiCaretInputSnapshot *actual=h.initialA;
            h.branch.result=actual;h.branch.settledSequence=h.caretInputSequence;h.completed=YES;
            ctx.retainedAfterCaretInputBytes-=h.chargedBytes;h.chargedBytes=0;h.initialA=nil;
            ctx.ownerSelectionHandoff=nil;ctx.composableSceneOverlay.sourceInputParked=NO;
            fprintf(stderr,"CJGUI_OWNER_COMMAND_UNCHANGED mono_ns=%llu id=%llu through=%llu owner=%lld actual_original_install=%llu\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)id,
                (unsigned long long)h.caretInputSequence,(long long)version,(unsigned long long)transfer);
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        BOOL readingSelection = h.purpose == CJGUI_OWNER_HANDOFF_SELECTION_ONLY && h.caretInputSequence != 0;
        if (readingSelection) {
            const char *failure = CjguiSourcePointerSelectionFailure(ctx, h);
            if (!failure && (h.identity != id || h.transferId != transfer || h.afterVersion != version ||
                h.choiceRevision != revision || h.anchorByte != anchor || h.focusByte != focus))
                failure = "selection_directional_choice";
            if (getenv("CJGUI_SOURCE_VIEWPORT_TRACE")) {
                fprintf(stderr, "CJGUI_SOURCE_READING_HANDOFF id=%llu sequence=%llu transfer=%llu "
                    "binding_A=%llu binding_B=%llu committed=%d reason=%s\n",
                    (unsigned long long)id, (unsigned long long)h.caretInputSequence, (unsigned long long)transfer,
                    (unsigned long long)h.bindingEpoch, (unsigned long long)h.installedB.candidate.bindingEpoch,
                    h.installedBCommitted, failure ?: "installed");
            }
            if (failure) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        } else if(!h.valid || !h.sealed || h.completed || h.identity!=id || h.transferId!=transfer ||
            h.afterVersion!=version || h.choiceRevision!=revision || h.anchorByte!=anchor || h.focusByte!=focus ||
            !h.branch.valid || ctx.caretInputBranch!=h.branch || !b.hasReceipt ||
            b.selectionTransferId!=transfer || b.candidate.nonce!=transfer ||
            b.candidate.contextEpoch!=h.contextEpoch || b.candidate.windowInstanceToken!=h.windowToken ||
            ctx.installedRangeObservedAckVersion!=version ||
            !CjguiInstalledRangeBasisMatchesActual(ctx,ctx.composableSceneOverlay))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCaretInputSnapshot *actual=h.installedB;
        if(!h.installedBCommitted || h.installedBRootIdentity!=id ||
            h.installedBRequestedChoiceRevision!=revision || !actual || actual.candidate.nonce!=transfer ||
            !CjguiCaretSnapshotMatchesActual(ctx,actual) || ![actual.body isEqualToData:b.sourceUtf8])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(h.caretInputSequence && h.completionPolicy==1) {
            if(!h.ownerReceiptAccepted || h.ownerInputPrevious==UINT64_MAX ||
                h.ownerInputPrevious+1!=h.caretInputSequence || h.caretInputSequence<h.branch.settledSequence)
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        } else if(h.caretInputSequence && !readingSelection) {
            CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
            CjguiCaretInputSnapshot *installed=active.caretInstalledResult;
            if(active.inputSequence!=h.caretInputSequence || active.caretInputBranch!=h.branch ||
                !active.caretEditApplied || active.caretEditBeforeVersion!=h.beforeVersion ||
                active.caretEditAfterVersion!=h.afterVersion || !installed ||
                installed.candidate.nonce!=transfer || installed.acceptedVersion!=version ||
                !CjguiCaretSnapshotMatchesActual(ctx,installed))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            // This is the immutable B recorded by this original selector's
            // actual install, not a later mirror/scene used to reconstruct it.
            actual=installed;
        }
        CjguiDeferredTextDraft *draft = ctx.deferredTextDraft;
        if (draft.handoffIdentity == id) {
            if (CjguiDeferredDraftInstalledSuccessor(ctx, draft, h) == actual) {
                [draft recordAuthorizedSuccessor:actual];
                if (getenv("CJGUI_KEY_ENTRY_TRACE")) {
                    fprintf(stderr, "CJGUI_OPENING_DRAFT_HANDOFF phase=installed draft=%llu id=%llu transfer=%llu mono_ns=%llu\n",
                        (unsigned long long)draft.identity, (unsigned long long)id, (unsigned long long)transfer,
                        (unsigned long long)CjguiOwnerTraceNanoseconds());
                }
            } else {
                CjguiDetachDeferredTextDraft(ctx);
            }
        }
        CjguiSourceCompositionCommit *commit=h.sourceCompositionCommit;
        if(commit && (!commit.valid || ctx.sourceCompositionContinuation!=commit || commit.handoff!=h ||
            commit.choiceEpoch!=ctx.sourceCompositionChoiceEpoch || commit.window!=ctx.window ||
            commit.host!=ctx.composableSceneOverlay.inputHost || ![ctx.window isKeyWindow] ||
            h.editTicket<0 || h.installedBSourceNonce!=commit.before.candidate.nonce ||
            h.installedBSourceAckSequence!=commit.before.acceptedSequence ||
            h.installedBSourceAckVersion!=commit.before.acceptedVersion ||
            ctx.selectionReceiptOwnerRevision!=revision))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        h.branch.result=actual;h.completed=YES;
        if(commit) {
            commit.ready=YES;
            if(getenv("CJGUI_KEY_ENTRY_TRACE"))
                fprintf(stderr,"CJGUI_SOURCE_COMPOSITION_CUSTODY phase=installed id=%llu handoff=%llu transfer=%llu owner=%lld source=%lld:%lld mono_ns=%llu\n",
                    (unsigned long long)commit.composition,(unsigned long long)id,(unsigned long long)transfer,
                    (long long)version,(long long)anchor,(long long)focus,(unsigned long long)CjguiOwnerTraceNanoseconds());
        }
        CjguiCompleteOriginalCommandKeys(ctx,h,actual);
        if(h.completionPolicy==1) {
            h.branch.settledSequence=h.caretInputSequence;
            fprintf(stderr,"CJGUI_OWNER_COMMAND_PRESENTED mono_ns=%llu id=%llu through=%llu owner=%lld transfer=%llu actual_B=true\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(),(unsigned long long)h.identity,
                (unsigned long long)h.caretInputSequence,(long long)h.afterVersion,(unsigned long long)transfer);
        }
        CjguiOwnerSelectionHandoff *node=h;
        for(NSUInteger n=0;node && n<kCjguiPendingInteractionCapacity;n++) {
            CjguiOwnerSelectionHandoff *previous=node.ownerCommandPredecessor;
            if(node!=h)node.presentationCoveredBySuccessor=h.identity;
            ctx.retainedAfterCaretInputBytes-=node.chargedBytes;node.chargedBytes=0;node.initialA=nil;
            node.ownerCommandPredecessor=nil;node=previous;
        }
        ctx.ownerSelectionHandoff=nil;ctx.composableSceneOverlay.sourceInputParked=NO;
        CjguiFinishUnusedSourceComposition(ctx,commit);
        fprintf(stderr,"CJGUI_OWNER_HANDOFF_COMPLETE id=%llu transfer=%llu owner=%lld original_origin=%lld cutoff=%llu\n",
            (unsigned long long)id,(unsigned long long)transfer,(long long)version,
            (long long)h.branch.origin.acceptedVersion,(unsigned long long)h.cutoffCaret);
        CjguiOwnerPumpTicketNoteWork(ctx);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static BOOL CjguiRetainAfterCaretText(CJGuiInternalComposableInputProxy *proxy,
    id argument, NSRange replacementRange, uint32_t kind) {
    CJGuiInternalComposableSceneOverlay *overlay=proxy.composableOverlay;
    CJGuiInternalSession *ctx=overlay.session;
    CjguiCaretInputBranch *branch=ctx.caretInputBranch;
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    BOOL rootPending=h.valid && !h.completed && branch==h.branch;
    if(!branch || !branch.valid || ctx.materializingAfterCaretInput) return NO;
    if(branch.lastProducedSequence==branch.settledSequence && !rootPending) {
        // Publication settles the root, not the original admitted suffix.
        // A new producer must remain behind any earlier held text; otherwise
        // its local range tail prevents that FIFO head from ever reaching ACK.
        BOOL heldText=NO;
        for(CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            if(queued.afterCaretTextInput.branch==branch) { heldText=YES;break; }
        }
        if(!heldText)return NO;
    }
    NSString *payload=CjguiInputArgumentText(argument) ?: @"";
    uint64_t payloadBytes=[payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    uint64_t bodyBytes=[proxy.string lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    // Reserve the one bounded handoff copy before admission. Native releases
    // its source/payload only after the consumer confirms owning that copy.
    uint64_t charged=(payloadBytes<=kCjguiAfterCaretByteCapacity && bodyBytes<=kCjguiAfterCaretByteCapacity)
        ? 2*payloadBytes+bodyBytes : UINT64_MAX;
    if(payloadBytes>kCjguiAfterCaretByteCapacity || bodyBytes>kCjguiAfterCaretByteCapacity ||
        charged>kCjguiAfterCaretByteCapacity ||
        ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charged ||
        ctx.nextCaretRecoveryId>=((1ull<<48)-1) ||
        CjguiPendingInteractionOccupancy(ctx)>=
            kCjguiPendingInteractionCapacity) {
        ctx.pendingInputQueueFullNotice=YES;
        CjguiOwnerPumpTicketNoteWork(ctx);
        fprintf(stderr,"CJGUI_CARET_INPUT_NOT_ADMITTED reason=capacity generation=%llu wrote_proxy=false\n",
            (unsigned long long)ctx.sessionGeneration);
        return YES;
    }
    CjguiAfterCaretTextInput *input=[CjguiAfterCaretTextInput new];
    input.branch=branch;input.origin=CjguiCaptureCaretInputSnapshot(ctx);
    if(!input.origin) {
        ctx.pendingInputQueueFullNotice=YES;
        CjguiOwnerPumpTicketNoteWork(ctx);
        fprintf(stderr,"CJGUI_CARET_INPUT_NOT_ADMITTED reason=origin_unavailable wrote_proxy=false\n");
        return YES;
    }
    input.payload=payload;input.replacementRange=replacementRange;input.kind=kind;
    input.ownerHandoff=rootPending ? h : nil;
    input.previousSequence=branch.lastProducedSequence;input.chargedBytes=charged;
    input.recoveryId=++ctx.nextCaretRecoveryId;
    CjguiInternalInstalledRangeCandidate origin=input.origin.candidate;
    CJGuiInternalQueuedInteraction *queued=[[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_NONE recordIndex:0 selectionStart:0 selectionEnd:0
        formText:@"" nodeId:origin.nodeId projectionVersion:origin.installedSceneVersion
        resourceId:origin.resourceId nodeKind:overlay.activeNodeKind];
    queued.afterCaretTextInput=input;
    queued.ownerHandoff=input.ownerHandoff;
    ctx.retainedAfterCaretInputBytes+=charged;
    [ctx.pendingInteractions addObject:queued];
    CjguiOwnerPumpTicketNoteWork(ctx);
    if(rootPending)fprintf(stderr,"CJGUI_OWNER_HANDOFF_INPUT id=%llu kind=text previous=%llu original_A=%lld bytes=%llu\n",
        (unsigned long long)h.identity,(unsigned long long)input.previousSequence,
        (long long)input.origin.acceptedVersion,(unsigned long long)payloadBytes);
    fprintf(stderr,"CJGUI_CARET_INPUT_RETAINED generation=%llu after=%llu origin_nonce=%llu owner=%lld context=%llu binding=%llu proxy=%llu selection_revision=%llu source=%llu:%llu bytes=%llu implicit=%d\n",
        (unsigned long long)ctx.sessionGeneration,(unsigned long long)input.previousSequence,
        (unsigned long long)origin.nonce,(long long)input.origin.acceptedVersion,
        (unsigned long long)origin.contextEpoch,(unsigned long long)origin.bindingEpoch,
        (unsigned long long)input.origin.proxyGeneration,(unsigned long long)input.origin.selectionRevision,
        (unsigned long long)origin.sourceStartByte,(unsigned long long)origin.sourceEndByte,
        (unsigned long long)payloadBytes,replacementRange.location==NSNotFound);
    return YES;
}

// A callback invalidated by reentrant focus/cancel/binding still has real
// system payload and frozen A. Preserve it through the existing recovery path;
// never let an unavailable RetainAfterCaret fall through to NSTextView on A/C.
static BOOL CjguiGuardButtonKeyCallback(CJGuiInternalComposableInputProxy *proxy,id argument,
    NSRange replacementRange,uint32_t kind) {
    CjguiButtonKeyInterpretation *scope=proxy.buttonKeyInterpretation;
    if (!scope) return NO;
    scope.callbacks++;
    CJGuiInternalSession *ctx=scope.session;
    if (proxy.composableOverlay.session==ctx && CjguiButtonKeySourceIsCurrent(ctx,scope)) {
        CjguiOriginalKeyDependency dependency=scope.completedOriginalKey.dependency;
        if (!proxy.hasMarkedText || (dependency!=CjguiOriginalKeyPointerEnd && dependency!=CjguiOriginalKeyPointerMove &&
            dependency!=CjguiOriginalKeySourceComposition && dependency!=CjguiOriginalKeyPointerPresentation))
            return NO;
        NSRange actual=CjguiResolvedPlatformReplacement(proxy,replacementRange);
        NSRange marked=proxy.markedRange;
        if (actual.location>=marked.location && actual.location<=NSMaxRange(marked) &&
            actual.length<=NSMaxRange(marked)-actual.location) return NO;
    }
    if(scope.completedOriginalKey)CjguiCancelOriginalCommandKeys(ctx,scope.command,
        "completed_original_source_invalidated_in_system_callback");
    NSString *payload=CjguiInputArgumentText(argument) ?: @"";
    uint64_t bytes=[payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    uint64_t body=scope.source.body.length;
    uint64_t charge=(bytes<=kCjguiAfterCaretByteCapacity && body<=kCjguiAfterCaretByteCapacity)
        ? 2*bytes+body : UINT64_MAX;
    if (charge>kCjguiAfterCaretByteCapacity ||
        ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge ||
        ctx.nextCaretRecoveryId>=((1ull<<48)-1)) {
        ctx.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(ctx);
        fprintf(stderr,"CJGUI_BUTTON_KEY_CALLBACK_NOT_ADMITTED reason=recovery_capacity wrote_proxy=false\n");
        return YES;
    }
    CjguiAfterCaretTextInput *input=[CjguiAfterCaretTextInput new];
    input.branch=scope.handoff.branch;input.ownerHandoff=scope.handoff;input.origin=scope.source;
    input.payload=payload;input.replacementRange=replacementRange;input.kind=kind;
    input.previousSequence=scope.previousSequence;input.chargedBytes=charge;input.recoveryId=++ctx.nextCaretRecoveryId;
    input.refusalReason=@"button_key_source_invalidated_during_system_context";
    if (!ctx.rejectedAfterCaretInputs) ctx.rejectedAfterCaretInputs=[NSMutableArray array];
    [ctx.rejectedAfterCaretInputs addObject:input];ctx.retainedAfterCaretInputBytes+=charge;
    CjguiOwnerPumpTicketNoteWork(ctx);
    fprintf(stderr,"CJGUI_BUTTON_KEY_CALLBACK_RECOVERY id=%llu kind=%u bytes=%llu wrote_proxy=false\n",
        (unsigned long long)scope.handoff.identity,kind,(unsigned long long)bytes);
    return YES;
}

// Package-private copy/confirm handoff. Metadata and payload always name the
// actual input origin; neither a new mirror nor a current caret interprets it.
// The fixed 21-word metadata is scalar-only, separate from Node/Event PODs.
CjguiInternalRendererStatus cjgui_internal_renderer_peek_caret_recovery(uint64_t session,
    uint64_t *metadata,uint32_t count) {
    if(!metadata || count!=21)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(metadata,0,21*sizeof(uint64_t));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx){
        CjguiAfterCaretTextInput *input=ctx.rejectedAfterCaretInputs.firstObject;
        if(!input)return CJGUI_INTERNAL_RENDERER_OK;
        CjguiCaretInputSnapshot *origin=input.origin;
        if(!origin || !input.recoveryId)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInternalInstalledRangeCandidate c=origin.candidate;
        metadata[0]=input.recoveryId;metadata[1]=ctx.sessionGeneration;
        metadata[2]=c.windowInstanceToken;metadata[3]=c.bindingEpoch;metadata[4]=c.contextEpoch;
        metadata[5]=(uint64_t)origin.acceptedVersion;metadata[6]=c.sourceStartByte;metadata[7]=c.sourceEndByte;
        metadata[8]=origin.proxyGeneration;metadata[9]=origin.selectionRevision;
        metadata[10]=input.previousSequence;metadata[11]=input.kind;
        metadata[12]=[input.payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        metadata[13]=c.nodeId;metadata[14]=(uint64_t)c.resourceId;metadata[15]=c.nonce;
        metadata[16]=origin.selection.location;metadata[17]=origin.selection.length;
        metadata[18]=[input.refusalReason lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        metadata[19]=origin.acceptedSequence;metadata[20]=origin.nodeKind;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_copy_caret_recovery(uint64_t session,
    uint64_t generation,uint64_t recoveryId,uint8_t *payload,uint32_t payloadLength,
    uint8_t *reason,uint32_t reasonLength) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx){
        CjguiAfterCaretTextInput *input=ctx.rejectedAfterCaretInputs.firstObject;
        if(ctx.sessionGeneration!=generation || !input || input.recoveryId!=recoveryId)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSData *p=[input.payload dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        NSData *r=[input.refusalReason dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        if(p.length!=payloadLength || r.length!=reasonLength ||
           (payloadLength && !payload) || (reasonLength && !reason))return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        if(payloadLength)memcpy(payload,p.bytes,payloadLength);
        if(reasonLength)memcpy(reason,r.bytes,reasonLength);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_finish_caret_recovery(uint64_t session,
    uint64_t generation,uint64_t recoveryId,uint32_t disposition) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx){
        if(ctx.sessionGeneration!=generation || !recoveryId)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSNumber *key=@(recoveryId);
        if(disposition==1) {
            // Idempotent confirmation refers to this same retained copy.
            if(ctx.exportedCaretRecoveryBytes[key])return CJGUI_INTERNAL_RENDERER_OK;
            CjguiAfterCaretTextInput *input=ctx.rejectedAfterCaretInputs.firstObject;
            if(!input || input.recoveryId!=recoveryId)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            uint64_t bytes=[input.payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
            if(!ctx.exportedCaretRecoveryBytes)ctx.exportedCaretRecoveryBytes=[NSMutableDictionary dictionary];
            ctx.exportedCaretRecoveryBytes[key]=@(bytes);
            ctx.retainedAfterCaretInputBytes-=input.chargedBytes-bytes;
            [ctx.rejectedAfterCaretInputs removeObjectAtIndex:0];
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if(disposition==0 || disposition==2) {
            NSNumber *bytes=ctx.exportedCaretRecoveryBytes[key];
            if(!bytes)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            if(disposition==0)return CJGUI_INTERNAL_RENDERER_OK;
            ctx.retainedAfterCaretInputBytes-=bytes.unsignedLongLongValue;
            [ctx.exportedCaretRecoveryBytes removeObjectForKey:key];
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_cancel_caret_prefix(uint64_t session,
    uint64_t windowToken,uint64_t bindingEpoch) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx){
        CjguiCaretInputBranch *branch=ctx.caretInputBranch ?: ctx.activeCaretNavigation.caretInputBranch;
        if(!branch)return CJGUI_INTERNAL_RENDERER_OK;
        if(branch.origin.candidate.windowInstanceToken!=windowToken ||
           ctx.ownedTextSessionBindingEpoch!=bindingEpoch)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiRejectCaretInputBranch(ctx,branch,"input_binding_or_window_retiring");
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

// Owner terminal follows its real selection transaction. Merely dequeuing a
// physical key, advancing a scene, or reading the current mirror is insufficient.
CjguiInternalRendererStatus cjgui_internal_renderer_mark_caret_edit_applied(
    uint64_t session, uint64_t generation, uint64_t sequence, uint64_t previous,
    int64_t beforeVersion, int64_t afterVersion, uint64_t contextEpoch, uint64_t windowToken) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *active = ctx.activeCaretNavigation;
        CjguiCaretInputBranch *branch = active.caretInputBranch;
        if (ctx.sessionGeneration != generation || !active || !branch.valid ||
            active.inputSequence != sequence || active.inputPreviousSequence != previous ||
            branch.settledSequence != previous || branch.result.acceptedVersion != beforeVersion ||
            beforeVersion == INT64_MAX || afterVersion != beforeVersion + 1 ||
            branch.result.candidate.contextEpoch != contextEpoch ||
            branch.result.candidate.windowInstanceToken != windowToken ||
            (!(active.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE &&
               ([active.formText isEqualToString:@"deleteBackward"] ||
                [active.formText isEqualToString:@"deleteForward"])) &&
             !CjguiInteractionIsTextHistory(active)))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if (active.caretEditApplied && (active.caretEditBeforeVersion != beforeVersion ||
            active.caretEditAfterVersion != afterVersion)) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        active.caretEditApplied = YES;
        active.caretEditBeforeVersion = beforeVersion;
        active.caretEditAfterVersion = afterVersion;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

// Observes cancellation of exactly the original producer. A retired input is
// not a successful finish and cannot authorize another owner write.
CjguiInternalRendererStatus cjgui_internal_renderer_caret_input_terminal(uint64_t session,
    uint64_t generation,uint64_t sequence,uint64_t previous,uint8_t *outRetired) {
    if(!outRetired || !generation || !sequence)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outRetired=0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if(ctx.sessionGeneration!=generation)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(ctx.retiredCaretGeneration==generation && ctx.retiredCaretSequence==sequence &&
            ctx.retiredCaretPrevious==previous) {
            *outRetired=1;return CJGUI_INTERNAL_RENDERER_OK;
        }
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        return active && active.inputSessionGeneration==generation && active.inputSequence==sequence &&
            active.inputPreviousSequence==previous ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_caret_input(uint64_t session,
    uint64_t generation,uint64_t sequence,uint64_t previous,uint32_t outcome,
    uint64_t nonce,uint64_t proxyGeneration,uint64_t selectionRevision,
    int64_t ownerVersion,uint64_t contextEpoch,uint64_t windowToken) {
    if(!generation || !sequence || previous==UINT64_MAX || previous+1!=sequence ||
        outcome<1 || outcome>3) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        CjguiCaretInputBranch *branch=active.caretInputBranch;
        if(ctx.sessionGeneration!=generation || !active || !branch.valid ||
            active.inputSequence!=sequence || active.inputPreviousSequence!=previous ||
            branch.settledSequence!=previous) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(outcome==3) {
            CjguiRejectCaretInputBranch(ctx,branch,"owner_navigation_aborted");
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
        CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
        if(!CjguiInstalledRangeBasisMatchesActual(ctx,overlay) ||
            ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent ||
            ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ||
            basis.candidate.nonce!=nonce || ctx.installedRangeProxyGeneration!=proxyGeneration ||
            overlay.installedRangeSelectionRevision!=selectionRevision ||
            basis.candidate.contextEpoch!=contextEpoch || basis.candidate.windowInstanceToken!=windowToken ||
            branch.origin.candidate.contextEpoch!=contextEpoch ||
            branch.origin.candidate.windowInstanceToken!=windowToken ||
            ctx.installedRangeObservedAckVersion!=ownerVersion ||
            (active.caretEditApplied
                ? (outcome != 1 ||
                   (active.caretEditBeforeVersion != branch.result.acceptedVersion &&
                    !(active.caretInstalledResult==branch.result &&
                      branch.result.acceptedVersion==active.caretEditAfterVersion &&
                      branch.result.candidate.nonce==nonce)) ||
                   active.caretEditAfterVersion != ownerVersion)
                : branch.result.acceptedVersion != ownerVersion) ||
            (outcome==1 && (!basis.selectionTransferId || !basis.hasReceipt ||
                basis.candidate.nonce!=basis.selectionTransferId ||
                basis.selectionRevision!=selectionRevision ||
                !NSEqualRanges(overlay.inputProxy.selectedRange,
                    NSMakeRange(basis.actualSelectionStart16,
                        basis.actualSelectionEnd16-basis.actualSelectionStart16)))) ||
            (outcome==2 && !CjguiCaretSnapshotMatchesActual(ctx,branch.result)))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(ctx);
        if(!actual || ![actual.body isEqualToData:basis.sourceUtf8])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#ifdef CJGUI_INTERNAL_TESTING
        // Inject only after the actual installed-B and original-prefix checks.
        // No owner/native decision is changed; the next identical ACK proceeds.
        if(ctx.testCaretConfirmationPendingOnce) {
            uint32_t command=ctx.testCaretConfirmationPendingOnce;
            ctx.testCaretConfirmationPendingOnce=0;ctx.testCaretConfirmationHoldCount++;
            return command==3 ? CJGUI_INTERNAL_RENDERER_SCENE_STALE : CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
        }
#endif
        CjguiOwnerSelectionHandoff *unchanged=branch.ownerHandoff;
        if(outcome==2 && unchanged.valid && !unchanged.sealed && !unchanged.completed &&
            unchanged.caretInputSequence==sequence) {
            if(unchanged.beforeVersion!=ownerVersion || unchanged.initialA.proxy!=actual.proxy ||
                unchanged.initialA.candidate.bindingEpoch!=basis.candidate.bindingEpoch ||
                ![unchanged.initialA.body isEqualToData:actual.body])
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            unchanged.completed=YES;
            ctx.retainedAfterCaretInputBytes-=unchanged.chargedBytes;
            unchanged.chargedBytes=0;unchanged.initialA=nil;
            if(ctx.ownerSelectionHandoff==unchanged)ctx.ownerSelectionHandoff=nil;
            CjguiOwnerPumpTicketNoteWork(ctx);
        }
        branch.result=actual;branch.settledSequence=sequence;
        ctx.activeCaretNavigation=nil;
        // The original selector now has its real installed B. Its current
        // collapsed caret starts painting here, including candidate restores
        // that do not pass through explicit install_b's blink reset.
        if(outcome==1)[overlay resetCaretBlink];
        fprintf(stderr,"CJGUI_CARET_PREFIX_COMMITTED generation=%llu sequence=%llu previous=%llu outcome=%u nonce=%llu owner=%lld binding=%llu proxy=%llu selection_revision=%llu source=%llu:%llu\n",
            (unsigned long long)generation,(unsigned long long)sequence,(unsigned long long)previous,outcome,
            (unsigned long long)nonce,(long long)ownerVersion,(unsigned long long)basis.candidate.bindingEpoch,
            (unsigned long long)proxyGeneration,(unsigned long long)selectionRevision,
            (unsigned long long)basis.candidate.sourceStartByte,(unsigned long long)basis.candidate.sourceEndByte);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static BOOL CjguiMaterializeAfterCaretInputAtHead(CJGuiInternalSession *ctx) {
    CJGuiInternalQueuedInteraction *head=ctx.pendingInteractions.firstObject;
    CjguiAfterCaretTextInput *input=head.afterCaretTextInput;
    if(!input) return YES;
    CjguiCaretInputBranch *branch=input.branch;
    if(CjguiOwnerHandoffPresentationPending(input.ownerHandoff) ||
        CjguiOwnerHandoffPresentationPending(branch.ownerHandoff))return NO;
    if(input.ownerHandoff && !input.ownerHandoff.valid) {
        CjguiRejectCaretInputBranch(ctx,branch,"owner_handoff_input_retired");return NO;
    }
    if(ctx.activeCaretNavigation || branch.settledSequence<input.previousSequence) return NO;
    if(!branch.valid || branch.settledSequence!=input.previousSequence ||
        !input.origin || input.kind!=2 || input.replacementRange.location!=NSNotFound) {
        CjguiRejectCaretInputBranch(ctx,branch,"implicit_prefix_origin_unavailable");return NO;
    }
    // A previous typed edit still owes its genuine owner ACK. Its range event
    // is ahead of this placeholder, never replayed or explained by a mirror.
    if(ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence) return NO;
    if(!CjguiCaretSnapshotMatchesActual(ctx,branch.result)) {
        CjguiRejectCaretInputBranch(ctx,branch,"accepted_prefix_selection_or_binding_changed");return NO;
    }
    [ctx.pendingInteractions removeObjectAtIndex:0];
    id invocation=[NSObject new];ctx.materializationInvocation=invocation;
    ctx.materializingAfterCaretInput=YES;ctx.materializingAfterCaretBranch=branch;
    @try {
        CjguiWithInputProduction(ctx, ^{
            [ctx.composableSceneOverlay.inputProxy insertText:input.payload replacementRange:NSMakeRange(NSNotFound,0)];
        });
    } @finally {
        ctx.materializationInvocation=nil;
        ctx.materializingAfterCaretInput=NO;ctx.materializingAfterCaretBranch=nil;
    }
    NSUInteger producedCount=CjguiMoveInputProductionToHead(ctx,invocation,nil);
    if(!producedCount) {
        // No TextKit mutation escaped a refused delegate. Retain this exact
        // payload with the other recovery inputs, then retire the prefix.
        [ctx.pendingInteractions insertObject:head atIndex:0];
        CjguiRejectCaretInputBranch(ctx,branch,"range_producer_refused_after_predecessor");return NO;
    }
    ctx.retainedAfterCaretInputBytes-=input.chargedBytes;
    fprintf(stderr,"CJGUI_CARET_INPUT_MATERIALIZED generation=%llu after=%llu native_range_tail=%llu events=%lu once=true\n",
        (unsigned long long)ctx.sessionGeneration,(unsigned long long)input.previousSequence,
        (unsigned long long)ctx.installedRangeLocalTailSequence,(unsigned long)producedCount);
    return YES;
}

// Owner declarations are immutable accepted-scene data. A target proxy can
// override only its own exact installation scene. Other fragments keep their
// accepted declarations; the session publication fence prevents this mixed
// intermediate projection from reaching a frame. A newer full scene supplies
// current declarations for all fragments together, without double proxy paint.
static NSArray<NSDictionary *> *CjguiEffectiveDeclaredSelectionDecorations(
    CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node) {
    NSArray<NSDictionary *> *declared = node.textDeclaredSelectionDecorations ?: @[];
    if (declared.count == 0) return declared;
    if (!ctx || !node || ctx.destroyed || !ctx.view || !ctx.composableSceneOverlay ||
        !ctx.installedRangeBasis ||
        ctx.composableSceneVersion < ctx.installedRangeBasis.candidate.installedSceneVersion)
        return declared;

    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!basis.active || basis.chainClosed || !basis.hasReceipt || !basis.selectionTransferId ||
        basis.candidate.nonce != basis.selectionTransferId ||
        basis.candidate.rendererSessionGeneration != ctx.sessionGeneration ||
        basis.candidate.bindingEpoch != ctx.ownedTextSessionBindingEpoch ||
        basis.candidate.nodeId != ctx.ownedTextSessionNodeId ||
        basis.candidate.resourceId != ctx.ownedTextSessionResourceId ||
        ctx.installedRangeObservedAckVersion != basis.candidate.ownerVersion ||
        ctx.installedRangeProxyGeneration != basis.proxyGeneration ||
        !overlay.inputProxy || basis.proxy != overlay.inputProxy ||
        overlay.installedRangeSelectionRevision != basis.selectionRevision ||
        !CjguiInstalledRangeBasisMatchesActual(ctx, overlay))
        return declared;

    NSRange actual = overlay.inputProxy.selectedRange;
    if (actual.location != basis.actualSelectionStart16 || NSMaxRange(actual) != basis.actualSelectionEnd16)
        return declared;
    NSData *actualBody = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding
                                                   allowLossyConversion:NO];
    if (!actualBody || ![actualBody isEqualToData:basis.sourceUtf8]) return declared;

    NSArray<CJGuiInternalComposableSceneNode *> *nodes = ctx.view.composableNodes;
    if (node.index >= nodes.count || nodes[node.index] != node)
        return declared;

    BOOL targetNode = node.node.nodeId == basis.candidate.nodeId &&
        node.node.resourceId == basis.candidate.resourceId;
    if (targetNode) {
        if (overlay.activeProjectionVersion != node.node.projectionVersion) return declared;
        NSData *nodeBody = [(node.value ?: @"") dataUsingEncoding:NSUTF8StringEncoding
                                                  allowLossyConversion:NO];
        if (!nodeBody || ![nodeBody isEqualToData:basis.sourceUtf8]) return declared;
        // Proxy-derived range geometry belongs only to the exact scene whose
        // transfer installed it. A newer accepted scene carries fresh owner
        // declarations, including any cross-fragment selection, and wins as a
        // whole rather than being replaced by this local proxy projection.
        if (ctx.composableSceneVersion == basis.candidate.installedSceneVersion) return @[];
        return declared;
    }

    // Coverage handoff for every OTHER visible fragment. The transfer proves nothing about these
    // nodes: its proxy range lies inside the target fragment, and their owner declarations were
    // accepted by the very scene that is still current. Retiring them together was an over-reach --
    // it blanked every non-target fragment for the whole window between installing the transfer and
    // accepting the next scene, so a cross-fragment drag lost its highlight on all but the dragged
    // fragment and got it back only when the next scene landed (the user's "cross-fragment highlight
    // repeatedly disappears"). This keeps the owner's LAST ACCEPTED statement, which is what the
    // accepted scene is authoritative for; nothing is remembered from a superseded scene, because a
    // newer accepted scene takes the branch above and each node answers from its own declaration.
    return declared;
}

// Project a candidate proxy range through the exact already-prepared layout
// that will be accepted with the node. This helper is pure with respect to the
// scene: it never lays out text or mutates declared owner decorations.
static BOOL CjguiSelectionGeometryReject(CJGuiInternalSession *ctx, const char *reason,
    uint64_t actual, uint64_t expected) {
    (void)CjguiCandidateFailure(ctx, CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, reason, actual, expected);
    const char *trace = getenv("CJGUI_TEXT_PREPARE_TRACE");
    if (trace && strcmp(trace, "1") == 0)
        fprintf(stderr, "CJGUI_SELECTION_GEOMETRY reject=%s\n", reason ?: "unknown");
    return NO;
}

static uint64_t CjguiSelectionGeometryTextHash(NSString *text) {
    NSData *bytes = [(text ?: @"") dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!bytes) return 0;
    uint64_t hash = UINT64_C(1469598103934665603);
    const uint8_t *cursor = bytes.bytes;
    for (NSUInteger index = 0; index < bytes.length; index++) {
        hash ^= cursor[index];
        hash *= UINT64_C(1099511628211);
    }
    return hash;
}

static void CjguiLogSelectionGeometryBodyMismatch(CJGuiInternalComposableSceneNode *node,
    CjguiPreparedTextNodeLayout *prepared, NSTextView *proxy) {
    const char *trace = getenv("CJGUI_TEXT_PREPARE_TRACE");
    if (!trace || strcmp(trace, "1") != 0 || !node || !proxy) return;
    NSString *nodeBody = node.value ?: @"";
    NSString *layoutBody = prepared.storage.string ?: @"";
    NSString *proxyBody = proxy.string ?: @"";
    NSRect nodeRect = CjguiComposableVisualNodeRect(node);
    NSRect localTextRect = NSZeroRect;
    (void)CjguiComposableEmptyTextLayoutRect(node, &localTextRect);
    NSRect textRect = NSOffsetRect(localTextRect, NSMinX(nodeRect), NSMinY(nodeRect));
    NSRect layoutRect = prepared ? prepared.textRect : NSZeroRect;
    NSRect clipRect = CjguiComposableVisualClipBounds(node);
    NSRect textureRect = CjguiComposableTextTextureRectForNode(node);
    fprintf(stderr, "CJGUI_SELECTION_GEOMETRY_MISMATCH node=%llu kind=%u "
        "value16=%lu valueHash=%016llx layout16=%lu layoutHash=%016llx "
        "proxy16=%lu proxyHash=%016llx firstUnlaid=%lu "
        "storage=%p proxyStorage=%p sameStorage=%u layoutManager=%p proxyLayoutManager=%p sameLayoutManager=%u "
        "container=%p proxyContainer=%p sameContainer=%u "
        "nodeRect=%.3f,%.3f,%.3f,%.3f textRect=%.3f,%.3f,%.3f,%.3f "
        "layoutRect=%.3f,%.3f,%.3f,%.3f clip=%.3f,%.3f,%.3f,%.3f "
        "texture=%.3f,%.3f,%.3f,%.3f\n",
        (unsigned long long)node.node.nodeId, node.node.nodeKind,
        (unsigned long)nodeBody.length, (unsigned long long)CjguiSelectionGeometryTextHash(nodeBody),
        (unsigned long)layoutBody.length, (unsigned long long)CjguiSelectionGeometryTextHash(layoutBody),
        (unsigned long)proxyBody.length, (unsigned long long)CjguiSelectionGeometryTextHash(proxyBody),
        (unsigned long)(prepared ? prepared.layoutManager.firstUnlaidCharacterIndex : 0),
        prepared.storage, proxy.textStorage, prepared.storage == proxy.textStorage,
        prepared.layoutManager, proxy.layoutManager, prepared.layoutManager == proxy.layoutManager,
        prepared.container, proxy.textContainer, prepared.container == proxy.textContainer,
        NSMinX(nodeRect), NSMinY(nodeRect), NSWidth(nodeRect), NSHeight(nodeRect),
        NSMinX(textRect), NSMinY(textRect), NSWidth(textRect), NSHeight(textRect),
        NSMinX(layoutRect), NSMinY(layoutRect), NSWidth(layoutRect), NSHeight(layoutRect),
        NSMinX(clipRect), NSMinY(clipRect), NSWidth(clipRect), NSHeight(clipRect),
        NSMinX(textureRect), NSMinY(textureRect), NSWidth(textureRect), NSHeight(textureRect));
}

static BOOL CjguiBuildAcceptedTextSelectionGeometry(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node,
    CjguiPreparedTextNodeLayout *prepared, NSTextView *proxy, NSRange selection,
    NSArray<NSValue *> **outRects, NSRect *outCaret, BOOL keepSourceCaret) {
    if (outRects) *outRects = @[];
    if (outCaret) *outCaret = NSZeroRect;
    if (!node || !proxy ||
        !CjguiComposableNodeHasGpuText(node.node.nodeKind))
        return CjguiSelectionGeometryReject(ctx, "node-layout-proxy-kind", (node ? 1 : 0) | (proxy ? 2 : 0) | ((node && CjguiComposableNodeHasGpuText(node.node.nodeKind)) ? 4 : 0), 7);
    NSString *nodeBody = node.value ?: @"";
    NSString *proxyBody = proxy.string ?: @"";
    if (![proxyBody isEqualToString:nodeBody]) {
        CjguiLogSelectionGeometryBodyMismatch(node, prepared, proxy);
        return CjguiSelectionGeometryReject(ctx, "proxy-body-mismatch", CjguiSelectionGeometryTextHash(proxyBody), CjguiSelectionGeometryTextHash(nodeBody));
    }
    if (!NSEqualRanges(proxy.selectedRange, selection) || proxy.hasMarkedText)
        return CjguiSelectionGeometryReject(ctx, "proxy-range-or-marked-text", (uint64_t)(uint32_t)proxy.selectedRange.location | ((uint64_t)(uint32_t)proxy.selectedRange.length << 32), (uint64_t)(uint32_t)selection.location | ((uint64_t)(uint32_t)selection.length << 32));
    if (selection.location == NSNotFound || selection.location > nodeBody.length ||
        NSMaxRange(selection) > nodeBody.length ||
        !NSEqualRanges(CjguiComposedSelection(nodeBody, selection.location, NSMaxRange(selection)), selection))
        return CjguiSelectionGeometryReject(ctx, "selection-invalid-or-not-composed", NSMaxRange(selection), nodeBody.length);

    NSRect nodeRect = CjguiComposableVisualNodeRect(node);
    NSRect nominalLocalTextRect = NSZeroRect;
    (void)CjguiComposableEmptyTextLayoutRect(node, &nominalLocalTextRect);
    NSRect textRect = NSOffsetRect(nominalLocalTextRect, NSMinX(nodeRect), NSMinY(nodeRect));
    NSRect visible = NSIntersectionRect(textRect, CjguiComposableVisualClipBounds(node));
    // A global accepted selection can target a fragment that is currently
    // fully outside the viewport. Its semantic body and installed proxy range
    // remain authoritative, while the accepted scene has no pixels to paint.
    // Prove that from the node's nominal text box and current clip before
    // consulting its optional/empty raster layout placeholder.
    // A candidate's real collapsed proxy still owes its source focus position
    // when its fragment is outside the viewport. Its completed private layout
    // proves that position; the GPU applies the clip when painting it.
    if (NSIsEmptyRect(visible) && !(keepSourceCaret && selection.length == 0)) return YES;

    if (!prepared || !prepared.storage || !prepared.layoutManager || !prepared.container)
        return CjguiSelectionGeometryReject(ctx, "layout-components-missing", (prepared ? 1 : 0) | (prepared.storage ? 2 : 0) | (prepared.layoutManager ? 4 : 0) | (prepared.container ? 8 : 0), 15);
    if (![prepared.storage.string isEqualToString:nodeBody]) {
        CjguiLogSelectionGeometryBodyMismatch(node, prepared, proxy);
        return CjguiSelectionGeometryReject(ctx, "layout-body-mismatch", CjguiSelectionGeometryTextHash(prepared.storage.string), CjguiSelectionGeometryTextHash(nodeBody));
    }
    if (!NSEqualRects(prepared.textRect, nominalLocalTextRect))
        return CjguiSelectionGeometryReject(ctx, "layout-text-rect-mismatch", 0, 1);
    if (prepared.layoutManager.firstUnlaidCharacterIndex < prepared.storage.length)
        return CjguiSelectionGeometryReject(ctx, "layout-not-full", prepared.layoutManager.firstUnlaidCharacterIndex, prepared.storage.length);

    BOOL alignToTextLine = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT;
    NSArray<NSValue *> *rects = @[];
    if (!NSIsEmptyRect(visible) && selection.length > 0) {
        CjguiSelectionPaintGeometry *geometry =
            CjguiPreparedSelectionPaintGeometry(prepared, selection, textRect, visible, alignToTextLine);
        if (!geometry) return CjguiSelectionGeometryReject(ctx, "selection-geometry-unresolved", 0, 1);
        rects = geometry.rects;
        if (rects.count == 0 && geometry.completion != CjguiSelectionPaintGeometryCompleteClippedEmpty)
            return CjguiSelectionGeometryReject(ctx, "selection-has-no-visible-geometry", rects.count, 1);
        if (rects.count > 1024) return CjguiSelectionGeometryReject(ctx, "selection-geometry-limit", rects.count, 1024);
    }

    NSRect caret = NSZeroRect;
    if (selection.length == 0 && (keepSourceCaret || !NSIsEmptyRect(visible))) {
        if (nodeBody.length == 0) {
            CGFloat lineHeight = MAX(1.0, prepared.defaultLineHeight);
            caret = NSMakeRect(NSMinX(textRect) + prepared.container.lineFragmentPadding,
                NSMinY(textRect) + 2.0, 1.5, MAX(1.0, lineHeight - 4.0));
        } else {
            NSLayoutManager *layout = prepared.layoutManager;
            NSTextContainer *container = prepared.container;
            NSUInteger location = selection.location;
            NSUInteger character = location >= nodeBody.length ? nodeBody.length - 1 : location;
            NSUInteger glyph = [layout glyphIndexForCharacterAtIndex:character];
            BOOL extraLine = location == nodeBody.length && layout.extraLineFragmentTextContainer == container &&
                !NSIsEmptyRect(layout.extraLineFragmentRect);
            NSRange lineGlyphs = NSMakeRange(0, 0);
            NSRect line = extraLine ? layout.extraLineFragmentRect :
                [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:&lineGlyphs];
            CGFloat x;
            if (extraLine) {
                x = NSMinX(layout.extraLineFragmentUsedRect);
            } else if (location < nodeBody.length) {
                x = [layout locationForGlyphAtIndex:glyph].x;
            } else if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
                x = CjguiMultilineTerminalInsertionX(layout, nodeBody.length, glyph, line);
            } else {
                x = NSMaxX([layout boundingRectForGlyphRange:NSMakeRange(glyph, 1) inTextContainer:container]);
            }
            NSRect paintLine = line;
            if (alignToTextLine && !extraLine) {
                paintLine = CjguiPreparedTextDecorationLine(prepared, lineGlyphs, line);
            } else {
                paintLine.origin.y += 2.0;
                paintLine.size.height = MAX(1.0, NSHeight(line) - 4.0);
            }
            caret = NSMakeRect(NSMinX(textRect) + x, NSMinY(textRect) + NSMinY(paintLine),
                1.5, MAX(1.0, NSHeight(paintLine)));
        }
        if (!keepSourceCaret) caret = NSIntersectionRect(caret, visible);
    }
    if (outRects) *outRects = [rects copy];
    if (outCaret) *outCaret = caret;
    const char *trace = getenv("CJGUI_TEXT_PREPARE_TRACE");
    if (trace && strcmp(trace, "1") == 0)
        fprintf(stderr, "CJGUI_SELECTION_GEOMETRY prepared node=%llu kind=%u full=%lu range=%lu:%lu rects=%lu caret=%.2f,%.2f,%.2f,%.2f\n",
            (unsigned long long)node.node.nodeId, node.node.nodeKind,
            (unsigned long)prepared.storage.length, (unsigned long)selection.location,
            (unsigned long)selection.length, (unsigned long)rects.count,
            caret.origin.x, caret.origin.y, caret.size.width, caret.size.height);
    return YES;
}

// A transfer-created geometry array is usable only while the exact accepted
// scene, body, proxy, owner acknowledgement, and installed selection receipt
// that produced it remain current. Stale tagged rectangles fail closed; the
// immutable owner declaration path remains independently available.
static BOOL CjguiCandidateSelectionGeometryMatches(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node) {
    CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
    return c && c.candidateSceneTransfer && c.candidateInstallReady &&
        ctx.selectionPaintPublishingScene==c.bSceneVersion && ctx.composableSceneVersion==c.bSceneVersion &&
        node.textSelectionTransferId==c.transferId && node.node.nodeId==c.bNodeId &&
        node.node.resourceId==c.bResourceId && node.node.nodeKind==c.bNodeKind &&
        node.node.projectionVersion==c.bProjectionVersion && [node.value isEqualToString:c.bBody] &&
        [c.preparedOverlay.inputProxy.string isEqualToString:c.bBody] &&
        NSEqualRanges(c.preparedOverlay.inputProxy.selectedRange,c.bSelection) &&
        !c.preparedOverlay.inputProxy.hasMarkedText;
}

static BOOL CjguiTransferSelectionGeometryReceiptMatches(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, CJGuiInternalComposableSceneNode *node) {
    if (!ctx || !overlay || !node) return NO;
    uint64_t geometryTransferId = node.textSelectionTransferId;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!geometryTransferId || geometryTransferId != overlay.installedSourceSelectionGeometryTransferId ||
        !basis || basis.selectionTransferId != geometryTransferId ||
        node.node.nodeId != basis.candidate.nodeId || node.node.resourceId != basis.candidate.resourceId ||
        ctx.destroyed || !ctx.view || !basis.active || basis.chainClosed || !basis.hasReceipt ||
        !basis.selectionTransferId || basis.candidate.nonce != basis.selectionTransferId ||
        basis.candidate.rendererSessionGeneration != ctx.sessionGeneration ||
        basis.candidate.bindingEpoch != ctx.ownedTextSessionBindingEpoch ||
        basis.candidate.nodeId != ctx.ownedTextSessionNodeId ||
        basis.candidate.resourceId != ctx.ownedTextSessionResourceId ||
        ctx.installedRangeObservedAckVersion != basis.candidate.ownerVersion ||
        ctx.installedRangeProxyGeneration != basis.proxyGeneration ||
        !overlay.inputProxy || basis.proxy != overlay.inputProxy ||
        overlay.installedRangeSelectionRevision != basis.selectionRevision ||
        !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) ||
        ctx.composableSceneVersion != basis.candidate.installedSceneVersion ||
        overlay.activeProjectionVersion != node.node.projectionVersion ||
        node.index >= ctx.view.composableNodes.count || ctx.view.composableNodes[node.index] != node ||
        !CjguiComposableNodeHasGpuText(node.node.nodeKind)) return NO;
    NSData *proxyBody = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding
                                                   allowLossyConversion:NO];
    NSData *nodeBody = [(node.value ?: @"") dataUsingEncoding:NSUTF8StringEncoding
                                             allowLossyConversion:NO];
    if (!proxyBody || !nodeBody || ![proxyBody isEqualToData:basis.sourceUtf8] ||
        ![nodeBody isEqualToData:basis.sourceUtf8] ||
        overlay.inputProxy.selectedRange.location != basis.actualSelectionStart16 ||
        NSMaxRange(overlay.inputProxy.selectedRange) != basis.actualSelectionEnd16) return NO;
    return YES;
}

static NSArray<NSValue *> *CjguiEffectiveTransferTextSelectionRects(
    CJGuiInternalSession *ctx, CJGuiInternalComposableSceneNode *node) {
    if (!node) return @[];
    if (!node.textSelectionTransferId) return node.textSelectionRects ?: @[];
    if (!CjguiCandidateSelectionGeometryMatches(ctx,node) &&
        !CjguiTransferSelectionGeometryReceiptMatches(ctx, ctx.composableSceneOverlay, node)) return @[];
    return node.textSelectionRects ?: @[];
}

static NSRect CjguiEffectiveTransferTextCaretRect(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node) {
    if (!node) return NSZeroRect;
    if (!node.textSelectionTransferId || node.textCaretIsDeclared) return node.textCaretRect;
    if (!CjguiCandidateSelectionGeometryMatches(ctx,node) &&
        !CjguiTransferSelectionGeometryReceiptMatches(ctx, ctx.composableSceneOverlay, node)) return NSZeroRect;
    return node.textCaretRect;
}

static BOOL CjguiSourceInstallCanRetainActualProxy(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, NSString *expected) {
    if (!ctx || !overlay || !expected) return NO;
    uint64_t expectedBytes=[expected lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (expectedBytes>65536u) return NO;
    NSData *actual=[overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!actual) return NO;
    if (actual.length<=65536u) return YES;
    CjguiInstalledRangeState *basis=ctx.installedRangeBasis;
    if (!basis || !basis.active || basis.chainClosed || ctx.installedRangeProvisional ||
        ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent ||
        ctx.installedRangeLocalTailSequence!=ctx.installedRangeObservedAckSequence ||
        !CjguiInstalledRangeBasisMatchesActual(ctx,overlay) ||
        ![actual isEqualToData:basis.sourceUtf8] ||
        basis.candidate.sourceEndByte<basis.candidate.sourceStartByte ||
        basis.candidate.sourceEndByte-basis.candidate.sourceStartByte!=actual.length ||
        actual.length>CJGUI_INSTALLED_RANGE_BYTE_CAPACITY ||
        ctx.installedRangeBytesUsed<actual.length ||
        ctx.installedRangeBytesUsed>CJGUI_INSTALLED_RANGE_BYTE_CAPACITY ||
        ctx.installedRangeBytesReserved>CJGUI_INSTALLED_RANGE_BYTE_CAPACITY-ctx.installedRangeBytesUsed)
        return NO;
    return YES;
}

static BOOL CjguiInstalledRangeScopeMatchesCurrent(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, CjguiInstalledRangeState *state) {
    return ctx && !ctx.destroyed && overlay && state && ctx.ownedTextSessionEnabled &&
        ctx.sessionGeneration == state.candidate.rendererSessionGeneration &&
        ctx.ownedTextSessionNodeId == state.candidate.nodeId &&
        ctx.ownedTextSessionResourceId == state.candidate.resourceId &&
        ctx.ownedTextSessionBindingEpoch == state.candidate.bindingEpoch &&
        (ctx.ownedTextSessionNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
         (state.selectionTransferId && ctx.ownedTextSessionNodeKind == state.proxyNodeKind)) &&
        overlay.activeNodeId == state.candidate.nodeId &&
        overlay.activeNodeResourceId == state.candidate.resourceId &&
        (overlay.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
         (state.selectionTransferId && overlay.activeNodeKind == state.proxyNodeKind));
}

static BOOL CjguiActualSourceCanOwnComposition(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay) {
    return overlay.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        overlay.activeNodeId == ctx.ownedTextSourceNodeId &&
        overlay.activeNodeResourceId == ctx.ownedTextSourceResourceId &&
        ctx.ownedTextSourceNodeKind == overlay.activeNodeKind &&
        !ctx.sourceHandoffInputBlocked && !ctx.installedRangeProvisional &&
        !ctx.installedRangeReservation && !ctx.claimedInstalledRangeIntent && !ctx.pumpedInstalledRangeIntent &&
        ctx.installedRangeLocalTailSequence == ctx.installedRangeObservedAckSequence &&
        CjguiInstalledRangeBasisIdentityMatchesActual(ctx, overlay);
}

static BOOL CjguiSourceCompositionMatchesActual(CJGuiInternalComposableInputProxy *proxy) {
    CJGuiInternalComposableSceneOverlay *overlay = proxy.composableOverlay;
    CJGuiInternalSession *ctx = overlay.session;
    return proxy.compositionSessionOwned && proxy.compositionSourceBasis &&
        proxy.compositionSourceBasis == ctx.installedRangeBasis && proxy == overlay.inputProxy &&
        proxy.compositionSessionNodeId == overlay.activeNodeId &&
        proxy.compositionSessionResourceId == overlay.activeNodeResourceId &&
        proxy.compositionSessionNodeKind == overlay.activeNodeKind &&
        proxy.compositionSessionEpoch == ctx.ownedTextSessionBindingEpoch &&
        CjguiActualSourceCanOwnComposition(ctx, overlay);
}

static void CjguiBeginSourceCompositionMutation(CJGuiInternalComposableInputProxy *proxy, NSRange range) {
    NSUInteger length = proxy.string.length;
    proxy.compositionSourceMutation = CjguiSourceCompositionMatchesActual(proxy) &&
        range.location <= length && range.length <= length - range.location;
    proxy.compositionSourceMutationRange = range;
}

static BOOL CjguiPendingSourceRestoreKeepsCompositionChoice(CJGuiInternalComposableInputProxy *proxy,
    NSRange replacement) {
    CJGuiInternalComposableSceneOverlay *overlay = proxy.composableOverlay;
    CJGuiInternalSession *ctx = overlay.session;
    CjguiSelectionTransferCapsule *choice = ctx.selectionTransferCapsule;
    // A source choice already painted by the same adapter can have an
    // outstanding publication of that exact choice. Its private preparation
    // cannot block the first marked character at the actual source.
    return choice && choice.transferId == ctx.selectionTransferId && choice.window == ctx.window &&
        choice.overlay == overlay && choice.proxy == proxy && ctx.window.isKeyWindow &&
        !choice.ownerHandoff && !choice.caretInputBranch && !choice.commandTextContext &&
        !choice.pointerSelectionDispatch && choice.aInstalledRangeBasis == ctx.installedRangeBasis &&
        choice.aProxyGeneration == ctx.installedRangeProxyGeneration &&
        choice.aSelectionRevision == overlay.installedRangeSelectionRevision &&
        choice.aOwnedTextSessionBindingEpoch == ctx.ownedTextSessionBindingEpoch &&
        choice.bNodeId == choice.aNodeId && choice.bResourceId == choice.aResourceId &&
        choice.bNodeKind == choice.aNodeKind &&
        NSEqualRanges(choice.aSelection, proxy.selectedRange) && NSEqualRanges(choice.bSelection, replacement) &&
        NSEqualRanges(proxy.selectedRange, replacement) && [choice.aBody.string isEqualToString:proxy.string] &&
        [choice.bBody isEqualToString:proxy.string] && CjguiActualSourceCanOwnComposition(ctx, overlay);
}

static void CjguiRetireInstalledRangeReservation(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *reservation) {
    if (!ctx || !reservation || ctx.installedRangeReservation != reservation) return;
    ctx.installedRangeBytesReserved = ctx.installedRangeBytesReserved >= reservation.chargedBytes
        ? ctx.installedRangeBytesReserved - reservation.chargedBytes : 0;
    ctx.installedRangeSlotsReserved = ctx.installedRangeSlotsReserved >= reservation.reservedSlots
        ? ctx.installedRangeSlotsReserved - reservation.reservedSlots : 0;
    ctx.installedRangeReservation = nil;
}

static BOOL CjguiEnqueueInstalledRangeInteraction(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *intent, BOOL ownedInvalid) {
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CjguiInternalInstalledRangeIntent c = intent.value;
    NSString *replacement = intent.replacement
        ? [[NSString alloc] initWithData:intent.replacement encoding:NSUTF8StringEncoding] : @"";
    CJGuiInternalQueuedInteraction *queued = [[CJGuiInternalQueuedInteraction alloc]
        initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED
        recordIndex:overlay.activeNodeIndex >= 0 ? (uint32_t)overlay.activeNodeIndex : 0
        selectionStart:intent.value.rangeStart16
        selectionEnd:intent.value.rangeStart16 + intent.value.rangeLength16
        formText:replacement ?: @"" nodeId:c.nodeId projectionVersion:c.installedSceneVersion
        resourceId:c.resourceId nodeKind:overlay.activeNodeKind];
    if (!queued || ctx.pendingInteractions.count >= kCjguiPendingInteractionCapacity) return NO;
    queued.bindingEpoch = c.bindingEpoch;
    queued.installedRangeNonce = c.nonce;
    queued.installedRangeOwnedInvalid = ownedInvalid;
    if (!ownedInvalid) queued.installedRangeIntent = intent;
    queued.inputProductionInvocation=ctx.callbackProductionInvocation;
    [ctx.pendingInteractions addObject:queued];
    CjguiOwnerPumpTicketNoteWork(ctx);
    return YES;
}

static BOOL CjguiInstalledRangeAckHasLaterTargetTextInput(CJGuiInternalSession *ctx,
    CjguiInternalInstalledRangeIntent intent) {
    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
        if (queued.nodeId != intent.nodeId || queued.resourceId != intent.resourceId) continue;
        if (queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
            queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
            queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION) return YES;
    }
    return NO;
}

static void CjguiSettleInstalledRangeLocalEditForAck(CJGuiInternalSession *ctx,
    CjguiInstalledRangeIntentState *state, CjguiInternalInstalledRangeIntent intent) {
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!overlay || !state || !state.localEditRecorded ||
        state.localEditGeneration == 0 || state.localEditProxy != overlay.inputProxy ||
        state.localEditBindingEpoch != intent.bindingEpoch ||
        state.localEditNodeId != intent.nodeId || state.localEditResourceId != intent.resourceId ||
        state.localEditNodeKind != overlay.activeNodeKind ||
        overlay.activeLocalEditGeneration != state.localEditGeneration ||
        overlay.activeLocalEditSettledGeneration == state.localEditGeneration ||
        overlay.activeLocalEditProxy != state.localEditProxy ||
        overlay.activeLocalEditBindingEpoch != state.localEditBindingEpoch ||
        overlay.activeLocalEditNodeId != state.localEditNodeId ||
        overlay.activeLocalEditResourceId != state.localEditResourceId ||
        overlay.activeLocalEditNodeKind != state.localEditNodeKind ||
        ctx.installedRangeLocalTailSequence != intent.seq ||
        ctx.installedRangeReservation || overlay.inputProxy.hasMarkedText ||
        overlay.compositionTerminalInFlight || overlay.activeTextRangeEditPending ||
        overlay.activeTextFallbackHasPendingEdit || CjguiInstalledRangeAckHasLaterTargetTextInput(ctx, intent))
        return;
    NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!actual || ![actual isEqualToData:state.postBody]) return;
    // Selection is a separate owner ticket. A later caret/selection change does
    // not revoke this body's exact ACK and must not make its generation immortal.
    overlay.activeLocalEditSettledGeneration = state.localEditGeneration;
    CjguiScheduleAcceptedTextPaintWake(ctx);
}

static BOOL CjguiReserveInstalledRangeEdit(CJGuiInternalComposableSceneOverlay *overlay,
    NSRange range, NSString *replacementText) {
    CJGuiInternalSession *ctx = overlay.session;
    // Named attribution for the CAPTURE decision: if no reservation is made, the text change reaches
    // the Cangjie seam unclaimed and is refused as `installed_range_sideband_invalid`, which is the
    // keystroke-after-an-external-write failure. `CjguiInstalledRangeBasisMatchesActual` was verified
    // all-true at that moment, so the cause is one of these other conditions.
    if (getenv("CJGUI_INSTALLED_RANGE_TRACE")) {
        BOOL basisOk = CjguiInstalledRangeBasisMatchesActual(ctx, overlay);
        fprintf(stderr, "CJGUI_RESERVE_GATE basisOk=%d deltaEnabled=%d provisional=%d installActive=%d seqMax=%d\n",
            basisOk?1:0, (ctx&&ctx.rangeTextEditDeltaDeliveryEnabled)?1:0,
            (ctx&&ctx.installedRangeProvisional)?1:0, overlay?((overlay.sourceSelectionInstallActive)?1:0):-1,
            (ctx&&ctx.installedRangeNextSequence==UINT64_MAX)?1:0);
        fflush(stderr);
    }
    if (!CjguiInstalledRangeBasisMatchesActual(ctx, overlay) || !ctx.rangeTextEditDeltaDeliveryEnabled ||
        ctx.installedRangeProvisional || overlay.sourceSelectionInstallActive ||
        ctx.installedRangeNextSequence == UINT64_MAX) return NO;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    NSString *preString = overlay.inputProxy.string ?: @"";
    if (range.location > preString.length || NSMaxRange(range) > preString.length ||
        !NSEqualRanges(CjguiComposedSelection(preString, range.location, NSMaxRange(range)), range)) return NO;
    NSString *replacement = replacementText ?: @"";
    NSMutableString *postString = [preString mutableCopy];
    [postString replaceCharactersInRange:range withString:replacement];
    NSData *pre = [preString dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSData *insert = [replacement dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSData *post = [postString dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (!pre || !insert || !post) return NO;
    uint64_t total = pre.length + insert.length + post.length;
    if (total > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY / 3u) return NO;
    uint64_t charged = total * 3u;
    if (ctx.installedRangeBytesUsed > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - charged ||
        ctx.installedRangeBytesReserved > CJGUI_INSTALLED_RANGE_BYTE_CAPACITY - charged - ctx.installedRangeBytesUsed ||
        CjguiPendingInteractionOccupancy(ctx) + CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS >
            kCjguiPendingInteractionCapacity) return NO;
    if (ctx.installedRangeReservation)
        CjguiRetireInstalledRangeReservation(ctx, ctx.installedRangeReservation);
    CjguiInstalledRangeIntentState *state = [CjguiInstalledRangeIntentState new];
    if (!state) return NO;
    state.caretInputBranch = ctx.materializingAfterCaretBranch;
    CjguiOriginalCommandKey *producer=ctx.interpretingOriginalCommandKey;
    if(producer.phase==1 && ctx.callbackProductionInvocation &&
        ctx.callbackProductionInvocation==ctx.materializationInvocation && producer.branch==state.caretInputBranch &&
        [producer.branch.result.body isEqualToData:pre]) {
        state.custodyProducer=producer;state.custodySource=producer.branch.result;
    }

    CjguiInternalInstalledRangeIntent value = {0};
    value.nonce = basis.candidate.nonce;
    if (basis.selectionTransferId) value.flags |= 2u; // owner choice required; prohibit legacy range mapping
    value.rendererSessionGeneration = basis.candidate.rendererSessionGeneration;
    value.windowInstanceToken = basis.candidate.windowInstanceToken;
    value.bindingEpoch = basis.candidate.bindingEpoch;
    value.contextEpoch = basis.candidate.contextEpoch;
    value.mirrorRevision = basis.candidate.mirrorRevision;
    value.ownerVersion = basis.candidate.ownerVersion;
    value.installedSceneVersion = basis.candidate.installedSceneVersion;
    value.nodeId = basis.candidate.nodeId;
    value.resourceId = basis.candidate.resourceId;
    value.sourceStartByte = basis.candidate.sourceStartByte;
    value.sourceEndByte = basis.candidate.sourceEndByte;
    value.proxyGeneration = basis.proxyGeneration;
    value.selectionRevision = overlay.installedRangeSelectionRevision;
    value.seq = ++ctx.installedRangeNextSequence;
    value.previousSeq = ctx.installedRangeLocalTailSequence;
    value.observedAckSeq = ctx.installedRangeObservedAckSequence;
    value.observedAckVersion = ctx.installedRangeObservedAckVersion;
    if (ctx.installedWholeChoiceNonce &&
        ctx.installedWholeChoiceRevision == overlay.installedRangeSelectionRevision &&
        ctx.installedWholeChoicePrevious == ctx.installedRangeLocalTailSequence &&
        range.location == 0 && range.length == preString.length) {
        value.wholeChoiceNonce = ctx.installedWholeChoiceNonce;
        value.wholeChoicePreviousSeq = ctx.installedWholeChoicePrevious;
    }
    value.rangeStart16 = (uint32_t)range.location;
    value.rangeLength16 = (uint32_t)range.length;
    NSRange actualSelection = overlay.inputProxy.selectedRange;
    if (actualSelection.location == NSNotFound || NSMaxRange(actualSelection) > preString.length ||
        actualSelection.location > UINT32_MAX || NSMaxRange(actualSelection) > UINT32_MAX) return NO;
    value.selectionStart16 = (uint32_t)actualSelection.location;
    value.selectionEnd16 = (uint32_t)NSMaxRange(actualSelection);
    value.preBodyUtf8Length = (uint32_t)pre.length;
    value.replacementUtf8Length = (uint32_t)insert.length;
    value.postBodyUtf8Length = (uint32_t)post.length;
    state.value = value;
    state.preBody = pre; state.replacement = insert; state.postBody = post;
    state.chargedBytes = charged;
    state.reservedSlots = CJGUI_INSTALLED_RANGE_RESERVED_FIFO_SLOTS;
    ctx.installedRangeBytesReserved += charged;
    ctx.installedRangeSlotsReserved += state.reservedSlots;
    ctx.installedRangeReservation = state;
    return YES;
}

static BOOL CjguiCompleteInstalledRangeReservation(CJGuiInternalComposableSceneOverlay *overlay) {
    CJGuiInternalSession *ctx = overlay.session;
    CjguiInstalledRangeIntentState *state = ctx.installedRangeReservation;
    if (!state) return NO;
    uint64_t reservedBytes = state.chargedBytes;
    NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    if (overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight) {
        // A composition is represented only by its kind-52 lifecycle. The
        // ordinary shouldChange reservation must not leak a second kind-51.
        if (ctx.installedRangeBasis) ctx.installedRangeBasis.chainClosed = YES;
        CjguiRetireInstalledRangeReservation(ctx, state);
        overlay.installedRangeSuppressSelectionPending = YES;
        dispatch_async(dispatch_get_main_queue(), ^{ overlay.installedRangeSuppressSelectionPending = NO; });
        return YES;
    }
    if (actual && [actual isEqualToData:state.preBody] && !state.value.wholeChoiceNonce) {
        CjguiRetireInstalledRangeReservation(ctx, state);
        return YES;
    }
    // `textDidChange` can run after a projection removed the target from the
    // visible node array. The reservation still names the real proxy mutation,
    // so record its generation here, before the later legacy active-node lookup.
    if (!overlay.applyingProjection && state.value.seq != 0) {
        [overlay recordActiveLocalEdit];
        state.localEditProxy = overlay.inputProxy;
        state.localEditGeneration = overlay.activeLocalEditGeneration;
        state.localEditBindingEpoch = state.value.bindingEpoch;
        state.localEditNodeId = state.value.nodeId;
        state.localEditResourceId = state.value.resourceId;
        state.localEditNodeKind = overlay.activeNodeKind;
        state.localEditRecorded = YES;
    }
    BOOL exact = CjguiInstalledRangeBasisMatchesActual(ctx, overlay) && actual &&
        [actual isEqualToData:state.postBody] && !overlay.inputProxy.hasMarkedText &&
        !overlay.compositionTerminalInFlight && !overlay.applyingProjection;
    if (exact) {
        if (!CjguiEnqueueInstalledRangeInteraction(ctx, state, NO)) exact = NO;
    }
    if (!exact) {
        if (ctx.installedRangeBasis) ctx.installedRangeBasis.chainClosed = YES;
        CjguiInternalInstalledRangeIntent invalidValue = state.value;
        invalidValue.flags |= 1u;
        state.value = invalidValue;
        state.preBody = [NSData data]; state.replacement = [NSData data]; state.postBody = [NSData data];
        invalidValue.preBodyUtf8Length = 0; invalidValue.replacementUtf8Length = 0;
        invalidValue.postBodyUtf8Length = 0; state.value = invalidValue;
        state.chargedBytes = 0; state.settled = YES;
        // The slot was reserved before AppKit mutated storage. This marker
        // keeps an unprovable owned kind-51 from entering the legacy route.
        (void)CjguiEnqueueInstalledRangeInteraction(ctx, state, YES);
    } else {
        ctx.installedRangeBytesUsed += state.chargedBytes;
        ctx.installedRangeLocalTailSequence = state.value.seq;
    }
    if (state.value.wholeChoiceNonce == ctx.installedWholeChoiceNonce)
        ctx.installedWholeChoiceNonce = 0;
    uint32_t slots = state.reservedSlots;
    ctx.installedRangeBytesReserved = ctx.installedRangeBytesReserved >= reservedBytes
        ? ctx.installedRangeBytesReserved - reservedBytes : 0;
    ctx.installedRangeSlotsReserved = ctx.installedRangeSlotsReserved >= slots
        ? ctx.installedRangeSlotsReserved - slots : 0;
    ctx.installedRangeReservation = nil;
    CjguiCancelSourceProxyPreparation(ctx);
    overlay.installedRangeSuppressSelectionPending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        overlay.installedRangeSuppressSelectionPending = NO;
    });
    return YES;
}

static void CjguiExpireUncompletedInstalledRangeReservation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneOverlay *overlay, CjguiInstalledRangeIntentState *state) {
    if (!ctx || !overlay || !state || ctx.installedRangeReservation != state) return;
    NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    BOOL mutated = !actual || ![actual isEqualToData:state.preBody];
    if (mutated) {
        if (ctx.installedRangeBasis) ctx.installedRangeBasis.chainClosed = YES;
        CjguiRetireInstalledRangeReservation(ctx, state);
        state.chargedBytes = 0;
        state.preBody = [NSData data]; state.replacement = [NSData data]; state.postBody = [NSData data];
        CjguiInternalInstalledRangeIntent invalidValue = state.value;
        invalidValue.flags |= 1u;
        invalidValue.preBodyUtf8Length = 0; invalidValue.replacementUtf8Length = 0;
        invalidValue.postBodyUtf8Length = 0;
        state.value = invalidValue;
        (void)CjguiEnqueueInstalledRangeInteraction(ctx, state, YES);
    } else {
        CjguiRetireInstalledRangeReservation(ctx, state);
    }
}

static void CjguiCancelInstalledRangeCandidateForInput(CJGuiInternalSession *ctx) {
    CjguiInstalledRangeState *candidate = ctx.installedRangeCandidate;
    if (!candidate) return;
    uint64_t bytes = CjguiInstalledRangeStateBytes(candidate);
    ctx.installedRangeBytesUsed = ctx.installedRangeBytesUsed >= bytes
        ? ctx.installedRangeBytesUsed - bytes : 0;
    ctx.installedRangeCandidate = nil;
    // An edit against the still-installed old adapter invalidates only the
    // pending source candidate. Keep the active basis and its FIFO identity.
    if (ctx.installedRangeBasis) CjguiMarkInstalledRangeSourceParked(ctx, NO);
}


// The focused input's staged static candidate is never drawn this turn: the
// active TextKit refresh that the same commit triggers owns the visible body.
// Only a real text input is continued by that refresh. A focused tab title or
// button has no caret, selection or marked text, so its static candidate must
// still rasterize here — skipping it left a same-commit label or textColor
// change rendering the previous texture.
static BOOL CjguiStagedNodeIsFocusedInput(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node) {
    if (!ctx || !node) return NO;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!overlay || !CjguiComposableNodeIsTextInput(overlay.activeNodeKind)) return NO;
    if (overlay.sourceInputParked) return NO;
    // E's static candidate must not depend on installing a different live
    // body during projection admission. Its own graph is prepared instead.
    if (CjguiSourceInstallPending(ctx) &&
        node.node.nodeId == ctx.ownedTextSessionNodeId &&
        node.node.resourceId == ctx.ownedTextSessionResourceId &&
        node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        !node.node.preservesActiveLocalText &&
        (![node.value isEqualToString:overlay.inputProxy.string ?: @""] ||
         ![(node.styleRunsSignature ?: @"") isEqualToString:overlay.activeTextRunsSignature ?: @""]))
        return NO;
    return node.node.nodeId == overlay.activeNodeId &&
        node.node.resourceId == overlay.activeNodeResourceId &&
        node.node.nodeKind == overlay.activeNodeKind;
}

// Opt-in, one private test field, change-only and capped. This correlates the
// existing commit/overlay/active/encode seams without introducing a UI state.
static void CjguiTraceSingleLinePlacement(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, unsigned phase) {
    if (!getenv("CJGUI_SINGLE_LINE_PLACEMENT_TRACE") || !ctx || !node || phase>3 ||
        ![node.semanticId isEqualToString:@"field-label"]) return;
    CJGuiInternalComposableSceneOverlay *o=ctx.composableSceneOverlay;
    CJGuiInternalComposableSceneNode *cn=nil,*vn=nil,*on=nil;
    for(CJGuiInternalComposableSceneNode *n in ctx.composableNodes)if(n.node.nodeId==node.node.nodeId){cn=n;break;}
    for(CJGuiInternalComposableSceneNode *n in ctx.view.composableNodes)if(n.node.nodeId==node.node.nodeId){vn=n;break;}
    for(CJGuiInternalComposableSceneNode *n in o.nodes)if(n.node.nodeId==node.node.nodeId){on=n;break;}
    CGFloat scale=MAX(1.0,[ctx.view currentBackingScale]);
    NSString *proxy=o.inputProxy.string ?: @"",*body=node.value ?: @"";
    NSString *display=CjguiComposableGpuTextValueWithActiveValue(node,proxy);
    NSRect coverage=CjguiComposableTextTextureRectForNodeWithText(node,display);
    uint64_t bytes=0;NSArray *tiles=CjguiPlanComposableTextTiles(coverage,CjguiComposableTextNodeLayoutRect(node),scale,&bytes);
    NSString *key=CjguiComposableTextTextureKey(node,scale,scale,display,coverage);
    BOOL covered=CjguiComposableTextTilesAlreadyCovered(node,key,tiles,scale);
    id texture=node.textTexture ?: node.textTileTextures.firstObject;
    NSString *placement=[NSString stringWithFormat:@"rect=%.1f,%.1f,%.1f,%.1f translate=%.2f,%.2f clip=%.1f,%.1f,%.1f,%.1f alpha=%.2f texture=%p texRect=%@ origin=%@ covered=%d proxy=%@ body=%@ active=%llu failed=%d",
        (double)node.node.x,(double)node.node.y,(double)node.node.width,(double)node.node.height,
        (double)node.geometry.translateX,(double)node.geometry.translateY,
        (double)node.node.clipX,(double)node.node.clipY,(double)node.node.clipWidth,(double)node.node.clipHeight,
        (double)node.node.textAlpha,(__bridge void *)texture,
        NSStringFromRect(node.textTextureRect),NSStringFromPoint(node.textTileLayoutOrigin),covered,
        [proxy substringToIndex:MIN(80,proxy.length)],[body substringToIndex:MIN(80,body.length)],
        (unsigned long long)o.activeNodeId,o.activeTextTexturePreparationFailed];
    NSString *facts=[NSString stringWithFormat:@"scene=%llu node=%llu object=%p ctx=%p view=%p overlay=%p activeScene=%llu %@",
        (unsigned long long)node.node.projectionVersion,(unsigned long long)node.node.nodeId,
        (__bridge void *)node,(__bridge void *)cn,(__bridge void *)vn,(__bridge void *)on,
        (unsigned long long)o.activeProjectionVersion,placement];
    static _Atomic(uint64_t) previous[4];static _Atomic(uint32_t) count;
    // Scene/object replacement alone is not a new placement. Keep the trace
    // available for the final resize/scroll rather than spending it on idle ACKs.
    uint64_t signature=(uint64_t)placement.hash;
    if(atomic_exchange_explicit(&previous[phase],signature,memory_order_relaxed)==signature)return;
    if(atomic_fetch_add_explicit(&count,1,memory_order_relaxed)>=512)return;
    fprintf(stderr,"CJGUI_SINGLE_LINE_PLACEMENT phase=%u %s\n",phase,facts.UTF8String);
}

// Resolve the CURRENT scene index of one node identity. The composition
// snapshot stores identity, never an index: a reconfigured scene may reorder
// nodes, and a stale index would silently address a different control.
static NSInteger CjguiIndexOfComposableNodeIdentity(CJGuiInternalComposableSceneOverlay *overlay,
                                                    uint64_t nodeId, int64_t resourceId,
                                                    uint32_t nodeKind) {
    if (!overlay || nodeId == 0) return NSNotFound;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.node.nodeId == nodeId && node.node.resourceId == resourceId &&
            node.node.nodeKind == nodeKind) {
            return node.index;
        }
    }
    return NSNotFound;
}

static void CjguiRecordSourceCompositionCommit(CJGuiInternalComposableInputProxy *proxy,
    CJGuiInternalQueuedInteraction *terminal) {
    CJGuiInternalComposableSceneOverlay *o=proxy.composableOverlay;
    CJGuiInternalSession *ctx=o.session;
    CjguiCaretInputSnapshot *a=proxy.compositionSourceBefore;
    if(!terminal || !a || proxy.compositionSourceChoiceEpoch!=ctx.sourceCompositionChoiceEpoch ||
        !CjguiSourceCompositionMatchesActual(proxy) || proxy.hasMarkedText || o.compositionTerminalInFlight ||
        !ctx.window.isKeyWindow || a.candidate.nonce!=ctx.selectionReceiptTransferId ||
        a.acceptedVersion!=ctx.selectionReceiptOwnerVersion || ctx.selectionReceiptOwnerRevision<0 ||
        terminal.nodeId!=a.candidate.nodeId || terminal.resourceId!=a.candidate.resourceId ||
        terminal.nodeKind!=a.nodeKind || terminal.bindingEpoch!=a.candidate.bindingEpoch)return;
    NSString *base=proxy.compositionBaseString;
    NSString *insert=terminal.formText;
    NSString *actual=proxy.string;
    NSRange chosen=a.selection;
    NSRange post=proxy.selectedRange;
    if(!base || chosen.location>base.length || chosen.length>base.length-chosen.location ||
        !NSEqualRanges(post,NSMakeRange(chosen.location+insert.length,0)) ||
        ![[base stringByReplacingCharactersInRange:chosen withString:insert] isEqualToString:actual])return;
    uint64_t charge=a.body.length+[actual lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge)return;
    CjguiOriginalCommandKey *producer=ctx.interpretingOriginalCommandKey;
    if(producer.phase!=1 || !terminal.inputProductionInvocation ||
        terminal.inputProductionInvocation!=ctx.materializationInvocation)producer=nil;
    CjguiSourceCompositionCommit *old=ctx.sourceCompositionContinuation;
    if(old && (!producer || producer.sourceCompositionCommit!=old)) {
        if(old.handoff.valid && !old.handoff.completed)return;
        CjguiRetireSourceCompositionCommit(ctx,old,"source_composition_new_terminal");
    }
    CjguiSourceCompositionCommit *commit=[CjguiSourceCompositionCommit new];
    commit.terminal=terminal;commit.producer=producer;commit.host=o.inputHost;commit.window=ctx.window;
    commit.before=a;commit.postBody=actual;commit.postSelection=post;
    commit.composition=terminal.compositionId;commit.choiceEpoch=ctx.sourceCompositionChoiceEpoch;
    commit.receiptOwnerRevision=ctx.selectionReceiptOwnerRevision;
    commit.receiptNativeRevision=ctx.selectionReceiptNativeRevision;
    commit.postNativeRevision=o.installedRangeSelectionRevision;commit.chargedBytes=charge;commit.valid=YES;
    terminal.sourceCompositionCommit=commit;ctx.sourceCompositionContinuation=commit;
    ctx.retainedAfterCaretInputBytes+=charge;
    if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
        "CJGUI_SOURCE_COMPOSITION_CUSTODY phase=terminal id=%llu transfer=%llu binding=%llu local=%lu:%lu post=%lu:%lu mono_ns=%llu\n",
        (unsigned long long)commit.composition,(unsigned long long)a.candidate.nonce,
        (unsigned long long)a.candidate.bindingEpoch,(unsigned long)chosen.location,(unsigned long)NSMaxRange(chosen),
        (unsigned long)post.location,(unsigned long)NSMaxRange(post),(unsigned long long)CjguiOwnerTraceNanoseconds());
}

// Emit one phase of the composition this proxy currently tracks. Ranges are
// forwarded in the proxy's own UTF-16 coordinates; NSNotFound is converted
// explicitly (never through NSUInteger overflow). A missing node identity means
// the intent has no target left and must not be re-addressed by index.
static BOOL CjguiEmitProxyCompositionPhase(CJGuiInternalComposableInputProxy *proxy, uint32_t phase,
                                           NSString *text, NSRange inner, NSRange replacement,
                                           NSRange marked) {
    CJGuiInternalComposableSceneOverlay *overlay = proxy.composableOverlay;
    CJGuiInternalSession *session = overlay.session;
    if (!session) return NO;
    NSInteger nodeIndex = CjguiIndexOfComposableNodeIdentity(overlay, proxy.compositionSessionNodeId,
                                                             proxy.compositionSessionResourceId,
                                                             proxy.compositionSessionNodeKind);
    if (nodeIndex == NSNotFound || nodeIndex < 0) return NO;
    CJGuiInternalQueuedInteraction *terminal=CjguiEnqueueCompositionPhase(session, phase, (uint32_t)nodeIndex, text, inner,
        replacement.location == NSNotFound ? -1 : (int64_t)replacement.location,
        replacement.location == NSNotFound ? 0 : (int64_t)replacement.length,
        marked.location == NSNotFound ? -1 : (int64_t)marked.location,
        marked.location == NSNotFound ? 0 : (int64_t)marked.length,
        proxy.compositionSessionId, proxy.compositionSessionEpoch);
    if(phase==CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT) {
        CjguiRecordSourceCompositionCommit(proxy,terminal);
        CjguiPointerPresentationEpisode *old=session.pointerPresentationEpisode;
        CjguiPointerTerminalCustody *t=old ? old.pointer : session.pointerTerminalCustody;
        CjguiCaretInputSnapshot *source=t.markedSource;
        BOOL fromMove=terminal && terminal.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
            t && t.window==session.window && t.generation==session.sessionGeneration &&
            t.markedMove && t.markedMoveSequence==t.markedMove.pointerStreamLastSequence &&
            t.markedCompositionId==terminal.compositionId && t.markedHost==overlay.inputHost &&
            source && source.proxy==proxy && source.candidate.bindingEpoch==terminal.bindingEpoch &&
            source.candidate.nodeId==terminal.nodeId && source.candidate.resourceId==terminal.resourceId &&
            source.nodeKind==terminal.nodeKind;
        CjguiPresentationCompositionSource *direct=fromMove ? nil :
            CjguiDirectPresentationSourceForTerminal(session,proxy,terminal);
        if((fromMove || direct) && (!old || old.presentationReady || old.presentationRefused)) {
            CjguiPointerPresentationEpisode *episode=[CjguiPointerPresentationEpisode new];
            episode.pointer=fromMove ? t : nil;episode.directSource=direct;
            episode.presentationTerminal=terminal;
            if(direct)source=direct.selection;
            episode.presentationWindow=source.candidate.windowInstanceToken;
            session.pointerPresentationEpisode=episode;
            if(direct && getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
                "CJGUI_POINTER_PRESENTATION_CUSTODY phase=terminal origin=installed_text composition=%llu transfer=%llu version=%lld mono_ns=%llu\n",
                (unsigned long long)terminal.compositionId,(unsigned long long)source.candidate.nonce,
                (long long)source.acceptedVersion,(unsigned long long)CjguiOwnerTraceNanoseconds());
        }
    }
    return terminal!=nil;
}

// Opt-in scalar input observations, bounded per process. They never fetch an
// event, mutate a window/press, request a frame, or claim physical display time.
static void CjguiTraceWindowInputGeometry(CJGuiInternalSession *session, const char *phase, NSEvent *event) {
    if (!session || getenv("CJGUI_TRACE_POINTER_GEOMETRY") == NULL) return;
    static uint32_t count = 0, skippedCount = 0;
    if (strcmp(phase, "owner_skip") == 0) {
        if (skippedCount >= 64) return;
        skippedCount += 1;
    }
    if (count >= 512) return;
    count += 1;
    NSRect frame = session.window.frame;
    BOOL mouseEvent = event && (event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeLeftMouseUp ||
        event.type == NSEventTypeLeftMouseDragged || event.type == NSEventTypeMouseMoved ||
        event.type == NSEventTypeRightMouseDown || event.type == NSEventTypeRightMouseUp ||
        event.type == NSEventTypeRightMouseDragged || event.type == NSEventTypeOtherMouseDown ||
        event.type == NSEventTypeOtherMouseUp || event.type == NSEventTypeOtherMouseDragged);
    NSPoint point = mouseEvent ? event.locationInWindow : NSZeroPoint;
    NSPoint actualPoint = session.window.mouseLocationOutsideOfEventStream;
    NSPoint globalPoint = NSEvent.mouseLocation;
    NSString *runloopMode = NSRunLoop.currentRunLoop.currentMode;
    fprintf(stderr, "CJGUI_POINTER_GEOMETRY mono_ns=%llu sample=%u phase=%s session=%llu scene=%llu resize=%llu "
        "in_live=%d view_live=%d type=%lu pressed=%llu sequence=%llu pending=%lu "
        "point_window=%.3f,%.3f frame_cocoa=%.3f,%.3f,%.3f,%.3f "
        "event_window=%ld target_window=%ld event_number=%ld click_count=%ld pressure=%.3f "
        "buttons=%llu actual_window=%.3f,%.3f actual_global_cocoa=%.3f,%.3f runloop=%s\n",
        (unsigned long long)CjguiOwnerTraceNanoseconds(), count, phase, (unsigned long long)session.rendererSessionToken,
        (unsigned long long)session.composableSceneVersion, (unsigned long long)session.resizeVersion,
        session.window.inLiveResize ? 1 : 0, session.view.inLiveResize ? 1 : 0,
        (unsigned long)(event ? event.type : 0),
        (unsigned long long)session.composableSceneOverlay.pressedNodeId,
        (unsigned long long)session.composableSceneOverlay.pressedSequence,
        (unsigned long)session.pendingInteractions.count, point.x, point.y,
        frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
        (long)(event ? event.windowNumber : 0), (long)session.window.windowNumber,
        (long)(mouseEvent ? event.eventNumber : 0), (long)(mouseEvent ? event.clickCount : 0),
        mouseEvent ? event.pressure : 0.0, (unsigned long long)NSEvent.pressedMouseButtons,
        actualPoint.x, actualPoint.y, globalPoint.x, globalPoint.y,
        runloopMode ? runloopMode.UTF8String : "none");
}

static NSDictionary *CjguiCapturePrivateFields(id object, NSArray<NSString *> *keys);
static void CjguiRestorePrivateFields(id object, NSDictionary *values);
static NSArray<NSString *> *CjguiSourceProxyOverlayKeys(void);

enum { kCjguiSelectionTransferRetainedInputCapacity = 64,
       kCjguiSelectionTransferRetainedInputByteCapacity = 4 * 1024 * 1024 };

static NSInteger CjguiSelectionTransferFindNodeIndex(CJGuiInternalComposableSceneOverlay *overlay,
    uint64_t nodeId, uint64_t projectionVersion, int64_t resourceId, uint32_t nodeKind) {
    if (!overlay || !nodeId) return NSNotFound;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.node.nodeId == nodeId && node.node.projectionVersion == projectionVersion &&
            node.node.resourceId == resourceId && node.node.nodeKind == nodeKind) return (NSInteger)node.index;
    }
    return NSNotFound;
}

#include "cjgui_macos_selection_transfer_capture.inc"

// This older record proves the local input proxy only. In particular an
// offscreen proxy says nothing about cross-fragment declared backgrounds.
static void CjguiTraceSelectionDrawEncodedIfMatching(CJGuiInternalSession *ctx,
    CJGuiInternalMetalView *view, uint64_t frameIndex) {
    if (!ctx || !view || !CjguiOwnerPhaseTraceEnabled() || !ctx.selectionTraceTransferId ||
        ctx.selectionTraceDrawEncoded || ctx.sessionGeneration != ctx.selectionTraceSessionGeneration ||
        ctx.composableSceneVersion != ctx.selectionTraceSceneVersion ||
        ctx.ownedTextSessionBindingEpoch != ctx.selectionTraceBindingEpoch ||
        ctx.installedRangeProxyGeneration != ctx.selectionTraceProxyGeneration) return;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
    if (!overlay || !basis || overlay.installedRangeSelectionRevision != ctx.selectionTraceSelectionRevision ||
        !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) || !overlay.inputProxy) return;
    NSRange actualSelection = overlay.inputProxy.selectedRange;
    if (actualSelection.location != ctx.selectionTraceStart16 ||
        NSMaxRange(actualSelection) != ctx.selectionTraceEnd16) return;

    CJGuiInternalComposableSceneNode *matched = nil;
    for (CJGuiInternalComposableSceneNode *candidate in view.composableNodes) {
        CjguiInternalRendererComposableNode raw = candidate.node;
        if (raw.nodeId == ctx.selectionTraceNodeId && raw.resourceId == ctx.selectionTraceResourceId &&
            raw.projectionVersion == ctx.selectionTraceProjectionVersion) {
            matched = candidate;
            break;
        }
    }
    if (!matched || matched.node.projectionVersion != ctx.composableSceneVersion) return;
    NSString *value = matched.value ?: @"";
    const char *valueUtf8 = value.UTF8String;
    NSUInteger valueLength = [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (valueLength != basis.sourceUtf8.length ||
        (valueLength && (!valueUtf8 || memcmp(valueUtf8, basis.sourceUtf8.bytes, valueLength) != 0))) return;

    NSRect selectionBounds = NSZeroRect;
    NSArray<NSValue *> *selectionRects = CjguiEffectiveTransferTextSelectionRects(ctx, matched);
    for (NSValue *valueRect in selectionRects) {
        NSRect rect = valueRect.rectValue;
        if (NSIsEmptyRect(rect)) continue;
        selectionBounds = NSIsEmptyRect(selectionBounds) ? rect : NSUnionRect(selectionBounds, rect);
    }
    NSRect caret = CjguiEffectiveTransferTextCaretRect(ctx, matched);
    uint64_t transferId = ctx.selectionTraceTransferId;
    uint64_t ownerTurn = ctx.selectionTraceOwnerTurn;
    uint64_t sceneVersion = ctx.selectionTraceSceneVersion;
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_DRAW_ENCODED, frameIndex);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_FRAME_INDEX, frameIndex);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_DRAW_OWNER_TURN,
        CjguiOwnerTraceCurrentTurn());
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_BINDING_EPOCH, ctx.selectionTraceBindingEpoch);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_NODE_ID, ctx.selectionTraceNodeId);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RESOURCE_ID, (uint64_t)ctx.selectionTraceResourceId);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_PROJECTION_VERSION, ctx.selectionTraceProjectionVersion);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_PROXY_GENERATION, ctx.selectionTraceProxyGeneration);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_REVISION, ctx.selectionTraceSelectionRevision);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_START16, ctx.selectionTraceStart16);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_END16, ctx.selectionTraceEnd16);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_COUNT, selectionRects.count);
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_X_MILLI, CjguiSelectionTraceMilliPoints(NSMinX(selectionBounds)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_Y_MILLI, CjguiSelectionTraceMilliPoints(NSMinY(selectionBounds)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_WIDTH_MILLI, CjguiSelectionTraceMilliPoints(NSWidth(selectionBounds)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_RANGE_RECT_HEIGHT_MILLI, CjguiSelectionTraceMilliPoints(NSHeight(selectionBounds)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_X_MILLI, CjguiSelectionTraceMilliPoints(NSMinX(caret)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_Y_MILLI, CjguiSelectionTraceMilliPoints(NSMinY(caret)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_WIDTH_MILLI, CjguiSelectionTraceMilliPoints(NSWidth(caret)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_RECT_HEIGHT_MILLI, CjguiSelectionTraceMilliPoints(NSHeight(caret)));
    CjguiTraceSelectionTransferScalar(ctx, transferId, ownerTurn, sceneVersion,
        CJGUI_OWNER_PHASE_SELECTION_CARET_HIDDEN, matched.textCaretHidden ? 1u : 0u);
    ctx.selectionTraceDrawEncoded = YES;
}

typedef struct {
    BOOL available;
    BOOL empty;
    const char *reason;
    NSRect textRect;
    NSRect clip;
    NSUInteger utf8Start;
    NSUInteger utf8End;
} CjguiAcceptedTextVisibility;

static BOOL CjguiAcceptedTextVisibilityUtf8Offset(NSString *body, NSUInteger utf16Offset,
                                                  NSUInteger *outUtf8Offset) {
    if (!body || !outUtf8Offset || utf16Offset > body.length) return NO;
    NSUInteger index = 0;
    NSUInteger bytes = 0;
    while (index < utf16Offset) {
        unichar first = [body characterAtIndex:index];
        if (first >= 0xD800 && first <= 0xDBFF) {
            if (index + 1 >= body.length || index + 1 >= utf16Offset) return NO;
            unichar second = [body characterAtIndex:index + 1];
            if (second < 0xDC00 || second > 0xDFFF) return NO;
            bytes += 4;
            index += 2;
            continue;
        }
        if (first >= 0xDC00 && first <= 0xDFFF) return NO;
        bytes += first <= 0x7F ? 1 : (first <= 0x7FF ? 2 : 3);
        index++;
    }
    *outUtf8Offset = bytes;
    return YES;
}

static BOOL CjguiAcceptedTextVisibilityExtentMemoMatches(
    CJGuiInternalComposableSceneNode *node, NSString *body) {
    if (!node || !body || !node.textMeasureValid ||
        ![node.textMeasuredSource isEqualToString:body]) return NO;
    CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
    NSRect drawRect = NSInsetRect(NSMakeRect(0.0, 0.0,
        MAX(0.0, (CGFloat)node.node.width), MAX(0.0, (CGFloat)node.node.height)),
        7.0, verticalInset);
    return node.textMeasuredWidth == NSWidth(drawRect) &&
        node.textMeasuredFontSize == node.node.fontSize &&
        node.textMeasuredLetterSpacing == node.node.letterSpacing &&
        node.textMeasuredLineHeight == node.node.lineHeightPoints &&
        node.textMeasuredFontWeight == node.node.fontWeight &&
        node.textMeasuredFontFamily == node.node.fontFamily &&
        node.textMeasuredNodeKind == node.node.nodeKind;
}

// Read only the already accepted TextKit graph. The no-additional-layout query
// is important here: diagnostics must never prepare glyphs or change the paint
// candidate whose visibility they describe.
static CjguiAcceptedTextVisibility CjguiAcceptedTextVisibilityForNode(
    CJGuiInternalComposableSceneNode *node, NSRect viewBounds) {
    CjguiAcceptedTextVisibility result = {0};
    result.reason = "missing_node";
    if (!node) return result;
    result.clip = NSIntersectionRect(CjguiComposableVisualClipBounds(node), viewBounds);
    result.reason = "missing_node_value";
    if (!node.value) return result;
    NSString *body = node.value;
    // An accepted candidate whose actual GPU coverage is empty needs no glyph
    // graph to prove visibility. Require its current intrinsic extent memo to
    // match the exact body and style first, so this geometry query can reuse
    // the existing memo without measuring or laying out anything.
    BOOL noPaintedResources = !node.textTexture && node.textTileTextures.count == 0 &&
        node.textTileRects.count == 0 && node.textTextureByteCount == 0;
    BOOL rawBoundsClipped = NSIsEmptyRect(NSIntersectionRect(CjguiComposableVisualNodeRect(node), result.clip));
    if (noPaintedResources && (rawBoundsClipped ||
        (CjguiAcceptedTextVisibilityExtentMemoMatches(node, body) &&
         NSIsEmptyRect(CjguiComposableTextTextureRectForNodeWithText(node, body))))) {
        NSRect currentLayoutBounds = NSOffsetRect(CjguiComposableTextNodeLayoutRect(node),
            (CGFloat)node.geometry.translateX, (CGFloat)node.geometry.translateY);
        CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(node.node.nodeKind) ? 2.0 : 6.0;
        result.textRect = NSInsetRect(currentLayoutBounds, 7.0, verticalInset);
        if (!isfinite(NSMinX(result.textRect)) || !isfinite(NSMinY(result.textRect)) ||
            !isfinite(NSWidth(result.textRect)) || !isfinite(NSHeight(result.textRect)) ||
            !isfinite(NSMinX(result.clip)) || !isfinite(NSMinY(result.clip)) ||
            !isfinite(NSWidth(result.clip)) || !isfinite(NSHeight(result.clip))) {
            result.reason = "invalid_text_geometry";
            return result;
        }
        result.available = YES;
        result.empty = YES;
        result.reason = "empty_gpu_coverage";
        return result;
    }
    CjguiPreparedTextNodeLayout *prepared = node.textVisibilityRasterLayout ?: node.preparedTextLayout;
    result.reason = "missing_painted_layout";
    if ((node.textTexture || node.textTileTextures.count > 0) && !node.textVisibilityRasterLayout)
        return result;
    result.reason = "missing_prepared_layout";
    if (!prepared || !prepared.storage || !prepared.layoutManager || !prepared.container) return result;

    NSRect nodeRect = CjguiComposableVisualNodeRect(node);
    result.textRect = NSOffsetRect(prepared.textRect, NSMinX(nodeRect), NSMinY(nodeRect));
    result.reason = "prepared_body_mismatch";
    if (![prepared.storage.string isEqualToString:body]) return result;
    result.reason = "prepared_manager_storage_mismatch";
    if (prepared.layoutManager.textStorage != prepared.storage) return result;
    result.reason = "prepared_container_ownership_mismatch";
    if (![prepared.layoutManager.textContainers containsObject:prepared.container]) return result;

    // Empty accepted text has no glyph visibility to query, but its exact body
    // identity and prepared graph are still required.
    if (body.length == 0) {
        result.available = YES;
        result.empty = YES;
        result.reason = "none";
        return result;
    }
    result.reason = "layout_incomplete";
    NSUInteger firstUnlaid = prepared.layoutManager.firstUnlaidCharacterIndex;
    // A clipped multiline tile legitimately paints only a laid prefix. The
    // retained raster graph proves that paint; the editable lazy graph does
    // not. Query only glyphs already laid by that actual raster operation.
    if (firstUnlaid < body.length && !node.textVisibilityRasterLayout) return result;

    result.reason = "invalid_text_geometry";
    if (!isfinite(NSMinX(result.textRect)) || !isfinite(NSMinY(result.textRect)) ||
        !isfinite(NSWidth(result.textRect)) || !isfinite(NSHeight(result.textRect)) ||
        !isfinite(NSMinX(result.clip)) || !isfinite(NSMinY(result.clip)) ||
        !isfinite(NSWidth(result.clip)) || !isfinite(NSHeight(result.clip))) return result;

    result.available = YES;
    result.reason = "none";
    NSRect visible = NSIntersectionRect(result.textRect, result.clip);
    if (NSIsEmptyRect(visible)) {
        result.empty = YES;
        return result;
    }
    BOOL checkPaintedCoverage = node.textVisibilityRasterLayout &&
        (node.textTexture || node.textTileTextures.count > 0);
    NSRect paintedCoverage = NSZeroRect;
    if (checkPaintedCoverage) {
        paintedCoverage = NSOffsetRect(node.textTextureRect,
            NSMinX(nodeRect) - node.textTileLayoutOrigin.x,
            NSMinY(nodeRect) - node.textTileLayoutOrigin.y);
    }
    NSRect visibleLocal = NSOffsetRect(visible, -NSMinX(result.textRect), -NSMinY(result.textRect));
    if (!isfinite(prepared.sourceScroll) || prepared.sourceScroll < 0.0) {
        result.available = NO;
        result.reason = "invalid_raster_scroll";
        return result;
    }
    visibleLocal.origin.y += prepared.sourceScroll;
    NSLayoutManager *layout = prepared.layoutManager;
    NSUInteger glyphCount = firstUnlaid < body.length
        ? layout.firstUnlaidGlyphIndex : layout.numberOfGlyphs;
    NSRange glyphs = [layout glyphRangeForBoundingRectWithoutAdditionalLayout:visibleLocal
                                                              inTextContainer:prepared.container];
    if (glyphs.location == NSNotFound || glyphs.location > glyphCount ||
        glyphs.length > glyphCount - glyphs.location) {
        result.available = NO;
        result.reason = "invalid_glyph_range";
        return result;
    }
    if (glyphs.length == 0) {
        result.empty = YES;
        return result;
    }
    NSMutableArray<NSValue *> *visibleCharacterRanges = [NSMutableArray array];
    for (NSUInteger glyph = glyphs.location; glyph < NSMaxRange(glyphs); glyph++) {
        NSRange oneGlyph = NSMakeRange(glyph, 1);
        NSRect glyphBounds = [layout boundingRectForGlyphRange:oneGlyph inTextContainer:prepared.container];
        NSRect glyphIntersection = NSIntersectionRect(glyphBounds, visibleLocal);
        if (NSIsEmptyRect(glyphBounds) || NSIsEmptyRect(glyphIntersection)) continue;
        NSRange lineGlyphs = NSMakeRange(0, 0);
        NSRect lineBounds = [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:&lineGlyphs];
        NSRect lineIntersection = NSIntersectionRect(lineBounds, visibleLocal);
        if (lineGlyphs.location == NSNotFound || glyph < lineGlyphs.location ||
            glyph >= NSMaxRange(lineGlyphs) || NSIsEmptyRect(lineIntersection)) continue;
        // A short raster seals its actual ink, not the container's empty
        // horizontal padding. Require every already-laid visible glyph's
        // clipped bounds to belong to that real paint, without preparing more
        // layout or treating missing glyph coverage as an empty selection.
        NSRect visibleGlyphInView = NSOffsetRect(glyphIntersection,
            NSMinX(result.textRect), NSMinY(result.textRect) - prepared.sourceScroll);
        if (checkPaintedCoverage && !NSContainsRect(
                NSInsetRect(paintedCoverage, -0.001, -0.001), visibleGlyphInView)) {
            result.available = NO;
            result.reason = "paint_coverage_incomplete";
            return result;
        }
        NSRange characters = [layout characterRangeForGlyphRange:oneGlyph actualGlyphRange:NULL];
        if (characters.location == NSNotFound || characters.location > body.length ||
            characters.length == 0 || characters.length > body.length - characters.location) {
            result.available = NO;
            result.reason = "invalid_character_range";
            return result;
        }
        [visibleCharacterRanges addObject:[NSValue valueWithRange:characters]];
    }
    if (visibleCharacterRanges.count == 0) {
        result.empty = YES;
        return result;
    }
    [visibleCharacterRanges sortUsingComparator:^NSComparisonResult(NSValue *left, NSValue *right) {
        NSRange a = left.rangeValue, b = right.rangeValue;
        if (a.location < b.location) return NSOrderedAscending;
        if (a.location > b.location) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    NSRange characters = visibleCharacterRanges.firstObject.rangeValue;
    NSUInteger characterEnd = NSMaxRange(characters);
    for (NSUInteger index = 1; index < visibleCharacterRanges.count; index++) {
        NSRange next = visibleCharacterRanges[index].rangeValue;
        if (next.location > characterEnd) {
            result.available = NO;
            result.reason = "noncontiguous_visible_characters";
            return result;
        }
        characterEnd = MAX(characterEnd, NSMaxRange(next));
    }
    characters.length = characterEnd - characters.location;
    NSData *utf8 = [body dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    NSUInteger start = 0, end = 0;
    if (!utf8 || !CjguiAcceptedTextVisibilityUtf8Offset(body, characters.location, &start) ||
        !CjguiAcceptedTextVisibilityUtf8Offset(body, NSMaxRange(characters), &end) ||
        start > end || end > utf8.length) {
        result.available = NO;
        result.reason = "invalid_utf8_boundary";
        return result;
    }
    result.utf8Start = start;
    result.utf8End = end;
    result.empty = end == start;
    return result;
}

static void CjguiTraceAcceptedTextSurfaceEncoded(CJGuiInternalSession *ctx,
    CJGuiInternalMetalView *view, uint64_t frameIndex) {
    if (!ctx || !view || !CjguiOwnerFormattedProjectionEnabled()) return;
    BOOL continuous = CjguiObserveAllTextSurfaceFrames();
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    uint64_t revision = overlay.installedRangeSelectionRevision;
    if (ctx.surfaceTraceSceneVersion == ctx.composableSceneVersion &&
        ctx.surfaceTraceProxyGeneration == ctx.installedRangeProxyGeneration &&
        ctx.surfaceTraceSelectionRevision == revision && !continuous) return;
    ctx.surfaceTraceSceneVersion = ctx.composableSceneVersion;
    ctx.surfaceTraceProxyGeneration = ctx.installedRangeProxyGeneration;
    ctx.surfaceTraceSelectionRevision = revision;
    uint64_t now = cjgui_internal_renderer_owner_trace_ns();
    uint64_t transfer = ctx.installedRangeBasis.selectionTransferId;
    BOOL keyWindow = overlay.window.isKeyWindow;
    BOOL windowVisible = overlay.window.isVisible;
    BOOL windowMiniaturized = overlay.window.isMiniaturized;
    BOOL appActive = NSApp.isActive;
    BOOL proxyFirstResponder = overlay && CjguiInputProxyIsFirstResponder(overlay);
    NSUInteger visible = 0, declared = 0, proxyRects = 0, carets = 0;
    for (CJGuiInternalComposableSceneNode *node in view.composableNodes) {
        if (!CjguiComposableNodeHasGpuText(node.node.nodeKind)) continue;
        if (continuous) {
            CjguiAcceptedTextVisibility textVisibility =
                CjguiAcceptedTextVisibilityForNode(node, view.bounds);
            fprintf(stderr,"CJGUI_TEXT_SURFACE_TEXT_VISIBILITY mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu projection=%llu status=%s reason=%s text_rect=%.2f,%.2f,%.2f,%.2f clip=%.2f,%.2f,%.2f,%.2f visible_utf8_start=%lu visible_utf8_end=%lu result=%s\n",
                (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
                (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
                (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
                (unsigned long long)node.node.projectionVersion,
                textVisibility.available ? "available" : "unavailable", textVisibility.reason,
                NSMinX(textVisibility.textRect),NSMinY(textVisibility.textRect),
                NSWidth(textVisibility.textRect),NSHeight(textVisibility.textRect),
                NSMinX(textVisibility.clip),NSMinY(textVisibility.clip),
                NSWidth(textVisibility.clip),NSHeight(textVisibility.clip),
                (unsigned long)textVisibility.utf8Start,(unsigned long)textVisibility.utf8End,
                textVisibility.available ? (textVisibility.empty ? "empty" : "range") : "unknown");
        }
        NSRect clip = NSIntersectionRect(CjguiComposableVisualClipBounds(node), view.bounds);
        BOOL nodeVisible=!NSIsEmptyRect(NSIntersectionRect(CjguiComposableVisualNodeRect(node), clip));
        // The current installed focus can be just outside the clip during a
        // held edge drag. Trace its real, materialized raw layout as well;
        // do not count it as a visible node/caret or claim it was drawn.
        BOOL currentFocus=continuous && ctx.installedRangeBasis.hasReceipt &&
            node.node.nodeId==ctx.installedRangeBasis.candidate.nodeId &&
            node.node.resourceId==ctx.installedRangeBasis.candidate.resourceId &&
            node.node.nodeKind==ctx.installedRangeBasis.proxyNodeKind;
        if(!nodeVisible && !currentFocus)continue;
        if(nodeVisible)visible++;
        NSUInteger nodeDeclared = 0, nodeProxy = 0;
        for (NSDictionary *decoration in CjguiEffectiveDeclaredSelectionDecorations(ctx, node)) {
            NSRect rect = [decoration[@"rect"] rectValue];
            NSRect visibleRect = NSIntersectionRect(rect, clip);
            if (!NSIsEmptyRect(visibleRect)) {
                nodeDeclared++;
                if (continuous) fprintf(stderr,"CJGUI_TEXT_SURFACE_RECT mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu kind=declared rect=%.2f,%.2f,%.2f,%.2f\n",
                    (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
                    (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
                    (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
                    NSMinX(visibleRect),NSMinY(visibleRect),NSWidth(visibleRect),NSHeight(visibleRect));
            }
        }
        for (NSValue *value in CjguiEffectiveTransferTextSelectionRects(ctx, node)) {
            NSRect visibleRect = NSIntersectionRect(value.rectValue, clip);
            if (!NSIsEmptyRect(visibleRect)) {
                nodeProxy++;
                if (continuous) fprintf(stderr,"CJGUI_TEXT_SURFACE_RECT mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu kind=proxy rect=%.2f,%.2f,%.2f,%.2f\n",
                    (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
                    (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
                    (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
                    NSMinX(visibleRect),NSMinY(visibleRect),NSWidth(visibleRect),NSHeight(visibleRect));
            }
        }
        NSRect rawCaret = node.textCaretRect;
        NSRect effectiveCaret = CjguiEffectiveTransferTextCaretRect(ctx, node);
        BOOL rawCaretNonempty = !NSIsEmptyRect(rawCaret);
        BOOL effectiveCaretNonempty = !NSIsEmptyRect(NSIntersectionRect(effectiveCaret, clip));
        BOOL caret = !node.textCaretHidden && effectiveCaretNonempty;
        declared += nodeDeclared; proxyRects += nodeProxy; carets += caret;
        if (continuous) {
            NSRect bounds = CjguiComposableVisualNodeRect(node);
            fprintf(stderr,"CJGUI_TEXT_SURFACE_BOUNDS mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu bounds=%.2f,%.2f,%.2f,%.2f\n",
                (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
                (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
                (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
                NSMinX(bounds),NSMinY(bounds),NSWidth(bounds),NSHeight(bounds));
        }
        // This is bounded by the materialized scene. No owner read or mutable
        // attributed graph is touched; hashes identify the frozen paint inputs.
        fprintf(stderr,"CJGUI_TEXT_SURFACE_NODE mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu node=%llu resource=%lld projection=%llu body_hash=%llu runs_hash=%llu declared=%lu proxy=%lu raw_caret_nonempty=%u caret_declared=%u caret_hidden=%u effective_caret_nonempty=%u raw_caret=%.2f,%.2f,%.2f,%.2f caret=%u\n",
            (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
            (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
            (unsigned long long)transfer,(unsigned long long)node.node.nodeId,
            (long long)node.node.resourceId,(unsigned long long)node.node.projectionVersion,
            (unsigned long long)CjguiEffectHashString(1469598103934665603ull,node.value),
            (unsigned long long)CjguiEffectHashString(1469598103934665603ull,node.styleRunsSignature),
            (unsigned long)nodeDeclared,(unsigned long)nodeProxy,rawCaretNonempty,
            node.textCaretIsDeclared,node.textCaretHidden,effectiveCaretNonempty,
            NSMinX(rawCaret),NSMinY(rawCaret),NSWidth(rawCaret),NSHeight(rawCaret),caret);
    }
    CjguiTraceAcceptedCaretInstalledLink(ctx,frameIndex);
    fprintf(stderr,"CJGUI_TEXT_SURFACE_ENCODED mono_ns=%llu session=%llu scene=%llu frame=%llu transfer=%llu proxy_generation=%llu selection_revision=%llu key_window=%u window_visible=%u window_miniaturized=%u app_active=%u proxy_first_responder=%u visible_nodes=%lu declared_rects=%lu proxy_rects=%lu visible_carets=%lu presentation=unobserved\n",
        (unsigned long long)now,(unsigned long long)ctx.rendererSessionToken,
        (unsigned long long)ctx.composableSceneVersion,(unsigned long long)frameIndex,
        (unsigned long long)transfer,(unsigned long long)ctx.installedRangeProxyGeneration,
        (unsigned long long)revision,keyWindow,windowVisible,windowMiniaturized,appActive,
        proxyFirstResponder,(unsigned long)visible,(unsigned long)declared,
        (unsigned long)proxyRects,(unsigned long)carets);
}


// All AppKit work happens while A is still the accepted input graph. Once the
// preflight succeeds, publication has no call out to AppKit, no event pumping,
// no owner callback and no fallible restoration. Cancellation and commit are
// ordered by the existing atomic decision cell; the owner never holds its lock
// while this main-thread operation prepares or publishes the adapter.
static CjguiPreparedTextNodeLayout *CjguiSelectionBRetiredAInputLayout(
    CjguiSelectionTransferCapsule *capsule, CJGuiInternalComposableSceneOverlay *detachedOverlay,
    CjguiTextPreparationWorkerInput *input) {
    if (!capsule || !detachedOverlay || !input || capsule.aNodeId != input.nodeId ||
        capsule.aResourceId != input.node.resourceId || capsule.aNodeKind != input.nodeKind ||
        ![capsule.aBody.string isEqualToString:input.body]) return nil;
    CJGuiInternalComposableInputProxy *proxy = (id)detachedOverlay.inputProxy;
    if (!proxy || ![proxy.textStorage isEqualToAttributedString:input.sourceAttributedBody]) return nil;
    CjguiPreparedTextNodeLayout *layout = CjguiTextLayoutWrapExisting(
        proxy.textStorage, proxy.layoutManager, proxy.textContainer, input.textRect);
    return CjguiSelectionBSpareLayoutMatches(layout, input) ? layout : nil;
}

static void CjguiCancelSelectionTransferBPreparation(CjguiSelectionTransferCapsule *capsule) {
    CjguiSelectionTransferBPreparation *b = capsule.bPreparation;
    if (!b) return;
    b.cancelled = YES;
    CjguiCancelTextPreparationWorker(b.admission);
    CJGuiInternalComposableSceneOverlay *prepared = b.preparedOverlay ?: capsule.preparedOverlay;
    if (prepared && prepared.inputProxy != capsule.overlay.inputProxy) {
        [prepared.inputScrollProxy removeFromSuperview];
        prepared.inputProxy.delegate = nil;
        ((CJGuiInternalComposableInputProxy *)prepared.inputProxy).composableOverlay = nil;
    }
    if (b.acceptedTarget &&
        b.acceptedTarget.preparedTextLayout == b.sourceLayout)
        b.acceptedTarget.preparedTextLayout = b.previousTargetLayout;
    if (b.reusedSpare) b.reusedSpare.inUse = NO;
    b.sourceLayout = nil;
    b.painter = nil;
    b.preparedOverlay = nil;
    b.acceptedTarget = nil;
    capsule.preparedOverlay = nil;
    capsule.bPreparation = nil;
}

static _Atomic uint64_t gCjguiNextSelectionBPreparationIdentity = 1;

// Every adapter uses the same plain-input policy, including a newly adopted
// worker graph. NSTextView's defaults enable independent document analysis;
// those defaults must not return when only the backing TextKit graph changes.
// This changes input capabilities, not the prepared attributed text or layout.
static void CjguiConfigurePlainTextInputProxy(NSTextView *proxy) {
    proxy.richText = NO;
    proxy.usesRuler = NO;
    proxy.continuousSpellCheckingEnabled = NO;
    proxy.grammarCheckingEnabled = NO;
    proxy.allowsUndo = NO;
    proxy.automaticSpellingCorrectionEnabled = NO;
    proxy.automaticTextReplacementEnabled = NO;
    proxy.automaticQuoteSubstitutionEnabled = NO;
    proxy.automaticDashSubstitutionEnabled = NO;
}

#include "cjgui_macos_selection_transfer_installation.inc"

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_install_b(
    uint64_t session, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt) {
    return CjguiInstallSelectionTransferB(session, transferId, outReceipt, NULL);
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_install_b_retiring(
    uint64_t session, uint64_t transferId, CjguiInternalSelectionTransferReceipt *outReceipt,
    uint8_t *outNativeCapsuleRetired) {
    if (outNativeCapsuleRetired) *outNativeCapsuleRetired = 0;
    if (!outNativeCapsuleRetired) {
        if (outReceipt) *outReceipt = (CjguiInternalSelectionTransferReceipt){0};
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    }
    return CjguiInstallSelectionTransferB(session, transferId, outReceipt, outNativeCapsuleRetired);
}

static BOOL CjguiDragEdgeOriginalRequestMatches(CJGuiInternalSession *ctx,
    uint64_t gesture, uint64_t node, int64_t resource, uint64_t binding,
    uint64_t identity, int64_t generation, int64_t requested, int64_t accepted, uint64_t scene) {
    CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
    return gesture && identity && binding && o.pointerCaptureActive &&
        o.pointerCaptureGestureEpoch == gesture && scene == ctx.composableSceneVersion &&
        o.dragEdgeScrollActive && o.dragEdgeScrollSource == CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE &&
        o.dragEdgeScrollPhase == 2 && o.dragEdgeViewportIdentity == identity &&
        o.dragEdgeViewportBinding == binding && o.dragEdgeScrollOwnerNode == node &&
        o.dragEdgeScrollOwnerResource == resource && o.dragEdgeScrollRequestSceneVersion == scene &&
        o.dragEdgeScrollRequestGeneration == generation && o.dragEdgeScrollExpectedOffset == requested &&
        o.dragEdgeScrollRequestAcceptedOffset == accepted;
}

CjguiInternalRendererStatus cjgui_internal_renderer_retire_reversed_drag_edge_request(
    uint64_t session, uint64_t gesture, uint64_t node, int64_t resource,
    uint64_t binding, uint64_t identity, int64_t requestGeneration,
    int64_t requested, int64_t accepted, uint64_t scene,
    uint64_t pointerGeneration, uint64_t pointerSequence, double pointX, double pointY) {
    uint64_t generation = 0, fifoBinding = 0, first = 0, last = 0, previous = 0;
    uint32_t phase = 0;
    // Read the original owner-consumed UPDATE before dispatch. This is not a
    // query of today's mirror or a second consumption of its geometry.
    if (!pointerGeneration || !pointerSequence || !isfinite(pointX) || !isfinite(pointY) ||
        !cjgui_internal_renderer_owner_consumed_pointer_fifo(session,
            &generation, &fifoBinding, &first, &last, &previous, &phase) ||
        generation != pointerGeneration || fifoBinding != gesture || last != pointerSequence ||
        phase != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (ctx.sessionGeneration != pointerGeneration || !CjguiDragEdgeOriginalRequestMatches(ctx,
                gesture, node, resource, binding, identity, requestGeneration, requested, accepted, scene))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
        CJGuiInternalComposableSceneNode *target = [o capturedPointerNode];
        NSUInteger scrollIndex = NSNotFound;
        CGFloat delta = 0.0;
        if (!target || ![o pointerCaptureEdgeScrollTargetForNode:target
                atPoint:NSMakePoint(pointX, pointY) outScrollIndex:&scrollIndex outDelta:&delta] ||
            !((requested > accepted && delta > 0) || (requested < accepted && delta < 0)))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        // Only the unpresented request is retired. Keep the original gesture,
        // latest real platform point, residence deadline and scheduled tick.
        // A stationary reverse therefore continues without another MOVE.
        o.dragEdgeScrollPhase = 0;
        o.dragEdgeScrollRequestGeneration = 0;
        o.dragEdgeScrollExpectedOffset = 0;
        o.dragEdgeScrollRequestAcceptedOffset = 0;
        o.dragEdgeScrollRequestSceneVersion = 0;
        [o scheduleDragEdgeScroll];
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_ack_drag_edge_viewport(
    uint64_t session, uint64_t gesture, uint64_t node, int64_t resource,
    uint64_t binding, uint64_t identity, int64_t requestGeneration,
    int64_t requested, int64_t accepted, uint64_t scene, uint32_t phase) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
        if (phase == 5) {
            // A terminal candidate only retires the exact phase-2 viewport
            // request it was issued for. This check precedes the general
            // identity path below, which can stop an active residence cycle.
            BOOL matchesOriginalRequest = CjguiDragEdgeOriginalRequestMatches(ctx, gesture, node,
                resource, binding, identity, requestGeneration, requested, accepted, scene);
            if (!matchesOriginalRequest) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            [o stopDragEdgeScroll];
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        if (!gesture || !identity || !binding || !o.pointerCaptureActive ||
            o.pointerCaptureGestureEpoch != gesture || scene != ctx.composableSceneVersion)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        BOOL changedViewport=o.dragEdgeViewportIdentity && (o.dragEdgeViewportIdentity != identity ||
            o.dragEdgeViewportBinding != binding || o.dragEdgeScrollOwnerNode != node ||
            o.dragEdgeScrollOwnerResource != resource);
        if (changedViewport && !(phase==0 && o.dragEdgeScrollPhase==0)) {
            [o stopDragEdgeScroll]; return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        if (phase==0 && o.dragEdgeScrollPhase==0 &&
            (changedViewport || o.dragEdgeLastAcceptedOffset!=accepted))
            o.dragEdgeDemand=(CjguiDragEdgeDemand){0};
        o.dragEdgeLastAcceptedOffset=accepted;
        o.dragEdgeViewportIdentity = identity; o.dragEdgeViewportBinding = binding;
        o.dragEdgeScrollOwnerNode = node; o.dragEdgeScrollOwnerResource = resource;
        uint32_t previousPhase = o.dragEdgeScrollPhase;
        if (phase == 4 && o.dragEdgeScrollPhase == 1) {
            // The framework consumed precise points into this binding's
            // fraction without moving its already accepted viewport. No new
            // projection or re-hit is owed; allow the next residence tick.
            if (requested != accepted) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            o.dragEdgeScrollPhase = 0;
        } else if (phase == 1 && o.dragEdgeScrollPhase == 1) {
            if (requested == accepted) {
                BOOL preservePressedLease = o.pointerCaptureActive &&
                    o.pointerCaptureGestureEpoch == gesture &&
                    o.dragEdgeScrollSource == CJGUI_DRAG_EDGE_SOURCE_POINTER_CAPTURE;
                uint64_t residenceDeadline=o.dragEdgeScrollDeadlineMicros;
                [o stopDragEdgeScroll];
                if (preservePressedLease) {
                    o.pointerCaptureBoundaryResidenceDeadlineMicros=residenceDeadline;
                    o.pointerCaptureBoundaryStopped = YES;
                    o.pointerCaptureBoundaryGestureEpoch = gesture;
                    o.pointerCaptureBoundaryViewportIdentity = identity;
                    o.pointerCaptureBoundaryViewportBinding = binding;
                    o.pointerCaptureBoundaryViewportNode = node;
                    o.pointerCaptureBoundaryViewportResource = resource;
                    o.pointerCaptureBoundaryRequestGeneration = requestGeneration;
                    o.pointerCaptureBoundaryAcceptedOffset = accepted;
                }
                return CJGUI_INTERNAL_RENDERER_OK;
            }
            o.pointerCaptureBoundaryStopped = NO;
            o.dragEdgeScrollRequestGeneration = requestGeneration;
            o.dragEdgeScrollExpectedOffset = requested;
            o.dragEdgeScrollRequestAcceptedOffset = accepted;
            o.dragEdgeScrollRequestSceneVersion = scene;
            o.dragEdgeScrollPhase = 2;
        } else if (phase == 2 && o.dragEdgeScrollPhase == 2) {
            if (requestGeneration != o.dragEdgeScrollRequestGeneration) {
                [o stopDragEdgeScroll]; return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            }
            if (accepted == o.dragEdgeScrollExpectedOffset && requested == accepted) {
                CJGuiInternalComposableSceneNode *target = [o capturedPointerNode];
                NSPoint point = NSMakePoint(o.dragEdgeScrollPointX, o.dragEdgeScrollPointY);
                if (!target || !CjguiEnqueueComposableCapturedPointerInteraction(ctx,
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE,
                    target, point, gesture)) { [o stopDragEdgeScroll]; return CJGUI_INTERNAL_RENDERER_SCENE_STALE; }
                o.dragEdgeScrollPhase = 3;
                o.dragEdgeSelectionTransfer = 0;
                o.pointerCaptureBoundaryStopped = NO;
            }
        }
        CjguiFrameCadenceEvent(ctx,"viewport_ack",ctx.view.frameIndex,phase);
        if (previousPhase != 0 && o.dragEdgeScrollPhase == 0)
            [o scheduleDragEdgeScroll];
        if (getenv("CJGUI_DRAG_EDGE_TRACE"))
            fprintf(stderr, "CJGUI_POINTER_EDGE_SCROLL_ACK gesture=%llu phase=%u before=%u after=%u active=%d owner=%llu resource=%lld binding=%llu viewport=%llu generation=%lld requested=%lld accepted=%lld scene=%llu\n",
                (unsigned long long)gesture, phase, previousPhase, o.dragEdgeScrollPhase,
                (int)o.dragEdgeScrollActive, (unsigned long long)node, (long long)resource,
                (unsigned long long)binding, (unsigned long long)identity,
                (long long)requestGeneration, (long long)requested, (long long)accepted,
                (unsigned long long)scene);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_offer_pointer_capture_continuation(
    uint64_t session, const CjguiInternalPointerCaptureContinuationOffer *offer) {
    if (!offer) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalPointerCaptureContinuationOffer frozen = *offer;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
        return [ctx.composableSceneOverlay offerPointerCaptureContinuation:&frozen];
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_complete_pointer_capture_continuation(
    uint64_t session, uint64_t gestureEpoch, uint64_t candidateSceneVersion,
    uint64_t selectionTransferId, int64_t ownerVersion, int64_t ownerRevision) {
    if (!gestureEpoch || !candidateSceneVersion || !selectionTransferId || ownerVersion < 0 || ownerRevision < 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
        return [ctx.composableSceneOverlay completePointerCaptureContinuation:gestureEpoch
            scene:candidateSceneVersion transfer:selectionTransferId ownerVersion:ownerVersion
            ownerRevision:ownerRevision];
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_discard_pointer_capture_continuation(
    uint64_t session, uint64_t gestureEpoch, uint64_t candidateSceneVersion) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
        return [ctx.composableSceneOverlay discardPointerCaptureContinuation:gestureEpoch
            scene:candidateSceneVersion];
    });
}

static BOOL CjguiInstalledOwnerFocusWasSuperseded(CJGuiInternalSession *ctx,
    const CjguiInternalSelectionTransferReceipt *receipt) {
    CjguiSelectionTransferCapsule *capsule=ctx.selectionTransferCapsule;
    CJGuiInternalQueuedInteraction *focus=capsule.supersedingPointerFocus;
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    if (!focus || !focus.physicalProducerNonce || ctx.destroyed || ctx.closeRequested ||
        capsule.window!=ctx.window ||
        capsule.overlay!=overlay || overlay.window!=ctx.window || !ctx.window.isKeyWindow ||
        ctx.window.firstResponder!=overlay ||
        capsule.transferId!=receipt->transferId || capsule.bSceneVersion!=receipt->sceneVersion ||
        ctx.composableSceneVersion!=receipt->sceneVersion || focus.projectionVersion!=receipt->sceneVersion ||
        ctx.ownedTextSessionBindingEpoch!=receipt->bindingEpoch ||
        focus.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
        (focus.nodeId==receipt->nodeId && focus.resourceId==receipt->resourceId &&
         focus.nodeKind==receipt->nodeKind)) return NO;
    CJGuiInternalComposableSceneNode *target=[overlay activeFocusableNode];
    return target && target.index==focus.recordIndex && target.node.nodeId==focus.nodeId &&
        target.node.resourceId==focus.resourceId && target.node.nodeKind==focus.nodeKind;
}

static CjguiInternalRendererStatus CjguiPublishInstalledSelectionOwnerOnMain(
    CJGuiInternalSession *ctx,uint64_t generation,uint64_t window,uint64_t context,
    const CjguiInternalSelectionTransferReceipt *r,int64_t version,int64_t revision,
    BOOL distinguishPointerFocus) {
    CjguiInstalledRangeState *b=ctx.installedRangeBasis;
    if(!r || !r->transferId || !r->firstResponder || revision<0 || !b.hasReceipt ||
        generation!=ctx.sessionGeneration || generation!=b.candidate.rendererSessionGeneration ||
        window!=b.candidate.windowInstanceToken || window!=ctx.selectionPaintWindowToken ||
        context!=b.candidate.contextEpoch || r->transferId!=b.selectionTransferId ||
        r->transferId!=ctx.selectionReceiptTransferId || r->bindingEpoch!=b.candidate.bindingEpoch ||
        r->bindingEpoch!=ctx.selectionReceiptBindingEpoch || r->proxyGeneration!=b.proxyGeneration ||
        r->proxyGeneration!=ctx.selectionReceiptProxyGeneration || r->selectionRevision!=b.selectionRevision ||
        r->selectionRevision!=ctx.selectionReceiptNativeRevision || r->sceneVersion!=ctx.selectionReceiptSceneVersion ||
        r->sceneVersion!=b.candidate.installedSceneVersion || r->nodeId!=b.candidate.nodeId ||
        r->nodeId!=ctx.selectionReceiptFocusNodeId || r->resourceId!=b.candidate.resourceId ||
        r->resourceId!=ctx.selectionReceiptFocusResourceId || r->nodeKind!=b.proxyNodeKind ||
        r->nodeKind!=ctx.selectionReceiptFocusNodeKind || r->projectionVersion!=b.installedProjectionVersion ||
        r->selectionStart16!=b.actualSelectionStart16 || r->selectionEnd16!=b.actualSelectionEnd16 ||
        version!=b.candidate.ownerVersion || version!=ctx.selectionReceiptOwnerVersion ||
        (ctx.selectionReceiptOwnerRevision>=0 && ctx.selectionReceiptOwnerRevision!=revision))
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!CjguiInstalledRangeBasisMatchesActual(ctx,ctx.composableSceneOverlay)) {
        if (distinguishPointerFocus && CjguiInstalledOwnerFocusWasSuperseded(ctx,r))
            return CJGUI_INTERNAL_RENDERER_INSTALLED_OWNER_FOCUS_SUPERSEDED;
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    ctx.selectionReceiptOwnerRevision=revision;
    if(ctx.selectionPaintTransferId==r->transferId)ctx.selectionPaintOwnerRevision=revision;
    CjguiOwnerSelectionHandoff *h=ctx.ownerSelectionHandoff;
    if(h.valid && !h.completed && h.installedBCommitted && h.transferId==r->transferId &&
        h.afterVersion==version && h.installedB.proxyGeneration==r->proxyGeneration &&
        h.installedB.selectionRevision==r->selectionRevision && h.installedBPublishedRevision<0)
        h.installedBPublishedRevision=revision;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_publish_installed_selection_owner(
    uint64_t session,uint64_t generation,uint64_t window,uint64_t context,
    const CjguiInternalSelectionTransferReceipt *receipt,int64_t version,int64_t revision) {
    if(!receipt)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalSelectionTransferReceipt frozen=*receipt;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        return CjguiPublishInstalledSelectionOwnerOnMain(ctx,generation,window,context,&frozen,version,revision,YES);
    });
}

#define CJGUI_INTERNAL_POINTER_END_ORIGINAL_KEY_CUSTODY 1
static BOOL CjguiPointerDispatchMatchesTerminal(CjguiPointerSelectionDispatchProof *p,
    CjguiPointerTerminalCustody *t) {
    CJGuiInternalQueuedInteraction *q=p.original,*end=t.originalEnd;
    return p && t && p.window==t.window && p.generation==t.generation &&
        q.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && end.nodeKind==q.nodeKind &&
        q.pointerStreamSessionGeneration==end.pointerStreamSessionGeneration &&
        q.pointerStreamBindingEpoch==end.pointerStreamBindingEpoch && q.pointerStreamFirstSequence>0 &&
        q.pointerStreamLastSequence>=q.pointerStreamFirstSequence &&
        ((q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END && q==end) ||
         ((q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN ||
           q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE) &&
          q.pointerStreamLastSequence<=end.pointerStreamPreviousSequence));
}
static BOOL CjguiPointerDispatchPrecedesTerminal(CjguiPointerSelectionDispatchProof *p,
    CjguiPointerTerminalCustody *t) {
    return CjguiPointerDispatchMatchesTerminal(p,t) &&
        (!t.refusalReason || CjguiPointerMayAcquireDragEndSource(t) || (CjguiPointerMayAcquireOriginalKeySource(t) &&
            (p.original==t.originalBegin || (p.original==t.originalEnd &&
             CjguiOriginalCommandSnapshotsEqual(p.source,t.acquiredAtBegin)))));
}

static BOOL CjguiPointerHasRetiredSelectionReceipt(CJGuiInternalSession *ctx) {
    return !ctx.installedRangeBasis && ctx.ownedTextSessionEnabled && ctx.selectionReceiptTransferId &&
        ctx.selectionReceiptTransferId == ctx.retiredSelectionReceiptTransferId &&
        ctx.selectionReceiptBindingEpoch != ctx.ownedTextSessionBindingEpoch;
}

static BOOL CjguiPointerAcquisitionPredecessorIsCurrent(CJGuiInternalSession *ctx,
    CjguiPointerSelectionDispatchProof *p) {
    return p.acquisitionBinding && p.acquisitionBinding==ctx.ownedTextSessionBindingEpoch &&
        p.acquisitionPrecedingTransfer==ctx.selectionReceiptTransferId &&
        (p.acquisitionAfterRetiredSelection ? CjguiPointerHasRetiredSelectionReceipt(ctx) :
            (p.ownerVersion==ctx.selectionReceiptOwnerVersion && p.ownerRevision==ctx.selectionReceiptOwnerRevision));
}

static BOOL CjguiPointerAcquisitionMatchesTransfer(CJGuiInternalSession *ctx,
    CjguiPointerSelectionDispatchProof *p,CjguiSelectionTransferCapsule *c) {
    CjguiPointerTerminalCustody *terminal=ctx.pointerTerminalCustody;
    CJGuiInternalQueuedInteraction *begin=terminal.originalBegin;
    CjguiInternalInstalledRangeCandidate before=c.aInstalledRangeBasis.candidate;
    CjguiInternalInstalledRangeCandidate after=c.bInputBasis.candidate;
    BOOL original= p.acquisitionFromPendingBegin ?
        (p.original==terminal.originalEnd && CjguiPointerMayAcquireOriginalKeySource(terminal)) :
        p.original==begin;
    return original && !terminal.originalA && !terminal.completed &&
        [terminal.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] &&
        p.window==terminal.window && p.window==ctx.window && NSApp.keyWindow==ctx.window &&
        p.generation==terminal.generation && p.generation==ctx.sessionGeneration &&
        c.window==ctx.window && c.overlay==ctx.composableSceneOverlay &&
        CjguiPointerAcquisitionPredecessorIsCurrent(ctx,p) &&
        p.acquisitionBinding==c.aOwnedTextSessionBindingEpoch &&
        after.windowInstanceToken && after.windowInstanceToken==ctx.selectionPaintWindowToken &&
        after.contextEpoch && (!before.contextEpoch || before.contextEpoch==after.contextEpoch) &&
        after.rendererSessionGeneration==p.generation && after.ownerVersion==p.ownerVersion &&
        c.bNodeId==begin.nodeId && c.bResourceId==begin.resourceId && c.bNodeKind==begin.nodeKind;
}

static BOOL CjguiPointerCommandMatchesEnd(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,
    CjguiPointerSelectionDispatchProof *p,CjguiPointerTerminalCustody *terminal) {
    CjguiCaretInputSnapshot *source=p.source;
    CJGuiInternalQueuedInteraction *end=terminal.originalEnd;
    return source && input.dependency==CjguiOriginalKeyPointerEnd && input.pointerTerminal==terminal &&
        input.declaration && input.event.type==NSEventTypeKeyDown && input.phase==0 && !input.refusalReason &&
        input.window==ctx.window && input.event.window==ctx.window &&
        input.origin.sessionGeneration==p.generation && p.generation==ctx.sessionGeneration &&
        p.original==end &&
        input.origin.bindingEpoch && input.origin.bindingEpoch==source.candidate.bindingEpoch &&
        input.origin.ownerVersion==p.ownerVersion && source.acceptedVersion==p.ownerVersion &&
        source.candidate.nodeId==end.nodeId && source.candidate.resourceId==end.resourceId &&
        source.nodeKind==end.nodeKind &&
        (input.declaration.completionPolicy==0 ||
         (CjguiOriginalCommandSnapshotsEqual(input.pointerHistorySource,source) &&
          input.pointerHistorySource.acceptedSequence==source.acceptedSequence));
}

static BOOL CjguiOnlyPointerCommandsAwaitEnd(CJGuiInternalSession *ctx,CjguiPointerSelectionDispatchProof *p,
    CjguiPointerTerminalCustody *terminal) {
    if (!CjguiPointerMayAcquireOriginalKeySource(terminal)) return NO;
    BOOL found=NO;
    for (CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if (input.pointerTerminal!=terminal || input.phase || input.event.type!=NSEventTypeKeyDown) continue;
        if (!CjguiPointerCommandMatchesEnd(ctx,input,p,terminal)) return NO;
        found=YES;
    }
    return found;
}

static BOOL CjguiPointerOriginalKeyWaitsForB(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input,CjguiSelectionTransferCapsule *c) {
    CjguiPointerSelectionDispatchProof *p=c.pointerSelectionDispatch;
    CjguiCaretInputSnapshot *a=p.source;
    CjguiPointerTerminalCustody *t=input.pointerTerminal;
    BOOL movePredecessor=input.dependency==CjguiOriginalKeyPointerMove && p &&
        p.original==input.pointerPredecessor && p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE &&
        p.original.pointerStreamLastSequence==input.pointerPredecessorSequence &&
        p.original.pointerStreamSessionGeneration==t.generation &&
        p.original.pointerStreamBindingEpoch==t.originalBegin.pointerStreamBindingEpoch &&
        p.original.coordinateEpoch==t.originalBegin.coordinateEpoch &&
        p.original.coordinateSessionGeneration==t.originalBegin.coordinateSessionGeneration &&
        p.original.nodeId==t.originalBegin.nodeId && p.original.resourceId==t.originalBegin.resourceId &&
        p.original.nodeKind==t.originalBegin.nodeKind;
    BOOL predecessor=input.dependency==CjguiOriginalKeyPointerMove ? movePredecessor :
        (CjguiPointerDispatchPrecedesTerminal(p,t) ||
            (CjguiPointerMayAcquireOriginalKeySource(t) &&
             (p.acquisitionFromPendingBegin || CjguiPointerCommandMatchesEnd(ctx,input,p,t))));
    if (!(input.phase==0 && !input.refusalReason && !input.completedB && !t.completed &&
        t==ctx.pointerTerminalCustody && t.window==ctx.window && t.generation==ctx.sessionGeneration &&
        p==ctx.pointerSelectionDispatch && predecessor)) return NO;
    if (p.acquisitionBinding) return CjguiPointerAcquisitionMatchesTransfer(ctx,p,c);
    return a &&
        c.aInstalledRangeBasis.candidate.rendererSessionGeneration==ctx.sessionGeneration && c.window==ctx.window && c.aInstalledRangeBasis.candidate.windowInstanceToken==a.candidate.windowInstanceToken &&
        c.aInstalledRangeBasis.candidate.contextEpoch==a.candidate.contextEpoch && c.aInstalledRangeBasis.candidate.nonce==a.candidate.nonce &&
        c.aOwnedTextSessionBindingEpoch==a.candidate.bindingEpoch && c.aProxyGeneration==a.proxyGeneration &&
        c.aSelectionRevision==a.selectionRevision && c.aObservedAckSequence==a.acceptedSequence &&
        c.aObservedAckVersion==a.acceptedVersion && c.proxy==a.proxy && NSEqualRanges(c.aSelection,a.selection) &&
        [[c.aBody.string dataUsingEncoding:NSUTF8StringEncoding] isEqualToData:a.body];
}
CjguiInternalRendererStatus cjgui_internal_renderer_freeze_pointer_selection_dispatch(uint64_t session,
    const CjguiInternalPointerSelectionOrigin *origin,int64_t version,int64_t revision,
    int64_t anchor,int64_t focus,uint64_t *outIdentity) {
    if(!origin || !outIdentity)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outIdentity=0;CjguiInternalPointerSelectionOrigin v=*origin;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalQueuedInteraction *q=ctx.pumpedPointerInteraction;
        if(!q || q.kind!=v.phase || q.pointerStreamPhase!=v.phase || q.nodeKind!=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
            v.generation!=ctx.sessionGeneration || q.pointerStreamSessionGeneration!=v.generation ||
            q.pointerStreamBindingEpoch!=v.gesture || q.pointerStreamFirstSequence!=v.first ||
            q.pointerStreamLastSequence!=v.last || q.pointerStreamPreviousSequence!=v.previous ||
            q.coordinateEpoch!=v.coordinate || q.projectionVersion!=v.scene || q.nodeId!=v.nodeId ||
            q.resourceId!=v.resourceId || q.nodeKind!=v.nodeKind || !v.first || !v.coordinate ||
            ctx.nextPointerSelectionDispatch==UINT64_MAX)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCaretInputSnapshot *source=CjguiCaptureCaretInputSnapshot(ctx);
        CjguiPointerTerminalCustody *terminal=ctx.pointerTerminalCustody;
        if(!source && q==terminal.originalBegin && terminal.window==ctx.window &&
            terminal.generation==ctx.sessionGeneration && !terminal.refusalReason &&
            CjguiPointerPreFocusSnapshotStillInstalled(ctx,terminal.originalA))source=terminal.originalA;
        // An accepted BEGIN can legitimately have no prior text responder.
        // Freeze its real dispatched event and owner metadata. The exact
        // installed target will supply the first usable text snapshot.
        BOOL beginAcquisition=!source && q==terminal.originalBegin && !terminal.originalA &&
            [terminal.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] &&
            terminal.window==ctx.window && terminal.generation==v.generation &&
            ctx.selectionReceiptTransferId && ctx.ownedTextSessionBindingEpoch &&
            NSApp.keyWindow==ctx.window && (!terminal.originalEnd || CjguiPointerMayAcquireOriginalKeySource(terminal));
        // A stationary UP can replace its still-pending BEGIN restore. Carry
        // the same proven predecessor to the single installation for this click.
        CjguiPointerSelectionDispatchProof *begin=ctx.pointerSelectionDispatch;
        BOOL pendingBegin=!source && q==terminal.originalEnd && q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END &&
            CjguiPointerMayAcquireOriginalKeySource(terminal) && !terminal.completed &&
            !terminal.acquiredAtBegin && begin.original==terminal.originalBegin && !begin.actualB &&
            CjguiPointerDispatchMatchesTerminal(begin,terminal) && begin.window==ctx.window &&
            begin.generation==ctx.sessionGeneration && NSApp.keyWindow==ctx.window &&
            begin.ownerVersion==version && begin.ownerRevision==revision && begin.anchor==anchor && begin.focus==focus &&
            CjguiPointerAcquisitionPredecessorIsCurrent(ctx,begin);
        BOOL acquisition=beginAcquisition || pendingBegin;
        // The receipt left by an explicit unbind is a transfer predecessor.
        // The new owner's version and revision come from this BEGIN and are
        // checked again when the new text selection is installed.
        BOOL afterRetiredSelection = acquisition && version>=0 && revision>=0 &&
            CjguiPointerHasRetiredSelectionReceipt(ctx);
        if((!source && !acquisition) || (source && source.acceptedVersion!=version) ||
            (!afterRetiredSelection && (ctx.selectionReceiptOwnerVersion!=version ||
                ctx.selectionReceiptOwnerRevision!=revision))) {
            if (getenv("CJGUI_KEY_ENTRY_TRACE") && [terminal.refusalReason
                isEqualToString:@"pointer_BEGIN_actual_source_unavailable"])
                fprintf(stderr,"CJGUI_POINTER_ACQUISITION phase=freeze_refused event=%u source=%d source_version=%lld "
                    "expected_version=%lld owner_version=%lld revision=%lld expected_revision=%lld\n",
                    q.kind,source!=nil,(long long)source.acceptedVersion,(long long)version,
                    (long long)ctx.selectionReceiptOwnerVersion,(long long)ctx.selectionReceiptOwnerRevision,(long long)revision);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        CjguiRetirePointerDispatchCharge(ctx,ctx.pointerSelectionDispatch);ctx.pointerSelectionDispatch=nil;
        uint64_t charge=256+source.body.length;
        if(charge>kCjguiAfterCaretByteCapacity || ctx.retainedAfterCaretInputBytes>kCjguiAfterCaretByteCapacity-charge)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        CjguiPointerSelectionDispatchProof *p=[CjguiPointerSelectionDispatchProof new];
        p.identity=++ctx.nextPointerSelectionDispatch;p.original=q;p.window=ctx.window;p.generation=ctx.sessionGeneration;
        p.source=source;p.ownerVersion=version;p.ownerRevision=revision;p.anchor=anchor;p.focus=focus;
        if (acquisition) {
            p.acquisitionBinding=ctx.ownedTextSessionBindingEpoch;
            p.acquisitionPrecedingTransfer=ctx.selectionReceiptTransferId;
            p.acquisitionAfterRetiredSelection=afterRetiredSelection;
            p.acquisitionFromPendingBegin=pendingBegin;
            if (pendingBegin && getenv("CJGUI_KEY_ENTRY_TRACE"))
                fprintf(stderr,"CJGUI_POINTER_ACQUISITION phase=stationary_END_from_pending_BEGIN gesture=%llu transfer=%llu\n",
                    (unsigned long long)q.pointerStreamBindingEpoch,(unsigned long long)p.acquisitionPrecedingTransfer);
            if (afterRetiredSelection && getenv("CJGUI_KEY_ENTRY_TRACE"))
                fprintf(stderr,"CJGUI_POINTER_ACQUISITION phase=retired_predecessor transfer=%llu previous_binding=%llu "
                    "binding=%llu version=%lld revision=%lld\n",
                    (unsigned long long)p.acquisitionPrecedingTransfer,
                    (unsigned long long)ctx.selectionReceiptBindingEpoch,
                    (unsigned long long)p.acquisitionBinding,(long long)version,(long long)revision);
        }
        p.chargedBytes=charge;ctx.retainedAfterCaretInputBytes+=charge;ctx.pointerSelectionDispatch=p;
        *outIdentity=p.identity;return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_bind_pointer_selection_dispatch(uint64_t session,uint64_t identity,uint64_t transfer) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerSelectionDispatchProof *p=ctx.pointerSelectionDispatch;
        CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;CjguiCaretInputSnapshot *a=p.source;
        if (identity && p.identity==identity && c.transferId==transfer && p.acquisitionBinding &&
            CjguiPointerAcquisitionMatchesTransfer(ctx,p,c)) {
            c.pointerSelectionDispatch=p;return CJGUI_INTERNAL_RENDERER_OK;
        }
        if(!identity || p.identity!=identity || !a || c.transferId!=transfer || c.window!=p.window ||
            p.generation!=ctx.sessionGeneration || c.aInstalledRangeBasis.candidate.nonce!=a.candidate.nonce ||
            c.aOwnedTextSessionBindingEpoch!=a.candidate.bindingEpoch || c.aInstalledRangeBasis.candidate.contextEpoch!=a.candidate.contextEpoch ||
            c.aInstalledRangeBasis.candidate.windowInstanceToken!=a.candidate.windowInstanceToken || c.aProxyGeneration!=a.proxyGeneration ||
            c.aSelectionRevision!=a.selectionRevision || c.aObservedAckSequence!=a.acceptedSequence ||
            c.aObservedAckVersion!=a.acceptedVersion || c.proxy!=a.proxy || !NSEqualRanges(c.aSelection,a.selection) ||
            ![[c.aBody.string dataUsingEncoding:NSUTF8StringEncoding] isEqualToData:a.body])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        c.pointerSelectionDispatch=p;return CJGUI_INTERNAL_RENDERER_OK;
    });
}
#include "cjgui_macos_pointer_move_dispatch.inc"

CjguiInternalRendererStatus cjgui_internal_renderer_complete_pointer_selection_dispatch(uint64_t session,uint64_t identity,
    uint64_t generation,uint64_t window,uint64_t context,const CjguiInternalSelectionTransferReceipt *receipt,
    int64_t version,int64_t revision,int64_t anchor,int64_t focus,uint8_t coversEnd) {
    if(!receipt || coversEnd>2)return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiInternalSelectionTransferReceipt frozen=*receipt;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerSelectionDispatchProof *p=ctx.pointerSelectionDispatch;
        if(!identity || p.identity!=identity || p.generation!=generation || p.window!=ctx.window ||
            (p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END ? !coversEnd : coversEnd!=0))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(ctx);
        BOOL unchangedMove=!coversEnd &&
            p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE &&
            p.original.pointerStreamSessionGeneration==generation &&
            p.original.pointerStreamBindingEpoch==ctx.pointerTerminalCustody.originalBegin.pointerStreamBindingEpoch &&
            p.original.coordinateEpoch==ctx.pointerTerminalCustody.originalBegin.coordinateEpoch &&
            p.original.coordinateSessionGeneration==ctx.pointerTerminalCustody.originalBegin.coordinateSessionGeneration &&
            p.ownerVersion==version && p.ownerRevision==revision && p.anchor==anchor && p.focus==focus &&
            frozen.transferId==actual.candidate.nonce && CjguiOriginalCommandSnapshotsEqual(p.source,actual);
        if(!actual || !CjguiCaretSnapshotMatchesActual(ctx,actual) ||
            (coversEnd==2 ? (!CjguiOriginalCommandSnapshotsEqual(p.source,actual) ||
                p.ownerVersion!=version || p.ownerRevision!=revision || p.anchor!=anchor || p.focus!=focus)
             : ctx.selectionReceiptPointerDispatch!=p && !unchangedMove))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInternalRendererStatus metadata=CjguiPublishInstalledSelectionOwnerOnMain(ctx,generation,window,context,&frozen,version,revision,NO);
        if(metadata!=CJGUI_INTERNAL_RENDERER_OK)return metadata;
        CjguiFrameCadenceChoice(ctx,anchor,focus,revision);
        p.actualB=actual;
        CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
        BOOL refusedMove=NO;
        if (!coversEnd && p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE)
            refusedMove=!CjguiCompletePointerMove(ctx,p,t,actual);
        if (!coversEnd && p.original==t.originalBegin && t.window==ctx.window && t.generation==generation)
            t.beginInstalledTransfer=frozen.transferId;
        if (getenv("CJGUI_KEY_ENTRY_TRACE") && [t.refusalReason
            isEqualToString:@"pointer_BEGIN_actual_source_unavailable"])
            fprintf(stderr,"CJGUI_POINTER_ACQUISITION phase=completion event=%u exact=%d context=%llu:%llu "
                "target=%llu:%llu resource=%lld:%lld version=%lld:%lld begin=%d same=%d sequence=%llu:%llu choice=%lld:%lld:%lld:%lld\n",
                p.original.kind,CjguiPointerMayAcquireOriginalKeySource(t),
                (unsigned long long)actual.candidate.contextEpoch,(unsigned long long)context,
                (unsigned long long)actual.candidate.nodeId,(unsigned long long)p.original.nodeId,
                (long long)actual.candidate.resourceId,(long long)p.original.resourceId,
                (long long)actual.candidate.ownerVersion,(long long)version,t.acquiredAtBegin!=nil,
                CjguiOriginalCommandSnapshotsEqual(p.source,t.acquiredAtBegin),
                (unsigned long long)p.source.acceptedSequence,(unsigned long long)t.acquiredAtBegin.acceptedSequence,
                (long long)p.anchor,(long long)p.focus,(long long)anchor,(long long)focus);
        if (!coversEnd && t.refusalReason && p.original==t.originalBegin &&
            (CjguiPointerMayAcquireOriginalKeySource(t) || !t.originalEnd) &&
            [t.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] &&
            t.generation==generation && t.window==ctx.window && !t.acquiredAtBegin &&
            actual.candidate.windowInstanceToken==window && actual.candidate.contextEpoch==context &&
            actual.candidate.nodeId==p.original.nodeId && actual.candidate.resourceId==p.original.resourceId &&
            actual.candidate.ownerVersion==version && NSApp.keyWindow==ctx.window &&
            CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay)) {
            uint64_t charge=256+actual.body.length;
            if (charge<=kCjguiAfterCaretByteCapacity &&
                ctx.retainedAfterCaretInputBytes<=kCjguiAfterCaretByteCapacity-charge) {
                t.acquiredAtBegin=actual;t.chargedBytes=charge;ctx.retainedAfterCaretInputBytes+=charge;
            }
        }
        if(coversEnd) {
            if(t.completed || p.original!=t.originalEnd || !CjguiPointerDispatchMatchesTerminal(p,t))
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            CjguiCaretInputSnapshot *source=t.originalA;
            if (p.acquisitionFromPendingBegin) {
                CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
                if (coversEnd!=1 || !CjguiPointerMayAcquireOriginalKeySource(t) || t.acquiredAtBegin ||
                    actual.candidate.windowInstanceToken!=window || actual.candidate.contextEpoch!=context ||
                    actual.candidate.ownerVersion!=p.ownerVersion || actual.candidate.nodeId!=p.original.nodeId ||
                    actual.candidate.resourceId!=p.original.resourceId || actual.nodeKind!=p.original.nodeKind ||
                    NSApp.keyWindow!=ctx.window || !CjguiInputProxyIsFirstResponder(overlay) ||
                    overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight)
                    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
                source=actual;
                t.refusalReason=nil;
            } else if (t.refusalReason) {
                CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
                if (t.originalA ||
                    ![t.refusalReason isEqualToString:@"pointer_BEGIN_actual_source_unavailable"] ||
                    !p.source || p.source.candidate.windowInstanceToken!=window ||
                    p.source.candidate.contextEpoch!=context || p.ownerVersion!=version ||
                    NSApp.keyWindow!=ctx.window || !CjguiInputProxyIsFirstResponder(overlay) ||
                    overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight)
                    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
                BOOL sameBeginSource = CjguiPointerMayAcquireOriginalKeySource(t) &&
                    CjguiOriginalCommandSnapshotsEqual(p.source,t.acquiredAtBegin) &&
                    p.source.acceptedSequence==t.acquiredAtBegin.acceptedSequence &&
                    p.anchor==anchor && p.focus==focus;
                // A no-change END can cover the choice already installed by
                // its BEGIN. The original-command recovery still requires a
                // real END installation.
                BOOL sameDragSource = CjguiPointerMayAcquireDragEndSource(t) && p.original==t.originalEnd &&
                    CjguiOriginalCommandSnapshotsEqual(p.source,actual) &&
                    actual.acceptedSequence==p.source.acceptedSequence;
                if (coversEnd==2 && !sameDragSource && (!sameBeginSource ||
                    t.beginInstalledTransfer!=frozen.transferId || actual.acceptedSequence!=p.source.acceptedSequence))
                    return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
                if (getenv("CJGUI_KEY_ENTRY_TRACE")) fprintf(stderr,
                    "CJGUI_POINTER_FOCUS_ACQUIRED gesture=%llu end_sequence=%llu transfer=%llu owner=%lld revision=%lld basis=BEGIN_source_unavailable\n",
                    (unsigned long long)t.originalEnd.pointerStreamBindingEpoch,
                    (unsigned long long)t.originalEnd.pointerStreamLastSequence,
                    (unsigned long long)frozen.transferId,(long long)version,(long long)revision);
                if (sameBeginSource) {
                    source=t.acquiredAtBegin;
                    t.refusalReason=nil;
                } else if ((coversEnd==1 || coversEnd==2) && CjguiPointerMayAcquireDragEndSource(t) &&
                           p.original==t.originalEnd && p.ownerVersion==version &&
                           p.source.acceptedVersion==version &&
                           p.source.candidate.nodeId==p.original.nodeId &&
                           p.source.candidate.resourceId==p.original.resourceId &&
                           p.source.nodeKind==p.original.nodeKind &&
                           actual.candidate.nodeId==p.original.nodeId &&
                           actual.candidate.resourceId==p.original.resourceId &&
                           actual.nodeKind==p.original.nodeKind) {
                    // END's installation, or its unchanged exact actual
                    // UPDATE receipt validated above, authorizes the text.
                    source=p.source;
                    t.refusalReason=nil;
                } else if (coversEnd==1 && p.anchor==anchor && p.focus==focus &&
                           CjguiOnlyPointerCommandsAwaitEnd(ctx,p,t)) {
                    // END may certify an already-declared command from its
                    // actual pre-installation source. History additionally
                    // requires the exact source frozen by the original key.
                    source=p.source;
                    t.refusalReason=nil;
                    if (getenv("CJGUI_KEY_ENTRY_TRACE")) fprintf(stderr,
                        "CJGUI_POINTER_COMMAND_END_CERTIFIED gesture=%llu version=%lld binding=%llu transfer=%llu\n",
                        (unsigned long long)t.originalEnd.pointerStreamBindingEpoch,(long long)version,
                        (unsigned long long)p.source.candidate.bindingEpoch,(unsigned long long)frozen.transferId);
                } else {
                    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions)
                        if (queued.originalCommandKey.pointerTerminal==t)
                            queued.originalCommandKey.refusalReason=@"pointer_acquired_source_superseded";
                    CjguiRetirePointerTerminalCharge(ctx,t);
                    ctx.pointerTerminalCustody=nil;
                    CjguiRetirePointerDispatchCharge(ctx,p);
                    CjguiOwnerPumpTicketNoteWork(ctx);
                    return CJGUI_INTERNAL_RENDERER_OK;
                }
            }
            if(ctx.caretInputBranch)CjguiRejectCaretInputBranch(ctx,ctx.caretInputBranch,"pointer_terminal_actual_choice");
            CjguiCaretInputBranch *branch=[CjguiCaretInputBranch new];
            branch.origin=source;branch.result=actual;branch.valid=YES;
            branch.settledSequence=ctx.lastVerticalInputSequence;branch.lastProducedSequence=branch.settledSequence;
            ctx.caretInputBranch=branch;t.branch=branch;t.actualB=actual;t.completed=YES;
            for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
                CjguiOriginalCommandKey *input=q.originalCommandKey;
                if(input.dependency==CjguiOriginalKeyPointerEnd && input.pointerTerminal==t && input.phase==0 && !input.refusalReason) {
                    const NSEventModifierFlags shortcuts=NSEventModifierFlagCommand |
                        NSEventModifierFlagControl | NSEventModifierFlagOption;
                    if (p.acquisitionFromPendingBegin &&
                        (input.declaration || (input.event.modifierFlags & shortcuts) ||
                            (input.event.type==NSEventTypeKeyDown &&
                                !CjguiEventCanProduceOrdinaryTextRange(input.event)))) {
                        input.refusalReason=@"original_pointer_command_predecessor_missing";
                        continue;
                    }
                    if (input.pointerHistorySource && !CjguiPointerCommandMatchesEnd(ctx,input,p,t)) {
                        input.refusalReason=@"original_pointer_history_source_retired";
                        continue;
                    }
                    input.originalA=source;input.branch=branch;input.completedB=actual;
                    CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,actual);
                }
            }
            if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
                "CJGUI_POINTER_END_ORIGINAL_KEYS_READY gesture=%llu end_sequence=%llu transfer=%llu covered=%u owner=%lld revision=%lld\n",
                (unsigned long long)t.originalEnd.pointerStreamBindingEpoch,(unsigned long long)t.originalEnd.pointerStreamLastSequence,
                (unsigned long long)frozen.transferId,coversEnd,(long long)version,(long long)revision);
        }
        BOOL keepLiveMove=refusedMove && CjguiRefusedMoveHasProvenLiveSuccessor(ctx,t,p.original,p.source);
        CjguiRetirePointerDispatchCharge(ctx,p);
        if(refusedMove && !keepLiveMove)CjguiCancelRefusedMoveCapture(ctx,t);
        CjguiOwnerPumpTicketNoteWork(ctx);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}
CjguiInternalRendererStatus cjgui_internal_renderer_refuse_pointer_selection_dispatch(uint64_t session,uint64_t identity) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiPointerSelectionDispatchProof *p=ctx.pointerSelectionDispatch;
        CjguiPointerTerminalCustody *terminal=ctx.pointerTerminalCustody;
        BOOL refusedMove=NO;
        if(!identity && terminal && !terminal.completed &&
            terminal.originalEnd==ctx.pumpedPointerInteraction &&
            ctx.pumpedPointerInteraction.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END) {
            terminal.refusalReason=@"original_pointer_END_not_admitted_by_consumer";
            for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
                CjguiOriginalCommandKey *input=q.originalCommandKey;
                if(input.pointerTerminal==terminal && input.dependency==CjguiOriginalKeyPointerEnd)
                    input.refusalReason=terminal.refusalReason;
            }
            CjguiOwnerPumpTicketNoteWork(ctx);return CJGUI_INTERNAL_RENDERER_OK;
        }
        if(!identity || p.identity!=identity)return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE && !p.actualB) {
            refusedMove=YES;
            CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;
            CjguiSetPointerMoveDisposition(t,p.original,2);
            for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
                CjguiOriginalCommandKey *input=q.originalCommandKey;
                if(input.dependency==CjguiOriginalKeyPointerMove && input.pointerTerminal==t &&
                    input.pointerPredecessor==p.original && input.pointerPredecessorSequence==p.original.pointerStreamLastSequence &&
                    !input.phase && !input.completedB)input.refusalReason=@"original_pointer_move_refused";
            }
        }
        if(p.original.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END &&
            !ctx.pointerTerminalCustody.completed && p.original==ctx.pointerTerminalCustody.originalEnd) {
            CjguiPointerTerminalCustody *t=ctx.pointerTerminalCustody;t.refusalReason=@"original_pointer_END_refused";
            for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
                CjguiOriginalCommandKey *input=q.originalCommandKey;
                if(input.pointerTerminal==t && input.dependency==CjguiOriginalKeyPointerEnd)
                    input.refusalReason=t.refusalReason;
            }
        }
        BOOL keepLiveMove=refusedMove && CjguiRefusedMoveHasProvenLiveSuccessor(ctx,terminal,p.original,p.source);
        CjguiRetirePointerDispatchCharge(ctx,p);
        if(refusedMove && !keepLiveMove)CjguiCancelRefusedMoveCapture(ctx,terminal);
        CjguiOwnerPumpTicketNoteWork(ctx);return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_finish_selection_paint_publication(
    uint64_t session, uint64_t transferId, uint64_t generation, uint64_t binding,
    uint64_t proxyGeneration, uint64_t nativeRevision, int64_t ownerVersion,
    int64_t ownerRevision, uint8_t proxyOnly, uint8_t *outNeedsProjection) {
    if (!outNeedsProjection) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    *outNeedsProjection = 0;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInstalledRangeState *basis = ctx.installedRangeBasis;
        if (!transferId || ctx.selectionPaintTransferId != transferId ||
            generation != ctx.sessionGeneration || generation != ctx.selectionPaintSessionGeneration ||
            binding != ctx.selectionPaintBindingEpoch || proxyGeneration != ctx.selectionPaintProxyGeneration ||
            nativeRevision != ctx.selectionPaintNativeRevision || ownerVersion != ctx.selectionPaintOwnerVersion ||
            ownerRevision < 0 || !basis.hasReceipt || basis.selectionTransferId != transferId ||
            basis.proxyGeneration != proxyGeneration || basis.selectionRevision != nativeRevision)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiInternalSelectionTransferReceipt receipt={0};
        receipt.transferId=transferId;receipt.sceneVersion=ctx.selectionReceiptSceneVersion;
        receipt.bindingEpoch=binding;receipt.proxyGeneration=proxyGeneration;receipt.selectionRevision=nativeRevision;
        receipt.nodeId=basis.candidate.nodeId;receipt.resourceId=basis.candidate.resourceId;
        receipt.nodeKind=basis.proxyNodeKind;receipt.projectionVersion=basis.installedProjectionVersion;
        receipt.selectionStart16=basis.actualSelectionStart16;receipt.selectionEnd16=basis.actualSelectionEnd16;
        receipt.firstResponder=1;
        CjguiInternalRendererStatus published=CjguiPublishInstalledSelectionOwnerOnMain(ctx,generation,
            basis.candidate.windowInstanceToken,basis.candidate.contextEpoch,&receipt,ownerVersion,ownerRevision,NO);
        if(published!=CJGUI_INTERNAL_RENDERER_OK)return published;
        CJGuiInternalComposableSceneOverlay *edge = ctx.composableSceneOverlay;
        if (edge.dragEdgeScrollActive && edge.pointerCaptureActive && edge.dragEdgeScrollPhase == 3) {
            edge.dragEdgeSelectionTransfer = transferId;
            edge.dragEdgeSelectionAfterFrame = ctx.view.frameIndex;
            if (getenv("CJGUI_DRAG_EDGE_TRACE"))
                fprintf(stderr, "CJGUI_POINTER_EDGE_SCROLL_SELECTION gesture=%llu transfer=%llu owner_version=%lld owner_revision=%lld frame=%llu\n",
                    (unsigned long long)edge.pointerCaptureGestureEpoch, (unsigned long long)transferId,
                    (long long)ownerVersion, (long long)ownerRevision,
                    (unsigned long long)ctx.view.frameIndex);
        }
        BOOL otherDeclaredSelection = NO;
        for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
            if (node.node.nodeId != basis.candidate.nodeId && node.textDeclaredSelectionDecorations.count > 0) {
                otherDeclaredSelection = YES; break;
            }
        }
        if (proxyOnly && !otherDeclaredSelection) {
            ctx.selectionPaintTransferId = 0;
            ctx.selectionPaintStagedScene = 0;
            [ctx.composableSceneOverlay setNeedsDisplay:YES];
        } else {
            *outNeedsProjection = 1;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_selection_paint_publication(
    uint64_t session, uint64_t transferId, uint64_t generation, uint64_t binding,
    int64_t ownerVersion, int64_t ownerRevision, uint64_t sceneVersion) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        // A proxy-only publication has already retired this paint obligation.
        if (!ctx.selectionPaintTransferId) return CJGUI_INTERNAL_RENDERER_OK;
        if (ctx.selectionPaintTransferId != transferId || generation != ctx.sessionGeneration ||
            generation != ctx.selectionPaintSessionGeneration || binding != ctx.selectionPaintBindingEpoch ||
            ownerVersion != ctx.selectionPaintOwnerVersion || ownerRevision != ctx.selectionPaintOwnerRevision ||
            ownerRevision < 0 || sceneVersion <= ctx.selectionPaintInstalledScene ||
            ctx.stagedComposableSceneVersion != sceneVersion)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        ctx.selectionPaintStagedScene = sceneVersion;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_restore_a(
    uint64_t session, uint64_t transferId) {
    if (!transferId) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
        CjguiCancelSelectionTransferBPreparation(capsule);
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
        if (!capsule || capsule.transferId != transferId || ctx.selectionTransferId != transferId ||
            !overlay || capsule.overlay != overlay || capsule.window != ctx.window ||
            !CjguiSelectionTransferCellState(session, transferId, &state, NULL) ||
            (state != CJGUI_SELECTION_TRANSFER_FINALIZING && state != CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED) ||
            !capsule.proxy || capsule.proxy != overlay.inputProxy ||
            ctx.composableSceneVersion != capsule.aSceneVersion ||
            (capsule.aNodeId && CjguiSelectionTransferFindNodeIndex(overlay, capsule.aNodeId, capsule.aProjectionVersion,
                capsule.aResourceId, capsule.aNodeKind) == NSNotFound)) {
            (void)cjgui_internal_renderer_selection_transfer_recovery_blocked(session, transferId);
            if (ctx.selectionTransferCapsule) ctx.selectionTransferCapsule.recoveryFailed = YES;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        // A failed command candidate may return only from its own controlled
        // responder transition. User focus, a new binding or changed A is not
        // rollback permission, and must never be overwritten or focused back.
        CjguiCommandTextContext *rollbackCommand=capsule.commandTextContext;
        if (rollbackCommand && (ctx.commandTextContext!=rollbackCommand || !rollbackCommand.valid ||
            (rollbackCommand.wasKeyWindow && NSApp.keyWindow!=ctx.window) ||
            (ctx.window.firstResponder!=capsule.firstResponder &&
             ctx.window.firstResponder!=capsule.preparedSourceResponder) ||
            ctx.ownedTextSessionBindingEpoch!=capsule.aOwnedTextSessionBindingEpoch ||
            ctx.installedRangeBasis!=capsule.aInstalledRangeBasis ||
            ctx.installedRangeProxyGeneration!=capsule.aProxyGeneration ||
            overlay.installedRangeSelectionRevision!=capsule.aSelectionRevision ||
            !NSEqualRanges(capsule.proxy.selectedRange,capsule.aSelection) ||
            ![capsule.proxy.textStorage isEqualToAttributedString:capsule.aBody])) {
            (void)cjgui_internal_renderer_selection_transfer_recovery_blocked(session,transferId);
            capsule.recoveryFailed=YES;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        NSInteger activeIndex = CjguiSelectionTransferFindNodeIndex(overlay, capsule.aNodeId,
            capsule.aProjectionVersion, capsule.aResourceId, capsule.aNodeKind);
        overlay.applyingProjection = YES;
        CjguiRestorePrivateFields(capsule.proxy,capsule.aProxyFields);
        CjguiRestorePrivateFields(capsule.proxy.textContainer,capsule.aContainerFields);
        CjguiRestorePrivateFields(overlay.inputScrollProxy,capsule.aScrollFields);
        [capsule.proxy.textStorage setAttributedString:capsule.aBody ?: [[NSAttributedString alloc] initWithString:@""]];
        [capsule.proxy setSelectedRange:capsule.aSelection];
        overlay.activeNodeIndex = activeIndex;
        overlay.activeNodeId = capsule.aNodeId;
        overlay.activeProjectionVersion = capsule.aProjectionVersion;
        overlay.activeNodeResourceId = capsule.aResourceId;
        overlay.activeNodeKind = capsule.aNodeKind;
        ctx.installedRangeBasis = capsule.aInstalledRangeBasis;
        ctx.installedRangeProvisional = capsule.aInstalledRangeProvisional;
        ctx.installedRangeRecoveryBlock = capsule.aInstalledRangeRecoveryBlock;
        ctx.installedRangeProxyGeneration = capsule.aProxyGeneration;
        overlay.installedRangeSelectionRevision = capsule.aSelectionRevision;
        ctx.installedRangeBytesUsed = capsule.aBytesUsed;
        ctx.installedRangeNextSequence = capsule.aNextSequence;
        ctx.installedRangeLocalTailSequence = capsule.aLocalTailSequence;
        ctx.installedRangeObservedAckSequence = capsule.aObservedAckSequence;
        ctx.installedRangeObservedAckVersion = capsule.aObservedAckVersion;
        ctx.ownedTextSessionBindingEpoch = capsule.aOwnedTextSessionBindingEpoch;
        ctx.ownedTextSessionNodeId = capsule.aOwnedTextSessionNodeId;
        ctx.ownedTextSessionResourceId = capsule.aOwnedTextSessionResourceId;
        ctx.ownedTextSessionNodeKind = capsule.aOwnedTextSessionNodeKind;
        CjguiRestorePrivateFields(overlay,capsule.aOverlayFields);
        overlay.multilineScrollOffsets=capsule.aOffsets;
        overlay.multilineLayoutCache=capsule.aLayoutCache;
        overlay.multilineLayoutCacheOrder=capsule.aLayoutOrder;
        overlay.sourceInputParked = capsule.aSourceInputParked;
        ctx.sourceHandoffInputBlocked = capsule.aSourceHandoffInputBlocked;
        // A transfer is captured only while this very proxy is the responder;
        // B uses the same proxy. Avoid a fallible no-op responder transition
        // during rollback, and retry only if an observed identity changed.
        if (ctx.window.firstResponder != capsule.firstResponder)
            (void)[ctx.window makeFirstResponder:capsule.firstResponder];
        overlay.applyingProjection = NO;
        NSData *actual = [capsule.proxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        BOOL restoredActiveIdentity=rollbackCommand
            ? overlay.activeNodeId==[capsule.aOverlayFields[@"activeNodeId"] unsignedLongLongValue] &&
              overlay.activeProjectionVersion==[capsule.aOverlayFields[@"activeProjectionVersion"] unsignedLongLongValue] &&
              overlay.activeNodeResourceId==[capsule.aOverlayFields[@"activeNodeResourceId"] longLongValue] &&
              overlay.activeNodeKind==[capsule.aOverlayFields[@"activeNodeKind"] unsignedIntValue]
            : overlay.activeNodeId==capsule.aNodeId && overlay.activeProjectionVersion==capsule.aProjectionVersion &&
              overlay.activeNodeResourceId==capsule.aResourceId && overlay.activeNodeKind==capsule.aNodeKind;
        BOOL restored = actual && restoredActiveIdentity && [capsule.proxy.textStorage isEqualToAttributedString:capsule.aBody] &&
            [capsule.proxy.typingAttributes isEqualToDictionary:capsule.aProxyFields[@"typingAttributes"]] &&
            [CjguiCapturePrivateFields(capsule.proxy.textContainer,@[@"containerSize", @"maximumNumberOfLines", @"lineBreakMode", @"lineFragmentPadding", @"widthTracksTextView", @"heightTracksTextView"])
                isEqualToDictionary:capsule.aContainerFields] &&
            NSEqualRanges(capsule.proxy.selectedRange, capsule.aSelection) &&
            ctx.window.firstResponder == capsule.firstResponder;
        if (!restored) {
            (void)cjgui_internal_renderer_selection_transfer_recovery_blocked(session, transferId);
            capsule.recoveryFailed = YES;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        capsule.recoveryFailed = NO;
        CjguiSelectionTransferProveRestored(session, transferId);
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static uint64_t CjguiSelectionTransferInputCost(uint32_t kind, id payload) {
    if (kind == 1 && [payload isKindOfClass:[NSEvent class]]) {
        NSEvent *event = payload;
        NSString *characters = event.characters ?: @"";
        return 256u + [characters lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    }
    if ([payload isKindOfClass:[NSString class]])
        return [(NSString *)payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if ([payload isKindOfClass:[NSAttributedString class]]) {
        NSAttributedString *text = payload;
        return [text.string lengthOfBytesUsingEncoding:NSUTF8StringEncoding] + text.length * 32u;
    }
    return UINT64_MAX;
}

// Bounded facts precede PKEQ holding; identity stays on the actual NSEvent
// through only the replay already permitted by the original transfer proof.
static char gCjguiEarlyKeyIdentityKey;
static uint64_t gCjguiEarlyKeyNextIdentity = 1;
static uint32_t gCjguiEarlyKeyRecordCount;
static void CjguiEarlyKeyTrace(CJGuiInternalSession *ctx, NSEvent *event,
    const char *phase, uint32_t disposition) {
    if (!getenv("CJGUI_EARLY_KEY_TRACE") || !ctx || ![event isKindOfClass:[NSEvent class]] ||
        (event.type != NSEventTypeKeyDown && event.type != NSEventTypeKeyUp) ||
        gCjguiEarlyKeyRecordCount >= 512) return;
    const char *filter=getenv("CJGUI_EARLY_KEY_FILTER");
    if (filter && *filter) {
        char list[160], key[16];
        snprintf(list,sizeof(list),",%.150s,",filter);
        snprintf(key,sizeof(key),",%u,",(unsigned)event.keyCode);
        if (!strstr(list,key)) return;
    }
    NSNumber *identity = objc_getAssociatedObject(event, &gCjguiEarlyKeyIdentityKey);
    if (!identity) {
        identity = @(gCjguiEarlyKeyNextIdentity++);
        objc_setAssociatedObject(event, &gCjguiEarlyKeyIdentityKey, identity, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    ++gCjguiEarlyKeyRecordCount;
    NSString *characters = event.characters ?: @"";
    char shortCharacters[65] = {0};
    NSUInteger shortLength = MIN((NSUInteger)16, characters.length);
    for (NSUInteger i = 0; i < shortLength; ++i)
        snprintf(shortCharacters + i * 4, 5, "%04x", (unsigned)[characters characterAtIndex:i]);
    CGEventRef cgEvent = event.CGEvent;
    fprintf(stderr, "CJGUI_KEY_OBSERVATION pid=%d received=%llu mono_ns=%llu phase=%s disposition=%u "
        "userdata=%lld chars16_len=%lu chars16=%s event_time=%.9f window=%ld key_window=%ld first_class=%s\n",
        getpid(), identity.unsignedLongLongValue,
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns(), phase, disposition,
        (long long)(cgEvent ? CGEventGetIntegerValueField(cgEvent, kCGEventSourceUserData) : 0),
        (unsigned long)characters.length, shortCharacters, event.timestamp,
        (long)event.windowNumber, (long)NSApp.keyWindow.windowNumber,
        NSStringFromClass([ctx.window.firstResponder class]).UTF8String ?: "nil");
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    fprintf(stderr, "CJGUI_EARLY_KEY pid=%d session=%llu received=%llu phase=%s disposition=%u "
        "timestamp=%.9f type=%lu key=%u flags=%llu window=%ld target_window=%ld first=%d "
        "scene=%llu transfer=%llu installed=%llu proxy=%llu selection=%llu binding=%llu retained=%lu\n",
        getpid(), (unsigned long long)ctx.rendererSessionToken, identity.unsignedLongLongValue,
        phase, disposition, event.timestamp, (unsigned long)event.type, event.keyCode,
        (unsigned long long)event.modifierFlags, (long)event.windowNumber, (long)ctx.window.windowNumber,
        CjguiInputProxyIsFirstResponder(overlay), (unsigned long long)ctx.composableSceneVersion,
        (unsigned long long)ctx.selectionTransferId, (unsigned long long)ctx.selectionReceiptTransferId,
        (unsigned long long)ctx.installedRangeProxyGeneration,
        (unsigned long long)overlay.installedRangeSelectionRevision,
        (unsigned long long)ctx.selectionReceiptBindingEpoch,
        (unsigned long)ctx.selectionTransferCapsule.retainedInputs.count);
}

// Default-off own synthetic pointer observations; 40 renderer +24 host =64.
static uint32_t gCjguiOwnedPointerCount;
static void CjguiOwnedPointerTrace(CJGuiInternalSession *ctx,NSEvent *event,const char *phase,BOOL deferred) {
    const char *mode = getenv("CJGUI_OWNED_POINTER_TRACE");
    if (!mode || (strcmp(mode,"receive_only")==0 && strcmp(phase,"window_receive")!=0) || !ctx || !event ||
        (event.type!=NSEventTypeLeftMouseDown && event.type!=NSEventTypeLeftMouseDragged && event.type!=NSEventTypeLeftMouseUp) ||
        gCjguiOwnedPointerCount>=40) return;
    CGEventRef cg=event.CGEvent;
    int64_t data=cg ? CGEventGetIntegerValueField(cg,kCGEventSourceUserData) : 0;
    if (data<0 || data>4096) return;
    NSPoint point=event.locationInWindow;
    CGPoint quartz=cg ? CGEventGetLocation(cg) : CGPointZero;
    CGFloat top=NSMaxY(NSScreen.screens.firstObject.frame);
    NSPoint independent=[ctx.window convertPointFromScreen:NSMakePoint(quartz.x,top-quartz.y)];
    CJGuiInternalComposableSceneOverlay *overlay=ctx.composableSceneOverlay;
    NSPoint view=overlay ? [overlay convertPoint:point fromView:nil] : NSZeroPoint;
    fprintf(stderr,"CJGUI_OWNED_POINTER pid=%d record=%u phase=%s event_ptr=%p type=%lu userdata=%lld cg_time=%llu window=%ld target_window=%ld x=%.3f y=%.3f quartz_x=%.3f quartz_y=%.3f independent_x=%.3f independent_y=%.3f view_x=%.3f view_y=%.3f deferred=%d capture=%d pressed=%llu dragging=%llu mono_ns=%llu event_ns=%llu\n",
        getpid(),++gCjguiOwnedPointerCount,phase,(__bridge void *)event,(unsigned long)event.type,(long long)data,
        (unsigned long long)(cg ? CGEventGetTimestamp(cg) : 0),(long)event.windowNumber,(long)ctx.window.windowNumber,
        point.x,point.y,quartz.x,quartz.y,independent.x,independent.y,view.x,view.y,deferred,
        overlay.pointerCaptureActive,(unsigned long long)overlay.pressedNodeId,(unsigned long long)overlay.draggingNodeId,
        (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
        (unsigned long long)CjguiFrameCadenceHostNanoseconds(event.timestamp));
}

#include "cjgui_macos_window_dispatch.inc"
static BOOL CjguiDispatchRetainedOriginalModalEvent(CJGuiInternalSession *ctx,NSEvent *event) {
    CjguiOriginalCommandKey *input=ctx.interpretingOriginalCommandKey;
    if(!input || input.dependency!=CjguiOriginalKeyModalExit || input.phase!=1 ||
        input.event!=event || input.originalDefaultDispatched || !CjguiModalExitSourceMatches(ctx,input.modalExit))return NO;
    input.originalDefaultDispatched=YES;
    // Command-key equivalents enter through NSApplication before Window.
    // Resume that same synchronous system route for the held NSEvent; do not
    // post/recreate an event or directly manufacture paste/text callbacks.
    if(input.capturedKeyEquivalent)[NSApp sendEvent:event];
    else [(CJGuiInternalWindow *)ctx.window dispatchRetainedOriginalModalEvent:event];
    return YES;
}
static BOOL CjguiDispatchRetainedOriginalKeyUp(CJGuiInternalSession *ctx,CjguiOriginalCommandKey *input) {
    if(!ctx || ctx.interpretingOriginalCommandKey!=input || input.phase!=1 || input.originalDefaultDispatched ||
        input.event.type!=NSEventTypeKeyUp || input.window!=ctx.window || input.event.window!=ctx.window ||
        input.origin.sessionGeneration!=ctx.sessionGeneration || NSApp.keyWindow!=ctx.window ||
        !CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) ||
        !CjguiOriginalKeyMatchesCurrentSource(ctx,input,input.branch.result))return NO;
    input.originalDefaultDispatched=YES;
    [(CJGuiInternalWindow *)ctx.window dispatchRetainedOriginalKeyUp:input.event];
    return YES;
}


static BOOL CjguiSelectionTransferRetainInput(CJGuiInternalSession *ctx, uint32_t kind,
    id payload, NSRange selectedRange, NSRange replacementRange) {
    CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
    if (!capsule || !ctx.selectionTransferId || capsule.transferId != ctx.selectionTransferId || !payload)
        return NO;
    uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
    if (!CjguiSelectionTransferCellState(ctx.rendererSessionToken, capsule.transferId, &state, NULL) ||
        (state != CJGUI_SELECTION_TRANSFER_FINALIZING && state != CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED))
        return NO;
    uint64_t cost = CjguiSelectionTransferInputCost(kind, payload);
    if (cost == UINT64_MAX || capsule.retainedInputs.count >= kCjguiSelectionTransferRetainedInputCapacity ||
        cost > kCjguiSelectionTransferRetainedInputByteCapacity -
            MIN(capsule.retainedInputBytes, (uint64_t)kCjguiSelectionTransferRetainedInputByteCapacity)) {
        capsule.recoveryFailed = YES;
        return NO;
    }
    if (cjgui_internal_renderer_selection_transfer_retain(ctx.rendererSessionToken, capsule.transferId) !=
        CJGUI_INTERNAL_RENDERER_OK) return NO;
    CjguiSelectionTransferRetainedInput *input = [CjguiSelectionTransferRetainedInput new];
    input.kind = kind;
    if (kind == 1) input.payload = payload;
    else if ([payload isKindOfClass:[NSAttributedString class]]) input.payload = [payload copy];
    else if ([payload conformsToProtocol:@protocol(NSCopying)]) input.payload = [payload copy];
    else input.payload = payload;
    input.selectedRange = selectedRange;
    input.replacementRange = replacementRange;
    // The temporary B installation must never become an input basis. Queries
    // and callbacks during the decision still belong to the captured A.
    input.baseSelection = capsule.aSelection;
    [capsule.retainedInputs addObject:input];
    capsule.retainedInputBytes += cost;
    if (kind == 1) CjguiEarlyKeyTrace(ctx, payload, "transfer_retained", state);
    return YES;
}

CjguiInternalRendererStatus cjgui_internal_renderer_bind_caret_selection_transfer(
    uint64_t session,uint64_t transferId,uint64_t generation,
    uint64_t sequence,uint64_t previousSequence) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *capsule=ctx.selectionTransferCapsule;
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        CjguiCaretInputBranch *branch=active.caretInputBranch;
        CjguiCaretInputSnapshot *source=branch.result;
        uint32_t state=0;
        if (getenv("CJGUI_TRACE_IME_PUMP") && strcmp(getenv("CJGUI_TRACE_IME_PUMP"),"1")==0) {
            uint64_t mask=0;
#define CJGUI_BIND_DIAG(bit, condition) do { if (!(condition)) mask |= UINT64_C(1)<<(bit); } while(0)
            CJGUI_BIND_DIAG(0,capsule && capsule.transferId==transferId && ctx.selectionTransferId==transferId);
            CJGUI_BIND_DIAG(1,active && branch.valid && ctx.caretInputBranch==branch);
            CJGUI_BIND_DIAG(2,generation==ctx.sessionGeneration && active.inputSessionGeneration==generation);
            CJGUI_BIND_DIAG(3,sequence && active.inputSequence==sequence && active.inputPreviousSequence==previousSequence);
            CJGUI_BIND_DIAG(4,branch.settledSequence==previousSequence && previousSequence!=UINT64_MAX && sequence==previousSequence+1);
            CJGUI_BIND_DIAG(5,CjguiCaretSnapshotMatchesActual(ctx,source));
            CJGUI_BIND_DIAG(6,capsule.proxy==source.proxy);
            CJGUI_BIND_DIAG(7,capsule.aProxyGeneration==source.proxyGeneration);
            CJGUI_BIND_DIAG(8,capsule.aSelectionRevision==source.selectionRevision);
            CJGUI_BIND_DIAG(9,capsule.aOwnedTextSessionBindingEpoch==source.candidate.bindingEpoch);
            CJGUI_BIND_DIAG(10,capsule.aNodeId==source.candidate.nodeId && capsule.aResourceId==source.candidate.resourceId);
            CJGUI_BIND_DIAG(11,capsule.aObservedAckSequence==source.acceptedSequence && capsule.aObservedAckVersion==source.acceptedVersion);
            CJGUI_BIND_DIAG(12,!active.caretEditApplied || (capsule.bInputBasis && capsule.bInputBasis.candidate.ownerVersion==active.caretEditAfterVersion && capsule.bInputBasis.candidate.contextEpoch==source.candidate.contextEpoch && capsule.bInputBasis.candidate.windowInstanceToken==source.candidate.windowInstanceToken));
            CJGUI_BIND_DIAG(13,NSEqualRanges(capsule.aSelection,source.selection));
            CJGUI_BIND_DIAG(14,CjguiSelectionTransferCellState(session,transferId,&state,NULL) && state==CJGUI_SELECTION_TRANSFER_PREPARING);
#undef CJGUI_BIND_DIAG
            CjguiInstalledRangeState *actual=ctx.installedRangeBasis;
            NSString *signature=[NSString stringWithFormat:@"%llu:%llu:%llu:%llu:%llu:%llu",generation,sequence,previousSequence,mask,source.candidate.nonce,actual.candidate.nonce];
            if(ctx.caretAssociationTraceCount<16 && ![ctx.caretAssociationTraceSignature isEqualToString:signature]) {
                ctx.caretAssociationTraceSignature=signature;ctx.caretAssociationTraceCount++;
                fprintf(stderr,"CJGUI_CARET_ASSOCIATION generation=%llu sequence=%llu previous=%llu mask=%llu active_sequence=%llu active_previous=%llu settled=%llu origin_nonce=%llu result_nonce=%llu result_binding=%llu result_node=%llu result_proxy=%llu result_revision=%llu result_ack=%llu result_version=%lld result_selection=%lu:%lu capsule_nonce=%llu capsule_binding=%llu capsule_node=%llu capsule_proxy=%llu capsule_revision=%llu capsule_ack=%llu capsule_version=%lld capsule_selection=%lu:%lu actual_nonce=%llu actual_binding=%llu actual_node=%llu actual_proxy=%llu actual_revision=%llu actual_ack=%llu actual_version=%lld\n",
                    generation,sequence,previousSequence,mask,active.inputSequence,active.inputPreviousSequence,branch.settledSequence,branch.origin.candidate.nonce,
                    source.candidate.nonce,source.candidate.bindingEpoch,source.candidate.nodeId,source.proxyGeneration,source.selectionRevision,source.acceptedSequence,source.acceptedVersion,(unsigned long)source.selection.location,(unsigned long)source.selection.length,
                    capsule.aInstalledRangeBasis.candidate.nonce,capsule.aOwnedTextSessionBindingEpoch,capsule.aNodeId,capsule.aProxyGeneration,capsule.aSelectionRevision,capsule.aObservedAckSequence,capsule.aObservedAckVersion,(unsigned long)capsule.aSelection.location,(unsigned long)capsule.aSelection.length,
                    actual.candidate.nonce,actual.candidate.bindingEpoch,actual.candidate.nodeId,ctx.installedRangeProxyGeneration,ctx.composableSceneOverlay.installedRangeSelectionRevision,ctx.installedRangeObservedAckSequence,ctx.installedRangeObservedAckVersion);
            }
        }
        if(!capsule || capsule.transferId!=transferId || ctx.selectionTransferId!=transferId ||
            !active || !branch.valid || ctx.caretInputBranch!=branch ||
            generation!=ctx.sessionGeneration || active.inputSessionGeneration!=generation ||
            !sequence || active.inputSequence!=sequence || active.inputPreviousSequence!=previousSequence ||
            branch.settledSequence!=previousSequence || previousSequence==UINT64_MAX ||
            sequence!=previousSequence+1 || !CjguiCaretSnapshotMatchesActual(ctx,source) ||
            capsule.proxy!=source.proxy || capsule.aProxyGeneration!=source.proxyGeneration ||
            capsule.aSelectionRevision!=source.selectionRevision ||
            capsule.aOwnedTextSessionBindingEpoch!=source.candidate.bindingEpoch ||
            capsule.aNodeId!=source.candidate.nodeId || capsule.aResourceId!=source.candidate.resourceId ||
            capsule.aObservedAckSequence!=source.acceptedSequence ||
            capsule.aObservedAckVersion!=source.acceptedVersion ||
            (active.caretEditApplied && (!capsule.bInputBasis ||
                capsule.bInputBasis.candidate.ownerVersion!=active.caretEditAfterVersion ||
                capsule.bInputBasis.candidate.contextEpoch!=source.candidate.contextEpoch ||
                capsule.bInputBasis.candidate.windowInstanceToken!=source.candidate.windowInstanceToken)) ||
            !NSEqualRanges(capsule.aSelection,source.selection) ||
            !CjguiSelectionTransferCellState(session,transferId,&state,NULL) ||
            state!=CJGUI_SELECTION_TRANSFER_PREPARING)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(capsule.caretInputBranch &&
            (capsule.caretInputBranch!=branch || capsule.caretInputSequence!=sequence))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#ifdef CJGUI_INTERNAL_TESTING
        if(ctx.testCaretBindRejectOnce) {
            ctx.testCaretBindRejectOnce=NO;ctx.testCaretConfirmationHoldCount++;
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
#endif
        capsule.caretInputBranch=branch;capsule.caretInputSequence=sequence;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_bind_caret_projection_transfer(
    uint64_t session,uint64_t transferId,uint64_t generation,uint64_t sequence,uint64_t previousSequence) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiInternalRendererStatus status=cjgui_internal_renderer_bind_caret_selection_transfer(
            session,transferId,generation,sequence,previousSequence);
        if(status!=CJGUI_INTERNAL_RENDERER_OK)return status;
        CjguiSelectionTransferCapsule *c=ctx.selectionTransferCapsule;
        CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
        if(!c.candidateSceneTransfer || c.ownerHandoff || active.caretEditApplied ||
            active.kind!=CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
            !([active.formText isEqualToString:@"left"] || [active.formText isEqualToString:@"right"] ||
              [active.formText isEqualToString:@"up"] || [active.formText isEqualToString:@"down"] ||
              (active.residentCaretSource && ([active.formText isEqualToString:@"deleteBackward"] ||
                                             [active.formText isEqualToString:@"deleteForward"]))))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        c.caretProjectionSource=active.caretInputBranch.result;
        if(!CjguiCaretProjectionSourceIsCurrent(ctx,c)) {
            c.caretProjectionSource=nil;return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static void CjguiRecordCaretProjectionInstalledCommit(CJGuiInternalSession *ctx,CjguiSelectionTransferCapsule *c) {
    if(!c.caretProjectionSource)return;
    CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
    CjguiCaretInputBranch *branch=c.caretInputBranch;
    CjguiCaretInputSnapshot *a=c.caretProjectionSource;
    uint32_t state=0;uint8_t cancelled=0;
    CjguiCaretInputSnapshot *b=CjguiCaptureCaretInputSnapshot(ctx);
    if(!c.candidateSceneTransfer || !branch.valid || branch!=ctx.caretInputBranch || branch!=active.caretInputBranch ||
        branch.result!=a || active.caretEditApplied || c.caretInputSequence!=active.inputSequence ||
        active.inputSessionGeneration!=ctx.sessionGeneration || branch.settledSequence!=active.inputPreviousSequence ||
        !CjguiSelectionTransferCellState(ctx.rendererSessionToken,c.transferId,&state,&cancelled) ||
        state!=CJGUI_SELECTION_TRANSFER_COMMITTED || cancelled || !b || b.candidate.nonce!=c.transferId ||
        b.acceptedVersion!=a.acceptedVersion || b.candidate.contextEpoch!=a.candidate.contextEpoch ||
        b.candidate.windowInstanceToken!=a.candidate.windowInstanceToken ||
        b.proxyGeneration!=c.bInputBasis.proxyGeneration || b.selectionRevision!=c.bInputBasis.selectionRevision ||
        !CjguiCaretSnapshotMatchesActual(ctx,b))return;
    // Original producer, origin, sequence, settledSequence and held suffix do
    // not change. Only this same logical choice's real installed proxy moved.
    branch.result=b;
    if (active.residentCaretSource) active.residentProjectionResult=b;
    if(getenv("CJGUI_TRACE_IME_PUMP") && strcmp(getenv("CJGUI_TRACE_IME_PUMP"),"1")==0)
        fprintf(stderr,"CJGUI_CARET_PROJECTION_COMMITTED sequence=%llu previous=%llu settled=%llu origin_nonce=%llu A=%llu B=%llu owner=%lld\n",
            (unsigned long long)active.inputSequence,(unsigned long long)active.inputPreviousSequence,
            (unsigned long long)branch.settledSequence,(unsigned long long)branch.origin.candidate.nonce,
            (unsigned long long)a.candidate.nonce,(unsigned long long)b.candidate.nonce,(long long)b.acceptedVersion);
}

static BOOL CjguiPendingSelectionKeyIsDeclaredHistory(CJGuiInternalSession *ctx,NSEvent *event) {
    if(event.type!=NSEventTypeKeyDown || event.keyCode!=6 ||
        !(event.modifierFlags & NSEventModifierFlagCommand) ||
        (event.modifierFlags & (NSEventModifierFlagControl | NSEventModifierFlagOption))) return NO;
    NSString *history=(event.modifierFlags & NSEventModifierFlagShift)
        ? @"shortcut:shift+command+z" : @"shortcut:command+z";
    CJGuiInternalComposableSceneNode *active=[ctx.composableSceneOverlay activeFocusableNode];
    if(!active) return NO;
    // Chord reservation deliberately includes disabled declarations. This
    // dependency needs the enabled original command, before its producer
    // freezes its command source into the existing FIFO item. Legacy text
    // history declarations have no structural target token; their owner
    // authority comes from the separately checked installed prefix proof.
    for(CJGuiInternalComposableCommandMenuItem *entry in CjguiPublishedCommandSourceItems(ctx))
        if(entry.enabled && entry.focusScope==active.node.inputScope &&
            [entry.shortcut isEqualToString:history]) return YES;
    return NO;
}

static BOOL CjguiPendingSelectionInputFollowsCaretOwner(CJGuiInternalSession *ctx,
    CjguiSelectionTransferCapsule *capsule,uint32_t kind,id payload) {
    CJGuiInternalQueuedInteraction *active=ctx.activeCaretNavigation;
    CjguiCaretInputBranch *branch=capsule.caretInputBranch;
    if(!branch || !branch.valid || branch!=ctx.caretInputBranch || branch!=active.caretInputBranch ||
        capsule.caretInputSequence!=active.inputSequence ||
        active.inputSessionGeneration!=ctx.sessionGeneration ||
        branch.lastProducedSequence<=branch.settledSequence ||
        !CjguiCaretSnapshotMatchesActual(ctx,branch.result)) return NO;
    if(kind==2 || kind==3) return YES; // insert/marked callbacks retain their actual source below.
    if(kind==5 && [payload isEqual:@"selectAll"] &&
        ctx.composableSceneOverlay.activeNodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT)
        return YES;
    if(kind!=1 || ![payload isKindOfClass:[NSEvent class]]) return NO;
    NSEvent *event=payload;
    // An ordinary declared Undo/Redo is the same relative owner FIFO as its
    // predecessor. Keep it behind that command's bound Pending installation;
    // unrelated command/control/option actions still supersede the choice.
    if(CjguiPendingSelectionKeyIsDeclaredHistory(ctx,event)) return YES;
    if((event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl))!=0)
        return NO;
    // Relative arrows AND the delete keys join the native caret FIFO: both are
    // ordinary NAVIGATE intents whose target caret is exactly the dequeued
    // navigation this installation belongs to, so neither may cancel it.
    // Printable/line-break input reaches insertText/setMarkedText, which
    // reserves its bounded After copy before mutating any proxy. Other actions
    // still supersede this choice, and an unbound (pointer/external) choice is
    // refused above, so this cannot certify a selection nobody asked for.
    return (event.keyCode>=123 && event.keyCode<=126) ||
        event.keyCode==51 || event.keyCode==117 ||
        CjguiEventCanProduceOrdinaryTextRange(event);
}

// Returns YES when this producer must stop before changing the A/B proxy.
// The atomic cell orders ordinary input against Finalizing; a retained payload
// is kept on the main-thread capsule and carries one native reference until
// replay has been dispatched after a verified A restoration.
// Consult only the actual accepted target; a prepared B cannot change A's
// write permission before acceptance. Fresh forbidden input is never retained.
static BOOL CjguiAcceptedTextWriteIsReadOnly(CJGuiInternalSession *ctx) {
    CJGuiInternalComposableSceneNode *node = [ctx.composableSceneOverlay activeFocusableNode];
    return node && node.node.isReadOnly != 0 &&
        (CjguiComposableNodeIsTextInput(node.node.nodeKind) ||
         node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT);
}
static BOOL CjguiNativeInputMutatesText(uint32_t kind, id payload) {
    if (kind == 2 || kind == 3 || kind == 4) return YES;
    if (kind != 1 || ![payload isKindOfClass:[NSEvent class]]) return NO;
    NSEvent *event = payload;
    if (event.type != NSEventTypeKeyDown) return NO;
    if (event.modifierFlags & NSEventModifierFlagCommand)
        return event.keyCode == 6 || event.keyCode == 7 || event.keyCode == 9;
    return event.keyCode == 51 || event.keyCode == 117 ||
        CjguiEventCanProduceOrdinaryTextRange(event);
}
static BOOL CjguiSelectionTransferDeferNativeInput(CJGuiInternalSession *ctx, uint32_t kind,
    id payload, NSRange selectedRange, NSRange replacementRange) {
    if (CjguiAcceptedTextWriteIsReadOnly(ctx) && CjguiNativeInputMutatesText(kind, payload)) return YES;
    if (!ctx || !ctx.selectionTransferId) return NO;
    CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
    if (!capsule || capsule.transferId != ctx.selectionTransferId) return NO;
    CjguiOwnerSelectionHandoff *ownerH=capsule.ownerHandoff;
    if(ownerH.valid && ownerH==ctx.ownerSelectionHandoff && !ownerH.completed) {
        BOOL follows=(kind==2 || kind==3);
        // A whole-owner selector follows this original root on either the
        // presentation adapter or its real bounded/empty editable source.
        // The shared phase proof below precedes any local selection mutation.
        if(kind==5 && [payload isEqual:@"selectAll"] &&
            CjguiInstalledRangeBasisMatchesActual(ctx,ctx.composableSceneOverlay)) follows=YES;
        if(kind==1 && [payload isKindOfClass:[NSEvent class]]) {
            NSEvent *key=payload;
            follows=key.type==NSEventTypeKeyDown &&
                !(key.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl)) &&
                ((key.keyCode>=123 && key.keyCode<=126) || key.keyCode==51 || key.keyCode==117 ||
                 CjguiEventCanProduceOrdinaryTextRange(key));
            // A real declared history key belongs to this sealed owner
            // prefix only while its exact B and original A proof survive.
            // Enqueue/stamp keeps the original event and predecessor; the
            // shared Present/Finalizing gate still waits for real completion.
            if(CjguiPendingSelectionKeyIsDeclaredHistory(ctx,key)) follows=YES;
        }
        const char *reason="none";
        CjguiOwnerProducerPhase phase=CjguiOwnerHandoffProducerPhase(ctx,ownerH,&reason);
        CjguiTraceOwnerProducerPhaseOnce(ctx,ownerH,phase,follows ? reason : "unrelated_native_choice",1);
        uint32_t rootState=0;
        if(follows && phase!=CjguiOwnerProducerInvalid &&
            CjguiSelectionTransferCellState(ctx.rendererSessionToken,capsule.transferId,&rootState,NULL) &&
            (rootState==CJGUI_SELECTION_TRANSFER_PENDING ||
             phase==CjguiOwnerProducerInstalledOwnB)) return NO;
        if(!follows || phase==CjguiOwnerProducerInvalid)
            CjguiRetireOwnerHandoff(ctx,ownerH,follows ? reason : "unrelated_native_choice");
    }
    uint32_t prefixState=0;
    if(CjguiSelectionTransferCellState(ctx.rendererSessionToken,ctx.selectionTransferId,&prefixState,NULL) &&
        prefixState==CJGUI_SELECTION_TRANSFER_PENDING &&
        CjguiPendingSelectionInputFollowsCaretOwner(ctx,capsule,kind,payload)) return NO;
    uint32_t admission = CJGUI_SELECTION_INPUT_STALE;
    CjguiInternalRendererStatus status = cjgui_internal_renderer_selection_transfer_admit_input(
        ctx.rendererSessionToken, ctx.selectionTransferId, &admission);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return NO;
    if (admission == CJGUI_SELECTION_INPUT_ALLOW) {
        // Pending was atomically aborted before this producer edits A. Retire
        // B immediately on main; a later prepare/install call cannot revive it.
        CjguiCancelSelectionTransferBPreparation(capsule);
        return NO;
    }
    if (admission == CJGUI_SELECTION_INPUT_RETAINED_CANCEL) {
        return CjguiSelectionTransferRetainInput(ctx, kind, payload, selectedRange, replacementRange);
    }
    if (admission == CJGUI_SELECTION_INPUT_RECOVERY_BLOCKED) {
        return CjguiSelectionTransferRetainInput(ctx, kind, payload, selectedRange, replacementRange);
    }
    return NO;
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_replay_input(
    uint64_t session, uint64_t transferId) {
    if (!transferId) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiSelectionTransferCapsule *capsule = ctx.selectionTransferCapsule;
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        if (!capsule || capsule.transferId != transferId || ctx.selectionTransferId != transferId ||
            !overlay || capsule.overlay != overlay || capsule.proxy != overlay.inputProxy ||
            capsule.recoveryFailed ||
            CjguiSelectionTransferCellState(session, transferId, NULL, NULL) == NO)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
        if (!CjguiSelectionTransferCellState(session, transferId, &state, NULL) ||
            state != CJGUI_SELECTION_TRANSFER_ABORTED)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CjguiCancelSelectionTransferBPreparation(capsule);
        // Pending can be defeated by an A input which is then legally handled.
        // With nothing held, retiring a decision must not restore or compare
        // away that newer input. No proxy mutation occurs in this branch.
        if (capsule.retainedInputs.count == 0) {
            if (capsule.preparedOverlay && capsule.preparedOverlay.inputProxy != overlay.inputProxy) {
                [capsule.preparedOverlay.inputScrollProxy removeFromSuperview];
                capsule.preparedOverlay.inputProxy.delegate=nil;
                ((CJGuiInternalComposableInputProxy *)capsule.preparedOverlay.inputProxy).composableOverlay=nil;
            }
            CjguiOwnerSelectionHandoff *h = capsule.ownerHandoff;
            // Retire the aborted paint choice while the acknowledged range
            // edit still owns the installed A. The same handoff can then
            // bind a fresh choice before the next original key.
            if (h == ctx.ownerSelectionHandoff && h.rangeNonce &&
                h.transferId == transferId && !h.installedB && !h.installedBCommitted &&
                ctx.selectionTransferCapsule == capsule && ctx.selectionTransferId == transferId &&
                CjguiOwnerHandoffAuthorizesCandidateSource(ctx, h.afterVersion, h.choiceRevision)) {
                h.transferId = 0;
                capsule.ownerHandoff = nil;
            }
            ctx.selectionTransferCapsule = nil;
            ctx.selectionTransferId = 0;
            return cjgui_internal_renderer_selection_transfer_release(session, transferId);
        }
        if (ctx.composableSceneVersion != capsule.aSceneVersion ||
            overlay.activeNodeId != capsule.aNodeId || overlay.activeProjectionVersion != capsule.aProjectionVersion ||
            overlay.activeNodeResourceId != capsule.aResourceId || overlay.activeNodeKind != capsule.aNodeKind ||
            ctx.window.firstResponder != capsule.firstResponder ||
            !NSEqualRanges(capsule.proxy.selectedRange, capsule.aSelection))
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        NSData *actual = [capsule.proxy.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        NSData *expected = [capsule.aBody.string dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
        if (!actual || !expected || ![actual isEqualToData:expected])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        for (CjguiSelectionTransferRetainedInput *input in [capsule.retainedInputs copy]) {
            if (input.kind == 1) CjguiEarlyKeyTrace(ctx, input.payload, "transfer_replay", state);
            if (input.kind == 1 && [input.payload isKindOfClass:[NSEvent class]]) {
                [NSApp sendEvent:(NSEvent *)input.payload];
            } else if (input.kind == 2) {
                [capsule.proxy setSelectedRange:input.baseSelection];
                [capsule.proxy insertText:input.payload replacementRange:input.replacementRange];
            } else if (input.kind == 3) {
                [capsule.proxy setSelectedRange:input.baseSelection];
                [capsule.proxy setMarkedText:input.payload selectedRange:input.selectedRange
                    replacementRange:input.replacementRange];
            } else if (input.kind == 4) {
                [capsule.proxy setSelectedRange:input.baseSelection];
                [capsule.proxy insertText:input.payload replacementRange:input.replacementRange];
            } else if (input.kind == 5) {
                [capsule.proxy selectAll:nil];
            } else {
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
            }
            (void)cjgui_internal_renderer_selection_transfer_release(session, transferId);
        }
        [capsule.retainedInputs removeAllObjects];
        capsule.retainedInputBytes = 0;
        if (capsule.preparedOverlay && capsule.preparedOverlay.inputProxy != ctx.composableSceneOverlay.inputProxy) {
            [capsule.preparedOverlay.inputScrollProxy removeFromSuperview];
            capsule.preparedOverlay.inputProxy.delegate=nil;
            ((CJGuiInternalComposableInputProxy *)capsule.preparedOverlay.inputProxy).composableOverlay=nil;
        }
        ctx.selectionTransferCapsule = nil;
        ctx.selectionTransferId = 0;
        (void)cjgui_internal_renderer_selection_transfer_release(session, transferId); // native capsule reference
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static CjguiInternalRendererStatus CjguiDiscardSelectionTransferCapsuleOnMain(
    CJGuiInternalSession *ctx, CjguiSelectionTransferCapsule *capsule,
    uint64_t transferId, uint64_t generation) {
        if (!CjguiIsMainThread()) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        uint64_t session = ctx.rendererSessionToken;
        if (!ctx || !capsule || !transferId || !generation || ctx.destroyed ||
            CjguiLookupSession(session) != ctx || ctx.sessionGeneration != generation ||
            ctx.selectionTransferCapsule != capsule || ctx.selectionTransferId != transferId)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        uint64_t discardPhase = CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_BEGIN, 338, 0);
        @try {
        uint32_t state = CJGUI_SELECTION_TRANSFER_EMPTY;
        if (!capsule || capsule.transferId != transferId || ctx.selectionTransferId != transferId ||
            !CjguiSelectionTransferCellState(session, transferId, &state, NULL) ||
            state != CJGUI_SELECTION_TRANSFER_COMMITTED || capsule.retainedInputs.count != 0)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        // After commit, A's private view has no remaining input or rollback
        // duty. Keep its layout graph available to any retained painter, but
        // detach the view so releasing its scroll hierarchy cannot trigger
        // layout for the old screen on AppKit's main thread.
        if (capsule.aNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            capsule.aBody.length >= 1024) {
            CJGuiInternalComposableSceneOverlay *retired = capsule.bPreparation.preparedOverlay ?: capsule.preparedOverlay;
            CJGuiInternalComposableInputProxy *proxy = (id)retired.inputProxy;
            NSTextView *active = ctx.composableSceneOverlay.inputProxy;
            NSTextContainer *container = proxy.textContainer;
            if (proxy && proxy == capsule.proxy && proxy != active && proxy != ctx.window.firstResponder &&
                container.textView == proxy && container != active.textContainer &&
                proxy.layoutManager != active.layoutManager) {
                proxy.delegate = nil;
                proxy.composableOverlay = nil;
                container.textView = nil;
                if (getenv("CJGUI_TEXT_PREPARE_TRACE"))
                    fprintf(stderr, "CJGUI_RETIRED_MULTILINE_VIEW_DETACHED transfer=%llu\n",
                        (unsigned long long)transferId);
            }
        }
        CjguiCancelSelectionTransferBPreparation(capsule);
        if (capsule.preparedOverlay && capsule.preparedOverlay.inputProxy != ctx.composableSceneOverlay.inputProxy) {
            [capsule.preparedOverlay.inputScrollProxy removeFromSuperview];
            capsule.preparedOverlay.inputProxy.delegate=nil;
            ((CJGuiInternalComposableInputProxy *)capsule.preparedOverlay.inputProxy).composableOverlay=nil;
        }
        // AppKit teardown may re-enter. The captured strong capsule is ours;
        // never clear a replacement context/capsule or release its cell.
        if (ctx.destroyed || CjguiLookupSession(session) != ctx ||
            ctx.sessionGeneration != generation || ctx.selectionTransferCapsule != capsule ||
            ctx.selectionTransferId != transferId)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        ctx.selectionTransferCapsule = nil;
        ctx.selectionTransferId = 0;
        return cjgui_internal_renderer_selection_transfer_release(session, transferId);
        } @finally {
            CjguiSelectionMainPhase(ctx, capsule, CJGUI_OWNER_TRACE_PHASE_END, 338, discardPhase);
        }
}

CjguiInternalRendererStatus cjgui_internal_renderer_selection_transfer_discard_capsule(
    uint64_t session, uint64_t transferId) {
    if (!transferId) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        return CjguiDiscardSelectionTransferCapsuleOnMain(ctx, ctx.selectionTransferCapsule,
            transferId, ctx.sessionGeneration);
    });
}


static CjguiInternalRendererStatus CjguiReadActiveInstalledRangeReceiptOnMain(
    CJGuiInternalSession *ctx, uint64_t nonce, CjguiInternalInstalledRangeReceipt *outReceipt) {
    CjguiInstalledRangeState *state = ctx.installedRangeBasis;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!state || state.candidate.nonce != nonce || !state.active || state.chainClosed ||
        !overlay || !CjguiInstalledRangeBasisMatchesActual(ctx, overlay) ||
        ctx.installedRangeReservation || ctx.claimedInstalledRangeIntent || ctx.pumpedInstalledRangeIntent ||
        ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
        overlay.inputProxy.hasMarkedText || overlay.compositionTerminalInFlight ||
        overlay.sourceInputParked || overlay.installedRangeSelectionRevision == UINT64_MAX)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    NSData *actual = [overlay.inputProxy.string dataUsingEncoding:NSUTF8StringEncoding
        allowLossyConversion:NO];
    if (!actual || ![actual isEqualToData:state.sourceUtf8] ||
        state.candidate.sourceEndByte < state.candidate.sourceStartByte ||
        state.candidate.sourceEndByte - state.candidate.sourceStartByte != actual.length)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
        if (CjguiQueuedCaretSuccessorOfInflight(ctx,queued)) continue;
        if (queued.nodeId == state.candidate.nodeId && queued.resourceId == state.candidate.resourceId &&
            queued.projectionVersion == state.candidate.installedSceneVersion &&
            (queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
             queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED ||
             queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
             queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION ||
             queued.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE))
            return CJGUI_INTERNAL_RENDERER_PRESENT_PENDING;
    }
    CjguiInternalInstalledRangeCandidate c = state.candidate;
    outReceipt->nonce = c.nonce;
    outReceipt->rendererSessionGeneration = c.rendererSessionGeneration;
    outReceipt->windowInstanceToken = c.windowInstanceToken;
    outReceipt->bindingEpoch = c.bindingEpoch;
    outReceipt->contextEpoch = c.contextEpoch;
    outReceipt->mirrorRevision = c.mirrorRevision;
    outReceipt->ownerVersion = c.ownerVersion;
    outReceipt->installedSceneVersion = c.installedSceneVersion;
    outReceipt->nodeId = c.nodeId;
    outReceipt->resourceId = c.resourceId;
    outReceipt->sourceStartByte = c.sourceStartByte;
    outReceipt->sourceEndByte = c.sourceEndByte;
    outReceipt->proxyGeneration = state.proxyGeneration;
    outReceipt->selectionRevision = overlay.installedRangeSelectionRevision;
    outReceipt->actualSelectionStart16 = (uint32_t)MIN(overlay.inputProxy.selectedRange.location, UINT32_MAX);
    outReceipt->actualSelectionEnd16 = (uint32_t)MIN(NSMaxRange(overlay.inputProxy.selectedRange), UINT32_MAX);
    outReceipt->acceptedSequence = ctx.installedRangeObservedAckSequence;
    outReceipt->acceptedVersion = ctx.installedRangeObservedAckVersion >= 0
        ? ctx.installedRangeObservedAckVersion : c.ownerVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_installed_range_active_receipt(
    uint64_t session, uint64_t nonce, CjguiInternalInstalledRangeReceipt *outReceipt) {
    if (!nonce || !outReceipt) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(outReceipt, 0, sizeof(*outReceipt));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        return CjguiReadActiveInstalledRangeReceiptOnMain(ctx, nonce, outReceipt);
    });
}

// Pure read: current accepted capture and historical resident installation are
// checked in one main-thread observation. The receipt's installedScene stays
// historical; this does not renew, arm or authorize any owner choice.
CjguiInternalRendererStatus cjgui_internal_renderer_unchanged_capture_receipt(
    uint64_t session, uint64_t nonce, uint64_t acceptedScene, uint64_t gesture,
    uint64_t nodeId, int64_t resourceId, uint64_t captureBinding,
    CjguiInternalInstalledRangeReceipt *outReceipt) {
    if (!nonce || !acceptedScene || !gesture || !nodeId || !captureBinding || !outReceipt)
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    memset(outReceipt, 0, sizeof(*outReceipt));
    return CjguiInstalledRangeRunOnMainNamed(session,__func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CJGuiInternalComposableSceneOverlay *o = ctx.composableSceneOverlay;
        if (ctx.closeRequested || ctx.composableSceneVersion != acceptedScene ||
            !o.pointerCaptureActive || o.pointerCaptureGestureEpoch != gesture ||
            o.pointerCaptureNodeId != nodeId || o.pointerCaptureResourceId != resourceId ||
            o.pointerCaptureNodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
            o.pointerCaptureContinuation || ctx.ownerSelectionHandoff)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CJGuiInternalComposableSceneNode *target = nil;
        for (CJGuiInternalComposableSceneNode *n in o.nodes) {
            if (n.node.nodeId == nodeId && n.node.resourceId == resourceId) { target=n; break; }
        }
        if (!target || target.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
            target.node.acceptedBindingEpoch != captureBinding ||
            target.node.semanticIncarnation != ctx.selectionReceiptFocusSemanticIncarnation ||
            ![(target.semanticId ?: @"") isEqualToString:ctx.selectionReceiptFocusSemanticId ?: @""] ||
            ![(target.semanticBindingKey ?: @"") isEqualToString:ctx.selectionReceiptFocusSemanticBindingKey ?: @""] ||
            ![[target.value dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO]
                isEqualToData:ctx.installedRangeBasis.sourceUtf8])
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        return CjguiReadActiveInstalledRangeReceiptOnMain(ctx, nonce, outReceipt);
    });
}


@implementation CJGuiInternalComposableSceneOverlay

#include "cjgui_macos_pointer_continuation.inc"

- (BOOL)activateInputHost {
    if (self.detachedSourcePreparation || !self.window || self.inputHost.window != self.window) return NO;
    if (CjguiInputProxyIsFirstResponder(self)) return YES;
    return [self.window makeFirstResponder:self.inputHost] && CjguiInputProxyIsFirstResponder(self);
}
// Both graphs remain strongly held. No AppKit setter, allocation, notification,
// delegate callback or resource destruction is allowed in this publication.
- (void)swapPrivateInputGraphWith:(CJGuiInternalComposableSceneOverlay *)other {
    __typeof__(_activeNodeIndex) old_activeNodeIndex = _activeNodeIndex; _activeNodeIndex = other->_activeNodeIndex; other->_activeNodeIndex = old_activeNodeIndex;
    __typeof__(_activeNodeId) old_activeNodeId = _activeNodeId; _activeNodeId = other->_activeNodeId; other->_activeNodeId = old_activeNodeId;
    __typeof__(_activeProjectionVersion) old_activeProjectionVersion = _activeProjectionVersion; _activeProjectionVersion = other->_activeProjectionVersion; other->_activeProjectionVersion = old_activeProjectionVersion;
    __typeof__(_activeNodeResourceId) old_activeNodeResourceId = _activeNodeResourceId; _activeNodeResourceId = other->_activeNodeResourceId; other->_activeNodeResourceId = old_activeNodeResourceId;
    __typeof__(_activeNodeKind) old_activeNodeKind = _activeNodeKind; _activeNodeKind = other->_activeNodeKind; other->_activeNodeKind = old_activeNodeKind;
    __typeof__(_multilineScrollOffset) old_multilineScrollOffset = _multilineScrollOffset; _multilineScrollOffset = other->_multilineScrollOffset; other->_multilineScrollOffset = old_multilineScrollOffset;
    __typeof__(_activeTextLayoutSignature) old_activeTextLayoutSignature = _activeTextLayoutSignature; _activeTextLayoutSignature = other->_activeTextLayoutSignature; other->_activeTextLayoutSignature = old_activeTextLayoutSignature;
    __typeof__(_activeTextAttributeSignature) old_activeTextAttributeSignature = _activeTextAttributeSignature; _activeTextAttributeSignature = other->_activeTextAttributeSignature; other->_activeTextAttributeSignature = old_activeTextAttributeSignature;
    __typeof__(_activeTextBaseFont) old_activeTextBaseFont = _activeTextBaseFont; _activeTextBaseFont = other->_activeTextBaseFont; other->_activeTextBaseFont = old_activeTextBaseFont;
    __typeof__(_inputProxyAssignedBaseFont) old_inputProxyAssignedBaseFont = _inputProxyAssignedBaseFont; _inputProxyAssignedBaseFont = other->_inputProxyAssignedBaseFont; other->_inputProxyAssignedBaseFont = old_inputProxyAssignedBaseFont;
    __typeof__(_activeTextFallbackRunsDirty) old_activeTextFallbackRunsDirty = _activeTextFallbackRunsDirty; _activeTextFallbackRunsDirty = other->_activeTextFallbackRunsDirty; other->_activeTextFallbackRunsDirty = old_activeTextFallbackRunsDirty;
    __typeof__(_activeTextFallbackNeedsFullRefresh) old_activeTextFallbackNeedsFullRefresh = _activeTextFallbackNeedsFullRefresh; _activeTextFallbackNeedsFullRefresh = other->_activeTextFallbackNeedsFullRefresh; other->_activeTextFallbackNeedsFullRefresh = old_activeTextFallbackNeedsFullRefresh;
    __typeof__(_activeTextFallbackHasDirtyRange) old_activeTextFallbackHasDirtyRange = _activeTextFallbackHasDirtyRange; _activeTextFallbackHasDirtyRange = other->_activeTextFallbackHasDirtyRange; other->_activeTextFallbackHasDirtyRange = old_activeTextFallbackHasDirtyRange;
    __typeof__(_activeTextFallbackDirtyRange) old_activeTextFallbackDirtyRange = _activeTextFallbackDirtyRange; _activeTextFallbackDirtyRange = other->_activeTextFallbackDirtyRange; other->_activeTextFallbackDirtyRange = old_activeTextFallbackDirtyRange;
    __typeof__(_activeTextFallbackHasPendingEdit) old_activeTextFallbackHasPendingEdit = _activeTextFallbackHasPendingEdit; _activeTextFallbackHasPendingEdit = other->_activeTextFallbackHasPendingEdit; other->_activeTextFallbackHasPendingEdit = old_activeTextFallbackHasPendingEdit;
    __typeof__(_activeTextFallbackPendingEditRange) old_activeTextFallbackPendingEditRange = _activeTextFallbackPendingEditRange; _activeTextFallbackPendingEditRange = other->_activeTextFallbackPendingEditRange; other->_activeTextFallbackPendingEditRange = old_activeTextFallbackPendingEditRange;
    __typeof__(_activeTextLayoutNeedsVisibleGlyphs) old_activeTextLayoutNeedsVisibleGlyphs = _activeTextLayoutNeedsVisibleGlyphs; _activeTextLayoutNeedsVisibleGlyphs = other->_activeTextLayoutNeedsVisibleGlyphs; other->_activeTextLayoutNeedsVisibleGlyphs = old_activeTextLayoutNeedsVisibleGlyphs;
    __typeof__(_activeTextHasExactContentHeight) old_activeTextHasExactContentHeight = _activeTextHasExactContentHeight; _activeTextHasExactContentHeight = other->_activeTextHasExactContentHeight; other->_activeTextHasExactContentHeight = old_activeTextHasExactContentHeight;
    __typeof__(_activeTextKnownContentHeight) old_activeTextKnownContentHeight = _activeTextKnownContentHeight; _activeTextKnownContentHeight = other->_activeTextKnownContentHeight; other->_activeTextKnownContentHeight = old_activeTextKnownContentHeight;
    __typeof__(_activeTextHasScrollAnchor) old_activeTextHasScrollAnchor = _activeTextHasScrollAnchor; _activeTextHasScrollAnchor = other->_activeTextHasScrollAnchor; other->_activeTextHasScrollAnchor = old_activeTextHasScrollAnchor;
    __typeof__(_activeTextScrollAnchorCharacter) old_activeTextScrollAnchorCharacter = _activeTextScrollAnchorCharacter; _activeTextScrollAnchorCharacter = other->_activeTextScrollAnchorCharacter; other->_activeTextScrollAnchorCharacter = old_activeTextScrollAnchorCharacter;
    __typeof__(_activeTextScrollAnchorViewportOffset) old_activeTextScrollAnchorViewportOffset = _activeTextScrollAnchorViewportOffset; _activeTextScrollAnchorViewportOffset = other->_activeTextScrollAnchorViewportOffset; other->_activeTextScrollAnchorViewportOffset = old_activeTextScrollAnchorViewportOffset;
    __typeof__(_activeTextBodyGeneration) old_activeTextBodyGeneration = _activeTextBodyGeneration; _activeTextBodyGeneration = other->_activeTextBodyGeneration; other->_activeTextBodyGeneration = old_activeTextBodyGeneration;
    __typeof__(_activeTextAttributedGeneration) old_activeTextAttributedGeneration = _activeTextAttributedGeneration; _activeTextAttributedGeneration = other->_activeTextAttributedGeneration; other->_activeTextAttributedGeneration = old_activeTextAttributedGeneration;
    __typeof__(_activeTextRunsSignature) old_activeTextRunsSignature = _activeTextRunsSignature; _activeTextRunsSignature = other->_activeTextRunsSignature; other->_activeTextRunsSignature = old_activeTextRunsSignature;
    __typeof__(_activeTextVisibleParagraphEnd) old_activeTextVisibleParagraphEnd = _activeTextVisibleParagraphEnd; _activeTextVisibleParagraphEnd = other->_activeTextVisibleParagraphEnd; other->_activeTextVisibleParagraphEnd = old_activeTextVisibleParagraphEnd;
    __typeof__(_activeTextDirtyVisibleRectValid) old_activeTextDirtyVisibleRectValid = _activeTextDirtyVisibleRectValid; _activeTextDirtyVisibleRectValid = other->_activeTextDirtyVisibleRectValid; other->_activeTextDirtyVisibleRectValid = old_activeTextDirtyVisibleRectValid;
    __typeof__(_activeTextDirtyVisibleRect) old_activeTextDirtyVisibleRect = _activeTextDirtyVisibleRect; _activeTextDirtyVisibleRect = other->_activeTextDirtyVisibleRect; other->_activeTextDirtyVisibleRect = old_activeTextDirtyVisibleRect;
    __typeof__(_activeTextRangeLayoutCount) old_activeTextRangeLayoutCount = _activeTextRangeLayoutCount; _activeTextRangeLayoutCount = other->_activeTextRangeLayoutCount; other->_activeTextRangeLayoutCount = old_activeTextRangeLayoutCount;
    __typeof__(_activeTextFullLayoutCount) old_activeTextFullLayoutCount = _activeTextFullLayoutCount; _activeTextFullLayoutCount = other->_activeTextFullLayoutCount; other->_activeTextFullLayoutCount = old_activeTextFullLayoutCount;
    __typeof__(_activeTextTextureRetryKey) old_activeTextTextureRetryKey = _activeTextTextureRetryKey; _activeTextTextureRetryKey = other->_activeTextTextureRetryKey; other->_activeTextTextureRetryKey = old_activeTextTextureRetryKey;
    __typeof__(_activeTextTextureRetryCount) old_activeTextTextureRetryCount = _activeTextTextureRetryCount; _activeTextTextureRetryCount = other->_activeTextTextureRetryCount; other->_activeTextTextureRetryCount = old_activeTextTextureRetryCount;
    __typeof__(_activeTextTexturePreparationFailed) old_activeTextTexturePreparationFailed = _activeTextTexturePreparationFailed; _activeTextTexturePreparationFailed = other->_activeTextTexturePreparationFailed; other->_activeTextTexturePreparationFailed = old_activeTextTexturePreparationFailed;
    __typeof__(_sourceInputParked) old_sourceInputParked = _sourceInputParked; _sourceInputParked = other->_sourceInputParked; other->_sourceInputParked = old_sourceInputParked;
    __typeof__(_activeLocalEditAwaitingOwner) old_activeLocalEditAwaitingOwner = _activeLocalEditAwaitingOwner; _activeLocalEditAwaitingOwner = other->_activeLocalEditAwaitingOwner; other->_activeLocalEditAwaitingOwner = old_activeLocalEditAwaitingOwner;
    __typeof__(_activeLocalEditProjectionVersion) old_activeLocalEditProjectionVersion = _activeLocalEditProjectionVersion; _activeLocalEditProjectionVersion = other->_activeLocalEditProjectionVersion; other->_activeLocalEditProjectionVersion = old_activeLocalEditProjectionVersion;
    __typeof__(_activeLocalEditGeneration) old_activeLocalEditGeneration = _activeLocalEditGeneration; _activeLocalEditGeneration = other->_activeLocalEditGeneration; other->_activeLocalEditGeneration = old_activeLocalEditGeneration;
    __typeof__(_activeLocalEditSettledGeneration) old_activeLocalEditSettledGeneration = _activeLocalEditSettledGeneration; _activeLocalEditSettledGeneration = other->_activeLocalEditSettledGeneration; other->_activeLocalEditSettledGeneration = old_activeLocalEditSettledGeneration;
    __typeof__(_activeLocalEditProxy) old_activeLocalEditProxy = _activeLocalEditProxy; _activeLocalEditProxy = other->_activeLocalEditProxy; other->_activeLocalEditProxy = old_activeLocalEditProxy;
    __typeof__(_activeLocalEditBindingEpoch) old_activeLocalEditBindingEpoch = _activeLocalEditBindingEpoch; _activeLocalEditBindingEpoch = other->_activeLocalEditBindingEpoch; other->_activeLocalEditBindingEpoch = old_activeLocalEditBindingEpoch;
    __typeof__(_activeLocalEditNodeId) old_activeLocalEditNodeId = _activeLocalEditNodeId; _activeLocalEditNodeId = other->_activeLocalEditNodeId; other->_activeLocalEditNodeId = old_activeLocalEditNodeId;
    __typeof__(_activeLocalEditResourceId) old_activeLocalEditResourceId = _activeLocalEditResourceId; _activeLocalEditResourceId = other->_activeLocalEditResourceId; other->_activeLocalEditResourceId = old_activeLocalEditResourceId;
    __typeof__(_activeLocalEditNodeKind) old_activeLocalEditNodeKind = _activeLocalEditNodeKind; _activeLocalEditNodeKind = other->_activeLocalEditNodeKind; other->_activeLocalEditNodeKind = old_activeLocalEditNodeKind;
    __typeof__(_inputProxy) old_inputProxy = _inputProxy; _inputProxy = other->_inputProxy; other->_inputProxy = old_inputProxy;
    __typeof__(_inputScrollProxy) old_inputScrollProxy = _inputScrollProxy; _inputScrollProxy = other->_inputScrollProxy; other->_inputScrollProxy = old_inputScrollProxy;
    __typeof__(_multilineScrollOffsets) old_multilineScrollOffsets = _multilineScrollOffsets; _multilineScrollOffsets = other->_multilineScrollOffsets; other->_multilineScrollOffsets = old_multilineScrollOffsets;
    __typeof__(_multilineLayoutCache) old_multilineLayoutCache = _multilineLayoutCache; _multilineLayoutCache = other->_multilineLayoutCache; other->_multilineLayoutCache = old_multilineLayoutCache;
    __typeof__(_multilineLayoutCacheOrder) old_multilineLayoutCacheOrder = _multilineLayoutCacheOrder; _multilineLayoutCacheOrder = other->_multilineLayoutCacheOrder; other->_multilineLayoutCacheOrder = old_multilineLayoutCacheOrder;
}

- (void)setFrameOrigin:(NSPoint)newOrigin {
    BOOL changed=!NSEqualPoints(self.frame.origin,newOrigin);
    [super setFrameOrigin:newOrigin];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setFrameSize:(NSSize)newSize {
    BOOL changed=!NSEqualSizes(self.frame.size,newSize);
    [super setFrameSize:newSize];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setBoundsOrigin:(NSPoint)newOrigin {
    BOOL changed=!NSEqualPoints(self.bounds.origin,newOrigin);
    [super setBoundsOrigin:newOrigin];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setBoundsSize:(NSSize)newSize {
    BOOL changed=!NSEqualSizes(self.bounds.size,newSize);
    [super setBoundsSize:newSize];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setFrame:(NSRect)newFrame {
    BOOL changed=!NSEqualRects(self.frame,newFrame);
    [super setFrame:newFrame];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setBounds:(NSRect)newBounds {
    BOOL changed=!NSEqualRects(self.bounds,newBounds);
    [super setBounds:newBounds];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setFrameRotation:(CGFloat)rotation {
    BOOL changed=self.frameRotation!=rotation;
    [super setFrameRotation:rotation];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setFrameCenterRotation:(CGFloat)rotation {
    BOOL changed=self.frameCenterRotation!=rotation;
    [super setFrameCenterRotation:rotation];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)setBoundsRotation:(CGFloat)rotation {
    BOOL changed=self.boundsRotation!=rotation;
    [super setBoundsRotation:rotation];
    if(changed) CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    CjguiBumpCoordinateLifetimeForSession(self.session);
}
- (void)viewDidMoveToWindow {
    NSWindow *priorWindow=self.window;
    [super viewDidMoveToWindow];
    if(priorWindow!=self.window) CjguiBumpCoordinateLifetimeForSession(self.session);
    if (@available(macOS 14.0, *)) {
        if (!self.window) {
            [self.acceptedPaintDisplayLink invalidate];
            self.acceptedPaintDisplayLink = nil;
        }
    }
    if (self.window && self.acceptedScenePresentScheduled) [self armAcceptedScenePresent];
}
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    CjguiBumpCoordinateLifetimeForSession(self.session);
}

#include "cjgui_macos_caret_blink.inc"

- (void)dealloc {
    self.caretBlinkGeneration += 1;
    if (@available(macOS 14.0, *)) [self.acceptedPaintDisplayLink invalidate];
    if (self.dataTransferDragSessionActive) {
        self.dataTransferDragSessionActive = NO;
        if (gCjguiActiveDataTransferDragSessions > 0) gCjguiActiveDataTransferDragSessions -= 1;
    }
}
- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session {
    return [self initWithFrame:frame session:session sourceLayout:nil targetNode:nil typingAttributes:nil];
}

- (instancetype)initForSelectionBPreparationWithFrame:(NSRect)frame
    session:(CJGuiInternalSession *)session sourceLayout:(CjguiPreparedTextNodeLayout *)source
    targetNode:(CJGuiInternalComposableSceneNode *)node typingAttributes:(NSDictionary *)typingAttributes {
    if (!source || !source.container || !source.layoutManager || !source.storage || !node ||
        source.layoutManager.textStorage != source.storage ||
        source.layoutManager.textContainers.count != 1 || source.layoutManager.textContainers.firstObject != source.container)
        return nil;
    return [self initWithFrame:frame session:session sourceLayout:source targetNode:node
        typingAttributes:typingAttributes];
}

- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session
    sourceLayout:(CjguiPreparedTextNodeLayout *)source targetNode:(CJGuiInternalComposableSceneNode *)node
    typingAttributes:(NSDictionary *)typingAttributes {
    self = [super initWithFrame:frame]; if (!self) return nil;
    self.session = session; self.nodes = @[];
    self.accessibilityProjection = [[CjguiMacAccessibilityProjection alloc] initWithHost:self];
    self.activeNodeIndex = NSNotFound; self.activeNodeId = 0; self.activeProjectionVersion = 0;
    self.activeNodeResourceId = -1; self.activeNodeKind = 0; self.wantsLayer = NO;
    if (source) {
        // Establish private preparation ownership before creating any AppKit
        // adapter. No host, window responder, or drag service belongs to B.
        self.detachedSourcePreparation = YES;
        self.applyingProjection = YES;
    }
    self.caretBlinkVisible = YES;
    self.caretBlinkSelection = NSMakeRange(NSNotFound, 0);
    self.multilineScrollOffset = 0.0;
    self.multilineScrollOffsets = [NSMutableDictionary dictionary];
    self.multilineLayoutCache = [NSMutableDictionary dictionary];
    self.multilineLayoutCacheOrder = [NSMutableArray array];
    self.multilineLayoutCacheHighWater = 0;
    self.activeTextLayoutSignature = nil;
    self.activeTextLayoutNeedsVisibleGlyphs = NO;
    self.activeTextHasExactContentHeight = NO;
    self.activeTextKnownContentHeight = 0.0;
    self.activeTextHasScrollAnchor = NO;
    self.activeTextScrollAnchorCharacter = 0;
    self.activeTextScrollAnchorViewportOffset = 0.0;
    self.activeTextBodyGeneration = 0;
    self.activeTextAttributedGeneration = 0;
    self.activeTextRunsSignature = nil;
    self.activeTextVisibleParagraphEnd = 0;
    self.activeTextRangeLayoutCount = 0;
    self.activeTextFullLayoutCount = 0;
    self.multilineLayoutBuildCount = 0;
    self.multilineLayoutFullLayoutCount = 0;
    self.draggingNodeId = 0; self.draggingNodeResourceId = -1;
    self.draggingProjectionVersion = 0; self.draggingAnchor = 0;
    self.dataTransferHoverNodeId = 0; self.dataTransferHoverResourceId = -1;
    self.dataTransferHoverNodeKind = 0;
    self.lastDrawnProjectionVersion = 0;
    self.inputScrollProxy = [[CJGuiInternalTextInputScrollHost alloc] initWithFrame:NSMakeRect(-2, -2, 1, 1)];
    self.inputScrollProxy.drawsBackground = NO;
    self.inputScrollProxy.borderType = NSNoBorder;
    self.inputScrollProxy.hasVerticalScroller = YES;
    self.inputScrollProxy.autohidesScrollers = YES;
    self.inputScrollProxy.alphaValue = 0.01;
    if (source) {
        NSSize sourceSize = source.textRect.size;
        if (!isfinite(sourceSize.width) || !isfinite(sourceSize.height) ||
            sourceSize.width <= 0.0 || sourceSize.height <= 0.0) return nil;
        // Keep the hidden scroll host at the prepared viewport size before
        // assigning its document view. NSScrollView otherwise clamps a
        // non-resizable NSTextView to the generic 1x1 private-host frame.
        self.inputScrollProxy.frame = NSMakeRect(-2, -2, sourceSize.width, sourceSize.height);
        CJGuiInternalComposableInputProxy *proxy = [[CJGuiInternalComposableInputProxy alloc]
            initWithFrame:NSMakeRect(0, 0, sourceSize.width, sourceSize.height)
            textContainer:source.container];
        if (!proxy || proxy.textContainer != source.container || proxy.layoutManager != source.layoutManager ||
            proxy.textStorage != source.storage) return nil;
        proxy.frame = NSMakeRect(0, 0, sourceSize.width, sourceSize.height);
        proxy.minSize = sourceSize;
        proxy.maxSize = sourceSize;
        proxy.textContainerInset = NSZeroSize;
        proxy.editable = node.node.isReadOnly == 0;
        proxy.selectable = YES;
        proxy.verticallyResizable = NO;
        proxy.horizontallyResizable = NO;
        proxy.drawsBackground = NO;
        proxy.alphaValue = 0.01;
        CjguiConfigurePlainTextInputProxy(proxy);
        proxy.typingAttributes = [typingAttributes copy] ?: @{};
        self.inputProxy = proxy;
    } else {
        self.inputProxy = [[CJGuiInternalComposableInputProxy alloc] initWithFrame:NSMakeRect(0, 0, 1, 1)];
    }
    ((CJGuiInternalComposableInputProxy *)self.inputProxy).composableOverlay = self;
    self.inputProxy.delegate = self; self.inputProxy.drawsBackground = NO; self.inputProxy.alphaValue = 0.01;
    if (!source) self.inputProxy.editable = YES;
    self.inputProxy.selectable = YES;
    // This is a plain-text IME adapter, not a document editor surface. The
    // system's whole-document spelling/grammar/substitution passes add work
    // to every insert without contributing to the rendered projection or its
    // owner. Keep NSTextInputClient itself intact for marked text and
    // candidates, but disable those independent analysis features.
    // Undo/redo belongs to the Cangjie document owner. Retaining an AppKit
    // undo snapshot as well duplicates a long plain-text document for every
    // keystroke and creates a second, non-authoritative history.
    if (!source) {
        CjguiConfigurePlainTextInputProxy(self.inputProxy);
        self.inputProxy.textContainer.widthTracksTextView = YES;
        self.inputProxy.textContainer.lineFragmentPadding = 0.0;
        self.inputProxy.textContainer.maximumNumberOfLines = 1;
        self.inputProxy.textContainer.lineBreakMode = NSLineBreakByTruncatingTail;
        self.inputProxy.layoutManager.allowsNonContiguousLayout = YES;
        // The hidden input adapter has no pixels of its own to keep warm. Its
        // layout is requested explicitly by the composable viewport, candidate
        // and scroll paths; background realization here only competes with the
        // next input transaction.
        self.inputProxy.layoutManager.backgroundLayoutEnabled = NO;
    }
#ifdef CJGUI_INTERNAL_TESTING
    self.activeTextLayoutTrace = [[CJGuiInternalComposableActiveLayoutTrace alloc] init];
    self.testInputCallbackTrace = [[CJGuiInternalComposableInputCallbackTrace alloc] init];
    self.testUsesBoundedInputLayout = NO;
#endif
    self.inputScrollProxy.documentView = self.inputProxy;
    [self addSubview:self.inputScrollProxy];
    if (!source) {
        self.inputHost = [[CJGuiInternalComposableInputHost alloc] initWithFrame:NSMakeRect(-2, -2, 1, 1)];
        self.inputHost.composableOverlay = self;
        [self addSubview:self.inputHost];
        // `setNodesFromProjection` replaces this conservative initial type set
        // with the formats declared by the accepted Cangjie scene.
        [self registerForDraggedTypes:@[NSPasteboardTypeString]];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder {
    NSEvent *press = self.pressPreservingTextFocus;
    return !press || press != NSApp.currentEvent || !CjguiInputProxyIsFirstResponder(self);
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    // AppKit otherwise consumes the first click solely to activate this
    // window, before mouseDown can create its ordinary accepted-scene lease.
    // This is delivery policy only: the original event still enters the same
    // hit, focus, source, and press-admission paths. Private B graphs and
    // replaced/closed scenes are never eligible input consumers.
    CJGuiInternalSession *ctx = self.session;
    return ctx && !ctx.destroyed && !self.detachedSourcePreparation &&
        ctx.composableSceneOverlay == self && self.window == ctx.window &&
        ctx.composableSceneVersion != 0;
}
#include "cjgui_macos_ax_input_routing.inc"
- (NSString *)multilineLayoutIdentityForNode:(CJGuiInternalComposableSceneNode *)node {
    return [NSString stringWithFormat:@"%llu:%lld:%u",
            node.node.nodeId, node.node.resourceId, node.node.nodeKind];
}
- (NSString *)multilineLayoutCacheKeyForNode:(CJGuiInternalComposableSceneNode *)node
                                        value:(NSString *)value
                                 contentWidth:(CGFloat)contentWidth {
    CjguiInternalRendererComposableNode style = node.node;
    (void)value;
    // Cache ownership follows the stable component identity and layout
    // inputs, not a complete text snapshot. A new projection value is
    // applied to the retained NSTextStorage below; including the full value
    // here used to retain a history of whole documents and rebuild TextKit on
    // every sparse external replacement.
    //
    // `textAlpha` is deliberately absent: it is the DYNAMIC paint multiplier
    // applied once at encode time (CjguiEncodeMetalTexture), never a glyph or
    // style-owned colour. Baking it into this key used to rebuild the retained
    // TextKit graph on every opacity frame even though no glyph pixel changes.
    return [NSString stringWithFormat:@"%@:%.17g:%.17g:%u:%u:%.3f:%.3f:%.3f:%.17g:%.17g",
            [self multilineLayoutIdentityForNode:node],
            contentWidth, style.fontSize, style.fontWeight, style.fontFamily,
            style.textRed, style.textGreen, style.textBlue, style.letterSpacing, style.lineHeightPoints];
}
- (NSString *)activeTextLayoutSignatureForNode:(CJGuiInternalComposableSceneNode *)node contentWidth:(CGFloat)contentWidth {
    CjguiInternalRendererComposableNode value = node.node;
    // Glyph layout depends on the static colour channels (a real colour change
    // is a different glyph appearance) but NOT on `textAlpha`. The dynamic
    // alpha is a per-draw multiplier on the cached texture, so including it
    // here forced a full re-layout/re-raster/re-upload for a pure opacity
    // animation and, worse, baked the multiplier into the glyph pixels once
    // more (double multiplication at encode time).
    return [NSString stringWithFormat:@"%llu:%lld:%u:%.17g:%.17g:%u:%u:%.3f:%.3f:%.3f:%.17g:%.17g",
            value.nodeId, value.resourceId, value.nodeKind, contentWidth, value.fontSize,
            value.fontWeight, value.fontFamily, value.textRed, value.textGreen, value.textBlue,
            value.letterSpacing, value.lineHeightPoints];
}
- (NSString *)activeTextAttributeSignatureForNode:(CJGuiInternalComposableSceneNode *)node {
    CjguiInternalRendererComposableNode value = node.node;
    // Attribute-affecting fields only (font and static colour). The dynamic
    // `textAlpha` never enters this signature, so a pure opacity change cannot
    // trigger a whole-document `setAttributes:` rewrite. Style runs keep their
    // own style-owned colour/alpha and are tracked by their runs signature.
    return [NSString stringWithFormat:@"%llu:%lld:%u:%.17g:%u:%u:%.3f:%.3f:%.3f:%.17g:%.17g",
            value.nodeId, value.resourceId, value.nodeKind, value.fontSize,
            value.fontWeight, value.fontFamily, value.textRed, value.textGreen, value.textBlue,
            value.letterSpacing, value.lineHeightPoints];
}
- (void)touchMultilineLayoutCacheKey:(NSString *)key {
    [self.multilineLayoutCacheOrder removeObject:key];
    [self.multilineLayoutCacheOrder addObject:key];
}
- (CJGuiInternalComposableMultilineLayoutCacheEntry *)cachedMultilineLayoutForNode:(CJGuiInternalComposableSceneNode *)node
                                                                               value:(NSString *)value
                                                                          attributes:(NSDictionary *)attributes
                                                                        contentWidth:(CGFloat)contentWidth {
    NSString *key = [self multilineLayoutCacheKeyForNode:node value:value contentWidth:contentWidth];
    CJGuiInternalComposableMultilineLayoutCacheEntry *entry = self.multilineLayoutCache[key];
    if (entry && fabs(entry.contentWidth - contentWidth) < 0.01) {
        if (![entry.value isEqualToString:value]) {
            // The node is inactive, so it has no native text-service state
            // to reconcile. Preserve its TextKit object graph and invalidate
            // only its storage content; visible glyphs are realized lazily by
            // draw, while an explicit focus/scroll query establishes an exact
            // document extent through the active path.
            [entry.storage beginEditing];
            [entry.storage replaceCharactersInRange:NSMakeRange(0, entry.storage.length) withString:value];
            if (value.length > 0) [entry.storage setAttributes:attributes range:NSMakeRange(0, value.length)];
            [entry.storage endEditing];
            entry.value = value;
        }
        [self touchMultilineLayoutCacheKey:key];
        return entry;
    }
    if (entry) {
        [self.multilineLayoutCache removeObjectForKey:key];
        [self.multilineLayoutCacheOrder removeObject:key];
    }
    while (self.multilineLayoutCacheOrder.count >= 16) {
        NSString *oldest = self.multilineLayoutCacheOrder.firstObject;
        [self.multilineLayoutCacheOrder removeObjectAtIndex:0];
        [self.multilineLayoutCache removeObjectForKey:oldest];
    }
    entry = [[CJGuiInternalComposableMultilineLayoutCacheEntry alloc] init];
    entry.value = value;
    entry.contentWidth = contentWidth;
    entry.storage = [[NSTextStorage alloc] initWithString:value attributes:attributes];
    entry.layoutManager = [[NSLayoutManager alloc] init];
    entry.layoutManager.allowsNonContiguousLayout = YES;
    entry.container = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(contentWidth, CGFLOAT_MAX)];
    entry.container.lineFragmentPadding = 0.0;
    [entry.layoutManager addTextContainer:entry.container];
    [entry.storage addLayoutManager:entry.layoutManager];
    [entry.layoutManager ensureLayoutForTextContainer:entry.container];
    entry.maximumScroll = MAX(0.0, [entry.layoutManager usedRectForTextContainer:entry.container].size.height);
    self.multilineLayoutBuildCount += 1;
    self.multilineLayoutFullLayoutCount += 1;
    self.multilineLayoutCache[key] = entry;
    [self touchMultilineLayoutCacheKey:key];
    self.multilineLayoutCacheHighWater = (uint32_t)MIN(MAX((NSUInteger)self.multilineLayoutCacheHighWater,
                                                            self.multilineLayoutCache.count), UINT32_MAX);
    return entry;
}
// Computes the single contiguous UTF-16 replacement span turning `baseline`
// into `replacement`, with both spans expanded to composed-sequence (grapheme)
// boundaries in their own string. Returns NO when the edit replaces the whole
// body (nothing to preserve) — the caller then keeps the full-replace path.
static BOOL CjguiExternalReplacementRange(NSString *baseline, NSString *replacement,
                                          NSRange *outRemoved, NSRange *outInserted) {
    NSUInteger oldLen = baseline.length, newLen = replacement.length;
    if (oldLen == 0 || newLen == 0) return NO;
    NSUInteger prefix = 0;
    NSUInteger maxPrefix = MIN(oldLen, newLen);
    while (prefix < maxPrefix &&
           [baseline characterAtIndex:prefix] == [replacement characterAtIndex:prefix]) prefix += 1;
    NSUInteger suffix = 0;
    NSUInteger maxSuffix = maxPrefix - prefix;
    while (suffix < maxSuffix &&
           [baseline characterAtIndex:oldLen - 1 - suffix] == [replacement characterAtIndex:newLen - 1 - suffix]) {
        suffix += 1;
    }
    NSUInteger removedStart = prefix, removedEnd = oldLen - suffix;
    // Expand the removed span to composed-sequence boundaries in the baseline:
    // a change inside one emoji/ZWJ cluster invalidates the whole cluster.
    if (removedStart < removedEnd && removedStart > 0) {
        removedStart = [baseline rangeOfComposedCharacterSequenceAtIndex:removedStart].location;
    }
    if (removedEnd > removedStart && removedEnd < oldLen) {
        removedEnd = NSMaxRange([baseline rangeOfComposedCharacterSequenceAtIndex:removedEnd - 1]);
    }
    // The prefix and suffix spans are identical in both strings, so the
    // expanded boundaries map 1:1 onto the replacement.
    NSUInteger insertedEnd = newLen - (oldLen - removedEnd);
    // Pure insertions (removed span empty) and pure deletions (inserted span
    // empty) are legitimate local edits; only a change of the WHOLE body has
    // nothing to preserve.
    if (removedEnd < removedStart || insertedEnd < removedStart) return NO;
    // A span touching more than half the old body gains nothing from a local
    // replace; the full-replace path stays the legal fallback.
    if (removedEnd - removedStart > oldLen / 2) return NO;
    if (outRemoved) *outRemoved = NSMakeRange(removedStart, removedEnd - removedStart);
    if (outInserted) *outInserted = NSMakeRange(removedStart, insertedEnd - removedStart);
    return YES;
}
// Map an old UTF-16 endpoint into the replacement. A pure insertion retains
// the existing before-insertion affinity at its boundary; a removed endpoint
// lands at the new tail, while the old tail and later positions shift by the
// edit delta. The caller clamps and snaps the resulting selection to clusters.
static NSUInteger CjguiMapCharacterAfterReplacement(NSUInteger position, NSRange removed,
                                                      NSUInteger insertedLength) {
    NSUInteger oldEnd = NSMaxRange(removed);
    NSUInteger newEnd = removed.location + insertedLength;
    if (position < removed.location || (removed.length == 0 && position == removed.location)) return position;
    if (position < oldEnd) return newEnd;
    if (insertedLength >= removed.length) return position + insertedLength - removed.length;
    return position - MIN(position, removed.length - insertedLength);
}
static BOOL CjguiPlainAsciiEditSpan(NSString *value, NSRange range) {
    if (!value || NSMaxRange(range) > value.length) return NO;
    for (NSUInteger index = range.location; index < NSMaxRange(range); index++) {
        unichar character = [value characterAtIndex:index];
        if (character < 0x20 || character > 0x7e) return NO;
    }
    return YES;
}
static BOOL CjguiPlainAsciiParagraph(NSString *value, NSRange range) {
    if (!value || NSMaxRange(range) > value.length || range.length == 0) return NO;
    NSRange content = range;
    if ([value characterAtIndex:NSMaxRange(range) - 1] == '\n') content.length -= 1;
    return CjguiPlainAsciiEditSpan(value, content);
}
// Defined with the reanchor entry points below; the projection accept path is
// the only other caller (it installs an armed request under the same readback).
static CjguiInternalRendererStatus
CjguiInstallCompositionReanchor(CJGuiInternalComposableSceneOverlay *overlay,
                                CJGuiInternalComposableInputProxy *proxy, NSString *base,
                                uint32_t replacementStart16, uint32_t replacementLength16,
                                uint32_t *outMechanism, NSRange *outMarked, NSRange *outInner);

- (void)recordActiveLocalEdit {
    self.activeLocalEditGeneration = self.activeLocalEditGeneration == UINT64_MAX
        ? 1 : self.activeLocalEditGeneration + 1;
    self.activeLocalEditSettledGeneration = 0;
    self.activeLocalEditAwaitingOwner = YES;
    self.activeLocalEditProjectionVersion = self.activeProjectionVersion;
    self.activeLocalEditProxy = self.inputProxy;
    self.activeLocalEditBindingEpoch = self.session.ownedTextSessionBindingEpoch;
    self.activeLocalEditNodeId = self.activeNodeId;
    self.activeLocalEditResourceId = self.activeNodeResourceId;
    self.activeLocalEditNodeKind = self.activeNodeKind;
}
- (BOOL)activeLocalEditNeedsOwnerSettlement {
    return self.activeLocalEditAwaitingOwner &&
        (!self.activeLocalEditGeneration ||
         self.activeLocalEditSettledGeneration != self.activeLocalEditGeneration ||
         self.activeLocalEditProxy != self.inputProxy ||
         self.activeLocalEditBindingEpoch != self.session.ownedTextSessionBindingEpoch);
}
- (void)settleActiveLocalEditForAcceptedNode:(CJGuiInternalComposableSceneNode *)node {
    if (!self.activeLocalEditAwaitingOwner || !self.activeLocalEditGeneration ||
        self.activeLocalEditProxy != self.inputProxy ||
        self.activeLocalEditBindingEpoch != self.session.ownedTextSessionBindingEpoch ||
        node.node.nodeId != self.activeLocalEditNodeId ||
        node.node.resourceId != self.activeLocalEditResourceId ||
        node.node.nodeKind != self.activeLocalEditNodeKind ||
        node.node.projectionVersion <= self.activeLocalEditProjectionVersion ||
        node.node.projectionVersion != self.session.composableSceneVersion ||
        self.inputProxy.hasMarkedText || self.compositionTerminalInFlight ||
        self.activeTextRangeEditPending || self.activeTextFallbackHasPendingEdit ||
        ![self.inputProxy.string isEqualToString:node.value ?: @""]) return;
    for (CJGuiInternalQueuedInteraction *input in self.session.pendingInteractions) {
        if (input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_FOCUS ||
            (input.nodeId == node.node.nodeId && input.resourceId == node.node.resourceId &&
             (input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED ||
              input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED ||
              input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE ||
              input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED ||
              input.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_COMPOSITION))) return;
    }
    if (self.activeLocalEditSettledGeneration == self.activeLocalEditGeneration) return;
    self.activeLocalEditSettledGeneration = self.activeLocalEditGeneration;
    if (CjguiOwnerFormattedProjectionEnabled()) fprintf(stderr,
        "CJGUI_SOURCE_LOCAL_EDIT_SETTLED session=%llu binding=%llu node=%llu resource=%lld captured_scene=%llu accepted_scene=%llu generation=%llu proxy=%p bytes=%lu\n",
        (unsigned long long)self.session.rendererSessionToken, (unsigned long long)self.activeLocalEditBindingEpoch,
        (unsigned long long)node.node.nodeId, (long long)node.node.resourceId,
        (unsigned long long)self.activeLocalEditProjectionVersion, (unsigned long long)node.node.projectionVersion,
        (unsigned long long)self.activeLocalEditGeneration, self.inputProxy,
        (unsigned long)[self.inputProxy.string lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
}
#include "cjgui_macos_overlay_scene_publication.inc"
- (CJGuiInternalComposableSceneNode *)survivingScrollScopeForRemovedNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node) return nil;
    NSRect rect = CjguiComposableRect(node, self);
    if (NSIsEmptyRect(rect)) return nil;
    return [self scrollNodeContainingPoint:NSMakePoint(NSMidX(rect), NSMidY(rect))];
}

- (CJGuiInternalComposableSceneNode *)nodeAtPoint:(NSPoint)point {
    return (CJGuiInternalComposableSceneNode *)CjguiMacSceneNodeAtPoint(self.nodes, point);
}

- (CJGuiInternalComposableSceneNode *)primaryDownNodeAtPoint:(NSPoint)point {
    return (CJGuiInternalComposableSceneNode *)CjguiMacScenePrimaryDownNodeAtPoint(
        self.nodes, point, self.session.ownedTextSessionEnabled, self.window.isKeyWindow,
        self.session.composableSceneVersion);
}

- (CJGuiInternalComposableSceneNode *)primaryDownNodeAtPoint:(NSPoint)point
    presentation:(CjguiMacPointerPresentationEvent *)origin {
    CJGuiInternalComposableSceneNode *current = [self primaryDownNodeAtPoint:point];
    CJGuiInternalSession *ctx = self.session;
    if (!origin || origin->eventKind != CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_BEGIN ||
        !ctx.ownedTextSessionEnabled || !self.window.isKeyWindow || ctx.composableContextMenuGuardEnabled) return current;
    CjguiMacosPresentedScene frame = {0};
    CjguiMacPresentedHitScene *hitScene = nil;
    BOOL isHistorical = CjguiMacPresentedSceneForPointer(ctx.rendererSessionToken, *origin, &frame, &hitScene) &&
        frame.scene != ctx.composableSceneVersion;
    BOOL usedPresentedGeometry = NO;
    CJGuiInternalComposableSceneNode *resolved = current;
    if (isHistorical) {
        resolved = (CJGuiInternalComposableSceneNode *)CjguiMacResolvePresentedTextHit(
            hitScene, frame.scene, ctx.ownedTextSessionBindingEpoch, self.nodes, current, point, &usedPresentedGeometry);
    }
    if (resolved && resolved.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        CjguiComposableNodeCanCapturePointer(resolved)) {
        origin->primaryDownScene = usedPresentedGeometry ? frame.scene : ctx.composableSceneVersion;
    }
    if (isHistorical && getenv("CJGUI_OWNED_POINTER_TRACE")) {
        fprintf(stderr, "CJGUI_PRESENTED_POINTER_TARGET event_ns=%llu shown_scene=%llu accepted_scene=%llu "
            "candidate=%llu candidate_kind=%u candidate_semantic=%u resolved=%llu resolved_kind=%u "
            "target_scene=%llu reason=%s\n",
            (unsigned long long)origin->eventNanoseconds, (unsigned long long)frame.scene,
            (unsigned long long)ctx.composableSceneVersion, (unsigned long long)current.node.nodeId,
            current.node.nodeKind, current.node.semanticState, (unsigned long long)(resolved ? resolved.node.nodeId : 0),
            resolved ? resolved.node.nodeKind : 0, (unsigned long long)origin->primaryDownScene,
            usedPresentedGeometry ? "presented_target" : (current && !resolved ? "historical_text_target_unavailable" : "accepted_target"));
    }
    return resolved;
}

- (BOOL)focusCommittedNodeId:(uint64_t)nodeId {
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == nodeId && node.node.isInteractive != 0) {
            BOOL focused=[self focusNode:node enqueue:NO selection:NSMakeRange(NSNotFound,0)];
            CJGuiInternalComposableSceneNode *actual=[self activeFocusableNode];
            if (!focused || actual!=node) return NO;
            return (CjguiComposableNodeIsTextInput(node.node.nodeKind) ||
                    node.node.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) ?
                CjguiInputProxyIsFirstResponder(self) : self.session.window.firstResponder==self;
        }
    }
    return NO;
}
- (CJGuiInternalComposableSceneNode *)scrollNodeContainingPoint:(NSPoint)point {
    return (CJGuiInternalComposableSceneNode *)CjguiMacSceneScrollNodeAtPoint(self.nodes, point);
}

- (void)routeScrollAtPoint:(NSPoint)point event:(NSEvent *)event {
    double deltaX = event.scrollingDeltaX;
    double deltaY = event.scrollingDeltaY;
    NSUInteger phase = event.phase;
    NSUInteger momentum = event.momentumPhase;
    if (!isfinite(deltaX) || !isfinite(deltaY) || fabs(deltaX) > 1000000.0 ||
        fabs(deltaY) > 1000000.0 || phase > 63 || momentum > 63) return;
    // A zero-ended/cancelled event carries lifecycle, not a scroll step. Keep
    // it in the same bounded accepted-identity FIFO for opted-in consumers.
    if (deltaX == 0.0 && deltaY == 0.0 && phase == 0 && momentum == 0) return;
    CJGuiInternalComposableSceneNode *scrollNode = [self scrollNodeContainingPoint:point];
    // Scalar, opt-in evidence for extreme wheel routing. The event's source
    // process is an observation, never a claim that this was physical input.
    // Bounds are from the same accepted node used by the routing decision.
    if (getenv("CJGUI_TRACE_POINTER_GEOMETRY") != NULL) {
        static uint32_t wheelTraceCount = 0;
        if (wheelTraceCount < 128) {
            wheelTraceCount += 1;
            NSRect nodeRect = scrollNode ? CjguiComposableRect(scrollNode, self) : NSZeroRect;
            NSRect clip = scrollNode ? CjguiComposableClipBounds(scrollNode) : NSZeroRect;
            NSRect frame = self.frame, bounds = self.bounds;
            NSRect content = self.session.window.contentView.bounds;
            CGEventRef cgEvent = event.CGEvent;
            int64_t sourcePid = cgEvent ? CGEventGetIntegerValueField(cgEvent, kCGEventSourceUnixProcessID) : -1;
            uint64_t threadId = UINT64_MAX;
            if (pthread_threadid_np(NULL, &threadId) != 0 || !threadId) threadId = UINT64_MAX;
            fprintf(stderr, "CJGUI_WHEEL_GEOMETRY mono_ns=%llu sample=%u session=%llu scene=%llu "
                "tid=%llu source_pid=%lld point=%.3f,%.3f delta=%.3f,%.3f precise=%u phase=%lu momentum=%lu "
                "node=%llu node_rect=%.3f,%.3f,%.3f,%.3f clip=%.3f,%.3f,%.3f,%.3f "
                "overlay_frame=%.3f,%.3f,%.3f,%.3f overlay_bounds=%.3f,%.3f,%.3f,%.3f "
                "content_bounds=%.3f,%.3f,%.3f,%.3f event_window=%ld target_window=%ld\n",
                (unsigned long long)CjguiOwnerTraceNanoseconds(), wheelTraceCount,
                (unsigned long long)self.session.rendererSessionToken,
                (unsigned long long)self.session.composableSceneVersion, (unsigned long long)threadId,
                (long long)sourcePid, point.x, point.y, deltaX, deltaY,
                event.hasPreciseScrollingDeltas ? 1u : 0u, (unsigned long)phase, (unsigned long)momentum,
                (unsigned long long)(scrollNode ? scrollNode.node.nodeId : 0),
                nodeRect.origin.x, nodeRect.origin.y, nodeRect.size.width, nodeRect.size.height,
                clip.origin.x, clip.origin.y, clip.size.width, clip.size.height,
                frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
                bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height,
                content.origin.x, content.origin.y, content.size.width, content.size.height,
                (long)event.windowNumber, (long)self.session.window.windowNumber);
        }
    }
    if (scrollNode) {
        // NSEvent.h: precise deltas already use logical points; non-precise
        // deltas retain their row/line unit. Do not invent a second momentum
        // engine or convert each tiny point sample into a whole row here.
        NSString *payload = [NSString stringWithFormat:@"cjgui-wheel-v1|%.17f|%.17f|%u|%lu|%lu",
            deltaX, deltaY, event.hasPreciseScrollingDeltas ? 1u : 0u,
            (unsigned long)phase, (unsigned long)momentum];
        (void)CjguiEnqueueComposableInteraction(self.session, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL,
                                                scrollNode.index, payload, NSMakeRange(0, 0));
    }
}
#include "cjgui_macos_focus_and_input_geometry.inc"
#include "cjgui_macos_overlay_press_routing.inc"
#include "cjgui_macos_overlay_data_transfer.inc"
#include "cjgui_macos_overlay_pointer_input.inc"
#include "cjgui_macos_overlay_text_input.inc"
#include "cjgui_macos_overlay_text_paint.inc"
#include "cjgui_macos_accepted_paint_clock.inc"
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        NSRect rect = CjguiComposableRect(node, self);
        if (NSIsEmptyRect(NSIntersectionRect(rect, CjguiComposableClipBounds(node)))) continue;
        uint32_t kind = node.node.nodeKind;
        if (kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
            kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON &&
            kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
            kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
            kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            kind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) continue;
        BOOL isActiveTextNode = (node.node.nodeId == self.activeNodeId &&
            node.node.projectionVersion == self.activeProjectionVersion &&
            node.node.resourceId == self.activeNodeResourceId &&
            node.node.nodeKind == self.activeNodeKind &&
            (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
             kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
             kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT));
        // Single-line text, including the focused TextKit adapter state, is
        // always submitted through the scene texture above.  The overlay
        // retains only multiline drawing, which still reuses the one TextKit
        // layout graph for scroll/candidate geometry.
        if (CjguiComposableNodeHasGpuText(kind)) continue;
        if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            [self drawMultilineNode:node active:isActiveTextNode sourceLayout:nil outLayoutMicros:NULL
                    outDrawMicros:NULL outSaveMicros:NULL outClipMicros:NULL
                    outRestoreMicros:NULL outGlyphs:NULL];
            continue;
        }
        NSString *activeValue = isActiveTextNode ? self.inputProxy.string : node.value;
        NSString *text = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ? node.value :
            (node.label.length > 0 ? [NSString stringWithFormat:@"%@ %@", node.label, activeValue] : activeValue);
        NSRect visibleRect = NSIntersectionRect(rect, CjguiComposableClipBounds(node));
        if (NSIsEmptyRect(visibleRect)) continue;
        NSColor *textColor = [NSColor colorWithSRGBRed:node.node.textRed
                                                  green:node.node.textGreen
                                                   blue:node.node.textBlue
                                                  alpha:node.node.textAlpha];
        [NSGraphicsContext saveGraphicsState];
        CjguiClipComposableNode(node, self);
        NSRectClip(visibleRect);
        NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
        paragraph.lineBreakMode = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ? NSLineBreakByWordWrapping :
            (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail);
        NSDictionary *attributes = CjguiComposableTypographyAttributesForNode(@{ NSFontAttributeName: CjguiComposableFont(node), NSForegroundColorAttributeName: textColor,
                                      NSParagraphStyleAttributeName: paragraph }, node);
        // Layout reserves four vertical points for text. Keep the actual
        // glyph rect in that declared allowance; inputs retain the larger
        // inset needed for their control chrome.
        CGFloat verticalInset = CjguiComposableNodeUsesLabelTextInset(kind) ? 2.0 : 6.0;
        // Keep this 7pt horizontal inset aligned with
        // CJGUI_COMPOSABLE_UI_TEXT_HORIZONTAL_INSET in composable_ui.cj.
        // Layout measures against the remaining content width before it
        // decides the node's height, so the two paths cannot disagree about
        // wrapping at a narrow boundary.
        NSRect textRect = NSInsetRect(rect, 7.0, verticalInset);
        if (isActiveTextNode) {
            NSUInteger length = activeValue.length;
            NSUInteger selectionStart = MIN(self.inputProxy.selectedRange.location, length);
            NSUInteger selectionEnd = MIN(NSMaxRange(self.inputProxy.selectedRange), length);
            CGFloat prefix = node.label.length > 0 ? [[NSString stringWithFormat:@"%@ ", node.label] sizeWithAttributes:attributes].width : 0.0;
            CGFloat before = [[activeValue substringToIndex:selectionStart] sizeWithAttributes:attributes].width;
            CGFloat selected = [[activeValue substringWithRange:NSMakeRange(selectionStart, selectionEnd - selectionStart)] sizeWithAttributes:attributes].width;
            if (selectionEnd > selectionStart) {
        [CjguiComposablePlatformSelectionColor() setFill];
                NSRectFill(NSMakeRect(NSMinX(textRect) + prefix + before, NSMinY(textRect), MAX(1.0, selected), NSHeight(textRect)));
            } else if (CjguiInputProxyIsFirstResponder(self)) {
                [[NSColor keyboardFocusIndicatorColor] setFill];
                NSRectFill(NSMakeRect(NSMinX(textRect) + prefix + before, NSMinY(textRect) + 2.0, 1.0, MAX(1.0, NSHeight(textRect) - 4.0)));
            }
        }
        [text drawWithRect:textRect
                    options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                 attributes:attributes];
        if (node.node.nodeId == self.activeNodeId && node.node.resourceId == self.activeNodeResourceId &&
            node.node.nodeKind == self.activeNodeKind &&
            self.window.firstResponder == self) {
            [[NSColor keyboardFocusIndicatorColor] setStroke];
            NSFrameRectWithWidth(NSInsetRect(rect, 1.0, 1.0), 1.0);
        }
        [NSGraphicsContext restoreGraphicsState];
    }
    // Reused COW nodes retain their original per-node capture generation;
    // draw progress belongs to the committed scene snapshot, not the largest
    // mutable node field. Native FIFO events already use this same session
    // generation and Cangjie validates it against its input scene.
    uint64_t drawnVersion = self.session.composableSceneVersion;
    if (drawnVersion > 0) self.lastDrawnProjectionVersion = drawnVersion;
    CjguiPublishDiagnosticScalarSnapshot(self.session);
    NSView *diagnostic = (NSView *)self.session.diagnosticOverlay;
    if (diagnostic && !diagnostic.hidden) [diagnostic setNeedsDisplay:YES];
}
@end

// A focused multiline node can expose new cells at the very scene acceptance
// that moves its geometry. Prepare those cells from the current native input
// body before commit; accepting first and then failing the active refresh
// would leave a newly visible strip unpainted. The candidate owns only new
// textures and shares matching immutable cells with the accepted scene.
static BOOL CjguiStagedFocusedMultilineTilesNeedPreparation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale) {
    if (!ctx || !node || !CjguiStagedNodeIsFocusedInput(ctx, node)) return NO;
    NSRect coverage = CjguiComposableTextTextureRectForNode(node);
    if (NSIsEmptyRect(coverage)) return node.textTextureByteCount > 0;
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(coverage,
        CjguiComposableTextNodeLayoutRect(node), scale, &plannedBytes);
    if (tiles.count == 0 || plannedBytes == 0) return YES; // prepare reports the budget failure
    NSString *key = [ctx.composableSceneOverlay activeMultilineTileKeyForNode:node scale:scale];
    NSPoint origin = NSMakePoint((CGFloat)node.node.x, (CGFloat)node.node.y);
    return !CjguiComposableTextTilesAlreadyCovered(node, key, tiles, scale) ||
        !NSEqualPoints(node.textTileLayoutOrigin, origin);
}

static CjguiInternalRendererStatus CjguiPrepareStagedFocusedMultilineTiles(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale, uint64_t retainedAcceptedBytes,
    uint64_t alreadyFreshBytes, uint64_t *outFreshBytes) {
    if (outFreshBytes) *outFreshBytes = 0;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!overlay || !node || !CjguiStagedNodeIsFocusedInput(ctx, node))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSRect coverage = CjguiComposableTextTextureRectForNode(node);
    if (NSIsEmptyRect(coverage)) {
        CjguiReleaseComposableTextResource(node);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(coverage,
        CjguiComposableTextNodeLayoutRect(node), scale, &plannedBytes);
    if (tiles.count == 0 || plannedBytes == 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    NSString *key = [overlay activeMultilineTileKeyForNode:node scale:scale];
    if (getenv("CJGUI_TEXT_PREPARE_TRACE")) {
        fprintf(stderr, "CJGUI_ACTIVE_PREPARE node=%llu body=%llu attributed=%llu "
            "layout_hash=%lu runs_hash=%lu scroll=%.3f key_same=%d key_len=%lu old_len=%lu\n",
            (unsigned long long)node.node.nodeId,
            (unsigned long long)overlay.activeTextBodyGeneration,
            (unsigned long long)overlay.activeTextAttributedGeneration,
            (unsigned long)overlay.activeTextLayoutSignature.hash,
            (unsigned long)[overlay activeTextRunsSignatureForNode:node].hash,
            [overlay multilineScrollOffsetForNode:node],
            [node.textTextureCacheKey isEqualToString:key], (unsigned long)key.length,
            (unsigned long)node.textTextureCacheKey.length);
    }
    uint64_t freshBytes = CjguiComposableFreshTextTileBytes(node, key, tiles, scale);
    if (freshBytes > CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes - alreadyFreshBytes ||
        !CjguiComposableTextTextureFitsSceneBudget(ctx, ctx.composableNodes,
            ctx.composableNodes.count > node.index ? ctx.composableNodes[node.index] : nil,
            plannedBytes, plannedBytes - freshBytes))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.forcedComposableTextPreparationFailures > 0) {
        ctx.forcedComposableTextPreparationFailures -= 1;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#endif
    NSMutableArray<id<MTLTexture>> *prepared = [NSMutableArray arrayWithCapacity:tiles.count];
    uint64_t actualBytes = 0;
    for (NSValue *tile in tiles) {
        id<MTLTexture> retained = CjguiComposableRetainedTextTile(node, key, tile.rectValue, scale);
        uint64_t tileBytes = 0;
        id<MTLTexture> texture = retained ?: [overlay rasterizeMultilineNode:node active:YES sourceLayout:nil scale:scale
            tileRect:tile.rectValue outByteCount:&tileBytes outTextureRect:NULL
#ifdef CJGUI_INTERNAL_TESTING
            reason:CjguiInternalTextWorkReasonProjectionGeometry
#endif
            ];
        if (!texture) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        [prepared addObject:texture];
        actualBytes += retained ? (uint64_t)retained.width * (uint64_t)retained.height * 4u : tileBytes;
    }
    if (actualBytes != plannedBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    node.textTexture = prepared.count == 1 ? prepared.firstObject : nil;
    node.textTileTextures = prepared.count > 1 ? [prepared copy] : nil;
    node.textTileRects = prepared.count > 1 ? tiles : nil;
    node.textTextureRect = prepared.count == 1 ? tiles.firstObject.rectValue : CjguiComposableTextTileUnion(tiles);
    node.textTileLayoutOrigin = NSMakePoint((CGFloat)node.node.x, (CGFloat)node.node.y);
    node.textTextureByteCount = actualBytes;
    node.textTextureCacheKey = key;
    if (outFreshBytes) *outFreshBytes = freshBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static BOOL CjguiStagedFocusedSingleLineTilesNeedPreparation(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale) {
    if (!ctx || !node || !CjguiStagedNodeIsFocusedInput(ctx, node)) return NO;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSString *activeValue = [overlay.inputProxy.string copy] ?: @"";
    NSString *displayText = CjguiComposableGpuTextValueWithActiveValue(node, activeValue);
    NSString *runs = ctx.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"";
    if (![node.styleRunsSignature isEqualToString:runs]) return YES;
    NSRect coverage = CjguiComposableTextTextureRectForNodeWithText(node, displayText);
    if (NSIsEmptyRect(coverage)) return node.textTextureByteCount > 0;
    uint64_t bytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(coverage,
        CjguiComposableTextNodeLayoutRect(node), scale, &bytes);
    if (tiles.count == 0 || bytes == 0) return YES;
    NSString *key = CjguiComposableTextTextureKey(node, scale, scale, displayText, coverage);
    return !CjguiComposableTextTilesAlreadyCovered(node, key, tiles, scale) ||
        !NSEqualPoints(node.textTileLayoutOrigin,NSMakePoint((CGFloat)node.node.x,(CGFloat)node.node.y));
}

static CjguiInternalRendererStatus CjguiPrepareStagedFocusedSingleLineTiles(CJGuiInternalSession *ctx,
    CJGuiInternalComposableSceneNode *node, CGFloat scale, uint64_t retainedAcceptedBytes,
    uint64_t alreadyFreshBytes, uint64_t *outFreshBytes) {
    if (outFreshBytes) *outFreshBytes = 0;
    if (!ctx || !node || !CjguiStagedNodeIsFocusedInput(ctx, node))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSString *activeValue = [overlay.inputProxy.string copy] ?: @"";
    NSString *displayText = CjguiComposableGpuTextValueWithActiveValue(node, activeValue);
    node.styleRunsSignature = ctx.composableTextStyleRunsRaw[@(node.node.nodeId)] ?: @"";
    NSRect coverage = CjguiComposableTextTextureRectForNodeWithText(node, displayText);
    if (NSIsEmptyRect(coverage)) {
        CjguiReleaseComposableTextResource(node);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    uint64_t plannedBytes = 0;
    NSArray<NSValue *> *tiles = CjguiPlanComposableTextTiles(coverage,
        CjguiComposableTextNodeLayoutRect(node), scale, &plannedBytes);
    if (tiles.count == 0 || plannedBytes == 0)
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    NSString *key = CjguiComposableTextTextureKey(node, scale, scale, displayText, coverage);
    if (CjguiComposableTextTilesAlreadyCovered(node,key,tiles,scale)) {
        // Caller already COW-cloned a shared accepted node before entering.
        // Adopt only placement; no raster, allocation or credential rewrite.
        CjguiAdoptComposableTextTilePlacement(node,tiles);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    uint64_t freshBytes = CjguiComposableFreshTextTileBytes(node, key, tiles, scale);
    if (retainedAcceptedBytes > CjguiComposableTextTextureByteCapacity ||
        alreadyFreshBytes > CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes ||
        freshBytes > CjguiComposableTextTextureByteCapacity - retainedAcceptedBytes - alreadyFreshBytes ||
        !CjguiComposableTextTextureFitsSceneBudget(ctx, ctx.composableNodes,
            ctx.composableNodes.count > node.index ? ctx.composableNodes[node.index] : nil,
            plannedBytes, plannedBytes - freshBytes))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
#ifdef CJGUI_INTERNAL_TESTING
    if (ctx.forcedComposableTextPreparationFailures > 0) {
        ctx.forcedComposableTextPreparationFailures -= 1;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
#endif
    if (!CjguiComposableTextTexture(ctx.view, node, scale, scale, displayText
#ifdef CJGUI_INTERNAL_TESTING
            , CjguiInternalTextWorkReasonProjectionGeometry
#endif
            )) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (node.textTextureByteCount != plannedBytes) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (outFreshBytes) *outFreshBytes = freshBytes;
    if (ctx.composableTextLayoutPreparationCount < UINT64_MAX)
        ctx.composableTextLayoutPreparationCount += 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Developer-only paint sits above both the Metal surface and AppKit's
// multiline text. It is absent from scene nodes, hit/AX routing, effect
// replay and backdrop sampling. It stores no application/controller object.
@interface CJGuiInternalDiagnosticOverlay : NSView
@property(nonatomic, weak) CJGuiInternalSession *session;
@property(nonatomic, assign) uint32_t flags;
@property(nonatomic, assign) uint64_t selectedNodeId;
@property(nonatomic, assign) BOOL hasSelection;
@property(nonatomic, assign) uint64_t drawCount;
- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session;
@end

@implementation CJGuiInternalDiagnosticOverlay
- (instancetype)initWithFrame:(NSRect)frame session:(CJGuiInternalSession *)session {
    self = [super initWithFrame:frame];
    if (self) {
        self.session = session;
        self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        self.hidden = YES;
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (NSView *)hitTest:(NSPoint)point { (void)point; return nil; }
- (BOOL)isAccessibilityElement { return NO; }
- (NSArray *)accessibilityChildren { return @[]; }
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    CJGuiInternalSession *ctx = self.session;
    if (!ctx || ctx.destroyed || !self.flags || !ctx.composableSceneOverlay) return;
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = ctx.composableSceneOverlay.nodes;
    NSRect viewport = self.bounds;
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(viewport);
    NSUInteger drawn = 0;
    for (NSUInteger index = 0; index < nodes.count && drawn < 256; index++) {
        CJGuiInternalComposableSceneNode *node = nodes[index];
        CjguiInternalRendererComposableNode value = node.node;
        NSRect layout = CjguiComposableVisualNodeRect(node);
        NSRect output = value.effectGroupPresent
            ? CjguiEffectGroupOutputBounds(ctx, nodes, index,
                MIN(nodes.count, index + value.effectGroupSubtreeCount))
            : CjguiEffectNodeOutputBounds(ctx, node);
        if (NSIsEmptyRect(NSIntersectionRect(layout, viewport)) &&
            NSIsEmptyRect(NSIntersectionRect(output, viewport))) continue;
        drawn++;
        if ((self.flags & 1u) && !NSIsEmptyRect(layout)) {
            [[NSColor colorWithSRGBRed:0.12 green:0.62 blue:1.0 alpha:0.90] setStroke];
            NSBezierPath *path = [NSBezierPath bezierPathWithRect:layout];
            path.lineWidth = 1.0; [path stroke];
        }
        if (self.flags & 2u) {
            [[NSColor colorWithSRGBRed:0.12 green:0.95 blue:0.48 alpha:0.88] setStroke];
            uint32_t count = CjguiComposableClipConstraintCount(value);
            for (uint32_t clip = 0; clip < count; clip++) {
                CGFloat x, y, width, height, radius;
                CjguiComposableVisualClipConstraintAt(node, clip, &x, &y, &width, &height, &radius);
                if (width <= 0 || height <= 0) continue;
                NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, y, width, height)
                                                              xRadius:radius yRadius:radius];
                path.lineWidth = 1.0; [path stroke];
            }
        }
        if ((self.flags & 4u) && !NSIsEmptyRect(output)) {
            [[NSColor colorWithSRGBRed:1.0 green:0.65 blue:0.08 alpha:0.95] setStroke];
            NSBezierPath *path = [NSBezierPath bezierPathWithRect:output];
            path.lineWidth = 1.0; [path stroke];
        }
        CJGuiInternalComposableEffectTarget *backdrop = node.backdropTarget;
        if ((self.flags & 8u) && backdrop && backdrop.samplePixelWidth && backdrop.samplePixelHeight &&
            ctx.effectSubmittedSceneVersion == ctx.composableSceneVersion &&
            ctx.effectSubmittedFrameIndex == ctx.view.frameIndex &&
            ctx.effectMode == CJGUI_INTERNAL_BACKDROP_BLURRED &&
            ctx.view.lastSubmittedDrawableSize.width > 0 && ctx.view.lastSubmittedDrawableSize.height > 0) {
            CGFloat sx = ctx.view.lastSubmittedPointSize.width / ctx.view.lastSubmittedDrawableSize.width;
            CGFloat sy = ctx.view.lastSubmittedPointSize.height / ctx.view.lastSubmittedDrawableSize.height;
            NSRect sample = NSMakeRect(backdrop.samplePixelX * sx, backdrop.samplePixelY * sy,
                                       backdrop.samplePixelWidth * sx, backdrop.samplePixelHeight * sy);
            [[NSColor colorWithSRGBRed:0.80 green:0.38 blue:1.0 alpha:0.95] setStroke];
            NSBezierPath *path = [NSBezierPath bezierPathWithRect:sample];
            path.lineWidth = 1.0; [path stroke];
        }
        if (self.hasSelection && value.nodeId == self.selectedNodeId && !NSIsEmptyRect(layout)) {
            [[NSColor colorWithSRGBRed:1.0 green:0.12 blue:0.72 alpha:1.0] setStroke];
            NSBezierPath *path = [NSBezierPath bezierPathWithRect:NSInsetRect(layout, -2.0, -2.0)];
            path.lineWidth = 2.0; [path stroke];
        }
    }
    [NSGraphicsContext restoreGraphicsState];
    self.drawCount += 1;
}
@end

#include "cjgui_macos_text_input_proxy.inc"

#include "cjgui_macos_shared_operation_overlays.inc"

// ---- session table ----

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiIsMainThread(void) {
    BOOL isMain = [NSThread isMainThread];
    if (isMain) CjguiOwnerTraceRememberMainThread();
    return isMain;
}

// Test-only: run a bounded test-hook body on the AppKit main thread when the
// running Cangjie code is on the runtime worker (the macOS launcher case). The
// gate mirrors the production one: with main-thread dispatch disabled (no
// launcher) the body runs inline, so direct probe execution keeps its previous
// behavior instead of failing.
static void CjguiTestHookOnMainThread(dispatch_block_t block) {
    if (CjguiIsMainThread() || !gCjguiMainThreadDispatchEnabled) {
        block();
        return;
    }
    dispatch_sync(dispatch_get_main_queue(), block);
}

void cjgui_internal_renderer_enable_main_thread_dispatch(void) {
    if (CjguiIsMainThread()) {
        atomic_store_explicit(&gCjguiLauncherOwnsEventLoop, true, memory_order_release);
        atomic_store_explicit(&gCjguiMainThreadDispatchEnabled, true, memory_order_release);
    }
}

#ifdef CJGUI_INTERNAL_TESTING
// Bounded scene-batch counterexamples. These are process-global test facts; the
// production archive does not define them, and the Cangjie framework never
// references them outside this file.
static _Atomic(uint32_t) gCjguiTestSceneBatchFailAfter = 0;
static _Atomic(uint32_t) gCjguiTestSceneBatchChunkCalls = 0;
static _Atomic(uint32_t) gCjguiTestSceneBatchChunkLastCount = 0;
static _Atomic(uint32_t) gCjguiTestSceneBatchChunkMaxCount = 0;
static _Atomic(uint64_t) gCjguiTestSceneBatchChunkLastStringBytes = 0;
static _Atomic(uint64_t) gCjguiTestSceneBatchChunkMaxStringBytes = 0;
static _Atomic(uint64_t) gCjguiTestSceneBatchChunkTotalStringBytes = 0;
static _Atomic(uint32_t) gCjguiTestSceneBatchChunkLastPayloadBytes = 0;
static _Atomic(uint64_t) gCjguiTestOwnerFixtureSerial = 0;
static _Atomic(uint64_t) gCjguiTestOwnerFixtureActive = 0;
static _Atomic(bool) gCjguiTestOwnerFixtureDone = false;
static _Atomic(bool) gCjguiTestOwnerFixtureLoopReady = false;
static bool gCjguiTestOwnerFixturePreviousDispatch = false;
static bool gCjguiTestOwnerFixturePreviousLoop = false;
uint64_t cjgui_internal_renderer_test_owner_fixture_begin(void) {
    if (!CjguiIsMainThread() || atomic_load(&gCjguiTestOwnerFixtureActive)) return 0;
    uint64_t serial = atomic_fetch_add(&gCjguiTestOwnerFixtureSerial, 1) + 1;
    if (!serial) return 0;
    gCjguiTestOwnerFixturePreviousDispatch = atomic_load(&gCjguiMainThreadDispatchEnabled);
    gCjguiTestOwnerFixturePreviousLoop = atomic_load(&gCjguiLauncherOwnsEventLoop);
    atomic_store(&gCjguiTestOwnerFixtureDone, false);
    atomic_store(&gCjguiTestOwnerFixtureLoopReady, false);
    atomic_store(&gCjguiTestOwnerFixtureActive, serial);
    cjgui_internal_renderer_enable_main_thread_dispatch();
    return serial;
}
uint32_t cjgui_internal_renderer_test_owner_fixture_loop_ready(uint64_t serial) {
    return serial && atomic_load(&gCjguiTestOwnerFixtureActive) == serial &&
        atomic_load(&gCjguiTestOwnerFixtureLoopReady) && !CjguiIsMainThread();
}
void cjgui_internal_renderer_test_owner_fixture_complete(uint64_t serial) {
    if (serial && atomic_load(&gCjguiTestOwnerFixtureActive) == serial) {
        atomic_store(&gCjguiTestOwnerFixtureDone, true);
        CFRunLoopWakeUp(CFRunLoopGetMain());
    }
}
void cjgui_internal_renderer_test_owner_fixture_run(uint64_t serial) {
    if (!CjguiIsMainThread() || !serial || atomic_load(&gCjguiTestOwnerFixtureActive) != serial) abort();
    atomic_store(&gCjguiTestOwnerFixtureLoopReady, true);
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + 10.0;
    while (!atomic_load(&gCjguiTestOwnerFixtureDone)) {
        if (CFAbsoluteTimeGetCurrent() >= deadline) {
            fprintf(stderr, "CJGUI_TEST_OWNER_FIXTURE timeout serial=%llu\n", (unsigned long long)serial);
            abort(); // retain a real failing process; never abandon a live owner
        }
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    }
    atomic_store(&gCjguiMainThreadDispatchEnabled, gCjguiTestOwnerFixturePreviousDispatch);
    atomic_store(&gCjguiLauncherOwnsEventLoop, gCjguiTestOwnerFixturePreviousLoop);
    atomic_store(&gCjguiTestOwnerFixtureLoopReady, false);
    atomic_store(&gCjguiTestOwnerFixtureActive, 0);
}

void cjgui_internal_renderer_test_set_scene_batch_fail_after(uint32_t after) {
    atomic_store_explicit(&gCjguiTestSceneBatchFailAfter, after, memory_order_release);
}
void cjgui_internal_renderer_test_reset_scene_batch_chunk_calls(void) {
    atomic_store_explicit(&gCjguiTestSceneBatchChunkCalls, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkLastCount, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkMaxCount, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkLastStringBytes, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkMaxStringBytes, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkTotalStringBytes, 0, memory_order_release);
    atomic_store_explicit(&gCjguiTestSceneBatchChunkLastPayloadBytes, 0, memory_order_release);
}
uint32_t cjgui_internal_renderer_test_scene_batch_chunk_calls(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkCalls, memory_order_acquire);
}
uint32_t cjgui_internal_renderer_test_scene_batch_chunk_last_count(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkLastCount, memory_order_acquire);
}
uint32_t cjgui_internal_renderer_test_scene_batch_chunk_max_count(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkMaxCount, memory_order_acquire);
}
uint64_t cjgui_internal_renderer_test_scene_batch_chunk_last_string_bytes(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkLastStringBytes, memory_order_acquire);
}
uint64_t cjgui_internal_renderer_test_scene_batch_chunk_max_string_bytes(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkMaxStringBytes, memory_order_acquire);
}
uint64_t cjgui_internal_renderer_test_scene_batch_chunk_total_string_bytes(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkTotalStringBytes, memory_order_acquire);
}
uint32_t cjgui_internal_renderer_test_scene_batch_chunk_last_payload_bytes(void) {
    return atomic_load_explicit(&gCjguiTestSceneBatchChunkLastPayloadBytes, memory_order_acquire);
}
uint64_t cjgui_internal_renderer_test_staged_scene_node_row_key_hash(uint32_t nodeIndex, uint64_t *outLength) {
    if (outLength) *outLength = 0;
    for (NSUInteger sessionIndex = 0; sessionIndex < sizeof(gCjguiSessions) / sizeof(gCjguiSessions[0]);
         sessionIndex++) {
        CJGuiInternalSession *ctx = gCjguiSessions[sessionIndex];
        if (!ctx || ctx.destroyed || ctx.stagedComposableNodes.count <= nodeIndex) continue;
        CJGuiInternalComposableSceneNode *node = ctx.stagedComposableNodes[nodeIndex];
        const char *utf8 = node.semanticRowKey.UTF8String;
        if (!utf8) utf8 = "";
        uint64_t hash = 14695981039346656037ULL;
        size_t length = 0;
        while (utf8[length] != '\0') {
            hash ^= (uint64_t)(unsigned char)utf8[length];
            hash *= 1099511628211ULL;
            length++;
        }
        if (outLength) *outLength = (uint64_t)length;
        return hash;
    }
    return 0;
}
uint32_t cjgui_internal_renderer_test_staged_scene_candidate_nodes(void) {
    uint32_t total = 0;
    for (NSUInteger index = 0; index < sizeof(gCjguiSessions) / sizeof(gCjguiSessions[0]); index++) {
        CJGuiInternalSession *ctx = gCjguiSessions[index];
        if (ctx && !ctx.destroyed) total += (uint32_t)ctx.stagedComposableNodes.count;
    }
    return total;
}
#endif

#ifdef CJGUI_INTERNAL_TESTING
CjguiInternalRendererStatus cjgui_internal_renderer_test_set_main_thread_dispatch_enabled(int enabled) {
    // Only a launcher-owned, already-running AppKit loop may be gated. A bare
    // cjc process has no main-queue consumer and must not dispatch_sync here.
    if (!atomic_load_explicit(&gCjguiLauncherOwnsEventLoop, memory_order_acquire))
        return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    if (CjguiIsMainThread()) {
        gCjguiMainThreadDispatchEnabled = enabled != 0;
    } else {
        dispatch_sync(dispatch_get_main_queue(), ^{
            gCjguiMainThreadDispatchEnabled = enabled != 0;
        });
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}
#endif

enum { CjguiApplicationCleanupCapacity = 16 };
static pthread_mutex_t gCjguiApplicationCleanupLock = PTHREAD_MUTEX_INITIALIZER;
static uint64_t gCjguiApplicationCleanupTickets[CjguiApplicationCleanupCapacity];
static uint64_t gCjguiApplicationCleanupNext = 1;
static uint32_t gCjguiApplicationCleanupCount;
static BOOL gCjguiApplicationStopPending;
static BOOL gCjguiApplicationStopDelivered;

uint64_t cjgui_internal_renderer_acquire_application_cleanup(void) {
    uint64_t ticket = 0;
    pthread_mutex_lock(&gCjguiApplicationCleanupLock);
    if (!gCjguiApplicationStopDelivered && gCjguiApplicationCleanupNext != UINT64_MAX) {
        for (int i = 0; i < CjguiApplicationCleanupCapacity; i++) {
            if (!gCjguiApplicationCleanupTickets[i]) {
                ticket = gCjguiApplicationCleanupNext++;
                gCjguiApplicationCleanupTickets[i] = ticket;
                gCjguiApplicationCleanupCount++;
                break;
            }
        }
    }
    pthread_mutex_unlock(&gCjguiApplicationCleanupLock);
    return ticket;
}

static BOOL CjguiApplicationHasPendingCleanup(void) {
    pthread_mutex_lock(&gCjguiApplicationCleanupLock);
    BOOL pending = gCjguiApplicationCleanupCount != 0;
    pthread_mutex_unlock(&gCjguiApplicationCleanupLock);
    return pending;
}

uint8_t cjgui_internal_renderer_complete_application_cleanup(uint64_t ticket) {
    if (!ticket) return 0;
    if (!CjguiOwnerTraceMayCompleteCleanup()) return 0;
    BOOL completed = NO, stopPending = NO;
    pthread_mutex_lock(&gCjguiApplicationCleanupLock);
    for (int i = 0; i < CjguiApplicationCleanupCapacity; i++) {
        if (gCjguiApplicationCleanupTickets[i] == ticket) {
            gCjguiApplicationCleanupTickets[i] = 0;
            gCjguiApplicationCleanupCount--;
            completed = YES;
            stopPending = gCjguiApplicationStopPending && gCjguiApplicationCleanupCount == 0;
            break;
        }
    }
    pthread_mutex_unlock(&gCjguiApplicationCleanupLock);
    if (completed && CjguiOwnerPhaseTraceEnabled()) {
        uint64_t tid = 0;
        pthread_threadid_np(NULL, &tid);
        fprintf(stderr, "CJGUI_APPLICATION_CLEANUP completed ticket=%llu pid=%d tid=%llu mono_ns=%llu export_state=%u\n",
            (unsigned long long)ticket, getpid(), (unsigned long long)tid,
            (unsigned long long)CjguiOwnerTraceNanoseconds(), CjguiOwnerTraceExportState());
        fflush(stderr);
    }
    if (stopPending) cjgui_internal_renderer_request_application_stop();
    return completed ? 1 : 0;
}

void cjgui_internal_renderer_request_application_stop(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        pthread_mutex_lock(&gCjguiApplicationCleanupLock);
        gCjguiApplicationStopPending = YES;
        BOOL deferred = gCjguiApplicationCleanupCount != 0 ||
            atomic_load(&gCjguiApplicationExitLifecycleOwnerCount) != 0;
        BOOL deliver = !deferred && !gCjguiApplicationStopDelivered;
        if (deliver) gCjguiApplicationStopDelivered = YES;
        pthread_mutex_unlock(&gCjguiApplicationCleanupLock);
        cjgui_internal_renderer_owner_notify_work();
        if (CjguiOwnerPhaseTraceEnabled()) {
            uint64_t tid = 0;
            pthread_threadid_np(NULL, &tid);
            fprintf(stderr, "CJGUI_APPLICATION_STOP pid=%d tid=%llu mono_ns=%llu deferred=%u delivered=%u\n",
                getpid(), (unsigned long long)tid, (unsigned long long)CjguiOwnerTraceNanoseconds(), deferred, deliver);
            fflush(stderr);
        }
        if (!deliver) return;
        [NSApp stop:nil];
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                            location:NSZeroPoint
                                       modifierFlags:0
                                           timestamp:0
                                        windowNumber:0
                                             context:nil
                                             subtype:0
                                               data1:0
                                               data2:0]
                atStart:NO];
    });
}

void cjgui_internal_renderer_complete_application_exit_request(void) {
    if (CjguiIsMainThread()) {
        atomic_store_explicit(&gCjguiApplicationExitRequestWasUnkeyed, false, memory_order_release);
        atomic_store_explicit(&gCjguiApplicationExitRequestPending, false, memory_order_release);
        return;
    }
    // This never asks Cangjie to run on AppKit's main thread. It only clears
    // the native coalescing bit after the Cangjie application turn has made
    // its own existing exit decision.
    dispatch_async(dispatch_get_main_queue(), ^{
        atomic_store_explicit(&gCjguiApplicationExitRequestWasUnkeyed, false, memory_order_release);
        atomic_store_explicit(&gCjguiApplicationExitRequestPending, false, memory_order_release);
    });
}

void cjgui_internal_renderer_retain_application_exit_lifecycle_owner(void) {
    uint32_t observed = atomic_load_explicit(&gCjguiApplicationExitLifecycleOwnerCount, memory_order_relaxed);
    while (observed < UINT32_MAX &&
           !atomic_compare_exchange_weak_explicit(&gCjguiApplicationExitLifecycleOwnerCount, &observed, observed + 1,
                                                  memory_order_release, memory_order_relaxed)) {
    }
}

void cjgui_internal_renderer_release_application_exit_lifecycle_owner(void) {
    uint32_t observed = atomic_load_explicit(&gCjguiApplicationExitLifecycleOwnerCount, memory_order_relaxed);
    while (observed > 0 &&
           !atomic_compare_exchange_weak_explicit(&gCjguiApplicationExitLifecycleOwnerCount, &observed, observed - 1,
                                                  memory_order_release, memory_order_relaxed)) {
    }
}

uint8_t cjgui_internal_renderer_has_unkeyed_application_exit_request(void) {
    return atomic_load_explicit(&gCjguiApplicationExitRequestPending, memory_order_acquire) &&
        atomic_load_explicit(&gCjguiApplicationExitRequestWasUnkeyed, memory_order_acquire) &&
        atomic_load_explicit(&gCjguiApplicationExitLifecycleOwnerCount, memory_order_acquire) > 0 ? 1u : 0u;
}

uint8_t cjgui_internal_renderer_take_unkeyed_application_exit_request(void) {
    if (!atomic_load_explicit(&gCjguiApplicationExitRequestPending, memory_order_acquire) ||
        atomic_load_explicit(&gCjguiApplicationExitLifecycleOwnerCount, memory_order_acquire) == 0) {
        return 0;
    }
    return atomic_exchange_explicit(&gCjguiApplicationExitRequestWasUnkeyed, false, memory_order_acq_rel) ? 1u : 0u;
}

@interface CJGuiInternalApplicationTerminationDelegate : NSObject <NSApplicationDelegate>
@end

@implementation CJGuiInternalApplicationTerminationDelegate

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    (void)sender;
    if (atomic_load_explicit(&gCjguiApplicationExitRequestPending, memory_order_acquire)) {
        CjguiCloseDelegateTrace("already_pending", 0);
        return NSTerminateCancel;
    }
    CJGuiInternalSession *session = CjguiComposableCommandMenuKeySession();
    if (!session) {
        // A Cangjie Application or single-window Host can remain active
        // without a key window. Its lifecycle reference keeps Quit pending
        // for the owner turn. With no such reference, AppKit can terminate
        // after the existing cleanup gate.
        if (atomic_load_explicit(&gCjguiApplicationExitLifecycleOwnerCount, memory_order_acquire) == 0) {
            CjguiCloseDelegateTrace("unkeyed_no_lifecycle", 0);
            if (CjguiApplicationHasPendingCleanup()) {
                cjgui_internal_renderer_request_application_stop();
                return NSTerminateCancel;
            }
            return NSTerminateNow;
        }
        atomic_store_explicit(&gCjguiApplicationExitRequestWasUnkeyed, true, memory_order_release);
        atomic_store_explicit(&gCjguiApplicationExitRequestPending, true, memory_order_release);
        CjguiCloseDelegateTrace("unkeyed_pending", 0);
        cjgui_internal_renderer_owner_notify_work();
        return NSTerminateCancel;
    }
    if (!CjguiEnqueueComposableInteraction(session,
                                            CJGUI_INTERNAL_RENDERER_EVENT_APPLICATION_EXIT_REQUESTED,
                                            0, @"", NSMakeRange(0, 0))) {
        CjguiCloseDelegateTrace("enqueue_refused", session.rendererSessionToken);
        // Do not close a live framework application merely because its FIFO
        // is full. The unchanged owner remains usable and a later Quit can
        // retry after the normal pump drains it.
        return NSTerminateCancel;
    }
    atomic_store_explicit(&gCjguiApplicationExitRequestWasUnkeyed, false, memory_order_release);
    atomic_store_explicit(&gCjguiApplicationExitRequestPending, true, memory_order_release);
    CjguiCloseDelegateTrace("event_42_enqueued", session.rendererSessionToken);
    return NSTerminateCancel;
}

@end

static void CjguiQueueDocumentOpenURLs(NSArray<NSURL *> *urls);

@interface CJGuiInternalDocumentApplicationDelegate : CJGuiInternalApplicationTerminationDelegate
@end

@implementation CJGuiInternalDocumentApplicationDelegate

- (void)application:(NSApplication *)sender openURLs:(NSArray<NSURL *> *)urls {
    (void)sender;
    if (getenv("CJGUI_DOCUMENT_OPEN_TRACE")) {
        fprintf(stderr, "CJGUI_DOCUMENT_OPEN_APPKIT pid=%d mono_ns=%llu count=%lu\n",
            getpid(), (unsigned long long)cjgui_internal_renderer_owner_clock_ns(), (unsigned long)urls.count);
        fflush(stderr);
    }
    CjguiQueueDocumentOpenURLs(urls);
}

@end

static CJGuiInternalApplicationTerminationDelegate *gCjguiApplicationTerminationDelegate;

static void CjguiInstallApplicationDelegate(NSApplication *app, BOOL opensDocuments) {
    if (!app || (app.delegate && app.delegate != gCjguiApplicationTerminationDelegate)) return;
    if (opensDocuments &&
        ![gCjguiApplicationTerminationDelegate isKindOfClass:CJGuiInternalDocumentApplicationDelegate.class]) {
        gCjguiApplicationTerminationDelegate = [[CJGuiInternalDocumentApplicationDelegate alloc] init];
    } else if (!gCjguiApplicationTerminationDelegate) {
        gCjguiApplicationTerminationDelegate = [[CJGuiInternalApplicationTerminationDelegate alloc] init];
    }
    app.delegate = gCjguiApplicationTerminationDelegate;
}

void cjgui_internal_renderer_prepare_document_open_requests(void) {
    if (!CjguiIsMainThread()) return;
    id types = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleDocumentTypes"];
    if (![types isKindOfClass:NSArray.class] || [types count] == 0) return;
    CjguiInstallApplicationDelegate([NSApplication sharedApplication], YES);
}

static CjguiInternalRendererStatus CjguiEnsureApp(NSApplication **outApp) {
    NSApplication *app = [NSApplication sharedApplication];
    if (!app) {
        return CJGUI_INTERNAL_RENDERER_APP_INIT_FAILED;
    }
    if (app.activationPolicy == NSApplicationActivationPolicyProhibited) {
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
    }
    CjguiInstallApplicationDelegate(app, NO);
    *outApp = app;
    return CJGUI_INTERNAL_RENDERER_OK;
}

static uint64_t CjguiAllocateSession(CJGuiInternalSession *session) {
    if(!session || !gCjguiNextSessionGeneration || gCjguiNextSessionGeneration==UINT64_MAX)
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
    for (NSUInteger i = 0; i < kCjguiSessionCapacity; i++) {
        if (!gCjguiSessionOccupied[i]) {
            CjguiClearPointerStreamSnapshotsForSlot(i);
            CjguiClearOwnerConsumedPointerGeometryForSlot(i);
            session.sessionGeneration = gCjguiNextSessionGeneration;
            gCjguiNextSessionGeneration += 1;
            gCjguiSessionOccupied[i] = YES;
            atomic_store(&gCjguiSourceInstallRequest[i], 0);
            atomic_store(&gCjguiSourceInstallEpoch[i], 0);
            CjguiResetCoordinateLifetimeForSlot(i);
            atomic_store_explicit(&gCjguiCoordinateSessionGeneration[i],session.sessionGeneration,memory_order_relaxed);
            session.coordinateLifetimeGeneration=1;
            CjguiPublishCoordinateLifetimeForSlot(i);
            CjguiInitializeSelectionTransferSlot(i, session.sessionGeneration);
            gCjguiSessions[i] = session;
            // Token = (slot index + 1) so 0 stays the invalid sentinel.
            session.rendererSessionToken = (uint64_t)(i + 1);
            CjguiPublishWorkloadAttemptCounts(session);
            CjguiPublishPumpedFormText(session);
            // Bind the view to its session only now: the view was created before
            // the token existed, so the earlier assignment wrote a zero and the
            // raster path could not reach session-scoped presentation data.
            if (session.view) {
                session.view.sessionToken = session.rendererSessionToken;
                session.view.coordinateSessionGeneration=session.sessionGeneration;
            }
            if(CjguiFontLifetimeDebugEnabled())CjguiFontLifetimeDebugTrack(session,1);
            return session.rendererSessionToken;
        }
    }
    return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
}

static CJGuiInternalSession *CjguiLookupSession(uint64_t token) {
    if (token == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN || token > kCjguiSessionCapacity) {
        return nil;
    }
    NSUInteger idx = (NSUInteger)(token - 1);
    if (!gCjguiSessionOccupied[idx]) {
        return nil;
    }
    return gCjguiSessions[idx];
}

static BOOL CjguiWindowReduceTransparency(CJGuiInternalSession *session) {
#ifdef CJGUI_INTERNAL_TESTING
    if (session.testWindowBackgroundEnvironmentOverrideEnabled)
        return session.testWindowBackgroundReduceTransparency;
#endif
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
}

static void CjguiSetOpaqueWindowFallback(CJGuiInternalSession *session) {
    if (!session) return;
    session.windowMaterialView.hidden = YES;
    session.windowOpaqueFallbackView.hidden = NO;
    session.windowBackgroundHostAppliedSystem = NO;
}

static uint32_t CjguiWindowColorSchemeForAppearance(NSAppearance *appearance) {
    NSAppearance *resolved = appearance ?: NSApp.effectiveAppearance;
    NSAppearanceName match = [resolved bestMatchFromAppearancesWithNames:
        @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
    return [match isEqualToString:NSAppearanceNameDarkAqua] ? 2u : 1u;
}

static void CjguiSetWindowBackgroundScheme(CJGuiInternalSession *session, uint32_t colorScheme) {
    if (!session) return;
    if (colorScheme != 1 && colorScheme != 2) colorScheme = 2;
    if (session.windowMaterialView) {
        session.windowMaterialView.appearance = [NSAppearance appearanceNamed:
            colorScheme == 1 ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua];
    }
    if (session.windowOpaqueFallbackView.wantsLayer) {
        NSColor *color = colorScheme == 1
            ? [NSColor colorWithCalibratedRed:0.94 green:0.95 blue:0.97 alpha:1.0]
            : [NSColor colorWithCalibratedRed:0.08 green:0.16 blue:0.20 alpha:1.0];
        session.windowOpaqueFallbackView.layer.backgroundColor = color.CGColor;
    }
}

// Runs only as part of scene presentation, except that the reduce-transparency
// notification may synchronously reveal the already resident opaque fallback.
// The visual-effect getter proves AppKit host installation, not displayed pixels.
static BOOL CjguiApplyWindowBackground(CJGuiInternalSession *session, uint32_t requestedMode,
                                       uint32_t colorScheme,
                                       uint32_t *outActualMode, uint32_t *outReason) {
    if (outActualMode) *outActualMode = 0;
    if (outReason) *outReason = requestedMode == 0 ? 0 : 3;
    if (!session || !session.windowContentHost || !session.windowOpaqueFallbackView) return NO;
    CjguiSetWindowBackgroundScheme(session, colorScheme);
    if (requestedMode == 0) {
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 0;
        session.windowBackgroundFallbackReason = 0;
        if (outActualMode) *outActualMode = 0;
        if (outReason) *outReason = 0;
        return YES;
    }
    if (requestedMode != 1) return NO;
    BOOL reduce = CjguiWindowReduceTransparency(session);
    session.windowBackgroundReduceTransparency = reduce;
    if (reduce) {
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 2;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 2;
        return YES;
    }
    if (!session.windowMaterialView) {
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 3;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 3;
        return YES;
    }
#ifdef CJGUI_INTERNAL_TESTING
    if (session.forcedWindowMaterialPrepareFailures > 0) {
        session.forcedWindowMaterialPrepareFailures -= 1;
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 4;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 4;
        return YES;
    }
#endif
    NSVisualEffectView *material = session.windowMaterialView;
    material.material = NSVisualEffectMaterialUnderWindowBackground;
    material.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    material.state = NSVisualEffectStateFollowsWindowActiveState;
    if (!material.superview || material.superview != session.windowContentHost) {
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 5;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 5;
        return YES;
    }
#ifdef CJGUI_INTERNAL_TESTING
    if (session.forcedWindowMaterialHostApplyFailures > 0) {
        session.forcedWindowMaterialHostApplyFailures -= 1;
        CjguiSetOpaqueWindowFallback(session);
        session.windowBackgroundActualMode = 2;
        session.windowBackgroundFallbackReason = 5;
        if (outActualMode) *outActualMode = 2;
        if (outReason) *outReason = 5;
        return YES;
    }
#endif
    session.windowOpaqueFallbackView.hidden = YES;
    material.hidden = NO;
    session.windowBackgroundHostAppliedSystem = YES;
    session.windowBackgroundActualMode = 1;
    session.windowBackgroundFallbackReason = 1;
    if (outActualMode) *outActualMode = 1;
    if (outReason) *outReason = 1;
    return YES;
}

static void CjguiReleaseSession(uint64_t token) {
    CjguiFlushFrameCadence();
    if (token == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN || token > kCjguiSessionCapacity) {
        return;
    }
    NSUInteger idx = (NSUInteger)(token - 1);
    CJGuiInternalSession *retiring=gCjguiSessions[idx];
    [retiring.composableSceneOverlay stopAcceptedScenePresent];
    CjguiCancelOriginalCommandKeys(retiring,nil,"window_closed");
    for(CJGuiInternalQueuedInteraction *q in [retiring.pendingInteractions copy])
        if(q.originalCommandKey) {
            CjguiFinishOriginalCommandKey(retiring,q.originalCommandKey,"window_closed",0);
            [retiring.pendingInteractions removeObjectIdenticalTo:q];
        }
    CjguiClearWorkloadAttemptCounts(idx,
        gCjguiSessions[idx] ? gCjguiSessions[idx].sessionGeneration : 0);
    CjguiClearWindowBackgroundSnapshotForSlot(idx,
        gCjguiSessions[idx] ? gCjguiSessions[idx].sessionGeneration : 0);
    CjguiClearViewportSnapshotForSlot(idx,
        gCjguiSessions[idx] ? gCjguiSessions[idx].sessionGeneration : 0);
    CjguiClearPointerStreamSnapshotsForSlot(idx);
    CjguiClearFormTextSnapshot(idx);
    atomic_store(&gCjguiSourceInstallRequest[idx], 0);
    atomic_store(&gCjguiSourceInstallEpoch[idx], 0);
    CjguiRetireSelectionTransferSlot(idx, gCjguiSessions[idx] ? gCjguiSessions[idx].sessionGeneration : 0);
    if(gCjguiSessions[idx])
        CjguiInvalidateCoordinateLifetimeForIdentity(token,gCjguiSessions[idx].sessionGeneration);
    atomic_store_explicit(&gCjguiCoordinateSessionGeneration[idx],0,memory_order_release);
    CjguiClearPointerBeginOriginsForSlot(idx);
    CjguiClearOwnerConsumedPointerGeometryForSlot(idx);
    gCjguiSessionOccupied[idx] = NO;
    gCjguiSessions[idx] = nil;
}

#include "cjgui_macos_command_menu.inc"
// ---- ABI: create ----

// Keep creation's caller turn immutable across the same main hop. These are
// opt-in fixed-ring observations; they introduce no formatter, sampler watch,
// event pump, or different resource/installation path.
static uint64_t CjguiRendererCreatePhase(uint64_t turn, uint32_t kind,
    uint32_t phase, uint64_t span) {
    if (!CjguiOwnerPhaseTraceEnabled()) return 0;
    return CjguiOwnerTraceAppend(kind, 0, turn, 0, 0, UINT64_MAX, phase, span);
}

static uint64_t CjguiRendererCreate(const CjguiInternalRendererConfig *config,
    CjguiInternalRendererStatus *outStatus, uint64_t traceTurn) {
    if (outStatus) {
        *outStatus = CJGUI_INTERNAL_RENDERER_OK;
    }

    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        __block uint64_t token = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(0, 0, 390, ^{
            token = CjguiRendererCreate(config, &status, traceTurn);
        });
        if (outStatus) *outStatus = status;
        return token;
    }

    @autoreleasepool {
        NSLog(@"cjgui: bridge init");

        NSApplication *app = nil;
        uint64_t appPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 391, 0);
        CjguiInternalRendererStatus appStatus = CjguiEnsureApp(&app);
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 391, appPhase);
        if (appStatus != CJGUI_INTERNAL_RENDERER_OK) {
            if (outStatus) *outStatus = appStatus;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }

        uint64_t devicePhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 392, 0);
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 392, devicePhase);
        if (!device) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_METAL_DEVICE_UNAVAILABLE;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        NSLog(@"cjgui: capability check: metal device ok");

        uint64_t queuePhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 393, 0);
        id<MTLCommandQueue> commandQueue = [device newCommandQueue];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 393, queuePhase);
        if (!commandQueue) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_METAL_COMMAND_QUEUE_UNAVAILABLE;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        NSLog(@"cjgui: capability check: command queue ok");

        uint32_t width = config ? config->windowWidth : 0;
        uint32_t height = config ? config->windowHeight : 0;
        if (width == 0) width = 720;
        if (height == 0) height = 420;

        NSRect frame = NSMakeRect(0, 0, (CGFloat)width, (CGFloat)height);
        NSUInteger style = NSWindowStyleMaskTitled |
                           NSWindowStyleMaskClosable |
                           NSWindowStyleMaskMiniaturizable |
                           NSWindowStyleMaskResizable;

        uint64_t windowPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 394, 0);
        CJGuiInternalWindow *window = [[CJGuiInternalWindow alloc] initWithContentRect:frame
                                                       styleMask:style
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 394, windowPhase);
        if (!window) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_WINDOW_CREATE_FAILED;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        window.opaque = NO;
        window.backgroundColor = NSColor.clearColor;
        [window setAcceptsMouseMovedEvents:YES];
        [window setReleasedWhenClosed:NO];
        [window center];
        CjguiPlaceNewWindowWithoutObscuringVisibleSibling(window);
        [window setTitle:@"CJGUI Shared Operation"];
        NSLog(@"cjgui: window created");

        uint64_t viewPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 395, 0);
        CJGuiInternalMetalView *view = [[CJGuiInternalMetalView alloc]
            initWithFrame:frame device:device commandQueue:commandQueue];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 395, viewPhase);
        if (!view) {
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_METAL_LAYER_UNAVAILABLE;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }

        uint64_t hostPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 396, 0);
        NSView *contentHost = [[NSView alloc] initWithFrame:frame];
        contentHost.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        NSView *opaqueFallback = [[NSView alloc] initWithFrame:contentHost.bounds];
        opaqueFallback.wantsLayer = YES;
        opaqueFallback.layer.opaque = YES;
        opaqueFallback.layer.backgroundColor = [NSColor colorWithCalibratedRed:0.08 green:0.16 blue:0.20 alpha:1.0].CGColor;
        opaqueFallback.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [contentHost addSubview:opaqueFallback];
        NSVisualEffectView *materialView = [[NSVisualEffectView alloc] initWithFrame:contentHost.bounds];
        if (materialView) {
            materialView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
            materialView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
            materialView.state = NSVisualEffectStateFollowsWindowActiveState;
            materialView.material = NSVisualEffectMaterialUnderWindowBackground;
            materialView.hidden = YES;
            [contentHost addSubview:materialView];
        }
        view.frame = contentHost.bounds;
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [contentHost addSubview:view];
        [window setContentView:contentHost];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 396, hostPhase);
        NSLog(@"cjgui: metal setup complete");
        if (getenv("CJGUI_OWNED_POINTER_TRACE")) {
            NSPoint zero=[window convertPointToScreen:NSZeroPoint];
            NSPoint content=[contentHost convertPoint:NSZeroPoint toView:nil];
            NSRect wf=window.frame;
            fprintf(stderr,"CJGUI_OWNED_WINDOW_GEOMETRY pid=%d window=%ld frame_x=%.3f frame_y=%.3f frame_w=%.3f frame_h=%.3f base_x=%.3f base_y=%.3f content_x=%.3f content_y=%.3f quartz_top=%.3f renderer_limit=40\n",
                getpid(),(long)window.windowNumber,wf.origin.x,wf.origin.y,wf.size.width,wf.size.height,
                zero.x,zero.y,content.x,content.y,NSMaxY(NSScreen.screens.firstObject.frame));
        }


        uint64_t showPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 397, 0);
        [window makeKeyAndOrderFront:nil];
        [app activateIgnoringOtherApps:YES];
        CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 397, showPhase);

        uint64_t sessionPhase = CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_BEGIN, 398, 0);
        @try {
        CJGuiInternalSession *session = [[CJGuiInternalSession alloc] init];
        session.app = app;
        session.window = window;
        window.cjguiSession = session;
        session.view = view;
        session.windowContentHost = contentHost;
        session.windowMaterialView = materialView;
        session.windowOpaqueFallbackView = opaqueFallback;
        session.windowBackgroundAcceptedSceneVersion = 0;
        session.windowBackgroundRequestedMode = 0;
        session.windowBackgroundColorScheme = CjguiWindowColorSchemeForAppearance(app.effectiveAppearance);
        CjguiSetWindowBackgroundScheme(session, session.windowBackgroundColorScheme);
        session.windowBackgroundActualMode = 0;
        session.windowBackgroundFallbackReason = 0;
        session.windowBackgroundCompletion = 0;
        session.windowBackgroundBackend = materialView ? 1 : 0;
        session.windowBackgroundReduceTransparency = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
        session.windowBackgroundWindowActive = window.isKeyWindow && app.isActive;
        view.sessionToken = session.rendererSessionToken;
        session.device = device;
        session.commandQueue = commandQueue;
        session.composableImageDomain = CjguiAcquireComposableImageDomain(app, device);
        if (!session.composableImageDomain) {
            [view invalidateBridgeResources];
            [window close];
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        [window setDelegate:session];
        // A screen move may leave point bounds unchanged while the backing
        // scale changes. That transition needs the same Cangjie scene/derived
        // resource transaction as an ordinary resize; render-time drawable
        // updates alone would retain text rasterized at the former scale.
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                 selector:@selector(windowDidChangeBackingProperties:)
                                                     name:NSWindowDidChangeBackingPropertiesNotification
                                                   object:window];
        [[NSWorkspace.sharedWorkspace notificationCenter] addObserver:session
             selector:@selector(windowBackgroundEnvironmentDidChange:)
                 name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                  selector:@selector(windowBackgroundEnvironmentDidChange:)
                                                      name:NSApplicationDidBecomeActiveNotification object:app];
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                  selector:@selector(windowBackgroundEnvironmentDidChange:)
                                                      name:NSApplicationDidResignActiveNotification object:app];
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                  selector:@selector(applicationVisibilityDidChange:)
                                                      name:NSApplicationDidHideNotification object:app];
        [[NSNotificationCenter defaultCenter] addObserver:session
                                                  selector:@selector(applicationVisibilityDidChange:)
                                                      name:NSApplicationDidUnhideNotification object:app];
        objc_setAssociatedObject(window, &CJGuiSessionWindowAssociationKey,
                                 session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        uint64_t token = CjguiAllocateSession(session);
        if (token == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            // Table full: tear down the freshly created resources.
            [view invalidateBridgeResources];
            [window setDelegate:nil];
            [window close];
            objc_setAssociatedObject(window, &CJGuiSessionWindowAssociationKey, nil,
                                     OBJC_ASSOCIATION_ASSIGN);
            CjguiReleaseComposableImageDomain(session);
            session.composableImageDomain = nil;
            if (outStatus) *outStatus = CJGUI_INTERNAL_RENDERER_SESSION_TABLE_FULL;
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN;
        }
        CjguiImageDomainRetainSession(session.composableImageDomain);
        CjguiPublishWindowBackgroundSnapshot(session);
        CjguiPublishViewportSnapshot(session);

        return token;
        } @finally {
            CjguiRendererCreatePhase(traceTurn, CJGUI_OWNER_TRACE_PHASE_END, 398, sessionPhase);
        }
    }
}

uint64_t cjgui_internal_renderer_create(const CjguiInternalRendererConfig *config,
    CjguiInternalRendererStatus *outStatus) {
    return CjguiRendererCreate(config, outStatus,
        CjguiOwnerTraceCurrentTurn());
}

// ---- ABI: window title ----

static CjguiInternalRendererStatus
CjguiSetWindowTitleOnMain(uint64_t session, const char *title) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || !title || title[0] == '\0') {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSString *value = [NSString stringWithUTF8String:title];
    if (!value || value.length == 0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    [ctx.window setTitle:value];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_window_title(uint64_t session, const char *title) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiSetWindowTitleOnMain(session, title);
        });
        return status;
    }
    return CjguiSetWindowTitleOnMain(session, title);
}

// ---- ABI: narrow user-assistance bridge (experimental) ----

static CjguiInternalRendererStatus
CjguiChooseDirectoryOnMain(uint64_t session, char *out_path, uint32_t capacity, uint8_t *out_chosen) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!out_path || capacity == 0 || !out_chosen) {
        return CJGUI_INTERNAL_RENDERER_INVALID_ARGUMENT;
    }
    *out_chosen = 0;
    out_path[0] = '\0';
    // A panel opened while the application is inactive can be presented behind
    // another app, together with its first-use folder-consent alert. The host
    // then sits in an unanswered modal session, which blocks its own input and
    // hides its accessibility tree until the panel is found. Activate and key
    // the host first so the panel and any consent alert are in front of it.
    [NSApp activateIgnoringOtherApps:YES];
    [ctx.window makeKeyAndOrderFront:nil];
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = NO;
    panel.canChooseDirectories = YES;
    panel.allowsMultipleSelection = NO;
    panel.prompt = @"选择项目目录";
    if (getenv("CJGUI_DIRECTORY_PANEL_TRACE"))
        fprintf(stderr, "CJGUI_DIRECTORY_PANEL stage=open active=%d window_key=%d\n",
                NSApp.isActive ? 1 : 0, ctx.window.isKeyWindow ? 1 : 0);
    NSModalResponse response = [panel runModal];
    // Return keyboard focus to the host window: a cancelled or failed panel can
    // otherwise leave the application without a key window, so later typing
    // reaches no text field even though the process and rendering stay alive.
    [NSApp activateIgnoringOtherApps:YES];
    [ctx.window makeKeyAndOrderFront:nil];
    BOOL chosen = response == NSModalResponseOK && panel.URL.path.length > 0;
    if (getenv("CJGUI_DIRECTORY_PANEL_TRACE"))
        fprintf(stderr, "CJGUI_DIRECTORY_PANEL stage=close chosen=%d active=%d window_key=%d\n",
                chosen ? 1 : 0, NSApp.isActive ? 1 : 0, ctx.window.isKeyWindow ? 1 : 0);
    if (!chosen) {
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    const char *utf8 = panel.URL.fileSystemRepresentation;
    size_t length = strlen(utf8);
    if (length + 1 > (size_t)capacity) {
        return CJGUI_INTERNAL_RENDERER_BUFFER_TOO_SMALL;
    }
    memcpy(out_path, utf8, length + 1);
    *out_chosen = 1;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_choose_directory(uint64_t session,
                                         char *out_path,
                                         uint32_t capacity,
                                         uint8_t *out_chosen) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiChooseDirectoryOnMain(session, out_path, capacity, out_chosen);
        });
        return status;
    }
    return CjguiChooseDirectoryOnMain(session, out_path, capacity, out_chosen);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_copy_to_pasteboard(const char *text) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiCopyToPasteboardOnMain(text, nil);
        });
        return status;
    }
    return CjguiCopyToPasteboardOnMain(text, nil);
}


int32_t
cjgui_internal_renderer_set_composable_range_edit_delta(uint64_t session, int32_t enabled) {
    // The flag is read by the main-thread text delegate, so follow the same
    // main-thread contract as the other session setters: a caller on another
    // thread is served through one main-queue hop when dispatching is enabled,
    // and refused explicitly when it is not.
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block int32_t status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            CJGuiInternalSession *resolved = CjguiLookupSession(session);
            if (!resolved) {
                status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
                return;
            }
            resolved.rangeTextEditDeltaDeliveryEnabled = enabled != 0;
            status = CJGUI_INTERNAL_RENDERER_OK;
        });
        return status;
    }
    CJGuiInternalSession *resolved = CjguiLookupSession(session);
    if (!resolved) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    resolved.rangeTextEditDeltaDeliveryEnabled = enabled != 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_owned_text_session(uint64_t session, uint64_t nodeId,
                                                          int64_t resourceId, uint32_t nodeKind,
                                                          uint64_t bindingEpoch, uint32_t enabled) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_composable_owned_text_session(session, nodeId, resourceId,
                                                                               nodeKind, bindingEpoch, enabled);
        });
        return status;
    }
    CJGuiInternalSession *resolved = CjguiLookupSession(session);
    if (!resolved) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    BOOL bindingChanged = resolved.ownedTextSessionBindingEpoch != bindingEpoch ||
        resolved.ownedTextSessionEnabled != (enabled != 0) ||
        (enabled && (resolved.ownedTextSessionNodeId != nodeId ||
                     resolved.ownedTextSessionResourceId != resourceId ||
                     resolved.ownedTextSessionNodeKind != nodeKind));
    if (enabled) {
        if (nodeId == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        if (nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            resolved.ownedTextSourceNodeId = nodeId;
            resolved.ownedTextSourceResourceId = resourceId;
            resolved.ownedTextSourceNodeKind = nodeKind;
        }
        resolved.ownedTextSessionEnabled = YES;
        resolved.ownedTextSessionNodeId = nodeId;
        resolved.ownedTextSessionResourceId = resourceId;
        resolved.ownedTextSessionNodeKind = nodeKind;
        resolved.ownedTextSessionBindingEpoch = bindingEpoch;
    } else {
        resolved.ownedTextSourceNodeId = 0;
        resolved.ownedTextSourceResourceId = -1;
        resolved.ownedTextSourceNodeKind = 0;
        resolved.ownedTextSessionEnabled = NO;
        resolved.ownedTextSessionNodeId = 0;
        resolved.ownedTextSessionResourceId = -1;
        resolved.ownedTextSessionNodeKind = 0;
        resolved.ownedTextSessionBindingEpoch = bindingEpoch;
    }
    if (bindingChanged) {
        resolved.residentTextSource = nil;
        [resolved.composableSceneOverlay resetCaretBlink];
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_context_menu_guard(uint64_t session, uint64_t sceneVersion,
    uint64_t layerScope, uint64_t requestId, uint64_t layerNodeId, int64_t resourceId,
    uint32_t nodeKind, int64_t x, int64_t y, int64_t width, int64_t height, uint32_t enabled) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_composable_context_menu_guard(session, sceneVersion,
                layerScope, requestId, layerNodeId, resourceId, nodeKind, x, y, width, height, enabled);
        });
        return status;
    }
    CJGuiInternalSession *resolved = CjguiLookupSession(session);
    if (!resolved) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!enabled) {
        // A delayed close for an older request must never withdraw the new
        // accepted menu's outside-click guard.
        if (resolved.composableContextMenuGuardRequestId == requestId) {
            resolved.composableContextMenuGuardEnabled = NO;
            resolved.composableContextMenuGuardSceneVersion = 0;
            resolved.composableContextMenuGuardLayerScope = 0;
            resolved.composableContextMenuGuardRequestId = 0;
            resolved.composableContextMenuGuardLayerNodeId = 0;
            resolved.composableContextMenuGuardResourceId = -1;
            resolved.composableContextMenuGuardNodeKind = 0;
            resolved.composableContextMenuGuardBounds = NSZeroRect;
        }
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (sceneVersion != resolved.composableSceneVersion) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (requestId == 0 || layerScope == 0 || layerNodeId == 0 || width <= 0 || height <= 0 ||
        !resolved.composableSceneOverlay) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    BOOL foundLayer = NO;
    for (CJGuiInternalComposableSceneNode *node in resolved.composableSceneOverlay.nodes) {
        if (node.node.nodeId == layerNodeId && node.node.resourceId == resourceId &&
            node.node.nodeKind == nodeKind && node.node.inputScope == layerScope) {
            foundLayer = YES;
            break;
        }
    }
    if (!foundLayer) return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    resolved.composableContextMenuGuardSceneVersion = sceneVersion;
    resolved.composableContextMenuGuardLayerScope = layerScope;
    resolved.composableContextMenuGuardRequestId = requestId;
    resolved.composableContextMenuGuardLayerNodeId = layerNodeId;
    resolved.composableContextMenuGuardResourceId = resourceId;
    resolved.composableContextMenuGuardNodeKind = nodeKind;
    resolved.composableContextMenuGuardBounds = NSMakeRect((CGFloat)x, (CGFloat)y, (CGFloat)width, (CGFloat)height);
    resolved.composableContextMenuGuardEnabled = YES;
    // Diagnostic coordinate bridge for real CGEvent acceptance. The view's
    // local origin is the accepted host viewport origin; convert through the
    // actual overlay window instead of estimating from an accessibility frame
    // or the title bar. AppKit screen coordinates are bottom-left based, while
    // CG mouse coordinates use the primary display's top-left origin.
    CJGuiInternalComposableSceneOverlay *overlay = resolved.composableSceneOverlay;
    NSPoint windowOrigin = [overlay convertPoint:NSMakePoint(0.0, 0.0) toView:nil];
    NSPoint cocoaScreenOrigin = overlay.window ? [overlay.window convertPointToScreen:windowOrigin] : NSZeroPoint;
    NSScreen *primaryScreen = NSScreen.mainScreen;
    CGFloat primaryMaxY = primaryScreen ? NSMaxY(primaryScreen.frame) : 0.0;
    CGFloat cgScreenY = primaryMaxY - cocoaScreenOrigin.y;
    NSLog(@"CJGUI_CONTEXT_MENU_SCREEN request_id=%llu session=%llu scene=%llu viewport_screen=%.3f,%.3f",
          (unsigned long long)requestId, (unsigned long long)resolved.rendererSessionToken,
          (unsigned long long)sceneVersion, cocoaScreenOrigin.x, cgScreenY);
    return CJGUI_INTERNAL_RENDERER_OK;
}
#include "cjgui_macos_frame_submission.inc"

// ---- ABI: generic composable command menu ----

static BOOL CjguiComposableCommandMenuStagingIsComplete(CJGuiInternalSession *ctx) {
    if (!ctx || ctx.stagedComposableCommandMenuVersion == 0) return NO;
    for (CJGuiInternalComposableCommandMenuItem *item in ctx.stagedComposableCommandMenuItems) {
        if (item.commandId.length == 0 || item.title.length == 0) return NO;
    }
    return YES;
}

static BOOL CjguiComposableCommandMenuItemsEqual(
    NSArray<CJGuiInternalComposableCommandMenuItem *> *left,
    NSArray<CJGuiInternalComposableCommandMenuItem *> *right) {
    if (left.count != right.count) return NO;
    for (NSUInteger index = 0; index < left.count; index++) {
        CJGuiInternalComposableCommandMenuItem *a = left[index];
        CJGuiInternalComposableCommandMenuItem *b = right[index];
        if (![a.commandId isEqualToString:b.commandId] || ![a.title isEqualToString:b.title] ||
            ![a.menuGroup isEqualToString:b.menuGroup] || ![a.shortcut isEqualToString:b.shortcut] ||
            a.menuSection != b.menuSection || a.focusScope != b.focusScope || a.enabled != b.enabled ||
            a.checked != b.checked || a.presentationOnly != b.presentationOnly ||
            a.completionPolicy!=b.completionPolicy || a.declarationToken!=b.declarationToken ||
            a.targetNodeId!=b.targetNodeId || a.targetResourceId!=b.targetResourceId ||
            a.targetNodeKind!=b.targetNodeKind) {
            return NO;
        }
    }
    return YES;
}

static uint64_t CjguiComposableCommandMenuActiveFocusScope(CJGuiInternalSession *ctx) {
    CJGuiInternalComposableSceneNode *active = [ctx.composableSceneOverlay activeFocusableNode];
    return active ? active.node.inputScope : 0;
}

static BOOL CjguiCommitStagedComposableCommandMenu(CJGuiInternalSession *ctx) {
    BOOL changed = !CjguiComposableCommandMenuItemsEqual(
        ctx.composableCommandMenuItems, ctx.stagedComposableCommandMenuItems);
    ctx.composableCommandMenuItems = [ctx.stagedComposableCommandMenuItems mutableCopy] ?: [NSMutableArray array];
    ctx.composableCommandMenuVersion = ctx.stagedComposableCommandMenuVersion;
    return changed;
}

static CjguiInternalRendererStatus CjguiConfigureComposableCommandMenuOnMain(
    uint64_t session, uint64_t projectionVersion, uint32_t itemCount) {
    if (projectionVersion == 0 || itemCount > 128) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSMutableArray<CJGuiInternalComposableCommandMenuItem *> *staged =
        [NSMutableArray arrayWithCapacity:itemCount];
    for (uint32_t index = 0; index < itemCount; index++) {
        CJGuiInternalComposableCommandMenuItem *item = [[CJGuiInternalComposableCommandMenuItem alloc] init];
        if (!item) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        item.commandId = @""; item.title = @""; item.menuGroup = @""; item.shortcut = @"";
        item.menuSection = 0; item.enabled = NO; item.checked = NO;
        [staged addObject:item];
    }
    ctx.stagedComposableCommandMenuItems = staged;
    ctx.stagedComposableCommandMenuVersion = projectionVersion;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_composable_command_menu(
    uint64_t session, uint64_t projectionVersion, uint32_t itemCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, projectionVersion, CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_CONFIGURE, ^{
            status = CjguiConfigureComposableCommandMenuOnMain(session, projectionVersion, itemCount);
        });
        return status;
    }
    return CjguiConfigureComposableCommandMenuOnMain(session, projectionVersion, itemCount);
}

static CjguiInternalRendererStatus CjguiSetComposableCommandMenuItemOnMain(
    uint64_t session, uint32_t itemIndex, const char *commandId, const char *title,
    const char *menuGroup, const char *shortcut, uint32_t menuSection, uint64_t focusScope, uint8_t enabled,
    uint8_t checked, uint8_t presentationOnly) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (ctx.destroyed || itemIndex >= ctx.stagedComposableCommandMenuItems.count || !commandId || !title ||
        !menuGroup || !shortcut || ctx.stagedComposableCommandMenuVersion == 0) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *nativeCommandId = [NSString stringWithUTF8String:commandId];
    NSString *nativeTitle = [NSString stringWithUTF8String:title];
    NSString *nativeMenuGroup = [NSString stringWithUTF8String:menuGroup];
    NSString *nativeShortcut = [NSString stringWithUTF8String:shortcut];
    if (nativeCommandId.length == 0 || nativeTitle.length == 0 || !nativeMenuGroup || !nativeShortcut) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CJGuiInternalComposableCommandMenuItem *item = ctx.stagedComposableCommandMenuItems[itemIndex];
    item.commandId = nativeCommandId;
    item.title = nativeTitle;
    item.menuGroup = nativeMenuGroup;
    item.shortcut = nativeShortcut;
    item.menuSection = menuSection;
    item.focusScope = focusScope;
    item.enabled = enabled != 0;
    item.checked = checked != 0;
    item.presentationOnly = presentationOnly != 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_command_menu_item(
    uint64_t session, uint32_t itemIndex, const char *commandId, const char *title,
    const char *menuGroup, const char *shortcut, uint32_t menuSection, uint64_t focusScope, uint8_t enabled,
    uint8_t checked, uint8_t presentationOnly) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, itemIndex, CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_ITEM, ^{
            status = CjguiSetComposableCommandMenuItemOnMain(session, itemIndex, commandId, title, menuGroup,
                                                              shortcut, menuSection, focusScope, enabled, checked,
                                                              presentationOnly);
        });
        return status;
    }
    return CjguiSetComposableCommandMenuItemOnMain(session, itemIndex, commandId, title, menuGroup,
                                                    shortcut, menuSection, focusScope, enabled, checked,
                                                    presentationOnly);
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_command_completion_policy(
    uint64_t session,uint32_t itemIndex,uint32_t policy) {
    if(policy>1)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if(!ctx.stagedComposableCommandMenuVersion || itemIndex>=ctx.stagedComposableCommandMenuItems.count)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        ctx.stagedComposableCommandMenuItems[itemIndex].completionPolicy=policy;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_command_identity(
    uint64_t session,uint32_t itemIndex,uint64_t declarationToken,
    uint64_t targetNodeId,int64_t targetResourceId,uint32_t targetNodeKind) {
    // A manual node reference has no business resource; -1 is its declared
    // absence, not a missing identity. Only values below the shared sentinel
    // are invalid.
    if (!declarationToken || !targetNodeId || targetResourceId<-1 || !targetNodeKind)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (!ctx.stagedComposableCommandMenuVersion || itemIndex>=ctx.stagedComposableCommandMenuItems.count)
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CJGuiInternalComposableCommandMenuItem *item=ctx.stagedComposableCommandMenuItems[itemIndex];
        if (!item.commandId.length) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        item.declarationToken=declarationToken;item.targetNodeId=targetNodeId;
        item.targetResourceId=targetResourceId;item.targetNodeKind=targetNodeKind;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus cjgui_internal_renderer_stage_installed_history_continuity(uint64_t session,
    uint32_t itemIndex, uint64_t transfer, uint64_t previousToken, uint64_t stagedToken) {
    if (!transfer || !previousToken || !stagedToken || previousToken == stagedToken)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    return CjguiInstalledRangeRunOnMainNamed(session, __func__, ^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if (ctx.stagedComposableCommandMenuVersion != ctx.composableSceneVersion ||
            ctx.installedRangeBasis.selectionTransferId != transfer ||
            itemIndex >= ctx.stagedComposableCommandMenuItems.count) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        CJGuiInternalComposableCommandMenuItem *item = ctx.stagedComposableCommandMenuItems[itemIndex];
        if (!item.enabled || item.completionPolicy != 1 || item.declarationToken != stagedToken ||
            item.historyContinuityTransfer) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        item.historyContinuityTransfer = transfer;
        item.historyContinuityPreviousToken = previousToken;
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

static BOOL CjguiRefreshQueuedHistoryDeclarationAtSelection(CJGuiInternalSession *ctx,
    CJGuiInternalQueuedInteraction *queued, CjguiCaretInputSnapshot *installation,
    NSArray<CJGuiInternalComposableCommandMenuItem *> *previousMenu) {
    if (!installation || !CjguiInteractionIsTextHistory(queued) ||
        !CjguiInteractionHasOwnerReceiptPolicy(queued) || queued.ownerHandoff ||
        queued.originalHistoryDeclarationToken) return NO;
    CjguiInternalCommandSource source = queued.commandSource;
    CjguiInternalInstalledRangeCandidate actual = installation.candidate;
    CjguiCaretInputBranch *branch = queued.caretInputBranch;
    CJGuiInternalComposableSceneNode *focused = [ctx.composableSceneOverlay activeFocusableNode];
    if (!source.originSerial || !source.declarationToken || !queued.commandSourceWasKeyWindow ||
        NSApp.keyWindow != ctx.window || !CjguiInputProxyIsFirstResponder(ctx.composableSceneOverlay) ||
        source.sessionGeneration != actual.rendererSessionGeneration || queued.inputSessionGeneration != source.sessionGeneration ||
        source.bindingEpoch != actual.bindingEpoch || source.ownerVersion != installation.acceptedVersion ||
        source.capturedScene != ctx.composableSceneVersion ||
        source.focusedNodeId != actual.nodeId || source.focusedResourceId != actual.resourceId ||
        source.focusedNodeKind != installation.nodeKind || !focused ||
        focused.node.inputScope != queued.commandFocusScope ||
        !branch.valid || branch != ctx.caretInputBranch || branch.settledSequence != queued.inputPreviousSequence ||
        queued.inputPreviousSequence == UINT64_MAX || queued.inputSequence != queued.inputPreviousSequence + 1 ||
        !CjguiOriginalCommandSnapshotsEqual(queued.commandCaretSource, installation) ||
        !CjguiOriginalCommandSnapshotsEqual(queued.caretInputOrigin, installation) ||
        !CjguiOriginalCommandSnapshotsEqual(branch.result, installation) ||
        queued.commandCaretSource.acceptedSequence != installation.acceptedSequence ||
        queued.caretInputOrigin.acceptedSequence != installation.acceptedSequence ||
        branch.result.acceptedSequence != installation.acceptedSequence) return NO;

    CJGuiInternalComposableCommandMenuItem *prior = nil;
    for (CJGuiInternalComposableCommandMenuItem *item in previousMenu) {
        if (item.declarationToken == source.declarationToken && item.enabled && item.completionPolicy == 1 &&
            item.focusScope == queued.commandFocusScope && item.targetNodeId == source.targetNodeId &&
            item.targetResourceId == source.targetResourceId && item.targetNodeKind == source.targetNodeKind &&
            [item.shortcut isEqualToString:queued.formText]) {
            prior = item;
            break;
        }
    }
    if (!prior) return NO;
    CJGuiInternalComposableCommandMenuItem *replacement = nil;
    for (CJGuiInternalComposableCommandMenuItem *item in ctx.composableCommandMenuItems) {
        if (item.enabled && item.declarationToken && item.completionPolicy == prior.completionPolicy &&
            item.focusScope == prior.focusScope && item.targetNodeId == prior.targetNodeId &&
            item.targetResourceId == prior.targetResourceId && item.targetNodeKind == prior.targetNodeKind &&
            [item.shortcut isEqualToString:prior.shortcut] && [item.commandId isEqualToString:prior.commandId]) {
            if (replacement) return NO;
            replacement = item;
        }
    }
    if (!replacement || replacement.historyContinuityTransfer != actual.nonce ||
        replacement.historyContinuityPreviousToken != source.declarationToken ||
        replacement.declarationToken == source.declarationToken) return NO;

    // Native B can already own the key while the owner publishes B's menu.
    // Certify only the unchanged declaration for the same queued command and
    // exact installation. The FIFO, origin serial and caret sequence stay put.
    if (getenv("CJGUI_COMMAND_ORIGIN_TRACE")) fprintf(stderr,
        "CJGUI_HISTORY_DECLARATION_AT_SELECTION sequence=%llu transfer=%llu binding=%llu token=%llu:%llu\n",
        (unsigned long long)queued.inputSequence, (unsigned long long)actual.nonce,
        (unsigned long long)actual.bindingEpoch, (unsigned long long)source.declarationToken,
        (unsigned long long)replacement.declarationToken);
    queued.originalHistoryDeclarationToken = source.declarationToken;
    source.declarationToken = replacement.declarationToken;
    queued.commandSource = source;
    return YES;
}

static CjguiInternalRendererStatus CjguiCommitComposableCommandMenuWithInstallationOnMain(
    uint64_t session,CjguiCaretInputSnapshot *installation) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.window || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (ctx.stagedComposableCommandMenuVersion != ctx.composableSceneVersion ||
        !CjguiComposableCommandMenuStagingIsComplete(ctx)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if(installation && !CjguiCaretSnapshotMatchesActual(ctx,installation))return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    NSArray<CJGuiInternalComposableCommandMenuItem *> *previousMenu = installation ? CjguiPublishedCommandSourceItems(ctx) : nil;
    BOOL menuProjectionChanged = CjguiCommitStagedComposableCommandMenu(ctx);
    BOOL rawChanged=NO;
    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
        CjguiOriginalCommandKey *input=q.originalCommandKey;
        if (!input) {
            if (CjguiRefreshQueuedHistoryDeclarationAtSelection(ctx, q, installation, previousMenu)) rawChanged = YES;
            continue;
        }
        if(input.phase!=0 || input.refusalReason)continue;
        // Menu publication can precede delivery of the actual restore receipt.
        // Waiting presentation keys do not carry a menu declaration.
        if(CjguiOriginalKeyAwaitsPresentationCommit(ctx,input))continue;
        CjguiOwnerSelectionHandoff *h=input.handoff;
        BOOL originalInstallation=installation && h.valid && h.installedBCommitted &&
            input.command.admissionAccepted && input.command.retiredByInstallation &&
            input.command.selectionHandoff==h && input.activation==input.command.originalActivation &&
            input.origin.originSerial==input.command.origin.originSerial &&
            input.origin.declarationToken==input.command.origin.declarationToken &&
            input.domain==input.command.producerDomain && input.actionSequence==input.command.pressSequence &&
            input.command.transferId==installation.candidate.nonce && h.transferId==installation.candidate.nonce &&
            h.installedBRootIdentity==h.identity && input.branch==h.branch && h.branch.valid &&
            ctx.caretInputBranch==h.branch && CjguiOriginalCommandSnapshotsEqual(h.installedB,installation);
        BOOL actualPrefix=installation && input.completedB && input.publicationB==installation &&
            input.branch.result==installation && input.branch.valid && ctx.caretInputBranch==input.branch;
        BOOL ackInstallation=installation && input.waitingHandoff &&
            CjguiOriginalKeyHasRangeHop(ctx,input,input.waitingHandoff) && input.waitingHandoff.installedBCommitted &&
            CjguiOriginalCommandSnapshotsEqual(input.waitingHandoff.installedB,installation);
        if(originalInstallation || actualPrefix || ackInstallation) {
            CjguiCertifyOriginalCommandDeclarationAtB(ctx,input,installation);rawChanged=YES;
        } else if(!CjguiOriginalCommandDeclarationLive(ctx,input)) {
            CjguiPointerTerminalCustody *terminal=input.pointerTerminal;
            if(input.dependency==CjguiOriginalKeyOwnerEdit && !input.completedB &&
                h==ctx.ownerSelectionHandoff && !h.completed && CjguiOriginalKeyHasStructuralEdit(h) &&
                input.branch==h.branch && h.branch.valid && ctx.caretInputBranch==h.branch &&
                input.originalA==h.initialA && input.origin.sessionGeneration==h.generation &&
                input.origin.bindingEpoch==h.bindingEpoch && input.window==ctx.window &&
                input.event.window==ctx.window && NSApp.keyWindow==ctx.window)continue;
            // A key held under the actual stationary UP still belongs to
            // the pointer completion, even when BEGIN has no text client
            // yet. A menu refresh cannot certify or retire that completion.
            BOOL awaitsPointerEnd=input.dependency==CjguiOriginalKeyPointerEnd &&
                terminal && terminal==ctx.pointerTerminalCustody && !terminal.completed && !input.completedB &&
                input.origin.sessionGeneration==ctx.sessionGeneration && terminal.generation==ctx.sessionGeneration &&
                terminal.window==ctx.window && input.window==ctx.window &&
                input.event.window==ctx.window && NSApp.keyWindow==ctx.window &&
                (CjguiPointerMayAcquireOriginalKeySource(terminal) ||
                 (!input.declaration && CjguiPointerMayAcquireDragEndSource(terminal)) ||
                 (input.pointerHistorySource && !terminal.refusalReason && CjguiPointerHasStationaryEnd(terminal)));
            if(input.dependency==CjguiOriginalKeyPointerEnd && getenv("CJGUI_KEY_ENTRY_TRACE")) {
                fprintf(stderr,"CJGUI_POINTER_MENU_KEY phase=%s mono_ns=%llu time=%.9f key=%u type=%lu "
                    "scene=%llu transfer=%llu binding=%llu gesture=%llu end_sequence=%llu active=%d "
                    "begin_installed=%d end_installed=%d reason=%s\n",
                    awaitsPointerEnd ? "await_pointer_end" : "refused",
                    (unsigned long long)CjguiOwnerTraceNanoseconds(),input.event.timestamp,input.event.keyCode,
                    (unsigned long)input.event.type,(unsigned long long)ctx.composableSceneVersion,
                    (unsigned long long)installation.candidate.nonce,(unsigned long long)ctx.ownedTextSessionBindingEpoch,
                    (unsigned long long)terminal.originalEnd.pointerStreamBindingEpoch,
                    (unsigned long long)terminal.originalEnd.pointerStreamLastSequence,
                    terminal==ctx.pointerTerminalCustody,terminal.acquiredAtBegin!=nil,terminal.completed,
                    terminal.refusalReason.UTF8String ?: "-");
            }
            if(awaitsPointerEnd)continue;
            input.refusalReason=@"original_declaration_replaced_without_installation";rawChanged=YES;
        }
    }
    if(rawChanged)CjguiOwnerPumpTicketNoteWork(ctx);
    // NSApp.mainMenu projects only the current key window. A background
    // window keeps its own scalar command state without replacing that
    // process-global projection; a same-key state-only update rebuilds only
    // when the actual menu projection changes.
    if (menuProjectionChanged && ctx.window == NSApp.keyWindow) {
        CjguiRebuildComposableCommandMenuForKeyWindow();
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiCommitComposableCommandMenuOnMain(uint64_t session) {
    return CjguiCommitComposableCommandMenuWithInstallationOnMain(session,nil);
}

CjguiInternalRendererStatus cjgui_internal_renderer_commit_installed_selection_command_menu(uint64_t session,
    uint64_t transfer,uint64_t generation,uint64_t binding,int64_t version,int64_t revision) {
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        CjguiCaretInputSnapshot *actual=CjguiCaptureCaretInputSnapshot(ctx);
        BOOL actualCurrent=actual && CjguiCaretSnapshotMatchesActual(ctx,actual);
        if(!transfer || !actual || ctx.sessionGeneration!=generation || actual.candidate.nonce!=transfer ||
            actual.candidate.bindingEpoch!=binding || ctx.ownedTextSessionBindingEpoch!=binding ||
            actual.acceptedVersion!=version || ctx.selectionReceiptOwnerVersion!=version ||
            ctx.selectionReceiptOwnerRevision!=revision || !actualCurrent) {
            if(getenv("CJGUI_COMMAND_ORIGIN_TRACE"))fprintf(stderr,
                "CJGUI_INSTALLED_COMMAND_PUBLICATION_REFUSED transfer=%llu:%llu generation=%llu:%llu binding=%llu:%llu:%llu owner=%lld:%lld:%lld revision=%lld:%lld actual_current=%d\n",
                (unsigned long long)transfer,(unsigned long long)actual.candidate.nonce,
                (unsigned long long)generation,(unsigned long long)ctx.sessionGeneration,
                (unsigned long long)binding,(unsigned long long)actual.candidate.bindingEpoch,
                (unsigned long long)ctx.ownedTextSessionBindingEpoch,(long long)version,
                (long long)actual.acceptedVersion,(long long)ctx.selectionReceiptOwnerVersion,
                (long long)revision,(long long)ctx.selectionReceiptOwnerRevision,actualCurrent);
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        }
        // Use the already recorded actual completion/prefix object, rather
        // than replacing any raw key's frozen proof with this readback.
        CjguiCaretInputSnapshot *recorded=actual;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
            if(q.originalCommandKey.publicationB.candidate.nonce==transfer &&
                CjguiOriginalCommandSnapshotsEqual(q.originalCommandKey.publicationB,actual)) {
                recorded=q.originalCommandKey.publicationB;break;
            }
        return CjguiCommitComposableCommandMenuWithInstallationOnMain(session,recorded);
    });
}

CjguiInternalRendererStatus
cjgui_internal_renderer_commit_composable_command_menu(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_COMMAND_MENU_COMMIT, ^{
            status = CjguiCommitComposableCommandMenuOnMain(session);
        });
        return status;
    }
    return CjguiCommitComposableCommandMenuOnMain(session);
}

#import "cjgui_macos_preparation_packet.h"
#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_preparation_packet.m"
#endif
#include "cjgui_macos_scene_preparation.inc"

#include "cjgui_macos_scene_staging.inc"
#include "cjgui_macos_source_proxy_installation.inc"

static CjguiInternalRendererStatus CjguiRestoreComposableSelection(uint64_t session, uint64_t nodeId,
    int64_t resourceId, uint32_t nodeKind, uint64_t sceneVersion, const char *expectedValue,
    uint32_t selectionStart, uint32_t selectionEnd, BOOL revealCaret,
    uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd || !expectedValue) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0; *outSelectionEnd = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        uint64_t dispatchStarted = cjgui_internal_renderer_owner_trace_ns();
        CjguiOwnerTraceDispatchSync(session, nodeId, CJGUI_OWNER_PHASE_NATIVE_RESTORE_SELECTION, ^{
            uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
            status = CjguiRestoreComposableSelectionOnMain(session, nodeId, resourceId, nodeKind,
                sceneVersion, expectedValue, selectionStart, selectionEnd, revealCaret, outSelectionStart, outSelectionEnd);
            CjguiTraceOwnerPhase(session, "restore_composable_selection.main", mainStarted);
        });
        CjguiTraceOwnerPhase(session, "restore_composable_selection.dispatch_sync", dispatchStarted);
        return status;
    }
    uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
    CjguiInternalRendererStatus status = CjguiRestoreComposableSelectionOnMain(session, nodeId, resourceId,
        nodeKind, sceneVersion, expectedValue, selectionStart, selectionEnd,
        revealCaret, outSelectionStart, outSelectionEnd);
    CjguiTraceOwnerPhase(session, "restore_composable_selection.main", mainStarted);
    return status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_restore_composable_selection(uint64_t session, uint64_t nodeId,
    int64_t resourceId, uint32_t nodeKind, uint64_t sceneVersion, const char *expectedValue,
    uint32_t selectionStart, uint32_t selectionEnd, uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    return CjguiRestoreComposableSelection(session, nodeId, resourceId, nodeKind, sceneVersion,
        expectedValue, selectionStart, selectionEnd, YES, outSelectionStart, outSelectionEnd);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_restore_composable_page_selection(uint64_t session, uint64_t nodeId,
    int64_t resourceId, uint32_t nodeKind, uint64_t sceneVersion, const char *expectedValue,
    uint32_t selectionStart, uint32_t selectionEnd, uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    return CjguiRestoreComposableSelection(session, nodeId, resourceId, nodeKind, sceneVersion,
        expectedValue, selectionStart, selectionEnd, NO, outSelectionStart, outSelectionEnd);
}

// REANCHOR: see the header. Two mechanisms are attempted in order: (1) keep the
// live marked run and rewrite only the surrounding storage (the input source
// never sees its conversion interrupted), (2) if the storage edits dropped the
// marked state, re-install the same preedit through the ordinary client entry.
// The readback at the end decides: anything that does not match the assembled
// target leaves the caller to cancel instead of continuing on a broken proxy.
//
// `replacementStart16 == UINT32_MAX` infers the range from the proxy itself: the
// marked run keeps its absolute offset, so the text before it (the old head)
// must survive verbatim at the front of `base`; the preedit is then installed at
// that same offset and everything after it is whatever the new base carries
// there. A change inside the head (or a shortened head) is refused, never
// guessed.
static CjguiInternalRendererStatus
CjguiInstallCompositionReanchor(CJGuiInternalComposableSceneOverlay *overlay,
                                CJGuiInternalComposableInputProxy *proxy, NSString *base,
                                uint32_t replacementStart16, uint32_t replacementLength16,
                                uint32_t *outMechanism, NSRange *outMarked, NSRange *outInner) {
    if (!outMechanism || !outMarked || !outInner || !base) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=bad_arguments\n");
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outMechanism = 0;
    *outMarked = NSMakeRange(0, 0);
    *outInner = NSMakeRange(0, 0);
    if (!proxy || !proxy.hasMarkedText || !proxy.compositionSessionOwned) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=no_live_composition proxy=%d marked=%d owned=%d\n",
            (int)(proxy != nil), proxy ? (int)proxy.hasMarkedText : 0,
            proxy ? (int)proxy.compositionSessionOwned : 0);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *old = proxy.string ?: @"";
    NSRange marked = proxy.markedRange;
    if (marked.location == NSNotFound || NSMaxRange(marked) > old.length) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=marked_range_invalid loc=%ld len=%lu oldLen=%lu\n",
            (long)marked.location, (unsigned long)marked.length, (unsigned long)old.length);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *preedit = [old substringWithRange:marked];
    NSRange inner = proxy.selectedRange;
    if (inner.location < marked.location || NSMaxRange(inner) > NSMaxRange(marked)) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=inner_outside_marked inner=%lu+%lu marked=%lu+%lu\n",
            (unsigned long)inner.location, (unsigned long)inner.length,
            (unsigned long)marked.location, (unsigned long)marked.length);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSUInteger innerAnchor = inner.location - marked.location;
    NSUInteger innerFocus = NSMaxRange(inner) - marked.location;
    // UINT32_MAX-1: infer the range AND leave the client unmarked (no re-install).
    // The experiment this serves: does the input source itself survive the storage
    // update, or is the conversion buffer already gone?
    BOOL allowReinstall = YES;
    if (replacementStart16 == UINT32_MAX - 1) {
        allowReinstall = NO;
        replacementStart16 = UINT32_MAX;
    }
    if (replacementStart16 == UINT32_MAX) {
        NSString *head = [old substringToIndex:marked.location];
        // `hasPrefix:@""` answers NO on this Foundation, and an empty head is the
        // ordinary "composition at offset 0" case, so test the length explicitly.
        if (head.length > 0 && ![base hasPrefix:head]) {
            fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=head_changed marked=%lu+%lu baseLen=%lu oldLen=%lu "
                    "base=[%s] old=[%s]\n",
                (unsigned long)marked.location, (unsigned long)marked.length,
                (unsigned long)base.length, (unsigned long)old.length,
                [[base substringToIndex:MIN(base.length, (NSUInteger)48)] UTF8String],
                [[old substringToIndex:MIN(old.length, (NSUInteger)48)] UTF8String]);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        replacementStart16 = (uint32_t)head.length;
        replacementLength16 = 0;
    }
    if ((NSUInteger)replacementStart16 > base.length ||
        (NSUInteger)replacementLength16 > base.length - (NSUInteger)replacementStart16) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=range_outside_base start=%u len=%u baseLen=%lu\n",
            replacementStart16, replacementLength16, (unsigned long)base.length);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *newPrefix = [base substringToIndex:(NSUInteger)replacementStart16];
    NSString *newSuffix = [base substringFromIndex:(NSUInteger)replacementStart16 + (NSUInteger)replacementLength16];
    NSString *target = [NSString stringWithFormat:@"%@%@%@", newPrefix, preedit, newSuffix];
    NSUInteger expectedMarkedStart = newPrefix.length;
    uint32_t mechanism = 1;
    BOOL targetAlreadyInstalled = [old isEqualToString:target] && marked.location == expectedMarkedStart &&
        marked.length == preedit.length;
    if (!targetAlreadyInstalled) {
        // Mechanism 1: edit only the storage outside the marked run. Tail first, then
        // head; with the marked run untouched the platform composition keeps its
        // segment and attributes. The edits go through shouldChangeTextInRange:/
        // didChangeText so the text view adjusts its own ranges (including the
        // marked run) instead of seeing a raw storage mutation and dropping it.
        overlay.applyingProjection = YES;
        overlay.compositionTerminalInFlight = YES;
        NSTextStorage *storage = proxy.textStorage;
        NSRange tailRange = NSMakeRange(NSMaxRange(marked), old.length - NSMaxRange(marked));
        if ([proxy shouldChangeTextInRange:tailRange replacementString:newSuffix]) {
            [storage replaceCharactersInRange:tailRange withString:newSuffix];
            [proxy didChangeText];
        }
        NSRange headRange = NSMakeRange(0, marked.location);
        if ([proxy shouldChangeTextInRange:headRange replacementString:newPrefix]) {
            [storage replaceCharactersInRange:headRange withString:newPrefix];
            [proxy didChangeText];
        }
        overlay.compositionTerminalInFlight = NO;
        overlay.applyingProjection = NO;
        if (!allowReinstall) {
            mechanism = 3;
        } else if (!proxy.hasMarkedText) {
            // Mechanism 2: the storage edits ended the marked state. Re-install the
            // same preedit through the ordinary client entry, on the same node. The
            // replacement range must describe where the preedit lives NOW: the
            // storage edit already put it in place, so it replaces the run the old
            // preedit occupied instead of inserting a second copy.
            NSString *current = proxy.string ?: @"";
            NSUInteger replaceLength = 0;
            if ([current isEqualToString:target]) {
                replaceLength = preedit.length;
            } else if (![current isEqualToString:base]) {
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            }
            mechanism = 2;
            overlay.applyingProjection = YES;
            overlay.compositionTerminalInFlight = YES;
            [(NSTextView *)proxy setMarkedText:preedit
                                 selectedRange:NSMakeRange(innerAnchor, innerFocus - innerAnchor)
                              replacementRange:NSMakeRange(expectedMarkedStart, replaceLength)];
            overlay.compositionTerminalInFlight = NO;
            overlay.applyingProjection = NO;
        }
    }
    // Read back what the proxy actually holds before reporting success.
    NSString *readBack = proxy.string ?: @"";
    NSRange readMarked = proxy.markedRange;
    if (mechanism == 3) {
        // The client is intentionally left unmarked: only the text has to be right.
        if (![readBack isEqualToString:target]) {
            fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=readback_mismatch_unmarked readLen=%lu targetLen=%lu\n",
                (unsigned long)readBack.length, (unsigned long)target.length);
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        proxy.compositionBaseString = base;
        proxy.compositionBaseSelection = NSMakeRange((NSUInteger)replacementStart16, 0);
        if ([proxy respondsToSelector:@selector(inputContext)]) {
            [(NSTextInputContext *)[proxy inputContext] invalidateCharacterCoordinates];
        }
        // The unmarked route has no marked run to read back; the preedit sits in the
        // storage as ordinary text. Print it so the discriminant record shows which
        // mechanism actually ran.
        fprintf(stderr, "CJGUI_REANCHOR_INSTALL mechanism=%u marked=0+0 inner=0+0 baseLen=%lu "
                "unmarked_preedit=%lu\n",
            mechanism, (unsigned long)base.length, (unsigned long)preedit.length);
        *outMechanism = mechanism;
        *outMarked = NSMakeRange(expectedMarkedStart, preedit.length);
        *outInner = NSMakeRange(expectedMarkedStart + innerAnchor, innerFocus - innerAnchor);
        overlay.activeTextAttributedGeneration += 1;
#ifdef CJGUI_INTERNAL_TESTING
        overlay.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
        [overlay refreshGpuTextForActiveInput];
        [overlay setNeedsDisplay:YES];
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (![readBack isEqualToString:target] || !proxy.hasMarkedText ||
        readMarked.location == NSNotFound || readMarked.location != expectedMarkedStart ||
        readMarked.length != preedit.length) {
        fprintf(stderr, "CJGUI_REANCHOR_REFUSED reason=readback_mismatch mechanism=%u marked=%ld+%lu "
                "expected=%lu+%lu readLen=%lu targetLen=%lu\n",
            mechanism, (long)readMarked.location, (unsigned long)readMarked.length,
            (unsigned long)expectedMarkedStart, (unsigned long)preedit.length,
            (unsigned long)readBack.length, (unsigned long)target.length);
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    // The cancel base must roll back to the NEW projection, not the pre-write one.
    proxy.compositionBaseString = base;
    proxy.compositionBaseSelection = NSMakeRange((NSUInteger)replacementStart16, 0);
    NSRange applied = NSMakeRange(readMarked.location + innerAnchor, innerFocus - innerAnchor);
    overlay.applyingProjection = YES;
    proxy.selectedRange = applied;
    overlay.applyingProjection = NO;
    NSRange readSel = proxy.selectedRange;
    if (readSel.location < readMarked.location || NSMaxRange(readSel) > NSMaxRange(readMarked)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if ([proxy respondsToSelector:@selector(inputContext)]) {
        [(NSTextInputContext *)[proxy inputContext] invalidateCharacterCoordinates];
    }
    *outMechanism = mechanism;
    *outMarked = readMarked;
    *outInner = readSel;
    fprintf(stderr, "CJGUI_REANCHOR_INSTALL mechanism=%u marked=%lu+%lu inner=%lu+%lu baseLen=%lu\n",
        mechanism, (unsigned long)readMarked.location, (unsigned long)readMarked.length,
        (unsigned long)readSel.location, (unsigned long)(NSMaxRange(readSel) - readSel.location),
        (unsigned long)base.length);
    overlay.activeTextAttributedGeneration += 1;
#ifdef CJGUI_INTERNAL_TESTING
    overlay.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
    [overlay refreshGpuTextForActiveInput];
    [overlay setNeedsDisplay:YES];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_reanchor_composition(uint64_t session, uint64_t nodeId,
                                             int64_t resourceId, uint32_t nodeKind,
                                             uint64_t sceneVersion, const char *newBaseText,
                                             uint32_t replacementStart16, uint32_t replacementLength16,
                                             uint32_t *outMechanism,
                                             uint32_t *outMarkedStart16, uint32_t *outMarkedLength16,
                                             uint32_t *outInnerStart16, uint32_t *outInnerEnd16) {
    if (!outMechanism || !outMarkedStart16 || !outMarkedLength16 || !outInnerStart16 ||
        !outInnerEnd16 || !newBaseText) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outMechanism = 0;
    *outMarkedStart16 = 0; *outMarkedLength16 = 0; *outInnerStart16 = 0; *outInnerEnd16 = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_reanchor_composition(session, nodeId, resourceId, nodeKind,
                sceneVersion, newBaseText, replacementStart16, replacementLength16, outMechanism,
                outMarkedStart16, outMarkedLength16, outInnerStart16, outInnerEnd16);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (ctx.composableSceneVersion != sceneVersion) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    CJGuiInternalComposableInputProxy *proxy = (CJGuiInternalComposableInputProxy *)overlay.inputProxy;
    if (!proxy || !proxy.hasMarkedText || !proxy.compositionSessionOwned ||
        !CjguiInputProxyIsFirstResponder(overlay)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (proxy.compositionSessionNodeId != nodeId || proxy.compositionSessionResourceId != resourceId ||
        proxy.compositionSessionNodeKind != nodeKind) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    NSString *base = [NSString stringWithUTF8String:newBaseText];
    if (!base) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint32_t mechanism = 0;
    NSRange readMarked = NSMakeRange(0, 0);
    NSRange readSel = NSMakeRange(0, 0);
    CjguiInternalRendererStatus installed = CjguiInstallCompositionReanchor(overlay, proxy, base,
        replacementStart16, replacementLength16, &mechanism, &readMarked, &readSel);
    if (installed != CJGUI_INTERNAL_RENDERER_OK) {
        return installed;
    }
    *outMechanism = mechanism;
    *outMarkedStart16 = (uint32_t)readMarked.location;
    *outMarkedLength16 = (uint32_t)readMarked.length;
    *outInnerStart16 = (uint32_t)readSel.location;
    *outInnerEnd16 = (uint32_t)NSMaxRange(readSel);
    return CJGUI_INTERNAL_RENDERER_OK;
}

// REANCHOR: arm one request for the NEXT accepted scene of this exact node. The
// window calls this before publishing a candidate whose owner value advanced
// during an arbitrated composition; the accept path then preserves the live
// marked run instead of cancelling it. `baseText == NULL` clears the request.
// Arming changes no proxy state and no owner state.
CjguiInternalRendererStatus
cjgui_internal_renderer_arm_composition_reanchor(uint64_t session, uint64_t nodeId,
                                                 int64_t resourceId, uint32_t nodeKind,
                                                 const char *baseText,
                                                 uint32_t replacementStart16,
                                                 uint32_t replacementLength16) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_arm_composition_reanchor(session, nodeId, resourceId,
                nodeKind, baseText, replacementStart16, replacementLength16);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (!baseText) {
        overlay.armedReanchorBase = nil;
        overlay.armedReanchorActive = NO;
        overlay.armedReanchorNodeId = 0;
        overlay.armedReanchorResourceId = -1;
        overlay.armedReanchorNodeKind = 0;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    NSString *base = [NSString stringWithUTF8String:baseText];
    if (!base) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    overlay.armedReanchorNodeId = nodeId;
    overlay.armedReanchorResourceId = resourceId;
    overlay.armedReanchorNodeKind = nodeKind;
    overlay.armedReanchorStart16 = replacementStart16;
    overlay.armedReanchorLength16 = replacementLength16;
    overlay.armedReanchorBase = base;
    overlay.armedReanchorActive = YES;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_read_composable_selection(uint64_t session, uint64_t nodeId,
                                                  int64_t resourceId, uint32_t nodeKind,
                                                  uint64_t sceneVersion, const char *expectedValue,
                                                  uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd || !expectedValue) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0; *outSelectionEnd = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeId, CJGUI_OWNER_PHASE_NATIVE_READ_SELECTION, ^{
            status = cjgui_internal_renderer_read_composable_selection(session, nodeId, resourceId, nodeKind,
                sceneVersion, expectedValue, outSelectionStart, outSelectionEnd);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (ctx.composableSceneVersion != sceneVersion) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSString *expected = [NSString stringWithUTF8String:expectedValue];
    if (!expected || !CjguiInputProxyIsFirstResponder(overlay) || overlay.inputProxy.hasMarkedText) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId != nodeId || node.node.resourceId != resourceId ||
            node.node.nodeKind != nodeKind || node.node.isInteractive == 0 ||
            overlay.activeNodeId != nodeId || overlay.activeNodeIndex != node.index ||
            overlay.activeNodeResourceId != resourceId || overlay.activeNodeKind != nodeKind ||
            overlay.activeProjectionVersion != node.node.projectionVersion) continue;
        if (![node.value isEqualToString:expected] || ![overlay.inputProxy.string isEqualToString:expected]) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        NSRange selected = overlay.inputProxy.selectedRange;
        if (selected.location > UINT32_MAX || NSMaxRange(selected) > UINT32_MAX) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        *outSelectionStart = (uint32_t)selected.location;
        *outSelectionEnd = (uint32_t)NSMaxRange(selected);
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}


// Roll back the hidden text proxy after the application REFUSED a range edit.
//
// A refused edit leaves the platform proxy holding local text the owner never
// accepted. The ordinary projection path cannot repair it: the Cangjie scene is
// unchanged (so the semantic fast path and per-node reuse skip staging), and the
// native value check treats "candidate == previous value" plus "proxy != previous
// value" as a local edit that must be preserved. This entry repairs exactly that
// transient state:
//   - the target must still be the ACTIVE node with the same identity and
//     projection version,
//   - the accepted value must still be the value the committed node carries,
//   - no composition may be in flight.
// It installs the accepted text under projection suppression (so no synthetic
// human edit event is produced), installs a grapheme-safe collapsed caret, and
// invalidates the derived text resources, accessibility value and paint. It
// never invents document truth: it only restores what the owner already
// accepted. Returns the installed UTF-16 selection through the out parameters.
CjguiInternalRendererStatus
cjgui_internal_renderer_recover_active_text_proxy(uint64_t session, uint64_t nodeId,
                                                  int64_t resourceId, uint32_t nodeKind,
                                                  const char *acceptedValue,
                                                  uint32_t *outSelectionStart, uint32_t *outSelectionEnd) {
    if (!outSelectionStart || !outSelectionEnd || !acceptedValue) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outSelectionStart = 0; *outSelectionEnd = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeId, CJGUI_OWNER_PHASE_NATIVE_RECOVER_TEXT_PROXY, ^{
            status = cjgui_internal_renderer_recover_active_text_proxy(session, nodeId, resourceId, nodeKind,
                acceptedValue, outSelectionStart, outSelectionEnd);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay || !ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT &&
        nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT &&
        nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    NSString *accepted = [NSString stringWithUTF8String:acceptedValue];
    if (!accepted) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    // Never clobber an in-flight composition, and never repair an unfocused
    // node: the intent only ever describes the active speculative edit.
    if (overlay.inputProxy.hasMarkedText || !CjguiInputProxyIsFirstResponder(overlay)) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId != nodeId || node.node.resourceId != resourceId ||
            node.node.nodeKind != nodeKind || node.node.isInteractive == 0 || node.node.isReadOnly != 0 ||
            overlay.activeNodeId != nodeId || overlay.activeNodeIndex != node.index ||
            overlay.activeNodeResourceId != resourceId || overlay.activeNodeKind != nodeKind ||
            overlay.activeProjectionVersion != node.node.projectionVersion) continue;
        // The committed node is the accepted truth; anything else means the
        // scene moved on and the caller must use the normal projection path.
        if (![node.value isEqualToString:accepted]) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        NSRange applied = CjguiComposedSelection(accepted, accepted.length, accepted.length);
        overlay.applyingProjection = YES;
        overlay.inputProxy.string = accepted;
        overlay.inputProxy.selectedRange = applied;
        overlay.applyingProjection = NO;
        overlay.activeTextFallbackHasPendingEdit = NO;
        overlay.activeTextRangeEditPending = NO;
        // The accepted value is installed below, so nothing is awaiting the owner any more.
        overlay.activeLocalEditAwaitingOwner = NO;
        overlay.activeLocalEditProjectionVersion = 0;
        overlay.activeTextLayoutNeedsVisibleGlyphs = YES;
        overlay.activeTextHasExactContentHeight = NO;
        if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
            [overlay markActiveTextFallbackRunsDirtyForWholeValue];
        }
        applied = overlay.inputProxy.selectedRange;
        if (applied.location > UINT32_MAX || NSMaxRange(applied) > UINT32_MAX) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        *outSelectionStart = (uint32_t)applied.location;
        *outSelectionEnd = (uint32_t)NSMaxRange(applied);
        [overlay postAccessibilityValueChangedForNode:node];
        [overlay postAccessibilitySelectionChangedForNode:node];
        [overlay refreshGpuTextForActiveInput];
        [overlay setNeedsDisplay:YES];
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composable_pointer_capture(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_cancel_composable_pointer_capture(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    [ctx.composableSceneOverlay cancelPointerCapture];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composable_pointer_capture_epoch(uint64_t session,
                                                                 uint64_t gestureEpoch) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_cancel_composable_pointer_capture_epoch(session, gestureEpoch);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    if (gestureEpoch != 0 && overlay.pointerCaptureActive &&
        overlay.pointerCaptureGestureEpoch == gestureEpoch) [overlay cancelPointerCapture];
    // The owner may refuse this gesture before or after the platform mouse-up.
    // No later END can prove its selection. Retire only its unfinished custody;
    // leave a completed gesture and any successor alone.
    CjguiPointerTerminalCustody *terminal = ctx.pointerTerminalCustody;
    if (gestureEpoch != 0 && terminal && !terminal.completed && terminal.window == ctx.window &&
        terminal.generation == ctx.sessionGeneration &&
        terminal.originalBegin.pointerStreamBindingEpoch == gestureEpoch) {
        terminal.refusalReason = @"owner_pointer_capture_cancelled";
        for (CJGuiInternalQueuedInteraction *queued in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *input = queued.originalCommandKey;
            if (input.pointerTerminal == terminal && input.phase == 0 && !input.refusalReason &&
                !(input.dependency==CjguiOriginalKeyPointerPresentation && input.presentationEpisode &&
                  input.presentationEpisode.pointer==terminal &&
                  input.presentationPredecessor==input.presentationEpisode.presentationTerminal))
                input.refusalReason = terminal.refusalReason;
        }
        CjguiRetirePointerTerminalCharge(ctx, terminal);
        ctx.pointerTerminalCustody = nil;
        CjguiOwnerPumpTicketNoteWork(ctx);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_cancel_composable_pointer_capture_gesture_key(
    uint64_t session, uint64_t appInstance, uint64_t componentInstance,
    uint64_t surfaceGeneration, int64_t pointerId, uint64_t gestureEpoch) {
    (void)session; (void)appInstance; (void)componentInstance;
    (void)surfaceGeneration; (void)pointerId; (void)gestureEpoch;
    return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
}

#include "cjgui_macos_scene_commit.inc"
CjguiInternalRendererStatus
cjgui_internal_renderer_present_composable_scene(uint64_t session,
                                                  CjguiInternalRendererFrameObservation *outObservation) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block uint64_t traceGeneration = UINT64_MAX;
        uint64_t turn = CjguiOwnerTraceCurrentTurn();
        uint64_t dispatch = cjgui_internal_renderer_owner_trace_dispatch_begin(session, turn,
            0, UINT64_MAX, CJGUI_OWNER_PHASE_REFRESH_PROJECTION, 0);
        uint64_t dispatchStarted = cjgui_internal_renderer_owner_trace_ns();
        dispatch_sync(dispatch_get_main_queue(), ^{
            CJGuiInternalSession *traceSession = CjguiLookupSession(session);
            traceGeneration = traceSession ? traceSession.sessionGeneration : UINT64_MAX;
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_ENTER,
                session, turn, dispatch, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_PROJECTION, 0);
            uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
            status = CjguiPresentComposableSceneOnMain(session, outObservation);
            CjguiTraceOwnerPhase(session, "present_composable_scene.main", mainStarted);
            cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_MAIN_EXIT,
                session, turn, dispatch, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_PROJECTION, 0);
        });
        CjguiTraceOwnerPhase(session, "present_composable_scene.dispatch_sync", dispatchStarted);
        cjgui_internal_renderer_owner_trace_dispatch_event(CJGUI_OWNER_TRACE_OWNER_RETURN,
            session, turn, dispatch, dispatch, traceGeneration, CJGUI_OWNER_PHASE_REFRESH_PROJECTION, 0);
        return status;
    }
    uint64_t mainStarted = cjgui_internal_renderer_owner_trace_ns();
    CjguiInternalRendererStatus status = CjguiPresentComposableSceneOnMain(session, outObservation);
    CjguiTraceOwnerPhase(session, "present_composable_scene.main", mainStarted);
    return status;
}

static CjguiInternalRendererStatus CjguiPrepareComposableImageResourceAbiOnMain(
    uint64_t sessionToken, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!outState) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outState = CjguiComposableImageResourceUnrequested;
    CJGuiInternalSession *session = CjguiLookupSession(sessionToken);
    if (!session || session.destroyed || !session.view) {
        return session ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSString *path = resourcePath ? [NSString stringWithUTF8String:resourcePath] : @"";
    NSString *identifier = resourceId ? [NSString stringWithUTF8String:resourceId] : @"";
    if (!path || !identifier) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outState = CjguiPrepareComposableImageResourceOnMain(session, sessionToken, path, identifier,
                                                           resourceVersion, nil, YES, YES, NULL);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_prepare_composable_image_resource(
    uint64_t session, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiPrepareComposableImageResourceAbiOnMain(session, resourcePath, resourceId,
                                                                    resourceVersion, outState);
        });
        return status;
    }
    return CjguiPrepareComposableImageResourceAbiOnMain(session, resourcePath, resourceId, resourceVersion, outState);
}

static CjguiInternalRendererStatus CjguiComposableImageResourceStateOnMain(
    uint64_t sessionToken, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!outState) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outState = CjguiComposableImageResourceUnrequested;
    CJGuiInternalSession *session = CjguiLookupSession(sessionToken);
    if (!session || session.destroyed || !session.view) {
        return session ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSString *path = resourcePath ? [NSString stringWithUTF8String:resourcePath] : @"";
    NSString *identifier = resourceId ? [NSString stringWithUTF8String:resourceId] : @"";
    NSString *cacheKey = CjguiComposableImageCacheKey(path, identifier, resourceVersion, NULL);
    if (!path || !identifier || !cacheKey) {
        *outState = CjguiComposableImageResourceFailed;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    CJGuiInternalComposableImageResourceDomain *domain = CjguiComposableImageDomainForSession(session);
    if (!domain) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    *outState = CjguiImageDomainState(domain, cacheKey);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_composable_image_resource_state(
    uint64_t session, const char *resourcePath, const char *resourceId,
    uint64_t resourceVersion, uint32_t *outState) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiComposableImageResourceStateOnMain(session, resourcePath, resourceId,
                                                               resourceVersion, outState);
        });
        return status;
    }
    return CjguiComposableImageResourceStateOnMain(session, resourcePath, resourceId, resourceVersion, outState);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_composable_viewport(uint64_t session, CjguiInternalRendererViewport *outViewport) {
    if (!outViewport) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outViewport = (CjguiInternalRendererViewport){0};
    if (!CjguiIsMainThread()) return CjguiReadViewportSnapshot(session, outViewport);
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    [ctx.view updateDrawableSize];
    CjguiFillViewportSnapshot(ctx, outViewport);
    CjguiPublishViewportSnapshot(ctx);
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void CjguiFillDiagnosticDisplayProgress(CJGuiInternalSession *ctx,
    CjguiInternalRendererComposableDisplayProgress *outProgress) {
    outProgress->submittedFrameIndex = ctx.view.frameIndex;
    outProgress->observedMetalCompletionFrameIndex = ctx.observedMetalCompletionFrameIndex;
    outProgress->observedMetalFailureFrameIndex = ctx.observedMetalFailureFrameIndex;
    outProgress->observedMetalGpuDurationMicros = ctx.observedMetalGpuDurationMicros;
    outProgress->overlayDrawnProjectionVersion = ctx.composableSceneOverlay.lastDrawnProjectionVersion;
    outProgress->effectSubmittedSceneVersion = ctx.effectSubmittedSceneVersion;
    outProgress->effectSubmittedFrameIndex = ctx.effectSubmittedFrameIndex;
    outProgress->effectRequestedRadiusPoints = ctx.effectRequestedRadiusPoints;
    outProgress->effectMode = ctx.effectMode;
    outProgress->effectFallbackReason = ctx.effectFallbackReason;
    outProgress->effectCompletion = ctx.effectCompletion;
    outProgress->currentPointWidth = ctx.view.bounds.size.width;
    outProgress->currentPointHeight = ctx.view.bounds.size.height;
    outProgress->currentBackingScale = [ctx.view currentBackingScale];
    outProgress->currentDrawableWidthPixels = (uint32_t)MAX(0.0, ctx.view.metalLayer.drawableSize.width);
    outProgress->currentDrawableHeightPixels = (uint32_t)MAX(0.0, ctx.view.metalLayer.drawableSize.height);
    outProgress->currentGeometryRevision = ctx.resizeVersion;
    if (ctx.view.frameIndex > 0) {
        outProgress->submittedPointWidth = ctx.view.lastSubmittedPointSize.width;
        outProgress->submittedPointHeight = ctx.view.lastSubmittedPointSize.height;
        outProgress->submittedBackingScale = ctx.view.lastSubmittedContentsScale;
        outProgress->submittedDrawableWidthPixels = (uint32_t)ctx.view.lastSubmittedDrawableSize.width;
        outProgress->submittedDrawableHeightPixels = (uint32_t)ctx.view.lastSubmittedDrawableSize.height;
        outProgress->submittedGeometryRevision = ctx.lastSubmittedResizeVersion;
        outProgress->submittedSceneVersion = ctx.lastSubmittedSceneVersion;
    }
}


CjguiInternalRendererStatus
cjgui_internal_renderer_composable_display_progress(
    uint64_t session, CjguiInternalRendererComposableDisplayProgress *outProgress) {
    if (!outProgress) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outProgress, 0, sizeof(*outProgress));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_DISPLAY_PROGRESS, ^{
            status = cjgui_internal_renderer_composable_display_progress(session, outProgress);
        });
        cjgui_internal_renderer_owner_trace_boundary(session, 0,
            CJGUI_OWNER_PHASE_DISPLAY_NATIVE_RETURN, 0, CJGUI_OWNER_PHASE_NATIVE_DISPLAY_PROGRESS,
            0, UINT64_MAX);
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view || !ctx.composableSceneOverlay) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CjguiFillDiagnosticDisplayProgress(ctx, outProgress);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_text_layout(uint64_t session, uint64_t sceneVersion,
    uint32_t nodeIndex, uint64_t nodeId, CjguiInternalRendererDiagnosticTextLayout *outLayout) {
    if (!outLayout) return CJGUI_INTERNAL_RENDERER_INVALID_ARGUMENT;
    *outLayout = (CjguiInternalRendererDiagnosticTextLayout){0};
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeId, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_NODE_GEOMETRY, ^{
            status = cjgui_internal_renderer_diagnostic_text_layout(session, sceneVersion, nodeIndex, nodeId, outLayout);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (sceneVersion != ctx.composableSceneVersion || sceneVersion != ctx.lastSubmittedSceneVersion ||
        !ctx.view.frameIndex) return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = ctx.view.composableNodes;
    if (nodeIndex >= nodes.count || nodes[nodeIndex].node.nodeId != nodeId)
        return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    CJGuiInternalComposableSceneNode *node = nodes[nodeIndex];
    if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        node.node.isInteractive || node.node.textOverflow != 1)
        return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    CjguiReadonlyTextPaintFacts facts = node.readonlyTextPaintFacts;
    if ((!node.textTexture && !node.textTileTextures.count) || !facts.lineCount)
        return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
    *outLayout = (CjguiInternalRendererDiagnosticTextLayout){
        .sceneVersion = sceneVersion, .frameIndex = ctx.view.frameIndex,
        .contentX = NSMinX(facts.contentRect), .contentY = NSMinY(facts.contentRect),
        .contentWidth = NSWidth(facts.contentRect), .contentHeight = NSHeight(facts.contentRect),
        .lineCount = (uint32_t)facts.lineCount, .ellipsized = facts.ellipsized
    };
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_node_geometry(
    uint64_t session, uint32_t nodeIndex, CjguiInternalRendererDiagnosticNodeGeometry *outGeometry) {
    if (!outGeometry) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outGeometry, 0, sizeof(*outGeometry));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, nodeIndex, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_NODE_GEOMETRY, ^{
            status = cjgui_internal_renderer_diagnostic_node_geometry(session, nodeIndex, outGeometry);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view || !ctx.composableSceneOverlay)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSArray<CJGuiInternalComposableSceneNode *> *nodes = ctx.composableSceneOverlay.nodes;
    if (nodeIndex >= nodes.count) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalComposableSceneNode *node = nodes[nodeIndex];
    outGeometry->sceneVersion = ctx.composableSceneVersion;
    outGeometry->frameIndex = ctx.view.frameIndex;
    NSRect output = node.node.effectGroupPresent
        ? CjguiEffectGroupOutputBounds(ctx, nodes, nodeIndex,
            MIN(nodes.count, (NSUInteger)nodeIndex + node.node.effectGroupSubtreeCount))
        : CjguiEffectNodeOutputBounds(ctx, node);
    if (!NSIsEmptyRect(output)) {
        outGeometry->flags |= 1u;
        outGeometry->outputX = NSMinX(output); outGeometry->outputY = NSMinY(output);
        outGeometry->outputWidth = NSWidth(output); outGeometry->outputHeight = NSHeight(output);
    }
    CJGuiInternalComposableEffectTarget *target = node.backdropTarget;
    CGSize drawable = ctx.view.lastSubmittedDrawableSize;
    NSSize points = ctx.view.lastSubmittedPointSize;
    if (target && target.samplePixelWidth && target.samplePixelHeight &&
        drawable.width > 0 && drawable.height > 0 &&
        ctx.effectSubmittedSceneVersion == ctx.composableSceneVersion &&
        ctx.effectSubmittedFrameIndex == ctx.view.frameIndex &&
        ctx.effectMode == CJGUI_INTERNAL_BACKDROP_BLURRED) {
        double sx = points.width / drawable.width, sy = points.height / drawable.height;
        outGeometry->flags |= 2u;
        if (target.lastRedrawnFrameIndex == ctx.view.frameIndex) outGeometry->flags |= 4u;
        outGeometry->sampleX = target.samplePixelX * sx;
        outGeometry->sampleY = target.samplePixelY * sy;
        outGeometry->sampleWidth = target.samplePixelWidth * sx;
        outGeometry->sampleHeight = target.samplePixelHeight * sy;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_effect_observation(uint64_t session, uint32_t enabled) {
    if (enabled > 1) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_effect_observation(session, enabled);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (enabled && !CjguiEffectEnableObservation()) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (enabled && !ctx.effectObservationEnabled)
        ctx.effectObservationBarrierFrame = ctx.view.frameIndex;
    ctx.effectObservationEnabled = enabled != 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_effect_observation(
    uint64_t session, uint64_t scene, uint64_t frame, uint64_t *values, uint32_t capacity) {
    if (!values || capacity < 3) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_effect_observation(session, scene, frame, values, capacity);
        });
        return status;
    }
    memset(values, 0, 3 * sizeof(*values));
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (ctx.composableSceneVersion != scene || ctx.view.frameIndex != frame)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    if (!ctx.effectObservationEnabled) return CJGUI_INTERNAL_RENDERER_OK;
    if ([ctx.submittedTextLedger hasUnfinishedFrameThrough:ctx.effectObservationBarrierFrame])
        return CJGUI_INTERNAL_RENDERER_OK;
    values[0] = 1;
    values[1] = [ctx.view.effectResources observedInFlightBytes];
    values[2] = ctx.view.effectResources.observationCommittedPasses;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_application_image_lifecycle_snapshot(uint64_t *values, uint32_t capacity) {
    if (!values || capacity < 14) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(0, 0, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_RESOURCES, ^{
            status = cjgui_internal_renderer_application_image_lifecycle_snapshot(values, capacity);
        });
        return status;
    }
    memset(values, 0, (capacity >= 16 ? 16 : 14) * sizeof(*values));
    values[0] = 1;
    @autoreleasepool {
        CJGuiInternalComposableImageResourceDomain *domains[4] = {nil};
        NSUInteger domainCount = 0;
        for (NSUInteger i = 0; i < sizeof(gCjguiSessions) / sizeof(gCjguiSessions[0]); ++i) {
            CJGuiInternalSession *ctx = gCjguiSessions[i];
            if (!ctx || ctx.destroyed) continue;
            values[1]++;
            for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes)
                if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE && node.imageTexture)
                    values[7]++;
            CJGuiInternalComposableImageResourceDomain *domain = ctx.composableImageDomain;
            if (!domain || domain.destroyed) continue;
            BOOL seen = NO;
            for (NSUInteger j = 0; j < domainCount; ++j) if (domains[j] == domain) seen = YES;
            if (!seen) domains[domainCount++] = domain;
        }
        for (NSUInteger i = 0; i < domainCount; ++i) {
            CJGuiInternalComposableImageResourceDomain *domain = domains[i];
            CjguiImageDomainObservation observed = CjguiImageDomainObserve(domain);
            values[2] += observed.cacheEntries;
            values[3] += observed.cacheBytes;
            values[4] += observed.cacheByteCapacity;
            values[5] += observed.inFlight;
            values[6] += observed.pending;
            values[8] += observed.liveSubscribers;
            values[9] += observed.resourceRecords;
            values[10] += observed.decodeStarts;
            values[11] += observed.subscriberRecords;
            values[12] += observed.liveAllocations;
            values[13] += observed.liveBytes;
        }
        if (capacity >= 16) CjguiEffectReadApplicationObservation(&values[14], &values[15]);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_resources(
    uint64_t session, CjguiInternalRendererDiagnosticResources *outResources) {
    if (!outResources) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outResources, 0, sizeof(*outResources));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_RESOURCES, ^{
            status = cjgui_internal_renderer_diagnostic_resources(session, outResources);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    outResources->sceneVersion = ctx.composableSceneVersion;
    outResources->frameIndex = ctx.view.frameIndex;
    outResources->liveEffectBytes = [ctx.view.effectResources liveBytes];
    outResources->cachedEffectBytes = [ctx.view.effectResources cachedBytes];
    outResources->overlayDrawCount = ctx.diagnosticOverlay ? ctx.diagnosticOverlay.drawCount : 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_diagnostic_timing(uint64_t session, uint32_t enabled) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, enabled, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_TIMING, ^{
            status = cjgui_internal_renderer_set_diagnostic_timing(session, enabled);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    BOOL next = enabled != 0;
    if (ctx.diagnosticTimingEnabled != next) {
        ctx.diagnosticTimingEnabled = next;
        ctx.positionPrepareNanoseconds = 0;
        ctx.positionQueryNanoseconds = 0;
        ctx.positionLineBuildNanoseconds = 0;
        ctx.diagnosticEncodeNanoseconds = 0;
        ctx.diagnosticSubmitNanoseconds = 0;
        ctx.diagnosticRasterNanoseconds = 0;
        ctx.diagnosticUploadNanoseconds = 0;
        ctx.diagnosticReadCount = 0;
        ctx.diagnosticReadNanoseconds = 0;
    }
    CjguiPublishDiagnosticScalarSnapshot(ctx);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_timing(
    uint64_t session, CjguiInternalRendererDiagnosticTiming *outTiming) {
    if (!outTiming) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outTiming, 0, sizeof(*outTiming));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_TIMING, ^{
            status = cjgui_internal_renderer_diagnostic_timing(session, outTiming);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    outTiming->sceneVersion = ctx.composableSceneVersion;
    outTiming->frameIndex = ctx.view.frameIndex;
    outTiming->enabled = ctx.diagnosticTimingEnabled ? 1u : 0u;
    if (!ctx.diagnosticTimingEnabled) return CJGUI_INTERNAL_RENDERER_OK;
    uint64_t started = CjguiDiagnosticMonotonicNanoseconds();
    outTiming->clockAvailable = 1u;
    outTiming->positionPrepareCount = ctx.positionPrepareCount;
    outTiming->positionQueryCount = ctx.positionQueryCount;
    outTiming->positionLineBuildCount = ctx.positionLineBuildCount;
    outTiming->positionCacheHitCount = ctx.positionCacheHitCount;
    outTiming->positionPrepareNanoseconds = ctx.positionPrepareNanoseconds;
    outTiming->positionQueryNanoseconds = ctx.positionQueryNanoseconds;
    outTiming->positionLineBuildNanoseconds = ctx.positionLineBuildNanoseconds;
    outTiming->encodeNanoseconds = ctx.diagnosticEncodeNanoseconds;
    outTiming->submitNanoseconds = ctx.diagnosticSubmitNanoseconds;
    outTiming->rasterNanoseconds = ctx.diagnosticRasterNanoseconds;
    outTiming->uploadNanoseconds = ctx.diagnosticUploadNanoseconds;
    ctx.diagnosticReadCount = CjguiSaturatingAddU64(ctx.diagnosticReadCount, 1);
    uint64_t elapsed = CjguiDiagnosticMonotonicNanoseconds() - started;
    ctx.diagnosticReadNanoseconds = CjguiSaturatingAddU64(ctx.diagnosticReadNanoseconds, elapsed);
    outTiming->readCount = ctx.diagnosticReadCount;
    outTiming->readNanoseconds = ctx.diagnosticReadNanoseconds;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_diagnostic_workload(
    uint64_t session, CjguiInternalRendererDiagnosticWorkload *outWorkload) {
    if (!outWorkload) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outWorkload, 0, sizeof(*outWorkload));
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_DIAGNOSTIC_WORKLOAD, ^{
            status = cjgui_internal_renderer_diagnostic_workload(session, outWorkload);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    outWorkload->sceneVersion = ctx.composableSceneVersion;
    outWorkload->frameIndex = ctx.view.frameIndex;
    outWorkload->nodeWriteCount = ctx.composableSceneNodeUpdateCount;
    outWorkload->nodeCloneCount = ctx.composableSceneCloneCount;
    outWorkload->nodeAllocationCount = ctx.composableSceneNodeAllocationCount;
    outWorkload->textLayoutPreparationCount = ctx.composableTextLayoutPreparationCount;
    outWorkload->imageDecodeStartCount = ctx.composableImageDecodeStartCount;
    outWorkload->textRasterCount = ctx.view.textRasterCount;
    outWorkload->textRasterBytes = ctx.view.textRasterBytes;
    outWorkload->textRasterMicros = ctx.view.textRasterMicros;
    outWorkload->textUploadCount = ctx.view.textUploadCount;
    outWorkload->textUploadBytes = ctx.view.textUploadBytes;
    outWorkload->textUploadMicros = ctx.view.textUploadMicros;
    outWorkload->textCandidatePeakBytes = ctx.composableTextCandidatePeakBytes;
    // Current-holding bytes that a later refresh can reuse: the accepted
    // scene's text textures and resident vector vertex buffers plus the shared
    // image texture cache. This is a read-only sum over the accepted node
    // array, not a new retained copy.
    uint64_t reusableBytes = 0;
    uint64_t textLiveBytes = 0;
    for (CJGuiInternalComposableSceneNode *node in ctx.view.composableNodes) {
        uint64_t bytes = node.textTextureByteCount;
        textLiveBytes = bytes > UINT64_MAX - textLiveBytes ? UINT64_MAX : textLiveBytes + bytes;
        uint64_t vectorBytes = node.vectorAsset.vertexByteCount;
        bytes = vectorBytes > UINT64_MAX - bytes ? UINT64_MAX : bytes + vectorBytes;
        reusableBytes = bytes > UINT64_MAX - reusableBytes ? UINT64_MAX : reusableBytes + bytes;
    }
    outWorkload->textTextureLiveBytes = textLiveBytes;
    CJGuiInternalComposableImageResourceDomain *domain = ctx.composableImageDomain;
    if (domain && !domain.destroyed) {
        uint64_t bytes = CjguiImageDomainCacheBytes(domain);
        reusableBytes = bytes > UINT64_MAX - reusableBytes ? UINT64_MAX : reusableBytes + bytes;
    }
    outWorkload->reusableResourceBytes = reusableBytes;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_diagnostic_overlay(
    uint64_t session, uint32_t flags, uint64_t selectedNodeId, uint8_t hasSelection) {
    if (flags & ~15u) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_diagnostic_overlay(session, flags, selectedNodeId, hasSelection);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view || !ctx.composableSceneOverlay)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalDiagnosticOverlay *overlay = ctx.diagnosticOverlay;
    if (!flags) {
        if (overlay) { overlay.flags = 0; overlay.hasSelection = NO; overlay.hidden = YES; }
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    if (!overlay) {
        overlay = [[CJGuiInternalDiagnosticOverlay alloc] initWithFrame:ctx.view.bounds session:ctx];
        if (!overlay) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        [ctx.view addSubview:overlay positioned:NSWindowAbove relativeTo:ctx.composableSceneOverlay];
        ctx.diagnosticOverlay = overlay;
    }
    if (overlay.flags == flags && overlay.hasSelection == (hasSelection != 0) &&
        overlay.selectedNodeId == selectedNodeId && !overlay.hidden) return CJGUI_INTERNAL_RENDERER_OK;
    overlay.flags = flags; overlay.hasSelection = hasSelection != 0;
    overlay.selectedNodeId = selectedNodeId; overlay.hidden = NO;
    [overlay setNeedsDisplay:YES];
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiMeasureComposableTextOnMain(
    uint64_t session, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t maximumWidth, CjguiInternalRendererTextMeasurement *outMeasurement,
    double letterSpacing, double lineHeightPoints) {
    if (!outMeasurement) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(outMeasurement, 0, sizeof(*outMeasurement));
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (ctx.forcedComposableMeasurementFailures > 0) {
        ctx.forcedComposableMeasurementFailures -= 1;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (!CjguiComposableTextWithinLayoutBudget(text))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    if (ctx.composableTextMeasurementCount < UINT32_MAX) ctx.composableTextMeasurementCount += 1;
    NSFont *font = CjguiComposableFontForStyle(fontSize, fontWeight, fontFamily);
    if (!font) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSString *value = text ? [NSString stringWithUTF8String:text] : @"";
    if (!value) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    // Composable prose wraps by word: character wrapping split an English word
    // across two lines ("tre" / "e"). CJK still breaks per character because the
    // line breaker treats each ideograph as a break opportunity.
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    NSMutableDictionary *attributes = [@{ NSFontAttributeName: font, NSParagraphStyleAttributeName: paragraph } mutableCopy];
    CjguiApplyComposableTypography(attributes, letterSpacing, lineHeightPoints);
    if (CjguiComposableLetterSpacing(letterSpacing) != 0.0 || CjguiComposableLineHeight(lineHeightPoints) > 0.0) {
        paragraph.lineBreakStrategy = NSLineBreakStrategyPushOut;
        attributes[NSParagraphStyleAttributeName] = paragraph;
        CjguiApplyComposableTypography(attributes, letterSpacing, lineHeightPoints);
        CjguiComposableTextMetrics measured = CjguiMeasureComposableTypography(value, attributes, font,
            maximumWidth, lineHeightPoints);
        outMeasurement->width = (uint32_t)MIN(UINT32_MAX, MAX(0.0, ceil(measured.width)));
        outMeasurement->height = (uint32_t)MIN(UINT32_MAX, MAX(1.0, ceil(measured.height)));
        outMeasurement->lineHeight = (uint32_t)MIN(UINT32_MAX, MAX(1.0, ceil(measured.lineHeight)));
        outMeasurement->baseline = (uint32_t)MIN(UINT32_MAX, MAX(0.0, ceil(measured.baseline)));
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    CGFloat constrainedWidth = maximumWidth > 0 ? (CGFloat)maximumWidth : CGFLOAT_MAX / 4.0;
    NSRect bounds = [value boundingRectWithSize:NSMakeSize(constrainedWidth, CGFLOAT_MAX / 4.0)
                                        options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                     attributes:attributes];
    CGFloat lineHeight = MAX(1.0, font.ascender - font.descender + font.leading);
    CGFloat height = MAX(lineHeight, ceil(bounds.size.height));
    outMeasurement->width = (uint32_t)MIN(UINT32_MAX, MAX(0.0, ceil(bounds.size.width)));
    outMeasurement->height = (uint32_t)MIN(UINT32_MAX, height);
    outMeasurement->lineHeight = (uint32_t)MIN(UINT32_MAX, ceil(lineHeight));
    outMeasurement->baseline = (uint32_t)MIN(UINT32_MAX, MAX(0.0, ceil(font.ascender)));
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Install the style runs of one scene node. `encoded` is
// "start:end:fontSize:weight:family:r:g:b:a;..." in display byte offsets.
CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_text_runs(uint64_t session, uint64_t nodeId, const char *encoded);

// Read-only hit test for a composable text node.
//
// The caller passes a point in scene coordinates and receives the UTF-8 byte
// offset into the node's display text plus a caret affinity. Geometry comes from
// a temporary TextKit layout of the SAME attributed string the raster path
// draws, so a hit and a painted glyph cannot disagree about where a character is.
CjguiInternalRendererStatus
cjgui_internal_renderer_hit_test_composable_text(uint64_t session, uint64_t nodeId,
                                                 double x, double y,
                                                 uint64_t expectedSceneVersion,
                                                 uint32_t *outByteOffset, uint32_t *outAffinity) {
    if (!outByteOffset || !outAffinity) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t m[8]; double r[4];
    CjguiInternalRendererStatus st=cjgui_internal_renderer_text_position_v1(session,nodeId,
        expectedSceneVersion,1,0,2,0,0,0,x,y,m,r);
    *outByteOffset=(uint32_t)m[2]; *outAffinity=(uint32_t)m[3]; return st;
}

// Whether this window is the key/main window and whether the app is active. A
// synthetic-pointer test that cannot observe this is guessing.
// The accepted rect of one scene node. A caller that sees clipped text needs the
// layout's own numbers instead of guessing from pixels.
CjguiInternalRendererStatus
cjgui_internal_renderer_node_rect(uint64_t session, uint64_t nodeId,
                                  int64_t *outX, int64_t *outY, int64_t *outWidth, int64_t *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
        if (node.node.nodeId == nodeId) {
            *outX = (int64_t)node.node.x;
            *outY = (int64_t)node.node.y;
            *outWidth = (int64_t)node.node.width;
            *outHeight = (int64_t)node.node.height;
            return CJGUI_INTERNAL_RENDERER_OK;
        }
    }
    return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
}

// Private FIFO seam for the queued-wheel/accepted-scene boundary. This does
// not synthesize a platform event or change the production Node/Event ABI.
#ifdef CJGUI_INTERNAL_TESTING
CjguiInternalRendererStatus
cjgui_internal_renderer_test_enqueue_composable_wheel(uint64_t session, uint64_t nodeId,
                                                       double deltaY, uint32_t phase,
                                                       uint32_t momentum) {
    if (!isfinite(deltaY) || fabs(deltaY) > 1000000.0 || phase > 63 || momentum > 63) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
        for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
            if (node.node.nodeId != nodeId) continue;
            NSString *payload = [NSString stringWithFormat:@"cjgui-wheel-v1|0|%.17f|1|%u|%u",
                deltaY, phase, momentum];
            status = CjguiEnqueueComposableInteraction(ctx,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL, node.index, payload,
                NSMakeRange(0, 0)) ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            break;
        }
    });
    return status;
}

// Test seam enters the real native BEGIN producer, never a fabricated owner event.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_begin_composable_pointer(uint64_t session, uint64_t nodeId,
                                                       double x, double y) {
    if (!isfinite(x) || !isfinite(y)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
        NSPoint point = NSMakePoint(x, y);
        CJGuiInternalComposableSceneNode *node = [ctx.composableSceneOverlay nodeAtPoint:point];
        if (!node || node.node.nodeId != nodeId) return;
        status = [ctx.composableSceneOverlay beginPointerCaptureForNode:node atPoint:point]
            ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    });
    return status;
}
uint64_t cjgui_internal_renderer_test_active_pointer_epoch(uint64_t session) {
    __block uint64_t epoch = 0;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (ctx && ctx.composableSceneOverlay.pointerCaptureActive)
            epoch = ctx.composableSceneOverlay.pointerCaptureGestureEpoch;
    });
    return epoch;
}
// All calls use the production captured-pointer producer on the AppKit owner.
CjguiInternalRendererStatus cjgui_internal_renderer_test_captured_pointer_phase(
    uint64_t session, uint32_t phase, double x, double y) {
    if (!isfinite(x) || !isfinite(y)) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        if (!overlay.pointerCaptureActive) return;
        NSPoint point = NSMakePoint(x, y);
        if (phase == 2) {
            status = [overlay updatePointerCaptureAtPoint:point]
                ? CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        } else if (phase == 3 || phase == 4) {
            [overlay endPointerCaptureAtPoint:point cancelled:phase == 4];
            status = CJGUI_INTERNAL_RENDERER_OK;
        }
    });
    return status;
}
int cjgui_internal_renderer_test_pointer_edge_active(uint64_t session) {
    __block int active = 0;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (ctx) active = ctx.composableSceneOverlay.dragEdgeScrollActive ? 1 : 0;
    });
    return active;
}

// Envelope corruption is intentionally separate from the real enqueue seam:
// tests can reject zero/future versions, foreign targets and malformed payloads
// without claiming those envelopes were emitted by a platform gesture.
CjguiInternalRendererStatus
cjgui_internal_renderer_test_enqueue_composable_wheel_override(
    uint64_t session, uint64_t nodeId, uint64_t projectionVersion, int64_t resourceId,
    uint32_t nodeKind, const char *payload) {
    if (!payload || strnlen(payload, 256) >= 256) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSString *text = [NSString stringWithUTF8String:payload];
    if (!text) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) { status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION; return; }
        for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
            if (node.node.nodeId != nodeId) continue;
            if (!CjguiEnqueueComposableInteraction(ctx,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SCROLL, node.index, text,
                NSMakeRange(0, 0))) { status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR; break; }
            CJGuiInternalQueuedInteraction *interaction = ctx.pendingInteractions.lastObject;
            interaction.projectionVersion = projectionVersion;
            interaction.resourceId = resourceId;
            interaction.nodeKind = nodeKind;
            status = CJGUI_INTERNAL_RENDERER_OK;
            break;
        }
    });
    return status;
}

#endif
// Test-only wheel-region query. It runs the SAME production routing rule as
// `routeScrollAtPoint` (topmost scroll area or wheelScrollable container whose
// rect and clip contain the point) and reports the owner instead of enqueuing an
// event, so a probe can assert ownership before/after a displacement without a
// platform gesture. "No owner" is an OK result with node id 0; a missing staged
// scene is named, never reported as "nothing owns the wheel".
CjguiInternalRendererStatus
cjgui_internal_renderer_test_composable_scroll_owner_at_point(uint64_t session, double x, double y,
                                                              uint64_t *outNodeId, uint32_t *outIsScrollArea,
                                                              uint32_t *outWheelScrollable) {
    if (!outNodeId || !outIsScrollArea || !outWheelScrollable) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNodeId = 0;
    *outIsScrollArea = 0;
    *outWheelScrollable = 0;
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *ctx = CjguiLookupSession(session);
        if (!ctx || ctx.destroyed) {
            status = CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
            return;
        }
        CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
        if (!overlay) {
            status = CJGUI_INTERNAL_RENDERER_SCENE_NOT_STAGED;
            return;
        }
        CJGuiInternalComposableSceneNode *owner =
            [overlay scrollNodeContainingPoint:NSMakePoint((CGFloat)x, (CGFloat)y)];
        if (owner) {
            *outNodeId = owner.node.nodeId;
            *outIsScrollArea =
                owner.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SCROLL_AREA ? 1u : 0u;
            *outWheelScrollable = owner.node.wheelScrollable != 0 ? 1u : 0u;
        }
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}
// 2026-09-26(B2):accepted 文本几何出口 —— **完全照 :12573 `cjgui_internal_renderer_node_rect` 同族同形**
// (session → CjguiLookupSession → ctx.destroyed/ctx.view 检查 → ctx.composableSceneOverlay.nodes
//  按 node.node.nodeId 匹配 → 写 C 出参 → 具名状态码)。几何取自**已持留的 accepted 排版产物**,
//  查询**不新建布局 / 不重排**;失败一律**具名**,绝不静默零矩形。
// 2026-09-26(B2/B3):**逐行选择框** —— 按视觉行枚举范围覆盖的矩形(选择覆盖层用)。
// 只读既有 TextKit 布局(lineFragmentRectForGlyphAtIndex / locationForGlyphAtIndex),**不重排**。
// 因仓颉 `inout` 只接受 CType,出口拆为"计数(标量)+ 分量(标量)"两个函数。
// 2026-09-30(M1,夜间位置身份):三层修正——
// ① 单次查询内验身份:`expectedSceneVersion` 与命中/caret 同票(0=兼容旧调用),
//    staged 场景已前进 ⇒ SCENE_STALE 具名拒绝,不得拿旧字节查新排版;
// ② 入参是 UTF-8 display byte:先严格边界检查(越界/劈开标量 ⇒ 具名
//    TEXT_RANGE_INVALID(34),不钳制洗白),再精确换算 UTF-16 character index;
//    旧实现把字节直接喂 `glyphIndexForCharacterAtIndex`,CJK(3字节)处逐行错位;
// ③ 选区矩形改用 Apple 选区绘制原语 `enumerateEnclosingRectsForGlyphRange:`
//    (NSTextView 同源):首行从选区起点到行尾、中间行整行、末行从行首到选区
//    终点,bidi 一行多矩形由平台给出;旧实现行内右端取 lastInLine,选区终点
//    从未参与右边界。
static BOOL CjguiStrictUtf8Boundary(const char *utf8, NSUInteger utf8Length, NSUInteger byteOffset) {
    if (byteOffset > utf8Length) return NO;
    if (byteOffset == 0 || byteOffset == utf8Length) return YES;
    return (utf8[byteOffset] & 0xC0) != 0x80; // continuation byte ⇒ 标量内部
}

static int32_t CjguiTextLineRectsCore(uint64_t session, uint64_t nodeId, int64_t startByte,
                                      int64_t endByte, int32_t maxRects,
                                      uint64_t expectedSceneVersion, int32_t *outCount,
                                      double *outRects) {
    if (!outCount || maxRects <= 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outCount = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (expectedSceneVersion != 0 && ctx.composableSceneVersion != expectedSceneVersion) {
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
    }
    if (startByte < 0 || endByte < startByte) {
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableSceneOverlay.nodes) {
        if (node.node.nodeId != nodeId) continue;
        // 与绘制路径同源的**权威文字**：焦点输入节点的正文在隐藏代理
        // （inputProxy.string，kind-51 编辑即时反映）；非输入/非焦点节点用
        // staged 值。曾直接读 staged/持留旧值——编辑后立即按键字节越界。
        NSString *text = CjguiComposableGpuTextValue(node);
        if (CjguiStagedNodeIsFocusedInput(ctx, node)) {
            NSString *proxyText = ctx.composableSceneOverlay.inputProxy.string;
            if (proxyText.length > 0) {
                text = proxyText;
            }
        }
        CjguiPreparedTextNodeLayout *prepared = node.preparedTextLayout;
        if (getenv("CJGUI_TRACE_NEIGHBOR")) {
            fprintf(stderr, "NEIGHBOR_FRESH node=%llu valueLen=%lu preparedLen=%lu match=%d\n",
                (unsigned long long)nodeId, (unsigned long)text.length,
                (unsigned long)(prepared ? prepared.storage.length : 0),
                (int)(prepared != nil && [prepared.storage.string isEqualToString:text]));
        }
        if (!prepared || !prepared.layoutManager || !prepared.container ||
            ![prepared.storage.string isEqualToString:text]) {
            NSData *decoded = CjguiComposableDecodeStyleRuns(ctx.composableTextStyleRunsRaw[@(nodeId)]);
            prepared = CjguiPrepareTextNodeLayout(node, text, 1.0, decoded, ctx);
            if (!prepared) {
                return CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY;
            }
            node.preparedTextLayout = prepared;
        }
        NSLayoutManager *lm = prepared.layoutManager;
        NSUInteger storageLength = text.length;
        NSUInteger utf8Length = [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        const char *utf8 = text.UTF8String;
        if (!utf8 || (uint64_t)startByte > (uint64_t)utf8Length ||
            (uint64_t)endByte > (uint64_t)utf8Length ||
            !CjguiStrictUtf8Boundary(utf8, utf8Length, (NSUInteger)startByte) ||
            !CjguiStrictUtf8Boundary(utf8, utf8Length, (NSUInteger)endByte)) {
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        }
        // 半开空范围([x,x)):合法零矩形;折叠选区的高亮归 caret 矩形管辖。
        if (startByte == endByte) {
            return CJGUI_INTERNAL_RENDERER_OK;
        }
        NSUInteger startChar = CjguiComposableUtf16OffsetForByte(utf8, utf8Length, (NSUInteger)startByte);
        NSUInteger endChar = CjguiComposableUtf16OffsetForByte(utf8, utf8Length, (NSUInteger)endByte);
        if (startChar >= endChar || startChar > storageLength || endChar > storageLength) {
            return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
        }
        // M2 修正（2026-09-30）：整范围 enclosing 枚举返回**联合包围盒**（native
        // 反例：6 行文档 [0,138) 只得 1 矩形），多行选区高亮会塌成一个框。改
        // **逐行片段**调用：每行的选区子范围各枚举一次——平台仍给出每行内
        // bidi 多矩形与真实选区端点，行数完整、部分布局状态不再漏行。
        NSRect visual = CjguiComposableVisualNodeRect(node);
        __block int32_t count = 0;
        NSUInteger walkGlyph = [lm glyphIndexForCharacterAtIndex:MIN(startChar, (int64_t)lm.numberOfGlyphs)];
        if (walkGlyph >= lm.numberOfGlyphs && lm.numberOfGlyphs > 0) walkGlyph = lm.numberOfGlyphs - 1;
        while (walkGlyph < lm.numberOfGlyphs && count < maxRects) {
            NSRange lineGlyphRange = NSMakeRange(0, 0);
            [lm lineFragmentRectForGlyphAtIndex:walkGlyph effectiveRange:&lineGlyphRange];
            NSRange lineCharRange = [lm characterRangeForGlyphRange:lineGlyphRange actualGlyphRange:NULL];
            NSUInteger selStart = MAX(startChar, lineCharRange.location);
            NSUInteger selEnd = MIN(endChar, NSMaxRange(lineCharRange));
            if (selEnd > selStart) {
                NSRange selGlyphs = [lm glyphRangeForCharacterRange:NSMakeRange(selStart, selEnd - selStart)
                                               actualCharacterRange:NULL];
                [lm enumerateEnclosingRectsForGlyphRange:selGlyphs
                                withinSelectedGlyphRange:selGlyphs
                                         inTextContainer:prepared.container
                                              usingBlock:^(NSRect rect, BOOL *stop) {
                    if (count >= maxRects) {
                        *stop = YES; // 容量截断:调用方按既有约定以 count==maxRects 读取 partial。
                        return;
                    }
                    if (outRects) {
                        outRects[count * 4 + 0] = NSMinX(visual) + prepared.textRect.origin.x + NSMinX(rect);
                        outRects[count * 4 + 1] = NSMinY(visual) + prepared.textRect.origin.y + NSMinY(rect);
                        outRects[count * 4 + 2] = NSWidth(rect);
                        outRects[count * 4 + 3] = NSHeight(rect);
                    }
                    count += 1;
                }];
            }
            if (NSMaxRange(lineGlyphRange) == 0 || NSMaxRange(lineGlyphRange) >= lm.numberOfGlyphs) break;
            walkGlyph = NSMaxRange(lineGlyphRange);
        }
        *outCount = count;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
}

// ≥0 = 行数;负值 = 具名错误(-1 参数 / -10 视图失效 / -11 会话无效 / -17 无此节点 / -18 无持留几何
// / -33 场景版本过期 / -34 范围越界或劈开标量)
int32_t cjgui_internal_renderer_text_line_rect_count(uint64_t session, uint64_t nodeId,
                                                     int64_t startByte, int64_t endByte,
                                                     int32_t maxRects,
                                                     uint64_t expectedSceneVersion) {
    int32_t count = 0;
    int32_t status = CjguiTextLineRectsCore(session, nodeId, startByte, endByte, maxRects,
                                            expectedSceneVersion, &count, NULL);
    if (status == CJGUI_INTERNAL_RENDERER_OK) return count;
    return -status;
}

// 分量:0=x 1=y 2=w 3=h(其余返回 0);仅在 count > index 时有意义。
double cjgui_internal_renderer_text_line_rect_value(uint64_t session, uint64_t nodeId,
                                                    int64_t startByte, int64_t endByte,
                                                    int32_t maxRects, int32_t index,
                                                    int32_t component,
                                                    uint64_t expectedSceneVersion) {
    if (index < 0 || maxRects <= 0 || index >= maxRects) return 0.0;
    if (component < 0 || component > 3) return 0.0;
    double *all = (double *)calloc((size_t)(index + 1) * 4, sizeof(double));
    if (!all) return 0.0;
    int32_t count = 0;
    int32_t status = CjguiTextLineRectsCore(session, nodeId, startByte, endByte, index + 1,
                                            expectedSceneVersion, &count, all);
    double result = (status == CJGUI_INTERNAL_RENDERER_OK && index < count)
        ? all[index * 4 + component] : 0.0;
    free(all);
    return result;
}

int32_t cjgui_internal_renderer_text_geometry_caret(uint64_t session, uint64_t nodeId,
                                                    int64_t displayByte, double caretWidthPt,
                                                    uint64_t expectedSceneVersion,
                                                    uint32_t affinity,
                                                    double *outX, double *outY, double *outWidth,
                                                    double *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t m[8]; double r[4];
    CjguiInternalRendererStatus st=cjgui_internal_renderer_text_position_v1(session,nodeId,
        expectedSceneVersion,0,displayByte,affinity,0,0,0,0,0,m,r);
    *outX=r[0]; *outY=r[1]; *outWidth=caretWidthPt; *outHeight=r[3]; return st;
}

// M2（2026-09-30，视觉导航）：从同一 accepted 持留排版取**真实插入点**并求视觉
// 左/右邻位。平台事实 = `getLineFragmentInsertionPointsForCharacterAtIndex:`
// （caret 所在视觉行的主插入点组，inDisplayOrder=YES），按几何 x 找严格相邻的
// 插入点；本行没有（行首/行尾）⇒ 落到相邻视觉行的端点插入点。bidi 行的位置组
// 由平台给出，不自研重排；软折行两侧因插入点几何不同天然可分。每行扫描上限
// `CjguiVisualNavMaxLinePositions`，超限具名 VISUAL_NAV_UNSUPPORTED（不静默截断
// 半行）。返回邻位所在**簇边界**的 UTF-8 字节：左移=簇末（下游、affinity 1），
// 右移=簇首（上游、affinity 0）——与 NSTextView「箭头按视觉邻位、停在簇边界」
// 一致，由下方 NSTextView 对照测试核。邻位与原字节相同 ⇒ 已证实的可视边界。
// 身份：单次查询内验 expectedSceneVersion（0=兼容旧调用）。
// UTF-16 char index → UTF-8 byte offset，严格边界（越界/负 ⇒ NSNotFound 语义）。
// 对 text.UTF8String 前缀线性累积，与既有 caret 路径同一换算事实。
static NSUInteger CjguiByteOffsetForUtf16Index(NSString *text, const char *utf8,
                                               NSUInteger utf8Length, NSUInteger charIndex) {
    if (charIndex == 0) return 0;
    if (charIndex > text.length) return NSNotFound;
    NSString *prefix = [text substringToIndex:charIndex];
    NSUInteger byte = [prefix lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (byte == 0 && charIndex > 0) return NSNotFound;
    (void)utf8; (void)utf8Length;
    return byte;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_text_visual_neighbor(uint64_t session, uint64_t nodeId,
                                             int64_t displayByte, uint32_t left,
                                             uint64_t expectedSceneVersion,
                                             uint32_t caretAffinity,
                                             uint32_t *outNeighborByte, uint32_t *outAffinity) {
    if (!outNeighborByte || !outAffinity) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint64_t m[8]; double r[4];
    CjguiInternalRendererStatus st=cjgui_internal_renderer_text_position_v1(session,nodeId,
        expectedSceneVersion,2,displayByte,caretAffinity,0,0,left ? 0 : 1,0,0,m,r);
    *outNeighborByte=(uint32_t)m[2]; *outAffinity=(uint32_t)m[3]; return st;
}



static uint64_t CjguiReportTextPositionWork(CjguiPreparedTextNodeLayout *layout,
    CjguiTextPositionWork work, uint64_t started) {
    CJGuiInternalSession *ctx = layout.diagnosticSession;
    switch (work) {
        case CjguiTextPositionCacheHit:
            ctx.positionCacheHitCount = CjguiSaturatingAddU64(ctx.positionCacheHitCount, 1);
            break;
        case CjguiTextPositionBuildStarted:
            return ctx.diagnosticTimingEnabled ? CjguiDiagnosticMonotonicNanoseconds() : 0;
        case CjguiTextPositionBuilt:
            ctx.positionLineBuildCount = CjguiSaturatingAddU64(ctx.positionLineBuildCount, 1);
            if (started) ctx.positionLineBuildNanoseconds = CjguiSaturatingAddU64(
                ctx.positionLineBuildNanoseconds, CjguiDiagnosticMonotonicNanoseconds() - started);
            break;
    }
    return 0;
}

static CjguiInternalRendererStatus CjguiPositionResolve(CjguiPreparedTextNodeLayout *layout,
    NSUInteger character, uint32_t side, uint64_t lease, uint64_t stop,
    CjguiPositionLine **line, NSUInteger *ordinal) {
    return CjguiTextLayoutResolvePosition(layout, character, side, lease, stop, line, ordinal,
        CjguiReportTextPositionWork);
}

static CjguiInternalRendererStatus CjguiPositionLineForGlyph(CjguiPreparedTextNodeLayout *layout,
    NSUInteger glyph, BOOL extra, CjguiPositionLine **line) {
    return CjguiTextLayoutLineForGlyph(layout, glyph, extra, line, CjguiReportTextPositionWork);
}

static CjguiInternalRendererStatus CjguiPositionAdjacentLine(CjguiPreparedTextNodeLayout *layout,
    CjguiPositionLine *line, BOOL forward, CjguiPositionLine **adjacent, BOOL *boundary) {
    return CjguiTextLayoutAdjacentLine(layout, line, forward, adjacent, boundary, CjguiReportTextPositionWork);
}

static CjguiInternalRendererStatus CjguiCandidateCaretRect(
    CJGuiInternalComposableSceneNode *node, int64_t localByte, uint32_t affinity, NSRect *outRect) {
    if (outRect) *outRect = NSZeroRect;
    CjguiPreparedTextNodeLayout *p = node.preparedTextLayout;
    NSString *text = node.value ?: @"";
    NSUInteger length = [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (!outRect || localByte < 0 || (uint64_t)localByte > length ||
        !CjguiStrictUtf8Boundary(text.UTF8String, length, (NSUInteger)localByte))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (!p || ![p.storage.string isEqualToString:text]) {
        if (NSIsEmptyRect(NSIntersectionRect(CjguiComposableVisualNodeRect(node),CjguiComposableVisualClipBounds(node))) ||
            (text.length > 0 && NSIsEmptyRect(CjguiComposableTextTextureRectForNodeWithText(node,text))))
            return CJGUI_INTERNAL_RENDERER_OK;
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    }
    NSUInteger character = CjguiComposableUtf16OffsetForByte(text.UTF8String, length, (NSUInteger)localByte);
    if (!CjguiPositionIsBoundary(text, character)) return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    CjguiPositionLine *line = nil; NSUInteger ordinal = 0;
    CjguiInternalRendererStatus status = CjguiPositionResolve(p, character, affinity, 0, 0, &line, &ordinal);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    const CjguiPositionStop *stops = line.stops.bytes;
    NSRect paintLine = node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && !line.extra
        ? CjguiPreparedTextDecorationLine(p, line.glyphs, line.rect) : line.rect;
    *outRect = NSMakeRect(p.textRect.origin.x + stops[ordinal].x,
        p.textRect.origin.y + NSMinY(paintLine), 1.5, NSHeight(paintLine));
    return CJGUI_INTERNAL_RENDERER_OK;
}

static void CjguiPublishAcceptedCaretValue(CJGuiInternalSession *ctx) {
    if (!CjguiIsMainThread() || !ctx || !ctx.rendererSessionToken ||
        ctx.rendererSessionToken>kCjguiSessionCapacity) return;
    CjguiAcceptedCaretValue value={0};
    CjguiCandidateCaretProjection *caret=ctx.acceptedCaretProjection;
    if (!ctx.destroyed && !ctx.closeRequested && ctx.view && caret.present && caret.usesByteOffset) {
        for (CJGuiInternalComposableSceneNode *node in ctx.view.composableNodes) {
            if (node.node.nodeId!=(uint64_t)caret.nodeId) continue;
            CjguiPreparedTextNodeLayout *p=node.preparedTextLayout;
            NSString *text=node.value ?: @"";
            NSUInteger bytes=[text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
            if (!p || ![p.storage.string isEqualToString:text] || caret.localByte<0 ||
                (uint64_t)caret.localByte>bytes || !CjguiStrictUtf8Boundary(text.UTF8String,bytes,caret.localByte)) break;
            NSUInteger character=CjguiComposableUtf16OffsetForByte(text.UTF8String,bytes,caret.localByte);
            CjguiPositionLine *line=nil; NSUInteger ordinal=0;
            if (CjguiPositionResolve(p,character,caret.affinity,0,0,&line,&ordinal)!=CJGUI_INTERNAL_RENDERER_OK) break;
            const CjguiPositionStop *stops=line.stops.bytes;
            NSRect visual=CjguiComposableVisualNodeRect(node), clip=CjguiComposableVisualClipBounds(node);
            NSRect rect=NSMakeRect(visual.origin.x+p.textRect.origin.x+stops[ordinal].x,
                visual.origin.y+p.textRect.origin.y+line.rect.origin.y,1.5,line.rect.size.height);
            value.valid=!NSIsEmptyRect(rect); value.generation=ctx.sessionGeneration;
            value.scene=ctx.composableSceneVersion; value.resize=ctx.resizeVersion;
            value.node=node.node.nodeId; value.byte=caret.localByte; value.affinity=caret.affinity;
            value.meta[0]=value.generation; value.meta[1]=value.scene; value.meta[2]=value.node;
            value.meta[3]=value.byte; value.meta[4]=value.affinity; value.meta[5]=p.positionLease;
            value.meta[6]=CjguiPositionStopId(line,ordinal);
            value.meta[7]=(!line.extra && stops[ordinal].character==NSMaxRange(line.characters) &&
                stops[ordinal].character<text.length) ? 0 : 1;
            value.meta[8]=value.resize;
            double scale=ctx.view.window.backingScaleFactor ?: 1.0;
            memcpy(&value.meta[9],&scale,sizeof(scale));
            value.meta[10]=!NSIsEmptyRect(NSIntersectionRect(rect,clip));
            value.meta[11]=ctx.ownedTextSessionBindingEpoch;
            CJGuiInternalComposableSceneNode *linked=CjguiCaretPrefixAcceptedNode(ctx,caret.originSnapshot);
            if (linked==node && caret.originReceipt.length==16*sizeof(int64_t)) {
                const int64_t *origin=caret.originReceipt.bytes;
                value.meta[12]=origin[0];value.meta[13]=origin[11];value.meta[14]=origin[10];
                value.meta[15]=ctx.view.frameIndex;
            }
            value.rect[0]=rect.origin.x; value.rect[1]=rect.origin.y;
            value.rect[2]=rect.size.width; value.rect[3]=rect.size.height;
            value.rect[4]=clip.origin.x; value.rect[5]=clip.origin.y;
            value.rect[6]=clip.size.width; value.rect[7]=clip.size.height;
            if (caret.semanticIdentity.length==sizeof(value.semantic)) {
                memcpy(value.semantic,caret.semanticIdentity.bytes,sizeof(value.semantic));value.hasSemantic=YES;
            }
            break;
        }
    }
    pthread_mutex_lock(&gCjguiAcceptedCaretValueLock);
    gCjguiAcceptedCaretValues[ctx.rendererSessionToken-1]=value;
    pthread_mutex_unlock(&gCjguiAcceptedCaretValueLock);
    CjguiTraceAcceptedCaretInstalledLink(ctx,ctx.view.frameIndex);
}

#include "cjgui_macos_accepted_text_decoration.inc"

#include "cjgui_macos_text_position_queries.inc"
CjguiInternalRendererStatus cjgui_internal_renderer_window_state(uint64_t session,uint64_t *words) {
    if(!words)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(words, 0, CjguiSystemWindowSnapshotWordCount * sizeof(uint64_t));
    if(!session || session>kCjguiSessionCapacity)return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if(CjguiIsMainThread())CjguiPublishViewportSnapshot(CjguiLookupSession(session));
    return CjguiCopySystemWindowSnapshot((NSUInteger)(session - 1), words);
}
CjguiInternalRendererStatus cjgui_internal_renderer_request_full_screen(uint64_t session,uint32_t enabled) {
    if(enabled>1)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    return CjguiInstalledRangeRunOnMainNamed(session,__func__,^CjguiInternalRendererStatus(CJGuiInternalSession *ctx) {
        if(!ctx.window || ctx.destroyed || ctx.closeRequested || ctx.window.isMiniaturized)
            return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
        BOOL desired=enabled!=0,actual=(ctx.window.styleMask&NSWindowStyleMaskFullScreen)!=0;
        if(ctx.fullScreenTransition || ctx.fullScreenRequestPending)
            return (ctx.fullScreenRequestPending && ctx.desiredFullScreen==desired) ?
                CJGUI_INTERNAL_RENDERER_OK : CJGUI_INTERNAL_RENDERER_SCENE_STALE;
        if(actual==desired)return CJGUI_INTERNAL_RENDERER_OK;
        ctx.fullScreenRequestPending=YES;ctx.desiredFullScreen=desired;ctx.fullScreenLastFailure=0;
        [ctx.window toggleFullScreen:nil];
        return CJGUI_INTERNAL_RENDERER_OK;
    });
}

CjguiInternalRendererStatus
cjgui_internal_renderer_probe_image_texture(uint64_t session, uint64_t nodeId,
                                            int32_t *outFound, int32_t *outHasTexture,
                                            int32_t *outCacheKeyLength, int32_t *outFailed) {
    if (!outFound || !outHasTexture || !outCacheKeyLength || !outFailed) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outFound = 0;
    *outHasTexture = 0;
    *outCacheKeyLength = 0;
    *outFailed = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    for (CJGuiInternalComposableSceneNode *node in ctx.composableNodes) {
        if (node.node.nodeId != nodeId) continue;
        if (node.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_IMAGE) continue;
        *outFound = 1;
        *outHasTexture = node.imageTexture ? 1 : 0;
        *outCacheKeyLength = (int32_t)node.imageTextureCacheKey.length;
        *outFailed = (node.imageTexture == nil && node.imageTextureCacheKey.length == 0) ? 1 : 0;
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND;
}

static CjguiInternalRendererStatus
CjguiDeclareInputCaretOnOverlay(CJGuiInternalComposableSceneOverlay *overlay, int64_t nodeId,
                                double x, double y, double width, double height) {
    if (!overlay) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (nodeId < 0) {
        [overlay withdrawDeclaredInputCaret];
        return CJGUI_INTERNAL_RENDERER_OK;
    }
    NSRect rect = NSMakeRect(x, y, width, height);
    BOOL changed = !overlay.hasDeclaredInputCaret || overlay.declaredInputCaretNodeId != nodeId ||
        !NSEqualRects(overlay.declaredInputCaretRect, rect);
    overlay.declaredInputCaretNodeId = nodeId;
    overlay.declaredInputCaretRect = rect;
    overlay.hasDeclaredInputCaret = YES;
    BOOL attached = NO;
    for (CJGuiInternalComposableSceneNode *node in overlay.nodes) {
        if (node.node.nodeId != (uint64_t)nodeId) continue;
        NSRect previousRect = node.textCaretRect;
        BOOL previousDeclared = node.textCaretIsDeclared;
        [overlay applyDeclaredInputCaretToNode:node];
        attached = node.textCaretIsDeclared &&
            (!previousDeclared || !NSEqualRects(previousRect, node.textCaretRect));
        break;
    }
    if (changed) [overlay resetCaretBlink];
    else [overlay scheduleCaretBlink];
    if (attached) {
        [overlay applyCaretBlinkPaintState];
        [overlay setNeedsDisplay:YES];
        [overlay scheduleAcceptedScenePresent];
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_declare_input_caret(uint64_t session, int64_t nodeId,
                                            double x, double y, double width, double height) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus result;
        dispatch_sync(dispatch_get_main_queue(), ^{
            result=cjgui_internal_renderer_declare_input_caret(session,nodeId,x,y,width,height);
        });
        return result;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.closeRequested || !ctx.view) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    CjguiInvalidateAcceptedCaretValue(session); // legacy pixels are not semantic proof
    if (getenv("PHAROS_TRACE_RUNS")) fprintf(stderr, "PHAROS_CARET_DECLARE node=%lld x=%.1f y=%.1f w=%.1f h=%.1f\n", (long long)nodeId, x, y, width, height);
    return CjguiDeclareInputCaretOnOverlay(ctx.composableSceneOverlay, nodeId, x, y, width, height);
}

static CjguiInternalRendererStatus
CjguiWindowActivationStateOnMain(uint64_t session, int32_t *outKey,
                                 int32_t *outMain, int32_t *outAppActive) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.closeRequested || !ctx.view || !ctx.window ||
        ctx.view.window != ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSWindow *window = ctx.window;
    *outKey = window.isKeyWindow ? 1 : 0;
    *outMain = window.isMainWindow ? 1 : 0;
    *outAppActive = NSApp.isActive ? 1 : 0;
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_window_activation_state(uint64_t session, int32_t *outKey,
                                                int32_t *outMain, int32_t *outAppActive) {
    if (!outKey || !outMain || !outAppActive) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiWindowActivationStateOnMain(session, outKey, outMain, outAppActive);
        });
        return status;
    }
    return CjguiWindowActivationStateOnMain(session, outKey, outMain, outAppActive);
}

// Bring this window to the front and make it key. Needed by any caller that wants
// to drive real pointer/scroll input at the window without depending on an
// external automation tool's focus step.
static CjguiInternalRendererStatus CjguiActivateWindowOnMain(uint64_t session) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || ctx.closeRequested || !ctx.view || !ctx.window ||
        ctx.view.window != ctx.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    [NSApp activateIgnoringOtherApps:YES];
    [ctx.window makeKeyAndOrderFront:nil];
    [ctx.window orderFrontRegardless];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_activate_window(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = CjguiActivateWindowOnMain(session);
        });
        return status;
    }
    return CjguiActivateWindowOnMain(session);
}

// The window's on-screen frame, in TOP-LEFT origin coordinates. A caller needs
// this to place a synthetic pointer or a native overlay at a scene point without
// guessing the window's position.
CjguiInternalRendererStatus
cjgui_internal_renderer_window_frame(uint64_t session, int64_t *outX, int64_t *outY,
                                     int64_t *outWidth, int64_t *outHeight) {
    if (!outX || !outY || !outWidth || !outHeight) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed || !ctx.view || !ctx.view.window) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    NSRect frame = ctx.view.window.frame;
    NSScreen *screen = ctx.view.window.screen ?: [NSScreen mainScreen];
    CGFloat screenHeight = screen ? NSMaxY(screen.frame) : 0.0;
    *outX = (int64_t)llround(NSMinX(frame));
    *outY = (int64_t)llround(screenHeight - NSMaxY(frame));
    *outWidth = (int64_t)llround(NSWidth(frame));
    *outHeight = (int64_t)llround(NSHeight(frame));
    return CJGUI_INTERNAL_RENDERER_OK;
}

uint32_t cjgui_internal_renderer_selection_background_version(void) {
    return 2;
}

#ifdef CJGUI_INTERNAL_TESTING
#define CJGUI_INTERNAL_TEXT_RUN_BATCH_TESTING 1
static uint64_t gCjguiTextRunBatchNodeVisits;
#endif

// Run transport, COW and glyph invalidation have one main-thread writer.
// The optional slot list belongs only to this synchronous batch; no scene
// index/cache or borrowed pointer survives the call.
static CjguiInternalRendererStatus CjguiApplyComposableTextRunsOnMain(CJGuiInternalSession *ctx,
    uint64_t nodeId, NSString *runString, NSArray<NSNumber *> *slots) {
    if (!ctx.composableTextStyleRunsRaw) {
        ctx.composableTextStyleRunsRaw = [NSMutableDictionary dictionary];
    }
    NSString *previousRuns = ctx.composableTextStyleRunsRaw[@(nodeId)];
    BOOL runsChanged = ![previousRuns isEqualToString:runString];
    CJGuiInternalComposableSceneOverlay *overlay = ctx.composableSceneOverlay;
    BOOL glyphRunsChanged = runsChanged;
    if (overlay.activeNodeId == nodeId &&
        overlay.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
        // Tagged selection backgrounds are the existing scene decoration
        // path. Keep their complete declaration, but do not claim a change
        // to the accepted TextKit glyph source during private preparation.
        glyphRunsChanged = ![CjguiComposableRasterStyleSignature(previousRuns ?: @"")
            isEqualToString:CjguiComposableRasterStyleSignature(runString)];
    }
    ctx.composableTextStyleRunsRaw[@(nodeId)] = runString;
    // The transport table names B after configure, while the accepted A
    // proxy remains the input source until successful publication. Stamping
    // A or advancing its attributed generation here would retire B's own
    // frozen source merely because B transported its declarations.
    BOOL candidateStaging=ctx.stagedComposableSceneVersion &&
        ctx.stagedComposableSceneVersion!=ctx.composableSceneVersion;
    NSUInteger count = slots ? slots.count : ctx.stagedComposableNodes.count;
    for (NSUInteger ordinal=0; ordinal<count; ++ordinal) {
        NSUInteger index = slots ? slots[ordinal].unsignedIntegerValue : ordinal;
#ifdef CJGUI_INTERNAL_TESTING
        if (slots) gCjguiTextRunBatchNodeVisits++;
#endif
        CJGuiInternalComposableSceneNode *staged=ctx.stagedComposableNodes[index];
        if (staged.node.nodeId!=nodeId) continue;
        // Complete scene declarations repeat even empty runs. Compare against
        // this node's accepted signature, not only the transport table: that
        // table can already name a discarded candidate. Identical declarations
        // do not change the node and must not defeat sparse scene COW reuse.
        if ([(staged.styleRunsSignature ?: @"") isEqualToString:runString]) continue;
        if (candidateStaging && [ctx.composableNodes containsObject:staged]) {
            staged=CjguiCloneComposableSceneNode(ctx,staged,(uint32_t)index,ctx.stagedComposableSceneVersion);
            if (!staged) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
            ctx.stagedComposableNodes[index]=staged;
        }
        staged.styleRunsSignature=runString;
    }
    if (!candidateStaging) {
        for (CJGuiInternalComposableSceneNode *accepted in ctx.composableSceneOverlay.nodes) {
            if (accepted.node.nodeId == nodeId) accepted.styleRunsSignature = runString;
        }
    }
    // A run update for the focused node must invalidate the active multiline
    // texture too: bump the attributed generation the same way a composition
    // event does, so the refresh key changes and the runs are re-derived into
    // the storage on the next prepare.
    // Scene publication repeats declarations, including empty runs. Only a
    // different value changes glyph provenance; unchanged publication still
    // stamps candidate nodes without invalidating their retained body tiles.
    if (!candidateStaging && glyphRunsChanged && overlay && nodeId != 0 && overlay.activeNodeId == nodeId) {
        overlay.activeTextAttributedGeneration += 1;
    }
    // Env-gated so a production run stays quiet; the same probe is what located
    // the two open defects below.
    if (getenv("PHAROS_TRACE_RUNS")) {
        fprintf(stderr, "PHAROS_RUNS_SET node=%llu value=%s\n", (unsigned long long)nodeId,
                runString.UTF8String);
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}


static CjguiInternalRendererStatus CjguiSetComposableTextRunsOnMain(uint64_t session,
    uint64_t nodeId, const char *encoded) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    NSString *value = nil;
    CjguiInternalRendererStatus status = CjguiDecodeComposableTextRuns(encoded, &value);
    return status == CJGUI_INTERNAL_RENDERER_OK
        ? CjguiApplyComposableTextRunsOnMain(ctx, nodeId, value, nil) : status;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_composable_text_runs(uint64_t session, uint64_t nodeId, const char *encoded) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, 0, 108u, ^{
            status = CjguiSetComposableTextRunsOnMain(session, nodeId, encoded);
        });
        return status;
    }
    return CjguiSetComposableTextRunsOnMain(session, nodeId, encoded);
}

static CjguiInternalRendererStatus CjguiSetComposableTextRunsBatchOnMain(uint64_t session,
    uint64_t projectionVersion, uint32_t count, const uint64_t *nodeIds, const char *const *encoded) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || ctx.destroyed)
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!count || count > 1024 || !nodeIds || !encoded) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!projectionVersion || ctx.stagedComposableSceneVersion != projectionVersion)
        return CJGUI_INTERNAL_RENDERER_SCENE_STALE;
#ifdef CJGUI_INTERNAL_TESTING
    gCjguiTextRunBatchNodeVisits = 0;
#endif
    // Validate the complete borrowed declaration before mutating its first
    // slot. Empty clears are values too, and use the one immutable empty string.
    NSMutableArray<NSString *> *values = [NSMutableArray arrayWithCapacity:count];
    for (uint32_t i=0; i<count; ++i) {
        NSString *value = nil;
        CjguiInternalRendererStatus status = CjguiDecodeComposableTextRuns(encoded[i], &value);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        [values addObject:value];
    }
    NSMutableDictionary<NSNumber *, NSMutableArray<NSNumber *> *> *indices = [NSMutableDictionary dictionary];
    for (NSUInteger i=0; i<ctx.stagedComposableNodes.count; ++i) {
        NSNumber *key = @(ctx.stagedComposableNodes[i].node.nodeId);
        NSMutableArray<NSNumber *> *slots = indices[key];
        if (!slots) { slots = [NSMutableArray array]; indices[key] = slots; }
        [slots addObject:@(i)];
#ifdef CJGUI_INTERNAL_TESTING
        gCjguiTextRunBatchNodeVisits++;
#endif
    }
    for (uint32_t i=0; i<count; ++i) {
        CjguiInternalRendererStatus status = CjguiApplyComposableTextRunsOnMain(ctx,
            nodeIds[i], values[i], indices[@(nodeIds[i])] ?: @[]);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_set_composable_text_runs_batch(uint64_t session,
    uint64_t projectionVersion, uint32_t count, const uint64_t *nodeIds, const char *const *encoded) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status;
        CjguiOwnerTraceDispatchSync(session, 0, 108u, ^{
            status = CjguiSetComposableTextRunsBatchOnMain(session, projectionVersion, count, nodeIds, encoded);
        });
        return status;
    }
    return CjguiSetComposableTextRunsBatchOnMain(session, projectionVersion, count, nodeIds, encoded);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_text(uint64_t session, const char *text,
                                                double fontSize, uint32_t fontWeight,
                                                uint32_t fontFamily, uint32_t maximumWidth,
                                                CjguiInternalRendererTextMeasurement *outMeasurement) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_TEXT_MEASURE, ^{
            status = CjguiMeasureComposableTextOnMain(session, text, fontSize, fontWeight, fontFamily, maximumWidth, outMeasurement, 0.0, 0.0);
        });
        return status;
    }
    return CjguiMeasureComposableTextOnMain(session, text, fontSize, fontWeight, fontFamily, maximumWidth, outMeasurement, 0.0, 0.0);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_text_typography(uint64_t session, const char *text,
    double fontSize, uint32_t fontWeight, uint32_t fontFamily, uint32_t maximumWidth,
    double letterSpacing, double lineHeightPoints, CjguiInternalRendererTextMeasurement *outMeasurement) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_TEXT_MEASURE, ^{
            status = CjguiMeasureComposableTextOnMain(session, text, fontSize, fontWeight, fontFamily,
                maximumWidth, outMeasurement, letterSpacing, lineHeightPoints);
        });
        return status;
    }
    return CjguiMeasureComposableTextOnMain(session, text, fontSize, fontWeight, fontFamily,
        maximumWidth, outMeasurement, letterSpacing, lineHeightPoints);
}

// Frozen attributed input is shared by synchronous/async scalar measurement
// and the existing painter's TextKit builder. No view or live owner is read by
// the worker, and no default line-height multiplication estimates mixed lines.
static CjguiInternalRendererStatus CjguiFreezeStyledMeasurement(const char *text,
    double fontSize,uint32_t weight,uint32_t family,uint32_t width,double spacing,double lineHeight,
    uint32_t limit,uint32_t overflow,const char *runs,CJGuiInternalComposableSceneNode **outNode,
    NSAttributedString **outText,NSFont **outFont) {
    if (!text || !isfinite(fontSize) || fontSize<=0 || fontSize>144 || weight>1000 ||
        limit>1000000 || overflow>1 || !isfinite(spacing) || !isfinite(lineHeight))
        return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID;
    if (!CjguiComposableTextWithinLayoutBudget(text) || (runs && strnlen(runs,65537)>65536))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    NSString *value=[[NSString alloc] initWithUTF8String:text];
    NSString *encoded=runs ? [[NSString alloc] initWithUTF8String:runs] : @"";
    if (!value || !encoded) return CJGUI_INTERNAL_RENDERER_INVALID_UTF8;
    CJGuiInternalComposableSceneNode *node=[CJGuiInternalComposableSceneNode new];
    node.node=(CjguiInternalRendererComposableNode){.nodeKind=CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT,
        .width=width?(int64_t)width+14:UINT32_MAX,.height=1ll<<40,.fontSize=fontSize,.fontWeight=weight,
        .fontFamily=family,.letterSpacing=spacing,.lineHeightPoints=lineHeight,.textAlpha=1,
        .textMaxLines=limit,.textOverflow=overflow};
    node.value=value;node.styleRunsSignature=encoded;
    if (!CjguiComposableFont(node)) return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED;
    CjguiInternalRendererStatus status=CjguiComposableValidateSelectionBackgroundRuns(encoded,value);
    if (status) return status;
    NSData *decoded=CjguiComposableDecodeStyleRuns(encoded);
    NSUInteger byteLength=strlen(text),count=decoded.length/sizeof(CjguiInternalTextStyleRun);
    if (encoded.length && !count) return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
    const CjguiInternalTextStyleRun *items=decoded.bytes;
    for(NSUInteger i=0;i<count;i++) {
        CjguiInternalTextStyleRun run=items[i];
        if (run.start>=run.end || run.end>byteLength ||
            !CjguiStrictUtf8Boundary(text,byteLength,run.start) || !CjguiStrictUtf8Boundary(text,byteLength,run.end))
            return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
        if (run.selectionBackground) continue;
        if (!isfinite(run.fontSize) || run.fontSize<0 || run.fontSize>144 || run.fontWeight>1000)
            return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
        float components[]={run.red,run.green,run.blue,run.alpha,run.backgroundRed,run.backgroundGreen,run.backgroundBlue,run.backgroundAlpha};
        for(NSUInteger c=0;c<8;c++)if(!isfinite(components[c]) || components[c]<0 || components[c]>1)
            return CJGUI_INTERNAL_RENDERER_STYLE_RUN_INVALID;
    }
    NSFont *font=nil;
    NSAttributedString *frozen=CjguiFreezeTextAttributes(node,value,decoded,&font);
    if (!frozen || !font) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outNode=node;*outText=frozen;*outFont=font;
    return CJGUI_INTERNAL_RENDERER_OK;
}
static BOOL CjguiMeasureFrozenStyledText(CJGuiInternalComposableSceneNode *node,
    NSAttributedString *frozen,NSFont *font,CjguiInternalRendererTextMeasurement *output) {
    CjguiPreparedTextNodeLayout *p=CjguiBuildPreparedAttributedLayout(node,frozen,font,nil,0);
    if (!p) return NO;
    [p.layoutManager ensureLayoutForTextContainer:p.container];
    NSRect used=[p.layoutManager usedRectForTextContainer:p.container];
    CGFloat height=NSMaxY(used),line=p.defaultLineHeight,baseline=font.ascender;
    if (p.layoutManager.numberOfGlyphs) {
        NSRect first=[p.layoutManager lineFragmentRectForGlyphAtIndex:0 effectiveRange:NULL];
        line=first.size.height;baseline=first.origin.y+[p.layoutManager locationForGlyphAtIndex:0].y;
    }
    if (p.layoutManager.extraLineFragmentTextContainer==p.container &&
        (!p.container.maximumNumberOfLines || NSMaxY(p.layoutManager.extraLineFragmentRect)<=height+line))
        height=MAX(height,NSMaxY(p.layoutManager.extraLineFragmentRect));
    if (frozen.length==0) height=line;
    if (!isfinite(height) || !isfinite(used.size.width) || height>UINT32_MAX) return NO;
    *output=(CjguiInternalRendererTextMeasurement){.width=(uint32_t)ceil(MAX(0,used.size.width)),
        .height=(uint32_t)ceil(MAX(1,height)),.lineHeight=(uint32_t)ceil(MAX(1,line)),
        .baseline=(uint32_t)ceil(MAX(0,baseline))};
    return YES;
}
CjguiInternalRendererStatus cjgui_internal_renderer_measure_composable_styled_text(
    uint64_t session,const char *text,double fontSize,uint32_t weight,uint32_t family,uint32_t width,
    double spacing,double lineHeight,uint32_t limit,uint32_t overflow,const char *runs,
    CjguiInternalRendererTextMeasurement *output) {
    if (!output) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    memset(output,0,sizeof(*output));
    __block CjguiInternalRendererStatus status=CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    void (^work)(void)=^{ @autoreleasepool {
        CJGuiInternalSession *ctx=CjguiLookupSession(session);
        if (!ctx || !ctx.view || ctx.destroyed) {status=CJGUI_INTERNAL_RENDERER_INVALID_SESSION;return;}
#ifdef CJGUI_INTERNAL_TESTING
        if(ctx.forcedComposableMeasurementFailures){ctx.forcedComposableMeasurementFailures--;status=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;return;}
#endif
        CJGuiInternalComposableSceneNode *node=nil;NSAttributedString *frozen=nil;NSFont *font=nil;
        status=CjguiFreezeStyledMeasurement(text,fontSize,weight,family,width,spacing,lineHeight,limit,overflow,
            runs,&node,&frozen,&font);
        if (!status) {
            if(ctx.composableTextMeasurementCount<UINT32_MAX)ctx.composableTextMeasurementCount++;
            if (!CjguiMeasureFrozenStyledText(node,frozen,font,output))status=CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
    }};
    if (CjguiIsMainThread()) work();
    else if (gCjguiMainThreadDispatchEnabled) CjguiOwnerTraceDispatchSync(session,0,CJGUI_OWNER_PHASE_NATIVE_TEXT_MEASURE,work);
    return status;
}
int32_t cjgui_async_composable_styled_text_begin(const char *text,uint64_t byteLength,double fontSize,
    uint32_t weight,uint32_t family,uint32_t width,double spacing,double lineHeight,uint32_t limit,
    uint32_t overflow,const char *runs,uint64_t *outHandle) {
    if (!outHandle) return CJGUI_ASYNC_MEASURE_INVALID_ARGUMENT;
    *outHandle=0;
    if (!text || byteLength>131072 || strnlen(text,(size_t)byteLength+1)!=byteLength)
        return CJGUI_ASYNC_MEASURE_INVALID_ARGUMENT;
    __block CJGuiInternalComposableSceneNode *node=nil;
    __block NSAttributedString *frozen=nil;__block NSFont *font=nil;
    __block CjguiInternalRendererStatus status=CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
    void (^snapshot)(void)=^{@autoreleasepool{
        status=CjguiFreezeStyledMeasurement(text,fontSize,weight,family,width,spacing,lineHeight,limit,overflow,
            runs,&node,&frozen,&font);
    }};
    if (CjguiIsMainThread()) snapshot();else dispatch_sync(dispatch_get_main_queue(),snapshot);
    if (status) return CJGUI_ASYNC_MEASURE_INVALID_ARGUMENT;
    size_t runBytes=runs?strlen(runs):0;
    int result=CjguiAsyncTextMetricsBeginPrepared((const uint8_t *)text,(size_t)byteLength,font,width,
        (size_t)byteLength+runBytes,^(CjguiAsyncTextMetrics *metrics){
            CjguiInternalRendererTextMeasurement value={0};
            BOOL ok=CjguiMeasureFrozenStyledText(node,frozen,font,&value);
            if(ok)*metrics=(CjguiAsyncTextMetrics){value.width,value.height,value.lineHeight,value.baseline};
            return (int)ok;
        },outHandle);
    if(result==CJGUI_ASYNC_MEASURE_STARTED && !CjguiAsyncMeasureRetainFontLease(*outHandle,node)) {
        CjguiAsyncMultilineMeasureRelease(*outHandle,CJGUI_ASYNC_MEASURE_RELEASE_ABANDONED);
        *outHandle=0;return CJGUI_ASYNC_MEASURE_INVALID_ARGUMENT;
    }
    return result;
}

static CjguiInternalRendererStatus CjguiMeasureComposableMultilineNaturalHeightOnMain(
    uint64_t session, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, uint32_t *outHeight, double letterSpacing, double lineHeightPoints) {
    if (!outHeight || contentWidth == 0) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *outHeight = 0;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.destroyed) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (ctx.forcedComposableMeasurementFailures > 0) {
        ctx.forcedComposableMeasurementFailures -= 1;
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    if (!CjguiComposableTextWithinLayoutBudget(text))
        return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
    if (ctx.composableTextMeasurementCount < UINT32_MAX) ctx.composableTextMeasurementCount += 1;
    NSFont *font = CjguiComposableFontForStyle(fontSize, fontWeight, fontFamily);
    NSString *value = text ? [NSString stringWithUTF8String:text] : @"";
    if (!font || !value) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    NSMutableDictionary *attributes = [@{NSFontAttributeName: font, NSParagraphStyleAttributeName: paragraph} mutableCopy];
    CjguiApplyComposableTypography(attributes, letterSpacing, lineHeightPoints);
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString:value attributes:attributes];
    NSLayoutManager *layoutManager = [NSLayoutManager new];
    [storage addLayoutManager:layoutManager];
    NSTextContainer *container = [[NSTextContainer alloc]
        initWithSize:NSMakeSize((CGFloat)contentWidth, CGFLOAT_MAX / 4.0)];
    container.widthTracksTextView = NO;
    container.lineFragmentPadding = 0.0;
    [layoutManager addTextContainer:container];
    // usedRect alone can describe only the portion TextKit has already laid
    // out. Complete this independent stack before reading any geometry.
    [layoutManager ensureLayoutForTextContainer:container];
    if (value.length > 0 && layoutManager.firstUnlaidCharacterIndex < value.length) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    CGFloat lineHeight = CjguiComposableLineHeight(lineHeightPoints);
    if (lineHeight == 0.0) lineHeight = MAX(1.0, font.ascender - font.descender + font.leading);
    NSRect used = [layoutManager usedRectForTextContainer:container];
    CGFloat height = MAX(lineHeight, NSMaxY(used));
    if (layoutManager.extraLineFragmentTextContainer == container &&
        !NSIsEmptyRect(layoutManager.extraLineFragmentRect)) {
        height = MAX(height, NSMaxY(layoutManager.extraLineFragmentRect));
    }
    if (!isfinite(height) || height < 0.0 || height > UINT32_MAX) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }
    *outHeight = (uint32_t)ceil(height);
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_multiline_natural_height(
    uint64_t session, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, uint32_t *outHeight) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_MULTILINE_MEASURE, ^{
            status = CjguiMeasureComposableMultilineNaturalHeightOnMain(
                session, text, fontSize, fontWeight, fontFamily, contentWidth, outHeight, 0.0, 0.0);
        });
        return status;
    }
    return CjguiMeasureComposableMultilineNaturalHeightOnMain(
        session, text, fontSize, fontWeight, fontFamily, contentWidth, outHeight, 0.0, 0.0);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_measure_composable_multiline_natural_height_typography(
    uint64_t session, const char *text, double fontSize, uint32_t fontWeight,
    uint32_t fontFamily, uint32_t contentWidth, double letterSpacing, double lineHeightPoints, uint32_t *outHeight) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_MULTILINE_MEASURE, ^{
            status = CjguiMeasureComposableMultilineNaturalHeightOnMain(session, text, fontSize, fontWeight,
                fontFamily, contentWidth, outHeight, letterSpacing, lineHeightPoints);
        });
        return status;
    }
    return CjguiMeasureComposableMultilineNaturalHeightOnMain(session, text, fontSize, fontWeight,
        fontFamily, contentWidth, outHeight, letterSpacing, lineHeightPoints);
}

#include "cjgui_macos_renderer_testing.inc"

// ---- ABI: legacy shared-operation projection ----

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_shared_operation(uint64_t session,
                                                   uint32_t visibleRecordCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_configure_shared_operation(session, visibleRecordCount);
        });
        return status;
    }
    if (visibleRecordCount == 0 || visibleRecordCount > 8) {
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    }

    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.view.invalidated) {
        return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED
                   : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }

    CJGuiInternalSharedOperationOverlay *overlay = ctx.sharedOperationOverlay;
    if (!overlay) {
        overlay = [[CJGuiInternalSharedOperationOverlay alloc] initWithFrame:ctx.view.bounds
                                                                       session:ctx];
        if (!overlay) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        }
        overlay.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [ctx.view addSubview:overlay];
        ctx.sharedOperationOverlay = overlay;
        [ctx.window makeFirstResponder:overlay];
    }
    [overlay setRecordCountForProjection:visibleRecordCount];
    CjguiInternalRendererSharedOperationState initialState = {0};
    initialState.selectedRecordIndex = UINT32_MAX;
    initialState.recordCount = visibleRecordCount;
    initialState.viewportStart = 0;
    initialState.totalRecordCount = visibleRecordCount;
    [overlay setProjectionState:initialState];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_operation_title(uint64_t session,
                                                    uint32_t recordIndex,
                                                    const char *title) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_shared_operation_title(session, recordIndex, title);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!ctx.sharedOperationOverlay || recordIndex >= ctx.sharedOperationOverlay.recordCount) {
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    NSString *copiedTitle = title ? [NSString stringWithUTF8String:title] : nil;
    [ctx.sharedOperationOverlay setTitle:copiedTitle atIndex:recordIndex];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_operation_state(
    uint64_t session,
    const CjguiInternalRendererSharedOperationState *state) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_set_shared_operation_state(session, state);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }
    if (!ctx.sharedOperationOverlay || !state ||
        state->recordCount != ctx.sharedOperationOverlay.recordCount ||
        state->totalRecordCount < state->recordCount ||
        state->totalRecordCount == 0 ||
        state->viewportStart > state->totalRecordCount - state->recordCount ||
        state->selectedRecordIndex != UINT32_MAX &&
            state->selectedRecordIndex >= state->recordCount) {
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    [ctx.sharedOperationOverlay setProjectionState:*state];
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiConfigureSharedFormOnMain(uint64_t session, uint32_t fieldCount) {
    if (fieldCount == 0 || fieldCount > 8) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.view || ctx.view.invalidated) return ctx ? CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED : CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    if (!overlay) {
        overlay = [[CJGuiInternalSharedEditingFormOverlay alloc] initWithFrame:ctx.view.bounds session:ctx];
        if (!overlay) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
        overlay.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [ctx.view addSubview:overlay];
        ctx.sharedEditingFormOverlay = overlay;
    }
    [ctx.window setTitle:@"CJGUI Shared Editing Form"];
    [overlay setFieldCountForProjection:fieldCount];
    [overlay setCollectionEnabled:NO visibleRecordCount:0];
    return CJGUI_INTERNAL_RENDERER_OK;
}

static CjguiInternalRendererStatus CjguiConfigureSharedCollectionFormOnMain(uint64_t session, uint32_t fieldCount, uint32_t visibleRecordCount) {
    if (visibleRecordCount > 8) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiInternalRendererStatus status = CjguiConfigureSharedFormOnMain(session, fieldCount);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    [ctx.window setTitle:@"CJGUI Collection Editor"];
    [overlay setCollectionEnabled:YES visibleRecordCount:visibleRecordCount];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_shared_form(uint64_t session, uint32_t fieldCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = CjguiConfigureSharedFormOnMain(session, fieldCount); });
        return status;
    }
    return CjguiConfigureSharedFormOnMain(session, fieldCount);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_configure_shared_collection_form(
    uint64_t session, uint32_t fieldCount, uint32_t visibleRecordCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = CjguiConfigureSharedCollectionFormOnMain(session, fieldCount, visibleRecordCount); });
        return status;
    }
    return CjguiConfigureSharedCollectionFormOnMain(session, fieldCount, visibleRecordCount);
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_collection_row(
    uint64_t session, uint32_t rowIndex, const char *title, uint8_t isSelected,
    uint32_t viewportStart, uint32_t totalRecordCount) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = cjgui_internal_renderer_set_shared_collection_row(session, rowIndex, title, isSelected, viewportStart, totalRecordCount); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    if (!overlay || !overlay.collectionEnabled || rowIndex >= overlay.collectionRowCount || totalRecordCount < overlay.collectionRowCount || viewportStart > totalRecordCount - overlay.collectionRowCount) {
        return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    }
    NSString *copiedTitle = title ? [NSString stringWithUTF8String:title] : @"未命名记录";
    [overlay setCollectionRowAtIndex:rowIndex title:copiedTitle selected:isSelected != 0 viewportStart:viewportStart totalRecordCount:totalRecordCount];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_collection_filter(uint64_t session, const char *filterText) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = cjgui_internal_renderer_set_shared_collection_filter(session, filterText); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    if (!overlay || !overlay.collectionEnabled) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    [overlay setCollectionFilter:(filterText ? [NSString stringWithUTF8String:filterText] : @"")];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_form_field(
    uint64_t session, uint32_t fieldIndex, const char *label, const char *draftText,
    const char *validationError, uint32_t editorKind, uint8_t isFocused,
    uint32_t selectionStart, uint32_t selectionEnd) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = cjgui_internal_renderer_set_shared_form_field(session, fieldIndex, label, draftText, validationError, editorKind, isFocused, selectionStart, selectionEnd); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    CJGuiInternalSharedEditingFormOverlay *overlay = ctx.sharedEditingFormOverlay;
    if (!overlay || fieldIndex >= overlay.fieldCount) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    NSString *copiedLabel = label ? [NSString stringWithUTF8String:label] : @"字段";
    NSString *copiedDraft = draftText ? [NSString stringWithUTF8String:draftText] : @"";
    NSString *copiedError = validationError ? [NSString stringWithUTF8String:validationError] : @"";
    [overlay setFieldAtIndex:fieldIndex label:copiedLabel draftText:copiedDraft error:copiedError editorKind:editorKind focused:isFocused != 0 selectionStart:selectionStart selectionEnd:selectionEnd];
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus
cjgui_internal_renderer_set_shared_form_status(uint64_t session, const char *statusText) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{ status = cjgui_internal_renderer_set_shared_form_status(session, statusText); });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (!ctx.sharedEditingFormOverlay) return CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED;
    [ctx.sharedEditingFormOverlay setStatus:(statusText ? [NSString stringWithUTF8String:statusText] : @"")];
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Cangjie converts the returned CString after a cross-thread foreign call
// returns. NSString.UTF8String is not a suitable borrowed ABI value across
// that boundary, so retain a NUL-terminated byte copy on the session instead.
static NSData *CjguiStableUtf8CString(NSString *text) {
    NSData *encoded = [(text ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *stable = [NSMutableData dataWithCapacity:encoded.length + 1];
    [stable appendData:encoded];
    const uint8_t terminator = 0;
    [stable appendBytes:&terminator length:1];
    return [stable copy];
}

const char *cjgui_internal_renderer_form_event_text(uint64_t session) {
    pthread_once(&gCjguiFormTextBorrowOnce, CjguiCreateFormTextBorrowKey);
    if (!gCjguiFormTextBorrowKeyValid) return "";
    CFDataRef retained = NULL;
    if (session && session <= kCjguiSessionCapacity) {
        NSUInteger index = (NSUInteger)(session - 1);
        pthread_mutex_lock(&gCjguiFormTextSnapshotLock);
        uint64_t live = atomic_load_explicit(&gCjguiCoordinateSessionGeneration[index], memory_order_acquire);
        NSData *stable = live && gCjguiFormTextSnapshotGenerations[index] == live
            ? gCjguiFormTextSnapshots[index] : nil;
        if (stable.length) retained = (CFDataRef)CFRetain((__bridge CFDataRef)stable);
        pthread_mutex_unlock(&gCjguiFormTextSnapshotLock);
    }
    CFDataRef prior = (CFDataRef)pthread_getspecific(gCjguiFormTextBorrowKey);
    if (pthread_setspecific(gCjguiFormTextBorrowKey, retained) != 0) {
        if (retained) CFRelease(retained);
        return "";
    }
    if (prior) CFRelease(prior);
    return retained ? (const char *)CFDataGetBytePtr(retained) : "";
}

const char *cjgui_internal_renderer_data_transfer_event_format(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return "";
        __block const char *format = "";
        dispatch_sync(dispatch_get_main_queue(), ^{
            format = cjgui_internal_renderer_data_transfer_event_format(session);
        });
        return format;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedFormat : "";
}

const char *cjgui_internal_renderer_data_transfer_event_source_kind(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return "";
        __block const char *kind = "";
        dispatch_sync(dispatch_get_main_queue(), ^{
            kind = cjgui_internal_renderer_data_transfer_event_source_kind(session);
        });
        return kind;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedSourceKind : "";
}

const char *cjgui_internal_renderer_data_transfer_event_source_identity(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return "";
        __block const char *identity = "";
        dispatch_sync(dispatch_get_main_queue(), ^{
            identity = cjgui_internal_renderer_data_transfer_event_source_identity(session);
        });
        return identity;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedSourceIdentity : "";
}

int64_t cjgui_internal_renderer_data_transfer_event_source_id(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return -1;
        __block int64_t sourceId = -1;
        dispatch_sync(dispatch_get_main_queue(), ^{
            sourceId = cjgui_internal_renderer_data_transfer_event_source_id(session);
        });
        return sourceId;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedSourceId : -1;
}

int64_t cjgui_internal_renderer_data_transfer_event_expected_owner_version(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return -1;
        __block int64_t version = -1;
        dispatch_sync(dispatch_get_main_queue(), ^{
            version = cjgui_internal_renderer_data_transfer_event_expected_owner_version(session);
        });
        return version;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedExpectedOwnerVersion : -1;
}

uint64_t cjgui_internal_renderer_data_transfer_event_delivery_ordinal(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return 0;
        __block uint64_t ordinal = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            ordinal = cjgui_internal_renderer_data_transfer_event_delivery_ordinal(session);
        });
        return ordinal;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return ctx ? ctx.transfers.pumpedDeliveryOrdinal : 0;
}

uint32_t cjgui_internal_renderer_data_transfer_event_binary_size(uint64_t session, uint64_t eventId) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return 0;
        __block uint32_t length = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            length = cjgui_internal_renderer_data_transfer_event_binary_size(session, eventId);
        });
        return length;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    return [ctx.transfers pumpedLengthForEvent:eventId];
}

CjguiInternalRendererStatus cjgui_internal_renderer_copy_data_transfer_event_binary(
    uint64_t session, uint64_t eventId, uint8_t *outBytes, uint32_t capacity) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_copy_data_transfer_event_binary(session, eventId, outBytes, capacity);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    return [ctx.transfers copyPumpedEvent:eventId bytes:outBytes capacity:capacity];
}

#include "cjgui_macos_renderer_test_hooks.inc"

#ifdef CJGUI_INTERNAL_TESTING
// Kept out of the production header/ABI. The focused probe uses this seam to
// prove ordering independently of accessibility or desktop automation.
int cjgui_internal_renderer_test_enqueue_form_event(
    uint64_t session, uint32_t kind, uint32_t fieldIndex, const char *text,
    uint32_t selectionStart, uint32_t selectionEnd) {
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx || !ctx.sharedEditingFormOverlay ||
        fieldIndex >= ctx.sharedEditingFormOverlay.fieldCount) {
        return 0;
    }
    return CjguiEnqueueInteraction(
        ctx, kind, fieldIndex, text ? [NSString stringWithUTF8String:text] : @"",
        selectionStart, selectionEnd) ? 1 : 0;
}
#endif

#include "cjgui_macos_renderer_test_hooks_transfer.inc"

#include "cjgui_macos_owner_pump_tickets.inc"
#include "cjgui_macos_file_open_and_dialogs.inc"
#include "cjgui_macos_owned_text_viewport.inc"
#include "cjgui_macos_owner_pump_wait.inc"
#include "cjgui_macos_owner_event_delivery.inc"

// ---- ABI: requestClose ----

CjguiInternalRendererStatus
cjgui_internal_renderer_request_close(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        }
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_REQUEST_CLOSE, ^{
            status = cjgui_internal_renderer_request_close(session);
        });
        return status;
    }

    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    if (!ctx) {
        return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    }

    NSLog(@"cjgui: post close request: probe");
    if (!ctx.closeRequested) {
        ctx.closeRequested = YES;
        CjguiOwnerPumpTicketNoteWork(ctx);
        CjguiCancelDrawableSlot(ctx);
        NSLog(@"cjgui: close requested: probe");
    }
    NSLog(@"cjgui: main-thread drain");

    if (ctx.window) {
        [ctx.window close];
    }

    return CJGUI_INTERNAL_RENDERER_OK;
}

// ---- ABI: destroy ----

// Pure final-retirement test. It does not unbind, cancel input, or modify a
// queue. A Pending acquisition or a Ready empty poll is not an input payload;
// raw EVENT_NONE roots remain in the native queue while they are interpreted.
// Trace one state change, never mutate or drain the retained work. Bits 0..15
// name FIFO, transfers, file, full notice, reserved, rejected, recovery, tail,
// caret, claim, handoff, command, materializing, original key, marked, terminal;
// bit 16 is READY ticket, 17 retained nonterminal bytes, 18 unready modal exit.
static void CjguiTraceCloseNativeMask(CJGuiInternalSession *ctx, uint64_t mask) {
    if (!CjguiCloseLifecycleTraceEnabled() || !ctx || ctx.closeTraceNativeRows >= 64 ||
        (ctx.closeTraceHasNativeMask && ctx.closeTraceLastNativeMask == mask)) return;
    ctx.closeTraceHasNativeMask = YES; ctx.closeTraceLastNativeMask = mask; ctx.closeTraceNativeRows++;
    fprintf(stderr, "CJGUI_CLOSE_LIFECYCLE scope=native session=%llu generation=%llu preflight_mask=%llu\n",
        (unsigned long long)ctx.rendererSessionToken, (unsigned long long)ctx.sessionGeneration,
        (unsigned long long)mask);
}

static CjguiInternalRendererStatus CjguiPreflightSessionDestroy(CJGuiInternalSession *ctx) {
    if (!ctx || ctx.destroyed) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
    if (ctx.pendingInteractions.count || ctx.transfers.pendingTerminalCount ||
        ctx.transfers.pendingFileReadCount || ctx.pendingInputQueueFullNotice ||
        ctx.installedRangeSlotsReserved || ctx.rejectedAfterCaretInputs.count ||
        ctx.exportedCaretRecoveryBytes.count ||
        ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ||
        (ctx.caretInputBranch.valid &&
         ctx.caretInputBranch.lastProducedSequence != ctx.caretInputBranch.settledSequence) ||
        (ctx.claimedInstalledRangeIntent && !ctx.claimedInstalledRangeIntent.settled) ||
        (ctx.ownerSelectionHandoff.valid && !ctx.ownerSelectionHandoff.completed) ||
        ctx.activeCaretNavigation.ownerCommandReservedBytes ||
        ctx.materializingAfterCaretInput || ctx.interpretingOriginalCommandKey ||
        ctx.composableSceneOverlay.inputProxy.hasMarkedText ||
        ctx.composableSceneOverlay.compositionTerminalInFlight) {
        if (CjguiCloseLifecycleTraceEnabled()) {
            uint64_t mask = (ctx.pendingInteractions.count ? 1ull << 0 : 0) |
                (ctx.transfers.pendingTerminalCount ? 1ull << 1 : 0) |
                (ctx.transfers.pendingFileReadCount ? 1ull << 2 : 0) | (ctx.pendingInputQueueFullNotice ? 1ull << 3 : 0) |
                (ctx.installedRangeSlotsReserved ? 1ull << 4 : 0) | (ctx.rejectedAfterCaretInputs.count ? 1ull << 5 : 0) |
                (ctx.exportedCaretRecoveryBytes.count ? 1ull << 6 : 0) |
                (ctx.installedRangeLocalTailSequence != ctx.installedRangeObservedAckSequence ? 1ull << 7 : 0) |
                (ctx.caretInputBranch.valid && ctx.caretInputBranch.lastProducedSequence != ctx.caretInputBranch.settledSequence ? 1ull << 8 : 0) |
                (ctx.claimedInstalledRangeIntent && !ctx.claimedInstalledRangeIntent.settled ? 1ull << 9 : 0) |
                (ctx.ownerSelectionHandoff.valid && !ctx.ownerSelectionHandoff.completed ? 1ull << 10 : 0) |
                (ctx.activeCaretNavigation.ownerCommandReservedBytes ? 1ull << 11 : 0) |
                (ctx.materializingAfterCaretInput ? 1ull << 12 : 0) | (ctx.interpretingOriginalCommandKey ? 1ull << 13 : 0) |
                (ctx.composableSceneOverlay.inputProxy.hasMarkedText ? 1ull << 14 : 0) |
                (ctx.composableSceneOverlay.compositionTerminalInFlight ? 1ull << 15 : 0);
            CjguiTraceCloseNativeMask(ctx, mask);
        }
        return CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED;
    }
    NSUInteger index = CjguiOwnerPumpTicketIndex(ctx.rendererSessionToken);
    pthread_mutex_lock(&gCjguiOwnerPumpTicketLock);
    BOOL ready = index != NSNotFound && gCjguiOwnerPumpTickets[index].session == ctx.rendererSessionToken &&
        gCjguiOwnerPumpTickets[index].sessionGeneration == ctx.sessionGeneration &&
        gCjguiOwnerPumpTickets[index].state == CjguiOwnerPumpTicketReady &&
        gCjguiOwnerPumpTickets[index].event.kind != CJGUI_INTERNAL_RENDERER_EVENT_NONE;
    pthread_mutex_unlock(&gCjguiOwnerPumpTicketLock);
    if (ready) { CjguiTraceCloseNativeMask(ctx, 1ull << 16); return CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED; }
    // A completed terminal pointer or ready modal-exit record may still own
    // scalar metadata. Existing destroy retires those charges after commit.
    uint64_t metadata = 0;
    CjguiPointerTerminalCustody *pointer = ctx.pointerTerminalCustody;
    if (pointer.completed &&
        ctx.installedRangeLocalTailSequence == ctx.installedRangeObservedAckSequence)
        metadata += pointer.chargedBytes;
    CjguiModalExitInput *exit = ctx.modalExitInput;
    if (exit.ready) metadata += exit.chargedBytes;
    if (ctx.retainedAfterCaretInputBytes > metadata || (exit && !exit.ready)) {
        CjguiTraceCloseNativeMask(ctx,
            (ctx.retainedAfterCaretInputBytes > metadata ? 1ull << 17 : 0) |
            (exit && !exit.ready ? 1ull << 18 : 0));
        return CJGUI_INTERNAL_RENDERER_PENDING_SETTLEMENT_UNRESOLVED;
    }
    CjguiTraceCloseNativeMask(ctx, 0);
    return CJGUI_INTERNAL_RENDERER_OK;
}

// Caller has atomically marked this exact session destroyed after preflight.
// No refusal may follow the first irreversible retirement.
static CjguiInternalRendererStatus CjguiDestroyCommittedSession(uint64_t session,
                                                                 CJGuiInternalSession *ctx) {
    CjguiRetireFileChoice(ctx);
    // A completed pointer root is source metadata, not an outstanding user
    // payload. Release its last framework ownership before the payload gate:
    // ReleaseSession itself is beyond this gate, so waiting for it deadlocks.
    CjguiPointerTerminalCustody *pointer=ctx.pointerTerminalCustody;
    if(pointer.completed && !ctx.interpretingOriginalCommandKey && !ctx.materializingAfterCaretInput &&
        ctx.installedRangeLocalTailSequence==ctx.installedRangeObservedAckSequence) {
        BOOL hasOriginal=NO;
        for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
            CjguiOriginalCommandKey *original=q.originalCommandKey;
            if(original.pointerTerminal==pointer && original.phase<2) {hasOriginal=YES;break;}
        }
        if(!hasOriginal) {
            CjguiRetirePointerTerminalCharge(ctx,pointer);
            ctx.pointerTerminalCustody=nil;
        }
    }
    CjguiTerminateModalExitInput(ctx,"window_closed");
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,1);
    if(CjguiFontLifetimeDebugEnabled())CjguiFontLifetimeDebugBoundary("before_destroy",session,ctx);
    // Remove scalar requester/subscriber interests while this token and
    // generation are still valid. A close never cancels another window's
    // shared load, but it must make this window invisible to late completion.
    CjguiCancelSelectionTransferBPreparation(ctx.selectionTransferCapsule);
    CjguiDiscardSelectionBSpare(ctx);
    CjguiRemoveComposableImageSubscriptions(ctx);
    CjguiCancelTextPreparationWorker(ctx.composablePreparation);
    CjguiCancelDrawableSlot(ctx);
    for (CjguiComposablePreparation *preparation in ctx.retiringComposablePreparations)
        CjguiCancelTextPreparationWorker(preparation);
    CjguiClearWorkloadAttemptCounts((NSUInteger)(session - 1), ctx.sessionGeneration);
    CjguiRetirePreparationAdvance(session, 0);
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,2);
    ctx.stagedModalReturn = nil;
    ctx.acceptedModalReturn = nil;
    ctx.residentTextSource = nil;
    CjguiInvalidateCoordinateLifetimeForIdentity(session,ctx.sessionGeneration);
    ctx.composablePreparation = nil;
    [ctx.retiringComposablePreparations removeAllObjects];
    [ctx.inputTransactions releaseAllSourceProxyPreparations];
    [ctx.transfers cancelPendingTransfers];
#ifdef CJGUI_INTERNAL_TESTING
    // The retained-item seam is process-test-only. Clearing it as any native
    // session retires guarantees a later probe cannot call an item from a
    // prior lifecycle after windows begin closing.
    gCjguiCapturedComposableCommandMenuItem = nil;
#endif
    [ctx.composableCommandMenuItems removeAllObjects];
    [ctx.stagedComposableCommandMenuItems removeAllObjects];
    ctx.composableCommandMenuVersion = 0;
    ctx.stagedComposableCommandMenuVersion = 0;
    if (ctx.window == NSApp.keyWindow) CjguiRebuildComposableCommandMenuForKeyWindow();

    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,3);
    if (ctx.view) {
        [ctx.diagnosticOverlay removeFromSuperview];
        ctx.diagnosticOverlay = nil;
        [ctx.sharedOperationOverlay removeFromSuperview];
        ctx.sharedOperationOverlay = nil;
        [ctx.sharedEditingFormOverlay removeFromSuperview];
        ctx.sharedEditingFormOverlay = nil;
        [ctx.view invalidateBridgeResources];
    }
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,4);
    if (ctx.window) {
        [NSApp removeWindowsItem:ctx.window];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSWindowDidChangeBackingPropertiesNotification
                                                      object:ctx.window];
        [[NSWorkspace.sharedWorkspace notificationCenter] removeObserver:ctx
                                                                    name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification
                                                                  object:nil];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSApplicationDidBecomeActiveNotification object:ctx.app];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSApplicationDidResignActiveNotification object:ctx.app];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSApplicationDidHideNotification object:ctx.app];
        [[NSNotificationCenter defaultCenter] removeObserver:ctx
                                                        name:NSApplicationDidUnhideNotification object:ctx.app];
        [ctx.window setDelegate:nil];
        objc_setAssociatedObject(ctx.window, &CJGuiSessionWindowAssociationKey, nil,
                                 OBJC_ASSOCIATION_ASSIGN);
        // Hidden/minimized windows still belong to NSApp until actually closed.
        // Retire that lifetime before releasing the session, regardless of visibility.
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,5);
        [ctx.window close];
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,6);
        [ctx.window setContentView:nil];
    }

    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,7);
    // Destroy ends this window's resource responsibility even when a normal
    // callback/autorelease scope still retains the retired session or overlay.
    // Workers already hold their own frozen input leases; other windows do not
    // share this accepted scene graph.
    CJGuiInternalComposableSceneOverlay *retiredOverlay=(id)ctx.composableSceneOverlay;
    retiredOverlay.nodes=@[];
    // Reuse normal removal semantics, including AX elements held by clients.
    [retiredOverlay reconcileAccessibilityActions];
    [retiredOverlay.multilineLayoutCache removeAllObjects];
    [retiredOverlay.multilineLayoutCacheOrder removeAllObjects];
    [retiredOverlay removeFromSuperview];
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,8);
    ctx.composableSceneOverlay=nil;
    ctx.view = nil;
    ctx.windowMaterialView = nil;
    ctx.windowOpaqueFallbackView = nil;
    ctx.windowContentHost = nil;
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,9);
    [ctx.composableNodes removeAllObjects];
    [ctx.stagedComposableNodes removeAllObjects];
    [ctx.composableCommandMenuItems removeAllObjects];
    [ctx.stagedComposableCommandMenuItems removeAllObjects];
    // Retire the composable data-transfer declarations with the session. The
    // accepted/staged arrays are the only strong owners of those items; a
    // closed window must not keep its last accepted declarations alive, and a
    // late callback must not find them under a destroyed session.
    [ctx.transfers retireDeclarations];
    // Other windows keep the shared domain, but no candidate or accepted
    // image in this retired session can own its transfer bytes or texture.
    // Leases held by this session end with it, before the orphan prune decides.
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,10);
    CjguiSettleComposableImageCandidateLeases(ctx.composableImageDomain, ctx, YES);
    CjguiPruneUnreferencedComposableTransferResources(ctx.composableImageDomain);
    CjguiReleaseComposableImageDomain(ctx);
    ctx.composableImageDomain = nil;
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,11);
    ctx.window = nil;
    ctx.commandQueue = nil;
    ctx.device = nil;
    ctx.app = nil;

    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,12);
    CjguiReleaseSession(session);
    if(CjguiFontLifetimeDebugEnabled())CjguiFontLifetimeDebugBoundary("after_destroy",session,ctx);
    CjguiTraceDestroyCallee(session,ctx.sessionGeneration,13);
    NSLog(@"cjgui: destroy complete");
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_exit_preflight(uint64_t session,
                                                                    uint64_t *generation) {
    if (!generation) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    *generation = 0;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_exit_preflight(session, generation);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CjguiInternalRendererStatus status = CjguiPreflightSessionDestroy(ctx);
    if (status == CJGUI_INTERNAL_RENDERER_OK) *generation = ctx.sessionGeneration;
    return status;
}

CjguiInternalRendererStatus cjgui_internal_renderer_exit_commit(const uint64_t *sessions,
                                                                 const uint64_t *generations,
                                                                 uint32_t count) {
    if (!sessions || !generations || count == 0 || count > 4)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        dispatch_sync(dispatch_get_main_queue(), ^{
            status = cjgui_internal_renderer_exit_commit(sessions, generations, count);
        });
        return status;
    }
    NSMutableArray<CJGuiInternalSession *> *participants = [NSMutableArray arrayWithCapacity:count];
    for (uint32_t i = 0; i < count; ++i) {
        for (uint32_t j = 0; j < i; ++j)
            if (sessions[i] == sessions[j]) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        CJGuiInternalSession *ctx = CjguiLookupSession(sessions[i]);
        if (!ctx || ctx.sessionGeneration != generations[i]) return CJGUI_INTERNAL_RENDERER_INVALID_SESSION;
        CjguiInternalRendererStatus status = CjguiPreflightSessionDestroy(ctx);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
        [participants addObject:ctx];
    }
    // Logical close for the whole set precedes every synchronous AppKit
    // notification. No event loop, business callback or wait lies in between.
    for (CJGuiInternalSession *ctx in participants) ctx.destroyed = YES;
    for (uint32_t i = 0; i < count; ++i) {
        CjguiInternalRendererStatus status = CjguiDestroyCommittedSession(sessions[i], participants[i]);
        if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    }
    return CJGUI_INTERNAL_RENDERER_OK;
}

CjguiInternalRendererStatus cjgui_internal_renderer_destroy(uint64_t session) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) return CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD;
        CjguiOwnerTraceDispatchSync(session, 0, CJGUI_OWNER_PHASE_NATIVE_SESSION_DESTROY, ^{
            status = cjgui_internal_renderer_destroy(session);
        });
        return status;
    }
    CJGuiInternalSession *ctx = CjguiLookupSession(session);
    CjguiInternalRendererStatus status = CjguiPreflightSessionDestroy(ctx);
    if (status != CJGUI_INTERNAL_RENDERER_OK) return status;
    ctx.destroyed = YES;
    return CjguiDestroyCommittedSession(session, ctx);
}

#ifdef CJGUI_INTERNAL_TESTING
static id gCjguiExitCloseReentryObserver;
static uint32_t gCjguiExitCloseReentryObserved, gCjguiExitCloseReentryAllTerminal;
static uint32_t gCjguiExitCloseReentryAccepted;

CjguiInternalRendererStatus cjgui_internal_renderer_test_arm_exit_close_reentry(
    uint64_t first, uint64_t sibling, uint32_t siblingNodeIndex) {
    __block CjguiInternalRendererStatus status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        CJGuiInternalSession *a = CjguiLookupSession(first);
        CJGuiInternalSession *b = CjguiLookupSession(sibling);
        if (!a || !b || a.destroyed || b.destroyed || !a.window ||
            siblingNodeIndex >= b.composableNodes.count) return;
        if (gCjguiExitCloseReentryObserver)
            [[NSNotificationCenter defaultCenter] removeObserver:gCjguiExitCloseReentryObserver];
        gCjguiExitCloseReentryObserved = 0; gCjguiExitCloseReentryAllTerminal = 0;
        gCjguiExitCloseReentryAccepted = 0;
        gCjguiExitCloseReentryObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:NSWindowWillCloseNotification object:a.window queue:nil
            usingBlock:^(NSNotification *notification) {
                (void)notification;
                gCjguiExitCloseReentryObserved += 1;
                gCjguiExitCloseReentryAllTerminal = a.destroyed && b.destroyed;
                gCjguiExitCloseReentryAccepted = CjguiEnqueueComposableInteraction(b,
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED,
                    siblingNodeIndex, @"late", NSMakeRange(0, 0));
            }];
        status = CJGUI_INTERNAL_RENDERER_OK;
    });
    return status;
}

CjguiInternalRendererStatus cjgui_internal_renderer_test_read_exit_close_reentry(
    uint32_t *observed, uint32_t *allTerminal, uint32_t *accepted) {
    if (!observed || !allTerminal || !accepted) return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    CjguiTestHookOnMainThread(^{
        *observed = gCjguiExitCloseReentryObserved;
        *allTerminal = gCjguiExitCloseReentryAllTerminal;
        *accepted = gCjguiExitCloseReentryAccepted;
        if (gCjguiExitCloseReentryObserver) {
            [[NSNotificationCenter defaultCenter] removeObserver:gCjguiExitCloseReentryObserver];
            gCjguiExitCloseReentryObserver = nil;
        }
    });
    return CJGUI_INTERNAL_RENDERER_OK;
}
#endif

// ---- ABI: occupiedSessionCount ----

uint32_t cjgui_internal_renderer_occupied_session_count(void) {
    if (!CjguiIsMainThread()) {
        if (!gCjguiMainThreadDispatchEnabled) {
            return 0;
        }
        __block uint32_t count = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            count = cjgui_internal_renderer_occupied_session_count();
        });
        return count;
    }
    uint32_t count = 0;
    for (NSUInteger i = 0; i < kCjguiSessionCapacity; i++) {
        if (gCjguiSessionOccupied[i]) {
            count++;
        }
    }
    return count;
}

// Diagnostic collections are weak, bounded by this owned application run and
// read only inside a local pool. No owner or graph escapes as a diagnostic.
static NSHashTable *gFontDebugNodes,*gFontDebugSessions;
static pthread_mutex_t gFontDebugWeakLock=PTHREAD_MUTEX_INITIALIZER;
void CjguiFontLifetimeDebugTrack(id object,uint32_t kind){
    if(!object || !CjguiFontLifetimeDebugEnabled())return;
    @autoreleasepool {
        pthread_mutex_lock(&gFontDebugWeakLock);
        if(!gFontDebugNodes){
            NSPointerFunctionsOptions options=NSPointerFunctionsWeakMemory|NSPointerFunctionsObjectPointerPersonality;
            gFontDebugNodes=[NSHashTable hashTableWithOptions:options];gFontDebugSessions=[NSHashTable hashTableWithOptions:options];
        }
        [(kind?gFontDebugSessions:gFontDebugNodes) addObject:object];
        pthread_mutex_unlock(&gFontDebugWeakLock);
    }
}

static void CjguiFontDebugWalk(id object,NSString *role,uint64_t owner,NSUInteger depth,NSMutableSet *seen){
    if(!object || depth>6 || seen.count>=2048)return;
    NSValue *identity=[NSValue valueWithPointer:(__bridge void *)object];if([seen containsObject:identity])return;[seen addObject:identity];
    if([object isKindOfClass:CjguiFontGeneration.class]){
        fprintf(stderr,"FONT_LIFE hold role=%s owner=%llu code=%u acquires=%llu\n",role.UTF8String,(unsigned long long)owner,((CjguiFontGeneration *)object).debugCode,(unsigned long long)((CjguiFontGeneration *)object).debugAcquires);return;
    }
    if([object isKindOfClass:CJGuiInternalComposableSceneNode.class]){
        CJGuiInternalComposableSceneNode *node=object;
        if(node.baseFontLease || node.runFontLeases.count){
            fprintf(stderr,"FONT_LIFE node role=%s owner=%llu id=%lld projection=%llu\n",role.UTF8String,(unsigned long long)owner,(long long)node.node.nodeId,(unsigned long long)node.node.projectionVersion);
            CjguiFontDebugWalk(node.baseFontLease,[role stringByAppendingString:@".base"],owner,depth+1,seen);
            CjguiFontDebugWalk(node.runFontLeases,[role stringByAppendingString:@".runs"],owner,depth+1,seen);
        }return;
    }
    if([object isKindOfClass:NSArray.class] || [object isKindOfClass:NSSet.class]){
        NSUInteger count=0;for(id value in object){if(count++>=256)break;CjguiFontDebugWalk(value,role,owner,depth+1,seen);}return;
    }
    if([object isKindOfClass:NSDictionary.class]){
        NSUInteger count=0;for(id key in object){if(count++>=256)break;CjguiFontDebugWalk(object[key],role,owner,depth+1,seen);}return;
    }
    NSString *name=NSStringFromClass([object class]);
    if(![name hasPrefix:@"Cjgui"] && ![name hasPrefix:@"CJGui"])return;
    for(Class cls=[object class];cls && cls!=NSObject.class;cls=class_getSuperclass(cls)){
        unsigned count=0;objc_property_t *properties=class_copyPropertyList(cls,&count);
        for(unsigned i=0;i<count;i++){
            const char *attrs=property_getAttributes(properties[i]);
            if(!attrs || strncmp(attrs,"T@",2) || attrs[2]=='?' || (!strstr(attrs,",&") && !strstr(attrs,",C")))continue;
            NSString *key=@(property_getName(properties[i]));
            @try{CjguiFontDebugWalk([object valueForKey:key],[role stringByAppendingFormat:@".%@",key],owner,depth+1,seen);}@catch(NSException *e){}
        }free(properties);
    }
}
void CjguiFontLifetimeDebugVisit(id object,const char *role,uint64_t owner){
    if(!CjguiFontLifetimeDebugEnabled())return;
    @autoreleasepool{CjguiFontDebugWalk(object,@(role),owner,0,[NSMutableSet new]);}
}
void CjguiFontLifetimeDebugBoundary(const char *phase,uint64_t token,id retiring){
    if(!CjguiFontLifetimeDebugEnabled())return;
    if(!CjguiIsMainThread()){dispatch_sync(dispatch_get_main_queue(),^{CjguiFontLifetimeDebugBoundary(phase,token,retiring);});return;}
    @autoreleasepool{
        fprintf(stderr,"FONT_LIFE boundary=%s token=%llu\n",phase,(unsigned long long)token);
        for(NSUInteger i=0;i<kCjguiSessionCapacity;i++)if(gCjguiSessionOccupied[i]){
            CJGuiInternalSession *ctx=gCjguiSessions[i];
            fprintf(stderr,"FONT_LIFE root=session token=%llu generation=%llu destroyed=%d gpu_inflight=%lu\n",(unsigned long long)ctx.rendererSessionToken,(unsigned long long)ctx.sessionGeneration,ctx.destroyed,(unsigned long)ctx.submittedTextLedger.count);
            CjguiFontLifetimeDebugVisit(ctx,"root_session",ctx.rendererSessionToken);
        }
        if(retiring)CjguiFontLifetimeDebugVisit(retiring,"retiring_callback_scope",token);
        CjguiTextWorkVisitJobs(^(CjguiTextPreparationWorkerJob *job) {
            fprintf(stderr,"FONT_LIFE text_slot generation=%llu worker=%d consumer=%d state=%u\n",
                (unsigned long long)job.generation,job.workerLive,job.consumerLive,job.state);
            CjguiFontLifetimeDebugVisit(job.input,"root_text_slot",job.generation);
        });
        CjguiAsyncFontLifetimeDebugOwners();
        pthread_mutex_lock(&gFontDebugWeakLock);
        NSArray *nodes=gFontDebugNodes.allObjects,*sessions=gFontDebugSessions.allObjects;
        pthread_mutex_unlock(&gFontDebugWeakLock);
        fprintf(stderr,"FONT_LIFE weak_observation nodes=%lu sessions=%lu not_root_evidence=true\n",(unsigned long)nodes.count,(unsigned long)sessions.count);
        NSUInteger weakVisited=0;for(id node in nodes){if(weakVisited++>=256)break;CjguiFontLifetimeDebugVisit(node,"weak_node_not_root",0);}
        for(CJGuiInternalSession *ctx in sessions)if(ctx.destroyed)CjguiFontLifetimeDebugVisit(ctx,"weak_retired_session_not_root",ctx.rendererSessionToken);
        fprintf(stderr,"FONT_LIFE boundary_end=%s\n",phase);
    }
}
