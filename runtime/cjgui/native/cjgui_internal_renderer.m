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

#include "cjgui_macos_owner_handoff_and_caret.inc"

#include "cjgui_macos_installed_range_and_selection_geometry.inc"

#include "cjgui_macos_selection_transfer_capture.inc"

#include "cjgui_macos_accepted_text_visibility_and_trace.inc"

#include "cjgui_macos_selection_transfer_installation.inc"

#include "cjgui_macos_pointer_selection_dispatch.inc"

#include "cjgui_macos_window_dispatch.inc"
#include "cjgui_macos_selection_transfer_replay.inc"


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
