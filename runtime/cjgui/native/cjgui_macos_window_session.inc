// AppKit window session state and delegate lifecycle.

@class CjguiContextMenuProjectedIdentity;

@interface CJGuiInternalSession : NSObject <NSWindowDelegate, CjguiMacTransferHost>
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) uint64_t testLegacyFrameResourceCheckCount;
#endif
@property(nonatomic, strong) CjguiPreparedFrameResourceProof *stagedFrameResourceProof;
// Private, opt-in resource observation; never participates in rendering.
@property(nonatomic, assign) BOOL effectObservationEnabled;
@property(nonatomic, assign) uint64_t effectObservationBarrierFrame;
@property(nonatomic, assign) uint64_t closeTraceLastNativeMask;
@property(nonatomic, assign) BOOL closeTraceHasNativeMask;
@property(nonatomic, assign) uint32_t closeTraceNativeRows;
@property(nonatomic, strong) NSApplication *app;
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, strong) CJGuiInternalMetalView *view;
// The fixed content hierarchy keeps the input/AX/IME owner (view) in place
// while a system material is enabled or cleared behind its Metal layer.
@property(nonatomic, strong) NSView *windowContentHost;
@property(nonatomic, strong) NSVisualEffectView *windowMaterialView;
@property(nonatomic, strong) NSView *windowOpaqueFallbackView;
// Modifier flags of the pointer event currently being routed; the pointer
// enqueue path copies them onto each queued intent.
@property(nonatomic, assign) int64_t pointerModifierFlags;
@property(nonatomic, strong) id<MTLDevice> device;
@property(nonatomic, strong) id<MTLCommandQueue> commandQueue;
@property(nonatomic, strong) CJGuiInternalSharedOperationOverlay *sharedOperationOverlay;
// Presentation style runs per scene node, as the encoded string the product
// sends. A node's run list belongs to the node, not to the whole scene, and
// keeping it here avoids widening the marshalled node struct with a pointer.
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *composableTextStyleRunsRaw;
// Budgeted scene work owns an unpublished graph. It never aliases the staged
// transaction, live input proxy, or H present ticket. Retiring holders remain
// charged until bounded pump work releases their last resource reference.
@property(nonatomic, strong) CjguiComposablePreparation *composablePreparation;
@property(nonatomic, strong) NSMutableArray<CjguiComposablePreparation *> *retiringComposablePreparations;
// Input holds are retired independently of a scene or drawable ticket.
@property(nonatomic, strong, readonly) CjguiTextInputTransactions *inputTransactions;
@property(nonatomic, readonly) CjguiSourceProxyPreparation *sourceProxyPreparation;
@property(nonatomic, readonly) NSArray<CjguiSourceProxyPreparation *> *retiringSourceProxyPreparations;
@property(nonatomic, strong) CJGuiInternalSharedEditingFormOverlay *sharedEditingFormOverlay;
@property(nonatomic, strong) CJGuiInternalComposableSceneOverlay *composableSceneOverlay;
@property(nonatomic, strong) CJGuiInternalDiagnosticOverlay *diagnosticOverlay;
// A scene is assembled off the currently interactive projection.  Only
// present_composable_scene promotes this staging array, so AX, hit testing and
// Metal never observe a partly-filled replacement.
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableSceneNode *> *composableNodes;
// Exact text texture generations read by each submitted command buffer. A
// focused input may replace textures on its node in place before GPU completion.
@property(nonatomic, strong) CjguiTextSubmissionLedger *submittedTextLedger;
@property(nonatomic, assign) uint64_t composableSceneVersion;
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableSceneNode *> *stagedComposableNodes;
@property(nonatomic, strong) NSMutableIndexSet *stagedComposableGeometryIndices;
// The data-transfer table is staged and promoted with the immutable scene.
// It retains only declared bounded UTF-8 values, never an owner callback,
// Cangjie pointer or AppKit pasteboard/drag object.
@property(nonatomic, strong, readonly) CjguiMacTransferOwner *transfers;
#if defined(CJGUI_INTERNAL_TESTING) || defined(CJGUI_MACOS_DIRECT_RENDERER_FIXTURE)
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableDataTransferItem *> *composableDataTransferItems;
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableDataTransferItem *> *stagedComposableDataTransferItems;
@property(nonatomic, assign) uint64_t composableDataTransferVersion;
@property(nonatomic, assign) uint64_t stagedComposableDataTransferVersion;
#else
@property(nonatomic, readonly) uint64_t composableDataTransferVersion;
#endif
// Native menu objects are rebuilt only from this scalar projection. They do
// not retain a controller or an action callback; selection re-enters the
// bounded Cangjie FIFO by stable command id.
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableCommandMenuItem *> *composableCommandMenuItems;
@property(nonatomic, assign) uint64_t composableCommandMenuVersion;
@property(nonatomic, strong) NSMutableArray<CJGuiInternalComposableCommandMenuItem *> *stagedComposableCommandMenuItems;
@property(nonatomic, assign) uint64_t stagedComposableCommandMenuVersion;
@property(nonatomic, assign) uint64_t nextCommandOriginSerial;
@property(nonatomic, assign) CjguiInternalCommandSource pumpedCommandSource;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *pumpedCommandInteraction;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *pumpedSourceCompositionCommit;
@property(nonatomic, strong) CjguiSourceCompositionCommit *sourceCompositionContinuation;
@property(nonatomic, strong) CjguiPointerPresentationEpisode *pointerPresentationEpisode;
@property(nonatomic) uint64_t sourceCompositionChoiceEpoch;
@property(nonatomic, strong) CjguiCommandTextContext *commandTextContext;
// During reversible encoding, producers still see the published A menu/scene.
@property(nonatomic, strong) NSEvent *commandPreFocusDownEvent;
@property(nonatomic, assign) uint64_t commandTraceAttemptTarget;
@property(nonatomic, assign) uint64_t commandTraceAttemptPress;
@property(nonatomic, assign) BOOL commandTraceFirstFailureRecorded;
@property(nonatomic, assign) uint8_t commandTraceResponderLossCount;
@property(nonatomic, copy) NSArray<CJGuiInternalComposableCommandMenuItem *> *publishingCommandSourceItems;
@property(nonatomic, assign) uint64_t publishingCommandSourceScene;
// Resource records, reusable textures, loader slots and queue capacity belong
// to the bounded application+Metal-device domain.  A window retains only its
// scalar completion epoch and its committed/staged node references.
@property(nonatomic, strong) CJGuiInternalComposableImageResourceDomain *composableImageDomain;
@property(nonatomic, assign) uint64_t composableImageResourceCompletionVersion;
@property(nonatomic, assign) uint32_t composableImageDecodeCount;
// Real decode starts for this window: a synchronous transfer admission and an
// asynchronous loader launch each count exactly once. This is the scalar that
// distinguishes "one legal preparation decodes once" from a re-prepare or a
// cache-evicted fallback that decodes the same bytes again.
@property(nonatomic, assign) uint64_t composableImageDecodeStartCount;
#ifdef CJGUI_INTERNAL_TESTING
// Holds launch only; it never replaces the asynchronous loader.  The probe
// uses it to prove an accepted loading scene still services real FIFO input.
@property(nonatomic, assign) BOOL testComposableImageLaunchGateHeld;
#endif
// Counts actual Cangjie-to-native node writes, not scene frames. Counted in
// normal builds and published through the bounded diagnostics snapshot; it
// never crosses the production/public ABI as anything but a scalar.
@property(nonatomic, assign) uint64_t composableSceneNodeUpdateCount;
// Real node-object work for this session, counted in normal builds so the
// bounded diagnostics snapshot can attribute a local refresh. Scalars only:
// no label, text, image or per-node record is retained by these counters.
@property(nonatomic, assign) uint64_t composableSceneCloneCount;
@property(nonatomic, assign) uint64_t composableSceneNodeAllocationCount;
@property(nonatomic, assign) uint64_t composableTextLayoutPreparationCount;
// Opt-in, fixed-size diagnostics owned by this exact native window session.
@property(nonatomic, assign) BOOL diagnosticTimingEnabled;
@property(nonatomic, assign) uint64_t positionPrepareCount;
@property(nonatomic, assign) uint64_t positionQueryCount;
@property(nonatomic, assign) uint64_t positionLineBuildCount;
@property(nonatomic, assign) uint64_t positionCacheHitCount;
@property(nonatomic, assign) uint64_t positionPrepareNanoseconds;
@property(nonatomic, assign) uint64_t positionQueryNanoseconds;
@property(nonatomic, assign) uint64_t positionLineBuildNanoseconds;
@property(nonatomic, assign) uint64_t diagnosticEncodeNanoseconds;
@property(nonatomic, assign) uint64_t diagnosticSubmitNanoseconds;
@property(nonatomic, assign) uint64_t diagnosticRasterNanoseconds;
@property(nonatomic, assign) uint64_t diagnosticUploadNanoseconds;
@property(nonatomic, assign) uint64_t diagnosticReadCount;
@property(nonatomic, assign) uint64_t diagnosticReadNanoseconds;
// High water of all retained text generations plus candidate allocations.
@property(nonatomic, assign) uint64_t composableTextCandidatePeakBytes;
#ifdef CJGUI_INTERNAL_TESTING
// Scalar submission accounting for scale probes.  These counters describe
// native object work only: the Cangjie build/layout timers and Metal submit
// progress remain separate so no nested timing sum is presented as E2E cost.
@property(nonatomic, strong) NSMutableArray<NSString *> *testCloneLabels;
@property(nonatomic, strong) NSMutableArray<NSNumber *> *testCloneLabelCounts;
@property(nonatomic, assign) uint64_t testComposableSceneConfigureMicros;
@property(nonatomic, assign) uint64_t testComposableSceneSetMicros;
@property(nonatomic, assign) uint64_t testComposableSceneCommitMicros;
@property(nonatomic, assign) uint64_t testComposableImagePathResolveMicros;
@property(nonatomic, assign) uint64_t testComposableImageCacheHitCount;
@property(nonatomic, assign) uint64_t testComposableImageAsyncLaunchCount;
@property(nonatomic, assign) uint64_t testComposableImageAsyncTotalMicros;
@property(nonatomic, assign) uint32_t testComposableImagePeakInFlight;
@property(nonatomic, assign) uint32_t testComposableImagePeakPending;
#endif
// Observability for the probe-only measurement-cache check.  It counts the
// real AppKit query, rather than layout calls, so a no-op refresh can prove it
// did not cross the native boundary again.
@property(nonatomic, assign) uint32_t composableTextMeasurementCount;
@property(nonatomic, assign) uint32_t forcedComposableMeasurementFailures;
@property(nonatomic, assign) uint32_t jointInstallTraceSerial;
#ifdef CJGUI_INTERNAL_TESTING
// Test-only one-shot failure seams for a candidate transaction.  They are
// intentionally scalar counters: probes can verify rollback without exposing
// a native scene/object through the public framework boundary.
@property(nonatomic, assign) uint32_t forcedComposableSceneNodeFailures;
@property(nonatomic, assign) uint32_t forcedComposablePresentFailures;
// A controlled pending ticket defers the actual staged commit, then lets the
// ordinary present function decide it exactly once from query_present.
@property(nonatomic, assign) uint32_t testHoldNextComposablePresent;
@property(nonatomic, assign) BOOL testHoldSelectionFinalizingOnce;
@property(nonatomic, assign) uint32_t testSelectionFinalizingHoldCount;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) uint64_t testJointArmCalls;
@property(nonatomic, assign) uint64_t testJointReceiptCalls;
@property(nonatomic, assign) uint64_t testJointActivateCalls;
@property(nonatomic, assign) uint64_t testJointGraphCalls;
#endif
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) BOOL testHoldSelectionFinalizing;
#endif
@property(nonatomic, assign) uint32_t testCaretConfirmationPendingOnce;
@property(nonatomic, assign) uint32_t testCaretConfirmationHoldCount;
@property(nonatomic, assign) BOOL testCaretBindRejectOnce;
@property(nonatomic, assign) uint64_t testPendingComposableTicket;
@property(nonatomic, assign) uint64_t testNextComposableTicket;
@property(nonatomic, assign) CjguiInternalRendererPresentReceipt testPendingComposableReceipt;
@property(nonatomic, assign) BOOL testResolvingComposableTicket;
@property(nonatomic, assign) uint64_t testComposableTicketQueryCount;
@property(nonatomic, assign) uint64_t testComposableTicketAckCount;
@property(nonatomic, assign) uint64_t testComposableTicketAcceptedCount;
@property(nonatomic, assign) uint64_t testComposableTicketRejectedCount;
@property(nonatomic, assign) uint32_t forcedComposableTextPreparationFailures;
// One-shot probe seam after at least one effect target was encoded but before
// the main scene encoder or command-buffer submission exists.
@property(nonatomic, assign) uint32_t forcedComposableMainEncoderAfterEffectsFailures;
@property(nonatomic, assign) uint32_t forcedComposableBackdropEncodeFailures;
#endif
@property(nonatomic, assign) uint64_t composableLocalAcknowledgementCount;
@property(nonatomic, assign) uint64_t stagedComposableSceneVersion;
@property(nonatomic, strong) CjguiCandidateCaretProjection *stagedCaretProjection;
@property(nonatomic, strong) CjguiCandidateModalReturn *stagedModalReturn;
@property(nonatomic, strong) CjguiCandidateModalReturn *acceptedModalReturn;
@property(nonatomic, strong) CjguiModalExitInput *modalExitInput;
@property(nonatomic, strong) CjguiModalExitInput *contextMenuHandoffReturn;
@property(nonatomic) uint64_t nextModalExitIdentity;
@property(nonatomic) uint64_t windowStateRevision;
@property(nonatomic) uint32_t fullScreenTransition,fullScreenLastFailure;
@property(nonatomic) BOOL fullScreenRequestPending,desiredFullScreen;
@property(nonatomic) uint32_t preparationFallbackTraceCount;
@property(nonatomic) uint32_t layerInputArmTraceCount;
// Retained only until this candidate commits or is superseded.
@property(nonatomic, strong) id stagedNativeTextSourcePreparation;
@property(nonatomic, strong) CjguiCandidateCaretProjection *acceptedCaretProjection;
@property(nonatomic) CjguiInternalSelectionTransferReceipt candidateSelectionReceipt;
@property(nonatomic, assign) uint64_t resizeVersion;
@property(nonatomic, assign) BOOL hasObservedGeometry;
@property(nonatomic, assign) NSSize observedPointSize;
@property(nonatomic, assign) CGSize observedDrawableSize;
@property(nonatomic, assign) CGFloat observedBackingScale;
@property(nonatomic, assign) uint64_t lastSubmittedResizeVersion;
@property(nonatomic, assign) uint64_t lastSubmittedSceneVersion;
// These are copied only by the main-thread completion observer after a real
// Metal command buffer finishes.  They never mean that an AppKit overlay drew
// or a person saw pixels.
@property(nonatomic, assign) uint64_t sessionGeneration;
// Main-thread coordinate lifetime mirror; the fixed atomic slot table is the
// cross-thread query source. Zero is sticky invalidation/overflow.
@property(nonatomic, assign) uint64_t coordinateLifetimeGeneration;
// Native-only fixed table token. It is never exported through the public
// Cangjie component API; resource-domain subscriptions retain this scalar
// together with `sessionGeneration` to reject slot reuse.
@property(nonatomic, assign) uint64_t rendererSessionToken;
@property(nonatomic, strong) NSSavePanel *fileChoicePanel; // Main-thread only.
@property(nonatomic, assign) uint64_t observedMetalCompletionFrameIndex;
@property(nonatomic, assign) uint64_t observedMetalFailureFrameIndex;
@property(nonatomic, assign) int64_t observedMetalGpuDurationMicros;
// Newest candidate/interaction drawable lease consumed by a submitted frame.
// Its matching Ready drawable carries a presented handler that records the
// terminal here, so Cangjie can coalesce follow-up animation paints only until
// the first frame is actually displayed. Main-thread owned.
@property(nonatomic, assign) uint64_t firstFramePresentationRequest;
@property(nonatomic, assign) uint32_t firstFramePresentationTerminal;
// Published only after command-buffer commit. These scalars describe the
// newest exact effect submission; an older GPU callback cannot overwrite it.
@property(nonatomic, assign) uint64_t effectSubmittedSceneVersion;
@property(nonatomic, assign) uint64_t effectSubmittedFrameIndex;
@property(nonatomic, assign) uint32_t effectRequestedRadiusPoints;
@property(nonatomic, assign) uint32_t effectMode;
@property(nonatomic, assign) uint32_t effectFallbackReason;
@property(nonatomic, assign) uint32_t effectCompletion;
@property(nonatomic, assign) uint64_t stagedWindowBackgroundVersion;
@property(nonatomic, assign) uint64_t stagedWindowBackgroundRequestRevision;
@property(nonatomic, assign) uint32_t stagedWindowBackgroundMode;
@property(nonatomic, assign) uint32_t stagedWindowBackgroundColorScheme;
@property(nonatomic, assign) BOOL hasStagedWindowBackground;
@property(nonatomic, assign) uint64_t windowBackgroundAcceptedSceneVersion;
@property(nonatomic, assign) uint64_t windowBackgroundRequestRevision;
@property(nonatomic, assign) uint64_t windowBackgroundEnvironmentRevision;
@property(nonatomic, assign) uint64_t windowBackgroundObservationRevision;
@property(nonatomic, assign) uint32_t windowBackgroundRequestedMode;
@property(nonatomic, assign) uint32_t windowBackgroundColorScheme;
@property(nonatomic, assign) uint32_t windowBackgroundBackend;
@property(nonatomic, assign) uint32_t windowBackgroundActualMode;
@property(nonatomic, assign) uint32_t windowBackgroundFallbackReason;
@property(nonatomic, assign) uint32_t windowBackgroundCompletion;
@property(nonatomic, assign) uint64_t windowBackgroundSubmittedFrameIndex;
@property(nonatomic, assign) uint64_t windowBackgroundSubmittedRequestRevision;
@property(nonatomic, assign) BOOL windowBackgroundReduceTransparency;
@property(nonatomic, assign) BOOL windowBackgroundWindowActive;
@property(nonatomic, assign) BOOL windowBackgroundHostAppliedSystem;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) uint32_t forcedWindowMaterialPrepareFailures;
@property(nonatomic, assign) uint32_t forcedWindowMaterialHostApplyFailures;
@property(nonatomic, assign) BOOL testWindowBackgroundEnvironmentOverrideEnabled;
@property(nonatomic, assign) BOOL testWindowBackgroundReduceTransparency;
#endif
@property(nonatomic, assign) BOOL closeRequested;
@property(nonatomic, assign) BOOL destroyed;
@property(nonatomic, readonly, strong) CjguiInteractionQueue *pendingInteractions;
// E private ordinary-range provenance. All fields below are main-thread
// owned; the C ABI dispatches to main and never waits on a Cangjie owner lock.
@property(nonatomic, strong) CjguiInstalledRangeState *installedRangeCandidate;
@property(nonatomic, strong) CjguiInstalledRangeState *installedRangeProvisional;
@property(nonatomic, strong) CjguiInstalledRangeState *installedRangeBasis;
@property(nonatomic, strong) CjguiResidentTextSource *residentTextSource;
@property(nonatomic, strong) CjguiInstalledRangeState *installedRangeRecoveryBlock;
@property(nonatomic, strong) CjguiInstalledRangeState *sourceHandoffCandidate;
@property(nonatomic, strong) CjguiInstalledRangeState *sourceHandoffProvisional;
@property(nonatomic, strong) CjguiInstalledRangeState *sourceHandoffCommitted;
@property(nonatomic, strong) CjguiInstalledRangeState *sourceHandoffRollbackBasis;
@property(nonatomic, assign) BOOL sourceHandoffInputBlocked;
@property(nonatomic, assign) uint64_t ownedTextSourceNodeId;
@property(nonatomic, assign) int64_t ownedTextSourceResourceId;
@property(nonatomic, assign) BOOL ownedTextClipboardEnabled;
@property(nonatomic, assign) uint64_t nextOwnedTextClipboardEventId;
@property(nonatomic, assign) uint32_t ownedTextSourceNodeKind;
@property(nonatomic, strong) CjguiInstalledRangeIntentState *installedRangeReservation;
@property(nonatomic, readonly) CjguiDeferredTextDraft *deferredTextDraft;
@property(nonatomic, assign) uint64_t installedWholeChoiceSequence;
@property(nonatomic, assign) uint64_t installedWholeChoiceNonce;
@property(nonatomic, assign) uint64_t installedWholeChoicePrevious;
@property(nonatomic, assign) uint64_t installedWholeChoiceRevision;
@property(nonatomic, strong) CjguiInstalledRangeIntentState *pumpedInstalledRangeIntent;
@property(nonatomic, strong) CjguiInstalledRangeIntentState *claimedInstalledRangeIntent;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *pumpedInstalledRangeInteraction;
@property(nonatomic, strong) CjguiSelectionTransferCapsule *selectionTransferCapsule;
@property(nonatomic, copy) NSString *caretAssociationTraceSignature;
@property(nonatomic, assign) uint32_t caretAssociationTraceCount;
@property(nonatomic, strong) CjguiSelectionTransferBSpare *selectionBSpare;
@property(nonatomic, assign) uint64_t selectionTransferId;
// The accepted A-to-B input receipt may precede the owner's whole-scene
// declaration. Keep the last coherent frame until the publisher has returned
// and a tagged full candidate is accepted. This belongs to the session, not
// the short-lived recovery capsule; it never blocks input or owner settlement.
@property(nonatomic, assign) uint64_t selectionPaintTransferId;
@property(nonatomic, assign) uint64_t selectionPaintSessionGeneration;
@property(nonatomic, assign) uint64_t selectionPaintWindowToken;
@property(nonatomic, assign) uint64_t selectionPaintBindingEpoch;
@property(nonatomic, assign) uint64_t selectionPaintProxyGeneration;
@property(nonatomic, assign) uint64_t selectionPaintNativeRevision;
@property(nonatomic, assign) uint64_t selectionPaintInstalledScene;
@property(nonatomic, assign) int64_t selectionPaintOwnerVersion;
@property(nonatomic, assign) int64_t selectionPaintOwnerRevision;
// Last exact installed B receipt, kept independently of the paint obligation
// (which is cleared after present) so a candidate-scoped capture offer can
// bind to the actual selection installation rather than an inferred mirror.
@property(nonatomic, assign) uint64_t selectionReceiptTransferId;
@property(nonatomic, assign) uint64_t selectionReceiptSceneVersion;
@property(nonatomic, assign) uint64_t selectionReceiptBindingEpoch;
@property(nonatomic, assign) uint64_t retiredSelectionReceiptTransferId;
@property(nonatomic, assign) uint64_t selectionReceiptProxyGeneration;
@property(nonatomic, assign) uint64_t selectionReceiptNativeRevision;
@property(nonatomic, assign) int64_t selectionReceiptOwnerVersion;
@property(nonatomic, assign) int64_t selectionReceiptOwnerRevision;
@property(nonatomic, assign) uint64_t selectionReceiptFocusNodeId;
@property(nonatomic, assign) int64_t selectionReceiptFocusResourceId;
@property(nonatomic, assign) uint32_t selectionReceiptFocusNodeKind;
@property(nonatomic, copy) NSString *selectionReceiptFocusSemanticId;
@property(nonatomic, copy) NSString *selectionReceiptFocusSemanticBindingKey;
@property(nonatomic, assign) int64_t selectionReceiptFocusSemanticIncarnation;
@property(nonatomic, assign) uint64_t selectionPaintStagedScene;
@property(nonatomic, assign) uint64_t selectionPaintPublishingScene;
@property(nonatomic, assign) BOOL composableScenePublishInProgress;
// One accepted cross-node selection transfer retained only as scalar trace
// identity until its first matching encoded frame. These fields allocate no
// observer or per-frame history and are cleared with the native session.
@property(nonatomic, assign) uint64_t selectionTraceTransferId;
@property(nonatomic, assign) uint64_t selectionTraceSessionGeneration;
@property(nonatomic, assign) uint64_t selectionTraceOwnerTurn;
@property(nonatomic, assign) uint64_t selectionTraceSceneVersion;
@property(nonatomic, assign) uint64_t selectionTraceBindingEpoch;
@property(nonatomic, assign) uint64_t selectionTraceNodeId;
@property(nonatomic, assign) int64_t selectionTraceResourceId;
@property(nonatomic, assign) uint64_t selectionTraceProjectionVersion;
@property(nonatomic, assign) uint64_t selectionTraceProxyGeneration;
@property(nonatomic, assign) uint64_t selectionTraceSelectionRevision;
@property(nonatomic, assign) uint32_t selectionTraceStart16;
@property(nonatomic, assign) uint32_t selectionTraceEnd16;
@property(nonatomic, assign) BOOL selectionTraceDrawEncoded;
// Diagnostic deduplication only; it never authorizes selection or publication.
@property(nonatomic, assign) uint64_t surfaceTraceSceneVersion;
@property(nonatomic, assign) uint64_t surfaceTraceProxyGeneration;
@property(nonatomic, assign) uint64_t surfaceTraceSelectionRevision;
@property(nonatomic, assign) uint64_t installedRangeProxyGeneration;
@property(nonatomic, assign) uint64_t installedRangeNextSequence;
@property(nonatomic, assign) uint64_t installedRangeLocalTailSequence;
@property(nonatomic, assign) uint64_t installedRangeObservedAckSequence;
@property(nonatomic, assign) int64_t installedRangeObservedAckVersion;
@property(nonatomic, assign) uint64_t installedRangeBytesUsed;
@property(nonatomic, assign) uint64_t installedRangeBytesReserved;
@property(nonatomic, assign) uint32_t installedRangeSlotsReserved;
@property(nonatomic, assign) CjguiInternalRendererPointerEventGeometry pumpedPointerGeometry;
@property(nonatomic, assign) CjguiMacPointerPresentationEvent pumpedPointerPresentation;
@property(nonatomic, assign) CjguiInternalActivationPrefix pumpedActivationPrefix;
@property(nonatomic, assign) uint64_t nextActivationPairNonce;
@property(nonatomic, assign) uint64_t physicalProducerNonce;
@property(nonatomic, assign) uint32_t physicalProducerDepth;
@property(nonatomic, assign) BOOL physicalProducerContaminated;
@property(nonatomic, assign) uint64_t inputDequeueSerial;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *physicalProducerTerminal;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *testActivationPairSecond;
@property(nonatomic, assign) CjguiInternalActivationPrefix testActivationPairFrozenPrefix;
@property(nonatomic, assign) BOOL testActivationPairReleased;
@property(nonatomic, assign) uint64_t testActivationPairHoldHits;
@property(nonatomic, assign) uint64_t testActivationPairSecondDequeues;
@property(nonatomic, assign) uint64_t testActivationPairRefreshDecision;
@property(nonatomic, assign) uint64_t testActivationPairTicketRequest;
#endif
@property(nonatomic, copy) NSString *pumpedFormText;
@property(nonatomic, copy) NSData *pumpedFormTextUtf8;
@property(nonatomic, assign) uint64_t nextPointerGestureEpoch;
@property(nonatomic, assign) uint64_t lastPointerStreamBindingEpoch;
@property(nonatomic, assign) uint64_t activePointerStreamBindingEpoch;
@property(nonatomic, assign) uint64_t nextPointerStreamSequence;
@property(nonatomic, assign) uint64_t lastVerticalInputSequence;
@property(nonatomic, strong) CjguiCaretInputBranch *caretInputBranch;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *activeCaretNavigation;
// One terminal producer fact, consumed by the same managed input identity.
@property(nonatomic, assign) uint64_t retiredCaretGeneration;
@property(nonatomic, assign) uint64_t retiredCaretSequence;
@property(nonatomic, assign) uint64_t retiredCaretPrevious;
@property(nonatomic, assign) BOOL retiredCaretOwnerApplied;

@property(nonatomic, strong) CjguiOwnerSelectionHandoff *ownerSelectionHandoff;
@property(nonatomic, assign) uint64_t nextOwnerSelectionHandoff;
@property(nonatomic, assign) BOOL materializingAfterCaretInput;
@property(nonatomic, strong) CjguiCaretInputBranch *materializingAfterCaretBranch;
@property(nonatomic, assign) uint64_t retainedAfterCaretInputBytes;
@property(nonatomic, strong) CjguiOriginalCommandKey *interpretingOriginalCommandKey;
@property(nonatomic, strong) CjguiPointerTerminalCustody *pointerTerminalCustody;
@property(nonatomic, strong) CjguiPointerTerminalCustody *pointerPreFocusDownCustody;
@property(nonatomic, strong) CjguiPointerSelectionDispatchProof *pointerSelectionDispatch;
@property(nonatomic, strong) CjguiPointerSelectionDispatchProof *selectionReceiptPointerDispatch;
@property(nonatomic, strong) CJGuiInternalQueuedInteraction *pumpedPointerInteraction;
@property(nonatomic) uint64_t nextPointerSelectionDispatch;

@property(nonatomic, strong) id materializationInvocation;
@property(nonatomic, strong) id callbackProductionInvocation;
@property(nonatomic, strong) NSMutableArray<CjguiAfterCaretTextInput *> *rejectedAfterCaretInputs;
// Confirmed Cangjie copies keep their payload charge/slot until explicit
// consume, discard, or handoff to a consumer-owned document draft holder.
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *exportedCaretRecoveryBytes;
@property(nonatomic, assign) uint64_t nextCaretRecoveryId;
@property(nonatomic, assign) BOOL pendingInputQueueFullNotice;
#ifdef CJGUI_INTERNAL_TESTING
@property(nonatomic, assign) BOOL testDrawablePixelPending;
@property(nonatomic, assign) BOOL testDrawablePixelCompleted;
@property(nonatomic, assign) double testDrawablePixelX;
@property(nonatomic, assign) double testDrawablePixelY;
@property(nonatomic, assign) uint8_t testDrawablePixelBlue;
@property(nonatomic, assign) uint8_t testDrawablePixelGreen;
@property(nonatomic, assign) uint8_t testDrawablePixelRed;
@property(nonatomic, assign) uint8_t testDrawablePixelAlpha;
@property(nonatomic, assign) uint64_t testComposableInputMutationMicros;
@property(nonatomic, assign) uint64_t testComposableTextDelegateMicros;
@property(nonatomic, assign) uint64_t testComposableSelectionDelegateMicros;
@property(nonatomic, assign) uint64_t testComposableEventEnqueueMicros;
@property(nonatomic, assign) uint64_t testComposableAccessibilityMicros;
@property(nonatomic, assign) uint32_t testComposableMaxPendingInteractionCount;
@property(nonatomic, assign) uint64_t testComposableAccessibilityNotificationCount;
@property(nonatomic, assign) uint32_t testComposableLastEnqueuedKind;
@property(nonatomic, assign) uint64_t testComposableLastEnqueuedNodeId;
@property(nonatomic, assign) uint64_t testComposableLastEnqueuedProjectionVersion;
@property(nonatomic, assign) uint32_t testComposableLastPumpedKind;
@property(nonatomic, assign) uint64_t testComposableLastPumpedNodeId;
@property(nonatomic, assign) uint64_t testComposableLastPumpedProjectionVersion;
// A TESTING-only independent producer posts B while A is inside active text
// preparation. Delivery still enters the ordinary native FIFO on AppKit main;
// these timestamps distinguish producer readiness, post and native admission.
@property(nonatomic, assign) uint64_t testMidworkEpoch;
@property(nonatomic, assign) BOOL testMidworkArmed;
@property(nonatomic, assign) uint64_t testMidworkTargetSession;
@property(nonatomic, assign) uint32_t testMidworkTargetIndex;
@property(nonatomic, assign) uint32_t testMidworkEventKind;
@property(nonatomic, copy) NSString *testMidworkText;
@property(nonatomic, assign) uint32_t testMidworkDelayMicros;
@property(nonatomic, assign) uint64_t testMidworkAStartMicros;
@property(nonatomic, assign) uint64_t testMidworkAEndMicros;
@property(nonatomic, assign) uint64_t testMidworkProducerReadyMicros;
@property(nonatomic, assign) uint64_t testMidworkProducerPostMicros;
@property(nonatomic, assign) uint64_t testMidworkNativeEnqueueMicros;
@property(nonatomic, assign) int32_t testMidworkEnqueueStatus;
@property(nonatomic, assign) BOOL testSubmitGateArmed;
@property(nonatomic, assign) uint32_t testSubmitGateHoldMicros;
// Last eight exact Metal submissions. Test-only scalar facts are retained
// separately from mutable view nodes and cannot extend a GPU resource lease.
@property(nonatomic, strong) NSMutableArray<NSValue *> *testSubmissionTimelines;
// Data-transfer test observability counts only values that the ordinary
// destination/copy callbacks copied. It never points into a Cangjie owner or
// retains an AppKit dragging object.
@property(nonatomic, assign) uint64_t testDataTransferReadCount;
@property(nonatomic, assign) uint64_t testDataTransferReadBytes;
@property(nonatomic, assign) uint64_t testDataTransferReadPeakBytes;
@property(nonatomic, assign) uint64_t testDataTransferParseCount;
@property(nonatomic, assign) uint64_t testDataTransferParseBytes;
@property(nonatomic, assign) uint64_t testDataTransferParsePeakBytes;
@property(nonatomic, assign) uint64_t testDataTransferSourceWriteCount;
@property(nonatomic, assign) uint64_t testDataTransferSourceWriteBytes;
@property(nonatomic, assign) uint64_t testDataTransferSourceWritePeakBytes;
@property(nonatomic, assign) uint64_t testDataTransferSourcePeakBytes;
@property(nonatomic, assign) uint64_t testDataTransferAcceptedPeakBytes;
@property(nonatomic, assign) uint64_t testDataTransferCandidatePeakBytes;
@property(nonatomic, assign) uint32_t testDataTransferFifoPeakEvents;
@property(nonatomic, assign) uint64_t testDataTransferFifoPeakBytes;
// A retained AX element is test-only evidence for stale-object rejection.
// It remains an Objective-C object inside the native test binary; no handle
// can cross the Cangjie framework boundary.
@property(nonatomic, strong) id testCapturedComposableAccessibilityAction;
#endif
// Opt-in: a text edit is additionally delivered as an explicit delta
// (replaced UTF-16 range + inserted string). Off by default so the existing
// TEXT_CHANGED consumers keep exactly their previous traffic.
@property(nonatomic, assign) BOOL rangeTextEditDeltaDeliveryEnabled;
// Window-owned text session declaration (kind 52 gate). Only the one node the
// window last declared may have its composition phases delivered as
// TEXT_COMPOSITION; every other node keeps the ordinary text events. The
// binding epoch is echoed on each phase so a queued intent from before a
// rebind is refused by the window instead of editing the new session.
@property(nonatomic, assign) BOOL ownedTextSessionEnabled;
@property(nonatomic, assign) uint64_t ownedTextSessionNodeId;
@property(nonatomic, assign) int64_t ownedTextSessionResourceId;
@property(nonatomic, assign) uint32_t ownedTextSessionNodeKind;
@property(nonatomic, assign) uint64_t ownedTextSessionBindingEpoch;
// Accepted Cangjie context layer guard. A secondary focus/selection change
// cannot happen for an outside click: the overlay queues DISMISS_LAYER and
// returns before routing that physical down into the underlying scene.
@property(nonatomic, assign) BOOL composableContextMenuGuardEnabled;
@property(nonatomic, copy) NSDictionary<NSNumber *, CjguiContextMenuProjectedIdentity *> *composableContextMenuReturnRows;
@property(nonatomic, strong) CjguiContextMenuProjectedIdentity *composableContextMenuGuardLayerIdentity;
@property(nonatomic, assign) uint64_t composableContextMenuGuardSourceTransfer;
@property(nonatomic, assign) uint64_t composableContextMenuGuardSceneVersion;
@property(nonatomic, assign) uint64_t composableContextMenuGuardLayerScope;
@property(nonatomic, assign) uint64_t composableContextMenuGuardRequestId;
@property(nonatomic, assign) uint64_t composableContextMenuGuardLayerNodeId;
@property(nonatomic, assign) int64_t composableContextMenuGuardResourceId;
@property(nonatomic, assign) uint32_t composableContextMenuGuardNodeKind;
@property(nonatomic, assign) NSRect composableContextMenuGuardBounds;
// Monotonic per-session composition identity. When a RESET is observed after
// the session was bound, the window must clear this through the setter.
@property(nonatomic, assign) uint64_t nextCompositionId;
@end

static void CjguiTraceWindowInputGeometry(CJGuiInternalSession *session, const char *phase, NSEvent *event);
static void CjguiPublishWindowBackgroundSnapshot(CJGuiInternalSession *session);
static void CjguiPublishViewportSnapshot(CJGuiInternalSession *session);
static void CjguiFrameCadenceWindowEvent(CJGuiInternalSession *session, uint64_t reason);
static void CjguiPublishDiagnosticScalarSnapshot(CJGuiInternalSession *session);
static void CjguiFillDiagnosticDisplayProgress(CJGuiInternalSession *ctx,
    CjguiInternalRendererComposableDisplayProgress *outProgress);
static void CjguiPublishWorkloadAttemptCounts(CJGuiInternalSession *session);
static void CjguiClearWorkloadAttemptCounts(NSUInteger index, uint64_t expectedGeneration);

static void CjguiPublishAcceptedCaretValue(CJGuiInternalSession *ctx);
static void CjguiInvalidateAcceptedCaretValue(uint64_t session);
static void CjguiTraceAcceptedCaretInstalledLink(CJGuiInternalSession *ctx, uint64_t frame);

static void CjguiCancelOriginalCommandKeys(CJGuiInternalSession *ctx,
    CjguiCommandTextContext *command,const char *reason);
@implementation CJGuiInternalSession

@synthesize composableSceneNodeUpdateCount = _composableSceneNodeUpdateCount;
@synthesize composableSceneCloneCount = _composableSceneCloneCount;
@synthesize composableSceneNodeAllocationCount = _composableSceneNodeAllocationCount;
@synthesize composableTextLayoutPreparationCount = _composableTextLayoutPreparationCount;
@synthesize composableImageDecodeStartCount = _composableImageDecodeStartCount;

// Every existing work point uses these properties. Publish at the mutation,
// including rejected/private preparations and image work between redraws.
- (void)setComposableSceneNodeUpdateCount:(uint64_t)value {
    _composableSceneNodeUpdateCount = value; CjguiPublishWorkloadAttemptCounts(self);
}
- (void)setComposableSceneCloneCount:(uint64_t)value {
    _composableSceneCloneCount = value; CjguiPublishWorkloadAttemptCounts(self);
}
- (void)setComposableSceneNodeAllocationCount:(uint64_t)value {
    _composableSceneNodeAllocationCount = value; CjguiPublishWorkloadAttemptCounts(self);
}
- (void)setComposableTextLayoutPreparationCount:(uint64_t)value {
    _composableTextLayoutPreparationCount = value; CjguiPublishWorkloadAttemptCounts(self);
}
- (void)setComposableImageDecodeStartCount:(uint64_t)value {
    _composableImageDecodeStartCount = value; CjguiPublishWorkloadAttemptCounts(self);
}

- (CjguiSourceProxyPreparation *)sourceProxyPreparation {
    return self.inputTransactions.sourceProxyPreparation;
}

- (NSArray<CjguiSourceProxyPreparation *> *)retiringSourceProxyPreparations {
    return self.inputTransactions.retiringSourceProxyPreparations;
}

- (uint64_t)composableDataTransferVersion { return self.transfers.acceptedVersion; }

- (BOOL)stagedNodeMatchesTransfer:(const CjguiInternalRendererComposableDataTransferItem *)item {
    return CjguiComposableStagedNodeMatchesDataTransferItem(self, item);
}
- (BOOL)canRetainTransferBytes:(NSUInteger)bytes format:(NSString *)format {
    return CjguiTransferQueueCanRetainForFormat(bytes, format);
}
- (BOOL)appendFrozenTransfer:(CJGuiInternalQueuedInteraction *)interaction {
    if (self.destroyed || CjguiPendingInteractionOccupancy(self) >= kCjguiPendingInteractionCapacity) return NO;
    [self.pendingInteractions addObject:interaction];
    return YES;
}
- (void)noteTransferWork { CjguiOwnerPumpTicketNoteWork(self); }

#if defined(CJGUI_INTERNAL_TESTING) || defined(CJGUI_MACOS_DIRECT_RENDERER_FIXTURE)
- (NSMutableArray<CJGuiInternalComposableDataTransferItem *> *)composableDataTransferItems {
    return self.transfers.testAcceptedItems;
}
- (void)setComposableDataTransferItems:(NSMutableArray<CJGuiInternalComposableDataTransferItem *> *)items {
    self.transfers.testAcceptedItems = items;
}
- (NSMutableArray<CJGuiInternalComposableDataTransferItem *> *)stagedComposableDataTransferItems {
    return self.transfers.testStagedItems;
}
- (void)setStagedComposableDataTransferItems:(NSMutableArray<CJGuiInternalComposableDataTransferItem *> *)items {
    self.transfers.testStagedItems = items;
}
- (void)setComposableDataTransferVersion:(uint64_t)version { self.transfers.testAcceptedVersion = version; }
- (uint64_t)stagedComposableDataTransferVersion { return self.transfers.testStagedVersion; }
- (void)setStagedComposableDataTransferVersion:(uint64_t)version { self.transfers.testStagedVersion = version; }
#endif

- (BOOL)pendingInputQueueFullNotice { return self.pendingInteractions.fullNoticePending; }
- (void)setPendingInputQueueFullNotice:(BOOL)pending { self.pendingInteractions.fullNoticePending = pending; }

- (CjguiDeferredTextDraft *)deferredTextDraft {
    return self.inputTransactions.openingDraft;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _inputTransactions = [CjguiTextInputTransactions new];
    _pendingInteractions = [CjguiInteractionQueue new];
    self.installedRangeObservedAckVersion = -1;
    _transfers = [[CjguiMacTransferOwner alloc] initWithHost:self];
    self.rangeTextEditDeltaDeliveryEnabled = NO;
    self.ownedTextSessionEnabled = NO;
    self.ownedTextSessionNodeId = 0;
    self.ownedTextSessionResourceId = -1;
    self.ownedTextSessionNodeKind = 0;
    self.ownedTextSessionBindingEpoch = 0;
    self.composableContextMenuGuardEnabled = NO;
    self.composableContextMenuGuardSceneVersion = 0;
    self.composableContextMenuGuardLayerScope = 0;
    self.composableContextMenuGuardRequestId = 0;
    self.composableContextMenuGuardLayerNodeId = 0;
    self.composableContextMenuGuardResourceId = -1;
    self.composableContextMenuGuardNodeKind = 0;
    self.composableContextMenuGuardBounds = NSZeroRect;
    self.nextCompositionId = 0;
    self.composableNodes = [NSMutableArray array];
    self.stagedComposableNodes = [NSMutableArray array];
    self.stagedComposableGeometryIndices = [NSMutableIndexSet indexSet];
    self.composableCommandMenuItems = [NSMutableArray array];
    self.stagedComposableCommandMenuItems = [NSMutableArray array];
    self.pumpedFormText = @"";
    self.pumpedFormTextUtf8 = [NSData dataWithBytes:"" length:1];
    self.observedMetalGpuDurationMicros = -1;
    self.diagnosticTimingEnabled = NO;
    self.positionPrepareCount = 0;
    self.positionQueryCount = 0;
    self.positionLineBuildCount = 0;
    self.positionCacheHitCount = 0;
    self.positionPrepareNanoseconds = 0;
    self.positionQueryNanoseconds = 0;
    self.positionLineBuildNanoseconds = 0;
    self.diagnosticEncodeNanoseconds = 0;
    self.diagnosticSubmitNanoseconds = 0;
    self.diagnosticRasterNanoseconds = 0;
    self.diagnosticUploadNanoseconds = 0;
    self.diagnosticReadCount = 0;
    self.diagnosticReadNanoseconds = 0;
    return self;
}

- (BOOL)windowShouldClose:(id)sender {
    (void)sender;
    if (self.closeRequested) return YES;
    (void)CjguiEnqueueInteraction(self, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COLLECTION_CLOSE,
                                  0, @"", 0, 0);
    NSLog(@"cjgui: user close deferred to collection domain");
    return NO;
}

- (void)noteWindowSystemStateChange {
    CjguiFrameCadenceWindowEvent(self,1);
    if(self.windowStateRevision<UINT64_MAX)self.windowStateRevision++;
    CjguiPublishViewportSnapshot(self);
    if(self.composableSceneOverlay)
        (void)CjguiEnqueueComposableInteraction(self,CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_RESIZED,
            0,@"window_state",NSMakeRange(0,0));
    CjguiOwnerPumpTicketNoteWork(self);
}
- (void)windowWillEnterFullScreen:(NSNotification *)notification {
    if(notification.object!=self.window || self.destroyed)return;
    self.fullScreenTransition=1;self.fullScreenLastFailure=0;[self noteWindowSystemStateChange];
}
- (void)windowWillExitFullScreen:(NSNotification *)notification {
    if(notification.object!=self.window || self.destroyed)return;
    self.fullScreenTransition=2;self.fullScreenLastFailure=0;[self noteWindowSystemStateChange];
}
- (void)windowDidEnterFullScreen:(NSNotification *)notification {
    if(notification.object!=self.window || self.destroyed)return;
    self.fullScreenTransition=0;self.fullScreenRequestPending=NO;
    [self windowGeometryDidChange];[self noteWindowSystemStateChange];
}
- (void)windowDidExitFullScreen:(NSNotification *)notification {
    if(notification.object!=self.window || self.destroyed)return;
    self.fullScreenTransition=0;self.fullScreenRequestPending=NO;
    [self windowGeometryDidChange];[self noteWindowSystemStateChange];
}
- (void)windowDidFailToEnterFullScreen:(NSWindow *)window {
    if(window!=self.window || self.destroyed)return;
    self.fullScreenTransition=0;self.fullScreenRequestPending=NO;self.fullScreenLastFailure=1;
    [self noteWindowSystemStateChange];
}
- (void)windowDidFailToExitFullScreen:(NSWindow *)window {
    if(window!=self.window || self.destroyed)return;
    self.fullScreenTransition=0;self.fullScreenRequestPending=NO;self.fullScreenLastFailure=2;
    [self noteWindowSystemStateChange];
}
- (void)windowDidMiniaturize:(NSNotification *)notification {
    if(notification.object==self.window && !self.destroyed)[self noteWindowSystemStateChange];
}
- (void)windowDidDeminiaturize:(NSNotification *)notification {
    if(notification.object==self.window && !self.destroyed) {
        [self windowGeometryDidChange];[self noteWindowSystemStateChange];
    }
}
- (void)windowWillClose:(NSNotification *)notification {
    (void)notification;
    CjguiRetireFileChoice(self);
    id overlay = self.composableSceneOverlay;
    if (overlay && [overlay respondsToSelector:@selector(stopCaretBlink)]) {
        [overlay performSelector:@selector(stopCaretBlink)];
    }
    if (overlay && [overlay respondsToSelector:@selector(stopAcceptedScenePresent)]) {
        [overlay performSelector:@selector(stopAcceptedScenePresent)];
    }
    if (!self.closeRequested) {
        self.closeRequested = YES;
        CjguiOwnerPumpTicketNoteWork(self);
        NSLog(@"cjgui: close requested: window");
    }
    if (self.rendererSessionToken > 0 && self.rendererSessionToken <= kCjguiSessionCapacity) {
        CjguiClearWindowBackgroundSnapshotForSlot((NSUInteger)(self.rendererSessionToken - 1),
            self.sessionGeneration);
        CjguiClearViewportSnapshotForSlot((NSUInteger)(self.rendererSessionToken - 1),
            self.sessionGeneration);
    }
    NSLog(@"cjgui: window will close");
    CjguiRebuildComposableCommandMenuForKeyWindow();
    cjgui_internal_renderer_owner_notify_work();
}

- (void)windowDidBecomeKey:(NSNotification *)notification {
    (void)notification;
    CjguiFrameCadenceWindowEvent(self,2);
    self.windowBackgroundWindowActive = self.window.isKeyWindow && self.app.isActive;
    self.windowBackgroundEnvironmentRevision += 1;
    self.windowBackgroundObservationRevision += 1;
    CjguiPublishWindowBackgroundSnapshot(self);
    CjguiRebuildComposableCommandMenuForKeyWindow();
    if (getenv("CJGUI_TRACE_POINTER_FOCUS_LOSS")) {
        static uint32_t focusLifecycleCount = 0;
        if (focusLifecycleCount < 64) {
            focusLifecycleCount += 1;
            fprintf(stderr, "CJGUI_POINTER_FOCUS_LIFECYCLE mono_ns=%llu phase=window_become_key "
                "session=%llu key_window=%d app_active=%d window=%ld key_window_number=%ld "
                "main_window_number=%ld pressed_mouse_buttons=%llu\n",
                (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
                (unsigned long long)self.rendererSessionToken, self.window.isKeyWindow ? 1 : 0,
                self.app.isActive ? 1 : 0, (long)self.window.windowNumber,
                (long)self.app.keyWindow.windowNumber, (long)self.app.mainWindow.windowNumber,
                (unsigned long long)NSEvent.pressedMouseButtons);
        }
    }
    CjguiPublishAcceptedCaretValue(self);
    id overlay = self.composableSceneOverlay;
    if (overlay && [overlay respondsToSelector:@selector(resetCaretBlink)]) {
        [overlay performSelector:@selector(resetCaretBlink)];
    }
    CjguiOwnerPumpTicketNoteWork(self);
}

- (void)windowDidResignKey:(NSNotification *)notification {
    (void)notification;
    CjguiFrameCadenceWindowEvent(self,3);
    CjguiDetachDeferredTextDraft(self);
    CjguiInvalidateAcceptedCaretValue(self.rendererSessionToken);
    CjguiCancelOriginalCommandKeys(self,nil,"window_resigned_key");
    self.windowBackgroundWindowActive = NO;
    self.windowBackgroundEnvironmentRevision += 1;
    self.windowBackgroundObservationRevision += 1;
    CjguiPublishWindowBackgroundSnapshot(self);
    id overlay = self.composableSceneOverlay;
    if (overlay && [overlay respondsToSelector:@selector(stopCaretBlink)]) {
        [overlay performSelector:@selector(stopCaretBlink)];
    }
    if (overlay && [overlay respondsToSelector:@selector(cancelPointerCaptureForPlatformLoss)]) {
        if ([overlay respondsToSelector:@selector(tracePointerCaptureCancellation:)])
            [overlay performSelector:@selector(tracePointerCaptureCancellation:) withObject:@"window_resign"];
        [overlay performSelector:@selector(cancelPointerCaptureForPlatformLoss)];
    }
    CjguiOwnerPumpTicketNoteWork(self);
}

- (void)windowBackgroundEnvironmentDidChange:(NSNotification *)notification {
    CjguiFrameCadenceWindowEvent(self,9);
    (void)notification;
    BOOL reduce = CjguiWindowReduceTransparency(self);
    BOOL active = self.window.isKeyWindow && self.app.isActive;
    if (reduce != self.windowBackgroundReduceTransparency || active != self.windowBackgroundWindowActive) {
        self.windowBackgroundReduceTransparency = reduce;
        self.windowBackgroundWindowActive = active;
        self.windowBackgroundEnvironmentRevision += 1;
        self.windowBackgroundObservationRevision += 1;
    }
    if (reduce && self.windowBackgroundHostAppliedSystem) {
        self.windowMaterialView.hidden = YES;
        self.windowOpaqueFallbackView.hidden = NO;
        self.windowBackgroundHostAppliedSystem = NO;
        self.windowBackgroundActualMode = 2;
        self.windowBackgroundFallbackReason = 2;
        self.windowBackgroundObservationRevision += 1;
    }
    if ([notification.name isEqualToString:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification]) {
        uint64_t previous = atomic_load_explicit(&gCjguiObservedReduceMotionFact, memory_order_relaxed);
        uint64_t next = (((previous >> 1) + 1) << 1) |
            (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 1u : 0u);
        atomic_store_explicit(&gCjguiObservedReduceMotionFact, next, memory_order_release);
    }
    CjguiPublishWindowBackgroundSnapshot(self);
    CjguiOwnerPumpTicketNoteWork(self);
}

// App-level hide/unhide does not resize or move the window; without an explicit
// republish the owner pump stays asleep and late frames keep running while the
// window is off screen. Republish the viewport fact and wake the owner once.
- (void)applicationVisibilityDidChange:(NSNotification *)notification {
    (void)notification;
    CjguiFrameCadenceWindowEvent(self,10);
    CjguiPublishViewportSnapshot(self);
    CjguiOwnerPumpTicketNoteWork(self);
    __weak CJGuiInternalSession *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(250 * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        CJGuiInternalSession *strongSelf = weakSelf;
        if (!strongSelf || strongSelf.destroyed) return;
        CjguiPublishViewportSnapshot(strongSelf);
        CjguiOwnerPumpTicketNoteWork(strongSelf);
    });
}

- (void)windowDidResize:(NSNotification *)notification {
    (void)notification;
    CjguiBumpCoordinateLifetimeForSession(self);
    CjguiTraceWindowInputGeometry(self, "resize", NSApp.currentEvent);
    [self windowGeometryDidChange];
}

- (void)windowDidMove:(NSNotification *)notification {
    if(notification.object!=self.window) return;
    CjguiFrameCadenceWindowEvent(self,4);
    CjguiBumpCoordinateLifetimeForSession(self);
}

- (void)windowDidChangeOcclusionState:(NSNotification *)notification {
    if(notification.object==self.window) CjguiFrameCadenceWindowEvent(self,5);
}
- (void)windowDidChangeScreen:(NSNotification *)notification {
    if(notification.object==self.window) CjguiFrameCadenceWindowEvent(self,6);
}
- (void)windowDidBecomeMain:(NSNotification *)notification {
    if(notification.object==self.window) CjguiFrameCadenceWindowEvent(self,7);
}
- (void)windowDidResignMain:(NSNotification *)notification {
    if(notification.object==self.window) CjguiFrameCadenceWindowEvent(self,8);
}

- (void)windowWillStartLiveResize:(NSNotification *)notification {
    (void)notification;
    CjguiTraceWindowInputGeometry(self, "live_begin", NSApp.currentEvent);
}

- (void)windowDidEndLiveResize:(NSNotification *)notification {
    (void)notification;
    CjguiTraceWindowInputGeometry(self, "live_end", NSApp.currentEvent);
}

- (void)windowDidChangeBackingProperties:(NSNotification *)notification {
    if (notification.object != self.window) return;
    CjguiBumpCoordinateLifetimeForSession(self);
    [self windowGeometryDidChange];
}

- (void)windowGeometryDidChange {
    [self.view updateDrawableSize];
    NSSize points = self.view.bounds.size;
    CGSize pixels = self.view.metalLayer.drawableSize;
    CGFloat scale = [self.view currentBackingScale];
    if (self.hasObservedGeometry && NSEqualSizes(self.observedPointSize, points) &&
        CGSizeEqualToSize(self.observedDrawableSize, pixels) && self.observedBackingScale == scale) return;
    self.hasObservedGeometry = YES;
    self.observedPointSize = points;
    self.observedDrawableSize = pixels;
    self.observedBackingScale = scale;
    self.resizeVersion += 1;
    CjguiPublishViewportSnapshot(self);
    if (self.composableSceneOverlay) {
        (void)CjguiEnqueueComposableInteraction(self, CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_RESIZED,
                                                0, @"", NSMakeRange(0, 0));
    }
}

@end
