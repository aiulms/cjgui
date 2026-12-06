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
#ifdef CJGUI_INTERNAL_TESTING
// Projection-phase wall times (setNodesFromProjection), cumulative. Callers
// take deltas around a declared sample; they never merge with stage/commit.
@property(nonatomic, assign) uint64_t testProjectionAccessibilityMicros;
@property(nonatomic, assign) uint64_t testProjectionInputMicros;
@property(nonatomic, assign) uint64_t testProjectionRefreshMicros;
#endif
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
