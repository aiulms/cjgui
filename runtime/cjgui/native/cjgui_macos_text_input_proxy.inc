// Private NSTextView adapter for native composition and range mutations.

@implementation CJGuiInternalComposableInputProxy
- (void)cut:(id)sender {
    if (CjguiRouteDeclaredCut(self.composableOverlay.session)) return;
    [super cut:sender];
}
- (void)paste:(id)sender {
    if ([self.composableOverlay tryPasteLocalImages]) return;
    if (CjguiTryOwnedTextClipboardPaste(self.composableOverlay, NSPasteboard.generalPasteboard)) return;
    CjguiOwnerFirstPasteOutcome outcome = CjguiQueueOwnerFirstPlainPaste(self.composableOverlay,
        CjguiReadPlainTextFromPasteboard(NSPasteboard.generalPasteboard));
    if (outcome == CjguiOwnerFirstPasteNotApplicable) [super paste:sender];
}
- (BOOL)readSelectionFromPasteboard:(NSPasteboard *)pasteboard {
    if (CjguiTryOwnedTextClipboardPaste(self.composableOverlay, pasteboard)) return YES;
    CjguiOwnerFirstPasteOutcome outcome = CjguiQueueOwnerFirstPlainPaste(self.composableOverlay,
        CjguiReadPlainTextFromPasteboard(pasteboard));
    if (outcome != CjguiOwnerFirstPasteNotApplicable) return outcome == CjguiOwnerFirstPasteEnqueued;
    return [super readSelectionFromPasteboard:pasteboard];
}
- (NSTextInputContext *)inputContext {
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    if (overlay.inputProxy == self && CjguiInputProxyIsFirstResponder(overlay))
        return overlay.inputHost.inputContext;
    // Only the stable host is an NSTextInputClient. AppKit also asks parked
    // candidates and retired proxies for a context while moving their views.
    // Falling back to NSTextView lazily creates a second IME client during
    // graph retirement; it must not activate/deactivate an independent context.
    return nil;
}
- (void)setSelectedRange:(NSRange)charRange affinity:(NSSelectionAffinity)affinity
          stillSelecting:(BOOL)stillSelecting {
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    CJGuiInternalSession *ctx = overlay.session;
    BOOL captureSelectionIntent = overlay && ctx && !overlay.applyingProjection &&
        !ctx.installedRangeReservation && !overlay.compositionTerminalInFlight && !self.hasMarkedText;
    [super setSelectedRange:charRange affinity:affinity stillSelecting:stillSelecting];
    if (captureSelectionIntent) {
        ctx.installedWholeChoiceNonce = 0;
        if (overlay.installedRangeSelectionRevision < UINT64_MAX)
            overlay.installedRangeSelectionRevision += 1;
    }
}

- (void)scrollRangeToVisible:(NSRange)range {
    // NSTextView normally realizes layout through the selection so it can
    // scroll its own document view. This proxy is intentionally off-canvas;
    // the composable overlay owns the visible viewport and performs explicit
    // scroll/caret geometry when needed. Letting the hidden view do that work
    // turns every long-document insertion into a whole-range realization.
    (void)range;
}
// A presentation TEXT node has no editable proxy text: NSTextView's own
// select-all would only select this off-canvas adapter's empty storage, so the
// user's visible selection never changes and the product never sees the intent
// (measured 2026-09-27: a real Command-A on the body produced no select_all
// witness). The Edit menu offers Command-A to this first responder before any
// keyDown, so the overlay's own routed action is unreachable while the proxy
// exists -- forward it there. An editable control keeps NSTextView's behaviour.
- (void)selectAll:(id)sender {
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    NSUInteger queueBefore = CjguiSelectAllTraceEnabled() ? overlay.session.pendingInteractions.count : 0;
    CjguiTraceSelectAllDecision("proxy", overlay, "selector_entered", nil, NO, NO,
                                queueBefore);
    if (CjguiSelectionTransferDeferNativeInput(overlay.session, 5, @"selectAll",
        self.selectedRange, NSMakeRange(NSNotFound, 0))) {
        CjguiTraceSelectAllDecision("proxy", overlay, "selection_transfer_deferred_input",
                                    nil, NO, NO, queueBefore);
        return;
    }
    // A presentation TEXT's actual installed source may still own this
    // responder after its accepted scene has moved on. Like a relative key,
    // retain that real receipt in the existing FIFO; selecting the adapter's
    // local text here would lose the document owner's whole-selection intent.
    CjguiCaretInputSnapshot *source=CjguiCaptureCaretInputSnapshot(overlay.session);
    CjguiOwnerSelectionHandoff *ownerH=overlay.session.ownerSelectionHandoff;
    const char *producerReason="none";
    BOOL wholeOwnerPending=ownerH.valid && !ownerH.completed &&
        CjguiOwnerHandoffProducerPhase(overlay.session,ownerH,&producerReason)!=CjguiOwnerProducerInvalid;
    if(source && (source.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        (source.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT && wholeOwnerPending))) {
        CJGuiInternalSession *session=overlay.session;
        // A real adapter/receipt can survive a semantic rebind. Its body is
        // still observable, but it no longer authorizes the old owner FIFO.
        if(source.candidate.bindingEpoch!=session.ownedTextSessionBindingEpoch) {
            CjguiTraceSelectAllDecision("proxy",overlay,"installed_source_binding_changed",nil,NO,NO,queueBefore);
            return;
        }
        if(overlay.activeNodeIndex>UINT32_MAX ||
            CjguiPendingInteractionOccupancy(session)>=kCjguiPendingInteractionCapacity) {
            session.pendingInputQueueFullNotice=YES;
            CjguiOwnerPumpTicketNoteWork(session);
            return;
        }
        uint32_t index=(uint32_t)overlay.activeNodeIndex;
        CJGuiInternalQueuedInteraction *intent=[[CJGuiInternalQueuedInteraction alloc]
            initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE recordIndex:index
            selectionStart:0 selectionEnd:0 formText:@"select_all" nodeId:source.candidate.nodeId
            projectionVersion:overlay.activeProjectionVersion resourceId:source.candidate.resourceId
            nodeKind:source.nodeKind];
        [session.pendingInteractions addObject:intent];
        CjguiOwnerPumpTicketNoteWork(session);
        CjguiStampKeyboardModifiersOnQueuedInteraction(session,intent.kind,index,NSEventModifierFlagCommand);
        CjguiTraceSelectAllDecision("proxy",overlay,"installed_presentation_source_FIFO",nil,YES,
            session.pendingInteractions.lastObject==intent,queueBefore);
        return;
    }
    if (overlay && [overlay composableActiveNodeIsPresentationText]) {
        CjguiTraceSelectAllDecision("proxy", overlay, "presentation_text_forwarded_to_overlay",
                                    nil, NO, NO, queueBefore);
        [overlay selectAll:sender];
        return;
    }
    CJGuiInternalSession *ctx = overlay.session;
    if (CjguiInstalledRangeBasisMatchesActual(ctx, overlay) &&
        !ctx.installedRangeReservation && !overlay.applyingProjection &&
        ctx.installedWholeChoiceSequence < UINT64_MAX &&
        overlay.installedRangeSelectionRevision < UINT64_MAX) {
        // Local highlighting is feedback only. Suppress its partial semantic
        // selection callback; the next exact FIFO receipt carries whole meaning.
        overlay.applyingProjection = YES;
        [super selectAll:sender];
        overlay.applyingProjection = NO;
        overlay.installedRangeSelectionRevision += 1;
        ctx.installedWholeChoiceNonce = ++ctx.installedWholeChoiceSequence;
        ctx.installedWholeChoicePrevious = ctx.installedRangeLocalTailSequence;
        ctx.installedWholeChoiceRevision = overlay.installedRangeSelectionRevision;
        CjguiTraceSelectAllDecision("proxy", overlay, "installed_range_local_whole_choice",
                                    nil, NO, NO, queueBefore);
        return;
    }
    CjguiTraceSelectAllDecision("proxy", overlay, "installed_range_basis_or_state_refused_local_choice",
                                nil, NO, NO, queueBefore);
    [super selectAll:sender];
}
- (void)setMarkedText:(id)string selectedRange:(NSRange)selectedRange replacementRange:(NSRange)replacementRange {
    CjguiEarlyKeyTrace(self.composableOverlay.session, self.keyDeliveryTraceEvent, "set_marked_text", self.hasMarkedText);
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    if (CjguiGuardButtonKeyCallback(self,string,replacementRange,3)) return;
    if (CjguiSelectionTransferDeferNativeInput(overlay.session, 3, string ?: @"",
        selectedRange, replacementRange)) return;
    if (!self.hasMarkedText && CjguiRetainAfterCaretText(self,string,replacementRange,3)) return;
    BOOL wasMarked = self.hasMarkedText;
    NSString *text = CjguiInputArgumentText(string) ?: @"";
    NSRange effectiveReplacement = CjguiResolvedPlatformReplacement(self, replacementRange);
    if (!wasMarked && CjguiSourceInstallPending(overlay.session) &&
        !CjguiPendingSourceRestoreKeepsCompositionChoice(self, effectiveReplacement) &&
        CjguiRefuseSourceSelectionInput(overlay.session, @"composition_begin")) return;
    CjguiButtonKeyInterpretation *scope=self.buttonKeyInterpretation;
    CjguiOriginalCommandKey *original=scope.completedOriginalKey;
    CJGuiInternalSession *ctx=overlay.session;
    BOOL beginsRetainedComposition=!wasMarked && text.length>0 &&
        (original.dependency==CjguiOriginalKeyPointerEnd || original.dependency==CjguiOriginalKeyPointerMove ||
         original.dependency==CjguiOriginalKeyPointerPresentation) &&
        ctx.callbackProductionInvocation && ctx.callbackProductionInvocation==ctx.materializationInvocation &&
        NSEqualRanges(effectiveReplacement,scope.source.selection) &&
        (original.dependency==CjguiOriginalKeyPointerPresentation ?
            CjguiCompletedOriginalCommandKeySourceIsCurrent(ctx,scope) :
            CjguiCompletedOriginalPointerSourceIsCurrent(ctx,original,scope.event,scope.handoff,scope.source));
    // A direct (not queued) key may begin marked text immediately after the
    // actual MOVE installation. Freeze that proof BEFORE AppKit mutates the proxy.
    CjguiPointerTerminalCustody *directTerminal=ctx.pointerTerminalCustody;
    CJGuiInternalQueuedInteraction *directMove=directTerminal.lastMove;
    CjguiPointerSelectionDispatchProof *directReceipt=ctx.selectionReceiptPointerDispatch;
    CjguiCaretInputSnapshot *directSource=nil;
    if(!wasMarked && text.length>0 && !original && !ctx.caretInputBranch &&
        directTerminal && directTerminal.window==ctx.window && directTerminal.generation==ctx.sessionGeneration &&
        !directTerminal.originalEnd && overlay.pointerCaptureActive &&
        overlay.pointerCaptureGestureEpoch==directMove.pointerStreamBindingEpoch &&
        directMove.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE &&
        directMove.pointerStreamSessionGeneration==ctx.sessionGeneration &&
        directMove.pointerStreamLastSequence==directTerminal.lastMoveSequence &&
        directTerminal.lastMoveDisposition==1 && directReceipt && directReceipt.original==directMove &&
        directReceipt.generation==ctx.sessionGeneration && directReceipt.window==ctx.window && directReceipt.actualB &&
        directMove.hasPrecisePointer &&
        directMove.coordinateEpoch && directMove.coordinateSessionGeneration==ctx.sessionGeneration &&
        NSApp.keyWindow==ctx.window && CjguiInputProxyIsFirstResponder(overlay)) {
        CjguiCaretInputSnapshot *candidate=CjguiCaptureCaretInputSnapshot(ctx);
        if(candidate && CjguiCaretSnapshotMatchesActual(ctx,candidate) &&
            CjguiOriginalCommandSnapshotsEqual(candidate,directReceipt.actualB) &&
            candidate.candidate.nodeId==directMove.nodeId && candidate.candidate.resourceId==directMove.resourceId &&
            candidate.nodeKind==directMove.nodeKind && NSEqualRanges(effectiveReplacement,candidate.selection))
            directSource=candidate;
    }
    if (!wasMarked) {
        self.compositionSourceBefore=nil;self.compositionPredecessor=nil;
        self.presentationCompositionSource=nil;
        self.compositionBaseString = self.string ?: @"";
        self.compositionBaseSelection = self.selectedRange;
    }
    // A composition that STARTS while the window owns this node is routed to the
    // window-owned session: freeze identity, id and binding epoch now so all its
    // later phases (including a terminal after focus loss) address the same
    // session even though the overlay's active identity may move on.
    if (!wasMarked && text.length > 0 && !self.compositionSessionOwned &&
        !overlay.compositionTerminalInFlight && [overlay activeNodeOwnsCompositionSession]) {
        CJGuiInternalSession *session = overlay.session;
        self.compositionSourceBasis = nil;
        if (CjguiActualSourceCanOwnComposition(session, overlay)) {
            BOOL retainedSource=original.dependency==CjguiOriginalKeySourceComposition &&
                ctx.callbackProductionInvocation && ctx.callbackProductionInvocation==ctx.materializationInvocation &&
                CjguiSourceCompositionKeyOwnsActualSource(ctx,original,scope.source);
            CjguiCaretInputSnapshot *before=retainedSource ? scope.source : CjguiCaptureCaretInputSnapshot(session);
            if ([before.body isEqualToData:session.installedRangeBasis.sourceUtf8]) {
                self.compositionSourceBasis = session.installedRangeBasis;
                if (NSEqualRanges(effectiveReplacement,before.selection)) {
                    self.compositionSourceBefore=before;
                    self.compositionSourceChoiceEpoch=session.sourceCompositionChoiceEpoch;
                    if(retainedSource)self.compositionPredecessor=original.sourceCompositionCommit;
                }
            }
        }
        session.nextCompositionId += 1;
        self.compositionSessionOwned = YES;
        self.compositionSessionId = session.nextCompositionId;
        self.compositionSessionEpoch = session.ownedTextSessionBindingEpoch;
        self.compositionSessionNodeId = overlay.activeNodeId;
        self.compositionSessionResourceId = overlay.activeNodeResourceId;
        self.compositionSessionNodeKind = overlay.activeNodeKind;
        BOOL fromPresentationKey=beginsRetainedComposition && original.dependency==CjguiOriginalKeyPointerPresentation;
        if(self.compositionSessionNodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT && self.isEditable &&
            ctx.window.isKeyWindow && (fromPresentationKey || (!original && !overlay.pointerCaptureActive))) {
            CjguiCaretInputSnapshot *before=fromPresentationKey ? scope.source : CjguiCaptureCaretInputSnapshot(ctx);
            if(before && before.nodeKind==CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
                before.candidate.nonce && before.candidate.nonce==ctx.selectionReceiptTransferId &&
                before.candidate.windowInstanceToken && before.candidate.bindingEpoch==self.compositionSessionEpoch &&
                before.acceptedVersion==ctx.selectionReceiptOwnerVersion &&
                CjguiCaretSnapshotMatchesActual(ctx,before) && NSEqualRanges(effectiveReplacement,before.selection)) {
                CjguiPresentationCompositionSource *source=[CjguiPresentationCompositionSource new];
                source.selection=before;source.window=ctx.window;source.host=overlay.inputHost;
                self.presentationCompositionSource=source;
            }
        }
    }
    if (wasMarked && text.length == 0 && self.compositionSessionOwned &&
        !overlay.compositionTerminalInFlight) {
        // The input source removed the preedit without inserting anything. On
        // the session side that is a cancellation (zero content transactions);
        // the storage callbacks inside this `super` must not become ordinary
        // text events for a node whose writer is the session.
        overlay.compositionTerminalInFlight = YES;
        CjguiBeginSourceCompositionMutation(self, effectiveReplacement);
        [super setMarkedText:string selectedRange:selectedRange replacementRange:replacementRange];
        self.compositionSourceMutation = NO;
        overlay.compositionTerminalInFlight = NO;
        (void)CjguiEmitProxyCompositionPhase(self,
            CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_CANCEL, @"", NSMakeRange(0, 0),
            NSMakeRange(NSNotFound, 0), NSMakeRange(NSNotFound, 0));
        self.compositionSessionOwned = NO;
        self.compositionSourceBasis = nil;
        self.compositionSourceBefore=nil;self.compositionPredecessor=nil;
        self.presentationCompositionSource=nil;
    } else {
        CjguiBeginSourceCompositionMutation(self, effectiveReplacement);
        [super setMarkedText:string selectedRange:selectedRange replacementRange:replacementRange];
        self.compositionSourceMutation = NO;
        if (self.hasMarkedText && text.length > 0 && self.compositionSessionOwned &&
            !overlay.compositionTerminalInFlight) {
            // Post-super marked range is the ACTUAL preedit span; the replacement
            // is the range the platform resolved before mutating.
            BOOL queued=CjguiEmitProxyCompositionPhase(self,
                CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_UPDATE, text, selectedRange,
                effectiveReplacement, self.markedRange);
            if(queued && directSource && self.hasMarkedText && !ctx.caretInputBranch &&
                ctx.pointerTerminalCustody==directTerminal && directTerminal.lastMove==directMove &&
                ctx.selectionReceiptPointerDispatch==directReceipt && directReceipt.original==directMove &&
                CjguiOriginalCommandSnapshotsEqual(directSource,directReceipt.actualB) &&
                directTerminal.lastMoveDisposition==1 && overlay.pointerCaptureActive &&
                overlay.pointerCaptureGestureEpoch==directMove.pointerStreamBindingEpoch &&
                self.compositionSessionOwned && self.compositionSessionEpoch==directSource.candidate.bindingEpoch &&
                self.compositionSessionNodeId==directSource.candidate.nodeId &&
                self.compositionSessionResourceId==directSource.candidate.resourceId &&
                self.compositionSessionNodeKind==directSource.nodeKind &&
                NSEqualRanges(self.compositionBaseSelection,directSource.selection) &&
                [[self.compositionBaseString dataUsingEncoding:NSUTF8StringEncoding] isEqualToData:directSource.body]) {
                CjguiCaretInputBranch *branch=[CjguiCaretInputBranch new];
                branch.origin=directSource;branch.result=directSource;branch.valid=YES;
                branch.settledSequence=ctx.lastVerticalInputSequence;branch.lastProducedSequence=branch.settledSequence;
                ctx.caretInputBranch=branch;
                directTerminal.markedCompositionId=self.compositionSessionId;
                directTerminal.markedSource=directSource;directTerminal.markedHost=overlay.inputHost;
                directTerminal.markedBase=self.compositionBaseString;directTerminal.markedMove=directMove;
                directTerminal.markedMoveSequence=directMove.pointerStreamLastSequence;
                directTerminal.markedFromDirectInstalledMove=YES;
                NSEvent *key=self.keyDeliveryTraceEvent;
                if(key && getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
                    "CJGUI_POINTER_MARKED_CUSTODY phase=bound id=%llu key=%u event_time=%.9f origin=installed_move\n",
                    (unsigned long long)directTerminal.markedCompositionId,key.keyCode,key.timestamp);
            }
            if (queued && beginsRetainedComposition && self.hasMarkedText) {
                CjguiPointerTerminalCustody *terminal=original.pointerTerminal;
                terminal.markedFromDirectInstalledMove=NO;
                terminal.markedCompositionId=self.compositionSessionId;
                terminal.markedSource=scope.source;
                terminal.markedHost=overlay.inputHost;
                terminal.markedBase=self.compositionBaseString;
                if(original.dependency==CjguiOriginalKeyPointerMove) {
                    terminal.markedMove=original.pointerPredecessor;
                    terminal.markedMoveSequence=original.pointerPredecessorSequence;
                }
                if(original.dependency==CjguiOriginalKeyPointerMove) {
                    // Later same-gesture MOVE/UP records retain their FIFO
                    // positions. Their following original text keys may
                    // continue only the now-real, frozen marked run.
                    for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions) {
                        if((q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_UPDATE ||
                            q.kind==CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_POINTER_END) &&
                            q.pointerStreamSessionGeneration==terminal.generation &&
                            q.pointerStreamBindingEpoch==original.pointerPredecessor.pointerStreamBindingEpoch)continue;
                        CjguiOriginalCommandKey *next=q.originalCommandKey;
                        if(!next || (next.dependency!=CjguiOriginalKeyPointerEnd && next.dependency!=CjguiOriginalKeyPointerMove) ||
                            next.pointerTerminal!=terminal ||
                            next.phase || next.refusalReason || next.declaration ||
                            (next.event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) ||
                            (next.event.type!=NSEventTypeKeyUp &&
                             (next.event.type!=NSEventTypeKeyDown || !CjguiEventCanProduceOrdinaryTextRange(next.event))))break;
                        next.dependency=CjguiOriginalKeyPointerMove;
                        next.pointerPredecessor=original.pointerPredecessor;
                        next.pointerPredecessorSequence=original.pointerPredecessorSequence;
                        next.branch=original.branch;next.originalA=original.originalA;
                        next.completedB=original.completedB;next.publicationB=original.publicationB;
                    }
                }
                if(getenv("CJGUI_KEY_ENTRY_TRACE"))fprintf(stderr,
                    "CJGUI_POINTER_MARKED_CUSTODY phase=bound id=%llu key=%u event_time=%.9f\n",
                    (unsigned long long)terminal.markedCompositionId,scope.event.keyCode,scope.event.timestamp);
            }
        } else if (!wasMarked && !self.hasMarkedText && self.compositionSessionOwned) {
            self.compositionSessionOwned = NO;
            self.compositionSourceBasis = nil;
            self.compositionSourceBefore=nil;self.compositionPredecessor=nil;
            self.presentationCompositionSource=nil;
        }
    }
    // The composition changed the storage content/attributes: invalidate the
    // derived texture through the attributed generation.
    self.composableOverlay.activeTextAttributedGeneration += 1;
#ifdef CJGUI_INTERNAL_TESTING
    self.composableOverlay.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
    [(id)self.composableOverlay refreshGpuTextForActiveInput];
}
- (void)unmarkText {
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    BOOL wasMarked = self.hasMarkedText;
    if (wasMarked && self.compositionSessionOwned) {
        // AppKit defines unmarkText as ACCEPTING the preedit as ordinary text:
        // one session commit carrying exactly the preedit that becomes normal
        // text. Its internal expansion (remove the marked range, re-insert the
        // preedit) must not emit a cancel plus an ordinary edit.
        NSRange marked = self.markedRange;
        NSString *current = self.string ?: @"";
        NSString *preedit = @"";
        if (marked.location != NSNotFound && NSMaxRange(marked) <= current.length) {
            preedit = [current substringWithRange:marked];
        }
        overlay.compositionTerminalInFlight = YES;
        CjguiBeginSourceCompositionMutation(self, marked);
        [super unmarkText];
        self.compositionSourceMutation = NO;
        overlay.compositionTerminalInFlight = NO;
        (void)CjguiEmitProxyCompositionPhase(self,
            CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT, preedit, self.selectedRange,
            marked, NSMakeRange(NSNotFound, 0));
        self.compositionSessionOwned = NO;
    } else {
        [super unmarkText];
    }
    self.compositionBaseString = nil;
    self.compositionBaseSelection = NSMakeRange(0, 0);
    self.compositionSourceBasis = nil;
    self.compositionSourceBefore=nil;self.compositionPredecessor=nil;
    self.presentationCompositionSource=nil;
    self.composableOverlay.activeTextAttributedGeneration += 1;
#ifdef CJGUI_INTERNAL_TESTING
    self.composableOverlay.testActiveTextWorkReason = CjguiInternalTextWorkReasonSelectionCaret;
#endif
    [(id)self.composableOverlay refreshGpuTextForActiveInput];
}
- (void)insertText:(id)string replacementRange:(NSRange)replacementRange {
    CjguiEarlyKeyTrace(self.composableOverlay.session, self.keyDeliveryTraceEvent, "insert_text", self.hasMarkedText);
    CJGuiInternalComposableSceneOverlay *inputOverlay = self.composableOverlay;
    if (CjguiGuardButtonKeyCallback(self,string,replacementRange,2)) return;
    if (CjguiSelectionTransferDeferNativeInput(inputOverlay.session, 2, string ?: @"",
        self.selectedRange, replacementRange)) return;
    if (!self.hasMarkedText && CjguiRetainAfterCaretText(self,string,replacementRange,2)) return;
#ifdef CJGUI_INTERNAL_TESTING
    if (!self.hasMarkedText && self.composableOverlay.testUsesBoundedInputLayout) {
        // Test-only control for the retired bounded-edit experiment. The
        // production multiline adapter keeps one wrapping/container contract
        // through super, caret geometry and its texture refresh.
        uint64_t modeStarted = CjguiMonotonicMicros();
        if (self.textContainer.maximumNumberOfLines != 1) {
            self.textContainer.maximumNumberOfLines = 1;
            self.composableOverlay.testInputCallbackTrace.modeChangeCount += 1;
        }
        if (self.textContainer.lineBreakMode != NSLineBreakByTruncatingTail) {
            self.textContainer.lineBreakMode = NSLineBreakByTruncatingTail;
            self.composableOverlay.testInputCallbackTrace.modeChangeCount += 1;
        }
        self.composableOverlay.testInputCallbackTrace.modeChangeMicros += CjguiMonotonicMicros() - modeStarted;
    }
    uint64_t superInsertStarted = CjguiMonotonicMicros();
#endif
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    BOOL wasMarked = self.hasMarkedText;
    if (wasMarked && self.compositionSessionOwned && !overlay.compositionTerminalInFlight) {
        // Inserting while marked text exists IS the platform commit. The final
        // text may legitimately be empty (the IME accepted nothing), which the
        // session must see as an explicit empty commit, not as "use the draft".
        NSString *committed = CjguiInputArgumentText(string) ?: @"";
        NSRange effectiveReplacement = CjguiResolvedPlatformReplacement(self, replacementRange);
        overlay.compositionTerminalInFlight = YES;
        CjguiBeginSourceCompositionMutation(self, effectiveReplacement);
        [super insertText:string replacementRange:replacementRange];
        self.compositionSourceMutation = NO;
        overlay.compositionTerminalInFlight = NO;
        (void)CjguiEmitProxyCompositionPhase(self,
            CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_COMMIT, committed, self.selectedRange,
            effectiveReplacement, NSMakeRange(NSNotFound, 0));
        self.compositionSessionOwned = NO;
    } else {
        [super insertText:string replacementRange:replacementRange];
    }
#ifdef CJGUI_INTERNAL_TESTING
    self.composableOverlay.testInputCallbackTrace.superInsertMicros += CjguiMonotonicMicros() - superInsertStarted;
#endif
    self.compositionBaseString = nil;
    self.compositionBaseSelection = NSMakeRange(0, 0);
    self.compositionSourceBasis = nil;
    self.compositionSourceBefore=nil;self.compositionPredecessor=nil;
    self.presentationCompositionSource=nil;
    self.composableOverlay.activeTextAttributedGeneration += 1;
#ifdef CJGUI_INTERNAL_TESTING
    self.composableOverlay.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
    [(id)self.composableOverlay refreshGpuTextForActiveInput];
}
- (void)cancelMarkedText {
    if (!self.hasMarkedText) return;
    CJGuiInternalComposableSceneOverlay *overlay = self.composableOverlay;
    BOOL sessionOwned = self.compositionSessionOwned;
    NSString *base = self.compositionBaseString ?: @"";
    NSRange selection = CjguiComposedSelection(base, self.compositionBaseSelection.location,
                                                NSMaxRange(self.compositionBaseSelection));
    // This rollback is a platform-side reset, not a human edit: nothing inside
    // it may be delivered as an ordinary text event for a session-owned node.
    overlay.compositionTerminalInFlight = YES;
    // Assigning the preserved committed adapter string avoids treating
    // `unmarkText` as cancellation: TextKit's unmark operation makes the
    // current preedit ordinary text on several input sources.
    self.string = base;
    self.selectedRange = selection;
    self.compositionBaseString = nil;
    self.compositionBaseSelection = NSMakeRange(0, 0);
    // Tell the INPUT CONTEXT the composition is gone. `unmarkText` is an ACCEPT, so a real
    // cancellation is exactly this call; without it the input source can keep a stale
    // conversion session alive after the client already dropped the preedit.
    NSTextInputContext *context = self.inputContext;
    if (context) {
        [context discardMarkedText];
        if (getenv("PHAROS_TRACE_FIRST_RECT") != NULL) {
            fprintf(stderr, "PHAROS_DISCARD_MARKED_TEXT sent=1\n");
        }
    }
    overlay.compositionTerminalInFlight = NO;
    self.compositionSessionOwned = NO;
    self.compositionSourceBasis = nil;
    self.compositionSourceBefore=nil;self.compositionPredecessor=nil;
    self.presentationCompositionSource=nil;
    if (sessionOwned) {
        // The session has to hear about a platform-side cancellation: without
        // this it would keep a live draft whose preedit no longer exists.
        (void)CjguiEmitProxyCompositionPhase(self,
            CJGUI_INTERNAL_RENDERER_TEXT_COMPOSITION_CANCEL, @"", NSMakeRange(0, 0),
            NSMakeRange(NSNotFound, 0), NSMakeRange(NSNotFound, 0));
    }
    self.composableOverlay.activeTextAttributedGeneration += 1;
#ifdef CJGUI_INTERNAL_TESTING
    self.composableOverlay.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
    [(id)self.composableOverlay refreshGpuTextForActiveInput];
}
// Required by the NSTextInputClient contract and previously MISSING entirely (the probe
// found nothing answering it). The IME asks what text the client can offer for a proposed
// range; out-of-range requests take the intersection, a request with no intersection returns
// nil, and `actualRange` describes what was actually returned.
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range
                                               actualRange:(NSRangePointer)actualRange {
    // Declared inside the proxy itself, so its own string IS the client text.
    NSString *text = self.string ?: @"";
    if (range.location == NSNotFound || text.length == 0) {
        if (actualRange) *actualRange = NSMakeRange(NSNotFound, 0);
        return nil;
    }
    NSRange clamped = NSIntersectionRange(range, NSMakeRange(0, text.length));
    if (clamped.length == 0 && range.length > 0) {
        if (actualRange) *actualRange = NSMakeRange(NSNotFound, 0);
        return nil;
    }
    if (actualRange) *actualRange = clamped;
    return [[NSAttributedString alloc] initWithString:[text substringWithRange:clamped]];
}

- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actualRange {
    BOOL answered = NO;
    NSRect rect = [self.composableOverlay candidateRectForCharacterRange:range actualRange:actualRange answered:&answered];
    if (answered) {
        // Trust the drawn layout even when the rect is empty: for a zero-length request a
        // zero-width insertion rect is the CORRECT answer, and the old NSIsEmptyRect test
        // sent exactly that case to the hidden proxy, anchoring the IME candidate window at
        // the proxy instead of the visible caret.
        //
        // AppKit expects SCREEN coordinates here. The answered rect is in the overlay's
        // flipped scene space, so convert scene -> window -> screen explicitly. Returning
        // scene coordinates would place the candidate window at an arbitrary spot (a
        // three-thousand-point error on a tall screen).
        NSWindow *window = self.composableOverlay.window;
        if (window) {
            // Convert through AppKit instead of flipping by hand. Measured with three known
            // scene rects: a manual flip using the overlay's own height produced
            // screen_y = 897 - scene_y, while the content top is 833 -- a constant 64 pt
            // error, which would put the IME candidate window 64 pt away from the caret
            // (and the error is invisible in the rect's shape, only in its position).
            NSView *content = self.composableOverlay.superview ?: self.composableOverlay;
            NSRect inContent = [self.composableOverlay convertRect:rect toView:content];
            NSRect inWindow = [content convertRect:inContent toView:nil];
            NSRect screen = [window convertRectToScreen:inWindow];
            if (getenv("PHAROS_TRACE_FIRST_RECT") != NULL) {
                NSRect overlayFrame = self.composableOverlay.frame;
                NSRect contentFrame = content.frame;
                NSRect windowFrame = window.frame;
                fprintf(stderr,
                        "PHAROS_RECT_CONVERT scene=%.1f,%.1f,%.1f,%.1f overlay=%.1f,%.1f,%.1f,%.1f "
                        "flipped=%d super=%s contentFrame=%.1f,%.1f,%.1f,%.1f windowFrame=%.1f,%.1f,%.1f,%.1f "
                        "inWindow=%.1f,%.1f screen=%.1f,%.1f\n",
                        rect.origin.x, rect.origin.y, rect.size.width, rect.size.height,
                        overlayFrame.origin.x, overlayFrame.origin.y, overlayFrame.size.width,
                        overlayFrame.size.height, self.composableOverlay.isFlipped,
                        NSStringFromClass([content class]).UTF8String,
                        contentFrame.origin.x, contentFrame.origin.y, contentFrame.size.width,
                        contentFrame.size.height, windowFrame.origin.x, windowFrame.origin.y,
                        windowFrame.size.width, windowFrame.size.height,
                        inWindow.origin.x, inWindow.origin.y, screen.origin.x, screen.origin.y);
            }
            return screen;
        }
        return rect;
    }
    if (getenv("PHAROS_TRACE_FIRST_RECT") != NULL) {
        fprintf(stderr, "PHAROS_FIRST_RECT_FALLBACK loc=%lu len=%lu (no drawn text node to answer from)\n",
                (unsigned long)range.location, (unsigned long)range.length);
    }
    return [super firstRectForCharacterRange:range actualRange:actualRange];
}
- (BOOL)handleStandardTextCommandKeyDown:(NSEvent *)event {
    if (CjguiEventIsExactCommandCharacter(event, @"a")) {
        [self selectAll:nil];
        return YES;
    }
    if (CjguiEventIsExactCommandCharacter(event, @"c")) {
        [self copy:nil];
        return YES;
    }
    if (CjguiEventIsExactCommandCharacter(event, @"x")) {
        [self cut:nil];
        return YES;
    }
    if (CjguiEventIsExactCommandCharacter(event, @"v")) {
        [self paste:nil];
        return YES;
    }
    return NO;
}
// NSTextView's keyDown ignores ordinary keys when that view is not the actual
// first responder. The stable client's input context must interpret them and
// return insert/marked/command callbacks to this graph through the host.
- (void)interpretInputEvent:(NSEvent *)event {
    (void)[self interpretInputEvent:event commandSource:nil];
}
- (BOOL)interpretInputEvent:(NSEvent *)event commandSource:(CjguiButtonKeyInterpretation *)source {
    if (source && (source.event!=event || self.buttonKeyInterpretation ||
        !CjguiButtonKeySourceIsCurrent(self.composableOverlay.session,source))) return NO;
    if (self.composableOverlay.inputProxy==self &&
        (CjguiInputProxyIsFirstResponder(self.composableOverlay) || source)) {
        CJGuiInternalComposableInputHost *interpretationHost=self.composableOverlay.inputHost;
        if (source) {self.buttonKeyInterpretation=source;interpretationHost.buttonKeyInterpretation=source;}
        BOOL wasMarked = self.hasMarkedText;
        BOOL keyDeliveryTrace = getenv("CJGUI_EARLY_KEY_TRACE") != NULL;
        NSEvent *previousTraceEvent = keyDeliveryTrace ? self.keyDeliveryTraceEvent : nil;
        if (keyDeliveryTrace) self.keyDeliveryTraceEvent = event;
        BOOL handled = NO;
        CjguiEarlyKeyTrace(self.composableOverlay.session, event, "context_before", wasMarked);
        @try {
            handled = [interpretationHost.inputContext handleEvent:event];
        } @finally {
            CjguiEarlyKeyTrace(self.composableOverlay.session, event, "context_after", handled);
            if (keyDeliveryTrace) self.keyDeliveryTraceEvent = previousTraceEvent;
            if (source && self.buttonKeyInterpretation==source) self.buttonKeyInterpretation=nil;
            if (source && interpretationHost.buttonKeyInterpretation==source) interpretationHost.buttonKeyInterpretation=nil;
        }
        if (source) fprintf(stderr,"CJGUI_BUTTON_KEY_CONTEXT id=%llu handled=%d callbacks=%u first_responder_unchanged=%d\n",
            (unsigned long long)source.handoff.identity,handled,source.callbacks,
            self.window.firstResponder==self.composableOverlay);
        if (getenv("CJGUI_KEY_ENTRY_TRACE")) {
            static _Atomic(uint64_t) gContextKeySequence = 0;
            uint64_t sequence = atomic_fetch_add_explicit(&gContextKeySequence, 1, memory_order_relaxed) + 1;
            if (sequence <= 512) fprintf(stderr,
                "CJGUI_KEY_CONTEXT seq=%llu mono_ns=%llu event_time=%.9f keyCode=%u handled=%d marked_before=%d marked_after=%d\n",
                (unsigned long long)sequence, (unsigned long long)cjgui_internal_renderer_owner_clock_ns(),
                event.timestamp, (unsigned)event.keyCode, (int)handled, (int)wasMarked, (int)self.hasMarkedText);
        }
        return handled;
    } else { [super keyDown:event]; return NO; }
}
- (void)keyDown:(NSEvent *)event {
    if (CjguiSelectionTransferDeferNativeInput(self.composableOverlay.session, 1, event,
        self.selectedRange, NSMakeRange(NSNotFound, 0))) return;
    [self.composableOverlay resumeDetachedSourceReadingForKey:event];
    if (!self.hasMarkedText && CjguiPendingOwnerCaretSource(self.composableOverlay.session) &&
        !(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption)) &&
        (event.keyCode == 51 || event.keyCode == 117 || (event.keyCode >= 123 && event.keyCode <= 126))) {
        // This host still owns A while B is being installed. Use the same
        // actual-A capture/FIFO admission as overlay delivery, before the new
        // source gate. The selector never edits the parked TextKit body.
        [self.composableOverlay keyDown:event];
        return;
    }
    if (!self.hasMarkedText &&
        (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl)) == 0 &&
        ![self.composableOverlay canRouteOwnedSourceArrowDuringInstall:event] &&
        !(CjguiEventCanProduceOrdinaryTextRange(event) &&
          CjguiInstalledRangeBasisMatchesActual(self.composableOverlay.session, self.composableOverlay)) &&
        CjguiRefuseSourceSelectionInput(self.composableOverlay.session, @"key")) return;

    // Marked text belongs to the active system input source. A framework
    // shortcut must not turn a composition/candidate operation into an
    // application action before the text service has resolved it.
    if (self.hasMarkedText) {
        if (event.keyCode == 53) [self.composableOverlay cancelActiveComposition];
        else [self interpretInputEvent:event];
        return;
    }
    if (event.keyCode == 53) {
        // Escape belongs to the current modal layer when one is present;
        // otherwise preserve NSTextView's ordinary cancellation route.
        [self.composableOverlay keyDown:event];
        return;
    }
    // Standard text shortcuts keep their responder path. Cut's responder
    // first checks for a declaration in the accepted command scope.
    if ([self handleStandardTextCommandKeyDown:event]) return;
    // AppKit does not necessarily ask its delegate about Command equivalents,
    // so pass remaining Command chords through the generic Cangjie shortcut
    // resolver. It will either resolve a declared command or do nothing; no
    // native application command table exists here.
    if (self.composableOverlay && [self.composableOverlay handleWindowCommandKeyDown:event]) return;
// B4(2026-09-26, Sol consult): with no marked text, NAVIGATION keys belong to
// the product caret when the active target is a presentation TEXT node --
// `super keyDown:` would move this adapter's own invisible selection and the
// user sees nothing. Forward so the overlay's caret-intent mapping runs.
if (self.composableOverlay && [self.composableOverlay composableActiveNodeIsPresentationText]) {
    switch (event.keyCode) {
        case 123: /* left  */ case 124: /* right */
        case 125: /* down  */ case 126: /* up    */
        case 115: /* home */ case 119: /* end   */
        case 117: /* forward delete */ case 51: /* delete */
        case 116: /* page up */ case 121: /* page down */
            [self.composableOverlay keyDown:event];
            return;
        default: break;
    }
}
[self interpretInputEvent:event];
}
@end
