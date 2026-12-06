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
#import "cjgui_macos_text_geometry.h"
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
#import "cjgui_macos_renderer_records.h"

#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_vector_geometry.m"
#import "cjgui_macos_scene_geometry.m"
#import "cjgui_macos_text_geometry.m"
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
#import "cjgui_macos_renderer_records.m"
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
#include "cjgui_macos_session_slots_and_wait_rules.inc"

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

#include "cjgui_macos_input_queue_and_trace.inc"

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

#include "cjgui_macos_pointer_enqueue_and_trace.inc"

#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_image_domain.m"
#endif
#include "cjgui_macos_image_resources.inc"

#include "cjgui_macos_data_transfer_and_scroll_probe.inc"

static NSFont *CjguiComposableFont(CJGuiInternalComposableSceneNode *node);
static NSFont *CjguiComposableFontForStyle(double requested, uint32_t fontWeight, uint32_t fontFamily);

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

#include "cjgui_macos_frame_pipelines.inc"

#include "cjgui_macos_metal_encode_and_text_tiles.inc"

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

// Accepted caret geometry is resolved by text_position_v1 below, using the
// same canonical stop records as hit and visual navigation.

#include "cjgui_macos_attributed_text_layout.inc"

#include "cjgui_macos_text_raster_preparation.inc"

#include "cjgui_macos_text_preparation_advance.inc"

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

#include "cjgui_macos_overlay_interface.inc"

#include "cjgui_macos_frame_cadence_trace.inc"

#include "cjgui_macos_drawable_acquisition.inc"
#include "cjgui_macos_drawable_resize_probe.inc"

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

#include "cjgui_macos_deferred_text_draft.inc"

#include "cjgui_macos_text_input_host.inc"

#include "cjgui_macos_source_handoff_activation.inc"

#include "cjgui_macos_original_text_command.inc"

#include "cjgui_macos_resident_caret_source.inc"

#include "cjgui_macos_owner_handoff_and_caret.inc"

#include "cjgui_macos_installed_range_and_selection_geometry.inc"
#include "cjgui_macos_owned_text_clipboard.inc"

#include "cjgui_macos_selection_transfer_capture.inc"

#include "cjgui_macos_accepted_text_visibility_and_trace.inc"

#include "cjgui_macos_selection_transfer_installation.inc"

#include "cjgui_macos_pointer_selection_dispatch.inc"

#include "cjgui_macos_window_dispatch.inc"
#include "cjgui_macos_selection_transfer_replay.inc"


@implementation CJGuiInternalComposableSceneOverlay

#include "cjgui_macos_pointer_continuation.inc"

#include "cjgui_macos_overlay_lifecycle_and_init.inc"
#include "cjgui_macos_ax_input_routing.inc"
#include "cjgui_macos_overlay_multiline_cache.inc"
#include "cjgui_macos_overlay_scene_publication.inc"
#include "cjgui_macos_overlay_hit_and_scroll.inc"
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

#include "cjgui_macos_focused_tile_and_diagnostic_overlay.inc"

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
#include "cjgui_macos_renderer_test_hooks_scene.inc"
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

#include "cjgui_macos_app_delegates.inc"

#include "cjgui_macos_command_menu.inc"
#include "cjgui_macos_session_creation_and_controls.inc"
#include "cjgui_macos_frame_submission.inc"

#include "cjgui_macos_command_menu_commit.inc"

#import "cjgui_macos_preparation_packet.h"
#ifndef CJGUI_MACOS_SEPARATE_NATIVE_MODULES
#import "cjgui_macos_preparation_packet.m"
#endif
#include "cjgui_macos_scene_preparation.inc"

#include "cjgui_macos_scene_staging.inc"
#include "cjgui_macos_source_proxy_installation.inc"
#include "cjgui_macos_selection_restore_and_proxy_recovery.inc"
#include "cjgui_macos_scene_commit.inc"
#include "cjgui_macos_diagnostics_and_scene_queries.inc"
// Private FIFO seam for the queued-wheel/accepted-scene boundary. This does
// not synthesize a platform event or change the production Node/Event ABI.
#ifdef CJGUI_INTERNAL_TESTING
#include "cjgui_macos_renderer_test_hooks_input.inc"
#endif

#include "cjgui_macos_text_line_geometry_and_caret_publish.inc"

#include "cjgui_macos_accepted_text_decoration.inc"

#include "cjgui_macos_text_position_queries.inc"
#include "cjgui_macos_styled_text_runs_and_measurement.inc"

#include "cjgui_macos_renderer_testing.inc"

#include "cjgui_macos_shared_operation_abi.inc"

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
#include "cjgui_macos_session_teardown_and_exit.inc"
