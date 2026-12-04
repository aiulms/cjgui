#pragma once

#import "cjgui_macos_presented_scene.h"

#import "cjgui_internal_renderer.h"
#import <Foundation/Foundation.h>

enum { kCjguiPendingInteractionCapacity = 64 };

@class CjguiOriginalCommandKey, CjguiCaretInputSnapshot, CjguiCommandTextContext;
@class CjguiCaretInputBranch, CjguiAfterCaretTextInput, CjguiSourceCompositionCommit;
@class CjguiOwnerSelectionHandoff, CJGuiInternalTransferDeliveryIdentity, CjguiInstalledRangeIntentState;

@interface CJGuiInternalQueuedInteraction : NSObject
@property(nonatomic, assign) CjguiMacPointerPresentationEvent pointerPresentationEvent;
@property(nonatomic, assign) CjguiInternalCommandSource commandSource;
@property(nonatomic, assign) uint64_t originalHistoryDeclarationToken;
@property(nonatomic, assign) uint64_t commandFocusScope;
@property(nonatomic, assign) BOOL commandSourceWasKeyWindow;
@property(nonatomic, strong) CjguiCaretInputSnapshot *commandCaretSource;
@property(nonatomic, strong) CjguiCommandTextContext *commandTextContext;
@property(nonatomic, assign) CjguiInternalActivationPrefix activationPrefix;
@property(nonatomic, assign) uint64_t physicalProducerNonce;
@property(nonatomic, assign) uint32_t textNotificationPair;
@property(nonatomic, assign) CjguiInternalInputTrace inputTrace;
@property(nonatomic, assign) uint32_t kind;
@property(nonatomic, assign) uint32_t recordIndex;
@property(nonatomic, assign) uint32_t selectionStart;
@property(nonatomic, assign) uint32_t selectionEnd;
@property(nonatomic, assign) uint64_t nodeId;
@property(nonatomic, assign) uint64_t projectionVersion;
@property(nonatomic, assign) int64_t resourceId;
@property(nonatomic, assign) uint32_t nodeKind;
@property(nonatomic, assign) int64_t pointerX;
@property(nonatomic, assign) int64_t pointerY;
// Pointer coordinate lifetime frozen at the exact private FIFO enqueue. These
// values are sideband provenance, never part of the public Event POD.
@property(nonatomic, assign) uint64_t coordinateSessionGeneration;
@property(nonatomic, assign) uint64_t coordinateEpoch;
// Private legacy pointer FIFO coverage. bindingEpoch reuses the actual overlay
// gesture epoch; the sequence range records only accepted pointer enqueues.
@property(nonatomic, assign) uint64_t pointerStreamSessionGeneration;
@property(nonatomic, assign) uint64_t pointerStreamBindingEpoch;
@property(nonatomic, assign) uint64_t pointerStreamFirstSequence;
@property(nonatomic, assign) uint64_t pointerStreamLastSequence;
@property(nonatomic, assign) uint64_t pointerStreamPreviousSequence;
@property(nonatomic, assign) uint32_t pointerStreamPhase;
// Native physical Up/Down input chain. Assigned only by the real keyDown
// producer after the exact NAVIGATE interaction entered the bounded FIFO.
@property(nonatomic, assign) uint64_t inputSessionGeneration;
@property(nonatomic, assign) uint64_t inputSequence;
@property(nonatomic, assign) uint64_t inputPreviousSequence;
@property(nonatomic, strong) CjguiCaretInputBranch *caretInputBranch;
@property(nonatomic, strong) CjguiAfterCaretTextInput *afterCaretTextInput;
@property(nonatomic, strong) CjguiOriginalCommandKey *originalCommandKey;
@property(nonatomic, strong) id inputProductionInvocation;
@property(nonatomic, strong) CjguiSourceCompositionCommit *sourceCompositionCommit;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *ownerHandoff;
@property(nonatomic, strong) CjguiCaretInputSnapshot *caretInputOrigin;
@property(nonatomic, strong) CjguiCaretInputSnapshot *residentCaretSource;
@property(nonatomic, strong) CjguiCaretInputSnapshot *residentProjectionResult;
// Immutable owner edit result bound to this physical relative command.
@property(nonatomic, assign) uint64_t originalOwnerHandoffIdentity;
@property(nonatomic, assign) uint64_t ownerCommandReservedBytes;
@property(nonatomic, strong) CjguiCaretInputSnapshot *ownerCommandAdmissionSource;
@property(nonatomic, assign) BOOL caretEditApplied;
@property(nonatomic, assign) int64_t caretEditBeforeVersion;
@property(nonatomic, assign) int64_t caretEditAfterVersion;
// Frozen only by this command's real committed transfer. It bridges installed
// B to the common owner ACK; neither prefix result nor sequence settles early.
@property(nonatomic, strong) CjguiCaretInputSnapshot *caretInstalledResult;
@property(nonatomic, assign) uint64_t caretInputOriginalSceneVersion;
@property(nonatomic, assign) uint64_t caretInputOriginalNodeId;
@property(nonatomic, assign) int64_t caretInputOriginalResourceId;
@property(nonatomic, assign) uint32_t caretInputOriginalNodeKind;
@property(nonatomic, assign) BOOL hasPrecisePointer;
@property(nonatomic, assign) double precisePointerX;
@property(nonatomic, assign) double precisePointerY;
@property(nonatomic, assign) double pointerTranslateX;
@property(nonatomic, assign) double pointerTranslateY;
@property(nonatomic, assign) int64_t modifierFlags;
@property(nonatomic, copy) NSString *formText;
@property(nonatomic, copy) NSData *dataTransferBytes;
@property(nonatomic, copy) NSString *dataTransferFormat;
@property(nonatomic, copy) NSString *dataTransferSourceKind;
@property(nonatomic, copy) NSString *dataTransferSourceIdentity;
@property(nonatomic, assign) int64_t dataTransferSourceId;
@property(nonatomic, assign) uint64_t dataTransferEventId;
@property(nonatomic, strong) CJGuiInternalTransferDeliveryIdentity *transferDeliveryIdentity;
@property(nonatomic, assign) int64_t expectedOwnerVersion;
// Kind-52 composition record. Zero/-1 for every other kind so a consumer that
// does not know this kind still reads a valid interaction.
@property(nonatomic, assign) uint32_t compositionPhase;
@property(nonatomic, assign) int64_t replacementStart16;
@property(nonatomic, assign) int64_t replacementLength16;
@property(nonatomic, assign) int64_t markedStart16;
@property(nonatomic, assign) int64_t markedLength16;
@property(nonatomic, assign) uint64_t compositionId;
@property(nonatomic, assign) uint64_t bindingEpoch;
@property(nonatomic, strong) CjguiInstalledRangeIntentState *installedRangeIntent;
@property(nonatomic, assign) BOOL installedRangeOwnedInvalid;
@property(nonatomic, assign) BOOL installedSourcePointerSelection;
@property(nonatomic, assign) uint64_t installedRangeNonce;
- (instancetype)initWithKind:(uint32_t)kind recordIndex:(uint32_t)recordIndex
              selectionStart:(uint32_t)selectionStart selectionEnd:(uint32_t)selectionEnd
                    formText:(NSString *)formText nodeId:(uint64_t)nodeId
           projectionVersion:(uint64_t)projectionVersion resourceId:(int64_t)resourceId
                     nodeKind:(uint32_t)nodeKind;
@end

typedef struct {
    uint64_t nodeId;
    uint64_t projectionVersion;
    int64_t resourceId;
    uint32_t nodeKind;
} CjguiInteractionIdentity;

// Main-thread FIFO. The originating transaction owns reservations outside the
// FIFO and supplies their count when it asks the queue to admit new input.
__attribute__((visibility("hidden")))
@interface CjguiInteractionQueue : NSObject <NSFastEnumeration, NSCopying>
@property(nonatomic, readonly) NSUInteger count;
@property(nonatomic, readonly) CJGuiInternalQueuedInteraction *firstObject;
@property(nonatomic, readonly) CJGuiInternalQueuedInteraction *lastObject;
@property(nonatomic, readonly) NSEnumerator<CJGuiInternalQueuedInteraction *> *reverseObjectEnumerator;
@property(nonatomic) BOOL fullNoticePending;

- (NSUInteger)occupancyIncludingReservedSlots:(NSUInteger)reservedSlots;
- (BOOL)enqueueFormKind:(uint32_t)kind recordIndex:(uint32_t)recordIndex text:(NSString *)text
         selectionStart:(uint32_t)selectionStart selectionEnd:(uint32_t)selectionEnd
          reservedSlots:(NSUInteger)reservedSlots;
- (CJGuiInternalQueuedInteraction *)coalesceTextKind:(uint32_t)kind recordIndex:(uint32_t)recordIndex
    identity:(CjguiInteractionIdentity)identity invocation:(id)invocation text:(NSString *)text selection:(NSRange)selection;
- (NSArray<CJGuiInternalQueuedInteraction *> *)promoteProducedForInvocation:(id)invocation;

- (CJGuiInternalQueuedInteraction *)objectAtIndexedSubscript:(NSUInteger)index;
- (NSUInteger)indexOfObjectIdenticalTo:(CJGuiInternalQueuedInteraction *)interaction;
// These inserts consume space validated by their host transaction. Several
// terminal/cancel paths intentionally spend a previously reserved slot.
- (void)addObject:(CJGuiInternalQueuedInteraction *)interaction;
- (void)insertObject:(CJGuiInternalQueuedInteraction *)interaction atIndex:(NSUInteger)index;
- (void)removeObjectAtIndex:(NSUInteger)index;
- (void)removeLastObject;
- (void)removeObject:(CJGuiInternalQueuedInteraction *)interaction;
- (void)removeObjectIdenticalTo:(CJGuiInternalQueuedInteraction *)interaction;
- (void)removeAllObjects;
#ifdef CJGUI_INTERNAL_TESTING
- (void)exchangeObjectAtIndex:(NSUInteger)first withObjectAtIndex:(NSUInteger)second;
#endif
@end
