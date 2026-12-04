#pragma once

#import "cjgui_internal_renderer.h"

#import <AppKit/AppKit.h>

// Native record classes for the renderer sidecar. The declarations below
// moved here unchanged from cjgui_internal_renderer.m; their empty
// @implementation blocks live in cjgui_macos_renderer_records.m. Each record
// owns only copied scalars and existing owners, so this module carries no
// behaviour and no new state.

// Owners referenced only through properties, declared before their record.
@class CJGuiInternalComposableInputHost;
@class CJGuiInternalComposableInputProxy;
@class CJGuiInternalComposableSceneNode;
@class CJGuiInternalComposableSceneOverlay;
@class CJGuiInternalQueuedInteraction;
@class CJGuiInternalSession;
@class CjguiPreparedTextNodeLayout;
@class CjguiSelectionTransferBPreparation;
@class CjguiComposablePreparation;
@class CjguiCandidateCaretProjection;
@class CjguiInstalledRangeState;
@class CjguiInstalledRangeIntentState;
@class CjguiCaretInputSnapshot;
@class CjguiCaretInputBranch;
@class CjguiOwnerSelectionHandoff;
@class CjguiSourceCompositionCommit;
@class CjguiCommandTextContext;
@class CjguiOriginalCommandKey;
@class CjguiModalExitInput;
@class CjguiPointerTerminalCustody;
@class CjguiPointerPresentationEpisode;
@class CjguiPresentationCompositionSource;
@class CjguiPointerSelectionDispatchProof;
@class CJGuiInternalComposableCommandMenuItem;

// ---- 共享枚举：文本输入与键输入记录共同引用 ----
typedef NS_ENUM(uint8_t,CjguiCommandProducerDomain) {
    CjguiCommandProducerPhysicalPress = 1,
    CjguiCommandProducerActualAXPair = 2,
};

typedef NS_ENUM(uint8_t,CjguiOriginalKeyDependency) {
    CjguiOriginalKeyCommand=1,CjguiOriginalKeyPointerEnd=2,CjguiOriginalKeyModalExit=3,
    CjguiOriginalKeyOwnerEdit=4,CjguiOriginalKeySourceComposition=5,CjguiOriginalKeyPointerMove=6,
    CjguiOriginalKeyPointerPresentation=7
};

// ---- 文本输入：光标/选区来源、分支与 owner handoff ----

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

// One resident installed input source. This is custody of the existing
// proxy/basis, not an owner operation, pending selector, or another input FIFO.
@interface CjguiResidentTextSource : NSObject
@property(nonatomic, strong) CjguiCaretInputSnapshot *source;
@property(nonatomic, assign) uint64_t transferId;
@property(nonatomic, assign) uint64_t viewportNode;
@property(nonatomic, assign) int64_t viewportResource;
@property(nonatomic, assign) uint32_t viewportKind;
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

// ---- 选区传输：回滚胶囊与保留输入 ----

@interface CjguiSelectionTransferRetainedInput : NSObject
@property(nonatomic, assign) uint32_t kind; // 1=AppKit event, 2=insertText, 3=setMarkedText, 4=range edit, 5=selectAll
@property(nonatomic, strong) id payload;
@property(nonatomic, assign) NSRange selectedRange;
@property(nonatomic, assign) NSRange replacementRange;
@property(nonatomic, assign) NSRange baseSelection;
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

// ---- 命令菜单与键输入：投影项、命令来源与原始键 custody ----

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

@interface CjguiComposableMenuCommandOrigin : NSObject
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *interaction;
@property(nonatomic, strong) NSEvent *triggerEvent;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic, assign) BOOL valid;
@end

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

// ---- 指针：捕获续写、终态保管与呈现 episode ----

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

@interface CjguiPresentationCompositionSource : NSObject
@property(nonatomic, strong) CjguiCaretInputSnapshot *selection;
@property(nonatomic, weak) NSWindow *window;
@property(nonatomic, weak) CJGuiInternalComposableInputHost *host;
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

// ---- 模态：退出输入与候选返回 ----

// An original, successfully queued Escape owns only an input dependency.
// Cangjie decides whether the layer exits; the existing modal return owns
// target/selection installation. No business value or alternate queue lives here.
@interface CjguiModalExitInput : NSObject
@property(nonatomic) uint64_t identity,generation,binding,scope,request,chargedBytes,dequeueSerial;
@property(nonatomic) uint64_t inlineOwnedTransfer;
@property(nonatomic) uint64_t menuRequest,menuInitialTransfer,menuConfirmedTransfer;
@property(nonatomic) BOOL menuVisualSelection;
@property(nonatomic) int64_t menuInitialOwnerRevision;
@property(nonatomic, weak) CjguiInstalledRangeState *menuSelectionTargetBasis;
@property(nonatomic) CjguiInternalInstalledRangeCandidate menuSource;
@property(nonatomic, strong) NSData *menuSourceBody;
@property(nonatomic, strong) CjguiOwnerSelectionHandoff *menuHandoff;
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
