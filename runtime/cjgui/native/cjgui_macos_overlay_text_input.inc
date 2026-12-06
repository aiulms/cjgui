// Native keyboard, TextKit delegate, and accepted text input routing.

- (BOOL)textView:(NSTextView *)textView shouldChangeTextInRange:(NSRange)affectedCharRange
 replacementString:(NSString *)replacementString {
    if (getenv("CJGUI_EARLY_KEY_TRACE") && [self.inputProxy isKindOfClass:[CJGuiInternalComposableInputProxy class]])
        CjguiEarlyKeyTrace(self.session, ((CJGuiInternalComposableInputProxy *)self.inputProxy).keyDeliveryTraceEvent, "should_change", 0);
    if (getenv("CJGUI_INSTALLED_RANGE_TRACE")) {
        fprintf(stderr, "CJGUI_SHOULD_CHANGE entry isProxy=%d applying=%d transfer=%llu reservation=%d basis=%d "
            "range=%lu:%lu text=%s\n", (textView==self.inputProxy)?1:0, self.applyingProjection?1:0,
            (unsigned long long)self.session.selectionTransferId,
            self.session.installedRangeReservation?1:0, self.session.installedRangeBasis?1:0,
            (unsigned long)affectedCharRange.location, (unsigned long)affectedCharRange.length,
            (replacementString ?: @"").UTF8String ?: "");
        fflush(stderr);
    }
    if (textView == self.inputProxy && !self.applyingProjection &&
        CjguiAcceptedTextWriteIsReadOnly(self.session)) return NO;
    CJGuiInternalComposableInputProxy *proxy = (CJGuiInternalComposableInputProxy *)self.inputProxy;
    if (textView == proxy && proxy.compositionSourceMutation && !self.applyingProjection) {
        NSRange admitted = proxy.compositionSourceMutationRange;
        // TextKit can set marked state before it calls the delegate. The
        // authenticated composition already owns this replacement, so it
        // must not be reserved a second time as a regular source edit.
        return CjguiSourceCompositionMatchesActual(proxy) &&
            affectedCharRange.location >= admitted.location &&
            affectedCharRange.location <= NSMaxRange(admitted) &&
            affectedCharRange.length <= NSMaxRange(admitted) - affectedCharRange.location;
    }
    if (textView == self.inputProxy && !self.applyingProjection &&
        CjguiSelectionTransferDeferNativeInput(self.session, 4, replacementString ?: @"",
            affectedCharRange, affectedCharRange)) return NO;
    CjguiInstalledRangeState *basis = self.session.installedRangeBasis;
    BOOL basisScope = textView == self.inputProxy &&
        CjguiInstalledRangeScopeMatchesCurrent(self.session, self, basis);
    BOOL recoveryScope = textView == self.inputProxy &&
        CjguiInstalledRangeScopeMatchesCurrent(self.session, self, self.session.installedRangeRecoveryBlock);
    BOOL composingOnActualBasis = basisScope && !basis.chainClosed && basis.proxy == self.inputProxy &&
        basis.proxyGeneration == self.session.installedRangeProxyGeneration &&
        (textView.hasMarkedText || self.compositionTerminalInFlight);
    BOOL installedRangeBasis = textView == self.inputProxy &&
        CjguiInstalledRangeBasisMatchesActual(self.session, self);
    BOOL currentOwnedMultilineRangeTarget = textView == self.inputProxy &&
        self.session.rangeTextEditDeltaDeliveryEnabled && self.session.ownedTextSessionEnabled &&
        self.session.ownedTextSessionNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        self.activeNodeId == self.session.ownedTextSessionNodeId &&
        self.activeNodeResourceId == self.session.ownedTextSessionResourceId &&
        self.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        self.activeProjectionVersion == self.session.composableSceneVersion;
    BOOL declaredSourceMultilineTarget = textView == self.inputProxy &&
        self.session.rangeTextEditDeltaDeliveryEnabled &&
        self.session.ownedTextSourceNodeId != 0 &&
        self.session.ownedTextSourceNodeId == self.activeNodeId &&
        self.session.ownedTextSourceResourceId == self.activeNodeResourceId &&
        self.session.ownedTextSourceNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        self.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    BOOL compositionEdit = textView.hasMarkedText || self.compositionTerminalInFlight ||
        ((CJGuiInternalComposableInputProxy *)textView).compositionSessionOwned;
    if (textView == self.inputProxy && !self.applyingProjection && !composingOnActualBasis &&
        (recoveryScope || (basisScope && (basis.chainClosed || !installedRangeBasis)))) return NO;
    // A preview/presentation declaration must never reinterpret the source
    // editor's native UTF-16 coordinates as legacy mirror coordinates. This
    // remains closed after a staged candidate is cancelled; only an exact
    // installed source basis can reopen the source target.
    if (declaredSourceMultilineTarget && !installedRangeBasis && !self.applyingProjection) return NO;
    if (self.session.sourceHandoffInputBlocked && declaredSourceMultilineTarget && !self.applyingProjection)
        return NO;
    if (currentOwnedMultilineRangeTarget && !installedRangeBasis && !compositionEdit &&
        !self.applyingProjection) return NO;
    if (getenv("CJGUI_INSTALLED_RANGE_TRACE")) {
        fprintf(stderr, "CJGUI_SHOULD_CHANGE reached_reserve isProxy=%d installedBasis=%d ownedTarget=%d "
            "provisional=%d candidate=%d installActive=%d\n", (textView==self.inputProxy)?1:0,
            installedRangeBasis?1:0, currentOwnedMultilineRangeTarget?1:0,
            self.session.installedRangeProvisional?1:0, self.session.installedRangeCandidate?1:0,
            self.sourceSelectionInstallActive?1:0);
        fflush(stderr);
    }
    if (installedRangeBasis) CjguiCancelInstalledRangeCandidateForInput(self.session);
    if (textView == self.inputProxy && self.session.installedRangeProvisional) return NO;
    if (textView == self.inputProxy && self.session.installedRangeCandidate && self.sourceSelectionInstallActive)
        return NO;
    if (textView == self.inputProxy && !self.applyingProjection &&
        CjguiSourceInstallPending(self.session) && !installedRangeBasis &&
        CjguiRefuseSourceSelectionInput(self.session, @"replace")) return NO;
    if (installedRangeBasis && !CjguiReserveInstalledRangeEdit(self, affectedCharRange, replacementString)) {
        if (CjguiPendingInteractionOccupancy(self.session) >=
            kCjguiPendingInteractionCapacity) {
            self.session.pendingInputQueueFullNotice = YES;
            CjguiOwnerPumpTicketNoteWork(self.session);
        }
        return NO;
    }
    if (installedRangeBasis) {
        CjguiInstalledRangeIntentState *reservation = self.session.installedRangeReservation;
        dispatch_async(dispatch_get_main_queue(), ^{
            CjguiExpireUncompletedInstalledRangeReservation(self.session, self, reservation);
        });
    }
    if (textView == self.inputProxy && !self.applyingProjection) {
        // Record the exact human edit (replaced range + inserted string) so the
        // same callback that produced the new value can also publish a delta.
        self.activeTextRangeEditRange = affectedCharRange;
        self.activeTextRangeEditReplacement = replacementString ?: @"";
        self.activeTextRangeEditProjectionVersion = self.activeProjectionVersion;
        self.activeTextRangeEditPending = YES;
    }
    if (textView == self.inputProxy && !self.applyingProjection &&
        self.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        // Preserve an already-pending local range across consecutive edits.
        // The range is stored in document coordinates, so an insertion before
        // it must shift it; blindly unioning ranges from different revisions
        // can skip an emoji/combining sequence after a deletion.
        [self remapActiveTextFallbackDirtyRangeForEditRange:affectedCharRange
                                          replacementLength:replacementString.length];
        // Selection notifications can precede textDidChange for a key event.
        // Capture the *new* UTF-16 replacement span; textDidChange expands it
        // to composed-character boundaries once NSTextStorage is current.
        self.activeTextFallbackPendingEditRange = NSMakeRange(affectedCharRange.location, replacementString.length);
        self.activeTextFallbackHasPendingEdit = YES;
    }
    return YES;
}
- (void)textDidChange:(NSNotification *)notification {
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
    self.testInputCallbackTrace.textCallbackCount += 1;
#endif
    (void)notification;
    BOOL sourceComposition = ((CJGuiInternalComposableInputProxy *)self.inputProxy).compositionSourceMutation;
    if (!self.applyingProjection) [self resetCaretBlink];
    // Do not request glyphs from NSTextView in its synchronous edit callback.
    // On a long paragraph that query can expand layout all the way to the
    // changed character and turn one keystroke into a document-wide stall.
    // The self-drawn viewport establishes only the needed visible glyphs on
    // its next draw; an explicit scroll/candidate query still asks TextKit
    // for exact geometry when that is actually required.
    self.activeTextLayoutNeedsVisibleGlyphs = YES;
    self.activeTextHasExactContentHeight = NO;
    if (self.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) {
        if (!self.applyingProjection) {
            self.activeTextBodyGeneration += 1;
            self.activeTextVisibleParagraphEnd = 0;
            if (self.activeTextFallbackHasPendingEdit) {
                NSRange affected = [self fallbackAffectedRangeAfterEditAt:self.activeTextFallbackPendingEditRange.location
                                                         replacementLength:self.activeTextFallbackPendingEditRange.length
                                                                      value:self.inputProxy.textStorage.string ?: @""];
                [self markActiveTextFallbackRunsDirtyForRange:affected];
                self.activeTextFallbackHasPendingEdit = NO;
            } else {
                [self markActiveTextFallbackRunsDirtyForWholeValue];
            }
#ifdef CJGUI_INTERNAL_TESTING
            self.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
            [self scheduleActiveTextResourcePreparation];
        }
    } else {
#ifdef CJGUI_INTERNAL_TESTING
        self.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
        [self refreshGpuTextForActiveInput];
    }
    [self setNeedsDisplay:YES];
    // The captured range edit is SINGLE-USE: the next text-did-change consumes it whether or
    // not it can be delivered. Under marked text the change describes an in-progress
    // composition (its commit captures a fresh one), and a projection write is the owner's own
    // text. A flag that survived either case would block the owner→proxy sync for every later
    // projection, leaving the hidden proxy showing a value the owner had already replaced.
    BOOL hasRangeEdit = self.activeTextRangeEditPending;
    self.activeTextRangeEditPending = NO;
    if (self.applyingProjection || self.inputProxy.hasMarkedText || sourceComposition) hasRangeEdit = NO;
    // A kind-52 terminal is inside its synchronous platform call right now: the
    // proxy text it just changed belongs to that composition, and an ordinary
    // TEXT_CHANGED/RANGE_CHANGED pair from here would make the session-owned
    // node look edited by someone else. The terminal event alone carries it.
    if (self.compositionTerminalInFlight) hasRangeEdit = NO;
    BOOL installedRangeHandled = !self.applyingProjection && self.session.installedRangeReservation != nil;
    if (getenv("CJGUI_INSTALLED_RANGE_TRACE")) {
        fprintf(stderr, "CJGUI_TEXT_DID_CHANGE applying=%d reservation=%d handled=%d hasRangeEdit=%d proxyLen=%lu\n",
            self.applyingProjection?1:0, self.session.installedRangeReservation?1:0, installedRangeHandled?1:0,
            hasRangeEdit?1:0, (unsigned long)self.inputProxy.string.length);
        fflush(stderr);
    }
    if (installedRangeHandled) {
        (void)CjguiCompleteInstalledRangeReservation(self);
        hasRangeEdit = NO;
    }
    if (!self.applyingProjection && !self.compositionTerminalInFlight && !sourceComposition &&
        self.activeNodeIndex != NSNotFound && self.activeNodeId != 0 && !self.inputProxy.hasMarkedText) {
        // Consume the captured delta exactly once, whether or not the node
        // identity still resolves: a stale delta must never be re-sent.
        NSRange rangeEdit = self.activeTextRangeEditRange;
        NSString *rangeEditText = self.activeTextRangeEditReplacement ?: @"";
        CJGuiInternalComposableSceneNode *active = nil;
        for (CJGuiInternalComposableSceneNode *node in self.nodes) {
            if (node.node.nodeId == self.activeNodeId && node.index == self.activeNodeIndex &&
                node.node.resourceId == self.activeNodeResourceId && node.node.nodeKind == self.activeNodeKind &&
                node.node.projectionVersion == self.activeProjectionVersion) { active = node; break; }
        }
        if (active) {
            // The proxy now holds text the committed projection does not. Record it against the
            // projection the human edited so query paths (scroll, candidate rect, hit test) that
            // reposition this node before the owner republishes cannot revert it.
            if (!installedRangeHandled) [self recordActiveLocalEdit];
            uint64_t editGeneration = self.activeLocalEditGeneration;
            CJGuiInternalQueuedInteraction *wholeNotification = nil;
#ifdef CJGUI_INTERNAL_TESTING
            uint64_t enqueueStarted = CjguiMonotonicMicros();
#endif
            if (!installedRangeHandled) {
                BOOL queued = CjguiEnqueueComposableInteraction(self.session,
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED, active.index,
                    self.inputProxy.string, self.inputProxy.selectedRange);
                if (queued && hasRangeEdit && self.session.rangeTextEditDeltaDeliveryEnabled) {
                    wholeNotification = self.session.pendingInteractions.lastObject;
                }
            }
            if (!installedRangeHandled && hasRangeEdit && self.session.rangeTextEditDeltaDeliveryEnabled) {
                // Same edit, delivered as a bounded delta on the existing FIFO, in
                // the proxy's own UTF-16 coordinates.
                //
                // This must NOT be clamped to `active.value`. The projected value is
                // the last thing the owner published, not what the platform surface
                // holds: two keystrokes before one projection legitimately address
                // the first keystroke's text, and clamping the second range onto the
                // stale length silently rewrote it into an earlier offset (owner text
                // `abYX` for `ab` + X + Y). A range the consumer cannot honor is a
                // named refusal at the session seam, which then locks the binding and
                // restores the proxy from the owner; a range repaired here is an
                // unrecoverable silent corruption.
                BOOL queued = CjguiEnqueueComposableInteraction(self.session,
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED, active.index,
                    rangeEditText, rangeEdit);
                BOOL singleLine = active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
                    active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT;
                BOOL owned = self.session.ownedTextSessionEnabled &&
                    active.node.nodeId == self.session.ownedTextSessionNodeId &&
                    active.node.resourceId == self.session.ownedTextSessionResourceId &&
                    active.node.nodeKind == self.session.ownedTextSessionNodeKind;
                CJGuiInternalQueuedInteraction *rangeNotification = self.session.pendingInteractions.lastObject;
                if (queued && wholeNotification && rangeNotification &&
                    wholeNotification.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_CHANGED &&
                    rangeNotification.kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_TEXT_RANGE_CHANGED &&
                    wholeNotification.recordIndex == rangeNotification.recordIndex &&
                    wholeNotification.projectionVersion == rangeNotification.projectionVersion &&
                    singleLine && !owned && !active.node.isReadOnly &&
                    active.node.isInteractive && self == self.session.composableSceneOverlay &&
                    self.activeLocalEditProxy == self.inputProxy && self.activeLocalEditGeneration == editGeneration &&
                    editGeneration && editGeneration <= UINT32_MAX) {
                    // Both notifications came from this TextKit edit and are on the main-thread FIFO.
                    // Enqueue only wakes the asynchronously serviced owner ticket.
                    wholeNotification.textNotificationPair = (uint32_t)editGeneration;
                    rangeNotification.textNotificationPair = (uint32_t)editGeneration;
                }
            }
#ifdef CJGUI_INTERNAL_TESTING
            self.session.testComposableEventEnqueueMicros = CjguiMonotonicMicros() - enqueueStarted;
            uint64_t accessibilityStarted = CjguiMonotonicMicros();
#endif
            [self postAccessibilityValueChangedForNode:active];
            [self postAccessibilitySelectionChangedForNode:active];
#ifdef CJGUI_INTERNAL_TESTING
            self.session.testComposableAccessibilityMicros = CjguiMonotonicMicros() - accessibilityStarted;
#endif
        }
    }
#ifdef CJGUI_INTERNAL_TESTING
    self.session.testComposableTextDelegateMicros = CjguiMonotonicMicros() - started;
    self.testInputCallbackTrace.textCallbackMicros += self.session.testComposableTextDelegateMicros;
#endif
}
- (void)textViewDidChangeSelection:(NSNotification *)notification {
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t started = CjguiMonotonicMicros();
    self.testInputCallbackTrace.selectionCallbackCount += 1;
    if (self.activeTextFallbackHasPendingEdit) self.testInputCallbackTrace.pendingEditSelectionCount += 1;
#endif
    (void)notification;
    if (!self.applyingProjection &&
        !NSEqualRanges(self.caretBlinkSelection, self.inputProxy.selectedRange)) [self resetCaretBlink];
    // Selection is owned by the platform text service. Keep it separate from
    // a text edit: Cangjie records it only as window query state, never as a
    // domain write or a reason to rebuild the scene.
    if (self.applyingProjection || self.activeNodeIndex == NSNotFound || self.activeNodeId == 0 ||
        self.inputProxy.hasMarkedText ||
        ((CJGuiInternalComposableInputProxy *)self.inputProxy).compositionSourceMutation) {
#ifdef CJGUI_INTERNAL_TESTING
        self.session.testComposableSelectionDelegateMicros = CjguiMonotonicMicros() - started;
#endif
        return;
    }
    if (self.session.installedRangeReservation || self.installedRangeSuppressSelectionPending || self.sourceInputParked ||
        self.sourceSelectionInstallActive) {
#ifdef CJGUI_INTERNAL_TESTING
        self.session.testComposableSelectionDelegateMicros = CjguiMonotonicMicros() - started;
#endif
        return;
    }
    CJGuiInternalComposableSceneNode *active = nil;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == self.activeNodeId && node.index == self.activeNodeIndex &&
            node.node.resourceId == self.activeNodeResourceId && node.node.nodeKind == self.activeNodeKind &&
            node.node.projectionVersion == self.activeProjectionVersion) {
            active = node; break;
        }
    }
    if (!active) {
#ifdef CJGUI_INTERNAL_TESTING
        self.session.testComposableSelectionDelegateMicros = CjguiMonotonicMicros() - started;
#endif
        return;
    }
#ifdef CJGUI_INTERNAL_TESTING
    uint64_t revealStarted = CjguiMonotonicMicros();
#endif
    [self revealActiveMultilineCaret:active];
#ifdef CJGUI_INTERNAL_TESTING
    self.testInputCallbackTrace.selectionRevealMicros += CjguiMonotonicMicros() - revealStarted;
    uint64_t enqueueStarted = CjguiMonotonicMicros();
#endif
    (void)CjguiEnqueueComposableInteraction(self.session,
                                            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_SELECTION_CHANGED,
                                            active.index, @"", self.inputProxy.selectedRange);
#ifdef CJGUI_INTERNAL_TESTING
    self.testInputCallbackTrace.selectionQueueMicros += CjguiMonotonicMicros() - enqueueStarted;
    uint64_t accessibilityStarted = CjguiMonotonicMicros();
#endif
    [self postAccessibilitySelectionChangedForNode:active];
#ifdef CJGUI_INTERNAL_TESTING
    self.testInputCallbackTrace.selectionAccessibilityMicros += CjguiMonotonicMicros() - accessibilityStarted;
#endif
    if (active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        (self.activeTextFallbackRunsDirty || self.activeTextFallbackHasPendingEdit)) {
#ifdef CJGUI_INTERNAL_TESTING
        self.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
        [self scheduleActiveTextResourcePreparation];
    } else {
#ifdef CJGUI_INTERNAL_TESTING
        self.testActiveTextWorkReason = CjguiInternalTextWorkReasonSelectionCaret;
        if (self.testForceFullBodyPreparationOnSelection) {
            self.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
        }
#endif
        [self refreshGpuTextForActiveInput];
    }
    [self setNeedsDisplay:YES];
#ifdef CJGUI_INTERNAL_TESTING
    self.session.testComposableSelectionDelegateMicros = CjguiMonotonicMicros() - started;
    self.testInputCallbackTrace.selectionCallbackMicros += self.session.testComposableSelectionDelegateMicros;
#endif
}
- (CJGuiInternalComposableSceneNode *)nextFocusableNodeBackwards:(BOOL)backwards {
    CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
    // NSNotFound is NSIntegerMax. Adding a forward step before checking it
    // overflows and makes an initial Tab start at the end of the scene.
    NSInteger start = active ? (NSInteger)active.index + (backwards ? -1 : 1) :
        (backwards ? (NSInteger)self.nodes.count - 1 : 0);
    return [self nextFocusableNodeFrom:start backwards:backwards];
}
- (CJGuiInternalComposableSceneNode *)nextFocusableNodeFrom:(NSInteger)index backwards:(BOOL)backwards {
    NSInteger cursor = index;
    NSInteger step = backwards ? -1 : 1;
    uint64_t activeScope = 0;
    CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
    if (active) activeScope = active.node.inputScope;
    uint64_t activeTabGroup = active && active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE
        ? active.node.tabGroupId : 0;
    NSUInteger attempts = 0;
    while (attempts < self.nodes.count) {
        if (cursor < 0) cursor = (NSInteger)self.nodes.count - 1;
        if (cursor >= (NSInteger)self.nodes.count) cursor = 0;
        CJGuiInternalComposableSceneNode *candidate = self.nodes[(NSUInteger)cursor];
        uint32_t kind = candidate.node.nodeKind;
        BOOL tabStop = YES;
        if (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE && candidate.node.tabGroupId != 0) {
            uint64_t group = candidate.node.tabGroupId;
            if (group == activeTabGroup) {
                tabStop = NO; // Tab exits the group even after an arrow moved title focus.
            } else {
                CJGuiInternalComposableSceneNode *firstEnabled = nil, *selected = nil;
                for (CJGuiInternalComposableSceneNode *peer in self.nodes) {
                    if (peer.node.nodeKind != CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
                        peer.node.tabGroupId != group || peer.node.inputScope != activeScope ||
                        peer.node.isInteractive == 0 || peer.node.width <= 0 || peer.node.height <= 0 ||
                        peer.node.clipWidth <= 0 || peer.node.clipHeight <= 0) continue;
                    if (!firstEnabled) firstEnabled = peer;
                    if (peer.node.tabSelected != 0) selected = peer;
                }
                tabStop = candidate == (selected ?: firstEnabled);
            }
        }
        if (tabStop && candidate.node.inputScope == activeScope && candidate.node.isInteractive != 0 &&
            candidate.node.width > 0 && candidate.node.height > 0 &&
            // A scroll-clipped control still owns a real layout rect. Tab must
            // reach it so the window can reveal it; hidden tab pages have no
            // accepted positive layout rect in the active scene.
            (kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
             kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
             kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT ||
             kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
             kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT ||
             kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE ||
             kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SPLIT_DIVIDER ||
             kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_SLIDER)) return candidate;
        cursor += step;
        attempts += 1;
    }
    return nil;
}

// This bridge deliberately transports only a normalized physical shortcut.
// It has no application command table: Cangjie decides whether the chord is
// declared, enabled, and inside the current focus scope after it enters the
// existing bounded FIFO.
static NSString *CjguiComposableShortcutForEvent(NSEvent *event) {
    if (!event) return nil;
    if ((event.modifierFlags & NSEventModifierFlagCommand) == 0) {
        if (event.modifierFlags & (NSEventModifierFlagControl | NSEventModifierFlagOption)) return nil;
        BOOL shift = (event.modifierFlags & NSEventModifierFlagShift) != 0;
        if (event.keyCode == 48) return shift ? @"shortcut:shift+tab" : @"shortcut:tab";
        if (shift) return nil;
        switch (event.keyCode) {
            case 36: case 76: return @"shortcut:enter";
            case 53: return @"shortcut:escape";
            case 126: return @"shortcut:up";
            case 125: return @"shortcut:down";
            default: return nil;
        }
    }
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if (key.length != 1) return nil;
    unichar scalar = [key characterAtIndex:0];
    if (scalar < 0x21 || scalar > 0x7e) return nil;
    NSMutableString *result = [NSMutableString stringWithString:@"shortcut:"];
    if ((event.modifierFlags & NSEventModifierFlagControl) != 0) [result appendString:@"control+"];
    if ((event.modifierFlags & NSEventModifierFlagOption) != 0) [result appendString:@"option+"];
    if ((event.modifierFlags & NSEventModifierFlagShift) != 0) [result appendString:@"shift+"];
    [result appendFormat:@"command+%@", key];
    return result;
}

// Copy/paste are framework transfer gestures only for an unmodified Command
// chord on a non-text control.  Shift/Option/Control variants remain distinct
// declared shortcuts (or ordinary AppKit input); they must not be silently
// folded into the generic transfer route.
static BOOL CjguiEventIsExactCommandCharacter(NSEvent *event, NSString *expected) {
    if (!event || expected.length != 1) return NO;
    NSEventModifierFlags relevant = NSEventModifierFlagCommand | NSEventModifierFlagControl |
        NSEventModifierFlagOption | NSEventModifierFlagShift;
    if ((event.modifierFlags & relevant) != NSEventModifierFlagCommand) return NO;
    return [event.charactersIgnoringModifiers.lowercaseString isEqualToString:expected];
}

static BOOL CjguiEnqueueComposableShortcut(CJGuiInternalSession *session, NSString *shortcut) {
    if (!session || shortcut.length == 0) return NO;
    BOOL queued=CjguiEnqueueComposableInteraction(session,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND,0,shortcut,NSMakeRange(0,0));
    if (queued) {
        CjguiFreezeQueuedCommandSource(session,session.pendingInteractions.lastObject,shortcut);
        CjguiStampKeyboardModifiersOnQueuedInteraction(session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_WINDOW_COMMAND,0,
            ([shortcut rangeOfString:@"command+"].location != NSNotFound ? NSEventModifierFlagCommand : 0) |
            ([shortcut isEqualToString:@"shortcut:shift+command+z"]
                ? NSEventModifierFlagShift : 0));
    }
    return queued;
}

// AppKit can dispatch cut: directly to the proxy, without a keyDown or
// performKeyEquivalent. Consume a declared Cut even when queuing fails so
// the same gesture cannot fall through to the proxy's paragraph storage.
static BOOL CjguiRouteDeclaredCut(CJGuiInternalSession *session) {
    NSString *shortcut = @"shortcut:command+x";
    if (!CjguiComposableActiveScopeDeclaresShortcut(session, shortcut)) return NO;
    if (!CjguiAcceptedTextWriteIsReadOnly(session)) (void)CjguiEnqueueComposableShortcut(session, shortcut);
    return YES;
}

- (BOOL)textView:(NSTextView *)textView doCommandBySelector:(SEL)selector {
    if (getenv("CJGUI_EARLY_KEY_TRACE") && [self.inputProxy isKindOfClass:[CJGuiInternalComposableInputProxy class]])
        CjguiEarlyKeyTrace(self.session, ((CJGuiInternalComposableInputProxy *)self.inputProxy).keyDeliveryTraceEvent, "do_command", 0);
    if (textView == self.inputProxy && CjguiAcceptedTextWriteIsReadOnly(self.session) &&
        (selector == @selector(deleteBackward:) || selector == @selector(deleteForward:) ||
         selector == @selector(cut:) || selector == @selector(paste:) ||
         selector == @selector(undo:) || selector == @selector(redo:))) return YES;
    if (textView == self.inputProxy && selector == @selector(cut:) && CjguiRouteDeclaredCut(self.session)) return YES;
    (void)textView;
    // A1 统一普通文字意图（Astra Q5）：会话拥有的文字表面（source 绑定节点或
    // 呈现 TEXT）的删除/移动/Shift 扩选选择器不再让 NSTextView 默认执行（那
    // 会在代理本地再改一遍正文），而是入队同一条 NAVIGATE 意图，由 Cangjie
    // 侧的共同处理器唯一裁决；返回 YES 表示本选择器已被消费。
    {
        NSString *plainIntent = nil;
        NSEventModifierFlags intentFlags = 0;
        if (selector == @selector(deleteBackward:)) plainIntent = @"deleteBackward";
        else if (selector == @selector(deleteForward:)) plainIntent = @"deleteForward";
        else if (selector == @selector(moveLeft:)) plainIntent = @"left";
        else if (selector == @selector(moveRight:)) plainIntent = @"right";
        else if (selector == @selector(moveUp:)) plainIntent = @"up";
        else if (selector == @selector(moveDown:)) plainIntent = @"down";
        else if (selector == @selector(moveLeftAndModifySelection:)) {
            plainIntent = @"left";
            intentFlags = NSEventModifierFlagShift;
        } else if (selector == @selector(moveRightAndModifySelection:)) {
            plainIntent = @"right";
            intentFlags = NSEventModifierFlagShift;
        } else if (selector == @selector(moveUpAndModifySelection:)) {
            plainIntent = @"up";
            intentFlags = NSEventModifierFlagShift;
        } else if (selector == @selector(moveDownAndModifySelection:)) {
            plainIntent = @"down";
            intentFlags = NSEventModifierFlagShift;
        }
        if (plainIntent && !CjguiPendingOwnerCaretSource(self.session) && self.sourceInputParked &&
            CjguiResidentTextSourceMatchesActual(self.session,self.session.residentTextSource)) {
            CjguiCaretInputSnapshot *a=self.session.residentTextSource.source;
            if (self.activeNodeIndex>UINT32_MAX ||
                CjguiPendingInteractionOccupancy(self.session)>=kCjguiPendingInteractionCapacity) {
                self.session.pendingInputQueueFullNotice=YES;CjguiOwnerPumpTicketNoteWork(self.session);return YES;
            }
            uint32_t index=(uint32_t)self.activeNodeIndex;
            CJGuiInternalQueuedInteraction *queued=[[CJGuiInternalQueuedInteraction alloc]
                initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE recordIndex:index
                selectionStart:0 selectionEnd:0 formText:plainIntent nodeId:a.candidate.nodeId
                projectionVersion:a.candidate.installedSceneVersion resourceId:a.candidate.resourceId nodeKind:a.nodeKind];
            queued.inputProductionInvocation=self.session.callbackProductionInvocation;
            [self.session.pendingInteractions addObject:queued];CjguiOwnerPumpTicketNoteWork(self.session);
            CjguiStampKeyboardModifiersOnQueuedInteraction(self.session,queued.kind,index,intentFlags);
            return YES;
        }
        CjguiOwnerSelectionHandoff *handoff=self.session.ownerSelectionHandoff;
        CjguiCaretInputSnapshot *pendingSource=CjguiPendingOwnerCaretSource(self.session);
        if(plainIntent && pendingSource) {
            // The next accepted scene can omit A while its real adapter is
            // parked. Capture the producer's actual A, without resolving a
            // current scene node or allowing TextKit to delete that old body.
            CjguiCaretInputSnapshot *a=CjguiCaptureCaretInputSnapshot(self.session);
            if(!a || self.activeNodeIndex>UINT32_MAX ||
                CjguiPendingInteractionOccupancy(self.session)>=kCjguiPendingInteractionCapacity) {
                self.session.pendingInputQueueFullNotice=YES;
                CjguiOwnerPumpTicketNoteWork(self.session);
                fprintf(stderr,"CJGUI_OWNER_HANDOFF_SELECTOR_NOT_ADMITTED id=%llu reason=origin_or_capacity wrote_proxy=false\n",
                    (unsigned long long)handoff.identity);
                return YES;
            }
            uint32_t index=(uint32_t)self.activeNodeIndex;
            CJGuiInternalQueuedInteraction *queued=[[CJGuiInternalQueuedInteraction alloc]
                initWithKind:CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE recordIndex:index
                selectionStart:0 selectionEnd:0 formText:plainIntent nodeId:a.candidate.nodeId
                projectionVersion:self.activeProjectionVersion resourceId:a.candidate.resourceId
                nodeKind:a.nodeKind];
            queued.inputProductionInvocation=self.session.callbackProductionInvocation;
            [self.session.pendingInteractions addObject:queued];
            CjguiOwnerPumpTicketNoteWork(self.session);
            CjguiStampKeyboardModifiersOnQueuedInteraction(self.session,queued.kind,index,intentFlags);
            return YES;
        }
        // Ordinary single-line fields have no installed source/caret FIFO.
        // TextKit must settle their selection in this callback, just as it
        // already does for selectAll and insertion; its original selection
        // and exact range-edit events still enter the Cangjie owner queue.
        // Queuing only their arrows here lets the next native insert overtake
        // the asynchronous owner selection restore and replace the old range.
        if (plainIntent && (([self activeNodeOwnsCompositionSession] &&
                             self.activeNodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT) ||
                            [self composableActiveNodeIsPresentationText])) {
            CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
            if (active) {
                (void)CjguiEnqueueComposableInteraction(self.session,
                                                        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                        active.index, plainIntent, NSMakeRange(0, 0));
                CjguiStampKeyboardModifiersOnQueuedInteraction(self.session,
                                                               CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                               active.index, intentFlags);
                return YES;
            }
        }
    }
    // macOS binds Home/End to scrollToBeginningOfDocument:/scrollToEndOfDocument:,
    // which scroll without moving the insertion point. A single-line field has
    // nothing to scroll, so those keys must settle its caret here, the same way
    // its Left/Right already settle locally. Multiline keeps the native scroll
    // meaning and a live composition keeps owning its marked text.
    {
        CJGuiInternalComposableSceneNode *boundaryActive = [self activeFocusableNode];
        BOOL singleLineInput = boundaryActive &&
            (boundaryActive.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
             boundaryActive.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT);
        BOOL toStart = selector == @selector(scrollToBeginningOfDocument:) ||
            selector == @selector(moveToBeginningOfDocument:) ||
            selector == @selector(scrollToBeginningOfDocumentAndModifySelection:) ||
            selector == @selector(moveToBeginningOfDocumentAndModifySelection:);
        BOOL toEnd = selector == @selector(scrollToEndOfDocument:) ||
            selector == @selector(moveToEndOfDocument:) ||
            selector == @selector(scrollToEndOfDocumentAndModifySelection:) ||
            selector == @selector(moveToEndOfDocumentAndModifySelection:);
        BOOL extendSelection = selector == @selector(scrollToBeginningOfDocumentAndModifySelection:) ||
            selector == @selector(moveToBeginningOfDocumentAndModifySelection:) ||
            selector == @selector(scrollToEndOfDocumentAndModifySelection:) ||
            selector == @selector(moveToEndOfDocumentAndModifySelection:);
        if (singleLineInput && (toStart || toEnd) && !textView.hasMarkedText &&
            !self.compositionTerminalInFlight) {
            if (getenv("CJGUI_HOME_END_TRACE")) {
                fprintf(stderr, "CJGUI_HOME_END node=%llu kind=%u selector=%s start=%d extend=%d wrote_proxy=false\n",
                    (unsigned long long)boundaryActive.node.nodeId,
                    (unsigned)boundaryActive.node.nodeKind,
                    NSStringFromSelector(selector).UTF8String, (int)toStart, (int)extendSelection);
            }
            if (toStart) {
                if (extendSelection) [textView moveToBeginningOfDocumentAndModifySelection:nil];
                else [textView moveToBeginningOfDocument:nil];
            } else {
                if (extendSelection) [textView moveToEndOfDocumentAndModifySelection:nil];
                else [textView moveToEndOfDocument:nil];
            }
            // The owner queue is not involved here, so nothing else installs a
            // new projection: refresh the drawn text/selection and present now,
            // otherwise the old highlight stays on screen until the next key.
            [self refreshGpuTextForActiveInput];
            [self resetCaretBlink];
            [self setNeedsDisplay:YES];
            [self scheduleAcceptedScenePresent];
            return YES;
        }
        // macOS scrolls the document on Home/End/PageUp/PageDown. A multiline
        // field's proxy is a 1x1 responder, so the native default scrolls that
        // invisible frame and the drawn viewport never moves. Settle those
        // selectors on the same viewport primitive the wheel uses. Command is
        // excluded: Cmd+Up/Down belong to insertion-point navigation, which the
        // proxy already performs (and the owner confirms by edit position).
        BOOL multilineInput = boundaryActive &&
            boundaryActive.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
        BOOL documentStart = selector == @selector(scrollToBeginningOfDocument:);
        BOOL documentEnd = selector == @selector(scrollToEndOfDocument:);
        BOOL pageUpScroll = selector == @selector(scrollPageUp:);
        BOOL pageDownScroll = selector == @selector(scrollPageDown:);
        BOOL commandHeld = ([[NSApp currentEvent] modifierFlags] & NSEventModifierFlagCommand) != 0;
        if (multilineInput && !commandHeld &&
            (documentStart || documentEnd || pageUpScroll || pageDownScroll) &&
            !textView.hasMarkedText && !self.compositionTerminalInFlight) {
            CGFloat offset = [self multilineScrollOffsetForNode:boundaryActive];
            CGFloat page = NSHeight(NSInsetRect(CjguiComposableRect(boundaryActive, self), 7.0, 6.0));
            CGFloat delta = documentStart ? offset : (documentEnd ? (offset - 1.0e9) :
                             (pageUpScroll ? page : -page));
            if (getenv("CJGUI_HOME_END_TRACE")) {
                fprintf(stderr, "CJGUI_MULTILINE_SCROLL node=%llu selector=%s offset=%.1f delta=%.1f wrote_proxy=false\n",
                    (unsigned long long)boundaryActive.node.nodeId,
                    NSStringFromSelector(selector).UTF8String, (double)offset, (double)delta);
            }
            [self scrollActiveMultiline:boundaryActive deltaY:delta];
            return YES;
        }
    }
    if (selector == @selector(insertNewline:) || selector == @selector(insertLineBreak:)) {
        // A single-line composable input has no line model. Consume Return so
        // the proxy neither inserts a line break nor ends editing. Marked text
        // still belongs to the system composition, which owns commit/cancel.
        CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
        if (active && (active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
                       active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT) &&
            !textView.hasMarkedText && !self.compositionTerminalInFlight) return YES;
    }
    if (selector == @selector(saveDocument:) || selector == @selector(saveDocumentAs:)) {
        return CjguiEnqueueComposableShortcut(self.session, @"shortcut:command+s");
    }
    if (selector == @selector(undo:)) {
        return CjguiEnqueueComposableShortcut(self.session, @"shortcut:command+z");
    }
    if (selector == @selector(redo:)) {
        return CjguiEnqueueComposableShortcut(self.session, @"shortcut:shift+command+z");
    }
    BOOL backwards = selector == @selector(insertBacktab:);
    BOOL forwards = selector == @selector(insertTab:);
    if (!backwards && !forwards) return NO;
    CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
    if (forwards && active && active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
        active.node.tabInsertsText != 0) return NO;
    CJGuiInternalComposableSceneNode *next = [self nextFocusableNodeBackwards:backwards];
    if (next) [self focusNode:next enqueue:YES];
    return next != nil;
}
- (BOOL)composableActiveNodeIsPresentationText {
    CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
    if (!active) return NO;
    return active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
        active.node.isInteractive != 0 && active.node.isReadOnly == 0;
}
- (BOOL)activeNodeOwnsCompositionSession {
    CJGuiInternalSession *session = self.session;
    if (!session || !session.ownedTextSessionEnabled || self.activeNodeId == 0) return NO;
    return self.activeNodeId == session.ownedTextSessionNodeId &&
        self.activeNodeResourceId == session.ownedTextSessionResourceId &&
        self.activeNodeKind == session.ownedTextSessionNodeKind;
}
// Pure owned arrows are already interpreted from the Cangjie session's
// authoritative logical selection. They can supersede a selection-only
// installation without editing the native proxy. New bodies, other focus,
// compositions and locally unacknowledged edits remain behind the gate.
- (BOOL)canRouteOwnedSourceArrowDuringInstall:(NSEvent *)event {
    // Named attribution for a refusal that otherwise only reaches the product as the opaque
    // "selection_install_pending": which condition of this predicate actually said no.
    if (event && getenv("CJGUI_ARROW_INSTALL_TRACE")) {
        fprintf(stderr, "CJGUI_ARROW_ROUTE keyCode=%u pending=%d nodeOwns=%d marked=%d terminal=%d "
            "awaitingOwner=%d rangeEditPending=%d fallbackPending=%d projMatch=%d activeProj=%llu scene=%llu\n",
            (unsigned)event.keyCode, (int)CjguiSourceInstallPending(self.session),
            (int)[self activeNodeOwnsCompositionSession], (int)self.inputProxy.hasMarkedText,
            (int)self.compositionTerminalInFlight, (int)self.activeLocalEditAwaitingOwner,
            (int)self.activeTextRangeEditPending, (int)self.activeTextFallbackHasPendingEdit,
            (int)(self.activeProjectionVersion == self.session.composableSceneVersion),
            (unsigned long long)self.activeProjectionVersion, (unsigned long long)self.session.composableSceneVersion);
        for (CJGuiInternalComposableSceneNode *traceNode in self.nodes) {
            if (traceNode.node.nodeId != self.activeNodeId) continue;
            fprintf(stderr, "CJGUI_ARROW_ROUTE_NODE id=%llu kind=%u proj=%llu activeProj=%llu valueMatch=%d "
                "valueLen=%lu proxyLen=%lu\n",
                (unsigned long long)traceNode.node.nodeId, (unsigned)traceNode.node.nodeKind,
                (unsigned long long)traceNode.node.projectionVersion,
                (unsigned long long)self.activeProjectionVersion,
                (int)[(traceNode.value ?: @"") isEqualToString:self.inputProxy.string ?: @""],
                (unsigned long)[(traceNode.value ?: @"") length], (unsigned long)[self.inputProxy.string length]);
            break;
        }
        fflush(stderr);
    }
    // Judged by REAL settlement, not by text equality and not by the raw flag. The old
    // `activeLocalEditAwaitingOwner` gate was wrong in one direction (it dropped arrows whose local
    // edit had in fact settled -- measured: `awaitingOwner=1` was the ONLY unsatisfied condition
    // while `valueMatch=1 projMatch=1`, so no selection could be built and the next keystroke
    // inserted instead of replacing), and text equality alone would be wrong in the other (same text
    // can still be unsettled in local generation or FIFO). `activeLocalEditNeedsOwnerSettlement`
    // separates exactly those two: flag residue with a matching settled generation/proxy/binding may
    // continue, anything genuinely unsettled keeps its order.
    if (!event || !CjguiSourceInstallPending(self.session) || event.keyCode < 123 || event.keyCode > 126 ||
        (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl |
                               NSEventModifierFlagOption)) != 0 ||
        ![self activeNodeOwnsCompositionSession] || self.inputProxy.hasMarkedText ||
        self.compositionTerminalInFlight || [self activeLocalEditNeedsOwnerSettlement] ||
        self.activeTextRangeEditPending ||
        self.activeTextFallbackHasPendingEdit ||
        self.activeProjectionVersion != self.session.composableSceneVersion) return NO;
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.node.nodeId == self.activeNodeId && node.node.resourceId == self.activeNodeResourceId &&
            node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT &&
            node.node.projectionVersion == self.activeProjectionVersion &&
            [node.value ?: @"" isEqualToString:self.inputProxy.string ?: @""]) return YES;
    }
    return NO;
}

- (CJGuiInternalComposableSceneNode *)activeFocusableNode {
    for (CJGuiInternalComposableSceneNode *node in self.nodes) {
        if (node.index == self.activeNodeIndex && node.node.nodeId == self.activeNodeId &&
            node.node.resourceId == self.activeNodeResourceId && node.node.nodeKind == self.activeNodeKind &&
            node.node.projectionVersion == self.activeProjectionVersion) return node;
    }
    return nil;
}
- (void)activateFocusedNode:(CJGuiInternalComposableSceneNode *)node {
    if (!node || node.node.isInteractive == 0 || node.node.isReadOnly != 0) return;
    if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BOOLEAN_INPUT) {
        NSString *next = [node.value isEqualToString:@"true"] ? @"false" : @"true";
        (void)CjguiEnqueueComposableInteraction(self.session,
                                                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_BOOLEAN_CHANGED,
                                                node.index, next, NSMakeRange(0, 0));
    } else if (node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_BUTTON ||
               node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_VECTOR_GRAPHIC ||
               node.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE) {
        (void)CjguiEnqueueComposableInteraction(self.session,
                                                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_ACTIVATE,
                                                node.index, @"", NSMakeRange(0, 0));
    }
}
- (BOOL)handleWindowCommandKeyDown:(NSEvent *)event {
    NSString *shortcut = CjguiComposableShortcutForEvent(event);
    // Scoped picker navigation never steals an IME confirmation/cancellation.
    // AppKit interprets the original event against the current marked proxy.
    if ((event.modifierFlags & NSEventModifierFlagCommand) == 0 &&
        (self.inputProxy.hasMarkedText || self.compositionTerminalInFlight)) return NO;
    // A scoped editor Tab is input on the live owned text responder. Ordinary
    // traversal from non-text controls and the first Tab into a window stay
    // on the existing focus path, even in a scene with editor declarations.
    if (event.keyCode == 48) {
        // A presentation editor binds the source input but installs the real
        // range on a different TEXT node. Prove that accepted range directly.
        BOOL owns = [self activeNodeOwnsCompositionSession] ||
            ([self composableActiveNodeIsPresentationText] && CjguiInstalledRangeBasisMatchesActual(self.session, self));
        if (!owns || !CjguiInputProxyIsFirstResponder(self)) {
            CjguiEarlyKeyTrace(self.session, event, "scoped_tab_no_text_owner", 0);
            return NO;
        }
    }
    // Native has no command executor.  It may forward only a declaration
    // that is currently visible in the focused scope; Cangjie then performs
    // the authoritative identity/enabled check after FIFO delivery.  An
    // undeclared Cmd-C/V must fall through to the generic transfer route.
    if (!CjguiComposableActiveScopeDeclaresShortcut(self.session, shortcut)) {
        if (event.keyCode == 48) CjguiEarlyKeyTrace(self.session, event, "scoped_tab_not_declared", 0);
        return NO;
    }
    BOOL queued=CjguiEnqueueComposableShortcut(self.session, shortcut);
    if (event.keyCode == 48) CjguiEarlyKeyTrace(self.session, event, "scoped_tab_enqueued", queued);
    if(queued)CjguiArmModalExitInput(self.session,event,self.session.pendingInteractions.lastObject);
    return queued;
}
- (BOOL)tryPasteLocalImages {
    CJGuiInternalComposableSceneNode *node = [self activeFocusableNode];
    CJGuiInternalComposableDataTransferItem *item = [self dataTransferItemForNode:node
        role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET];
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    if (!CjguiLocalImagePasteboardType(pasteboard)) return NO;
    if (![item.format isEqualToString:kCjguiLocalImageBatchFormat]) {
        if (CjguiDataTransferTraceEnabled()) {
            NSLog(@"cjgui: image paste target absent node=%llu kind=%u scene=%llu",
                  (unsigned long long)node.node.nodeId, node.node.nodeKind,
                  (unsigned long long)self.session.composableSceneVersion);
        }
        return NO;
    }
    // A supported representation takes this keystroke once. A rejected
    // image must never fall through as an absolute pathname.
    if (!self.inputProxy.hasMarkedText && !self.pointerCaptureActive) {
        CjguiInternalRendererStatus status = CjguiReadComposableDataTransferItem(self.session, item, pasteboard,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_PASTE);
        if (CjguiDataTransferTraceEnabled()) {
            NSLog(@"cjgui: local image paste node=%llu status=%d", (unsigned long long)node.node.nodeId, status);
        }
    }
    return YES;
}
// Command 修饰键**先于**菜单系统到达这里（keyDown 在菜单匹配之后——Cmd+Z
// 曾被菜单的 Undo 项发给空 undoManager，keyDown 从未被调）。自绘编辑器的
// undo/redo/剪贴板快捷键在此入队 NAVIGATE 意图给 Cangjie。
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    CJGuiInternalSession *ctx=self.session;
    if(ctx.modalExitInput && !CjguiInterpretingOriginalLayerEvent(ctx,event)) {
        int held=CjguiRetainOriginalCommandKey(ctx,event,NO);
        if(held) {
            if(held>0)for(CJGuiInternalQueuedInteraction *q in ctx.pendingInteractions)
                if(q.originalCommandKey.event==event) {q.originalCommandKey.capturedKeyEquivalent=YES;break;}
            return YES;
        }
    }
    // These commands can arrive before a stationary UP has installed its
    // final binding. The original declaration must exist at both ends.
    NSString *shortcut=CjguiComposableShortcutForEvent(event);
    BOOL awaitsPointerCommand=ctx.pointerTerminalCustody.originalEnd && !ctx.pointerTerminalCustody.completed &&
        ([shortcut isEqualToString:@"shortcut:command+s"] || CjguiIsTextHistoryShortcut(shortcut));
    if(ctx.interpretingOriginalCommandKey.event!=event &&
        CjguiRetainOriginalCommandKey(ctx,event,!awaitsPointerCommand && !ctx.ownerSelectionHandoff.rangeNonce))return YES;
    CjguiEarlyKeyTrace(self.session, event, "pkeq_before_defer", 0);
    BOOL deferred = CjguiSelectionTransferDeferNativeInput(self.session, 1, event,
        self.inputProxy.selectedRange, NSMakeRange(NSNotFound, 0));
    CjguiEarlyKeyTrace(self.session, event, "pkeq_after_defer", deferred);
    if (deferred) return YES;
    // A declared window command keeps its owner even when a body candidate
    // removes the previously focused text. Let Cangjie validate the captured
    // scene/scope instead of manufacturing a NAVIGATE target from another TEXT.
    if ([self handleWindowCommandKeyDown:event]) return YES;
    if (CjguiEventIsExactCommandCharacter(event, @"v") && [self tryPasteLocalImages]) return YES;
    if (event.keyCode == 6 &&
        (event.modifierFlags & NSEventModifierFlagCommand)) {
        NSString *intent = (event.modifierFlags & NSEventModifierFlagShift)
            ? @"redo" : @"undo";
        CJGuiInternalComposableSceneNode *active =
            [self capturedPointerNode] ?: [self activeFocusableNode];
        if (!active) {
            for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
                if (candidate.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
                    active = candidate; break;
                }
            }
        }
        NSUInteger nodeIndex = active ? active.index : 0;
        (void)CjguiEnqueueComposableInteraction(self.session,
            CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
            nodeIndex, intent, NSMakeRange(0, 0));
        fprintf(stderr, "CJGUI_PKEQ undo intent=%s nodeIndex=%lu\n",
            intent.UTF8String, (unsigned long)nodeIndex);
        return YES;
    }
    return NO;
}

- (BOOL)routePendingSourceTab:(NSEvent *)event fromResponder:(NSResponder *)responder {
    NSWindow *window = self.window;
    CJGuiInternalSession *session = self.session;
    BOOL parkedHost = responder == self.inputHost && self.sourceInputParked;
    if (event.keyCode != 48 ||
        (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl |
                                NSEventModifierFlagOption)) != 0 || !CjguiSourceInstallPending(session)) return NO;
    BOOL trace = getenv("CJGUI_KEY_ENTRY_TRACE") != NULL;
    if ((!parkedHost && responder != self) || !window || window != NSApp.keyWindow || window != session.window ||
        session.composableSceneOverlay != self || window.firstResponder != responder ||
        (event.window && event.window != window) || self.inputProxy.hasMarkedText) {
        if (trace) {
            fprintf(stderr, "CJGUI_PENDING_SOURCE_TAB_REFUSAL context parked_host=%d overlay_responder=%d "
                "key_window=%d session_window=%d live_overlay=%d first_responder=%d event_window=%d marked=%d\n",
                (int)parkedHost, (int)(responder == self), (int)(window != nil && window == NSApp.keyWindow),
                (int)(window != nil && window == session.window), (int)(session.composableSceneOverlay == self),
                (int)(window.firstResponder == responder), (int)(!event.window || event.window == window),
                (int)self.inputProxy.hasMarkedText);
        }
        return NO;
    }

    CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
    if (!active || active.node.nodeId != self.activeNodeId ||
        active.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        CjguiComposableNodeIsTextInput(active.node.nodeKind)) {
        if (trace) {
            fprintf(stderr, "CJGUI_PENDING_SOURCE_TAB_REFUSAL active parked_host=%d node=%llu "
                "kind=%u index=%lu projection=%llu scene=%llu current=%d\n",
                (int)parkedHost, (unsigned long long)self.activeNodeId, (unsigned)self.activeNodeKind,
                (unsigned long)self.activeNodeIndex, (unsigned long long)self.activeProjectionVersion,
                (unsigned long long)session.composableSceneVersion, (int)(active != nil));
        }
        return NO;
    }

    BOOL backwards = (event.modifierFlags & NSEventModifierFlagShift) != 0;
    CJGuiInternalComposableSceneNode *next = [self nextFocusableNodeBackwards:backwards];
    if (!next || next.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT ||
        CjguiComposableNodeIsTextInput(next.node.nodeKind)) {
        if (trace) {
            fprintf(stderr, "CJGUI_PENDING_SOURCE_TAB_REFUSAL next parked_host=%d node=%llu next=%llu kind=%u\n",
                (int)parkedHost, (unsigned long long)active.node.nodeId,
                (unsigned long long)(next ? next.node.nodeId : 0), next ? (unsigned)next.node.nodeKind : 0);
        }
        return NO;
    }

    BOOL moved = [self focusNode:next enqueue:YES selection:NSMakeRange(NSNotFound, 0)];
    if (moved && trace) {
        fprintf(stderr, "CJGUI_PENDING_SOURCE_TAB parked_host=%d backwards=%d from=%llu to=%llu scene=%llu\n",
            (int)parkedHost, (int)backwards, (unsigned long long)active.node.nodeId,
            (unsigned long long)next.node.nodeId, (unsigned long long)session.composableSceneVersion);
    }
    return moved;
}

- (void)keyDown:(NSEvent *)event {
    // Discriminating record for "a typed burst loses characters": this entry has
    // two early returns, and a key consumed here never reaches TextKit, so a
    // burst that arrives intact can still produce fewer edits. Sequence every
    // key and name the exit it took.
    uint64_t keySeq = 0;
    BOOL keyTrace = getenv("CJGUI_KEY_ENTRY_TRACE") != NULL;
    if (keyTrace) {
        static _Atomic(uint64_t) gKeySeq = 0;
        keySeq = atomic_fetch_add_explicit(&gKeySeq, 1, memory_order_relaxed) + 1;
    }
    if ([self routePendingSourceTab:event fromResponder:self]) return;
    BOOL deferred = CjguiSelectionTransferDeferNativeInput(self.session, 1, event,
        self.inputProxy.selectedRange, NSMakeRange(NSNotFound, 0));
    if (keyTrace && keySeq <= 512)
        fprintf(stderr, "CJGUI_KEY_ENTRY seq=%llu keyCode=%u chars=%s defer=%u\n",
            (unsigned long long)keySeq, (unsigned)event.keyCode,
            event.characters.length ? event.characters.UTF8String : "", (unsigned)deferred);
    if (deferred) return;
    CjguiOwnerSelectionHandoff *ownerH=self.session.ownerSelectionHandoff;
    if(CjguiPendingOwnerCaretSource(self.session) &&
        !(event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption))) {
        // A remains the real input owner while the next scene prepares B, even
        // when that scene omits A and AppKit delivers the key to this overlay.
        // Reuse the selector's original-snapshot/FIFO admission before scene
        // lookup; super keyDown cannot dispatch through the parked adapter.
        BOOL shift=(event.modifierFlags&NSEventModifierFlagShift)!=0;
        SEL selector=NULL;
        if(event.keyCode==51)selector=@selector(deleteBackward:);
        else if(event.keyCode==117)selector=@selector(deleteForward:);
        else if(event.keyCode==123)selector=shift ? @selector(moveLeftAndModifySelection:) : @selector(moveLeft:);
        else if(event.keyCode==124)selector=shift ? @selector(moveRightAndModifySelection:) : @selector(moveRight:);
        else if(event.keyCode==125)selector=shift ? @selector(moveDownAndModifySelection:) : @selector(moveDown:);
        else if(event.keyCode==126)selector=shift ? @selector(moveUpAndModifySelection:) : @selector(moveUp:);
        if(selector && [self textView:self.inputProxy doCommandBySelector:selector])return;
    }
    CjguiButtonKeyInterpretation *buttonSource=CjguiButtonKeySource(self.session,event);
    if (buttonSource) {
        // One system interpretation on the existing stable client. The real
        // callback, not event.characters, supplies text to the existing FIFO.
        (void)[(CJGuiInternalComposableInputProxy *)self.inputProxy interpretInputEvent:event commandSource:buttonSource];
        return;
    }
    BOOL refused = NO;
    if ((event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl)) == 0 &&
        ![self canRouteOwnedSourceArrowDuringInstall:event] &&
        !(CjguiEventCanProduceOrdinaryTextRange(event) &&
          CjguiInstalledRangeBasisMatchesActual(self.session, self))) {
        refused = CjguiRefuseSourceSelectionInput(self.session, @"key");
    }
    if (keyTrace && keySeq <= 512 && refused)
        fprintf(stderr, "CJGUI_KEY_ENTRY_REFUSED seq=%llu keyCode=%u\n",
            (unsigned long long)keySeq, (unsigned)event.keyCode);
    if (refused) return;

#ifdef CJGUI_INTERNAL_TESTING
    self.testKeyDownReceiptCount += 1;
#endif
    if ([self handleWindowCommandKeyDown:event]) return;
    // Cmd+Z undo / Cmd+Shift+Z redo：菜单 Undo 项的 undoManager 空时禁用、
    // keyDown 被调（菜单未消费）；用 keyCode 匹配（CGEvent characters 空）。
    if (event.modifierFlags & NSEventModifierFlagCommand) {
        if (event.keyCode == 6) { // z
            NSString *intent = (event.modifierFlags & NSEventModifierFlagShift)
                ? @"redo" : @"undo";
            CJGuiInternalComposableSceneNode *active =
                [self capturedPointerNode] ?: [self activeFocusableNode];
            if (!active) {
                for (CJGuiInternalComposableSceneNode *candidate in self.nodes) {
                    if (candidate.node.nodeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT) {
                        active = candidate; break;
                    }
                }
            }
            NSUInteger nodeIndex = active ? active.index : 0;
            (void)CjguiEnqueueComposableInteraction(self.session,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                nodeIndex, intent, NSMakeRange(0, 0));
            fprintf(stderr, "CJGUI_UNDO_KEY intent=%s nodeIndex=%lu\n",
                intent.UTF8String, (unsigned long)nodeIndex);
            return;
        }
    }
    if (CjguiDataTransferTraceEnabled() &&
        (CjguiEventIsExactCommandCharacter(event, @"c") ||
         CjguiEventIsExactCommandCharacter(event, @"v"))) {
        CJGuiInternalComposableSceneNode *focusedTransferNode = [self activeFocusableNode];
        NSLog(@"cjgui: transfer shortcut window=%ld key=%@ active=%@ first_responder=%@",
              (long)(self.window ? self.window.windowNumber : 0), event.charactersIgnoringModifiers,
              focusedTransferNode ? @(focusedTransferNode.node.nodeId) : @"none",
              NSStringFromClass(self.window.firstResponder.class));
    }
    if (event.keyCode == 53 && self.pointerCaptureActive) {
        [self tracePointerCaptureCancellation:@"escape"];
        [self endPointerCaptureAtPoint:NSMakePoint(self.pointerCaptureX, self.pointerCaptureY) cancelled:YES];
        return;
    }
    if (CjguiEventIsExactCommandCharacter(event, @"v") && [self tryPasteLocalImages]) return;
    // 复制/剪切/粘贴/全选（自绘编辑器操作入口——用户报告缺失；系统菜单被
    // 隐藏代理屏蔽）。在有活动文字选区/焦点的表面拦截并驱动代理剪贴板，
    // 然后走**既有** TEXT_RANGE_CHANGED / SELECTION_CHANGED 事件链。
    if ((event.modifierFlags & NSEventModifierFlagCommand) == NSEventModifierFlagCommand) {
        NSString *key = event.charactersIgnoringModifiers.lowercaseString;
        CJGuiInternalComposableSceneNode *activeNode = [self capturedPointerNode] ?: [self activeFocusableNode];
        if (activeNode && [key isEqualToString:@"c"] &&
            self.inputProxy.selectedRange.length > 0) {
            NSString *sel = [self.inputProxy.string substringWithRange:self.inputProxy.selectedRange];
            NSPasteboard *pb = [NSPasteboard generalPasteboard];
            CjguiWritePlainTextSelectionToPasteboard(sel, pb);
            return;
        }
        if (activeNode && [key isEqualToString:@"x"] &&
            self.inputProxy.selectedRange.length > 0) {
            NSString *sel = [self.inputProxy.string substringWithRange:self.inputProxy.selectedRange];
            NSPasteboard *pb = [NSPasteboard generalPasteboard];
            CjguiWritePlainTextSelectionToPasteboard(sel, pb);
            // 剪切 = 复制 + 删除选区（走代理 shouldChangeTextInRange 链）
            [self.inputProxy shouldChangeTextInRange:self.inputProxy.selectedRange
                                   replacementString:@""];
            self.inputProxy.selectedRange = NSMakeRange(self.inputProxy.selectedRange.location, 0);
            return;
        }
        if (activeNode && [key isEqualToString:@"v"]) {
            NSPasteboard *pb = [NSPasteboard generalPasteboard];
            if (CjguiEventIsExactCommandCharacter(event, @"v") && CjguiTryOwnedTextClipboardPaste(self, pb)) return;
            NSString *content = CjguiReadPlainTextFromPasteboard(pb);
            if (content.length > 0) {
                if (CjguiQueueOwnerFirstPlainPaste(self, content) != CjguiOwnerFirstPasteNotApplicable) return;
                NSRange target = self.inputProxy.selectedRange;
                [self.inputProxy shouldChangeTextInRange:target
                                       replacementString:content];
                self.inputProxy.selectedRange =
                    NSMakeRange(target.location + content.length, 0);
            }
            return;
        }
        if (activeNode && [key isEqualToString:@"a"]) {
            self.inputProxy.selectedRange = NSMakeRange(0, self.inputProxy.string.length);
            return;
        }
        // Cmd+Z undo / Cmd+Shift+Z redo：隐藏代理 undoManager 无条目、
        // `undo:` selector 的 WINDOW_COMMAND(34) 不达 Cangjie——直接入队
        // NAVIGATE 意图给产品 kind-35 处理器（与 left/right 同通道）。
        if ([key isEqualToString:@"z"]) {
            CJGuiInternalComposableSceneNode *nav =
                [self capturedPointerNode] ?: [self activeFocusableNode];
            if (nav) {
                NSString *intent = (event.modifierFlags & NSEventModifierFlagShift)
                    ? @"redo" : @"undo";
                (void)CjguiEnqueueComposableInteraction(self.session,
                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                    nav.index, intent, NSMakeRange(0, 0));
                return;
            }
        }
    }
    if ([self handleWindowCommandKeyDown:event]) {
        return;
    }
    CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
    uint32_t activeKind = active ? active.node.nodeKind : 0;
    BOOL activeIsText = activeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        activeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        activeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    // Text controls retain NSTextView's standard Cmd-C/X/V ownership through
    // the input proxy. Only a declared non-text transfer node reaches this
    // bounded generic route, and only after an explicit human shortcut.
    if (!activeIsText && active) {
        if (CjguiEventIsExactCommandCharacter(event, @"c")) {
            CJGuiInternalComposableDataTransferItem *source = [self dataTransferItemForNode:active
                role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_SOURCE];
            CjguiInternalRendererStatus status = source ?
                CjguiCopyComposableDataTransferItem(self.session, source) : CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
            if (status == CJGUI_INTERNAL_RENDERER_OK) {
                return;
            }
        } else if (CjguiEventIsExactCommandCharacter(event, @"v")) {
            CJGuiInternalComposableDataTransferItem *target = [self dataTransferItemForNode:active
                role:CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_TARGET];
            CjguiInternalRendererStatus transferStatus = target ?
                CjguiReadComposableDataTransferItem(self.session, target,
                NSPasteboard.generalPasteboard,
                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DATA_TRANSFER_PASTE) :
                CJGUI_INTERNAL_RENDERER_DATA_TRANSFER_REJECTED;
            if (CjguiDataTransferTraceEnabled()) {
                NSLog(@"cjgui: transfer paste window=%ld target=%@ status=%d types=%@",
                      (long)(self.window ? self.window.windowNumber : 0),
                      target ? @(target.item.nodeId) : @"none", transferStatus,
                      NSPasteboard.generalPasteboard.types);
            }
            if (transferStatus == CJGUI_INTERNAL_RENDERER_OK) {
                return;
            }
        } else if (CjguiEventIsExactCommandCharacter(event, @"a")) {
            // Command-A over a non-text composable control is a scope-local
            // "select all" for the list/tree that contains the focused node.
            // Text controls keep NSTextView's own select-all through the
            // input proxy (they never reach this branch), and a scope with
            // no containing list falls back to the focused node itself.
            NSRect activeRect = CjguiComposableRect(active, self);
            CJGuiInternalComposableSceneNode *scopeNode = [self scrollNodeContainingPoint:
                NSMakePoint(NSMidX(activeRect), NSMidY(activeRect))];
            if (!scopeNode) scopeNode = active;
            (void)CjguiEnqueueComposableInteraction(self.session,
                                                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                    scopeNode.index, @"select_all", NSMakeRange(0, 0));
            CjguiStampKeyboardModifiersOnQueuedInteraction(self.session,
                                                           CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                           scopeNode.index, event.modifierFlags);
            return;
        }
    }
    if (event.keyCode == 53 && self.inputProxy.hasMarkedText) {
        // A composition is in progress: the FIRST Escape may only close the candidate list,
        // so it belongs to the input method. Treating it as "dismiss the layer" here would
        // throw away a conversion the user is still choosing from.
        if (getenv("PHAROS_TRACE_FIRST_RECT") != NULL) {
            fprintf(stderr, "PHAROS_ESCAPE_TO_IME marked=1\n");
        }
        return;
    }
    if (event.keyCode == 53 && self.session.composableContextMenuGuardEnabled) {
        // Opening a context menu preserves the text focus. Dismiss the exact
        // accepted menu layer rather than requiring that focus to move into
        // its scope; an expired guard must never target a replacement layer.
        if (self.session.composableContextMenuGuardSceneVersion == self.session.composableSceneVersion) {
            for (CJGuiInternalComposableSceneNode *layer in self.nodes) {
                if (layer.node.nodeId == self.session.composableContextMenuGuardLayerNodeId &&
                    layer.node.resourceId == self.session.composableContextMenuGuardResourceId &&
                    layer.node.nodeKind == self.session.composableContextMenuGuardNodeKind &&
                    layer.node.inputScope == self.session.composableContextMenuGuardLayerScope) {
                    NSString *reason = [NSString stringWithFormat:@"escape:%llu",
                        (unsigned long long)self.session.composableContextMenuGuardRequestId];
                    BOOL queued=CjguiEnqueueComposableInteraction(self.session,
                        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER,
                        layer.index, reason, NSMakeRange(0, 0));
                    if(queued)CjguiArmModalExitInput(self.session,event,self.session.pendingInteractions.lastObject);
                    break;
                }
            }
        }
        return;
    }
    if (event.keyCode == 53 && active && active.node.inputScope != 0) {
        NSString *dismissReason = @"escape";
        BOOL queued=CjguiEnqueueComposableInteraction(self.session,
                                                CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_DISMISS_LAYER,
                                                active.index, dismissReason, NSMakeRange(0, 0));
        if(queued)CjguiArmModalExitInput(self.session,event,self.session.pendingInteractions.lastObject);
        return;
    }
    if (!activeIsText && active) {
        // A focused tab TITLE owns its own Left/Right rule: the interaction is
        // enqueued against the TITLE, and Cangjie moves focus to the next enabled
        // title in the SAME accepted tab group. It must not be turned into a
        // list/scroll navigation by the generic branch below, which would scroll
        // the containing container instead of moving within the title row.
        if (activeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TAB_TITLE &&
            (event.keyCode == 123 || event.keyCode == 124)) {
            NSString *navigation = event.keyCode == 123 ? @"left" : @"right";
            (void)CjguiEnqueueComposableInteraction(self.session,
                                                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                    active.index, navigation, NSMakeRange(0, 0));
            CjguiStampKeyboardModifiersOnQueuedInteraction(self.session,
                                                           CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                           active.index, event.modifierFlags);
            return;
        }
        // A pointer-reporting, non-input presentation node has no text proxy, so
        // keys would otherwise be dropped entirely. Map the caret intents it can
        // act on into the existing NAVIGATE channel; the product resolves what
        // each intent means against its own SourceMap.
        if (activeKind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT &&
            active.node.isInteractive != 0 && active.node.isReadOnly == 0) {
            NSString *caretIntent = nil;
            if (event.keyCode == 51) caretIntent = @"deleteBackward";
            else if (event.keyCode == 117) caretIntent = @"deleteForward";
            else if (event.keyCode == 123) caretIntent = @"left";
            else if (event.keyCode == 124) caretIntent = @"right";
            // Scrolling intents for a bounded presentation surface: without a text
            // proxy these keys would otherwise be dropped entirely.
            else if (event.keyCode == 116) caretIntent = @"pageUp";
            else if (event.keyCode == 121) caretIntent = @"pageDown";
            else if (event.keyCode == 125) caretIntent = @"down";
            else if (event.keyCode == 126) caretIntent = @"up";
            // Tab in a table: the same NAVIGATE channel carries it, so the product can
            // move between cells without a private key path.
            // Unmodified Tab only: Shift-Tab and every modifier combination keep their
            // ordinary meaning (focus traversal), so this cannot hijack them.
            else if (event.keyCode == 48 &&
                     (event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagCommand |
                                             NSEventModifierFlagOption | NSEventModifierFlagControl)) == 0)
                caretIntent = @"nextCell";
            if (caretIntent) {
                (void)CjguiEnqueueComposableInteraction(self.session,
                                                        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                        active.index, caretIntent, NSMakeRange(0, 0));
                CjguiStampKeyboardModifiersOnQueuedInteraction(self.session,
                                                               CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                               active.index, event.modifierFlags);
                return;
            }
        }
        BOOL activeIsPointerControl = CjguiComposableNodeAcceptsPointerCapture(activeKind);
        if (activeIsPointerControl && (event.keyCode == 123 || event.keyCode == 124 ||
                                       event.keyCode == 126 || event.keyCode == 125)) {
            NSString *navigation = event.keyCode == 123 ? @"left" :
                (event.keyCode == 124 ? @"right" : (event.keyCode == 126 ? @"up" : @"down"));
            (void)CjguiEnqueueComposableInteraction(self.session,
                                                    CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                    active.index, navigation, NSMakeRange(0, 0));
            CjguiStampKeyboardModifiersOnQueuedInteraction(self.session,
                                                           CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                           active.index, event.modifierFlags);
            return;
        }
        if (active.node.inputScope != 0 && (event.keyCode == 123 || event.keyCode == 124 ||
                                            event.keyCode == 126 || event.keyCode == 125)) {
            BOOL backwards = event.keyCode == 123 || event.keyCode == 126;
            CJGuiInternalComposableSceneNode *next = [self nextFocusableNodeBackwards:backwards];
            if (next) [self focusNode:next enqueue:YES];
            return;
        }
        NSString *navigation = nil;
        if (event.keyCode == 126) navigation = @"up";
        else if (event.keyCode == 125) navigation = @"down";
        // Left/Right belong to the same scroll/list navigation vocabulary as
        // up/down/home/end: a tree uses them to collapse/ascend and
        // expand/descend. Pointer-capture nodes (split handles, sliders) and
        // input-scope focus traversal keep their own earlier branches, so this
        // only reaches an ordinary list/tree scope.
        else if (event.keyCode == 123) navigation = @"left";
        else if (event.keyCode == 124) navigation = @"right";
        else if (event.keyCode == 116) navigation = @"page_up";
        else if (event.keyCode == 121) navigation = @"page_down";
        else if (event.keyCode == 115) navigation = @"home";
        else if (event.keyCode == 119) navigation = @"end";
        if (navigation) {
            NSRect activeRect = CjguiComposableRect(active, self);
            CJGuiInternalComposableSceneNode *scrollNode = [self scrollNodeContainingPoint:NSMakePoint(NSMidX(activeRect), NSMidY(activeRect))];
            if (scrollNode) {
                (void)CjguiEnqueueComposableInteraction(self.session,
                                                        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                        scrollNode.index, navigation, NSMakeRange(0, 0));
                CjguiStampKeyboardModifiersOnQueuedInteraction(self.session,
                                                               CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                               scrollNode.index, event.modifierFlags);
                return;
            }
        }
    }
    // Tab inside a pointer-interactive TEXT node is a PRODUCT intent (e.g. moving to the
    // next table cell), not focus traversal. It must be decided here: the caret-intent
    // branch above only runs for non-text nodes, so a text node's Tab fell through to
    // the focus-move below and the product never saw it.
    if (event.keyCode == 48) {
        BOOL backwards = (event.modifierFlags & NSEventModifierFlagShift) != 0;
        CJGuiInternalComposableSceneNode *next = [self nextFocusableNodeBackwards:backwards];
        if (next) [self focusNode:next enqueue:YES];
        return;
    }
    if (event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76) {
        // A VO command delivered locally (or with VO off) is not an ordinary
        // button Space/Return. Real VoiceOver activation enters the AX action.
        NSEventModifierFlags voiceOver = NSEventModifierFlagControl | NSEventModifierFlagOption;
        if ((event.modifierFlags & voiceOver) == voiceOver) {
            [super keyDown:event];
            return;
        }
        NSUInteger before=self.session.pendingInteractions.count;
        [self activateFocusedNode:[self activeFocusableNode]];
        if(self.session.pendingInteractions.count>before)
            CjguiArmModalExitInput(self.session,event,self.session.pendingInteractions.lastObject);
        return;
    }
    [super keyDown:event];
}

// The Edit menu's "Select All" (Command-A) is offered to the menu before any
// keyDown, so the Command-A branch in keyDown is unreachable for a non-text
// composable control while this view is first responder. Routing the standard
// action here makes the menu item and the raw chord land on the same scope:
// a focused non-text control selects its containing list/tree through the
// ordinary NAVIGATE interaction. A text control keeps NSTextView's own
// select-all, because the input proxy is the first responder in that case and
// handles the command itself.
- (void)selectAll:(id)sender {
    (void)sender;
    NSUInteger queueBefore = CjguiSelectAllTraceEnabled() ? self.session.pendingInteractions.count : 0;
    CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
    if (!active) {
        CjguiTraceSelectAllDecision("overlay", self, "no_active_focusable_node", nil,
                                    NO, NO, queueBefore);
        return;
    }
    uint32_t kind = active.node.nodeKind;
    BOOL activeIsText = kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_TEXT_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_INTEGER_INPUT ||
        kind == CJGUI_INTERNAL_RENDERER_COMPOSABLE_MULTILINE_TEXT_INPUT;
    if (activeIsText) {
        CjguiTraceSelectAllDecision("overlay", self, "editable_text_keeps_native_select_all",
                                    nil, NO, NO, queueBefore);
        return;
    }
    NSRect activeRect = CjguiComposableRect(active, self);
    CJGuiInternalComposableSceneNode *scopeNode = [self scrollNodeContainingPoint:
        NSMakePoint(NSMidX(activeRect), NSMidY(activeRect))];
    BOOL usedActiveFallback = scopeNode == nil;
    if (!scopeNode) scopeNode = active;
    BOOL enqueued = CjguiEnqueueComposableInteraction(self.session,
                                                      CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_NAVIGATE,
                                                      scopeNode.index, @"select_all", NSMakeRange(0, 0));
    CjguiTraceSelectAllDecision("overlay", self,
        usedActiveFallback ? (enqueued ? "active_fallback_enqueued" : "active_fallback_refused") :
                             (enqueued ? "scroll_scope_enqueued" : "scroll_scope_refused"),
        scopeNode, YES, enqueued, queueBefore);
}
- (void)cancelActiveComposition {
    if (!self.inputProxy.hasMarkedText) return;
    // Keep cancellation in the adapter layer. The Cangjie owner receives no
    // edit event for a discarded preedit and therefore cannot accidentally
    // create an undo entry for text the user never committed.
    self.applyingProjection = YES;
    [(CJGuiInternalComposableInputProxy *)self.inputProxy cancelMarkedText];
    self.applyingProjection = NO;
    self.activeTextLayoutSignature = nil;
    self.activeTextLayoutNeedsVisibleGlyphs = YES;
    self.activeTextHasExactContentHeight = NO;
    CJGuiInternalComposableSceneNode *active = [self activeFocusableNode];
    if (active) {
        [self postAccessibilityValueChangedForNode:active];
        [self postAccessibilitySelectionChangedForNode:active];
    }
#ifdef CJGUI_INTERNAL_TESTING
    self.testActiveTextWorkReason = CjguiInternalTextWorkReasonActiveContent;
#endif
    [self refreshGpuTextForActiveInput];
    [self setNeedsDisplay:YES];
}
