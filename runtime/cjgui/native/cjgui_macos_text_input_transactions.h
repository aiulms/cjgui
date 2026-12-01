#pragma once

#import "cjgui_macos_native_private.h"
#import "cjgui_internal_renderer.h"

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>

@class CjguiCaretInputSnapshot;
@class CjguiPreparedTextNodeLayout;
@class CjguiComposablePreparation;
@class CJGuiInternalComposableInputHost;
@class CJGuiInternalComposableSceneNode;
@class CJGuiInternalComposableSceneOverlay;

@interface CjguiDeferredTextDraft : NSObject
@property(nonatomic, readonly, strong) NSTextView *editor;
@property(nonatomic, readonly, weak) CJGuiInternalComposableInputHost *host;
@property(nonatomic, readonly, strong) CjguiCaretInputSnapshot *origin;
@property(nonatomic, readonly, strong) CjguiCaretInputSnapshot *successor;
@property(nonatomic, readonly, assign) uint64_t identity;
@property(nonatomic, readonly, assign) uint64_t handoffIdentity;
@property(nonatomic, readonly, assign) int64_t ownerSelectionRevision;
@property(nonatomic, readonly, assign) int64_t anchorByte;
@property(nonatomic, readonly, assign) int64_t focusByte;
@property(nonatomic, readonly, assign) BOOL detached;
@property(nonatomic, readonly, assign) BOOL full;
- (void)bindAuthorizedHandoff:(uint64_t)handoff
    origin:(CjguiCaretInputSnapshot *)origin anchor:(int64_t)anchor focus:(int64_t)focus;
- (void)recordAuthorizedSuccessor:(CjguiCaretInputSnapshot *)successor;
@end

@interface CjguiSourceProxyPreparation : NSObject
@property(nonatomic, assign) uint64_t sessionGeneration;
@property(nonatomic, assign) uint64_t bindingEpoch;
@property(nonatomic, assign) uint64_t requestId;
@property(nonatomic, assign) uint64_t sceneVersion;
@property(nonatomic, assign) NSSize viewport;
@property(nonatomic, assign) CGFloat scale;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *acceptedTarget;
@property(nonatomic, strong) CJGuiInternalComposableSceneNode *target;
@property(nonatomic, strong) CJGuiInternalComposableSceneOverlay *overlay;
@property(nonatomic, copy) NSString *runs;
@property(nonatomic, assign) NSRange wanted;
@property(nonatomic, strong) NSTextView *originalProxy;
@property(nonatomic, strong) NSAttributedString *originalBody;
@property(nonatomic, strong) NSArray<NSDictionary *> *originalTemporaryRuns;
@property(nonatomic, strong) NSDictionary *originalTypingAttributes;
@property(nonatomic, strong) id originalSourceCredential;
@property(nonatomic, weak) NSResponder *originalResponder;
@property(nonatomic, assign) NSRange originalSelection;
@property(nonatomic, assign) uint64_t originalBodyGeneration;
@property(nonatomic, assign) uint64_t originalAttributedGeneration;
@property(nonatomic, assign) uint64_t originalLocalEditGeneration;
@property(nonatomic, assign) uint64_t originalLocalEditSettledGeneration;
@property(nonatomic, assign) NSUInteger phase;
@property(nonatomic, assign) NSUInteger characterCursor;
@property(nonatomic, assign) NSUInteger tileCursor;
@property(nonatomic, assign) BOOL ready;
@property(nonatomic, strong) NSString *key;
@property(nonatomic, assign) NSRect coverage;
@property(nonatomic, strong) NSArray<NSValue *> *tiles;
@property(nonatomic, strong) NSMutableArray<id<MTLTexture>> *textures;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *painter;
@property(nonatomic, strong) CjguiPreparedTextNodeLayout *sourceLayout;
@property(nonatomic, strong) id sourceCredential;
@property(nonatomic, strong) CjguiComposablePreparation *workerAdmission;
@property(nonatomic, assign) uint64_t plannedBytes;
@property(nonatomic, assign) uint64_t producedBytes;
@end

// Main-thread, per-session holds for input transactions. The installed
// receipt, first responder, TextKit attachment, and owner FIFO stay with
// their current owners. The renderer passes already-admitted transition facts.
__attribute__((visibility("hidden")))
@interface CjguiTextInputTransactions : NSObject
@property(nonatomic, readonly) CjguiDeferredTextDraft *openingDraft;
@property(nonatomic, readonly) BOOL canOpenDraft;
- (CjguiDeferredTextDraft *)openAuthorizedDraftForHost:(CJGuiInternalComposableInputHost *)host
    origin:(CjguiCaretInputSnapshot *)origin ownerSelectionRevision:(int64_t)revision;
- (BOOL)detachOpeningDraft;
- (void)releaseOpeningDraft:(CjguiDeferredTextDraft *)draft;

@property(nonatomic, readonly) CjguiSourceProxyPreparation *sourceProxyPreparation;
@property(nonatomic, readonly) NSArray<CjguiSourceProxyPreparation *> *retiringSourceProxyPreparations;
@property(nonatomic, readonly) BOOL canPrepareSourceProxy;
- (void)rememberSourceProxyPreparation:(CjguiSourceProxyPreparation *)preparation;
- (void)retireSourceProxyPreparation:(CjguiSourceProxyPreparation *)preparation;
- (void)releaseNextRetiredSourceProxyResource;
- (void)releaseAllSourceProxyPreparations;
@end

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiDeferredDraftAccepts(CjguiDeferredTextDraft *draft, id value, NSRange range);
CJGUI_MACOS_NATIVE_PRIVATE CjguiInternalRendererStatus CjguiCopyDeferredDraftState(
    CjguiDeferredTextDraft *draft, uint64_t *metadata, uint8_t *text, uint32_t capacity);
